extends VBoxContainer
## The last plays of everybody down the left side, the newest on top: a slice of the art, the card, who played it and at whom.
## Point at one to see the card, click it to read it. It makes way for the reader and the log.

const Words := preload("res://src/hud_words.gd")
const MOST := 8
const WIDE := 288.0
const HIGH := 46.0

var hud
var _rows: Array = []           ## [event serial, control, key, times, turn]
var _since := 0


func _init(of) -> void:
	hud = of
	add_theme_constant_override("separation", 5)
	mouse_filter = MOUSE_FILTER_IGNORE
	custom_minimum_size.x = WIDE


func forget() -> void:
	UI.empty(self)
	_rows.clear()
	_since = 0


## Takes in what the reader has written down since the last time.
func update() -> void:
	var new := []
	for e in hud.reader.history:
		if int(e.get("event", 0)) <= _since: break
		new.push_front(e)
	if new.is_empty(): return
	_since = int(new.back().get("event", 0))
	for e in new: hud.end.played(e)
	for e in new.slice(-MOST): _add(e)
	while _rows.size() > MOST:
		var old: Array = _rows.pop_back()
		remove_child(old[1])
		old[1].queue_free()
	_shade()


## How many fit above this place.
func room(high: float) -> void:
	var fits := int((high + 5) / (HIGH + 5))
	for i in _rows.size(): _rows[i][1].visible = i < fits


func _shade() -> void:
	for i in _rows.size(): _rows[i][1].modulate.a = lerpf(1.0, 0.42, clampf((i - 1) / float(MOST - 1), 0.0, 1.0))


func _add(e: Dictionary) -> void:
	var c: Dictionary = e.get("card", {})
	var seat := int(e.get("seat", -1))
	var name := str(c.get("name", ""))
	if name == "": name = Words.clean(str(e.get("text", ""))).get_slice("\n", 0)
	if name == "": return
	# The same trigger over and over is one line with a number.
	var key := "%s|%s|%s|%s" % [seat, e.get("kind", ""), name, e.get("aim", "")]
	if str(e.get("kind", "")) == "ability":
		for i in mini(4, _rows.size()):
			if _rows[i][2] != key or _rows[i][4] != int(e.get("turn", 0)): continue
			var row: Array = _rows.pop_at(i)
			row[3] += 1
			row[1].get_meta("times").text = "×%d" % row[3]
			row[1].set_meta("event", e)
			_rows.push_front(row)
			move_child(row[1], 0)
			return
	var color: Color = hud.seat_color(seat)
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(WIDE, HIGH)
	p.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	p.set_meta("event", e)
	p.set_meta("tap", true)
	var look := UI.box(Color(0.035, 0.042, 0.078, 0.90), Color.TRANSPARENT, 7, 0)
	look.border_color = color
	look.border_width_left = 4
	look.content_margin_left = 4
	look.content_margin_right = 9
	p.add_theme_stylebox_override("panel", look)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 9)
	p.add_child(h)
	var art := DeckArt.painting(2)
	(art.material as ShaderMaterial).set_shader_parameter("round_by", 4.0)
	art.custom_minimum_size = Vector2(68, HIGH)
	h.add_child(art)
	if str(c.get("img", "")) != "" and not c.get("down", false):
		DeckArt.show_painting(art, str(c.img))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", -3)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.size_flags_horizontal = SIZE_EXPAND_FILL
	h.add_child(v)
	var title := UI.label(name, 15)
	title.add_theme_font_override("font", UI.font("strong"))
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(title)
	var personal: bool = e.get("personal", false) and seat > 0
	var verb: String = {cast = "cast", land = "land", ability = "ability"}.get(str(e.get("kind", "")), "")
	var aim := str(e.get("aim", ""))
	var who := UI.label(Words.name_of(seat) + ("  ·  " + verb if verb != "" else "") + ("  →  " + aim if aim != "" else ""), 13, Color("ffab71") if personal else color.lerp(Color.WHITE, 0.42))
	who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(who)
	var times := UI.label("", 15, UI.GOLD)
	times.size_flags_vertical = SIZE_SHRINK_CENTER
	h.add_child(times)
	p.set_meta("times", times)
	for x in p.find_children("*", "Control", true, false): x.mouse_filter = MOUSE_FILTER_IGNORE
	p.gui_input.connect(func(event):
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			p.accept_event()
			hud.reader.open_event(p.get_meta("event"), true))
	p.mouse_entered.connect(func():
		look.bg_color = Color(0.12, 0.14, 0.23, 0.96)
		p.modulate.a = 1.0
		if str(c.get("img", "")) != "": hud.large.want_picture(str(c.img)))
	p.mouse_exited.connect(func():
		look.bg_color = Color(0.035, 0.042, 0.078, 0.90)
		_shade()
		hud.show_large(""))
	add_child(p)
	move_child(p, 0)
	_rows.push_front([int(e.get("event", 0)), p, key, 1, int(e.get("turn", 0))])
	if hud.table and not hud.table.reduced:
		look.expand_margin_left = 0
		h.modulate.a = 0.0
		p.custom_minimum_size.y = 4
		var t := p.create_tween().set_parallel()
		t.tween_property(p, "custom_minimum_size:y", HIGH, 0.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		t.tween_property(h, "modulate:a", 1.0, 0.28).set_delay(0.06)
		look.bg_color = Color(color.darkened(0.35), 0.95)
		t.tween_property(look, "bg_color", Color(0.035, 0.042, 0.078, 0.90), 0.9)
