extends Node
## Fetch a small, signed release record. The signing key stays on the publisher's PC.
const ROOT := "https://github.com/Agentpuggles/commander-atelier/releases/"
const ASSET := "Commander-Atelier-x86_64.AppImage"
const PUBLIC_KEY := """-----BEGIN PUBLIC KEY-----
MIIBojANBgkqhkiG9w0BAQEFAAOCAY8AMIIBigKCAYEAoli84M8rra5yLZcWckMp
9nzyh50OB9Crx7OZDuDVzGnBstHKMp1ZfcKc3CPalOazDDMZwEBhVZrjp4ftuSxO
ZWCVXqQeweOc2WzaWffobEgrDLawaoOQbYqO7B0lG4PhzTR0/gi9BPzgiA2Vuq8Z
n/4dv4i14Sqbzl8i8hiMfGwl7vxjRo4hSj2/EvpWl/Xm+Qo9GJ9HHpFk9GxGhNoO
25Tj4k6cXVPrOQ3WNSPWVoaaHBcIgoJge2lXjD4QgcOVsrMTDm9cX3LSuiz3WiWw
Z/V3uNv4vebRwf4XvbIxkCJ+Wa25DatX6p5hmSHBZgWuSeA4CoyQTlNkVOI4VQ1S
qlEho7NGtMoYGu2QlIqxpf458h7p7vMKT5iWoziJ2aXU4CBqNA5iJND97tAYFDj1
d4s2KhdVNHiNicimPmb+9Tb0c88nzlHvECqDQnkDpfzCm9wmkTi4RRDo5V+/FSjs
w6F+n34kzS0SIdtBKl69aBmOl4FGLu9SqpknTXMo0ztTAgMBAAE=
-----END PUBLIC KEY-----
"""
var menu
var button: Button
var request: HTTPRequest
var progress: ProgressBar
var stage := ""
var release := {}
var downloading := false


static func newer(candidate: String, current: String) -> bool:
	var parts := candidate.split(".")
	var old := current.split(".")
	if parts.size()!=3 or old.size()!=3: return false
	for value in parts:
		if value.length()>8 or not value.is_valid_int() or int(value)<0 or str(int(value))!=value: return false
	for i in 3:
		if int(parts[i])!=int(old[i]): return int(parts[i])>int(old[i])
	return false


static func verified(bytes: PackedByteArray) -> Dictionary:
	var envelope = JSON.parse_string(bytes.get_string_from_utf8())
	if not envelope is Dictionary or not envelope.get("payload") is String or not envelope.get("signature") is String: return {}
	var key := CryptoKey.new()
	if key.load_from_string(PUBLIC_KEY,true)!=OK: return {}
	var payload: String = envelope.payload
	if not Crypto.new().verify(HashingContext.HASH_SHA256,payload.sha256_buffer(),Marshalls.base64_to_raw(envelope.signature),key): return {}
	var record = JSON.parse_string(payload)
	if not record is Dictionary or not record.get("version") is String or not record.get("notes") is String: return {}
	if not RegEx.create_from_string("^[a-f0-9]{64}$").search(str(record.get("sha256",""))): return {}
	if int(record.get("size",0))<=0 or int(record["size"])>536870912: return {}
	return record


static func valid_file(path: String, record: Dictionary) -> bool:
	var file := FileAccess.open(path,FileAccess.READ)
	if file == null or file.get_length()!=int(record["size"]): return false
	file.close()
	return FileAccess.get_sha256(path)==record.sha256


func setup(owner_menu, nav: Control) -> void:
	menu = owner_menu
	stage = OS.get_environment("ATELIER_STAGE")
	set_process(false)
	button = UI.button("v%s  ·  Check for updates" % Forge.release_version(),func(): check(true))
	button.add_theme_font_size_override("font_size",15)
	nav.add_child(button)
	if (stage!="" or OS.get_name()=="Windows") and not OS.has_environment("VC_TEST") and not OS.has_environment("VC_LOBBY"):
		Forge.ready_to_play.connect(check.bind(false),CONNECT_ONE_SHOT)


func safe_menu() -> bool:
	return menu.visible and Forge.game=="" and not Forge.at_table() and not menu._playing


func check(manual: bool) -> void:
	if not safe_menu():
		if manual: menu.tell("Finish playing first","Leave your game and multiplayer table before updating.")
		return
	if not release.is_empty():
		offer()
		return
	button.disabled = true
	var req := HTTPRequest.new()
	add_child(req)
	req.timeout = 15
	req.body_size_limit = 32768
	req.use_threads = true
	var info := {}
	if req.request(ROOT+"latest/download/atelier.json",["Cache-Control: no-cache"])==OK:
		var reply: Array = await req.request_completed
		if reply[0]==HTTPRequest.RESULT_SUCCESS and reply[1]==200: info = verified(reply[3])
	req.queue_free()
	button.disabled = false
	var show_now: bool = safe_menu() and not menu._over.visible and (manual or menu.shown()=="")
	if info.is_empty():
		if manual and show_now: menu.tell("Update check unavailable","Could not verify the latest release. You can keep playing and try again later.")
		return
	if not newer(info.version,Forge.release_version()):
		if manual and show_now: menu.tell("Up to date","Installed version  •  "+Forge.release_version())
		return
	release = info
	button.text = "Update available  ·  v"+release.version
	if show_now: offer()


func offer() -> void:
	var panel: VBoxContainer = menu._message("Commander Atelier   •   Update available","v%s  →  v%s     ·     %.0f MB\n\n%s" % [Forge.release_version(),release.version,float(release["size"])/1000000.0,release.notes.left(700)])
	var action := UI.button("Update & Restart",download,menu.GO)
	if stage=="":
		action.text = "Open downloads"
		action.pressed.disconnect(download)
		action.pressed.connect(func(): OS.shell_open(ROOT+"latest"))
	menu.row(panel,[action,UI.button("Later",menu.shut)])
	menu._show_over(panel)


func download() -> void:
	if downloading or stage=="" or not safe_menu(): return
	downloading = true
	var panel: VBoxContainer = menu._message("Downloading v"+release.version,"Your current installation stays in place until verification finishes.")
	progress = ProgressBar.new()
	progress.custom_minimum_size.y = 26
	panel.add_child(progress)
	menu.row(panel,[UI.button("Cancel",menu.shut)])
	menu._show_over(panel)
	request = HTTPRequest.new()
	add_child(request)
	request.timeout = 600
	request.body_size_limit = int(release["size"])
	request.use_threads = true
	request.accept_gzip = false
	request.download_file = stage
	request.request_completed.connect(completed)
	set_process(true)
	if request.request(ROOT+"download/v"+release.version+"/"+ASSET)!=OK: fail()


func _process(_delta: float) -> void:
	if not downloading: return
	if not safe_menu() or not menu._over.visible or not is_instance_valid(progress) or not progress.is_visible_in_tree():
		cancel()
		return
	progress.value = 100.0*request.get_downloaded_bytes()/float(release["size"])


func cancel() -> void:
	set_process(false)
	downloading = false
	request.cancel_request()
	request.queue_free()
	if FileAccess.file_exists(stage): DirAccess.remove_absolute(stage)


func fail() -> void:
	cancel()
	menu.tell("Update stopped","The download failed or did not match the signed release. Your installation is unchanged. Check your connection and disk space, then retry.")


func completed(result: int, status: int, _headers: PackedStringArray, _bytes: PackedByteArray) -> void:
	if not downloading: return
	if not safe_menu() or not menu._over.visible:
		cancel()
		return
	if result!=HTTPRequest.RESULT_SUCCESS or status!=200 or not valid_file(stage,release):
		fail()
		return
	set_process(false)
	downloading = false
	menu.update_ready = true
	menu.wait("Verified. Restarting Commander Atelier…")
	get_tree().root.propagate_notification(NOTIFICATION_WM_CLOSE_REQUEST)
