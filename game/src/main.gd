extends Node3D
## Puts the parts together: the table, the panels, the menu, the sound and what you chose in the settings.

const SHOW_LOST := 6000            ## milliseconds before the host is offered to let a lost friend give up

var table := Table.new()
var hud := Hud.new()
var menu := Menu.new()
var audio := Audio.new()
var _set := {full = true, quality = 2}
var _wanted := {}                  ## the last game alone, for "Play again"
var _now := {}                     ## what the sounds are made from: the state before this one
var _sounded: Array = []
var _calm := false
var _band := PanelContainer.new()  ## trouble with the connection, over everything
var _band_text := UI.label("", 18)
var _band_button: Button
var _link := ""
var _lost := {}                    ## place -> since when a friend is gone


var _closing := false


func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_CLOSE_REQUEST or _closing or not is_inside_tree(): return
	_closing = true
	if Forge.guest: Forge.keep("recover_game", "")
	# Give the audio thread time to release its looping stream before engine teardown.
	get_tree().paused = true
	await get_tree().create_timer(0.2, true, false, true).timeout
	get_tree().quit(42 if menu.update_ready else 0)


func _ready() -> void:
	get_tree().auto_accept_quit = false
	add_child(audio)
	add_child(table)
	hud.table = table
	add_child(hud)
	hud.reader.inspected.connect(func(): audio.play("page"))
	add_child(menu)
	menu.settings_page(audio.settings_panel())
	_make_band()
	hud.visible = false
	table.clicked.connect(hud.on_card)
	table.heavy_landed.connect(func(): audio.play("impact"))
	table.pointed.connect(hud.show_large)
	table.pile_opened.connect(hud.show_pile)
	hud.leave.connect(_to_menu)
	hud.again.connect(_again)
	menu.back.connect(_to_game)
	menu.start.connect(_start)
	menu.lead.connect(func(on): table.lead.show_cards(menu.leaders() if on else [], on and not table.playing))
	menu.setting.connect(_change)
	menu.joined.connect(func(): audio.play("join"))
	Forge.entered.connect(_on_enter)
	Forge.changed.connect(_on_change)
	Forge.failed.connect(menu.trouble)
	Forge.ready_to_play.connect(_ready_for_table)
	Forge.left.connect(func(_why): _to_menu())
	Forge.link.connect(func(text): _link = text; _show_band())
	get_tree().node_added.connect(func(n): if n is BaseButton: n.pressed.connect(func(): audio.play("click")))
	for b in find_children("*", "BaseButton", true, false):
		b.pressed.connect(func(): audio.play("click"))
	for k in _set:
		_change(k, Forge.kept(k, _set[k]), false)
	menu.options.full.set_pressed_no_signal(_set.full)
	menu.options.quality.selected = _set.quality
	menu.fill(false)
	menu.wait("Starting Forge. This takes a few seconds…")
	_calm = OS.has_environment("VC_TEST")
	if OS.has_environment("VC_LOBBY"):
		add_child(load("res://src/lobby_test.gd").new())
	elif OS.has_environment("VC_TEST"):
		add_child(load("res://src/test.gd").new())


func _ready_for_table() -> void:
	menu.fill(false)
	# Only a guest whose process stopped during a live, certificate-pinned game.
	if Forge.kept("recover_game", "") == "" or Forge.old_seat().get("finger", "") == "": return
	if OS.has_environment("VC_TEST") and OS.get_environment("VC_LOBBY") != "recover": return
	Forge.keep("recover_game", "")
	await menu.friends.sit_down_again()


func _change(name: String, value, keep := true) -> void:
	match name:
		"full":
			if DisplayServer.get_name() != "headless":
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if value else DisplayServer.WINDOW_MODE_WINDOWED)
		"quality": table.quality(value)
		"pace":
			if Forge.game != "" and not Forge.guest:
				hud.set_pace(value)
			return
	_set[name] = value
	if keep:
		Forge.keep(name, value)


func _start(wanted: Dictionary) -> void:
	if Forge.at_table() and menu.friends.somebody():
		menu.sure("Leave your friends?", "A game alone closes the table with your friends." if Forge.hosting else "A game alone gives up your seat at the friend's table.", "Play alone", func(): _really_start(wanted))
	else:
		await _really_start(wanted)


func _really_start(wanted: Dictionary) -> void:
	menu.wait("Shuffling…")
	var why := await Forge.start(wanted)
	menu.wait("")
	if why != "":
		menu.trouble(why)
	elif not wanted.get("saved", false):
		_wanted = wanted


## "Play again": the same players once more, or back to the waiting room with friends.
func _again() -> void:
	if Forge.at_table() or _wanted.is_empty():
		_to_menu()
		menu.open("friends" if Forge.at_table() else "alone")
	else:
		_really_start(_wanted)


func _on_enter() -> void:
	table.clear()
	table.focus(0)
	hud.reset()
	_now = {}
	_lost = {}
	_to_game()


func _to_game() -> void:
	menu.shut()
	menu.visible = false
	hud.visible = true
	table.playing = true


func _to_menu() -> void:
	table.forget_pointer()
	table.playing = false
	menu.visible = true
	hud.visible = false
	menu.open("friends" if Forge.at_table() else "")
	_fill()
	var r := await Forge.ask_own("/v1/hello")
	if r.get("ok", false):
		Forge.hello = r
		_fill()


func _fill() -> void:
	menu.fill(Forge.game != "" and not Forge.state.is_empty() and not Forge.state.over and not Forge.state.get("crashed", false))


# ---- Trouble with the connection ----

func _make_band() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	var root := Control.new()
	root.theme = UI.theme()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)
	_band.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_band.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_band.offset_top = 64
	_band.offset_bottom = 64
	_band.add_theme_stylebox_override("panel", UI.box(Color(0.25, 0.08, 0.06, 0.96), UI.BAD, 10, 12))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	_band_button = UI.button("", _on_band)
	h.add_child(_band_text)
	h.add_child(_band_button)
	_band.add_child(h)
	_band.visible = false
	root.add_child(_band)


func _show_band() -> void:
	var gone := -1
	if Forge.hosting and not Forge.state.is_empty() and not Forge.state.over:
		for p in Forge.state.players:
			var place := int(p.get("place", 0))
			if place > 0 and p.get("human", false) and not p.get("connected", true) and not p.lost:
				if not _lost.has(place): _lost[place] = Time.get_ticks_msec()
				if Time.get_ticks_msec() - _lost[place] <= SHOW_LOST or gone > 0: continue
				gone = place
				_band_text.text = "%s has lost the connection. The seat is kept, and the game waits." % p.name
				_band_button.text = "Let them give up"
				_band_button.set_meta("kick", place)
			else:
				_lost.erase(place)
	if _link != "":
		_band_text.text = _link
		_band_button.text = "Leave the table"
		_band_button.set_meta("kick", -1)
	_band.visible = _link != "" or gone > 0
	_band.reset_size()


func _on_band() -> void:
	var place := int(_band_button.get_meta("kick", -1))
	if place > 0:
		await Forge.kick(place)
	else:
		await Forge.leave_table()
		_to_menu()


func _process(_delta: float) -> void:
	if not _lost.is_empty():
		_show_band()


# ---- What you hear ----

func _on_change(update: Dictionary) -> void:
	table.show_state()
	hud.show_state(update)
	_show_band()
	_listen(Forge.state)


## At full speed the computers do more in a second than anybody wants to hear.
func _sound(name: String) -> void:
	var now := Time.get_ticks_msec()
	_sounded = _sounded.filter(func(t): return now - t < 1000)
	if _sounded.size() < (3 if _calm or hud.pace == 0 else 8) or name in ["your_turn", "win", "lose","response","incoming","heavy","attack","block","damage"]:
		_sounded.append(now)
		audio.play(name)


func _listen(s: Dictionary) -> void:
	var new := {zones = {}, stack = {}, tapped = {}, asks = Forge.prompt().get("kind","wait")!="wait", life = s.players.map(func(p): return int(p.life)), active = int(s.active), over = s.over, attack = false, incoming = false, block = false, turn = s.turn, hits = {}}
	for h in Forge.cards:
		var c: Dictionary = Forge.cards[h]
		new.zones[h] = c.zone
		if c.get("tapped",false): new.tapped[h]=true
		if c.has("attacks"):
			new.attack = true
			if not c.has("defenderCard") and str(c.attacks)=="0": new.incoming = true
		if c.has("blocks"): new.block = true
		if c.has("dmg"): new.hits[h] = int(c.dmg)
	for item in s.get("stack", []):
		new.stack[str(item.get("id",item.get("text","")))] = item.get("spell",false)
	var old := _now
	_now = new
	if old.is_empty():
		return
	var heard := {}
	for h in new.zones:
		var was: String = old.zones.get(h, "")
		if was == new.zones[h]:
			if new.tapped.has(h) and not old.tapped.has(h): heard.tap = true
			continue
		var c: Dictionary = Forge.cards[h]
		if c.zone=="battlefield": heard.arrive = true
		elif was=="battlefield" and c.zone in ["exile","hand"]: heard.lift = true
		elif c.zone=="hand": heard.card = true
		if new.zones[h] == "battlefield" and c.get("cmd", false): heard.commander = true
		if was == "battlefield" and new.zones[h] == "graveyard" and c.get("kind", "") == "creature": heard.death = true
	for k in new.stack:
		if not old.stack.has(k): heard["spell" if new.stack[k] else "trigger"] = true
	if new.incoming and (not old.incoming or old.turn != new.turn): heard.incoming = true
	elif new.attack and (not old.attack or old.turn != new.turn): heard.attack = true
	if new.block and (not old.block or old.turn != new.turn): heard.block = true
	for h in new.hits:
		if new.hits[h] > old.hits.get(h,0): heard.damage = true
	for i in 4:
		if old.life[i]-new.life[i] >= Fx.HEAVY_LOSS: heard.heavy = true
		elif new.life[i] < old.life[i]: heard.damage = true
		elif new.life[i]>old.life[i]: heard.gain = true
	if new.asks and not old.asks and new.active>0 and not s.over: _sound("response")
	if new.active == 0 and old.active != 0 and not s.over: heard.your_turn = true
	if s.over and not old.over:
		heard = {"win" if str(s.get("winner", "")) == str(s.players[0].name) else "lose": true}
	for name in ["win","lose","your_turn","heavy","incoming","block","attack","commander","death","damage","spell","trigger","gain","lift","arrive","tap","card"]:
		if heard.has(name):
			_sound(name)
			break
