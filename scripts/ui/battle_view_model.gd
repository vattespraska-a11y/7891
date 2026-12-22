extends RefCounted
## Stateless battle UI presentation helpers. Never mutates BattleLogic or GameState.
const BattleDataScript := preload("res://scripts/battle/battle_data.gd")
const BattleLogicScript := preload("res://scripts/battle/battle_logic.gd")

const ACTION_LABELS := {"attack": "攻击", "skill": "剑招", "guard": "守势", "potion": "服药"}
const ACTION_HINTS := {
	"attack": "[1] +5内",
	"skill": "[2] -10内 · 1.8×",
	"guard": "[3] 减伤50% · +8内",
	"potion": "[4] +%d血" % BattleDataScript.POTION_HEAL,
}
const ACTION_HINTS_MOBILE := {
	"attack": "+5内 · 破势",
	"skill": "-10内 · 1.8×",
	"guard": "减伤/振刀 +8内",
	"potion": "+%d气血" % BattleDataScript.POTION_HEAL,
}
const INTENT_ICONS := {
	"attack": "res://assets/icons/icon_enemy_attack_r4.png",
	"charge": "res://assets/icons/icon_enemy_charge_r4.png",
	"heavy": "res://assets/icons/icon_enemy_heavy_r4.png",
}

static func action_label(action: String) -> String:
	return str(ACTION_LABELS.get(action, action))

static func action_hint(action: String, is_mobile: bool) -> String:
	var table := ACTION_HINTS_MOBILE if is_mobile else ACTION_HINTS
	return str(table.get(action, ""))

static func player_summary(hp: int, max_hp: int, qi: int, potions: int, atk: int, def: int) -> String:
	return "沈砚　气血 %d / %d　内力 %d　药 × %d　攻 %d / 防 %d" % [hp, max_hp, qi, potions, atk, def]

static func posture_state(posture: int, broken: bool) -> Dictionary:
	return {
		"text": "架势破防！按 [5] 施展处决" if broken else "敌方架势 %d / 100（守势克重击可振刀）" % posture,
		"fill_color": Color("#ff7648") if broken else Color("#e2b752"),
	}

static func sword_gauge_state(gauge: int) -> Dictionary:
	return {
		"text": "绝技就绪" if gauge >= 100 else "剑势 %d%%" % gauge,
		"fill_color": Color("#6df0c8") if gauge >= 100 else Color("#4ea88e"),
	}

static func intent_display(next_action: String, is_over: bool) -> Dictionary:
	if next_action == "":
		var over_txt := "胜负已分" if is_over else ""
		return {
			"label": over_txt,
			"label_color": Color("#f2cf78"),
			"badge": over_txt,
			"badge_color": Color("#f6d57a"),
			"icon_path": "",
			"highlight_guard": false,
		}
	var label_str := BattleLogicScript.enemy_action_label(next_action)
	var icon_path := str(INTENT_ICONS.get(next_action, ""))
	if next_action == "heavy":
		return {
			"label": "⚠ 敌方蓄力完毕·下回【%s】！建议【守势】格挡" % label_str,
			"label_color": Color("#ff8a6b"),
			"badge": "⚠ 下回重击·宜守",
			"badge_color": Color("#ff8a6b"),
			"icon_path": icon_path,
			"highlight_guard": true,
		}
	if next_action == "charge":
		return {
			"label": "敌方下一手：%s（蓄势无伤，可趁机出招）" % label_str,
			"label_color": Color("#f2cf78"),
			"badge": "下回蓄力·宜攻",
			"badge_color": Color("#f6d57a"),
			"icon_path": icon_path,
			"highlight_guard": false,
		}
	return {
		"label": "敌方下一手：" + label_str,
		"label_color": Color("#f0cf7a"),
		"badge": "下回：普攻",
		"badge_color": Color("#f6d57a"),
		"icon_path": icon_path,
		"highlight_guard": false,
	}

static func special_button_state(enemy_broken: bool, sword_gauge: int, is_over: bool, is_mobile: bool, ult_name: String) -> Dictionary:
	if is_over:
		return {"action": "", "text": "", "visible": false, "disabled": true}
	if enemy_broken:
		return {
			"action": "execute",
			"text": "处决·斩" if is_mobile else "[5] 处决·斩",
			"visible": true,
			"disabled": false,
		}
	if sword_gauge >= 100:
		var title := ult_name if ult_name != "" else "剑气"
		return {
			"action": "ultimate",
			"text": title if is_mobile else ("[5] " + title),
			"visible": true,
			"disabled": false,
		}
	return {"action": "", "text": "", "visible": false, "disabled": true}

static func log_tail_text(lines: Array, intro: String) -> String:
	if lines.is_empty():
		return intro if intro != "" else "拔剑对峙，静候先机。（快捷键 1 攻 / 2 剑 / 3 守 / 4 药）"
	var tail := lines.slice(maxi(0, lines.size() - 4))
	return "\n".join(PackedStringArray(tail))

static func impact_popup_spec(target: String, amount: int, kind: String) -> Dictionary:
	if target == "enemy":
		match kind:
			"charge":
				return {"text": "蓄力！", "color": Color("#ff7b54"), "font_size": 42, "anchor": Vector2(0.68, 0.28), "sync_hp": ""}
			"break":
				return {"text": "架势破防！可【处决】", "color": Color("#ffe066"), "font_size": 44, "anchor": Vector2(0.68, 0.22), "sync_hp": ""}
			"stunned":
				return {"text": "破防失衡！", "color": Color("#f2d06b"), "font_size": 40, "anchor": Vector2(0.68, 0.28), "sync_hp": ""}
			"parried":
				return {"text": "金铁振刀！反伤 -%d" % amount, "color": Color("#ffe373"), "font_size": 50, "anchor": Vector2(0.50, 0.24), "sync_hp": "enemy"}
			_:
				var col := Color("#ffe066") if kind == "execute" else (Color("#7ee8ff") if (kind == "skill" or kind == "ultimate") else Color("#fff0c8"))
				var prefix := "处决 -" if kind == "execute" else ("绝技 -" if kind == "ultimate" else ("剑招 -" if kind == "skill" else "-"))
				var fsize := 58 if (kind == "execute" or kind == "ultimate") else (52 if kind == "skill" else 44)
				return {"text": "%s%d" % [prefix, amount], "color": col, "font_size": fsize, "anchor": Vector2(0.67, 0.30), "sync_hp": "enemy"}
	match kind:
		"guard_stance":
			return {"text": "守势 +%d内" % amount, "color": Color("#f4d67a"), "font_size": 36, "anchor": Vector2(0.33, 0.30), "sync_hp": ""}
		"heal":
			return {"text": "+%d 气血" % amount, "color": Color("#6ee89e"), "font_size": 44, "anchor": Vector2(0.33, 0.28), "sync_hp": "heal"}
		_:
			var txt := "格挡 -%d" % amount if kind == "guarded" else ("重击 -%d" % amount if kind == "heavy" else "-%d" % amount)
			var col := Color("#f0d378") if kind == "guarded" else (Color("#ff5244") if kind == "heavy" else Color("#ffb090"))
			return {"text": txt, "color": col, "font_size": 52 if kind == "heavy" else 42, "anchor": Vector2(0.33, 0.30), "sync_hp": "player"}
