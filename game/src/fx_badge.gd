class_name Badge
extends Node3D
## A number on a small plate. It stands up a little towards you, whichever way its card lies.

const LOOKS := {
	pt = [Color(0.05, 0.05, 0.085), Color(0.93, 0.87, 0.72), Color(1, 0.97, 0.9)],
	loyalty = [Color(0.17, 0.10, 0.34), Color(0.78, 0.68, 1.0), Color(1, 1, 1)],
	hurt = [Color(0.68, 0.06, 0.05), Color(1.0, 0.62, 0.5), Color(1, 1, 1)],
	count = [Color(0.80, 0.60, 0.24), Color(0.25, 0.16, 0.05), Color(0.09, 0.05, 0.02)],
	more = [Color(0.04, 0.30, 0.20), Color(0.5, 0.95, 0.72), Color(1, 1, 1)],
	less = [Color(0.36, 0.06, 0.20), Color(1.0, 0.55, 0.72), Color(1, 1, 1)],
	note = [Color(0.07, 0.17, 0.30), Color(0.6, 0.82, 1.0), Color(1, 1, 1)],
	tax = [Color(0.24, 0.14, 0.03), Color(1.0, 0.80, 0.36), Color(1, 0.90, 0.6)],
}
const LEAN := 0.62                ## how far a plate leans up from the table, in radians
static var SHADER: Shader = preload("res://src/badge.gdshader")
static var _font: Font
static var _plates := {}          ## look and width -> [mesh, material], shared by all
var _plate := MeshInstance3D.new()
var _label := Label3D.new()
var _now := ""
var wide := 0.0


static func font() -> Font:
	if _font == null:
		var f: FontFile = ThemeDB.fallback_font.duplicate()
		f.generate_mipmaps = true
		var v := FontVariation.new()
		v.base_font = f
		v.variation_embolden = 0.7
		_font = v
	return _font


func _init() -> void:
	_plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_plate)
	_label.font = font()
	_label.font_size = 64
	_label.outline_size = 0
	_label.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_label.position.z = 0.006
	_label.render_priority = 4
	_label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_label)
	visible = false


## Empty text hides it. `tall` is the height of the plate.
func write(text: String, look := "pt", tall := 0.62) -> void:
	visible = text != ""
	var key := "%s|%s|%.2f" % [text, look, tall]
	if key == _now or text == "":
		return
	_now = key
	var pixel := tall / 82.0
	var long := font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 64).x * pixel
	wide = snappedf(maxf(tall * 1.12, long + tall * 0.55), 0.05)
	var which := "%s|%.2f|%.2f" % [look, wide, tall]
	if not _plates.has(which):
		var q := QuadMesh.new()
		q.size = Vector2(wide, tall)
		var m := ShaderMaterial.new()
		m.shader = SHADER
		m.render_priority = 3
		m.set_shader_parameter("color", LOOKS[look][0])
		m.set_shader_parameter("border", LOOKS[look][1])
		m.set_shader_parameter("size", q.size)
		_plates[which] = [q, m]
	_plate.mesh = _plates[which][0]
	_plate.material_override = _plates[which][1]
	_label.text = text
	_label.pixel_size = pixel
	_label.modulate = LOOKS[look][2]


## The way a plate faces, seen from a card that lies like this.
static func upright(card: Basis) -> Basis:
	return card.orthonormalized().inverse() * Basis(Vector3.RIGHT, LEAN - PI / 2)
