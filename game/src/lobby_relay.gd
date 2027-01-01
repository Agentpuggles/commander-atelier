extends RefCounted
## Carries the friends' calls over UDP (ENet with DTLS), because a playit.gg tunnel for UDP is free and one for TCP is not.
## Host: runs in the host's game, takes calls from friends and hands them to the friends' door on this computer.
## Friend: runs in a friend's game; begin() and step() work like a call over HTTP.
## Only bytes that are read here by hand: no objects, no remote calls. The host's certificate is made on the host's
## computer; the invite carries its fingerprint, so a friend knows it is the right host and nobody in between can read along.
##
## Packets (first byte): 1 call, 2 piece, 3 got so far, 4 never mind, 5 answer, 6 certificate please, 7 certificate.

const Wire = preload("res://src/lobby_wire.gd")
const NAME := "virtual-commander"
const PORT := 36777
const PIECE := 1000               ## below what fits in one datagram, so nothing depends on fragments getting through
const WINDOWS := [20000, 28000]   ## bytes under way to one friend: game, pictures. Together less than a friend's computer takes in at once
const STEP := 8000                ## a friend tells how far it has got every so many bytes
const LETTERS := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const CALLS := {
	"GET": ["/v1/hello", "/v1/lobby", "/v1/decks", "/v1/events"],
	"POST": ["/v1/join", "/v1/leave", "/v1/lobby/me", "/v1/intent", "/v1/say", "/v1/arrange"]}


class Both extends RefCounted:
	## 16 letters and digits that belong to this certificate and no other.
	static func fingerprint(certificate: String) -> String:
		var hash := certificate.strip_edges().sha256_buffer()
		var out := ""
		for i in 16:
			out += LETTERS[hash[i] % 32]
		return out


	static func packet(kind: int, id: int) -> PackedByteArray:
		var p := PackedByteArray()
		p.resize(5)
		p[0] = kind
		p.encode_u32(1, id)
		return p


	## Why something was given up. Only the self-playing test shows it.
	static func note(text: String) -> void:
		if OS.has_environment("VC_LOBBY"):
			print("%6.1f %s relay: %s" % [Time.get_ticks_msec() / 1000.0, Time.get_time_string_from_system(), text])


	static func channel_of(path: String) -> int:
		return 1 if path.begins_with("/img/") else 0


# ---------------------------------------------------------------- the host's side

class Host extends Both:
	const PEERS := 32             ## three friends; the rest is for strangers, so that they cannot keep a friend out
	const STRANGERS := 20
	const STRANGER := 12000       ## milliseconds to show a good code or seat
	const CALLS_AT_ONCE := 12
	const BODY := 40000
	const ANSWER := 6 << 20

	class Job:
		var id := 0
		var channel := 0
		var path := ""
		var token := ""
		var body = null
		var need := 0
		var wire = null
		var head := PackedByteArray()
		var out := PackedByteArray()
		var sent := 0
		var got := 0
		var answered := false

	class Guest:
		var good := false
		var since := 0
		var wrong := 0
		var bytes := 200000.0     ## what may still come in; filled up all the time
		var calls := 60.0
		var filled := 0
		var jobs := {}            ## id -> Job

	var _metrics := Mutex.new()
	var _rtt := -1
	var _sample_at := 0

	func latency() -> int:
		_metrics.lock()
		var result := _rtt
		_metrics.unlock()
		return result

	var port := 0                 ## the UDP port playit.gg must send to
	var error := ""
	var finger := ""              ## the fingerprint for the invite
	var _door := 0
	var _net := ENetConnection.new()
	var _pem := ""
	var _thread := Thread.new()
	var _stop := false
	var _guests := {}             ## ENetPacketPeer -> Guest
	var _idle: Array = []
	var _seat := RegEx.create_from_string("^[A-Za-z0-9_-]{8,128}$")
	var _query := RegEx.create_from_string("^[A-Za-z0-9=&._-]{0,200}$")
	var _image := RegEx.create_from_string("^/img/[A-Za-z0-9_-]{1,80}\\.(png|jpg)$")
	var _last_join := -1000


	## Opens the relay to the friends' door at this port. `folder` keeps the certificate, so the fingerprint stays the same.
	func open(door: int, folder: String, whole_network: bool, wanted := PORT) -> bool:
		_door = door
		var key := CryptoKey.new()
		var certificate := X509Certificate.new()
		var at := folder + "/table"
		if not FileAccess.file_exists(at + ".key") or not FileAccess.file_exists(at + ".crt") or key.load(at + ".key") != OK or certificate.load(at + ".crt") != OK:
			var crypto := Crypto.new()
			key = crypto.generate_rsa(2048)
			certificate = crypto.generate_self_signed_certificate(key, "CN=" + NAME, "20260101000000", "20460101000000")
			if key.save(at + ".key") == OK:
				FileAccess.set_unix_permissions(at + ".key", FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER)
				certificate.save(at + ".crt")
		_pem = certificate.save_to_string().strip_edges()
		finger = fingerprint(_pem)
		for p in range(wanted, wanted + 12):
			_net = ENetConnection.new()
			if _net.create_host_bound("0.0.0.0" if whole_network else "127.0.0.1", p, PEERS, 2) == OK:
				port = p
				break
		if port == 0:
			error = "No free port for your friends on this computer."
			return false
		if _net.dtls_server_setup(TLSOptions.server(key, certificate)) != OK:
			error = "The safe connection for your friends could not be set up."
			_net.destroy()
			return false
		_thread.start(_run)
		return true


	func close() -> void:
		_stop = true
		if _thread.is_started():
			_thread.wait_to_finish()


	## In a thread of its own: friends must not wait when the host's picture is slow or the window is hidden.
	func _run() -> void:
		var bad := 0
		var last := Time.get_ticks_msec()
		while not _stop:
			var e: Array = _net.service(4 if not _guests.is_empty() else 25)
			if Time.get_ticks_msec() - last > 1000:
				note("the relay stood still for %d ms" % (Time.get_ticks_msec() - last))
			last = Time.get_ticks_msec()
			if e[0] == ENetConnection.EVENT_ERROR:
				bad += 1
				if bad in [1, 10, 100, 1000, 10000]:
					note("the network reports an error, time %d" % bad)
			for i in 300:
				if e[0] == ENetConnection.EVENT_CONNECT:
					var g := Guest.new()
					g.since = Time.get_ticks_msec()
					g.filled = g.since
					var strangers := _guests.keys().filter(func(p): return not _guests[p].good)
					if strangers.size() >= STRANGERS:
						_drop(strangers[0]) # the one who came first
					_guests[e[1]] = g
					(e[1] as ENetPacketPeer).set_timeout(32, 4000, 10000)
				elif e[0] == ENetConnection.EVENT_DISCONNECT:
					note("a friend's connection ended, known: %s" % _guests.has(e[1]))
					_forget(e[1])
				elif e[0] == ENetConnection.EVENT_RECEIVE:
					var from: ENetPacketPeer = e[1]
					while from.get_available_packet_count() > 0:
						var p := from.get_packet()
						if _guests.has(from) and not _take(from, _guests[from], p):
							_drop(from)
				else:
					break
				e = _net.service(0)
			_work()
		for peer: ENetPacketPeer in _guests.keys():
			peer.peer_disconnect_now()
			_forget(peer)
		_net.flush()
		_net.destroy()


	func _forget(peer: ENetPacketPeer) -> void:
		if _guests.has(peer):
			for job: Job in _guests[peer].jobs.values():
				_done_with(job)
			_guests.erase(peer)


	func _drop(peer: ENetPacketPeer) -> void:
		note("put out: bytes %d, calls %d, good %s, open %d" % [_guests[peer].bytes, _guests[peer].calls, _guests[peer].good, _guests[peer].jobs.size()])
		_forget(peer)
		peer.peer_disconnect()


	func _done_with(job: Job) -> void:
		if job.wire:
			job.wire.stop()
			if _idle.size() < 12 and job.path != "/v1/join":
				_idle.append(job.wire)
			job.wire = null


	## One packet from a friend, or from anybody. False: this one breaks the rules and is put out.
	func _take(peer: ENetPacketPeer, g: Guest, p: PackedByteArray) -> bool:
		g.bytes -= p.size() + 40
		if g.bytes < 0 or p.is_empty() or p.size() > PIECE + 200:
			return false
		if p[0] == 6:
			g.calls -= 5
			var said := PackedByteArray([7])
			said.append_array(_pem.to_ascii_buffer())
			peer.send(0, said, ENetPacketPeer.FLAG_RELIABLE)
			return g.calls >= 0
		if p.size() < 5:
			return false
		var id := p.decode_u32(1)
		var job: Job = g.jobs.get(id)
		match p[0]:
			1:
				g.calls -= 1
				if job or p.size() < 13 or g.jobs.size() >= CALLS_AT_ONCE or g.calls < 0:
					return false
				job = Job.new()
				job.id = id
				var post := p[5] == 1
				var token_size := p[6]
				var path_size := p.decode_u16(7)
				job.need = p.decode_u32(9)
				if p.size() != 13 + token_size + path_size or path_size == 0 or job.need > BODY or (job.need > 0 and not post):
					return false
				job.token = p.slice(13, 13 + token_size).get_string_from_ascii()
				job.path = p.slice(13 + token_size).get_string_from_ascii()
				job.channel = channel_of(job.path)
				job.body = PackedByteArray() if post else null
				if not _allowed(g, job):
					return false
				g.jobs[id] = job
				if job.need == 0:
					_pass_on(job)
			2:
				if job == null:
					return true
				if job.body == null or job.wire or job.answered or job.body.size() + p.size() - 5 > job.need:
					return false
				job.body.append_array(p.slice(5))
				if job.body.size() == job.need:
					_pass_on(job)
			3:
				if job and p.size() == 9:
					job.got = clampi(p.decode_u32(5), job.got, job.sent)
			4:
				if job:
					_done_with(job)
					g.jobs.erase(id)
			_:
				return false
		return true


	## Only what docs/MULTIPLAYER.md lists for friends. A stranger may only ask who this is, join, or show a seat.
	func _allowed(g: Guest, job: Job) -> bool:
		if job.token != "" and not _seat.search(job.token):
			return false
		var way := "GET" if job.body == null else "POST"
		var parts := job.path.split("?", true, 1)
		if parts.size() > 1 and not _query.search(parts[1]):
			return false
		if way == "GET" and parts.size() == 1 and _image.search(job.path):
			return g.good or job.token != "" # the door looks whether the seat is right
		return parts[0] in CALLS[way] and (g.good or job.token != "" or parts[0] in ["/v1/hello", "/v1/join"])


	func _pass_on(job: Job) -> void:
		if job.path == "/v1/join":
			var now := Time.get_ticks_msec()
			if now - _last_join < 250:
				_answer(job, 429, '{"ok":false,"why":"busy","error":"Too many at once. Try again in a moment."}'.to_utf8_buffer())
				return
			_last_join = now
		var headers := PackedStringArray(["Content-Type: application/json"])
		if job.token != "":
			headers.append("X-Seat: " + job.token)
		# The door ends a connection after some wrong codes, so a stranger's tries never go over one that others use.
		job.wire = Wire.new() if _idle.is_empty() or job.path == "/v1/join" else _idle.pop_back()
		job.wire.begin("127.0.0.1", _door, job.path, headers, job.body, 70.0 if job.channel == 1 else 45.0, ANSWER)


	func _answer(job: Job, code: int, bytes: PackedByteArray) -> void:
		var raw := bytes.size()
		var packed := job.channel == 0 and raw > 600
		if packed:
			bytes = bytes.compress(FileAccess.COMPRESSION_DEFLATE)
		job.head = packet(5, job.id)
		job.head.resize(16)
		job.head.encode_u16(5, code)
		job.head[7] = 1 if packed else 0
		job.head.encode_u32(8, bytes.size())
		job.head.encode_u32(12, raw)
		job.out = bytes
		job.answered = true


	func _work() -> void:
		var now := Time.get_ticks_msec()
		if now >= _sample_at:
			_sample_at = now + 1000
			var worst := -1
			for client: ENetPacketPeer in _guests:
				if _guests[client].good and client.get_state() == ENetPacketPeer.STATE_CONNECTED:
					worst = maxi(worst, int(client.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)))
			_metrics.lock()
			_rtt = worst
			_metrics.unlock()
		for peer: ENetPacketPeer in _guests.keys():
			var g: Guest = _guests[peer]
			g.bytes = minf(200000, g.bytes + (now - g.filled) * 60)
			g.calls = minf(60, g.calls + (now - g.filled) * 0.03)
			g.filled = now
			if not g.good and now - g.since > STRANGER:
				_drop(peer)
				continue
			var flying := [0, 0]
			for job: Job in g.jobs.values():
				flying[job.channel] += job.sent - job.got
			for id in g.jobs.keys():
				var job: Job = g.jobs[id]
				if job.wire and job.wire.step():
					var code: int = job.wire.code
					var bytes: PackedByteArray = job.wire.bytes
					_done_with(job)
					_judge(g, job, code, bytes)
					_answer(job, code if code > 0 else 502, bytes)
				if job.answered:
					if not job.head.is_empty():
						peer.send(job.channel, job.head, ENetPacketPeer.FLAG_RELIABLE)
						job.head = PackedByteArray()
					while job.sent < job.out.size() and flying[job.channel] < WINDOWS[job.channel]:
						var piece := packet(2, id)
						piece.append_array(job.out.slice(job.sent, job.sent + PIECE))
						flying[job.channel] += piece.size() - 5
						job.sent = mini(job.sent + PIECE, job.out.size())
						peer.send(job.channel, piece, ENetPacketPeer.FLAG_RELIABLE)
					if job.got >= job.out.size() or (job.sent >= job.out.size() and job.out.size() < STEP):
						g.jobs.erase(id)
			if g.wrong >= 4:
				peer.peer_disconnect_later()
				_forget(peer)


	## Who has shown a good code or a seat may stay.
	func _judge(g: Guest, job: Job, code: int, bytes: PackedByteArray) -> void:
		var now := Time.get_ticks_msec()
		if job.path == "/v1/join":
			var said = JSON.parse_string(bytes.get_string_from_utf8()) if code == 200 else null
			if said is Dictionary and said.get("ok") == true:
				g.good = true
				g.wrong = 0
			else:
				g.wrong += 1
				g.since = now
		elif job.token != "" and code == 200:
			g.good = job.path != "/v1/leave"
			g.since = now
		elif job.token != "" and code == 401:
			g.wrong += 1
			if g.good:
				g.good = false
				g.since = now


# ---------------------------------------------------------------- the friend's side

class Friend extends Both:
	var why := ""                 ## "key" when the host is not the one from the invite, "address" when it does not exist
	var _host := ""
	var _port := 0
	var _finger := ""
	var _address := ""
	var _looking := -1            ## the question for the address, while it is open
	var _certificate: X509Certificate = null
	var _net: ENetConnection = null
	var _peer: ENetPacketPeer = null
	var _up := false
	var _asking := false          ## the first contact, only to get the certificate
	var _since := 0
	var _pause := 0
	var _next := 1
	var _jobs := {}

	class Job extends RefCounted:
		var id := 0
		var channel := 0
		var head := PackedByteArray()
		var body := PackedByteArray()
		var until := 0
		var limit := 0
		var sent := false
		var done := false
		var code := 0
		var bytes := PackedByteArray()
		var answer := 0
		var size := -1
		var raw := 0
		var packed := false
		var told := 0

		func stop() -> void:
			done = true
			code = 0
			bytes = PackedByteArray()

		func step() -> bool:
			return done


	func _init(host: String, port: int, finger: String) -> void:
		_host = host
		_port = port
		_finger = finger


	func close() -> void:
		if _net and _peer:
			_peer.peer_disconnect_now()
			_net.flush()
		_lost()


	func latency() -> int:
		if not _up or not _peer or _peer.get_state() != ENetPacketPeer.STATE_CONNECTED: return -1
		return int(_peer.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))


	func begin(path: String, token: String, body, wait: float, limit: int) -> Job:
		var job := Job.new()
		job.id = _next
		_next += 1
		job.channel = channel_of(path)
		job.until = Time.get_ticks_msec() + int(wait * 1000)
		job.limit = limit
		if body != null:
			job.body = body
		var t := token.to_ascii_buffer()
		var p := path.to_ascii_buffer()
		job.head = packet(1, job.id)
		job.head.resize(13)
		job.head[5] = 0 if body == null else 1
		job.head[6] = t.size()
		job.head.encode_u16(7, p.size())
		job.head.encode_u32(9, job.body.size())
		job.head.append_array(t)
		job.head.append_array(p)
		_jobs[job.id] = job
		return job


	## Every frame.
	func step() -> void:
		var now := Time.get_ticks_msec()
		if _net == null:
			if _looking >= 0:
				_look()
			elif not _jobs.is_empty() and now >= _pause:
				_since = now
				if _host.is_valid_ip_address():
					_address = _host
				if _address != "":
					_connect(_certificate == null)
				else:
					_looking = IP.resolve_hostname_queue_item(_host, IP.TYPE_IPV4)
			if _net == null:
				return
		for i in 400:
			var e: Array = _net.service(0)
			if e[0] == ENetConnection.EVENT_NONE:
				break
			elif e[0] == ENetConnection.EVENT_CONNECT:
				_peer.set_timeout(32, 4000, 8000)
				if _asking:
					_peer.send(0, PackedByteArray([6]), ENetPacketPeer.FLAG_RELIABLE)
				else:
					_up = true
			elif e[0] == ENetConnection.EVENT_RECEIVE:
				while _peer and _peer.get_available_packet_count() > 0:
					if not _take(_peer.get_packet()):
						note("an answer that makes no sense")
						_lost()
						return
				if _net == null:
					return
			else:
				note("ended by %s, up %s, asking %s" % ["an error" if e[0] == ENetConnection.EVENT_ERROR else "the other side or silence", _up, _asking])
				_lost()
				return
		if not _up and now - _since > 7000:
			note("no answer, asking %s" % _asking)
			_lost()
			return
		for job: Job in _jobs.values():
			if job.done or now > job.until:
				if job.sent and _up:
					_peer.send(job.channel, packet(4, job.id), ENetPacketPeer.FLAG_RELIABLE)
				if not job.done:
					job.stop()
				_jobs.erase(job.id)
			elif _up and not job.sent:
				job.sent = true
				_peer.send(job.channel, job.head, ENetPacketPeer.FLAG_RELIABLE)
				var at := 0
				while at < job.body.size():
					var piece := packet(2, job.id)
					piece.append_array(job.body.slice(at, at + PIECE))
					at += PIECE
					_peer.send(job.channel, piece, ENetPacketPeer.FLAG_RELIABLE)


	func _look() -> void:
		var how := IP.get_resolve_item_status(_looking)
		if how == IP.RESOLVER_STATUS_WAITING and Time.get_ticks_msec() - _since < 9000:
			return
		_address = IP.get_resolve_item_address(_looking) if how == IP.RESOLVER_STATUS_DONE else ""
		IP.erase_resolve_item(_looking)
		_looking = -1
		if _address == "":
			why = "address"
			_lost()
		else:
			_connect(_certificate == null)


	func _connect(asking: bool) -> void:
		_asking = asking
		_up = false
		_since = Time.get_ticks_msec()
		_net = ENetConnection.new()
		if _net.create_host(1, 2) != OK:
			_lost()
			return
		_net.dtls_client_setup(NAME, TLSOptions.client_unsafe() if asking else TLSOptions.client(_certificate, NAME))
		_peer = _net.connect_to_host(_address, _port, 2)
		if _peer == null:
			_lost()


	func _lost() -> void:
		if _net:
			_net.destroy()
		_net = null
		_peer = null
		_up = false
		if not _host.is_valid_ip_address():
			_address = "" # it may be somewhere else next time
		_pause = Time.get_ticks_msec() + 700
		for job: Job in _jobs.values():
			job.stop()
		_jobs.clear()


	func _take(p: PackedByteArray) -> bool:
		if p.is_empty() or p.size() > PIECE + 1200:
			return false
		if _asking:
			var text := p.slice(1).get_string_from_ascii().strip_edges()
			var certificate := X509Certificate.new()
			if p[0] != 7 or fingerprint(text) != _finger or certificate.load_from_string(text) != OK:
				why = "key"
				return false
			_certificate = certificate
			_peer.peer_disconnect_now()
			_net.flush()
			_net.destroy()
			_connect(false)
			return true
		if p.size() < 5:
			return false
		var id := p.decode_u32(1)
		var job: Job = _jobs.get(id)
		if job == null or job.done:
			return true # an answer that nobody waits for any more
		match p[0]:
			5:
				if p.size() != 16 or job.size >= 0:
					return false
				why = ""
				job.answer = p.decode_u16(5)
				job.packed = p[7] == 1
				job.size = p.decode_u32(8)
				job.raw = p.decode_u32(12)
				if job.size > job.limit or job.raw > job.limit:
					return false
			2:
				job.bytes.append_array(p.slice(5))
				if job.size < 0 or job.bytes.size() > job.size:
					return false
				if job.bytes.size() - job.told >= STEP or (job.bytes.size() == job.size and job.size >= STEP):
					job.told = job.bytes.size()
					var got := packet(3, id)
					got.resize(9)
					got.encode_u32(5, job.told)
					_peer.send(job.channel, got, ENetPacketPeer.FLAG_RELIABLE)
			_:
				return false
		if job.bytes.size() == job.size:
			if job.packed:
				job.bytes = job.bytes.decompress(job.raw, FileAccess.COMPRESSION_DEFLATE)
			job.code = job.answer
			job.done = true
			_jobs.erase(id)
		return true
