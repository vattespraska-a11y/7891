# res://tests/run_tests_hd2d.gd
# godot --headless --path . --script res://tests/run_tests_hd2d.gd
extends SceneTree
## 《山河剑行》Godot 4.7.2 · 3D 卡通角色 + HD-2D 质感场景 Headless 验收测试套件：
## 覆盖：Jolt 3D CharacterBody3D 移动/落地/墙体碰撞、5 槽模块化换装与卡通/描边着色器、
## HD-2D 推拉相机与 Forward+/Mobile/Compatibility 三渲染器景深降级、8 件 GLB + 8 张点阵贴图、
## SaveManager 原子存读与 100 组模糊测试、旧档迁移与支线回执一致、DialogueDB、
## BattleLogic 破防处决与野外战、悬赏轮换与 21-30 境界段、13 剧情点 + 18 散人 + 动态机缘 + 20 人演武场，
## 以及经由 MainHD2D 跑完三章主线 + 5 支线 + 7 场战斗 + 战后调息 + 重启读档全闭环。

class AutoDialoguePanel extends DialoguePanel:
	func _ready() -> void:
		set_process(false)
		set_process_unhandled_input(false)
	func show_line(_node: Dictionary, _speaker: String, _text: String, _portrait: String, _side: String) -> void:
		line_done.emit.call_deferred()
	func show_choices(_options: Array) -> void:
		choice_selected.emit.call_deferred(0)
	func hide_dialogue() -> void:
		pass

var passed := 0
var failed := 0

func _initialize() -> void:
	await _run_all()
	print("GODOT_HD2D_TESTS_SUMMARY passed=%d failed=%d" % [passed, failed])
	quit(1 if failed > 0 else 0)

func _check(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		push_error("FAIL %s" % label)

func _run_all() -> void:
	await process_frame
	for t: String in [
		"test_player_3d_jolt_movement_and_collision",
		"test_modular_character_rig_and_toon_shaders",
		"test_hd2d_camera_dof_and_renderer_fallback",
		"test_save_manager_atomic_roundtrip",
		"test_save_migration_receipt_and_fuzz_100",
		"test_dialogue_db_loaded_and_valid",
		"test_battle_logic_combat_and_posture_execute",
		"test_bounty_alternation_and_level_bands",
		"test_hd2d_3d_glbs_and_pixel_textures_load",
		"test_qingxi_seasons",
		"test_crowd_detail",
		"test_world_3d_regions_npcs_encounters_and_crowd",
		"test_encounter_visuals",
		"test_input_encounters_and_backup",
		"test_main_scene_hd2d_e2e_three_chapters",
	]:
		var ok: Variant = await call(t)
		if ok != true:
			failed += 1
			push_error("FAIL %s: did not return true (runtime error?)" % t)

func test_player_3d_jolt_movement_and_collision() -> bool:
	var arena := Node3D.new()
	root.add_child(arena)

	# 连续 BoxShape3D 地面（严格遵守 AGENTS.md，禁用 WorldBoundaryShape3D）
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 2
	var fcol := CollisionShape3D.new()
	var fbox := BoxShape3D.new()
	fbox.size = Vector3(80.0, 2.0, 80.0)
	fcol.shape = fbox
	fcol.position = Vector3(0.0, -1.0, 0.0)
	floor_body.add_child(fcol)
	arena.add_child(floor_body)

	var player_scene := load("res://scenes/player_3d.tscn") as PackedScene
	_check(player_scene != null, "player_3d_scene_loads")
	if player_scene == null:
		arena.queue_free()
		return true

	var player := player_scene.instantiate() as Player3D
	_check(player != null, "player_3d_instantiates")
	arena.add_child(player)
	player.global_position = Vector3(0.0, 0.4, 0.0)
	for _k in range(12):
		await physics_frame
	_check(player.is_on_floor(), "player_3d_lands_on_floor")

	var start_pos := player.global_position
	Input.action_press("move_right")
	for _i in range(15):
		await physics_frame
	Input.action_release("move_right")
	_check(player.global_position.x > start_pos.x + 1.0, "player_3d_moves_right")
	_check(absf(player.global_position.z - start_pos.z) < 0.2, "player_3d_no_z_drift")

	var wall := StaticBody3D.new()
	wall.collision_layer = 2
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.0, 4.0, 12.0)
	col.shape = shape
	wall.add_child(col)
	arena.add_child(wall)
	wall.global_position = player.global_position + Vector3(1.8, 2.0, 0.0)
	await physics_frame

	var wall_x := wall.global_position.x
	Input.action_press("move_right")
	for _j in range(25):
		await physics_frame
	Input.action_release("move_right")
	_check(player.global_position.x < wall_x, "player_3d_stopped_by_wall")

	_check(player.trigger_dash(), "player_3d_dash_triggers")
	_check(not player.trigger_dash(), "player_3d_dash_cooldown_blocks_spam")

	player.teleport_meters(Vector2(-18.5, 27.5))
	var gs := root.get_node_or_null("GameState")
	var gp: Vector3 = gs.get("player_position") as Vector3
	_check(absf(gp.x + 18.5) < 0.01 and absf(gp.z - 27.5) < 0.01, "player_3d_teleport_syncs_gamestate")

	arena.queue_free()
	await process_frame
	return true

func test_modular_character_rig_and_toon_shaders() -> bool:
	var rig := CharacterRig3D.new()
	root.add_child(rig)
	await process_frame
	_check(rig.has_all_modular_slots(), "rig_has_all_5_modular_slots")

	_check(rig.skeleton.get_bone_count() >= 27, "hero_hd_bones")
	var elbow := rig.skeleton.find_bone("forearm_r")
	var shin := rig.skeleton.find_bone("shin_l")
	var before := rig.skeleton.get_bone_pose_rotation(elbow)
	var rest := rig.skeleton.get_bone_pose_rotation(shin)
	rig.update_motion(0.06,6.0,false,0.0)
	_check(not rest.is_equal_approx(rig.skeleton.get_bone_pose_rotation(shin)), "hero_bends_knee")
	rig.update_motion(0.10,0,false,0.14)
	_check(not before.is_equal_approx(rig.skeleton.get_bone_pose_rotation(elbow)), "hero_bends_elbow")
	_check(rig._drawn and rig._slash_arc.visible, "hero_draws_sword")
	rig.update_motion(0.28,0,false,0)
	_check(not rig._drawn and not rig._slash_arc.visible,"hero_sheathes_sword")
	# Repeat at 60 Hz to verify the entire transition, including hand and blade tracking.
	var at_rest := rig.skeleton.get_bone_pose_rotation(rig.skeleton.find_bone("chest"))
	var knuckle := rig._fingers[0].transform
	var min_height := 0.0
	var min_yaw := 1.0
	var max_yaw := -1.0
	var max_slip := 0.0
	var arc_frames := 0
	var curled := false
	for tick in 27:
		var remaining := CharacterRig3D.CUT_DURATION-tick/60.0
		rig.update_motion(1.0/60.0,0,false,remaining)
		var handle := rig._sword_pivot.transform*Vector3(0,-0.205,0)
		var hand_id := rig.skeleton.find_bone("hand_r")
		var grip := rig._palm.transform*(rig.skeleton.get_bone_global_rest(hand_id).origin+Vector3(0.002,-0.052,0))
		max_slip = maxf(max_slip,handle.distance_to(grip))
		min_height = minf(min_height,rig.skeleton.get_bone_pose_position(0).y)
		var yaw := rig.skeleton.get_bone_pose_rotation(rig.skeleton.find_bone("chest")).angle_to(at_rest)
		if tick == 6:
			min_yaw = rig.skeleton.get_bone_global_pose(rig.skeleton.find_bone("chest")).basis.z.x
		if tick == 18:
			max_yaw = rig.skeleton.get_bone_global_pose(rig.skeleton.find_bone("chest")).basis.z.x
		if rig._slash_arc.visible and rig._slash_arc.mesh.get_surface_count() == 1:
			arc_frames += 1
			curled = not rig._fingers[0].transform.is_equal_approx(knuckle) and yaw > 0.1
	_check(max_slip < 0.001, "cut_grip_tracks_hand")
	_check(curled and arc_frames >= 8 and arc_frames <= 11, "cut_curl_and_trail_window")
	_check(min_height < -0.08 and min_height > -0.11, "cut_weight_transfer")
	_check(min_yaw*max_yaw < 0.0 and absf(max_yaw-min_yaw)>0.6, "cut_chest_reverses")
	rig.update_motion(0.02,0,false,0.0)
	_check(rig._fingers[0].transform.is_equal_approx(knuckle) and not rig._drawn, "cut_resets_hand")
	var suit := rig.outfit_slot.get_node("BluedSteel") as MeshInstance3D
	_check(suit.skin != null and suit.get_node(suit.skeleton)==rig.skeleton, "armor_weighted_to_main_rig")
	var face := rig.body_slot.find_child("ShenYanFace",true,false) as MeshInstance3D
	_check(face.mesh.get_aabb().size.z > 0.19 and face.mesh.get_aabb().size.y > 0.24, "face_has_depth")
	# 修正《主角三视图v2》规则：左腰佩剑 (-X)，右腰单枚玉佩 (+X)
	var sword_piv := rig.weapon_slot.get_node_or_null("WeaponPivot") as Node3D
	var jade_pend := rig.accessory_slot.get_node_or_null("JadePendant") as Node3D
	_check(sword_piv != null and sword_piv.position.x < -0.1, "rig_sword_strictly_on_left_hip")
	_check(jade_pend != null and jade_pend.position.x > 0.1, "rig_jade_strictly_on_right_hip")

	var robe_mesh := rig.outfit_slot.get_node("RobeChest") as MeshInstance3D
	var mat := robe_mesh.material_override as StandardMaterial3D
	_check(mat != null and mat.roughness > 0.5 and mat.next_pass == null, "hero_physical_cloth_without_outline")
	_check(face.mesh.get_faces().size() > 80000 and rig.hair_slot.find_child("HairInk",true,false) != null, "blender_sculpt_in_bone_slots")
	# 运行时模块化热换装（蓝队 -> 红队）不丢槽位
	rig.apply_palette(Npc3D.IDENTITY_PALETTES["team_red"])
	_check(rig.has_all_modular_slots(), "rig_modular_swap_preserves_5_slots")
	var swapped_robe := rig.outfit_slot.get_node_or_null("RobeChest") as MeshInstance3D
	var swapped_mat := swapped_robe.material_override as StandardMaterial3D
	var swapped_col := swapped_mat.albedo_color
	_check(swapped_col.r > swapped_col.b + 0.25, "rig_palette_swap_updates_shader_color")

	rig.queue_free()
	await process_frame
	return true

func test_hd2d_camera_dof_and_renderer_fallback() -> bool:
	var rig := Hd2dCameraRig.new()
	var overlay := ColorRect.new()
	root.add_child(rig)
	root.add_child(overlay)
	await process_frame
	rig.bind_compat_overlay(overlay)

	# Forward+ 开启硬件景深、隐藏 Compatibility 替代层
	rig.apply_renderer_profile("forward_plus")
	_check(rig.using_hardware_dof and rig.camera_attributes.dof_blur_far_enabled and not overlay.visible, "cam_forward_plus_uses_hardware_dof")

	# Mobile 与 GL Compatibility 均关闭高代价硬件景深并启用轻量 5-tap 移轴替代层（真机稳帧防卡顿）
	rig.apply_renderer_profile("mobile")
	_check((not rig.using_hardware_dof) and (not rig.camera_attributes.dof_blur_far_enabled) and overlay.visible, "cam_mobile_uses_lightweight_tiltshift")
	_check(rig.physics_interpolation_mode == Node.PHYSICS_INTERPOLATION_MODE_OFF, "cam_disables_self_physics_interp")

	# GL Compatibility 关闭硬件景深并启用 5-tap 移轴替代层
	rig.apply_renderer_profile("gl_compatibility")
	_check((not rig.using_hardware_dof) and (not rig.camera_attributes.dof_blur_far_enabled) and overlay.visible, "cam_compat_enables_tiltshift_fallback")

	# 风格锚点 v1 精确色板与零暗角断言
	_check(Hd2dMaterials.PAL_TEAL == Color("#627F76") and Hd2dMaterials.PAL_VERMILION == Color("#BD6E62") and Hd2dMaterials.PAL_INDIGO == Color("#7583A8"), "anchor_v1_exact_palette_locked")
	var ts_mat := ShaderMaterial.new()
	ts_mat.shader = preload("res://shaders/hd2d_compat_tiltshift.gdshader")
	var vig_default: Variant = ts_mat.shader.get_shader_uniform_list()
	_check(typeof(vig_default) == TYPE_ARRAY and (vig_default as Array).size() >= 6, "anchor_v1_tiltshift_shader_uniforms_valid")

	# 推拉缩放钳制与动态景深焦距联动（默认固定 45° 俯视）
	_check(absf(rig.pitch_deg - 45.0) < 0.01, "anchor_v1_default_pitch_45_deg")
	rig.set_zoom(2.0)
	_check(absf(rig.zoom_distance - rig.min_zoom) < 0.01, "cam_zoom_clamps_min")
	rig.set_zoom(99.0)
	_check(absf(rig.zoom_distance - rig.max_zoom) < 0.01, "cam_zoom_clamps_max")
	rig.set_zoom(20.0)
	rig.snap_to_target()
	_check(rig.camera_attributes.dof_blur_far_distance > rig.camera_attributes.dof_blur_near_distance + 8.0, "cam_dof_focus_band_tracks_distance")

	rig.queue_free()
	overlay.queue_free()
	await process_frame
	return true

func test_save_manager_atomic_roundtrip() -> bool:
	var gs := root.get_node_or_null("GameState")
	var sm := root.get_node_or_null("SaveManager")
	_check(gs != null and sm != null, "autoloads_gamestate_savemanager_present")
	if gs == null or sm == null:
		return true
	var test_path := "user://test_2d_atomic_save.json"
	sm.call("delete_save", test_path)

	gs.call("reset_new_game")
	gs.set("player_position", Vector3(-18.5, 0.0, 22.5))
	var r1: Dictionary = gs.call("save_game", test_path) as Dictionary
	_check(bool(r1.get("ok", false)) and str(r1.get("saved_at", "")) != "", "save_manager_first_save_ok_with_timestamp")

	gs.set("player_position", Vector3(-10.0, 0.0, 12.0))
	var r2: Dictionary = gs.call("save_game", test_path) as Dictionary
	_check(bool(r2.get("ok", false)), "save_manager_second_save_rotates_bak")

	var loaded: Dictionary = sm.call("load_state", test_path) as Dictionary
	_check(bool(loaded.get("ok", false)), "save_manager_primary_load_ok")
	var pd: Dictionary = (loaded.get("data", {}) as Dictionary).get("player", {}) as Dictionary
	var pos: Array = pd.get("position", []) as Array
	_check(pos.size() >= 3 and absf(float(pos[0]) - (-10.0)) < 0.05, "save_manager_primary_pos_matches")

	# 截断主档验证 .bak 自动恢复
	var f := FileAccess.open(test_path, FileAccess.WRITE)
	if f != null:
		f.store_string("{\"schemaVersion\": 1, \"broken")
		f.close()
	var rec: Dictionary = sm.call("load_state", test_path) as Dictionary
	_check(bool(rec.get("ok", false)) and bool(rec.get("recovered", false)), "save_manager_recovers_from_bak")
	sm.call("delete_save", test_path)
	return true

func test_save_migration_receipt_and_fuzz_100() -> bool:
	var gs := root.get_node_or_null("GameState")
	var sm := root.get_node_or_null("SaveManager")
	var p := "user://test_2d_fuzz.json"
	sm.call("delete_save", p)

	# 1) 旧版 v1 存档自动迁移
	var v1 := {
		"version": 1,
		"flags": {"battle.liheng.won": true},
		"quests": {
			"main.zhouCommission": "delivered",
			"side": {"schemaVersion": 1, "state": "bothMet", "rewardReceipt": null},
		},
		"player": {"hp": 80, "potions": 1, "position": [-30.0, 0.0, 44.0], "facing": 2},
	}
	var f1 := FileAccess.open(p, FileAccess.WRITE)
	f1.store_string(JSON.stringify(v1))
	f1.close()
	var r_v1: Dictionary = gs.call("load_game", p) as Dictionary
	_check(bool(r_v1.get("ok", false)), "save_v1_loads")
	_check(str(gs.get("side_state")) == "ready", "save_v1_merges_bothMet_to_ready")
	_check(str(gs.get("ch2_main_state")) == "available", "save_v1_unlocks_ch2_available")

	# 2) INV-04 回归：矛盾回执（completed 但 rewardReceipt=null）必须停用且原样保留块
	var v_contra := {
		"version": 3,
		"flags": {"battle.liheng.won": true},
		"quests": {
			"main.zhouCommission": "delivered",
			"side": {"schemaVersion": 1, "state": "completed", "rewardReceipt": null},
		},
	}
	var f2 := FileAccess.open(p, FileAccess.WRITE)
	f2.store_string(JSON.stringify(v_contra))
	f2.close()
	gs.call("load_game", p)
	_check(str(gs.call("get_quest_state", "side.bambooCompanions")) == "disabled", "inv04_contradictory_receipt_disables_side")
	var rt_contra: Dictionary = (gs.call("to_dict") as Dictionary)["quests"] as Dictionary
	_check(str((rt_contra["side"] as Dictionary).get("state", "")) == "completed" and (rt_contra["side"] as Dictionary).get("rewardReceipt") == null, "inv04_contradictory_block_preserved_verbatim")

	# 3) INV-05 回归：未知未来 schemaVersion=99 支线块运行期停用，to_dict 原样无损透传
	var v_unk := {
		"version": 3,
		"flags": {"battle.liheng.won": true},
		"quests": {
			"main.zhouCommission": "delivered",
			"side": {"schemaVersion": 99, "state": "futureState", "rewardReceipt": "future.v99", "extraFuture": 42},
		},
	}
	var f3 := FileAccess.open(p, FileAccess.WRITE)
	f3.store_string(JSON.stringify(v_unk))
	f3.close()
	gs.call("load_game", p)
	_check(str(gs.call("get_quest_state", "side.bambooCompanions")) == "disabled", "inv05_future_schema_disables_side")
	var rt_unk: Dictionary = ((gs.call("to_dict") as Dictionary)["quests"] as Dictionary)["side"] as Dictionary
	_check(int(rt_unk.get("schemaVersion", 0)) == 99 and str(rt_unk.get("state", "")) == "futureState" and int(rt_unk.get("extraFuture", 0)) == 42, "inv05_future_schema_preserved_verbatim")

	# 4) 高版本 v4 拒绝
	var v4 := v1.duplicate(true)
	v4["version"] = 4
	var f4 := FileAccess.open(p, FileAccess.WRITE)
	f4.store_string(JSON.stringify(v4))
	f4.close()
	var r_v4: Dictionary = sm.call("load_state", p) as Dictionary
	_check(not bool(r_v4.get("ok", false)), "save_future_v4_rejected")

	# 5) 100 组随机截断/乱码/类型混淆模糊测试
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261214
	var valid_json := JSON.stringify(gs.call("to_dict"))
	var bad_accepted := 0
	for i in 100:
		sm.call("delete_save", p)
		var bad_txt := ""
		match i % 5:
			0: bad_txt = valid_json.substr(0, rng.randi_range(0, maxi(1, valid_json.length() - 2)))
			1:
				for _k in rng.randi_range(1, 60):
					bad_txt += char(rng.randi_range(32, 126))
			2: bad_txt = ["[]", "123", "\"str\"", "null", "true"][rng.randi_range(0, 4)]
			3: bad_txt = JSON.stringify({"version": 3, "flags": [1, 2], "quests": "bad", "player": {"hp": "NaN", "position": [1, 2]}})
			4: bad_txt = JSON.stringify({"version": 1.5, "flags": {}, "quests": {"main.zhouCommission": "accepted", "side": {"schemaVersion": 1, "state": "locked"}}})
		var fx := FileAccess.open(p, FileAccess.WRITE)
		fx.store_string(bad_txt)
		fx.close()
		if bool((sm.call("load_state", p) as Dictionary).get("ok", false)):
			bad_accepted += 1
	sm.call("delete_save", p)
	_check(bad_accepted == 0, "save_fuzz_100_all_rejected")
	gs.call("reset_new_game")
	return true

func test_dialogue_db_loaded_and_valid() -> bool:
	var ddb := root.get_node_or_null("DialogueDB")
	_check(ddb != null, "autoload_dialogue_db_present")
	if ddb == null:
		return true
	var errs: Array = ddb.call("validate") as Array
	_check(errs.is_empty(), "dialogue_db_graph_valid_zero_errors")
	var picked: Dictionary = ddb.call("pick_dialogue", "village.zhoubo") as Dictionary
	_check(not picked.is_empty(), "dialogue_db_picks_village_zhoubo")
	return true

func test_battle_logic_combat_and_posture_execute() -> bool:
	var BattleLogicScript := load("res://scripts/battle/battle_logic.gd")
	var BattleDataScript := load("res://scripts/battle/battle_data.gd")
	_check(BattleLogicScript != null and BattleDataScript != null, "battle_scripts_load")
	if BattleLogicScript == null:
		return true
	var logic: RefCounted = BattleLogicScript.new()
	_check(bool(logic.call("set_battle_id", "liheng")), "battle_logic_sets_liheng")
	var hp_before: int = int(logic.get("enemy_hp"))
	var res: Dictionary = logic.call("take_turn", "attack") as Dictionary
	_check(int(res.get("player_damage", 0)) >= 1, "battle_logic_attack_deals_damage")
	_check(int(logic.get("enemy_hp")) < hp_before, "battle_logic_enemy_hp_drops")

	# INV-09 回归：主动破防当回合敌失衡，但保留 enemy_broken 供下回合施展【山河处决】
	var b2: RefCounted = BattleLogicScript.new(100, 2)
	b2.set("wuxia_depth", true)
	b2.call("set_battle_id", "ch3_chutie")
	b2.set("enemy_posture", 80)
	var r_brk: Dictionary = b2.call("take_turn", "skill") as Dictionary
	_check(bool(r_brk.get("enemy_broke", false)) and bool(r_brk.get("enemy_stunned", false)), "inv09_offensive_break_stuns_enemy")
	_check(bool(b2.get("enemy_broken")) and bool(b2.call("can_act", "execute")), "inv09_execute_reachable_next_turn")
	var r_exe: Dictionary = b2.call("take_turn", "execute") as Dictionary
	_check(bool(r_exe.get("ok", false)) and int(r_exe.get("player_damage", 0)) >= 20, "inv09_execute_deals_heavy_damage")
	_check(not bool(b2.get("enemy_broken")), "inv09_execute_clears_break_no_infinite_stun")

	# 野外战斗档案覆盖
	for wid: String in ["wild_skirmish", "wild_enc.farmland.hound", "wild_enc.bamboo.assassin", "wild_enc.wild.wolf"]:
		_check(bool(BattleDataScript.has_battle(wid)), "battle_data_has_%s" % wid)
	return true

func test_bounty_alternation_and_level_bands() -> bool:
	var gs := root.get_node_or_null("GameState")
	gs.call("reset_new_game")
	# INV-11 回归：悬赏在 combat 与 explore 之间正常交替
	var a1: Dictionary = gs.call("accept_next_bounty") as Dictionary
	_check(bool(a1.get("ok", false)) and str(gs.get("bounty_kind")) == "combat", "inv11_bounty_first_combat")
	gs.call("advance_bounty", "combat", 2)
	var c1: Dictionary = gs.call("claim_bounty_reward") as Dictionary
	_check(bool(c1.get("ok", false)) and int(gs.get("gold")) == 90, "inv11_bounty_combat_reward_paid")
	var a2: Dictionary = gs.call("accept_next_bounty") as Dictionary
	_check(bool(a2.get("ok", false)) and str(gs.get("bounty_kind")) == "explore", "inv11_bounty_alternates_to_explore")
	gs.call("advance_bounty", "explore", 3)
	var c2: Dictionary = gs.call("claim_bounty_reward") as Dictionary
	_check(bool(c2.get("ok", false)) and int(gs.call("item_count", "herb_rare")) >= 1, "inv11_bounty_explore_reward_paid")

	# INV-10 回归：满级 20 级可看懂 21-30 传说机缘段
	gs.set("level", 20)
	_check(bool(gs.call("can_understand", "21-30")), "inv10_max_level_understands_21_30")
	gs.call("reset_new_game")
	return true

func test_hd2d_3d_glbs_and_pixel_textures_load() -> bool:
	var glbs := [
		"shanhe_jian",
		"wuxia_octagonal_pavilion",
		"wuxia_mountain_gate",
		"wuxia_inn",
		"wuxia_stone_bridge",
		"wuxia_bamboo_clump",
		"wuxia_stone_stele",
		"wuxia_swordsman",
	]
	for gname: String in glbs:
		var packed := Hd2dMaterials.load_glb_scene(gname)
		_check(packed != null, "glb_3d_loads_%s" % gname)

	var texs := [
		"tile_stone_flag",
		"tile_grass_meadow",
		"tile_earth_road",
		"tile_cliff_rock",
		"tile_white_wall",
		"tile_dark_roof",
		"tile_wood_pillar",
		"tile_foliage_pixel",
	]
	for tname: String in texs:
		var tex := Hd2dMaterials.load_pixel_tex(tname)
		_check(tex != null and tex.get_width() == 64 and tex.get_height() == 64, "hd2d_pixel_tex_64x64_%s" % tname)
	return true

func test_world_3d_regions_npcs_encounters_and_crowd() -> bool:
	var gs := root.get_node_or_null("GameState")
	gs.call("reset_new_game")
	var w := ShanheWorld3D.new()
	root.add_child(w)
	await process_frame
	_check(w.regions.size() == 16, "world_3d_loaded_16_regions")
	_check(w.sun_light != null and w.world_env != null and w.camera_rig != null, "world_3d_has_sun_env_camera")

	# 全部 13 个剧情点必须生成
	var vis_pts: Array = gs.get("VISIBILITY_POINTS") as Array
	var missing_pts := 0
	for pt: Variant in vis_pts:
		if w.story_npc_for_point(str(pt)) == null:
			missing_pts += 1
	_check(missing_pts == 0, "world_3d_spawns_all_13_story_points")

	var ambient_cnt := 0
	for k: String in w.npcs:
		var n := w.npcs[k] as Npc3D
		if n != null and not n.is_story():
			ambient_cnt += 1
	_check(ambient_cnt == 18, "world_3d_spawns_18_ambient_npcs")
	_check(w._encounter_nodes.size() >= 16, "world_3d_spawns_encounters_across_regions")

	# 新档默认出生在青溪村，距周伯 < 12m
	var zhoubo := w.story_npc_for_point("village.zhoubo")
	_check(zhoubo != null and w.player.get_position_meters().distance_to(zhoubo.home) < 12.0, "world_3d_spawns_near_zhoubo")

	# 演武场 20 人同屏红蓝测试编组 + 色盲友好形状队标断言
	var crowd_cnt := w.spawn_arena_crowd_preview(Vector2(30.0, 18.0))
	_check(crowd_cnt == 20, "world_3d_spawns_20_arena_crowd_fighters")
	var emblem_cnt := 0
	for f_node in w._crowd_root.get_children():
		if f_node.get_node_or_null("TeamShapeEmblem") != null:
			emblem_cnt += 1
	_check(emblem_cnt == 20, "anchor_v1_all_20_fighters_have_colorblind_shape_emblems")

	# 真机回归 1：人不能穿过民居 HouseNorthA（中心 (-26.5, 25.5)，南墙在 Z=28.4）
	w.player.teleport_meters(Vector2(-26.5, 30.2))
	for _a in range(6):
		await physics_frame
	Input.action_press("move_up")
	for _b in range(32):
		await physics_frame
	Input.action_release("move_up")
	_check(w.player.global_position.z > 28.0, "world_3d_house_blocks_player")

	_check_landmarks(w)
	# 从客栈东侧外部出发，确认靠近后被阻挡。旋转房屋沿 z=29 的墙面与最东顶点不同。
	w.player.teleport_meters(Vector2(-33.7, 29.0))
	for _c in range(6):
		await physics_frame
	_check(w.player.get_position_meters().distance_to(Vector2(-33.7, 29.0)) < 0.03, "inn_start_outside")
	Input.action_press("move_left")
	for _d in range(32):
		await physics_frame
	Input.action_release("move_left")
	var inn := w.find_children("GLB_wuxia_inn_*", "Node3D", true, false)[0] as Node3D
	var local_x := inn.to_local(w.player.global_position).x
	_check(local_x > 4.86 and local_x < 5.35 and w.player.global_position.x < -34.0, "world_3d_inn_glb_blocks_player")

	for region: Dictionary in w.regions:
		if region.feature == "wild" or region.pois.is_empty():
			continue
		var target := Vector2(region.pois[0][0], region.pois[0][1])
		w.player.teleport_meters(target)
		for _frame in range(6):
			await physics_frame
		_check(w.player.get_position_meters().distance_to(target) < 0.03, "safe_teleport_" + region.id)

	# 真机回归 3：不能直接踩水过河（Z=34.0 非桥口，西岸挡水墙在 X=-19.0）
	w.player.teleport_meters(Vector2(-21.2, 34.0))
	for _e in range(6):
		await physics_frame
	Input.action_press("move_right")
	for _f in range(28):
		await physics_frame
	Input.action_release("move_right")
	_check(w.player.global_position.x < -19.0, "world_3d_canal_bank_blocks_water_walk")

	# 真机回归 4：石拱桥东西贯通两岸，玩家可顺滑从西桥头 (-22.0, 41.0) 登桥过河抵达东岸 (>-10.5)
	w.player.teleport_meters(Vector2(-22.0, 41.0))
	for _g in range(6):
		await physics_frame
	var peak_y := 0.0
	Input.action_press("move_right")
	for _h in range(125):
		await physics_frame
		peak_y = maxf(peak_y, w.player.global_position.y)
	Input.action_release("move_right")
	_check(w.player.global_position.x > -10.5 and peak_y > 0.65, "world_3d_bridge_connects_both_banks_walkable")

	var r_name: String = w.switch_realm("cangwu")
	_check(r_name.contains("苍梧山"), "world_3d_switch_realm_cangwu")
	w.switch_realm("village")
	w.queue_free()
	await process_frame
	return true

func test_main_scene_hd2d_e2e_three_chapters() -> bool:
	var gs := root.get_node_or_null("GameState")
	var sm := root.get_node_or_null("SaveManager")
	var scratch_save := "user://test_hd2d_e2e_main.json"
	sm.call("delete_save", scratch_save)
	gs.call("reset_new_game")

	var main_packed := load("res://scenes/main.tscn") as PackedScene
	_check(main_packed != null, "main_scene_hd2d_loads")
	if main_packed == null:
		return true
	var main_inst := main_packed.instantiate()
	main_inst.set("_save_path", scratch_save)
	root.add_child(main_inst)
	for _i in range(4):
		await process_frame

	var world: ShanheWorld3D = main_inst.get_node_or_null("World3D") as ShanheWorld3D
	var hud: Node = main_inst.get_node_or_null("HUD")
	var runner: Node = main_inst.get_node_or_null("DialogueRunner")
	_check(world != null and hud != null and runner != null, "main_has_world_hud_runner")
	_check(hud.has_method("toggle_map"), "hud_has_toggle_map")

	# 用无头自动面板替换 DialogueRunner 面板，经由 Main2D._interact_npc() 真跑三章 + 5 支线 + 7 战
	var auto_panel := AutoDialoguePanel.new()
	root.add_child(auto_panel)
	runner.call("bind", auto_panel)

	var talk_pt := func(pt: String) -> void:
		var npc := world.story_npc_for_point(pt)
		_check(npc != null, "e2e_npc_exists_%s" % pt)
		main_inst.call("_interact_npc", npc)
		if bool(main_inst.get("_dialogue_active")):
			await runner.finished
		await process_frame

	var fight_and_win := func() -> void:
		_check(bool(main_inst.get("_in_battle")) and bool(gs.get("in_battle")), "e2e_battle_entered_and_save_locked")
		var blocked: Dictionary = gs.call("save_game", scratch_save) as Dictionary
		_check(bool(blocked.get("blocked", false)), "e2e_mid_battle_save_blocked")
		var bp: Node = hud.get_node("BattlePanel")
		var bl: RefCounted = bp.get("logic") as RefCounted
		var bid := str(bp.get("battle_id"))
		for _t in 40:
			if bool(bl.call("is_over")):
				break
			var nxt := str(bl.call("enemy_next_action"))
			var act := "execute" if bool(bl.call("can_act", "execute")) else ("ultimate" if bool(bl.call("can_act", "ultimate")) else ("guard" if nxt == "heavy" else ("potion" if (int(bl.get("hp")) <= 45 and bool(bl.call("can_act", "potion"))) else ("skill" if bool(bl.call("can_act", "skill")) else "attack"))))
			bl.call("take_turn", act)
		var won_fight := bool(bl.get("won"))
		_check(won_fight, "e2e_battle_won_%s" % bid)
		bp.call("close_and_release", won_fight)
		if bool(main_inst.get("_dialogue_active")):
			await runner.finished
		await process_frame
		# 战后经由真实探索技能 2（R 调息/煎药）恢复气血，同时回归测试 R 键调息闭环
		for _r in 16:
			if int(gs.get("hp")) >= int(gs.call("effective_max_hp")):
				break
			main_inst.call("_on_skill_triggered", 2)
		_check(int(gs.get("hp")) == int(gs.call("effective_max_hp")), "e2e_post_battle_meditate_%s" % bid)

	# 第一章 + 支线同行之约
	await talk_pt.call("village.zhoubo")
	await talk_pt.call("village.zhoubo")
	await talk_pt.call("bamboo.linzhaowan")
	await talk_pt.call("village.mingcheng")
	await talk_pt.call("bamboo.liheng")
	await fight_and_win.call()
	await talk_pt.call("village.zhoubo")
	await talk_pt.call("village.zhoubo")

	# 第二章 + 一碗粗茶 + 再领一刀
	await talk_pt.call("village.zhoubo")
	await talk_pt.call("gate.liheng")
	await fight_and_win.call()
	await talk_pt.call("gate.liheng")
	await talk_pt.call("village.mingcheng")
	await talk_pt.call("gate.liheng")
	await talk_pt.call("village.mingcheng")
	await talk_pt.call("gate.liheng")
	await fight_and_win.call()
	await talk_pt.call("gate.liheng")
	await talk_pt.call("yiting.gesancheng")
	await fight_and_win.call()
	await talk_pt.call("yiting.linzhaowan")
	await talk_pt.call("gate.liheng")

	# 第三章 + 另一半账 + 雪见草
	await talk_pt.call("gate.linzhaowan")
	await talk_pt.call("stair.dashou")
	await fight_and_win.call()
	await talk_pt.call("stair.dashou")
	await talk_pt.call("hermitage.chutie")
	await fight_and_win.call()
	await talk_pt.call("hermitage.linzhaowan")
	await talk_pt.call("hermitage.wensu")
	await talk_pt.call("gate.liheng")
	await talk_pt.call("hermitage.wensu")
	await talk_pt.call("gate.liheng")
	await talk_pt.call("hermitage.linzhaowan")
	await fight_and_win.call()
	await talk_pt.call("hermitage.linzhaowan")

	_check(str(gs.get("main_state")) == "delivered", "e2e_ch1_main_delivered")
	_check(str(gs.get("side_state")) == "completed", "e2e_ch1_side_completed")
	_check(str(gs.get("ch2_main_state")) == "completed", "e2e_ch2_main_completed")
	_check(str(gs.get("ch2_spar_state")) == "completed", "e2e_ch2_spar_completed")
	_check(str(gs.get("ch2_tea_state")) == "completed", "e2e_ch2_tea_completed")
	_check(str(gs.get("ch3_main_state")) == "completed", "e2e_ch3_main_completed")
	_check(str(gs.get("ch3_debt_state")) == "completed", "e2e_ch3_debt_completed")
	_check(str(gs.get("ch3_herb_state")) == "completed", "e2e_ch3_herb_completed")

	# 验证探索技能 2/3（煎药/服药）不再误触发闪避
	gs.set("hp", 50)
	gs.set("potions", 1)
	main_inst.call("_on_skill_triggered", 3)
	_check(int(gs.get("hp")) == 85 and int(gs.get("potions")) == 0, "main2d_skill3_uses_potion")

	# 验证路人 NPC 互动接入 HiddenQuestDB 与机缘节点 _interact_encounter 完整闭环
	var amb_npc: Npc3D = null
	for k in world.npcs:
		var cand: Npc3D = world.npcs[k] as Npc3D
		if cand != null and not cand.is_story():
			amb_npc = cand
			break
	_check(amb_npc != null, "e2e_ambient_npc_present")
	if amb_npc != null:
		var before_talks := int(gs.call("total_talks"))
		main_inst.call("_interact_npc", amb_npc)
		if bool(main_inst.get("_dialogue_active")):
			await runner.finished
		await process_frame
		var after_talks := int(gs.call("total_talks"))
		_check(after_talks > before_talks, "e2e_ambient_npc_records_hidden_quest_talk")

	var enc_nodes: Array = world.get("_encounter_nodes") as Array
	_check(enc_nodes.size() > 0, "e2e_encounters_spawned")
	if enc_nodes.size() > 0:
		var target_enc: EncounterNode3D = enc_nodes[0] as EncounterNode3D
		main_inst.call("_interact_encounter", target_enc)
		if bool(main_inst.get("_in_battle")):
			await fight_and_win.call()
		await process_frame
		_check(target_enc.used, "e2e_encounter_used")

	# INV-03 回归：重置内存后重新实例化 Main2D 应自动从存档恢复三章全通状态
	main_inst.queue_free()
	auto_panel.queue_free()
	await process_frame

	gs.call("reset_new_game")
	_check(str(gs.get("main_state")) == "notAccepted", "e2e_reset_before_reboot")
	var reboot_inst := main_packed.instantiate()
	reboot_inst.set("_save_path", scratch_save)
	root.add_child(reboot_inst)
	await process_frame
	_check(str(gs.get("ch3_main_state")) == "completed", "inv03_main2d_boot_loads_saved_progress")
	reboot_inst.queue_free()
	await process_frame

	sm.call("delete_save", scratch_save)
	gs.call("reset_new_game")
	return true

func _press_key(code: Key) -> void:
	for down in [true, false]:
		var key := InputEventKey.new()
		key.keycode = code
		key.physical_keycode = code
		key.pressed = down
		root.push_input(key)

func _check_encounter_batch(world: ShanheWorld3D, phase: String) -> void:
	var unique := {}
	var texts_ok := true
	var regions := {}
	for node in world._encounter_nodes:
		var record := node.encounter_data
		unique[[record.id, node.position]] = true
		regions[record._region] = regions.get(record._region, 0) + 1
		texts_ok = texts_ok and node.title() == record.payload.title and node.prompt() == record.payload.prompt and node._label.text == node.title() and node.title() != "江湖机缘"
	_check(world._encounter_nodes.size() == 32 and regions.size() == 16 and regions.values().all(func(n): return n == 2), phase + "_16x2")
	_check(unique.size() == 32, phase + "_unique_id_and_position")
	_check(texts_ok, phase + "_payload_titles_and_prompts")

# 在物理帧直接查询世界层，包含未显示的剧情 NPC。地面支撑不算遮挡。
func _check_spawn_clearance(world: ShanheWorld3D, phase: String) -> void:
	var space := world.get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	query.collision_mask = 2
	query.exclude = [(world.find_child("GroundCollider3D", true, false) as StaticBody3D).get_rid()]
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.36
	capsule.height = 1.72
	var blocked: Array[String] = []
	var points: Array[Node3D] = []
	points.append_array(world._encounter_nodes)
	points.append_array(world.npcs.values())
	for entity in points:
		var label: String
		if entity is Npc3D:
			var col := entity.get_node("NpcCollider") as CollisionShape3D
			query.shape = col.shape
			query.transform = col.global_transform
			label = entity.interact_point if entity.is_story() else entity.npc_id
		else:
			query.shape = capsule
			query.transform = Transform3D(Basis.IDENTITY, entity.global_position + Vector3.UP * capsule.height * 0.5)
			label = str((entity as EncounterNode3D).encounter_data.id)
		for hit in space.intersect_shape(query):
			if hit.collider is StaticBody3D:
				blocked.append("%s %s -> %s" % [label, entity.global_position, hit.collider.get_path()])
	print("SPAWN_CLEARANCE ", phase, " encounters=", world._encounter_nodes.size(), " npcs=", world.npcs.size(), " blocked=", blocked.size())
	_check(points.size() == 63 and blocked.is_empty(), phase + "_spawn_clearance " + str(blocked))

func test_input_encounters_and_backup() -> bool:
	var gs := root.get_node("GameState")
	var sm := root.get_node("SaveManager")
	var clock := root.get_node("GameClock")
	var db := root.get_node("EncounterDB")
	var scratch := "user://test_hd2d_missing_main.json"
	sm.call("delete_save", scratch)
	gs.call("reset_new_game")
	clock.call("reset")
	clock.set("paused", true)
	db.call("reload")
	db.call("seed_rng", 20261121)
	var counts := [0]
	var count_refresh := func(): counts[0] += 1
	db.connect("refreshed", count_refresh)
	var scene := load("res://scenes/main.tscn") as PackedScene
	var main := scene.instantiate()
	main.set("_save_path", scratch)
	root.add_child(main)
	await process_frame
	var world := main.get_node("World3D") as ShanheWorld3D
	var lens := world.camera_rig.camera.fov
	_press_key(KEY_V)
	_check(world.camera_rig.shoulder and world.camera_rig.camera.fov==52,"keyboard_shoulder")
	_press_key(KEY_V)
	_check(not world.camera_rig.shoulder and world.player.camera_yaw==0 and world.camera_rig.camera.fov==lens,"restore_top_camera")
	for button in main.hud._skill_buttons:
		_check(button.get_node("Tile").size.x>=88 and button.size.x>=132,"larger_skill_target")
	_press_key(KEY_F6)
	_check(world.climate.preview==0 and world.camera_rig._manual_override,"keyboard_season_view")
	for i in 4:
		_press_key(KEY_F6)
	_check(world.climate.preview==-1 and not world.camera_rig._manual_override and is_equal_approx(world.camera_rig.camera.fov,lens),"restore_follow_view")
	_check_encounter_batch(world, "fresh")
	await physics_frame
	_check_spawn_clearance(world, "fresh")
	var old := world._encounter_nodes.duplicate()
	clock.call("advance", 23.9)
	_check(counts[0] == 0, "no_early_refresh")
	clock.call("advance", 0.1)
	await process_frame
	_check(counts[0] == 1, "one_refresh_at_24_minutes")
	_check(old.all(func(n): return not is_instance_valid(n)), "previous_encounters_freed")
	_check_encounter_batch(world, "refreshed")
	await physics_frame
	_check_spawn_clearance(world, "refreshed")
	db.disconnect("refreshed", count_refresh)
	_press_key(KEY_F)
	_check(main.get_node("HUD").get("toast").text.begins_with("听风剑意"), "F_sense")
	for code: Key in [KEY_Q, KEY_SHIFT]:
		world.player._dash_cd = 0.0
		world.player._dash_timer = 0.0
		_press_key(code)
		_check(world.player._dash_timer > 0.0, "dash_" + OS.get_keycode_string(code))
	for code: Key in [KEY_J, KEY_SPACE]:
		world.player._attack_timer = 0.0
		_press_key(code)
		_check(world.player._attack_timer > 0.0, "attack_" + OS.get_keycode_string(code))
	for code: Key in [KEY_E, KEY_ENTER]:
		var target := EncounterNode3D.new()
		world.add_child(target)
		target.setup(db.call("get_record", "enc.village.herb"), Vector2.ZERO)
		main.call("_set_focus", target)
		_press_key(code)
		_check(target.used, "interact_" + OS.get_keycode_string(code))
	main.queue_free()
	await process_frame
	gs.set("gold", 731)
	gs.call("save_game", scratch)
	gs.set("gold", 732)
	gs.call("save_game", scratch)
	_check(DirAccess.remove_absolute(ProjectSettings.globalize_path(scratch)) == OK and sm.call("has_backup", scratch), "only_backup_present")
	gs.call("reset_new_game")
	var boot := scene.instantiate()
	boot.set("_save_path", scratch)
	root.add_child(boot)
	await process_frame
	_check(gs.get("gold") == 731, "boot_recovers_missing_main_from_bak")
	boot.queue_free()
	await process_frame
	sm.call("delete_save", scratch)
	gs.call("reset_new_game")
	clock.call("reset")
	db.call("reload")
	return true

func test_encounter_visuals() -> bool:
	var totals := {"HerbCluster": 0, "TreasureChest": 0, "LegendBeacon": 0, "CombatFlag": 0, "SteleGLB": 0}
	var records: Array = root.get_node("EncounterDB").get("entries")
	var herbs := ["enc.village.herb", "enc.farmland.rare_seed", "enc.bamboo.leaf", "enc.road.moss", "enc.cliff.grass", "enc.wild.herb"]
	for row: Dictionary in records:
		var en := EncounterNode3D.new()
		en.setup(row, Vector2.ZERO)
		var expected := "SteleGLB"
		if row.kind == "item":
			expected = "HerbCluster" if row.id in herbs else "TreasureChest"
			if row.id in ["enc.village.legend", "enc.cliff.legend"]:
				expected = "LegendBeacon"
		elif row.kind == "combat":
			expected = "CombatFlag"
		var visual := en._visual_root.get_node_or_null(expected)
		_check(visual != null and en.title() == row.payload.title and en.prompt() == row.payload.prompt and en.title() != "江湖机缘" and not en.prompt().is_empty(), "encounter_visual_and_text_" + row.id)
		if visual != null:
			totals[expected] += 1
		en.free()
	_check(totals == {"HerbCluster": 6, "TreasureChest": 13, "LegendBeacon": 2, "CombatFlag": 6, "SteleGLB": 15}, "42_encounter_visuals")
	return true

func _check_landmarks(w: ShanheWorld3D) -> void:
	var rune_ok := false
	var double_faces := 0
	var surfaces_ok := true
	for model: String in ["wuxia_inn", "wuxia_octagonal_pavilion", "wuxia_bamboo_clump", "wuxia_stone_stele"]:
		var instances := w.find_children("GLB_" + model + "_*", "Node3D", true, false)
		var boxes := w.find_children("SolidCollider_" + model + "_*", "StaticBody3D", true, false)
		var fits := not instances.is_empty() and instances.size() == boxes.size()
		for inst: Node3D in instances:
			var idx := boxes.find_custom(func(b): return b.global_position.is_equal_approx(inst.global_position))
			if idx < 0:
				fits = false
				continue
			var collider := boxes[idx].get_child(0) as CollisionShape3D
			var box := collider.shape as BoxShape3D
			var collision := collider.global_transform * AABB(-box.size * 0.5, box.size)
			var visual := AABB()
			for mesh: MeshInstance3D in inst.find_children("*", "MeshInstance3D", true, false):
				var part := mesh.global_transform * mesh.get_aabb()
				visual = visual.merge(part) if visual.has_surface() else part
				for i in mesh.mesh.get_surface_count():
					var orig := mesh.mesh.surface_get_material(i) as BaseMaterial3D
					var active := mesh.get_active_material(i)
					if orig == null:
						continue
					if orig.resource_name == "Mat_JadeRune":
						rune_ok = active == orig and orig.emission_enabled
					if orig.cull_mode == BaseMaterial3D.CULL_DISABLED:
						double_faces += 1
						if active is ShaderMaterial:
							var shader := (active as ShaderMaterial).shader
							surfaces_ok = surfaces_ok and "cull_disabled" in shader.code and not shader.get_shader_uniform_list().is_empty()
						else:
							surfaces_ok = surfaces_ok and active is BaseMaterial3D and active.cull_mode == BaseMaterial3D.CULL_DISABLED
			fits = fits and collision.grow(0.002).encloses(visual) and visual.grow(0.01).encloses(collision)
			if model == "wuxia_inn":
				print("INN visual=", visual, " collider=", collision)
		_check(fits, "solid_bounds_" + model)
	_check(double_faces > 0 and surfaces_ok, "glb_double_sided_preserved")
	_check(rune_ok, "glb_jade_rune_emission_preserved")

func test_qingxi_seasons() -> bool:
	# 参考值为纬度 30°、赤纬 0 或 ±23.44°、视地平线 -0.833° 的球面几何结果。
	var expected := [728,845,728,613]
	for i in 4:
		var date := "2026-"+str(QingxiClimate.DATES[i])
		var sun := QingxiClimate.solar(date,720)
		print("QINGXI_SOLAR ", date, " minutes=",sun.daylight)
		_check(absf(sun.daylight-expected[i])<10 and QingxiClimate.season_for(date)==i,"quarter_%d"%i)
		_check(sun.sun.y>0 and QingxiClimate.solar(date,0).sun.y<0,"noon_midnight_%d"%i)
	var clock := root.get_node("GameClock")
	var before: Dictionary = clock.parameters()
	var paused: bool = clock.paused
	clock.paused = true
	var jan := Time.get_unix_time_from_datetime_string("2024-02-28")
	clock.set_landscape(jan,711,600)
	var world := ShanheWorld3D.new()
	root.add_child(world)
	var c := world.climate
	var first := c.bank_layout[0]
	var tree := c._trees[0].transform
	var weather: String = clock.weather
	clock.set_landscape(jan,712,600)
	_check(not first.is_equal_approx(c.bank_layout[0]) and not tree.is_equal_approx(c._trees[0].transform),"seed_changes_vegetation")
	clock.set_landscape(jan,711,600)
	_check(first.is_equal_approx(c.bank_layout[0]) and clock.weather==weather,"replay_parameters")
	clock.advance(1440)
	_check(c.date=="2024-02-29","leap_day")
	clock.advance(1440)
	_check(c.date=="2024-03-01","leap_day_rollover")
	clock.set_time(0)
	_check(world.sun_light.global_basis.z.y>0 and world.sun_light.light_energy==0,"no_underworld_sun")
	for i in 4:
		c.preview = i
		c.refresh()
		_check(c.season==i and c._trees[0].get_node("SunLeaves").visible==(i!=3),"canopy_%d"%i)
	clock.set_time(600,"rain")
	_check(c.current_weather=="snow" and c._rain.emitting,"winter_snow")
	c.preview = 1
	c.refresh()
	_check(c.current_weather=="rain" and c._rain.emitting,"summer_rain")
	clock.set_time(600,"clear")
	_check(not c._rain.emitting,"rain_stops")
	_check(c.find_children("*","CollisionObject3D",true,false).is_empty(),"seasonal_decor_no_colliders")
	var clear := true
	for i in c._reeds.multimesh.instance_count:
		var pos := c.bank_layout[i].origin
		clear = clear and absf(pos.z-41)>3.2
	_check(clear,"vegetation_avoids_bridge")
	world.queue_free()
	await process_frame
	clock.set_landscape(before.epoch,before.seed,before.minutes)
	clock.paused = paused
	return true

func test_crowd_detail() -> bool:
	const Budget := preload("res://tests/crowd_budget.gd")
	var visitor := RemoteHero.new()
	root.add_child(visitor)
	var rig := visitor._rig
	var resident := CharacterRig3D.new()
	resident.adaptive = true
	resident._palette.face = 1
	root.add_child(resident)
	var low := rig.find_child("CrowdBody",true,false) as MeshInstance3D
	var other := resident.find_child("CrowdBody",true,false) as MeshInstance3D
	_check(low.mesh==other.mesh and rig.skeleton!=resident.skeleton,"share_mesh_not_pose")
	_check(low.get_surface_override_material(0)!=null or low.get_surface_override_material(1)!=null,"crowd_dye")
	_check(rig.skeleton.get_bone_count()==27 and rig.has_all_modular_slots(),"retains_bindings")
	var light := Budget.count(rig)
	_check(light.x<=18000 and light.y<=8,"remote_budget")
	var npc_low := Budget.count(resident)
	_check(npc_low.x<=18000 and npc_low.y<=8,"npc_budget")
	rig.update_detail(36)
	rig.update_motion(0.1,0,false,0)
	var idle := rig._idle_phase
	rig.update_motion(0.1,0,false,0)
	_check(is_equal_approx(rig._idle_phase,idle),"distant_idle_frozen")
	rig.update_motion(0.1,3,false,0.14)
	_check(rig._drawn and rig._slash_arc.visible and rig._idle_phase>idle,"distant_attack_runs")
	rig.update_detail(8)
	resident.update_detail(8)
	var high := Budget.count(rig)
	var npc_high := Budget.count(resident)
	print("GEOMETRY visitor=",high," resident=",npc_high," visitor_lod=",light," resident_lod=",npc_low)
	_check(not rig.simplified and high.x<=130000 and high.y<=50,"near_visitor_budget")
	_check(not resident.simplified and npc_high.x<=33000 and npc_high.y<=65,"near_resident_budget")
	rig.update_detail(10)
	_check(not rig.simplified,"no_oscillation")
	rig.update_detail(12)
	_check(rig.simplified and rig.find_child("CrowdBody",true,false).visibility_range_end==65.0,"restores_cutoff")
	visitor.queue_free()
	resident.queue_free()
	await process_frame
	return true
