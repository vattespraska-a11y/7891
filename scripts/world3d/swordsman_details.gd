class_name SwordsmanDetails
extends RefCounted
## 面部截面从下巴到颅顶，单位为米。前向为 -Z，UV 与沈砚的正面肤色贴图对齐。
const PROFILE := [
	[1.463, 0.003, -0.069, -0.064],
	[1.468, 0.028, -0.087, -0.030],
	[1.478, 0.048, -0.094, 0.010],
	[1.504, 0.071, -0.091, 0.047],
	[1.542, 0.080, -0.093, 0.080],
	[1.580, 0.089, -0.096, 0.098],
	[1.617, 0.087, -0.094, 0.106],
	[1.665, 0.091, -0.092, 0.104],
	[1.703, 0.076, -0.078, 0.088],
	[1.730, 0.036, -0.036, 0.041],
	[1.736, 0.001, 0.0, 0.002]
]
static var _face: ArrayMesh
static var _oval: SphereMesh

static func _relief(x: float, y: float, w: float, h: float) -> float:
	return exp(-x*x/(w*w) - y*y/(h*h))

static func _vertex(st: SurfaceTool, ring: int, column: int) -> void:
	var part := mini(ring / 6, PROFILE.size() - 2)
	var a: Array = PROFILE[part]
	var b: Array = PROFILE[part + 1]
	var t := (ring - part*6) / 6.0
	var y := lerpf(a[0], b[0], t)
	var width := lerpf(a[1], b[1], t)
	var front := lerpf(a[2], b[2], t)
	var back := lerpf(a[3], b[3], t)
	var angle := TAU * column / 64.0
	var x := width * sin(angle)
	var z := lerpf(front, back, (1.0 - cos(angle)) * 0.5)
	var u := clampf(0.5 + x / 0.157, 0.005, 0.995)
	var v := clampf((1.674 - y) / 0.211, 0.005, 0.993)
	if cos(angle) > 0.0:
		# 鼻梁、鼻头、鼻翼、眼窝、颧骨、人中、嘴唇独立起伏，不能只靠正面贴图。
		z -= 0.014 * _relief(x, y-1.575, 0.012, 0.043)
		z -= 0.021 * _relief(x, y-1.549, 0.014, 0.014)
		z -= 0.010 * _relief(absf(x)-0.012, y-1.544, 0.008, 0.008)
		z += 0.005 * _relief(absf(x)-0.032, y-1.602, 0.019, 0.010)
		z -= 0.005 * _relief(absf(x)-0.042, y-1.58, 0.028, 0.018)
		z -= 0.006 * _relief(absf(x)-0.006, y-1.515, 0.020, 0.006)
		z -= 0.005 * _relief(x, y-1.505, 0.022, 0.005)
	else:
		u = 0.005
	st.set_uv(Vector2(u,v))
	st.add_vertex(Vector3(x,y,z))

static func _head_mesh() -> ArrayMesh:
	if _face == null:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for row in (PROFILE.size()-1)*6:
			for col in 64:
				_vertex(st,row,col)
				_vertex(st,row,col+1)
				_vertex(st,row+1,col)
				_vertex(st,row+1,col)
				_vertex(st,row,col+1)
				_vertex(st,row+1,col+1)
		st.index()
		st.generate_normals()
		_face = st.commit()
	return _face

static func _oval_part(parent: Node3D, pos: Vector3, radii: Vector3, mat: Material, angle := Vector3.ZERO) -> MeshInstance3D:
	if _oval == null:
		_oval = SphereMesh.new()
		_oval.radius = 1.0
		_oval.height = 2.0
		_oval.radial_segments = 16
		_oval.rings = 10
	var part := MeshInstance3D.new()
	part.mesh = _oval
	part.material_override = mat
	part.position = pos
	part.rotation = angle
	part.scale = radii
	parent.add_child(part)
	return part

static func head(body: Node3D, hair: Node3D, color: Color, band: Color, style: int) -> void:
	if style < 0:
		var sculpture := Hd2dMaterials.load_glb_scene("shenyan").instantiate()
		for mesh: MeshInstance3D in sculpture.find_children("*","MeshInstance3D",true,false):
			mesh.owner = null
			mesh.reparent(hair if mesh.name.begins_with("Hair") else body,false)
		sculpture.free()
		return
	var face := MeshInstance3D.new()
	face.name = "ShenYanFace"
	face.mesh = _head_mesh()
	var portrait := Hd2dMaterials.make_toon_material(Color.WHITE,0.14,0.03,0.07).duplicate() as ShaderMaterial
	var path := "res://assets/models_3d/face_%d.png" % style
	portrait.set_shader_parameter("albedo_tex", load(path))
	portrait.set_shader_parameter("use_albedo_tex", true)
	face.material_override = portrait
	body.add_child(face)
	var skin := Hd2dMaterials.make_toon_material(Color("#ad6845"),0.1)
	var dark := Hd2dMaterials.make_toon_material(color.darkened(0.38),0.10,0.0,0.06)
	var lock := Hd2dMaterials.make_toon_material(color.darkened(0.18),0.05,0.0,0.05)
	var jade := Hd2dMaterials.make_toon_material(band,0.12)
	var gold := Hd2dMaterials.make_toon_material(Color("#ceb073"),0.08,0.42)
	if style == 0:
		face.scale.x = 0.95
		_oval_part(hair,Vector3(0,1.498,0.108),Vector3(0.091,0.226,0.053),dark,Vector3(-0.28,0,0))
	if style == 1:
		_oval_part(body,Vector3(0,1.464,-0.075),Vector3(0.042,0.048,0.020),lock,Vector3(0.23,0,0))
	_oval_part(body, Vector3(0,1.438,0.018),Vector3(0.057,0.091,0.060),skin)
	_oval_part(hair,Vector3(0,1.628,0.043),Vector3(0.099,0.118,0.089),dark)
	_oval_part(hair,Vector3(0,1.689,0.003),Vector3(0.101,0.073,0.111),dark)
	for side in [-1.0,1.0]:
		_oval_part(body,Vector3(side*0.089,1.561,0.005),Vector3(0.017,0.034,0.018),skin,Vector3(0.2,0,side*0.11))
		_oval_part(hair,Vector3(side*0.087,1.614,-0.035),Vector3(0.013,0.07,0.022),dark,Vector3(-0.06,0,side*0.08))
		for j in 4:
			_oval_part(hair,Vector3(side*(0.031+j*0.017),1.704-j*0.009,-0.017+j*0.011),
				Vector3(0.032,0.04,0.092),lock if j%2 else dark,Vector3(-0.41,side*-0.26,side*0.42))
	_oval_part(hair,Vector3(0,1.75,0.042),Vector3(0.046,0.022,0.045),jade)
	_oval_part(hair,Vector3(0,1.794,0.045),Vector3(0.055,0.042,0.055),dark)
	_oval_part(hair,Vector3(0,1.771,0.042),Vector3(0.104,0.005,0.005),gold,Vector3(0,0,-0.045))
	_oval_part(hair,Vector3(-0.093,1.775,0.042),Vector3(0.011,0.009,0.009),gold)
	_oval_part(hair,Vector3(-0.065,1.647,-0.088),Vector3(0.003,0.055,0.004),lock,Vector3(0.19,0,-0.4))

static func hand(arm: Node3D, palm: Node3D, side: float, wrist: Vector3) -> void:
	var skin := Hd2dMaterials.make_toon_material(Color("#ce885c"),0.08)
	var cuff := Hd2dMaterials.make_toon_material(Color("#332a28"),0.09)
	var trim := Hd2dMaterials.make_toon_material(Color("#b69059"),0.09,0.18)
	var tilt := Vector3(0,0,0.4887*side)
	var up := Vector3(-0.4695*side,0.883,0)
	_oval_part(arm,wrist+up*0.127,Vector3(0.044,0.167,0.047),skin,tilt)
	_oval_part(arm,wrist+up*0.063,Vector3(0.042,0.089,0.046),cuff,tilt)
	for h in [0.024,0.098]:
		_oval_part(arm,wrist+up*h,Vector3(0.041,0.007,0.044),trim,tilt)
	_oval_part(palm,wrist-up*0.032,Vector3(0.025,0.054,0.039),skin,tilt)
	var fingers := Node3D.new()
	fingers.name = "Knuckles"
	palm.add_child(fingers)
	for i in 4:
		_oval_part(fingers,wrist-up*(0.085-absf(i-1.5)*0.006)+Vector3(-side*0.008,0,0.017*i-0.025),
			Vector3(0.009,0.037,0.0095),skin,Vector3(0,0,side*0.06))
	_oval_part(palm,wrist-up*0.038+Vector3(-side*0.013,0,-0.037),Vector3(0.013,0.034,0.013),skin,Vector3(0.32,0,0))
