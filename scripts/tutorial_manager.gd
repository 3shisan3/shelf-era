class_name TutorialManager
extends RefCounted

## M4-2: 交互式新手引导状态机（5 步：建货架 → 买机器人 → 关注订单 → 首单送达 → 看统计）
## 状态持久化到 user://（Web 导出映射 IndexedDB），完成/跳过后不再自动弹出，可随时重看。

const SAVE_PATH := "user://tutorial.json"
const SAVE_VERSION := 1

const STEPS: Array = [
	{
		"id": "build_shelf",
		"title": "第 1 步 · 建造存储货架",
		"body": "点击下方 [1]货架 按钮，再在仓库空地左键建造一组货架（40G）。货架用于存放待发货商品，是整条物流链的起点。",
		"target": "tool:shelf",
	},
	{
		"id": "buy_agv",
		"title": "第 2 步 · 购买搬运机器人",
		"body": "点击下方 [B]标车 购买一台标准 AGV（100G）。它会自动从货架取货、送到拣货站打包，再送达出库口。",
		"target": "agv:standard",
	},
	{
		"id": "focus_order",
		"title": "第 3 步 · 关注一笔订单",
		"body": "订单会自动派发到右侧队列。点击任意订单卡片标记为优先单，调度器会优先安排机器人处理它。",
		"target": "orders",
	},
	{
		"id": "deliver_first",
		"title": "第 4 步 · 等待首单送达",
		"body": "机器人正在自动作业。点击顶部 2x 或按 F 加速，第一单送达出库口后自动进入下一步。",
		"target": "speed2x",
	},
	{
		"id": "open_stats",
		"title": "第 5 步 · 查看运营统计",
		"body": "点击底部 [T]统计 打开运营面板，查看每分钟出单量、AGV 利用率与收支账本，随时掌握仓库效率。",
		"target": "stats",
	},
]

var has_state: bool = false
var started: bool = false
var completed: bool = false
var skipped: bool = false
var active: bool = false
var step_index: int = 0
var save_path: String = SAVE_PATH
var last_error: String = ""


func load_from_disk() -> void:
	has_state = false
	if not FileAccess.file_exists(save_path):
		return
	has_state = true
	var raw := FileAccess.get_file_as_string(save_path)
	if raw.strip_edges() == "":
		last_error = "empty tutorial state"
		return
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		last_error = "invalid tutorial state JSON"
		return
	var data: Dictionary = parsed
	started = bool(data.get("started", false))
	completed = bool(data.get("completed", false))
	skipped = bool(data.get("skipped", false))
	step_index = clampi(int(data.get("step", 0)), 0, STEPS.size())
	active = started and not completed and not skipped and step_index < STEPS.size()


func save_to_disk() -> bool:
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f == null:
		last_error = "cannot open %s (err %d)" % [save_path, FileAccess.get_open_error()]
		return false
	var out := {
		"version": SAVE_VERSION,
		"started": started,
		"completed": completed,
		"skipped": skipped,
		"step": step_index,
	}
	f.store_string(JSON.stringify(out, "\t"))
	f.close()
	has_state = true
	last_error = ""
	return true


func reset_all() -> void:
	has_state = false
	started = false
	completed = false
	skipped = false
	active = false
	step_index = 0
	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))


func begin_fresh() -> void:
	started = true
	completed = false
	skipped = false
	active = true
	step_index = 0
	save_to_disk()


func begin_replay() -> void:
	# 重看引导不立即覆盖已保存的完成状态；只有再次走完或跳过才落盘。
	started = true
	active = true
	step_index = 0


func skip_legacy() -> void:
	started = true
	skipped = true
	completed = false
	active = false
	step_index = STEPS.size()
	save_to_disk()


func skip() -> void:
	skipped = true
	completed = false
	active = false
	step_index = STEPS.size()
	save_to_disk()


func mark_completed() -> void:
	completed = true
	skipped = false
	active = false
	step_index = STEPS.size()
	save_to_disk()


func advance() -> bool:
	step_index += 1
	if step_index >= STEPS.size():
		mark_completed()
		return true
	save_to_disk()
	return false


func current_step() -> Dictionary:
	if step_index < 0 or step_index >= STEPS.size():
		return {}
	return STEPS[step_index]


func step_count() -> int:
	return STEPS.size()


func step_number() -> int:
	return clampi(step_index + 1, 1, STEPS.size())
