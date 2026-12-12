class_name OpenWorld
extends Node3D
## 开放世界入口：240m×240m，60m 分块，8 个具名区块 + 8 个远岭块。
## 只保持玩家周围 3×3 区块；进入 add、离开 queue_free。
## 环境：Filmic + glow + depth/height fog + 暗角颗粒；Mobile 渲染器，
## 无 SSAO/SSR/SDFGI/体积雾。

const REGIONS_PATH := "res://data/regions.json"
const CHUNK_SIZE := 60.0
const WORLD_SIZE := 240.0
const CHUNK_RADIUS := 1
const PLAYER_SPEED_TINT := 4.0
## 高模写实角色同屏预算：保留最近 6 个高模角色满精度渲染，20m 外隐藏，15m 外冻结骨骼动画。
const NPC_RENDER_BUDGET := 6
const NPC_HIDE_DIST := 20.0
const NPC_FREEZE_DIST := 15.0
const FEATURE_CODES := {
	"wild": 0,
	"village": 1,
	"farmland": 2,
	"bamboo": 3,
	"brook": 4,
	"mountain_road": 5,
	"gate": 6,
	"cliff": 7,
	"shrine": 8,
}
## 对话/HUD 的 2D 立绘头像继续用（3D 模型只负责探索态人物）。
## 立绘统一放 assets/portraits/（docs/ 不进导出包）。
const PORTRAITS := {
	"shenyan": "res://assets/portraits/shenyan_portrait.png",
	"linzhaowan": "res://assets/portraits/linzhaowan_portrait.png",
	"zhoubo": "res://assets/portraits/zhoubo_portrait.png",
	"mingcheng": "res://assets/portraits/mingcheng_portrait.png",
	"liheng": "res://assets/portraits/liheng_portrait.png",
	"gesancheng": "res://assets/portraits/gesancheng_portrait.png",
}
const PORTRAIT_FALLBACK := "res://assets/portraits/unknown_portrait.png"

var regions_cfg: Dictionary = {}
var world_cfg: Dictionary = {}
var regions: Array[Dictionary] = []
var roads: Array = []
var region_by_chunk: Dictionary = {}
var loaded_regions: Dictionary = {}
var spawn := Vector3(-30.0, 0.0, 48.0)
var spawn_facing := 4

var player: ExplorerPlayer
var camera: PlayerCamera
var npcs: Dictionary = {}
var encounter_manager: EncounterManager
var environment: Environment
var factory: BuildingFactory
var terrain: ChunkBuilder
var rust_kernel: Object = null
var wuxia_world: Node3D = null
var terrain3d: Terrain3D = null
var sky3d: Sky3D = null
var grass_field: Node3D = null

var _chunks: Dictionary = {}
var _loaded_region_counts: Dictionary = {}
var _current_chunk := Vector2i(-99, -99)
## 第四轮：跨区块静态合批。区块内先按材质合，再全局按材质+投影合成 1 个
## MeshInstance，9 区块的静态道具从 ~66 个渲染对象降到 ~12–20 个。
var _static_root: Node3D
var _static_dirty := true
var _update_acc := 0.0
var _tint_acc := 0.0
var _mist: Array[MeshInstance3D] = []
var _mist_bases: Array[Vector3] = []
var _t := 0.0
var _road_segments: Array = []
var _post_layer: CanvasLayer
var _sun: DirectionalLight3D
var _fill: DirectionalLight3D
var _sky_mat: ProceduralSkyMaterial
var _env_acc := 0.0
const ChestScript := preload("res://scripts/world/treasure_chest.gd")
var chests: Array[Node3D] = []
var _petal_particles: GPUParticles3D

const HIDDEN_CHEST_SPECS := [
	{"id": "chest.bamboo", "region": "bamboo", "pos": Vector2(-49.5, -42.0), "title": "竹林藏锋匣", "gold": 55, "item": "manual_tingyu", "item_count": 1, "cultivation": 2, "text": "竹林深处青竹根下埋着一只油纸裹紧的剑匣，里头藏着散碎银两与一卷《听雨剑谱》。"},
	{"id": "chest.brook", "region": "brook", "pos": Vector2(-106.0, -21.0), "title": "溪石玉匣", "gold": 45, "item": "jade_slip", "item_count": 1, "cultivation": 2, "text": "山涧背阴乱石缝中嵌着一只青铜小匣，温润青玉与几锭碎银静静躺在其中。"},
	{"id": "chest.road", "region": "mountain_road", "pos": Vector2(45.5, -39.0), "title": "古松暗箱", "gold": 60, "item": "whetstone", "item_count": 2, "cultivation": 2, "text": "老松崖角岩洞里藏着往年镖师留下的铁箱，里面有磨剑石与一袋镖银。"},
	{"id": "chest.shrine", "region": "shrine", "pos": Vector2(105.0, 14.0), "title": "古祠秘藏", "gold": 75, "item": "manual_wangyou", "item_count": 1, "cultivation": 3, "text": "残祠后墙枯草掩映处露出暗格，内有厚厚一叠纹银与半卷《忘忧剑录》。"},
	{"id": "chest.cliff", "region": "cliff", "pos": Vector2(107.0, -44.0), "title": "观云遗匣", "gold": 80, "item": "herb_rare", "item_count": 2, "cultivation": 3, "text": "绝壁最深处风口石隙放着一方前人剑客所遗木匣，内藏两株银脉药苗与八十两纹银。"},
]

## 全三章剧情点位坐标表：让林照晚/厉横随剧情迁移，第二三章人物真正落地。
const STORY_POINT_COORDS := {
	"village.zhoubo": {"region": "village", "pos": Vector2(-36.0, 40.0)},
	"village.mingcheng": {"region": "village", "pos": Vector2(-24.0, 38.0)},
	"bamboo.linzhaowan": {"region": "bamboo", "pos": Vector2(-40.0, -20.0)},
	"bamboo.liheng": {"region": "bamboo", "pos": Vector2(-21.0, -36.0)},
	"gate.linzhaowan": {"region": "gate", "pos": Vector2(26.0, 22.0)},
	"gate.liheng": {"region": "gate", "pos": Vector2(34.0, 18.0)},
	"yiting.gesancheng": {"region": "farmland", "pos": Vector2(-86.0, 30.0)},
	"yiting.linzhaowan": {"region": "farmland", "pos": Vector2(-82.0, 33.0)},
	"stair.dashou": {"region": "mountain_road", "pos": Vector2(28.0, -22.0)},
	"stair.linzhaowan": {"region": "mountain_road", "pos": Vector2(23.0, -18.0)},
	"hermitage.chutie": {"region": "shrine", "pos": Vector2(88.0, 24.0)},
	"hermitage.linzhaowan": {"region": "shrine", "pos": Vector2(84.0, 28.0)},
	"hermitage.wensu": {"region": "shrine", "pos": Vector2(94.0, 18.0)},
}

func _ready() -> void:
	if not _load_regions():
		# 之前只 push_error 就继续往下建，会带着空 regions_cfg 生成一个
		# 没有区块、没有 NPC、主角落在默认坐标的"空世界"——玩家看到的是
		# 一片空白却没有任何报错提示。这里直接中止初始化。
		push_error("OpenWorld: " + str(regions_cfg.get("_error", "regions load failed")))
		return
	factory = BuildingFactory.new(20261121)
	terrain = ChunkBuilder.new(self, factory)
	_static_root = Node3D.new()
	_static_root.name = "GlobalStaticBatches"
	add_child(_static_root)
	var has_wuxia_world := _mount_wuxia_world()
	if not has_wuxia_world:
		_build_environment()
	_build_far_scenery()
	if not has_wuxia_world:
		_build_depth_layers()
	_build_foreground()
	_build_mist()
	_build_player()
	_build_npcs()
	_build_camera()
	if terrain3d != null:
		terrain3d.collision_target = player
		set_active_camera(camera)
	_build_encounters()
	_build_chests()
	_build_ambient_petals()
	_build_post_fx()
	if GameState.changed.is_connected(apply_state) == false:
		GameState.changed.connect(apply_state)
	update_chunks(true)
	apply_state()
	_update_npc_budget()

func _exit_tree() -> void:
	ToonModel.clear_scene_cache()
	BuildingFactory.clear_cache()
	EncounterNode.clear_cache()
	ChestScript.clear_cache()

func _process(delta: float) -> void:
	_t += delta
	_update_acc += delta
	_tint_acc += delta
	if _update_acc >= 0.2:
		_update_acc = 0.0
		update_chunks(false)
		_update_npc_budget()
	if _tint_acc >= 0.35:
		_tint_acc = 0.0
		_update_region_tint()
	_env_acc += delta
	if _env_acc >= 0.6:
		_env_acc = 0.0
		_update_atmosphere(0.6)
	for i in _mist.size():
		var node := _mist[i]
		var base := _mist_bases[i]
		node.position = base + Vector3(sin(_t * 0.045 + float(i) * 1.7) * 1.7,
			sin(_t * 0.07 + float(i)) * 0.15, 0.0)
	_update_ambient_petals(delta)

# ------------------------------------------------------------------ 数据

func _load_regions() -> bool:
	# 优先复用 NpcDB 已解析好的 regions.json，避免启动期重复读盘与 JSON 解析
	if NpcDB != null and not NpcDB.data_regions.is_empty():
		regions_cfg = NpcDB.data_regions
	else:
		var f := FileAccess.open(REGIONS_PATH, FileAccess.READ)
		if f == null:
			regions_cfg = {"_error": "regions.json 打不开：%s" % REGIONS_PATH}
			return false
		var json := JSON.new()
		var parse_err := json.parse(f.get_as_text())
		if parse_err != OK:
			regions_cfg = {"_error": "regions.json 解析失败（第 %d 行）：%s"
				% [json.get_error_line(), json.get_error_message()]}
			f.close()
			return false
		f.close()
		if typeof(json.data) != TYPE_DICTIONARY:
			regions_cfg = {"_error": "regions.json 顶层不是对象"}
			return false
		regions_cfg = json.data
	world_cfg = regions_cfg.get("world", {})
	spawn = _vec3(world_cfg.get("spawn", [-30.0, 0.0, 48.0]))
	spawn_facing = int(world_cfg.get("spawnFacing", 4))
	regions = []
	region_by_chunk = {}
	for entry: Variant in regions_cfg.get("regions", []):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var region: Dictionary = entry
		var chunk_raw: Variant = region.get("chunk", [0, 0])
		if typeof(chunk_raw) != TYPE_ARRAY:
			continue
		var chunk := Vector2i(int((chunk_raw as Array)[0]), int((chunk_raw as Array)[1]))
		region["_chunk"] = chunk
		regions.append(region)
		region_by_chunk[chunk] = region
	roads = regions_cfg.get("roads", [])
	_road_segments = []
	var roads_flat := PackedFloat32Array()
	for road: Variant in roads:
		if typeof(road) != TYPE_ARRAY or (road as Array).size() < 2:
			continue
		for i in (road as Array).size() - 1:
			var a: Variant = (road as Array)[i]
			var b: Variant = (road as Array)[i + 1]
			if typeof(a) == TYPE_ARRAY and typeof(b) == TYPE_ARRAY:
				var p0 := Vector2(float((a as Array)[0]), float((a as Array)[1]))
				var p1 := Vector2(float((b as Array)[0]), float((b as Array)[1]))
				_road_segments.append([p0, p1])
				roads_flat.append(p0.x); roads_flat.append(p0.y)
				roads_flat.append(p1.x); roads_flat.append(p1.y)
	if ClassDB.class_exists(&"ShanheWorldKernel"):
		rust_kernel = ClassDB.instantiate(&"ShanheWorldKernel")
		var pois_flat := PackedFloat32Array()
		for r: Dictionary in regions:
			var fid := int(FEATURE_CODES.get(str(r.get("feature", "wild")), 0))
			for p: Variant in r.get("pois", []):
				if typeof(p) == TYPE_ARRAY and (p as Array).size() >= 2:
					pois_flat.append(float((p as Array)[0]))
					pois_flat.append(float((p as Array)[1]))
					pois_flat.append(float(fid))
		var cells := int(world_cfg.get("cells", 4))
		var world_size := float(world_cfg.get("sizeM", WORLD_SIZE))
		var chunk_size := float(world_cfg.get("chunkM", CHUNK_SIZE))
		rust_kernel.configure_world(roads_flat, pois_flat, cells, world_size, chunk_size)
	return not regions.is_empty()

func _vec3(raw: Variant) -> Vector3:
	if typeof(raw) == TYPE_ARRAY and (raw as Array).size() >= 3:
		return Vector3(float((raw as Array)[0]), float((raw as Array)[1]), float((raw as Array)[2]))
	return Vector3.ZERO

func chunk_center(chunk: Vector2i) -> Vector2:
	return Vector2(-WORLD_SIZE * 0.5 + (float(chunk.x) + 0.5) * CHUNK_SIZE,
		-WORLD_SIZE * 0.5 + (float(chunk.y) + 0.5) * CHUNK_SIZE)

func chunk_coord_for_pos(pos: Vector3) -> Vector2i:
	var cells := int(world_cfg.get("cells", 4))
	return Vector2i(
		clampi(int(floor((pos.x + WORLD_SIZE * 0.5) / CHUNK_SIZE)), 0, cells - 1),
		clampi(int(floor((pos.z + WORLD_SIZE * 0.5) / CHUNK_SIZE)), 0, cells - 1)
	)

func region_for_point(x: float, z: float) -> Dictionary:
	var chunk := chunk_coord_for_pos(Vector3(x, 0.0, z))
	return (region_by_chunk.get(chunk, {}) as Dictionary)

func ground_height_at(x: float, z: float) -> float:
	if terrain3d != null and terrain3d.data != null:
		var h: float = terrain3d.data.get_height(Vector3(x, 0.0, z))
		if not is_nan(h):
			return h
	var region := region_for_point(x, z)
	if rust_kernel != null and not region.is_empty():
		var fid := int(FEATURE_CODES.get(str(region.get("feature", "wild")), 0))
		return float(rust_kernel.height_at(x, z, fid))
	if region.is_empty():
		return 0.0
	return terrain.height_at(x, z, region)

func road_distance(x: float, z: float) -> float:
	if rust_kernel != null:
		return float(rust_kernel.road_distance(x, z))
	var p := Vector2(x, z)
	var best := 1.0e9
	for seg: Array in _road_segments:
		var a: Vector2 = seg[0]
		var b: Vector2 = seg[1]
		var ab := b - a
		var t := clampf((p - a).dot(ab) / maxf(0.0001, ab.length_squared()), 0.0, 1.0)
		best = minf(best, p.distance_to(a + ab * t))
	return best

func _mount_wuxia_world() -> bool:
	var scene := load("res://scenes/world/wuxia_world.tscn") as PackedScene
	if scene == null:
		return false
	wuxia_world = scene.instantiate() as Node3D
	if wuxia_world == null:
		return false
	wuxia_world.name = "WuxiaWorld"
	# 在 add_child 触发 _ready() 前配置好移动端/无头模式草海参数，避免先建 25 格 GPUParticles3D 再拆掉重建
	grass_field = wuxia_world.get_node_or_null("WuxiaGrassField") as Node3D
	if DisplayServer.get_name() == "headless" and grass_field != null:
		grass_field.visible = false
		grass_field.process_mode = Node.PROCESS_MODE_DISABLED
	elif OS.has_feature("mobile") and grass_field != null:
		grass_field.set("instance_spacing", 0.42)
		grass_field.set("grid_width", 3)
	add_child(wuxia_world)
	terrain3d = wuxia_world.get_node_or_null("Terrain3D") as Terrain3D
	sky3d = wuxia_world.get_node_or_null("Sky3D") as Sky3D
	if sky3d != null:
		environment = sky3d.environment
		_sun = sky3d.sun
		if _sun == null:
			_sun = sky3d.get_node_or_null("SunLight") as DirectionalLight3D
	if DisplayServer.get_name() == "headless" and grass_field != null:
		grass_field.set_process(false)
		grass_field.set_physics_process(false)
		for gp: Node in grass_field.get_children():
			if gp is GPUParticles3D:
				(gp as GPUParticles3D).emitting = false
	elif OS.has_feature("mobile"):
		if terrain3d != null:
			terrain3d.tessellation_level = 1
		if environment != null:
			environment.ssao_enabled = false
			environment.ssil_enabled = false
	if terrain != null and terrain3d != null:
		terrain.use_terrain3d = true
	return terrain3d != null

func set_active_camera(cam: Camera3D) -> void:
	if terrain3d == null or cam == null:
		return
	terrain3d.set_camera(cam)
	terrain3d.clipmap_target = player if (cam == camera and player != null) else cam

func region_at_player() -> Dictionary:
	return region_for_point(player.global_position.x, player.global_position.z)

# ------------------------------------------------------------------ 环境

func _build_environment() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("#a9c0d8")
	sky_mat.sky_horizon_color = Color("#efe5d2")
	sky_mat.ground_horizon_color = Color("#cbbfa8")
	sky_mat.ground_bottom_color = Color("#5c6258")
	sky_mat.sun_angle_max = 24.0
	sky_mat.sky_energy_multiplier = 1.05
	_sky_mat = sky_mat
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.65
	env.ambient_light_energy = 0.68
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.12
	env.tonemap_white = 8.0
	# glow：只给雾/白衣一点光晕，不让白衣炸开。
	env.glow_enabled = true
	env.glow_intensity = 0.28
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.15
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.glow_strength = 1.0
	# DEPTH 雾 32~96m：近中景写实建筑、石板与人物清晰锐利，远山入薄霭。
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 32.0
	env.fog_depth_end = 96.0
	env.fog_depth_curve = 1.0
	env.fog_light_color = Color("#dce6ee")
	env.fog_light_energy = 0.9
	env.fog_density = 0.28
	env.fog_sky_affect = 0.50
	env.fog_aerial_perspective = 0.42
	env.fog_height = 0.9
	env.fog_height_density = 0.04
	env.ssao_enabled = false
	env.ssil_enabled = false
	env.sdfgi_enabled = false
	env.ssr_enabled = false
	env.volumetric_fog_enabled = false
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.05
	env.adjustment_contrast = 1.10
	env.adjustment_brightness = 1.0
	environment = env
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	# 主光：暖色低角度，从镜头左前方打，3D 人物的脸/衣褶要吃到光；
	# 影子落向画面右后方，blob 影补脚底接触暗部。
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-38.0, -48.0, 0.0)
	sun.light_color = Color("#fff0d6")
	sun.light_energy = 1.75
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 42.0
	sun.shadow_blur = 1.6
	sun.light_angular_distance = 0.9
	sun.shadow_bias = 0.05
	sun.shadow_normal_bias = 1.5
	add_child(sun)
	_sun = sun

	# 冷色补光：从右前方托住脸和衣褶，不投影；与暖主光形成双色。
	var fill := DirectionalLight3D.new()
	fill.name = "Fill"
	fill.rotation_degrees = Vector3(-20.0, 35.0, 0.0)
	fill.light_color = Color("#8fb6db")
	fill.light_energy = 0.65
	fill.shadow_enabled = false
	add_child(fill)
	_fill = fill

func _build_far_scenery() -> void:
	# 世界边缘的兜底地面，避免雾缝里看到虚空。
	var under := PlaneMesh.new()
	under.size = Vector2(420.0, 420.0)
	var umi := MeshInstance3D.new()
	umi.mesh = under
	var umat := StandardMaterial3D.new()
	umat.albedo_color = Color("#5d6451")
	umat.roughness = 1.0
	umi.material_override = umat
	umi.position = Vector3(0.0, -1.6, 0.0)
	umi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(umi)
	# 远方江海环带：村落远景之外的东海与大江水天一色
	var ocean_mesh := PlaneMesh.new()
	ocean_mesh.size = Vector2(900.0, 900.0)
	ocean_mesh.subdivide_width = 16
	ocean_mesh.subdivide_depth = 16
	var ocean_mi := MeshInstance3D.new()
	ocean_mi.name = "FarOceanRiver"
	ocean_mi.mesh = ocean_mesh
	var ocean_mat := ShaderMaterial.new()
	ocean_mat.shader = preload("res://shaders/wuxia_ocean_river.gdshader")
	ocean_mat.set_shader_parameter("deep_color", Color(0.055, 0.18, 0.24, 0.92))
	ocean_mat.set_shader_parameter("shallow_color", Color(0.16, 0.42, 0.45, 0.78))
	ocean_mat.set_shader_parameter("wave_amp", 0.08)
	ocean_mi.material_override = ocean_mat
	ocean_mi.position = Vector3(0.0, -1.35, 0.0)
	ocean_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ocean_mi)

	# 雕琢远山连绵山脉：wuxia_distant_peaks.glb 本身即为半径 165m+ 的 360° 远山环，居中单次挂载以免山体穿进出生点
	var peaks_scene := load("res://assets/models/landmarks/wuxia_distant_peaks.glb") as PackedScene
	if peaks_scene != null:
		var inst := peaks_scene.instantiate()
		inst.name = "FarDistantPeaks"
		if inst is Node3D:
			var p3 := inst as Node3D
			p3.position = Vector3(0.0, -4.0, 0.0)
			p3.scale = Vector3.ONE * 1.15
			for node: Node in p3.find_children("*", "MeshInstance3D", true, false):
				(node as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(inst)
	else:
		var mountain_mat := ShaderMaterial.new()
		mountain_mat.shader = preload("res://shaders/far_mountain.gdshader")
		var specs := [
			Vector3(-118.0, 0.0, -96.0), Vector3(-62.0, 0.0, -132.0),
			Vector3(12.0, 0.0, -138.0), Vector3(78.0, 0.0, -124.0),
			Vector3(132.0, 0.0, -78.0), Vector3(142.0, 0.0, -8.0),
			Vector3(136.0, 0.0, 68.0), Vector3(86.0, 0.0, 128.0),
			Vector3(8.0, 0.0, 142.0), Vector3(-72.0, 0.0, 132.0),
			Vector3(-136.0, 0.0, 74.0), Vector3(-142.0, 0.0, -12.0),
		]
		var mountain_mesh := _make_mountain_ridge_mesh()
		var mountain_xforms: Array[Transform3D] = []
		for i in specs.size():
			var h := 11.0 + float(i % 4) * 2.2
			var w := 95.0 + float(i % 3) * 20.0
			var yaw := float(i) * 0.55
			mountain_xforms.append(Transform3D(
				Basis(Vector3.UP, yaw).scaled(Vector3(w, h, w * 0.85)),
				specs[i] + Vector3(0.0, -2.0, 0.0)))
		_make_multimesh(mountain_mesh, mountain_mat, mountain_xforms, "FarMountains")


func _make_mountain_ridge_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var nx := 24
	var nz := 12
	var grid: Array = []
	for iz in nz + 1:
		var row: Array[Vector3] = []
		var fz := float(iz) / float(nz) - 0.5
		for ix in nx + 1:
			var fx := float(ix) / float(nx) - 0.5
			var radial := clampf(1.0 - sqrt(fx * fx * 3.1 + fz * fz * 3.4), 0.0, 1.0)
			var ridge := sin((fx + 0.5) * PI * 3.0) * 0.16 + cos((fz + 0.5) * PI * 3.5) * 0.11
			var peak := pow(radial, 1.15) * (0.68 + 0.24 * sin(fx * 6.5 + fz * 4.2) + 0.14 * cos(fx * 11.0 - fz * 7.5))
			var y := maxf(0.0, peak + radial * ridge)
			if ix == 0 or ix == nx or iz == 0 or iz == nz:
				y = 0.0
			row.append(Vector3(fx, y, fz))
		grid.append(row)
	for iz in nz:
		for ix in nx:
			var p00: Vector3 = grid[iz][ix]
			var p10: Vector3 = grid[iz][ix + 1]
			var p01: Vector3 = grid[iz + 1][ix]
			var p11: Vector3 = grid[iz + 1][ix + 1]
			st.add_vertex(p00); st.add_vertex(p10); st.add_vertex(p11)
			st.add_vertex(p00); st.add_vertex(p11); st.add_vertex(p01)
	st.generate_normals()
	return st.commit()

## 2–3 层远景剪影：竹/山，雾里只留轮廓，给画面顶部与纵深。
func _build_depth_layers() -> void:
	var layers := [
		{"color": Color("#54685a"), "z": 31.0, "height": 6.0, "xs": [-44.0, -24.0, -16.0]},
		{"color": Color("#5d7364"), "z": 25.0, "height": 5.0, "xs": [-38.0, -20.0]},
		{"color": Color("#667c6c"), "z": 19.0, "height": 4.0, "xs": [-46.0, -12.0]},
	]
	for layer: Dictionary in layers:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = layer["color"]
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.roughness = 1.0
		var xs: Array = layer["xs"]
		var stalk_mesh := CylinderMesh.new()
		stalk_mesh.top_radius = 0.035
		stalk_mesh.bottom_radius = 0.09
		stalk_mesh.height = 1.0
		stalk_mesh.radial_segments = 5
		var leaf_mesh := _make_depth_spray_mesh()
		var stalk_xforms: Array[Transform3D] = []
		var leaf_xforms: Array[Transform3D] = []
		for i in xs.size():
			var clump_pos := Vector3(xs[i] + float(i % 2) * 2.2, 0.0,
				float(layer["z"]) + float(i % 3) * 2.0)
			for s in 3:
				var h := float(layer["height"]) + float(s) * 1.1
				var stalk_pos := clump_pos + Vector3(float(s - 1) * 0.55, h * 0.5, float(s) * 0.3)
				var stalk_basis := Basis.from_euler(Vector3(0.0, 0.0, deg_to_rad(float(s - 1) * 3.0)))
				stalk_basis = stalk_basis.scaled(Vector3(1.0, h, 1.0))
				stalk_xforms.append(Transform3D(stalk_basis, stalk_pos))
				for k in 2:
					var leaf_pos := clump_pos + Vector3(
						float(s - 1) * 0.55,
						h - 0.7 + float(k) * 0.35,
						float(s) * 0.3)
					var leaf_basis := Basis(Vector3.UP, deg_to_rad(float(k) * 75.0))
					leaf_xforms.append(Transform3D(leaf_basis, leaf_pos))
		_make_multimesh(stalk_mesh, mat, stalk_xforms, "DepthStalks_%d" % int(layer["z"]))
		_make_multimesh(leaf_mesh, mat, leaf_xforms, "DepthLeaves_%d" % int(layer["z"]))


func _make_depth_spray_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 6:
		var ang := float(i) * TAU / 6.0
		var dir := Vector3(cos(ang), 0.35, sin(ang)).normalized()
		var side := Vector3(-sin(ang), 0.0, cos(ang)) * 0.14
		var tip := dir * 1.15 - Vector3(0.0, 0.25, 0.0)
		st.add_vertex(-side); st.add_vertex(side); st.add_vertex(tip)
	st.generate_normals()
	return st.commit()

## 保留调用入口但移除遮挡镜头的上方悬空方块树枝，保持视野开阔。
func _build_foreground() -> void:
	pass

## 远景/前景静态装饰统一走 MultiMesh：同材质同网格只占 1 个渲染对象。
func _make_multimesh(mesh: Mesh, material: Material, xforms: Array[Transform3D],
		node_name: String) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = material
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	return mmi

static var _cached_mist_tex: ImageTexture = null

func _make_mist_texture() -> ImageTexture:
	if _cached_mist_tex != null:
		return _cached_mist_tex
	if DisplayServer.get_name() == "headless":
		var tiny := Image.create(1, 1, false, Image.FORMAT_RGBA8)
		tiny.fill(Color(1.0, 1.0, 1.0, 0.0))
		_cached_mist_tex = ImageTexture.create_from_image(tiny)
		return _cached_mist_tex
	var rng := RandomNumberGenerator.new()
	rng.seed = 7719
	var w := 64
	var h := 32
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(1.0, 1.0, 1.0, 0.0))
	var blobs: Array[Vector3] = []
	for i in 12:
		blobs.append(Vector3(rng.randf_range(4.0, 60.0), rng.randf_range(6.0, 26.0),
			rng.randf_range(4.0, 11.5)))
	for y in h:
		for x in w:
			var a := 0.0
			for b: Vector3 in blobs:
				var dx := float(x) - b.x
				var dy := (float(y) - b.y) * 1.8
				var d2 := (dx * dx + dy * dy) / (b.z * b.z)
				if d2 < 1.0:
					a += (1.0 - d2) * 0.32
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(a, 0.0, 0.72)))
	_cached_mist_tex = ImageTexture.create_from_image(img)
	return _cached_mist_tex

func _build_mist() -> void:
	var tex := _make_mist_texture()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_texture = tex
	mat.albedo_color = Color(0.93, 0.96, 1.0, 0.30)
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	mat.render_priority = 2
	var cards := [
		Vector3(-33.0, 2.2, 19.0), Vector3(-51.0, 2.6, 13.0),
		Vector3(-14.0, 2.4, 10.0), Vector3(-42.0, 1.8, 26.0),
	]
	for i in 4:
		var quad := QuadMesh.new()
		quad.size = Vector2(30.0 + float(i % 2) * 8.0, 6.5)
		var mi := MeshInstance3D.new()
		mi.name = "Mist"
		mi.mesh = quad
		mi.material_override = mat
		mi.position = cards[i]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_mist.append(mi)
		_mist_bases.append(cards[i])

func _build_post_fx() -> void:
	if not ResourceLoader.exists("res://shaders/ink_post.gdshader"):
		return
	_post_layer = CanvasLayer.new()
	_post_layer.name = "InkPost"
	_post_layer.layer = 5
	add_child(_post_layer)
	var rect := ColorRect.new()
	rect.name = "PostRect"
	rect.position = Vector2.ZERO
	rect.size = get_viewport().get_visible_rect().size
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	get_viewport().size_changed.connect(func() -> void:
		if is_instance_valid(rect):
			rect.size = get_viewport().get_visible_rect().size
	)
	var shader := load("res://shaders/ink_post.gdshader") as Shader
	var mat := ShaderMaterial.new()
	mat.shader = shader
	rect.material = mat
	_post_layer.add_child(rect)

# ------------------------------------------------------------------ 玩家 / 相机

func _build_player() -> void:
	player = ExplorerPlayer.new()
	player.name = "ShenYan"
	var y := ground_height_at(spawn.x, spawn.z)
	player.position = Vector3(spawn.x, y + 0.1, spawn.z)
	add_child(player)
	player.set_facing(spawn_facing)
	player.set_active(false)

func _build_camera() -> void:
	camera = PlayerCamera.new()
	camera.target = player
	camera.name = "FollowCamera"
	add_child(camera)
	if player != null:
		player.camera_ref = camera
	camera.snap()

# ------------------------------------------------------------------ NPC

func _spawn_story_npc(npc_id: String, display: String, point: String, region_id: String,
		pos: Vector2, sprite_id: String, tint: Color, height_m: float, personality: String = "plain",
		wander_r: float = 2.4) -> void:
	var npc := WorldNpc.new()
	npc.npc_id = npc_id
	npc.display_name = display
	npc.interact_point = point
	npc.sprite_id = sprite_id
	npc.sprite_tint = tint
	npc.height_m = height_m
	npc.personality = personality
	npc.identity = "story"
	npc.portrait = str(PORTRAITS.get(npc_id, PORTRAITS.get(sprite_id, "")))
	npc.identity_label = "故人"
	npc.region = region_id
	npc.home = pos
	npc.wander_radius = wander_r
	npc.player_ref = player
	npc.world_ref = self
	npc.position = Vector3(pos.x, ground_height_at(pos.x, pos.y), pos.y)
	add_child(npc)
	_add_npc_collider(npc)
	npcs[npc_id] = npc

func _spawn_generated_npc(data: Dictionary) -> void:
	var npc := WorldNpc.new()
	npc.npc_id = str(data.get("id", ""))
	npc.display_name = str(data.get("name", "路人"))
	npc.interact_point = ""
	npc.sprite_id = str(data.get("sprite", "shenyan"))
	npc.sprite_tint = Color.from_string(str(data.get("tint", "#ffffff")), Color.WHITE)
	npc.height_m = float(data.get("height_m", 1.68))
	npc.personality = str(data.get("personality", "plain"))
	npc.identity = str(data.get("identity", "villager"))
	npc.identity_label = str(data.get("identity_label", "村民"))
	npc.region = str(data.get("region", ""))
	npc.portrait = str(data.get("portrait", ""))
	npc.greetings = data.get("greetings", [])
	npc.idle_lines = data.get("idle_lines", [])
	var home_raw: Variant = data.get("home", [0.0, 0.0])
	var home := Vector2(float((home_raw as Array)[0]), float((home_raw as Array)[1]))
	npc.home = home
	npc.wander_radius = clampf(float(data.get("radius", 3.5)) * 1.65, 4.0, 8.5)
	npc.player_ref = player
	npc.world_ref = self
	npc.position = Vector3(home.x, ground_height_at(home.x, home.y), home.y)
	add_child(npc)
	_add_npc_collider(npc)
	npcs[npc.npc_id] = npc

func _add_npc_collider(npc: WorldNpc) -> void:
	var body := StaticBody3D.new()
	body.name = "Collider"
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = Vector3(0.0, 0.85, 0.0)
	var cs := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 0.34
	shape.height = 1.6
	cs.shape = shape
	body.add_child(cs)
	npc.add_child(body)

func _build_npcs() -> void:
	# 全三章剧情人物：本地自然随机漫步 + 第一章村口/竹林 + 第二章山门/驿亭 + 第三章石阶/清溪庵。
	_spawn_story_npc("zhoubo", "周伯", "village.zhoubo", "village",
		Vector2(-36.0, 40.0), "zhoubo", Color("#d9c7a8"), 1.60, "plain", 2.8)
	_spawn_story_npc("mingcheng", "明澄", "village.mingcheng", "village",
		Vector2(-24.0, 38.0), "mingcheng", Color("#d8dde4"), 1.74, "warm", 2.8)
	_spawn_story_npc("linzhaowan", "林照晚", "bamboo.linzhaowan", "bamboo",
		Vector2(-40.0, -20.0), "linzhaowan", Color("#ead7da"), 1.63, "plain", 2.2)
	_spawn_story_npc("liheng", "厉横", "bamboo.liheng", "bamboo",
		Vector2(-21.0, -36.0), "liheng", Color("#c7d0da"), 1.85, "gruff", 1.6)
	_spawn_story_npc("gesancheng", "葛三秤", "yiting.gesancheng", "farmland",
		Vector2(-86.0, 30.0), "gesancheng", Color("#d7c5a6"), 1.72, "gruff", 2.8)
	_spawn_story_npc("stair_dashou", "药行打手", "stair.dashou", "mountain_road",
		Vector2(28.0, -22.0), "yaoxing_dashou", Color("#c8c2b8"), 1.78, "gruff", 1.6)
	_spawn_story_npc("chutie", "褚铁", "hermitage.chutie", "shrine",
		Vector2(88.0, 24.0), "liheng", Color("#a9b0b8"), 1.84, "gruff", 2.2)
	_spawn_story_npc("wensu", "闻素", "hermitage.wensu", "shrine",
		Vector2(94.0, 18.0), "linzhaowan", Color("#cfd8d5"), 1.66, "plain", 2.8)
	# 模板池散人：18 个，确定性分布到 8 个区块。
	var generated := NpcDB.generate()
	for data: Dictionary in generated:
		_spawn_generated_npc(data)

func _add_dynamic_npc(data: Dictionary) -> void:
	if npcs.has(str(data.get("id", ""))):
		return
	_spawn_generated_npc(data)

# ------------------------------------------------------------------ 机缘

func _build_encounters() -> void:
	encounter_manager = EncounterManager.new()
	encounter_manager.name = "Encounters"
	add_child(encounter_manager)
	encounter_manager.setup(self, player, regions)

func _build_chests() -> void:
	chests.clear()
	for spec: Dictionary in HIDDEN_CHEST_SPECS:
		var chest: Node3D = ChestScript.new()
		var p2: Vector2 = spec["pos"] as Vector2
		var py := ground_height_at(p2.x, p2.y)
		chest.position = Vector3(p2.x, py, p2.y)
		chest.call("setup", spec, player)
		add_child(chest)
		chests.append(chest)

func _sync_chests() -> void:
	for chest: Node3D in chests:
		if chest == null or not is_instance_valid(chest):
			continue
		var cid := str(chest.get("chest_id"))
		chest.call("sync_opened", GameState.is_chest_opened(cid))

func reveal_nearby_chests(radius: float = 30.0) -> int:
	if player == null:
		return 0
	var count := 0
	for chest: Node3D in chests:
		if chest == null or not is_instance_valid(chest):
			continue
		if bool(chest.get("opened")):
			continue
		if player.global_position.distance_to(chest.global_position) <= radius:
			if not bool(chest.get("revealed")):
				count += 1
			chest.call("reveal")
	if encounter_manager != null:
		encounter_manager.reveal_nearby(player.global_position, radius)
	return count

## 融合《江湖武林重制》飘落花瓣/竹叶氛围：用 GPUParticles3D 渲染，不占 MultiMesh 实例预算。
func _build_ambient_petals() -> void:
	var p := GPUParticles3D.new()
	p.name = "AmbientPetals"
	p.amount = 18
	p.lifetime = 6.0
	p.preprocess = 3.0
	p.visibility_aabb = AABB(Vector3(-16.0, -4.0, -16.0), Vector3(32.0, 12.0, 32.0))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(11.0, 0.5, 11.0)
	pm.direction = Vector3(0.25, -1.0, 0.15)
	pm.spread = 22.0
	pm.gravity = Vector3(0.08, -0.35, 0.04)
	pm.initial_velocity_min = 0.25
	pm.initial_velocity_max = 0.55
	pm.angular_velocity_min = -45.0
	pm.angular_velocity_max = 45.0
	pm.color = Color(0.55, 0.62, 0.36, 0.72)
	p.process_material = pm
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var v_tip := Vector3(0.045, 0.0, 0.0)
	var v_base := Vector3(-0.045, 0.0, 0.0)
	var v_l := Vector3(0.0, 0.0, -0.012)
	var v_r := Vector3(0.0, 0.0, 0.012)
	st.add_vertex(v_base); st.add_vertex(v_r); st.add_vertex(v_tip)
	st.add_vertex(v_base); st.add_vertex(v_tip); st.add_vertex(v_l)
	st.generate_normals()
	var leaf_mesh := st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.75
	mat.albedo_color = Color(0.55, 0.62, 0.36, 0.72)
	leaf_mesh.surface_set_material(0, mat)
	p.draw_pass_1 = leaf_mesh
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	_petal_particles = p

func _update_ambient_petals(_delta: float) -> void:
	if _petal_particles != null and player != null:
		_petal_particles.global_position = player.global_position + Vector3(0.0, 5.2, 0.0)

# ------------------------------------------------------------------ 分块加载

func update_chunks(force: bool = false) -> void:
	var coord := chunk_coord_for_pos(player.global_position)
	if not force and coord == _current_chunk:
		return
	_current_chunk = coord
	var cells := int(world_cfg.get("cells", 4))
	var wanted: Dictionary = {}
	for dz in range(-CHUNK_RADIUS, CHUNK_RADIUS + 1):
		for dx in range(-CHUNK_RADIUS, CHUNK_RADIUS + 1):
			var c := Vector2i(coord.x + dx, coord.y + dz)
			if c.x < 0 or c.y < 0 or c.x >= cells or c.y >= cells:
				continue
			wanted[c] = true
	var changed := false
	for existing: Vector2i in _chunks.keys():
		if not wanted.has(existing):
			_unload_chunk(existing)
			changed = true
	for c: Vector2i in wanted.keys():
		if not _chunks.has(c):
			_load_chunk(c)
			changed = true
	if changed or _static_dirty:
		_static_dirty = false
		_rebuild_static_batches()
	_sync_npcs()
	_update_region_tint()

func _load_chunk(coord: Vector2i) -> void:
	var region: Dictionary = region_by_chunk.get(coord, {})
	if region.is_empty():
		return
	var node := terrain.build(region, coord)
	add_child(node)
	_chunks[coord] = node
	var region_id := str(region.get("id", ""))
	var count := int(_loaded_region_counts.get(region_id, 0)) + 1
	_loaded_region_counts[region_id] = count
	loaded_regions[region_id] = true
	if count == 1 and encounter_manager != null:
		encounter_manager.on_region_loaded(region)

func _unload_chunk(coord: Vector2i) -> void:
	var node: Node3D = _chunks.get(coord, null)
	if node == null:
		return
	_chunks.erase(coord)
	node.queue_free()
	var region: Dictionary = region_by_chunk.get(coord, {})
	var region_id := str(region.get("id", ""))
	var count := maxi(0, int(_loaded_region_counts.get(region_id, 0)) - 1)
	_loaded_region_counts[region_id] = count
	if count == 0:
		loaded_regions.erase(region_id)
		if encounter_manager != null:
			encounter_manager.on_region_unloaded(region_id)

## 把当前已加载区块里的静态几何做跨区块全局批处理：
## 1) StaticBatch_* MeshInstance 按“材质 + 投影”合成 1 个 MeshInstance；
## 2) 草丛/石子/花/竹叶等 MultiMesh 按“mesh + 材质 + 投影 + 可见距离”
##    把 9 个区块的实例合成 1 个 MultiMesh。
## StaticBatch 节点只隐藏；MultiMesh 节点先降级为 chunk meta 数据再释放，
## 避免树里的 MultiMesh 实例数翻倍。区块卸载时数据随区块一起 free。
func _rebuild_static_batches() -> void:
	if _static_root == null:
		return
	for child: Node in _static_root.get_children():
		_static_root.remove_child(child)
		child.free()
	_merge_static_meshes()
	_merge_multimeshes()

func _merge_static_meshes() -> void:
	var groups: Dictionary = {}
	# 所有静态投影合并成 1 个 SHADOWS_ONLY 网格：主几何不再各带 2 个
	# shadow split 对象，阴影贴图深度完全一致。
	var shadow_st := SurfaceTool.new()
	shadow_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var shadow_any := false
	for coord: Vector2i in _chunks.keys():
		var chunk := _chunks[coord] as Node3D
		if chunk == null or not is_instance_valid(chunk):
			continue
		for child: Node in chunk.get_children():
			var mi := child as MeshInstance3D
			if mi == null or mi.mesh == null or mi.material_override == null:
				continue
			if not mi.name.begins_with("StaticBatch_"):
				continue
			# 主几何按材质合并（投影状态不再进 key：主几何统一不投影）。
			var key := int(mi.material_override.get_instance_id())
			if not groups.has(key):
				groups[key] = []
			(groups[key] as Array).append([mi, chunk.transform])
			if mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				for s in mi.mesh.get_surface_count():
					shadow_st.append_from(mi.mesh, s, chunk.transform)
				shadow_any = true
			mi.visible = false
	for key: int in groups.keys():
		var items: Array = groups[key]
		var mat: Material = (items[0][0] as MeshInstance3D).material_override
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for item: Array in items:
			var src := item[0] as MeshInstance3D
			var xf: Transform3D = item[1]
			for s in src.mesh.get_surface_count():
				st.append_from(src.mesh, s, xf)
		var merged := st.commit()
		if merged == null or merged.get_surface_count() == 0:
			continue
		var out := MeshInstance3D.new()
		out.name = "StaticGlobal_%d" % key
		out.mesh = merged
		out.material_override = mat
		out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		out.visibility_range_end = 90.0
		_static_root.add_child(out)
	if shadow_any:
		var shadow_mesh := shadow_st.commit()
		if shadow_mesh != null and shadow_mesh.get_surface_count() > 0:
			var shadow_mi := MeshInstance3D.new()
			shadow_mi.name = "StaticShadowCaster"
			shadow_mi.mesh = shadow_mesh
			var shadow_mat := StandardMaterial3D.new()
			shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			shadow_mat.cull_mode = BaseMaterial3D.CULL_BACK
			shadow_mi.material_override = shadow_mat
			shadow_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			_static_root.add_child(shadow_mi)

## 区块 MultiMesh 先“降级”为纯数据（chunk meta "mm_data"），再释放节点：
## 这样树里不会同时存在区块原实例和全局合并实例，MultiMesh 实例预算不翻倍。
func _merge_multimeshes() -> void:
	var groups: Dictionary = {}
	for coord: Vector2i in _chunks.keys():
		var chunk := _chunks[coord] as Node3D
		if chunk == null or not is_instance_valid(chunk):
			continue
		var entries: Array = []
		if chunk.has_meta("mm_data"):
			entries = chunk.get_meta("mm_data")
		else:
			for child: Node in chunk.get_children():
				var mmi := child as MultiMeshInstance3D
				if mmi == null or mmi.multimesh == null or mmi.multimesh.instance_count == 0:
					continue
				var src := mmi.multimesh
				if src.mesh == null or mmi.material_override == null:
					continue
				var entry := {
					"mesh": src.mesh,
					"mat": mmi.material_override,
					"shadow": mmi.cast_shadow,
					"range": mmi.visibility_range_end,
					"name": mmi.name,
					"format": src.transform_format,
					"use_colors": src.use_colors,
					"use_custom": src.use_custom_data,
					"xforms": [],
					"colors": [],
					"custom": [],
				}
				var xforms: Array = entry["xforms"]
				var colors: Array = entry["colors"]
				var custom: Array = entry["custom"]
				for i in src.instance_count:
					xforms.append(src.get_instance_transform(i))
					if src.use_colors:
						colors.append(src.get_instance_color(i))
					if src.use_custom_data:
						custom.append(src.get_instance_custom_data(i))
				entries.append(entry)
				mmi.free()
			chunk.set_meta("mm_data", entries)
		for entry_variant: Variant in entries:
			var entry: Dictionary = entry_variant
			var key := "%d:%d:%d:%.1f" % [
				(entry["mesh"] as Mesh).get_instance_id(),
				(entry["mat"] as Material).get_instance_id(),
				int(entry["shadow"]), float(entry["range"]),
			]
			if not groups.has(key):
				groups[key] = []
			(groups[key] as Array).append([entry, chunk.transform])
	for key: String in groups.keys():
		var items: Array = groups[key]
		var first: Dictionary = items[0][0]
		var total := 0
		for item: Array in items:
			total += (item[0]["xforms"] as Array).size()
		if total == 0:
			continue
		var mm := MultiMesh.new()
		mm.transform_format = int(first["format"])
		mm.use_colors = bool(first["use_colors"])
		mm.use_custom_data = bool(first["use_custom"])
		mm.mesh = first["mesh"] as Mesh
		mm.instance_count = total
		var k := 0
		for item: Array in items:
			var entry: Dictionary = item[0]
			var xf: Transform3D = item[1]
			var xforms: Array = entry["xforms"]
			var colors: Array = entry["colors"]
			var custom: Array = entry["custom"]
			for i in xforms.size():
				mm.set_instance_transform(k, xf * (xforms[i] as Transform3D))
				if mm.use_colors:
					mm.set_instance_color(k, colors[i] as Color)
				if mm.use_custom_data:
					mm.set_instance_custom_data(k, custom[i] as Color)
				k += 1
		var out := MultiMeshInstance3D.new()
		out.name = "MMGlobal_%s" % str(first["name"])
		out.multimesh = mm
		out.material_override = first["mat"] as Material
		out.cast_shadow = int(first["shadow"])
		out.visibility_range_end = float(first["range"])
		_static_root.add_child(out)

func loaded_chunk_count() -> int:
	return _chunks.size()

func loaded_chunk_ids() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for key: Vector2i in _chunks.keys():
		out.append(key)
	out.sort()
	return out

func is_region_loaded(region_id: String) -> bool:
	return loaded_regions.has(region_id)

# ------------------------------------------------------------------ 状态/色调

func _sync_npcs() -> void:
	# 动态迁移林照晚与厉横到当前章节对应的剧情点。
	_relocate_story_npc("linzhaowan", GameState.linzhaowan_point())
	_relocate_story_npc("liheng", GameState.liheng_point())
	for npc_id: String in npcs:
		var npc := npcs[npc_id] as WorldNpc
		if npc == null:
			continue
		var active := is_region_loaded(npc.region)
		if npc.is_story():
			active = active and npc.interact_point != "" and GameState.is_point_visible(npc.interact_point)
		var should_dormant := not active
		if npc.dormant != should_dormant:
			npc.set_dormant(should_dormant)
		if npc.is_story() and not npc.dormant:
			var dlg := DialogueDB.pick_dialogue(npc.interact_point)
			var dlg_id := str(dlg.get("id", ""))
			var has_story := not dlg.is_empty() and not dlg_id.ends_with("_idle") and not dlg_id.ends_with("_replay")
			npc.set_quest_marker(has_story, not dlg_id.begins_with("bc_") and not dlg_id.contains("_side_"))

func _relocate_story_npc(npc_id: String, target_point: String) -> void:
	var npc := npcs.get(npc_id, null) as WorldNpc
	if npc == null:
		return
	if target_point == "":
		npc.interact_point = ""
		return
	if npc.interact_point == target_point:
		return
	var spec: Dictionary = STORY_POINT_COORDS.get(target_point, {})
	if spec.is_empty():
		return
	npc.relocate(str(spec["region"]), target_point, spec["pos"] as Vector2)

func _update_atmosphere(delta: float) -> void:
	if environment == null:
		return
	var tod := GameClock.time_of_day()
	var w := GameClock.weather
	if sky3d != null:
		var region := region_at_player() if player != null else {}
		var feat := str(region.get("feature", "village"))
		var target_time := 14.20
		var target_fog_den := 0.24
		var target_fog_end := 135.0
		if feat in ["bamboo", "brook", "shrine", "cliff"]:
			target_time = 14.60
			target_fog_den = 0.34
			target_fog_end = 108.0
		match tod:
			"dawn":
				target_time = 6.40
			"dusk":
				target_time = 17.65
			"night":
				target_time = 22.10
		if w == "mist":
			target_fog_den = 0.48
			target_fog_end = 92.0
		elif w == "rain":
			target_fog_den = 0.44
			target_fog_end = 98.0
		var sk := clampf(delta * 0.55, 0.0, 1.0)
		sky3d.current_time = lerpf(sky3d.current_time, target_time, sk)
		environment.fog_density = lerpf(environment.fog_density, target_fog_den, sk)
		environment.fog_depth_end = lerpf(environment.fog_depth_end, target_fog_end, sk)
		return
	if _sun == null or _sky_mat == null:
		return
	var sun_col := Color("#fff0d6")
	var sun_e := 1.70
	var amb_e := 0.65
	var sky_top := Color("#a9c0d8")
	var sky_hor := Color("#efe5d2")
	var fog_col := Color("#dce6ee")
	var fog_den := 0.40
	match tod:
		"dawn":
			sun_col = Color("#ffcca0")
			sun_e = 1.05
			amb_e = 0.32
			sky_top = Color("#8ba4c4")
			sky_hor = Color("#f2cfaf")
			fog_col = Color("#e3d6cc")
		"dusk":
			sun_col = Color("#ffaa72")
			sun_e = 1.08
			amb_e = 0.30
			sky_top = Color("#6e7aa3")
			sky_hor = Color("#e8a87c")
			fog_col = Color("#d8b9a6")
		"night":
			sun_col = Color("#9db8e0")
			sun_e = 0.58
			amb_e = 0.24
			sky_top = Color("#24304a")
			sky_hor = Color("#4a5c78")
			fog_col = Color("#4a5a70")
	if w == "mist":
		fog_den = 0.58
		sun_e *= 0.88
	elif w == "rain":
		fog_den = 0.52
		sun_e *= 0.78
		sky_top = sky_top.lerp(Color("#667686"), 0.4)
		sky_hor = sky_hor.lerp(Color("#9aa8b4"), 0.4)
	var k := clampf(delta * 0.45, 0.0, 1.0)
	_sun.light_color = _sun.light_color.lerp(sun_col, k)
	_sun.light_energy = lerpf(_sun.light_energy, sun_e, k)
	environment.ambient_light_energy = lerpf(environment.ambient_light_energy, amb_e, k)
	environment.fog_light_color = environment.fog_light_color.lerp(fog_col, k)
	environment.fog_density = lerpf(environment.fog_density, fog_den, k)
	_sky_mat.sky_top_color = _sky_mat.sky_top_color.lerp(sky_top, k)
	_sky_mat.sky_horizon_color = _sky_mat.sky_horizon_color.lerp(sky_hor, k)

## 听风剑意：返回最近的待推进剧情人物或未探索机缘点，供罗盘提示使用。
func nearest_sense_target() -> Dictionary:
	if player == null:
		return {}
	var p := Vector2(player.global_position.x, player.global_position.z)
	var best_story := {}
	var best_story_d := 1.0e9
	for npc_id: String in npcs:
		var npc := npcs[npc_id] as WorldNpc
		if npc == null or not npc.is_story() or npc.interact_point == "":
			continue
		if not GameState.is_point_visible(npc.interact_point):
			continue
		var dlg := DialogueDB.pick_dialogue(npc.interact_point)
		var dlg_id := str(dlg.get("id", ""))
		if dlg.is_empty() or dlg_id.ends_with("_idle") or dlg_id.ends_with("_replay"):
			continue
		var pos2 := Vector2(npc.home.x, npc.home.y)
		var d := p.distance_to(pos2)
		if d < best_story_d:
			best_story_d = d
			best_story = {
				"kind": "story",
				"name": npc.display_name,
				"region": region_display_name(npc.region),
				"pos": pos2,
				"dist": d,
			}
	var best_enc := {}
	var best_enc_d := 1.0e9
	for node: Node in get_tree().get_nodes_in_group("interactable"):
		if node is EncounterNode:
			var enc := node as EncounterNode
			if enc.used:
				continue
			var pos2 := Vector2(enc.global_position.x, enc.global_position.z)
			var d := p.distance_to(pos2)
			if d < best_enc_d:
				best_enc_d = d
				best_enc = {
					"kind": "encounter",
					"name": enc.display_title,
					"region": region_display_name(enc.region_id),
					"pos": pos2,
					"dist": d,
				}
	# 20m 内有未开宝箱或奇遇优先提示，否则指引最近的剧情人物。
	for chest: Node3D in chests:
		if chest == null or not is_instance_valid(chest) or bool(chest.get("opened")):
			continue
		var cpos2 := Vector2(chest.global_position.x, chest.global_position.z)
		var cd := p.distance_to(cpos2)
		if cd < best_enc_d and cd <= 30.0:
			best_enc_d = cd
			best_enc = {
				"kind": "chest",
				"name": str(chest.get("title")),
				"region": region_display_name(str(chest.get("region_id"))),
				"pos": cpos2,
				"dist": cd,
			}
	if not best_enc.is_empty() and best_enc_d < 24.0:
		return best_enc
	if not best_story.is_empty():
		return best_story
	return best_enc

func region_display_name(region_id: String) -> String:
	for r: Dictionary in regions:
		if str(r.get("id", "")) == region_id:
			return str(r.get("name", region_id))
	return region_id

func compass_direction(from_pos: Vector2, to_pos: Vector2) -> String:
	var v := to_pos - from_pos
	if v.length() < 2.5:
		return "身旁"
	# 世界坐标：-Z 为北，+Z 为南，+X 为东，-X 为西。
	var angle := rad_to_deg(atan2(v.x, -v.y))
	if angle < 0.0:
		angle += 360.0
	var dirs: Array[String] = ["正北", "东北", "正东", "东南", "正南", "西南", "正西", "西北"]
	return dirs[int(round(angle / 45.0)) % 8]

func apply_state() -> void:
	_sync_npcs()
	_sync_chests()

func _update_region_tint() -> void:
	var region := region_at_player()
	if region.is_empty() or player == null:
		return
	var tint_raw: Variant = (region.get("palette", {}) as Dictionary).get("tint", [1.0, 1.0, 1.0])
	var tint := Color(1.0, 1.0, 1.0)
	if typeof(tint_raw) == TYPE_ARRAY and (tint_raw as Array).size() >= 3:
		# 幅度限制在 ±8%，避免角色被环境色染脏。
		tint = Color(
			clampf(float((tint_raw as Array)[0]), 0.92, 1.08),
			clampf(float((tint_raw as Array)[1]), 0.92, 1.08),
			clampf(float((tint_raw as Array)[2]), 0.92, 1.08)
		)
	player.set_region_tint(tint)
	for npc_id: String in npcs:
		var npc := npcs[npc_id] as WorldNpc
		if npc == null or npc.dormant:
			continue
		# NPC 的基础色（含 ±8% 微调）在 CharacterModel 内部，这里只传区域色温。
		npc.set_region_tint(tint)

## 同屏 NPC 预算：按距离排序，只让最近的 10 个渲染/更新。
func _update_npc_budget() -> void:
	if player == null:
		return
	var p := player.global_position
	if rust_kernel != null:
		var active_npcs: Array[WorldNpc] = []
		var positions := PackedVector3Array()
		for npc_id: String in npcs:
			var npc := npcs[npc_id] as WorldNpc
			if npc == null or npc.dormant:
				continue
			active_npcs.append(npc)
			positions.append(npc.global_position)
		if not active_npcs.is_empty():
			var states: PackedInt32Array = rust_kernel.compute_npc_budget(
				p, positions, NPC_RENDER_BUDGET, NPC_HIDE_DIST, NPC_FREEZE_DIST)
			for i in active_npcs.size():
				var npc := active_npcs[i]
				var st := int(states[i])
				var dist := npc.global_position.distance_to(p)
				npc.set_scene_budget(st != 0, dist)
		return
	var candidates: Array = []
	for npc_id: String in npcs:
		var npc := npcs[npc_id] as WorldNpc
		if npc == null or npc.dormant:
			continue
		var d := npc.global_position.distance_to(p)
		candidates.append([d, npc])
	candidates.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	for i in candidates.size():
		var item: Array = candidates[i]
		var npc := item[1] as WorldNpc
		var dist := float(item[0])
		npc.set_scene_budget(i < NPC_RENDER_BUDGET and dist <= NPC_HIDE_DIST, dist)

func get_npc(npc_id: String) -> WorldNpc:
	return npcs.get(npc_id, null) as WorldNpc
