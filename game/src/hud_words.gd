extends RefCounted
## Turns what Forge says into short, plain words. No rules in here.

const STEPS := {"Untap step": 0, "Upkeep step": 1, "Draw step": 2, "Main phase, precombat": 3, "Beginning of Combat Step": 4,
	"Declare Attackers Step": 4, "Declare Blockers Step": 5, "First Strike Damage Step": 6, "Combat Damage Step": 6, "End of Combat Step": 6,
	"Main phase, postcombat": 7, "End step": 8, "Cleanup step": 8}
const NAMES := {"Untap step": "untap", "Upkeep step": "upkeep", "Draw step": "draw", "Main phase, precombat": "main phase 1",
	"Beginning of Combat Step": "combat begins", "Declare Attackers Step": "attack", "Declare Blockers Step": "block",
	"First Strike Damage Step": "first strike", "Combat Damage Step": "damage", "End of Combat Step": "combat ends",
	"Main phase, postcombat": "main phase 2", "End step": "end of turn", "Cleanup step": "clean up"}

static var _number: RegEx
static var _note: RegEx


static func phase(name: String) -> String:
	return NAMES.get(name, name.to_lower().replace(" step", ""))


## Without Forge's notes for programmers: card numbers, lists in brackets, its own status lines.
static func clean(text: String) -> String:
	if _number == null:
		_number = RegEx.create_from_string(" ?\\((\\d+)\\)")
		_note = RegEx.create_from_string("\\s*\\[(?:[A-Z][\\w' \\-]*:.*)?\\]\\s*$")
	var out := []
	for line in text.replace("\r", "").split("\n"):
		var l := _note.sub(_number.sub(line, "", true), "").strip_edges()
		while l.contains("  "): l = l.replace("  ", " ")
		l = l.trim_suffix(" -")
		if l == "" or l.begins_with("Turn: ") or l.begins_with("Phase: ") or l.begins_with("Priority: ") or l.begins_with("Stack: ") or l.begins_with("Parent Targeted:"):
			continue
		if not l in out:
			out.append(l.replace("[", "").replace("]", "").replace("card(s)", "cards").replace(" 1 cards", " 1 card"))
	return "\n".join(out)


static func name_of(seat: int) -> String:
	var players: Array = Forge.state.get("players", [])
	return "" if seat < 0 or seat >= players.size() else "You" if seat == 0 else str(players[seat].name)


static func card_name(h) -> String:
	return str(Forge.cards.get(h, {}).get("name", ""))


## What waits on the stack, whole.
static func stack_item(item: Dictionary) -> String:
	var text := clean(str(item.get("text", "")))
	var name := card_name(item.get("h", ""))
	if name != "" and not text.begins_with(name):
		text = name + (": " + text if text != "" else "")
	var aims := aimed(item)
	return text + ("\nAimed at " + aims + "." if aims != "" else "")


## The local player is seat zero. Card handles can also point to spells on the stack.
static func targets_us(item: Dictionary) -> bool:
	for target in item.get("targets",[]):
		if target is String:
			if int(Forge.cards.get(target,{}).get("seat",-1)) == 0: return true
		elif target != null and int(target) == 0:
			return true
	return false


static func aimed(item: Dictionary) -> String:
	var out := []
	for t in item.get("targets", []):
		if t is String:
			if card_name(t) != "": out.append(card_name(t))
		elif t != null:
			out.append("you" if int(t) == 0 else name_of(int(t)))
	return ", ".join(out)


## The card a question is about: the longest name of a card in play that its text holds. Empty when there is none.
static func about(text: String) -> String:
	var best := ""
	var length := 3
	for h in Forge.cards:
		var c: Dictionary = Forge.cards[h]
		var n := str(c.get("name", ""))
		if n.length() > length and c.has("img") and text.contains(n):
			best = h
			length = n.length()
	return best


static func count(field: String) -> int:
	var n := 0
	for h in Forge.cards:
		var c: Dictionary = Forge.cards[h]
		if c.has(field) and int(c.seat) == 0: n += 1
	return n


## The question in plain words, and what each button does. A button without a name is not shown.
static func question(s: Dictionary, p: Dictionary) -> Dictionary:
	var kind := str(p.get("kind", "wait"))
	var raw := str(p.get("text", ""))
	var q := {text = clean(raw), sub = "", ok = str(p.get("ok", "")), cancel = str(p.get("cancel", "")), turn = "", ok_tip = "", about = "", defender = ""}
	var mine: bool = int(s.get("active", -1)) == 0
	var stack: Array = s.get("stack", [])
	if q.cancel == "End Turn": q.cancel = ""
	match kind:
		"PassPriority":
			q.cancel = ""
			q.turn = "End turn" if mine else "Skip this turn"
			if not stack.is_empty():
				var top: Dictionary = stack[0]
				var who := name_of(int(top.get("seat", -1)))
				q.text = (who + ": " if who != "" else "") + stack_item(top)
				q.sub = "Answer with a card, or let it happen?" if int(top.get("seat", -1)) != 0 else "Add something, or let it happen?"
				q.ok = "Pass priority"
				q.about = str(top.get("h", ""))
			elif mine:
				q.text = "Play a card, or go on."
				q.ok = "Next step"
				q.ok_tip = "On to the next step of your turn"
			else:
				q.text = "You may answer with a card."
				q.ok = "Pass priority"
		"ConfirmMulligan":
			q.ok = "Keep this hand"
			q.cancel = "New hand"
		"LondonMulligan":
			q.sub = "Click cards in your hand."
			q.ok = "Done"
		"Attack":
			var n := count("attacks")
			if raw.contains("Select creatures to attack "):
				q.defender = clean(raw.get_slice("to attack ", 1).get_slice(" or select", 0))
				q.text = "Who attacks %s? Click your creatures." % q.defender
			q.ok = "Attack with %d" % n if n > 0 else "No attack"
			q.cancel = {"Alpha Strike": "Attack with all", "Call Back": "Call them back"}.get(q.cancel, q.cancel)
		"Block":
			var n := count("blocks")
			if raw.contains("Select creatures to block "):
				var who := clean(raw.get_slice("to block ", 1).get_slice(" or select", 0))
				q.text = "Who blocks %s? Click your creatures." % who
				q.sub = "Select an attacker in the combat list, then click a blocker."
				q.about = about(who)
			q.ok = "Block with %d" % n if n > 0 else "No block"
		"PayManaOfCostPayment", "PayMana":
			if q.ok == "Auto": q.ok = "Pay for me"
			for l: String in q.text.split("\n"):
				if l.begins_with("Pay Mana Cost:"):
					var what := clean(raw.get_slice("\n", 0).get_slice(" - ", 0))
					q.text = "Pay %s%s" % [l.trim_prefix("Pay Mana Cost:").strip_edges(), ": " + what.trim_prefix("Pay ") if what.begins_with("Pay ") else " for " + what]
					q.sub = "Click lands and other cards that make mana."
		"Confirm":
			if raw.begins_with("Looking at cards in"): q.ok = "I have seen them"
			elif raw.contains("its owner may put it into the command zone"):
				q.text = "%s: back to the command zone?" % clean(raw.get_slice(": If a commander", 0))
				q.sub = "From there you can cast it again, for 2 more mana each time."
		"SelectTargets", "SelectCardsFromList", "SelectEntitiesFromList":
			var n: int = p.get("chosen", []).size()
			for o in p.get("items", []) + p.get("more", []): if o.get("on", false): n += 1
			if q.ok == "OK": q.ok = "Done (%d chosen)" % n if n > 0 else "Done"
	if q.about == "":
		q.about = about(raw)
	return q


## How many a choice wants, in words.
static func how_many(p: Dictionary) -> String:
	var low := int(p.get("min", 0))
	var high := int(p.get("max", 0))
	var n: int = p.get("options", []).size()
	if p.get("ordered", false) and low == n and n > 1: return "Click them in the order you want."
	if low == high: return "Choose one." if low == 1 else "Choose %d." % low
	if low == 0: return "Choose one, or none." if high == 1 else "Choose as many as you like." if high >= n else "Choose up to %d." % high
	return "Choose %d or more." % low if high >= n else "Choose %d to %d." % [low, high]


## Is this line of the log worth a place among the recent plays?
static func is_play(line: String) -> bool:
	if line.contains(" deals ") and line.contains(" damage to ") and line.length() < 130 and not line.begins_with("When") or line.begins_with("Welcome back") or line.begins_with("Revealed: ") or line.begins_with("Forge "):
		return true
	for p in Forge.state.get("players", []):
		if line.begins_with(str(p.name) + " "):
			var does := line.substr(str(p.name).length() + 1).get_slice(" ", 0)
			return not does in ["picked", "didn't"]
	return false
