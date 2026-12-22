extends Control
## 交互式水墨「山河图」：实时读取 240m×240m 开放世界全部 8 大区域、道路、
## 剧情人物、周边机缘与玩家位置；点击任意具名区域即可施展轻功御风直达。

signal teleport_requested(world_pos: Vector2, region_name: String)

const WORLD_RECT := Rect2(-120.0, -120.0, 240.0, 240.0)
const REGION_COLORS := {
	"village": Color(0.74, 0.64, 0.46, 0.24),
	"farmland": Color(0.68, 0.66, 0.40, 0.22),
	"bamboo": Color(0.32, 0.52, 0.36, 0.26),
	"brook": Color(0.30, 0.50, 0.58, 0.26),
	"mountain_road": Color(0.56, 0.52, 0.46, 0.24),
	"gate": Color(0.76, 0.58, 0.38, 0.26),
	"cliff": Color(0.48, 0.54, 0.62, 0.24),
	"shrine": Color(0.58, 0.46, 0.52, 0.26),
}

var player_ref: Node
var world_ref: Node
var _region_targets: Array[Dictionary] = []

func _process(_delta: float) -> void:
	if visible:
		queue_redraw()

func _to_map(x: float, z: float) -> Vector2:
	var pad := 30.0
	var w := size.x - pad * 2.0
	var h := size.y - pad * 2.0
	var u := clampf((x - WORLD_RECT.position.x) / WORLD_RECT.size.x, 0.0, 1.0)
	var v := clampf((z - WORLD_RECT.position.y) / WORLD_RECT.size.y, 0.0, 1.0)
	return Vector2(pad + u * w, pad + v * h)

func _gui_input(event: InputEvent) -> void:
	var click_pos := Vector2(-9999.0, -9999.0)
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			click_pos = mb.position
	elif event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed:
			click_pos = touch.position
	if click_pos.x < -1000.0:
		return
	var best: Dictionary = {}
	var best_d := 72.0
	for item: Dictionary in _region_targets:
		var d := click_pos.distance_to(item["screen"] as Vector2)
		if d < best_d:
			best_d = d
			best = item
	if not best.is_empty():
		accept_event()
		teleport_requested.emit(best["pos"] as Vector2, str(best["name"]))

func _draw() -> void:
	var font := UiTheme.body_font()
	_region_targets.clear()

	# 宣纸墨底框
	var bg := Rect2(Vector2.ZERO, size)
	draw_rect(bg, Color(0.11, 0.105, 0.095, 0.88), true)
	draw_rect(bg, Color(UiTheme.GOLD.r, UiTheme.GOLD.g, UiTheme.GOLD.b, 0.55), false, 2.0)

	# 8 大具名区域色块与地名
	if world_ref != null and "regions" in world_ref:
		var regions: Array = world_ref.get("regions")
		for r_var: Variant in regions:
			if typeof(r_var) != TYPE_DICTIONARY:
				continue
			var r: Dictionary = r_var
			var feature := str(r.get("feature", "wild"))
			if feature == "wild":
				continue
			var chunk: Vector2i = r.get("_chunk", Vector2i.ZERO)
			var x0 := -120.0 + float(chunk.x) * 60.0
			var z0 := -120.0 + float(chunk.y) * 60.0
			var p0 := _to_map(x0, z0)
			var p1 := _to_map(x0 + 60.0, z0 + 60.0)
			var rect := Rect2(p0, p1 - p0)
			var col: Color = REGION_COLORS.get(feature, Color(0.5, 0.5, 0.5, 0.16))
			draw_rect(rect, col, true)
			draw_rect(rect, Color(0.75, 0.65, 0.45, 0.25), false, 1.0)
			var rname := str(r.get("name", str(r.get("id", ""))))
			var center := rect.get_center()
			draw_string(font, center + Vector2(-28.0, 6.0), rname, HORIZONTAL_ALIGNMENT_LEFT,
				-1.0, 26, Color(0.95, 0.90, 0.78, 0.92))
			# 记录快速传送目标点（优先取区域第一个 POI）
			var target_pos := Vector2(x0 + 30.0, z0 + 30.0)
			var pois: Array = r.get("pois", [])
			if not pois.is_empty() and typeof(pois[0]) == TYPE_ARRAY and (pois[0] as Array).size() >= 2:
				target_pos = Vector2(float(pois[0][0]), float(pois[0][1]))
			_region_targets.append({"screen": center, "pos": target_pos, "name": rname})

		# 道路网络
		var roads: Array = world_ref.get("roads")
		for road_var: Variant in roads:
			if typeof(road_var) != TYPE_ARRAY or (road_var as Array).size() < 2:
				continue
			var pts := PackedVector2Array()
			for pt_var: Variant in (road_var as Array):
				if typeof(pt_var) == TYPE_ARRAY and (pt_var as Array).size() >= 2:
					pts.append(_to_map(float(pt_var[0]), float(pt_var[1])))
			if pts.size() >= 2:
				draw_polyline(pts, Color(0.82, 0.72, 0.52, 0.78), 4.5, true)

	# 活跃机缘点（青玉光点）
	for node: Node in get_tree().get_nodes_in_group("interactable"):
		if node is EncounterNode3D:
			var enc := node as EncounterNode3D
			if enc.used:
				continue
			var ep := _to_map(enc.global_position.x, enc.global_position.z)
			var ecol := Color("#ffd278") if enc.rarity() == "legendary" else (Color("#8be0b8") if enc.rarity() == "rare" else Color(0.72, 0.86, 0.78, 0.75))
			draw_circle(ep, 4.2, ecol)

	# 全部活跃剧情 NPC（金色圆点 + 姓名）
	if world_ref != null and "npcs" in world_ref:
		var npcs: Dictionary = world_ref.get("npcs")
		for npc_id: String in npcs:
			var npc := npcs[npc_id] as Npc3D
			if npc == null or not npc.is_story() or npc.interact_point == "":
				continue
			if not GameState.is_point_visible(npc.interact_point):
				continue
			var np := _to_map(npc.home.x, npc.home.y)
			draw_circle(np, 6.2, Color("#f2c86b"))
			draw_arc(np, 8.5, 0.0, TAU, 16, Color(1.0, 0.92, 0.65, 0.7), 1.5)
			draw_string(font, np + Vector2(10.0, 7.0), npc.display_name,
				HORIZONTAL_ALIGNMENT_LEFT, -1.0, 21, Color("#fff2d6"))

	# 已显形但未开启的隐蔽宝箱（亮金菱标）
	if world_ref != null and "chests" in world_ref:
		for c_var: Variant in (world_ref.get("chests") as Array):
			var chest := c_var as Node3D
			if chest == null or not is_instance_valid(chest):
				continue
			if bool(chest.get("opened")) or not bool(chest.get("revealed")):
				continue
			var cp := _to_map(chest.global_position.x, chest.global_position.z)
			draw_circle(cp, 5.4, Color("#ffe066"))
			draw_string(font, cp + Vector2(8.0, 6.0), "宝", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 18, Color("#ffe066"))

	# 玩家位置与朝向箭头
	if player_ref is Node3D:
		var p3 := player_ref as Node3D
		var pp := _to_map(p3.global_position.x, p3.global_position.z)
		draw_circle(pp, 7.5, Color("#dc463c"))
		draw_arc(pp, 11.5, 0.0, TAU, 24, Color(1.0, 0.88, 0.64, 0.92), 2.2)
		if "facing" in player_ref:
			var yaw := float(int(player_ref.get("facing"))) * PI * 0.25
			var dir := Vector2(sin(yaw), cos(yaw)).normalized()
			draw_line(pp, pp + dir * 16.0, Color("#ffe9b8"), 2.6, true)

	# 指北针
	draw_string(font, Vector2(size.x - 54.0, 34.0), "北", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 22, UiTheme.GOLD_BRIGHT)
