extends VBoxContainer
## All decks as pictures, with a search and the five colours to narrow them down. Your own ones stand on top with a star.

signal chosen(id: String)
signal taken(id: String)        ## double click

const Tile := preload("res://src/deck_tile.gd")
const WISH := 214.0             ## how wide a tile wants to be
const GAP := 10

var id := "random"
var _all: Array = []
var _with_random := true
var _colors := ""
var _find := LineEdit.new()
var _scroll := ScrollContainer.new()
var _grid := GridContainer.new()
var _count := UI.label("", 15, UI.DIM)
var _tiles: Array = []
var _signs := {}


func _init(height := 400.0) -> void:
	add_theme_constant_override("separation", 10)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_find.placeholder_text = "Search for a commander or a deck"
	_find.clear_button_enabled = true
	_find.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_find.text_changed.connect(func(_t): _sift())
	_find.text_submitted.connect(func(_t): taken.emit(id))
	row.add_child(_find)
	for c in "WUBRG":
		var b := UI.button("", _toggle.bind(c))
		b.icon = UI.Symbols.sign(c)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.custom_minimum_size = Vector2(42, 42)
		b.tooltip_text = "Only decks with " + {W = "white", U = "blue", B = "black", R = "red", G = "green"}[c]
		_signs[c] = b
		row.add_child(b)
	add_child(row)
	_scroll.custom_minimum_size.y = height
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	_grid.add_theme_constant_override("h_separation", GAP)
	_grid.add_theme_constant_override("v_separation", GAP)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_grid)
	add_child(_scroll)
	add_child(_count)
	_scroll.resized.connect(_fit)
	_scroll.get_v_scroll_bar().value_changed.connect(func(_v): _look())
	Forge.covered.connect(_look)
	_dress()


func offer(all: Array, now: String, with_random := true) -> void:
	_all = all.filter(func(d): return d.get("own", false)) + all.filter(func(d): return not d.get("own", false))
	_with_random = with_random
	id = now
	_find.text = ""
	_colors = ""
	_dress()
	_fill()
	Forge.want_covers()


## Lets go of all pictures while a game is played.
func rest() -> void:
	UI.empty(_grid)
	_tiles.clear()


func search() -> void:
	_find.grab_focus()


func _toggle(c: String) -> void:
	_colors = _colors.replace(c, "") if c in _colors else _colors + c
	_dress()
	_sift()


func _dress() -> void:
	for c in _signs:
		var on: bool = c in _colors
		_signs[c].modulate = Color.WHITE if on or _colors == "" else Color(1, 1, 1, 0.5)
		UI.tint(_signs[c], Color(0.36, 0.27, 0.12) if on else Color(0.10, 0.115, 0.19), UI.GOLD if on else Color(UI.GOLD, 0.25))


func _fill() -> void:
	UI.empty(_grid)
	_tiles.clear()
	var wide := _wide()
	for d in ([{id = "random", name = "One of them all", commander = "Surprise me"}] if _with_random else []) + _all:
		var t := Tile.new(d, wide)
		t.pressed.connect(func(): _choose(t.id))
		t.taken.connect(func(): taken.emit(t.id))
		t.on = t.id == id
		_grid.add_child(t)
		_tiles.append(t)
	_sift()
	await get_tree().process_frame
	await get_tree().process_frame
	for t in _tiles:
		if is_instance_valid(t) and t.on and t.visible: _scroll.scroll_vertical = maxi(0, int(t.position.y - _scroll.size.y * 0.3))
	_look()


func _choose(which: String) -> void:
	id = which
	for t in _tiles: t.on = t.id == id
	chosen.emit(id)


func _sift() -> void:
	var words := Array(_find.text.to_lower().split(" ", false))
	var shown := 0
	for t in _tiles:
		if t.id == "random":
			t.visible = words.is_empty() and _colors == ""
			continue
		t.visible = words.all(func(w): return t.words.contains(w)) and Array(_colors.split("")).all(func(c): return c == "" or t.colors.contains(c))
		if t.visible: shown += 1
	_count.text = "%d decks" % shown if words.is_empty() and _colors == "" else "Nothing found. Try one word of the name, or fewer colours." if shown == 0 else "%d of %d decks" % [shown, _all.size()]
	_look.call_deferred()


func _columns() -> int:
	return maxi(1, int((_scroll.size.x - 12 + GAP) / (WISH + GAP)))


func _wide() -> float:
	return floorf((maxf(WISH, _scroll.size.x - 14) + GAP) / _columns() - GAP)


func _fit() -> void:
	_grid.columns = _columns()
	var wide := _wide()
	for t in _tiles: t.custom_minimum_size.x = wide
	_look.call_deferred()


## Fetches the paintings of the decks in sight, and of the next row.
func _look() -> void:
	if not is_visible_in_tree(): return
	var see := _scroll.get_global_rect().grow_individual(0, 60, 0, Tile.HIGH * 1.5)
	for t in _tiles:
		if t.visible and see.intersects(t.get_global_rect()): t.load_art()


## The commander for an id, or what stands for chance.
static func name_of(all: Array, id: String) -> String:
	for d in all:
		if d.id == id:
			return str(d.commander)
	return "Random deck"
