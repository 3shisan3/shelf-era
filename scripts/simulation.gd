class_name WarehouseSimulation
extends RefCounted

const CONFIG_PATH := "res://data/config.json"

var config: Dictionary = {}
var config_warnings: Array[String] = []
var grid: WarehouseGrid = WarehouseGrid.new()

var gold: int = 320
var completed_orders: int = 0
var packed_orders_total: int = 0
var restocked_total: int = 0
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
var pick_stations: Dictionary = {}   # Vector2i -> Dictionary
var inbound_docks: Dictionary = {}   # Vector2i -> Dictionary
var outbound_docks: Dictionary = {}  # Vector2i -> Dictionary
var float_texts: Array[Dictionary] = []
var events: Array[String] = []

var max_dock_queue_seen: int = 0
var dock_queue_switches: int = 0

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
	packed_orders_total = 0
	restocked_total = 0
	timeouts = 0
	total_earned = 0
	max_dock_queue_seen = 0
	dock_queue_switches = 0

	game_over = false
	game_over_reason = ""
	paused = false
	sim_speed = 1.0
	elapsed_time = 0.0

	agvs.clear()
	orders.clear()
	pick_stations.clear()
	inbound_docks.clear()
	outbound_docks.clear()
	float_texts.clear()
	events.clear()
	_next_agv_id = 1
	_next_order_id = 1
	_rng.seed = 20261208

	_apply_initial_layout()

	var orders_cfg: Dictionary = config.get("orders", {})
	_order_spawn_timer = float(orders_cfg.get("spawn_interval", 4.4))
	var initial_count := int(orders_cfg.get("initial_count", 3))
	for _i in range(initial_count):
		_spawn_order()

	_dispatch_tasks()


func _register_pick_station(cell: Vector2i) -> void:
	pick_stations[cell] = {
		"cell": cell,
		"jobs": [],
		"reserved_in": 0,
		"packed_count": 0,
	}


func _register_inbound_dock(cell: Vector2i, dock_idx: int) -> void:
	var interval := get_inbound_replenish_interval()
	var cap := get_building_capacity("inbound")
	var init_stock: Array[String] = []
	for k in range(mini(2, cap)):
		var sku_dict: Dictionary = _sku_list[(dock_idx * 2 + k) % _sku_list.size()]
		init_stock.append(str(sku_dict.get("id", "elec")))
	inbound_docks[cell] = {
		"cell": cell,
		"stock": init_stock,
		"reserved_out": [],
		"replenish_timer": interval * (0.5 + 0.3 * float(dock_idx % 2)),
		"replenish_interval": interval,
		"active_agv_id": -1,
		"queue": [],
		"total_received": init_stock.size(),
		"service_progress": 0.0,
	}


func _register_outbound_dock(cell: Vector2i) -> void:
	outbound_docks[cell] = {
		"cell": cell,
		"active_agv_id": -1,
		"queue": [],
		"dispatched_count": 0,
		"service_progress": 0.0,
	}


func _apply_initial_layout() -> void:
	var layout: Dictionary = config.get("initial_layout", {})
	var ib_idx := 0
	for pt in layout.get("inbound", []):
		var cell := Vector2i(int(pt[0]), int(pt[1]))
		grid.set_tile(cell, WarehouseGrid.TileType.INBOUND)
		_register_inbound_dock(cell, ib_idx)
		ib_idx += 1

	for pt in layout.get("outbound", []):
		var cell := Vector2i(int(pt[0]), int(pt[1]))
		grid.set_tile(cell, WarehouseGrid.TileType.OUTBOUND)
		_register_outbound_dock(cell)

	var shelf_cap := get_building_capacity("shelf")
	var shelf_idx := 0
	for pt in layout.get("shelves", []):
		var cell := Vector2i(int(pt[0]), int(pt[1]))
		grid.set_tile(cell, WarehouseGrid.TileType.SHELF)
		# Pre-stock 2 distinct SKUs on starter shelves so warehouse immediately shows multi-SKU stock
		for k in range(mini(2, shelf_cap)):
			var sku_dict: Dictionary = _sku_list[(shelf_idx + k) % _sku_list.size()]
			grid.add_shelf_item(cell, str(sku_dict.get("id", "elec")), shelf_cap)
		shelf_idx += 1

	for pt in layout.get("pick_stations", []):
		var cell := Vector2i(int(pt[0]), int(pt[1]))
		grid.set_tile(cell, WarehouseGrid.TileType.PICK_STATION)
		_register_pick_station(cell)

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
		"task_type": "", # "", "order_to_pick", "order_to_outbound", "restock"
		"path": _make_empty_path(),
		"path_index": 0,
		"order_id": -1,
		"carrying_sku": "",
		"carrying_packed": false,
		"pickup_shelf": Vector2i(-1, -1),
		"pick_station": Vector2i(-1, -1),
		"dock_cell": Vector2i(-1, -1),
		"dock_kind": "",
		"next_action": "",
		"wait_timer": 0.0,
		"target_cell": cell,
		"timer": 0.0,
		"timer_max": 0.5,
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
	var fallback := 4
	if building_key == "pick_station":
		fallback = 3
	elif building_key == "outbound" or building_key == "charger":
		fallback = 1
	return int(get_building_cfg(building_key).get("capacity", fallback))


func get_pick_pack_duration() -> float:
	return float(get_building_cfg("pick_station").get("pack_duration", 2.2))


func get_inbound_replenish_interval() -> float:
	return float(get_building_cfg("inbound").get("replenish_interval", 2.8))


func get_dock_service_duration(kind: String) -> float:
	if kind == "inbound":
		return float(get_building_cfg("inbound").get("service_duration", 0.55))
	return float(get_building_cfg("outbound").get("service_duration", 0.70))


func get_agv_cost() -> int:
	var agv_cfg: Dictionary = config.get("agv", {})
	return int(agv_cfg.get("cost", 100))


func get_agv_max_count() -> int:
	var agv_cfg: Dictionary = config.get("agv", {})
	return int(agv_cfg.get("max_count", 24))


func get_sku_list() -> Array[Dictionary]:
	return _sku_list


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


func cycle_shelf_filter(cell: Vector2i) -> String:
	if grid.get_tile(cell) != WarehouseGrid.TileType.SHELF:
		return ""
	var cur := grid.get_shelf_filter(cell)
	var ids: Array[String] = [""]
	for item in _sku_list:
		ids.append(str(item.get("id", "elec")))
	var idx := ids.find(cur)
	var next_id := ids[(idx + 1) % ids.size()]
	grid.set_shelf_filter(cell, next_id)
	return next_id


func get_total_inventory_summary() -> Dictionary:
	var cap := get_building_capacity("shelf")
	return {
		"stock": grid.get_total_shelf_stock(),
		"capacity": grid.get_total_shelf_capacity(cap),
		"by_sku": grid.get_sku_stock_counts(),
	}


func get_pick_station_free_slots(cell: Vector2i) -> int:
	if not pick_stations.has(cell):
		return 0
	var st: Dictionary = pick_stations[cell]
	var jobs: Array = st["jobs"]
	var res_in := int(st.get("reserved_in", 0))
	return maxi(0, get_building_capacity("pick_station") - jobs.size() - res_in)


func get_cell_summary(cell: Vector2i) -> Dictionary:
	if not grid.in_bounds(cell):
		return {"valid": false}
	var tile_id := grid.get_tile(cell)
	var title := "通道地板"
	var detail := "可通行仓储通道"
	var demolishable := false
	var refund := 0
	match tile_id:
		WarehouseGrid.TileType.SHELF:
			title = str(get_building_cfg("shelf").get("name", "存储货架"))
			var cap := get_building_capacity("shelf")
			var items: Array = grid.shelf_stock.get(cell, [])
			var sku_counts: Dictionary = {}
			for s in items:
				var sid := str(s)
				sku_counts[sid] = int(sku_counts.get(sid, 0)) + 1
			var parts: Array[String] = []
			for sid in sku_counts.keys():
				parts.append("%s×%d" % [get_sku_label(str(sid)), int(sku_counts[sid])])
			var list_txt := " ".join(parts) if parts.size() > 0 else "空置"
			var flt := grid.get_shelf_filter(cell)
			var flt_txt := "混放" if flt == "" else "专放:" + get_sku_label(flt)
			var res_in := grid.get_shelf_reserved_in(cell)
			var res_txt := " (补货+%d)" % res_in if res_in > 0 else ""
			detail = "库存 %d/%d%s [%s] · %s" % [items.size(), cap, res_txt, flt_txt, list_txt]
			demolishable = true
			refund = get_demolish_refund(cell)
		WarehouseGrid.TileType.PICK_STATION:
			title = str(get_building_cfg("pick_station").get("name", "拣货打包站"))
			var st: Dictionary = pick_stations.get(cell, {})
			var jobs: Array = st.get("jobs", [])
			var packing_n := 0
			var packed_n := 0
			for j in jobs:
				if str(j.get("status", "")) == "packed":
					packed_n += 1
				else:
					packing_n += 1
			detail = "工位 %d/%d · 打包中 %d · 待发运 %d · 累计 %d 单" % [
				jobs.size(),
				get_building_capacity("pick_station"),
				packing_n,
				packed_n,
				int(st.get("packed_count", 0)),
			]
			demolishable = true
			refund = get_demolish_refund(cell)
		WarehouseGrid.TileType.CHARGER:
			title = str(get_building_cfg("charger").get("name", "充电桩"))
			detail = "AGV 补能维护泊位"
			demolishable = true
			refund = get_demolish_refund(cell)
		WarehouseGrid.TileType.INBOUND:
			title = str(get_building_cfg("inbound").get("name", "入库码头"))
			var dock: Dictionary = inbound_docks.get(cell, {})
			var buf: Array = dock.get("stock", [])
			var q: Array = dock.get("queue", [])
			var next_t := maxf(0.0, float(dock.get("replenish_timer", 0.0)))
			detail = "暂存 %d/%d · 下次到货 %.1f秒 · 排队 %d" % [
				buf.size(),
				get_building_capacity("inbound"),
				next_t,
				q.size(),
			]
		WarehouseGrid.TileType.OUTBOUND:
			title = str(get_building_cfg("outbound").get("name", "出库码头"))
			var dock: Dictionary = outbound_docks.get(cell, {})
			var q: Array = dock.get("queue", [])
			var busy_txt := "发运作业中" if int(dock.get("active_agv_id", -1)) != -1 else "空闲"
			detail = "%s · 排队 %d · 已发运 %d 单" % [
				busy_txt,
				q.size(),
				int(dock.get("dispatched_count", 0)),
			]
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
		return {"ok": false, "reason": "本局已结束"}
	if not grid.in_bounds(cell):
		return {"ok": false, "reason": "超出仓库范围"}
	var bcfg := get_building_cfg(building_key)
	if bcfg.is_empty():
		return {"ok": false, "reason": "未知建筑类型"}
	if grid.get_tile(cell) != WarehouseGrid.TileType.FLOOR:
		return {"ok": false, "reason": "该格已被占用"}
	var tile_id := int(bcfg.get("tile_id", WarehouseGrid.TileType.SHELF))
	if not grid.is_walkable_tile(tile_id):
		if is_cell_occupied_by_agv(cell):
			return {"ok": false, "reason": "AGV 正在该格通行"}
		if grid.would_block_docks(cell):
			return {"ok": false, "reason": "会阻断码头通道"}
	var cost := int(bcfg.get("cost", 0))
	if gold < cost:
		return {"ok": false, "reason": "金币不足（需 %dG）" % cost}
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
	if tile_id == WarehouseGrid.TileType.PICK_STATION:
		_register_pick_station(cell)
	_add_float_text(grid.cell_to_world(cell), "-%dG" % cost, Color(0.98, 0.75, 0.25))
	_repath_affected_agvs()
	_dispatch_tasks()
	return {"ok": true, "reason": ""}


func try_demolish(cell: Vector2i) -> Dictionary:
	if game_over:
		return {"ok": false, "reason": "本局已结束", "refund": 0}
	if not grid.in_bounds(cell):
		return {"ok": false, "reason": "超出仓库范围", "refund": 0}
	var tile_id := grid.get_tile(cell)
	if tile_id == WarehouseGrid.TileType.FLOOR:
		return {"ok": false, "reason": "该格无可拆除建筑", "refund": 0}
	if tile_id == WarehouseGrid.TileType.INBOUND or tile_id == WarehouseGrid.TileType.OUTBOUND:
		return {"ok": false, "reason": "固定码头不可拆除", "refund": 0}

	# Clean up any active AGVs or packing jobs tied to the demolished cell
	if tile_id == WarehouseGrid.TileType.SHELF:
		for agv in agvs:
			if agv["pickup_shelf"] == cell:
				var tt := str(agv["task_type"])
				if tt == "restock" or (tt == "order_to_pick" and str(agv["carrying_sku"]) == ""):
					_abort_agv_task(agv)
	elif tile_id == WarehouseGrid.TileType.PICK_STATION:
		for agv in agvs:
			if agv["pick_station"] == cell:
				_abort_agv_task(agv)
		if pick_stations.has(cell):
			var st: Dictionary = pick_stations[cell]
			var jobs: Array = st.get("jobs", [])
			for job in jobs:
				var oidx := _find_order_index(int(job.get("order_id", -1)))
				if oidx != -1:
					orders[oidx]["state"] = "pending"
					orders[oidx]["agv_id"] = -1
					orders[oidx]["pick_station"] = Vector2i(-1, -1)
					orders[oidx]["pack_progress"] = 0.0
			pick_stations.erase(cell)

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
		return {"ok": false, "reason": "本局已结束"}
	var agv_cfg: Dictionary = config.get("agv", {})
	var max_count := int(agv_cfg.get("max_count", 24))
	if agvs.size() >= max_count:
		return {"ok": false, "reason": "AGV 数量已达上限"}
	var cost := get_agv_cost()
	if gold < cost:
		return {"ok": false, "reason": "金币不足（需 %dG）" % cost}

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
	_add_float_text(grid.cell_to_world(spawn_cell), "AGV -%dG" % cost, Color(0.38, 0.85, 0.98))
	_dispatch_tasks()
	return {"ok": true, "reason": ""}


func step(delta: float) -> void:
	_update_float_texts(delta)
	if paused or game_over:
		return

	var dt := delta * sim_speed
	elapsed_time += dt

	_update_docks(dt)
	_update_pick_stations(dt)
	_update_orders(dt)
	if game_over:
		return

	_dispatch_tasks()
	_update_agvs(dt)
	_check_fail_conditions()


# --- M1-3: Multi-Dock Periodic Replenishment & Deadlock-Free Queue Management ---

func _find_agv_by_id(agv_id: int) -> Dictionary:
	for agv in agvs:
		if int(agv["id"]) == agv_id:
			return agv
	return {}


func _prune_and_promote_dock(dock: Dictionary, dock_cell: Vector2i, kind: String) -> void:
	# 1. Validate active bay occupant
	var active_id := int(dock.get("active_agv_id", -1))
	if active_id != -1:
		var a := _find_agv_by_id(active_id)
		var expected_act := "picking" if kind == "inbound" else "dropping"
		if a.is_empty() or a["dock_cell"] != dock_cell or str(a["dock_kind"]) != kind:
			dock["active_agv_id"] = -1
			dock["service_progress"] = 0.0
		else:
			var st := str(a["state"])
			if st != expected_act and st != "waiting_dock":
				dock["active_agv_id"] = -1
				dock["service_progress"] = 0.0
			elif st == expected_act:
				var tmax := maxf(0.01, float(a.get("timer_max", 0.5)))
				dock["service_progress"] = clampf(1.0 - float(a["timer"]) / tmax, 0.0, 1.0)

	# 2. Prune stale entries in FIFO queue
	var q: Array = dock["queue"]
	for i in range(q.size() - 1, -1, -1):
		var qid := int(q[i])
		var qa := _find_agv_by_id(qid)
		if qa.is_empty() or qa["dock_cell"] != dock_cell or str(qa["dock_kind"]) != kind or str(qa["state"]) != "waiting_dock":
			q.remove_at(i)

	if q.size() > max_dock_queue_seen:
		max_dock_queue_seen = q.size()

	# 3. Promote front-of-line waiting AGV if bay is free
	if int(dock["active_agv_id"]) == -1 and q.size() > 0:
		var next_id := int(q[0])
		q.remove_at(0)
		dock["active_agv_id"] = next_id
		dock["service_progress"] = 0.0


func _request_dock_service(agv: Dictionary, dock_cell: Vector2i, kind: String, next_action: String) -> bool:
	var docks := inbound_docks if kind == "inbound" else outbound_docks
	if not docks.has(dock_cell):
		return true
	var dock: Dictionary = docks[dock_cell]
	var aid := int(agv["id"])
	agv["dock_cell"] = dock_cell
	agv["dock_kind"] = kind
	agv["next_action"] = next_action

	if int(dock["active_agv_id"]) == aid:
		return true
	var q: Array = dock["queue"]
	if int(dock["active_agv_id"]) == -1 and q.is_empty():
		dock["active_agv_id"] = aid
		dock["service_progress"] = 0.0
		return true

	if not q.has(aid):
		q.append(aid)
		if q.size() > max_dock_queue_seen:
			max_dock_queue_seen = q.size()
	return false


func _release_dock_claim(agv: Dictionary) -> void:
	var aid := int(agv["id"])
	for dock_var in inbound_docks.values():
		var dock: Dictionary = dock_var
		if int(dock["active_agv_id"]) == aid:
			dock["active_agv_id"] = -1
			dock["service_progress"] = 0.0
		var q: Array = dock["queue"]
		var qidx := q.find(aid)
		if qidx != -1:
			q.remove_at(qidx)
	for dock_var in outbound_docks.values():
		var dock: Dictionary = dock_var
		if int(dock["active_agv_id"]) == aid:
			dock["active_agv_id"] = -1
			dock["service_progress"] = 0.0
		var q: Array = dock["queue"]
		var qidx := q.find(aid)
		if qidx != -1:
			q.remove_at(qidx)
	agv["dock_kind"] = ""
	agv["next_action"] = ""
	agv["wait_timer"] = 0.0


func _inbound_available_sku_count(dock_cell: Vector2i, sku: String) -> int:
	if not inbound_docks.has(dock_cell):
		return 0
	var dock: Dictionary = inbound_docks[dock_cell]
	var cnt := 0
	for s in dock["stock"]:
		if str(s) == sku:
			cnt += 1
	if cnt == 0:
		return 0
	for r in dock["reserved_out"]:
		if str(r) == sku:
			cnt -= 1
	return maxi(0, cnt)


func _reserve_inbound_out(dock_cell: Vector2i, sku: String) -> bool:
	if _inbound_available_sku_count(dock_cell, sku) <= 0:
		return false
	var res: Array = inbound_docks[dock_cell]["reserved_out"]
	res.append(sku)
	return true


func _release_inbound_out(dock_cell: Vector2i, sku: String) -> void:
	if not inbound_docks.has(dock_cell):
		return
	var res: Array = inbound_docks[dock_cell]["reserved_out"]
	var idx := res.find(sku)
	if idx != -1:
		res.remove_at(idx)


func _consume_reserved_inbound_item(dock_cell: Vector2i, sku: String) -> bool:
	if not inbound_docks.has(dock_cell):
		return false
	_release_inbound_out(dock_cell, sku)
	var stock: Array = inbound_docks[dock_cell]["stock"]
	var idx := stock.find(sku)
	if idx == -1:
		return false
	stock.remove_at(idx)
	return true


func _choose_replenish_sku() -> String:
	# Compute warehouse-wide supply (shelves + inbound buffers) minus pending order demand
	var supply: Dictionary = {}
	for item in _sku_list:
		supply[str(item.get("id", "elec"))] = 0
	var shelf_counts := grid.get_sku_stock_counts()
	for sid in shelf_counts.keys():
		supply[sid] = int(supply.get(sid, 0)) + int(shelf_counts[sid])
	for dock_var in inbound_docks.values():
		var dock: Dictionary = dock_var
		for s in dock["stock"]:
			var sid := str(s)
			supply[sid] = int(supply.get(sid, 0)) + 1
	for order in orders:
		if str(order["state"]) == "pending":
			var sid := str(order["sku"])
			supply[sid] = int(supply.get(sid, 0)) - 2

	var min_val := 999999
	var candidates: Array[String] = []
	for item in _sku_list:
		var sid := str(item.get("id", "elec"))
		var v := int(supply.get(sid, 0))
		if v < min_val:
			min_val = v
			candidates = [sid]
		elif v == min_val:
			candidates.append(sid)
	if candidates.is_empty():
		return str(_sku_list[0].get("id", "elec"))
	return candidates[_rng.randi_range(0, candidates.size() - 1)]


func _update_docks(dt: float) -> void:
	var ib_cap := get_building_capacity("inbound")
	for cell_var in inbound_docks.keys():
		var cell: Vector2i = cell_var
		var dock: Dictionary = inbound_docks[cell]
		_prune_and_promote_dock(dock, cell, "inbound")
		var stock: Array = dock["stock"]
		if stock.size() < ib_cap:
			dock["replenish_timer"] = float(dock["replenish_timer"]) - dt
			if float(dock["replenish_timer"]) <= 0.0:
				dock["replenish_timer"] = float(dock["replenish_interval"])
				var sku := _choose_replenish_sku()
				stock.append(sku)
				dock["total_received"] = int(dock["total_received"]) + 1
		else:
			dock["replenish_timer"] = float(dock["replenish_interval"])

	for cell_var in outbound_docks.keys():
		var cell: Vector2i = cell_var
		var dock: Dictionary = outbound_docks[cell]
		_prune_and_promote_dock(dock, cell, "outbound")


# --- M1-2: Pick Station Multi-Job Concurrent Packing ---

func _update_pick_stations(dt: float) -> void:
	var pack_dur := maxf(0.2, get_pick_pack_duration())
	for cell_var in pick_stations.keys():
		var cell: Vector2i = cell_var
		var st: Dictionary = pick_stations[cell]
		var jobs: Array = st["jobs"]
		for job in jobs:
			if str(job["status"]) != "packing":
				continue
			var prog := minf(1.0, float(job["progress"]) + dt / pack_dur)
			job["progress"] = prog
			var oidx := _find_order_index(int(job["order_id"]))
			if oidx != -1:
				orders[oidx]["pack_progress"] = prog
			if prog >= 1.0:
				job["status"] = "packed"
				st["packed_count"] = int(st.get("packed_count", 0)) + 1
				packed_orders_total += 1
				if oidx != -1:
					orders[oidx]["state"] = "packed"
					orders[oidx]["pack_progress"] = 1.0


func _remove_pick_station_job(order_id: int) -> void:
	for st_var in pick_stations.values():
		var st: Dictionary = st_var
		var jobs: Array = st["jobs"]
		for i in range(jobs.size() - 1, -1, -1):
			if int(jobs[i]["order_id"]) == order_id:
				jobs.remove_at(i)


func _clear_pick_job_pickup_agv(order_id: int, agv_id: int) -> void:
	for st_var in pick_stations.values():
		var st: Dictionary = st_var
		for job in st["jobs"]:
			if int(job["order_id"]) == order_id and int(job["pickup_agv_id"]) == agv_id:
				job["pickup_agv_id"] = -1


# --- Orders ---

func _update_orders(dt: float) -> void:
	var orders_cfg: Dictionary = config.get("orders", {})
	var max_active := int(orders_cfg.get("max_active", 6))
	var spawn_interval := float(orders_cfg.get("spawn_interval", 4.4))
	var econ_cfg: Dictionary = config.get("economy", {})
	var timeout_penalty := int(econ_cfg.get("timeout_penalty", 25))

	_order_spawn_timer -= dt
	if _order_spawn_timer <= 0.0:
		var speed_factor := clampf(1.0 - elapsed_time * 0.0022, 0.58, 1.0)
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
	var base_reward := int(orders_cfg.get("base_reward", 42))
	var reward_var := int(orders_cfg.get("reward_variance", 18))
	var base_dl := float(orders_cfg.get("base_deadline", 36.0))
	var dl_var := float(orders_cfg.get("deadline_variance", 8.0))
	var dl := base_dl + _rng.randf_range(-dl_var * 0.30, dl_var)

	orders.append({
		"id": _next_order_id,
		"sku": sku_id,
		"reward": base_reward + _rng.randi_range(0, reward_var),
		"deadline": dl,
		"time_left": dl,
		"state": "pending", # pending -> to_pick -> to_pack -> packing -> packed -> delivering
		"agv_id": -1,
		"from_shelf": false,
		"pick_station": Vector2i(-1, -1),
		"pack_progress": 0.0,
	})
	_next_order_id += 1


func _handle_order_timeout(order_id: int, penalty: int) -> void:
	var idx := _find_order_index(order_id)
	if idx == -1:
		return
	orders.remove_at(idx)
	_remove_pick_station_job(order_id)

	timeouts += 1
	gold -= penalty
	events.append("timeout")

	var outbounds := grid.get_tiles_of_type(WarehouseGrid.TileType.OUTBOUND)
	var fx_pos := grid.get_world_size() * 0.5
	if outbounds.size() > 0:
		fx_pos = grid.cell_to_world(outbounds[0])
	_add_float_text(fx_pos, "-%dG" % penalty, Color(0.96, 0.32, 0.36))

	for agv in agvs:
		if int(agv["order_id"]) == order_id:
			_abort_agv_task(agv, false)

	_check_fail_conditions()


# --- Unified Dispatcher (M1-1 Restock + M1-2 Pick Station Workflow + M1-3 Multi-Dock Balancing) ---

func _dispatch_tasks() -> void:
	# Priority 1: Deliver already-packed parcels from Pick Station -> Outbound Dock
	var packed_candidates: Array[Dictionary] = []
	for ps_cell_var in pick_stations.keys():
		var ps_cell: Vector2i = ps_cell_var
		var st: Dictionary = pick_stations[ps_cell]
		for job in st["jobs"]:
			if str(job["status"]) == "packed" and int(job["pickup_agv_id"]) == -1:
				var oidx := _find_order_index(int(job["order_id"]))
				if oidx != -1:
					packed_candidates.append({
						"ps_cell": ps_cell,
						"job": job,
						"order": orders[oidx],
						"time_left": float(orders[oidx]["time_left"]),
					})
	packed_candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["time_left"]) < float(b["time_left"]))

	for cand in packed_candidates:
		var ps_cell: Vector2i = cand["ps_cell"]
		var job: Dictionary = cand["job"]
		var order: Dictionary = cand["order"]
		var best_agv_idx := -1
		var best_path: Array[Vector2i] = []
		for i in range(agvs.size()):
			var agv: Dictionary = agvs[i]
			if str(agv["state"]) != "idle":
				continue
			var p := grid.find_path(agv["grid_pos"], ps_cell)
			if p.size() > 0 and (best_path.is_empty() or p.size() < best_path.size()):
				best_path = p
				best_agv_idx = i
		if best_agv_idx != -1:
			var chosen: Dictionary = agvs[best_agv_idx]
			job["pickup_agv_id"] = int(chosen["id"])
			order["state"] = "delivering"
			order["agv_id"] = int(chosen["id"])
			chosen["state"] = "to_pickup"
			chosen["task_type"] = "order_to_outbound"
			chosen["is_restock"] = false
			chosen["order_id"] = int(order["id"])
			chosen["pick_station"] = ps_cell
			chosen["pickup_shelf"] = Vector2i(-1, -1)
			chosen["dock_cell"] = Vector2i(-1, -1)
			chosen["target_cell"] = ps_cell
			chosen["path"] = best_path
			chosen["path_index"] = 1 if best_path.size() > 1 else 0

	# Priority 2: Assign pending orders (Shelf or Inbound fallback -> Pick Station)
	var pending_orders: Array[Dictionary] = []
	for order in orders:
		if str(order["state"]) == "pending":
			pending_orders.append(order)
	pending_orders.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["time_left"]) < float(b["time_left"]))

	for order in pending_orders:
		var sku := str(order["sku"])
		var best_agv_idx := -1
		var best_path: Array[Vector2i] = []
		var best_shelf := Vector2i(-1, -1)
		var best_ib := Vector2i(-1, -1)
		var best_target := Vector2i(-1, -1)
		var best_ps := Vector2i(-1, -1)
		var best_score := 999999

		for i in range(agvs.size()):
			var agv: Dictionary = agvs[i]
			if str(agv["state"]) != "idle":
				continue
			var pickup_info := _find_pickup_for_sku(agv["grid_pos"], sku)
			var p: Array[Vector2i] = pickup_info["path"]
			if p.is_empty():
				continue
			var ps_info := _find_best_pick_station(pickup_info["target"])
			if ps_info["cell"] == Vector2i(-1, -1):
				continue
			var score := p.size() + int(ps_info["score"])
			if pickup_info["shelf"] != Vector2i(-1, -1):
				score -= 4 # Strongly prefer shelf stock over inbound fallback
			if score < best_score:
				best_score = score
				best_agv_idx = i
				best_path = p
				best_shelf = pickup_info["shelf"]
				best_ib = pickup_info["inbound"]
				best_target = pickup_info["target"]
				best_ps = ps_info["cell"]

		if best_agv_idx != -1:
			var chosen: Dictionary = agvs[best_agv_idx]
			if best_shelf != Vector2i(-1, -1):
				if not grid.reserve_shelf_out(best_shelf, sku):
					continue
			elif best_ib != Vector2i(-1, -1):
				if not _reserve_inbound_out(best_ib, sku):
					continue
			pick_stations[best_ps]["reserved_in"] = int(pick_stations[best_ps]["reserved_in"]) + 1

			order["state"] = "to_pick"
			order["agv_id"] = int(chosen["id"])
			order["from_shelf"] = best_shelf != Vector2i(-1, -1)
			order["pick_station"] = best_ps
			chosen["state"] = "to_pickup"
			chosen["task_type"] = "order_to_pick"
			chosen["is_restock"] = false
			chosen["order_id"] = int(order["id"])
			chosen["pickup_shelf"] = best_shelf
			chosen["dock_cell"] = best_ib
			chosen["pick_station"] = best_ps
			chosen["target_cell"] = best_target
			chosen["path"] = best_path
			chosen["path_index"] = 1 if best_path.size() > 1 else 0

	# Priority 3: Restock shelves from Inbound Dock buffers (M1-1 + M1-3)
	var shelf_cap := get_building_capacity("shelf")
	for agv in agvs:
		if str(agv["state"]) != "idle":
			continue
		var plan := _find_restock_plan(agv["grid_pos"], shelf_cap)
		if plan.is_empty():
			continue
		var ib_cell: Vector2i = plan["inbound"]
		var shelf_cell: Vector2i = plan["shelf"]
		var sku: String = str(plan["sku"])
		var ib_path: Array[Vector2i] = plan["path"]
		if not _reserve_inbound_out(ib_cell, sku):
			continue
		if not grid.reserve_shelf_in(shelf_cell, shelf_cap):
			_release_inbound_out(ib_cell, sku)
			continue

		agv["state"] = "to_pickup"
		agv["task_type"] = "restock"
		agv["is_restock"] = true
		agv["order_id"] = -1
		agv["restock_sku"] = sku
		agv["pickup_shelf"] = shelf_cell
		agv["pick_station"] = Vector2i(-1, -1)
		agv["dock_cell"] = ib_cell
		agv["target_cell"] = ib_cell
		agv["path"] = ib_path
		agv["path_index"] = 1 if ib_path.size() > 1 else 0


func _find_best_pick_station(from_cell: Vector2i) -> Dictionary:
	var best_cell := Vector2i(-1, -1)
	var best_score := 999999
	var best_path: Array[Vector2i] = []
	for ps_cell_var in pick_stations.keys():
		var ps_cell: Vector2i = ps_cell_var
		if get_pick_station_free_slots(ps_cell) <= 0:
			continue
		var p := grid.find_path(from_cell, ps_cell)
		if p.is_empty():
			continue
		var st: Dictionary = pick_stations[ps_cell]
		var st_jobs: Array = st["jobs"]
		var load_penalty: int = (st_jobs.size() + int(st["reserved_in"])) * 3
		var score: int = p.size() + load_penalty
		if score < best_score:
			best_score = score
			best_cell = ps_cell
			best_path = p
	return {"cell": best_cell, "score": best_score, "path": best_path}


func _find_best_outbound_dock(from_cell: Vector2i, exclude_cell: Vector2i = Vector2i(-1, -1)) -> Dictionary:
	var best_cell := Vector2i(-1, -1)
	var best_score := 999999
	var best_path: Array[Vector2i] = []
	for ob_cell_var in outbound_docks.keys():
		var ob_cell: Vector2i = ob_cell_var
		if ob_cell == exclude_cell:
			continue
		var p := grid.find_path(from_cell, ob_cell)
		if p.is_empty():
			continue
		var dock: Dictionary = outbound_docks[ob_cell]
		var q_len: int = dock["queue"].size()
		var busy_pen := 3 if int(dock["active_agv_id"]) != -1 else 0
		var score := p.size() + q_len * 5 + busy_pen
		if score < best_score:
			best_score = score
			best_cell = ob_cell
			best_path = p
	return {"cell": best_cell, "score": best_score, "path": best_path}


func _find_pickup_for_sku(from_cell: Vector2i, sku: String) -> Dictionary:
	var best_path: Array[Vector2i] = []
	var best_shelf := Vector2i(-1, -1)
	var best_ib := Vector2i(-1, -1)
	var best_target := Vector2i(-1, -1)

	# 1. Check stocked shelves with unreserved matching SKU
	for shelf_cell_var in grid.shelf_stock.keys():
		var shelf_cell: Vector2i = shelf_cell_var
		if grid.get_shelf_available_sku_count(shelf_cell, sku) <= 0:
			continue
		var adj_cells := grid.get_adjacent_walkable(shelf_cell)
		for adj in adj_cells:
			var p := grid.find_path(from_cell, adj)
			if p.size() > 0 and (best_path.is_empty() or p.size() < best_path.size()):
				best_path = p
				best_shelf = shelf_cell
				best_target = adj

	if not best_path.is_empty():
		return {"path": best_path, "shelf": best_shelf, "inbound": Vector2i(-1, -1), "target": best_target}

	# 2. Fallback: pick from Inbound Dock buffer if it has an unreserved crate of this SKU
	var best_score := 999999
	for ib_cell_var in inbound_docks.keys():
		var ib_cell: Vector2i = ib_cell_var
		if _inbound_available_sku_count(ib_cell, sku) <= 0:
			continue
		var p := grid.find_path(from_cell, ib_cell)
		if p.is_empty():
			continue
		var dock: Dictionary = inbound_docks[ib_cell]
		var q_arr: Array = dock["queue"]
		var score: int = p.size() + q_arr.size() * 4 + (2 if int(dock["active_agv_id"]) != -1 else 0)
		if score < best_score:
			best_score = score
			best_path = p
			best_ib = ib_cell
			best_target = ib_cell

	return {"path": best_path, "shelf": Vector2i(-1, -1), "inbound": best_ib, "target": best_target}


func _find_restock_plan(from_cell: Vector2i, shelf_cap: int) -> Dictionary:
	var sku_counts := grid.get_sku_stock_counts()
	var best_plan: Dictionary = {}
	var best_score := 999999

	for ib_cell_var in inbound_docks.keys():
		var ib_cell: Vector2i = ib_cell_var
		var dock: Dictionary = inbound_docks[ib_cell]
		var stock: Array = dock["stock"]
		if stock.is_empty():
			continue
		var ib_path := grid.find_path(from_cell, ib_cell)
		if ib_path.is_empty():
			continue
		var q_arr: Array = dock["queue"]
		var dock_pen: int = q_arr.size() * 4 + (2 if int(dock["active_agv_id"]) != -1 else 0)

		# Collect unique available SKUs at this inbound dock
		var tried_skus: Dictionary = {}
		for s in stock:
			var sku := str(s)
			if tried_skus.has(sku):
				continue
			tried_skus[sku] = true
			if _inbound_available_sku_count(ib_cell, sku) <= 0:
				continue
			# Find best shelf with free slot accepting this SKU
			var shelf_cell := _find_best_restock_shelf_for_sku(ib_cell, sku, shelf_cap)
			if shelf_cell == Vector2i(-1, -1):
				continue
			var global_stock := int(sku_counts.get(sku, 0))
			var score: int = ib_path.size() + dock_pen + global_stock * 2
			if score < best_score:
				best_score = score
				best_plan = {
					"inbound": ib_cell,
					"shelf": shelf_cell,
					"sku": sku,
					"path": ib_path,
				}
	return best_plan


func _find_best_restock_shelf_for_sku(from_cell: Vector2i, sku: String, shelf_cap: int) -> Vector2i:
	var best_cell := Vector2i(-1, -1)
	var best_score := 999999
	for shelf_cell_var in grid.shelf_stock.keys():
		var shelf_cell: Vector2i = shelf_cell_var
		if grid.get_shelf_free_slots(shelf_cell, shelf_cap) <= 0:
			continue
		if not grid.shelf_accepts_sku(shelf_cell, sku):
			continue
		var adj := grid.get_adjacent_walkable(shelf_cell)
		if adj.is_empty():
			continue
		var items: Array = grid.shelf_stock[shelf_cell]
		var manhattan := absi(shelf_cell.x - from_cell.x) + absi(shelf_cell.y - from_cell.y)
		# Prefer emptier shelves and dedicated-filter shelves matching this SKU
		var flt_bonus := -6 if grid.get_shelf_filter(shelf_cell) == sku else 0
		var score := items.size() * 6 + manhattan + flt_bonus
		if score < best_score:
			best_score = score
			best_cell = shelf_cell
	return best_cell


# --- AGV Movement & Actions ---

func _update_agvs(dt: float) -> void:
	var agv_cfg: Dictionary = config.get("agv", {})
	var base_speed := float(agv_cfg.get("speed_cells_per_sec", 3.4)) * grid.cell_size
	var pickup_dur := float(agv_cfg.get("pickup_duration", 0.45))
	var drop_dur := float(agv_cfg.get("dropoff_duration", 0.35))

	for agv in agvs:
		var state := str(agv["state"])
		if state == "idle":
			continue

		if state == "waiting_dock":
			_update_waiting_dock_agv(agv, dt)
		elif state == "to_pickup" or state == "to_dropoff":
			var arrived := _advance_agv_along_path(agv, base_speed, dt)
			if arrived:
				var target: Vector2i = agv["target_cell"]
				if state == "to_pickup":
					if grid.get_tile(target) == WarehouseGrid.TileType.INBOUND:
						if _request_dock_service(agv, target, "inbound", "picking"):
							var dur := get_dock_service_duration("inbound")
							agv["state"] = "picking"
							agv["timer"] = dur
							agv["timer_max"] = dur
						else:
							agv["state"] = "waiting_dock"
							agv["wait_timer"] = 0.0
					else:
						agv["state"] = "picking"
						agv["timer"] = pickup_dur
						agv["timer_max"] = pickup_dur
				else:
					if grid.get_tile(target) == WarehouseGrid.TileType.OUTBOUND:
						if _request_dock_service(agv, target, "outbound", "dropping"):
							var dur := get_dock_service_duration("outbound")
							agv["state"] = "dropping"
							agv["timer"] = dur
							agv["timer_max"] = dur
						else:
							agv["state"] = "waiting_dock"
							agv["wait_timer"] = 0.0
					else:
						agv["state"] = "dropping"
						agv["timer"] = drop_dur
						agv["timer_max"] = drop_dur
		elif state == "picking":
			agv["timer"] = float(agv["timer"]) - dt
			if float(agv["timer"]) <= 0.0:
				_finish_pickup(agv)
		elif state == "dropping":
			agv["timer"] = float(agv["timer"]) - dt
			if float(agv["timer"]) <= 0.0:
				_finish_dropoff(agv)


func _update_waiting_dock_agv(agv: Dictionary, dt: float) -> void:
	var dock_cell: Vector2i = agv["dock_cell"]
	var kind := str(agv["dock_kind"])
	var docks := inbound_docks if kind == "inbound" else outbound_docks
	if not docks.has(dock_cell):
		_abort_agv_task(agv)
		return

	var dock: Dictionary = docks[dock_cell]
	if int(dock["active_agv_id"]) == int(agv["id"]):
		var dur := get_dock_service_duration(kind)
		agv["state"] = str(agv["next_action"])
		agv["timer"] = dur
		agv["timer_max"] = dur
		agv["wait_timer"] = 0.0
		return

	agv["wait_timer"] = float(agv["wait_timer"]) + dt
	# Congestion relief: if waiting > 1.2s at a busy dock and another dock is completely idle, switch!
	if float(agv["wait_timer"]) >= 1.2:
		if kind == "outbound":
			var alt := _find_best_outbound_dock(agv["grid_pos"], dock_cell)
			var alt_cell: Vector2i = alt["cell"]
			if alt_cell != Vector2i(-1, -1):
				var alt_dock: Dictionary = outbound_docks[alt_cell]
				if int(alt_dock["active_agv_id"]) == -1 and alt_dock["queue"].is_empty():
					_release_dock_claim(agv)
					agv["dock_cell"] = alt_cell
					agv["target_cell"] = alt_cell
					agv["path"] = alt["path"]
					agv["path_index"] = 1 if alt["path"].size() > 1 else 0
					agv["state"] = "to_dropoff"
					dock_queue_switches += 1
					return
		elif kind == "inbound" and str(agv["task_type"]) == "restock":
			var sku := str(agv["restock_sku"])
			for alt_cell_var in inbound_docks.keys():
				var alt_cell: Vector2i = alt_cell_var
				if alt_cell == dock_cell:
					continue
				var alt_dock: Dictionary = inbound_docks[alt_cell]
				if int(alt_dock["active_agv_id"]) == -1 and alt_dock["queue"].is_empty() and _inbound_available_sku_count(alt_cell, sku) > 0:
					var p := grid.find_path(agv["grid_pos"], alt_cell)
					if p.size() > 0:
						_release_dock_claim(agv)
						_release_inbound_out(dock_cell, sku)
						if _reserve_inbound_out(alt_cell, sku):
							agv["dock_cell"] = alt_cell
							agv["target_cell"] = alt_cell
							agv["path"] = p
							agv["path_index"] = 1 if p.size() > 1 else 0
							agv["state"] = "to_pickup"
							dock_queue_switches += 1
							return
						else:
							_reserve_inbound_out(dock_cell, sku)


func _advance_agv_along_path(agv: Dictionary, speed_px: float, dt: float) -> bool:
	var path: Array[Vector2i] = agv["path"]
	var idx := int(agv["path_index"])
	if path.is_empty() or idx >= path.size():
		return true

	var step_cell: Vector2i = path[idx]
	if not grid.is_walkable(step_cell):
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
	var tt := str(agv["task_type"])
	if str(agv["dock_kind"]) == "inbound":
		_release_dock_claim(agv)

	if tt == "restock":
		var ib_cell: Vector2i = agv["dock_cell"]
		var shelf_cell: Vector2i = agv["pickup_shelf"]
		var sku := str(agv["restock_sku"])
		if not _consume_reserved_inbound_item(ib_cell, sku):
			_abort_agv_task(agv)
			return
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
		agv["carrying_sku"] = sku
		agv["carrying_packed"] = false
		agv["target_cell"] = best_target
		agv["path"] = best_path
		agv["path_index"] = 1 if best_path.size() > 1 else 0
		agv["state"] = "to_dropoff"
		return

	if tt == "order_to_pick":
		var oidx := _find_order_index(int(agv["order_id"]))
		if oidx == -1:
			_abort_agv_task(agv, false)
			return
		var order: Dictionary = orders[oidx]
		var sku := str(order["sku"])
		var shelf_cell: Vector2i = agv["pickup_shelf"]
		var ib_cell: Vector2i = agv["dock_cell"]
		if shelf_cell != Vector2i(-1, -1):
			if not grid.consume_reserved_shelf_item(shelf_cell, sku):
				_abort_agv_task(agv)
				return
		elif ib_cell != Vector2i(-1, -1):
			if not _consume_reserved_inbound_item(ib_cell, sku):
				_abort_agv_task(agv)
				return

		var ps_cell: Vector2i = agv["pick_station"]
		if not pick_stations.has(ps_cell):
			_abort_agv_task(agv)
			return
		var p := grid.find_path(agv["grid_pos"], ps_cell)
		if p.is_empty():
			_abort_agv_task(agv)
			return

		order["state"] = "to_pack"
		agv["carrying_sku"] = sku
		agv["carrying_packed"] = false
		agv["target_cell"] = ps_cell
		agv["path"] = p
		agv["path_index"] = 1 if p.size() > 1 else 0
		agv["state"] = "to_dropoff"
		return

	if tt == "order_to_outbound":
		var oid := int(agv["order_id"])
		var oidx := _find_order_index(oid)
		if oidx == -1:
			_abort_agv_task(agv, false)
			return
		var order: Dictionary = orders[oidx]
		var sku := str(order["sku"])
		_remove_pick_station_job(oid)

		var ob_info := _find_best_outbound_dock(agv["grid_pos"])
		var best_ob: Vector2i = ob_info["cell"]
		var best_ob_path: Array[Vector2i] = ob_info["path"]
		if best_ob == Vector2i(-1, -1) or best_ob_path.is_empty():
			_abort_agv_task(agv)
			return

		order["state"] = "delivering"
		agv["carrying_sku"] = sku
		agv["carrying_packed"] = true
		agv["dock_cell"] = best_ob
		agv["target_cell"] = best_ob
		agv["path"] = best_ob_path
		agv["path_index"] = 1 if best_ob_path.size() > 1 else 0
		agv["state"] = "to_dropoff"
		return


func _finish_dropoff(agv: Dictionary) -> void:
	var tt := str(agv["task_type"])
	var finished_dock_cell: Vector2i = agv["dock_cell"]
	if str(agv["dock_kind"]) == "outbound":
		_release_dock_claim(agv)

	if tt == "restock":
		var shelf_cell: Vector2i = agv["pickup_shelf"]
		var sku := str(agv["carrying_sku"])
		grid.release_shelf_in(shelf_cell)
		if grid.add_shelf_item(shelf_cell, sku, get_building_capacity("shelf")):
			restocked_total += 1
		_reset_agv_to_idle(agv)
		return

	if tt == "order_to_pick":
		var oid := int(agv["order_id"])
		var ps_cell: Vector2i = agv["pick_station"]
		var sku := str(agv["carrying_sku"])
		if pick_stations.has(ps_cell):
			var st: Dictionary = pick_stations[ps_cell]
			st["reserved_in"] = maxi(0, int(st["reserved_in"]) - 1)
			var oidx := _find_order_index(oid)
			if oidx != -1:
				st["jobs"].append({
					"order_id": oid,
					"sku": sku,
					"progress": 0.0,
					"status": "packing",
					"pickup_agv_id": -1,
				})
				orders[oidx]["state"] = "packing"
				orders[oidx]["agv_id"] = -1
				orders[oidx]["pack_progress"] = 0.0
		_reset_agv_to_idle(agv)
		return

	if tt == "order_to_outbound":
		var oidx := _find_order_index(int(agv["order_id"]))
		if oidx != -1:
			var order: Dictionary = orders[oidx]
			var econ_cfg: Dictionary = config.get("economy", {})
			var reward := int(order["reward"])
			if bool(order["from_shelf"]):
				reward += int(econ_cfg.get("shelf_bonus", 12))
			reward += int(econ_cfg.get("pick_station_bonus", 10))

			gold += reward
			total_earned += reward
			completed_orders += 1
			if outbound_docks.has(finished_dock_cell):
				outbound_docks[finished_dock_cell]["dispatched_count"] = int(outbound_docks[finished_dock_cell]["dispatched_count"]) + 1
			orders.remove_at(oidx)
			events.append("deliver")
			_add_float_text(agv["world_pos"], "+%dG" % reward, Color(0.28, 0.94, 0.56))
		_reset_agv_to_idle(agv)
		return


func _reset_agv_to_idle(agv: Dictionary) -> void:
	agv["state"] = "idle"
	agv["task_type"] = ""
	agv["order_id"] = -1
	agv["carrying_sku"] = ""
	agv["carrying_packed"] = false
	agv["pickup_shelf"] = Vector2i(-1, -1)
	agv["pick_station"] = Vector2i(-1, -1)
	agv["dock_cell"] = Vector2i(-1, -1)
	agv["dock_kind"] = ""
	agv["next_action"] = ""
	agv["wait_timer"] = 0.0
	agv["is_restock"] = false
	agv["restock_sku"] = ""
	agv["path"] = _make_empty_path()
	agv["path_index"] = 0


func _abort_agv_task(agv: Dictionary, restore_order: bool = true) -> void:
	var tt := str(agv["task_type"])
	var oid := int(agv["order_id"])
	var carrying := str(agv["carrying_sku"])
	var shelf_cell: Vector2i = agv["pickup_shelf"]
	var ps_cell: Vector2i = agv["pick_station"]
	var dock_cell: Vector2i = agv["dock_cell"]

	_release_dock_claim(agv)

	if tt == "restock":
		if carrying == "":
			_release_inbound_out(dock_cell, str(agv["restock_sku"]))
		grid.release_shelf_in(shelf_cell)
	elif tt == "order_to_pick":
		var sku := carrying
		var oidx := _find_order_index(oid)
		if sku == "" and oidx != -1:
			sku = str(orders[oidx]["sku"])
		if carrying == "":
			if shelf_cell != Vector2i(-1, -1) and sku != "":
				grid.release_shelf_out(shelf_cell, sku)
			elif dock_cell != Vector2i(-1, -1) and sku != "":
				_release_inbound_out(dock_cell, sku)
		if pick_stations.has(ps_cell):
			pick_stations[ps_cell]["reserved_in"] = maxi(0, int(pick_stations[ps_cell]["reserved_in"]) - 1)
		if restore_order and oidx != -1:
			orders[oidx]["state"] = "pending"
			orders[oidx]["agv_id"] = -1
			orders[oidx]["pick_station"] = Vector2i(-1, -1)
	elif tt == "order_to_outbound":
		var oidx := _find_order_index(oid)
		if carrying == "":
			_clear_pick_job_pickup_agv(oid, int(agv["id"]))
			if restore_order and oidx != -1:
				orders[oidx]["state"] = "packed"
				orders[oidx]["agv_id"] = -1
		else:
			if restore_order and oidx != -1:
				orders[oidx]["state"] = "pending"
				orders[oidx]["agv_id"] = -1
				orders[oidx]["pick_station"] = Vector2i(-1, -1)
				orders[oidx]["pack_progress"] = 0.0

	_reset_agv_to_idle(agv)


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
		game_over_reason = "订单超时达到上限（%d/%d），仓库信誉归零。" % [timeouts, max_timeouts]
		events.append("gameover")
	elif gold < 0:
		game_over = true
		game_over_reason = "流动资金跌破零线（%dG），仓库资金链断裂破产。" % gold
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
