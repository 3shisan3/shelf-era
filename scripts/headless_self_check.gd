extends SceneTree

var _failures: Array[String] = []


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		printerr("[FAIL] %s" % msg)
	else:
		print("[PASS] %s" % msg)


func _initialize() -> void:
	print("=== Shelf Era Headless Self-Check (M0 + M1-1..M1-7) ===")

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

	# 11. Pause freezes simulation elapsed time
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

	if _failures.is_empty():
		print("=== ALL HEADLESS SELF-CHECKS PASSED ===")
		quit(0)
	else:
		printerr("=== SELF-CHECK FAILED (%d failures) ===" % _failures.size())
		quit(1)
