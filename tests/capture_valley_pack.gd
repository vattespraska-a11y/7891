extends SceneTree
func _initialize() -> void:
	await process_frame
	if DisplayServer.get_name()=="headless" or FileAccess.file_exists("res://project.godot") or not FileAccess.file_exists("res://".path_join("project.binary")):
		quit(2)
		return
	var game=load("res://scenes/main.tscn").instantiate()
	game.set("_save_path","user://valley_capture_tmp.json")
	root.add_child(game)
	await process_frame
	var e := InputEventKey.new()
	e.keycode=KEY_F8
	e.pressed=true
	Input.parse_input_event(e)
	Input.flush_buffered_events()
	var river=game.find_child("River",true,false)
	if not river:
		quit(3)
		return
	var out=OS.get_cmdline_user_args()[0]
	print("RIVER SCREEN ",river.get_viewport().size)
	for i in [1,0,3,2]:
		river.set_view(i)
		for j in 2:
			await RenderingServer.frame_post_draw
		var frame:=root.get_texture().get_image()
		if frame.save_png(out+"/valley%d.png"%i)!=OK:
			quit(4)
			return
		print("REAL PACK IMAGE ",i," ",frame.get_size())
	game.queue_free()
	await process_frame
	quit()
