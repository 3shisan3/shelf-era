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

	# 4b. Upgrades config (M2-4: external file or inline)
	var upg_file_data: Dictionary = {}
	if files_cfg.has("upgrades"):
		var u_path := str(files_cfg["upgrades"])
		var u_res := _read_json_dict(u_path)
		if bool(u_res["ok"]):
			upg_file_data = u_res["data"]
		else:
			used_fallback = true
			warnings.append("Upgrades fallback (%s): %s" % [u_path, str(u_res["error"])])
	elif typeof(root_cfg.get("upgrades")) == TYPE_DICTIONARY:
		upg_file_data = {"upgrades": root_cfg["upgrades"], "upgrade_order": root_cfg.get("upgrade_order", [])}
	else:
		used_fallback = true
		warnings.append("Upgrades section missing; using defaults.")
	var upgrades_res := _validate_upgrades(upg_file_data, defaults["upgrades"], defaults["upgrade_order"], warnings)

	# 4c. Peak / Random Events config (M2-6: external file or inline)
	var ev_raw: Dictionary = {}
	if files_cfg.has("events"):
		var e_path := str(files_cfg["events"])
		var e_res := _read_json_dict(e_path)
		if bool(e_res["ok"]) and typeof(e_res["data"].get("events")) == TYPE_DICTIONARY:
			ev_raw = e_res["data"]["events"]
		else:
			used_fallback = true
			warnings.append("Events fallback (%s): %s" % [e_path, str(e_res["error"])])
	elif typeof(root_cfg.get("events")) == TYPE_DICTIONARY:
		ev_raw = root_cfg["events"]
	else:
		used_fallback = true
		warnings.append("Events section missing; using defaults.")
	var events_cfg := _validate_events(ev_raw, defaults["events"], warnings)

	# 4d. Tech tree (M3-1: external file or inline)
	var tech_raw: Dictionary = {}
	if files_cfg.has("tech"):
		var t_path := str(files_cfg["tech"])
		var t_res := _read_json_dict(t_path)
		if bool(t_res["ok"]):
			tech_raw = t_res["data"]
		else:
			used_fallback = true
			warnings.append("Tech fallback (%s): %s" % [t_path, str(t_res["error"])])
	elif typeof(root_cfg.get("tech")) == TYPE_DICTIONARY:
		tech_raw = root_cfg["tech"]
	var tech_cfg := _validate_tech(tech_raw, warnings)

	# 4e. Achievements (M3-2: external file or inline)
	var ach_raw: Dictionary = {}
	if files_cfg.has("achievements"):
		var ac_path := str(files_cfg["achievements"])
		var ac_res := _read_json_dict(ac_path)
		if bool(ac_res["ok"]):
			ach_raw = ac_res["data"]
		else:
			used_fallback = true
			warnings.append("Achievements fallback (%s): %s" % [ac_path, str(ac_res["error"])])
	elif typeof(root_cfg.get("achievements")) == TYPE_DICTIONARY:
		ach_raw = root_cfg["achievements"]
	var ach_cfg := _validate_achievements(ach_raw, warnings)

	# 4f. Difficulty curve & game modes (M3-3: external file or inline)
	var diff_raw: Dictionary = {}
	if files_cfg.has("difficulty"):
		var df_path := str(files_cfg["difficulty"])
		var df_res := _read_json_dict(df_path)
		if bool(df_res["ok"]):
			diff_raw = df_res["data"]
		else:
			used_fallback = true
			warnings.append("Difficulty fallback (%s): %s" % [df_path, str(df_res["error"])])
	elif typeof(root_cfg.get("difficulty")) == TYPE_DICTIONARY:
		diff_raw = root_cfg["difficulty"]
	var diff_cfg := _validate_difficulty(diff_raw, warnings)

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
		"version": str(root_cfg.get("version", "0.6.0")),
		"map_id": str(validated_map["id"]),
		"map_name": str(validated_map["name"]),
		"maps": maps_list,
		"grid": validated_map["grid"],
		"expansion_zones": validated_map["expansion_zones"],
		"economy": econ,
		"scheduler": scheduler,
		"buildings": buildings,
		"agv": agv,
		"agv_types": agv_types,
		"agv_type_order": agv_type_order,
		"agv_default_type": agv_default_type,
		"agv_max_count": agv_max_count,
		"orders": orders,
		"upgrades": upgrades_res["upgrades"],
		"upgrade_order": upgrades_res["order"],
		"events": events_cfg,
		"tech": tech_cfg,
		"achievements": ach_cfg,
		"difficulty": diff_cfg,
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
		"role": str(raw.get("role", def_a.get("role", "general"))),
		"express_speed_mult": _valid_float(raw, "express_speed_mult", float(def_a.get("express_speed_mult", 1.0)), 1.0, 2.5, warnings),
		"express_utility_bonus": _valid_float(raw, "express_utility_bonus", float(def_a.get("express_utility_bonus", 0.0)), 0.0, 200.0, warnings),
		"pack_assist_mult": _valid_float(raw, "pack_assist_mult", float(def_a.get("pack_assist_mult", 1.0)), 1.0, 3.0, warnings),
		"restock_utility_bonus": _valid_float(raw, "restock_utility_bonus", float(def_a.get("restock_utility_bonus", 0.0)), 0.0, 200.0, warnings),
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

	# M2-5: Validate 4+ differentiated order types
	var def_types: Dictionary = def_o.get("types", {})
	var raw_types: Dictionary = raw.get("types", {}) if typeof(raw.get("types")) == TYPE_DICTIONARY else {}
	var types_out: Dictionary = {}
	var type_order: Array = []
	var raw_order: Variant = raw.get("type_order", [])
	var keys_to_load: Array[String] = []
	if raw_types.is_empty():
		for tk in def_o.get("type_order", ["normal", "express", "bulk", "fragile"]):
			var ks := str(tk)
			if def_types.has(ks):
				types_out[ks] = def_types[ks].duplicate(true)
				type_order.append(ks)
	else:
		if typeof(raw_order) == TYPE_ARRAY:
			for k in raw_order:
				var ks := str(k)
				if raw_types.has(ks) and not keys_to_load.has(ks):
					keys_to_load.append(ks)
		for k in raw_types.keys():
			var ks := str(k)
			if not keys_to_load.has(ks):
				keys_to_load.append(ks)
		var std_def: Dictionary = def_types.get("normal", {})
		for tk in keys_to_load:
			var src_t: Variant = raw_types[tk]
			if typeof(src_t) != TYPE_DICTIONARY:
				continue
			var dt: Dictionary = def_types.get(tk, std_def)
			types_out[tk] = {
				"id": tk,
				"name": str(src_t.get("name", dt.get("name", tk))),
				"badge": str(src_t.get("badge", dt.get("badge", tk))),
				"color": str(src_t.get("color", dt.get("color", "#38bdf8"))),
				"weight": _valid_int(src_t, "weight", int(dt.get("weight", 20)), 1, 1000, warnings),
				"quantity": _valid_int(src_t, "quantity", int(dt.get("quantity", 1)), 1, 10, warnings),
				"deadline_mult": _valid_float(src_t, "deadline_mult", float(dt.get("deadline_mult", 1.0)), 0.25, 4.0, warnings),
				"reward_mult": _valid_float(src_t, "reward_mult", float(dt.get("reward_mult", 1.0)), 0.3, 10.0, warnings),
				"penalty_mult": _valid_float(src_t, "penalty_mult", float(dt.get("penalty_mult", 1.0)), 0.2, 10.0, warnings),
				"pack_time_mult": _valid_float(src_t, "pack_time_mult", float(dt.get("pack_time_mult", 1.0)), 0.3, 4.0, warnings),
				"agv_speed_mult": _valid_float(src_t, "agv_speed_mult", float(dt.get("agv_speed_mult", 1.0)), 0.4, 2.0, warnings),
				"early_bonus_ratio": _valid_float(src_t, "early_bonus_ratio", float(dt.get("early_bonus_ratio", 0.0)), 0.0, 2.0, warnings),
				"early_threshold_ratio": _valid_float(src_t, "early_threshold_ratio", float(dt.get("early_threshold_ratio", 0.35)), 0.05, 0.9, warnings),
				"priority_bonus": _valid_float(src_t, "priority_bonus", float(dt.get("priority_bonus", 0.0)), 0.0, 100.0, warnings),
				"icon": str(src_t.get("icon", dt.get("icon", "ico_list"))),
				"reverse": bool(src_t.get("reverse", dt.get("reverse", false))),
				"desc": str(src_t.get("desc", dt.get("desc", ""))),
			}
			type_order.append(tk)

	var init_types: Array = []
	var raw_init: Variant = raw.get("initial_types", def_o.get("initial_types", ["normal", "express", "fragile"]))
	if typeof(raw_init) == TYPE_ARRAY:
		for t in raw_init:
			var ts := str(t)
			if types_out.has(ts):
				init_types.append(ts)

	return {
		"spawn_interval": _valid_float(raw, "spawn_interval", float(def_o["spawn_interval"]), 0.5, 120.0, warnings),
		"max_active": _valid_int(raw, "max_active", int(def_o["max_active"]), 1, 50, warnings),
		"initial_count": _valid_int(raw, "initial_count", int(def_o["initial_count"]), 0, 20, warnings),
		"base_reward": _valid_int(raw, "base_reward", int(def_o["base_reward"]), 1, 10000, warnings),
		"reward_variance": _valid_int(raw, "reward_variance", int(def_o["reward_variance"]), 0, 10000, warnings),
		"base_deadline": _valid_float(raw, "base_deadline", float(def_o["base_deadline"]), 5.0, 600.0, warnings),
		"deadline_variance": _valid_float(raw, "deadline_variance", float(def_o["deadline_variance"]), 0.0, 300.0, warnings),
		"type_order": type_order,
		"initial_types": init_types,
		"types": types_out,
		"skus": skus_out,
	}


static func _validate_upgrades(file_data: Dictionary, def_upgrades: Dictionary, def_order: Array, warnings: Array[String]) -> Dictionary:
	var raw_upgs: Dictionary = file_data.get("upgrades", {}) if typeof(file_data.get("upgrades")) == TYPE_DICTIONARY else {}
	var out_upgs: Dictionary = {}
	var out_order: Array = []
	var raw_order: Variant = file_data.get("upgrade_order", def_order)
	var keys_to_load: Array[String] = []
	if raw_upgs.is_empty():
		for uk in def_order:
			var ks := str(uk)
			if def_upgrades.has(ks):
				out_upgs[ks] = def_upgrades[ks].duplicate(true)
				out_order.append(ks)
		return {"upgrades": out_upgs, "order": out_order}

	if typeof(raw_order) == TYPE_ARRAY:
		for k in raw_order:
			var ks := str(k)
			if raw_upgs.has(ks) and not keys_to_load.has(ks):
				keys_to_load.append(ks)
	for k in raw_upgs.keys():
		var ks := str(k)
		if not keys_to_load.has(ks):
			keys_to_load.append(ks)

	for uk in keys_to_load:
		var src: Variant = raw_upgs[uk]
		if typeof(src) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = def_upgrades.get(uk, {})
		var max_lv := _valid_int(src, "max_level", int(d.get("max_level", 3)), 1, 10, warnings)
		var costs_arr: Array[int] = []
		var raw_costs: Variant = src.get("costs", d.get("costs", [120, 240, 360]))
		if typeof(raw_costs) == TYPE_ARRAY:
			for c in raw_costs:
				costs_arr.append(maxi(10, int(c)))
		while costs_arr.size() < max_lv:
			var last_c := costs_arr[costs_arr.size() - 1] if costs_arr.size() > 0 else 120
			costs_arr.append(int(round(float(last_c) * 1.6)))
		out_upgs[uk] = {
			"id": uk,
			"name": str(src.get("name", d.get("name", uk))),
			"short_name": str(src.get("short_name", d.get("short_name", uk))),
			"icon": str(src.get("icon", d.get("icon", "ico_upgrade"))),
			"max_level": max_lv,
			"costs": costs_arr,
			"bonus_slots_per_level": _valid_int(src, "bonus_slots_per_level", int(d.get("bonus_slots_per_level", 0)), 0, 16, warnings),
			"speed_bonus_per_level": _valid_float(src, "speed_bonus_per_level", float(d.get("speed_bonus_per_level", 0.0)), 0.0, 2.0, warnings),
			"extra_slots_from_level": _valid_int(src, "extra_slots_from_level", int(d.get("extra_slots_from_level", 99)), 1, 99, warnings),
			"battery_bonus_per_level": _valid_float(src, "battery_bonus_per_level", float(d.get("battery_bonus_per_level", 0.0)), 0.0, 2.0, warnings),
			"charge_rate_bonus_per_level": _valid_float(src, "charge_rate_bonus_per_level", float(d.get("charge_rate_bonus_per_level", 0.0)), 0.0, 2.0, warnings),
			"desc": str(src.get("desc", d.get("desc", ""))),
		}
		out_order.append(uk)

	if out_upgs.is_empty():
		return {"upgrades": def_upgrades.duplicate(true), "order": def_order.duplicate(true)}
	return {"upgrades": out_upgs, "order": out_order}


static func _validate_events(raw: Dictionary, def_e: Dictionary, warnings: Array[String]) -> Dictionary:
	var def_types: Dictionary = def_e.get("types", {})
	var raw_types: Dictionary = raw.get("types", {}) if typeof(raw.get("types")) == TYPE_DICTIONARY else {}
	var types_out: Dictionary = {}
	var cycle_order: Array = []

	if raw_types.is_empty():
		types_out = def_types.duplicate(true)
		cycle_order = def_e.get("cycle_order", ["promo_surge", "maintenance_zone", "rush_sprint"]).duplicate(true)
	else:
		for ek in raw_types.keys():
			var ks := str(ek)
			var src: Variant = raw_types[ek]
			if typeof(src) != TYPE_DICTIONARY:
				continue
			var dt: Dictionary = def_types.get(ks, {})
			types_out[ks] = {
				"id": ks,
				"name": str(src.get("name", dt.get("name", ks))),
				"short_name": str(src.get("short_name", dt.get("short_name", ks))),
				"color": str(src.get("color", dt.get("color", "#f97316"))),
				"icon": str(src.get("icon", dt.get("icon", "ico_rush"))),
				"duration_sec": _valid_float(src, "duration_sec", float(dt.get("duration_sec", 24.0)), 5.0, 180.0, warnings),
				"spawn_interval_mult": _valid_float(src, "spawn_interval_mult", float(dt.get("spawn_interval_mult", 1.0)), 0.2, 3.0, warnings),
				"extra_max_active": _valid_int(src, "extra_max_active", int(dt.get("extra_max_active", 0)), 0, 12, warnings),
				"reward_bonus_ratio": _valid_float(src, "reward_bonus_ratio", float(dt.get("reward_bonus_ratio", 0.0)), 0.0, 2.0, warnings),
				"immediate_express_count": _valid_int(src, "immediate_express_count", int(dt.get("immediate_express_count", 0)), 0, 6, warnings),
				"express_weight_mult": _valid_float(src, "express_weight_mult", float(dt.get("express_weight_mult", 1.0)), 0.1, 10.0, warnings),
				"fragile_weight_mult": _valid_float(src, "fragile_weight_mult", float(dt.get("fragile_weight_mult", 1.0)), 0.1, 10.0, warnings),
				"zone_width": _valid_int(src, "zone_width", int(dt.get("zone_width", 2)), 1, 6, warnings),
				"zone_height": _valid_int(src, "zone_height", int(dt.get("zone_height", 2)), 1, 6, warnings),
				"require_zero_timeouts": bool(src.get("require_zero_timeouts", dt.get("require_zero_timeouts", false))),
				"target_orders": _valid_int(src, "target_orders", int(dt.get("target_orders", 3)), 1, 30, warnings),
				"completion_bonus_gold": _valid_int(src, "completion_bonus_gold", int(dt.get("completion_bonus_gold", 150)), 0, 10000, warnings),
				"preview_desc": str(src.get("preview_desc", dt.get("preview_desc", ""))),
				"active_desc": str(src.get("active_desc", dt.get("active_desc", ""))),
			}
		var raw_cycle: Variant = raw.get("cycle_order", [])
		if typeof(raw_cycle) == TYPE_ARRAY:
			for c in raw_cycle:
				var cs := str(c)
				if types_out.has(cs) and not cycle_order.has(cs):
					cycle_order.append(cs)
		for ks in types_out.keys():
			if not cycle_order.has(str(ks)):
				cycle_order.append(str(ks))

	return {
		"initial_delay_sec": _valid_float(raw, "initial_delay_sec", float(def_e.get("initial_delay_sec", 10.0)), 1.0, 300.0, warnings),
		"interval_sec": _valid_float(raw, "interval_sec", float(def_e.get("interval_sec", 38.0)), 5.0, 300.0, warnings),
		"preview_duration_sec": _valid_float(raw, "preview_duration_sec", float(def_e.get("preview_duration_sec", 7.0)), 1.0, 60.0, warnings),
		"cycle_order": cycle_order,
		"types": types_out,
	}


static func _validate_tech(raw: Dictionary, warnings: Array[String]) -> Dictionary:
	var branches_out: Array = []
	var branch_ids: Dictionary = {}
	var raw_branches: Variant = raw.get("branches", [])
	if typeof(raw_branches) == TYPE_ARRAY:
		for b in raw_branches:
			if typeof(b) != TYPE_DICTIONARY:
				continue
			var bid := str(b.get("id", ""))
			if bid == "" or branch_ids.has(bid):
				if bid != "":
					warnings.append("Duplicate/invalid tech branch '%s'" % bid)
				continue
			branch_ids[bid] = true
			branches_out.append({
				"id": bid,
				"name": str(b.get("name", bid)),
				"color": str(b.get("color", "#38bdf8")),
				"icon": str(b.get("icon", "ico_upgrade")),
				"desc": str(b.get("desc", "")),
			})

	var techs_out: Array = []
	var seen: Dictionary = {}
	var raw_techs: Variant = raw.get("techs", [])
	if typeof(raw_techs) == TYPE_ARRAY:
		for t in raw_techs:
			if typeof(t) != TYPE_DICTIONARY:
				continue
			var tid := str(t.get("id", ""))
			if tid == "" or seen.has(tid):
				if tid != "":
					warnings.append("Duplicate/invalid tech '%s'" % tid)
				continue
			var bid := str(t.get("branch", ""))
			if not branch_ids.has(bid):
				warnings.append("Tech '%s' has unknown branch '%s'" % [tid, bid])
				continue
			var effects_raw: Dictionary = t.get("effects", {}) if typeof(t.get("effects")) == TYPE_DICTIONARY else {}
			var effects: Dictionary = {}
			for ek in effects_raw.keys():
				var ev: Variant = effects_raw[ek]
				if typeof(ev) == TYPE_INT or typeof(ev) == TYPE_FLOAT:
					effects[str(ek)] = float(ev)
			techs_out.append({
				"id": tid,
				"branch": bid,
				"name": str(t.get("name", tid)),
				"desc": str(t.get("desc", "")),
				"cost": _valid_int(t, "cost", 150, 0, 100000, warnings),
				"requires": str(t.get("requires", "")),
				"effects": effects,
			})
			seen[tid] = true

	# Drop dangling prerequisites so a bad table can never soft-lock the branch
	for t in techs_out:
		var req := str(t.get("requires", ""))
		if req != "" and not seen.has(req):
			warnings.append("Tech '%s' prerequisite '%s' missing; cleared" % [str(t.get("id", "")), req])
			t["requires"] = ""

	return {"branches": branches_out, "techs": techs_out}


static func _validate_achievements(raw: Dictionary, warnings: Array[String]) -> Dictionary:
	var cats_out: Array = []
	var cat_ids: Dictionary = {}
	var raw_cats: Variant = raw.get("categories", [])
	if typeof(raw_cats) == TYPE_ARRAY:
		for c in raw_cats:
			if typeof(c) != TYPE_DICTIONARY:
				continue
			var cid := str(c.get("id", ""))
			if cid == "" or cat_ids.has(cid):
				continue
			cat_ids[cid] = true
			cats_out.append({
				"id": cid,
				"name": str(c.get("name", cid)),
				"color": str(c.get("color", "#38bdf8")),
				"icon": str(c.get("icon", "ico_star")),
				"desc": str(c.get("desc", "")),
			})
	if cats_out.is_empty():
		cats_out.append({"id": "general", "name": "成就", "color": "#fbbf24", "icon": "ico_star", "desc": ""})
		cat_ids["general"] = true

	var items_out: Array = []
	var seen: Dictionary = {}
	var raw_items: Variant = raw.get("achievements", [])
	if typeof(raw_items) == TYPE_ARRAY:
		for a in raw_items:
			if typeof(a) != TYPE_DICTIONARY:
				continue
			var aid := str(a.get("id", ""))
			if aid == "" or seen.has(aid):
				if aid != "":
					warnings.append("Duplicate/invalid achievement '%s'" % aid)
				continue
			var cid := str(a.get("category", "general"))
			if not cat_ids.has(cid):
				warnings.append("Achievement '%s' has unknown category '%s'; moved to general" % [aid, cid])
				cid = "general"
			var stat := str(a.get("stat", ""))
			if stat == "":
				warnings.append("Achievement '%s' missing stat; skipped" % aid)
				continue
			items_out.append({
				"id": aid,
				"category": cid,
				"name": str(a.get("name", aid)),
				"desc": str(a.get("desc", "")),
				"stat": stat,
				"target": _valid_int(a, "target", 1, 1, 1000000, warnings),
				"unit": str(a.get("unit", "")),
				"icon": str(a.get("icon", "ico_star")),
			})
			seen[aid] = true

	return {"categories": cats_out, "items": items_out}


static func _validate_difficulty(raw: Dictionary, warnings: Array[String]) -> Dictionary:
	var out := {
		"day_length_sec": _valid_float(raw, "day_length_sec", 60.0, 15.0, 600.0, warnings),
		"max_day": _valid_int(raw, "max_day", 12, 2, 99, warnings),
		"spawn_decay_per_day": _valid_float(raw, "spawn_decay_per_day", 0.90, 0.60, 1.0, warnings),
		"max_active_growth_per_day": _valid_float(raw, "max_active_growth_per_day", 0.8, 0.0, 8.0, warnings),
		"max_active_cap": _valid_int(raw, "max_active_cap", 14, 2, 64, warnings),
		"complexity_growth_per_day": _valid_float(raw, "complexity_growth_per_day", 0.16, 0.0, 2.0, warnings),
		"modes": [],
	}
	var modes_out: Array = []
	var seen: Dictionary = {}
	var raw_modes: Variant = raw.get("modes", [])
	if typeof(raw_modes) == TYPE_ARRAY:
		for m in raw_modes:
			if typeof(m) != TYPE_DICTIONARY:
				continue
			var mid := str(m.get("id", ""))
			if mid == "" or seen.has(mid):
				if mid != "":
					warnings.append("Duplicate/invalid game mode '%s'" % mid)
				continue
			seen[mid] = true
			modes_out.append({
				"id": mid,
				"name": str(m.get("name", mid)),
				"short_name": str(m.get("short_name", m.get("name", mid))),
				"color": str(m.get("color", "#38bdf8")),
				"desc": str(m.get("desc", "")),
				"time_limit_sec": _valid_float(m, "time_limit_sec", 0.0, 0.0, 7200.0, warnings),
				"max_timeouts": _valid_int(m, "max_timeouts", 5, 1, 9999, warnings),
				"starting_gold": _valid_int(m, "starting_gold", 320, 0, 1000000, warnings),
				"spawn_mult": _valid_float(m, "spawn_mult", 1.0, 0.3, 3.0, warnings),
				"reward_mult": _valid_float(m, "reward_mult", 1.0, 0.5, 5.0, warnings),
				"difficulty_growth": _valid_float(m, "difficulty_growth", 1.0, 0.0, 3.0, warnings),
			})
	if modes_out.is_empty():
		warnings.append("Difficulty table has no valid modes; using built-in standard mode")
		modes_out.append({
			"id": "standard", "name": "标准经营", "short_name": "标准", "color": "#38bdf8",
			"desc": "经典经营模式", "time_limit_sec": 0.0, "max_timeouts": 5, "starting_gold": 320,
			"spawn_mult": 1.0, "reward_mult": 1.0, "difficulty_growth": 1.0,
		})
	out["modes"] = modes_out
	return out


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
	var obstacles := _validate_point_list(l_raw.get("obstacles", l_def.get("obstacles", [])), w, h, "obstacles", warnings)
	var agvs := _validate_starter_agv_list(l_raw.get("starter_agvs", []), w, h, warnings)
	if agvs.is_empty():
		warnings.append("Map missing valid starter_agvs; spawning 1 near inbound.")
		agvs = [[clampi(1, 0, w - 1), int(inbounds[0][1]), "standard"]]

	var zones := _validate_expansion_zones(raw.get("expansion_zones", []), w, h, warnings)

	return {
		"id": str(raw.get("id", "starter_warehouse")),
		"name": str(raw.get("name", "Starter Fulfillment Hub")),
		"grid": {"width": w, "height": h, "cell_size": cs},
		"expansion_zones": zones,
		"initial_layout": {
			"inbound": inbounds,
			"outbound": outbounds,
			"shelves": shelves,
			"pick_stations": picks,
			"chargers": chargers,
			"conveyors": conveyors,
			"sorters": sorters,
			"obstacles": obstacles,
			"starter_agvs": agvs,
		},
	}


static func _validate_expansion_zones(raw_zones: Variant, w: int, h: int, warnings: Array[String]) -> Array:
	var out: Array = []
	if typeof(raw_zones) != TYPE_ARRAY:
		return out
	for z in raw_zones:
		if typeof(z) != TYPE_DICTIONARY:
			continue
		var zid := str(z.get("id", ""))
		var r: Variant = z.get("rect", [])
		if zid == "" or typeof(r) != TYPE_ARRAY or r.size() < 4:
			continue
		var rx := int(r[0])
		var ry := int(r[1])
		var rw := int(r[2])
		var rh := int(r[3])
		if rx < 0 or ry < 0 or rw <= 0 or rh <= 0 or rx + rw > w or ry + rh > h:
			warnings.append("Expansion zone '%s' rect out of bounds (%dx%d); skipped." % [zid, w, h])
			continue
		out.append({
			"id": zid,
			"name": str(z.get("name", zid)),
			"cost": _valid_int(z, "cost", 180, 10, 100000, warnings),
			"rect": [rx, ry, rw, rh],
			"desc": str(z.get("desc", "")),
		})
	return out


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
			"type_order": ["normal", "express", "bulk", "fragile", "vip", "night", "return", "transfer"],
			"initial_types": ["normal", "express", "fragile"],
			"types": {
				"normal": {"id": "normal", "name": "普通件", "badge": "普通", "color": "#38bdf8", "icon": "ico_list", "weight": 40, "quantity": 1, "deadline_mult": 1.0, "reward_mult": 1.0, "penalty_mult": 1.0, "pack_time_mult": 1.0, "agv_speed_mult": 1.0, "early_bonus_ratio": 0.0, "early_threshold_ratio": 0.35, "priority_bonus": 0.0, "desc": "标准履约订单"},
				"express": {"id": "express", "name": "加急短时单", "badge": "加急", "color": "#f97316", "icon": "ico_rush", "weight": 20, "quantity": 1, "deadline_mult": 0.62, "reward_mult": 1.45, "penalty_mult": 1.5, "pack_time_mult": 0.85, "agv_speed_mult": 1.0, "early_bonus_ratio": 0.25, "early_threshold_ratio": 0.35, "priority_bonus": 18.0, "desc": "短时高优订单"},
				"bulk": {"id": "bulk", "name": "大宗批量单", "badge": "大宗", "color": "#22c55e", "icon": "ico_bulk", "weight": 14, "quantity": 3, "deadline_mult": 1.50, "reward_mult": 2.25, "penalty_mult": 1.4, "pack_time_mult": 0.90, "agv_speed_mult": 1.0, "early_bonus_ratio": 0.12, "early_threshold_ratio": 0.30, "priority_bonus": 8.0, "desc": "3件大宗批次"},
				"fragile": {"id": "fragile", "name": "易碎温控单", "badge": "温控", "color": "#c084fc", "icon": "ico_star", "weight": 12, "quantity": 1, "deadline_mult": 0.86, "reward_mult": 2.0, "penalty_mult": 2.0, "pack_time_mult": 1.35, "agv_speed_mult": 0.85, "early_bonus_ratio": 0.20, "early_threshold_ratio": 0.30, "priority_bonus": 12.0, "desc": "高价易碎/冷链件"},
				"vip": {"id": "vip", "name": "VIP 定制组合单", "badge": "尊享", "color": "#fbbf24", "icon": "ico_vip", "weight": 6, "quantity": 2, "deadline_mult": 1.10, "reward_mult": 3.0, "penalty_mult": 2.2, "pack_time_mult": 1.15, "agv_speed_mult": 1.0, "early_bonus_ratio": 0.18, "early_threshold_ratio": 0.30, "priority_bonus": 24.0, "desc": "VIP 双件定制组合"},
				"night": {"id": "night", "name": "夜间预约单", "badge": "夜间", "color": "#818cf8", "icon": "ico_night", "weight": 8, "quantity": 1, "deadline_mult": 1.95, "reward_mult": 1.55, "penalty_mult": 2.4, "pack_time_mult": 1.0, "agv_speed_mult": 1.0, "early_bonus_ratio": 0.0, "early_threshold_ratio": 0.35, "priority_bonus": 4.0, "desc": "夜间预约配送"},
				"return": {"id": "return", "name": "逆向退货入库单", "badge": "退货", "color": "#2dd4bf", "icon": "ico_return", "weight": 8, "quantity": 1, "deadline_mult": 1.45, "reward_mult": 1.75, "penalty_mult": 1.6, "pack_time_mult": 1.0, "agv_speed_mult": 1.0, "early_bonus_ratio": 0.10, "early_threshold_ratio": 0.30, "priority_bonus": 10.0, "reverse": true, "desc": "退货包裹重新上架"},
				"transfer": {"id": "transfer", "name": "跨仓紧急调拨单", "badge": "调拨", "color": "#f43f5e", "icon": "ico_transfer", "weight": 6, "quantity": 1, "deadline_mult": 0.48, "reward_mult": 2.6, "penalty_mult": 3.0, "pack_time_mult": 0.70, "agv_speed_mult": 1.15, "early_bonus_ratio": 0.30, "early_threshold_ratio": 0.40, "priority_bonus": 26.0, "desc": "跨仓紧急调拨"},
			},
			"skus": [
				{"id": "elec", "label": "电子", "color": "#38bdf8"},
				{"id": "pack", "label": "日用", "color": "#f59e0b"},
				{"id": "part", "label": "零件", "color": "#34d399"},
				{"id": "med", "label": "医药", "color": "#fb7185"},
			],
		},
		"upgrade_order": ["shelf_capacity", "pick_speed", "agv_speed", "agv_battery"],
		"upgrades": {
			"shelf_capacity": {"id": "shelf_capacity", "name": "货架扩容改造", "short_name": "货架扩容", "icon": "shelf_icon", "max_level": 3, "costs": [120, 220, 360], "bonus_slots_per_level": 2, "desc": "每级货架储位+2"},
			"pick_speed": {"id": "pick_speed", "name": "拣货站高速打包", "short_name": "拣货提速", "icon": "pick_icon", "max_level": 3, "costs": [140, 260, 420], "speed_bonus_per_level": 0.25, "extra_slots_from_level": 2, "desc": "每级打包提速+25%"},
			"agv_speed": {"id": "agv_speed", "name": "AGV 伺服驱动提速", "short_name": "AGV 提速", "icon": "agv_fast", "max_level": 3, "costs": [150, 280, 440], "speed_bonus_per_level": 0.15, "desc": "全车队移速每级+15%"},
			"agv_battery": {"id": "agv_battery", "name": "高密度电池与快充", "short_name": "电池扩容", "icon": "ico_power", "max_level": 3, "costs": [130, 240, 380], "battery_bonus_per_level": 0.25, "charge_rate_bonus_per_level": 0.20, "desc": "电池容量每级+25%，快充+20%"},
		},
		"events": {
			"initial_delay_sec": 10.0,
			"interval_sec": 38.0,
			"preview_duration_sec": 7.0,
			"cycle_order": ["promo_surge", "maintenance_zone", "rush_sprint"],
			"types": {
				"promo_surge": {"id": "promo_surge", "name": "大促爆单潮", "short_name": "大促爆单", "color": "#f97316", "icon": "ico_rush", "duration_sec": 26.0, "spawn_interval_mult": 0.48, "extra_max_active": 3, "reward_bonus_ratio": 0.30, "target_orders": 4, "completion_bonus_gold": 160, "preview_desc": "订单涌入提速2倍", "active_desc": "大促爆单潮进行中"},
				"maintenance_zone": {"id": "maintenance_zone", "name": "临时检修禁行区", "short_name": "检修禁行", "color": "#eab308", "icon": "ico_wrench", "duration_sec": 22.0, "zone_width": 2, "zone_height": 2, "require_zero_timeouts": true, "target_orders": 2, "completion_bonus_gold": 130, "preview_desc": "局部通道封闭检修", "active_desc": "检修禁行区已封闭"},
				"rush_sprint": {"id": "rush_sprint", "name": "急单冲刺挑战", "short_name": "急单冲刺", "color": "#ec4899", "icon": "ico_star", "duration_sec": 24.0, "spawn_interval_mult": 0.68, "extra_max_active": 2, "immediate_express_count": 2, "express_weight_mult": 3.5, "fragile_weight_mult": 2.2, "reward_bonus_ratio": 0.25, "target_orders": 3, "completion_bonus_gold": 180, "preview_desc": "高价急单集中来袭", "active_desc": "急单冲刺挑战中"},
			},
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
			"shuttle": {
				"id": "shuttle", "name": "高速穿梭车", "short_name": "穿梭车", "cost": 170,
				"speed_cells_per_sec": 6.4, "carry_capacity": 1, "pickup_duration": 0.22, "dropoff_duration": 0.18,
				"battery_max": 65.0, "drain_move_per_sec": 3.8, "drain_carry_per_sec": 5.6, "drain_idle_per_sec": 0.10,
				"low_battery_threshold": 22.0, "resume_battery_threshold": 90.0, "depleted_speed_multiplier": 0.45,
				"upkeep_cost": 9, "sprite_key": "shuttle", "scale": 0.74, "badge_color": "#a78bfa",
				"role": "express", "express_speed_mult": 1.22, "express_utility_bonus": 16.0,
				"desc": "急单专精：速度6.4 / 载重1格 / 运送加急单再提速 22%",
			},
			"picker": {
				"id": "picker", "name": "协作拣货臂车", "short_name": "拣货臂", "cost": 210,
				"speed_cells_per_sec": 3.0, "carry_capacity": 2, "pickup_duration": 0.40, "dropoff_duration": 0.30,
				"battery_max": 110.0, "drain_move_per_sec": 2.4, "drain_carry_per_sec": 3.8, "drain_idle_per_sec": 0.14,
				"low_battery_threshold": 30.0, "resume_battery_threshold": 95.0, "depleted_speed_multiplier": 0.40,
				"upkeep_cost": 9, "sprite_key": "picker", "scale": 0.86, "badge_color": "#f472b6",
				"role": "pack_assist", "pack_assist_mult": 1.45,
				"desc": "协同打包：送达拣货站时该单打包提速 45% / 载重2格",
			},
			"restocker": {
				"id": "restocker", "name": "自动补货堆垛机", "short_name": "堆垛机", "cost": 190,
				"speed_cells_per_sec": 2.6, "carry_capacity": 2, "pickup_duration": 0.50, "dropoff_duration": 0.28,
				"battery_max": 150.0, "drain_move_per_sec": 2.3, "drain_carry_per_sec": 3.2, "drain_idle_per_sec": 0.18,
				"low_battery_threshold": 34.0, "resume_battery_threshold": 95.0, "depleted_speed_multiplier": 0.36,
				"upkeep_cost": 9, "sprite_key": "restocker", "scale": 0.92, "badge_color": "#facc15",
				"role": "restock", "restock_utility_bonus": 34.0,
				"desc": "补货专精：自动优先补货任务（效用+34）/ 载重2格 / 高容电池",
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
			"obstacles": [],
			"starter_agvs": [[1, 3, "standard"], [1, 8, "fast"]],
		},
	}
