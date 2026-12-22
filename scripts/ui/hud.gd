class_name GameHUD
extends CanvasLayer
## Landscape HUD: status, quest tracker, dynamic joystick, action key,
## dialogue layer, battle layer and the three menu overlays.

signal action_pressed
signal attack_pressed
signal modal_changed(open: bool)
signal skill_triggered(slot: int)
signal teleport_requested(world_pos: Vector2, region_name: String)
signal cloud_save_loaded
signal scene_switch_requested
signal scene_target_requested(scene_id: String)

const Sfx := preload("res://scripts/audio/sfx_player.gd")
const BTN := 132.0
const MAIN_BTN := 192.0

var safe_area: Control
var status_panel: Panel
var menu_hbox: HBoxContainer
var quest_panel: Panel
var quest_label: Label
var joystick: Control
var action_button: Button
var attack_button: Button
var skill_cluster: Control
var dialogue_panel: DialoguePanel
var toast: Label
var overlay_root: Control
var map_view: Control

var player_ref: Node
var world_ref: Node

var _theme: Theme
var _explore_mode := true
var _interaction_prompt := "交谈"
var _modal := false
var _quest_collapsed := false
var _hp_bar: Control
var _qi_bar: Control
var _hp_caption: Label
var _qi_caption: Label
var _potion_label: Label
var _cult_label: Label
var _location_label: Label
var _avatar: TextureRect
var _toast_tween: Tween
var _inventory_panel: Panel
var _shop_panel: Panel
var _shop_gold_label: Label
var _shop_bounty_label: Label
var _shop_bounty_btn: Button
var _shop_rows: Array[Dictionary] = []
var _style_buttons: Dictionary = {}
var _mute_btn: Button
var _mode_btn: Button
var _fullscreen_btn: Button
var _skill_tag_labels: Array[Label] = []
var _map_panel: Panel
var _menu_panel: Panel
var village_panel: Panel
var village_form: VillagePanel
var village: VillageSession
var _cloud_panel: Panel
var _cloud_status_label: Label
var _cloud_id_edit: LineEdit
var _cloud_slot_rows: Array[Dictionary] = []
var _skill_buttons: Array[Button] = []
var _scene_switch_btn: Button
var _donghai_switch_btn: Button
var _save_toast := ""
var _loc_acc := 0.0
## DQ-05: reward texts wait here until the post-dialogue save succeeds.
var _reward_cache: Array[String] = []

func _ready() -> void:
	layer = 10
	_theme = UiTheme.build_theme()
	_build()
	GameState.changed.connect(refresh)
	GameState.reward_granted.connect(_on_reward_granted)
	CloudSave.list_completed.connect(_on_cloud_list_completed)
	CloudSave.upload_completed.connect(_on_cloud_upload_completed)
	CloudSave.download_completed.connect(_on_cloud_download_completed)
	CloudSave.delete_completed.connect(_on_cloud_delete_completed)
	refresh()

func _process(delta: float) -> void:
	if not _explore_mode:
		return
	_loc_acc += delta
	if _loc_acc >= 0.5:
		_loc_acc = 0.0
		_refresh_location()

func _unhandled_input(event: InputEvent) -> void:
	if _modal and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close_overlay()
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and ke.physical_keycode == KEY_F11 and not OS.has_feature("mobile"):
			get_viewport().set_input_as_handled()
			_toggle_fullscreen()

# ------------------------------------------------------------------ build

func _build() -> void:
	safe_area = Control.new()
	safe_area.name = "SafeArea"
	safe_area.set_script(load("res://scripts/ui/safe_area.gd"))
	add_child(safe_area)
	safe_area.theme = _theme

	_build_status()
	_build_quest_tracker()
	_build_menu_bar()
	_build_joystick()
	_build_action_button()
	_build_skill_cluster()
	_build_toast()
	_build_overlays()

	dialogue_panel = DialoguePanel.new()
	dialogue_panel.name = "DialogueLayer"
	safe_area.add_child(dialogue_panel)

func _build_status() -> void:
	status_panel = Panel.new()
	status_panel.name = "StatusPanel"
	status_panel.offset_left = 0.0
	status_panel.offset_top = 0.0
	status_panel.offset_right = 480.0
	status_panel.offset_bottom = 134.0
	status_panel.add_theme_stylebox_override("panel", UiTheme.panel_style(0.66, 10, 0.56))
	status_panel.add_to_group("hud_persistent")
	safe_area.add_child(status_panel)

	var frame := Panel.new()
	frame.position = Vector2(14.0, 25.0)
	frame.size = Vector2(84.0, 84.0)
	frame.add_theme_stylebox_override("panel", UiTheme.button_style(0.55, 0.65))
	status_panel.add_child(frame)

	_avatar = TextureRect.new()
	_avatar.position = Vector2(3.0, 3.0)
	_avatar.size = Vector2(78.0, 78.0)
	_avatar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_avatar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_avatar.clip_contents = true
	var portrait_path := ""
	for candidate: String in [
		"res://assets/portraits/shenyan_portrait.png",
		"res://assets/portraits/unknown_portrait.png",
	]:
		if ResourceLoader.exists(candidate):
			portrait_path = candidate
			break
	if portrait_path != "":
		var atlas := AtlasTexture.new()
		atlas.atlas = load(portrait_path)
		atlas.region = Rect2(90.0, 40.0, 480.0, 480.0)
		_avatar.texture = atlas
	frame.add_child(_avatar)

	var name_label := Label.new()
	name_label.text = "沈 砚"
	name_label.position = Vector2(112.0, 14.0)
	name_label.size = Vector2(108.0, 30.0)
	name_label.add_theme_font_size_override("font_size", 22)
	name_label.add_theme_color_override("font_color", Color("#ecebe6"))
	status_panel.add_child(name_label)

	_location_label = Label.new()
	_location_label.text = "村口 · 辰时 晴"
	_location_label.position = Vector2(224.0, 18.0)
	_location_label.size = Vector2(240.0, 24.0)
	_location_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_location_label.add_theme_font_size_override("font_size", 16)
	_location_label.add_theme_color_override("font_color", UiTheme.GOLD_BRIGHT)
	_location_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_panel.add_child(_location_label)

	var divider := ColorRect.new()
	divider.color = Color(UiTheme.GOLD.r, UiTheme.GOLD.g, UiTheme.GOLD.b, 0.42)
	divider.position = Vector2(112.0, 46.0)
	divider.size = Vector2(352.0, 1.0)
	status_panel.add_child(divider)

	_hp_caption = _small_label("气血 100 / 100", Vector2(112.0, 52.0), UiTheme.TEXT_DIM)
	status_panel.add_child(_hp_caption)
	_hp_bar = Control.new()
	_hp_bar.set_script(load("res://scripts/ui/stat_bar.gd"))
	_hp_bar.position = Vector2(112.0, 74.0)
	_hp_bar.size = Vector2(218.0, 8.0)
	_hp_bar.set("fill_color", UiTheme.HP_COLOR)
	_hp_bar.set("display_value", false)
	status_panel.add_child(_hp_bar)

	_qi_caption = _small_label("内力 20 / 30", Vector2(112.0, 88.0), UiTheme.TEXT_DIM)
	status_panel.add_child(_qi_caption)
	_qi_bar = Control.new()
	_qi_bar.set_script(load("res://scripts/ui/stat_bar.gd"))
	_qi_bar.position = Vector2(112.0, 110.0)
	_qi_bar.size = Vector2(218.0, 6.0)
	_qi_bar.set("fill_color", UiTheme.QI_COLOR)
	_qi_bar.set("display_value", false)
	status_panel.add_child(_qi_bar)

	_potion_label = _small_label("药 × 2", Vector2(344.0, 52.0), UiTheme.TEXT_DIM)
	_potion_label.size = Vector2(122.0, 24.0)
	_potion_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status_panel.add_child(_potion_label)

	_cult_label = _small_label("引气 1层 · 0两", Vector2(344.0, 82.0), Color("#c9b98e"))
	_cult_label.size = Vector2(122.0, 24.0)
	_cult_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_cult_label.clip_text = true
	status_panel.add_child(_cult_label)

func _small_label(text: String, pos: Vector2, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.position = pos
	label.add_theme_font_size_override("font_size", 15)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

func _build_quest_tracker() -> void:
	quest_panel = Panel.new()
	quest_panel.name = "QuestTracker"
	quest_panel.offset_left = 0.0
	quest_panel.offset_top = 144.0
	quest_panel.offset_right = 320.0
	quest_panel.offset_bottom = 276.0
	quest_panel.add_to_group("hud_persistent")
	quest_panel.add_theme_stylebox_override("panel", UiTheme.empty_style())
	quest_panel.visible = true
	safe_area.add_child(quest_panel)
	quest_panel.gui_input.connect(_on_quest_gui_input)

	var card := Panel.new()
	card.name = "QuestCard"
	card.position = Vector2.ZERO
	card.size = Vector2(306.0, 66.0)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_theme_stylebox_override("panel", UiTheme.panel_style(0.64, 10, 0.52))
	quest_panel.add_child(card)

	var stripe := ColorRect.new()
	stripe.color = Color(UiTheme.GOLD_BRIGHT.r, UiTheme.GOLD_BRIGHT.g, UiTheme.GOLD_BRIGHT.b, 0.85)
	stripe.position = Vector2(12.0, 14.0)
	stripe.size = Vector2(3.0, 38.0)
	stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(stripe)

	quest_label = Label.new()
	quest_label.position = Vector2(24.0, 8.0)
	quest_label.size = Vector2(270.0, 50.0)
	quest_label.add_theme_font_size_override("font_size", 16)
	quest_label.add_theme_color_override("font_color", Color(0.95, 0.91, 0.82, 0.96))
	quest_label.add_theme_constant_override("line_spacing", 3)
	quest_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	quest_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	quest_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(quest_label)

func _build_menu_bar() -> void:
	menu_hbox = HBoxContainer.new()
	menu_hbox.name = "MenuBar"
	menu_hbox.anchor_left = 1.0
	menu_hbox.anchor_right = 1.0
	menu_hbox.offset_left = -(BTN * 7.0 + 24.0)
	menu_hbox.offset_right = 0.0
	menu_hbox.offset_top = 0.0
	menu_hbox.offset_bottom = BTN
	menu_hbox.add_theme_constant_override("separation", 4)
	menu_hbox.add_to_group("hud_persistent")
	safe_area.add_child(menu_hbox)
	var buttons: Array[String] = ["行", "图", "存", "菜", "盟", "季", "镜"]
	var tooltips: Array[String] = ["行囊", "地图", "存档", "菜单", "结盟 · 多人联机", "四季预览 · 再点切换", "俯视与越肩 · V"]
	for i in buttons.size():
		var b := _menu_button(buttons[i])
		b.tooltip_text = tooltips[i]
		menu_hbox.add_child(b)
		b.pressed.connect(_on_menu_button.bind(i))

func _menu_button(glyph: String) -> Button:
	var b := _icon_tile_button("", glyph, BTN, 58.0, 22)
	b.name = "Menu" + glyph
	return b

## 132px touch target with only a small ink disc painted inside. Supplying a
## texture draws a clean icon; otherwise the glyph is rendered proportionally.
func _icon_tile_button(icon_path: String, glyph: String, hot: float = BTN,
		tile: float = 56.0, glyph_size: int = 20) -> Button:
	var b := Button.new()
	b.text = ""
	b.custom_minimum_size = Vector2(hot, hot)
	b.focus_mode = Control.FOCUS_NONE
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		b.add_theme_stylebox_override(state, UiTheme.empty_style())
	var tile_panel := Panel.new()
	tile_panel.name = "Tile"
	tile_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile_panel.position = Vector2((hot - tile) * 0.5, (hot - tile) * 0.5)
	tile_panel.size = Vector2(tile, tile)
	tile_panel.add_theme_stylebox_override("panel", UiTheme.icon_tile_style(tile * 0.5, 0.60, 0.62))
	b.add_child(tile_panel)
	if icon_path != "" and ResourceLoader.exists(icon_path):
		var icon := TextureRect.new()
		icon.texture = load(icon_path)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var icon_sz := clampf(tile * 0.68, 28.0, 72.0)
		icon.position = Vector2((tile - icon_sz) * 0.5, (tile - icon_sz) * 0.5)
		icon.size = Vector2(icon_sz, icon_sz)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile_panel.add_child(icon)
	else:
		var label := Label.new()
		label.text = glyph
		label.position = Vector2.ZERO
		label.size = Vector2(tile, tile)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", glyph_size)
		label.add_theme_color_override("font_color", UiTheme.TEXT)
		label.add_theme_constant_override("outline_size", 2)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile_panel.add_child(label)
	b.mouse_entered.connect(func() -> void: tile_panel.modulate = Color(1.18, 1.12, 1.0, 1.0))
	b.mouse_exited.connect(func() -> void: tile_panel.modulate = Color.WHITE)
	return b

func _build_skill_cluster() -> void:
	skill_cluster = Control.new()
	skill_cluster.name = "ActionCluster"
	skill_cluster.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	skill_cluster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	safe_area.add_child(skill_cluster)
	# Compact low corner arc leaving central play space unobstructed.
	var skills := [
		{"icon": "res://assets/icons/icon_attack_r4.png", "glyph": "风", "tag": "Q/Shift 轻功", "tip": "踏风瞬步 [Q/Shift]", "right": 172.0, "bottom": 20.0},
		{"icon": "res://assets/icons/icon_sword_skill_r4.png", "glyph": "意", "tag": "F 剑意", "tip": "听风剑意 [F]：探察附近人物与奇遇", "right": 188.0, "bottom": 158.0},
		{"icon": "res://assets/icons/icon_guard_r4.png", "glyph": "息", "tag": "R 调息", "tip": "调息/煎药 [R]：草药炼药或回血", "right": 204.0, "bottom": 296.0},
		{"icon": "res://assets/icons/icon_potion_r4.png", "glyph": "药", "tag": "H 服药", "tip": "当场服药 [H]：回复 35 气血", "right": 220.0, "bottom": 434.0},
	]
	for idx in skills.size():
		var spec: Dictionary = skills[idx]
		var b := _icon_tile_button(str(spec["icon"]), str(spec["glyph"]), BTN, 88.0, 26)
		b.anchor_left = 1.0
		b.anchor_right = 1.0
		b.anchor_top = 1.0
		b.anchor_bottom = 1.0
		b.offset_left = -(float(spec["right"]) + BTN)
		b.offset_right = -float(spec["right"])
		b.offset_top = -(float(spec["bottom"]) + BTN)
		b.offset_bottom = -float(spec["bottom"])
		b.tooltip_text = str(spec["tip"])
		b.disabled = false
		b.pressed.connect(func() -> void: skill_triggered.emit(idx))
		var tag := Label.new()
		tag.text = str(spec["tag"])
		tag.position = Vector2(6.0, BTN - 22.0)
		tag.size = Vector2(BTN - 12.0, 22.0)
		tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tag.add_theme_font_size_override("font_size", 16)
		tag.add_theme_color_override("font_color", Color("#f6e4ba"))
		tag.add_theme_constant_override("outline_size", 3)
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(tag)
		_skill_tag_labels.append(tag)
		b.add_to_group("hud_persistent")
		skill_cluster.add_child(b)
		_skill_buttons.append(b)

func set_skills_enabled(enabled: bool) -> void:
	for b in _skill_buttons:
		b.disabled = not enabled

func _build_joystick() -> void:
	joystick = Control.new()
	joystick.name = "JoystickArea"
	joystick.set_script(load("res://scripts/ui/virtual_joystick.gd"))
	joystick.anchor_left = 0.0
	joystick.anchor_right = 0.4
	joystick.anchor_top = 0.45
	joystick.anchor_bottom = 1.0
	joystick.offset_left = 0.0
	joystick.offset_top = 0.0
	joystick.offset_right = 0.0
	joystick.offset_bottom = 0.0
	safe_area.add_child(joystick)

func _build_action_button() -> void:
	attack_button = Button.new()
	attack_button.name = "AttackButton"
	attack_button.text = "挥剑"
	attack_button.tooltip_text = "攻击 [J/Space]"
	attack_button.anchor_left = 1.0
	attack_button.anchor_right = 1.0
	attack_button.anchor_top = 1.0
	attack_button.anchor_bottom = 1.0
	attack_button.offset_left = -(136.0 + 28.0)
	attack_button.offset_right = -28.0
	attack_button.offset_top = -(136.0 + 24.0)
	attack_button.offset_bottom = -24.0
	attack_button.add_theme_font_size_override("font_size", 17)
	attack_button.add_theme_constant_override("outline_size", 3)
	for state: String in ["normal", "hover", "pressed", "disabled", "focus"]:
		attack_button.add_theme_stylebox_override(state, UiTheme.empty_style())
	attack_button.add_theme_color_override("font_color", Color("#f6e4ba"))
	attack_button.add_to_group("hud_persistent")
	attack_button.focus_mode = Control.FOCUS_NONE
	var atk_medallion := Panel.new()
	atk_medallion.name = "Medallion"
	atk_medallion.show_behind_parent = true
	atk_medallion.mouse_filter = Control.MOUSE_FILTER_IGNORE
	atk_medallion.position = Vector2(20.0, 20.0)
	atk_medallion.size = Vector2(96.0, 96.0)
	atk_medallion.add_theme_stylebox_override("panel", UiTheme.icon_tile_style(48.0, 0.72, 0.72))
	attack_button.add_child(atk_medallion)
	attack_button.pressed.connect(func() -> void: attack_pressed.emit())
	safe_area.add_child(attack_button)

	action_button = Button.new()
	action_button.name = "ActionButton"
	action_button.text = "交谈"
	action_button.tooltip_text = "交谈或触发机缘 [E/Enter]"
	action_button.anchor_left = 1.0
	action_button.anchor_right = 1.0
	action_button.anchor_top = 1.0
	action_button.anchor_bottom = 1.0
	action_button.offset_left = -(132.0 + 30.0)
	action_button.offset_right = -30.0
	action_button.offset_top = -(132.0 + 166.0)
	action_button.offset_bottom = -166.0
	action_button.add_theme_font_size_override("font_size", 18)
	action_button.add_theme_constant_override("outline_size", 3)
	for state: String in ["normal", "hover", "pressed", "disabled", "focus"]:
		action_button.add_theme_stylebox_override(state, UiTheme.empty_style())
	action_button.add_to_group("hud_persistent")
	action_button.focus_mode = Control.FOCUS_NONE
	var act_medallion := Panel.new()
	act_medallion.name = "Medallion"
	act_medallion.show_behind_parent = true
	act_medallion.mouse_filter = Control.MOUSE_FILTER_IGNORE
	act_medallion.position = Vector2(25.0, 40.0)
	act_medallion.size = Vector2(82.0, 52.0)
	act_medallion.add_theme_stylebox_override("panel", UiTheme.icon_tile_style(26.0, 0.66, 0.65))
	action_button.add_child(act_medallion)
	action_button.pressed.connect(func() -> void: action_pressed.emit())
	safe_area.add_child(action_button)

func _build_toast() -> void:
	toast = Label.new()
	toast.name = "Toast"
	toast.anchor_left = 0.5
	toast.anchor_right = 0.5
	toast.offset_left = -440.0
	toast.offset_right = 440.0
	toast.offset_top = 142.0
	toast.offset_bottom = 222.0
	toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	toast.add_theme_font_size_override("font_size", 24)
	toast.add_theme_color_override("font_color", Color("#f4e6c8"))
	toast.add_theme_constant_override("outline_size", 4)
	toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast.visible = false
	safe_area.add_child(toast)

func _build_overlays() -> void:
	overlay_root = Control.new()
	overlay_root.name = "Overlays"
	overlay_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay_root.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay_root.visible = false
	safe_area.add_child(overlay_root)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.025, 0.03, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay_root.add_child(dim)

	_inventory_panel = _build_centered_panel(Vector2(1060.0, 740.0), "行 囊 · 武 学 录")
	_inventory_panel.visible = false
	var inv_scroll := ScrollContainer.new()
	inv_scroll.position = Vector2(48.0, 96.0)
	inv_scroll.size = Vector2(964.0, 390.0)
	_inventory_panel.add_child(inv_scroll)
	var inv_label := Label.new()
	inv_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inv_label.add_theme_font_size_override("font_size", 26)
	inv_label.add_theme_color_override("font_color", UiTheme.TEXT)
	inv_label.add_theme_constant_override("line_spacing", 10)
	inv_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	inv_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	inv_scroll.add_child(inv_label)
	_inventory_panel.set_meta("content", inv_label)

	# 四宗门派心法切换栏（融合《江湖武林》门派绝技）
	var style_row := HBoxContainer.new()
	style_row.position = Vector2(48.0, 502.0)
	style_row.size = Vector2(964.0, 56.0)
	style_row.add_theme_constant_override("separation", 14)
	_inventory_panel.add_child(style_row)
	for sid: String in ["qingxi", "wudang", "shaolin", "huashan"]:
		var info := GameState.style_info(sid)
		var sb := Button.new()
		sb.text = str(info.get("name", sid))
		sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sb.custom_minimum_size = Vector2(0.0, 52.0)
		sb.add_theme_font_size_override("font_size", 22)
		sb.focus_mode = Control.FOCUS_NONE
		sb.tooltip_text = str(info.get("desc", ""))
		sb.pressed.connect(func() -> void:
			GameState.set_martial_style(sid)
			Sfx.play(self, "ui_open", -6.0)
			show_toast("改习【%s】· 绝技：%s" % [str(info["name"]), str(info["ult_name"])])
			_refresh_inventory())
		style_row.add_child(sb)
		_style_buttons[sid] = sb

	var heal_btn := Button.new()
	heal_btn.text = "服药回血"
	heal_btn.position = Vector2(48.0, 584.0)
	heal_btn.size = Vector2(210.0, 68.0)
	heal_btn.add_theme_font_size_override("font_size", 26)
	heal_btn.focus_mode = Control.FOCUS_NONE
	heal_btn.pressed.connect(func() -> void:
		skill_triggered.emit(3)
		_refresh_inventory())
	_inventory_panel.add_child(heal_btn)

	var craft_btn := Button.new()
	craft_btn.text = "草药煎药"
	craft_btn.position = Vector2(278.0, 584.0)
	craft_btn.size = Vector2(210.0, 68.0)
	craft_btn.add_theme_font_size_override("font_size", 26)
	craft_btn.focus_mode = Control.FOCUS_NONE
	craft_btn.pressed.connect(func() -> void:
		skill_triggered.emit(2)
		_refresh_inventory())
	_inventory_panel.add_child(craft_btn)

	var shop_shortcut := Button.new()
	shop_shortcut.text = "百草市集 / 悬赏"
	shop_shortcut.position = Vector2(508.0, 584.0)
	shop_shortcut.size = Vector2(280.0, 68.0)
	shop_shortcut.add_theme_font_size_override("font_size", 26)
	shop_shortcut.focus_mode = Control.FOCUS_NONE
	shop_shortcut.pressed.connect(func() -> void:
		open_shop())
	_inventory_panel.add_child(shop_shortcut)

	_build_shop_panel()
	_build_cloud_panel()

	_map_panel = _build_centered_panel(Vector2(1140.0, 710.0), "山 河 图")
	_map_panel.visible = false
	map_view = Control.new()
	map_view.set_script(load("res://scripts/ui/map_view.gd"))
	map_view.position = Vector2(46.0, 102.0)
	map_view.size = Vector2(1048.0, 488.0)
	map_view.connect("teleport_requested", func(pos: Vector2, rname: String) -> void:
		_close_overlay()
		teleport_requested.emit(pos, rname))
	_map_panel.add_child(map_view)
	var legend := _small_label("朱点：你所在处　·　金点：剧情人物　·　青点：机缘　·　点击地名可轻功直达", Vector2(48.0, 608.0), UiTheme.TEXT_DIM)
	legend.add_theme_font_size_override("font_size", 24)
	_map_panel.add_child(legend)

	village_panel = _build_centered_panel(Vector2(1204.0, 880.0), "青溪结盟 · 多人联机")
	village_panel.visible = false
	village_form = VillagePanel.new()
	village_panel.add_child(village_form)
	_menu_panel = _build_centered_panel(Vector2(780.0, 760.0), "菜 单")
	_menu_panel.visible = false
	var vb := VBoxContainer.new()
	vb.position = Vector2(90.0, 90.0)
	vb.size = Vector2(500.0, 636.0)
	vb.add_theme_constant_override("separation", 8)
	_menu_panel.add_child(vb)
	var menu_items := [
		"继续游戏",
		"百草市集 / 悬赏",
		"操作模式：自动",
		"音乐音效：开",
		"切换全屏 (F11)",
		"保存进度",
		"云端存档",
		"前往：苍梧山·断魂谷 (F8)",
		"前往：东海沧江·听涛古渡",
		"退出游戏",
	]
	for i in menu_items.size():
		var b := Button.new()
		b.text = menu_items[i]
		b.custom_minimum_size = Vector2(500.0, 50.0)
		b.add_theme_font_size_override("font_size", 24)
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(_on_menu_action.bind(i))
		vb.add_child(b)
		if i == 2:
			_mode_btn = b
		elif i == 3:
			_mute_btn = b
		elif i == 4:
			_fullscreen_btn = b
			if OS.has_feature("mobile"):
				b.visible = false
		elif i == 7:
			_scene_switch_btn = b
		elif i == 8:
			_donghai_switch_btn = b

func _build_shop_panel() -> void:
	_shop_panel = _build_centered_panel(Vector2(1060.0, 740.0), "百 草 市 集 · 悬 赏 榜")
	_shop_panel.visible = false
	_shop_gold_label = Label.new()
	_shop_gold_label.position = Vector2(540.0, 28.0)
	_shop_gold_label.size = Vector2(460.0, 52.0)
	_shop_gold_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_shop_gold_label.add_theme_font_size_override("font_size", 34)
	_shop_gold_label.add_theme_color_override("font_color", Color("#ffe082"))
	_shop_panel.add_child(_shop_gold_label)

	# 悬赏栏
	var b_bar := Panel.new()
	b_bar.position = Vector2(48.0, 96.0)
	b_bar.size = Vector2(964.0, 92.0)
	b_bar.add_theme_stylebox_override("panel", UiTheme.panel_style(0.75, 12, 0.72))
	_shop_panel.add_child(b_bar)

	_shop_bounty_label = Label.new()
	_shop_bounty_label.position = Vector2(22.0, 14.0)
	_shop_bounty_label.size = Vector2(670.0, 64.0)
	_shop_bounty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_shop_bounty_label.add_theme_font_size_override("font_size", 24)
	_shop_bounty_label.add_theme_color_override("font_color", Color("#f5e6c4"))
	b_bar.add_child(_shop_bounty_label)

	_shop_bounty_btn = Button.new()
	_shop_bounty_btn.text = "揭榜领赏"
	_shop_bounty_btn.position = Vector2(720.0, 14.0)
	_shop_bounty_btn.size = Vector2(220.0, 64.0)
	_shop_bounty_btn.add_theme_font_size_override("font_size", 26)
	_shop_bounty_btn.focus_mode = Control.FOCUS_NONE
	_shop_bounty_btn.pressed.connect(_on_bounty_button)
	b_bar.add_child(_shop_bounty_btn)

	# 商品列表
	var list_box := VBoxContainer.new()
	list_box.position = Vector2(48.0, 204.0)
	list_box.size = Vector2(964.0, 440.0)
	list_box.add_theme_constant_override("separation", 10)
	_shop_panel.add_child(list_box)
	_shop_rows.clear()
	for spec: Dictionary in GameState.SHOP_GOODS:
		var row := HBoxContainer.new()
		row.custom_minimum_size = Vector2(0.0, 62.0)
		row.add_theme_constant_override("separation", 16)
		list_box.add_child(row)
		var info := Label.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		info.add_theme_font_size_override("font_size", 24)
		info.add_theme_color_override("font_color", UiTheme.TEXT)
		row.add_child(info)
		var buy := Button.new()
		buy.custom_minimum_size = Vector2(190.0, 56.0)
		buy.add_theme_font_size_override("font_size", 24)
		buy.focus_mode = Control.FOCUS_NONE
		var key := str(spec["key"])
		buy.pressed.connect(_on_buy_good.bind(key))
		row.add_child(buy)
		_shop_rows.append({"spec": spec, "info": info, "btn": buy})

func _build_cloud_panel() -> void:
	_cloud_panel = _build_centered_panel(Vector2(1060.0, 740.0), "云 端 存 档")
	_cloud_panel.visible = false

	_cloud_status_label = Label.new()
	_cloud_status_label.position = Vector2(48.0, 92.0)
	_cloud_status_label.size = Vector2(964.0, 40.0)
	_cloud_status_label.add_theme_font_size_override("font_size", 24)
	_cloud_status_label.add_theme_color_override("font_color", Color("#ffe082"))
	_cloud_panel.add_child(_cloud_status_label)

	var id_row := HBoxContainer.new()
	id_row.position = Vector2(48.0, 142.0)
	id_row.size = Vector2(964.0, 56.0)
	id_row.add_theme_constant_override("separation", 12)
	_cloud_panel.add_child(id_row)

	var id_title := Label.new()
	id_title.text = "同步账号 ID："
	id_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	id_title.add_theme_font_size_override("font_size", 24)
	id_title.add_theme_color_override("font_color", UiTheme.TEXT)
	id_row.add_child(id_title)

	_cloud_id_edit = LineEdit.new()
	_cloud_id_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cloud_id_edit.add_theme_font_size_override("font_size", 22)
	_cloud_id_edit.placeholder_text = "8~64位字母/数字/_/-"
	id_row.add_child(_cloud_id_edit)

	var apply_id_btn := Button.new()
	apply_id_btn.text = "应用 ID"
	apply_id_btn.custom_minimum_size = Vector2(140.0, 52.0)
	apply_id_btn.add_theme_font_size_override("font_size", 24)
	apply_id_btn.focus_mode = Control.FOCUS_NONE
	apply_id_btn.pressed.connect(_on_cloud_apply_id)
	id_row.add_child(apply_id_btn)

	var refresh_btn := Button.new()
	refresh_btn.text = "刷新列表"
	refresh_btn.custom_minimum_size = Vector2(150.0, 52.0)
	refresh_btn.add_theme_font_size_override("font_size", 24)
	refresh_btn.focus_mode = Control.FOCUS_NONE
	refresh_btn.pressed.connect(_refresh_cloud_panel)
	id_row.add_child(refresh_btn)

	var hint := _small_label("提示：在电脑版与手机版填入相同账号 ID，即可跨端上传/读取存档。", Vector2(48.0, 208.0), UiTheme.TEXT_DIM)
	hint.add_theme_font_size_override("font_size", 22)
	_cloud_panel.add_child(hint)

	var slot_box := VBoxContainer.new()
	slot_box.position = Vector2(48.0, 256.0)
	slot_box.size = Vector2(964.0, 320.0)
	slot_box.add_theme_constant_override("separation", 18)
	_cloud_panel.add_child(slot_box)

	_cloud_slot_rows.clear()
	for slot: int in [1, 2, 3]:
		var card := Panel.new()
		card.custom_minimum_size = Vector2(0.0, 88.0)
		card.add_theme_stylebox_override("panel", UiTheme.panel_style(0.75, 12, 0.72))
		slot_box.add_child(card)

		var row := HBoxContainer.new()
		row.position = Vector2(20.0, 12.0)
		row.size = Vector2(924.0, 64.0)
		row.add_theme_constant_override("separation", 12)
		card.add_child(row)

		var info := Label.new()
		info.text = "槽位 %d · 尚无云端存档" % slot
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		info.add_theme_font_size_override("font_size", 24)
		info.add_theme_color_override("font_color", UiTheme.TEXT)
		row.add_child(info)

		var up_btn := Button.new()
		up_btn.text = "上传"
		up_btn.custom_minimum_size = Vector2(116.0, 56.0)
		up_btn.add_theme_font_size_override("font_size", 24)
		up_btn.focus_mode = Control.FOCUS_NONE
		up_btn.pressed.connect(_on_cloud_upload.bind(slot))
		row.add_child(up_btn)

		var down_btn := Button.new()
		down_btn.text = "读取"
		down_btn.custom_minimum_size = Vector2(116.0, 56.0)
		down_btn.add_theme_font_size_override("font_size", 24)
		down_btn.focus_mode = Control.FOCUS_NONE
		down_btn.disabled = true
		down_btn.pressed.connect(_on_cloud_download.bind(slot))
		row.add_child(down_btn)

		var del_btn := Button.new()
		del_btn.text = "删除"
		del_btn.custom_minimum_size = Vector2(116.0, 56.0)
		del_btn.add_theme_font_size_override("font_size", 24)
		del_btn.focus_mode = Control.FOCUS_NONE
		del_btn.disabled = true
		del_btn.pressed.connect(_on_cloud_delete.bind(slot))
		row.add_child(del_btn)

		_cloud_slot_rows.append({
			"slot": slot,
			"info": info,
			"up_btn": up_btn,
			"down_btn": down_btn,
			"del_btn": del_btn,
			"has_data": false,
		})

func _build_centered_panel(panel_size: Vector2, title: String) -> Panel:
	var panel := Panel.new()
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -panel_size.x * 0.5
	panel.offset_right = panel_size.x * 0.5
	panel.offset_top = -panel_size.y * 0.5
	panel.offset_bottom = panel_size.y * 0.5
	panel.add_theme_stylebox_override("panel", UiTheme.panel_style(0.9, 18, 0.9))
	overlay_root.add_child(panel)
	var title_label := Label.new()
	title_label.text = title
	title_label.position = Vector2(44.0, 22.0)
	title_label.size = Vector2(panel_size.x - 88.0, 64.0)
	title_label.add_theme_font_size_override("font_size", 50)
	title_label.add_theme_color_override("font_color", UiTheme.GOLD_BRIGHT)
	panel.add_child(title_label)
	var close := Button.new()
	close.text = "关闭"
	close.anchor_left = 1.0
	close.anchor_right = 1.0
	close.anchor_top = 1.0
	close.anchor_bottom = 1.0
	close.offset_left = -172.0
	close.offset_right = -40.0
	close.offset_top = -172.0
	close.offset_bottom = -40.0
	close.add_theme_font_size_override("font_size", 34)
	close.focus_mode = Control.FOCUS_NONE
	close.pressed.connect(_close_overlay)
	panel.add_child(close)
	return panel

# ------------------------------------------------------------------ public API

func bind_world(world: Node, player: Node) -> void:
	village = VillageSession.new()
	village.world = world as ShanheWorld3D
	add_child(village)
	village_form.bind(village)
	village.received.connect(func(line: String):
		if not _modal:
			show_toast(line.left(48)))
	village.status_changed.connect(func(message: String):
		var visiting := village.socket != null
		set_interaction("结盟" if visiting else "交谈", visiting)
		for i in 4:
			menu_hbox.get_child(i).visible = not visiting
		for i in range(1, _skill_buttons.size()):
			_skill_buttons[i].visible = not visiting
		quest_panel.visible = not visiting and _explore_mode and quest_label.text != ""
		_refresh_location()
		if not _modal:
			show_toast(message))
	world_ref = world
	player_ref = player
	if map_view != null:
		map_view.set("player_ref", player)
		map_view.set("world_ref", world)

func set_explore_mode(enabled: bool) -> void:
	_explore_mode = enabled
	var show_joy := enabled and not _modal and GameState.is_mobile_ui()
	joystick.visible = show_joy
	quest_panel.visible = enabled and quest_label.text != ""
	action_button.visible = enabled
	if attack_button != null:
		attack_button.visible = enabled
	menu_hbox.visible = enabled
	skill_cluster.visible = enabled
	if not show_joy:
		joystick.call("cancel_touch")

func set_interaction(prompt: String, enabled: bool = true) -> void:
	_interaction_prompt = prompt
	action_button.text = prompt if GameState.is_mobile_ui() else prompt + "\n[E/Enter]"
	action_button.disabled = not enabled

func set_status_values(hp: int, qi: int, potions: int = -1) -> void:
	var max_hp := GameState.effective_max_hp()
	_hp_bar.call("set_stat", float(hp), float(max_hp))
	_qi_bar.call("set_stat", float(qi), float(GameState.MAX_QI))
	_hp_caption.text = "气血 %d / %d" % [hp, max_hp]
	_qi_caption.text = "内力 %d / %d" % [qi, GameState.MAX_QI]
	if potions >= 0:
		_potion_label.text = "药 × %d" % potions

func refresh() -> void:
	var qi := GameState.START_QI
	if _explore_mode:
		qi = GameState.START_QI
	set_status_values(GameState.hp, qi, GameState.potions)
	var summary: Array[String] = GameState.quest_lines()
	var btxt := GameState.bounty_status_text()
	if btxt != "":
		summary.insert(0, btxt)
	if summary.is_empty():
		quest_label.text = "江湖游历 · 寻访故人与奇遇"
	elif _quest_collapsed:
		quest_label.text = "▸ " + summary[0]
	else:
		var lines := summary.slice(0, mini(2, summary.size()))
		quest_label.text = "\n".join(PackedStringArray(lines))
	quest_panel.visible = _explore_mode and quest_label.text != ""
	if _cult_label != null:
		var need := GameState.xp_to_next(GameState.level)
		if need > 0:
			_cult_label.text = "%s %d层 · %d两" % [GameState.realm_name(), GameState.level, GameState.gold]
		else:
			_cult_label.text = "%s 圆满 · %d两" % [GameState.realm_name(), GameState.gold]
	_refresh_location()
	_refresh_platform_ui()
	if _inventory_panel.visible:
		_refresh_inventory()
	if _shop_panel != null and _shop_panel.visible:
		_refresh_shop()

func _refresh_platform_ui() -> void:
	var mobile := GameState.is_mobile_ui()
	if joystick != null:
		var show_joy := _explore_mode and not _modal and mobile
		joystick.visible = show_joy
		if not show_joy:
			joystick.call("cancel_touch")
	var pc_tags: Array[String] = ["Q/Shift 轻功", "F 剑意", "R 调息", "H 服药"]
	var mob_tags: Array[String] = ["踏风", "剑意", "调息", "服药"]
	for i in _skill_tag_labels.size():
		if i < pc_tags.size():
			_skill_tag_labels[i].text = mob_tags[i] if mobile else pc_tags[i]
	if action_button != null:
		set_interaction(_interaction_prompt, not action_button.disabled)
	if attack_button != null:
		attack_button.text = "挥剑" if mobile else "攻击\n[J/Space]"
	if _mode_btn != null:
		_mode_btn.text = "操作模式：" + GameState.control_mode_label()

func _toggle_fullscreen() -> void:
	var mode := DisplayServer.window_get_mode()
	if mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		show_toast("已切回窗口模式（F11 全屏）")
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		show_toast("已进入全屏模式（F11 退出）")

func _refresh_location() -> void:
	if _location_label == null:
		return
	if village != null and village.local_id != 0:
		var group := "小队 #%d" % village.party_id if village.party_id else "未组队"
		_location_label.text = "在线 %d · %s" % [village.online_count, group]
		return
	var place := "江湖"
	if world_ref != null and world_ref.has_method("region_at_player"):
		var r: Dictionary = world_ref.call("region_at_player")
		if not r.is_empty():
			place = str(r.get("name", place))
	var tod_map := {"dawn": "卯时", "day": "午时", "dusk": "酉时", "night": "子时"}
	var w_map := {"clear": "晴", "mist": "薄雾", "rain": "细雨"}
	var tod := str(tod_map.get(GameClock.time_of_day(), "白昼"))
	var w := str(w_map.get(GameClock.weather, "晴"))
	if world_ref is ShanheWorld3D:
		var climate := (world_ref as ShanheWorld3D).climate
		if climate.current_weather == "snow":
			w = "雪"
		tod = QingxiClimate.NAMES[climate.season] + " " + tod
	var next_text := "%s · %s %s" % [place, tod, w]
	if _location_label.text != next_text:
		_location_label.text = next_text

func open_bag() -> void:
	_on_menu_button(0)

func toggle_bag() -> void:
	if _inventory_panel != null and _inventory_panel.visible and overlay_root.visible:
		_close_overlay()
	else:
		open_bag()

func open_map() -> void:
	_on_menu_button(1)

func toggle_map() -> void:
	if _map_panel != null and _map_panel.visible and overlay_root.visible:
		_close_overlay()
	else:
		open_map()

func open_shop() -> void:
	Sfx.play(self, "ui_open", -7.0)
	_refresh_shop()
	_open_overlay(_shop_panel)

func show_toast(text: String) -> void:
	toast.text = text
	toast.visible = true
	toast.modulate = Color(1.0, 1.0, 1.0, 0.0)
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_property(toast, "modulate:a", 1.0, 0.18)
	_toast_tween.tween_interval(1.9)
	_toast_tween.tween_property(toast, "modulate:a", 0.0, 0.45)
	_toast_tween.tween_callback(func() -> void: toast.visible = false)

func hide_toast() -> void:
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	toast.visible = false

## docs/godot-ui-plan.md §10: persistent HUD must stay inside the safe area,
## keep its minimum size, and leave the central 50% x 55% view clear.
func validate_layout() -> Array[String]:
	var errors: Array[String] = []
	if safe_area == null or not safe_area.is_inside_tree():
		return ["SafeArea missing"]
	var safe_rect := safe_area.get_global_rect()
	var central := Rect2(
		safe_rect.position + safe_rect.size * Vector2(0.25, 0.225),
		safe_rect.size * Vector2(0.5, 0.55)
	)
	for node: Node in get_tree().get_nodes_in_group("hud_persistent"):
		var c := node as Control
		if c == null or not c.is_visible_in_tree():
			continue
		var r := c.get_global_rect()
		if not safe_rect.encloses(r):
			errors.append("%s outside safe area: %s" % [c.name, r])
		if r.size.x < 132.0 or r.size.y < 132.0:
			errors.append("%s below 132px touch target: %s" % [c.name, r.size])
		if r.intersects(central):
			errors.append("%s intrudes into central view: %s" % [c.name, r])
	return errors

func is_modal_open() -> bool:
	return _modal

func _set_modal(open: bool) -> void:
	_modal = open
	if open:
		joystick.visible = false
		joystick.call("cancel_touch")
	elif _explore_mode:
		joystick.visible = GameState.is_mobile_ui()
	modal_changed.emit(open)

# ------------------------------------------------------------------ overlays

func _on_menu_button(index: int) -> void:
	Sfx.play(self, "ui_open", -7.0)
	match index:
		0:
			_refresh_inventory()
			_open_overlay(_inventory_panel)
		1:
			_open_overlay(_map_panel)
		2:
			_save_game_and_toast()
		3:
			_open_overlay(_menu_panel)
		4:
			_open_overlay(village_panel)
		5:
			cycle_season()
		6:
			toggle_view()

func toggle_view() -> void:
	var camera := (world_ref as ShanheWorld3D).camera_rig
	camera.toggle_shoulder()
	show_toast("越肩 · 按住右键转动视角" if camera.shoulder else "俯视 · 滚轮推拉")

func cycle_season() -> void:
	var climate := (world_ref as ShanheWorld3D).climate
	climate.preview = (climate.preview + 2) % 5 - 1
	climate.refresh()
	(world_ref as ShanheWorld3D).camera_rig.view_canal(climate.preview >= 0)
	var label := "随日历" if climate.preview < 0 else "预览"
	show_toast("%s · %s · %s · 昼长 %d 时 %02d 分" % [label,climate.date,
		QingxiClimate.NAMES[climate.season],roundi(climate.daylight)/60,roundi(climate.daylight)%60])
	_refresh_location()

func _open_overlay(panel: Panel) -> void:
	if village != null and village.socket != null and panel != village_panel:
		show_toast("请先从「盟」离开青溪村")
		return
	for p: Panel in [_inventory_panel, _shop_panel, _map_panel, _menu_panel, _cloud_panel, village_panel]:
		if p != null:
			p.visible = p == panel
	overlay_root.visible = true
	_set_modal(true)
	if panel == _inventory_panel:
		_refresh_inventory()
	if panel == _shop_panel:
		_refresh_shop()
	if panel == _map_panel:
		map_view.queue_redraw()
	if panel == _cloud_panel:
		_refresh_cloud_panel()

func _close_overlay() -> void:
	overlay_root.visible = false
	_set_modal(false)

func _on_menu_action(index: int) -> void:
	match index:
		0:
			_close_overlay()
		1:
			open_shop()
		2:
			GameState.cycle_control_mode()
			Sfx.play(self, "ui_click", -6.0)
			_refresh_platform_ui()
			show_toast("操作模式已切换：" + GameState.control_mode_label())
		3:
			var is_muted := Sfx.toggle_mute(self)
			if _mute_btn != null:
				_mute_btn.text = "音乐音效：关" if is_muted else "音乐音效：开"
		4:
			_toggle_fullscreen()
		5:
			_save_game_and_toast()
		6:
			_open_overlay(_cloud_panel)
		7:
			_close_overlay()
			scene_target_requested.emit("cangwu")
		8:
			_close_overlay()
			scene_target_requested.emit("donghai")
		9:
			get_tree().quit()

func set_scene_switch_label(label: String) -> void:
	if _scene_switch_btn != null:
		_scene_switch_btn.text = label

func set_scene_switch_labels(cangwu_label: String, donghai_label: String) -> void:
	if _scene_switch_btn != null:
		_scene_switch_btn.text = cangwu_label
	if _donghai_switch_btn != null:
		_donghai_switch_btn.text = donghai_label

func _on_buy_good(key: String) -> void:
	var res := GameState.buy_shop_good(key)
	if res.get("ok", false):
		Sfx.play(self, "levelup" if key in ["steel_sword", "iron_armor"] else "heal", -6.0)
		show_toast("购得【%s】（耗 %d 两）" % [str(res["name"]), int(res["price"])])
	else:
		Sfx.play(self, "ui_click", -8.0, 0.7)
		show_toast(str(res.get("reason", "")))
	_refresh_shop()
	refresh()

func _on_bounty_button() -> void:
	if GameState.bounty_kind != "" and GameState.bounty_progress >= GameState.bounty_goal:
		var claim := GameState.claim_bounty_reward()
		if claim.get("ok", false):
			Sfx.play(self, "levelup", -4.0)
			show_toast(str(claim.get("text", "悬赏告成")))
	else:
		var acc := GameState.accept_next_bounty()
		if acc.get("ok", false):
			Sfx.play(self, "ui_open", -5.0)
			show_toast("已揭榜 · " + str(acc.get("text", "")))
		else:
			show_toast(str(acc.get("reason", "")))
	_refresh_shop()
	refresh()

func _refresh_shop() -> void:
	if _shop_panel == null:
		return
	if _shop_gold_label != null:
		_shop_gold_label.text = "银两：%d 两" % GameState.gold
	if _shop_bounty_label != null and _shop_bounty_btn != null:
		var btxt := GameState.bounty_status_text()
		if btxt == "":
			_shop_bounty_label.text = "悬赏榜：当前无悬赏在身（可免费揭榜赚赏银与修为）"
			_shop_bounty_btn.text = "揭榜接赏"
			_shop_bounty_btn.disabled = false
		elif GameState.bounty_progress >= GameState.bounty_goal:
			_shop_bounty_label.text = btxt
			_shop_bounty_btn.text = "领取赏银！"
			_shop_bounty_btn.disabled = false
		else:
			_shop_bounty_label.text = btxt
			_shop_bounty_btn.text = "进行中"
			_shop_bounty_btn.disabled = true
	for row: Dictionary in _shop_rows:
		var spec: Dictionary = row["spec"]
		var info := row["info"] as Label
		var btn := row["btn"] as Button
		var key := str(spec["key"])
		var price := int(spec["price"])
		var owned := bool(spec.get("unique", false)) and GameState.has_gear(key)
		var maxed := (key == "elixir_atk" and GameState.elixirs_atk >= 3) or (key == "elixir_def" and GameState.elixirs_def >= 3)
		info.text = "%s　—　%s" % [str(spec["name"]), str(spec["desc"])]
		if owned or maxed:
			btn.text = "已满/已购"
			btn.disabled = true
		else:
			btn.text = "%d 两购买" % price
			btn.disabled = GameState.gold < price

func _on_reward_granted(text: String) -> void:
	# Never toast here: the reward only counts once the save lands (DQ-05).
	_reward_cache.append(text)

func pending_reward_texts() -> Array[String]:
	return _reward_cache.duplicate()

## Called by the scene after DialogueRunner.finished. Saves, then shows the
## cached reward toast only on success; on failure the settlement is rolled
## back by GameState and the cache is dropped with a retry hint.
## Returns the save result ({} when nothing was saved).
## Tests point this at a scratch file so they never touch the player's save.
var save_path_override := ""

func settle_after_dialogue(cancelled: bool) -> Dictionary:
	if cancelled and not GameState.has_pending_settlement():
		_reward_cache.clear()
		return {}
	var had_rewards := not _reward_cache.is_empty() or GameState.has_pending_settlement()
	var res: Dictionary = GameState.save_game(save_path_override) if save_path_override != "" \
		else GameState.save_game()
	if res.get("ok", false):
		if not _reward_cache.is_empty():
			show_toast("奖励 · " + "、".join(PackedStringArray(_reward_cache)))
		_reward_cache.clear()
		return res
	_reward_cache.clear()
	if res.get("blocked", false):
		return res
	if had_rewards:
		if GameState.has_pending_settlement():
			GameState.rollback_pending_settlement()
		show_toast("存档失败，奖励未发放，可再次对话重试")
	else:
		show_toast("存档失败：" + str(res.get("error", "")))
	refresh()
	return res

func _save_game_and_toast() -> void:
	var res := GameState.save_game()
	if res.get("ok", false):
		show_toast("已存档 · " + str(res.get("saved_at", "")))
	else:
		show_toast("存档失败：" + str(res.get("error", "")))

func _current_place_name() -> String:
	if world_ref != null and world_ref.has_method("region_at_player"):
		var r: Dictionary = world_ref.call("region_at_player")
		if not r.is_empty():
			return str(r.get("name", "江湖"))
	return "江湖"

func _refresh_cloud_panel() -> void:
	if _cloud_panel == null:
		return
	if _cloud_id_edit != null:
		_cloud_id_edit.text = CloudSave.get_player_id()
	if _cloud_status_label != null:
		_cloud_status_label.text = "服务器：%s · 正在连接..." % CloudSave.get_active_url()
	_set_cloud_buttons_busy(true)
	CloudSave.list_saves()

func _set_cloud_buttons_busy(busy: bool) -> void:
	for row: Dictionary in _cloud_slot_rows:
		var has_data := bool(row.get("has_data", false))
		(row["up_btn"] as Button).disabled = busy
		(row["down_btn"] as Button).disabled = busy or not has_data
		(row["del_btn"] as Button).disabled = busy or not has_data

func _on_cloud_apply_id() -> void:
	if _cloud_id_edit == null:
		return
	var res := CloudSave.set_player_id(_cloud_id_edit.text)
	if res.get("ok", false):
		Sfx.play(self, "ui_open", -6.0)
		show_toast("已切换云端账号 ID：" + str(res.get("player_id", "")))
		_refresh_cloud_panel()
	else:
		show_toast(str(res.get("error", "账号 ID 无效")))

func _on_cloud_upload(slot: int) -> void:
	Sfx.play(self, "ui_click", -6.0)
	_set_cloud_buttons_busy(true)
	if _cloud_status_label != null:
		_cloud_status_label.text = "服务器：%s · 正在上传槽位 %d..." % [CloudSave.get_active_url(), slot]
	var label := "%s · %s%d层" % [_current_place_name(), GameState.realm_name(), GameState.level]
	CloudSave.upload_slot(slot, label)

func _on_cloud_download(slot: int) -> void:
	Sfx.play(self, "ui_click", -6.0)
	_set_cloud_buttons_busy(true)
	if _cloud_status_label != null:
		_cloud_status_label.text = "服务器：%s · 正在读取槽位 %d..." % [CloudSave.get_active_url(), slot]
	CloudSave.download_slot(slot)

func _on_cloud_delete(slot: int) -> void:
	Sfx.play(self, "ui_click", -6.0)
	_set_cloud_buttons_busy(true)
	if _cloud_status_label != null:
		_cloud_status_label.text = "服务器：%s · 正在删除槽位 %d..." % [CloudSave.get_active_url(), slot]
	CloudSave.delete_slot(slot)

func _on_cloud_list_completed(res: Dictionary) -> void:
	if _cloud_panel == null:
		return
	var slot_map: Dictionary = {}
	if res.get("ok", false):
		for item: Variant in res.get("slots", []):
			if typeof(item) == TYPE_DICTIONARY:
				var d := item as Dictionary
				slot_map[int(d.get("slot", 0))] = d
		if _cloud_status_label != null:
			_cloud_status_label.text = "服务器：%s · 已连接" % str(res.get("url", CloudSave.get_active_url()))
	else:
		if _cloud_status_label != null:
			_cloud_status_label.text = "服务器：%s · 连接失败（%s）" % [CloudSave.get_active_url(), str(res.get("error", ""))]
	for row: Dictionary in _cloud_slot_rows:
		var slot := int(row["slot"])
		var info := row["info"] as Label
		if slot_map.has(slot):
			var meta: Dictionary = slot_map[slot]
			var lbl := str(meta.get("label", ""))
			var ts := str(meta.get("saved_at", ""))
			var kb := maxf(0.1, float(meta.get("bytes", 0)) / 1024.0)
			info.text = "槽位 %d · %s · %s (%.1f KB)" % [slot, ts, lbl if lbl != "" else "云端存档", kb]
			row["has_data"] = true
		else:
			info.text = "槽位 %d · 尚无云端存档" % slot
			row["has_data"] = false
	_set_cloud_buttons_busy(false)

func _on_cloud_upload_completed(slot: int, res: Dictionary) -> void:
	if res.get("ok", false):
		Sfx.play(self, "levelup", -6.0)
		show_toast("已上传至云端槽位 %d · %s" % [slot, str(res.get("saved_at", ""))])
		_refresh_cloud_panel()
	else:
		_set_cloud_buttons_busy(false)
		var err := str(res.get("error", "上传失败"))
		if _cloud_status_label != null:
			_cloud_status_label.text = "上传失败：" + err
		show_toast("云端上传失败：" + err)

func _on_cloud_download_completed(slot: int, res: Dictionary) -> void:
	_set_cloud_buttons_busy(false)
	if res.get("ok", false):
		Sfx.play(self, "levelup", -4.0)
		show_toast("已读取云端槽位 %d 存档" % slot)
		cloud_save_loaded.emit()
		_close_overlay()
	else:
		var err := str(res.get("error", "读取失败"))
		if _cloud_status_label != null:
			_cloud_status_label.text = "读取失败：" + err
		show_toast("云端读取失败：" + err)

func _on_cloud_delete_completed(slot: int, res: Dictionary) -> void:
	if res.get("ok", false):
		Sfx.play(self, "ui_click", -6.0)
		show_toast("已删除云端槽位 %d" % slot)
		_refresh_cloud_panel()
	else:
		_set_cloud_buttons_busy(false)
		var err := str(res.get("error", "删除失败"))
		if _cloud_status_label != null:
			_cloud_status_label.text = "删除失败：" + err
		show_toast("云端删除失败：" + err)

func _refresh_inventory() -> void:
	var label := _inventory_panel.get_meta("content") as Label
	var need := GameState.xp_to_next(GameState.level)
	var xp_str := "%d / %d" % [GameState.cultivation, need] if need > 0 else "已圆满"
	var st := GameState.style_info()
	var gear_names: Array[String] = []
	if GameState.has_gear("steel_sword"):
		gear_names.append("精钢长剑")
	if GameState.has_gear("iron_armor"):
		gear_names.append("玄铁软甲")
	var gear_str := "、".join(PackedStringArray(gear_names)) if not gear_names.is_empty() else "素衣铁剑"
	var lines: Array[String] = [
		"境界　%s · 第 %d 层（修为 %s）　银两 %d 两　声望 %d" % [GameState.realm_name(), GameState.level, xp_str, GameState.gold, GameState.reputation],
		"气血　%d / %d　　攻击　%d　　防御　%d　　药 × %d　　装备：%s" % [
			GameState.hp, GameState.effective_max_hp(),
			GameState.effective_attack(), GameState.effective_defense(), GameState.potions, gear_str
		],
		"当前心法：%s（%s）" % [str(st["name"]), str(st["desc"])],
		"————————————————————————",
	]
	var btxt := GameState.bounty_status_text()
	if btxt != "":
		lines.append("【" + btxt + "】")
	if GameState.inventory.is_empty():
		lines.append("行囊尚空。按 [F] 施展听风剑意，探察附近的人物与机缘。")
	else:
		var keys: Array = GameState.inventory.keys()
		keys.sort()
		for k_var: Variant in keys:
			var k := str(k_var)
			var cnt := int(GameState.inventory[k])
			if cnt <= 0:
				continue
			lines.append("· %s ×%d　—　%s" % [GameState.item_display_name(k), cnt, GameState.item_description(k)])
	label.text = "\n".join(PackedStringArray(lines))
	for sid: String in _style_buttons:
		var b := _style_buttons[sid] as Button
		var active := sid == GameState.martial_style
		b.add_theme_stylebox_override("normal", UiTheme.button_style(0.95 if active else 0.65, 1.0 if active else 0.55))
		b.add_theme_color_override("font_color", Color("#ffe082") if active else UiTheme.TEXT_DIM)

func _on_quest_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_quest_collapsed = not _quest_collapsed
			refresh()
	elif event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			_quest_collapsed = not _quest_collapsed
			refresh()
