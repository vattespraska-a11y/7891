extends RefCounted
## Pure tri-state condition evaluator for dialogue and quest gates.
## Unknown or malformed conditions never evaluate to TRUE (even under not()).

enum Tri { FALSE, TRUE, UNKNOWN }

static func eval_condition(cond: Dictionary, quest_state_getter: Callable, flag_getter: Callable) -> int:
	if cond.has("all"):
		var val: Variant = cond["all"]
		if typeof(val) != TYPE_ARRAY:
			push_error("bad condition: all")
			return Tri.UNKNOWN
		var result := Tri.TRUE
		for sub: Variant in val:
			if typeof(sub) != TYPE_DICTIONARY:
				push_error("bad condition inside all: %s" % [sub])
				result = Tri.UNKNOWN
				continue
			var v := eval_condition(sub, quest_state_getter, flag_getter)
			if v == Tri.FALSE:
				return Tri.FALSE
			if v == Tri.UNKNOWN:
				result = Tri.UNKNOWN
		return result
	if cond.has("any"):
		var val: Variant = cond["any"]
		if typeof(val) != TYPE_ARRAY:
			push_error("bad condition: any")
			return Tri.UNKNOWN
		var result := Tri.FALSE
		for sub: Variant in val:
			if typeof(sub) != TYPE_DICTIONARY:
				push_error("bad condition inside any: %s" % [sub])
				result = Tri.UNKNOWN
				continue
			var v := eval_condition(sub, quest_state_getter, flag_getter)
			if v == Tri.TRUE:
				return Tri.TRUE
			if v == Tri.UNKNOWN:
				result = Tri.UNKNOWN
		return result
	if cond.has("not"):
		var sub: Variant = cond["not"]
		if typeof(sub) != TYPE_DICTIONARY:
			push_error("bad condition inside not: %s" % [sub])
			return Tri.UNKNOWN
		var v := eval_condition(sub, quest_state_getter, flag_getter)
		if v == Tri.UNKNOWN:
			return Tri.UNKNOWN
		return Tri.TRUE if v == Tri.FALSE else Tri.FALSE
	if cond.has("quest"):
		var state := str(quest_state_getter.call(str(cond["quest"])))
		if state in ["unknown", "disabled"]:
			return Tri.UNKNOWN
		if cond.has("equals"):
			return Tri.TRUE if state == str(cond["equals"]) else Tri.FALSE
		if cond.has("in"):
			var opts: Variant = cond["in"]
			if typeof(opts) == TYPE_ARRAY and state in opts:
				return Tri.TRUE
			return Tri.FALSE
		return Tri.UNKNOWN
	if cond.has("flag") and cond.has("equals"):
		var actual: Variant = flag_getter.call(str(cond["flag"]))
		return Tri.TRUE if actual == cond["equals"] else Tri.FALSE
	push_error("bad condition dictionary: %s" % JSON.stringify(cond))
	return Tri.UNKNOWN

static func conditions_ok(conds: Array, quest_state_getter: Callable, flag_getter: Callable) -> bool:
	return eval_condition({"all": conds}, quest_state_getter, flag_getter) == Tri.TRUE
