class_name Audio
extends Node
## Everything you hear: the songs (the game's own and yours), the fireplace and the short sounds.

signal changed  ## another song, another list or another setting

const CHOICES := [["all", "All songs"], ["shipped", "The game's songs"], ["own", "My own songs"], ["fire", "Only the fireplace"], ["silence", "No music, no fireplace"]]
const SOUNDS := [
	"turn", "your_turn", "win", "lose", "card", "click", "attack", "block", "damage",
	"death", "commander", "spell", "join", "tap", "response", "trigger", "arrive",
	"lift", "gain", "incoming", "heavy", "page", "summon", "impact",
]
const COOLDOWN := {
	summon = 1.3, impact = 0.34, incoming = 0.85, heavy = 0.38, page = 0.13,
	attack = 0.55, block = 0.42, damage = 0.22, card = 0.25, tap = 0.18,
	spell = 0.4, trigger = 0.85, commander = 1.3, response = 1.2,
}
const IMPORTANT := ["turn", "your_turn", "win", "lose", "commander"]  # the music steps back for these
const VARY := {impact = 0.07, summon = 0.04, card = 0.08, page = 0.045, heavy = 0.04, attack = 0.06, damage = 0.06, death = 0.04, spell = 0.04}  # so that repeats do not tire
const FOLDER := "user://music"
const SHIPPED := "res://music/songs.json"
const FADE := 5.0  # seconds from one song into the next
const SKIP := 1.2  # the same when you press a button
const GAP := 0.07  # the same sound is not started twice within this time
const BIGGEST := 400_000_000


class Song:
	var path := ""
	var title := ""
	var artist := ""
	var credit := ""
	var gain := 0.0  # dB, to bring songs to the same loudness
	var own := false
	var stamp := ""
	var note := ""  # why it cannot be played


var songs: Array[Song] = []
var volume := {music = 0.5, fire = 0.6, sounds = 0.8, alerts = 0.82}
var choice := "all"
var shuffled := true
var paused := false
var _now: Song
var _order: Array[Song] = []
var _player: AudioStreamPlayer
var _rise: Tween
var _ticket := 0
var _loading := false
var _tasks: Array[int] = []
var _fire := AudioStreamPlayer.new()
var _fire_tween: Tween
var _sounds := {}
var _last := {}
var _duck := 1.0
var _duck_tween: Tween
var _hold := 1.0
var _hold_tween: Tween
var _save_in := 0.0
var _look_in := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for bus in ["Music", "Fireplace", "Sounds","Alerts"]:
		if AudioServer.get_bus_index(bus) < 0:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
	if AudioServer.get_bus_effect_count(0) == 0:
		AudioServer.add_bus_effect(0, AudioEffectHardLimiter.new())  # many sounds at once never clip
	var file := ConfigFile.new()
	if file.load("user://audio.cfg") == OK:
		for k in volume:
			volume[k] = clampf(float(file.get_value("audio", k, volume[k])), 0, 1)
		shuffled = bool(file.get_value("audio", "shuffle", shuffled))
		var was := str(file.get_value("audio", "choice", choice))
		if CHOICES.any(func(c): return c[0] == was): choice = was
	for name in SOUNDS:
		var p := AudioStreamPlayer.new()
		p.stream = _asset(name)
		p.max_polyphony = 1 if name in ["spell","trigger","response","commander","card"] else 2
		p.bus = "Alerts" if name in ["response","your_turn","join","incoming"] else "Sounds"
		add_child(p)
		_sounds[name] = p
	_fire.stream = _asset("fireplace")
	if _fire.stream is AudioStreamOggVorbis: _fire.stream.loop = true
	_fire.bus = "Fireplace"
	_fire.volume_linear = 0
	add_child(_fire)
	DirAccess.make_dir_recursive_absolute(FOLDER)
	_read_shipped()
	_mix()
	_look()
	_line_up()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if _fire_tween: _fire_tween.kill()
		for p in get_children():
			if p is AudioStreamPlayer:
				p.stop()
				p.stream = null


func _exit_tree() -> void:
	for id in _tasks: WorkerThreadPool.wait_for_task_completion(id)
	_tasks.clear()
	if _save_in > 0: _save()


func _process(delta: float) -> void:
	for id in _tasks.duplicate():
		if WorkerThreadPool.is_task_completed(id):
			WorkerThreadPool.wait_for_task_completion(id)
			_tasks.erase(id)
	if _save_in > 0:
		_save_in -= delta
		if _save_in <= 0: _save()
	_look_in -= delta
	if _look_in <= 0 and _look():
		_line_up()
	if _player != null and _player.playing and not paused and not _loading:
		if _player.stream.get_length() - _player.get_playback_position() <= _fade_of(_player.stream):
			_step(1, FADE)


# --- The short sounds ---

func play(name: String) -> void:
	var p: AudioStreamPlayer = _sounds.get(name)
	var now := Time.get_ticks_msec() / 1000.0
	if p == null or p.stream == null or now - _last.get(name, -2.0) < COOLDOWN.get(name, GAP): return
	_last[name] = now
	if OS.has_environment("ATELIER_MATCH"): print("CUE ",now," ",name)
	var by: float = VARY.get(name, 0.0)
	p.pitch_scale = randf_range(1 - by, 1 + by)
	p.play()
	# Let the rising shimmer lead into the landing. Shared cooldowns keep a mass
	# block or simultaneous damage from stacking multiple bass hits.
	if name == "commander": play("summon")
	elif name in ["heavy", "block"]: play("impact")
	if name in IMPORTANT: duck(p.stream.get_length() * 0.6)


## The music steps back for a moment.
func duck(seconds := 1.0) -> void:
	if _duck_tween: _duck_tween.kill()
	_duck_tween = create_tween()
	_duck_tween.tween_method(_set_duck, _duck, 0.35, 0.15)
	_duck_tween.tween_interval(seconds)
	_duck_tween.tween_method(_set_duck, 0.35, 1.0, 1.5)


func _set_duck(x: float) -> void:
	_duck = x
	_mix()


func _set_hold(x: float) -> void:
	_hold = x
	_mix()


# --- What you can choose ---

## which: music, fire or sounds. x: 0 to 1.
func set_volume(which: String, x: float) -> void:
	volume[which] = clampf(x, 0, 1)
	_mix()
	_save_in = 0.5


## One of the first words in CHOICES.
func choose(what: String) -> void:
	choice = what
	_save_in = 0.5
	_line_up()


func shuffle(on: bool) -> void:
	shuffled = on
	_save_in = 0.5
	_line_up()


func next() -> void:
	_resume()
	_step(1, SKIP)


func previous() -> void:
	_resume()
	_step(-1, SKIP)


func pause(on := not paused) -> void:
	if on == paused: return
	if not on:
		_resume()
		return
	paused = true
	if _hold_tween: _hold_tween.kill()
	_hold_tween = create_tween()
	_hold_tween.tween_method(_set_hold, _hold, 0.0, 0.4)
	_hold_tween.tween_callback(func(): get_tree().set_group("vc_music", "stream_paused", true))
	changed.emit()


func play_song(song: Song) -> void:
	if song.note != "": return
	_resume()
	_begin(song, SKIP)


## "Title – Artist", or nothing while no song plays.
func now_playing() -> String:
	if _now == null: return ""
	return _now.title + (" – " + _now.artist if _now.artist != "" else "")


## The songs of the present choice, with those that cannot be played.
func list() -> Array[Song]:
	return songs.filter(func(s: Song): return choice == "all" or choice == ("own" if s.own else "shipped"))


## Files that were left out, each with the reason.
func notes() -> PackedStringArray:
	var out := PackedStringArray()
	for s in songs:
		if s.note != "": out.append("%s: %s" % [s.path.get_file(), s.note])
	return out


## The lines that the licences of the game's songs ask for.
func credits() -> PackedStringArray:
	var out := PackedStringArray()
	for s in songs:
		if s.credit != "": out.append(s.credit)
	return out


func open_folder() -> void:
	DirAccess.make_dir_recursive_absolute(FOLDER)
	OS.shell_open(ProjectSettings.globalize_path(FOLDER))


func settings_panel() -> Control:
	return Page.new(self)


# --- Finding songs ---

func _asset(name: String) -> AudioStream:
	if name in ["incoming","heavy","page","block","tap","trigger","response","lift","gain","arrive"]: return _foley(name)
	for end in [".ogg", ".wav"]:
		if ResourceLoader.exists("res://assets/" + name + end): return load("res://assets/" + name + end)
	if name == "win": return _foley("gain")
	if name == "turn": return _foley("tap")
	push_warning("The sound %s is missing" % name)
	return null


func _read_shipped() -> void:
	if not FileAccess.file_exists(SHIPPED): return
	var read = JSON.parse_string(FileAccess.get_file_as_string(SHIPPED))
	if not read is Dictionary: return
	for d in read.get("songs", []):
		var s := Song.new()
		s.path = "res://music/" + str(d.get("file", ""))
		if not ResourceLoader.exists(s.path): continue
		s.title = str(d.get("title", s.path.get_file().get_basename()))
		s.artist = str(d.get("artist", ""))
		s.gain = float(d.get("gain", 0))
		s.credit = str(d.get("credit", "\"%s\" by %s, %s, %s" % [s.title, s.artist, d.get("licence", ""), d.get("source", "")]))
		songs.append(s)


## Looks into the player's folder. True when something is new, changed or gone.
func _look() -> bool:
	_look_in = 3.0
	var found := {}
	_walk(FOLDER, 0, found)
	var different := false
	for s in songs.duplicate():
		if s.own and found.get(s.path, "") != s.stamp:  # a changed file gets a new chance
			songs.erase(s)
			different = true
	var known := {}
	for s in songs: known[s.path] = true
	for path in found:
		if known.has(path): continue
		var s := Song.new()
		s.path = path
		s.own = true
		s.stamp = found[path]
		s.title = path.get_file().get_basename().replace("_", " ").strip_edges()
		s.note = _trouble(path)
		songs.append(s)
		different = true
	if different:
		songs.sort_custom(func(a, b): return a.path.naturalnocasecmp_to(b.path) < 0 if a.own == b.own else b.own)
	return different


func _walk(folder: String, deep: int, found: Dictionary) -> void:
	for f in DirAccess.get_files_at(folder):
		if f.begins_with(".") or not f.get_extension().to_lower() in ["ogg", "mp3", "wav", "oga", "opus", "flac", "m4a", "aac", "wma"]: continue
		var path := folder + "/" + f
		found[path] = "%d %d" % [FileAccess.get_size(path), FileAccess.get_modified_time(path)]
		if found.size() >= 2000: return
	if deep < 3:
		for d in DirAccess.get_directories_at(folder):
			if not d.begins_with("."): _walk(folder + "/" + d, deep + 1, found)


## What is wrong with a file, as far as its first bytes tell.
func _trouble(path: String) -> String:
	var kind := path.get_extension().to_lower()
	if not kind in ["ogg", "mp3", "wav"]: return "%s files cannot be played, only ogg, mp3 and wav" % kind
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return "the file cannot be opened"
	if file.get_length() == 0: return "the file is empty"
	if file.get_length() > BIGGEST: return "the file is too large"
	var start := file.get_buffer(64)
	var text := start.slice(0, 4).get_string_from_ascii()
	if kind == "ogg":
		if text != "OggS": return "this is not an ogg file"
		var inside := start.slice(28, 36).hex_encode()
		if inside.begins_with("4f707573"): return "this ogg file holds Opus sound, only Vorbis can be played"
		if not inside.begins_with("01766f72626973"): return "this ogg file does not hold Vorbis sound"
	if kind == "wav" and text != "RIFF": return "this is not a wav file"
	return ""


# --- Playing songs ---

func _good() -> Array[Song]:
	return list().filter(func(s: Song): return s.note == "")


## After a change of the choice or the list. The song that plays goes on when it still belongs.
func _line_up() -> void:
	_order = _good()
	if shuffled: _order.shuffle()
	if _now in _order and shuffled:
		_order.erase(_now)
		_order.push_front(_now)
	_burn(choice != "silence")
	if _order.is_empty():
		_stop(SKIP)
	elif not _now in _order:
		_begin(_order[0], SKIP)
	changed.emit()


func _step(by: int, fade: float) -> void:
	if _order.is_empty():
		_stop(fade)
		return
	var at := _order.find(_now) + by if _now in _order else 0
	if at >= _order.size() and shuffled and _order.size() > 1:
		_order.shuffle()
		if _order[0] == _now: _order.push_back(_order.pop_front())
	_begin(_order[posmod(at, _order.size())], fade)


## Reads the song beside the game, so that the picture does not halt, then blends over to it.
func _begin(song: Song, fade: float) -> void:
	_ticket += 1
	_now = song
	_loading = true
	_tasks.append(WorkerThreadPool.add_task(_read.bind(song.path, song.own, _ticket, fade)))
	changed.emit()


func _read(path: String, own: bool, ticket: int, fade: float) -> void:
	var stream: AudioStream
	if not own: stream = load(path)
	else:
		match path.get_extension().to_lower():
			"ogg": stream = AudioStreamOggVorbis.load_from_file(path)
			"mp3": stream = AudioStreamMP3.load_from_file(path)
			"wav": stream = AudioStreamWAV.load_from_file(path)
	_heard.call_deferred(stream, ticket, fade)


func _heard(stream: AudioStream, ticket: int, fade: float) -> void:
	if ticket != _ticket: return  # you chose something else meanwhile
	_loading = false
	if stream == null or stream.get_length() < 0.05:
		_now.note = "the file is damaged"
		push_warning("Music: %s is left out, the file is damaged" % _now.path.get_file())
		var at := _order.find(_now)
		_order.erase(_now)
		if _order.is_empty(): _stop(fade)
		else: _begin(_order[maxi(at, 0) % _order.size()], fade)
		changed.emit()
		return
	if stream is AudioStreamWAV: stream.loop_mode = AudioStreamWAV.LOOP_DISABLED
	else: stream.loop = false
	_fade_out(fade)
	_player = AudioStreamPlayer.new()
	_player.stream = stream
	_player.bus = "Music"
	_player.volume_linear = 0
	_player.add_to_group("vc_music")
	add_child(_player)
	_player.finished.connect(_ended.bind(_player))
	_player.play()
	_player.stream_paused = paused
	var p := _player
	var full := db_to_linear(_now.gain)
	_rise = p.create_tween()
	_rise.tween_method(func(x: float): p.volume_linear = full * sin(x * PI / 2), 0.0, 1.0, minf(fade, _fade_of(stream)))
	changed.emit()


## Short songs get a short fade.
func _fade_of(stream: AudioStream) -> float:
	return minf(FADE, stream.get_length() / 4)


func _ended(p: AudioStreamPlayer) -> void:
	if p == _player and not _loading: _step(1, FADE)


func _fade_out(fade: float) -> void:
	if _player == null: return
	if _rise: _rise.kill()
	var p := _player
	var from := p.volume_linear
	_player = null
	var t := p.create_tween()
	t.tween_method(func(x: float): p.volume_linear = from * cos(x * PI / 2), 0.0, 1.0, minf(fade, _fade_of(p.stream)))
	t.tween_callback(p.queue_free)


func _stop(fade: float) -> void:
	_ticket += 1
	_loading = false
	_now = null
	_fade_out(fade)
	changed.emit()


func _resume() -> void:
	if not paused: return
	paused = false
	get_tree().set_group("vc_music", "stream_paused", false)
	if _hold_tween: _hold_tween.kill()
	_hold_tween = create_tween()
	_hold_tween.tween_method(_set_hold, _hold, 1.0, 0.4)
	changed.emit()


func _burn(on: bool) -> void:
	if on and not _fire.playing: _fire.play()
	if _fire_tween: _fire_tween.kill()
	_fire_tween = create_tween()
	_fire_tween.tween_property(_fire, "volume_linear", 1.0 if on else 0.0, 1.5)
	if not on: _fire_tween.tween_callback(_fire.stop)


func _mix() -> void:
	# The square makes the sliders feel even to the ear.
	for b in [["Music", volume.music ** 2 * _duck * _hold], ["Fireplace", volume.fire ** 2], ["Sounds", volume.sounds ** 2], ["Alerts",volume.alerts ** 2]]:
		AudioServer.set_bus_volume_db(AudioServer.get_bus_index(b[0]), linear_to_db(maxf(b[1], 0.00001)))


func _save() -> void:
	_save_in = 0
	var file := ConfigFile.new()
	for k in volume: file.set_value("audio", k, volume[k])
	file.set_value("audio", "choice", choice)
	file.set_value("audio", "shuffle", shuffled)
	file.save("user://audio.cfg")


## The part of the settings page about sound. It follows the player by itself.
class Page extends VBoxContainer:
	var _audio: Audio
	var _title := UI.label("", 20)
	var _pause: Button
	var _what := OptionButton.new()
	var _mixed := CheckButton.new()
	var _list := ItemList.new()
	var _notes := UI.label("", 15, UI.DIM)
	var _credits := UI.label("", 14, UI.DIM)
	var _shown: Array[Song] = []

	func _init(audio: Audio) -> void:
		_audio = audio
		add_theme_constant_override("separation", 10)
		add_child(UI.label("Music and sound", 22, UI.GOLD))
		_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		add_child(_title)
		_pause = UI.button("Pause", func(): _audio.pause())
		_mixed.text = "Mixed order"
		_mixed.focus_mode = Control.FOCUS_NONE
		_mixed.toggled.connect(func(on): _audio.shuffle(on))
		_row([UI.button("Previous", func(): _audio.previous()), _pause, UI.button("Next", func(): _audio.next()), _mixed])
		for c in CHOICES: _what.add_item(c[1])
		_what.focus_mode = Control.FOCUS_NONE
		_what.item_selected.connect(func(i): _audio.choose(CHOICES[i][0]))
		_row([_wide("Play"), _what])
		for v in [["music", "Music"], ["fire", "Fireplace"], ["sounds", "Effects"],["alerts","Alerts"]]:
			var s := HSlider.new()
			s.custom_minimum_size = Vector2(320, 30)
			s.focus_mode = Control.FOCUS_NONE
			s.max_value = 1
			s.step = 0.05
			s.value = _audio.volume[v[0]]
			s.value_changed.connect(func(x): _audio.set_volume(v[0], x))
			if v[0] == "alerts": s.drag_ended.connect(func(_moved): _audio.play("response"))
			if v[0] == "sounds": s.drag_ended.connect(func(_moved): _audio.play("card"))
			_row([_wide(v[1]), s])
		_list.custom_minimum_size.y = 118
		_list.focus_mode = Control.FOCUS_NONE
		_list.item_selected.connect(func(i): _audio.play_song(_shown[i]))
		add_child(_list)
		_row([UI.button("Open my music folder", func(): _audio.open_folder())])
		for l in [UI.label("Put ogg, mp3 or wav files in there. They show up here after a few seconds.", 15, UI.DIM), _notes, _credits]:
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			add_child(l)
		_audio.changed.connect(fill)
		fill()

	func _row(parts: Array) -> void:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		for p in parts: h.add_child(p)
		add_child(h)

	func _wide(text: String) -> Label:
		var l := UI.label(text)
		l.custom_minimum_size.x = 110
		return l

	func fill() -> void:
		var now := _audio.now_playing()
		_title.text = "Now playing: " + now if now != "" else "No song is playing"
		if _audio.paused: _title.text += " (paused)"
		_pause.text = "Go on" if _audio.paused else "Pause"
		_pause.disabled = now == ""
		_mixed.set_pressed_no_signal(_audio.shuffled)
		for i in CHOICES.size():
			if CHOICES[i][0] == _audio.choice: _what.selected = i
		var shown := _audio.list()
		if shown != _shown or _list.item_count == 0:
			_shown = shown
			_list.clear()
			for s in shown: _list.add_item(s.title + (" – " + s.artist if s.artist != "" else ""))
			if shown.is_empty(): _list.add_item("No songs here yet", null, false)
		_list.deselect_all()
		for i in shown.size():
			_list.set_item_disabled(i, shown[i].note != "")
			_list.set_item_tooltip(i, shown[i].note)
			if shown[i] == _audio._now: _list.select(i)
		var bad := _audio.notes()
		_notes.visible = not bad.is_empty()
		_notes.text = "Left out:\n" + "\n".join(bad.slice(0, 6)) + ("\nand %d more" % (bad.size() - 6) if bad.size() > 6 else "")
		_credits.visible = not _audio.credits().is_empty()
		_credits.text = "The game's songs:\n" + "\n".join(_audio.credits())

# Short, non-musical Foley transients. The response alert has its own bus and
# stays centered. No audio files or network access are required for these cues.
static func _foley(key: String) -> AudioStreamWAV:
	var spec: Array = {"incoming":[0.40,340.,0.17],"heavy":[0.48,92.,0.34],"page":[0.105,325.,0.12],"block":[0.33,216.,0.16],"response":[0.48,830.,0.19],"tap":[0.115,265.,0.15],"trigger":[0.24,595.,0.085],"arrive":[0.19,133.,0.135],"lift":[0.32,377.,0.1],"gain":[0.29,719.,0.1]}[key]
	var wav := AudioStreamWAV.new()
	wav.mix_rate = 24000
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	var frames := int(wav.mix_rate*float(spec[0]))
	var data := PackedByteArray()
	data.resize(frames*2)
	var r := RandomNumberGenerator.new()
	r.seed = 103
	var smooth := 0.0
	for i in frames:
		var t := i/24000.0
		var x := float(i)/frames
		var phase := TAU*float(spec[1])*t
		var noise := r.randf_range(-1,1)
		smooth = lerpf(smooth,noise,0.21)
		var v := sin(phase)+0.27*sin(2.78*phase)*exp(-4*x)+0.12*sin(4.21*phase)
		if key in ["tap","arrive"]:
			v = 2.6*smooth+0.82*sin(phase*(1.1-0.25*x))+noise*exp(-19*x)
		elif key=="heavy":
			# Fast transient, descending thump and a short tail of grit.
			v = 0.98*sin(phase*(1.36-0.52*x)) + 1.65*smooth*exp(-8*x) + 0.55*noise*exp(-65*x)
		elif key=="incoming":
			# An approaching blade with a second, softer scrape.
			var gust := exp(-pow((x-0.24)/0.14,2.0))
			v = 2.0*gust*(smooth*3.4+0.67*sin(phase*(0.65+1.45*x))) + 0.48*sin(phase*2.2)
		elif key=="page":
			v = (noise-smooth)*sin(PI*minf(1.0,x*2.8))*1.7 + smooth*1.6
		elif key=="block":
			# A short wooden knock with a metallic tail, distinct from the attack sweep.
			v = (sin(phase)+smooth*2.4)*exp(-9*x)+0.58*sin(phase*4.12)+0.24*sin(phase*6.81)
		elif key=="lift": v = sin(PI*x)*(smooth*6.+0.4*sin(phase*(1.-0.24*x)))
		elif key=="gain": v = sin(phase*(1.0+0.08*x))*0.7+0.15*sin(phase*3.02)
		var envelope := minf(1.,t*650.)*exp(-5.2*x)*smoothstep(1.,0.89,x)
		data.encode_s16(i*2,clampi(int(32767.0*v*envelope*spec[2]),-32767,32767))
	wav.data = data
	return wav
