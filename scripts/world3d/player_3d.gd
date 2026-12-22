class_name Player3D
extends CharacterBody3D
## 《山河剑行》3D+HD-2D 主角控制器（CharacterBody3D + Jolt Physics 3D）：
## - 全程在 _physics_process 中以 move_and_slide() 驱动碰撞与移动，禁止 position += 跳碰；
## - 内部搭载 5 槽位模块化 CharacterRig3D（支持换装与两段式卡通+墨线描边）；
## - 实时同步米制坐标至 GameState.player_position (x, 0, z)，100% 兼容原有存档。

const MOVE_SPEED := 7.2          # 常规步速（米/秒）[PLACEHOLDER · 需 30 分钟手感测试校准]
const DASH_SPEED := 15.8         # 踏风轻功瞬步速度（米/秒）[PLACEHOLDER]
const DASH_DURATION := 0.24      # 瞬步持续时间（秒）
const DASH_COOLDOWN := 0.72      # 瞬步调息冷却（秒）
const GRAVITY := 22.0            # 重力加速度（米/秒²）
const WORLD_HALF_M := 118.0      # 240m 开放世界安全半宽

var rig: CharacterRig3D
var active: bool = true
var sync_save_position := true
var camera_yaw := 0.0
var joystick_input: Vector2 = Vector2.ZERO
var facing: int = 0              # 8 方向编码（供 MapView 朝向箭头复用）

var _dash_timer: float = 0.0
var _dash_cd: float = 0.0
var _dash_dir: Vector3 = Vector3(0.0, 0.0, -1.0)
var _attack_timer: float = 0.0
var _last_dir: Vector3 = Vector3(0.0, 0.0, -1.0)
var _sync_acc: float = 0.0

func _ready() -> void:
	collision_layer = 1          # layer_1: player
	collision_mask = 2 | 4       # layer_2: world + layer_3: npc
	floor_max_angle = deg_to_rad(46.0)
	floor_snap_length = 0.35     # 顺滑贴合拱桥上下坡道，防止下坡小跳
	if get_node_or_null("CollisionShape3D") == null:
		var col := CollisionShape3D.new()
		col.name = "CollisionShape3D"
		var cap := CapsuleShape3D.new()
		cap.radius = 0.36
		cap.height = 1.72
		col.shape = cap
		col.position = Vector3(0.0, 0.86, 0.0)
		add_child(col)
	rig = get_node_or_null("CharacterRig3D") as CharacterRig3D
	if rig == null:
		rig = CharacterRig3D.new()
		rig.name = "CharacterRig3D"
		add_child(rig)
	rig.rotation.y = PI

func set_active(enabled: bool) -> void:
	active = enabled
	if not active:
		velocity.x = 0.0
		velocity.z = 0.0

func set_joystick_input(v: Vector2) -> void:
	joystick_input = v

func is_dashing() -> bool:
	return _dash_timer > 0.0

func trigger_dash() -> bool:
	if not active or _dash_cd > 0.0:
		return false
	_dash_timer = DASH_DURATION
	_dash_cd = DASH_COOLDOWN
	var inp := _read_move_dir()
	_dash_dir = inp if inp.length_squared() > 0.01 else _last_dir
	return true

func trigger_attack_visual() -> void:
	if not active:
		return
	_attack_timer = CharacterRig3D.CUT_DURATION

func teleport_meters(pos_m: Vector2) -> void:
	var cx := clampf(pos_m.x, -WORLD_HALF_M, WORLD_HALF_M)
	var cz := clampf(pos_m.y, -WORLD_HALF_M, WORLD_HALF_M)
	global_position = Vector3(cx, 0.05, cz)
	velocity = Vector3.ZERO
	_sync_gamestate_position()

func get_position_meters() -> Vector2:
	return Vector2(global_position.x, global_position.z)

func _read_move_dir() -> Vector3:
	var ix := Input.get_action_strength("move_right") - Input.get_action_strength("move_left")
	var iz := Input.get_action_strength("move_down") - Input.get_action_strength("move_up")
	var v := Vector2(ix, iz)
	if joystick_input.length_squared() > 0.04:
		v = joystick_input
	if v.length_squared() < 0.01:
		return Vector3.ZERO
	v = v.normalized()
	return Vector3(v.x, 0.0, v.y).rotated(Vector3.UP,camera_yaw)

func _physics_process(delta: float) -> void:
	if _dash_cd > 0.0:
		_dash_cd = maxf(0.0, _dash_cd - delta)
	if is_dashing():
		_dash_timer = maxf(0.0, _dash_timer - delta)
	if _attack_timer > 0.0:
		_attack_timer = maxf(0.0, _attack_timer - delta)

	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	else:
		velocity.y = minf(velocity.y, 0.0)

	var horiz := Vector3.ZERO
	if active:
		if is_dashing():
			horiz = _dash_dir * DASH_SPEED
		else:
			var move_dir := _read_move_dir()
			if move_dir.length_squared() > 0.01:
				_last_dir = move_dir
				horiz = move_dir * MOVE_SPEED
	velocity.x = horiz.x
	velocity.z = horiz.z

	move_and_slide()

	# 防止任何外力推落边界
	if absf(global_position.x) > WORLD_HALF_M or absf(global_position.z) > WORLD_HALF_M:
		global_position.x = clampf(global_position.x, -WORLD_HALF_M, WORLD_HALF_M)
		global_position.z = clampf(global_position.z, -WORLD_HALF_M, WORLD_HALF_M)
	if global_position.y < -2.0:
		global_position.y = 0.05
		velocity.y = 0.0

	# 平滑转向朝向移动方向（-Z 为角色正前）
	if rig != null and horiz.length_squared() > 0.04:
		var target_yaw := atan2(-horiz.x, -horiz.z)
		rig.rotation.y = lerp_angle(rig.rotation.y, target_yaw, clampf(delta * 14.0, 0.0, 1.0))
		facing = int(roundi(atan2(horiz.x, horiz.z) / (PI * 0.25))) & 7

	if rig != null:
		rig.update_motion(delta, Vector2(velocity.x, velocity.z).length(), is_dashing(), _attack_timer)

	_sync_acc += delta
	if _sync_acc >= 0.10 or horiz.length_squared() > 0.04:
		_sync_acc = 0.0
		_sync_gamestate_position()

func _sync_gamestate_position() -> void:
	if not sync_save_position:
		return
	var gs := get_node_or_null("/root/GameState")
	if gs != null:
		gs.set("player_position", Vector3(global_position.x, 0.0, global_position.z))
