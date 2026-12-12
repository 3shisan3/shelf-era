class_name SaveManager
extends RefCounted

## M3-7: 完整存档与读档（单槽）。
## 存档正文由 WarehouseSimulation.save_state() 生成（版本化 save_version），
## 文件落在 user://（Web 导出由 Godot 映射到 IndexedDB，刷新页面后可读回）。
## 读档前先整档校验；损坏 / 版本不符 / 地图缺失都会安全回退，不破坏当前对局。

const SAVE_VERSION := 1
const SAVE_PATH := "user://shelf_era_save.json"
const SETTINGS_PATH := "user://shelf_era_settings.json"

var save_path: String = SAVE_PATH
var settings_path: String = SETTINGS_PATH

var auto_enabled: bool = true
var last_error: String = ""
var last_saved_at: String = ""
var last_save_reason: String = ""  # "manual" / "auto"
var save_seq: int = 0

var _settings: Dictionary = {}


func load_settings() -> void:
	_settings = {}
	if FileAccess.file_exists(settings_path):
		var raw := FileAccess.get_file_as_string(settings_path)
		var parsed: Variant = JSON.parse_string(raw) if raw.strip_edges() != "" else null
		if typeof(parsed) == TYPE_DICTIONARY:
			_settings = parsed
	auto_enabled = bool(_settings.get("auto_save", true))


func save_settings() -> void:
	var f := FileAccess.open(settings_path, FileAccess.WRITE)
	if f == null:
		return
	_settings["auto_save"] = auto_enabled
	f.store_string(JSON.stringify(_settings))
	f.close()


func has_save() -> bool:
	return FileAccess.file_exists(save_path)


func clear_save() -> bool:
	if not FileAccess.file_exists(save_path):
		return true
	var err := DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	if err != OK:
		last_error = "无法删除存档 (err %d)" % err
		return false
	last_saved_at = ""
	save_seq = 0
	return true


func write_save(sim: WarehouseSimulation, reason: String = "manual") -> Dictionary:
	if sim == null:
		return {"ok": false, "error": "模拟未初始化"}
	var payload := {
		"save_version": SAVE_VERSION,
		"game": "shelf-era",
		"saved_at": _now_string(),
		"map_id": sim.get_current_map_id(),
		"map_name": sim.get_current_map_name(),
		"mode": sim.get_current_mode_name(),
		"day": sim.get_day_index(),
		"gold": sim.gold,
		"state": sim.save_state(),
	}
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f == null:
		last_error = "无法写入存档 (err %d)" % FileAccess.get_open_error()
		return {"ok": false, "error": last_error}
	f.store_string(JSON.stringify(payload))
	f.close()

	last_error = ""
	last_saved_at = str(payload["saved_at"])
	last_save_reason = reason
	save_seq += 1
	return {"ok": true, "saved_at": last_saved_at, "seq": save_seq, "gold": sim.gold}


func read_payload() -> Dictionary:
	last_error = ""
	if not FileAccess.file_exists(save_path):
		last_error = "暂无存档"
		return {}
	var raw := FileAccess.get_file_as_string(save_path)
	if raw.strip_edges() == "":
		last_error = "存档内容为空"
		return {}
	var json := JSON.new()
	if json.parse(raw) != OK:
		last_error = "存档 JSON 解析失败"
		return {}
	var parsed: Variant = json.data
	if typeof(parsed) != TYPE_DICTIONARY:
		last_error = "存档 JSON 结构非法"
		return {}
	var data: Dictionary = parsed
	var ver := int(data.get("save_version", -1))
	if ver < 1 or ver > SAVE_VERSION:
		last_error = "存档版本不支持 (v%d)" % ver
		return {}
	var state: Variant = data.get("state")
	if typeof(state) != TYPE_DICTIONARY:
		last_error = "存档缺少对局状态"
		return {}
	return data


## 读档并应用到模拟；失败时模拟保持原状（校验在改动前完成）。
func load_into(sim: WarehouseSimulation) -> Dictionary:
	var payload := read_payload()
	if payload.is_empty():
		return {"ok": false, "error": last_error}
	var res := sim.load_state(payload["state"])
	if not bool(res.get("ok", false)):
		last_error = str(res.get("error", "读档失败"))
		return {"ok": false, "error": last_error}
	last_saved_at = str(payload.get("saved_at", ""))
	last_error = ""
	return {
		"ok": true,
		"map_id": str(payload.get("map_id", "")),
		"map_name": str(payload.get("map_name", "")),
		"saved_at": last_saved_at,
		"day": int(payload.get("day", 1)),
	}


func meta_summary() -> Dictionary:
	var payload := read_payload()
	if payload.is_empty():
		return {"ok": false, "error": last_error}
	return {
		"ok": true,
		"saved_at": str(payload.get("saved_at", "")),
		"map_name": str(payload.get("map_name", "")),
		"mode": str(payload.get("mode", "")),
		"day": int(payload.get("day", 1)),
		"gold": int(payload.get("gold", 0)),
	}


func status_line() -> String:
	if last_saved_at == "":
		return "尚未存档"
	var tag := "手动" if last_save_reason == "manual" else "自动"
	return "最近%s存档 %s" % [tag, last_saved_at]


func _now_string() -> String:
	var dt := Time.get_datetime_dict_from_system()
	return "%04d-%02d-%02d %02d:%02d:%02d" % [
		int(dt.get("year", 0)),
		int(dt.get("month", 1)),
		int(dt.get("day", 1)),
		int(dt.get("hour", 0)),
		int(dt.get("minute", 0)),
		int(dt.get("second", 0)),
	]
