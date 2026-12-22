class_name BattleStage
extends Node2D
## 纯 2D 水墨演武场（替换旧版 3D BattleStage，100% 兼容 BattlePanel 接口）：
## 渲染 1920×670 水墨背景、左右双立绘/侠客剪影、出招前冲、刀光特效与受击闪白。

signal impact_happened(target: String, amount: int, kind: String)

const STAGE_SIZE := Vector2(1920.0, 670.0)
const PLAYER_HOME := Vector2(560.0, 415.0)
const ENEMY_HOME := Vector2(1360.0, 415.0)

var _battle_id := ""
var _enemy_name := "厉横"
var _player_tex: Texture2D = null
var _enemy_tex: Texture2D = null
var _player_pos := PLAYER_HOME
var _enemy_pos := ENEMY_HOME
var _player_flash := 0.0
var _enemy_flash := 0.0
var _slash_alpha := 0.0
var _slash_pos := ENEMY_HOME
var _slash_color := Color(0.55, 0.94, 0.88, 1.0)
var _guard_alpha := 0.0
var _heal_alpha := 0.0

func _ready() -> void:
	if ResourceLoader.exists("res://assets/portraits/shenyan_portrait.png"):
		_player_tex = load("res://assets/portraits/shenyan_portrait.png") as Texture2D

func setup(battle_id: String) -> void:
	_battle_id = battle_id
	_player_pos = PLAYER_HOME
	_enemy_pos = ENEMY_HOME
	_player_flash = 0.0
	_enemy_flash = 0.0
	_slash_alpha = 0.0
	_guard_alpha = 0.0
	_heal_alpha = 0.0

	var portrait_path := "res://assets/portraits/liheng_portrait.png"
	var profile: Dictionary = preload("res://scripts/battle/battle_data.gd").profile_for(battle_id)
	_enemy_name = str(profile.get("displayName", "江湖敌手"))
	if "gesancheng" in battle_id:
		portrait_path = "res://assets/portraits/gesancheng_portrait.png"
	elif "liheng" in battle_id:
		portrait_path = "res://assets/portraits/liheng_portrait.png"
	else:
		portrait_path = "res://assets/portraits/unknown_portrait.png"
	if ResourceLoader.exists(portrait_path):
		_enemy_tex = load(portrait_path) as Texture2D
	queue_redraw()

func clear_fighters() -> void:
	_player_pos = PLAYER_HOME
	_enemy_pos = ENEMY_HOME
	_slash_alpha = 0.0
	queue_redraw()

func _process(delta: float) -> void:
	var dirty := false
	if _player_flash > 0.0:
		_player_flash = maxf(0.0, _player_flash - delta * 3.5)
		dirty = true
	if _enemy_flash > 0.0:
		_enemy_flash = maxf(0.0, _enemy_flash - delta * 3.5)
		dirty = true
	if _slash_alpha > 0.0:
		_slash_alpha = maxf(0.0, _slash_alpha - delta * 3.2)
		dirty = true
	if _guard_alpha > 0.0:
		_guard_alpha = maxf(0.0, _guard_alpha - delta * 2.2)
		dirty = true
	if _heal_alpha > 0.0:
		_heal_alpha = maxf(0.0, _heal_alpha - delta * 2.2)
		dirty = true
	if dirty:
		queue_redraw()

func play_turn(res: Dictionary) -> void:
	if not is_inside_tree():
		return
	var p_act := str(res.get("action", "attack"))
	var p_dmg := int(res.get("player_damage", 0))
	var p_heal := int(res.get("heal", 0))
	var e_dmg := int(res.get("enemy_damage", 0))

	# 1) 玩家出手阶段
	if p_act == "guard":
		_guard_alpha = 1.0
		impact_happened.emit("player", int(res.get("qi_gain", 8)), "guard_stance")
		queue_redraw()
		await get_tree().create_timer(0.18).timeout
	elif p_act == "potion":
		_heal_alpha = 1.0
		impact_happened.emit("player", p_heal, "heal")
		queue_redraw()
		await get_tree().create_timer(0.22).timeout
	else:
		var tw := create_tween()
		tw.tween_property(self, "_player_pos", ENEMY_HOME - Vector2(180.0, 0.0), 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_callback(queue_redraw)
		await tw.finished
		_enemy_flash = 1.0
		_slash_alpha = 1.0
		_slash_pos = ENEMY_HOME
		_slash_color = Color(1.0, 0.86, 0.36, 1.0) if p_act in ["skill", "execute", "ultimate"] else Color(0.62, 0.96, 0.92, 1.0)
		impact_happened.emit("enemy", p_dmg, p_act)
		if p_heal > 0:
			_heal_alpha = 1.0
			impact_happened.emit("player", p_heal, "heal")
		if bool(res.get("enemy_broke", false)):
			impact_happened.emit("enemy", 0, "break")
		queue_redraw()
		var tw_back := create_tween()
		tw_back.tween_property(self, "_player_pos", PLAYER_HOME, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
		await tw_back.finished

	if bool(res.get("enemy_stunned", false)) and is_inside_tree():
		impact_happened.emit("enemy", 0, "stunned")
		queue_redraw()
		return

	# 2) 敌方反击阶段
	if bool(res.get("charged", false)) and is_inside_tree():
		impact_happened.emit("enemy", 0, "charge")
		queue_redraw()
	elif e_dmg > 0 and is_inside_tree():
		var tw_e := create_tween()
		tw_e.tween_property(self, "_enemy_pos", PLAYER_HOME + Vector2(180.0, 0.0), 0.15).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		await tw_e.finished
		_player_flash = 1.0
		_slash_alpha = 1.0
		_slash_pos = PLAYER_HOME
		_slash_color = Color(0.95, 0.36, 0.30, 1.0)
		if bool(res.get("parried", false)):
			impact_happened.emit("enemy", int(res.get("parry_damage", 0)), "parried")
		var hit_kind := "guarded" if bool(res.get("guarded", false)) else ("heavy" if str(res.get("enemy_action", "")) == "heavy" else "enemy_hit")
		impact_happened.emit("player", e_dmg, hit_kind)
		queue_redraw()
		var tw_eb := create_tween()
		tw_eb.tween_property(self, "_enemy_pos", ENEMY_HOME, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
		await tw_eb.finished
	queue_redraw()

func _draw() -> void:
	# 水墨演武场天色与青石擂台
	draw_rect(Rect2(Vector2.ZERO, STAGE_SIZE), Color(0.11, 0.15, 0.17, 1.0), true)
	draw_rect(Rect2(Vector2(0.0, 380.0), Vector2(STAGE_SIZE.x, 290.0)), Color(0.18, 0.21, 0.20, 1.0), true)
	# 远山剪影
	var ridge := PackedVector2Array([
		Vector2(0, 380), Vector2(260, 210), Vector2(540, 310), Vector2(960, 170),
		Vector2(1380, 290), Vector2(1680, 195), Vector2(1920, 380),
	])
	draw_colored_polygon(ridge, Color(0.14, 0.20, 0.22, 0.9))
	# 中央八卦演武圈
	draw_arc(Vector2(960.0, 505.0), 210.0, 0.0, TAU, 48, Color(0.74, 0.62, 0.36, 0.38), 3.0)
	draw_arc(Vector2(960.0, 505.0), 120.0, 0.0, TAU, 32, Color(0.32, 0.66, 0.60, 0.32), 2.0)

	_draw_fighter(_player_pos, _player_tex, "沈砚", Color(0.86, 0.93, 0.96), _player_flash, true)
	_draw_fighter(_enemy_pos, _enemy_tex, _enemy_name, Color(0.90, 0.62, 0.56), _enemy_flash, false)

	if _guard_alpha > 0.0:
		draw_arc(_player_pos, 118.0, 0.0, TAU, 32, Color(0.50, 0.84, 0.98, _guard_alpha), 6.0)
	if _heal_alpha > 0.0:
		draw_arc(_player_pos, 128.0, 0.0, TAU, 32, Color(0.45, 0.96, 0.65, _heal_alpha), 6.0)
	if _slash_alpha > 0.0:
		draw_arc(_slash_pos, 125.0, -1.1, 1.1, 20, Color(_slash_color.r, _slash_color.g, _slash_color.b, _slash_alpha), 10.0)

func _draw_fighter(pos: Vector2, tex: Texture2D, label: String, rim: Color, flash: float, is_left: bool) -> void:
	draw_circle(pos + Vector2(0.0, 115.0), 86.0, Color(0.04, 0.05, 0.06, 0.45))
	var box := Rect2(pos - Vector2(96.0, 110.0), Vector2(192.0, 210.0))
	draw_rect(box, Color(0.08, 0.10, 0.12, 0.85), true)
	if tex != null:
		var mod := Color(1.0, 1.0, 1.0, 1.0).lerp(Color(1.0, 0.35, 0.30, 1.0), flash)
		draw_texture_rect(tex, box.grow(-6.0), false, mod)
	else:
		draw_circle(pos, 60.0, rim.lerp(Color.RED, flash))
	draw_rect(box, rim, false, 3.0)
	var font := UiTheme.body_font()
	var tx := pos.x - (34.0 if is_left else 44.0)
	draw_string(font, Vector2(tx, pos.y + 135.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 24, Color("#f6ecd4"))
