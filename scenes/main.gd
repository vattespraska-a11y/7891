extends Node3D
## 《山河剑行》Godot 4.7.2 3D 卡通角色 + HD-2D 质感场景主入口（方向 3 正式版）：
## 串联 ShanheWorld3D（16 区块开放世界与模块化 3D 卡通人物）、Hd2dCameraRig（42° 固定俯视+移轴景深/Compatibility 降级层）、
## GameHUD（状态/山河图/虚拟摇杆）、DialogueRunner（三章主线+5支线+隐藏传闻）以及 BattlePanel 回合深度战斗。

const INTERACT_RANGE_M := 3.8
const SENSE_RANGE_M := 28.0
const Sfx := preload("res://scripts/audio/sfx_player.gd")
const SHADER_COMPAT_TS := preload("res://shaders/hd2d_compat_tiltshift.gdshader")

var world: ShanheWorld3D
var hud: GameHUD
var compat_tiltshift_layer: CanvasLayer
var compat_tiltshift_rect: ColorRect
var _runner: Node
var _battle_panel: BattlePanel
var _focus_target: Node3D = null
var _dialogue_active := false
var _in_battle := false
var _pending_battle_id := ""
var _pending_wild_payload: Dictionary = {}
var _realm_order := ["village", "cangwu", "donghai"]
var _realm_idx := 0
var _focus_acc := 0.0
var _save_path := SaveManager.SAVE_PATH

func _ready() -> void:
	# 启动时自动读取已有存档（若无存档则保持新档默认态）
	if SaveManager.has_save(_save_path) or SaveManager.has_backup(_save_path):
		var load_res := GameState.load_game(_save_path)
		if bool(load_res.get("recovered", false)):
			push_warning("MainHD2D: " + str(load_res.get("note", "已从备份恢复存档")))

	world = ShanheWorld3D.new()
	world.name = "World3D"
	add_child(world)
	world.player.set_active(true)

	# GL Compatibility 渲染器移轴景深替代层（置于 HUD 下方 layer=0，仅 Compatibility 时显示）
	_build_compat_tiltshift_layer()
	if world.camera_rig != null:
		world.camera_rig.bind_compat_overlay(compat_tiltshift_rect)

	hud = GameHUD.new()
	hud.name = "HUD"
	add_child(hud)
	hud.bind_world(world, world.player)
	hud.modal_changed.connect(func(open: bool):
		if not _dialogue_active and not _in_battle:
			world.player.set_active(not open))
	if hud.joystick != null and hud.joystick.has_signal("moved"):
		hud.joystick.connect("moved", world.player.set_joystick_input)
	hud.action_pressed.connect(_on_action_pressed)
	hud.attack_pressed.connect(_on_attack_pressed)
	hud.skill_triggered.connect(_on_skill_triggered)
	hud.teleport_requested.connect(_on_teleport_requested)
	hud.cloud_save_loaded.connect(_on_cloud_save_loaded)
	hud.scene_switch_requested.connect(_cycle_realm)
	hud.scene_target_requested.connect(_on_realm_target_requested)

	_runner = Node.new()
	_runner.name = "DialogueRunner"
	_runner.set_script(load("res://scripts/dialogue/dialogue_runner.gd"))
	add_child(_runner)
	_runner.call("bind", hud.dialogue_panel)
	_runner.connect("finished", _on_dialogue_finished)
	_runner.connect("battle_requested", _on_battle_requested)

	_battle_panel = BattlePanel.new()
	_battle_panel.name = "BattlePanel"
	hud.add_child(_battle_panel)
	_battle_panel.battle_closed.connect(_on_battle_closed)
	_battle_panel.stats_changed.connect(hud.set_status_values)

	world.apply_state()
	if world.camera_rig != null:
		world.camera_rig.snap_to_target()
	hud.refresh()
	hud.set_interaction("交谈", false)
	hud.show_toast("「镜」V 越肩 · F6 四季 · F7 换景 · F8 青溪河谷 · 「盟」联机 · WASD 移动 · 滚轮推拉 · M 地图\nE/Enter 交谈 · F 剑意 · J/Space 攻击 · Q/Shift 轻功 · R 调息 · H 服药")
	if not DisplayServer.get_name().to_lower().contains("headless"):
		Sfx.start_bgm.call_deferred(self)

func _build_compat_tiltshift_layer() -> void:
	compat_tiltshift_layer = CanvasLayer.new()
	compat_tiltshift_layer.name = "CompatTiltShiftLayer"
	compat_tiltshift_layer.layer = 0
	add_child(compat_tiltshift_layer)

	compat_tiltshift_rect = ColorRect.new()
	compat_tiltshift_rect.name = "CompatTiltShiftRect"
	compat_tiltshift_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	compat_tiltshift_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = SHADER_COMPAT_TS
	compat_tiltshift_rect.material = mat
	compat_tiltshift_rect.visible = false
	compat_tiltshift_layer.add_child(compat_tiltshift_rect)

func _exit_tree() -> void:
	Sfx.clear_cache()

func _process(delta: float) -> void:
	if _dialogue_active or _in_battle or (hud != null and (hud.is_modal_open() or hud.village.socket != null)):
		_set_focus(null)
		return
	_focus_acc += delta
	if _focus_acc < 0.08:
		return
	_focus_acc = 0.0
	var nearest := world.find_nearest_interactable(INTERACT_RANGE_M)
	_set_focus(nearest)

# 独立物理世界，保留原地图、任务、玩家位置和时钟。
var _river_layer: CanvasLayer
func _visit_river() -> void:
	if _river_layer or hud.is_modal_open() or hud.village.socket != null:
		return
	var river := (load("res://valley/river.tscn") as PackedScene).instantiate()
	var layer := CanvasLayer.new()
	layer.name = "RiverPreview"
	layer.layer = 110
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	var container := SubViewportContainer.new()
	container.stretch = true
	container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var screen := SubViewport.new()
	screen.own_world_3d = true
	screen.handle_input_locally = false
	var clock := get_node("/root/GameClock")
	var stopped: bool = clock.paused
	var original := process_mode
	clock.paused = true
	_river_layer = layer
	process_mode = Node.PROCESS_MODE_DISABLED
	world.hide()
	hud.hide()
	add_child(layer)
	layer.add_child(container)
	container.add_child(screen)
	screen.add_child(river)
	river.leaving.connect(func():
		_river_layer = null
		layer.queue_free()
		world.show()
		hud.show()
		clock.paused = stopped
		process_mode = original, CONNECT_ONE_SHOT)

func _unhandled_input(event: InputEvent) -> void:
	if _dialogue_active or _in_battle:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F8:
		get_viewport().set_input_as_handled()
		_visit_river()
		return
	if hud != null and hud.is_modal_open():
		if hud.village_panel.visible:
			return
		if event.is_action_pressed("toggle_map"):
			hud.toggle_map()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed("open_bag"):
			hud.toggle_bag()
			get_viewport().set_input_as_handled()
		return
	if hud.village.socket != null and event.is_action_pressed("interact"):
		hud._open_overlay(hud.village_panel)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("interact"):
		_on_action_pressed()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("attack"):
		_on_attack_pressed()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("dash"):
		_on_skill_triggered(0)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("sense"):
		_on_skill_triggered(1)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("meditate"):
		_on_skill_triggered(2)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("quick_heal"):
		_on_skill_triggered(3)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("toggle_map"):
		if hud != null:
			hud.toggle_map()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("open_bag"):
		if hud != null:
			hud.toggle_bag()
		get_viewport().set_input_as_handled()
	elif event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo and k.keycode == KEY_V:
			hud.toggle_view()
			get_viewport().set_input_as_handled()
		elif k.pressed and not k.echo and k.keycode == KEY_F6:
			hud.cycle_season()
			get_viewport().set_input_as_handled()
		elif k.pressed and not k.echo and k.keycode == KEY_F7:
			GameClock.set_landscape(GameClock.epoch,randi() & 0x7fffffff,GameClock.game_minutes)
			hud.show_toast("青溪新景 · 种子 %d" % GameClock.landscape_seed)
			get_viewport().set_input_as_handled()
		elif k.pressed and not k.echo and k.keycode == KEY_F8:
			_cycle_realm()
			get_viewport().set_input_as_handled()

func _set_focus(target: Node3D) -> void:
	if is_instance_valid(_focus_target) and _focus_target == target:
		return
	if typeof(_focus_target) == TYPE_NIL and target == null:
		return
	if _focus_target != null and is_instance_valid(_focus_target) and _focus_target.has_method("set_focused"):
		_focus_target.call("set_focused", false)
	_focus_target = target
	if _focus_target != null and _focus_target.has_method("set_focused"):
		_focus_target.call("set_focused", true)
	if hud == null:
		return
	if _focus_target == null:
		var visiting := hud.village.socket != null
		hud.set_interaction("结盟" if visiting else "交谈", visiting)
	elif _focus_target is Npc3D:
		hud.set_interaction("与%s交谈" % (_focus_target as Npc3D).display_name, true)
	elif _focus_target is EncounterNode3D:
		hud.set_interaction((_focus_target as EncounterNode3D).prompt(), true)

func _on_action_pressed() -> void:
	if hud.village.socket != null:
		hud._open_overlay(hud.village_panel)
		return
	if _dialogue_active or _in_battle or _focus_target == null or not is_instance_valid(_focus_target) or _focus_target.is_queued_for_deletion():
		return
	if _focus_target is Npc3D:
		_interact_npc(_focus_target as Npc3D)
	elif _focus_target is EncounterNode3D:
		_interact_encounter(_focus_target as EncounterNode3D)

func start_dialogue_point(point: String) -> bool:
	if _dialogue_active or _in_battle or point == "":
		return false
	var dlg := DialogueDB.pick_dialogue(point)
	if dlg.is_empty():
		return false
	_dialogue_active = true
	world.player.set_active(false)
	if hud != null:
		hud.set_explore_mode(false)
	_runner.call("start", dlg)
	return true

func _interact_npc(npc: Npc3D) -> void:
	if npc == null or not is_instance_valid(npc):
		return
	if npc.is_story() and npc.interact_point != "":
		if start_dialogue_point(npc.interact_point):
			return
	# 散人 NPC：计次 + 检查隐藏传闻（HiddenQuestDB）→ 否则按性格播问候语
	GameState.record_talk(npc.npc_id)
	var cur_reg := world.region_at_player()
	var ctx := {
		"talk_count": GameState.talk_count(npc.npc_id),
		"talk_total": GameState.total_talks(),
		"inventory": GameState.inventory,
		"reputation": GameState.reputation,
		"time_of_day": GameClock.time_of_day(),
		"weather": GameClock.weather,
		"region": str(cur_reg.get("id", npc.region_id)),
		"encounter_used": GameState.has_used_any_encounter(),
		"encounter_rarities_used": GameState.encounter_rarities_used,
		"flags": GameState.flags,
	}
	var hidden := HiddenQuestDB.pick(npc.identity_id, ctx)
	if not hidden.is_empty():
		var h_lines := HiddenQuestDB.lines(hidden)
		var h_flags := HiddenQuestDB.record_flags(hidden)
		for fk: String in h_flags:
			GameState.set_hidden_flag(fk)
		var text := " ".join(PackedStringArray(h_lines))
		hud.show_toast("【传闻】%s：「%s」" % [npc.display_name, text])
		GameState.save_game(_save_path)
		return
	var greet := npc.pick_greeting(GameState.talk_count(npc.npc_id) - 1)
	hud.show_toast("%s：「%s」" % [npc.display_name, greet])

func _interact_encounter(enc: EncounterNode3D) -> void:
	if enc == null or not is_instance_valid(enc) or enc.used:
		return
	var p := enc.payload()
	var enc_id := str(enc.encounter_data.get("id", "skirmish"))
	var reg_id := str(enc.encounter_data.get("_region", world.region_at_player().get("id", "village")))
	var kind := str(enc.encounter_data.get("kind", "event"))
	var rar := enc.rarity()
	enc.mark_used()
	EncounterDB.mark_used(enc_id, reg_id, GameClock.game_minutes)
	GameState.record_encounter(rar)
	GameState.advance_bounty("explore", 1)

	if kind == "combat":
		_pending_wild_payload = p.duplicate(true)
		var bid := "wild_" + enc_id
		if not preload("res://scripts/battle/battle_data.gd").has_battle(bid):
			bid = "wild_skirmish"
		_start_battle(bid)
		return

	var parts: Array[String] = []
	var cult := int(p.get("cultivation", 1))
	if cult > 0:
		var lv := GameState.add_cultivation(cult)
		parts.append("修为 +%d" % int(lv.get("gained", cult)))
		if int(lv.get("levels_gained", 0)) > 0:
			parts.append("突破至%s%d层！" % [str(lv.get("realm", "")), int(lv.get("level", GameState.level))])
	var item_id := str(p.get("item", ""))
	var item_cnt := int(p.get("item_count", 1))
	if item_id != "" and item_cnt > 0:
		GameState.gain_item(item_id, item_cnt)
		parts.append("%s ×%d" % [GameState.item_display_name(item_id), item_cnt])
	var gold_gain := int(p.get("gold", 0))
	if gold_gain > 0:
		GameState.add_gold(gold_gain)
		parts.append("银两 +%d" % gold_gain)
	var rep_gain := int(p.get("reputation", 0))
	if rep_gain != 0:
		GameState.add_reputation(rep_gain)
		parts.append("声望 %+d" % rep_gain)
	var hp_delta := int(p.get("hp_delta", 0))
	if hp_delta != 0:
		GameState.hp = clampi(GameState.hp + hp_delta, 1, GameState.effective_max_hp())
		GameState.changed.emit()
		parts.append("气血 %+d" % hp_delta)

	var suffix := "（%s）" % " · ".join(PackedStringArray(parts)) if not parts.is_empty() else ""
	hud.show_toast("【%s】%s%s" % [enc.title(), str(p.get("text", "")), suffix])
	GameState.save_game(_save_path)

func _on_attack_pressed() -> void:
	if _dialogue_active or _in_battle:
		return
	if hud.village.socket != null:
		hud.village.attack()
	else:
		world.player.trigger_attack_visual()

func _on_skill_triggered(skill_id: int) -> void:
	if hud.village.socket != null and skill_id != 0:
		hud.show_toast("联机中可用轻功与挥剑，单人技能已暂停")
		return
	if _dialogue_active or _in_battle:
		return
	match skill_id:
		0: # Q 踏风瞬步
			if not world.player.trigger_dash():
				hud.show_toast("轻功调息中…")
		1: # F 听风剑意：探察 28m 内最近奇遇或人物
			var near := world.find_nearest_interactable(SENSE_RANGE_M)
			if near == null:
				hud.show_toast("听风剑意：方圆数丈草木安静。")
			else:
				var diff_m := Vector2(
					near.global_position.x - world.player.global_position.x,
					near.global_position.z - world.player.global_position.z
				)
				var dist_m := diff_m.length()
				var dir_txt := _compass_label(diff_m)
				var label := (near as Npc3D).display_name if near is Npc3D else ((near as EncounterNode3D).title() if near is EncounterNode3D else "异动")
				hud.show_toast("听风剑意：%s方 %.0f 米处感应到【%s】" % [dir_txt, dist_m, label])
		2: # R 调息 / 草药煎药
			var craft := GameState.craft_potion_from_herbs()
			if bool(craft.get("ok", false)):
				hud.show_toast("以%s煎成回复药 ×1" % str(craft.get("cost", "草药")))
				GameState.save_game(_save_path)
			else:
				var med := GameState.meditate_heal()
				if bool(med.get("ok", false)):
					hud.show_toast("原地调息，气血 +%d（%d / %d）" % [int(med["heal"]), int(med["hp"]), int(med["max_hp"])])
				else:
					hud.show_toast(str(med.get("reason", "气息平稳")))
		3: # H 当场服药
			var heal := GameState.use_potion_explore()
			if bool(heal.get("ok", false)):
				hud.show_toast("服药回复 +%d 气血（%d / %d）" % [int(heal["heal"]), int(heal["hp"]), int(heal["max_hp"])])
				GameState.save_game(_save_path)
			else:
				hud.show_toast(str(heal.get("reason", "无法服药")))

func _compass_label(v: Vector2) -> String:
	var ns := "北" if v.y < -2.0 else ("南" if v.y > 2.0 else "")
	var ew := "东" if v.x > 2.0 else ("西" if v.x < -2.0 else "")
	var res := ew + ns
	return res if res != "" else "身旁"

func _on_dialogue_finished(_effects: Array, cancelled: bool, _reward_count: int) -> void:
	_dialogue_active = false
	if hud != null:
		hud.save_path_override = _save_path
		hud.settle_after_dialogue(cancelled)
	world.apply_state()
	if _pending_battle_id != "":
		var bid := _pending_battle_id
		_pending_battle_id = ""
		_start_battle(bid)
		return
	if hud != null:
		hud.set_explore_mode(true)
	world.player.set_active(true)

func _on_battle_requested(battle_id: String) -> void:
	_pending_battle_id = battle_id

func _start_battle(battle_id: String) -> void:
	_in_battle = true
	GameState.set_in_battle(true)
	world.player.set_active(false)
	if hud != null:
		hud.set_explore_mode(false)
	_battle_panel.start(battle_id)

func _on_battle_closed(battle_id: String, victory: bool) -> void:
	_in_battle = false
	if victory:
		if _battle_panel != null and _battle_panel.logic != null:
			GameState.hp = clampi(int(_battle_panel.logic.get("hp")), 1, GameState.effective_max_hp())
			GameState.potions = maxi(0, int(_battle_panel.logic.get("potions")))
		if battle_id.begins_with("wild_"):
			var cult := int(_pending_wild_payload.get("cultivation", 2))
			if cult > 0:
				GameState.add_cultivation(cult)
			GameState.add_gold(15)
			_pending_wild_payload.clear()
		GameState.advance_bounty("combat", 1)
		var leave_res := GameState.leave_battle(battle_id, true, _save_path)
		world.apply_state()
		hud.refresh()
		var ret_point := str(leave_res.get("return_point", "battle_return." + battle_id + "_victory"))
		if start_dialogue_point(ret_point):
			return
		hud.show_toast("胜负已分，继续江湖行。")
	else:
		_pending_wild_payload.clear()
		GameState.leave_battle(battle_id, false, _save_path)
		world.apply_state()
		hud.refresh()
	if hud != null:
		hud.set_explore_mode(true)
	world.player.set_active(true)

func _on_teleport_requested(pos_m: Vector2, region_name: String) -> void:
	world.player.teleport_meters(pos_m)
	if world.camera_rig != null:
		world.camera_rig.snap_to_target()
	_focus_acc = 1.0
	hud.show_toast("轻功御风：已抵达【%s】" % region_name)

func _on_cloud_save_loaded() -> void:
	world.apply_state()
	if world.camera_rig != null:
		world.camera_rig.snap_to_target()
	hud.refresh()
	hud.show_toast("已同步存档进度")

func _cycle_realm() -> void:
	if hud.village.socket != null:
		hud.show_toast("请先从「盟」离开青溪村")
		return
	_realm_idx = (_realm_idx + 1) % _realm_order.size()
	var label := world.switch_realm(_realm_order[_realm_idx])
	hud.show_toast("切换至：%s" % label)

func _on_realm_target_requested(target_id: String) -> void:
	if target_id in _realm_order:
		_realm_idx = _realm_order.find(target_id)
		var label := world.switch_realm(target_id)
		hud.show_toast("切换至：%s" % label)
