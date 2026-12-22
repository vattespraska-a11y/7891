class_name BattlePanel
extends Control
## 回合制武侠战斗界面：
## - 上方 3D 演武舞台 + 双方动态气血/内力条 + 敌方意图图标预警 + 浮动伤害大字
## - 下方水墨金框战报与招式栏（保留 _hud_panel/_log_label/_action_row/_result_row 布局契约）
## - 进战自动注入 GameState 局外成长属性，支持 1/2/3/4 快捷键与 Space/Enter 确认。

signal battle_closed(battle_id: String, victory: bool)
signal stats_changed(hp: int, qi: int, potions: int)

const BattleLogicScript := preload("res://scripts/battle/battle_logic.gd")
const BattleDataScript := preload("res://scripts/battle/battle_data.gd")
const Sfx := preload("res://scripts/audio/sfx_player.gd")
const ACTION_LABELS := {"attack": "攻击", "skill": "剑招", "guard": "守势", "potion": "服药"}
const ACTION_HINTS := {
	"attack": "[1] +5内",
	"skill": "[2] -10内 · 1.8×",
	"guard": "[3] 减伤50% · +8内",
	"potion": "[4] +%d血" % BattleDataScript.POTION_HEAL,
}
const ACTION_HINTS_MOBILE := {
	"attack": "+5内 · 破势",
	"skill": "-10内 · 1.8×",
	"guard": "减伤/振刀 +8内",
	"potion": "+%d气血" % BattleDataScript.POTION_HEAL,
}
const ACTION_ICONS := {
	"attack": "res://assets/icons/icon_attack_r4.png",
	"skill": "res://assets/icons/icon_sword_skill_r4.png",
	"guard": "res://assets/icons/icon_guard_r4.png",
	"potion": "res://assets/icons/icon_potion_r4.png",
}
const INTENT_ICONS := {
	"attack": "res://assets/icons/icon_enemy_attack_r4.png",
	"charge": "res://assets/icons/icon_enemy_charge_r4.png",
	"heavy": "res://assets/icons/icon_enemy_heavy_r4.png",
}

var logic: RefCounted
var battle_id := ""
var _title: Label
var _enemy_label: Label
var _player_label: Label
var _intent_label: Label
var _log_label: Label
var _action_row: HBoxContainer
var _result_row: HBoxContainer
var _buttons: Dictionary = {}
var _stage: BattleStage
var _stage_host: SubViewport
var _hud_panel: Panel
var _busy := false

# 顶部战斗状态栏与浮字层
var _top_bar: Control
var _p_hp_bar: Control
var _p_qi_bar: Control
var _p_hp_txt: Label
var _p_qi_txt: Label
var _p_ult_bar: Control
var _p_ult_txt: Label
var _e_name_txt: Label
var _e_hp_bar: Control
var _e_hp_txt: Label
var _e_posture_bar: Control
var _e_posture_txt: Label
var _special_btn: Button
var _special_action := ""
var _intent_badge: Panel
var _intent_icon: TextureRect
var _intent_badge_txt: Label
var _round_txt: Label
var _popup_layer: Control

# 分阶段血条显示快照（让扣血严格对齐出刀命中帧）
var _disp_p_hp := 100
var _disp_p_qi := 20
var _disp_e_hp := 100
var _pulse_t := 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = UiTheme.build_theme()
	visible = false
	_build()

func _process(delta: float) -> void:
	if not visible:
		return
	_pulse_t += delta
	if _intent_badge != null and logic != null and str(logic.call("enemy_next_action")) == "heavy":
		var glow := 0.85 + 0.15 * sin(_pulse_t * 8.0)
		_intent_badge.modulate = Color(1.15, glow, glow * 0.85, 1.0)
	elif _intent_badge != null:
		_intent_badge.modulate = Color.WHITE

func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.02, 0.03, 0.46)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var stage_box := SubViewportContainer.new()
	stage_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage_box.anchor_bottom = 0.62
	stage_box.offset_bottom = 0.0
	stage_box.stretch = true
	stage_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stage_box)

	_stage_host = SubViewport.new()
	_stage_host.size = Vector2i(1920, 670)
	_stage_host.transparent_bg = false
	_stage_host.disable_3d = true
	_stage_host.render_target_update_mode = SubViewport.UPDATE_DISABLED
	stage_box.add_child(_stage_host)

	_stage = BattleStage.new()
	_stage.name = "BattleStage"
	_stage_host.add_child(_stage)
	_stage.impact_happened.connect(_on_stage_impact)

	_build_top_hud()

	_popup_layer = Control.new()
	_popup_layer.name = "DamagePopups"
	_popup_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_popup_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_popup_layer)

	var panel := Panel.new()
	panel.name = "BattleHudPanel"
	panel.add_theme_stylebox_override("panel", UiTheme.panel_style(0.90))
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -680.0
	panel.offset_right = 680.0
	panel.offset_top = -430.0
	panel.offset_bottom = -24.0
	add_child(panel)
	_hud_panel = panel

	var margin := MarginContainer.new()
	margin.name = "BattleHudMargin"
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 44)
	margin.add_theme_constant_override("margin_right", 44)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 12)
	panel.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var box := VBoxContainer.new()
	box.name = "BattleHudBox"
	box.add_theme_constant_override("separation", 4)
	margin.add_child(box)

	_title = _label(box, 30, Color("#f4e6c8"))
	_enemy_label = _label(box, 22, Color("#e9b9a6"))
	_intent_label = _label(box, 24, Color("#f2cf78"))
	_player_label = _label(box, 22, Color("#cfe0f2"))
	_log_label = _label(box, 22, Color("#e6dccb"))
	_log_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_label.add_theme_constant_override("line_spacing", -2)
	_log_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_log_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_log_label.clip_text = true

	_action_row = HBoxContainer.new()
	_action_row.size_flags_vertical = Control.SIZE_SHRINK_END
	_action_row.add_theme_constant_override("separation", 20)
	_action_row.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(_action_row)
	for action: String in ["attack", "skill", "guard", "potion"]:
		var b := _action_button(_action_row, action)
		b.pressed.connect(_on_action.bind(action))
		_buttons[action] = b
	_special_btn = _button(_action_row, "[5] 处决")
	_special_btn.custom_minimum_size = Vector2(216.0, 74.0)
	_special_btn.add_theme_font_size_override("font_size", 26)
	_special_btn.add_theme_color_override("font_color", Color("#ffe78f"))
	_special_btn.visible = false
	_special_btn.pressed.connect(func() -> void:
		if _special_action != "":
			_on_action(_special_action))

	_result_row = HBoxContainer.new()
	_result_row.size_flags_vertical = Control.SIZE_SHRINK_END
	_result_row.add_theme_constant_override("separation", 32)
	_result_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_result_row.visible = false
	box.add_child(_result_row)
	_fit_log_min_height()

func _build_top_hud() -> void:
	_top_bar = Control.new()
	_top_bar.name = "BattleTopBar"
	_top_bar.anchor_left = 0.0
	_top_bar.anchor_right = 1.0
	_top_bar.anchor_top = 0.0
	_top_bar.anchor_bottom = 0.0
	_top_bar.offset_top = 24.0
	_top_bar.offset_bottom = 176.0
	_top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_top_bar)

	# 左侧：沈砚气血/内力/剑势牌
	var p_plate := Panel.new()
	p_plate.position = Vector2(44.0, 0.0)
	p_plate.size = Vector2(540.0, 148.0)
	p_plate.add_theme_stylebox_override("panel", UiTheme.panel_style(0.78, 14, 0.85))
	p_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_bar.add_child(p_plate)

	var p_name := Label.new()
	p_name.text = "沈 砚"
	p_name.position = Vector2(22.0, 10.0)
	p_name.add_theme_font_size_override("font_size", 30)
	p_name.add_theme_color_override("font_color", UiTheme.SHENYAN_COLOR)
	p_plate.add_child(p_name)

	_p_hp_txt = Label.new()
	_p_hp_txt.position = Vector2(180.0, 14.0)
	_p_hp_txt.size = Vector2(336.0, 32.0)
	_p_hp_txt.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_p_hp_txt.add_theme_font_size_override("font_size", 24)
	_p_hp_txt.add_theme_color_override("font_color", Color("#f2dfd4"))
	p_plate.add_child(_p_hp_txt)

	_p_hp_bar = Control.new()
	_p_hp_bar.set_script(load("res://scripts/ui/stat_bar.gd"))
	_p_hp_bar.position = Vector2(22.0, 50.0)
	_p_hp_bar.size = Vector2(494.0, 20.0)
	_p_hp_bar.set("fill_color", UiTheme.HP_COLOR)
	_p_hp_bar.set("display_value", false)
	p_plate.add_child(_p_hp_bar)

	_p_qi_txt = Label.new()
	_p_qi_txt.position = Vector2(22.0, 76.0)
	_p_qi_txt.size = Vector2(140.0, 26.0)
	_p_qi_txt.add_theme_font_size_override("font_size", 20)
	_p_qi_txt.add_theme_color_override("font_color", Color("#a9cce8"))
	p_plate.add_child(_p_qi_txt)

	_p_qi_bar = Control.new()
	_p_qi_bar.set_script(load("res://scripts/ui/stat_bar.gd"))
	_p_qi_bar.position = Vector2(160.0, 82.0)
	_p_qi_bar.size = Vector2(356.0, 14.0)
	_p_qi_bar.set("fill_color", UiTheme.QI_COLOR)
	_p_qi_bar.set("display_value", false)
	p_plate.add_child(_p_qi_bar)

	_p_ult_txt = Label.new()
	_p_ult_txt.position = Vector2(22.0, 108.0)
	_p_ult_txt.size = Vector2(140.0, 24.0)
	_p_ult_txt.add_theme_font_size_override("font_size", 19)
	_p_ult_txt.add_theme_color_override("font_color", Color("#8de2c8"))
	p_plate.add_child(_p_ult_txt)

	_p_ult_bar = Control.new()
	_p_ult_bar.set_script(load("res://scripts/ui/stat_bar.gd"))
	_p_ult_bar.position = Vector2(160.0, 114.0)
	_p_ult_bar.size = Vector2(356.0, 12.0)
	_p_ult_bar.set("fill_color", Color("#56bfa0"))
	_p_ult_bar.set("display_value", false)
	p_plate.add_child(_p_ult_bar)

	# 中央：回合 + 敌方意图预警徽章
	_intent_badge = Panel.new()
	_intent_badge.anchor_left = 0.5
	_intent_badge.anchor_right = 0.5
	_intent_badge.offset_left = -220.0
	_intent_badge.offset_right = 220.0
	_intent_badge.offset_top = 0.0
	_intent_badge.offset_bottom = 112.0
	_intent_badge.add_theme_stylebox_override("panel", UiTheme.panel_style(0.84, 16, 0.92))
	_intent_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_bar.add_child(_intent_badge)

	_round_txt = Label.new()
	_round_txt.position = Vector2(16.0, 8.0)
	_round_txt.size = Vector2(408.0, 30.0)
	_round_txt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_round_txt.add_theme_font_size_override("font_size", 22)
	_round_txt.add_theme_color_override("font_color", UiTheme.TEXT_DIM)
	_intent_badge.add_child(_round_txt)

	_intent_icon = TextureRect.new()
	_intent_icon.position = Vector2(26.0, 42.0)
	_intent_icon.size = Vector2(54.0, 54.0)
	_intent_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_intent_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_intent_badge.add_child(_intent_icon)

	_intent_badge_txt = Label.new()
	_intent_badge_txt.position = Vector2(92.0, 46.0)
	_intent_badge_txt.size = Vector2(330.0, 48.0)
	_intent_badge_txt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_intent_badge_txt.add_theme_font_size_override("font_size", 26)
	_intent_badge_txt.add_theme_color_override("font_color", Color("#f6d57a"))
	_intent_badge.add_child(_intent_badge_txt)

	# 右侧：敌方气血 + 架势破防牌
	var e_plate := Panel.new()
	e_plate.anchor_left = 1.0
	e_plate.anchor_right = 1.0
	e_plate.offset_left = -584.0
	e_plate.offset_right = -44.0
	e_plate.offset_top = 0.0
	e_plate.offset_bottom = 148.0
	e_plate.add_theme_stylebox_override("panel", UiTheme.panel_style(0.78, 14, 0.85))
	e_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_bar.add_child(e_plate)

	_e_name_txt = Label.new()
	_e_name_txt.position = Vector2(22.0, 10.0)
	_e_name_txt.size = Vector2(280.0, 36.0)
	_e_name_txt.add_theme_font_size_override("font_size", 30)
	_e_name_txt.add_theme_color_override("font_color", Color("#f0b59c"))
	e_plate.add_child(_e_name_txt)

	_e_hp_txt = Label.new()
	_e_hp_txt.position = Vector2(220.0, 14.0)
	_e_hp_txt.size = Vector2(296.0, 32.0)
	_e_hp_txt.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_e_hp_txt.add_theme_font_size_override("font_size", 24)
	_e_hp_txt.add_theme_color_override("font_color", Color("#f4d6c8"))
	e_plate.add_child(_e_hp_txt)

	_e_hp_bar = Control.new()
	_e_hp_bar.set_script(load("res://scripts/ui/stat_bar.gd"))
	_e_hp_bar.position = Vector2(22.0, 52.0)
	_e_hp_bar.size = Vector2(494.0, 22.0)
	_e_hp_bar.set("fill_color", Color("#c45448"))
	_e_hp_bar.set("display_value", false)
	e_plate.add_child(_e_hp_bar)

	_e_posture_txt = Label.new()
	_e_posture_txt.position = Vector2(22.0, 86.0)
	_e_posture_txt.size = Vector2(494.0, 24.0)
	_e_posture_txt.add_theme_font_size_override("font_size", 19)
	_e_posture_txt.add_theme_color_override("font_color", Color("#f4d684"))
	e_plate.add_child(_e_posture_txt)

	_e_posture_bar = Control.new()
	_e_posture_bar.set_script(load("res://scripts/ui/stat_bar.gd"))
	_e_posture_bar.position = Vector2(22.0, 114.0)
	_e_posture_bar.size = Vector2(494.0, 12.0)
	_e_posture_bar.set("fill_color", Color("#e2b752"))
	_e_posture_bar.set("display_value", false)
	e_plate.add_child(_e_posture_bar)

func _fit_log_min_height() -> void:
	if _log_label == null:
		return
	var font: Font = _log_label.get_theme_font("font")
	var fsize := _log_label.get_theme_font_size("font_size")
	var line := 22.0
	if font != null:
		line = float(font.get_height(fsize))
	_log_label.custom_minimum_size = Vector2(0.0, line * 4.0 + 2.0)

func _label(parent: Control, size: int, color: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	parent.add_child(l)
	return l

func _action_button(parent: Control, action: String) -> Button:
	var b := Button.new()
	b.text = ""
	b.custom_minimum_size = Vector2(272.0, 74.0)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_stylebox_override("normal", UiTheme.button_style(0.84, 0.85))
	b.add_theme_stylebox_override("hover", UiTheme.button_style(0.94, 1.0))
	b.add_theme_stylebox_override("pressed", UiTheme.button_style(0.98, 1.0))
	b.add_theme_stylebox_override("disabled", UiTheme.button_style(0.38, 0.28))

	var hb := HBoxContainer.new()
	hb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hb.offset_left = 14.0
	hb.offset_right = -14.0
	hb.offset_top = 6.0
	hb.offset_bottom = -6.0
	hb.add_theme_constant_override("separation", 10)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(hb)

	var icon_path := str(ACTION_ICONS.get(action, ""))
	if icon_path != "" and ResourceLoader.exists(icon_path):
		var icon := TextureRect.new()
		icon.texture = load(icon_path)
		icon.custom_minimum_size = Vector2(46.0, 46.0)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(icon)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 0)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(vb)

	var title := Label.new()
	title.text = str(ACTION_LABELS.get(action, action))
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", UiTheme.TEXT)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(title)

	var sub := Label.new()
	sub.name = "HintSub"
	sub.text = str(ACTION_HINTS.get(action, ""))
	sub.add_theme_font_size_override("font_size", 17)
	sub.add_theme_color_override("font_color", Color("#c8b68e"))
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(sub)

	parent.add_child(b)
	return b

func _button(parent: Control, text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(210.0, 68.0)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 36)
	b.add_theme_stylebox_override("normal", UiTheme.button_style(0.84, 0.88))
	parent.add_child(b)
	return b

func is_active() -> bool:
	return visible

func start(id: String) -> void:
	battle_id = id if BattleDataScript.has_battle(id) else "wild_skirmish"
	logic = BattleLogicScript.new(GameState.hp, GameState.potions)
	logic.call("setup_stats", GameState.battle_stats(), GameState.hp)
	logic.set("wuxia_depth", true)
	logic.set("martial_style", GameState.martial_style)
	logic.call("set_battle_id", battle_id)
	visible = true
	_busy = false
	Sfx.set_bgm_combat(true)
	if _stage_host != null:
		_stage_host.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	if _stage != null:
		_stage.setup(battle_id)
	_show_result_buttons([])
	_sync_display_stats()
	_refresh()

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if not ke.pressed or ke.echo:
			return
		if not _busy and _action_row.visible:
			match ke.physical_keycode:
				KEY_1:
					get_viewport().set_input_as_handled()
					_on_action("attack")
				KEY_2:
					get_viewport().set_input_as_handled()
					_on_action("skill")
				KEY_3:
					get_viewport().set_input_as_handled()
					_on_action("guard")
				KEY_4:
					get_viewport().set_input_as_handled()
					_on_action("potion")
				KEY_5, KEY_R:
					if _special_action != "" and _special_btn != null and _special_btn.visible:
						get_viewport().set_input_as_handled()
						_on_action(_special_action)
		elif not _busy and _result_row.visible:
			if ke.physical_keycode in [KEY_SPACE, KEY_ENTER, KEY_E]:
				var first := _result_row.get_child(0) as Button if _result_row.get_child_count() > 0 else null
				if first != null:
					get_viewport().set_input_as_handled()
					first.pressed.emit()

func _on_action(action: String) -> void:
	await resolve_action(action)

func resolve_action(action: String) -> void:
	if _busy or logic == null or logic.call("is_over"):
		return
	# 实战出手时启用永劫式架势破防/振刀弹反/剑势绝技（不影响直接调用 take_turn 的单测）。
	logic.set("wuxia_depth", true)
	logic.set("martial_style", GameState.martial_style)
	var prev_e_hp := int(logic.get("enemy_hp"))
	var prev_p_hp := int(logic.get("hp"))
	var prev_p_qi := int(logic.get("qi"))
	var res: Dictionary = logic.call("take_turn", action)
	if not res.get("ok", false):
		_log_label.text = str(res.get("reason", ""))
		Sfx.play(self, "ui_click", -8.0, 0.7)
		return
	_busy = true
	_set_actions_enabled(false)
	# 动作开始前先保持扣血前快照；真正扣血在 _on_stage_impact 命中瞬间触发！
	_disp_e_hp = prev_e_hp
	_disp_p_hp = prev_p_hp
	_disp_p_qi = clampi(prev_p_qi + int(res.get("qi_gain", 0)), 0, int(BattleDataScript.PLAYER_MAX_QI))
	_update_top_bars()
	if _stage != null:
		await _stage.play_turn(res)
	_sync_display_stats()
	_refresh()
	if logic.get("won"):
		_show_result_buttons([["收剑", _close.bind(true)]])
	elif logic.get("lost"):
		_show_result_buttons([["再战", _retry], ["撤退", _retreat]])
	_busy = false
	if not logic.call("is_over"):
		_set_actions_enabled(true)

func _on_stage_impact(target: String, amount: int, kind: String) -> void:
	if logic == null:
		return
	var vp := get_viewport_rect().size
	if target == "enemy":
		if kind == "charge":
			_spawn_popup(Vector2(vp.x * 0.68, vp.y * 0.28), "蓄力！", Color("#ff7b54"), 42)
			return
		if kind == "break":
			_spawn_popup(Vector2(vp.x * 0.68, vp.y * 0.22), "架势破防！可【处决】", Color("#ffe066"), 44)
			return
		if kind == "stunned":
			_spawn_popup(Vector2(vp.x * 0.68, vp.y * 0.28), "破防失衡！", Color("#f2d06b"), 40)
			return
		if kind == "parried":
			_disp_e_hp = int(logic.get("enemy_hp"))
			_update_top_bars()
			_spawn_popup(Vector2(vp.x * 0.50, vp.y * 0.24), "金铁振刀！反伤 -%d" % amount, Color("#ffe373"), 50)
			return
		_disp_e_hp = int(logic.get("enemy_hp"))
		_update_top_bars()
		var col := Color("#ffe066") if kind == "execute" else (Color("#7ee8ff") if (kind == "skill" or kind == "ultimate") else Color("#fff0c8"))
		var prefix := "处决 -" if kind == "execute" else ("绝技 -" if kind == "ultimate" else ("剑招 -" if kind == "skill" else "-"))
		_spawn_popup(Vector2(vp.x * 0.67, vp.y * 0.30), "%s%d" % [prefix, amount], col, 58 if (kind == "execute" or kind == "ultimate") else (52 if kind == "skill" else 44))
	else:
		if kind == "guard_stance":
			_spawn_popup(Vector2(vp.x * 0.33, vp.y * 0.30), "守势 +%d内" % amount, Color("#f4d67a"), 36)
			return
		if kind == "heal":
			_disp_p_hp = mini(int(logic.get("player_max_hp")), _disp_p_hp + amount)
			_update_top_bars()
			_spawn_popup(Vector2(vp.x * 0.33, vp.y * 0.28), "+%d 气血" % amount, Color("#6ee89e"), 44)
			return
		_disp_p_hp = int(logic.get("hp"))
		_update_top_bars()
		var txt := "格挡 -%d" % amount if kind == "guarded" else ("重击 -%d" % amount if kind == "heavy" else "-%d" % amount)
		var col := Color("#f0d378") if kind == "guarded" else (Color("#ff5244") if kind == "heavy" else Color("#ffb090"))
		_spawn_popup(Vector2(vp.x * 0.33, vp.y * 0.30), txt, col, 52 if kind == "heavy" else 42)

func _spawn_popup(pos: Vector2, text: String, color: Color, fsize: int) -> void:
	if _popup_layer == null:
		return
	var lbl := Label.new()
	lbl.text = text
	lbl.position = pos - Vector2(140.0, 30.0)
	lbl.size = Vector2(280.0, 64.0)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", fsize)
	lbl.add_theme_color_override("font_color", color)
	lbl.add_theme_constant_override("outline_size", 8)
	lbl.add_theme_color_override("font_outline_color", Color(0.03, 0.02, 0.02, 0.92))
	lbl.scale = Vector2(0.6, 0.6)
	lbl.pivot_offset = Vector2(140.0, 32.0)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_popup_layer.add_child(lbl)
	var tw := lbl.create_tween()
	tw.set_parallel(true)
	tw.tween_property(lbl, "scale", Vector2(1.12, 1.12), 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "position:y", lbl.position.y - 78.0, 0.85).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.42).set_delay(0.45)
	tw.chain().tween_callback(lbl.queue_free)

func _sync_display_stats() -> void:
	if logic == null:
		return
	_disp_p_hp = int(logic.get("hp"))
	_disp_p_qi = int(logic.get("qi"))
	_disp_e_hp = int(logic.get("enemy_hp"))
	_update_top_bars()

func _update_top_bars() -> void:
	if logic == null:
		return
	var p_max := int(logic.get("player_max_hp"))
	var e_max := int(logic.get("enemy_max_hp"))
	if _p_hp_bar != null:
		_p_hp_bar.call("set_stat", float(_disp_p_hp), float(p_max))
	if _p_hp_txt != null:
		_p_hp_txt.text = "气血 %d / %d" % [_disp_p_hp, p_max]
	if _p_qi_bar != null:
		_p_qi_bar.call("set_stat", float(_disp_p_qi), float(BattleDataScript.PLAYER_MAX_QI))
	if _p_qi_txt != null:
		_p_qi_txt.text = "内力 %d / %d" % [_disp_p_qi, int(BattleDataScript.PLAYER_MAX_QI)]
	if _e_name_txt != null:
		_e_name_txt.text = str(logic.get("enemy_name"))
	if _e_hp_bar != null:
		_e_hp_bar.call("set_stat", float(_disp_e_hp), float(e_max))
	if _e_hp_txt != null:
		_e_hp_txt.text = "%d / %d" % [_disp_e_hp, e_max]
	if _e_posture_bar != null:
		var pos_v := int(logic.get("enemy_posture"))
		var broken := bool(logic.get("enemy_broken"))
		_e_posture_bar.call("set_stat", float(pos_v), 100.0)
		_e_posture_bar.set("fill_color", Color("#ff7648") if broken else Color("#e2b752"))
		if _e_posture_txt != null:
			_e_posture_txt.text = "架势破防！按 [5] 施展处决" if broken else "敌方架势 %d / 100（守势克重击可振刀）" % pos_v
	if _p_ult_bar != null:
		var g := int(logic.get("sword_gauge"))
		_p_ult_bar.call("set_stat", float(g), 100.0)
		_p_ult_bar.set("fill_color", Color("#6df0c8") if g >= 100 else Color("#4ea88e"))
		if _p_ult_txt != null:
			var ult_name := str(GameState.style_info().get("ult_name", "听雨剑气"))
			_p_ult_txt.text = "绝技就绪" if g >= 100 else "剑势 %d%%" % g
			_p_ult_txt.tooltip_text = ult_name

func _set_actions_enabled(enabled: bool) -> void:
	for action: String in _buttons:
		(_buttons[action] as Button).disabled = not enabled
	if _special_btn != null:
		_special_btn.disabled = not enabled

func _retry() -> void:
	Sfx.play(self, "ui_open", -6.0)
	logic.call("restart_from_snapshot")
	if _stage != null:
		_stage.setup(battle_id)
	_show_result_buttons([])
	_sync_display_stats()
	_refresh()

func _retreat() -> void:
	Sfx.play(self, "ui_click", -6.0)
	logic.call("restore_snapshot")
	_close(false)

func remaining_resources() -> Dictionary:
	if logic == null:
		return {}
	return {"hp": int(logic.get("hp")), "potions": int(logic.get("potions"))}

func close_and_release(victory: bool) -> void:
	Sfx.set_bgm_combat(false)
	if _stage != null:
		_stage.clear_fighters()
	if _stage_host != null:
		_stage_host.render_target_update_mode = SubViewport.UPDATE_DISABLED
	visible = false
	battle_closed.emit(battle_id, victory)

func _close(victory: bool) -> void:
	close_and_release(victory)

func _show_result_buttons(items: Array) -> void:
	for c: Node in _result_row.get_children():
		c.queue_free()
	for item: Array in items:
		var b := _button(_result_row, str(item[0]))
		b.pressed.connect(item[1])
	_action_row.visible = items.is_empty()
	_result_row.visible = not items.is_empty()

func _refresh() -> void:
	var l := logic
	if l == null:
		return
	_disp_p_hp = int(l.get("hp"))
	_disp_p_qi = int(l.get("qi"))
	_disp_e_hp = int(l.get("enemy_hp"))
	_update_top_bars()
	_title.text = "交手 · %s" % str(l.get("enemy_name"))
	_enemy_label.text = "%s　气血 %d / %d" % [str(l.get("enemy_name")), int(l.get("enemy_hp")), int(l.get("enemy_max_hp"))]
	var next := str(l.call("enemy_next_action"))
	if _round_txt != null:
		_round_txt.text = "第 %d 合" % (int(l.get("round_no")) + 1)
	if next == "":
		_intent_label.text = "胜负已分" if l.call("is_over") else ""
		if _intent_badge_txt != null:
			_intent_badge_txt.text = "胜负已分" if l.call("is_over") else ""
	else:
		var label_str := str(BattleLogicScript.enemy_action_label(next))
		if next == "heavy":
			_intent_label.text = "⚠ 敌方蓄力完毕·下回【%s】！建议【守势】格挡" % label_str
			_intent_label.add_theme_color_override("font_color", Color("#ff8a6b"))
		elif next == "charge":
			_intent_label.text = "敌方下一手：%s（蓄势无伤，可趁机出招）" % label_str
			_intent_label.add_theme_color_override("font_color", Color("#f2cf78"))
		else:
			_intent_label.text = "敌方下一手：" + label_str
			_intent_label.add_theme_color_override("font_color", Color("#f0cf7a"))
		if _intent_badge_txt != null:
			_intent_badge_txt.text = "⚠ 下回重击·宜守" if next == "heavy" else ("下回蓄力·宜攻" if next == "charge" else "下回：普攻")
			_intent_badge_txt.add_theme_color_override("font_color", Color("#ff8a6b") if next == "heavy" else Color("#f6d57a"))
		var ipath := str(INTENT_ICONS.get(next, ""))
		if _intent_icon != null and ipath != "" and ResourceLoader.exists(ipath):
			_intent_icon.texture = load(ipath)
	_player_label.text = "沈砚　气血 %d / %d　内力 %d　药 × %d　攻 %d / 防 %d" % [
		int(l.get("hp")), int(l.get("player_max_hp")), int(l.get("qi")),
		int(l.get("potions")), int(l.get("player_attack")), int(l.get("player_defense"))
	]
	stats_changed.emit(int(l.get("hp")), int(l.get("qi")), int(l.get("potions")))
	var lines: Array = l.get("log_lines")
	if lines.is_empty():
		var intro := str(l.get("intro_log"))
		_log_label.text = intro if intro != "" else "拔剑对峙，静候先机。（快捷键 1 攻 / 2 剑 / 3 守 / 4 药）"
	else:
		var tail := lines.slice(maxi(0, lines.size() - 4))
		_log_label.text = "\n".join(PackedStringArray(tail))
	var avail: Dictionary = l.call("available_actions")
	var is_mobile := GameState.is_mobile_ui()
	for action: String in _buttons:
		var btn := _buttons[action] as Button
		btn.disabled = not avail.get(action, false)
		var sub := btn.find_child("HintSub", true, false) as Label
		if sub != null:
			sub.text = str(ACTION_HINTS_MOBILE.get(action, "")) if is_mobile else str(ACTION_HINTS.get(action, ""))
		# 敌方重击预警时高亮守势键，给玩家清晰直觉提示
		if action == "guard" and next == "heavy" and not btn.disabled:
			btn.add_theme_stylebox_override("normal", UiTheme.button_style(0.92, 1.0))
		else:
			btn.add_theme_stylebox_override("normal", UiTheme.button_style(0.84, 0.85))
	if _special_btn != null:
		var broken := bool(l.get("enemy_broken"))
		var gauge := int(l.get("sword_gauge"))
		if broken and not l.call("is_over"):
			_special_action = "execute"
			_special_btn.text = "处决·斩" if is_mobile else "[5] 处决·斩"
			_special_btn.visible = true
			_special_btn.disabled = false
		elif gauge >= 100 and not l.call("is_over"):
			_special_action = "ultimate"
			var uname := str(GameState.style_info().get("ult_name", "剑气"))
			_special_btn.text = uname if is_mobile else ("[5] " + uname)
			_special_btn.visible = true
			_special_btn.disabled = false
		else:
			_special_action = ""
			_special_btn.visible = false
