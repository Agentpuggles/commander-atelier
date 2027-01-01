class_name Lead
extends Node3D
## Your commander, standing over the table in the light of the fire while you are in the menu. It keeps its place on the screen.

const HIGH := 0.47              ## of the window
const DEPTH := 26.0
const EDGE := 54.0
const STEP := 0.60              ## how far the second of two commanders stands beside the first, in widths

var calm := false
var _cards: Array = []
var _shows := []
var _on := false
var _there := 0.0               ## 0 away, 1 fully there
var _time := 0.0
var _lamp := OmniLight3D.new()


func _ready() -> void:
	visible = false
	_lamp.light_color = Color(1, 0.86, 0.66)
	_lamp.omni_range = 12
	_lamp.position = Vector3(-3.5, 4.5, 6.5)
	add_child(_lamp)
	set_process(false)


static func _high(n: int) -> float:
	return HIGH if n < 2 else HIGH * 0.80


## How much of a window of this height the cards take up at the right.
static func room(high: float, n: int) -> float:
	return high * _high(n) * Card.W / Card.H * (1.0 if n < 2 else 1.0 + STEP) + EDGE


## The pictures of one or two commanders. Without any, a card face down: a deck left to chance.
func show_cards(addresses: Array, on: bool) -> void:
	_on = on
	if on:
		if addresses != _shows or _cards.is_empty():
			_shows = addresses.duplicate()
			_deal()
		visible = true
	set_process(visible)


func _deal() -> void:
	for c in _cards: c.queue_free()
	_cards.clear()
	var n := clampi(_shows.size(), 1, 2)
	for i in n:
		var c := Card.new(false)
		c.sleeve(Table.SEATS[0].color)
		add_child(c)
		var side := i - (n - 1) / 2.0
		c.transform = Transform3D(Basis(Vector3.BACK, -side * 0.12) * Basis(Vector3.RIGHT, PI / 2), Vector3(side * STEP * Card.W, -absf(side) * 0.06, i * 0.06))
		c.set_process(false)
		c.glow(Color(1.0, 0.72, 0.34, 0.20))
		c.own_light(0.55)
		_cards.append(c)
		if i < _shows.size():
			Forge.picture_for(c, _shows[i], func(t):
				c.picture = t
				c._front.set_shader_parameter("picture", t)
				c._dress())
	if not calm: _there = minf(_there, 0.35)


func _process(delta: float) -> void:
	_time += delta
	_there = move_toward(_there, 1.0 if _on else 0.0, delta / (0.01 if calm else 0.55))
	var camera := get_viewport().get_camera_3d()
	if _there <= 0.0 and not _on or camera == null:
		visible = false
		set_process(false)
		return
	var k := 1.0 - pow(1.0 - _there, 3.0)
	var size := get_viewport().get_visible_rect().size
	var n := _cards.size()
	var seen := 2.0 * DEPTH * tan(deg_to_rad(camera.fov) / 2.0)
	var look := Vector2.ZERO if calm else (get_viewport().get_mouse_position() / size - Vector2(0.8, 0.6)).clampf(-0.6, 0.6)
	var time := 0.0 if calm else _time
	var turn := Basis.from_euler(Vector3(-0.05 + look.y * 0.15, -0.10 + sin(time * 0.55) * 0.09 + look.x * 0.30 + (1.0 - k) * 1.5, 0))
	var at := Vector2(size.x - EDGE - (room(size.y, n) - EDGE) / 2.0, size.y * (0.955 - _high(n) / 2.0) + sin(time * 0.8) * 5.0 + (1.0 - k) * 90.0)
	transform = Transform3D((camera.basis * turn).scaled(Vector3.ONE * seen * _high(n) / Card.H * lerpf(0.6, 1.0, k)), camera.project_position(at, DEPTH))
	_lamp.light_energy = 2.2 * k
