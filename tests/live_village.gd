extends SceneTree
## 由 run_live_village.py 启动两个独立进程，连接真实 Rust 游客服。
var received: Array[String] = []
var role: String
var hits: Array[String] = []
var hitters := {}
var defeats := 0
var target_id := 0
var last_hp := 0
var own_swing := false
var peer_swing := false

func _wait_until(condition: Callable, label: String) -> bool:
	var deadline := Time.get_ticks_msec() + 12000
	while not condition.call():
		if Time.get_ticks_msec() >= deadline:
			push_error("%s timeout: %s, received=%s" % [role, label, received])
			return false
		await process_frame
	print(role, " OK ", label)
	return true

func _contains(text: String) -> bool:
	return received.any(func(line: String): return text in line)

func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	role = args[1]
	var files := DirAccess.open("res://")
	var packed := files.file_exists("project.binary") and files.file_exists("scenes/main.tscn.remap")
	var project_file := files.file_exists("project.godot")
	var test_file := files.file_exists("tests/live_village.gd")
	if (args[2] == "pck" and (not packed or project_file or test_file)) or (args[2] == "source" and (packed or not project_file or not test_file)):
		push_error("wrong resource origin for " + args[2])
		quit(1)
		return
	print("RESOURCE_MODE ", args[2])
	var main := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	main.set("_save_path", "user://live_test_" + role + ".json")
	root.add_child(main)
	await physics_frame
	var hud := main.get_node("HUD")
	var player := (main.get_node("World3D") as ShanheWorld3D).player
	var net: VillageSession = hud.village
	var start := player.get_position_meters()
	var state := root.get_node("GameState")
	var saved: Dictionary = state.to_dict().duplicate(true)
	net.combat_hit.connect(_record_hit)
	net.received.connect(func(text: String): received.append(text))
	net.status_changed.connect(func(text: String): print(role, " ", text))
	hud.menu_hbox.get_child(4).pressed.emit()
	var form: VillagePanel = hud.village_form
	form.address.text = args[0]
	form.nickname.text = role
	form.connect_button.pressed.emit()
	var ok: bool = await _scenario(hud, net, player)
	if net.socket != null:
		net.leave()
	await physics_frame
	if not player.get_position_meters().is_equal_approx(start) or saved != state.to_dict() or net.dummy != null:
		push_error("offline state or target cleanup changed")
		ok = false
	for path: String in [main.get("_save_path"), "user://save_v1.json"]:
		if FileAccess.file_exists(path) or FileAccess.file_exists(path + ".bak"):
			push_error("offline save created by village")
			ok = false
	main.queue_free()
	await process_frame
	print("VILLAGE_TEST ", role, " ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)

func _scenario(hud: Node, net: VillageSession, player: Player3D) -> bool:
	if not hud.village_panel.is_visible_in_tree() or player.active:
		return false
	if not await _wait_until(func(): return net.online_count == 2 and net.peers.size() == 1, "two_real_clients"):
		return false
	var remote: RemoteHero = net.peers.values()[0]
	if remote.nickname == role or not remote.is_visible_in_tree() or not remote._rig.is_inside_tree():
		return false
	if net.dummy == null or net.dummy.hp != net.dummy.max_hp or not net.dummy.is_visible_in_tree():
		return false
	target_id = net.dummy.entity_id
	last_hp = net.dummy.hp
	var first := remote.destination
	var form: VillagePanel = hud.village_form
	if role == "海兔":
		form.party_row.get_child(0).pressed.emit()
		if not await _wait_until(func(): return net.party_id == 1, "create_party"):
			return false
		net.chat("队内密语", true)
		if not await _wait_until(func(): return _contains("队内密语"), "party_echo"):
			return false
		await create_timer(0.45).timeout
		form.entry.text = "青溪村会合"
		form.chat_row.get_child(2).pressed.emit()
		if not await _wait_until(func(): return remote.team == net.party_id and _contains("小队就绪"), "team_chat"):
			return false
		if not await _practice(hud, net, player, remote):
			return false
		Input.action_press("move_down")
		await create_timer(0.52).timeout
		Input.action_release("move_down")
		if not await _wait_until(func(): return _contains("看到了"), "movement_confirmed"):
			return false
		var previous := net.local_id
		net.leave()
		await create_timer(0.6).timeout
		hud.menu_hbox.get_child(4).pressed.emit()
		form.connect_button.pressed.emit()
		if not await _wait_until(func(): return net.local_id != 0 and net.local_id != previous and net.party_id == 0 and net.online_count >= 1 and net.dummy != null and net.dummy.hp == net.dummy.max_hp, "fresh_reconnect"):
			return false
	else:
		if not await _wait_until(func(): return _contains("青溪村会合") and remote.team > 0, "world_chat"):
			return false
		if _contains("队内密语"):
			push_error("private party chat leaked")
			return false
		print(role, " OK party_isolation")
		form.number.text = str(remote.team)
		form.party_row.get_child(2).pressed.emit()
		if not await _wait_until(func(): return net.party_id == remote.team and net.party_id != 0, "join_party"):
			return false
		form.channel.select(1)
		form.entry.text = "小队就绪"
		form.chat_row.get_child(2).pressed.emit()
		if not await _practice(hud, net, player, remote):
			return false
		if not await _wait_until(func(): return remote.position.z > first.z + 1.0, "remote_position_changed"):
			return false
		await create_timer(0.5).timeout
		net.chat("看到了", true)
		if not await _wait_until(func(): return net.peers.is_empty() and net.online_count == 1, "disconnect_despawn"):
			return false
		net.party(2)
		if not await _wait_until(func(): return net.party_id == 0, "leave_party"):
			return false
	return true

func _record_hit(attacker: int, target: int, damage: int, remaining: int) -> void:
	if target != target_id or remaining != maxi(last_hp - damage, 0) or damage <= 0 or defeats > 0:
		push_error("unexpected combat event")
	last_hp = remaining
	hitters[attacker] = true
	hits.append("%d/%d/%d" % [attacker, damage, remaining])
	if remaining == 0:
		defeats += 1

func _practice(hud: Node, net: VillageSession, player: Player3D, remote: RemoteHero) -> bool:
	hud._close_overlay()
	var first := weakref(net.dummy) as WeakRef
	var next_attack := 0
	var deadline := Time.get_ticks_msec() + 7000
	while defeats == 0 and Time.get_ticks_msec() < deadline:
		if not is_instance_valid(remote):
			return false
		if Time.get_ticks_msec() >= next_attack:
			next_attack = Time.get_ticks_msec() + 430
			if role == "海兔":
				for down in [true, false]:
					var event := InputEventKey.new()
					event.keycode = KEY_J
					event.physical_keycode = KEY_J
					event.pressed = down
					root.push_input(event)
			else:
				hud.attack_button.pressed.emit()
		own_swing = own_swing or player._attack_timer > 0.0
		peer_swing = peer_swing or remote._attack > 0.0
		await process_frame
	if defeats != 1 or hitters.size() != 2 or not hitters.has(net.local_id) or not own_swing or not peer_swing:
		push_error("missing dual attack or animation")
		return false
	print("COMBAT_TRACE ", target_id, " ", ",".join(hits))
	if not await _wait_until(func(): return net.dummy == null and first.get_ref() == null, "single_defeat_removed"):
		return false
	if not await _wait_until(func(): return net.dummy != null and net.dummy.entity_id == target_id and net.dummy.hp == net.dummy.max_hp, "full_health_respawn"):
		return false
	return defeats == 1
