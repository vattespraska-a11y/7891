class_name BuildingFactory
extends RefCounted
## 全真 3D 武侠建筑与景观工厂：
## 村舍 / 牌坊山门 / 旧驿亭 / 清溪废祠 / 石拱桥 / 飞檐石井 / 棱岩巨石 / 雕花石灯。
## 彻底移除 2D PNG 纸片面片，全部采用真实 3D 梁柱、飞檐翘角屋顶、雕花窗格与棱角山石。

var mats: Dictionary = {}
var rng := RandomNumberGenerator.new()
var _rock_meshes: Array[ArrayMesh] = []
static var _glb_cache: Dictionary = {}

static func clear_cache() -> void:
	_glb_cache.clear()

const BUILDINGS_DIR := "res://assets/models/buildings/"
const LANDMARKS_DIR := "res://assets/models/landmarks/"
const NATURE_DIR := "res://assets/models/nature/"

func _init(seed_value: int = 20261121) -> void:
	rng.seed = seed_value
	_make_materials()
	_build_rock_meshes()

# ------------------------------------------------------------------ 材质

const PBR_DIR := "res://assets/textures/pbr/"

static var _cached_earth_tex: ImageTexture = null
static var _glb_aabb_cache: Dictionary = {}
static var _glb_mesh_cache: Dictionary = {}

func _make_materials() -> void:
	mats["roof"] = _pbr_mat("grey_roof_tiles", Color("#6a6c70"), 0.86, 1.0, Vector2(0.7, 0.7), "roof", Color("#3b3735"))
	mats["roof_edge"] = _plain(Color("#2a2725"), 0.86)
	mats["wood"] = _pbr_mat("dark_planks", Color("#9a8068"), 0.78, 0.9, Vector2(1.0, 1.0), "wood", Color("#604332"))
	mats["wood_dark"] = _pbr_mat("dark_planks", Color("#6e5c4c"), 0.82, 0.95, Vector2(1.0, 1.0), "wood", Color("#382820"))
	mats["wood_red"] = _pbr_mat("dark_planks", Color("#7d2c25"), 0.74, 0.85, Vector2(1.0, 1.0), "wood", Color("#7c332d"))
	mats["plaster"] = _pbr_mat("beige_wall_002", Color("#d8cebc"), 0.92, 0.7, Vector2(1.2, 1.2), "plaster", Color("#dfd5c2"))
	mats["plaster_old"] = _pbr_mat("beige_wall_002", Color("#afa38e"), 0.95, 0.85, Vector2(1.2, 1.2), "plaster", Color("#b8ab95"))
	mats["stone"] = _pbr_mat("castle_wall_slates", Color("#c2bcb2"), 0.88, 1.0, Vector2(0.75, 0.75), "stone", Color("#8f8679"))
	mats["stone_dark"] = _pbr_mat("brick_moss_001", Color("#9e9a90"), 0.90, 1.0, Vector2(0.85, 0.85), "stone", Color("#5e5850"))
	if _cached_earth_tex == null:
		_cached_earth_tex = _make_tex("plaster", Color("#8f7656"), 32)
	mats["earth"] = _tex_mat(_cached_earth_tex, 0.98)
	mats["gold"] = _plain(Color("#9e834c"), 0.45, 0.65)
	mats["jade"] = _plain(Color("#4c8270"), 0.45, 0.15)
	mats["window"] = _plain(Color("#d8c298"), 0.75)
	mats["window"].emission_enabled = true
	mats["window"].emission = Color("#eccb8e")
	mats["window"].emission_energy_multiplier = 0.45
	mats["lantern"] = _plain(Color("#dfc496"), 0.72)
	mats["lantern"].emission_enabled = true
	mats["lantern"].emission = Color("#ffbf70")
	mats["lantern"].emission_energy_multiplier = 1.15
	mats["cloth_red"] = _plain(Color("#8c3830"), 0.90)
	mats["cloth_red"].cull_mode = BaseMaterial3D.CULL_DISABLED
	mats["cloth_indigo"] = _plain(Color("#3b4f6e"), 0.90)
	mats["cloth_indigo"].cull_mode = BaseMaterial3D.CULL_DISABLED
	mats["moss"] = _plain(Color("#54643a"), 0.95)
	mats["black"] = _plain(Color("#1f1c19"), 0.95)
	var rock_mat := StandardMaterial3D.new()
	rock_mat.vertex_color_use_as_albedo = true
	rock_mat.vertex_color_is_srgb = true
	rock_mat.roughness = 0.94
	rock_mat.metallic = 0.02
	mats["rock"] = rock_mat

func _pbr_mat(prefix: String, tint: Color, roughness: float, normal_scale: float,
		uv_scale: Vector2, fallback_kind: String, fallback_col: Color) -> StandardMaterial3D:
	var diff_p := PBR_DIR + prefix + "_diff.jpg"
	if not ResourceLoader.exists(diff_p):
		return _tex_mat(_make_tex(fallback_kind, fallback_col), roughness)
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(diff_p) as Texture2D
	m.albedo_color = tint
	m.roughness = roughness
	m.uv1_scale = Vector3(uv_scale.x, uv_scale.y, 1.0)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.texture_repeat = true
	var nor_p := PBR_DIR + prefix + "_nor_gl.png"
	if ResourceLoader.exists(nor_p):
		m.normal_enabled = true
		m.normal_texture = load(nor_p) as Texture2D
		m.normal_scale = normal_scale
	var rgh_p := PBR_DIR + prefix + "_rough.jpg"
	if ResourceLoader.exists(rgh_p):
		m.roughness_texture = load(rgh_p) as Texture2D
		m.roughness = 1.0
	return m

func _plain(color: Color, roughness: float = 0.9, metallic: float = 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	return m

func _tex_mat(tex: Texture2D, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.roughness = roughness
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	m.texture_repeat = true
	return m

func _hash(x: int, y: int, salt: int) -> float:
	var n := x * 374761 + y * 668265 + salt * 69069 + 1013904223
	n = (n ^ (n >> 13)) * 1274126
	n = n ^ (n >> 16)
	return float((n & 0xffff) ^ ((n >> 16) & 0xffff)) / 65535.0

func _make_tex(kind: String, base: Color, size: int = 128) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in size:
		for x in size:
			var c := base
			var n := _hash(x, y, 77) * 2.0 - 1.0
			match kind:
				"roof":
					var row := y % 16
					if row < 2:
						c = base.darkened(0.36)
					elif row < 5:
						c = base.lightened(0.08)
					var rib := (x + int(row / 3) * 3) % 11
					if rib < 2:
						c = c.darkened(0.18)
					elif rib < 4:
						c = c.lightened(0.06)
					c = c.lightened(n * 0.05)
				"wood":
					var grain := sin(float(x) * 0.55 + sin(float(y) * 0.09) * 2.6) * 0.055
					c = base.lightened(grain + n * 0.045)
					if x % 41 == 0:
						c = c.darkened(0.16)
					if (x + y * 7) % 61 == 0:
						c = c.darkened(0.22)
				"stone":
					var bh := 22
					var row := int(y / bh)
					var bx := (x + (row % 2) * 26) % 48
					if y % bh < 2 or bx < 2:
						c = base.darkened(0.28)
					else:
						c = base.lightened((_hash(row, bx / 8, 31) - 0.5) * 0.14 + n * 0.035)
					if _hash(x / 4, y / 4, 5) > 0.94:
						c = c.lerp(Color("#5e6b3e"), 0.35)
				"plaster":
					c = base.lightened(n * 0.035)
					if y > size * 0.72:
						var streak := _hash(x / 3, y / 12, 19)
						if streak > 0.72:
							c = c.darkened(0.10 + (streak - 0.72) * 0.5)
					if _hash(x / 6, y / 6, 8) > 0.965:
						c = c.darkened(0.16)
				_:
					c = base.lightened(n * 0.03)
			img.set_pixel(x, y, c)
	return ImageTexture.create_from_image(img)

# ------------------------------------------------------------------ primitives

func _box(parent: Node3D, size: Vector3, pos: Vector3, mat_name: String,
		rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mats[mat_name]
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi

func _cyl(parent: Node3D, top: float, bottom: float, height: float, pos: Vector3,
		mat_name: String, segments: int = 10, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = segments
	mesh.rings = 1
	mi.mesh = mesh
	mi.material_override = mats[mat_name]
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi

func _sphere(parent: Node3D, size: Vector3, pos: Vector3, mat_name: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.5
	mesh.height = 1.0
	mesh.radial_segments = 10
	mesh.rings = 5
	mi.mesh = mesh
	mi.material_override = mats[mat_name]
	mi.position = pos
	mi.scale = size
	parent.add_child(mi)
	return mi

func _quad(parent: Node3D, size: Vector2, pos: Vector3, mat_name: String,
		rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := QuadMesh.new()
	mesh.size = size
	mi.mesh = mesh
	mi.material_override = mats[mat_name]
	mi.position = pos
	mi.rotation_degrees = rot_deg
	parent.add_child(mi)
	return mi

func _collider(parent: Node3D, size: Vector3, pos: Vector3,
		rot_deg: Vector3 = Vector3.ZERO) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = pos
	body.rotation_degrees = rot_deg
	var shape := BoxShape3D.new()
	shape.size = size
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	parent.add_child(body)
	return body

func _label(parent: Node3D, text: String, pos: Vector3, font_size: int, pixel: float,
		color: Color = Color("#e3c17e")) -> Label3D:
	var label := Label3D.new()
	label.text = text
	label.font = UiTheme.body_font()
	label.font_size = font_size
	label.pixel_size = pixel
	label.modulate = color
	label.outline_size = 8
	label.outline_modulate = Color(0, 0, 0, 0.85)
	label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	label.position = pos
	parent.add_child(label)
	return label

func spawn_glb(parent: Node3D, res_path: String, pos: Vector3, yaw_deg: float = 0.0,
		target_height: float = 0.0, target_width: float = 0.0, with_collider: bool = false,
		cast_shadows: bool = true) -> Node3D:
	if not ResourceLoader.exists(res_path):
		return null
	if not _glb_cache.has(res_path):
		_glb_cache[res_path] = load(res_path)
	var packed := _glb_cache[res_path] as PackedScene
	if packed == null:
		return null
	var root := Node3D.new()
	root.name = res_path.get_file().get_basename()
	root.position = pos
	root.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	parent.add_child(root)
	var inst := packed.instantiate() as Node3D
	if inst == null:
		return root
	root.add_child(inst)
	# 按资源路径缓存局部包围盒，避免每个重复道具都重新遍历全树算 AABB
	var has_cached := _glb_aabb_cache.has(res_path)
	var box := AABB()
	var has_box := false
	if has_cached:
		var cached: Variant = _glb_aabb_cache[res_path]
		if typeof(cached) == TYPE_AABB:
			box = cached as AABB
			has_box = true
	if not has_cached or not cast_shadows:
		for node: Node in inst.find_children("*", "MeshInstance3D", true, false):
			var mi := node as MeshInstance3D
			if mi.mesh == null:
				continue
			mi.cast_shadow = (GeometryInstance3D.SHADOW_CASTING_SETTING_ON
				if cast_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
			if not has_cached:
				for s in mi.mesh.get_surface_count():
					var smat := mi.get_active_material(s)
					if smat is BaseMaterial3D:
						(smat as BaseMaterial3D).texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
				var b := mi.transform * mi.get_aabb()
				if not has_box:
					box = b
					has_box = true
				else:
					box = box.merge(b)
		if not has_cached:
			_glb_aabb_cache[res_path] = box if has_box else null
	var sc := 1.0
	if has_box:
		if target_height > 0.01 and box.size.y > 0.01:
			sc = target_height / box.size.y
		elif target_width > 0.01 and maxf(box.size.x, box.size.z) > 0.01:
			sc = target_width / maxf(box.size.x, box.size.z)
		inst.scale = Vector3.ONE * sc
		var cx := (box.position.x + box.size.x * 0.5) * sc
		var cz := (box.position.z + box.size.z * 0.5) * sc
		inst.position = Vector3(-cx, -box.position.y * sc, -cz)
		if with_collider:
			var col_sz := Vector3(maxf(0.4, box.size.x * sc * 0.86),
				maxf(0.5, box.size.y * sc * 0.90),
				maxf(0.4, box.size.z * sc * 0.86))
			_collider(root, col_sz, Vector3(0.0, col_sz.y * 0.5, 0.0))
	return root

# ------------------------------------------------------------------ 3D 飞檐屋顶 & 窗格

## 真实中式两段曲面歇山/悬山屋顶：上坡陡、下檐舒展起翘，带瓦楞、正脊吻兽与金色角端。
func _roof(parent: Node3D, width: float, depth: float, base_y: float, rise: float,
		overhang: float = 0.85, mat_name: String = "roof") -> void:
	var half_run := depth * 0.5 + overhang
	var total_w := width + overhang * 2.0
	var mid_z := half_run * 0.48
	var mid_y := base_y + rise * 0.34
	# 上坡（较陡）
	var up_run := mid_z
	var up_rise := rise * 0.66
	var up_len := sqrt(up_run * up_run + up_rise * up_rise)
	var up_ang := rad_to_deg(atan2(up_rise, up_run))
	for sz: float in [1.0, -1.0]:
		_box(parent, Vector3(total_w, 0.12, up_len),
			Vector3(0.0, mid_y + up_rise * 0.5, sz * up_run * 0.5),
			mat_name, Vector3(sz * up_ang, 0.0, 0.0))
	# 下檐坡（平缓外舒）
	var lo_run := half_run - mid_z
	var lo_rise := rise * 0.34
	var lo_len := sqrt(lo_run * lo_run + lo_rise * lo_rise) + 0.10
	var lo_ang := rad_to_deg(atan2(lo_rise, lo_run))
	for sz: float in [1.0, -1.0]:
		_box(parent, Vector3(total_w + 0.18, 0.11, lo_len),
			Vector3(0.0, base_y + lo_rise * 0.5, sz * (mid_z + lo_run * 0.5)),
			mat_name, Vector3(sz * lo_ang, 0.0, 0.0))
	# 纵向瓦楞条（几何肋线，阳光下立现层次）
	var rib_count := clampi(int(total_w / 0.85), 4, 12)
	for ri in rib_count:
		var rx := -total_w * 0.45 + (float(ri) / float(maxi(1, rib_count - 1))) * (total_w * 0.90)
		for sz: float in [1.0, -1.0]:
			_box(parent, Vector3(0.07, 0.06, up_len),
				Vector3(rx, mid_y + up_rise * 0.5 + 0.06, sz * up_run * 0.5),
				"roof_edge", Vector3(sz * up_ang, 0.0, 0.0))
	# 正脊 + 檐口压边
	_box(parent, Vector3(total_w + 0.25, 0.22, 0.30),
		Vector3(0.0, base_y + rise + 0.12, 0.0), "roof_edge")
	for sz: float in [-1.0, 1.0]:
		_box(parent, Vector3(total_w + 0.24, 0.14, 0.18),
			Vector3(0.0, base_y + 0.04, sz * half_run), "roof_edge")
	# 山墙封檐板（左右木山花）
	for sx: float in [-1.0, 1.0]:
		_box(parent, Vector3(0.16, rise * 0.72, depth * 0.72),
			Vector3(sx * width * 0.50, base_y + rise * 0.36, 0.0), "wood_dark")
	# 起翘飞檐四角 + 金顶饰
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var corner := Vector3(sx * (width * 0.5 + overhang * 0.94), base_y + 0.18,
				sz * (half_run - 0.10))
			_box(parent, Vector3(0.18, 0.13, 1.15), corner, "roof_edge",
				Vector3(sz * 26.0, sx * sz * -12.0, -sx * 10.0))
			_sphere(parent, Vector3(0.16, 0.16, 0.16),
				corner + Vector3(sx * 0.08, 0.24, sz * 0.50), "gold")
	# 正脊吻兽
	for sx: float in [-1.0, 1.0]:
		_box(parent, Vector3(0.24, 0.46, 0.24),
			Vector3(sx * (width * 0.5 + overhang * 0.95), base_y + rise + 0.32, 0.0),
			"roof_edge", Vector3(0.0, 0.0, sx * 18.0))
		_sphere(parent, Vector3(0.16, 0.18, 0.16),
			Vector3(sx * (width * 0.5 + overhang * 0.98), base_y + rise + 0.56, 0.0), "gold")

func _lattice_window(parent: Node3D, pos: Vector3, size: Vector2, yaw_deg: float = 0.0) -> void:
	var holder := Node3D.new()
	holder.position = pos
	holder.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	parent.add_child(holder)
	_box(holder, Vector3(size.x + 0.14, size.y + 0.14, 0.10), Vector3.ZERO, "wood_dark")
	_box(holder, Vector3(size.x, size.y, 0.06), Vector3(0.0, 0.0, 0.025), "window")
	for x_off: float in [-size.x * 0.25, 0.0, size.x * 0.25]:
		_box(holder, Vector3(0.045, size.y, 0.08), Vector3(x_off, 0.0, 0.03), "wood_dark")
	for y_off: float in [-size.y * 0.22, size.y * 0.22]:
		_box(holder, Vector3(size.x, 0.045, 0.08), Vector3(0.0, y_off, 0.03), "wood_dark")

# ------------------------------------------------------------------ 3D 村舍

func village_house(parent: Node3D, pos: Vector3, yaw_deg: float, w: float, d: float,
		h: float, with_light: bool = false) -> Node3D:
	# 写实真实比例古风民居 / 院落正堂 GLB（含青石台基、砖壁、格窗、飞檐灰瓦与 PBR 法线粗糙贴图）
	var use_hall := w >= 4.6
	var glb_path := BUILDINGS_DIR + ("wuxia_hall.glb" if use_hall else "wuxia_cottage.glb")
	if ResourceLoader.exists(glb_path):
		var root := spawn_glb(parent, glb_path, pos, yaw_deg, 0.0, w + 1.8, true, true)
		if root != null:
			root.name = "House"
			if with_light:
				var light := OmniLight3D.new()
				light.position = Vector3(0.0, 2.2, d * 0.5 + 0.6)
				light.light_color = Color("#ffc27a")
				light.light_energy = 0.72
				light.omni_range = 5.8
				light.shadow_enabled = false
				root.add_child(light)
			return root
	var root := Node3D.new()
	root.name = "House"
	root.position = pos
	root.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	parent.add_child(root)
	var wall_h := maxf(2.5, h)
	var plinth_h := 0.36
	# 青石台基与门前台阶
	_box(root, Vector3(w + 0.9, plinth_h, d + 0.9), Vector3(0.0, plinth_h * 0.5, 0.0), "stone")
	_box(root, Vector3(2.2, 0.18, 0.75), Vector3(0.0, 0.09, d * 0.5 + 0.65), "stone_dark")
	# 主墙体（白灰上墙 + 青石护墙裙）
	_box(root, Vector3(w - 0.16, 0.72, d - 0.16), Vector3(0.0, plinth_h + 0.36, 0.0), "stone_dark")
	_box(root, Vector3(w - 0.20, wall_h - 0.68, d - 0.20),
		Vector3(0.0, plinth_h + 0.72 + (wall_h - 0.68) * 0.5, 0.0), "plaster")
	# 实木大梁与四角柱（外露木构架）
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_cyl(root, 0.14, 0.15, wall_h, Vector3(sx * (w * 0.5 - 0.05), plinth_h + wall_h * 0.5,
				sz * (d * 0.5 - 0.05)), "wood_dark", 10)
	_box(root, Vector3(w + 0.16, 0.22, 0.18), Vector3(0.0, plinth_h + wall_h - 0.08, d * 0.5 - 0.04), "wood_dark")
	_box(root, Vector3(w + 0.16, 0.22, 0.18), Vector3(0.0, plinth_h + wall_h - 0.08, -d * 0.5 + 0.04), "wood_dark")
	for sx: float in [-1.0, 1.0]:
		_box(root, Vector3(0.18, 0.22, d + 0.12), Vector3(sx * (w * 0.5 - 0.04), plinth_h + wall_h - 0.08, 0.0), "wood_dark")
	# 正门双扇朱漆木门 + 门框 + 铜门环
	var door_z := d * 0.5 - 0.02
	_box(root, Vector3(1.56, 2.18, 0.18), Vector3(0.0, plinth_h + 1.09, door_z), "wood_dark")
	for side: float in [-1.0, 1.0]:
		_box(root, Vector3(0.68, 2.02, 0.12), Vector3(side * 0.36, plinth_h + 1.02, door_z + 0.04), "wood_red")
		_sphere(root, Vector3(0.11, 0.11, 0.06), Vector3(side * 0.14, plinth_h + 1.04, door_z + 0.11), "gold")
	# 雕花格窗（正面两侧 + 左右山墙各一扇）
	var win_y := plinth_h + 1.38
	for side: float in [-1.0, 1.0]:
		if w >= 4.0:
			_lattice_window(root, Vector3(side * (w * 0.32), win_y, door_z), Vector2(0.95, 1.05), 0.0)
		_lattice_window(root, Vector3(side * (w * 0.5 - 0.05), win_y, 0.0), Vector2(1.05, 1.05), 90.0 * side)
	# 飞檐双坡瓦顶
	var roof_rise := 1.25 + (d - 3.6) * 0.18
	_roof(root, w, d, plinth_h + wall_h, roof_rise, 0.85, "roof")
	# 檐下红灯笼
	for side: float in [-1.0, 1.0]:
		var lx := side * 1.15
		_box(root, Vector3(0.06, 0.26, 0.06), Vector3(lx, plinth_h + 2.38, door_z + 0.52), "wood_dark")
		_sphere(root, Vector3(0.28, 0.38, 0.28), Vector3(lx, plinth_h + 2.08, door_z + 0.52), "lantern")
		_cyl(root, 0.12, 0.12, 0.05, Vector3(lx, plinth_h + 2.27, door_z + 0.52), "gold", 8)
		_cyl(root, 0.10, 0.10, 0.04, Vector3(lx, plinth_h + 1.89, door_z + 0.52), "gold", 8)
	if with_light:
		var light := OmniLight3D.new()
		light.position = Vector3(0.0, plinth_h + 2.15, door_z + 0.95)
		light.light_color = Color("#ffc27a")
		light.light_energy = 1.05
		light.omni_range = 6.2
		light.shadow_enabled = false
		root.add_child(light)
	_collider(root, Vector3(w + 0.4, wall_h + 2.0, d + 0.4), Vector3(0.0, (wall_h + 2.0) * 0.5, 0.0))
	return root

# ------------------------------------------------------------------ 门楼 / 山门 / 驿亭

func gate_tower(parent: Node3D, pos: Vector3, yaw_deg: float, plaque_text: String = "山 河") -> Node3D:
	var vgate_glb := BUILDINGS_DIR + "wuxia_village_gate.glb"
	if ResourceLoader.exists(vgate_glb):
		var root := spawn_glb(parent, vgate_glb, pos, yaw_deg, 0.0, 9.4, false, true)
		if root != null:
			root.name = "GateTower"
			for side: float in [-1.0, 1.0]:
				_collider(root, Vector3(2.8, 3.8, 1.8), Vector3(side * 3.4, 1.9, 0.0))
				_cyl(root, 0.08, 0.1, 4.5, Vector3(side * 4.6, 2.25, 1.6), "wood_dark", 8)
				_quad(root, Vector2(0.8, 1.7), Vector3(side * 4.25, 3.3, 1.62), "cloth_indigo",
					Vector3(0.0, side * 8.0, 0.0))
			_label(root, plaque_text, Vector3(0.0, 3.88, 0.28), 58, 0.0062)
			return root
	var root := Node3D.new()
	root.name = "GateTower"
	root.position = pos
	root.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	parent.add_child(root)
	_box(root, Vector3(9.6, 0.36, 4.2), Vector3(0.0, 0.18, 0.0), "stone")
	for i in 3:
		_box(root, Vector3(4.2, 0.18, 1.0), Vector3(0.0, 0.09 + float(i) * 0.18, 2.4 + float(i) * 0.55), "stone_dark")
	for x: float in [-3.3, 3.3]:
		for z: float in [-1.35, 1.35]:
			_cyl(root, 0.24, 0.30, 3.8, Vector3(x, 0.36 + 1.9, z), "wood_red", 12)
			_box(root, Vector3(0.72, 0.22, 0.72), Vector3(x, 0.45, z), "stone_dark")
			_collider(root, Vector3(0.74, 3.9, 0.74), Vector3(x, 2.25, z))
	for z: float in [-1.35, 1.35]:
		_box(root, Vector3(7.4, 0.28, 0.3), Vector3(0.0, 3.6, z), "wood_red")
		_box(root, Vector3(7.0, 0.22, 0.26), Vector3(0.0, 4.08, z), "wood_dark")
		for x: float in [-3.0, -1.0, 1.0, 3.0]:
			_box(root, Vector3(0.72, 0.22, 0.28), Vector3(x, 3.84, z + 0.18), "wood_dark")
			_box(root, Vector3(0.26, 0.44, 0.22), Vector3(x, 3.68, z + 0.18), "wood_dark")
	_box(root, Vector3(4.4, 0.26, 0.3), Vector3(0.0, 3.3, 1.35), "wood_dark")
	_box(root, Vector3(2.1, 0.80, 0.12), Vector3(0.0, 4.05, 1.52), "wood_dark")
	_box(root, Vector3(2.2, 0.08, 0.14), Vector3(0.0, 4.46, 1.52), "gold")
	_box(root, Vector3(2.2, 0.08, 0.14), Vector3(0.0, 3.64, 1.52), "gold")
	_label(root, plaque_text, Vector3(0.0, 4.04, 1.62), 58, 0.0062)
	_roof(root, 8.4, 3.5, 4.32, 1.35, 0.95, "roof")
	_roof(root, 6.2, 2.8, 5.42, 1.05, 0.78, "roof")
	for x: float in [-2.1, 2.1]:
		_sphere(root, Vector3(0.34, 0.48, 0.34), Vector3(x, 2.95, 1.5), "lantern")
		_box(root, Vector3(0.07, 0.34, 0.07), Vector3(x, 3.35, 1.5), "wood_dark")
	for sx: float in [-1.0, 1.0]:
		_cyl(root, 0.08, 0.1, 4.5, Vector3(sx * 4.6, 2.25, 1.6), "wood_dark", 8)
		_quad(root, Vector2(0.8, 1.7), Vector3(sx * 4.25, 3.3, 1.62), "cloth_indigo",
			Vector3(0.0, sx * 8.0, 0.0))
	return root

func mountain_gate(parent: Node3D, pos: Vector3, yaw_deg: float) -> Node3D:
	## 写实 3D 雄关城楼（wuxia_mountain_gate.glb）：砖石堡垒 + 拱券洞门通道 + 飞檐城楼。
	var gate_glb := BUILDINGS_DIR + "wuxia_mountain_gate.glb"
	if ResourceLoader.exists(gate_glb):
		var root := spawn_glb(parent, gate_glb, pos, yaw_deg, 0.0, 13.0, false, true)
		if root != null:
			root.name = "MountainGate"
			for side: float in [-1.0, 1.0]:
				_collider(root, Vector3(4.3, 4.0, 4.2), Vector3(side * 4.25, 2.0, 0.0))
				_cyl(root, 0.09, 0.12, 4.6, Vector3(side * 5.6, 2.3, 2.3), "wood_dark", 8)
				_quad(root, Vector2(0.75, 1.8), Vector3(side * 5.95, 3.35, 2.3), "cloth_indigo",
					Vector3(0.0, side * 12.0, 0.0))
			_box(root, Vector3(2.3, 0.85, 0.14), Vector3(0.0, 5.25, 1.52), "wood_dark")
			_label(root, "山 河", Vector3(0.0, 5.24, 1.62), 60, 0.0072)
			return root
	## 兜底：真 3D 三间四柱冲天飞檐山门牌坊 + 两侧石墙（中门宽阔可穿行）。
	var root := Node3D.new()
	root.name = "MountainGate"
	root.position = pos
	root.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	parent.add_child(root)
	# 青石台基与前后台阶
	_box(root, Vector3(11.4, 0.28, 3.6), Vector3(0.0, 0.14, 0.0), "stone")
	for i in 3:
		_box(root, Vector3(4.6, 0.12, 0.75), Vector3(0.0, 0.06 + float(i) * 0.08, 2.1 - float(i) * 0.35), "stone_dark")
		_box(root, Vector3(4.6, 0.12, 0.75), Vector3(0.0, 0.06 + float(i) * 0.08, -2.1 + float(i) * 0.35), "stone_dark")
	# 四根朱漆大柱（内柱间距 3.8m 供通行，外柱间距 8.8m）
	for x: float in [-4.4, -1.9, 1.9, 4.4]:
		var is_inner := absf(x) < 2.5
		var ph := 4.45 if is_inner else 3.55
		_cyl(root, 0.21, 0.26, ph, Vector3(x, 0.28 + ph * 0.5, 0.0), "wood_red", 12)
		# 抱鼓石柱墩
		_box(root, Vector3(0.68, 0.42, 0.88), Vector3(x, 0.48, 0.0), "stone_dark")
		_cyl(root, 0.28, 0.28, 0.52, Vector3(x, 0.65, 0.40), "stone", 10, Vector3(0.0, 0.0, 90.0))
		_collider(root, Vector3(0.76, ph, 0.92), Vector3(x, 0.28 + ph * 0.5, 0.0))
	# 中门主额枋 + 斗拱 + 金边匾额
	_box(root, Vector3(4.4, 0.34, 0.36), Vector3(0.0, 3.62, 0.0), "wood_red")
	_box(root, Vector3(4.2, 0.26, 0.32), Vector3(0.0, 4.25, 0.0), "wood_dark")
	for dx: float in [-1.2, -0.4, 0.4, 1.2]:
		_box(root, Vector3(0.55, 0.24, 0.56), Vector3(dx, 3.92, 0.0), "wood_dark")
		_box(root, Vector3(0.24, 0.42, 0.42), Vector3(dx, 3.76, 0.0), "gold")
	_box(root, Vector3(2.2, 0.82, 0.16), Vector3(0.0, 3.95, 0.22), "wood_dark")
	_box(root, Vector3(2.3, 0.08, 0.18), Vector3(0.0, 4.38, 0.22), "gold")
	_box(root, Vector3(2.3, 0.08, 0.18), Vector3(0.0, 3.52, 0.22), "gold")
	_label(root, "山 河", Vector3(0.0, 3.94, 0.34), 60, 0.0072)
	# 左右边间横梁
	for side: float in [-1.0, 1.0]:
		_box(root, Vector3(2.7, 0.28, 0.30), Vector3(side * 3.15, 3.18, 0.0), "wood_red")
		_box(root, Vector3(2.5, 0.22, 0.26), Vector3(side * 3.15, 3.60, 0.0), "wood_dark")
		_roof(root, 2.8, 2.0, 3.78, 0.78, 0.55, "roof")
	# 主间重檐飞翘屋顶
	_roof(root, 4.8, 2.4, 4.65, 1.25, 0.72, "roof")
	# 门下朱红灯笼 + 暖光
	for side: float in [-1.0, 1.0]:
		_box(root, Vector3(0.06, 0.32, 0.06), Vector3(side * 1.45, 3.32, 0.26), "wood_dark")
		_sphere(root, Vector3(0.32, 0.46, 0.32), Vector3(side * 1.45, 2.98, 0.26), "lantern")
	# 两侧接壤矮石墙 + 瓦顶
	for side: float in [-1.0, 1.0]:
		var wx := side * 6.45
		_box(root, Vector3(3.4, 1.22, 0.78), Vector3(wx, 0.61, 0.0), "stone")
		_box(root, Vector3(3.55, 0.22, 1.05), Vector3(wx, 1.32, 0.0), "roof_edge")
		_collider(root, Vector3(3.4, 1.5, 0.85), Vector3(wx, 0.75, 0.0))
	# 仪仗迎风长幡
	for side: float in [-1.0, 1.0]:
		_cyl(root, 0.09, 0.12, 4.6, Vector3(side * 5.2, 2.3, 0.55), "wood_dark", 8)
		_quad(root, Vector2(0.75, 1.8), Vector3(side * 5.55, 3.35, 0.55), "cloth_indigo",
			Vector3(0.0, side * 12.0, 0.0))
	return root

func waystation(parent: Node3D, pos: Vector3, yaw_deg: float = 0.0) -> Node3D:
	## 写实重檐古驿亭（wuxia_waystation.glb）+ 石桌靠栏 + 牌匾暖光。
	var glb_path := BUILDINGS_DIR + "wuxia_waystation.glb"
	if ResourceLoader.exists(glb_path):
		var root := spawn_glb(parent, glb_path, pos, yaw_deg, 5.6, 0.0, false, true)
		if root != null:
			root.name = "Waystation"
			for sx: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					_collider(root, Vector3(0.42, 3.0, 0.42), Vector3(sx * 1.72, 1.5, sz * 1.72))
			_collider(root, Vector3(1.5, 1.2, 1.2), Vector3(0.0, 0.6, 0.0))
			_label(root, "旧 驿 亭", Vector3(0.0, 3.08, 1.98), 46, 0.0056)
			var light := OmniLight3D.new()
			light.position = Vector3(0.0, 2.4, 0.6)
			light.light_color = Color("#ffc27a")
			light.light_energy = 0.78
			light.omni_range = 5.8
			light.shadow_enabled = false
			root.add_child(light)
			return root
	## 兜底：真 3D 四柱重檐古驿亭。
	var root := Node3D.new()
	root.name = "Waystation"
	root.position = pos
	root.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	parent.add_child(root)
	# 青石高台与南侧踏步
	_box(root, Vector3(4.8, 0.34, 4.8), Vector3(0.0, 0.17, 0.0), "stone")
	_box(root, Vector3(2.0, 0.17, 0.75), Vector3(0.0, 0.085, 2.7), "stone_dark")
	# 四根红漆木柱
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			_box(root, Vector3(0.42, 0.16, 0.42), Vector3(sx * 1.75, 0.42, sz * 1.75), "stone_dark")
			_cyl(root, 0.13, 0.15, 2.8, Vector3(sx * 1.75, 1.82, sz * 1.75), "wood_red", 10)
			_collider(root, Vector3(0.38, 2.8, 0.38), Vector3(sx * 1.75, 1.7, sz * 1.75))
	# 三面美人靠护栏坐凳（南侧留出入口）
	_box(root, Vector3(3.6, 0.16, 0.48), Vector3(0.0, 0.76, -1.75), "wood")
	_box(root, Vector3(3.6, 0.45, 0.10), Vector3(0.0, 1.08, -1.94), "wood_dark")
	for sx: float in [-1.0, 1.0]:
		_box(root, Vector3(0.48, 0.16, 3.3), Vector3(sx * 1.75, 0.76, 0.0), "wood")
		_box(root, Vector3(0.10, 0.45, 3.3), Vector3(sx * 1.94, 1.08, 0.0), "wood_dark")
	# 亭心石桌与石墩
	_cyl(root, 0.18, 0.22, 0.65, Vector3(0.0, 0.66, 0.0), "stone_dark", 10)
	_cyl(root, 0.62, 0.60, 0.12, Vector3(0.0, 1.02, 0.0), "stone", 12)
	for sx: float in [-0.82, 0.82]:
		_cyl(root, 0.22, 0.24, 0.42, Vector3(sx, 0.55, 0.15), "stone_dark", 10)
	_collider(root, Vector3(1.5, 1.2, 1.2), Vector3(0.0, 0.6, 0.0))
	# 梁枋与「旧驿亭」匾
	for sz: float in [-1.75, 1.75]:
		_box(root, Vector3(4.0, 0.22, 0.22), Vector3(0.0, 3.16, sz), "wood_dark")
	for sx: float in [-1.75, 1.75]:
		_box(root, Vector3(0.22, 0.22, 4.0), Vector3(sx, 3.16, 0.0), "wood_dark")
	_box(root, Vector3(1.7, 0.58, 0.10), Vector3(0.0, 2.95, 1.88), "wood_dark")
	_label(root, "旧 驿 亭", Vector3(0.0, 2.95, 1.96), 46, 0.0056)
	# 重檐攒尖飞翘顶 + 金色宝顶
	_roof(root, 3.9, 3.9, 3.28, 1.05, 0.85, "roof")
	_roof(root, 2.1, 2.1, 4.22, 0.82, 0.45, "roof")
	_sphere(root, Vector3(0.28, 0.42, 0.28), Vector3(0.0, 5.22, 0.0), "gold")
	# 亭心吊灯与暖光
	_box(root, Vector3(0.06, 0.48, 0.06), Vector3(0.0, 2.86, 0.0), "wood_dark")
	_sphere(root, Vector3(0.32, 0.42, 0.32), Vector3(0.0, 2.52, 0.0), "lantern")
	var light := OmniLight3D.new()
	light.position = Vector3(0.0, 2.52, 0.65)
	light.light_color = Color("#ffc27a")
	light.light_energy = 1.0
	light.omni_range = 6.2
	light.shadow_enabled = false
	root.add_child(light)
	return root

# ------------------------------------------------------------------ 3D 废祠 / 石灯 / 棱岩

func ruined_shrine(parent: Node3D, pos: Vector3, yaw_deg: float) -> Node3D:
	var shrine_glb := BUILDINGS_DIR + "wuxia_shrine.glb"
	if ResourceLoader.exists(shrine_glb):
		var root := spawn_glb(parent, shrine_glb, pos, yaw_deg, 0.0, 10.4, false, true)
		if root != null:
			root.name = "RuinedShrine"
			_collider(root, Vector3(8.6, 2.5, 0.55), Vector3(0.0, 1.25, -4.4))
			_collider(root, Vector3(0.55, 2.2, 5.2), Vector3(-4.7, 1.1, -2.0))
			_collider(root, Vector3(0.55, 1.5, 3.8), Vector3(4.7, 0.75, -0.9))
			_collider(root, Vector3(2.6, 2.2, 1.6), Vector3(0.0, 1.1, -2.4))
			var shrine_light := OmniLight3D.new()
			shrine_light.position = Vector3(0.0, 1.45, -0.9)
			shrine_light.light_color = Color("#ffaa5c")
			shrine_light.light_energy = 0.75
			shrine_light.omni_range = 6.2
			shrine_light.shadow_enabled = false
			root.add_child(shrine_light)
			return root
	var root := Node3D.new()
	root.name = "RuinedShrine"
	root.position = pos
	root.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	parent.add_child(root)
	_box(root, Vector3(11.0, 0.3, 11.0), Vector3(0.0, 0.15, 0.0), "stone_dark")
	_box(root, Vector3(8.2, 2.6, 0.35), Vector3(0.0, 1.3, -5.0), "plaster_old")
	_collider(root, Vector3(8.2, 2.6, 0.35), Vector3(0.0, 1.3, -5.0))
	_box(root, Vector3(0.35, 2.2, 4.6), Vector3(-5.2, 1.1, -3.0), "plaster_old")
	_collider(root, Vector3(0.35, 2.2, 4.6), Vector3(-5.2, 1.1, -3.0))
	_box(root, Vector3(0.35, 1.3, 3.0), Vector3(5.2, 0.65, -1.6), "plaster_old")
	_box(root, Vector3(3.0, 1.9, 0.35), Vector3(3.4, 0.95, 5.0), "plaster_old")
	_box(root, Vector3(2.2, 0.7, 0.35), Vector3(-3.2, 0.35, 5.0), "plaster_old")
	_roof(root, 7.2, 3.4, 2.65, 1.25, 0.75, "roof")
	for x: float in [-3.6, 3.6]:
		_cyl(root, 0.2, 0.24, 3.0, Vector3(x, 1.5, 2.4), "wood_dark", 10)
		_collider(root, Vector3(0.5, 3.0, 0.5), Vector3(x, 1.5, 2.4))
	_box(root, Vector3(7.8, 0.22, 0.22), Vector3(0.0, 3.0, 2.4), "wood_dark")
	# 无头神像 + 供桌 + 青铜香炉
	_box(root, Vector3(2.4, 0.55, 1.5), Vector3(0.0, 0.5, -2.8), "stone_dark")
	_box(root, Vector3(1.1, 1.5, 0.8), Vector3(0.0, 1.45, -3.2), "stone")
	_sphere(root, Vector3(0.95, 0.8, 0.7), Vector3(0.0, 2.15, -3.2), "stone")
	_box(root, Vector3(1.5, 0.16, 0.9), Vector3(0.0, 0.78, -2.0), "wood_dark")
	_collider(root, Vector3(2.4, 2.4, 1.6), Vector3(0.0, 1.2, -3.0))
	_box(root, Vector3(0.4, 0.08, 0.3), Vector3(0.7, 0.7, -2.0), "black")
	_box(root, Vector3(0.68, 0.34, 0.68), Vector3(0.0, 0.47, -1.25), "stone_dark")
	_cyl(root, 0.28, 0.22, 0.36, Vector3(0.0, 0.82, -1.25), "stone_dark", 10)
	_cyl(root, 0.31, 0.31, 0.05, Vector3(0.0, 1.00, -1.25), "gold", 10)
	_sphere(root, Vector3(0.32, 0.14, 0.32), Vector3(0.0, 1.02, -1.25), "lantern")
	var shrine_light := OmniLight3D.new()
	shrine_light.position = Vector3(0.0, 1.45, -1.25)
	shrine_light.light_color = Color("#ffaa5c")
	shrine_light.light_energy = 0.85
	shrine_light.omni_range = 6.5
	shrine_light.shadow_enabled = false
	root.add_child(shrine_light)
	for sx: float in [-1.0, 1.0]:
		_quad(root, Vector2(0.7, 1.8), Vector3(sx * 2.9, 2.0, 2.4), "cloth_red",
			Vector3(0.0, sx * 10.0, 0.0))
	_box(root, Vector3(5.0, 0.2, 0.2), Vector3(-1.2, 0.8, 1.0), "wood_dark", Vector3(0.0, 28.0, 14.0))
	return root

func stone_lantern(parent: Node3D, pos: Vector3, with_light: bool = false) -> Node3D:
	var root := spawn_glb(parent, BUILDINGS_DIR + "wuxia_stone_lantern.glb",
		pos, 0.0, 2.05, 0.0, true, true)
	if root == null:
		root = Node3D.new()
		root.name = "StoneLantern3D"
		root.position = pos
		parent.add_child(root)
	if with_light:
		var light := OmniLight3D.new()
		light.position = Vector3(0.0, 1.50, 0.0)
		light.light_color = Color("#ffc27a")
		light.light_energy = 1.25
		light.omni_range = 6.2
		light.shadow_enabled = false
		root.add_child(light)
	return root

func _build_rock_meshes() -> void:
	## 预生成 3 种棱角分明的 3D 花岗岩块（含顶部苔藓渐变顶点色），彻底告别圆球石块与纸片石。
	for variant in 3:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var sphere := SphereMesh.new()
		sphere.radius = 0.62
		sphere.height = 0.92
		sphere.radial_segments = 10
		sphere.rings = 5
		var arrays := sphere.surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var perturbed := PackedVector3Array()
		perturbed.resize(verts.size())
		var salt := variant * 137 + 19
		for i in verts.size():
			var p := verts[i]
			var qx := int(round(p.x * 20.0))
			var qy := int(round(p.y * 20.0))
			var qz := int(round(p.z * 20.0))
			var n := _hash(qx + salt, qy * 3 + qz, variant + 5)
			var crag := 0.76 + n * 0.48
			if p.y < 0.0:
				p.y *= 0.58
			p = Vector3(p.x * crag * 1.18, p.y * (0.85 + n * 0.25), p.z * crag)
			perturbed[i] = p
		for t in range(0, idx.size(), 3):
			var a := perturbed[idx[t]]
			var b := perturbed[idx[t + 1]]
			var c := perturbed[idx[t + 2]]
			var fn := (b - a).cross(c - a).normalized()
			var up_w := clampf(fn.y * 1.2, 0.0, 1.0)
			for v: Vector3 in [a, b, c]:
				var rock_col := Color("#78736a").lerp(Color("#5c6b42"), up_w * 0.48)
				if v.y < 0.0:
					rock_col = rock_col.darkened(0.22)
				st.set_color(rock_col)
				st.set_normal(fn)
				st.add_vertex(v)
		_rock_meshes.append(st.commit())

func craggy_rock(parent: Node3D, pos: Vector3, scale_val: float = 1.0,
		with_collider: bool = false) -> Node3D:
	## 精雕覆苔山石 GLB（Rock_Moss_1/3/5.glb），任意视角均立体真实。
	var rock_choices := ["Rock_Moss_1.glb", "Rock_Moss_3.glb", "Rock_Moss_5.glb"]
	var glb_path: String = NATURE_DIR + rock_choices[rng.randi() % rock_choices.size()]
	if ResourceLoader.exists(glb_path):
		var root := spawn_glb(parent, glb_path, pos, rng.randf() * 360.0, 0.0, 1.35 * scale_val, with_collider, false)
		if root != null:
			root.name = "CraggyRock3D"
			return root
	var root := Node3D.new()
	root.name = "CraggyRock3D"
	root.position = pos
	root.rotation_degrees = Vector3(rng.randf_range(-6.0, 6.0), rng.randf() * 360.0, rng.randf_range(-6.0, 6.0))
	parent.add_child(root)
	var mi := MeshInstance3D.new()
	mi.mesh = _rock_meshes[rng.randi() % _rock_meshes.size()]
	mi.material_override = mats["rock"]
	var sx := scale_val * rng.randf_range(0.95, 1.28)
	var sy := scale_val * rng.randf_range(0.75, 1.05)
	var sz := scale_val * rng.randf_range(0.90, 1.22)
	mi.scale = Vector3(sx, sy, sz)
	mi.position = Vector3(0.0, sy * 0.26, 0.0)
	root.add_child(mi)
	if with_collider:
		_collider(root, Vector3(sx * 0.95, sy * 0.85, sz * 0.95), Vector3(0.0, sy * 0.35, 0.0))
	return root

func painted_rock(parent: Node3D, pos: Vector3, scale_val: float = 1.0,
		with_collider: bool = false) -> Node3D:
	return craggy_rock(parent, pos, scale_val, with_collider)

# ------------------------------------------------------------------ 井 / 篱笆 / 石阶 / 拱桥 / 稻草人 / 告示牌

func well(parent: Node3D, pos: Vector3) -> Node3D:
	var glb_path := BUILDINGS_DIR + "wuxia_well.glb"
	if ResourceLoader.exists(glb_path):
		var root := spawn_glb(parent, glb_path, pos, 15.0, 2.65, 0.0, true, true)
		if root != null:
			root.name = "Well3D"
			return root
	var root := Node3D.new()
	root.name = "Well3D"
	root.position = pos
	parent.add_child(root)
	_cyl(root, 1.08, 1.15, 0.78, Vector3(0.0, 0.39, 0.0), "stone", 14)
	_cyl(root, 0.82, 0.82, 0.06, Vector3(0.0, 0.74, 0.0), "black", 14)
	for x: float in [-0.88, 0.88]:
		_box(root, Vector3(0.14, 1.85, 0.14), Vector3(x, 1.25, 0.0), "wood_dark")
	_cyl(root, 0.07, 0.07, 1.8, Vector3(0.0, 1.48, 0.0), "wood", 8, Vector3(0.0, 0.0, 90.0))
	_box(root, Vector3(2.05, 0.14, 0.16), Vector3(0.0, 2.08, 0.0), "wood_dark")
	_roof(root, 1.9, 1.35, 2.15, 0.62, 0.38, "roof")
	_collider(root, Vector3(2.25, 1.0, 2.25), Vector3(0.0, 0.5, 0.0))
	return root

## 批量 GLB GPU 实例化（围栏/竹丛/灌木/苔石等重复资产合为单 MultiMesh，大幅降低 DrawCall 与对象数）
func spawn_glb_instanced(parent: Node3D, res_path: String, specs: Array,
		cast_shadows: bool = true, visible_range: float = 55.0) -> MultiMeshInstance3D:
	if specs.is_empty() or not ResourceLoader.exists(res_path):
		return null
	if not _glb_mesh_cache.has(res_path):
		if not _glb_cache.has(res_path):
			_glb_cache[res_path] = load(res_path)
		var packed := _glb_cache[res_path] as PackedScene
		if packed == null:
			_glb_mesh_cache[res_path] = null
		else:
			var inst := packed.instantiate() as Node3D
			var found_mi: MeshInstance3D = null
			if inst != null:
				var mis := inst.find_children("*", "MeshInstance3D", true, false)
				if mis.size() == 1 and (mis[0] as MeshInstance3D).mesh != null:
					found_mi = mis[0] as MeshInstance3D
			if found_mi != null:
				var m := found_mi.mesh
				var local_xf := found_mi.transform
				var box := local_xf * found_mi.get_aabb()
				_glb_mesh_cache[res_path] = {"mesh": m, "local_xf": local_xf, "box": box}
			else:
				_glb_mesh_cache[res_path] = null
			if inst != null:
				inst.free()
	var entry: Variant = _glb_mesh_cache.get(res_path, null)
	if typeof(entry) != TYPE_DICTIONARY:
		# 多子网格 GLB 自动退回逐个 spawn_glb 保证零遗漏
		for sp in specs:
			spawn_glb(parent, res_path, sp["pos"], float(sp.get("yaw", 0.0)),
				float(sp.get("h", 0.0)), float(sp.get("w", 0.0)), false, cast_shadows)
		return null
	var d := entry as Dictionary
	var mesh: Mesh = d["mesh"]
	var local_xf: Transform3D = d["local_xf"]
	var box: AABB = d["box"]
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = specs.size()
	for i in specs.size():
		var sp: Dictionary = specs[i]
		var pos: Vector3 = sp["pos"]
		var yaw_deg: float = float(sp.get("yaw", 0.0))
		var th: float = float(sp.get("h", 0.0))
		var tw: float = float(sp.get("w", 0.0))
		var sc := 1.0
		if th > 0.01 and box.size.y > 0.01:
			sc = th / box.size.y
		elif tw > 0.01 and maxf(box.size.x, box.size.z) > 0.01:
			sc = tw / maxf(box.size.x, box.size.z)
		var cx := (box.position.x + box.size.x * 0.5) * sc
		var cz := (box.position.z + box.size.z * 0.5) * sc
		var inner_xf := Transform3D(Basis.from_scale(Vector3.ONE * sc), Vector3(-cx, -box.position.y * sc, -cz)) * local_xf
		var outer_xf := Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)), pos)
		mm.set_instance_transform(i, outer_xf * inner_xf)
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "MM_" + res_path.get_file().get_basename()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.visibility_range_end = visible_range
	parent.add_child(mmi)
	return mmi

func fence_line(parent: Node3D, from: Vector3, to: Vector3) -> Node3D:
	var root := Node3D.new()
	root.name = "Fence"
	parent.add_child(root)
	var delta := to - from
	var length := Vector2(delta.x, delta.z).length()
	if length < 0.5:
		return root
	var seg_step := 2.4
	var count := maxi(1, int(round(length / seg_step)))
	var dir := Vector2(delta.x, delta.z).normalized()
	var yaw := rad_to_deg(atan2(-dir.y, dir.x))
	var specs: Array = []
	for i in count:
		var t := (float(i) + 0.5) / float(count)
		var p := from.lerp(to, t)
		specs.append({"pos": Vector3(p.x, p.y, p.z), "yaw": yaw, "h": 1.24})
	spawn_glb_instanced(root, BUILDINGS_DIR + "wuxia_fence.glb", specs, true, 52.0)
	_collider(root, Vector3(absf(delta.x) + 0.5, 1.2, absf(delta.z) + 0.5),
		Vector3((from.x + to.x) * 0.5, (from.y + to.y) * 0.5 + 0.6, (from.z + to.z) * 0.5))
	return root

func stone_steps(parent: Node3D, from: Vector3, to: Vector3, width: float = 4.0) -> Node3D:
	var root := Node3D.new()
	root.name = "StoneSteps"
	parent.add_child(root)
	var delta := to - from
	var flat_len := Vector2(delta.x, delta.z).length()
	if flat_len < 0.5:
		return root
	var steps := maxi(2, int(flat_len / 1.1))
	var yaw := rad_to_deg(atan2(delta.x, delta.z))
	for i in steps:
		var t := (float(i) + 0.5) / float(steps)
		var p := from.lerp(to, t)
		_box(root, Vector3(width, 0.16, flat_len / float(steps) + 0.16),
			Vector3(p.x, p.y + 0.08, p.z), "stone" if i % 2 == 0 else "stone_dark",
			Vector3(0.0, yaw, 0.0))
	var length := delta.length()
	var pitch := rad_to_deg(atan2(delta.y, flat_len))
	_collider(root, Vector3(width, 0.35, length),
		Vector3((from.x + to.x) * 0.5, (from.y + to.y) * 0.5, (from.z + to.z) * 0.5),
		Vector3(-pitch, yaw, 0.0))
	return root

func bridge(parent: Node3D, pos: Vector3, yaw_deg: float, span: float = 9.0) -> Node3D:
	## 写实青石拱桥 + 雕花望柱护栏
	var br_glb := BUILDINGS_DIR + "wuxia_bridge.glb"
	if ResourceLoader.exists(br_glb):
		var root := spawn_glb(parent, br_glb, pos, yaw_deg, 0.0, span, false, true)
		if root != null:
			root.name = "StoneArchBridge"
			_collider(root, Vector3(span, 0.45, 2.8), Vector3(0.0, 0.55, 0.0))
			return root
	var root := Node3D.new()
	root.name = "StoneArchBridge"
	root.position = pos
	root.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	parent.add_child(root)
	var segs := 5
	var seg_len := span / float(segs) + 0.12
	for i in segs:
		var t := (float(i) + 0.5) / float(segs) - 0.5
		var arch_y := 0.36 * cos(t * PI)
		var tilt := rad_to_deg(atan2(-0.36 * PI * sin(t * PI) / span, 1.0))
		_box(root, Vector3(seg_len, 0.24, 2.5), Vector3(t * span, 0.26 + arch_y, 0.0), "stone", Vector3(0.0, 0.0, tilt))
		for z: float in [-1.10, 1.10]:
			_box(root, Vector3(seg_len, 0.14, 0.22), Vector3(t * span, 0.72 + arch_y, z), "stone_dark", Vector3(0.0, 0.0, tilt))
	for px: float in [-span * 0.45, -span * 0.22, 0.0, span * 0.22, span * 0.45]:
		var u := px / span
		var ay := 0.36 * cos(u * PI)
		for z: float in [-1.10, 1.10]:
			_box(root, Vector3(0.18, 0.76, 0.18), Vector3(px, 0.62 + ay, z), "stone_dark")
			_sphere(root, Vector3(0.20, 0.20, 0.20), Vector3(px, 1.06 + ay, z), "stone")
	_collider(root, Vector3(span, 0.40, 2.5), Vector3(0.0, 0.32, 0.0))
	return root

func scarecrow(parent: Node3D, pos: Vector3, yaw_deg: float = 0.0) -> Node3D:
	var root := Node3D.new()
	root.position = pos
	root.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	parent.add_child(root)
	_box(root, Vector3(0.12, 1.8, 0.12), Vector3(0.0, 0.9, 0.0), "wood_dark")
	_box(root, Vector3(1.5, 0.1, 0.1), Vector3(0.0, 1.35, 0.0), "wood_dark")
	_box(root, Vector3(0.7, 0.85, 0.18), Vector3(0.0, 1.05, 0.0), "cloth_indigo")
	_sphere(root, Vector3(0.34, 0.36, 0.34), Vector3(0.0, 1.68, 0.0), "earth")
	_cyl(root, 0.04, 0.42, 0.16, Vector3(0.0, 1.92, 0.0), "earth", 12)
	_box(root, Vector3(0.08, 1.0, 0.04), Vector3(0.55, 1.0, 0.12), "wood", Vector3(0.0, 0.0, -28.0))
	_collider(root, Vector3(0.5, 1.8, 0.5), Vector3(0.0, 0.9, 0.0))
	return root

func notice_board(parent: Node3D, pos: Vector3, yaw_deg: float = 0.0) -> Node3D:
	var root := spawn_glb(parent, BUILDINGS_DIR + "wuxia_notice_board.glb",
		pos, yaw_deg, 2.35, 0.0, true, true)
	if root == null:
		root = Node3D.new()
		root.position = pos
		root.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
		parent.add_child(root)
	return root
