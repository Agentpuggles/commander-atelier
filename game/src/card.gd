class_name Card
extends Node3D
## One card on the table. It only knows how it looks and where it is going.

const W := 1.6
const H := 2.235
const THICK := 0.026
const TURN := 0.16                ## seconds for a tap, an untap or a flip
static var BACK: Texture2D = preload("res://assets/back.png")
static var PATTERN: Texture2D = preload("res://assets/sleeve.png")
static var LOOK: Shader = preload("res://src/card.gdshader")
static var SLEEVE: Shader = preload("res://src/sleeve.gdshader")
static var GLOW: Shader = preload("res://src/glow.gdshader")
static var _shape: ArrayMesh
static var _box: BoxShape3D
static var _light: QuadMesh
static var _sleeves := {}         ## colour -> [back, edge], shared by all cards of that colour

var quiet := false
var caption: Label3D
var handle := ""
var info := {}
var goal := Transform3D(): set = _set_goal
var fast := 11.0
var held := false                 ## in your hand right now: the table leaves it alone
var flipped := false: set = _set_flipped
var sleeve_color := Color(0.12, 0.12, 0.2)
var picture: Texture2D
var _body := MeshInstance3D.new()
var _front := ShaderMaterial.new()
var _glow: MeshInstance3D
var _badges := {}                 ## name -> Badge, made when needed
var _numbers := true
var _tall := 0.62
var _shown := ""
var _other_side := ""
var _lift := 0.0
var _at := Vector3.ZERO
var _from := Quaternion.IDENTITY
var _to := Quaternion.IDENTITY
var _turned := 1.0                ## 0 to 1 on the way from _from to _to
var _kick := Vector3.ZERO
var _kicked := 1.0
var _speed := Vector3.ZERO


func _init(can_click := true) -> void:
	_body.mesh = shape()
	_front.shader = LOOK
	_front.set_shader_parameter("picture", BACK)
	add_child(_body)
	sleeve(sleeve_color)
	if not can_click:
		return
	if _box == null:
		_box = BoxShape3D.new()
		_box.size = Vector3(W, 0.05, H)
	var area := StaticBody3D.new()
	var form := CollisionShape3D.new()
	form.shape = _box
	area.add_child(form)
	area.set_meta("card", self)
	add_child(area)


## A thin plate with round corners: front, back, edge.
static func shape() -> ArrayMesh:
	if _shape:
		return _shape
	var ring := PackedVector2Array()
	var r := 0.085
	for corner in 4:
		var middle := Vector2((W / 2 - r) * [1, -1, -1, 1][corner], (H / 2 - r) * [1, 1, -1, -1][corner])
		for i in 5:
			var a := (corner + i / 4.0) * PI / 2
			ring.append(middle + Vector2(cos(a), sin(a)) * r)
	_shape = ArrayMesh.new()
	for part in 3:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in ring.size():
			var a := ring[i]
			var b := ring[(i + 1) % ring.size()]
			if part < 2:
				var up := 1.0 if part == 0 else -1.0
				for p in ([Vector2.ZERO, a, b] if part == 0 else [Vector2.ZERO, b, a]):
					st.set_normal(Vector3(0, up, 0))
					st.set_uv(Vector2(0.5 + up * p.x / W, 0.5 + p.y / H))
					st.add_vertex(Vector3(p.x, up * THICK / 2, p.y))
			else:
				for v in [[b, 1], [a, 1], [a, 0], [b, 1], [a, 0], [b, 0]]:
					var p: Vector2 = v[0]
					st.set_normal(Vector3(p.x / W, 0, p.y / H).normalized())
					st.set_uv(Vector2(0, v[1]))
					st.add_vertex(Vector3(p.x, (v[1] - 0.5) * THICK, p.y))
		st.commit(_shape)
	return _shape


static func sleeve_of(color: Color) -> Array:
	if not _sleeves.has(color):
		var both := []
		for edge in [false, true]:
			var m := ShaderMaterial.new()
			m.shader = SLEEVE
			m.set_shader_parameter("pattern", PATTERN)
			m.set_shader_parameter("color", color)
			m.set_shader_parameter("edge", edge)
			both.append(m)
		_sleeves[color] = both
	return _sleeves[color]


## The colour of its owner. Without a picture the back is on both sides.
func sleeve(color: Color) -> void:
	sleeve_color = color
	_front.set_shader_parameter("sleeve", color)
	_dress()


func _dress() -> void:
	var both := sleeve_of(sleeve_color)
	_body.set_surface_override_material(0, _front if picture else both[0])
	_body.set_surface_override_material(2, both[1])
	if not flipped:
		_body.set_surface_override_material(1, both[0])


func show_info(c: Dictionary) -> void:
	var before := info
	info = c
	var address := str(c.get("img", ""))
	if address != _shown:
		_shown = address
		picture = null
		_dress()
		if caption: caption.visible=false
		if address != "" and not c.get("down",false):
			if caption==null:
				caption=Label3D.new()
				caption.font = Badge.font()
				caption.font_size = 48
				caption.pixel_size = 0.00355
				caption.outline_size = 14
				caption.rotation.x = -PI/2
				caption.position = Vector3(0,0.026,-0.33)
				caption.width = 407
				caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				caption.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(caption)
			var cost := str(c.get("text","")).get_slice("\n",0)
			caption.text = str(c.name) + ("\n"+cost if cost.begins_with("{") and cost.length()<22 else "")
			caption.visible=true
		if address == "":
			picture = null
			_dress()
		else:
			Forge.picture_for(self, address, func(t):
				if is_instance_valid(self) and _shown == address:
					picture = t
					if caption: caption.visible=false
					_front.set_shader_parameter("picture", t)
					_dress())
	var field: bool = c.get("zone", "") == "battlefield"
	_front.set_shader_parameter("grey", 0.4 if field and c.get("sick", false) and c.get("kind", "") == "creature" else 0.0)
	_front.set_shader_parameter("dim", 0.22 if field and c.get("tapped", false) else 0.0)
	_write_numbers()
	if not quiet and field and int(c.get("dmg", 0)) > int(before.get("dmg", 0)):
		flash()


## Cards under others in a stack do not show their numbers. `tall`: how high the plates are.
func numbers(on: bool, tall := 0.62) -> void:
	if on != _numbers or tall != _tall:
		_numbers = on
		_tall = tall
		_write_numbers()


func _write_numbers() -> void:
	var on: bool = _numbers and info.get("zone", "") == "battlefield" and not flipped
	var pt := str(info.get("pt", "")) if on else ""
	var look := "loyalty" if info.get("kind", "") == "planeswalker" else "pt"
	if info.has("dmg") and "/" in pt: # what is left of it, in red
		pt = "%s/%d" % [pt.get_slice("/", 0), int(pt.get_slice("/", 1)) - int(info.dmg)]
		look = "hurt"
	badge("pt", pt, look, _tall)
	var notes := notes_of(str(info.get("counters", ""))) if on else []
	for i in 3:
		badge("note%d" % i, notes[i][0] if i < notes.size() else "", notes[i][1] if i < notes.size() else "note", _tall * 0.82)


## "P1P1 x3, Charge x2" -> [["+3", "more"], ["2 Charge", "note"]]
static func notes_of(counters: String) -> Array:
	var out := []
	for part in counters.split(", ", false):
		var cut := part.rfind(" x")
		var what := part.left(cut) if cut > 0 else part
		var n := int(part.substr(cut + 2)) if cut > 0 else 1
		match what.to_upper():
			"LOYALTY": pass
			"P1P1", "+1/+1": out.append(["+%d" % n, "more"])
			"M1M1", "-1/-1": out.append(["-%d" % n, "less"])
			_: out.append(["%d %s" % [n, what.capitalize().left(2)], "note"])
	return out


func count(n: int) -> void:
	badge("count", "×%d" % n if n > 1 else "", "count", _tall)


func badge(name: String, text: String, look: String, tall: float) -> void:
	var b: Badge = _badges.get(name)
	if b == null:
		if text == "":
			return
		b = Badge.new()
		_badges[name] = b
		add_child(b)
	b.write(text, look, tall)
	_stand()


## Every number stands upright for you, wherever its place on the card is now.
func _stand() -> void:
	if _badges.is_empty():
		return
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var up := transform.basis.orthonormalized().inverse()*cam.basis if cam else Badge.upright(transform.basis)
	var tapped: bool = info.get("tapped", false) and info.get("zone", "") == "battlefield"
	var high := _tall * 0.5 * sin(Badge.LEAN) + 0.03
	# Counters start in the middle and go on away from the p/t: towards the owner's top edge, or for the players at the sides towards you.
	var top := Basis(Vector3.UP, PI / 2) * Vector3.FORWARD if tapped else Vector3.FORWARD
	var next := top if absf((transform.basis.orthonormalized() * top).z) > 0.7 else up * Vector3(0, -cos(Badge.LEAN), -sin(Badge.LEAN))
	for name in _badges:
		var b: Badge = _badges[name]
		if not b.visible:
			continue
		var place := Vector3(0, high, 0)
		match name:
			# The lower right corner as the owner sees it, also when the card is tapped: so no number meets its neighbour's.
			"pt": place += Basis(Vector3.UP, PI / 2) * Vector3(W * 0.27, 0, W * 0.36) if tapped else Vector3(W * 0.27, 0, H * 0.35)
			"count": place += Basis(Vector3.UP, PI / 2) * Vector3(W * 0.27, 0.02, -W * 0.2) if tapped else Vector3(W * 0.12, 0.02, -H * 0.3)
			"bond": place += Vector3(-0.25,0.01,-0.74)
			"tax": place += Vector3(0, 0.02, H * 0.42)
			_: place += top * (W * 0.12 if tapped else H * 0.10) + next * (int(name.right(1)) * _tall * 0.75)
		b.transform = Transform3D(up, place)


func glow(color) -> void:
	if color == null:
		if _glow:
			_glow.visible = false
		return
	if _glow == null:
		if _light == null:
			_light = QuadMesh.new()
			_light.size = Vector2(W * 81.0 / 63.0, H * 106.0 / 88.0)
			_light.orientation = PlaneMesh.FACE_Y
		_glow = MeshInstance3D.new()
		_glow.mesh = _light
		var m := ShaderMaterial.new()
		m.shader = GLOW
		_glow.material_override = m
		_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_glow)
	_glow.visible = true
	(_glow.material_override as ShaderMaterial).set_shader_parameter("color", color)


func own_light(v: float) -> void:
	_front.set_shader_parameter("own_light", v)


## A short red light: it was hit.
func flash() -> void:
	if not is_inside_tree():
		return
	var t := create_tween()
	t.tween_method(func(v): _front.set_shader_parameter("flash", Color(1, 0.1, 0.05, v)), 0.9, 0.0, 0.45)


## Jumps that way and comes back, as an attacker does.
func lunge(way: Vector3) -> void:
	_kick = way
	_kicked = 0.0
	set_process(true)


## Shows its other side, when there is a picture of it.
func turn_over(on: bool) -> void:
	var address := str(info.get("img2", ""))
	if not on or address == "":
		flipped = false
		return
	Forge.picture_for(self, address, func(t):
		if is_instance_valid(self) and str(info.get("img2", "")) == address and Input.is_key_pressed(KEY_F):
			if _other_side != address:
				_other_side = address
			var m := ShaderMaterial.new()
			m.shader = LOOK
			m.set_shader_parameter("picture", t)
			m.set_shader_parameter("sleeve", sleeve_color)
			_body.set_surface_override_material(1, m)
			flipped = true)


func _set_flipped(on: bool) -> void:
	if on == flipped:
		return
	flipped = on
	_write_numbers()
	set_process(true)


## Where it should lie. Long ways are flown in an arc.
func go(to: Transform3D, now := false) -> void:
	if now:
		transform = to
		_at = to.origin
		_to = _facing(to.basis)
		_from = _to
		_turned = 1.0
		_lift = 0.0
	elif to.origin.distance_to(goal.origin) > 2.5:
		_lift = minf(2.2, to.origin.distance_to(_at) * 0.16)
	goal = to
	if now:
		_stand()


## The hand moves with the camera while its draw and hover animations continue.
func follow_camera(change: Transform3D) -> void:
	_at = change * _at
	var rotation_step := change.basis.get_rotation_quaternion()
	_from = (rotation_step*_from).normalized()
	_to = (rotation_step*_to).normalized()
	transform = change * transform


func _set_goal(to: Transform3D) -> void:
	goal = to
	set_process(true)


func _facing(b: Basis) -> Quaternion:
	var q := b.get_rotation_quaternion()
	return q * Quaternion(Vector3.BACK, PI) if flipped else q


func _process(delta: float) -> void:
	# Turning has its own short motion, which ends exactly where it should.
	if quiet and not held:
		transform = goal
		if flipped: transform.basis = transform.basis * Basis(Vector3.BACK,PI)
		_at = goal.origin
		_stand()
		set_process(false)
		return
	var want := _facing(goal.basis)
	if not want.is_equal_approx(_to) and not want.is_equal_approx(-_to):
		_from = transform.basis.get_rotation_quaternion()
		_to = want
		_turned = 0.0
	_turned = minf(1.0, _turned + delta / TURN)
	var turn := _to if _turned >= 1.0 else _from.slerp(_to, 1.0 - (1.0 - _turned) * (1.0 - _turned))
	var k := 1.0 - exp(-fast * delta)
	var before := _at
	_at = _at.lerp(goal.origin + Vector3.UP * _lift, k)
	_lift = lerpf(_lift, 0.0, k * 0.7)
	var size := transform.basis.get_scale().lerp(goal.basis.get_scale(), k)
	var still := _turned >= 1.0 and _kicked >= 1.0 and not held and _at.distance_squared_to(goal.origin) < 0.000004 and size.is_equal_approx(goal.basis.get_scale())
	if still:
		_at = goal.origin
		size = goal.basis.get_scale()
		_lift = 0.0
		if not flipped and _body.get_surface_override_material(1) != sleeve_of(sleeve_color)[0]:
			_dress()
		set_process(false)
	var b := Basis(turn)
	if held:
		# It leans into the movement, like a card between two fingers.
		_speed = _speed.lerp((_at - before) / maxf(delta, 0.001), 1.0 - exp(-10.0 * delta))
		var lean := Vector3(_speed.z, 0, -_speed.x) * 0.014
		if lean.length() > 0.001:
			b = Basis(lean.normalized(), minf(lean.length(), 0.4)) * b
	var jump := Vector3.ZERO
	if _kicked < 1.0:
		_kicked = minf(1.0, _kicked + delta / 0.38)
		# A brief wind-up, contact, then a softer return to the original slot.
		var reach := smoothstep(0.10,0.43,_kicked) - smoothstep(0.48,1.0,_kicked)
		var windup := 0.12*sin(PI*minf(1.0,_kicked/0.23))
		jump = _kick*(reach-windup) + Vector3.UP*0.38*sin(PI*_kicked)
	transform = Transform3D(b.scaled_local(size), _at + jump)
	_stand()

func pickable(on: bool) -> void:
	var area := get_child(1) as StaticBody3D if get_child_count()>1 else null
	if area: area.collision_layer = 1 if on else 0

func park() -> void:
	visible = false
	pickable(false)
	if has_meta("landing"): remove_meta("landing")
