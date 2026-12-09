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
var chargers: Dictionary = {}        # Vector2i -> Dictionary (M1-5)
var float_texts: Array[Dictionary] = []
var events: Array[String] = []
var alerts: Array[String] = []

var max_dock_queue_seen: int = 0
var dock_queue_switches: int = 0
var scheduler_dispatches: int = 0
var urgent_dispatches: int = 0
var avoidance_yields: int = 0
var avoidance_repaths: int = 0
var avoidance_sidesteps: int = 0
var charges_completed_total: int = 0
var battery_depleted_alerts: int = 0

# M1-6: Gold economy & operating ledger
var ledger: Dictionary = {}
var ledger_entries: Array[Dictionary] = []
var upkeep_timer: float = 30.0
var upkeep_cycles_paid: int = 0

# M1-7: Operations analytics & flat traffic heatmap
var cell_traffic: PackedFloat32Array = PackedFloat32Array()
var max_cell_traffic: float = 1.0
var agv_busy_time: float = 0.0
var agv_total_time: float = 0.0
var shelf_picks_total: int = 0
var completed_order_times: Array[float] = []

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
	scheduler_dispatches = 0
	urgent_dispatches = 0
	avoidance_yields = 0
	avoidance_repaths = 0
	avoidance_sidesteps = 0
	charges_completed_total = 0
	battery_depleted_alerts = 0
	ledger = {
		"order_income": 0,
		"demolish_refund": 0,
		"build_expense": 0,
		"agv_expense": 0,
		"upkeep_expense": 0,
		"penalty_expense": 0,
	}
	ledger_entries.clear()
	upkeep_timer = float(econ_cfg.get("upkeep_interval_sec", 30.0))
	upkeep_cycles_paid = 0
	cell_traffic.resize(w * h)
	cell_traffic.fill(0.0)
	max_cell_traffic = 1.0
	agv_busy_time = 0.0
	agv_total_time = 0.0
	shelf_picks_total = 0
	completed_order_times.clear()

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
	chargers.clear()
	float_texts.clear()
	events.clear()
	alerts.clear()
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


func _register_charger(cell: Vector2i) -> void:
	chargers[cell] = {
		"cell": cell,
		"active_agv_id": -1,
		"reserved_agv_id": -1,
		"total_charges": 0,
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
		var cell := Vector2i(int(pt[0]), int(pt[1]))
		grid.set_tile(cell, WarehouseGrid.TileType.CHARGER)
		_register_charger(cell)

	for pt in layout.get("starter_agvs", []):
		_spawn_agv_at(Vector2i(int(pt[0]), int(pt[1])))


func _spawn_agv_at(cell: Vector2i) -> Dictionary:
	var bmax := get_agv_battery_max()
	var agv := {
		"id": _next_agv_id,
		"grid_pos": cell,
		"world_pos": grid.cell_to_world(cell),
		"heading": 0.0,
		"facing_x": 1.0,
		"state": "idle", # idle, to_pickup, picking, to_dropoff, dropping, waiting_dock, to_charger, charging, sidestep
		"task_type": "", # "", "order_to_pick", "order_to_outbound", "restock", "charge"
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
		# M1-4: Avoidance & smart dispatch state
		"reserved_cell": Vector2i(-1, -1),
		"yielding": false,
		"yield_timer": 0.0,
		"repath_cooldown": 0.0,
		"avoidance_bypass_timer": 0.0,
		"dispatch_tag": "",
		"priority": 10.0,
		# M1-5: Battery & charger state
		"battery": bmax,
		"battery_max": bmax,
		"charger_cell": Vector2i(-1, -1),
		"battery_depleted_alerted": false,
		"no_charger_alert_cooldown": 0.0,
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


func get_agv_battery_max() -> float:
	var agv_cfg: Dictionary = config.get("agv", {})
	return float(agv_cfg.get("battery_max", 100.0))


func get_low_battery_threshold() -> float:
	var agv_cfg: Dictionary = config.get("agv", {})
	return float(agv_cfg.get("low_battery_threshold", 28.0))


func get_resume_battery_threshold() -> float:
	var agv_cfg: Dictionary = config.get("agv", {})
	return float(agv_cfg.get("resume_battery_threshold", 95.0))


func get_charger_rate() -> float:
	return float(get_building_cfg("charger").get("charge_rate_per_sec", 22.0))


func get_scheduler_cfg() -> Dictionary:
	return config.get("scheduler", {})


func get_upkeep_interval() -> float:
	return float(config.get("economy", {}).get("upkeep_interval_sec", 30.0))


func get_bankruptcy_line() -> int:
	return int(config.get("economy", {}).get("bankruptcy_line", 0))


func get_projected_upkeep() -> int:
	var econ_cfg: Dictionary = config.get("economy", {})
	var base_cost := int(econ_cfg.get("facility_upkeep_base", 10))
	var agv_cost := int(econ_cfg.get("agv_upkeep_per_unit", 6)) * agvs.size()
	var build_cnt := grid.shelf_stock.size() + pick_stations.size() + chargers.size()
	var build_cost := int(econ_cfg.get("building_upkeep_per_unit", 1)) * build_cnt
	return base_cost + agv_cost + build_cost


func _record_ledger(category: String, signed_amount: int, label: String) -> void:
	var mag := absi(signed_amount)
	ledger[category] = int(ledger.get(category, 0)) + mag
	ledger_entries.append({
		"time": elapsed_time,
		"category": category,
		"amount": signed_amount,
		"label": label,
	})
	if ledger_entries.size() > 12:
		ledger_entries.remove_at(0)


func get_ledger_net_profit() -> int:
	var income := int(ledger.get("order_income", 0)) + int(ledger.get("demolish_refund", 0))
	var expense := int(ledger.get("build_expense", 0)) + int(ledger.get("agv_expense", 0)) + int(ledger.get("upkeep_expense", 0)) + int(ledger.get("penalty_expense", 0))
	return income - expense


func get_cell_traffic(cell: Vector2i) -> float:
	if not grid.in_bounds(cell):
		return 0.0
	var idx := cell.y * grid.width + cell.x
	if idx < 0 or idx >= cell_traffic.size():
		return 0.0
	return cell_traffic[idx]


func get_analytics_summary() -> Dictionary:
	# Rolling 60s orders/min if elapsed >= 60s, else extrapolated from elapsed time (clamped min 10s window)
	var opm := 0.0
	if elapsed_time >= 60.0:
		var cutoff := elapsed_time - 60.0
		var recent := 0
		for t in completed_order_times:
			if t >= cutoff:
				recent += 1
		opm = float(recent)
	elif elapsed_time > 1.0:
		opm = float(completed_orders) / (maxf(elapsed_time, 10.0) / 60.0)

	var util_pct := 0.0
	if agv_total_time > 0.01:
		util_pct = clampf((agv_busy_time / agv_total_time) * 100.0, 0.0, 100.0)

	var inv := get_total_inventory_summary()
	var shelf_cap_total := maxf(1.0, float(inv["capacity"]))
	var turnover := float(shelf_picks_total) / shelf_cap_total

	return {
		"orders_per_min": opm,
		"agv_utilization_pct": util_pct,
		"shelf_turnover": turnover,
		"shelf_picks_total": shelf_picks_total,
		"projected_upkeep": get_projected_upkeep(),
		"upkeep_countdown": maxf(0.0, upkeep_timer),
		"upkeep_cycles_paid": upkeep_cycles_paid,
		"net_profit": get_ledger_net_profit(),
		"ledger": ledger.duplicate(),
		"recent_entries": ledger_entries.duplicate(),
		"avoidance_yields": avoidance_yields,
		"avoidance_repaths": avoidance_repaths,
		"charges_completed": charges_completed_total,
		"max_cell_traffic": max_cell_traffic,
	}


func get_fleet_battery_summary() -> Dictionary:
	if agvs.is_empty():
		return {"avg_pct": 100, "min_pct": 100, "charging_count": 0, "low_count": 0, "depleted_count": 0}
	var sum_pct := 0.0
	var min_pct := 100.0
	var charging_n := 0
	var low_n := 0
	var depleted_n := 0
	var low_th := get_low_battery_threshold()
	for agv in agvs:
		var bmax := maxf(1.0, float(agv.get("battery_max", 100.0)))
		var bat := clampf(float(agv.get("battery", bmax)), 0.0, bmax)
		var pct := (bat / bmax) * 100.0
		sum_pct += pct
		if pct < min_pct:
			min_pct = pct
		if str(agv["state"]) == "charging":
			charging_n += 1
		if bat <= 0.01:
			depleted_n += 1
			low_n += 1
		elif bat <= low_th:
			low_n += 1
	return {
		"avg_pct": int(round(sum_pct / float(agvs.size()))),
		"min_pct": int(round(min_pct)),
		"charging_count": charging_n,
		"low_count": low_n,
		"depleted_count": depleted_n,
	}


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


func drain_alerts() -> Array[String]:
	var copy: Array[String] = []
	for al in alerts:
		copy.append(al)
	alerts.clear()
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
			var ch: Dictionary = chargers.get(cell, {})
			var active_id := int(ch.get("active_agv_id", -1))
			var res_id := int(ch.get("reserved_agv_id", -1))
			var total_c := int(ch.get("total_charges", 0))
			if active_id != -1:
				var a := _find_agv_by_id(active_id)
				var pct := int(round(float(a.get("battery", 0.0)) / maxf(1.0, float(a.get("battery_max", 100.0))) * 100.0)) if not a.is_empty() else 0
				detail = "充电中 AGV #%d (%d%%) · 速率 %.0f/秒 · 累计 %d 次" % [active_id, pct, get_charger_rate(), total_c]
			elif res_id != -1:
				detail = "已预约 AGV #%d 前往补能 · 累计 %d 次" % [res_id, total_c]
			else:
				detail = "空闲 · 速率 %.0f/秒 · 累计补能 %d 次" % [get_charger_rate(), total_c]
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
	# Append live AGV info if an AGV is currently on this cell
	for agv in agvs:
		if agv["grid_pos"] == cell:
			var pct := int(round(float(agv.get("battery", 100.0)) / maxf(1.0, float(agv.get("battery_max", 100.0))) * 100.0))
			var tag := str(agv.get("dispatch_tag", ""))
			if bool(agv.get("yielding", false)):
				tag = "让行中"
			elif str(agv["state"]) == "charging":
				tag = "充电中"
			elif float(agv.get("battery", 100.0)) <= 0.01:
				tag = "电量耗尽降速"
			var tag_txt := " [%s]" % tag if tag != "" else ""
			detail += " | AGV #%d 电量 %d%%%s" % [int(agv["id"]), pct, tag_txt]
			break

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
	_record_ledger("build_expense", -cost, "建造%s" % str(bcfg.get("name", building_key)))
	grid.set_tile(cell, tile_id)
	if tile_id == WarehouseGrid.TileType.PICK_STATION:
		_register_pick_station(cell)
	elif tile_id == WarehouseGrid.TileType.CHARGER:
		_register_charger(cell)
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
	elif tile_id == WarehouseGrid.TileType.CHARGER:
		for agv in agvs:
			if agv["charger_cell"] == cell:
				_abort_agv_task(agv)
		chargers.erase(cell)

	var bkey := _tile_id_to_building_key(tile_id)
	var cost := get_building_cost(bkey)
	var econ_cfg: Dictionary = config.get("economy", {})
	var ratio := float(econ_cfg.get("demolish_refund_ratio", 0.5))
	var refund := int(round(float(cost) * ratio))
	grid.set_tile(cell, WarehouseGrid.TileType.FLOOR)
	gold += refund
	_record_ledger("demolish_refund", refund, "拆除返还")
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
	_record_ledger("agv_expense", -cost, "购入 AGV")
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
	_prune_chargers()
	_update_pick_stations(dt)
	_update_orders(dt)
	if game_over:
		return

	_dispatch_tasks()
	_update_agvs(dt)
	_update_upkeep(dt)
	_update_traffic_heatmap(dt)
	_check_fail_conditions()


func _update_upkeep(dt: float) -> void:
	upkeep_timer -= dt
	if upkeep_timer <= 0.0:
		var interval := maxf(5.0, get_upkeep_interval())
		upkeep_timer += interval
		var upkeep := get_projected_upkeep()
		if upkeep > 0:
			gold -= upkeep
			upkeep_cycles_paid += 1
			_record_ledger("upkeep_expense", -upkeep, "周期维护（场地+%d车）" % agvs.size())
			_add_float_text(grid.get_world_size() * 0.5, "维护 -%dG" % upkeep, Color(0.98, 0.64, 0.34))


func _update_traffic_heatmap(dt: float) -> void:
	if cell_traffic.is_empty():
		return
	var decay := maxf(0.0, 1.0 - dt * 0.012)
	var peak := 1.0
	for i in range(cell_traffic.size()):
		var v := cell_traffic[i] * decay
		cell_traffic[i] = v
		if v > peak:
			peak = v
	max_cell_traffic = peak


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
	_record_ledger("penalty_expense", -penalty, "订单 #%d 超时罚款" % order_id)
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


# --- M1-5: Charger Management Helpers ---

func _prune_chargers() -> void:
	for cell_var in chargers.keys():
		var cell: Vector2i = cell_var
		var ch: Dictionary = chargers[cell]
		var active_id := int(ch.get("active_agv_id", -1))
		if active_id != -1:
			var a := _find_agv_by_id(active_id)
			if a.is_empty() or a["charger_cell"] != cell or str(a["state"]) != "charging":
				ch["active_agv_id"] = -1
		var res_id := int(ch.get("reserved_agv_id", -1))
		if res_id != -1:
			var ra := _find_agv_by_id(res_id)
			if ra.is_empty() or ra["charger_cell"] != cell or str(ra["state"]) != "to_charger":
				ch["reserved_agv_id"] = -1


func _release_charger_claim(agv: Dictionary) -> void:
	var aid := int(agv["id"])
	for ch_var in chargers.values():
		var ch: Dictionary = ch_var
		if int(ch.get("active_agv_id", -1)) == aid:
			ch["active_agv_id"] = -1
		if int(ch.get("reserved_agv_id", -1)) == aid:
			ch["reserved_agv_id"] = -1
	agv["charger_cell"] = Vector2i(-1, -1)


func _find_best_free_charger(from_cell: Vector2i) -> Dictionary:
	var best_cell := Vector2i(-1, -1)
	var best_path: Array[Vector2i] = []
	for cell_var in chargers.keys():
		var cell: Vector2i = cell_var
		var ch: Dictionary = chargers[cell]
		if int(ch.get("active_agv_id", -1)) != -1 or int(ch.get("reserved_agv_id", -1)) != -1:
			continue
		var p := grid.find_path(from_cell, cell)
		if p.size() > 0 and (best_path.is_empty() or p.size() < best_path.size()):
			best_path = p
			best_cell = cell
	return {"cell": best_cell, "path": best_path}


# --- M1-4 Smart Task Scheduler (Distance + Urgency Utility) & M1-5 Low-Battery Auto-Charge ---

func _compute_order_urgency(order: Dictionary, sched_cfg: Dictionary) -> Dictionary:
	var dl := maxf(1.0, float(order.get("deadline", 30.0)))
	var t_left := maxf(0.0, float(order.get("time_left", dl)))
	var ratio := clampf(1.0 - t_left / dl, 0.0, 1.0)
	var urgent_th := float(sched_cfg.get("urgent_threshold_sec", 12.0))
	var urgency_w := float(sched_cfg.get("urgency_weight", 22.0))
	var urgent_bonus := float(sched_cfg.get("urgent_bonus", 16.0))
	var is_urgent := t_left <= urgent_th or ratio >= 0.70
	var score := ratio * urgency_w + (urgent_bonus if is_urgent else 0.0)
	return {"score": score, "ratio": ratio, "urgent": is_urgent}


func _dispatch_tasks() -> void:
	var sched_cfg := get_scheduler_cfg()
	var dist_w := float(sched_cfg.get("distance_weight", 1.0))
	var packed_bonus := float(sched_cfg.get("packed_priority_bonus", 18.0))
	var restock_base := float(sched_cfg.get("restock_base_priority", 6.0))
	var low_bat_th := get_low_battery_threshold()

	# Step 0 (M1-5): Auto-dispatch low-battery idle AGVs to nearest free charger
	var available_agv_indices: Array[int] = []
	for i in range(agvs.size()):
		var agv: Dictionary = agvs[i]
		if str(agv["state"]) != "idle":
			continue
		var bat := float(agv.get("battery", 100.0))
		if bat <= low_bat_th:
			var ch_info := _find_best_free_charger(agv["grid_pos"])
			var c_cell: Vector2i = ch_info["cell"]
			var c_path: Array[Vector2i] = ch_info["path"]
			if c_cell != Vector2i(-1, -1) and c_path.size() > 0:
				chargers[c_cell]["reserved_agv_id"] = int(agv["id"])
				agv["state"] = "to_charger"
				agv["task_type"] = "charge"
				agv["charger_cell"] = c_cell
				agv["target_cell"] = c_cell
				agv["path"] = c_path
				agv["path_index"] = 1 if c_path.size() > 1 else 0
				agv["dispatch_tag"] = "充电"
				agv["priority"] = 260.0 + (low_bat_th - bat) * 3.0
				scheduler_dispatches += 1
				continue
			elif chargers.size() > 0:
				# Hold low-battery AGV briefly to wait for a busy charger rather than dying mid-route
				continue
			else:
				if bat <= 0.01 and float(agv.get("no_charger_alert_cooldown", 0.0)) <= 0.0:
					agv["no_charger_alert_cooldown"] = 8.0
					alerts.append("告警：仓库缺少充电桩，AGV #%d 电量耗尽！" % int(agv["id"]))
					events.append("low_battery")
		available_agv_indices.append(i)

	if available_agv_indices.is_empty():
		return

	var shelf_cap := get_building_capacity("shelf")
	var inv_summary := get_total_inventory_summary()
	var stock_ratio := float(inv_summary["stock"]) / maxf(1.0, float(inv_summary["capacity"]))
	var low_stock_bonus := (1.0 - stock_ratio) * 14.0

	# Step 1 (M1-4): Global utility matching over (idle AGV, task) pairs balancing distance & urgency
	var guard := 0
	while available_agv_indices.size() > 0 and guard < 64:
		guard += 1
		var best_choice: Dictionary = {}
		var best_utility := -999999.0

		for idx_pos in range(available_agv_indices.size()):
			var agv_idx := available_agv_indices[idx_pos]
			var agv: Dictionary = agvs[agv_idx]
			var from_cell: Vector2i = agv["grid_pos"]

			# Candidate Type A: Deliver already-packed parcels from Pick Station -> Outbound Dock
			for ps_cell_var in pick_stations.keys():
				var ps_cell: Vector2i = ps_cell_var
				var st: Dictionary = pick_stations[ps_cell]
				for job in st["jobs"]:
					if str(job["status"]) != "packed" or int(job["pickup_agv_id"]) != -1:
						continue
					var oidx := _find_order_index(int(job["order_id"]))
					if oidx == -1:
						continue
					var p := grid.find_path(from_cell, ps_cell)
					if p.is_empty():
						continue
					var order: Dictionary = orders[oidx]
					var urg := _compute_order_urgency(order, sched_cfg)
					var utility := 46.0 + packed_bonus + float(urg["score"]) - float(p.size()) * dist_w
					if utility > best_utility:
						best_utility = utility
						best_choice = {
							"kind": "order_to_outbound",
							"agv_idx": agv_idx,
							"idx_pos": idx_pos,
							"ps_cell": ps_cell,
							"job": job,
							"order": order,
							"path": p,
							"urgent": bool(urg["urgent"]),
							"urgency_score": float(urg["score"]),
						}

			# Candidate Type B: Pending orders (Shelf or Inbound fallback -> Pick Station)
			for order in orders:
				if str(order["state"]) != "pending":
					continue
				var sku := str(order["sku"])
				var pickup_info := _find_pickup_for_sku(from_cell, sku)
				var p: Array[Vector2i] = pickup_info["path"]
				if p.is_empty():
					continue
				var ps_info := _find_best_pick_station(pickup_info["target"])
				if ps_info["cell"] == Vector2i(-1, -1):
					continue
				var urg := _compute_order_urgency(order, sched_cfg)
				var from_shelf: bool = pickup_info["shelf"] != Vector2i(-1, -1)
				var travel_cost := float(p.size() + int(ps_info["score"])) * dist_w
				var shelf_pref := 4.5 if from_shelf else 0.0
				var utility := 40.0 + float(urg["score"]) + shelf_pref - travel_cost
				if utility > best_utility:
					best_utility = utility
					best_choice = {
						"kind": "order_to_pick",
						"agv_idx": agv_idx,
						"idx_pos": idx_pos,
						"order": order,
						"sku": sku,
						"path": p,
						"shelf": pickup_info["shelf"],
						"inbound": pickup_info["inbound"],
						"target": pickup_info["target"],
						"ps_cell": ps_info["cell"],
						"urgent": bool(urg["urgent"]),
						"urgency_score": float(urg["score"]),
					}

			# Candidate Type C: Restock shelves from Inbound Dock buffers
			var plan := _find_restock_plan(from_cell, shelf_cap)
			if not plan.is_empty():
				var r_score := float(plan.get("score", 10))
				var utility := restock_base + low_stock_bonus - r_score * dist_w
				if utility > best_utility:
					best_utility = utility
					best_choice = {
						"kind": "restock",
						"agv_idx": agv_idx,
						"idx_pos": idx_pos,
						"plan": plan,
						"urgent": false,
						"urgency_score": 0.0,
					}

		if best_choice.is_empty():
			break

		var chosen_idx := int(best_choice["agv_idx"])
		var chosen: Dictionary = agvs[chosen_idx]
		var kind := str(best_choice["kind"])
		var assigned := false

		if kind == "order_to_outbound":
			var ps_cell: Vector2i = best_choice["ps_cell"]
			var job: Dictionary = best_choice["job"]
			var order: Dictionary = best_choice["order"]
			var p: Array[Vector2i] = best_choice["path"]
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
			chosen["path"] = p
			chosen["path_index"] = 1 if p.size() > 1 else 0
			chosen["dispatch_tag"] = "急发运" if bool(best_choice["urgent"]) else "发运"
			chosen["priority"] = 240.0 + float(best_choice["urgency_score"])
			assigned = true
		elif kind == "order_to_pick":
			var order: Dictionary = best_choice["order"]
			var sku := str(best_choice["sku"])
			var best_shelf: Vector2i = best_choice["shelf"]
			var best_ib: Vector2i = best_choice["inbound"]
			var best_ps: Vector2i = best_choice["ps_cell"]
			var best_path: Array[Vector2i] = best_choice["path"]
			var ok_res := true
			if best_shelf != Vector2i(-1, -1):
				ok_res = grid.reserve_shelf_out(best_shelf, sku)
			elif best_ib != Vector2i(-1, -1):
				ok_res = _reserve_inbound_out(best_ib, sku)
			if ok_res:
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
				chosen["target_cell"] = best_choice["target"]
				chosen["path"] = best_path
				chosen["path_index"] = 1 if best_path.size() > 1 else 0
				chosen["dispatch_tag"] = "急单" if bool(best_choice["urgent"]) else "近距"
				chosen["priority"] = 210.0 + float(best_choice["urgency_score"])
				assigned = true
		elif kind == "restock":
			var plan: Dictionary = best_choice["plan"]
			var ib_cell: Vector2i = plan["inbound"]
			var shelf_cell: Vector2i = plan["shelf"]
			var sku: String = str(plan["sku"])
			var ib_path: Array[Vector2i] = plan["path"]
			if _reserve_inbound_out(ib_cell, sku):
				if grid.reserve_shelf_in(shelf_cell, shelf_cap):
					chosen["state"] = "to_pickup"
					chosen["task_type"] = "restock"
					chosen["is_restock"] = true
					chosen["order_id"] = -1
					chosen["restock_sku"] = sku
					chosen["pickup_shelf"] = shelf_cell
					chosen["pick_station"] = Vector2i(-1, -1)
					chosen["dock_cell"] = ib_cell
					chosen["target_cell"] = ib_cell
					chosen["path"] = ib_path
					chosen["path_index"] = 1 if ib_path.size() > 1 else 0
					chosen["dispatch_tag"] = "补货"
					chosen["priority"] = 120.0
					assigned = true
				else:
					_release_inbound_out(ib_cell, sku)

		available_agv_indices.remove_at(int(best_choice["idx_pos"]))
		if assigned:
			scheduler_dispatches += 1
			if bool(best_choice["urgent"]):
				urgent_dispatches += 1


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
					"score": score,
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


# --- M1-4 Path Avoidance & M1-5 Battery/Charging Movement Loop ---

func _get_agv_priority(agv: Dictionary) -> float:
	var state := str(agv["state"])
	var tt := str(agv["task_type"])
	var base := 10.0
	if state == "idle" or state == "sidestep":
		base = 10.0
	elif tt == "order_to_outbound" and bool(agv.get("carrying_packed", false)):
		base = 400.0
	elif tt == "order_to_pick" and str(agv["carrying_sku"]) != "":
		base = 320.0
	elif tt == "charge":
		base = 260.0 + maxf(0.0, 100.0 - float(agv.get("battery", 100.0)))
	elif tt == "order_to_outbound" or tt == "order_to_pick":
		base = 220.0
	elif tt == "restock":
		base = 120.0

	var oid := int(agv.get("order_id", -1))
	if oid != -1:
		var oidx := _find_order_index(oid)
		if oidx != -1:
			var urg := _compute_order_urgency(orders[oidx], get_scheduler_cfg())
			base += float(urg["score"]) * 2.0

	# Deterministic tie-breaker: lower AGV id wins right-of-way
	return base - float(int(agv["id"])) * 0.001


func _is_shared_station_cell(cell: Vector2i, agv: Dictionary) -> bool:
	if cell != agv["target_cell"]:
		return false
	var t := grid.get_tile(cell)
	return t == WarehouseGrid.TileType.INBOUND or t == WarehouseGrid.TileType.OUTBOUND or t == WarehouseGrid.TileType.PICK_STATION


func _find_blocking_agv(agv: Dictionary, step_cell: Vector2i) -> Dictionary:
	var my_id := int(agv["id"])
	var shared_dest := _is_shared_station_cell(step_cell, agv)
	for other in agvs:
		if int(other["id"]) == my_id:
			continue
		var occ: bool = (other["grid_pos"] == step_cell) or (other["reserved_cell"] == step_cell)
		if not occ:
			continue
		if shared_dest:
			var ost := str(other["state"])
			if ost == "picking" or ost == "dropping" or ost == "waiting_dock":
				continue
		return other
	return {}


func _is_head_on(agv: Dictionary, other: Dictionary, step_cell: Vector2i) -> bool:
	if other["grid_pos"] != step_cell:
		return false
	var ost := str(other["state"])
	if ost != "to_pickup" and ost != "to_dropoff" and ost != "to_charger" and ost != "sidestep":
		return false
	if other["reserved_cell"] == agv["grid_pos"]:
		return true
	var opath: Array[Vector2i] = other["path"]
	var oidx := int(other["path_index"])
	if oidx < opath.size() and opath[oidx] == agv["grid_pos"]:
		return true
	return false


func _collect_occupied_cells(exclude_agv_id: int) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for other in agvs:
		if int(other["id"]) == exclude_agv_id:
			continue
		var gp: Vector2i = other["grid_pos"]
		if not cells.has(gp):
			cells.append(gp)
		var rc: Vector2i = other["reserved_cell"]
		if rc != Vector2i(-1, -1) and not cells.has(rc):
			cells.append(rc)
	return cells


func _try_sidestep_agv(agv: Dictionary, avoid_cell: Vector2i) -> bool:
	var cur: Vector2i = agv["grid_pos"]
	var adj := grid.get_adjacent_walkable(cur)
	var best_side := Vector2i(-1, -1)
	var best_dist := 999999
	var tgt: Vector2i = agv["target_cell"]
	for cand in adj:
		if cand == avoid_cell:
			continue
		if not _find_blocking_agv(agv, cand).is_empty():
			continue
		var d := absi(cand.x - tgt.x) + absi(cand.y - tgt.y)
		if d < best_dist:
			best_dist = d
			best_side = cand
	if best_side == Vector2i(-1, -1):
		return false

	var st := str(agv["state"])
	if st == "idle":
		var spath: Array[Vector2i] = [cur, best_side]
		agv["state"] = "sidestep"
		agv["target_cell"] = best_side
		agv["path"] = spath
		agv["path_index"] = 1
		agv["reserved_cell"] = best_side
		agv["yielding"] = false
		agv["yield_timer"] = 0.0
		avoidance_sidesteps += 1
		return true

	# For a moving AGV, sidestep into best_side then continue to target_cell
	var occupied := _collect_occupied_cells(int(agv["id"]))
	var pen := float(get_scheduler_cfg().get("congestion_cell_penalty", 8.0))
	var tail := grid.find_path_avoiding(best_side, tgt, occupied, [], pen)
	if tail.is_empty():
		tail = grid.find_path(best_side, tgt)
	if tail.is_empty():
		return false
	var combined: Array[Vector2i] = [cur, best_side]
	for k in range(1, tail.size()):
		combined.append(tail[k])
	agv["path"] = combined
	agv["path_index"] = 1
	agv["reserved_cell"] = best_side
	agv["yielding"] = false
	agv["yield_timer"] = 0.0
	avoidance_sidesteps += 1
	avoidance_repaths += 1
	return true


func _drain_agv_battery(agv: Dictionary, rate_per_sec: float, dt: float) -> void:
	var bat := maxf(0.0, float(agv.get("battery", 100.0)) - rate_per_sec * dt)
	agv["battery"] = bat
	if bat <= 0.001 and not bool(agv.get("battery_depleted_alerted", false)):
		agv["battery_depleted_alerted"] = true
		battery_depleted_alerts += 1
		events.append("low_battery")
		alerts.append("告警：AGV #%d 电量耗尽已降速，请检查充电桩！" % int(agv["id"]))
		_add_float_text(agv["world_pos"], "电量耗尽!", Color(0.99, 0.34, 0.36))


func _update_agvs(dt: float) -> void:
	var agv_cfg: Dictionary = config.get("agv", {})
	var base_speed := float(agv_cfg.get("speed_cells_per_sec", 3.4)) * grid.cell_size
	var pickup_dur := float(agv_cfg.get("pickup_duration", 0.45))
	var drop_dur := float(agv_cfg.get("dropoff_duration", 0.35))
	var drain_move := float(agv_cfg.get("drain_move_per_sec", 2.2))
	var drain_carry := float(agv_cfg.get("drain_carry_per_sec", 3.6))
	var drain_idle := float(agv_cfg.get("drain_idle_per_sec", 0.15))
	var depleted_mult := float(agv_cfg.get("depleted_speed_multiplier", 0.38))
	var charge_rate := get_charger_rate()
	var resume_th := get_resume_battery_threshold()

	for agv in agvs:
		agv["no_charger_alert_cooldown"] = maxf(0.0, float(agv.get("no_charger_alert_cooldown", 0.0)) - dt)
		agv_total_time += dt
		var state := str(agv["state"])
		if state != "idle":
			agv_busy_time += dt
		if state == "idle":
			_drain_agv_battery(agv, drain_idle, dt)
			continue

		if state == "charging":
			var c_cell: Vector2i = agv["charger_cell"]
			if not chargers.has(c_cell):
				_abort_agv_task(agv)
				continue
			var bmax := maxf(1.0, float(agv.get("battery_max", 100.0)))
			var new_bat := minf(bmax, float(agv.get("battery", 0.0)) + charge_rate * dt)
			agv["battery"] = new_bat
			if new_bat > 10.0:
				agv["battery_depleted_alerted"] = false
			if new_bat >= resume_th or new_bat >= bmax - 0.01:
				chargers[c_cell]["total_charges"] = int(chargers[c_cell]["total_charges"]) + 1
				charges_completed_total += 1
				_add_float_text(agv["world_pos"], "满电", Color(0.32, 0.96, 0.64))
				_reset_agv_to_idle(agv)
			continue

		if state == "sidestep":
			var eff_spd := base_speed * (depleted_mult if float(agv.get("battery", 100.0)) <= 0.001 else 1.0)
			_drain_agv_battery(agv, drain_move, dt)
			var done_side := _advance_agv_along_path(agv, eff_spd, dt)
			if done_side:
				_reset_agv_to_idle(agv)
			continue

		if state == "to_charger":
			var eff_spd := base_speed * (depleted_mult if float(agv.get("battery", 100.0)) <= 0.001 else 1.0)
			_drain_agv_battery(agv, drain_move, dt)
			var arrived_ch := _advance_agv_along_path(agv, eff_spd, dt)
			if arrived_ch:
				var c_cell: Vector2i = agv["charger_cell"]
				if not chargers.has(c_cell):
					_abort_agv_task(agv)
				else:
					var ch: Dictionary = chargers[c_cell]
					if int(ch["active_agv_id"]) == -1 or int(ch["active_agv_id"]) == int(agv["id"]):
						ch["active_agv_id"] = int(agv["id"])
						ch["reserved_agv_id"] = -1
						agv["state"] = "charging"
						agv["reserved_cell"] = Vector2i(-1, -1)
						agv["yielding"] = false
						agv["yield_timer"] = 0.0
						events.append("charge")
					else:
						_reset_agv_to_idle(agv)
			continue

		if state == "waiting_dock":
			_drain_agv_battery(agv, drain_idle, dt)
			_update_waiting_dock_agv(agv, dt)
		elif state == "to_pickup" or state == "to_dropoff":
			var drain_rate := drain_carry if str(agv["carrying_sku"]) != "" else drain_move
			if not bool(agv.get("yielding", false)):
				_drain_agv_battery(agv, drain_rate, dt)
			else:
				_drain_agv_battery(agv, drain_idle, dt)
			var eff_speed := base_speed * (depleted_mult if float(agv.get("battery", 100.0)) <= 0.001 else 1.0)
			var arrived := _advance_agv_along_path(agv, eff_speed, dt)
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
			_drain_agv_battery(agv, drain_idle, dt)
			agv["timer"] = float(agv["timer"]) - dt
			if float(agv["timer"]) <= 0.0:
				_finish_pickup(agv)
		elif state == "dropping":
			_drain_agv_battery(agv, drain_idle, dt)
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
		agv["reserved_cell"] = Vector2i(-1, -1)
		agv["yielding"] = false
		agv["yield_timer"] = 0.0
		return true

	agv["repath_cooldown"] = maxf(0.0, float(agv.get("repath_cooldown", 0.0)) - dt)
	agv["avoidance_bypass_timer"] = maxf(0.0, float(agv.get("avoidance_bypass_timer", 0.0)) - dt)

	var step_cell: Vector2i = path[idx]
	if step_cell == agv["grid_pos"] and Vector2(agv["world_pos"]).distance_to(grid.cell_to_world(step_cell)) < 1.0:
		agv["path_index"] = idx + 1
		if int(agv["path_index"]) >= path.size():
			agv["reserved_cell"] = Vector2i(-1, -1)
			agv["yielding"] = false
			agv["yield_timer"] = 0.0
			return true
		idx = int(agv["path_index"])
		step_cell = path[idx]

	if not grid.is_walkable(step_cell):
		var target: Vector2i = agv["target_cell"]
		var new_path := grid.find_path(agv["grid_pos"], target)
		if new_path.is_empty():
			_abort_agv_task(agv)
			return false
		agv["path"] = new_path
		agv["path_index"] = 1 if new_path.size() > 1 else 0
		agv["reserved_cell"] = Vector2i(-1, -1)
		return false

	# M1-4: Multi-AGV cell reservation, right-of-way yielding & dynamic detour/sidestep
	if agv["reserved_cell"] != step_cell and float(agv["avoidance_bypass_timer"]) <= 0.0:
		var blocker := _find_blocking_agv(agv, step_cell)
		if not blocker.is_empty():
			var sched_cfg := get_scheduler_cfg()
			var repath_wait := float(sched_cfg.get("yield_repath_sec", 0.45))
			var max_wait := float(sched_cfg.get("yield_max_wait_sec", 1.4))
			var cong_pen := float(sched_cfg.get("congestion_cell_penalty", 8.0))

			if not bool(agv.get("yielding", false)):
				avoidance_yields += 1
			agv["yielding"] = true
			agv["yield_timer"] = float(agv.get("yield_timer", 0.0)) + dt

			var head_on := _is_head_on(agv, blocker, step_cell)
			var my_prio := _get_agv_priority(agv)
			var other_prio := _get_agv_priority(blocker)
			var blocker_idle := str(blocker["state"]) == "idle"
			var resolved := false

			# 1. Idle AGV blocking corridor -> nudge it aside
			if blocker_idle:
				if _try_sidestep_agv(blocker, agv["grid_pos"]):
					resolved = false # Wait one tick for blocker to vacate

			# 2. Head-on encounter: lower-priority AGV yields immediately via detour or sidestep
			if not resolved and head_on and my_prio < other_prio and float(agv["repath_cooldown"]) <= 0.0:
				var occupied := _collect_occupied_cells(int(agv["id"]))
				var detour := grid.find_path_avoiding(agv["grid_pos"], agv["target_cell"], occupied, [step_cell], cong_pen)
				if detour.size() > 1 and _find_blocking_agv(agv, detour[1]).is_empty():
					agv["path"] = detour
					agv["path_index"] = 1
					step_cell = detour[1]
					idx = 1
					path = detour
					agv["reserved_cell"] = step_cell
					agv["yielding"] = false
					agv["yield_timer"] = 0.0
					agv["repath_cooldown"] = 0.45
					avoidance_repaths += 1
					resolved = true
				elif _try_sidestep_agv(agv, step_cell):
					path = agv["path"]
					idx = int(agv["path_index"])
					step_cell = path[idx]
					agv["repath_cooldown"] = 0.45
					resolved = true

			# 3. Crossing/following congestion timeout -> try weighted detour repath
			if not resolved and float(agv["yield_timer"]) >= repath_wait and float(agv["repath_cooldown"]) <= 0.0:
				var occupied := _collect_occupied_cells(int(agv["id"]))
				var detour := grid.find_path_avoiding(agv["grid_pos"], agv["target_cell"], occupied, [step_cell], cong_pen)
				if detour.size() > 1 and _find_blocking_agv(agv, detour[1]).is_empty():
					agv["path"] = detour
					agv["path_index"] = 1
					step_cell = detour[1]
					idx = 1
					path = detour
					agv["reserved_cell"] = step_cell
					agv["yielding"] = false
					agv["yield_timer"] = 0.0
					agv["repath_cooldown"] = 0.50
					avoidance_repaths += 1
					resolved = true
				elif my_prio < other_prio and _try_sidestep_agv(agv, step_cell):
					path = agv["path"]
					idx = int(agv["path_index"])
					step_cell = path[idx]
					agv["repath_cooldown"] = 0.50
					resolved = true
				else:
					agv["repath_cooldown"] = 0.30

			# 4. Hard deadlock-breaker safety net (1-tile dead-end corridor with zero sidestep cells)
			if not resolved and float(agv["yield_timer"]) >= max_wait:
				agv["avoidance_bypass_timer"] = 0.85
				agv["yielding"] = false
				agv["yield_timer"] = 0.0
				agv["reserved_cell"] = step_cell
				resolved = true

			if not resolved:
				return false
		else:
			agv["reserved_cell"] = step_cell
			agv["yielding"] = false
			agv["yield_timer"] = 0.0

	var target_pos := grid.cell_to_world(step_cell)
	var current_pos: Vector2 = agv["world_pos"]
	var diff := target_pos - current_pos
	var dist := diff.length()
	var effective_spd := speed_px * (0.60 if float(agv["avoidance_bypass_timer"]) > 0.0 else 1.0)
	var move_dist := effective_spd * dt

	if dist > 0.001:
		agv["heading"] = diff.angle()
		if absf(diff.x) > 1.0:
			agv["facing_x"] = 1.0 if diff.x > 0.0 else -1.0

	if move_dist >= dist:
		agv["world_pos"] = target_pos
		agv["grid_pos"] = step_cell
		agv["reserved_cell"] = Vector2i(-1, -1)
		agv["path_index"] = idx + 1
		if grid.in_bounds(step_cell):
			var tidx := step_cell.y * grid.width + step_cell.x
			if tidx >= 0 and tidx < cell_traffic.size():
				cell_traffic[tidx] += 1.0
				if cell_traffic[tidx] > max_cell_traffic:
					max_cell_traffic = cell_traffic[tidx]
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
			shelf_picks_total += 1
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
			completed_order_times.append(elapsed_time)
			_record_ledger("order_income", reward, "订单 #%d 交付" % int(order["id"]))
			if outbound_docks.has(finished_dock_cell):
				outbound_docks[finished_dock_cell]["dispatched_count"] = int(outbound_docks[finished_dock_cell]["dispatched_count"]) + 1
			orders.remove_at(oidx)
			events.append("deliver")
			_add_float_text(agv["world_pos"], "+%dG" % reward, Color(0.28, 0.94, 0.56))
		_reset_agv_to_idle(agv)
		return


func _reset_agv_to_idle(agv: Dictionary) -> void:
	_release_charger_claim(agv)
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
	agv["reserved_cell"] = Vector2i(-1, -1)
	agv["yielding"] = false
	agv["yield_timer"] = 0.0
	agv["repath_cooldown"] = 0.0
	agv["avoidance_bypass_timer"] = 0.0
	agv["dispatch_tag"] = ""
	agv["priority"] = 10.0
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
	_release_charger_claim(agv)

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
		if state != "to_pickup" and state != "to_dropoff" and state != "to_charger":
			continue
		var target: Vector2i = agv["target_cell"]
		var new_path := grid.find_path(agv["grid_pos"], target)
		if new_path.is_empty():
			_abort_agv_task(agv)
		else:
			agv["path"] = new_path
			agv["path_index"] = 1 if new_path.size() > 1 else 0
			agv["reserved_cell"] = Vector2i(-1, -1)


func _check_fail_conditions() -> void:
	if game_over:
		return
	if timeouts >= max_timeouts:
		game_over = true
		game_over_reason = "订单超时达到上限（%d/%d），仓库信誉归零。" % [timeouts, max_timeouts]
		events.append("gameover")
	elif gold < get_bankruptcy_line():
		game_over = true
		game_over_reason = "流动资金跌破破产线（%dG < %dG），仓库资金链断裂破产。" % [gold, get_bankruptcy_line()]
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
