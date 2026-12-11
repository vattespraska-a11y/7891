class_name EncounterNode
extends Node3D
## 写实隐秘机缘实体：
## - 不再用浮空光团和地面霓虹环；根据机缘类型加载真实 PBR 3D 器物
##   （山野草药丛 / 残损古碑 / 岩隙剑石 / 古木暗匣 / 散落竹简 / 矿石古炉）。
## - 标题只在走近 4.2m 或触发「听风剑意 (F)」时短暂显现，真正隐藏于山水角落。

var record: Dictionary = {}
var region_id := ""
var display_title := ""
var interact_label := "察看"
var player_ref: Node3D
var used := false

static var _prop_cache: Dictionary = {}

static func clear_cache() -> void:
	_prop_cache.clear()

var _prop_root: Node3D
var _glint: MeshInstance3D
var _title_label: Label3D
var _prompt: Label3D
var _t := 0.0
var _base_y := 0.0
var _near := false
var _hint_until := -1.0

func setup(enc_record: Dictionary, region: String, player: Node3D) -> void:
	record = enc_record
	region_id = region
	player_ref = player
	var payload: Dictionary = record.get("payload", {})
	display_title = str(payload.get("title", "机缘"))
	interact_label = str(payload.get("prompt", "察看"))
	_base_y = position.y

func is_encounter() -> bool:
	return true

func rarity() -> String:
	return str(record.get("rarity", "common"))

func reveal_hint(duration: float = 8.0) -> void:
	_hint_until = maxf(_hint_until, _t + duration)

func _ready() -> void:
	_t = float(abs(hash(str(record.get("id", ""))))) * 0.0001
	add_to_group("interactable")
	_build()

func _pick_prop_path() -> String:
	var payload: Dictionary = record.get("payload", {})
	var item := str(payload.get("item", ""))
	var kind := str(record.get("kind", "event"))
	var title := display_title
	if item in ["herb", "herb_rare", "bamboo_leaf", "moss", "cypress_seed"]:
		return "res://assets/models/props/prop_herb_cluster.glb"
	if kind == "lore" or "碑" in title or "经" in title or "刻" in title or "像" in title:
		return "res://assets/models/props/prop_ancient_stele.glb"
	if kind == "combat" or "剑" in title or "刀" in title or "风" in title:
		return "res://assets/models/props/prop_sword_stone.glb"
	if "匣" in title or "盒" in title or "格" in title or "层" in title or "犁" in title or "藏" in title:
		return "res://assets/models/props/prop_relic_chest.glb"
	if "page" in item or "manual" in item or "页" in title or "谱" in title or "简" in title:
		return "res://assets/models/props/prop_scroll_bundle.glb"
	return "res://assets/models/props/prop_ore_cairn.glb"

func _build() -> void:
	var prop_path := _pick_prop_path()
	if ResourceLoader.exists(prop_path):
		if not _prop_cache.has(prop_path):
			_prop_cache[prop_path] = load(prop_path)
		var packed := _prop_cache[prop_path] as PackedScene
		if packed != null:
			_prop_root = packed.instantiate() as Node3D
	if _prop_root == null:
		_prop_root = Node3D.new()
		var fallback := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.45, 0.36, 0.45)
		fallback.mesh = box
		var fmat := StandardMaterial3D.new()
		fmat.albedo_color = Color("#5b564e")
		fmat.roughness = 0.92
		fallback.material_override = fmat
		fallback.position.y = 0.18
		_prop_root.add_child(fallback)
	_prop_root.name = "PhysicalProp"
	var yaw := fmod(float(abs(hash(str(record.get("id", ""))))) * 0.137, TAU)
	_prop_root.rotation.y = yaw
	for node: Node in _prop_root.find_children("*", "MeshInstance3D", true, false):
		(node as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	add_child(_prop_root)

	# 稀有/传世机缘仅在极近距离或剑意感知时有极克制的微尘微光，平时宛如山石器物本身。
	if rarity() in ["rare", "legendary"]:
		_glint = MeshInstance3D.new()
		var sp := SphereMesh.new()
		sp.radius = 0.025
		sp.height = 0.05
		sp.radial_segments = 6
		sp.rings = 3
		_glint.mesh = sp
		var gcol := Color("#ffe08e") if rarity() == "legendary" else Color("#d2e8cf")
		var gmat := StandardMaterial3D.new()
		gmat.albedo_color = Color(gcol.r, gcol.g, gcol.b, 0.72)
		gmat.emission_enabled = true
		gmat.emission = gcol
		gmat.emission_energy_multiplier = 1.2
		gmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		gmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glint.material_override = gmat
		_glint.position = Vector3(0.0, 0.58, 0.0)
		_glint.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_glint.visible = false
		add_child(_glint)

	_title_label = Label3D.new()
	_title_label.name = "Title"
	_title_label.text = display_title
	_title_label.font = UiTheme.body_font()
	_title_label.font_size = 36
	_title_label.pixel_size = 0.0044
	_title_label.outline_size = 10
	_title_label.outline_modulate = Color(0, 0, 0, 0.85)
	_title_label.modulate = _rarity_color()
	_title_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_title_label.position = Vector3(0.0, 1.38, 0.0)
	_title_label.visible = false
	add_child(_title_label)

	_prompt = Label3D.new()
	_prompt.name = "Prompt"
	_prompt.text = "E · " + interact_label
	_prompt.font = UiTheme.body_font()
	_prompt.font_size = 42
	_prompt.pixel_size = 0.0050
	_prompt.outline_size = 12
	_prompt.outline_modulate = Color(0, 0, 0, 0.9)
	_prompt.modulate = Color(0.96, 0.84, 0.55, 1.0)
	_prompt.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_prompt.position = Vector3(0.0, 1.74, 0.0)
	_prompt.visible = false
	add_child(_prompt)

func _rarity_color() -> Color:
	match rarity():
		"legendary":
			return Color("#ffd37a")
		"rare":
			return Color("#cce6c8")
	return Color("#ece6da")

func _process(delta: float) -> void:
	if used:
		return
	_t += delta
	if player_ref != null and is_instance_valid(player_ref):
		var d := player_ref.global_position.distance_to(global_position)
		var show := d <= 26.0
		if visible != show:
			visible = show
		if not show:
			return
		var hinted := _t < _hint_until
		var near_title := (d < 4.2 or hinted) and not used
		if _near != near_title:
			_near = near_title
			_title_label.visible = near_title
		if _glint != null:
			var show_glint := d < 6.5 or hinted
			_glint.visible = show_glint
			if show_glint:
				_glint.position.y = 0.58 + sin(_t * 2.2) * 0.06
				_glint.position.x = cos(_t * 1.4) * 0.14

func set_prompt_visible(value: bool) -> void:
	if _prompt != null:
		_prompt.visible = value and not used

func mark_used() -> void:
	used = true
	remove_from_group("interactable")
	if _glint != null:
		_glint.visible = false
	if _prompt != null:
		_prompt.visible = false
	if _title_label != null:
		_title_label.visible = false
