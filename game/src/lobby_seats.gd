extends GridContainer
## The table from above with its four seats: you near, then clockwise left, across and right. slots[seat] is yours to fill.

const WHERE := ["YOU", "LEFT", "ACROSS", "RIGHT"]
const ORDER := [-1, 2, -1, 1, -2, 3, -1, 0, -1]   ## what stands in the nine fields; -2 is the table itself

var slots: Array[VBoxContainer] = []
var _panels: Array[PanelContainer] = []
var _heads: Array[Label] = []
var _colors: Array = [Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE]
var _table := Control.new()


func _init(width := 330.0, height := 132.0) -> void:
	columns = 3
	add_theme_constant_override("h_separation", 14)
	add_theme_constant_override("v_separation", 14)
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	slots.resize(4)
	_panels.resize(4)
	_heads.resize(4)
	for what in ORDER:
		if what == -1:
			add_child(Control.new())
		elif what == -2:
			_table.custom_minimum_size = Vector2(width, height)
			_table.draw.connect(_draw_table)
			add_child(_table)
		else:
			var p := PanelContainer.new()
			p.custom_minimum_size = Vector2(width, height)
			var v := VBoxContainer.new()
			v.add_theme_constant_override("separation", 7)
			var outer := VBoxContainer.new()
			outer.add_theme_constant_override("separation", 5)
			_heads[what] = UI.label(WHERE[what], 13, UI.DIM)
			outer.add_child(_heads[what])
			outer.add_child(v)
			p.add_child(outer)
			add_child(p)
			slots[what] = v
			_panels[what] = p
	paint(0)


## The colours belong to the places at the table, so they turn with where you sit.
func paint(you: int) -> void:
	for seat in 4:
		_colors[seat] = Table.SEATS[(seat + you) % 4].color
		var look := UI.box(Color(0.05, 0.06, 0.11, 0.92), Color(_colors[seat], 0.75), 10, 11)
		look.border_width_top = 4
		_panels[seat].add_theme_stylebox_override("panel", look)
		_heads[seat].add_theme_color_override("font_color", (_colors[seat] as Color).lerp(Color.WHITE, 0.35))
	_table.queue_redraw()


func dim(seat: int, on: bool) -> void:
	_panels[seat].modulate = Color(1, 1, 1, 0.62) if on else Color.WHITE


func _draw_table() -> void:
	var r := Rect2(Vector2(10, 8), _table.size - Vector2(20, 16))
	_table.draw_style_box(UI.box(Color(0.25, 0.15, 0.08), Color(0.5, 0.33, 0.17), 18, 0), r)
	_table.draw_style_box(UI.box(Color(0.055, 0.10, 0.16), Color(0, 0, 0, 0.4), 11, 0), r.grow(-9))
	var middle := r.get_center()
	var across := Vector2(r.size.x / 2 - 34, r.size.y / 2 - 25)
	for seat in 4:
		var out: Vector2 = [Vector2(0, 1), Vector2(-1, 0), Vector2(0, -1), Vector2(1, 0)][seat]
		var side := Vector2(-out.y, out.x).abs()
		for i in 3:
			var at := middle + out * across + side * (i - 1) * 17
			var card := Vector2(12, 17) if out.x == 0 else Vector2(17, 12)
			_table.draw_style_box(UI.box(Color(_colors[seat], 0.9), Color.TRANSPARENT, 2, 0), Rect2(at - card / 2, card))
