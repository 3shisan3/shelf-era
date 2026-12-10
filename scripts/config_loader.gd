class_name ConfigLoader
extends RefCounted

const DEFAULT_CONFIG_PATH := "res://data/config.json"


static func load_bundle(config_path: String = DEFAULT_CONFIG_PATH, map_override_path: String = "") -> Dictionary:
	var warnings: Array[String] = []
	var used_fallback := false
	var defaults := build_default_config()

	var root_res := _read_json_dict(config_path)
	var root_cfg: Dictionary = {}
	if bool(root_res["ok"]):
		root_cfg = root_res["data"]
	else:
		used_fallback = true
		warnings.append("Main config fallback (%s): %s" % [config_path, str(root_res["error"])])
		root_cfg = defaults.duplicate(true)

	var files_cfg: Dictionary = root_cfg.get("files", {}) if typeof(root_cfg.get("files")) == TYPE_DICTIONARY else {}

	# 1. Economy
	var econ_raw: Dictionary = root_cfg.get("economy", {}) if typeof(root_cfg.get("economy")) == TYPE_DICTIONARY else {}
	var econ_def: Dictionary = defaults["economy"]
	var econ := {
		"starting_gold": _valid_int(econ_raw, "starting_gold", int(econ_def["starting_gold"]), 0, 1000000, warnings),
		"max_timeouts": _valid_int(econ_raw, "max_timeouts", int(econ_def["max_timeouts"]), 1, 100, warnings),
		"timeout_penalty": _valid_int(econ_raw, "timeout_penalty", int(econ_def["timeout_penalty"]), 0, 10000, warnings),
		"shelf_bonus": _valid_int(econ_raw, "shelf_bonus", int(econ_def["shelf_bonus"]), 0, 10000, warnings),
		"pick_station_bonus": _valid_int(econ_raw, "pick_station_bonus", int(econ_def["pick_station_bonus"]), 0, 10000, warnings),
		"demolish_refund_ratio": _valid_float(econ_raw, "demolish_refund_ratio", float(econ_def["demolish_refund_ratio"]), 0.0, 1.0, warnings),
		"bankruptcy_line": _valid_int(econ_raw, "bankruptcy_line", int(econ_def["bankruptcy_line"]), -100000, 10000, warnings),
		"upkeep_interval_sec": _valid_float(econ_raw, "upkeep_interval_sec", float(econ_def["upkeep_interval_sec"]), 5.0, 300.0, warnings),
		"facility_upkeep_base": _valid_int(econ_raw, "facility_upkeep_base", int(econ_def["facility_upkeep_base"]), 0, 10000, warnings),
		"agv_upkeep_per_unit": _valid_int(econ_raw, "agv_upkeep_per_unit", int(econ_def["agv_upkeep_per_unit"]), 0, 1000, warnings),
		"building_upkeep_per_unit": _valid_int(econ_raw, "building_upkeep_per_unit", int(econ_def["building_upkeep_per_unit"]), 0, 1000, warnings),
	}

	# 1b. Scheduler & avoidance parameters (M1-4)
	var sched_raw: Dictionary = root_cfg.get("scheduler", {}) if typeof(root_cfg.get("scheduler")) == TYPE_DICTIONARY else {}
	var sched_def: Dictionary = defaults["scheduler"]
	var scheduler := {
		"distance_weight": _valid_float(sched_raw, "distance_weight", float(sched_def["distance_weight"]), 0.1, 20.0, warnings),
		"urgency_weight": _valid_float(sched_raw, "urgency_weight", float(sched_def["urgency_weight"]), 0.0, 200.0, warnings),
		"urgent_threshold_sec": _valid_float(sched_raw, "urgent_threshold_sec", float(sched_def["urgent_threshold_sec"]), 1.0, 120.0, warnings),
		"urgent_bonus": _valid_float(sched_raw, "urgent_bonus", float(sched_def["urgent_bonus"]), 0.0, 200.0, warnings),
		"packed_priority_bonus": _valid_float(sched_raw, "packed_priority_bonus", float(sched_def["packed_priority_bonus"]), 0.0, 200.0, warnings),
		"restock_base_priority": _valid_float(sched_raw, "restock_base_priority", float(sched_def["restock_base_priority"]), 0.0, 100.0, warnings),
		"yield_repath_sec": _valid_float(sched_raw, "yield_repath_sec", float(sched_def["yield_repath_sec"]), 0.1, 5.0, warnings),
		"yield_max_wait_sec": _valid_float(sched_raw, "yield_max_wait_sec", float(sched_def["yield_max_wait_sec"]), 0.3, 10.0, warnings),
		"congestion_cell_penalty": _valid_float(sched_raw, "congestion_cell_penalty", float(sched_def["congestion_cell_penalty"]), 1.0, 50.0, warnings),
	}

	# 2. Buildings (external file or inline)
	var bld_raw: Dictionary = {}
	if files_cfg.has("buildings"):
		var b_path := str(files_cfg["buildings"])
		var b_res := _read_json_dict(b_path)
		if bool(b_res["ok"]) and typeof(b_res["data"].get("buildings")) == TYPE_DICTIONARY:
			bld_raw = b_res["data"]["buildings"]
		else:
			used_fallback = true
			warnings.append("Buildings fallback (%s): %s" % [b_path, str(b_res["error"])])
	elif typeof(root_cfg.get("buildings")) == TYPE_DICTIONARY:
		bld_raw = root_cfg["buildings"]
	else:
		used_fallback = true
		warnings.append("Buildings section missing; using defaults.")
	var buildings := _validate_buildings(bld_raw, defaults["buildings"], warnings)

	# 3. AGV config & multi-type registry (M2-2: external file or inline)
	var agv_file_data: Dictionary = {}
	var agv_raw: Dictionary = {}
	if files_cfg.has("agvs"):
		var a_path := str(files_cfg["agvs"])
		var a_res := _read_json_dict(a_path)
		if bool(a_res["ok"]):
			agv_file_data = a_res["data"]
			if typeof(agv_file_data.get("agv")) == TYPE_DICTIONARY:
				agv_raw = agv_file_data["agv"]
		else:
			used_fallback = true
			warnings.append("AGVs fallback (%s): %s" % [a_path, str(a_res["error"])])
	elif typeof(root_cfg.get("agv")) == TYPE_DICTIONARY:
		agv_raw = root_cfg["agv"]
	else:
		used_fallback = true
		warnings.append("AGV section missing; using defaults.")
	var agv := _validate_agv(agv_raw, defaults["agv"], warnings)
	var agv_max_count := _valid_int(agv_file_data, "max_count", int(agv.get("max_count", 24)), 1, 256, warnings)
	agv["max_count"] = agv_max_count
	var agv_types_res := _validate_agv_types(agv_file_data, defaults["agv_types"], agv, warnings)
	var agv_types: Dictionary = agv_types_res["types"]
	var agv_type_order: Array = agv_types_res["order"]
	var agv_default_type: String = str(agv_types_res["default_type"])

	# 4. Orders config (external file or inline)
	var ord_raw: Dictionary = {}
	if files_cfg.has("orders"):
		var o_path := str(files_cfg["orders"])
		var o_res := _read_json_dict(o_path)
		if bool(o_res["ok"]) and typeof(o_res["data"].get("orders")) == TYPE_DICTIONARY:
			ord_raw = o_res["data"]["orders"]
		else:
			used_fallback = true
			warnings.append("Orders fallback (%s): %s" % [o_path, str(o_res["error"])])
	elif typeof(root_cfg.get("orders")) == TYPE_DICTIONARY:
		ord_raw = root_cfg["orders"]
	else:
		used_fallback = true
		warnings.append("Orders section missing; using defaults.")
	var orders := _validate_orders(ord_raw, defaults["orders"], warnings)

	# 5. Map layout + grid (external map file or inline)
	var map_raw: Dictionary = {}
	var map_path := map_override_path if map_override_path != "" else str(files_cfg.get("default_map", ""))
	if map_path != "":
		var m_res := _read_json_dict(map_path)
		if bool(m_res["ok"]):
			map_raw = m_res["data"]
		else:
			used_fallback = true
			warnings.append("Map fallback (%s): %s" % [map_path, str(m_res["error"])])
	elif typeof(root_cfg.get("grid")) == TYPE_DICTIONARY and typeof(root_cfg.get("initial_layout")) == TYPE_DICTIONARY:
		map_raw = {
			"id": "inline",
			"name": "Inline Warehouse",
			"grid": root_cfg["grid"],
			"initial_layout": root_cfg["initial_layout"],
		}
	else:
		used_fallback = true
		warnings.append("Map layout missing; using default map.")

	var validated_map := _validate_map(map_raw, defaults, warnings)
	var maps_list := _validate_maps_registry(root_cfg.get("maps", []), defaults["maps"], warnings)

	var merged := {
		"version": str(root_cfg.get("version", "0.5.0")),
		"map_id": str(validated_map["id"]),
		"map_name": str(validated_map["name"]),
		"maps": maps_list,
		"grid": validated_map["grid"],
		"economy": econ,
		"scheduler": scheduler,
		"buildings": buildings,
		"agv": agv,
		"agv_types": agv_types,
		"agv_type_order": agv_type_order,
		"agv_default_type": agv_default_type,
		"agv_max_count": agv_max_count,
		"orders": orders,
		"initial_layout": validated_map["initial_layout"],
	}

	return {
		"config": merged,
		"warnings": warnings,
		"used_fallback": used_fallback or warnings.size() > 0,
	}


static func _read_json_dict(path: String) -> Dictionary:
	if path == "" or not FileAccess.file_exists(path):
		return {"ok": false, "data": {}, "error": "file not found"}
	var raw := FileAccess.get_file_as_string(path)
	if raw.strip_edges() == "":
		return {"ok": false, "data": {}, "error": "empty file"}
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "data": {}, "error": "invalid JSON object"}
	return {"ok": true, "data": parsed, "error": ""}


static func _valid_int(d: Dictionary, key: String, fallback: int, min_v: int, max_v: int, warnings: Array[String]) -> int:
	if not d.has(key):
		return fallback
	var v: Variant = d[key]
	if typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT:
		warnings.append("Field '%s' invalid type; fallback=%d" % [key, fallback])
		return fallback
	var iv := int(v)
	if iv < min_v or iv > max_v:
		warnings.append("Field '%s' out of range (%d); clamped to [%d,%d]" % [key, iv, min_v, max_v])
		return clampi(iv, min_v, max_v)
	return iv


static func _valid_float(d: Dictionary, key: String, fallback: float, min_v: float, max_v: float, warnings: Array[String]) -> float:
	if not d.has(key):
		return fallback
	var v: Variant = d[key]
	if typeof(v) != TYPE_INT and typeof(v) != TYPE_FLOAT:
		warnings.append("Field '%s' invalid type; fallback=%.2f" % [key, fallback])
		return fallback
	var fv := float(v)
	if fv < min_v or fv > max_v:
		warnings.append("Field '%s' out of range (%.2f); clamped to [%.2f,%.2f]" % [key, fv, min_v, max_v])
		return clampf(fv, min_v, max_v)
	return fv


static func _validate_buildings(raw: Dictionary, defs: Dictionary, warnings: Array[String]) -> Dictionary:
	var out := {}
	for bkey in defs.keys():
		var def_b: Dictionary = defs[bkey]
		var src_b: Dictionary = raw.get(bkey, {}) if typeof(raw.get(bkey)) == TYPE_DICTIONARY else {}
		if src_b.is_empty():
			warnings.append("Building '%s' missing; using default." % str(bkey))
		var item := {
			"tile_id": int(src_b.get("tile_id", def_b["tile_id"])),
			"name": str(src_b.get("name", def_b["name"])),
			"cost": _valid_int(src_b, "cost", int(def_b["cost"]), 0, 100000, warnings),
			"walkable": bool(src_b.get("walkable", def_b["walkable"])),
			"demolishable": bool(src_b.get("demolishable", def_b["demolishable"])),
			"capacity": _valid_int(src_b, "capacity", int(def_b["capacity"]), 0, 64, warnings),
			"color": str(src_b.get("color", def_b.get("color", "#334e68"))),
		}
		if def_b.has("pack_duration") or src_b.has("pack_duration"):
			item["pack_duration"] = _valid_float(src_b, "pack_duration", float(def_b.get("pack_duration", 2.2)), 0.2, 60.0, warnings)
		if def_b.has("replenish_interval") or src_b.has("replenish_interval"):
			item["replenish_interval"] = _valid_float(src_b, "replenish_interval", float(def_b.get("replenish_interval", 2.8)), 0.3, 60.0, warnings)
		if def_b.has("service_duration") or src_b.has("service_duration"):
			item["service_duration"] = _valid_float(src_b, "service_duration", float(def_b.get("service_duration", 0.6)), 0.1, 30.0, warnings)
		if def_b.has("charge_rate_per_sec") or src_b.has("charge_rate_per_sec"):
			item["charge_rate_per_sec"] = _valid_float(src_b, "charge_rate_per_sec", float(def_b.get("charge_rate_per_sec", 22.0)), 1.0, 200.0, warnings)
		if def_b.has("belt_speed_cells_per_sec") or src_b.has("belt_speed_cells_per_sec"):
			item["belt_speed_cells_per_sec"] = _valid_float(src_b, "belt_speed_cells_per_sec", float(def_b.get("belt_speed_cells_per_sec", 1.85)), 0.3, 12.0, warnings)
		out[bkey] = item
	return out


static func _validate_agv(raw: Dictionary, def_a: Dictionary, warnings: Array[String]) -> Dictionary:
	return {
		"id": str(raw.get("id", def_a.get("id", "standard"))),
		"name": str(raw.get("name", def_a.get("name", "标准搬运 AGV"))),
		"short_name": str(raw.get("short_name", def_a.get("short_name", "标准车"))),
		"cost": _valid_int(raw, "cost", int(def_a["cost"]), 1, 100000, warnings),
		"speed_cells_per_sec": _valid_float(raw, "speed_cells_per_sec", float(def_a["speed_cells_per_sec"]), 0.5, 30.0, warnings),
		"carry_capacity": _valid_int(raw, "carry_capacity", int(def_a.get("carry_capacity", 1)), 1, 8, warnings),
		"pickup_duration": _valid_float(raw, "pickup_duration", float(def_a["pickup_duration"]), 0.05, 10.0, warnings),
		"dropoff_duration": _valid_float(raw, "dropoff_duration", float(def_a["dropoff_duration"]), 0.05, 10.0, warnings),
		"max_count": _valid_int(raw, "max_count", int(def_a.get("max_count", 24)), 1, 256, warnings),
		"battery_max": _valid_float(raw, "battery_max", float(def_a["battery_max"]), 20.0, 1000.0, warnings),
		"drain_move_per_sec": _valid_float(raw, "drain_move_per_sec", float(def_a["drain_move_per_sec"]), 0.0, 50.0, warnings),
		"drain_carry_per_sec": _valid_float(raw, "drain_carry_per_sec", float(def_a["drain_carry_per_sec"]), 0.0, 50.0, warnings),
		"drain_idle_per_sec": _valid_float(raw, "drain_idle_per_sec", float(def_a["drain_idle_per_sec"]), 0.0, 20.0, warnings),
		"low_battery_threshold": _valid_float(raw, "low_battery_threshold", float(def_a["low_battery_threshold"]), 5.0, 80.0, warnings),
		"resume_battery_threshold": _valid_float(raw, "resume_battery_threshold", float(def_a["resume_battery_threshold"]), 50.0, 100.0, warnings),
		"depleted_speed_multiplier": _valid_float(raw, "depleted_speed_multiplier", float(def_a["depleted_speed_multiplier"]), 0.1, 1.0, warnings),
		"upkeep_cost": _valid_int(raw, "upkeep_cost", int(def_a.get("upkeep_cost", 6)), 0, 1000, warnings),
		"sprite_key": str(raw.get("sprite_key", def_a.get("sprite_key", "standard"))),
		"scale": _valid_float(raw, "scale", float(def_a.get("scale", 0.88)), 0.4, 1.5, warnings),
		"badge_color": str(raw.get("badge_color", def_a.get("badge_color", "#f97316"))),
		"desc": str(raw.get("desc", def_a.get("desc", ""))),
	}


static func _validate_agv_types(file_data: Dictionary, def_types: Dictionary, fallback_std: Dictionary, warnings: Array[String]) -> Dictionary:
	var raw_types: Dictionary = file_data.get("types", {}) if typeof(file_data.get("types")) == TYPE_DICTIONARY else {}
	var out_types: Dictionary = {}
	var order: Array = []

	if raw_types.is_empty():
		for tk in ["standard", "fast", "heavy"]:
			if def_types.has(tk):
				out_types[tk] = def_types[tk].duplicate(true)
				order.append(tk)
	else:
		# Respect explicit type_order if provided
		var raw_order: Variant = file_data.get("type_order", [])
		var keys_to_load: Array[String] = []
		if typeof(raw_order) == TYPE_ARRAY:
			for k in raw_order:
				var ks := str(k)
				if raw_types.has(ks) and not keys_to_load.has(ks):
					keys_to_load.append(ks)
		for k in raw_types.keys():
			var ks := str(k)
			if not keys_to_load.has(ks):
				keys_to_load.append(ks)
		for tk in keys_to_load:
			var src_t: Variant = raw_types[tk]
			if typeof(src_t) != TYPE_DICTIONARY:
				warnings.append("AGV type '%s' invalid; skipped." % tk)
				continue
			var def_t: Dictionary = def_types.get(tk, fallback_std)
			var merged_t := _validate_agv(src_t, def_t, warnings)
			merged_t["id"] = tk
			out_types[tk] = merged_t
			order.append(tk)

	if out_types.is_empty():
		out_types["standard"] = fallback_std.duplicate(true)
		order = ["standard"]

	var def_key := str(file_data.get("default_type", order[0]))
	if not out_types.has(def_key):
		def_key = str(order[0])

	return {"types": out_types, "order": order, "default_type": def_key}


static func _validate_orders(raw: Dictionary, def_o: Dictionary, warnings: Array[String]) -> Dictionary:
	var skus_out: Array = []
	var skus_raw: Variant = raw.get("skus", [])
	if typeof(skus_raw) == TYPE_ARRAY:
		for item in skus_raw:
			if typeof(item) == TYPE_DICTIONARY and str(item.get("id", "")) != "":
				skus_out.append({
					"id": str(item["id"]),
					"label": str(item.get("label", str(item["id"]).to_upper())),
					"color": str(item.get("color", "#38bdf8")),
				})
	if skus_out.is_empty():
		warnings.append("Orders SKUs empty or invalid; using default SKUs.")
		skus_out = def_o["skus"].duplicate(true)

	return {
		"spawn_interval": _valid_float(raw, "spawn_interval", float(def_o["spawn_interval"]), 0.5, 120.0, warnings),
		"max_active": _valid_int(raw, "max_active", int(def_o["max_active"]), 1, 50, warnings),
		"initial_count": _valid_int(raw, "initial_count", int(def_o["initial_count"]), 0, 20, warnings),
		"base_reward": _valid_int(raw, "base_reward", int(def_o["base_reward"]), 1, 10000, warnings),
		"reward_variance": _valid_int(raw, "reward_variance", int(def_o["reward_variance"]), 0, 10000, warnings),
		"base_deadline": _valid_float(raw, "base_deadline", float(def_o["base_deadline"]), 5.0, 600.0, warnings),
		"deadline_variance": _valid_float(raw, "deadline_variance", float(def_o["deadline_variance"]), 0.0, 300.0, warnings),
		"skus": skus_out,
	}


static func _validate_point_list(raw_list: Variant, w: int, h: int, label: String, warnings: Array[String]) -> Array:
	var out: Array = []
	if typeof(raw_list) != TYPE_ARRAY:
		return out
	for pt in raw_list:
		if typeof(pt) == TYPE_ARRAY and pt.size() >= 2:
			var x := int(pt[0])
			var y := int(pt[1])
			if x >= 0 and x < w and y >= 0 and y < h:
				out.append([x, y])
			else:
				warnings.append("Map '%s' point [%d,%d] out of bounds (%dx%d); skipped." % [label, x, y, w, h])
	return out


static func _validate_map(raw: Dictionary, defaults: Dictionary, warnings: Array[String]) -> Dictionary:
	var g_def: Dictionary = defaults["grid"]
	var g_raw: Dictionary = raw.get("grid", {}) if typeof(raw.get("grid")) == TYPE_DICTIONARY else {}
	var w := _valid_int(g_raw, "width", int(g_def["width"]), 6, 80, warnings)
	var h := _valid_int(g_raw, "height", int(g_def["height"]), 6, 80, warnings)
	var cs := _valid_float(g_raw, "cell_size", float(g_def["cell_size"]), 24.0, 128.0, warnings)

	var l_def: Dictionary = defaults["initial_layout"]
	var l_raw: Dictionary = raw.get("initial_layout", {}) if typeof(raw.get("initial_layout")) == TYPE_DICTIONARY else {}
	var inbounds := _validate_point_list(l_raw.get("inbound", []), w, h, "inbound", warnings)
	var outbounds := _validate_point_list(l_raw.get("outbound", []), w, h, "outbound", warnings)
	if inbounds.is_empty():
		warnings.append("Map missing valid inbound docks; using defaults.")
		inbounds = [[0, clampi(h / 3, 0, h - 1)]]
	if outbounds.is_empty():
		warnings.append("Map missing valid outbound docks; using defaults.")
		outbounds = [[w - 1, clampi(h / 3, 0, h - 1)]]

	var shelves := _validate_point_list(l_raw.get("shelves", l_def["shelves"]), w, h, "shelves", warnings)
	var picks := _validate_point_list(l_raw.get("pick_stations", l_def["pick_stations"]), w, h, "pick_stations", warnings)
	var chargers := _validate_point_list(l_raw.get("chargers", l_def["chargers"]), w, h, "chargers", warnings)
	var conveyors := _validate_conveyor_list(l_raw.get("conveyors", l_def.get("conveyors", [])), w, h, warnings)
	var sorters := _validate_sorter_list(l_raw.get("sorters", l_def.get("sorters", [])), w, h, warnings)
	var agvs := _validate_starter_agv_list(l_raw.get("starter_agvs", []), w, h, warnings)
	if agvs.is_empty():
		warnings.append("Map missing valid starter_agvs; spawning 1 near inbound.")
		agvs = [[clampi(1, 0, w - 1), int(inbounds[0][1]), "standard"]]

	return {
		"id": str(raw.get("id", "starter_warehouse")),
		"name": str(raw.get("name", "Starter Fulfillment Hub")),
		"grid": {"width": w, "height": h, "cell_size": cs},
		"initial_layout": {
			"inbound": inbounds,
			"outbound": outbounds,
			"shelves": shelves,
			"pick_stations": picks,
			"chargers": chargers,
			"conveyors": conveyors,
			"sorters": sorters,
			"starter_agvs": agvs,
		},
	}


static func _validate_conveyor_list(raw_list: Variant, w: int, h: int, warnings: Array[String]) -> Array:
	var out: Array = []
	if typeof(raw_list) != TYPE_ARRAY:
		return out
	for pt in raw_list:
		if typeof(pt) == TYPE_ARRAY and pt.size() >= 2:
			var x := int(pt[0])
			var y := int(pt[1])
			var d := (int(pt[2]) if pt.size() >= 3 else 0) & 3
			if x >= 0 and x < w and y >= 0 and y < h:
				out.append([x, y, d])
			else:
				warnings.append("Map 'conveyors' point [%d,%d] out of bounds; skipped." % [x, y])
	return out


static func _validate_sorter_list(raw_list: Variant, w: int, h: int, warnings: Array[String]) -> Array:
	var out: Array = []
	if typeof(raw_list) != TYPE_ARRAY:
		return out
	for pt in raw_list:
		if typeof(pt) == TYPE_ARRAY and pt.size() >= 2:
			var x := int(pt[0])
			var y := int(pt[1])
			var d := (int(pt[2]) if pt.size() >= 3 else 0) & 3
			var mode := str(pt[3]) if pt.size() >= 4 else "auto"
			if x >= 0 and x < w and y >= 0 and y < h:
				out.append([x, y, d, mode])
			else:
				warnings.append("Map 'sorters' point [%d,%d] out of bounds; skipped." % [x, y])
	return out


static func _validate_maps_registry(raw_maps: Variant, def_maps: Array, _warnings: Array[String]) -> Array:
	var out: Array = []
	if typeof(raw_maps) == TYPE_ARRAY:
		for item in raw_maps:
			if typeof(item) == TYPE_DICTIONARY and str(item.get("id", "")) != "" and str(item.get("path", "")) != "":
				out.append({
					"id": str(item["id"]),
					"name": str(item.get("name", str(item["id"]))),
					"path": str(item["path"]),
					"desc": str(item.get("desc", "")),
				})
	if out.is_empty():
		return def_maps.duplicate(true)
	return out


static func _validate_starter_agv_list(raw_list: Variant, w: int, h: int, warnings: Array[String]) -> Array:
	var out: Array = []
	if typeof(raw_list) != TYPE_ARRAY:
		return out
	for pt in raw_list:
		if typeof(pt) == TYPE_ARRAY and pt.size() >= 2:
			var x := int(pt[0])
			var y := int(pt[1])
			var t := str(pt[2]) if pt.size() >= 3 else "standard"
			if x >= 0 and x < w and y >= 0 and y < h:
				out.append([x, y, t])
			else:
				warnings.append("Map 'starter_agvs' point [%d,%d] out of bounds; skipped." % [x, y])
	return out


static func build_default_config() -> Dictionary:
	return {
		"version": "0.5.0",
		"maps": [
			{"id": "starter_warehouse", "name": "小型创业仓", "path": "res://data/maps/starter_warehouse.json", "desc": "20×12 紧凑布局 · 双进双出"},
			{"id": "dual_lane_hub", "name": "双通道中转仓", "path": "res://data/maps/dual_lane_hub.json", "desc": "22×14 双主干通道 · 三进三出"},
			{"id": "regional_center", "name": "大型区域分拨中心", "path": "res://data/maps/regional_center.json", "desc": "26×16 四区大仓 · 四进四出"},
		],
		"grid": {"width": 20, "height": 12, "cell_size": 52},
		"economy": {
			"starting_gold": 320,
			"max_timeouts": 5,
			"timeout_penalty": 25,
			"shelf_bonus": 12,
			"pick_station_bonus": 8,
			"demolish_refund_ratio": 0.5,
			"bankruptcy_line": 0,
			"upkeep_interval_sec": 30.0,
			"facility_upkeep_base": 10,
			"agv_upkeep_per_unit": 6,
			"building_upkeep_per_unit": 1,
		},
		"scheduler": {
			"distance_weight": 1.0,
			"urgency_weight": 22.0,
			"urgent_threshold_sec": 12.0,
			"urgent_bonus": 16.0,
			"packed_priority_bonus": 18.0,
			"restock_base_priority": 6.0,
			"yield_repath_sec": 0.45,
			"yield_max_wait_sec": 1.4,
			"congestion_cell_penalty": 8.0,
		},
		"orders": {
			"spawn_interval": 4.2,
			"max_active": 6,
			"initial_count": 3,
			"base_reward": 35,
			"reward_variance": 15,
			"base_deadline": 26.0,
			"deadline_variance": 8.0,
			"skus": [
				{"id": "elec", "label": "ELEC", "color": "#38bdf8"},
				{"id": "pack", "label": "PACK", "color": "#f59e0b"},
				{"id": "part", "label": "PART", "color": "#34d399"},
			],
		},
		"buildings": {
			"shelf": {"tile_id": 1, "name": "存储货架", "cost": 40, "walkable": false, "demolishable": true, "capacity": 4, "color": "#334e68"},
			"pick_station": {"tile_id": 2, "name": "拣货打包站", "cost": 80, "walkable": true, "demolishable": true, "capacity": 3, "pack_duration": 2.2, "color": "#7c3aed"},
			"charger": {"tile_id": 3, "name": "充电桩", "cost": 60, "walkable": true, "demolishable": true, "capacity": 1, "charge_rate_per_sec": 22.0, "color": "#059669"},
			"inbound": {"tile_id": 4, "name": "入库码头", "cost": 0, "walkable": true, "demolishable": false, "capacity": 4, "replenish_interval": 2.8, "service_duration": 0.55, "color": "#0284c7"},
			"outbound": {"tile_id": 5, "name": "出库码头", "cost": 0, "walkable": true, "demolishable": false, "capacity": 1, "service_duration": 0.70, "color": "#d97706"},
			"conveyor": {"tile_id": 6, "name": "定向传送带", "cost": 15, "walkable": true, "demolishable": true, "capacity": 2, "belt_speed_cells_per_sec": 1.85, "color": "#0ea5e9"},
			"sorter": {"tile_id": 7, "name": "自动分拣口", "cost": 55, "walkable": true, "demolishable": true, "capacity": 2, "belt_speed_cells_per_sec": 2.20, "color": "#a855f7"},
		},
		"agv": {
			"id": "standard",
			"name": "标准搬运 AGV",
			"short_name": "标准车",
			"cost": 100,
			"speed_cells_per_sec": 3.4,
			"carry_capacity": 1,
			"pickup_duration": 0.45,
			"dropoff_duration": 0.35,
			"max_count": 24,
			"battery_max": 100.0,
			"drain_move_per_sec": 2.2,
			"drain_carry_per_sec": 3.6,
			"drain_idle_per_sec": 0.15,
			"low_battery_threshold": 28.0,
			"resume_battery_threshold": 95.0,
			"depleted_speed_multiplier": 0.38,
			"upkeep_cost": 6,
			"sprite_key": "standard",
			"scale": 0.88,
			"badge_color": "#f97316",
			"desc": "均衡型搬运车：速度3.4 / 载重1格 / 标准能耗",
		},
		"agv_types": {
			"standard": {
				"id": "standard", "name": "标准搬运 AGV", "short_name": "标准车", "cost": 100,
				"speed_cells_per_sec": 3.4, "carry_capacity": 1, "pickup_duration": 0.45, "dropoff_duration": 0.35,
				"battery_max": 100.0, "drain_move_per_sec": 2.2, "drain_carry_per_sec": 3.6, "drain_idle_per_sec": 0.15,
				"low_battery_threshold": 28.0, "resume_battery_threshold": 95.0, "depleted_speed_multiplier": 0.38,
				"upkeep_cost": 6, "sprite_key": "standard", "scale": 0.88, "badge_color": "#f97316",
				"desc": "均衡型搬运车：速度3.4 / 载重1格 / 标准能耗",
			},
			"fast": {
				"id": "fast", "name": "高速轻量 AGV", "short_name": "高速车", "cost": 135,
				"speed_cells_per_sec": 5.2, "carry_capacity": 1, "pickup_duration": 0.30, "dropoff_duration": 0.25,
				"battery_max": 75.0, "drain_move_per_sec": 3.1, "drain_carry_per_sec": 4.8, "drain_idle_per_sec": 0.12,
				"low_battery_threshold": 24.0, "resume_battery_threshold": 92.0, "depleted_speed_multiplier": 0.42,
				"upkeep_cost": 8, "sprite_key": "fast", "scale": 0.78, "badge_color": "#38bdf8",
				"desc": "急单先锋：速度5.2 / 载重1格 / 轻电快耗",
			},
			"heavy": {
				"id": "heavy", "name": "重载多格托盘车", "short_name": "重载车", "cost": 180,
				"speed_cells_per_sec": 2.3, "carry_capacity": 3, "pickup_duration": 0.55, "dropoff_duration": 0.45,
				"battery_max": 160.0, "drain_move_per_sec": 2.6, "drain_carry_per_sec": 4.4, "drain_idle_per_sec": 0.20,
				"low_battery_threshold": 36.0, "resume_battery_threshold": 95.0, "depleted_speed_multiplier": 0.35,
				"upkeep_cost": 10, "sprite_key": "heavy", "scale": 0.98, "badge_color": "#22c55e",
				"desc": "大宗多载：速度2.3 / 载重3格 / 高容电池",
			},
		},
		"initial_layout": {
			"inbound": [[0, 3], [0, 8]],
			"outbound": [[19, 3], [19, 8]],
			"shelves": [[6, 5], [7, 5]],
			"pick_stations": [[10, 5]],
			"chargers": [[2, 1]],
			"conveyors": [],
			"sorters": [],
			"starter_agvs": [[1, 3, "standard"], [1, 8, "fast"]],
		},
	}
