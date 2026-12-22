class_name QingxiClimate
extends Node3D
## 青溪村参考位置，东八区。太阳位置按 NOAA General Solar Position Calculations。
## https://gml.noaa.gov/grad/solcalc/solareqns.PDF
const LATITUDE := 30.0
const LONGITUDE := 120.0
const UTC_OFFSET := 8
const NAMES := ["春","夏","秋","冬"]
const DATES := ["03-20","06-21","09-23","12-21"]
const PALETTE := [
	["ffccca","cd7183","93ae56","d6efb2"],
	["7fa749","275835","5d8c40","afd69c"],
	["f4ac3b","aa3421","d7a54c","ffc583"],
	["f6faff","bbc9d2","a7aba2","e1ebf1"]
]
const ClockScript := preload("res://scripts/autoload/game_clock.gd")
@onready var _clock: ClockScript = get_node("/root/GameClock")
var preview := -1
var season := -1
var date := ""
var daylight := 0.0
var current_weather := ""
var _world: ShanheWorld3D
var _ground: ShaderMaterial
var _asset: Node3D
var _trees: Array[Node3D] = []
var _materials: Dictionary = {}
var _reeds: MultiMeshInstance3D
var _rain: CPUParticles3D
var _last_minute := -1
var _last_seed := -1
var bank_layout: Array[Transform3D] = []

static func solar(day: String, minutes: float) -> Dictionary:
	var d := Time.get_date_dict_from_unix_time(Time.get_unix_time_from_datetime_string(day))
	var jan := Time.get_unix_time_from_datetime_string("%04d-01-01" % d.year)
	var year_days := (Time.get_unix_time_from_datetime_string("%04d-01-01" % (d.year+1))-jan)/86400.0
	var index := (Time.get_unix_time_from_datetime_string(day)-jan)/86400.0
	var g := TAU / year_days * (index + minutes/1440.0 - 0.5)
	var eq := 229.18*(0.000075+0.001868*cos(g)-0.032077*sin(g)-0.014615*cos(2*g)-0.040849*sin(2*g))
	var dec := 0.006918-0.399912*cos(g)+0.070257*sin(g)-0.006758*cos(2*g)+0.000907*sin(2*g)-0.002697*cos(3*g)+0.00148*sin(3*g)
	var lat := deg_to_rad(LATITUDE)
	var angle := deg_to_rad((minutes+eq+4*LONGITUDE-60*UTC_OFFSET)*0.25-180)
	var east := -cos(dec)*sin(angle)
	var north := sin(dec)*cos(lat)-cos(dec)*cos(angle)*sin(lat)
	var up := sin(lat)*sin(dec)+cos(lat)*cos(dec)*cos(angle)
	var horizon := (cos(deg_to_rad(90.833))-sin(lat)*sin(dec))/(cos(lat)*cos(dec))
	return {"sun": Vector3(east,up,-north), "daylight": 8.0*rad_to_deg(acos(clampf(horizon,-1,1)))}

static func season_for(day: String) -> int:
	var md := day.substr(5,5)
	var result := 3
	for i in 4:
		if md >= DATES[i]:
			result = i
	return result

func setup(world: ShanheWorld3D, ground: ShaderMaterial) -> void:
	_world = world
	_ground = ground
	_asset = Hd2dMaterials.load_glb_scene("qingxi").instantiate()
	for key in ["SunLeaves","ShadeLeaves","Sedge","Karst"]:
		var mat := StandardMaterial3D.new()
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.roughness = 0.87
		_materials[key] = mat
	for i in 2:
		var ridge := _copy("Karst",self)
		ridge.position = Vector3(-12.0,0,-165.0) if i==0 else Vector3(12.0,0,166.0)
		ridge.rotation.y = PI*i
		ridge.scale.y = 0.67
		ridge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_reeds = MultiMeshInstance3D.new()
	_reeds.name = "CanalSedge"
	_reeds.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_reeds.multimesh = MultiMesh.new()
	_reeds.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_reeds.multimesh.mesh = (_asset.get_node("Sedge") as MeshInstance3D).mesh
	_reeds.multimesh.instance_count = 36
	_reeds.material_override = _materials.Sedge
	add_child(_reeds)
	_rain = CPUParticles3D.new()
	_rain.emitting = false
	_rain.amount = 840
	_rain.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_rain.emission_box_extents = Vector3(9,0.6,9)
	_rain.mesh = BoxMesh.new()
	_rain.local_coords = false
	var drop := StandardMaterial3D.new()
	drop.albedo_color = Color("d7e9f4")
	_rain.material_override = drop
	add_child(_rain)

func _copy(key: String, parent: Node3D) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.name = key
	part.mesh = (_asset.get_node(key) as MeshInstance3D).mesh
	if _materials.has(key):
		part.material_override = _materials[key]
	parent.add_child(part)
	return part

func plant(pos: Vector3) -> void:
	var tree := Node3D.new()
	add_child(tree)
	tree.position = pos
	for key in ["Bark","SunLeaves","ShadeLeaves"]:
		_copy(key,tree)
	_trees.append(tree)

func start() -> void:
	# 河道两端的树长在不可进入的石岸上，不占用人行道。
	plant(Vector3(-18.91,0.27,22.4))
	plant(Vector3(-12.09,0.27,28.6))
	_asset.free()
	_clock.time_changed.connect(_tick)
	_clock.weather_changed.connect(_weather_changed)
	refresh()

func _weather_changed(_weather: String) -> void:
	refresh()

func _tick(total: float) -> void:
	if _last_minute != int(total):
		refresh()

func _process(_delta: float) -> void:
	if _rain.emitting:
		_rain.global_position = _world.camera_rig.global_position + Vector3.UP*8.0

func _scatter(value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = value
	for tree in _trees:
		tree.rotation.y = rng.randf_range(-PI,PI)
		tree.scale.y = rng.randf_range(0.94,1.25)
	bank_layout.clear()
	for i in _reeds.multimesh.instance_count:
		var x := -18.60 if i%2==0 else -12.40
		var z := rng.randf_range(14,37.6) if i<18 else rng.randf_range(44.4,66)
		var size := rng.randf_range(0.55,1.1)
		var basis := Basis(Vector3.UP,rng.randf_range(-0.22,0.22)).scaled(Vector3.ONE*size)
		bank_layout.append(Transform3D(basis,Vector3(x,0.045,z)))
		_reeds.multimesh.set_instance_transform(i,bank_layout[i])
	_last_seed = value

func refresh() -> void:
	_last_minute = int(_clock.game_minutes)
	if bank_layout.is_empty() or _last_seed != _clock.landscape_seed:
		_scatter(_clock.landscape_seed)
	date = Time.get_date_string_from_unix_time(_clock.epoch + _clock.day_index()*86400)
	if preview >= 0:
		date = date.left(5) + DATES[preview]
	var next := season_for(date)
	if next != season:
		season = next
		RenderingServer.global_shader_parameter_set("snow_cover",0.53 if season==3 else 0.0)
		var colors: Array = PALETTE[season]
		_materials.SunLeaves.albedo_color = Color(colors[0])
		_materials.ShadeLeaves.albedo_color = Color(colors[1])
		_materials.Sedge.albedo_color = Color(colors[2])
		_ground.set_shader_parameter("tint_color",Color(colors[3]))
		for tree in _trees:
			tree.get_node("ShadeLeaves").visible = season!=3
			tree.get_node("SunLeaves").visible = season!=3
	var sky_pos := solar(date,fposmod(_clock.game_minutes,1440.0))
	daylight = sky_pos.daylight
	var sun: Vector3 = sky_pos.sun
	var day := smoothstep(-0.10,0.34,sun.y)
	var rainy := _clock.weather == "rain"
	var mist := _clock.weather == "mist"
	var snow := rainy and season==3
	var light := _world.sun_light
	var above_horizon := Vector3(sun.x,maxf(sun.y,0.015),sun.z).normalized()
	light.look_at(light.global_position-above_horizon,Vector3.UP)
	light.light_color = Color("ffad72").lerp(Color("fff4df"),day)
	light.light_energy = day*(0.24 if rainy else (0.4 if mist else 0.68))
	var env := _world.world_env.environment
	env.ambient_light_color = Color("9db5d9").lerp(Color("e1eef4"),day)
	env.ambient_light_energy = lerpf(0.17,0.39,day)
	env.fog_density = 0.031 if mist else (0.021 if rainy else 0.0105)
	env.fog_light_color = Color("263654").lerp(Color("b3c4c9") if rainy else Color("d8e2dd"),day)
	var sky := env.sky.sky_material as ProceduralSkyMaterial
	sky.sky_top_color = Color("081537").lerp(Color("73808e") if rainy else Color("4f91bc"),day)
	sky.sky_horizon_color = env.fog_light_color
	_materials.Karst.albedo_color = Color("8b9ea6") if season==3 else Color("375453")
	var effect := "snow" if snow else _clock.weather
	if effect != current_weather:
		current_weather = effect
		Hd2dMaterials.make_water_material().set_shader_parameter("flow_speed",1.48 if rainy and not snow else 1.0)
		_rain.emitting = false
		(_rain.mesh as BoxMesh).size = Vector3.ONE*0.036 if snow else Vector3(0.011,0.22,0.011)
		_rain.gravity = Vector3(0.5,-3,0) if snow else Vector3(1,-24,0)
		_rain.lifetime = 2.6 if snow else 0.95
		_rain.preprocess = _rain.lifetime
		_rain.position = _world.camera_rig.global_position + Vector3.UP*8.0
		_rain.emitting = rainy
