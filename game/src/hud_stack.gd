extends PanelContainer
## What waits to happen, the next one on top: a picture, who played it, what it does and whom it is aimed at.

const Words := preload("res://src/hud_words.gd")
const MOST := 2

var hud
var _box := VBoxContainer.new()
var _shown := ""


func _init(of) -> void:
	hud = of
	_box.add_theme_constant_override("separation", 6)
	add_child(_box)
	mouse_filter = MOUSE_FILTER_IGNORE
	visible = false


func show_stack(stack: Array) -> void:
	visible = not stack.is_empty()
	var key := JSON.stringify(stack)
	if key == _shown: return
	_shown = key
	UI.empty(_box)
	if stack.is_empty(): return
	var wide := 246.0
	_box.add_child(UI.label("Happens next" if stack.size() == 1 else "Happens next (%d waiting)" % stack.size(), 15, UI.GOLD))
	for i in mini(stack.size(), MOST):
		_box.add_child(_row(stack[i], i == 0, wide))
	if stack.size() > MOST: _box.add_child(UI.button("All %d on stack" % stack.size(), func(): hud.sheet.open("view_stack")))
	reset_size()


func _row(item: Dictionary, first: bool, wide: float) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	h.mouse_filter = MOUSE_FILTER_STOP
	var c: Dictionary = Forge.cards.get(item.get("h", ""), {})
	var small := Vector2(50, 70) if first else Vector2(36, 50)
	h.add_child(UI.face(str(c.get("img", "")), small))
	var seat := int(item.get("seat", -1))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.mouse_filter = MOUSE_FILTER_IGNORE
	var who := UI.label(Words.name_of(seat), 15, hud.seat_color(seat).lerp(Color.WHITE, 0.45))
	v.add_child(who)
	var text := UI.label(str(c.get("name", "")), 16)
	if text.text == "": text.text = Words.clean(str(item.get("text", "")))
	text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	text.custom_minimum_size.x = wide - small.x - 8
	v.add_child(text)
	var aims := Words.aimed(item)
	if aims != "":
		var personal := seat>0 and Words.targets_us(item)
		var to := UI.label("Targets " + aims if personal else "at " + aims, 15, Color("ff9966") if personal else Color(1,0.75,0.45))
		h.tooltip_text = "Targets " + aims
		to.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		to.custom_minimum_size.x = wide - small.x - 8
		v.add_child(to)
	h.add_child(v)
	for x in v.get_children(): x.mouse_filter = MOUSE_FILTER_IGNORE
	h.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	h.gui_input.connect(func(e):
		if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT and e.pressed: hud.reader.stack_event(item))
	h.mouse_entered.connect(func():
		if not hud.reader.visible: hud.show_text(str(item.get("h","")),Words.stack_item(item)))
	h.mouse_exited.connect(func(): hud.show_large(""))
	return h
