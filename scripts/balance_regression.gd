extends SceneTree

## M4-4: 数值平衡自动化回归。
## 用 4 套自动运营策略（标准车队 / 升级流 / 高速流 / 重载流）各跑 600 模拟秒，
## 统计早（0-180s）/ 中（180-420s）/ 晚（420-600s）三期的出单、超时、金币与利用率，
## 检查无必然死局、无资金链断裂、无数值膨胀崩坏。结果写 JSON 供证据留档。

const RUN_SECONDS := 600.0
const DT := 0.05

var _failures: Array[String] = []


func _initialize() -> void:
	var out_path := ""
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_path = args[0]
	print("=== Shelf Era M4-4 Balance Regression ===")
	var sim := WarehouseSimulation.new()
	var strategies := [
		{
			"id": "baseline_standard",
			"name": "标准车队 · 稳健运营",
			"agv_types": ["standard"],
			"agv_target": 16,
			"shelf_target": 34,
			"upgrades": false,
			"techs": false,
			"reserve": 200,
		},
		{
			"id": "upgraded_standard",
			"name": "标准车队 · 升级科技流",
			"agv_types": ["standard"],
			"agv_target": 16,
			"shelf_target": 34,
			"upgrades": true,
			"techs": true,
			"reserve": 220,
		},
		{
			"id": "fast_fleet",
			"name": "高速车队 · 急单流",
			"agv_types": ["fast", "shuttle"],
			"agv_target": 16,
			"shelf_target": 34,
			"upgrades": true,
			"techs": true,
			"reserve": 200,
		},
		{
			"id": "heavy_fleet",
			"name": "重载车队 · 大宗流",
			"agv_types": ["heavy", "standard"],
			"agv_target": 12,
			"shelf_target": 38,
			"upgrades": true,
			"techs": true,
			"reserve": 220,
		},
	]
	var results: Array = []
	var survivors := 0
	for strat in strategies:
		var res := _run_strategy(sim, strat)
		results.append(res)
		print("[RESULT] %s: completed=%d timeouts=%d/%d gold=%d game_over=%s late=%d" % [
			str(res["id"]),
			int(res["completed"]),
			int(res["timeouts"]),
			int(res["max_timeouts"]),
			int(res["gold"]),
			str(res["game_over"]),
			int(res["late_completed"]),
		])
		var rid := str(res["id"])
		if rid == "baseline_standard":
			# 对照组的定位：完全不升级科技。允许它在难度曲线上撞到 5 次超时上限，
			# 但必须是「超时失败」而不是死锁/破产，且失败前仍持续出单。
			_check(int(res["completed"]) >= 80, "baseline (no upgrades): still delivers >=80 orders before cap (%d)" % int(res["completed"]))
			_check(int(res["gold"]) > 0, "baseline (no upgrades): never bankrupt (gold=%d)" % int(res["gold"]))
			if bool(res["game_over"]):
				_check(str(res["game_over_reason"]).find("超时") != -1, "baseline: failure is the designed timeout cap, not a deadlock (%s)" % str(res["game_over_reason"]))
		else:
			survivors += 1
			_check(not bool(res["game_over"]), "%s: survives full 600s (%s)" % [rid, str(res["game_over_reason"])])
			_check(int(res["completed"]) >= 40, "%s: completes meaningful orders (>=40, got %d)" % [rid, int(res["completed"])])
			_check(int(res["late_completed"]) >= 5, "%s: still completes orders in late phase (>=5, got %d)" % [rid, int(res["late_completed"])])
			_check(int(res["gold"]) < 200000, "%s: economy stays bounded (<200000G, got %d)" % [rid, int(res["gold"])])
			_check(int(res["timeouts"]) < int(res["max_timeouts"]), "%s: timeout budget not exhausted (%d/%d)" % [rid, int(res["timeouts"]), int(res["max_timeouts"])])
	_check(survivors >= 3, "at least 3 of 4 strategies keep operating for the full 600s (got %d)" % survivors)
	_check(_has_no_deadlock(results), "no strategy stalls: every run keeps delivering orders until it ends")

	var report := {
		"generated_at": Time.get_datetime_string_from_system(),
		"run_seconds": RUN_SECONDS,
		"strategies": results,
		"failures": _failures,
	}
	if out_path != "":
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(report, "\t"))
			f.close()
			print("wrote ", out_path)
	if _failures.is_empty():
		print("=== BALANCE REGRESSION PASSED ===")
		quit(0)
	else:
		printerr("=== BALANCE REGRESSION FAILED (%d) ===" % _failures.size())
		for f in _failures:
			printerr("  - ", f)
		quit(1)


func _has_no_deadlock(results: Array) -> bool:
	for r in results:
		var phases: Array = r.get("phases", [])
		var completed := int(r.get("completed", 0))
		if completed <= 0:
			return false
		if phases.size() == 3 and int(phases[2].get("completed", 0)) <= 0 and float(r.get("elapsed", 0.0)) >= 600.0:
			return false
	return true


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("[PASS] ", msg)
	else:
		_failures.append(msg)
		printerr("[FAIL] ", msg)


func _run_strategy(sim: WarehouseSimulation, strat: Dictionary) -> Dictionary:
	sim.switch_map("starter_warehouse")
	sim.set_speed(2.0)
	var candidates: Array[Vector2i] = _shelf_candidates(sim)
	var cum := [0, 0, 0, 0]
	var marks := [180.0, 420.0, 600.0]
	var mark_idx := 0
	var ticks := int(RUN_SECONDS / (DT * 2.0))
	for tick in range(ticks):
		sim.step(DT)
		if tick % 40 == 0:
			_policy(sim, strat, candidates, tick)
		if mark_idx < 3 and sim.elapsed_time >= float(marks[mark_idx]):
			cum[mark_idx + 1] = sim.completed_orders
			mark_idx += 1
		if sim.game_over:
			break
	cum[3] = sim.completed_orders
	var analytics := sim.get_analytics_summary()
	var phase_completed := [
		int(cum[1] - cum[0]),
		int(cum[2] - cum[1]),
		int(cum[3] - cum[2]),
	]
	return {
		"id": str(strat["id"]),
		"name": str(strat["name"]),
		"completed": sim.completed_orders,
		"late_completed": phase_completed[2],
		"timeouts": sim.timeouts,
		"max_timeouts": sim.max_timeouts,
		"gold": sim.gold,
		"total_earned": sim.total_earned,
		"agvs": sim.agvs.size(),
		"fleet": sim.get_agv_type_counts(),
		"shelves": sim.grid.get_tiles_of_type(WarehouseGrid.TileType.SHELF).size(),
		"upgrades": sim.upgrade_levels.duplicate(),
		"techs": sim.tech_unlocked.size(),
		"orders_per_min": snappedf(float(analytics["orders_per_min"]), 0.01),
		"utilization_pct": snappedf(float(analytics["agv_utilization_pct"]), 0.1),
		"peak_gold": sim.peak_gold,
		"game_over": sim.game_over,
		"game_over_reason": sim.game_over_reason,
		"phases": [
			{"phase": "early_0_180", "completed": phase_completed[0]},
			{"phase": "mid_180_420", "completed": phase_completed[1]},
			{"phase": "late_420_600", "completed": phase_completed[2]},
		],
		"elapsed": snappedf(sim.elapsed_time, 0.1),
		"ledger": sim.ledger.duplicate(),
	}


func _shelf_candidates(sim: WarehouseSimulation) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var g := sim.grid
	# 只在已有货架行附近补货架，保留主通道，避免自动建造把路径堵死
	var shelf_rows: Array[int] = []
	for cell_var in g.get_tiles_of_type(WarehouseGrid.TileType.SHELF):
		var cell: Vector2i = cell_var
		if not shelf_rows.has(cell.y):
			shelf_rows.append(cell.y)
	for y in shelf_rows:
		for x in range(3, g.width - 3):
			var cell := Vector2i(x, y)
			if bool(sim.can_build(cell, "shelf")["ok"]):
				out.append(cell)
	return out


func _policy(sim: WarehouseSimulation, strat: Dictionary, candidates: Array[Vector2i], tick: int) -> void:
	if sim.game_over:
		return
	var reserve := int(strat["reserve"])
	var agv_target := int(strat["agv_target"])
	var shelf_target := int(strat["shelf_target"])
	var types: Array = strat["agv_types"]

	# 1) 先补机器人保证运力，再补货架
	if sim.agvs.size() < agv_target and sim.gold >= reserve + 110:
		var type_id := str(types[sim.agvs.size() % types.size()])
		sim.try_buy_agv(type_id)

	if sim.gold > reserve and sim.grid.get_tiles_of_type(WarehouseGrid.TileType.SHELF).size() < shelf_target:
		var attempts := 0
		while not candidates.is_empty() and attempts < 2:
			var cell: Vector2i = candidates.pop_front()
			if bool(sim.try_build(cell, "shelf")["ok"]):
				attempts += 1

	# 2) 解锁扩建区（增加可建面积）
	if sim.gold > reserve + 300:
		for z in sim.expansion_zones:
			if not bool(z.get("unlocked", false)):
				var r := sim.try_unlock_expansion(str(z.get("id", "")))
				if bool(r.get("ok", false)):
					for c in _shelf_candidates(sim):
						candidates.append(c)
					break

	# 3) 升级 / 科技（先补满运力再投资，避免早期现金流断裂）
	if bool(strat["upgrades"]) and sim.agvs.size() >= agv_target and sim.gold > reserve + 250:
		for up_id in sim.get_upgrade_order():
			if sim.get_upgrade_level(up_id) < sim.get_upgrade_max_level(up_id):
				var r := sim.try_buy_upgrade(up_id)
				if bool(r.get("ok", false)):
					break
	if bool(strat["techs"]) and sim.agvs.size() >= agv_target and sim.gold > reserve + 350:
		for tech_id in ["belt_drive", "sorter_logic", "parallel_pack", "dense_cell", "fast_charge"]:
			if not sim.is_tech_unlocked(tech_id):
				var r := sim.try_research_tech(tech_id)
				if bool(r.get("ok", false)):
					break
