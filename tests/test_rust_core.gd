extends SceneTree
## Native Rust GDExtension smoke & determinism verification.

var _failures: Array[String] = []

func _initialize() -> void:
	_run.call_deferred()

func _expect(ok: bool, msg: String) -> void:
	if not ok:
		_failures.append(msg)

func _run() -> void:
	_expect(ClassDB.class_exists(&"ShanheWorldKernel"), "Missing ShanheWorldKernel GDExtension class")
	_expect(ClassDB.class_exists(&"ShanheCombatEngine"), "Missing ShanheCombatEngine GDExtension class")
	if _failures.is_empty():
		var kernel: Variant = ClassDB.instantiate(&"ShanheWorldKernel")
		_expect(kernel != null, "Failed to instantiate ShanheWorldKernel")
		var roads := PackedFloat32Array([-30.0, 52.0, -30.0, -52.0, -30.0, 30.0, 30.0, 30.0])
		var pois := PackedFloat32Array([-30.0, 44.0, 1.0, 30.0, 18.0, 6.0])
		kernel.configure_world(roads, pois, 4, 240.0, 60.0)

		var rd_on_road := float(kernel.road_distance(-30.0, 20.0))
		var rd_off_road := float(kernel.road_distance(-20.0, 20.0))
		_expect(rd_on_road < 0.01, "Expected 0 distance on road, got %.4f" % rd_on_road)
		_expect(absf(rd_off_road - 10.0) < 0.05, "Expected 10m off road, got %.4f" % rd_off_road)

		var h_village := float(kernel.height_at(-30.0, 48.0, 1))
		var h_brook := float(kernel.height_at(-90.0, -31.0, 4))
		_expect(absf(h_village - 0.14) < 0.06, "Unexpected road/village height %.4f" % h_village)
		_expect(h_brook < -0.35, "Expected carved brook depth < -0.35, got %.4f" % h_brook)

		var grid_ids := PackedInt32Array([
			0, 0, 0, 0,
			4, 3, 5, 7,
			2, 1, 6, 8,
			0, 0, 0, 0,
		])
		var splat: Dictionary = kernel.sample_terrain_grid(-128.0, -128.0, 4.0, 64, 64, grid_ids)
		_expect((splat.get("height", PackedFloat32Array()) as PackedFloat32Array).size() == 4096, "height grid size mismatch")
		_expect((splat.get("base_id", PackedByteArray()) as PackedByteArray).size() == 4096, "base_id size mismatch")
		_expect((splat.get("tint_rgba", PackedByteArray()) as PackedByteArray).size() == 16384, "tint size mismatch")

		var npc_pos := PackedVector3Array([
			Vector3(-30.0, 0.0, 46.0),
			Vector3(-12.0, 0.0, 48.0),
			Vector3(-30.0, 0.0, 10.0),
		])
		var budget: PackedInt32Array = kernel.compute_npc_budget(Vector3(-30.0, 0.0, 48.0), npc_pos, 2, 25.0, 15.0)
		_expect(budget.size() == 3 and budget[0] == 2 and budget[1] == 1 and budget[2] == 0,
			"NPC budget mismatch: %s" % [budget])

		var chunks: PackedInt32Array = kernel.compute_chunk_window(-30.0, 30.0, 1)
		_expect(chunks.size() == 18, "Expected 3x3=9 chunk pairs (18 ints), got %d" % chunks.size())

		var combat: Variant = ClassDB.instantiate(&"ShanheCombatEngine")
		_expect(combat != null, "Failed to instantiate ShanheCombatEngine")
		var targets := PackedVector3Array([
			Vector3(0.0, 0.0, 2.2),
			Vector3(0.0, 0.0, -3.0),
			Vector3(0.0, 0.0, 1.2),
		])
		var hits: PackedInt32Array = combat.evaluate_slash_hits(Vector3.ZERO, Vector3(0.0, 0.0, 1.0), 3.0, 0.1, targets)
		_expect(hits.size() == 2 and hits[0] == 2 and hits[1] == 0, "Expected sorted hits [2, 0], got %s" % [hits])
		var mdmg := int(combat.compute_melee_damage(20, 3, 4, true))
		_expect(mdmg == 31, "Expected combo-3 SwordIntent dmg 31, got %d" % mdmg)
		var bdmg := int(combat.resolve_battle_damage(12, 2, 1.0, false, false))
		_expect(bdmg == 10, "Expected battle dmg 10, got %d" % bdmg)

	if _failures.is_empty():
		print("RUST_CORE_TEST ok classes=2")
		quit(0)
	else:
		for f in _failures:
			printerr("RUST_CORE_TEST FAIL: ", f)
		quit(1)
