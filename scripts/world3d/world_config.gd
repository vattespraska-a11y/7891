extends RefCounted
## Static world descriptors (Type Object catalog) loaded from res://data/world_config.json.
## Keeps realm lighting presets, 13 story NPC spawn descriptors, and spatial/LOD budgets data-driven.
const DATA: Dictionary = preload("res://data/world_config.json").data

static func cell_size_m() -> float:
	var grid: Dictionary = DATA.get("spatial_grid", {}) as Dictionary
	return maxf(2.0, float(grid.get("cell_size_m", 16.0)))

static func lod_budgets() -> Dictionary:
	var raw: Dictionary = DATA.get("lod_budgets", {}) as Dictionary
	var out := {
		"visitors": int(raw.get("visitors", 2)),
		"residents": int(raw.get("residents", 3)),
		"hysteresis_m": float(raw.get("hysteresis_m", 0.4)),
		"interval_s": float(raw.get("interval_s", 0.2)),
	}
	out.make_read_only()
	return out

static func realms() -> Dictionary:
	var raw: Dictionary = DATA.get("realms", {}) as Dictionary
	var out := {}
	for key: String in raw:
		var row: Dictionary = (raw[key] as Dictionary).duplicate(true)
		var sp: Array = row.get("spawn", [-30.0, 44.0]) as Array
		var rot: Array = row.get("sun_rot_deg", [-42.0, -135.0, 0.0]) as Array
		row["spawn_vec"] = Vector2(float(sp[0]), float(sp[1]))
		row["sun_rot_vec"] = Vector3(float(rot[0]), float(rot[1]), float(rot[2]))
		row["sun_energy"] = float(row.get("sun_energy", 1.15))
		row["ambient_lighten"] = float(row.get("ambient_lighten", 0.22))
		row["ambient_energy"] = float(row.get("ambient_energy", 0.48))
		row["fog_density"] = float(row.get("fog_density", 0.0038))
		row.make_read_only()
		out[key] = row
	out.make_read_only()
	return out

static func realm(realm_id: String) -> Dictionary:
	var table := realms()
	return table.get(realm_id, table["village"]) as Dictionary

static func story_npcs() -> Array:
	var rows: Array = []
	for item_var: Variant in DATA.get("story_npcs", []):
		if typeof(item_var) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = (item_var as Dictionary).duplicate(true)
		var h: Variant = row.get("home", [0.0, 0.0])
		if typeof(h) == TYPE_ARRAY and (h as Array).size() >= 2:
			row["home"] = Vector2(float((h as Array)[0]), float((h as Array)[1]))
		row["story"] = bool(row.get("story", true))
		row.make_read_only()
		rows.append(row)
	rows.make_read_only()
	return rows
