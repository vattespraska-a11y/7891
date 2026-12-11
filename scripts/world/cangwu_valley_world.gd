class_name CangwuValleyWorld
extends Node3D
## 苍梧山·断魂谷（192m×192m 黄金路径 3×3 实景场景控制器）。
## - 地形：加载 Blender 5.3 导出的 SM_Terrain_{x}_{y}_LOD0..2 / _M_LOD0..2（按端自动切换），
##         使用 Godot 4 原生 visibility_range_begin/end 三级 LOD 与微法线三平面材质。
## - 碰撞：用 193x193 高度图数组构建 HeightMapShape3D + 建筑基础图元碰撞，
##         严禁运行时调用 create_trimesh_shape() / create_convex_shape()。
## - 地标与植被：复用项目已有高精度 PBR 武侠建筑/自然高模库（assets/models/），
##               缺失时自动回退至 assets/cangwu/ 导出模型；散布走 MultiMeshInstance3D。

const MANIFEST_PATH := "res://assets/cangwu/data/cangwu_manifest.json"
const HEIGHTMAP_PATH := "res://assets/cangwu/data/cangwu_heightmap.png"
const SPLAT_SHADER := preload("res://shaders/cangwu_terrain_triplanar.gdshader")
const FOLIAGE_WIND_SHADER := preload("res://shaders/cangwu_foliage_wind.gdshader")
const BROOK_WATER_SHADER := preload("res://shaders/brook_water.gdshader")

## 优先复用的高精度 PBR 武侠地标配置（按 BuildingFactory.spawn_glb 贴地对齐 y=0）
const PBR_LANDMARK_OVERRIDES := {
	"valley_gate": {"path": "res://assets/models/buildings/wuxia_mountain_gate.glb", "height": 9.2},
	"pavilion": {"path": "res://assets/models/buildings/wuxia_bamboo_pavilion.glb", "height": 7.2},
	"sword_hall": {"path": "res://assets/models/buildings/wuxia_hall.glb", "height": 9.5},
	"stele": {"path": "res://assets/models/props/prop_ancient_stele.glb", "height": 3.2},
	"taihu": {"path": "res://assets/models/nature/wuxia_moss_rock.glb", "height": 3.1},
	"lantern": {"path": "res://assets/models/buildings/wuxia_stone_lantern.glb", "height": 2.3},
}

var manifest: Dictionary = {}
var world_size := 192.0
var half_world := 96.0
var chunk_size := 64.0
var chunks_per_side := 3
var height_grid_size := 193
var height_min := -8.0
var height_max := 40.0

var player: ExplorerPlayer
var camera: PlayerCamera
var environment: Environment
var factory: BuildingFactory

var _heights: PackedFloat32Array = PackedFloat32Array()
var _terrain_mat: ShaderMaterial
var _mist: Array[MeshInstance3D] = []
var _mist_bases: Array[Vector3] = []
var _t := 0.0
var _initialized := false

func _ready() -> void:
	if not _load_manifest():
		push_error("CangwuValleyWorld: 无法读取 manifest: " + MANIFEST_PATH)
		return
	factory = BuildingFactory.new(20261205)
	_load_height_grid()
	_build_environment()
	_build_terrain_chunks()
	_build_terrain_collision()
	_build_landmarks()
	_build_valley_stream()
	_build_scatter_multimeshes()
	_build_mist()
	_build_player_and_camera()
	_initialized = true
	print("CANGWU_SCENE ready player_pos=%s mmi_count=%d" % [
		str(player.global_position if player != null else Vector3.ZERO),
		find_children("*", "MultiMeshInstance3D", true, false).size(),
	])

func _exit_tree() -> void:
	_mist.clear()
	_mist_bases.clear()
	factory = null

func _process(delta: float) -> void:
	if not visible:
		return
	_t += delta
	for i in _mist.size():
		var m := _mist[i]
		if m != null and is_instance_valid(m):
			var b := _mist_bases[i]
			m.position = b + Vector3(sin(_t * 0.06 + float(i) * 1.4) * 2.4, sin(_t * 0.09 + float(i)) * 0.25, 0.0)

func set_world_active(active_flag: bool) -> void:
	visible = active_flag
	set_process(active_flag)
	set_physics_process(active_flag)
	if player != null:
		player.set_active(active_flag)
		player.set_physics_process(active_flag)
	if camera != null:
		camera.current = active_flag
		camera.orbit_enabled = active_flag
		camera.set_process(active_flag)
		camera.set_process_unhandled_input(active_flag)
		if active_flag:
			camera.snap()

func _load_manifest() -> bool:
	if not FileAccess.file_exists(MANIFEST_PATH):
		return false
	var f := FileAccess.open(MANIFEST_PATH, FileAccess.READ)
	if f == null:
		return false
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	manifest = parsed as Dictionary
	world_size = float(manifest.get("world_size", 192.0))
	half_world = world_size * 0.5
	chunk_size = float(manifest.get("chunk_size", 64.0))
	chunks_per_side = int(manifest.get("chunks_per_side", 3))
	height_grid_size = int(manifest.get("height_grid_size", 193))
	height_min = float(manifest.get("height_min", -8.0))
	height_max = float(manifest.get("height_max", 40.0))
	return true

func _load_height_grid() -> void:
	var n := height_grid_size
	_heights.resize(n * n)
	var img: Image = null
	if ResourceLoader.exists(HEIGHTMAP_PATH):
		var tex := load(HEIGHTMAP_PATH) as Texture2D
		if tex != null:
			img = tex.get_image()
	if img == null and FileAccess.file_exists(HEIGHTMAP_PATH):
		img = Image.load_from_file(ProjectSettings.globalize_path(HEIGHTMAP_PATH))
	if img != null and img.get_width() == n and img.get_height() == n:
		var span := height_max - height_min
		for iz in n:
			for ix in n:
				var v := img.get_pixel(ix, iz).r
				_heights[iz * n + ix] = height_min + v * span
	else:
		push_warning("CangwuValleyWorld: 高度图读取回退为平坦地面")
		_heights.fill(2.0)

## 双线性插值查询任意世界坐标 (wx, wz) 的精确地面高度。
func ground_height_at(wx: float, wz: float) -> float:
	if _heights.is_empty():
		return 2.0
	var n := height_grid_size
	var u := clampf((wx + half_world) / world_size, 0.0, 1.0) * float(n - 1)
	var v := clampf((wz + half_world) / world_size, 0.0, 1.0) * float(n - 1)
	var ix0 := mini(int(floor(u)), n - 2)
	var iz0 := mini(int(floor(v)), n - 2)
	var fx := u - float(ix0)
	var fz := v - float(iz0)
	var h00 := _heights[iz0 * n + ix0]
	var h10 := _heights[iz0 * n + ix0 + 1]
	var h01 := _heights[(iz0 + 1) * n + ix0]
	var h11 := _heights[(iz0 + 1) * n + ix0 + 1]
	return lerpf(lerpf(h00, h10, fx), lerpf(h01, h11, fx), fz)

## 返回当前玩家所处子区域名称（供 HUD 位置栏显示）。
func region_at_player() -> Dictionary:
	if player == null:
		return {"id": "cangwu", "name": "苍梧山门"}
	var p := player.global_position
	if Vector2(p.x - (-32.0), p.z - (-22.0)).length() < 14.0:
		return {"id": "pavilion", "name": "断魂古亭"}
	if Vector2(p.x - 34.0, p.z - (-24.0)).length() < 18.0:
		return {"id": "sword_hall", "name": "剑阁残垣"}
	if absf(p.z - 4.0) < 11.0:
		return {"id": "broken_bridge", "name": "断魂深涧"}
	if p.z > 34.0:
		return {"id": "valley_gate", "name": "苍梧山门"}
	return {"id": "valley", "name": "苍梧幽谷"}

func _build_environment() -> void:
	environment = Environment.new()
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.36, 0.54, 0.74)
	sky_mat.sky_horizon_color = Color(0.86, 0.88, 0.86)
	sky_mat.ground_bottom_color = Color(0.24, 0.28, 0.26)
	sky_mat.ground_horizon_color = Color(0.72, 0.75, 0.72)
	sky.sky_material = sky_mat
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 0.72
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_exposure = 1.14
	environment.tonemap_white = 7.5
	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_light_color = Color(0.68, 0.74, 0.76)
	environment.fog_density = 0.0085
	environment.fog_depth_begin = 22.0
	environment.fog_depth_end = 135.0
	environment.glow_enabled = true
	environment.glow_intensity = 0.26
	environment.glow_bloom = 0.05
	environment.glow_hdr_threshold = 1.15
	# 严格禁用 SSAO / SSR / SDFGI / SSIL / 体积雾以匹配 Mobile 预算

	var we := WorldEnvironment.new()
	we.name = "CangwuEnv"
	we.environment = environment
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-42.0, -32.0, 0.0)
	sun.light_color = Color("#ffecc8")
	sun.light_energy = 1.80
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 95.0
	sun.shadow_bias = 0.05
	add_child(sun)

	var fill := DirectionalLight3D.new()
	fill.name = "Fill"
	fill.rotation_degrees = Vector3(-22.0, 145.0, 0.0)
	fill.light_color = Color("#92b8dc")
	fill.light_energy = 0.68
	fill.shadow_enabled = false
	add_child(fill)

func _build_terrain_chunks() -> void:
	_terrain_mat = ShaderMaterial.new()
	_terrain_mat.shader = SPLAT_SHADER
	var is_mob := OS.has_feature("mobile")
	var sub := "mobile" if is_mob else "desktop"
	var suf := "_M" if is_mob else ""
	var lod_ranges := [
		[0.0, 72.0],
		[66.0, 132.0],
		[124.0, 280.0],
	]

	var root := Node3D.new()
	root.name = "TerrainChunks"
	add_child(root)

	for cy in chunks_per_side:
		for cx in chunks_per_side:
			var holder := Node3D.new()
			holder.name = "Chunk_%d_%d" % [cx, cy]
			root.add_child(holder)
			for lod in 3:
				var glb_path := "res://assets/cangwu/terrain/%s/SM_Terrain_%d_%d%s_LOD%d.glb" % [sub, cx, cy, suf, lod]
				if not ResourceLoader.exists(glb_path):
					continue
				var packed := load(glb_path) as PackedScene
				if packed == null:
					continue
				var inst := packed.instantiate()
				inst.name = "LOD%d" % lod
				holder.add_child(inst)
				for node: Node in inst.find_children("*", "MeshInstance3D", true, false):
					var mi := node as MeshInstance3D
					if mi == null:
						continue
					mi.material_override = _terrain_mat
					mi.visibility_range_begin = float(lod_ranges[lod][0])
					mi.visibility_range_end = float(lod_ranges[lod][1])
					mi.visibility_range_begin_margin = 4.0
					mi.visibility_range_end_margin = 4.0
					mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
					mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

## 使用 HeightMapShape3D 构建精准贴合峡谷深涧的地形碰撞，绝对不调用 create_trimesh_shape()。
func _build_terrain_collision() -> void:
	if _heights.is_empty():
		return
	var shape := HeightMapShape3D.new()
	shape.map_width = height_grid_size
	shape.map_depth = height_grid_size
	shape.map_data = _heights

	var col := CollisionShape3D.new()
	col.name = "TerrainHeightCollider"
	col.shape = shape
	var step := world_size / float(height_grid_size - 1)
	col.scale = Vector3(step, 1.0, step)

	var body := StaticBody3D.new()
	body.name = "TerrainCollision"
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_child(col)
	add_child(body)

func _build_landmarks() -> void:
	var root := Node3D.new()
	root.name = "Landmarks"
	add_child(root)
	var items: Array = manifest.get("landmarks", [])
	for item_v: Variant in items:
		if typeof(item_v) != TYPE_DICTIONARY:
			continue
		var item := item_v as Dictionary
		var lid := str(item.get("id", "Landmark"))
		var fallback_asset := str(item.get("asset", ""))
		if fallback_asset == "":
			continue
		var p_arr: Array = item.get("pos", [0.0, 0.0, 0.0])
		var pos := Vector3(float(p_arr[0]), float(p_arr[1]), float(p_arr[2]))
		var yaw := float(item.get("rot_y", 0.0))

		var override_key := "lantern" if lid.begins_with("lantern_") else lid
		var inst: Node3D = null
		if PBR_LANDMARK_OVERRIDES.has(override_key) and factory != null:
			var ov: Dictionary = PBR_LANDMARK_OVERRIDES[override_key]
			var ov_path := str(ov["path"])
			if ResourceLoader.exists(ov_path):
				inst = factory.spawn_glb(root, ov_path, pos, yaw, float(ov["height"]), 0.0, false, true)
		if inst == null and ResourceLoader.exists(fallback_asset):
			var packed := load(fallback_asset) as PackedScene
			if packed != null:
				inst = packed.instantiate() as Node3D
				if inst != null:
					inst.position = pos
					inst.rotation_degrees.y = yaw
					root.add_child(inst)
					if lid == "broken_bridge":
						_apply_bridge_pbr(inst)
		if inst == null:
			continue
		inst.name = lid
		_add_landmark_collision(inst, lid)
		if lid.begins_with("lantern_"):
			var light := OmniLight3D.new()
			light.position = Vector3(0.0, 1.55, 0.0)
			light.light_color = Color(1.0, 0.72, 0.36)
			light.light_energy = 1.65
			light.omni_range = 8.5
			light.shadow_enabled = false
			inst.add_child(light)

	# 剑冢旁增配石中剑古迹高模
	if factory != null and ResourceLoader.exists("res://assets/models/props/prop_sword_stone.glb"):
		var sx := 20.2
		var sz := -12.4
		var sy := ground_height_at(sx, sz)
		var sword_prop := factory.spawn_glb(root, "res://assets/models/props/prop_sword_stone.glb",
			Vector3(sx, sy, sz), -28.0, 2.6, 0.0, false, true)
		if sword_prop != null:
			sword_prop.name = "prop_sword_stone"

func _apply_bridge_pbr(bridge_root: Node3D) -> void:
	if factory == null:
		return
	for node: Node in bridge_root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null:
			continue
		if "Stone" in mi.name and factory.mats.has("stone"):
			mi.material_override = factory.mats["stone"]
		elif factory.mats.has("wood_dark"):
			mi.material_override = factory.mats["wood_dark"]

func _add_landmark_collision(node: Node3D, lid: String) -> void:
	var body := StaticBody3D.new()
	body.name = "Collider"
	body.collision_layer = 1
	body.collision_mask = 0
	node.add_child(body)

	match lid:
		"valley_gate":
			# 左右墩台保留中央 5.2m 门洞完全通行
			_add_box_col(body, Vector3(-4.2, 2.5, 0.0), Vector3(3.4, 5.0, 3.0))
			_add_box_col(body, Vector3(4.2, 2.5, 0.0), Vector3(3.4, 5.0, 3.0))
		"broken_bridge":
			# 桥面可通行平板 + 左右护栏阻挡防坠崖
			_add_box_col(body, Vector3(0.0, -0.18, 0.0), Vector3(4.2, 0.36, 21.6))
			_add_box_col(body, Vector3(-2.08, 0.75, 0.0), Vector3(0.24, 1.5, 20.6))
			_add_box_col(body, Vector3(2.08, 0.75, 0.0), Vector3(0.24, 1.5, 20.6))
		"pavilion":
			var cyl := CylinderShape3D.new()
			cyl.radius = 3.6
			cyl.height = 0.55
			var cs := CollisionShape3D.new()
			cs.shape = cyl
			cs.position = Vector3(0.0, 0.28, 0.0)
			body.add_child(cs)
			for k in 6:
				var ang := float(k) * PI / 3.0
				_add_box_col(body, Vector3(cos(ang) * 2.8, 2.2, sin(ang) * 2.8), Vector3(0.36, 3.4, 0.36))
		"sword_hall":
			_add_box_col(body, Vector3(0.0, 0.45, 0.0), Vector3(13.5, 0.90, 11.5))
			_add_box_col(body, Vector3(0.0, 2.3, -5.2), Vector3(11.8, 2.8, 0.65))
			_add_box_col(body, Vector3(5.8, 2.6, 0.0), Vector3(0.7, 3.4, 10.2))
		"sword_mound":
			_add_box_col(body, Vector3(0.0, 0.85, 0.0), Vector3(2.8, 1.7, 2.8))
		"stele", "taihu":
			_add_box_col(body, Vector3(0.0, 1.2, 0.0), Vector3(1.3, 2.4, 1.1))
		_:
			if lid.begins_with("lantern_"):
				_add_box_col(body, Vector3(0.0, 0.95, 0.0), Vector3(0.75, 1.9, 0.75))

func _add_box_col(body: StaticBody3D, pos: Vector3, sz: Vector3) -> void:
	var b := BoxShape3D.new()
	b.size = sz
	var c := CollisionShape3D.new()
	c.shape = b
	c.position = pos
	body.add_child(c)

func _build_valley_stream() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 36
	var half_w := 5.2
	for i in segs:
		var t0 := float(i) / float(segs)
		var t1 := float(i + 1) / float(segs)
		var x0 := lerpf(-72.0, 72.0, t0)
		var x1 := lerpf(-72.0, 72.0, t1)
		var z0 := 4.0 + 3.0 * sin(x0 * 0.055)
		var z1 := 4.0 + 3.0 * sin(x1 * 0.055)
		var y := -3.15
		st.set_uv(Vector2(0.0, t0)); st.add_vertex(Vector3(x0, y, z0 - half_w))
		st.set_uv(Vector2(1.0, t0)); st.add_vertex(Vector3(x0, y, z0 + half_w))
		st.set_uv(Vector2(1.0, t1)); st.add_vertex(Vector3(x1, y, z1 + half_w))
		st.set_uv(Vector2(0.0, t0)); st.add_vertex(Vector3(x0, y, z0 - half_w))
		st.set_uv(Vector2(1.0, t1)); st.add_vertex(Vector3(x1, y, z1 + half_w))
		st.set_uv(Vector2(0.0, t1)); st.add_vertex(Vector3(x1, y, z1 - half_w))
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "ValleyStreamWater"
	mi.mesh = st.commit()
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/wuxia_ocean_river.gdshader")
	mat.set_shader_parameter("deep_color", Color(0.05, 0.21, 0.26, 0.90))
	mat.set_shader_parameter("shallow_color", Color(0.16, 0.44, 0.44, 0.80))
	mat.set_shader_parameter("wave_amp", 0.035)
	mat.set_shader_parameter("flow_speed", 0.55)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)

	# 峡谷飞瀑岩壁 + 动态飞瀑水帘 + 溪畔竹筏乌篷 + 荷塘睡莲 + 青绿远山环带
	var wf_cliff_path := "res://assets/models/nature/wuxia_waterfall_cliff.glb"
	if ResourceLoader.exists(wf_cliff_path):
		var wf_p := load(wf_cliff_path) as PackedScene
		if wf_p != null:
			var wf_cliff := wf_p.instantiate() as Node3D
			if wf_cliff != null:
				wf_cliff.name = "ValleyWaterfallCliff"
				wf_cliff.position = Vector3(-52.0, -3.5, 2.0)
				wf_cliff.rotation_degrees.y = 85.0
				wf_cliff.scale = Vector3.ONE * 1.1
				add_child(wf_cliff)
	var wf_sheet := MeshInstance3D.new()
	wf_sheet.name = "ValleyWaterfallSheet"
	var qm := QuadMesh.new()
	qm.size = Vector2(4.4, 9.5)
	qm.subdivide_width = 6
	qm.subdivide_depth = 10
	wf_sheet.mesh = qm
	var wf_mat := ShaderMaterial.new()
	wf_mat.shader = preload("res://shaders/wuxia_waterfall.gdshader")
	wf_sheet.material_override = wf_mat
	wf_sheet.position = Vector3(-47.2, 1.1, 2.0)
	wf_sheet.rotation_degrees = Vector3(10.0, 85.0, 0.0)
	wf_sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(wf_sheet)

	var boat_path := "res://assets/models/nature/wuxia_sampan_boat.glb"
	if ResourceLoader.exists(boat_path):
		var bp := load(boat_path) as PackedScene
		if bp != null:
			var b := bp.instantiate() as Node3D
			if b != null:
				b.name = "ValleySampan"
				b.position = Vector3(-18.0, -3.14, 4.0 + 3.0 * sin(-18.0 * 0.055))
				b.rotation_degrees.y = 78.0
				b.scale = Vector3.ONE * 0.92
				add_child(b)

	var lotus_path := "res://assets/models/nature/wuxia_lotus_cluster.glb"
	if ResourceLoader.exists(lotus_path):
		var lp := load(lotus_path) as PackedScene
		if lp != null:
			for lx: float in [-26.0, -10.5, 16.0, 30.0]:
				var lt := lp.instantiate() as Node3D
				if lt != null:
					lt.position = Vector3(lx, -3.14, 4.0 + 3.0 * sin(lx * 0.055) + (2.6 if lx < 0.0 else -2.5))
					lt.rotation_degrees.y = fmod(absf(lx) * 37.0, 360.0)
					add_child(lt)

	var peaks_path := "res://assets/models/landmarks/wuxia_distant_peaks.glb"
	if ResourceLoader.exists(peaks_path):
		var pp := load(peaks_path) as PackedScene
		if pp != null:
			var pk := pp.instantiate() as Node3D
			if pk != null:
				pk.name = "ValleyFarPeaks"
				pk.position = Vector3(0.0, -5.0, 0.0)
				pk.scale = Vector3.ONE
				for node: Node in pk.find_children("*", "MeshInstance3D", true, false):
					(node as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(pk)

## 提取 GLB 内部全部 MeshInstance3D 并计算统一缩放与接地偏移，避免多部件缩放错位。
func _extract_mesh_parts(glb_path: String, target_height: float) -> Array:
	if not ResourceLoader.exists(glb_path):
		return []
	var packed := load(glb_path) as PackedScene
	if packed == null:
		return []
	var root := packed.instantiate()
	var box := AABB()
	var has_box := false
	var raw_nodes: Array[MeshInstance3D] = []
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		raw_nodes.append(mi)
		var b := mi.transform * mi.get_aabb()
		if not has_box:
			box = b
			has_box = true
		else:
			box = box.merge(b)
	var sc := 1.0
	var local_offset := Vector3.ZERO
	if has_box and box.size.y > 0.01:
		sc = target_height / box.size.y
		var cx := (box.position.x + box.size.x * 0.5) * sc
		var cz := (box.position.z + box.size.z * 0.5) * sc
		local_offset = Vector3(-cx, -box.position.y * sc, -cz)
	var out: Array = []
	for mi: MeshInstance3D in raw_nodes:
		var node_xf := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * sc), local_offset) * mi.transform
		out.append({
			"mesh": mi.mesh,
			"xf": node_xf,
		})
	root.queue_free()
	return out

func _build_scatter_multimeshes() -> void:
	var is_mob := OS.has_feature("mobile")
	var scatter_dict: Dictionary = manifest.get("scatter_mobile" if is_mob else "scatter_desktop", {})
	var mapping := {
		"rock_a": {
			"path": "res://assets/models/nature/Rock_Moss_1.glb",
			"fallback": "res://assets/cangwu/props/SM_Rock_Grey_A_LOD0.glb",
			"height": 2.6, "shadow": true, "range": 145.0, "wind": false,
		},
		"rock_b": {
			"path": "res://assets/models/nature/Rock_Moss_3.glb",
			"fallback": "res://assets/cangwu/props/SM_Rock_Grey_B_LOD0.glb",
			"height": 2.0, "shadow": true, "range": 145.0, "wind": false,
		},
		"rock_c": {
			"path": "res://assets/models/nature/Rock_Moss_5.glb",
			"fallback": "res://assets/cangwu/props/SM_Rock_Grey_C_LOD0.glb",
			"height": 1.4, "shadow": false, "range": 120.0, "wind": false,
		},
		"pine": {
			"path": "res://assets/models/nature/PineTree_1.glb",
			"fallback": "res://assets/cangwu/foliage/SM_Tree_Pine_Cliff_LOD0.glb",
			"height": 6.4, "shadow": true, "range": 165.0, "wind": false,
		},
		"bamboo": {
			"path": "res://assets/models/nature/Bamboo_3.glb",
			"fallback": "res://assets/cangwu/foliage/SM_Bamboo_Clump_LOD0.glb",
			"height": 6.0, "shadow": not is_mob, "range": 140.0, "wind": false,
		},
		"shrub": {
			"path": "res://assets/models/nature/Bush_1.glb",
			"fallback": "res://assets/cangwu/foliage/SM_Shrub_Valley_LOD0.glb",
			"height": 1.05, "shadow": false, "range": 75.0, "wind": false,
		},
		"grass": {
			"path": "res://assets/cangwu/foliage/SM_Grass_Clump_LOD0.glb",
			"fallback": "res://assets/cangwu/foliage/SM_Grass_Clump_LOD0.glb",
			"height": 0.68, "shadow": false, "range": 52.0 if is_mob else 72.0, "wind": true,
		},
	}

	var root := Node3D.new()
	root.name = "ScatterMultiMeshes"
	add_child(root)

	var grass_mat := ShaderMaterial.new()
	grass_mat.shader = FOLIAGE_WIND_SHADER
	grass_mat.set_shader_parameter("base_color", Color(0.24, 0.36, 0.18))
	grass_mat.set_shader_parameter("tip_color", Color(0.46, 0.49, 0.24))
	grass_mat.set_shader_parameter("height_scale", 0.72)

	for key: String in mapping.keys():
		var entries: Array = scatter_dict.get(key, [])
		if entries.is_empty():
			continue
		var cfg: Dictionary = mapping[key]
		var target_h := float(cfg["height"])
		var glb_path := str(cfg["path"])
		if not ResourceLoader.exists(glb_path):
			glb_path = str(cfg["fallback"])
		var parts := _extract_mesh_parts(glb_path, target_h)
		if parts.is_empty():
			continue
		for part_idx in parts.size():
			var part: Dictionary = parts[part_idx]
			var mesh: Mesh = part["mesh"] as Mesh
			var part_xf: Transform3D = part["xf"]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = mesh
			mm.instance_count = entries.size()
			for i in entries.size():
				var e: Dictionary = entries[i]
				var p: Array = e["pos"]
				var s: Array = e["scale"]
				var basis := Basis(Vector3.UP, deg_to_rad(float(e["rot_y"]))).scaled(Vector3(float(s[0]), float(s[1]), float(s[2])))
				var inst_xf := Transform3D(basis, Vector3(float(p[0]), float(p[1]), float(p[2]))) * part_xf
				mm.set_instance_transform(i, inst_xf)
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "MM_%s_%d" % [key, part_idx]
			mmi.multimesh = mm
			if bool(cfg["wind"]):
				mmi.material_override = grass_mat
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if bool(cfg["shadow"]) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mmi.visibility_range_end = float(cfg["range"])
			root.add_child(mmi)

func _build_mist() -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.82, 0.88, 0.90, 0.18)
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	var spots := [Vector3(-18.0, -0.5, 4.0), Vector3(18.0, -0.4, 5.5), Vector3(0.0, 2.5, -24.0)]
	for i in spots.size():
		var q := QuadMesh.new()
		q.size = Vector2(32.0, 6.5)
		var mi := MeshInstance3D.new()
		mi.name = "ValleyMist_%d" % i
		mi.mesh = q
		mi.material_override = mat
		mi.position = spots[i]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_mist.append(mi)
		_mist_bases.append(spots[i])

func _build_player_and_camera() -> void:
	player = ExplorerPlayer.new()
	player.name = "ShenYan"
	var sy := ground_height_at(0.0, 62.0)
	player.position = Vector3(0.0, sy + 0.12, 62.0)
	add_child(player)
	player.set_facing(4) # 面向正北山门
	player.set_active(true)

	camera = PlayerCamera.new()
	camera.name = "CangwuFreeCamera"
	camera.target = player
	camera.pitch_deg = -22.0
	camera.distance = 10.5
	camera.yaw_deg = 0.0
	add_child(camera)
	camera.configure(-22.0, 10.5, 42.0, 1.2, 0.0)
	player.camera_ref = camera
	camera.orbit_enabled = true
	camera.snap()
