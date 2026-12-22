extends SceneTree
var failure := false
func verify(ok: bool,what: String) -> void:
	if not ok:
		failure = true
		push_error("RIVER FAIL "+what)
	else:
		print("RIVER OK ",what)

func key(code: Key,pressed: bool=true) -> void:
	var e:=InputEventKey.new()
	e.keycode=code
	e.physical_keycode=code
	e.pressed=pressed
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func _initialize() -> void:
	await process_frame
	var game=load("res://scenes/main.tscn").instantiate()
	game.set("_save_path","user://river_test.json")
	root.add_child(game)
	await process_frame
	var before: Vector3=game.world.player.global_position
	var clock=root.get_node("GameClock")
	var paused_before: bool=clock.paused
	key(KEY_F8)
	await process_frame
	key(KEY_F8,false)
	await process_frame
	verify(game._river_layer!=null,"F8 enters")
	if not game._river_layer:
		quit(1)
		return
	var river=game._river_layer.find_child("River",true,false)
	verify(river.loaded and river.kinds.size()>=10,"loaded vegetation")
	verify(clock.paused and not game.world.visible,"park village")
	verify(river.mirror.get_world_3d()==river.get_world_3d() and river.get_world_3d()!=game.get_world_3d(),"isolated world")
	for i in 90:
		await physics_frame
	print("standing ",river.walker.position," grounded ",river.walker.is_on_floor())
	verify(river.walker.is_on_floor() and river.walker.position.y>1.0,"standing on terrain")
	var start: Vector3=river.walker.position
	key(KEY_W)
	for i in 30:
		await physics_frame
	key(KEY_W,false)
	print("walked ",river.walker.position)
	verify(start.distance_to(river.walker.position)>.4,"move 0.4m")
	key(KEY_2)
	await process_frame
	key(KEY_2,false)
	verify(river.touring and river.cam.position.is_equal_approx(river.SHOTS[1][0]),"low angle")
	verify(absf(river.cam.position.y+river.mirror.position.y)<.001,"mirror elevation")
	key(KEY_ESCAPE)
	await process_frame
	key(KEY_ESCAPE,false)
	await process_frame
	verify(game._river_layer==null,"Esc leaves")
	verify(game.world.visible and clock.paused==paused_before and game.world.player.global_position.distance_to(before)<.06,"resume original world")
	game.queue_free()
	await process_frame
	await process_frame
	quit(int(failure))
