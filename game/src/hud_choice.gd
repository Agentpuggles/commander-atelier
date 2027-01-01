extends PanelContainer
## The panel in the middle, for what is not on the table: cards from a library, modes, numbers, orders, and looking through piles.
## What lies on the table is chosen there; then this stays closed and only keeps count.

const Words := preload("res://src/hud_words.gd")
const Tile := preload("res://src/hud_tile.gd")
const LOOKS := [["battlefield","Field"],["graveyard", "Graveyard"], ["exile", "Exile"], ["command", "Commanders"]]

var hud
var picked: Array[int] = []
var placed := false           ## has its size and place, so it can be seen
var looking := false          ## only looking through a pile
var on_table := false         ## everything asked for lies on the table
var _id := -1
var _key := ""
var _p := {}
var _tiles: Array = []
var _done: Button
var _grid: HFlowContainer
var _scroll: ScrollContainer
var _pile := [0, ""]
var _fits := 0
var _search: LineEdit
var _highlighted: CheckBox
var _count: Label
var _no_matches: Label


func _init(of) -> void:
	hud = of
	visible = false


func forget() -> void:
	visible = false
	looking = false
	on_table = false
	picked.clear()
	_id = -1
	_key = ""
	_p = {}


## Cards the open question wants that cannot be clicked on the table, and things on the stack.
static func hidden_things(p: Dictionary) -> Array:
	var out: Array = p.get("more", []) + p.get("items", [])
	var chosen: Array = p.get("chosen", [])
	var seen := {}
	for h in p.get("pick", []) + p.get("targets", []):
		if h is String and not seen.has(h) and not _in_view(h) and Forge.cards.has(h):
			seen[h] = true
			var c: Dictionary = Forge.cards[h]
			out.append({h = h, label = "%s (%s, %s)" % [c.name, "yours" if int(c.seat) == 0 else Words.name_of(int(c.seat)), c.zone], on = h in chosen})
	return out


static func _in_view(h) -> bool:
	var c: Dictionary = Forge.cards.get(h, {})
	var zone := str(c.get("zone", ""))
	return zone in ["battlefield", "command", "stack"] or zone == "hand" and int(c.seat) == 0


static func _all_in_view(p: Dictionary) -> bool:
	if p.get("ordered", false) or p.get("options", []).is_empty(): return false
	for o in p.options:
		if not (o.has("seat") or o.has("h") and _in_view(o.h)): return false
	return true


func show_prompt(p: Dictionary) -> void:
	var kind := str(p.get("kind", "wait"))
	var id := int(p.get("id", -1))
	var others := [] if kind in ["choice", "text", "wait", "PassPriority"] else hidden_things(p)
	var hands := [] if kind != "Confirm" else Forge.cards.values().filter(func(c): return c.zone == "hand" and int(c.seat) != 0)
	if not kind in ["choice", "text"] and others.is_empty() and hands.is_empty():
		on_table = false
		_id = id
		if looking:
			_look(false)
		else:
			visible = false
		return
	var key := "%d %s %s" % [id, JSON.stringify(others), hands.size()]
	if key == _key and not looking: return
	var new := id != _id or looking or _key == ""
	_key = key
	_id = id
	_p = p
	if new: picked.clear()
	looking = false
	on_table = kind == "choice" and _all_in_view(p)
	_build(p, kind, others, hands)
	if new:
		visible = not on_table and not (kind != "Confirm" and others.size() > 0 and _some_in_view(p))
	hud.show_picked()


## Some of it lies on the table: then the list waits behind a button.
static func _some_in_view(p: Dictionary) -> bool:
	for h in p.get("pick", []) + p.get("targets", []):
		if not h is String or _in_view(h): return true
	return false


func _start(title: String, sub := "", about := "") -> VBoxContainer:
	UI.empty(self)
	_tiles.clear()
	_done = null
	_grid = null
	_scroll = null
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	add_child(h)
	if about != "" and Forge.cards.get(about, {}).has("img"):
		var face := UI.face(Forge.cards[about].img, Vector2(136, 190))
		face.size_flags_vertical = SIZE_SHRINK_CENTER
		face.mouse_filter = MOUSE_FILTER_STOP
		face.mouse_entered.connect(func(): hud.show_large(about))
		face.mouse_exited.connect(func(): hud.show_large(""))
		h.add_child(face)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	h.add_child(v)
	var t := UI.rich(21, UI.TEXT, 440)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UI.write(t, title)
	v.add_child(t)
	UI.limit.call_deferred(t, 150.0)
	if sub != "":
		var s := UI.label(sub, 16, UI.GOLD)
		s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(s)
	return v


func _build(p: Dictionary, kind: String, others: Array, hands: Array) -> void:
	var raw := str(p.get("text", ""))
	var about := Words.about(raw)
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_theme_constant_override("separation", 10)
	var v: VBoxContainer
	if kind == "text":
		v = _start(title(raw), "Type a number." if p.get("numeric", false) else "", about)
		var line := LineEdit.new()
		line.text = str(p.get("initial", ""))
		line.alignment = HORIZONTAL_ALIGNMENT_CENTER
		line.add_theme_font_size_override("font_size", 22)
		line.text_submitted.connect(func(t): hud.act("text", {text = t}))
		if p.get("numeric", false):
			var row := HBoxContainer.new()
			row.alignment = BoxContainer.ALIGNMENT_CENTER
			line.custom_minimum_size.x = 120
			row.add_child(UI.button(" − ", func(): line.text = str(int(line.text) - 1)))
			row.add_child(line)
			row.add_child(UI.button(" + ", func(): line.text = str(int(line.text) + 1)))
			v.add_child(row)
		else:
			v.add_child(line)
		line.grab_focus.call_deferred()
		line.select_all.call_deferred()
		foot.add_child(UI.button("OK", func(): hud.act("text", {text = line.text}), Hud.GO))
	elif kind == "choice":
		var yes_no: bool = p.options.size() == 2 and int(p.max) == 1 and not p.options[0].has("h") and str(p.options[0].label).length() < 24 and str(p.options[1].label).length() < 24
		v = _start(title(raw), "" if yes_no else Words.how_many(p), about)
		if yes_no and int(p.min) == 1:
			for i in 2:
				var b := UI.button(str(p.options[i].label), func(): pick(i), [Hud.GO, Hud.NO][i] if str(p.options[1].label) in ["No", "Cancel"] else null)
				b.custom_minimum_size.x = 170
				foot.add_child(b)
		else:
			_options(v, p, about)
			if not single(p):
				_done = UI.button("", finish, Hud.GO)
				foot.add_child(_done)
			elif int(p.min) == 0:
				foot.add_child(UI.button("None of these", finish, Hud.NO))
	elif not hands.is_empty():
		v = _start(title(raw))
		_grid_for(v, hands.size())
		for c in hands: _card_tile(c, hands.size())
		foot.add_child(UI.button("I have seen them", func(): hud.act("ok"), Hud.GO))
	else:
		var q := Words.question(Forge.state, p)
		v = _start(q.text, "", q.about)
		_grid_for(v, others.size() if others.any(func(o): return Forge.cards.get(o.get("h", ""), {}).has("img") or o.has("img")) else 0)
		var wide := _wide(others)
		for o in others:
			var tile := _option_tile(o, others.size(), wide)
			tile.pressed.connect(func():
				if o.has("item"): hud.act("stack", {item = int(o.item)})
				else: hud.act("card", {card = o.h}))
			tile.chosen(1 if o.get("on", false) else 0, false)
		for b in hud.answers(q): foot.add_child(b)
	foot.add_child(UI.button("Look at the table", func(): visible = false; hud.refresh()))
	v.add_child(foot)
	_refresh()
	_fit()


static func title(raw: String) -> String:
	var out := []
	for l in Words.clean(raw).split("\n"):
		# "Tester activated Abrade - Choose a mode": the card is what matters.
		if l.contains(" activated ") and l.contains(" - Choose "): l = l.get_slice(" activated ", 1).replace(" - Choose ", ": choose ")
		if l == "Choose optional costs": l = "Pay more for an extra?"
		if l.begins_with("(first = ") and l.ends_with(")"): l = "The first one you click: %s." % l.trim_prefix("(first = ").trim_suffix(")").to_lower()
		out.append(l.replace("(first = lowest)", "The first one ends up lowest.").replace("(first = top)", "The first one ends up on top."))
	return "\n".join(out)


const COLORS := {white = "W", blue = "U", black = "B", red = "R", green = "G", colorless = "C"}


static func single(p: Dictionary) -> bool:
	return int(p.get("max", 0)) == 1


func _grid_for(v: VBoxContainer, cards: int, wide := 0.0) -> void:
	_grid = HFlowContainer.new()
	_grid.alignment = FlowContainer.ALIGNMENT_CENTER
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	var most: float = hud.root().size.x - 712
	var one := _card_size(cards).x + 18
	_grid.custom_minimum_size.x = wide if wide > 0 else clampf(cards * one, 440, minf(most, floorf(minf(most, 1080) / one) * one)) if cards > 0 else 620.0
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.custom_minimum_size.x = _grid.custom_minimum_size.x + 12
	_scroll.add_child(_grid)
	v.add_child(_scroll)


static func _card_size(n: int) -> Vector2:
	return Vector2(172, 240) if n <= 5 else Vector2(134, 187)


func _card_tile(c: Dictionary, n: int) -> Control:
	var tile := Tile.new("", "", 0)
	tile.words = str(c.name).to_lower()
	tile.with_card(str(c.get("img", "")), _card_size(n))
	tile.mouse_entered.connect(func(): hud.show_large(c.h) if c.has("h") else hud.large.want_picture(c.img))
	tile.mouse_exited.connect(func(): hud.show_large(""))
	_grid.add_child(tile)
	_tiles.append(tile)
	return tile


func _option_tile(o: Dictionary, n: int, wide := 300.0) -> Control:
	var c: Dictionary = Forge.cards.get(o.get("h", ""), {})
	if c.is_empty() and str(o.get("img", "")) != "": c = {name = o.label, img = o.img} # a card that is not on the table
	if c.has("img"):
		var card := _card_tile(c, n)
		card.words = str(o.label).to_lower()
		return card
	var label := Words.clean(str(o.label))
	if COLORS.has(label.to_lower()): label = "{%s}  %s" % [COLORS[label.to_lower()], label.capitalize()]
	var tile := Tile.new(label if label != "" else str(o.label), "", wide)
	var tip := str(o.get("tip", ""))
	if tip != "":
		tile.mouse_entered.connect(func(): hud.show_text(str(o.get("h", "")), label + "\n" + tip.replace("\\n", "\n")))
		tile.mouse_exited.connect(func(): hud.show_large(""))
	_grid.add_child(tile)
	_tiles.append(tile)
	return tile


## Room for one text: numbers are small, long texts get a row of their own.
static func _wide(list: Array) -> float:
	var longest := 0
	for o in list: longest = maxi(longest, Words.clean(str(o.label)).length())
	if list.size() > 3 and list.all(func(o): return str(o.label).is_valid_int() or str(o.label).begins_with("Other")): return 96.0
	return 200.0 if longest <= 20 else 300.0 if longest < 60 else 620.0


func _options(v: VBoxContainer, p: Dictionary, _about: String) -> void:
	var list: Array = p.options
	var faces: bool = list.any(func(o): return Forge.cards.get(o.get("h", ""), {}).has("img") or o.has("img"))
	var wide := _wide(list)
	if list.size() > 14:
		var find := LineEdit.new()
		find.placeholder_text = "Type to search among %d" % list.size()
		find.text_changed.connect(func(t):
			for tile in _tiles: tile.visible = t == "" or tile.words.contains(t.to_lower()))
		v.add_child(find)
		find.grab_focus.call_deferred()
	_grid_for(v, list.size() if faces else 0)
	for i in list.size():
		_option_tile(list[i], list.size(), wide if not faces else 172.0).pressed.connect(pick.bind(i))


## One option was clicked, here or on the table.
func pick(i: int) -> void:
	var p := Forge.prompt()
	if p.get("kind", "") != "choice" or i < 0 or i >= p.options.size(): return
	if single(p):
		hud.act("choice", {picks = str(i)})
		return
	if i in picked: picked.erase(i)
	elif picked.size() < int(p.max): picked.append(i)
	else: hud.say("That is one too many. Take one back first.")
	_refresh()
	hud.show_picked()


func pick_card(h: String) -> void:
	var list: Array = Forge.prompt().get("options", [])
	for i in list.size():
		if list[i].get("h", "") == h:
			pick(i)
			return
	hud.say("That one is not among the choices.")


func pick_seat(seat: int) -> void:
	var list: Array = Forge.prompt().get("options", [])
	for i in list.size():
		if int(list[i].get("seat", -1)) == seat:
			pick(i)
			return


## How the button that ends the choice reads. Empty while too few are chosen.
func done_name() -> String:
	var p := Forge.prompt()
	if p.get("kind", "") != "choice" or single(p) and int(p.min) == 1: return ""
	var n := picked.size()
	var all: int = p.options.size()
	if p.get("ordered", false) and all > 1 and int(p.min) == all: return "Keep this order" if n == 0 else "Done" if n == all else "Rest as shown"
	if n < int(p.min): return ""
	return "None" if n == 0 else "Done (%d)" % n


func finish() -> void:
	var p := Forge.prompt()
	if done_name() == "": return
	var picks := picked.duplicate()
	if p.get("ordered", false) and int(p.min) == p.options.size():
		for i in p.options.size(): if not i in picks: picks.append(i)
	hud.act("choice", {picks = ",".join(picks.map(func(i): return str(i)))})


func _refresh() -> void:
	var ordered: bool = _p.get("ordered", false)
	if _p.get("kind", "") == "choice":
		for i in _tiles.size(): _tiles[i].chosen(picked.find(i) + 1, ordered)
	if _done:
		var name := done_name()
		_done.disabled = name == ""
		var short := int(_p.min) - picked.size()
		_done.text = name if name != "" else "%d more to choose" % short


## As high as it needs to be, but clear of the plate above and your hand below.
func _fit() -> void:
	placed = false
	modulate.a = 0.0
	position = Vector2(-9999, 0) # not in the way of a click before it can be seen
	_fits += 1
	var mine := _fits
	await get_tree().process_frame
	await get_tree().process_frame
	if mine != _fits: return
	var room: Vector2 = hud.root().size
	var top: float = hud.plates[2].size.y + 16
	var bottom := room.y * 0.735
	if _scroll and is_instance_valid(_scroll):
		_scroll.custom_minimum_size.y = 0
		reset_size()
		var rest := get_combined_minimum_size().y
		_scroll.custom_minimum_size.y = minf(_grid.get_combined_minimum_size().y if _grid.size.y < 1 else _grid.size.y, bottom - top - rest) + 2
	reset_size()
	position = Vector2((room.x - size.x) / 2, clampf((top + bottom - size.y) / 2, top, maxf(top, bottom - size.y)))
	placed = true
	create_tween().tween_property(self, "modulate:a", 1.0, 0.12)


# ---- Looking through piles ----

func look(seat: int, zone: String) -> void:
	_pile = [seat, zone]
	_look(true)


func close_look() -> void:
	looking = false
	visible = false
	_key = ""
	hud.show_large("")
	show_prompt(Forge.prompt())
	hud.refresh()


func _filter_pile() -> void:
	var terms := Array(_search.text.to_lower().split(" ", false))
	var shown := 0
	for tile in _tiles:
		tile.visible = (not _highlighted.button_pressed or tile._usable) and terms.all(
			func(term): return tile.words.contains(term))
		if tile.visible: shown += 1
	_count.text = "%d of %d" % [shown, _tiles.size()]
	_no_matches.visible = shown == 0
	_scroll.scroll_vertical = 0


func _look(open: bool) -> void:
	var seat: int = _pile[0]
	var zone: String = _pile[1]
	if zone=="hand" and seat!=0: zone="battlefield"
	var list := Forge.cards.values().filter(func(c): return int(c.seat) == seat and c.zone == zone)
	list.sort_custom(func(a, b): return int(a.i) > int(b.i))
	var can: Array = Forge.prompt().get("can", []) + Forge.prompt().get("pick", []) + Forge.prompt().get("targets", [])
	for o in Forge.prompt().get("options",[]):
		if o.has("h"): can.append(o.h)
	if zone=="battlefield" and Forge.prompt().get("kind","wait") in ["Attack","Block","SelectEntitiesFromList"] and can.is_empty():
		for c in list: can.append(c.h)
	var key := JSON.stringify([_pile, list.map(func(c):
		return [c.h, c.name, c.get("type", ""), c.get("text", ""), c.get("tapped", false), c.h in can])])
	if not open and key == _key: return
	var keep := not open and looking and is_instance_valid(_search)
	var query := _search.text if keep else ""
	var caret := _search.caret_column if keep else 0
	var typing := keep and _search.is_editing()
	var only := keep and _highlighted.button_pressed
	_key = key
	looking = true
	var who := "Your" if seat == 0 else str(Forge.state.players[seat].name) + "'s"
	var v := _start("%s %s" % [who, {graveyard = "graveyard", exile = "cards in exile", command = "command zone", battlefield = "battlefield", hand = "hand"}[zone]], "" if list.is_empty() else "The top card comes first." if zone == "graveyard" else "")
	if zone=="battlefield" and hud.table and not hud.table.overflow[seat].is_empty():
		v.add_child(UI.label("• In overflow     ↷ Tapped     Highlighted cards are available now",15,UI.GOLD))
	var tabs := HBoxContainer.new()
	tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	var zones := LOOKS + [["hand", "Hand"]] if seat == 0 else LOOKS
	for l in zones:
		var n := Forge.cards.values().filter(func(c): return int(c.seat) == seat and c.zone == l[0]).size()
		tabs.add_child(UI.button("%s (%d)" % [l[1], n], func(): look(seat, l[0]), Color(0.36, 0.27, 0.12) if l[0] == zone else null))
	v.add_child(tabs)
	_search = null
	if not list.is_empty():
		var filters := HBoxContainer.new()
		_search = LineEdit.new()
		_search.placeholder_text = "Search name, type or rules"
		_search.clear_button_enabled = true
		_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_search.text = query
		_search.text_changed.connect(func(_value): _filter_pile())
		filters.add_child(_search)
		_count = UI.label("", 16, UI.GOLD)
		_count.custom_minimum_size.x = 86
		_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		filters.add_child(_count)
		_highlighted = CheckBox.new()
		_highlighted.text = "Highlighted only"
		_highlighted.button_pressed = only
		_highlighted.toggled.connect(func(_value): _filter_pile())
		filters.add_child(_highlighted)
		v.add_child(filters)
		if typing:
			_search.grab_focus()
			_search.edit()
			_search.caret_column = caret
	_grid_for(v, maxi(list.size(), 4))
	if list.is_empty(): _grid.add_child(UI.label("Nothing here.", 18, UI.DIM))
	if zone=="battlefield" and hud.table:
		var extras: Dictionary = hud.table.overflow[seat]
		list.sort_custom(func(a,b): return int(a.h in can)*2+int(extras.has(a.h)) > int(b.h in can)*2+int(extras.has(b.h)))
	for c in list:
		var tile := _card_tile(c, maxi(list.size(), 4))
		tile.words = ("%s %s %s" % [c.name, c.get("type", ""), c.get("text", "")]).to_lower()
		var info := UI.label("",14)
		info.mouse_filter = MOUSE_FILTER_IGNORE
		info.size_flags_vertical = Control.SIZE_SHRINK_END
		info.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		info.custom_minimum_size.x = _card_size(maxi(list.size(),4)).x
		info.add_theme_stylebox_override("normal",UI.box(Color("0a1122f6"),Color.TRANSPARENT,4,4))
		var prefix := "↷ " if c.get("tapped",false) else ""
		if zone=="battlefield" and hud.table.overflow[seat].has(c.h): prefix="• "+prefix
		info.text = prefix + str(c.name)
		tile.add_child(info)
		tile.usable(c.h in can)
		if c.h in can: tile.pressed.connect(func(): close_look(); hud.on_card(c.h))
		else: tile.pressed.connect(func():
			close_look()
			hud.reader.open_event({kind="inspect",seat=seat,card=c},true))
	if not list.is_empty():
		_no_matches = UI.label("No matches. Try fewer words or turn off the filter.", 16, UI.DIM)
		_no_matches.custom_minimum_size.y = _card_size(maxi(list.size(), 4)).y + 12
		_no_matches.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_grid.add_child(_no_matches)
		_filter_pile()
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	for i in Forge.state.players.size():
		if i != seat and zone!="hand": foot.add_child(UI.button(Words.name_of(i), func(): look(i, zone)))
	if zone=="battlefield":
		foot.add_child(UI.button("Focus mat",func(): close_look(); hud.table.focus(seat)))
	foot.add_child(UI.button("Close", close_look, Hud.GO))
	v.add_child(foot)
	visible = true
	_fit()
