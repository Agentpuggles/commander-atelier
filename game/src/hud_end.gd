extends Control
## How a game ends: a feast, a fair loss, being out while the others play on, or a fault in Forge.

const Words := preload("res://src/hud_words.gd")
const SPARKS := [Color(1, 0.8, 0.25), Color(1, 0.4, 0.35), Color(0.45, 0.78, 1), Color(0.55, 1, 0.55), Color(1, 0.6, 0.95)]

var hud
const WHY := {"damage from generals": "21 damage from one commander", "life total reached 0": "no life left", "empty library": "had no card left to draw",
	"poison counters": "10 poison counters"}

var panel := PanelContainer.new()
var shown := ""
var tale = preload("res://src/hud_tale.gd").new(self)
var _cast := [0, 0, 0, 0]       ## spells everybody cast
var _led := [0, 0, 0, 0]        ## and how often a commander
var _fates := {}
var _hit := {n = 0}
var _bursts: Array = []
var _time := 0.0
var _last := 0.0


func _init(of) -> void:
	hud = of
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_preset(PRESET_FULL_RECT)
	panel.visible = false
	add_child(panel)
	set_process(false)


func forget() -> void:
	shown = ""
	panel.visible = false
	_fates.clear()
	_cast = [0, 0, 0, 0]
	_led = [0, 0, 0, 0]
	tale.forget()
	_hit = {n = 0}
	_bursts.clear()
	set_process(false)
	queue_redraw()


## Remembers how everybody lost, and your hardest hit on a player. Forge's own words.
func remember(lines: Array) -> void:
	for raw in lines:
		var line := Words.clean(str(raw))
		for p in Forge.state.get("players", []):
			if line.begins_with(str(p.name) + " has lost "):
				_fates[p.name] = _why(line.substr(str(p.name).length() + 10))
		if line.contains(" combat damage to ") and line.contains(" deals "):
			var name := line.get_slice(" deals ", 0)
			var n := int(line.get_slice(" deals ", 1))
			var to := line.get_slice(" combat damage to ", 1).trim_suffix(".")
			var mine := Forge.cards.values().any(func(c): return c.name == name and int(c.seat) == 0 and c.zone == "battlefield")
			if n > int(_hit.n) and mine and Forge.state.players.slice(1).any(func(p): return p.name == to):
				_hit = {n = n, name = name, to = to}


## Forge's reason in plain words.
static func _why(text: String) -> String:
	for w in WHY: if text.contains(w): return WHY[w]
	return text.trim_prefix("because of ").trim_prefix("because ").trim_prefix("due to ")


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(tale) and tale.get_parent() == null: tale.free()


## One play, as the reader wrote it down.
func played(e: Dictionary) -> void:
	var seat := int(e.get("seat", -1))
	if e.get("kind", "") != "cast" or seat < 0 or seat > 3: return
	_cast[seat] += 1
	if int(Forge.cards.get(e.get("h", ""), {}).get("cmd", 0)) > 0: _led[seat] += 1


func show_state(s: Dictionary) -> void:
	tale.note(s)
	var now := ""
	var me: Dictionary = s.players[0]
	var winner := str(s.get("winner", ""))
	if s.get("crashed", false) and not s.over: now = "crashed"
	elif s.over: now = "draw" if winner in ["", "null"] else "won" if winner == str(me.name) and not me.lost else "lost"
	elif me.lost: now = "out"
	if now == shown: return
	shown = now
	panel.visible = now != ""
	if now == "": return
	var turn := int(s.turn)
	var others: Array = s.players.slice(1).map(func(p): return str(p.name))
	var title: String = {won = "You win!", lost = winner + " wins", draw = "A draw", out = "You are out", crashed = "Forge ran into a fault"}[now]
	var below: String = {
		won = "You beat %s, %s and %s in %d turns, with %d life left." % [others[0], others[1], others[2], turn, int(me.life)] if others.size() == 3 else "",
		lost = "That was turn %d. Better luck next time!" % turn, draw = "Nobody won. That was turn %d." % turn,
		out = "The others play on. You can keep watching, or stop here.",
		crashed = "This game cannot go on from here. " + ("It was saved at your last turn: choose Continue last game in the menu." if s.get("saved", false) else "You can start a new one from the menu.")}[now]
	_open(now, title, below)


## Forge itself has gone.
func gone(why: String) -> void:
	if shown == "gone": return
	shown = "gone"
	_open("gone", "Forge has stopped", why)


func _open(kind: String, title: String, below: String) -> void:
	if tale.get_parent(): tale.get_parent().remove_child(tale) # it is kept for the next time
	UI.empty(panel)
	var won := kind == "won"
	var look := UI.box(Color(0.10, 0.08, 0.04, 0.95) if won else UI.NIGHT, UI.GOLD if won else Color(UI.GOLD, 0.5), 16, 28)
	look.set_border_width_all(3 if won else 1)
	look.shadow_color = Color(UI.GOLD, 0.35) if won else Color(0, 0, 0, 0.5)
	look.shadow_size = 40 if won else 16
	panel.add_theme_stylebox_override("panel", look)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	var big := UI.title(title, 70 if won else 48, UI.GOLD if kind != "crashed" and kind != "gone" else UI.BAD)
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(big)
	var text := UI.label(below, 19)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.custom_minimum_size.x = 620
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(text)
	if kind in ["won", "lost", "draw", "out"]:
		_recap(v)
		if _hit.has("name"): _fate(v, "Your hardest hit: %s, %d to %s" % [_hit.name, _hit.n, _hit.to], UI.GOLD)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	if kind == "out": row.add_child(UI.button("Keep watching", close, Hud.GO))
	elif not kind in ["crashed", "gone"]: row.add_child(UI.button("Look at the table", close))
	if not kind in ["gone", "crashed"] and not hud.again.get_connections().is_empty(): row.add_child(UI.button("Play again", func(): hud.again.emit(), Hud.GO))
	row.add_child(UI.button("To the menu", func(): hud.leave.emit(), Hud.GO if kind != "out" else null))
	v.add_child(row)
	panel.visible = true
	panel.reset_size()
	panel.modulate.a = 0.0
	create_tween().tween_property(panel, "modulate:a", 1.0, 0.35)
	if won and not hud.table.reduced:
		panel.scale = Vector2(0.5, 0.5)
		create_tween().tween_property(panel, "scale", Vector2.ONE, 0.7).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_time = 0.0
		_last = 0.0
		set_process(true)
	place()


func close() -> void:
	panel.visible = false


## The game at a glance: everybody's life over the turns, and a line about each player.
func _recap(v: VBoxContainer) -> void:
	if tale.tale.size() > 2:
		var head := UI.label("Life, turn by turn", 14, UI.DIM)
		v.add_child(head)
		tale.custom_minimum_size = Vector2(720, clampf(size.y * 0.23, 120, 220))
		tale.queue_redraw()
		v.add_child(tale)
	var g := GridContainer.new()
	g.columns = 5
	g.add_theme_constant_override("h_separation", 18)
	g.add_theme_constant_override("v_separation", 3)
	for t in ["", "Player", "Life", "Spells", "How it ended"]: g.add_child(UI.label(t, 13, UI.DIM))
	var players: Array = Forge.state.players
	for seat in players.size():
		var p: Dictionary = players[seat]
		var key := Panel.new()
		key.custom_minimum_size = Vector2(11, 11)
		key.size_flags_vertical = SIZE_SHRINK_CENTER
		key.add_theme_stylebox_override("panel", UI.box(tale.color(seat), Color.TRANSPARENT, 6, 0))
		g.add_child(key)
		var lost: bool = p.get("lost", false)
		var out: int = tale.out(seat)
		var fate: String = ("Out in turn %d" % out if out > 0 else "Out") + (": " + str(_fates[p.name]).trim_suffix(".") if _fates.has(p.name) else "") if lost \
			else "Won the game" if str(Forge.state.get("winner", "")) == str(p.name) else "Lost" if Forge.state.get("over", false) and str(Forge.state.get("winner", "")) != "" else "Still in the game"
		var cells := [UI.label("You" if seat == 0 else str(p.name), 16), UI.label("–" if lost else str(int(p.life)), 16),
			UI.label(str(_cast[seat]) + ("  (commander ×%d)" % _led[seat] if _led[seat] > 0 else ""), 16), UI.label(fate, 16, UI.DIM if lost else UI.GOLD)]
		cells[0].add_theme_font_override("font", UI.font("strong"))
		cells[3].text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		cells[3].custom_minimum_size.x = 440
		cells[3].tooltip_text = fate
		cells[3].mouse_filter = MOUSE_FILTER_PASS
		for c in cells: g.add_child(c)
	v.add_child(g)


func _fate(v: VBoxContainer, text: String, color := UI.DIM) -> void:
	var l := UI.label(text, 17, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 620
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(l)


func place() -> void:
	panel.pivot_offset = panel.size / 2
	panel.position = Vector2((size.x - panel.size.x) / 2, clampf(size.y * 0.42 - panel.size.y / 2, 8, maxf(8, size.y - panel.size.y - 8)))


# ---- Fireworks ----

func _process(delta: float) -> void:
	_time += delta
	if _time < 9.0 and _time > _last + 0.42:
		_last = _time
		_bursts.append({at = Vector2(randf_range(0.08, 0.92) * size.x, randf_range(0.08, 0.6) * size.y), since = _time, color = SPARKS.pick_random(), turn = randf() * TAU, far = randf_range(110, 210)})
	_bursts = _bursts.filter(func(b): return _time - b.since < 1.7)
	if _time > 11.0: set_process(false)
	queue_redraw()


func _draw() -> void:
	for b in _bursts:
		var age: float = (_time - b.since) / 1.7
		var out: float = b.far * (1 - pow(1 - age, 3))
		var tail: float = b.far * (1 - pow(1 - maxf(0, age - 0.12), 3))
		var fall := Vector2(0, 70 * age * age)
		var c := Color(b.color, 1 - age)
		for i in 18:
			var d := Vector2.from_angle(b.turn + i * TAU / 18) * (1.0 if i % 2 else 0.72)
			draw_line(b.at + d * tail + fall, b.at + d * out + fall, c, 3.5 * (1 - age) + 0.8, true)
			draw_circle(b.at + d * out + fall, 2.6 * (1 - age) + 0.6, c)
