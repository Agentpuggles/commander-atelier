extends VBoxContainer
## A list of decks with a search field. Your own ones stand on top with a star.

signal chosen(id: String)
signal taken(id: String)        ## double click

var id := "random"
var _all: Array = []
var _with_random := true
var _find := LineEdit.new()
var _list := ItemList.new()
var _count := UI.label("", 15, UI.DIM)


func _init(height := 400.0) -> void:
	add_theme_constant_override("separation", 8)
	_find.placeholder_text = "Search for a commander or a deck"
	_find.clear_button_enabled = true
	_find.text_changed.connect(func(_t): _fill())
	add_child(_find)
	_list.custom_minimum_size.y = height
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.focus_mode = Control.FOCUS_NONE
	_list.item_selected.connect(func(i):
		id = _list.get_item_metadata(i)
		chosen.emit(id))
	_list.item_activated.connect(func(i): taken.emit(_list.get_item_metadata(i)))
	add_child(_list)
	add_child(_count)


func offer(all: Array, now: String, with_random := true) -> void:
	_all = all.filter(func(d): return d.get("own", false)) + all.filter(func(d): return not d.get("own", false))
	_with_random = with_random
	id = now
	_find.text = ""
	_fill()


func search() -> void:
	_find.grab_focus()


func _fill() -> void:
	_list.clear()
	var words := _find.text.to_lower().split(" ", false)
	if words.is_empty() and _with_random:
		_list.add_item("Random deck")
		_list.set_item_metadata(0, "random")
	var shown := 0
	for d in _all:
		var text := (str(d.name) + " " + str(d.commander)).to_lower()
		if Array(words).all(func(w): return text.contains(w)):
			var i := _list.add_item("%s%s   ·   %s" % ["★  " if d.get("own", false) else "", d.commander, d.name])
			_list.set_item_metadata(i, d.id)
			_list.set_item_tooltip(i, "%s\n%s" % [d.commander, d.name])
			if d.get("own", false):
				_list.set_item_custom_fg_color(i, UI.GOLD.lightened(0.25))
			shown += 1
	for i in _list.item_count:
		if _list.get_item_metadata(i) == id:
			_list.select(i)
			_list.ensure_current_is_visible.call_deferred()
	_count.text = "%d decks" % shown if words.is_empty() else "Nothing found. Try one word of the name." if shown == 0 else "%d of %d decks" % [shown, _all.size()]


## "Commander · Deck" for an id, or what stands for chance.
static func name_of(all: Array, id: String) -> String:
	for d in all:
		if d.id == id:
			return str(d.commander)
	return "Random deck"
