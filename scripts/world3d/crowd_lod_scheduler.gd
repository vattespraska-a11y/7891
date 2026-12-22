extends RefCounted
## Viewport-aware crowd LOD budget scheduler with hysteresis to prevent detail flapping.
## Always downgrades out-of-budget characters before upgrading near ones so peak geometry
## cost never temporarily spikes during dense scenes.

## Pure deterministic priority sort: prefers already-detailed characters within hysteresis_m
## and breaks ties by stable integer ID.
static func rank_candidates(items: Array, distances: Dictionary, simplified_lookup: Callable, id_lookup: Callable, hysteresis_m: float = 0.4) -> Array:
	var ranked := items.duplicate()
	ranked.sort_custom(func(a: Variant, b: Variant) -> bool:
		var da := float(distances[a]) + (hysteresis_m if bool(simplified_lookup.call(a)) else 0.0)
		var db := float(distances[b]) + (hysteresis_m if bool(simplified_lookup.call(b)) else 0.0)
		if not is_equal_approx(da, db):
			return da < db
		return int(id_lookup.call(a)) < int(id_lookup.call(b)))
	return ranked

static func assign_budget(group: Array[CharacterRig3D], limit: int, distances: Dictionary, hysteresis_m: float = 0.4) -> void:
	var ranked := rank_candidates(
		group,
		distances,
		func(r: CharacterRig3D) -> bool: return r.simplified,
		func(r: CharacterRig3D) -> int: return r.get_instance_id(),
		hysteresis_m
	)
	for i in range(ranked.size() - 1, -1, -1):
		var rig := ranked[i] as CharacterRig3D
		rig.update_detail(float(distances[rig]), i < limit)

static func update_viewport_crowd(
	rigs: Array,
	viewport: Viewport,
	camera: Camera3D,
	visitor_limit: int,
	resident_limit: int,
	hysteresis_m: float = 0.4
) -> void:
	if camera == null:
		return
	var ranges := {}
	var visitors: Array[CharacterRig3D] = []
	var residents: Array[CharacterRig3D] = []
	for node: Variant in rigs:
		var rig := node as CharacterRig3D
		if rig == null or rig.get_viewport() != viewport:
			continue
		var center := rig.global_position + Vector3.UP
		var distance := camera.global_position.distance_to(center)
		if distance > CharacterRig3D.CLOSE_OUT or not camera.is_position_in_frustum(center):
			rig.update_detail(distance, false)
			continue
		ranges[rig] = distance
		if rig.get_parent() is Npc3D:
			residents.append(rig)
		else:
			visitors.append(rig)
	assign_budget(visitors, visitor_limit, ranges, hysteresis_m)
	assign_budget(residents, resident_limit, ranges, hysteresis_m)
