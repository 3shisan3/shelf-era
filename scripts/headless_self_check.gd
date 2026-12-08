extends SceneTree

var _failures: Array[String] = []


func _assert(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)
		printerr("[FAIL] %s" % msg)
	else:
		print("[PASS] %s" % msg)


func _initialize() -> void:
	print("=== Shelf Era Headless Self-Check (M0-4 / M0-5) ===")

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

	# 4. Build, demolish, and refund logic
	var open_cell := Vector2i(4, 4)
	var b_res := sim.try_build(open_cell, "shelf")
	_assert(bool(b_res["ok"]), "Building shelf on open cell (4,4) succeeds")
	_assert(sim.grid.get_tile(open_cell) == WarehouseGrid.TileType.SHELF, "Grid stores SHELF in flat array")
	_assert(sim.gold == 280, "Gold deducted by shelf cost (320 -> 280)")

	var dup_res := sim.try_build(open_cell, "shelf")
	_assert(not bool(dup_res["ok"]), "Building on occupied cell is rejected")

	var d_res := sim.try_demolish(open_cell)
	_assert(bool(d_res["ok"]) and int(d_res["refund"]) == 20, "Demolishing shelf refunds 50% (20G)")
	_assert(sim.gold == 300, "Gold updated after demolish refund (280 -> 300)")

	var dock_del := sim.try_demolish(Vector2i(0, 3))
	_assert(not bool(dock_del["ok"]), "Demolishing fixed inbound dock is rejected")

	# 5. Buy AGV + 2x speed simulation stepping until >= 3 orders complete
	var buy_res := sim.try_buy_agv()
	_assert(bool(buy_res["ok"]) and sim.agvs.size() == 4, "Buying AGV spawns 4th AGV and deducts 100G")
	sim.set_speed(2.0)

	var delivered_events := 0
	for _tick in range(900): # 900 * 0.05s * 2x = 90s simulated time
		sim.step(0.05)
		for ev in sim.drain_events():
			if ev == "deliver":
				delivered_events += 1
		if sim.completed_orders >= 4:
			break

	_assert(sim.completed_orders >= 4, "AGVs complete >= 4 orders autonomously (completed=%d)" % sim.completed_orders)
	_assert(delivered_events >= 4, "Deliver SFX events emitted (%d)" % delivered_events)
	_assert(sim.total_earned > 0, "Total earned gold increased (%dG)" % sim.total_earned)

	# 6. Pause freezes simulation elapsed time
	var t_before := sim.elapsed_time
	sim.paused = true
	sim.step(1.0)
	_assert(is_equal_approx(sim.elapsed_time, t_before), "Paused simulation does not advance elapsed_time")
	sim.paused = false

	# 7. Failure condition (bankruptcy) + clean reset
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
