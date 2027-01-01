extends Control
## How everybody's life went, turn by turn. Point at it for the numbers.

# Steps of the four seats' colours that stay apart on a dark ground, also for colour-blind eyes.
const LINES := [Color("4f78ee"), Color("b8324a"), Color("35b573"), Color("d08a10")]
const GROUND := Color("0d101c")
const LEFT := 34.0
const RIGHT := 128.0
const TOP := 12.0
const LOW := 24.0

var hud
var tale: Array = []            ## {turn, life = [4], lost = [4]} for the end of every turn
var _at := -1


func _init(of) -> void:
	hud = of
	mouse_exited.connect(func(): _at = -1; queue_redraw())


func note(s: Dictionary) -> void:
	var turn := int(s.turn)
	if int(s.active) < 0: return
	var row := {turn = turn, life = s.players.map(func(p): return maxi(0, int(p.life))), lost = s.players.map(func(p): return bool(p.get("lost", false)))}
	if tale.is_empty() or int(tale.back().turn) != turn: tale.append(row)
	else: tale[-1] = row


func forget() -> void:
	tale.clear()
	_at = -1


## In which turn a player went out, or 0.
func out(seat: int) -> int:
	for row in tale: if row.lost[seat]: return int(row.turn)
	return 0


static func color(seat: int) -> Color:
	var players: Array = Forge.state.get("players", [])
	return LINES[posmod(int(players[seat].get("place", seat)) if seat < players.size() else seat, 4)]


func _plot() -> Rect2:
	return Rect2(LEFT, TOP, size.x - LEFT - RIGHT, size.y - TOP - LOW)


func _x(turn: float) -> float:
	var first := float(tale[0].turn)
	return _plot().position.x + _plot().size.x * (turn - first) / maxf(1.0, float(tale.back().turn) - first)


func _most() -> float:
	var most := 40
	for row in tale: for n in row.life: most = maxi(most, n)
	return ceilf(most / 20.0) * 20.0


func _y(life: float) -> float:
	return _plot().end.y - _plot().size.y * life / _most()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and tale.size() > 1:
		var best := 0
		for i in tale.size(): if absf(_x(tale[i].turn) - event.position.x) < absf(_x(tale[best].turn) - event.position.x): best = i
		if best != _at:
			_at = best
			queue_redraw()


func _draw() -> void:
	if tale.size() < 2: return
	var font := UI.font("text")
	var strong := UI.font("strong")
	var r := _plot()
	var most := _most()
	var step := 20.0 if most <= 80 else ceilf(most / 80.0) * 20.0
	var n := 0.0
	while n <= most:
		draw_line(Vector2(r.position.x, _y(n)), Vector2(r.end.x, _y(n)), Color(1, 1, 1, 0.16 if n == 0 else 0.07), 1.0)
		draw_string(font, Vector2(0, _y(n) + 4), str(int(n)), HORIZONTAL_ALIGNMENT_RIGHT, LEFT - 9, 12, UI.DIM)
		n += step
	var first := int(tale[0].turn)
	var last := int(tale.back().turn)
	var every := 1
	for e in [1, 2, 5, 10, 20, 50, 100]:
		every = e
		if (last - first) / float(e) <= 8.0: break
	for t in range(ceili(first / float(every)) * every, last + 1, every):
		if t > 0: draw_string(font, Vector2(_x(t) - 30, r.end.y + 17), ("Turn %d" if t <= every else "%d") % t, HORIZONTAL_ALIGNMENT_CENTER, 60, 12, UI.DIM)
	if _at >= 0: draw_line(Vector2(_x(tale[_at].turn), r.position.y), Vector2(_x(tale[_at].turn), r.end.y), Color(1, 1, 1, 0.35), 1.0)
	var ends := []
	for seat in [3, 2, 1, 0]:
		var line := PackedVector2Array()
		var gone := false
		for row in tale:
			line.append(Vector2(_x(row.turn), _y(row.life[seat])))
			if row.lost[seat]:
				gone = true
				break
		if line.size() > 1: draw_polyline(line, color(seat), 2.0, true)
		var tip := line[-1]
		if gone:
			draw_circle(tip, 7.0, GROUND, true, -1, true)
			for way in [Vector2(4, 4), Vector2(4, -4)]: draw_line(tip - way, tip + way, color(seat), 2.5, true)
		else:
			draw_circle(tip, 6.5, GROUND, true, -1, true)
			draw_circle(tip, 4.5, color(seat), true, -1, true)
			ends.append([tip.y, seat])
	# Names at the ends, pushed apart where the lines end close together.
	ends.sort_custom(func(a, b): return a[0] < b[0])
	var free := r.position.y - 4
	for e in ends:
		var y := maxf(e[0], free)
		free = y + 17
		draw_string(strong, Vector2(r.end.x + 14, y + 4), "%d  %s" % [tale.back().life[e[1]], "You" if e[1] == 0 else Forge.state.players[e[1]].name], HORIZONTAL_ALIGNMENT_LEFT, RIGHT - 14, 13, UI.TEXT)
	if _at >= 0: _tip(font, strong, r)


func _tip(font: Font, strong: Font, r: Rect2) -> void:
	var row: Dictionary = tale[_at]
	var box := Rect2(0, r.position.y, 158, 104)
	box.position.x = _x(row.turn) + 12 if _x(row.turn) + 180 < size.x else _x(row.turn) - 170
	draw_style_box(UI.box(Color(0.06, 0.07, 0.12, 0.97), Color(UI.GOLD, 0.45), 7, 0), box)
	draw_string(strong, box.position + Vector2(11, 20), "Turn %d" % int(row.turn), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UI.GOLD)
	for seat in 4:
		var y := box.position.y + 39 + seat * 17
		var gone: bool = row.lost[seat]
		draw_circle(Vector2(box.position.x + 16, y - 4), 4, color(seat), true, -1, true)
		draw_string(font, Vector2(box.position.x + 27, y), "You" if seat == 0 else str(Forge.state.players[seat].name), HORIZONTAL_ALIGNMENT_LEFT, 82, 13, UI.DIM if gone else UI.TEXT)
		draw_string(strong, Vector2(box.position.x + 108, y), "out" if gone else str(row.life[seat]), HORIZONTAL_ALIGNMENT_RIGHT, 38, 13, UI.DIM if gone else UI.TEXT)
