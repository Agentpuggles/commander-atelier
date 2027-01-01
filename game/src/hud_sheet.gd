extends ColorRect
## The menu inside a game, the help, and the question before giving up. Your game goes on behind it.

const KEYS := [["X", "Pin a hovered card or close it. ← / → browse your hand."], ["I / V","Last play / reader and view settings"], ["F2 – F5 / Home","Focus a player’s mat / see all four"], ["Space", "The green button: next, OK, let it happen"], ["Backspace", "The red button: cancel, no"], ["T", "End your turn, or skip somebody else's"],
	["Tab", "Hold it to see the whole table, let go to return"], ["1 to 9", "Take that choice from the list"], ["P", "Pause the computer players, and go on"], ["L", "What happened so far"], ["C", "Say something to your friends"],
	["R", "Tidy up your cards"], ["Q, E", "Turn a card while you drag it"], ["F", "Hold it to see the other side of a card"], ["Esc", "Close, or this menu"]]
const MOUSE := ["Point at a card to read it. Hold Alt or Z to enlarge it. Press X to keep it open.", "A mint glow means: you can use this now. Click it, or drag it to the table.",
	"Your cards can be moved about on the table as you like. Forge decides the rules, so that changes nothing in the game.",
	"Wheel to zoom. Right-drag or WASD to pan. Middle-drag or Shift + right-drag to rotate and tilt.", "Point at a player's plate to read everything about them. Click it for their graveyard and exile."]
const SPEEDS := [["Slow", 1500], ["Normal", 700], ["Quick", 300], ["At once", 0]]

var hud
var page := ""
var panel := PanelContainer.new()


func _init(of) -> void:
	hud = of
	color = Color(0, 0, 0, 0.45)
	set_anchors_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_STOP
	visible = false
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.45
	panel.anchor_bottom = 0.45
	panel.grow_horizontal = GROW_DIRECTION_BOTH
	panel.grow_vertical = GROW_DIRECTION_BOTH
	add_child(panel)
	gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed: close())


func close() -> void:
	visible = false
	page = ""


func open(which: String) -> void:
	page = which
	visible = true
	UI.empty(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	match which:
		"menu": _menu(v)
		"help": _help(v)
		"view": _view_menu(v)
		"view_stack": _stack_menu(v)
		"concede": _concede(v)
	panel.reset_size()


func _title(v: VBoxContainer, text: String) -> void:
	var t := UI.title(text, 30)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)


func _menu(v: VBoxContainer) -> void:
	v.custom_minimum_size.x = 380
	_title(v, "Commander Atelier")
	v.add_child(UI.button("Back to the game", close, Hud.GO))
	if hud.hosting():
		v.add_child(UI.label("How fast the computer plays", 16, UI.DIM))
		var row := HBoxContainer.new()
		for s in SPEEDS:
			var b := UI.button(s[0], func(): hud.set_pace(s[1]); open("menu"), Color(0.36, 0.27, 0.12) if hud.pace == s[1] else null)
			b.size_flags_horizontal = SIZE_EXPAND_FILL
			row.add_child(b)
		v.add_child(row)
	v.add_child(UI.button("View and card reader",func(): open("view")))
	v.add_child(UI.button("Help and keys", func(): open("help")))
	var report := UI.button("Report a bug   ·   F8", hud.save_report)
	report.tooltip_text = "Save a screenshot, public board state and recent diagnostic events locally. Your hand and chat may be visible. Nothing is sent."
	v.add_child(report)
	v.add_child(UI.button("Tips for beginners: " + ("on" if hud.tips.on else "off"), func(): hud.tips.turn(not hud.tips.on); open("menu")))
	var s: Dictionary = Forge.state
	if not s.is_empty() and not s.over and not s.players[0].lost and not s.get("crashed", false):
		v.add_child(UI.button("Give up this game…", func(): open("concede"), Hud.NO))
	if Forge.hosting:
		for q in s.get("players", []):
			if q.get("human", false) and not q.get("connected", true) and not q.lost:
				v.add_child(UI.button("%s lost the connection: take them out" % q.name, func(): close(); Forge.kick(int(q.place)), Hud.NO))
	v.add_child(UI.button("Main menu and settings", func(): close(); hud.leave.emit()))
	v.add_child(UI.label("Your game stays open while you are in the main menu.", 15, UI.DIM))


func _help(v: VBoxContainer) -> void:
	v.custom_minimum_size.x = 640
	_title(v, "Help")
	for m in MOUSE:
		var l := UI.label("•  " + m, 17)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 640
		v.add_child(l)
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 18)
	g.add_theme_constant_override("v_separation", 3)
	for k in KEYS:
		g.add_child(UI.label(k[0], 17, UI.GOLD))
		g.add_child(UI.label(k[1], 17))
	v.add_child(g)
	v.add_child(UI.button("Close", close, Hud.GO))


func _concede(v: VBoxContainer) -> void:
	v.custom_minimum_size.x = 420
	_title(v, "Give up this game?")
	var l := UI.label("You lose at once. The others play on, and you can watch them.", 18)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.custom_minimum_size.x = 420
	v.add_child(l)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	row.add_child(UI.button("No, play on", close, Hud.GO))
	row.add_child(UI.button("Yes, I give up", func(): close(); hud.concede(), Hud.NO))
	v.add_child(row)

func _stack_menu(v: VBoxContainer) -> void:
	_title(v,"Stack   •   first to resolve at top")
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(590,410)
	var list := VBoxContainer.new()
	scroll.add_child(list)
	v.add_child(scroll)
	for item in Forge.state.get("stack",[]):
		var b := UI.button("%s   /   %s" % [hud.Words.name_of(int(item.seat)),hud.Words.stack_item(item)],func(): close(); hud.reader.stack_event(item))
		b.custom_minimum_size.x = 556
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		list.add_child(b)
	v.add_child(UI.button("Close", close))

func _view_menu(v: VBoxContainer) -> void:
	_title(v,"Table & card reader")
	v.add_child(UI.label("Focus a mat   /   F2 – F5",16,UI.GOLD))
	var row := HBoxContainer.new()
	v.add_child(row)
	for seat in 4:
		row.add_child(UI.button(hud.Words.name_of(seat).left(14),func(): hud.table.focus(seat); close(),hud.seat_color(seat).darkened(0.6)))
	row.add_child(UI.button("Overview",func(): hud.table.focus(-1); close()))
	var follow := UI.button("Follow turns   •   " + ("On" if hud.follow_turn else "Off"), func():
		hud.follow_turn = not hud.follow_turn
		hud._follow_key = ""
		Forge.keep("follow_turn", hud.follow_turn)
		open("view"), Hud.GO if hud.follow_turn else null)
	follow.tooltip_text = "Focus the active player each turn and return to your mat when you choose blockers."
	v.add_child(follow)
	v.add_child(UI.label("Middle-drag to orbit   •   Right-drag or WASD to pan   •   Wheel to zoom",15,UI.DIM))
	row = HBoxContainer.new()
	v.add_child(row)
	for preset in [["Low   45°",45.0],["Seated   70°",70.0],["Overhead   90°",90.0]]:
		var button := UI.button(preset[0],func(): hud.table.angle(preset[1]); close())
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)
	v.add_child(UI.label("Opponent previews   /   hover to hold, I for last play",16,UI.GOLD))
	row = HBoxContainer.new()
	v.add_child(row)
	for mode in hud.reader.FILTERS.size():
		var filter_button := UI.button(hud.reader.FILTERS[mode],func(): hud.reader.set_filter(mode); open("view"),Hud.GO if mode==hud.reader.preview_mode else null)
		filter_button.tooltip_text = ["Spells, abilities and nonbasic lands","Spells and abilities","Spells only","Spells and abilities targeting you or a card you control"][mode]
		filter_button.add_theme_font_size_override("font_size",16)
		filter_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(filter_button)
	v.add_child(UI.label("Preview duration   /   basic lands stay in Plays",15,UI.DIM))
	row = HBoxContainer.new()
	v.add_child(row)
	for t in [0,1.5,3,5,8,-1]:
		row.add_child(UI.button("Off" if t==0 else "Until closed" if t==-1 else str(t)+" s",func():
			hud.reader.duration = float(t)
			Forge.keep("read_seconds",float(t))
			if t==0: hud.reader.dismiss()
			elif not hud.reader.pinned: hud.reader.delay = INF if t < 0 else float(t)
			open("view"), Hud.GO if float(t)==hud.reader.duration else null))
	v.add_child(UI.label("Card image height",16,UI.GOLD))
	row = HBoxContainer.new()
	v.add_child(row)
	for scale_value in [0.50,0.58,0.65]:
		row.add_child(UI.button("%d%%" % roundi(scale_value*100),func():
			hud.reader.fraction = scale_value
			Forge.keep("read_size",scale_value)
			open("view"), Hud.GO if scale_value==hud.reader.fraction else null))
	if not hud.friends() and hud.hosting():
		v.add_child(UI.button("Wait while I read   •   "+("On" if hud.reader.hold_ai else "Off"),func():
			hud.reader.hold_ai = not hud.reader.hold_ai
			Forge.keep("read_pause",hud.reader.hold_ai)
			open("view")))
	v.add_child(UI.button("Reduced motion   •   "+("On" if hud.table.reduced else "Off"),func():
		hud.table.reduced = not hud.table.reduced
		hud.table.room.calm = hud.table.reduced
		hud.table.lead.calm = hud.table.reduced
		Forge.keep("reduced",hud.table.reduced)
		hud.table.quality(int(Forge.kept("quality",2)))
		open("view")))
	v.add_child(UI.button("Browse stack",func(): open("view_stack")))
	v.add_child(UI.button("Return to play",close,Hud.GO))
