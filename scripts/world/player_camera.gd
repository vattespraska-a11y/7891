class_name PlayerCamera
extends Camera3D
## 自由第三人称鼠标轨道跟随相机（支持 360° 水平 + 俯仰自由视角）。
## 桌面端：
## - 探索态自动进入鼠标自由转视角（无需按住按键）；按住 Alt 临时唤出指针，Tab/Esc 切换指针，点画面恢复。
## - 指针可见时亦支持右键/中键拖动旋转；滚轮随时缩放（近身越肩 2.8m ～ 山河远眺 18m）。
## - V 切换三档机位预设（武侠跟拍 / 近身越肩 / 山河远眺），C 复位至角色背后。
## 移动端：右半屏单指滑动旋转，双指捏合缩放，带地形/建筑射线防穿墙。
## 保留 --pitch= / --dist= / --fov= / --yaw= / --look= 供自动化截图与验收使用。

signal preset_changed(label: String)
signal mouse_look_changed(captured: bool)

const DEFAULT_PITCH := -20.0
const DEFAULT_DISTANCE := 7.8
const DEFAULT_FOV := 46.0
const DEFAULT_YAW := 0.0
const DEFAULT_LOOK_HEIGHT := 1.25
const DAMPING_SECONDS := 0.10
const ORBIT_SMOOTH_SPEED := 16.0
const MIN_PITCH_DEG := -72.0
const MAX_PITCH_DEG := 18.0
const MIN_DISTANCE := 2.8
const MAX_DISTANCE := 18.0
const MIN_COLLISION_DISTANCE := 1.5
const MIN_GROUND_CLEARANCE := 0.38
const MOUSE_SENSITIVITY := 0.22
const DRAG_SENSITIVITY := 0.28
const TOUCH_SENSITIVITY := 0.26
const ZOOM_STEP := 0.9

const VIEW_PRESETS: Array[Dictionary] = [
	{"label": "武侠跟拍", "pitch": -20.0, "dist": 7.8, "fov": 46.0, "look": 1.25},
	{"label": "近身越肩", "pitch": -10.0, "dist": 4.2, "fov": 50.0, "look": 1.40},
	{"label": "山河远眺", "pitch": -36.0, "dist": 13.5, "fov": 42.0, "look": 1.10},
]

var target: Node3D
var pitch_deg := DEFAULT_PITCH
var yaw_deg := DEFAULT_YAW
var distance := DEFAULT_DISTANCE
var fov_deg := DEFAULT_FOV
var offset := Vector3.ZERO
var look_height := DEFAULT_LOOK_HEIGHT
var smoothing := 1.0 / DAMPING_SECONDS
var orbit_enabled := true:
	set(v):
		orbit_enabled = v
		if not orbit_enabled:
			_right_dragging = false
			_alt_held = false
			_touch_points.clear()
			_prev_pinch_dist = -1.0
		_sync_mouse_capture()

var _target_pitch_deg := DEFAULT_PITCH
var _target_yaw_deg := DEFAULT_YAW
var _target_distance := DEFAULT_DISTANCE
var _target_fov_deg := DEFAULT_FOV
var _target_look_height := DEFAULT_LOOK_HEIGHT
var _preset_idx := 0
var _right_dragging := false
var _alt_held := false
var _user_cursor_unlocked := false
var _mouse_captured := false
var _touch_points: Dictionary = {}
var _prev_pinch_dist := -1.0
var _shake_amp := 0.0
var _shake_t := 0.0
var _fov_boost := 0.0
var _capture_cli := false

func add_shake(amount: float) -> void:
	_shake_amp = maxf(_shake_amp, clampf(amount, 0.0, 0.6))

func is_mouse_captured() -> bool:
	return _mouse_captured

func set_cursor_unlocked(unlocked: bool) -> void:
	_user_cursor_unlocked = unlocked
	_sync_mouse_capture()

func _ready() -> void:
	projection = Camera3D.PROJECTION_PERSPECTIVE
	near = 0.15
	far = 220.0
	keep_aspect = Camera3D.KEEP_HEIGHT
	current = true
	_apply_cli_overrides()
	_target_pitch_deg = pitch_deg
	_target_yaw_deg = yaw_deg
	_target_distance = distance
	_target_fov_deg = fov_deg
	_target_look_height = look_height
	_apply_values()
	_sync_mouse_capture.call_deferred()

func _exit_tree() -> void:
	if _mouse_captured:
		_release_mouse_if_captured()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_alt_held = false
		_right_dragging = false
		_user_cursor_unlocked = true
		_release_mouse_if_captured()

func _apply_cli_overrides() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--capture="):
			_capture_cli = true
		elif arg.begins_with("--pitch="):
			pitch_deg = float(arg.trim_prefix("--pitch="))
		elif arg.begins_with("--dist="):
			distance = float(arg.trim_prefix("--dist="))
		elif arg.begins_with("--fov="):
			fov_deg = float(arg.trim_prefix("--fov="))
		elif arg.begins_with("--look="):
			look_height = float(arg.trim_prefix("--look="))
		elif arg.begins_with("--yaw="):
			yaw_deg = float(arg.trim_prefix("--yaw="))

func _can_capture_mouse() -> bool:
	if not orbit_enabled or not current or not is_inside_tree():
		return false
	var gs := get_node_or_null("/root/GameState")
	var mobile_ui := gs != null and gs.has_method("is_mobile_ui") and bool(gs.call("is_mobile_ui"))
	if _capture_cli or OS.has_feature("mobile") or mobile_ui:
		return false
	if DisplayServer.get_name() == "headless":
		return false
	return true

func _release_mouse_if_captured() -> void:
	if DisplayServer.get_name() != "headless" and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if _mouse_captured:
		_mouse_captured = false
		mouse_look_changed.emit(false)

func _sync_mouse_capture() -> void:
	if not is_inside_tree():
		return
	var want_capture := _can_capture_mouse() and not _alt_held and not _user_cursor_unlocked
	if want_capture:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		if not _mouse_captured:
			_mouse_captured = true
			mouse_look_changed.emit(true)
	else:
		if _mouse_captured or (current and not orbit_enabled and DisplayServer.get_name() != "headless" and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED):
			_release_mouse_if_captured()

func configure(pitch_value: float, distance_value: float, fov_value: float = -1.0,
		look_value: float = -1.0, yaw_value: float = 9999.0) -> void:
	pitch_deg = pitch_value
	distance = distance_value
	if fov_value > 0.0:
		fov_deg = fov_value
	if look_value > 0.0:
		look_height = look_value
	if yaw_value < 9000.0:
		yaw_deg = yaw_value
	_target_pitch_deg = pitch_deg
	_target_yaw_deg = yaw_deg
	_target_distance = distance
	_target_fov_deg = fov_deg
	_target_look_height = look_height
	_apply_values()
	snap()

func cycle_view_preset() -> String:
	_preset_idx = (_preset_idx + 1) % VIEW_PRESETS.size()
	var p: Dictionary = VIEW_PRESETS[_preset_idx]
	_target_pitch_deg = float(p["pitch"])
	_target_distance = float(p["dist"])
	_target_fov_deg = float(p["fov"])
	_target_look_height = float(p["look"])
	var label := str(p["label"])
	preset_changed.emit(label)
	return label

func reset_orbit(face_behind_target: bool = true) -> void:
	_preset_idx = 0
	var p: Dictionary = VIEW_PRESETS[0]
	_target_pitch_deg = float(p["pitch"])
	_target_distance = float(p["dist"])
	_target_fov_deg = float(p["fov"])
	_target_look_height = float(p["look"])
	if face_behind_target and target != null and target.get("facing") != null:
		# facing * 45° 为角色面向方向，相机位于其后方即 +180°
		var face_idx := int(target.get("facing"))
		_target_yaw_deg = float(face_idx) * 45.0 + 180.0
	else:
		_target_yaw_deg = DEFAULT_YAW

func _apply_values() -> void:
	fov = fov_deg
	offset = _offset_for(pitch_deg, distance, yaw_deg)

## 计算目标到相机的轨道偏移：pitch < 0 为俯视（相机在上方），pitch > 0 为仰视（望向飞檐/天空）。
func _offset_for(pitch_value: float, distance_value: float, yaw_value: float = 0.0) -> Vector3:
	var elev := deg_to_rad(-pitch_value)
	var y := deg_to_rad(yaw_value)
	var horiz := cos(elev) * distance_value
	return Vector3(sin(y) * horiz, sin(elev) * distance_value, cos(y) * horiz)

## 返回相机望向目标的水平前向单位向量（供玩家移动对齐视角）。
func get_planar_forward() -> Vector3:
	var y := deg_to_rad(yaw_deg)
	var fwd := Vector3(-sin(y), 0.0, -cos(y))
	return fwd.normalized() if fwd.length_squared() > 0.0001 else Vector3.FORWARD

## 返回相机水平右向单位向量。
func get_planar_right() -> Vector3:
	var fwd := get_planar_forward()
	return Vector3(-fwd.z, 0.0, fwd.x).normalized()

func apply_mouse_delta(relative: Vector2, sensitivity: float = MOUSE_SENSITIVITY) -> void:
	_target_yaw_deg -= relative.x * sensitivity
	_target_pitch_deg = clampf(_target_pitch_deg - relative.y * sensitivity, MIN_PITCH_DEG, MAX_PITCH_DEG)

func _input(event: InputEvent) -> void:
	if not orbit_enabled or not current:
		return
	# Alt 按住临时唤出鼠标指针、松开恢复自由视角（需在 _input 捕获，避免悬停按钮时漏掉松键）
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.physical_keycode == KEY_ALT:
			if ke.pressed and not ke.echo:
				_alt_held = true
				_sync_mouse_capture()
			elif not ke.pressed:
				_alt_held = false
				_sync_mouse_capture()
	# 自由鼠标锁视角下，无论鼠标处于屏幕何处均直接驱动相机旋转
	elif event is InputEventMouseMotion and _mouse_captured:
		var mm := event as InputEventMouseMotion
		apply_mouse_delta(mm.relative, MOUSE_SENSITIVITY)
		get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if not orbit_enabled or not current:
		_right_dragging = false
		_touch_points.clear()
		_prev_pinch_dist = -1.0
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and not _mouse_captured and _can_capture_mouse() and not _alt_held:
			# 点 3D 空白画面重新进入自由视角，避免本次点击误触发挥剑
			_user_cursor_unlocked = false
			_sync_mouse_capture()
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
			_right_dragging = mb.pressed
			get_viewport().set_input_as_handled()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_target_distance = clampf(_target_distance - ZOOM_STEP, MIN_DISTANCE, MAX_DISTANCE)
			get_viewport().set_input_as_handled()
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_target_distance = clampf(_target_distance + ZOOM_STEP, MIN_DISTANCE, MAX_DISTANCE)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _right_dragging:
		var mm := event as InputEventMouseMotion
		apply_mouse_delta(mm.relative, DRAG_SENSITIVITY)
		get_viewport().set_input_as_handled()
	elif event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo:
			if ke.physical_keycode == KEY_V:
				cycle_view_preset()
				get_viewport().set_input_as_handled()
			elif ke.physical_keycode == KEY_C:
				reset_orbit(true)
				get_viewport().set_input_as_handled()
			elif ke.physical_keycode == KEY_TAB and _can_capture_mouse():
				_user_cursor_unlocked = not _user_cursor_unlocked
				_sync_mouse_capture()
				get_viewport().set_input_as_handled()
			elif ke.physical_keycode == KEY_ESCAPE and _mouse_captured:
				_user_cursor_unlocked = true
				_sync_mouse_capture()
				get_viewport().set_input_as_handled()
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		var vp_w := get_viewport().get_visible_rect().size.x
		if st.pressed:
			# 避开左侧虚拟摇杆区域，仅接收右半屏或双指第二触点
			if st.position.x >= vp_w * 0.42 or _touch_points.size() >= 1:
				_touch_points[st.index] = st.position
		else:
			_touch_points.erase(st.index)
		_prev_pinch_dist = _current_pinch_distance()
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if not _touch_points.has(sd.index):
			return
		_touch_points[sd.index] = sd.position
		if _touch_points.size() == 1:
			apply_mouse_delta(sd.relative, TOUCH_SENSITIVITY)
			get_viewport().set_input_as_handled()
		elif _touch_points.size() >= 2:
			var cur_dist := _current_pinch_distance()
			if _prev_pinch_dist > 1.0 and cur_dist > 1.0:
				var delta_px := cur_dist - _prev_pinch_dist
				_target_distance = clampf(_target_distance - delta_px * 0.03, MIN_DISTANCE, MAX_DISTANCE)
			_prev_pinch_dist = cur_dist
			get_viewport().set_input_as_handled()

func _current_pinch_distance() -> float:
	if _touch_points.size() < 2:
		return -1.0
	var keys := _touch_points.keys()
	var a: Vector2 = _touch_points[keys[0]]
	var b: Vector2 = _touch_points[keys[1]]
	return a.distance_to(b)

func _process(delta: float) -> void:
	if target == null:
		return
	var ot := clampf(delta * ORBIT_SMOOTH_SPEED, 0.0, 1.0)
	yaw_deg = lerpf(yaw_deg, _target_yaw_deg, ot)
	pitch_deg = lerpf(pitch_deg, _target_pitch_deg, ot)
	distance = lerpf(distance, _target_distance, ot)
	fov_deg = lerpf(fov_deg, _target_fov_deg, ot)
	look_height = lerpf(look_height, _target_look_height, ot)
	offset = _offset_for(pitch_deg, distance, yaw_deg)

	var want_boost := 0.0
	if target is ExplorerPlayer:
		var ep := target as ExplorerPlayer
		if ep.is_dashing():
			want_boost = 4.5
		elif ep.sprinting:
			want_boost = 2.0
	_fov_boost = lerpf(_fov_boost, want_boost, clampf(delta * 7.0, 0.0, 1.0))
	fov = fov_deg + _fov_boost

	var pivot := target.global_position + Vector3(0.0, look_height, 0.0)
	var desired := pivot + offset
	desired.y = maxf(desired.y, target.global_position.y + MIN_GROUND_CLEARANCE)
	desired = _resolve_collision(pivot, desired)
	if _shake_amp > 0.002:
		_shake_t += delta * 42.0
		desired += Vector3(sin(_shake_t) * _shake_amp, cos(_shake_t * 1.3) * _shake_amp * 0.6, 0.0)
		_shake_amp = maxf(0.0, _shake_amp - delta * 1.8)
	var t := 1.0 - exp(-delta / DAMPING_SECONDS)
	global_position = global_position.lerp(desired, t)
	look_at(pivot, Vector3.UP)

## 射线防穿墙：从角色注视点向理想机位探测物理层 1，命中地形/建筑时前移相机。
func _resolve_collision(pivot: Vector3, desired: Vector3) -> Vector3:
	if not is_inside_tree():
		return desired
	var w3d := get_world_3d()
	if w3d == null:
		return desired
	var space := w3d.direct_space_state
	if space == null:
		return desired
	var dir := desired - pivot
	var dist := dir.length()
	if dist < 0.1:
		return desired
	var query := PhysicsRayQueryParameters3D.create(pivot, desired, 1)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return desired
	var hit_pos: Vector3 = hit["position"]
	var safe_dist := maxf(MIN_COLLISION_DISTANCE, pivot.distance_to(hit_pos) - 0.35)
	if safe_dist < dist:
		return pivot + dir.normalized() * safe_dist
	return desired

func snap() -> void:
	if target == null:
		return
	offset = _offset_for(pitch_deg, distance, yaw_deg)
	var pivot := target.global_position + Vector3(0.0, look_height, 0.0)
	var desired := pivot + offset
	desired.y = maxf(desired.y, target.global_position.y + MIN_GROUND_CLEARANCE)
	global_position = _resolve_collision(pivot, desired)
	look_at(pivot, Vector3.UP)

## 用于验收打印：1.70m 人物在屏幕上的像素高度。
func player_screen_height_px() -> float:
	if target == null:
		return 0.0
	var a := unproject_position(target.global_position)
	var b := unproject_position(target.global_position + Vector3(0.0, 1.70, 0.0))
	return absf(a.y - b.y)
