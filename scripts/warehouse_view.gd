extends Node2D

const MAX_AGV_INSTANCES := 256
const MAX_CARGO_INSTANCES := 2048

var sim: WarehouseSimulation
var hover_cell: Vector2i = Vector2i(-1, -1)
var selected_tool: String = "shelf" # "", "shelf", "pick_station", "charger"
var show_heatmap: bool = false
var ui_font: Font = null

var _agv_mm_node: MultiMeshInstance2D
var _cargo_mm_node: MultiMeshInstance2D
var _agv_mm: MultiMesh
var _cargo_mm: MultiMesh

# Real Kenney CC0 textures
var _tex_floor: Texture2D
var _tex_aisle: Texture2D
var _tex_wall: Texture2D
var _tex_shelf_base: Texture2D
var _tex_shelf_brackets: Texture2D
var _tex_pad_inbound: Texture2D
var _tex_pad_outbound: Texture2D
var _tex_pad_pick: Texture2D
var _tex_pad_charger: Texture2D
var _tex_dock_inbound: Texture2D
var _tex_dock_outbound: Texture2D
var _tex_pick_station: Texture2D
var _tex_charger_coil: Texture2D
var _tex_arrow_in: Texture2D
var _tex_arrow_out: Texture2D
var _tex_agv: Texture2D
var _tex_crate: Texture2D


func _ready() -> void:
	_load_textures()
	_setup_multimeshes()


func _load_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		var res := load(path)
		if res is Texture2D:
			return res
	return null


func _load_textures() -> void:
	_tex_floor = _load_tex("res://assets/sprites/floor_tile.png")
	_tex_aisle = _load_tex("res://assets/sprites/floor_aisle.png")
	_tex_wall = _load_tex("res://assets/sprites/wall_tile.png")
	_tex_shelf_base = _load_tex("res://assets/sprites/shelf_base.png")
	_tex_shelf_brackets = _load_tex("res://assets/sprites/shelf_brackets.png")
	_tex_pad_inbound = _load_tex("res://assets/sprites/pad_inbound.png")
	_tex_pad_outbound = _load_tex("res://assets/sprites/pad_outbound.png")
	_tex_pad_pick = _load_tex("res://assets/sprites/pad_pick.png")
	_tex_pad_charger = _load_tex("res://assets/sprites/pad_charger.png")
	_tex_dock_inbound = _load_tex("res://assets/sprites/dock_inbound.png")
	_tex_dock_outbound = _load_tex("res://assets/sprites/dock_outbound.png")
	_tex_pick_station = _load_tex("res://assets/sprites/pick_station.png")
	_tex_charger_coil = _load_tex("res://assets/sprites/charger_coil.png")
	_tex_arrow_in = _load_tex("res://assets/ui/arrow_blue_e.png")
	_tex_arrow_out = _load_tex("res://assets/ui/arrow_yellow_e.png")
	_tex_agv = _load_tex("res://assets/sprites/agv_carrier.png")
	_tex_crate = _load_tex("res://assets/sprites/crate_neutral.png")


func _create_2d_quad_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector2Array([
		Vector2(-0.5, -0.5),
		Vector2(0.5, -0.5),
		Vector2(0.5, 0.5),
		Vector2(-0.5, 0.5),
	])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([
		Vector2(0.0, 0.0),
		Vector2(1.0, 0.0),
		Vector2(1.0, 1.0),
		Vector2(0.0, 1.0),
	])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _setup_multimeshes() -> void:
	var quad_2d := _create_2d_quad_mesh()

	_agv_mm = MultiMesh.new()
	_agv_mm.transform_format = MultiMesh.TRANSFORM_2D
	_agv_mm.use_colors = true
	_agv_mm.mesh = quad_2d
	_agv_mm.instance_count = MAX_AGV_INSTANCES
	_agv_mm.visible_instance_count = 0

	_agv_mm_node = MultiMeshInstance2D.new()
	_agv_mm_node.name = "AgvMultiMesh"
	_agv_mm_node.multimesh = _agv_mm
	_agv_mm_node.texture = _tex_agv
	_agv_mm_node.z_index = 2
	add_child(_agv_mm_node)

	_cargo_mm = MultiMesh.new()
	_cargo_mm.transform_format = MultiMesh.TRANSFORM_2D
	_cargo_mm.use_colors = true
	_cargo_mm.mesh = quad_2d
	_cargo_mm.instance_count = MAX_CARGO_INSTANCES
	_cargo_mm.visible_instance_count = 0

	_cargo_mm_node = MultiMeshInstance2D.new()
	_cargo_mm_node.name = "CargoMultiMesh"
	_cargo_mm_node.multimesh = _cargo_mm
	_cargo_mm_node.texture = _tex_crate
	_cargo_mm_node.z_index = 3
	add_child(_cargo_mm_node)


func sync_visuals() -> void:
	if sim == null:
		return
	_update_multimeshes()
	queue_redraw()


func _update_multimeshes() -> void:
	var cs := sim.grid.cell_size
	var agv_idx := 0
	var cargo_idx := 0

	# 1. AGV Robots (textured MultiMeshInstance2D)
	var agv_scale_base := Vector2(cs * 0.88, cs * 0.88)
	for agv in sim.agvs:
		if agv_idx >= _agv_mm.instance_count:
			break
		var pos: Vector2 = agv["world_pos"]
		var facing_x := float(agv.get("facing_x", 1.0))
		if absf(facing_x) < 0.5:
			facing_x = 1.0
		var state := str(agv["state"])
		var task_type := str(agv.get("task_type", ""))
		var carrying_packed := bool(agv.get("carrying_packed", false))
		var bat := float(agv.get("battery", 100.0))
		var is_yielding := bool(agv.get("yielding", false))

		var tint := Color(0.84, 0.90, 0.96)
		if bat <= 0.01 and state != "charging":
			tint = Color(1.0, 0.48, 0.48)
		elif state == "charging":
			tint = Color(0.45, 1.0, 0.78)
		elif state == "to_charger":
			tint = Color(0.52, 0.94, 0.92)
		elif is_yielding:
			tint = Color(1.0, 0.90, 0.50)
		elif state == "waiting_dock":
			tint = Color(0.75, 0.82, 1.0)
		elif task_type == "restock":
			tint = Color(0.56, 0.92, 1.0)
		elif carrying_packed or task_type == "order_to_outbound":
			tint = Color(0.58, 1.0, 0.72)
		elif state != "idle":
			tint = Color(1.0, 0.80, 0.44)

		var xform := Transform2D(0.0, Vector2(agv_scale_base.x * facing_x, agv_scale_base.y), 0.0, pos)
		_agv_mm.set_instance_transform_2d(agv_idx, xform)
		_agv_mm.set_instance_color(agv_idx, tint)
		agv_idx += 1

		# Carried cargo crate perched on top of AGV bed
		var carrying := str(agv["carrying_sku"])
		if carrying != "" and cargo_idx < _cargo_mm.instance_count:
			var cargo_size := Vector2(cs * (0.44 if carrying_packed else 0.38), cs * (0.44 if carrying_packed else 0.38))
			var col := sim.get_sku_color(carrying).lightened(0.32 if carrying_packed else 0.18)
			var crate_pos := pos + Vector2(-facing_x * cs * 0.08, -cs * 0.16)
			_cargo_mm.set_instance_transform_2d(cargo_idx, Transform2D(0.0, cargo_size, 0.0, crate_pos))
			_cargo_mm.set_instance_color(cargo_idx, col)
			cargo_idx += 1

	_agv_mm.visible_instance_count = agv_idx

	# 2. Shelf multi-SKU cargo crates rendered in CargoMultiMesh (up to 4 slots per shelf)
	var slot_offsets: Array[Vector2] = [
		Vector2(-0.21, -0.23),
		Vector2(0.21, -0.23),
		Vector2(-0.21, 0.14),
		Vector2(0.21, 0.14),
	]
	var crate_size := Vector2(cs * 0.33, cs * 0.33)
	for shelf_cell_var in sim.grid.shelf_stock.keys():
		var shelf_cell: Vector2i = shelf_cell_var
		var items: Array = sim.grid.shelf_stock[shelf_cell]
		var center := sim.grid.cell_to_world(shelf_cell)
		for k in range(mini(items.size(), slot_offsets.size())):
			if cargo_idx >= _cargo_mm.instance_count:
				break
			var crate_pos := center + slot_offsets[k] * cs
			var col := sim.get_sku_color(str(items[k])).lightened(0.22)
			_cargo_mm.set_instance_transform_2d(cargo_idx, Transform2D(0.0, crate_size, 0.0, crate_pos))
			_cargo_mm.set_instance_color(cargo_idx, col)
			cargo_idx += 1

	# 3. Inbound dock buffer crates rendered in CargoMultiMesh
	var dock_offsets: Array[Vector2] = [
		Vector2(-0.26, -0.26),
		Vector2(-0.26, 0.08),
		Vector2(0.06, -0.26),
		Vector2(0.06, 0.08),
	]
	var mini_crate_size := Vector2(cs * 0.25, cs * 0.25)
	for ib_cell_var in sim.inbound_docks.keys():
		var ib_cell: Vector2i = ib_cell_var
		var dock: Dictionary = sim.inbound_docks[ib_cell]
		var buf: Array = dock.get("stock", [])
		var center := sim.grid.cell_to_world(ib_cell)
		for k in range(mini(buf.size(), dock_offsets.size())):
			if cargo_idx >= _cargo_mm.instance_count:
				break
			var crate_pos := center + dock_offsets[k] * cs
			var col := sim.get_sku_color(str(buf[k])).lightened(0.20)
			_cargo_mm.set_instance_transform_2d(cargo_idx, Transform2D(0.0, mini_crate_size, 0.0, crate_pos))
			_cargo_mm.set_instance_color(cargo_idx, col)
			cargo_idx += 1

	# 4. Pick station active/packed parcels rendered in CargoMultiMesh (up to 3 slots)
	var pick_offsets: Array[Vector2] = [
		Vector2(-0.26, -0.24),
		Vector2(0.0, -0.24),
		Vector2(0.26, -0.24),
	]
	var pick_crate_size := Vector2(cs * 0.24, cs * 0.24)
	for ps_cell_var in sim.pick_stations.keys():
		var ps_cell: Vector2i = ps_cell_var
		var st: Dictionary = sim.pick_stations[ps_cell]
		var jobs: Array = st.get("jobs", [])
		var center := sim.grid.cell_to_world(ps_cell)
		for k in range(mini(jobs.size(), pick_offsets.size())):
			if cargo_idx >= _cargo_mm.instance_count:
				break
			var job: Dictionary = jobs[k]
			var is_ready := str(job.get("status", "")) == "packed"
			var col := sim.get_sku_color(str(job.get("sku", "elec"))).lightened(0.35 if is_ready else 0.12)
			var crate_pos := center + pick_offsets[k] * cs
			_cargo_mm.set_instance_transform_2d(cargo_idx, Transform2D(0.0, pick_crate_size, 0.0, crate_pos))
			_cargo_mm.set_instance_color(cargo_idx, col)
			cargo_idx += 1

	_cargo_mm.visible_instance_count = cargo_idx


func _draw() -> void:
	if sim == null:
		return
	var g := sim.grid
	var cs := g.cell_size
	var world_size := g.get_world_size()
	var font: Font = ui_font if ui_font != null else ThemeDB.fallback_font

	# Outer concrete warehouse wall ring (1-tile perimeter using real wall texture)
	if _tex_wall != null:
		var wall_tint := Color(0.50, 0.56, 0.64, 1.0)
		for x in range(-1, g.width + 1):
			draw_texture_rect(_tex_wall, Rect2(Vector2(float(x) * cs, -cs), Vector2(cs, cs)), false, wall_tint)
			draw_texture_rect(_tex_wall, Rect2(Vector2(float(x) * cs, float(g.height) * cs), Vector2(cs, cs)), false, wall_tint)
		for y in range(0, g.height):
			draw_texture_rect(_tex_wall, Rect2(Vector2(-cs, float(y) * cs), Vector2(cs, cs)), false, wall_tint)
			draw_texture_rect(_tex_wall, Rect2(Vector2(float(g.width) * cs, float(y) * cs), Vector2(cs, cs)), false, wall_tint)
	else:
		draw_rect(Rect2(Vector2(-10.0, -10.0), world_size + Vector2(20.0, 20.0)), Color(0.11, 0.14, 0.18), true)

	# Draw tiled warehouse floor + buildings from flat grid array (zero per-cell nodes)
	var floor_tint := Color(0.44, 0.49, 0.56, 1.0)
	var floor_alt := Color(0.40, 0.45, 0.52, 1.0)
	var in_lane_tint := Color(0.42, 0.66, 0.84, 1.0)
	var out_lane_tint := Color(0.82, 0.62, 0.38, 1.0)
	var shelf_cap := sim.get_building_capacity("shelf")
	var pick_cap := sim.get_building_capacity("pick_station")

	for y in range(g.height):
		for x in range(g.width):
			var cell := Vector2i(x, y)
			var rect := Rect2(Vector2(float(x) * cs, float(y) * cs), Vector2(cs, cs))
			var tile := g.get_tile(cell)

			# Base floor texture
			if x < 2 and _tex_aisle != null:
				draw_texture_rect(_tex_aisle, rect, false, in_lane_tint)
			elif x >= g.width - 2 and _tex_aisle != null:
				draw_texture_rect(_tex_aisle, rect, false, out_lane_tint)
			elif _tex_floor != null:
				var ftint := floor_tint if ((x + y) % 2 == 0) else floor_alt
				draw_texture_rect(_tex_floor, rect, false, ftint)
			else:
				draw_rect(rect, Color(0.15, 0.19, 0.24), true)

			var inner := rect.grow(-2.0)
			var building_rect := rect.grow(-4.0)

			match tile:
				WarehouseGrid.TileType.SHELF:
					if _tex_shelf_base != null:
						draw_texture_rect(_tex_shelf_base, inner, false, Color(0.84, 0.90, 0.96, 1.0))
					if _tex_shelf_brackets != null:
						draw_texture_rect(_tex_shelf_brackets, inner, false, Color(0.75, 0.88, 1.0, 0.78))
					_draw_shelf_overlay(rect, cell, shelf_cap)
				WarehouseGrid.TileType.PICK_STATION:
					if _tex_pad_pick != null:
						draw_texture_rect(_tex_pad_pick, inner, false, Color.WHITE)
					if _tex_pick_station != null:
						draw_texture_rect(_tex_pick_station, building_rect, false, Color(0.92, 0.95, 1.0, 1.0))
					_draw_pick_station_overlay(rect, cell, pick_cap)
				WarehouseGrid.TileType.CHARGER:
					if _tex_pad_charger != null:
						draw_texture_rect(_tex_pad_charger, inner, false, Color.WHITE)
					if _tex_charger_coil != null:
						draw_texture_rect(_tex_charger_coil, building_rect, false, Color(0.88, 1.0, 0.92, 1.0))
					_draw_charger_overlay(rect, cell, font)
				WarehouseGrid.TileType.INBOUND:
					if _tex_pad_inbound != null:
						draw_texture_rect(_tex_pad_inbound, inner, false, Color.WHITE)
					if _tex_dock_inbound != null:
						draw_texture_rect(_tex_dock_inbound, building_rect, false, Color(0.84, 0.96, 1.0, 1.0))
					if _tex_arrow_in != null:
						var ar := Rect2(rect.position + Vector2(cs * 0.66, cs * 0.34), Vector2(cs * 0.28, cs * 0.32))
						draw_texture_rect(_tex_arrow_in, ar, false, Color.WHITE)
					_draw_inbound_overlay(rect, cell, font)
				WarehouseGrid.TileType.OUTBOUND:
					if _tex_pad_outbound != null:
						draw_texture_rect(_tex_pad_outbound, inner, false, Color.WHITE)
					if _tex_dock_outbound != null:
						draw_texture_rect(_tex_dock_outbound, building_rect, false, Color(1.0, 0.94, 0.84, 1.0))
					if _tex_arrow_out != null:
						var ar := Rect2(rect.position + Vector2(cs * 0.66, cs * 0.34), Vector2(cs * 0.28, cs * 0.32))
						draw_texture_rect(_tex_arrow_out, ar, false, Color.WHITE)
					_draw_outbound_overlay(rect, cell, font)

	# Subtle technical grid overlay (debug/navigation aid)
	var grid_col := Color(0.16, 0.22, 0.28, 0.32)
	for x in range(g.width + 1):
		var px := float(x) * cs
		draw_line(Vector2(px, 0.0), Vector2(px, world_size.y), grid_col, 1.0)
	for y in range(g.height + 1):
		var py := float(y) * cs
		draw_line(Vector2(0.0, py), Vector2(world_size.x, py), grid_col, 1.0)

	# M1-7: Optional Corridor Traffic Heatmap Overlay (procedural thermal effect over real floor)
	if show_heatmap:
		var peak := maxf(1.0, sim.max_cell_traffic)
		for y in range(g.height):
			for x in range(g.width):
				var cell := Vector2i(x, y)
				if not g.is_walkable(cell):
					continue
				var heat := sim.get_cell_traffic(cell)
				if heat <= 0.05:
					continue
				var norm := clampf(heat / peak, 0.0, 1.0)
				var hcol: Color
				if norm < 0.5:
					hcol = Color(0.14, 0.72, 0.96, 0.22).lerp(Color(0.98, 0.82, 0.18, 0.42), norm * 2.0)
				else:
					hcol = Color(0.98, 0.82, 0.18, 0.42).lerp(Color(0.98, 0.24, 0.22, 0.58), (norm - 0.5) * 2.0)
				var hrect := Rect2(Vector2(float(x) * cs, float(y) * cs), Vector2(cs, cs)).grow(-2.0)
				draw_rect(hrect, hcol, true)
				if norm >= 0.35:
					draw_rect(hrect, Color(hcol.r, hcol.g, hcol.b, 0.85), false, 1.5)

	# Active AGV A* path navigation trails, yielding rings, & battery bars (procedural effect)
	var low_bat_th := sim.get_low_battery_threshold()
	for agv in sim.agvs:
		var pos := Vector2(agv["world_pos"])
		var st := str(agv["state"])
		var bat := float(agv.get("battery", 100.0))
		var bmax := maxf(1.0, float(agv.get("battery_max", 100.0)))
		var bat_ratio := clampf(bat / bmax, 0.0, 1.0)

		if st == "waiting_dock":
			draw_arc(pos, cs * 0.42, 0.0, TAU, 20, Color(0.38, 0.84, 1.0, 0.85), 2.0, true)
		elif st == "charging":
			draw_arc(pos, cs * 0.44, 0.0, TAU, 24, Color(0.24, 0.96, 0.62, 0.90), 2.4, true)
		elif bool(agv.get("yielding", false)):
			draw_arc(pos, cs * 0.43, 0.0, TAU, 20, Color(1.0, 0.78, 0.22, 0.92), 2.4, true)
			draw_string(font, pos + Vector2(-6.0, -cs * 0.40), "让", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1.0, 0.88, 0.36))
		elif bat <= 0.01:
			draw_arc(pos, cs * 0.44, 0.0, TAU, 20, Color(0.99, 0.28, 0.32, 0.92), 2.4, true)
			draw_string(font, pos + Vector2(-12.0, -cs * 0.40), "低电", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1.0, 0.44, 0.44))

		# Per-AGV crisp battery bar underneath sprite
		var bar_w := cs * 0.64
		var bar_rect := Rect2(pos + Vector2(-bar_w * 0.5, cs * 0.34), Vector2(bar_w, 4.0))
		draw_rect(bar_rect, Color(0.06, 0.09, 0.14, 0.88), true)
		var bat_col := Color(0.24, 0.92, 0.56) if bat_ratio > 0.50 else (Color(0.98, 0.78, 0.24) if bat > low_bat_th else Color(0.98, 0.32, 0.36))
		if bat_ratio > 0.0:
			draw_rect(Rect2(bar_rect.position, Vector2(bar_w * bat_ratio, 4.0)), bat_col, true)

		var path: Array[Vector2i] = agv["path"]
		var p_idx := int(agv["path_index"])
		if path.is_empty() or p_idx >= path.size():
			continue
		var pts := PackedVector2Array()
		pts.append(pos)
		for i in range(p_idx, path.size()):
			pts.append(g.cell_to_world(path[i]))
		if pts.size() >= 2:
			var carrying := str(agv["carrying_sku"])
			var is_packed := bool(agv.get("carrying_packed", false))
			var dtag := str(agv.get("dispatch_tag", ""))
			var line_col := Color(0.32, 0.96, 0.62) if is_packed else (sim.get_sku_color(carrying) if carrying != "" else Color(0.98, 0.78, 0.30))
			var line_w := 2.5
			if str(agv.get("task_type", "")) == "charge":
				line_col = Color(0.24, 0.96, 0.74)
			elif dtag == "急单" or dtag == "急发运":
				line_col = Color(1.0, 0.38, 0.42)
				line_w = 3.0
			line_col.a = 0.58
			draw_polyline(pts, line_col, line_w, true)

	# Hover build ghost preview (real building texture ghost + valid/invalid ring)
	if g.in_bounds(hover_cell):
		var hrect := Rect2(Vector2(float(hover_cell.x) * cs, float(hover_cell.y) * cs), Vector2(cs, cs))
		if selected_tool != "":
			var check := sim.can_build(hover_cell, selected_tool)
			var ok := bool(check["ok"])
			var ghost_tex := _get_tool_preview_texture(selected_tool)
			if ghost_tex != null:
				var gtint := Color(0.55, 1.0, 0.72, 0.58) if ok else Color(1.0, 0.42, 0.42, 0.50)
				draw_texture_rect(ghost_tex, hrect.grow(-3.0), false, gtint)
			var fill := Color(0.20, 0.85, 0.50, 0.22) if ok else Color(0.95, 0.25, 0.28, 0.24)
			var border := Color(0.30, 0.96, 0.60, 0.95) if ok else Color(0.98, 0.35, 0.38, 0.95)
			draw_rect(hrect.grow(-2.0), fill, true)
			draw_rect(hrect.grow(-2.0), border, false, 2.5)
		else:
			draw_rect(hrect.grow(-2.0), Color(0.85, 0.94, 1.0, 0.75), false, 2.2)

	# Floating economy feedback texts (procedural effect)
	for ft in sim.float_texts:
		var col: Color = ft["color"]
		var alpha := clampf(float(ft["life"]) / float(ft["max_life"]), 0.0, 1.0)
		var shadow := Color(0.04, 0.06, 0.09, alpha * 0.85)
		col.a = alpha
		var p := Vector2(ft["pos"])
		draw_string(font, p + Vector2(1.0, 1.0), str(ft["text"]), HORIZONTAL_ALIGNMENT_CENTER, -1, 14, shadow)
		draw_string(font, p, str(ft["text"]), HORIZONTAL_ALIGNMENT_CENTER, -1, 14, col)


func _draw_shelf_overlay(rect: Rect2, cell: Vector2i, cap: int) -> void:
	var items: Array = sim.grid.shelf_stock.get(cell, [])
	var res_in := sim.grid.get_shelf_reserved_in(cell)
	var flt := sim.grid.get_shelf_filter(cell)

	# Dedicated SKU filter stripe along top edge of shelf
	if flt != "":
		var fcol := sim.get_sku_color(flt)
		draw_rect(Rect2(rect.position + Vector2(5.0, 3.0), Vector2(rect.size.x - 10.0, 3.0)), fcol, true)

	# Bottom slot capacity pips (shows multi-SKU stock, incoming restock reservation, and empty capacity)
	var slots := maxi(1, cap)
	var pad := 5.0
	var gap := 2.0
	var total_w := rect.size.x - pad * 2.0
	var pip_w := (total_w - gap * float(slots - 1)) / float(slots)
	var pip_y := rect.end.y - 7.0
	for i in range(slots):
		var px := rect.position.x + pad + float(i) * (pip_w + gap)
		var pr := Rect2(Vector2(px, pip_y), Vector2(pip_w, 4.0))
		if i < items.size():
			var col := sim.get_sku_color(str(items[i]))
			draw_rect(pr, col, true)
		elif i < items.size() + res_in:
			draw_rect(pr, Color(0.42, 0.86, 1.0, 0.72), true)
		else:
			draw_rect(pr, Color(0.10, 0.14, 0.20, 0.78), true)


func _draw_pick_station_overlay(rect: Rect2, cell: Vector2i, cap: int) -> void:
	if not sim.pick_stations.has(cell):
		return
	var st: Dictionary = sim.pick_stations[cell]
	var jobs: Array = st.get("jobs", [])
	var slots := maxi(1, cap)
	var pad := 4.0
	var gap := 2.0
	var total_w := rect.size.x - pad * 2.0
	var bar_w := (total_w - gap * float(slots - 1)) / float(slots)
	var bar_y := rect.end.y - 9.0

	for i in range(slots):
		var bx := rect.position.x + pad + float(i) * (bar_w + gap)
		var bg_rect := Rect2(Vector2(bx, bar_y), Vector2(bar_w, 5.0))
		draw_rect(bg_rect, Color(0.08, 0.10, 0.16, 0.88), true)
		if i < jobs.size():
			var job: Dictionary = jobs[i]
			var prog := clampf(float(job.get("progress", 0.0)), 0.0, 1.0)
			var is_ready := str(job.get("status", "")) == "packed"
			var col := Color(0.28, 0.96, 0.56) if is_ready else sim.get_sku_color(str(job.get("sku", "elec")))
			draw_rect(Rect2(Vector2(bx, bar_y), Vector2(bar_w * prog, 5.0)), col, true)
			if is_ready:
				draw_rect(bg_rect, Color(0.95, 1.0, 0.85, 0.95), false, 1.0)


func _draw_inbound_overlay(rect: Rect2, cell: Vector2i, font: Font) -> void:
	if not sim.inbound_docks.has(cell):
		return
	var dock: Dictionary = sim.inbound_docks[cell]
	var interval := maxf(0.1, float(dock.get("replenish_interval", 2.8)))
	var timer := clampf(float(dock.get("replenish_timer", 0.0)), 0.0, interval)
	var buf: Array = dock.get("stock", [])
	var cap := sim.get_building_capacity("inbound")
	var ratio := 1.0 if buf.size() >= cap else clampf(1.0 - timer / interval, 0.0, 1.0)

	# Replenish timer progress strip at bottom of dock
	var bar_bg := Rect2(rect.position + Vector2(4.0, rect.size.y - 7.0), Vector2(rect.size.x - 8.0, 4.0))
	draw_rect(bar_bg, Color(0.08, 0.12, 0.18, 0.85), true)
	var fill_col := Color(0.32, 0.94, 0.62) if buf.size() >= cap else Color(0.32, 0.82, 1.0)
	draw_rect(Rect2(bar_bg.position, Vector2(bar_bg.size.x * ratio, bar_bg.size.y)), fill_col, true)

	var q_len: int = dock.get("queue", []).size()
	if q_len > 0:
		var badge := Rect2(rect.position + Vector2(rect.size.x - 24.0, 3.0), Vector2(21.0, 14.0))
		draw_rect(badge, Color(0.10, 0.16, 0.26, 0.92), true)
		draw_rect(badge, Color(0.38, 0.86, 1.0, 0.95), false, 1.0)
		draw_string(font, badge.position + Vector2(2.0, 11.0), "队%d" % q_len, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.88, 0.96, 1.0))


func _draw_outbound_overlay(rect: Rect2, cell: Vector2i, font: Font) -> void:
	if not sim.outbound_docks.has(cell):
		return
	var dock: Dictionary = sim.outbound_docks[cell]
	var busy := int(dock.get("active_agv_id", -1)) != -1
	var prog := clampf(float(dock.get("service_progress", 0.0)), 0.0, 1.0)

	# Dispatch progress bar at bottom of outbound dock
	var bar_bg := Rect2(rect.position + Vector2(4.0, rect.size.y - 7.0), Vector2(rect.size.x - 8.0, 4.0))
	draw_rect(bar_bg, Color(0.10, 0.10, 0.14, 0.85), true)
	if busy:
		draw_rect(Rect2(bar_bg.position, Vector2(bar_bg.size.x * prog, bar_bg.size.y)), Color(1.0, 0.76, 0.24), true)

	var q_len: int = dock.get("queue", []).size()
	if q_len > 0:
		var badge := Rect2(rect.position + Vector2(rect.size.x - 24.0, 3.0), Vector2(21.0, 14.0))
		draw_rect(badge, Color(0.24, 0.14, 0.06, 0.92), true)
		draw_rect(badge, Color(1.0, 0.72, 0.26, 0.95), false, 1.0)
		draw_string(font, badge.position + Vector2(2.0, 11.0), "队%d" % q_len, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(1.0, 0.92, 0.76))


func _draw_charger_overlay(rect: Rect2, cell: Vector2i, font: Font) -> void:
	if not sim.chargers.has(cell):
		return
	var ch: Dictionary = sim.chargers[cell]
	var active_id := int(ch.get("active_agv_id", -1))
	var res_id := int(ch.get("reserved_agv_id", -1))

	var bar_bg := Rect2(rect.position + Vector2(4.0, rect.size.y - 7.0), Vector2(rect.size.x - 8.0, 4.0))
	draw_rect(bar_bg, Color(0.06, 0.12, 0.10, 0.85), true)
	if active_id != -1:
		var agv := sim._find_agv_by_id(active_id)
		var ratio := 0.0
		if not agv.is_empty():
			ratio = clampf(float(agv.get("battery", 0.0)) / maxf(1.0, float(agv.get("battery_max", 100.0))), 0.0, 1.0)
		draw_rect(Rect2(bar_bg.position, Vector2(bar_bg.size.x * ratio, bar_bg.size.y)), Color(0.24, 0.96, 0.62), true)
		var badge := Rect2(rect.position + Vector2(rect.size.x - 18.0, 3.0), Vector2(15.0, 14.0))
		draw_rect(badge, Color(0.06, 0.24, 0.16, 0.92), true)
		draw_rect(badge, Color(0.30, 0.96, 0.64, 0.95), false, 1.0)
		draw_string(font, badge.position + Vector2(2.0, 11.0), "充", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.84, 1.0, 0.90))
	elif res_id != -1:
		var badge := Rect2(rect.position + Vector2(rect.size.x - 18.0, 3.0), Vector2(15.0, 14.0))
		draw_rect(badge, Color(0.08, 0.18, 0.24, 0.90), true)
		draw_rect(badge, Color(0.38, 0.86, 1.0, 0.92), false, 1.0)
		draw_string(font, badge.position + Vector2(2.0, 11.0), "约", HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.84, 0.96, 1.0))


func _get_tool_preview_texture(tool_key: String) -> Texture2D:
	match tool_key:
		"shelf":
			return _tex_shelf_base
		"pick_station":
			return _tex_pick_station
		"charger":
			return _tex_charger_coil
		_:
			return null
