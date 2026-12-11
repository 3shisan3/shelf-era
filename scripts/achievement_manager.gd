class_name AchievementManager
extends RefCounted

## M3-2: 成就与里程碑目标系统
## 定义来自 data/achievements.json（经 ConfigLoader 校验），解锁记录持久化到 user://。
## Web 导出下 user:// 由 Godot 映射到 IndexedDB，成就跨会话保留。

const DEFAULT_SAVE_PATH := "user://achievements.json"
const SAVE_VERSION := 1

var categories: Array = []
var items: Array = []
var unlocked: Dictionary = {}       # achievement_id -> {"date": "YYYY-MM-DD HH:MM"}
var save_path: String = DEFAULT_SAVE_PATH
var last_save_error: String = ""


func setup(cfg: Dictionary) -> void:
	categories = cfg.get("categories", []) if typeof(cfg.get("categories")) == TYPE_ARRAY else []
	items = cfg.get("items", []) if typeof(cfg.get("items")) == TYPE_ARRAY else []
	unlocked.clear()


func load_from_disk() -> void:
	unlocked.clear()
	if not FileAccess.file_exists(save_path):
		return
	var raw := FileAccess.get_file_as_string(save_path)
	if raw.strip_edges() == "":
		return
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		last_save_error = "invalid achievement save JSON"
		return
	var data: Dictionary = parsed
	var src: Variant = data.get("unlocked", {})
	if typeof(src) != TYPE_DICTIONARY:
		return
	for k in src.keys():
		var rec: Variant = src[k]
		if typeof(rec) == TYPE_DICTIONARY:
			unlocked[str(k)] = {"date": str(rec.get("date", ""))}
		elif typeof(rec) == TYPE_STRING:
			unlocked[str(k)] = {"date": str(rec)}


func save_to_disk() -> bool:
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f == null:
		last_save_error = "cannot open %s (err %d)" % [save_path, FileAccess.get_open_error()]
		return false
	var out := {"version": SAVE_VERSION, "unlocked": unlocked}
	f.store_string(JSON.stringify(out, "\t"))
	f.close()
	last_save_error = ""
	return true


func is_unlocked(achievement_id: String) -> bool:
	return unlocked.has(achievement_id)


func get_unlock_date(achievement_id: String) -> String:
	var rec: Dictionary = unlocked.get(achievement_id, {})
	return str(rec.get("date", ""))


func unlocked_count() -> int:
	return unlocked.size()


func total_count() -> int:
	return items.size()


func get_items_in_category(category_id: String) -> Array:
	var out: Array = []
	for it in items:
		if str(it.get("category", "")) == category_id:
			out.append(it)
	return out


func get_progress(item: Dictionary, values: Dictionary) -> Dictionary:
	var target := maxi(1, int(item.get("target", 1)))
	var cur := int(values.get(str(item.get("stat", "")), 0))
	var done := is_unlocked(str(item.get("id", "")))
	if done:
		cur = target
	cur = clampi(cur, 0, target)
	return {
		"current": cur,
		"target": target,
		"pct": clampf(float(cur) / float(target), 0.0, 1.0),
		"done": done,
	}


func format_progress(item: Dictionary, values: Dictionary) -> String:
	var p := get_progress(item, values)
	var unit := str(item.get("unit", ""))
	if bool(p["done"]):
		return "已达成 · %s" % get_unlock_date(str(item.get("id", "")))
	return "%d/%d%s" % [int(p["current"]), int(p["target"]), unit]


## 检查全部成就；返回本帧新解锁的定义列表（已自动写入持久档）。
func check(values: Dictionary) -> Array:
	var newly: Array = []
	for it in items:
		var aid := str(it.get("id", ""))
		if aid == "" or unlocked.has(aid):
			continue
		var target := maxi(1, int(it.get("target", 1)))
		if int(values.get(str(it.get("stat", "")), 0)) >= target:
			unlocked[aid] = {"date": _now_string()}
			var rec: Dictionary = it.duplicate(true)
			rec["unlock_date"] = str(unlocked[aid]["date"])
			newly.append(rec)
	if not newly.is_empty():
		save_to_disk()
	return newly


func _now_string() -> String:
	var dt := Time.get_datetime_dict_from_system()
	return "%04d-%02d-%02d %02d:%02d" % [
		int(dt.get("year", 0)),
		int(dt.get("month", 1)),
		int(dt.get("day", 1)),
		int(dt.get("hour", 0)),
		int(dt.get("minute", 0)),
	]
