extends "res://src/test.gd"
## Practice for the menu and for playing with friends, through the same buttons you press. Only with VC_LOBBY set.
## VC_LOBBY=host   opens a table (VC_SEATS=ai,human,ai) and writes the invite to VC_INVITE. VC_ADDRESS is what playit.gg would give.
## VC_LOBBY=join   takes the invite from VC_INVITE, chooses a deck and plays. VC_LOBBY=again: back to the seat of the last time.
## VC_LOBBY=menu   takes pictures of every page.
## VC_KICK=1       (host) sends the first friend away once. VC_GIVE_UP=1 (host) presses "Let them give up" when it is offered.

var _friends
var _began := false
var _connected := true
var _shot_report := false


func _observe(_update: Dictionary) -> void:
	if Forge.state.is_empty(): return
	if Forge.hosting:
		var online := bool(Forge.state.players[1].get("connected", true))
		if online != _connected:
			_connected = online
			print("GUEST_CONNECTED ", online, " turn ", Forge.state.turn)
			_shoot("rejoined" if online else "disconnected", 0.8)
	if not _shot_report and int(Forge.state.turn) >= 3 and OS.has_environment("ATELIER_REPORT_TEST"):
		_shot_report = true
		_hud.save_report()
	if int(Forge.state.turn) >= 3 and OS.get_environment("VC_LOBBY") == "join" and OS.has_environment("ATELIER_REJOIN_TEST") and Forge.prompt().get("kind","wait") != "wait":
		print("TEST GUEST EXIT ", Forge.state.turn, " latency ", Forge.latency())
		set_process(false)
		# Shut down the test window without an explicit leave or crash-marker cleanup.
		_main._closing = true
		get_tree().root.propagate_notification(NOTIFICATION_WM_CLOSE_REQUEST)
		await get_tree().create_timer(0.25).timeout
		get_tree().quit(0)



func _ready() -> void:
	_main = get_parent()
	_hud = _main.hud
	_friends = _main.menu.friends
	var a := OS.get_environment("VC_TEST").split(",")
	_end = float(a[0])
	_rng.seed = int(a[1])
	var b := OS.get_environment("VC_SHOTS").split(",", false)
	if not b.is_empty():
		_folder = b[0]
		_shots = Array(b.slice(1)).map(func(x): return float(x))
	_hud.said.connect(func(t): _refused[t] = _refused.get(t, 0) + 1)
	Forge.failed.connect(func(why): print("PROBLEM failed: ", why); _finish())
	Forge.link.connect(func(t): if t != "" or _began: _tell("link: " + t))
	Forge.left.connect(func(t): _tell("left: " + t); _finish())
	Forge.entered.connect(func(): _began = true; _tell("in the game"))
	Forge.entered.connect(_compare)
	Forge.changed.connect(_observe)
	Forge.lobby_changed.connect(func(): _tell("lobby: " + str(Forge.lobby.get("seats", []).map(func(s): return "%s/%s/%s%s" % [s.name, s.commander, "ready" if s.ready else "-", "" if s.connected else "/gone"]))))
	match OS.get_environment("VC_LOBBY"):
		"host": _host()
		"join": _join()
		"again": _again()
		"recover":
			if await _until(func(): return _began, 90, "automatic return to seat"):
				_tell("AUTO RETURN seat %d latency %d" % [int(Forge.lobby.you), Forge.latency()])
		"menu": _pages()


func _tell(text: String) -> void:
	print("%6.1f %s" % [Time.get_ticks_msec() / 1000.0, text])


func _until(what: Callable, seconds: float, name: String) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while not what.call():
		if Time.get_ticks_msec() > end:
			print("PROBLEM waited too long for ", name)
			_finish()
			return false
		await get_tree().create_timer(0.1).timeout
	return true


func _own_decks() -> bool:
	return not Forge.decks.is_empty()


func _host() -> void:
	if not await _until(_own_decks, 90, "Forge"): return
	_main.menu.open("host")
	_friends._name.text = "Hanna"
	var seats := OS.get_environment("VC_SEATS").split(",")
	for i in 3: _friends._kinds[i].selected = 0 if seats[i] == "human" else 1
	_friends._show_kinds()
	_main.menu._speed.selected = 3
	_friends._way.selected = maxi(0, _friends.WAYS.find(OS.get_environment("VC_WAY")))
	await _friends._open()
	if not Forge.hosting:
		print("PROBLEM the table did not open: ", _friends._host_said.text)
		return _finish()
	if not await _until(func(): return is_instance_valid(_friends._address), 5, "the help"): return
	_friends._address.text = OS.get_environment("VC_ADDRESS") if OS.has_environment("VC_ADDRESS") else "127.0.0.1:%d" % Forge.door()
	_friends._show_line()
	_tell("Opened local UDP port %d" % Forge.door())
	var f := FileAccess.open(OS.get_environment("VC_INVITE"), FileAccess.WRITE)
	f.store_string(_friends._line.text)
	f.close()
	if OS.has_environment("VC_KICK"):
		if not await _until(func(): return _place_of_friend() > 0, 120, "a friend to send away"): return
		_tell("sends away place %d" % _place_of_friend())
		await Forge.kick(_place_of_friend())
	if not await _until(func(): return _friends._start.visible and not _friends._start.disabled, 120, "friends who are ready"): return
	await _shoot("room_host_ready", 0.5)
	_friends._start.pressed.emit()
	if OS.has_environment("VC_GIVE_UP"):
		if not await _until(func(): return _main._band.visible, 120, "a lost friend"): return
		_tell("band: %s [%s]" % [_main._band_text.text, _main._band_button.text])
		await _shoot("band", 0.3)
		_main._band_button.pressed.emit()
		await get_tree().create_timer(3).timeout
		_tell("after giving up: band %s, lost %s, turn %s" % [_main._band.visible, str(Forge.state.players.map(func(p): return p.lost)), Forge.state.get("turn")])


## Does the game seat everybody as the lobby did? One line of JSON, for the check with both sides.
func _compare() -> void:
	await get_tree().create_timer(8).timeout
	if Forge.state.is_empty() or Forge.lobby.is_empty(): return
	print("SEATS ", JSON.stringify({you = int(Forge.lobby.get("you", 0)),
		lobby = Forge.lobby.seats.map(func(s): return [s.name, s.kind == "human"]),
		state = Forge.state.players.map(func(p): return [p.name, int(p.place), p.human, p.connected])}))


func _place_of_friend() -> int:
	var seats: Array = Forge.lobby.get("seats", [])
	for i in range(1, seats.size()):
		if seats[i].kind == "human" and seats[i].name != "": return i
	return -1


func _join() -> void:
	var file := OS.get_environment("VC_INVITE")
	if not await _until(func(): return FileAccess.file_exists(file), 120, "the invite"): return
	if not await _until(_own_decks, 90, "Forge"): return
	_main.menu.open("join")
	_friends._join_name.text = OS.get_environment("VC_NAME") if OS.has_environment("VC_NAME") else "Fenna"
	for wrong in ([] if OS.has_environment("ATELIER_REJOIN_TEST") else ["hello", "127.0.0.1:1 ABCDEF", FileAccess.get_file_as_string(file).left(-3)]):
		_friends._paste.text = wrong
		await _friends._join()
		_tell("\"%s\" -> %s" % [wrong, _friends._join_said.text])
	_friends._paste.text = FileAccess.get_file_as_string(file)
	await _friends._join()
	if not Forge.guest:
		print("PROBLEM could not join: ", _friends._join_said.text)
		return _finish()
	_tell("joined, %d decks at the table" % Forge.table_decks.size())
	if not await _until(func(): return not Forge.lobby.get("seats", []).is_empty(), 10, "the lobby"): return
	await _shoot("room_friend", 0.5)
	var own := Forge.decks.filter(func(d): return d.own)
	if own.is_empty(): await _friends._tell({deck = Forge.table_decks[_rng.randi() % Forge.table_decks.size()].id})
	else: await _friends._tell({list = Forge.deck_text(own[0].id), listName = own[0].name})
	await _friends._toggle_ready()


func _again() -> void:
	if not await _until(func(): return _main.menu._items.seat.visible, 90, "the button for the old seat"): return
	_main.menu._items.seat.pressed.emit()
	if not await _until(func(): return _began, 30, "the seat"): _tell(_friends._join_said.text)


func _pages() -> void:
	if not await _until(_own_decks, 90, "Forge"): return
	var menu: Menu = _main.menu
	_friends._name.text = "Hanna"
	for page in ["", "alone", "friends", "host", "join", "decks", "settings"]:
		menu.open(page)
		await _shoot("menu_" + (page if page != "" else "home"), 1.6 if page in ["", "alone", "decks"] else 0.4)
	menu.open("alone")
	menu._deck_button.pressed.emit()
	await _shoot("menu_pick", 1.2)
	menu.shut()
	menu.open("host")
	_friends._preset(2)
	await _friends._open()
	if await _until(func(): return not Forge.lobby.get("seats", []).is_empty(), 10, "the lobby"):
		_friends._address.text = "stallion-chicago.tun.ply.gg:36632"
		_friends._show_line()
		await _shoot("menu_room", 0.6)
		_friends._explain()
		await _shoot("menu_help", 0.4)
		menu.shut()
	_finish()
