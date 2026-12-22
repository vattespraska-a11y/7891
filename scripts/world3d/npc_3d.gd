class_name Npc3D
extends StaticBody3D
## 《山河剑行》3D 国风卡通 NPC 实体（剧情人物 + 18 名散人 NPC + 演武场同屏演练弟子）。
## 复用 CharacterRig3D 5 槽模块化换装体系，保持与原 Main/HUD/Dialogue/HiddenQuestDB 接口一致。

var npc_id: String = ""
var display_name: String = ""
var identity_id: String = "villager"
var region_id: String = "village"
var interact_point: String = ""
var voice_id: String = "plain"
var portrait_path: String = ""
var home: Vector2 = Vector2.ZERO
var greetings: Array[String] = []
var idle_lines: Array[String] = []
var _is_story: bool = false

var rig: CharacterRig3D
var _name_label: Label3D
var _focus_ring: MeshInstance3D
var _focused: bool = false
var _idle_t: float = 0.0
var _sleep_acc: float = 0.0
var _near_player: bool = true

## 按剧情人物 ID 或江湖身份映射 5 槽外观配色，保证远距轮廓与队色一眼可辨
const IDENTITY_PALETTES := {
	"zhoubo":      {"robe": "#6b5a46", "inner": "#dfd6be", "sash": "#382c22", "hair": "#8a8a86", "ribbon": "#6b5a46", "weapon": "staff"},
	"mingcheng":   {"robe": "#4c6a84", "inner": "#ebe6d8", "sash": "#283644", "hair": "#25262a", "ribbon": "#7ba0be", "weapon": "none"},
	"linzhaowan":  {"robe": "#cfd8cf", "inner": "#f2efe4", "sash": "#467068", "hair": "#222428", "ribbon": "#6eb0a4", "weapon": "sword"},
	"liheng":      {"robe": "#3a3e46", "inner": "#b4aba0", "sash": "#6e2e2a", "hair": "#202022", "ribbon": "#78322c", "weapon": "blade"},
	"gesancheng":  {"robe": "#8e6c3c", "inner": "#e8ddc2", "sash": "#42321c", "hair": "#36302a", "ribbon": "#a88244", "weapon": "none"},
	"chutie":      {"robe": "#6e2c2a", "inner": "#cfc6b6", "sash": "#242224", "hair": "#1e1e20", "ribbon": "#983630", "weapon": "blade"},
	"wensu":       {"robe": "#547664", "inner": "#ece8dc", "sash": "#30443a", "hair": "#9a9c96", "ribbon": "#7aa088", "weapon": "staff"},
	"yaohang_dashou": {"robe": "#5c3430", "inner": "#b8ae9e", "sash": "#282224", "hair": "#242222", "ribbon": "#7a3a34", "weapon": "blade"},
	"villager":    {"robe": "#7a6d58", "inner": "#dfd6c0", "sash": "#42392c", "hair": "#322e2a", "ribbon": "#6a5f4d", "weapon": "none"},
	"taoist":      {"robe": "#4e6d88", "inner": "#ece8dc", "sash": "#28384a", "hair": "#28282c", "ribbon": "#7da4c4", "weapon": "sword"},
	"fisher":      {"robe": "#557874", "inner": "#e2dcc8", "sash": "#30403e", "hair": "#2e2c2a", "ribbon": "#6b948e", "weapon": "staff"},
	"wanderer":    {"robe": "#4a525e", "inner": "#cfc8ba", "sash": "#6e322e", "hair": "#222224", "ribbon": "#88423c", "weapon": "sword"},
	"merchant":    {"robe": "#8a6838", "inner": "#ebe0c6", "sash": "#443018", "hair": "#302a24", "ribbon": "#b48a4a", "weapon": "none"},
	"elder":       {"robe": "#8F8C75", "inner": "#eae4d4", "sash": "#2C2D29", "hair": "#b2b0a8", "ribbon": "#CFBA92", "weapon": "staff"},
	# 严格对齐风格锚点 v1 提亮版队色：靛蓝 #7583A8 (L*54.9) 与危险朱红 #BD6E62 (L*54.9)
	"team_blue":   {"robe": "#7583A8", "inner": "#e4e6ec", "sash": "#2C2D29", "hair": "#2C2D29", "ribbon": "#7583A8", "weapon": "sword"},
	"team_red":    {"robe": "#BD6E62", "inner": "#ebe1d8", "sash": "#2C2D29", "hair": "#2C2D29", "ribbon": "#BD6E62", "weapon": "blade"},
}

func setup(spec: Dictionary) -> void:
	npc_id = str(spec.get("id", "npc"))
	display_name = str(spec.get("name", npc_id))
	identity_id = str(spec.get("identity", "villager"))
	region_id = str(spec.get("region", "village"))
	interact_point = str(spec.get("interact_point", ""))
	voice_id = str(spec.get("voice", "plain"))
	portrait_path = str(spec.get("portrait", ""))
	_is_story = bool(spec.get("story", false))
	var h: Variant = spec.get("home", Vector2.ZERO)
	if h is Vector2:
		home = h as Vector2
	elif typeof(h) == TYPE_ARRAY and (h as Array).size() >= 2:
		home = Vector2(float(h[0]), float(h[1]))

	greetings.clear()
	for g_var: Variant in (spec.get("greetings", []) as Array):
		var gs := str(g_var).strip_edges()
		if gs != "":
			greetings.append(gs)
	idle_lines.clear()
	for il_var: Variant in (spec.get("idle_lines", []) as Array):
		var ls := str(il_var).strip_edges()
		if ls != "":
			idle_lines.append(ls)

	position = Vector3(home.x, 0.0, home.y)
	collision_layer = 4 # layer_3: npc
	collision_mask = 0
	if not is_in_group("interactable"):
		add_to_group("interactable")

	var col := CollisionShape3D.new()
	col.name = "NpcCollider"
	var cap := CapsuleShape3D.new()
	cap.radius = 0.36
	cap.height = 1.72
	col.shape = cap
	col.position = Vector3(0.0, 0.86, 0.0)
	add_child(col)

	# 组装 5 槽模块化 3D 卡通模型
	var pal: Dictionary = CharacterRig3D.DEFAULT_PALETTE.duplicate(true)
	var preset_key := str(spec.get("palette_key", npc_id))
	if IDENTITY_PALETTES.has(preset_key):
		for k in IDENTITY_PALETTES[preset_key]:
			pal[k] = IDENTITY_PALETTES[preset_key][k]
	elif IDENTITY_PALETTES.has(identity_id):
		for k in IDENTITY_PALETTES[identity_id]:
			pal[k] = IDENTITY_PALETTES[identity_id][k]
	elif spec.has("tint"):
		var t_raw: Variant = spec["tint"]
		var tc := t_raw as Color if t_raw is Color else Color.from_string(str(t_raw), Color("#6c7a72"))
		pal["robe"] = tc.darkened(0.22)
		pal["ribbon"] = tc

	rig = CharacterRig3D.new()
	rig.name = "CharacterRig3D"
	var faces := {"zhoubo":1,"wensu":1,"mingcheng":2,"linzhaowan":0,"liheng":3,"chutie":3,"gesancheng":3,"yaohang_dashou":3}
	pal["face"] = faces.get(preset_key, npc_id.hash()%4)
	rig.adaptive = true
	rig._palette = pal
	add_child(rig)
	rig.set_visibility_distance(54.0) # 手机端距离剔除：54m 外不提交渲染 DrawCall
	if spec.has("yaw_deg"):
		rig.rotation_degrees.y = float(spec["yaw_deg"])
	else:
		rig.rotation_degrees.y = fmod(absf(home.x * 13.7 + home.y * 7.3), 360.0)

	# 头顶 3D 名牌（剧情人物暖金，散人雅白）
	if not bool(spec.get("hide_label", false)):
		_name_label = Label3D.new()
		_name_label.name = "NameLabel3D"
		_name_label.text = display_name
		_name_label.position = Vector3(0.0, 2.28, 0.0)
		_name_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_name_label.visibility_range_begin = 3.2
		_name_label.pixel_size = 0.0085
		_name_label.font_size = 38
		_name_label.outline_size = 10
		_name_label.modulate = Color("#ffd97d") if _is_story else Color("#e6ece8")
		_name_label.outline_modulate = Color("#14191f")
		_name_label.no_depth_test = false
		_name_label.visibility_range_end = 40.0
		add_child(_name_label)

	# 色盲友好阵营形状队标（风格锚点 v1 硬规则：敌我除红/蓝外必须另有几何形状差异）
	# 蓝队 = 菱形菱标 (◆)，红队 = 倒三角锥标 (▼)，即使纯灰度也 1 秒可辨
	if preset_key == "team_blue" or preset_key == "team_red":
		var emblem := MeshInstance3D.new()
		emblem.name = "TeamShapeEmblem"
		emblem.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		emblem.visibility_range_end = 54.0
		var em_mat := StandardMaterial3D.new()
		em_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		if preset_key == "team_blue":
			var dbox := BoxMesh.new()
			dbox.size = Vector3(0.24, 0.24, 0.24)
			emblem.mesh = dbox
			emblem.rotation_degrees = Vector3(0.0, 45.0, 45.0)
			em_mat.albedo_color = Hd2dMaterials.PAL_INDIGO.lightened(0.18)
		else:
			var tri := PrismMesh.new()
			tri.size = Vector3(0.32, 0.30, 0.22)
			emblem.mesh = tri
			emblem.rotation_degrees = Vector3(0.0, 0.0, 180.0)
			em_mat.albedo_color = Hd2dMaterials.PAL_VERMILION.lightened(0.15)
		emblem.material_override = em_mat
		emblem.position = Vector3(0.0, 2.24, 0.0)
		add_child(emblem)

	# 脚下交互光环（聚焦时显形，不投阴影）
	_focus_ring = MeshInstance3D.new()
	_focus_ring.name = "FocusRing"
	_focus_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var tm := TorusMesh.new()
	tm.inner_radius = 0.54
	tm.outer_radius = 0.68
	tm.rings = 18
	tm.ring_segments = 6
	_focus_ring.mesh = tm
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.albedo_color = Color("#ffd56b") if _is_story else Color("#86e0c2")
	_focus_ring.material_override = rm
	_focus_ring.position = Vector3(0.0, 0.06, 0.0)
	_focus_ring.visible = false
	add_child(_focus_ring)

func is_story() -> bool:
	return _is_story

func set_focused(f: bool) -> void:
	_focused = f
	if _focus_ring != null:
		_focus_ring.visible = f

func pick_greeting(talk_index: int = 0) -> String:
	if not greetings.is_empty():
		return greetings[posmod(talk_index, greetings.size())]
	if not idle_lines.is_empty():
		return idle_lines[posmod(talk_index, idle_lines.size())]
	return "阁下安好，前方山路湿滑，还请留步留神。"

func _process(delta: float) -> void:
	if not visible:
		return
	_sleep_acc += delta
	if _sleep_acc >= 0.35:
		_sleep_acc = 0.0
		var gs := get_node_or_null("/root/GameState")
		if gs != null:
			var gp: Vector3 = gs.get("player_position") as Vector3
			var dx := gp.x - global_position.x
			var dz := gp.z - global_position.z
			_near_player = (dx * dx + dz * dz) <= 1300.0 # ~36m 内才更新呼吸动画
	if not _near_player and not _focused:
		return
	_idle_t += delta
	if rig != null:
		rig.update_motion(delta, 0.0, false, 0.0)
	if _focus_ring != null and _focus_ring.visible:
		_focus_ring.rotation.y += delta * 1.8
