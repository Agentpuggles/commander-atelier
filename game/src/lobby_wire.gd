extends RefCounted
## One HTTP connection that stays open between calls. begin(), then step() until it says true; `code` is 0 when nobody answered.
## Reads no more than it was told to, follows no redirects and unpacks nothing: the other side may be a stranger.

var code := 0
var bytes := PackedByteArray()
var _http := HTTPClient.new()
var _at := ""
var _used := -100000
var _until := 0
var _limit := 0
var _method := HTTPClient.METHOD_GET
var _path := ""
var _headers := PackedStringArray()
var _body := PackedByteArray()
var _host := ""
var _port := 0
var _old := false      ## sent on a connection from before, which may have been closed meanwhile
var _sent := false
var _done := true


func begin(host: String, port: int, path: String, headers: PackedStringArray, body, wait: float, limit: int) -> void:
	code = 0
	bytes = PackedByteArray()
	_host = host
	_port = port
	_path = path
	_headers = headers
	_method = HTTPClient.METHOD_GET if body == null else HTTPClient.METHOD_POST
	_body = PackedByteArray() if body == null else body
	_until = Time.get_ticks_msec() + int(wait * 1000)
	_limit = limit
	_done = false
	_sent = false
	_http.read_chunk_size = 65536
	_http.poll()
	_old = _at == "%s:%d" % [host, port] and _http.get_status() == HTTPClient.STATUS_CONNECTED and Time.get_ticks_msec() - _used < 15000
	if not _old:
		_connect()


func _connect() -> void:
	_http.close()
	_sent = false
	_at = "%s:%d" % [_host, _port]
	if _http.connect_to_host(_host, _port) != OK:
		_end(0)


func stop() -> void:
	if not _done:
		_end(0)


func _end(with: int) -> void:
	code = with
	_done = true
	_used = Time.get_ticks_msec()
	if with == 0:
		bytes = PackedByteArray()
		_http.close()


## A connection that was closed while it lay idle: once more on a new one. Never for a call that must not happen twice.
func _failed() -> void:
	if _old and not _path in ["/v1/say", "/v1/join", "/v1/session", "/v1/deck"]:
		_old = false
		_connect()
	else:
		_end(0)


func step() -> bool:
	for i in 24:
		if _done:
			return true
		if Time.get_ticks_msec() > _until:
			_end(0)
			return true
		_http.poll()
		match _http.get_status():
			HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING, HTTPClient.STATUS_REQUESTING:
				return false
			HTTPClient.STATUS_CONNECTED:
				if not _sent:
					_sent = true
					if _http.request_raw(_method, _path, _headers, _body) != OK:
						_failed()
				elif _http.has_response():
					if _http.get_response_body_length() > _limit:
						_end(0)
					else:
						_end(_http.get_response_code())
				else:
					_failed()
			HTTPClient.STATUS_BODY:
				if _http.get_response_body_length() > _limit:
					_end(0)
					continue
				var part := _http.read_response_body_chunk()
				if part.is_empty():
					if _http.get_status() == HTTPClient.STATUS_BODY:
						return false
					continue
				bytes.append_array(part)
				if bytes.size() > _limit:
					_end(0)
			_:
				if _sent and _http.has_response() and _http.get_response_body_length() == bytes.size():
					_end(_http.get_response_code())
				else:
					_failed()
	return _done
