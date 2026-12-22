class_name CrowdBudget
extends RefCounted

static func count(node: Node) -> Vector2i:
	var triangles := 0
	var instances := 0
	for part: MeshInstance3D in node.find_children("*","MeshInstance3D",true,false):
		instances += 1
		var mesh := part.mesh
		if mesh is ArrayMesh:
			for i in mesh.get_surface_count():
				triangles += maxi(mesh.surface_get_array_index_len(i),mesh.surface_get_array_len(i))/3
		else:
			triangles += mesh.get_faces().size()/3
	for batch: MultiMeshInstance3D in node.find_children("*","MultiMeshInstance3D",true,false):
		instances += 1
		triangles += batch.multimesh.mesh.get_faces().size()/3*batch.multimesh.instance_count
	return Vector2i(triangles,instances)

# 屏幕中心机位的视锥候选统计，不把 AABB 测试当成 GPU 实际绘制。
static func frustum_estimate(world: ShanheWorld3D) -> Dictionary:
	var camera := world.camera_rig.camera
	var planes := camera.get_frustum()
	var buckets := {"npc":Vector2i.ZERO,"remote":Vector2i.ZERO,"hero":Vector2i.ZERO,"terrain":Vector2i.ZERO,"vegetation":Vector2i.ZERO,"mountains":Vector2i.ZERO,"other":Vector2i.ZERO}
	var seen := {}
	var total := Vector2i.ZERO
	var geometry := world.find_children("*","MeshInstance3D",true,false)
	geometry.append_array(world.find_children("*","MultiMeshInstance3D",true,false))
	for part: GeometryInstance3D in geometry:
		if not part.is_visible_in_tree():
			continue
		var bounds: AABB = part.global_transform*part.get_aabb()
		var dist := camera.global_position.distance_to(bounds.get_center())
		if dist < part.visibility_range_begin or (part.visibility_range_end>0 and dist>=part.visibility_range_end):
			continue
		var culled := false
		for plane: Plane in planes:
			if plane.distance_to(bounds.get_center())>plane.normal.abs().dot(bounds.size*0.5):
				culled = true
				break
		if culled:
			continue
		var category := "other"
		var cursor: Node = part
		while cursor!=world:
			if cursor is Npc3D or cursor is RemoteHero or cursor is Player3D:
				category="npc" if cursor is Npc3D else ("remote" if cursor is RemoteHero else "hero")
				seen[cursor.get_instance_id()]=category
				break
			if cursor==world.climate:
				category="mountains" if part.name.begins_with("Karst") else "vegetation"
				break
			if cursor==world._terrain_root:
				category="terrain"
				break
			cursor=cursor.get_parent()
		var triangles := 0
		if part is MeshInstance3D:
			triangles = part.mesh.get_faces().size()/3
		else:
			triangles = part.multimesh.mesh.get_faces().size()/3*part.multimesh.instance_count
		var pair := Vector2i(triangles,1)
		total+=pair
		buckets[category]+=pair
	var result := {"npc":seen.values().count("npc"),"visitors":seen.values().count("remote"),"triangles":total.x,"meshes":total.y}
	for category in buckets:
		result[category+"_geometry"]=[buckets[category].x,buckets[category].y]
	return result
