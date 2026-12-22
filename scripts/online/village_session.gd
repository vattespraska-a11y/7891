class_name VillageSession
extends Node
## 青溪村临时会合。远端玩家只参与展示，绝不绑定本地输入、剧情或存档。
signal status_changed(message: String)
signal received(line: String)
signal roster_changed
signal combat_hit(attacker: int, target: int, damage: int, remaining: int)

const SEND_INTERVAL := 0.05
const TIMEOUT_MS := 10000
var socket: WebSocketPeer
var world: ShanheWorld3D
var local_id := 0
var online_count := 0
var party_id := 0
var peers := {}
var dummy: TrainingDummy
var _swinging := false
var status := "离线"
var _last_packet := 0
var _send_in := 0.0
var _sent_login := false
var _nickname := ""
var _return_yaw := 0.0
var _return_position := Vector2.ZERO

func connect_guest(address: String, nickname: String) -> void:
	if socket != null:
		return
	address = address.strip_edges()
	_nickname = nickname.strip_edges().left(16)
	if _nickname.is_empty() or not (address.begins_with("ws://") or address.begins_with("wss://")):
		_status("请填写侠名和 ws:// 或 wss:// 地址")
		return
	socket = WebSocketPeer.new()
	socket.inbound_buffer_size = 262144
	var err := socket.connect_to_url(address)
	if err != OK:
		leave("连接失败 · " + error_string(err))
		return
	_sent_login = false
	_last_packet = Time.get_ticks_msec()
	_status("正在前往青溪村…")

func _status(message: String) -> void:
	status = message
	status_changed.emit(message)

func _send(data: Dictionary) -> void:
	if socket == null or socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	var err := socket.send_text(JSON.stringify(data))
	if err != OK:
		leave("发送失败 · " + error_string(err))

func chat(text: String, team: bool) -> void:
	if local_id == 0 or text.strip_edges().is_empty():
		return
	if team and party_id == 0:
		received.emit("尚未加入小队")
		return
	_send({"op": "Chat", "channel": 2 if team else 0, "text": text.strip_edges().left(120)})

func party(action: int, number := 0) -> void:
	if local_id == 0:
		return
	if action == 1 and (number < 1 or number > 4294967295):
		received.emit("请填写有效队号")
		return
	_send({"op": "Party", "action": action, "party": number})

func _process(delta: float) -> void:
	if socket == null:
		return
	socket.poll()
	if socket.get_ready_state() == WebSocketPeer.STATE_CLOSED:
		leave("连接已断开，请检查服务器地址后重连")
		return
	if Time.get_ticks_msec() - _last_packet > TIMEOUT_MS:
		leave("等待服务器超时")
		return
	if socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	if not _sent_login:
		_sent_login = true
		_send({"op": "Enter", "name": _nickname})
		return
	for _index in mini(socket.get_available_packet_count(), 64):
		if socket == null:
			return
		var packet := socket.get_packet()
		var data: Variant = JSON.parse_string(packet.get_string_from_utf8())
		if not data is Dictionary or not data.has("op"):
			leave("服务器消息格式错误")
			return
		_last_packet = Time.get_ticks_msec()
		_receive(data)
	if local_id == 0:
		return
	_send_in -= delta
	if _send_in <= 0.0:
		_send_in = SEND_INTERVAL
		_send_move()

func _send_move() -> void:
	var player := world.player
	var pos := player.global_position
	_send({"op": "Move", "x": pos.x, "y": pos.y, "z": pos.z,
		"yaw": rad_to_deg(player.rig.rotation.y), "flags": int(player._dash_timer > 0.0)})

func attack() -> void:
	if local_id == 0 or not world.player.active:
		return
	_send_move()
	_send({"op": "AttackReq"})

func _combat(msg: Dictionary) -> void:
	if not msg.has_all(["attacker_id", "target_id", "amount", "target_hp_after", "is_crit"]):
		leave("无效的练武事件")
		return
	if dummy == null or dummy.entity_id != int(msg.target_id):
		return
	var attacker := int(msg.attacker_id)
	var remaining := int(msg.target_hp_after)
	dummy.show_hit(msg.is_crit)
	combat_hit.emit(attacker, dummy.entity_id, int(msg.amount), remaining)
	if remaining == 0:
		received.emit("木人已破，十息后重立。练武不消耗道具，也不发放奖励。")
	elif attacker == local_id:
		received.emit("%s · 木人气血 -%d" % ["会心" if msg.is_crit else "命中", int(msg.amount)])

func _clear_dummy() -> void:
	if dummy != null:
		dummy.queue_free()
		dummy = null

func _receive(msg: Dictionary) -> void:
	if msg.op != "LoginAck" and local_id == 0:
		leave("服务器未确认登录")
		return
	match msg.op:
		"LoginAck":
			if local_id != 0 or not msg.get("ok", false) or not msg.has_all(["entity_id", "x", "z"]):
				leave("未能进入青溪村")
				return
			local_id = int(msg.entity_id)
			_return_position = world.player.get_position_meters()
			_return_yaw = world.player.rig.rotation.y
			world.player.rig.rotation.y = 0.0
			world.player.sync_save_position = false
			world.player.teleport_meters(Vector2(msg.x, msg.z))
			world.camera_rig.snap_to_target()
			_status("青溪村 · " + _nickname)
			received.emit("村心石坪可合练。面向木人，三步内按 J、空格或点挥剑。")
		"WorldSnapshot":
			if not msg.get("entities") is Array or msg.entities.size() > 65 or not msg.has("online_total"):
				leave("无效的世界快照")
				return
			_update_nearby(msg)
		"CombatEvent":
			_combat(msg)
		"ChatBroadcast":
			received.emit("【%s】%s　%s" % ["小队" if int(msg.get("channel", 0)) == 2 else "世界", str(msg.get("sender_name", "")), str(msg.get("text", ""))])
		"SystemNotice":
			received.emit(str(msg.get("text", "")))
		"PlayerStats":
			party_id = int(msg.get("party_id", 0))
			roster_changed.emit()
		_:
			leave("不支持的联机协议")

func _update_nearby(msg: Dictionary) -> void:
	var seen := {}
	var has_dummy := false
	var changed := online_count != int(msg.online_total)
	online_count = int(msg.online_total)
	for record: Variant in msg.entities:
		if not record is Dictionary or not record.has_all(["entity_id", "kind", "name", "x", "y", "z", "yaw_deg", "state_flags", "party_id"]):
			leave("无效的玩家快照")
			return
		var entity: Dictionary = record
		var id := int(entity.entity_id)
		if id == local_id:
			var swing := bool(int(entity.state_flags) & 2)
			if swing and not _swinging:
				world.player.trigger_attack_visual()
			_swinging = swing
			# 正常移动由本机物理预测，仅大幅偏离时回到服务端坐标。
			var auth := Vector2(entity.x, entity.z)
			if world.player.get_position_meters().distance_to(auth) > 5.0:
				world.player.teleport_meters(auth)
			continue
		if int(entity.kind) == 1:
			if has_dummy or not entity.has_all(["hp", "max_hp"]) or int(entity.hp) <= 0 or int(entity.max_hp) < int(entity.hp):
				leave("无效的木人快照")
				return
			has_dummy = true
			if dummy == null or dummy.entity_id != id:
				_clear_dummy()
				dummy = TrainingDummy.new()
				dummy.build(world, id)
			dummy.apply_snapshot(entity)
			continue
		if int(entity.kind) != 0:
			continue
		seen[id] = true
		if not peers.has(id):
			var remote := RemoteHero.new()
			remote.name = "Visitor_%d" % id
			world.add_child(remote)
			peers[id] = remote
			changed = true
		var avatar: RemoteHero = peers[id]
		if avatar.team != int(entity.party_id):
			changed = true
		avatar.apply_snapshot(entity, party_id)
	if not has_dummy:
		_clear_dummy()
	for id: int in peers.keys():
		if not seen.has(id):
			peers[id].queue_free()
			peers.erase(id)
			changed = true
	if changed:
		roster_changed.emit()

func leave(reason := "已离开青溪村") -> void:
	if socket != null:
		socket.close()
		socket = null
	for avatar: RemoteHero in peers.values():
		avatar.queue_free()
	peers.clear()
	_clear_dummy()
	_swinging = false
	if local_id != 0:
		world.player.teleport_meters(_return_position)
		world.player.rig.rotation.y = _return_yaw
		world.player.sync_save_position = true
		world.camera_rig.snap_to_target()
	local_id = 0
	party_id = 0
	online_count = 0
	_status(reason)
	roster_changed.emit()

func _exit_tree() -> void:
	if socket != null:
		socket.close()
