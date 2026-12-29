extends Control
## The steps of a turn as a slim row of signs. The current one is gold.

const Words := preload("res://src/hud_words.gd")
const STEPS := [["turn", "Untap"], ["sun", "Upkeep"], ["card", "Draw a card"], ["star", "Main phase 1: play cards"], ["sword", "Attack"],
	["shield", "Block"], ["burst", "Damage"], ["star", "Main phase 2: play cards"], ["moon", "End of turn"]]

var _now := -1
var _mine := false


func _init() -> void:
	custom_minimum_size = Vector2(0, 22)
	mouse_filter = MOUSE_FILTER_PASS


func show_step(phase: String, mine: bool) -> void:
	_now = Words.STEPS.get(phase, -1)
	_mine = mine
	queue_redraw()


func _get_tooltip(at: Vector2) -> String:
	return STEPS[clampi(int(at.x / size.x * STEPS.size()), 0, STEPS.size() - 1)][1]


func _draw() -> void:
	var wide := size.x / STEPS.size()
	var y := size.y / 2
	draw_line(Vector2(wide / 2, y), Vector2(size.x - wide / 2, y), Color(UI.GOLD, 0.25), 1.0)
	for i in STEPS.size():
		var at := Vector2(wide * (i + 0.5), y)
		var on := i == _now
		var color := UI.GOLD if _mine else Color(0.55, 0.7, 0.95)
		draw_circle(at, 11 if on else 8.5, color if on else Color(0.06, 0.07, 0.13), true, -1, true)
		var s := 15.0 if on else 12.0
		draw_texture_rect(UI.Symbols.icon(STEPS[i][0]), Rect2(at - Vector2(s, s) / 2, Vector2(s, s)), false, Color(0.05, 0.05, 0.1) if on else Color(1, 1, 1, 0.9 if i > _now else 0.5))
