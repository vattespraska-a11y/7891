class_name CharacterRig3D
extends Node3D
## 沈砚高清蒙皮骨架。换装槽共享骨骼，位移和碰撞由角色控制器负责。
const SLOT_NAMES: Array[String] = [
	"BodySlot",
	"HairSlot",
	"OutfitSlot",
	"WeaponSlot",
	"AccessorySlot",
]

const DEFAULT_PALETTE := {
	"robe": Color("#32635e"),       # 主色 青绿 L*50.8
	"inner": Color("#DFD6BF"),      # 温润浅暖沙内衬（领口+下摆全周可见）
	"sash": Color("#2C2D29"),       # 阴影色 墨黑腰带与垂带
	"trousers": Color("#343938"),   # 深灰长裤
	"boots": Color("#2C2D29"),      # 薄底墨黑布靴+绑腿
	"skin": Color("#e4c3a4"),       # 温润哑光肤色
	"hair": Color("#2C2D29"),       # 墨黑束发
	"ribbon": Color("#32635e"),     # 青绿发带
	"jade": Color("#88AE9E"),       # 温润玉佩
	"weapon": "sword",              # sword | blade | staff | none
	"outline_scale": 1.0,
}

# 自己始终保持精细模型。远程玩家和 NPC 从合并蒙皮开始，跨越滞回区才重新装配。
const CLOSE_IN := 9.0
const CLOSE_OUT := 11.0
var adaptive := false
var simplified := false
var _distance_limit := 0.0
var _pause_idle := false
var _was_idle := false
static var _dyes := {}
var body_slot: Node3D
var hair_slot: Node3D
var outfit_slot: Node3D
var weapon_slot: Node3D
var accessory_slot: Node3D

static var _tailored := {}
var skeleton: Skeleton3D
var _attachments := {}
var _bones := {}
var _axes := {}
var _sheathed := Transform3D.IDENTITY
var _drawn := false
var _palm: Node3D
var _fingers: Array[MeshInstance3D] = []
var _relaxed: Array[Transform3D] = []
var _sword_pivot: Node3D
var _slash_arc: MeshInstance3D
var _palette: Dictionary = DEFAULT_PALETTE.duplicate(true)
var _walk_phase := 0.0
var _idle_phase := 0.0
var _gait := 0.0
var _dash_weight := 0.0
const CUT_DURATION := 0.44
# Key times, torso (drop, hip yaw, chest yaw), right shoulder, sword pitch/yaw/roll.
const CUT_KEYS := [
	[0.0, Vector3.ZERO, Vector3(-0.07,0,-0.28), Vector3(-1.28,-0.33,0)],
	[0.24, Vector3(0.053,-0.23,-0.43), Vector3(0.79,-0.16,0.11), Vector3(-0.47,-1.07,-0.19)],
	[0.43, Vector3(0.086,0.11,-0.19), Vector3(1.27,0.08,-0.11), Vector3(-1.12,-0.64,-0.09)],
	[0.56, Vector3(0.091,0.22,0.34), Vector3(1.33,0.22,-0.34), Vector3(-1.64,0.31,0.05)],
	[0.71, Vector3(0.069,0.21,0.55), Vector3(0.94,0.36,-0.47), Vector3(-1.98,0.97,0.17)],
	[0.84, Vector3(0.038,0.12,0.19), Vector3(0.49,0.21,-0.29), Vector3(-2.09,0.39,0.08)],
	[1.0, Vector3.ZERO, Vector3(-0.07,0,-0.28), Vector3(-1.78,-0.06,0)]
]

static func _sample_cut(p: float, channel: int) -> Vector3:
	var i := 0
	while i < CUT_KEYS.size()-2 and p > CUT_KEYS[i+1][0]:
		i += 1
	var a: Array = CUT_KEYS[maxi(i-1,0)]
	var b: Array = CUT_KEYS[i]
	var c: Array = CUT_KEYS[i+1]
	var d: Array = CUT_KEYS[mini(i+2,CUT_KEYS.size()-1)]
	var start: Vector3 = b[channel]
	return start.cubic_interpolate_in_time(c[channel],a[channel],d[channel],inverse_lerp(b[0],c[0],p),
		c[0]-b[0],a[0]-b[0],d[0]-b[0])


# Set colours before _ready selects a detail level. Build the rig only once.
func _init(initial_palette: Dictionary = {}) -> void:
	_palette.merge(initial_palette, true)

func _ready() -> void:
	if adaptive:
		simplified = true
		add_to_group("adaptive_characters")
	if body_slot == null:
		build()

func update_detail(distance: float, eligible := true) -> void:
	if not adaptive:
		return
	_pause_idle = distance > 26.0
	var next := distance > CLOSE_IN if simplified else distance >= CLOSE_OUT
	if not eligible:
		next = true
	if next != simplified:
		simplified = next
		build()

func build(palette_override: Dictionary = {}) -> void:
	_palette.merge(palette_override,true)
	_attachments.clear()
	_palm = null
	_fingers.clear()
	_relaxed.clear()
	_bones.clear()
	_axes.clear()
	for child in get_children():
		remove_child(child)
		child.queue_free()
	body_slot = _make_slot("BodySlot")
	hair_slot = _make_slot("HairSlot")
	outfit_slot = _make_slot("OutfitSlot")
	weapon_slot = _make_slot("WeaponSlot")
	accessory_slot = _make_slot("AccessorySlot")
	_was_idle = false
	var asset := Hd2dMaterials.load_glb_scene("crowd" if simplified else "mdl_hero_body_hd_v1")
	if asset == null:
		push_error("缺少沈砚蒙皮模型")
		return
	var model := asset.instantiate()
	body_slot.add_child(model)
	skeleton = model.find_child("Skeleton3D",true,false) as Skeleton3D
	if not skeleton:
		push_error("沈砚模型缺少骨架")
		return
	for i in skeleton.get_bone_count():
		var key := skeleton.get_bone_name(i)
		_bones[key] = i
		var parent := skeleton.get_bone_parent(i)
		_axes[key] = skeleton.get_bone_global_rest(parent).basis.inverse() if parent >= 0 else Basis.IDENTITY
	if simplified:
		var body := model.find_child("CrowdBody",true,false) as MeshInstance3D
		if not body:
			push_error("远景角色缺少 CrowdBody")
			return
		var tint := _to_color(_palette.robe)
		if not _dyes.has(tint):
			var dye := StandardMaterial3D.new()
			dye.albedo_color = tint
			dye.roughness = 0.75
			_dyes[tint] = dye
		for i in body.mesh.get_surface_count():
			if body.mesh.surface_get_material(i).resource_name == "Dye":
				body.set_surface_override_material(i,_dyes[tint])
		_build_weapon_slot(0.0)
		_sheathed = _sword_pivot.transform
		_finish_build()
		return
	# 半身、手和武器单独建模，服装保留 GLB 蒙皮及贴图。
	var scale_factor := float(_palette.outline_scale)
	for node: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
		var part := str(node.name).trim_prefix("char_shenyan_")
		if (not _palette.has("face") and not part.begins_with("accessory_")) or part in ["arm_l","arm_r","head","hair","prop_shanhe_jian"]:
			node.get_parent().remove_child(node)
			node.queue_free()
			continue
		var slot := body_slot
		var tint := Color.WHITE
		match part:
			"accessory_jade", "accessory_pouch":
				slot = accessory_slot
			"ribbon":
				slot = hair_slot
				tint = _to_color(_palette.ribbon)
			"outfit_robe":
				slot = outfit_slot
				node.name = "RobeChest"
				tint = _to_color(_palette.robe)
			_:
				if part.begins_with("outfit_"):
					slot = outfit_slot
		node.reparent(slot,false)
		node.skeleton = node.get_path_to(skeleton)
		var cloth := Hd2dMaterials.make_toon_material(tint,scale_factor*0.23,0.04,0.10)
		if part != "outfit_robe" and part != "ribbon":
			var source := node.mesh.surface_get_material(0) as StandardMaterial3D
			if source and source.albedo_texture:
				cloth = cloth.duplicate() as ShaderMaterial
				cloth.set_shader_parameter("use_albedo_tex",true)
				cloth.set_shader_parameter("albedo_tex",source.albedo_texture)
		node.material_override = cloth
		if part in ["outfit_trousers","outfit_robe","outfit_inner"]:
			node.mesh = _fit_hem(node.mesh,part)
	var chest := _bind_part(outfit_slot,"chest")
	if not _palette.has("face"):
		var suit := Hd2dMaterials.load_glb_scene("travel").instantiate()
		for layer: MeshInstance3D in suit.find_children("*","MeshInstance3D",true,false):
			layer.owner = null
			layer.reparent(outfit_slot,false)
			layer.skeleton = layer.get_path_to(skeleton)
			if layer.name == "RobeChest":
				var dye := layer.mesh.surface_get_material(0).duplicate() as StandardMaterial3D
				dye.albedo_color = _to_color(_palette.robe).darkened(0.24)
				layer.material_override = dye
		suit.free()
	var collar := Hd2dMaterials.make_toon_material(_to_color(_palette.inner),0.12)
	var trim := Hd2dMaterials.make_toon_material(_to_color(_palette.robe).darkened(0.42),0.13)
	var brass := Hd2dMaterials.make_toon_material(Color("#b39463"),0.06,0.20)
	if _palette.has("face"):
		for side in [-1.0,1.0]:
			var lapel := _add_box(chest,"CrossCollar",Vector3(0.039,0.169,0.026),collar,Vector3(side*0.042,1.351,-0.097))
			lapel.rotation = Vector3(0.40,0,-side*0.56)
			var line := _add_box(chest,"LapelBraid",Vector3(0.018,0.176,0.028),trim,Vector3(side*0.063,1.341,-0.099))
			line.rotation = lapel.rotation
	var belt := _bind_part(outfit_slot,"hips")
	_add_box(belt,"BeltClasp",Vector3(0.072,0.05,0.018),brass,Vector3(0,0.962,-0.131))
	_add_box(belt,"Inlay",Vector3(0.042,0.028,0.02),trim,Vector3(0,0.962,-0.133))
	var face := _bind_part(body_slot,"head")
	var locks := _bind_part(hair_slot,"head")
	SwordsmanDetails.head(face,locks,_to_color(_palette.hair),_to_color(_palette.ribbon),int(_palette.get("face",-1)))
	for suffix in ["l","r"]:
		var hand_bone := "hand_" + str(suffix)
		var rest := skeleton.get_bone_global_rest(_bones[hand_bone])
		var palm := _bind_part(body_slot,hand_bone)
		SwordsmanDetails.hand(_bind_part(body_slot,"forearm_"+str(suffix)),palm,
			-1.0 if suffix == "l" else 1.0,rest.origin)
		if suffix == "r":
			_palm = palm
			for finger: MeshInstance3D in palm.get_node("Knuckles").get_children():
				_fingers.append(finger)
				_relaxed.append(finger.transform)
	# 玉佩的局部原点放在右腰。蒙皮坐标保持在原骨架空间。
	var jade := accessory_slot.get_node("char_shenyan_accessory_jade") as MeshInstance3D
	var mount := Node3D.new()
	mount.name = "JadePendant"
	accessory_slot.add_child(mount)
	mount.position = Vector3(0.23,0.94,0.0)
	jade.reparent(mount,true)
	jade.skeleton = jade.get_path_to(skeleton)
	_build_weapon_slot(scale_factor*0.45)
	if not _palette.has("face"):
		_apply_physical_materials()
	_sheathed = _sword_pivot.transform
	_finish_build()

func _finish_build() -> void:
	_optimize_shadow_casters()
	if _distance_limit > 0.0:
		set_visibility_distance(_distance_limit)
	update_motion(0,0,false,0)

## 沈砚和联机同模侠客使用物理材质，保留 NPC 的原风格。
func _apply_physical_materials() -> void:
	var converted := {}
	for part: MeshInstance3D in find_children("*","MeshInstance3D",true,false):
		var source := part.material_override as ShaderMaterial
		if not source or source.shader != Hd2dMaterials.SHADER_TOON:
			continue
		if not converted.has(source):
			var fabric := StandardMaterial3D.new()
			fabric.albedo_color = source.get_shader_parameter("albedo_color")
			if source.get_shader_parameter("use_albedo_tex"):
				fabric.albedo_texture = source.get_shader_parameter("albedo_tex")
			fabric.roughness = 0.73
			if source.get_shader_parameter("specular_enabled"):
				fabric.metallic = source.get_shader_parameter("specular_strength")
				fabric.roughness -= fabric.metallic * 0.6
			converted[source] = fabric
		part.material_override = converted[source]

## 保留蒙皮索引、权重与 UV，在腰线下给两层衣摆留出跨步空间。
static func _fit_hem(mesh: Mesh, part: String) -> ArrayMesh:
	if _tailored.has(part):
		return _tailored[part]
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in vertices.size():
		var v := vertices[i]
		if part == "outfit_trousers":
			var taper := smoothstep(0.41,0.59,v.y)
			v.z *= 1.0-0.37*taper
			v.x *= 1.0-0.12*taper
		elif v.y < 0.94:
			var flare := 1.0-smoothstep(0.53,0.93,v.y)
			v.z *= 1.0+0.45*flare
			v.x *= 1.0+0.055*flare
		vertices[i] = v
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var fitted := ArrayMesh.new()
	fitted.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	_tailored[part] = fitted
	return fitted

func _bind_part(slot: Node3D, bone_name: String) -> Node3D:
	var part := Node3D.new()
	part.name = bone_name
	slot.add_child(part)
	var id := int(_bones[bone_name])
	_attachments[part] = [id,skeleton.get_bone_global_rest(id).affine_inverse()]
	return part

func _pose(bone: String, angles: Vector3) -> void:
	var id := int(_bones[bone])
	var axes: Basis = _axes[bone]
	var rotation_local := axes * Basis.from_euler(angles) * axes.transposed()
	skeleton.set_bone_pose_rotation(id,(rotation_local*skeleton.get_bone_rest(id).basis).get_rotation_quaternion())

func update_motion(delta: float, speed_mps: float, is_dashing: bool, attack_timer: float) -> void:
	if not skeleton:
		return
	var idle := speed_mps <= 0.25 and not is_dashing and attack_timer <= 0.0
	if _pause_idle and idle and _was_idle and _gait == 0.0 and _dash_weight == 0.0:
		return
	_was_idle = idle
	_idle_phase += delta*2.1
	_gait = move_toward(_gait,clampf(speed_mps/4.6,0,1),delta*8.0)
	_dash_weight = move_toward(_dash_weight,1.0 if is_dashing else 0.0,delta*12.0)
	_walk_phase = fmod(_walk_phase + delta*clampf(speed_mps*1.92,5.0,16.0)*_gait,TAU)
	var stride := sin(_walk_phase)*_gait
	var breath := sin(_idle_phase)
	var progress := clampf(1.0-attack_timer/CUT_DURATION,0.0,1.0)
	var active := attack_timer > 0.0
	var weight := smoothstep(0,0.18,progress)*(1.0-smoothstep(0.79,1,progress)) if active else 0.0
	var core := _sample_cut(progress,1) if active else Vector3.ZERO
	var yaw := core.y + core.z
	var sink := maxf(0,core.x)+0.038*_dash_weight
	var bend := acos(clampf(1.0-sink/0.815,0.0,1.0))
	# Keep the collision root in place. Only the skinned pelvis shifts with the weight transfer.
	skeleton.set_bone_pose_position(_bones["root"],Vector3(0.023*stride+core.y*0.17,
		-sink-0.027*absf(stride)+0.003*breath,0))
	_pose("hips",Vector3(0,core.y-stride*0.09,0.037*stride))
	_pose("spine",Vector3(-0.42*_dash_weight-0.09*_gait-0.15*weight+breath*0.014,0,-0.12*core.z))
	_pose("chest",Vector3(0,0.22*stride+core.z,-0.05*stride))
	_pose("neck",Vector3(0.12*_dash_weight,-0.28*yaw,0))
	_pose("head",Vector3(0.016*breath+0.19*_dash_weight+0.075*weight,-stride*0.11-yaw*0.52,0.1*core.z))
	_pose("ribbon_01",Vector3(-0.15*breath-absf(stride)*0.31,0,stride*0.20))
	_pose("sash_01",Vector3(absf(stride)*0.18,0,stride*0.13))
	for side in [-1.0,1.0]:
		var suffix := "_l" if side < 0 else "_r"
		var swing: float = stride*side
		var knee: float = maxf(0.0,-cos(_walk_phase)*side)*0.89*_gait
		var step: float = swing*0.46+0.24*knee+side*(0.21*weight+0.28*_dash_weight)
		_pose("thigh"+suffix,Vector3(bend+step,-core.y,side*(0.025+0.16*weight)))
		_pose("shin"+suffix,Vector3(-knee-bend*2.0-0.04,0,0))
		_pose("foot"+suffix,Vector3(knee*0.72+bend-step,0,-side*0.11*weight))
		var arm := Vector3(-swing*0.56-0.07-_dash_weight*0.42,0,-side*0.28)
		var elbow := 0.18+_gait*0.81
		if active:
			if side > 0:
				arm = arm.lerp(_sample_cut(progress,2),weight)
				elbow = lerpf(elbow,0.23+0.62*(1.0-smoothstep(0.2,0.53,progress)),weight)
			else:
				arm = arm.lerp(Vector3(-0.47-core.z,0.1,-0.44),weight)
				elbow = lerpf(elbow,0.52,weight)
		_pose("upperarm"+suffix,arm)
		_pose("forearm"+suffix,Vector3(elbow,0,0))
		_pose("hand"+suffix,Vector3(0.08*weight,side*yaw*0.37,0.0))
	for part: Node3D in _attachments:
		var bind: Array = _attachments[part]
		part.transform = skeleton.get_bone_global_pose(bind[0]) * bind[1]
	_drawn = attack_timer > 0.0 and _palette.weapon == "sword"
	if _drawn:
		var sword := _sword_pivot
		var hand := skeleton.get_bone_global_pose(_bones["hand_r"])
		var grip := hand * skeleton.get_bone_global_rest(_bones["hand_r"]).affine_inverse()
		sword.rotation = _sample_cut(progress,3)
		var center := grip * (skeleton.get_bone_global_rest(_bones["hand_r"]).origin + Vector3(0.017,-0.042,0))
		sword.position = center + sword.basis.y * (0.26 if simplified else 0.205)
		if _palm:
			# Align the knuckle row with the hilt. Anchor the wrist, then refit the sword to the palm.
			var origin := skeleton.get_bone_global_rest(_bones["hand_r"]).origin
			var align := Quaternion((grip.basis * Vector3.FORWARD).normalized(),sword.basis.y)
			var basis := Basis(align)*grip.basis
			_palm.transform = Transform3D(basis,hand.origin-basis*origin)
			sword.position = _palm.transform*(origin+Vector3(0.002,-0.052,0))+sword.basis.y*0.205
			for i in _fingers.size():
				var knuckle := _fingers[i]
				knuckle.position = origin+Vector3(-0.013,-0.062,0.017*i-0.025)
				knuckle.rotation.z = -1.18
				knuckle.scale.y = 0.028
	else:
		_sword_pivot.transform = _sheathed
		for i in _fingers.size():
			_fingers[i].transform = _relaxed[i]
	_slash_arc.visible = _drawn and progress >= 0.38 and progress < 0.74
	if _slash_arc.visible:
		_trace_edge(progress)

# A short tapered trail sampled along the blade instead of a ring around the player.
func _trace_edge(progress: float) -> void:
	var strip := _slash_arc.mesh as ImmediateMesh
	strip.clear_surfaces()
	strip.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var hand := _sword_pivot.position - _sword_pivot.basis.y * (0.26 if simplified else 0.205)
	for i in 10:
		var t := float(i) / 9.0
		var edge := Basis.from_euler(_sample_cut(progress-0.11*(1.0-t),3)).y
		strip.surface_set_color(Color(0.45,0.78,0.85,t*0.08))
		strip.surface_add_vertex(hand+edge*(0.87-0.34*t))
		strip.surface_set_color(Color(0.84,0.94,1.0,t*0.56))
		strip.surface_add_vertex(hand+edge*0.88)
	strip.surface_end()

func _build_weapon_slot(o_scale: float) -> void:
	if weapon_slot == null:
		return
	for child in weapon_slot.get_children():
		weapon_slot.remove_child(child)
		child.queue_free()
	var mat_sash := Hd2dMaterials.make_toon_material(_to_color(_palette["sash"]), o_scale, 0.0, 0.08)
	var w_kind := str(_palette.get("weapon", "sword"))
	_sword_pivot = Node3D.new()
	_sword_pivot.name = "WeaponPivot"
	_sword_pivot.position = Vector3(-0.245, 0.93, 0.02)
	_sword_pivot.rotation_degrees = Vector3(125, -8, 3)
	weapon_slot.add_child(_sword_pivot)
	if w_kind == "sword" and simplified:
		_add_box(_sword_pivot,"Jian",Vector3(0.031,0.87,0.048),Hd2dMaterials.make_faceted_matte_material(Color("#99b2b7")),Vector3(0,0.27,0))
		_add_cyl(_sword_pivot,"Grip",0.023,0.023,0.23,6,mat_sash,Vector3(0,-0.26,0))
	elif w_kind == "sword":
		_mount_sword(_sword_pivot, o_scale)
	elif w_kind == "blade":
		var mat_blade := Hd2dMaterials.make_toon_material(Color("#a8b4be"), o_scale * 0.7, 0.65, 0.35)
		_add_box(_sword_pivot, "HeavyBlade", Vector3(0.05, 0.92, 0.11), mat_blade, Vector3(0, -0.28, 0))
		_add_cyl(_sword_pivot, "BladeHilt", 0.035, 0.035, 0.24, 6, mat_sash, Vector3(0, 0.24, 0))
	elif w_kind == "staff":
		var mat_staff := Hd2dMaterials.make_toon_material(Color("#7a5234"), o_scale * 0.7, 0.20, 0.20)
		_sword_pivot.position = Vector3(0.32, 0.96, 0.02)
		_sword_pivot.rotation_degrees = Vector3(8, 0, -4)
		_add_cyl(_sword_pivot, "StaffBody", 0.032, 0.036, 1.75, 6, mat_staff, Vector3(0, 0.0, 0))

	# 拔剑挥砍时的青色剑气弧光（默认隐藏）
	_slash_arc = MeshInstance3D.new()
	_slash_arc.name = "SlashArc"
	_slash_arc.mesh = ImmediateMesh.new()
	var slash_mat := StandardMaterial3D.new()
	slash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	slash_mat.vertex_color_use_as_albedo = true
	slash_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	slash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_slash_arc.material_override = slash_mat
	_slash_arc.visible = false
	weapon_slot.add_child(_slash_arc)

func _optimize_shadow_casters() -> void:
	const NO_SHADOW_NAMES := {
		"EyeL": true, "EyeR": true, "BrowL": true, "BrowR": true,
		"Neck": true, "InnerCollar": true, "LapelL": true, "LapelR": true,
		"SashTieA": true, "SashTieB": true, "HairBand": true,
		"SideLockL": true, "SideLockR": true, "RibbonA": true, "RibbonB": true,
		"JadeCord": true, "JadePendant": true, "SlashArc": true,
	}
	for child in find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null:
			continue
		var low := mi.name.to_lower()
		if NO_SHADOW_NAMES.has(mi.name) or "eye" in low or "brow" in low or "ribbon" in low or "jade" in low or "lash" in low:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func set_visibility_distance(max_dist: float) -> void:
	_distance_limit = max_dist
	for child in find_children("*", "GeometryInstance3D", true, false):
		var gi := child as GeometryInstance3D
		if gi != null:
			gi.visibility_range_end = max_dist
			gi.visibility_range_end_margin = 4.0

func _mount_sword(parent_node: Node3D, o_scale: float) -> void:
	var glb := Hd2dMaterials.load_glb_scene("shanhe_jian")
	if glb != null:
		var inst := glb.instantiate()
		inst.name = "ShanheJianGLB"
		# 归一化比例至武侠长剑尺寸 (~1.05m)
		inst.scale = Vector3(0.84, 0.84, 0.84)
		inst.position = Vector3(0, -0.12, 0)
		parent_node.add_child(inst)
		Hd2dMaterials.apply_toon_to_glb(inst, Color("#dbe2e6"), o_scale * 0.65, 0.55)
		return
	var mat_scabbard := Hd2dMaterials.make_toon_material(Color("#3a3430"), o_scale * 0.65, 0.25, 0.20)
	var mat_brass := Hd2dMaterials.make_toon_material(Color("#c4a259"), o_scale * 0.65, 0.60, 0.35)
	_add_box(parent_node, "Scabbard", Vector3(0.045, 0.88, 0.065), mat_scabbard, Vector3(0, -0.25, 0))
	_add_box(parent_node, "Guard", Vector3(0.14, 0.04, 0.08), mat_brass, Vector3(0, 0.19, 0))
	_add_cyl(parent_node, "Hilt", 0.026, 0.028, 0.22, 6, mat_scabbard, Vector3(0, 0.31, 0))

func _make_slot(slot_name: String) -> Node3D:
	var n := Node3D.new()
	n.name = slot_name
	add_child(n)
	return n

func _add_cyl(parent_node: Node3D, node_name: String, r_top: float, r_bot: float, h: float, segs: int, mat: Material, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = segs
	cm.rings = 1
	mi.mesh = cm
	mi.material_override = mat
	mi.position = pos
	parent_node.add_child(mi)
	return mi

func _add_box(parent_node: Node3D, node_name: String, sz: Vector3, mat: Material, pos: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent_node.add_child(mi)
	return mi

func _to_color(v: Variant) -> Color:
	if v is Color:
		return v as Color
	if typeof(v) == TYPE_STRING:
		return Color.from_string(str(v), Color("#467b74"))
	return Color("#467b74")

func has_all_modular_slots() -> bool:
	for s in SLOT_NAMES:
		if get_node_or_null(s) == null:
			return false
	return true

func apply_palette(palette_override: Dictionary) -> void:
	build(palette_override)

