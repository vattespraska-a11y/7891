extends SceneTree
## Godot 图形窗口运行。-- 后传入截图目录；不支持无头截图。
func _initialize() -> void:
	await process_frame
	var output := OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(output)
	root.msaa_3d = Viewport.MSAA_4X
	var studio := Node3D.new()
	root.add_child(studio)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("#202831")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("#ccd8e8")
	env.environment.ambient_light_energy = 0.65
	studio.add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-39,134,0)
	key.light_color = Color("#fff3ef")
	key.light_energy = 0.9
	studio.add_child(key)
	key.shadow_enabled = true
	key.directional_shadow_max_distance = 8.0
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-24,-34,0)
	rim.light_color = Color("#b5dcff")
	rim.light_energy = 0.84
	studio.add_child(rim)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	studio.add_child(cam)
	var rig := CharacterRig3D.new()
	studio.add_child(rig)
	var poses := [["front",0.0,2.06,0.93],["face",0.26,0.50,1.62],["side",PI/2,2.06,0.93],["back",PI,2.06,0.93],["walk",1.0,2.06,0.93],["attack",-0.85,2.22,0.93],["profile",1.15,0.63,1.58],["portrait",-0.31,0.81,1.48]]
	for spec in poses:
		cam.size = spec[2]
		cam.position = Vector3(0,spec[3],-4)
		cam.look_at(Vector3(0,spec[3],0))
		rig.rotation.y = spec[1]
		rig.update_motion(0.15,6.0 if spec[0]=="walk" else 0.0,false,0.21 if spec[0]=="attack" else 0.0)
		for i in 2:
			await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		if image == null or image.save_png(output.path_join(str(spec[0])+".png")) != OK:
			push_error("cannot capture "+str(spec[0]))
			quit(1)
			return
		print("CAPTURE ",spec[0])
	if OS.get_cmdline_user_args().has("motion"):
		cam.size = 2.28
		cam.position = Vector3(0,0.98,-4)
		cam.look_at(Vector3(0,0.98,0))
		rig.rotation.y = -0.72
		for frame in 72:
			var time := frame / 60.0
			var attack := clampf(CharacterRig3D.CUT_DURATION-(time-0.25),0.0,CharacterRig3D.CUT_DURATION) if time >= 0.25 else 0.0
			rig.update_motion(1.0/60.0,0,false,attack)
			await RenderingServer.frame_post_draw
			var image := root.get_texture().get_image()
			if image == null or image.save_png(output.path_join("cut_%03d.png" % frame)) != OK:
				push_error("Sword study frame %d" % frame)
				quit(1)
				return
		print("CAPTURE 72 motion frames")
	studio.queue_free()
	await process_frame
	quit()
