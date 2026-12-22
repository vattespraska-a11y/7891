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
		"test_inventory_transactions",
		"test_inventory_notifications",
		"test_inventory_presentation",
		"test_bounty_atomic_notifications_and_rules",
		"test_quest_rules_conditions_and_dq05_rollback",
		"test_hud_viewmodel_online_visibility_and_copy",
		"test_battle_data_catalog_and_styles",
		"test_battle_viewmodel_presentation",
		"test_atomic_encounter_and_battle_settlement",
		"test_spatial_hash_grid_and_aoi",
		"test_world_config_and_crowd_lod_scheduler",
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

	_check(not player.is_dashing(), "dash_idle_before_activation")
	_check(player.trigger_dash(), "player_3d_dash_triggers")
	_check(not player.trigger_dash(), "player_3d_dash_cooldown_blocks_spam")

	_check(player.is_dashing(), "dash_query_active")
	for i in ceili(Player3D.DASH_DURATION * Engine.physics_ticks_per_second) + 2:
		await physics_frame
	_check(not player.is_dashing(), "dash_query_expires")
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

func test_inventory_presentation() -> bool:
	var gs := root.get_node("GameState")
	var sm := root.get_node("SaveManager")
	var path := "user://test_bag_hud.json"
	sm.delete_save(path)
	gs.reset_new_game()
	gs.gain_item("herb", 2)
	var stock: Dictionary = gs.inventory_snapshot()
	stock.clear()
	_check(gs.item_count("herb") == 2, "inventory_snapshot_isolated")
	_check(gs.shop_goods().is_read_only() and gs.shop_goods()[0].is_read_only() and gs.style_info().is_read_only(), "catalog_read_only")
	_check(gs.item_display_name("unknown") == "unknown" and gs.item_description("unknown") == "江湖所获之物", "catalog_item_fallback")
	_check(gs.style_info("unknown") == gs.style_info("qingxi"), "catalog_style_fallback")
	gs.apply_encounter_hp(-1000)
	_check(gs.hp == 1, "encounter_damage_floor")
	gs.apply_battle_resources(1000, -1)
	_check(gs.hp == gs.effective_max_hp() and gs.potions == 0, "battle_resource_clamp")
	gs.apply_encounter_hp(-55)
	var main := (load("res://scenes/main.tscn") as PackedScene).instantiate()
	main.set("_save_path", path)
	root.add_child(main)
	await process_frame
	var hud := main.get_node("HUD")
	hud.open_bag()
	var buttons := {}
	for btn: Button in hud.overlay_root.find_children("*", "Button", true, false):
		if btn.is_visible_in_tree():
			buttons[btn.text] = btn
	_check(buttons.has("草药煎药") and buttons.has("服药回血"), "inventory_ui_buttons_visible")
	if buttons.has("草药煎药") and buttons.has("服药回血"):
		buttons["草药煎药"].pressed.emit()
		_check(gs.potions == 1 and gs.item_count("herb") == 0, "inventory_ui_craft")
		buttons["服药回血"].pressed.emit()
		_check(gs.hp == 80 and gs.potions == 0, "inventory_ui_heal")
		var updated := false
		for label: Label in hud.overlay_root.find_children("*", "Label", true, false):
			if label.is_visible_in_tree() and label.text.contains("行囊尚空") and label.text.contains("药 × 0") and label.text.contains("80 / 100"):
				updated = true
		_check(updated, "inventory_ui_shows_settled_state")
		var saved: Dictionary = sm.load_state(path)
		_check(saved.ok and saved.data.player.hp == 80 and saved.data.player.potions == 0, "inventory_ui_persists")
	hud.open_shop()
	await process_frame
	await process_frame
	var purchase_rects: Array[Rect2] = []
	var close_rect := Rect2()
	var potion_btn: Button
	for btn: Button in hud.overlay_root.find_children("*", "Button", true, false):
		if not btn.is_visible_in_tree():
			continue
		if btn.text == "关闭":
			close_rect = btn.get_global_rect()
		elif btn.text.ends_with("两购买"):
			purchase_rects.append(btn.get_global_rect())
			if btn.text == "20 两购买":
				potion_btn = btn
	var clear: bool = close_rect.has_area() and purchase_rects.size() == gs.shop_goods().size()
	for rect in purchase_rects:
		clear = clear and rect.has_area() and not close_rect.intersects(rect)
	_check(clear, "shop_close_clear_of_all_purchase_buttons")
	_check(potion_btn != null and not potion_btn.disabled, "shop_ui_can_buy")
	if potion_btn != null:
		potion_btn.pressed.emit()
		_check(gs.potions == 1 and gs.gold == 10 and potion_btn.disabled and not gs.shop_offer("potion").ok, "shop_ui_funds_sync")
	gs.gold = 200
	gs.buy_shop_good("iron_armor")
	_check(gs.shop_offer("iron_armor").unavailable, "shop_ui_owned")
	for i in 3:
		gs.buy_shop_good("elixir_def")
	_check(gs.shop_offer("elixir_def").unavailable and not gs.buy_shop_good("elixir_def").ok, "shop_ui_def_limit")
	main.queue_free()
	await process_frame
	sm.delete_save(path)
	gs.reset_new_game()
	return true

func test_inventory_notifications() -> bool:
	var gs := root.get_node("GameState")
	gs.reset_new_game()
	gs.gain_item("herb", 1)
	gs.gain_item("bamboo_leaf", 1)
	var events: Array = []
	var collect := func() -> void:
		events.append([gs.item_count("herb"), gs.item_count("bamboo_leaf"), gs.potions])
	gs.changed.connect(collect)
	gs.craft_potion_from_herbs()
	_check(events == [[0, 0, 3]], "craft_exposes_only_final_state")
	events.clear()
	gs.craft_potion_from_herbs()
	gs.consume_item("herb")
	gs.use_potion_explore()
	_check(events.is_empty(), "rejected_inventory_operations_are_silent")
	gs.gain_item("herb", 2)
	gs.consume_item("herb")
	_check(events == [[2, 0, 3], [1, 0, 3]], "direct_item_changes_notify_once")
	gs.changed.disconnect(collect)
	gs.reset_new_game()
	return true

func test_inventory_transactions() -> bool:
	var gs := root.get_node("GameState")
	var sm := root.get_node("SaveManager")
	var path := "user://test_inventory_transactions.json"
	sm.delete_save(path)
	gs.reset_new_game()
	var cap := int(gs.effective_max_hp())
	gs.potions = 1
	var result: Dictionary = gs.use_potion_explore()
	_check(not result.ok and gs.potions == 1 and gs.hp == cap, "inventory_full_hp_keeps_potion")
	gs.hp = cap - 6
	result = gs.use_potion_explore()
	_check(result.ok and result.heal == 6 and gs.hp == cap and gs.potions == 0, "inventory_caps_heal")
	gs.hp = cap - 60
	result = gs.use_potion_explore()
	_check(not result.ok and gs.hp == cap - 60 and gs.potions == 0, "inventory_empty_rejected")
	gs.gain_item("herb", 1)
	_check(not gs.consume_item("herb", 2) and not gs.consume_item("herb", 0), "inventory_invalid_debit")
	result = gs.craft_potion_from_herbs()
	_check(not result.ok and gs.item_count("herb") == 1 and gs.potions == 0, "inventory_no_partial_debit")
	gs.gain_item("bamboo_leaf", 1)
	gs.gain_item("herb_rare", 1)
	result = gs.craft_potion_from_herbs()
	_check(result.ok and gs.potions == 1 and gs.item_count("herb_rare") == 0 and gs.item_count("herb") == 1 and gs.item_count("bamboo_leaf") == 1, "inventory_rare_first")
	result = gs.craft_potion_from_herbs()
	_check(result.ok and gs.potions == 2 and gs.inventory.is_empty(), "inventory_mixed_recipe")
	gs.gain_item("bamboo_leaf", 2)
	gs.gain_item("herb", 2)
	gs.craft_potion_from_herbs()
	_check(gs.item_count("herb") == 0 and gs.item_count("bamboo_leaf") == 2 and gs.potions == 3, "inventory_herb_before_leaf")
	gs.craft_potion_from_herbs()
	_check(gs.inventory.is_empty() and gs.potions == 4, "inventory_leaf_recipe")
	result = gs.use_potion_explore()
	var fight: RefCounted = load("res://scripts/battle/battle_logic.gd").new(cap - 60, 1)
	var turn: Dictionary = fight.take_turn("potion")
	_check(result.heal == 35 and turn.heal == result.heal and fight.potions == 0, "inventory_battle_explore_parity")
	gs.gold = 19
	_check(not gs.buy_shop_good("potion").ok and gs.gold == 19 and gs.potions == 3, "shop_insufficient_balance")
	gs.gold = 300
	_check(not gs.buy_shop_good("unknown").ok and gs.gold == 300, "shop_unknown_id")
	_check(gs.buy_shop_good("steel_sword").ok and not gs.buy_shop_good("steel_sword").ok and gs.gold == 220, "shop_unique_once")
	for i in 3:
		gs.buy_shop_good("elixir_atk")
	_check(not gs.buy_shop_good("elixir_atk").ok and gs.gold == 85 and gs.elixirs_atk == 3, "shop_elixir_limit")
	gs.gain_item("herb", 1)
	_check(gs.save_game(path).ok, "inventory_save")
	gs.reset_new_game()
	_check(gs.load_game(path).ok and gs.item_count("herb") == 1 and gs.potions == 3 and gs.gold == 85 and gs.has_gear("steel_sword"), "inventory_restore")
	sm.delete_save(path)
	gs.reset_new_game()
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
		_check(world.player.is_dashing(), "dash_" + OS.get_keycode_string(code))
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
	var resident := CharacterRig3D.new({"face": 1})
	resident.adaptive = true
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

func test_bounty_atomic_notifications_and_rules() -> bool:
	const Catalog := preload("res://scripts/inventory/item_catalog.gd")
	const BountyRules := preload("res://scripts/quest/bounty_rules.gd")
	var gs := root.get_node("GameState")
	gs.reset_new_game()

	# Catalog read-only & gear bonus alignment
	var b_cfg := Catalog.bounties()
	var g_cfg := Catalog.gear_bonuses()
	_check(b_cfg.is_read_only() and b_cfg["combat"].is_read_only() and b_cfg["explore"].is_read_only(), "catalog_bounties_read_only")
	_check(g_cfg.is_read_only() and g_cfg["steel_sword"].is_read_only() and g_cfg["iron_armor"].is_read_only(), "catalog_gear_bonuses_read_only")
	var base_hp := int(gs.effective_max_hp())
	var base_atk := int(gs.effective_attack())
	var base_def := int(gs.effective_defense())
	gs.gold = 500
	gs.buy_shop_good("steel_sword")
	gs.buy_shop_good("iron_armor")
	gs.buy_shop_good("elixir_atk")
	gs.buy_shop_good("elixir_def")
	_check(int(gs.effective_attack()) == base_atk + Catalog.gear_bonus("steel_sword", "atk") + Catalog.gear_bonus("elixir_atk", "atk"), "catalog_gear_atk_matches")
	_check(int(gs.effective_defense()) == base_def + Catalog.gear_bonus("iron_armor", "def") + Catalog.gear_bonus("elixir_def", "def"), "catalog_gear_def_matches")
	_check(int(gs.effective_max_hp()) == base_hp + Catalog.gear_bonus("iron_armor", "hp") + Catalog.gear_bonus("elixir_def", "hp"), "catalog_gear_hp_matches")

	# Pure BountyRules checks
	_check(BountyRules.next_kind("", "") == "combat" and BountyRules.next_kind("", "combat") == "explore" and BountyRules.next_kind("explore", "") == "combat", "bounty_rules_alternation")
	_check(not BountyRules.advance("combat", "combat", 0, 2, 0).changed and not BountyRules.advance("combat", "combat", 0, 2, -1).changed, "bounty_rules_rejects_nonpositive_delta")
	_check(not BountyRules.can_claim("combat", 1, 2) and BountyRules.can_claim("combat", 2, 2), "bounty_rules_claim_gate")

	# Atomic single-shot changed notification for combat & explore bounty claims
	gs.reset_new_game()
	var events: Array = []
	var collect := func() -> void:
		events.append([gs.bounty_kind, gs.gold, gs.cultivation, gs.reputation, gs.item_count("herb_rare")])
	gs.changed.connect(collect)

	# Rejected operations stay silent
	_check(not gs.claim_bounty_reward().ok and events.is_empty(), "bounty_rejected_claim_silent")
	_check(gs.advance_bounty("combat", 1).is_empty() and events.is_empty(), "bounty_rejected_advance_silent")

	# Combat bounty lifecycle
	_check(gs.accept_next_bounty().ok and events.size() == 1, "bounty_accept_combat_once")
	events.clear()
	_check(not gs.accept_next_bounty().ok and events.is_empty(), "bounty_duplicate_accept_silent")
	_check(gs.advance_bounty("combat", 0).is_empty() and events.is_empty(), "bounty_zero_advance_silent")
	gs.advance_bounty("combat", 2)
	_check(events.size() == 1, "bounty_advance_combat_once")
	events.clear()
	var c1: Dictionary = gs.claim_bounty_reward()
	_check(c1.ok and events.size() == 1 and events[0] == ["", 90, 3, 2, 0], "bounty_claim_combat_atomic_single_changed")
	_check(str(c1.text) == "悬赏告成 · 赏银 +60 两 · 修为 +3 · 声望 +2", "bounty_claim_combat_text")

	# Explore bounty lifecycle (gold + herb_rare + cultivation + reputation in ONE changed emit)
	events.clear()
	_check(gs.accept_next_bounty().ok and gs.bounty_kind == "explore", "bounty_accept_explore")
	gs.advance_bounty("explore", 3)
	events.clear()
	var c2: Dictionary = gs.claim_bounty_reward()
	_check(c2.ok and events.size() == 1 and events[0] == ["", 140, 5, 3, 1], "bounty_claim_explore_atomic_single_changed")
	_check(str(c2.text) == "寻宝悬赏告成 · 赏银 +50 两 · 银脉药苗 ×1 · 修为 +2", "bounty_claim_explore_text")

	gs.changed.disconnect(collect)
	gs.reset_new_game()
	return true

func test_quest_rules_conditions_and_dq05_rollback() -> bool:
	const QuestRules := preload("res://scripts/quest/quest_rules.gd")
	const QuestConditions := preload("res://scripts/quest/quest_conditions.gd")
	const SaveCodec := preload("res://scripts/save/save_codec.gd")
	var gs := root.get_node("GameState")
	var sm := root.get_node("SaveManager")
	var scratch := "user://test_dq05_rollback.json"
	sm.delete_save(scratch)
	gs.reset_new_game()

	# Pure tri-state conditions: unknown/disabled never truthy even under not()
	var q_get := func(q: String) -> String:
		if q == "main.ok":
			return "accepted"
		if q == "side.dis":
			return "disabled"
		return "unknown"
	var f_get := func(k: String) -> Variant:
		return true if k == "battle.liheng.won" else false
	_check(QuestConditions.eval_condition({"quest": "main.ok", "equals": "accepted"}, q_get, f_get) == QuestConditions.Tri.TRUE, "cond_quest_equals_true")
	_check(QuestConditions.eval_condition({"quest": "main.ok", "in": ["accepted", "delivered"]}, q_get, f_get) == QuestConditions.Tri.TRUE, "cond_quest_in_true")
	_check(QuestConditions.eval_condition({"not": {"quest": "side.dis", "equals": "completed"}}, q_get, f_get) == QuestConditions.Tri.UNKNOWN, "cond_not_disabled_stays_unknown")
	_check(not QuestConditions.conditions_ok([{"not": {"quest": "missing.q", "equals": "completed"}}], q_get, f_get), "cond_unknown_never_truthy")
	_check(QuestConditions.eval_condition({"any": [{"quest": "side.dis", "equals": "completed"}, {"flag": "battle.liheng.won", "equals": true}]}, q_get, f_get) == QuestConditions.Tri.TRUE, "cond_any_true_beats_unknown")
	_check(QuestConditions.eval_condition({"all": [{"quest": "side.dis", "equals": "completed"}, {"flag": "battle.other.won", "equals": true}]}, q_get, f_get) == QuestConditions.Tri.FALSE, "cond_all_false_beats_unknown")

	# Single-shot changed notification on dispatch_quest_event (normalize + emit merged)
	var dispatch_hits := [0]
	var on_hit := func() -> void: dispatch_hits[0] += 1
	gs.changed.connect(on_hit)
	var ev_accept: Dictionary = gs.dispatch_quest_event(gs.MAIN_QUEST, "accept")
	_check(ev_accept.applied and dispatch_hits[0] == 1 and gs.side_state == "available", "quest_dispatch_accept_single_changed")
	dispatch_hits[0] = 0
	var ev_noop: Dictionary = gs.dispatch_quest_event(gs.MAIN_QUEST, "accept")
	_check(not ev_noop.applied and dispatch_hits[0] == 0, "quest_dispatch_noop_silent")
	gs.changed.disconnect(on_hit)

	# NPC exclusivity invariant across all chapter milestones
	var exclusivity_ok := true
	for combo: Array in [
		["notAccepted", "locked", "locked", false],
		["accepted", "locked", "locked", false],
		["delivered", "available", "locked", true],
		["delivered", "accepted", "locked", true],
		["delivered", "toldByLiheng", "locked", true],
		["delivered", "stationCleared", "locked", true],
		["delivered", "completed", "available", true],
		["delivered", "completed", "accepted", true],
		["delivered", "completed", "stairCleared", true],
		["delivered", "completed", "gateHeld", true],
		["delivered", "completed", "completed", true],
	]:
		var snap: Dictionary = gs._quest_snapshot()
		snap["main_state"] = combo[0]
		snap["ch2_main_state"] = combo[1]
		snap["ch3_main_state"] = combo[2]
		var flg := {"battle.liheng.won": combo[3]}
		var lin_cnt := 0
		for pt: String in QuestRules.NPC_POINTS["linzhaowan"]:
			if QuestRules.is_point_visible(snap, flg, pt):
				lin_cnt += 1
		var li_cnt := 0
		for pt: String in QuestRules.NPC_POINTS["liheng"]:
			if QuestRules.is_point_visible(snap, flg, pt):
				li_cnt += 1
		if lin_cnt != 1 or li_cnt > 1:
			exclusivity_ok = false
	_check(exclusivity_ok, "quest_rules_npc_exclusivity_all_chapters")

	# DQ-05 rollback via GameHUD.settle_after_dialogue() on simulated rename failure + clean retry
	gs.reset_new_game()
	gs.main_state = "delivered"
	gs.flags["battle.liheng.won"] = true
	gs.side_state = "ready"
	gs.side_receipt = null
	var hud_script := load("res://scripts/ui/hud.gd") as GDScript
	var hud: Node = hud_script.new()
	root.add_child(hud)
	await process_frame
	hud.save_path_override = scratch

	var rew: Dictionary = gs.dispatch_quest_event(gs.SIDE_QUEST, "talkZhou")
	_check(rew.applied and rew.reward and gs.side_state == "completed" and gs.side_receipt == gs.SIDE_RECEIPT and gs.has_pending_settlement(), "dq05_reward_staged_before_save")
	_check(hud.pending_reward_texts() == ["同行之约"], "dq05_hud_caches_reward_before_save")

	sm.test_fail_stage = "rename"
	var fail_res: Dictionary = hud.settle_after_dialogue(false)
	_check(not bool(fail_res.get("ok", true)) and bool(fail_res.get("rolled_back", false)), "dq05_save_fail_triggers_rollback")
	_check(gs.side_state == "ready" and gs.side_receipt == null and not gs.has_pending_settlement(), "dq05_state_and_receipt_rolled_back")
	_check(hud.pending_reward_texts().is_empty() and hud.toast.text.contains("存档失败，奖励未发放"), "dq05_hud_drops_cache_and_notifies_retry")

	# Retry succeeds durably
	var rew2: Dictionary = gs.dispatch_quest_event(gs.SIDE_QUEST, "talkZhou")
	var ok_res: Dictionary = hud.settle_after_dialogue(false)
	_check(rew2.reward and bool(ok_res.get("ok", false)) and gs.side_state == "completed" and gs.side_receipt == gs.SIDE_RECEIPT and not gs.has_pending_settlement(), "dq05_retry_commits_durably")
	_check(hud.toast.text.begins_with("奖励 · 同行之约"), "dq05_retry_shows_reward_toast")

	# SaveCodec unknown-field & integral-float preservation round-trip
	var raw_save: Dictionary = gs.to_dict()
	raw_save["futureTop"] = 7.0
	(raw_save["quests"] as Dictionary)["future.quest"] = {"step": 3.0}
	((raw_save["quests"] as Dictionary)["side"] as Dictionary)["futureMeta"] = 9.0
	(raw_save["player"] as Dictionary)["futureBadge"] = "sword"
	_check(gs.apply_dict(raw_save), "save_codec_apply_with_unknowns_ok")
	var roundtrip: Dictionary = gs.to_dict()
	_check(typeof(roundtrip.get("futureTop")) == TYPE_INT and roundtrip["futureTop"] == 7, "save_codec_preserves_top_int")
	_check(typeof(((roundtrip["quests"] as Dictionary)["future.quest"] as Dictionary)["step"]) == TYPE_INT, "save_codec_preserves_quest_int")
	_check(int(((roundtrip["quests"] as Dictionary)["side"] as Dictionary).get("futureMeta", 0)) == 9, "save_codec_preserves_block_extra")
	_check(str((roundtrip["player"] as Dictionary).get("futureBadge", "")) == "sword", "save_codec_preserves_player_extra")
	_check(SaveCodec.restore_ints({"n": 5.0, "f": 2.5})["n"] is int and is_equal_approx(SaveCodec.restore_ints({"n": 5.0, "f": 2.5})["f"], 2.5), "save_codec_restore_ints_exact")

	hud.queue_free()
	await process_frame
	sm.delete_save(scratch)
	gs.reset_new_game()
	return true

func test_hud_viewmodel_online_visibility_and_copy() -> bool:
	const Catalog := preload("res://scripts/inventory/item_catalog.gd")
	const HudViewModel := preload("res://scripts/ui/hud_view_model.gd")
	const InventoryViewModel := preload("res://scripts/ui/inventory_view_model.gd")
	var gs := root.get_node("GameState")
	gs.reset_new_game()

	# Catalog loading tips & season flavour
	var tips := Catalog.loading_tips()
	_check(tips.size() >= 10, "catalog_loading_tips_populated")
	var tips_clean := true
	for tip: String in tips:
		if tip.contains("{") or tip.contains("}"):
			tips_clean = false
	_check(tips_clean, "catalog_loading_tips_formatted_clean")
	for s_idx in 4:
		_check(Catalog.season_flavour(s_idx, "clear") != "" and Catalog.season_flavour(s_idx, "mist") != "", "catalog_season_flavour_%d" % s_idx)
	_check(Catalog.season_flavour(3, "rain") == Catalog.season_flavour(3, "snow") and Catalog.season_flavour(3, "snow") != "", "catalog_winter_rain_uses_snow_flavour")

	# Stateless HudViewModel formatting
	var q_lines: Array[String] = ["主线 · 前往竹林", "支线 · 村口周伯有话说"]
	_check(HudViewModel.quest_tracker_text(q_lines, "悬赏 · 切磋（0 / 2）", false) == "悬赏 · 切磋（0 / 2）\n主线 · 前往竹林", "hud_vm_tracker_prioritizes_bounty")
	_check(HudViewModel.quest_tracker_text(q_lines, "", true) == "▸ 主线 · 前往竹林", "hud_vm_tracker_collapsed")
	_check(HudViewModel.quest_tracker_text([], "", false) == "江湖游历 · 寻访故人与奇遇", "hud_vm_tracker_empty_fallback")
	_check(not HudViewModel.quest_panel_visible(true, true, "主线") and HudViewModel.quest_panel_visible(true, false, "主线"), "hud_vm_quest_panel_hidden_online")
	_check(HudViewModel.cultivation_summary("引气", 3, 10, 50) == "引气 3层 · 50两", "hud_vm_cultivation_active")
	_check(HudViewModel.cultivation_summary("化境", 20, 0, 99) == "化境 圆满 · 99两", "hud_vm_cultivation_capped")
	_check(HudViewModel.bounty_panel_state("", 0, 0, "").action == "accept", "hud_vm_bounty_accept")
	_check(HudViewModel.bounty_panel_state("combat", 1, 2, "进行").action == "none" and HudViewModel.bounty_panel_state("combat", 1, 2, "进行").button_disabled, "hud_vm_bounty_in_progress")
	_check(HudViewModel.bounty_panel_state("combat", 2, 2, "完成").action == "claim" and not HudViewModel.bounty_panel_state("combat", 2, 2, "完成").button_disabled, "hud_vm_bounty_claim")
	_check(HudViewModel.location_text(true, 3, 42, "青溪村", "day", "clear", 0, "clear") == "在线 3 · 小队 #42", "hud_vm_location_online")
	_check(HudViewModel.location_text(false, 0, 0, "青溪村", "dawn", "rain", 3, "snow") == "青溪村 · 冬 卯时 雪", "hud_vm_location_winter_snow")
	var st := HudViewModel.season_toast(true, "2026-12-21", 3, 613.0, "snow")
	_check(st.begins_with("预览 · 2026-12-21 · 冬 · 昼长 10 时 13 分\n") and st.contains(Catalog.season_flavour(3, "snow")), "hud_vm_season_toast_includes_flavour")

	# InventoryViewModel reads gear names from Catalog
	gs.gold = 200
	gs.buy_shop_good("steel_sword")
	gs.buy_shop_good("iron_armor")
	var bag_str := InventoryViewModel.bag_text(gs)
	_check(bag_str.contains(Catalog.good_name("steel_sword")) and bag_str.contains(Catalog.good_name("iron_armor")), "inventory_vm_uses_catalog_gear_names")

	# Regression: online mode keeps quest_panel hidden across refresh() & set_explore_mode()
	var world := ShanheWorld3D.new()
	root.add_child(world)
	var hud_script := load("res://scripts/ui/hud.gd") as GDScript
	var hud: Node = hud_script.new()
	root.add_child(hud)
	await process_frame
	hud.bind_world(world, world.player)
	hud.village.socket = WebSocketPeer.new()
	hud.village.status_changed.emit("已入村")
	_check(not hud.quest_panel.visible, "hud_online_hides_quest_panel")
	hud.refresh()
	_check(not hud.quest_panel.visible, "hud_online_refresh_keeps_quest_panel_hidden")
	hud.set_explore_mode(true)
	_check(not hud.quest_panel.visible, "hud_online_explore_mode_keeps_quest_panel_hidden")
	hud.village.socket = null
	hud.village.status_changed.emit("已离村")
	_check(hud.quest_panel.visible, "hud_offline_restores_quest_panel")
	hud.cycle_season()
	_check(hud.toast.text.contains("\n") and hud.toast.text.contains(Catalog.season_flavour(world.climate.season, world.climate.current_weather)), "hud_cycle_season_shows_flavour")

	# Loading scene wires Band/Tip cleanly from catalog
	var loader := (load("res://scenes/loading.tscn") as PackedScene).instantiate()
	loader.set_process(false)
	root.add_child(loader)
	await process_frame
	var tip_node := loader.get_node_or_null("Band/Tip") as Label
	_check(tip_node != null and tip_node.text.begins_with("江湖贴士 · ") and not tip_node.text.contains("{"), "loading_scene_displays_catalog_tip")

	loader.queue_free()
	hud.queue_free()
	world.queue_free()
	await process_frame
	gs.reset_new_game()
	return true

func test_battle_data_catalog_and_styles() -> bool:
	const BattleData := preload("res://scripts/battle/battle_data.gd")
	const BattleLogicScript := preload("res://scripts/battle/battle_logic.gd")
	const Catalog := preload("res://scripts/inventory/item_catalog.gd")

	var all_battles := BattleData.battles()
	_check(all_battles.is_read_only() and all_battles.size() == 14, "battles_json_loaded_read_only_14")
	var ch3 := BattleData.profile_for("ch3_chutie")
	_check(ch3.is_read_only() and ch3["cycle"].is_read_only() and int(ch3["enemyMaxHp"]) == 130, "battles_profile_read_only_and_typed")
	_check(BattleData.profile_for("nonexistent_id").is_empty() and not BattleData.has_battle("nonexistent_id"), "battles_unknown_id_empty")
	_check(BattleData.cycle_actions("liheng") == ["attack", "attack", "charge", "heavy"], "battles_cycle_actions_liheng")

	# Style ultimates & Wudang parry read directly from catalog.json
	var styles := Catalog.styles()
	for sid: String in ["qingxi", "wudang", "shaolin", "huashan"]:
		var st: Dictionary = styles[sid]
		_check(st.is_read_only() and float(st["ult_mult"]) > 1.0 and float(st["parry_mult"]) > 0.0, "catalog_style_combat_fields_" + sid)

	# Shaolin ultimate heals & guards; Wudang ultimate heals & gains qi; Huashan deals highest burst & 60 posture
	var b_shao := BattleLogicScript.new(50, 0)
	b_shao.wuxia_depth = true
	b_shao.martial_style = "shaolin"
	b_shao.sword_gauge = 100
	var r_shao := b_shao.take_turn("ultimate")
	_check(r_shao.ok and r_shao.heal == 35 and r_shao.guarded and b_shao.last_log().contains("金钟护体") or b_shao.log_lines[0].contains("金钟护体"), "style_shaolin_ult_catalog_driven")

	var b_wu := BattleLogicScript.new(60, 0)
	b_wu.wuxia_depth = true
	b_wu.martial_style = "wudang"
	b_wu.qi = 10
	b_wu.sword_gauge = 100
	var r_wu := b_wu.take_turn("ultimate")
	_check(r_wu.ok and r_wu.heal == 24 and b_wu.qi == 20 and b_wu.log_lines[0].contains("太极剑气"), "style_wudang_ult_catalog_driven")

	var b_hua := BattleLogicScript.new(100, 0)
	b_hua.wuxia_depth = true
	b_hua.martial_style = "huashan"
	b_hua.sword_gauge = 100
	var r_hua := b_hua.take_turn("ultimate")
	_check(r_hua.ok and b_hua.enemy_posture == 60 and b_hua.log_lines[0].contains("山河剑域"), "style_huashan_ult_catalog_driven")

	# Wudang parry counter exceeds Qingxi parry counter via catalog parry_mult
	var p_wu := BattleLogicScript.new(100, 0)
	p_wu.wuxia_depth = true
	p_wu.martial_style = "wudang"
	p_wu.enemy_step = 3  # heavy
	var pr_wu := p_wu.take_turn("guard")
	var p_qx := BattleLogicScript.new(100, 0)
	p_qx.wuxia_depth = true
	p_qx.martial_style = "qingxi"
	p_qx.enemy_step = 3  # heavy
	var pr_qx := p_qx.take_turn("guard")
	_check(pr_wu.parried and pr_qx.parried and int(pr_wu.parry_damage) > int(pr_qx.parry_damage), "style_wudang_parry_mult_stronger")
	return true

func test_battle_viewmodel_presentation() -> bool:
	const BattleViewModel := preload("res://scripts/ui/battle_view_model.gd")
	const Catalog := preload("res://scripts/inventory/item_catalog.gd")

	_check(BattleViewModel.action_hint("potion", false).contains(str(Catalog.POTION_HEAL)), "battle_vm_potion_hint_pc_uses_catalog")
	_check(BattleViewModel.action_hint("potion", true).contains(str(Catalog.POTION_HEAL)), "battle_vm_potion_hint_mobile_uses_catalog")

	var heavy := BattleViewModel.intent_display("heavy", false)
	var charge := BattleViewModel.intent_display("charge", false)
	var over := BattleViewModel.intent_display("", true)
	_check(heavy.highlight_guard and str(heavy.badge).contains("重击") and str(heavy.icon_path) != "", "battle_vm_intent_heavy")
	_check(not charge.highlight_guard and str(charge.badge).contains("蓄力"), "battle_vm_intent_charge")
	_check(str(over.label) == "胜负已分" and str(over.icon_path) == "", "battle_vm_intent_over")

	# Execute takes priority over ultimate when both ready; hidden when battle over
	var sp_exec := BattleViewModel.special_button_state(true, 100, false, false, "听雨剑气")
	var sp_ult := BattleViewModel.special_button_state(false, 100, false, false, "太极剑气")
	var sp_mob := BattleViewModel.special_button_state(false, 100, false, true, "太极剑气")
	var sp_done := BattleViewModel.special_button_state(true, 100, true, false, "听雨剑气")
	_check(sp_exec.action == "execute" and sp_exec.visible and str(sp_exec.text) == "[5] 处决·斩", "battle_vm_special_execute_priority")
	_check(sp_ult.action == "ultimate" and sp_ult.visible and str(sp_ult.text) == "[5] 太极剑气", "battle_vm_special_ultimate_pc")
	_check(sp_mob.action == "ultimate" and str(sp_mob.text) == "太极剑气", "battle_vm_special_ultimate_mobile")
	_check(not sp_done.visible and sp_done.action == "", "battle_vm_special_hidden_when_over")

	_check(str(BattleViewModel.posture_state(100, true).text).contains("处决"), "battle_vm_posture_broken")
	_check(str(BattleViewModel.sword_gauge_state(100).text) == "绝技就绪", "battle_vm_gauge_ready")
	_check(BattleViewModel.log_tail_text([], "开场对峙") == "开场对峙", "battle_vm_log_intro")
	_check(BattleViewModel.log_tail_text(["a", "b", "c", "d", "e"], "") == "b\nc\nd\ne", "battle_vm_log_tail_last_4")

	var pop_parry := BattleViewModel.impact_popup_spec("enemy", 11, "parried")
	var pop_heal := BattleViewModel.impact_popup_spec("player", 35, "heal")
	var pop_heavy := BattleViewModel.impact_popup_spec("player", 28, "heavy")
	_check(str(pop_parry.text) == "金铁振刀！反伤 -11" and str(pop_parry.sync_hp) == "enemy", "battle_vm_popup_parry")
	_check(str(pop_heal.text) == "+35 气血" and str(pop_heal.sync_hp) == "heal", "battle_vm_popup_heal")
	_check(str(pop_heavy.text) == "重击 -28" and str(pop_heavy.sync_hp) == "player", "battle_vm_popup_heavy")
	return true

func test_atomic_encounter_and_battle_settlement() -> bool:
	var gs := root.get_node("GameState")
	gs.reset_new_game()
	# Activate explore bounty first so bounty advance is also included in the atomic encounter
	gs.last_bounty_kind = "combat"
	gs.accept_next_bounty()
	_check(gs.bounty_kind == "explore", "atomic_setup_explore_bounty")

	var hits: Array = []
	var on_changed := func() -> void:
		hits.append([gs.cultivation, gs.item_count("herb"), gs.gold, gs.reputation, gs.hp, gs.bounty_progress, gs.encounter_rarities_used.size()])
	gs.changed.connect(on_changed)

	# Single encounter payload mutating 7 fields must emit changed EXACTLY ONCE
	var settled: Dictionary = gs.settle_encounter_reward("rare", {
		"cultivation": 2,
		"item": "herb",
		"item_count": 2,
		"gold": 25,
		"reputation": 3,
		"hp_delta": -10,
	})
	_check(hits.size() == 1, "encounter_reward_emits_single_changed")
	_check(hits[0] == [2, 2, 55, 3, 90, 1, 1], "encounter_reward_exposes_only_final_state")
	_check((settled["parts"] as Array).size() == 5, "encounter_reward_returns_all_parts")

	# Combat encounter pre-bookkeeping emits changed ONCE
	hits.clear()
	gs.record_combat_encounter("common")
	_check(hits.size() == 1 and gs.bounty_progress == 2 and gs.encounter_rarities_used.size() == 2, "combat_encounter_record_single_changed")

	# Wild battle victory settlement emits changed ONCE (HP + potions + wild cult + wild gold + combat bounty)
	gs.changed.disconnect(on_changed)
	gs.reset_new_game()
	gs.accept_next_bounty()  # combat 0/2
	var b_hits: Array = []
	var on_b_changed := func() -> void:
		b_hits.append([gs.hp, gs.potions, gs.cultivation, gs.gold, gs.bounty_progress])
	gs.changed.connect(on_b_changed)
	gs.settle_battle_victory_rewards({"hp": 72, "potions": 1}, true, {"cultivation": 2}, 15)
	_check(b_hits.size() == 1 and b_hits[0] == [72, 1, 2, 45, 1], "wild_battle_victory_emits_single_changed")

	gs.changed.disconnect(on_b_changed)
	gs.reset_new_game()
	return true

func test_spatial_hash_grid_and_aoi() -> bool:
	var grid := SpatialHashGrid.new(16.0)
	_check(grid.cell_of(Vector2(-1.0, 0.0)) == Vector2i(-1, 0) and grid.cell_of(Vector2(16.0, 31.9)) == Vector2i(1, 1), "spatial_grid_cell_coords")

	# Upsert, move across cells, empty-bucket cleanup, circular AoI radius & nearest
	grid.upsert("a", Vector2(2.0, 3.0))
	grid.upsert("b", Vector2(10.0, 3.0))
	grid.upsert("c", Vector2(40.0, 40.0))
	_check(grid.size() == 3 and grid.cell_count() == 2, "spatial_grid_upsert_counts")

	var near := grid.query_radius(Vector2(0.0, 3.0), 5.0)
	_check(near == ["a"], "spatial_grid_radius_excludes_far_same_cell")
	_check(grid.query_nearest(Vector2(7.0, 3.0), 6.0) == "b", "spatial_grid_nearest_exact")
	_check(grid.query_nearest(Vector2(7.0, 3.0), 2.5) == null, "spatial_grid_nearest_respects_max_radius")

	# Filter predicate excludes specific candidate and returns next closest
	_check(grid.query_nearest(Vector2(7.0, 3.0), 10.0, func(e): return e != "b") == "a", "spatial_grid_filter_predicate")

	# Moving an entity across cells removes emptied cell bucket
	grid.upsert("c", Vector2(4.0, 3.0))
	_check(grid.cell_count() == 1 and grid.query_nearest(Vector2(4.1, 3.0), 2.0) == "c", "spatial_grid_move_prunes_empty_cell")
	_check(grid.remove("b") and not grid.remove("b") and grid.size() == 2, "spatial_grid_remove_idempotent")

	# Stale freed Object is pruned lazily on query without crashing
	var temp := Node3D.new()
	grid.upsert(temp, Vector2(0.0, 0.0))
	temp.free()
	_check(grid.query_nearest(Vector2(0.0, 0.0), 1.0) == null and grid.size() == 2, "spatial_grid_prunes_freed_object")

	# Exact parity between ShanheWorld3D SpatialHashGrid query and brute-force group scan
	var gs := root.get_node("GameState")
	gs.reset_new_game()
	var w := ShanheWorld3D.new()
	root.add_child(w)
	await process_frame
	var parity_ok := true
	for probe: Array in [
		[Vector2(-30.0, 44.0), 12.0],
		[Vector2(-34.0, 36.0), 3.8],
		[Vector2(30.0, 18.0), 28.0],
		[Vector2(86.0, 20.0), 60.0],
	]:
		var pos: Vector2 = probe[0]
		var rad: float = float(probe[1])
		w.player.teleport_meters(pos)
		var via_grid: Node3D = w.find_nearest_interactable(rad)
		var best_bf: Node3D = null
		var best_sq := rad * rad
		for node: Node in get_nodes_in_group("interactable"):
			if not (node is Node3D):
				continue
			var n3 := node as Node3D
			if n3.is_queued_for_deletion() or not n3.visible:
				continue
			if n3 is EncounterNode3D and (n3 as EncounterNode3D).used:
				continue
			var d_sq := pos.distance_squared_to(Vector2(n3.global_position.x, n3.global_position.z))
			if d_sq < best_sq:
				best_sq = d_sq
				best_bf = n3
		if via_grid != best_bf:
			parity_ok = false
	_check(parity_ok, "world_spatial_grid_matches_bruteforce_parity")

	# O(1) chunk_lookup resolves all 16 distinct regions
	var found_regions := {}
	for cx in 4:
		for cy in 4:
			var center := Vector2(-120.0 + float(cx) * 60.0 + 30.0, -120.0 + float(cy) * 60.0 + 30.0)
			w.player.teleport_meters(center)
			var r := w.region_at_player()
			found_regions[str(r.get("id", ""))] = true
	_check(found_regions.size() == 16, "world_chunk_lookup_resolves_all_16_regions")

	w.queue_free()
	await process_frame
	return true

func test_world_config_and_crowd_lod_scheduler() -> bool:
	const WorldConfig := preload("res://scripts/world3d/world_config.gd")
	const CrowdLod := preload("res://scripts/world3d/crowd_lod_scheduler.gd")
	var gs := root.get_node("GameState")

	# Read-only WorldConfig matches GameState.VISIBILITY_POINTS 1:1
	var budgets := WorldConfig.lod_budgets()
	var realms := WorldConfig.realms()
	var story := WorldConfig.story_npcs()
	_check(budgets.is_read_only() and int(budgets["visitors"]) == 2 and int(budgets["residents"]) == 3, "world_config_lod_budgets_read_only")
	_check(realms.is_read_only() and realms["village"].is_read_only() and WorldConfig.realm("unknown") == realms["village"], "world_config_realms_fallback")
	_check(story.is_read_only() and story.size() == 13, "world_config_story_npcs_13")
	var cfg_pts := {}
	for row: Dictionary in story:
		cfg_pts[str(row["interact_point"])] = true
	var vis_pts: Array = gs.get("VISIBILITY_POINTS") as Array
	var pts_match: bool = cfg_pts.size() == vis_pts.size()
	for pt_var: Variant in vis_pts:
		if not cfg_pts.has(str(pt_var)):
			pts_match = false
	_check(pts_match, "world_config_story_points_match_visibility_points")

	# CrowdLodScheduler hysteresis prevents flapping when simplified candidate is only 0.2m closer
	var items := ["detailed_near", "simplified_slightly_closer", "far"]
	var dists := {"detailed_near": 6.0, "simplified_slightly_closer": 5.8, "far": 15.0}
	var is_simp := func(k: String) -> bool: return k != "detailed_near"
	var id_of := func(k: String) -> int: return items.find(k)
	var ranked := CrowdLod.rank_candidates(items, dists, is_simp, id_of, 0.4)
	_check(ranked[0] == "detailed_near" and ranked[1] == "simplified_slightly_closer", "crowd_lod_hysteresis_prevents_flapping")
	# When simplified candidate moves 0.5m closer (> 0.4m hysteresis), it takes priority
	dists["simplified_slightly_closer"] = 5.5
	var ranked2 := CrowdLod.rank_candidates(items, dists, is_simp, id_of, 0.4)
	_check(ranked2[0] == "simplified_slightly_closer", "crowd_lod_hysteresis_allows_decisive_switch")
	return true
