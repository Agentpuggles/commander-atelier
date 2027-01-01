class_name Fx
extends Node3D
## Short lights and numbers over the table. They only decorate: nothing waits for them, and too many are left out.

const MOST := 14
const HEAVY_LOSS := 6
const FLARE := preload("res://src/flare.gdshader")
static var BURST: Shader = preload("res://src/burst.gdshader")
static var DISSOLVE: Shader = preload("res://src/dissolve.gdshader")
static var ARROW: Shader = preload("res://src/arrow.gdshader")
static var _strip: ArrayMesh
var on := true
var busy := false                 ## the game runs so fast that nobody could see them
var _now := 0
var _arrows: Array[MeshInstance3D] = []


func _room() -> bool:
	return on and not busy and _now < MOST and is_inside_tree()


func _show(node: Node3D, seconds: float, step: Callable) -> void:
	_now += 1
	add_child(node)
	var t := node.create_tween()
	t.tween_method(step, 0.0, 1.0, seconds)
	t.tween_callback(func():
		_now -= 1
		node.queue_free())


## Light that runs outwards from a place on the table.
func ring(at: Vector3, color: Color, size := 4.0, seconds := 0.45, rays := 0.0, elevation := 0.03) -> void:
	if not _room():
		return
	var n := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	q.orientation = PlaneMesh.FACE_Y
	n.mesh = q
	var m := ShaderMaterial.new()
	m.shader = BURST
	m.set_shader_parameter("color", color)
	m.set_shader_parameter("rays", rays)
	n.material_override = m
	n.position = Vector3(at.x, elevation, at.z)
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_show(n, seconds, func(v): m.set_shader_parameter("t", v))


## One billboard per impact. All streaks share a single draw, with no particle nodes.
func flare(at: Vector3, color: Color, diameter: float, seconds: float, hollow := false) -> void:
	if not _room(): return
	var flash := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * diameter
	flash.mesh = quad
	flash.position = at
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := ShaderMaterial.new()
	material.shader = FLARE
	material.set_shader_parameter("tint", color)
	material.set_shader_parameter("hollow", hollow)
	material.set_shader_parameter("seed", randf_range(0.0, 38.0))
	flash.material_override = material
	_show(flash, seconds, func(t): material.set_shader_parameter("progress", t))


## One pulse per affected life dial, even when an army hits at once.
func life_change(at: Vector3, delta: int) -> void:
	if not _room() or delta == 0: return
	if delta > 0:
		ring(at, Color("66edc2ac"), 3.8, 0.52, 0.24, at.y)
	elif delta <= -HEAVY_LOSS:
		flare(at, Color("ff9a42"), 8.5, 0.68, true)
		ring(at, Color("ff823ace"), 5.4, 0.48, 0.85, at.y)
		sparks(at, Color("ffae58"), 12)
	elif delta <= -2:
		flare(at, Color("ff9457bb"), 6.0, 0.46, true)


func clash(at: Vector3) -> void:
	if not _room(): return
	flare(at, Color("a1eaff"), 4.8, 0.38)
	ring(at, Color("87daff"), 3.0, 0.32, 0.62, at.y)
	sparks(at, Color("b1eaff"), 7)


## Coloured light that falls on the cards and the cloth around, and goes out.
func glow(at: Vector3, color: Color, strength: float, seconds: float) -> void:
	if not _room(): return
	var l := OmniLight3D.new()
	l.light_color = color.lerp(Color.WHITE, 0.25)
	l.omni_range = 9.0
	l.light_specular = 0.2
	l.position = Vector3(at.x, 2.6, at.z)
	l.light_energy = 0.0
	_show(l, seconds, func(v): l.light_energy = strength * minf(v * 9.0, 1.0) * pow(1.0 - v, 1.6))


## Something heavy comes down.
func thump(at: Vector3, color: Color, power: int) -> void:
	if not _room(): return
	var much := clampf((power - 4) / 6.0, 0.0, 1.0)
	flare(at + Vector3.UP * 0.35, Color("ffd399"), 5.0 + much * 2.5, 0.51)
	ring(at, Color(color.lerp(Color(1, 0.85, 0.6), 0.5), 0.5), 4.4 + 2.6 * much, 0.42, 0.45)
	sparks(at, Color("e6c79a"), 8 + int(8 * much))


## A commander comes to the table.
func flourish(at: Vector3, color: Color) -> void:
	if not _room():
		return
	flare(at + Vector3.UP * 0.45, Color("ffcc72"), 10.0, 0.84)
	ring(at, Color(color, 0.55), 7.0, 0.55, 0.6)
	ring(at, Color(color.lerp(Color.WHITE, 0.55), 0.42), 11.0, 0.95, 0.25)
	glow(at, color, 7.0, 0.9)
	var n := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 1.5
	c.bottom_radius = 1.35
	c.height = 6
	c.cap_top = false
	c.cap_bottom = false
	n.mesh = c
	var m := ShaderMaterial.new()
	m.shader = BURST
	m.set_shader_parameter("color", Color(color, 0.4))
	m.set_shader_parameter("pillar", true)
	n.material_override = m
	n.position = Vector3(at.x, 3, at.z)
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_show(n, 0.6, func(v): m.set_shader_parameter("t", v))
	sparks(at, color, 14)


func sparks(at: Vector3, color: Color, n := 16) -> void:
	if not _room():
		return
	var p := CPUParticles3D.new()
	p.amount = n
	p.one_shot = true
	p.explosiveness = 0.85
	p.lifetime = 0.9
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(0.7, 0.05, 1)
	p.direction = Vector3.UP
	p.spread = 50
	p.initial_velocity_min = 2
	p.initial_velocity_max = 6
	p.gravity = Vector3(0, -6, 0)
	p.scale_amount_min = 0.07
	p.scale_amount_max = 0.18
	var fade := Gradient.new()
	fade.set_color(0, color.lightened(0.4))
	fade.set_color(1, Color(color, 0))
	p.color_ramp = fade
	var q := QuadMesh.new()
	q.material = Room.spark()
	p.mesh = q
	p.position = at
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_show(p, 1.0, func(_v): pass)
	p.emitting = true


## What is left of a card that is gone. `color`: how its edge burns.
func dissolve(card: Card, color: Color) -> void:
	if not _room() or card.picture == null:
		return
	var n := MeshInstance3D.new()
	n.mesh = Card.shape()
	var m := ShaderMaterial.new()
	m.shader = DISSOLVE
	m.set_shader_parameter("picture", card.picture)
	m.set_shader_parameter("pattern", _noise())
	m.set_shader_parameter("color", color)
	n.material_override = m
	n.transform = card.transform
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var from := n.position
	_show(n, 0.6, func(v):
		m.set_shader_parameter("t", v)
		n.position = from + Vector3.UP * v * 0.5)


static var _cloud: NoiseTexture2D
static func _noise() -> NoiseTexture2D:
	if _cloud == null:
		_cloud = NoiseTexture2D.new()
		_cloud.width = 128
		_cloud.height = 128
		_cloud.seamless = true
		_cloud.noise = FastNoiseLite.new()
		_cloud.noise.frequency = 0.035
	return _cloud


## A number that rises and fades: life won or lost.
func number(at: Vector3, text: String, color: Color) -> void:
	if not on or _now >= MOST * 2 or not is_inside_tree():
		return
	var l := Label3D.new()
	l.font = Badge.font()
	l.text = text
	l.font_size = 96
	l.outline_size = 26
	l.outline_modulate = Color(0.03, 0.02, 0.03)
	l.modulate = color
	l.pixel_size = 0.014
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.render_priority = 9
	l.outline_render_priority = 8
	l.position = at
	_show(l, 1.3, func(v):
		l.position = at + Vector3.UP * (1.0 - pow(1.0 - v, 3)) * 2.2
		l.scale = Vector3.ONE * (1.0 + 0.6 * exp(-v * 14.0))
		var a := 1.0 - smoothstep(0.65, 1.0, v)
		l.modulate.a = a
		l.outline_modulate.a = a)


## Shows exactly these arrows: [from, to, color].
func arrows(list: Array) -> void:
	while _arrows.size() < list.size():
		var n := MeshInstance3D.new()
		n.mesh = strip()
		n.custom_aabb = AABB(Vector3(-40, -2, -30), Vector3(80, 30, 60))
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var m := ShaderMaterial.new()
		m.shader = ARROW
		m.render_priority = 5
		n.material_override = m
		add_child(n)
		_arrows.append(n)
	for i in _arrows.size():
		_arrows[i].visible = i < list.size()
		if i < list.size():
			var m: ShaderMaterial = _arrows[i].material_override
			var a: Vector3 = list[i][0]
			var b: Vector3 = list[i][1]
			m.set_shader_parameter("from", a)
			m.set_shader_parameter("to", b)
			m.set_shader_parameter("high", clampf(a.distance_to(b) * 0.13, 0.35, 2.6))
			m.set_shader_parameter("color", list[i][2])


static func strip() -> ArrayMesh:
	if _strip:
		return _strip
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 40
	for i in n:
		for v in [[0, 0], [0, 1], [1, 1], [0, 0], [1, 1], [1, 0]]:
			st.set_uv(Vector2((i + v[0]) / float(n), v[1]))
			st.add_vertex(Vector3((i + v[0]) / float(n), 0, v[1]))
	_strip = st.commit()
	return _strip
