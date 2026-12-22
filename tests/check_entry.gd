extends SceneTree
## 直接测试工程入口和无线程回退。传入 sequential 走分帧加载，附加目录时截取真实进度。
func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	var entry := str(ProjectSettings.get_setting("application/run/main_scene"))
	var loader := (load(entry) as PackedScene).instantiate()
	if loader.name != "Loading":
		push_error("Wrong boot scene")
		quit(1)
		return
	if args.has("sequential"):
		loader.set("_threaded",false)
	root.add_child(loader)
	current_scene = loader
	var deadline := Time.get_ticks_msec()+90000
	var captured := false
	var partial := false
	while current_scene == null or current_scene.scene_file_path != "res://scenes/main.tscn":
		if Time.get_ticks_msec() > deadline:
			push_error("Entry timed out")
			quit(1)
			return
		if is_instance_valid(loader):
			var progress := loader.get_node("Band/Bar") as ProgressBar
			if progress.value > 0 and progress.value < 100:
				partial = true
			if progress.value > 35 and not captured and args.size() >= 2:
				await RenderingServer.frame_post_draw
				if root.get_texture().get_image().save_png(args[1]) != OK:
					push_error("Capture failed")
					quit(1)
					return
				captured = true
		await process_frame
	if not partial or current_scene.get_node_or_null("World3D") == null:
		push_error("Missing progress or world")
		quit(1)
		return
	if args.size() >= 2:
		if not captured:
			push_error("No loading frame captured")
			quit(1)
			return
		for i in 3:
			await RenderingServer.frame_post_draw
		var shot := args[1].get_base_dir().path_join("world.png")
		if root.get_texture().get_image().save_png(shot) != OK:
			push_error("World capture failed")
			quit(1)
			return
	current_scene.queue_free()
	for i in 4:
		await process_frame
	print("ENTRY_PASS ",entry)
	quit()
