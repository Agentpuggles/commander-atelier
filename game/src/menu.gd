class_name Menu
extends CanvasLayer
## The menu in front of the room: go on, play alone, play with friends (lobby.gd), decks, settings.

var update_ready := false

signal start(wanted: Dictionary)
signal back
signal setting(name: String, value)
signal lead(show: bool)            ## whether your commander stands on the table behind the menu
signal joined                      ## a friend sat down

const DeckList = preload("res://src/lobby_decks.gd")
const DeckView = preload("res://src/deck_view.gd")
const Friends = preload("res://src/lobby.gd")
const LEVELS := ["Cautious", "Default", "Reckless", "Hard", "Hardest"]
const LEVEL_NAMES := ["Cautious", "Normal", "Reckless", "Hard", "Hardest"]
const SPEEDS := [["Slow", 1500], ["Normal", 700], ["Quick", 300], ["At once", 0]]
const NAMES := ["Rowan", "Sage", "Iris", "Bram", "Juniper", "Odette", "Silas", "Wren", "Caspian", "Maeve", "Thorne", "Isolde", "Felix", "Hazel", "Lucan", "Nyx"]
const GO := Color(0.13, 0.36, 0.2)
const NO := Color(0.38, 0.13, 0.13)
const LEFT := 396.0                ## where the pages begin, right of the main menu
const WIDEST := 1240.0

var friends: Friends
var options := {}
var _root := Control.new()
var _nav := VBoxContainer.new()
var _items := {}
var _pages := {}
var _now := ""
var _status := UI.label("", 16, UI.DIM)
var _ready_now := false
var _playing := false
var _fade: Tween
# Play alone
var _you := LineEdit.new()
var _speed: OptionButton
var _deck_button: Button
var _deck := "random"
var _deck_view: DeckView
var _ai: Array = []                ## {name, level, button, deck}
var _go_button: Button
var _said := UI.label("", 17, UI.DIM)
# Decks
var _list
var _list_view: DeckView
var _paste: TextEdit
var _paste_name: LineEdit
var _paste_lead: LineEdit
var _paste_said: Label
# Home
var _home := PanelContainer.new()
var _home_art: Control
var _home_play: Button
# Over everything
var _over := ColorRect.new()
var _over_box := PanelContainer.new()
var _picker
var _picked := Callable()
var _over_after := Callable()


func _ready() -> void:
	_root.theme = UI.theme()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	_root.add_child(_shade())
	_make_nav()
	_make_home()
	_alone_page()
	friends = Friends.new(self)
	add_child(friends)
	_decks_page()
	_make_over()
	_root.move_child(_over, -1)
	_root.resized.connect(_fit)
	_fit()
	open("")
	wait("Starting Forge. This takes a few seconds…")
	Forge.left.connect(func(why):
		open("friends")
		tell("You left the table", why))


## Dark on the left for the menu, clear on the right where the room is.
func _shade() -> TextureRect:
	var g := GradientTexture2D.new()
	g.gradient = Gradient.new()
	g.gradient.set_color(0, Color(0.01, 0.01, 0.03, 0.9))
	g.gradient.set_color(1, Color(0.01, 0.01, 0.03, 0.12))
	g.gradient.add_point(0.32, Color(0.01, 0.01, 0.03, 0.55))
	var r := TextureRect.new()
	r.texture = g
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	return r


# ---- The main menu on the left ----

func _make_nav() -> void:
	_nav.position = Vector2(48, 44)
	_nav.custom_minimum_size.x = 316
	_nav.add_theme_constant_override("separation", 6)
	_root.add_child(_nav)
	for word in [["COMMANDER", 19, UI.TEXT, "strong", 0.52], ["ATELIER", 58, UI.GOLD, "display", 0.08]]:
		var l := UI.label(word[0], word[1], word[2])
		l.add_theme_font_override("font", UI.spaced(word[4], word[3], word[1], false))
		l.add_theme_constant_override("outline_size", 10)
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
		_nav.add_child(l)
	var line := ColorRect.new()
	line.color = Color(UI.GOLD, 0.5)
	line.custom_minimum_size = Vector2(0, 2)
	(_nav.get_child(1) as Label).add_theme_constant_override("line_spacing", -8)
	_nav.add_theme_constant_override("separation", 5)
	_nav.add_child(line)
	_nav.add_child(_space(12))
	_item("back", "Back to the game", func(): back.emit())
	_item("resume", "Continue last game", _resume)
	_item("seat", "Back to your friend's table", func(): friends.sit_down_again())
	_item("alone", "Play alone", func(): open("alone"))
	_item("friends", "Play with friends", func(): open("friends"))
	_item("decks", "Decks", func(): open("decks"))
	_item("settings", "Settings", func(): open("settings"))
	_item("quit", "Quit", _quit)
	var updater := preload("res://src/updater.gd").new()
	add_child(updater)
	updater.setup(self, _nav)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size.x = 316
	_status.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_status.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_status.offset_left = 50
	_status.offset_top = -84
	_status.offset_bottom = -84
	_root.add_child(_status)
	var small := UI.label("Unofficial fan project. Rules and opponents: Forge.\nMagic: The Gathering belongs to Wizards of the Coast.", 12, Color(1, 1, 1, 0.45))
	small.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	small.offset_left = 50
	small.offset_top = -56
	_root.add_child(small)


func _item(name: String, text: String, does: Callable) -> void:
	var b := UI.button(text, does)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size.y = 52
	b.add_theme_font_size_override("font_size", 22)
	_items[name] = b
	_nav.add_child(b)
	_mark(name, false)


func _mark(name: String, on: bool) -> void:
	var b: Button = _items[name]
	var special := name in ["back", "resume", "seat"]
	var plain := UI.box(Color(UI.GOLD, 0.2) if on else Color(0.10, 0.27, 0.17, 0.92) if special else Color(0.05, 0.06, 0.11, 0.35), Color.TRANSPARENT, 6, 11)
	plain.content_margin_left = 18
	plain.border_color = UI.GOLD if on or special else Color(UI.GOLD, 0.25)
	plain.border_width_left = 4 if on or special else 2
	var lit := plain.duplicate()
	lit.bg_color = Color(0.15, 0.38, 0.23, 0.95) if special else Color(UI.GOLD, 0.28)
	lit.border_color = UI.GOLD
	b.add_theme_stylebox_override("normal", plain)
	b.add_theme_stylebox_override("hover", lit)
	b.add_theme_stylebox_override("pressed", lit)


func open(name: String) -> void:
	if name == "friends":
		name = friends.where()
	_now = name
	for k in _pages:
		_pages[k].visible = k == name
	for k in ["alone", "friends", "decks", "settings"]:
		_mark(k, k == name or k == "friends" and name in Friends.PAGES)
	if _pages.has(name):
		if _fade:
			_fade.kill()
		_pages[name].modulate.a = 0.0
		_fade = create_tween()
		_fade.tween_property(_pages[name], "modulate:a", 1.0, 0.16)
	if name == "decks":
		_list.offer(Forge.decks, _deck, false)
		_show_listed()
	else: _list.rest()
	if name in ["", "alone", "decks", "host"]: Forge.want_covers()
	_home.visible = name == ""
	lead.emit(name == "")
	friends.opened(name)


func shown() -> String:
	return _now


func _resume() -> void:
	if not (Forge.hello.get("saved", {}) as Dictionary).get("friends", []).is_empty():
		friends.open_saved()
	else:
		start.emit({saved = true, pace = pace()})


func _quit() -> void:
	var out := func():
		get_tree().root.propagate_notification(NOTIFICATION_WM_CLOSE_REQUEST)
	if Forge.hosting and friends.somebody():
		sure("Your friends are at your table", "If you quit, the game stops for them too. It stays saved.", "Quit", out)
	else:
		out.call()


# ---- Building blocks, also for lobby.gd ----

## A page beside the main menu. It scrolls when the window is too low for it.
func page(name: String, title: String, about := "") -> VBoxContainer:
	var p := PanelContainer.new()
	p.anchor_bottom = 1
	p.offset_left = LEFT
	p.offset_top = 40
	p.offset_bottom = -40
	var look := UI.box(Color(0.03, 0.035, 0.07, 0.86), Color(UI.GOLD, 0.35), 14, 22)
	p.add_theme_stylebox_override("panel", look)
	_root.add_child(p)
	var whole := VBoxContainer.new()
	whole.add_theme_constant_override("separation", 14)
	p.add_child(whole)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	whole.add_child(scroll)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 13)
	scroll.add_child(v)
	var head := UI.title(title, 34)
	head.name = "Title"
	v.add_child(head)
	if about != "":
		v.add_child(words(about))
	_pages[name] = p
	p.visible = false
	v.set_meta("whole", whole)
	return v


## The buttons of a page. They stay in sight when the rest scrolls.
func foot(of: VBoxContainer, items: Array) -> void:
	row(of.get_meta("whole"), items, 16)


func _fit() -> void:
	_home.offset_right = -Lead.room(_root.size.y, maxi(1, leaders().size())) - 40
	for p: Control in _pages.values():
		p.offset_right = minf(_root.size.x - 36, LEFT + WIDEST)


func words(text: String, size := 17, color := UI.DIM) -> Label:
	var l := UI.label(text, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func row(into: Container, items: Array, gap := 10) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", gap)
	for i in items:
		h.add_child(i)
	into.add_child(h)
	return h


func _space(high := 0.0) -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = high
	if high == 0:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c


func big(text: String, does: Callable, color = GO) -> Button:
	var b := UI.button(text, does, color)
	b.add_theme_font_size_override("font_size", 23)
	b.custom_minimum_size = Vector2(220, 54)
	return b


func field(hint: String, most: int, text := "") -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = hint
	e.max_length = most
	e.text = text
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return e


func choice(of: Array, now: int, does := Callable()) -> OptionButton:
	var o := OptionButton.new()
	o.focus_mode = Control.FOCUS_NONE
	for x in of:
		o.add_item(x)
	o.selected = now
	if does.is_valid():
		o.item_selected.connect(does)
	return o


## A button that shows the chosen deck and opens the list.
func deck_button(does: Callable, high := 44.0) -> Button:
	var b := UI.button("Random deck", does)
	b.clip_text = true
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size.y = high
	b.tooltip_text = "Choose a deck"
	b.add_theme_font_override("font", UI.font("display"))
	b.add_theme_font_size_override("font_size", 17 if high < 60 else 21)
	b.add_theme_constant_override("outline_size", 6)
	b.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	for s in [["normal", Color(UI.GOLD, 0.35)], ["hover", UI.GOLD], ["pressed", UI.GOLD]]:
		var look := UI.box(Color.TRANSPARENT if s[0] == "normal" else Color(UI.GOLD, 0.10), s[1], 9, 10)
		look.content_margin_left = 14
		b.add_theme_stylebox_override(s[0], look)
	var under := Panel.new()
	under.add_theme_stylebox_override("panel", UI.box(Color(0.085, 0.095, 0.16), Color.TRANSPARENT, 9, 0))
	var art := DeckArt.painting(1)
	for x: Control in [under, art]:
		x.set_anchors_preset(Control.PRESET_FULL_RECT)
		x.show_behind_parent = true
		x.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(x)
	b.set_meta("art", art)
	return b


func show_deck(b: Button, all: Array, id: String) -> void:
	b.text = DeckList.name_of(all, id)
	b.tooltip_text = b.text + "\nPress to choose another deck."
	DeckArt.paint(b.get_meta("art"), id)


# ---- Over the menu: choosing a deck, being asked "are you sure?" ----

func _make_over() -> void:
	_over.color = Color(0, 0, 0, 0.6)
	_over.set_anchors_preset(Control.PRESET_FULL_RECT)
	_over.visible = false
	_root.add_child(_over)
	var middle := CenterContainer.new()
	middle.set_anchors_preset(Control.PRESET_FULL_RECT)
	middle.add_child(_over_box)
	_over.add_child(middle)
	_over_box.add_theme_stylebox_override("panel", UI.box(Color(0.045, 0.055, 0.105), Color(UI.GOLD, 0.6), 12, 22))


func _show_over(v: Control) -> void:
	UI.empty(_over_box)
	_over_box.add_child(v)
	_over.visible = true


func shut() -> void:
	_over.visible = false


func pick_deck(title: String, all: Array, now: String, then: Callable) -> void:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	var room := _root.size
	v.custom_minimum_size.x = clampf(room.x - 260, 760, 1240)
	v.add_child(UI.title(title, 28))
	var list := DeckList.new(clampf(room.y - 330, 300, 620))
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var view := DeckView.new(clampf(room.y - 560, 200, 340))
	view.custom_minimum_size.x = 330
	view.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var see := func(id: String): view.show_deck(DeckArt.find(id, all))
	list.chosen.connect(see)
	Forge.covered.connect(func(): if is_instance_valid(list): see.call(list.id), CONNECT_REFERENCE_COUNTED)
	var take := func(id: String):
		shut()
		then.call(id)
	list.taken.connect(take)
	var both := row(v, [list, view], 24)
	both.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row(v, [UI.button("Take this deck", func(): take.call(list.id), GO), UI.button("Cancel", shut)])
	_show_over(v)
	list.offer(all, now)
	see.call(now)
	list.search()


func _message(title: String, text: String) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	v.add_child(UI.title(title, 28))
	var l := words(text, 18, UI.TEXT)
	l.custom_minimum_size.x = 560 if text.length() < 300 else 800
	v.add_child(l)
	return v


func sure(title: String, text: String, yes: String, does: Callable) -> void:
	var v := _message(title, text)
	row(v, [UI.button(yes, func(): shut(); does.call(), NO), UI.button("Cancel", shut)])
	_show_over(v)


func tell(title: String, text: String) -> void:
	var v := _message(title, text)
	row(v, [UI.button("OK", shut, GO)])
	_show_over(v)


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event.pressed and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		if _over.visible:
			shut()
		elif _now != "":
			open("")
		elif _playing:
			back.emit()


# ---- Play alone ----

func _alone_page() -> void:
	var v := page("alone", "Play alone")
	var both := row(v, [], 26)
	both.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var mine := VBoxContainer.new()
	mine.custom_minimum_size.x = 372
	mine.add_theme_constant_override("separation", 9)
	both.add_child(mine)
	_you.max_length = 14
	_you.placeholder_text = "Your name"
	mine.add_child(_place_head("YOU", 0))
	mine.add_child(_you)
	_deck_view = DeckView.new(262)
	mine.add_child(_deck_view)
	_deck_button = UI.button("Choose a deck", func(): pick_deck("Your deck", Forge.decks, _deck, func(id): use_deck(id)))
	mine.add_child(_deck_button)
	var others := VBoxContainer.new()
	others.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	others.add_theme_constant_override("separation", 12)
	both.add_child(others)
	var was = Forge.kept("computers", [])
	for i in 3:
		var place := PanelContainer.new()
		var look := UI.box(Color(0.05, 0.06, 0.11, 0.92), Color(Table.SEATS[i + 1].color, 0.75), 10, 12)
		look.border_width_left = 5
		place.add_theme_stylebox_override("panel", look)
		var slot := VBoxContainer.new()
		slot.add_theme_constant_override("separation", 7)
		slot.add_child(_place_head(["ON YOUR LEFT", "ACROSS", "ON YOUR RIGHT"][i], i + 1))
		slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot.alignment = BoxContainer.ALIGNMENT_CENTER
		var thumb := DeckArt.painting(2)
		thumb.custom_minimum_size = Vector2(212, 140)
		var under := PanelContainer.new()
		under.add_theme_stylebox_override("panel", UI.box(Color(0.085, 0.095, 0.16), Color.TRANSPARENT, 9, 0))
		under.add_child(thumb)
		row(place, [under, slot], 16)
		others.add_child(place)
		_ai.append(computer(slot, i, was[i] if was is Array and i < was.size() and was[i] is Dictionary else {}, thumb))
	_speed = choice(SPEEDS.map(func(s): return s[0]), 1, func(i): setting.emit("pace", SPEEDS[i][1]))
	row(others, [UI.label("Speed of the computer players", 17, UI.DIM), _speed, _space(), UI.button("New names", _shuffle), UI.button("Everything random", _all_random)])
	_go_button = big("Start game", _go)
	_said.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_said.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot(v, [_go_button, _said])


func _place_head(text: String, seat: int) -> Label:
	var l := UI.label(text, 13, (Table.SEATS[seat].color as Color).lerp(Color.WHITE, 0.35))
	l.add_theme_font_override("font", UI.spaced(0.16, "strong", 13, false))
	return l


## The controls for one computer player. Also used by the host's page.
func computer(into: VBoxContainer, i: int, was: Dictionary, thumb: TextureRect = null) -> Dictionary:
	var a := {deck = str(was.get("deck", "random")), name = field("Name", 14, str(was.get("name", NAMES[i]))), level = choice(LEVEL_NAMES, maxi(0, LEVELS.find(was.get("level", "Default"))))}
	a.button = deck_button(func(): pick_deck("Deck for " + (a.name.text if a.name.text != "" else "the computer"), Forge.decks, a.deck, func(id): a.deck = id; show_deck(a.button, Forge.decks, id)))
	if thumb: # the painting stands beside it
		a.button.get_meta("art").queue_free()
		a.button.set_meta("art", thumb)
	a.level.tooltip_text = "Forge AI profile. Reckless attacks aggressively. Cautious prefers safer trades."
	a.level.fit_to_longest_item = false
	a.level.custom_minimum_size.x = 121
	row(into, [a.name, a.level])
	into.add_child(a.button)
	return a


static func of_computer(a: Dictionary) -> Dictionary:
	return {deck = a.deck, level = LEVELS[a.level.selected], name = a.name.text.strip_edges()}


## Your deck, here and as a host.
func use_deck(id: String) -> void:
	_deck = id
	Forge.keep("deck", id)
	_show_yours()
	friends.show_deck()


## Your deck on the page and on the table behind the menu.
func _show_yours() -> void:
	var d := DeckArt.find(_deck)
	_deck_view.show_deck(d)
	_deck_button.text = "Choose a deck" if d.is_empty() else "Choose another deck"
	UI.empty(_home_art)
	var title := UI.title("Random deck" if d.is_empty() else str(d.commander), 30, UI.TEXT)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.custom_minimum_size.x = 370
	title.add_theme_constant_override("outline_size", 8)
	title.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	_home_art.add_child(title)
	var below := row(_home_art, [], 10)
	if d.has("colors"): below.add_child(DeckArt.pips(str(d.colors), 21))
	below.add_child(UI.label("A surprise from the whole shelf" if d.is_empty() else DeckArt.nice(str(d.name)), 16, Color(0.85, 0.82, 0.78)))
	lead.emit(_now == "")
	_fit()


## The pictures of your commanders, for the card on the table.
func leaders() -> Array:
	return Forge.covers.get(_deck, [])


func _make_home() -> void:
	_home.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_home.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_home.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_home.offset_right = -52
	_home.offset_bottom = -44
	_home.add_theme_stylebox_override("panel", UI.box(Color(0.025, 0.03, 0.06, 0.66), Color(UI.GOLD, 0.22), 14, 20))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	_home.add_child(v)
	var head := UI.label("YOUR DECK", 13, UI.GOLD)
	head.add_theme_font_override("font", UI.spaced(0.2, "strong", 13, false))
	v.add_child(head)
	_home_art = VBoxContainer.new()
	v.add_child(_home_art)
	v.add_child(_space(4))
	_home_play = UI.button("Start a game", func(): _go(), GO)
	_home_play.tooltip_text = "Against the same three computer players as last time"
	var other := UI.button("Another deck", func(): pick_deck("Your deck", Forge.decks, _deck, func(id): use_deck(id)))
	for b in [_home_play, other]: b.custom_minimum_size.y = 46
	row(v, [_home_play, other])
	_root.add_child(_home)
	Forge.covered.connect(func():
		_show_yours()
		for a in _ai: show_deck(a.button, Forge.decks, a.deck)
		friends.fill()
		if _now == "decks": _show_listed())


func deck() -> String:
	return _deck


func pace() -> int:
	return SPEEDS[_speed.selected][1]


func _shuffle() -> void:
	var n := NAMES.duplicate()
	n.shuffle()
	for i in 3: _ai[i].name.text = n[i]


func _all_random() -> void:
	use_deck("random")
	for a in _ai:
		a.deck = "random"
		show_deck(a.button, Forge.decks, "random")
	_shuffle()


func wanted() -> Dictionary:
	var you := _you.text.strip_edges()
	return {deck = _deck, name = you if you != "" else "You", pace = pace(), ai = _ai.map(of_computer)}


func _go() -> void:
	Forge.keep("computers", _ai.map(of_computer))
	Forge.keep("name", _you.text.strip_edges())
	if _playing:
		sure("Start a new game?", "The game you are playing ends.", "Start a new game", func(): start.emit(wanted()))
	else:
		start.emit(wanted())


# ---- What Forge says ----

## Called once Forge is there, and again when the menu opens.
func fill(playing: bool) -> void:
	_playing = playing
	_ready_now = Forge.hello.get("ok", false)
	var saved: Dictionary = Forge.hello.get("saved", {})
	_items.back.visible = playing
	_items.resume.visible = not playing and not saved.is_empty() and not Forge.at_table()
	if not saved.is_empty():
		var with: Array = saved.get("friends", [])
		_items.resume.text = "Continue last game" if with.is_empty() else "Continue with friends"
		_items.resume.tooltip_text = "Turn %d, with %s%s" % [int(saved.get("turn", 0)), saved.get("deck", "your deck"), "" if with.is_empty() else ", and " + ", ".join(with)]
	_items.seat.visible = not playing and not Forge.guest and not Forge.old_seat().is_empty()
	if not has_meta("filled") and _ready_now:
		set_meta("filled", true)
		_first_fill(Forge.hello.get("last", {}))
	for a in _ai: show_deck(a.button, Forge.decks, a.deck)
	_show_yours()
	if visible and _now == "" and _ready_now: Forge.want_covers()
	friends.fill()
	if _ready_now:
		wait("")


## What you chose last time.
func _first_fill(last: Dictionary) -> void:
	_deck = str(Forge.kept("deck", last.get("deck", "random")))
	_you.text = str(Forge.kept("name", ""))
	for i in SPEEDS.size():
		if int(last.get("pace", 700)) == SPEEDS[i][1]: _speed.selected = i
	var was: Array = last.get("ai", []) if last.get("ai") is Array else []
	if not Forge.kept("computers", []) is Array or Forge.kept("computers", []).is_empty():
		for i in mini(3, was.size()):
			_ai[i].deck = str(was[i].get("deck", "random"))
			_ai[i].level.selected = maxi(0, LEVELS.find(was[i].get("level", "Default")))
			if str(was[i].get("name", "")) != "": _ai[i].name.text = was[i].name
	var known := Forge.decks.map(func(d): return d.id)
	for a in _ai:
		if not a.deck in known: a.deck = "random"
	if not _deck in known: _deck = "random"


func wait(text: String) -> void:
	_said.text = text
	_said.add_theme_color_override("font_color", UI.DIM)
	_status.text = text if text != "" else "%d decks are ready." % Forge.decks.size()
	_status.add_theme_color_override("font_color", UI.DIM)
	var no := text != "" or not _ready_now
	_go_button.disabled = no
	_home_play.disabled = no
	_items.resume.disabled = no
	friends.busy(no)


func trouble(text: String) -> void:
	for l in [_status, _said]:
		l.text = text
		l.add_theme_color_override("font_color", UI.BAD)


# ---- Decks ----

func _decks_page() -> void:
	var v := page("decks", "Decks")
	var both := row(v, [], 26)
	both.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list = DeckList.new(380)
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	both.add_child(_list)
	_list_view = DeckView.new(330)
	_list_view.custom_minimum_size.x = 350
	both.add_child(_list_view)
	_list.chosen.connect(func(_id): _show_listed())
	_list.taken.connect(func(_id): _use_from_list())
	foot(v, [big("Play with this deck", _use_from_list), _space(), UI.button("Add your own deck…", _open_paste)])


func _show_listed() -> void:
	_list_view.show_deck(DeckArt.find(_list.id))


func _use_from_list() -> void:
	use_deck(_list.id)
	open("alone")


func _open_paste() -> void:
	var v := _message("Add your own deck", "On Moxfield open the deck, then More > Export > Copy plain text. Most other deck sites have a text export too. Paste the list here.")
	_paste = TextEdit.new()
	_paste.custom_minimum_size = Vector2(620, clampf(_root.size.y - 520, 160, 340))
	_paste.placeholder_text = "1 Sol Ring\n1 Arcane Signet\n…"
	v.add_child(_paste)
	_paste_name = field("Name of the deck (optional)", 60)
	v.add_child(_paste_name)
	_paste_lead = field("Commander, if the list does not say (two: A + B)", 120)
	v.add_child(_paste_lead)
	_paste_said = words("", 16)
	_paste_said.custom_minimum_size.x = 620
	v.add_child(_paste_said)
	row(v, [UI.button("Add deck", _add_deck, GO), UI.button("Paste", func(): _paste.text = DisplayServer.clipboard_get()), _space(), UI.button("Close", shut)])
	_show_over(v)


func _add_deck() -> void:
	var said := _paste_said
	var text := _paste.text
	said.add_theme_color_override("font_color", UI.DIM)
	said.text = "Reading the list…"
	var r := await Forge.ask_own("/v1/deck", {text = text, name = _paste_name.text, commander = _paste_lead.text})
	if not r.get("ok", false):
		if is_instance_valid(said):
			said.add_theme_color_override("font_color", UI.BAD)
			said.text = str(r.get("error", "Forge did not answer."))
		return
	Forge.decks = (await Forge.ask_own("/v1/decks")).get("decks", Forge.decks)
	use_deck(r.id)
	Forge.want_covers(true)
	if _now == "decks":
		_list.offer(Forge.decks, _deck, false)
		_show_listed()
	tell("Your deck is ready", "%s is added and chosen (%d cards). %s" % [r.name, int(r.cards), " ".join(PackedStringArray(r.get("notes", [])))])


# ---- Settings ----

func settings_page(sound: Control) -> void:
	var v := page("settings", "Settings")
	var full := CheckButton.new()
	full.text = "Full screen"
	full.focus_mode = Control.FOCUS_NONE
	full.toggled.connect(func(on): setting.emit("full", on))
	var quality := choice(["Low (weak computers)", "Normal", "High"], 1, func(i): setting.emit("quality", i))
	row(v, [full, UI.label("      Graphics"), quality])
	options = {full = full, quality = quality}
	v.add_child(HSeparator.new())
	sound.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(sound)
	v.add_child(HSeparator.new())
	v.add_child(words("Press H in a game for help and all keys. Esc opens the menu.", 16))
	_root.move_child(_over, -1)
	_fit()
