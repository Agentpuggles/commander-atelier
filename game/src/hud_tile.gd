extends PanelContainer
## One thing to choose: a card with its picture, or a text that may hold mana signs. As high as its text needs.

signal pressed

var words := ""              ## what a search looks through
var _on := false
var _over := false
var _usable := false
var _number := UI.label("", 24, UI.GOLD)


func _init(text: String, tip := "", wide := 0.0, middle := true) -> void:
	words = text.to_lower()
	tooltip_text = tip
	custom_minimum_size.x = wide
	mouse_default_cursor_shape = CURSOR_POINTING_HAND
	set_meta("tap", true)
	gui_input.connect(func(e):
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			accept_event()
			pressed.emit())
	mouse_entered.connect(func(): _over = true; _dress())
	mouse_exited.connect(func(): _over = false; _dress())
	if text != "":
		if text.contains("{"):
			var r := UI.rich(18, UI.TEXT, maxf(40, wide - 26))
			if middle: r.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			UI.write(r, text)
			add_child(r)
		else:
			var l := UI.label(text)
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.custom_minimum_size.x = maxf(20, wide - 26)
			if middle: l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			add_child(l)
	_number.add_theme_constant_override("outline_size", 12)
	_number.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_number.mouse_filter = MOUSE_FILTER_IGNORE
	_number.size_flags_horizontal = SIZE_SHRINK_BEGIN
	_number.size_flags_vertical = SIZE_SHRINK_BEGIN
	add_child(_number)
	_dress()


func with_card(address: String, size: Vector2) -> void:
	add_child(UI.face(address, size))
	move_child(_number, -1)
	_dress()


func usable(on: bool) -> void:
	_usable = on
	_dress()


func chosen(number: int, count_them: bool) -> void:
	_on = number > 0
	_number.text = "" if not _on else str(number) if count_them else "✓"
	_dress()


func _dress() -> void:
	var edge := UI.GOOD if _on else UI.GOLD if _over else Color(0.35, 0.75, 1) if _usable else Color(UI.GOLD, 0.3)
	var s := UI.box(Color(0.10, 0.27, 0.16) if _on else Color(0.21, 0.24, 0.38) if _over else Color(0.13, 0.15, 0.25), edge, 9, 5 if get_child_count() > 1 and get_child(0) is TextureRect else 10)
	s.set_border_width_all(3 if _on else 2 if _over or _usable else 1)
	add_theme_stylebox_override("panel", s)
