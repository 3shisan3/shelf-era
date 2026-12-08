extends SceneTree

var _failures: Array[String] = []


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		printerr("[FAIL] %s" % msg)
	else:
		print("[PASS] %s" % msg)


func _initialize() -> void:
	print("=== Shelf Era Headless Self-Check (M0 + M1-1/M1-2/M1-3) ===")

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

	# 8. Pause freezes simulation elapsed time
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
