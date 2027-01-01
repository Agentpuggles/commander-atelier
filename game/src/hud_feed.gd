extends VBoxContainer
## What people say, as short lines above the table that fade away, and the whole story behind the Log button. Plays are in hud_rail.gd.

const Words := preload("res://src/hud_words.gd")
const LINES := 2
const STAYS := 6.0
const PHRASES := ["Nice one!", "Good game!", "One moment, please", "Your turn"]

var hud
var open := false           ## you want to read the whole story
var log_panel := PanelContainer.new()
var chat := HBoxContainer.new()
var _scroll := ScrollContainer.new()
var _all := VBoxContainer.new()
var _turns: Array = []
var _page := -1 # -1 follows the latest turn
var _caption := UI.label("", 17, UI.GOLD)
var _changes := UI.label("", 15, UI.TEXT)
var _previous: Button
var _next: Button
var _live: Button
var _line := LineEdit.new()
var _phrases := HFlowContainer.new()
var _news: Array = []      ## [label, when]


func _init(of) -> void:
	hud = of
	add_theme_constant_override("separation", 3)
	mouse_filter = MOUSE_FILTER_IGNORE
	var v := VBoxContainer.new()
	log_panel.add_child(v)
	var head := HBoxContainer.new()
	var title := UI.title("What happened", 22)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(UI.button("Close", func(): open = false))
	v.add_child(head)
	var nav := HBoxContainer.new()
	_previous = UI.button("←", func(): _browse(-1))
	_previous.tooltip_text = "Previous turn"
	_next = UI.button("→", func(): _browse(1))
	_next.tooltip_text = "Next turn"
	_live = UI.button("Latest", func(): _browse(0))
	_caption.size_flags_horizontal = SIZE_EXPAND_FILL
	_caption.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for item in [_previous, _caption, _next, _live]: nav.add_child(item)
	v.add_child(nav)
	_changes.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_changes)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.custom_minimum_size = Vector2(380, 380)
	_all.size_flags_horizontal = SIZE_EXPAND_FILL
	_all.add_theme_constant_override("separation", 3)
	_scroll.add_child(_all)
	v.add_child(_scroll)
	_line.placeholder_text = "Say something to everybody"
	_line.max_length = 200
	_line.size_flags_horizontal = SIZE_EXPAND_FILL
	_line.text_submitted.connect(func(t): _say(t))
	chat.add_child(_line)
	chat.add_child(UI.button("Send", func(): _say(_line.text), Hud.GO))
	for p in PHRASES:
		var b := UI.button(p, func(): _say(p))
		b.add_theme_font_size_override("font_size", 15)
		_phrases.add_child(b)
	v.add_child(_phrases)
	v.add_child(chat)
	log_panel.visible = false


func forget() -> void:
	UI.empty(self)
	UI.empty(_all)
	_news.clear()
	_turns.clear()
	_page = -1
	open = false


func toggle(typing := false) -> void:
	open = not open or typing and not _line.has_focus()
	log_panel.visible = open
	if open:
		hud.tips.visible = false
		_browse(0)
		log_panel.reset_size()
		if typing and chat.visible: _line.grab_focus.call_deferred()


func friends(on: bool) -> void:
	chat.visible = on
	_phrases.visible = on


## How high the story may get.
func room(high: float) -> void:
	if not log_panel.visible: return
	var rest := log_panel.get_combined_minimum_size().y - _scroll.custom_minimum_size.y
	if absf(high - rest - _scroll.custom_minimum_size.y) > 1:
		_scroll.custom_minimum_size.y = maxf(60, high - rest)
		log_panel.reset_size()


func _say(text: String) -> void:
	if text.strip_edges() == "": return
	_line.text = ""
	var r: Dictionary = await Forge.ask("/v1/say", {text = text.strip_edges().left(200)})
	if not r.get("ok", false): hud.say("That could not be sent. " + str(r.get("error", "")))


func _down() -> void:
	await get_tree().process_frame
	if _page < 0: _scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)


func _browse(step: int) -> void:
	if _turns.is_empty(): return
	var last := _turns.size() - 1
	var index := last if step == 0 else clampi((_page if _page >= 0 else last) + step, 0, last)
	_page = -1 if index == last else index
	_summary(index)
	UI.empty(_all)
	var marks: Dictionary = hud.marks()
	for entry in _turns[index].lines:
		_keep(entry[0], marks, entry[1])
	_scroll.scroll_vertical = 0
	if _page < 0: _down()


func _summary(index: int) -> void:
	var row: Dictionary = _turns[index]
	_previous.disabled = index == 0
	_next.disabled = _page < 0
	_live.disabled = _page < 0
	_caption.text = row.title
	var changes := []
	for i in row.life.size():
		var delta := int(row.life[i]) - int(row.start[i])
		if delta or row.out[i] and not row.was_out[i]:
			changes.append("%s  %+d (%d)%s" % [Words.name_of(i), delta, row.life[i], "  ·  Out" if row.out[i] else ""])
	_changes.text = "Life unchanged" if changes.is_empty() else "Life   " + "    •    ".join(changes)


func add(lines: Array, said: Array) -> void:
	var s := Forge.state
	var life: Array = s.players.map(func(p): return int(p.life))
	var out: Array = s.players.map(func(p): return bool(p.lost))
	var turn := int(s.turn) if int(s.active) >= 0 else -1
	if s.over and not _turns.is_empty(): turn = _turns.back().turn
	var fresh: bool = _turns.is_empty() or _turns.back().turn != turn
	if fresh:
		var title := "Opening" if turn < 0 else "Turn %d  ·  %s" % [turn, Words.name_of(int(s.active))]
		var prior: Dictionary = {life=life, out=out} if _turns.is_empty() else _turns.back()
		_turns.append({turn=turn, title=title, start=prior.life, was_out=prior.out, life=life, out=out, lines=[]})
		if _turns.size() > 100:
			_turns.pop_front()
			if _page > 0:
				_page -= 1
				_previous.disabled = _page == 0
			elif _page == 0: _page = -1
	_append_latest(lines, said, life, out, fresh)


func _append_latest(lines: Array, said: Array, life: Array, out: Array, fresh: bool) -> void:
	var row: Dictionary = _turns.back()
	row.life = life
	row.out = out
	var marks: Dictionary = hud.marks()
	var spoken := said.map(func(x): return "%s: %s" % [x.get("name", ""), x.get("text", "")])
	var additions := []
	for raw in lines:
		if str(raw) in spoken: continue
		var line := Words.clean(str(raw))
		if line != "": additions.append([line, UI.GOLD if line.begins_with("Turn ") else UI.TEXT])
	for text: String in spoken:
		additions.append([text, Color(0.7, 0.88, 1)])
		_tell(text, marks, STAYS * 1.6, Color(0.7, 0.88, 1))
	row.lines.append_array(additions)
	if not open or _page >= 0: return
	if fresh:
		_browse(0)
		return
	_summary(_turns.size() - 1)
	for entry in additions: _keep(entry[0], marks, entry[1])
	if not additions.is_empty(): _down()


func _keep(line: String, marks: Dictionary, color: Color) -> void:
	var r := UI.rich(16, color)
	r.size_flags_horizontal = SIZE_EXPAND_FILL
	UI.write(r, line, marks)
	_all.add_child(r)



func _tell(line: String, marks: Dictionary, stays: float, color := UI.TEXT) -> void:
	var r := UI.rich(16, color, custom_minimum_size.x)
	r.add_theme_stylebox_override("normal", UI.box(Color(0.03,0.035,0.06,0.84),Color.TRANSPARENT,4,3))
	r.add_theme_constant_override("outline_size", 2)
	r.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.05, 0.85))
	r.autowrap_mode = TextServer.AUTOWRAP_OFF
	UI.write(r, _short(line, custom_minimum_size.x-8), marks)
	add_child(r)
	_news.append([r, Time.get_ticks_msec() / 1000.0 + stays])
	while _news.size() > LINES: _news.pop_front()[0].queue_free()


## As many words as fit in one line. The whole of it is in the log.
func _short(line: String, wide: float) -> String:
	line = line.replace("\n", " ")
	var font := get_theme_default_font()
	if font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x <= wide: return line
	while line.contains(" ") and font.get_string_size(line + " …", HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x > wide:
		line = line.left(line.rfind(" "))
	return line + " …"


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	while not _news.is_empty() and now > _news[0][1]:
		_news.pop_front()[0].queue_free()
	for i in _news.size():
		_news[i][0].modulate.a = clampf(_news[i][1] - now, 0, 1) * (1.0 if i == _news.size() - 1 else 0.78)
	visible = not log_panel.visible
