class_name UI
## The look of every panel and button.

const Symbols := preload("res://src/hud_symbols.gd")
const GOLD := Color(0.86, 0.68, 0.36)
const TEXT := Color(0.94, 0.92, 0.87)
const DIM := Color(0.68, 0.68, 0.74)
const NIGHT := Color(0.045, 0.055, 0.105, 0.93)
const GOOD := Color(0.5, 0.88, 0.55)
const BAD := Color(1, 0.5, 0.4)

static var _token: RegEx
static var _fonts := {}
static var _round: ShaderMaterial


## The letters: "display" for names and numbers that matter, "text" to read, "strong" for buttons.
static func font(name: String) -> Font:
	if not _fonts.has(name):
		var f: FontFile = load("res://assets/fonts/%s.ttf" % name)
		f.fallbacks = [ThemeDB.fallback_font] # for signs like the star
		_fonts[name] = f
	return _fonts[name]


## The same for the table, where letters are seen from all distances.
static func solid(name: String) -> Font:
	var key := name + "/3d"
	if not _fonts.has(key):
		var f: FontFile = font(name).duplicate()
		f.generate_mipmaps = true
		_fonts[key] = f
	return _fonts[key]


static func display() -> Font:
	return solid("display")


## Letters with air between them, in parts of their size.
static func spaced(by: float, name := "display", size := 72, for_table := true) -> Font:
	var key := "%s/%.2f/%d/%s" % [name, by, size, for_table]
	if not _fonts.has(key):
		var v := FontVariation.new()
		v.base_font = solid(name) if for_table else font(name)
		v.spacing_glyph = roundi(by * size)
		_fonts[key] = v
	return _fonts[key]


static func box(color: Color, border := Color.TRANSPARENT, round := 10, pad := 14) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(round)
	s.set_content_margin_all(pad)
	if border.a > 0:
		s.border_color = border
		s.set_border_width_all(1)
	return s


static func theme() -> Theme:
	var t := Theme.new()
	t.default_font = font("text")
	t.default_font_size = 18
	var panel := box(NIGHT, Color(GOLD, 0.45))
	panel.shadow_color = Color(0, 0, 0, 0.35)
	panel.shadow_size = 8
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_color("font_color", "Label", TEXT)
	t.set_color("default_color", "RichTextLabel", TEXT)
	t.set_stylebox("focus", "RichTextLabel", StyleBoxEmpty.new())
	for kind in ["Button", "OptionButton"]:
		t.set_stylebox("normal", kind, box(Color(0.13, 0.15, 0.25), Color(GOLD, 0.35), 8, 10))
		t.set_stylebox("hover", kind, box(Color(0.21, 0.24, 0.38), GOLD, 8, 10))
		t.set_stylebox("pressed", kind, box(Color(0.09, 0.10, 0.17), GOLD, 8, 10))
		t.set_stylebox("disabled", kind, box(Color(0.10, 0.11, 0.15, 0.8), Color(1, 1, 1, 0.06), 8, 10))
		t.set_stylebox("focus", kind, StyleBoxEmpty.new())
		t.set_font("font", kind, font("strong"))
		t.set_color("font_color", kind, TEXT)
		t.set_color("font_hover_color", kind, Color.WHITE)
		t.set_color("font_disabled_color", kind, Color(1, 1, 1, 0.28))
	for kind in ["LineEdit", "TextEdit"]:
		t.set_stylebox("normal", kind, box(Color(0.02, 0.025, 0.05), Color(GOLD, 0.3), 8, 9))
		t.set_stylebox("focus", kind, box(Color(0.02, 0.025, 0.05), GOLD, 8, 9))
	t.set_stylebox("panel", "ItemList", box(Color(0.02, 0.025, 0.05), Color(GOLD, 0.3), 8, 6))
	t.set_stylebox("selected", "ItemList", box(Color(0.36, 0.27, 0.12), Color.TRANSPARENT, 5, 4))
	t.set_stylebox("selected_focus", "ItemList", box(Color(0.36, 0.27, 0.12), Color.TRANSPARENT, 5, 4))
	t.set_stylebox("focus", "ItemList", StyleBoxEmpty.new())
	t.set_stylebox("panel", "TooltipPanel", box(Color(0.03, 0.035, 0.07, 0.98), Color(GOLD, 0.5), 8, 10))
	t.set_font_size("font_size", "TooltipLabel", 16)
	t.set_stylebox("panel", "PopupMenu", box(Color(0.05, 0.06, 0.11), Color(GOLD, 0.5), 6, 8))
	# Slim scroll bars that do not shout.
	for kind in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", kind, box(Color(1, 1, 1, 0.05), Color.TRANSPARENT, 4, 4))
		t.set_stylebox("grabber", kind, box(Color(GOLD, 0.45), Color.TRANSPARENT, 4, 4))
		t.set_stylebox("grabber_highlight", kind, box(Color(GOLD, 0.8), Color.TRANSPARENT, 4, 4))
		t.set_stylebox("grabber_pressed", kind, box(GOLD, Color.TRANSPARENT, 4, 4))
	return t


static func label(text := "", size := 18, color := TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


## Names and headings, in the letters of the title.
static func title(text: String, size := 26, color := GOLD) -> Label:
	var l := label(text, size, color)
	l.add_theme_font_override("font", font("display"))
	return l


## The key that does the same, as a small cap at the right end of a button.
static func key(b: Button, name: String) -> void:
	var cap := Label.new()
	cap.text = name
	cap.add_theme_font_override("font", font("strong"))
	cap.add_theme_font_size_override("font_size", 12)
	cap.add_theme_color_override("font_color", Color(1, 1, 1, 0.62))
	var look := box(Color(0, 0, 0, 0.24), Color(1, 1, 1, 0.24), 4, 0)
	look.content_margin_left = 6
	look.content_margin_right = 6
	look.border_width_bottom = 2
	cap.add_theme_stylebox_override("normal", look)
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(cap)
	cap.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	cap.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	cap.grow_vertical = Control.GROW_DIRECTION_BOTH
	cap.offset_right = -9


static func button(text: String, does: Callable, color = null) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(does)
	if color != null:
		tint(b, color)
	return b


static func tint(b: Button, color: Color, edge := Color(GOLD, 0.5)) -> void:
	b.add_theme_stylebox_override("normal", box(color, edge, 8, 10))
	b.add_theme_stylebox_override("hover", box(color.lightened(0.15), GOLD, 8, 10))
	b.add_theme_stylebox_override("pressed", box(color.darkened(0.25), GOLD, 8, 10))


## A small square button with only a sign on it. The tip says what it does.
static func tool(sign: String, tip: String, does: Callable) -> Button:
	var b := button("", does)
	b.icon = Symbols.icon(sign)
	b.expand_icon = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.custom_minimum_size = Vector2(38, 38)
	b.tooltip_text = tip
	for s in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(s, box(Color(NIGHT, 0.8) if s == "normal" else Color(0.21, 0.24, 0.38), Color(GOLD, 0.35 if s == "normal" else 1.0), 8, 8))
	return b


static func picture(sign: String, size := 18.0, color := TEXT) -> TextureRect:
	var r := TextureRect.new()
	r.texture = Symbols.icon(sign)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.custom_minimum_size = Vector2(size, size)
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r.self_modulate = color
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## Text that may hold mana signs. Fill it with write().
static func rich(size := 18, color := TEXT, wide := 0.0) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.fit_content = true
	r.scroll_active = false
	r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.add_theme_font_size_override("normal_font_size", size)
	r.add_theme_color_override("default_color", color)
	r.custom_minimum_size.x = wide
	r.set_meta("size", size)
	return r


## Godot 4.8 retains first_line across RichTextLabel.clear(). Reusing a scrolled
## multi-paragraph label for a shorter message can crash the next redraw.
## Retire that layout before changing its width, font or content.
static func for_rewrite(old: RichTextLabel) -> RichTextLabel:
	if old.get_paragraph_count() <= 1: return old
	var fresh := rich(int(old.get_meta("size",18)))
	fresh.custom_minimum_size = old.custom_minimum_size
	fresh.size_flags_horizontal = old.size_flags_horizontal
	fresh.size_flags_vertical = old.size_flags_vertical
	fresh.fit_content = old.fit_content
	fresh.scroll_active = old.scroll_active
	fresh.mouse_filter = old.mouse_filter
	fresh.focus_mode = old.focus_mode
	fresh.visible = old.visible
	old.replace_by(fresh)
	old.queue_free()
	return fresh


## Puts a text in, with {T}, {W}, {2} and so on as small signs. Words in `marks` get their own colour (word -> colour).
static func write(r: RichTextLabel, text: String, marks := {}) -> void:
	r.clear()
	if _token == null:
		_token = RegEx.create_from_string("\\{([^{}\\s]{1,6})\\}")
	var high := int(r.get_meta("size", 18) * 1.05)
	var at := 0
	for m in _token.search_all(text):
		_words(r, text.substr(at, m.get_start() - at), marks)
		var picture := Symbols.sign(m.get_string(1))
		if picture:
			r.add_image(picture, high, high, Color.WHITE, INLINE_ALIGNMENT_CENTER)
		else:
			r.add_text(m.get_string())
		at = m.get_end()
	_words(r, text.substr(at), marks)


static func _words(r: RichTextLabel, text: String, marks: Dictionary) -> void:
	while text != "":
		var first := -1
		var word := ""
		for w: String in marks:
			var i := text.find(w) if w != "" else -1
			if i >= 0 and (first < 0 or i < first):
				first = i
				word = w
		if first < 0:
			r.add_text(text)
			return
		r.add_text(text.left(first))
		r.push_color(marks[word])
		r.add_text(word)
		r.pop()
		text = text.substr(first + word.length())


## Lets a long text scroll once it is higher than this. Call it when the text is in the tree.
static func limit(r: RichTextLabel, high: float) -> void:
	if r.size.x < r.custom_minimum_size.x:
		r.size.x = r.custom_minimum_size.x
	var long := r.get_content_height() > high
	r.fit_content = not long
	r.scroll_active = long
	r.custom_minimum_size.y = high if long else 0.0
	r.mouse_filter = Control.MOUSE_FILTER_STOP if long else Control.MOUSE_FILTER_IGNORE


## Cuts the corners of a card's picture round, like those on the table.
static func rounded() -> ShaderMaterial:
	if _round == null:
		_round = ShaderMaterial.new()
		_round.shader = Shader.new()
		_round.shader.code = "shader_type canvas_item;
void fragment() {
	vec2 size = vec2(63.0, 88.0);
	vec2 d = abs(UV - 0.5) * size - size * 0.5 + 3.3;
	float far = length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - 3.3;
	COLOR.a *= 1.0 - smoothstep(-fwidth(far), 0.0, far);
}"
	return _round


## A picture of a card that fills in once it is there. Without an address it shows the back.
static func face(address: String, size: Vector2) -> TextureRect:
	var r := TextureRect.new()
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.custom_minimum_size = size
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.texture = Card.BACK
	r.material = rounded()
	if address != "":
		Forge.picture_for(r, address, r.set_texture)
	return r


static func empty(of: Node) -> void:
	for c in of.get_children():
		of.remove_child(c)
		c.queue_free()
