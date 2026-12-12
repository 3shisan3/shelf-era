extends SceneTree

var _failures: Array[String] = []


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		printerr("[FAIL] %s" % msg)
	else:
		print("[PASS] %s" % msg)


func _initialize() -> void:
	print("=== Shelf Era Headless Self-Check (M0 + M1 + M2-1..M2-6) ===")

	# 1. ConfigLoader: valid externalized tables + map load with 0 warnings
	var valid_bundle := ConfigLoader.load_bundle("res://data/config.json")
	_assert(not bool(valid_bundle["used_fallback"]), "ConfigLoader loads data/*.json + starter_warehouse.json cleanly without fallback")
	_assert(valid_bundle["warnings"].is_empty(), "ConfigLoader emitted 0 warnings on valid tables")

	# 2. ConfigLoader: missing/broken config triggers safe default fallback
	var broken_bundle := ConfigLoader.load_bundle("res://data/does_not_exist.json")
	_assert(bool(broken_bundle["used_fallback"]), "ConfigLoader flags fallback on missing config file")
	var fb_cfg: Dictionary = broken_bundle["config"]
	_assert(int(fb_cfg.get("grid", {}).get("width", 0)) >= 6, "ConfigLoader fallback provides valid grid width")

	# 3. Simulation initialization from JSON bundle
	var sim := WarehouseSimulation.new()
	_assert(sim.gold == 320, "Initial gold matches data/config.json (320)")
	_assert(sim.agvs.size() == 3, "Initial AGV count matches starter_warehouse.json (3)")
	_assert(sim.orders.size() == 3, "Initial orders match data/orders.json (3)")
	_assert(sim.get_sku_list().size() >= 4, "M1-1: >= 4 SKUs loaded from data/orders.json (%d)" % sim.get_sku_list().size())
	_assert(sim.inbound_docks.size() >= 2 and sim.outbound_docks.size() >= 2, "M1-3: Multi-dock initialized (in=%d, out=%d)" % [sim.inbound_docks.size(), sim.outbound_docks.size()])
	_assert(sim.pick_stations.size() >= 2, "M1-2: Pick stations initialized (%d)" % sim.pick_stations.size())

	# 4. M1-1: Shelf multi-SKU storage, capacity cap, filter, build/demolish refund
	var open_cell := Vector2i(4, 4)
	var b_res := sim.try_build(open_cell, "shelf")
	_assert(bool(b_res["ok"]), "Building shelf on open cell (4,4) succeeds")
	_assert(sim.grid.get_tile(open_cell) == WarehouseGrid.TileType.SHELF, "Grid stores SHELF in flat array")
	_assert(sim.gold == 280, "Gold deducted by shelf cost (320 -> 280)")

	var shelf_cap := sim.get_building_capacity("shelf")
	var added_all := true
	for sku_id in ["elec", "pack", "part", "med"]:
		if not sim.grid.add_shelf_item(open_cell, sku_id, shelf_cap):
			added_all = false
	_assert(added_all and sim.grid.shelf_stock[open_cell].size() == shelf_cap, "M1-1: Shelf stores 4 distinct SKUs up to capacity (%d)" % shelf_cap)
	_assert(not sim.grid.add_shelf_item(open_cell, "elec", shelf_cap), "M1-1: Shelf strictly enforces capacity upper limit")

	var next_flt := sim.cycle_shelf_filter(open_cell)
	_assert(next_flt == "elec" and sim.grid.shelf_accepts_sku(open_cell, "elec") and not sim.grid.shelf_accepts_sku(open_cell, "pack"), "M1-1: Shelf SKU filter restricts accepted SKU")

	var dup_res := sim.try_build(open_cell, "shelf")
	_assert(not bool(dup_res["ok"]), "Building on occupied cell is rejected")

	var d_res := sim.try_demolish(open_cell)
	_assert(bool(d_res["ok"]) and int(d_res["refund"]) == 20, "Demolishing shelf refunds 50% (20G)")
	_assert(sim.gold == 300, "Gold updated after demolish refund (280 -> 300)")

	var dock_del := sim.try_demolish(Vector2i(0, 3))
	_assert(not bool(dock_del["ok"]), "Demolishing fixed inbound dock is rejected")

	# 5. M1-2: Pick station concurrent multi-job packing & safe demolish
	var ps_cell := Vector2i(10, 4)
	var st: Dictionary = sim.pick_stations[ps_cell]
	st["jobs"].append({"order_id": 9001, "sku": "elec", "progress": 0.0, "status": "packing", "pickup_agv_id": -1})
	st["jobs"].append({"order_id": 9002, "sku": "med", "progress": 0.0, "status": "packing", "pickup_agv_id": -1})
	sim._update_pick_stations(1.1)
	var both_progressed := float(st["jobs"][0]["progress"]) > 0.3 and float(st["jobs"][1]["progress"]) > 0.3
	_assert(both_progressed, "M1-2: Pick station progresses multiple packing jobs concurrently")
	sim._update_pick_stations(2.0)
	var both_packed := str(st["jobs"][0]["status"]) == "packed" and str(st["jobs"][1]["status"]) == "packed"
	_assert(both_packed, "M1-2: Concurrent packing jobs finish and transition to packed")
	# Clean up synthetic test jobs
	st["jobs"].clear()
	sim.packed_orders_total = 0

	# 6. End-to-end M1-1 + M1-2 + M1-3 workflow with 5 AGVs at 2x speed
	var buy_res := sim.try_buy_agv()
	_assert(bool(buy_res["ok"]) and sim.agvs.size() == 4, "Buying AGV spawns 4th AGV and deducts 100G")
	sim.try_buy_agv()
	sim.set_speed(2.0)

	var delivered_events := 0
	for _tick in range(1200): # 1200 * 0.05s * 2x = 120s simulated time
		sim.step(0.05)
		for ev in sim.drain_events():
			if ev == "deliver":
				delivered_events += 1
		if sim.completed_orders >= 8 and sim.restocked_total >= 2:
			break

	_assert(sim.packed_orders_total >= 8, "M1-2: Orders packed through pick stations (%d)" % sim.packed_orders_total)
	_assert(sim.completed_orders >= 8, "M1-2: AGVs complete >= 8 full Shelf->Pick->Outbound orders (completed=%d)" % sim.completed_orders)
	_assert(delivered_events >= 8, "Deliver SFX events emitted (%d)" % delivered_events)
	_assert(sim.restocked_total >= 2, "M1-1/M1-3: AGVs restock shelves from inbound docks (restocked=%d)" % sim.restocked_total)
	_assert(sim.total_earned > 0, "Total earned gold increased (%dG)" % sim.total_earned)
	_assert(sim.charges_completed_total >= 1, "M1-5: AGVs autonomously recharged during 120s shift (charges=%d)" % sim.charges_completed_total)
	_assert(sim.upkeep_cycles_paid >= 1 and int(sim.ledger.get("upkeep_expense", 0)) > 0, "M1-6: Periodic facility & AGV upkeep deducted into ledger (cycles=%d, upkeep=%dG)" % [sim.upkeep_cycles_paid, int(sim.ledger.get("upkeep_expense", 0))])
	_assert(int(sim.ledger.get("order_income", 0)) == sim.total_earned and int(sim.ledger.get("build_expense", 0)) > 0 and int(sim.ledger.get("demolish_refund", 0)) > 0 and int(sim.ledger.get("agv_expense", 0)) > 0, "M1-6: Operating ledger tracks order income, build/AGV expenses, and demolish refunds")
	var analytics := sim.get_analytics_summary()
	_assert(float(analytics["orders_per_min"]) > 0.0 and float(analytics["agv_utilization_pct"]) > 10.0, "M1-7: Real-time analytics compute orders/min (%.1f) & AGV utilization (%.1f%%)" % [float(analytics["orders_per_min"]), float(analytics["agv_utilization_pct"])])
	_assert(float(analytics["shelf_turnover"]) > 0.0 and float(analytics["max_cell_traffic"]) > 1.0, "M1-7: Shelf turnover (%.2f) & flat corridor traffic heatmap (peak=%.1f) active" % [float(analytics["shelf_turnover"]), float(analytics["max_cell_traffic"])])

	# Verify multiple inbound docks replenished and multiple outbound docks dispatched
	var active_inbounds := 0
	for dock_var in sim.inbound_docks.values():
		var dock: Dictionary = dock_var
		if int(dock["total_received"]) > 2:
			active_inbounds += 1
	_assert(active_inbounds >= 2, "M1-3: Multiple inbound docks periodically replenished (%d docks)" % active_inbounds)

	var active_outbounds := 0
	for dock_var in sim.outbound_docks.values():
		var dock: Dictionary = dock_var
		if int(dock["dispatched_count"]) > 0:
			active_outbounds += 1
	_assert(active_outbounds >= 2, "M1-3: Multiple outbound docks dispatched orders in parallel (%d docks)" % active_outbounds)

	# 7. M1-3 Congestion & Deadlock-Free Dock Queue Stress Test
	sim.reset()
	sim.gold = 2000
	for _i in range(6):
		sim.try_buy_agv() # 9 AGVs total
	# Force 4 AGVs onto the same outbound dock simultaneously to trigger queuing
	var ob_cell := Vector2i(19, 3)
	for i in range(4):
		var a: Dictionary = sim.agvs[i]
		sim._abort_agv_task(a, false)
		a["grid_pos"] = ob_cell
		a["world_pos"] = sim.grid.cell_to_world(ob_cell)
		a["task_type"] = "order_to_outbound"
		a["carrying_sku"] = "elec"
		a["carrying_packed"] = true
		a["dock_cell"] = ob_cell
		a["target_cell"] = ob_cell
		a["path"] = sim._make_empty_path()
		a["path_index"] = 0
		if sim._request_dock_service(a, ob_cell, "outbound", "dropping"):
			var dur := sim.get_dock_service_duration("outbound")
			a["state"] = "dropping"
			a["timer"] = dur
			a["timer_max"] = dur
		else:
			a["state"] = "waiting_dock"
			a["wait_timer"] = 0.0
	_assert(sim.max_dock_queue_seen >= 2, "M1-3: Outbound dock forms FIFO queue under congestion (max_q=%d)" % sim.max_dock_queue_seen)

	sim.set_speed(2.0)
	for _tick in range(400): # 40s simulated time
		sim.step(0.05)

	var stuck_waiting := 0
	for a in sim.agvs:
		if str(a["state"]) == "waiting_dock" and float(a["wait_timer"]) > 6.0:
			stuck_waiting += 1
	_assert(stuck_waiting == 0, "M1-3: Dock queues drain cleanly with 0 deadlocked AGVs (switches=%d)" % sim.dock_queue_switches)

	# Verify no shelf exceeded capacity during stress run
	var overflow_shelves := 0
	for items_var in sim.grid.shelf_stock.values():
		var items: Array = items_var
		if items.size() > shelf_cap:
			overflow_shelves += 1
	_assert(overflow_shelves == 0, "M1-1: Zero shelves exceeded capacity limit (%d)" % shelf_cap)

	# 8. M1-4 Smart Task Scheduler: Urgency & Distance dispatch verification
	sim.reset()
	# Isolate 1 idle AGV at (9, 5) with controlled shelf stock and 2 pending orders
	sim.agvs = [sim.agvs[0]]
	var sched_agv: Dictionary = sim.agvs[0]
	sim._abort_agv_task(sched_agv, false)
	sched_agv["grid_pos"] = Vector2i(9, 5)
	sched_agv["world_pos"] = sim.grid.cell_to_world(Vector2i(9, 5))
	sched_agv["battery"] = 100.0
	sim.orders.clear()
	sim.orders.append({
		"id": 701, "sku": "elec", "reward": 45, "deadline": 36.0, "time_left": 34.0,
		"state": "pending", "agv_id": -1, "from_shelf": false, "pick_station": Vector2i(-1, -1), "pack_progress": 0.0,
	})
	sim.orders.append({
		"id": 702, "sku": "med", "reward": 45, "deadline": 36.0, "time_left": 5.5,
		"state": "pending", "agv_id": -1, "from_shelf": false, "pick_station": Vector2i(-1, -1), "pack_progress": 0.0,
	})
	sim.urgent_dispatches = 0
	sim._dispatch_tasks()
	_assert(int(sched_agv["order_id"]) == 702 and sim.urgent_dispatches >= 1, "M1-4: Smart scheduler prioritizes urgent order (#702) over relaxed order (#701) (picked=#%d)" % int(sched_agv["order_id"]))

	# Equal urgency -> scheduler chooses closer SKU pickup distance
	sim._abort_agv_task(sched_agv, false)
	sched_agv["grid_pos"] = Vector2i(8, 3)
	sched_agv["world_pos"] = sim.grid.cell_to_world(Vector2i(8, 3))
	# Clear all shelf stock & place only 2 controlled SKU crates: elec near (8,2), med far (14,9)
	for sc_var in sim.grid.shelf_stock.keys():
		sim.grid.shelf_stock[sc_var] = []
		sim.grid.shelf_reserved_out[sc_var] = []
	sim.grid.add_shelf_item(Vector2i(8, 2), "elec", 4)
	sim.grid.add_shelf_item(Vector2i(14, 9), "med", 4)
	sim.orders.clear()
	sim.orders.append({
		"id": 703, "sku": "med", "reward": 45, "deadline": 36.0, "time_left": 30.0,
		"state": "pending", "agv_id": -1, "from_shelf": false, "pick_station": Vector2i(-1, -1), "pack_progress": 0.0,
	})
	sim.orders.append({
		"id": 704, "sku": "elec", "reward": 45, "deadline": 36.0, "time_left": 30.0,
		"state": "pending", "agv_id": -1, "from_shelf": false, "pick_station": Vector2i(-1, -1), "pack_progress": 0.0,
	})
	sim._dispatch_tasks()
	_assert(int(sched_agv["order_id"]) == 704, "M1-4: Under equal urgency, scheduler picks closer shelf task (#704 vs #703, picked=#%d)" % int(sched_agv["order_id"]))

	# 9. M1-4 Multi-AGV Head-on Path Avoidance & Anti-Deadlock Verification
	sim.reset()
	sim.orders.clear()
	sim.agvs = [sim.agvs[0], sim.agvs[1]]
	var agv_a: Dictionary = sim.agvs[0]
	var agv_b: Dictionary = sim.agvs[1]
	sim._abort_agv_task(agv_a, false)
	sim._abort_agv_task(agv_b, false)
	# Place A at (4, 3) -> (9, 3) and B at (8, 3) -> (3, 3) head-on in the same aisle
	agv_a["grid_pos"] = Vector2i(4, 3)
	agv_a["world_pos"] = sim.grid.cell_to_world(Vector2i(4, 3))
	agv_a["state"] = "to_dropoff"
	agv_a["task_type"] = "order_to_outbound"
	agv_a["carrying_packed"] = true
	agv_a["target_cell"] = Vector2i(9, 3)
	agv_a["path"] = sim.grid.find_path(Vector2i(4, 3), Vector2i(9, 3))
	agv_a["path_index"] = 1

	agv_b["grid_pos"] = Vector2i(8, 3)
	agv_b["world_pos"] = sim.grid.cell_to_world(Vector2i(8, 3))
	agv_b["state"] = "to_pickup"
	agv_b["task_type"] = "restock"
	agv_b["target_cell"] = Vector2i(3, 3)
	agv_b["path"] = sim.grid.find_path(Vector2i(8, 3), Vector2i(3, 3))
	agv_b["path_index"] = 1

	sim.avoidance_yields = 0
	sim.avoidance_repaths = 0
	sim.avoidance_sidesteps = 0
	var a_arrived := false
	var b_arrived := false
	var base_spd := float(sim.config["agv"]["speed_cells_per_sec"]) * sim.grid.cell_size
	for _tick in range(240): # 12s simulated time
		if not a_arrived:
			a_arrived = sim._advance_agv_along_path(agv_a, base_spd, 0.05)
		if not b_arrived:
			b_arrived = sim._advance_agv_along_path(agv_b, base_spd, 0.05)
		if a_arrived and b_arrived:
			break
	_assert(sim.avoidance_yields >= 1, "M1-4: Head-on AGVs trigger right-of-way yielding (yields=%d)" % sim.avoidance_yields)
	_assert(sim.avoidance_repaths >= 1 or sim.avoidance_sidesteps >= 1, "M1-4: Lower-priority AGV detours or sidesteps cleanly (repaths=%d, sidesteps=%d)" % [sim.avoidance_repaths, sim.avoidance_sidesteps])
	_assert(a_arrived and b_arrived, "M1-4: Both head-on AGVs reach destinations with 0 permanent deadlock (A=%s, B=%s)" % [str(agv_a["grid_pos"]), str(agv_b["grid_pos"])])

	# 10. M1-5 Chargers & AGV Battery System (Drain, Auto-Charge, Depleted Slowdown & Alert)
	sim.reset()
	var bat_agv: Dictionary = sim.agvs[0]
	sim._abort_agv_task(bat_agv, false)
	var bat_start := float(bat_agv["battery"])
	bat_agv["state"] = "to_pickup"
	bat_agv["target_cell"] = Vector2i(9, 3)
	bat_agv["path"] = sim.grid.find_path(bat_agv["grid_pos"], Vector2i(9, 3))
	bat_agv["path_index"] = 1
	sim._update_agvs(1.0)
	_assert(float(bat_agv["battery"]) < bat_start - 1.0, "M1-5: Moving AGV drains battery (%.1f -> %.1f)" % [bat_start, float(bat_agv["battery"])])

	# Low battery auto-dispatch to free charger and recharge to resume threshold
	sim._abort_agv_task(bat_agv, false)
	bat_agv["battery"] = 20.0
	sim.charges_completed_total = 0
	sim._dispatch_tasks()
	_assert(str(bat_agv["state"]) == "to_charger" and bat_agv["charger_cell"] != Vector2i(-1, -1), "M1-5: Low-battery AGV auto-dispatches to free charger (state=%s)" % str(bat_agv["state"]))
	for _tick in range(260): # 13s simulated time
		sim.step(0.05)
		if sim.charges_completed_total >= 1:
			break
	_assert(sim.charges_completed_total >= 1 and float(bat_agv["battery"]) >= sim.get_resume_battery_threshold() - 5.0, "M1-5: AGV docks at charger, recharges, and resumes (charges=%d, bat=%.1f)" % [sim.charges_completed_total, float(bat_agv["battery"])])

	# Depleted battery triggers slowdown + alert event/message
	sim.reset()
	sim.orders.clear()
	sim.agvs = [sim.agvs[0]]
	var dep_agv: Dictionary = sim.agvs[0]
	sim._abort_agv_task(dep_agv, false)
	dep_agv["grid_pos"] = Vector2i(2, 4)
	dep_agv["world_pos"] = sim.grid.cell_to_world(Vector2i(2, 4))
	dep_agv["battery"] = 0.2
	dep_agv["state"] = "to_dropoff"
	dep_agv["carrying_sku"] = "elec"
	dep_agv["target_cell"] = Vector2i(10, 4)
	dep_agv["path"] = sim.grid.find_path(Vector2i(2, 4), Vector2i(10, 4))
	dep_agv["path_index"] = 1
	sim.drain_alerts()
	sim.drain_events()
	var pos_before_dep: Vector2 = dep_agv["world_pos"]
	sim._update_agvs(0.5)
	var dist_depleted := Vector2(dep_agv["world_pos"]).distance_to(pos_before_dep)
	var normal_dist := float(sim.config["agv"]["speed_cells_per_sec"]) * sim.grid.cell_size * 0.5
	var drained_alerts := sim.drain_alerts()
	_assert(float(dep_agv["battery"]) <= 0.001 and sim.battery_depleted_alerts >= 1 and drained_alerts.size() >= 1, "M1-5: Depleted battery triggers alert banner & SFX (alerts=%d)" % drained_alerts.size())
	_assert(dist_depleted < normal_dist * 0.65, "M1-5: Depleted AGV slows down significantly (moved=%.1fpx vs normal=%.1fpx)" % [dist_depleted, normal_dist])

	# 11. M2-1: Directional Conveyor Belts, Auto-Sorter Routing, 100+ Items & AGV Synergy
	sim.reset()
	sim.gold = 2000
	# Build & rotate a conveyor and sorter
	var conv_build := sim.try_build(Vector2i(4, 4), "conveyor", 0)
	_assert(bool(conv_build["ok"]) and sim.grid.get_tile(Vector2i(4, 4)) == WarehouseGrid.TileType.CONVEYOR and sim.grid.get_tile_dir(Vector2i(4, 4)) == 0, "M2-1: Directional conveyor built at (4,4) facing East")
	var rot_res := sim.rotate_tile(Vector2i(4, 4))
	_assert(bool(rot_res["ok"]) and sim.grid.get_tile_dir(Vector2i(4, 4)) == 1, "M2-1: Conveyor rotates cleanly clockwise (E -> S)")
	var srt_build := sim.try_build(Vector2i(4, 5), "sorter", 0)
	_assert(bool(srt_build["ok"]) and sim.grid.get_tile(Vector2i(4, 5)) == WarehouseGrid.TileType.SORTER and sim.sorters.has(Vector2i(4, 5)), "M2-1: Auto-sorter built & registered at (4,5)")
	var smode := sim.cycle_sorter_mode(Vector2i(4, 5))
	_assert(smode == "elec", "M2-1: Sorter mode cycles from auto -> elec SKU side-filter")
	sim.try_demolish(Vector2i(4, 4))
	sim.try_demolish(Vector2i(4, 5))

	# Test 11a: Sorter smart routing (packed parcel -> North branch -> Outbound Dock completes order; raw crate -> East branch -> belt end -> AGV pickup)
	sim.reset()
	sim.gold = 1000
	sim.orders.clear()
	sim.conveyor_items.clear()
	# Isolate AGVs far from (11,4) so conveyor/sorter handles packed parcel directly
	sim.agvs = [sim.agvs[0]]
	sim._abort_agv_task(sim.agvs[0], false)
	sim.agvs[0]["grid_pos"] = Vector2i(2, 10)
	sim.agvs[0]["world_pos"] = sim.grid.cell_to_world(Vector2i(2, 10))
	sim.agvs[0]["battery"] = 100.0
	# Add a packed order on belt at (11,4) heading into Sorter(12,4) which splits North to Outbound(19,3)
	sim.orders.append({
		"id": 801, "sku": "elec", "reward": 50, "deadline": 40.0, "time_left": 40.0,
		"state": "on_conveyor", "agv_id": -1, "from_shelf": true, "pick_station": Vector2i(10, 4), "pack_progress": 1.0,
	})
	sim._spawn_conveyor_item(Vector2i(11, 4), "elec", true, 801, true, 2)
	# Also place a raw crate at (11,4) behind/on feeder (1,3) -> (3,3) endpoint for AGV synergy pickup
	sim._spawn_conveyor_item(Vector2i(1, 3), "med", false, -1, false, 2)
	sim.orders.append({
		"id": 802, "sku": "med", "reward": 45, "deadline": 40.0, "time_left": 40.0,
		"state": "pending", "agv_id": -1, "from_shelf": false, "pick_station": Vector2i(-1, -1), "pack_progress": 0.0,
	})
	# Clear med from shelves/inbounds so AGV MUST pick up from conveyor endpoint (3,3)
	for sc_var in sim.grid.shelf_stock.keys():
		sim.grid.shelf_stock[sc_var] = []
		sim.grid.shelf_reserved_out[sc_var] = []
	for ib_var in sim.inbound_docks.keys():
		sim.inbound_docks[ib_var]["stock"] = []
		sim.inbound_docks[ib_var]["replenish_timer"] = 99.0

	sim.conveyor_delivered_total = 0
	sim.sorter_routed_total = 0
	sim.conveyor_agv_pickups_total = 0
	sim.set_speed(2.0)
	for _tick in range(260): # 26s simulated time
		sim.step(0.05)
		if sim.conveyor_delivered_total >= 1 and sim.conveyor_agv_pickups_total >= 1:
			break
	_assert(sim.sorter_routed_total >= 1, "M2-1: Auto-sorter dynamically routed cargo at junction (routed=%d)" % sim.sorter_routed_total)
	_assert(sim.conveyor_delivered_total >= 1, "M2-1: Packed parcel routed by sorter along conveyor to Outbound Dock and completed order (conv_delivered=%d)" % sim.conveyor_delivered_total)
	_assert(sim.conveyor_agv_pickups_total >= 1, "M2-1: AGV picked up cargo from conveyor belt endpoint (synergy_pickups=%d)" % sim.conveyor_agv_pickups_total)

	# Test 11b: Sorter SKU side-filter diverts matching SKU to side branch and lets non-matching go straight
	sim.reset()
	sim.orders.clear()
	sim.conveyor_items.clear()
	sim.agvs.clear()
	sim.sorters[Vector2i(12, 4)]["mode"] = "elec"
	var item_match := sim._spawn_conveyor_item(Vector2i(12, 4), "elec", false, -1, false, 2)
	item_match["progress"] = 0.5
	var dir_match := sim._decide_sorter_direction(Vector2i(12, 4), item_match)
	var item_other := sim._spawn_conveyor_item(Vector2i(12, 4), "part", false, -1, false, 2)
	item_other["progress"] = 0.5
	var dir_other := sim._decide_sorter_direction(Vector2i(12, 4), item_other)
	_assert(dir_match == 3 and dir_other == 0, "M2-1: Sorter SKU filter diverts matching 'elec' North (dir=%d) and sends 'part' straight East (dir=%d)" % [dir_match, dir_other])

	# Test 11c: 120+ simultaneous conveyor items stress check (no errors, smooth advancement)
	sim.reset()
	sim.orders.clear()
	sim.conveyor_items.clear()
	sim.agvs.clear()
	for k in range(120):
		var cx := 1 + (k % 16)
		var cy := 1 + (k / 16) % 10
		if sim.grid.get_tile(Vector2i(cx, cy)) == WarehouseGrid.TileType.FLOOR:
			sim.grid.set_tile(Vector2i(cx, cy), WarehouseGrid.TileType.CONVEYOR, 0)
		if sim.grid.is_conveyor_cell(Vector2i(cx, cy)):
			sim._spawn_conveyor_item(Vector2i(cx, cy), "elec", false, -1, false, 2)
	var stress_start_n := sim.conveyor_items.size()
	sim.conveyor_moved_cells_total = 0
	for _tick in range(40):
		sim._update_conveyors(0.05)
	_assert(stress_start_n >= 100 and sim.conveyor_moved_cells_total > 0, "M2-1: Conveyor network smoothly handles >= 100 in-transit items (items=%d, cell_moves=%d)" % [stress_start_n, sim.conveyor_moved_cells_total])

	# 12. M2-2: Multi-Type JSON-Driven Robots (>= 3 types: standard, fast, heavy)
	sim.reset()
	var type_order := sim.get_agv_type_order()
	_assert(type_order.size() >= 3 and type_order.has("standard") and type_order.has("fast") and type_order.has("heavy"), "M2-2: >= 3 robot types loaded from data/agvs.json (%s)" % str(type_order))
	var cfg_std := sim.get_agv_type_cfg("standard")
	var cfg_fast := sim.get_agv_type_cfg("fast")
	var cfg_heavy := sim.get_agv_type_cfg("heavy")
	_assert(float(cfg_fast["speed_cells_per_sec"]) > float(cfg_std["speed_cells_per_sec"]) and float(cfg_std["speed_cells_per_sec"]) > float(cfg_heavy["speed_cells_per_sec"]), "M2-2: Speed hierarchy fast(%.1f) > standard(%.1f) > heavy(%.1f)" % [float(cfg_fast["speed_cells_per_sec"]), float(cfg_std["speed_cells_per_sec"]), float(cfg_heavy["speed_cells_per_sec"])])
	_assert(int(cfg_heavy["carry_capacity"]) >= 3 and int(cfg_std["carry_capacity"]) == 1, "M2-2: Heavy pallet carrier supports multi-slot carry_capacity (%d vs standard %d)" % [int(cfg_heavy["carry_capacity"]), int(cfg_std["carry_capacity"])])

	# Buying each robot type deducts its JSON-configured cost
	sim.gold = 1000
	var b_std := sim.try_buy_agv("standard")
	var b_fast := sim.try_buy_agv("fast")
	var b_heavy := sim.try_buy_agv("heavy")
	var expected_gold := 1000 - int(cfg_std["cost"]) - int(cfg_fast["cost"]) - int(cfg_heavy["cost"])
	_assert(bool(b_std["ok"]) and bool(b_fast["ok"]) and bool(b_heavy["ok"]) and sim.gold == expected_gold, "M2-2: Buying standard/fast/heavy deducts JSON prices (gold=%d, expected=%d)" % [sim.gold, expected_gold])

	# Speed & battery drain runtime differentiation test (Fast vs Standard vs Heavy)
	sim.reset()
	sim.orders.clear()
	sim.agvs.clear()
	var r_std := sim._spawn_agv_at(Vector2i(2, 4), "standard")
	var r_fast := sim._spawn_agv_at(Vector2i(2, 6), "fast")
	var r_heavy := sim._spawn_agv_at(Vector2i(2, 8), "heavy")
	for r_info in [[r_std, Vector2i(10, 4)], [r_fast, Vector2i(10, 6)], [r_heavy, Vector2i(10, 8)]]:
		var ra: Dictionary = r_info[0]
		var tgt: Vector2i = r_info[1]
		ra["state"] = "to_pickup"
		ra["target_cell"] = tgt
		ra["path"] = sim.grid.find_path(ra["grid_pos"], tgt)
		ra["path_index"] = 1
	for _t in range(16): # 0.8s simulated time in normal 0.05s ticks
		sim._update_agvs(0.05)
	var d_std := Vector2(r_std["world_pos"]).distance_to(sim.grid.cell_to_world(Vector2i(2, 4)))
	var d_fast := Vector2(r_fast["world_pos"]).distance_to(sim.grid.cell_to_world(Vector2i(2, 6)))
	var d_heavy := Vector2(r_heavy["world_pos"]).distance_to(sim.grid.cell_to_world(Vector2i(2, 8)))
	_assert(d_fast > d_std and d_std > d_heavy, "M2-2: Runtime movement reflects JSON speeds (fast=%.1fpx > std=%.1fpx > heavy=%.1fpx)" % [d_fast, d_std, d_heavy])
	var drain_fast := float(cfg_fast["battery_max"]) - float(r_fast["battery"])
	var drain_std := float(cfg_std["battery_max"]) - float(r_std["battery"])
	_assert(drain_fast > drain_std, "M2-2: Fast lightweight AGV drains energy faster than standard AGV (fast=-%.2f vs std=-%.2f)" % [drain_fast, drain_std])

	# Heavy multi-slot batch restock test: 1 Heavy AGV loads >= 2 crates from Inbound(0,8) to empty shelf in 1 trip!
	sim.reset()
	sim.orders.clear()
	sim.conveyor_items.clear()
	sim.agvs.clear()
	var heavy_agv := sim._spawn_agv_at(Vector2i(1, 8), "heavy")
	sim.inbound_docks[Vector2i(0, 8)]["stock"] = ["elec", "pack", "part"]
	sim.inbound_docks[Vector2i(0, 8)]["reserved_out"] = []
	for sc_var in sim.grid.shelf_stock.keys():
		sim.grid.shelf_stock[sc_var] = []
		sim.grid.shelf_reserved_in[sc_var] = 0
	sim.heavy_batch_trips_total = 0
	sim.restocked_total = 0
	sim.set_speed(2.0)
	for _tick in range(180): # 18s simulated time
		sim.step(0.05)
		if sim.heavy_batch_trips_total >= 1 and sim.restocked_total >= 2:
			break
	_assert(sim.heavy_batch_trips_total >= 1 and sim.restocked_total >= 2, "M2-2: Heavy pallet carrier executes multi-slot batch restock in one trip (batch_trips=%d, restocked=%d, type=%s)" % [sim.heavy_batch_trips_total, sim.restocked_total, str(heavy_agv["type"])])

	# 12b. M3-4: Robot roster expanded to 6 types (distinct sprites + specialist roles)
	sim.reset()
	var roster := sim.get_agv_type_order()
	_assert(roster.size() >= 6 and roster.has("shuttle") and roster.has("picker") and roster.has("restocker"), "M3-4: 6 robot types loaded from data/agvs.json (%s)" % str(roster))
	var sprite_keys: Dictionary = {}
	var roles: Dictionary = {}
	var all_sprites := true
	for tid in roster:
		var tcfg_roster := sim.get_agv_type_cfg(tid)
		sprite_keys[str(tcfg_roster.get("sprite_key", ""))] = true
		roles[str(tcfg_roster.get("role", "general"))] = true
		if not ResourceLoader.exists("res://assets/sprites/agv_%s.png" % str(tcfg_roster.get("sprite_key", ""))):
			all_sprites = false
	_assert(sprite_keys.size() == roster.size() and all_sprites, "M3-4: Each robot type has a distinct real sprite asset (%d unique)" % sprite_keys.size())
	_assert(roles.has("express") and roles.has("pack_assist") and roles.has("restock"), "M3-4: Specialist roles express/pack_assist/restock loaded (%s)" % str(roles.keys()))
	var cfg_shuttle := sim.get_agv_type_cfg("shuttle")
	var cfg_picker := sim.get_agv_type_cfg("picker")
	var cfg_restocker := sim.get_agv_type_cfg("restocker")
	_assert(float(cfg_shuttle["speed_cells_per_sec"]) > float(cfg_fast["speed_cells_per_sec"]) and float(cfg_shuttle["express_speed_mult"]) > 1.0, "M3-4: Shuttle is fastest (%.1f) and boosts express cargo +%.0f%%" % [float(cfg_shuttle["speed_cells_per_sec"]), (float(cfg_shuttle["express_speed_mult"]) - 1.0) * 100.0])
	_assert(float(cfg_picker["pack_assist_mult"]) > 1.0 and int(cfg_picker["carry_capacity"]) >= 2, "M3-4: Picker assists packing %.2fx with %d-slot carry" % [float(cfg_picker["pack_assist_mult"]), int(cfg_picker["carry_capacity"])])
	_assert(float(cfg_restocker["restock_utility_bonus"]) >= 20.0 and int(cfg_restocker["carry_capacity"]) >= 2, "M3-4: Restocker gets +%.0f restock utility with %d-slot carry" % [float(cfg_restocker["restock_utility_bonus"]), int(cfg_restocker["carry_capacity"])])

	sim.gold = 5000
	var roster_cost := 0
	for tid in roster:
		roster_cost += int(sim.get_agv_type_cfg(tid)["cost"])
	var gold_before_roster := sim.gold
	var all_bought := true
	for tid in roster:
		if not bool(sim.try_buy_agv(tid)["ok"]):
			all_bought = false
	var counts6 := sim.get_agv_type_counts()
	var counts_ok := true
	for tid in roster:
		if int(counts6.get(tid, 0)) < 1:
			counts_ok = false
	_assert(all_bought and counts_ok and sim.gold == gold_before_roster - roster_cost, "M3-4: All 6 robot types purchasable and deduct JSON prices (-%dG)" % roster_cost)

	# Picker AGV actually shortens the packing job it delivers to a pick station
	sim.reset()
	sim.orders.clear()
	sim.agvs.clear()
	var ps_cell0: Vector2i = sim.pick_stations.keys()[0]
	var o_norm := sim._spawn_order("normal")
	var std_a := sim._spawn_agv_at(Vector2i(1, 3), "standard")
	std_a["task_type"] = "order_to_pick"
	std_a["order_id"] = int(o_norm["id"])
	std_a["pick_station"] = ps_cell0
	std_a["carrying_sku"] = str(o_norm["sku"])
	std_a["cargo"] = [{"sku": str(o_norm["sku"]), "packed": false, "order_id": int(o_norm["id"])}]
	sim._finish_dropoff(std_a)
	var job_std_mult := 1.0
	for job in sim.pick_stations[ps_cell0]["jobs"]:
		if int(job["order_id"]) == int(o_norm["id"]):
			job_std_mult = float(job["pack_time_mult"])
	var o_vip := sim._spawn_order("vip")
	var pk := sim._spawn_agv_at(Vector2i(1, 5), "picker")
	pk["task_type"] = "order_to_pick"
	pk["order_id"] = int(o_vip["id"])
	pk["pick_station"] = ps_cell0
	pk["carrying_sku"] = str(o_vip["sku"])
	pk["cargo"] = [{"sku": str(o_vip["sku"]), "packed": false, "order_id": int(o_vip["id"])}]
	sim._finish_dropoff(pk)
	var job_pk_mult := 1.0
	for job in sim.pick_stations[ps_cell0]["jobs"]:
		if int(job["order_id"]) == int(o_vip["id"]):
			job_pk_mult = float(job["pack_time_mult"])
	_assert(job_pk_mult < job_std_mult, "M3-4: Picker AGV cuts packing time of its delivered job (%.2f < %.2f)" % [job_pk_mult, job_std_mult])

	# Restocker is auto-assigned to restock duty
	sim.reset()
	sim.orders.clear()
	sim.agvs.clear()
	var rest := sim._spawn_agv_at(Vector2i(1, 8), "restocker")
	sim.inbound_docks[Vector2i(0, 8)]["stock"] = ["elec", "pack"]
	sim.inbound_docks[Vector2i(0, 8)]["reserved_out"] = []
	for sc_var in sim.grid.shelf_stock.keys():
		sim.grid.shelf_stock[sc_var] = []
		sim.grid.shelf_reserved_in[sc_var] = 0
	sim._dispatch_tasks()
	_assert(str(rest["task_type"]) == "restock", "M3-4: Restocker auto-assigned to restock duty (tag=%s)" % str(rest["dispatch_tag"]))

	# 13. M2-3: Multiple Playable Warehouse Maps (>= 3 distinct maps with full dock reachability)
	sim.reset()
	var maps_list := sim.get_available_maps()
	_assert(maps_list.size() >= 3, "M2-3: >= 3 playable maps registered in data/config.json (%d)" % maps_list.size())
	var seen_sizes: Dictionary = {}
	for m in maps_list:
		var mid := str(m.get("id", ""))
		var sw := sim.switch_map(mid)
		_assert(bool(sw["ok"]) and sim.config_warnings.is_empty(), "M2-3: Map '%s' (%s) loads with 0 warnings (%dx%d)" % [mid, str(sw.get("name", "")), int(sw.get("width", 0)), int(sw.get("height", 0))])
		seen_sizes["%dx%d" % [sim.grid.width, sim.grid.height]] = true
		var all_reachable := true
		for ib in sim.inbound_docks.keys():
			for ob in sim.outbound_docks.keys():
				if sim.grid.find_path(ib, ob).is_empty():
					all_reachable = false
		_assert(all_reachable and sim.inbound_docks.size() >= 2 and sim.outbound_docks.size() >= 2, "M2-3: Map '%s' passes 100%% inbound->outbound A* reachability (in=%d, out=%d)" % [mid, sim.inbound_docks.size(), sim.outbound_docks.size()])
		var shelves_reachable := true
		for shelf_cell_chk in sim.grid.shelf_stock.keys():
			var shelf_ok := false
			for adj_cell in sim.grid.get_adjacent_walkable(shelf_cell_chk):
				for ib_chk in sim.inbound_docks.keys():
					if not sim.grid.find_path(ib_chk, adj_cell).is_empty():
						shelf_ok = true
						break
				if shelf_ok:
					break
			if not shelf_ok:
				shelves_reachable = false
		_assert(shelves_reachable, "M2-3: Map '%s' every shelf reachable from inbound docks (pathability gate)" % mid)
		# Run 60 simulated ticks on each map to confirm simulation runs cleanly
		sim.set_speed(2.0)
		for _t in range(60):
			sim.step(0.05)
		_assert(not sim.game_over and sim.scheduler_dispatches >= 1, "M2-3: Map '%s' runs cleanly and dispatches tasks (dispatches=%d)" % [mid, sim.scheduler_dispatches])
	_assert(seen_sizes.size() >= 3, "M2-3: All %d maps have distinct grid dimensions & strategic layouts (%s)" % [maps_list.size(), str(seen_sizes.keys())])
	# M3-6: 4th map with pillar obstacles + dual partition strips
	_assert(maps_list.size() >= 4, "M3-6: >= 4 playable maps registered in data/config.json (%d)" % maps_list.size())
	var pillar_sw := sim.switch_map("pillar_hub")
	var strip_cells := 0
	for oc in sim.static_obstacles:
		if oc.x == 9 or oc.x == 18:
			strip_cells += 1
	_assert(bool(pillar_sw["ok"]) and sim.static_obstacles.size() >= 20 and strip_cells >= 20, "M3-6: Pillar hub loads %d static obstacles incl. %d dual-strip cells" % [sim.static_obstacles.size(), strip_cells])
	var pillar_path_ok := true
	for ib_p in sim.inbound_docks.keys():
		for ob_p in sim.outbound_docks.keys():
			if sim.grid.find_path(ib_p, ob_p).is_empty():
				pillar_path_ok = false
	_assert(pillar_path_ok and sim.inbound_docks.size() == 4 and sim.outbound_docks.size() == 4, "M3-6: Pillar hub 4-in/4-out all A* reachable around obstacles")
	# Restore default map before final checks
	sim.switch_map("starter_warehouse")

	# 14. M2-4: Equipment upgrades & warehouse expansion zones
	sim.reset()
	sim.gold = 2000
	var shelf_cap_before := sim.get_building_capacity("shelf")
	var up_shelf := sim.try_buy_upgrade("shelf_capacity")
	var shelf_cost0 := int(sim.get_upgrade_cfg("shelf_capacity")["costs"][0])
	_assert(bool(up_shelf["ok"]) and sim.gold == 2000 - shelf_cost0, "M2-4: Buying shelf_capacity deducts JSON cost %dG (gold=%d)" % [shelf_cost0, sim.gold])
	_assert(sim.get_building_capacity("shelf") == shelf_cap_before + 2 and int(sim.ledger.get("upgrade_expense", 0)) == shelf_cost0, "M2-4: Shelf expansion raises shelf capacity by +2 & records upgrade_expense (%d -> %d)" % [shelf_cap_before, sim.get_building_capacity("shelf")])

	var pick_dur_before := sim.get_pick_pack_duration()
	sim.try_buy_upgrade("pick_speed")
	_assert(sim.get_pick_pack_speed_mult() == 1.25 and sim.get_pick_pack_duration() < pick_dur_before, "M2-4: Pick speed upgrade lifts packing rate 1.25x (%.2fs -> %.2fs)" % [pick_dur_before, sim.get_pick_pack_duration()])
	sim.try_buy_upgrade("agv_speed")
	_assert(is_equal_approx(sim.get_agv_speed_mult(), 1.15), "M2-4: AGV speed upgrade applies +15%% fleet-wide (%.2fx)" % sim.get_agv_speed_mult())
	var bat_before := float(sim.agvs[0]["battery_max"])
	sim.try_buy_upgrade("agv_battery")
	_assert(is_equal_approx(sim.get_agv_battery_mult(), 1.25) and float(sim.agvs[0]["battery_max"]) > bat_before and is_equal_approx(sim.get_charger_rate_mult(), 1.20), "M2-4: Battery upgrade raises capacity (%.0f -> %.0f) & charger rate 1.20x" % [bat_before, float(sim.agvs[0]["battery_max"])])
	sim.gold = 5000
	for _i in range(9):
		sim.try_buy_upgrade("shelf_capacity")
	var maxed := sim.can_buy_upgrade("shelf_capacity")
	_assert(not bool(maxed["ok"]) and sim.get_upgrade_level("shelf_capacity") == 3, "M2-4: Upgrade caps at max_level=3 and rejects further purchase (%s)" % str(maxed["reason"]))

	sim.reset()
	sim.gold = 1000
	var zone: Dictionary = sim.expansion_zones[0]
	var zone_rect: Rect2i = zone["rect"]
	var locked_before := sim.grid.get_tile(zone_rect.position)
	var exp_res := sim.try_unlock_expansion(str(zone["id"]))
	_assert(bool(exp_res["ok"]) and int(exp_res["cells"]) == zone_rect.size.x * zone_rect.size.y and sim.gold == 1000 - int(zone["cost"]), "M2-4: Unlocking expansion zone %s opens %d LOCKED cells for %dG" % [str(zone["id"]), int(exp_res["cells"]), int(zone["cost"])])
	_assert(locked_before == WarehouseGrid.TileType.LOCKED and sim.grid.get_tile(zone_rect.position) == WarehouseGrid.TileType.FLOOR, "M2-4: Expansion zone tiles switch from LOCKED to buildable FLOOR")
	_assert(not bool(sim.can_unlock_expansion(str(zone["id"]))["ok"]), "M2-4: Already-unlocked expansion zone cannot be purchased twice")

	# 15. M2-5: Four differentiated order types (deadline / reward / penalty / batch quantity)
	sim.reset()
	var otypes := sim.get_order_type_order()
	_assert(otypes.size() >= 4 and otypes.has("normal") and otypes.has("express") and otypes.has("bulk") and otypes.has("fragile"), "M2-5: >= 4 order types loaded from data/orders.json (%s)" % str(otypes))
	var base_pen := int(sim.config.get("economy", {}).get("timeout_penalty", 25))
	for tid in ["normal", "express", "bulk", "fragile"]:
		var tcfg := sim.get_order_type_cfg(tid)
		var o := sim._spawn_order(tid)
		var exp_pen := maxi(5, int(round(float(base_pen) * float(tcfg.get("penalty_mult", 1.0)))))
		var dl_ok := float(o["deadline"]) >= 10.0 and absf(float(o["deadline"]) - float(sim.config["orders"]["base_deadline"]) * float(tcfg.get("deadline_mult", 1.0))) <= float(sim.config["orders"]["deadline_variance"]) * float(tcfg.get("deadline_mult", 1.0)) + 0.01
		_assert(str(o["order_type"]) == tid and int(o["qty_required"]) == int(tcfg.get("quantity", 1)) and int(o["penalty"]) == exp_pen and dl_ok, "M2-5: '%s' order applies qty=%d, deadline=%.1fs & penalty=%dG" % [tid, int(o["qty_required"]), float(o["deadline"]), int(o["penalty"])])

	# Early-delivery bonus is paid when the parcel arrives well ahead of deadline
	sim.orders.clear()
	var test_ob_cell: Vector2i = sim.grid.get_tiles_of_type(WarehouseGrid.TileType.OUTBOUND)[0]
	sim.orders.append({"id": 7701, "sku": "elec", "order_type": "express", "type_label": "加急", "reward": 100, "penalty": 38, "deadline": 40.0, "time_left": 39.0, "qty_required": 1, "qty_pending": 1, "qty_delivered": 0, "early_bonus_ratio": 0.25, "early_threshold_ratio": 0.35, "from_shelf": false, "state": "pending"})
	sim.early_bonuses_earned_total = 0
	var early_res := sim._deliver_order_unit(7701, test_ob_cell, false)
	_assert(bool(early_res["completed"]) and int(early_res["early_bonus"]) == 25 and sim.early_bonuses_earned_total == 25, "M2-5: Express early delivery grants +25%% speed bonus (+%dG)" % int(early_res["early_bonus"]))

	# Timeout applies the type-specific penalty & records per-type timeout
	sim.reset()
	var pen_gold := sim.gold
	sim.orders.clear()
	sim.orders.append({"id": 7702, "sku": "med", "order_type": "fragile", "type_label": "温控", "reward": 90, "penalty": 50, "deadline": 5.0, "time_left": 0.01, "qty_required": 1, "qty_pending": 1, "qty_delivered": 0, "early_bonus_ratio": 0.2, "early_threshold_ratio": 0.3, "from_shelf": false, "state": "pending"})
	sim.timeouts_by_type.clear()
	sim._update_orders(0.05)
	_assert(sim.timeouts == 1 and sim.gold == pen_gold - 50 and int(sim.timeouts_by_type.get("fragile", 0)) == 1, "M2-5: Fragile order timeout deducts 2x penalty (-50G) & logs per-type timeout")

	# 15b. M3-5: Order system expanded to 8 types (unique badge/color/icon + reverse return flow)
	sim.reset()
	var otypes8 := sim.get_order_type_order()
	_assert(otypes8.size() >= 8 and otypes8.has("vip") and otypes8.has("night") and otypes8.has("return") and otypes8.has("transfer"), "M3-5: 8 order types loaded from data/orders.json (%s)" % str(otypes8))
	var badges: Dictionary = {}
	var colors8: Dictionary = {}
	var icons8: Dictionary = {}
	for tid in otypes8:
		var tcfg8 := sim.get_order_type_cfg(tid)
		badges[str(tcfg8.get("badge", ""))] = true
		colors8[str(tcfg8.get("color", ""))] = true
		icons8[str(tcfg8.get("icon", ""))] = true
	_assert(badges.size() == otypes8.size() and colors8.size() == otypes8.size() and icons8.size() == otypes8.size(), "M3-5: Each order type has unique badge/color/icon (%d/%d/%d)" % [badges.size(), colors8.size(), icons8.size()])
	for tid in ["vip", "night", "return", "transfer"]:
		var tcfg_new := sim.get_order_type_cfg(tid)
		var o_new := sim._spawn_order(tid)
		var exp_pen_new := maxi(5, int(round(float(base_pen) * float(tcfg_new.get("penalty_mult", 1.0)))))
		_assert(str(o_new["order_type"]) == tid and int(o_new["qty_required"]) == int(tcfg_new.get("quantity", 1)) and int(o_new["penalty"]) == exp_pen_new, "M3-5: '%s' applies qty=%d & penalty=%dG" % [tid, int(o_new["qty_required"]), int(o_new["penalty"])])
	var o_rev := sim._spawn_order("return")
	var ob_cells := sim.grid.get_tiles_of_type(WarehouseGrid.TileType.OUTBOUND)
	_assert(bool(o_rev.get("reverse", false)) and ob_cells.has(o_rev.get("return_cell", Vector2i(-1, -1))), "M3-5: Return order spawns a reverse task at an outbound dock (%s)" % str(o_rev.get("return_cell")))

	# Reverse return order completes end-to-end: outbound dock -> shelf, no pick station involved
	sim.reset()
	sim.orders.clear()
	sim.agvs.clear()
	sim.conveyor_items.clear()
	sim._order_spawn_timer = 99999.0
	sim.event_cooldown = 99999.0
	var gold_rev0 := sim.gold
	var rev_order := sim._spawn_order("return")
	var rev_agv := sim._spawn_agv_at(Vector2i(1, 3), "standard")
	rev_agv["battery"] = 100.0
	sim.set_speed(2.0)
	var rev_done := false
	for _tick in range(2000):
		sim.step(0.05)
		if sim.orders.is_empty():
			rev_done = true
			break
	_assert(rev_done and sim.completed_orders >= 1 and sim.gold > gold_rev0 and sim.timeouts == 0, "M3-5: Reverse return order completes end-to-end (outbound -> shelf, +%dG, %d restocked)" % [sim.gold - gold_rev0, sim.restocked_total])

	# 16. M2-6: Peak promotion / maintenance / rush events trigger & settle with bonus
	sim.reset()
	var ev_gold0 := sim.gold
	var trig := sim.trigger_event("promo_surge", true)
	var st_active := sim.get_event_status()
	_assert(trig and str(st_active["state"]) == "active" and sim.events_triggered_total == 1 and str(st_active["event_id"]) == "promo_surge", "M2-6: Promo surge event activates immediately with telemetry (triggered=%d)" % sim.events_triggered_total)
	sim.event_orders_completed = int(st_active["target_orders"])
	sim.event_timer = 0.01
	sim._update_events(0.05)
	_assert(str(sim.event_state) == "idle" and sim.events_succeeded_total == 1 and sim.gold == ev_gold0 + 160 and int(sim.ledger.get("event_income", 0)) == 160, "M2-6: Promo surge settles target orders and pays +160G event bonus")

	sim.reset()
	var trig2 := sim.trigger_event("maintenance_zone", true)
	var maint_n := sim.maintenance_cells.size()
	var maint_cells_copy: Array[Vector2i] = sim.maintenance_cells.duplicate()
	var blocked_ok := true
	for mc in maint_cells_copy:
		if not sim.grid.is_cell_blocked(mc):
			blocked_ok = false
	_assert(trig2 and maint_n == 4 and blocked_ok, "M2-6: Maintenance event blocks a %d-cell temporary no-go zone" % maint_n)
	sim.event_orders_completed = 2
	sim.event_timeouts_occurred = 0
	sim.event_timer = 0.01
	sim._update_events(0.05)
	var zone_cleared := true
	for mc in maint_cells_copy:
		if sim.grid.is_cell_blocked(mc):
			zone_cleared = false
	_assert(str(sim.event_state) == "idle" and sim.maintenance_cells.is_empty() and zone_cleared, "M2-6: Maintenance settles 0-timeout target and clears the blocked zone")

	# Preview phase announces an event before it goes live
	sim.reset()
	sim.trigger_event("rush_sprint", false)
	var st_prev := sim.get_event_status()
	_assert(str(st_prev["state"]) == "preview" and float(st_prev["timer"]) > 0.0, "M2-6: Rush sprint enters preview phase with countdown banner")
	sim._update_events(7.01)
	_assert(str(sim.event_state) == "active" and str(sim.current_event_id) == "rush_sprint", "M2-6: Preview expires and rush sprint goes live")
	# Active event boosts delivery reward (+25%)
	sim.orders.clear()
	var ob2: Vector2i = sim.grid.get_tiles_of_type(WarehouseGrid.TileType.OUTBOUND)[0]
	sim.orders.append({"id": 7703, "sku": "pack", "order_type": "express", "type_label": "加急", "reward": 100, "penalty": 38, "deadline": 40.0, "time_left": 1.0, "qty_required": 1, "qty_pending": 1, "qty_delivered": 0, "early_bonus_ratio": 0.0, "early_threshold_ratio": 0.35, "from_shelf": false, "state": "pending"})
	var pre_ev_gold := sim.gold
	sim.event_orders_completed = 0
	sim._deliver_order_unit(7703, ob2, false)
	_assert(sim.event_orders_completed == 1 and sim.gold - pre_ev_gold == 135, "M2-6: Active rush event adds +25%% delivery bonus and counts progress (gold +%d)" % (sim.gold - pre_ev_gold))

	# 17. M3-1: Tech tree research (4 branches, >=12 techs, prerequisites & instant effects)
	sim.reset()
	var branches := sim.get_tech_branches()
	var tech_total := 0
	var branch_ok := branches.size() >= 4
	for b in branches:
		var cnt := sim.get_branch_tech_ids(str(b.get("id", ""))).size()
		tech_total += cnt
		if cnt < 3:
			branch_ok = false
	_assert(branch_ok and tech_total >= 12, "M3-1: >= 4 branches x >= 3 techs loaded from data/tech.json (%d branches, %d techs)" % [branches.size(), tech_total])

	sim.gold = 3000
	var early := sim.can_research_tech("sorter_logic")
	_assert(not bool(early["ok"]) and str(early["reason"]).contains("需先研发"), "M3-1: Tier-2 tech is gated by its prerequisite (%s)" % str(early["reason"]))
	var belt_before := sim.get_conveyor_speed()
	var r1 := sim.try_research_tech("belt_drive")
	_assert(bool(r1["ok"]) and sim.gold == 2850 and sim.get_conveyor_speed() > belt_before and int(sim.ledger.get("upgrade_expense", 0)) == 150, "M3-1: Researching belt_drive deducts 150G and speeds up conveyors (%.2f -> %.2f)" % [belt_before, sim.get_conveyor_speed()])
	_assert(not bool(sim.can_research_tech("belt_drive")["ok"]), "M3-1: Already-researched tech cannot be bought twice")

	var cap_before := sim.get_building_capacity("shelf")
	sim.try_research_tech("high_rack")
	_assert(sim.get_building_capacity("shelf") == cap_before + 1, "M3-1: High-rack tech immediately adds +1 shelf slot (%d -> %d)" % [cap_before, sim.get_building_capacity("shelf")])

	sim.gold = 99999
	var loop_ok := true
	for t in sim.config.get("tech", {}).get("techs", []):
		var tid := str(t.get("id", ""))
		if not sim.is_tech_unlocked(tid) and not bool(sim.try_research_tech(tid)["ok"]):
			loop_ok = false
	_assert(loop_ok and sim.tech_researched_total == tech_total, "M3-1: All %d techs researchable in prerequisite order (researched=%d)" % [tech_total, sim.tech_researched_total])
	_assert(is_equal_approx(sim.get_tech_effect("belt_speed_mult"), 0.33) and is_equal_approx(sim.get_tech_effect("agv_speed_mult"), 0.25) and int(sim.get_tech_effect("shelf_slots")) == 3, "M3-1: Research bonuses stack into live getters (belt +33%, AGV +25%, shelf +3)")

	var zone0: Dictionary = sim.expansion_zones[0]
	var base_zone_cost := int(zone0["cost"])
	_assert(sim.get_expansion_cost(str(zone0["id"])) < base_zone_cost, "M3-1: Expansion-subsidy tech lowers unlock cost (%dG -> %dG)" % [base_zone_cost, sim.get_expansion_cost(str(zone0["id"]))])
	var drain_agv := sim.agvs[0]
	var pre_bat := float(drain_agv["battery"])
	sim._drain_agv_battery(drain_agv, 10.0, 1.0)
	_assert(is_equal_approx(pre_bat - float(drain_agv["battery"]), 8.5), "M3-1: Eco-drive tech cuts battery drain by 15%% (10.0 -> %.1f per sec)" % (pre_bat - float(drain_agv["battery"])))

	# 18. M3-2: Achievements (>=12 definitions, progress, unlock, persistence)
	sim.reset()
	var ach_cfg := sim.get_achievement_config()
	var ach_items: Array = ach_cfg.get("items", [])
	var ach_ids: Dictionary = {}
	var ach_schema_ok := ach_items.size() >= 12
	var tech_all_target := 0
	var fleet_target := 0
	var expand_target := 0
	for it in ach_items:
		var aid := str(it.get("id", ""))
		if aid == "" or ach_ids.has(aid) or str(it.get("stat", "")) == "" or int(it.get("target", 0)) < 1:
			ach_schema_ok = false
		ach_ids[aid] = true
		if aid == "tech_all":
			tech_all_target = int(it.get("target", 0))
		elif aid == "full_fleet":
			fleet_target = int(it.get("target", 0))
		elif aid == "expand_all":
			expand_target = int(it.get("target", 0))
	_assert(ach_schema_ok, "M3-2: >= 12 unique achievement definitions with stat+target loaded from data/achievements.json (%d)" % ach_items.size())
	_assert(tech_all_target == tech_total and fleet_target >= sim.get_agv_type_order().size() and expand_target == sim.expansion_zones.size(), "M3-2: dynamic achievement targets match content (tech=%d, fleet=%d, expansions=%d)" % [tech_total, fleet_target, expand_target])

	var ach := AchievementManager.new()
	ach.setup(ach_cfg)
	ach.save_path = "user://selfcheck_achievements.json"
	if FileAccess.file_exists(ach.save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(ach.save_path))
	ach.load_from_disk()
	_assert(ach.unlocked_count() == 0, "M3-2: fresh achievement profile starts with 0 unlocked")
	var ach_values := sim.get_achievement_values()
	var first_prog := ach.get_progress({"id": "orders_10", "stat": "completed_orders", "target": 10, "unit": "单"}, ach_values)
	_assert(int(first_prog["current"]) == 0 and not bool(first_prog["done"]), "M3-2: achievement progress starts at 0/10 for a new run")
	ach_values["completed_orders"] = 10
	var new_unlocks := ach.check(ach_values)
	_assert(new_unlocks.size() >= 2 and ach.is_unlocked("orders_10") and ach.is_unlocked("first_delivery"), "M3-2: check() unlocks first_delivery + orders_10 at 10 completed orders (%d new)" % new_unlocks.size())
	_assert(FileAccess.file_exists(ach.save_path), "M3-2: unlock is persisted to a user:// JSON save file")

	var ach2 := AchievementManager.new()
	ach2.setup(ach_cfg)
	ach2.save_path = ach.save_path
	ach2.load_from_disk()
	_assert(ach2.is_unlocked("orders_10") and ach2.get_unlock_date("orders_10") != "", "M3-2: unlocked achievement survives reload with timestamp (%s)" % ach2.get_unlock_date("orders_10"))
	_assert(ach.check(ach_values).is_empty(), "M3-2: already-unlocked achievements do not re-trigger")
	if FileAccess.file_exists(ach.save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(ach.save_path))

	sim.reset()
	sim.no_timeout_streak = 7
	sim.best_no_timeout_streak = 7
	sim._handle_order_timeout(int(sim.orders[0]["id"]), 25)
	_assert(sim.no_timeout_streak == 0 and sim.best_no_timeout_streak == 7, "M3-2: timeout resets current no-timeout streak but keeps the best (7)")

	sim.reset()
	sim.elapsed_time = 60.0
	sim.agv_busy_time = 100.0
	sim.agv_total_time = 100.0
	sim._update_achievement_telemetry()
	_assert(sim.peak_agv_utilization_pct == 0.0, "M3-2: utilization telemetry ignored before 120s of operation")
	sim.elapsed_time = 121.0
	sim._update_achievement_telemetry()
	_assert(sim.peak_agv_utilization_pct >= 99.0, "M3-2: peak AGV utilization tracked after 120s (%.1f%%)" % sim.peak_agv_utilization_pct)

	sim.reset()
	var base_vals := sim.get_achievement_values()
	_assert(int(base_vals["shelves_built_total"]) == 0 and int(base_vals["conveyors_built_total"]) == 0, "M3-2: map-provided shelves/conveyors do not count toward build achievements")
	var floor_cells: Array[Vector2i] = []
	for gy in range(sim.grid.height):
		for gx in range(sim.grid.width):
			var gc := Vector2i(gx, gy)
			if floor_cells.size() < 2 and sim.grid.get_tile(gc) == WarehouseGrid.TileType.FLOOR and not sim.is_cell_occupied_by_agv(gc):
				floor_cells.append(gc)
	if floor_cells.size() >= 2:
		var sb := sim.try_build(floor_cells[0], "shelf")
		var cb := sim.try_build(floor_cells[1], "conveyor")
		var built_vals := sim.get_achievement_values()
		_assert(bool(sb["ok"]) and bool(cb["ok"]) and int(built_vals["shelves_built_total"]) == 1 and int(built_vals["conveyors_built_total"]) == 1, "M3-2: player-built structures increment achievement counters (shelf=1, conveyor=1)")
	else:
		_assert(false, "M3-2: found at least 2 open floor cells for build-counter test")

	# 19. M3-3: Game modes & dynamic difficulty curve
	sim.reset()
	var modes := sim.get_mode_list()
	var mode_ids: Dictionary = {}
	var modes_ok := modes.size() >= 3
	for m in modes:
		var mid := str(m.get("id", ""))
		if mid == "" or mode_ids.has(mid):
			modes_ok = false
		mode_ids[mid] = true
	_assert(modes_ok and mode_ids.has("standard") and mode_ids.has("endless") and mode_ids.has("challenge"), "M3-3: >= 3 selectable modes loaded from data/difficulty.json (standard/endless/challenge)")

	var std_res := sim.start_mode("standard")
	_assert(bool(std_res["ok"]) and sim.game_mode == "standard" and sim.gold == 320 and sim.max_timeouts == 5 and sim.time_limit_sec == 0.0, "M3-3: standard mode applies 320G / 5 timeouts / no time limit")
	var day1_interval := sim.get_order_spawn_interval()
	var day1_max := sim.get_order_max_active()

	var endless_res := sim.start_mode("endless")
	_assert(bool(endless_res["ok"]) and sim.gold == 360 and sim.max_timeouts >= 999 and sim.get_current_mode_name() == "无尽模式", "M3-3: endless mode removes timeout cap and starts at 360G")
	sim.elapsed_time = sim.get_day_length() * 4.0
	var day5_interval := sim.get_order_spawn_interval()
	var day5_max := sim.get_order_max_active()
	_assert(sim.get_day_index() == 5 and day5_interval < day1_interval and day5_max > day1_max and sim.get_complexity_mult() > 1.0, "M3-3: difficulty ramps with days (day5 interval %.2fs < %.2fs, max %d > %d, complexity %.2fx)" % [day5_interval, day1_interval, day5_max, day1_max, sim.get_complexity_mult()])

	var std_first_reward := 0
	var std_mode_res := sim.start_mode("standard")
	if bool(std_mode_res["ok"]) and sim.orders.size() > 0:
		std_first_reward = int(sim.orders[0]["reward"])
	var chal_res := sim.start_mode("challenge")
	var chal_first_reward := int(sim.orders[0]["reward"]) if sim.orders.size() > 0 else 0
	_assert(bool(chal_res["ok"]) and sim.time_limit_sec == 180.0 and is_equal_approx(sim.remaining_time, 180.0), "M3-3: challenge mode starts a 180s timed run")
	_assert(chal_first_reward > std_first_reward, "M3-3: challenge mode raises order rewards (%dG -> %dG)" % [std_first_reward, chal_first_reward])
	sim.remaining_time = 0.1
	sim.step(0.2)
	_assert(sim.game_over and sim.game_over_kind == "complete" and str(sim.game_over_reason).contains("限时冲榜"), "M3-3: timed run ends as completed with score summary (%s)" % sim.game_over_reason)

	sim.start_mode("standard")
	_assert(sim.game_mode == "standard" and sim.gold == 320 and sim.completed_orders == 0 and not sim.game_over, "M3-3: switching back to standard resets the run cleanly")

	# 14. Pause freezes simulation elapsed time
	var t_before := sim.elapsed_time
	sim.paused = true
	sim.step(1.0)
	_assert(is_equal_approx(sim.elapsed_time, t_before), "Paused simulation does not advance elapsed_time")
	sim.paused = false

	# 9. Failure condition (bankruptcy) + clean reset
	sim.gold = -10
	sim.step(0.05)
	_assert(sim.game_over, "Negative gold triggers game_over failure condition")
	sim.reset()
	_assert(not sim.game_over and sim.gold == 320 and sim.completed_orders == 0 and sim.agvs.size() == 3, "reset() cleanly restores initial state")

	# 20. M3-7: Full save / load (grid, stock, AGVs, orders, tech, ledger) + corrupt fallback
	sim.reset()
	sim.gold = 777
	sim.completed_orders = 42
	sim.elapsed_time = 125.0
	sim.ledger["order_income"] = 321
	var save_test_cell := Vector2i(4, 5)
	var sc_build := sim.try_build(save_test_cell, "shelf")
	_assert(bool(sc_build["ok"]), "M3-7: shelf built before save")
	var sc_cap := sim.get_building_capacity("shelf")
	sim.grid.add_shelf_item(save_test_cell, "elec", sc_cap)
	sim.grid.add_shelf_item(save_test_cell, "pack", sc_cap)
	var sc_agv_res := sim.try_buy_agv("fast")
	_assert(bool(sc_agv_res["ok"]), "M3-7: fast AGV bought before save")
	var sc_tech_id := ""
	var sc_branches := sim.get_tech_branches()
	for br in sc_branches:
		var ids := sim.get_branch_tech_ids(str(br.get("id", "")))
		if ids.size() > 0:
			sc_tech_id = str(ids[0])
			break
	if sc_tech_id == "":
		sc_tech_id = "test_tech"
	sim.tech_unlocked[sc_tech_id] = true
	sim.tech_researched_total += 1
	_assert(sim.tech_unlocked.size() >= 1, "M3-7: at least one tech unlocked before save")
	sim.agvs[0]["battery"] = 42.0
	if sim.orders.size() > 0:
		sim.orders[0]["time_left"] = 7.5
	var save_gold := sim.gold
	var save_completed := sim.completed_orders
	var save_agvs := sim.agvs.size()
	var save_orders := sim.orders.size()
	var save_tech := sim.tech_unlocked.size()
	var save_shelves := sim.grid.get_tiles_of_type(WarehouseGrid.TileType.SHELF).size()
	var save_day := sim.get_day_index()

	var mgr := SaveManager.new()
	mgr.save_path = "user://selfcheck_save.json"
	if FileAccess.file_exists(mgr.save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(mgr.save_path))
	var sc_write := mgr.write_save(sim, "manual")
	_assert(bool(sc_write["ok"]) and FileAccess.file_exists(mgr.save_path), "M3-7: save written to user:// JSON (%s)" % mgr.save_path)
	var sc_size := FileAccess.get_file_as_string(mgr.save_path).length()
	_assert(sc_size > 500, "M3-7: save payload is non-trivial (%d chars)" % sc_size)

	# Mutate the live run, then load and compare a fingerprint
	sim.gold = 1
	sim.completed_orders = 0
	sim.timeouts = 3
	sim.try_demolish(save_test_cell)
	sim.agvs[0]["battery"] = 1.0
	var sc_load := mgr.load_into(sim)
	_assert(bool(sc_load["ok"]), "M3-7: load_into() restores a valid save (%s)" % str(sc_load.get("error", "")))
	_assert(sim.gold == save_gold and sim.completed_orders == save_completed, "M3-7: gold/completed_orders restored (%dG, %d orders)" % [sim.gold, sim.completed_orders])
	_assert(sim.agvs.size() == save_agvs and sim.orders.size() == save_orders, "M3-7: AGV/order counts restored (%d AGV, %d orders)" % [sim.agvs.size(), sim.orders.size()])
	_assert(sim.tech_unlocked.size() == save_tech and sim.grid.get_tiles_of_type(WarehouseGrid.TileType.SHELF).size() == save_shelves, "M3-7: tech + grid restored (tech=%d, shelves=%d)" % [sim.tech_unlocked.size(), sim.grid.get_tiles_of_type(WarehouseGrid.TileType.SHELF).size()])
	_assert(sim.grid.get_tile(save_test_cell) == WarehouseGrid.TileType.SHELF and sim.grid.shelf_stock.get(save_test_cell, []).size() == 2, "M3-7: shelf stock restored with 2 SKUs")
	_assert(is_equal_approx(float(sim.agvs[0]["battery"]), 42.0), "M3-7: AGV battery restored (%.0f%%)" % float(sim.agvs[0]["battery"]))
	if sim.orders.size() > 0:
		_assert(is_equal_approx(float(sim.orders[0]["time_left"]), 7.5), "M3-7: order countdown restored (%.1fs)" % float(sim.orders[0]["time_left"]))
	_assert(sim.get_day_index() == save_day and sim.ledger.get("order_income", 0) == 321, "M3-7: day index and ledger restored")
	_assert(not sim.game_over and sim.gold > 0, "M3-7: loaded run is playable")

	# Idempotent round-trip: loading twice yields the same fingerprint
	var sc_load2 := mgr.load_into(sim)
	_assert(bool(sc_load2["ok"]) and sim.gold == save_gold and sim.agvs.size() == save_agvs and sim.grid.get_tiles_of_type(WarehouseGrid.TileType.SHELF).size() == save_shelves, "M3-7: repeated load is stable (no drift)")

	# Corrupt save: must fail safely and keep the current run intact
	var f_bad := FileAccess.open(mgr.save_path, FileAccess.WRITE)
	f_bad.store_string("{ this is not valid json")
	f_bad.close()
	var gold_before_bad := sim.gold
	var bad_load := mgr.load_into(sim)
	_assert(not bool(bad_load["ok"]) and str(bad_load.get("error", "")) != "", "M3-7: corrupt save is rejected with an error (%s)" % str(bad_load.get("error", "")))
	_assert(sim.gold == gold_before_bad and sim.agvs.size() == save_agvs, "M3-7: failed load keeps live game state intact")
	sim.step(0.1)
	_assert(not sim.game_over or sim.gold < 0, "M3-7: simulation still steps after a rejected corrupt save")

	# Version guard: future save versions are refused
	mgr.write_save(sim, "manual")
	var raw_save := FileAccess.get_file_as_string(mgr.save_path)
	var parsed_save: Variant = JSON.parse_string(raw_save)
	if typeof(parsed_save) == TYPE_DICTIONARY:
		parsed_save["save_version"] = 999
		var f_ver := FileAccess.open(mgr.save_path, FileAccess.WRITE)
		f_ver.store_string(JSON.stringify(parsed_save))
		f_ver.close()
	var ver_load := mgr.load_into(sim)
	_assert(not bool(ver_load["ok"]), "M3-7: unsupported save version is refused (%s)" % str(ver_load.get("error", "")))
	if FileAccess.file_exists(mgr.save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(mgr.save_path))
	if FileAccess.file_exists(mgr.settings_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(mgr.settings_path))

	# 21. M4-1: Audio feedback + persistent master volume / mute
	var sfx_missing: Array[String] = []
	for sfx_key in SfxPlayer.SFX_FILES.keys():
		if not ResourceLoader.exists(str(SfxPlayer.SFX_FILES[sfx_key])):
			sfx_missing.append(sfx_key)
	_assert(sfx_missing.is_empty(), "M4-1: all %d SFX streams exist (build/demolish/order/deliver/charge/alarm)" % SfxPlayer.SFX_FILES.size())
	_assert(SfxPlayer.SFX_FILES.has("order_new") and SfxPlayer.SFX_FILES.has("deliver") and SfxPlayer.SFX_FILES.has("charge") and SfxPlayer.SFX_FILES.has("low_battery") and SfxPlayer.SFX_FILES.has("timeout"), "M4-1: distinct order/deliver/charge/alarm sounds mapped")

	var audio_path := "user://selfcheck_audio.json"
	if FileAccess.file_exists(audio_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(audio_path))
	var sp := SfxPlayer.new()
	sp.settings_path = audio_path
	sp.load_settings()
	_assert(sp.volume_pct() == 80 and not sp.muted, "M4-1: default master volume 80% and unmuted")
	sp.set_volume(0.35)
	sp.set_muted(true)
	sp.save_settings()
	var sp2 := SfxPlayer.new()
	sp2.settings_path = audio_path
	sp2.load_settings()
	_assert(sp2.volume_pct() == 35 and sp2.muted, "M4-1: master volume and mute survive reload (%d%%, muted=%s)" % [sp2.volume_pct(), str(sp2.muted)])
	_assert(sp2.toggle_mute() == false, "M4-1: toggle_mute unmutes and keeps volume (%d%%)" % sp2.volume_pct())
	sp.free()
	sp2.free()
	if FileAccess.file_exists(audio_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(audio_path))

	# 22. M4-2: 5-step tutorial state machine, persistence, skip/replay, legacy guard
	var tut_path := "user://selfcheck_tutorial.json"
	var tut := TutorialManager.new()
	tut.save_path = tut_path
	tut.reset_all()
	_assert(tut.step_count() == 5, "M4-2: tutorial defines exactly 5 guided steps")
	var tut_ids: Dictionary = {}
	var step_texts_ok := true
	for tst in TutorialManager.STEPS:
		tut_ids[str(tst.get("id", ""))] = true
		if str(tst.get("title", "")) == "" or str(tst.get("body", "")) == "" or str(tst.get("target", "")) == "":
			step_texts_ok = false
	_assert(tut_ids.size() == 5 and step_texts_ok, "M4-2: all tutorial steps have title/body/target and unique ids")
	_assert(str(TutorialManager.STEPS[0].get("id", "")) == "build_shelf" and str(TutorialManager.STEPS[4].get("id", "")) == "open_stats", "M4-2: tutorial covers build -> buy -> order -> deliver -> stats")

	tut.begin_fresh()
	_assert(tut.active and tut.step_index == 0, "M4-2: fresh tutorial starts at step 1")
	for i in range(4):
		var done_mid := tut.advance()
		_assert(not done_mid and tut.step_index == i + 1, "M4-2: tutorial advances to step %d" % (i + 2))
	var tut_done := tut.advance()
	_assert(tut_done and tut.completed and not tut.active, "M4-2: completing step 5 marks tutorial completed")
	var tut2 := TutorialManager.new()
	tut2.save_path = tut_path
	tut2.load_from_disk()
	_assert(tut2.completed and not tut2.active, "M4-2: completed tutorial stays hidden after reload (persisted)")
	tut2.begin_replay()
	_assert(tut2.active and tut2.step_index == 0, "M4-2: replay restarts tutorial at step 1")
	tut2.skip()
	_assert(tut2.skipped and not tut2.active, "M4-2: skip stores skipped flag and closes tutorial")
	var tut3 := TutorialManager.new()
	tut3.save_path = tut_path
	tut3.load_from_disk()
	_assert(tut3.skipped and not tut3.active, "M4-2: skipped tutorial does not pop again after reload")
	var tut4 := TutorialManager.new()
	tut4.save_path = "user://selfcheck_tutorial_legacy.json"
	tut4.reset_all()
	tut4.skip_legacy()
	_assert(tut4.skipped and not tut4.active and tut4.has_state, "M4-2: legacy save suppresses tutorial without showing it")
	for p in [tut_path, "user://selfcheck_tutorial_legacy.json"]:
		if FileAccess.file_exists(str(p)):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(str(p)))

	# 23. M4-2: every building/AGV exposes name/price/capacity attributes for hover tooltips
	var building_attrs_ok := true
	for bkey in ["shelf", "pick_station", "charger", "conveyor", "sorter"]:
		var bcfg := sim.get_building_cfg(bkey)
		if str(bcfg.get("name", "")) == "" or int(bcfg.get("cost", -1)) < 0 or int(bcfg.get("capacity", 0)) < 1:
			building_attrs_ok = false
	_assert(building_attrs_ok, "M4-2: all 5 buildable buildings expose name/cost/capacity for tooltips")
	var agv_attrs_ok := true
	for tid in sim.get_agv_type_order():
		var acfg := sim.get_agv_type_cfg(tid)
		if str(acfg.get("name", "")) == "" or int(acfg.get("cost", -1)) < 0 or float(acfg.get("speed_cells_per_sec", 0.0)) <= 0.0 or int(acfg.get("carry_capacity", 0)) < 1:
			agv_attrs_ok = false
	_assert(agv_attrs_ok, "M4-2: all %d AGV types expose name/cost/speed/carry for tooltips" % sim.get_agv_type_order().size())
	var pinned_order := sim.orders[0] if not sim.orders.is_empty() else {}
	if not pinned_order.is_empty():
		pinned_order["pinned"] = true
		var urg := sim._compute_order_urgency(pinned_order, sim.get_scheduler_cfg())
		_assert(float(urg["score"]) >= 10.0, "M4-2: pinned order receives scheduler priority bonus (score %.1f)" % float(urg["score"]))
		pinned_order["pinned"] = false

	# 24. M4-3: stress scenario generates 2000 AGV + cargo entities and animates them
	var stress := StressScenario.new()
	stress.spawn(500, 1500, Rect2(Vector2.ZERO, Vector2(1800.0, 1100.0)))
	_assert(stress.total_entities() == 2000 and stress.agv_positions.size() == 500 and stress.cargo_positions.size() == 1500, "M4-3: stress scenario spawns 2000 entities (500 AGV + 1500 cargo)")
	var p0: Vector2 = stress.agv_positions[0]
	var c0: Vector2 = stress.cargo_positions[0]
	stress.step(0.05)
	_assert(stress.agv_positions[0] != p0 and stress.cargo_positions[0] != c0, "M4-3: stress entities update positions each frame")
	var in_bounds := true
	for i in range(0, stress.agv_positions.size(), 37):
		var p: Vector2 = stress.agv_positions[i]
		if p.x < -1.0 or p.y < -1.0 or p.x > 1801.0 or p.y > 1101.0:
			in_bounds = false
	_assert(in_bounds, "M4-3: stress AGVs stay inside configured world bounds")

	if _failures.is_empty():
		print("=== ALL HEADLESS SELF-CHECKS PASSED ===")
		quit(0)
	else:
		printerr("=== SELF-CHECK FAILED (%d failures) ===" % _failures.size())
		quit(1)
