extends PanelContainer
## A few friendly tips in your first game, one at a time, each shown once, when it first helps. They can be turned off.

const TIPS := {
	keep = "Two to four lands and something cheap to play make a good first hand.",
	play = "Cards with a mint glow can be played. Click one: your lands are tapped for you.",
	look = "Point at any card to read it. Hold Alt to see it really large.",
	attack = "Click the player you want to attack, then your creatures, then the green button.",
	block = "You are attacked! Click a creature of yours to block, or take the damage.",
	respond = "You may answer with a card that has a mint glow, or just let it happen.",
	target = "Click a card with a coloured light, or a player's plate if it glows.",
	fast = "Too fast? The little clock up here changes the speed, and pause stops it.",
	pile = "Click a graveyard, or a player's plate, to look through the cards.",
}
const STAYS := 18.0

var hud
var on := true
var _seen := {}
var _first := ""                ## the game in which they are shown
var _text := UI.rich(16, UI.TEXT, 200)
var _until := 0.0
var _file := ConfigFile.new()


func _init(of) -> void:
	hud = of
	visible = false
	var v := HBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	v.add_child(_text)
	var row := VBoxContainer.new()
	add_theme_stylebox_override("panel", UI.box(Color(0.12, 0.10, 0.05, 0.95), UI.GOLD, 10, 9))
	for b in [UI.button("Got it", func(): visible = false), UI.button("No more tips", func(): turn(false))]:
		b.add_theme_font_size_override("font_size", 14)
		for s in ["normal", "hover", "pressed"]: b.add_theme_stylebox_override(s, UI.box(Color(0.21, 0.18, 0.1) if s == "normal" else Color(0.32, 0.27, 0.14), Color(UI.GOLD, 0.5), 7, 5))
		row.add_child(b)
	v.add_child(row)
	add_child(v)


func wide(all: float) -> void:
	var w := maxf(150, all - 150)
	if absf(_text.custom_minimum_size.x - w) > 2:
		_text.custom_minimum_size.x = w
		reset_size()


func _path() -> String:
	return Forge.data + "/tips.cfg"


func _ready() -> void:
	_file.load(_path())
	on = _file.get_value("tips", "on", true)
	_first = _file.get_value("tips", "game", "")
	for k in TIPS: _seen[k] = _file.get_value("tips", k, false)


func turn(yes: bool) -> void:
	on = yes
	visible = false
	if yes:
		_seen.clear()
		_first = Forge.game
	_store()


func _store() -> void:
	_file.set_value("tips", "on", on)
	_file.set_value("tips", "game", _first)
	for k in TIPS: _file.set_value("tips", k, _seen.get(k, false))
	_file.save(_path())


func show_state(s: Dictionary, p: Dictionary) -> void:
	if _first == "": _first = Forge.game
	if not on or visible or s.over or _first != Forge.game: return
	var kind := str(p.get("kind", "wait"))
	var mine := int(s.active) == 0
	var want := ""
	match kind:
		"ConfirmMulligan": want = "keep"
		"Attack": want = "attack"
		"Block": want = "block"
		"SelectTargets": want = "target"
		"PassPriority":
			if not s.stack.is_empty() and int(s.stack[0].get("seat", 0)) != 0: want = "respond"
			elif mine and not p.get("can", []).is_empty(): want = "play"
		"wait":
			if not mine and int(s.turn) > 1: want = "fast"
	if want == "" or _seen.get(want, false):
		want = "look" if int(s.turn) > 2 else ""
		if _seen.get("look", false) and Forge.cards.values().any(func(c): return c.zone == "graveyard"): want = "pile"
	if want == "" or _seen.get(want, false) or want == "fast" and not hud.hosting(): return
	_seen[want] = true
	_store()
	_text = UI.for_rewrite(_text)
	UI.write(_text, TIPS[want])
	visible = true
	reset_size()
	_until = STAYS


func _process(delta: float) -> void:
	if visible:
		_until -= delta
		if _until <= 0: visible = false
