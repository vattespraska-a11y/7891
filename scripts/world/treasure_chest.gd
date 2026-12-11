class_name TreasureChest
extends Node3D
## 隐蔽江湖秘匣（写实古木铜锁宝箱 GLB，藏于荒僻崖隅竹根废祠后，绝无浮空发光球）。
## 平时隐匿于地形草石中，走近 4.5m 或施展「听风剑意 (F)」时显现标题指引。

var chest_id := ""
var region_id := ""
var title := "藏宝木匣"
var interact_label := "开启"
var reward_gold := 45
var reward_item := ""
var reward_item_count := 1
var reward_cultivation := 2
var flavor_text := ""
var player_ref: Node3D
var opened := false
var revealed := false

static var _chest_scene: PackedScene

static func clear_cache() -> void:
	_chest_scene = null

var _lid: Node3D
var _prompt: Label3D
var _title_lbl: Label3D

func setup(spec: Dictionary, player: Node3D) -> void:
	chest_id = str(spec.get("id", "chest"))
	region_id = str(spec.get("region", "village"))
	title = str(spec.get("title", "隐秘宝箱"))
	reward_gold = int(spec.get("gold", 45))
	reward_item = str(spec.get("item", ""))
	reward_item_count = int(spec.get("item_count", 1))
	reward_cultivation = int(spec.get("cultivation", 2))
	flavor_text = str(spec.get("text", "一尊藏在草石间的旧木匣，锁扣包浆沉实。"))
	player_ref = player

func _ready() -> void:
	_build()
	add_to_group("interactable")
	visible = true

func _build() -> void:
	var path := "res://assets/models/props/prop_relic_chest.glb"
	var prop: Node3D = null
	if ResourceLoader.exists(path):
		if _chest_scene == null:
			_chest_scene = load(path) as PackedScene
		if _chest_scene != null:
			prop = _chest_scene.instantiate() as Node3D
	if prop != null:
		prop.name = "ChestModel"
		for node: Node in prop.find_children("*", "MeshInstance3D", true, false):
			(node as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(prop)
		_lid = prop.find_child("ChestLid", true, false) as Node3D
	else:
		var wood := StandardMaterial3D.new()
		wood.albedo_color = Color("#543b24")
		wood.roughness = 0.85
		var body := MeshInstance3D.new()
		var bmesh := BoxMesh.new()
		bmesh.size = Vector3(0.72, 0.34, 0.44)
		body.mesh = bmesh
		body.material_override = wood
		body.position = Vector3(0.0, 0.17, 0.0)
		add_child(body)
		_lid = MeshInstance3D.new()
		var lmesh := BoxMesh.new()
		lmesh.size = Vector3(0.74, 0.10, 0.46)
		(_lid as MeshInstance3D).mesh = lmesh
		(_lid as MeshInstance3D).material_override = wood
		_lid.position = Vector3(0.0, 0.39, 0.0)
		add_child(_lid)

	_title_lbl = Label3D.new()
	_title_lbl.text = title
	_title_lbl.font = UiTheme.body_font()
	_title_lbl.font_size = 36
	_title_lbl.pixel_size = 0.0044
	_title_lbl.outline_size = 10
	_title_lbl.outline_modulate = Color(0.05, 0.03, 0.01, 0.88)
	_title_lbl.modulate = Color("#ffd97a")
	_title_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_title_lbl.position = Vector3(0.0, 0.96, 0.0)
	_title_lbl.visible = false
	add_child(_title_lbl)

	_prompt = Label3D.new()
	_prompt.text = "E · " + interact_label
	_prompt.font = UiTheme.body_font()
	_prompt.font_size = 42
	_prompt.pixel_size = 0.0050
	_prompt.outline_size = 12
	_prompt.outline_modulate = Color(0, 0, 0, 0.9)
	_prompt.modulate = Color("#ffe79e")
	_prompt.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_prompt.position = Vector3(0.0, 1.32, 0.0)
	_prompt.visible = false
	add_child(_prompt)

func reveal() -> void:
	if revealed:
		return
	revealed = true
	if _title_lbl != null and not opened:
		_title_lbl.visible = true

func sync_opened(is_opened: bool) -> void:
	opened = is_opened
	if opened:
		revealed = true
		if _lid != null:
			_lid.rotation_degrees.x = -58.0
		if _title_lbl != null:
			_title_lbl.visible = false
		if _prompt != null:
			_prompt.visible = false
		if is_in_group("interactable"):
			remove_from_group("interactable")

func set_prompt_visible(value: bool) -> void:
	if _prompt != null:
		_prompt.visible = value and not opened and visible

func _process(_delta: float) -> void:
	if opened:
		return
	if player_ref != null and is_instance_valid(player_ref):
		var d := player_ref.global_position.distance_to(global_position)
		var show := d <= 28.0
		if visible != show:
			visible = show
		if not revealed and d <= 4.5:
			reveal()
		if _title_lbl != null:
			_title_lbl.visible = (d <= 4.5 or revealed) and not opened
