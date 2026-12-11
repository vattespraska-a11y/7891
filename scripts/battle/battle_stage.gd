class_name BattleStage
extends Node3D
## 3D 武侠演武舞台：水墨竹影圆台 + 3/4 电影感对峙机位 + 突进出剑、顿帧、镜头震动、
## 3D 剑光/火花/罡气盾/疗愈光柱/蓄力杀气特效。

signal impact_happened(target: String, amount: int, kind: String)

const Sfx := preload("res://scripts/audio/sfx_player.gd")
const PLAYER_PATH := "res://assets/glb/shenyan.glb"
const ENEMY_MODELS := {
	"ch2_thug": "res://assets/glb/yaoxing_dashou.glb",
	"ch3_stair": "res://assets/glb/yaoxing_dashou.glb",
	"ch3_herb_thief": "res://assets/glb/yaoxing_dashou.glb",
	"liheng": "res://assets/glb/liheng.glb",
	"ch2_liheng_spar": "res://assets/glb/liheng.glb",
	"ch2_gesancheng": "res://assets/glb/gesancheng.glb",
	"ch3_chutie": "res://assets/glb/liheng.glb",
}

const PLAYER_HOME := Vector3(-1.02, 0.0, 0.16)
const ENEMY_HOME := Vector3(1.02, 0.0, 0.16)
const DEFAULT_CAM_POS := Vector3(1.85, 1.50, 3.05)
const DEFAULT_CAM_LOOK := Vector3(0.0, 0.80, 0.12)

var player_anim: CharacterAnim
var enemy_anim: CharacterAnim
var _player_model: Node3D
var _enemy_model: Node3D
var _cam: Camera3D
var _vfx_root: Node3D
var _charge_ring: MeshInstance3D
var _guard_ring: MeshInstance3D

var _cam_base_pos := DEFAULT_CAM_POS
var _cam_base_look := DEFAULT_CAM_LOOK
var _cam_base_fov := 44.0
var _cam_zoom := 0.0
var _shake_amp := 0.0
var _shake_t := 0.0
var _t := 0.0

func _ready() -> void:
	_build_set()

func _process(delta: float) -> void:
	_t += delta
	if _cam != null:
		var sway := Vector3(sin(_t * 0.55) * 0.04, sin(_t * 0.8) * 0.018, 0.0)
		var shake := Vector3.ZERO
		if _shake_amp > 0.002:
			_shake_t += delta * 58.0
			shake = Vector3(sin(_shake_t) * _shake_amp, cos(_shake_t * 1.4) * _shake_amp * 0.75, 0.0)
			_shake_amp = maxf(0.0, _shake_amp - delta * 1.65)
		_cam_zoom = lerpf(_cam_zoom, 0.0, clampf(delta * 5.0, 0.0, 1.0))
		_cam.position = _cam_base_pos + sway + shake
		_cam.fov = _cam_base_fov - _cam_zoom
		_cam.look_at(_cam_base_look + shake * 0.35, Vector3.UP)
	if _charge_ring != null and is_instance_valid(_charge_ring):
		_charge_ring.rotation.y += delta * 2.4
		var pulse := 1.0 + sin(_t * 7.5) * 0.10
		_charge_ring.scale = Vector3(pulse, 0.25, pulse)
	if _guard_ring != null and is_instance_valid(_guard_ring):
		_guard_ring.rotation.y -= delta * 2.0

func _build_set() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color("#4a607a")
	sky_mat.sky_horizon_color = Color("#d8c2a0")
	sky_mat.ground_horizon_color = Color("#8f8470")
	sky_mat.ground_bottom_color = Color("#3a443c")
	sky_mat.sky_energy_multiplier = 0.9
	var sky := Sky.new()
	sky.sky_material = sky_mat
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_sky_contribution = 0.5
	e.ambient_light_energy = 0.52
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.tonemap_exposure = 0.92
	e.glow_enabled = true
	e.glow_intensity = 0.32
	e.glow_bloom = 0.08
	e.glow_hdr_threshold = 1.05
	e.fog_enabled = true
	e.fog_mode = Environment.FOG_MODE_DEPTH
	e.fog_depth_begin = 9.0
	e.fog_depth_end = 26.0
	e.fog_light_color = Color("#c8c6ba")
	e.fog_density = 0.42
	env.environment = e
	add_child(env)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color("#ffe0b2")
	sun.light_energy = 1.32
	sun.rotation_degrees = Vector3(-42.0, 32.0, 0.0)
	sun.shadow_enabled = false
	add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.light_color = Color("#86aed4")
	fill.light_energy = 0.45
	fill.rotation_degrees = Vector3(-22.0, -52.0, 0.0)
	add_child(fill)

	# 外围草地使用程序化地形着色器（无扁平纯色）
	var outer := MeshInstance3D.new()
	var outer_plane := PlaneMesh.new()
	outer_plane.size = Vector2(36.0, 36.0)
	outer.mesh = outer_plane
	var outer_mat := ShaderMaterial.new()
	outer_mat.shader = preload("res://shaders/wuxia_terrain.gdshader")
	outer.material_override = outer_mat
	outer.position = Vector3(0.0, -0.05, 0.0)
	add_child(outer)

	# 八角双层青石演武台：优先加载 Blender 5.3.0 重制八角莲柱武台，保留程序化几何体兜底
	var arena_loaded := false
	var arena_path := "res://assets/models/buildings/wuxia_battle_arena.glb"
	if ResourceLoader.exists(arena_path):
		var ap := load(arena_path) as PackedScene
		if ap != null:
			var arena := ap.instantiate() as Node3D
			if arena != null:
				arena.name = "BattleArenaGLB"
				arena.position = Vector3(0.0, 0.0, 0.10)
				add_child(arena)
				arena_loaded = true
	if not arena_loaded:
		var ring_base := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 2.95
		cyl.bottom_radius = 3.25
		cyl.height = 0.12
		cyl.radial_segments = 8
		ring_base.mesh = cyl
		var stone_mat := StandardMaterial3D.new()
		stone_mat.albedo_color = Color("#a8a296")
		stone_mat.roughness = 0.88
		stone_mat.uv1_scale = Vector3(2.4, 2.4, 1.0)
		if ResourceLoader.exists("res://assets/textures/pbr/castle_wall_slates_diff.jpg"):
			stone_mat.albedo_texture = load("res://assets/textures/pbr/castle_wall_slates_diff.jpg") as Texture2D
		if ResourceLoader.exists("res://assets/textures/pbr/castle_wall_slates_nor_gl.png"):
			stone_mat.normal_enabled = true
			stone_mat.normal_texture = load("res://assets/textures/pbr/castle_wall_slates_nor_gl.png") as Texture2D
			stone_mat.normal_scale = 0.9
		if ResourceLoader.exists("res://assets/textures/pbr/castle_wall_slates_rough.jpg"):
			stone_mat.roughness_texture = load("res://assets/textures/pbr/castle_wall_slates_rough.jpg") as Texture2D
			stone_mat.roughness = 1.0
		ring_base.material_override = stone_mat
		ring_base.position = Vector3(0.0, -0.04, 0.10)
		add_child(ring_base)

		var rim := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 2.42
		torus.outer_radius = 2.54
		torus.rings = 32
		torus.ring_segments = 6
		rim.mesh = torus
		var rim_mat := StandardMaterial3D.new()
		rim_mat.albedo_color = Color("#8f784d")
		rim_mat.roughness = 0.52
		rim_mat.metallic = 0.45
		rim.material_override = rim_mat
		rim.position = Vector3(0.0, 0.022, 0.10)
		rim.scale = Vector3(1.0, 0.25, 1.0)
		add_child(rim)
		_build_arena_balustrade(stone_mat)

	# 真 3D 山峰远景 + 石灯 + 摇曳竹林
	_build_arena_backdrop()
	_build_arena_lanterns()
	_build_arena_bamboo()

	_vfx_root = Node3D.new()
	_vfx_root.name = "BattleVfx"
	add_child(_vfx_root)

	_cam = Camera3D.new()
	_cam.name = "BattleCam"
	_cam.fov = _cam_base_fov
	_cam.position = _cam_base_pos
	add_child(_cam)
	_cam.look_at(_cam_base_look, Vector3.UP)
	_cam.current = true

func _build_arena_bamboo() -> void:
	var bam_path := "res://assets/models/nature/wuxia_bamboo_clump.glb"
	var bam_scale := 0.72
	if not ResourceLoader.exists(bam_path):
		bam_path = "res://assets/models/nature/Bamboo_3.glb"
		bam_scale = 1.0
	if ResourceLoader.exists(bam_path):
		var bs := load(bam_path) as PackedScene
		if bs != null:
			var spots := [
				[Vector3(-4.6, -0.05, -2.8), 1.35, 18.0],
				[Vector3(-3.4, -0.05, -4.0), 1.55, 65.0],
				[Vector3(-1.4, -0.05, -4.9), 1.45, 120.0],
				[Vector3(1.2, -0.05, -4.8), 1.50, 210.0],
				[Vector3(3.3, -0.05, -3.7), 1.40, 290.0],
				[Vector3(4.5, -0.05, -2.5), 1.30, 35.0],
			]
			for sp: Array in spots:
				var inst := bs.instantiate() as Node3D
				if inst != null:
					inst.position = sp[0]
					inst.scale = Vector3.ONE * (float(sp[1]) * bam_scale)
					inst.rotation_degrees = Vector3(0.0, float(sp[2]), 0.0)
					add_child(inst)
			return
	var stalk_mesh := CylinderMesh.new()
	stalk_mesh.top_radius = 0.045
	stalk_mesh.bottom_radius = 0.075
	stalk_mesh.height = 5.4
	stalk_mesh.radial_segments = 6
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = stalk_mesh
	var positions := [
		Vector3(-4.2, 2.6, -2.6), Vector3(-3.6, 2.7, -3.4), Vector3(-2.5, 2.5, -4.1),
		Vector3(-1.3, 2.8, -4.5), Vector3(-0.2, 2.6, -4.8), Vector3(1.1, 2.7, -4.4),
		Vector3(2.3, 2.5, -3.9), Vector3(3.4, 2.7, -3.2), Vector3(4.3, 2.6, -2.2),
		Vector3(-4.8, 2.5, -0.6), Vector3(4.6, 2.6, -0.5), Vector3(-3.1, 2.6, -2.2),
	]
	mm.instance_count = positions.size()
	for i in positions.size():
		var tilt := deg_to_rad(float((i % 3) - 1) * 3.2)
		var b := Basis.from_euler(Vector3(0.0, float(i) * 0.7, tilt))
		mm.set_instance_transform(i, Transform3D(b, positions[i]))
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "ArenaBamboo"
	mmi.multimesh = mm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color("#465d49")
	mat.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	mat.roughness = 1.0
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func _build_arena_backdrop() -> void:
	## 真实 3D 远山连峰围绕演武崖台（替换 2D 图片画屏）。
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var nx := 12
	var nz := 8
	var grid: Array = []
	for iz in nz + 1:
		var row: Array[Vector3] = []
		var fz := float(iz) / float(nz) - 0.5
		for ix in nx + 1:
			var fx := float(ix) / float(nx) - 0.5
			var rad := clampf(1.0 - sqrt(fx * fx * 3.2 + fz * fz * 3.6), 0.0, 1.0)
			var y := maxf(0.0, pow(rad, 1.25) * (0.9 + 0.35 * sin(fx * 8.0 + fz * 5.0)))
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
	var m_mesh := st.commit()
	var m_mat := ShaderMaterial.new()
	m_mat.shader = preload("res://shaders/far_mountain.gdshader")
	m_mat.set_shader_parameter("max_y", 7.5)
	for spec: Array in [
		[Vector3(-7.5, -0.5, -9.8), Vector3(11.0, 6.2, 8.5), 22.0],
		[Vector3(-1.2, -0.5, -12.4), Vector3(13.5, 7.6, 9.2), -14.0],
		[Vector3(6.4, -0.5, -10.2), Vector3(10.5, 5.4, 8.0), 38.0],
	]:
		var peak := MeshInstance3D.new()
		peak.mesh = m_mesh
		peak.material_override = m_mat
		peak.position = spec[0]
		peak.scale = spec[1]
		peak.rotation_degrees = Vector3(0.0, float(spec[2]), 0.0)
		peak.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(peak)
	# 远景写实驿亭古阁与松石环伺演武崖台
	var tower_path := "res://assets/models/buildings/wuxia_waystation.glb"
	if ResourceLoader.exists(tower_path):
		var ts := load(tower_path) as PackedScene
		if ts != null:
			var t := ts.instantiate() as Node3D
			t.position = Vector3(-5.8, -0.1, -8.4)
			t.scale = Vector3.ONE * 1.15
			t.rotation_degrees = Vector3(0.0, 26.0, 0.0)
			add_child(t)
	for pspec: Array in [
		["res://assets/models/nature/PineTree_1.glb", Vector3(-4.2, -0.05, -2.4), Vector3.ONE * 1.45, 25.0],
		["res://assets/models/nature/PineTree_3.glb", Vector3(4.1, -0.05, -2.1), Vector3.ONE * 1.35, -35.0],
		["res://assets/models/nature/Rock_Moss_1.glb", Vector3(-3.3, -0.05, 0.6), Vector3.ONE * 1.1, 10.0],
		["res://assets/models/nature/Rock_Moss_3.glb", Vector3(3.4, -0.05, 0.4), Vector3.ONE * 1.1, -40.0],
	]:
		if ResourceLoader.exists(str(pspec[0])):
			var ps := load(str(pspec[0])) as PackedScene
			if ps != null:
				var prop := ps.instantiate() as Node3D
				prop.position = pspec[1]
				prop.scale = pspec[2]
				prop.rotation_degrees = Vector3(0.0, float(pspec[3]), 0.0)
				add_child(prop)


func _build_arena_balustrade(stone_mat: Material) -> void:
	## 演武台后半圈青石望柱护栏
	var count := 7
	for i in count:
		var ang := lerpf(-PI * 0.85, -PI * 0.15, float(i) / float(count - 1))
		var r := 3.02
		var p := Vector3(cos(ang) * r, 0.24, sin(ang) * r + 0.10)
		var post := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.18, 0.56, 0.18)
		post.mesh = box
		post.material_override = stone_mat
		post.position = p
		post.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(post)
		var cap := MeshInstance3D.new()
		var sp := SphereMesh.new()
		sp.radius = 0.11
		sp.height = 0.20
		cap.mesh = sp
		cap.material_override = stone_mat
		cap.position = p + Vector3(0.0, 0.34, 0.0)
		cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(cap)
		if i < count - 1:
			var ang2 := lerpf(-PI * 0.85, -PI * 0.15, float(i + 1) / float(count - 1))
			var p2 := Vector3(cos(ang2) * r, 0.24, sin(ang2) * r + 0.10)
			var mid := (p + p2) * 0.5
			var span := p.distance_to(p2)
			var rail := MeshInstance3D.new()
			var rbox := BoxMesh.new()
			rbox.size = Vector3(span, 0.10, 0.12)
			rail.mesh = rbox
			rail.material_override = stone_mat
			rail.position = mid + Vector3(0.0, 0.16, 0.0)
			rail.look_at_from_position(rail.position, p2 + Vector3(0.0, 0.16, 0.0), Vector3.UP)
			rail.rotate_object_local(Vector3.UP, PI * 0.5)
			rail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(rail)


func _build_arena_lanterns() -> void:
	var stone_mat := StandardMaterial3D.new()
	stone_mat.albedo_color = Color("#989288")
	stone_mat.roughness = 0.90
	if ResourceLoader.exists("res://assets/textures/pbr/castle_wall_slates_diff.jpg"):
		stone_mat.albedo_texture = load("res://assets/textures/pbr/castle_wall_slates_diff.jpg") as Texture2D
	if ResourceLoader.exists("res://assets/textures/pbr/castle_wall_slates_nor_gl.png"):
		stone_mat.normal_enabled = true
		stone_mat.normal_texture = load("res://assets/textures/pbr/castle_wall_slates_nor_gl.png") as Texture2D
	var glow_mat := StandardMaterial3D.new()
	glow_mat.albedo_color = Color("#dfc290")
	glow_mat.emission_enabled = true
	glow_mat.emission = Color("#ffbe6e")
	glow_mat.emission_energy_multiplier = 1.25
	glow_mat.roughness = 0.72
	for i in 2:
		var sx := -2.75 if i == 0 else 2.75
		var post := Node3D.new()
		post.name = "ArenaLantern_%d" % i
		post.position = Vector3(sx, 0.0, -0.95)
		add_child(post)
		var base := MeshInstance3D.new()
		var base_box := BoxMesh.new()
		base_box.size = Vector3(0.38, 0.24, 0.38)
		base.mesh = base_box
		base.material_override = stone_mat
		base.position = Vector3(0.0, 0.12, 0.0)
		base.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		post.add_child(base)
		var shaft := MeshInstance3D.new()
		var shaft_cyl := CylinderMesh.new()
		shaft_cyl.top_radius = 0.10
		shaft_cyl.bottom_radius = 0.13
		shaft_cyl.height = 0.95
		shaft_cyl.radial_segments = 8
		shaft.mesh = shaft_cyl
		shaft.material_override = stone_mat
		shaft.position = Vector3(0.0, 0.70, 0.0)
		shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		post.add_child(shaft)
		var core := MeshInstance3D.new()
		var core_box := BoxMesh.new()
		core_box.size = Vector3(0.22, 0.26, 0.22)
		core.mesh = core_box
		core.material_override = glow_mat
		core.position = Vector3(0.0, 1.30, 0.0)
		core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		post.add_child(core)
		var cap := MeshInstance3D.new()
		var cap_cyl := CylinderMesh.new()
		cap_cyl.top_radius = 0.04
		cap_cyl.bottom_radius = 0.32
		cap_cyl.height = 0.22
		cap_cyl.radial_segments = 4
		cap.mesh = cap_cyl
		cap.material_override = stone_mat
		cap.position = Vector3(0.0, 1.54, 0.0)
		cap.rotation_degrees = Vector3(0.0, 45.0, 0.0)
		cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		post.add_child(cap)
		var light := OmniLight3D.new()
		light.position = Vector3(0.0, 1.32, 0.0)
		light.light_color = Color("#ffab5e")
		light.light_energy = 0.65
		light.omni_range = 4.8
		light.shadow_enabled = false
		post.add_child(light)

func set_side_camera() -> void:
	_cam_base_pos = Vector3(2.18, 1.46, 2.68)
	_cam_base_look = Vector3(0.0, 0.68, 0.15)
	_cam_base_fov = 46.0
	if _cam != null:
		_cam.position = _cam_base_pos
		_cam.fov = _cam_base_fov
		_cam.look_at(_cam_base_look, Vector3.UP)

func _add_blob_shadow(parent: Node3D) -> void:
	var sh := MeshInstance3D.new()
	sh.name = "BlobShadow"
	var quad := QuadMesh.new()
	quad.size = Vector2(1.05, 0.56)
	sh.mesh = quad
	sh.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	sh.position = Vector3(0.0, 0.015, 0.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = BlobShadow.texture()
	mat.albedo_color = Color(0.06, 0.07, 0.09, 0.55)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	sh.material_override = mat
	sh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(sh)

func setup(battle_id: String) -> void:
	_clear_fighters()
	_cam_base_pos = DEFAULT_CAM_POS
	_cam_base_look = DEFAULT_CAM_LOOK
	_cam_base_fov = 44.0
	_player_model = ToonModel.instantiate(PLAYER_PATH, 1.0)
	if _player_model != null:
		_player_model.name = "PlayerFighter"
		_player_model.position = PLAYER_HOME
		_player_model.rotation_degrees = Vector3(0.0, 82.0, 0.0)
		add_child(_player_model)
		_add_blob_shadow(_player_model)
		player_anim = CharacterAnim.new()
		player_anim.attach(self, _player_model)
		player_anim.set_combat(true)
	var enemy_path := str(ENEMY_MODELS.get(battle_id, ""))
	if enemy_path == "":
		enemy_path = "res://assets/glb/yaoxing_dashou.glb"
	var tint := 1.0
	if battle_id == "ch3_chutie":
		tint = 0.78
	_enemy_model = ToonModel.instantiate(enemy_path, tint)
	if _enemy_model != null:
		_enemy_model.name = "EnemyFighter"
		_enemy_model.position = ENEMY_HOME
		_enemy_model.rotation_degrees = Vector3(0.0, -82.0, 0.0)
		add_child(_enemy_model)
		_add_blob_shadow(_enemy_model)
		enemy_anim = CharacterAnim.new()
		enemy_anim.attach(self, _enemy_model)
		enemy_anim.set_combat(true)

func _clear_fighters() -> void:
	if player_anim != null:
		player_anim.set_combat(false)
	if enemy_anim != null:
		enemy_anim.set_combat(false)
	if _player_model != null:
		_player_model.queue_free()
		_player_model = null
	if _enemy_model != null:
		_enemy_model.queue_free()
		_enemy_model = null
	if _vfx_root != null:
		for child: Node in _vfx_root.get_children():
			child.queue_free()
	_charge_ring = null
	_guard_ring = null
	player_anim = null
	enemy_anim = null

func clear_fighters() -> void:
	_clear_fighters()

func has_fighters() -> bool:
	if _player_model != null and is_instance_valid(_player_model):
		return true
	if _enemy_model != null and is_instance_valid(_enemy_model):
		return true
	return get_node_or_null("PlayerFighter") != null or get_node_or_null("EnemyFighter") != null

func set_enemy_charge_aura(active: bool) -> void:
	if active:
		if _charge_ring == null or not is_instance_valid(_charge_ring):
			_charge_ring = _make_ring(ENEMY_HOME + Vector3(0.0, 0.05, 0.0), 0.72, Color(0.95, 0.28, 0.18, 0.85), 2.0)
	elif _charge_ring != null and is_instance_valid(_charge_ring):
		_charge_ring.queue_free()
		_charge_ring = null

func _set_guard_aura(active: bool) -> void:
	if active:
		if _guard_ring == null or not is_instance_valid(_guard_ring):
			_guard_ring = _make_ring(PLAYER_HOME + Vector3(0.0, 0.88, 0.0), 0.65, Color(0.95, 0.82, 0.42, 0.78), 1.8)
			_guard_ring.rotation_degrees = Vector3(72.0, 0.0, 0.0)
	elif _guard_ring != null and is_instance_valid(_guard_ring):
		_guard_ring.queue_free()
		_guard_ring = null

func _make_ring(pos: Vector3, radius: float, color: Color, energy: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = radius * 0.84
	torus.outer_radius = radius
	torus.rings = 24
	torus.ring_segments = 6
	mi.mesh = torus
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = energy
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vfx_root.add_child(mi)
	return mi

func _spawn_slash_arc(center: Vector3, color: Color, big: bool) -> void:
	if _vfx_root == null:
		return
	var arc := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.42 if big else 0.30
	torus.outer_radius = 0.66 if big else 0.44
	torus.rings = 18
	torus.ring_segments = 6
	arc.mesh = torus
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 2.6 if big else 1.8
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	arc.material_override = mat
	arc.position = center
	arc.rotation_degrees = Vector3(28.0 if big else -24.0, 22.0, 52.0)
	arc.scale = Vector3(0.4, 0.14, 0.4)
	arc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vfx_root.add_child(arc)
	var tw := arc.create_tween()
	tw.set_parallel(true)
	tw.tween_property(arc, "scale", Vector3(1.55 if big else 1.15, 0.08, 1.55 if big else 1.15), 0.22).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	tw.tween_property(arc, "rotation_degrees:z", -68.0, 0.22)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.24)
	tw.chain().tween_callback(arc.queue_free)
	# 火花飞溅
	var spark_count := 9 if big else 5
	for i in spark_count:
		var sp := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.05, 0.05, 0.22 if big else 0.14)
		sp.mesh = box
		var smat := mat.duplicate() as StandardMaterial3D
		sp.material_override = smat
		sp.position = center
		var angle := float(i) / float(spark_count) * TAU + 0.3
		var dir := Vector3(cos(angle) * 0.85, sin(angle) * 0.75 + 0.25, sin(angle * 2.0) * 0.45)
		sp.look_at_from_position(center, center + dir, Vector3.UP)
		sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_vfx_root.add_child(sp)
		var stw := sp.create_tween()
		stw.set_parallel(true)
		stw.tween_property(sp, "position", center + dir * (0.95 if big else 0.60), 0.26).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		stw.tween_property(smat, "albedo_color:a", 0.0, 0.26)
		stw.chain().tween_callback(sp.queue_free)

func _spawn_heal_pillar(center: Vector3) -> void:
	if _vfx_root == null:
		return
	var pillar := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.48
	cyl.bottom_radius = 0.56
	cyl.height = 2.1
	cyl.radial_segments = 16
	pillar.mesh = cyl
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.42, 0.92, 0.66, 0.46)
	mat.emission_enabled = true
	mat.emission = Color(0.42, 0.95, 0.68)
	mat.emission_energy_multiplier = 1.6
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	pillar.material_override = mat
	pillar.position = center + Vector3(0.0, 1.0, 0.0)
	pillar.scale = Vector3(0.3, 0.2, 0.3)
	pillar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_vfx_root.add_child(pillar)
	var tw := pillar.create_tween()
	tw.set_parallel(true)
	tw.tween_property(pillar, "scale", Vector3(1.25, 1.05, 1.25), 0.42).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.48)
	tw.chain().tween_callback(pillar.queue_free)

func _flash_model(model: Node3D, color: Color = Color(1.0, 0.96, 0.88), dur: float = 0.14) -> void:
	if model == null or not is_instance_valid(model):
		return
	ToonModel.set_flash(model, 0.9, color)
	var tw := model.create_tween()
	tw.tween_method(func(v: float) -> void: ToonModel.set_flash(model, v, color), 0.9, 0.0, dur)

func _start_tween_pos(node: Node3D, to: Vector3, dur: float) -> Tween:
	if node == null or not is_instance_valid(node):
		return null
	var tw := node.create_tween()
	tw.tween_property(node, "position", to, dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	return tw

func _tween_pos(node: Node3D, to: Vector3, dur: float) -> void:
	var tw := _start_tween_pos(node, to, dur)
	if tw != null:
		await tw.finished

## Play the 3D beats that match one take_turn() result, emitting impact_happened
## at the exact contact frames so HP bars and floating damage numbers feel snappy.
func play_turn(res: Dictionary) -> void:
	var action := str(res.get("action", ""))
	if action in ["attack", "skill", "execute", "ultimate"]:
		var is_big := action != "attack"
		var is_finisher := action == "execute" or action == "ultimate"
		_cam_zoom = 8.0 if is_finisher else (5.5 if is_big else 2.8)
		Sfx.play(self, "execute" if action == "execute" else ("skill" if is_big else "slash"), -4.0)
		if _player_model != null:
			var lunge := PLAYER_HOME.lerp(ENEMY_HOME, 0.62 if is_finisher else 0.54)
			await _tween_pos(_player_model, lunge, 0.13)
		if player_anim != null:
			player_anim.play_oneshot("attack")
		await get_tree().create_timer(0.24).timeout
		var dmg := int(res.get("player_damage", 0))
		if dmg > 0:
			var slash_col := Color(1.0, 0.78, 0.28, 0.98) if action == "execute" else (Color(0.56, 0.95, 1.0, 0.98) if is_big else Color(1.0, 0.90, 0.62, 0.90))
			_spawn_slash_arc(ENEMY_HOME + Vector3(-0.1, 1.02, 0.1), slash_col, is_big)
			if is_finisher:
				_spawn_slash_arc(ENEMY_HOME + Vector3(0.05, 1.18, 0.0), Color(1.0, 0.95, 0.72, 0.95), true)
			_flash_model(_enemy_model, Color(1.0, 0.92, 0.65) if is_finisher else Color(1.0, 0.96, 0.88))
			_shake_amp = 0.22 if is_finisher else (0.13 if is_big else 0.07)
			Sfx.play(self, "hit", -3.5, 0.92 if is_finisher else (1.12 if is_big else 1.0))
			impact_happened.emit("enemy", dmg, action)
		var ult_heal := int(res.get("heal", 0))
		if ult_heal > 0:
			_spawn_heal_pillar(PLAYER_HOME)
			impact_happened.emit("player", ult_heal, "heal")
		if bool(res.get("enemy_broke", false)):
			impact_happened.emit("enemy", 0, "break")
		await get_tree().create_timer(0.20 if is_finisher else 0.18).timeout
		if _player_model != null:
			_start_tween_pos(_player_model, PLAYER_HOME, 0.18)
		if player_anim != null:
			player_anim.reset_idle()
		if bool(res.get("enemy_dead", false)):
			set_enemy_charge_aura(false)
			Sfx.play(self, "victory", -4.0)
			if enemy_anim != null:
				await enemy_anim.play_and_wait("hit")
				await enemy_anim.play_and_wait("down")
			return
		if dmg > 0 and enemy_anim != null:
			await enemy_anim.play_and_wait("hit")
	elif action == "guard":
		_set_guard_aura(true)
		Sfx.play(self, "guard", -7.0, 1.15)
		impact_happened.emit("player", int(res.get("qi_gain", 8)), "guard_stance")
		await get_tree().create_timer(0.24).timeout
	elif action == "potion":
		var heal := int(res.get("heal", 0))
		_spawn_heal_pillar(PLAYER_HOME)
		_flash_model(_player_model, Color(0.48, 0.95, 0.68), 0.25)
		Sfx.play(self, "heal", -4.5)
		impact_happened.emit("player", heal, "heal")
		await get_tree().create_timer(0.36).timeout

	if bool(res.get("enemy_stunned", false)):
		impact_happened.emit("enemy", 0, "stunned")
		await get_tree().create_timer(0.32).timeout
		_set_guard_aura(false)
		return

	var eaction := str(res.get("enemy_action", ""))
	if eaction == "charge":
		set_enemy_charge_aura(true)
		Sfx.play(self, "charge", -5.0)
		_shake_amp = 0.05
		impact_happened.emit("enemy", 0, "charge")
		if enemy_anim != null:
			enemy_anim.play_oneshot("attack")
			await get_tree().create_timer(0.32).timeout
			enemy_anim.reset_idle()
		_set_guard_aura(false)
		return
	if eaction == "attack" or eaction == "heavy":
		var is_heavy := eaction == "heavy"
		if is_heavy:
			set_enemy_charge_aura(false)
			_cam_zoom = 5.0
		if _enemy_model != null:
			var elunge := ENEMY_HOME.lerp(PLAYER_HOME, 0.54)
			await _tween_pos(_enemy_model, elunge, 0.14)
		if enemy_anim != null:
			enemy_anim.play_oneshot("attack")
		await get_tree().create_timer(0.24).timeout
		var edmg := int(res.get("enemy_damage", 0))
		var was_guarded := bool(res.get("guarded", false))
		var was_parried := bool(res.get("parried", false))
		if was_parried:
			_spawn_slash_arc(PLAYER_HOME + Vector3(0.25, 1.05, 0.1), Color(1.0, 0.88, 0.35, 1.0), true)
			_flash_model(_enemy_model, Color(1.0, 0.90, 0.45), 0.22)
			_shake_amp = 0.17
			Sfx.play(self, "parry", -2.5, 1.05)
			impact_happened.emit("enemy", int(res.get("parry_damage", 0)), "parried")
			if edmg > 0:
				impact_happened.emit("player", edmg, "guarded")
		elif edmg > 0:
			var ecol := Color(1.0, 0.86, 0.42, 0.95) if was_guarded else (Color(1.0, 0.34, 0.24, 0.96) if is_heavy else Color(0.98, 0.72, 0.52, 0.90))
			_spawn_slash_arc(PLAYER_HOME + Vector3(0.1, 1.0, 0.1), ecol, is_heavy or was_guarded)
			_flash_model(_player_model, Color(1.0, 0.92, 0.55) if was_guarded else Color(1.0, 0.72, 0.68))
			_shake_amp = 0.08 if was_guarded else (0.18 if is_heavy else 0.09)
			Sfx.play(self, "parry" if was_guarded else ("heavy" if is_heavy else "hurt"), -4.0)
			var kind := "guarded" if was_guarded else ("heavy" if is_heavy else "enemy_attack")
			impact_happened.emit("player", edmg, kind)
		await get_tree().create_timer(0.18).timeout
		if _enemy_model != null:
			_start_tween_pos(_enemy_model, ENEMY_HOME, 0.18)
		if enemy_anim != null:
			enemy_anim.reset_idle()
		_set_guard_aura(false)
		if bool(res.get("player_dead", false)):
			Sfx.play(self, "defeat", -4.0)
			if player_anim != null:
				await player_anim.play_and_wait("hit")
				await player_anim.play_and_wait("down")
			return
		if was_parried and enemy_anim != null:
			await enemy_anim.play_and_wait("hit")
		elif edmg > 0 and player_anim != null:
			await player_anim.play_and_wait("hit")
	else:
		_set_guard_aura(false)

## Capture-only choreography: 出剑、受击、倒地, ~6s.
func play_demo() -> void:
	if player_anim != null:
		player_anim.reset_idle()
	if enemy_anim != null:
		enemy_anim.reset_idle()
	await get_tree().create_timer(0.55).timeout
	if player_anim != null:
		await player_anim.play_and_wait("attack")
	if enemy_anim != null:
		await enemy_anim.play_and_wait("hit")
	await get_tree().create_timer(0.12).timeout
	if enemy_anim != null:
		await enemy_anim.play_and_wait("attack")
	if player_anim != null:
		await player_anim.play_and_wait("hit")
	await get_tree().create_timer(0.12).timeout
	if player_anim != null:
		await player_anim.play_and_wait("attack")
	if enemy_anim != null:
		await enemy_anim.play_and_wait("hit")
		await enemy_anim.play_and_wait("down")
	await get_tree().create_timer(0.8).timeout
