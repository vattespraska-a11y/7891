class_name DonghaiJiangduWorld
extends Node3D
## 东海沧江·听涛古渡（192m×192m 滨海大江实景探索世界）。
## - 地形：加载 Blender 5.3.0 导出的 SM_Donghai_{x}_{y}[_M]_LOD0..2（无缝拼合），
##         使用 HeightMapShape3D 地形碰撞（绝不调用 create_trimesh_shape()）。
## - 水域：沧江大河汇入东海听涛湾，搭载 wuxia_ocean_river.gdshader 柔波天光反射、
##         西崖飞瀑（wuxia_waterfall_cliff + wuxia_waterfall.gdshader）、渡口木栈桥、
##         三艘随波轻摇的乌篷小舟、海蚀礁岩与青绿重峦远景。

const MANIFEST_PATH := "res://assets/donghai/data/donghai_manifest.json"
const HEIGHTMAP_PATH := "res://assets/donghai/data/donghai_heightmap.png"
const SPLAT_SHADER := preload("res://shaders/cangwu_terrain_triplanar.gdshader")
const OCEAN_SHADER := preload("res://shaders/wuxia_ocean_river.gdshader")
const WATERFALL_SHADER := preload("res://shaders/wuxia_waterfall.gdshader")
const FOLIAGE_WIND_SHADER := preload("res://shaders/cangwu_foliage_wind.gdshader")

var manifest: Dictionary = {}
var world_size := 192.0
var half_world := 96.0
var chunk_size := 64.0
var chunks_per_side := 3
var height_grid_size := 193
var height_min := -8.0
var height_max := 40.0
var water_level := 0.0

var player: ExplorerPlayer
var camera: PlayerCamera
var environment: Environment
var factory: BuildingFactory

var _heights: PackedFloat32Array = PackedFloat32Array()
var _terrain_mat: ShaderMaterial
var _boats: Array[Dictionary] = []
var _mist: Array[MeshInstance3D] = []
var _mist_bases: Array[Vector3] = []
var _t := 0.0
var _initialized := false

func _ready() -> void:
	if not _load_manifest():
		push_error("DonghaiJiangduWorld: 无法读取 manifest: " + MANIFEST_PATH)
		return
	factory = BuildingFactory.new(20261206)
	_load_height_grid()
	_build_environment()
	_build_terrain_chunks()
	_build_terrain_collision()
	_build_ocean_and_waterfall()
	_build_landmarks()
	_build_scatter_multimeshes()
	_build_mist()
	_build_player_and_camera()
	_initialized = true
	print("DONGHAI_SCENE ready player_pos=%s mmi_count=%d" % [
		str(player.global_position if player != null else Vector3.ZERO),
		find_children("*", "MultiMeshInstance3D", true, false).size(),
	])

func _exit_tree() -> void:
	_boats.clear()
	_mist.clear()
	_mist_bases.clear()
	factory = null

func _process(delta: float) -> void:
	if not visible:
		return
	_t += delta
	for entry: Dictionary in _boats:
		var node := entry["node"] as Node3D
		if node != null and is_instance_valid(node):
			var phase := float(entry["phase"])
			var base_pos := entry["pos"] as Vector3
			var base_yaw := float(entry["yaw"])
			node.position.y = base_pos.y + sin(_t * 1.25 + phase) * 0.065
			node.rotation_degrees.z = sin(_t * 0.95 + phase) * 2.2
			node.rotation_degrees.x = cos(_t * 1.15 + phase) * 1.4
			node.rotation_degrees.y = base_yaw + sin(_t * 0.32 + phase) * 2.5
	for i in _mist.size():
		var m := _mist[i]
		if m != null and is_instance_valid(m):
			var b := _mist_bases[i]
			m.position = b + Vector3(sin(_t * 0.06 + float(i) * 1.4) * 2.6, sin(_t * 0.09 + float(i)) * 0.24, 0.0)

func _physics_process(_delta: float) -> void:
	if not visible or player == null or not player.is_inside_tree():
		return
	# 浅滩涉水可至 -0.65m；若误入深海河心（且未站在木栈桥上），柔和托回安全岸边
	var px := player.global_position.x
	var pz := player.global_position.z
	if player.global_position.y < -0.70 and ground_height_at(px, pz) < -0.75:
		player.global_position = Vector3(21.0, ground_height_at(21.0, -32.0) + 0.05, -32.0)
		player.velocity = Vector3.ZERO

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
	water_level = float(manifest.get("water_level", 0.0))
	return true

func _load_height_grid() -> void:
	var n := height_grid_size
	_heights.resize(n * n)
	_heights.fill(0.0)
	var img := Image.load_from_file(ProjectSettings.globalize_path(HEIGHTMAP_PATH))
	if img == null or img.is_empty():
		var res_tex := load(HEIGHTMAP_PATH) as Texture2D
		if res_tex != null:
			img = res_tex.get_image()
	if img == null or img.is_empty():
		return
	var iw := mini(n, img.get_width())
	var ih := mini(n, img.get_height())
	var span := height_max - height_min
	for iz in ih:
		for ix in iw:
			var v := img.get_pixel(ix, iz).r
			_heights[iz * n + ix] = height_min + v * span

func ground_height_at(wx: float, wz: float) -> float:
	if _heights.is_empty():
		return 0.0
	var n := height_grid_size
	var fx := clampf(((wx + half_world) / world_size) * float(n - 1), 0.0, float(n - 1))
	var fz := clampf(((wz + half_world) / world_size) * float(n - 1), 0.0, float(n - 1))
	var x0 := int(floor(fx))
	var z0 := int(floor(fz))
	var x1 := mini(x0 + 1, n - 1)
	var z1 := mini(z0 + 1, n - 1)
	var tx := fx - float(x0)
	var tz := fz - float(z0)
	var h00 := _heights[z0 * n + x0]
	var h10 := _heights[z0 * n + x1]
	var h01 := _heights[z1 * n + x0]
	var h11 := _heights[z1 * n + x1]
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)

func _build_environment() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("#5f8cb8")
	sky_mat.sky_horizon_color = Color("#f0dec2")
	sky_mat.ground_horizon_color = Color("#b8c8cf")
	sky_mat.ground_bottom_color = Color("#2e4858")
	sky_mat.sun_angle_max = 26.0
	sky_mat.sky_energy_multiplier = 1.12
	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.72
	env.ambient_light_energy = 0.74
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.16
	env.tonemap_white = 8.0
	env.glow_enabled = true
	env.glow_intensity = 0.28
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.15
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 68.0
	env.fog_depth_end = 260.0
	env.fog_light_color = Color("#d8e4ea")
	env.fog_density = 0.24
	env.fog_sky_affect = 0.45
	env.fog_aerial_perspective = 0.36
	env.ssao_enabled = false
	env.ssil_enabled = false
	env.sdfgi_enabled = false
	env.ssr_enabled = false
	env.volumetric_fog_enabled = false
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.07
	env.adjustment_contrast = 1.08
	environment = env

	var we := WorldEnvironment.new()
	we.name = "DonghaiEnv"
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.name = "DonghaiSun"
	sun.rotation_degrees = Vector3(-34.0, -42.0, 0.0)
	sun.light_color = Color("#ffeed4")
	sun.light_energy = 1.85
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 72.0
	sun.shadow_blur = 1.4
	add_child(sun)

	var fill := DirectionalLight3D.new()
	fill.name = "DonghaiFill"
	fill.rotation_degrees = Vector3(-22.0, 128.0, 0.0)
	fill.light_color = Color("#96c0e0")
	fill.light_energy = 0.70
	fill.shadow_enabled = false
	add_child(fill)

func _build_terrain_chunks() -> void:
	var root := Node3D.new()
	root.name = "DonghaiTerrainChunks"
	add_child(root)

	_terrain_mat = ShaderMaterial.new()
	_terrain_mat.shader = SPLAT_SHADER
	var splat_tex := load(str(manifest.get("splatmap", "res://assets/donghai/data/donghai_splatmap.png"))) as Texture2D
	if splat_tex != null:
		_terrain_mat.set_shader_parameter("splatmap_tex", splat_tex)
	_terrain_mat.set_shader_parameter("world_size", world_size)
	_terrain_mat.set_shader_parameter("grass_col", Color(0.24, 0.36, 0.19))
	_terrain_mat.set_shader_parameter("cliff_col", Color(0.27, 0.29, 0.32))
	_terrain_mat.set_shader_parameter("dirt_col", Color(0.68, 0.60, 0.46))
	_terrain_mat.set_shader_parameter("stone_col", Color(0.40, 0.42, 0.44))

	var is_mobile := OS.has_feature("mobile")
	var sub := "mobile" if is_mobile else "desktop"
	var suf := "_M" if is_mobile else ""
	var lod_ranges := [[0.0, 70.0], [66.0, 140.0], [134.0, 320.0]]

	for cy in chunks_per_side:
		for cx in chunks_per_side:
			var holder := Node3D.new()
			holder.name = "Chunk_%d_%d" % [cx, cy]
			root.add_child(holder)
			for lod in 3:
				var glb_path := "res://assets/donghai/terrain/%s/SM_Donghai_%d_%d%s_LOD%d.glb" % [sub, cx, cy, suf, lod]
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

func _build_terrain_collision() -> void:
	if _heights.is_empty():
		return
	var shape := HeightMapShape3D.new()
	shape.map_width = height_grid_size
	shape.map_depth = height_grid_size
	shape.map_data = _heights

	var col := CollisionShape3D.new()
	col.name = "DonghaiTerrainCollider"
	col.shape = shape
	var step := world_size / float(height_grid_size - 1)
	col.scale = Vector3(step, 1.0, step)

	var body := StaticBody3D.new()
	body.name = "DonghaiTerrainCollision"
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_child(col)
	add_child(body)

func _build_ocean_and_waterfall() -> void:
	# 1. 无边东海沧江水面（延伸至天际远山 920m×920m）
	var sea_plane := PlaneMesh.new()
	sea_plane.size = Vector2(920.0, 920.0)
	sea_plane.subdivide_width = 72
	sea_plane.subdivide_depth = 72

	var sea := MeshInstance3D.new()
	sea.name = "EastSeaAndCangjiangRiver"
	sea.mesh = sea_plane
	var sea_mat := ShaderMaterial.new()
	sea_mat.shader = OCEAN_SHADER
	sea.material_override = sea_mat
	sea.position = Vector3(40.0, water_level, 80.0)
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sea)

	# 2. 西崖飞瀑流水幕与潭口白沫
	var wf_mesh := QuadMesh.new()
	wf_mesh.size = Vector2(5.4, 14.5)
	wf_mesh.subdivide_width = 4
	wf_mesh.subdivide_depth = 6
	var wf := MeshInstance3D.new()
	wf.name = "WestCliffWaterfall"
	wf.mesh = wf_mesh
	var wf_mat := ShaderMaterial.new()
	wf_mat.shader = WATERFALL_SHADER
	wf.material_override = wf_mat
	wf.position = Vector3(-42.5, 4.8, -20.0)
	wf.rotation_degrees = Vector3(12.0, 82.0, 0.0)
	wf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(wf)

	# 3. 远景青绿重峦环（东南海域保持天际开阔视野）
	var peaks_path := "res://assets/models/landmarks/wuxia_distant_peaks.glb"
	if ResourceLoader.exists(peaks_path):
		var packed := load(peaks_path) as PackedScene
		if packed != null:
			var peaks := packed.instantiate() as Node3D
			if peaks != null:
				peaks.name = "DonghaiDistantPeaks"
				peaks.position = Vector3(0.0, -2.5, 0.0)
				for node: Node in peaks.find_children("*", "MeshInstance3D", true, false):
					(node as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(peaks)

func _build_landmarks() -> void:
	var root := Node3D.new()
	root.name = "DonghaiLandmarks"
	add_child(root)
	_boats.clear()

	for item_v: Variant in manifest.get("landmarks", []):
		if typeof(item_v) != TYPE_DICTIONARY:
			continue
		var item := item_v as Dictionary
		var lid := str(item.get("id", "Landmark"))
		if lid == "spawn":
			continue
		var asset_path := str(item.get("asset", ""))
		if asset_path == "" or not ResourceLoader.exists(asset_path):
			continue
		var p_arr: Array = item.get("pos", [0.0, 0.0, 0.0])
		var pos := Vector3(float(p_arr[0]), float(p_arr[1]), float(p_arr[2]))
		var yaw := float(item.get("rot_y", 0.0))

		var inst: Node3D = null
		if item.has("height") and factory != null:
			inst = factory.spawn_glb(root, asset_path, pos, yaw, float(item["height"]), 0.0, false, true)
		else:
			var packed := load(asset_path) as PackedScene
			if packed != null:
				inst = packed.instantiate() as Node3D
				if inst != null:
					inst.position = pos
					inst.rotation_degrees.y = yaw
					var rs := float(item.get("raw_scale", 1.0))
					inst.scale = Vector3.ONE * rs
					root.add_child(inst)
		if inst == null:
			continue
		inst.name = lid
		if bool(item.get("bob", false)):
			_boats.append({"node": inst, "pos": pos, "yaw": yaw, "phase": float(_boats.size()) * 1.85})
		_add_landmark_collision(inst, lid)

func _add_landmark_collision(node: Node3D, lid: String) -> void:
	var body := StaticBody3D.new()
	body.name = "Collider"
	body.collision_layer = 1
	body.collision_mask = 0
	node.add_child(body)

	match lid:
		"ferry_gate":
			_add_box_col(body, Vector3(-3.3, 2.2, 0.0), Vector3(2.2, 4.4, 1.8))
			_add_box_col(body, Vector3(3.3, 2.2, 0.0), Vector3(2.2, 4.4, 1.8))
		"river_pier", "sea_pier":
			# 可走到码头尽头的木栈桥板面碰撞（含防落水木桩外缘）
			_add_box_col(body, Vector3(0.0, 1.15, 0.0), Vector3(3.1, 0.30, 8.8))
		"ferry_hall":
			_add_box_col(body, Vector3(0.0, 2.0, 0.0), Vector3(7.6, 4.0, 5.2))
		"cottage_east":
			_add_box_col(body, Vector3(0.0, 1.8, 0.0), Vector3(5.4, 3.6, 4.2))
		"tea_stall":
			_add_box_col(body, Vector3(0.0, 1.0, 0.0), Vector3(3.2, 2.0, 1.8))
		"cape_pavilion", "beach_waystation":
			var cyl := CylinderShape3D.new()
			cyl.radius = 2.6
			cyl.height = 0.55
			var cs := CollisionShape3D.new()
			cs.shape = cyl
			cs.position = Vector3(0.0, 0.28, 0.0)
			body.add_child(cs)
		"stele", "shoal_lantern":
			_add_box_col(body, Vector3(0.0, 1.2, 0.0), Vector3(1.1, 2.4, 0.9))

func _add_box_col(body: StaticBody3D, offset: Vector3, size: Vector3) -> void:
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	col.shape = box
	col.position = offset
	body.add_child(col)

func _build_scatter_multimeshes() -> void:
	var root := Node3D.new()
	root.name = "DonghaiScatter"
	add_child(root)

	var is_mobile := OS.has_feature("mobile")
	var src: Dictionary = manifest.get("scatter_mobile" if is_mobile else "scatter_desktop", {})

	var specs := [
		["pine", "res://assets/models/nature/wuxia_pine_tree.glb", 125.0, false],
		["willow", "res://assets/models/nature/wuxia_willow_tree.glb", 115.0, true],
		["bamboo", "res://assets/models/nature/wuxia_bamboo_clump.glb", 105.0, true],
		["rock", "res://assets/models/nature/wuxia_moss_rock.glb", 135.0, false],
		["bush", "res://assets/models/nature/wuxia_bush.glb", 75.0, true],
		["lotus", "res://assets/models/nature/wuxia_lotus_cluster.glb", 85.0, false],
	]

	for spec in specs:
		var bucket := str(spec[0])
		var path := str(spec[1])
		var vis_end := float(spec[2])
		var list: Array = src.get(bucket, [])
		if list.is_empty() or not ResourceLoader.exists(path):
			continue
		var packed := load(path) as PackedScene
		if packed == null:
			continue
		var proto := packed.instantiate()
		var mesh_list := proto.find_children("*", "MeshInstance3D", true, false)
		for mi_idx in mesh_list.size():
			var mi := mesh_list[mi_idx] as MeshInstance3D
			if mi == null or mi.mesh == null:
				continue
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = mi.mesh
			mm.instance_count = list.size()
			for i in list.size():
				var item := list[i] as Dictionary
				var p: Array = item["pos"]
				var s: Array = item["scale"]
				var yaw_rad := deg_to_rad(float(item["rot_y"]))
				var b := Basis(Vector3.UP, yaw_rad).scaled(Vector3(float(s[0]), float(s[1]), float(s[2])))
				var xf := Transform3D(b, Vector3(float(p[0]), float(p[1]), float(p[2]))) * mi.transform
				mm.set_instance_transform(i, xf)
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "MM_%s_%d" % [bucket, mi_idx]
			mmi.multimesh = mm
			mmi.visibility_range_end = vis_end
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(mmi)
		proto.free()

func _build_mist() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261206
	var img := Image.create(128, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color(1.0, 1.0, 1.0, 0.0))
	for y in 64:
		for x in 128:
			var dx := (float(x) / 64.0) - 1.0
			var dy := (float(y) / 32.0) - 1.0
			var d := dx * dx + dy * dy * 1.4
			var a := clampf(maxf(0.0, 1.0 - d) * 0.28, 0.0, 0.34)
			img.set_pixel(x, y, Color(0.92, 0.96, 1.0, a))
	var tex := ImageTexture.create_from_image(img)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_texture = tex
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.render_priority = 2

	var spots := [
		Vector3(-34.0, 3.2, -18.0),
		Vector3(-12.0, 2.6, 6.0),
		Vector3(38.0, 3.0, 26.0),
	]
	for p: Vector3 in spots:
		var q := QuadMesh.new()
		q.size = Vector2(36.0, 7.5)
		var mi := MeshInstance3D.new()
		mi.name = "SeaMist"
		mi.mesh = q
		mi.material_override = mat
		mi.position = p
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		_mist.append(mi)
		_mist_bases.append(p)

func _build_player_and_camera() -> void:
	var sx := 21.0
	var sz := -32.0
	for item_v: Variant in manifest.get("landmarks", []):
		if typeof(item_v) == TYPE_DICTIONARY and str((item_v as Dictionary).get("id", "")) == "spawn":
			var p: Array = (item_v as Dictionary)["pos"]
			sx = float(p[0])
			sz = float(p[2])
			break
	var sy := ground_height_at(sx, sz)

	player = ExplorerPlayer.new()
	player.name = "DonghaiPlayer"
	player.position = Vector3(sx, sy + 0.12, sz)
	add_child(player)
	player.set_facing(0)
	player.set_active(true)

	camera = PlayerCamera.new()
	camera.name = "DonghaiCamera"
	camera.target = player
	camera.yaw_deg = 25.0
	camera.pitch_deg = -18.0
	camera.distance = 9.2
	add_child(camera)
	camera.configure(-18.0, 9.2, 42.0, 1.2, 0.0)
	player.camera_ref = camera
	camera.orbit_enabled = true
	camera.snap()
	camera.current = true
