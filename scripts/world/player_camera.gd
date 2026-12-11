class_name PlayerCamera
extends Camera3D
## 自由轨道跟随相机（兼容原 HD-2.5D 默认机位：pitch -28°、FOV 36、距 11.5m）。
## 支持桌面鼠标右键/中键拖动 360° 旋转、滚轮缩放、R 复位；
## 支持移动端右半屏单指滑动旋转与双指捏合缩放，带地形/建筑防穿墙。
## 仍保留 --pitch= / --dist= / --fov= 仅用于 A/B 截图与自动化验收。

const DEFAULT_PITCH := -28.0
const DEFAULT_DISTANCE := 11.5
const DEFAULT_FOV := 36.0
const DEFAULT_YAW := 0.0
const DAMPING_SECONDS := 0.12
const ORBIT_SMOOTH_SPEED := 14.0
const MIN_PITCH_DEG := -68.0
const MAX_PITCH_DEG := -8.0
const MIN_DISTANCE := 4.2
const MAX_DISTANCE := 18.0
const MIN_COLLISION_DISTANCE := 1.8
const MOUSE_SENSITIVITY := 0.24
const TOUCH_SENSITIVITY := 0.26
const ZOOM_STEP := 1.1

var target: Node3D
var pitch_deg := DEFAULT_PITCH
var yaw_deg := DEFAULT_YAW
var distance := DEFAULT_DISTANCE
var fov_deg := DEFAULT_FOV
var offset := Vector3.ZERO
var look_height := 1.05
var smoothing := 1.0 / DAMPING_SECONDS
var orbit_enabled := true

var _target_pitch_deg := DEFAULT_PITCH
var _target_yaw_deg := DEFAULT_YAW
var _target_distance := DEFAULT_DISTANCE
var _right_dragging := false
var _touch_points: Dictionary = {}
var _prev_pinch_dist := -1.0
var _shake_amp := 0.0
var _shake_t := 0.0
var _fov_boost := 0.0

func add_shake(amount: float) -> void:
	_shake_amp = maxf(_shake_amp, clampf(amount, 0.0, 0.6))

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
	_apply_values()

func _apply_cli_overrides() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--pitch="):
			pitch_deg = float(arg.trim_prefix("--pitch="))
		elif arg.begins_with("--dist="):
			distance = float(arg.trim_prefix("--dist="))
		elif arg.begins_with("--fov="):
			fov_deg = float(arg.trim_prefix("--fov="))
		elif arg.begins_with("--look="):
			look_height = float(arg.trim_prefix("--look="))
		elif arg.begins_with("--yaw="):
			yaw_deg = float(arg.trim_prefix("--yaw="))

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
	_apply_values()
	snap()

func reset_orbit(face_behind_target: bool = false) -> void:
	_target_pitch_deg = DEFAULT_PITCH
	_target_distance = DEFAULT_DISTANCE
	if face_behind_target and target != null and target.get("facing") != null:
		# facing * 45° 为角色面向方向，相机位于其后方即 +180°
		var face_idx := int(target.get("facing"))
		_target_yaw_deg = float(face_idx) * 45.0 + 180.0
	else:
		_target_yaw_deg = DEFAULT_YAW

func _apply_values() -> void:
	fov = fov_deg
	offset = _offset_for(pitch_deg, distance, yaw_deg)

func _offset_for(pitch_value: float, distance_value: float, yaw_value: float = 0.0) -> Vector3:
	var p := deg_to_rad(absf(pitch_value))
	var y := deg_to_rad(yaw_value)
	var horiz := cos(p) * distance_value
	return Vector3(sin(y) * horiz, sin(p) * distance_value, cos(y) * horiz)

## 返回相机望向目标的水平前向单位向量（供玩家移动对齐视角）。
func get_planar_forward() -> Vector3:
	var y := deg_to_rad(yaw_deg)
	var fwd := Vector3(-sin(y), 0.0, -cos(y))
	return fwd.normalized() if fwd.length_squared() > 0.0001 else Vector3.FORWARD

## 返回相机水平右向单位向量。
func get_planar_right() -> Vector3:
	var fwd := get_planar_forward()
	return Vector3(-fwd.z, 0.0, fwd.x).normalized()

func _unhandled_input(event: InputEvent) -> void:
	if not orbit_enabled or not current:
		_right_dragging = false
		_touch_points.clear()
		_prev_pinch_dist = -1.0
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT or mb.button_index == MOUSE_BUTTON_MIDDLE:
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
		_target_yaw_deg -= mm.relative.x * MOUSE_SENSITIVITY
		_target_pitch_deg = clampf(_target_pitch_deg - mm.relative.y * MOUSE_SENSITIVITY, MIN_PITCH_DEG, MAX_PITCH_DEG)
		get_viewport().set_input_as_handled()
	elif event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and ke.physical_keycode == KEY_R:
			reset_orbit(false)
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
			_target_yaw_deg -= sd.relative.x * TOUCH_SENSITIVITY
			_target_pitch_deg = clampf(_target_pitch_deg - sd.relative.y * TOUCH_SENSITIVITY, MIN_PITCH_DEG, MAX_PITCH_DEG)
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
	var desired := target.global_position + offset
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
	global_position = _resolve_collision(pivot, target.global_position + offset)
	look_at(pivot, Vector3.UP)

## 用于验收打印：1.70m 人物在屏幕上的像素高度。
func player_screen_height_px() -> float:
	if target == null:
		return 0.0
	var a := unproject_position(target.global_position)
	var b := unproject_position(target.global_position + Vector3(0.0, 1.70, 0.0))
	return absf(a.y - b.y)
