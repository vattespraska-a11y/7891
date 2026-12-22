extends SceneTree
## Run in a real graphics window. Durations are measured on a monotonic clock.
const Budget := preload("res://tests/crowd_budget.gd")
const CASES := [["spring",0,"clear"],["summer",1,"clear"],["autumn",2,"clear"],["winter",3,"clear"],["mist",0,"mist"],["rain",1,"rain"],["snow",3,"rain"]]
var world: ShanheWorld3D
var actors: Array[Node3D] = []
var clock: Node
var output: String
var stats := {}
var mode := "crowd"
var distance := 14.5
var pitch := 23.0
var lens := 36.0
var focus : Vector3 = Vector3(-30,1.0,43.5)

func _initialize() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	if args.size()<1 or DisplayServer.get_name()=="headless":
		push_error("Need graphics window and output directory")
		quit(1)
		return
	output=args[0]
	DirAccess.make_dir_recursive_absolute(output)
	var warm := float(args[1]) if args.size()>1 else 30.0
	var seconds := float(args[2]) if args.size()>2 else 60.0
	if warm<0 or seconds<=0:
		quit(1)
		return
	clock=root.get_node("GameClock")
	clock.paused=true
	clock.set_landscape(Time.get_unix_time_from_datetime_string("2026-01-01"),711,600)
	world=ShanheWorld3D.new()
	root.add_child(world)
	mode = args[3] if args.size()>3 else "crowd"
	if mode not in ["near","crowd","default"]:
		quit(1)
		return
	if mode=="near":
		distance = 6.3
		pitch = 26
		lens = 56
	if mode=="default":
		focus = world.player.global_position+Vector3.UP
		distance = 15
		pitch = 45
		lens = 28
	world.player.set_active(false)
	world.camera_rig.set_shot_preset(focus,pitch,0,distance,lens)
	actors.append(world.player)
	for i in (0 if mode=="default" else 20):
		var spot := Vector3(focus.x+(i%5-2)*(1.30 if mode=="near" else 1.64),0,focus.z+(i/5-1.5)*(1.12 if mode=="near" else 1.62))
		if i==7:
			world.player.global_position=spot
			continue
		var visitor := RemoteHero.new()
		world.add_child(visitor)
		visitor.apply_snapshot({"x":spot.x,"y":0,"z":spot.z,"yaw_deg":180,"name":"侠客%02d"%i,"party_id":0,"state_flags":0},0)
		actors.append(visitor)
	var gpu := RenderingServer.get_video_adapter_name()
	var soft := "llvmpipe" in gpu.to_lower() or "softpipe" in gpu.to_lower() or "swiftshader" in gpu.to_lower() or "lavapipe" in gpu.to_lower()
	stats={"os":OS.get_distribution_name()+" "+OS.get_version(),"cpu":OS.get_processor_name(),"device":gpu,
		"driver":RenderingServer.get_video_adapter_api_version(),"backend":RenderingServer.get_current_rendering_method(),
		"resolution":str(root.size),"software":soft,"warmup_s":warm,"target_s":seconds,"seed":711,"npc_count":world.npcs.size(),
		"mode":mode,"center":str(focus),"pitch":pitch,"distance":distance,"fov":lens,"yaw_range":8, "cases":[]}
	print("DEVICE ",stats)
	var scenarios := CASES if mode=="crowd" else [CASES[0],CASES[5],CASES[6]]
	for spec in scenarios:
		world.climate.preview=spec[1]
		clock.set_time(600,spec[2])
		await _sample(spec[0],warm,seconds)
	var file := FileAccess.open(output.path_join(mode+".json"),FileAccess.WRITE)
	if not file:
		push_error("Cannot save results")
		quit(1)
		return
	file.store_string(JSON.stringify(stats,"  "))
	file.close()
	var ok: bool = world.npcs.size()>=31 and stats.cases.size()==scenarios.size()
	for item in stats.cases:
		ok = ok and item.in_frame_min==actors.size() and (mode!="near" or item.high_visitors==2) and item.frames>=2 and item.geometry_ok
	world.queue_free()
	for i in 4:
		await process_frame
	print("CROWD_WINDOW ", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)

func _sample(label: String,warm: float,seconds: float) -> void:
	world.camera_rig.set_shot_preset(focus,pitch,0,distance,lens)
	var first := Time.get_ticks_usec()
	while Time.get_ticks_usec()-first < warm*1000000:
		await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	world.update_crowd()
	var high := 0
	for actor in actors:
		if actor is RemoteHero and not actor._rig.simplified:
			high+=1
	var counts := Budget.count(world)
	var estimate := Budget.frustum_estimate(world)
	var image := root.get_texture().get_image()
	if image==null or image.save_png(output.path_join(mode+"_"+label+".png"))!=OK:
		push_error("Missing screenshot")
		return
	var times: Array[float]=[]
	var mem := 0
	var primitives := 0
	var in_frame := actors.size()
	var begin := Time.get_ticks_usec()
	var last := begin
	while last-begin < seconds*1000000 or times.size()<2:
		var angle := 8.0*sin(TAU*(last-begin)/1000000.0/seconds)
		world.camera_rig.set_shot_preset(focus,pitch,angle,distance,lens)
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		times.append((now-last)/1000.0)
		last=now
		var n:=0
		for actor in actors:
			if actor.is_visible_in_tree() and world.camera_rig.camera.is_position_in_frustum(actor.global_position+Vector3.UP):
				n+=1
		in_frame=mini(n,in_frame)
		mem=maxi(mem,RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED))
		primitives=maxi(primitives,RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	times.sort()
	var size := times.size()
	var tail := ceili(size*.01)
	var slow := 0.0
	for i in tail:
		slow+=times[-1-i]
	var result := {"case":label,"frustum":estimate,"frames":size,"elapsed_s":(last-begin)/1e6,"average_fps":size*1e6/(last-begin),
		"low_1pct_fps":1000.0*tail/slow,"p99_ms":times[ceili(.99*size)-1],"renderer_bytes":mem,
		"primitives":primitives,"in_frame_min":in_frame,"triangles":counts.x,"mesh_instances":counts.y,
		"high_visitors":high,"geometry_ok":counts.x<=(700000 if mode=="default" else 1050000) and counts.y<=(900 if mode=="default" else 1100)}
	stats.cases.append(result)
	print("MEASURE ",JSON.stringify(result))
