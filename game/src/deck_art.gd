class_name DeckArt
## The painting on a deck's commander, and signs for its colours. Used wherever a deck is shown.

static var SHADER: Shader = preload("res://src/art.gdshader")


## A picture that fills in once it is there. It keeps to the size of its place.
static func painting(shade := 0) -> TextureRect:
	var r := TextureRect.new()
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = SHADER
	m.set_shader_parameter("shade", shade)
	m.set_shader_parameter("zoom", 1.0)  # unset, it cannot be tweened
	r.material = m
	r.resized.connect(func(): m.set_shader_parameter("size", r.size))
	r.modulate.a = 0.0
	return r


static func paint(r: TextureRect, id: String) -> void:
	var list: Array = Forge.covers.get(id, [])
	show_painting(r, "" if list.is_empty() else str(list[0]))


static func show_painting(r: TextureRect, address: String) -> void:
	if str(r.get_meta("shows", "")) == address: return
	r.set_meta("shows", address)
	r.modulate.a = 0.0
	if address == "": return
	Forge.picture_for(r, Forge.ART + address, func(t):
		if str(r.get_meta("shows", "")) != address: return
		r.texture = t
		if r.is_inside_tree(): r.create_tween().tween_property(r, "modulate:a", 1.0, 0.25)
		else: r.modulate.a = 1.0)


static func find(id: String, all: Array = Forge.decks) -> Dictionary:
	for d in all:
		if d.id == id: return d
	return {}


## "Arm for Battle [CMR] [2020]" -> "Arm for Battle  ·  2020"
static func nice(name: String) -> String:
	var m := RegEx.create_from_string("^(.+?)\\s*\\[[^\\]]*\\]\\s*\\[(\\d{4})\\]$").search(name)
	return name if m == null else "%s  ·  %s" % [m.get_string(1), m.get_string(2)]


## The colours of a deck as small mana signs.
static func pips(colors: String, size := 18.0) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 3)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for c in (colors if colors != "" else "C"):
		var r := TextureRect.new()
		r.texture = UI.Symbols.sign(c)
		r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		r.custom_minimum_size = Vector2(size, size)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(r)
	return h
