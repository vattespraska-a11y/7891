extends SceneTree
## 真实窗口截图，禁用无头渲染。
func _initialize() -> void:
	await process_frame
	if DisplayServer.get_name() == "headless" or OS.get_cmdline_user_args().is_empty():
		push_error("Specify a graphics display and output directory")
		quit(1)
		return
	var clock := root.get_node("GameClock")
	clock.paused = true
	clock.set_landscape(Time.get_unix_time_from_datetime_string("2026-01-01"),711,600)
	var output := OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(output)
	var world := ShanheWorld3D.new()
	root.add_child(world)
	world.camera_rig.view_canal(true)
	await RenderingServer.frame_post_draw
	var foliage := world.climate._reeds.multimesh
	for i in foliage.instance_count:
		if not foliage.get_instance_transform(i).is_equal_approx(world.climate.bank_layout[i]):
			push_error("Scatter readback failed %s %s %s" % [i,foliage.get_instance_transform(i),world.climate.bank_layout[i]])
			quit(1)
			return
	print("Verified graphics MultiMesh transforms ",foliage.instance_count)
	print("DEVICE ",RenderingServer.get_video_adapter_name())
	for spec in [["spring",0,"clear"],["summer",1,"clear"],["autumn",2,"clear"],["winter",3,"clear"],["mist",0,"mist"],["rain",1,"rain"],["snow",3,"rain"]]:
		world.climate.preview = spec[1]
		clock.set_time(600,spec[2])
		for i in 2:
			await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		if image == null or image.save_png(output.path_join(str(spec[0])+".png")) != OK:
			push_error("cannot capture "+str(spec[0]))
			quit(1)
			return
		print("CAPTURE ",spec[0]," date=",world.climate.date," daylight=",world.climate.daylight,
			" primitives=",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
			" bytes=",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED))
	world.queue_free()
	for i in 4:
		await process_frame
	quit()
