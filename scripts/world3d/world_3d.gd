class_name ShanheWorld3D
extends Node3D
## 《山河剑行》3D 卡通角色 + HD-2D 质感开放世界（方向 3 正式落地实现）。
## - 16 个 60m×60m 区块（240m×240m）由 data/regions.json 驱动，与既有米制存档 100% 兼容；
## - 全部建筑/地砖/崖石/树冠统一采用 32 px/m 最近邻点阵材质（hd2d_world_pixel.gdshader），消除 mixels；
## - 实装暖夕照主光 + 冷环境光 + AgX 色调映射 + 薄雾空气透视（三渲染器均有效）；
## - 保留全部 13 个剧情点、18 名散人 NPC（NpcDB）与全 16 区动态机缘（EncounterDB）。

const PLAYER_SCENE := preload("res://scenes/player_3d.tscn")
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

var _terrain_root: Node3D
var _landmarks_root: Node3D
var _entities_root: Node3D
var _crowd_root: Node3D
var _encounter_nodes: Array[EncounterNode3D] = []

func _ready() -> void:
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

	_build_ground_and_regions()
	climate.name = "QingxiClimate"
	add_child(climate)
	climate.setup(self,_village_ground)
	_build_world_boundaries()
	_build_jiangnan_water_village()
	_build_martial_arena_terrace()
	_build_region_landmarks()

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
		r["_chunk"] = Vector2i(int(ch[0]), int(ch[1])) if ch.size() >= 2 else Vector2i.ZERO
		regions.append(r)

## 显式在场景内建立太阳主光 + WorldEnvironment（符合 godot-3d-essentials，绝不依赖编辑器预览光）
func _setup_lighting_and_environment() -> void:
	sun_light = DirectionalLight3D.new()
	sun_light.name = "WarmSunsetKeyLight"
	# 风格锚点 v1：左上暖色主光（-135° 偏航从屏幕左上照向右下，投影整齐落向右下方）
	sun_light.rotation_degrees = Vector3(-42.0, -135.0, 0.0)
	sun_light.light_color = Color("#e8d0a8")    # 低饱和暖沙主光，贴合 #CFBA92 暖调
	sun_light.light_energy = 1.15               # [PLACEHOLDER · 需真机复核]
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

	# 风格锚点 v1：冷色环境光（背景深蓝灰 #3A464A），统一冷阴影、无彩色阴影
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Hd2dMaterials.PAL_BG_SLATE.lightened(0.22)
	env.ambient_light_energy = 0.48             # [PLACEHOLDER]
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 0.94
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = Color("#8f9c96")
	env.fog_density = 0.0038                    # [PLACEHOLDER · 薄雾空气透视，保持四边与中心等亮]
	env.fog_sky_affect = 0.30

	world_env = WorldEnvironment.new()
	world_env.name = "HD2DWorldEnvironment"
	world_env.environment = env
	add_child(world_env)

func _build_ground_and_regions() -> void:
	# 连续 3D 地面碰撞体（使用显式 BoxShape3D 避开 Jolt 4.7 WorldBoundaryShape3D 符号与范围限制）
	var ground_body := StaticBody3D.new()
	ground_body.name = "GroundCollider3D"
	ground_body.collision_layer = 2 # layer_2: world
	ground_body.collision_mask = 0
	var gcol := CollisionShape3D.new()
	var gbox := BoxShape3D.new()
	gbox.size = Vector3(WORLD_HALF_M * 2.0 + 40.0, 2.0, WORLD_HALF_M * 2.0 + 40.0)
	gcol.shape = gbox
	gcol.position = Vector3(0.0, -1.0, 0.0)
	ground_body.add_child(gcol)
	_terrain_root.add_child(ground_body)

	# 16 个 60m×60m 区块地面网格，按区域特征分配统一 32 px/m 点阵贴图
	for r_var: Variant in regions:
		if typeof(r_var) != TYPE_DICTIONARY:
			continue
		var r: Dictionary = r_var
		var ch: Vector2i = r.get("_chunk", Vector2i.ZERO)
		var feat := str(r.get("feature", ""))
		var cx := -WORLD_HALF_M + float(ch.x) * 60.0 + 30.0
		var cz := -WORLD_HALF_M + float(ch.y) * 60.0 + 30.0
		var tex_name := "tile_grass_meadow"
		var tint := Color("#d8e0cc")
		match feat:
			"village":
				tex_name = "tile_grass_meadow"
				tint = Color("#dde0cf")
			"gate":
				tex_name = "tile_stone_flag"
				tint = Color("#dadad2")
			"cliff", "shrine":
				tex_name = "tile_cliff_rock"
				tint = Color("#cfd4d2")
			"road", "mountain_road":
				tex_name = "tile_earth_road"
				tint = Color("#e0d8c6")
			"bamboo":
				tex_name = "tile_grass_meadow"
				tint = Color("#bfd4b6")
		var patch := MeshInstance3D.new()
		patch.name = "Chunk_%s_%d_%d" % [str(r.get("id", "r")), ch.x, ch.y]
		var pm := PlaneMesh.new()
		pm.size = Vector2(60.0, 60.0)
		patch.mesh = pm
		patch.position = Vector3(cx, 0.0, cz)
		patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		patch.material_override = Hd2dMaterials.make_world_material(tex_name, tint, 32.0, true)
		if feat == "village":
			_village_ground = patch.material_override.duplicate()
			patch.material_override = _village_ground
		_terrain_root.add_child(patch)

	# 官道土石路网（稍抬高 0.03m 防止 Z-fighting）
	var road_mat := Hd2dMaterials.make_world_material("tile_earth_road", Color("#ede2cc"), 32.0, true)
	var r_idx := 0
	for road_var: Variant in roads:
		if typeof(road_var) != TYPE_ARRAY:
			continue
		var pts: Array = road_var as Array
		for i in range(pts.size() - 1):
			var p0: Variant = pts[i]
			var p1: Variant = pts[i + 1]
			if typeof(p0) != TYPE_ARRAY or typeof(p1) != TYPE_ARRAY:
				continue
			var a := Vector3(float(p0[0]), 0.03, float(p0[1]))
			var b := Vector3(float(p1[0]), 0.03, float(p1[1]))
			var diff := b - a
			var seg_len := diff.length()
			if seg_len < 0.2:
				continue
			var seg := MeshInstance3D.new()
			seg.name = "RoadSeg_%d_%d" % [r_idx, i]
			var bm := BoxMesh.new()
			bm.size = Vector3(4.2, 0.06, seg_len + 1.0)
			seg.mesh = bm
			seg.position = (a + b) * 0.5
			seg.rotation.y = atan2(diff.x, diff.z)
			seg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			seg.material_override = road_mat
			_terrain_root.add_child(seg)
		r_idx += 1

func _build_world_boundaries() -> void:
	var walls := StaticBody3D.new()
	walls.name = "WorldBounds3D"
	walls.collision_layer = 2
	walls.collision_mask = 0
	add_child(walls)
	var thick := 4.0
	var span := WORLD_HALF_M * 2.0 + thick * 2.0
	var defs := [
		[Vector3(0.0, 4.0, -WORLD_HALF_M - thick * 0.5), Vector3(span, 8.0, thick)],
		[Vector3(0.0, 4.0, WORLD_HALF_M + thick * 0.5), Vector3(span, 8.0, thick)],
		[Vector3(-WORLD_HALF_M - thick * 0.5, 4.0, 0.0), Vector3(thick, 8.0, span)],
		[Vector3(WORLD_HALF_M + thick * 0.5, 4.0, 0.0), Vector3(thick, 8.0, span)],
	]
	for d: Array in defs:
		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = d[1] as Vector3
		col.shape = box
		col.position = d[0] as Vector3
		walls.add_child(col)

## 青溪村（默认出生点 (-30, 44) 附近）：对齐《江南水乡场景.png》气质
## 含像素水渠、拱形石桥 GLB、白墙黛瓦江南民居、客栈 GLB、乌篷船、暖灯笼与柳树
func _build_jiangnan_water_village() -> void:
	var root_v := Node3D.new()
	root_v.name = "JiangnanVillage"
	_landmarks_root.add_child(root_v)

	var mat_stone := Hd2dMaterials.make_world_material("tile_stone_flag", Color("#ded3b9"), 32.0, true)
	var mat_wall := Hd2dMaterials.make_world_material("tile_white_wall", Color("#e8e1ce"), 32.0, true)
	var mat_roof := Hd2dMaterials.make_world_material("tile_dark_roof", Color("#9ca4a8"), 32.0, true)
	var mat_wood := Hd2dMaterials.make_world_material("tile_wood_pillar", Color("#b89c82"), 32.0, true)


	# 青溪村西岸石板主广场（X ∈ [-41, -19.2]，与西桥头平齐无缝衔接）
	var sq := _add_box_mesh(root_v, "VillageSquare", Vector3(22.0, 0.06, 24.0), Vector3(-30.2, 0.03, 41.0), mat_stone)
	sq.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 运河东岸石板接驳坪（X ∈ [-11.8, -1.8]，从东桥头顺滑接通古亭与东岸民居）
	var east_sq := _add_box_mesh(root_v, "VillageEastLanding", Vector3(10.0, 0.06, 24.0), Vector3(-6.8, 0.03, 41.0), mat_stone)
	east_sq.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# 江南运河水渠（横贯青溪村东侧，X ∈ [-18.9, -12.1]，宽 6.8m）
	var water := MeshInstance3D.new()
	water.name = "QingxiCanalWater"
	var wplane := PlaneMesh.new()
	wplane.size = Vector2(6.8, 56.0)
	water.mesh = wplane
	water.position = Vector3(-15.5, 0.06, 40.0)
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.material_override = Hd2dMaterials.make_water_material()
	root_v.add_child(water)

	# 运河两岸青石驳岸与挡水碰撞（在桥口 Z ∈ [39.0, 43.0] 精准留空，其余全段挡水不可踩水而过）
	_add_box_mesh(root_v, "BankWestNorth", Vector3(1.4, 0.30, 27.0), Vector3(-19.5, 0.15, 25.5), mat_stone)
	_add_box_mesh(root_v, "BankWestSouth", Vector3(1.4, 0.30, 25.0), Vector3(-19.5, 0.15, 55.5), mat_stone)
	_add_box_mesh(root_v, "BankEastNorth", Vector3(1.4, 0.30, 27.0), Vector3(-11.5, 0.15, 25.5), mat_stone)
	_add_box_mesh(root_v, "BankEastSouth", Vector3(1.4, 0.30, 25.0), Vector3(-11.5, 0.15, 55.5), mat_stone)
	# 隐形挡水围栏碰撞体（高 3m，彻底阻止玩家掉入/穿过水渠，仅可经石拱桥东西往来）
	_add_static_box_collider(root_v, "CanalWallWestNorth", Vector3(1.2, 3.0, 27.0), Vector3(-19.0, 1.5, 25.5))
	_add_static_box_collider(root_v, "CanalWallWestSouth", Vector3(1.2, 3.0, 25.0), Vector3(-19.0, 1.5, 55.5))
	_add_static_box_collider(root_v, "CanalWallEastNorth", Vector3(1.2, 3.0, 27.0), Vector3(-12.0, 1.5, 25.5))
	_add_static_box_collider(root_v, "CanalWallEastSouth", Vector3(1.2, 3.0, 25.0), Vector3(-12.0, 1.5, 55.5))

	# 青溪石拱桥 GLB（桥身原生沿 X 轴 7.6m，0° 东西横跨运河！1.45× 达 11.02m，两端各稳稳接入东西两岸 2.1m）
	_place_glb(root_v, "wuxia_stone_bridge", Vector3(-15.5, 0.0, 41.0), Vector3(0, 0, 0), 1.45, "tile_stone_flag", Color("#e6e2d6"), "none")
	_add_bridge_walkway_collider(root_v, Vector3(-15.5, 0.0, 41.0), 1.45)

	# 乌篷船两艘（停泊在石桥南/北水面）
	_build_wupeng_boat(root_v, Vector3(-15.8, 0.14, 49.0), 8.0, mat_wood, mat_roof)
	_build_wupeng_boat(root_v, Vector3(-14.6, 0.14, 32.5), -12.0, mat_wood, mat_roof)

	# 二层江湖客栈 GLB（广场西北侧，自动挂实体外墙碰撞，且为周伯留出前院空间）
	_place_glb(root_v, "wuxia_inn", Vector3(-42.5, 0.02, 29.0), Vector3(0, 18, 0), 1.35, "tile_white_wall", Color("#f2ece0"), "solid_box")
	# 重檐八角古亭 GLB（运河东岸东北角赏水，带实体碰撞）
	_place_glb(root_v, "wuxia_octagonal_pavilion", Vector3(-4.5, 0.02, 33.0), Vector3(0, 0, 0), 1.15, "tile_wood_pillar", Color("#ece2d0"), "solid_box")

	# 模块化白墙黛瓦江南民居（形成沿河天际线，均带实体墙体碰撞）
	_build_jiangnan_house(root_v, "HouseNorthA", Vector3(-26.5, 0.0, 25.5), Vector3(8.5, 4.4, 5.8), 0.0, mat_wall, mat_roof, mat_wood)
	_build_jiangnan_house(root_v, "HouseEastA", Vector3(-3.8, 0.0, 47.5), Vector3(7.5, 4.0, 5.4), -90.0, mat_wall, mat_roof, mat_wood)
	_build_jiangnan_house(root_v, "HouseWestB", Vector3(-44.0, 0.0, 46.5), Vector3(7.0, 3.8, 5.4), 90.0, mat_wall, mat_roof, mat_wood)

	# 沿河柳树/绿树（与建筑同 32 px/m 点阵树冠 + 实体树干碰撞）
	for t_pos: Vector3 in [
		Vector3(-21.0, 0.0, 34.5),
		Vector3(-20.8, 0.0, 47.5),
		Vector3(-9.8, 0.0, 50.5),
		Vector3(-36.5, 0.0, 50.0),
	]:
		climate.plant(t_pos)
		_add_static_box_collider(root_v,"TreeTrunkCollider_%d" % root_v.get_child_count(),
			Vector3(0.65,2.2,0.65),t_pos + Vector3.UP*1.1)

	# 暖黄灯笼点光源（严格控在 3 盏以内以保障 Mobile/Compatibility 帧率）
	for l_pos: Vector3 in [
		Vector3(-19.5, 2.3, 39.2),
		Vector3(-35.5, 2.6, 34.5),
		Vector3(-11.5, 2.3, 42.8),
	]:
		_add_lantern(root_v, l_pos)

## 苍梧演武场（对齐《演武场场景.png》：石板方坪 + 围墙角楼 + 兵器架 + 战旗 + 统一像素崖石）
func _build_martial_arena_terrace() -> void:
	var root_a := Node3D.new()
	root_a.name = "MartialArenaTerrace"
	_landmarks_root.add_child(root_a)

	var center := Vector3(30.0, 0.0, 18.0)
	var mat_stone := Hd2dMaterials.make_world_material("tile_stone_flag", Color("#e2d6bc"), 32.0, true)
	var mat_wall := Hd2dMaterials.make_world_material("tile_white_wall", Color("#dfd9c8"), 32.0, true)
	var mat_roof := Hd2dMaterials.make_world_material("tile_dark_roof", Color("#98a0a4"), 32.0, true)
	var mat_wood := Hd2dMaterials.make_world_material("tile_wood_pillar", Color("#ad9279"), 32.0, true)
	# 风格锚点 v1（第 3 批实测事实）：岩石与树木采用低多边形硬边哑光面片（不贴图），与带贴图建筑形成沙盘层次
	var mat_rock := Hd2dMaterials.make_faceted_matte_material(Color("#5c6460"))
	var mat_pine := Hd2dMaterials.make_faceted_matte_material(Hd2dMaterials.PAL_PINE_GREEN)

	# 演武石板坪（26m × 22m，平坦落地，不抬高挡脚）
	var afloor := _add_box_mesh(root_a, "ArenaFloor", Vector3(26.0, 0.06, 22.0), center + Vector3(0.0, 0.03, 0.0), mat_stone)
	afloor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 北侧苍梧山门牌坊 GLB（仅左右柱体碰撞，中门宽口可正常通行）
	_place_glb(root_a, "wuxia_mountain_gate", center + Vector3(0.0, 0.06, -11.5), Vector3(0, 0, 0), 1.6, "tile_wood_pillar", Color("#ead8c4"), "gate_pillars")

	# 东、西、南低矮城墙围栏（南侧留宽口方便进出与观察视角无遮挡）
	_add_box_mesh(root_a, "WallWest", Vector3(1.2, 2.2, 22.0), center + Vector3(-13.2, 1.1, 0.0), mat_wall, true)
	_add_box_mesh(root_a, "WallEast", Vector3(1.2, 2.2, 22.0), center + Vector3(13.2, 1.1, 0.0), mat_wall, true)
	_add_box_mesh(root_a, "WallNorthL", Vector3(9.0, 2.4, 1.2), center + Vector3(-8.5, 1.2, -11.2), mat_wall, true)
	_add_box_mesh(root_a, "WallNorthR", Vector3(9.0, 2.4, 1.2), center + Vector3(8.5, 1.2, -11.2), mat_wall, true)
	_add_box_mesh(root_a, "WallSouthL", Vector3(8.0, 1.2, 1.0), center + Vector3(-9.0, 0.6, 11.2), mat_stone, true)
	_add_box_mesh(root_a, "WallSouthR", Vector3(8.0, 1.2, 1.0), center + Vector3(9.0, 0.6, 11.2), mat_stone, true)

	# 四角黛瓦角亭
	for c_off: Vector3 in [
		Vector3(-13.2, 0.0, -11.2),
		Vector3(13.2, 0.0, -11.2),
		Vector3(-13.2, 0.0, 11.2),
		Vector3(13.2, 0.0, 11.2),
	]:
		_build_jiangnan_house(root_a, "ArenaTower", center + c_off, Vector3(3.4, 3.2, 3.4), 0.0, mat_wall, mat_roof, mat_wood)

	# 演武兵器架与旗帜黄 #CDA33C / 危险朱红 #BD6E62 战旗（严禁紫色等计划外色相）
	for side_x in [-10.5, 10.5]:
		_add_box_mesh(root_a, "WeaponRack", Vector3(0.5, 1.6, 3.2), center + Vector3(side_x, 0.88, -3.5), mat_wood, true)
		var b_col := Hd2dMaterials.PAL_BANNER_GOLD if side_x < 0 else Hd2dMaterials.PAL_VERMILION
		var b_mat := Hd2dMaterials.make_toon_material(b_col, 0.65, 0.0, 0.14)
		_add_box_mesh(root_a, "BannerPole", Vector3(0.14, 3.6, 0.14), center + Vector3(side_x, 1.8, 3.0), mat_wood, true)
		_add_box_mesh(root_a, "BannerCloth", Vector3(0.10, 1.4, 0.9), center + Vector3(side_x, 2.7, 3.5), b_mat)

	# 周边低模硬边哑光崖石与松树（对齐 env_arena_concept_v3 轮廓与松绿 #425A46）
	for rock_spec: Array in [
		[Vector3(-16.5, 1.2, -6.0), Vector3(4.2, 2.8, 4.8)],
		[Vector3(16.8, 1.5, -5.0), Vector3(4.6, 3.4, 5.2)],
		[Vector3(-16.0, 0.9, 8.0), Vector3(3.6, 2.0, 4.0)],
		[Vector3(16.2, 1.0, 7.5), Vector3(3.8, 2.2, 4.2)],
	]:
		_build_faceted_rock(root_a, center + (rock_spec[0] as Vector3), rock_spec[1] as Vector3, mat_rock)
	for p_off: Vector3 in [
		Vector3(-16.5, 0.0, -14.5),
		Vector3(16.5, 0.0, -14.5),
		Vector3(-17.5, 0.0, 2.0),
		Vector3(17.5, 0.0, 2.0),
	]:
		_build_pixel_tree(root_a, center + p_off, mat_wood, mat_pine, 1.25)

## 其余 14 个区块标志性 3D 低模地标（竹林、驿亭、长阶、苍梧庵）
func _build_region_landmarks() -> void:
	var mat_rock := Hd2dMaterials.make_world_material("tile_cliff_rock", Color("#cfd6d4"), 32.0, true)
	for r_var: Variant in regions:
		if typeof(r_var) != TYPE_DICTIONARY:
			continue
		var r: Dictionary = r_var
		var ch: Vector2i = r.get("_chunk", Vector2i.ZERO)
		var feat := str(r.get("feature", ""))
		var cx := -WORLD_HALF_M + float(ch.x) * 60.0 + 30.0
		var cz := -WORLD_HALF_M + float(ch.y) * 60.0 + 30.0
		if feat == "village" or feat == "gate":
			continue
		elif feat == "bamboo":
			_place_glb(_landmarks_root, "wuxia_octagonal_pavilion", Vector3(cx, 0.0, cz), Vector3(0, 22, 0), 1.1, "tile_wood_pillar")
			for bi in range(5):
				var ang := float(bi) * (TAU / 5.0)
				var bp := Vector3(cx + cos(ang) * 12.0, 0.0, cz + sin(ang) * 12.0)
				_place_glb(_landmarks_root, "wuxia_bamboo_clump", bp, Vector3(0, float(bi * 65), 0), 1.0, "tile_foliage_pixel", Color("#a8d094"))
		elif feat == "brook":
			# 溪流区块也配真实河水与东西贯通拱桥
			var bw := MeshInstance3D.new()
			bw.name = "BrookWater_%d_%d" % [ch.x, ch.y]
			var bpm := PlaneMesh.new()
			bpm.size = Vector2(6.0, 46.0)
			bw.mesh = bpm
			bw.position = Vector3(cx, 0.05, cz)
			bw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			bw.material_override = Hd2dMaterials.make_water_material()
			_landmarks_root.add_child(bw)
			_place_glb(_landmarks_root, "wuxia_stone_bridge", Vector3(cx, 0.0, cz), Vector3(0, 0, 0), 1.35, "tile_stone_flag", Color.WHITE, "none")
			_add_bridge_walkway_collider(_landmarks_root, Vector3(cx, 0.0, cz), 1.35)
			_place_glb(_landmarks_root, "wuxia_bamboo_clump", Vector3(cx - 10.0, 0.0, cz - 8.0), Vector3(0, 30, 0), 0.95, "tile_foliage_pixel", Color("#a8d094"))
		elif feat == "cliff" or feat == "shrine":
			_place_glb(_landmarks_root, "wuxia_octagonal_pavilion", Vector3(cx, 0.0, cz), Vector3(0, 0, 0), 1.25, "tile_white_wall")
			_add_box_mesh(_landmarks_root, "CliffMass", Vector3(6.5, 4.0, 5.5), Vector3(cx + 12.0, 2.0, cz - 9.0), mat_rock, true)
		else:
			_place_glb(_landmarks_root, "wuxia_stone_stele", Vector3(cx + 6.0, 0.0, cz - 6.0), Vector3(0, 15, 0), 0.7, "tile_stone_flag")
			_place_glb(_landmarks_root, "wuxia_bamboo_clump", Vector3(cx - (15.0 if feat == "farmland" else 10.0), 0.0, cz + 8.0), Vector3(0, 45, 0), 0.9, "tile_foliage_pixel", Color("#a8d094"))

## 为 GLB 低模自动匹配贴图、距离剔除与实体碰撞（消除“人穿房子/穿亭/穿柱”）
const SOLID_MODELS := ["wuxia_inn", "wuxia_octagonal_pavilion", "wuxia_bamboo_clump", "wuxia_stone_stele"]

# 在模型局部坐标合并子网格，保留偏心原点。旋转交给碰撞体，缩放只乘一次。
func _model_bounds(model: Node3D) -> AABB:
	var bounds := AABB()
	var inverse := model.global_transform.affine_inverse()
	for child in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		if mesh.mesh == null:
			continue
		var part := (inverse * mesh.global_transform) * mesh.get_aabb()
		bounds = bounds.merge(part) if bounds.has_surface() else part
	return bounds

func _place_glb(parent_node: Node3D, glb_name: String, pos: Vector3, rot_deg: Vector3, scl: float, default_tex: String, tint: Color = Color.WHITE, collider_kind: String = "solid_box") -> Node3D:
	var packed := Hd2dMaterials.load_glb_scene(glb_name)
	if packed == null:
		return null
	var inst := packed.instantiate() as Node3D
	if inst == null:
		return null
	inst.name = "GLB_%s_%d" % [glb_name, parent_node.get_child_count()]
	inst.position = pos
	inst.rotation_degrees = rot_deg
	inst.scale = Vector3.ONE * scl
	parent_node.add_child(inst)
	Hd2dMaterials.apply_hd2d_to_glb(inst, default_tex, tint)
	# 给所有远景 GLB 挂距离剔除（82m 外不提交 DrawCall，大幅稳住手机帧率）
	for child in inst.find_children("*", "GeometryInstance3D", true, false):
		var gi := child as GeometryInstance3D
		if gi != null:
			gi.visibility_range_end = 84.0
			gi.visibility_range_end_margin = 6.0
	if collider_kind == "solid_box" and glb_name in SOLID_MODELS:
		var bounds := _model_bounds(inst)
		if not bounds.has_volume():
			push_error("GLB 无有效碰撞范围 " + glb_name)
			return inst
		var sb := StaticBody3D.new()
		sb.name = "SolidCollider_%s_%d" % [glb_name, parent_node.get_child_count()]
		sb.collision_layer = 2
		sb.collision_mask = 0
		sb.position = pos
		sb.rotation_degrees = rot_deg
		var col := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = bounds.size * scl
		col.shape = bs
		col.position = bounds.get_center() * scl
		sb.add_child(col)
		parent_node.add_child(sb)
	elif collider_kind == "gate_pillars":
		# 山门牌坊左右双柱碰撞（按 scl 预乘，无缩放 StaticBody 避免 Jolt 告警），保留中间 5.2m 宽门洞可穿行
		var gsb := StaticBody3D.new()
		gsb.name = "GatePillarsCollider_%d" % parent_node.get_child_count()
		gsb.collision_layer = 2
		gsb.collision_mask = 0
		gsb.position = pos
		gsb.rotation_degrees = rot_deg
		for sx in [-3.4, 3.4]:
			var pcol := CollisionShape3D.new()
			var pbox := BoxShape3D.new()
			pbox.size = Vector3(2.2 * scl, 7.0 * scl, 2.2 * scl)
			pcol.shape = pbox
			pcol.position = Vector3(sx * scl, 3.5 * scl, 0.0)
			gsb.add_child(pcol)
		parent_node.add_child(gsb)
	return inst

## 东西横跨石拱桥的单体 ConvexPolygonShape3D 无缝拱形坡道 + 两侧石栏碰撞
## （单一凸包彻底消除坡段与桥顶接缝台阶，保证 Jolt 3D 顺滑登桥、过拱、下桥）
func _add_bridge_walkway_collider(parent_node: Node3D, center_pos: Vector3, scl: float) -> void:
	var sb := StaticBody3D.new()
	sb.name = "BridgeWalkwayCollider"
	sb.collision_layer = 2
	sb.collision_mask = 0
	sb.position = center_pos
	parent_node.add_child(sb)

	var half_span := 3.75 * scl     # 5.44m（东西端各咬合两岸 2m，与 Y=0 无缝齐平）
	var crown_half := 1.15 * scl    # 桥顶平段半长 1.67m
	var crown_y := 0.80 * scl       # 拱顶可走面高度 1.16m（坡角约 17.1°）
	var half_z := 1.18 * scl        # 桥面半宽 1.71m

	var pts := PackedVector3Array()
	for z_sign: float in [-1.0, 1.0]:
		var z: float = z_sign * half_z
		pts.append(Vector3(-half_span, -0.15, z))
		pts.append(Vector3(-half_span, 0.0, z))
		pts.append(Vector3(-crown_half, crown_y, z))
		pts.append(Vector3(crown_half, crown_y, z))
		pts.append(Vector3(half_span, 0.0, z))
		pts.append(Vector3(half_span, -0.15, z))

	var deck_col := CollisionShape3D.new()
	var convex := ConvexPolygonShape3D.new()
	convex.points = pts
	deck_col.shape = convex
	sb.add_child(deck_col)

	# 南北两侧桥栏护墙（防止玩家从桥边滑入河道）
	for sz_sign in [-1.0, 1.0]:
		var rail := CollisionShape3D.new()
		var r_box := BoxShape3D.new()
		r_box.size = Vector3(7.4 * scl, 2.6, 0.28)
		rail.shape = r_box
		rail.position = Vector3(0.0, 1.3, sz_sign * (1.30 * scl))
		sb.add_child(rail)

func _add_static_box_collider(parent_node: Node3D, col_name: String, sz: Vector3, pos: Vector3) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.name = col_name
	sb.collision_layer = 2
	sb.collision_mask = 0
	sb.position = pos
	var col := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = sz
	col.shape = bs
	sb.add_child(col)
	parent_node.add_child(sb)
	return sb

func _build_jiangnan_house(parent_node: Node3D, hname: String, pos: Vector3, sz: Vector3, yaw: float, mat_wall: Material, mat_roof: Material, mat_wood: Material) -> void:
	var h := Node3D.new()
	h.name = "%s_%d" % [hname, parent_node.get_child_count()]
	h.position = pos
	h.rotation_degrees = Vector3(0.0, yaw, 0.0)
	parent_node.add_child(h)
	_add_box_mesh(h, "Walls", sz, Vector3(0.0, sz.y * 0.5, 0.0), mat_wall, true)
	# 飞檐坡屋顶（PrismMesh 呈现清晰黛瓦人字顶）
	var roof := MeshInstance3D.new()
	roof.name = "Roof"
	var pr := PrismMesh.new()
	pr.size = Vector3(sz.x + 1.4, sz.y * 0.55, sz.z + 1.4)
	roof.mesh = pr
	roof.position = Vector3(0.0, sz.y + sz.y * 0.25, 0.0)
	roof.material_override = mat_roof
	h.add_child(roof)
	# 门楣木框
	_add_box_mesh(h, "DoorFrame", Vector3(1.5, 2.2, 0.22), Vector3(0.0, 1.1, sz.z * 0.5 + 0.05), mat_wood)

func _build_wupeng_boat(parent_node: Node3D, pos: Vector3, yaw: float, mat_wood: Material, mat_roof: Material) -> void:
	var b := Node3D.new()
	b.name = "WupengBoat_%d" % parent_node.get_child_count()
	b.position = pos
	b.rotation_degrees = Vector3(0.0, yaw, 0.0)
	parent_node.add_child(b)
	_add_box_mesh(b, "Hull", Vector3(1.55, 0.42, 4.4), Vector3(0.0, 0.21, 0.0), mat_wood)
	var awning := MeshInstance3D.new()
	awning.name = "Awning"
	var cm := CylinderMesh.new()
	cm.top_radius = 0.72
	cm.bottom_radius = 0.72
	cm.height = 2.1
	cm.radial_segments = 6
	awning.mesh = cm
	awning.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	awning.position = Vector3(0.0, 0.72, 0.0)
	awning.material_override = mat_roof
	b.add_child(awning)

## 风格锚点 v1 低多边形硬边哑光树木（松绿/橄榄绿切面树冠 + 实体树干碰撞，对齐 env_town_concept_v2 / env_arena_concept_v3）
func _build_pixel_tree(parent_node: Node3D, pos: Vector3, mat_wood: Material, mat_foliage: Material, scl: float) -> void:
	var t := Node3D.new()
	t.name = "FacetedTree_%d" % parent_node.get_child_count()
	t.position = pos
	t.scale = Vector3.ONE * scl
	parent_node.add_child(t)
	var trunk := MeshInstance3D.new()
	trunk.name = "Trunk"
	var tcm := CylinderMesh.new()
	tcm.top_radius = 0.20
	tcm.bottom_radius = 0.32
	tcm.height = 2.2
	tcm.radial_segments = 6
	tcm.rings = 1
	trunk.mesh = tcm
	trunk.position = Vector3(0.0, 1.1, 0.0)
	trunk.material_override = mat_wood
	t.add_child(trunk)

	# 两层低模切面树冠（6~7 边球面 / 圆锥，呈现干净的国风低模硬边明暗面）
	var c1 := MeshInstance3D.new()
	c1.name = "CanopyBot"
	var s1 := SphereMesh.new()
	s1.radius = 1.65
	s1.height = 2.1
	s1.radial_segments = 7
	s1.rings = 3
	c1.mesh = s1
	c1.position = Vector3(0.0, 2.75, 0.0)
	c1.material_override = mat_foliage
	t.add_child(c1)

	var c2 := MeshInstance3D.new()
	c2.name = "CanopyTop"
	var s2 := SphereMesh.new()
	s2.radius = 1.15
	s2.height = 1.6
	s2.radial_segments = 6
	s2.rings = 3
	c2.mesh = s2
	c2.position = Vector3(0.25, 3.85, -0.15)
	c2.material_override = mat_foliage
	t.add_child(c2)

	_add_static_box_collider(parent_node, "TreeTrunkCollider_%d" % parent_node.get_child_count(),
		Vector3(0.65 * scl, 2.2 * scl, 0.65 * scl), pos + Vector3(0.0, 1.1 * scl, 0.0))

func _build_faceted_rock(parent_node: Node3D, pos: Vector3, sz: Vector3, mat_rock: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = "FacetedRock_%d" % parent_node.get_child_count()
	var sm := SphereMesh.new()
	sm.radius = 0.55
	sm.height = 1.05
	sm.radial_segments = 6
	sm.rings = 2
	mi.mesh = sm
	mi.position = pos
	mi.scale = sz
	mi.rotation_degrees = Vector3(8.0, fmod(absf(pos.x * 17.0 + pos.z * 9.0), 180.0), -6.0)
	mi.material_override = mat_rock
	parent_node.add_child(mi)
	_add_static_box_collider(parent_node, "RockCollider_%d" % parent_node.get_child_count(), sz * 0.85, pos)

func _add_lantern(parent_node: Node3D, pos: Vector3) -> void:
	var orb := MeshInstance3D.new()
	orb.name = "Lantern_%d" % parent_node.get_child_count()
	orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var bm := BoxMesh.new()
	bm.size = Vector3(0.32, 0.42, 0.32)
	orb.mesh = bm
	var lm := StandardMaterial3D.new()
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lm.albedo_color = Hd2dMaterials.PAL_WARM_SAND # 风格锚点 v1 强调色暖沙 #CFBA92
	orb.material_override = lm
	orb.position = pos
	parent_node.add_child(orb)

	var light := OmniLight3D.new()
	light.name = "LanternLight_%d" % parent_node.get_child_count()
	light.position = pos
	light.light_color = Hd2dMaterials.PAL_WARM_SAND
	light.light_energy = 1.35
	light.omni_range = 9.5
	light.shadow_enabled = false # 局部灯笼不投阴影，保障手机端填充率
	parent_node.add_child(light)

func _add_box_mesh(parent_node: Node3D, node_name: String, sz: Vector3, pos: Vector3, mat: Material, with_collider: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent_node.add_child(mi)
	if with_collider:
		var sb := StaticBody3D.new()
		sb.collision_layer = 2
		sb.collision_mask = 0
		var col := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = sz
		col.shape = bs
		sb.add_child(col)
		mi.add_child(sb)
	return mi

func _spawn_story_npcs() -> void:
	## 全部 13 个剧情点（与 GameState.VISIBILITY_POINTS 1:1 严格一致）
	var story_specs := [
		{"id": "zhoubo", "name": "周伯", "identity": "villager", "region": "village", "interact_point": "village.zhoubo", "home": Vector2(-34.0, 36.0), "portrait": "res://assets/portraits/zhoubo_portrait.png", "story": true},
		{"id": "mingcheng", "name": "明澄", "identity": "taoist", "region": "village", "interact_point": "village.mingcheng", "home": Vector2(-24.0, 37.5), "portrait": "res://assets/portraits/mingcheng_portrait.png", "story": true},
		{"id": "linzhaowan", "name": "林照晚", "identity": "fisher", "region": "bamboo", "interact_point": "bamboo.linzhaowan", "home": Vector2(-24.0, -24.0), "portrait": "res://assets/portraits/linzhaowan_portrait.png", "story": true},
		{"id": "liheng", "name": "厉横", "identity": "wanderer", "region": "bamboo", "interact_point": "bamboo.liheng", "home": Vector2(-36.0, -34.0), "portrait": "res://assets/portraits/liheng_portrait.png", "story": true},
		{"id": "liheng", "name": "厉横", "identity": "wanderer", "region": "gate", "interact_point": "gate.liheng", "home": Vector2(26.0, 22.0), "portrait": "res://assets/portraits/liheng_portrait.png", "story": true},
		{"id": "linzhaowan", "name": "林照晚", "identity": "fisher", "region": "gate", "interact_point": "gate.linzhaowan", "home": Vector2(34.0, 24.0), "portrait": "res://assets/portraits/linzhaowan_portrait.png", "story": true},
		{"id": "gesancheng", "name": "葛三秤", "identity": "merchant", "region": "mountain_road", "interact_point": "yiting.gesancheng", "home": Vector2(26.0, -18.0), "portrait": "res://assets/portraits/gesancheng_portrait.png", "story": true},
		{"id": "linzhaowan", "name": "林照晚", "identity": "fisher", "region": "mountain_road", "interact_point": "yiting.linzhaowan", "home": Vector2(20.0, -16.0), "portrait": "res://assets/portraits/linzhaowan_portrait.png", "story": true},
		{"id": "yaohang_dashou", "name": "药行打手", "identity": "wanderer", "region": "cliff", "interact_point": "stair.dashou", "home": Vector2(86.0, -22.0), "portrait": "res://assets/portraits/unknown_portrait.png", "story": true},
		{"id": "linzhaowan", "name": "林照晚", "identity": "fisher", "region": "cliff", "interact_point": "stair.linzhaowan", "home": Vector2(80.0, -24.0), "portrait": "res://assets/portraits/linzhaowan_portrait.png", "story": true},
		{"id": "chutie", "name": "褚铁", "identity": "wanderer", "region": "shrine", "interact_point": "hermitage.chutie", "home": Vector2(92.0, 18.0), "portrait": "res://assets/portraits/unknown_portrait.png", "story": true},
		{"id": "linzhaowan", "name": "林照晚", "identity": "fisher", "region": "shrine", "interact_point": "hermitage.linzhaowan", "home": Vector2(86.0, 20.0), "portrait": "res://assets/portraits/linzhaowan_portrait.png", "story": true},
		{"id": "wensu", "name": "闻素", "identity": "elder", "region": "shrine", "interact_point": "hermitage.wensu", "home": Vector2(98.0, 22.0), "portrait": "res://assets/portraits/unknown_portrait.png", "story": true},
	]
	for spec: Dictionary in story_specs:
		var pt := str(spec["interact_point"])
		var n := Npc3D.new()
		n.name = "StoryNpc_" + pt.replace(".", "_")
		_entities_root.add_child(n)
		n.setup(spec)
		npcs[pt] = n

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
			old_en.hide()
			old_en.remove_from_group("interactable")
			old_en.queue_free()
	_encounter_nodes.clear()
	var clock := get_node_or_null("/root/GameClock")
	var now_min := float(clock.get("game_minutes")) if clock != null else 0.0
	# 机缘点只依赖区域和槽位，其他区域因冷却少生成时也不会挪动。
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
	var env := world_env.environment if world_env != null else null
	if realm_id == "cangwu":
		if sun_light != null:
			sun_light.light_color = Color("#ead4ae")
			sun_light.light_energy = 1.12
			sun_light.rotation_degrees = Vector3(-44.0, -132.0, 0.0)
		if env != null:
			env.ambient_light_color = Hd2dMaterials.PAL_BG_SLATE.lightened(0.20)
			env.ambient_light_energy = 0.46
			env.fog_light_color = Color("#889894")
			env.fog_density = 0.0042
		player.teleport_meters(Vector2(30.0, 18.0))
		if camera_rig != null:
			camera_rig.snap_to_target()
		return "苍梧山·演武台（HD-2D）"
	if realm_id == "donghai":
		if sun_light != null:
			sun_light.light_color = Color("#cad8e2")
			sun_light.light_energy = 1.08
			sun_light.rotation_degrees = Vector3(-40.0, -138.0, 0.0)
		if env != null:
			env.ambient_light_color = Hd2dMaterials.PAL_BG_SLATE.lightened(0.18)
			env.ambient_light_energy = 0.46
			env.fog_light_color = Color("#7f96a2")
			env.fog_density = 0.0042
		player.teleport_meters(Vector2(-30.0, -30.0))
		if camera_rig != null:
			camera_rig.snap_to_target()
		return "东海沧江·听涛古渡（HD-2D）"
	# 默认：青溪水乡（风格锚点 v1 左上暖主光 + 深蓝灰冷环境光）
	if sun_light != null:
		sun_light.light_color = Color("#e8d0a8")
		sun_light.light_energy = 1.15
		sun_light.rotation_degrees = Vector3(-42.0, -135.0, 0.0)
	if env != null:
		env.ambient_light_color = Hd2dMaterials.PAL_BG_SLATE.lightened(0.22)
		env.ambient_light_energy = 0.48
		env.fog_light_color = Color("#8f9c96")
		env.fog_density = 0.0038
	player.teleport_meters(Vector2(-30.0, 44.0))
	if camera_rig != null:
		camera_rig.snap_to_target()
	return "青溪村（HD-2D 开放世界）"

func region_at_player() -> Dictionary:
	if player == null or regions.is_empty():
		return {"id": "village", "name": "青溪村"}
	var pm := player.get_position_meters()
	var cx := clampi(int(floor((pm.x + WORLD_HALF_M) / 60.0)), 0, 3)
	var cy := clampi(int(floor((pm.y + WORLD_HALF_M) / 60.0)), 0, 3)
	for r_var: Variant in regions:
		var r: Dictionary = r_var
		if (r.get("_chunk", Vector2i(-1, -1)) as Vector2i) == Vector2i(cx, cy):
			return r
	return regions[0] as Dictionary

func find_nearest_interactable(max_meters: float = 3.6) -> Node3D:
	if player == null:
		return null
	var max_sq := max_meters * max_meters
	var best: Node3D = null
	var best_sq := max_sq
	var ppos := Vector2(player.global_position.x, player.global_position.z)
	for node: Node in get_tree().get_nodes_in_group("interactable"):
		if not (node is Node3D):
			continue
		var n3 := node as Node3D
		if n3.is_queued_for_deletion() or not n3.visible:
			continue
		if n3 is EncounterNode3D and (n3 as EncounterNode3D).used:
			continue
		var d_sq := ppos.distance_squared_to(Vector2(n3.global_position.x, n3.global_position.z))
		if d_sq < best_sq:
			best_sq = d_sq
			best = n3
	return best

## 评审必拍图 #3 辅助：在演武场生成 20 名红蓝对阵弟子，验证多人同屏剪影与队色可读性
func spawn_arena_crowd_preview(center_m: Vector2 = Vector2(30.0, 18.0)) -> int:
	if _crowd_root != null and is_instance_valid(_crowd_root):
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
		# 蓝队稳守西侧 [-8.6, -4.4]，红队稳守东侧 [+4.4, +8.6]，中央留宽敞对战通廊绝不重叠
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
		count += 1
	return count

# 按当前视口分配近景模型。先降级再升级，避免密集人群同时使用精细网格。
var _lod_delay := 0.0
func _process(delta: float) -> void:
	_lod_delay -= delta
	if _lod_delay <= 0:
		_lod_delay = 0.2
		update_crowd()

func update_crowd() -> void:
	var camera := camera_rig.camera
	var ranges := {}
	var visitors: Array[CharacterRig3D] = []
	var residents: Array[CharacterRig3D] = []
	for rig: CharacterRig3D in get_tree().get_nodes_in_group("adaptive_characters"):
		if rig.get_viewport() != get_viewport():
			continue
		var center := rig.global_position + Vector3.UP
		var distance := camera.global_position.distance_to(center)
		if distance > CharacterRig3D.CLOSE_OUT or not camera.is_position_in_frustum(center):
			rig.update_detail(distance,false)
			continue
		ranges[rig] = distance
		if rig.get_parent() is Npc3D:
			residents.append(rig)
		else:
			visitors.append(rig)
	_assign_detail(visitors,2,ranges)
	_assign_detail(residents,3,ranges)

func _assign_detail(group: Array[CharacterRig3D], limit: int, distances: Dictionary) -> void:
	group.sort_custom(func(a: CharacterRig3D,b: CharacterRig3D):
		var da := float(distances[a]) + (0.4 if a.simplified else 0.0)
		var db := float(distances[b]) + (0.4 if b.simplified else 0.0)
		return da < db if not is_equal_approx(da,db) else a.get_instance_id() < b.get_instance_id())
	for i in range(group.size()-1,-1,-1):
		group[i].update_detail(distances[group[i]],i<limit)
