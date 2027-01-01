extends Control
## One deck in the list: the painting on its commander, the names and the colours.

signal pressed
signal taken                    ## double click

const HIGH := 126.0

var id := ""
var words := ""                 ## what a search looks through
var colors := ""
var on := false: set = _set_on
var _art := DeckArt.painting()
var _over := false
var _loaded := false
var _zoom: Tween
static var _plain: StyleBoxFlat
static var _lit: StyleBoxFlat
static var _picked: StyleBoxFlat
static var _under: StyleBoxFlat


func _init(deck: Dictionary, wide: float) -> void:
	if _plain == null:
		_under = UI.box(Color(0.085, 0.095, 0.16), Color.TRANSPARENT, 9, 0)
		_plain = UI.box(Color.TRANSPARENT, Color(UI.GOLD, 0.28), 9, 0)
		_lit = UI.box(Color.TRANSPARENT, UI.GOLD, 9, 0)
		_picked = UI.box(Color(UI.GOLD, 0.10), UI.GOLD.lightened(0.2), 9, 0)
		_picked.set_border_width_all(3)
		for s in [_plain, _lit, _picked]: s.anti_aliasing_size = 0.8
	id = str(deck.id)
	words = (str(deck.name) + " " + str(deck.commander)).to_lower()
	colors = str(deck.get("colors", ""))
	custom_minimum_size = Vector2(wide, HIGH)
	mouse_default_cursor_shape = CURSOR_POINTING_HAND
	mouse_filter = MOUSE_FILTER_PASS
	tooltip_text = "%s\n%s" % [deck.commander, deck.name] if id != "random" else "A surprise from the whole shelf"
	set_meta("tap", true)
	var under := Panel.new()
	under.add_theme_stylebox_override("panel", _under)
	for x: Control in [under, _art]:
		x.set_anchors_preset(PRESET_FULL_RECT)
		x.show_behind_parent = true
		x.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(x)
	var title := UI.title(str(deck.commander), 18, UI.TEXT)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.max_lines_visible = 2
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	title.add_theme_constant_override("line_spacing", -4)
	title.add_theme_constant_override("outline_size", 5)
	title.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.55))
	title.mouse_filter = MOUSE_FILTER_IGNORE
	title.set_anchors_and_offsets_preset(PRESET_BOTTOM_WIDE)
	title.offset_left = 11
	title.offset_right = -9
	title.offset_top = -78
	title.offset_bottom = -26
	add_child(title)
	var below := UI.label(("★  " if deck.get("own", false) else "") + DeckArt.nice(str(deck.name)), 13, UI.GOLD.lightened(0.2) if deck.get("own", false) else Color(0.82, 0.80, 0.78))
	below.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	below.mouse_filter = MOUSE_FILTER_IGNORE
	below.set_anchors_and_offsets_preset(PRESET_BOTTOM_WIDE)
	below.offset_left = 11
	below.offset_right = -9
	below.offset_top = -27
	below.offset_bottom = -7
	add_child(below)
	if id == "random":
		var sign := UI.picture("library", 62, Color(UI.GOLD, 0.45))
		sign.set_anchors_and_offsets_preset(PRESET_CENTER_TOP, PRESET_MODE_MINSIZE, 12)
		add_child(sign)
	if deck.has("colors"):
		var p := DeckArt.pips(colors, 19)
		p.set_anchors_and_offsets_preset(PRESET_TOP_RIGHT)
		p.grow_horizontal = GROW_DIRECTION_BEGIN
		p.offset_right = -8
		p.offset_top = 8
		add_child(p)
	mouse_entered.connect(_light.bind(true))
	mouse_exited.connect(_light.bind(false))


## Pictures are only fetched for decks you can see.
func load_art() -> void:
	if _loaded and _art.get_meta("shows", "") != "": return
	_loaded = true
	DeckArt.paint(_art, id)


func _light(over: bool) -> void:
	_over = over
	queue_redraw()
	if _zoom: _zoom.kill()
	_zoom = create_tween()
	_zoom.tween_property(_art.material, "shader_parameter/zoom", 1.07 if over else 1.0, 0.22).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _set_on(value: bool) -> void:
	on = value
	queue_redraw()


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		pressed.emit()
		if e.double_click: taken.emit()


func _draw() -> void:
	draw_style_box(_picked if on else _lit if _over else _plain, Rect2(Vector2.ZERO, size))
