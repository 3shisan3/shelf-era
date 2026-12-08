class_name WarehouseSimulation
extends RefCounted

const CONFIG_PATH := "res://data/config.json"

var config: Dictionary = {}
var config_warnings: Array[String] = []
var grid: WarehouseGrid = WarehouseGrid.new()

var gold: int = 320
var completed_orders: int = 0
var timeouts: int = 0
var max_timeouts: int = 5
var total_earned: int = 0

var game_over: bool = false
var game_over_reason: String = ""
var paused: bool = false
var sim_speed: float = 1.0
var elapsed_time: float = 0.0

var agvs: Array[Dictionary] = []
var orders: Array[Dictionary] = []
var float_texts: Array[Dictionary] = []
var events: Array[String] = []

var _next_agv_id: int = 1
var _next_order_id: int = 1
var _order_spawn_timer: float = 0.0
var _sku_list: Array[Dictionary] = []
var _sku_colors: Dictionary = {}
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _make_empty_path() -> Array[Vector2i]:
	var p: Array[Vector2i] = []
	return p


func _init() -> void:
	_rng.seed = 20261208
	load_config()
	reset()


func load_config(path: String = CONFIG_PATH, map_override_path: String = "") -> void:
	var bundle := ConfigLoader.load_bundle(path, map_override_path)
	config = bundle["config"]
	config_warnings = bundle["warnings"]
	for w in config_warnings:
		push_warning("ConfigLoader: %s" % w)

	_sku_list.clear()
	_sku_colors.clear()
	var orders_cfg: Dictionary = config.get("orders", {})
	var skus: Array = orders_cfg.get("skus", [])
	for item in skus:
		if typeof(item) == TYPE_DICTIONARY:
			var sku_id: String = str(item.get("id", "elec"))
			var col_str: String = str(item.get("color", "#38bdf8"))
			_sku_list.append(item)
			_sku_colors[sku_id] = Color.from_string(col_str, Color.SKY_BLUE)
	if _sku_list.is_empty():
		_sku_list.append({"id": "elec", "label": "ELEC", "color": "#38bdf8"})
		_sku_colors["elec"] = Color.SKY_BLUE


func reset() -> void:
	var grid_cfg: Dictionary = config.get("grid", {})
	var w := int(grid_cfg.get("width", 20))
	var h := int(grid_cfg.get("height", 12))
	var cs := float(grid_cfg.get("cell_size", 52.0))
	grid.setup(w, h, cs)

	var econ_cfg: Dictionary = config.get("economy", {})
	gold = int(econ_cfg.get("starting_gold", 320))
	max_timeouts = int(econ_cfg.get("max_timeouts", 5))
	completed_orders = 0
	timeouts = 0
	total_earned = 0

	game_over = false
	game_over_reason = ""
	paused = false
	sim_speed = 1.0
	elapsed_time = 0.0

	agvs.clear()
	orders.clear()
	float_texts.clear()
	events.clear()
	_next_agv_id = 1
	_next_order_id = 1
	_rng.seed = 20261208

	_apply_initial_layout()

	var orders_cfg: Dictionary = config.get("orders", {})
	_order_spawn_timer = float(orders_cfg.get("spawn_interval", 4.2))
	var initial_count := int(orders_cfg.get("initial_count", 3))
	for _i in range(initial_count):
		_spawn_order()

	_dispatch_tasks()


func _apply_initial_layout() -> void:
	var layout: Dictionary = config.get("initial_layout", {})
	for pt in layout.get("inbound", []):
		grid.set_tile(Vector2i(int(pt[0]), int(pt[1])), WarehouseGrid.TileType.INBOUND)
	for pt in layout.get("outbound", []):
		grid.set_tile(Vector2i(int(pt[0]), int(pt[1])), WarehouseGrid.TileType.OUTBOUND)

	var shelf_cap := get_building_capacity("shelf")
	var shelf_idx := 0
	for pt in layout.get("shelves", []):
		var cell := Vector2i(int(pt[0]), int(pt[1]))
		grid.set_tile(cell, WarehouseGrid.TileType.SHELF)
		# Pre-stock 2 SKUs on starter shelves so warehouse immediately looks alive
		for k in range(2):
			var sku_dict: Dictionary = _sku_list[(shelf_idx + k) % _sku_list.size()]
			grid.add_shelf_item(cell, str(sku_dict.get("id", "elec")), shelf_cap)
		shelf_idx += 1

	for pt in layout.get("pick_stations", []):
		grid.set_tile(Vector2i(int(pt[0]), int(pt[1])), WarehouseGrid.TileType.PICK_STATION)
	for pt in layout.get("chargers", []):
		grid.set_tile(Vector2i(int(pt[0]), int(pt[1])), WarehouseGrid.TileType.CHARGER)

	for pt in layout.get("starter_agvs", []):
		_spawn_agv_at(Vector2i(int(pt[0]), int(pt[1])))


func _spawn_agv_at(cell: Vector2i) -> Dictionary:
	var agv := {
		"id": _next_agv_id,
		"grid_pos": cell,
		"world_pos": grid.cell_to_world(cell),
		"heading": 0.0,
		"facing_x": 1.0,
		"state": "idle",
		"path": _make_empty_path(),
		"path_index": 0,
		"order_id": -1,
		"carrying_sku": "",
		"pickup_shelf": Vector2i(-1, -1),
		"target_cell": cell,
		"timer": 0.0,
		"is_restock": false,
		"restock_sku": "",
	}
	_next_agv_id += 1
	agvs.append(agv)
	return agv


func get_building_cfg(building_key: String) -> Dictionary:
	var buildings: Dictionary = config.get("buildings", {})
	return buildings.get(building_key, {})


func get_building_cost(building_key: String) -> int:
	return int(get_building_cfg(building_key).get("cost", 0))


func get_building_capacity(building_key: String) -> int:
	return int(get_building_cfg(building_key).get("capacity", 4))


func get_agv_cost() -> int:
	var agv_cfg: Dictionary = config.get("agv", {})
	return int(agv_cfg.get("cost", 100))


func get_agv_max_count() -> int:
	var agv_cfg: Dictionary = config.get("agv", {})
	return int(agv_cfg.get("max_count", 24))


func get_reputation_pct() -> int:
	if max_timeouts <= 0:
		return 100
	var left := maxi(0, max_timeouts - timeouts)
	return int(round(float(left) / float(max_timeouts) * 100.0))


func set_speed(mult: float) -> void:
	sim_speed = clampf(mult, 0.5, 4.0)


func drain_events() -> Array[String]:
	var copy: Array[String] = []
	for ev in events:
		copy.append(ev)
	events.clear()
	return copy


func get_demolish_refund(cell: Vector2i) -> int:
	var tile_id := grid.get_tile(cell)
	var bkey := _tile_id_to_building_key(tile_id)
	if bkey == "":
		return 0
	var cost := get_building_cost(bkey)
	var econ_cfg: Dictionary = config.get("economy", {})
	var ratio := float(econ_cfg.get("demolish_refund_ratio", 0.5))
	return int(round(float(cost) * ratio))


func get_cell_summary(cell: Vector2i) -> Dictionary:
	if not grid.in_bounds(cell):
		return {"valid": false}
	var tile_id := grid.get_tile(cell)
	var title := "Floor"
	var detail := "Open aisle tile"
	var demolishable := false
	var refund := 0
	match tile_id:
		WarehouseGrid.TileType.SHELF:
			title = "Storage Shelf"
			var cap := get_building_capacity("shelf")
			var items: Array = grid.shelf_stock.get(cell, [])
			var sku_names: Array[String] = []
			for s in items:
				sku_names.append(get_sku_label(str(s)))
			var list_txt := ", ".join(sku_names) if sku_names.size() > 0 else "Empty"
			detail = "Stock %d/%d (%s)" % [items.size(), cap, list_txt]
			demolishable = true
			refund = get_demolish_refund(cell)
		WarehouseGrid.TileType.PICK_STATION:
			title = "Pick Station"
			detail = "+%dG bonus & faster handling" % int(config.get("economy", {}).get("pick_station_bonus", 8))
			demolishable = true
			refund = get_demolish_refund(cell)
		WarehouseGrid.TileType.CHARGER:
			title = "Charging Pad"
			detail = "AGV service & power bay"
			demolishable = true
			refund = get_demolish_refund(cell)
		WarehouseGrid.TileType.INBOUND:
			title = "Inbound Dock"
			detail = "Fixed supply dock"
		WarehouseGrid.TileType.OUTBOUND:
			title = "Outbound Dock"
			detail = "Fixed order dispatch dock"
	return {
		"valid": true,
		"tile_id": tile_id,
		"title": title,
		"detail": detail,
		"demolishable": demolishable,
		"refund": refund,
	}


func get_sku_color(sku_id: String) -> Color:
	return _sku_colors.get(sku_id, Color.SKY_BLUE)


func get_sku_label(sku_id: String) -> String:
	for item in _sku_list:
		if str(item.get("id", "")) == sku_id:
			return str(item.get("label", sku_id.to_upper()))
	return sku_id.to_upper()


func is_cell_occupied_by_agv(cell: Vector2i) -> bool:
	for agv in agvs:
		var gp: Vector2i = agv["grid_pos"]
		if gp == cell:
			return true
		var wp_cell := grid.world_to_cell(agv["world_pos"])
		if wp_cell == cell:
			return true
	return false


func can_build(cell: Vector2i, building_key: String) -> Dictionary:
	if game_over:
		return {"ok": false, "reason": "Game over"}
	if not grid.in_bounds(cell):
		return {"ok": false, "reason": "Out of bounds"}
	var bcfg := get_building_cfg(building_key)
	if bcfg.is_empty():
		return {"ok": false, "reason": "Unknown building"}
	if grid.get_tile(cell) != WarehouseGrid.TileType.FLOOR:
		return {"ok": false, "reason": "Tile occupied"}
	var tile_id := int(bcfg.get("tile_id", WarehouseGrid.TileType.SHELF))
	if not grid.is_walkable_tile(tile_id):
		if is_cell_occupied_by_agv(cell):
			return {"ok": false, "reason": "AGV in cell"}
		if grid.would_block_docks(cell):
			return {"ok": false, "reason": "Would block docks"}
	var cost := int(bcfg.get("cost", 0))
	if gold < cost:
		return {"ok": false, "reason": "Need %dG" % cost}
	return {"ok": true, "reason": ""}


func try_build(cell: Vector2i, building_key: String) -> Dictionary:
	var check := can_build(cell, building_key)
	if not check["ok"]:
		return check
	var bcfg := get_building_cfg(building_key)
	var cost := int(bcfg.get("cost", 0))
	var tile_id := int(bcfg.get("tile_id", WarehouseGrid.TileType.SHELF))
	gold -= cost
	grid.set_tile(cell, tile_id)
	if tile_id == WarehouseGrid.TileType.SHELF and _sku_list.size() > 0:
		var sku_dict: Dictionary = _sku_list[_rng.randi_range(0, _sku_list.size() - 1)]
		grid.add_shelf_item(cell, str(sku_dict.get("id", "elec")), get_building_capacity("shelf"))
	_add_float_text(grid.cell_to_world(cell), "-%dG" % cost, Color(0.98, 0.75, 0.25))
	_repath_affected_agvs()
	return {"ok": true, "reason": ""}


func try_demolish(cell: Vector2i) -> Dictionary:
	if game_over:
		return {"ok": false, "reason": "Game over", "refund": 0}
	if not grid.in_bounds(cell):
		return {"ok": false, "reason": "Out of bounds", "refund": 0}
	var tile_id := grid.get_tile(cell)
	if tile_id == WarehouseGrid.TileType.FLOOR:
		return {"ok": false, "reason": "Nothing to demolish", "refund": 0}
	if tile_id == WarehouseGrid.TileType.INBOUND or tile_id == WarehouseGrid.TileType.OUTBOUND:
		return {"ok": false, "reason": "Dock is fixed", "refund": 0}

	var bkey := _tile_id_to_building_key(tile_id)
	var cost := get_building_cost(bkey)
	var econ_cfg: Dictionary = config.get("economy", {})
	var ratio := float(econ_cfg.get("demolish_refund_ratio", 0.5))
	var refund := int(round(float(cost) * ratio))
	grid.set_tile(cell, WarehouseGrid.TileType.FLOOR)
	gold += refund
	_add_float_text(grid.cell_to_world(cell), "+%dG" % refund, Color(0.45, 0.92, 0.6))
	return {"ok": true, "reason": "", "refund": refund}


func try_buy_agv() -> Dictionary:
	if game_over:
		return {"ok": false, "reason": "Game over"}
	var agv_cfg: Dictionary = config.get("agv", {})
	var max_count := int(agv_cfg.get("max_count", 24))
	if agvs.size() >= max_count:
		return {"ok": false, "reason": "Max AGVs reached"}
	var cost := get_agv_cost()
	if gold < cost:
		return {"ok": false, "reason": "Need %dG" % cost}

	var inbounds := grid.get_tiles_of_type(WarehouseGrid.TileType.INBOUND)
	var spawn_cell := Vector2i(1, 1)
	if inbounds.size() > 0:
		spawn_cell = inbounds[agvs.size() % inbounds.size()]
		var adj := grid.get_adjacent_walkable(spawn_cell)
		for candidate in adj:
			if not is_cell_occupied_by_agv(candidate):
				spawn_cell = candidate
				break

	gold -= cost
	_spawn_agv_at(spawn_cell)
	_add_float_text(grid.cell_to_world(spawn_cell), "NEW AGV -%dG" % cost, Color(0.38, 0.85, 0.98))
	_dispatch_tasks()
	return {"ok": true, "reason": ""}


func step(delta: float) -> void:
	_update_float_texts(delta)
	if paused or game_over:
		return

	var dt := delta * sim_speed
	elapsed_time += dt

	_update_orders(dt)
	if game_over:
		return

	_dispatch_tasks()
	_update_agvs(dt)
	_check_fail_conditions()


func _update_orders(dt: float) -> void:
	var orders_cfg: Dictionary = config.get("orders", {})
	var max_active := int(orders_cfg.get("max_active", 6))
	var spawn_interval := float(orders_cfg.get("spawn_interval", 4.2))
	var econ_cfg: Dictionary = config.get("economy", {})
	var timeout_penalty := int(econ_cfg.get("timeout_penalty", 25))

	_order_spawn_timer -= dt
	if _order_spawn_timer <= 0.0:
		# Gradually increase order pressure over time
		var speed_factor := clampf(1.0 - elapsed_time * 0.0025, 0.55, 1.0)
		_order_spawn_timer = spawn_interval * speed_factor
		if orders.size() < max_active:
			_spawn_order()

	var expired_ids: Array[int] = []
	for order in orders:
		order["time_left"] = float(order["time_left"]) - dt
		if float(order["time_left"]) <= 0.0:
			expired_ids.append(int(order["id"]))

	for oid in expired_ids:
		_handle_order_timeout(oid, timeout_penalty)


func _spawn_order() -> void:
	var orders_cfg: Dictionary = config.get("orders", {})
	var sku_dict: Dictionary = _sku_list[_rng.randi_range(0, _sku_list.size() - 1)]
	var sku_id := str(sku_dict.get("id", "elec"))
	var base_reward := int(orders_cfg.get("base_reward", 35))
	var reward_var := int(orders_cfg.get("reward_variance", 15))
	var base_dl := float(orders_cfg.get("base_deadline", 26.0))
	var dl_var := float(orders_cfg.get("deadline_variance", 8.0))
	var dl := base_dl + _rng.randf_range(-dl_var * 0.35, dl_var)

	orders.append({
		"id": _next_order_id,
		"sku": sku_id,
		"reward": base_reward + _rng.randi_range(0, reward_var),
		"deadline": dl,
		"time_left": dl,
		"state": "pending",
		"agv_id": -1,
		"from_shelf": false,
	})
	_next_order_id += 1


func _handle_order_timeout(order_id: int, penalty: int) -> void:
	var idx := _find_order_index(order_id)
	if idx == -1:
		return
	var order: Dictionary = orders[idx]
	var agv_id := int(order["agv_id"])
	orders.remove_at(idx)

	timeouts += 1
	gold -= penalty
	events.append("timeout")

	var outbounds := grid.get_tiles_of_type(WarehouseGrid.TileType.OUTBOUND)
	var fx_pos := grid.get_world_size() * 0.5
	if outbounds.size() > 0:
		fx_pos = grid.cell_to_world(outbounds[0])
	_add_float_text(fx_pos, "TIMEOUT -%dG" % penalty, Color(0.96, 0.32, 0.36))

	if agv_id != -1:
		for agv in agvs:
			if int(agv["id"]) == agv_id:
				agv["state"] = "idle"
				agv["order_id"] = -1
				agv["carrying_sku"] = ""
				agv["pickup_shelf"] = Vector2i(-1, -1)
				agv["path"] = _make_empty_path()
				agv["path_index"] = 0
				agv["is_restock"] = false
				break

	_check_fail_conditions()


func _dispatch_tasks() -> void:
	# 1. Assign pending orders to nearest idle AGV
	for order in orders:
		if str(order["state"]) != "pending":
			continue
		var best_agv_idx := -1
		var best_path: Array[Vector2i] = []
		var best_shelf := Vector2i(-1, -1)
		var best_target := Vector2i(-1, -1)
		var best_score := 999999

		for i in range(agvs.size()):
			var agv: Dictionary = agvs[i]
			if str(agv["state"]) != "idle":
				continue
			var pickup_info := _find_pickup_for_sku(agv["grid_pos"], str(order["sku"]))
			var p: Array[Vector2i] = pickup_info["path"]
			if p.is_empty():
				continue
			var score := p.size()
			# Prefer stocked shelf fulfillment slightly for bonus & shorter route
			if pickup_info["shelf"] != Vector2i(-1, -1):
				score -= 2
			if score < best_score:
				best_score = score
				best_agv_idx = i
				best_path = p
				best_shelf = pickup_info["shelf"]
				best_target = pickup_info["target"]

		if best_agv_idx != -1:
			var chosen: Dictionary = agvs[best_agv_idx]
			order["state"] = "assigned"
			order["agv_id"] = int(chosen["id"])
			order["from_shelf"] = best_shelf != Vector2i(-1, -1)
			chosen["state"] = "to_pickup"
			chosen["order_id"] = int(order["id"])
			chosen["pickup_shelf"] = best_shelf
			chosen["target_cell"] = best_target
			chosen["path"] = best_path
			chosen["path_index"] = 1 if best_path.size() > 1 else 0
			chosen["is_restock"] = false

	# 2. Idle AGVs can restock low-stock shelves from inbound docks
	var shelf_cap := get_building_capacity("shelf")
	for agv in agvs:
		if str(agv["state"]) != "idle":
			continue
		var low_shelf := _find_low_stock_shelf(shelf_cap)
		if low_shelf == Vector2i(-1, -1):
			continue
		var inbounds := grid.get_tiles_of_type(WarehouseGrid.TileType.INBOUND)
		if inbounds.is_empty():
			continue
		var best_ib_path: Array[Vector2i] = []
		var best_ib := inbounds[0]
		for ib in inbounds:
			var p := grid.find_path(agv["grid_pos"], ib)
			if p.size() > 0 and (best_ib_path.is_empty() or p.size() < best_ib_path.size()):
				best_ib_path = p
				best_ib = ib
		if best_ib_path.is_empty():
			continue
		var sku_dict: Dictionary = _sku_list[_rng.randi_range(0, _sku_list.size() - 1)]
		agv["state"] = "to_pickup"
		agv["order_id"] = -1
		agv["is_restock"] = true
		agv["restock_sku"] = str(sku_dict.get("id", "elec"))
		agv["pickup_shelf"] = low_shelf
		agv["target_cell"] = best_ib
		agv["path"] = best_ib_path
		agv["path_index"] = 1 if best_ib_path.size() > 1 else 0


func _find_pickup_for_sku(from_cell: Vector2i, sku: String) -> Dictionary:
	var best_path: Array[Vector2i] = []
	var best_shelf := Vector2i(-1, -1)
	var best_target := Vector2i(-1, -1)

	# Check shelves with requested SKU first
	for shelf_cell_var in grid.shelf_stock.keys():
		var shelf_cell: Vector2i = shelf_cell_var
		if not grid.shelf_has_sku(shelf_cell, sku):
			continue
		var adj_cells := grid.get_adjacent_walkable(shelf_cell)
		for adj in adj_cells:
			var p := grid.find_path(from_cell, adj)
			if p.size() > 0 and (best_path.is_empty() or p.size() < best_path.size()):
				best_path = p
				best_shelf = shelf_cell
				best_target = adj

	if not best_path.is_empty():
		return {"path": best_path, "shelf": best_shelf, "target": best_target}

	# Fallback: pick up directly from nearest Inbound dock
	for ib in grid.get_tiles_of_type(WarehouseGrid.TileType.INBOUND):
		var p := grid.find_path(from_cell, ib)
		if p.size() > 0 and (best_path.is_empty() or p.size() < best_path.size()):
			best_path = p
			best_shelf = Vector2i(-1, -1)
			best_target = ib

	return {"path": best_path, "shelf": best_shelf, "target": best_target}


func _find_low_stock_shelf(capacity: int) -> Vector2i:
	var best_cell := Vector2i(-1, -1)
	var min_items := capacity
	for shelf_cell_var in grid.shelf_stock.keys():
		var shelf_cell: Vector2i = shelf_cell_var
		var items: Array = grid.shelf_stock[shelf_cell]
		if items.size() < 2 and items.size() < min_items:
			if grid.get_adjacent_walkable(shelf_cell).size() > 0:
				min_items = items.size()
				best_cell = shelf_cell
	return best_cell


func _update_agvs(dt: float) -> void:
	var agv_cfg: Dictionary = config.get("agv", {})
	var base_speed := float(agv_cfg.get("speed_cells_per_sec", 3.4)) * grid.cell_size
	var pick_stations_count := grid.get_tiles_of_type(WarehouseGrid.TileType.PICK_STATION).size()
	var pick_speed_mult := clampf(1.0 - float(pick_stations_count) * 0.08, 0.55, 1.0)
	var pickup_dur := float(agv_cfg.get("pickup_duration", 0.45)) * pick_speed_mult
	var drop_dur := float(agv_cfg.get("dropoff_duration", 0.35)) * pick_speed_mult

	for agv in agvs:
		var state := str(agv["state"])
		if state == "idle":
			continue

		if state == "to_pickup" or state == "to_dropoff":
			var arrived := _advance_agv_along_path(agv, base_speed, dt)
			if arrived:
				if state == "to_pickup":
					agv["state"] = "picking"
					agv["timer"] = pickup_dur
				else:
					agv["state"] = "dropping"
					agv["timer"] = drop_dur
		elif state == "picking":
			agv["timer"] = float(agv["timer"]) - dt
			if float(agv["timer"]) <= 0.0:
				_finish_pickup(agv)
		elif state == "dropping":
			agv["timer"] = float(agv["timer"]) - dt
			if float(agv["timer"]) <= 0.0:
				_finish_dropoff(agv)


func _advance_agv_along_path(agv: Dictionary, speed_px: float, dt: float) -> bool:
	var path: Array[Vector2i] = agv["path"]
	var idx := int(agv["path_index"])
	if path.is_empty() or idx >= path.size():
		return true

	var step_cell: Vector2i = path[idx]
	if not grid.is_walkable(step_cell):
		# Recompute path if obstacle was built in front of AGV
		var target: Vector2i = agv["target_cell"]
		var new_path := grid.find_path(agv["grid_pos"], target)
		if new_path.is_empty():
			_abort_agv_task(agv)
			return false
		agv["path"] = new_path
		agv["path_index"] = 1 if new_path.size() > 1 else 0
		return false

	var target_pos := grid.cell_to_world(step_cell)
	var current_pos: Vector2 = agv["world_pos"]
	var diff := target_pos - current_pos
	var dist := diff.length()
	var move_dist := speed_px * dt

	if dist > 0.001:
		agv["heading"] = diff.angle()
		if absf(diff.x) > 1.0:
			agv["facing_x"] = 1.0 if diff.x > 0.0 else -1.0

	if move_dist >= dist:
		agv["world_pos"] = target_pos
		agv["grid_pos"] = step_cell
		agv["path_index"] = idx + 1
		return int(agv["path_index"]) >= path.size()
	else:
		agv["world_pos"] = current_pos + diff.normalized() * move_dist
		return false


func _finish_pickup(agv: Dictionary) -> void:
	if bool(agv["is_restock"]):
		var shelf_cell: Vector2i = agv["pickup_shelf"]
		var adj := grid.get_adjacent_walkable(shelf_cell)
		var best_path: Array[Vector2i] = []
		var best_target := Vector2i(-1, -1)
		for cell in adj:
			var p := grid.find_path(agv["grid_pos"], cell)
			if p.size() > 0 and (best_path.is_empty() or p.size() < best_path.size()):
				best_path = p
				best_target = cell
		if best_path.is_empty():
			_abort_agv_task(agv)
			return
		agv["carrying_sku"] = str(agv["restock_sku"])
		agv["target_cell"] = best_target
		agv["path"] = best_path
		agv["path_index"] = 1 if best_path.size() > 1 else 0
		agv["state"] = "to_dropoff"
		return

	var oidx := _find_order_index(int(agv["order_id"]))
	if oidx == -1:
		_abort_agv_task(agv)
		return
	var order: Dictionary = orders[oidx]
	var sku := str(order["sku"])
	var shelf_cell: Vector2i = agv["pickup_shelf"]
	if shelf_cell != Vector2i(-1, -1):
		# Take item from shelf if still present
		if not grid.take_shelf_item(shelf_cell, sku):
			order["from_shelf"] = false

	var best_ob_path: Array[Vector2i] = []
	var best_ob := Vector2i(-1, -1)
	for ob in grid.get_tiles_of_type(WarehouseGrid.TileType.OUTBOUND):
		var p := grid.find_path(agv["grid_pos"], ob)
		if p.size() > 0 and (best_ob_path.is_empty() or p.size() < best_ob_path.size()):
			best_ob_path = p
			best_ob = ob

	if best_ob_path.is_empty():
		_abort_agv_task(agv)
		return

	order["state"] = "carried"
	agv["carrying_sku"] = sku
	agv["target_cell"] = best_ob
	agv["path"] = best_ob_path
	agv["path_index"] = 1 if best_ob_path.size() > 1 else 0
	agv["state"] = "to_dropoff"


func _finish_dropoff(agv: Dictionary) -> void:
	if bool(agv["is_restock"]):
		var shelf_cell: Vector2i = agv["pickup_shelf"]
		var sku := str(agv["carrying_sku"])
		grid.add_shelf_item(shelf_cell, sku, get_building_capacity("shelf"))
		agv["state"] = "idle"
		agv["carrying_sku"] = ""
		agv["is_restock"] = false
		agv["pickup_shelf"] = Vector2i(-1, -1)
		agv["path"] = _make_empty_path()
		agv["path_index"] = 0
		return

	var oidx := _find_order_index(int(agv["order_id"]))
	if oidx != -1:
		var order: Dictionary = orders[oidx]
		var econ_cfg: Dictionary = config.get("economy", {})
		var reward := int(order["reward"])
		if bool(order["from_shelf"]):
			reward += int(econ_cfg.get("shelf_bonus", 12))
		if grid.get_tiles_of_type(WarehouseGrid.TileType.PICK_STATION).size() > 0:
			reward += int(econ_cfg.get("pick_station_bonus", 8))

		gold += reward
		total_earned += reward
		completed_orders += 1
		orders.remove_at(oidx)
		events.append("deliver")
		_add_float_text(agv["world_pos"], "+%dG" % reward, Color(0.28, 0.94, 0.56))

	agv["state"] = "idle"
	agv["order_id"] = -1
	agv["carrying_sku"] = ""
	agv["pickup_shelf"] = Vector2i(-1, -1)
	agv["path"] = _make_empty_path()
	agv["path_index"] = 0


func _abort_agv_task(agv: Dictionary) -> void:
	var oid := int(agv["order_id"])
	if oid != -1:
		var oidx := _find_order_index(oid)
		if oidx != -1:
			orders[oidx]["state"] = "pending"
			orders[oidx]["agv_id"] = -1
	agv["state"] = "idle"
	agv["order_id"] = -1
	agv["carrying_sku"] = ""
	agv["pickup_shelf"] = Vector2i(-1, -1)
	agv["is_restock"] = false
	agv["path"] = _make_empty_path()
	agv["path_index"] = 0


func _repath_affected_agvs() -> void:
	for agv in agvs:
		var state := str(agv["state"])
		if state != "to_pickup" and state != "to_dropoff":
			continue
		var target: Vector2i = agv["target_cell"]
		var new_path := grid.find_path(agv["grid_pos"], target)
		if new_path.is_empty():
			_abort_agv_task(agv)
		else:
			agv["path"] = new_path
			agv["path_index"] = 1 if new_path.size() > 1 else 0


func _check_fail_conditions() -> void:
	if game_over:
		return
	if timeouts >= max_timeouts:
		game_over = true
		game_over_reason = "Order timeouts reached %d/%d — warehouse reputation collapsed." % [timeouts, max_timeouts]
		events.append("gameover")
	elif gold < 0:
		game_over = true
		game_over_reason = "Gold dropped below 0 (%dG) — warehouse went bankrupt." % gold
		events.append("gameover")


func _find_order_index(order_id: int) -> int:
	for i in range(orders.size()):
		if int(orders[i]["id"]) == order_id:
			return i
	return -1


func _tile_id_to_building_key(tile_id: int) -> String:
	match tile_id:
		WarehouseGrid.TileType.SHELF:
			return "shelf"
		WarehouseGrid.TileType.PICK_STATION:
			return "pick_station"
		WarehouseGrid.TileType.CHARGER:
			return "charger"
		_:
			return ""


func _add_float_text(pos: Vector2, text: String, color: Color) -> void:
	float_texts.append({
		"pos": pos + Vector2(0.0, -14.0),
		"text": text,
		"color": color,
		"life": 1.35,
		"max_life": 1.35,
	})


func _update_float_texts(delta: float) -> void:
	for i in range(float_texts.size() - 1, -1, -1):
		var item: Dictionary = float_texts[i]
		item["life"] = float(item["life"]) - delta
		item["pos"] = Vector2(item["pos"]) + Vector2(0.0, -24.0 * delta)
		if float(item["life"]) <= 0.0:
			float_texts.remove_at(i)


func _build_fallback_config() -> Dictionary:
	return {
		"grid": {"width": 20, "height": 12, "cell_size": 52},
		"economy": {"starting_gold": 320, "max_timeouts": 5, "timeout_penalty": 25, "shelf_bonus": 12, "pick_station_bonus": 8, "demolish_refund_ratio": 0.5},
		"orders": {"spawn_interval": 4.2, "max_active": 6, "initial_count": 3, "base_reward": 35, "reward_variance": 15, "base_deadline": 26.0, "deadline_variance": 8.0, "skus": [{"id": "elec", "label": "ELEC", "color": "#38bdf8"}]},
		"buildings": {
			"shelf": {"tile_id": 1, "name": "Shelf", "cost": 40, "walkable": false, "demolishable": true, "capacity": 4},
			"pick_station": {"tile_id": 2, "name": "Pick Station", "cost": 80, "walkable": true, "demolishable": true, "capacity": 0},
			"charger": {"tile_id": 3, "name": "Charger", "cost": 60, "walkable": true, "demolishable": true, "capacity": 0},
		},
		"agv": {"cost": 100, "speed_cells_per_sec": 3.4, "pickup_duration": 0.45, "dropoff_duration": 0.35, "max_count": 24},
		"initial_layout": {"inbound": [[0, 3], [0, 8]], "outbound": [[19, 3], [19, 8]], "shelves": [[6, 5], [7, 5]], "pick_stations": [[10, 5]], "chargers": [[2, 1]], "starter_agvs": [[1, 3], [1, 8]]},
	}
