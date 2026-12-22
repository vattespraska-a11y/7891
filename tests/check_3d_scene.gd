# res://tests/check_3d_scene.gd
# 基于 godot-3d-essentials 技能改造的开放世界 3D 场景无头健康体检：
# 验证当前 Camera3D、可见光源、跨渲染器环境光（含 GL Compatibility 校验）、
# 零空网格/零层剔除隐藏，以及初始镜头视锥内存在充足可见 3D 物体（不黑屏不空屏）。
extends SceneTree

const DEFAULT_ENV_SETTING := "rendering/environment/defaults/default_environment"

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var path: String = args[0] if args.size() > 0 else ProjectSettings.get_setting("application/run/main_scene", "")
	var packed := load(path) as PackedScene if path != "" else null
	if packed == null:
		push_error("cannot load scene '%s'" % path)
		quit(1)
		return
	await process_frame
	var scene := packed.instantiate()
	root.add_child(scene)
	current_scene = scene
	if path == "res://scenes/loading.tscn":
		var deadline := Time.get_ticks_msec() + 45000
		while current_scene == null or current_scene.scene_file_path != "res://scenes/main.tscn":
			if Time.get_ticks_msec() >= deadline:
				push_error("Loading did not open the game")
				quit(1)
				return
			await process_frame
		scene = current_scene
	for _i in 3:
		await process_frame

	var problems := PackedStringArray()
	var cam := root.get_camera_3d()
	if cam == null:
		problems.append("no current Camera3D")

	var lights := scene.find_children("*", "Light3D", true, false).filter(
			func(l: Light3D) -> bool: return l.is_visible_in_tree() and l.light_energy > 0.0)
	var env: Environment = null
	var envs := scene.find_children("*", "WorldEnvironment", true, false)
	if not envs.is_empty():
		env = (envs[0] as WorldEnvironment).environment
	if env == null and cam != null:
		env = cam.environment
	var default_env: String = ProjectSettings.get_setting(DEFAULT_ENV_SETTING, "")
	if env == null and default_env != "":
		env = load(default_env) as Environment
	var has_ambient := _ambient_present(env)
	if lights.is_empty():
		problems.append("no visible Light3D with light_energy > 0")
	if not has_ambient:
		problems.append("no cross-renderer ambient light (would render black under GL Compatibility)")
	if env != null and env.background_mode == Environment.BG_SKY and env.sky == null:
		problems.append("Environment background is Sky but no Sky resource is set")

	var in_front_meshes := 0
	var total_visible_meshes := 0
	if cam != null:
		for node in scene.find_children("*", "MeshInstance3D", true, false):
			var mesh := node as MeshInstance3D
			if not mesh.is_visible_in_tree():
				continue
			total_visible_meshes += 1
			if mesh.mesh == null:
				problems.append("%s has no mesh" % scene.get_path_to(mesh))
				continue
			if mesh.layers & cam.cull_mask == 0:
				problems.append("%s hidden by camera cull_mask" % scene.get_path_to(mesh))
				continue
			var centre := mesh.global_transform * mesh.get_aabb().get_center()
			if not cam.is_position_behind(centre) and cam.global_position.distance_to(centre) <= cam.far:
				in_front_meshes += 1
		if in_front_meshes < 15:
			problems.append("too few visible meshes in camera frustum (%d < 15)" % in_front_meshes)

	for p in problems:
		push_error(p)
	print("CHECK_3D_SCENE problems=%d camera=%s lights=%d ambient=%s visible_meshes=%d in_front=%d" % [
		problems.size(),
		scene.get_path_to(cam) if cam else "none",
		lights.size(),
		has_ambient,
		total_visible_meshes,
		in_front_meshes,
	])
	scene.queue_free()
	await process_frame
	quit(1 if problems.size() > 0 else 0)

func _ambient_present(env: Environment) -> bool:
	if env == null:
		return false
	if env.ambient_light_source == Environment.AMBIENT_SOURCE_DISABLED:
		return false
	if env.ambient_light_source == Environment.AMBIENT_SOURCE_COLOR:
		return env.ambient_light_color.get_luminance() * env.ambient_light_energy > 0.0
	if env.ambient_light_source == Environment.AMBIENT_SOURCE_SKY:
		return env.sky != null
	return false
