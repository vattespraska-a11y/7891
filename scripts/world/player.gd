class_name ExplorerPlayer
extends CharacterBody3D
## 沈砚（探索态）：3D 卡通模型 + 移动/朝向/碰撞。
## 模型/材质/影子/动画由 CharacterModel 统一负责；本脚本只做移动与朝向。

const DIRS: Array[String] = ["down", "downright", "right", "upright", "up", "upleft", "left", "downleft"]
const Sfx := preload("res://scripts/audio/sfx_player.gd")
const BODY_HEIGHT := 1.70
const SPEED := 3.2
const SPRINT_SPEED := 5.5
const DASH_SPEED := 10.6
const DASH_DURATION := 0.24
const DASH_COOLDOWN := 1.10
const GRAVITY := 24.0
const INPUT_DEADZONE := 0.20
const ACCELERATION := 16.0
const DECELERATION := 22.0
const ATTACK_COOLDOWN := 0.36
const COMBO_WINDOW := 1.15
const LUNGE_SPEED := 3.4
const LUNGE_DURATION := 0.14

var active := true
var facing := 0
var moving := false
var sprinting := false
var character: CharacterModel

var _dash_timer := 0.0
var _dash_cd := 0.0
var _dash_dir := Vector2(0.0, -1.0)
var _trail_acc := 0.0
var _sprint_toggled := false
var _attack_cd := 0.0
var _combo_timer := 0.0
var _combo_step := 0
var _lunge_timer := 0.0
var _lunge_dir := Vector2(0.0, 1.0)
var _rust_combat: Object = null
var camera_ref: Node3D = null

func _ready() -> void:
	collision_layer = 2
	collision_mask = 1
	if ClassDB.class_exists(&"ShanheCombatEngine"):
		_rust_combat = ClassDB.instantiate(&"ShanheCombatEngine")
	_build_character()
	_build_collision()
	set_facing(0)

func _build_character() -> void:
	character = CharacterModel.new()
	character.name = "Character"
	character.setup("shenyan", BODY_HEIGHT, Color.WHITE, 0)
	character.set_speed(SPEED)
	add_child(character)

func _build_collision() -> void:
	var shape := CapsuleShape3D.new()
	shape.radius = 0.32
	shape.height = 1.62
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = Vector3(0.0, 0.81, 0.0)
	add_child(col)

func can_dash() -> bool:
	return active and _dash_cd <= 0.0 and _dash_timer <= 0.0

func dash_cooldown_ratio() -> float:
	return clampf(_dash_cd / DASH_COOLDOWN, 0.0, 1.0)

func is_dashing() -> bool:
	return _dash_timer > 0.0

func toggle_sprint() -> bool:
	_sprint_toggled = not _sprint_toggled
	return _sprint_toggled

func trigger_dash() -> bool:
	if not can_dash():
		return false
	var ix := Input.get_action_strength("move_right") - Input.get_action_strength("move_left")
	var iy := Input.get_action_strength("move_down") - Input.get_action_strength("move_up")
	var wish := _to_camera_planar(normalize_move_input(Vector2(ix, iy)))
	if wish.length_squared() > 0.01:
		_dash_dir = wish.normalized()
	else:
		var yaw := float(facing) * PI * 0.25
		_dash_dir = Vector2(sin(yaw), cos(yaw)).normalized()
	_dash_timer = DASH_DURATION
	_dash_cd = DASH_COOLDOWN
	character.set_direction(Vector3(_dash_dir.x, 0.0, _dash_dir.y))
	facing = character.facing
	_spawn_wind_ring(Color(0.76, 0.90, 0.96, 0.65), 0.32, 1.35, 0.28)
	Sfx.play(self, "dash", -7.0, 1.05)
	return true

func play_sense_pulse() -> void:
	_spawn_wind_ring(Color(0.84, 0.74, 0.45, 0.80), 0.45, 9.5, 0.72)
	Sfx.play(self, "pulse", -6.0, 1.0)

func play_heal_aura() -> void:
	_spawn_wind_ring(Color(0.45, 0.88, 0.66, 0.78), 0.35, 1.8, 0.55)
	Sfx.play(self, "heal", -5.0, 1.0)

func can_attack() -> bool:
	return active and _attack_cd <= 0.0 and _dash_timer <= 0.0

func trigger_normal_attack(aim_target: Node3D = null) -> Dictionary:
	if not can_attack():
		return {"ok": false}
	var dir_v2 := Vector2.ZERO
	if aim_target != null and is_instance_valid(aim_target):
		var off := aim_target.global_position - global_position
		off.y = 0.0
		if off.length_squared() > 0.01:
			dir_v2 = Vector2(off.x, off.z).normalized()
	if dir_v2.length_squared() <= 0.01:
		var ix := Input.get_action_strength("move_right") - Input.get_action_strength("move_left")
		var iy := Input.get_action_strength("move_down") - Input.get_action_strength("move_up")
		var wish := _to_camera_planar(normalize_move_input(Vector2(ix, iy)))
		if wish.length_squared() > 0.01:
			dir_v2 = wish.normalized()
		else:
			var yaw := float(facing) * PI * 0.25
			dir_v2 = Vector2(sin(yaw), cos(yaw)).normalized()
	_lunge_dir = dir_v2
	_combo_step = (_combo_step % 3) + 1 if _combo_timer > 0.0 else 1
	_combo_timer = COMBO_WINDOW
	_attack_cd = ATTACK_COOLDOWN
	_lunge_timer = LUNGE_DURATION
	if character != null:
		character.set_direction(Vector3(dir_v2.x, 0.0, dir_v2.y))
		facing = character.facing
		character.play_attack(_combo_step - 1)
	_spawn_slash_arc(_combo_step)
	Sfx.play(self, "slash", -5.0, 0.94 + 0.08 * float(_combo_step))
	var bonus := (_combo_step - 1) * 3
	var dmg := compute_melee_fallback(12, _combo_step, 0, false)
	if _rust_combat != null:
		dmg = int(_rust_combat.compute_melee_damage(12, _combo_step, 0, false))
	return {
		"ok": true,
		"step": _combo_step,
		"dir": Vector3(dir_v2.x, 0.0, dir_v2.y),
		"bonus": bonus,
		"damage": dmg,
	}

## 与 Rust ShanheCombatEngine.compute_melee_damage 逐点一致的 GDScript 兜底公式
func compute_melee_fallback(base_atk: int, combo_step: int, target_def: int, sword_intent_active: bool) -> int:
	var step_mult: float = 1.0
	match combo_step:
		1:
			step_mult = 1.0
		2:
			step_mult = 1.15
		3:
			step_mult = 1.40
		_:
			step_mult = 1.0 + 0.15 * float(clampi(combo_step - 1, 0, 3))
	var intent_mult: float = 1.25 if sword_intent_active else 1.0
	var scaled: int = roundi(float(maxi(1, base_atk)) * step_mult * intent_mult)
	return maxi(1, scaled - maxi(0, target_def))

func _build_crescent_mesh(r_in: float, r_out: float, a0: float, a1: float,
		col: Color, inner_alpha: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 22
	for i in segs:
		var t0 := float(i) / float(segs)
		var t1 := float(i + 1) / float(segs)
		var ang0 := lerpf(a0, a1, t0)
		var ang1 := lerpf(a0, a1, t1)
		var fade0 := sin(t0 * PI) * (0.45 + 0.55 * t0)
		var fade1 := sin(t1 * PI) * (0.45 + 0.55 * t1)
		var w0 := lerpf(0.28, 1.0, sin(t0 * PI))
		var w1 := lerpf(0.28, 1.0, sin(t1 * PI))
		var ri0 := lerpf(r_out, r_in, w0)
		var ri1 := lerpf(r_out, r_in, w1)
		var p_in0 := Vector3(sin(ang0) * ri0, 0.0, cos(ang0) * ri0)
		var p_out0 := Vector3(sin(ang0) * r_out, 0.0, cos(ang0) * r_out)
		var p_in1 := Vector3(sin(ang1) * ri1, 0.0, cos(ang1) * ri1)
		var p_out1 := Vector3(sin(ang1) * r_out, 0.0, cos(ang1) * r_out)
		var ci0 := Color(col.r, col.g, col.b, col.a * fade0 * inner_alpha)
		var co0 := Color(col.r, col.g, col.b, col.a * fade0)
		var ci1 := Color(col.r, col.g, col.b, col.a * fade1 * inner_alpha)
		var co1 := Color(col.r, col.g, col.b, col.a * fade1)
		st.set_color(ci0); st.add_vertex(p_in0)
		st.set_color(co0); st.add_vertex(p_out0)
		st.set_color(co1); st.add_vertex(p_out1)
		st.set_color(ci0); st.add_vertex(p_in0)
		st.set_color(co1); st.add_vertex(p_out1)
		st.set_color(ci1); st.add_vertex(p_in1)
	return st.commit()

func _make_slash_mat() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.WHITE
	mat.vertex_color_use_as_albedo = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	return mat

func _make_spark_needle_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tip := Vector3(0.0, 0.0, 0.11)
	var tail := Vector3(0.0, 0.0, -0.11)
	var l := Vector3(-0.015, 0.0, 0.0)
	var r := Vector3(0.015, 0.0, 0.0)
	var u := Vector3(0.0, 0.010, 0.0)
	var d := Vector3(0.0, -0.010, 0.0)
	for tri: Array in [
		[tail, r, tip], [tail, tip, l],
		[tail, u, tip], [tail, tip, d],
	]:
		st.add_vertex(tri[0] as Vector3)
		st.add_vertex(tri[1] as Vector3)
		st.add_vertex(tri[2] as Vector3)
	return st.commit()

func _spawn_slash_arc(step: int) -> void:
	if get_parent() == null:
		return
	var root := Node3D.new()
	var yaw := atan2(_lunge_dir.x, _lunge_dir.y)
	root.position = global_position + Vector3(_lunge_dir.x * 0.24, 1.04, _lunge_dir.y * 0.24)
	root.rotation.y = yaw

	var arc_holder := Node3D.new()
	match step:
		1:
			arc_holder.rotation_degrees = Vector3(36.0, 0.0, -28.0)
		2:
			arc_holder.rotation_degrees = Vector3(34.0, 0.0, 28.0)
		_:
			arc_holder.rotation_degrees = Vector3(26.0, 0.0, -14.0)
	root.add_child(arc_holder)

	var a0 := deg_to_rad(-78.0)
	var a1 := deg_to_rad(84.0)
	var boost := 0.14 if step == 3 else 0.0

	# 内层银白剑弧 + 外层流金剑气环
	var inner_mat := _make_slash_mat()
	var inner_arc := MeshInstance3D.new()
	inner_arc.mesh = _build_crescent_mesh(0.72 + boost, 1.14 + boost, a0, a1,
		Color(0.95, 0.98, 1.0, 0.96), 0.18)
	inner_arc.material_override = inner_mat
	inner_arc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	arc_holder.add_child(inner_arc)

	var outer_mat := _make_slash_mat()
	var outer_arc := MeshInstance3D.new()
	outer_arc.mesh = _build_crescent_mesh(0.94 + boost, 1.28 + boost, a0 - 0.08, a1 + 0.10,
		Color(1.0, 0.78, 0.32, 0.85), 0.10)
	outer_arc.position = Vector3(0.0, 0.02, 0.0)
	outer_arc.material_override = outer_mat
	outer_arc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	arc_holder.add_child(outer_arc)

	# 6 道流金火花星芒沿弧线迸射
	var spark_mat := StandardMaterial3D.new()
	spark_mat.albedo_color = Color(1.0, 0.86, 0.48, 0.96)
	spark_mat.emission_enabled = true
	spark_mat.emission = Color(1.0, 0.78, 0.34)
	spark_mat.emission_energy_multiplier = 2.4
	spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	spark_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	var spark_mesh := _make_spark_needle_mesh()
	var sparks: Array[MeshInstance3D] = []
	for k in 6:
		var t := float(k) / 5.0
		var sa := lerpf(a0 + 0.18, a1 - 0.12, t)
		var r_s := 1.12 + boost + float(k % 2) * 0.12
		var sp := MeshInstance3D.new()
		sp.mesh = spark_mesh
		sp.material_override = spark_mat
		sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sp.position = Vector3(sin(sa) * r_s, (float(k % 3) - 1.0) * 0.08, cos(sa) * r_s)
		sp.rotation.y = sa
		arc_holder.add_child(sp)
		sparks.append(sp)

	var flash := OmniLight3D.new()
	flash.position = Vector3(0.0, 0.06, 0.95)
	flash.light_color = Color(1.0, 0.82, 0.45)
	flash.light_energy = 1.8
	flash.omni_range = 4.2
	flash.shadow_enabled = false
	root.add_child(flash)

	get_parent().add_child(root)
	var tw := root.create_tween()
	tw.set_parallel(true)
	tw.tween_property(arc_holder, "scale", Vector3(1.18, 1.0, 1.18), 0.26).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(arc_holder, "rotation:y", deg_to_rad(30.0 if step % 2 == 1 else -30.0), 0.26)
	tw.tween_property(inner_mat, "albedo_color:a", 0.0, 0.12).set_delay(0.14)
	tw.tween_property(outer_mat, "albedo_color:a", 0.0, 0.13).set_delay(0.13)
	tw.tween_property(spark_mat, "albedo_color:a", 0.0, 0.12).set_delay(0.14)
	tw.tween_property(flash, "light_energy", 0.0, 0.24)
	for sp: MeshInstance3D in sparks:
		var out_p := sp.position * 1.38
		tw.tween_property(sp, "position", out_p, 0.26).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.chain().tween_callback(root.queue_free)

func _spawn_wind_ring(color: Color, start_scale: float, end_scale: float, dur: float) -> void:
	if get_parent() == null:
		return
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.44
	torus.outer_radius = 0.52
	torus.rings = 20
	torus.ring_segments = 6
	ring.mesh = torus
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 1.5
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	ring.material_override = mat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.position = global_position + Vector3(0.0, 0.08, 0.0)
	ring.scale = Vector3(start_scale, 0.25, start_scale)
	get_parent().add_child(ring)
	var tw := ring.create_tween()
	tw.set_parallel(true)
	tw.tween_property(ring, "scale", Vector3(end_scale, 0.12, end_scale), dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(mat, "albedo_color:a", 0.0, dur)
	tw.chain().tween_callback(ring.queue_free)

func _physics_process(delta: float) -> void:
	if _dash_cd > 0.0:
		_dash_cd = maxf(0.0, _dash_cd - delta)
	if _attack_cd > 0.0:
		_attack_cd = maxf(0.0, _attack_cd - delta)
	if _combo_timer > 0.0:
		_combo_timer = maxf(0.0, _combo_timer - delta)
		if _combo_timer <= 0.0:
			_combo_step = 0
	if not active:
		_dash_timer = 0.0
		_lunge_timer = 0.0
		sprinting = false
		velocity = Vector3.ZERO
		moving = false
		_apply_visual()
		return
	var ix := Input.get_action_strength("move_right") - Input.get_action_strength("move_left")
	var iy := Input.get_action_strength("move_down") - Input.get_action_strength("move_up")
	var wish := _to_camera_planar(normalize_move_input(Vector2(ix, iy)))
	var planar := Vector2(velocity.x, velocity.z)
	if _dash_timer > 0.0:
		_dash_timer = maxf(0.0, _dash_timer - delta)
		sprinting = true
		planar = _dash_dir * DASH_SPEED
		_trail_acc += delta
		if _trail_acc >= 0.055:
			_trail_acc = 0.0
			_spawn_wind_ring(Color(0.84, 0.92, 0.96, 0.36), 0.22, 0.85, 0.22)
	elif _lunge_timer > 0.0:
		_lunge_timer = maxf(0.0, _lunge_timer - delta)
		sprinting = false
		planar = _lunge_dir * LUNGE_SPEED
	else:
		var want_sprint := (InputMap.has_action("sprint") and Input.is_action_pressed("sprint")) or _sprint_toggled
		sprinting = want_sprint and wish.length_squared() > 0.04
		var top_speed := SPRINT_SPEED if sprinting else SPEED
		var target := wish * top_speed
		# 起步和停步都经过速度斜坡；不会因摇杆回中而从全速瞬间归零。
		var rate := ACCELERATION if wish.length_squared() > 0.0 else DECELERATION
		planar = planar.move_toward(target, rate * delta)
		if sprinting:
			_trail_acc += delta
			if _trail_acc >= 0.24:
				_trail_acc = 0.0
				_spawn_wind_ring(Color(0.82, 0.85, 0.78, 0.22), 0.16, 0.55, 0.26)
	velocity.x = planar.x
	velocity.z = planar.y
	if planar.length() > 0.04:
		character.set_direction(Vector3(planar.x, 0.0, planar.y))
		facing = character.facing
	velocity.y -= GRAVITY * delta
	move_and_slide()
	# 动画必须跟随碰撞后的真实位移；贴墙时不再原地滑步。
	var actual_speed := Vector2(velocity.x, velocity.z).length()
	moving = actual_speed > CharacterModel.MIN_WALK_SPEED
	character.set_speed(actual_speed)
	_apply_visual()

## 摇杆/键盘共用：死区内归零，死区外线性恢复力度，斜向永远不超过 1。
static func normalize_move_input(raw: Vector2) -> Vector2:
	var length := raw.length()
	if length <= INPUT_DEADZONE:
		return Vector2.ZERO
	var strength := clampf((length - INPUT_DEADZONE) / (1.0 - INPUT_DEADZONE), 0.0, 1.0)
	return raw / length * strength

## 将屏幕平面输入（right/down）转换为当前相机朝向的世界 XZ 移动方向。
func _to_camera_planar(wish: Vector2) -> Vector2:
	if wish.length_squared() <= 0.0001:
		return Vector2.ZERO
	if camera_ref == null or not is_instance_valid(camera_ref) or not camera_ref.has_method("get_planar_forward"):
		return wish
	var fwd: Vector3 = camera_ref.call("get_planar_forward")
	var right: Vector3 = camera_ref.call("get_planar_right")
	var move3 := right * wish.x + fwd * (-wish.y)
	return Vector2(move3.x, move3.z)

func _apply_visual() -> void:
	if character == null:
		return
	if not active:
		character.set_speed(0.0)
	character.set_moving(moving and active)

func set_facing(index: int) -> void:
	facing = wrapi(index, 0, 8)
	if character != null:
		character.set_facing(facing)

func teleport(pos: Vector3, face: int) -> void:
	global_position = pos
	set_facing(face)
	velocity = Vector3.ZERO
	reset_physics_interpolation()

func set_active(value: bool) -> void:
	active = value
	if not value:
		velocity = Vector3.ZERO
		moving = false
	_apply_visual()

## 区块环境色，幅度 ≤8%；只改材质 tint。
func set_region_tint(color: Color, instant: bool = false) -> void:
	if character != null:
		character.set_tint(color, instant)

func facing_name() -> String:
	return DIRS[facing]

func screen_height_px(cam: Camera3D) -> float:
	return character.screen_height_px(cam) if character != null else 0.0
