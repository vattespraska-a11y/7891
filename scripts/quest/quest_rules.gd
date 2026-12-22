extends RefCounted
## Pure story quest state machine, NPC point visibility, and quest journal text.
## GameState owns runtime quest variables, settlement snapshots, and signal emission.

const MAIN_QUEST := "main.zhouCommission"
const SIDE_QUEST := "side.bambooCompanions"
const SIDE_RECEIPT := "bambooCompanions.v1.promise"

const CH2_MAIN := "main.ch2Herbs"
const CH2_SPAR := "side.ch2Spar"
const CH2_TEA := "side.ch2Tea"
const CH2_SPAR_RECEIPT := "ch2Spar.v1.reward"
const CH2_TEA_RECEIPT := "ch2Tea.v1.reward"

const CH3_MAIN := "main.ch3Hermitage"
const CH3_DEBT := "side.ch3Debt"
const CH3_HERB := "side.ch3Herb"
const CH3_DEBT_RECEIPT := "ch3Debt.v1.reward"
const CH3_HERB_RECEIPT := "ch3Herb.v1.reward"

const MAIN_STATES: Array[String] = ["notAccepted", "accepted", "delivered", "unknown"]
const SIDE_STATES: Array[String] = [
	"locked", "available", "accepted", "girlMet", "bothMet", "ready",
	"completed", "legacyClosed", "disabled",
]
const CH2_MAIN_STATES: Array[String] = [
	"locked", "available", "accepted", "toldByLiheng", "stationCleared", "completed", "unknown",
]
const CH2_SPAR_STATES: Array[String] = ["locked", "available", "completed", "disabled"]
const CH2_TEA_STATES: Array[String] = [
	"locked", "available", "accepted", "told", "completed", "disabled",
]
const CH3_MAIN_STATES: Array[String] = [
	"locked", "available", "accepted", "stairCleared", "gateHeld", "completed", "unknown",
]
const CH3_DEBT_STATES: Array[String] = [
	"locked", "available", "accepted", "delivered", "completed", "disabled",
]
const CH3_HERB_STATES: Array[String] = ["locked", "available", "completed", "disabled"]

const VISIBILITY_POINTS: Array[String] = [
	"village.zhoubo", "village.mingcheng", "bamboo.liheng", "bamboo.linzhaowan",
	"gate.liheng", "gate.linzhaowan", "yiting.gesancheng", "yiting.linzhaowan",
	"stair.dashou", "stair.linzhaowan", "hermitage.chutie", "hermitage.linzhaowan",
	"hermitage.wensu",
]

const NPC_POINTS := {
	"linzhaowan": ["bamboo.linzhaowan", "gate.linzhaowan", "yiting.linzhaowan", "stair.linzhaowan", "hermitage.linzhaowan"],
	"liheng": ["bamboo.liheng", "gate.liheng"],
	"zhoubo": ["village.zhoubo"],
	"mingcheng": ["village.mingcheng"],
	"gesancheng": ["yiting.gesancheng"],
	"stair_dashou": ["stair.dashou"],
	"chutie": ["hermitage.chutie"],
	"wensu": ["hermitage.wensu"],
}

static func _flag_true(flags: Dictionary, key: String) -> bool:
	return flags.get(key, false) == true

static func side_receipt_consistent(state_str: String, receipt: Variant, expected_receipt: String) -> bool:
	if state_str == "completed":
		return typeof(receipt) == TYPE_STRING and str(receipt) == expected_receipt
	if state_str == "disabled":
		return true
	return receipt == null

static func get_quest_state(q: Dictionary, quest: String) -> String:
	var main_s := str(q["main_state"])
	if quest == MAIN_QUEST:
		return main_s if main_s in MAIN_STATES else "unknown"
	if quest == SIDE_QUEST:
		if int(q["side_schema"]) != 1:
			return "disabled"
		var s := str(q["side_state"])
		return s if s in SIDE_STATES else "disabled"
	if quest == CH2_MAIN:
		if main_s == "unknown":
			return "unknown"
		var s := str(q["ch2_main_state"])
		return s if s in CH2_MAIN_STATES else "unknown"
	if quest == CH2_SPAR:
		if int(q["ch2_spar_schema"]) != 1:
			return "disabled"
		var s := str(q["ch2_spar_state"])
		return s if s in CH2_SPAR_STATES else "disabled"
	if quest == CH2_TEA:
		if int(q["ch2_tea_schema"]) != 1:
			return "disabled"
		var s := str(q["ch2_tea_state"])
		return s if s in CH2_TEA_STATES else "disabled"
	if quest == CH3_MAIN:
		if get_quest_state(q, CH2_MAIN) == "unknown":
			return "unknown"
		var s := str(q["ch3_main_state"])
		return s if s in CH3_MAIN_STATES else "unknown"
	if quest == CH3_DEBT:
		if int(q["ch3_debt_schema"]) != 1:
			return "disabled"
		var s := str(q["ch3_debt_state"])
		return s if s in CH3_DEBT_STATES else "disabled"
	if quest == CH3_HERB:
		if int(q["ch3_herb_schema"]) != 1:
			return "disabled"
		var s := str(q["ch3_herb_state"])
		return s if s in CH3_HERB_STATES else "disabled"
	return "unknown"

static func _normalize_side(q: Dictionary, state_key: String, schema_key: String, receipt_key: String, valid_states: Array[String], expected_receipt: String) -> bool:
	var dirty := false
	if int(q[schema_key]) != 1:
		if str(q[state_key]) != "disabled":
			q[state_key] = "disabled"
			dirty = true
	elif not (str(q[state_key]) in valid_states) or not side_receipt_consistent(str(q[state_key]), q[receipt_key], expected_receipt):
		q[state_key] = "disabled"
		dirty = true
	return dirty

## Normalizes quest snapshot q in-place and returns true if any field changed.
static func normalize(q: Dictionary) -> bool:
	var dirty := false
	if not (str(q["main_state"]) in MAIN_STATES):
		q["main_state"] = "unknown"
		dirty = true
	if int(q["side_schema"]) == 1:
		if not (str(q["side_state"]) in SIDE_STATES) or not side_receipt_consistent(str(q["side_state"]), q["side_receipt"], SIDE_RECEIPT):
			q["side_state"] = "disabled"
			dirty = true
		if str(q["main_state"]) == "delivered":
			if str(q["side_state"]) in ["locked", "available"]:
				q["side_state"] = "legacyClosed"
				dirty = true
			elif str(q["side_state"]) == "bothMet":
				q["side_state"] = "ready"
				dirty = true
		elif str(q["main_state"]) == "accepted" and str(q["side_state"]) == "locked":
			q["side_state"] = "available"
			dirty = true
	elif str(q["side_state"]) != "disabled":
		q["side_state"] = "disabled"
		dirty = true

	if not (str(q["ch2_main_state"]) in CH2_MAIN_STATES):
		q["ch2_main_state"] = "unknown"
		dirty = true
	dirty = _normalize_side(q, "ch2_spar_state", "ch2_spar_schema", "ch2_spar_receipt", CH2_SPAR_STATES, CH2_SPAR_RECEIPT) or dirty
	dirty = _normalize_side(q, "ch2_tea_state", "ch2_tea_schema", "ch2_tea_receipt", CH2_TEA_STATES, CH2_TEA_RECEIPT) or dirty

	if str(q["main_state"]) == "delivered" and str(q["ch2_main_state"]) == "locked":
		q["ch2_main_state"] = "available"
		dirty = true
	if str(q["ch2_main_state"]) in ["toldByLiheng", "stationCleared", "completed"]:
		if str(q["ch2_spar_state"]) == "locked":
			q["ch2_spar_state"] = "available"
			dirty = true
		if str(q["ch2_tea_state"]) == "locked":
			q["ch2_tea_state"] = "available"
			dirty = true

	if not (str(q["ch3_main_state"]) in CH3_MAIN_STATES):
		q["ch3_main_state"] = "unknown"
		dirty = true
	dirty = _normalize_side(q, "ch3_debt_state", "ch3_debt_schema", "ch3_debt_receipt", CH3_DEBT_STATES, CH3_DEBT_RECEIPT) or dirty
	dirty = _normalize_side(q, "ch3_herb_state", "ch3_herb_schema", "ch3_herb_receipt", CH3_HERB_STATES, CH3_HERB_RECEIPT) or dirty

	if str(q["ch2_main_state"]) == "completed" and str(q["ch3_main_state"]) == "locked":
		q["ch3_main_state"] = "available"
		dirty = true
	if str(q["ch3_main_state"]) in ["gateHeld", "completed"]:
		if str(q["ch3_debt_state"]) == "locked":
			q["ch3_debt_state"] = "available"
			dirty = true
		if str(q["ch3_herb_state"]) == "locked":
			q["ch3_herb_state"] = "available"
			dirty = true
	return dirty

## Pure quest transition: works on a copy of q and returns {applied, reward, message, next}.
static func evaluate_event(q: Dictionary, quest: String, event: String, flags: Dictionary) -> Dictionary:
	var next := q.duplicate(true)
	var result := {"applied": false, "reward": false, "message": "", "next": next}
	if quest == MAIN_QUEST:
		if event == "accept" and str(next["main_state"]) == "notAccepted":
			next["main_state"] = "accepted"
			normalize(next)
			result["applied"] = true
		elif event == "deliver" and str(next["main_state"]) == "accepted" and _flag_true(flags, "battle.liheng.won"):
			next["main_state"] = "delivered"
			normalize(next)
			result["applied"] = true
	elif quest == SIDE_QUEST:
		if event == "talkZhou":
			if str(next["side_state"]) == "available" and str(next["main_state"]) == "accepted":
				next["side_state"] = "accepted"
				result["applied"] = true
			elif str(next["side_state"]) == "ready" and str(next["main_state"]) == "delivered" \
					and _flag_true(flags, "battle.liheng.won") and next["side_receipt"] == null:
				next["side_state"] = "completed"
				next["side_receipt"] = SIDE_RECEIPT
				result["applied"] = true
				result["reward"] = true
				result["message"] = "同行之约"
		elif event == "talkGirl" and str(next["side_state"]) == "accepted" and str(next["main_state"]) in ["accepted", "delivered"]:
			next["side_state"] = "girlMet"
			result["applied"] = true
		elif event == "talkMonk" and str(next["side_state"]) == "girlMet":
			next["side_state"] = "bothMet"
			normalize(next)
			result["applied"] = true
	elif quest == CH2_MAIN:
		if event == "accept" and str(next["ch2_main_state"]) == "available":
			next["ch2_main_state"] = "accepted"
			normalize(next)
			result["applied"] = true
		elif event == "hearLiheng" and str(next["ch2_main_state"]) == "accepted" and _flag_true(flags, "battle.ch2_thug.won"):
			next["ch2_main_state"] = "toldByLiheng"
			normalize(next)
			result["applied"] = true
		elif event == "recoverPack" and str(next["ch2_main_state"]) == "toldByLiheng" and _flag_true(flags, "battle.ch2_gesancheng.won"):
			next["ch2_main_state"] = "stationCleared"
			normalize(next)
			result["applied"] = true
		elif event == "finish" and str(next["ch2_main_state"]) == "stationCleared":
			next["ch2_main_state"] = "completed"
			normalize(next)
			result["applied"] = true
	elif quest == CH2_SPAR:
		if event == "settle" and str(next["ch2_spar_state"]) == "available" \
				and _flag_true(flags, "battle.ch2_liheng_spar.won") and next["ch2_spar_receipt"] == null:
			next["ch2_spar_state"] = "completed"
			next["ch2_spar_receipt"] = CH2_SPAR_RECEIPT
			result["applied"] = true
			result["reward"] = true
			result["message"] = "再领一刀"
	elif quest == CH2_TEA:
		if event == "talkMonk":
			if str(next["ch2_tea_state"]) == "available":
				next["ch2_tea_state"] = "accepted"
				result["applied"] = true
			elif str(next["ch2_tea_state"]) == "told" and next["ch2_tea_receipt"] == null:
				next["ch2_tea_state"] = "completed"
				next["ch2_tea_receipt"] = CH2_TEA_RECEIPT
				result["applied"] = true
				result["reward"] = true
				result["message"] = "一碗粗茶"
		elif event == "talkLiheng" and str(next["ch2_tea_state"]) == "accepted":
			next["ch2_tea_state"] = "told"
			result["applied"] = true
	elif quest == CH3_MAIN:
		if event == "accept" and str(next["ch3_main_state"]) == "available":
			next["ch3_main_state"] = "accepted"
			result["applied"] = true
		elif event == "clearStair" and str(next["ch3_main_state"]) == "accepted" and _flag_true(flags, "battle.ch3_stair.won"):
			next["ch3_main_state"] = "stairCleared"
			result["applied"] = true
		elif event == "holdGate" and str(next["ch3_main_state"]) == "stairCleared" and _flag_true(flags, "battle.ch3_chutie.won"):
			next["ch3_main_state"] = "gateHeld"
			normalize(next)
			result["applied"] = true
		elif event == "finish" and str(next["ch3_main_state"]) == "gateHeld":
			next["ch3_main_state"] = "completed"
			result["applied"] = true
	elif quest == CH3_DEBT:
		if event == "talkLiheng":
			if str(next["ch3_debt_state"]) == "available":
				next["ch3_debt_state"] = "accepted"
				result["applied"] = true
			elif str(next["ch3_debt_state"]) == "delivered" and next["ch3_debt_receipt"] == null:
				next["ch3_debt_state"] = "completed"
				next["ch3_debt_receipt"] = CH3_DEBT_RECEIPT
				result["applied"] = true
				result["reward"] = true
				result["message"] = "另一半账"
		elif event == "talkWensu" and str(next["ch3_debt_state"]) == "accepted":
			next["ch3_debt_state"] = "delivered"
			result["applied"] = true
	elif quest == CH3_HERB:
		if event == "settle" and str(next["ch3_herb_state"]) == "available" \
				and _flag_true(flags, "battle.ch3_herb_thief.won") and next["ch3_herb_receipt"] == null:
			next["ch3_herb_state"] = "completed"
			next["ch3_herb_receipt"] = CH3_HERB_RECEIPT
			result["applied"] = true
			result["reward"] = true
			result["message"] = "雪见草"
	return result

static func linzhaowan_point(q: Dictionary) -> String:
	var eff_ch2 := get_quest_state(q, CH2_MAIN)
	var eff_ch3 := get_quest_state(q, CH3_MAIN)
	if eff_ch2 == "completed":
		match eff_ch3:
			"accepted":
				return "stair.linzhaowan"
			"stairCleared", "gateHeld", "completed":
				return "hermitage.linzhaowan"
		return "gate.linzhaowan"
	match eff_ch2:
		"accepted":
			return "gate.linzhaowan"
		"toldByLiheng", "stationCleared":
			return "yiting.linzhaowan"
	return "bamboo.linzhaowan"

static func liheng_point(q: Dictionary, flags: Dictionary) -> String:
	var eff_ch2 := get_quest_state(q, CH2_MAIN)
	if eff_ch2 in ["accepted", "toldByLiheng", "stationCleared", "completed"]:
		return "gate.liheng"
	if not _flag_true(flags, "battle.liheng.won"):
		return "bamboo.liheng"
	return ""

static func is_point_visible(q: Dictionary, flags: Dictionary, point: String) -> bool:
	var eff_ch2 := get_quest_state(q, CH2_MAIN)
	var eff_ch3 := get_quest_state(q, CH3_MAIN)
	var ch3_live := eff_ch2 == "completed" and eff_ch3 != "unknown"
	match point:
		"village.zhoubo", "village.mingcheng":
			return true
		"bamboo.linzhaowan", "gate.linzhaowan", "yiting.linzhaowan", "stair.linzhaowan", "hermitage.linzhaowan":
			return linzhaowan_point(q) == point
		"bamboo.liheng", "gate.liheng":
			return liheng_point(q, flags) == point
		"yiting.gesancheng":
			return eff_ch2 == "toldByLiheng" and not _flag_true(flags, "battle.ch2_gesancheng.won")
		"stair.dashou":
			return ch3_live and eff_ch3 == "accepted"
		"hermitage.chutie":
			return ch3_live and eff_ch3 == "stairCleared" and not _flag_true(flags, "battle.ch3_chutie.won")
		"hermitage.wensu":
			return ch3_live and eff_ch3 in ["gateHeld", "completed"]
	push_warning("is_point_visible: unlisted point %s -> hidden" % point)
	return false

static func quest_lines(q: Dictionary, flags: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	match str(q["main_state"]):
		"notAccepted":
			lines.append("周伯在村口等你")
		"accepted":
			if _flag_true(flags, "battle.liheng.won"):
				lines.append("主线 · 回村口向周伯复命")
			else:
				lines.append("主线 · 前往竹林，赶走厉横")
		"delivered":
			lines.append("主线 · 已向周伯复命")
		_:
			lines.append("主线 · 情况不明")
	match str(q["side_state"]):
		"available":
			lines.append("支线 · 村口周伯有话说")
		"accepted":
			lines.append("支线 · 去竹林见背剑姑娘")
		"girlMet":
			lines.append("支线 · 回村口找僧人明澄")
		"bothMet":
			lines.append("支线 · 回村口找周伯")
		"ready":
			lines.append("支线 · 去村口赴约")
		"completed":
			lines.append("支线 · 同行之约")
		"legacyClosed":
			lines.append("支线 · 旧事已结")
		"disabled":
			lines.append("支线 · 暂不可用")
	match str(q["ch2_main_state"]):
		"available":
			lines.append("第二章 · 去村口听周伯说山门的事")
		"accepted":
			if _flag_true(flags, "battle.ch2_thug.won"):
				lines.append("第二章 · 回山门听厉横说明")
			else:
				lines.append("第二章 · 前往山门")
		"toldByLiheng":
			if _flag_true(flags, "battle.ch2_gesancheng.won"):
				lines.append("第二章 · 去旧驿亭取回药包")
			else:
				lines.append("第二章 · 去旧驿亭找葛三秤")
		"stationCleared":
			lines.append("第二章 · 回山门收束")
		"completed":
			lines.append("第二章 · 药包已夺回")
		"unknown":
			lines.append("第二章 · 情况不明")
	match str(q["ch2_spar_state"]):
		"available":
			lines.append("支线 · 山门找厉横切磋")
		"completed":
			lines.append("支线 · 再领一刀")
		"disabled":
			lines.append("支线 · 切磋暂不可用")
	match str(q["ch2_tea_state"]):
		"available":
			lines.append("支线 · 明澄有事托付")
		"accepted":
			lines.append("支线 · 去山门给厉横捎话")
		"told":
			lines.append("支线 · 回村口回复明澄")
		"completed":
			lines.append("支线 · 一碗粗茶")
		"disabled":
			lines.append("支线 · 捎话暂不可用")
	match str(q["ch3_main_state"]):
		"available":
			lines.append("第三章 · 去山门找林照晚")
		"accepted":
			if _flag_true(flags, "battle.ch3_stair.won"):
				lines.append("第三章 · 石阶上的打手有话说")
			else:
				lines.append("第三章 · 沿后山石阶上山")
		"stairCleared":
			if _flag_true(flags, "battle.ch3_chutie.won"):
				lines.append("第三章 · 回庵门找林照晚")
			else:
				lines.append("第三章 · 守住清溪庵门")
		"gateHeld":
			lines.append("第三章 · 进庵见闻素")
		"completed":
			lines.append("第三章 · 清溪守门")
		"unknown":
			lines.append("第三章 · 情况不明")
	match str(q["ch3_debt_state"]):
		"available":
			lines.append("支线 · 山门厉横有事相托")
		"accepted":
			lines.append("支线 · 把铜钱送给闻素")
		"delivered":
			lines.append("支线 · 回山门告诉厉横")
		"completed":
			lines.append("支线 · 另一半账")
		"disabled":
			lines.append("支线 · 送钱暂不可用")
	match str(q["ch3_herb_state"]):
		"available":
			lines.append("支线 · 庵里林照晚说药圃出事了")
		"completed":
			lines.append("支线 · 雪见草")
		"disabled":
			lines.append("支线 · 药圃暂不可用")
	return lines
