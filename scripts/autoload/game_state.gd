extends Node
## Persistent game state: flags, quest states, player resources, save snapshot.
## Single owner of mutable runtime state; delegates pure rules to dedicated modules.

signal changed
signal toast_requested(text: String)
signal reward_granted(text: String)

enum Tri { FALSE, TRUE, UNKNOWN }

const Catalog := preload("res://scripts/inventory/item_catalog.gd")
const InventoryRules := preload("res://scripts/inventory/inventory_rules.gd")
const BountyRules := preload("res://scripts/quest/bounty_rules.gd")
const QuestRules := preload("res://scripts/quest/quest_rules.gd")
const QuestConditions := preload("res://scripts/quest/quest_conditions.gd")
const SaveCodec := preload("res://scripts/save/save_codec.gd")

const MAIN_QUEST := QuestRules.MAIN_QUEST
const SIDE_QUEST := QuestRules.SIDE_QUEST
const SIDE_RECEIPT := QuestRules.SIDE_RECEIPT

const CH2_MAIN := QuestRules.CH2_MAIN
const CH2_SPAR := QuestRules.CH2_SPAR
const CH2_TEA := QuestRules.CH2_TEA
const CH2_SPAR_RECEIPT := QuestRules.CH2_SPAR_RECEIPT
const CH2_TEA_RECEIPT := QuestRules.CH2_TEA_RECEIPT
const CH3_MAIN := QuestRules.CH3_MAIN
const CH3_DEBT := QuestRules.CH3_DEBT
const CH3_HERB := QuestRules.CH3_HERB
const CH3_DEBT_RECEIPT := QuestRules.CH3_DEBT_RECEIPT
const CH3_HERB_RECEIPT := QuestRules.CH3_HERB_RECEIPT

const MAX_HP := 100
const ATTACK := 12
const DEFENSE := 4
const MAX_QI := 30
const START_QI := 20
const START_POTIONS := 2

const MAIN_STATES := QuestRules.MAIN_STATES
const SIDE_STATES := QuestRules.SIDE_STATES
const CH2_MAIN_STATES := QuestRules.CH2_MAIN_STATES
const CH2_SPAR_STATES := QuestRules.CH2_SPAR_STATES
const CH2_TEA_STATES := QuestRules.CH2_TEA_STATES
const CH3_MAIN_STATES := QuestRules.CH3_MAIN_STATES
const CH3_DEBT_STATES := QuestRules.CH3_DEBT_STATES
const CH3_HERB_STATES := QuestRules.CH3_HERB_STATES

const VISIBILITY_POINTS := QuestRules.VISIBILITY_POINTS
const NPC_POINTS := QuestRules.NPC_POINTS

const KNOWN_TOP_KEYS := SaveCodec.KNOWN_TOP_KEYS
const KNOWN_QUEST_KEYS := SaveCodec.KNOWN_QUEST_KEYS
const QUEST_BLOCK_KEYS := SaveCodec.QUEST_BLOCK_KEYS
const KNOWN_BLOCK_FIELDS := SaveCodec.KNOWN_BLOCK_FIELDS
const KNOWN_PLAYER_KEYS := SaveCodec.KNOWN_PLAYER_KEYS

var flags: Dictionary = {}
var main_state := "notAccepted"
var side_state := "locked"
var side_receipt: Variant = null
var side_schema := 1

var ch2_main_state := "locked"
var ch2_spar_state := "locked"
var ch2_spar_receipt: Variant = null
var ch2_spar_schema := 1
var ch2_tea_state := "locked"
var ch2_tea_receipt: Variant = null
var ch2_tea_schema := 1
var ch3_main_state := "locked"
var ch3_debt_state := "locked"
var ch3_debt_receipt: Variant = null
var ch3_debt_schema := 1
var ch3_herb_state := "locked"
var ch3_herb_receipt: Variant = null
var ch3_herb_schema := 1

var hp := MAX_HP
var potions := START_POTIONS
var player_position := Vector3(-30.0, 0.0, 44.0)
var player_facing := 0

## —— 开放世界成长（旧存档缺字段时按新游戏默认值迁移）——
## 修为只由机缘给 1~3 点；等级 1→20，等级只决定“看不看得懂”机缘，不锁探索。
const GROWTH_PATH := "res://data/growth.json"
var cultivation := 0
var level := 1
var inventory: Dictionary = {}
var reputation := 0
var talk_counts: Dictionary = {}
## 江湖经济、门派心法、悬赏与寻宝状态
var gold := 30
var martial_style := "qingxi"
var owned_gear: Array[String] = []
var opened_chests: Array[String] = []
var bounty_kind := ""
var last_bounty_kind := ""
var bounty_progress := 0
var bounty_goal := 0
var elixirs_atk := 0
var elixirs_def := 0
## 双端操作模式："auto"（自动检测手机/电脑）、"pc"（电脑键鼠）、"mobile"（手机触屏）
var control_mode := "auto"

## 近处机缘状态（隐藏分支条件用；运行时记录，不锁任何东西）。
var encounter_rarities_used: Array[String] = []
var growth_levels: Array[Dictionary] = []
var growth_bands: Array[Dictionary] = []
## Scene-owned flag: while true, save_game() refuses to write mid-battle state.
var in_battle := false
## Reward settlement is only durable after save_game() succeeds (DQ-05).
var _settlement_snapshot: Variant = null
var _pending_rewards: Array[Dictionary] = []
var _unknown_fields: Dictionary = {}
## 未知版本 / 损坏 / 回执矛盾的支线块按原样保留，运行时仅停用，to_dict() 原样写回。
var _preserved_quest_blocks: Dictionary = {}

# Legacy reads keep their existing names and shapes, including integer bonuses.
var ITEM_NAMES := Catalog.item_field("name")
var ITEM_DESCS := Catalog.item_field("desc")
var MARTIAL_STYLES := Catalog.styles()
var SHOP_GOODS := Catalog.goods()

func _ready() -> void:
	_load_growth()
	_setup_input()
	reset_new_game()

func _setup_input() -> void:
	# 以 project.godot 的 [input] 为真源，只补齐缺失的动作，绝不抹除已配置按键。
	var keys := {
		"move_left": [KEY_A, KEY_LEFT],
		"move_right": [KEY_D, KEY_RIGHT],
		"move_up": [KEY_W, KEY_UP],
		"move_down": [KEY_S, KEY_DOWN],
		"interact": [KEY_E, KEY_ENTER],
		"attack": [KEY_J, KEY_SPACE],
		"dash": [KEY_Q, KEY_SHIFT],
		"sprint": [], # 仅供虚拟摇杆发送强度信号
		"sense": [KEY_F],
		"meditate": [KEY_R],
		"quick_heal": [KEY_H],
		"toggle_map": [KEY_M],
		"open_bag": [KEY_B, KEY_I],
	}
	for action: String in keys:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action, 0.15)
		for code: int in keys[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = code
			InputMap.action_add_event(action, ev)

func is_mobile_ui() -> bool:
	if control_mode == "mobile":
		return true
	if control_mode == "pc":
		return false
	return OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios") or DisplayServer.is_touchscreen_available()

func cycle_control_mode() -> String:
	match control_mode:
		"auto":
			control_mode = "pc"
		"pc":
			control_mode = "mobile"
		_:
			control_mode = "auto"
	changed.emit()
	return control_mode

func control_mode_label() -> String:
	match control_mode:
		"pc":
			return "电脑键鼠"
		"mobile":
			return "手机触屏"
		_:
			return "自动（当前：%s）" % ("手机" if is_mobile_ui() else "电脑")

# ---------------------------------------------------------------- growth / inventory

func _load_growth() -> void:
	growth_levels = []
	growth_bands = []
	var f := FileAccess.open(GROWTH_PATH, FileAccess.READ)
	if f == null:
		push_warning("growth data missing: " + GROWTH_PATH)
		return
	var json := JSON.new()
	if json.parse(f.get_as_text()) != OK:
		push_warning("growth data parse error: " + json.get_error_message())
		f.close()
		return
	f.close()
	if typeof(json.data) != TYPE_DICTIONARY:
		return
	var d: Dictionary = json.data
	for entry: Variant in d.get("levels", []):
		if typeof(entry) == TYPE_DICTIONARY:
			growth_levels.append(entry)
	for entry: Variant in d.get("levelBands", []):
		if typeof(entry) == TYPE_DICTIONARY:
			growth_bands.append(entry)
	if growth_levels.is_empty():
		push_warning("growth data has no levels")

func max_level() -> int:
	return growth_levels.size() if not growth_levels.is_empty() else 20

func xp_to_next(lv: int) -> int:
	for entry: Dictionary in growth_levels:
		if int(entry.get("level", 0)) == lv:
			return int(entry.get("xpToNext", 0))
	return 0

func realm_name(lv: int = -1) -> String:
	if lv < 0:
		lv = level
	for entry: Dictionary in growth_levels:
		if int(entry.get("level", 0)) == lv:
			return str(entry.get("realm", "引气"))
	return "引气"

func level_band_for_level(lv: int = -1) -> String:
	if lv < 0:
		lv = level
	if lv <= 9:
		return "1-10"
	if lv <= 15:
		return "11-20"
	return "21-30"

func _apply_cultivation_silent(points: int) -> Dictionary:
	var gained := clampi(points, 0, 3)
	var levels_gained := 0
	if level >= max_level():
		cultivation = 0
		return {"gained": 0, "levels_gained": 0, "level": level, "realm": realm_name()}
	cultivation += gained
	while level < max_level():
		var need := xp_to_next(level)
		if need <= 0 or cultivation < need:
			break
		cultivation -= need
		level += 1
		levels_gained += 1
	if level >= max_level():
		cultivation = 0
	if levels_gained > 0:
		hp = mini(effective_max_hp(), hp + levels_gained * 15)
	return {
		"gained": gained, "levels_gained": levels_gained,
		"level": level, "realm": realm_name(),
	}

## 单次机缘 1~3 点；满级后不再累积。
func add_cultivation(points: int) -> Dictionary:
	var at_cap := level >= max_level()
	var res := _apply_cultivation_silent(points)
	if not at_cap:
		changed.emit()
	return res

func item_display_name(item_id: String) -> String:
	return str(ITEM_NAMES.get(item_id, item_id))

func item_description(item_id: String) -> String:
	return str(ITEM_DESCS.get(item_id, "江湖所获之物"))

func manual_count() -> int:
	var total := 0
	for k: String in inventory:
		if k.begins_with("manual_") and int(inventory[k]) > 0:
			total += 1
	return total

func style_ids() -> Array:
	return MARTIAL_STYLES.keys()

func shop_goods() -> Array:
	return SHOP_GOODS

func style_info(style_id: String = "") -> Dictionary:
	var sid := style_id if style_id != "" else martial_style
	return MARTIAL_STYLES.get(sid, MARTIAL_STYLES["qingxi"]) as Dictionary

func set_martial_style(style_id: String) -> bool:
	if not MARTIAL_STYLES.has(style_id):
		return false
	martial_style = style_id
	hp = mini(hp, effective_max_hp())
	changed.emit()
	return true

func add_gold(amount: int) -> void:
	gold = maxi(0, gold + amount)
	changed.emit()

func has_gear(gear_key: String) -> bool:
	return gear_key in owned_gear

## Query only. A capped/owned good hides the price, low funds only disable buying.
func shop_offer(key: String) -> Dictionary:
	var spec: Dictionary = {}
	for g: Dictionary in SHOP_GOODS:
		if str(g["key"]) == key:
			spec = g
			break
	if spec.is_empty() or key not in ["potion", "rest", "elixir_atk", "elixir_def", "steel_sword", "iron_armor"] or int(spec["price"]) < 0:
		return {"ok": false, "unavailable": true, "reason": "查无此物"}
	var price := int(spec["price"])
	if bool(spec.get("unique", false)) and has_gear(key):
		return {"ok": false, "unavailable": true, "reason": "此宝已收入囊中"}
	if key == "elixir_atk" and elixirs_atk >= Catalog.MAX_ATK_ELIXIRS:
		return {"ok": false, "unavailable": true, "reason": "药力已臻化境（最多 %d 颗）" % Catalog.MAX_ATK_ELIXIRS}
	if key == "elixir_def" and elixirs_def >= Catalog.MAX_DEF_ELIXIRS:
		return {"ok": false, "unavailable": true, "reason": "药力已臻化境（最多 %d 颗）" % Catalog.MAX_DEF_ELIXIRS}
	if gold < price:
		return {"ok": false, "unavailable": false, "reason": "银两不足（需 %d 两，现余 %d 两）" % [price, gold]}
	return {"ok": true, "unavailable": false, "price": price, "name": str(spec["name"])}

func buy_shop_good(key: String) -> Dictionary:
	var offer := shop_offer(key)
	if not offer.ok:
		return {"ok": false, "reason": offer.reason}
	var price := int(offer.price)
	gold -= price
	match key:
		"potion":
			potions += 1
		"rest":
			hp = effective_max_hp()
			GameClock.advance(60.0)
		"elixir_atk":
			elixirs_atk += 1
		"elixir_def":
			elixirs_def += 1
			hp = mini(effective_max_hp(), hp + Catalog.gear_bonus("elixir_def", "hp"))
		"steel_sword":
			owned_gear.append(key)
		"iron_armor":
			owned_gear.append(key)
			hp = mini(effective_max_hp(), hp + Catalog.gear_bonus("iron_armor", "hp"))
	changed.emit()
	return {"ok": true, "name": offer.name, "price": price}

func accept_next_bounty() -> Dictionary:
	if not BountyRules.can_accept(bounty_kind, bounty_progress, bounty_goal):
		return {"ok": false, "reason": "已有悬赏在身：%s" % bounty_status_text()}
	var next_k := BountyRules.next_kind(bounty_kind, last_bounty_kind)
	var spec := BountyRules.spec(next_k)
	bounty_kind = next_k
	bounty_progress = 0
	bounty_goal = int(spec["goal"])
	changed.emit()
	return {"ok": true, "text": bounty_status_text()}

func _advance_bounty_silent(kind: String, delta: int = 1) -> Dictionary:
	var step := BountyRules.advance(kind, bounty_kind, bounty_progress, bounty_goal, delta)
	if not bool(step["changed"]):
		return {}
	bounty_progress = int(step["progress"])
	return {"completed": bool(step["completed"]), "text": bounty_status_text()}

func advance_bounty(kind: String, delta: int = 1) -> Dictionary:
	var res := _advance_bounty_silent(kind, delta)
	if not res.is_empty():
		changed.emit()
	return res

## Applies the complete bounty reward atomically and notifies subscribers once.
func claim_bounty_reward() -> Dictionary:
	if not BountyRules.can_claim(bounty_kind, bounty_progress, bounty_goal):
		return {"ok": false, "reason": "悬赏尚未完成"}
	var was := bounty_kind
	var spec := BountyRules.spec(was)
	last_bounty_kind = was
	bounty_kind = ""
	bounty_progress = 0
	bounty_goal = 0
	gold += int(spec["gold"])
	var item_id := str(spec.get("item", ""))
	var item_cnt := int(spec.get("item_count", 0))
	if item_id != "" and item_cnt > 0:
		_gain_item_silent(item_id, item_cnt)
	var lv := _apply_cultivation_silent(int(spec["cultivation"]))
	_add_reputation_silent(int(spec["reputation"]))
	changed.emit()
	return {"ok": true, "text": str(spec["done_text"]), "level_up": lv}

func bounty_status_text() -> String:
	return BountyRules.status_text(bounty_kind, bounty_progress, bounty_goal)

func is_chest_opened(chest_id: String) -> bool:
	return chest_id in opened_chests

func mark_chest_opened(chest_id: String) -> void:
	if chest_id != "" and not (chest_id in opened_chests):
		opened_chests.append(chest_id)
		changed.emit()

## 局外成长生效后的真实战斗属性（1级无道具且清溪剑意时严格等于 MAX_HP/ATTACK/DEFENSE）。
func effective_max_hp() -> int:
	var st := style_info()
	var gear_hp := Catalog.gear_bonus("iron_armor", "hp") if has_gear("iron_armor") else 0
	return MAX_HP + maxi(0, level - 1) * 8 + mini(item_count("jade_slip"), 6) * 5 \
		+ elixirs_def * Catalog.gear_bonus("elixir_def", "hp") + gear_hp + int(st.get("hp_bonus", 0))

func effective_attack() -> int:
	var st := style_info()
	var gear_atk := Catalog.gear_bonus("steel_sword", "atk") if has_gear("steel_sword") else 0
	return ATTACK + int(maxi(0, level - 1) / 2) + manual_count() * 2 + mini(item_count("whetstone"), 5) \
		+ elixirs_atk * Catalog.gear_bonus("elixir_atk", "atk") + gear_atk + int(st.get("atk_bonus", 0))

func effective_defense() -> int:
	var st := style_info()
	var gear_def := Catalog.gear_bonus("iron_armor", "def") if has_gear("iron_armor") else 0
	return DEFENSE + int(maxi(0, level - 1) / 3) + mini(int(item_count("moss") / 2), 3) \
		+ elixirs_def * Catalog.gear_bonus("elixir_def", "def") + gear_def + int(st.get("def_bonus", 0))

func battle_stats() -> Dictionary:
	return {
		"max_hp": effective_max_hp(),
		"attack": effective_attack(),
		"defense": effective_defense(),
	}

func apply_encounter_hp(delta: int) -> void:
	hp = clampi(hp + delta, 1, effective_max_hp())
	changed.emit()

func apply_battle_resources(remaining_hp: int, remaining_potions: int) -> void:
	hp = clampi(remaining_hp, 1, effective_max_hp())
	potions = maxi(0, remaining_potions)
	changed.emit()

## Atomic encounter bookkeeping before launching a wild combat encounter (1 changed emit).
func record_combat_encounter(rarity: String) -> Dictionary:
	var dirty := false
	if rarity != "":
		encounter_rarities_used.append(rarity)
		dirty = true
	var bounty_res := _advance_bounty_silent("explore", 1)
	if not bounty_res.is_empty():
		dirty = true
	if dirty:
		changed.emit()
	return bounty_res

## Atomic non-combat encounter settlement: applies rarity, explore bounty, and all
## payload rewards before emitting changed once.
func settle_encounter_reward(rarity: String, payload: Dictionary) -> Dictionary:
	var dirty := false
	var parts: Array[String] = []
	var level_up := {}
	if rarity != "":
		encounter_rarities_used.append(rarity)
		dirty = true
	var bounty_res := _advance_bounty_silent("explore", 1)
	if not bounty_res.is_empty():
		dirty = true
	var cult := int(payload.get("cultivation", 1))
	if cult > 0:
		var at_cap := level >= max_level()
		level_up = _apply_cultivation_silent(cult)
		if not at_cap:
			dirty = true
		parts.append("修为 +%d" % int(level_up.get("gained", cult)))
		if int(level_up.get("levels_gained", 0)) > 0:
			parts.append("突破至%s%d层！" % [str(level_up.get("realm", "")), int(level_up.get("level", level))])
	var item_id := str(payload.get("item", ""))
	var item_cnt := int(payload.get("item_count", 1))
	if item_id != "" and item_cnt > 0:
		if _gain_item_silent(item_id, item_cnt):
			dirty = true
		parts.append("%s ×%d" % [item_display_name(item_id), item_cnt])
	var gold_gain := int(payload.get("gold", 0))
	if gold_gain > 0:
		gold = maxi(0, gold + gold_gain)
		dirty = true
		parts.append("银两 +%d" % gold_gain)
	var rep_gain := int(payload.get("reputation", 0))
	if rep_gain != 0:
		_add_reputation_silent(rep_gain)
		dirty = true
		parts.append("声望 %+d" % rep_gain)
	var hp_delta := int(payload.get("hp_delta", 0))
	if hp_delta != 0:
		hp = clampi(hp + hp_delta, 1, effective_max_hp())
		dirty = true
		parts.append("气血 %+d" % hp_delta)
	if dirty:
		changed.emit()
	return {"parts": parts, "bounty": bounty_res, "level_up": level_up}

## Atomic battle victory resource/bounty/wild-reward settlement (1 changed emit).
func settle_battle_victory_rewards(remaining: Dictionary, is_wild: bool, wild_payload: Dictionary = {}, wild_gold: int = 15) -> Dictionary:
	var dirty := false
	if not remaining.is_empty():
		hp = clampi(int(remaining.get("hp", hp)), 1, effective_max_hp())
		potions = maxi(0, int(remaining.get("potions", potions)))
		dirty = true
	var level_up := {}
	if is_wild:
		var cult := int(wild_payload.get("cultivation", 2))
		if cult > 0:
			var at_cap := level >= max_level()
			level_up = _apply_cultivation_silent(cult)
			if not at_cap:
				dirty = true
		if wild_gold > 0:
			gold = maxi(0, gold + wild_gold)
			dirty = true
	var bounty_res := _advance_bounty_silent("combat", 1)
	if not bounty_res.is_empty():
		dirty = true
	if dirty:
		changed.emit()
	return {"bounty": bounty_res, "level_up": level_up}

func inventory_snapshot() -> Dictionary:
	return inventory.duplicate(true)

func consume_item(item_id: String, amount: int = 1) -> bool:
	if not InventoryRules.try_consume(inventory, {item_id: amount}):
		return false
	changed.emit()
	return true

func use_potion_explore() -> Dictionary:
	var cap := effective_max_hp()
	if potions <= 0:
		return {"ok": false, "reason": "行囊中已无回复药"}
	if hp >= cap:
		return {"ok": false, "reason": "气血充盈，无需服药"}
	var before := hp
	potions -= 1
	hp = mini(cap, hp + Catalog.POTION_HEAL)
	changed.emit()
	return {"ok": true, "heal": hp - before, "hp": hp, "max_hp": cap}

func craft_potion_from_herbs() -> Dictionary:
	var cost := InventoryRules.potion_recipe(inventory)
	if not InventoryRules.try_consume(inventory, cost):
		return {"ok": false, "reason": "需 2 份草药/竹叶青或 1 株银脉药苗方可煎药"}
	potions += 1
	changed.emit()
	return {"ok": true, "cost": "银脉药苗 ×1" if cost.has("herb_rare") else "山野草药 ×2"}

func meditate_heal() -> Dictionary:
	var cap := effective_max_hp()
	if hp >= cap:
		return {"ok": false, "reason": "气息平稳，气血已满"}
	var before := hp
	hp = mini(cap, hp + 18)
	changed.emit()
	return {"ok": true, "heal": hp - before, "hp": hp, "max_hp": cap}

func _gain_item_silent(item_id: String, amount: int = 1) -> bool:
	if item_id == "" or amount <= 0:
		return false
	inventory[item_id] = int(inventory.get(item_id, 0)) + amount
	return true

func gain_item(item_id: String, amount: int = 1) -> void:
	if _gain_item_silent(item_id, amount):
		changed.emit()

func item_count(item_id: String) -> int:
	return int(inventory.get(item_id, 0))

func has_item(item_id: String) -> bool:
	return item_count(item_id) > 0

func _add_reputation_silent(amount: int) -> void:
	reputation = maxi(0, reputation + amount)

func add_reputation(amount: int) -> void:
	_add_reputation_silent(amount)
	changed.emit()

func record_talk(npc_id: String) -> void:
	if npc_id == "":
		return
	talk_counts[npc_id] = int(talk_counts.get(npc_id, 0)) + 1
	changed.emit()

func talk_count(npc_id: String) -> int:
	return int(talk_counts.get(npc_id, 0))

func total_talks() -> int:
	var total := 0
	for key: String in talk_counts:
		total += int(talk_counts[key])
	return total

func record_encounter(rarity: String) -> void:
	if rarity != "":
		encounter_rarities_used.append(rarity)
		changed.emit()

func has_used_encounter_rarity(rarity: String) -> bool:
	return rarity in encounter_rarities_used

func has_used_any_encounter() -> bool:
	return not encounter_rarities_used.is_empty()

## 隐藏分支命中后唯一的持久化动作：写 dlg.hidden.* flag。
## 不改任何 quest 状态，也不解锁/锁定后续内容。
func set_hidden_flag(flag_name: String) -> bool:
	if not flag_name.begins_with("dlg.hidden."):
		push_warning("hidden flag must start with dlg.hidden.: " + flag_name)
		return false
	if flags.get(flag_name, false) != true:
		flags[flag_name] = true
		changed.emit()
	return true

## 机缘强度：等级只决定“看得懂/应付得来”，从不阻止交互。
func can_understand(band_id: String) -> bool:
	var mine := level_band_for_level()
	if mine == "1-10":
		return band_id == "1-10"
	if mine == "11-20":
		return band_id in ["1-10", "11-20"]
	return true

func default_flags() -> Dictionary:
	return {
		"battle.liheng.won": false,
		"dlg.liheng.postSeen": false,
		"battle.ch2_thug.won": false,
		"battle.ch2_gesancheng.won": false,
		"battle.ch2_liheng_spar.won": false,
		"dlg.ch2.thugPostSeen": false,
		"dlg.ch2.gesanchengPostSeen": false,
		"dlg.ch2.sparPostSeen": false,
		"dlg.ch2.lihengVouched": false,
		"battle.ch3_stair.won": false,
		"battle.ch3_chutie.won": false,
		"battle.ch3_herb_thief.won": false,
		"dlg.ch3.sendoffSeen": false,
		"dlg.ch3.stairPostSeen": false,
		"dlg.ch3.chutiePostSeen": false,
		"dlg.ch3.herbPostSeen": false,
	}

func _reset_ch3() -> void:
	ch3_main_state = "locked"
	ch3_debt_state = "locked"
	ch3_debt_receipt = null
	ch3_debt_schema = 1
	ch3_herb_state = "locked"
	ch3_herb_receipt = null
	ch3_herb_schema = 1

func _reset_player_defaults() -> void:
	hp = MAX_HP
	potions = START_POTIONS
	player_position = Vector3(-30.0, 0.0, 44.0)
	player_facing = 0
	cultivation = 0
	level = 1
	inventory = {}
	reputation = 0
	talk_counts = {}
	encounter_rarities_used = []
	gold = 30
	martial_style = "qingxi"
	owned_gear = []
	opened_chests = []
	bounty_kind = ""
	last_bounty_kind = ""
	bounty_progress = 0
	bounty_goal = 0
	elixirs_atk = 0
	elixirs_def = 0

func reset_new_game() -> void:
	flags = default_flags()
	main_state = "notAccepted"
	side_state = "locked"
	side_receipt = null
	side_schema = 1
	ch2_main_state = "locked"
	ch2_spar_state = "locked"
	ch2_spar_receipt = null
	ch2_spar_schema = 1
	ch2_tea_state = "locked"
	ch2_tea_receipt = null
	ch2_tea_schema = 1
	_reset_ch3()
	_unknown_fields = {}
	_preserved_quest_blocks = {}
	_reset_player_defaults()
	in_battle = false
	_settlement_snapshot = null
	_pending_rewards.clear()
	changed.emit()

# ---------------------------------------------------------------- flags / quests

func get_flag(name: String) -> Variant:
	return flags.get(name, null)

func is_flag_true(name: String) -> bool:
	return flags.get(name, false) == true

func commit_dialogue_flags(pending: Dictionary) -> void:
	var dirty := false
	for key: String in pending:
		if not key.begins_with("dlg."):
			push_warning("dialogue tried to set non-dlg flag: %s" % key)
			continue
		if typeof(pending[key]) != TYPE_BOOL:
			push_warning("dialogue tried to set non-bool flag: %s" % key)
			continue
		if flags.get(key, null) != pending[key]:
			flags[key] = pending[key]
			dirty = true
	if dirty:
		changed.emit()

func mark_battle_won(battle_id: String = "liheng") -> bool:
	var key := "battle.%s.won" % battle_id
	if is_flag_true(key):
		return false
	flags[key] = true
	changed.emit()
	return true

func battle_return_point(battle_id: String) -> String:
	return "battle_return.%s_victory" % battle_id

## Scene-facing battle exit: victory persists the flag + a normal save; defeat/
## retreat exits the in-battle state and deliberately writes nothing.
func leave_battle(battle_id: String, victory: bool, path: String = SaveManager.SAVE_PATH) -> Dictionary:
	in_battle = false
	if not victory:
		return {
			"ok": true, "saved": false, "newly_won": false,
			"return_point": "", "error": "",
		}
	var newly_won := mark_battle_won(battle_id)
	var saved := save_game(path)
	var saved_ok := bool(saved.get("ok", false))
	return {
		"ok": saved_ok,
		"saved": saved_ok,
		"newly_won": newly_won,
		"return_point": battle_return_point(battle_id),
		"save": saved,
		"error": str(saved.get("error", "")),
	}

func _quest_snapshot() -> Dictionary:
	return {
		"main_state": main_state,
		"side_state": side_state,
		"side_receipt": side_receipt,
		"side_schema": side_schema,
		"ch2_main_state": ch2_main_state,
		"ch2_spar_state": ch2_spar_state,
		"ch2_spar_receipt": ch2_spar_receipt,
		"ch2_spar_schema": ch2_spar_schema,
		"ch2_tea_state": ch2_tea_state,
		"ch2_tea_receipt": ch2_tea_receipt,
		"ch2_tea_schema": ch2_tea_schema,
		"ch3_main_state": ch3_main_state,
		"ch3_debt_state": ch3_debt_state,
		"ch3_debt_receipt": ch3_debt_receipt,
		"ch3_debt_schema": ch3_debt_schema,
		"ch3_herb_state": ch3_herb_state,
		"ch3_herb_receipt": ch3_herb_receipt,
		"ch3_herb_schema": ch3_herb_schema,
	}

func _apply_quest_snapshot(snap: Dictionary) -> void:
	main_state = str(snap["main_state"])
	side_state = str(snap["side_state"])
	side_receipt = snap["side_receipt"]
	side_schema = int(snap["side_schema"])
	ch2_main_state = str(snap["ch2_main_state"])
	ch2_spar_state = str(snap["ch2_spar_state"])
	ch2_spar_receipt = snap["ch2_spar_receipt"]
	ch2_spar_schema = int(snap["ch2_spar_schema"])
	ch2_tea_state = str(snap["ch2_tea_state"])
	ch2_tea_receipt = snap["ch2_tea_receipt"]
	ch2_tea_schema = int(snap["ch2_tea_schema"])
	ch3_main_state = str(snap["ch3_main_state"])
	ch3_debt_state = str(snap["ch3_debt_state"])
	ch3_debt_receipt = snap["ch3_debt_receipt"]
	ch3_debt_schema = int(snap["ch3_debt_schema"])
	ch3_herb_state = str(snap["ch3_herb_state"])
	ch3_herb_receipt = snap["ch3_herb_receipt"]
	ch3_herb_schema = int(snap["ch3_herb_schema"])

func linzhaowan_point() -> String:
	return QuestRules.linzhaowan_point(_quest_snapshot())

func liheng_point() -> String:
	return QuestRules.liheng_point(_quest_snapshot(), flags)

func is_point_visible(point: String) -> bool:
	return QuestRules.is_point_visible(_quest_snapshot(), flags, point)

func get_quest_state(quest: String) -> String:
	return QuestRules.get_quest_state(_quest_snapshot(), quest)

func _normalize_silent() -> bool:
	var snap := _quest_snapshot()
	if not QuestRules.normalize(snap):
		return false
	_apply_quest_snapshot(snap)
	return true

func normalize() -> void:
	if _normalize_silent():
		changed.emit()

func _capture_settlement() -> void:
	if _settlement_snapshot == null:
		_settlement_snapshot = _quest_snapshot()

func has_pending_settlement() -> bool:
	return _settlement_snapshot != null

func pending_rewards() -> Array[Dictionary]:
	return _pending_rewards.duplicate(true)

## Explicit rollback, used by save_game() on failure and available to the scene.
func rollback_pending_settlement() -> bool:
	if _settlement_snapshot == null:
		return false
	_apply_quest_snapshot(_settlement_snapshot as Dictionary)
	_settlement_snapshot = null
	_pending_rewards.clear()
	changed.emit()
	return true

func dispatch_quest_event(quest: String, event: String) -> Dictionary:
	var ev := QuestRules.evaluate_event(_quest_snapshot(), quest, event, flags)
	if not bool(ev["applied"]):
		return {"applied": false, "reward": false, "message": ""}
	var is_reward := bool(ev["reward"])
	if is_reward:
		_capture_settlement()
	_apply_quest_snapshot(ev["next"] as Dictionary)
	var msg := str(ev["message"])
	if is_reward:
		_pending_rewards.append({"quest": quest, "event": event, "message": msg})
		reward_granted.emit(msg)
	changed.emit()
	return {"applied": true, "reward": is_reward, "message": msg}

func quest_lines() -> Array[String]:
	return QuestRules.quest_lines(_quest_snapshot(), flags)

# ---------------------------------------------------------------- conditions

func eval_condition(cond: Dictionary) -> int:
	return QuestConditions.eval_condition(cond, get_quest_state, get_flag)

func conditions_ok(conds: Array) -> bool:
	return QuestConditions.conditions_ok(conds, get_quest_state, get_flag)

# ---------------------------------------------------------------- serialization

func unknown_fields() -> Dictionary:
	return _unknown_fields.duplicate(true)

func to_dict() -> Dictionary:
	return SaveCodec.merge_preserved(_known_dict(), _unknown_fields, _preserved_quest_blocks)

func _known_dict() -> Dictionary:
	return {
		"flags": flags.duplicate(true),
		"quests": {
			MAIN_QUEST: main_state,
			"side": {
				"schemaVersion": side_schema,
				"state": side_state,
				"rewardReceipt": side_receipt,
			},
			CH2_MAIN: ch2_main_state,
			CH2_SPAR: {
				"schemaVersion": ch2_spar_schema,
				"state": ch2_spar_state,
				"rewardReceipt": ch2_spar_receipt,
			},
			CH2_TEA: {
				"schemaVersion": ch2_tea_schema,
				"state": ch2_tea_state,
				"rewardReceipt": ch2_tea_receipt,
			},
			CH3_MAIN: ch3_main_state,
			CH3_DEBT: {
				"schemaVersion": ch3_debt_schema,
				"state": ch3_debt_state,
				"rewardReceipt": ch3_debt_receipt,
			},
			CH3_HERB: {
				"schemaVersion": ch3_herb_schema,
				"state": ch3_herb_state,
				"rewardReceipt": ch3_herb_receipt,
			},
		},
		"player": {
			"hp": hp,
			"potions": potions,
			"position": [player_position.x, player_position.y, player_position.z],
			"facing": player_facing,
			"cultivation": cultivation,
			"level": level,
			"inventory": inventory.duplicate(true),
			"reputation": reputation,
			"talk_counts": talk_counts.duplicate(true),
			"encounter_rarities_used": encounter_rarities_used.duplicate(),
			"gold": gold,
			"martial_style": martial_style,
			"owned_gear": owned_gear.duplicate(),
			"opened_chests": opened_chests.duplicate(),
			"bounty_kind": bounty_kind,
			"last_bounty_kind": last_bounty_kind,
			"bounty_progress": bounty_progress,
			"bounty_goal": bounty_goal,
			"elixirs_atk": elixirs_atk,
			"elixirs_def": elixirs_def,
		},
	}

func apply_dict(data: Dictionary) -> bool:
	var ok := true
	# Loading replaces the whole state; any unsaved reward settlement is moot.
	_settlement_snapshot = null
	_pending_rewards.clear()
	_unknown_fields = SaveCodec.collect_unknown(data)
	_preserved_quest_blocks = {}
	# Start from defaults so flags added/removed between builds do not go stale.
	flags = default_flags()
	var flags_in: Variant = data.get("flags", null)
	if typeof(flags_in) == TYPE_DICTIONARY:
		for key: String in flags_in:
			if typeof((flags_in as Dictionary)[key]) == TYPE_BOOL:
				flags[key] = (flags_in as Dictionary)[key]
			else:
				ok = false
	else:
		ok = false

	# Chapter 2/3 defaults cover v1/v2 saves that predate these blocks.
	ch2_main_state = "locked"
	ch2_spar_state = "locked"
	ch2_spar_receipt = null
	ch2_spar_schema = 1
	ch2_tea_state = "locked"
	ch2_tea_receipt = null
	ch2_tea_schema = 1
	_reset_ch3()

	var quests: Variant = data.get("quests", null)
	if typeof(quests) == TYPE_DICTIONARY:
		var qd := quests as Dictionary
		var main_value: Variant = qd.get(MAIN_QUEST, "unknown")
		main_state = str(main_value) if typeof(main_value) == TYPE_STRING else "unknown"
		if typeof(main_value) != TYPE_STRING:
			ok = false
		if qd.has("side"):
			var raw_side: Variant = qd["side"]
			var ps := SaveCodec.parse_side_block(raw_side, SIDE_STATES, SIDE_RECEIPT)
			side_schema = int(ps["schema"])
			side_state = str(ps["state"])
			side_receipt = ps["receipt"]
			if not bool(ps["ok"]):
				ok = false
			if bool(ps["preserve"]):
				_preserved_quest_blocks["side"] = SaveCodec.deep_copy(raw_side)
		else:
			side_schema = 1
			side_state = "locked"
			side_receipt = null

		var ch2_main: Variant = qd.get(CH2_MAIN, null)
		if ch2_main != null:
			if typeof(ch2_main) == TYPE_STRING:
				ch2_main_state = str(ch2_main)
			else:
				ch2_main_state = "unknown"
				ok = false
		var ch3_main: Variant = qd.get(CH3_MAIN, null)
		if ch3_main != null:
			if typeof(ch3_main) == TYPE_STRING:
				ch3_main_state = str(ch3_main)
			else:
				ch3_main_state = "unknown"
				ok = false

		for pair: Array in [
			[CH2_SPAR, "spar", CH2_SPAR_STATES, CH2_SPAR_RECEIPT],
			[CH2_TEA, "tea", CH2_TEA_STATES, CH2_TEA_RECEIPT],
			[CH3_DEBT, "debt", CH3_DEBT_STATES, CH3_DEBT_RECEIPT],
			[CH3_HERB, "herb", CH3_HERB_STATES, CH3_HERB_RECEIPT],
		]:
			var qk := str(pair[0])
			var block: Variant = qd.get(qk, null)
			if block == null:
				continue
			var parsed := SaveCodec.parse_side_block(block, pair[2] as Array[String], str(pair[3]))
			if not bool(parsed["ok"]):
				ok = false
			if bool(parsed["preserve"]):
				_preserved_quest_blocks[qk] = SaveCodec.deep_copy(block)
			match str(pair[1]):
				"spar":
					ch2_spar_schema = int(parsed["schema"])
					ch2_spar_state = str(parsed["state"])
					ch2_spar_receipt = parsed["receipt"]
				"debt":
					ch3_debt_schema = int(parsed["schema"])
					ch3_debt_state = str(parsed["state"])
					ch3_debt_receipt = parsed["receipt"]
				"herb":
					ch3_herb_schema = int(parsed["schema"])
					ch3_herb_state = str(parsed["state"])
					ch3_herb_receipt = parsed["receipt"]
				_:
					ch2_tea_schema = int(parsed["schema"])
					ch2_tea_state = str(parsed["state"])
					ch2_tea_receipt = parsed["receipt"]
	else:
		main_state = "unknown"
		side_schema = -1
		ok = false

	# Missing player fields fall back to new-game defaults, never to stale session values.
	_reset_player_defaults()
	var player: Variant = data.get("player", null)
	if typeof(player) == TYPE_DICTIONARY:
		var pd: Dictionary = player
		for key: String in ["hp", "potions", "facing"]:
			if pd.has(key) and not (typeof(pd[key]) in [TYPE_INT, TYPE_FLOAT]):
				push_warning("apply_dict: player.%s has wrong type (%s); using default" % [key, type_string(typeof(pd[key]))])
				ok = false
		if pd.has("position"):
			var pv: Variant = pd["position"]
			var pos_ok := typeof(pv) == TYPE_ARRAY and (pv as Array).size() >= 3
			if pos_ok:
				for i in 3:
					if not (typeof((pv as Array)[i]) in [TYPE_INT, TYPE_FLOAT]):
						pos_ok = false
			if not pos_ok:
				push_warning("apply_dict: player.position has wrong type; using default")
				ok = false
		hp = clampi(int(SaveCodec.number_or(pd.get("hp", MAX_HP), MAX_HP)), 0, MAX_HP)
		potions = clampi(int(SaveCodec.number_or(pd.get("potions", START_POTIONS), START_POTIONS)), 0, 99)
		var pos: Variant = pd.get("position", null)
		if typeof(pos) == TYPE_ARRAY and (pos as Array).size() >= 3:
			player_position = Vector3(
				SaveCodec.number_or((pos as Array)[0], 0.0),
				SaveCodec.number_or((pos as Array)[1], 0.0),
				SaveCodec.number_or((pos as Array)[2], 18.0),
			)
		player_facing = wrapi(int(SaveCodec.number_or(pd.get("facing", 0), 0.0)), 0, 8)
		if pd.has("cultivation"):
			if typeof(pd["cultivation"]) in [TYPE_INT, TYPE_FLOAT]:
				cultivation = maxi(0, int(SaveCodec.number_or(pd["cultivation"], 0.0)))
			else:
				ok = false
		if pd.has("level"):
			if typeof(pd["level"]) in [TYPE_INT, TYPE_FLOAT]:
				level = clampi(int(SaveCodec.number_or(pd["level"], 1.0)), 1, max_level())
			else:
				ok = false
		if pd.has("inventory"):
			if typeof(pd["inventory"]) == TYPE_DICTIONARY:
				for item_id: String in pd["inventory"]:
					var amount: Variant = (pd["inventory"] as Dictionary)[item_id]
					if typeof(amount) in [TYPE_INT, TYPE_FLOAT] and int(amount) > 0:
						inventory[item_id] = int(amount)
					else:
						ok = false
			else:
				ok = false
		if pd.has("reputation"):
			if typeof(pd["reputation"]) in [TYPE_INT, TYPE_FLOAT]:
				reputation = maxi(0, int(SaveCodec.number_or(pd["reputation"], 0.0)))
			else:
				ok = false
		if pd.has("talk_counts"):
			if typeof(pd["talk_counts"]) == TYPE_DICTIONARY:
				for npc_id: String in pd["talk_counts"]:
					var count: Variant = (pd["talk_counts"] as Dictionary)[npc_id]
					if typeof(count) in [TYPE_INT, TYPE_FLOAT] and int(count) > 0:
						talk_counts[npc_id] = int(count)
					else:
						ok = false
			else:
				ok = false
		if pd.has("gold") and typeof(pd["gold"]) in [TYPE_INT, TYPE_FLOAT]:
			gold = maxi(0, int(SaveCodec.number_or(pd["gold"], 30.0)))
		if pd.has("martial_style") and typeof(pd["martial_style"]) == TYPE_STRING and MARTIAL_STYLES.has(str(pd["martial_style"])):
			martial_style = str(pd["martial_style"])
		if pd.has("owned_gear") and typeof(pd["owned_gear"]) == TYPE_ARRAY:
			for g: Variant in (pd["owned_gear"] as Array):
				if typeof(g) == TYPE_STRING:
					owned_gear.append(str(g))
		if pd.has("opened_chests") and typeof(pd["opened_chests"]) == TYPE_ARRAY:
			for cid: Variant in (pd["opened_chests"] as Array):
				if typeof(cid) == TYPE_STRING:
					opened_chests.append(str(cid))
		if pd.has("bounty_kind") and typeof(pd["bounty_kind"]) == TYPE_STRING:
			bounty_kind = str(pd["bounty_kind"])
		if pd.has("last_bounty_kind") and typeof(pd["last_bounty_kind"]) == TYPE_STRING:
			last_bounty_kind = str(pd["last_bounty_kind"])
		if pd.has("bounty_progress") and typeof(pd["bounty_progress"]) in [TYPE_INT, TYPE_FLOAT]:
			bounty_progress = maxi(0, int(SaveCodec.number_or(pd["bounty_progress"], 0.0)))
		if pd.has("bounty_goal") and typeof(pd["bounty_goal"]) in [TYPE_INT, TYPE_FLOAT]:
			bounty_goal = maxi(0, int(SaveCodec.number_or(pd["bounty_goal"], 0.0)))
		if pd.has("elixirs_atk") and typeof(pd["elixirs_atk"]) in [TYPE_INT, TYPE_FLOAT]:
			elixirs_atk = clampi(int(SaveCodec.number_or(pd["elixirs_atk"], 0.0)), 0, Catalog.MAX_ATK_ELIXIRS)
		if pd.has("elixirs_def") and typeof(pd["elixirs_def"]) in [TYPE_INT, TYPE_FLOAT]:
			elixirs_def = clampi(int(SaveCodec.number_or(pd["elixirs_def"], 0.0)), 0, Catalog.MAX_DEF_ELIXIRS)
		if pd.has("encounter_rarities_used") and typeof(pd["encounter_rarities_used"]) == TYPE_ARRAY:
			for er: Variant in (pd["encounter_rarities_used"] as Array):
				if typeof(er) == TYPE_STRING and not (str(er) in encounter_rarities_used):
					encounter_rarities_used.append(str(er))
		# 允许高境界或穿宝甲后存档里的 hp 保留至 effective_max_hp
		if pd.has("hp") and typeof(pd["hp"]) in [TYPE_INT, TYPE_FLOAT]:
			hp = clampi(int(SaveCodec.number_or(pd["hp"], float(MAX_HP))), 0, effective_max_hp())
	elif player != null:
		ok = false
	in_battle = false
	_normalize_silent()
	changed.emit()
	return ok

func set_in_battle(active: bool) -> void:
	in_battle = active

func save_game(path: String = SaveManager.SAVE_PATH) -> Dictionary:
	if in_battle:
		SaveManager.test_fail_stage = ""  # blocked saves also disarm the test hook
		return {"ok": false, "error": "战斗中不能存档", "blocked": true}
	var res: Dictionary = SaveManager.save_state(to_dict(), path)
	if res.get("ok", false):
		# Reward receipt + state are now durable: commit the settlement.
		_settlement_snapshot = null
		_pending_rewards.clear()
	else:
		# DQ-05: no durable save means no reward; restore pre-settlement quests.
		res["rolled_back"] = rollback_pending_settlement()
	return res

func load_game(path: String = SaveManager.SAVE_PATH) -> Dictionary:
	var res: Dictionary = SaveManager.load_state(path)
	if res.get("ok", false):
		apply_dict(res.get("data", {}))
		return res
	normalize()
	return res
