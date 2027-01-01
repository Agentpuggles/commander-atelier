class_name Table
extends Node3D
## The table and everything on it. Shows what Forge says and tells what you point at. Units: 1 is about 4 cm.
## Four players sit round one cloth: 0 = lower left, 1 = upper left, 2 = upper right, 3 = lower right. Every place is written once, as its
## owner sees it: x to the right, z from the edge of the table (0) to its middle (minus). seat_frame() turns it to the seat.

signal heavy_landed
signal clicked(handle: String)
signal pointed(handle: String)            ## empty when nothing is under the pointer
signal pile_opened(seat: int, zone: String)
signal asked(handle: String, zone: String) ## you dropped a card of yours on another place
signal arranged(list: Array)              ## you moved cards: [{card, x, z, turn}] as you see them, turn in degrees; {card, tidy = true} = back to its default place

const TX := 26.30                          ## half the cloth, from left to right
const TZ := 16.48                          ## half the cloth, from you to the player across
const SEATS := [
	{name = "Sapphire", color = Color(0.22, 0.45, 0.98)},
	{name = "Ruby", color = Color(0.78, 0.10, 0.20)},
	{name = "Emerald", color = Color(0.25, 0.82, 0.50)},
	{name = "Amber", color = Color(0.98, 0.68, 0.16)},
]
const FOV := 36.0
const STACK_SIZE := 1.42                  ## a spell that waits is larger than the cards in play
const HAND_AT := 9.0
const HAND_TALL := 0.244
const HAND_SEEN := 0.264                  ## includes the margin below the hand
const DIVIDER := -6.02
const PIN_MARGIN := 1.39                 ## half the diagonal of a card including rotation
## All cards on the table have one size. Crowding never changes card size.
const SIZES := [1.0]
static var big := 1.0
var overflow := [{}, {}, {}, {}]
var focus_seat := -1
var _prints: Array = []
const Combat := preload("res://src/hud_combat.gd")
var _manual_view := false
const MAT_PITCH := 70.0
const MIN_PITCH := 35.0
var _pitch := 81.0
var _yaw := 0.0
var _distance := 48.0
var _pivot := Vector3.ZERO
var _camera_button := 0
var with_hud := false
var reduced := false
var score: Array = []
const LONG := 24.8
const SHORT := 14.0
const LIP := 0.17
const PHASE := preload("res://src/hud_phase.gd")
const WORDS := preload("res://src/hud_words.gd")
var phase_marks: Array = []
const PAD := 0.13

const COLORS := {can = Color(0.17, 1, 0.88, 0.92), pick = Color(1, 0.78, 0.25, 0.95), target = Color(1, 0.36, 0.2, 0.95), chosen = Color(0.35, 1, 0.45, 1), held = Color(1, 1, 1, 0.8)}

var camera := Camera3D.new()
var room := Room.new()
var fx := Fx.new()
var nodes := {}                           ## handle -> Card
var hover := ""
var lead := Lead.new()                    ## your commander behind the menu
var playing := false:
	set(value):
		playing = value
		room.playing = value
		if value: lead.show_cards([], false)
		for l in _prints: l[0].visible = value
		for l in score: l.visible = value
		for group in phase_marks:
			for pair in group: pair[0].visible = value
## Space the panels need, in the units of the window's own 1600 x 900. The table and your hand stay clear of it.
var room_top := 100.0
var room_left := 446.0:
	set(value):
		if hand_left == room_left: hand_left = value
		room_left = value
var hand_left := 446.0                    ## the same for your hand, which steps aside for an open reader
var room_right := 392.0
var _cloth := ShaderMaterial.new()
var _edge := ShaderMaterial.new()
var _piles: Array = []                    ## seat -> its library: [pieces, badge]
var _hands: Array = [[], [], [], []]      ## the backs the others hold
var _ghosts: Array = []                   ## seat -> two commander places: [picture, tax badge]
var _commanders := {}                     ## "owner/number" -> what is known of that commander
var _links: Array = []                    ## [from, to, color], each end a Card or a place
var _hand: Array[Card] = []
var _kept := [{}, {}, {}, {}]             ## seat -> {level, at = {what -> [row, x]}}: cards keep their place while others come and go
var _signs := [0, 0, 0, 0]                ## seat -> what its part of the table was made from
var _by_hand := {}                        ## your cards you have moved: handle -> Vector3(x, z, turn in radians)
var _order := {}                          ## handle -> which was laid down later
var _laid := 0
var _size_turn := -1
var _size_sign := 0
var _tidied := {}                         ## handle -> the `at` that no longer counts
var _moved := {}
var _tell := 0.0
# The pointer
var _press := Vector2.ZERO
var _pressed: Card = null
var _pressing := false
var _doing := ""                          ## "", "hand", "cards" or "box"
var _drag: bool:                          ## something is being moved: the panels leave the keys alone
	get: return _doing != ""
var _chosen := {}                         ## handle -> true, chosen with the box or Shift
var _held := {}                           ## handle -> its offset from the pointer
var _tails := {}                          ## what is attached to those: handle -> [host, how it lies from there]
var _turning := 0.0
var _box := MeshInstance3D.new()
var _box_from := Vector3.ZERO
var _point_at := Vector3.ZERO
var _hint := 0.0
var _lanes: Array = []                    ## the lights of _make_lanes()
var _landing := [0.0, 0.0]                ## how bright they are
var _spells: Array = []                   ## what waits on the stack, the next one first
var _shown_life := [0.0, 0.0, 0.0, 0.0]   ## the dials count up and down
# The view
var _time := 0.0
# What was, to see what changed
var _life := [null, null, null, null]
var _active := -1
var _phase := ""
var _light := [0.0, 0.0, 0.0, 0.0]
var _sweep := [1.0, 1.0, 1.0, 1.0]
var _hurt := [0.0, 0.0, 0.0, 0.0]
var _wound := 0.0                         ## how bad your last loss was, 0 to 1
var _recent := 0.0


func _ready() -> void:
	reduced = bool(Forge.kept("reduced",false))
	add_child(room)
	room.calm = reduced
	add_child(fx)
	lead.calm = reduced
	add_child(lead)
	_make_edge()
	_make_lanes()
	camera.fov = FOV
	camera.near = 0.5
	camera.far = 400
	add_child(camera)
	camera.make_current()
	_cloth.shader = load("res://src/felt.gdshader")
	_cloth.set_shader_parameter("cloth", load("res://assets/cloth.jpg"))
	_cloth.set_shader_parameter("cloth_normal", load("res://assets/cloth_n.jpg"))
	_cloth.set_shader_parameter("half_size", Vector2(TX, TZ))
	_cloth.set_shader_parameter("places", _hints())
	if room.cloth():
		room.cloth().material_override = _cloth
	for seat in 4:
		_print_mat(seat)
		score[seat].visible = playing
		_piles.append(_library(seat))
		_ghosts.append([_ghost(), _ghost()])
	var q := QuadMesh.new()
	q.orientation = PlaneMesh.FACE_Y
	_box.mesh = q
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.7, 0.85, 1, 0.16)
	_box.material_override = m
	_box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_box.visible = false
	add_child(_box)
	camera.transform = _view(true)


## 0 = for weak computers, 1 = normal, 2 = everything on.
func quality(level: int) -> void:
	room.quality(level)
	fx.on = level > 0 and not reduced
	get_viewport().msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][level]
	get_viewport().scaling_3d_scale = [0.75, 1.0, 1.0][level]


## The corners of the picture are darker than its middle, and red for a moment when you are hurt.
func _make_edge() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 0
	var r := ColorRect.new()
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_edge.shader = load("res://src/edge.gdshader")
	r.material = _edge
	layer.add_child(r)
	add_child(layer)


## Two lights over your own mat, for lands and for everything else. Dark until you hold a card.
func _make_lanes() -> void:
	for span in [Vector2(DIVIDER+0.10,-0.72), Vector2(-11.94,DIVIDER-0.10)]:
		var n := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.orientation = PlaneMesh.FACE_Y
		q.size = Vector2(14.0, span.y-span.x)
		n.mesh = q
		var m := ShaderMaterial.new()
		m.shader = load("res://src/lane.gdshader")
		m.set_shader_parameter("size", q.size)
		n.material_override = m
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.transform = seat_frame(0) * Transform3D(Basis(), Vector3(0,0.011,(span.x+span.y)/2))
		n.visible = false
		add_child(n)
		_lanes.append(n)


# ---- Seats and places ----

## From what a player sees to the table: x to their right, minus z towards the middle, 0 at their edge.
static func seat_frame(seat: int) -> Transform3D:
	var turn: float = PI if seat in [1,2] else 0.0
	return Transform3D(Basis(Vector3.UP, turn), Vector3(-12.65 if seat < 2 else 12.65, 0, -15.84 if seat in [1,2] else 15.84))


## The colour belongs to the player, wherever they sit from where you look.
static func seat_color(seat: int) -> Color:
	var place := seat
	var players: Array = Forge.state.get("players", [])
	if seat >= 0 and seat < players.size() and players[seat].get("place") != null:
		place = int(players[seat].place)
	return SEATS[posmod(place, 4)].color


## All four mats share the same print and sockets in owner-local coordinates.
static func half(seat: int) -> float:
	return LONG/2

static func side(seat: int) -> float:
	return 1.0

static func lanes(seat: int) -> int:
	return 4

static func row_z(row: int, seat := 0) -> float:
	return [-9.87,-7.40,-4.70,-2.36][row]

static func forward() -> float:
	return 0.045

static func socket(seat: int, i: int) -> Vector3:
	match i:
		0: return Vector3(9.38,0,-9.63)
		1: return Vector3(9.38,0,-4.05)
		2: return Vector3(-9.28,0,-4.05)
		_: return Vector3(5.85+(i-3)*2.02,0,-15.84)

static func pile_at(seat: int, zone: String) -> Vector3:
	return socket(seat, {"graveyard":1, "exile":2}.get(zone,0))

static func command_at(seat: int, n := 0, _of := 1) -> Vector3:
	return socket(seat, 3 + mini(n, 1))

static func _room_of(seat: int, row: int) -> Vector2:
	return Vector2(-6.85,6.85)

func _ink(seat: int, title: String, pos: Vector3, scale_px: float, slot := -1) -> void:
	var l := Label3D.new()
	l.font = Badge.font()
	l.font_size = 64
	l.pixel_size = scale_px / 64.0
	l.outline_size = 0
	l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	l.text = title
	l.visible = playing
	l.modulate = Color(0.96,0.85,0.64,0.89 if slot >= 0 else 0.82)
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	l.transform = seat_frame(seat) * Transform3D(Basis(Vector3.RIGHT,-PI/2),pos + Vector3.UP * 0.009)
	add_child(l)
	_prints.append([l,seat,slot])

func _print_mat(seat: int) -> void:
	for i in 3:
		var slot := socket(seat,i)
		_ink(seat, ["LIBRARY","GRAVEYARD","EXILE"][i],slot+Vector3(0,0,2.15),0.355,i)
	_ink(seat,"LIFE",Vector3(-9.28,0,-7.67),0.37,6)
	_ink(seat,"CREATURES",Vector3(-5.32,0,-11.42),0.38,6)
	_ink(seat,"LANDS",Vector3(-5.88,0,-5.56),0.36,-1)
	_ink(seat,"COMMAND",socket(seat,3)+Vector3(0,0,1.44),0.32,3)
	_ink(seat,"PARTNER",socket(seat,4)+Vector3(0,0,1.44),0.32,4)
	var icons := []
	for i in 9:
		var x := (i-4)*1.54
		var icon := Sprite3D.new()
		icon.texture = UI.Symbols.icon(PHASE.STEPS[i][0])
		icon.pixel_size = 0.59/icon.texture.get_width()
		icon.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		icon.transform = seat_frame(seat)*Transform3D(Basis(Vector3.RIGHT,-PI/2),Vector3(x,0.014,-13.07))
		icon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		icon.visible = playing
		add_child(icon)
		_ink(seat,["Untap","Upkeep","Draw","Main I","Attack","Block","Damage","Main II","End"][i],Vector3(x,0,-12.58),0.295,7)
		icons.append([icon,_prints.back()[0]])
	phase_marks.append(icons)
	var life := Label3D.new()
	life.font = Badge.font()
	life.font_size = 72
	life.pixel_size = 0.018
	life.outline_size = 4
	life.transform = seat_frame(seat)*Transform3D(Basis(Vector3.RIGHT,-PI/2),Vector3(-9.28,0.035,-9.76))
	add_child(life)
	score.append(life)

func _steps(seat: int) -> void:
	var step: int = WORDS.STEPS.get(Forge.state.get("phase",""),-1) if seat == int(Forge.state.get("active",-1)) and not Forge.state.get("over",false) else -1
	for i in 9:
		var lit := step==i
		var color := Color(1,0.86,0.43) if lit else Color(0.95,0.88,0.73,0.85)
		for n in phase_marks[seat][i]:
			n.modulate = color
			n.visible = playing
	_cloth.set_shader_parameter("phase_index",int(WORDS.STEPS.get(Forge.state.get("phase",""),-1)))


func save_view() -> Dictionary:
	return {seat=focus_seat, manual=_manual_view, pivot=_pivot, distance=_distance, yaw=_yaw, pitch=_pitch}


func restore_view(view: Dictionary) -> void:
	focus(view.seat)
	_manual_view = view.manual
	_pivot = view.pivot
	_distance = view.distance
	_yaw = view.yaw
	_pitch = view.pitch


func focus(which: int) -> void:
	focus_seat = which
	_stack(_spells)
	_manual_view = false
	_camera_button = 0
	_yaw = PI if which in [1, 2] else 0.0
	_pitch = MAT_PITCH if which >= 0 else 81.0


func angle(degrees: float) -> void:
	focus(focus_seat)
	_pitch = clampf(degrees,MIN_PITCH,90.0)


func orbit(motion: Vector2) -> void:
	_manual_view = true
	_yaw = wrapf(_yaw-motion.x*0.006, -PI, PI)
	_pitch = clampf(_pitch+motion.y*0.20,MIN_PITCH,90.0)
	forget_pointer()


func _move_pivot(change: Vector3) -> void:
	_manual_view = true
	_pivot = (_pivot+change).clamp(Vector3(-TX,0,-TZ),Vector3(TX,0,TZ))
	forget_pointer()


func move_view(direction: Vector2, delta: float) -> void:
	if not playing or _pressing or _doing != "" or direction.is_zero_approx(): return
	var along := Vector3(direction.x,0,direction.y).normalized().rotated(Vector3.UP,_yaw)
	_move_pivot(along*_distance*0.45*delta)


static func _pile(seat: int, zone: String) -> Vector3:
	return seat_frame(seat) * (command_at(seat, 0, _commander_count(seat)) if zone == "command" else pile_at(seat, zone))


static func _commander_count(seat: int) -> int:
	var players: Array = Forge.state.get("players", [])
	return maxi(1, players[seat].get("tax", []).size()) if seat < players.size() else 1


## Where arrows to a player end.
static func player_at(seat: int) -> Vector3:
	return seat_frame(seat)*Vector3(-9.28,0.26,-9.76)


## A place just outside the table behind a player, for their name plate.
static func plate_at(seat: int) -> Vector3:
	return seat_frame(seat) * Vector3(0, 0.4, 2.6)


## How a card lies there: its top towards the middle of the table, `turn` more, a quarter clockwise when tapped.
static func lying(seat: int, at: Vector3, turn := 0.0, tapped := false) -> Transform3D:
	return seat_frame(seat) * Transform3D(Basis(Vector3.UP, turn - (PI / 2 if tapped else 0.0)).scaled(Vector3.ONE * big), at)


## Nobody lays a card down perfectly straight. Always the same for the same card.
static func _wobble(h: String, tapped: bool) -> Vector3:
	var n := h.hash()
	return Vector3(((n & 255) / 255.0 - 0.5) * 0.07, ((n >> 8 & 255) / 255.0 - 0.5) * 0.07, ((n >> 16 & 255) / 255.0 - 0.5) * deg_to_rad(1.6 if tapped else 3.0))


func _hints() -> PackedVector4Array:
	var out := PackedVector4Array()
	for seat in 4:
		for at in [pile_at(seat, "library"), pile_at(seat, "graveyard"), pile_at(seat, "exile"), command_at(seat, 0, 2), command_at(seat, 1, 2)]:
			var p: Vector3 = seat_frame(seat) * at
			var w := Vector2(Card.W, Card.H) / 2.0 * big + Vector2(0.08, 0.08)
			out.append(Vector4(p.x, p.z, w.x, w.y))
	return out


func _library(seat: int) -> Array:
	var parts := []
	for i in 4:
		var m := MeshInstance3D.new()
		m.mesh = Card.shape()
		m.visible = false
		add_child(m)
		parts.append(m)
	var badge := Badge.new()
	badge.basis = Badge.upright(Basis())
	add_child(badge)
	return [parts, badge]


func _ghost() -> Array:
	var n := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(Card.W, Card.H)
	q.orientation = PlaneMesh.FACE_Y
	n.mesh = q
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.9, 0.9, 1.0, 0.2)
	m.roughness = 1.0
	n.material_override = m
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.visible = false
	add_child(n)
	var badge := Badge.new()
	badge.basis = Badge.upright(Basis())
	add_child(badge)
	return [n, badge]


# ---- Showing the game ----

func clear() -> void:
	_let_go()
	focus(-1)
	overflow = [{}, {}, {}, {}]
	for h in nodes:
		nodes[h].queue_free()
	for d in [nodes, _by_hand, _order, _tidied, _moved, _chosen, _commanders]:
		d.clear()
	_hand.clear()
	_links.clear()
	_kept = [{}, {}, {}, {}]
	_signs = [0, 0, 0, 0]
	_spells = []
	for l in score: l.text = ""
	_life = [null, null, null, null]
	_active = -1
	_phase = ""
	_size_turn = -1
	_size_sign = 0
	_resize(SIZES[0])
	for seat in 4:
		for part in _piles[seat][0]:
			part.visible = false
		_piles[seat][1].visible = false
		for g in _ghosts[seat]:
			g[0].visible = false
			g[1].visible = false
		for b in _hands[seat]:
			b.queue_free()
		_hands[seat] = []


func show_state() -> void:
	var s: Dictionary = Forge.state
	_recent += 1.0
	fx.busy = _recent > 9.0 # hundreds of changes a second: nobody could follow
	var fresh := nodes.is_empty()
	for h in nodes.keys():
		if not Forge.cards.has(h):
			if nodes[h].info.get("zone", "") == "battlefield":
				fx.dissolve(nodes[h], Color(0.6, 0.8, 1.0))
			_forget(h)
	var places := {} # seat/zone -> its cards
	for h in Forge.cards:
		var c: Dictionary = Forge.cards[h]
		var key := "%d/%s" % [int(c.seat), c.zone]
		if not places.has(key):
			places[key] = []
		places[key].append(c)
		if c.has("cmd") and c.has("img"):
			_commanders["%d/%d" % [int(c.get("owner", c.seat)), int(c.cmd)]] = c
		if not nodes.has(h):
			var card := Card.new()
			card.handle = h
			add_child(card)
			nodes[h] = card
			card.go(_origin(c), true)
		var node: Card = nodes[h]
		node.quiet = reduced
		var color := seat_color(int(c.get("owner", c.seat))).darkened(0.15)
		if node.sleeve_color != color:
			node.sleeve(color)
		if node.info != c:
			var before := node.info
			node.show_info(c)
			_came(node, before, c, fresh)
		node.visible = true
		node.pickable(true)
	for key in places:
		places[key].sort_custom(func(a, b): return int(a.i) < int(b.i))
	var fields := []
	for seat in 4:
		fields.append(places.get("%d/battlefield" % seat, []))
	for l in _prints:
		if l[2] >= 0: l[0].visible = l[2] != 4 or _commander_count(l[1]) > 1
	var spells := []
	for key in places:
		if key.ends_with("/stack"): spells.append_array(places[key])
	# Only light newly cast spells, never a camera refocus or a restored stack.
	var cast := not fresh and not spells.is_empty() and not _spells.any(func(old): return old.h == spells[0].h)
	_stack(spells)
	if cast:
		var spell: Card = nodes[spells[0].h]
		fx.flare(spell.goal.origin, Color("bcdcffab"), 6.4, 0.46, true)
	for key in places:
		var seat := int(key.get_slice("/", 0))
		match key.get_slice("/", 1):
			"stack": pass
			"command": _command(seat, places[key])
			"battlefield", "hand": pass
			_: _heap(seat, key.get_slice("/", 1), places[key])
	for seat in 4:
		_field(seat, fields[seat])
	_hand.clear()
	for c in places.get("0/hand", []):
		_hand.append(nodes[c.h])
	for h in nodes:
		var mine: bool = nodes[h] in _hand
		if mine != nodes[h].get_meta("in_hand", false):
			nodes[h].set_meta("in_hand", mine)
			nodes[h].own_light(0.75 if mine else 0.42)
			nodes[h].fast = 14.0 if mine else 11.0
	for seat in mini(4, s.players.size()):
		_counted(seat, s.players[seat])
	_happened(s)
	_mark()


func _forget(h: String) -> void:
	if _pressed and _pressed.handle == h:
		_pressed = null
		if _doing == "hand":
			_doing = ""
	nodes[h].queue_free()
	for t in _tails.keys():
		if t == h or _tails[t][0] == h:
			nodes[t].held = false
			_tails.erase(t)
	for d in [nodes, _by_hand, _order, _tidied, _moved, _chosen, _held]:
		d.erase(h)


## Where a new card comes from: its owner's library, or the hand of somebody else.
func _origin(c: Dictionary) -> Transform3D:
	var seat := int(c.seat)
	if c.zone in ["graveyard", "exile"]:
		return lying(seat, pile_at(seat, c.zone))
	if c.zone == "command":
		return lying(seat, command_at(seat, maxi(0, int(c.get("cmd", 1)) - 1), _commander_count(seat)))
	if c.zone == "hand" or c.get("token", false) or seat == 0:
		return lying(seat, pile_at(seat, "library") + Vector3.UP)
	return lying(seat, Vector3(0, 1.6, 1.0))


## A card is new here, or came from another place.
func _came(node: Card, before: Dictionary, c: Dictionary, fresh: bool) -> void:
	var from: String = before.get("zone", "")
	if from == c.zone and int(before.get("seat", -1)) == int(c.seat):
		return
	node.count(0) # the number of a pile it was on top of
	if from == "battlefield" or c.zone != "battlefield" or int(c.seat) != 0:
		for d in [_by_hand, _tidied, _moved, _chosen]:
			d.erase(c.h)
	if fresh:
		return
	if from == "battlefield" and c.zone in ["graveyard", "exile"]:
		fx.dissolve(node, Color(1, 0.4, 0.08) if c.zone == "graveyard" else Color(0.75, 0.85, 1))
	elif c.zone == "battlefield" and from != "battlefield":
		node.set_meta("landing", true)


## What the whole table should notice: life, turns, damage.
func _happened(s: Dictionary) -> void:
	for seat in mini(4, s.players.size()):
		var now := int(s.players[seat].life)
		if _life[seat] != null and now != _life[seat]:
			var by: int = now - _life[seat]
			if seat == 0 and by < 0: _wound = clampf(0.25 - 1.6 * by / maxf(10.0, _life[seat]), 0.3, 1.0)
			_shown_life[seat] = clampf(_shown_life[seat], minf(_life[seat], now), maxf(_life[seat], now))
			# Life changes appear once, beside the corresponding HUD plate.
			if not reduced:
				_hurt[seat] = 1.0 if by > 0 else -1.0
				fx.life_change(player_at(seat), by)
		if _life[seat] == null: _shown_life[seat] = float(now)
		_life[seat] = now
	var active := int(s.get("active", -1))
	if active != _active:
		_active = active
		if active >= 0 and active < 4 and fx.on:
			_sweep[active] = 0.0
	var phase := str(s.get("phase", ""))
	if phase != _phase:
		_phase = phase
		if "damage" in phase.to_lower() and fx.on and not fx.busy:
			_combat_impact()


## Attackers stop at their blockers. Only clear lanes reach the defender.
func _combat_impact() -> void:
	var guarded := {}
	for node in nodes.values():
		var assignments := Combat.blocking(node.info)
		for h in assignments:
			if nodes.has(h):
				guarded[h] = node
				if node.visible and not node.held:
					var reach: Vector3 = (nodes[h].goal.origin-node.goal.origin).limit_length(0.42)
					node.lunge(reach)
					if h == assignments.front():
						# Emit at the crest of the lunge. Capture positions only, as cards may die.
						var contact: Vector3 = node.goal.origin + reach + Vector3.UP*0.55
						var fight := Forge.game
						create_tween().tween_interval(0.14).finished.connect(func():
							if playing and not reduced and Forge.game==fight: fx.clash(contact))
	for h in nodes:
		var attacker: Card = nodes[h]
		var c := attacker.info
		if not c.has("attacks") or not attacker.visible or attacker.held: continue
		var target = guarded.get(h,_defender(c))
		if target == null: continue
		var point: Vector3 = target if target is Vector3 else target.goal.origin
		var direction := point-attacker.goal.origin
		var travel := direction.limit_length(0.82 if guarded.has(h) else 1.35)
		attacker.lunge(travel)


func _defender(c: Dictionary):
	if c.has("defenderCard"): return nodes.get(c.defenderCard)
	var seat := str(c.get("attacks",""))
	if seat.is_valid_int() and int(seat) in range(4): return player_at(int(seat))
	return null




func _resize(size: float) -> void:
	if size == big:
		return
	big = size
	_kept = [{}, {}, {}, {}]
	_signs = [0, 0, 0, 0]
	_cloth.set_shader_parameter("places", _hints())


## One player's permanents. `_kept` remembers who lies where, so that nothing slides about when something new comes.
func _field(seat: int, list: Array) -> void:
	var under := {} # host -> what is attached to it
	var free := []
	for c in list:
		if _host(c) == "":
			free.append(c)
	for h in nodes:
		var c: Dictionary = nodes[h].info
		if c.get("zone", "") == "battlefield" and c.has("on"):
			var host := _host(c)
			if host != "" and int(Forge.cards[host].seat) == seat:
				if not under.has(host):
					under[host] = []
				under[host].append(c)
	var key_state := [list,under,_by_hand if seat==0 else {},_tidied if seat==0 else {},_commander_count(seat)].hash()
	if _signs[seat] == key_state:
		for c in free:
			if overflow[seat].has(c.h):
				nodes[c.h].park()
				for u in under.get(c.h,[]): nodes[u.h].park()
			else:
				nodes[c.h].visible = not nodes[c.h].get_meta("concealed",false)
				nodes[c.h].pickable(not nodes[c.h].get_meta("stacked",false))
		return
	_signs[seat] = key_state
	var sorted := _sorted(free, under)
	var laid: Array = sorted[0]
	var groups: Dictionary = sorted[2]
	_assign(seat, groups, sorted[1])
	var lie := []
	var at: Dictionary = _kept[seat].at
	overflow[seat] = {}
	for key in groups:
		var g: Array = groups[key]
		if not at.has(key):
			for c in g:
				overflow[seat][c.h] = true
				nodes[c.h].park()
				for u in under.get(c.h, []):
					nodes[u.h].park()
					overflow[seat][u.h] = true
			continue
		var pos: Vector2 = at[key]
		for i in g.size():
			var c: Dictionary = g[i]
			var last := i == g.size()-1
			lie.append([c, Vector3(pos.x,0,pos.y),0.0,last])
			nodes[c.h].count(g.size() if last else 0)
			nodes[c.h].set_meta("stacked",not last)
			nodes[c.h].set_meta("concealed", not last and i < g.size()-3)
			nodes[c.h].pickable(last)
			if not last and i < g.size()-3: nodes[c.h].visible = false
	laid.sort_custom(func(a,b): return _order.get(a[0].h,0) < _order.get(b[0].h,0))
	for l in laid:
		lie.append([l[0],Vector3(l[1].x,0,l[1].y),l[1].z,true])
		nodes[l[0].h].set_meta("stacked",false)
		nodes[l[0].h].set_meta("concealed",false)
		nodes[l[0].h].count(0)
	var down: Array = []
	for l in lie:
		var c: Dictionary = l[0]
		var place: Vector3 = l[1]
		var tucked: Array = under.get(c.h,[])
		for j in range(tucked.size()-1,-1,-1):
			_lay(tucked[j], seat, place + Vector3(0,0,-minf(0.36*(j+1),0.72)*big),l[2],false,down)
		_lay(c,seat,place,l[2],l[3],down)
		nodes[c.h].badge("bond", "◆%d" % tucked.size() if not tucked.is_empty() else "", "note", 0.41)

## What you have laid somewhere stays there: [these, the room they take]. The rest goes to its row, equal lands and tokens on each other.
func _sorted(free: Array, under: Dictionary) -> Array:
	var laid := []
	var taken: Array[Rect2] = []
	var groups := {}
	for c in free:
		var at = _placed(c)
		if at != null:
			laid.append([c, at])
			var turn := float(at.z) + (PI/2 if c.get("tapped",false) else 0.0)
			var extent := Vector2(absf(cos(turn))*Card.W + absf(sin(turn))*Card.H,absf(sin(turn))*Card.W + absf(cos(turn))*Card.H)
			taken.append(Rect2(Vector2(at.x,at.y)-extent/2,extent).grow(0.06))

			continue
		var alone: bool = c.has("dmg") or c.has("cmd") or c.get("down",false) or under.has(c.h) or c.has("counters") or c.has("attacks") or c.has("blocks") or not (c.get("kind", "") == "land" or c.get("token", false))
		var key: String = c.h if alone else "%s|%s|%s" % [c.name, c.get("pt", ""), c.get("sick", false) and c.get("kind", "") == "creature"]
		if not alone: key += str([c.get("tapped",false), c.get("owner"), c.get("text"), c.get("type"), c.get("img")])
		if not groups.has(key):
			groups[key] = []
		groups[key].append(c)
	return [laid, taken, groups]


func _plate_size(_seat: int) -> float:
	return 0.49

func _lay(c: Dictionary, seat: int, place: Vector3, turn: float, plates: bool, down: Array) -> void:
	var tapped: bool = c.get("tapped", false)
	var h := (Vector2(Card.H, Card.W) if tapped else Vector2(Card.W, Card.H)) / 2 * big
	var r := Rect2(Vector2(place.x, place.z) - h, h * 2)
	var high := Card.THICK * big / 2 + 0.006
	for d in down:
		if d[1] >= high and r.intersects(d[0]):
			high = d[1] + Card.THICK * big + 0.004
	down.append([r, high])
	place.y = high
	var node: Card = nodes[c.h]
	node.numbers(plates, _plate_size(seat))
	if node.held:
		return
	node.go(lying(seat, place, turn, tapped))
	if node.has_meta("landing"):
		node.remove_meta("landing")
		if c.get("kind", "") != "land" or c.has("cmd"):
			_arrival(node, c, seat)


func _arrival(node: Card, c: Dictionary, seat: int) -> void:
	var match_id := Forge.game
	var power := int(str(c.get("pt", "0")).get_slice("/", 0))
	var large: bool = c.get("kind", "") == "creature" and power >= 5
	await get_tree().create_timer(0.24).timeout
	if not playing or Forge.game != match_id or Forge.state.get("over", false): return
	if not is_instance_valid(node) or not node.visible or node.info.get("zone") != "battlefield": return
	var pos := node.goal.origin
	# The landing beat follows the card even when motion effects are disabled.
	if c.has("cmd") or large: heavy_landed.emit()
	if c.has("cmd"):
		fx.flourish(pos, seat_color(int(c.get("owner", seat))))
	elif large:
		fx.thump(pos, seat_color(seat), power)
	else:
		fx.ring(pos, Color(seat_color(seat), 0.54), 3.3, 0.34)


## The card this one is attached to (or that one's host), when that lies on the table.
func _host(c: Dictionary) -> String:
	var h := ""
	for i in 5:
		var on = c.get("on")
		if on == null or not Forge.cards.has(on) or Forge.cards[on].zone != "battlefield" or on == h:
			break
		h = on
		c = Forge.cards[on]
	return h


## Vector3(x, z, turn) when somebody chose a place for this card, else null.
func _placed(c: Dictionary):
	var at = c.get("at")
	var pos: Vector3
	if _by_hand.has(c.h):
		pos = _by_hand[c.h]
	elif at is Array and at.size() >= 2 and _tidied.get(c.h) != at:
		pos = Vector3(float(at[0]),float(at[1]),deg_to_rad(float(at[2])) if at.size()>2 else 0.0)
	else:
		return null
	# Ignore a stale placement from an older save or a card that changed type.
	if not _fits_lane(pos, c): return null
	return pos


static func _fits_lane(pos: Vector3, c: Dictionary) -> bool:
	var angle := pos.z + (PI/2 if c.get("tapped",false) else 0.0)
	var half_height := (absf(cos(angle))*Card.H + absf(sin(angle))*Card.W)*0.5
	var half_width := (absf(cos(angle))*Card.W + absf(sin(angle))*Card.H)*0.5
	if absf(pos.x)+half_width > 7.08: return false
	if c.get("kind","") == "land":
		return pos.y-half_height > DIVIDER and pos.y+half_height < -0.85
	return pos.y+half_height < DIVIDER and pos.y-half_height > -11.96


## Place exact, rotation-aware footprints. Reserve pins, retain positions, and retry
## a fragmented lane once before moving the extra objects to the inspector.
func _assign(seat: int, groups: Dictionary, taken: Array[Rect2]) -> void:
	var old: Dictionary = _kept[seat].get("at",{})
	var result := {}
	var troops := []
	var aids := []
	var lands := []
	for k in groups:
		match groups[k][0].kind:
			"creature": troops.append(k)
			"land": lands.append(k)
			_: aids.append(k)
	# The second creature rank holds artifacts, enchantments and remaining creatures.
	var spare := _pack(seat,troops,groups,[0],taken,old,result)
	var overflow := _pack(seat,aids+spare,groups,[1],taken,old,result)
	# Use any remaining front-row space for a wide collection of noncreatures.
	if not overflow.is_empty() and not aids.is_empty():
		var shared := {}
		_pack(seat,troops+aids,groups,[0,1],taken,old,shared)
		if shared.size() > result.size():
			result = shared
	_pack(seat,lands,groups,[3,2],taken,old,result)

	for l in _prints:
		if l[1] == seat and l[2] == -1:
			var label_at: Vector3 = seat_frame(seat).affine_inverse()*l[0].position
			l[0].visible = not result.values().any(func(v): return absf(v.y-label_at.z)<1.0 and absf(v.x-label_at.x)<3.2) and not taken.any(func(r): return r.grow(1.8).has_point(Vector2(label_at.x,label_at.z)))
	_kept[seat] = {at=result}

func _pack(seat: int, keys: Array, groups: Dictionary, rows: Array, reserved: Array[Rect2], old: Dictionary, result: Dictionary) -> Array:
	var chosen := {}
	for attempt in 2:
		var found := {}
		var taken := reserved.duplicate()
		for pass_no in [0,1]:
			if pass_no == 0 and attempt == 1: continue
			for key in keys:
				if found.has(key): continue
				var c: Dictionary = groups[key][0]
				var tapped: bool = c.get("tapped",false)
				var size := Vector2(Card.H,Card.W) if tapped else Vector2(Card.W,Card.H)
				for row in rows:
					var z := row_z(row,seat)
					var span := _room_of(seat,row)
					var direction := side(seat)
					if direction < 0: span = Vector2(-span.y,-span.x)
					var x := span.x + size.x * 0.5
					if pass_no == 0:
						if not old.has(key) or not is_equal_approx(old[key].y,z): continue
						x = old[key].x * direction
						if x < span.x + size.x/2 - 0.001: continue
					while x + size.x/2 <= span.y + 0.001:
						var rect := Rect2(Vector2(x,z)-size/2,size)
						var next := x
						for other in taken:
							var obs: Rect2 = other
							if direction < 0: obs.position.x = -other.end.x
							if rect.intersects(obs): next = maxf(next,obs.end.x+size.x/2+0.001)
						if next == x:
							found[key] = Vector2(x*direction,z)
							if direction < 0: rect.position.x = -rect.end.x
							taken.append(rect.grow_individual(PAD,0.035,PAD,0.035))
							break
						if pass_no == 0: break
						x = next
					if found.has(key): break
		if found.size() > chosen.size(): chosen = found
		if chosen.size() == keys.size(): break
	result.merge(chosen)
	return keys.filter(func(k): return not chosen.has(k))


func _command(seat: int, list: Array) -> void:
	var others := 0
	for c in list:
		if c.has("cmd"):
			nodes[c.h].go(lying(seat, command_at(seat, int(c.cmd) - 1, _commander_count(seat)) + Vector3.UP * 0.03, _wobble(c.h, false).z))
		else:
			nodes[c.h].go(lying(seat, command_at(seat, 0, 1) + Vector3((0.3 * others) * side(seat), 0.015, -0.5)))
			others += 1


func _heap(seat: int, zone: String, list: Array) -> void:
	var n := list.size()
	for i in n:
		var node: Card = nodes[list[i].h]
		var w := _wobble(list[i].h, false)
		node.go(lying(seat, pile_at(seat, zone) + Vector3(w.x * 2.2, 0.02 + (Card.THICK + 0.002) * big * i, w.y * 2.2), w.z * 3.0))
		node.visible = i > n - 14
		node.numbers(true, 0.56 if seat == 0 else 0.62)
		node.count(n if i == n - 1 else 0)


## Spells wait in the shared strip, above the mat you look at, or else beside whoever cast them. The reader shows them at full size.
func _stack(list: Array) -> void:
	_spells = list
	for i in list.size():
		if not nodes.has(list[i].h): continue
		var side := focus_seat if focus_seat >= 0 else int(list[i].seat)
		var tilt := (Basis(Vector3.UP, (PI if focus_seat in [1,2] else 0.0) - 0.05 * mini(i,4)) * Basis(Vector3.RIGHT, 0.16)).scaled(Vector3.ONE * STACK_SIZE)
		nodes[list[i].h].count(0)
		nodes[list[i].h].go(Transform3D(tilt, Vector3((-12.65 if side < 2 else 12.65) + 0.42 * mini(i,4), 1.5 - 0.05 * i, 0.10 - 0.05 * mini(i,4))))


func _counted(seat: int, p: Dictionary) -> void:
	_steps(seat)
	if p.get("lost",false): score[seat].text = "×"
	elif score[seat].text in ["", "×"]: score[seat].text = str(int(p.life))
	var n := int(p.library)
	var color := seat_color(seat).darkened(0.15)
	var sleeve := Card.sleeve_of(color)
	var parts: Array = _piles[seat][0]
	var up := 0.0
	for i in 4:
		var here := clampi(n - i * 28, 0, 28 if i < 3 else 999)
		var m: MeshInstance3D = parts[i]
		m.visible = here > 0
		if here == 0:
			continue
		var tall := here * 0.0085 * big
		var w := _wobble("%d%d" % [seat, i], false)
		m.transform = lying(seat, pile_at(seat, "library") + Vector3(w.x, up + tall / 2 + 0.005, w.y), w.z)
		m.transform.basis = m.transform.basis.scaled_local(Vector3(1, tall / Card.THICK / big, 1))
		m.set_surface_override_material(0, sleeve[0])
		m.set_surface_override_material(1, sleeve[0])
		var edge: ShaderMaterial = m.get_surface_override_material(2)
		if edge == null:
			edge = sleeve[1].duplicate()
			m.set_surface_override_material(2, edge)
		edge.set_shader_parameter("cards", float(here))
		edge.set_shader_parameter("color", color)
		up += tall
	var badge: Badge = _piles[seat][1]
	badge.write(str(n) if n > 0 else "", "count", 0.56 if seat == 0 else 0.62)
	badge.position = seat_frame(seat) * (pile_at(seat, "library") + Vector3.UP * (up + 0.22))
	# The places of the commanders: whose they are, and what they cost more.
	var tax: Array = p.get("tax", [])
	for i in 2:
		var g: Array = _ghosts[seat][i]
		var at := command_at(seat, i, maxi(1, tax.size()))
		var known = _commanders.get("%d/%d" % [seat, i + 1])
		g[0].visible = known != null and i < tax.size() and not (Forge.cards.has(known.h) and Forge.cards[known.h].zone == "command")
		if g[0].visible:
			g[0].transform = lying(seat, at + Vector3.UP * 0.012)
			if g[0].get_meta("img", "") != known.img:
				g[0].set_meta("img", known.img)
				var m: StandardMaterial3D = g[0].material_override
				Forge.picture_for(self, known.img, func(t): m.albedo_texture = t)
		g[1].write("+%d" % int(tax[i]) if i < tax.size() and int(tax[i]) > 0 else "", "tax", 0.56 if seat == 0 else 0.62)
		g[1].position = seat_frame(seat) * (at + Vector3(0, 0.27, Card.H * 0.36 * big))
	if seat == 0:
		return
	var held := mini(int(p.hand), 12)
	while _hands[seat].size() > held:
		_hands[seat].pop_back().queue_free()
	while _hands[seat].size() < held:
		var b := Card.new(false)
		add_child(b)
		b.go(lying(seat, pile_at(seat, "library") + Vector3.UP), true)
		_hands[seat].append(b)
	for i in held:
		var off := i - (held - 1) / 2.0
		var b := Basis(Vector3.FORWARD, off * 0.06) * Basis(Vector3.RIGHT, PI / 2 + 0.6)
		if _hands[seat][i].sleeve_color != color:
			_hands[seat][i].sleeve(color)
		_hands[seat][i].go(seat_frame(seat) * Transform3D(b.scaled(Vector3.ONE * 0.85), Vector3((8.3 if seat==3 else 0.0)+off * minf(0.62, 4.6 / held), 1.45 - absf(off) * 0.05, 1.0 + i * 0.03)))


## Light around what can be used or chosen, and arrows for attacks and targets.
func _mark() -> void:
	var p: Dictionary = Forge.prompt()
	var look := {}
	for h in nodes:
		if nodes[h].info.has("attacks"): look[h] = Color(1, 0.22, 0.12, 0.8)
		elif nodes[h].info.has("blocks"): look[h] = Color(0.35, 0.7, 1, 0.8)
	for h in p.get("can", []): look[h] = COLORS.can
	for h in p.get("pick", []): look[h] = COLORS.pick
	for h in p.get("targets", []): if h is String: look[h] = COLORS.target
	for h in p.get("chosen", []): look[h] = COLORS.chosen
	for o in p.get("options", []): if o.has("h"): look[o.h] = COLORS.pick
	for h in _chosen: look[h] = COLORS.held
	for h in nodes:
		nodes[h].glow(look.get(h))
	_links.clear()
	if Forge.state.get("over",false): return
	for h in nodes:
		var c: Dictionary = nodes[h].info
		if c.has("attacks"):
			var target = _defender(c)
			if target != null: _links.append([nodes[h],target,Color(1,0.26,0.16,0.8)])
		for attacker in Combat.blocking(c):
			if nodes.has(attacker):
				_links.append([nodes[h],nodes[attacker],Color(0.35,0.7,1,0.85)])
	for item in Forge.state.get("stack", []):
		if not nodes.has(item.get("h", "")):
			continue
		for t in item.get("targets", []):
			if t is String and nodes.has(t):
				_links.append([nodes[item.h], nodes[t], Color(1, 0.75, 0.25, 0.9)])
			elif not t is String and t != null:
				_links.append([nodes[item.h], player_at(int(t)), Color(1, 0.75, 0.25, 0.9)])


func _draw_arrows() -> void:
	var list := []
	for link in _links:
		if not is_instance_valid(link[0]) or (link[1] is Object and not is_instance_valid(link[1])):
			continue
		if not link[0].visible or (link[1] is Object and not link[1].visible): continue
		var b: Vector3 = link[1] if link[1] is Vector3 else link[1].position
		if link[1] is Vector3: b += (link[0].position-b).normalized()*1.48
		# It starts at the edge of its own card.
		var a: Vector3 = link[0].position
		a += ((b - a) * Vector3(1, 0, 1)).limit_length(0.95 * link[0].transform.basis.get_scale().x)
		var color: Color = link[2]
		if hover != "" and hover != link[0].handle and (link[1] is Vector3 or hover != link[1].handle): color.a *= 0.28
		list.append([a + Vector3.UP * 0.25, b + Vector3.UP * 0.25, color])
	fx.arrows(list)


# ---- Moving ----

## Fit the mat and its command strip between the HUD columns. The same projection
## frames the full table for Home. The centre of the frame stays above the hand.
func _view(menu: bool) -> Transform3D:
	if menu:
		var a := sin(_time * 0.07)
		return Transform3D(Basis(), Vector3(-25 + a * 4, 14, 40)).looking_at(Vector3(-27 + a * 2, 4, -30))
	var size := get_viewport().get_visible_rect().size
	var f := size.y / (2.0*tan(deg_to_rad(FOV)/2.0))
	var b := Basis(Vector3.UP,_yaw)*Basis(Vector3.RIGHT,-deg_to_rad(_pitch))
	var left := room_left if with_hud else 10.0
	var right := room_right if with_hud else 10.0
	# Centre on the screen when the sidebars have similar widths.
	if absf(left-right) < 38.0:
		left = maxf(left,right)
		right = left
	var top := room_top if with_hud else 72.0
	if focus_seat >= 0: top = minf(top,68.0)
	var bottom := size.y*(1.0-HAND_SEEN)-9.0
	var usable := Vector2(maxf(360,size.x-left-right),maxf(280,bottom-top))
	var mid := Vector2((left-right)*0.5,(top+bottom-size.y)*0.5)
	if not _manual_view:
		_pivot = Vector3.ZERO if focus_seat < 0 else seat_frame(focus_seat)*Vector3(0,0,-8.62)
		# Allow for perspective at the near edge when tilting down toward the felt.
		var half_mat := Vector2(12.68,9.12) if focus_seat >= 0 else Vector2(26.9,18.5)
		var depth := half_mat.y * absf(b.z.z)
		var horizontal := (f*half_mat.x + depth*absf(mid.x))*2.0/usable.x + depth
		var vertical := (f*half_mat.y*b.z.y + depth*absf(mid.y))*2.0/usable.y + depth
		_distance = maxf(horizontal,vertical)+0.45
	# Orbit around the mat centre, including when the card reader shifts it on screen.
	var offset := (b.y*mid.y-b.x*mid.x)/f
	return Transform3D(b,_pivot+(b.z+offset)*_distance)


func _process(delta: float) -> void:
	_time += delta
	_recent = maxf(0.0, _recent - delta * 12.0)
	var old_camera := camera.transform
	camera.transform = camera.transform.interpolate_with(_view(not playing), 1.0 if reduced else 1.0 - exp(-11.0*delta))
	if playing and not camera.transform.is_equal_approx(old_camera):
		if not camera.basis.is_equal_approx(old_camera.basis):
			for seat in 4:
				_piles[seat][1].basis = camera.basis
				for g in _ghosts[seat]: g[1].basis = camera.basis
			for node in nodes.values(): node._stand()
		var shift := camera.transform * old_camera.affine_inverse()
		for card in _hand:
			if not card.held: card.follow_camera(shift)
	_place_hand()
	_draw_arrows()
	_light_the_way(delta)
	_edge.set_shader_parameter("dark", lerpf(0.25, 0.62, room._dim))
	_edge.set_shader_parameter("hurt", 0.0 if reduced else maxf(0.0, -_hurt[0]) * _wound)
	_hint = lerpf(_hint, 1.0 if _doing in ["cards", "hand"] else 0.45 if playing else 0.0, 1.0 - exp(-6.0 * delta))
	_cloth.set_shader_parameter("pointer", Vector3(_point_at.x, _point_at.z, _hint))
	var tints := PackedColorArray()
	for seat in 4:
		_light[seat] = lerpf(_light[seat], 1.0 if playing and seat == _active else 0.0, 1.0 - exp(-5.0 * delta))
		_sweep[seat] = minf(1.0, _sweep[seat] + delta / 0.9)
		_hurt[seat] = move_toward(_hurt[seat], 0.0, delta / 0.6)
		tints.append(seat_color(seat))
		_count_life(seat, delta)
	_cloth.set_shader_parameter("tint", tints)
	_cloth.set_shader_parameter("active", PackedFloat32Array(_light))
	_cloth.set_shader_parameter("sweep", PackedFloat32Array(_sweep))
	_cloth.set_shader_parameter("hurt", PackedFloat32Array(_hurt))
	_tell -= delta
	if _tell <= 0.0 and not _moved.is_empty():
		_tell = 0.3
		var list := []
		for h in _moved:
			if _by_hand.has(h):
				var at: Vector3 = _by_hand[h]
				list.append({card = h, x = snappedf(at.x, 0.01), z = snappedf(at.y, 0.01), turn = snappedf(rad_to_deg(at.z), 0.1)})
			else:
				list.append({card = h, tidy = true})
		_moved.clear()
		arranged.emit(list)


## While you hold a card, the part of your mat it will go to lights up. A spell goes to neither.
func _light_the_way(delta: float) -> void:
	var want := [0.0, 0.0]
	if _doing == "hand" and is_instance_valid(_pressed):
		var c := _pressed.info
		var words := str(c.get("type", ""))
		var over := get_viewport().get_mouse_position().y < get_viewport().get_visible_rect().size.y * (1.0 - HAND_SEEN)
		if c.get("kind", "") == "land": want[0] = 1.0 if over else 0.45
		elif not ("Instant" in words or "Sorcery" in words): want[1] = 1.0 if over else 0.45
	elif _doing == "cards" and not _held.is_empty() and nodes.has(_held.keys()[0]):
		want[0 if nodes[_held.keys()[0]].info.get("kind", "") == "land" else 1] = 0.5
	for i in 2:
		_landing[i] = lerpf(_landing[i], want[i], 1.0 - exp(-9.0 * delta))
		_lanes[i].visible = _landing[i] > 0.01
		_lanes[i].material_override.set_shader_parameter("lit", _landing[i])


## The number on a dial runs to its new value.
func _count_life(seat: int, delta: float) -> void:
	if _life[seat] == null: return
	var to := float(_life[seat])
	var from: float = _shown_life[seat]
	_shown_life[seat] = to if reduced else move_toward(from, to, delta * maxf(9.0, absf(to - from) * 5.0))
	if score[seat].text != "×": score[seat].text = str(roundi(_shown_life[seat]))
	var hit: float = _hurt[seat]
	score[seat].modulate = Color(1.0,0.91,0.71).lerp(Color(0.55,1.0,0.68) if hit > 0 else Color(1.0,0.35,0.22), absf(hit))
	score[seat].scale = Vector3.ONE * (1.0 + 0.30 * hit * hit)


## How large your hand is at its distance from the camera: height of the window, its width, size of a card.
func _window() -> Vector3:
	var tall := 2.0 * HAND_AT * tan(deg_to_rad(FOV) / 2.0)
	var size := get_viewport().get_visible_rect().size
	return Vector3(tall, tall * size.x / size.y, tall * HAND_TALL / Card.H)


## Where the cards of your hand rest, in pixels from the middle of the window.
func _hand_row() -> Dictionary:
	var n := _hand.size()
	var size := get_viewport().get_visible_rect().size
	var free := maxf(300.0,size.x-hand_left-room_right-10.0)
	var ratio := Card.W/Card.H
	# Reserve a complete face for a normal seven-card hand, even beside the reader.
	# Beyond seven, overlap the extra cards while keeping the same readable scale.
	var count := mini(7,n)
	var height := minf((free-4.0*(count-1))/(ratio*count),size.y*HAND_TALL)
	var step := minf(height*ratio+4.0,(free-height*ratio)/maxf(1,n-1))
	return {free = free, middle = (hand_left-room_right)*0.5, height = height, step = step}


func _hand_x(i: int, height: float, row: Dictionary) -> float:
	var x: float = row.middle + (i-(_hand.size()-1)*0.5)*row.step
	var reach := maxf(0.0,(row.free-height*Card.W/Card.H)*0.5)
	return clampf(x,row.middle-reach,row.middle+reach)


## Keep all four corners inside the window, including the card raised on hover.
## Compensate for each depth offset so perspective never pushes the last card down.
func _place_hand() -> void:
	var n := _hand.size()
	if n == 0: return
	var size := get_viewport().get_visible_rect().size
	var unit := _window().x/size.y
	var row := _hand_row()
	var ready: Array = Forge.prompt().get("can", [])
	var over := -1
	if _doing == "": for i in n: if _hand[i].handle == hover: over = i
	for i in n:
		var card := _hand[i]
		if card == _pressed and _doing == "hand": continue
		var up := card.handle == hover and _doing == ""
		var h: float = size.y*0.39 if up else row.height
		var x := _hand_x(i,h,row)
		var y := -size.y*0.5 + h*0.5 + 11.0
		if over >= 0 and not up:
			# The neighbours make room for the card you look at, as far as there is any.
			var away := i - over
			x = clampf(x + signf(away)*size.y*0.055/absf(away), row.middle-(row.free-h*Card.W/Card.H)*0.5, row.middle+(row.free-h*Card.W/Card.H)*0.5)
		elif card.handle in ready: y += size.y*0.011
		var depth := HAND_AT - (0.72 if up else i*minf(0.025,0.55/n))
		var factor := unit*depth/HAND_AT
		var at := Vector3(x*factor,y*factor,-depth)
		var face := Basis(Vector3.RIGHT,PI/2).scaled(Vector3.ONE*h*factor/Card.H)
		card.goal = camera.transform * Transform3D(face,at)


## The card resting under this point of the window. The raised card is large enough to cover its neighbours,
## so along the hand's own row the pointer goes by where cards rest, not by what is drawn on top.
func _hand_at(at: Vector2) -> Card:
	if _hand.is_empty(): return null
	var size := get_viewport().get_visible_rect().size
	var row := _hand_row()
	if at.y < size.y - 11.0 - row.height: return null
	var x := at.x - size.x*0.5
	var half: float = row.height*Card.W/Card.H*0.5
	if x < _hand_x(0,row.height,row)-half or x > _hand_x(_hand.size()-1,row.height,row)+half: return null
	for i in range(_hand.size()-1,0,-1):
		if x >= _hand_x(i,row.height,row)-half: return _hand[i]
	return _hand[0]


# ---- The pointer ----

func _under(at: Vector2) -> Card:
	var held := _hand_at(at)
	if held: return held
	var from := camera.project_ray_origin(at)
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + camera.project_ray_normal(at) * 300))
	return hit.collider.get_meta("card") if hit and hit.collider.has_meta("card") else null


## The place on the cloth under this point of the window.
func _ground(at: Vector2, high := 0.0) -> Vector3:
	var from := camera.project_ray_origin(at)
	var way := camera.project_ray_normal(at)
	return from + way * ((high - from.y) / minf(way.y, -0.01))


func _point(at: Vector2) -> void:
	var c := _under(at)
	var h := c.handle if c else ""
	if h != hover:
		hover = h
		pointed.emit(h)


## Your own permanents can be moved, and what is attached to them comes along.
func _movable(card: Card) -> String:
	if card == null or card.info.get("zone", "") != "battlefield":
		return ""
	var host := _host(card.info)
	var h := host if host != "" else card.handle
	return h if int(nodes[h].info.seat) == 0 else ""


## What lies at this place of the window besides the battlefield: your hand, or one of your piles.
func zone_at(at: Vector2) -> String:
	if at.y > get_viewport().get_visible_rect().size.y * (1.0 - HAND_SEEN):
		return "hand"
	var p := seat_frame(0).affine_inverse() * _ground(at)
	for zone in ["library", "graveyard", "exile"]:
		var d := (p - pile_at(0, zone)).abs()
		if d.x < Card.W * big / 2 + 0.1 and d.z < Card.H * big / 2:
			return zone
	for i in _commander_count(0):
		var d := (p - command_at(0, i, _commander_count(0))).abs()
		if d.x < Card.W * big / 2 + 0.1 and d.z < Card.H * big / 2:
			return "command"
	return ""


func _unhandled_input(event: InputEvent) -> void:
	if not playing:
		return
	if event is InputEventMouseMotion:
		if not _pressing and _doing == "":
			if (event.button_mask & MOUSE_BUTTON_MASK_MIDDLE) or (event.shift_pressed and event.button_mask & MOUSE_BUTTON_MASK_RIGHT):
				orbit(event.relative)
				return
			if event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
				_move_pivot(_ground(event.position-event.relative)-_ground(event.position))
				return
		_point_at = _ground(event.position)
		if _pressing and _doing == "" and event.position.distance_to(_press) > 10:
			_begin()
		match _doing:
			"hand":
				var w := _window()
				var at := camera.project_ray_origin(event.position) + camera.project_ray_normal(event.position) * (HAND_AT + 1)
				_pressed.goal = Transform3D((camera.basis * Basis(Vector3.RIGHT, PI / 2)).scaled(Vector3.ONE * w.z), at)
			"cards": _carry(event.position)
			"box": _draw_box(event.position)
			_: _point(event.position)
	elif event is InputEventMouseButton:
		if event.button_index in [MOUSE_BUTTON_MIDDLE,MOUSE_BUTTON_RIGHT] and not _pressing:
			_camera_button = event.button_index if event.pressed else 0
			forget_pointer()
			return
		if event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			_press = event.position
			_pressed = _under(event.position)
			_pressing = true
			_doing = ""
			if event.double_click and _pressed == null:
				_pressing = false
				tidy()
		elif event.button_index == MOUSE_BUTTON_LEFT and _pressing:
			_release(event)
		elif event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and event.pressed:
			var way := 1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1
			if _doing == "cards":
				turn_held(way)
				return
			if _doing != "": return
			var old := _distance
			_distance = clampf(old*pow(0.90,way*event.factor),16.0,115.0)
			_move_pivot((_ground(event.position)-_pivot)*(1.0-_distance/old))


## Q and E turn what you hold, before a panel takes them for something else. And a panel that opens meanwhile does not keep the
## end of a movement from the table.
func _input(event: InputEvent) -> void:
	# Finish a drag begun on the table even if the pointer crosses a panel.
	if playing and _camera_button != 0:
		if event is InputEventMouseButton and event.button_index == _camera_button and not event.pressed:
			_camera_button = 0
		elif event is InputEventMouseMotion:
			if event.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE):
				_unhandled_input(event)
				get_viewport().set_input_as_handled()
				return
			_camera_button = 0
	if _doing != "" and (event is InputEventMouseMotion or event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed):
		_unhandled_input(event)
		get_viewport().set_input_as_handled()
		return
	if _doing == "cards" and event is InputEventKey and event.pressed and event.keycode in [KEY_Q, KEY_E]:
		turn_held(1 if event.keycode == KEY_Q else -1)
		get_viewport().set_input_as_handled()


func _unhandled_key_input(event: InputEvent) -> void:
	if not playing or event.echo:
		return
	if event.keycode == KEY_F:
		for h in nodes:
			if nodes[h].info.has("img2"):
				nodes[h].turn_over(event.pressed)
	elif event.keycode == KEY_R and event.pressed and not event.ctrl_pressed:
		tidy()


## The pointer was pressed and moves now: a hand card, your permanents, or a box to choose some.
func _begin() -> void:
	if _pressed and not is_instance_valid(_pressed):
		_pressed = null
	pointed.emit("")
	if _pressed == null:
		_doing = "box"
		_box_from = _ground(_press)
		return
	var zone: String = _pressed.info.get("zone", "")
	if _pressed in _hand or (zone == "command" and int(_pressed.info.seat) == 0):
		_doing = "hand"
		_pressed.held = true
		return
	var h := _movable(_pressed)
	if h == "":
		return
	_doing = "cards"
	_turning = 0.0
	if not _chosen.has(h):
		_chosen.clear()
		_chosen[h] = true
	var from := _ground(_press)
	for each in _chosen:
		if nodes.has(each):
			_held[each] = nodes[each].goal.origin - from
			nodes[each].held = true
			nodes[each].fast = 22.0
	for each in nodes:
		var host: String = _host(nodes[each].info) if nodes[each].info.get("zone", "") == "battlefield" else ""
		if _held.has(host):
			_tails[each] = [host, nodes[host].goal.affine_inverse() * nodes[each].goal]
			nodes[each].held = true
			nodes[each].fast = 18.0
	_mark()


func _carry(at: Vector2) -> void:
	var here := _ground(at, 0.9)
	var i := 0
	for h in _held:
		var c: Dictionary = nodes[h].info
		var place: Vector3 = seat_frame(0).affine_inverse() * (here + _held[h])
		place.y = 0.9 + 0.03 * i
		nodes[h].goal = lying(0, place, _hand_turn(h), c.get("tapped", false))
		i += 1
	for h in _tails:
		nodes[h].goal = nodes[_tails[h][0]].goal * _tails[h][1]


## Turned a little by hand, but never so far that it could be taken for tapped.
func _hand_turn(h: String) -> float:
	var at = _placed(nodes[h].info)
	return clampf((at.z if at != null else 0.0) + _turning, -PI / 6, PI / 6)


func turn_held(steps: int) -> void:
	_turning = clampf(_turning + steps * deg_to_rad(10), -PI / 3, PI / 3)
	_carry(get_viewport().get_mouse_position())


func _draw_box(at: Vector2) -> void:
	var to := _ground(at)
	_box.visible = true
	_box.position = (_box_from + to) / 2 + Vector3.UP * 0.4
	(_box.mesh as QuadMesh).size = Vector2(maxf(0.01, absf(to.x - _box_from.x)), maxf(0.01, absf(to.z - _box_from.z)))
	_chosen.clear()
	var r := Rect2(minf(to.x, _box_from.x), minf(to.z, _box_from.z), absf(to.x - _box_from.x), absf(to.z - _box_from.z))
	for h in nodes:
		if _movable(nodes[h]) == h and r.has_point(Vector2(nodes[h].goal.origin.x, nodes[h].goal.origin.z)):
			_chosen[h] = true
	_mark()


func _release(event: InputEventMouseButton) -> void:
	var card := _pressed if is_instance_valid(_pressed) else null
	var did := _doing
	_pressed = null
	_pressing = false
	_doing = ""
	_box.visible = false
	match did:
		"hand":
			if card:
				card.held = false
				card.set_process(true)
				# A play is a game action. Only dragging a permanent already in play pins it.
				if event.position.y < get_viewport().get_visible_rect().size.y * (1.0 - HAND_SEEN):
					clicked.emit(card.handle)
				if card.info.get("zone", "") == "command":
					_command(0, Forge.cards.values().filter(func(c): return c.zone == "command" and int(c.seat) == 0))
		"cards": _drop(event.position)
		"box": pass
		_:
			if card == null:
				if not _chosen.is_empty():
					_chosen.clear()
					_mark()
			elif _under(event.position) == card:
				if event.shift_pressed and _movable(card) != "":
					var h := _movable(card)
					if not _chosen.erase(h):
						_chosen[h] = true
					_mark()
				else:
					_click(card)
	_point(event.position)


## Lays down what you hold, or asks for the other place you dropped it on.
func _drop(at: Vector2) -> void:
	var zone := zone_at(at)
	var dropped := _held.keys()
	var here := _ground(at)
	for h in dropped:
		var node: Card = nodes[h]
		node.held = false
		node.fast = 16.0
		if zone == "":
			var place := _inside(seat_frame(0).affine_inverse() * (here + _held[h]), node.info)
			place.z = _hand_turn(h)
			if dropped.size() == 1:
				place = _on_equal(h, place)
			_by_hand[h] = place
			_laid += 1
			_order[h] = _laid
			_moved[h] = true
	_held.clear()
	_drop_tails()
	if dropped.size() == 1:
		_chosen.clear()
	if zone != "":
		for h in dropped:
			nodes[h].goal = lying(0, (pile_at(0, zone) if zone != "hand" and zone != "command" else seat_frame(0).affine_inverse() * here) + Vector3.UP * 0.8, 0.0, nodes[h].info.get("tapped", false))
			asked.emit(h, zone)
		# If nothing comes of it, it glides back.
		get_tree().create_timer(0.7).timeout.connect(_again)
	else:
		_again()
	_mark()


func _drop_tails() -> void:
	for h in _tails:
		if nodes.has(h):
			nodes[h].held = false
	_tails.clear()


func _again() -> void:
	_signs[0] = 0
	if not Forge.state.is_empty():
		_field(0, Forge.cards.values().filter(func(c): return c.zone == "battlefield" and int(c.seat) == 0))


## Vector3(x, z, turn) of a place, kept within your part of the table.
static func _inside(p: Vector3, c: Dictionary) -> Vector3:
	var land: bool = c.get("kind","") == "land"
	var span := _room_of(0, 3 if land else 0)
	var z := clampf(p.z,DIVIDER+PIN_MARGIN,-2.35) if land else clampf(p.z,-10.35,DIVIDER-PIN_MARGIN)
	return Vector3(clampf(p.x,span.x+PIN_MARGIN,span.y-PIN_MARGIN),z,0)


## Close to an equal card it becomes a stack with it.
func _on_equal(h: String, place: Vector3) -> Vector3:
	var best := place
	var near := 0.75
	for other in nodes:
		if other == h or not nodes[other].visible or _movable(nodes[other]) != other or nodes[other].info.name != nodes[h].info.name:
			continue
		var p: Vector3 = seat_frame(0).affine_inverse() * nodes[other].goal.origin
		var d := Vector2(p.x - place.x, p.z - place.y).length()
		if d < near:
			near = d
			best = Vector3(p.x + (0.16 if p.x < 0 else -0.16), p.z, place.z)
			if not _fits_lane(best, nodes[h].info): return place
			if not _by_hand.has(other): # the one below stays where it is, too
				_by_hand[other] = Vector3(p.x, p.z, 0)
				_moved[other] = true
	return best


## Everything of yours back to its default place.
func tidy() -> void:
	for h in nodes:
		var c: Dictionary = nodes[h].info
		if c.get("zone", "") == "battlefield" and int(c.seat) == 0 and _placed(c) != null:
			if c.has("at"):
				_tidied[h] = c.at
			_by_hand.erase(h)
			_moved[h] = true
	_order.clear()
	_kept[0] = {}
	_again()


## Lets go of everything, for example when the game is closed.
func _let_go() -> void:
	_camera_button = 0
	for h in _held:
		if nodes.has(h):
			nodes[h].held = false
	if _pressed and is_instance_valid(_pressed):
		_pressed.held = false
	_held.clear()
	_drop_tails()
	_chosen.clear()
	_pressed = null
	_pressing = false
	_doing = ""
	_box.visible = false


func _click(card: Card) -> void:
	var zone: String = card.info.get("zone", "")
	var p := Forge.prompt()
	var wanted: bool = card.handle in p.get("pick", []) or card.handle in p.get("targets", []) or card.handle in p.get("can", [])
	if zone in ["graveyard", "exile"] and not wanted:
		pile_opened.emit(int(card.info.seat), zone)
	else:
		clicked.emit(card.handle)


## Leaves the pointer alone while it is over a panel.
func forget_pointer() -> void:
	if _doing != "":
		return
	if hover != "":
		hover = ""
		pointed.emit("")
