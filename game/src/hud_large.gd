extends VBoxContainer
## The card under the pointer, upright and easy to read, where it hides the least. Hold Alt (or Z) to see it really large.

const Words := preload("res://src/hud_words.gd")
const WAIT := 0.12

var hud
var _face := UI.face("", Vector2.ZERO)
var _back := UI.face("", Vector2.ZERO) ## the other side of a double-faced card
var _faces := HBoxContainer.new()
var _panel := PanelContainer.new()
var _text := UI.rich(16)
var _want := ""
var _say := ""
var _picture := ""
var _wait := 0.0
var _huge := false
var _size := Vector2.ZERO
var _around := []              ## where the panels were when it chose its place


func _init(of) -> void:
	hud = of
	visible = false
	mouse_filter = MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 6)
	_back.size_flags_vertical = SIZE_SHRINK_END
	for f in [_face, _back]: _faces.add_child(f)
	_panel.add_theme_stylebox_override("panel", UI.box(Color(UI.NIGHT, 0.97), Color(UI.GOLD, 0.45), 10, 9))
	_panel.add_child(_text)
	for x in [_faces, _panel]:
		x.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(x)


## A card that is not on the table, by its picture alone.
func want_picture(address: String) -> void:
	want("", "")
	_picture = address
	_wait = WAIT


## A card by its handle, or only a text, or both.
func want(h: String, text := "") -> void:
	if h == _want and text == _say and _picture == "" and (visible or _wait > 0): return
	_picture = ""
	_want = h
	_say = text
	_wait = WAIT if h != "" or text != "" else 0.0
	if _wait == 0.0: visible = false
	elif visible or _huge: _open() # Holding inspect bypasses the ordinary hover delay.


func _process(delta: float) -> void:
	if _wait > 0:
		_wait -= delta
		if _wait <= 0: _open()
	var huge := Input.is_key_pressed(KEY_ALT) or Input.is_key_pressed(KEY_Z) and not get_viewport().gui_get_focus_owner() is LineEdit
	if huge != _huge:
		_huge = huge
		# A resting hand card lifts in place and has no visible preview to resize.
		if visible or (_huge and _want != ""): _open()
	if visible and _around != _rects(): position = _best(get_parent().size) # a panel has opened under it


func _open() -> void:
	_wait = 0.0
	var c: Dictionary = Forge.cards.get(_want, {})
	var in_hand: bool = c.get("zone", "") == "hand" and int(c.get("seat", 1)) == 0
	if c.is_empty() and _say == "" and _picture == "" or in_hand and not hud.panel_open() and not _huge:
		visible = false # your hand grows by itself
		return
	var room: Vector2 = get_parent().size
	var high := room.y * (0.82 if _huge else 0.465)
	var wide := high * 63.0 / 88.0
	var picture := str(c.get("img", _picture))
	var other := str(c.get("img2", ""))
	var all := wide * 1.62 + 4 if other != "" else wide
	_faces.visible = picture != ""
	_face.custom_minimum_size = Vector2(wide, high)
	_back.visible = other != ""
	_back.custom_minimum_size = Vector2(wide, high) * 0.62
	if picture != "":
		_face.texture = null
		Forge.picture_for(self, picture, func(t): if picture == str(Forge.cards.get(_want, {}).get("img", _picture)): _face.texture = t)
	if other != "":
		_back.texture = null
		Forge.picture_for(self, other, func(t): if other == str(Forge.cards.get(_want, {}).get("img2", "")): _back.texture = t)
	var notes := []
	if _say != "": notes.append(_say)
	if c.get("down", false): notes.append(str(c.get("text", "A face-down card")))
	elif picture == "" and not c.is_empty(): notes.append("%s\n%s\n%s" % [c.name, c.get("type", ""), c.get("text", "")])
	var now := []
	if c.has("pt"): now.append(("Now %s" if c.get("kind", "") == "creature" else "Loyalty %s") % (str(int(c.pt)) if c.pt is float else str(c.pt)))
	if c.has("counters"): now.append(str(c.counters).replace("P1P1", "+1/+1 counter").replace("M1M1", "-1/-1 counter").to_lower())
	if c.has("dmg"): now.append("%d damage on it" % int(c.dmg))
	if c.get("sick", false) and c.get("kind", "") == "creature": now.append("came in this turn")
	if int(c.get("owner", c.get("seat", 0))) != int(c.get("seat", 0)): now.append("belongs to " + Words.name_of(int(c.owner)))
	if not now.is_empty(): notes.append(", ".join(now))
	_panel.visible = not notes.is_empty()
	_text = UI.for_rewrite(_text)
	_text.custom_minimum_size.x = all - 20
	_text.size.x = all - 20
	UI.write(_text, "\n".join(notes))
	_size = Vector2(all, (high if picture != "" else 0.0) + (_text.get_content_height() + 24 if _panel.visible else 0))
	visible = true
	reset_size()
	position = _best(room)


func _rects() -> Array:
	return hud.solid().map(func(p): return p.get_global_rect())


## Looks for the place that covers no panel, not the card itself, and as few other cards as possible.
func _best(room: Vector2) -> Vector2:
	var pointer: Vector2 = get_parent().get_local_mouse_position()
	_around = _rects()
	var choice: Rect2 = hud._choice.get_global_rect() if hud._choice.is_visible_in_tree() else Rect2()
	var panels: Array = _around.map(func(r): return r.grow(4))
	var cards: Array = hud.card_places()
	# Your own hand is worth more than the cards on the table.
	var hand := Rect2(room.x * 0.2, room.y * 0.82, room.x * 0.6, room.y * 0.18)
	var best := Vector2.ZERO
	var least := INF
	var free := room - _size - Vector2(12, 8)
	for i in 15:
		for j in 7:
			var at := Vector2(lerpf(12, maxf(12, free.x), i / 14.0), lerpf(8, maxf(8, free.y), j / 6.0))
			var r := Rect2(at, _size)
			var cost := 0.0
			if choice.intersects(r): cost += 100000.0
			for p: Rect2 in panels:
				if p.intersects(r): cost += 4.0 + p.intersection(r).get_area() * 0.004
			if r.grow(64).has_point(pointer): cost += 400.0
			if hand.intersects(r): cost += 3.0
			for spot: Vector2 in cards:
				if r.has_point(spot): cost += 1.0
			cost += at.distance_to(position) * 0.0012 # rather stay where it was
			cost += absf(at.x + _size.x / 2 - pointer.x) * 0.0008
			if cost < least:
				least = cost
				best = at
	return best
