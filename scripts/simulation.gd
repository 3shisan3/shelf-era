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
var game_over_kind: String = "fail" # "fail" 或 "complete"（限时模式结算）
var paused: bool = false
var sim_speed: float = 1.0
var elapsed_time: float = 0.0

# M3-3: Dynamic difficulty & game modes
var game_mode: String = "standard"
var mode_name: String = "标准经营"
var time_limit_sec: float = 0.0
var remaining_time: float = 0.0

var agvs: Array[Dictionary] = []
var orders: Array[Dictionary] = []
var pick_stations: Dictionary = {}   # Vector2i -> Dictionary
var inbound_docks: Dictionary = {}   # Vector2i -> Dictionary
var outbound_docks: Dictionary = {}  # Vector2i -> Dictionary
var chargers: Dictionary = {}        # Vector2i -> Dictionary (M1-5)
var sorters: Dictionary = {}         # Vector2i -> Dictionary (M2-1)
var conveyor_items: Array[Dictionary] = [] # M2-1: flat list of items on conveyors/sorters
var conveyor_phase: float = 0.0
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
# M2-1 & M2-2 telemetry
var conveyor_moved_cells_total: int = 0
var conveyor_delivered_total: int = 0
var conveyor_routed_to_pick_total: int = 0
var conveyor_restocked_total: int = 0
var sorter_routed_total: int = 0
var conveyor_agv_pickups_total: int = 0
var heavy_batch_trips_total: int = 0

# M2-4: Equipment upgrades & warehouse expansion zones
var upgrade_levels: Dictionary = {}        # upgrade_id -> int
var expansion_zones: Array[Dictionary] = [] # [{id, name, cost, rect: Rect2i, desc, unlocked: bool}]
var upgrades_purchased_total: int = 0
var expansions_unlocked_total: int = 0
# M3-6: Static map obstacles (pillars / partition strips) rendered as concrete blocks
var static_obstacles: Array[Vector2i] = []
var static_obstacle_set: Dictionary = {}

# M2-5: Differentiated order telemetry
var orders_spawned_by_type: Dictionary = {}
var orders_completed_by_type: Dictionary = {}
var timeouts_by_type: Dictionary = {}
var early_bonuses_earned_total: int = 0

# M2-6: Peak promotion events & random operational conditions
var event_state: String = "idle" # "idle", "preview", "active"
var event_cooldown: float = 10.0
var current_event_id: String = ""
var current_event_cfg: Dictionary = {}
var event_timer: float = 0.0
var event_duration: float = 0.0
var event_orders_completed: int = 0
var event_timeouts_occurred: int = 0
var event_cycle_idx: int = 0
var maintenance_cells: Array[Vector2i] = []
var events_triggered_total: int = 0
var events_succeeded_total: int = 0
var event_bonus_earned_total: int = 0
var last_event_summary: String = ""

# M3-1: Tech tree research (4 branches, >=12 techs)
var tech_unlocked: Dictionary = {}         # tech_id -> true
var tech_researched_total: int = 0

# M3-2: Achievement telemetry (per-run; unlocked records persist via AchievementManager)
var no_timeout_streak: int = 0
var best_no_timeout_streak: int = 0
var peak_agv_utilization_pct: float = 0.0
var peak_gold: int = 0
var peak_agv_count: int = 0
var built_shelf_total: int = 0
var built_conveyor_total: int = 0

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
var _next_conveyor_item_id: int = 1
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
	_apply_mode_config()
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
	conveyor_moved_cells_total = 0
	conveyor_delivered_total = 0
	conveyor_routed_to_pick_total = 0
	conveyor_restocked_total = 0
	sorter_routed_total = 0
	conveyor_agv_pickups_total = 0
	heavy_batch_trips_total = 0
	conveyor_phase = 0.0
	upgrades_purchased_total = 0
	expansions_unlocked_total = 0
	static_obstacles.clear()
	static_obstacle_set.clear()
	upgrade_levels.clear()
	for uk in get_upgrade_order():
		upgrade_levels[uk] = 0
	expansion_zones.clear()
	orders_spawned_by_type.clear()
	orders_completed_by_type.clear()
	timeouts_by_type.clear()
	for ot in get_order_type_order():
		orders_spawned_by_type[ot] = 0
		orders_completed_by_type[ot] = 0
		timeouts_by_type[ot] = 0
	early_bonuses_earned_total = 0
	var ev_cfg: Dictionary = config.get("events", {})
	event_state = "idle"
	event_cooldown = float(ev_cfg.get("initial_delay_sec", 10.0))
	current_event_id = ""
	current_event_cfg = {}
	event_timer = 0.0
	event_duration = 0.0
	event_orders_completed = 0
	event_timeouts_occurred = 0
	event_cycle_idx = 0
	maintenance_cells.clear()
	events_triggered_total = 0
	events_succeeded_total = 0
	event_bonus_earned_total = 0
	last_event_summary = ""
	tech_unlocked.clear()
	tech_researched_total = 0
	no_timeout_streak = 0
	best_no_timeout_streak = 0
	peak_agv_utilization_pct = 0.0
	peak_gold = gold
	peak_agv_count = 0
	built_shelf_total = 0
	built_conveyor_total = 0
	ledger = {
		"order_income": 0,
		"event_income": 0,
		"demolish_refund": 0,
		"build_expense": 0,
		"upgrade_expense": 0,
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
	sorters.clear()
	conveyor_items.clear()
	float_texts.clear()
	events.clear()
	alerts.clear()
	_next_agv_id = 1
	_next_order_id = 1
	_next_conveyor_item_id = 1
	_rng.seed = 20261208

	_apply_initial_layout()

	var orders_cfg: Dictionary = config.get("orders", {})
	_order_spawn_timer = get_order_spawn_interval()
	var initial_count := int(orders_cfg.get("initial_count", 3))
	var init_types: Array = orders_cfg.get("initial_types", [])
	for i in range(initial_count):
		var forced := str(init_types[i]) if i < init_types.size() else ""
		_spawn_order(forced)

	_dispatch_tasks()


# --- M3-3: Game modes & dynamic difficulty curve ---

func get_difficulty_cfg() -> Dictionary:
	var cfg: Variant = config.get("difficulty", {})
	return cfg if typeof(cfg) == TYPE_DICTIONARY else {}


func get_mode_list() -> Array:
	var modes: Variant = get_difficulty_cfg().get("modes", [])
	return modes if typeof(modes) == TYPE_ARRAY else []


func get_mode_cfg(mode_id: String) -> Dictionary:
	for m in get_mode_list():
		if typeof(m) == TYPE_DICTIONARY and str(m.get("id", "")) == mode_id:
			return m
	return {}


func get_current_mode_cfg() -> Dictionary:
	var m := get_mode_cfg(game_mode)
	if m.is_empty() and not get_mode_list().is_empty():
		m = get_mode_list()[0]
	return m


func get_mode_name(mode_id: String) -> String:
	var m := get_mode_cfg(mode_id)
	return str(m.get("name", mode_id))


func get_current_mode_name() -> String:
	return mode_name


func start_mode(mode_id: String) -> Dictionary:
	var m := get_mode_cfg(mode_id)
	if m.is_empty():
		return {"ok": false, "reason": "未知游戏模式"}
	game_mode = str(m.get("id", mode_id))
	reset()
	return {"ok": true, "mode": game_mode, "name": mode_name}


func _apply_mode_config() -> void:
	var m := get_current_mode_cfg()
	if m.is_empty():
		game_mode = "standard"
		mode_name = "标准经营"
		time_limit_sec = 0.0
		remaining_time = 0.0
		game_over_kind = "fail"
		return
	game_mode = str(m.get("id", "standard"))
	mode_name = str(m.get("name", game_mode))
	gold = int(m.get("starting_gold", gold))
	max_timeouts = int(m.get("max_timeouts", max_timeouts))
	time_limit_sec = float(m.get("time_limit_sec", 0.0))
	remaining_time = time_limit_sec
	game_over_kind = "fail"


func get_day_length() -> float:
	return maxf(15.0, float(get_difficulty_cfg().get("day_length_sec", 60.0)))


func get_day_index() -> int:
	var max_day := maxi(2, int(get_difficulty_cfg().get("max_day", 12)))
	var d := 1 + int(floor(elapsed_time / get_day_length()))
	return clampi(d, 1, max_day)


func get_difficulty_progress() -> float:
	var growth := float(get_current_mode_cfg().get("difficulty_growth", 1.0))
	return float(get_day_index() - 1) * growth


func get_order_spawn_interval() -> float:
	var base := float(config.get("orders", {}).get("spawn_interval", 4.2))
	var mode_mult := float(get_current_mode_cfg().get("spawn_mult", 1.0))
	var decay := float(get_difficulty_cfg().get("spawn_decay_per_day", 0.90))
	return maxf(0.75, base * mode_mult * pow(decay, get_difficulty_progress()))


func get_order_max_active() -> int:
	var base := int(config.get("orders", {}).get("max_active", 6))
	var growth := float(get_difficulty_cfg().get("max_active_growth_per_day", 0.8))
	var cap := maxi(2, int(get_difficulty_cfg().get("max_active_cap", 14)))
	return mini(cap, base + int(floor(get_difficulty_progress() * growth)))


func get_complexity_mult() -> float:
	var growth := float(get_difficulty_cfg().get("complexity_growth_per_day", 0.16))
	return 1.0 + get_difficulty_progress() * growth


func get_mode_status() -> Dictionary:
	return {
		"id": game_mode,
		"name": mode_name,
		"day": get_day_index(),
		"time_limit": time_limit_sec,
		"remaining": remaining_time,
		"score": total_earned,
		"kind": game_over_kind,
	}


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
		"belt_feed_cd": 0.4,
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


func _register_sorter(cell: Vector2i, dir: int = 0, mode: String = "auto") -> void:
	sorters[cell] = {
		"cell": cell,
		"dir": dir & 3,
		"mode": mode if mode != "" else "auto",
		"routed_count": 0,
		"last_out_dir": dir & 3,
	}


func _apply_initial_layout() -> void:
	# M2-4: Lock adjacent warehouse expansion zones before placing starter buildings
	var raw_zones: Variant = config.get("expansion_zones", [])
	if typeof(raw_zones) == TYPE_ARRAY:
		for rz in raw_zones:
			if typeof(rz) != TYPE_DICTIONARY:
				continue
			var r: Array = rz.get("rect", [])
			if r.size() < 4:
				continue
			var rect := Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3]))
			expansion_zones.append({
				"id": str(rz.get("id", "")),
				"name": str(rz.get("name", "扩建区")),
				"cost": int(rz.get("cost", 180)),
				"rect": rect,
				"desc": str(rz.get("desc", "")),
				"unlocked": false,
			})
			for zy in range(rect.position.y, rect.position.y + rect.size.y):
				for zx in range(rect.position.x, rect.position.x + rect.size.x):
					var zcell := Vector2i(zx, zy)
					if grid.in_bounds(zcell):
						grid.set_tile(zcell, WarehouseGrid.TileType.LOCKED)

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

	for pt in layout.get("conveyors", []):
		var cell := Vector2i(int(pt[0]), int(pt[1]))
		var dir := int(pt[2]) if pt.size() >= 3 else 0
		grid.set_tile(cell, WarehouseGrid.TileType.CONVEYOR, dir)

	for pt in layout.get("sorters", []):
		var cell := Vector2i(int(pt[0]), int(pt[1]))
		var dir := int(pt[2]) if pt.size() >= 3 else 0
		var mode := str(pt[3]) if pt.size() >= 4 else "auto"
		grid.set_tile(cell, WarehouseGrid.TileType.SORTER, dir)
		_register_sorter(cell, dir, mode)

	static_obstacles.clear()
	static_obstacle_set.clear()
	for pt in layout.get("obstacles", []):
		var ocell := Vector2i(int(pt[0]), int(pt[1]))
		if grid.in_bounds(ocell) and grid.get_tile(ocell) == WarehouseGrid.TileType.FLOOR:
			grid.set_tile(ocell, WarehouseGrid.TileType.LOCKED)
			static_obstacles.append(ocell)
			static_obstacle_set[ocell] = true

	for pt in layout.get("starter_agvs", []):
		var cell := Vector2i(int(pt[0]), int(pt[1]))
		var t_id := str(pt[2]) if pt.size() >= 3 else get_default_agv_type()
		_spawn_agv_at(cell, t_id)


func _spawn_agv_at(cell: Vector2i, type_id: String = "") -> Dictionary:
	var resolved_type := type_id if type_id != "" else get_default_agv_type()
	var tcfg := get_agv_type_cfg(resolved_type)
	resolved_type = str(tcfg.get("id", "standard"))
	var bmax := get_agv_battery_max(resolved_type)
	var agv := {
		"id": _next_agv_id,
		"type": resolved_type,
		"name": str(tcfg.get("name", "标准搬运 AGV")),
		"short_name": str(tcfg.get("short_name", "标准车")),
		"carry_capacity": int(tcfg.get("carry_capacity", 1)),
		"sprite_key": str(tcfg.get("sprite_key", resolved_type)),
		"scale": float(tcfg.get("scale", 0.88)),
		"grid_pos": cell,
		"world_pos": grid.cell_to_world(cell),
		"heading": 0.0,
		"facing_x": 1.0,
		"state": "idle", # idle, to_pickup, picking, to_dropoff, dropping, waiting_dock, to_charger, charging, sidestep
		"task_type": "", # "", "order_to_pick", "order_to_outbound", "conveyor_to_outbound", "restock", "charge"
		"path": _make_empty_path(),
		"path_index": 0,
		"order_id": -1,
		"batch_order_ids": [], # M2-2: extra packed order IDs for multi-slot heavy carrier
		"carrying_sku": "",
		"carrying_packed": false,
		"cargo": [],           # M2-2: Array of {"sku": String, "packed": bool, "order_id": int}
		"pickup_shelf": Vector2i(-1, -1),
		"pickup_conveyor_item_id": -1, # M2-1: AGV-conveyor endpoint synergy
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
		"batch_restock_skus": [], # M2-2: multi-slot restock SKUs for heavy carrier
		"restock_from_conveyor": false,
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


func get_available_maps() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var raw: Variant = config.get("maps", [])
	if typeof(raw) == TYPE_ARRAY:
		for m in raw:
			if typeof(m) == TYPE_DICTIONARY:
				out.append(m)
	return out


func get_current_map_id() -> String:
	return str(config.get("map_id", "starter_warehouse"))


func get_current_map_name() -> String:
	return str(config.get("map_name", "小型创业仓"))


func switch_map(map_id: String) -> Dictionary:
	var maps := get_available_maps()
	var target_path := ""
	var target_name := ""
	for m in maps:
		if str(m.get("id", "")) == map_id:
			target_path = str(m.get("path", ""))
			target_name = str(m.get("name", map_id))
			break
	if target_path == "":
		return {"ok": false, "reason": "未找到地图：%s" % map_id}
	load_config(CONFIG_PATH, target_path)
	reset()
	return {
		"ok": true,
		"id": get_current_map_id(),
		"name": get_current_map_name() if get_current_map_name() != "" else target_name,
		"width": grid.width,
		"height": grid.height,
		"inbounds": inbound_docks.size(),
		"outbounds": outbound_docks.size(),
	}


func cycle_next_map() -> Dictionary:
	var maps := get_available_maps()
	if maps.is_empty():
		return {"ok": false, "reason": "无可用地图"}
	var cur_id := get_current_map_id()
	var cur_idx := 0
	for i in range(maps.size()):
		if str(maps[i].get("id", "")) == cur_id:
			cur_idx = i
			break
	var next_m: Dictionary = maps[(cur_idx + 1) % maps.size()]
	return switch_map(str(next_m.get("id", "starter_warehouse")))


func get_building_cfg(building_key: String) -> Dictionary:
	var buildings: Dictionary = config.get("buildings", {})
	return buildings.get(building_key, {})


func get_building_cost(building_key: String) -> int:
	return int(get_building_cfg(building_key).get("cost", 0))


func get_building_capacity(building_key: String) -> int:
	var fallback := 4
	if building_key == "pick_station":
		fallback = 3
	elif building_key == "conveyor" or building_key == "sorter":
		fallback = 2
	elif building_key == "outbound" or building_key == "charger":
		fallback = 1
	var base_cap := int(get_building_cfg(building_key).get("capacity", fallback))
	if building_key == "shelf":
		var lv := get_upgrade_level("shelf_capacity")
		var bonus := int(get_upgrade_cfg("shelf_capacity").get("bonus_slots_per_level", 2))
		return base_cap + lv * bonus + int(get_tech_effect("shelf_slots"))
	if building_key == "pick_station":
		var lv := get_upgrade_level("pick_speed")
		var from_lv := int(get_upgrade_cfg("pick_speed").get("extra_slots_from_level", 2))
		if lv >= from_lv:
			return base_cap + (lv - from_lv + 1)
	return base_cap


func get_conveyor_speed(tile_type: int = WarehouseGrid.TileType.CONVEYOR) -> float:
	var base := 1.85
	if tile_type == WarehouseGrid.TileType.SORTER:
		base = float(get_building_cfg("sorter").get("belt_speed_cells_per_sec", 2.2))
	else:
		base = float(get_building_cfg("conveyor").get("belt_speed_cells_per_sec", 1.85))
	return base * (1.0 + get_tech_effect("belt_speed_mult"))


func get_pick_pack_speed_mult() -> float:
	var lv := get_upgrade_level("pick_speed")
	var step := float(get_upgrade_cfg("pick_speed").get("speed_bonus_per_level", 0.25))
	return (1.0 + float(lv) * step) * (1.0 + get_tech_effect("pack_speed_mult"))


func get_pick_pack_duration() -> float:
	var base_dur := float(get_building_cfg("pick_station").get("pack_duration", 2.2))
	return maxf(0.35, base_dur / get_pick_pack_speed_mult())


func get_agv_speed_mult() -> float:
	var lv := get_upgrade_level("agv_speed")
	var step := float(get_upgrade_cfg("agv_speed").get("speed_bonus_per_level", 0.15))
	return (1.0 + float(lv) * step) * (1.0 + get_tech_effect("agv_speed_mult"))


func get_agv_battery_mult() -> float:
	var lv := get_upgrade_level("agv_battery")
	var step := float(get_upgrade_cfg("agv_battery").get("battery_bonus_per_level", 0.25))
	return (1.0 + float(lv) * step) * (1.0 + get_tech_effect("battery_mult"))


func get_charger_rate_mult() -> float:
	var lv := get_upgrade_level("agv_battery")
	var step := float(get_upgrade_cfg("agv_battery").get("charge_rate_bonus_per_level", 0.20))
	return (1.0 + float(lv) * step) * (1.0 + get_tech_effect("charge_mult"))


func get_inbound_replenish_interval() -> float:
	return float(get_building_cfg("inbound").get("replenish_interval", 2.8))


func get_dock_service_duration(kind: String) -> float:
	if kind == "inbound":
		return float(get_building_cfg("inbound").get("service_duration", 0.55))
	return float(get_building_cfg("outbound").get("service_duration", 0.70))


func get_default_agv_type() -> String:
	return str(config.get("agv_default_type", "standard"))


func get_agv_type_order() -> Array[String]:
	var out: Array[String] = []
	var raw: Variant = config.get("agv_type_order", [])
	if typeof(raw) == TYPE_ARRAY:
		for k in raw:
			out.append(str(k))
	if out.is_empty():
		out.append("standard")
	return out


func get_agv_type_cfg(type_id: String = "") -> Dictionary:
	var types: Dictionary = config.get("agv_types", {})
	var key := type_id if type_id != "" else get_default_agv_type()
	if types.has(key):
		return types[key]
	if types.has("standard"):
		return types["standard"]
	return config.get("agv", {})


func get_agv_type_counts() -> Dictionary:
	var counts: Dictionary = {}
	for tk in get_agv_type_order():
		counts[tk] = 0
	for agv in agvs:
		var tk := str(agv.get("type", "standard"))
		counts[tk] = int(counts.get(tk, 0)) + 1
	return counts


func get_agv_cost(type_id: String = "") -> int:
	return int(get_agv_type_cfg(type_id).get("cost", 100))


func get_agv_max_count() -> int:
	return int(config.get("agv_max_count", config.get("agv", {}).get("max_count", 24)))


func get_agv_battery_max(type_id: String = "") -> float:
	return float(get_agv_type_cfg(type_id).get("battery_max", 100.0)) * get_agv_battery_mult()


func get_low_battery_threshold(type_id: String = "") -> float:
	return float(get_agv_type_cfg(type_id).get("low_battery_threshold", 28.0)) * get_agv_battery_mult()


func get_resume_battery_threshold(type_id: String = "") -> float:
	return float(get_agv_type_cfg(type_id).get("resume_battery_threshold", 95.0)) * get_agv_battery_mult()


func get_charger_rate() -> float:
	return float(get_building_cfg("charger").get("charge_rate_per_sec", 22.0)) * get_charger_rate_mult()


# --- M2-4: Equipment Upgrades & Warehouse Expansion API ---

func get_upgrade_order() -> Array[String]:
	var out: Array[String] = []
	var raw: Variant = config.get("upgrade_order", [])
	if typeof(raw) == TYPE_ARRAY:
		for k in raw:
			out.append(str(k))
	return out


func get_upgrade_cfg(upgrade_id: String) -> Dictionary:
	var upgs: Dictionary = config.get("upgrades", {})
	return upgs.get(upgrade_id, {})


func get_upgrade_level(upgrade_id: String) -> int:
	return int(upgrade_levels.get(upgrade_id, 0))


func get_upgrade_max_level(upgrade_id: String) -> int:
	return int(get_upgrade_cfg(upgrade_id).get("max_level", 3))


func get_upgrade_next_cost(upgrade_id: String) -> int:
	var ucfg := get_upgrade_cfg(upgrade_id)
	if ucfg.is_empty():
		return 0
	var lv := get_upgrade_level(upgrade_id)
	var max_lv := int(ucfg.get("max_level", 3))
	if lv >= max_lv:
		return 0
	var costs: Array = ucfg.get("costs", [120, 240, 360])
	if lv < costs.size():
		return int(costs[lv])
	return int(costs[costs.size() - 1]) if costs.size() > 0 else 120


func get_upgrade_effect_summary(upgrade_id: String) -> String:
	var lv := get_upgrade_level(upgrade_id)
	var max_lv := get_upgrade_max_level(upgrade_id)
	match upgrade_id:
		"shelf_capacity":
			var cur := get_building_capacity("shelf")
			if lv >= max_lv:
				return "当前 %d 格/架（已满级）" % cur
			var step := int(get_upgrade_cfg(upgrade_id).get("bonus_slots_per_level", 2))
			return "%d → %d 格/架" % [cur, cur + step]
		"pick_speed":
			var cur_m := get_pick_pack_speed_mult()
			var cur_s := get_building_capacity("pick_station")
			if lv >= max_lv:
				return "速率 %.2fx · %d工位（满级）" % [cur_m, cur_s]
			var step := float(get_upgrade_cfg(upgrade_id).get("speed_bonus_per_level", 0.25))
			var next_s := cur_s + (1 if (lv + 1) >= int(get_upgrade_cfg(upgrade_id).get("extra_slots_from_level", 2)) else 0)
			return "%.2fx → %.2fx（%d工位）" % [cur_m, cur_m + step, next_s]
		"agv_speed":
			var cur_m := get_agv_speed_mult()
			if lv >= max_lv:
				return "车速 %.2fx（已满级）" % cur_m
			var step := float(get_upgrade_cfg(upgrade_id).get("speed_bonus_per_level", 0.15))
			return "车速 %.2fx → %.2fx" % [cur_m, cur_m + step]
		"agv_battery":
			var cur_b := get_agv_battery_mult()
			var cur_c := get_charger_rate_mult()
			if lv >= max_lv:
				return "电量 %.2fx · 充%.2fx（满级）" % [cur_b, cur_c]
			var sb := float(get_upgrade_cfg(upgrade_id).get("battery_bonus_per_level", 0.25))
			var sc := float(get_upgrade_cfg(upgrade_id).get("charge_rate_bonus_per_level", 0.20))
			return "电%.2fx→%.2fx · 充%.2fx" % [cur_b, cur_b + sb, cur_c + sc]
		_:
			return "Lv.%d/%d" % [lv, max_lv]


func can_buy_upgrade(upgrade_id: String) -> Dictionary:
	if game_over:
		return {"ok": false, "reason": "本局已结束"}
	var ucfg := get_upgrade_cfg(upgrade_id)
	if ucfg.is_empty():
		return {"ok": false, "reason": "未知升级项"}
	var lv := get_upgrade_level(upgrade_id)
	var max_lv := int(ucfg.get("max_level", 3))
	if lv >= max_lv:
		return {"ok": false, "reason": "该设备升级已满级"}
	var cost := get_upgrade_next_cost(upgrade_id)
	if gold < cost:
		return {"ok": false, "reason": "金币不足（需 %dG）" % cost}
	return {"ok": true, "reason": "", "cost": cost, "next_level": lv + 1}


func try_buy_upgrade(upgrade_id: String) -> Dictionary:
	var check := can_buy_upgrade(upgrade_id)
	if not bool(check["ok"]):
		return check
	var ucfg := get_upgrade_cfg(upgrade_id)
	var cost := int(check["cost"])
	var next_lv := int(check["next_level"])
	gold -= cost
	upgrade_levels[upgrade_id] = next_lv
	upgrades_purchased_total += 1
	_record_ledger("upgrade_expense", -cost, "升级%s Lv.%d" % [str(ucfg.get("short_name", upgrade_id)), next_lv])
	if upgrade_id == "agv_battery":
		for agv in agvs:
			var old_max := float(agv.get("battery_max", 100.0))
			var new_max := get_agv_battery_max(str(agv.get("type", "standard")))
			agv["battery_max"] = new_max
			agv["battery"] = minf(new_max, float(agv.get("battery", old_max)) + maxf(0.0, new_max - old_max))
	events.append("upgrade")
	_add_float_text(grid.get_world_size() * 0.5, "%s Lv.%d -%dG" % [str(ucfg.get("short_name", upgrade_id)), next_lv, cost], Color(0.45, 0.92, 1.0))
	_dispatch_tasks()
	return {"ok": true, "reason": "", "level": next_lv, "cost": cost, "name": str(ucfg.get("name", upgrade_id))}


func get_expansion_zone_at_cell(cell: Vector2i) -> Dictionary:
	for z in expansion_zones:
		var r: Rect2i = z["rect"]
		if r.has_point(cell):
			return z
	return {}


func get_expansion_cost(zone_id: String) -> int:
	for z in expansion_zones:
		if str(z["id"]) == zone_id:
			var disc := clampf(get_tech_effect("expand_discount"), 0.0, 0.8)
			return maxi(1, int(round(float(z["cost"]) * (1.0 - disc))))
	return 0


func can_unlock_expansion(zone_id: String) -> Dictionary:
	if game_over:
		return {"ok": false, "reason": "本局已结束"}
	for z in expansion_zones:
		if str(z["id"]) == zone_id:
			if bool(z["unlocked"]):
				return {"ok": false, "reason": "该扩建区已解锁"}
			var cost := get_expansion_cost(zone_id)
			if gold < cost:
				return {"ok": false, "reason": "金币不足（需 %dG）" % cost}
			return {"ok": true, "reason": "", "cost": cost, "zone": z}
	return {"ok": false, "reason": "未找到扩建区域"}


func try_unlock_expansion(zone_id: String) -> Dictionary:
	var check := can_unlock_expansion(zone_id)
	if not bool(check["ok"]):
		return check
	var z: Dictionary = check["zone"]
	var cost := int(check["cost"])
	var r: Rect2i = z["rect"]
	gold -= cost
	z["unlocked"] = true
	expansions_unlocked_total += 1
	var unlocked_cells := 0
	for zy in range(r.position.y, r.position.y + r.size.y):
		for zx in range(r.position.x, r.position.x + r.size.x):
			var c := Vector2i(zx, zy)
			if grid.in_bounds(c) and grid.get_tile(c) == WarehouseGrid.TileType.LOCKED:
				grid.set_tile(c, WarehouseGrid.TileType.FLOOR)
				unlocked_cells += 1
	_record_ledger("upgrade_expense", -cost, "解锁%s" % str(z["name"]))
	events.append("upgrade")
	var center_cell := Vector2i(r.position.x + r.size.x / 2, r.position.y + r.size.y / 2)
	_add_float_text(grid.cell_to_world(center_cell), "已解锁 %s -%dG" % [str(z["name"]), cost], Color(0.35, 0.96, 0.68))
	return {"ok": true, "reason": "", "cost": cost, "cells": unlocked_cells, "name": str(z["name"])}


# --- M3-1: Tech Tree Research API ---

func get_tech_branches() -> Array:
	var tech_cfg: Dictionary = config.get("tech", {})
	var raw: Variant = tech_cfg.get("branches", [])
	return raw if typeof(raw) == TYPE_ARRAY else []


func get_branch_tech_ids(branch_id: String) -> Array[String]:
	var out: Array[String] = []
	for t in config.get("tech", {}).get("techs", []):
		if typeof(t) == TYPE_DICTIONARY and str(t.get("branch", "")) == branch_id:
			out.append(str(t.get("id", "")))
	return out


func get_tech_entry(tech_id: String) -> Dictionary:
	for t in config.get("tech", {}).get("techs", []):
		if typeof(t) == TYPE_DICTIONARY and str(t.get("id", "")) == tech_id:
			return t
	return {}


func is_tech_unlocked(tech_id: String) -> bool:
	return bool(tech_unlocked.get(tech_id, false))


func get_tech_effect(key: String) -> float:
	var total := 0.0
	for tid in tech_unlocked.keys():
		if not bool(tech_unlocked[tid]):
			continue
		var eff: Dictionary = get_tech_entry(str(tid)).get("effects", {})
		total += float(eff.get(key, 0.0))
	return total


func can_research_tech(tech_id: String) -> Dictionary:
	if game_over:
		return {"ok": false, "reason": "本局已结束"}
	var t: Dictionary = get_tech_entry(tech_id)
	if t.is_empty():
		return {"ok": false, "reason": "未知科技"}
	if is_tech_unlocked(tech_id):
		return {"ok": false, "reason": "该科技已研发"}
	var req := str(t.get("requires", ""))
	if req != "" and not is_tech_unlocked(req):
		var rname := str(get_tech_entry(req).get("name", req))
		return {"ok": false, "reason": "需先研发「%s」" % rname}
	var cost := int(t.get("cost", 0))
	if gold < cost:
		return {"ok": false, "reason": "金币不足（需 %dG）" % cost}
	return {"ok": true, "reason": "", "cost": cost}


func try_research_tech(tech_id: String) -> Dictionary:
	var check := can_research_tech(tech_id)
	if not bool(check["ok"]):
		return check
	var t: Dictionary = get_tech_entry(tech_id)
	var cost := int(check["cost"])
	gold -= cost
	tech_unlocked[tech_id] = true
	tech_researched_total += 1
	_record_ledger("upgrade_expense", -cost, "研发%s" % str(t.get("name", tech_id)))
	if tech_id == "dense_cell" or tech_id == "fast_charge":
		for agv in agvs:
			var new_max := get_agv_battery_max(str(agv.get("type", "standard")))
			agv["battery_max"] = new_max
			agv["battery"] = minf(new_max, float(agv.get("battery", new_max)))
	events.append("upgrade")
	_add_float_text(grid.get_world_size() * 0.5, "研发完成：%s -%dG" % [str(t.get("name", tech_id)), cost], Color(0.66, 0.86, 1.0))
	_dispatch_tasks()
	return {"ok": true, "reason": "", "cost": cost, "name": str(t.get("name", tech_id))}


# --- M2-5: Order Types Helpers ---

func get_order_type_order() -> Array[String]:
	var out: Array[String] = []
	var raw: Variant = config.get("orders", {}).get("type_order", ["normal", "express", "bulk", "fragile"])
	if typeof(raw) == TYPE_ARRAY:
		for k in raw:
			out.append(str(k))
	if out.is_empty():
		out = ["normal", "express", "bulk", "fragile"]
	return out


func get_order_type_cfg(type_id: String) -> Dictionary:
	var types: Dictionary = config.get("orders", {}).get("types", {})
	if types.has(type_id):
		return types[type_id]
	if types.has("normal"):
		return types["normal"]
	return {"id": "normal", "name": "普通件", "badge": "普通", "color": "#38bdf8", "icon": "ico_list", "reverse": false, "weight": 44, "quantity": 1, "deadline_mult": 1.0, "reward_mult": 1.0, "penalty_mult": 1.0, "pack_time_mult": 1.0, "agv_speed_mult": 1.0, "early_bonus_ratio": 0.0, "early_threshold_ratio": 0.35, "priority_bonus": 0.0}


func get_order_type_color(type_id: String) -> Color:
	var cstr := str(get_order_type_cfg(type_id).get("color", "#38bdf8"))
	return Color.from_string(cstr, Color.SKY_BLUE)


func _order_qty_pending(order: Dictionary) -> int:
	if order.has("qty_pending"):
		return int(order["qty_pending"])
	return 1 if str(order.get("state", "")) == "pending" else 0


# --- M2-6: Peak Events Status Helper ---

func get_event_status() -> Dictionary:
	return {
		"state": event_state,
		"event_id": current_event_id,
		"cfg": current_event_cfg,
		"timer": maxf(0.0, event_timer),
		"duration": maxf(1.0, event_duration),
		"cooldown": maxf(0.0, event_cooldown),
		"orders_completed": event_orders_completed,
		"target_orders": int(current_event_cfg.get("target_orders", 0)),
		"timeouts_occurred": event_timeouts_occurred,
		"require_zero_timeouts": bool(current_event_cfg.get("require_zero_timeouts", false)),
		"bonus_gold": int(current_event_cfg.get("completion_bonus_gold", 0)),
		"maintenance_cells": maintenance_cells,
		"last_summary": last_event_summary,
	}


func get_scheduler_cfg() -> Dictionary:
	return config.get("scheduler", {})


func get_upkeep_interval() -> float:
	return float(config.get("economy", {}).get("upkeep_interval_sec", 30.0))


func get_bankruptcy_line() -> int:
	return int(config.get("economy", {}).get("bankruptcy_line", 0))


func get_projected_upkeep() -> int:
	var econ_cfg: Dictionary = config.get("economy", {})
	var base_cost := int(econ_cfg.get("facility_upkeep_base", 10))
	var agv_cost := 0
	var default_agv_upkeep := int(econ_cfg.get("agv_upkeep_per_unit", 6))
	for agv in agvs:
		var tcfg := get_agv_type_cfg(str(agv.get("type", "standard")))
		agv_cost += int(tcfg.get("upkeep_cost", default_agv_upkeep))
	var build_cnt := grid.shelf_stock.size() + pick_stations.size() + chargers.size() + sorters.size()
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
	var income := int(ledger.get("order_income", 0)) + int(ledger.get("event_income", 0)) + int(ledger.get("demolish_refund", 0))
	var expense := int(ledger.get("build_expense", 0)) + int(ledger.get("upgrade_expense", 0)) + int(ledger.get("agv_expense", 0)) + int(ledger.get("upkeep_expense", 0)) + int(ledger.get("penalty_expense", 0))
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
		"conveyor_items_active": conveyor_items.size(),
		"conveyor_delivered": conveyor_delivered_total,
		"sorter_routed": sorter_routed_total,
		"conveyor_agv_pickups": conveyor_agv_pickups_total,
		"heavy_batch_trips": heavy_batch_trips_total,
		"upgrade_levels": upgrade_levels.duplicate(),
		"upgrades_purchased": upgrades_purchased_total,
		"expansions_unlocked": expansions_unlocked_total,
		"expansions_total": expansion_zones.size(),
		"shelf_capacity": get_building_capacity("shelf"),
		"pick_speed_mult": get_pick_pack_speed_mult(),
		"agv_speed_mult": get_agv_speed_mult(),
		"agv_battery_mult": get_agv_battery_mult(),
		"orders_completed_by_type": orders_completed_by_type.duplicate(),
		"events_triggered": events_triggered_total,
		"events_succeeded": events_succeeded_total,
		"event_bonus_earned": event_bonus_earned_total,
	}


func get_achievement_config() -> Dictionary:
	var cfg: Variant = config.get("achievements", {})
	return cfg if typeof(cfg) == TYPE_DICTIONARY else {}


## M3-2: 当前本局可比较的成就统计值（供 AchievementManager.check 使用）
func get_achievement_values() -> Dictionary:
	var types_owned: Dictionary = {}
	for agv in agvs:
		types_owned[str(agv.get("type", "standard"))] = true
	var all_types := get_agv_type_order().size()
	var fleet_coverage := agvs.size() if types_owned.size() >= all_types else 0
	var max_upgrade := 0
	for uk in upgrade_levels.keys():
		max_upgrade = maxi(max_upgrade, int(upgrade_levels[uk]))
	return {
		"completed_orders": completed_orders,
		"total_earned": total_earned,
		"peak_gold": maxi(peak_gold, gold),
		"max_upgrade_level": max_upgrade,
		"agv_types_owned": types_owned.size(),
		"fleet_coverage_count": fleet_coverage,
		"peak_agv_count": maxi(peak_agv_count, agvs.size()),
		"peak_agv_utilization_pct": int(floor(peak_agv_utilization_pct)),
		"shelves_built_total": built_shelf_total,
		"conveyors_built_total": built_conveyor_total,
		"urgent_completed": int(orders_completed_by_type.get("express", 0)),
		"best_no_timeout_streak": best_no_timeout_streak,
		"tech_researched_total": tech_researched_total,
		"events_succeeded_total": events_succeeded_total,
		"expansions_unlocked_total": expansions_unlocked_total,
	}


func get_fleet_battery_summary() -> Dictionary:
	if agvs.is_empty():
		return {"avg_pct": 100, "min_pct": 100, "charging_count": 0, "low_count": 0, "depleted_count": 0}
	var sum_pct := 0.0
	var min_pct := 100.0
	var charging_n := 0
	var low_n := 0
	var depleted_n := 0
	for agv in agvs:
		var low_th := get_low_battery_threshold(str(agv.get("type", "standard")))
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


func get_sorter_mode_label(mode: String) -> String:
	if mode == "" or mode == "auto":
		return "智能分流"
	return "侧分:" + get_sku_label(mode)


func cycle_sorter_mode(cell: Vector2i) -> String:
	if not sorters.has(cell):
		return ""
	var cur := str(sorters[cell].get("mode", "auto"))
	var modes: Array[String] = ["auto"]
	for item in _sku_list:
		modes.append(str(item.get("id", "elec")))
	var idx := modes.find(cur)
	var next_mode := modes[(idx + 1) % modes.size()]
	sorters[cell]["mode"] = next_mode
	return next_mode


func rotate_tile(cell: Vector2i) -> Dictionary:
	if not grid.in_bounds(cell):
		return {"ok": false, "dir": 0}
	var t := grid.get_tile(cell)
	if not grid.is_conveyor_tile(t):
		return {"ok": false, "dir": 0}
	var next_dir := (grid.get_tile_dir(cell) + 1) & 3
	grid.set_tile_dir(cell, next_dir)
	if sorters.has(cell):
		sorters[cell]["dir"] = next_dir
	return {"ok": true, "dir": next_dir}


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
		WarehouseGrid.TileType.CONVEYOR:
			title = str(get_building_cfg("conveyor").get("name", "定向传送带"))
			var d := grid.get_tile_dir(cell)
			var cnt := _count_conveyor_items_at(cell)
			detail = "方向 %s · 速率 %.1f格/秒 · 在途 %d 件" % [
				WarehouseGrid.dir_to_label(d),
				get_conveyor_speed(WarehouseGrid.TileType.CONVEYOR),
				cnt,
			]
			demolishable = true
			refund = get_demolish_refund(cell)
		WarehouseGrid.TileType.SORTER:
			title = str(get_building_cfg("sorter").get("name", "自动分拣口"))
			var sdata: Dictionary = sorters.get(cell, {})
			var d := grid.get_tile_dir(cell)
			var mode_lbl := get_sorter_mode_label(str(sdata.get("mode", "auto")))
			detail = "主向 %s · 模式[%s] · 累计分流 %d 件" % [
				WarehouseGrid.dir_to_label(d),
				mode_lbl,
				int(sdata.get("routed_count", 0)),
			]
			demolishable = true
			refund = get_demolish_refund(cell)
		WarehouseGrid.TileType.LOCKED:
			var z := get_expansion_zone_at_cell(cell)
			title = str(z.get("name", "未解锁扩建区"))
			detail = "未解锁相邻仓储区 · 解锁费用 %dG（按 U 或检视模式点击解锁）" % int(z.get("cost", 180))
			demolishable = false
	if grid.is_cell_blocked(cell):
		detail = "[临时检修禁行区] 剩余 %.0f秒 · 机器人自动绕行" % maxf(0.0, event_timer)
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
			var cargo_arr: Array = agv.get("cargo", [])
			var cap := int(agv.get("carry_capacity", 1))
			var cargo_txt := " 载%d/%d" % [cargo_arr.size(), cap] if cap > 1 else ""
			detail += " | %s #%d 电量%d%%%s%s" % [str(agv.get("short_name", "AGV")), int(agv["id"]), pct, cargo_txt, tag_txt]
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
	if grid.get_tile(cell) == WarehouseGrid.TileType.LOCKED:
		var z := get_expansion_zone_at_cell(cell)
		return {"ok": false, "reason": "未解锁扩建区（需 %dG 解锁）" % int(z.get("cost", 180))}
	if grid.is_cell_blocked(cell):
		return {"ok": false, "reason": "临时检修禁行中，暂不可建造"}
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


func try_build(cell: Vector2i, building_key: String, dir: int = 0) -> Dictionary:
	var check := can_build(cell, building_key)
	if not check["ok"]:
		return check
	var bcfg := get_building_cfg(building_key)
	var cost := int(bcfg.get("cost", 0))
	var tile_id := int(bcfg.get("tile_id", WarehouseGrid.TileType.SHELF))
	gold -= cost
	_record_ledger("build_expense", -cost, "建造%s" % str(bcfg.get("name", building_key)))
	grid.set_tile(cell, tile_id, dir)
	if tile_id == WarehouseGrid.TileType.SHELF:
		built_shelf_total += 1
	elif tile_id == WarehouseGrid.TileType.CONVEYOR:
		built_conveyor_total += 1
	if tile_id == WarehouseGrid.TileType.PICK_STATION:
		_register_pick_station(cell)
	elif tile_id == WarehouseGrid.TileType.CHARGER:
		_register_charger(cell)
	elif tile_id == WarehouseGrid.TileType.SORTER:
		_register_sorter(cell, dir, "auto")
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
	if tile_id == WarehouseGrid.TileType.LOCKED:
		return {"ok": false, "reason": "未解锁扩建区不可拆除", "refund": 0}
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
					var req := maxi(1, int(orders[oidx].get("qty_required", 1)))
					orders[oidx]["qty_pending"] = mini(req, _order_qty_pending(orders[oidx]) + 1)
					if req <= 1:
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
	elif tile_id == WarehouseGrid.TileType.CONVEYOR or tile_id == WarehouseGrid.TileType.SORTER:
		_remove_conveyor_items_at_cell(cell, true)
		if tile_id == WarehouseGrid.TileType.SORTER:
			sorters.erase(cell)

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


func try_buy_agv(type_id: String = "") -> Dictionary:
	if game_over:
		return {"ok": false, "reason": "本局已结束"}
	var max_count := get_agv_max_count()
	if agvs.size() >= max_count:
		return {"ok": false, "reason": "AGV 数量已达上限"}
	var resolved_type := type_id if type_id != "" else get_default_agv_type()
	var tcfg := get_agv_type_cfg(resolved_type)
	resolved_type = str(tcfg.get("id", "standard"))
	var cost := int(tcfg.get("cost", 100))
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
	var short_name := str(tcfg.get("short_name", "AGV"))
	_record_ledger("agv_expense", -cost, "购入%s" % short_name)
	var spawned := _spawn_agv_at(spawn_cell, resolved_type)
	if agvs.size() > peak_agv_count:
		peak_agv_count = agvs.size()
	_add_float_text(grid.cell_to_world(spawn_cell), "%s -%dG" % [short_name, cost], Color(0.38, 0.85, 0.98))
	_dispatch_tasks()
	return {"ok": true, "reason": "", "type": resolved_type, "cost": cost, "name": str(tcfg.get("name", short_name)), "agv_id": int(spawned["id"])}


func step(delta: float) -> void:
	_update_float_texts(delta)
	if paused or game_over:
		return

	var dt := delta * sim_speed
	elapsed_time += dt

	if time_limit_sec > 0.0:
		remaining_time = maxf(0.0, remaining_time - dt)
		if remaining_time <= 0.0:
			_finish_timed_mode()
			return

	_update_docks(dt)
	_prune_chargers()
	_update_pick_stations(dt)
	_update_conveyors(dt)
	_update_events(dt)
	_update_orders(dt)
	if game_over:
		return

	_dispatch_tasks()
	_update_agvs(dt)
	_update_achievement_telemetry()
	_update_upkeep(dt)
	_update_traffic_heatmap(dt)
	_check_fail_conditions()


func _update_achievement_telemetry() -> void:
	if gold > peak_gold:
		peak_gold = gold
	var count := agvs.size()
	if count > peak_agv_count:
		peak_agv_count = count
	# 峰值利用率只在营业满 2 分钟后统计，避免开局全员忙碌的虚高
	if elapsed_time >= 120.0 and agv_total_time > 1.0:
		var util := clampf(agv_busy_time / agv_total_time * 100.0, 0.0, 100.0)
		if util > peak_agv_utilization_pct:
			peak_agv_utilization_pct = util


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
	var base_pack_dur := maxf(0.2, get_pick_pack_duration())
	for cell_var in pick_stations.keys():
		var cell: Vector2i = cell_var
		var st: Dictionary = pick_stations[cell]
		var jobs: Array = st["jobs"]
		for job in jobs:
			if str(job["status"]) != "packing":
				continue
			var pmult := maxf(0.3, float(job.get("pack_time_mult", 1.0)))
			var job_dur := maxf(0.2, base_pack_dur * pmult)
			var prog := minf(1.0, float(job["progress"]) + dt / job_dur)
			job["progress"] = prog
			var oidx := _find_order_index(int(job["order_id"]))
			if oidx != -1:
				orders[oidx]["pack_progress"] = prog
			if prog >= 1.0:
				job["status"] = "packed"
				st["packed_count"] = int(st.get("packed_count", 0)) + 1
				packed_orders_total += 1
				if oidx != -1:
					if int(orders[oidx].get("qty_required", 1)) <= 1:
						orders[oidx]["state"] = "packed"
					orders[oidx]["pack_progress"] = 1.0


func _remove_pick_station_job(order_id: int, pickup_agv_id: int = -1, remove_all: bool = true) -> void:
	for st_var in pick_stations.values():
		var st: Dictionary = st_var
		var jobs: Array = st["jobs"]
		for i in range(jobs.size() - 1, -1, -1):
			if int(jobs[i]["order_id"]) != order_id:
				continue
			if pickup_agv_id != -1 and int(jobs[i].get("pickup_agv_id", -1)) != pickup_agv_id:
				continue
			jobs.remove_at(i)
			if not remove_all:
				return


func _clear_pick_job_pickup_agv(order_id: int, agv_id: int) -> void:
	for st_var in pick_stations.values():
		var st: Dictionary = st_var
		for job in st["jobs"]:
			if int(job["order_id"]) == order_id and int(job["pickup_agv_id"]) == agv_id:
				job["pickup_agv_id"] = -1


# --- M2-1: Directional Conveyor Belts & Auto-Sorters ---

func _count_conveyor_items_at(cell: Vector2i) -> int:
	var n := 0
	for item in conveyor_items:
		if item["cell"] == cell:
			n += 1
	return n


func _find_conveyor_item_by_id(item_id: int) -> Dictionary:
	for item in conveyor_items:
		if int(item["id"]) == item_id:
			return item
	return {}


func _find_conveyor_item_index(item_id: int) -> int:
	for i in range(conveyor_items.size()):
		if int(conveyor_items[i]["id"]) == item_id:
			return i
	return -1


func _release_conveyor_item_reservation(item_id: int, agv_id: int) -> void:
	var idx := _find_conveyor_item_index(item_id)
	if idx != -1 and int(conveyor_items[idx].get("reserved_agv_id", -1)) == agv_id:
		conveyor_items[idx]["reserved_agv_id"] = -1


func _consume_conveyor_item(item_id: int) -> Dictionary:
	var idx := _find_conveyor_item_index(item_id)
	if idx == -1:
		return {}
	var item: Dictionary = conveyor_items[idx]
	conveyor_items.remove_at(idx)
	return item


func _remove_conveyor_items_at_cell(cell: Vector2i, restore_orders: bool = true) -> void:
	for i in range(conveyor_items.size() - 1, -1, -1):
		var item: Dictionary = conveyor_items[i]
		if item["cell"] != cell:
			continue
		var iid := int(item["id"])
		var oid := int(item.get("order_id", -1))
		conveyor_items.remove_at(i)
		for agv in agvs:
			if int(agv.get("pickup_conveyor_item_id", -1)) == iid:
				_abort_agv_task(agv, restore_orders)
		if restore_orders and oid != -1:
			var oidx := _find_order_index(oid)
			if oidx != -1:
				var req := maxi(1, int(orders[oidx].get("qty_required", 1)))
				orders[oidx]["qty_pending"] = mini(req, _order_qty_pending(orders[oidx]) + 1)
				if req <= 1:
					orders[oidx]["state"] = "pending"
					orders[oidx]["agv_id"] = -1
					orders[oidx]["pick_station"] = Vector2i(-1, -1)
					orders[oidx]["pack_progress"] = 0.0


func _remove_conveyor_items_for_order(order_id: int) -> void:
	for i in range(conveyor_items.size() - 1, -1, -1):
		if int(conveyor_items[i].get("order_id", -1)) == order_id:
			var iid := int(conveyor_items[i]["id"])
			conveyor_items.remove_at(i)
			for agv in agvs:
				if int(agv.get("pickup_conveyor_item_id", -1)) == iid:
					_abort_agv_task(agv, false)


func _can_enter_conveyor_cell(cell: Vector2i, cell_occ: Dictionary) -> bool:
	if not grid.is_conveyor_cell(cell):
		return false
	var t := grid.get_tile(cell)
	var cap := get_building_capacity("sorter" if t == WarehouseGrid.TileType.SORTER else "conveyor")
	var arr: Array = cell_occ.get(cell, [])
	if arr.size() >= cap:
		return false
	for item_var in arr:
		var other: Dictionary = item_var
		if float(other.get("progress", 0.0)) < 0.45:
			return false
	return true


func _spawn_conveyor_item(
	cell: Vector2i,
	sku: String,
	packed: bool = false,
	order_id: int = -1,
	from_shelf: bool = false,
	from_dir: int = -1
) -> Dictionary:
	var out_dir := grid.get_tile_dir(cell)
	var item := {
		"id": _next_conveyor_item_id,
		"sku": sku,
		"packed": packed,
		"order_id": order_id,
		"from_shelf": from_shelf,
		"cell": cell,
		"from_dir": from_dir,
		"out_dir": out_dir,
		"progress": 0.08,
		"world_pos": grid.cell_to_world(cell),
		"at_endpoint": false,
		"reserved_agv_id": -1,
		"last_sorter_cell": Vector2i(-1, -1),
	}
	_next_conveyor_item_id += 1
	_update_conveyor_item_world_pos(item)
	conveyor_items.append(item)
	return item


func _update_conveyor_item_world_pos(item: Dictionary) -> void:
	var cell: Vector2i = item["cell"]
	var center := grid.cell_to_world(cell)
	var half := grid.cell_size * 0.5
	var out_vec := Vector2(WarehouseGrid.dir_to_vec(int(item.get("out_dir", 0))))
	var from_dir := int(item.get("from_dir", -1))
	var entry_vec := -out_vec if from_dir < 0 else Vector2(WarehouseGrid.dir_to_vec(from_dir))
	var entry_pos := center + entry_vec * half * 0.85
	var exit_pos := center + out_vec * half * 0.85
	var p := clampf(float(item.get("progress", 0.5)), 0.0, 1.0)
	if p <= 0.5:
		item["world_pos"] = entry_pos.lerp(center, p * 2.0)
	else:
		item["world_pos"] = center.lerp(exit_pos, (p - 0.5) * 2.0)


func _has_pending_order_for_sku(sku: String) -> bool:
	for order in orders:
		if _order_qty_pending(order) > 0 and str(order["sku"]) == sku:
			return true
	return false


func _trace_belt_destinations(start_cell: Vector2i, sku: String, packed: bool, max_steps: int = 28) -> Dictionary:
	var info := {
		"reaches_outbound": false,
		"outbound_dist": 999,
		"reaches_pick": false,
		"pick_free": false,
		"pick_dist": 999,
		"reaches_shelf": false,
		"shelf_dist": 999,
		"valid_belt": false,
	}
	if not grid.in_bounds(start_cell):
		return info
	var t0 := grid.get_tile(start_cell)
	if t0 == WarehouseGrid.TileType.OUTBOUND:
		info["reaches_outbound"] = true
		info["outbound_dist"] = 1
		return info
	if t0 == WarehouseGrid.TileType.PICK_STATION:
		info["reaches_pick"] = true
		info["pick_free"] = get_pick_station_free_slots(start_cell) > 0
		info["pick_dist"] = 1
		return info
	if t0 == WarehouseGrid.TileType.SHELF:
		var scap := get_building_capacity("shelf")
		if not packed and grid.shelf_accepts_sku(start_cell, sku) and grid.get_shelf_free_slots(start_cell, scap) > 0:
			info["reaches_shelf"] = true
			info["shelf_dist"] = 1
		return info
	if not grid.is_conveyor_tile(t0):
		return info

	info["valid_belt"] = true
	var visited: Dictionary = {start_cell: true}
	var queue: Array = [[start_cell, 1]]
	var scap := get_building_capacity("shelf")

	while not queue.is_empty():
		var cur_pair: Array = queue.pop_front()
		var cur: Vector2i = cur_pair[0]
		var dist: int = int(cur_pair[1])
		if dist >= max_steps:
			continue
		var ct := grid.get_tile(cur)
		var out_dirs: Array[int] = []
		if ct == WarehouseGrid.TileType.CONVEYOR:
			out_dirs.append(grid.get_tile_dir(cur))
		elif ct == WarehouseGrid.TileType.SORTER:
			var sd := grid.get_tile_dir(cur)
			out_dirs = [sd, (sd + 3) & 3, (sd + 1) & 3]
		for od in out_dirs:
			var nxt := cur + WarehouseGrid.dir_to_vec(od)
			if not grid.in_bounds(nxt):
				continue
			var nt := grid.get_tile(nxt)
			if nt == WarehouseGrid.TileType.OUTBOUND:
				if not info["reaches_outbound"] or dist + 1 < int(info["outbound_dist"]):
					info["reaches_outbound"] = true
					info["outbound_dist"] = dist + 1
			elif nt == WarehouseGrid.TileType.PICK_STATION:
				var pf := get_pick_station_free_slots(nxt) > 0
				if not info["reaches_pick"] or (pf and not bool(info["pick_free"])) or (pf == bool(info["pick_free"]) and dist + 1 < int(info["pick_dist"])):
					info["reaches_pick"] = true
					info["pick_free"] = pf
					info["pick_dist"] = dist + 1
			elif nt == WarehouseGrid.TileType.SHELF:
				if not packed and grid.shelf_accepts_sku(nxt, sku) and grid.get_shelf_free_slots(nxt, scap) > 0:
					if not info["reaches_shelf"] or dist + 1 < int(info["shelf_dist"]):
						info["reaches_shelf"] = true
						info["shelf_dist"] = dist + 1
			elif grid.is_conveyor_tile(nt) and not visited.has(nxt):
				visited[nxt] = true
				queue.append([nxt, dist + 1])

	return info


func _decide_sorter_direction(cell: Vector2i, item: Dictionary) -> int:
	var sdata: Dictionary = sorters.get(cell, {})
	var primary_dir := grid.get_tile_dir(cell)
	var mode := str(sdata.get("mode", "auto"))
	var from_dir := int(item.get("from_dir", -1))
	var sku := str(item.get("sku", ""))
	var packed := bool(item.get("packed", false))

	var cand_dirs: Array[int] = [primary_dir, (primary_dir + 3) & 3, (primary_dir + 1) & 3]
	var chosen := primary_dir

	# Mode 1: Specific SKU side-diversion filter
	if mode != "" and mode != "auto":
		var side_dirs: Array[int] = [(primary_dir + 3) & 3, (primary_dir + 1) & 3]
		if sku == mode:
			for sd in side_dirs:
				if sd == from_dir:
					continue
				var nxt := cell + WarehouseGrid.dir_to_vec(sd)
				if not grid.in_bounds(nxt):
					continue
				var nt := grid.get_tile(nxt)
				if grid.is_conveyor_tile(nt) or nt == WarehouseGrid.TileType.PICK_STATION or nt == WarehouseGrid.TileType.OUTBOUND or nt == WarehouseGrid.TileType.SHELF:
					chosen = sd
					break
		else:
			chosen = primary_dir
	else:
		# Mode 2: Smart automatic routing toward Outbound (for packed) or Pick Station / Shelf (for raw SKU)
		var want_pick := (not packed) and _has_pending_order_for_sku(sku)
		var best_score := -999999.0
		for d in cand_dirs:
			if d == from_dir:
				continue
			var nxt := cell + WarehouseGrid.dir_to_vec(d)
			if not grid.in_bounds(nxt):
				continue
			var trace := _trace_belt_destinations(nxt, sku, packed)
			var sc := -500.0
			if packed:
				if bool(trace["reaches_outbound"]):
					sc = 1000.0 - float(int(trace["outbound_dist"])) * 4.0
				elif bool(trace["valid_belt"]):
					sc = 100.0 + (10.0 if d == primary_dir else 0.0)
			else:
				if want_pick and bool(trace["reaches_pick"]) and bool(trace["pick_free"]):
					sc = 950.0 - float(int(trace["pick_dist"])) * 4.0
				elif bool(trace["reaches_shelf"]):
					sc = 720.0 - float(int(trace["shelf_dist"])) * 3.0
				elif bool(trace["reaches_pick"]):
					sc = 540.0 - float(int(trace["pick_dist"])) * 3.0
				elif bool(trace["valid_belt"]):
					sc = 120.0 + (10.0 if d == primary_dir else 0.0)
			if sc > best_score:
				best_score = sc
				chosen = d

	if item.get("last_sorter_cell", Vector2i(-1, -1)) != cell:
		item["last_sorter_cell"] = cell
		if sorters.has(cell):
			sorters[cell]["routed_count"] = int(sorters[cell].get("routed_count", 0)) + 1
			sorters[cell]["last_out_dir"] = chosen
		sorter_routed_total += 1
	return chosen


func _deliver_order_unit(oid: int, ob_cell: Vector2i, via_conveyor: bool) -> Dictionary:
	var oidx := _find_order_index(oid)
	if oidx == -1:
		return {"completed": false, "reward": 0, "partial": false}
	var order: Dictionary = orders[oidx]
	var qty_req := maxi(1, int(order.get("qty_required", 1)))
	var qty_del := int(order.get("qty_delivered", 0)) + 1
	order["qty_delivered"] = qty_del

	if outbound_docks.has(ob_cell):
		outbound_docks[ob_cell]["dispatched_count"] = int(outbound_docks[ob_cell]["dispatched_count"]) + 1

	if qty_del < qty_req:
		_add_float_text(grid.cell_to_world(ob_cell), "大宗 %d/%d" % [qty_del, qty_req], Color(0.32, 0.94, 0.62))
		return {"completed": false, "reward": 0, "partial": true}

	var econ_cfg: Dictionary = config.get("economy", {})
	var reward := int(order["reward"])
	var is_reverse := bool(order.get("reverse", false))
	if bool(order.get("from_shelf", false)) and not is_reverse:
		reward += int(econ_cfg.get("shelf_bonus", 12))
	if not is_reverse:
		reward += int(econ_cfg.get("pick_station_bonus", 10))

	# M2-5: Early delivery / intact cold-chain bonus
	var dl := maxf(1.0, float(order.get("deadline", 30.0)))
	var t_left := maxf(0.0, float(order.get("time_left", 0.0)))
	var early_ratio := float(order.get("early_bonus_ratio", 0.0))
	var early_th := float(order.get("early_threshold_ratio", 0.35))
	var early_bonus := 0
	if early_ratio > 0.0 and (t_left / dl) >= early_th:
		early_bonus = int(round(float(order["reward"]) * early_ratio))
		reward += early_bonus
		early_bonuses_earned_total += early_bonus

	# M2-6: Active event reward bonus (e.g. Promo Surge +30% / Rush Sprint +25%)
	if event_state == "active":
		var ev_ratio := float(current_event_cfg.get("reward_bonus_ratio", 0.0))
		if ev_ratio > 0.0:
			reward += int(round(float(order["reward"]) * ev_ratio))
		event_orders_completed += 1

	var otype := str(order.get("order_type", "normal"))
	var badge := str(order.get("type_label", "普通"))
	gold += reward
	total_earned += reward
	completed_orders += 1
	no_timeout_streak += 1
	if no_timeout_streak > best_no_timeout_streak:
		best_no_timeout_streak = no_timeout_streak
	if via_conveyor:
		conveyor_delivered_total += 1
	orders_completed_by_type[otype] = int(orders_completed_by_type.get(otype, 0)) + 1
	completed_order_times.append(elapsed_time)
	var src_tag := "传送带" if via_conveyor else "订单"
	var bonus_tag := "(速达+%d)" % early_bonus if early_bonus > 0 else ""
	_record_ledger("order_income", reward, "%s[%s]#%d%s" % [src_tag, badge, oid, bonus_tag])
	orders.remove_at(oidx)
	return {"completed": true, "reward": reward, "partial": false, "early_bonus": early_bonus}


func _complete_order_from_conveyor(item: Dictionary, ob_cell: Vector2i) -> void:
	var oid := int(item.get("order_id", -1))
	var res := _deliver_order_unit(oid, ob_cell, true)
	if bool(res["completed"]):
		events.append("deliver")
		_add_float_text(grid.cell_to_world(ob_cell), "+%dG" % int(res["reward"]), Color(0.28, 0.96, 0.68))


func _ingest_conveyor_item_to_pick(item: Dictionary, ps_cell: Vector2i) -> bool:
	if not pick_stations.has(ps_cell):
		return false
	if get_pick_station_free_slots(ps_cell) <= 0:
		return false
	var sku := str(item.get("sku", ""))
	# Pick the most urgent pending order matching this SKU
	var best_oidx := -1
	var best_tleft := 999999.0
	for i in range(orders.size()):
		var o: Dictionary = orders[i]
		if _order_qty_pending(o) > 0 and str(o["sku"]) == sku:
			var tl := float(o.get("time_left", 99.0))
			if tl < best_tleft:
				best_tleft = tl
				best_oidx = i
	if best_oidx == -1:
		return false
	var order: Dictionary = orders[best_oidx]
	var oid := int(order["id"])
	var st: Dictionary = pick_stations[ps_cell]
	st["jobs"].append({
		"order_id": oid,
		"sku": sku,
		"progress": 0.0,
		"status": "packing",
		"pickup_agv_id": -1,
		"pack_time_mult": float(order.get("pack_time_mult", 1.0)),
	})
	order["qty_pending"] = maxi(0, _order_qty_pending(order) - 1)
	if int(order.get("qty_required", 1)) <= 1:
		order["state"] = "packing"
		order["agv_id"] = -1
	order["from_shelf"] = bool(item.get("from_shelf", false))
	order["pick_station"] = ps_cell
	order["pack_progress"] = 0.0
	conveyor_routed_to_pick_total += 1
	return true


func _update_conveyors(dt: float) -> void:
	conveyor_phase = fmod(conveyor_phase + dt * get_conveyor_speed(), 1.0)

	# Build O(1) cell occupancy map for all conveyor items
	var cell_occ: Dictionary = {}
	for item in conveyor_items:
		var c: Vector2i = item["cell"]
		if not cell_occ.has(c):
			cell_occ[c] = []
		cell_occ[c].append(item)

	# 1. Inbound Dock -> Adjacent Conveyor/Sorter auto-feed
	for ib_cell_var in inbound_docks.keys():
		var ib_cell: Vector2i = ib_cell_var
		var dock: Dictionary = inbound_docks[ib_cell]
		dock["belt_feed_cd"] = maxf(0.0, float(dock.get("belt_feed_cd", 0.0)) - dt)
		if float(dock["belt_feed_cd"]) > 0.0:
			continue
		var stock: Array = dock["stock"]
		if stock.is_empty():
			continue
		# Find an adjacent conveyor/sorter pointing away from this dock with free entry space
		var feed_dir := -1
		var feed_cell := Vector2i(-1, -1)
		for d in range(4):
			var nxt := ib_cell + WarehouseGrid.dir_to_vec(d)
			if not grid.is_conveyor_cell(nxt):
				continue
			var nd := grid.get_tile_dir(nxt)
			if nd == ((d + 2) & 3):
				continue # Points directly back into inbound dock
			if _can_enter_conveyor_cell(nxt, cell_occ):
				feed_dir = d
				feed_cell = nxt
				break
		if feed_cell != Vector2i(-1, -1):
			# Choose an unreserved SKU (prefer pending order demand)
			var chosen_sku := ""
			for s in stock:
				var sid := str(s)
				if _inbound_available_sku_count(ib_cell, sid) > 0:
					if _has_pending_order_for_sku(sid):
						chosen_sku = sid
						break
					elif chosen_sku == "":
						chosen_sku = sid
			if chosen_sku != "":
				var sidx := stock.find(chosen_sku)
				if sidx != -1:
					stock.remove_at(sidx)
					var spawned := _spawn_conveyor_item(feed_cell, chosen_sku, false, -1, false, (feed_dir + 2) & 3)
					if not cell_occ.has(feed_cell):
						cell_occ[feed_cell] = []
					cell_occ[feed_cell].append(spawned)
					dock["belt_feed_cd"] = 0.85

	# 2. Pick Station -> Adjacent Conveyor/Sorter auto-discharge for packed parcels
	for ps_cell_var in pick_stations.keys():
		var ps_cell: Vector2i = ps_cell_var
		var st: Dictionary = pick_stations[ps_cell]
		var jobs: Array = st["jobs"]
		for j_idx in range(jobs.size() - 1, -1, -1):
			var job: Dictionary = jobs[j_idx]
			if str(job.get("status", "")) != "packed" or int(job.get("pickup_agv_id", -1)) != -1:
				continue
			var out_dir := -1
			var out_cell := Vector2i(-1, -1)
			for d in range(4):
				var nxt := ps_cell + WarehouseGrid.dir_to_vec(d)
				if not grid.is_conveyor_cell(nxt):
					continue
				if grid.get_tile_dir(nxt) == ((d + 2) & 3):
					continue
				if _can_enter_conveyor_cell(nxt, cell_occ):
					out_dir = d
					out_cell = nxt
					break
			if out_cell != Vector2i(-1, -1):
				var oid := int(job["order_id"])
				var oidx := _find_order_index(oid)
				var from_sh := bool(orders[oidx].get("from_shelf", false)) if oidx != -1 else false
				jobs.remove_at(j_idx)
				if oidx != -1:
					orders[oidx]["state"] = "on_conveyor"
					orders[oidx]["agv_id"] = -1
				var spawned := _spawn_conveyor_item(out_cell, str(job["sku"]), true, oid, from_sh, (out_dir + 2) & 3)
				if not cell_occ.has(out_cell):
					cell_occ[out_cell] = []
				cell_occ[out_cell].append(spawned)
				break

	# 3. Advance all items along conveyors & sorters
	var shelf_cap := get_building_capacity("shelf")
	var to_remove: Array[int] = []

	for i in range(conveyor_items.size()):
		var item: Dictionary = conveyor_items[i]
		var cell: Vector2i = item["cell"]
		var ct := grid.get_tile(cell)
		if not grid.is_conveyor_tile(ct):
			to_remove.append(i)
			continue

		var speed := get_conveyor_speed(ct)
		var out_dir := grid.get_tile_dir(cell)
		if ct == WarehouseGrid.TileType.SORTER:
			if float(item["progress"]) >= 0.45:
				out_dir = _decide_sorter_direction(cell, item)
				item["out_dir"] = out_dir
			else:
				item["out_dir"] = out_dir
		else:
			item["out_dir"] = out_dir

		var next_cell := cell + WarehouseGrid.dir_to_vec(out_dir)
		var nt := grid.get_tile(next_cell) if grid.in_bounds(next_cell) else -1
		var packed := bool(item.get("packed", false))
		var sku := str(item.get("sku", ""))
		var next_prog := float(item["progress"]) + speed * dt

		if nt == WarehouseGrid.TileType.OUTBOUND and packed:
			if next_prog >= 0.92:
				var res_agv := int(item.get("reserved_agv_id", -1))
				if res_agv != -1:
					var ra := _find_agv_by_id(res_agv)
					if not ra.is_empty():
						_abort_agv_task(ra, false)
				_complete_order_from_conveyor(item, next_cell)
				to_remove.append(i)
				continue
			item["progress"] = next_prog
			item["at_endpoint"] = false
		elif nt == WarehouseGrid.TileType.PICK_STATION and not packed:
			if _has_pending_order_for_sku(sku) and get_pick_station_free_slots(next_cell) > 0:
				if next_prog >= 0.92:
					var res_agv := int(item.get("reserved_agv_id", -1))
					if res_agv != -1:
						var ra := _find_agv_by_id(res_agv)
						if not ra.is_empty():
							_abort_agv_task(ra, true)
					if _ingest_conveyor_item_to_pick(item, next_cell):
						to_remove.append(i)
						continue
				item["progress"] = minf(next_prog, 0.90)
				item["at_endpoint"] = false
			else:
				item["progress"] = minf(next_prog, 0.85)
				item["at_endpoint"] = float(item["progress"]) >= 0.82
		elif nt == WarehouseGrid.TileType.SHELF and not packed:
			if grid.shelf_accepts_sku(next_cell, sku) and grid.get_shelf_free_slots(next_cell, shelf_cap) > 0:
				if next_prog >= 0.92:
					var res_agv := int(item.get("reserved_agv_id", -1))
					if res_agv != -1:
						var ra := _find_agv_by_id(res_agv)
						if not ra.is_empty():
							_abort_agv_task(ra, true)
					if grid.add_shelf_item(next_cell, sku, shelf_cap):
						conveyor_restocked_total += 1
						restocked_total += 1
						to_remove.append(i)
						continue
				item["progress"] = minf(next_prog, 0.90)
				item["at_endpoint"] = false
			else:
				item["progress"] = minf(next_prog, 0.85)
				item["at_endpoint"] = float(item["progress"]) >= 0.82
		elif grid.is_conveyor_tile(nt):
			if next_prog >= 1.0:
				if _can_enter_conveyor_cell(next_cell, cell_occ):
					# Transfer to next conveyor/sorter cell
					if cell_occ.has(cell):
						cell_occ[cell].erase(item)
					item["cell"] = next_cell
					item["from_dir"] = (out_dir + 2) & 3
					item["out_dir"] = grid.get_tile_dir(next_cell)
					item["progress"] = minf(next_prog - 1.0, 0.35)
					item["at_endpoint"] = false
					if not cell_occ.has(next_cell):
						cell_occ[next_cell] = []
					cell_occ[next_cell].append(item)
					conveyor_moved_cells_total += 1
				else:
					item["progress"] = 0.90
					item["at_endpoint"] = false
			else:
				# Prevent overtaking another item ahead on the same cell
				var blocked_ahead := false
				for other_var in cell_occ.get(cell, []):
					var other: Dictionary = other_var
					if int(other["id"]) == int(item["id"]):
						continue
					var op := float(other["progress"])
					if op > float(item["progress"]) and op - next_prog < 0.42:
						blocked_ahead = true
						break
				item["progress"] = float(item["progress"]) if blocked_ahead else next_prog
				item["at_endpoint"] = false
		else:
			# Belt terminates into open floor / non-compatible tile -> hold at endpoint for AGV pickup!
			item["progress"] = minf(next_prog, 0.85)
			item["at_endpoint"] = float(item["progress"]) >= 0.82

		_update_conveyor_item_world_pos(item)

	for r_i in range(to_remove.size() - 1, -1, -1):
		var rem_idx: int = to_remove[r_i]
		if rem_idx >= 0 and rem_idx < conveyor_items.size():
			conveyor_items.remove_at(rem_idx)


# --- M2-6: Peak Promotion Events & Random Operational Conditions ---

func trigger_event(event_id: String = "", skip_preview: bool = false) -> bool:
	var ev_cfg: Dictionary = config.get("events", {})
	var types: Dictionary = ev_cfg.get("types", {})
	if types.is_empty():
		return false
	var chosen_id := event_id
	if chosen_id == "" or not types.has(chosen_id):
		var cycle: Array = ev_cfg.get("cycle_order", [])
		if cycle.size() > 0:
			chosen_id = str(cycle[event_cycle_idx % cycle.size()])
			event_cycle_idx += 1
		else:
			chosen_id = str(types.keys()[0])
	if not types.has(chosen_id):
		return false

	if event_state == "active":
		_clear_event_world_effects()

	current_event_id = chosen_id
	current_event_cfg = types[chosen_id]
	if skip_preview:
		_activate_event()
	else:
		event_state = "preview"
		event_duration = float(ev_cfg.get("preview_duration_sec", 7.0))
		event_timer = event_duration
		events.append("event_warn")
	return true


func _update_events(dt: float) -> void:
	var ev_cfg: Dictionary = config.get("events", {})
	var types: Dictionary = ev_cfg.get("types", {})
	if types.is_empty():
		return

	if event_state == "idle":
		event_cooldown -= dt
		if event_cooldown <= 0.0:
			trigger_event("", false)
	elif event_state == "preview":
		event_timer -= dt
		if event_timer <= 0.0:
			_activate_event()
	elif event_state == "active":
		event_timer -= dt
		if event_timer <= 0.0:
			_settle_active_event()


func _pick_maintenance_zone_cells(zw: int, zh: int) -> Array[Vector2i]:
	var best_patch: Array[Vector2i] = []
	var best_score := -999999
	var cx := grid.width / 2
	var cy := mini(grid.height - 2, 6)
	for y in range(1, grid.height - zh):
		for x in range(3, grid.width - zw - 2):
			var patch: Array[Vector2i] = []
			var valid := true
			for dy in range(zh):
				for dx in range(zw):
					var c := Vector2i(x + dx, y + dy)
					if grid.get_tile(c) != WarehouseGrid.TileType.FLOOR:
						valid = false
						break
					patch.append(c)
				if not valid:
					break
			if not valid:
				continue
			if grid.would_block_docks_batch(patch):
				continue
			var dist := absi(x - cx) + absi(y - cy)
			var score := 100 - dist * 2
			if score > best_score:
				best_score = score
				best_patch = patch
	return best_patch


func _activate_event() -> void:
	event_state = "active"
	event_duration = float(current_event_cfg.get("duration_sec", 24.0))
	event_timer = event_duration
	event_orders_completed = 0
	event_timeouts_occurred = 0
	events_triggered_total += 1
	events.append("event_warn")

	if current_event_id == "maintenance_zone":
		var zw := int(current_event_cfg.get("zone_width", 2))
		var zh := int(current_event_cfg.get("zone_height", 2))
		var patch := _pick_maintenance_zone_cells(zw, zh)
		if patch.size() > 0:
			maintenance_cells = patch
			grid.set_blocked_cells(patch)
			# Safely relocate any AGV currently standing inside the newly blocked zone
			for agv in agvs:
				if grid.is_cell_blocked(agv["grid_pos"]):
					var esc := _find_nearest_walkable_cell(agv["grid_pos"])
					if esc != Vector2i(-1, -1):
						agv["grid_pos"] = esc
						agv["world_pos"] = grid.cell_to_world(esc)
			_repath_affected_agvs()

	var imm_express := int(current_event_cfg.get("immediate_express_count", 0))
	if imm_express > 0:
		var orders_cfg: Dictionary = config.get("orders", {})
		var max_active := int(orders_cfg.get("max_active", 6)) + int(current_event_cfg.get("extra_max_active", 2))
		for _i in range(imm_express):
			if orders.size() < max_active:
				_spawn_order("express")


func _find_nearest_walkable_cell(origin: Vector2i) -> Vector2i:
	for r in range(1, 6):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := origin + Vector2i(dx, dy)
				if grid.is_walkable(c):
					return c
	return Vector2i(-1, -1)


func _clear_event_world_effects() -> void:
	if maintenance_cells.size() > 0:
		maintenance_cells.clear()
		grid.clear_blocked_cells()


func _settle_active_event() -> void:
	var ev_name := str(current_event_cfg.get("name", current_event_id))
	var target := int(current_event_cfg.get("target_orders", 3))
	var req_zero := bool(current_event_cfg.get("require_zero_timeouts", false))
	var bonus := int(current_event_cfg.get("completion_bonus_gold", 150))
	var ok_orders := event_orders_completed >= target
	var ok_zero := (not req_zero) or (event_timeouts_occurred == 0)
	var succeeded := ok_orders and ok_zero

	_clear_event_world_effects()

	if succeeded and bonus > 0:
		gold += bonus
		total_earned += bonus
		events_succeeded_total += 1
		event_bonus_earned_total += bonus
		_record_ledger("event_income", bonus, "事件结算：%s" % ev_name)
		events.append("event_reward")
		last_event_summary = "事件达成：%s（%d/%d单）奖 +%dG" % [ev_name, event_orders_completed, target, bonus]
		alerts.append(last_event_summary)
		_add_float_text(grid.get_world_size() * 0.5, "%s达成 +%dG!" % [ev_name, bonus], Color(0.99, 0.86, 0.30))
	else:
		last_event_summary = "事件结束：%s（交付 %d/%d，超时 %d）" % [ev_name, event_orders_completed, target, event_timeouts_occurred]
		alerts.append(last_event_summary)

	var ev_cfg: Dictionary = config.get("events", {})
	event_state = "idle"
	event_cooldown = float(ev_cfg.get("interval_sec", 38.0))
	current_event_id = ""
	current_event_cfg = {}
	event_timer = 0.0
	event_duration = 0.0


# --- Orders (M2-5: 4 Differentiated Order Types) ---

func _update_orders(dt: float) -> void:
	var max_active := get_order_max_active()
	var spawn_interval := get_order_spawn_interval()
	if event_state == "active":
		spawn_interval *= float(current_event_cfg.get("spawn_interval_mult", 1.0))
		max_active += int(current_event_cfg.get("extra_max_active", 0))
	var econ_cfg: Dictionary = config.get("economy", {})
	var timeout_penalty := int(econ_cfg.get("timeout_penalty", 25))

	_order_spawn_timer -= dt
	if _order_spawn_timer <= 0.0:
		_order_spawn_timer = maxf(0.75, spawn_interval)
		if orders.size() < max_active:
			_spawn_order()

	var expired_ids: Array[int] = []
	for order in orders:
		order["time_left"] = float(order["time_left"]) - dt
		if float(order["time_left"]) <= 0.0:
			expired_ids.append(int(order["id"]))

	for oid in expired_ids:
		_handle_order_timeout(oid, timeout_penalty)


func _pick_order_type() -> String:
	var type_order := get_order_type_order()
	var total_w := 0.0
	var weights: Array[float] = []
	for tid in type_order:
		var tcfg := get_order_type_cfg(tid)
		var w := float(int(tcfg.get("weight", 20)))
		if event_state == "active":
			if tid == "express":
				w *= float(current_event_cfg.get("express_weight_mult", 1.0))
			elif tid == "fragile":
				w *= float(current_event_cfg.get("fragile_weight_mult", 1.0))
		# M3-3: later days skew demand toward complex order types
		var day_extra := get_complexity_mult() - 1.0
		match tid:
			"express":
				w *= 1.0 + day_extra * 0.90
			"fragile":
				w *= 1.0 + day_extra * 0.70
			"bulk":
				w *= 1.0 + day_extra * 0.45
		weights.append(w)
		total_w += w
	if total_w <= 0.0:
		return "normal"
	var roll := _rng.randf() * total_w
	var acc := 0.0
	for i in range(type_order.size()):
		acc += weights[i]
		if roll <= acc:
			return type_order[i]
	return type_order[0]


func _spawn_order(forced_type: String = "") -> Dictionary:
	var orders_cfg: Dictionary = config.get("orders", {})
	var econ_cfg: Dictionary = config.get("economy", {})
	var sku_dict: Dictionary = _sku_list[_rng.randi_range(0, _sku_list.size() - 1)]
	var sku_id := str(sku_dict.get("id", "elec"))
	var otype := forced_type if (forced_type != "" and orders_cfg.get("types", {}).has(forced_type)) else _pick_order_type()
	var tcfg := get_order_type_cfg(otype)

	var base_reward := int(orders_cfg.get("base_reward", 42))
	var reward_var := int(orders_cfg.get("reward_variance", 18))
	var raw_reward := base_reward + _rng.randi_range(0, reward_var)
	var reward := maxi(10, int(round(float(raw_reward) * float(tcfg.get("reward_mult", 1.0)))))
	reward = maxi(10, int(round(float(reward) * float(get_current_mode_cfg().get("reward_mult", 1.0)))))

	var base_dl := float(orders_cfg.get("base_deadline", 36.0))
	var dl_var := float(orders_cfg.get("deadline_variance", 8.0))
	var raw_dl := base_dl + _rng.randf_range(-dl_var * 0.30, dl_var)
	var dl := maxf(10.0, raw_dl * float(tcfg.get("deadline_mult", 1.0)))

	var base_pen := int(econ_cfg.get("timeout_penalty", 25))
	var penalty := maxi(5, int(round(float(base_pen) * float(tcfg.get("penalty_mult", 1.0)))))
	var qty := maxi(1, int(tcfg.get("quantity", 1)))
	var is_reverse := bool(tcfg.get("reverse", false))
	var return_cell := Vector2i(-1, -1)
	if is_reverse:
		var obs := grid.get_tiles_of_type(WarehouseGrid.TileType.OUTBOUND)
		if not obs.is_empty():
			return_cell = obs[_rng.randi_range(0, obs.size() - 1)]
		else:
			var ibs := grid.get_tiles_of_type(WarehouseGrid.TileType.INBOUND)
			if not ibs.is_empty():
				return_cell = ibs[0]

	var order := {
		"id": _next_order_id,
		"sku": sku_id,
		"order_type": otype,
		"type_name": str(tcfg.get("name", "普通件")),
		"type_label": str(tcfg.get("badge", "普通")),
		"type_color": str(tcfg.get("color", "#38bdf8")),
		"type_icon": str(tcfg.get("icon", "ico_list")),
		"reverse": is_reverse,
		"return_cell": return_cell,
		"reward": reward,
		"penalty": penalty,
		"deadline": dl,
		"time_left": dl,
		"qty_required": qty,
		"qty_pending": qty,
		"qty_delivered": 0,
		"pack_time_mult": float(tcfg.get("pack_time_mult", 1.0)),
		"agv_speed_mult": float(tcfg.get("agv_speed_mult", 1.0)),
		"early_bonus_ratio": float(tcfg.get("early_bonus_ratio", 0.0)),
		"early_threshold_ratio": float(tcfg.get("early_threshold_ratio", 0.35)),
		"priority_bonus": float(tcfg.get("priority_bonus", 0.0)),
		"state": "pending",
		"agv_id": -1,
		"from_shelf": false,
		"pick_station": Vector2i(-1, -1),
		"pack_progress": 0.0,
	}
	orders.append(order)
	if elapsed_time > 0.5:
		events.append("order_new")
	orders_spawned_by_type[otype] = int(orders_spawned_by_type.get(otype, 0)) + 1
	_next_order_id += 1
	return order


func _handle_order_timeout(order_id: int, default_penalty: int) -> void:
	var idx := _find_order_index(order_id)
	if idx == -1:
		return
	var order: Dictionary = orders[idx]
	var penalty := int(order.get("penalty", default_penalty))
	var otype := str(order.get("order_type", "normal"))
	var badge := str(order.get("type_label", "普通"))
	orders.remove_at(idx)
	_remove_pick_station_job(order_id, -1, true)
	_remove_conveyor_items_for_order(order_id)

	timeouts += 1
	no_timeout_streak = 0
	timeouts_by_type[otype] = int(timeouts_by_type.get(otype, 0)) + 1
	if event_state == "active":
		event_timeouts_occurred += 1
	gold -= penalty
	_record_ledger("penalty_expense", -penalty, "[%s]#%d 超时罚款" % [badge, order_id])
	events.append("timeout")

	var outbounds := grid.get_tiles_of_type(WarehouseGrid.TileType.OUTBOUND)
	var fx_pos := grid.get_world_size() * 0.5
	if outbounds.size() > 0:
		fx_pos = grid.cell_to_world(outbounds[0])
	_add_float_text(fx_pos, "%s超时 -%dG" % [badge, penalty], Color(0.96, 0.32, 0.36))

	for agv in agvs:
		var batch_oids: Array = agv.get("batch_order_ids", [])
		if int(agv["order_id"]) == order_id:
			if batch_oids.size() > 0:
				agv["order_id"] = int(batch_oids[0])
				batch_oids.remove_at(0)
				_remove_agv_cargo_for_order(agv, order_id)
			else:
				_abort_agv_task(agv, false)
		elif batch_oids.has(order_id):
			batch_oids.erase(order_id)
			_remove_agv_cargo_for_order(agv, order_id)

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
	var is_urgent := t_left <= urgent_th or ratio >= 0.70 or str(order.get("order_type", "normal")) == "express"
	var type_prio := float(order.get("priority_bonus", 0.0))
	var pin_prio := 10.0 if bool(order.get("pinned", false)) else 0.0
	var score := ratio * urgency_w + (urgent_bonus if (t_left <= urgent_th or ratio >= 0.70) else 0.0) + type_prio + pin_prio
	return {"score": score, "ratio": ratio, "urgent": is_urgent}


func _remove_agv_cargo_for_order(agv: Dictionary, order_id: int) -> void:
	var cargo: Array = agv.get("cargo", [])
	for i in range(cargo.size() - 1, -1, -1):
		if int(cargo[i].get("order_id", -1)) == order_id:
			cargo.remove_at(i)
	if cargo.is_empty():
		agv["carrying_sku"] = ""
		agv["carrying_packed"] = false
	else:
		agv["carrying_sku"] = str(cargo[0].get("sku", ""))
		agv["carrying_packed"] = bool(cargo[0].get("packed", false))


func _dispatch_tasks() -> void:
	var sched_cfg := get_scheduler_cfg()
	var dist_w := float(sched_cfg.get("distance_weight", 1.0))
	var packed_bonus := float(sched_cfg.get("packed_priority_bonus", 18.0))
	var restock_base := float(sched_cfg.get("restock_base_priority", 6.0))

	# Step 0 (M1-5 + M2-2): Auto-dispatch low-battery idle AGVs using each robot type's threshold
	var available_agv_indices: Array[int] = []
	for i in range(agvs.size()):
		var agv: Dictionary = agvs[i]
		if str(agv["state"]) != "idle":
			continue
		var bat := float(agv.get("battery", 100.0))
		var low_bat_th := get_low_battery_threshold(str(agv.get("type", "standard")))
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
					alerts.append("告警：仓库缺少充电桩，%s #%d 电量耗尽！" % [str(agv.get("short_name", "AGV")), int(agv["id"])])
					events.append("low_battery")
		available_agv_indices.append(i)

	if available_agv_indices.is_empty():
		return

	var shelf_cap := get_building_capacity("shelf")
	var inv_summary := get_total_inventory_summary()
	var stock_ratio := float(inv_summary["stock"]) / maxf(1.0, float(inv_summary["capacity"]))
	var low_stock_bonus := (1.0 - stock_ratio) * 14.0

	# Step 1 (M1-4 + M2-1 + M2-2): Global utility matching over (idle AGV, task) pairs
	var guard := 0
	while available_agv_indices.size() > 0 and guard < 64:
		guard += 1
		var best_choice: Dictionary = {}
		var best_utility := -999999.0

		for idx_pos in range(available_agv_indices.size()):
			var agv_idx := available_agv_indices[idx_pos]
			var agv: Dictionary = agvs[agv_idx]
			var from_cell: Vector2i = agv["grid_pos"]
			var agv_cap := maxi(1, int(agv.get("carry_capacity", 1)))
			var tcfg := get_agv_type_cfg(str(agv.get("type", "standard")))
			var is_fast := float(tcfg.get("speed_cells_per_sec", 3.4)) >= 4.5

			# Candidate Type A: Deliver already-packed parcels from Pick Station -> Outbound Dock (supports Heavy multi-slot batch!)
			for ps_cell_var in pick_stations.keys():
				var ps_cell: Vector2i = ps_cell_var
				var st: Dictionary = pick_stations[ps_cell]
				var ready_jobs: Array[Dictionary] = []
				for job in st["jobs"]:
					if str(job["status"]) != "packed" or int(job["pickup_agv_id"]) != -1:
						continue
					var oidx := _find_order_index(int(job["order_id"]))
					if oidx != -1:
						ready_jobs.append({"job": job, "order": orders[oidx]})
				if ready_jobs.is_empty():
					continue
				var p := grid.find_path(from_cell, ps_cell)
				if p.is_empty():
					continue
				# Sort ready jobs by urgency (most urgent first)
				ready_jobs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
					return float(a["order"]["time_left"]) < float(b["order"]["time_left"])
				)
				var take_n := mini(agv_cap, ready_jobs.size())
				var lead_order: Dictionary = ready_jobs[0]["order"]
				var urg := _compute_order_urgency(lead_order, sched_cfg)
				var batch_bonus := float(take_n - 1) * 16.0
				var speed_bonus := 6.0 if (is_fast and (bool(urg["urgent"]) or p.size() > 8)) else 0.0
				var utility := 46.0 + packed_bonus + float(urg["score"]) + batch_bonus + speed_bonus - float(p.size()) * dist_w
				if utility > best_utility:
					best_utility = utility
					var chosen_jobs: Array = []
					for k in range(take_n):
						chosen_jobs.append(ready_jobs[k])
					best_choice = {
						"kind": "order_to_outbound",
						"agv_idx": agv_idx,
						"idx_pos": idx_pos,
						"ps_cell": ps_cell,
						"ready_batch": chosen_jobs,
						"path": p,
						"urgent": bool(urg["urgent"]),
						"urgency_score": float(urg["score"]),
					}

			# Candidate Type A2 (M2-1 Synergy): Packed parcel waiting at conveyor endpoint -> AGV delivers to Outbound
			for c_item in conveyor_items:
				if not bool(c_item.get("packed", false)):
					continue
				if not bool(c_item.get("at_endpoint", false)):
					continue
				if int(c_item.get("reserved_agv_id", -1)) != -1:
					continue
				var oid := int(c_item.get("order_id", -1))
				var oidx := _find_order_index(oid)
				if oidx == -1:
					continue
				var c_cell: Vector2i = c_item["cell"]
				var p := grid.find_path(from_cell, c_cell)
				if p.is_empty():
					continue
				var order: Dictionary = orders[oidx]
				var urg := _compute_order_urgency(order, sched_cfg)
				var speed_bonus := 6.0 if (is_fast and bool(urg["urgent"])) else 0.0
				var utility := 50.0 + packed_bonus + float(urg["score"]) + speed_bonus - float(p.size()) * dist_w
				if utility > best_utility:
					best_utility = utility
					best_choice = {
						"kind": "conveyor_to_outbound",
						"agv_idx": agv_idx,
						"idx_pos": idx_pos,
						"item": c_item,
						"order": order,
						"path": p,
						"urgent": bool(urg["urgent"]),
						"urgency_score": float(urg["score"]),
					}

			# Candidate Type B: Pending orders (Conveyor endpoint / Shelf / Inbound -> Pick Station)
			for order in orders:
				if bool(order.get("reverse", false)):
					continue # M3-5: reverse orders are handled by Candidate Type D below
				if _order_qty_pending(order) <= 0:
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
				var from_conv: bool = int(pickup_info.get("conveyor_item_id", -1)) != -1
				var travel_cost := float(p.size() + int(ps_info["score"])) * dist_w
				var source_pref := 6.5 if from_conv else (4.5 if from_shelf else 0.0)
				var speed_bonus := 8.0 if (is_fast and (bool(urg["urgent"]) or travel_cost > 10.0)) else 0.0
				var role_bonus := float(tcfg.get("express_utility_bonus", 0.0)) if str(order.get("order_type", "")) == "express" else 0.0
				var utility := 40.0 + float(urg["score"]) + source_pref + speed_bonus + role_bonus - travel_cost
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
						"conveyor_item_id": int(pickup_info.get("conveyor_item_id", -1)),
						"target": pickup_info["target"],
						"ps_cell": ps_info["cell"],
						"urgent": bool(urg["urgent"]),
						"urgency_score": float(urg["score"]),
					}

			# Candidate Type C: Restock shelves from Conveyor endpoint or Inbound Dock buffers (supports Heavy multi-slot!)
			var plan := _find_restock_plan(from_cell, shelf_cap, agv_cap)
			if not plan.is_empty():
				var r_score := float(plan.get("score", 10))
				var batch_n := int(plan.get("batch_skus", [plan.get("sku", "")]).size())
				var batch_bonus := float(batch_n - 1) * 14.0
				var conv_bonus := 7.0 if bool(plan.get("from_conveyor", false)) else 0.0
				var restock_role_bonus := float(tcfg.get("restock_utility_bonus", 0.0))
				var utility := restock_base + low_stock_bonus + batch_bonus + conv_bonus + restock_role_bonus - r_score * dist_w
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

			# Candidate Type D (M3-5): Reverse return orders - fetch parcel from Outbound dock, re-shelve it
			for order in orders:
				if not bool(order.get("reverse", false)):
					continue
				if str(order.get("state", "")) != "pending" or _order_qty_pending(order) <= 0:
					continue
				var r_cell: Vector2i = order.get("return_cell", Vector2i(-1, -1))
				if r_cell == Vector2i(-1, -1):
					continue
				var r_path := grid.find_path(from_cell, r_cell)
				if r_path.is_empty():
					continue
				var r_urg := _compute_order_urgency(order, sched_cfg)
				var r_utility := 44.0 + float(r_urg["score"]) + float(tcfg.get("restock_utility_bonus", 0.0)) * 0.5 - float(r_path.size()) * dist_w
				if r_utility > best_utility:
					best_utility = r_utility
					best_choice = {
						"kind": "return_pickup",
						"agv_idx": agv_idx,
						"idx_pos": idx_pos,
						"order": order,
						"path": r_path,
						"urgent": bool(r_urg["urgent"]),
						"urgency_score": float(r_urg["score"]),
					}

		if best_choice.is_empty():
			break

		var chosen_idx := int(best_choice["agv_idx"])
		var chosen: Dictionary = agvs[chosen_idx]
		var kind := str(best_choice["kind"])
		var assigned := false

		if kind == "order_to_outbound":
			var ps_cell: Vector2i = best_choice["ps_cell"]
			var ready_batch: Array = best_choice["ready_batch"]
			var p: Array[Vector2i] = best_choice["path"]
			var lead_order: Dictionary = ready_batch[0]["order"]
			var extra_oids: Array = []
			for k in range(ready_batch.size()):
				var j: Dictionary = ready_batch[k]["job"]
				var o: Dictionary = ready_batch[k]["order"]
				j["pickup_agv_id"] = int(chosen["id"])
				o["state"] = "delivering"
				o["agv_id"] = int(chosen["id"])
				if k > 0:
					extra_oids.append(int(o["id"]))
			chosen["state"] = "to_pickup"
			chosen["task_type"] = "order_to_outbound"
			chosen["is_restock"] = false
			chosen["order_id"] = int(lead_order["id"])
			chosen["batch_order_ids"] = extra_oids
			chosen["pick_station"] = ps_cell
			chosen["pickup_shelf"] = Vector2i(-1, -1)
			chosen["pickup_conveyor_item_id"] = -1
			chosen["dock_cell"] = Vector2i(-1, -1)
			chosen["target_cell"] = ps_cell
			chosen["path"] = p
			chosen["path_index"] = 1 if p.size() > 1 else 0
			chosen["dispatch_tag"] = ("批量发运×%d" % ready_batch.size()) if ready_batch.size() > 1 else ("急发运" if bool(best_choice["urgent"]) else "发运")
			chosen["priority"] = 240.0 + float(best_choice["urgency_score"])
			assigned = true
		elif kind == "conveyor_to_outbound":
			var c_item: Dictionary = best_choice["item"]
			var order: Dictionary = best_choice["order"]
			var p: Array[Vector2i] = best_choice["path"]
			c_item["reserved_agv_id"] = int(chosen["id"])
			order["state"] = "delivering"
			order["agv_id"] = int(chosen["id"])
			chosen["state"] = "to_pickup"
			chosen["task_type"] = "conveyor_to_outbound"
			chosen["is_restock"] = false
			chosen["order_id"] = int(order["id"])
			chosen["batch_order_ids"] = []
			chosen["pickup_conveyor_item_id"] = int(c_item["id"])
			chosen["pick_station"] = Vector2i(-1, -1)
			chosen["pickup_shelf"] = Vector2i(-1, -1)
			chosen["dock_cell"] = Vector2i(-1, -1)
			chosen["target_cell"] = c_item["cell"]
			chosen["path"] = p
			chosen["path_index"] = 1 if p.size() > 1 else 0
			chosen["dispatch_tag"] = "带端发运"
			chosen["priority"] = 245.0 + float(best_choice["urgency_score"])
			assigned = true
		elif kind == "order_to_pick":
			var order: Dictionary = best_choice["order"]
			var sku := str(best_choice["sku"])
			var best_shelf: Vector2i = best_choice["shelf"]
			var best_ib: Vector2i = best_choice["inbound"]
			var conv_iid := int(best_choice.get("conveyor_item_id", -1))
			var best_ps: Vector2i = best_choice["ps_cell"]
			var best_path: Array[Vector2i] = best_choice["path"]
			var ok_res := true
			if conv_iid != -1:
				var ci := _find_conveyor_item_by_id(conv_iid)
				if ci.is_empty() or int(ci.get("reserved_agv_id", -1)) != -1:
					ok_res = false
				else:
					ci["reserved_agv_id"] = int(chosen["id"])
			elif best_shelf != Vector2i(-1, -1):
				ok_res = grid.reserve_shelf_out(best_shelf, sku)
			elif best_ib != Vector2i(-1, -1):
				ok_res = _reserve_inbound_out(best_ib, sku)
			if ok_res:
				pick_stations[best_ps]["reserved_in"] = int(pick_stations[best_ps]["reserved_in"]) + 1
				order["qty_pending"] = maxi(0, _order_qty_pending(order) - 1)
				if int(order.get("qty_required", 1)) <= 1 or str(order["state"]) == "pending":
					order["state"] = "to_pick"
					order["agv_id"] = int(chosen["id"])
				order["from_shelf"] = best_shelf != Vector2i(-1, -1)
				order["pick_station"] = best_ps
				chosen["state"] = "to_pickup"
				chosen["task_type"] = "order_to_pick"
				chosen["is_restock"] = false
				chosen["order_id"] = int(order["id"])
				chosen["batch_order_ids"] = []
				chosen["pickup_shelf"] = best_shelf
				chosen["pickup_conveyor_item_id"] = conv_iid
				chosen["dock_cell"] = best_ib
				chosen["pick_station"] = best_ps
				chosen["target_cell"] = best_choice["target"]
				chosen["path"] = best_path
				chosen["path_index"] = 1 if best_path.size() > 1 else 0
				chosen["dispatch_tag"] = "带端取货" if conv_iid != -1 else ("急单" if bool(best_choice["urgent"]) else "近距")
				chosen["priority"] = 210.0 + float(best_choice["urgency_score"])
				assigned = true
		elif kind == "restock":
			var plan: Dictionary = best_choice["plan"]
			var shelf_cell: Vector2i = plan["shelf"]
			var r_path: Array[Vector2i] = plan["path"]
			if bool(plan.get("from_conveyor", false)):
				var conv_iid := int(plan["conveyor_item_id"])
				var sku := str(plan["sku"])
				var ci := _find_conveyor_item_by_id(conv_iid)
				if not ci.is_empty() and int(ci.get("reserved_agv_id", -1)) == -1:
					if grid.reserve_shelf_in(shelf_cell, shelf_cap, 1):
						ci["reserved_agv_id"] = int(chosen["id"])
						chosen["state"] = "to_pickup"
						chosen["task_type"] = "restock"
						chosen["is_restock"] = true
						chosen["restock_from_conveyor"] = true
						chosen["pickup_conveyor_item_id"] = conv_iid
						chosen["order_id"] = -1
						chosen["restock_sku"] = sku
						chosen["batch_restock_skus"] = [sku]
						chosen["pickup_shelf"] = shelf_cell
						chosen["pick_station"] = Vector2i(-1, -1)
						chosen["dock_cell"] = Vector2i(-1, -1)
						chosen["target_cell"] = ci["cell"]
						chosen["path"] = r_path
						chosen["path_index"] = 1 if r_path.size() > 1 else 0
						chosen["dispatch_tag"] = "带端补货"
						chosen["priority"] = 128.0
						assigned = true
			else:
				var ib_cell: Vector2i = plan["inbound"]
				var batch_skus: Array = plan.get("batch_skus", [str(plan["sku"])])
				var reserved_skus: Array[String] = []
				for bs in batch_skus:
					var bsid := str(bs)
					if _reserve_inbound_out(ib_cell, bsid):
						reserved_skus.append(bsid)
				if not reserved_skus.is_empty():
					if grid.reserve_shelf_in(shelf_cell, shelf_cap, reserved_skus.size()):
						chosen["state"] = "to_pickup"
						chosen["task_type"] = "restock"
						chosen["is_restock"] = true
						chosen["restock_from_conveyor"] = false
						chosen["pickup_conveyor_item_id"] = -1
						chosen["order_id"] = -1
						chosen["restock_sku"] = reserved_skus[0]
						chosen["batch_restock_skus"] = reserved_skus
						chosen["pickup_shelf"] = shelf_cell
						chosen["pick_station"] = Vector2i(-1, -1)
						chosen["dock_cell"] = ib_cell
						chosen["target_cell"] = ib_cell
						chosen["path"] = r_path
						chosen["path_index"] = 1 if r_path.size() > 1 else 0
						chosen["dispatch_tag"] = ("批量补货×%d" % reserved_skus.size()) if reserved_skus.size() > 1 else "补货"
						chosen["priority"] = 120.0 + float(reserved_skus.size() - 1) * 10.0
						assigned = true
					else:
						for bsid in reserved_skus:
							_release_inbound_out(ib_cell, bsid)
		elif kind == "return_pickup":
			var r_order: Dictionary = best_choice["order"]
			var r_path: Array[Vector2i] = best_choice["path"]
			r_order["state"] = "returning"
			r_order["agv_id"] = int(chosen["id"])
			r_order["qty_pending"] = 0
			chosen["state"] = "to_pickup"
			chosen["task_type"] = "return_to_shelf"
			chosen["is_restock"] = false
			chosen["order_id"] = int(r_order["id"])
			chosen["batch_order_ids"] = []
			chosen["pickup_shelf"] = Vector2i(-1, -1)
			chosen["pickup_conveyor_item_id"] = -1
			chosen["pick_station"] = Vector2i(-1, -1)
			chosen["dock_cell"] = r_order.get("return_cell", Vector2i(-1, -1))
			chosen["target_cell"] = r_order.get("return_cell", Vector2i(-1, -1))
			chosen["path"] = r_path
			chosen["path_index"] = 1 if r_path.size() > 1 else 0
			chosen["dispatch_tag"] = "逆向退货" if not bool(best_choice["urgent"]) else "退货加急"
			chosen["priority"] = 205.0 + float(best_choice["urgency_score"])
			assigned = true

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
	var best_conv_id := -1
	var best_target := Vector2i(-1, -1)

	# 1. Check unpacked conveyor endpoint items matching SKU (M2-1 AGV-Conveyor synergy)
	for c_item in conveyor_items:
		if bool(c_item.get("packed", false)) or not bool(c_item.get("at_endpoint", false)):
			continue
		if int(c_item.get("reserved_agv_id", -1)) != -1:
			continue
		if str(c_item.get("sku", "")) != sku:
			continue
		var c_cell: Vector2i = c_item["cell"]
		var p := grid.find_path(from_cell, c_cell)
		if p.size() > 0 and (best_path.is_empty() or p.size() < best_path.size()):
			best_path = p
			best_conv_id = int(c_item["id"])
			best_shelf = Vector2i(-1, -1)
			best_target = c_cell

	# 2. Check stocked shelves with unreserved matching SKU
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
				best_conv_id = -1
				best_target = adj

	if not best_path.is_empty():
		return {
			"path": best_path,
			"shelf": best_shelf,
			"inbound": Vector2i(-1, -1),
			"conveyor_item_id": best_conv_id,
			"target": best_target,
		}

	# 3. Fallback: pick from Inbound Dock buffer if it has an unreserved crate of this SKU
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

	return {
		"path": best_path,
		"shelf": Vector2i(-1, -1),
		"inbound": best_ib,
		"conveyor_item_id": -1,
		"target": best_target,
	}


func _find_restock_plan(from_cell: Vector2i, shelf_cap: int, max_carry: int = 1) -> Dictionary:
	var sku_counts := grid.get_sku_stock_counts()
	var best_plan: Dictionary = {}
	var best_score := 999999

	# 1. Check unpacked crates waiting at conveyor endpoints (M2-1 AGV-Conveyor synergy)
	for c_item in conveyor_items:
		if bool(c_item.get("packed", false)) or not bool(c_item.get("at_endpoint", false)):
			continue
		if int(c_item.get("reserved_agv_id", -1)) != -1:
			continue
		var sku := str(c_item.get("sku", ""))
		var c_cell: Vector2i = c_item["cell"]
		var c_path := grid.find_path(from_cell, c_cell)
		if c_path.is_empty():
			continue
		var shelf_cell := _find_best_restock_shelf_for_sku(c_cell, sku, shelf_cap)
		if shelf_cell == Vector2i(-1, -1):
			continue
		var global_stock := int(sku_counts.get(sku, 0))
		var score: int = c_path.size() + global_stock * 2 - 4
		if score < best_score:
			best_score = score
			best_plan = {
				"from_conveyor": true,
				"conveyor_item_id": int(c_item["id"]),
				"inbound": Vector2i(-1, -1),
				"shelf": shelf_cell,
				"sku": sku,
				"batch_skus": [sku],
				"path": c_path,
				"score": score,
			}

	# 2. Check Inbound Dock buffers (supports multi-slot batch restock for Heavy AGVs!)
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

		# Collect available unreserved SKUs at this inbound dock
		var avail_counts: Dictionary = {}
		for s in stock:
			var sid := str(s)
			if not avail_counts.has(sid):
				var cnt := _inbound_available_sku_count(ib_cell, sid)
				if cnt > 0:
					avail_counts[sid] = cnt

		for sku_var in avail_counts.keys():
			var sku := str(sku_var)
			var shelf_cell := _find_best_restock_shelf_for_sku(ib_cell, sku, shelf_cap)
			if shelf_cell == Vector2i(-1, -1):
				continue
			var free_slots := grid.get_shelf_free_slots(shelf_cell, shelf_cap)
			var target_n := mini(max_carry, free_slots)
			var batch: Array[String] = [sku]
			if target_n > 1:
				var rem_counts := avail_counts.duplicate()
				rem_counts[sku] = int(rem_counts[sku]) - 1
				# Fill remaining slots on the same Heavy AGV with SKUs accepted by this shelf
				for cand_sku_var in rem_counts.keys():
					var cand_sku := str(cand_sku_var)
					if not grid.shelf_accepts_sku(shelf_cell, cand_sku):
						continue
					while batch.size() < target_n and int(rem_counts[cand_sku]) > 0:
						batch.append(cand_sku)
						rem_counts[cand_sku] = int(rem_counts[cand_sku]) - 1
					if batch.size() >= target_n:
						break
			var global_stock := int(sku_counts.get(sku, 0))
			var score: int = ib_path.size() + dock_pen + global_stock * 2 - (batch.size() - 1) * 5
			if score < best_score:
				best_score = score
				best_plan = {
					"from_conveyor": false,
					"conveyor_item_id": -1,
					"inbound": ib_cell,
					"shelf": shelf_cell,
					"sku": sku,
					"batch_skus": batch,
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
	var drain_mult := maxf(0.25, 1.0 - get_tech_effect("drain_reduction"))
	var bat := maxf(0.0, float(agv.get("battery", 100.0)) - rate_per_sec * drain_mult * dt)
	agv["battery"] = bat
	if bat <= 0.001 and not bool(agv.get("battery_depleted_alerted", false)):
		agv["battery_depleted_alerted"] = true
		battery_depleted_alerts += 1
		events.append("low_battery")
		alerts.append("告警：AGV #%d 电量耗尽已降速，请检查充电桩！" % int(agv["id"]))
		_add_float_text(agv["world_pos"], "电量耗尽!", Color(0.99, 0.34, 0.36))


func _update_agvs(dt: float) -> void:
	var charge_rate := get_charger_rate()
	var agv_spd_upgrade_mult := get_agv_speed_mult()

	for agv in agvs:
		var tcfg := get_agv_type_cfg(str(agv.get("type", "standard")))
		var base_speed := float(tcfg.get("speed_cells_per_sec", 3.4)) * agv_spd_upgrade_mult * grid.cell_size
		var pickup_dur := float(tcfg.get("pickup_duration", 0.45))
		var drop_dur := float(tcfg.get("dropoff_duration", 0.35))
		var drain_move := float(tcfg.get("drain_move_per_sec", 2.2))
		var drain_carry := float(tcfg.get("drain_carry_per_sec", 3.6))
		var drain_idle := float(tcfg.get("drain_idle_per_sec", 0.15))
		var depleted_mult := float(tcfg.get("depleted_speed_multiplier", 0.38))
		var resume_th := get_resume_battery_threshold(str(agv.get("type", "standard")))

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
			var has_cargo := str(agv["carrying_sku"]) != "" or (agv.get("cargo", []) as Array).size() > 0
			var drain_rate := drain_carry if has_cargo else drain_move
			if not bool(agv.get("yielding", false)):
				_drain_agv_battery(agv, drain_rate, dt)
			else:
				_drain_agv_battery(agv, drain_idle, dt)
			var cargo_spd_mult := 1.0
			if has_cargo and int(agv.get("order_id", -1)) != -1:
				var c_oidx := _find_order_index(int(agv["order_id"]))
				if c_oidx != -1:
					cargo_spd_mult = clampf(float(orders[c_oidx].get("agv_speed_mult", 1.0)), 0.4, 2.0)
					if str(orders[c_oidx].get("order_type", "")) == "express":
						cargo_spd_mult *= float(tcfg.get("express_speed_mult", 1.0))
			var eff_speed := base_speed * cargo_spd_mult * (depleted_mult if float(agv.get("battery", 100.0)) <= 0.001 else 1.0)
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
		elif kind == "inbound" and str(agv["task_type"]) == "restock" and (agv.get("batch_restock_skus", []) as Array).size() <= 1:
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

	if tt == "return_to_shelf":
		var oidx := _find_order_index(int(agv["order_id"]))
		if oidx == -1:
			_abort_agv_task(agv, false)
			return
		var order: Dictionary = orders[oidx]
		if str(agv["dock_kind"]) == "outbound":
			_release_dock_claim(agv)
		var sku := str(order["sku"])
		var scap := get_building_capacity("shelf")
		var shelf_cell := _find_best_restock_shelf_for_sku(agv["grid_pos"], sku, scap)
		if shelf_cell == Vector2i(-1, -1) or not grid.reserve_shelf_in(shelf_cell, scap, 1):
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
			grid.release_shelf_in(shelf_cell, 1)
			_abort_agv_task(agv)
			return
		agv["cargo"] = [{"sku": sku, "packed": false, "order_id": int(order["id"])}]
		agv["carrying_sku"] = sku
		agv["carrying_packed"] = false
		agv["pickup_shelf"] = shelf_cell
		agv["target_cell"] = best_target
		agv["path"] = best_path
		agv["path_index"] = 1 if best_path.size() > 1 else 0
		agv["state"] = "to_dropoff"
		return

	if tt == "restock":
		var shelf_cell: Vector2i = agv["pickup_shelf"]
		var loaded_cargo: Array = []
		if bool(agv.get("restock_from_conveyor", false)):
			var conv_iid := int(agv.get("pickup_conveyor_item_id", -1))
			var taken := _consume_conveyor_item(conv_iid)
			if taken.is_empty():
				_abort_agv_task(agv)
				return
			conveyor_agv_pickups_total += 1
			loaded_cargo.append({"sku": str(taken["sku"]), "packed": false, "order_id": -1})
			agv["pickup_conveyor_item_id"] = -1
		else:
			var ib_cell: Vector2i = agv["dock_cell"]
			var batch_skus: Array = agv.get("batch_restock_skus", [])
			if batch_skus.is_empty() and str(agv["restock_sku"]) != "":
				batch_skus = [str(agv["restock_sku"])]
			var missed := 0
			for bs in batch_skus:
				var bsid := str(bs)
				if _consume_reserved_inbound_item(ib_cell, bsid):
					loaded_cargo.append({"sku": bsid, "packed": false, "order_id": -1})
				else:
					missed += 1
			if missed > 0:
				grid.release_shelf_in(shelf_cell, missed)
			if loaded_cargo.is_empty():
				_abort_agv_task(agv)
				return
			if loaded_cargo.size() > 1:
				heavy_batch_trips_total += 1

		var adj := grid.get_adjacent_walkable(shelf_cell)
		var best_path: Array[Vector2i] = []
		var best_target := Vector2i(-1, -1)
		for cell in adj:
			var p := grid.find_path(agv["grid_pos"], cell)
			if p.size() > 0 and (best_path.is_empty() or p.size() < best_path.size()):
				best_path = p
				best_target = cell
		if best_path.is_empty():
			grid.release_shelf_in(shelf_cell, loaded_cargo.size())
			_reset_agv_to_idle(agv)
			return
		agv["cargo"] = loaded_cargo
		agv["carrying_sku"] = str(loaded_cargo[0]["sku"])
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
		var conv_iid := int(agv.get("pickup_conveyor_item_id", -1))
		if conv_iid != -1:
			var taken := _consume_conveyor_item(conv_iid)
			if taken.is_empty():
				_abort_agv_task(agv)
				return
			conveyor_agv_pickups_total += 1
			agv["pickup_conveyor_item_id"] = -1
		elif shelf_cell != Vector2i(-1, -1):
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
		agv["cargo"] = [{"sku": sku, "packed": false, "order_id": int(order["id"])}]
		agv["carrying_sku"] = sku
		agv["carrying_packed"] = false
		agv["target_cell"] = ps_cell
		agv["path"] = p
		agv["path_index"] = 1 if p.size() > 1 else 0
		agv["state"] = "to_dropoff"
		return

	if tt == "conveyor_to_outbound":
		var oid := int(agv["order_id"])
		var oidx := _find_order_index(oid)
		var conv_iid := int(agv.get("pickup_conveyor_item_id", -1))
		var taken := _consume_conveyor_item(conv_iid)
		agv["pickup_conveyor_item_id"] = -1
		if oidx == -1 or taken.is_empty():
			_abort_agv_task(agv, false)
			return
		conveyor_agv_pickups_total += 1
		var order: Dictionary = orders[oidx]
		var sku := str(order["sku"])
		var ob_info := _find_best_outbound_dock(agv["grid_pos"])
		var best_ob: Vector2i = ob_info["cell"]
		var best_ob_path: Array[Vector2i] = ob_info["path"]
		if best_ob == Vector2i(-1, -1) or best_ob_path.is_empty():
			_abort_agv_task(agv)
			return
		order["state"] = "delivering"
		agv["task_type"] = "order_to_outbound"
		agv["cargo"] = [{"sku": sku, "packed": true, "order_id": oid}]
		agv["carrying_sku"] = sku
		agv["carrying_packed"] = true
		agv["dock_cell"] = best_ob
		agv["target_cell"] = best_ob
		agv["path"] = best_ob_path
		agv["path_index"] = 1 if best_ob_path.size() > 1 else 0
		agv["state"] = "to_dropoff"
		return

	if tt == "order_to_outbound":
		var all_oids: Array[int] = [int(agv["order_id"])]
		for boid in agv.get("batch_order_ids", []):
			all_oids.append(int(boid))
		var loaded_cargo: Array = []
		var valid_oids: Array[int] = []
		for oid in all_oids:
			var oidx := _find_order_index(oid)
			if oidx == -1:
				continue
			var order: Dictionary = orders[oidx]
			_remove_pick_station_job(oid, int(agv["id"]), false)
			if int(order.get("qty_required", 1)) <= 1:
				order["state"] = "delivering"
			loaded_cargo.append({"sku": str(order["sku"]), "packed": true, "order_id": oid})
			valid_oids.append(oid)
		if loaded_cargo.is_empty():
			_abort_agv_task(agv, false)
			return
		if loaded_cargo.size() > 1:
			heavy_batch_trips_total += 1

		var ob_info := _find_best_outbound_dock(agv["grid_pos"])
		var best_ob: Vector2i = ob_info["cell"]
		var best_ob_path: Array[Vector2i] = ob_info["path"]
		if best_ob == Vector2i(-1, -1) or best_ob_path.is_empty():
			_abort_agv_task(agv)
			return

		agv["order_id"] = valid_oids[0]
		agv["batch_order_ids"] = valid_oids.slice(1)
		agv["cargo"] = loaded_cargo
		agv["carrying_sku"] = str(loaded_cargo[0]["sku"])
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

	if tt == "return_to_shelf":
		var oid := int(agv["order_id"])
		var shelf_cell: Vector2i = agv["pickup_shelf"]
		var cargo: Array = agv.get("cargo", [])
		if cargo.is_empty() and str(agv["carrying_sku"]) != "":
			cargo = [{"sku": str(agv["carrying_sku"]), "packed": false, "order_id": oid}]
		grid.release_shelf_in(shelf_cell, maxi(1, cargo.size()))
		var scap := get_building_capacity("shelf")
		for c_entry in cargo:
			if grid.add_shelf_item(shelf_cell, str(c_entry["sku"]), scap):
				restocked_total += 1
		var res := _deliver_order_unit(oid, shelf_cell, false)
		if bool(res["completed"]):
			events.append("deliver")
			_add_float_text(agv["world_pos"], "退货入库 +%dG" % int(res["reward"]), Color(0.30, 0.92, 0.86))
		_reset_agv_to_idle(agv)
		return

	if tt == "restock":
		var shelf_cell: Vector2i = agv["pickup_shelf"]
		var cargo: Array = agv.get("cargo", [])
		if cargo.is_empty() and str(agv["carrying_sku"]) != "":
			cargo = [{"sku": str(agv["carrying_sku"]), "packed": false, "order_id": -1}]
		grid.release_shelf_in(shelf_cell, maxi(1, cargo.size()))
		var scap := get_building_capacity("shelf")
		for c_entry in cargo:
			if grid.add_shelf_item(shelf_cell, str(c_entry["sku"]), scap):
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
				var assist := float(get_agv_type_cfg(str(agv.get("type", "standard"))).get("pack_assist_mult", 1.0))
				var pack_mult := float(orders[oidx].get("pack_time_mult", 1.0))
				if assist > 1.0:
					pack_mult = maxf(0.3, pack_mult / assist)
					_add_float_text(agv["world_pos"], "协作打包提速", Color(0.96, 0.62, 0.86))
				st["jobs"].append({
					"order_id": oid,
					"sku": sku,
					"progress": 0.0,
					"status": "packing",
					"pickup_agv_id": -1,
					"pack_time_mult": pack_mult,
				})
				if int(orders[oidx].get("qty_required", 1)) <= 1:
					orders[oidx]["state"] = "packing"
					orders[oidx]["agv_id"] = -1
				orders[oidx]["pack_progress"] = 0.0
		_reset_agv_to_idle(agv)
		return

	if tt == "order_to_outbound":
		var cargo_list: Array = agv.get("cargo", [])
		var deliver_oids: Array[int] = []
		for ce in cargo_list:
			var coid := int(ce.get("order_id", -1))
			if coid != -1:
				deliver_oids.append(coid)
		if deliver_oids.is_empty():
			if int(agv["order_id"]) != -1:
				deliver_oids.append(int(agv["order_id"]))
			for boid in agv.get("batch_order_ids", []):
				deliver_oids.append(int(boid))
		var total_reward := 0
		var delivered_n := 0
		for oid in deliver_oids:
			var res := _deliver_order_unit(oid, finished_dock_cell, false)
			if bool(res["completed"]):
				total_reward += int(res["reward"])
				delivered_n += 1
		if delivered_n > 0:
			events.append("deliver")
			var txt := ("+%dG (×%d)" % [total_reward, delivered_n]) if delivered_n > 1 else ("+%dG" % total_reward)
			_add_float_text(agv["world_pos"], txt, Color(0.28, 0.94, 0.56))
		_reset_agv_to_idle(agv)
		return


func _reset_agv_to_idle(agv: Dictionary) -> void:
	_release_charger_claim(agv)
	agv["state"] = "idle"
	agv["task_type"] = ""
	agv["order_id"] = -1
	agv["batch_order_ids"] = []
	agv["carrying_sku"] = ""
	agv["carrying_packed"] = false
	agv["cargo"] = []
	agv["pickup_shelf"] = Vector2i(-1, -1)
	agv["pickup_conveyor_item_id"] = -1
	agv["pick_station"] = Vector2i(-1, -1)
	agv["dock_cell"] = Vector2i(-1, -1)
	agv["dock_kind"] = ""
	agv["next_action"] = ""
	agv["wait_timer"] = 0.0
	agv["is_restock"] = false
	agv["restock_sku"] = ""
	agv["batch_restock_skus"] = []
	agv["restock_from_conveyor"] = false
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
	var conv_iid := int(agv.get("pickup_conveyor_item_id", -1))

	_release_dock_claim(agv)
	_release_charger_claim(agv)
	if conv_iid != -1:
		_release_conveyor_item_reservation(conv_iid, int(agv["id"]))

	if tt == "restock":
		var batch_skus: Array = agv.get("batch_restock_skus", [])
		if carrying == "" and not bool(agv.get("restock_from_conveyor", false)):
			if batch_skus.size() > 0:
				for bs in batch_skus:
					_release_inbound_out(dock_cell, str(bs))
			elif str(agv["restock_sku"]) != "":
				_release_inbound_out(dock_cell, str(agv["restock_sku"]))
		var rel_n := maxi(1, (agv.get("cargo", []) as Array).size() if carrying != "" else maxi(1, batch_skus.size()))
		grid.release_shelf_in(shelf_cell, rel_n)
	elif tt == "return_to_shelf":
		var oidx := _find_order_index(oid)
		if carrying != "" and shelf_cell != Vector2i(-1, -1):
			grid.release_shelf_in(shelf_cell, 1)
		if restore_order and oidx != -1:
			orders[oidx]["state"] = "pending"
			orders[oidx]["agv_id"] = -1
			orders[oidx]["qty_pending"] = maxi(1, int(orders[oidx].get("qty_required", 1)))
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
			var req := maxi(1, int(orders[oidx].get("qty_required", 1)))
			orders[oidx]["qty_pending"] = mini(req, _order_qty_pending(orders[oidx]) + 1)
			if req <= 1:
				orders[oidx]["state"] = "pending"
				orders[oidx]["agv_id"] = -1
				orders[oidx]["pick_station"] = Vector2i(-1, -1)
	elif tt == "conveyor_to_outbound":
		var oidx := _find_order_index(oid)
		if restore_order and oidx != -1:
			if _find_conveyor_item_index(conv_iid) != -1:
				orders[oidx]["state"] = "on_conveyor"
			else:
				var req := maxi(1, int(orders[oidx].get("qty_required", 1)))
				orders[oidx]["qty_pending"] = mini(req, _order_qty_pending(orders[oidx]) + 1)
				if req <= 1:
					orders[oidx]["state"] = "pending"
			orders[oidx]["agv_id"] = -1
	elif tt == "order_to_outbound":
		var all_oids: Array[int] = []
		var cargo_list: Array = agv.get("cargo", [])
		if cargo_list.size() > 0:
			for ce in cargo_list:
				var coid := int(ce.get("order_id", -1))
				if coid != -1:
					all_oids.append(coid)
		else:
			if oid != -1:
				all_oids.append(oid)
			for boid in agv.get("batch_order_ids", []):
				all_oids.append(int(boid))
		for one_oid in all_oids:
			var oidx := _find_order_index(one_oid)
			if carrying == "":
				_clear_pick_job_pickup_agv(one_oid, int(agv["id"]))
				if restore_order and oidx != -1 and int(orders[oidx].get("qty_required", 1)) <= 1:
					orders[oidx]["state"] = "packed"
					orders[oidx]["agv_id"] = -1
			else:
				if restore_order and oidx != -1:
					var req := maxi(1, int(orders[oidx].get("qty_required", 1)))
					orders[oidx]["qty_pending"] = mini(req, _order_qty_pending(orders[oidx]) + 1)
					if req <= 1:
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


func _finish_timed_mode() -> void:
	game_over = true
	game_over_kind = "complete"
	game_over_reason = "限时冲榜结束：第 %d 天，总营收 %dG，完成 %d 单。" % [get_day_index(), total_earned, completed_orders]
	events.append("event_reward")


func _check_fail_conditions() -> void:
	if game_over:
		return
	if timeouts >= max_timeouts:
		game_over = true
		game_over_kind = "fail"
		game_over_reason = "订单超时达到上限（%d/%d），仓库信誉归零。" % [timeouts, max_timeouts]
		events.append("gameover")
	elif gold < get_bankruptcy_line():
		game_over = true
		game_over_kind = "fail"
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
		WarehouseGrid.TileType.CONVEYOR:
			return "conveyor"
		WarehouseGrid.TileType.SORTER:
			return "sorter"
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


# --- M3-7: Full save / load (versioned, JSON-safe) ---

const SAVE_FORMAT_VERSION := 1

const _SAVE_SCALAR_INTS: Array[String] = [
	"gold", "completed_orders", "packed_orders_total", "restocked_total",
	"timeouts", "total_earned", "max_dock_queue_seen", "dock_queue_switches",
	"scheduler_dispatches", "urgent_dispatches", "avoidance_yields",
	"avoidance_repaths", "avoidance_sidesteps", "charges_completed_total",
	"battery_depleted_alerts", "conveyor_moved_cells_total",
	"conveyor_delivered_total", "conveyor_routed_to_pick_total",
	"conveyor_restocked_total", "sorter_routed_total",
	"conveyor_agv_pickups_total", "heavy_batch_trips_total",
	"upgrades_purchased_total", "expansions_unlocked_total",
	"early_bonuses_earned_total", "events_triggered_total",
	"events_succeeded_total", "event_bonus_earned_total",
	"tech_researched_total", "no_timeout_streak", "best_no_timeout_streak",
	"peak_gold", "peak_agv_count", "built_shelf_total", "built_conveyor_total",
	"upkeep_cycles_paid", "shelf_picks_total", "max_timeouts",
	"event_orders_completed", "event_timeouts_occurred", "event_cycle_idx",
]

const _SAVE_SCALAR_FLOATS: Array[String] = [
	"elapsed_time", "remaining_time", "time_limit_sec", "sim_speed",
	"peak_agv_utilization_pct", "conveyor_phase", "upkeep_timer",
	"agv_busy_time", "agv_total_time", "event_timer", "event_duration",
	"event_cooldown", "max_cell_traffic", "_order_spawn_timer",
]

const _AGV_CELL_KEYS: Array[String] = [
	"grid_pos", "pickup_shelf", "pick_station", "dock_cell",
	"target_cell", "reserved_cell", "charger_cell",
]


func _enc_cell(cell: Vector2i) -> String:
	return "%d,%d" % [cell.x, cell.y]


func _dec_cell(value: Variant) -> Vector2i:
	if typeof(value) == TYPE_STRING:
		var parts := String(value).split(",", false)
		if parts.size() == 2:
			return Vector2i(int(parts[0]), int(parts[1]))
	elif typeof(value) == TYPE_ARRAY:
		var arr: Array = value
		if arr.size() >= 2:
			return Vector2i(int(arr[0]), int(arr[1]))
	elif typeof(value) == TYPE_DICTIONARY:
		var d: Dictionary = value
		return Vector2i(int(d.get("x", 0)), int(d.get("y", 0)))
	return Vector2i(-1, -1)


func _enc_cell_list(cells: Array) -> Array:
	var out: Array = []
	for c in cells:
		out.append(_enc_cell(c))
	return out


func _dec_cell_list(cells: Variant) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if typeof(cells) != TYPE_ARRAY:
		return out
	for c in cells:
		out.append(_dec_cell(c))
	return out


func _enc_cell_store(store: Dictionary) -> Array:
	var out: Array = []
	for key in store.keys():
		var cell: Vector2i = key
		var rec: Dictionary = (store[key] as Dictionary).duplicate(true)
		rec["cell"] = _enc_cell(cell)
		out.append(rec)
	return out


func _cast_like(current: Variant, incoming: Variant) -> Variant:
	match typeof(current):
		TYPE_INT:
			return int(incoming)
		TYPE_FLOAT:
			return float(incoming)
		TYPE_BOOL:
			return bool(incoming)
		TYPE_STRING:
			return str(incoming)
		TYPE_VECTOR2I:
			return _dec_cell(incoming)
		TYPE_VECTOR2:
			if typeof(incoming) == TYPE_ARRAY and (incoming as Array).size() >= 2:
				return Vector2(float(incoming[0]), float(incoming[1]))
			return current
	return incoming


func _merge_record(target: Dictionary, saved: Dictionary, skip: Array[String] = []) -> void:
	for key in target.keys():
		if skip.has(key) or not saved.has(key):
			continue
		var cur: Variant = target[key]
		if typeof(cur) == TYPE_ARRAY:
			if typeof(saved[key]) == TYPE_ARRAY:
				target[key] = saved[key]
		elif typeof(cur) == TYPE_DICTIONARY:
			if typeof(saved[key]) == TYPE_DICTIONARY:
				target[key] = saved[key]
		else:
			target[key] = _cast_like(cur, saved[key])


func save_state() -> Dictionary:
	var shelf_data := {}
	for cell_var in grid.shelf_stock.keys():
		var cell: Vector2i = cell_var
		if grid.get_tile(cell) != WarehouseGrid.TileType.SHELF:
			continue
		var stock: Array = grid.shelf_stock.get(cell, [])
		var reserved_out: Array = grid.shelf_reserved_out.get(cell, [])
		shelf_data[_enc_cell(cell)] = {
			"stock": stock.duplicate(),
			"filter": str(grid.shelf_filter.get(cell, "")),
			"reserved_in": int(grid.shelf_reserved_in.get(cell, 0)),
			"reserved_out": reserved_out.duplicate(),
		}

	var scalars := {}
	for key in _SAVE_SCALAR_INTS:
		scalars[key] = int(get(key))
	for key in _SAVE_SCALAR_FLOATS:
		scalars[key] = float(get(key))
	scalars["event_state"] = event_state
	scalars["current_event_id"] = current_event_id
	scalars["last_event_summary"] = last_event_summary
	scalars["mode_name"] = mode_name

	var agv_data: Array = []
	for agv in agvs:
		var rec := {}
		for key in agv.keys():
			if _AGV_CELL_KEYS.has(str(key)):
				rec[key] = _enc_cell(agv[key])
			elif str(key) == "world_pos":
				var wp: Vector2 = agv[key]
				rec[key] = [wp.x, wp.y]
			elif str(key) == "path":
				rec[key] = _enc_cell_list(agv[key])
			elif typeof(agv[key]) == TYPE_DICTIONARY:
				rec[key] = (agv[key] as Dictionary).duplicate(true)
			elif typeof(agv[key]) == TYPE_ARRAY:
				rec[key] = (agv[key] as Array).duplicate(true)
			else:
				rec[key] = agv[key]
		agv_data.append(rec)

	var order_data: Array = []
	for order in orders:
		var rec := order.duplicate(true)
		rec["pick_station"] = _enc_cell(order.get("pick_station", Vector2i(-1, -1)))
		rec["return_cell"] = _enc_cell(order.get("return_cell", Vector2i(-1, -1)))
		order_data.append(rec)

	var item_data: Array = []
	for item in conveyor_items:
		var rec := item.duplicate(true)
		rec["cell"] = _enc_cell(item["cell"])
		rec["last_sorter_cell"] = _enc_cell(item.get("last_sorter_cell", Vector2i(-1, -1)))
		var wp: Vector2 = item.get("world_pos", Vector2.ZERO)
		rec["world_pos"] = [wp.x, wp.y]
		item_data.append(rec)

	var tech_keys: Array = tech_unlocked.keys()
	var expand_ids: Array = []
	for zone in expansion_zones:
		if bool(zone.get("unlocked", false)):
			expand_ids.append(str(zone.get("id", "")))

	return {
		"save_version": SAVE_FORMAT_VERSION,
		"map_id": get_current_map_id(),
		"game_mode": game_mode,
		"scalars": scalars,
		"grid": {
			"width": grid.width,
			"height": grid.height,
			"cell_size": grid.cell_size,
			"tiles": Array(grid.tiles),
			"dirs": Array(grid.tile_dirs),
			"shelves": shelf_data,
			"blocked": _enc_cell_list(grid.blocked_cells.keys()),
		},
		"agvs": agv_data,
		"orders": order_data,
		"conveyor_items": item_data,
		"pick_stations": _enc_cell_store(pick_stations),
		"inbound_docks": _enc_cell_store(inbound_docks),
		"outbound_docks": _enc_cell_store(outbound_docks),
		"chargers": _enc_cell_store(chargers),
		"sorters": _enc_cell_store(sorters),
		"upgrade_levels": upgrade_levels.duplicate(),
		"tech_unlocked": tech_keys,
		"expansion_unlocked": expand_ids,
		"ledger": ledger.duplicate(),
		"ledger_entries": ledger_entries.slice(maxi(0, ledger_entries.size() - 60)),
		"type_stats": {
			"spawned": orders_spawned_by_type.duplicate(),
			"completed": orders_completed_by_type.duplicate(),
			"timeouts": timeouts_by_type.duplicate(),
		},
		"event": {
			"cooldown": event_cooldown,
			"cfg": current_event_cfg.duplicate(true),
			"maintenance": _enc_cell_list(maintenance_cells),
			"bonus_earned": event_bonus_earned_total,
		},
		"next_ids": {
			"agv": _next_agv_id,
			"order": _next_order_id,
			"conveyor_item": _next_conveyor_item_id,
		},
		"rng_state": str(_rng.state),
	}


func validate_save_state(data: Variant) -> Dictionary:
	if typeof(data) != TYPE_DICTIONARY:
		return {"ok": false, "error": "存档状态不是字典"}
	var d: Dictionary = data
	var ver := int(d.get("save_version", -1))
	if ver < 1 or ver > SAVE_FORMAT_VERSION:
		return {"ok": false, "error": "状态版本不支持 (v%d)" % ver}
	var g: Variant = d.get("grid")
	if typeof(g) != TYPE_DICTIONARY:
		return {"ok": false, "error": "缺少网格数据"}
	var grid_d: Dictionary = g
	var w := int(grid_d.get("width", 0))
	var h := int(grid_d.get("height", 0))
	if w < 6 or w > 64 or h < 4 or h > 64:
		return {"ok": false, "error": "网格尺寸非法 (%dx%d)" % [w, h]}
	var tiles: Variant = grid_d.get("tiles")
	var dirs: Variant = grid_d.get("dirs")
	if typeof(tiles) != TYPE_ARRAY or (tiles as Array).size() != w * h:
		return {"ok": false, "error": "地块数组长度不符"}
	if typeof(dirs) != TYPE_ARRAY or (dirs as Array).size() != w * h:
		return {"ok": false, "error": "朝向数组长度不符"}
	for t in tiles:
		var tv := int(t)
		if tv < 0 or tv > WarehouseGrid.TileType.LOCKED:
			return {"ok": false, "error": "地块类型越界 (%d)" % tv}
	for dv in dirs:
		var dvv := int(dv)
		if dvv < 0 or dvv > 3:
			return {"ok": false, "error": "地块朝向越界 (%d)" % dvv}
	var agv_list: Variant = d.get("agvs", [])
	var order_list: Variant = d.get("orders", [])
	if typeof(agv_list) != TYPE_ARRAY or (agv_list as Array).size() > 128:
		return {"ok": false, "error": "机器人列表非法"}
	if typeof(order_list) != TYPE_ARRAY or (order_list as Array).size() > 128:
		return {"ok": false, "error": "订单列表非法"}
	for a in agv_list:
		if typeof(a) != TYPE_DICTIONARY or not (a as Dictionary).has("grid_pos"):
			return {"ok": false, "error": "机器人记录缺少坐标"}
	for o in order_list:
		if typeof(o) != TYPE_DICTIONARY or int((o as Dictionary).get("id", -1)) < 0:
			return {"ok": false, "error": "订单记录缺少编号"}
	var map_id := str(d.get("map_id", ""))
	if map_id == "":
		return {"ok": false, "error": "存档缺少地图标识"}
	return {"ok": true, "error": ""}


func load_state(data: Dictionary) -> Dictionary:
	var check := validate_save_state(data)
	if not bool(check["ok"]):
		return check

	var map_id := str(data.get("map_id", ""))
	var map_path := ""
	for m in get_available_maps():
		if str(m.get("id", "")) == map_id:
			map_path = str(m.get("path", ""))
			break
	if map_path != "" and get_current_map_id() != map_id:
		load_config(CONFIG_PATH, map_path)
		reset()
	else:
		reset()

	var scalars: Dictionary = data.get("scalars", {})
	for key in _SAVE_SCALAR_INTS:
		if scalars.has(key):
			set(key, int(scalars[key]))
	for key in _SAVE_SCALAR_FLOATS:
		if scalars.has(key):
			set(key, float(scalars[key]))
	event_state = str(scalars.get("event_state", "idle"))
	current_event_id = str(scalars.get("current_event_id", ""))
	last_event_summary = str(scalars.get("last_event_summary", ""))
	mode_name = str(scalars.get("mode_name", mode_name))
	game_over = false
	game_over_reason = ""
	game_over_kind = "fail"
	paused = false

	var g: Dictionary = data["grid"]
	for i in range(grid.width * grid.height):
		var cell := Vector2i(i % grid.width, i / grid.width)
		grid.set_tile(cell, int(g["tiles"][i]), int(g["dirs"][i]))

	var shelves: Variant = g.get("shelves", {})
	if typeof(shelves) == TYPE_DICTIONARY:
		for key in (shelves as Dictionary).keys():
			var cell := _dec_cell(key)
			if grid.get_tile(cell) != WarehouseGrid.TileType.SHELF:
				continue
			var rec: Dictionary = shelves[key]
			var stock: Variant = rec.get("stock", [])
			grid.shelf_stock[cell] = (stock as Array).duplicate() if typeof(stock) == TYPE_ARRAY else []
			grid.shelf_filter[cell] = str(rec.get("filter", ""))
			grid.shelf_reserved_in[cell] = int(rec.get("reserved_in", 0))
			var res_out: Variant = rec.get("reserved_out", [])
			grid.shelf_reserved_out[cell] = (res_out as Array).duplicate() if typeof(res_out) == TYPE_ARRAY else []

	grid.blocked_cells.clear()
	var blocked := _dec_cell_list(g.get("blocked", []))
	grid.set_blocked_cells(blocked)

	# Rebuild building dictionaries from the restored tile map, then merge saved fields.
	pick_stations.clear()
	inbound_docks.clear()
	outbound_docks.clear()
	chargers.clear()
	sorters.clear()
	var dock_idx := 0
	for y in range(grid.height):
		for x in range(grid.width):
			var cell := Vector2i(x, y)
			match grid.get_tile(cell):
				WarehouseGrid.TileType.PICK_STATION:
					_register_pick_station(cell)
				WarehouseGrid.TileType.INBOUND:
					_register_inbound_dock(cell, dock_idx)
					dock_idx += 1
				WarehouseGrid.TileType.OUTBOUND:
					_register_outbound_dock(cell)
				WarehouseGrid.TileType.CHARGER:
					_register_charger(cell)
				WarehouseGrid.TileType.SORTER:
					_register_sorter(cell, grid.get_tile_dir(cell), "auto")
	_merge_cell_store(pick_stations, data.get("pick_stations", []))
	_merge_cell_store(inbound_docks, data.get("inbound_docks", []))
	_merge_cell_store(outbound_docks, data.get("outbound_docks", []))
	_merge_cell_store(chargers, data.get("chargers", []))
	_merge_cell_store(sorters, data.get("sorters", []))

	agvs.clear()
	for entry in data.get("agvs", []):
		var rec: Dictionary = entry
		var cell := _dec_cell(rec.get("grid_pos", [1, 1]))
		if not grid.in_bounds(cell):
			cell = Vector2i(1, 1)
		var tpl := _spawn_agv_at(cell, str(rec.get("type", "")))
		_merge_record(tpl, rec, ["path", "world_pos"])
		var path: Array[Vector2i] = []
		var raw_path: Variant = rec.get("path", [])
		if typeof(raw_path) == TYPE_ARRAY:
			for pair in (raw_path as Array):
				if typeof(pair) == TYPE_ARRAY and (pair as Array).size() >= 2:
					path.append(Vector2i(int(pair[0]), int(pair[1])))
		tpl["path"] = path
		var wp: Variant = rec.get("world_pos", [])
		if typeof(wp) == TYPE_ARRAY and (wp as Array).size() >= 2:
			tpl["world_pos"] = Vector2(float(wp[0]), float(wp[1]))
		else:
			tpl["world_pos"] = grid.cell_to_world(cell)

	orders.clear()
	for entry in data.get("orders", []):
		orders.append(_dec_order(entry))

	conveyor_items.clear()
	for entry in data.get("conveyor_items", []):
		var item: Dictionary = entry
		var rec := item.duplicate(true)
		rec["cell"] = _dec_cell(item.get("cell", []))
		rec["last_sorter_cell"] = _dec_cell(item.get("last_sorter_cell", []))
		var wp2: Variant = item.get("world_pos", [])
		if typeof(wp2) == TYPE_ARRAY and (wp2 as Array).size() >= 2:
			rec["world_pos"] = Vector2(float(wp2[0]), float(wp2[1]))
		else:
			rec["world_pos"] = grid.cell_to_world(rec["cell"])
		rec["from_dir"] = int(rec.get("from_dir", -1))
		rec["out_dir"] = int(rec.get("out_dir", 0))
		rec["progress"] = clampf(float(rec.get("progress", 0.08)), 0.0, 1.0)
		rec["at_endpoint"] = bool(rec.get("at_endpoint", false))
		rec["reserved_agv_id"] = int(rec.get("reserved_agv_id", -1))
		rec["order_id"] = int(rec.get("order_id", -1))
		conveyor_items.append(rec)

	var upgrade_src: Variant = data.get("upgrade_levels", {})
	upgrade_levels.clear()
	for uk in get_upgrade_order():
		upgrade_levels[uk] = 0
	if typeof(upgrade_src) == TYPE_DICTIONARY:
		for uk in (upgrade_src as Dictionary).keys():
			if upgrade_levels.has(uk):
				upgrade_levels[uk] = int(upgrade_src[uk])

	tech_unlocked.clear()
	for tid in data.get("tech_unlocked", []):
		tech_unlocked[str(tid)] = true

	var unlocked_ids: Dictionary = {}
	for zid in data.get("expansion_unlocked", []):
		unlocked_ids[str(zid)] = true
	for zone in expansion_zones:
		zone["unlocked"] = unlocked_ids.has(str(zone.get("id", "")))

	var ledger_src: Variant = data.get("ledger", {})
	if typeof(ledger_src) == TYPE_DICTIONARY:
		for lk in ledger.keys():
			ledger[lk] = int((ledger_src as Dictionary).get(lk, 0))
	ledger_entries.clear()
	var entries: Variant = data.get("ledger_entries", [])
	if typeof(entries) == TYPE_ARRAY:
		for e in (entries as Array):
			if typeof(e) == TYPE_DICTIONARY:
				var er: Dictionary = e
				ledger_entries.append({
					"category": str(er.get("category", "")),
					"amount": int(er.get("amount", 0)),
					"label": str(er.get("label", "")),
				})

	var stats: Variant = data.get("type_stats", {})
	if typeof(stats) == TYPE_DICTIONARY:
		_restore_int_map(orders_spawned_by_type, (stats as Dictionary).get("spawned", {}))
		_restore_int_map(orders_completed_by_type, (stats as Dictionary).get("completed", {}))
		_restore_int_map(timeouts_by_type, (stats as Dictionary).get("timeouts", {}))

	var ev: Variant = data.get("event", {})
	if typeof(ev) == TYPE_DICTIONARY:
		event_cooldown = float((ev as Dictionary).get("cooldown", event_cooldown))
		event_bonus_earned_total = int((ev as Dictionary).get("bonus_earned", 0))
		var cfg_src: Variant = (ev as Dictionary).get("cfg", {})
		current_event_cfg = (cfg_src as Dictionary).duplicate(true) if typeof(cfg_src) == TYPE_DICTIONARY else {}
		maintenance_cells = _dec_cell_list((ev as Dictionary).get("maintenance", []))

	var ids: Variant = data.get("next_ids", {})
	if typeof(ids) == TYPE_DICTIONARY:
		_next_agv_id = maxi(1, int((ids as Dictionary).get("agv", 1)))
		_next_order_id = maxi(1, int((ids as Dictionary).get("order", 1)))
		_next_conveyor_item_id = maxi(1, int((ids as Dictionary).get("conveyor_item", 1)))
	var rng_state := int(str(data.get("rng_state", "0")))
	if rng_state != 0:
		_rng.state = rng_state

	float_texts.clear()
	events.clear()
	alerts.clear()
	_dispatch_tasks()
	return {"ok": true, "error": "", "map_id": get_current_map_id(), "agvs": agvs.size(), "orders": orders.size()}


func _merge_cell_store(store: Dictionary, saved: Variant) -> void:
	if typeof(saved) != TYPE_ARRAY:
		return
	for entry in (saved as Array):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var rec: Dictionary = entry
		var cell := _dec_cell(rec.get("cell", []))
		if not store.has(cell):
			continue
		var target: Dictionary = store[cell]
		_merge_record(target, rec, ["cell"])


func _restore_int_map(target: Dictionary, src: Variant) -> void:
	if typeof(src) != TYPE_DICTIONARY:
		return
	for key in (src as Dictionary).keys():
		target[str(key)] = int(src[key])


func _dec_order(entry: Variant) -> Dictionary:
	var e: Dictionary = entry if typeof(entry) == TYPE_DICTIONARY else {}
	var qty := maxi(1, int(e.get("qty_required", 1)))
	var state := str(e.get("state", "pending"))
	if not ["pending", "assigned", "to_pick", "picking", "to_outbound", "dropping", "packed"].has(state):
		state = "pending"
	return {
		"id": int(e.get("id", -1)),
		"sku": str(e.get("sku", "elec")),
		"order_type": str(e.get("order_type", "normal")),
		"type_name": str(e.get("type_name", "普通件")),
		"type_label": str(e.get("type_label", "普通")),
		"type_color": str(e.get("type_color", "#38bdf8")),
		"type_icon": str(e.get("type_icon", "ico_list")),
		"reverse": bool(e.get("reverse", false)),
		"return_cell": _dec_cell(e.get("return_cell", [])),
		"reward": int(e.get("reward", 10)),
		"penalty": int(e.get("penalty", 5)),
		"deadline": maxf(1.0, float(e.get("deadline", 30.0))),
		"time_left": maxf(0.0, float(e.get("time_left", 30.0))),
		"qty_required": qty,
		"qty_pending": clampi(int(e.get("qty_pending", qty)), 0, qty),
		"qty_delivered": clampi(int(e.get("qty_delivered", 0)), 0, qty),
		"pack_time_mult": float(e.get("pack_time_mult", 1.0)),
		"agv_speed_mult": float(e.get("agv_speed_mult", 1.0)),
		"early_bonus_ratio": float(e.get("early_bonus_ratio", 0.0)),
		"early_threshold_ratio": float(e.get("early_threshold_ratio", 0.35)),
		"priority_bonus": float(e.get("priority_bonus", 0.0)),
		"state": state,
		"agv_id": int(e.get("agv_id", -1)),
		"from_shelf": bool(e.get("from_shelf", false)),
		"pick_station": _dec_cell(e.get("pick_station", [])),
		"pack_progress": clampf(float(e.get("pack_progress", 0.0)), 0.0, 1.0),
	}
