extends PanelContainer
## Keep the attack lanes visible even when the camera is on a single mat.
const Words := preload("res://src/hud_words.gd")
var _key := ""
var _scroll := ScrollContainer.new()
var _list := VBoxContainer.new()
var _title := UI.label("",16,UI.GOLD)
var _has_incoming := false
var _incoming := UI.label("",15,Color("ffb28b"))
var _hud
var _active := false


static func blocking(c: Dictionary) -> Array:
	if c.get("blocking") is Array: return c.blocking
	return [c.blocks] if c.get("blocks") is String else []


static func lanes(cards: Dictionary) -> Array:
	var rows := []
	var guards := {}
	var resistance := {}
	for c in cards.values():
		for h in blocking(c):
			if not guards.has(h): guards[h] = []
			if not resistance.has(h): resistance[h] = []
			var toughness := str(c.get("pt","")).get_slice("/",1)
			resistance[h].append(maxi(0, int(toughness) - int(c.get("dmg",0))) if toughness.is_valid_int() else -1)
			guards[h].append(("%s %s" % [c.get("pt", ""), c.name]).strip_edges())
	for c in cards.values():
		if not c.has("attacks"): continue
		var target := str(c.attacks)
		if c.has("defenderCard"): target = Words.card_name(c.defenderCard)
		elif target.is_valid_int(): target = Words.name_of(int(target))
		rows.append({at_you=not c.has("defenderCard") and str(c.attacks)=="0",h=c.h,name=c.name,pt=c.get("pt",""),toward=target,prior=int(c.get("priorCommanderDamage",-1)),resistance=resistance.get(c.h,[]),traits=c.get("combatTraits",[]),guards=guards.get(c.h,[]),seat=int(c.seat)})
	return rows


## Return a lone blocker so the player can correct an incomplete menace block.
static func lone_block(cards: Dictionary) -> Dictionary:
	var guards := {}
	for c in cards.values():
		for h in blocking(c):
			if not guards.has(h): guards[h] = []
			guards[h].append(c)
	for h in guards:
		if guards[h].size() != 1 or int(guards[h][0].seat) != 0: continue
		if "Menace" in cards.get(h, {}).get("combatTraits", []):
			return {attacker=h, blocker=guards[h][0].h}
	return {}


## Estimate both strikes from the current assignment, before combat damage starts.
## A negative result means Forge has not supplied a numeric stat.
static func projected(row: Dictionary) -> int:
	var traits: Array = row.traits
	if not row.guards.is_empty() and "Trample" not in traits: return 0
	var power := str(row.pt).get_slice("/", 0)
	if not power.is_valid_int(): return -1
	var amount := maxi(0, int(power)) * (2 if "Double strike" in traits else 1)
	for remaining in row.resistance:
		if remaining < 0: return -1
		amount -= mini(1, remaining) if "Deathtouch" in traits else remaining
	return maxi(0, amount)


static func incoming(rows: Array) -> Dictionary:
	var summary := {count=0,power=0,unknown=false,damage=0,commander=false}
	for row in rows:
		if not row.at_you: continue
		if row.guards.is_empty():
			summary.count += 1
			summary.power += maxi(0,int(str(row.pt).get_slice("/",0)))
		var amount := projected(row)
		if amount < 0:
			summary.unknown = true
			continue
		summary.damage += amount
		if row.prior >= 0 and row.prior + amount >= 21: summary.commander = true
	return summary


func _init(hud) -> void:
	_hud = hud
	visible = false
	add_theme_stylebox_override("panel",UI.box(Color("0c1121f5"),Color("927447"),9,10))
	var v := VBoxContainer.new()
	add_child(v)
	v.add_child(_title)
	v.add_child(_incoming)
	_incoming.tooltip_text = "Estimate before combat damage. Includes double strike, trample and deathtouch. Assumes attackers survive, assign maximum excess and deal normal damage. Prevention, other abilities and responses can change the result."
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.custom_minimum_size.x = 268
	v.add_child(_scroll)
	_list.size_flags_horizontal = SIZE_EXPAND_FILL
	_scroll.add_child(_list)


func update_fight(s: Dictionary,p: Dictionary) -> void:
	var rows := lanes(Forge.cards) if not s.get("over",false) else []
	_active = not rows.is_empty()
	if not _active:
		if visible and _list.get_global_rect().has_point(get_global_mouse_position()): _hud.show_large("")
		visible = false
		_key = ""
		return
	var choosing: bool = p.get("kind","")=="Block"
	var selected: Array = p.get("chosen",[]) if choosing else []
	var life := int(s.players[0].life)
	var preview := str(s.get("phase","")) not in ["First Strike Damage Step","Combat Damage Step","End of Combat Step"]
	var key := str([rows,choosing,selected,life,preview])
	if key == _key: return
	_key = key
	var scroll_at := _scroll.scroll_vertical
	var open := incoming(rows)
	_has_incoming = rows.any(func(r): return r.at_you)
	var danger: bool = preview and (open.commander or open.damage >= life and life > 0)
	var total := "%d+" % open.damage if open.unknown else str(open.damage)
	_incoming.text = "Est. %s damage  ·  %d life" % [total, life]
	if danger: _incoming.text = "Risk  ·  " + _incoming.text
	if open.commander: _incoming.text += "\nCommander damage could reach 21"
	if not preview: _incoming.text = "Damage step · Check the log (L)"
	_incoming.add_theme_color_override("font_color", Color("ff8379") if danger else Color("ffb28b") if open.damage or open.unknown else Color("8ed6ff"))
	# Keep the player's attackers together without reordering them as blocks are assigned.
	rows = rows.filter(func(r): return r.at_you) + rows.filter(func(r): return not r.at_you)
	if _list.get_global_rect().has_point(get_global_mouse_position()): _hud.show_large("")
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
		if row.guards.is_empty(): defender = "Unblocked  " + defender
		else: defender += "\nBlocked by " + ", ".join(row.guards)
		if choosing and "Menace" in row.traits and row.guards.size() == 1:
			defender += "\nMenace · Needs 2+ blockers"
		elif not row.traits.is_empty(): defender += "\n" + " · ".join(row.traits)
		if h in selected: defender = "Selected  " + defender
		if preview and row.at_you:
			var hit := projected(row)
			defender += "\nEst. damage  " + ("?" if hit < 0 else str(hit))
			if row.prior >= 0:
				defender += "   ·   Cmdr %d → %s/21" % [row.prior, "?" if hit < 0 else str(row.prior + hit)]
		b.text = "%s   %s\n%s" % [row.pt,row.name,defender]
		b.mouse_entered.connect(func():
			if Forge.cards.has(h): _hud.show_large(h))
		b.mouse_exited.connect(func():
			if _hud.large._want==h: _hud.show_large(""))
		b.tooltip_text = "%s attacks %s\n%s\n%s" % [row.name,row.toward,"Unblocked" if row.guards.is_empty() else "Blocked by " + ", ".join(row.guards),"Select this attacker, then choose a blocker" if choosing else "Click to inspect"]
		if not row.traits.is_empty(): b.tooltip_text += "\n" + ", ".join(row.traits)
		_list.add_child(b)
	_scroll.set_deferred("scroll_vertical",scroll_at)


func place_at(right: float,top: float,bottom: float,clear: bool) -> void:
	visible = _active and clear and bottom-top>114
	if not visible: return
	_incoming.visible = _has_incoming and bottom-top>145
	var extra := _incoming.get_combined_minimum_size().y + 6 if _incoming.visible else 0.0
	_scroll.custom_minimum_size.y = minf(bottom-top-52-extra, minf(272,_list.get_combined_minimum_size().y))
	reset_size()
	position = Vector2(right-size.x,top)
