extends RefCounted
## Pure bounty rules. Only GameState owns mutable bounty progress and emits changed.
const Catalog := preload("res://scripts/inventory/item_catalog.gd")

static func spec(kind: String) -> Dictionary:
	var table := Catalog.bounties()
	if table.has(kind):
		return table[kind] as Dictionary
	return {}

static func next_kind(current_kind: String, last_kind: String) -> String:
	var prev := current_kind if current_kind != "" else last_kind
	return "explore" if prev == "combat" else "combat"

static func can_accept(kind: String, progress: int, goal: int) -> bool:
	return kind == "" or progress >= goal

static func can_claim(kind: String, progress: int, goal: int) -> bool:
	return not spec(kind).is_empty() and goal > 0 and progress >= goal

static func advance(target_kind: String, current_kind: String, progress: int, goal: int, delta: int) -> Dictionary:
	if delta <= 0 or current_kind != target_kind or goal <= 0 or progress >= goal:
		return {"changed": false, "progress": progress, "completed": false}
	var next_progress := mini(goal, progress + delta)
	return {
		"changed": next_progress != progress,
		"progress": next_progress,
		"completed": next_progress >= goal,
	}

static func status_text(kind: String, progress: int, goal: int) -> String:
	if kind == "":
		return ""
	var row := spec(kind)
	var title := str(row.get("title", "悬赏 · 探访机缘或宝箱"))
	if progress >= goal:
		return "%s（已完成！回行囊/村口领赏）" % title
	return "%s（%d / %d）" % [title, progress, goal]
