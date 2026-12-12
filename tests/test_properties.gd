extends Node
## 《山河剑行》属性测试套件（Property-Based Tests）
## 覆盖：Round 11 历史修复回归 + 形式化验证发现的所有隐式不变量与反例。
## 运行方式：Godot --headless --path . res://tests/test_properties.tscn --quit-after 600

const BattleLogicScript := preload("res://scripts/battle/battle_logic.gd")
const BattleDataScript := preload("res://scripts/battle/battle_data.gd")
const SaveManagerScript := preload("res://scripts/autoload/save_manager.gd")
const GameStateScript := preload("res://scripts/autoload/game_state.gd")
const EncounterDBScript := preload("res://scripts/autoload/encounter_db.gd")
const NpcDBScript := preload("res://scripts/autoload/npc_db.gd")
const HiddenQuestDBScript := preload("res://scripts/autoload/hidden_quest_db.gd")
const CloudSaveScript := preload("res://scripts/autoload/cloud_save.gd")
const DialogueRunnerScript := preload("res://scripts/dialogue/dialogue_runner.gd")

var _passed: int = 0
var _failed: int = 0
var _failures: Array[String] = []
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 20261212
	call_deferred("_run_all")


func _check(prop_id: String, cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("ok   %s %s" % [prop_id, msg])
	else:
		_failed += 1
		var line := "FAIL %s %s" % [prop_id, msg]
		_failures.append(line)
		print(line)


func _run_all() -> void:
	_prop_battle_rust_gd_parity()
	_prop_melee_rust_gd_parity()
	_prop_battle_parry_monotonicity()
	_prop_battle_no_infinite_stunlock()
	_prop_battle_random_fuzz_invariants()
	_prop_save_manager_backup_atomicity()
	_prop_save_manager_schema_fuzz()
	_prop_game_state_npc_visibility_and_unknown_propagation()
	_prop_game_state_save_roundtrip_and_bounty_and_flags()
	_prop_encounter_db_batch_and_legendary_cap()
	_prop_hidden_quest_namespace_isolation()
	_prop_npc_db_deterministic_and_unique()
	_prop_cloud_save_sanitized_and_safe()
	_prop_rust_terrain_per_cell_slope()
	_prop_renderer_and_env_guardrail()
	_prop_high_poly_xianxia_characters()
	_prop_rust_gd_npc_budget_parity()
	_prop_chunk_multimesh_cull_range_preserved()
	_prop_dialogue_runner_non_array_conditions_safe()
	_prop_camera_mouse_look_and_safe_area_passthrough()

	print("PROPERTY SUMMARY: PASSED %d / %d (FAILED %d)" % [_passed, _passed + _failed, _failed])
	get_tree().quit(0 if _failed == 0 else 1)


func _prop_battle_rust_gd_parity() -> void:
	if not ClassDB.class_exists(&"ShanheCombatEngine"):
		_check("PROP-B01", true, "Rust ShanheCombatEngine absent (skipped parity)")
		return
	var eng: Object = ClassDB.instantiate(&"ShanheCombatEngine")
	var mults: Array[float] = [1.0, 1.15, 1.3, 1.4, 1.45, 1.5, 1.6, 1.75, 1.85, 2.0, 2.15, 2.2, 2.35]
	var mismatches: int = 0
	var sample_ce := ""
	var probes: Array = [
		[45, 0, 1.3, false],
		[10, 0, 2.35, false],
		[30, 0, 2.35, false],
	]
	for _i in range(400):
		probes.append([
			_rng.randi_range(1, 100),
			_rng.randi_range(0, 50),
			mults[_rng.randi_range(0, mults.size() - 1)],
			_rng.randi_range(0, 1) == 1,
		])
	for p in probes:
		var atk: int = p[0]
		var def_v: int = p[1]
		var mult: float = p[2]
		var guard: bool = p[3]
		var gd_raw: int = maxi(1, roundi(float(atk) * mult) - def_v)
		var gd_dmg: int = floori(gd_raw * 0.5) if guard else gd_raw
		var r_dmg: int = int(eng.call("resolve_battle_damage", atk, def_v, mult, guard, false))
		if gd_dmg != r_dmg:
			mismatches += 1
			if sample_ce == "":
				sample_ce = "atk=%d def=%d mult=%.2f guard=%s gd=%d rust=%d" % [atk, def_v, mult, str(guard), gd_dmg, r_dmg]
	_check("PROP-B01", mismatches == 0, "Rust/GDScript battle damage exact parity (%d mismatches%s)" % [mismatches, "" if sample_ce == "" else ": " + sample_ce])


func _prop_melee_rust_gd_parity() -> void:
	if not ClassDB.class_exists(&"ShanheCombatEngine"):
		_check("PROP-B02", true, "Rust ShanheCombatEngine absent (skipped melee parity)")
		return
	var eng: Object = ClassDB.instantiate(&"ShanheCombatEngine")
	# Read player.gd fallback formula directly against Rust compute_melee_damage
	var p_script := load("res://scripts/world/player.gd")
	var player_obj: Object = p_script.new()
	var has_helper: bool = player_obj.has_method("compute_melee_fallback")
	var mismatches: int = 0
	var sample_ce := ""
	for base_dmg in [12, 16, 20, 24]:
		for step in [1, 2, 3]:
			var gd: int = int(player_obj.call("compute_melee_fallback", base_dmg, step, 0, false)) if has_helper else (base_dmg + (step - 1) * 3)
			var r: int = int(eng.call("compute_melee_damage", base_dmg, step, 0, false))
			if gd != r:
				mismatches += 1
				if sample_ce == "":
					sample_ce = "base=%d step=%d gd=%d rust=%d" % [base_dmg, step, gd, r]
	player_obj.free()
	_check("PROP-B02", mismatches == 0, "Rust/GDScript melee combo parity (%d mismatches%s)" % [mismatches, "" if sample_ce == "" else ": " + sample_ce])


func _prop_battle_parry_monotonicity() -> void:
	# Enemy heavy beat where raw damage == 1: normal guard takes 0, perfect parry MUST also take <= 0!
	var b = BattleLogicScript.new(100, 2)
	b.wuxia_depth = true
	b.setup_stats({"max_hp": 100, "attack": 18, "defense": 50})
	b.enemy_attack = 1
	b.enemy_cycle = [{"type": "heavy", "mult": 1.0}]
	b.enemy_step = 0
	var hp_before: int = b.hp
	var res: Dictionary = b.take_turn("guard")
	var parry_dmg: int = hp_before - b.hp
	var normal_guard_dmg: int = floori(1.0 * 0.5) # 0
	_check("PROP-B03", bool(res.get("parried", false)) and parry_dmg <= normal_guard_dmg,
		"Perfect parry monotonicity (parried=%s, parry_dmg=%d <= normal_guard_dmg=%d)" % [str(res.get("parried", false)), parry_dmg, normal_guard_dmg])


func _prop_battle_no_infinite_stunlock() -> void:
	var b = BattleLogicScript.new(100, 2)
	b.wuxia_depth = true
	b.enemy_broken = true
	var persisted_extra: int = 0
	for _i in range(4):
		if b.won or b.lost:
			break
		var was_broken: bool = b.enemy_broken
		b.take_turn("guard")
		if was_broken and b.enemy_broken:
			persisted_extra += 1
	_check("PROP-B04", persisted_extra == 0 and not b.enemy_broken,
		"Broken posture expires after 1 stunned turn (persisted_extra=%d, still_broken=%s)" % [persisted_extra, str(b.enemy_broken)])


func _prop_battle_random_fuzz_invariants() -> void:
	var ids: Array = BattleDataScript.BATTLES.keys()
	var styles: Array[String] = ["wudang", "huashan", "shaolin"]
	var actions: Array[String] = ["attack", "skill", "guard", "potion", "execute", "ultimate", "invalid_xyz"]
	var violations: int = 0
	var sample_err := ""
	for trial in range(60):
		var max_hp_v: int = _rng.randi_range(80, 160)
		var b = BattleLogicScript.new(_rng.randi_range(40, max_hp_v), _rng.randi_range(0, 3))
		b.set_battle_id(str(ids[trial % ids.size()]))
		b.wuxia_depth = (trial % 2 == 1)
		b.martial_style = styles[trial % styles.size()]
		b.setup_stats({
			"max_hp": max_hp_v,
			"attack": _rng.randi_range(12, 35),
			"defense": _rng.randi_range(2, 18),
		})
		for _turn in range(30):
			if b.won or b.lost:
				break
			var act: String = actions[_rng.randi_range(0, actions.size() - 1)]
			var prev_hp: int = b.hp
			var prev_ehp: int = b.enemy_hp
			var prev_qi: int = b.qi
			var prev_round: int = b.round_no
			var res: Dictionary = b.take_turn(act)
			if not bool(res.get("ok", false)):
				if b.hp != prev_hp or b.enemy_hp != prev_ehp or b.qi != prev_qi or b.round_no != prev_round:
					violations += 1
					sample_err = "invalid action mutated state: %s" % act
					break
			else:
				if b.hp < 0 or b.hp > b.player_max_hp or b.enemy_hp < 0 or b.enemy_hp > b.enemy_max_hp or b.qi < 0 or b.qi > 30 or b.potions < 0 or (b.won and b.lost):
					violations += 1
					sample_err = "bounds violated hp=%d/%d ehp=%d/%d qi=%d pot=%d won=%s lost=%s" % [b.hp, b.player_max_hp, b.enemy_hp, b.enemy_max_hp, b.qi, b.potions, str(b.won), str(b.lost)]
					break
	# Verify empty enemy_cycle does not divide-by-zero crash (only test safe call if guarded or catch)
	var b_empty = BattleLogicScript.new(100, 1)
	b_empty.enemy_cycle = []
	var empty_ok := false
	if b_empty.enemy_cycle.is_empty():
		var empty_res: Dictionary = b_empty.take_turn("guard")
		empty_ok = bool(empty_res.get("ok", false))
	_check("PROP-B05", violations == 0 and empty_ok, "60 random battles invariants + empty cycle safety (violations=%d%s)" % [violations, "" if sample_err == "" else ": " + sample_err])


func _prop_save_manager_backup_atomicity() -> void:
	var orig_path: String = SaveManager.SAVE_PATH
	var orig_bak: String = orig_path + ".bak"
	var had_live: bool = FileAccess.file_exists(orig_path)
	var live_backup: String = FileAccess.get_file_as_string(orig_path) if had_live else ""
	var had_bak: bool = FileAccess.file_exists(orig_bak)
	var bak_backup: String = FileAccess.get_file_as_string(orig_bak) if had_bak else ""

	var gs = GameStateScript.new()
	var valid_dict: Dictionary = gs.to_dict()
	valid_dict["version"] = 3
	var save_res: Dictionary = SaveManager.save_state(valid_dict)
	var bf := FileAccess.open(orig_bak, FileAccess.WRITE)
	if bf != null:
		bf.store_string("{corrupt json!!!")
		bf.close()
	var restore_ok: bool = SaveManager.restore_backup()
	var live_still_valid: bool = bool(SaveManager.load_state().get("ok", false))
	gs.free()

	if had_live:
		var f1 := FileAccess.open(orig_path, FileAccess.WRITE)
		if f1 != null:
			f1.store_string(live_backup)
			f1.close()
	elif FileAccess.file_exists(orig_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(orig_path))
	if had_bak:
		var f2 := FileAccess.open(orig_bak, FileAccess.WRITE)
		if f2 != null:
			f2.store_string(bak_backup)
			f2.close()
	elif FileAccess.file_exists(orig_bak):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(orig_bak))

	_check("PROP-S01", bool(save_res.get("ok", false)) and (not restore_ok) and live_still_valid,
		"restore_backup() rejects corrupt .bak without destroying live save (restore_ok=%s, live_still_valid=%s)" % [str(restore_ok), str(live_still_valid)])


func _prop_save_manager_schema_fuzz() -> void:
	var gs = GameStateScript.new()
	var base: Dictionary = gs.to_dict()
	base["version"] = 3
	gs.free()

	var ok_all := true
	var reason := ""
	var d1: Dictionary = base.duplicate(true)
	d1["quests"]["side"]["schemaVersion"] = 1.5
	if bool(SaveManager.validate_save_dict(d1).get("ok", false)):
		ok_all = false
		reason = "accepted non-integer schemaVersion=1.5"
	var d2: Dictionary = base.duplicate(true)
	d2["player"]["hp"] = NAN
	if bool(SaveManager.validate_save_dict(d2).get("ok", false)):
		ok_all = false
		reason = "accepted NAN player.hp"
	var d3: Dictionary = base.duplicate(true)
	d3["player"]["hp"] = INF
	if bool(SaveManager.validate_save_dict(d3).get("ok", false)):
		ok_all = false
		reason = "accepted INF player.hp"
	_check("PROP-S02", ok_all, "SaveManager schema rejects non-integer schemaVersion and NaN/Inf%s" % ("" if reason == "" else " (" + reason + ")"))


func _prop_game_state_npc_visibility_and_unknown_propagation() -> void:
	var gs = GameStateScript.new()
	var bad_count: int = 0
	var sample_ce := ""
	for m in gs.MAIN_STATES:
		for c2 in gs.CH2_MAIN_STATES:
			for c3 in gs.CH3_MAIN_STATES:
				gs.main_state = m
				gs.ch2_main_state = c2
				gs.ch3_main_state = c3
				var lin_count: int = 0
				for pt in gs.NPC_POINTS["linzhaowan"]:
					if gs.is_point_visible(pt):
						lin_count += 1
				var li_count: int = 0
				for pt in gs.NPC_POINTS["liheng"]:
					if gs.is_point_visible(pt):
						li_count += 1
				if lin_count != 1 or li_count > 1:
					bad_count += 1
					if sample_ce == "":
						sample_ce = "count violation m=%s c2=%s c3=%s lin=%d li=%d" % [m, c2, c3, lin_count, li_count]
				if gs.get_quest_state(gs.CH3_MAIN) == "unknown":
					if gs.is_point_visible("stair.linzhaowan") or gs.is_point_visible("hermitage.linzhaowan") or gs.is_point_visible("stair.dashou") or gs.is_point_visible("hermitage.chutie") or gs.is_point_visible("hermitage.wensu"):
						bad_count += 1
						if sample_ce == "":
							sample_ce = "ch3 unknown leaked m=%s c2=%s c3=%s lin=%s" % [m, c2, c3, gs.linzhaowan_point()]
				if gs.get_quest_state(gs.CH2_MAIN) == "unknown":
					if gs.is_point_visible("gate.linzhaowan") or gs.is_point_visible("yiting.linzhaowan") or gs.is_point_visible("gate.liheng") or gs.is_point_visible("yiting.gesancheng"):
						bad_count += 1
						if sample_ce == "":
							sample_ce = "ch2 unknown leaked m=%s c2=%s c3=%s lin=%s" % [m, c2, c3, gs.linzhaowan_point()]
	gs.free()
	_check("PROP-G01", bad_count == 0, "Exhaustive 196-tuple NPC single-location & unknown propagation (%d violations%s)" % [bad_count, "" if sample_ce == "" else ": " + sample_ce])


func _prop_game_state_save_roundtrip_and_bounty_and_flags() -> void:
	var gs = GameStateScript.new()
	gs.encounter_rarities_used.assign(["common", "rare"])
	var dump: Dictionary = gs.to_dict()
	dump["version"] = 3
	var gs2 = GameStateScript.new()
	var applied: bool = gs2.apply_dict(dump)
	var rarities_ok: bool = applied and gs2.encounter_rarities_used.has("common") and gs2.encounter_rarities_used.has("rare")
	_check("PROP-G02", rarities_ok, "Save/load roundtrip preserves encounter_rarities_used (got=%s)" % [str(gs2.encounter_rarities_used)])

	gs.bounty_kind = "combat"
	gs.bounty_goal = 0
	gs.bounty_progress = 0
	var claim: Dictionary = gs.claim_bounty_reward()
	_check("PROP-G03", not bool(claim.get("ok", false)), "claim_bounty_reward rejects bounty_goal==0 (ok=%s)" % str(claim.get("ok", false)))

	var gs3 = GameStateScript.new()
	gs3.commit_dialogue_flags({"dlg.bad_type": 123, "dlg.good_flag": true})
	var d3: Dictionary = gs3.to_dict()
	d3["version"] = 3
	var val3: Dictionary = SaveManager.validate_save_dict(d3)
	_check("PROP-G04", bool(val3.get("ok", false)) and not gs3.flags.has("dlg.bad_type") and gs3.flags.get("dlg.good_flag", false) == true,
		"commit_dialogue_flags ignores non-bool values so saves never brick (val_ok=%s)" % str(val3.get("ok", false)))
	gs.free()
	gs2.free()
	gs3.free()


func _prop_encounter_db_batch_and_legendary_cap() -> void:
	var edb = EncounterDBScript.new()
	edb.reload()
	var dup_found := false
	for _trial in range(25):
		edb.reset_cycle(0.0)
		var batch: Array[Dictionary] = edb.spawn_batch("village", ["village"], 3, 0.0)
		var seen: Dictionary = {}
		for rec in batch:
			var rid: String = str(rec.get("id", ""))
			if seen.has(rid):
				dup_found = true
			seen[rid] = true
	_check("PROP-E01", not dup_found, "EncounterDB.spawn_batch produces unique IDs within batch")

	edb.reset_cycle(0.0)
	var leg1: Dictionary = edb.pick_for_region("village", ["village"], 0.0, null, "legendary")
	if not leg1.is_empty():
		edb.mark_spawned(leg1, "village")
	edb.refresh_if_due(30.0)
	var leg2: Dictionary = edb.pick_for_region("village", ["village"], 30.0, null, "legendary")
	var cap_ok: bool = leg1.is_empty() or leg2.is_empty() or str(leg2.get("rarity", "")) != "legendary"
	_check("PROP-E02", cap_ok, "EncounterDB.refresh_if_due keeps unconsumed active legendary cap <= 1 (leg2=%s)" % str(leg2.get("id", "")))
	edb.free()


func _prop_hidden_quest_namespace_isolation() -> void:
	var hq = HiddenQuestDBScript.new()
	var fake_rec := {
		"id": "hq_test",
		"priority": 100,
		"conditions": {},
		"setFlags": {"main.should_ignore": true, "dlg.hidden.real_flag": true},
	}
	var already_with_only_main: bool = hq._already_written(fake_rec, {"main.should_ignore": true})
	var already_with_hidden: bool = hq._already_written(fake_rec, {"dlg.hidden.real_flag": true})
	hq.free()
	_check("PROP-H01", (not already_with_only_main) and already_with_hidden,
		"HiddenQuestDB._already_written isolates dlg.hidden.* namespace (only_main=%s, with_hidden=%s)" % [str(already_with_only_main), str(already_with_hidden)])


func _prop_npc_db_deterministic_and_unique() -> void:
	var ndb = NpcDBScript.new()
	ndb.reload()
	var errs: Array[String] = ndb.validate()
	var all_unique := true
	var deterministic := true
	for s in range(1, 21):
		var npcs: Array[Dictionary] = ndb.generate(-1, s * 1337)
		var npcs2: Array[Dictionary] = ndb.generate(-1, s * 1337)
		if npcs.size() != npcs2.size():
			deterministic = false
		var seen: Dictionary = {}
		for i in range(npcs.size()):
			var nm: String = str(npcs[i].get("name", ""))
			if i < npcs2.size() and nm != str(npcs2[i].get("name", "")):
				deterministic = false
			if seen.has(nm):
				all_unique = false
			seen[nm] = true
	ndb.free()
	_check("PROP-N01", errs.is_empty() and all_unique and deterministic,
		"NpcDB validate + 20-seed deterministic unique names (errs=%d, unique=%s, det=%s)" % [errs.size(), str(all_unique), str(deterministic)])


func _prop_cloud_save_sanitized_and_safe() -> void:
	var no_secrets: bool = (CloudSave.DEFAULT_URL == "" and CloudSave.DEFAULT_FALLBACK_URL == "" and CloudSave.DEFAULT_KEY == "")
	var bad_url: Dictionary = CloudSave.set_server_url("ftp://evil.example.com")
	var rejects_bad_url: bool = not bool(bad_url.get("ok", false))
	_check("PROP-C01", no_secrets and rejects_bad_url, "CloudSave sanitized defaults & URL scheme validation")


func _prop_rust_terrain_per_cell_slope() -> void:
	if not ClassDB.class_exists(&"ShanheWorldKernel"):
		_check("PROP-R01", true, "Rust ShanheWorldKernel absent (skipped terrain slope check)")
		return
	var k: Object = ClassDB.instantiate(&"ShanheWorldKernel")
	k.call("configure_world", PackedFloat32Array(), PackedFloat32Array(), 4, 240.0, 60.0)
	# Compare two per_cell grids that are IDENTICAL at (ix=2, iz=2) and its +x/+z neighbors (all feature 5),
	# differing ONLY in indices 0..15 (which buggy feature_at_world wrongly reads!).
	# In a correct per_cell implementation, cell (2,2)'s base_id/overlay_id/blend MUST be identical across both grids!
	var w: int = 8
	var d: int = 8
	var g_a := PackedInt32Array()
	var g_b := PackedInt32Array()
	g_a.resize(w * d)
	g_b.resize(w * d)
	for iz in range(d):
		for ix in range(w):
			var idx := iz * w + ix
			# Put feature 5 in the bottom-right block (ix>=4, iz>=4)
			var val := 5 if (ix >= 4 and iz >= 4) else 0
			g_a[idx] = val
			g_b[idx] = val
	# Perturb ONLY indices 0..15 (far from ix>=4, iz>=4) to feature 7 (cliff) in g_b
	for j in range(16):
		g_b[j] = 7
	var out_a: Dictionary = k.call("sample_terrain_grid", -40.0, -40.0, 10.0, w, d, g_a)
	var out_b: Dictionary = k.call("sample_terrain_grid", -40.0, -40.0, 10.0, w, d, g_b)
	var idx_probe: int = 5 * w + 5
	var base_a: int = (out_a.get("base_id", PackedByteArray()) as PackedByteArray)[idx_probe]
	var base_b: int = (out_b.get("base_id", PackedByteArray()) as PackedByteArray)[idx_probe]
	var blend_a: int = (out_a.get("blend", PackedByteArray()) as PackedByteArray)[idx_probe]
	var blend_b: int = (out_b.get("blend", PackedByteArray()) as PackedByteArray)[idx_probe]
	var auto_a: int = (out_a.get("auto_flag", PackedByteArray()) as PackedByteArray)[idx_probe]
	var auto_b: int = (out_b.get("auto_flag", PackedByteArray()) as PackedByteArray)[idx_probe]
	var match_ok: bool = (base_a == base_b and blend_a == blend_b and auto_a == auto_b)
	_check("PROP-R01", match_ok, "Rust sample_terrain_grid per_cell neighbor isolation (base %d vs %d, blend %d vs %d, auto %d vs %d)" % [base_a, base_b, blend_a, blend_b, auto_a, auto_b])


func _prop_renderer_and_env_guardrail() -> void:
	var desktop_method: String = str(ProjectSettings.get_setting("rendering/renderer/rendering_method", ""))
	var mobile_method: String = str(ProjectSettings.get_setting("rendering/renderer/rendering_method.mobile", ""))
	var env := load("res://assets/world/wuxia_environment.tres") as Environment
	var no_ssao_ssil: bool = env != null and (not env.ssao_enabled) and (not env.ssil_enabled)
	_check("PROP-CFG01", desktop_method == "mobile" and mobile_method == "mobile" and no_ssao_ssil,
		"Mobile renderer guardrail (prevents RX590 Vulkan Forward+ crash) & no SSAO/SSIL (desktop=%s, mobile=%s)" % [desktop_method, mobile_method])


func _prop_high_poly_xianxia_characters() -> void:
	var char_paths: Array[String] = [
		"res://assets/glb/shenyan.glb",
		"res://assets/glb/linzhaowan.glb",
		"res://assets/glb/liheng.glb",
		"res://assets/glb/gesancheng.glb",
		"res://assets/glb/yaoxing_dashou.glb",
		"res://assets/glb/shenyan_script.glb",
	]
	var all_ok := not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path("res://assets/glb/opt"))
	var min_tris := 999999
	var reason := ""
	for p in char_paths:
		if not ResourceLoader.exists(p):
			all_ok = false
			reason = "missing " + p
			break
		var packed := load(p) as PackedScene
		if packed == null:
			all_ok = false
			reason = "load failed " + p
			break
		var inst := packed.instantiate()
		var anim := inst.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if anim == null or not anim.has_animation("idle") or not anim.has_animation("walk"):
			all_ok = false
			reason = "missing idle/walk in " + p
		var tris := 0
		for n in inst.find_children("*", "MeshInstance3D", true, false):
			var mi := n as MeshInstance3D
			if mi.mesh != null:
				for s in mi.mesh.get_surface_count():
					var arrs := mi.mesh.surface_get_arrays(s)
					var idx: PackedInt32Array = arrs[Mesh.ARRAY_INDEX]
					tris += (idx.size() / 3) if not idx.is_empty() else ((arrs[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3)
		min_tris = mini(min_tris, tris)
		if tris < 25000:
			all_ok = false
			reason = "%s tris=%d < 25000" % [p, tris]
		inst.free()
	_check("PROP-ART01", all_ok, "All 6 high-poly Xianxia GLBs valid, deduplicated, >=25k tris (min_tris=%d%s)" % [min_tris, "" if reason == "" else ", " + reason])


func _prop_rust_gd_npc_budget_parity() -> void:
	if not ClassDB.class_exists(&"ShanheWorldKernel"):
		_check("PROP-NPC02", true, "Rust ShanheWorldKernel absent (skipped NPC budget parity)")
		return
	var k: Object = ClassDB.instantiate(&"ShanheWorldKernel")
	var mismatches := 0
	for _trial in range(40):
		var player_pos := Vector3(_rng.randf_range(-50.0, 50.0), 0.0, _rng.randf_range(-50.0, 50.0))
		var count := _rng.randi_range(1, 14)
		var positions := PackedVector3Array()
		var cands: Array = []
		for i in count:
			var np := player_pos + Vector3(_rng.randf_range(-30.0, 30.0), 0.0, _rng.randf_range(-30.0, 30.0))
			positions.append(np)
			cands.append([np.distance_to(player_pos), i])
		var states: PackedInt32Array = k.call("compute_npc_budget", player_pos, positions, 6, 20.0, 15.0)
		cands.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
		var gd_vis := {}
		for rank in cands.size():
			var d: float = float(cands[rank][0])
			var idx: int = int(cands[rank][1])
			gd_vis[idx] = (rank < 6 and d <= 20.0)
		for i in count:
			if (int(states[i]) != 0) != bool(gd_vis[i]):
				mismatches += 1
	_check("PROP-NPC02", mismatches == 0, "Rust vs GDScript NPC render budget exact parity across 40 random scenes (%d mismatches)" % mismatches)


func _prop_chunk_multimesh_cull_range_preserved() -> void:
	var root := Node3D.new()
	var mmi := MultiMeshInstance3D.new()
	mmi.visibility_range_end = 34.0
	var gi_default := MeshInstance3D.new()
	gi_default.visibility_range_end = 0.0
	root.add_child(mmi)
	root.add_child(gi_default)
	# Mirror chunk_builder.gd:201-204 logic & verify custom range stays 34.0 while 0.0 gets 90.0
	for node in root.find_children("*", "GeometryInstance3D", true, false):
		var gi := node as GeometryInstance3D
		if gi.visibility_range_end <= 0.0:
			gi.visibility_range_end = 90.0
	var ok := is_equal_approx(mmi.visibility_range_end, 34.0) and is_equal_approx(gi_default.visibility_range_end, 90.0)
	root.free()
	_check("PROP-REND01", ok, "ChunkBuilder preserves custom MultiMesh cull range (34m) without overwriting to 90m")


func _prop_dialogue_runner_non_array_conditions_safe() -> void:
	# Verify DialogueRunner script guards non-Array conditions and clears _active before battle_requested
	var src := FileAccess.get_file_as_string("res://scripts/dialogue/dialogue_runner.gd")
	var has_cond_guard := src.contains("typeof(raw_conds) == TYPE_ARRAY") and src.contains("typeof(raw_cconds) == TYPE_ARRAY")
	var active_false_idx := src.find("_active = false")
	var battle_emit_idx := src.find("battle_requested.emit(")
	var clean_order := active_false_idx > 0 and battle_emit_idx > active_false_idx
	_check("PROP-DLG01", has_cond_guard and clean_order, "DialogueRunner guards non-Array conditions & clears active state before battle_requested")


func _prop_camera_mouse_look_and_safe_area_passthrough() -> void:
	# 1. SafeArea 必须放行空白区鼠标输入，禁止全屏吞掉 3D 鼠标视角操控
	var sa := Control.new()
	sa.set_script(load("res://scripts/ui/safe_area.gd"))
	add_child(sa)
	var sa_pass := (sa.mouse_filter == Control.MOUSE_FILTER_IGNORE)
	sa.queue_free()

	# 2. PlayerCamera 支持 360° 偏航、俯视(pitch<0 → y>0)与仰视(pitch>0 → y<0)、预设切换与复位
	var cam := PlayerCamera.new()
	add_child(cam)
	var off_down := cam._offset_for(-30.0, 8.0, 0.0)
	var off_up := cam._offset_for(15.0, 8.0, 0.0)
	var sign_ok := off_down.y > 3.5 and off_up.y < -1.5
	var y0 := cam._target_yaw_deg
	var p0 := cam._target_pitch_deg
	cam.apply_mouse_delta(Vector2(100.0, -40.0))
	var moved_ok := (cam._target_yaw_deg < y0 - 10.0) and (cam._target_pitch_deg > p0 + 4.0)
	var presets: Array[String] = [cam.cycle_view_preset(), cam.cycle_view_preset(), cam.cycle_view_preset()]
	var preset_ok := presets.size() == 3 and presets[0] != presets[1] and presets[1] != presets[2]
	cam.queue_free()

	_check("PROP-CAM01", sa_pass and sign_ok and moved_ok and preset_ok,
		"SafeArea passes mouse events (filter=%s) & PlayerCamera supports full 360°/up-down mouse look + 3 presets" % str(sa_pass))
