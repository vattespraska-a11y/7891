class_name SpatialHashGrid
extends RefCounted
## Uniform 2D (XZ) Spatial Hash Grid for O(1) cell-local proximity & AoI queries.
## Adapts Nystrom's Spatial Partition pattern and grid-based Interest Management
## (Boulanger et al., NetGames 2006; Liu & Theodoropoulos, ACM CSUR 2014).

var cell_size: float = 16.0
var _cells: Dictionary = {}
var _entity_cell: Dictionary = {}
var _entity_pos: Dictionary = {}

func _init(p_cell_size: float = 16.0) -> void:
	cell_size = maxf(1.0, p_cell_size)

func cell_of(pos_xz: Vector2) -> Vector2i:
	return Vector2i(floori(pos_xz.x / cell_size), floori(pos_xz.y / cell_size))

func upsert(entity: Variant, pos_xz: Vector2) -> void:
	if entity == null:
		return
	var next_cell := cell_of(pos_xz)
	if _entity_cell.has(entity):
		var old_cell: Vector2i = _entity_cell[entity]
		if old_cell != next_cell:
			_erase_from_cell(old_cell, entity)
			_insert_into_cell(next_cell, entity)
			_entity_cell[entity] = next_cell
	else:
		_insert_into_cell(next_cell, entity)
		_entity_cell[entity] = next_cell
	_entity_pos[entity] = pos_xz

func remove(entity: Variant) -> bool:
	if not _entity_cell.has(entity):
		return false
	var cell: Vector2i = _entity_cell[entity]
	_erase_from_cell(cell, entity)
	_entity_cell.erase(entity)
	_entity_pos.erase(entity)
	return true

func clear() -> void:
	_cells.clear()
	_entity_cell.clear()
	_entity_pos.clear()

func size() -> int:
	return _entity_cell.size()

func cell_count() -> int:
	return _cells.size()

func has_entity(entity: Variant) -> bool:
	return _entity_cell.has(entity)

func position_of(entity: Variant) -> Vector2:
	return _entity_pos.get(entity, Vector2.ZERO) as Vector2

## Exact circular Area-of-Interest query visiting only grid cells overlapping the radius.
func query_radius(center_xz: Vector2, radius: float, filter: Callable = Callable()) -> Array:
	var results: Array = []
	if radius <= 0.0 or _cells.is_empty():
		return results
	var r_sq := radius * radius
	var min_c := cell_of(center_xz - Vector2(radius, radius))
	var max_c := cell_of(center_xz + Vector2(radius, radius))
	var stale: Array = []
	for cx in range(min_c.x, max_c.x + 1):
		for cz in range(min_c.y, max_c.y + 1):
			var key := Vector2i(cx, cz)
			if not _cells.has(key):
				continue
			for entity: Variant in (_cells[key] as Array):
				if typeof(entity) == TYPE_OBJECT and not is_instance_valid(entity):
					stale.append(entity)
					continue
				var pos: Vector2 = _entity_pos.get(entity, Vector2.ZERO)
				if center_xz.distance_squared_to(pos) <= r_sq:
					if not filter.is_valid() or bool(filter.call(entity)):
						results.append(entity)
	for dead: Variant in stale:
		remove(dead)
	return results

## Returns the closest entity strictly within max_radius (d^2 < max_radius^2), or null.
func query_nearest(center_xz: Vector2, max_radius: float, filter: Callable = Callable()) -> Variant:
	if max_radius <= 0.0 or _cells.is_empty():
		return null
	var best: Variant = null
	var best_sq := max_radius * max_radius
	var min_c := cell_of(center_xz - Vector2(max_radius, max_radius))
	var max_c := cell_of(center_xz + Vector2(max_radius, max_radius))
	var stale: Array = []
	for cx in range(min_c.x, max_c.x + 1):
		for cz in range(min_c.y, max_c.y + 1):
			var key := Vector2i(cx, cz)
			if not _cells.has(key):
				continue
			for entity: Variant in (_cells[key] as Array):
				if typeof(entity) == TYPE_OBJECT and not is_instance_valid(entity):
					stale.append(entity)
					continue
				if filter.is_valid() and not bool(filter.call(entity)):
					continue
				var pos: Vector2 = _entity_pos.get(entity, Vector2.ZERO)
				var d_sq := center_xz.distance_squared_to(pos)
				if d_sq < best_sq:
					best_sq = d_sq
					best = entity
	for dead: Variant in stale:
		remove(dead)
	return best

func _insert_into_cell(cell: Vector2i, entity: Variant) -> void:
	if not _cells.has(cell):
		_cells[cell] = [entity]
	else:
		(_cells[cell] as Array).append(entity)

func _erase_from_cell(cell: Vector2i, entity: Variant) -> void:
	if not _cells.has(cell):
		return
	var bucket: Array = _cells[cell]
	bucket.erase(entity)
	if bucket.is_empty():
		_cells.erase(cell)
