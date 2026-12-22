extends RefCounted
## Static 3D world geometry, landmark, and collider assembly helper for ShanheWorld3D.
## Keeps procedural scene construction separated from runtime entity lifecycle and spatial queries.

const SOLID_MODELS := ["wuxia_inn", "wuxia_octagonal_pavilion", "wuxia_bamboo_clump", "wuxia_stone_stele"]

static func build_ground_and_regions(terrain_root: Node3D, regions: Array, roads: Array, world_half_m: float) -> ShaderMaterial:
	var village_ground: ShaderMaterial = null
	# 连续 3D 地面碰撞体（显式 BoxShape3D，避开 Jolt 4.7 WorldBoundaryShape3D 限制）
	var ground_body := StaticBody3D.new()
	ground_body.name = "GroundCollider3D"
	ground_body.collision_layer = 2
	ground_body.collision_mask = 0
	var gcol := CollisionShape3D.new()
	var gbox := BoxShape3D.new()
	gbox.size = Vector3(world_half_m * 2.0 + 40.0, 2.0, world_half_m * 2.0 + 40.0)
	gcol.shape = gbox
	gcol.position = Vector3(0.0, -1.0, 0.0)
	ground_body.add_child(gcol)
	terrain_root.add_child(ground_body)

	for r_var: Variant in regions:
		if typeof(r_var) != TYPE_DICTIONARY:
			continue
		var r: Dictionary = r_var
		var ch: Vector2i = r.get("_chunk", Vector2i.ZERO)
		var feat := str(r.get("feature", ""))
		var cx := -world_half_m + float(ch.x) * 60.0 + 30.0
		var cz := -world_half_m + float(ch.y) * 60.0 + 30.0
		var tex_name := "tile_grass_meadow"
		var tint := Color("#d8e0cc")
		match feat:
			"village":
				tex_name = "tile_grass_meadow"
				tint = Color("#dde0cf")
			"gate":
				tex_name = "tile_stone_flag"
				tint = Color("#dadad2")
			"cliff", "shrine":
				tex_name = "tile_cliff_rock"
				tint = Color("#cfd4d2")
			"road", "mountain_road":
				tex_name = "tile_earth_road"
				tint = Color("#e0d8c6")
			"bamboo":
				tex_name = "tile_grass_meadow"
				tint = Color("#bfd4b6")
		var patch := MeshInstance3D.new()
		patch.name = "Chunk_%s_%d_%d" % [str(r.get("id", "r")), ch.x, ch.y]
		var pm := PlaneMesh.new()
		pm.size = Vector2(60.0, 60.0)
		patch.mesh = pm
		patch.position = Vector3(cx, 0.0, cz)
		patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		patch.material_override = Hd2dMaterials.make_world_material(tex_name, tint, 32.0, true)
		if feat == "village":
			village_ground = patch.material_override.duplicate()
			patch.material_override = village_ground
		terrain_root.add_child(patch)

	var road_mat := Hd2dMaterials.make_world_material("tile_earth_road", Color("#ede2cc"), 32.0, true)
	var r_idx := 0
	for road_var: Variant in roads:
		if typeof(road_var) != TYPE_ARRAY:
			continue
		var pts: Array = road_var as Array
		for i in range(pts.size() - 1):
			var p0: Variant = pts[i]
			var p1: Variant = pts[i + 1]
			if typeof(p0) != TYPE_ARRAY or typeof(p1) != TYPE_ARRAY:
				continue
			var a := Vector3(float(p0[0]), 0.03, float(p0[1]))
			var b := Vector3(float(p1[0]), 0.03, float(p1[1]))
			var diff := b - a
			var seg_len := diff.length()
			if seg_len < 0.2:
				continue
			var seg := MeshInstance3D.new()
			seg.name = "RoadSeg_%d_%d" % [r_idx, i]
			var bm := BoxMesh.new()
			bm.size = Vector3(4.2, 0.06, seg_len + 1.0)
			seg.mesh = bm
			seg.position = (a + b) * 0.5
			seg.rotation.y = atan2(diff.x, diff.z)
			seg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			seg.material_override = road_mat
			terrain_root.add_child(seg)
		r_idx += 1
	return village_ground

static func build_world_boundaries(parent_node: Node3D, world_half_m: float) -> void:
	var walls := StaticBody3D.new()
	walls.name = "WorldBounds3D"
	walls.collision_layer = 2
	walls.collision_mask = 0
	parent_node.add_child(walls)
	var thick := 4.0
	var span := world_half_m * 2.0 + thick * 2.0
	var defs := [
		[Vector3(0.0, 4.0, -world_half_m - thick * 0.5), Vector3(span, 8.0, thick)],
		[Vector3(0.0, 4.0, world_half_m + thick * 0.5), Vector3(span, 8.0, thick)],
		[Vector3(-world_half_m - thick * 0.5, 4.0, 0.0), Vector3(thick, 8.0, span)],
		[Vector3(world_half_m + thick * 0.5, 4.0, 0.0), Vector3(thick, 8.0, span)],
	]
	for d: Array in defs:
		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = d[1] as Vector3
		col.shape = box
		col.position = d[0] as Vector3
		walls.add_child(col)

static func build_jiangnan_water_village(landmarks_root: Node3D, climate: QingxiClimate) -> void:
	var root_v := Node3D.new()
	root_v.name = "JiangnanVillage"
	landmarks_root.add_child(root_v)

	var mat_stone := Hd2dMaterials.make_world_material("tile_stone_flag", Color("#ded3b9"), 32.0, true)
	var mat_wall := Hd2dMaterials.make_world_material("tile_white_wall", Color("#e8e1ce"), 32.0, true)
	var mat_roof := Hd2dMaterials.make_world_material("tile_dark_roof", Color("#9ca4a8"), 32.0, true)
	var mat_wood := Hd2dMaterials.make_world_material("tile_wood_pillar", Color("#b89c82"), 32.0, true)

	var sq := add_box_mesh(root_v, "VillageSquare", Vector3(22.0, 0.06, 24.0), Vector3(-30.2, 0.03, 41.0), mat_stone)
	sq.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var east_sq := add_box_mesh(root_v, "VillageEastLanding", Vector3(10.0, 0.06, 24.0), Vector3(-6.8, 0.03, 41.0), mat_stone)
	east_sq.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var water := MeshInstance3D.new()
	water.name = "QingxiCanalWater"
	var wplane := PlaneMesh.new()
	wplane.size = Vector2(6.8, 56.0)
	water.mesh = wplane
	water.position = Vector3(-15.5, 0.06, 40.0)
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.material_override = Hd2dMaterials.make_water_material()
	root_v.add_child(water)

	add_box_mesh(root_v, "BankWestNorth", Vector3(1.4, 0.30, 27.0), Vector3(-19.5, 0.15, 25.5), mat_stone)
	add_box_mesh(root_v, "BankWestSouth", Vector3(1.4, 0.30, 25.0), Vector3(-19.5, 0.15, 55.5), mat_stone)
	add_box_mesh(root_v, "BankEastNorth", Vector3(1.4, 0.30, 27.0), Vector3(-11.5, 0.15, 25.5), mat_stone)
	add_box_mesh(root_v, "BankEastSouth", Vector3(1.4, 0.30, 25.0), Vector3(-11.5, 0.15, 55.5), mat_stone)
	add_static_box_collider(root_v, "CanalWallWestNorth", Vector3(1.2, 3.0, 27.0), Vector3(-19.0, 1.5, 25.5))
	add_static_box_collider(root_v, "CanalWallWestSouth", Vector3(1.2, 3.0, 25.0), Vector3(-19.0, 1.5, 55.5))
	add_static_box_collider(root_v, "CanalWallEastNorth", Vector3(1.2, 3.0, 27.0), Vector3(-12.0, 1.5, 25.5))
	add_static_box_collider(root_v, "CanalWallEastSouth", Vector3(1.2, 3.0, 25.0), Vector3(-12.0, 1.5, 55.5))

	place_glb(root_v, "wuxia_stone_bridge", Vector3(-15.5, 0.0, 41.0), Vector3(0, 0, 0), 1.45, "tile_stone_flag", Color("#e6e2d6"), "none")
	add_bridge_walkway_collider(root_v, Vector3(-15.5, 0.0, 41.0), 1.45)

	build_wupeng_boat(root_v, Vector3(-15.8, 0.14, 49.0), 8.0, mat_wood, mat_roof)
	build_wupeng_boat(root_v, Vector3(-14.6, 0.14, 32.5), -12.0, mat_wood, mat_roof)

	place_glb(root_v, "wuxia_inn", Vector3(-42.5, 0.02, 29.0), Vector3(0, 18, 0), 1.35, "tile_white_wall", Color("#f2ece0"), "solid_box")
	place_glb(root_v, "wuxia_octagonal_pavilion", Vector3(-4.5, 0.02, 33.0), Vector3(0, 0, 0), 1.15, "tile_wood_pillar", Color("#ece2d0"), "solid_box")

	build_jiangnan_house(root_v, "HouseNorthA", Vector3(-26.5, 0.0, 25.5), Vector3(8.5, 4.4, 5.8), 0.0, mat_wall, mat_roof, mat_wood)
	build_jiangnan_house(root_v, "HouseEastA", Vector3(-3.8, 0.0, 47.5), Vector3(7.5, 4.0, 5.4), -90.0, mat_wall, mat_roof, mat_wood)
	build_jiangnan_house(root_v, "HouseWestB", Vector3(-44.0, 0.0, 46.5), Vector3(7.0, 3.8, 5.4), 90.0, mat_wall, mat_roof, mat_wood)

	for t_pos: Vector3 in [
		Vector3(-21.0, 0.0, 34.5),
		Vector3(-20.8, 0.0, 47.5),
		Vector3(-9.8, 0.0, 50.5),
		Vector3(-36.5, 0.0, 50.0),
	]:
		climate.plant(t_pos)
		add_static_box_collider(
			root_v,
			"TreeTrunkCollider_%d" % root_v.get_child_count(),
			Vector3(0.65, 2.2, 0.65),
			t_pos + Vector3.UP * 1.1
		)

	for l_pos: Vector3 in [
		Vector3(-19.5, 2.3, 39.2),
		Vector3(-35.5, 2.6, 34.5),
		Vector3(-11.5, 2.3, 42.8),
	]:
		add_lantern(root_v, l_pos)

static func build_martial_arena_terrace(landmarks_root: Node3D) -> void:
	var root_a := Node3D.new()
	root_a.name = "MartialArenaTerrace"
	landmarks_root.add_child(root_a)

	var center := Vector3(30.0, 0.0, 18.0)
	var mat_stone := Hd2dMaterials.make_world_material("tile_stone_flag", Color("#e2d6bc"), 32.0, true)
	var mat_wall := Hd2dMaterials.make_world_material("tile_white_wall", Color("#dfd9c8"), 32.0, true)
	var mat_roof := Hd2dMaterials.make_world_material("tile_dark_roof", Color("#98a0a4"), 32.0, true)
	var mat_wood := Hd2dMaterials.make_world_material("tile_wood_pillar", Color("#ad9279"), 32.0, true)
	var mat_rock := Hd2dMaterials.make_faceted_matte_material(Color("#5c6460"))
	var mat_pine := Hd2dMaterials.make_faceted_matte_material(Hd2dMaterials.PAL_PINE_GREEN)

	var afloor := add_box_mesh(root_a, "ArenaFloor", Vector3(26.0, 0.06, 22.0), center + Vector3(0.0, 0.03, 0.0), mat_stone)
	afloor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	place_glb(root_a, "wuxia_mountain_gate", center + Vector3(0.0, 0.06, -11.5), Vector3(0, 0, 0), 1.6, "tile_wood_pillar", Color("#ead8c4"), "gate_pillars")

	add_box_mesh(root_a, "WallWest", Vector3(1.2, 2.2, 22.0), center + Vector3(-13.2, 1.1, 0.0), mat_wall, true)
	add_box_mesh(root_a, "WallEast", Vector3(1.2, 2.2, 22.0), center + Vector3(13.2, 1.1, 0.0), mat_wall, true)
	add_box_mesh(root_a, "WallNorthL", Vector3(9.0, 2.4, 1.2), center + Vector3(-8.5, 1.2, -11.2), mat_wall, true)
	add_box_mesh(root_a, "WallNorthR", Vector3(9.0, 2.4, 1.2), center + Vector3(8.5, 1.2, -11.2), mat_wall, true)
	add_box_mesh(root_a, "WallSouthL", Vector3(8.0, 1.2, 1.0), center + Vector3(-9.0, 0.6, 11.2), mat_stone, true)
	add_box_mesh(root_a, "WallSouthR", Vector3(8.0, 1.2, 1.0), center + Vector3(9.0, 0.6, 11.2), mat_stone, true)

	for c_off: Vector3 in [
		Vector3(-13.2, 0.0, -11.2),
		Vector3(13.2, 0.0, -11.2),
		Vector3(-13.2, 0.0, 11.2),
		Vector3(13.2, 0.0, 11.2),
	]:
		build_jiangnan_house(root_a, "ArenaTower", center + c_off, Vector3(3.4, 3.2, 3.4), 0.0, mat_wall, mat_roof, mat_wood)

	for side_x in [-10.5, 10.5]:
		add_box_mesh(root_a, "WeaponRack", Vector3(0.5, 1.6, 3.2), center + Vector3(side_x, 0.88, -3.5), mat_wood, true)
		var b_col := Hd2dMaterials.PAL_BANNER_GOLD if side_x < 0 else Hd2dMaterials.PAL_VERMILION
		var b_mat := Hd2dMaterials.make_toon_material(b_col, 0.65, 0.0, 0.14)
		add_box_mesh(root_a, "BannerPole", Vector3(0.14, 3.6, 0.14), center + Vector3(side_x, 1.8, 3.0), mat_wood, true)
		add_box_mesh(root_a, "BannerCloth", Vector3(0.10, 1.4, 0.9), center + Vector3(side_x, 2.7, 3.5), b_mat)

	for rock_spec: Array in [
		[Vector3(-16.5, 1.2, -6.0), Vector3(4.2, 2.8, 4.8)],
		[Vector3(16.8, 1.5, -5.0), Vector3(4.6, 3.4, 5.2)],
		[Vector3(-16.0, 0.9, 8.0), Vector3(3.6, 2.0, 4.0)],
		[Vector3(16.2, 1.0, 7.5), Vector3(3.8, 2.2, 4.2)],
	]:
		build_faceted_rock(root_a, center + (rock_spec[0] as Vector3), rock_spec[1] as Vector3, mat_rock)
	for p_off: Vector3 in [
		Vector3(-16.5, 0.0, -14.5),
		Vector3(16.5, 0.0, -14.5),
		Vector3(-17.5, 0.0, 2.0),
		Vector3(17.5, 0.0, 2.0),
	]:
		build_pixel_tree(root_a, center + p_off, mat_wood, mat_pine, 1.25)

static func build_region_landmarks(landmarks_root: Node3D, regions: Array, world_half_m: float) -> void:
	var mat_rock := Hd2dMaterials.make_world_material("tile_cliff_rock", Color("#cfd6d4"), 32.0, true)
	for r_var: Variant in regions:
		if typeof(r_var) != TYPE_DICTIONARY:
			continue
		var r: Dictionary = r_var
		var ch: Vector2i = r.get("_chunk", Vector2i.ZERO)
		var feat := str(r.get("feature", ""))
		var cx := -world_half_m + float(ch.x) * 60.0 + 30.0
		var cz := -world_half_m + float(ch.y) * 60.0 + 30.0
		if feat == "village" or feat == "gate":
			continue
		elif feat == "bamboo":
			place_glb(landmarks_root, "wuxia_octagonal_pavilion", Vector3(cx, 0.0, cz), Vector3(0, 22, 0), 1.1, "tile_wood_pillar")
			for bi in range(5):
				var ang := float(bi) * (TAU / 5.0)
				var bp := Vector3(cx + cos(ang) * 12.0, 0.0, cz + sin(ang) * 12.0)
				place_glb(landmarks_root, "wuxia_bamboo_clump", bp, Vector3(0, float(bi * 65), 0), 1.0, "tile_foliage_pixel", Color("#a8d094"))
		elif feat == "brook":
			var bw := MeshInstance3D.new()
			bw.name = "BrookWater_%d_%d" % [ch.x, ch.y]
			var bpm := PlaneMesh.new()
			bpm.size = Vector2(6.0, 46.0)
			bw.mesh = bpm
			bw.position = Vector3(cx, 0.05, cz)
			bw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			bw.material_override = Hd2dMaterials.make_water_material()
			landmarks_root.add_child(bw)
			place_glb(landmarks_root, "wuxia_stone_bridge", Vector3(cx, 0.0, cz), Vector3(0, 0, 0), 1.35, "tile_stone_flag", Color.WHITE, "none")
			add_bridge_walkway_collider(landmarks_root, Vector3(cx, 0.0, cz), 1.35)
			place_glb(landmarks_root, "wuxia_bamboo_clump", Vector3(cx - 10.0, 0.0, cz - 8.0), Vector3(0, 30, 0), 0.95, "tile_foliage_pixel", Color("#a8d094"))
		elif feat == "cliff" or feat == "shrine":
			place_glb(landmarks_root, "wuxia_octagonal_pavilion", Vector3(cx, 0.0, cz), Vector3(0, 0, 0), 1.25, "tile_white_wall")
			add_box_mesh(landmarks_root, "CliffMass", Vector3(6.5, 4.0, 5.5), Vector3(cx + 12.0, 2.0, cz - 9.0), mat_rock, true)
		else:
			place_glb(landmarks_root, "wuxia_stone_stele", Vector3(cx + 6.0, 0.0, cz - 6.0), Vector3(0, 15, 0), 0.7, "tile_stone_flag")
			place_glb(landmarks_root, "wuxia_bamboo_clump", Vector3(cx - (15.0 if feat == "farmland" else 10.0), 0.0, cz + 8.0), Vector3(0, 45, 0), 0.9, "tile_foliage_pixel", Color("#a8d094"))

static func model_bounds(model: Node3D) -> AABB:
	var bounds := AABB()
	var inverse := model.global_transform.affine_inverse()
	for child in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		if mesh.mesh == null:
			continue
		var part := (inverse * mesh.global_transform) * mesh.get_aabb()
		bounds = bounds.merge(part) if bounds.has_surface() else part
	return bounds

static func place_glb(parent_node: Node3D, glb_name: String, pos: Vector3, rot_deg: Vector3, scl: float, default_tex: String, tint: Color = Color.WHITE, collider_kind: String = "solid_box") -> Node3D:
	var packed := Hd2dMaterials.load_glb_scene(glb_name)
	if packed == null:
		return null
	var inst := packed.instantiate() as Node3D
	if inst == null:
		return null
	inst.name = "GLB_%s_%d" % [glb_name, parent_node.get_child_count()]
	inst.position = pos
	inst.rotation_degrees = rot_deg
	inst.scale = Vector3.ONE * scl
	parent_node.add_child(inst)
	Hd2dMaterials.apply_hd2d_to_glb(inst, default_tex, tint)
	for child in inst.find_children("*", "GeometryInstance3D", true, false):
		var gi := child as GeometryInstance3D
		if gi != null:
			gi.visibility_range_end = 84.0
			gi.visibility_range_end_margin = 6.0
	if collider_kind == "solid_box" and glb_name in SOLID_MODELS:
		var bounds := model_bounds(inst)
		if not bounds.has_volume():
			push_error("GLB 无有效碰撞范围 " + glb_name)
			return inst
		var sb := StaticBody3D.new()
		sb.name = "SolidCollider_%s_%d" % [glb_name, parent_node.get_child_count()]
		sb.collision_layer = 2
		sb.collision_mask = 0
		sb.position = pos
		sb.rotation_degrees = rot_deg
		var col := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = bounds.size * scl
		col.shape = bs
		col.position = bounds.get_center() * scl
		sb.add_child(col)
		parent_node.add_child(sb)
	elif collider_kind == "gate_pillars":
		var gsb := StaticBody3D.new()
		gsb.name = "GatePillarsCollider_%d" % parent_node.get_child_count()
		gsb.collision_layer = 2
		gsb.collision_mask = 0
		gsb.position = pos
		gsb.rotation_degrees = rot_deg
		for sx in [-3.4, 3.4]:
			var pcol := CollisionShape3D.new()
			var pbox := BoxShape3D.new()
			pbox.size = Vector3(2.2 * scl, 7.0 * scl, 2.2 * scl)
			pcol.shape = pbox
			pcol.position = Vector3(sx * scl, 3.5 * scl, 0.0)
			gsb.add_child(pcol)
		parent_node.add_child(gsb)
	return inst

static func add_bridge_walkway_collider(parent_node: Node3D, center_pos: Vector3, scl: float) -> void:
	var sb := StaticBody3D.new()
	sb.name = "BridgeWalkwayCollider"
	sb.collision_layer = 2
	sb.collision_mask = 0
	sb.position = center_pos
	parent_node.add_child(sb)

	var half_span := 3.75 * scl
	var crown_half := 1.15 * scl
	var crown_y := 0.80 * scl
	var half_z := 1.18 * scl

	var pts := PackedVector3Array()
	for z_sign: float in [-1.0, 1.0]:
		var z: float = z_sign * half_z
		pts.append(Vector3(-half_span, -0.15, z))
		pts.append(Vector3(-half_span, 0.0, z))
		pts.append(Vector3(-crown_half, crown_y, z))
		pts.append(Vector3(crown_half, crown_y, z))
		pts.append(Vector3(half_span, 0.0, z))
		pts.append(Vector3(half_span, -0.15, z))

	var deck_col := CollisionShape3D.new()
	var convex := ConvexPolygonShape3D.new()
	convex.points = pts
	deck_col.shape = convex
	sb.add_child(deck_col)

	for sz_sign in [-1.0, 1.0]:
		var rail := CollisionShape3D.new()
		var r_box := BoxShape3D.new()
		r_box.size = Vector3(7.4 * scl, 2.6, 0.28)
		rail.shape = r_box
		rail.position = Vector3(0.0, 1.3, sz_sign * (1.30 * scl))
		sb.add_child(rail)

static func add_static_box_collider(parent_node: Node3D, col_name: String, sz: Vector3, pos: Vector3) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.name = col_name
	sb.collision_layer = 2
	sb.collision_mask = 0
	sb.position = pos
	var col := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = sz
	col.shape = bs
	sb.add_child(col)
	parent_node.add_child(sb)
	return sb

static func build_jiangnan_house(parent_node: Node3D, hname: String, pos: Vector3, sz: Vector3, yaw: float, mat_wall: Material, mat_roof: Material, mat_wood: Material) -> void:
	var h := Node3D.new()
	h.name = "%s_%d" % [hname, parent_node.get_child_count()]
	h.position = pos
	h.rotation_degrees = Vector3(0.0, yaw, 0.0)
	parent_node.add_child(h)
	add_box_mesh(h, "Walls", sz, Vector3(0.0, sz.y * 0.5, 0.0), mat_wall, true)
	var roof := MeshInstance3D.new()
	roof.name = "Roof"
	var pr := PrismMesh.new()
	pr.size = Vector3(sz.x + 1.4, sz.y * 0.55, sz.z + 1.4)
	roof.mesh = pr
	roof.position = Vector3(0.0, sz.y + sz.y * 0.25, 0.0)
	roof.material_override = mat_roof
	h.add_child(roof)
	add_box_mesh(h, "DoorFrame", Vector3(1.5, 2.2, 0.22), Vector3(0.0, 1.1, sz.z * 0.5 + 0.05), mat_wood)

static func build_wupeng_boat(parent_node: Node3D, pos: Vector3, yaw: float, mat_wood: Material, mat_roof: Material) -> void:
	var b := Node3D.new()
	b.name = "WupengBoat_%d" % parent_node.get_child_count()
	b.position = pos
	b.rotation_degrees = Vector3(0.0, yaw, 0.0)
	parent_node.add_child(b)
	add_box_mesh(b, "Hull", Vector3(1.55, 0.42, 4.4), Vector3(0.0, 0.21, 0.0), mat_wood)
	var awning := MeshInstance3D.new()
	awning.name = "Awning"
	var cm := CylinderMesh.new()
	cm.top_radius = 0.72
	cm.bottom_radius = 0.72
	cm.height = 2.1
	cm.radial_segments = 6
	awning.mesh = cm
	awning.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	awning.position = Vector3(0.0, 0.72, 0.0)
	awning.material_override = mat_roof
	b.add_child(awning)

static func build_pixel_tree(parent_node: Node3D, pos: Vector3, mat_wood: Material, mat_foliage: Material, scl: float) -> void:
	var t := Node3D.new()
	t.name = "FacetedTree_%d" % parent_node.get_child_count()
	t.position = pos
	t.scale = Vector3.ONE * scl
	parent_node.add_child(t)
	var trunk := MeshInstance3D.new()
	trunk.name = "Trunk"
	var tcm := CylinderMesh.new()
	tcm.top_radius = 0.20
	tcm.bottom_radius = 0.32
	tcm.height = 2.2
	tcm.radial_segments = 6
	tcm.rings = 1
	trunk.mesh = tcm
	trunk.position = Vector3(0.0, 1.1, 0.0)
	trunk.material_override = mat_wood
	t.add_child(trunk)

	var c1 := MeshInstance3D.new()
	c1.name = "CanopyBot"
	var s1 := SphereMesh.new()
	s1.radius = 1.65
	s1.height = 2.1
	s1.radial_segments = 7
	s1.rings = 3
	c1.mesh = s1
	c1.position = Vector3(0.0, 2.75, 0.0)
	c1.material_override = mat_foliage
	t.add_child(c1)

	var c2 := MeshInstance3D.new()
	c2.name = "CanopyTop"
	var s2 := SphereMesh.new()
	s2.radius = 1.15
	s2.height = 1.6
	s2.radial_segments = 6
	s2.rings = 3
	c2.mesh = s2
	c2.position = Vector3(0.25, 3.85, -0.15)
	c2.material_override = mat_foliage
	t.add_child(c2)

	add_static_box_collider(
		parent_node,
		"TreeTrunkCollider_%d" % parent_node.get_child_count(),
		Vector3(0.65 * scl, 2.2 * scl, 0.65 * scl),
		pos + Vector3(0.0, 1.1 * scl, 0.0)
	)

static func build_faceted_rock(parent_node: Node3D, pos: Vector3, sz: Vector3, mat_rock: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = "FacetedRock_%d" % parent_node.get_child_count()
	var sm := SphereMesh.new()
	sm.radius = 0.55
	sm.height = 1.05
	sm.radial_segments = 6
	sm.rings = 2
	mi.mesh = sm
	mi.position = pos
	mi.scale = sz
	mi.rotation_degrees = Vector3(8.0, fmod(absf(pos.x * 17.0 + pos.z * 9.0), 180.0), -6.0)
	mi.material_override = mat_rock
	parent_node.add_child(mi)
	add_static_box_collider(parent_node, "RockCollider_%d" % parent_node.get_child_count(), sz * 0.85, pos)

static func add_lantern(parent_node: Node3D, pos: Vector3) -> void:
	var orb := MeshInstance3D.new()
	orb.name = "Lantern_%d" % parent_node.get_child_count()
	orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var bm := BoxMesh.new()
	bm.size = Vector3(0.32, 0.42, 0.32)
	orb.mesh = bm
	var lm := StandardMaterial3D.new()
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lm.albedo_color = Hd2dMaterials.PAL_WARM_SAND
	orb.material_override = lm
	orb.position = pos
	parent_node.add_child(orb)

	var light := OmniLight3D.new()
	light.name = "LanternLight_%d" % parent_node.get_child_count()
	light.position = pos
	light.light_color = Hd2dMaterials.PAL_WARM_SAND
	light.light_energy = 1.35
	light.omni_range = 9.5
	light.shadow_enabled = false
	parent_node.add_child(light)

static func add_box_mesh(parent_node: Node3D, node_name: String, sz: Vector3, pos: Vector3, mat: Material, with_collider: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent_node.add_child(mi)
	if with_collider:
		var sb := StaticBody3D.new()
		sb.collision_layer = 2
		sb.collision_mask = 0
		var col := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = sz
		col.shape = bs
		sb.add_child(col)
		mi.add_child(sb)
	return mi
