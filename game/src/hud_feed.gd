extends VBoxContainer
## The last two plays as short lines on the wood above the table that fade away, and the whole story behind the Log button.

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
	var title := UI.label("What happened", 18, UI.GOLD)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	head.add_child(title)
	head.add_child(UI.button("Close", func(): open = false))
	v.add_child(head)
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


func toggle(typing := false) -> void:
	open = not open or typing and not _line.has_focus()
	log_panel.visible = open
	if open:
		log_panel.reset_size()
		_down.call_deferred()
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
	_scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)


func add(lines: Array, said: Array) -> void:
	var marks: Dictionary = hud.marks()
	var spoken := said.map(func(x): return "%s: %s" % [x.get("name", ""), x.get("text", "")])
	for raw in lines:
		if str(raw) in spoken: continue
		var line := Words.clean(str(raw))
		if line == "": continue
		var turn := line.begins_with("Turn ")
		_keep(line, marks, UI.GOLD if turn else UI.TEXT)
		if Words.is_play(line): _tell(line, marks, STAYS)
	for text: String in spoken:
		_keep(text, marks, Color(0.7, 0.88, 1))
		_tell(text, marks, STAYS * 1.6, Color(0.7, 0.88, 1))
	if log_panel.visible and not (lines.is_empty() and said.is_empty()): _down()


func _keep(line: String, marks: Dictionary, color: Color) -> void:
	var r := UI.rich(16, color)
	r.size_flags_horizontal = SIZE_EXPAND_FILL
	UI.write(r, line, marks)
	_all.add_child(r)
	if _all.get_child_count() > 250: _all.get_child(0).queue_free()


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
