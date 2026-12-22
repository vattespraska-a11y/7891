# res://tests/capture_review_shots.gd
# 自动化渲染《STYLE_REVIEW_CHECKLIST.md》规定的三张必拍实机评审图：
#   1. shot_01_hero_closeup.png       —— 主角 3D 卡通两段阴影 + 墨线描边 + 5 槽换装特写
#   2. shot_02_jiangnan_overview.png  —— 青溪水乡 42° 固定俯视 + 32px/m 点阵 + 移轴景深全景
#   3. shot_03_arena_crowd_20.png     —— 苍梧演武场 20 名红/蓝双队角色同屏可读性验证
# 运行方式（云端无头服务器用软件 OpenGL3）：
#   xvfb-run -a godot --path . --rendering-driver opengl3 --rendering-method gl_compatibility \
#       --resolution 1280x720 --script res://tests/capture_review_shots.gd -- /tmp/review_shots
extends SceneTree

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else "/tmp/review_shots"
	DirAccess.make_dir_recursive_absolute(out_dir)

	await process_frame
	var gs := root.get_node_or_null("GameState")
	if gs != null:
		gs.call("reset_new_game")

	var packed := load("res://scenes/main.tscn") as PackedScene
	if packed == null:
		push_error("capture_review_shots: cannot load res://scenes/main.tscn")
		quit(1)
		return

	var main_inst := packed.instantiate()
	main_inst.set("_save_path", "user://review_shots_tmp.json")
	root.add_child(main_inst)
	for _i in 6:
		await process_frame

	var world: ShanheWorld3D = main_inst.get_node_or_null("World3D") as ShanheWorld3D
	var hud: Node = main_inst.get_node_or_null("HUD")
	if world == null or world.camera_rig == null or world.player == null:
		push_error("capture_review_shots: missing World3D / CameraRig / Player3D")
		quit(1)
		return

	# 隐藏 HUD 以进行纯粹画面风格评审（见 STYLE_REVIEW_CHECKLIST.md 盲测规范）
	if hud != null:
		hud.set("visible", false)
	world.player.set_active(false)

	# --- 必拍图 1：角色特写（青溪村青石广场，石桥与白墙黛瓦作背景） ---
	world.switch_realm("village")
	world.player.teleport_meters(Vector2(-24.5, 41.2))
	if world.player.rig != null:
		world.player.rig.rotation_degrees.y = 152.0 # 正面 3/4 朝向镜头，同时露左腰长剑与右腰玉佩
	# 特写时关闭边缘移轴以免柔化主角脚靴
	var ts_rect: CanvasItem = main_inst.get("compat_tiltshift_rect") as CanvasItem
	if ts_rect != null:
		ts_rect.visible = false
	world.camera_rig.set_shot_preset(Vector3(-24.5, 1.02, 41.2), 16.0, -22.0, 4.9, 30.0)
	await _save_shot(out_dir.path_join("shot_01_hero_closeup.png"))

	# --- 必拍图 2：青溪水乡场景全景（风格锚点 v1 固定 45° 俯视 + 东西贯通拱桥 + 零暗角） ---
	world.player.teleport_meters(Vector2(-22.5, 41.0))
	if world.player.rig != null:
		world.player.rig.rotation_degrees.y = -90.0 # 面朝东桥头，直连东西两岸
	world.camera_rig.apply_renderer_profile() # 恢复轻量 5-tap 移轴层（零暗角）
	world.camera_rig.set_shot_preset(Vector3(-18.5, 0.8, 40.5), 45.0, -10.0, 28.5, 28.0)
	await _save_shot(out_dir.path_join("shot_02_jiangnan_overview.png"))

	# --- 必拍图 3：苍梧演武场 20 人红蓝同屏可读性（45° 俯视 + 提亮红蓝队色 + 菱形/三角形状队标） ---
	world.switch_realm("cangwu")
	world.player.teleport_meters(Vector2(30.0, 25.0))
	if world.player.rig != null:
		world.player.rig.rotation_degrees.y = 0.0
	var spawned := world.spawn_arena_crowd_preview(Vector2(30.0, 18.0))
	print("ARENA_CROWD_SPAWNED count=%d" % spawned)
	world.camera_rig.apply_renderer_profile()
	world.camera_rig.set_shot_preset(Vector3(30.0, 0.8, 18.0), 45.0, 0.0, 31.0, 28.0)
	await _save_shot(out_dir.path_join("shot_03_arena_crowd_20.png"))

	print("REVIEW_SHOTS_SAVED dir=%s" % out_dir)
	main_inst.queue_free()
	await process_frame
	quit(0)

func _save_shot(abs_path: String) -> void:
	for _f in 5:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if img == null or img.is_empty():
		push_error("capture_review_shots: empty viewport image for %s" % abs_path)
		return
	var err := img.save_png(abs_path)
	if err != OK:
		push_error("capture_review_shots: save_png failed (%d) for %s" % [err, abs_path])
	else:
		print("SAVED_SHOT %s (%dx%d)" % [abs_path, img.get_width(), img.get_height()])
