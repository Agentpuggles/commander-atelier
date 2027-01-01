extends Control
## The moments the whole table looks up for: a commander comes into play, a player is out. A ribbon along the top that nobody has to click.

const Words := preload("res://src/hud_words.gd")
const SIZE := Vector2(560, 80)
const STAYS := 2.1

var hud
var _queue: Array = []
var _in_play := {}              ## commander handles on the battlefield
var _lost := [false, false, false, false]
var _known := false
var _now: Control


func _init(of) -> void:
	hud = of
	mouse_filter = MOUSE_FILTER_IGNORE
	custom_minimum_size = SIZE
	size = SIZE


func forget() -> void:
	UI.empty(self)
	_now = null
	_queue.clear()
	_in_play.clear()
	_lost = [false, false, false, false]
	_known = false


func show_state(s: Dictionary) -> void:
	var here := {}
	for h in Forge.cards:
		var c: Dictionary = Forge.cards[h]
		if int(c.get("cmd", 0)) > 0 and c.zone == "battlefield" and not c.get("down", false):
			here[h] = true
			if _known and not _in_play.has(h):
				var seat := int(c.get("owner", c.seat))
				_say(seat, str(c.name), "Your commander enters the battlefield" if seat == 0 else "%s’s commander enters the battlefield" % Words.name_of(seat), str(c.get("img", "")))
	_in_play = here
	for seat in 4:
		var out: bool = s.players[seat].get("lost", false)
		if _known and out and not _lost[seat] and seat > 0 and not s.over:
			var left: int = s.players.filter(func(p): return not p.get("lost", false)).size()
			_say(seat, "%s is out" % s.players[seat].name, "%d players are left" % left)
		_lost[seat] = out
	_known = true
	if s.over: _queue.clear()


func _say(seat: int, title: String, below: String, img := "") -> void:
	if hud.pace == 0 and OS.get_environment("VC_SHOTS") == "": return # at full speed it would never end
	if _queue.size() < 3: _queue.append([seat, title, below, img])


func _process(_delta: float) -> void:
	if _now == null and not _queue.is_empty() and not hud.opening.visible: _show(_queue.pop_front())


func _show(what: Array) -> void:
	var color: Color = hud.seat_color(what[0])
	var p := Control.new()
	p.size = SIZE
	p.mouse_filter = MOUSE_FILTER_IGNORE
	p.pivot_offset = SIZE / 2
	_now = p
	add_child(p)
	var back := Panel.new()
	var look := UI.box(Color(0.03, 0.035, 0.065, 0.95), Color(color, 0.9), 12, 0)
	look.border_width_bottom = 3
	look.shadow_color = Color(color, 0.35)
	look.shadow_size = 18
	back.add_theme_stylebox_override("panel", look)
	back.set_anchors_preset(PRESET_FULL_RECT)
	back.mouse_filter = MOUSE_FILTER_IGNORE
	p.add_child(back)
	var left := 26.0
	if what[3] != "":
		var art := DeckArt.painting(2)
		(art.material as ShaderMaterial).set_shader_parameter("round_by", 8.0)
		art.position = Vector2(8, 8)
		art.size = Vector2(140, SIZE.y - 16)
		p.add_child(art)
		DeckArt.show_painting(art, what[3])
		left = 164.0
	var title := UI.title(what[1], 29 if str(what[1]).length() < 22 else 23, UI.TEXT)
	var below := UI.label(what[2], 15, color.lerp(Color.WHITE, 0.5))
	for l: Label in [title, below]:
		l.position.x = left
		l.size.x = SIZE.x - left - 18
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		l.mouse_filter = MOUSE_FILTER_IGNORE
		p.add_child(l)
	title.position.y = 7 if str(what[1]).length() < 22 else 12
	below.position.y = 48
	p.modulate.a = 0.0
	var calm: bool = hud.table != null and hud.table.reduced
	if not calm:
		p.scale = Vector2(0.72, 1.0)
		p.create_tween().tween_property(p, "scale", Vector2.ONE, 0.42).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var t := p.create_tween()
	t.tween_property(p, "modulate:a", 1.0, 0.2)
	t.tween_interval(STAYS if _queue.is_empty() else STAYS * 0.6)
	t.tween_property(p, "modulate:a", 0.0, 0.35)
	t.tween_callback(func():
		_now = null
		p.queue_free())


## Over the far edge of the table, where nothing can be clicked. On a narrow window it is drawn smaller.
func place(from: float, to: float) -> void:
	var part := clampf((to - from) / SIZE.x, 0.5, 1.0)
	scale = Vector2(part, part)
	position = Vector2((from + to - SIZE.x * part) / 2, 8)
	visible = not hud._choice.visible and not hud.end.panel.visible and not hud.sheet.visible
