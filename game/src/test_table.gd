extends Node
## Checks the table without a game: made-up cards, real places, turns and clicks. Leaves with 1 when something is wrong.
##   VC_START=/bin/true godot --headless --audio-driver Dummy --path game res://src/test_table.tscn
## In a running game, with the real mouse events of the window: VC_HANDS=1 with game/test.sh, EXTRA=res://src/test_table.tscn
## Pictures instead: VC_TABLE=<folder>,<scene>...  (scene: few, full, crowd, fight, menu, low = lowest quality), VC_PICS=<folder with card pictures>.

const FACE := [Vector3.FORWARD,Vector3.BACK,Vector3.BACK,Vector3.FORWARD] ## where the top of a card points, by seat
var table := Table.new()
var bad := 0
var _next := 0
var _pics: Array = []


func _ready() -> void:
	add_child(table)
	table.playing = true
	if OS.has_environment("VC_HANDS"):
		table.queue_free()
		_by_real_mouse()
		return
	var todo := OS.get_environment("VC_TABLE").split(",", false)
	if todo.is_empty():
		await _check()
		print("TABLE TEST ", "DONE, all good" if bad == 0 else "FAILED: %d wrong" % bad)
	else:
		_load_pictures()
		for scene in todo.slice(1):
			await _picture(todo[0], scene)
		print("TEST DONE")
	get_tree().quit(1 if bad else 0)


func ok(right: bool, what: String) -> void:
	if not right:
		bad += 1
		print("PROBLEM ", what)


# ---- Made-up games ----

func card(seat: int, zone: String, kind := "creature", more := {}) -> Dictionary:
	_next += 1
	var c := {h = "c%06d" % (_next * 7919), zone = zone, seat = seat, owner = seat, i = _next, name = "%s %d" % [kind, _next], kind = kind}
	if not _pics.is_empty():
		c.img = _pics[_next % _pics.size()]
	if zone == "battlefield" and kind == "creature":
		c.pt = "%d/%d" % [1 + _next % 6, 1 + _next % 5]
	c.merge(more, true)
	return c


func game(list: Array, more := {}) -> void:
	Forge.cards = {}
	for c in list:
		Forge.cards[c.h] = c
	var players := []
	for seat in 4:
		players.append({name = "P%d" % seat, life = 40, hand = 5, library = 80, lost = false, damage = [0, 0, 0, 0], tax = [0, 0] if seat % 2 == 0 else [0]})
	Forge.state = {turn = 3, phase = "Main", active = 0, over = false, players = players, stack = [], prompt = {id = 1, kind = "wait"}}
	Forge.state.merge(more, true)
	table.show_state()


## A usual table of n permanents for this player: some creatures, tokens, lands in stacks, a few others.
func board(seat: int, n: int) -> Array:
	var out := []
	for i in n:
		match i % 5:
			0, 1: out.append(card(seat, "battlefield", "land", {name = "Land %d" % (i % 4 + 4 * (i / 25)), tapped = i % 3 == 0}))
			2: out.append(card(seat, "battlefield", "creature", {tapped = i % 4 == 0}))
			3: out.append(card(seat, "battlefield", "creature", {token = i % 2 == 0, name = "Soldier" if i % 2 == 0 else "Beast %d" % i, pt = "1/1", tapped = i % 7 == 0}))
			4: out.append(card(seat, "battlefield", "other", {tapped = i % 8 == 0}))
	for i in 4: out.append(card(seat, "graveyard"))
	out.append(card(seat, "exile"))
	for i in (2 if seat % 2 == 0 else 1): out.append(card(seat, "command", "creature", {cmd = i + 1}))
	return out


# ---- Checks ----

func _angle(node: Node3D, now := false) -> float:
	var b: Basis = node.transform.basis if now or not node is Card else node.goal.basis
	var top := b * Vector3(0, 0, -1)
	return rad_to_deg(atan2(top.x, -top.z)) # 0 = away from you, clockwise


func _off(a: float, b: float) -> float:
	return absf(wrapf(a - b, -180, 180))


func _rect(node: Card) -> Rect2:
	var out := Rect2(node.goal.origin.x, node.goal.origin.z, 0, 0)
	for x in [-0.5, 0.5]:
		for z in [-0.5, 0.5]:
			var p := node.goal * Vector3(x * Card.W, 0, z * Card.H)
			out = out.expand(Vector2(p.x, p.z))
	return out


func _check() -> void:
	_turns()
	_mirror()
	_support_rows()
	for n in [10, 25, 40, 80]:
		await _full(n)
	_sizes()
	_counts()
	await _tapping()
	await _play_land()
	await _hands_on()
	await _windows()
	await _camera_controls()
	_reader_filter()
	_combat_checks()
	_tale()
	_updates()
	await _scrolled_vote()
	await _hand_inspection()


func _inspect_key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _hand_inspection() -> void:
	table.clear()
	var a := card(0, "hand", "creature", {img="fixture-a"})
	var b := card(0, "hand", "land", {img="fixture-b"})
	game([a,b])
	var hud := Hud.new()
	hud.table = table
	add_child(hud)
	var preview = hud.large
	for key in [KEY_ALT, KEY_Z]:
		hud.show_large(a.h)
		preview._process(0.25)
		ok(not preview.visible, "Normal hand hover should only lift the card")
		_inspect_key(key,true)
		preview._process(0.01)
		ok(preview.visible and preview._huge, "Inspect after resting the pointer on a hand card")
		hud.show_large(b.h)
		ok(preview.visible and preview._want==b.h, "Inspect next card while holding the key")
		_inspect_key(key,false)
		preview._process(0.01)
		ok(not preview.visible, "Release inspection key to return to hand hover")
		hud.show_large("")
		_inspect_key(key,true)
		preview._process(0.01)
		ok(not preview.visible, "No inspection without a target")
		hud.show_large(a.h)
		ok(preview.visible,"Inspect immediately when hovering with the key held")
		hud.show_large("")
		ok(not preview.visible, "Leaving the hand dismisses the card")
		_inspect_key(key,false)
		preview._process(0.01)
	table.hover = a.h
	var key_event := InputEventKey.new()
	key_event.pressed = true
	key_event.keycode = KEY_X
	hud._unhandled_key_input(key_event)
	ok(hud.reader.pinned and hud.reader.shown.get("h")==a.h,"X pins your hovered card")
	hud.reader._rules = true
	hud.reader.step(-1)
	ok(hud.reader.shown.get("h")==b.h and hud.reader._rules,"Browse right and keep rules visible")
	hud.reader.step(-1)
	ok(hud.reader.shown.get("h")==b.h and hud.reader._newer.disabled,"Hand navigation ends at the last card")
	hud.reader.step(1)
	ok(hud.reader.shown.get("h")==a.h and hud.reader._older.disabled,"Browse back to first card")
	hud._unhandled_key_input(key_event)
	ok(hud.reader.shown.is_empty(),"X closes the pinned card")
	hud.reader.inspect(b.h)
	Forge.cards.erase(b.h)
	hud.reader.receive({})
	ok(hud.reader.shown.is_empty(),"Dismiss card when it leaves the hand")
	var hidden := card(1,"hand")
	Forge.cards[hidden.h] = hidden
	hud.reader.inspect(hidden.h)
	ok(hud.reader.shown.is_empty() and hud.reader.history.is_empty(),"Inspection neither exposes other hands nor adds history")
	table.hover = ""
	a.type = "Creature — Bird"
	a.text = "Flying"
	Forge.cards[b.h] = b
	Forge.state.prompt.can = [b.h]
	hud.show_pile(0, "hand")
	var browser = hud._choice
	ok(browser._count.text == "2 of 2", "Search only your hand")
	browser._search.grab_focus()
	browser._search.edit()
	for letter in "FLY bird":
		var typed := InputEventKey.new()
		typed.pressed = true
		typed.keycode = letter.to_upper().unicode_at(0)
		typed.unicode = letter.unicode_at(0)
		get_viewport().push_input(typed)
	await get_tree().process_frame
	await get_tree().process_frame
	ok(browser._count.text == "1 of 2", "Match rules and type together")
	browser._highlighted.button_pressed = true
	ok(browser._no_matches.visible, "Explain an empty search")
	Forge.state.prompt.can = [a.h]
	browser.show_prompt(Forge.prompt())
	ok(browser._search.is_editing() and browser._search.caret_column == 8, "Keep typing across a prompt update")
	ok(browser._count.text == "1 of 2" and browser._highlighted.button_pressed and browser._search.text == "FLY bird", "Refresh highlights without losing filters")
	browser.look(1, "hand")
	ok(browser._tiles.is_empty(), "Never browse another hand")
	hud.queue_free()


func _scrolled_vote() -> void:
	var row := HBoxContainer.new()
	add_child(row)
	var prompt := UI.rich(16, UI.TEXT, 230)
	prompt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(prompt)
	UI.write(prompt, "Vote for a creature.\n" + "Choose one creature on the battlefield. ".repeat(14) + "\nVote:")
	UI.limit(prompt, 92)
	for i in 3: await get_tree().process_frame
	prompt.get_v_scroll_bar().value = 9999
	for i in 3: await get_tree().process_frame
	ok(prompt.get_paragraph_count() == 3 and prompt.get_v_scroll_bar().value > 0, "Scroll the multi-line vote")
	var original := prompt
	prompt = UI.for_rewrite(prompt)
	ok(prompt != original and prompt.get_parent()==row, "Retire the scrolled layout before reuse")
	prompt.custom_minimum_size = Vector2(340,0)
	prompt.size.x = 340
	UI.write(prompt, "Waiting for the other players.")
	UI.limit(prompt,198)
	for i in 3: await get_tree().process_frame
	ok(prompt.get_paragraph_count()==1 and prompt.get_v_scroll_bar().value==0, "Short prompt starts at the top")
	ok(prompt.size_flags_horizontal==Control.SIZE_EXPAND_FILL and prompt.fit_content, "Preserve the prompt layout")
	row.queue_free()


func _updates() -> void:
	const Updates = preload("res://src/updater.gd")
	ok(Updates.newer("1.10.0","1.9.9"),"Compare numeric releases")
	for bad_version in ["1.9.9","1.8.0","bad","../../10","1.20.0-preview"]:
		ok(not Updates.newer(bad_version,"1.9.9"),"Reject old or malformed update")
	ok(Forge.compatibility({version=Forge.CALLS,release=Forge.release_version()})=="","Same version can join")
	ok(Forge.compatibility({version=Forge.CALLS,release="0.1.0"})!="","Old release cannot join")
	ok(Forge.compatibility({version=1})!="","Legacy host cannot join")
	var path := OS.get_environment("ATELIER_TEST_MANIFEST")
	if path.is_empty(): return
	var data := FileAccess.get_file_as_bytes(path)
	var info := Updates.verified(data)
	ok(not info.is_empty(),"Verify publisher signature")
	if info.is_empty(): return
	ok(info.version==Forge.release_version(),"Release matches project version")
	ok(Updates.valid_file(OS.get_environment("ATELIER_TEST_IMAGE"),info),"Signed asset digest matches")
	ok(not Updates.valid_file(path,info),"Reject wrong asset")
	var tampered: Dictionary = JSON.parse_string(data.get_string_from_utf8())
	tampered.payload += " "
	ok(Updates.verified(JSON.stringify(tampered).to_utf8_buffer()).is_empty(),"Reject tampered release")


func _combat_checks() -> void:
	table.clear()
	var a := card(1,"battlefield","creature",{attacks="0",combatTraits=["Flying", "Double strike"]})
	var b := card(1,"battlefield","creature",{attacks="0"})
	var guard := card(0,"battlefield","creature",{blocks=a.h,blocking=[a.h,b.h]})
	game([a,b,guard])
	var rows := Table.Combat.lanes(Forge.cards)
	ok(rows.size()==2 and rows.all(func(r): return r.guards.size()==1),"Multi-block assignments")
	ok(Table.Combat.blocking({blocks=a.h})==[a.h],"Legacy single block")
	ok(table._links.size()==4,"Two attacks and two block arrows")
	table._combat_impact()
	ok(table.nodes[a.h]._kick.length()<=0.83,"Blocked attacker stops short")
	var attackers := [a,b,guard,card(2,"battlefield","creature",{attacks="1",pt="12/12"}),
		card(2,"battlefield","creature",{attacks="0",pt="6/6"}),
		card(2,"battlefield","creature",{attacks="0",pt="-2/3"}),
		card(2,"battlefield","creature",{attacks="0",defenderCard=guard.h,pt="10/10"})]
	game(attackers)
	var incoming := Table.Combat.incoming(Table.Combat.lanes(Forge.cards))
	ok(incoming.count==2 and incoming.power==6 and not incoming.unknown,"Incoming power excludes blocked creatures, other players and defender cards")
	var panel := Table.Combat.new(null)
	add_child(panel)
	Forge.state.players[0].life = 6
	panel.update_fight(Forge.state, {})
	ok(panel._incoming.text.contains("Risk"), "Compare unblocked power to life")
	Forge.state.players[0].life = 7
	panel.update_fight(Forge.state, {})
	ok(not panel._incoming.text.contains("Risk"), "Refresh risk on life-only changes")
	ok(panel._list.get_child(0).text.contains(guard.pt), "Show blocker stats")
	ok(panel._list.get_child(0).text.contains("Flying · Double strike"), "Show active combat abilities")
	a.combatTraits = ["Menace"]
	var lone := Table.Combat.lone_block(Forge.cards)
	ok(lone == {attacker=a.h, blocker=guard.h}, "Menace needs more than one blocker")
	panel.update_fight(Forge.state, {kind="Block", chosen=[a.h]})
	ok(panel._list.get_child(0).text.contains("Needs 2+ blockers"), "Explain incomplete menace blocks")
	var second_guard := card(0, "battlefield", "creature", {blocks=a.h})
	Forge.cards[second_guard.h] = second_guard
	ok(Table.Combat.lone_block(Forge.cards).is_empty(), "Two blockers satisfy menace")
	panel.queue_free()
	var hit := {at_you=true, traits=["Double strike"], pt="5/5", guards=[], resistance=[], prior=11}
	var estimate := Table.Combat.incoming([hit])
	ok(estimate.damage == 10 and estimate.commander, "Double strike can reach 21 on one commander")
	hit.guards = ["3/4", "2/2"]
	hit.resistance = [3,2]
	ok(Table.Combat.projected(hit) == 0, "A blocked double striker without trample does not hit the player")
	hit.traits.append("Trample")
	ok(Table.Combat.projected(hit) == 5, "Trample subtracts remaining toughness across both hits")
	hit.traits.append("Deathtouch")
	ok(Table.Combat.projected(hit) == 8, "Deathtouch assigns one damage per blocker")
	hit.resistance = [-1]
	ok(Table.Combat.incoming([hit]).unknown, "Avoid guessing an unknown blocker's toughness")
	attackers[4].pt = "*/6"
	ok(Table.Combat.incoming(Table.Combat.lanes(Forge.cards)).unknown,"Do not guess variable power")
	for name in ["incoming","heavy","page"]:
		var clip := Audio._foley(name)
		var samples := clip.data
		var peak := 0
		for i in range(0,samples.size(),2):
			peak = maxi(peak,absi(samples.decode_s16(i)))
		ok(peak>100 and peak<32767 and clip.get_length()<0.55,"Non-silent unclipped cue "+name)
	var cue := Audio._foley("block")
	ok(cue.get_length()>0.2 and cue.get_length()<0.5,"Block cue duration")


func _turns() -> void:
	var list := []
	for seat in 4:
		for kind in ["creature", "land", "other", "planeswalker"]:
			for more in [{}, {tapped = true}, {token = true}, {token = true, tapped = true}, {counters = "P1P1 x2"}]:
				list.append(card(seat, "battlefield", kind, more))
		for zone in ["graveyard", "exile", "command"]:
			list.append(card(seat, zone, "creature", {cmd = 1} if zone == "command" else {}))
	# Taken from another player: it lies with, and faces, the one who has it now.
	list.append(card(2, "battlefield", "creature", {owner = 0}))
	var host := card(1, "battlefield")
	list.append(host)
	list.append(card(3, "battlefield", "other", {on = host.h}))
	game(list)
	for c in list:
		var seat: int = 1 if c.has("on") else c.seat
		var want: float = (180.0 if seat in [1,2] else 0.0) + (90.0 if c.get("tapped", false) else 0.0)
		if table.overflow[seat].has(c.h): continue
		var is_at := _angle(table.nodes[c.h])
		var may := 5.0 if c.zone in ["graveyard", "exile"] else 1.0 if c.get("tapped", false) else 3.1
		ok(_off(is_at, want) < may, "%s of seat %d (%s, tapped %s) lies at %.1f, not %.0f" % [c.kind, c.seat, c.zone, c.get("tapped", false), is_at, want])
	for seat in 4:
		ok(Table.seat_frame(seat).basis * Vector3(0, 0, -1) == FACE[seat] or (Table.seat_frame(seat).basis * Vector3(0, 0, -1)).distance_to(FACE[seat]) < 0.001, "seat %d does not look at the middle" % seat)
		ok(_off(_angle(table._piles[seat][0][0]), (180.0 if seat in [1,2] else 0.0)) < 3.0, "the library of seat %d is turned wrong" % seat)
		if seat > 0:
			for b in table._hands[seat]:
				ok((b.goal.basis * Vector3.DOWN).normalized().dot(FACE[seat]) > 0.6, "seat %d does not hold its hand towards itself" % seat)


func _mirror() -> void:
	# All labels and piles are read from the owner's position, including the two opposing seats.
	for seat in 4:
		var frame := Table.seat_frame(seat)
		var lib := Table.pile_at(seat,"library")
		var grave := Table.pile_at(seat,"graveyard")
		var ex := Table.pile_at(seat,"exile")
		var hp := frame.affine_inverse()*Table.player_at(seat)
		ok(lib.x>7.1 and grave.x>7.1 and lib.z<grave.z,"right column of seat %d" % seat)
		ok(ex.x< -7.1 and hp.x< -7.1 and ex.z>hp.z,"left column of seat %d" % seat)
		ok(absf((frame*Table.command_at(seat)).z)<0.01,"commander strip")
		ok(table.phase_marks[seat].size()==9,"phase marks")
		for index in 4:
			var z := Table.row_z(index)
			ok(z < -6.02 if index < 2 else z > -6.02,"lane crosses separator")

func _support_rows() -> void:
	table.clear()
	var cards := []
	for seat in 4:
		for i in 10:
			cards.append(card(seat, "battlefield", "other"))
	game(cards)
	for seat in 4:
		ok(table.overflow[seat].is_empty(), "support cards overflow despite room in the front rank")


## A card that leaves a pile does not take the pile's number along.
func _counts() -> void:
	table.clear()
	var pile := [card(0, "graveyard"), card(0, "graveyard"), card(0, "graveyard", "creature", {cmd = 1})]
	game(pile)
	var top: Card = table.nodes[pile[2].h]
	ok(top._badges.has("count") and top._badges.count.visible, "a graveyard of three shows no number")
	for zone in ["command", "hand", "battlefield"]:
		var c: Dictionary = pile[2].duplicate()
		c.zone = zone
		Forge.cards[c.h] = c
		table.show_state()
		ok(not top._badges.count.visible, "a card in %s still shows the number of the graveyard" % zone)


## Keep the physical card size stable through crowding, turn changes and a drag.
func _sizes() -> void:
	table.clear()
	var few := []
	for seat in 4: few += board(seat, 8)
	game(few)
	ok(Table.big == Table.SIZES[0], "a small board has cards of %.2f" % Table.big)
	var many := few.duplicate()
	many += board(3, 40)
	game(many)
	ok(Table.big == Table.SIZES[-1], "a full board has cards of %.2f" % Table.big)
	game(few)
	ok(Table.big == Table.SIZES[-1], "the cards grow twice in a turn")
	table._doing = "cards"
	game(few, {turn = 4})
	ok(Table.big == Table.SIZES[-1], "the cards grow while you hold one")
	table._doing = ""
	game(few, {turn = 5})
	ok(Table.big == Table.SIZES[0], "the cards stay small in the next turn")


func _full(n: int) -> void:
	table.clear()
	var list := []
	for seat in 4: list += board(seat, n)
	game(list)
	var rects := [[], [], [], []]
	for c in list:
		if table.overflow[c.seat].has(c.h):
			ok(not table.nodes[c.h].visible,"overflow left a card visible")
			continue
		var r := _rect(table.nodes[c.h])
		rects[c.seat].append(r)
		ok(Rect2(-Table.TX, -Table.TZ, 2 * Table.TX, 2 * Table.TZ).grow(0.1).encloses(r), "%d each: a card of seat %d hangs over the edge: %s" % [n, c.seat, r])
	# Nothing lies on the places of the commanders and the piles.
	for seat in 4:
		var of := Table._commander_count(seat)
		var keep := [Table.pile_at(seat, "library"), Table.pile_at(seat, "graveyard"), Table.pile_at(seat, "exile"), Table.command_at(seat, 0, of), Table.command_at(seat, of - 1, of)]
		for c in list:
			if c.zone != "battlefield" or c.seat != seat or table.overflow[seat].has(c.h): continue
			var p: Vector3 = Table.seat_frame(seat).affine_inverse() * table.nodes[c.h].goal.origin
			var half_size := (Vector2(Card.H, Card.W) if c.get("tapped", false) else Vector2(Card.W, Card.H)) / 2 * Table.big
			for k in keep:
				var over := Vector2(half_size.x + Card.W / 2 * Table.big - absf(p.x - k.x), half_size.y + Card.H / 2 * Table.big - absf(p.z - k.z))
				ok(minf(over.x, over.y) < 0.12, "%d each: %s of seat %d lies on a pile or a commander's place at %s, %.2f" % [n, c.name, seat, k, minf(over.x, over.y)])
	for seat in 4:
		var unique := []
		for c in list:
			if c.seat!=seat or c.zone!="battlefield" or not table.nodes[c.h].visible: continue
			var node: Card = table.nodes[c.h]
			if node.get_child(1).collision_layer==0: continue
			var r := _rect(node)
			for other in unique: ok(not other.intersects(r), "distinct groups collided in mat %d" % seat)
			unique.append(r)
	for a in 4:
		for b in range(a + 1, 4):
			var hits := 0
			for r in rects[a]:
				for q in rects[b]:
					hits += int(r.intersects(q))
			ok(hits == 0, "%d each: cards of seats %d and %d lie on each other (%d times)" % [n, a, b, hits])
	await _settled()
	# Of equal cards on each other one is enough: they are the same to the game.
	var seen := {}
	for c in list:
		if c.zone == "battlefield":
			var what := "%d %s %s" % [c.seat, c.name, c.get("tapped", false)]
			seen[what] = seen.get(what, false) or table.overflow[c.seat].has(c.h) or _reach(table.nodes[c.h])
	var lost := seen.values().count(false)
	ok(lost == 0, "%d each: %d cards cannot be clicked" % [n, lost])
	var from := Time.get_ticks_usec()
	for i in 20: table.show_state()
	var same := (Time.get_ticks_usec() - from) / 20000.0
	from = Time.get_ticks_usec()
	for i in 20:
		table._signs = [0, 0, 0, 0]
		table.show_state()
	print("%d each: one change takes %.1f ms, with every card laid anew %.1f ms" % [n, same, (Time.get_ticks_usec() - from) / 20000.0])
	print("%d each: overflow %s" % [n,table.overflow.map(func(o): return o.size())])


## Puts everything where it goes, and waits until clicks know it.
func _settled() -> void:
	table.camera.transform = table._view(false)
	for h in table.nodes: table.nodes[h].go(table.nodes[h].goal, true)
	for i in 3: await get_tree().physics_frame


func _reach(node: Card) -> bool:
	for x in range(-6, 7):
		for z in range(-6, 7):
			if table._under(table.camera.unproject_position(node.transform * Vector3(x / 13.0 * Card.W, 0.013, z / 13.0 * Card.H))) == node:
				return true
	return false


func _tapping() -> void:
	table.clear()
	var list := []
	for seat in 4: list.append(card(seat, "battlefield"))
	game(list)
	await _settled()
	for tapped in [true, false]:
		var now := {}
		for c in list: # Forge sends a new description
			now[c.h] = c.duplicate()
			now[c.h].tapped = tapped
			Forge.cards[c.h] = now[c.h]
		table.show_state()
		var from := Time.get_ticks_msec()
		var n := 0
		while Time.get_ticks_msec() - from < 250: # meanwhile much else happens
			n += 1
			var other := card(n % 4, "battlefield", "land", {name = "Land"})
			Forge.cards[other.h] = other
			Forge.state.players[n % 4].life -= 1
			table.show_state()
			await get_tree().process_frame
		for c in list:
			var off := _off(_angle(table.nodes[c.h], true), (180.0 if c.seat in [1,2] else 0.0) + (90.0 if tapped else 0.0))
			ok(off < 1.55, "0.25 s after a tap a card of seat %d is %.1f degrees off" % [c.seat, off])


func _mouse(at: Vector2, pressed = null, shift := false, twice := false) -> void:
	var e: InputEventMouse
	if pressed == null:
		e = InputEventMouseMotion.new()
	else:
		e = InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.double_click = twice
	e.shift_pressed = shift
	e.position = at
	table._unhandled_input(e)


func _on_screen(h: String) -> Vector2:
	return table.camera.unproject_position(table.nodes[h].transform.origin)


func _drag(from: Vector2, to: Vector2) -> void:
	_mouse(from, true)
	for i in 5: _mouse(from.lerp(to, (i + 1) / 5.0))
	_mouse(to, false)


## A hand release just above the line used to pin a land across both rows.
func _play_land() -> void:
	table.clear()
	table.focus(0)
	var land := card(0,"hand","land")
	game([land])
	await _settled()
	table._place_hand()
	await _settled()
	var frame := Table.seat_frame(0)
	var point := table.camera.unproject_position(frame * Vector3(-1.15,0,-6.45))
	var submitted := []
	var catch_play := func(h): submitted.append(h)
	table.clicked.connect(catch_play)
	_drag(_on_screen(land.h),point)
	table.clicked.disconnect(catch_play)
	ok(submitted == [land.h], "dragging a land from hand should submit exactly one play")
	var played := land.duplicate()
	played.zone = "battlefield"
	game([played])
	var node: Card = table.nodes[land.h]
	var slot: Vector3 = frame.affine_inverse()*node.goal.origin
	ok(not table._by_hand.has(land.h) and is_equal_approx(slot.z,Table.row_z(3)),"land pinned at release point")
	var saved := played.duplicate()
	saved.at = [-1.15,-6.45,0.0]
	game([saved])
	ok(node.goal.origin.distance_to(frame*slot)<0.1, "old divider position survived a reload")
	await _settled()
	_drag(_on_screen(land.h),table.camera.unproject_position(frame*Vector3(1.4,0,-9.0)))
	slot = frame.affine_inverse()*node.goal.origin
	ok(slot.z-Card.H/2 > Table.DIVIDER, "manual land placement crosses the divider")


func _hands_on() -> void:
	table.clear()
	var a := card(0, "battlefield")
	var b := card(0, "battlefield")
	var aura := card(0, "battlefield", "other", {on = a.h})
	var t1 := card(0, "battlefield", "land", {name = "Forest"})
	var t2 := card(0, "battlefield", "land", {name = "Forest", tapped = true})
	var theirs := card(2, "battlefield")
	var in_hand := card(0, "hand", "creature", {name = "Bear"})
	game([a, b, aura, t1, t2, theirs, in_hand])
	await _settled()
	var got := {clicked = [], asked = [], arranged = []}
	table.clicked.connect(func(h): got.clicked.append(h))
	table.asked.connect(func(h, z): got.asked.append([h, z]))
	table.arranged.connect(func(l): got.arranged += l)
	for c in [a, b, t1, theirs]:
		_mouse(_on_screen(c.h), true)
		_mouse(_on_screen(c.h), false)
	ok(got.clicked == [a.h, b.h, t1.h, theirs.h], "clicks reach %s" % [got.clicked])
	# What is attached sticks out far enough to be clicked on its own.
	got.clicked.clear()
	var strip := table.camera.unproject_position(table.nodes[a.h].goal.origin + Vector3(0, 0, -(Card.H / 2 + 0.2) * table.big))
	_mouse(strip, true)
	_mouse(strip, false)
	ok(got.clicked == [aura.h], "a click on the attached card reaches %s" % [got.clicked])
	# Drag one: it stays there, also when others come.
	var to := table.camera.unproject_position(Vector3(-12, 0, 8))
	_drag(_on_screen(a.h), to)
	ok(table._by_hand.has(a.h), "a dragged card is not laid down")
	for i in 9:
		var c := card(0, "battlefield")
		Forge.cards[c.h] = c
	table.show_state()
	var where: Vector3 = table.nodes[a.h].goal.origin
	ok(Vector2(where.x + 12, where.z - 8).length() < 0.4, "a dragged card lies at %s" % where)
	ok(table.nodes[aura.h].goal.origin.distance_to(where) < 0.8, "what is attached did not come along")
	await get_tree().create_timer(0.5).timeout
	ok(got.arranged.size() == 1 and got.arranged[0].card == a.h and absf(got.arranged[0].x - 0.65) < 0.4, "arranged says %s" % [got.arranged])
	await _settled()
	# Two equal lands make a stack.
	_drag(_on_screen(t1.h), table.camera.unproject_position(Vector3(-10, 0, 11.2)))
	await _settled()
	_drag(_on_screen(t2.h), table.camera.unproject_position(Vector3(-10.2, 0, 11.2)))
	await _settled()
	var apart: Vector3 = table.nodes[t1.h].goal.origin - table.nodes[t2.h].goal.origin
	ok(Vector2(apart.x, apart.z).length() < 0.35 and absf(apart.y) > 0.01, "equal cards do not stack: %s" % apart)
	ok(_off(_angle(table.nodes[t2.h]), 90) < 1.1, "a tapped card does not lie at 90 degrees after moving")
	# A panel opens while you hold a card: letting go still reaches the table.
	var over := Panel.new()
	over.size = Vector2(4000, 4000)
	_mouse(_on_screen(b.h), true)
	_mouse(_on_screen(b.h) + Vector2(30, 0))
	add_child(over)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.position = _on_screen(b.h) + Vector2(30, 0)
	get_viewport().push_input(up, true)
	ok(table._doing == "" and not table.nodes[b.h].held, "a card stays in the hand when a panel opens over it")
	over.free()
	await _settled()
	# Turning by hand never looks like a tap.
	_mouse(_on_screen(b.h), true)
	_mouse(_on_screen(b.h) + Vector2(40, 0))
	for i in 9: table.turn_held(1)
	ok(_off(_angle(table.nodes[b.h]), 0) < 31, "a card can be turned as far as a tapped one")
	_mouse(_on_screen(b.h) + Vector2(40, 0), false)
	# Others' cards stay, the graveyard asks Forge and the card comes back.
	await _settled()
	_drag(_on_screen(theirs.h), to)
	ok(not table._by_hand.has(theirs.h), "you can move the cards of others")
	var before: Vector3 = table.nodes[a.h].goal.origin
	_drag(_on_screen(a.h), table.camera.unproject_position(Table._pile(0, "graveyard")))
	ok(got.asked == [[a.h, "graveyard"]], "the graveyard was asked %s" % [got.asked])
	await get_tree().create_timer(0.9).timeout
	ok(table.nodes[a.h].goal.origin.distance_to(before) < 0.1, "a refused card does not come back")
	# A play from the hand uses the right row, independent of the cursor.
	got.clicked.clear()
	await _settled()
	for i in 90: await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().physics_frame
	_drag(_on_screen(in_hand.h), table.camera.unproject_position(Vector3(-8, 0, 7.5)))
	ok(got.clicked == [in_hand.h], "a hand card dropped on the table is not played: %s" % [got.clicked])
	var played := in_hand.duplicate()
	played.zone = "battlefield"
	Forge.cards[in_hand.h] = played
	table.show_state()
	where = table.nodes[in_hand.h].goal.origin
	ok(not table._by_hand.has(in_hand.h) and where.z < 15.84+Table.DIVIDER-Card.H/2, "a played creature lies at %s" % where)
	# Choose several with a box, tidy everything up.
	await _settled()
	_mouse(table.camera.unproject_position(Vector3(-23, 0, 2.8)), true)
	_mouse(table.camera.unproject_position(Vector3(0, 0, 7)))
	_mouse(table.camera.unproject_position(Vector3(-3, 0, 14.5)))
	_mouse(table.camera.unproject_position(Vector3(-3, 0, 14.5)), false)
	ok(table._chosen.size() > 9, "the box chose %d" % table._chosen.size())
	table.tidy()
	ok(table._by_hand.is_empty() and absf(table.nodes[a.h].goal.origin.z - (15.84 + Table.row_z(0))) < 0.2, "tidying up leaves something")
	# Somebody else has laid a card somewhere.
	var moved := theirs.duplicate()
	moved.at = [3.0, -8.0, 10.0]
	Forge.cards[theirs.h] = moved
	table.show_state()
	where = table.nodes[theirs.h].goal.origin
	ok(where.distance_to(Vector3(9.65, where.y, -7.84)) < 0.1 and _off(_angle(table.nodes[theirs.h]), 170) < 0.5, "a card of the player across lies at %s, %.0f" % [where, _angle(table.nodes[theirs.h])])


## In every window: the whole table is to be seen, and your hand and the panels leave your cards free.
func _windows() -> void:
	table.clear()
	var list := []
	for seat in 4: list += board(seat, 25)
	for i in 9: list.append(card(0, "hand"))
	game(list)
	for size in [Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1080), Vector2i(1280, 800)]:
		get_window().size = size
		await get_tree().process_frame
		await get_tree().process_frame
		var seen := get_viewport().get_visible_rect().size
		await _settled()
		var lowest := 0.0
		var free := Rect2(Vector2(0, table.room_top), seen - Vector2(0, table.room_top))
		for c in list:
			if c.zone == "hand": continue
			var node: Card = table.nodes[c.h]
			for x in [-0.5, 0.5]:
				for z in [-0.5, 0.5]:
					var p := table.camera.unproject_position(node.transform * Vector3(x * Card.W, 0, z * Card.H))
					ok(free.has_point(p), "%s: a card of seat %d is out of sight at %s" % [size, c.seat, p])
					if c.seat == 0: lowest = maxf(lowest, p.y)
		var top := seen.y
		var wide := Vector2(seen.x, 0)
		table._place_hand()
		for card_ in table._hand:
			for x in [-0.5, 0.5]:
				for z in [-0.5, 0.5]:
					var p := table.camera.unproject_position(card_.goal * Vector3(x * Card.W, 0, z * Card.H))
					ok(p.y < seen.y-4, "%s: bottom of hand clipped at %s" % [size,p])
					top = minf(top, p.y)
					wide = Vector2(minf(wide.x, p.x), maxf(wide.y, p.x))
		ok(top >= lowest, "%s: the hand starts at %d, your cards end at %d" % [size, top, lowest])
		ok(wide.x > 430 and wide.y < seen.x - 372, "%s: the hand is under a panel: %s" % [size, wide])
		var one: Vector2 = table.camera.unproject_position(Vector3(0.8, 0, 5)) - table.camera.unproject_position(Vector3(-0.8, 0, 5))
		var far: Vector2 = table.camera.unproject_position(Vector3(0.8, 0, -6)) - table.camera.unproject_position(Vector3(-0.8, 0, -6))
		print("%s: seen as %s, at size 1 your cards are %d wide, across %d, now times %.2f; hand from %d, cards to %d" % [size, seen, one.x, far.x, Table.big, top, lowest])

		# Explicitly check the play view with the automatic reader and right HUD open.
		table.with_hud = true
		for left in [326.0,462.0]:
			table.room_left = left
			table.room_right = 324.0
			var safe := Rect2(left,58,seen.x-left-324,seen.y*(1.0-Table.HAND_SEEN)-58)
			for seat in 4:
				table.focus(seat)
				var view := table._view(false)
				table.camera.transform = view
				var frame := Table.seat_frame(seat)
				for x in [-12.4,12.4]:
					for z in [0.0,-14.0]:
						var corner := table.camera.unproject_position(frame*Vector3(x,0,z))
						ok(safe.has_point(corner), "mat %d clipped by HUD at %s on %s" % [seat,corner,size])
				var mid := table.camera.unproject_position(frame*Vector3(0,0,-7))
				ok(absf(mid.x-safe.get_center().x)<5, "mat off centre at %s" % mid)
			table.focus(0)
			table.camera.transform = table._view(false)
			for hovered in ["",table._hand.front().handle,table._hand.back().handle]:
				table.hover = hovered
				table._place_hand()
				for held in table._hand:
					for x in [-0.5,0.5]:
						for z in [-0.5,0.5]:
							var v := table.camera.unproject_position(held.goal*Vector3(x*Card.W,0,z*Card.H))
							ok(v.y<seen.y-4 and v.x>left and v.x<seen.x-324,"hand clipped at %s on %s" % [v,size])
		# With either end card raised, every card can still be reached along the row.
		for raised in [table._hand.front(),table._hand.back()]:
			table.hover = raised.handle
			table._place_hand()
			var row := table._hand_row()
			for i in table._hand.size():
				var left: float = table._hand_x(i,row.height,row)-row.height*Card.W/Card.H*0.5
				var at := Vector2(seen.x*0.5+left+2.0,seen.y-20.0)
				ok(table._under(at)==table._hand[i],"raised card blocks hand card %d on %s" % [i,seen])
		table.hover = ""
		table.focus(-1)
		table.room_left = 446.0
		table.room_right = 392.0
		table.with_hud = false

	# Seven cards beside the open reader should expose their full faces and costs.
	table.clear()
	table.with_hud = true
	table.room_left = 462
	table.room_right = 324
	table.focus(0)
	var seven := []
	for i in 7: seven.append(card(0,"hand"))
	game(seven)
	await _settled()
	table._place_hand()
	var prev := table.room_left
	for node in table._hand:
		var l := table.camera.unproject_position(node.goal*Vector3(-Card.W/2,0,0))
		var r := table.camera.unproject_position(node.goal*Vector3(Card.W/2,0,0))
		ok(l.x > prev, "hand covers the previous card's mana cost")
		prev = r.x
	ok(prev < get_viewport().get_visible_rect().size.x-table.room_right,"last hand card behind the turn panel")


func _camera_controls() -> void:
	table.clear()
	table.focus(0)
	var creature := card(0,"battlefield","creature")
	var hand := card(0,"hand")
	game([creature,hand])
	await _settled()
	var initial := table.camera.transform
	var motion := InputEventMouseMotion.new()
	motion.button_mask = MOUSE_BUTTON_MASK_MIDDLE
	motion.relative = Vector2(90,-115)
	motion.position = Vector2(800,430)
	table._unhandled_input(motion)
	await _settled()
	ok(is_equal_approx(table._pitch,47) and absf(table._yaw)>0.5,"middle-drag did not orbit")
	ok(table._under(_on_screen(creature.h))==table.nodes[creature.h],"rotated card cannot be picked")
	var h: Card = table.nodes[hand.h]
	var face := (table.camera.basis.inverse()*h.goal.basis).orthonormalized()
	ok(face.is_equal_approx(Basis(Vector3.RIGHT,PI/2)),"hand rolled with orbit")
	var start := table._ground(motion.position)
	motion.relative = Vector2(60,-37)
	motion.position += motion.relative
	motion.button_mask = MOUSE_BUTTON_MASK_RIGHT
	table._unhandled_input(motion)
	await _settled()
	ok(start.distance_to(table._ground(motion.position))<0.05,"pan did not follow the pointer after rotation")
	var wheel := InputEventMouseButton.new()
	wheel.position = motion.position
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	var old := table._distance
	table._unhandled_input(wheel)
	await _settled()
	ok(table._distance<old and start.distance_to(table._ground(wheel.position))<0.05,"zoom lost its anchor")
	motion.shift_pressed = true
	motion.relative = Vector2(-300,500)
	table._unhandled_input(motion)
	ok(is_equal_approx(table._pitch,90.0),"Shift + right-drag should reach overhead")
	var pivot := table._pivot
	table.move_view(Vector2(1,0),0.05)
	ok((table._pivot-pivot).normalized().dot(table._view(false).basis.x)>0.999,"strafe ignores camera rotation")
	table.orbit(Vector2(0,-1000))
	ok(is_equal_approx(table._pitch,Table.MIN_PITCH),"low angle unbounded")
	table.focus(0)
	ok(table._view(false).is_equal_approx(initial),"F2 did not restore the original view")


func seat_color(seat: int) -> Color:
	return Table.seat_color(seat)


func _reader_filter() -> void:
	var reader = preload("res://src/hud_reader.gd").new(self)
	add_child(reader)
	reader.preview_mode = 0
	reader.duration = 3.0
	reader.receive({plays=[{event=1,seat=0,kind="cast"},{event=2,seat=0,kind="land"},{event=3,seat=0,kind="ability"}]})
	ok(reader.shown.is_empty() and reader.history.size()==3,"own plays should only enter history")
	reader.receive({plays=[{event=4,seat=2,kind="cast"},{event=5,seat=0,kind="cast"}]})
	ok(reader.shown.get("event")==4,"local play displaced an opponent preview")
	reader.recent()
	ok(reader.shown.get("event")==5,"own play missing from manual review")
	reader.dismiss()
	reader.receive({plays=[
		{event=6,seat=1,kind="land",card={name="Forest",basicLand=true}},
		{event=7,seat=2,kind="land",card={name="Wastes",type="Basic Land"}},
		{event=8,seat=3,kind="land",card={name="Snow-Covered Island",type="Basic Snow Land — Island"}}]})
	ok(reader.shown.is_empty() and reader.history.size()==8,"basic lands should only appear in history")
	reader.receive({plays=[{event=9,seat=1,kind="land",card={name="Temple Garden",type="Land — Forest Plains"}}]})
	ok(reader.shown.get("event")==9,"nonbasic Forest lost its preview")
	reader.dismiss()
	reader.preview_mode = 1
	reader.receive({plays=[{event=10,seat=2,kind="land",card={name="Bojuka Bog",basicLand=false}}]})
	ok(reader.shown.is_empty(),"No lands still showed a land")
	reader.receive({plays=[{event=11,seat=2,kind="ability",h="trigger",text="Draw",targets=[]}]})
	reader.delay = 0.45
	reader.receive({plays=[{event=12,seat=2,kind="ability",h="trigger",text="Draw",targets=[]}]})
	ok(reader.shown.get("event")==12 and reader.delay<0.5,"duplicate trigger reset the timer")
	reader.dismiss()
	reader.preview_mode = 2
	reader.receive({plays=[{event=13,seat=1,kind="ability",targets=[0]}]})
	ok(reader.shown.is_empty(),"Spells only showed an ability")
	reader.receive({plays=[{event=14,seat=3,kind="cast",targets=[2]}]})
	ok(reader.shown.get("event")==14,"Spells only missed a spell")
	reader.dismiss()
	reader.preview_mode = 3
	reader.receive({plays=[{event=15,seat=3,kind="cast",targets=[2]}]})
	ok(reader.shown.is_empty(),"Targets me showed an unrelated spell")
	reader.receive({plays=[{event=16,seat=1,kind="ability",targets=[0.0]}]})
	ok(reader.shown.get("event")==16,"ability targeting you was ignored")
	reader.dismiss()
	reader.preview_mode = 0
	var mine := card(0,"battlefield","creature")
	Forge.cards[mine.h] = mine
	reader.receive({plays=[{event=17,seat=2,kind="ability",targets=[mine.h]},{event=18,seat=3,kind="cast"}]})
	ok(reader.shown.get("event")==17,"spell displaced a direct target")
	reader.recent()
	reader.step(1)
	ok(reader.shown.get("event")==17 and reader.pinned,"manual history navigation")
	reader.free()


## The notes for the panel at the end.
func _tale() -> void:
	game([card(0, "hand")])
	var hud := Hud.new()
	hud.table = table
	add_child(hud)
	var tale = hud.end.tale
	for turn in [1, 1, 2, 3]:
		Forge.state.turn = turn
		Forge.state.players[2].life = 40 - turn * 20
		Forge.state.players[2].lost = turn > 1
		tale.note(Forge.state)
	ok(tale.tale.size() == 3, "one row for every turn, not %d" % tale.tale.size())
	ok(tale.out(2) == 2 and tale.out(1) == 0, "the turn a player went out")
	ok(tale.tale[-1].life[2] == 0, "life below nothing in the chart")
	ok(hud.end._why("due to accumulation of 21 damage from generals") == "21 damage from one commander", "the reason in plain words")
	ok(hud.end._why("due to effect of spell 'Door to Nothingness'") == "effect of spell 'Door to Nothingness'", "a reason without its own words")
	hud.sheet.open("view")
	ok(hud.sheet.panel.get_combined_minimum_size().y < 810, "View settings fit the viewport")
	hud.sheet.close()
	var feed = hud.feed
	Forge.state.players[2].life = 40
	Forge.state.players[2].lost = false
	feed.add(["Start"], [])
	Forge.state.players[2].life = 34
	feed.add(["First hit"], [])
	Forge.state.turn += 1
	feed.add(["Next turn"], [])
	feed.toggle()
	feed._previous.pressed.emit()
	ok(feed._changes.text.contains("-6 (34)") and feed._all.get_child_count() == 2, "Review a turn and its life changes")
	Forge.state.players[1].life = 42
	feed.add(["Gain"], [])
	ok(feed._changes.text.contains("-6 (34)"), "Keep previous turn while live play advances")
	feed._live.pressed.emit()
	ok(feed._changes.text.contains("+2 (42)") and feed._all.get_child_count() == 2, "Return to latest turn")
	feed.toggle()
	hud.follow_turn = true
	Forge.state.active = 2
	hud._follow_player()
	ok(table.focus_seat == 2, "Follow active mat")
	for player in 4:
		table.focus(player)
		var view := table._view(false)
		ok(view.basis.x.dot(Table.seat_frame(player).basis.x) > 0.999, "Face the focused player's cards upright")
	var data := hud.report_state()
	ok(not data.has("token") and not data.players[0].has("name") and data.battlefield.is_empty(), "Reports omit player names and hand contents")
	table.focus(3)
	hud._follow_player()
	ok(table.focus_seat == 3, "Manual focus lasts through the turn")
	Forge.state.prompt.kind = "Block"
	hud._follow_player()
	ok(table.focus_seat == 0, "Return to blockers")
	hud.follow_turn = false
	# Tab shows the whole table for as long as it is held.
	table.focus(0)
	table.orbit(Vector2(40, -50))
	table.move_view(Vector2.RIGHT, 0.1)
	var saved := table.save_view()
	for down in [true, false]:
		var tab := InputEventKey.new()
		tab.keycode = KEY_TAB
		tab.pressed = down
		Input.parse_input_event(tab)
		Input.flush_buffered_events()
		hud._look_up()
		ok(table.focus_seat == (-1 if down else 0), "Tab %s" % ("shows all four mats" if down else "goes back to your mat"))
	ok(saved == table.save_view(), "Tab restores pan, tilt and zoom")
	hud.free()


# ---- Pictures ----

func _load_pictures() -> void:
	var folder := OS.get_environment("VC_PICS")
	if folder == "": return
	for f in DirAccess.get_files_at(folder):
		var image := Image.load_from_file(folder.path_join(f))
		if image and _pics.size() < 40:
			image.generate_mipmaps()
			Forge._pictures["/img/" + f] = ImageTexture.create_from_image(image)
			_pics.append("/img/" + f)


## A made-up game from the first turn to the last, for the panel at the end.
func _story(hud, last: int, lost: Array) -> void:
	var life := [40, 40, 40, 40]
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	for turn in range(1, last + 1):
		for seat in 4:
			if life[seat] > 0 and turn > 4 and rng.randf() < 0.5: life[seat] += rng.randi_range(-7, 2)
			if lost[seat] == turn: life[seat] = -2
			Forge.state.players[seat].life = life[seat]
			Forge.state.players[seat].lost = lost[seat] > 0 and turn >= lost[seat]
		if lost[0] == 0: life[0] = maxi(life[0], 6)
		Forge.state.turn = turn
		hud.end.tale.note(Forge.state)
		hud.end.played({kind = "cast", seat = turn % 4, h = ""})


func _recap(folder: String, scene: String) -> void:
	game(board(0, 12) + board(2, 12), {phase = "Main phase, precombat"})
	var hud := Hud.new()
	hud.table = table
	add_child(hud)
	for i in 4: Forge.state.players[i].name = ["Hanna", "Rowan", "Sage", "Iris"][i]
	_story(hud, 38, [0, 21, 38, 33] if scene == "won" else [27, 21, 0, 0])
	hud.end._fates = {Rowan = "Sage hit for lethal damage.", Iris = "Tried to draw from an empty library.", Hanna = "21 damage from one commander."}
	if scene == "won": Forge.state.merge({over = true, winner = "Hanna"}, true)
	hud.show_state({})
	await get_tree().create_timer(1.6).timeout
	var mouse := InputEventMouseMotion.new()
	mouse.position = Vector2(430, 60)
	hud.end.tale._gui_input(mouse)
	for i in 3: await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [folder, scene])
	hud.queue_free()


func _picture(folder: String, scene: String) -> void:
	table.clear()
	var list := []
	var more := {}
	table.quality(0 if scene == "low" else 2)
	table.playing = scene != "menu"
	if scene == "table":
		game([], {phase="Main phase, precombat"})
		await get_tree().create_timer(1.8).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [folder,scene])
		return
	if scene in ["won", "out"]:
		await _recap(folder, scene)
		return
	var n: int = {mat = 6, few = 9, full = 20, crowd = 40, fight = 16, menu = 6, low = 16}.get(scene, 12)
	for seat in 4: list += board(seat, n)
	for i in 7: list.append(card(0, "hand"))
	var mine := list.filter(func(c): return c.zone == "battlefield" and c.seat == 0 and c.kind == "creature" and not c.get("token", false))
	mine[0].counters = "P1P1 x3, Charge x2"
	list.append(card(0, "battlefield", "other", {on = mine[0].h}))
	list.append(card(2, "battlefield", "creature", {cmd = 1, owner = 3, pt = "7/7"}))
	if scene == "fight":
		mine[1].dmg = 2
		var who := 1
		for c in list:
			if c.zone == "battlefield" and c.seat == 0 and c.kind == "creature" and who < 4:
				c.attacks = str(who)
				c.tapped = true
				who += 1
		var spell := card(1, "stack", "other")
		list.append(spell)
		more = {active = 0, stack = [{h = spell.h, item = 1, text = "", targets = [mine[1].h]}]}
	more.phase = "Main phase, precombat"
	game(list, more)
	if scene in ["mat","angled","reverse","overhead"]:
		table.focus(0)
		table._view(false)
		if scene == "angled": table.orbit(Vector2(86,-114))
		if scene == "reverse": table.orbit(Vector2(PI/0.006,-160))
		if scene == "overhead": table.angle(90)
	for seat in 4:
		Forge.state.players[seat].tax = [2, 4] if seat % 2 == 0 else [2]
	table.show_state()
	await get_tree().create_timer(3.0).timeout
	if scene == "fight":
		Forge.state.players[2].life = 33
		table.show_state()
		table.fx.flourish(table.nodes[mine[0].h].position, Table.seat_color(0))
		await get_tree().create_timer(0.3).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [folder, scene])
	# How long one picture takes, for the graphics card and for the processor.
	var view := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(view, true)
	var gpu := 0.0
	var cpu := 0.0
	for i in 60:
		await get_tree().process_frame
		if i >= 20:
			gpu += RenderingServer.viewport_get_measured_render_time_gpu(view) / 40
			cpu += (RenderingServer.viewport_get_measured_render_time_cpu(view) + RenderingServer.get_frame_setup_time_cpu()) / 40
	print("picture %s: graphics %.1f ms, processor %.1f ms, %d draws, %d frames a second" % [scene, gpu, cpu, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), Engine.get_frames_per_second()])


# ---- A running game ----

func _real(at: Vector2, pressed = null, twice := false) -> void:
	var e: InputEventMouse
	if pressed == null:
		e = InputEventMouseMotion.new()
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if _down else 0
	else:
		e = InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = pressed
		e.double_click = twice
		_down = pressed
	e.position = at
	e.global_position = at
	Input.parse_input_event(e)
	await get_tree().process_frame
	await get_tree().process_frame


var _down := false


func _real_drag(from: Vector2, to: Vector2, shot := "") -> void:
	await _real(from)
	await _real(from, true)
	for i in 8:
		await _real(from.lerp(to, (i + 1) / 8.0))
	if shot != "":
		await get_tree().create_timer(0.4).timeout
		await _shoot(shot)
	await _real(to, false)
	await get_tree().create_timer(0.8).timeout


func _shoot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/hands_%s.png" % [OS.get_environment("VC_SHOTS").get_slice(",", 0), name])


## The game plays by itself (test.gd). As soon as you have a few permanents, the mouse moves them.
func _by_real_mouse() -> void:
	var main: Node = load("res://main.tscn").instantiate()
	add_child(main)
	table = main.table
	var said := {asked = 0, arranged = 0}
	table.asked.connect(func(_h, _z): said.asked += 1)
	table.arranged.connect(func(l): said.arranged += l.size())
	var mine := func() -> Array: return Forge.cards.values().filter(func(c): return c.zone == "battlefield" and int(c.seat) == 0 and table._movable(table.nodes[c.h]) == c.h) if table.playing else []
	var twins := func() -> bool:
		var names: Array = mine.call().map(func(c): return c.name)
		return names.any(func(n): return names.count(n) > 1)
	var from := Time.get_ticks_msec()
	while mine.call().size() < 5 or not twins.call() and Time.get_ticks_msec() - from < 60000:
		await get_tree().create_timer(0.3).timeout
	await get_tree().create_timer(1.0).timeout
	var at := func(h: String) -> Vector2: return table.camera.unproject_position(table.nodes[h].position)
	var free := func(h: String) -> bool: return table.nodes.has(h) and table._under(at.call(h)) == table.nodes[h]
	var spot := func(x: float, z: float) -> Vector2: return table.camera.unproject_position(Vector3(x, 0, z))
	var where := func(h: String) -> Vector2: return Vector2(table.nodes[h].goal.origin.x, table.nodes[h].goal.origin.z)
	var a := ""
	for c in mine.call():
		if free.call(c.h) and (a == "" or mine.call().filter(func(d): return d.name == c.name).size() == 1): a = c.h
	await _real_drag(at.call(a), spot.call(-6.0, 6.0), "drag")
	ok(table._by_hand.has(a) and where.call(a).distance_to(Vector2(-6, 6)) < 0.9, "mouse: the card lies at %s, moved %s" % [where.call(a), table._by_hand.has(a)])
	# Two equal cards on each other, if there are two.
	var pair := []
	for c in mine.call():
		for d in mine.call():
			if pair.is_empty() and c.h != d.h and c.name == d.name and free.call(c.h) and c.h != a and d.h != a: pair = [c.h, d.h]
	if pair.is_empty():
		print("mouse: no two equal cards to stack")
	else:
		await _real_drag(at.call(pair[0]), spot.call(-2.5, 6.6))
		var second := ""
		for c in mine.call():
			if c.h != pair[0] and c.name == Forge.cards.get(pair[0], {}).get("name", "") and free.call(c.h): second = c.h
		if second == "":
			print("mouse: the second equal card is covered")
		else:
			await _real_drag(at.call(second), spot.call(-2.3, 6.5), "stack")
			ok(where.call(pair[0]).distance_to(where.call(second)) < 0.4, "mouse: equal cards do not stack: %s %s" % [where.call(pair[0]), where.call(second)])
			print("mouse: stacked %s" % Forge.cards[second].name)
	await _real_drag(spot.call(-5.2, 0.1), spot.call(6.0, 7.6), "box")
	ok(table._chosen.size() > 1, "mouse: the box chose %d" % table._chosen.size())
	print("mouse: the box chose %d" % table._chosen.size())
	await _real_drag(at.call(a), spot.call(5.5, 0.3)) # a click on nothing afterwards lets go of them
	var before: Vector2 = where.call(a)
	var g := table.camera.unproject_position(Table._pile(0, "graveyard"))
	table._chosen.clear()
	var under := table._under(at.call(a))
	print("mouse: to the graveyard with %s, on top at its place: %s, zone there: %s" % [table.nodes[a].info.name, under.info.name if under else "nothing", table.zone_at(g)])
	await _real_drag(at.call(a), g)
	ok(said.asked > 0, "mouse: the graveyard was not asked")
	await get_tree().create_timer(1.0).timeout
	if table.nodes.has(a) and table.nodes[a].info.zone == "battlefield":
		ok(where.call(a).distance_to(before) < 0.9, "mouse: a refused card lies at %s, not %s" % [where.call(a), before])
	await _shoot("before_tidy")
	await _real(spot.call(0.5, 0.1), true, true)
	await _real(spot.call(0.5, 0.1), false)
	await get_tree().create_timer(1.0).timeout
	ok(table._by_hand.is_empty(), "mouse: a double click on the cloth does not tidy up")
	await _shoot("tidy")
	print("mouse: %d wrong, asked %d, arranged %d" % [bad, said.asked, said.arranged])
