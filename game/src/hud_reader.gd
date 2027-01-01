extends PanelContainer
## Per-seat history. Never infer a face from an old handle or from another player's hand.
const Words := preload("res://src/hud_words.gd")
signal inspected
var hud
var history: Array = []
var shown := {}
var live := {}
var latest := 0
var pinned := false
var delay := 0.0
const FILTERS := ["Standard","No lands","Spells only","Targets me"]
var preview_mode := 0
var duration := 3.0
var fraction := 0.65
var hold_ai := false
var owns_pause := false
var _pause_busy := false
var _rules := false
var _back := false
var _pic := UI.face("",Vector2.ZERO)
var _title := UI.title("",23,UI.TEXT)
var _meta := UI.label("",15,UI.GOLD)
var _body := UI.rich(20)
var _row := HBoxContainer.new()
var _pin: Button
var _flip: Button
var _mode: Button
var _older: Button
var _newer: Button
var _edge := UI.box(Color("0b101bf9"),UI.GOLD,13,8)
var _token := 0


func _init(owner_hud) -> void:
	hud = owner_hud
	visible = false
	_edge.set_border_width_all(2)
	add_theme_stylebox_override("panel",_edge)
	var v := VBoxContainer.new()
	add_child(v)
	v.add_theme_constant_override("separation",4)
	for l in [_meta,_title]:
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		v.add_child(l)
	for c in [_pic,_body]:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
		v.add_child(c)
	_body.fit_content = false
	_body.scroll_active = true
	_body.mouse_filter = MOUSE_FILTER_STOP
	_body.focus_mode = Control.FOCUS_NONE
	v.add_child(_row)
	_older = _button("‹",func(): step(1))
	_newer = _button("›",func(): step(-1))
	_mode = _button("Rules",func(): _rules = not _rules; pin(true); _refresh())
	_flip = _button("Flip",func(): _back = not _back; _rules = false; pin(true); _paint())
	_pin = _button("Pin",func(): pin(not pinned))
	_button("Close",dismiss)

func _ready() -> void:
	preview_mode = clampi(int(Forge.kept("preview_mode",0)),0,FILTERS.size()-1)
	duration = float(Forge.kept("read_seconds",3.0))
	fraction = float(Forge.kept("read_size",0.65))
	hold_ai = bool(Forge.kept("read_pause",false))

func _button(t: String, cb: Callable) -> Button:
	var b := UI.button(t,cb)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size",15)
	for x in ["normal","hover","pressed"]:
		b.add_theme_stylebox_override(x,UI.box(Color("1c283b") if x=="normal" else Color("304260"),Color.TRANSPARENT,6,6))
	_row.add_child(b)
	return b

func reset() -> void:
	history.clear()
	live.clear()
	latest = 0
	owns_pause = false
	dismiss()

func dismiss() -> void:
	shown = {}
	pinned = false
	visible = false
	delay = 0.0
	_token += 1
	_pause_check()

func pin(on: bool) -> void:
	pinned = on
	_pin.text = "Unpin" if pinned else "Pin"
	if not on: delay = INF if duration < 0 else maxf(2,duration)

func _hand_handles() -> Array:
	# Forge supplies our hand in the same order used by Table._place_hand.
	var result := []
	for c in Forge.cards.values():
		if c.get("zone")=="hand" and int(c.get("seat",-1))==0: result.append(c.h)
	return result


func inspect(h: String) -> void:
	var c: Dictionary = Forge.cards.get(h,{})
	if c.is_empty() or c.get("down",false): return
	var hand: bool = c.zone=="hand" and int(c.seat)==0
	if not hand and c.zone not in ["battlefield","command","graveyard","exile"]: return
	open_event({kind="inspect",h=h,seat=c.seat,card=c,hand=hand},true)
	inspected.emit()


func step(by: int) -> void:
	if shown.get("hand",false):
		var cards := _hand_handles()
		var index := cards.find(shown.h)
		if index<0:
			dismiss()
			return
		var next := index-by # left arrow is +1 for the reverse-chronological play log
		if next>=0 and next<cards.size():
			var rules := _rules
			inspect(cards[next])
			if rules:
				_rules = true
				_refresh()
		return
	if history.is_empty(): return
	var i := history.find(shown)
	open_event(history[clampi(i + by,0,history.size()-1)],true)

func recent() -> void:
	if history.is_empty():
		hud.say("No public plays yet. Select Hand to review your cards.")
	else: open_event(history.front(),true)

func stack_event(item: Dictionary) -> void:
	var id := int(item.get("id",-1))
	for e in history:
		if id >= 0 and e.get("id",-2) == id:
			open_event(e,true)
			return
	var e := item.duplicate(true)
	e.card = Forge.cards.get(item.get("h",""),{})
	e.kind = "cast" if e.get("spell",false) else "ability"
	open_event(e,true)

func set_filter(mode: int) -> void:
	preview_mode = mode
	Forge.keep("preview_mode",mode)
	if not pinned and not shown.is_empty() and _priority(shown)==0: dismiss()


static func _basic(c: Dictionary) -> bool:
	if c.has("basicLand"): return bool(c.basicLand)
	# Older hosts send only the type line. Forest is also a subtype on nonbasic lands.
	var words := str(c.get("type","")).to_lower().split(" ",false)
	if not words.is_empty(): return "basic" in words and "land" in words
	var name := str(c.get("name","")).trim_prefix("Snow-Covered ")
	return name in ["Plains","Island","Swamp","Mountain","Forest","Wastes"]


func _priority(e: Dictionary) -> int:
	if int(e.get("seat",-1)) <= 0: return 0
	var kind := str(e.get("kind",""))
	if kind == "land" and (_basic(e.get("card",{})) or preview_mode != 0): return 0
	if preview_mode == 2 and kind != "cast": return 0
	if e.get("personal",false): return 4
	if preview_mode == 3: return 0
	return 3 if kind=="cast" else 2 if kind=="ability" else 1


func receive(update: Dictionary) -> void:
	var s: Dictionary = Forge.state
	live.clear()
	for item in s.get("stack",[]): live[int(item.get("id",-1))] = item
	var candidate := {}
	for e in update.get("plays",[]):
		if not e is Dictionary or not e.get("card",{}) is Dictionary or not e.get("targets",[]) is Array: continue
		var serial := int(e.get("event",0))
		if serial <= latest: continue
		latest = serial
		e.aim = Words.aimed(e)
		e.personal = Words.targets_us(e)
		e.turn = int(s.turn)
		history.push_front(e)
		if history.size()>128: history.pop_back()
		# Filtering happens only after history recording, including for basic lands.
		var rank := _priority(e)
		if rank > 0 and (candidate.is_empty() or rank >= _priority(candidate)): candidate=e
	if shown.get("hand",false) and shown.h not in _hand_handles(): dismiss()
	if not shown.is_empty(): _caption()
	if s.over:
		dismiss()
		return
	if duration == 0 or candidate.is_empty() or pinned: return
	if duration < 0 and not shown.is_empty(): return
	if update.get("full",false) and not live.has(int(candidate.get("id",-2))): return
	if visible and get_global_rect().has_point(get_global_mouse_position()): return
	if delay > 0.0 and _priority(shown)>_priority(candidate): return
	# Identical triggers in a burst must not continually restart the reading timer.
	if candidate.kind=="ability" and shown.get("kind")=="ability" and candidate.has("h") and shown.get("h")==candidate.h and shown.get("text")==candidate.get("text") and shown.get("targets")==candidate.get("targets"):
		shown = candidate
		_caption()
		return
	open_event(candidate,false)

func open_event(e: Dictionary, locked: bool) -> void:
	shown = e
	_rules = false
	_back = false
	pin(locked)
	delay = duration if duration > 0 else INF
	_paint()

func _caption() -> void:
	var seat := int(shown.get("seat",-1))
	var c: Dictionary = shown.get("card",{})
	var active: bool = live.has(int(shown.get("id",-2)))
	var who := Words.name_of(seat)
	var verb: String = {"cast":"Spell","ability":"Ability","land":"Land","inspect":"Inspect"}.get(shown.get("kind",""),"Card")
	var status := "On stack" if active else "Turn %d" % int(shown.get("turn",Forge.state.get("turn",0)))
	if shown.get("kind")!="inspect" and not active: status = "Recent  ·  "+status
	var target := str(shown.get("aim",""))
	if active: target = Words.aimed(live[int(shown.id)])
	if shown.get("personal",false) and seat>0:
		verb = "Targets you" if 0 in shown.get("targets",[]) else "Targets your card"
	_meta.text = "%s   •   %s   /   %s" % [who,verb,status] + ("   →   "+target if target!="" else "")
	_meta.tooltip_text = _meta.text
	_title.text = str(c.get("name",Words.clean(str(shown.get("text","Ability"))))).replace("\n"," ")
	_title.tooltip_text = _title.text
	_edge.border_color = hud.seat_color(seat).lerp(Color.WHITE,0.25)
	_meta.add_theme_color_override("font_color",Color("ffab71") if shown.get("personal",false) and seat>0 else _edge.border_color)
	var i := history.find(shown)
	if shown.get("hand",false):
		var cards := _hand_handles()
		var index := cards.find(shown.h)
		_meta.text = "Your hand   •   %d of %d    /    ←  →  browse" % [index+1,cards.size()]
		_meta.tooltip_text = "X or Esc closes inspection. Arrow keys never play a card."
		_older.disabled = index<=0
		_newer.disabled = index<0 or index>=cards.size()-1
		return
	_older.disabled = i>=history.size()-1 or history.is_empty()
	_newer.disabled = i<=0

func _paint() -> void:
	_token += 1
	var mine := _token
	var c: Dictionary = shown.get("card",{})
	_caption()
	_flip.visible = c.has("img2") and not c.get("down",false)
	var url := str(c.get("img2" if _back else "img",""))
	_pic.texture = null
	var detail := PackedStringArray()
	if shown.get("kind")=="ability" or shown.get("targets",[]).size()>0: detail.append(Words.clean(str(shown.get("text",""))))
	if shown.get("aim","")!="": detail.append("Target   •   "+str(shown.aim))
	if not c.get("down",false):
		for k in ["type","text","pt","counters"]:
			if str(c.get(k,""))!="": detail.append(str(c[k]).replace("P1P1","+1/+1").replace("M1M1","−1/−1"))
		if c.has("dmg"): detail.append("%d marked damage" % int(c.dmg))
		if c.get("sick",false): detail.append("Entered this turn")
	if detail.is_empty(): detail.append(_title.text)
	_body = UI.for_rewrite(_body)
	UI.write(_body,"\n\n".join(detail))
	_body.scroll_to_line(0)
	_refresh()
	if url!="" and not c.get("down",false):
		Forge.picture_for(self, url,func(tex):
			if mine == _token:
				_pic.texture = tex
				_refresh())

func _refresh() -> void:
	_pic.visible = not _rules and _pic.texture != null
	_body.visible = not _pic.visible
	_mode.text = "Art" if _rules else "Rules"

func _pause_check() -> void:
	if _pause_busy or Forge.game=="" or Forge.state.is_empty() or Forge.guest or hud.friends() or Forge.state.get("over",false): return
	var want: bool = hold_ai and not shown.is_empty() and hud.visible and not hud._choice.visible and not hud.feed.open and not hud.sheet.visible and not hud.end.panel.visible
	if want == owns_pause or (want and hud.paused): return
	var game := Forge.game
	_pause_busy = true
	var msg := await Forge.tell("pause",{on=1 if want else 0})
	_pause_busy = false
	if game!=Forge.game: return
	if msg == "":
		owns_pause = want
		hud._paused(want)
	else:
		hold_ai = false
		owns_pause = false
		hud.say(msg)

## How much of the left side it takes when it opens.
func wide(room: Vector2) -> float:
	var top := maxf(100,hud.plates[1].size.y+14)
	return maxf(334,minf(room.y*fraction,room.y-top-hud.plates[0].size.y-120.0)*63.0/88.0+16)

func place(room: Vector2, dt: float) -> void:
	visible = not shown.is_empty() and not hud._choice.visible and not hud.feed.open and not hud.sheet.visible and not hud.end.panel.visible
	_pause_check()
	if not visible: return
	var top := maxf(100,hud.plates[1].size.y+14)
	var available: float = room.y - top - hud.plates[0].size.y - 18
	var h := minf(room.y*fraction,available-102.0)
	size = Vector2(maxf(334,h*63.0/88.0+16),h+102)
	position = Vector2(10,top)
	var over := get_global_rect().has_point(get_global_mouse_position())
	if not pinned and not over:
		delay -= dt
		if delay <= 0: dismiss()
