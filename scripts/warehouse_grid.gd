class_name WarehouseGrid
extends RefCounted

enum TileType {
	FLOOR = 0,
	SHELF = 1,
	PICK_STATION = 2,
	CHARGER = 3,
	INBOUND = 4,
	OUTBOUND = 5,
	CONVEYOR = 6,
	SORTER = 7,
	LOCKED = 8,
}

# Cardinal direction constants: 0=E, 1=S, 2=W, 3=N
const DIR_VECS: Array[Vector2i] = [
	Vector2i(1, 0),
	Vector2i(0, 1),
	Vector2i(-1, 0),
	Vector2i(0, -1),
]
const DIR_LABELS: Array[String] = ["东→", "南↓", "西←", "北↑"]

var width: int = 20
var height: int = 12
var cell_size: float = 52.0

# Flat tile storage (no per-cell nodes)
var tiles: PackedInt32Array = PackedInt32Array()
# Flat per-cell direction storage for conveyors & sorters (0=E,1=S,2=W,3=N)
var tile_dirs: PackedInt32Array = PackedInt32Array()
# Shelf multi-SKU slot storage: Vector2i -> Array[String] of SKU ids
var shelf_stock: Dictionary = {}
# Optional per-shelf SKU filter: Vector2i -> String ("" = multi-SKU mixed storage)
var shelf_filter: Dictionary = {}
# Incoming restock slot reservations: Vector2i -> int
var shelf_reserved_in: Dictionary = {}
# Outgoing pickup SKU reservations: Vector2i -> Array[String]
var shelf_reserved_out: Dictionary = {}
# M2-6: Temporary maintenance / hazard no-go cells: Vector2i -> true
var blocked_cells: Dictionary = {}

var astar: AStarGrid2D = AStarGrid2D.new()


func setup(p_width: int, p_height: int, p_cell_size: float) -> void:
	width = p_width
	height = p_height
	cell_size = p_cell_size
	tiles.resize(width * height)
	tiles.fill(TileType.FLOOR)
	tile_dirs.resize(width * height)
	tile_dirs.fill(0)
	shelf_stock.clear()
	shelf_filter.clear()
	shelf_reserved_in.clear()
	shelf_reserved_out.clear()
	blocked_cells.clear()

	astar = AStarGrid2D.new()
	astar.region = Rect2i(0, 0, width, height)
	astar.cell_size = Vector2.ONE
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_NEVER
	astar.default_compute_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_MANHATTAN
	astar.update()


func in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.x < width and cell.y >= 0 and cell.y < height


func _idx(cell: Vector2i) -> int:
	return cell.y * width + cell.x


func get_tile(cell: Vector2i) -> int:
	if not in_bounds(cell):
		return -1
	return tiles[_idx(cell)]


func is_walkable_tile(tile_type: int) -> bool:
	return tile_type != TileType.SHELF and tile_type != TileType.LOCKED


func is_cell_blocked(cell: Vector2i) -> bool:
	return blocked_cells.has(cell)


func set_blocked_cells(cells: Array[Vector2i]) -> void:
	clear_blocked_cells()
	for c in cells:
		if in_bounds(c):
			blocked_cells[c] = true
			astar.set_point_solid(c, true)


func clear_blocked_cells() -> void:
	for c_var in blocked_cells.keys():
		var c: Vector2i = c_var
		if in_bounds(c):
			astar.set_point_solid(c, not is_walkable_tile(tiles[_idx(c)]))
	blocked_cells.clear()


func is_conveyor_tile(tile_type: int) -> bool:
	return tile_type == TileType.CONVEYOR or tile_type == TileType.SORTER


func is_conveyor_cell(cell: Vector2i) -> bool:
	if not in_bounds(cell):
		return false
	return is_conveyor_tile(tiles[_idx(cell)])


static func dir_to_vec(d: int) -> Vector2i:
	return DIR_VECS[d & 3]


static func dir_to_angle(d: int) -> float:
	return float(d & 3) * (PI * 0.5)


static func dir_to_label(d: int) -> String:
	return DIR_LABELS[d & 3]


func get_tile_dir(cell: Vector2i) -> int:
	if not in_bounds(cell):
		return 0
	return tile_dirs[_idx(cell)]


func set_tile_dir(cell: Vector2i, d: int) -> void:
	if not in_bounds(cell):
		return
	tile_dirs[_idx(cell)] = d & 3


func is_walkable(cell: Vector2i) -> bool:
	if not in_bounds(cell):
		return false
	if blocked_cells.has(cell):
		return false
	return is_walkable_tile(tiles[_idx(cell)])


func set_tile(cell: Vector2i, tile_type: int, dir: int = 0) -> void:
	if not in_bounds(cell):
		return
	var idx := _idx(cell)
	var prev := tiles[idx]
	tiles[idx] = tile_type
	tile_dirs[idx] = (dir & 3) if is_conveyor_tile(tile_type) else 0
	astar.set_point_solid(cell, (not is_walkable_tile(tile_type)) or blocked_cells.has(cell))
	if tile_type == TileType.SHELF:
		if not shelf_stock.has(cell):
			shelf_stock[cell] = []
		if not shelf_filter.has(cell):
			shelf_filter[cell] = ""
		if not shelf_reserved_in.has(cell):
			shelf_reserved_in[cell] = 0
		if not shelf_reserved_out.has(cell):
			shelf_reserved_out[cell] = []
	elif prev == TileType.SHELF:
		shelf_stock.erase(cell)
		shelf_filter.erase(cell)
		shelf_reserved_in.erase(cell)
		shelf_reserved_out.erase(cell)


func cell_to_world(cell: Vector2i) -> Vector2:
	return Vector2((float(cell.x) + 0.5) * cell_size, (float(cell.y) + 0.5) * cell_size)


func world_to_cell(world_pos: Vector2) -> Vector2i:
	return Vector2i(int(floor(world_pos.x / cell_size)), int(floor(world_pos.y / cell_size)))


func get_world_size() -> Vector2:
	return Vector2(float(width) * cell_size, float(height) * cell_size)


func get_tiles_of_type(tile_type: int) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for y in range(height):
		var row_offset := y * width
		for x in range(width):
			if tiles[row_offset + x] == tile_type:
				result.append(Vector2i(x, y))
	return result


func get_adjacent_walkable(cell: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var dirs: Array[Vector2i] = [
		Vector2i(1, 0),
		Vector2i(-1, 0),
		Vector2i(0, 1),
		Vector2i(0, -1),
	]
	for d in dirs:
		var n := cell + d
		if is_walkable(n):
			result.append(n)
	return result


func find_path(from_cell: Vector2i, to_cell: Vector2i) -> Array[Vector2i]:
	if not in_bounds(from_cell) or not in_bounds(to_cell):
		return []
	if astar.is_point_solid(from_cell) or astar.is_point_solid(to_cell):
		return []
	return astar.get_id_path(from_cell, to_cell)


func find_path_avoiding(
	from_cell: Vector2i,
	to_cell: Vector2i,
	penalty_cells: Array[Vector2i],
	solid_cells: Array[Vector2i] = [],
	cell_penalty: float = 8.0
) -> Array[Vector2i]:
	if not in_bounds(from_cell) or not in_bounds(to_cell):
		return []
	if astar.is_point_solid(from_cell) or astar.is_point_solid(to_cell):
		return []

	var prev_weights: Dictionary = {}
	var prev_solids: Dictionary = {}

	for c in penalty_cells:
		if c == from_cell or c == to_cell or not in_bounds(c):
			continue
		if not astar.is_point_solid(c):
			if not prev_weights.has(c):
				prev_weights[c] = astar.get_point_weight_scale(c)
			astar.set_point_weight_scale(c, maxf(1.0, cell_penalty))

	for c in solid_cells:
		if c == from_cell or c == to_cell or not in_bounds(c):
			continue
		if not prev_solids.has(c):
			prev_solids[c] = astar.is_point_solid(c)
		astar.set_point_solid(c, true)

	var path := astar.get_id_path(from_cell, to_cell)

	for c_var in prev_solids.keys():
		var c: Vector2i = c_var
		astar.set_point_solid(c, bool(prev_solids[c]))
	for c_var in prev_weights.keys():
		var c: Vector2i = c_var
		astar.set_point_weight_scale(c, float(prev_weights[c]))

	return path


func would_block_docks(candidate_cell: Vector2i) -> bool:
	if not in_bounds(candidate_cell):
		return true
	var was_solid := astar.is_point_solid(candidate_cell)
	astar.set_point_solid(candidate_cell, true)

	var inbounds := get_tiles_of_type(TileType.INBOUND)
	var outbounds := get_tiles_of_type(TileType.OUTBOUND)
	var reachable := true
	# Ensure every inbound can reach at least one outbound and vice versa
	if inbounds.is_empty() or outbounds.is_empty():
		reachable = false
	else:
		for ib in inbounds:
			var ib_ok := false
			for ob in outbounds:
				if astar.get_id_path(ib, ob).size() > 0:
					ib_ok = true
					break
			if not ib_ok:
				reachable = false
				break
		if reachable:
			for ob in outbounds:
				var ob_ok := false
				for ib in inbounds:
					if astar.get_id_path(ib, ob).size() > 0:
						ob_ok = true
						break
				if not ob_ok:
					reachable = false
					break

	astar.set_point_solid(candidate_cell, was_solid)
	return not reachable


func would_block_docks_batch(candidate_cells: Array[Vector2i]) -> bool:
	var prev_states: Dictionary = {}
	for c in candidate_cells:
		if not in_bounds(c):
			return true
		if not prev_states.has(c):
			prev_states[c] = astar.is_point_solid(c)
		astar.set_point_solid(c, true)

	var inbounds := get_tiles_of_type(TileType.INBOUND)
	var outbounds := get_tiles_of_type(TileType.OUTBOUND)
	var reachable := not inbounds.is_empty() and not outbounds.is_empty()
	if reachable:
		for ib in inbounds:
			var ib_ok := false
			for ob in outbounds:
				if astar.get_id_path(ib, ob).size() > 0:
					ib_ok = true
					break
			if not ib_ok:
				reachable = false
				break
	if reachable:
		for ob in outbounds:
			var ob_ok := false
			for ib in inbounds:
				if astar.get_id_path(ib, ob).size() > 0:
					ob_ok = true
					break
			if not ob_ok:
				reachable = false
				break

	for c_var in prev_states.keys():
		var c: Vector2i = c_var
		astar.set_point_solid(c, bool(prev_states[c]))
	return not reachable


# --- M1-1: Multi-SKU Shelf Slot & Reservation Management ---

func set_shelf_filter(cell: Vector2i, sku_id: String) -> void:
	if get_tile(cell) == TileType.SHELF:
		shelf_filter[cell] = sku_id


func get_shelf_filter(cell: Vector2i) -> String:
	return str(shelf_filter.get(cell, ""))


func shelf_accepts_sku(cell: Vector2i, sku: String) -> bool:
	if get_tile(cell) != TileType.SHELF:
		return false
	var flt := get_shelf_filter(cell)
	return flt == "" or flt == sku


func get_shelf_reserved_in(cell: Vector2i) -> int:
	return int(shelf_reserved_in.get(cell, 0))


func get_shelf_free_slots(cell: Vector2i, capacity: int) -> int:
	if get_tile(cell) != TileType.SHELF:
		return 0
	var items: Array = shelf_stock.get(cell, [])
	var res_in := int(shelf_reserved_in.get(cell, 0))
	return maxi(0, capacity - items.size() - res_in)


func reserve_shelf_in(cell: Vector2i, capacity: int, count: int = 1) -> bool:
	var n := maxi(1, count)
	if get_shelf_free_slots(cell, capacity) < n:
		return false
	shelf_reserved_in[cell] = int(shelf_reserved_in.get(cell, 0)) + n
	return true


func release_shelf_in(cell: Vector2i, count: int = 1) -> void:
	if shelf_reserved_in.has(cell):
		shelf_reserved_in[cell] = maxi(0, int(shelf_reserved_in[cell]) - maxi(1, count))


func add_shelf_item(cell: Vector2i, sku: String, capacity: int) -> bool:
	if get_tile(cell) != TileType.SHELF:
		return false
	if not shelf_stock.has(cell):
		shelf_stock[cell] = []
	var items: Array = shelf_stock[cell]
	if items.size() >= capacity:
		return false
	items.append(sku)
	return true


func take_shelf_item(cell: Vector2i, sku: String) -> bool:
	if not shelf_stock.has(cell):
		return false
	var items: Array = shelf_stock[cell]
	var idx := items.find(sku)
	if idx == -1:
		return false
	items.remove_at(idx)
	return true


func shelf_has_sku(cell: Vector2i, sku: String) -> bool:
	if not shelf_stock.has(cell):
		return false
	var items: Array = shelf_stock[cell]
	return items.has(sku)


func get_shelf_available_sku_count(cell: Vector2i, sku: String) -> int:
	if not shelf_stock.has(cell):
		return 0
	var stock_items: Array = shelf_stock[cell]
	var count := 0
	for s in stock_items:
		if str(s) == sku:
			count += 1
	if count == 0:
		return 0
	var res_out: Array = shelf_reserved_out.get(cell, [])
	for r in res_out:
		if str(r) == sku:
			count -= 1
	return maxi(0, count)


func reserve_shelf_out(cell: Vector2i, sku: String) -> bool:
	if get_shelf_available_sku_count(cell, sku) <= 0:
		return false
	if not shelf_reserved_out.has(cell):
		shelf_reserved_out[cell] = []
	var res_out: Array = shelf_reserved_out[cell]
	res_out.append(sku)
	return true


func release_shelf_out(cell: Vector2i, sku: String) -> void:
	if not shelf_reserved_out.has(cell):
		return
	var res_out: Array = shelf_reserved_out[cell]
	var idx := res_out.find(sku)
	if idx != -1:
		res_out.remove_at(idx)


func consume_reserved_shelf_item(cell: Vector2i, sku: String) -> bool:
	release_shelf_out(cell, sku)
	return take_shelf_item(cell, sku)


func get_total_shelf_stock() -> int:
	var total := 0
	for items_var in shelf_stock.values():
		var items: Array = items_var
		total += items.size()
	return total


func get_total_shelf_capacity(capacity: int) -> int:
	return shelf_stock.size() * capacity


func get_sku_stock_counts() -> Dictionary:
	var counts: Dictionary = {}
	for items_var in shelf_stock.values():
		var items: Array = items_var
		for s in items:
			var key := str(s)
			counts[key] = int(counts.get(key, 0)) + 1
	return counts
