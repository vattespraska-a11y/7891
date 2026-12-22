extends RefCounted
## Pure save serialization codec: unknown-field preservation, integral float
## restoration, and side-quest block validation. Save schema stays v1-v3 compatible.
const QuestRules := preload("res://scripts/quest/quest_rules.gd")

const KNOWN_TOP_KEYS: Array[String] = ["flags", "quests", "player", "version", "saved_at"]
const KNOWN_QUEST_KEYS: Array[String] = [
	QuestRules.MAIN_QUEST, "side",
	QuestRules.CH2_MAIN, QuestRules.CH2_SPAR, QuestRules.CH2_TEA,
	QuestRules.CH3_MAIN, QuestRules.CH3_DEBT, QuestRules.CH3_HERB,
]
const QUEST_BLOCK_KEYS: Array[String] = [
	"side", QuestRules.CH2_SPAR, QuestRules.CH2_TEA, QuestRules.CH3_DEBT, QuestRules.CH3_HERB,
]
const KNOWN_BLOCK_FIELDS: Array[String] = ["schemaVersion", "state", "rewardReceipt"]
const KNOWN_PLAYER_KEYS: Array[String] = [
	"hp", "potions", "position", "facing",
	"cultivation", "level", "inventory", "reputation", "talk_counts", "encounter_rarities_used",
	"gold", "martial_style", "owned_gear", "opened_chests",
	"bounty_kind", "last_bounty_kind", "bounty_progress", "bounty_goal", "elixirs_atk", "elixirs_def",
]

static func deep_copy(v: Variant) -> Variant:
	if typeof(v) == TYPE_DICTIONARY or typeof(v) == TYPE_ARRAY:
		return v.duplicate(true)
	return v

## Godot's JSON parser reads every number as float; write integral values of
## preserved unknown fields back as ints so "3" stays "3" (not "3.0").
static func restore_ints(v: Variant) -> Variant:
	match typeof(v):
		TYPE_FLOAT:
			var f: float = v
			if is_finite(f) and f == floorf(f) and absf(f) <= 9007199254740992.0:
				return int(f)
			return f
		TYPE_ARRAY:
			var arr: Array = []
			for item: Variant in v:
				arr.append(restore_ints(item))
			return arr
		TYPE_DICTIONARY:
			var d := {}
			for key: Variant in v:
				d[key] = restore_ints((v as Dictionary)[key])
			return d
	return v

static func number_or(value: Variant, fallback: float) -> float:
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		return float(value)
	return fallback

static func collect_unknown(data: Dictionary) -> Dictionary:
	var out := {"top": {}, "quests": {}, "blocks": {}, "player": {}}
	for key: Variant in data:
		if not (str(key) in KNOWN_TOP_KEYS):
			(out["top"] as Dictionary)[key] = deep_copy(data[key])
	var quests: Variant = data.get("quests", null)
	if typeof(quests) == TYPE_DICTIONARY:
		var qd := quests as Dictionary
		for key: Variant in qd:
			if not (str(key) in KNOWN_QUEST_KEYS):
				(out["quests"] as Dictionary)[key] = deep_copy(qd[key])
		for qk: String in QUEST_BLOCK_KEYS:
			var block: Variant = qd.get(qk, null)
			if typeof(block) == TYPE_DICTIONARY:
				var extra := {}
				for key: Variant in (block as Dictionary):
					if not (str(key) in KNOWN_BLOCK_FIELDS):
						extra[key] = deep_copy((block as Dictionary)[key])
				if not extra.is_empty():
					(out["blocks"] as Dictionary)[qk] = extra
	var player: Variant = data.get("player", null)
	if typeof(player) == TYPE_DICTIONARY:
		var pd := player as Dictionary
		for key: Variant in pd:
			if not (str(key) in KNOWN_PLAYER_KEYS):
				(out["player"] as Dictionary)[key] = deep_copy(pd[key])
	return out

static func merge_preserved(out: Dictionary, unknown_fields: Dictionary, preserved_blocks: Dictionary) -> Dictionary:
	var quests: Dictionary = out["quests"]
	for pqk: Variant in preserved_blocks:
		quests[pqk] = restore_ints(deep_copy(preserved_blocks[pqk]))
	if unknown_fields.is_empty():
		return out
	for key: Variant in unknown_fields.get("top", {}):
		if not out.has(key):
			out[key] = restore_ints((unknown_fields["top"] as Dictionary)[key])
	for key: Variant in unknown_fields.get("quests", {}):
		if not quests.has(key):
			quests[key] = restore_ints((unknown_fields["quests"] as Dictionary)[key])
	for qk: Variant in unknown_fields.get("blocks", {}):
		if preserved_blocks.has(qk):
			continue
		var block: Variant = quests.get(qk, null)
		if typeof(block) == TYPE_DICTIONARY:
			var b_extra: Dictionary = (unknown_fields["blocks"] as Dictionary)[qk]
			for key: Variant in b_extra:
				if not (block as Dictionary).has(key):
					(block as Dictionary)[key] = restore_ints(b_extra[key])
	var player: Dictionary = out["player"]
	for key: Variant in unknown_fields.get("player", {}):
		if not player.has(key):
			player[key] = restore_ints((unknown_fields["player"] as Dictionary)[key])
	return out

## Parses a single side-quest block. Returns {schema, state, receipt, ok, preserve}.
static func parse_side_block(block: Variant, valid_states: Array[String], expected_receipt: String) -> Dictionary:
	if typeof(block) != TYPE_DICTIONARY:
		return {"schema": -1, "state": "disabled", "receipt": null, "ok": false, "preserve": true}
	var bd := block as Dictionary
	var sc_raw: Variant = bd.get("schemaVersion", 1)
	var sc_ok := (typeof(sc_raw) in [TYPE_INT, TYPE_FLOAT]) and float(sc_raw) == float(int(sc_raw))
	var schema := int(sc_raw) if sc_ok else -1
	var state_value: Variant = bd.get("state", "locked")
	var state_str := str(state_value) if typeof(state_value) == TYPE_STRING else "disabled"
	var receipt: Variant = bd.get("rewardReceipt", null)
	var rc_ok := receipt == null or typeof(receipt) == TYPE_STRING
	var ok := typeof(state_value) == TYPE_STRING and rc_ok
	var valid := schema == 1 and (state_str in valid_states) and rc_ok \
		and QuestRules.side_receipt_consistent(state_str, receipt, expected_receipt)
	if not valid:
		return {
			"schema": schema,
			"state": "disabled",
			"receipt": receipt if rc_ok else null,
			"ok": ok,
			"preserve": true,
		}
	return {"schema": schema, "state": state_str, "receipt": receipt, "ok": ok, "preserve": false}
