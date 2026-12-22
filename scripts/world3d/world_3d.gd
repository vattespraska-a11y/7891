class_name ShanheWorld3D
extends Node3D
## 《山河剑行》3D 卡通角色 + HD-2D 质感开放世界协调器。
## 混合架构：
## - Type Object 静态配置：data/regions.json + data/world_config.json（WorldConfig）
## - 场景树组合装配：WorldGeometryBuilder 负责地形/水乡/演武场/地标与碰撞构建
## - 空间索引（AoI）：SpatialHashGrid 承载交互体邻域 O(1) 格网查询，_chunk_lookup 承载 O(1) 区块查询
## - 视口人群预算：CrowdLodScheduler 负责滞回防抖与先降级后升级的 LOD 分配

const PLAYER_SCENE := preload("res://scenes/player_3d.tscn")
const WorldConfig := preload("res://scripts/world3d/world_config.gd")
const GeometryBuilder := preload("res://scripts/world3d/world_geometry_builder.gd")
const CrowdLod := preload("res://scripts/world3d/crowd_lod_scheduler.gd")
const REGIONS_PATH := "res://data/regions.json"
const WORLD_HALF_M := 120.0

var climate := QingxiClimate.new()
var _village_ground: ShaderMaterial
var player: Player3D
var camera_rig: Hd2dCameraRig
var sun_light: DirectionalLight3D
var world_env: WorldEnvironment
var regions: Array = []
var roads: Array = []
var npcs: Dictionary = {}
var chests: Array = []
var active_realm := "village" # "village" | "cangwu" | "donghai"
var interactable_grid: SpatialHashGrid

var _chunk_lookup: Dictionary = {}
var _lod_budgets: Dictionary = {}
var _terrain_root: Node3D
var _landmarks_root: Node3D
var _entities_root: Node3D
var _crowd_root: Node3D
var _encounter_nodes: Array[EncounterNode3D] = []
var _lod_delay := 0.0

func _ready() -> void:
	interactable_grid = SpatialHashGrid.new(WorldConfig.cell_size_m())
	_lod_budgets = WorldConfig.lod_budgets()
	_load_regions_data()
	_setup_lighting_and_environment()

	_terrain_root = Node3D.new()
	_terrain_root.name = "TerrainHD2D"
	add_child(_terrain_root)

	_landmarks_root = Node3D.new()
	_landmarks_root.name = "LandmarksHD2D"
	add_child(_landmarks_root)

	_entities_root = Node3D.new()
	_entities_root.name = "Entities3D"
	add_child(_entities_root)

	_village_ground = GeometryBuilder.build_ground_and_regions(_terrain_root, regions, roads, WORLD_HALF_M)
	climate.name = "QingxiClimate"
	add_child(climate)
	climate.setup(self, _village_ground)
	GeometryBuilder.build_world_boundaries(self, WORLD_HALF_M)
	GeometryBuilder.build_jiangnan_water_village(_landmarks_root, climate)
	GeometryBuilder.build_martial_arena_terrace(_landmarks_root)
	GeometryBuilder.build_region_landmarks(_landmarks_root, regions, WORLD_HALF_M)

	player = PLAYER_SCENE.instantiate() as Player3D
	player.name = "Player3D"
	_entities_root.add_child(player)

	camera_rig = Hd2dCameraRig.new()
	camera_rig.name = "Hd2dCameraRig"
	add_child(camera_rig)
	camera_rig.target = player
	climate.start()

	_spawn_story_npcs()
	_spawn_ambient_npcs()
	_spawn_encounters()
	apply_state()
	camera_rig.snap_to_target()

func _load_regions_data() -> void:
	regions.clear()
	roads.clear()
	_chunk_lookup.clear()
	if not FileAccess.file_exists(REGIONS_PATH):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(REGIONS_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var d: Dictionary = parsed
	roads = d.get("roads", []) as Array
	for r_var: Variant in (d.get("regions", []) as Array):
		if typeof(r_var) != TYPE_DICTIONARY:
			continue
		var r: Dictionary = (r_var as Dictionary).duplicate(true)
		var ch: Array = r.get("chunk", [0, 0])
		var chunk_key := Vector2i(int(ch[0]), int(ch[1])) if ch.size() >= 2 else Vector2i.ZERO
		r["_chunk"] = chunk_key
		regions.append(r)
		_chunk_lookup[chunk_key] = r

## 显式在场景内建立太阳主光 + WorldEnvironment（绝不依赖编辑器预览光）
func _setup_lighting_and_environment() -> void:
	var preset := WorldConfig.realm("village")
	sun_light = DirectionalLight3D.new()
	sun_light.name = "WarmSunsetKeyLight"
	sun_light.rotation_degrees = preset["sun_rot_vec"] as Vector3
	sun_light.light_color = Color(str(preset["sun_color"]))
	sun_light.light_energy = float(preset["sun_energy"])
	sun_light.shadow_enabled = true
	sun_light.directional_shadow_max_distance = 58.0 if OS.has_feature("mobile") else 100.0
	sun_light.shadow_bias = 0.04
	add_child(sun_light)

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Hd2dMaterials.PAL_BG_SLATE
	sky_mat.sky_horizon_color = Hd2dMaterials.PAL_WARM_GREY
	sky_mat.ground_bottom_color = Hd2dMaterials.PAL_INK_SHADOW
	sky_mat.ground_horizon_color = Hd2dMaterials.PAL_WARM_GREY
	sky_mat.sun_angle_max = 28.0
	sky.sky_material = sky_mat
	env.sky = sky

	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Hd2dMaterials.PAL_BG_SLATE.lightened(float(preset["ambient_lighten"]))
	env.ambient_light_energy = float(preset["ambient_energy"])
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 0.94
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Color(str(preset["fog_color"]))
	env.fog_density = float(preset["fog_density"])
	env.fog_sky_affect = 0.30

	world_env = WorldEnvironment.new()
	world_env.name = "HD2DWorldEnvironment"
	world_env.environment = env
	add_child(world_env)

func add_box_mesh(parent_node: Node3D, node_name: String, sz: Vector3, pos: Vector3, mat: Material, with_collider: bool = false) -> MeshInstance3D:
	return GeometryBuilder.add_box_mesh(parent_node, node_name, sz, pos, mat, with_collider)

func register_interactable(node: Node3D) -> void:
	if node == null or interactable_grid == null:
		return
	interactable_grid.upsert(node, Vector2(node.position.x, node.position.z))

func unregister_interactable(node: Node3D) -> void:
	if node == null or interactable_grid == null:
		return
	interactable_grid.remove(node)

func _spawn_story_npcs() -> void:
	for spec_var: Variant in WorldConfig.story_npcs():
		var spec: Dictionary = spec_var as Dictionary
		var pt := str(spec["interact_point"])
		var n := Npc3D.new()
		n.name = "StoryNpc_" + pt.replace(".", "_")
		_entities_root.add_child(n)
		n.setup(spec)
		npcs[pt] = n
		register_interactable(n)

func story_npc_for_point(point: String) -> Npc3D:
	return npcs.get(point, null) as Npc3D

func _spawn_ambient_npcs() -> void:
	var npc_db := get_node_or_null("/root/NpcDB")
	if npc_db == null or not npc_db.has_method("generate"):
		return
	var all_list: Array = npc_db.call("generate") as Array
	var idx := 0
	for item_var: Variant in all_list:
		if typeof(item_var) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = item_var
		var rid := str(item.get("region", "village"))
		var raw_home: Variant = item.get("home", [-30.0, 30.0])
		var home_m := Vector2(-30.0, 30.0)
		if typeof(raw_home) == TYPE_ARRAY and (raw_home as Array).size() >= 2:
			home_m = Vector2(float(raw_home[0]), float(raw_home[1]))
		var n := Npc3D.new()
		n.name = "AmbientNpc_%02d" % idx
		_entities_root.add_child(n)
		n.setup({
			"id": str(item.get("id", "npc_%d" % idx)),
			"name": str(item.get("name", "江湖客")),
			"identity": str(item.get("identity", "villager")),
			"region": rid,
			"voice": str(item.get("personality", "plain")),
			"tint": str(item.get("tint", "#e0d8c8")),
			"home": home_m,
			"portrait": str(item.get("portrait", "")),
			"greetings": item.get("greetings", []),
			"idle_lines": item.get("idle_lines", []),
			"story": false,
		})
		npcs[n.npc_id] = n
		register_interactable(n)
		idx += 1

func _spawn_encounters() -> void:
	var enc_db := get_node_or_null("/root/EncounterDB")
	if enc_db == null or not enc_db.has_method("spawn_batch"):
		return
	if enc_db.has_signal("refreshed") and not enc_db.is_connected("refreshed", _on_encounters_refreshed):
		enc_db.connect("refreshed", _on_encounters_refreshed)
	_populate_encounters(enc_db)

func _on_encounters_refreshed() -> void:
	var enc_db := get_node_or_null("/root/EncounterDB")
	if enc_db == null or not is_inside_tree():
		return
	_populate_encounters(enc_db)

func _populate_encounters(enc_db: Node) -> void:
	for old_en in _encounter_nodes:
		if is_instance_valid(old_en):
			unregister_interactable(old_en)
			old_en.hide()
			old_en.remove_from_group("interactable")
			old_en.queue_free()
	_encounter_nodes.clear()
	var clock := get_node_or_null("/root/GameClock")
	var now_min := float(clock.get("game_minutes")) if clock != null else 0.0
	const SLOTS_PER_REGION := 2
	for region_index in regions.size():
		var r_var: Variant = regions[region_index]
		if typeof(r_var) != TYPE_DICTIONARY:
			continue
		var r: Dictionary = r_var
		var rid := str(r.get("id", ""))
		var tags: Array = r.get("tags", []) as Array
		if rid == "" or tags.is_empty():
			continue
		var pois: Array = r.get("pois", []) as Array
		var batch: Array = enc_db.call("spawn_batch", rid, tags, SLOTS_PER_REGION, now_min) as Array
		for bi in batch.size():
			var slot := region_index * SLOTS_PER_REGION + bi
			var enc: Dictionary = batch[bi] as Dictionary
			var ch: Vector2i = r.get("_chunk", Vector2i.ZERO)
			var pos_m := Vector2(-WORLD_HALF_M + float(ch.x) * 60.0 + 30.0, -WORLD_HALF_M + float(ch.y) * 60.0 + 30.0)
			if not pois.is_empty():
				var pick: Variant = pois[bi % pois.size()]
				if typeof(pick) == TYPE_ARRAY and (pick as Array).size() >= 2:
					pos_m = Vector2(float(pick[0]), float(pick[1])) + Vector2(float((bi % 2) * 2 - 1) * 3.5, float((slot % 3) - 1) * 2.5)
			var en := EncounterNode3D.new()
			en.name = "Encounter3D_%02d" % slot
			_entities_root.add_child(en)
			en.setup(enc, pos_m)
			_encounter_nodes.append(en)
			register_interactable(en)

func apply_state() -> void:
	var gs := get_node_or_null("/root/GameState")
	if player != null:
		var sp := Vector2(-30.0, 44.0)
		if gs != null:
			var gp: Vector3 = gs.get("player_position") as Vector3
			sp = Vector2(gp.x, gp.z)
		player.teleport_meters(sp)
	for npc_id: String in npcs:
		var n := npcs[npc_id] as Npc3D
		if n != null and n.is_story() and n.interact_point != "" and gs != null and gs.has_method("is_point_visible"):
			n.visible = bool(gs.call("is_point_visible", n.interact_point))

func switch_realm(realm_id: String) -> String:
	active_realm = realm_id
	var preset := WorldConfig.realm(realm_id)
	var env := world_env.environment if world_env != null else null
	if sun_light != null:
		sun_light.light_color = Color(str(preset["sun_color"]))
		sun_light.light_energy = float(preset["sun_energy"])
		sun_light.rotation_degrees = preset["sun_rot_vec"] as Vector3
	if env != null:
		env.ambient_light_color = Hd2dMaterials.PAL_BG_SLATE.lightened(float(preset["ambient_lighten"]))
		env.ambient_light_energy = float(preset["ambient_energy"])
		env.fog_light_color = Color(str(preset["fog_color"]))
		env.fog_density = float(preset["fog_density"])
	player.teleport_meters(preset["spawn_vec"] as Vector2)
	if camera_rig != null:
		camera_rig.snap_to_target()
	return str(preset["label"])

func region_at_player() -> Dictionary:
	if player == null or regions.is_empty():
		return {"id": "village", "name": "青溪村"}
	var pm := player.get_position_meters()
	var cx := clampi(int(floor((pm.x + WORLD_HALF_M) / 60.0)), 0, 3)
	var cy := clampi(int(floor((pm.y + WORLD_HALF_M) / 60.0)), 0, 3)
	var key := Vector2i(cx, cy)
	if _chunk_lookup.has(key):
		return _chunk_lookup[key] as Dictionary
	return regions[0] as Dictionary

static func _is_active_interactable(node: Variant) -> bool:
	if not (node is Node3D):
		return false
	var n3 := node as Node3D
	if n3.is_queued_for_deletion() or not n3.visible:
		return false
	if n3 is EncounterNode3D and (n3 as EncounterNode3D).used:
		return false
	return true

func query_interactables_in_radius(center_xz: Vector2, radius: float) -> Array:
	if interactable_grid == null:
		return []
	return interactable_grid.query_radius(center_xz, radius, _is_active_interactable)

func find_nearest_interactable(max_meters: float = 3.6) -> Node3D:
	if player == null or interactable_grid == null:
		return null
	var ppos := Vector2(player.global_position.x, player.global_position.z)
	return interactable_grid.query_nearest(ppos, max_meters, _is_active_interactable) as Node3D

## 评审必拍图 #3 辅助：在演武场生成 20 名红蓝对阵弟子，验证多人同屏剪影与队色可读性
func spawn_arena_crowd_preview(center_m: Vector2 = Vector2(30.0, 18.0)) -> int:
	if _crowd_root != null and is_instance_valid(_crowd_root):
		for existing in _crowd_root.get_children():
			if existing is Node3D:
				unregister_interactable(existing as Node3D)
		_crowd_root.queue_free()
	_crowd_root = Node3D.new()
	_crowd_root.name = "ArenaCrowdPreview"
	add_child(_crowd_root)
	var count := 0
	for i in range(20):
		var is_blue := i < 10
		var idx := i if is_blue else (i - 10)
		var col_i := idx % 5
		var row_i := int(idx / 5)
		var sx := (-8.4 + float(row_i) * 3.4 + (float(col_i % 2) * 0.7 - 0.35)) if is_blue else (8.4 - float(row_i) * 3.4 - (float(col_i % 2) * 0.7 - 0.35))
		var sz := -6.2 + float(col_i) * 2.9 + (float(row_i) * 0.7 - 0.35)
		var f := Npc3D.new()
		f.name = "ArenaFighter_%02d" % i
		_crowd_root.add_child(f)
		f.setup({
			"id": "fighter_%02d" % i,
			"name": "",
			"identity": "team_blue" if is_blue else "team_red",
			"palette_key": "team_blue" if is_blue else "team_red",
			"region": "gate",
			"home": center_m + Vector2(sx, sz),
			"yaw_deg": -90.0 if is_blue else 90.0,
			"hide_label": true,
			"story": false,
		})
		register_interactable(f)
		count += 1
	return count

func _process(delta: float) -> void:
	_lod_delay -= delta
	if _lod_delay <= 0.0:
		_lod_delay = float(_lod_budgets.get("interval_s", 0.2))
		update_crowd()

func update_crowd() -> void:
	if camera_rig == null:
		return
	CrowdLod.update_viewport_crowd(
		get_tree().get_nodes_in_group("adaptive_characters"),
		get_viewport(),
		camera_rig.camera,
		int(_lod_budgets.get("visitors", 2)),
		int(_lod_budgets.get("residents", 3)),
		float(_lod_budgets.get("hysteresis_m", 0.4))
	)
