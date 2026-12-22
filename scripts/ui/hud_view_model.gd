extends RefCounted
## Stateless HUD presentation helpers. Never mutates GameState or scene nodes.
const Catalog := preload("res://scripts/inventory/item_catalog.gd")

const TOD_MAP := {"dawn": "卯时", "day": "午时", "dusk": "酉时", "night": "子时"}
const WEATHER_MAP := {"clear": "晴", "mist": "薄雾", "rain": "细雨"}
const SEASON_NAMES: Array[String] = ["春", "夏", "秋", "冬"]

static func quest_tracker_text(quest_lines: Array[String], bounty_text: String, collapsed: bool) -> String:
	var summary := quest_lines.duplicate()
	if bounty_text != "":
		summary.insert(0, bounty_text)
	if summary.is_empty():
		return "江湖游历 · 寻访故人与奇遇"
	if collapsed:
		return "▸ " + summary[0]
	var lines := summary.slice(0, mini(2, summary.size()))
	return "\n".join(PackedStringArray(lines))

static func quest_panel_visible(explore_mode: bool, online_visiting: bool, tracker_text: String) -> bool:
	return explore_mode and not online_visiting and tracker_text != ""

static func cultivation_summary(realm: String, level: int, xp_need: int, gold: int) -> String:
	if xp_need > 0:
		return "%s %d层 · %d两" % [realm, level, gold]
	return "%s 圆满 · %d两" % [realm, gold]

static func bounty_panel_state(bounty_kind: String, progress: int, goal: int, status_text: String) -> Dictionary:
	if status_text == "" or bounty_kind == "":
		return {
			"label": "悬赏榜：当前无悬赏在身（可免费揭榜赚赏银与修为）",
			"button_text": "揭榜接赏",
			"button_disabled": false,
			"action": "accept",
		}
	if goal > 0 and progress >= goal:
		return {
			"label": status_text,
			"button_text": "领取赏银！",
			"button_disabled": false,
			"action": "claim",
		}
	return {
		"label": status_text,
		"button_text": "进行中",
		"button_disabled": true,
		"action": "none",
	}

static func location_text(
	online_active: bool,
	online_count: int,
	party_id: int,
	place: String,
	time_of_day: String,
	weather: String,
	season_index: int = -1,
	climate_weather: String = ""
) -> String:
	if online_active:
		var group := "小队 #%d" % party_id if party_id != 0 else "未组队"
		return "在线 %d · %s" % [online_count, group]
	var tod := str(TOD_MAP.get(time_of_day, "白昼"))
	var w := str(WEATHER_MAP.get(weather, "晴"))
	if season_index >= 0 and season_index < SEASON_NAMES.size():
		if climate_weather == "snow":
			w = "雪"
		tod = SEASON_NAMES[season_index] + " " + tod
	return "%s · %s %s" % [place, tod, w]

static func season_toast(preview_mode: bool, date: String, season_index: int, daylight_minutes: float, climate_weather: String) -> String:
	var label := "预览" if preview_mode else "随日历"
	var idx := clampi(season_index, 0, SEASON_NAMES.size() - 1)
	var mins := roundi(daylight_minutes)
	var header := "%s · %s · %s · 昼长 %d 时 %02d 分" % [label, date, SEASON_NAMES[idx], mins / 60, mins % 60]
	var flavour := Catalog.season_flavour(idx, climate_weather)
	if flavour != "":
		return "%s\n%s" % [header, flavour]
	return header
