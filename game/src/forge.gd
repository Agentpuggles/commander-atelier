extends Node
## Starts Forge, talks to it, and keeps what it last said about the game. No rules in here: Forge decides everything.
## At a friend's table everything goes to the host's Forge instead, over the relay (lobby_relay.gd) or plain HTTP.

signal ready_to_play            ## our own Forge answers, and `hello` is filled in
signal failed(why: String)
signal changed(update: Dictionary) ## something in the game moved on
signal entered                  ## a game begins, or you are back in it
signal lobby_changed            ## `lobby` is new
signal left(why: String)        ## you no longer sit at the friend's table
signal covered                  ## `covers` is filled in
signal link(text: String)       ## trouble with the connection to the host; empty when it is over

const Wire = preload("res://src/lobby_wire.gd")
const Relay = preload("res://src/lobby_relay.gd")
const CALLS := 2                 ## version of the calls in docs/MULTIPLAYER.md
const NEWS := 6 << 20           ## no answer from a host may be larger than this
const PICTURE := 4 << 20
const OWN := "own:"             ## before an address: from this computer, also at a friend's table
const ART := "art:"             ## before that: only the painting on the card
const PAINTING := Rect2(0.085, 0.13, 0.83, 0.395)
const SHELF := 400 << 20        ## pictures kept on disk

var port := 0
var pid := -1
var data := ""
var hello := {}
var decks: Array = []           ## the decks on this computer
var covers := {}                ## deck id -> the addresses of its commanders' pictures, once somebody has looked at the decks
var _covering := false
var game := ""
var version := 0
var state := {}
var cards := {}                 ## handle -> what Forge says about that card
var busy := false

var remote := {}                ## the invite {host, port, code, finger} while you sit at a friend's table
var guest: bool:                ## Forge runs on somebody else's computer
	get: return not remote.is_empty()
var hosting := false            ## friends can sit down at your table
var lobby := {}                 ## what the lobby last said
var code := ""                  ## the host's code
var table_decks: Array = []     ## the host's ready-made decks
var relay: Relay.Host
var _tube: Relay.Friend
var _token := ""
var _own_up := false
var _round := 0                 ## counts changes of table, so that late answers are not mixed up
var _poll = null
var recovered := 0
var disconnected_at := 0
var _misses := 0
var _heard := 0                 ## the last lobby version seen
var _wires: Array = []
var _sent := 0
var _stamp := str(Time.get_ticks_usec())
var _pictures := {}             ## address -> Texture2D, or a list of those waiting for it
var _queue: Array = []
var _loading := 0
var _tries := {}
var _file := ConfigFile.new()


func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS
	data = OS.get_environment("VC_DATA") if OS.has_environment("VC_DATA") else ProjectSettings.globalize_path("user://")
	data = data.trim_suffix("/")
	DirAccess.make_dir_recursive_absolute(data + "/pictures")
	_file.load(data + "/settings.cfg")
	WorkerThreadPool.add_task(_tidy.bind(data + "/pictures"))
	_begin()
	_listen()


func _process(_delta: float) -> void:
	if _tube:
		_tube.step()


func _begin() -> void:
	var finder := TCPServer.new()
	if finder.listen(0, "127.0.0.1") != OK:
		failed.emit("No free connection on this computer.")
		return
	port = finder.get_local_port()
	finder.stop()
	var windows := OS.get_name() == "Windows"
	var script := OS.get_environment("VC_START")
	if script == "":
		script = ProjectSettings.globalize_path("res://forge.cmd" if windows else "res://forge.sh")
		# An exported game cannot run a file from inside its pack: on Windows it lies beside the program.
		if windows and not OS.has_feature("editor"):
			script = OS.get_executable_path().get_base_dir().path_join("forge.cmd")
	OS.set_environment("ATELIER_VERSION",release_version())
	var args := [script, data, str(port), str(OS.get_process_id())]
	if windows:
		pid = OS.create_process("cmd.exe", ["/d", "/c", "call"] + args)
	else:
		pid = OS.create_process("/bin/sh", args)
	if pid < 0:
		failed.emit("Forge could not be started.")
		return
	for i in 240:
		await _rest(0.5)
		var r := await ask_own("/v1/hello", null, 3.0)
		if r.get("ok", false):
			hello = r
			decks = (await ask_own("/v1/decks")).get("decks", [])
			_own_up = true
			ready_to_play.emit()
			return
		if not OS.is_process_running(pid):
			break
	failed.emit("Forge did not start. The reason is in\n" + data + "/forge.log")


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		if relay:
			relay.close()
			relay = null
		if _tube:
			_tube.close()
			_tube = null
		if pid > 0:
			OS.kill(pid)
			pid = -1


func _rest(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


# ---- Calls ----

## One question to the Forge you play with. Without a body it is a GET. An empty answer means it could not be reached.
func ask(path: String, body = null, wait := 40.0) -> Dictionary:
	return await _call(not remote.is_empty(), path, body, wait)


## The same, but always to the Forge on this computer.
func ask_own(path: String, body = null, wait := 40.0) -> Dictionary:
	return await _call(false, path, body, wait)


func _call(there: bool, path: String, body, wait: float, poll := false) -> Dictionary:
	var line = _open(there, path, body, wait, NEWS)
	if poll:
		_poll = line
	while not line.step():
		await get_tree().process_frame
	if poll and _poll == line:
		_poll = null
	var said = JSON.parse_string((line.bytes as PackedByteArray).get_string_from_utf8()) if line.code > 0 else null
	var http: int = line.code
	_put_back(line)
	if not said is Dictionary:
		return {}
	said["http"] = http
	return said


func _open(there: bool, path: String, body, wait: float, limit: int):
	var bytes = null if body == null else (body as PackedByteArray if body is PackedByteArray else JSON.stringify(body).to_utf8_buffer())
	if there and _tube:
		return _tube.begin(path, _token, bytes, wait, limit)
	var headers := PackedStringArray(["Content-Type: application/json"])
	if there and _token != "":
		headers.append("X-Seat: " + _token)
	var wire = Wire.new() if _wires.is_empty() else _wires.pop_back()
	wire.begin(remote.host if there else "127.0.0.1", int(remote.port) if there else port, path, headers, bytes, wait, limit)
	return wire


func _put_back(line) -> void:
	if line is Wire and _wires.size() < 6:
		_wires.append(line)


# ---- News ----

func at_table() -> bool:
	return hosting or not remote.is_empty()


func latency() -> int:
	if _tube: return _tube.latency()
	if relay: return relay.latency()
	return -1


func _over() -> bool:
	return state.get("over", false) or state.get("crashed", false)


## Something else to listen to: the open question is of no use any more.
func _turn_to() -> void:
	_round += 1
	disconnected_at = 0
	_misses = 0
	link.emit("")
	if _poll:
		_poll.stop()


## Waits for news, again and again, with one open question at a time. Forge answers as soon as something happens.
func _listen() -> void:
	while is_inside_tree():
		if remote.is_empty() and not _own_up or not remote.is_empty() and _token == "":
			await _rest(0.2)
		elif game != "" and not (at_table() and _over()):
			await _hear_game()
		elif at_table():
			await _hear_lobby()
		else:
			await _rest(0.2)


func _hear_game() -> void:
	var mine := _round
	var r := await _call(guest, "/v1/events?after=%d&game=%s&hold=15" % [version, game.uri_encode()], null, 25.0, true)
	if mine != _round:
		return
	if not await _answered(r, mine):
		return
	if int(r.get("v", 0)) <= version or not r.get("state") is Dictionary:
		return
	if guest and not _sound(r):
		return
	version = int(r.v)
	if r.get("full", false):
		cards.clear()
	for h in r.get("gone", []):
		cards.erase(h)
	for c in r.get("cards", []):
		cards[c.h] = c
	state = r.state
	if guest and state.get("over",false) and kept("recover_game", "") != "":
		keep("recover_game", "")
	if cards.size() != int(r.count):
		version = 0 # something was missed: ask for everything
		return
	changed.emit(r)


func _hear_lobby() -> void:
	var mine := _round
	var began := Time.get_ticks_msec()
	var r := await _call(guest, "/v1/lobby?after=%d&hold=15" % _heard, null, 25.0, true)
	if mine != _round:
		return
	if not await _answered(r, mine):
		return
	if not r.get("open", false):
		if guest:
			_get_up("The host has closed the table.")
		else:
			_end_hosting()
			lobby_changed.emit()
		return
	var new := int(r.get("v", 0))
	if new == _heard:
		if Time.get_ticks_msec() - began < 1000:
			await _rest(1.0)
		return
	_heard = new
	var seats := []
	for s in r.get("seats", []):
		if s is Dictionary and seats.size() < 4:
			seats.append({place = clampi(int(s.get("place", seats.size())), 0, 3), kind = str(s.get("kind", "")), name = plain(s.get("name", ""), 24), level = plain(s.get("level", ""), 20),
				commander = plain(s.get("commander", ""), 80), ready = s.get("ready") == true, connected = s.get("connected") == true, random = s.get("random") == true})
	r.seats = seats
	r.you = clampi(int(r.get("you", 0)), 0, 3)
	lobby = r
	lobby_changed.emit()
	if str(r.get("game", "")) != "" and str(r.game) != game:
		_enter(str(r.game))


## Whether there is something to read in an answer; if not, waits a little, longer each time.
func _answered(r: Dictionary, mine: int) -> bool:
	var http := int(r.get("http", 0))
	if http == 200:
		if _misses > 0:
			if guest:
				recovered += 1
				disconnected_at = 0
			link.emit("")
		_misses = 0
		return true
	if http == 401 and guest:
		_get_up("You no longer have a seat at this table. The host can invite you again.")
		return false
	if http in [404, 409] and game != "" and at_table():
		game = "" # that game is no more; the lobby knows what is next
		state = {}
		return false
	_misses += 1
	if guest:
		if disconnected_at == 0: disconnected_at = Time.get_ticks_msec()
		link.emit("Reconnecting to the host · Attempt %d" % _misses)
	elif _misses > 1 and pid > 0 and not OS.is_process_running(pid):
		_own_up = false
		failed.emit("Forge has stopped. Close the game and open it again: your game was saved.")
		return false
	var until := Time.get_ticks_msec() + int(1000 * minf(5.0, 0.5 * pow(2, _misses - 1)))
	while mine == _round and Time.get_ticks_msec() < until:
		await _rest(0.1)
	return false


func _enter(id: String) -> void:
	game = id
	if guest and remote.get("finger", "") != "":
		keep("recover_game", id)
	version = 0
	state = {}
	cards.clear()
	for k in _pictures.keys():
		if _pictures[k] is Texture2D:
			_pictures.erase(k)
	entered.emit()


## A host's news in the shape we expect? The table and the panels rely on it.
func _sound(r: Dictionary) -> bool:
	var s: Dictionary = r.state
	if not s.get("players") is Array or s.players.size() != 4 or not r.get("cards", []) is Array or r.get("cards", []).size() > 5000 or not r.get("gone", []) is Array or not r.has("count"):
		return false
	for p in s.players:
		if not p is Dictionary:
			return false
		p["name"] = plain(p.get("name", ""), 24)
	for c in r.get("cards", []):
		if not c is Dictionary or not c.get("h") is String:
			return false
	return true


## Text from somebody else: one line, no signs that turn or hide text, not too long.
static func plain(text, most: int) -> String:
	var out := ""
	for c in str(text).left(most * 2):
		var n := c.unicode_at(0)
		if n >= 32 and not (n >= 127 and n < 160) and not (n >= 0x200B and n <= 0x200F) and not (n >= 0x2028 and n <= 0x202E) and not (n >= 0x2066 and n <= 0x2069) and n != 0xFEFF:
			out += c
	return out.strip_edges().left(most)


# ---- Playing alone ----

func start(wanted: Dictionary) -> String:
	await leave_table()
	game = ""
	_turn_to()
	var r := await ask_own("/v1/session", wanted, 120.0)
	if not r.get("ok", false):
		return str(r.get("error", "Forge did not answer."))
	_enter(r.game)
	return ""


# ---- Your own table for friends ----

## way: "internet" (playit.gg, UDP), "home" (the same network) or "tcp" (a tunnel for TCP).
func open_table(wanted: Dictionary, way: String) -> String:
	await leave_table()
	game = ""
	state = {}
	_turn_to()
	var r := await ask_own("/v1/lobby/open", wanted, 120.0)
	if not r.get("ok", false):
		return str(r.get("error", "Forge did not answer."))
	code = str(r.code)
	if way != "tcp":
		relay = Relay.Host.new()
		var local_port := Relay.PORT
		if OS.get_environment("VC_LOBBY") == "host" and OS.has_environment("VC_LOCAL_PORT"):
			local_port = clampi(int(OS.get_environment("VC_LOCAL_PORT")), 1024, 65524)
		if not relay.open(int(r.port), data, way == "home", local_port):
			var why := relay.error
			relay = null
			await ask_own("/v1/lobby/close", {})
			return why
	_heard = 0
	lobby = {way = way, door = int(r.port)}
	hosting = true
	_turn_to()
	await ask_own("/v1/lobby/me", {ready = true})
	return ""


## The port on this computer that a tunnel must lead to.
func door() -> int:
	return relay.port if relay else int(lobby.get("port", lobby.get("door", 0)))


## What friends paste into "Join": everything in one line.
func invite(address: String) -> String:
	return "Virtual Commander: %s %s%s" % [address, code, "-" + relay.finger if relay else ""]


func start_table() -> String:
	var r := await ask_own("/v1/lobby/start", {}, 120.0)
	if not r.get("ok", false):
		return str(r.get("error", "Forge did not answer."))
	if str(r.get("game", "")) != game:
		_turn_to()
		_enter(str(r.game))
	return ""


func kick(place: int) -> void:
	await ask_own("/v1/lobby/kick", {seat = place})


## A seat where nobody sits yet: for a friend, or for the computer after all.
func set_seat(place: int, what: Dictionary) -> void:
	await ask_own("/v1/lobby/seat", what.merged({seat = place}))


func _end_hosting() -> void:
	hosting = false
	lobby = {}
	code = ""
	if relay:
		relay.close()
		relay = null


# ---- A friend's table ----

## Finds address, code and fingerprint in whatever somebody pasted. {error} when something is missing.
static func read_invite(text: String) -> Dictionary:
	text = text.strip_edges().left(500)
	var a := RegEx.create_from_string("((?:[A-Za-z0-9-]+\\.)+[A-Za-z0-9-]+|localhost)\\s*:\\s*([0-9]{2,5})(?![0-9])").search(text)
	if a == null:
		return {error = "That is not a whole invite. It looks like this: name.tun.ply.gg:12345 ABC234-…" if text != "" else "Paste the invite that the host sent you."}
	var c := RegEx.create_from_string("\\b([A-Z0-9]{6})(-[A-Z0-9]*)?(?![A-Z0-9])").search(text.substr(a.get_end()).to_upper())
	if c == null:
		return {error = "The code at the end of the invite is missing. Copy the whole line."}
	var finger := c.get_string(2).trim_prefix("-")
	if c.get_string(2) != "" and finger.length() != 16:
		return {error = "The end of the invite is cut off. Copy the whole line."}
	var number := a.get_string(2).to_int()
	if number < 1 or number > 65535:
		return {error = "The number after the colon in the invite is wrong."}
	return {host = a.get_string(1).to_lower(), port = number, code = c.get_string(1), finger = finger}


## The seat you left without giving it up, also after a restart of the game.
func old_seat() -> Dictionary:
	var s = kept("seat", {})
	return s if s is Dictionary and s.has("token") and Time.get_unix_time_from_system() - float(s.get("when", 0)) < 86400 else {}


func release_version() -> String:
	return ProjectSettings.get_setting("application/config/version")


func compatibility(r: Dictionary) -> String:
	var host := plain(r.get("release","0.1.0 or older"),32)
	if int(r.get("version",0)) == CALLS and host == release_version():
		return ""
	return "Different game versions. Host: %s • You: %s. Update to the same release from the main menu before joining." % [host,release_version()]


func join_table(where: Dictionary, name: String, old := "") -> String:
	await leave_table()
	_turn_to()
	remote = where.duplicate()
	if remote.finger != "":
		_tube = Relay.Friend.new(remote.host, int(remote.port), remote.finger)
	var mine := _round
	var r := {}
	for i in 2:
		r = await ask("/v1/hello", null, 12.0)
		if mine != _round:
			return "Stopped."
		if not r.is_empty() or (_tube and _tube.why != ""):
			break
		await _rest(0.8)
	var why := ""
	if r.is_empty():
		why = {"key": "Somebody answers there, but not the host who made this invite. Ask for a new one.",
			"address": "This address does not exist (any more), or you are not online. Ask the host for a new invite."}.get(_tube.why if _tube else "",
			"Nobody answers. Is the host's table open, and is playit.gg running there? Then ask for a new invite.")
	elif str(r.get("app", "")) != "virtual-commander":
		why = "Something else answers there, not Virtual Commander. Ask the host for a new invite."
	else:
		why = compatibility(r)
	if why == "":
		var body := {code = remote.code, name = name, version = str(CALLS), release = release_version()}
		if old != "":
			body.token = old
		r = await ask("/v1/join", body, 20.0)
		if mine != _round:
			return "Stopped."
		if not r.get("ok", false):
			why = {"code": "The code is wrong or no longer valid. Ask the host for a new invite.",
				"full": "Every seat at this table is taken.",
				"version": "You and the host have different versions of the game. Both need the newest one.",
				"started": "They have already started. Ask the host to keep a seat for you next time.",
				"closed": "The host has closed the table.",
				"busy": "Too many tries at once. Wait a moment and try again."}.get(str(r.get("why", "")), plain(r.get("error", "The connection was lost. Try again."), 200))
	if why == "" and not RegEx.create_from_string("^[A-Za-z0-9_-]{8,128}$").search(str(r.get("token", ""))):
		why = "The host gave an answer that makes no sense. Are both games up to date?"
	if why != "":
		_forget_table()
		return why
	_token = str(r.token)
	var seat := remote.duplicate()
	seat.merge({token = _token, name = name, when = Time.get_unix_time_from_system()})
	keep("seat", seat)
	_heard = 0
	lobby = {}
	game = ""
	state = {}
	_turn_to()
	table_decks = []
	r = await ask("/v1/decks")
	for d in r.get("decks", []):
		if d is Dictionary and table_decks.size() < 2000:
			table_decks.append({id = str(d.get("id", "")), name = plain(d.get("name", ""), 80), commander = plain(d.get("commander", ""), 80), own = false})
	lobby_changed.emit()
	return ""


## Your name, deck or "ready", at your own or a friend's table.
func tell_lobby(what: Dictionary) -> String:
	var r := await ask("/v1/lobby/me", what, 40.0)
	return "" if r.get("ok", false) else plain(r.get("error", "The host did not answer. Try again."), 300)


## Gets up from the friend's table, or closes your own.
func leave_table() -> void:
	if guest:
		var there := _token != ""
		if there:
			await ask("/v1/leave", {}, 4.0)
		keep("seat", {})
		_forget_table()
	elif hosting:
		await ask_own("/v1/lobby/close", {})
		_end_hosting()
		_turn_to()
		game = ""
		state = {}
		cards.clear()
		lobby_changed.emit()


func _forget_table() -> void:
	if kept("recover_game", "") != "": keep("recover_game", "")
	remote = {}
	_token = ""
	lobby = {}
	table_decks = []
	game = ""
	state = {}
	cards.clear()
	if _tube:
		_tube.close()
		_tube = null
	_turn_to()
	lobby_changed.emit()


func _get_up(why: String) -> void:
	keep("seat", {})
	_forget_table()
	left.emit(why)


## One of your own decks as text, to send it to a host.
func deck_text(id: String) -> String:
	var at := data + "/decks/" + id.trim_prefix("own:").get_file()
	if FileAccess.file_exists(at + ".txt"):
		return FileAccess.get_file_as_string(at + ".txt").left(30000)
	var out := ""
	var part := ""
	for line in FileAccess.get_file_as_string(at + ".dck").split("\n"):
		line = line.strip_edges()
		if line.begins_with("["):
			part = line.to_lower()
			if part == "[commander]":
				out += "Commander\n"
			elif part == "[main]":
				out += "\nDeck\n"
		elif line != "" and part in ["[commander]", "[main]"]:
			out += line.get_slice("|", 0).trim_suffix("+") + "\n"
	return out.left(30000)


# ---- What is kept between starts ----

func kept(key: String, otherwise):
	return _file.get_value("game", key, otherwise)


func keep(key: String, value) -> void:
	_file.set_value("game", key, value)
	_file.save(data + "/settings.cfg")


# ---- The game ----

func prompt() -> Dictionary:
	return state.get("prompt", {})


## Hands one action to Forge. Returns why not, or nothing when it was taken.
func act(kind: String, more := {}) -> String:
	if guest and disconnected_at > 0: return "Reconnecting. Wait for the table to update."
	if busy or game == "":
		return ""
	busy = true
	var r := await tell(kind, more)
	busy = false
	return r


## The same without waiting for its turn, for things that are no answer to a question, such as a pause.
func tell(kind: String, more := {}) -> String:
	_sent += 1
	var body := {"id": "%s-%s-%d" % [game, _stamp, _sent], "kind": kind, "prompt": int(prompt().get("id", -1))}
	body.merge(more, true)
	var r := await ask("/v1/intent", body)
	if r.get("ok", false):
		return ""
	return str(r.get("error", "The host did not answer. Try again." if guest else "Forge did not answer."))


## A line for everybody at the table.
func say(text: String) -> void:
	await ask("/v1/say", {text = text.left(200)})


# ---- Pictures ----

## Calls back with the picture at this address, now or once it is here. Only the path counts: it is asked from the Forge you play with.
func picture_for(target: Node, address: String, done: Callable) -> void:
	# The engine can report a lambda as valid after the card it references has gone.
	var owner_ref := weakref(target) as WeakRef
	picture(address, func(texture):
		var node = owner_ref.get_ref()
		if node != null and not node.is_queued_for_deletion():
			done.call(texture))


## Where the pictures of the commanders are. Nothing is asked for before you look at the decks.
func want_covers(again := false) -> void:
	if _covering or not _own_up or not covers.is_empty() and not again:
		return
	_covering = true
	var r := await ask_own("/v1/covers", null, 60.0)
	_covering = false
	if r.get("covers") is Dictionary:
		covers = r.covers
		for id in covers: covers[id] = (covers[id] as Array).map(func(a): return OWN + str(a).substr(str(a).find("/img/")))
		covered.emit()


func picture(address: String, done: Callable) -> void:
	var at := address.find("/img/")
	if at < 0:
		return
	address = (ART if address.begins_with(ART) else "") + (OWN if address.contains(OWN) else "") + address.substr(at)
	var have = _pictures.get(address)
	if have is Texture2D:
		done.call(have)
	elif have is Array:
		have.append(done)
	else:
		_pictures[address] = [done]
		_queue.append(address)
		_next_picture()


func _next_picture() -> void:
	if _loading >= (3 if guest else 5) or _queue.is_empty():
		return
	_loading += 1
	var address: String = _queue.pop_front()
	var mine := _round
	# Never a name from the other side as a file name. And one host's pictures are not used for another's.
	var art := address.begins_with(ART)
	var there_too := guest and not address.contains(OWN)
	var path := address.trim_prefix(ART).trim_prefix(OWN)
	var whose := "%s:%s" % [remote.host, remote.get("finger", "")] if there_too else "own"
	var file := data + "/pictures/" + (whose + path).sha256_text()
	var box := [null]
	await _in_background(func():
		if FileAccess.file_exists(file):
			box[0] = _read(FileAccess.get_file_as_bytes(file)))
	var there := true
	if box[0] == null:
		var line = _open(there_too, path, null, 70.0, PICTURE)
		while not line.step():
			await get_tree().process_frame
		there = line.code > 0
		if line.code == 200:
			var bytes: PackedByteArray = line.bytes
			await _in_background(func():
				box[0] = _read(bytes)
				# A drawn card under the name of a photo is only for the time being.
				if box[0] and (address.ends_with(".png") or bytes[0] != 0x89):
					var f := FileAccess.open(file + ".new", FileAccess.WRITE)
					if f:
						f.store_buffer(bytes)
						f.close()
						DirAccess.rename_absolute(file + ".new", file))
		_put_back(line)
	_loading -= 1
	var waiting = _pictures.get(address, [])
	if box[0] and art:
		await _in_background(func(): box[0] = _painting(box[0]))
	if box[0]:
		var made := ImageTexture.create_from_image(box[0])
		_pictures[address] = made
		_tries.erase(address)
		if waiting is Array:
			for done in waiting:
				if done.is_valid():
					done.call(made)
	elif not there and mine == _round and int(_tries.get(address, 0)) < 8:
		_tries[address] = int(_tries.get(address, 0)) + 1 # the connection was lost: once more later
		await _rest(1.5)
		_queue.append(address)
	else:
		_pictures.erase(address)
	_next_picture()


static func _painting(card: Image) -> Image:
	var size := Vector2(card.get_size())
	var cut := card.get_region(Rect2i(Rect2(PAINTING.position * size, PAINTING.size * size)))
	cut.generate_mipmaps()
	return cut


func _in_background(work: Callable) -> void:
	var job := WorkerThreadPool.add_task(work)
	while not WorkerThreadPool.is_task_completed(job):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(job)


static func _read(bytes: PackedByteArray) -> Image:
	var size := _size(bytes)
	if size.x < 1 or size.y < 1 or size.x > 3000 or size.y > 3000:
		return null
	var image := Image.new()
	var bad := image.load_png_from_buffer(bytes) if bytes[0] == 0x89 else image.load_jpg_from_buffer(bytes)
	if bad != OK:
		return null
	image.generate_mipmaps()
	return image


## How large a picture says it is, before anything is unpacked: a small file may hide a huge picture.
static func _size(b: PackedByteArray) -> Vector2i:
	if b.size() > 24 and b[0] == 0x89 and b[1] == 0x50:
		return Vector2i(b[16] << 24 | b[17] << 16 | b[18] << 8 | b[19], b[20] << 24 | b[21] << 16 | b[22] << 8 | b[23])
	if b.size() < 24 or b[0] != 0xFF or b[1] != 0xD8:
		return Vector2i.ZERO
	var i := 2
	while i + 9 < b.size():
		if b[i] != 0xFF:
			return Vector2i.ZERO
		var kind := b[i + 1]
		if kind == 0xFF:
			i += 1
		elif kind >= 0xC0 and kind <= 0xCF and not kind in [0xC4, 0xC8, 0xCC]:
			return Vector2i(b[i + 7] << 8 | b[i + 8], b[i + 5] << 8 | b[i + 6])
		else:
			i += 2 + (b[i + 2] << 8 | b[i + 3])
	return Vector2i.ZERO


## Throws the oldest pictures away when there are too many.
static func _tidy(folder: String) -> void:
	var all := []
	var total := 0
	for name in DirAccess.get_files_at(folder):
		var f := FileAccess.open(folder + "/" + name, FileAccess.READ)
		if f:
			all.append([FileAccess.get_modified_time(folder + "/" + name), f.get_length(), name])
			total += f.get_length()
	if total <= SHELF:
		return
	all.sort()
	for a in all:
		DirAccess.remove_absolute(folder + "/" + a[2])
		total -= a[1]
		if total < SHELF * 0.8:
			return
