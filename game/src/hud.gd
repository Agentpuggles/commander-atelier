class_name Hud
extends CanvasLayer
## Everything flat on the screen during a game. The parts are in hud_*.gd; this one puts them together and hands your answers to Forge.
## All of it hangs under root(), so that it can also be drawn into a picture for VR.

signal leave
signal again                      ## "Play again" after a game. The button is only there when somebody listens.
signal said(text: String)

const Words := preload("res://src/hud_words.gd")
const Plate := preload("res://src/hud_plate.gd")
const Phase := preload("res://src/hud_phase.gd")
const Stack := preload("res://src/hud_stack.gd")
const Feed := preload("res://src/hud_feed.gd")
const Large := preload("res://src/hud_large.gd")
const Choice := preload("res://src/hud_choice.gd")
const End := preload("res://src/hud_end.gd")
const Sheet := preload("res://src/hud_sheet.gd")
const Tips := preload("res://src/hud_tips.gd")

const GO := Color(0.13, 0.36, 0.2)
const NO := Color(0.38, 0.13, 0.13)
const EDGE := 12.0

var reader = preload("res://src/hud_reader.gd").new(self)
var rail = preload("res://src/hud_rail.gd").new(self)
var boards := []
var table: Table
var paused := false
var pace := 700
var plates: Array = []
var stack_list = Stack.new(self)
var combat = preload("res://src/hud_combat.gd").new(self)
var feed = Feed.new(self)
var large = Large.new(self)
var end = End.new(self)
var sheet = Sheet.new(self)
var tips = Tips.new(self)
var late := 0                     ## answers that came after the question had gone. Harmless, but the test counts them.
var herald = preload("res://src/hud_herald.gd").new(self)
var opening = preload("res://src/hud_opening.gd").new(self)
var follow_turn := false
var _follow_key := ""
var _diagnostics: Array = []
var _reporting := false
var _network := UI.label("", 14)
var _network_tick := 0
var _glance = null                ## the mat to go back to when Tab is let go
var _turn_no := UI.label("", 14, UI.DIM)
var _view_toggle: Button
var _root := Control.new()
var _ask := PanelContainer.new()
var _ask_look := UI.box(UI.NIGHT, UI.GOLD, 10, 12)
var _head := UI.label("", 16, UI.GOLD)
var _phase = Phase.new()
var _thumb := TextureRect.new()
var _text := UI.rich(18)
var _sub := UI.label("", 15, UI.DIM)
var _people := HFlowContainer.new()
var _buttons := VBoxContainer.new()
var _tools := HBoxContainer.new()
var _pause: Button
var _speed: Button
var _log: Button
var _choice = Choice.new(self)
var _peek := {visible=false}
var _details := PanelContainer.new()
var _toast := UI.label("", 19)
var _toast_panel := PanelContainer.new()
var _toast_until := 0
var _banner := UI.title("", 44)
var _calling: Tween
var _asked := ""                  ## the question on show, so that it is only built when it changes
var _asked_at := 0                ## since when
var _changed_at := 0
var _quiet := 0                   ## since when Forge asks nothing
var _active := -1
var _about := ""
var _trouble := ""                ## what is wrong with the line to the host
var _sent := {}                   ## the answer on its way
var _next: Array = []             ## clicks made before the last one was taken in


func _ready() -> void:
	_root.theme = UI.theme()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(_root)
	_root.add_child(feed)
	for seat in 4:
		var plate = Plate.new(seat)
		plate.pressed.connect(func(): _on_player(seat))
		plate.opened.connect(func(on): _show_details(seat if on else -1))
		plates.append(plate)
		_root.add_child(plate)
	_root.add_child(rail)
	_root.add_child(opening)
	_root.add_child(herald)
	_root.add_child(reader)
	for i in 4:
		var b := UI.button("Field",func(): show_pile(i,"battlefield"))
		b.tooltip_text = "See every permanent, including stacked and overflow cards. F%d to focus mat." % (i+2)
		b.add_theme_font_size_override("font_size",14)
		for state in ["normal","pressed","hover"]:
			b.add_theme_stylebox_override(state,UI.box(Color("172032") if state=="normal" else Color("364157"),Color(UI.GOLD,0.4),5,6))
		boards.append(b)
		_root.add_child(b)
	_root.add_child(stack_list)
	_root.add_child(combat)
	_make_question()
	_pause = UI.tool("pause", "Pause the computer players (P)", _toggle_pause)
	_log = UI.tool("list", "What happened (L)", func(): feed.toggle())
	_speed = UI.tool("speed", "How fast the computer plays", _next_pace)
	for b in [_pause, _speed, _log, UI.tool("help", "Help and keys (H)", func(): sheet.open("help")), UI.tool("menu", "Menu (Esc)", func(): sheet.open("menu"))]:
		_tools.add_child(b)
	_view_toggle = UI.button("Overview",func(): table.focus(-1 if table.focus_seat == 0 and not table._manual_view else 0))
	_view_toggle.tooltip_text = "Your mat (F2) or all four players (Home)"
	_view_toggle.add_theme_font_size_override("font_size",15)
	_view_toggle.custom_minimum_size.x = 96
	_tools.add_child(_view_toggle)
	_tools.move_child(_view_toggle,0)
	for b in [UI.tool("book","Read the last plays (I)",reader.recent), UI.tool("hand","Your hand as a list",func(): show_pile(0,"hand")), UI.tool("eye","Camera, card reader and motion (V)",func(): sheet.open("view"))]:
		_tools.add_child(b)
		_tools.move_child(b,_tools.get_child_count()-3)
	_network.add_theme_stylebox_override("normal", UI.box(Color("111725ee"), Color("475367"), 6, 7))
	_network.mouse_filter = Control.MOUSE_FILTER_STOP
	_tools.add_child(_network)
	_tools.move_child(_network, 0)
	_network.visible = false
	_root.add_child(_tools)
	_root.add_child(feed.log_panel)
	_root.add_child(tips)
	_root.add_child(_choice)
	_root.add_child(end)
	_details.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_details.visible = false
	_root.add_child(_details)
	_root.add_child(large)
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.add_theme_constant_override("outline_size", 20)
	_banner.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.06, 0.85))
	_banner.modulate.a = 0.0
	_root.add_child(_banner)
	_toast_panel.add_child(_toast)
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.visible = false
	_root.add_child(_toast_panel)
	_root.add_child(sheet)
	Forge.link.connect(func(t): _trouble = t; refresh())
	Forge.failed.connect(func(why): if not Forge.state.is_empty(): end.gone(why))


## The one tree with everything in it.
func root() -> Control:
	return _root


func _make_question() -> void:
	_ask.add_theme_stylebox_override("panel", _ask_look)
	_ask_look.shadow_color = Color(0, 0, 0, 0.4)
	_ask_look.shadow_size = 8
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 7)
	_ask.add_child(v)
	_head.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_head.add_theme_font_override("font", UI.font("strong"))
	_head.mouse_filter = Control.MOUSE_FILTER_PASS
	var top := HBoxContainer.new()
	top.add_child(_head)
	top.add_child(_turn_no)
	v.add_child(top)
	v.add_child(_phase)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_thumb.material = UI.rounded()
	_thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_thumb.custom_minimum_size = Vector2(62, 87)
	_thumb.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_thumb.mouse_entered.connect(func(): show_large(_about))
	_thumb.mouse_exited.connect(func(): show_large(""))
	row.add_child(_thumb)
	_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_text)
	v.add_child(row)
	_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_sub)
	_people.add_theme_constant_override("h_separation", 6)
	_people.add_theme_constant_override("v_separation", 6)
	v.add_child(_people)
	_buttons.add_theme_constant_override("separation", 7)
	v.add_child(_buttons)
	_root.add_child(_ask)


# ---- What Forge says ----

func reset() -> void:
	reader.reset()
	_paused(false)
	_trouble = ""
	pace = int(Forge.hello.get("last", {}).get("pace", 700))
	_asked = ""
	_active = -1
	_diagnostics.clear()
	_glance = null
	_follow_key = ""
	follow_turn = bool(Forge.kept("follow_turn", false))
	_sent = {}
	_next.clear()
	for p in plates: p.forget()
	for part in [feed, rail, herald, opening, end, _choice]: part.forget()
	sheet.close()
	stack_list.show_stack([])
	tips.visible = false
	_details.visible = false
	show_large("")


func show_state(update: Dictionary) -> void:
	var s: Dictionary = Forge.state
	if s.is_empty() or s.get("players", []).size() < 4: return
	var p := Forge.prompt()
	_changed_at = Time.get_ticks_msec()
	_diagnostics.append({ms=_changed_at, turn=s.turn, phase=s.phase, active=s.active,
		action=p.get("kind", "wait"), version=Forge.version, latency_ms=Forge.latency(),
		life=s.players.map(func(player): return player.life)})
	if _diagnostics.size() > 100: _diagnostics.pop_front()
	if s.has("paused") and s.paused != paused: _paused(s.paused)
	reader.receive(update)
	rail.update()
	if p.get("kind","wait")!="wait" or s.over: _details.visible = false
	feed.custom_minimum_size.x = maxf(300, minf(_root.size.x*0.30,500))
	feed.add(update.get("log", []), update.get("said", []))
	end.remember(update.get("log", []))
	feed.friends(friends())
	_log.icon = UI.Symbols.icon("chat" if friends() else "list")
	for b in [_pause, _speed]: b.visible = hosting()
	stack_list.show_stack(s.get("stack", []))
	combat.update_fight(s,p)
	_choice.show_prompt({kind = "wait"} if s.over else p)
	refresh()
	end.show_state(s)
	herald.show_state(s)
	opening.show_state(s, p)
	if _choice.visible or reader.visible or feed.open or s.over: tips.visible=false
	elif p.get("kind","wait")!="wait": tips.show_state(s, p)
	_call(s, p)
	_go_on(p)


## Plates and question again, without news from Forge.
func refresh() -> void:
	var s: Dictionary = Forge.state
	if s.is_empty(): return
	var p := Forge.prompt()
	var q := Words.question(s, p)
	if p.get("kind") == "Block":
		var lone := Table.Combat.lone_block(Forge.cards)
		if not lone.is_empty():
			q.sub = "%s has menace. Add another blocker or remove %s." % [Forge.cards[lone.attacker].name, Forge.cards[lone.blocker].name]
	var aims := wanted_seats(p)
	for seat in 4:
		var who: Dictionary = s.players[seat]
		plates[seat].show_player(who, int(s.active) == seat and not s.over, seat in aims and not s.over, q.defender != "" and q.defender == str(who.name), seat_color(seat))
	_show_question(s, p, q, aims)


## The players the open question can be answered with.
func wanted_seats(p: Dictionary) -> Array:
	var out := []
	for t in p.get("targets", []): if not t is String and t != null: out.append(int(t))
	for o in p.get("options", []): if o.has("seat"): out.append(int(o.seat))
	if p.get("kind", "") == "Attack":
		for i in range(1, 4): if not Forge.state.players[i].lost: out.append(i)
	return out


## Does another person sit at this table?
func friends() -> bool:
	return Forge.state.get("players", []).filter(func(p): return p.get("human", false)).size() > 1


## Pause and speed belong to the one whose computer runs Forge.
func hosting() -> bool:
	return not Forge.guest


func seat_color(seat: int) -> Color:
	if seat < 0: return UI.TEXT
	var players: Array = Forge.state.get("players", [])
	var place := int(players[seat].get("place", seat)) if seat < players.size() else seat
	return Table.SEATS[posmod(place, 4)].color


## Names of the players in their colours, for texts.
func marks() -> Dictionary:
	var out := {}
	for i in Forge.state.get("players", []).size(): out[str(Forge.state.players[i].name)] = seat_color(i).lerp(Color.WHITE, 0.4)
	return out


func _show_question(s: Dictionary, p: Dictionary, q: Dictionary, aims: Array) -> void:
	var kind := str(p.get("kind", "wait"))
	var active := int(s.active)
	_ask.visible = not s.over
	_head.text = "%s  ·  %s" % ["Your turn" if active == 0 else Words.name_of(active), Words.phase(str(s.phase))] if active >= 0 else "Before the game"
	_head.add_theme_color_override("font_color", UI.GOLD if active <= 0 else seat_color(active).lerp(Color.WHITE, 0.4))
	_turn_no.text = "Turn %d" % int(s.turn) if active >= 0 else ""
	_head.tooltip_text = _head.text
	if kind=="ConfirmMulligan":
		var cards := Forge.cards.values().filter(func(c): return c.zone=="hand" and int(c.seat)==0)
		var count := cards.filter(func(c): return c.kind=="land").size()
		q.sub = "%d land%s in %d cards." % [count,"" if count==1 else "s",cards.size()]
	_phase.show_step(str(s.phase), active == 0)
	_phase.visible = active >= 0
	var asks: bool = kind != "wait" and not s.over
	var text: String = q.text
	var sub: String = q.get("sub", "")
	var players := []
	if not asks:
		text = _why_waiting(s)
		sub = ""
		q = {ok = "", cancel = "", turn = "", about = ""}
	elif kind in ["choice", "text"]:
		if _choice.visible:
			text = "Choose in the middle of the screen."
			sub = ""
			q.about = ""
		else:
			text = Choice.title(str(p.get("text", "")))
			sub = Words.how_many(p) if kind == "choice" else ""
			if _choice.on_table: sub = sub.trim_suffix(".") + ", on the table."
	elif _choice.visible and not _choice.looking:
		text = "Choose in the middle of the screen."
		sub = ""
		q = {ok = "", cancel = "", turn = "", about = ""}
	if asks and not _choice.visible:
		players = aims
	var key := JSON.stringify([int(p.get("id", -1)), kind, text, sub, q, players, _choice.visible, _choice.done_name(), _choice.on_table, _choice.picked, _root.size.x])
	if key == _asked: return
	var new := not _asked.begins_with("[%d," % int(p.get("id", -1)))
	_asked = key
	if new:
		_asked_at = Time.get_ticks_msec()
		if asks and not _choice.looking and feed._page < 0: feed.open = false
	_about = q.about
	var c: Dictionary = Forge.cards.get(_about, {})
	_thumb.visible = c.has("img")
	if c.has("img"):
		_thumb.texture = null
		Forge.picture_for(self, c.img, func(t): if Forge.cards.get(_about, {}).get("img", "") == c.img: _thumb.texture = t)
	var inner := _ask_wide() - 26.0
	_text = UI.for_rewrite(_text)
	_text.add_theme_font_size_override("normal_font_size", 18 if text.length() < 110 else 16)
	_text.set_meta("size", 18 if text.length() < 110 else 16)
	_text.fit_content = true
	_text.custom_minimum_size = Vector2(inner - (72 if _thumb.visible else 0), 0)
	_text.size.x = _text.custom_minimum_size.x
	UI.write(_text, text, marks())
	UI.limit(_text, 198.0)
	_sub.text = sub
	_sub.visible = sub != ""
	_sub.custom_minimum_size.x = inner
	UI.empty(_people)
	for seat in players:
		var b := UI.button(Words.name_of(seat), func(): _on_player(seat), seat_color(seat).darkened(0.62))
		if q.get("defender", "") == str(s.players[seat].name): UI.tint(b, Color(0.42, 0.16, 0.08), UI.GOOD)
		_people.add_child(b)
	_people.visible = not players.is_empty()
	UI.empty(_buttons)
	var list: Array = answers(q) if not kind in ["choice", "text"] else []
	_peek.visible = asks and not _choice.visible and (kind in ["choice", "text"] or not Choice.hidden_things(p).is_empty() and kind != "PassPriority")
	if kind in ["choice", "text"] and not _choice.visible:
		if _choice.done_name() != "": list.append(UI.button(_choice.done_name(), _choice.finish, GO))
		list.append(UI.button("Show as a list" if _choice.on_table else "Show the choices", func(): _choice.visible = true; refresh(), null if _choice.on_table else GO))
	elif _peek.visible:
		list.append(UI.button("Show the list", func(): _choice.visible = true; refresh()))
	if asks and kind=="SelectEntitiesFromList" and not _choice.visible and list.is_empty() and p.get("pick",[]).is_empty() and p.get("targets",[]).is_empty():
		list.append(UI.button("Browse battlefield",func(): show_pile(0,"battlefield"),GO))
	_put_buttons(list)
	_buttons.visible = not list.is_empty()
	_ask_look.bg_color = Color(0.09, 0.085, 0.115, 0.96) if asks else Color(UI.NIGHT, 0.8)
	_ask_look.border_color = UI.GOLD if asks else Color(UI.GOLD, 0.3)
	_ask_look.set_border_width_all(2 if asks else 1)
	_ask.reset_size()


## The buttons for a question in plain words.
func answers(q: Dictionary) -> Array:
	var out := []
	if q.ok != "":
		var b := UI.button(q.ok, func(): act("ok"), GO)
		b.tooltip_text = (q.get("ok_tip", "") + "  (Space)").strip_edges()
		b.set_meta("key", "Space")
		out.append(b)
	if q.cancel != "":
		var b := UI.button(q.cancel, func(): act("cancel"), NO if not str(q.cancel).begins_with("Attack") else null)
		b.tooltip_text = "(Backspace)"
		out.append(b)
	if q.turn != "":
		var b := UI.button(q.turn, func(): act("end_turn"))
		b.tooltip_text = "Do nothing more until this turn is over  (T)"
		b.set_meta("key", "T")
		out.append(b)
	return out


## Side by side while the names are short, otherwise the main one on a row of its own.
func _put_buttons(list: Array) -> void:
	var letters := 0
	for b in list: letters += b.text.length() + 4
	var row: HBoxContainer = null
	for b: Button in list:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 17)
		if row == null or letters > 32 and row.get_child_count() == 1 and row.get_index() == 0:
			row = HBoxContainer.new()
			row.add_theme_constant_override("separation", 7)
			_buttons.add_child(row)
		row.add_child(b)
	for b: Button in list:
		var alone: bool = b.get_parent().get_child_count() == 1
		if b.get_meta("key", "") == "Space":
			b.add_theme_font_size_override("font_size", 19)
			b.custom_minimum_size.y = 50
		if b.has_meta("key") and (alone or b.text.length() < 9): UI.key(b, b.get_meta("key"))


## Why nothing is asked of you right now. Never empty.
func _why_waiting(s: Dictionary) -> String:
	if s.over: return "The game is over."
	if s.get("crashed", false): return "This game cannot go on."
	if _trouble != "": return _trouble
	if paused: return "Paused. The computer players wait until you go on." if hosting() else "The host has paused the game."
	var names := []
	var gone := []
	var people := false
	for w in s.get("waiting", []):
		if int(w) == 0: continue
		var q: Dictionary = s.players[int(w)]
		names.append(str(q.name))
		people = people or q.get("human", false)
		if not q.get("connected", true): gone.append(str(q.name))
	if not gone.is_empty(): return "%s lost the connection. The game waits until they are back." % " and ".join(gone)
	if people: return "Waiting for %s." % " and ".join(names)
	if s.players[0].lost: return "You are out. %s is playing." % Words.name_of(int(s.active))
	if _quiet > 0 and Time.get_ticks_msec() - maxi(_quiet, _changed_at) > 9000: return "Still thinking. That can take a while when the table is full."
	if int(s.active) > 0: return "%s is playing…" % Words.name_of(int(s.active))
	return "One moment…"


## "Your turn", or that you are asked something after a while of watching.
func _call(s: Dictionary, p: Dictionary) -> void:
	var waits: bool = p.get("kind", "wait") == "wait"
	var now := Time.get_ticks_msec()
	if not s.over and not s.players[0].lost:
		if int(s.active) == 0 and _active != 0 and _active != -1: _shout("Your turn")
		elif int(s.active) != 0 and not waits and _quiet > 0 and now - _quiet > 1500: _ask_look.border_color = UI.GOLD
	_active = int(s.active)
	_quiet = (_quiet if _quiet > 0 else now) if waits else 0


## A word on the edge of the table, between your mat and your hand: never over something you may want to click.
func _shout(text: String) -> void:
	_ask_look.border_color = UI.GOLD
	_banner.text = text
	_banner.reset_size()
	if _calling: _calling.kill()
	_banner.modulate.a = 0.0
	_calling = create_tween()
	_calling.tween_property(_banner, "modulate:a", 1.0, 0.01 if table and table.reduced else 0.22)
	_calling.tween_interval(1.1)
	_calling.tween_property(_banner, "modulate:a", 0.0, 0.5)


func _place_banner(w: float, h: float) -> void:
	if _banner.modulate.a <= 0.0 or table == null: return
	var high: float = table._hand_row().height + 11.0 if not table._hand.is_empty() else 0.0
	_banner.position = Vector2(w * 0.5 + (table.hand_left - table.room_right) * 0.5 - _banner.size.x * 0.5, h - high - _banner.size.y - 4)
	_banner.visible = not _choice.visible and not end.panel.visible

# ---- What you do ----

## Marks what you picked for the open choice on the table as well.
func show_picked() -> void:
	var p := Forge.prompt()
	if p.get("kind", "") == "choice" and not Choice.single(p):
		p["chosen"] = _choice.picked.filter(func(i): return p.options[i].has("h")).map(func(i): return p.options[i].h)
		if table and table.has_method("_mark"): table.call("_mark")
	refresh()


## A card clicked on the table: the answer to the open choice, or a move for Forge.
func on_card(h: String) -> void:
	var p := Forge.prompt()
	var kind := str(p.get("kind", "wait"))
	if kind == "wait" or Forge.state.over:
		return
	if kind == "choice":
		_choice.pick_card(h)
		return
	for o in p.get("items", []):
		if o.get("h", "") == h:
			act("stack", {item = int(o.item)})
			return
	act("card", {card = h})


func _on_player(seat: int) -> void:
	var p := Forge.prompt()
	if seat in wanted_seats(p) and not Forge.state.over:
		if p.kind == "choice": _choice.pick_seat(seat)
		else: act("player", {seat = seat})
	elif not p.get("kind", "") in ["choice", "text"] or not _choice.visible:
		_choice.look(seat, "graveyard")


## A card of the table was dropped on a pile or on the hand. Only Forge moves cards there.
func on_asked(h: String, zone: String) -> void:
	var p := Forge.prompt()
	if h in p.get("can", []) or h in p.get("pick", []) or h in p.get("targets", []) or p.get("options", []).any(func(o): return o.get("h", "") == h):
		on_card(h)
	else:
		say("Forge moves cards to the %s when the rules say so." % {graveyard = "graveyard", exile = "exile pile", hand = "hand", library = "library", command = "command zone"}.get(zone, zone))


## Where you laid your cards, for the others at the table.
func on_arranged(list: Array) -> void:
	Forge.ask("/v1/arrange", {cards = list})


## Hands an answer to Forge. While the last one is on its way, further clicks on cards wait their turn; anything else would answer a
## question you have not seen yet, so it is dropped.
func act(kind: String, more := {}) -> void:
	var p := Forge.prompt()
	if kind != "concede" and _on_its_way():
		if kind in ["card", "player", "stack"] and p.get("kind", "") != "PassPriority" and _next.size() < 8: _next.append([int(p.get("id", -1)), kind, more, p.get("kind","")])
		return
	var mine := {id = int(p.get("id", -1)), kind = p.get("kind", ""), version = Forge.version, until = Time.get_ticks_msec() + 1500}
	_sent = mine
	var why := await Forge.act(kind, more)
	if why == "That question has already changed" or why == "Forge is working":
		late += 1 # the next question is about to appear
	elif why != "":
		if _sent == mine: _sent = {}
		say(why)


func _on_its_way() -> bool:
	if Forge.busy: return true
	if _sent.is_empty(): return false
	var p := Forge.prompt()
	# A played card changes the table before the next question comes.
	var same: bool = int(p.get("id", -1)) == _sent.id and p.get("kind", "") == _sent.kind
	if Time.get_ticks_msec() > _sent.until or not same or _sent.kind != "PassPriority" and Forge.version != _sent.version:
		_sent = {}
		return false
	return true


func _go_on(p: Dictionary) -> void:
	while not _next.is_empty() and (_next[0][0] != int(p.get("id", -1)) or _next[0][3] != p.get("kind","")): _next.pop_front()
	if not _next.is_empty() and not _on_its_way():
		var a: Array = _next.pop_front()
		act(a[1], a[2])


func concede() -> void:
	act("concede")


func say(text: String) -> void:
	_toast.text = text
	_toast_panel.visible = true
	_toast_panel.reset_size()
	_toast_until = Time.get_ticks_msec() + 2500 + text.length() * 30
	said.emit(text)


func _toggle_pause() -> void:
	if not hosting(): return
	if reader.owns_pause:
		reader.dismiss()
		return
	var on := not paused
	if await Forge.tell("pause", {on = 1 if on else 0}) == "":
		_paused(on)
		refresh()


func _paused(on: bool) -> void:
	paused = on
	_pause.icon = UI.Symbols.icon("play" if on else "pause")
	_pause.tooltip_text = "Go on (P)" if on else "Pause the computer players (P)"


func _next_pace() -> void:
	for i in Sheet.SPEEDS.size():
		if Sheet.SPEEDS[i][1] <= pace:
			var next: Array = Sheet.SPEEDS[(i + 1) % Sheet.SPEEDS.size()]
			set_pace(next[1])
			return


func set_pace(millis: int) -> void:
	pace = millis
	var why := await Forge.tell("pace", {millis = millis})
	for s in Sheet.SPEEDS: if s[1] == millis: say("Computer players: " + str(s[0]).to_lower() if why == "" else why)


## All cards of a graveyard, exile or command zone.
func show_pile(seat: int, zone: String) -> void:
	if _choice.visible and not _choice.looking: return
	feed.open = false
	_details.visible = false
	_choice.look(seat, zone if zone in ["graveyard", "exile", "command","battlefield"] or (zone=="hand" and seat==0) else "graveyard")


func show_large(h: String) -> void:
	large.want(h)


## The panels nothing may cover.
func solid() -> Array:
	return (plates + [_tools, _ask, stack_list, combat, reader, rail, tips, _choice, _details, feed.log_panel]).filter(func(p): return p.is_visible_in_tree())


## Where the cards on the table are on the screen.
func card_places() -> Array:
	var out := []
	if table and table.camera and table.get_viewport() == get_viewport():
		for h in table.nodes:
			if table.nodes[h].visible: out.append(table.camera.unproject_position(table.nodes[h].position))
	return out


## The table does not hear that the pointer has gone on to a panel.
func _leave_table() -> void:
	if table == null or table.hover == "" or get_viewport().gui_get_hovered_control() == null: return
	var mine: bool = large._want != table.hover
	var keep := [large._want, large._say]
	table.forget_pointer()
	if mine: large.want(keep[0], keep[1])


func show_text(h: String, text: String) -> void:
	large.want(h, text)


func panel_open() -> bool:
	return _choice.visible


func _show_details(seat: int) -> void:
	_details.visible = seat >= 0 and not Forge.state.is_empty() and not _choice.visible and not sheet.visible and not reader.visible and not feed.open and not end.panel.visible
	if not _details.visible: return
	UI.empty(_details)
	_details.add_child(plates[seat].details())
	_details.set_meta("seat", seat)
	_details.reset_size()


# ---- Places ----

func _ask_wide() -> float:
	return clampf(_root.size.x * 0.187, 298, 400)


## Everything keeps to the corners and to the wood along the top. The felt belongs to the cards, the lower middle to your hand.
func _place() -> void:
	var w := _root.size.x
	var h := _root.size.y
	for p in plates + [_ask, stack_list]:
		if p.visible and not p.size.is_equal_approx(p.get_combined_minimum_size()): p.reset_size()
	plates[0].position = Vector2(EDGE, h - plates[0].size.y - EDGE)
	plates[1].position = Vector2(EDGE, 8)
	plates[2].position = Vector2(w - plates[2].size.x - EDGE, 8)
	plates[3].position = Vector2(w - plates[3].size.x - EDGE, h-plates[3].size.y-EDGE)
	_ask.position = Vector2(w - _ask.size.x - EDGE, plates[3].position.y - _ask.size.y - 9)
	_tools.position = Vector2(plates[2].position.x - _tools.size.x - EDGE, 10)
	stack_list.position = Vector2(w - stack_list.size.x - EDGE, plates[2].size.y + 18)
	stack_list.visible = not Forge.state.get("stack",[]).is_empty() and not Forge.state.over and not _choice.visible and stack_list.position.y + stack_list.size.y < _ask.position.y-4
	combat.place_at(w-EDGE,stack_list.position.y+(stack_list.size.y+8 if stack_list.visible else 0),_ask.position.y-8,not _choice.visible and not sheet.visible and not end.panel.visible and not _details.visible)
	feed.position = Vector2(plates[1].size.x + EDGE + 14, 10)
	feed.custom_minimum_size.x = clampf(_tools.position.x - feed.position.x - 14, 200, 500)
	tips.position = Vector2(EDGE, plates[1].size.y+18)
	tips.wide(300.0)
	if _choice.visible or reader.visible or feed.open or _details.visible or end.panel.visible: tips.visible = false
	if _choice.visible or reader.visible or feed.open or end.panel.visible: _details.visible = false
	feed.log_panel.visible = feed.open and not _choice.visible
	feed.log_panel.position = Vector2(EDGE, plates[1].size.y + 18)
	feed.room(minf(460, plates[0].position.y - feed.log_panel.position.y - 10))
	for seat in 4:
		var b: Button = boards[seat]
		var plate: Control = plates[seat]
		var count: int = table.overflow[seat].size() if table else 0
		var text := "Field  +%d" % count if count else "Field"
		if b.text != text:
			b.text = text
			b.reset_size()
		b.modulate = UI.GOLD if count else Color.WHITE
		b.position = Vector2(plate.position.x + plate.size.x - b.size.x - 9, plate.position.y+5)
		b.visible = not _choice.visible and not end.panel.visible
	var rail_top: float = tips.position.y + tips.size.y + 8 if tips.visible else plates[1].size.y + 20
	rail.position = Vector2(EDGE, rail_top)
	rail.visible = not reader.visible and not feed.open and not _choice.looking and not end.panel.visible
	rail.room(plates[0].position.y - rail_top - 12)
	if table:
		table.room_top = maxf(100,plates[2].size.y + 14)
		# One place for the camera, whether or not somebody's play is on show: the reader then covers no more than the margin of a mat.
		var side: float = reader.wide(_root.size) if reader.duration != 0 else 0.0
		table.room_left = maxf(326.0, side - 44.0)
		table.hand_left = maxf(table.room_left, reader.size.x + 24.0) if reader.visible else maxf(table.room_left, feed.log_panel.size.x + 24.0) if feed.open else table.room_left
		table.room_right = maxf(_ask_wide(),maxf(_ask.size.x,plates[3].size.x)) + EDGE + 12
		_view_toggle.text = "Overview" if table.focus_seat == 0 and not table._manual_view else "My mat"
		table.with_hud = true
	_toast_panel.position = Vector2((w - _toast_panel.size.x) / 2, h * 0.66 - _toast_panel.size.y / 2)
	_toast_panel.visible = _toast_panel.visible and not _choice.visible and not end.panel.visible
	end.place()
	_place_banner(w,h)
	if table:
		opening.place(table.room_left, w - table.room_right, h)
		herald.place(plates[1].get_rect().end.x + 10, _tools.position.x - 10)
		feed.modulate.a = 0.0 if is_instance_valid(herald._now) and herald.visible else 1.0
	if _details.visible:
		var plate: Control = plates[_details.get_meta("seat")]
		var above: bool = plate == plates[0] or plate == plates[3]
		var at := Vector2(plate.position.x + (plate.size.x - _details.size.x) / 2, plate.position.y - _details.size.y - 8 if above else plate.position.y + plate.size.y + 8)
		_details.position = at.clamp(Vector2(4, 4), Vector2(w, h) - _details.size - Vector2(4, 4))
		if _details.get_rect().intersects(_ask.get_rect()) or (stack_list.visible and _details.get_rect().intersects(stack_list.get_rect())): _details.visible = false


# Deliberately omit invites, player names, chat, hand contents and raw server logs.
func report_state() -> Dictionary:
	var s := Forge.state
	var players := []
	for player in s.get("players", []):
		var item := {}
		for field in ["life","lost","connected","human","hand","library","damage","place"]:
			if player.has(field): item[field] = player[field]
		players.append(item)
	var board := []
	for c in Forge.cards.values():
		if c.zone != "battlefield": continue
		var item := {}
		for field in ["seat","name","pt","dmg","tapped","sick","combatTraits","priorCommanderDamage"]:
			if c.has(field): item[field] = c[field]
		board.append(item)
	return {release=Forge.release_version(), engine=Engine.get_version_info().string,
		os=OS.get_name(), viewport=str(_root.size), fps=Engine.get_frames_per_second(),
		role="Guest" if Forge.guest else "Host" if Forge.hosting else "Solo",
		reconnects=Forge.recovered, late_actions=late, turn=s.get("turn"), phase=s.get("phase"),
		action=Forge.prompt().get("kind"), active=s.get("active"), players=players,
		battlefield=board, stack_count=s.get("stack",[]).size()}


func save_report() -> void:
	if _reporting or Forge.state.is_empty(): return
	_reporting = true
	sheet.close()
	var path := Forge.data.path_join("reports").path_join(Time.get_datetime_string_from_system().replace(":", "-") + "-" + str(Time.get_ticks_msec()))
	var success := DirAccess.make_dir_recursive_absolute(path) == OK
	if success:
		for file in ["state.json", "events.json"]:
			var output := FileAccess.open(path.path_join(file), FileAccess.WRITE)
			if not output:
				success = false
				break
			output.store_string(JSON.stringify(report_state() if file == "state.json" else _diagnostics, "  "))
			output.flush()
			success = success and output.get_error() == OK
			output.close()
	if success and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var shot := _root.get_viewport().get_texture().get_image()
		success = shot != null and shot.save_png(path.path_join("table.png")) == OK
	_reporting = false
	if not success:
		say("Could not save the full report. Check available disk space.")
		return
	print("Local report saved in ", path)
	if not OS.has_environment("VC_TEST"): OS.shell_open("file://" + path)
	say("Report saved locally. Review the screenshot for private information before sharing.")


func _connection(now: int) -> void:
	_network.visible = Forge.at_table()
	if not _network.visible or now < _network_tick: return
	_network_tick = now + 500
	var ms := Forge.latency()
	var tint := UI.GOOD
	var label := "Host" if Forge.hosting else "Online"
	if Forge.disconnected_at:
		label = "Retrying · %ds" % int((now - Forge.disconnected_at) / 1000.0)
		tint = UI.BAD
	elif Forge.hosting and Forge.state.players.any(func(p): return p.get("human",false) and not p.lost and not p.get("connected",true)):
		label = "Seat held"
		tint = UI.GOLD
	elif ms >= 0:
		tint = UI.GOOD if ms < 120 else UI.GOLD if ms < 250 else UI.BAD
		label = "%s · %d ms" % ["Host" if Forge.hosting else ("Good" if ms < 120 else "Fair" if ms < 250 else "Slow"), ms]
	_network.text = label
	_network.add_theme_color_override("font_color", tint)
	_network.tooltip_text = ("Slowest connected guest" if Forge.hosting else "Round trip to host") + " · Green under 120 ms, amber under 250 ms, red from 250 ms. TCP has no latency reading."


func _process(_delta: float) -> void:
	if not visible or Forge.state.is_empty(): return
	if not sheet.visible and not _choice.visible and not feed.open and not end.panel.visible and not get_viewport().gui_get_focus_owner() is LineEdit and not Input.is_key_pressed(KEY_CTRL) and not Input.is_key_pressed(KEY_ALT):
		var x := int(Input.is_key_pressed(KEY_D))-int(Input.is_key_pressed(KEY_A))
		var z := int(Input.is_key_pressed(KEY_S))-int(Input.is_key_pressed(KEY_W))
		if x or z: table.move_view(Vector2(x,z),_delta)
	_connection(Time.get_ticks_msec())
	_follow_player()
	reader.place(_root.size,_delta)
	var now := Time.get_ticks_msec()
	_look_up()
	if _toast_panel.visible and now > _toast_until: _toast_panel.visible = false
	if not _next.is_empty(): _go_on(Forge.prompt())
	if _quiet > 0 and now - _quiet > 9000 and Engine.get_process_frames() % 60 == 0: refresh()
	if _ask_look.border_color.a > 0.5 and now - _asked_at < 1600: _ask_look.border_color = UI.GOLD.lerp(Color.WHITE, 0.5 + 0.5 * sin((now - _asked_at) * 0.012))
	_place()
	_leave_table()


## Move once per turn or blocking decision. Manual adjustments then stay put.
func _follow_player() -> void:
	if not follow_turn or not table or _glance != null or sheet.visible or _choice.visible or feed.open: return
	if table._pressing or table._doing != "" or table._camera_button != 0: return
	var s := Forge.state
	if s.get("over", false) or int(s.get("active", -1)) < 0: return
	var seat := 0 if Forge.prompt().get("kind") == "Block" else int(s.active)
	var key := "%d/%d" % [int(s.turn), seat]
	if key == _follow_key: return
	_follow_key = key
	if table.focus_seat != seat or table._manual_view:
		var pitch := table._pitch if table.focus_seat >= 0 else Table.MAT_PITCH
		table.focus(seat)
		table._pitch = pitch


## While Tab is held you see the whole table. Letting go brings you back to where you were.
func _look_up() -> void:
	if table == null: return
	var want: bool = Input.is_key_pressed(KEY_TAB) and not Input.is_key_pressed(KEY_ALT) and not sheet.visible and not get_viewport().gui_get_focus_owner() is LineEdit
	if want and _glance == null and (table.focus_seat >= 0 or table._manual_view):
		_glance = table.save_view()
		table.focus(-1)
	elif not want and _glance != null:
		if table.focus_seat < 0 and not table._manual_view: table.restore_view(_glance)
		_glance = null


func _unhandled_key_input(event: InputEvent) -> void:
	if not visible or not event.pressed or event.echo or Forge.state.is_empty():
		return
	if event.keycode == KEY_F8:
		get_viewport().set_input_as_handled()
		save_report()
		return
	if event.keycode == KEY_ESCAPE:
		if sheet.visible: sheet.close()
		elif _choice.looking: _choice.close_look()
		elif feed.open: feed.toggle()
		elif reader.visible: reader.dismiss()
		else: sheet.open("menu")
		get_viewport().set_input_as_handled()
		return
	if _choice.looking and event.keycode in [KEY_SPACE,KEY_ENTER,KEY_KP_ENTER,KEY_T]: return
	if event.keycode == KEY_X and not (event.ctrl_pressed or event.alt_pressed or event.meta_pressed):
		if sheet.visible or _choice.visible or feed.open or end.panel.visible or get_viewport().gui_get_focus_owner() is LineEdit: return
		if reader.shown.get("kind","")=="inspect":
			reader.dismiss()
		elif table and table.hover!="" and table._doing=="":
			reader.inspect(table.hover)
			large.want("")
		else: return
		get_viewport().set_input_as_handled()
		return
	if reader.visible and reader.pinned and event.keycode in [KEY_LEFT,KEY_RIGHT]:
		reader.step(1 if event.keycode==KEY_LEFT else -1)
		get_viewport().set_input_as_handled()
		return
	if reader.visible and event.keycode in [KEY_SPACE,KEY_ENTER,KEY_KP_ENTER] and reader.get_global_rect().has_point(reader.get_global_mouse_position()):
		reader.pin(not reader.pinned)
		get_viewport().set_input_as_handled()
		return
	if sheet.visible or table and table.get("_drag") == true:
		return
	var p := Forge.prompt()
	var kind := str(p.get("kind", "wait"))
	var fresh := Time.get_ticks_msec() - _asked_at < 220 # a key meant for the question before this one
	match event.keycode:
		KEY_SPACE, KEY_ENTER, KEY_KP_ENTER:
			if fresh: return
			if kind == "choice" and _choice.done_name() != "": _choice.finish()
			elif str(p.get("ok", "")) != "": act("ok")
		KEY_BACKSPACE:
			if not fresh and Words.question(Forge.state, p).cancel != "": act("cancel")
		KEY_T:
			if kind == "PassPriority": act("end_turn")
		KEY_I: reader.recent()
		KEY_V: sheet.open("view")
		KEY_HOME: table.focus(-1)
		KEY_F2, KEY_F3, KEY_F4, KEY_F5: table.focus(int(event.keycode)-int(KEY_F2))
		KEY_P: _toggle_pause()
		KEY_L: feed.toggle()
		KEY_C: if friends(): feed.toggle(true)
		KEY_H, KEY_F1: sheet.open("help")
		_:
			var n: int = event.keycode - KEY_1
			if n >= 0 and n < 9 and kind == "choice" and _choice.visible and not fresh: _choice.pick(n)
