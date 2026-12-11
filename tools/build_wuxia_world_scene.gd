extends SceneTree
## Generates Terrain3D region assets, PBR materials, GPU grass shader materials,
## Sky3D lighting environment, and the editable res://scenes/world/wuxia_world.tscn scene.

const WORLD_DIR := "res://assets/world/"
const TERRAIN_DATA_DIR := "res://assets/world/terrain_data"
const SCENE_OUT_PATH := "res://scenes/world/wuxia_world.tscn"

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

func _initialize() -> void:
	_run.call_deferred()

func _ensure_dir(res_path: String) -> void:
	var abs_p := ProjectSettings.globalize_path(res_path)
	DirAccess.make_dir_recursive_absolute(abs_p)

func _load_regions_data() -> Dictionary:
	var f := FileAccess.open("res://data/regions.json", FileAccess.READ)
	assert(f != null, "Failed to open res://data/regions.json")
	var json := JSON.new()
	var err := json.parse(f.get_as_text())
	f.close()
	assert(err == OK and typeof(json.data) == TYPE_DICTIONARY, "Failed to parse regions.json")
	return json.data

func _run() -> void:
	_ensure_dir(WORLD_DIR)
	_ensure_dir(TERRAIN_DATA_DIR)
	_ensure_dir("res://scenes/world")

	assert(ClassDB.class_exists(&"ShanheWorldKernel"), "ShanheWorldKernel Rust class must be loaded")
	var kernel: Variant = ClassDB.instantiate(&"ShanheWorldKernel")
	var cfg := _load_regions_data()
	var wcfg: Dictionary = cfg.get("world", {})
	var cells := int(wcfg.get("cells", 4))
	var world_size := float(wcfg.get("sizeM", 240.0))
	var chunk_size := float(wcfg.get("chunkM", 60.0))

	var roads_flat := PackedFloat32Array()
	for road: Variant in cfg.get("roads", []):
		if typeof(road) != TYPE_ARRAY:
			continue
		var arr := road as Array
		for i in arr.size() - 1:
			var a := arr[i] as Array
			var b := arr[i + 1] as Array
			roads_flat.append(float(a[0])); roads_flat.append(float(a[1]))
			roads_flat.append(float(b[0])); roads_flat.append(float(b[1]))

	var pois_flat := PackedFloat32Array()
	var region_grid := PackedInt32Array()
	region_grid.resize(cells * cells)
	region_grid.fill(0)
	for entry: Variant in cfg.get("regions", []):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var r := entry as Dictionary
		var fid := int(FEATURE_CODES.get(str(r.get("feature", "wild")), 0))
		var ch := r.get("chunk", [0, 0]) as Array
		var cx := clampi(int(ch[0]), 0, cells - 1)
		var cz := clampi(int(ch[1]), 0, cells - 1)
		region_grid[cz * cells + cx] = fid
		for p: Variant in r.get("pois", []):
			if typeof(p) == TYPE_ARRAY and (p as Array).size() >= 2:
				pois_flat.append(float((p as Array)[0]))
				pois_flat.append(float((p as Array)[1]))
				pois_flat.append(float(fid))

	kernel.configure_world(roads_flat, pois_flat, cells, world_size, chunk_size)

	# 1. Save Terrain3DMaterial
	var t_mat := Terrain3DMaterial.new()
	t_mat.world_background = Terrain3DMaterial.NONE
	t_mat.auto_shader_enabled = true
	t_mat.dual_scaling_enabled = true
	t_mat.macro_variation_enabled = true
	t_mat.projection_enabled = true
	t_mat.displacement_sharpness = 0.25
	t_mat.set_shader_param("auto_base_texture", 0)
	t_mat.set_shader_param("auto_overlay_texture", 1)
	t_mat.set_shader_param("auto_slope", 0.08)
	t_mat.set_shader_param("blend_sharpness", 0.65)
	t_mat.set_shader_param("dual_scale_far", 140.0)
	t_mat.set_shader_param("dual_scale_near", 64.0)
	t_mat.set_shader_param("dual_scale_reduction", 0.30)
	t_mat.set_shader_param("macro_variation1", Color(0.84, 0.86, 0.82, 1.0))
	t_mat.set_shader_param("macro_variation2", Color(0.88, 0.85, 0.78, 1.0))
	t_mat.set_shader_param("macro_variation_slope", 0.35)
	t_mat.set_shader_param("region_blend", 0.96)
	var mat_path := WORLD_DIR + "M_wuxia_terrain.tres"
	assert(ResourceSaver.save(t_mat, mat_path) == OK, "Failed to save M_wuxia_terrain.tres")

	# 2. Save Terrain3DAssets with 4 PBR layers (Grass / Cliff Rock / Dirt Road / Wet Flagstone)
	var t_assets := Terrain3DAssets.new()
	var tex_specs := [
		{
			"name": "Grass",
			"alb": "res://demo/assets/textures/ground037_alb_ht.png",
			"nrm": "res://demo/assets/textures/ground037_nrm_rgh.png",
			"color": Color(0.46, 0.58, 0.36, 1.0),
			"uv": 0.16, "nd": 1.30, "ao": 0.95, "ao_l": 0.75, "rgh": 0.04, "disp": 0.18, "detile": 0.22,
		},
		{
			"name": "CliffRock",
			"alb": "res://demo/assets/textures/rock023_alb_ht.png",
			"nrm": "res://demo/assets/textures/rock023_nrm_rgh.png",
			"color": Color(0.85, 0.84, 0.82, 1.0),
			"uv": 0.14, "nd": 1.40, "ao": 1.00, "ao_l": 0.80, "rgh": -0.02, "disp": 0.45, "detile": 0.16,
		},
		{
			"name": "DirtRoad",
			"alb": "res://assets/world/terrain_textures/dirt_road_alb_ht.png",
			"nrm": "res://assets/world/terrain_textures/dirt_road_nrm_rgh.png",
			"color": Color(0.68, 0.66, 0.60, 1.0),
			"uv": 0.18, "nd": 1.35, "ao": 0.65, "ao_l": 0.55, "rgh": 0.04, "disp": 0.25, "detile": 0.18,
		},
		{
			"name": "WetFlagstone",
			"alb": "res://assets/world/terrain_textures/wet_flagstone_alb_ht.png",
			"nrm": "res://assets/world/terrain_textures/wet_flagstone_nrm_rgh.png",
			"color": Color(0.90, 0.91, 0.93, 1.0),
			"uv": 0.24, "nd": 1.45, "ao": 1.00, "ao_l": 0.80, "rgh": -0.10, "disp": 0.28, "detile": 0.04,
		},
	]
	for idx in tex_specs.size():
		var s: Dictionary = tex_specs[idx]
		var ta := Terrain3DTextureAsset.new()
		ta.name = str(s["name"])
		ta.id = idx
		ta.albedo_color = s["color"]
		ta.albedo_texture = load(str(s["alb"])) as Texture2D
		ta.normal_texture = load(str(s["nrm"])) as Texture2D
		assert(ta.albedo_texture != null and ta.normal_texture != null, "Missing texture for layer %d" % idx)
		ta.uv_scale = float(s["uv"])
		ta.normal_depth = float(s["nd"])
		ta.ao_strength = float(s["ao"])
		ta.ao_light_affect = float(s["ao_l"])
		ta.roughness = float(s["rgh"])
		ta.displacement_scale = float(s["disp"])
		ta.detiling_rotation = float(s["detile"])
		t_assets.set_texture_asset(idx, ta)

	var assets_path := WORLD_DIR + "wuxia_terrain_assets.tres"
	assert(ResourceSaver.save(t_assets, assets_path) == OK, "Failed to save wuxia_terrain_assets.tres")

	# 3. Sample 512x512 terrain via Rust ShanheWorldKernel
	var splat: Dictionary = kernel.sample_terrain_grid(-128.0, -128.0, 0.5, 512, 512, region_grid)
	var heights: PackedFloat32Array = splat["height"]
	var base_ids: PackedByteArray = splat["base_id"]
	var overlay_ids: PackedByteArray = splat["overlay_id"]
	var blends: PackedByteArray = splat["blend"]
	var auto_flags: PackedByteArray = splat["auto_flag"]
	var tint_rgba: PackedByteArray = splat["tint_rgba"]

	var h_img := Image.create_from_data(512, 512, false, Image.FORMAT_RF, heights.to_byte_array())
	var c_img := Image.create_from_data(512, 512, false, Image.FORMAT_RGBA8, tint_rgba)

	# 4. Build world root and initialize Terrain3D + Sky3D
	var world_root := Node3D.new()
	world_root.name = "WuxiaWorld"
	root.add_child(world_root)

	# Clear any pre-existing baked regions first
	var abs_data := ProjectSettings.globalize_path(TERRAIN_DATA_DIR)
	var da := DirAccess.open(abs_data)
	if da != null:
		da.list_dir_begin()
		var fname := da.get_next()
		while fname != "":
			if not da.current_is_dir() and fname.ends_with(".res"):
				da.remove(fname)
			fname = da.get_next()

	var tmp_cam := Camera3D.new()
	tmp_cam.name = "_BakeCam"
	tmp_cam.position = Vector3(0.0, 20.0, 40.0)
	tmp_cam.current = true
	world_root.add_child(tmp_cam)

	var baker := Terrain3D.new()
	baker.name = "_Baker"
	baker.free_editor_textures = false
	baker.region_size = Terrain3D.SIZE_256
	baker.vertex_spacing = 0.5
	baker.material = ResourceLoader.load(mat_path, "", ResourceLoader.CACHE_MODE_REPLACE)
	baker.assets = ResourceLoader.load(assets_path, "", ResourceLoader.CACHE_MODE_REPLACE)
	world_root.add_child(baker)
	baker.set_camera(tmp_cam)

	await process_frame
	await process_frame
	assert(baker.data != null, "Terrain3D.data not initialized")

	var imgs: Array[Image] = []
	imgs.resize(Terrain3DRegion.TYPE_MAX)
	imgs[Terrain3DRegion.TYPE_HEIGHT] = h_img
	imgs[Terrain3DRegion.TYPE_COLOR] = c_img
	baker.data.import_images(imgs, Vector3(-128.0, 0.0, -128.0), 0.0, 1.0)

	# Apply Rust control maps (base/overlay/blend/autoshader) cleanly across all 512x512 samples
	var spacing := 0.5
	for iz in 512:
		var wz := -128.0 + float(iz) * spacing
		var row := iz * 512
		for ix in 512:
			var wx := -128.0 + float(ix) * spacing
			var i := row + ix
			var pos := Vector3(wx, 0.0, wz)
			baker.data.set_control_base_id(pos, int(base_ids[i]))
			baker.data.set_control_overlay_id(pos, int(overlay_ids[i]))
			baker.data.set_control_blend(pos, float(blends[i]) / 255.0)
			baker.data.set_control_auto(pos, auto_flags[i] != 0)

	baker.data.calc_height_range(true)
	baker.data.update_maps(Terrain3DRegion.TYPE_MAX, true, false)

	# Verify baked control & height accuracy before saving
	var id_plaza := baker.data.get_control_base_id(Vector3(-30.0, 0.0, 39.0))
	var id_road := baker.data.get_control_base_id(Vector3(-30.0, 0.0, 0.0))
	var id_grass := baker.data.get_control_base_id(Vector3(-15.0, 0.0, 20.0))
	var h_check := baker.data.get_height(Vector3(-30.0, 0.0, 48.0))
	var h_rust := float(kernel.height_at(-30.0, 48.0, 1))
	print("BAKE_VERIFY plaza=%d road=%d grass=%d h_t3d=%.4f h_rust=%.4f regions=%d" % [
		id_plaza, id_road, id_grass, h_check, h_rust, baker.data.get_region_count()
	])
	assert(id_plaza == 3, "Expected WetFlagstone(3) at plaza, got %d" % id_plaza)
	assert(id_road == 2, "Expected DirtRoad(2) on road, got %d" % id_road)
	assert(id_grass == 0, "Expected Grass(0) in field, got %d" % id_grass)
	assert(absf(h_check - h_rust) < 0.05, "Height mismatch %.4f vs %.4f" % [h_check, h_rust])

	baker.data.save_directory(TERRAIN_DATA_DIR)
	world_root.remove_child(baker)
	baker.queue_free()
	await process_frame

	var terrain := Terrain3D.new()
	terrain.name = "Terrain3D"
	terrain.free_editor_textures = false
	terrain.region_size = Terrain3D.SIZE_256
	terrain.vertex_spacing = 0.5
	terrain.collision_mode = Terrain3DCollision.DYNAMIC_GAME
	terrain.collision_layer = 1
	terrain.tessellation_level = 2
	terrain.mesh_size = 64
	terrain.cull_margin = 120.0
	terrain.material = ResourceLoader.load(mat_path, "", ResourceLoader.CACHE_MODE_REPLACE)
	terrain.assets = ResourceLoader.load(assets_path, "", ResourceLoader.CACHE_MODE_REPLACE)
	world_root.add_child(terrain)
	await process_frame

	# 5. Configure Sky3D + ACES Filmic + SSAO + SSIL environment
	var sky_script := preload("res://addons/sky_3d/src/Sky3D.gd")
	var sky3d := sky_script.new() as Sky3D
	sky3d.name = "Sky3D"
	world_root.add_child(sky3d)
	await process_frame

	sky3d.game_time_enabled = false
	sky3d.editor_time_enabled = false
	sky3d.current_time = 16.45
	sky3d.sun_energy = 1.48
	sky3d.ambient_energy = 0.44
	sky3d.sky_contribution = 0.78
	sky3d.tonemap_exposure = 0.94
	sky3d.cloud_intensity = 0.72
	sky3d.wind_speed = 3.2
	sky3d.wind_direction = deg_to_rad(55.0)

	if sky3d.sun != null:
		sky3d.sun.shadow_enabled = true
		sky3d.sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		sky3d.sun.directional_shadow_max_distance = 110.0
		sky3d.sun.directional_shadow_blend_splits = true
		sky3d.sun.shadow_blur = 1.4
		sky3d.sun.shadow_bias = 0.04
	if sky3d.moon != null:
		sky3d.moon.shadow_enabled = false

	var env := sky3d.environment
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 6.0
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 1.35
	env.ssil_enabled = true
	env.ssil_radius = 4.0
	env.ssil_intensity = 0.65
	env.glow_enabled = true
	env.glow_intensity = 0.34
	env.glow_bloom = 0.08
	env.glow_hdr_threshold = 1.05
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 38.0
	env.fog_depth_end = 135.0
	env.fog_density = 0.24
	env.fog_sky_affect = 0.48
	env.fog_aerial_perspective = 0.45
	env.fog_height = 1.5
	env.fog_height_density = 0.03
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.06

	var env_path := WORLD_DIR + "wuxia_environment.tres"
	assert(ResourceSaver.save(env, env_path) == OK, "Failed to save wuxia_environment.tres")
	sky3d.environment = ResourceLoader.load(env_path, "", ResourceLoader.CACHE_MODE_REPLACE)

	if sky3d.sun != null:
		terrain.light_target = sky3d.sun

	# 6. ReflectionProbe for specular wet stone & metallic highlights
	var probe := ReflectionProbe.new()
	probe.name = "ReflectionProbe"
	probe.size = Vector3(300.0, 80.0, 300.0)
	probe.origin_offset = Vector3(0.0, 4.0, 0.0)
	probe.blend_distance = 12.0
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	world_root.add_child(probe)

	# 7. GPU Wind-Swept Grass Field (Terrain3DParticles) filtered strictly to Grass Layer 0
	var proc_tpl := load("res://addons/terrain_3d/extras/particle_example/process_material.tres") as ShaderMaterial
	var proc_mat := proc_tpl.duplicate(true) as ShaderMaterial
	proc_mat.set_shader_parameter("texture_filter", 0)
	proc_mat.set_shader_parameter("surface_slope_min", 0.85)
	proc_mat.set_shader_parameter("min_scale", Vector3(0.055, 0.32, 0.055))
	proc_mat.set_shader_parameter("max_scale", Vector3(0.085, 0.56, 0.085))
	proc_mat.set_shader_parameter("clod_scale_boost", 0.90)
	proc_mat.set_shader_parameter("position_offset", Vector3(0.0, 0.20, 0.0))
	proc_mat.set_shader_parameter("random_spacing", 0.65)
	proc_mat.set_shader_parameter("wind_strength", 0.72)
	var proc_path := WORLD_DIR + "wuxia_grass_process.tres"
	assert(ResourceSaver.save(proc_mat, proc_path) == OK, "Failed to save wuxia_grass_process.tres")

	var grass_mat := ShaderMaterial.new()
	grass_mat.shader = load("res://shaders/wuxia_grass.gdshader") as Shader
	grass_mat.set_shader_parameter("wind_direction", Vector2(0.85, 0.52))
	var gmat_path := WORLD_DIR + "wuxia_grass_mat.tres"
	assert(ResourceSaver.save(grass_mat, gmat_path) == OK, "Failed to save wuxia_grass_mat.tres")

	var ribbon := RibbonTrailMesh.new()
	ribbon.shape = RibbonTrailMesh.SHAPE_FLAT
	ribbon.size = 1.0
	ribbon.sections = 5
	ribbon.section_length = 0.18
	ribbon.section_segments = 1
	var rmesh_path := WORLD_DIR + "wuxia_grass_blade.tres"
	assert(ResourceSaver.save(ribbon, rmesh_path) == OK, "Failed to save wuxia_grass_blade.tres")

	var grass_tpl := preload("res://addons/terrain_3d/extras/particle_example/Terrain3DParticles.tscn")
	var grass_node := grass_tpl.instantiate()
	grass_node.name = "WuxiaGrassField"
	world_root.add_child(grass_node)
	grass_node.set("instance_spacing", 0.16)
	grass_node.set("cell_width", 18.0)
	grass_node.set("grid_width", 5)
	grass_node.set("shadow_mode", GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	grass_node.set("process_material", ResourceLoader.load(proc_path, "", ResourceLoader.CACHE_MODE_REPLACE))
	grass_node.set("mesh", ResourceLoader.load(rmesh_path, "", ResourceLoader.CACHE_MODE_REPLACE))
	grass_node.set("mesh_material_override", ResourceLoader.load(gmat_path, "", ResourceLoader.CACHE_MODE_REPLACE))
	grass_node.set("terrain", terrain)

	# Assign owners cleanly so PackedScene serializes all persistent scene nodes (excluding dynamic GPUParticles3D pool)
	terrain.clipmap_target = null
	terrain.collision_target = null
	world_root.remove_child(tmp_cam)
	tmp_cam.queue_free()
	sky3d.owner = world_root
	for c: Node in sky3d.get_children():
		c.owner = world_root
	probe.owner = world_root
	terrain.owner = world_root
	grass_node.owner = world_root
	for gp: Node in grass_node.get_children():
		gp.owner = null

	var packed := PackedScene.new()
	var perr := packed.pack(world_root)
	assert(perr == OK, "Failed to pack WuxiaWorld scene: %s" % error_string(perr))
	var serr := ResourceSaver.save(packed, SCENE_OUT_PATH)
	assert(serr == OK, "Failed to save %s" % SCENE_OUT_PATH)

	# Inject data_directory into serialized Terrain3D node without triggering headless reload crash
	var tscn_f := FileAccess.open(SCENE_OUT_PATH, FileAccess.READ)
	assert(tscn_f != null, "Failed to re-open %s" % SCENE_OUT_PATH)
	var tscn_txt := tscn_f.get_as_text()
	tscn_f.close()
	var hdr := "[node name=\"Terrain3D\" type=\"Terrain3D\" parent=\".\"]"
	var hdr_idx := tscn_txt.find(hdr)
	if hdr_idx == -1:
		hdr = "[node name=\"Terrain3D\" type=\"Terrain3D\" parent=\".\""
		hdr_idx = tscn_txt.find(hdr)
	assert(hdr_idx != -1, "Terrain3D node header not found in saved scene")
	var line_end := tscn_txt.find("\n", hdr_idx)
	if not tscn_txt.contains("data_directory ="):
		tscn_txt = tscn_txt.substr(0, line_end + 1) + "data_directory = \"%s\"\n" % TERRAIN_DATA_DIR + tscn_txt.substr(line_end + 1)
		var out_f := FileAccess.open(SCENE_OUT_PATH, FileAccess.WRITE)
		assert(out_f != null, "Failed to write updated %s" % SCENE_OUT_PATH)
		out_f.store_string(tscn_txt)
		out_f.close()

	print("WUXIA_WORLD_BAKED_OK scene=", SCENE_OUT_PATH)

	world_root.free()
	quit(0)
