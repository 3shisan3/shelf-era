extends Node2D

const MAX_AGV_INSTANCES_PER_TYPE := 128
const MAX_CARGO_INSTANCES := 4096

var sim: WarehouseSimulation
var hover_cell: Vector2i = Vector2i(-1, -1)
var selected_tool: String = "shelf" # "", "shelf", "pick_station", "charger", "conveyor", "sorter"
var build_dir: int = 0 # 0=E, 1=S, 2=W, 3=N
var show_heatmap: bool = false
var ui_font: Font = null

var _agv_mm_nodes: Dictionary = {} # sprite_key -> MultiMeshInstance2D
var _agv_mms: Dictionary = {}      # sprite_key -> MultiMesh
var _cargo_mm_node: MultiMeshInstance2D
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
var _tex_pad_conveyor: Texture2D
var _tex_pad_sorter: Texture2D
var _tex_dock_inbound: Texture2D
var _tex_dock_outbound: Texture2D
var _tex_pick_station: Texture2D
var _tex_charger_coil: Texture2D
var _tex_conveyor_track: Texture2D
var _tex_sorter_hub: Texture2D
var _tex_arrow_in: Texture2D
var _tex_arrow_out: Texture2D
var _tex_arrow_green: Texture2D
var _tex_agv_standard: Texture2D
var _tex_agv_fast: Texture2D
var _tex_agv_heavy: Texture2D
var _tex_agv_shuttle: Texture2D
var _tex_agv_picker: Texture2D
var _tex_agv_restocker: Texture2D
var _tex_crate: Texture2D
var _tex_floor_locked: Texture2D
var _tex_hazard_block: Texture2D
var _tex_ico_locked: Texture2D
var _tex_ico_wrench: Texture2D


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
	_tex_pad_conveyor = _load_tex("res://assets/sprites/pad_conveyor.png")
	_tex_pad_sorter = _load_tex("res://assets/sprites/pad_sorter.png")
	_tex_dock_inbound = _load_tex("res://assets/sprites/dock_inbound.png")
	_tex_dock_outbound = _load_tex("res://assets/sprites/dock_outbound.png")
	_tex_pick_station = _load_tex("res://assets/sprites/pick_station.png")
	_tex_charger_coil = _load_tex("res://assets/sprites/charger_coil.png")
	_tex_conveyor_track = _load_tex("res://assets/sprites/conveyor_track.png")
	_tex_sorter_hub = _load_tex("res://assets/sprites/sorter_hub.png")
	_tex_arrow_in = _load_tex("res://assets/ui/arrow_blue_e.png")
	_tex_arrow_out = _load_tex("res://assets/ui/arrow_yellow_e.png")
	_tex_arrow_green = _load_tex("res://assets/ui/arrow_green_e.png")
	_tex_agv_standard = _load_tex("res://assets/sprites/agv_standard.png")
	_tex_agv_fast = _load_tex("res://assets/sprites/agv_fast.png")
	_tex_agv_heavy = _load_tex("res://assets/sprites/agv_heavy.png")
	_tex_agv_shuttle = _load_tex("res://assets/sprites/agv_shuttle.png")
	_tex_agv_picker = _load_tex("res://assets/sprites/agv_picker.png")
	_tex_agv_restocker = _load_tex("res://assets/sprites/agv_restocker.png")
	_tex_crate = _load_tex("res://assets/sprites/crate_neutral.png")
	_tex_floor_locked = _load_tex("res://assets/sprites/floor_locked.png")
	_tex_hazard_block = _load_tex("res://assets/sprites/hazard_block.png")
	_tex_ico_locked = _load_tex("res://assets/ui/ico_locked.png")
	_tex_ico_wrench = _load_tex("res://assets/ui/ico_wrench.png")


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

	# M3-4: One MultiMeshInstance2D per robot type (6 draw calls total, distinct real sprites!)
	var agv_textures := {
		"standard": _tex_agv_standard,
		"fast": _tex_agv_fast,
		"heavy": _tex_agv_heavy,
		"shuttle": _tex_agv_shuttle,
		"picker": _tex_agv_picker,
		"restocker": _tex_agv_restocker,
	}
	for skey in agv_textures.keys():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_2D
		mm.use_colors = true
		mm.mesh = quad_2d
		mm.instance_count = MAX_AGV_INSTANCES_PER_TYPE
		mm.visible_instance_count = 0

		var node := MultiMeshInstance2D.new()
		node.name = "AgvMultiMesh_" + str(skey)
		node.multimesh = mm
		node.texture = agv_textures[skey]
		node.z_index = 2
		add_child(node)

		_agv_mms[skey] = mm
		_agv_mm_nodes[skey] = node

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
	var agv_counts: Dictionary = {"standard": 0, "fast": 0, "heavy": 0, "shuttle": 0, "picker": 0, "restocker": 0}
	var cargo_idx := 0

	# 1. AGV Robots (6 distinct MultiMeshInstance2D layers by robot type)
	for agv in sim.agvs:
		var skey := str(agv.get("sprite_key", agv.get("type", "standard")))
		if not _agv_mms.has(skey):
			skey = "standard"
		var mm: MultiMesh = _agv_mms[skey]
		var idx := int(agv_counts.get(skey, 0))
		if idx >= mm.instance_count:
			continue

		var pos: Vector2 = agv["world_pos"]
		var facing_x := float(agv.get("facing_x", 1.0))
		if absf(facing_x) < 0.5:
			facing_x = 1.0
		var state := str(agv["state"])
		var bat := float(agv.get("battery", 100.0))
		var is_yielding := bool(agv.get("yielding", false))
		var scale_f := float(agv.get("scale", 0.88))

		# Preserve real Kenney vehicle colors (orange standard, blue fast, green heavy),
		# modulating gently for status cues
		var tint := Color.WHITE
		if bat <= 0.01 and state != "charging":
			tint = Color(1.0, 0.52, 0.52)
		elif state == "charging":
			tint = Color(0.76, 1.0, 0.86)
		elif is_yielding:
			tint = Color(1.0, 0.94, 0.68)
		elif state == "idle":
			tint = Color(0.86, 0.89, 0.94)

		var sz := cs * scale_f
		var xform := Transform2D(0.0, Vector2(sz * facing_x, sz), 0.0, pos)
		mm.set_instance_transform_2d(idx, xform)
		mm.set_instance_color(idx, tint)
		agv_counts[skey] = idx + 1

		# Carried cargo crate(s) perched on top of AGV bed (supports Heavy multi-slot cargo!)
		var cargo_arr: Array = agv.get("cargo", [])
		if cargo_arr.is_empty() and str(agv["carrying_sku"]) != "":
			cargo_arr = [{"sku": str(agv["carrying_sku"]), "packed": bool(agv.get("carrying_packed", false))}]
		var cn := cargo_arr.size()
		for ci in range(cn):
			if cargo_idx >= _cargo_mm.instance_count:
				break
			var entry: Dictionary = cargo_arr[ci]
			var c_sku := str(entry.get("sku", ""))
			var c_packed := bool(entry.get("packed", false))
			var crate_f := 0.28 if cn > 1 else (0.42 if c_packed else 0.36)
			var cargo_size := Vector2(cs * crate_f, cs * crate_f)
			var col := sim.get_sku_color(c_sku).lightened(0.32 if c_packed else 0.18)
			var offset := Vector2(-facing_x * cs * 0.08, -cs * 0.16)
			if cn == 2:
				offset = Vector2((float(ci) - 0.5) * cs * 0.28, -cs * 0.18)
			elif cn >= 3:
				offset = Vector2((float(ci) - 1.0) * cs * 0.25, -cs * 0.18)
			var crate_pos := pos + offset
			_cargo_mm.set_instance_transform_2d(cargo_idx, Transform2D(0.0, cargo_size, 0.0, crate_pos))
			_cargo_mm.set_instance_color(cargo_idx, col)
			cargo_idx += 1

	for skey in _agv_mms.keys():
		var mm: MultiMesh = _agv_mms[skey]
		mm.visible_instance_count = int(agv_counts.get(skey, 0))

	# 2. M2-1: In-transit Conveyor & Auto-Sorter cargo items (batched in CargoMultiMesh)
	for item in sim.conveyor_items:
		if cargo_idx >= _cargo_mm.instance_count:
			break
		var wpos: Vector2 = item["world_pos"]
		var packed := bool(item.get("packed", false))
		var at_end := bool(item.get("at_endpoint", false))
		var sku := str(item.get("sku", "elec"))
		var sz_f := 0.37 if packed else 0.31
		var col := sim.get_sku_color(sku).lightened(0.36 if packed else 0.20)
		if at_end:
			col = col.lightened(0.12)
		_cargo_mm.set_instance_transform_2d(cargo_idx, Transform2D(0.0, Vector2(cs * sz_f, cs * sz_f), 0.0, wpos))
		_cargo_mm.set_instance_color(cargo_idx, col)
		cargo_idx += 1

	# 3. Shelf multi-SKU cargo crates rendered in CargoMultiMesh (supports upgraded 4..10 slot shelves!)
	var slot_offsets_4: Array[Vector2] = [
		Vector2(-0.21, -0.23),
		Vector2(0.21, -0.23),
		Vector2(-0.21, 0.14),
		Vector2(0.21, 0.14),
	]
	var slot_offsets_8: Array[Vector2] = [
		Vector2(-0.30, -0.24), Vector2(-0.10, -0.24), Vector2(0.10, -0.24), Vector2(0.30, -0.24),
		Vector2(-0.30, 0.12), Vector2(-0.10, 0.12), Vector2(0.10, 0.12), Vector2(0.30, 0.12),
	]
	var crate_size_4 := Vector2(cs * 0.33, cs * 0.33)
	var crate_size_8 := Vector2(cs * 0.22, cs * 0.22)
	for shelf_cell_var in sim.grid.shelf_stock.keys():
		var shelf_cell: Vector2i = shelf_cell_var
		var items: Array = sim.grid.shelf_stock[shelf_cell]
		var center := sim.grid.cell_to_world(shelf_cell)
		var dense := items.size() > 4
		var offsets := slot_offsets_8 if dense else slot_offsets_4
		var csize := crate_size_8 if dense else crate_size_4
		for k in range(mini(items.size(), offsets.size())):
			if cargo_idx >= _cargo_mm.instance_count:
				break
			var crate_pos := center + offsets[k] * cs
			var col := sim.get_sku_color(str(items[k])).lightened(0.22)
			_cargo_mm.set_instance_transform_2d(cargo_idx, Transform2D(0.0, csize, 0.0, crate_pos))
			_cargo_mm.set_instance_color(cargo_idx, col)
			cargo_idx += 1

	# 4. Inbound dock buffer crates rendered in CargoMultiMesh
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

	# 5. Pick station active/packed parcels rendered in CargoMultiMesh (up to 5 slots when upgraded)
	var pick_offsets: Array[Vector2] = [
		Vector2(-0.28, -0.24),
		Vector2(-0.14, -0.24),
		Vector2(0.0, -0.24),
		Vector2(0.14, -0.24),
		Vector2(0.28, -0.24),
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


func _draw_rotated_texture(tex: Texture2D, center: Vector2, size: Vector2, angle: float, tint: Color = Color.WHITE) -> void:
	if tex == null:
		return
	draw_set_transform(center, angle, Vector2.ONE)
	draw_texture_rect(tex, Rect2(-size * 0.5, size), false, tint)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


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
			var center := rect.get_center()
			var tile := g.get_tile(cell)

			# Base floor texture
			if tile == WarehouseGrid.TileType.LOCKED:
				if sim != null and sim.static_obstacle_set.has(cell):
					if _tex_wall != null:
						draw_texture_rect(_tex_wall, rect, false, Color(0.62, 0.66, 0.72, 1.0))
						draw_rect(rect.grow(-cs * 0.16), Color(0.18, 0.22, 0.28, 0.42), true)
					else:
						draw_rect(rect, Color(0.30, 0.34, 0.40), true)
					continue
				if _tex_floor_locked != null:
					draw_texture_rect(_tex_floor_locked, rect, false, Color(0.26, 0.31, 0.38, 1.0))
				else:
					draw_rect(rect, Color(0.10, 0.13, 0.18), true)
				draw_rect(rect, Color(0.05, 0.07, 0.11, 0.45), true)
				continue
			elif x < 2 and _tex_aisle != null:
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
				WarehouseGrid.TileType.CONVEYOR:
					_draw_conveyor_tile(rect, center, cell)
				WarehouseGrid.TileType.SORTER:
					_draw_sorter_tile(rect, center, cell, font)

	# Subtle technical grid overlay (debug/navigation aid)
	var grid_col := Color(0.16, 0.22, 0.28, 0.32)
	for x in range(g.width + 1):
		var px := float(x) * cs
		draw_line(Vector2(px, 0.0), Vector2(px, world_size.y), grid_col, 1.0)
	for y in range(g.height + 1):
		var py := float(y) * cs
		draw_line(Vector2(0.0, py), Vector2(world_size.x, py), grid_col, 1.0)

	# M2-4: Locked Warehouse Expansion Zone banners & frames
	for z in sim.expansion_zones:
		if bool(z.get("unlocked", false)):
			continue
		var zr: Rect2i = z["rect"]
		var zrect := Rect2(Vector2(float(zr.position.x) * cs, float(zr.position.y) * cs), Vector2(float(zr.size.x) * cs, float(zr.size.y) * cs))
		var can_buy_z := sim.gold >= int(z.get("cost", 180))
		var zborder := Color(0.98, 0.80, 0.26, 0.92) if can_buy_z else Color(0.42, 0.52, 0.64, 0.78)
		draw_rect(zrect.grow(-2.0), zborder, false, 2.5)
		var pill_w := minf(zrect.size.x - 24.0, 260.0)
		var pill_h := 34.0
		var pill_rect := Rect2(zrect.get_center() - Vector2(pill_w * 0.5, pill_h * 0.5), Vector2(pill_w, pill_h))
		draw_rect(pill_rect, Color(0.07, 0.10, 0.16, 0.90), true)
		draw_rect(pill_rect, zborder, false, 1.5)
		if _tex_ico_locked != null:
			draw_texture_rect(_tex_ico_locked, Rect2(pill_rect.position + Vector2(8.0, 7.0), Vector2(20.0, 20.0)), false, zborder)
		var zlbl := "%s · %dG" % [str(z.get("name", "扩建区")), int(z.get("cost", 180))]
		draw_string(font, pill_rect.position + Vector2(34.0, 22.0), zlbl, HORIZONTAL_ALIGNMENT_LEFT, pill_w - 40.0, 13, Color(0.96, 0.94, 0.82) if can_buy_z else Color(0.76, 0.84, 0.92))

	# M2-6: Active Temporary Maintenance No-Go Zone overlay
	if sim.maintenance_cells.size() > 0:
		var min_x := 999
		var min_y := 999
		var max_x := -1
		var max_y := -1
		for mc in sim.maintenance_cells:
			min_x = mini(min_x, mc.x)
			min_y = mini(min_y, mc.y)
			max_x = maxi(max_x, mc.x)
			max_y = maxi(max_y, mc.y)
			var mrect := Rect2(Vector2(float(mc.x) * cs, float(mc.y) * cs), Vector2(cs, cs))
			if _tex_hazard_block != null:
				draw_texture_rect(_tex_hazard_block, mrect.grow(-4.0), false, Color(0.98, 0.72, 0.22, 0.85))
			draw_rect(mrect.grow(-2.0), Color(0.98, 0.62, 0.14, 0.34), true)
			draw_rect(mrect.grow(-2.0), Color(1.0, 0.78, 0.20, 0.95), false, 2.0)
		var z_box := Rect2(Vector2(float(min_x) * cs, float(min_y) * cs), Vector2(float(max_x - min_x + 1) * cs, float(max_y - min_y + 1) * cs))
		var m_pill := Rect2(z_box.get_center() - Vector2(44.0, 13.0), Vector2(88.0, 26.0))
		draw_rect(m_pill, Color(0.18, 0.10, 0.04, 0.94), true)
		draw_rect(m_pill, Color(1.0, 0.76, 0.22, 0.96), false, 1.5)
		if _tex_ico_wrench != null:
			draw_texture_rect(_tex_ico_wrench, Rect2(m_pill.position + Vector2(5.0, 4.0), Vector2(16.0, 16.0)), false, Color(1.0, 0.84, 0.32))
		draw_string(font, m_pill.position + Vector2(24.0, 17.0), "检修禁行", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1.0, 0.90, 0.56))

	# M1-7: Optional Corridor Traffic Heatmap Overlay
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

	# Active AGV A* path navigation trails, yielding rings, & battery bars
	for agv in sim.agvs:
		var pos := Vector2(agv["world_pos"])
		var st := str(agv["state"])
		var bat := float(agv.get("battery", 100.0))
		var bmax := maxf(1.0, float(agv.get("battery_max", 100.0)))
		var bat_ratio := clampf(bat / bmax, 0.0, 1.0)
		var low_bat_th := sim.get_low_battery_threshold(str(agv.get("type", "standard")))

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

		# Multi-slot cargo badge for Heavy pallet carrier
		var cargo_n := (agv.get("cargo", []) as Array).size()
		if cargo_n > 1:
			var cbadge := Rect2(pos + Vector2(cs * 0.16, -cs * 0.46), Vector2(20.0, 13.0))
			draw_rect(cbadge, Color(0.06, 0.22, 0.12, 0.92), true)
			draw_rect(cbadge, Color(0.34, 0.96, 0.56, 0.95), false, 1.0)
			draw_string(font, cbadge.position + Vector2(2.0, 10.5), "×%d" % cargo_n, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.86, 1.0, 0.90))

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

	# Hover build ghost preview (supports directional conveyor/sorter preview!)
	if g.in_bounds(hover_cell):
		var hrect := Rect2(Vector2(float(hover_cell.x) * cs, float(hover_cell.y) * cs), Vector2(cs, cs))
		var hcenter := hrect.get_center()
		if selected_tool != "":
			var check := sim.can_build(hover_cell, selected_tool)
			var ok := bool(check["ok"])
			var ghost_tex := _get_tool_preview_texture(selected_tool)
			var gtint := Color(0.55, 1.0, 0.72, 0.62) if ok else Color(1.0, 0.42, 0.42, 0.52)
			if ghost_tex != null:
				if selected_tool == "conveyor":
					var rot := WarehouseGrid.dir_to_angle(build_dir) + PI * 0.5
					_draw_rotated_texture(ghost_tex, hcenter, Vector2(cs - 6.0, cs - 6.0), rot, gtint)
				else:
					draw_texture_rect(ghost_tex, hrect.grow(-3.0), false, gtint)
			if (selected_tool == "conveyor" or selected_tool == "sorter") and _tex_arrow_in != null:
				var a_ang := WarehouseGrid.dir_to_angle(build_dir)
				_draw_rotated_texture(_tex_arrow_in, hcenter, Vector2(cs * 0.36, cs * 0.36), a_ang, Color(1.0, 1.0, 1.0, 0.95))
			var fill := Color(0.20, 0.85, 0.50, 0.22) if ok else Color(0.95, 0.25, 0.28, 0.24)
			var border := Color(0.30, 0.96, 0.60, 0.95) if ok else Color(0.98, 0.35, 0.38, 0.95)
			draw_rect(hrect.grow(-2.0), fill, true)
			draw_rect(hrect.grow(-2.0), border, false, 2.5)
		else:
			draw_rect(hrect.grow(-2.0), Color(0.85, 0.94, 1.0, 0.75), false, 2.2)

	# Floating economy feedback texts
	for ft in sim.float_texts:
		var col: Color = ft["color"]
		var alpha := clampf(float(ft["life"]) / float(ft["max_life"]), 0.0, 1.0)
		var shadow := Color(0.04, 0.06, 0.09, alpha * 0.85)
		col.a = alpha
		var p := Vector2(ft["pos"])
		draw_string(font, p + Vector2(1.0, 1.0), str(ft["text"]), HORIZONTAL_ALIGNMENT_CENTER, -1, 14, shadow)
		draw_string(font, p, str(ft["text"]), HORIZONTAL_ALIGNMENT_CENTER, -1, 14, col)


func _draw_conveyor_tile(rect: Rect2, center: Vector2, cell: Vector2i) -> void:
	var cs := sim.grid.cell_size
	var d := sim.grid.get_tile_dir(cell)
	var dir_vec := Vector2(WarehouseGrid.dir_to_vec(d))
	var ang := WarehouseGrid.dir_to_angle(d)
	if _tex_pad_conveyor != null:
		draw_texture_rect(_tex_pad_conveyor, rect.grow(-2.0), false, Color(0.76, 0.88, 0.98, 0.95))
	if _tex_conveyor_track != null:
		# scifiStructure_07 rails run vertically (N-S), so add PI/2 to align with East=0
		_draw_rotated_texture(_tex_conveyor_track, center, Vector2(cs - 6.0, cs - 6.0), ang + PI * 0.5, Color(0.78, 0.92, 1.0, 0.96))

	# Animated directional chevron arrows gliding along the belt
	if _tex_arrow_in != null:
		var phase := sim.conveyor_phase
		for k in range(2):
			var t := fmod(phase + float(k) * 0.5, 1.0)
			var offset := dir_vec * ((t - 0.5) * cs * 0.62)
			var alpha := clampf(sin(t * PI) * 1.15, 0.35, 0.95)
			_draw_rotated_texture(_tex_arrow_in, center + offset, Vector2(cs * 0.24, cs * 0.24), ang, Color(0.70, 0.95, 1.0, alpha))


func _draw_sorter_tile(rect: Rect2, center: Vector2, cell: Vector2i, font: Font) -> void:
	var cs := sim.grid.cell_size
	var d := sim.grid.get_tile_dir(cell)
	var ang := WarehouseGrid.dir_to_angle(d)
	var sdata: Dictionary = sim.sorters.get(cell, {})
	var mode := str(sdata.get("mode", "auto"))

	if _tex_pad_sorter != null:
		draw_texture_rect(_tex_pad_sorter, rect.grow(-2.0), false, Color(0.88, 0.76, 1.0, 0.96))
	if _tex_sorter_hub != null:
		draw_texture_rect(_tex_sorter_hub, rect.grow(-5.0), false, Color(0.84, 0.78, 1.0, 1.0))

	# Primary forward direction arrow
	if _tex_arrow_out != null:
		var fwd_off := Vector2(WarehouseGrid.dir_to_vec(d)) * (cs * 0.22)
		_draw_rotated_texture(_tex_arrow_out, center + fwd_off, Vector2(cs * 0.26, cs * 0.26), ang, Color.WHITE)

	# Connected side branch arrows (visualizes multi-way sorting outputs!)
	if _tex_arrow_green != null:
		for sd in [(d + 3) & 3, (d + 1) & 3]:
			var nxt := cell + WarehouseGrid.dir_to_vec(sd)
			if not sim.grid.in_bounds(nxt):
				continue
			var nt := sim.grid.get_tile(nxt)
			if sim.grid.is_conveyor_tile(nt) or nt == WarehouseGrid.TileType.OUTBOUND or nt == WarehouseGrid.TileType.PICK_STATION or nt == WarehouseGrid.TileType.SHELF:
				var s_off := Vector2(WarehouseGrid.dir_to_vec(sd)) * (cs * 0.28)
				var s_ang := WarehouseGrid.dir_to_angle(sd)
				_draw_rotated_texture(_tex_arrow_green, center + s_off, Vector2(cs * 0.22, cs * 0.22), s_ang, Color.WHITE)

	# Top mode indicator badge ("智" for auto routing, or SKU color + initial)
	var badge_rect := Rect2(rect.position + Vector2(3.0, 3.0), Vector2(18.0, 14.0))
	var bcol := Color(0.68, 0.42, 0.98) if mode == "auto" else sim.get_sku_color(mode)
	draw_rect(badge_rect, Color(0.10, 0.08, 0.18, 0.92), true)
	draw_rect(badge_rect, bcol, false, 1.2)
	var lbl := "智" if mode == "auto" else sim.get_sku_label(mode).substr(0, 1)
	draw_string(font, badge_rect.position + Vector2(3.0, 11.0), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, bcol.lightened(0.35))


func _draw_shelf_overlay(rect: Rect2, cell: Vector2i, cap: int) -> void:
	var items: Array = sim.grid.shelf_stock.get(cell, [])
	var res_in := sim.grid.get_shelf_reserved_in(cell)
	var flt := sim.grid.get_shelf_filter(cell)

	if flt != "":
		var fcol := sim.get_sku_color(flt)
		draw_rect(Rect2(rect.position + Vector2(5.0, 3.0), Vector2(rect.size.x - 10.0, 3.0)), fcol, true)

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
		"conveyor":
			return _tex_conveyor_track
		"sorter":
			return _tex_sorter_hub
		_:
			return null
