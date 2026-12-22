class_name Hd2dMaterials
extends RefCounted
## 统一材质与着色器工厂：确保全场景像素密度一致（32 px/m）、角色双遍卡通+墨线描边一致，
## 并通过静态缓存避免重复创建 ShaderMaterial 造成 DrawCall 与显存膨胀。

const SHADER_TOON := preload("res://shaders/toon_character.gdshader")
const SHADER_OUTLINE := preload("res://shaders/toon_outline.gdshader")
const SHADER_WORLD := preload("res://shaders/hd2d_world_pixel.gdshader")
const SHADER_MODEL := preload("res://shaders/hd2d_model_albedo.gdshader")
const SHADER_WATER := preload("res://shaders/hd2d_water_pixel.gdshader")

## 风格锚点 v1 唯一色板真源（Lab 明度已核验，sRGB，所有 3D 材质/角色/UI 统一引用）
const PAL_TEAL        := Color("#627F76") # 主色 青绿   L*50.8  主角服装 / 己方标识
const PAL_WARM_GREY   := Color("#8F8C75") # 辅色 暖灰   L*57.9  建筑石材 / 次要元素
const PAL_WARM_SAND   := Color("#CFBA92") # 强调 暖沙   L*76.3  高亮 / 主可行走石坪 / 灯笼
const PAL_VERMILION   := Color("#BD6E62") # 危险 朱红   L*54.9  敌方 / 红队 / 警告（提亮版）
const PAL_BG_SLATE    := Color("#3A464A") # 背景 深蓝灰 L*28.8  场景底色 / 冷环境基调
const PAL_INK_SHADOW  := Color("#2C2D29") # 阴影 墨黑   L*18.2  统一暗部 / 描边
const PAL_INDIGO      := Color("#7583A8") # 队色 靛蓝   L*54.9  蓝队（提亮版）
const PAL_PINE_GREEN  := Color("#425A46") # 植被 松绿   L*35.8  仅用于植被，不用于角色
const PAL_BANNER_GOLD := Color("#CDA33C") # 旗帜 黄     L*69.1  任务标记 / 旗帜 / 稀有度

static var _world_cache: Dictionary = {}
static var _model_albedo_cache: Dictionary = {}
static var _matte_cache: Dictionary = {}
static var _toon_cache: Dictionary = {}
static var _outline_cache: Dictionary = {}
static var _water_mat: ShaderMaterial = null
static var _tex_cache: Dictionary = {}
static var _glb_cache: Dictionary = {}
static var _two_sided_shaders: Dictionary = {}

# 双面变体共享原 shader 的完整光照与采样逻辑，不改变单面地形材质。
static func _two_sided(shader: Shader) -> Shader:
	if not _two_sided_shaders.has(shader):
		var variant := Shader.new()
		variant.code = shader.code.replace("cull_back", "cull_disabled")
		_two_sided_shaders[shader] = variant
	return _two_sided_shaders[shader] as Shader

static func load_pixel_tex(tex_name: String) -> Texture2D:
	if _tex_cache.has(tex_name):
		return _tex_cache[tex_name] as Texture2D
	var path := "res://assets/textures_hd2d/%s.png" % tex_name
	var tex := load(path) as Texture2D
	if tex != null:
		_tex_cache[tex_name] = tex
	return tex

static func load_glb_scene(glb_name: String) -> PackedScene:
	if _glb_cache.has(glb_name):
		return _glb_cache[glb_name] as PackedScene
	var path := "res://assets/models_3d/%s.glb" % glb_name
	if not ResourceLoader.exists(path):
		return null
	var scene := load(path) as PackedScene
	if scene != null:
		_glb_cache[glb_name] = scene
	return scene

static func get_outline_material(outline_scale: float = 1.0, ink_color: Color = PAL_INK_SHADOW) -> ShaderMaterial:
	var key := "%0.2f_%s" % [outline_scale, ink_color.to_html(false)]
	if _outline_cache.has(key):
		return _outline_cache[key] as ShaderMaterial
	var mat := ShaderMaterial.new()
	mat.shader = SHADER_OUTLINE
	mat.set_shader_parameter("outline_color", ink_color)
	mat.set_shader_parameter("outline_scale", outline_scale)
	_outline_cache[key] = mat
	return mat

static func make_toon_material(
		albedo: Color,
		outline_scale: float = 1.0,
		spec_strength: float = 0.0,
		rim_strength: float = 0.16,
		shadow_tint: Color = PAL_BG_SLATE
) -> ShaderMaterial:
	var key := "%s_%0.2f_%0.2f_%0.2f" % [albedo.to_html(false), outline_scale, spec_strength, rim_strength]
	if _toon_cache.has(key):
		return _toon_cache[key] as ShaderMaterial
	var mat := ShaderMaterial.new()
	mat.shader = SHADER_TOON
	mat.set_shader_parameter("albedo_color", albedo)
	mat.set_shader_parameter("use_albedo_tex", false)
	mat.set_shader_parameter("shadow_tint", shadow_tint)
	mat.set_shader_parameter("specular_enabled", spec_strength > 0.01)
	mat.set_shader_parameter("specular_strength", spec_strength)
	mat.set_shader_parameter("rim_strength", rim_strength)
	if outline_scale > 0.001:
		mat.next_pass = get_outline_material(outline_scale)
	_toon_cache[key] = mat
	return mat

## 风格锚点 v1 硬边哑光低模面片材质（用于岩石、树木、植被：无贴图、全哑光、金属度 0、粗糙度 0.94）
static func make_faceted_matte_material(albedo: Color, double_sided: bool = false) -> StandardMaterial3D:
	var key := albedo.to_html(false) + ("_ds" if double_sided else "")
	if _matte_cache.has(key):
		return _matte_cache[key] as StandardMaterial3D
	var mat := StandardMaterial3D.new()
	mat.albedo_color = albedo
	mat.roughness = 0.94
	mat.metallic = 0.0
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mat.vertex_color_use_as_albedo = true
	if double_sided:
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_matte_cache[key] = mat
	return mat

static func make_world_material(
		tex_name: String,
		tint: Color = Color.WHITE,
		texels_per_meter: float = 32.0,
		use_world_density: bool = true,
		double_sided: bool = false
) -> ShaderMaterial:
	var key := "%s_%s_%0.1f_%d_%d" % [tex_name, tint.to_html(false), texels_per_meter, int(use_world_density), int(double_sided)]
	if _world_cache.has(key):
		return _world_cache[key] as ShaderMaterial
	var mat := ShaderMaterial.new()
	mat.shader = _two_sided(SHADER_WORLD) if double_sided else SHADER_WORLD
	var tex := load_pixel_tex(tex_name)
	if tex != null:
		mat.set_shader_parameter("albedo_tex", tex)
	mat.set_shader_parameter("tint_color", tint)
	mat.set_shader_parameter("use_world_texel_density", use_world_density)
	mat.set_shader_parameter("texels_per_meter", texels_per_meter)
	mat.set_shader_parameter("texture_size_px", 64.0)
	_world_cache[key] = mat
	return mat

## 模型自带 UV + albedo 贴图（512 px/m 口径）的 HD-2D 材质：
## 与旧 32 px/m 世界空间点阵共用同一场景着色器，但改为按网格 UV 采样，
## 由模型自身的 UV 密度保证像素/纹理密度一致。使用 linear mipmap 过滤。
static func make_model_albedo_material(tex: Texture2D, tint: Color = Color.WHITE, double_sided: bool = false) -> ShaderMaterial:
	if tex == null:
		return make_world_material("tile_white_wall", tint, 32.0, true)
	var key := "model_%d_%s_%d" % [tex.get_instance_id(), tint.to_html(false), int(double_sided)]
	if _model_albedo_cache.has(key):
		return _model_albedo_cache[key] as ShaderMaterial
	var mat := ShaderMaterial.new()
	mat.shader = _two_sided(SHADER_MODEL) if double_sided else SHADER_MODEL
	mat.set_shader_parameter("albedo_tex", tex)
	mat.set_shader_parameter("tint_color", tint)
	mat.set_shader_parameter("uv_scale", Vector2.ONE)
	_model_albedo_cache[key] = mat
	return mat

static func make_water_material() -> ShaderMaterial:
	if _water_mat != null:
		return _water_mat
	_water_mat = ShaderMaterial.new()
	_water_mat.shader = SHADER_WATER
	return _water_mat

## 为导入的 Blender 角色/武器 GLB 统一套用两段式卡通 + 墨线描边材质（保留原面色相并可染色）
static func apply_toon_to_glb(root: Node, tint: Color = Color.WHITE, outline_scale: float = 1.0, spec_strength: float = 0.25) -> void:
	if root == null:
		return
	for child in root.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var surf_cnt := mi.mesh.get_surface_count()
		for i in range(surf_cnt):
			var base_col := tint
			var orig := mi.get_active_material(i)
			if orig is BaseMaterial3D:
				base_col = (orig as BaseMaterial3D).albedo_color * tint
			mi.set_surface_override_material(i, make_toon_material(base_col, outline_scale, spec_strength))

## 为导入的 Blender 建筑/石桥/竹林/石碑 GLB 统一套用 32 px/m HD-2D 点阵材质，
## 解决原小样评审中“岩石/植物/建筑材质不统一、mixels 粗细不一”的问题。
static func apply_hd2d_to_glb(root: Node, default_tex: String = "tile_white_wall", tint: Color = Color.WHITE) -> void:
	if root == null:
		return
	for child in root.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var n_low := mi.name.to_lower()
		var root_low := root.name.to_lower()
		var surf_cnt := mi.mesh.get_surface_count()
		for i in range(surf_cnt):
			var tex_key := default_tex
			var surf_tint := tint
			var two_sided := false
			var orig := mi.get_active_material(i)
			if orig is BaseMaterial3D:
				var base_mat := orig as BaseMaterial3D
				# 保留符文的原始发光颜色、强度、贴图和剔除方式。
				if base_mat.emission_enabled:
					continue
				two_sided = base_mat.cull_mode == BaseMaterial3D.CULL_DISABLED
				var c := base_mat.albedo_color
				var m_low := base_mat.resource_name.to_lower()
				# 按提示词：竹/树/草/岩石是硬边无贴图面片（保留顶点色明暗），不再铺点阵贴图
				var is_plant := "bamboo" in root_low or "bamboo" in n_low or "bamboo" in m_low \
					or "herb" in root_low or "herb" in n_low or "herb" in m_low \
					or "leaf" in n_low or "leaf" in m_low or "foliage" in n_low or "foliage" in m_low
				if is_plant:
					var double_sided := two_sided or "leaf" in root_low or "leaf" in n_low or "leaf" in m_low \
						or "foliage" in n_low or "foliage" in m_low or "herb" in m_low or "herb" in n_low
					mi.set_surface_override_material(i, make_faceted_matte_material(c * tint, double_sided))
					continue
				# 新口径：模型内嵌/引用 albedo 贴图时走 UV 模式，不使用旧的 32 px/m 世界投影
				if base_mat.albedo_texture != null:
					mi.set_surface_override_material(i, make_model_albedo_material(base_mat.albedo_texture, tint, two_sided))
					continue
				if "roof" in n_low or "tile" in m_low or "roof" in m_low or (c.get_luminance() < 0.26 and c.b >= c.r * 0.85):
					tex_key = "tile_dark_roof"
					surf_tint = Color(0.95, 0.96, 1.0) * tint
				elif "leaf" in n_low or "foliage" in n_low or "bamboo" in n_low or (c.g > c.r * 1.15 and c.g > c.b * 1.15):
					tex_key = "tile_foliage_pixel"
					surf_tint = c.lerp(Color.WHITE, 0.35) * tint
				elif "wood" in n_low or "pillar" in n_low or "beam" in n_low or (c.r > c.g * 1.25 and c.r > c.b * 1.3):
					tex_key = "tile_wood_pillar"
					surf_tint = c.lerp(Color.WHITE, 0.45) * tint
				elif "stone" in n_low or "bridge" in n_low or "stele" in n_low or "base" in n_low:
					tex_key = "tile_stone_flag"
					surf_tint = c.lerp(Color.WHITE, 0.40) * tint
				elif c.get_luminance() > 0.68:
					tex_key = "tile_white_wall"
					surf_tint = c.lerp(Color.WHITE, 0.35) * tint
				else:
					surf_tint = c.lerp(Color.WHITE, 0.30) * tint
			mi.set_surface_override_material(i, make_world_material(tex_key, surf_tint, 32.0, true, two_sided))
