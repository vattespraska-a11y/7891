class_name Hd2dCameraRig
extends Node3D
## 《山河剑行》HD-2D 固定俯视角推拉相机 + 动态移轴景深 + 三渲染器自适应降级控制器。
## 设计依据（对应《武侠MMO_画面风格提示词.md》第四节）：
## - 固定俯角 42° [PLACEHOLDER]：兼顾江南水乡 30° 建筑纵深感与演武场 45° 多人同屏可读性；
## - 窄视场角 FOV 28° [PLACEHOLDER]：长焦压缩透视畸变，让移轴景深的清晰焦带近乎平行于地面；
## - 景深以主角到相机实时距离 d 为中心动态锁定，保证主角始终处于最锐利焦平面；
## - 自动识别 Forward+ / Mobile / GL Compatibility：
##     * Forward+：完整 CameraAttributesPractical 移轴近/远景深；
##     * Mobile：启用轻量景深（降低 blur_amount 控 GPU 填充率，可运行时关闭）；
##     * GL Compatibility：关闭无效果的硬件景深，切换 CanvasItem 5-tap 轻量移轴+墨韵暗角层。

@export_range(25.0, 58.0, 0.5) var pitch_deg: float = 45.0
@export_range(-180.0, 180.0, 1.0) var yaw_deg: float = 0.0
@export_range(18.0, 50.0, 0.5) var fov_deg: float = 28.0
@export_range(7.0, 36.0, 0.5) var zoom_distance: float = 15.0
@export_range(6.0, 20.0, 0.5) var min_zoom: float = 7.5
@export_range(18.0, 42.0, 0.5) var max_zoom: float = 34.0
@export_range(2.0, 18.0, 0.5) var follow_rate: float = 8.5

## 景深参数（围绕主角距离 d 的前后清晰带宽度，单位：米）[PLACEHOLDER · 需 1080p 与手机实机验证]
@export_range(1.5, 12.0, 0.5) var dof_near_offset: float = 5.2
@export_range(2.0, 18.0, 0.5) var dof_far_offset: float = 7.5
@export_range(0.01, 0.25, 0.005) var dof_blur_amount_forward: float = 0.075
@export_range(0.01, 0.25, 0.005) var dof_blur_amount_mobile: float = 0.045

var camera: Camera3D
var camera_attributes: CameraAttributesPractical
var target: Node3D = null
var compat_tiltshift_node: CanvasItem = null
var active_renderer: String = ""
var using_hardware_dof: bool = false
var _manual_override: bool = false
var shoulder := false
var _top := Vector4.ZERO
var _wall_ratio := 1.0
var _saved_view := Vector4.ZERO
var _view_origin := Vector3.ZERO

func toggle_shoulder() -> void:
	view_canal(false)
	shoulder = not shoulder
	if shoulder:
		_top = Vector4(pitch_deg,yaw_deg,zoom_distance,fov_deg)
		pitch_deg = 12.0
		yaw_deg = 0
		if target is Player3D:
			yaw_deg = rad_to_deg(target.rig.rotation.y)
			target.camera_yaw = deg_to_rad(yaw_deg)
		zoom_distance = 3.65
		fov_deg = 52
	else:
		pitch_deg = _top.x
		yaw_deg = _top.y
		zoom_distance = _top.z
		fov_deg = _top.w
		if target is Player3D:
			target.camera_yaw = 0.0
	camera.fov = fov_deg
	camera.near = 0.08 if shoulder else 0.5
	_wall_ratio = 1.0
	snap_to_target()

func _aim() -> Vector3:
	if shoulder:
		return Vector3.UP*1.39 + Vector3.RIGHT.rotated(Vector3.UP,deg_to_rad(yaw_deg))*0.48
	return Vector3.UP

func _physics_process(_delta: float) -> void:
	if not shoulder or _manual_override or not is_instance_valid(target):
		return
	var origin := target.global_position+Vector3.UP*1.39
	var desired := target.global_position+_aim()+_boom()
	var ray := PhysicsRayQueryParameters3D.create(origin,desired,2)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	_wall_ratio = 1.0 if hit.is_empty() else clampf((origin.distance_to(hit.position)-0.25)/origin.distance_to(desired),0.04,1.0)

func view_canal(enabled: bool) -> void:
	if enabled and _saved_view == Vector4.ZERO:
		_saved_view = Vector4(pitch_deg,yaw_deg,zoom_distance,fov_deg)
		_view_origin = target.global_position
		set_shot_preset(Vector3(-15.5,2.05,40.5),3.5,-4,17.0,33)
	elif not enabled and _saved_view != Vector4.ZERO:
		pitch_deg = _saved_view.x
		yaw_deg = _saved_view.y
		zoom_distance = _saved_view.z
		fov_deg = _saved_view.w
		camera.fov = fov_deg
		_saved_view = Vector4.ZERO
		snap_to_target()

func _ready() -> void:
	# 相机每渲染帧平滑跟随插值后的主角位置，关闭自身物理插值以避免与 90/120Hz 手机屏抖动冲突
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	camera = Camera3D.new()
	camera.name = "HD2DCamera3D"
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	camera.fov = fov_deg
	camera.near = 0.5
	camera.far = 240.0
	camera.current = true
	add_child(camera)

	camera_attributes = CameraAttributesPractical.new()
	camera_attributes.dof_blur_far_transition = 10.0
	camera_attributes.dof_blur_near_transition = 4.5
	camera.attributes = camera_attributes

	apply_renderer_profile()
	_apply_camera_transform(global_position, true)

func detect_renderer_method() -> String:
	var rs_method := ""
	if RenderingServer.has_method("get_current_rendering_method"):
		rs_method = str(RenderingServer.call("get_current_rendering_method"))
	if rs_method == "":
		rs_method = str(ProjectSettings.get_setting("rendering/renderer/rendering_method", "forward_plus"))
	return rs_method.to_lower()

func apply_renderer_profile(forced_method: String = "") -> void:
	active_renderer = forced_method.to_lower() if forced_method != "" else detect_renderer_method()
	if active_renderer == "gl_compatibility" or active_renderer == "compatibility" or active_renderer == "dummy" or active_renderer == "mobile":
		# Mobile 与 GL Compatibility 统一采用轻量 5-tap 移轴层（省去移动端高代价硬件散景全屏 Pass，稳帧不卡顿）
		using_hardware_dof = false
		if camera_attributes != null:
			camera_attributes.dof_blur_far_enabled = false
			camera_attributes.dof_blur_near_enabled = false
		if compat_tiltshift_node != null:
			compat_tiltshift_node.visible = true
	else:
		# PC Forward+ 完整硬件移轴景深
		using_hardware_dof = true
		if camera_attributes != null:
			camera_attributes.dof_blur_far_enabled = true
			camera_attributes.dof_blur_near_enabled = true
			camera_attributes.dof_blur_amount = dof_blur_amount_forward
		if compat_tiltshift_node != null:
			compat_tiltshift_node.visible = false

func bind_compat_overlay(overlay: CanvasItem) -> void:
	compat_tiltshift_node = overlay
	apply_renderer_profile(active_renderer)

func set_zoom(dist: float) -> void:
	zoom_distance = clampf(dist,2.0,6.0) if shoulder else clampf(dist,min_zoom,max_zoom)
	if not _manual_override:
		_update_dof_focus()

func adjust_zoom(delta_dist: float) -> void:
	set_zoom(zoom_distance + delta_dist)

func snap_to_target() -> void:
	_manual_override = false
	if target != null and is_instance_valid(target):
		global_position = target.global_position + _aim()
	_apply_camera_transform(global_position, true)

## 用于评审必拍三图 / 剧情特写快速切机位
func set_shot_preset(focus_world: Vector3, pitch: float, yaw: float, dist: float, custom_fov: float = 28.0) -> void:
	_manual_override = true
	pitch_deg = pitch
	yaw_deg = yaw
	zoom_distance = clampf(dist, 3.2, 60.0)
	fov_deg = custom_fov
	if camera != null:
		camera.fov = fov_deg
	global_position = focus_world
	_apply_camera_transform(global_position, true)

func release_shot_preset() -> void:
	_manual_override = false

func _unhandled_input(event: InputEvent) -> void:
	if _manual_override:
		return
	if shoulder and event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		yaw_deg = wrapf(yaw_deg-event.relative.x*0.18,-180,180)
		pitch_deg = clampf(pitch_deg+event.relative.y*0.12,-8,52)
		if target is Player3D:
			target.camera_yaw = deg_to_rad(yaw_deg)
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			adjust_zoom(-1.8)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			adjust_zoom(1.8)

func _process(delta: float) -> void:
	if _saved_view != Vector4.ZERO and target.global_position.distance_to(_view_origin)>0.35:
		view_canal(false)
	if _manual_override:
		return
	if target != null and is_instance_valid(target):
		# 读取物理插值后的位置，彻底消除 60Hz 物理步进与 90/120Hz 手机刷新率不同步导致的“卡一卡”
		var tgt_origin := target.get_global_transform_interpolated().origin if target.is_inside_tree() else target.global_position
		var goal := tgt_origin + _aim()
		var alpha := 1.0 - exp(-follow_rate * delta)
		global_position = global_position.lerp(goal, alpha)
	_apply_camera_transform(global_position, false, delta)

func _apply_camera_transform(focus_pt: Vector3, snap: bool, delta: float = 0.016) -> void:
	if camera == null:
		return
	var offset := _boom()
	if shoulder and not _manual_override:
		var lateral := _aim()-Vector3.UP*1.39
		offset = (offset+lateral)*_wall_ratio-lateral
		snap = snap or _wall_ratio < 1.0
	if snap:
		camera.position = offset
	else:
		var z_alpha := 1.0 - exp(-12.0 * maxf(delta, 0.001))
		camera.position = camera.position.lerp(offset, z_alpha)
	if camera.is_inside_tree():
		camera.look_at(focus_pt, Vector3.UP)
	else:
		camera.look_at_from_position(focus_pt + offset, focus_pt, Vector3.UP)
	_update_dof_focus()

func _boom() -> Vector3:
	var pr := deg_to_rad(pitch_deg)
	var yr := deg_to_rad(yaw_deg)
	return Vector3(
		sin(yr) * cos(pr),
		sin(pr),
		cos(yr) * cos(pr)
	) * zoom_distance

func _update_dof_focus() -> void:
	if camera == null or camera_attributes == null:
		return
	var d := camera.position.length()
	camera_attributes.dof_blur_near_distance = maxf(1.2, d - dof_near_offset)
	camera_attributes.dof_blur_far_distance = d + dof_far_offset
