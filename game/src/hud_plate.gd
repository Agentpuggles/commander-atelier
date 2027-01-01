extends PanelContainer
## A player's small plate at the edge of the screen: life, name, commander, and what matters about them. Pointing at it opens the details.

const Words := preload("res://src/hud_words.gd")
const SIGNS := {"POISON": "drop", "ENERGY": "bolt", "EXPERIENCE": "star"}

signal pressed
signal opened(on: bool)

var seat := 0
var target := false
var leads := {}            ## which commander -> its name, kept once seen
var _delta_label: Label
var _life := UI.label("40", 36, UI.GOLD)
var _name := UI.label("", 18)
var _away := UI.picture("plug", 16, UI.BAD)
var _lead := UI.label("", 15, UI.DIM)
var _chips := HFlowContainer.new()
var _strip := ColorRect.new()
var _was = null
var _look := UI.box(UI.NIGHT, UI.GOLD, 10, 9)
var _time := 0.0


func _init(which := 0) -> void:
	seat = which
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_look.shadow_color = Color(0, 0, 0, 0.35)
	_look.shadow_size = 6
	add_theme_stylebox_override("panel", _look)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 9)
	_strip.custom_minimum_size = Vector2(4, 0)
	_life.custom_minimum_size.x = 50
	_life.add_theme_font_override("font", UI.font("display"))
	_name.add_theme_font_override("font", UI.font("strong"))
	_life.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_life.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	var top := HBoxContainer.new()
	top.add_child(_name)
	top.add_child(_away)
	_lead.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_lead.custom_minimum_size.x = 176 if which > 0 else 210
	_chips.add_theme_constant_override("h_separation", 8)
	for x in [top, _lead, _chips]: v.add_child(x)
	for x in [_strip, _life, v]: h.add_child(x)
	add_child(h)
	for x in find_children("*", "Control", true, false): x.mouse_filter = MOUSE_FILTER_IGNORE
	gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT: pressed.emit())
	mouse_entered.connect(func(): opened.emit(true))
	mouse_exited.connect(func(): opened.emit(false))


func forget() -> void:
	leads.clear()
	_was = null


func show_player(q: Dictionary, active: bool, is_target: bool, chosen: bool, color: Color) -> void:
	target = is_target
	for h in Forge.cards:
		var c: Dictionary = Forge.cards[h]
		if int(c.get("cmd", 0)) > 0 and int(c.owner) == seat and not c.get("down", false):
			leads[int(c.cmd)] = str(c.name)
	var now := int(q.life)
	if q.get("lost",false):
		if is_instance_valid(_delta_label): _delta_label.hide()
	elif _was != null and _was != now: _float(now - int(_was))
	_was = now
	var lost: bool = q.get("lost", false)
	_life.text = "OUT" if lost else str(now)
	_life.add_theme_font_size_override("font_size", 22 if lost else 36)
	_life.add_theme_color_override("font_color", UI.BAD if now <= 10 else UI.GOLD)
	_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name.custom_minimum_size.x = 117
	_name.text = str(q.name) + (" · You" if seat == 0 and str(q.name)!="You" else "")
	_name.add_theme_color_override("font_color", color.lerp(Color.WHITE, 0.45))
	_strip.color = color
	_away.visible = not q.get("connected", true)
	var own := names()
	_lead.text = " & ".join(own)
	# A long name is known by its first part: "Rootha, Mastering the Moment". The details have all of it.
	if _lead.text.length() > 24: _lead.text = " & ".join(own.map(func(n): return str(n).get_slice(",", 0)))
	_lead.visible = _lead.text != ""
	UI.empty(_chips)
	_chip("hand", str(int(q.hand)), UI.TEXT)
	_chip("library", str(int(q.library)), UI.BAD if int(q.library) < 6 else UI.TEXT)
	# What they could still pay with. In the details it is said in words.
	var lands := Forge.cards.values().filter(func(c): return c.zone == "battlefield" and int(c.seat) == seat and c.get("kind", "") == "land")
	if not lands.is_empty(): _chip("land", "%d/%d" % [lands.filter(func(c): return not c.get("tapped", false)).size(), lands.size()], UI.TEXT)
	var worst := 0
	for d in q.get("damage", []): worst = maxi(worst, int(d))
	if worst > 0: _chip("sword", "%d/21" % worst, UI.BAD if worst >= 14 else UI.TEXT)
	var counters: Dictionary = q.get("counters", {})
	for k in counters:
		if SIGNS.has(str(k).to_upper()): _chip(SIGNS[str(k).to_upper()], str(int(counters[k])), UI.BAD if str(k).to_upper() == "POISON" else UI.TEXT)
		else: _chips.add_child(UI.label("%s %d" % [str(k).to_lower(), int(counters[k])], 15))
	if str(q.get("mana", "")) != "":
		_chips.add_child(mana(str(q.mana)))
	for x in _chips.find_children("*", "Control", true, false): x.mouse_filter = MOUSE_FILTER_IGNORE
	_look.bg_color = Color(0.30, 0.10, 0.06, 0.95) if target else Color(0.14, 0.12, 0.09, 0.95) if active else Color(UI.NIGHT, 0.85)
	_look.border_color = UI.GOOD if chosen else Color(1, 0.45, 0.25) if target else UI.GOLD if active else Color(UI.GOLD, 0.25)
	_look.set_border_width_all(3 if target or chosen else 2 if active else 1)
	modulate.a = 0.55 if lost else 1.0
	reset_size()


func names() -> Array:
	var keys := leads.keys()
	keys.sort()
	return keys.map(func(k): return leads[k])


func _chip(sign: String, text: String, color: Color) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 3)
	h.add_child(UI.picture(sign, 16, color))
	h.add_child(UI.label(text, 16, color))
	_chips.add_child(h)


## Unspent mana. Many of one colour become a number and one sign.
static func mana(pool: String, size := 17) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 2)
	for c in "WUBRGC":
		var n := pool.count(c)
		if n > 3: h.add_child(UI.label(str(n), size - 1))
		for i in (1 if n > 3 else n):
			var r := UI.picture("", size)
			r.texture = UI.Symbols.sign(c)
			r.self_modulate = Color.WHITE
			h.add_child(r)
	return h


func _float(by: int) -> void:
	if not is_inside_tree(): return
	var l := UI.label("%+d" % by, 34, UI.GOOD if by > 0 else UI.BAD)
	if is_instance_valid(_delta_label): _delta_label.queue_free()
	_delta_label = l
	l.add_theme_constant_override("outline_size", 10)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.mouse_filter = MOUSE_FILTER_IGNORE
	get_parent().add_child(l)
	l.position = position + Vector2(-64 if seat >= 2 else size.x + 8, size.y * 0.5 - 24)
	var t := l.create_tween().set_parallel()
	t.tween_property(l, "position:y", l.position.y - 22, 1.6).set_ease(Tween.EASE_OUT)
	t.tween_property(l, "modulate:a", 0.0, 0.7).set_delay(0.9)
	t.chain().tween_callback(l.queue_free)


func _process(delta: float) -> void:
	if target:
		_time += delta
		_look.border_color.a = 0.65 + 0.35 * sin(_time * 5.0)


## Everything about this player in whole words.
func details() -> VBoxContainer:
	var q: Dictionary = Forge.state.players[seat]
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 5)
	v.custom_minimum_size.x = 300
	var kind := "" if seat == 0 or not q.has("human") else "  (friend)" if q.human else "  (computer)"
	v.add_child(UI.title(str(q.name) + ("  (you)" if seat == 0 else kind), 23))
	if not q.get("connected", true): _line(v, "Lost the connection. The game waits until they are back.", UI.BAD)
	if q.get("lost", false): _line(v, "Out of the game.", UI.BAD)
	var tax: Array = q.get("tax", [])
	var own := names()
	for i in own.size():
		var more := int(tax[i]) if i < tax.size() else 0
		_line(v, "Commander: %s%s" % [own[i], ". Costs {%d} more to cast again." % more if more > 0 else ""])
	for from in q.get("damage", []).size():
		if int(q.damage[from]) > 0: _line(v, "Commander damage from %s: %d of 21" % [Words.name_of(from).to_lower() if from == 0 else Words.name_of(from), int(q.damage[from])], UI.BAD if int(q.damage[from]) >= 14 else UI.TEXT)
	var counters: Dictionary = q.get("counters", {})
	for k in counters: _line(v, "%s: %d%s" % [str(k).capitalize(), int(counters[k]), " of 10" if str(k).to_upper() == "POISON" else ""])
	var piles := {graveyard = 0, exile = 0}
	for h in Forge.cards:
		var c: Dictionary = Forge.cards[h]
		if int(c.seat) == seat and piles.has(c.zone): piles[c.zone] += 1
	var troops := Forge.cards.values().filter(func(c): return c.zone == "battlefield" and int(c.seat) == seat and c.get("kind", "") == "creature")
	if not troops.is_empty():
		var power := 0
		for c in troops: power += maxi(0, int(str(c.get("pt", "0")).get_slice("/", 0)))
		var ready := troops.filter(func(c): return not c.get("tapped", false)).size()
		_line(v, "%d creature%s with %d power in all, %d untapped" % [troops.size(), "" if troops.size() == 1 else "s", power, ready])
	var lands := Forge.cards.values().filter(func(c): return c.zone == "battlefield" and int(c.seat) == seat and c.get("kind", "") == "land")
	if not lands.is_empty(): _line(v, "%d land%s, %d untapped" % [lands.size(), "" if lands.size() == 1 else "s", lands.filter(func(c): return not c.get("tapped", false)).size()])
	_line(v, "%d in hand, %d in the library, %d in the graveyard, %d in exile" % [int(q.hand), int(q.library), piles.graveyard, piles.exile])
	if str(q.get("mana", "")) != "": _line(v, "Unspent mana: " + "".join(Array(str(q.mana).split("")).map(func(c): return "{%s}" % c)))
	_line(v, "Click to choose this player." if target else "Click to look through the graveyard, exile and commanders.", UI.DIM)
	return v


func _line(v: VBoxContainer, text: String, color := UI.TEXT) -> void:
	var r := UI.rich(16, color, 300)
	UI.write(r, text)
	v.add_child(r)
