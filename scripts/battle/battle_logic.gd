class_name BattleLogic
extends RefCounted
## Deterministic turn-based battle, no randomness. One player vs 厉横.
## Pure logic so it can be tested headlessly.

const D := preload("res://scripts/battle/battle_data.gd")

const ACTIONS: Array[String] = ["attack", "skill", "guard", "potion"]

var hp: int
var qi: int
var potions: int
var enemy_hp: int
var judging := false
var guarding := false
var enemy_step := 0
var enemy_charging := false
var round_no := 0
var won := false
var lost := false
## 融合《江湖武林》的永劫式深度战斗（架势破防/振刀弹反/剑势绝技/处决）。
## 默认为 false，保证既有 145 项确定性单测 100% 原样通过；真实实战由 BattlePanel 开启。
var wuxia_depth := false
var martial_style := "qingxi"
var enemy_posture := 0
var enemy_broken := false
var sword_gauge := 0
## Presentation-ready combat log; the battle UI can render these lines as-is.
var log_lines: Array[String] = []
static var _rust_combat: Object = null

static func _combat() -> Object:
	if _rust_combat == null and ClassDB.class_exists(&"ShanheCombatEngine"):
		_rust_combat = ClassDB.instantiate(&"ShanheCombatEngine")
	return _rust_combat

## 玩家战斗属性。默认取静态常量，进战时可用 setup_stats() 注入 GameState 的
## 成长结果。第10轮修复：之前所有伤害/血量判定都直读 D.PLAYER_MAX_HP 等常量，
## 玩家在局外涨的血量上限、攻防进战会被 clampi 截断回初始值，成长等于白涨。
var player_max_hp := D.PLAYER_MAX_HP
var player_attack := D.PLAYER_ATTACK
var player_defense := D.PLAYER_DEFENSE

## 注入局外成长后的属性。缺省字段保持常量值。
func setup_stats(stats: Dictionary, start_hp: int = -1) -> void:
	if stats.has("max_hp"):
		player_max_hp = maxi(1, int(stats["max_hp"]))
	if stats.has("attack"):
		player_attack = maxi(1, int(stats["attack"]))
	if stats.has("defense"):
		player_defense = maxi(0, int(stats["defense"]))
	if start_hp >= 0:
		entry_hp = clampi(start_hp, 1, player_max_hp)
		hp = entry_hp
	else:
		entry_hp = clampi(entry_hp, 1, player_max_hp)
		hp = clampi(hp, 1, player_max_hp)

var entry_hp := D.PLAYER_MAX_HP
var entry_potions := D.PLAYER_START_POTIONS

var battle_id := D.DEFAULT_BATTLE_ID
var enemy_name := "厉横"
var enemy_max_hp := D.ENEMY_MAX_HP
var enemy_attack := D.ENEMY_ATTACK
var enemy_defense := D.ENEMY_DEFENSE
var enemy_cycle: Array = []
var charge_log := D.ENEMY_CHARGE_LOG
var heavy_log := D.ENEMY_HEAVY_LOG
var intro_log := ""

## The caller may pass the exploration HP/potion counts as the entry snapshot.
func _init(start_hp: int = -1, start_potions: int = D.PLAYER_START_POTIONS) -> void:
	if start_hp < 0:
		start_hp = player_max_hp
	entry_hp = clampi(start_hp, 1, player_max_hp)
	entry_potions = maxi(0, start_potions)
	set_battle_id(D.DEFAULT_BATTLE_ID)
	reset_fight()

## Switch to a profile before (or instead of) fighting. Returns false for unknown ids.
func set_battle_id(id: String) -> bool:
	var profile := D.profile_for(id)
	if profile.is_empty():
		push_error("BattleLogic: unknown battleId %s" % id)
		return false
	battle_id = id
	enemy_name = str(profile.get("displayName", id))
	enemy_max_hp = int(profile.get("enemyMaxHp", D.ENEMY_MAX_HP))
	enemy_attack = int(profile.get("enemyAttack", D.ENEMY_ATTACK))
	enemy_defense = int(profile.get("enemyDefense", D.ENEMY_DEFENSE))
	enemy_cycle = (profile.get("cycle", []) as Array).duplicate(true)
	charge_log = str(profile.get("chargeLog", D.ENEMY_CHARGE_LOG))
	heavy_log = str(profile.get("heavyLog", D.ENEMY_HEAVY_LOG))
	intro_log = str(profile.get("introLog", ""))
	reset_fight()
	return true

func reset_fight() -> void:
	hp = entry_hp
	qi = D.PLAYER_START_QI
	potions = entry_potions
	enemy_hp = enemy_max_hp
	guarding = false
	enemy_step = 0
	enemy_charging = false
	round_no = 0
	won = false
	lost = false
	enemy_posture = 0
	enemy_broken = false
	sword_gauge = 0
	log_lines.clear()

## Restore the entry snapshot and restart the same fight ("再战"), no dialogue replay.
func restart_from_snapshot() -> void:
	reset_fight()

## Restore only the player's persistent resources (used when returning to exploration).
func restore_snapshot() -> void:
	hp = entry_hp
	potions = entry_potions
	qi = D.PLAYER_START_QI
	guarding = false
	enemy_charging = false
	won = false
	lost = false

func is_over() -> bool:
	return won or lost

func last_log() -> String:
	return "" if log_lines.is_empty() else log_lines[log_lines.size() - 1]

static func damage_formula(attack: int, multiplier: float, defense: int) -> int:
	var c := _combat()
	if c != null:
		return int(c.resolve_battle_damage(attack, defense, multiplier, false, false))
	return maxi(1, roundi(float(attack) * multiplier - float(defense)))

func player_attack_damage(action: String) -> int:
	match action:
		"attack":
			return damage_formula(player_attack, D.ATTACK_MULT, enemy_defense)
		"skill":
			return damage_formula(player_attack, D.SKILL_MULT, enemy_defense)
	return 0

func _cycle_multiplier(action: String) -> float:
	for step: Variant in enemy_cycle:
		if typeof(step) == TYPE_DICTIONARY and str(step.get("type", "")) == action:
			return float(step.get("mult", 0.0))
	return 0.0

func enemy_action_damage(action: String, multiplier: float = -1.0) -> int:
	if action not in ["attack", "heavy"]:
		return 0
	var mult := multiplier
	if mult < 0.0:
		mult = _cycle_multiplier(action)
		if mult <= 0.0:
			match action:
				"attack": mult = D.ENEMY_ATTACK_MULT
				"heavy": mult = D.ENEMY_HEAVY_MULT
	var c := _combat()
	if c != null:
		return int(c.resolve_battle_damage(enemy_attack, player_defense, mult, guarding, false))
	var raw := damage_formula(enemy_attack, mult, player_defense)
	if guarding:
		return floori(float(raw) * D.GUARD_MULT)
	return raw

func can_act(action: String) -> bool:
	if won or lost:
		return false
	match action:
		"attack", "guard":
			return true
		"skill":
			return qi >= D.SKILL_QI_COST
		"potion":
			return potions > 0 and hp < player_max_hp
		"execute":
			return wuxia_depth and enemy_broken
		"ultimate":
			return wuxia_depth and sword_gauge >= 100
	return false

func invalid_reason(action: String) -> String:
	if is_over():
		return "战斗已结束"
	match action:
		"attack", "guard":
			return ""
		"skill":
			return "内力不足" if qi < D.SKILL_QI_COST else ""
		"potion":
			if potions <= 0:
				return "没有回复药"
			if hp >= player_max_hp:
				return "气血已满"
			return ""
		"execute":
			return "" if (wuxia_depth and enemy_broken) else "敌方尚未破防"
		"ultimate":
			return "" if (wuxia_depth and sword_gauge >= 100) else "剑势未满"
	return "未知动作"

## All four actions with their enabled state, for the battle UI buttons.
func available_actions() -> Dictionary:
	var result := {}
	for action: String in ACTIONS:
		result[action] = can_act(action)
	return result

## The enemy action that will resolve after the player's next turn.
## "charge" is a telegraphed no-damage turn; the following one is "heavy".
func enemy_next_action() -> String:
	if is_over() or enemy_cycle.is_empty():
		return ""
	var step: Variant = enemy_cycle[enemy_step % enemy_cycle.size()]
	return str(step.get("type", "")) if typeof(step) == TYPE_DICTIONARY else ""

## Log line a given cycle beat will print (per-beat "log", else chargeLog/heavyLog).
func cycle_step_log(index: int) -> String:
	if enemy_cycle.is_empty():
		return ""
	var step: Variant = enemy_cycle[index % enemy_cycle.size()]
	if typeof(step) != TYPE_DICTIONARY:
		return ""
	var own := str(step.get("log", ""))
	if own != "":
		return own
	match str(step.get("type", "")):
		"charge": return charge_log
		"heavy": return heavy_log
	return ""

func enemy_cycle_actions() -> Array[String]:
	var out: Array[String] = []
	for step: Variant in enemy_cycle:
		if typeof(step) == TYPE_DICTIONARY:
			out.append(str(step.get("type", "")))
	return out

static func enemy_action_label(action: String) -> String:
	return str(D.ENEMY_LABELS.get(action, action))

## Resolve one full round. Invalid actions return ok=false and change nothing.
func take_turn(action: String) -> Dictionary:
	var result := {
		"ok": false,
		"reason": "",
		"action": action,
		"player_damage": 0,
		"enemy_dead": false,
		"enemy_action": "",
		"enemy_damage": 0,
		"player_dead": false,
		"guarded": false,
		"parried": false,
		"parry_damage": 0,
		"enemy_broke": false,
		"enemy_stunned": false,
		"charged": false,
		"qi_gain": 0,
		"heal": 0,
		"won": false,
		"lost": false,
	}
	if not can_act(action):
		result["reason"] = invalid_reason(action)
		return result
	result["ok"] = true
	round_no += 1

	var broken_bonus := 1.5 if (wuxia_depth and enemy_broken) else 1.0
	var consumed_break := false

	match action:
		"attack":
			var c_atk := _combat()
			var dmg := int(c_atk.resolve_battle_damage(player_attack, enemy_defense, D.ATTACK_MULT, false, wuxia_depth and enemy_broken)) \
				if c_atk != null else roundi(float(player_attack_damage("attack")) * broken_bonus)
			enemy_hp = maxi(0, enemy_hp - dmg)
			qi = mini(D.PLAYER_MAX_QI, qi + D.ATTACK_QI_GAIN)
			result["player_damage"] = dmg
			result["qi_gain"] = D.ATTACK_QI_GAIN
			if wuxia_depth:
				sword_gauge = mini(100, sword_gauge + 18)
				if enemy_broken:
					consumed_break = true
				else:
					enemy_posture = mini(100, enemy_posture + 22)
					if enemy_posture >= 100:
						enemy_broken = true
						result["enemy_broke"] = true
			log_lines.append("沈砚普攻，造成 %d 点伤害。" % dmg)
		"skill":
			var c_sk := _combat()
			var dmg := int(c_sk.resolve_battle_damage(player_attack, enemy_defense, D.SKILL_MULT, false, wuxia_depth and enemy_broken)) \
				if c_sk != null else roundi(float(player_attack_damage("skill")) * broken_bonus)
			enemy_hp = maxi(0, enemy_hp - dmg)
			qi = maxi(0, qi - D.SKILL_QI_COST)
			result["player_damage"] = dmg
			result["qi_gain"] = -D.SKILL_QI_COST
			if wuxia_depth:
				sword_gauge = mini(100, sword_gauge + 24)
				if enemy_broken:
					consumed_break = true
				else:
					enemy_posture = mini(100, enemy_posture + 38)
					if enemy_posture >= 100:
						enemy_broken = true
						result["enemy_broke"] = true
			log_lines.append("沈砚剑技，造成 %d 点伤害。" % dmg)
		"guard":
			guarding = true
			qi = mini(D.PLAYER_MAX_QI, qi + D.GUARD_QI_GAIN)
			result["guarded"] = true
			result["qi_gain"] = D.GUARD_QI_GAIN
			if wuxia_depth:
				sword_gauge = mini(100, sword_gauge + 10)
			log_lines.append("沈砚摆出守势。")
		"potion":
			var before := hp
			hp = mini(player_max_hp, hp + D.POTION_HEAL)
			potions -= 1
			result["heal"] = hp - before
			log_lines.append("沈砚使用回复药，回复 %d 点气血。" % result["heal"])
		"execute":
			var dmg := damage_formula(player_attack, 2.45, int(enemy_defense / 2))
			enemy_hp = maxi(0, enemy_hp - dmg)
			qi = mini(D.PLAYER_MAX_QI, qi + 12)
			enemy_broken = false
			enemy_posture = 0
			consumed_break = true
			result["player_damage"] = dmg
			result["qi_gain"] = 12
			log_lines.append("沈砚乘势施展【山河处决】，斩出 %d 点重伤！" % dmg)
		"ultimate":
			sword_gauge = 0
			var mult := 2.0
			var posture_hit := 45
			var ult_title := "听雨剑气"
			var heal_amt := 0
			match martial_style:
				"wudang":
					mult = 1.85
					ult_title = "太极剑气"
					heal_amt = 24
					qi = mini(D.PLAYER_MAX_QI, qi + 10)
				"shaolin":
					mult = 1.45
					ult_title = "金钟护体"
					heal_amt = 35
					guarding = true
					result["guarded"] = true
				"huashan":
					mult = 2.35
					posture_hit = 60
					ult_title = "山河剑域"
			var dmg := damage_formula(player_attack, mult * broken_bonus, 0)
			enemy_hp = maxi(0, enemy_hp - dmg)
			result["player_damage"] = dmg
			if heal_amt > 0:
				var before_h := hp
				hp = mini(player_max_hp, hp + heal_amt)
				result["heal"] = hp - before_h
			if not enemy_broken:
				enemy_posture = mini(100, enemy_posture + posture_hit)
				if enemy_posture >= 100:
					enemy_broken = true
					result["enemy_broke"] = true
			else:
				consumed_break = true
			log_lines.append("沈砚倾泻剑势，施展绝技【%s】，造成 %d 点伤害！" % [ult_title, dmg])

	if bool(result.get("enemy_broke", false)):
		log_lines.append("%s架势崩解，露出破绽！" % enemy_name)

	if enemy_hp <= 0:
		won = true
		guarding = false
		result["enemy_dead"] = true
		result["won"] = true
		log_lines.append("%s倒下了。" % enemy_name)
		return result

	# 破防失衡期间敌方跳过本回合攻击（最多跳过 1 回合后自动恢复，防无限硬直）
	if wuxia_depth and enemy_broken and not consumed_break and action != "execute":
		result["enemy_stunned"] = true
		enemy_broken = false
		enemy_posture = 0
		guarding = false
		log_lines.append("%s身形失衡，一时难以还手！" % enemy_name)
		return result
	if consumed_break:
		enemy_broken = false
		enemy_posture = 0

	if enemy_cycle.is_empty():
		guarding = false
		result["won"] = won
		result["lost"] = lost
		return result

	var step: Variant = enemy_cycle[enemy_step % enemy_cycle.size()]
	var eaction := str(step.get("type", "")) if typeof(step) == TYPE_DICTIONARY else ""
	var emult := float(step.get("mult", 0.0)) if typeof(step) == TYPE_DICTIONARY else 0.0
	var step_log := str(step.get("log", "")) if typeof(step) == TYPE_DICTIONARY else ""
	enemy_step = (enemy_step + 1) % enemy_cycle.size()
	result["enemy_action"] = eaction
	if eaction == "charge":
		enemy_charging = true
		result["charged"] = true
		log_lines.append(step_log if step_log != "" else charge_log)
	else:
		if eaction == "heavy":
			enemy_charging = false
			log_lines.append(step_log if step_log != "" else heavy_log)
		var edmg := enemy_action_damage(eaction, emult)
		# 永劫式完美振刀：敌方重击遇上沈砚守势 → 减伤至 25% + 弹反反伤 + 架势狂飙！
		if wuxia_depth and guarding and eaction == "heavy":
			result["parried"] = true
			edmg = floori(float(edmg) * 0.5)
			var counter_mult := 0.9 if martial_style == "wudang" else 0.55
			var counter := maxi(5, roundi(float(player_attack) * counter_mult))
			enemy_hp = maxi(1, enemy_hp - counter)
			result["parry_damage"] = counter
			qi = mini(D.PLAYER_MAX_QI, qi + 8)
			sword_gauge = mini(100, sword_gauge + 35)
			enemy_posture = mini(100, enemy_posture + 65)
			if enemy_posture >= 100:
				enemy_broken = true
				result["enemy_broke"] = true
			log_lines.append("沈砚振刀弹反！反震 %d 点伤害，敌方架势大乱！" % counter)
		hp = maxi(0, hp - edmg)
		result["enemy_damage"] = edmg
		if wuxia_depth and edmg > 0:
			sword_gauge = mini(100, sword_gauge + 14)
		if eaction == "heavy":
			log_lines.append("造成 %d 点伤害。" % edmg)
		if eaction == "attack":
			log_lines.append("%s普攻，造成 %d 点伤害。" % [enemy_name, edmg])
		if hp <= 0:
			lost = true
			result["player_dead"] = true
			log_lines.append("沈砚倒下了。")

	guarding = false
	result["won"] = won
	result["lost"] = lost
	return result
