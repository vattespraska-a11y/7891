extends RefCounted
## Static definitions only. Runtime state belongs to GameState.
const DATA: Dictionary = preload("res://data/catalog.json").data
const RULES: Dictionary = DATA["rules"]
const POTION_HEAL := int(RULES["potion_heal"])
const MAX_ATK_ELIXIRS := int(RULES["max_atk_elixirs"])
const MAX_DEF_ELIXIRS := int(RULES["max_def_elixirs"])
const SEASON_KEYS: Array[String] = ["spring", "summer", "autumn", "winter"]

static func _rule_ints() -> Dictionary:
	var values := RULES.duplicate()
	for key: String in values:
		values[key] = int(values[key])
	return values

static func item_field(field: String) -> Dictionary:
	var values := {}
	for key: String in DATA["items"]:
		values[key] = DATA["items"][key][field]
	values.make_read_only()
	return values

static func styles() -> Dictionary:
	var result: Dictionary = DATA["martial_styles"].duplicate(true)
	for row: Dictionary in result.values():
		for field in ["atk_bonus", "def_bonus", "hp_bonus", "ult_posture", "ult_heal", "ult_qi"]:
			row[field] = int(row[field])
		for ffield in ["ult_mult", "parry_mult"]:
			row[ffield] = float(row[ffield])
		row["ult_guard"] = bool(row["ult_guard"])
		row.make_read_only()
	result.make_read_only()
	return result

static func style_for(style_id: String) -> Dictionary:
	var table := styles()
	return table.get(style_id, table["qingxi"]) as Dictionary

static func goods() -> Array:
	var rows: Array = DATA["shop_goods"].duplicate(true)
	var values := _rule_ints()
	for row: Dictionary in rows:
		row["price"] = int(row["price"])
		row["desc"] = str(row["desc"]).format(values)
		row.make_read_only()
	rows.make_read_only()
	return rows

static func good_name(key: String) -> String:
	for row: Dictionary in DATA["shop_goods"]:
		if str(row.get("key", "")) == key:
			return str(row.get("name", key))
	return key

static func gear_bonuses() -> Dictionary:
	var result: Dictionary = DATA["gear_bonuses"].duplicate(true)
	for row: Dictionary in result.values():
		for field in ["atk", "def", "hp"]:
			row[field] = int(row[field])
		row.make_read_only()
	result.make_read_only()
	return result

static func gear_bonus(key: String, stat: String) -> int:
	var table: Dictionary = DATA["gear_bonuses"]
	if not table.has(key):
		return 0
	return int((table[key] as Dictionary).get(stat, 0))

static func bounties() -> Dictionary:
	var result: Dictionary = DATA["bounties"].duplicate(true)
	var items: Dictionary = DATA["items"]
	for kind: String in result:
		var row: Dictionary = result[kind]
		for field in ["goal", "gold", "cultivation", "reputation", "item_count"]:
			row[field] = int(row[field])
		var item_id := str(row.get("item", ""))
		var item_name := str((items.get(item_id, {}) as Dictionary).get("name", item_id))
		var fmt := {
			"gold": row["gold"],
			"cultivation": row["cultivation"],
			"reputation": row["reputation"],
			"item_count": row["item_count"],
			"item_name": item_name,
		}
		row["done_text"] = str(row["done_text"]).format(fmt)
		row.make_read_only()
	result.make_read_only()
	return result

static func loading_tips() -> Array[String]:
	var values := _rule_ints()
	var tips: Array[String] = []
	for raw: Variant in DATA.get("loading_tips", []):
		var text := str(raw).format(values).strip_edges()
		if not text.is_empty():
			tips.append(text)
	return tips

static func season_flavour(season_index: int, weather: String = "clear") -> String:
	var table: Dictionary = DATA.get("season_flavour", {})
	var idx := clampi(season_index, 0, SEASON_KEYS.size() - 1)
	var season_key := SEASON_KEYS[idx]
	var entry: Dictionary = table.get(season_key, {}) as Dictionary
	if entry.is_empty():
		return ""
	var w := weather
	if season_key == "winter" and w == "rain":
		w = "snow"
	if entry.has(w):
		return str(entry[w])
	return str(entry.get("clear", ""))
