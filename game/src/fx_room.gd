class_name Room
extends Node3D
## The room around the table: its model, the lights and the fire.

var overhead: Array = []
var env := Environment.new()
var _fire: OmniLight3D
var _spot: SpotLight3D
var _time := 0.0


func _ready() -> void:
	var room: Node3D = (load("res://assets/room.glb") as PackedScene).instantiate()
	add_child(room)
	for m in room.find_children("*", "MeshInstance3D", true, false):
		if m.name in ["Wheel", "Ceiling", "Beams"]: m.visible = false
		if m.name in ["Wax","Flames"]: overhead.append(m)
		if m.name in ["Flames", "Embers", "Night"]:
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_lights()
	_flames()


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
	_bulb(Vector3(0, 46, -2), Color(1, 0.72, 0.42), 10, 85)
	_bulb(Vector3(-62, 24, 1), Color(0.42, 0.56, 1), 18, 74)
	for x in [-20.5, 20.5]:
		_bulb(Vector3(x, 26, -50), Color(1, 0.62, 0.3), 12, 46)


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


func _process(delta: float) -> void:
	_time += delta
	_fire.light_energy = 34.0 + 5.0 * sin(_time * 9.1) * sin(_time * 5.3) + 3.0 * sin(_time * 17.0)
