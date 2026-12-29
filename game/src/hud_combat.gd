extends PanelContainer
## Keep the attack lanes visible even when the camera is on a single mat.
const Words := preload("res://src/hud_words.gd")
var _key := ""
var _scroll := ScrollContainer.new()
var _list := VBoxContainer.new()
var _title := UI.label("",16,UI.GOLD)
var _hud
var _active := false


static func blocking(c: Dictionary) -> Array:
	if c.get("blocking") is Array: return c.blocking
	return [c.blocks] if c.get("blocks") is String else []


static func lanes(cards: Dictionary) -> Array:
	var rows := []
	var guards := {}
	for c in cards.values():
		for h in blocking(c):
			if not guards.has(h): guards[h] = []
			guards[h].append(c.name)
	for c in cards.values():
		if not c.has("attacks"): continue
		var target := str(c.attacks)
		if c.has("defenderCard"): target = Words.card_name(c.defenderCard)
		elif target.is_valid_int(): target = Words.name_of(int(target))
		rows.append({h=c.h,name=c.name,pt=c.get("pt",""),toward=target,guards=guards.get(c.h,[]),seat=int(c.seat)})
	return rows


func _init(hud) -> void:
	_hud = hud
	visible = false
	add_theme_stylebox_override("panel",UI.box(Color("0c1121f5"),Color("927447"),9,10))
	var v := VBoxContainer.new()
	add_child(v)
	v.add_child(_title)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.custom_minimum_size.x = 268
	v.add_child(_scroll)
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_scroll.add_child(_list)


func update_fight(s: Dictionary,p: Dictionary) -> void:
	var rows := lanes(Forge.cards) if not s.get("over",false) else []
	_active = not rows.is_empty()
	if not _active:
		visible = false
		_key = ""
		return
	var choosing: bool = p.get("kind","")=="Block"
	var selected: Array = p.get("chosen",[]) if choosing else []
	var key := str([rows,choosing,selected])
	if key == _key: return
	_key = key
	var scroll_at := _scroll.scroll_vertical
	UI.empty(_list)
	var guarded := rows.filter(func(row): return not row.guards.is_empty()).size()
	_title.text = "%d attacking   ·   %d blocked" % [rows.size(),guarded]
	for row in rows:
		var h: String = row.h
		var color := Color("17324a") if not row.guards.is_empty() else Color("43252c")
		if h in selected: color = Color("806029")
		var b := UI.button("",func():
			if not Forge.cards.has(h): return
			if Forge.prompt().get("kind","")=="Block": _hud.on_card(h)
			else: _hud.reader.open_event({kind="inspect",card=Forge.cards[h],seat=row.seat},true)
		,color)
		b.add_theme_font_size_override("font_size",14)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		var defender := "→ " + str(row.toward)
		if not row.guards.is_empty(): defender += "  ·  Blocked by " + ", ".join(row.guards)
		b.text = "%s   %s\n%s" % [row.pt,row.name,defender]
		b.tooltip_text = "%s attacks %s\n%s\n%s" % [row.name,row.toward,"Unblocked" if row.guards.is_empty() else "Blocked by " + ", ".join(row.guards),"Select this attacker, then choose a blocker" if choosing else "Click to inspect"]
		_list.add_child(b)
	_scroll.set_deferred("scroll_vertical",scroll_at)


func place_at(right: float,top: float,bottom: float,clear: bool) -> void:
	visible = _active and clear and bottom-top>114
	if not visible: return
	_scroll.custom_minimum_size.y = minf(bottom-top-52, minf(272,_list.get_combined_minimum_size().y))
	reset_size()
	position = Vector2(right-size.x,top)
