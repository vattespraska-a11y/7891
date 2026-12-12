class_name ChunkBuilder
extends RefCounted
## 60m 高度场区块：程序化地形 + 顶点色 + 地表细节 MultiMesh +
## 区块 POI（村舍/山门/废祠/桥/石阶/竹林…）。区块卸载时整棵树 queue_free。

const CHUNK_SIZE := 60.0
const GRID := 36
## 同屏地面细节上限：9 块保持 < 2800，稳低于 3000 上限。
const GRASS_COUNT := 145
const CLUMP_COUNT := 16
const BUSH_COUNT := 8
const FLOWER_COUNT := 20
const STONE_COUNT := 20
const LEAF_COUNT := 18
const PUDDLE_COUNT := 3
const BAMBOO_CLUSTERS := 36
const CROP_COUNT := 100
const REED_COUNT := 80

var world: Node
var factory: BuildingFactory
var use_terrain3d := false
var rng := RandomNumberGenerator.new()

var _terrain_mat: ShaderMaterial
var _grass_mat: ShaderMaterial
var _leaf_mat: StandardMaterial3D
var _stone_mat: StandardMaterial3D
var _crop_mat: ShaderMaterial
var _water_mat: StandardMaterial3D
var _brook_water_mat: ShaderMaterial
var _grass_mesh: ArrayMesh
var _leaf_quad: QuadMesh
var _stone_mesh: SphereMesh
var _crop_mesh: ArrayMesh
var _bamboo_stalk: ArrayMesh
var _bamboo_leaf: ArrayMesh
var _bamboo_stalk_mat: StandardMaterial3D
var _bamboo_leaf_mat: ShaderMaterial
var _pine_mat: ShaderMaterial
var _flower_mat: ShaderMaterial
var _bush_mesh: ArrayMesh
var _clump_mesh: ArrayMesh

func _init(world_node: Node, building_factory: BuildingFactory) -> void:
	world = world_node
	factory = building_factory
	_make_shared()

# ------------------------------------------------------------------ 共享资源

func _make_shared() -> void:
	# 彻底替换潦草地面贴图：改用世界空间程序化 3D 地形着色器（青石板+夯土路+多层草地+岩壁）。
	_terrain_mat = ShaderMaterial.new()
	_terrain_mat.shader = preload("res://shaders/wuxia_terrain.gdshader")

	var wind_shader := preload("res://shaders/wind_foliage.gdshader")
	_grass_mesh = _make_grass_mesh()
	_grass_mat = ShaderMaterial.new()
	_grass_mat.shader = wind_shader
	_grass_mat.set_shader_parameter("base_tint", Color("#8fa058"))
	_grass_mat.set_shader_parameter("wind_strength", 0.065)
	_grass_mat.set_shader_parameter("height_scale", 0.72)

	_leaf_quad = QuadMesh.new()
	_leaf_quad.size = Vector2(0.28, 0.2)
	_leaf_mat = _unshaded_vertex_color(Color("#8a6a3c"), 0.9)
	_stone_mesh = SphereMesh.new()
	_stone_mesh.radius = 0.5
	_stone_mesh.height = 0.75
	_stone_mesh.radial_segments = 5
	_stone_mesh.rings = 2
	_stone_mat = StandardMaterial3D.new()
	_stone_mat.albedo_color = Color("#878074")
	_stone_mat.roughness = 0.94

	_crop_mesh = _make_crop_mesh()
	_crop_mat = ShaderMaterial.new()
	_crop_mat.shader = wind_shader
	_crop_mat.set_shader_parameter("base_tint", Color("#b2ad5e"))
	_crop_mat.set_shader_parameter("wind_strength", 0.075)
	_crop_mat.set_shader_parameter("height_scale", 0.95)

	_water_mat = StandardMaterial3D.new()
	_water_mat.albedo_color = Color(0.30, 0.47, 0.53, 0.66)
	_water_mat.roughness = 0.12
	_water_mat.metallic = 0.12
	_water_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_water_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_water_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_brook_water_mat = ShaderMaterial.new()
	_brook_water_mat.shader = preload("res://shaders/brook_water.gdshader")

	_bamboo_stalk = _make_bamboo_stalk_mesh()
	_bamboo_leaf = _make_bamboo_leaf_mesh()
	_bamboo_stalk_mat = StandardMaterial3D.new()
	_bamboo_stalk_mat.albedo_color = Color("#6c8046")
	_bamboo_stalk_mat.roughness = 0.52
	_bamboo_leaf_mat = ShaderMaterial.new()
	_bamboo_leaf_mat.shader = wind_shader
	_bamboo_leaf_mat.set_shader_parameter("base_tint", Color("#739248"))
	_bamboo_leaf_mat.set_shader_parameter("wind_strength", 0.13)
	_bamboo_leaf_mat.set_shader_parameter("height_scale", 1.1)

	_pine_mat = ShaderMaterial.new()
	_pine_mat.shader = wind_shader
	_pine_mat.set_shader_parameter("base_tint", Color("#475c3e"))
	_pine_mat.set_shader_parameter("wind_strength", 0.045)
	_pine_mat.set_shader_parameter("height_scale", 1.5)

	_flower_mat = ShaderMaterial.new()
	_flower_mat.shader = wind_shader
	_flower_mat.set_shader_parameter("base_tint", Color.WHITE)
	_flower_mat.set_shader_parameter("wind_strength", 0.055)
	_flower_mat.set_shader_parameter("height_scale", 0.65)

	_bush_mesh = _make_canopy_mesh()
	_clump_mesh = _make_clump_mesh()

func _unshaded_vertex_color(color: Color, alpha: float = 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.98
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m

# ------------------------------------------------------------------ 地形

const FEATURE_TO_RUST_ID := {
	"village": 1, "farmland": 2, "bamboo": 3, "brook": 4,
	"mountain_road": 5, "gate": 6, "cliff": 7, "shrine": 8,
}

func height_at(wx: float, wz: float, region: Dictionary, precomputed_road_d: float = -1.0) -> float:
	var feature := str(region.get("feature", ""))
	if world != null and world.get("rust_kernel") != null:
		var fid: int = int(FEATURE_TO_RUST_ID.get(feature, 0))
		return float(world.rust_kernel.call("height_at", wx, wz, fid))
	var h := 0.18 * sin(wx * 0.043) + 0.14 * cos(wz * 0.051) + 0.07 * sin((wx + wz) * 0.11)
	if feature == "brook":
		var d := _segment_distance(wx, wz, Vector2(-112.0, -54.0), Vector2(-68.0, -8.0))
		h -= 0.62 * (1.0 - smoothstep(3.0, 7.5, d))
	elif feature == "cliff":
		h += smoothstep(96.0, 112.0, wx) * 1.15
	elif feature == "bamboo":
		h += sin(wx * 0.21 + wz * 0.14) * 0.07
	# 村口/山门/废祠的 POI 找平，让建筑与 NPC 站稳。
	if feature in ["village", "gate", "shrine", "farmland"]:
		for poi: Variant in region.get("pois", []):
			if typeof(poi) == TYPE_ARRAY and (poi as Array).size() >= 2:
				var p := Vector2(float(poi[0]), float(poi[1]))
				var d := Vector2(wx, wz).distance_to(p)
				if d < 9.0:
					var t := 1.0 - smoothstep(4.0, 9.0, d)
					h = lerpf(h, 0.16, t * 0.85)
	# 土路/石阶压平；道路是区块间连通的主干。
	var road_d := precomputed_road_d if precomputed_road_d >= 0.0 else float(world.call("road_distance", wx, wz))
	var rt := 1.0 - smoothstep(1.8, 3.4, road_d)
	h = lerpf(h, 0.14, rt * 0.92)
	return h

func _segment_distance(px: float, pz: float, a: Vector2, b: Vector2) -> float:
	var p := Vector2(px, pz)
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(0.001, ab.length_squared()), 0.0, 1.0)
	return p.distance_to(a + ab * t)

func build(region: Dictionary, chunk: Vector2i) -> Node3D:
	var center: Vector2 = world.call("chunk_center", chunk)
	rng.seed = int(center.x * 73856093) ^ int(center.y * 19349663) ^ (chunk.x * 31 + chunk.y * 17)
	var root := Node3D.new()
	root.name = "Chunk_%d_%d" % [chunk.x, chunk.y]
	root.position = Vector3(center.x, 0.0, center.y)
	if not use_terrain3d:
		_build_terrain(root, region, center)
	if str(region.get("feature", "")) == "brook":
		_build_water(root, center)
	_build_decor(root, region, center)
	_build_region_props(root, region, center)
	_batch_static_meshes(root)
	# 雾在 58m 结束；仅对未设置专属剔除距离的几何体应用 90m 默认上限，
	# 保留地表 MultiMesh 各自设定的 30m~48m 剔除距离，避免近景杂草/落叶超距渲染。
	for node: Node in root.find_children("*", "GeometryInstance3D", true, false):
		var gi := node as GeometryInstance3D
		if gi.visibility_range_end <= 0.0:
			gi.visibility_range_end = 90.0
	return root

## 静态建筑/道具按“材质 + 投影状态”合并，减少 draw call。
## 地形/水面/半透明物与 MultiMesh 不参与；碰撞体保持原样。
func _batch_static_meshes(root: Node3D) -> void:
	var groups: Dictionary = {}
	for child: Node in root.get_children():
		_collect_static(child, Transform3D.IDENTITY, groups)
	for key: int in groups:
		var items: Array = groups[key]
		if items.size() < 2:
			continue
		var mat: Material = items[0][0]
		var shadow := int(items[0][1])
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var appended := false
		for item: Array in items:
			var mesh: Mesh = item[2]
			var xform: Transform3D = item[3]
			for surface in mesh.get_surface_count():
				st.append_from(mesh, surface, xform)
				appended = true
		if not appended:
			continue
		var merged := st.commit()
		if merged == null or merged.get_surface_count() == 0:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "StaticBatch_%d" % key
		mi.mesh = merged
		mi.material_override = mat
		mi.cast_shadow = shadow
		root.add_child(mi)
		for item: Array in items:
			var node: MeshInstance3D = item[4]
			if is_instance_valid(node):
				node.free()

func _collect_static(node: Node, parent_xform: Transform3D, groups: Dictionary) -> void:
	if node is Node3D:
		var node3d := node as Node3D
		var xform := parent_xform * node3d.transform
		if node3d is MeshInstance3D:
			var mi := node3d as MeshInstance3D
			if mi.mesh != null and mi.material_override != null and mi.name != "Terrain" and mi.name != "Water":
				var mat := mi.material_override as BaseMaterial3D
				if mat != null and mat.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED:
					var key := int(mat.get_instance_id()) * 8 + mi.cast_shadow
					if not groups.has(key):
						groups[key] = []
					(groups[key] as Array).append([mat, mi.cast_shadow, mi.mesh, xform, mi])
		for child: Node in node3d.get_children():
			_collect_static(child, xform, groups)

func _build_terrain(root: Node3D, region: Dictionary, center: Vector2) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := CHUNK_SIZE / float(GRID)
	var verts := GRID + 1
	var feature := str(region.get("feature", ""))
	var is_plaza := feature == "village" or feature == "gate"
	var plaza_c := Vector2(-30.0, 30.0) if feature == "village" else Vector2(30.0, 30.0)
	# 整块地形只解析一次调色板，省掉每顶点 7 次 hex 字符串解析（9583 -> 7）
	var p: Dictionary = region.get("palette", {})
	var pal := {
		"grass_a": Color(str(p.get("grassA", "#5f6c3c"))).darkened(0.08),
		"grass_b": Color(str(p.get("grassB", "#7d844e"))).darkened(0.05),
		"grass_c": Color(str(p.get("grassC", "#4a5430"))).darkened(0.10),
		"dirt_a": Color(str(p.get("dirtA", "#a8916e"))),
		"dirt_a_dark": Color(str(p.get("dirtA", "#a8916e"))).darkened(0.06),
		"dirt_b": Color(str(p.get("dirtB", "#c2ad8a"))),
		"stone": Color(str(p.get("stone", "#8b8377"))),
		"moss": Color(str(p.get("moss", "#5a6a3c"))),
	}
	var hm_data := PackedFloat32Array()
	hm_data.resize(verts * verts)
	var rust_k: Object = world.get("rust_kernel") if world != null else null
	var fid: int = int(FEATURE_TO_RUST_ID.get(feature, 0))
	for iz in verts:
		var lz := -CHUNK_SIZE * 0.5 + float(iz) * step
		var wz := center.y + lz
		var row_off := iz * verts
		for ix in verts:
			var lx := -CHUNK_SIZE * 0.5 + float(ix) * step
			var wx := center.x + lx
			# 每顶点仅算 1 次 road_distance（此前重复算 4 次）
			var road_d := float(rust_k.call("road_distance", wx, wz)) if rust_k != null else float(world.call("road_distance", wx, wz))
			var h := float(rust_k.call("height_at", wx, wz, fid)) if rust_k != null else height_at(wx, wz, region, road_d)
			hm_data[row_off + ix] = h
			var road_w := 1.0 - smoothstep(1.5, 2.9, road_d)
			var stone_w := 0.0
			if is_plaza:
				stone_w = (1.0 - smoothstep(4.5, 9.5, Vector2(wx, wz).distance_to(plaza_c))) * 0.85
			elif feature == "mountain_road":
				stone_w = road_w * 0.72
			st.set_color(_terrain_color_fast(wx, wz, feature, road_d, road_w, is_plaza, plaza_c, pal))
			st.set_uv(Vector2(wx * 0.24, wz * 0.24))
			st.set_uv2(Vector2(road_w, stone_w))
			st.add_vertex(Vector3(lx, h, lz))
	for iz in GRID:
		for ix in GRID:
			var i := iz * verts + ix
			# 逆时针（从上往下看）以保证法线朝上，避免被背面剔除。
			st.add_index(i)
			st.add_index(i + 1)
			st.add_index(i + verts)
			st.add_index(i + 1)
			st.add_index(i + verts + 1)
			st.add_index(i + verts)
	st.generate_normals()
	var mesh := st.commit()
	var mi := MeshInstance3D.new()
	mi.name = "Terrain"
	mi.mesh = mesh
	mi.material_override = _terrain_mat
	root.add_child(mi)
	var body := StaticBody3D.new()
	body.name = "TerrainBody"
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	# 使用 HeightMapShape3D 替代 create_trimesh_shape（构建更快且物理内存更低）
	var hm := HeightMapShape3D.new()
	hm.map_width = verts
	hm.map_depth = verts
	hm.map_data = hm_data
	shape.shape = hm
	shape.scale = Vector3(step, 1.0, step)
	body.add_child(shape)
	root.add_child(body)

func _terrain_color_fast(wx: float, wz: float, feature: String, road_d: float, road_w: float,
		is_plaza: bool, plaza_c: Vector2, pal: Dictionary) -> Color:
	var grass_a: Color = pal["grass_a"]
	var grass_b: Color = pal["grass_b"]
	var grass_c: Color = pal["grass_c"]
	var dirt_a: Color = pal["dirt_a"]
	var dirt_a_dark: Color = pal["dirt_a_dark"]
	var dirt_b: Color = pal["dirt_b"]
	var stone: Color = pal["stone"]
	var moss: Color = pal["moss"]
	var n1 := 0.5 + 0.5 * sin(wx * 0.31 + wz * 0.17) * cos(wx * 0.07 - wz * 0.23)
	var n2 := 0.5 + 0.5 * sin(wx * 0.83 - wz * 0.61 + 1.7)
	var col := grass_a.lerp(grass_b, n1).lerp(grass_c, n2 * 0.48)
	var patch := 0.5 + 0.5 * sin(wx * 0.19 + 0.7) * sin(wz * 0.16 - 1.1)
	col = col.lerp(grass_c, patch * 0.28)
	if feature == "farmland":
		var furrow := 0.5 + 0.5 * sin(wz * 0.95 + sin(wx * 0.06) * 1.6)
		col = col.lerp(dirt_a, furrow * 0.34)
	elif feature == "bamboo":
		col = col.lerp(grass_c, 0.22)
	elif feature == "brook":
		var d := _segment_distance(wx, wz, Vector2(-112.0, -54.0), Vector2(-68.0, -8.0))
		var t := 1.0 - smoothstep(2.5, 7.0, d)
		col = col.lerp(stone, t * 0.55).lerp(moss, (1.0 - t) * n2 * 0.18)
	elif feature == "cliff":
		col = col.lerp(stone, smoothstep(99.0, 111.0, wx) * 0.62)
	elif feature == "shrine":
		col = col.lerp(moss, n2 * 0.26)
	var dirt := dirt_a_dark.lerp(dirt_b, n2)
	col = col.lerp(dirt, road_w * 0.98)
	var edge := (1.0 - smoothstep(2.6, 3.6, absf(road_d - 2.8))) * 0.18
	col = col.darkened(edge)
	if is_plaza:
		var plaza := 1.0 - smoothstep(4.0, 9.0, Vector2(wx, wz).distance_to(plaza_c))
		col = col.lerp(dirt, plaza * 0.55)
	elif feature == "mountain_road":
		col = col.lerp(stone, road_w * 0.38)
	var v := 0.86 + 0.28 * (0.5 + 0.5 * sin(wx * 1.93 + wz * 2.71))
	col = col.lightened(maxf(0.0, v - 1.0) * 0.7).darkened(maxf(0.0, 1.0 - v) * 0.7)
	return col

# ------------------------------------------------------------------ 水

func _build_water(root: Node3D, center: Vector2) -> void:
	var mid := Vector2(-90.0, -31.0)
	var a := Vector2(-112.0, -54.0)
	var b := Vector2(-68.0, -8.0)
	var yaw := rad_to_deg(atan2(b.x - a.x, b.y - a.y))
	var plane := PlaneMesh.new()
	plane.size = Vector2(7.4, 54.0)
	var mi := MeshInstance3D.new()
	mi.name = "Water"
	mi.mesh = plane
	mi.material_override = _brook_water_mat
	mi.position = Vector3(mid.x - center.x, -0.20, mid.y - center.y)
	mi.rotation_degrees = Vector3(0.0, yaw, 0.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)

# ------------------------------------------------------------------ 地表细节

func _build_decor(root: Node3D, region: Dictionary, center: Vector2) -> void:
	var feature := str(region.get("feature", ""))
	if use_terrain3d:
		_build_decor_glb(root, region, center, feature)
		match feature:
			"bamboo":
				_build_bamboo(root, region, center)
			"farmland":
				_build_crops(root, region, center)
			"brook":
				_build_reeds(root, region, center)
		_build_boulders(root, region, center)
		_build_pines(root, region, center)
		return
	var ground_transforms: Array[Transform3D] = []
	var ground_colors: Array[Color] = []
	var stone_transforms: Array[Transform3D] = []
	var stone_colors: Array[Color] = []
	var leaf_transforms: Array[Transform3D] = []
	var leaf_colors: Array[Color] = []
	var puddle_transforms: Array[Transform3D] = []
	var clump_transforms: Array[Transform3D] = []
	var clump_colors: Array[Color] = []
	var bush_transforms: Array[Transform3D] = []
	var bush_colors: Array[Color] = []
	var flower_transforms: Array[Transform3D] = []
	var flower_colors: Array[Color] = []
	# 草簇
	var tries := 0
	while ground_transforms.size() < GRASS_COUNT and tries < GRASS_COUNT * 8:
		tries += 1
		var lx := rng.randf_range(-29.0, 29.0)
		var lz := rng.randf_range(-29.0, 29.0)
		var wx := center.x + lx
		var wz := center.y + lz
		if float(world.call("road_distance", wx, wz)) < 3.3:
			continue
		if feature == "brook" and _segment_distance(wx, wz, Vector2(-112.0, -54.0), Vector2(-68.0, -8.0)) < 4.0:
			continue
		var h := height_at(wx, wz, region)
		var s := rng.randf_range(1.0, 2.1)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * 1.2, s))
		ground_transforms.append(Transform3D(basis, Vector3(lx, h, lz)))
		var tint := rng.randf_range(0.68, 1.12)
		ground_colors.append(Color(tint * 0.86, tint, tint * 0.70, 1.0))
	# 大块草皮/灌木影，压住“纯色平地”。
	var clump_tries := 0
	while clump_transforms.size() < CLUMP_COUNT and clump_tries < CLUMP_COUNT * 8:
		clump_tries += 1
		var lx := rng.randf_range(-27.0, 27.0)
		var lz := rng.randf_range(-27.0, 27.0)
		var wx := center.x + lx
		var wz := center.y + lz
		if float(world.call("road_distance", wx, wz)) < 3.6:
			continue
		var h := height_at(wx, wz, region)
		var s := rng.randf_range(0.9, 2.2)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, 1.0, s))
		clump_transforms.append(Transform3D(basis, Vector3(lx, h + 0.01, lz)))
		var tint := rng.randf_range(0.62, 0.95)
		clump_colors.append(Color(tint * 0.72, tint * 0.94, tint * 0.52, 1.0))
	# 灌木/花点：立体 3D 灌木簇与随风摇曳野花。
	var bush_tries := 0
	while bush_transforms.size() < BUSH_COUNT and bush_tries < BUSH_COUNT * 10:
		bush_tries += 1
		var lx := rng.randf_range(-27.0, 27.0)
		var lz := rng.randf_range(-27.0, 27.0)
		var wx := center.x + lx
		var wz := center.y + lz
		if float(world.call("road_distance", wx, wz)) < 4.2:
			continue
		var h := height_at(wx, wz, region)
		var s := rng.randf_range(0.55, 1.35)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s * 1.2, s, s * 1.1))
		bush_transforms.append(Transform3D(basis, Vector3(lx, h + s * 0.35, lz)))
		var tint := rng.randf_range(0.55, 0.9)
		bush_colors.append(Color(tint * 0.66, tint * 0.82, tint * 0.52, 1.0))
	for i in FLOWER_COUNT:
		var lx := rng.randf_range(-27.0, 27.0)
		var lz := rng.randf_range(-27.0, 27.0)
		var wx := center.x + lx
		var wz := center.y + lz
		if float(world.call("road_distance", wx, wz)) < 3.1:
			continue
		var h := height_at(wx, wz, region)
		var s := rng.randf_range(0.38, 0.75)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s))
		flower_transforms.append(Transform3D(basis, Vector3(lx, h, lz)))
		var pick := rng.randi_range(0, 2)
		flower_colors.append([Color("#e9d98a"), Color("#e6b7bd"), Color("#eef0e2")][pick])
	# 石子
	for i in STONE_COUNT:
		var lx := rng.randf_range(-28.0, 28.0)
		var lz := rng.randf_range(-28.0, 28.0)
		var wx := center.x + lx
		var wz := center.y + lz
		var h := height_at(wx, wz, region)
		var s := rng.randf_range(0.10, 0.42)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s * 1.3, s, s))
		stone_transforms.append(Transform3D(basis, Vector3(lx, h + s * 0.18, lz)))
		var g := rng.randf_range(0.72, 1.08)
		stone_colors.append(Color(g, g * 0.98, g * 0.92, 1.0))
	# 路心踏步石：让土路有“走出来的路”的层次。
	var path_stones := 0
	var path_tries := 0
	while path_stones < 10 and path_tries < 60:
		path_tries += 1
		var lx := rng.randf_range(-28.0, 28.0)
		var lz := rng.randf_range(-28.0, 28.0)
		var wx := center.x + lx
		var wz := center.y + lz
		var road := float(world.call("road_distance", wx, wz))
		if road < 0.4 or road > 1.6:
			continue
		path_stones += 1
		var h := height_at(wx, wz, region)
		var s := rng.randf_range(0.28, 0.55)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s * 1.4, s * 0.28, s))
		stone_transforms.append(Transform3D(basis, Vector3(lx, h + 0.035, lz)))
		var g := rng.randf_range(0.72, 1.02)
		stone_colors.append(Color(g, g * 0.97, g * 0.9, 1.0))
	# 落叶
	for i in LEAF_COUNT:
		var lx := rng.randf_range(-28.0, 28.0)
		var lz := rng.randf_range(-28.0, 28.0)
		var wx := center.x + lx
		var wz := center.y + lz
		var h := height_at(wx, wz, region)
		var basis := Basis(Vector3.RIGHT, -PI * 0.5) * Basis(Vector3.UP, rng.randf() * TAU)
		basis = basis.scaled(Vector3.ONE * rng.randf_range(0.7, 1.4))
		leaf_transforms.append(Transform3D(basis, Vector3(lx, h + 0.03, lz)))
		var g := rng.randf_range(0.6, 1.0)
		leaf_colors.append(Color(g, g * 0.72, g * 0.42, 0.9))
	# 水洼（低洼/路边；竹林木桥、溪谷多几个）
	var puddle_wanted := PUDDLE_COUNT + (2 if feature in ["brook", "bamboo"] else 0)
	for i in puddle_wanted:
		var lx := rng.randf_range(-24.0, 24.0)
		var lz := rng.randf_range(-24.0, 24.0)
		var wx := center.x + lx
		var wz := center.y + lz
		var h := height_at(wx, wz, region)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(
			Vector3(rng.randf_range(0.9, 2.0), 1.0, rng.randf_range(0.6, 1.3)))
		puddle_transforms.append(Transform3D(basis, Vector3(lx, h + 0.035, lz)))

	_add_mm(root, _bush_mesh, _pine_mat, bush_transforms, bush_colors, true, 40.0, "Bushes")
	_add_mm(root, _grass_mesh, _flower_mat, flower_transforms, flower_colors, false, 30.0, "Flowers")
	_add_mm(root, _clump_mesh, _grass_mat, clump_transforms, clump_colors, false, 38.0, "GrassClumps")
	_add_mm(root, _grass_mesh, _grass_mat, ground_transforms, ground_colors, false, 46.0, "GrassTufts")
	_add_mm(root, _stone_mesh, _stone_mat, stone_transforms, stone_colors, false, 40.0, "Pebbles")
	_add_mm(root, _leaf_quad, _leaf_mat, leaf_transforms, leaf_colors, false, 34.0, "FallenLeaves")
	_add_mm(root, _clump_mesh, _water_mat, puddle_transforms, [], false, 34.0, "Puddles")

	match feature:
		"bamboo":
			_build_bamboo(root, region, center)
		"farmland":
			_build_crops(root, region, center)
		"brook":
			_build_reeds(root, region, center)
	# 较大的石块/树木，给远景剪影
	_build_boulders(root, region, center)
	_build_pines(root, region, center)

func _add_mm(root: Node3D, mesh: Mesh, material: Material, transforms: Array[Transform3D],
		colors: Array[Color], cast_shadow: bool, visible_range: float, node_name: String) -> void:
	if transforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not colors.is_empty()
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in transforms.size():
		mm.set_instance_transform(i, transforms[i])
		if mm.use_colors:
			mm.set_instance_color(i, colors[i] if i < colors.size() else Color.WHITE)
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = material
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow \
		else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = visible_range
	root.add_child(mmi)

func _build_decor_glb(root: Node3D, region: Dictionary, center: Vector2, feature: String) -> void:
	# Terrain3D 模式下：草由 GPU Terrain3DParticles 绘制，灌木与苔石使用 GPU MultiMesh 实例化真实 PBR GLB。
	var bush_specs: Array = []
	var bush_tries := 0
	while bush_specs.size() < 3 and bush_tries < 30:
		bush_tries += 1
		var lx := rng.randf_range(-26.0, 26.0)
		var lz := rng.randf_range(-26.0, 26.0)
		var wx := center.x + lx
		var wz := center.y + lz
		if float(world.call("road_distance", wx, wz)) < 4.5:
			continue
		if feature == "brook" and _segment_distance(wx, wz, Vector2(-112.0, -54.0), Vector2(-68.0, -8.0)) < 4.5:
			continue
		var h := height_at(wx, wz, region)
		bush_specs.append({"pos": Vector3(lx, h - 0.04, lz), "yaw": rng.randf() * 360.0, "h": rng.randf_range(0.72, 1.25)})
	factory.spawn_glb_instanced(root, factory.NATURE_DIR + "wuxia_bush.glb", bush_specs, false, 44.0)

	var rock_specs: Array = []
	var rock_tries := 0
	while rock_specs.size() < 3 and rock_tries < 30:
		rock_tries += 1
		var lx := rng.randf_range(-26.0, 26.0)
		var lz := rng.randf_range(-26.0, 26.0)
		var wx := center.x + lx
		var wz := center.y + lz
		if float(world.call("road_distance", wx, wz)) < 3.8:
			continue
		var h := height_at(wx, wz, region)
		rock_specs.append({"pos": Vector3(lx, h - 0.08, lz), "yaw": rng.randf() * 360.0, "h": rng.randf_range(0.38, 0.88)})
	factory.spawn_glb_instanced(root, factory.NATURE_DIR + "wuxia_moss_rock.glb", rock_specs, false, 44.0)

# ------------------------------------------------------------------ 特色地被

func _build_bamboo(root: Node3D, region: Dictionary, center: Vector2) -> void:
	if use_terrain3d:
		var bamboo_specs: Array = []
		var attempts := 0
		while bamboo_specs.size() < 16 and attempts < 160:
			attempts += 1
			var lx := rng.randf_range(-27.0, 27.0)
			var lz := rng.randf_range(-27.0, 27.0)
			var wx := center.x + lx
			var wz := center.y + lz
			if float(world.call("road_distance", wx, wz)) < 4.5:
				continue
			if Vector2(lx, lz - 4.0).length() < 4.5:
				continue
			var h := height_at(wx, wz, region)
			bamboo_specs.append({"pos": Vector3(lx, h - 0.12, lz), "yaw": rng.randf() * 360.0, "h": rng.randf_range(6.5, 9.5)})
			if bamboo_specs.size() <= 8:
				var body := StaticBody3D.new()
				body.collision_layer = 1
				body.collision_mask = 0
				body.position = Vector3(lx, h + 1.8, lz)
				var cs := CollisionShape3D.new()
				var shape := CylinderShape3D.new()
				shape.radius = 0.45
				shape.height = 3.6
				cs.shape = shape
				body.add_child(cs)
				root.add_child(body)
		factory.spawn_glb_instanced(root, factory.NATURE_DIR + "wuxia_bamboo_clump.glb", bamboo_specs, true, 56.0)
		return
	## 100% 真 3D 竹林：竹节竹竿 + 立体舒展三层竹叶冠（随风摇曳，无 2D 贴图面片）。
	var stalk_xforms: Array[Transform3D] = []
	var leaf_xforms: Array[Transform3D] = []
	var leaf_colors: Array[Color] = []
	var clusters := 0
	var attempts := 0
	while clusters < BAMBOO_CLUSTERS and attempts < BAMBOO_CLUSTERS * 12:
		attempts += 1
		var lx := rng.randf_range(-28.0, 28.0)
		var lz := rng.randf_range(-28.0, 28.0)
		var wx := center.x + lx
		var wz := center.y + lz
		if float(world.call("road_distance", wx, wz)) < 4.4:
			continue
		clusters += 1
		var h := height_at(wx, wz, region)
		var cluster_h := rng.randf_range(6.8, 10.6)
		var count := rng.randi_range(3, 4)
		for s in count:
			var hh := cluster_h + rng.randf_range(-0.9, 1.1)
			var lean_x := rng.randf_range(-0.07, 0.07)
			var lean_z := rng.randf_range(-0.07, 0.07)
			var basis := Basis.from_euler(Vector3(lean_x, rng.randf() * TAU, lean_z)).scaled(Vector3(1.0, hh, 1.0))
			var pos := Vector3(lx + rng.randf_range(-1.1, 1.1), h, lz + rng.randf_range(-1.1, 1.1))
			stalk_xforms.append(Transform3D(basis, pos))
			for f: float in [0.46, 0.68, 0.88]:
				var ls := rng.randf_range(1.15, 1.85)
				leaf_xforms.append(Transform3D(
					Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(ls, ls * 0.9, ls)),
					pos + Vector3(sin(lean_z) * hh * f * 0.5, hh * f, sin(lean_x) * hh * f * 0.5)
				))
				var g := rng.randf_range(0.76, 1.12)
				leaf_colors.append(Color(g * 0.88, g, g * 0.78, 1.0))
		if clusters <= 8:
			var body := StaticBody3D.new()
			body.collision_layer = 1
			body.collision_mask = 0
			body.position = Vector3(lx, h + 1.8, lz)
			var cs := CollisionShape3D.new()
			var shape := CylinderShape3D.new()
			shape.radius = 0.42
			shape.height = 3.6
			cs.shape = shape
			body.add_child(cs)
			root.add_child(body)
	_add_mm(root, _bamboo_stalk, _bamboo_stalk_mat, stalk_xforms, [], false, 48.0, "BambooStalks")
	_add_mm(root, _bamboo_leaf, _bamboo_leaf_mat, leaf_xforms, leaf_colors, false, 48.0, "BambooLeaves")
	for i in 4:
		var lx := rng.randf_range(-20.0, 20.0)
		var lz := rng.randf_range(-20.0, 20.0)
		var h := height_at(center.x + lx, center.y + lz, region)
		var mi := MeshInstance3D.new()
		mi.mesh = _bamboo_stalk
		mi.material_override = _bamboo_stalk_mat
		mi.position = Vector3(lx, h + 0.12, lz)
		mi.scale = Vector3(1.4, rng.randf_range(2.4, 3.8), 1.4)
		mi.rotation_degrees = Vector3(90.0, rng.randf() * 180.0, 0.0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)

func _build_crops(root: Node3D, region: Dictionary, center: Vector2) -> void:
	var xforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	var rows := 6
	var per_row := CROP_COUNT / rows
	for row in rows:
		var base_z := -16.0 + float(row) * 6.0
		for i in per_row:
			var lx := -24.0 + float(i) * (48.0 / float(per_row - 1)) + rng.randf_range(-0.5, 0.5)
			var lz := base_z + rng.randf_range(-0.6, 0.6)
			var wx := center.x + lx
			var wz := center.y + lz
			if float(world.call("road_distance", wx, wz)) < 3.6:
				continue
			var h := height_at(wx, wz, region)
			var s := rng.randf_range(0.75, 1.2)
			var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s))
			xforms.append(Transform3D(basis, Vector3(lx, h, lz)))
			var g := rng.randf_range(0.82, 1.12)
			colors.append(Color(g * 0.92, g, g * 0.55, 1.0))
	_add_mm(root, _crop_mesh, _crop_mat, xforms, colors, false, 42.0, "Crops")

func _build_reeds(root: Node3D, region: Dictionary, center: Vector2) -> void:
	var xforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	var attempts := 0
	while xforms.size() < REED_COUNT and attempts < REED_COUNT * 8:
		attempts += 1
		var lx := rng.randf_range(-28.0, 28.0)
		var lz := rng.randf_range(-28.0, 28.0)
		var d := _segment_distance(center.x + lx, center.y + lz, Vector2(-112.0, -54.0), Vector2(-68.0, -8.0))
		if d < 3.0 or d > 6.2:
			continue
		var h := height_at(center.x + lx, center.y + lz, region)
		var s := rng.randf_range(0.8, 1.5)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s))
		xforms.append(Transform3D(basis, Vector3(lx, h, lz)))
		var g := rng.randf_range(0.8, 1.1)
		colors.append(Color(g * 0.88, g, g * 0.72, 1.0))
	_add_mm(root, _crop_mesh, _crop_mat, xforms, colors, false, 38.0, "Reeds")

func _build_boulders(root: Node3D, region: Dictionary, center: Vector2) -> void:
	for i in 3:
		var lx := rng.randf_range(-24.0, 24.0)
		var lz := rng.randf_range(-24.0, 24.0)
		var wx := center.x + lx
		var wz := center.y + lz
		if float(world.call("road_distance", wx, wz)) < 4.5:
			continue
		var h := height_at(wx, wz, region)
		factory.painted_rock(root, Vector3(lx, h, lz), rng.randf_range(0.65, 1.35), true)

func _build_pines(root: Node3D, region: Dictionary, center: Vector2) -> void:
	## 精雕 3D 翠松与垂柳 GLB（wuxia_pine_tree, wuxia_willow_tree）。
	var feature := str(region.get("feature", ""))
	var count := 4 if feature == "wild" else 3
	var tree_choices := ["wuxia_willow_tree.glb", "wuxia_pine_tree.glb"] if feature in ["brook", "village", "farmland"] else ["wuxia_pine_tree.glb"]
	for i in count:
		var lx := rng.randf_range(-25.0, 25.0)
		var lz := rng.randf_range(-25.0, 25.0)
		var wx := center.x + lx
		var wz := center.y + lz
		if float(world.call("road_distance", wx, wz)) < 6.5:
			continue
		if feature in ["village", "gate"] and Vector2(lx, lz).length() < 13.0:
			continue
		var h := height_at(wx, wz, region)
		var th := rng.randf_range(5.4, 7.6)
		var chosen: String = factory.NATURE_DIR + tree_choices[rng.randi() % tree_choices.size()]
		var spawned := factory.spawn_glb(root, chosen, Vector3(lx, h - 0.12, lz), rng.randf() * 360.0, th, 0.0, false, true)
		if spawned == null:
			continue
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		body.position = Vector3(lx, h + 1.6, lz)
		var cs := CollisionShape3D.new()
		var shape := CylinderShape3D.new()
		shape.radius = 0.35
		shape.height = 3.2
		cs.shape = shape
		body.add_child(cs)
		root.add_child(body)

# ------------------------------------------------------------------ 区块 POI

func _build_region_props(root: Node3D, region: Dictionary, center: Vector2) -> void:
	var feature := str(region.get("feature", ""))
	match feature:
		"village":
			_build_village(root, region, center)
		"farmland":
			_build_farmland(root, region, center)
		"bamboo":
			_build_bamboo_poi(root, region, center)
		"brook":
			_build_brook_poi(root, region, center)
		"mountain_road":
			_build_road_poi(root, region, center)
		"gate":
			_build_gate_poi(root, region, center)
		"cliff":
			_build_cliff_poi(root, region, center)
		"shrine":
			_build_shrine_poi(root, region, center)
	# 路边石灯：每个区块 1~2 个，只在村口/山门/山道点亮。
	if feature in ["village", "gate", "mountain_road", "shrine"]:
		var lx := 0.0
		var lz := 0.0
		var wx := center.x + lx
		var wz := center.y + lz
		var h := height_at(wx, wz, region)
		factory.stone_lantern(root, Vector3(lx, h, lz), feature in ["village", "gate"])

func _world_y(region: Dictionary, lx: float, lz: float, center: Vector2) -> float:
	return height_at(center.x + lx, center.y + lz, region)

func _build_village(root: Node3D, region: Dictionary, center: Vector2) -> void:
	# 村口牌坊（门楼），主路穿过。
	var gate_y := _world_y(region, 0.0, -4.0, center)
	factory.gate_tower(root, Vector3(0.0, gate_y, -4.0), 0.0, "村 口")
	# 四座村舍
	# 立面朝道路与相机：左侧 +35°、右侧 -35°，正门/窗/檐口都能看到。
	var houses := [
		[-7.2, 7.0, 35.0, 5.2, 4.4, 3.0, true],
		[7.4, 5.5, -35.0, 4.8, 4.2, 2.9, false],
		[-10.5, 19.5, 42.0, 4.4, 3.8, 2.75, false],
		[10.2, 18.0, -42.0, 4.0, 3.6, 2.6, false],
	]
	for hspec: Array in houses:
		var lx: float = hspec[0]
		var lz: float = hspec[1]
		var y := _world_y(region, lx, lz, center)
		factory.village_house(root, Vector3(lx, y, lz), float(hspec[2]),
			float(hspec[3]), float(hspec[4]), float(hspec[5]), bool(hspec[6]))
	# 第二排背景屋：更小、更远，给村口制造建筑纵深。
	for spec: Array in [[-16.0, -7.0, 20.0, 3.4, 3.2, 2.7], [16.0, -9.0, -20.0, 3.2, 3.0, 2.6]]:
		var lx: float = spec[0]
		var lz: float = spec[1]
		var y2 := _world_y(region, lx, lz, center)
		factory.village_house(root, Vector3(lx, y2, lz), float(spec[2]),
			float(spec[3]), float(spec[4]), float(spec[5]), false)
	# 背景竹丛：使用自研高精翠绿竹丛 GLB。
	for bx: float in [-14.0, 14.0]:
		var by := _world_y(region, bx, -3.0, center)
		factory.spawn_glb(root, factory.NATURE_DIR + "wuxia_bamboo_clump.glb",
			Vector3(bx, by - 0.1, -3.0), rng.randf() * 360.0, 8.2, 0.0, false, true)
	# 沿青石村道悬灯结彩（《燕云十六声》暖色灯光氛围）
	for lz: float in [-1.5, 11.5]:
		var sy_l := _world_y(region, 0.0, lz, center)
		var arch := factory.spawn_glb(root, factory.BUILDINGS_DIR + "wuxia_street_lanterns.glb",
			Vector3(0.0, sy_l, lz), 0.0, 4.65, 0.0, false, true)
		if arch != null:
			var sl := OmniLight3D.new()
			sl.position = Vector3(0.0, 3.65, 0.0)
			sl.light_color = Color(1.0, 0.72, 0.36)
			sl.light_energy = 1.65
			sl.omni_range = 9.0
			sl.shadow_enabled = false
			arch.add_child(sl)
	var well_y := _world_y(region, 4.0, 11.0, center)
	factory.well(root, Vector3(4.0, well_y, 11.0))
	# 告示牌原本在周伯正前方，对话镜头里会把 NPC 整个挡住；西移 5m。
	var board_y := _world_y(region, -11.5, 13.0, center)
	factory.notice_board(root, Vector3(-11.5, board_y, 13.0), 12.0)
	# 近景写实百草药铺 + 货车木桶
	var stall_y := _world_y(region, -8.0, 4.0, center)
	var stall_path := factory.BUILDINGS_DIR + "wuxia_stall.glb"
	if not ResourceLoader.exists(stall_path):
		stall_path = factory.NATURE_DIR + "MarketStand_1.glb"
	var stall := factory.spawn_glb(root, stall_path, Vector3(-8.0, stall_y, 4.0), 18.0, 2.70, 0.0, true, true)
	if stall != null:
		factory._label(stall, "百 草 铺", Vector3(0.0, 2.35, 1.05), 44, 0.0052)
		var stall_light := OmniLight3D.new()
		stall_light.position = Vector3(0.4, 1.45, 0.8)
		stall_light.light_color = Color("#ffc27a")
		stall_light.light_energy = 0.65
		stall_light.omni_range = 4.6
		stall_light.shadow_enabled = false
		stall.add_child(stall_light)
	var cart_y := _world_y(region, 7.6, 10.5, center)
	factory.spawn_glb(root, factory.NATURE_DIR + "Cart.glb", Vector3(7.6, cart_y, 10.5), -32.0, 1.35, 0.0, true, true)
	var barrel_y := _world_y(region, 5.2, 8.0, center)
	factory.spawn_glb(root, factory.NATURE_DIR + "Barrel.glb", Vector3(5.2, barrel_y, 8.0), 0.0, 0.92, 0.0, true, true)
	if not use_terrain3d:
		_build_foreground_grass(root, region, center)
	# 竹篱：村舍之间与路边
	var f1 := _world_y(region, -14.0, 14.0, center)
	factory.fence_line(root, Vector3(-15.0, f1, 2.0), Vector3(-15.0, _world_y(region, -15.0, 26.0, center), 26.0))
	var f2 := _world_y(region, 14.0, 14.0, center)
	factory.fence_line(root, Vector3(14.0, f2, 0.0), Vector3(14.0, _world_y(region, 14.0, 24.0, center), 24.0))
	# 石灯两对：近景一对、门楼前一对。
	for lx: float in [-3.4, 3.4]:
		var y := _world_y(region, lx, 14.0, center)
		factory.stone_lantern(root, Vector3(lx, y, 14.0), lx > 0.0)
		var y2 := _world_y(region, lx, 2.0, center)
		factory.stone_lantern(root, Vector3(lx, y2, 2.0), false)

## 近景高草：沿村口主路两侧，压住画面底部，让地面有层次。
func _build_foreground_grass(root: Node3D, region: Dictionary, center: Vector2) -> void:
	var xforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	for i in 54:
		var side := -1.0 if i % 2 == 0 else 1.0
		var lx := side * rng.randf_range(3.4, 8.8)
		var lz := rng.randf_range(10.0, 26.0)
		var wx := center.x + lx
		var wz := center.y + lz
		var h := height_at(wx, wz, region)
		var s := rng.randf_range(0.6, 1.15)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * 1.15, s))
		xforms.append(Transform3D(basis, Vector3(lx, h, lz)))
		var tint := rng.randf_range(0.45, 0.8)
		colors.append(Color(tint * 0.78, tint, tint * 0.52, 1.0))
	_add_mm(root, _grass_mesh, _grass_mat, xforms, colors, false, 32.0, "ForegroundGrass")

func _build_farmland(root: Node3D, region: Dictionary, center: Vector2) -> void:
	# 旧驿亭（位于农田北侧，与第二章葛三秤/林照晚聚首点位呼应，留足 5m 前庭）
	var yiting_y := _world_y(region, 4.0, -5.5, center)
	factory.waystation(root, Vector3(4.0, yiting_y, -5.5), 0.0)
	for spec: Array in [[-10.0, 8.0, 14.0], [12.0, -2.0, -22.0]]:
		var lx: float = spec[0]
		var lz: float = spec[1]
		var y := _world_y(region, lx, lz, center)
		factory.scarecrow(root, Vector3(lx, y, lz), float(spec[2]))
	var y1 := _world_y(region, -18.0, 20.0, center)
	factory.fence_line(root, Vector3(-18.0, y1, 8.0), Vector3(-18.0, _world_y(region, -18.0, -18.0, center), -18.0))
	var y2 := _world_y(region, 18.0, 16.0, center)
	factory.fence_line(root, Vector3(18.0, y2, 6.0), Vector3(18.0, _world_y(region, 18.0, -16.0, center), -16.0))
	var y3 := _world_y(region, 0.0, -24.0, center)
	factory.notice_board(root, Vector3(2.0, y3, -24.0), 180.0)

func _build_bamboo_poi(root: Node3D, region: Dictionary, center: Vector2) -> void:
	# 听竹亭：精雕竹亭 GLB。
	var y := _world_y(region, 0.0, 4.0, center)
	var pav := factory.spawn_glb(root, factory.BUILDINGS_DIR + "wuxia_bamboo_pavilion.glb",
		Vector3(0.0, y, 4.0), 0.0, 4.35, 0.0, true, true)
	if pav != null:
		factory._label(pav, "听 竹", Vector3(0.0, 3.15, 1.85), 46, 0.0055)
	var yd := _world_y(region, 6.0, -10.0, center)
	factory.stone_lantern(root, Vector3(6.0, yd, -10.0), false)

func _build_brook_poi(root: Node3D, region: Dictionary, center: Vector2) -> void:
	var y := _world_y(region, 0.0, 5.0, center)
	factory.bridge(root, Vector3(0.0, y + 0.06, 5.0), -34.0, 14.0)
	var yl := _world_y(region, -8.0, 0.0, center)
	factory.stone_lantern(root, Vector3(-8.0, yl, 0.0), false)
	var yb := _world_y(region, 10.0, -9.0, center)
	factory.notice_board(root, Vector3(10.0, yb, -9.0), -20.0)
	# 岸边手绘大石
	for i in 5:
		var lx := rng.randf_range(-20.0, 20.0)
		var lz := rng.randf_range(-20.0, 20.0)
		var d := _segment_distance(center.x + lx, center.y + lz, Vector2(-112.0, -54.0), Vector2(-68.0, -8.0))
		if d < 3.0 or d > 5.5:
			continue
		var yy := height_at(center.x + lx, center.y + lz, region)
		factory.painted_rock(root, Vector3(lx, yy, lz), rng.randf_range(0.45, 0.95), false)
	# 木栈古渡 + 溪畔乌篷小舟 + 青莲芦苇 + 崖壁飞瀑（Blender 5.3.0 重制）
	var pier_scene := load("res://assets/models/nature/wuxia_wooden_pier.glb") as PackedScene
	if pier_scene != null:
		var pier := pier_scene.instantiate() as Node3D
		if pier != null:
			pier.position = Vector3(8.5, _world_y(region, 8.5, 11.5, center) - 0.12, 11.5)
			pier.rotation_degrees.y = -48.0
			pier.scale = Vector3.ONE * 0.72
			root.add_child(pier)
	var boat_scene := load("res://assets/models/nature/wuxia_sampan_boat.glb") as PackedScene
	if boat_scene != null:
		var boat := boat_scene.instantiate() as Node3D
		if boat != null:
			boat.position = Vector3(13.2, _world_y(region, 13.2, 15.2, center) - 0.38, 15.2)
			boat.rotation_degrees.y = 32.0
			boat.scale = Vector3.ONE * 0.85
			root.add_child(boat)
	var lotus_scene := load("res://assets/models/nature/wuxia_lotus_cluster.glb") as PackedScene
	if lotus_scene != null:
		for lpos: Vector2 in [Vector2(-10.0, -5.0), Vector2(4.0, 12.0), Vector2(-15.0, -11.0)]:
			var lot := lotus_scene.instantiate() as Node3D
			if lot != null:
				lot.position = Vector3(lpos.x, _world_y(region, lpos.x, lpos.y, center) - 0.15, lpos.y)
				lot.rotation_degrees.y = lpos.x * 19.0
				root.add_child(lot)
	var wf_cliff_scene := load("res://assets/models/nature/wuxia_waterfall_cliff.glb") as PackedScene
	if wf_cliff_scene != null:
		var wf_y := _world_y(region, -22.0, -16.0, center)
		var wf_cliff := wf_cliff_scene.instantiate() as Node3D
		if wf_cliff != null:
			wf_cliff.position = Vector3(-22.0, wf_y - 1.2, -16.0)
			wf_cliff.rotation_degrees.y = 42.0
			wf_cliff.scale = Vector3.ONE * 0.95
			root.add_child(wf_cliff)
		var wf_mi := MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(3.6, 8.2)
		qm.subdivide_width = 6
		qm.subdivide_depth = 8
		wf_mi.mesh = qm
		var wf_mat := ShaderMaterial.new()
		wf_mat.shader = preload("res://shaders/wuxia_waterfall.gdshader")
		wf_mi.material_override = wf_mat
		wf_mi.position = Vector3(-19.5, wf_y + 2.4, -13.4)
		wf_mi.rotation_degrees = Vector3(10.0, 42.0, 0.0)
		wf_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(wf_mi)

func _build_road_poi(root: Node3D, region: Dictionary, center: Vector2) -> void:
	var a := Vector3(-10.0, _world_y(region, -10.0, 20.0, center), 20.0)
	var b := Vector3(4.0, _world_y(region, 4.0, 2.0, center), 2.0)
	var c := Vector3(13.0, _world_y(region, 13.0, -18.0, center), -18.0)
	factory.stone_steps(root, a, b, 4.2)
	factory.stone_steps(root, b, c, 3.8)
	var y := _world_y(region, -4.0, -6.0, center)
	factory.stone_lantern(root, Vector3(-4.0, y, -6.0), true)
	var yb := _world_y(region, 7.0, 8.0, center)
	factory.notice_board(root, Vector3(7.0, yb, 8.0), 20.0)

func _build_gate_poi(root: Node3D, region: Dictionary, center: Vector2) -> void:
	var y := _world_y(region, 0.0, 0.0, center)
	factory.mountain_gate(root, Vector3(0.0, y, 0.0), 0.0)
	# 山门广场东侧奉祀高精度雕像《山河行侠像》（源自用户精雕模型）
	var sy := _world_y(region, 5.8, 5.5, center)
	factory._box(root, Vector3(2.2, 0.55, 2.2), Vector3(5.8, sy + 0.275, 5.5), "stone_dark")
	factory.spawn_glb(root, factory.LANDMARKS_DIR + "adventurer_statue.glb", Vector3(5.8, sy + 0.55, 5.5), -28.0, 2.5, 0.0, true, true)
	# 山门北侧高崖巍峨望楼（黄鹤楼古阁地标，沉稳古建质感）
	var ty := _world_y(region, -11.0, -17.0, center)
	factory.spawn_glb(root, factory.BUILDINGS_DIR + "huanghelou_tower.glb", Vector3(-11.0, ty, -17.0), 16.0, 14.5, 0.0, true, true)
	for lx: float in [-5.0, 5.0]:
		var ly := _world_y(region, lx, 8.0, center)
		factory.stone_lantern(root, Vector3(lx, ly, 8.0), true)
	var yb := _world_y(region, -9.0, -8.0, center)
	factory.notice_board(root, Vector3(-9.0, yb, -8.0), 25.0)

func _build_cliff_poi(root: Node3D, region: Dictionary, center: Vector2) -> void:
	for spec: Array in [[13.0, -6.0, 3.4], [17.0, 5.0, 2.6], [-14.0, -12.0, 2.2]]:
		var lx: float = spec[0]
		var lz: float = spec[1]
		var s: float = spec[2]
		var yy := _world_y(region, lx, lz, center)
		factory.painted_rock(root, Vector3(lx, yy, lz), s * 0.55, true)
	# 测风幡
	var y := _world_y(region, -4.0, 4.0, center)
	factory._cyl(root, 0.07, 0.09, 4.2, Vector3(-4.0, y + 2.1, 4.0), "wood_dark", 8)
	factory._quad(root, Vector2(0.8, 1.5), Vector3(-3.6, y + 3.2, 4.0), "cloth_red",
		Vector3(0.0, 12.0, 0.0))
	var yl := _world_y(region, 6.0, -2.0, center)
	factory.stone_lantern(root, Vector3(6.0, yl, -2.0), false)

func _build_shrine_poi(root: Node3D, region: Dictionary, center: Vector2) -> void:
	var y := _world_y(region, 0.0, 2.0, center)
	factory.ruined_shrine(root, Vector3(0.0, y, 2.0), 0.0)
	var yl := _world_y(region, -8.0, 8.0, center)
	factory.stone_lantern(root, Vector3(-8.0, yl, 8.0), true)
	# 古柳与老松替代原本枯柱
	var shrine_trees := ["wuxia_willow_tree.glb", "wuxia_pine_tree.glb", "wuxia_willow_tree.glb"]
	for i in 3:
		var lx := rng.randf_range(-16.0, 16.0)
		var lz := rng.randf_range(-16.0, 16.0)
		if Vector2(lx, lz - 2.0).length() < 6.5:
			continue
		var yy := _world_y(region, lx, lz, center)
		var tpath: String = factory.NATURE_DIR + shrine_trees[i]
		factory.spawn_glb(root, tpath, Vector3(lx, yy - 0.1, lz),
			rng.randf() * 360.0, rng.randf_range(5.2, 6.8), 0.0, false, true)

# ------------------------------------------------------------------ 网格

func _make_grass_mesh() -> ArrayMesh:
	## 5 瓣微弧立体的 3D 青草丛（带根暗梢亮顶点色，配合 wind_foliage.gdshader 摇曳）。
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 5:
		var ang := float(i) * TAU / 5.0 + float(i % 2) * 0.22
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		var side := Vector3(-sin(ang), 0.0, cos(ang)) * 0.055
		var h := 0.56 + 0.18 * float(i % 3)
		var lean := 0.14 + 0.06 * float(i % 2)
		var b0 := -side * 1.2 + dir * 0.03
		var b1 := side * 1.2 + dir * 0.03
		var m0 := dir * (lean * 0.45) + Vector3(0.0, h * 0.52, 0.0) - side * 0.55
		var m1 := dir * (lean * 0.45) + Vector3(0.0, h * 0.52, 0.0) + side * 0.55
		var tip := dir * lean + Vector3(0.0, h, 0.0)
		var root_c := Color(0.55, 0.62, 0.48)
		var mid_c := Color(0.84, 0.90, 0.72)
		var tip_c := Color(1.0, 1.0, 0.88)
		var n := (dir + Vector3(0.0, 0.6, 0.0)).normalized()
		st.set_normal(n); st.set_color(root_c); st.add_vertex(b0)
		st.set_normal(n); st.set_color(root_c); st.add_vertex(b1)
		st.set_normal(n); st.set_color(mid_c); st.add_vertex(m1)
		st.set_normal(n); st.set_color(root_c); st.add_vertex(b0)
		st.set_normal(n); st.set_color(mid_c); st.add_vertex(m1)
		st.set_normal(n); st.set_color(mid_c); st.add_vertex(m0)
		st.set_normal(n); st.set_color(mid_c); st.add_vertex(m0)
		st.set_normal(n); st.set_color(mid_c); st.add_vertex(m1)
		st.set_normal(n); st.set_color(tip_c); st.add_vertex(tip)
	return st.commit()


func _make_bamboo_stalk_mesh() -> ArrayMesh:
	## 带竹节环箍的 3D 竹竿（高 1.0m，Y 轴缩放后即整竿带节）。
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 6
	var rings := [0.0, 0.24, 0.26, 0.52, 0.54, 0.78, 0.80, 1.0]
	var radii := [0.056, 0.049, 0.058, 0.043, 0.052, 0.036, 0.044, 0.028]
	for ri in rings.size() - 1:
		var y0: float = rings[ri]
		var y1: float = rings[ri + 1]
		var r0: float = radii[ri]
		var r1: float = radii[ri + 1]
		for si in segs:
			var a0 := float(si) * TAU / float(segs)
			var a1 := float(si + 1) * TAU / float(segs)
			var n0 := Vector3(cos(a0), 0.0, sin(a0))
			var n1 := Vector3(cos(a1), 0.0, sin(a1))
			var p00 := n0 * r0 + Vector3(0.0, y0, 0.0)
			var p10 := n1 * r0 + Vector3(0.0, y0, 0.0)
			var p01 := n0 * r1 + Vector3(0.0, y1, 0.0)
			var p11 := n1 * r1 + Vector3(0.0, y1, 0.0)
			st.set_normal(n0); st.add_vertex(p00)
			st.set_normal(n1); st.add_vertex(p10)
			st.set_normal(n1); st.add_vertex(p11)
			st.set_normal(n0); st.add_vertex(p00)
			st.set_normal(n1); st.add_vertex(p11)
			st.set_normal(n0); st.add_vertex(p01)
	return st.commit()


func _make_canopy_mesh() -> ArrayMesh:
	## 有机棱面树冠/灌木团块（顶色略亮、底面略深）。
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sp := SphereMesh.new()
	sp.radius = 0.5
	sp.height = 0.82
	sp.radial_segments = 8
	sp.rings = 4
	var arrays := sp.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for t in range(0, idx.size(), 3):
		var a := verts[idx[t]]
		var b := verts[idx[t + 1]]
		var c := verts[idx[t + 2]]
		var fn := (b - a).cross(c - a).normalized()
		for v: Vector3 in [a, b, c]:
			var w := clampf(v.y + 0.5, 0.0, 1.0)
			st.set_normal(fn)
			st.set_color(Color(lerpf(0.62, 1.05, w), lerpf(0.68, 1.08, w), lerpf(0.56, 0.96, w)))
			st.add_vertex(v)
	return st.commit()

func _make_crop_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 4:
		var ang := float(i) * TAU / 4.0
		var side := Vector3(cos(ang), 0.0, sin(ang)) * 0.1
		var tip := Vector3(sin(ang) * 0.22, 0.9 + 0.18 * float(i % 2), cos(ang) * 0.22)
		st.set_color(Color(0.75, 0.78, 0.60)); st.add_vertex(-side)
		st.set_color(Color(0.75, 0.78, 0.60)); st.add_vertex(side)
		st.set_color(Color(1.0, 1.0, 0.85)); st.add_vertex(tip)
	st.generate_normals()
	return st.commit()

func _make_bamboo_leaf_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 12:
		var ang := float(i) * TAU / 12.0
		var lift := 0.25 + 0.35 * absf(sin(float(i) * 1.9))
		var dir := Vector3(cos(ang), lift, sin(ang)).normalized()
		var side := Vector3(-sin(ang), 0.0, cos(ang)) * 0.13
		var base := Vector3(0.0, -0.06 - 0.04 * float(i % 3), 0.0)
		var tip := base + dir * (0.78 + 0.28 * absf(cos(float(i) * 2.3)))
		tip.y -= 0.22
		var mid := base + dir * 0.42
		st.set_color(Color(0.76, 0.85, 0.70)); st.add_vertex(base - side)
		st.set_color(Color(0.76, 0.85, 0.70)); st.add_vertex(base + side)
		st.set_color(Color(0.92, 0.96, 0.84)); st.add_vertex(mid + side * 0.6)
		st.set_color(Color(0.92, 0.96, 0.84)); st.add_vertex(mid + side * 0.6)
		st.set_color(Color(0.92, 0.96, 0.84)); st.add_vertex(mid - side * 0.6)
		st.set_color(Color(1.0, 1.0, 0.90)); st.add_vertex(tip)
	st.generate_normals()
	return st.commit()

func _make_clump_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 5:
		var ang := float(i) * TAU / 5.0
		var r := 0.18
		var c := Vector3(cos(ang) * r, 0.015, sin(ang) * r)
		var side := Vector3(-sin(ang), 0.0, cos(ang)) * 0.06
		st.set_color(Color(0.70, 0.76, 0.56)); st.add_vertex(c - side)
		st.set_color(Color(0.70, 0.76, 0.56)); st.add_vertex(c + side)
		st.set_color(Color(0.96, 0.98, 0.82)); st.add_vertex(c + Vector3(cos(ang) * 0.05, 0.14, sin(ang) * 0.05))
	st.generate_normals()
	return st.commit()
