extends Node3D
## 青溪河谷。坐标沿负 Z 指向上游。场景不读写主存档。
const BASE := "res://valley/assets/"
const SHOTS := [
	[Vector3(-8.25,2.17,1.8),Vector3(-2.7,7.55,-31)],
	[Vector3(-4.9,0.64,1.4),Vector3(.3,1.15,-21.)],
	[Vector3(9.,34.,18.),Vector3(0.,29.,-55.)],
	[Vector3(-15.4,2.32,-6.56),Vector3(-9.,1.85,-10.8)]]
var cam := Camera3D.new()
var mirror := Camera3D.new()
var pond := SubViewport.new()
var walker := CharacterBody3D.new()
var environment := Environment.new()
var solid := StaticBody3D.new()
var yaw := 0.0
var pitch := 0.0
var touring := false
var loaded := false
var kinds := {}

signal leaving

func _ready() -> void:
	get_viewport().msaa_3d = Viewport.MSAA_2X
	var env := WorldEnvironment.new()
	env.environment = environment
	add_child(env)
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	environment.background_mode = Environment.BG_SKY
	environment.sky = Sky.new()
	var sky := PanoramaSkyMaterial.new()
	sky.panorama = load(BASE+"sky.hdr")
	environment.sky.sky_material = sky
	environment.background_energy_multiplier = 3.04
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#baccda")
	environment.ambient_light_energy = .69
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.fog_enabled = true
	environment.fog_light_color = Color("#91abc4")
	environment.fog_light_energy = .74
	environment.fog_density = .00285
	environment.fog_sky_affect = .17
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-34,-54,0)
	sun.light_color = Color("#fff1d8")
	sun.light_energy = .84
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 76
	sun.shadow_bias = .045
	sun.shadow_normal_bias = 1.1
	add_child(sun)
	add_child(solid)
	_land()
	_grove()
	var capsule := CapsuleShape3D.new()
	capsule.radius = .26
	capsule.height = 1.76
	var hull := CollisionShape3D.new()
	hull.shape = capsule
	walker.add_child(hull)
	add_child(walker)
	walker.floor_snap_length = .42
	walker.floor_max_angle = deg_to_rad(53)
	cam.fov = 61
	cam.far = 1150
	cam.near = .055
	add_child(cam)
	cam.current = true
	_water()
	walker.position = Vector3(-9,3.2,2)
	yaw = -.28
	pitch = .061
	_follow()
	loaded = true

func _land() -> void:
	var model := (load(BASE+"qingxi.glb") as PackedScene).instantiate()
	add_child(model)
	var land := model.find_children("*","MeshInstance3D")[0] as MeshInstance3D
	var ground := ShaderMaterial.new()
	ground.shader = preload("res://valley/land.gdshader")
	for key: String in ["meadow","bank","cliff","highland"]:
		var path := BASE + str({"meadow":"grass_ground","bank":"ganges_river_pebbles","cliff":"rock_face_03","highland":"aerial_rocks_02"}[key])
		ground.set_shader_parameter(key,load(path+"_Diffuse.jpg"))
		if key != "highland":
			ground.set_shader_parameter(key+"_n",load(path+"_nor_gl.jpg"))
		if key in ["meadow","bank"]:
			ground.set_shader_parameter(key+"_arm",load(path+"_arm.jpg"))
	land.material_override = ground
	land.create_trimesh_collision()

func _foliage(key: String) -> Material:
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://valley/foliage.gdshader")
	var needles := key.ends_with("Crown")
	var plant := "fir_tree_01_twig" if needles else ("fern_02" if key.begins_with("Fern") else "grass_medium_01")
	mat.set_shader_parameter("leaf",load(BASE+plant+("_diff.jpg" if needles else "_Diffuse.jpg")))
	mat.set_shader_parameter("coverage",load(BASE+plant+("_alpha.jpg" if needles else "_Alpha.jpg")))
	mat.set_shader_parameter("cutoff",.20 if needles else .42)
	mat.set_shader_parameter("hue",Vector3(.52,.74,.57) if needles else Vector3(.87,1.0,.73))
	mat.set_shader_parameter("breeze",.002 if needles else .06)
	return mat

func _grove() -> void:
	var groups: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://valley/grove.json"))
	var stone := StandardMaterial3D.new()
	stone.albedo_texture = load(BASE+"rock_07_Diffuse.jpg")
	stone.normal_enabled = true
	stone.normal_texture = load(BASE+"rock_07_nor_gl.jpg")
	stone.roughness = .88
	stone.metallic_specular = .085
	stone.albedo_color = Color("#b4c1bf")
	var trunk := StandardMaterial3D.new()
	trunk.albedo_texture = load(BASE+"fir_tree_01_bark_diff.jpg")
	var obstacle := SphereShape3D.new()
	obstacle.radius = 1.0
	for asset in ["Pine","Ridge","flora","sedge"]:
		var source := (load(BASE+asset+".glb") as PackedScene).instantiate()
		for item: MeshInstance3D in source.find_children("*","MeshInstance3D"):
			var key := String(item.name)
			var group: String = key if asset in ["flora","sedge"] else asset
			var placements: Array = groups["Grass2" if group=="Tussock" else group]
			if key=="Tussock":
				placements = placements+groups["Grass4"]+groups["Grass7"]
			kinds[key] = placements.size()
			var mat: Material
			var reach := 31.0
			if key == "Stone0":
				mat = stone
				reach = 64
			elif key == "Tussock":
				var tuft := ShaderMaterial.new()
				tuft.shader = preload("res://valley/sedge.gdshader")
				mat = tuft
				reach = 16
			elif key.ends_with("Trunk"):
				mat = trunk
			else:
				mat = _foliage(key)
			if asset in ["Pine","Ridge"]:
				reach = 172 if asset=="Ridge" else 105
			var tiles := {}
			for row: Array in placements:
				var pos := Vector3(row[0],row[1],row[2])
				var size: float = row[3]
				if key == "Tussock":
					size *= 1.52
				if key == "Stone0" and pos.y>3.0 and sin(pos.z*1.3+pos.x*1.7)<.48:
					continue
				if key == "Stone0" and size < .65 and pos.length_squared()>21*21:
					continue
				if key == "Stone0" and size > 1.6:
					size *= .8
				var basis := Basis(Vector3.UP,row[4]).scaled(Vector3.ONE*size)
				if group == "Stone0":
					pos.y -= .093*size
					basis = basis.rotated(Vector3.RIGHT,.22*sin(pos.x*3.1))
					basis = basis.scaled(Vector3(1,.71+.21*sin(pos.z),.84+.21*cos(pos.x)))
				var cell := Vector2i(floori(pos.x/16),floori(pos.z/16))
				if not tiles.has(cell):
					tiles[cell] = []
				tiles[cell].append(Transform3D(basis,pos))
				if pos.length_squared()<55*55 and ((group=="Stone0" and size>.74) or key.ends_with("Trunk")):
					var col := CollisionShape3D.new()
					if group == "Stone0":
						col.shape = obstacle
						col.scale = Vector3.ONE*size*.36
					else:
						var tree := CylinderShape3D.new()
						tree.radius = .20*size
						tree.height = 5.0*size
						col.shape = tree
						pos.y += tree.height*.5
					col.position = pos
					solid.add_child(col)
			for transforms: Array in tiles.values():
				var part := MultiMeshInstance3D.new()
				var batch := MultiMesh.new()
				batch.transform_format = MultiMesh.TRANSFORM_3D
				batch.mesh = item.mesh
				batch.instance_count = transforms.size()
				for i in transforms.size():
					batch.set_instance_transform(i,transforms[i])
				part.multimesh = batch
				part.material_override = mat
				part.visibility_range_end = reach
				if key == "Tussock" or key.begins_with("Grass") or key.begins_with("Fern"):
					part.layers = 4
				if asset=="Ridge" or key.begins_with("Grass") or key=="Tussock":
					part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(part)
		source.free()
	print("VALLEY_INSTANCES ",kinds)

func _water() -> void:
	pond.size = Vector2i(640,360)
	pond.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	pond.world_3d = get_world_3d()
	add_child(pond)
	mirror.fov = cam.fov
	mirror.near = .055
	mirror.far = cam.far
	mirror.cull_mask = 1
	pond.add_child(mirror)
	var sheet := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(84,155)
	sheet.mesh = plane
	sheet.layers = 2
	sheet.position.z = -22
	sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://valley/water.gdshader")
	mat.set_shader_parameter("reflection",pond.get_texture())
	mat.set_shader_parameter("ripple",load(BASE+"ganges_river_pebbles_nor_gl.jpg"))
	sheet.material_override = mat
	add_child(sheet)

func _reflect() -> void:
	var ratio := get_viewport().get_visible_rect().size.aspect()
	var target := Vector2i(roundi(360*ratio),360)
	if pond.size != target:
		pond.size = target
	var flip := Vector3(1,-1,1)
	mirror.position = cam.position*flip
	mirror.look_at(mirror.position-cam.basis.z*flip)

func _follow() -> void:
	cam.position = walker.position + Vector3.UP*.72
	cam.rotation = Vector3(pitch,yaw,0)
	_reflect()

func set_view(index: int) -> void:
	touring = true
	cam.position = SHOTS[index][0]
	cam.look_at(SHOTS[index][1])
	_reflect()

func _physics_process(delta: float) -> void:
	if not loaded or touring:
		return
	var dir := Vector3(float(Input.is_key_pressed(KEY_D))-float(Input.is_key_pressed(KEY_A)),0,
		float(Input.is_key_pressed(KEY_S))-float(Input.is_key_pressed(KEY_W)))
	var v := dir.normalized().rotated(Vector3.UP,yaw)*(5.2 if Input.is_key_pressed(KEY_SHIFT) else 2.6)
	walker.velocity = Vector3(v.x,walker.velocity.y-17.0*delta,v.z)
	var prev := walker.position
	walker.move_and_slide()
	if absf(walker.position.x)>27 or absf(walker.position.z)>43 or walker.position.y<.98:
		walker.position = prev
		walker.velocity = Vector3.ZERO
	_follow()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1,KEY_2,KEY_3,KEY_4:
				set_view(event.keycode-KEY_1)
			KEY_W,KEY_A,KEY_S,KEY_D,KEY_0:
				touring = false
			KEY_ESCAPE,KEY_F8:
				get_viewport().set_input_as_handled()
				if leaving.get_connections().is_empty():
					get_tree().quit()
				else:
					leaving.emit()
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		touring = false
		yaw -= event.relative.x*.003
		pitch = clampf(pitch-event.relative.y*.003,-1.35,1.35)
