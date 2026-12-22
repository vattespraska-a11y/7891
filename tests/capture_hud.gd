extends SceneTree
func _initialize() -> void:
	await process_frame
	if DisplayServer.get_name()=="headless":
		quit(1)
		return
	var clock:=root.get_node("GameClock")
	clock.paused=true
	clock.set_landscape(Time.get_unix_time_from_datetime_string("2026-09-25"),711,600)
	clock.set_time(600,"clear")
	var game=load("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	var path:=OS.get_cmdline_user_args()[0]
	for view in ["top","shoulder","return"]:
		if view!="top":
			game.hud.toggle_view()
		game.hud.hide_toast()
		for i in 3:
			await RenderingServer.frame_post_draw
		if root.get_texture().get_image().save_png(path.path_join(view+".png"))!=OK:
			quit(1)
			return
		print("CAPTURE ",view," lens ",game.world.camera_rig.camera.fov)
	game.queue_free()
	for i in 4:
		await process_frame
	quit()
