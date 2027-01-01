extends Control
## Before the first turn: who sits at the table and with which commander. Your hand and the question below stay free, and any click ends it.

const Words := preload("res://src/hud_words.gd")
const STAYS := 9.0

var hud
var _row := HBoxContainer.new()
var _left := 0.0
var _id := -1
var _done := ""                 ## the game it was shown for


func _init(of) -> void:
	hud = of
	visible = false
	mouse_filter = MOUSE_FILTER_IGNORE
	_row.add_theme_constant_override("separation", 14)
	_row.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_row)


func forget() -> void:
	visible = false
	_done = ""


func show_state(s: Dictionary, p: Dictionary) -> void:
	if visible and int(p.get("id", -1)) != _id and p.get("kind", "wait") != "wait": _go()
	if _done == Forge.game or int(s.active) >= 0:
		if visible and int(s.active) >= 0: _go()
		return
	if p.get("kind", "") != "ConfirmMulligan": return
	var leads := [[], [], [], []]
	for h in Forge.cards:
		var c: Dictionary = Forge.cards[h]
		if int(c.get("cmd", 0)) > 0 and c.has("img"): leads[int(c.get("owner", c.seat))].append(c)
	if leads.any(func(l): return l.is_empty()): return
	_done = Forge.game
	_id = int(p.get("id", -1))
	_left = STAYS
	_build(s, leads, str(p.get("text", "")))
	visible = true
	modulate.a = 1.0


func _build(s: Dictionary, leads: Array, text: String) -> void:
	UI.empty(_row)
	var free: float = hud.root().size.x - hud.table.room_left - hud.table.room_right - 42.0
	var wide := minf((free - 42.0) / 4.0, hud.root().size.y * 0.30 * 63.0 / 88.0)
	var high := wide * 88.0 / 63.0
	for seat in 4:
		var color: Color = hud.seat_color(seat)
		var name := str(s.players[seat].name)
		leads[seat].sort_custom(func(a, b): return int(a.cmd) < int(b.cmd))
		var v := VBoxContainer.new()
		v.mouse_filter = MOUSE_FILTER_IGNORE
		v.add_theme_constant_override("separation", 1)
		var holder := Control.new()
		holder.custom_minimum_size = Vector2(wide, high + 10)
		holder.mouse_filter = MOUSE_FILTER_IGNORE
		var glow := Panel.new()
		var look := UI.box(color.darkened(0.55), color, 10, 0)
		look.shadow_color = Color(color, 0.45)
		look.shadow_size = 16
		look.set_border_width_all(3)
		glow.add_theme_stylebox_override("panel", look)
		glow.mouse_filter = MOUSE_FILTER_IGNORE
		var many: int = mini(2, leads[seat].size())
		var part := 1.0 if many < 2 else 0.80
		if many < 2: # a colour behind the card, like its sleeve
			glow.position = Vector2(-4, -4)
			glow.size = Vector2(wide + 8, high + 8)
			holder.add_child(glow)
		for i in many:
			var f := UI.face(str(leads[seat][i].img), Vector2.ZERO)
			f.size = Vector2(wide, high) * part
			f.position = Vector2(i * wide * (1.0 - part), i * high * (1.0 - part))
			holder.add_child(f)
		v.add_child(holder)
		var who := UI.label(("You" if seat == 0 else name) + ("  ·  goes first" if text.contains(name + " is going first") or seat == 0 and text.contains("you are going first") else ""), 16, color.lerp(Color.WHITE, 0.45))
		who.add_theme_font_override("font", UI.font("strong"))
		var lead := UI.title(" & ".join(leads[seat].map(func(c): return str(c.name).get_slice(",", 0))), 20 if wide > 190 else 17, UI.TEXT)
		for l: Label in [who, lead]:
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			l.custom_minimum_size.x = wide
			l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			l.add_theme_constant_override("outline_size", 7)
			l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.75))
			l.mouse_filter = MOUSE_FILTER_IGNORE
			v.add_child(l)
		_row.add_child(v)
		if not hud.table.reduced:
			v.modulate.a = 0.0
			holder.pivot_offset = Vector2(wide, high) / 2
			holder.scale = Vector2(0.75, 0.75)
			var t := v.create_tween().set_parallel()
			t.tween_property(v, "modulate:a", 1.0, 0.3).set_delay(0.25 + seat * 0.16)
			t.tween_property(holder, "scale", Vector2.ONE, 0.5).set_delay(0.25 + seat * 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_row.reset_size()


func _go() -> void:
	_left = minf(_left, 0.3)


func _input(event: InputEvent) -> void:
	if visible and event is InputEventMouseButton and event.pressed: _go()


func _process(delta: float) -> void:
	if not visible: return
	_left -= delta
	modulate.a = clampf(_left / 0.3, 0.0, 1.0)
	if _left <= 0.0:
		visible = false
		UI.empty(_row)


func place(from: float, to: float, high: float) -> void:
	if not visible: return
	_row.position = Vector2((from + to - _row.size.x) / 2, maxf(66.0, high * 0.36 - _row.size.y / 2))
