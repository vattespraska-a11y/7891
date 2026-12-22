class_name EncounterNode3D
extends Node3D
## 《山河剑行》3D+HD-2D 开放世界动态机缘实体（兼容 EncounterDB 与 Main 互动闭环）。

var encounter_data: Dictionary = {}
var used: bool = false

var _visual_root: Node3D
var _aura_ring: MeshInstance3D
var _label: Label3D
var _bob_t: float = 0.0
var _sleep_acc: float = 0.0
var _near_player: bool = true

func setup(data: Dictionary, pos_m: Vector2) -> void:
	encounter_data = data.duplicate(true)
	used = false
	position = Vector3(pos_m.x, 0.0, pos_m.y)
	if not is_in_group("interactable"):
		add_to_group("interactable")

	_visual_root = Node3D.new()
	_visual_root.name = "EncounterVisual"
	add_child(_visual_root)

	var kind := str(encounter_data.get("kind", "event"))
	# 显示分类与奖励类型分离，文案改动不影响模型选择。
	if kind == "item":
		if encounter_data.get("id") in ["enc.village.legend", "enc.cliff.legend"]:
			kind = "beacon"
		elif payload().get("item") in ["herb", "herb_rare", "bamboo_leaf", "moss", "cypress_seed"]:
			kind = "herb"
		else:
			kind = "treasure"
	var rar := rarity()
	var aura_col := Color("#ffd278") if rar == "legendary" else (Color("#78e4be") if rar == "rare" else Color("#98d2b8"))
	if kind == "combat":
		aura_col = Color("#e85d54")

	if kind == "combat":
		# 江湖战旗 / 界桩
		if not _try_add_prop_glb("prop_combat_flag", "CombatFlag", Vector3.ZERO, "tile_wood_pillar"):
			var pole := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.04
			cm.bottom_radius = 0.05
			cm.height = 1.9
			cm.radial_segments = 6
			pole.mesh = cm
			pole.position = Vector3(0.0, 0.95, 0.0)
			pole.material_override = Hd2dMaterials.make_world_material("tile_wood_pillar", Color.WHITE, 32.0)
			_visual_root.add_child(pole)

			var flag := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.75, 0.50, 0.06)
			flag.mesh = bm
			flag.position = Vector3(0.38, 1.55, 0.0)
			flag.material_override = Hd2dMaterials.make_toon_material(Color("#b83a34"), 0.8, 0.1, 0.3)
			_visual_root.add_child(flag)
	elif kind == "beacon":
		# 归鸟衔谱、云海剑影不在箱内，用收束的金光标示。
		var beacon := MeshInstance3D.new()
		beacon.name = "LegendBeacon"
		var beam := CylinderMesh.new()
		beam.bottom_radius = 0.21
		beam.top_radius = 0.045
		beam.height = 1.55
		beam.radial_segments = 8
		beacon.mesh = beam
		var glow := StandardMaterial3D.new()
		glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		glow.albedo_color = Color(aura_col, 0.56)
		beacon.material_override = glow
		beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		beacon.position.y = 0.82
		beacon.visibility_range_end = 54.0
		_visual_root.add_child(beacon)
	elif kind == "herb" or kind == "treasure":
		# 灵草簇或木匣
		var prop_name := "prop_herb_cluster" if kind == "herb" else "prop_treasure_chest"
		var prop_node := "HerbCluster" if kind == "herb" else "TreasureChest"
		if not _try_add_prop_glb(prop_name, prop_node, Vector3.ZERO, "tile_wood_pillar"):
			var box := MeshInstance3D.new()
			var bm2 := BoxMesh.new()
			bm2.size = Vector3(0.68, 0.46, 0.48)
			box.mesh = bm2
			box.position = Vector3(0.0, 0.23, 0.0)
			box.material_override = Hd2dMaterials.make_world_material(
				"tile_foliage_pixel" if kind == "herb" else "tile_wood_pillar",
				Color("#8ee49e") if kind == "herb" else Color("#d8a864"),
				32.0
			)
			_visual_root.add_child(box)
	else:
		# 优先挂载真实 Blender 青石剑碑 GLB
		var stele_scene := Hd2dMaterials.load_glb_scene("wuxia_stone_stele")
		if stele_scene != null:
			var inst := stele_scene.instantiate()
			inst.name = "SteleGLB"
			inst.scale = Vector3(0.45, 0.45, 0.45)
			_visual_root.add_child(inst)
			Hd2dMaterials.apply_hd2d_to_glb(inst, "tile_stone_flag", Color("#dce2de"))
		else:
			var stone := MeshInstance3D.new()
			var bm3 := BoxMesh.new()
			bm3.size = Vector3(0.56, 1.45, 0.24)
			stone.mesh = bm3
			stone.position = Vector3(0.0, 0.72, 0.0)
			stone.material_override = Hd2dMaterials.make_world_material("tile_stone_flag", Color.WHITE, 32.0)
			_visual_root.add_child(stone)

	# 地面微光圈（不投阴影）
	_aura_ring = MeshInstance3D.new()
	_aura_ring.name = "AuraRing"
	_aura_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var tm := TorusMesh.new()
	tm.inner_radius = 0.56
	tm.outer_radius = 0.70
	tm.rings = 16
	tm.ring_segments = 6
	_aura_ring.mesh = tm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = aura_col
	_aura_ring.material_override = mat
	_aura_ring.position = Vector3(0.0, 0.06, 0.0)
	add_child(_aura_ring)

	_label = Label3D.new()
	_label.name = "EncounterLabel"
	_label.text = title()
	_label.position = Vector3(0.0, 2.05, 0.0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.pixel_size = 0.0075
	_label.font_size = 32
	_label.outline_size = 8
	_label.modulate = aura_col
	_label.outline_modulate = Color("#14191f")
	_label.visibility_range_end = 40.0
	add_child(_label)
	for child in find_children("*", "GeometryInstance3D", true, false):
		var gi := child as GeometryInstance3D
		if gi != null and gi != _label:
			gi.visibility_range_end = 54.0

## 优先挂载 Blender 产出的道具 GLB；文件缺失时返回 false 让调用方回退到 primitive。
func _try_add_prop_glb(glb_name: String, node_name: String, offset: Vector3, fallback_tex: String) -> bool:
	var packed := Hd2dMaterials.load_glb_scene(glb_name)
	if packed == null:
		return false
	var inst := packed.instantiate() as Node3D
	if inst == null:
		return false
	inst.name = node_name
	inst.position = offset
	_visual_root.add_child(inst)
	Hd2dMaterials.apply_hd2d_to_glb(inst, fallback_tex, Color.WHITE)
	for child in inst.find_children("*", "GeometryInstance3D", true, false):
		var gi := child as GeometryInstance3D
		if gi != null:
			gi.visibility_range_end = 54.0
	return true

func title() -> String:
	return str(payload().get("title", encounter_data.get("title", "江湖机缘")))

func prompt() -> String:
	var p := str(payload().get("prompt", encounter_data.get("prompt", "")))
	return p if p != "" else ("探察 · " + title())

func rarity() -> String:
	return str(encounter_data.get("rarity", "common"))

func payload() -> Dictionary:
	var p: Variant = encounter_data.get("payload", {})
	return p as Dictionary if typeof(p) == TYPE_DICTIONARY else {}

func mark_used() -> void:
	used = true
	visible = false

func set_focused(f: bool) -> void:
	if _aura_ring != null:
		_aura_ring.scale = Vector3.ONE * (1.28 if f else 1.0)

func _process(delta: float) -> void:
	if used or not visible:
		return
	_sleep_acc += delta
	if _sleep_acc >= 0.35:
		_sleep_acc = 0.0
		var gs := get_node_or_null("/root/GameState")
		if gs != null:
			var gp: Vector3 = gs.get("player_position") as Vector3
			var dx := gp.x - global_position.x
			var dz := gp.z - global_position.z
			_near_player = (dx * dx + dz * dz) <= 1300.0
	if not _near_player:
		return
	_bob_t += delta
	if _aura_ring != null:
		_aura_ring.rotation.y += delta * 1.4
	if _label != null:
		_label.position.y = 2.05 + sin(_bob_t * 2.4) * 0.08
