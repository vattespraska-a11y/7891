extends Node
## 《山河剑行》云端存档客户端（对接 save_server.py，遵循 docs/save-api.md）
## 使用延迟创建的 HTTPRequest 节点异步通信，不阻塞主线程，且不破坏本地存档流程。

signal health_completed(res: Dictionary)
signal list_completed(res: Dictionary)
signal upload_completed(slot: int, res: Dictionary)
signal download_completed(slot: int, res: Dictionary)
signal delete_completed(slot: int, res: Dictionary)

const PLAYER_ID_PATH := "user://player_id.txt"
const CONFIG_PATH := "user://cloud_config.json"
const DEFAULT_URL := ""
const DEFAULT_FALLBACK_URL := ""
const DEFAULT_KEY := ""
const TIMEOUT_SEC := 8.0
const MAX_SLOTS := 3

var _http: HTTPRequest = null
var _busy := false
var _session_url := ""
var _player_id_regex := RegEx.new()

func _init() -> void:
	_player_id_regex.compile("^[A-Za-z0-9_-]{8,64}$")

func is_busy() -> bool:
	return _busy

func get_primary_url() -> String:
	var custom := str(_read_config().get("server_url", "")).strip_edges().rstrip("/")
	if custom != "":
		return custom
	return str(ProjectSettings.get_setting("shanhe/cloud_save_url", DEFAULT_URL)).strip_edges().rstrip("/")

func get_fallback_url() -> String:
	var cfg := _read_config()
	var custom_fallback := str(cfg.get("fallback_url", "")).strip_edges().rstrip("/")
	if custom_fallback != "":
		return custom_fallback
	if str(cfg.get("server_url", "")).strip_edges() != "":
		return ""
	return str(ProjectSettings.get_setting("shanhe/cloud_save_fallback_url", DEFAULT_FALLBACK_URL)).strip_edges().rstrip("/")

func get_active_url() -> String:
	if _session_url != "":
		return _session_url
	return get_primary_url()

func get_save_key() -> String:
	var custom_key := str(_read_config().get("save_key", "")).strip_edges()
	if custom_key != "":
		return custom_key
	return str(ProjectSettings.get_setting("shanhe/cloud_save_key", DEFAULT_KEY)).strip_edges()

func set_server_url(url: String) -> Dictionary:
	var cleaned := url.strip_edges().rstrip("/")
	if cleaned != "" and not (cleaned.begins_with("http://") or cleaned.begins_with("https://")):
		return {"ok": false, "error": "服务地址需以 http:// 或 https:// 开头"}
	_session_url = ""
	var cfg := _read_config()
	cfg["server_url"] = cleaned
	var f := FileAccess.open(CONFIG_PATH, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "无法保存服务地址配置"}
	f.store_string(JSON.stringify(cfg))
	f.close()
	return {"ok": true, "url": get_primary_url()}

func _read_config() -> Dictionary:
	if not FileAccess.file_exists(CONFIG_PATH):
		return {}
	var f := FileAccess.open(CONFIG_PATH, FileAccess.READ)
	if f == null:
		return {}
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) == TYPE_DICTIONARY:
		return (parsed as Dictionary).duplicate()
	return {}

func is_valid_player_id(pid: String) -> bool:
	return _player_id_regex.search(pid) != null

func get_player_id() -> String:
	if FileAccess.file_exists(PLAYER_ID_PATH):
		var f := FileAccess.open(PLAYER_ID_PATH, FileAccess.READ)
		if f != null:
			var existing := f.get_as_text().strip_edges()
			f.close()
			if is_valid_player_id(existing):
				return existing
	var generated := _generate_player_id()
	_write_player_id(generated)
	return generated

func set_player_id(new_id: String) -> Dictionary:
	var cleaned := new_id.strip_edges()
	if not is_valid_player_id(cleaned):
		return {"ok": false, "error": "账号 ID 须为 8~64 位字母、数字、下划线或短横线"}
	if not _write_player_id(cleaned):
		return {"ok": false, "error": "无法写入账号 ID 文件"}
	return {"ok": true, "player_id": cleaned}

func _generate_player_id() -> String:
	var crypto := Crypto.new()
	var bytes := crypto.generate_random_bytes(8)
	if bytes.size() == 8:
		return "shanhe-" + bytes.hex_encode()
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	return "shanhe-%08x%08x" % [rng.randi(), rng.randi()]

func _write_player_id(pid: String) -> bool:
	var f := FileAccess.open(PLAYER_ID_PATH, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(pid + "\n")
	f.close()
	return true

func check_health() -> void:
	var res := await _request(HTTPClient.METHOD_GET, "/health", "", false)
	health_completed.emit(res)

func list_saves() -> void:
	var pid := get_player_id()
	var res := await _request(HTTPClient.METHOD_GET, "/saves/" + pid, "", true)
	list_completed.emit(res)

func upload_slot(slot: int, label: String = "") -> void:
	if slot < 1 or slot > MAX_SLOTS:
		upload_completed.emit(slot, {"ok": false, "error": "无效存档位：%d" % slot})
		return
	if GameState.in_battle:
		upload_completed.emit(slot, {"ok": false, "error": "战斗中不能上传云端存档"})
		return
	var payload := GameState.to_dict()
	payload["version"] = SaveManager.VERSION
	payload["saved_at"] = Time.get_datetime_string_from_system()
	var body := JSON.stringify({
		"data": payload,
		"label": label.substr(0, 60),
	})
	if body.is_empty():
		upload_completed.emit(slot, {"ok": false, "error": "存档序列化失败"})
		return
	var pid := get_player_id()
	var res := await _request(HTTPClient.METHOD_PUT, "/save/%s/%d" % [pid, slot], body, true)
	upload_completed.emit(slot, res)

func download_slot(slot: int) -> void:
	if slot < 1 or slot > MAX_SLOTS:
		download_completed.emit(slot, {"ok": false, "error": "无效存档位：%d" % slot})
		return
	if GameState.in_battle:
		download_completed.emit(slot, {"ok": false, "error": "战斗中不能读取云端存档"})
		return
	var pid := get_player_id()
	var res := await _request(HTTPClient.METHOD_GET, "/save/%s/%d" % [pid, slot], "", true)
	if GameState.in_battle:
		download_completed.emit(slot, {"ok": false, "error": "已进入战斗，已取消覆盖本地存档"})
		return
	if not bool(res.get("ok", false)):
		download_completed.emit(slot, res)
		return
	var raw_data: Variant = res.get("data", null)
	if typeof(raw_data) != TYPE_DICTIONARY:
		download_completed.emit(slot, {"ok": false, "error": "云端存档格式无效"})
		return
	var data := raw_data as Dictionary
	var check := SaveManager.validate_save_dict(data)
	if not bool(check.get("ok", false)):
		download_completed.emit(slot, {"ok": false, "error": "云端存档校验失败：" + str(check.get("error", ""))})
		return
	var local_res := SaveManager.save_state(data)
	if not bool(local_res.get("ok", false)):
		download_completed.emit(slot, {"ok": false, "error": "写入本地存档失败：" + str(local_res.get("error", ""))})
		return
	GameState.apply_dict(data)
	download_completed.emit(slot, {
		"ok": true,
		"slot": slot,
		"saved_at": str(data.get("saved_at", "")),
		"url": str(res.get("url", get_active_url())),
	})

func delete_slot(slot: int) -> void:
	if slot < 1 or slot > MAX_SLOTS:
		delete_completed.emit(slot, {"ok": false, "error": "无效存档位：%d" % slot})
		return
	var pid := get_player_id()
	var res := await _request(HTTPClient.METHOD_DELETE, "/save/%s/%d" % [pid, slot], "", true)
	delete_completed.emit(slot, res)

func _ensure_http() -> HTTPRequest:
	if _http == null or not is_instance_valid(_http):
		_http = HTTPRequest.new()
		_http.name = "CloudSaveHTTP"
		_http.timeout = TIMEOUT_SEC
		add_child(_http)
	return _http

func _request(method: int, path: String, body: String, with_auth: bool) -> Dictionary:
	if _busy:
		return {"ok": false, "error": "云端请求进行中，请稍候"}
	var primary := get_active_url()
	if primary == "":
		return {"ok": false, "error": "未配置云存档服务地址（请在 user://cloud_config.json 中配置 server_url 与 save_key）"}
	_busy = true
	var res := await _single_request(primary, method, path, body, with_auth)
	if bool(res.get("network_error", false)):
		var alt := get_fallback_url()
		if alt == "" and primary != get_primary_url():
			alt = get_primary_url()
		if alt != "" and alt != primary:
			var retry := await _single_request(alt, method, path, body, with_auth)
			if not bool(retry.get("network_error", false)):
				_session_url = alt
				res = retry
	_busy = false
	return res

func _single_request(base_url: String, method: int, path: String, body: String, with_auth: bool) -> Dictionary:
	var http := _ensure_http()
	var headers: PackedStringArray = ["Content-Type: application/json"]
	if with_auth:
		headers.append("X-Save-Key: " + get_save_key())
	var url := base_url.rstrip("/") + path
	var err := http.request(url, headers, method, body)
	if err != OK:
		return {"ok": false, "network_error": true, "error": "无法发起网络请求（%s）" % error_string(err), "url": base_url}

	var completed: Array = await http.request_completed
	var result := int(completed[0])
	var code := int(completed[1])
	var raw_body: PackedByteArray = completed[3]

	if result != HTTPRequest.RESULT_SUCCESS or code == 0:
		return {"ok": false, "network_error": true, "error": _describe_http_result(result), "url": base_url}

	var text := raw_body.get_string_from_utf8()
	var json_ok := true
	var obj: Dictionary = {}
	if text != "":
		var parser := JSON.new()
		if parser.parse(text) == OK and typeof(parser.data) == TYPE_DICTIONARY:
			obj = parser.data as Dictionary
		else:
			json_ok = false

	if code == 401:
		return {"ok": false, "code": code, "error": "云端密钥校验失败（401）", "url": base_url}
	if code == 404:
		return {"ok": false, "code": code, "not_found": true, "error": "该槽位尚无云端存档", "url": base_url}
	if code >= 500:
		return {"ok": false, "code": code, "error": "云端服务器内部错误（%d）" % code, "url": base_url}
	if code < 200 or code >= 300:
		var msg := str(obj.get("error", "请求失败（HTTP %d）" % code))
		return {"ok": false, "code": code, "error": msg, "url": base_url}
	if not json_ok:
		return {"ok": false, "code": code, "error": "云端响应不是有效 JSON", "url": base_url}

	obj["url"] = base_url
	if not obj.has("ok"):
		obj["ok"] = true
	return obj

func _describe_http_result(result: int) -> String:
	match result:
		HTTPRequest.RESULT_TIMEOUT:
			return "连接云端服务器超时"
		HTTPRequest.RESULT_CANT_RESOLVE:
			return "无法解析云端服务器地址"
		HTTPRequest.RESULT_CANT_CONNECT:
			return "无法连接云端服务器（请确认在同一局域网或 Tailscale 已连接）"
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			return "HTTPS 握手失败"
		HTTPRequest.RESULT_CONNECTION_ERROR:
			return "网络连接中断"
		_:
			return "网络请求失败（错误码 %d）" % result
