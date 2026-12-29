extends Node
## The part of the menu for playing with friends: host or join, the waiting room, and the help for playit.gg.

const Seats = preload("res://src/lobby_seats.gd")
const PAGES := ["friends", "host", "join", "room"]
const WAYS := ["internet", "home", "tcp"]
const WAY_NAMES := ["Over the internet, with playit.gg (free)", "In the same home or network", "Over the internet, with a TCP tunnel (playit.gg Premium or your own)"]
const TUNNELS := "https://playit.gg/account/tunnels"

var menu
# Host
var _name: LineEdit
var _deck_button: Button
var _kinds: Array = []             ## OptionButton per seat: 0 friend, 1 computer
var _computers: Array = []
var _friend_words: Array = []
var _way: OptionButton
var _open_button: Button
var _host_said: Label
# Join
var _paste: TextEdit
var _join_name: LineEdit
var _join_button: Button
var _join_said: Label
var _joining := false
# The waiting room
var _title: Label
var _state: Label
var _seats
var _help := VBoxContainer.new()
var _address: LineEdit
var _copy: Button
var _line: Label
var _start: Button
var _ready_button: Button
var _leave: Button
var _my_deck := "random"
var _was := []
var _reached := ""                 ## the help on show, so that it is only built when it changes


func _init(of) -> void:
	menu = of


func _ready() -> void:
	_first_page()
	_host_page()
	_join_page()
	_room_page()
	Forge.lobby_changed.connect(_show_room)


## The page to show for "Play with friends".
func where() -> String:
	return "room" if Forge.at_table() else "friends"


func opened(page: String) -> void:
	if page == "host":
		_name.text = _name.text if _name.text != "" else str(Forge.kept("name", ""))
		show_deck()
	elif page == "join":
		_join_name.text = _join_name.text if _join_name.text != "" else str(Forge.kept("name", ""))
		_look_at_clipboard()
	elif page == "room":
		_show_room()


func fill() -> void:
	show_deck()
	for a in _computers:
		menu.show_deck(a.button, Forge.decks, a.deck)


func show_deck() -> void:
	menu.show_deck(_deck_button, Forge.decks, menu.deck())


func busy(on: bool) -> void:
	_open_button.disabled = on


func somebody() -> bool:
	return Forge.lobby.get("seats", []).any(func(s): return s.place > 0 and s.kind == "human" and s.name != "" and s.connected)


# ---- Host or join ----

func _first_page() -> void:
	var v: VBoxContainer = menu.page("friends", "Play with friends", "Two to four people at one table, computers in the seats that are left. Only one of you hosts: Forge runs on that computer, and the others join with an invite.")
	v.add_child(menu._space(10))
	var both: HBoxContainer = menu.row(v, [], 20)
	for what in [
		["Host a table", "You choose who sits where, how strong the computers are, and send your friends an invite. Your computer does the work, so host on the stronger one.", "Host", "host"],
		["Join a table", "A friend has sent you an invite, one line of text. Paste it, choose a deck and sit down.", "Join", "join"]]:
		var p := PanelContainer.new()
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		p.add_theme_stylebox_override("panel", UI.box(Color(0.07, 0.08, 0.14, 0.95), Color(UI.GOLD, 0.4), 12, 24))
		both.add_child(p)
		var c := VBoxContainer.new()
		c.add_theme_constant_override("separation", 14)
		p.add_child(c)
		c.add_child(UI.label(what[0], 25, UI.TEXT))
		var w: Label = menu.words(what[1])
		w.custom_minimum_size.y = 110
		w.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		c.add_child(w)
		c.add_child(menu.big(what[2], func(): menu.open(what[3])))


# ---- Host ----

func _host_page() -> void:
	var v: VBoxContainer = menu.page("host", "Host a table")
	var presets: HBoxContainer = menu.row(v, [UI.label("Quick choice", 17, UI.DIM)])
	for p in [["2 players + 2 computers", 1], ["3 players + 1 computer", 2], ["4 players", 3]]:
		presets.add_child(UI.button(p[0], func(): _preset(p[1])))
	_seats = null
	var table := Seats.new()
	v.add_child(table)
	_name = menu.field("Your name", 14)
	table.slots[0].add_child(_name)
	_deck_button = menu.deck_button(func(): menu.pick_deck("Your deck", Forge.decks, menu.deck(), menu.use_deck))
	table.slots[0].add_child(_deck_button)
	var was = Forge.kept("table", [])
	for i in 3:
		var before: Dictionary = was[i] if was is Array and i < was.size() and was[i] is Dictionary else {}
		var kind: OptionButton = menu.choice(["Friend", "Computer"], 1 if before.get("kind", "human" if i == 1 else "ai") == "ai" else 0, func(_i): _show_kinds())
		table.slots[i + 1].add_child(kind)
		_kinds.append(kind)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 7)
		table.slots[i + 1].add_child(box)
		var a: Dictionary = menu.computer(box, i, before if before.get("name", "") != "" else {})
		a.box = box
		_computers.append(a)
		var hint: Label = menu.words("Chooses a name and a deck when joining.", 15)
		table.slots[i + 1].add_child(hint)
		_friend_words.append(hint)
	_show_kinds()
	v.add_child(menu._space())
	_way = menu.choice(WAY_NAMES, maxi(0, WAYS.find(Forge.kept("way", "internet"))))
	menu.row(v, [UI.label("How do your friends reach you?"), _way])
	_open_button = menu.big("Open the table", _open)
	_host_said = menu.words("")
	menu.foot(v, [_open_button, UI.button("Back", func(): menu.open("friends")), _host_said])


## This many friends. Two sit across from each other.
func _preset(friends: int) -> void:
	for i in 3:
		_kinds[i].selected = 0 if i in [[1], [0, 1], [0, 1, 2]][friends - 1] else 1
	_show_kinds()


func _show_kinds() -> void:
	for i in 3:
		var ai: bool = _kinds[i].selected == 1
		_computers[i].box.visible = ai
		_friend_words[i].visible = not ai


func _open() -> void:
	var name := _name.text.strip_edges()
	if name == "":
		_say(_host_said, "Type your name first, so that your friends see who you are.", true)
		_name.grab_focus()
		return
	var seats := []
	var keep := []
	for i in 3:
		var a: Dictionary = Menu.of_computer(_computers[i])
		a.kind = "ai" if _kinds[i].selected == 1 else "human"
		keep.append(a)
		seats.append(a if a.kind == "ai" else {kind = "human"})
	if not seats.any(func(s): return s.kind == "human"):
		_say(_host_said, "Give at least one seat to a friend. For a game without friends, choose Play alone.", true)
		return
	Forge.keep("table", keep)
	Forge.keep("name", name)
	Forge.keep("way", WAYS[_way.selected])
	await _open_with({name = name, deck = menu.deck(), pace = menu.pace(), seats = seats})


## The saved game: friends take the seats they had, by name.
func open_saved() -> void:
	menu.open("host")
	await _open_with({saved = true, pace = menu.pace()})


func _open_with(what: Dictionary) -> void:
	_say(_host_said, "Opening the table…")
	_open_button.disabled = true
	var why: String = await Forge.open_table(what, WAYS[_way.selected])
	_open_button.disabled = false
	_say(_host_said, why, true)
	if why == "":
		_was = []
		_reached = ""
		menu.fill(false)
		menu.open("room")


# ---- Join ----

func _join_page() -> void:
	var v: VBoxContainer = menu.page("join", "Join a table", "Ask the host for the invite. It is one line, such as\nVirtual Commander: name.tun.ply.gg:12345 ABC234-K7QM2XWPL4TRB5CE")
	v.add_child(UI.label("Invite", 19, UI.GOLD))
	_paste = TextEdit.new()
	_paste.custom_minimum_size.y = 84
	_paste.placeholder_text = "Paste the invite here"
	_paste.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_paste.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var paste := UI.button("Paste", func(): _paste.text = DisplayServer.clipboard_get().left(500))
	paste.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	menu.row(v, [_paste, paste])
	v.add_child(UI.label("Your name", 19, UI.GOLD))
	_join_name = menu.field("Your name", 14)
	_join_name.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_join_name.custom_minimum_size.x = 340
	_join_name.text_submitted.connect(func(_t): _join())
	v.add_child(_join_name)
	v.add_child(menu.words("You choose your deck after you sit down: one of the host's ready-made ones, or one of your own from this computer.", 16))
	v.add_child(menu._space(8))
	_join_button = menu.big("Join", _join)
	_join_said = menu.words("", 18)
	menu.row(v, [_join_button, UI.button("Back", _stop_joining)], 16)
	v.add_child(_join_said)


## An invite that was just copied needs no pasting.
func _look_at_clipboard() -> void:
	if _paste.text.strip_edges() != "" or not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD) or not DisplayServer.clipboard_has():
		return
	var text := DisplayServer.clipboard_get().left(500)
	if text.contains("Virtual Commander:") and not Forge.read_invite(text).has("error"):
		_paste.text = text.strip_edges()
		_say(_join_said, "This is the invite you have copied.")


func _stop_joining() -> void:
	if _joining:
		await Forge.leave_table()
	menu.open("friends")


func _join() -> void:
	if _joining:
		return
	var where: Dictionary = Forge.read_invite(_paste.text)
	var name := _join_name.text.strip_edges()
	if where.has("error"):
		_say(_join_said, where.error, true)
	elif name == "":
		_say(_join_said, "Type your name first.", true)
		_join_name.grab_focus()
	else:
		Forge.keep("name", name)
		var old: Dictionary = Forge.old_seat()
		var same: bool = not old.is_empty() and old.host == where.host and int(old.port) == int(where.port) and old.code == where.code
		await _sit(where, name, str(old.token) if same else "")


## Back to the seat you had, also after the game was closed.
func sit_down_again() -> void:
	var old: Dictionary = Forge.old_seat()
	if old.is_empty():
		return
	menu.open("join")
	_paste.text = "%s:%d %s%s" % [old.host, int(old.port), old.code, "-" + old.finger if old.finger != "" else ""]
	_join_name.text = str(old.name)
	await _sit({host = old.host, port = int(old.port), code = old.code, finger = old.finger}, str(old.name), str(old.token))


func _sit(where: Dictionary, name: String, token: String) -> void:
	_joining = true
	_join_button.disabled = true
	_say(_join_said, "Knocking at the host's door…")
	var why: String = await Forge.join_table(where, name, token)
	_joining = false
	_join_button.disabled = false
	_say(_join_said, "" if why == "Stopped." else why, true)
	menu.fill(false)
	if why == "":
		_my_deck = "random"
		_was = []
		_reached = ""
		menu.open("room")


# ---- The waiting room ----

func _room_page() -> void:
	var v: VBoxContainer = menu.page("room", "Your table")
	_title = v.get_node("Title")
	_state = menu.words("", 18, UI.TEXT)
	v.add_child(_state)
	_seats = Seats.new(330, 116)
	v.add_child(_seats)
	_help.add_theme_constant_override("separation", 10)
	v.add_child(_help)
	v.add_child(menu._space())
	_start = menu.big("Start the game", _begin)
	_ready_button = menu.big("I am ready", _toggle_ready)
	_leave = UI.button("", _go_away, Menu.NO)
	menu.foot(v, [_start, _ready_button, menu._space(), _leave])


func _show_room() -> void:
	if not Forge.at_table():
		if menu.shown() == "room":
			menu.open("friends")
		return
	var host := Forge.hosting
	var list: Array = Forge.lobby.get("seats", [])
	var you := int(Forge.lobby.get("you", 0))
	_start.visible = host
	_ready_button.visible = not host
	_leave.text = "Close the table" if host else "Leave the table"
	_title.text = "Your table" if host else "%s's table" % list[0].name if not list.is_empty() else "The table"
	var missing := 0
	var not_ready := []
	var here := []
	for s in list:
		if s.kind == "human":
			if s.name == "" or not s.connected: missing += 1
			elif not s.ready: not_ready.append(s.name if s.place != you else "you")
			if s.name != "" and s.connected: here.append(s.name)
	_say_who_came(here)
	var playing: bool = str(Forge.lobby.get("game", "")) != "" and not Forge._over()
	if Forge.lobby.get("starting", false): _state.text = "Forge is shuffling and dealing…"
	elif playing: _state.text = "The game is running."
	elif list.is_empty(): _state.text = "One moment…"
	elif missing > 0: _state.text = "Waiting for %s to sit down." % ("a friend" if missing == 1 else "%d friends" % missing)
	elif not not_ready.is_empty(): _state.text = "Everybody is here. Not ready yet: %s." % ", ".join(not_ready)
	else: _state.text = "Everybody is ready." + ("" if host else " The host can start the game.")
	_start.disabled = missing > 0 or not not_ready.is_empty() or playing or list.is_empty() or Forge.lobby.get("starting", false)
	if you < list.size():
		_ready_button.text = "Not ready after all" if list[you].ready else "I am ready"
		UI.tint(_ready_button, Menu.GO if not list[you].ready else Color(0.2, 0.2, 0.26))
	_ready_button.disabled = playing
	_seats.paint(you)
	for s in list:
		_show_seat(s, (int(s.place) - you + 4) % 4, host, playing)
	_show_help(host, missing > 0)


func _show_seat(s: Dictionary, seat: int, host: bool, playing: bool) -> void:
	var v: VBoxContainer = _seats.slots[seat]
	UI.empty(v)
	var free: bool = s.kind == "human" and s.name == ""
	var name := UI.label("Free seat" if free else s.name, 21, UI.DIM if free else UI.TEXT)
	name.clip_text = true
	name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var state := ["Computer, " + Menu.LEVEL_NAMES[maxi(0, Menu.LEVELS.find(s.level))].to_lower(), UI.DIM] if s.kind == "ai" else ["waiting for a friend", UI.DIM] if free \
		else ["no connection", UI.BAD] if not s.connected else ["host", UI.DIM] if s.place == 0 else ["✓ ready", UI.GOOD] if s.ready else ["not ready yet", UI.GOLD]
	var top: HBoxContainer = menu.row(v, [name, UI.label(state[0], 15, state[1])])
	if host and seat > 0 and not Forge.lobby.get("saved", false):
		if s.kind == "human" and not free:
			var out := UI.button("✕", func(): _kick(s, playing))
			out.tooltip_text = "Send %s away" % s.name
			out.add_theme_font_size_override("font_size", 13)
			top.add_child(out)
	var mine := seat == 0
	var deck: String = s.commander if s.commander != "" else "Random deck" if s.get("random", false) or s.kind == "ai" else ""
	if mine and not playing and not Forge.lobby.get("saved", false):
		var b: Button = menu.deck_button(_choose_deck)
		b.text = deck if deck != "" else "Choose your deck"
		if deck == "": UI.tint(b, Menu.GO)
		v.add_child(b)
	elif deck != "":
		var l: Label = menu.words(deck, 16)
		l.max_lines_visible = 2
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		l.tooltip_text = deck
		l.mouse_filter = Control.MOUSE_FILTER_PASS
		v.add_child(l)
	if host and seat > 0 and not playing and not Forge.lobby.get("saved", false) and (free or s.kind == "ai"):
		var other := UI.button("Give it to the computer" if free else "Keep it for a friend", func():
			var a: Dictionary = Menu.of_computer(_computers[s.place - 1])
			a.kind = "ai"
			Forge.set_seat(s.place, a if free else {kind = "human"}))
		other.add_theme_font_size_override("font_size", 14)
		v.add_child(other)
	_seats.dim(seat, free)


## A sound and a line when somebody new sits down.
func _say_who_came(here: Array) -> void:
	if not _was.is_empty() and here.any(func(n): return not n in _was):
		menu.joined.emit()
	_was = here


func _choose_deck() -> void:
	if Forge.hosting:
		menu.pick_deck("Your deck", Forge.decks, menu.deck(), func(id):
			menu.use_deck(id)
			_tell({deck = id}))
		return
	# Your own decks from this computer are sent as a list; the ready-made ones are the host's.
	var own := Forge.decks.filter(func(d): return d.get("own", false))
	menu.pick_deck("Your deck: ★ are your own, the others belong to the host", own + Forge.table_decks, _my_deck, func(id):
		_my_deck = id
		if id.begins_with("own:"):
			var name := str(own.filter(func(d): return d.id == id)[0].name)
			_tell({list = Forge.deck_text(id), listName = name})
		else:
			_tell({deck = id}))


func _tell(what: Dictionary) -> void:
	var why: String = await Forge.tell_lobby(what)
	if why != "":
		menu.tell("That did not work", why)


func _toggle_ready() -> void:
	var you := int(Forge.lobby.get("you", 0))
	var list: Array = Forge.lobby.get("seats", [])
	if you >= list.size():
		return
	if list[you].commander == "" and not list[you].get("random", false):
		_choose_deck()
		return
	_ready_button.disabled = true
	await _tell({ready = not list[you].ready})
	_ready_button.disabled = false


func _kick(s: Dictionary, playing: bool) -> void:
	menu.sure("Send %s away?" % s.name, "%s gives up this game." % s.name if playing else "The seat is free again. The same invite still works.", "Send away", func(): Forge.kick(s.place))


func _begin() -> void:
	_start.disabled = true
	var why: String = await Forge.start_table()
	if why != "":
		menu.tell("Not yet", why)
	_show_room()


func _go_away() -> void:
	var host := Forge.hosting
	var out := func():
		await Forge.leave_table()
		menu.fill(false)
		menu.open("friends")
	if host and not somebody():
		out.call()
	else:
		menu.sure("Close the table?" if host else "Leave the table?", "Your friends are sent home. A running game stays saved." if host else "Your seat becomes free. In a running game you give up.", "Close it" if host else "Leave", out)


# ---- How friends get here ----

func _show_help(host: bool, wanted: bool) -> void:
	var now := "%s %s %d %s" % [host, Forge.lobby.get("way", _way_now()), Forge.door() if host else 0, wanted] if host else "friend"
	if now == _reached:
		return
	_reached = now
	var typed := _address.text if is_instance_valid(_address) else str(Forge.kept("address", ""))
	UI.empty(_help)
	if not host:
		_help.add_child(menu.words("Choose your deck, then press “I am ready”. The host starts the game when everybody is.", 17))
		return
	if not wanted:
		return
	var way := _way_now()
	_copy = UI.button("Copy invite", _copy_invite, Menu.GO)
	_line = menu.words("", 15)
	if way == "home":
		var at := addresses()
		_address = menu.field("This computer's address", 60, at[0] if not at.is_empty() else "")
		_help.add_child(menu.words("Copy the invite and send it to your friends. It works for everybody in the same home or network.", 17))
		if at.is_empty():
			_help.add_child(menu.words("This computer does not seem to be in a network.", 16, UI.BAD))
	else:
		var tcp := way == "tcp"
		_address = menu.field("Address from playit.gg, such as name.tun.ply.gg:12345", 120, typed)
		_address.text_changed.connect(func(_t): _show_line())
		var once: HBoxContainer = _step("1", "Only the first time: on playit.gg make a tunnel of the type %s that leads to 127.0.0.1, port %d." % ["Custom TCP" if tcp else "Custom UDP", Forge.door()])
		once.add_child(UI.button("How?", _explain))
		once.add_child(UI.button("Open website", func(): OS.shell_open(TUNNELS)))
		if playit() != "":
			once.add_child(UI.button("Open playit", _open_playit))
		if not tcp and Forge.door() != 36777:
			_help.add_child(menu.words("Port 36777 is taken on this computer, so it is %d this time. Change it in your tunnel too, or close the other program and open the table again." % Forge.door(), 16, UI.GOLD))
		var here: HBoxContainer = _step("2", "Start playit, and paste the address of the tunnel:")
		here.add_child(_address)
	var send: HBoxContainer = _step("3" if way != "home" else "→", "Send the invite to your friends:")
	_line.size_flags_stretch_ratio = 2.6
	send.add_child(_line)
	send.add_child(_copy)
	_show_line()


func _way_now() -> String:
	return WAYS[_way.selected]


func _step(number: String, text: String) -> HBoxContainer:
	var n := UI.label(number, 20, UI.GOLD)
	n.custom_minimum_size.x = 22
	return menu.row(_help, [n, menu.words(text, 17, UI.TEXT)])


## The whole address with its port, or nothing.
func _where() -> String:
	if _way_now() == "home":
		return "%s:%d" % [_address.text.strip_edges(), Forge.door()] if _address.text.strip_edges() != "" else ""
	var r: Dictionary = Forge.read_invite(_address.text + " AAAAAA")
	return "" if r.has("error") else "%s:%d" % [r.host, r.port]


func _show_line() -> void:
	var at := _where()
	_copy.disabled = at == ""
	_copy.text = "Copy invite"
	_line.text = Forge.invite(at) if at != "" else "" if _address.text == "" else "The address needs the number at the end, such as :12345."


func _copy_invite() -> void:
	if _way_now() != "home":
		Forge.keep("address", _address.text.strip_edges())
	DisplayServer.clipboard_set(Forge.invite(_where()))
	_copy.text = "Copied ✓"


func _explain() -> void:
	var tcp := _way_now() == "tcp"
	var text := "playit.gg gives your game an address on the internet, without changes to your router. An account is needed only by you, not by your friends.\n\n" \
		+ "1.  Install playit (Linux: packages.playit.gg) and start it. It shows a link: open it and sign in, so that playit knows this computer.\n" \
		+ "2.  On the website choose Tunnels, then New Tunnel. Take %s. Port your program uses: %d.\n" % ["Custom TCP (needs Premium)" if tcp else "Custom UDP", Forge.door()] \
		+ "3.  In the tunnel's Origin Configuration the Local IP is 127.0.0.1 and Proxy Protocol is None.\n" \
		+ "4.  Copy the address of the tunnel into the field here. It stays the same next time.\n\n" \
		+ "Keep playit running while you play. More in docs/FRIENDS.md."
	menu.tell("playit.gg, once", text)


## Where playit is on this computer, if it is.
static func playit() -> String:
	for folder in OS.get_environment("PATH").split(":", false):
		if folder.begins_with("/") and FileAccess.file_exists(folder + "/playit"):
			return folder + "/playit"
	return ""


## playit is a program for a terminal. Only opened when you press the button.
func _open_playit() -> void:
	for t in [["konsole", "-e"], ["gnome-terminal", "--"], ["ptyxis", "--"], ["kitty"], ["alacritty", "-e"], ["foot"], ["xfce4-terminal", "-x"], ["xterm", "-e"]]:
		for folder in OS.get_environment("PATH").split(":", false):
			if folder.begins_with("/") and FileAccess.file_exists(folder + "/" + t[0]):
				OS.create_process(folder + "/" + t[0], t.slice(1) + [playit()])
				return
	menu.tell("Open playit", "I found no terminal to open playit in. Open one yourself and type: playit")


## This computer's addresses in the home network, without those of virtual machines and the like.
static func addresses() -> Array:
	var out := []
	for card in IP.get_local_interfaces():
		var n := str(card.name)
		if ["lo", "docker", "virbr", "br-", "veth", "tun", "wg", "tailscale", "zt", "vmnet"].any(func(x): return n.begins_with(x)):
			continue
		for a: String in card.addresses:
			if a.begins_with("192.168.") or a.begins_with("10.") or a.begins_with("172."):
				out.append(a)
	return out


func _say(l: Label, text: String, bad := false) -> void:
	l.text = text
	l.add_theme_color_override("font_color", UI.BAD if bad else UI.DIM)
