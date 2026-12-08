class_name WarehouseGrid
extends RefCounted

enum TileType {
	FLOOR = 0,
	SHELF = 1,
	PICK_STATION = 2,
	CHARGER = 3,
	INBOUND = 4,
	OUTBOUND = 5,
}

var width: int = 20
var height: int = 12
var cell_size: float = 52.0

# Flat tile storage (no per-cell nodes)
var tiles: PackedInt32Array = PackedInt32Array()
# Shelf inventory: Vector2i -> Array[String] of SKU ids
var shelf_stock: Dictionary = {}
var astar: AStarGrid2D = AStarGrid2D.new()


func setup(p_width: int, p_height: int, p_cell_size: float) -> void:
	width = p_width
	height = p_height
	cell_size = p_cell_size
	tiles.resize(width * height)
	tiles.fill(TileType.FLOOR)
	shelf_stock.clear()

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
	return tile_type != TileType.SHELF


func is_walkable(cell: Vector2i) -> bool:
	if not in_bounds(cell):
		return false
	return is_walkable_tile(tiles[_idx(cell)])


func set_tile(cell: Vector2i, tile_type: int) -> void:
	if not in_bounds(cell):
		return
	var idx := _idx(cell)
	var prev := tiles[idx]
	tiles[idx] = tile_type
	astar.set_point_solid(cell, not is_walkable_tile(tile_type))
	if tile_type == TileType.SHELF:
		if not shelf_stock.has(cell):
			shelf_stock[cell] = []
	elif prev == TileType.SHELF:
		shelf_stock.erase(cell)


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


func would_block_docks(candidate_cell: Vector2i) -> bool:
	if not in_bounds(candidate_cell):
		return true
	var was_solid := astar.is_point_solid(candidate_cell)
	astar.set_point_solid(candidate_cell, true)

	var inbounds := get_tiles_of_type(TileType.INBOUND)
	var outbounds := get_tiles_of_type(TileType.OUTBOUND)
	var reachable := false
	for ib in inbounds:
		for ob in outbounds:
			var path := astar.get_id_path(ib, ob)
			if path.size() > 0:
				reachable = true
				break
		if reachable:
			break

	astar.set_point_solid(candidate_cell, was_solid)
	return not reachable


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
