extends Node
## Practice: plays by itself through the same buttons and clicks you use, looks whether every panel is in order, and takes pictures.
## Only with VC_TEST set.
## VC_TEST=<seconds>,<seed>   VC_SHOTS=<folder>,<second>,<second>...   VC_DECK=<deck>   VC_PACE=<millis>
## VC_LOOK=1: at the end also shows rare questions that are made up, with the cards of that game.

const Choice := preload("res://src/hud_choice.gd")

var _end := 30.0
var _rng := RandomNumberGenerator.new()
var _shots: Array = []
var _folder := ""
var _t := 0.0
var _id := -1
var _since := 0.0
var _acted := 0.0
var _tried := {}
var _turn := -1
var _kinds := {}
var _refused := {}
var _frames := 0
var _main: Node
var _hud
var _looked := 0.0
var _found := {}
var _idle := 0.0


var full_match := OS.has_environment("ATELIER_MATCH")
var _combat_seen := ""
var _ribbon: Control                ## the last announcement that was photographed
var _ribbons := 0
var _last_report := ""
var _shot_turn := -1
var _shot_log := -1


func _capture_turn(s: Dictionary) -> void:
	if _folder == "" or s.over or not OS.has_environment("ATELIER_TOUR"): return
	var turn := int(s.turn)
	if turn != _shot_turn:
		_shot_turn = turn
		_shoot("focus-%03d" % turn, 0.7)
	if turn < 5 or turn == _shot_log or Forge.prompt().get("kind") != "PassPriority": return
	_shot_log = turn
	_hud.feed.toggle()
	_hud.feed._browse(-1)
	await _shoot("history-%03d" % turn, 0.04)
	_hud.feed.open = false


func _report(s: Dictionary) -> void:
	var line := str(s.turn," ",s.active," ",s.players.map(func(q): return q.life)," ",s.get("winner",""))
	if line != _last_report:
		_last_report = line
		print("MATCH ",line," ",s.phase)
	var attacks := []
	for c in Forge.cards.values():
		if c.has("attacks") or c.has("blocks"):
			attacks.append([c.seat,c.name,c.get("pt",""),c.get("attacks",""),c.get("blocks",[])])
	var now := str(attacks)
	if _combat_seen == now: return
	_combat_seen = now
	if not attacks.is_empty():
		print("COMBAT ",s.turn," ",now)
		_shoot("combat-%03d-%s" % [s.turn, "block" if str(s.phase).contains("Block") else "attack"])


func _ready() -> void:
	_main = get_parent()
	_hud = _main.hud
	var a := OS.get_environment("VC_TEST").split(",")
	_end = float(a[0])
	_rng.seed = int(a[1])
	var b := OS.get_environment("VC_SHOTS").split(",", false)
	if not b.is_empty():
		_folder = b[0]
		_shots = Array(b.slice(1)).map(func(x): return float(x))
		if FileAccess.file_exists(_folder + "/asked.txt"): DirAccess.remove_absolute(_folder + "/asked.txt")
	_hud.said.connect(func(t): _refused[t] = _refused.get(t, 0) + 1)
	Forge.failed.connect(func(why): print("PROBLEM failed: ", why); _finish())
	Forge.ready_to_play.connect(func():
		await _shoot("menu", 1.0)
		var w: Dictionary = _main.menu.wanted()
		w.deck = OS.get_environment("VC_DECK") if OS.has_environment("VC_DECK") else "random"
		w.pace = 0 if not OS.has_environment("VC_PACE") else int(OS.get_environment("VC_PACE"))
		w.name = "Tester"
		for d in Forge.decks: # by its name too
			if w.deck != "random" and str(d.name).contains(w.deck): w.deck = d.id
		if OS.has_environment("ATELIER_TEST_RESUME"):
			w.saved = true
		await _main._start(w)
		if not _main.table.playing:
			await get_tree().create_timer(5).timeout
			if not _main.table.playing:
				_problem("the game does not start", str(w.deck))
				_finish())


func _shoot(name: String, wait := 0.0) -> void:
	if _folder == "": return
	if wait > 0: await get_tree().create_timer(wait).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_folder, name])


func _process(delta: float) -> void:
	if not _main.table.playing or Forge.state.is_empty(): return
	_t += delta
	_frames += 1
	if not _shots.is_empty() and _t >= _shots[0]:
		_shoot("t%02d" % int(_shots.pop_front()))
	if _folder != "" and is_instance_valid(_hud.herald._now) and _hud.herald._now != _ribbon and _ribbons < 4:
		_ribbon = _hud.herald._now
		_ribbons += 1
		_shoot("herald%d" % _ribbons, 0.8)
	var s: Dictionary = Forge.state
	if full_match:
		_report(s)
		_capture_turn(s)
	if _t > _end or s.over:
		_finish()
		return
	var p := Forge.prompt()
	if _t - _looked > 0.5:
		_looked = _t
		check()
	var kind := str(p.get("kind", "wait"))
	if kind == "wait":
		_since = _t
		_idle += delta
		if _idle > 45 and not s.players[0].lost: _problem("45 seconds without a question", JSON.stringify(s.get("waiting", [])))
		return
	_idle = 0.0
	if int(p.id) != _id:
		_id = int(p.id)
		_since = _t
		_acted = 0.0
		_kinds[kind] = _kinds.get(kind, 0) + 1
		_note(p)
		if kind != "PassPriority" and _kinds[kind] < 4: _shoot("%s%d" % [kind, _kinds[kind]], 2.2 if kind == "ConfirmMulligan" and _kinds[kind] == 1 else 0.5)
	elif _t - _since > 12:
		_problem("no way forward", JSON.stringify(p).left(400))
		_finish()
		return
	# A person first looks. Pictures need the panel to stand still.
	var think := 0.9 if _folder != "" and kind != "PassPriority" and _kinds[kind] < 4 else _rng.randf_range(0.12, 0.3)
	if full_match: think = 0.065
	elif _folder != "" and kind == "ConfirmMulligan" and _kinds[kind] == 1: think = 2.6 # the four commanders come in first
	if _t - _since < think or _t - _acted < 0.2 or _hud._on_its_way() or not _hud._next.is_empty(): return
	if int(s.turn) != _turn:
		_turn = int(s.turn)
		_tried = {}
		_wander()
	_acted = _t
	_move(s, p)


## Now and then a person looks at something: a card, the log, a player, a pile.
func _wander() -> void:
	if full_match or OS.has_environment("ATELIER_VERIFY"): return
	var h = Forge.cards.keys()[_rng.randi() % Forge.cards.size()]
	match _rng.randi() % 7:
		5: _try_keys()
		6: _hud._show_details(_rng.randi() % 4)
		0: _hud.show_large(h)
		1:
			_hud.show_large("")
			_hud._show_details(-1)
		2: _hud.feed.toggle()
		3: _hud.show_pile(_rng.randi() % 4, "graveyard")
		4: _hud.on_asked(h, "graveyard")


## Presses the button of the question that begins with this. False when there is none.
func _press(starts: String, where: Control = null) -> bool:
	for b in (where if where else _hud._ask).find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and not b.disabled and b.text.begins_with(starts):
			b.pressed.emit()
			return true
	return false


## A key, the way the keyboard sends it.
func _key(code: Key) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.pressed = down
		get_viewport().push_input(e)


func _try_keys() -> void:
	# Escape dismisses the topmost inspector, then the log, then opens the menu.
	for i in 4:
		if not (_hud.reader.visible or _hud._choice.looking or _hud.feed.open): break
		_key(KEY_ESCAPE)
	for k in [[KEY_ESCAPE, "the menu"], [KEY_H, "the help"]]:
		_key(k[0])
		if not _hud.sheet.visible: _problem("a key does not open " + k[1])
		_key(KEY_ESCAPE)
		if _hud.sheet.visible: _problem("Esc does not close " + k[1])


func _press_main() -> void:
	if str(Forge.prompt().get("ok", "")) != "" and _rng.randf() < 0.3:
		_key(KEY_SPACE)
		return
	var where: Control = _hud._choice if _hud._choice.visible and not _hud._choice.looking else _hud._buttons
	for b in where.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and not b.disabled and not b.text in ["Look at the table", "Show the list", "Show as a list"]:
			b.pressed.emit()
			return
	_problem("the green button is missing", str(Forge.prompt().get("ok", "")))
	_hud.act("ok")


func _move(s: Dictionary, p: Dictionary) -> void:
	var clicked: Signal = _main.table.clicked
	match str(p.kind):
		"text":
			for l in _hud._choice.find_children("*", "LineEdit", true, false):
				l.text = "2"
				l.text_submitted.emit("2")
				return
			_problem("no box to type in", str(p.get("text", "")))
			_hud.act("text", {text = "1"})
		"choice": _choose(p)
		"ConfirmMulligan": _press("New hand" if _rng.randf() < 0.25 and _kinds.ConfirmMulligan < 3 else "Keep")
		"PassPriority":
			var can: Array = p.get("can", []).filter(func(h): return Forge.cards.has(h) and Forge.cards[h].zone in ["hand", "command", "battlefield", "graveyard"] and not _tried.has(h))
			can.sort_custom(func(a, b): return _worth(a) > _worth(b))
			if can.is_empty() or int(s.active) != 0 and _rng.randf() < 0.6: _press_main()
			else:
				_tried[can[0]] = true
				clicked.emit(can[0])
		"Attack":
			if _tried.has("attack") or _rng.randf() < 0.15:
				_press_main()
				return
			_tried["attack"] = true
			var alive := [1, 2, 3].filter(func(i): return not s.players[i].lost)
			_hud._on_player(alive[_rng.randi() % alive.size()])
			for c in Forge.cards.values():
				if (p.get("can",[]).is_empty() or c.h in p.can) and c.zone == "battlefield" and int(c.seat) == 0 and c.kind == "creature" and not c.get("tapped", false) and not c.get("sick", false) and _rng.randf() < 0.8:
					clicked.emit(c.h)
		"Block":
			var lone := Table.Combat.lone_block(Forge.cards)
			if not lone.is_empty():
				clicked.emit(lone.blocker if lone.attacker in p.get("chosen", []) else lone.attacker)
				return
			var key := "block" + str(_turn)
			if not _tried.has(key):
				_tried[key] = true
				for c in Forge.cards.values():
					if (p.get("can",[]).is_empty() or c.h in p.can) and c.zone == "battlefield" and int(c.seat) == 0 and c.kind == "creature" and not c.get("tapped", false) and _rng.randf() < 0.6: clicked.emit(c.h)
			else: _press_main()
		_:
			var open := []
			for t in p.get("targets", []) + p.get("pick", []):
				if t != null and not t in p.get("chosen", []): open.append(t)
			for o in p.get("more", []) + p.get("items", []):
				if not o.get("on", false): open.append(o)
			var more: bool = not open.is_empty() and p.get("chosen", []).size() < 2 and _rng.randf() < 0.4
			if str(p.get("ok", "")) != "" and not more:
				_press_main()
				return
			if open.is_empty() and p.kind in ["LondonMulligan", "SelectCardsFromList"]:
				for h in Forge.cards: if Forge.cards[h].zone == "hand": open.append(h)
			if open.is_empty():
				if str(p.get("cancel", "")) != "": _hud.act("cancel")
				return
			var t = open[_rng.randi() % open.size()]
			if t is Dictionary: _tap_option(p, t)
			elif t is String: clicked.emit(t)
			else: _hud._on_player(int(t))


func _worth(h) -> int:
	return {"land": 5, "creature": 3}.get(Forge.cards[h].kind, 2) if Forge.cards[h].zone != "battlefield" else 1


## Something on the list in the middle.
func _tap_option(p: Dictionary, o: Dictionary) -> void:
	if not _hud._choice.visible and not _press("Show the list"): _problem("a list without a button for it", str(p.get("text", "")))
	var all := Choice.hidden_things(p)
	for i in all.size():
		if (o.has("item") and all[i].get("item") == o.item or o.has("h") and all[i].get("h") == o.h) and i < _hud._choice._tiles.size():
			_hud._choice._tiles[i].pressed.emit()
			return
	_problem("something to choose is not on the list", str(o))


func _choose(p: Dictionary) -> void:
	var c = _hud._choice
	if not c.visible and not c.on_table and not _hud._peek.visible: _problem("a choice without its panel", str(p.get("text", "")))
	var n: int = maxi(int(p.min), mini(1, int(p.max)))
	if p.get("ordered", false) and int(p.min) == p.options.size() and _rng.randf() < 0.4: n = 1 # the rest as shown
	if c.picked.size() >= n and int(p.max) != 1:
		if c.visible: c._done.pressed.emit()
		else: _press("Done")
		return
	var left := range(p.options.size()).filter(func(i): return not i in c.picked)
	var i: int = left[_rng.randi() % left.size()]
	if not c.visible:
		if p.options[i].has("h"): _main.table.clicked.emit(p.options[i].h)
		else: _hud._on_player(int(p.options[i].get("seat", 1)))
	elif i < c._tiles.size(): c._tiles[i].pressed.emit()
	elif not _press(str(p.options[i].label), c): _problem("a choice without a button", str(p.options[i].label))


# ---- Is everything in order? ----

func _problem(what: String, more := "") -> void:
	if _found.has(what): return
	_found[what] = true
	print("PROBLEM %s: %s" % [what, more.replace("\n", " / ")])
	_shoot("problem_" + what.left(24).validate_filename().replace(" ", "_"))


func check() -> void:
	var room := Rect2(Vector2.ZERO, _hud.root().size)
	var s: Dictionary = Forge.state
	var p := Forge.prompt()
	var kind := str(p.get("kind", "wait"))
	var text: String = _hud._text.get_parsed_text().strip_edges()
	if not s.over:
		if not _hud._ask.is_visible_in_tree() or text == "":
			_problem("waiting without a word why" if kind == "wait" else "a question that is not visible", JSON.stringify(p).left(200))
		elif kind != "wait" and _t - _since > 0.5 and not Forge.busy and not _hud._choice.visible and _hud._buttons.find_children("*", "Button", true, false).is_empty() \
				and p.get("targets", []).is_empty() and p.get("pick", []).is_empty():
			_problem("a question without any way to answer it", JSON.stringify(p).left(300))
	var panels := {question = _hud._ask, tools = _hud._tools, stack = _hud.stack_list, choice = _hud._choice, log = _hud.feed.log_panel, tip = _hud.tips}
	for i in 4: panels["plate %d" % i] = _hud.plates[i]
	# The felt belongs to the cards: small panels stay off it. The question may cover its lower corner.
	var felt := Rect2(room.size.x * 0.2, room.size.y * 0.21, room.size.x * 0.6, room.size.y * 0.5)
	var hand := Rect2(room.size.x * 0.21, room.size.y * 0.76, room.size.x * 0.58, room.size.y * 0.24)
	if not _hud._choice.placed: panels.erase("choice")
	if _hud.large.visible: # it may cover cards, but no panel
		for k in panels:
			if panels[k].is_visible_in_tree() and panels[k].get_global_rect().intersects(_hud.large.get_global_rect()) and (k != "choice" or panels[k].size.x < room.size.x - 660): _problem("the large card covers " + k, str(_hud.large.get_global_rect()))
	var names := panels.keys().filter(func(k): return panels[k].is_visible_in_tree())
	for i in names.size():
		var a: Rect2 = panels[names[i]].get_global_rect()
		if not room.grow(1).encloses(a): _problem("%s goes off the screen" % names[i], str(a))
		if not names[i] in ["choice", "log"] and a.intersects(felt): _problem("%s covers the middle of the table" % names[i], str(a))
		if names[i] != "log" and a.intersects(hand): _problem("%s covers the hand" % names[i], str(a))
		for j in range(i + 1, names.size()):
			if a.grow(-1).intersects(panels[names[j]].get_global_rect().grow(-1)): _problem("%s and %s overlap" % [names[i], names[j]], "%s %s" % [a, panels[names[j]].get_global_rect()])
	for b in _hud.root().find_children("*", "Control", true, false):
		if not (b is BaseButton or b.has_meta("tap")) or not b.is_visible_in_tree(): continue
		if not _hud._choice.placed and _hud._choice.is_ancestor_of(b): continue
		var r: Rect2 = b.get_global_rect()
		var up: Node = b.get_parent()
		while up and not up is ScrollContainer: up = up.get_parent()
		if up == null and not room.grow(1).encloses(r): _problem("a button outside the screen", "%s %s" % [b.get("text"), r])
		elif up and (r.position.x < up.get_global_rect().position.x - 1 or r.end.x > up.get_global_rect().end.x + 1): _problem("a choice that is cut off", str(r))


## Every kind of question a few times, as Forge sent it: material for looking at the panels.
func _note(p: Dictionary) -> void:
	if _folder == "" or _kinds[p.kind] > (40 if p.kind == "choice" else 6): return
	var path := _folder + "/asked.txt"
	var f := FileAccess.open(path, FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE)
	f.seek_end()
	f.store_line(JSON.stringify({phase = Forge.state.phase, active = Forge.state.active, stack = Forge.state.stack, prompt = p}))


func _finish() -> void:
	set_process(false)
	var s: Dictionary = Forge.state
	if not s.is_empty():
		for h in Forge.cards:
			if not _main.table.nodes.has(h): print("PROBLEM a card is not on the table: ", Forge.cards[h].name)
		if _main.table.nodes.size() != Forge.cards.size(): print("PROBLEM %d cards on the table, Forge has %d" % [_main.table.nodes.size(), Forge.cards.size()])
		print("turn %d, over %s, life %s, cards %d, asked %s, said %s, too late %d, %d frames a second" % [int(s.turn), s.over, s.players.map(func(p): return int(p.life)), Forge.cards.size(), _kinds, _refused, _hud.late, int(_frames / maxf(_t, 0.1))])
	if Forge.hosting and full_match: await get_tree().create_timer(2.0).timeout
	await _shoot("end", 0.8)
	if not full_match and OS.has_environment("ATELIER_VERIFY") and not s.is_empty() and _folder != "":
		set_physics_process(false)
		_hud.visible = false
		_main.table.with_hud = false
		_main.table.focus(-1)
		await _shoot("overview", 1.0)
		_main.table.focus(0)
		await _shoot("mat", 0.95)
		_main.table.with_hud = true
		_hud.visible = true
		_hud.reader.dismiss()
		await _shoot("seat", 0.85)
		_main.table.orbit(Vector2(80,-114))
		await _shoot("orbit",0.9)
		_main.table.focus(-1)
	if OS.has_environment("VC_LOOK") and not s.is_empty(): await _rare()
	print("TEST DONE")
	get_tree().root.propagate_notification(NOTIFICATION_WM_CLOSE_REQUEST)


# ---- Questions that hardly ever come up ----

## The pointer goes to a card of each player, and then away from it.
func _sides(field: Array) -> void:
	for seat in 4:
		# Only cards that a pointer can reach: not under a button, not beyond the edge.
		var own := field.filter(func(c):
			if int(c.seat) != seat: return false
			var at: Vector2 = _main.table.camera.unproject_position(_main.table.nodes[c.h].position)
			return get_viewport().get_visible_rect().grow(-8).has_point(at) and not _hud.solid().any(func(q): return q.get_global_rect().has_point(at)))
		if own.is_empty(): continue
		_point(_main.table.camera.unproject_position(_main.table.nodes[own[-1].h].position))
		await get_tree().create_timer(0.6).timeout
		if not _hud.large.visible: _problem("the large card does not open", "seat %d" % seat)
		check()
		await _shoot("look_side%d" % seat)
		_point(_hud.plates[2].get_global_rect().get_center())
		await get_tree().process_frame
		await get_tree().process_frame
		if _hud.large.visible: _problem("the large card stays when the pointer has left")


func _point(at: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = at
	e.global_position = at
	get_viewport().push_input(e, true)


func _rare() -> void:
	Forge.game = "" # from here on nothing comes from Forge any more
	await get_tree().create_timer(0.3).timeout
	var all: Array = Forge.cards.values()
	var seen := all.filter(func(c): return c.has("img") and c.zone in ["battlefield", "hand", "graveyard", "command"])
	var field := all.filter(func(c): return c.has("img") and c.zone == "battlefield")
	if seen.size() < 8 or field.size() < 3:
		print("PROBLEM too few cards for the made-up questions")
		return
	var cards := seen.slice(0, 8).map(func(c): return {label = c.name, h = c.h, tip = c.get("type", "")})
	var base := {turn = 7, phase = "Main phase, precombat", active = 0, over = false, stack = [], waiting = [0]}
	var long := "Whenever one or more creatures you control deal combat damage to a player, {T}: Add {W}{U}{B}{R}{G}{C}. You may pay {2}{W/U}{G/P}{X}. If you do, draw that many cards, then each opponent who lost life this turn sacrifices a permanent of their choice and you create a Treasure token for each of them. "
	var stack := range(6).map(func(i): return {text = long if i == 0 else str(field[i % field.size()].name), seat = i % 4, h = field[i % field.size()].h, targets = [1, field[0].h], spell = false})
	var looks := {
		"order": {prompt = {kind = "choice", text = "Choose order of cards to put into the library\n(first = Closest to bottom)", min = 3, max = 3, ordered = true, options = cards.slice(0, 3)}},
		"many_cards": {prompt = {kind = "choice", text = "Search your library for up to two cards", min = 0, max = 2, ordered = false, options = range(30).map(func(i): return cards[i % 8])}},
		"types": {prompt = {kind = "choice", text = "Choose a creature type", min = 1, max = 1, ordered = false, options = range(200).map(func(i): return {label = "Type %d" % i})}},
		"modes": {prompt = {kind = "choice", text = "%s (12) - Choose two" % field[0].name, min = 2, max = 2, ordered = false, options = [{label = long}, {label = "Destroy target artifact."}, {label = "{T}: Add {G}{G}."}, {label = "Draw a card."}]}},
		"players": {prompt = {kind = "choice", text = "Choose an opponent", min = 1, max = 1, ordered = false, options = [1, 2, 3].map(func(i): return {label = "x", seat = i})}},
		"on_table": {prompt = {kind = "choice", text = "Choose up to 2 permanents to sacrifice", min = 0, max = 2, ordered = false, options = field.slice(0, 3).map(func(c): return {label = c.name, h = c.h})}},
		"yes_no": {prompt = {kind = "choice", text = "%s (12): Pay {2} to draw a card?" % field[0].name, min = 1, max = 1, ordered = false, options = [{label = "Yes"}, {label = "No"}]}},
		"number": {prompt = {kind = "text", text = "How much life do you want to pay for %s?" % field[1].name, initial = "0", numeric = true}},
		"text": {prompt = {kind = "text", text = "Name a card", initial = "", numeric = false}},
		"library": {prompt = {kind = "SelectCardsFromList", text = "Select a card to put into your hand", ok = "OK", cancel = "", pick = [], targets = [], chosen = [], can = [], items = [], more = [{h = "x1", label = "Hidden card", on = false}, {h = "x2", label = "Forest", tip = "Basic Land - Forest\n{T}: Add {G}.", on = true}]}},
		"library_pictures": {prompt = {kind = "SelectCardsFromList", text = "Select a card to put into your hand", ok = "OK", cancel = "", pick = [], targets = [], chosen = [], can = [], items = [], more = range(9).map(func(i): return {h = "y%d" % i, label = seen[i % 8].name, img = seen[i % 8].img, on = i == 2})}},
		"paused": {active = 1, paused = true, prompt = {kind = "wait"}},
		"counter": {stack = stack, active = 2, prompt = {kind = "SelectTargets", text = "Counterspell (9) - Counter target spell.\n\nSelect target spell", ok = "", cancel = "Cancel", pick = [], targets = [], chosen = [], can = [], more = [], items = range(3).map(func(i): return {item = i, label = str(stack[i].text), on = false})}},
		"respond": {stack = stack, active = 2, prompt = {kind = "PassPriority", text = "", ok = "OK", cancel = "End Turn", can = []}},
		"friend_waits": {active = 2, waiting = [2], prompt = {kind = "wait"}, friend = true, log = ["Sam: hello there"], said = [{name = "Sam", text = "hello there", place = 2}]},
		"friend_gone": {active = 2, waiting = [2], prompt = {kind = "wait"}, friend = true, gone = true},
		"poisoned": {active = 0, prompt = {kind = "PassPriority", text = "", ok = "OK", cancel = "End Turn", can = []}, hurt = true},
		"won": {over = true, winner = "Tester", prompt = {kind = "wait"}},
		"lost": {over = true, winner = str(Forge.state.players[2].name), prompt = {kind = "wait"}},
		"out": {out = true, active = 1, prompt = {kind = "wait"}},
		"crashed": {crashed = true, saved = true, prompt = {kind = "wait"}},
	}
	var before: Dictionary = Forge.state.duplicate(true)
	for q in before.players: q.lost = false
	Forge.state.prompt = {id = 1, kind = "wait"}
	_hud.reset()
	_hud.feed.open = false
	_hud.show_state({})
	await _sides(field)
	Forge.state = before.duplicate(true)
	_hud.reset()
	_hud.feed.open = false
	var n := 9000
	for name in looks:
		n += 1
		var s := before.duplicate(true)
		s.erase("winner")
		s.merge(base.duplicate(true), true)
		var l: Dictionary = looks[name]
		s.merge(l, true)
		s.prompt.id = n
		if l.has("friend"):
			s.players[2].merge({human = true, connected = not l.has("gone"), name = "Sam"}, true)
			s.players[0].human = true
		if l.has("hurt"):
			s.players[1].merge({damage = [18, 0, 0, 0], counters = {POISON = 8, ENERGY = 12, RADIATION = 3}, tax = [4], mana = "RRG"}, true)
			s.players[0].merge({life = 7, damage = [0, 14, 5, 0], counters = {POISON = 9, EXPERIENCE = 4}, tax = [2, 6], mana = "WWWWWUBRGC"}, true)
		if l.has("out"): s.players[0].lost = true
		Forge.state = s
		_t += 1
		_since = _t - 1
		_hud.end.forget()
		_hud.show_state({log = l.get("log", []), said = l.get("said", [])})
		if name == "poisoned": _hud._show_details(0)
		if name == "on_table": _hud.on_card(field[1].h)
		await get_tree().create_timer(0.9).timeout
		check()
		await _shoot("look_" + name)
		_hud._show_details(-1)
	Forge.state = before
	Forge.state.prompt = {id = 1, kind = "wait"}
	_hud.reset()
	_hud.show_state({})
	var last: Dictionary = field[1].duplicate()
	for sides in [false, true]:
		_hud.show_large("")
		if sides: Forge.cards[last.h] = last.merged({img2 = field[0].img, counters = "P1P1 x3, LOYALTY x2", dmg = 2}, true)
		_hud.show_large(last.h)
		await get_tree().create_timer(0.6).timeout
		if not _hud.large.visible: _problem("the large card does not open")
		await _shoot("look_large" + ("_both" if sides else ""))
	_hud.show_large("")
	_hud.show_pile(1, "graveyard")
	await get_tree().create_timer(0.6).timeout
	await _shoot("look_pile")
	_hud._choice.close_look()
	for page in ["menu", "help", "concede"]:
		_hud.sheet.open(page)
		await get_tree().create_timer(0.3).timeout
		check()
		await _shoot("look_sheet_" + page)

var checked_reader := false
var checked_hand := false
func _physics_process(_delta: float) -> void:
	if full_match or not OS.has_environment("ATELIER_VERIFY") or Forge.state.is_empty(): return
	if not checked_hand and _t>1:
		checked_hand = true
		_hud.show_pile(0,"hand")
		await _shoot("hand",0.3)
		if _hud._choice.looking: _hud._choice.close_look()
		_hud.sheet.open("view")
		await _shoot("view",0.25)
		_hud.sheet.close()
	if not checked_reader and _hud.reader.visible and _hud.reader.shown.get("kind")=="cast":
		checked_reader = true
		_hud.reader.pin(true)
		var serial = _hud.reader.shown.get("event")
		await _shoot("capture",0.65)
		_hud.reader._mode.pressed.emit()
		await _shoot("rules",0.3)
		if _hud.reader.shown.get("event")!=serial: _problem("Pinned card replaced","")
		_key(KEY_ESCAPE)
		_key(KEY_I)
		await _shoot("reopen",0.4)
		_key(KEY_ESCAPE)
		_key(KEY_F2)
		await _shoot("focus",0.55)
		_key(KEY_HOME)
		await _shoot("all_seats",0.6)
		_key(KEY_F2)
		_hud.show_pile(0,"battlefield")
		await _shoot("field",0.4)
		if _hud._choice.looking: _hud._choice.close_look()
