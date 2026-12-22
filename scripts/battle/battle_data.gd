extends RefCounted
## Static battle profiles loaded from res://data/battles.json.
## Legacy constants stay as the "liheng" defaults so existing callers and tests stay unchanged.

const Catalog := preload("res://scripts/inventory/item_catalog.gd")
const RAW_DATA: Dictionary = preload("res://data/battles.json").data

const PLAYER_MAX_HP := 100
const PLAYER_ATTACK := 12
const PLAYER_DEFENSE := 4
const PLAYER_MAX_QI := 30
const PLAYER_START_QI := 20
const PLAYER_START_POTIONS := 2
const POTION_HEAL := Catalog.POTION_HEAL

const ATTACK_MULT := 1.0
const SKILL_MULT := 1.8
const SKILL_QI_COST := 10
const ATTACK_QI_GAIN := 5
const GUARD_QI_GAIN := 8
const GUARD_MULT := 0.5

const ENEMY_MAX_HP := 100
const ENEMY_ATTACK := 14
const ENEMY_DEFENSE := 2
const ENEMY_ATTACK_MULT := 1.0
const ENEMY_HEAVY_MULT := 2.5

## Fixed, no randomness: 普攻 → 普攻 → 蓄力 → 重击.
const ENEMY_CYCLE: Array[String] = ["attack", "attack", "charge", "heavy"]

## Player-facing action ids used by BattleLogic.take_turn().
const PLAYER_ACTIONS: Array[String] = ["attack", "skill", "guard", "potion"]

const ENEMY_ATTACK_NAME := "普攻"
const ENEMY_CHARGE_NAME := "蓄力"
const ENEMY_HEAVY_NAME := "重击"

## Log/marker copy owned by battle logic so the UI does not invent wording.
const ENEMY_CHARGE_LOG := "厉横握紧刀柄，正在蓄力！"
const ENEMY_HEAVY_LOG := "厉横抡起一刀，势大力沉！"
const ENEMY_LABELS := {
	"attack": ENEMY_ATTACK_NAME,
	"charge": ENEMY_CHARGE_NAME,
	"heavy": ENEMY_HEAVY_NAME,
}

const DEFAULT_BATTLE_ID := "liheng"

static func _normalized_profile(raw: Dictionary) -> Dictionary:
	var profile: Dictionary = raw.duplicate(true)
	for int_key: String in ["enemyMaxHp", "enemyAttack", "enemyDefense"]:
		profile[int_key] = int(profile.get(int_key, 0))
	var cycle_in: Array = profile.get("cycle", []) as Array
	var cycle_out: Array = []
	for step_var: Variant in cycle_in:
		if typeof(step_var) == TYPE_DICTIONARY:
			var step: Dictionary = (step_var as Dictionary).duplicate(true)
			step["mult"] = float(step.get("mult", 0.0))
			step.make_read_only()
			cycle_out.append(step)
	cycle_out.make_read_only()
	profile["cycle"] = cycle_out
	profile.make_read_only()
	return profile

static func battles() -> Dictionary:
	var table: Dictionary = RAW_DATA.get("battles", {}) as Dictionary
	var out := {}
	for key: String in table:
		var row: Variant = table[key]
		if typeof(row) == TYPE_DICTIONARY:
			out[key] = _normalized_profile(row as Dictionary)
	out.make_read_only()
	return out

static func has_battle(battle_id: String) -> bool:
	var table: Dictionary = RAW_DATA.get("battles", {}) as Dictionary
	return table.has(battle_id)

static func profile_for(battle_id: String) -> Dictionary:
	var table: Dictionary = RAW_DATA.get("battles", {}) as Dictionary
	var profile: Variant = table.get(battle_id, null)
	if typeof(profile) != TYPE_DICTIONARY:
		return {}
	return _normalized_profile(profile as Dictionary)

static func cycle_actions(battle_id: String) -> Array[String]:
	var out: Array[String] = []
	for step: Variant in profile_for(battle_id).get("cycle", []):
		if typeof(step) == TYPE_DICTIONARY:
			out.append(str(step.get("type", "")))
	return out
