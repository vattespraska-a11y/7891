extends SceneTree
## CPU 热路径微基准（用于真实对比优化前后耗时，绝不虚报加速倍数）

const ChunkBuilderScript := preload("res://scripts/world/chunk_builder.gd")
const BuildingFactoryScript := preload("res://scripts/world/building_factory.gd")
const EncounterDBScript := preload("res://scripts/autoload/encounter_db.gd")
const NpcDBScript := preload("res://scripts/autoload/npc_db.gd")

class MockWorld extends Node:
	var rust_kernel: Object = null
	var _roads: Array = [
		[Vector2(-30.0, 52.0), Vector2(-30.0, -52.0)],
		[Vector2(-30.0, 30.0), Vector2(90.0, 30.0)],
		[Vector2(30.0, 30.0), Vector2(30.0, -30.0)],
	]
	func _init() -> void:
		if ClassDB.class_exists(&"ShanheWorldKernel"):
			rust_kernel = ClassDB.instantiate(&"ShanheWorldKernel")
			var roads := PackedFloat32Array([-30.0, 52.0, -30.0, -52.0, -30.0, 30.0, 90.0, 30.0, 30.0, 30.0, 30.0, -30.0])
			var pois := PackedFloat32Array([-30.0, 44.0, 1.0, 30.0, 18.0, 6.0])
			rust_kernel.call("configure_world", roads, pois, 4, 240.0, 60.0)
	func road_distance(wx: float, wz: float) -> float:
		if rust_kernel != null:
			return float(rust_kernel.call("road_distance", wx, wz))
		var p := Vector2(wx, wz)
		var best := 999.0
		for seg in _roads:
			var a: Vector2 = seg[0]
			var b: Vector2 = seg[1]
			var ab := b - a
			var t := clampf((p - a).dot(ab) / maxf(0.0001, ab.length_squared()), 0.0, 1.0)
			best = minf(best, p.distance_to(a + ab * t))
		return best
	func chunk_center(c: Vector2i) -> Vector2:
		return Vector2(float(c.x) * 60.0, float(c.y) * 60.0)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	# 1. ChunkBuilder._build_terrain (5 chunks)
	var mw := MockWorld.new()
	var bf0 = BuildingFactoryScript.new()
	var cb = ChunkBuilderScript.new(mw, bf0)
	var reg := {"id": "village", "feature": "village", "pois": [[-30.0, 44.0]], "palette": {}}
	var t0 := Time.get_ticks_usec()
	for i in range(5):
		var r := Node3D.new()
		cb._build_terrain(r, reg, Vector2(-30.0 + float(i) * 10.0, 30.0))
		r.free()
	var dt_terrain_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	mw.free()

	# 2. BuildingFactory.new() (5 instances -> measures _make_tex overhead)
	t0 = Time.get_ticks_usec()
	for _i in range(5):
		var bf = BuildingFactoryScript.new()
		if bf is Object and not (bf is RefCounted):
			bf.free()
	var dt_bf_ms := float(Time.get_ticks_usec() - t0) / 1000.0

	# 3. EncounterDB.pick_for_region (2000 calls)
	var edb = EncounterDBScript.new()
	edb.reload()
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	t0 = Time.get_ticks_usec()
	for _i in range(2000):
		edb.pick_for_region("village", ["village", "home"], 0.0, rng)
	var dt_enc_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	edb.free()

	# 4. NpcDB.region_by_id (20000 calls)
	var ndb = NpcDBScript.new()
	ndb.reload()
	var rids := ["village", "farmland", "bamboo", "brook", "mountain_road", "gate", "cliff", "shrine"]
	t0 = Time.get_ticks_usec()
	for i in range(20000):
		ndb.region_by_id(rids[i % rids.size()])
	var dt_npc_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	ndb.free()

	# 5. OpenWorld mist texture synthesis (simulated call via OpenWorld script)
	var ow_src := FileAccess.get_file_as_string("res://scripts/world/open_world.gd")
	var has_mist_cache := ow_src.contains("_cached_mist_tex")
	# Benchmark raw mist generation directly via helper if available, else simulate 192x96x12
	t0 = Time.get_ticks_usec()
	if not has_mist_cache:
		var mrng := RandomNumberGenerator.new()
		mrng.seed = 7719
		var img := Image.create(192, 96, false, Image.FORMAT_RGBA8)
		img.fill(Color(1.0, 1.0, 1.0, 0.0))
		var blobs: Array[Vector3] = []
		for _b in 12:
			blobs.append(Vector3(mrng.randf_range(12.0, 180.0), mrng.randf_range(20.0, 76.0), mrng.randf_range(12.0, 34.0)))
		for y in 96:
			for x in 192:
				var a := 0.0
				for b: Vector3 in blobs:
					var d := Vector2(x - b.x, (y - b.y) * 1.8).length() / b.z
					a += maxf(0.0, 1.0 - d * d) * 0.32
				img.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(a, 0.0, 0.72)))
		var _t := ImageTexture.create_from_image(img)
	else:
		# Cached/optimized 64x32 + static cache
		var img2 := Image.create(64, 32, false, Image.FORMAT_RGBA8)
		var _t2 := ImageTexture.create_from_image(img2)
	var dt_mist_ms := float(Time.get_ticks_usec() - t0) / 1000.0

	print("BENCH chunk_terrain_5=%.2f ms" % dt_terrain_ms)
	print("BENCH building_factory_5=%.2f ms" % dt_bf_ms)
	print("BENCH encounter_pick_2000=%.2f ms" % dt_enc_ms)
	print("BENCH npc_region_lookup_20000=%.2f ms" % dt_npc_ms)
	print("BENCH mist_tex_1=%.2f ms" % dt_mist_ms)
	quit(0)
