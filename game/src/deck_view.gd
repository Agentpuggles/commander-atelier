extends VBoxContainer
## All about one deck before you choose it: its commander to read, its colours, and how it is made up.

const BAR := 58.0

var _cards := Control.new()
var _name := UI.title("", 26)
var _deck := UI.label("", 16, UI.DIM)
var _pips := HBoxContainer.new()
var _facts := UI.label("", 16)
var _curve := Control.new()
var _values: Array = []
var _high := 330.0
var _now := ""


func _init(high := 330.0) -> void:
	_high = high
	add_theme_constant_override("separation", 6)
	_cards.custom_minimum_size.y = high
	_cards.resized.connect(_spread)
	add_child(_cards)
	var gap := Control.new()
	gap.custom_minimum_size.y = 4
	add_child(gap)
	for l: Label in [_name, _deck, _facts]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.max_lines_visible = 2
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name.add_theme_constant_override("line_spacing", -5)
	add_child(_name)
	add_child(_deck)
	_pips.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(_pips)
	add_child(_facts)
	_curve.custom_minimum_size.y = BAR + 34
	_curve.draw.connect(_draw_curve)
	_curve.tooltip_text = "How many cards cost how much. Many cheap ones play fast, many dear ones hit hard."
	add_child(_curve)


func show_deck(d: Dictionary) -> void:
	var list: Array = Forge.covers.get(d.get("id", ""), [])
	var key := "%s %d %d" % [d.get("id", "random"), list.size(), Forge.decks.size()]
	if key == _now: return
	_now = key
	UI.empty(_cards)
	UI.empty(_pips)
	var random: bool = d.is_empty() or d.id == "random"
	_name.text = "Random deck" if random else str(d.commander)
	_deck.text = "One of %d, only seen when the cards are dealt" % Forge.decks.size() if random else ("★  " if d.get("own", false) else "") + DeckArt.nice(str(d.name))
	var many: int = 1 if random else maxi(1, str(d.commander).count(" + ") + 1)
	for i in many:
		var f := UI.face(str(list[i]) if i < list.size() else "", Vector2.ZERO)
		_cards.add_child(f)
	_spread()
	_pips.add_child(DeckArt.pips(str(d.get("colors", "")), 24) if d.has("colors") else Control.new())
	_facts.text = "" if not d.has("curve") else "%d creatures   ·   %d other spells   ·   %d lands" % [int(d.creatures), int(d.others), int(d.lands)]
	_values = d.get("curve", [])
	_curve.visible = not _values.is_empty()
	_curve.queue_redraw()


func _spread() -> void:
	var n := _cards.get_child_count()
	var wide := _high * 63.0 / 88.0
	var step := minf(wide * 0.62, (_cards.size.x - wide) / maxf(1, n - 1))
	for i in n:
		var c: Control = _cards.get_child(i)
		c.size = Vector2(wide, _high)
		c.position = Vector2(_cards.size.x / 2 - wide / 2 + (i - (n - 1) / 2.0) * step, 0)


func _draw_curve() -> void:
	if _values.is_empty(): return
	var font := UI.font("strong")
	var most := 1.0
	for v in _values: most = maxf(most, float(v))
	var step := minf(38.0, _curve.size.x / _values.size())
	var x := (_curve.size.x - step * _values.size()) / 2
	for i in _values.size():
		var high := maxf(2.0, BAR * float(_values[i]) / most)
		var r := Rect2(x + i * step + 4, 16 + BAR - high, step - 8, high)
		_curve.draw_style_box(UI.box(UI.GOLD.lerp(Color(0.62, 0.36, 0.2), i / 8.0), Color.TRANSPARENT, 3, 0), r)
		if int(_values[i]) > 0: _curve.draw_string(font, Vector2(r.position.x - 4, r.position.y - 4), str(int(_values[i])), HORIZONTAL_ALIGNMENT_CENTER, step, 12, UI.DIM)
		_curve.draw_string(font, Vector2(r.position.x - 4, 16 + BAR + 15), "7+" if i == 7 else str(i), HORIZONTAL_ALIGNMENT_CENTER, step, 12, Color(1, 1, 1, 0.42))
