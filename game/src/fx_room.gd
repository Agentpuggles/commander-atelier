class_name Room
extends Node3D
## The room around the table: its model, the lights and the fire.

var env := Environment.new()
## In a game the study steps back: no chairs in the way, and one warm lamp over the table.
var playing := false: set = _set_playing
var calm := false: set = _set_calm          ## less movement
var _only_menu: Array = []
var _fire: OmniLight3D
var _spot: SpotLight3D
var _bulbs: Array = []                      ## [light, its strength in the menu]
var _candles: Array = []
var _dust: CPUParticles3D
var _dim := 0.0                             ## 0 in the menu, 1 in a game
var _time := 0.0


func _ready() -> void:
	var room: Node3D = (load("res://assets/room.glb") as PackedScene).instantiate()
	add_child(room)
	for m in room.find_children("*", "MeshInstance3D", true, false):
		if m.name in ["Wheel", "Ceiling", "Beams", "Chair1"]: m.visible = false # the last one would stand before the fire
		if m.name in ["Wax", "Flames", "Chair0", "Chair2"]: _only_menu.append(m)
		if m.name in ["Flames", "Embers", "Night"]:
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if m.name == "Flames": m.material_override = _burning()
	_lights()
	_flames()
	_motes()


func _set_playing(on: bool) -> void:
	playing = on
	for m in _only_menu: m.visible = not on


func _set_calm(on: bool) -> void:
	calm = on
	if _dust: _dust.visible = not on


## The candles shine by themselves, bright enough for a halo.
static func _burning() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(4.2, 2.1, 0.75)
	return m


## Dust in the light of the lamp.
func _motes() -> void:
	var p := CPUParticles3D.new()
	p.amount = 44
	p.lifetime = 16
	p.preprocess = 16
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(32, 7, 21)
	p.position = Vector3(0, 9, 0)
	p.direction = Vector3(1, 0.25, 0.2)
	p.spread = 80
	p.gravity = Vector3.ZERO
	p.initial_velocity_min = 0.10
	p.initial_velocity_max = 0.42
	p.scale_amount_min = 0.035
	p.scale_amount_max = 0.09
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 0.82, 0.55, 0))
	fade.set_color(1, Color(1, 0.82, 0.55, 0))
	fade.add_point(0.25, Color(1, 0.82, 0.55, 0.30))
	fade.add_point(0.75, Color(1, 0.82, 0.55, 0.26))
	p.color_ramp = fade
	var q := QuadMesh.new()
	q.material = spark()
	p.mesh = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	_dust = p


## The big cloth on the table.
func cloth() -> MeshInstance3D:
	return find_child("Felt", true, false)


func _lights() -> void:
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.01, 0.012, 0.03)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.56, 0.60)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 1.7
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.03
	env.glow_hdr_threshold = 1.2
	env.ssao_enabled = true
	env.ssao_radius = 3.0
	env.ssao_intensity = 2.0
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	_spot = SpotLight3D.new()
	_spot.position = Vector3(-4, 42, 5)
	_spot.rotation.x = -PI / 2 - 0.06
	_spot.light_color = Color(1, 0.88, 0.72)
	_spot.light_energy = 40
	_spot.spot_range = 110
	_spot.spot_angle = 50
	_spot.spot_attenuation = 1.0
	_spot.spot_angle_attenuation = 0.6
	_spot.shadow_enabled = true
	_spot.shadow_blur = 1.4
	_spot.light_size = 0.6
	add_child(_spot)
	_fire = _bulb(Vector3(0, -9, -51), Color(1, 0.45, 0.15), 34, 100)
	_fire.shadow_enabled = true
	_bulbs.append([_bulb(Vector3(0, 46, -2), Color(1, 0.72, 0.42), 10, 85), 10.0, 0.45])
	_bulbs.append([_bulb(Vector3(-62, 24, 1), Color(0.42, 0.56, 1), 18, 74), 18.0, 0.35])
	for x in [-20.5, 20.5]:
		var l := _bulb(Vector3(x, 26, -50), Color(1, 0.62, 0.3), 15, 46)
		_bulbs.append([l, 15.0, 0.5])
		_candles.append(l)
	# Low and warm from the side, so that wood and cards have an edge.
	_bulbs.append([_bulb(Vector3(36, 13, 29), Color(1, 0.70, 0.42), 0, 52), 0.0, 0.0, 9.0])


func _bulb(at: Vector3, color: Color, energy: float, reach: float) -> OmniLight3D:
	var l := OmniLight3D.new()
	l.position = at
	l.light_color = color
	l.light_energy = energy
	l.omni_range = reach
	add_child(l)
	return l


func _flames() -> void:
	var p := CPUParticles3D.new()
	p.position = Vector3(0, -16, -56)
	p.amount = 130
	p.lifetime = 1.3
	p.preprocess = 2
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(7, 0.6, 2)
	p.direction = Vector3.UP
	p.spread = 9
	p.gravity = Vector3(0, 7, 0)
	p.initial_velocity_min = 4
	p.initial_velocity_max = 9
	p.scale_amount_min = 2.2
	p.scale_amount_max = 5
	var size := Curve.new()
	size.add_point(Vector2(0, 0.5))
	size.add_point(Vector2(0.25, 1))
	size.add_point(Vector2(1, 0.05))
	p.scale_amount_curve = size
	var color := Gradient.new()
	color.set_color(0, Color(1, 0.70, 0.28, 0.42))
	color.set_color(1, Color(0.7, 0.08, 0.01, 0))
	color.add_point(0.4, Color(1, 0.36, 0.06, 0.34))
	p.color_ramp = color
	var q := QuadMesh.new()
	q.size = Vector2(0.75, 1.7)
	q.material = spark()
	p.mesh = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)


## A soft round light, for flames and sparks.
static func spark() -> StandardMaterial3D:
	var spot := GradientTexture2D.new()
	spot.fill = GradientTexture2D.FILL_RADIAL
	spot.fill_from = Vector2(0.5, 0.5)
	spot.fill_to = Vector2(0.5, 0)
	spot.gradient = Gradient.new()
	spot.gradient.set_color(0, Color.WHITE)
	spot.gradient.set_color(1, Color(1, 1, 1, 0))
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = spot
	m.disable_receive_shadows = true
	return m


func quality(level: int) -> void:
	env.ssao_enabled = level > 1
	env.glow_enabled = level > 0
	_spot.shadow_enabled = level > 0
	_fire.shadow_enabled = level > 1
	_dust.emitting = level > 0


func _process(delta: float) -> void:
	_time += delta
	_dim = move_toward(_dim, 1.0 if playing else 0.0, delta / 0.9)
	var d := smoothstep(0.0, 1.0, _dim)
	var flicker := 0.0 if calm else 0.15 * sin(_time * 9.1) * sin(_time * 5.3) + 0.09 * sin(_time * 17.0)
	_fire.light_energy = lerpf(36.0, 20.0, d) * (1.0 + flicker)
	for b in _bulbs:
		b[0].light_energy = lerpf(b[1], b[3] if b.size() > 3 else b[1] * b[2], d)
	for i in _candles.size():
		_candles[i].light_energy *= 1.0 + (0.0 if calm else 0.10 * sin(_time * (7.3 + i)) * sin(_time * 3.1 + i))
	_spot.position = Vector3(-4, 42, 5).lerp(Vector3(0, 46, 3), d)
	_spot.spot_angle = lerpf(50.0, 42.0, d)
	_spot.spot_angle_attenuation = lerpf(0.6, 0.55, d)
	_spot.light_energy = lerpf(40.0, 47.0, d)
	env.ambient_light_energy = lerpf(0.55, 0.50, d)
	env.ambient_light_color = Color(0.62, 0.56, 0.60).lerp(Color(0.66, 0.59, 0.57), d)
