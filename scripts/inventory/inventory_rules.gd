extends RefCounted
## Inventory operations run synchronously. Only the state owner emits changed.

static func potion_recipe(stock: Dictionary) -> Dictionary:
	if int(stock.get("herb_rare", 0)) > 0:
		return {"herb_rare": 1}
	var herbs := int(stock.get("herb", 0))
	if herbs >= 2:
		return {"herb": 2}
	if herbs == 1:
		return {"herb": 1, "bamboo_leaf": 1}
	return {"bamboo_leaf": 2}

## Validate every debit before writing anything. Empty stacks are removed.
static func try_consume(stock: Dictionary, cost: Dictionary) -> bool:
	if cost.is_empty():
		return false
	for key: String in cost:
		if key.is_empty() or cost[key] <= 0 or int(stock.get(key, 0)) < cost[key]:
			return false
	for key: String in cost:
		var remaining := int(stock[key]) - int(cost[key])
		if remaining == 0:
			stock.erase(key)
		else:
			stock[key] = remaining
	return true
