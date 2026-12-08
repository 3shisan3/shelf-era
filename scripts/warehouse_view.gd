extends Node2D

const MAX_AGV_INSTANCES := 256
const MAX_CARGO_INSTANCES := 2048

var sim: WarehouseSimulation
var hover_cell: Vector2i = Vector2i(-1, -1)
var selected_tool: String = "shelf" # "", "shelf", "pick_station", "charger"

var _agv_mm_node: MultiMeshInstance2D
var _cargo_mm_node: MultiMeshInstance2D
var _agv_mm: MultiMesh
var _cargo_mm: MultiMesh


func _ready() -> void:
	_setup_multimeshes()


func _setup_multimeshes() -> void:
	var unit_quad := QuadMesh.new()
	unit_quad.size = Vector2.ONE

	_agv_mm = MultiMesh.new()
	_agv_mm.transform_format = MultiMesh.TRANSFORM_2D
	_agv_mm.use_colors = true
	_agv_mm.mesh = unit_quad
	_agv_mm.instance_count = MAX_AGV_INSTANCES * 2
	_agv_mm.visible_instance_count = 0

	_agv_mm_node = MultiMeshInstance2D.new()
	_agv_mm_node.name = "AgvMultiMesh"
	_agv_mm_node.multimesh = _agv_mm
	_agv_mm_node.z_index = 2
	add_child(_agv_mm_node)

	_cargo_mm = MultiMesh.new()
	_cargo_mm.transform_format = MultiMesh.TRANSFORM_2D
	_cargo_mm.use_colors = true
	_cargo_mm.mesh = unit_quad
	_cargo_mm.instance_count = MAX_CARGO_INSTANCES
	_cargo_mm.visible_instance_count = 0

	_cargo_mm_node = MultiMeshInstance2D.new()
	_cargo_mm_node.name = "CargoMultiMesh"
	_cargo_mm_node.multimesh = _cargo_mm
	_cargo_mm_node.z_index = 3
	add_child(_cargo_mm_node)


func sync_visuals() -> void:
	if sim == null:
		return
	_update_multimeshes()
	queue_redraw()


func _update_multimeshes() -> void:
	var cs := sim.grid.cell_size

	# 1. AGVs (body + direction headlight bar = 2 quads per AGV)
	var agv_idx := 0
	var cargo_idx := 0

	for agv in sim.agvs:
		if agv_idx + 2 > _agv_mm.instance_count:
			break
		var pos: Vector2 = agv["world_pos"]
		var heading := float(agv["heading"])
		var state := str(agv["state"])
		var body_color := Color(0.95, 0.45, 0.14) if state != "idle" else Color(0.56, 0.64, 0.74)
		var body_size := Vector2(cs * 0.62, cs * 0.50)

		_agv_mm.set_instance_transform_2d(agv_idx, Transform2D(heading, body_size, 0.0, pos))
		_agv_mm.set_instance_color(agv_idx, body_color)
		agv_idx += 1

		# Front directional indicator strip
		var front_offset := Vector2(cs * 0.24, 0.0).rotated(heading)
		var strip_size := Vector2(cs * 0.11, cs * 0.34)
		var strip_color := Color(0.99, 0.90, 0.45) if state != "idle" else Color(0.80, 0.87, 0.95)
		_agv_mm.set_instance_transform_2d(agv_idx, Transform2D(heading, strip_size, 0.0, pos + front_offset))
		_agv_mm.set_instance_color(agv_idx, strip_color)
		agv_idx += 1

		# Carried cargo box rendered in cargo MultiMesh
		var carrying := str(agv["carrying_sku"])
		if carrying != "" and cargo_idx < _cargo_mm.instance_count:
			var cargo_size := Vector2(cs * 0.34, cs * 0.34)
			var col := sim.get_sku_color(carrying)
			_cargo_mm.set_instance_transform_2d(cargo_idx, Transform2D(heading, cargo_size, 0.0, pos))
			_cargo_mm.set_instance_color(cargo_idx, col)
			cargo_idx += 1

	_agv_mm.visible_instance_count = agv_idx

	# 2. Shelf cargo crates rendered in cargo MultiMesh (up to 4 slots per shelf)
	var slot_offsets: Array[Vector2] = [
		Vector2(-0.22, -0.22),
		Vector2(0.22, -0.22),
		Vector2(-0.22, 0.22),
		Vector2(0.22, 0.22),
	]
	var crate_size := Vector2(cs * 0.28, cs * 0.28)
	for shelf_cell_var in sim.grid.shelf_stock.keys():
		var shelf_cell: Vector2i = shelf_cell_var
		var items: Array = sim.grid.shelf_stock[shelf_cell]
		var center := sim.grid.cell_to_world(shelf_cell)
		for k in range(mini(items.size(), slot_offsets.size())):
			if cargo_idx >= _cargo_mm.instance_count:
				break
			var crate_pos := center + slot_offsets[k] * cs
			_cargo_mm.set_instance_transform_2d(cargo_idx, Transform2D(0.0, crate_size, 0.0, crate_pos))
			_cargo_mm.set_instance_color(cargo_idx, sim.get_sku_color(str(items[k])))
			cargo_idx += 1

	_cargo_mm.visible_instance_count = cargo_idx


func _draw() -> void:
	if sim == null:
		return
	var g := sim.grid
	var cs := g.cell_size
	var world_size := g.get_world_size()
	var font := ThemeDB.fallback_font

	# Outer warehouse slab & border
	draw_rect(Rect2(Vector2(-10.0, -10.0), world_size + Vector2(20.0, 20.0)), Color(0.11, 0.14, 0.18), true)
	draw_rect(Rect2(Vector2.ZERO, world_size), Color(0.15, 0.19, 0.24), true)

	# Subtle safety aisle tint along left/right dock lanes
	draw_rect(Rect2(Vector2(0.0, 0.0), Vector2(cs * 2.0, world_size.y)), Color(0.06, 0.28, 0.42, 0.18), true)
	draw_rect(Rect2(Vector2(world_size.x - cs * 2.0, 0.0), Vector2(cs * 2.0, world_size.y)), Color(0.48, 0.28, 0.06, 0.18), true)

	# Draw grid tiles from flat array
	for y in range(g.height):
		for x in range(g.width):
			var cell := Vector2i(x, y)
			var tile := g.get_tile(cell)
			var rect := Rect2(Vector2(float(x) * cs, float(y) * cs), Vector2(cs, cs))
			var inner := rect.grow(-3.0)

			match tile:
				WarehouseGrid.TileType.SHELF:
					draw_rect(inner, Color(0.20, 0.29, 0.39), true)
					draw_rect(inner, Color(0.40, 0.56, 0.72), false, 2.0)
					# Cross rack dividers
					var cx := rect.position.x + cs * 0.5
					var cy := rect.position.y + cs * 0.5
					draw_line(Vector2(cx, inner.position.y), Vector2(cx, inner.end.y), Color(0.13, 0.18, 0.25), 1.5)
					draw_line(Vector2(inner.position.x, cy), Vector2(inner.end.x, cy), Color(0.13, 0.18, 0.25), 1.5)
				WarehouseGrid.TileType.PICK_STATION:
					draw_rect(inner, Color(0.32, 0.20, 0.55, 0.85), true)
					draw_rect(inner, Color(0.66, 0.48, 0.96), false, 2.0)
					draw_string(font, rect.position + Vector2(8.0, cs * 0.62), "PICK", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.92, 0.86, 1.0))
				WarehouseGrid.TileType.CHARGER:
					draw_rect(inner, Color(0.08, 0.36, 0.27, 0.85), true)
					draw_rect(inner, Color(0.22, 0.85, 0.60), false, 2.0)
					draw_string(font, rect.position + Vector2(10.0, cs * 0.62), "CHG", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.76, 1.0, 0.88))
				WarehouseGrid.TileType.INBOUND:
					draw_rect(inner, Color(0.06, 0.38, 0.58), true)
					draw_rect(inner, Color(0.32, 0.78, 0.98), false, 2.5)
					draw_string(font, rect.position + Vector2(11.0, cs * 0.62), "IN>", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.90, 0.98, 1.0))
				WarehouseGrid.TileType.OUTBOUND:
					draw_rect(inner, Color(0.56, 0.30, 0.05), true)
					draw_rect(inner, Color(0.98, 0.72, 0.22), false, 2.5)
					draw_string(font, rect.position + Vector2(6.0, cs * 0.62), "OUT>", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1.0, 0.95, 0.82))

	# Grid lines
	var grid_col := Color(0.24, 0.30, 0.38, 0.55)
	for x in range(g.width + 1):
		var px := float(x) * cs
		draw_line(Vector2(px, 0.0), Vector2(px, world_size.y), grid_col, 1.0)
	for y in range(g.height + 1):
		var py := float(y) * cs
		draw_line(Vector2(0.0, py), Vector2(world_size.x, py), grid_col, 1.0)

	# Outer wall highlight
	draw_rect(Rect2(Vector2.ZERO, world_size), Color(0.40, 0.52, 0.65), false, 2.5)

	# Active AGV A* path trails
	for agv in sim.agvs:
		var path: Array[Vector2i] = agv["path"]
		var p_idx := int(agv["path_index"])
		if path.is_empty() or p_idx >= path.size():
			continue
		var pts := PackedVector2Array()
		pts.append(Vector2(agv["world_pos"]))
		for i in range(p_idx, path.size()):
			pts.append(g.cell_to_world(path[i]))
		if pts.size() >= 2:
			var carrying := str(agv["carrying_sku"])
			var line_col := sim.get_sku_color(carrying) if carrying != "" else Color(0.98, 0.76, 0.28)
			line_col.a = 0.42
			draw_polyline(pts, line_col, 2.5, true)

	# Hover build ghost preview
	if g.in_bounds(hover_cell):
		var hrect := Rect2(Vector2(float(hover_cell.x) * cs, float(hover_cell.y) * cs), Vector2(cs, cs))
		if selected_tool != "":
			var check := sim.can_build(hover_cell, selected_tool)
			var fill := Color(0.20, 0.85, 0.50, 0.28) if check["ok"] else Color(0.95, 0.25, 0.28, 0.28)
			var border := Color(0.30, 0.96, 0.60, 0.90) if check["ok"] else Color(0.98, 0.35, 0.38, 0.90)
			draw_rect(hrect.grow(-2.0), fill, true)
			draw_rect(hrect.grow(-2.0), border, false, 2.5)
		else:
			draw_rect(hrect.grow(-2.0), Color(0.85, 0.92, 1.0, 0.65), false, 2.0)

	# Floating feedback texts
	for ft in sim.float_texts:
		var col: Color = ft["color"]
		var alpha := clampf(float(ft["life"]) / float(ft["max_life"]), 0.0, 1.0)
		col.a = alpha
		draw_string(font, Vector2(ft["pos"]), str(ft["text"]), HORIZONTAL_ALIGNMENT_CENTER, -1, 15, col)
