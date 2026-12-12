extends Node3D
## Vertical-slice entry point: builds the village/gate/bamboo world, wires the
## HUD and the existing dialogue runner, and owns proximity interaction.

const INTERACT_RANGE := 3.2
const Sfx := preload("res://scripts/audio/sfx_player.gd")

var world: OpenWorld
var cangwu_world: CangwuValleyWorld = null
var donghai_world: DonghaiJiangduWorld = null
var _active_world_id := "village"
var _in_cangwu := false
var hud: GameHUD
var _runner: Node
var _focus_target: Node3D = null
var _dialogue_active := false
var _capture_mode := ""
var _battle_panel: BattlePanel
var _pending_battle_id := ""
var _in_battle := false
var _wild_skirmish := false
var _world_hit_counts: Dictionary = {}
var _recording := false
var _rec_dir := ""
var _rec_idx := 1
var _rec_acc := 0.0
const REC_FPS := 24.0
var _rec_fps := REC_FPS
var _rust_combat: Object = null

func _ready() -> void:
	_capture_mode = _read_capture_mode()
	if ClassDB.class_exists(&"ShanheCombatEngine"):
		_rust_combat = ClassDB.instantiate(&"ShanheCombatEngine")

	world = OpenWorld.new()
	world.name = "World"
	add_child(world)
	world.player.set_active(true)

	hud = GameHUD.new()
	hud.name = "HUD"
	add_child(hud)
	hud.bind_world(world, world.player)
	hud.action_pressed.connect(_on_action_pressed)
	hud.attack_pressed.connect(_on_normal_attack)
	hud.skill_triggered.connect(_on_skill_triggered)
	hud.teleport_requested.connect(_on_teleport_requested)
	hud.cloud_save_loaded.connect(_on_cloud_save_loaded)
	hud.scene_switch_requested.connect(_cycle_world_scene)
	hud.scene_target_requested.connect(_on_scene_target_requested)

	_runner = Node.new()
	_runner.name = "DialogueRunner"
	_runner.set_script(load("res://scripts/dialogue/dialogue_runner.gd"))
	add_child(_runner)
	_runner.call("bind", hud.dialogue_panel)
	_runner.connect("finished", _on_dialogue_finished)
	_runner.connect("battle_requested", _on_battle_requested)
	hud.dialogue_panel.cancel_requested.connect(func() -> void: _flavor_cancelled = true)

	_battle_panel = BattlePanel.new()
	_battle_panel.name = "BattlePanel"
	hud.add_child(_battle_panel)
	_battle_panel.battle_closed.connect(_on_battle_closed)
	_battle_panel.stats_changed.connect(hud.set_status_values)

	world.apply_state()

	if world.camera != null and not world.camera.preset_changed.is_connected(_on_camera_preset_changed):
		world.camera.preset_changed.connect(_on_camera_preset_changed)

	hud.set_interaction("交谈", false)
	if GameState.is_mobile_ui():
		hud.show_toast("左滑移动 · 右滑转视角 · 点挥剑三连招 · 菜单切换苍梧山/东海沧江")
	else:
		hud.show_toast("WASD 移动 · 鼠标自由转视角 · 滚轮缩放 · V 切视角 · Alt 唤出指针 · F8 切三界")

	if _capture_mode != "":
		_setup_capture.call_deferred()
	else:
		Sfx.start_bgm.call_deferred(self)

func _exit_tree() -> void:
	# 退出/重载前放掉 GLB PackedScene 缓存，避免 dummy 渲染器 teardown 报 null。
	ToonModel.clear_scene_cache()
	Sfx.clear_cache()

func _active_player() -> ExplorerPlayer:
	if _active_world_id == "cangwu" and cangwu_world != null and cangwu_world.player != null:
		return cangwu_world.player
	if _active_world_id == "donghai" and donghai_world != null and donghai_world.player != null:
		return donghai_world.player
	return world.player

func _active_camera() -> PlayerCamera:
	if _active_world_id == "cangwu" and cangwu_world != null and cangwu_world.camera != null:
		return cangwu_world.camera
	if _active_world_id == "donghai" and donghai_world != null and donghai_world.camera != null:
		return donghai_world.camera
	return world.camera

func _ensure_cangwu_world() -> bool:
	if cangwu_world != null:
		return true
	var packed := load("res://scenes/world/cangwu_duanhungu.tscn") as PackedScene
	if packed == null:
		hud.show_toast("未能加载苍梧山·断魂谷场景")
		return false
	cangwu_world = packed.instantiate() as CangwuValleyWorld
	if cangwu_world == null:
		hud.show_toast("苍梧山·断魂谷场景实例化失败")
		return false
	cangwu_world.name = "CangwuDuanhungu"
	add_child(cangwu_world)
	cangwu_world.set_world_active(false)
	if cangwu_world.camera != null and not cangwu_world.camera.preset_changed.is_connected(_on_camera_preset_changed):
		cangwu_world.camera.preset_changed.connect(_on_camera_preset_changed)
	return true

func _ensure_donghai_world() -> bool:
	if donghai_world != null:
		return true
	var packed := load("res://scenes/world/donghai_jiangdu.tscn") as PackedScene
	if packed == null:
		hud.show_toast("未能加载东海沧江·听涛古渡场景")
		return false
	donghai_world = packed.instantiate() as DonghaiJiangduWorld
	if donghai_world == null:
		hud.show_toast("东海沧江·听涛古渡场景实例化失败")
		return false
	donghai_world.name = "DonghaiJiangdu"
	add_child(donghai_world)
	donghai_world.set_world_active(false)
	if donghai_world.camera != null and not donghai_world.camera.preset_changed.is_connected(_on_camera_preset_changed):
		donghai_world.camera.preset_changed.connect(_on_camera_preset_changed)
	return true

func _on_camera_preset_changed(label: String) -> void:
	if hud != null:
		hud.show_toast("视角切换：%s（滚轮可调距 · C 复位背后）" % label)

func _switch_world(target_id: String) -> void:
	if _dialogue_active or _in_battle or hud.is_modal_open():
		return
	if target_id == _active_world_id:
		return
	if target_id == "cangwu" and not _ensure_cangwu_world():
		return
	if target_id == "donghai" and not _ensure_donghai_world():
		return

	# 关闭当前激活世界
	if _active_world_id == "village":
		world.visible = false
		world.set_process(false)
		world.player.set_active(false)
		world.player.set_physics_process(false)
		world.camera.current = false
		world.camera.orbit_enabled = false
	elif _active_world_id == "cangwu" and cangwu_world != null:
		cangwu_world.set_world_active(false)
	elif _active_world_id == "donghai" and donghai_world != null:
		donghai_world.set_world_active(false)

	_active_world_id = target_id
	_in_cangwu = (target_id != "village")

	match target_id:
		"cangwu":
			cangwu_world.set_world_active(true)
			hud.bind_world(cangwu_world, cangwu_world.player)
			hud.set_scene_switch_labels("返回：村口主世界", "前往：东海沧江·听涛古渡")
			hud.show_toast("已进入【苍梧山·断魂谷】· 鼠标转视角 · V 切视角 · F8 切换下一境")
		"donghai":
			donghai_world.set_world_active(true)
			hud.bind_world(donghai_world, donghai_world.player)
			hud.set_scene_switch_labels("前往：苍梧山·断魂谷", "返回：村口主世界")
			hud.show_toast("已进入【东海沧江·听涛古渡】· 鼠标转视角 · V 切视角 · C 复位背后")
		_:
			world.visible = true
			world.set_process(true)
			world.player.set_active(true)
			world.player.set_physics_process(true)
			world.camera.current = true
			world.camera.orbit_enabled = true
			world.camera.snap()
			hud.bind_world(world, world.player)
			hud.set_scene_switch_labels("前往：苍梧山·断魂谷 (F8)", "前往：东海沧江·听涛古渡")
			hud.show_toast("已返回【村口·主世界】")

func _on_scene_target_requested(scene_id: String) -> void:
	if scene_id == _active_world_id:
		_switch_world("village")
	else:
		_switch_world(scene_id)

func _cycle_world_scene() -> void:
	match _active_world_id:
		"village":
			_switch_world("cangwu")
		"cangwu":
			_switch_world("donghai")
		_:
			_switch_world("village")

func _toggle_cangwu_scene() -> void:
	_cycle_world_scene()

func _process(_delta: float) -> void:
	_focus_acc += _delta
	if _recording:
		_rec_acc += _delta
		var step := 1.0 / _rec_fps
		while _rec_acc >= step:
			_rec_acc -= step
			_dump_frame()
	var can_orbit := not (_dialogue_active or _in_battle or hud.is_modal_open() or _capture_mode != "")
	var cam := _active_camera()
	if cam != null:
		cam.orbit_enabled = can_orbit
	if _in_cangwu:
		return
	GameState.player_position = world.player.global_position
	GameState.player_facing = world.player.facing
	if _dialogue_active or _in_battle or hud.is_modal_open():
		return
	# 交互聚焦 10Hz 足够，避免每帧遍历全部可交互对象。
	if _focus_acc >= 0.1:
		_focus_acc = 0.0
		_update_interaction_focus()

func _update_interaction_focus() -> void:
	var nearest: Node3D = null
	var best := INTERACT_RANGE
	for node: Node in get_tree().get_nodes_in_group("interactable"):
		var target := node as Node3D
		if target == null or not is_instance_valid(target) or not target.is_visible_in_tree():
			continue
		if not target.has_method("set_prompt_visible"):
			continue
		var offset := target.global_position - world.player.global_position
		offset.y = 0.0
		var dist := offset.length()
		if dist < best:
			best = dist
			nearest = target
	if nearest == _focus_target:
		return
	if _focus_target != null and is_instance_valid(_focus_target):
		_focus_target.set_prompt_visible(false)
	_focus_target = nearest
	if _focus_target != null:
		_focus_target.set_prompt_visible(true)
		hud.set_interaction(_focus_label(_focus_target), true)
	else:
		hud.set_interaction("交谈", false)

func _focus_label(target: Node3D) -> String:
	if target is EncounterNode:
		return (target as EncounterNode).interact_label
	if target.get("chest_id") != null:
		return str(target.get("interact_label"))
	return "交谈"

func _on_action_pressed() -> void:
	# 对话进行中：主键 = 推进对话（否则手机上点「交谈」会毫无反应）
	if _dialogue_active:
		hud.dialogue_panel.advance()
		return
	if _in_battle or hud.is_modal_open():
		return
	_activate_focus()

func _unhandled_input(event: InputEvent) -> void:
	if _dialogue_active or _in_battle or hud.is_modal_open():
		return
	if event.is_action_pressed("normal_attack"):
		get_viewport().set_input_as_handled()
		_on_normal_attack()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and not GameState.is_mobile_ui():
			get_viewport().set_input_as_handled()
			_on_normal_attack()
			return
	if event.is_action_pressed("interact"):
		if _focus_target != null and is_instance_valid(_focus_target):
			get_viewport().set_input_as_handled()
			_activate_focus()
		return
	if event.is_action_pressed("dash"):
		get_viewport().set_input_as_handled()
		_on_skill_triggered(0)
	elif event.is_action_pressed("sense"):
		get_viewport().set_input_as_handled()
		_on_skill_triggered(1)
	elif event.is_action_pressed("meditate"):
		get_viewport().set_input_as_handled()
		_on_skill_triggered(2)
	elif event.is_action_pressed("quick_heal"):
		get_viewport().set_input_as_handled()
		_on_skill_triggered(3)
	elif event.is_action_pressed("open_map"):
		get_viewport().set_input_as_handled()
		hud.open_map()
	elif event.is_action_pressed("open_bag"):
		get_viewport().set_input_as_handled()
		hud.open_bag()
	elif event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and ke.physical_keycode == KEY_O:
			get_viewport().set_input_as_handled()
			hud.open_shop()
		elif ke.pressed and not ke.echo and ke.physical_keycode == KEY_F8:
			get_viewport().set_input_as_handled()
			_cycle_world_scene()

func _on_normal_attack() -> void:
	if _dialogue_active or _in_battle or hud.is_modal_open():
		return
	if _in_cangwu:
		_active_player().trigger_normal_attack(null)
		return
	var ppos := world.player.global_position
	var aim_npc: WorldNpc = null
	var best_aim := 4.0
	for node: Node in world.find_children("*", "WorldNpc", true, false):
		var npc := node as WorldNpc
		if npc == null or not is_instance_valid(npc) or not npc.is_visible_in_tree():
			continue
		var d := Vector2(npc.global_position.x - ppos.x, npc.global_position.z - ppos.z).length()
		if d < best_aim:
			best_aim = d
			aim_npc = npc
	var atk := world.player.trigger_normal_attack(aim_npc)
	if not bool(atk.get("ok", false)):
		return
	var fwd: Vector3 = atk.get("dir", Vector3(0.0, 0.0, 1.0))
	var step := int(atk.get("step", 1))
	var dmg: int = int(_rust_combat.compute_melee_damage(GameState.effective_attack(), step, 0, false)) \
		if _rust_combat != null else (GameState.effective_attack() + int(atk.get("bonus", (step - 1) * 3)))
	var hit_combat := false
	var hit_friendly := false
	var cand_npcs: Array[WorldNpc] = []
	var cand_pos := PackedVector3Array()
	for node: Node in world.find_children("*", "WorldNpc", true, false):
		var npc := node as WorldNpc
		if npc == null or not is_instance_valid(npc) or not npc.is_visible_in_tree():
			continue
		cand_npcs.append(npc)
		cand_pos.append(npc.global_position)
	var ordered_hits: Array[WorldNpc] = []
	if _rust_combat != null and not cand_npcs.is_empty():
		var hit_indices: PackedInt32Array = _rust_combat.evaluate_slash_hits(ppos, fwd, 2.7, 0.32, cand_pos)
		for idx_val: int in hit_indices:
			if idx_val >= 0 and idx_val < cand_npcs.size():
				ordered_hits.append(cand_npcs[idx_val])
	else:
		for npc: WorldNpc in cand_npcs:
			var delta := Vector2(npc.global_position.x - ppos.x, npc.global_position.z - ppos.z)
			var dist := delta.length()
			if dist > 2.7:
				continue
			var dot_f := 1.0 if dist < 0.35 else delta.normalized().dot(Vector2(fwd.x, fwd.z).normalized())
			if dot_f >= 0.32:
				ordered_hits.append(npc)
	for npc: WorldNpc in ordered_hits:
		var is_combat := npc.npc_id in ["liheng", "stair_dashou", "chutie", "gesancheng"] \
			or npc.sprite_id in ["yaoxing_dashou", "liheng"]
		if is_combat:
			hit_combat = true
			if npc.character != null and npc.character.model != null:
				ToonModel.set_flash(npc.character.model, 0.95)
				var model_ref := npc.character.model
				var tw := create_tween()
				tw.tween_interval(0.12)
				tw.tween_callback(func() -> void:
					if is_instance_valid(model_ref):
						ToonModel.set_flash(model_ref, 0.0))
			_spawn_hit_spark(npc.global_position + Vector3(0.0, 1.05, 0.0))
			world.camera.add_shake(0.085)
			Sfx.play(self, "hit", -4.0, 1.0 + 0.07 * float(step))
			var key: String = npc.npc_id if npc.npc_id != "" else String(npc.name)
			var hits := int(_world_hit_counts.get(key, 0)) + 1
			_world_hit_counts[key] = hits
			hud.show_toast("【第%d剑】击中 %s（-%d）" % [step, npc.display_name, dmg])
			if hits >= 3:
				_world_hit_counts[key] = 0
				_wild_skirmish = true
				_enter_battle("ch2_thug")
			break
		else:
			hit_friendly = true
	if not hit_combat and hit_friendly:
		hud.show_toast("收剑三分 · 莫伤乡邻")

func _spawn_hit_spark(pos: Vector3) -> void:
	var spark := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.20
	sph.height = 0.40
	spark.mesh = sph
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.88, 0.54, 0.92)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.78, 0.36)
	mat.emission_energy_multiplier = 2.6
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	spark.material_override = mat
	spark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spark.position = pos
	world.add_child(spark)
	var tw := spark.create_tween()
	tw.set_parallel(true)
	tw.tween_property(spark, "scale", Vector3.ONE * 2.1, 0.16)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.16)
	tw.chain().tween_callback(spark.queue_free)

func _on_skill_triggered(slot: int) -> void:
	if _dialogue_active or _in_battle:
		return
	match slot:
		0:
			var ap := _active_player()
			if ap.trigger_dash():
				var acam := _active_camera()
				if acam != null:
					acam.add_shake(0.05)
		1:
			if _active_world_id == "cangwu" and cangwu_world != null:
				_active_player().play_sense_pulse()
				var region_info: Dictionary = cangwu_world.region_at_player()
				hud.show_toast("听风剑意 · 身处【%s】· 向北可渡断魂栈桥" % str(region_info.get("name", "苍梧山")))
				return
			elif _active_world_id == "donghai" and donghai_world != null:
				_active_player().play_sense_pulse()
				var dh_info: Dictionary = donghai_world.region_at_player()
				hud.show_toast("听风剑意 · 身处【%s】· 临江眺海风浪如歌" % str(dh_info.get("name", "东海沧江")))
				return
			world.player.play_sense_pulse()
			var revealed := world.reveal_nearby_chests(30.0)
			var target := world.nearest_sense_target()
			if revealed > 0:
				Sfx.play(self, "chest", -5.0)
				hud.show_toast("听风剑意震出 %d 处隐蔽宝箱宝光！按 M 可在山河图查看" % revealed)
			elif target.is_empty():
				hud.show_toast("听风剑意 · 四野清静，可往远方山河漫游")
			else:
				var p2 := Vector2(world.player.global_position.x, world.player.global_position.z)
				var dir := world.compass_direction(p2, target["pos"] as Vector2)
				var steps := maxi(1, int(round(float(target["dist"]))))
				var kind := str(target["kind"])
				var tag := "宝箱" if kind == "chest" else ("奇遇" if kind == "encounter" else "人物")
				hud.show_toast("剑意所指 · %s %d 步 · %s【%s】(%s)" % [dir, steps, str(target["region"]), str(target["name"]), tag])
		2:
			var crafted := GameState.craft_potion_from_herbs()
			if crafted.get("ok", false):
				_active_player().play_heal_aura()
				hud.show_toast("草药煎成回复药 +1（耗 %s）" % str(crafted.get("cost", "")))
				hud.refresh()
			else:
				var med := GameState.meditate_heal()
				if med.get("ok", false):
					_active_player().play_heal_aura()
					hud.show_toast("运功调息 · 气血 +%d" % int(med.get("heal", 0)))
					hud.refresh()
				else:
					hud.show_toast(str(crafted.get("reason", "气息平稳")))
		3:
			var used := GameState.use_potion_explore()
			if used.get("ok", false):
				_active_player().play_heal_aura()
				hud.show_toast("服下回复药 · 气血 +%d" % int(used.get("heal", 0)))
				hud.refresh()
			else:
				hud.show_toast(str(used.get("reason", "")))

func _on_teleport_requested(world_pos: Vector2, region_name: String) -> void:
	if _dialogue_active or _in_battle:
		return
	var y := world.ground_height_at(world_pos.x, world_pos.y)
	world.player.teleport(Vector3(world_pos.x, y + 0.08, world_pos.y), 4)
	world.update_chunks(true)
	world.camera.snap()
	world.player.play_sense_pulse()
	hud.show_toast("御风轻功 · 已抵【%s】" % region_name)
	hud.refresh()

func _on_cloud_save_loaded() -> void:
	world.apply_state()
	world.update_chunks(true)
	world.camera.snap()
	hud.refresh()

func _activate_focus() -> void:
	if _focus_target == null or not is_instance_valid(_focus_target):
		return
	if _focus_target is EncounterNode:
		_interact_encounter(_focus_target as EncounterNode)
	elif _focus_target.get("chest_id") != null:
		_open_chest(_focus_target)
	elif _focus_target is WorldNpc:
		_start_dialogue(_focus_target as WorldNpc)
	_focus_target = null

func _open_chest(chest: Node3D) -> void:
	var cid := str(chest.get("chest_id"))
	if GameState.is_chest_opened(cid):
		return
	GameState.mark_chest_opened(cid)
	chest.call("sync_opened", true)
	var g := int(chest.get("reward_gold"))
	var item := str(chest.get("reward_item"))
	var cnt := int(chest.get("reward_item_count"))
	var cult := int(chest.get("reward_cultivation"))
	if g > 0:
		GameState.add_gold(g)
	if item != "" and cnt > 0:
		GameState.gain_item(item, cnt)
	var lv := GameState.add_cultivation(cult)
	GameState.advance_bounty("explore", 1)
	Sfx.play(self, "levelup", -4.0)
	var parts: Array[String] = ["银两 +%d 两" % g, "修为 +%d" % cult]
	if item != "" and cnt > 0:
		parts.append("%s ×%d" % [GameState.item_display_name(item), cnt])
	if int(lv.get("levels_gained", 0)) > 0:
		parts.append("破境 · %s %d层！" % [str(lv.get("realm", "")), int(lv.get("level", GameState.level))])
	var reward_line := "%s · %s" % [str(chest.get("title")), " · ".join(PackedStringArray(parts))]
	hud.refresh()
	_present_encounter_story(str(chest.get("title")), str(chest.get("flavor_text")), reward_line, "chest", "rare")

func _start_dialogue(npc: WorldNpc) -> void:
	npc.face_towards(world.player.global_position)
	if npc.is_story():
		var dialogue := DialogueDB.pick_dialogue(npc.interact_point)
		if not dialogue.is_empty():
			_begin_dialogue(dialogue)
			return
	# 没有剧情对话的散人 NPC：轻量闲谈 + 隐藏分支，不接任务、不弹强制窗。
	_start_flavor_dialogue(npc)

# ------------------------------------------------------------------ 机缘 / 闲谈

func _interact_encounter(node: EncounterNode) -> void:
	var result: Dictionary = world.encounter_manager.interact(node)
	if result.is_empty():
		return
	node.set_prompt_visible(false)
	var title := str(result.get("title", "机缘"))
	var story_text := str(result.get("text", ""))
	var reward_parts: Array[String] = ["修为 +%d" % int(result.get("cultivation", 1))]
	if not bool(result.get("understood", true)):
		reward_parts.insert(0, "尚看不真切")
	var item := str(result.get("item", ""))
	if item != "":
		reward_parts.append("%s ×%d" % [GameState.item_display_name(item), int(result.get("item_count", 1))])
	var level_info: Dictionary = result.get("level_up", {})
	var leveled := int(level_info.get("levels_gained", 0)) > 0
	if leveled:
		reward_parts.append("破境 · %s %d层！" % [str(level_info.get("realm", "")), int(level_info.get("level", GameState.level))])
		Sfx.play(self, "levelup", -4.0)
	else:
		Sfx.play(self, "encounter", -5.0)
	var reward_line := "%s · %s" % [title, " · ".join(PackedStringArray(reward_parts))]
	GameState.add_gold(8 if str(result.get("rarity", "common")) == "common" else 20)
	GameState.advance_bounty("explore", 1)
	hud.refresh()
	world.apply_state()
	if story_text == "":
		hud.show_toast(reward_line)
		return
	# 用对话叙事层完整呈现江湖微剧情；若是野外 combat 机缘，还提供可选实战切磋！
	_present_encounter_story(title, story_text, reward_line, str(result.get("kind", "")), str(result.get("rarity", "common")))

func _present_encounter_story(title: String, story_text: String, reward_line: String, kind: String, rarity: String) -> void:
	_dialogue_active = true
	_flavor_cancelled = false
	_focus_target = null
	world.player.set_active(false)
	hud.hide_toast()
	hud.set_explore_mode(false)
	var full_text := story_text + "\n\n【" + reward_line + "】"
	var card := {"id": "encounter." + title, "speaker": "shenyan", "text": full_text}
	hud.dialogue_panel.show_line(card, "江湖奇遇 · " + title, full_text, "res://assets/portraits/shenyan_portrait.png", "left")
	await hud.dialogue_panel.line_done
	var start_skirmish := false
	if not _flavor_cancelled and kind == "combat":
		hud.dialogue_panel.show_choices([
			{"text": "拔剑迎战（胜则额外获回复药与修为）"},
			{"text": "点到为止，收剑离去"},
		])
		var pick: int = await hud.dialogue_panel.choice_selected
		start_skirmish = (pick == 0)
	hud.dialogue_panel.hide_dialogue()
	_dialogue_active = false
	if start_skirmish:
		_wild_skirmish = true
		_enter_battle("ch3_stair" if rarity != "common" else "ch2_thug")
		return
	world.player.set_active(true)
	hud.set_explore_mode(true)
	hud.show_toast(reward_line)
	hud.refresh()

func _item_name(item_id: String) -> String:
	var names := {
		"herb": "草药", "herb_rare": "银脉药苗", "bamboo_leaf": "竹叶青",
		"whetstone": "磨剑石", "moss": "苔花", "cypress_seed": "崖柏籽",
		"incense": "残香", "old_coin": "旧钱", "jade_slip": "青玉片",
		"page_tingyu": "听雨残页", "manual_tingyu": "听雨剑谱",
		"manual_tianlong": "田陇引", "manual_liushui": "流水诀",
		"manual_shanjing": "山经剑录", "manual_shanmen": "山门刀谱",
		"manual_wangyou": "忘忧剑录", "manual_yunhai": "云海剑影",
		"gate_token": "旧门符",
	}
	return str(names.get(item_id, item_id))

var _flavor_cancelled := false
var _focus_acc := 0.0

func _start_flavor_dialogue(npc: WorldNpc) -> void:
	_dialogue_active = true
	_flavor_cancelled = false
	_focus_target = null
	for node: Node in get_tree().get_nodes_in_group("interactable"):
		if node.has_method("set_prompt_visible"):
			node.call("set_prompt_visible", false)
	world.player.set_active(false)
	hud.hide_toast()
	hud.set_explore_mode(false)
	npc.face_towards(world.player.global_position)
	GameState.record_talk(npc.npc_id)
	var talks := GameState.talk_count(npc.npc_id)
	var lines: Array[String] = []
	if not npc.greetings.is_empty():
		lines.append(str(npc.greetings[(talks - 1) % npc.greetings.size()]))
	if not npc.idle_lines.is_empty():
		lines.append(str(npc.idle_lines[(talks - 1) % npc.idle_lines.size()]))
	var ctx := _hidden_context(npc)
	var hidden := HiddenQuestDB.pick(npc.identity, ctx)
	if not hidden.is_empty():
		for line: String in HiddenQuestDB.lines(hidden):
			lines.append(line)
	for i in lines.size():
		if _flavor_cancelled:
			break
		var node := {
			"id": "flavor.%s.%d" % [npc.npc_id, i],
			"speaker": "npc",
			"nameOverride": npc.display_name,
			"text": lines[i],
		}
		hud.dialogue_panel.show_line(node, npc.display_name, lines[i], npc.portrait, "right")
		await hud.dialogue_panel.line_done
	if not _flavor_cancelled and not hidden.is_empty():
		for flag_name: String in HiddenQuestDB.record_flags(hidden):
			GameState.set_hidden_flag(flag_name)
	hud.dialogue_panel.hide_dialogue()
	_dialogue_active = false
	world.player.set_active(true)
	hud.set_explore_mode(true)
	hud.refresh()

func _hidden_context(npc: WorldNpc) -> Dictionary:
	return {
		"talk_count": GameState.talk_count(npc.npc_id),
		"talk_total": GameState.total_talks(),
		"inventory": GameState.inventory,
		"reputation": GameState.reputation,
		"time_of_day": GameClock.time_of_day(),
		"weather": GameClock.weather,
		"region": npc.region,
		"encounter_used": GameState.has_used_any_encounter(),
		"encounter_rarities_used": GameState.encounter_rarities_used,
		"flags": GameState.flags,
	}

func _begin_dialogue(dialogue: Dictionary) -> void:
	_dialogue_active = true
	_pending_battle_id = ""
	for node: Node in get_tree().get_nodes_in_group("interactable"):
		if node.has_method("set_prompt_visible"):
			node.call("set_prompt_visible", false)
	world.player.set_active(false)
	hud.hide_toast()
	hud.set_explore_mode(false)
	_runner.call("start", dialogue)

## DialogueRunner emits battle_requested (after flags + quest events) and then
## finished; the battle starts only after the post-dialogue save below.
func _on_battle_requested(battle_id: String) -> void:
	_pending_battle_id = battle_id

func _on_dialogue_finished(_effects: Array, cancelled: bool, _reward_count: int) -> void:
	_dialogue_active = false
	_focus_target = null
	# DQ-05: save first; the HUD only toasts cached rewards when the save lands.
	var saved := hud.settle_after_dialogue(cancelled)
	if cancelled and saved.is_empty():
		hud.show_toast("对话中断")
	var battle_id := _pending_battle_id
	_pending_battle_id = ""
	if not cancelled and battle_id != "":
		_enter_battle(battle_id)
		return
	world.player.set_active(true)
	hud.set_explore_mode(true)
	hud.refresh()
	world.apply_state()

# ------------------------------------------------------------------ battle

func _enter_battle(battle_id: String) -> void:
	_in_battle = true
	GameState.set_in_battle(true)
	world.player.set_active(false)
	hud.hide_toast()
	hud.set_explore_mode(false)
	_battle_panel.start(battle_id)

func _on_battle_closed(battle_id: String, victory: bool) -> void:
	_in_battle = false
	if _wild_skirmish:
		_wild_skirmish = false
		GameState.set_in_battle(false)
		if victory:
			GameState.hp = clampi(int(_battle_panel.logic.get("hp")), 1, GameState.effective_max_hp())
			GameState.potions = int(_battle_panel.logic.get("potions")) + 1
			GameState.add_gold(35)
			var lv := GameState.add_cultivation(2)
			GameState.add_reputation(1)
			var b_adv := GameState.advance_bounty("combat", 1)
			var msg := "野外一战大胜 · 赏银 +35 两 · 回复药 +1 · 修为 +2"
			if bool(b_adv.get("completed", false)):
				msg += " · 悬赏达成！"
			if int(lv.get("levels_gained", 0)) > 0:
				msg += " · 破境 %s！" % str(lv.get("realm", ""))
				Sfx.play(self, "levelup", -4.0)
			hud.show_toast(msg)
		else:
			hud.show_toast("暂且抽身退去")
		world.apply_state()
		hud.refresh()
		world.player.set_active(true)
		hud.set_explore_mode(true)
		return
	if victory:
		GameState.hp = clampi(int(_battle_panel.logic.get("hp")), 1, GameState.effective_max_hp())
		GameState.potions = int(_battle_panel.logic.get("potions"))
		GameState.add_gold(50)
		GameState.advance_bounty("combat", 1)
	var exit := GameState.leave_battle(battle_id, victory)
	world.apply_state()
	hud.refresh()
	if victory:
		if not exit.get("saved", false):
			hud.show_toast("存档失败：" + str(exit.get("error", "")))
		var back := DialogueDB.pick_dialogue(str(exit.get("return_point", "")))
		if not back.is_empty():
			_begin_dialogue(back)
			return
		hud.show_toast("胜了这一阵")
	else:
		hud.show_toast("暂且退下，稍后再来")
	world.player.set_active(true)
	hud.set_explore_mode(true)

# ------------------------------------------------------------------ captures

func _read_capture_mode() -> String:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--capture="):
			return arg.trim_prefix("--capture=")
	return ""

## Capture-only: put the run in a chapter-3 visibility state without writing a save.
func _preview_ch3(ch3_state: String) -> void:
	GameState.ch2_main_state = "completed"
	GameState.ch3_main_state = ch3_state
	GameState.normalize()
	world.apply_state()

func _setup_capture() -> void:
	if _capture_mode == "closeup_compare":
		await _capture_closeup_compare()
		return
	if _capture_mode == "npc_variety":
		await _capture_npc_variety()
		return
	if _capture_mode == "anim_walk" or _capture_mode == "anim_walk_34":
		await _capture_anim_walk()
		return
	if _capture_mode == "anim_battle" or _capture_mode == "anim_battle_side":
		await _capture_anim_battle()
		return
	if _capture_mode == "anim_npc":
		await _capture_anim_npc()
		return
	# 截图专用出生点覆盖：--spawn-x= / --spawn-z=（与 --pitch/--dist 同类的 A/B 工具参数，
	# 仅 --capture 模式生效，不影响正常游戏）。
	var spawn_x := 0.0
	var spawn_z := 0.0
	var has_spawn := false
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--spawn-x="):
			spawn_x = float(arg.trim_prefix("--spawn-x="))
			has_spawn = true
		elif arg.begins_with("--spawn-z="):
			spawn_z = float(arg.trim_prefix("--spawn-z="))
			has_spawn = true
	if has_spawn:
		world.player.teleport(Vector3(spawn_x, world.ground_height_at(spawn_x, spawn_z) + 0.05, spawn_z), 0)
		world.camera.snap()
	if _capture_mode == "breath_still":
		hud.visible = true
		hud.set_explore_mode(false)
		_enter_battle("ch2_thug")
		await get_tree().create_timer(2.0).timeout
		var image := get_viewport().get_texture().get_image()
		if image != null:
			var path := ProjectSettings.globalize_path("res://captures/anim_battle_idle.png")
			image.save_png(path)
			print("CAPTURE_SAVED res://captures/anim_battle_idle.png")
		get_tree().quit()
		return
	match _capture_mode:
		"dialogue":
			_capture_near_zhoubo()
			var zhoubo := world.get_npc("zhoubo")
			if zhoubo != null:
				_update_interaction_focus()
				var dialogue := DialogueDB.pick_dialogue(zhoubo.interact_point)
				if not dialogue.is_empty():
					_start_dialogue(zhoubo)
		"hud":
			_capture_near_zhoubo()
			_update_interaction_focus()
			# 捕获用：锁定周伯，避免邻近散人抢焦点把提示压到技能按钮下面。
			var hud_npc := world.get_npc("zhoubo")
			if hud_npc != null:
				_focus_target = hud_npc
				hud_npc.set_prompt_visible(true)
				hud.set_interaction("交谈", true)
		"narration":
			# ch2_zc_07: v1.1 narrator line (portrait key transition.fade_black).
			_capture_near_zhoubo()
			var node := DialogueDB.get_node_data("ch2_zc_07")
			_dialogue_active = true
			hud.set_explore_mode(false)
			hud.dialogue_panel.show_line(node, DialogueDB.speaker_display_name(node),
				str(node.get("text", "")), DialogueDB.portrait_path(node), DialogueDB.speaker_side(node))
		"reward":
			# Simulated settlement: the reward text is cached, then the real
			# post-dialogue save runs and only its success shows the toast.
			_capture_near_zhoubo()
			GameState.reward_granted.emit("一碗粗茶")
			var res := hud.settle_after_dialogue(false)
			print("CAPTURE_REWARD_SAVE ok=", res.get("ok", false))
			await get_tree().create_timer(0.5).timeout
		"village_panorama":
			_capture_open_ground(4)
			hud.visible = true
			hud.hide_toast()
			world.camera.offset = Vector3(0.0, 4.2, 8.8)
			world.camera.look_height = 1.3
			world.camera.snap()
			world.set_active_camera(world.camera)
		"bamboo_scenic":
			var b_center := Vector2(-30.0, -30.0)
			for reg: Dictionary in world.regions:
				if str(reg.get("feature", "")) == "bamboo":
					b_center = world.chunk_center(reg["_chunk"] as Vector2i)
					break
			var bx := b_center.x - 1.8
			var bz := b_center.y + 10.5
			var by := world.ground_height_at(bx, bz)
			world.player.teleport(Vector3(bx, by + 0.05, bz), 4)
			hud.visible = false
			world.camera.offset = Vector3(2.4, 3.2, 7.6)
			world.camera.look_height = 1.35
			world.camera.snap()
			world.set_active_camera(world.camera)
		"shenyan_close", "shenyan_walk":
			# Model check: same lighting, camera pulled in to ~2.6 m and the HUD hidden.
			if _capture_mode == "shenyan_close":
				_capture_open_ground(0)
			hud.visible = false
			world.camera.offset = Vector3(0.0, 1.55, 2.7)
			world.camera.look_height = 0.9
			world.camera.snap()
			world.set_active_camera(world.camera)
			if _capture_mode == "shenyan_walk":
				Input.action_press("move_right")
				world.camera.offset = Vector3(0.6, 1.55, 2.7)
		"shenyan_attack":
			_capture_open_ground(1)
			hud.visible = true
			hud.hide_toast()
			world.camera.offset = Vector3(0.65, 2.05, 2.75)
			world.camera.look_height = 1.00
			world.camera.snap()
			world.set_active_camera(world.camera)
		"shenyan_back":
			# Close back view: face away from the world-space camera (+Z).
			_capture_open_ground(4)
			hud.visible = false
			world.camera.offset = Vector3(0.0, 1.50, 2.8)
			world.camera.look_height = 0.95
			world.camera.snap()
		"shenyan_back45":
			# 45° close view of the left back and the sheathed sword.
			_capture_open_ground(5)
			hud.visible = false
			world.camera.offset = Vector3(0.0, 1.50, 2.8)
			world.camera.look_height = 0.95
			world.camera.snap()
		"npc_close":
			# 近距离核对 NPC 3D 材质/描边/受光（不参与正式三张验收图）。
			var npc := world.get_npc("zhoubo")
			if npc != null:
				world.player.visible = false
				world.player.teleport(npc.global_position + Vector3(0.0, 0.0, 1.0), 4)
				world.camera.target = npc
				world.camera.offset = Vector3(0.8, 1.55, 3.0)
				world.camera.look_height = 0.95
				world.camera.snap()
			hud.visible = false
		"yiting":
			# 驿亭 at the north end of the bamboo path, with 葛三秤 / 林照晚 forced visible.
			var yt := world.get_node_or_null("Yiting") as Node3D
			if yt != null:
				for id: String in ["gesancheng", "linzhaowan_yiting"]:
					var n := world.get_npc(id)
					if n != null:
						n.set_dormant(false)
				world.player.teleport(yt.global_position + Vector3(1.2, 0.0, 4.2), 4)
				world.camera.offset = Vector3(0.0, 8.6, 10.5)
				world.camera.look_height = 0.2
				world.camera.snap()
				world.camera.look_at(yt.global_position + Vector3(0.0, 1.4, 0.0), Vector3.UP)
		"npc_linzhaowan", "npc_liheng":
			# Model check for the 3D NPC GLBs: force the NPC visible, stand the
			# player beside it and use the normal explore camera.
			var npc_id := _capture_mode.trim_prefix("npc_")
			var npc := world.get_npc(npc_id)
			if npc != null:
				npc.set_dormant(false)
				world.player.teleport(npc.global_position + Vector3(1.3, 0.0, 1.6), 0)
				world.camera.snap()
		"stair":
			# 后山石阶 with 药行打手 / 林照晚, as after accepting chapter 3.
			_preview_ch3("accepted")
			var st := world.get_node_or_null("Stair") as Node3D
			if st != null:
				var look := st.global_position + Vector3(0.0, 1.4, 0.0)
				world.player.teleport(st.global_position + Vector3(1.1, world.ground_height_at(st.global_position.x + 1.1, st.global_position.z + 2.8) - st.global_position.y, 2.8), 4)
				world.camera.offset = Vector3(0.0, 8.4, 10.2)
				world.camera.look_height = 0.2
				world.camera.snap()
				world.camera.look_at(look, Vector3.UP)
		"hermitage":
			# 清溪庵 gate with 褚铁 / 林照晚, as after clearing the stairs.
			_preview_ch3("stairCleared")
			var hm := world.get_node_or_null("Hermitage") as Node3D
			if hm != null:
				var look := hm.global_position + Vector3(0.0, 1.6, 1.0)
				world.player.teleport(hm.global_position + Vector3(1.2, 0.0, 6.4), 4)
				world.camera.offset = Vector3(0.0, 8.8, 11.0)
				world.camera.look_height = 0.3
				world.camera.snap()
				world.camera.look_at(look, Vector3.UP)
		"battle":
			_enter_battle("ch2_thug")
			_battle_panel.call("_on_action", "attack")
	var wait := 3.0
	match _capture_mode:
		"dialogue", "battle":
			wait = 2.0
		"narration":
			wait = 2.6
		"reward":
			wait = 0.4
		"shenyan_walk":
			wait = 0.55
		"shenyan_close", "village_panorama", "bamboo_scenic":
			wait = 1.2
		"shenyan_attack":
			await get_tree().create_timer(1.0).timeout
			world.player.trigger_normal_attack()
			wait = 0.16
	await get_tree().create_timer(wait).timeout
	var layout_errors := hud.validate_layout()
	if layout_errors.is_empty():
		print("HUD_LAYOUT_OK")
	else:
		for issue: String in layout_errors:
			push_warning("HUD_LAYOUT: " + issue)
	if _capture_mode == "explore":
		for node: Node in world.find_children("GateTower", "Node3D", true, false):
			var n3 := node as Node3D
			print("DBG_GATE pos=", n3.global_position, " vis=", n3.visible, " in_tree=", n3.is_inside_tree())
		var zhoubo := world.get_npc("zhoubo")
		var npc_px := zhoubo.character.screen_height_px(world.camera) if zhoubo != null and zhoubo.character != null else 0.0
		print("CAPTURE_METRICS player_px=%.1f npc_px=%.1f fov=%.1f pitch=%.1f dist=%.1f look=%.2f" % [
			world.player.screen_height_px(world.camera), npc_px,
			world.camera.fov, world.camera.pitch_deg, world.camera.distance, world.camera.look_height])
	var path := "res://captures/%s.png" % _capture_mode
	var image := get_viewport().get_texture().get_image()
	if image != null:
		image.save_png(path)
		print("CAPTURE_SAVED ", path, " ", image.get_width(), "x", image.get_height())
	get_tree().quit()

func _capture_near_zhoubo() -> void:
	var zhoubo := world.get_npc("zhoubo")
	if zhoubo != null:
		# 斜前方站位：NPC 在玩家左前方，不和玩家重叠；距离 2.56m 仍在交互内。
		world.player.teleport(zhoubo.global_position + Vector3(1.6, 0.0, 2.0), 5)

func _capture_open_ground(facing: int) -> void:
	var y := world.ground_height_at(-30.0, 44.0)
	world.player.teleport(Vector3(-30.0, y + 0.05, 44.0), facing)

func _save_capture(name: String) -> void:
	var path := "res://captures/%s.png" % name
	var image := get_viewport().get_texture().get_image()
	if image != null:
		image.save_png(path)
		print("CAPTURE_SAVED ", path, " ", image.get_width(), "x", image.get_height())

## 第四轮对比图：同一机位 2.7m 近景，旧 shenyan.glb（TripoSR）→
## 新 shenyan_script（手写干净低模 + 单 surface 合并）。
func _capture_closeup_compare() -> void:
	hud.visible = false
	# before 必须用未合并/未清理的原始 shenyan.glb，才是第三轮真实外观。
	_swap_player_model("shenyan_legacy", true)
	_capture_open_ground(0)
	world.camera.offset = Vector3(0.0, 1.55, 2.7)
	world.camera.look_height = 0.9
	world.camera.snap()
	await get_tree().create_timer(1.4).timeout
	_save_capture("closeup_before")
	_swap_player_model("shenyan")
	world.camera.offset = Vector3(0.0, 1.55, 2.7)
	world.camera.look_height = 0.9
	world.camera.snap()
	await get_tree().create_timer(1.4).timeout
	_save_capture("closeup_after")
	# render_captures.sh 按 <mode>.png 校验产物；再存一份 after 作为该模式的
	# 受控文件，避免对比图被脚本判为失败。
	_save_capture("closeup_compare")
	get_tree().quit()

## 只给截图用：重建玩家 CharacterModel，换模型/身高不变。
func _swap_player_model(model_key: String, raw: bool = false) -> void:
	var old := world.player.character
	if old != null:
		world.player.remove_child(old)
		old.queue_free()
	var cm := CharacterModel.new()
	cm.name = "Character"
	cm.setup(model_key, 1.70, Color.WHITE, 0, true, false, raw)
	cm.set_speed(2.0)
	world.player.add_child(cm)
	world.player.character = cm

## 第四轮 NPC 群像：把 8 个 NPC 排成一排，优先覆盖 6 种配饰，
## 相机拉近到 8m，正面看清斗笠/头巾/背篓/围巾/腰带/提灯与体型差异。
func _capture_npc_variety() -> void:
	hud.visible = false
	world.player.visible = false
	var all: Array[WorldNpc] = []
	for npc_id: String in world.npcs:
		var npc := world.npcs[npc_id] as WorldNpc
		if npc != null:
			all.append(npc)
	# 先按配饰种类各取一个（保证 6 种），再按基础模型补足 8 个。
	var picked: Array[WorldNpc] = []
	var seen_kinds: Dictionary = {}
	for npc: WorldNpc in all:
		var kind := npc.character.accessory_kind if npc.character != null else ""
		if kind != "" and not seen_kinds.has(kind):
			seen_kinds[kind] = true
			picked.append(npc)
	var seen_models: Dictionary = {}
	for npc: WorldNpc in picked:
		seen_models[npc.character.model_key] = true
	for npc: WorldNpc in all:
		if picked.size() >= 8:
			break
		if npc in picked:
			continue
		var model_key: String = npc.character.model_key if npc.character != null else ""
		if not seen_models.has(model_key):
			seen_models[model_key] = true
			picked.append(npc)
	for npc: WorldNpc in all:
		if picked.size() >= 8:
			break
		if npc not in picked:
			picked.append(npc)
	for npc: WorldNpc in all:
		npc.set_dormant(npc not in picked)
	# 开阔地 (-30, 44)：与 shenyan_close 同一片空地，避免被村舍挡住。
	var base_z := 44.0
	var spacing := 1.1
	var start_x := -30.0 - (float(picked.size() - 1) * spacing * 0.5)
	for i in picked.size():
		var npc := picked[i]
		var x := start_x + float(i) * spacing
		var y := world.ground_height_at(x, base_z)
		npc.set_dormant(false)
		npc.global_position = Vector3(x, y, base_z)
		npc.home = Vector2(x, base_z)
		npc.wander_radius = 0.0
		# 背篓/提灯转 20–30° 侧身，让背后的篓和手里的灯在群像里看得见。
		var kind := npc.character.accessory_kind
		var yaw := 0.0
		if kind == "basket":
			yaw = 0.55
		elif kind == "lantern":
			yaw = -0.30
		npc.character.set_direction(Vector3(sin(yaw), 0.0, cos(yaw)))
		npc.character.apply_lod(8.0, true)
		npc.set_scene_budget(true, 8.0)
	# 玩家挪到相机后面，避免被算进同屏预算/挡镜头。
	var py := world.ground_height_at(-30.0, 55.0)
	world.player.teleport(Vector3(-30.0, py, 55.0), 0)
	var gy := world.ground_height_at(-30.0, base_z)
	var focus := Node3D.new()
	focus.name = "VarietyFocus"
	world.add_child(focus)
	focus.global_position = Vector3(-30.0, gy + 1.0, base_z)
	world.camera.target = focus
	world.camera.offset = Vector3(0.0, 1.6, 7.6)
	world.camera.look_height = 0.0
	world.camera.snap()
	var kinds: Array[String] = []
	for npc: WorldNpc in picked:
		kinds.append("%s/%s" % [
			npc.display_name,
			npc.character.accessory_kind if npc.character != null else "-"])
	print("NPC_VARIETY ", ", ".join(PackedStringArray(kinds)))
	await get_tree().create_timer(1.6).timeout
	_save_capture("npc_variety")
	get_tree().quit()

func _capture_anim_walk() -> void:
	hud.visible = false
	_rec_fps = 60.0
	var three_quarter := _capture_mode == "anim_walk_34"
	# Facing 2 (90°) is a side profile; facing 1 (45°) is a 3/4 view.
	# move_right walks along +X so the side view reads as a profile walk.
	# Do not use the courtyard still (-3.9, 11.9): that point already overlaps
	# the fence collider at (~-2.89, 11.6), so the character walks in place and
	# the follow camera freezes the background.
	# Open ground at the official spawn latitude, starting left of center.
	var gy := world.ground_height_at(-30.0, 44.0)
	world.player.teleport(Vector3(-30.0, gy, 44.0), 1 if three_quarter else 2)
	if three_quarter:
		world.camera.offset = Vector3(1.4, 1.55, 2.4)
	else:
		world.camera.offset = Vector3(0.2, 1.50, 3.1)
	world.camera.look_height = 0.9
	world.camera.snap()
	await get_tree().create_timer(0.3).timeout
	var tag := "anim_walk_34" if three_quarter else "anim_walk"
	var dir := "user://%s_frames" % tag
	_start_recording(dir)
	_save_rec_still("%s_start" % tag)
	var walk_start := world.player.global_position
	print("WALK_CAPTURE start ", walk_start)
	Input.action_press("move_right")
	await get_tree().create_timer(0.35).timeout
	_save_rec_still("%s_step" % tag)
	await get_tree().create_timer(1.8).timeout
	_save_rec_still("%s_stride" % tag)
	await get_tree().create_timer(1.6).timeout
	Input.action_release("move_right")
	var walk_end := world.player.global_position
	var travel := Vector2(walk_end.x - walk_start.x, walk_end.z - walk_start.z).length()
	print("WALK_CAPTURE end ", walk_end, " travel=", snapped(travel, 0.001), "m slides=", world.player.get_slide_collision_count())
	await get_tree().create_timer(1.2).timeout
	_save_rec_still("%s_stop" % tag)
	_stop_recording()
	# Mid-clip still is a unique walking frame, not a copy of stride/stop.
	_encode_movie(dir, "res://captures/%s.mp4" % tag, "res://captures/%s.png" % tag, 90, 60.0)
	print("CAPTURE_SAVED res://captures/%s.mp4" % tag)
	get_tree().quit()

func _capture_anim_battle() -> void:
	hud.visible = true
	hud.set_explore_mode(false)
	_rec_fps = 60.0
	_enter_battle("ch2_thug")
	if _capture_mode == "anim_battle_side" and _battle_panel != null:
		var stage: BattleStage = _battle_panel._stage
		if stage != null:
			stage.set_side_camera()
	await get_tree().create_timer(1.0).timeout
	var dir := "user://%s_frames" % ("anim_battle_side" if _capture_mode == "anim_battle_side" else "anim_battle")
	_start_recording(dir)
	_save_rec_still("anim_battle_idle_side" if _capture_mode == "anim_battle_side" else "anim_battle_idle")
	# Real fight through resolve_action (not the capture-only play_demo):
	# two sword skills, a basic cut while the thug winds up, guard the heavy,
	# then a finishing cut so the enemy fall plays on a real victory.
	if _battle_panel != null:
		var plan: Array[String] = ["skill", "skill", "attack", "guard", "attack"]
		var stills: Array[String] = [
			"anim_battle_skill1",
			"anim_battle_skill2",
			"anim_battle_charge",
			"anim_battle_guard",
			"anim_battle_finish",
		]
		for i in plan.size():
			if _battle_panel.logic != null and _battle_panel.logic.call("is_over"):
				break
			print("BATTLE_ACTION ", plan[i], " frame=", _rec_idx)
			await _battle_panel.resolve_action(plan[i])
			await get_tree().create_timer(0.5).timeout
			var still_name := stills[i]
			if _capture_mode == "anim_battle_side":
				still_name = still_name + "_side"
			_save_rec_still(still_name)
	# Hold the landed pose at least 0.5 s after it freezes (plus the 0.5 s
	# wait already spent after resolve_action, which includes the fall).
	await get_tree().create_timer(1.2).timeout
	var end_name := "anim_battle_end_side" if _capture_mode == "anim_battle_side" else "anim_battle_end"
	_save_rec_still(end_name)
	_stop_recording()
	var tag := "anim_battle_side" if _capture_mode == "anim_battle_side" else "anim_battle"
	_encode_movie(dir, "res://captures/%s.mp4" % tag, "res://captures/%s.png" % tag, 180, 60.0)
	print("CAPTURE_SAVED res://captures/%s.mp4" % tag)
	get_tree().quit()

func _capture_anim_npc() -> void:
	hud.visible = false
	var dir := "user://anim_npc_frames"
	_clear_frame_dir(dir)
	# 林照晚 at the bamboo path, then 葛三秤 at the yiting.
	await _record_npc_walk("linzhaowan", Vector3(-4.2, 0.0, -12.0), 3.2, dir, 1)
	# Stage 葛三秤 on the same open path; at the yiting he starts dormant
	# and is easy to hide behind the pavilion posts.
	await _record_npc_walk("gesancheng", Vector3(-1.2, 0.0, -10.5), 3.2, dir, _rec_idx)
	_stop_recording()
	_encode_movie(dir, "res://captures/anim_npc.mp4", "res://captures/anim_npc.png", 36)
	print("CAPTURE_SAVED res://captures/anim_npc.mp4")
	get_tree().quit()

func _record_npc_walk(npc_id: String, fallback_pos: Vector3, seconds: float, dir: String, start_or_continue: int) -> void:
	var npc := world.get_npc(npc_id)
	if npc == null:
		push_warning("NPC_CAPTURE missing " + npc_id)
		return
	if npc.has_method("set_dormant"):
		npc.set_dormant(false)
	npc.visible = true
	# Stage on the provided open-ground mark so architecture does not hide them.
	npc.global_position = fallback_pos
	var model := npc.find_child("Model", true, false) as Node3D
	if model == null:
		push_warning("NPC_CAPTURE no model " + npc_id)
		return
	var anim := CharacterAnim.new()
	anim.attach(npc, model)
	# A slightly unhurried walk for the close-up; scale matches the slide.
	var walk_speed := 1.85
	anim.set_walk_move_speed(walk_speed)
	# Hide the player so the camera (which follows them) can sit on the NPC
	# without 沈砚 filling the frame.
	var saved_visible := world.player.visible
	world.player.visible = false
	world.player.teleport(npc.global_position, 0)
	world.camera.offset = Vector3(0.35, 1.45, 2.55)
	world.camera.look_height = 0.9
	# Face the camera-right so a walk to +X reads clearly.
	npc.rotation.y = 0.0
	if model != null:
		model.rotation.y = PI * 0.5
	world.camera.snap()
	await get_tree().create_timer(0.25).timeout
	if start_or_continue <= 1:
		_start_recording(dir)
	# Walk a few steps to +X, then stop into idle.
	var saved_ref := npc.player_ref
	npc.player_ref = null
	var forward := Vector3(1.0, 0.0, 0.0)
	anim.set_moving(true)
	var t := 0.0
	while t < seconds:
		var dt := 1.0 / 24.0
		npc.global_position += forward * walk_speed * dt
		world.player.global_position = npc.global_position
		world.camera.snap()
		await get_tree().create_timer(dt).timeout
		t += dt
	anim.set_moving(false)
	await get_tree().create_timer(1.4).timeout
	npc.player_ref = saved_ref
	world.player.visible = saved_visible

func _clear_frame_dir(dir: String) -> void:
	var path := ProjectSettings.globalize_path(dir)
	DirAccess.make_dir_recursive_absolute(path)
	var d := DirAccess.open(path)
	if d == null:
		return
	d.list_dir_begin()
	var fn := d.get_next()
	while fn != "":
		if not d.current_is_dir():
			d.remove(fn)
		fn = d.get_next()

func _start_recording(dir: String) -> void:
	_clear_frame_dir(dir)
	_rec_dir = ProjectSettings.globalize_path(dir)
	_rec_idx = 1
	_rec_acc = 0.0
	_recording = true
	_dump_frame()

func _stop_recording() -> void:
	_recording = false

func _dump_frame() -> void:
	if _rec_dir == "":
		return
	var image := get_viewport().get_texture().get_image()
	if image != null:
		image.save_png("%s/frame_%04d.png" % [_rec_dir, _rec_idx])
		_rec_idx += 1


func _save_rec_still(name: String) -> void:
	_dump_frame()
	var src := "%s/frame_%04d.png" % [_rec_dir, _rec_idx - 1]
	var dest := ProjectSettings.globalize_path("res://captures/%s.png" % name)
	if FileAccess.file_exists(src):
		DirAccess.copy_absolute(src, dest)
		print("CAPTURE_SAVED res://captures/%s.png frame=" % name, _rec_idx - 1)

func _encode_movie(frame_dir: String, mp4: String, still: String, still_index: int, fps: float = REC_FPS) -> void:
	var frames := ProjectSettings.globalize_path(frame_dir)
	var out := ProjectSettings.globalize_path(mp4)
	var still_src := "%s/frame_%04d.png" % [frames, still_index]
	if not FileAccess.file_exists(still_src):
		var mid := maxi(1, _rec_idx / 2)
		still_src = "%s/frame_%04d.png" % [frames, mid]
	if FileAccess.file_exists(still_src):
		var st := ProjectSettings.globalize_path(still)
		DirAccess.copy_absolute(still_src, st)
		print("CAPTURE_SAVED ", still)
	var args := PackedStringArray([
		"-y", "-framerate", str(fps), "-i", frames + "/frame_%04d.png",
		"-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "18", out,
	])
	OS.execute("ffmpeg", args)
	if FileAccess.file_exists(out):
		print("MOVIE_OK ", mp4)
	else:
		push_warning("MOVIE_FAILED " + mp4)
