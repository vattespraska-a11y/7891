extends RefCounted
## Stateless presentation. Never cache mutable inventory or debit the player.
const Catalog := preload("res://scripts/inventory/item_catalog.gd")

static func bag_text(state: Node) -> String:
	var need: int = state.xp_to_next(state.level)
	var xp_str := "%d / %d" % [state.cultivation, need] if need > 0 else "已圆满"
	var st: Dictionary = state.style_info()
	var gear_names: Array[String] = []
	for gear_key: String in ["steel_sword", "iron_armor"]:
		if state.has_gear(gear_key):
			gear_names.append(Catalog.good_name(gear_key))
	var gear_str := "、".join(PackedStringArray(gear_names)) if not gear_names.is_empty() else "素衣铁剑"
	var lines: Array[String] = [
		"境界　%s · 第 %d 层（修为 %s）　银两 %d 两　声望 %d" % [state.realm_name(), state.level, xp_str, state.gold, state.reputation],
		"气血　%d / %d　　攻击　%d　　防御　%d　　药 × %d　　装备：%s" % [
			state.hp, state.effective_max_hp(),
			state.effective_attack(), state.effective_defense(), state.potions, gear_str
		],
		"当前心法：%s（%s）" % [str(st["name"]), str(st["desc"])],
		"————————————————————————",
	]
	var btxt: String = state.bounty_status_text()
	if btxt != "":
		lines.append("【" + btxt + "】")
	var stock: Dictionary = state.inventory_snapshot()
	if stock.is_empty():
		lines.append("行囊尚空。按 [F] 施展听风剑意，探察附近的人物与机缘。")
	else:
		var keys: Array = stock.keys()
		keys.sort()
		for k_var: Variant in keys:
			var k := str(k_var)
			var cnt := int(stock[k])
			if cnt <= 0:
				continue
			lines.append("· %s ×%d　—　%s" % [state.item_display_name(k), cnt, state.item_description(k)])
	return "\n".join(PackedStringArray(lines))

static func shop_button(state: Node, spec: Dictionary) -> Dictionary:
	var offer: Dictionary = state.shop_offer(spec["key"])
	return {
		"text": "已满/已购" if offer.unavailable else "%d 两购买" % int(spec["price"]),
		"disabled": not offer.ok,
	}
