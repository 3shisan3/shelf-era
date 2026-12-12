extends Node2D

const PAN_SPEED := 520.0
const MIN_ZOOM := 0.55
const MAX_ZOOM := 2.0
const TOP_BAR_H := 52.0
const BOTTOM_BAR_H := 78.0

var sim: WarehouseSimulation
var sfx: SfxPlayer
var save_mgr: SaveManager
var _save_visible: bool = false
var _save_panel: PanelContainer
var _save_status_lbl: Label
var _btn_auto_save: Button
var _volume_slider: HSlider
var _volume_lbl: Label
var _auto_interval: float = 30.0
var _auto_save_timer: float = 30.0
var _last_auto_day: int = 1
var _saves_written: int = 0
var _loaded_from_save: bool = false
var _probe_timer: float = 1.0
var tutorial: TutorialManager
var _tut_banner: PanelContainer
var _tut_progress_lbl: Label
var _tut_title_lbl: Label
var _tut_body_lbl: Label
var _tut_skip_btn: Button
var _tut_highlight: Control
var _tut_target_ctrl: Control
var _tut_base_shelves: int = 0
var _tut_base_agvs: int = 0
var _tut_base_completed: int = 0
var _tut_pulse: float = 0.0
var stress: StressScenario = null
var _stress_label: Label = null
var _stress_refresh: float = 0.0
var _is_panning: bool = false
var _selected_tool: String = "shelf"
var _build_dir: int = 0
var _orders_collapsed: bool = false
var _stats_visible: bool = false
var _upgrades_visible: bool = false
var _tech_visible: bool = false
var _toast_timer: float = 0.0
var _alert_timer: float = 0.0
var _hud_order_timer: float = 0.0
var _mouse_screen_pos: Vector2 = Vector2(-999.0, -999.0)
var _mouse_in_world: bool = false

@onready var warehouse_view: Node2D = $WarehouseView
@onready var camera: Camera2D = $Camera2D
@onready var hud_layer: CanvasLayer = $HudLayer

# UI Texture & Font cache
var _ui_tex: Dictionary = {}
var _btn_styles: Dictionary = {}
var _ui_font: Font = null

# HUD references
var _hud_root: Control
var _lbl_gold: Label
var _lbl_orders: Label
var _lbl_stock: Label
var _lbl_rep: Label
var _lbl_agvs: Label
var _lbl_battery: Label
var _lbl_status: Label
var _btn_speed_1x: Button
var _btn_speed_2x: Button
var _btn_pause: Button
var _btn_mute: Button
var _btn_map: Button
var _btn_rotate: Button
var _btn_mode: Button
var _agv_buy_buttons: Dictionary = {} # type_id -> Button
var _btn_upgrades: Button
var _btn_tech: Button
var _btn_stats: Button
var _btn_heatmap: Button

var _upgrade_panel: PanelContainer
var _upgrade_list_box: VBoxContainer
var _upgrade_rows: Dictionary = {} # upgrade_id -> {lvl_lbl, eff_lbl, btn}
var _expansion_rows: Dictionary = {} # zone_id -> {info_lbl, btn, ico}

var _tech_panel: PanelContainer
var _tech_list_box: VBoxContainer
var _tech_rows: Dictionary = {} # tech_id -> {btn, info_lbl}

# M3-2: Achievements & milestones
var ach: AchievementManager
var _ach_visible: bool = false
var _btn_ach: Button
var _ach_panel: PanelContainer
var _ach_list_box: VBoxContainer
var _ach_rows: Dictionary = {} # achievement_id -> {prog, status, name, item}
var _ach_header_lbl: Label
var _ach_popup: PanelContainer
var _ach_popup_name: Label
var _ach_popup_desc: Label
var _ach_popup_timer: float = 0.0
var _ach_popup_queue: Array = []
var _ach_check_timer: float = 0.0

var _event_panel: PanelContainer
var _event_icon: TextureRect
var _event_title_lbl: Label
var _event_detail_lbl: Label
var _event_bar: ProgressBar

var _stats_panel: PanelContainer
var _stats_kpi_lbl: Label
var _stats_ledger_lbl: Label
var _stats_log_lbl: Label

var _order_panel: PanelContainer
var _order_header_label: Label
var _btn_collapse_orders: Button
var _order_scroll: ScrollContainer
var _order_list_box: VBoxContainer

var _tool_buttons: Dictionary = {}
var _hover_tooltip: PanelContainer
var _hover_title_lbl: Label
var _hover_detail_lbl: Label
var _hover_hint_lbl: Label

var _toast_panel: PanelContainer
var _toast_label: Label
var _alert_panel: PanelContainer
var _alert_label: Label

var _pause_overlay: ColorRect
var _pause_stats_lbl: Label
var _pause_speed_btn: Button

var _gameover_overlay: ColorRect
var _gameover_title_label: Label
var _gameover_reason_label: Label
var _gameover_stats_label: Label

# M3-3: Game mode selection
var _mode_visible: bool = false
var _mode_prev_paused: bool = false
var _mode_overlay: ColorRect
var _mode_list_box: VBoxContainer
var _last_day_seen: int = 1


func _ready() -> void:
	sim = WarehouseSimulation.new()
	sfx = SfxPlayer.new()
	sfx.name = "SfxPlayer"
	add_child(sfx)
	sfx.load_settings()

	ach = AchievementManager.new()
	ach.setup(sim.get_achievement_config())
	ach.load_from_disk()

	save_mgr = SaveManager.new()
	save_mgr.load_settings()
	var autosave_q := _query_param("autosave_sec")
	if autosave_q != "":
		_auto_interval = clampf(float(autosave_q), 1.0, 300.0)
	if _query_param("fresh") == "1":
		save_mgr.clear_save()
	elif save_mgr.auto_enabled and save_mgr.has_save():
		var boot_res := save_mgr.load_into(sim)
		if bool(boot_res.get("ok", false)):
			_loaded_from_save = true
	_auto_save_timer = _auto_interval
	_last_auto_day = sim.get_day_index()
	if _loaded_from_save:
		_last_day_seen = sim.get_day_index()

	tutorial = TutorialManager.new()
	tutorial.load_from_disk()
	if _query_param("fresh") == "1":
		tutorial.reset_all()
	if _loaded_from_save and not tutorial.has_state:
		# 旧存档玩家已经会玩，不重复弹新手引导（可随时在暂停菜单重看）
		tutorial.skip_legacy()
	elif not _loaded_from_save and not tutorial.has_state:
		tutorial.begin_fresh()

	warehouse_view.sim = sim
	warehouse_view.selected_tool = _selected_tool
	warehouse_view.build_dir = _build_dir

	_load_ui_assets()
	if _ui_font != null:
		warehouse_view.ui_font = _ui_font
	_center_camera()
	_build_hud()
	_setup_tutorial_ui()
	_refresh_tool_buttons()
	_refresh_rotate_button()
	_refresh_speed_buttons()
	warehouse_view.sync_visuals()
	_refresh_hud(true)
	if tutorial.active:
		_enter_tutorial_step()
	if _query_param("stress") == "1":
		_start_stress_scenario()

	if _loaded_from_save:
		_show_toast("已恢复上次自动存档 · %s" % save_mgr.last_saved_at)
	_publish_probe()


func _query_param(key: String) -> String:
	if not OS.has_feature("web"):
		return ""
	var search := str(JavaScriptBridge.eval("window.location.search", true))
	if search == "" or search == "null":
		return ""
	search = search.trim_prefix("?")
	for pair in search.split("&", false):
		var kv := pair.split("=", true, 1)
		if kv.size() == 2 and kv[0] == key:
			return str(kv[1]).uri_decode()
	return ""


func _load_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		var res := load(path)
		if res is Texture2D:
			return res
	return null


func _load_ui_assets() -> void:
	if ResourceLoader.exists("res://assets/fonts/NotoSansSC-Subset.otf"):
		var fres := load("res://assets/fonts/NotoSansSC-Subset.otf")
		if fres is Font:
			_ui_font = fres
	var paths := {
		"panel_flat": "res://assets/ui/panel_flat.png",
		"panel_border": "res://assets/ui/panel_border.png",
		"btn_grey": "res://assets/ui/btn_grey.png",
		"btn_blue": "res://assets/ui/btn_blue.png",
		"btn_green": "res://assets/ui/btn_green.png",
		"btn_yellow": "res://assets/ui/btn_yellow.png",
		"btn_red": "res://assets/ui/btn_red.png",
		"bar_bg": "res://assets/ui/bar_bg.png",
		"bar_green": "res://assets/ui/bar_green.png",
		"bar_yellow": "res://assets/ui/bar_yellow.png",
		"bar_red": "res://assets/ui/bar_red.png",
		"ico_pause": "res://assets/ui/ico_pause.png",
		"ico_play": "res://assets/ui/ico_play.png",
		"ico_fast": "res://assets/ui/ico_fast.png",
		"ico_restart": "res://assets/ui/ico_restart.png",
		"ico_audio_on": "res://assets/ui/ico_audio_on.png",
		"ico_audio_off": "res://assets/ui/ico_audio_off.png",
		"ico_check": "res://assets/ui/ico_check.png",
		"ico_warning": "res://assets/ui/ico_warning.png",
		"ico_list": "res://assets/ui/ico_list.png",
		"ico_down": "res://assets/ui/ico_down.png",
		"ico_up": "res://assets/ui/ico_up.png",
		"ico_info": "res://assets/ui/ico_info.png",
		"ico_power": "res://assets/ui/ico_power.png",
		"ico_stats": "res://assets/ui/ico_stats.png",
		"ico_sorter": "res://assets/ui/ico_sorter.png",
		"ico_wrench": "res://assets/ui/ico_wrench.png",
		"ico_upgrade": "res://assets/ui/ico_upgrade.png",
		"ico_locked": "res://assets/ui/ico_locked.png",
		"ico_unlocked": "res://assets/ui/ico_unlocked.png",
		"ico_expand": "res://assets/ui/ico_expand.png",
		"ico_star": "res://assets/ui/ico_star.png",
		"ico_rush": "res://assets/ui/ico_rush.png",
		"ico_bulk": "res://assets/ui/ico_bulk.png",
		"ico_event_win": "res://assets/ui/ico_event_win.png",
		"ico_vip": "res://assets/ui/ico_vip.png",
		"ico_night": "res://assets/ui/ico_night.png",
		"ico_return": "res://assets/ui/ico_return.png",
		"ico_transfer": "res://assets/ui/ico_transfer.png",
		"arrow_blue_e": "res://assets/ui/arrow_blue_e.png",
		"icon_coin": "res://assets/sprites/icon_coin.png",
		"agv_icon": "res://assets/sprites/agv_standard.png",
		"agv_standard": "res://assets/sprites/agv_standard.png",
		"agv_fast": "res://assets/sprites/agv_fast.png",
		"agv_heavy": "res://assets/sprites/agv_heavy.png",
		"agv_shuttle": "res://assets/sprites/agv_shuttle.png",
		"agv_picker": "res://assets/sprites/agv_picker.png",
		"agv_restocker": "res://assets/sprites/agv_restocker.png",
		"shelf_icon": "res://assets/sprites/shelf_base.png",
		"pick_icon": "res://assets/sprites/pick_station.png",
		"charger_icon": "res://assets/sprites/charger_coil.png",
		"conveyor_icon": "res://assets/sprites/conveyor_track.png",
		"sorter_icon": "res://assets/sprites/sorter_hub.png",
		"crate_elec": "res://assets/sprites/crate_elec.png",
		"crate_pack": "res://assets/sprites/crate_pack.png",
		"crate_part": "res://assets/sprites/crate_part.png",
		"crate_med": "res://assets/sprites/crate_med.png",
	}
	for k in paths.keys():
		_ui_tex[k] = _load_tex(paths[k])

	for color_key in ["grey", "blue", "green", "yellow", "red"]:
		var tex: Texture2D = _ui_tex.get("btn_" + color_key)
		_btn_styles[color_key] = {
			"normal": _make_tex_style(tex, Color.WHITE, 14, 14, 14, 14, 10, 6),
			"hover": _make_tex_style(tex, Color(1.12, 1.12, 1.12, 1.0), 14, 14, 14, 14, 10, 6),
			"pressed": _make_tex_style(tex, Color(0.86, 0.86, 0.86, 1.0), 14, 14, 14, 14, 10, 6),
			"disabled": _make_tex_style(tex, Color(0.55, 0.58, 0.62, 0.65), 14, 14, 14, 14, 10, 6),
		}
		_btn_styles["compact_" + color_key] = {
			"normal": _make_tex_style(tex, Color.WHITE, 12, 12, 12, 12, 6, 5),
			"hover": _make_tex_style(tex, Color(1.12, 1.12, 1.12, 1.0), 12, 12, 12, 12, 6, 5),
			"pressed": _make_tex_style(tex, Color(0.86, 0.86, 0.86, 1.0), 12, 12, 12, 12, 6, 5),
			"disabled": _make_tex_style(tex, Color(0.55, 0.58, 0.62, 0.65), 12, 12, 12, 12, 6, 5),
		}


func _make_tex_style(
	tex: Texture2D,
	modulate_col: Color,
	ml: float,
	mr: float,
	mt: float,
	mb: float,
	pad_x: float = 10.0,
	pad_y: float = 6.0
) -> StyleBox:
	if tex == null:
		return _make_flat_style(modulate_col, Color(0.32, 0.42, 0.54), 6, pad_x, pad_y)
	var sb := StyleBoxTexture.new()
	sb.texture = tex
	sb.modulate_color = modulate_col
	sb.texture_margin_left = ml
	sb.texture_margin_right = mr
	sb.texture_margin_top = mt
	sb.texture_margin_bottom = mb
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


func _make_flat_style(
	bg: Color,
	border: Color,
	radius: int = 6,
	pad_x: float = 10.0,
	pad_y: float = 6.0
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


func _apply_button_theme(
	btn: Button,
	color_key: String,
	font_color: Color = Color(0.08, 0.11, 0.15),
	tint_icon: bool = true,
	compact: bool = false
) -> void:
	var skey := ("compact_" + color_key) if compact else color_key
	var styles: Dictionary = _btn_styles.get(skey, _btn_styles.get(color_key, {}))
	if styles.has("normal"):
		btn.add_theme_stylebox_override("normal", styles["normal"])
		btn.add_theme_stylebox_override("hover", styles["hover"])
		btn.add_theme_stylebox_override("pressed", styles["pressed"])
		btn.add_theme_stylebox_override("disabled", styles["disabled"])
		btn.add_theme_stylebox_override("focus", styles["hover"])
	btn.add_theme_color_override("font_color", font_color)
	btn.add_theme_color_override("font_hover_color", font_color)
	btn.add_theme_color_override("font_pressed_color", font_color)
	btn.add_theme_color_override("font_disabled_color", Color(0.70, 0.74, 0.80, 0.75))
	var ico_col := font_color if tint_icon else Color.WHITE
	btn.add_theme_color_override("icon_normal_color", ico_col)
	btn.add_theme_color_override("icon_hover_color", ico_col)
	btn.add_theme_color_override("icon_pressed_color", ico_col)
	btn.add_theme_color_override("icon_disabled_color", Color(0.70, 0.74, 0.80, 0.65))
	btn.add_theme_font_size_override("font_size", 11 if compact else 13)
	btn.add_theme_constant_override("icon_max_width", 16 if compact else 20)
	btn.expand_icon = false
	btn.custom_minimum_size = Vector2(0, 32 if compact else 34)


func _make_icon_rect(tex: Texture2D, sz: int = 20, tint: Color = Color.WHITE) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = tex
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.custom_minimum_size = Vector2(sz, sz)
	tr.modulate = tint
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr


func _center_camera() -> void:
	var ws := sim.grid.get_world_size()
	var cs := sim.grid.cell_size
	var vp := get_viewport_rect().size
	if vp.x <= 0.0 or vp.y <= 0.0:
		vp = Vector2(1280.0, 720.0)
	var avail_w := maxf(400.0, vp.x - 266.0)
	var avail_h := maxf(300.0, vp.y - TOP_BAR_H - BOTTOM_BAR_H - 18.0)
	var fit_zoom := minf(avail_w / (ws.x + cs * 2.4), avail_h / (ws.y + cs * 2.4))
	var z := clampf(fit_zoom, MIN_ZOOM, 0.96)
	camera.zoom = Vector2(z, z)
	# Shift camera right so the full warehouse + outer walls sit cleanly left of the Order Panel
	camera.position = Vector2(ws.x * 0.5 + (122.0 / z), ws.y * 0.5 + 2.0)


func _process(delta: float) -> void:
	_handle_camera_pan(delta)
	sim.step(delta)
	if stress != null and stress.active:
		stress.step(delta)
		_stress_refresh -= delta
		if _stress_refresh <= 0.0 and _stress_label != null:
			_stress_refresh = 0.5
			_stress_label.text = "压测模式：%d 实体（AGV %d + 在途货物 %d） | FPS %d | 绘制 %d | 内存 %.1fMB" % [
				stress.total_entities(),
				stress.agv_positions.size(),
				stress.cargo_positions.size(),
				Engine.get_frames_per_second(),
				int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
				Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
			]

	for ev in sim.drain_events():
		sfx.play(ev)
	for al in sim.drain_alerts():
		_show_alert(al)

	warehouse_view.sync_visuals()
	_hud_order_timer -= delta
	var rebuild_orders := _hud_order_timer <= 0.0
	if rebuild_orders:
		_hud_order_timer = 0.25
	_refresh_hud(rebuild_orders)
	_refresh_hover_tooltip()
	_tick_tutorial(delta)
	_tick_achievements(delta)
	_tick_autosave(delta)

	_probe_timer -= delta
	if _probe_timer <= 0.0:
		_probe_timer = 1.0
		_publish_probe()

	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast_panel != null:
			_toast_panel.visible = false

	if _alert_timer > 0.0:
		_alert_timer -= delta
		if _alert_timer <= 0.0 and _alert_panel != null:
			_alert_panel.visible = false


func _tick_achievements(delta: float) -> void:
	if ach == null:
		return
	_ach_check_timer -= delta
	if _ach_check_timer <= 0.0:
		_ach_check_timer = 0.5
		var newly: Array = ach.check(sim.get_achievement_values())
		for d in newly:
			_ach_popup_queue.append(d)
		if _ach_visible:
			_refresh_ach_panel()
		if not newly.is_empty():
			_refresh_hud(false)

	if _ach_popup_timer > 0.0:
		_ach_popup_timer -= delta
		if _ach_popup_timer <= 0.0 and _ach_popup != null:
			_ach_popup.visible = false
	if (_ach_popup == null or not _ach_popup.visible) and not _ach_popup_queue.is_empty():
		_show_next_achievement_popup()


func _show_next_achievement_popup() -> void:
	if _ach_popup == null or _ach_popup_queue.is_empty():
		return
	var def: Dictionary = _ach_popup_queue.pop_front()
	_ach_popup_name.text = "成就达成：%s" % str(def.get("name", "成就"))
	_ach_popup_desc.text = str(def.get("desc", ""))
	_ach_popup.visible = true
	_ach_popup_timer = 3.2
	sfx.play("event_reward", -5.0)


func _tick_autosave(delta: float) -> void:
	if save_mgr == null or not save_mgr.auto_enabled or sim.game_over:
		return
	if stress != null and stress.active:
		return
	_auto_save_timer -= delta
	var day_now := sim.get_day_index()
	var day_changed := day_now != _last_auto_day
	if _auto_save_timer > 0.0 and not day_changed:
		return
	if sim.elapsed_time < 3.0:
		_auto_save_timer = 1.0
		return
	var res := save_mgr.write_save(sim, "auto")
	_auto_save_timer = _auto_interval
	_last_auto_day = day_now
	if bool(res.get("ok", false)):
		_saves_written += 1
		_refresh_save_panel()


func _on_toggle_save_panel() -> void:
	_save_visible = not _save_visible
	if _save_panel != null:
		_save_panel.visible = _save_visible
	sfx.play("click", -9.0)
	_refresh_save_panel()
	_publish_probe()


func _on_manual_save() -> void:
	if sim.game_over:
		_show_toast("本局已结束，无法存档")
		sfx.play("error")
		return
	var res := save_mgr.write_save(sim, "manual")
	if bool(res.get("ok", false)):
		_saves_written += 1
		sfx.play("upgrade", -8.0)
		_show_toast("已存档 · %s" % str(res.get("saved_at", "")))
	else:
		sfx.play("error")
		_show_toast("存档失败：%s" % str(res.get("error", "未知错误")))
	_refresh_save_panel()
	_refresh_hud(true)
	_publish_probe()


func _on_manual_load() -> void:
	var res := save_mgr.load_into(sim)
	if not bool(res.get("ok", false)):
		sfx.play("error")
		_show_toast("读档失败：%s（游戏继续）" % str(res.get("error", "未知错误")))
		_refresh_save_panel()
		_publish_probe()
		return
	_last_day_seen = sim.get_day_index()
	_last_auto_day = sim.get_day_index()
	_auto_save_timer = _auto_interval
	sfx.play("event_reward", -8.0)
	_center_camera()
	_refresh_map_button()
	_refresh_speed_buttons()
	_rebuild_upgrade_panel_rows()
	if _tech_visible:
		_rebuild_tech_panel_rows()
	if _ach_visible:
		_rebuild_ach_panel_rows()
	warehouse_view.sync_visuals()
	_refresh_hud(true)
	_show_toast("已读取存档 · %s" % str(res.get("saved_at", "")))
	_refresh_save_panel()
	_publish_probe()


func _on_toggle_auto_save() -> void:
	save_mgr.auto_enabled = not save_mgr.auto_enabled
	save_mgr.save_settings()
	_auto_save_timer = _auto_interval
	sfx.play("click", -9.0)
	_show_toast("自动存档已%s" % ("开启" if save_mgr.auto_enabled else "关闭"))
	_refresh_save_panel()
	_publish_probe()


func _refresh_save_panel() -> void:
	if _save_status_lbl == null:
		return
	var line := "尚未存档：手动存档或等待自动存档"
	if save_mgr.last_saved_at != "":
		line = "存档 %s · 累计写入 %d 次" % [save_mgr.last_saved_at, maxi(save_mgr.save_seq, _saves_written)]
	if save_mgr.last_error != "":
		line += " · %s" % save_mgr.last_error
	_save_status_lbl.text = line
	if _btn_auto_save != null:
		_btn_auto_save.text = "自动存档：%s · 每 %.0f 秒" % ["开" if save_mgr.auto_enabled else "关", _auto_interval]
		_apply_button_theme(_btn_auto_save, "green" if save_mgr.auto_enabled else "grey", Color(0.97, 0.99, 1.0) if save_mgr.auto_enabled else Color(0.10, 0.14, 0.20), true, true)


func _publish_probe() -> void:
	if not OS.has_feature("web"):
		return
	var payload := {
		"save_exists": save_mgr != null and save_mgr.has_save(),
		"save_version": SaveManager.SAVE_VERSION,
		"saves_written": _saves_written,
		"loaded_from_save": _loaded_from_save,
		"last_saved_at": "" if save_mgr == null else save_mgr.last_saved_at,
		"last_error": "" if save_mgr == null else save_mgr.last_error,
		"auto_save": save_mgr != null and save_mgr.auto_enabled,
		"save_panel_visible": _save_visible,
		"gold": sim.gold,
		"completed_orders": sim.completed_orders,
		"elapsed": sim.elapsed_time,
		"day": sim.get_day_index(),
		"mode": sim.game_mode,
		"map_id": sim.get_current_map_id(),
		"agvs": sim.agvs.size(),
		"orders": sim.orders.size(),
		"shelves": sim.grid.get_tiles_of_type(WarehouseGrid.TileType.SHELF).size(),
		"conveyors": sim.grid.get_tiles_of_type(WarehouseGrid.TileType.CONVEYOR).size(),
		"tech": sim.tech_unlocked.size(),
		"volume": sfx.volume_pct(),
		"muted": sfx.muted,
		"tutorial_active": tutorial != null and tutorial.active,
		"tutorial_step": -1 if tutorial == null else tutorial.step_index,
		"tutorial_completed": tutorial != null and tutorial.completed,
		"tutorial_skipped": tutorial != null and tutorial.skipped,
		"tutorial_title": "" if tutorial == null else str(tutorial.current_step().get("title", "")),
		"stress_entities": 0 if stress == null else stress.total_entities(),
		"stress_active": stress != null and stress.active,
		"fps": Engine.get_frames_per_second(),
		"mem_mb": snappedf(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, 0.01),
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"render_objects": int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
		"ui_rects": {
			"shelf_tool": _control_rect(_tool_buttons.get("shelf", null)),
			"buy_standard": _control_rect(_agv_buy_buttons.get("standard", null)),
			"speed2x": _control_rect(_btn_speed_2x),
			"stats": _control_rect(_btn_stats),
			"orders": _control_rect(_order_panel),
		},
	}
	JavaScriptBridge.eval("window.__shelfProbe = %s;" % JSON.stringify(payload), true)


func _control_rect(ctrl: Control) -> Dictionary:
	if ctrl == null or not is_instance_valid(ctrl):
		return {}
	var r := ctrl.get_global_rect()
	return {"x": r.position.x, "y": r.position.y, "w": r.size.x, "h": r.size.y}


func _start_stress_scenario() -> void:
	var n_agv := 500
	var n_cargo := 1500
	var qa := _query_param("stress_agvs")
	if qa != "":
		n_agv = clampi(int(qa), 0, 2000)
	var qc := _query_param("stress_cargo")
	if qc != "":
		n_cargo = clampi(int(qc), 0, 4000)
	stress = StressScenario.new()
	var wr := Rect2(Vector2(6.0, 6.0), sim.grid.get_world_size() - Vector2(12.0, 12.0))
	if _query_param("stress_offscreen") == "1":
		wr.position += Vector2(6000.0, 6000.0)
	stress.spawn(n_agv, n_cargo, wr)
	warehouse_view.stress = stress
	if tutorial != null:
		tutorial.active = false
	if _tut_banner != null:
		_tut_banner.visible = false
	if _tut_highlight != null:
		_tut_highlight.visible = false
	_stress_label = Label.new()
	_stress_label.name = "StressHud"
	_stress_label.position = Vector2(12.0, TOP_BAR_H + 10.0)
	_stress_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stress_label.add_theme_font_size_override("font_size", 13)
	_stress_label.add_theme_color_override("font_color", Color(0.68, 0.98, 0.80))
	_stress_label.add_theme_color_override("font_shadow_color", Color(0.02, 0.05, 0.08, 0.95))
	_stress_label.add_theme_constant_override("shadow_offset_x", 1)
	_stress_label.add_theme_constant_override("shadow_offset_y", 1)
	_hud_root.add_child(_stress_label)
	_stress_refresh = 0.0
	_show_toast("性能压测模式：%d 个实体" % stress.total_entities())


func _setup_tutorial_ui() -> void:
	_tut_highlight = Panel.new()
	_tut_highlight.name = "TutorialHighlight"
	_tut_highlight.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_tut_highlight.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tut_highlight.visible = false
	var hl_style := StyleBoxFlat.new()
	hl_style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	hl_style.border_color = Color(1.0, 0.84, 0.30, 0.98)
	hl_style.set_border_width_all(3)
	hl_style.set_corner_radius_all(9)
	_tut_highlight.add_theme_stylebox_override("panel", hl_style)
	_hud_root.add_child(_tut_highlight)

	_tut_banner = PanelContainer.new()
	_tut_banner.name = "TutorialBanner"
	_tut_banner.anchor_left = 0.5
	_tut_banner.anchor_right = 0.5
	_tut_banner.offset_left = -340
	_tut_banner.offset_right = 340
	_tut_banner.offset_top = TOP_BAR_H + 10
	_tut_banner.offset_bottom = TOP_BAR_H + 130
	_tut_banner.mouse_filter = Control.MOUSE_FILTER_STOP
	var b_style := _make_flat_style(Color(0.07, 0.11, 0.17, 0.97), Color(0.98, 0.76, 0.24, 0.92), 10, 12, 9)
	b_style.set_border_width_all(2)
	_tut_banner.add_theme_stylebox_override("panel", b_style)
	_tut_banner.visible = false
	_hud_root.add_child(_tut_banner)

	var b_box := VBoxContainer.new()
	b_box.add_theme_constant_override("separation", 5)
	_tut_banner.add_child(b_box)

	var b_hdr := HBoxContainer.new()
	b_hdr.add_theme_constant_override("separation", 6)
	b_box.add_child(b_hdr)
	b_hdr.add_child(_make_icon_rect(_ui_tex.get("ico_star"), 18, Color(1.0, 0.84, 0.32)))
	_tut_progress_lbl = Label.new()
	_tut_progress_lbl.text = "新手引导 1/5"
	_tut_progress_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tut_progress_lbl.add_theme_font_size_override("font_size", 12)
	_tut_progress_lbl.add_theme_color_override("font_color", Color(0.99, 0.84, 0.38))
	b_hdr.add_child(_tut_progress_lbl)
	_tut_skip_btn = Button.new()
	_tut_skip_btn.name = "BtnTutorialSkip"
	_tut_skip_btn.text = "跳过引导"
	_tut_skip_btn.tooltip_text = "跳过新手引导；随时可在暂停菜单点「重看新手引导」再次查看"
	_apply_button_theme(_tut_skip_btn, "grey", Color(0.10, 0.14, 0.20), false, true)
	_tut_skip_btn.pressed.connect(_on_tutorial_skip)
	b_hdr.add_child(_tut_skip_btn)

	_tut_title_lbl = Label.new()
	_tut_title_lbl.text = "第 1 步 · 建造存储货架"
	_tut_title_lbl.add_theme_font_size_override("font_size", 16)
	_tut_title_lbl.add_theme_color_override("font_color", Color(0.98, 0.90, 0.62))
	b_box.add_child(_tut_title_lbl)

	_tut_body_lbl = Label.new()
	_tut_body_lbl.text = ""
	_tut_body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tut_body_lbl.custom_minimum_size = Vector2(650, 0)
	_tut_body_lbl.add_theme_font_size_override("font_size", 13)
	_tut_body_lbl.add_theme_color_override("font_color", Color(0.80, 0.88, 0.96))
	b_box.add_child(_tut_body_lbl)


func _enter_tutorial_step() -> void:
	_tut_base_shelves = sim.grid.get_tiles_of_type(WarehouseGrid.TileType.SHELF).size()
	_tut_base_agvs = sim.agvs.size()
	_tut_base_completed = sim.completed_orders
	_refresh_tutorial_ui()


func _refresh_tutorial_ui() -> void:
	if _tut_banner == null:
		return
	if tutorial == null or not tutorial.active:
		_tut_banner.visible = false
		_tut_highlight.visible = false
		return
	var st := tutorial.current_step()
	if st.is_empty():
		_tut_banner.visible = false
		_tut_highlight.visible = false
		return
	_tut_banner.visible = true
	_tut_progress_lbl.text = "新手引导 %d/%d" % [tutorial.step_number(), tutorial.step_count()]
	_tut_title_lbl.text = str(st.get("title", ""))
	_tut_body_lbl.text = str(st.get("body", ""))
	_tut_target_ctrl = _tut_resolve_target(str(st.get("target", "")))
	_tut_pulse = 0.0


func _tut_resolve_target(key: String) -> Control:
	if key.begins_with("tool:"):
		return _tool_buttons.get(key.substr(5), null)
	if key.begins_with("agv:"):
		return _agv_buy_buttons.get(key.substr(4), null)
	match key:
		"orders":
			return _order_panel
		"speed2x":
			return _btn_speed_2x
		"stats":
			return _btn_stats
	return null


func _tick_tutorial(delta: float) -> void:
	if tutorial == null or not tutorial.active:
		if _tut_banner != null and _tut_banner.visible:
			_tut_banner.visible = false
		if _tut_highlight != null and _tut_highlight.visible:
			_tut_highlight.visible = false
		return
	var st := tutorial.current_step()
	if st.is_empty():
		return
	match str(st.get("id", "")):
		"build_shelf":
			if sim.grid.get_tiles_of_type(WarehouseGrid.TileType.SHELF).size() > _tut_base_shelves:
				_tut_advance()
		"buy_agv":
			if sim.agvs.size() > _tut_base_agvs:
				_tut_advance()
		"deliver_first":
			if sim.completed_orders > _tut_base_completed:
				_tut_advance()
		"open_stats":
			if _stats_visible:
				_tut_advance()

	if _tut_highlight == null:
		return
	if _tut_target_ctrl != null and is_instance_valid(_tut_target_ctrl) and _tut_target_ctrl.is_visible_in_tree():
		var r := _tut_target_ctrl.get_global_rect()
		_tut_highlight.position = r.position - Vector2(4.0, 4.0)
		_tut_highlight.size = r.size + Vector2(8.0, 8.0)
		_tut_pulse += delta * 4.2
		_tut_highlight.modulate = Color(1.0, 1.0, 1.0, 0.58 + 0.34 * sin(_tut_pulse))
		_tut_highlight.visible = true
	else:
		_tut_highlight.visible = false


func _tut_advance() -> void:
	var finished := tutorial.advance()
	sfx.play("upgrade", -10.0)
	if finished:
		_tut_banner.visible = false
		_tut_highlight.visible = false
		_show_toast("新手引导完成！暂停菜单可随时重看")
	else:
		_enter_tutorial_step()
		var st := tutorial.current_step()
		_show_toast("引导 %d/%d：%s" % [tutorial.step_number(), tutorial.step_count(), str(st.get("title", ""))])


func _on_tutorial_skip() -> void:
	tutorial.skip()
	_tut_banner.visible = false
	_tut_highlight.visible = false
	_show_toast("已跳过新手引导，可在暂停菜单重看")


func _on_replay_tutorial() -> void:
	if sim.game_over:
		return
	if sim.paused:
		_on_toggle_pause()
	tutorial.begin_replay()
	_enter_tutorial_step()
	_show_toast("重新播放新手引导")


func _tut_make_mouse_ignore(node: Node) -> void:
	for child in node.get_children():
		if child is Control:
			(child as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		_tut_make_mouse_ignore(child)


func _on_order_card_gui_input(event: InputEvent, order_id: int) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		get_viewport().set_input_as_handled()
		_on_order_card_clicked(order_id)


func _on_order_card_clicked(order_id: int) -> void:
	var found := false
	for o in sim.orders:
		var is_target := int(o["id"]) == order_id
		o["pinned"] = is_target
		if is_target:
			found = true
	if not found:
		return
	sfx.play("click", -9.0)
	_show_toast("已标记优先订单 #%d，调度器将优先处理" % order_id)
	if tutorial != null and tutorial.active and str(tutorial.current_step().get("id", "")) == "focus_order":
		_tut_advance()
	_hud_order_timer = 0.0


func _on_toggle_ach_panel() -> void:
	_ach_visible = not _ach_visible
	if _ach_visible and _stats_visible:
		_stats_visible = false
		if _stats_panel != null:
			_stats_panel.visible = false
		if _btn_stats != null:
			_apply_button_theme(_btn_stats, "grey", Color(0.10, 0.14, 0.20), true, true)
	if _ach_visible and _upgrades_visible:
		_upgrades_visible = false
		if _upgrade_panel != null:
			_upgrade_panel.visible = false
		if _btn_upgrades != null:
			_apply_button_theme(_btn_upgrades, "grey", Color(0.10, 0.14, 0.20), true, true)
	if _ach_visible and _tech_visible:
		_tech_visible = false
		if _tech_panel != null:
			_tech_panel.visible = false
		if _btn_tech != null:
			_apply_button_theme(_btn_tech, "grey", Color(0.10, 0.14, 0.20), true, true)
	sfx.play("click", -9.0)
	if _ach_panel != null:
		_ach_panel.visible = _ach_visible
	if _btn_ach != null:
		_apply_button_theme(_btn_ach, "yellow" if _ach_visible else "grey", Color(0.12, 0.10, 0.04) if _ach_visible else Color(0.10, 0.14, 0.20), true, true)
	_rebuild_ach_panel_rows()
	_refresh_hud(true)


func _on_toggle_mode_panel() -> void:
	if _mode_visible:
		_close_mode_panel(true)
		return
	_mode_prev_paused = sim.paused
	if not sim.game_over:
		sim.paused = true
	_mode_visible = true
	if _mode_overlay != null:
		_mode_overlay.visible = true
	_rebuild_mode_rows()
	sfx.play("click", -9.0)
	_refresh_hud(true)


func _close_mode_panel(restore_pause: bool = true) -> void:
	_mode_visible = false
	if _mode_overlay != null:
		_mode_overlay.visible = false
	if restore_pause and not sim.game_over:
		sim.paused = _mode_prev_paused
	sfx.play("click", -10.0)
	_refresh_hud(true)


func _on_select_mode(mode_id: String) -> void:
	var res := sim.start_mode(mode_id)
	if not bool(res.get("ok", false)):
		sfx.play("error")
		_show_toast(str(res.get("reason", "无法切换模式")))
		return
	_mode_visible = false
	if _mode_overlay != null:
		_mode_overlay.visible = false
	sim.paused = false
	_last_day_seen = 1
	_reset_save_after_run_change()
	sfx.play("event_warn", -8.0)
	_center_camera()
	_refresh_map_button()
	_refresh_speed_buttons()
	_rebuild_upgrade_panel_rows()
	if _tech_visible:
		_rebuild_tech_panel_rows()
	if _ach_visible:
		_rebuild_ach_panel_rows()
	_refresh_hud(true)
	_show_toast("已进入%s：第 1 天开始" % sim.get_current_mode_name())


func _rebuild_mode_rows() -> void:
	if _mode_list_box == null:
		return
	for child in _mode_list_box.get_children():
		child.queue_free()
	for m in sim.get_mode_list():
		var mid := str(m.get("id", ""))
		var mcol := Color.from_string(str(m.get("color", "#38bdf8")), Color(0.35, 0.85, 1.0))
		var is_current := mid == sim.game_mode
		var card := PanelContainer.new()
		card.add_theme_stylebox_override(
			"panel",
			_make_flat_style(
				Color(0.13, 0.18, 0.27, 0.96),
				mcol if is_current else Color(0.28, 0.36, 0.48, 0.9),
				8, 10, 7
			)
		)
		_mode_list_box.add_child(card)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		card.add_child(row)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 2)
		row.add_child(info)

		var name_lbl := Label.new()
		name_lbl.text = "%s%s" % [str(m.get("name", mid)), "（当前）" if is_current else ""]
		name_lbl.add_theme_font_size_override("font_size", 14)
		name_lbl.add_theme_color_override("font_color", mcol if is_current else mcol.lightened(0.2))
		info.add_child(name_lbl)

		var desc_lbl := Label.new()
		desc_lbl.text = str(m.get("desc", ""))
		desc_lbl.add_theme_font_size_override("font_size", 10)
		desc_lbl.add_theme_color_override("font_color", Color(0.72, 0.82, 0.92))
		desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		info.add_child(desc_lbl)

		var tlim := float(m.get("time_limit_sec", 0.0))
		var rule_tag := "限时 %d 秒冲榜" % int(tlim) if tlim > 0.0 else ("无尽营业 · 超时上限 %d" % int(m.get("max_timeouts", 5)))
		var meta_lbl := Label.new()
		meta_lbl.text = "起始 %dG · %s · 营收倍率 %.2fx" % [
			int(m.get("starting_gold", 320)), rule_tag, float(m.get("reward_mult", 1.0))
		]
		meta_lbl.add_theme_font_size_override("font_size", 10)
		meta_lbl.add_theme_color_override("font_color", Color(0.56, 0.72, 0.86))
		info.add_child(meta_lbl)

		var btn := Button.new()
		btn.custom_minimum_size = Vector2(72, 34)
		btn.text = "重开" if is_current else "开始"
		_apply_button_theme(btn, "yellow" if is_current else "green", Color(0.10, 0.12, 0.10), true, true)
		var cap_mid := mid
		btn.pressed.connect(func() -> void: _on_select_mode(cap_mid))
		row.add_child(btn)


func _refresh_mode_button() -> void:
	if _btn_mode == null:
		return
	var m := sim.get_current_mode_cfg()
	var short_name := str(m.get("short_name", sim.get_current_mode_name()))
	var day := sim.get_day_index()
	_btn_mode.text = "[P]%s·%d天" % [short_name, day]
	var rule_desc := "限时冲榜" if sim.time_limit_sec > 0.0 else ("无尽营业" if int(m.get("max_timeouts", 5)) >= 999 else "标准规则")
	_btn_mode.tooltip_text = "%s（%s）\n%s\n当前第 %d 天：订单间隔 %.2f 秒 · 同时最多 %d 单 · 复杂度 %.2fx" % [
		str(m.get("name", "标准经营")),
		rule_desc,
		str(m.get("desc", "")),
		day,
		sim.get_order_spawn_interval(),
		sim.get_order_max_active(),
		sim.get_complexity_mult(),
	]


func _handle_camera_pan(delta: float) -> void:
	if sim.game_over:
		return
	var move := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		move.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		move.y += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		move.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		move.x += 1.0
	if move != Vector2.ZERO:
		camera.position += move.normalized() * (PAN_SPEED / camera.zoom.x) * delta
		_clamp_camera()


func _clamp_camera() -> void:
	var ws := sim.grid.get_world_size()
	camera.position.x = clampf(camera.position.x, -140.0, ws.x + 280.0)
	camera.position.y = clampf(camera.position.y, -140.0, ws.y + 180.0)


func _is_over_hud(screen_pos: Vector2) -> bool:
	var vp := get_viewport_rect().size
	if screen_pos.y <= TOP_BAR_H or screen_pos.y >= vp.y - BOTTOM_BAR_H:
		return true
	if _order_panel != null and _order_panel.visible:
		if _order_panel.get_global_rect().has_point(screen_pos):
			return true
	if _stats_panel != null and _stats_panel.visible:
		if _stats_panel.get_global_rect().has_point(screen_pos):
			return true
	if _upgrade_panel != null and _upgrade_panel.visible:
		if _upgrade_panel.get_global_rect().has_point(screen_pos):
			return true
	if _ach_panel != null and _ach_panel.visible:
		if _ach_panel.get_global_rect().has_point(screen_pos):
			return true
	return false


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_mouse_screen_pos = event.position
		_mouse_in_world = not _is_over_hud(event.position)
		var world_pos := get_global_mouse_position()
		warehouse_view.hover_cell = sim.grid.world_to_cell(world_pos) if _mouse_in_world else Vector2i(-1, -1)
		if _is_panning:
			camera.position -= event.relative / camera.zoom
			_clamp_camera()
	elif event is InputEventMouseButton:
		_mouse_screen_pos = event.position
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			_is_panning = event.pressed
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			var nz := clampf(camera.zoom.x * 1.12, MIN_ZOOM, MAX_ZOOM)
			camera.zoom = Vector2(nz, nz)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			var nz := clampf(camera.zoom.x / 1.12, MIN_ZOOM, MAX_ZOOM)
			camera.zoom = Vector2(nz, nz)
		elif event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			if sim.paused or sim.game_over or _is_over_hud(event.position):
				return
			var cell := sim.grid.world_to_cell(get_global_mouse_position())
			warehouse_view.hover_cell = cell
			if _selected_tool != "" and sim.grid.in_bounds(cell):
				if sim.grid.get_tile(cell) == WarehouseGrid.TileType.LOCKED:
					var lz := sim.get_expansion_zone_at_cell(cell)
					if not lz.is_empty():
						_on_unlock_expansion(str(lz["id"]))
						return
				var res := sim.try_build(cell, _selected_tool, _build_dir)
				if res["ok"]:
					sfx.play("build")
				else:
					sfx.play("error")
					_show_toast(str(res["reason"]))
			elif _selected_tool == "" and sim.grid.in_bounds(cell):
				var tile := sim.grid.get_tile(cell)
				if tile == WarehouseGrid.TileType.LOCKED:
					var lz := sim.get_expansion_zone_at_cell(cell)
					if not lz.is_empty():
						_on_unlock_expansion(str(lz["id"]))
				elif tile == WarehouseGrid.TileType.SHELF:
					var next_flt := sim.cycle_shelf_filter(cell)
					sfx.play("click", -8.0)
					var flt_name := "混放（全品类）" if next_flt == "" else "专放：" + sim.get_sku_label(next_flt)
					_show_toast("货架 [%d,%d] 储位策略：%s" % [cell.x, cell.y, flt_name])
				elif tile == WarehouseGrid.TileType.SORTER:
					var next_mode := sim.cycle_sorter_mode(cell)
					sfx.play("click", -8.0)
					_show_toast("分拣口 [%d,%d] 模式：%s" % [cell.x, cell.y, sim.get_sorter_mode_label(next_mode)])
				elif tile == WarehouseGrid.TileType.CONVEYOR:
					var rot := sim.rotate_tile(cell)
					if bool(rot["ok"]):
						sfx.play("click", -8.0)
						_show_toast("传送带 [%d,%d] 转向：%s" % [cell.x, cell.y, WarehouseGrid.dir_to_label(int(rot["dir"]))])
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			if sim.paused or sim.game_over or _is_over_hud(event.position):
				return
			var cell := sim.grid.world_to_cell(get_global_mouse_position())
			warehouse_view.hover_cell = cell
			if sim.grid.in_bounds(cell):
				var res := sim.try_demolish(cell)
				if res["ok"]:
					sfx.play("demolish")
				else:
					sfx.play("error")
					_show_toast(str(res["reason"]))
	elif event is InputEventKey and event.pressed and not event.echo:
		if _mode_visible and event.keycode != KEY_P and event.keycode != KEY_ESCAPE:
			return
		match event.keycode:
			KEY_1:
				_select_tool("shelf")
			KEY_2:
				_select_tool("pick_station")
			KEY_3:
				_select_tool("charger")
			KEY_4:
				_select_tool("conveyor")
			KEY_5:
				_select_tool("sorter")
			KEY_6, KEY_ESCAPE:
				if _mode_visible:
					_close_mode_panel()
				elif _save_visible:
					_on_toggle_save_panel()
				else:
					_select_tool("")
			KEY_B:
				_on_buy_agv("standard")
			KEY_N:
				_on_buy_agv("fast")
			KEY_V:
				_on_buy_agv("heavy")
			KEY_Z:
				_on_buy_agv("shuttle")
			KEY_X:
				_on_buy_agv("picker")
			KEY_C:
				_on_buy_agv("restocker")
			KEY_SPACE:
				_on_toggle_pause()
			KEY_F, KEY_TAB:
				_on_set_speed(2.0 if sim.sim_speed < 1.5 else 1.0)
			KEY_O:
				_on_toggle_orders_collapsed()
			KEY_U:
				_on_toggle_upgrades_panel()
			KEY_K:
				_on_toggle_tech_panel()
			KEY_P:
				_on_toggle_mode_panel()
			KEY_J:
				_on_toggle_ach_panel()
			KEY_T:
				_on_toggle_stats_panel()
			KEY_H:
				_on_toggle_heatmap()
			KEY_G:
				_on_cycle_map()
			KEY_M:
				_on_toggle_mute()
			KEY_S:
				_on_toggle_save_panel()
			KEY_Q, KEY_E:
				_on_rotate_dir()
			KEY_R:
				if sim.game_over:
					_on_restart()
				else:
					_on_rotate_dir()


func _select_tool(tool_key: String) -> void:
	_selected_tool = tool_key
	warehouse_view.selected_tool = tool_key
	sfx.play("click", -9.0)
	_refresh_tool_buttons()


func _on_rotate_dir() -> void:
	if _selected_tool == "" and sim.grid.in_bounds(warehouse_view.hover_cell):
		var rot := sim.rotate_tile(warehouse_view.hover_cell)
		if bool(rot["ok"]):
			sfx.play("click", -8.0)
			_show_toast("设备转向：%s" % WarehouseGrid.dir_to_label(int(rot["dir"])))
			warehouse_view.sync_visuals()
			return
	_build_dir = (_build_dir + 1) & 3
	warehouse_view.build_dir = _build_dir
	sfx.play("click", -9.0)
	_refresh_rotate_button()
	_show_toast("铺设方向：%s" % WarehouseGrid.dir_to_label(_build_dir))
	warehouse_view.sync_visuals()


func _refresh_rotate_button() -> void:
	if _btn_rotate == null:
		return
	_btn_rotate.text = "[R]%s" % WarehouseGrid.dir_to_label(_build_dir)
	var active := _selected_tool == "conveyor" or _selected_tool == "sorter"
	_apply_button_theme(_btn_rotate, "yellow" if active else "grey", Color(0.12, 0.10, 0.04) if active else Color(0.10, 0.14, 0.20), false, true)


func _on_buy_agv(type_id: String = "standard") -> void:
	var res := sim.try_buy_agv(type_id)
	if res["ok"]:
		sfx.play("buy_agv")
		_show_toast("已部署%s（-%dG）" % [str(res.get("name", "AGV")), int(res.get("cost", 100))])
	else:
		sfx.play("error")
		_show_toast(str(res["reason"]))
	_refresh_hud(false)


func _on_toggle_pause() -> void:
	if sim.game_over:
		return
	sim.paused = not sim.paused
	sfx.play("toggle")
	_refresh_hud(true)


func _on_set_speed(mult: float) -> void:
	if sim.game_over:
		return
	sim.set_speed(mult)
	sfx.play("toggle", -8.0)
	_refresh_speed_buttons()
	_refresh_hud(false)


func _on_toggle_mute() -> void:
	var now_muted := sfx.toggle_mute()
	sfx.save_settings()
	if not now_muted:
		sfx.play("click", -8.0)
	_refresh_mute_button()
	_refresh_volume_label()
	_show_toast("音效已%s" % ("静音" if now_muted else "开启"))


func _on_toggle_orders_collapsed() -> void:
	_orders_collapsed = not _orders_collapsed
	sfx.play("click", -9.0)
	if _order_scroll != null:
		_order_scroll.visible = not _orders_collapsed
	if _order_panel != null:
		_order_panel.offset_bottom = 102.0 if _orders_collapsed else 448.0
	if _btn_collapse_orders != null:
		_btn_collapse_orders.icon = _ui_tex.get("ico_down") if _orders_collapsed else _ui_tex.get("ico_up")
		_btn_collapse_orders.tooltip_text = "展开订单队列 (O)" if _orders_collapsed else "折叠订单队列 (O)"


func _on_toggle_stats_panel() -> void:
	_stats_visible = not _stats_visible
	if _stats_visible and _upgrades_visible:
		_upgrades_visible = false
		if _upgrade_panel != null:
			_upgrade_panel.visible = false
		if _btn_upgrades != null:
			_apply_button_theme(_btn_upgrades, "grey", Color(0.10, 0.14, 0.20), true, true)
	if _stats_visible and _tech_visible:
		_tech_visible = false
		if _tech_panel != null:
			_tech_panel.visible = false
		if _btn_tech != null:
			_apply_button_theme(_btn_tech, "grey", Color(0.10, 0.14, 0.20), true, true)
	if _stats_visible and _ach_visible:
		_ach_visible = false
		if _ach_panel != null:
			_ach_panel.visible = false
		if _btn_ach != null:
			_apply_button_theme(_btn_ach, "grey", Color(0.10, 0.14, 0.20), true, true)
	sfx.play("click", -9.0)
	if _stats_panel != null:
		_stats_panel.visible = _stats_visible
	if _btn_stats != null:
		_apply_button_theme(_btn_stats, "blue" if _stats_visible else "grey", Color(0.97, 0.99, 1.0) if _stats_visible else Color(0.10, 0.14, 0.20), true, true)
	_refresh_hud(true)


func _on_toggle_upgrades_panel() -> void:
	_upgrades_visible = not _upgrades_visible
	if _upgrades_visible and _stats_visible:
		_stats_visible = false
		if _stats_panel != null:
			_stats_panel.visible = false
		if _btn_stats != null:
			_apply_button_theme(_btn_stats, "grey", Color(0.10, 0.14, 0.20), true, true)
	if _upgrades_visible and _tech_visible:
		_tech_visible = false
		if _tech_panel != null:
			_tech_panel.visible = false
		if _btn_tech != null:
			_apply_button_theme(_btn_tech, "grey", Color(0.10, 0.14, 0.20), true, true)
	if _upgrades_visible and _ach_visible:
		_ach_visible = false
		if _ach_panel != null:
			_ach_panel.visible = false
		if _btn_ach != null:
			_apply_button_theme(_btn_ach, "grey", Color(0.10, 0.14, 0.20), true, true)
	sfx.play("click", -9.0)
	if _upgrade_panel != null:
		_upgrade_panel.visible = _upgrades_visible
	if _btn_upgrades != null:
		_apply_button_theme(_btn_upgrades, "green" if _upgrades_visible else "grey", Color(0.06, 0.12, 0.08) if _upgrades_visible else Color(0.10, 0.14, 0.20), true, true)
	_rebuild_upgrade_panel_rows()
	_refresh_hud(true)


func _on_buy_upgrade(upgrade_id: String) -> void:
	var res := sim.try_buy_upgrade(upgrade_id)
	if bool(res.get("ok", false)):
		_show_toast("升级成功：%s Lv.%d（-%dG）" % [str(res["name"]), int(res["level"]), int(res["cost"])])
		_refresh_upgrade_panel()
		warehouse_view.sync_visuals()
	else:
		sfx.play("error")
		_show_toast(str(res.get("reason", "无法升级")))
	_refresh_hud(true)


func _on_unlock_expansion(zone_id: String) -> void:
	var res := sim.try_unlock_expansion(zone_id)
	if bool(res.get("ok", false)):
		_show_toast("已解锁%s（+%d格，-%dG）" % [str(res["name"]), int(res["cells"]), int(res["cost"])])
		_refresh_upgrade_panel()
		warehouse_view.sync_visuals()
	else:
		sfx.play("error")
		_show_toast(str(res.get("reason", "无法解锁")))
	_refresh_hud(true)


func _on_toggle_tech_panel() -> void:
	_tech_visible = not _tech_visible
	if _tech_visible and _upgrades_visible:
		_upgrades_visible = false
		if _upgrade_panel != null:
			_upgrade_panel.visible = false
		if _btn_upgrades != null:
			_apply_button_theme(_btn_upgrades, "grey", Color(0.10, 0.14, 0.20), true, true)
	if _tech_visible and _stats_visible:
		_stats_visible = false
		if _stats_panel != null:
			_stats_panel.visible = false
		if _btn_stats != null:
			_apply_button_theme(_btn_stats, "grey", Color(0.10, 0.14, 0.20), true, true)
	if _tech_visible and _ach_visible:
		_ach_visible = false
		if _ach_panel != null:
			_ach_panel.visible = false
		if _btn_ach != null:
			_apply_button_theme(_btn_ach, "grey", Color(0.10, 0.14, 0.20), true, true)
	sfx.play("click", -9.0)
	if _tech_panel != null:
		_tech_panel.visible = _tech_visible
	if _btn_tech != null:
		_apply_button_theme(_btn_tech, "yellow" if _tech_visible else "grey", Color(0.12, 0.10, 0.04) if _tech_visible else Color(0.10, 0.14, 0.20), true, true)
	_rebuild_tech_panel_rows()
	_refresh_hud(true)


func _on_research_tech(tech_id: String) -> void:
	var res := sim.try_research_tech(tech_id)
	if bool(res.get("ok", false)):
		_show_toast("研发完成：%s（-%dG）" % [str(res["name"]), int(res["cost"])])
	else:
		sfx.play("error")
		_show_toast(str(res.get("reason", "无法研发")))
	_rebuild_tech_panel_rows()
	_refresh_upgrade_panel()
	_refresh_hud(true)


func _on_toggle_heatmap() -> void:
	warehouse_view.show_heatmap = not warehouse_view.show_heatmap
	sfx.play("toggle", -9.0)
	if _btn_heatmap != null:
		var on: bool = bool(warehouse_view.show_heatmap)
		_apply_button_theme(_btn_heatmap, "yellow" if on else "grey", Color(0.12, 0.10, 0.04) if on else Color(0.10, 0.14, 0.20), true, true)
	_show_toast("通道热力视图：已开启" if warehouse_view.show_heatmap else "通道热力视图：已关闭")
	warehouse_view.sync_visuals()


func _on_cycle_map() -> void:
	var res := sim.cycle_next_map()
	if bool(res.get("ok", false)):
		sfx.play("toggle")
		_center_camera()
		_refresh_map_button()
		_refresh_speed_buttons()
		_rebuild_upgrade_panel_rows()
		warehouse_view.sync_visuals()
		_reset_save_after_run_change()
		_refresh_hud(true)
		_show_toast("已切换地图：%s（%d×%d · %d进%d出）" % [
			str(res["name"]),
			int(res["width"]),
			int(res["height"]),
			int(res["inbounds"]),
			int(res["outbounds"]),
		])


func _refresh_map_button() -> void:
	if _btn_map == null:
		return
	_btn_map.text = "[G]地图"
	var lines: Array[String] = ["当前：%s" % sim.get_current_map_name(), "点击或按 G 切换仓库地图："]
	for m in sim.get_available_maps():
		var mark := "▶ " if str(m.get("id", "")) == sim.get_current_map_id() else "  "
		lines.append("%s%s：%s" % [mark, str(m.get("name", "")), str(m.get("desc", ""))])
	_btn_map.tooltip_text = "\n".join(lines)


func _on_restart() -> void:
	sim.reset()
	_last_day_seen = 1
	_reset_save_after_run_change()
	sfx.play("toggle")
	_center_camera()
	_refresh_speed_buttons()
	_rebuild_upgrade_panel_rows()
	if _tech_visible:
		_rebuild_tech_panel_rows()
	if _ach_visible:
		_rebuild_ach_panel_rows()
	_refresh_hud(true)
	_show_toast("仓储班次已重置")


func _reset_save_after_run_change() -> void:
	if save_mgr == null:
		return
	save_mgr.clear_save()
	_auto_save_timer = _auto_interval
	_last_auto_day = sim.get_day_index()
	_refresh_save_panel()
	_publish_probe()


func _show_toast(msg: String) -> void:
	if _toast_label == null or _toast_panel == null:
		return
	_toast_label.text = msg
	_toast_panel.visible = true
	_toast_timer = 1.8


func _show_alert(msg: String) -> void:
	if _alert_label == null or _alert_panel == null:
		return
	_alert_label.text = msg
	_alert_panel.visible = true
	_alert_timer = 3.8


func _build_hud() -> void:
	_hud_root = Control.new()
	_hud_root.name = "HudRoot"
	_hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _ui_font != null:
		var hud_theme := Theme.new()
		hud_theme.default_font = _ui_font
		hud_theme.default_font_size = 14
		_hud_root.theme = hud_theme
	hud_layer.add_child(_hud_root)

	# --- PAUSE OVERLAY (placed before top/bottom bars so top bar remains clickable) ---
	_pause_overlay = ColorRect.new()
	_pause_overlay.name = "PauseOverlay"
	_pause_overlay.anchor_left = 0.0
	_pause_overlay.anchor_right = 1.0
	_pause_overlay.anchor_top = 0.0
	_pause_overlay.anchor_bottom = 1.0
	_pause_overlay.offset_top = TOP_BAR_H
	_pause_overlay.offset_bottom = -BOTTOM_BAR_H
	_pause_overlay.color = Color(0.04, 0.06, 0.10, 0.56)
	_pause_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_pause_overlay.visible = false
	_hud_root.add_child(_pause_overlay)

	var pause_card := PanelContainer.new()
	pause_card.anchor_left = 0.5
	pause_card.anchor_right = 0.5
	pause_card.anchor_top = 0.5
	pause_card.anchor_bottom = 0.5
	pause_card.offset_left = -190
	pause_card.offset_right = 190
	pause_card.offset_top = -172
	pause_card.offset_bottom = 172
	pause_card.add_theme_stylebox_override(
		"panel",
		_make_tex_style(_ui_tex.get("panel_flat"), Color(0.11, 0.16, 0.24, 0.97), 16, 16, 16, 16, 20, 16)
	)
	_pause_overlay.add_child(pause_card)

	var pause_box := VBoxContainer.new()
	pause_box.add_theme_constant_override("separation", 12)
	pause_box.alignment = BoxContainer.ALIGNMENT_CENTER
	pause_card.add_child(pause_box)

	var p_title_row := HBoxContainer.new()
	p_title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	p_title_row.add_theme_constant_override("separation", 8)
	pause_box.add_child(p_title_row)
	p_title_row.add_child(_make_icon_rect(_ui_tex.get("ico_pause"), 22, Color(0.99, 0.82, 0.30)))

	var p_title := Label.new()
	p_title.text = "班次已暂停"
	p_title.add_theme_font_size_override("font_size", 20)
	p_title.add_theme_color_override("font_color", Color(0.99, 0.86, 0.42))
	p_title_row.add_child(p_title)

	_pause_stats_lbl = Label.new()
	_pause_stats_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_stats_lbl.add_theme_font_size_override("font_size", 13)
	_pause_stats_lbl.add_theme_color_override("font_color", Color(0.78, 0.86, 0.94))
	pause_box.add_child(_pause_stats_lbl)

	var p_btn_row := HBoxContainer.new()
	p_btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	p_btn_row.add_theme_constant_override("separation", 10)
	pause_box.add_child(p_btn_row)

	var btn_resume := Button.new()
	btn_resume.text = "继续运行 (Space)"
	btn_resume.tooltip_text = "继续运行模拟（Space）"
	btn_resume.icon = _ui_tex.get("ico_play")
	_apply_button_theme(btn_resume, "green")
	btn_resume.pressed.connect(_on_toggle_pause)
	p_btn_row.add_child(btn_resume)

	_pause_speed_btn = Button.new()
	_pause_speed_btn.text = "倍速：1x"
	_pause_speed_btn.tooltip_text = "切换 1x / 2x 模拟倍速（F）"
	_pause_speed_btn.icon = _ui_tex.get("ico_fast")
	_apply_button_theme(_pause_speed_btn, "blue")
	_pause_speed_btn.pressed.connect(func() -> void: _on_set_speed(2.0 if sim.sim_speed < 1.5 else 1.0))
	p_btn_row.add_child(_pause_speed_btn)

	var btn_p_restart := Button.new()
	btn_p_restart.text = "重置班次"
	btn_p_restart.tooltip_text = "重置当前仓储班次并重新开始"
	btn_p_restart.icon = _ui_tex.get("ico_restart")
	_apply_button_theme(btn_p_restart, "yellow")
	btn_p_restart.pressed.connect(_on_restart)
	pause_box.add_child(btn_p_restart)

	var btn_p_save := Button.new()
	btn_p_save.name = "BtnPauseSave"
	btn_p_save.text = "存档 / 读档 (S)"
	btn_p_save.icon = _ui_tex.get("ico_check")
	btn_p_save.tooltip_text = "手动存档 / 读档，查看自动存档状态（S）"
	_apply_button_theme(btn_p_save, "grey", Color(0.10, 0.14, 0.20))
	btn_p_save.pressed.connect(_on_toggle_save_panel)
	pause_box.add_child(btn_p_save)

	var btn_p_tutorial := Button.new()
	btn_p_tutorial.name = "BtnPauseTutorial"
	btn_p_tutorial.text = "重看新手引导"
	btn_p_tutorial.icon = _ui_tex.get("ico_star")
	btn_p_tutorial.tooltip_text = "重新播放 5 步新手引导：建货架 → 买机器人 → 关注订单 → 首单送达 → 查看统计"
	_apply_button_theme(btn_p_tutorial, "blue", Color(0.97, 0.99, 1.0))
	btn_p_tutorial.pressed.connect(_on_replay_tutorial)
	pause_box.add_child(btn_p_tutorial)

	var vol_row := HBoxContainer.new()
	vol_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vol_row.add_theme_constant_override("separation", 8)
	pause_box.add_child(vol_row)

	var vol_title := Label.new()
	vol_title.text = "主音量"
	vol_title.add_theme_font_size_override("font_size", 13)
	vol_title.add_theme_color_override("font_color", Color(0.78, 0.86, 0.94))
	vol_row.add_child(vol_title)

	_volume_slider = HSlider.new()
	_volume_slider.name = "SliderMasterVolume"
	_volume_slider.min_value = 0.0
	_volume_slider.max_value = 100.0
	_volume_slider.step = 5.0
	_volume_slider.value = sfx.volume_pct()
	_volume_slider.custom_minimum_size = Vector2(190, 22)
	_volume_slider.tooltip_text = "主音量 0-100%%（立即生效并持久化到本地）"
	_volume_slider.value_changed.connect(_on_volume_changed)
	vol_row.add_child(_volume_slider)

	_volume_lbl = Label.new()
	_volume_lbl.text = "%d%%" % sfx.volume_pct()
	_volume_lbl.add_theme_font_size_override("font_size", 12)
	_volume_lbl.add_theme_color_override("font_color", Color(0.56, 0.94, 0.72))
	_volume_lbl.custom_minimum_size = Vector2(42, 18)
	vol_row.add_child(_volume_lbl)

	# --- TOP BAR ---
	var top_panel := PanelContainer.new()
	top_panel.name = "TopBar"
	top_panel.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_panel.offset_bottom = TOP_BAR_H
	top_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	top_panel.add_theme_stylebox_override(
		"panel",
		_make_tex_style(_ui_tex.get("panel_flat"), Color(0.10, 0.14, 0.21, 0.96), 12, 12, 12, 12, 14, 7)
	)
	_hud_root.add_child(top_panel)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 10)
	top_row.alignment = BoxContainer.ALIGNMENT_CENTER
	top_panel.add_child(top_row)

	var title := Label.new()
	title.text = "货架纪元"
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(0.38, 0.86, 0.99))
	top_row.add_child(title)

	_btn_map = Button.new()
	_btn_map.name = "BtnMapSwitch"
	_btn_map.text = "[G]%s" % sim.get_current_map_name()
	_apply_button_theme(_btn_map, "blue", Color(0.97, 0.99, 1.0), true, true)
	_btn_map.pressed.connect(_on_cycle_map)
	top_row.add_child(_btn_map)
	_refresh_map_button()

	_btn_mode = Button.new()
	_btn_mode.name = "BtnMode"
	_btn_mode.text = "[P]标准·1天"
	_btn_mode.tooltip_text = "选择游戏模式 (P)：标准经营 / 无尽模式 / 限时冲榜"
	_apply_button_theme(_btn_mode, "grey", Color(0.10, 0.14, 0.20), true, true)
	_btn_mode.pressed.connect(_on_toggle_mode_panel)
	top_row.add_child(_btn_mode)

	# Metric pills (Gold, Delivered, Reputation/Timeouts, AGVs)
	var gold_group := HBoxContainer.new()
	gold_group.add_theme_constant_override("separation", 5)
	gold_group.add_child(_make_icon_rect(_ui_tex.get("icon_coin"), 22, Color.WHITE))
	_lbl_gold = Label.new()
	_lbl_gold.add_theme_font_size_override("font_size", 15)
	_lbl_gold.add_theme_color_override("font_color", Color(1.0, 0.85, 0.32))
	gold_group.add_child(_lbl_gold)
	top_row.add_child(gold_group)

	var order_group := HBoxContainer.new()
	order_group.add_theme_constant_override("separation", 5)
	order_group.add_child(_make_icon_rect(_ui_tex.get("ico_check"), 18, Color(0.35, 0.94, 0.58)))
	_lbl_orders = Label.new()
	_lbl_orders.add_theme_font_size_override("font_size", 15)
	_lbl_orders.add_theme_color_override("font_color", Color(0.38, 0.94, 0.60))
	order_group.add_child(_lbl_orders)
	top_row.add_child(order_group)

	var rep_group := HBoxContainer.new()
	rep_group.add_theme_constant_override("separation", 5)
	rep_group.add_child(_make_icon_rect(_ui_tex.get("ico_warning"), 18, Color(0.98, 0.52, 0.46)))
	_lbl_rep = Label.new()
	_lbl_rep.add_theme_font_size_override("font_size", 15)
	_lbl_rep.add_theme_color_override("font_color", Color(0.96, 0.66, 0.52))
	rep_group.add_child(_lbl_rep)
	top_row.add_child(rep_group)

	var agv_group := HBoxContainer.new()
	agv_group.add_theme_constant_override("separation", 5)
	agv_group.add_child(_make_icon_rect(_ui_tex.get("agv_icon"), 22, Color.WHITE))
	_lbl_agvs = Label.new()
	_lbl_agvs.add_theme_font_size_override("font_size", 15)
	_lbl_agvs.add_theme_color_override("font_color", Color(0.99, 0.66, 0.28))
	agv_group.add_child(_lbl_agvs)
	top_row.add_child(agv_group)

	var bat_group := HBoxContainer.new()
	bat_group.add_theme_constant_override("separation", 4)
	bat_group.add_child(_make_icon_rect(_ui_tex.get("ico_power"), 18, Color(0.32, 0.96, 0.64)))
	_lbl_battery = Label.new()
	_lbl_battery.add_theme_font_size_override("font_size", 14)
	_lbl_battery.add_theme_color_override("font_color", Color(0.36, 0.96, 0.66))
	bat_group.add_child(_lbl_battery)
	top_row.add_child(bat_group)

	var stock_group := HBoxContainer.new()
	stock_group.add_theme_constant_override("separation", 5)
	stock_group.add_child(_make_icon_rect(_ui_tex.get("shelf_icon"), 20, Color.WHITE))
	_lbl_stock = Label.new()
	_lbl_stock.add_theme_font_size_override("font_size", 14)
	_lbl_stock.add_theme_color_override("font_color", Color(0.56, 0.88, 1.0))
	stock_group.add_child(_lbl_stock)
	top_row.add_child(stock_group)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(spacer)

	_lbl_status = Label.new()
	_lbl_status.add_theme_font_size_override("font_size", 13)
	_lbl_status.add_theme_color_override("font_color", Color(0.76, 0.86, 0.96))
	top_row.add_child(_lbl_status)

	_btn_speed_1x = Button.new()
	_btn_speed_1x.name = "BtnSpeed1x"
	_btn_speed_1x.text = "1x"
	_btn_speed_1x.icon = _ui_tex.get("ico_play")
	_btn_speed_1x.tooltip_text = "正常倍速 (1x)"
	_btn_speed_1x.pressed.connect(func() -> void: _on_set_speed(1.0))
	top_row.add_child(_btn_speed_1x)

	_btn_speed_2x = Button.new()
	_btn_speed_2x.name = "BtnSpeed2x"
	_btn_speed_2x.text = "2x"
	_btn_speed_2x.icon = _ui_tex.get("ico_fast")
	_btn_speed_2x.tooltip_text = "二倍加速 (2x, 快捷键 F)"
	_btn_speed_2x.pressed.connect(func() -> void: _on_set_speed(2.0))
	top_row.add_child(_btn_speed_2x)

	_btn_pause = Button.new()
	_btn_pause.name = "BtnPause"
	_btn_pause.text = "暂停"
	_btn_pause.icon = _ui_tex.get("ico_pause")
	_btn_pause.tooltip_text = "暂停 / 继续 (Space)"
	_apply_button_theme(_btn_pause, "grey")
	_btn_pause.pressed.connect(_on_toggle_pause)
	top_row.add_child(_btn_pause)

	_btn_mute = Button.new()
	_btn_mute.name = "BtnMute"
	_btn_mute.text = ""
	_btn_mute.icon = _ui_tex.get("ico_audio_on")
	_btn_mute.tooltip_text = "静音 / 开启音效 (M)"
	_apply_button_theme(_btn_mute, "grey")
	_btn_mute.custom_minimum_size = Vector2(38, 34)
	_btn_mute.pressed.connect(_on_toggle_mute)
	top_row.add_child(_btn_mute)

	var btn_restart := Button.new()
	btn_restart.name = "BtnRestart"
	btn_restart.text = "重置"
	btn_restart.icon = _ui_tex.get("ico_restart")
	btn_restart.tooltip_text = "重置当前仓储班次"
	_apply_button_theme(btn_restart, "red", Color(1.0, 0.97, 0.97))
	btn_restart.pressed.connect(_on_restart)
	top_row.add_child(btn_restart)

	# --- RIGHT COLLAPSIBLE ORDER PANEL ---
	_order_panel = PanelContainer.new()
	_order_panel.name = "OrderPanel"
	_order_panel.anchor_left = 1.0
	_order_panel.anchor_right = 1.0
	_order_panel.anchor_top = 0.0
	_order_panel.anchor_bottom = 0.0
	_order_panel.offset_left = -246
	_order_panel.offset_right = -10
	_order_panel.offset_top = TOP_BAR_H + 8
	_order_panel.offset_bottom = 448
	_order_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_order_panel.add_theme_stylebox_override(
		"panel",
		_make_tex_style(_ui_tex.get("panel_flat"), Color(0.10, 0.14, 0.21, 0.93), 14, 14, 14, 14, 10, 8)
	)
	_hud_root.add_child(_order_panel)

	var order_outer := VBoxContainer.new()
	order_outer.add_theme_constant_override("separation", 6)
	_order_panel.add_child(order_outer)

	var order_hdr := HBoxContainer.new()
	order_hdr.add_theme_constant_override("separation", 6)
	order_outer.add_child(order_hdr)
	order_hdr.add_child(_make_icon_rect(_ui_tex.get("ico_list"), 18, Color(0.55, 0.85, 1.0)))

	_order_header_label = Label.new()
	_order_header_label.text = "订单队列 (0)"
	_order_header_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_order_header_label.add_theme_font_size_override("font_size", 14)
	_order_header_label.add_theme_color_override("font_color", Color(0.76, 0.90, 1.0))
	order_hdr.add_child(_order_header_label)

	_btn_collapse_orders = Button.new()
	_btn_collapse_orders.name = "BtnCollapseOrders"
	_btn_collapse_orders.icon = _ui_tex.get("ico_up")
	_btn_collapse_orders.tooltip_text = "折叠订单队列 (O)"
	_apply_button_theme(_btn_collapse_orders, "grey")
	_btn_collapse_orders.custom_minimum_size = Vector2(30, 26)
	_btn_collapse_orders.pressed.connect(_on_toggle_orders_collapsed)
	order_hdr.add_child(_btn_collapse_orders)

	_order_scroll = ScrollContainer.new()
	_order_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_order_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	order_outer.add_child(_order_scroll)

	_order_list_box = VBoxContainer.new()
	_order_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_order_list_box.add_theme_constant_override("separation", 6)
	_order_scroll.add_child(_order_list_box)

	# --- LEFT OPERATIONS ANALYTICS & LEDGER PANEL (M1-6 + M1-7, toggle with T) ---
	_stats_panel = PanelContainer.new()
	_stats_panel.name = "StatsLedgerPanel"
	_stats_panel.anchor_left = 0.0
	_stats_panel.anchor_right = 0.0
	_stats_panel.anchor_top = 0.0
	_stats_panel.anchor_bottom = 0.0
	_stats_panel.offset_left = 10
	_stats_panel.offset_right = 278
	_stats_panel.offset_top = TOP_BAR_H + 8
	_stats_panel.offset_bottom = 458
	_stats_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_stats_panel.visible = false
	_stats_panel.add_theme_stylebox_override(
		"panel",
		_make_tex_style(_ui_tex.get("panel_flat"), Color(0.09, 0.13, 0.20, 0.94), 14, 14, 14, 14, 12, 10)
	)
	_hud_root.add_child(_stats_panel)

	var stats_box := VBoxContainer.new()
	stats_box.add_theme_constant_override("separation", 6)
	_stats_panel.add_child(stats_box)

	var stats_hdr := HBoxContainer.new()
	stats_hdr.add_theme_constant_override("separation", 6)
	stats_box.add_child(stats_hdr)
	stats_hdr.add_child(_make_icon_rect(_ui_tex.get("ico_stats"), 18, Color(0.45, 0.88, 1.0)))

	var stats_title := Label.new()
	stats_title.text = "运营统计与账本 (T)"
	stats_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats_title.add_theme_font_size_override("font_size", 14)
	stats_title.add_theme_color_override("font_color", Color(0.76, 0.92, 1.0))
	stats_hdr.add_child(stats_title)

	var btn_close_stats := Button.new()
	btn_close_stats.text = "×"
	_apply_button_theme(btn_close_stats, "grey")
	btn_close_stats.custom_minimum_size = Vector2(28, 24)
	btn_close_stats.pressed.connect(_on_toggle_stats_panel)
	stats_hdr.add_child(btn_close_stats)

	_stats_kpi_lbl = Label.new()
	_stats_kpi_lbl.add_theme_font_size_override("font_size", 12)
	_stats_kpi_lbl.add_theme_color_override("font_color", Color(0.84, 0.94, 0.98))
	_stats_kpi_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	stats_box.add_child(_stats_kpi_lbl)

	var sep1 := HSeparator.new()
	stats_box.add_child(sep1)

	_stats_ledger_lbl = Label.new()
	_stats_ledger_lbl.add_theme_font_size_override("font_size", 12)
	_stats_ledger_lbl.add_theme_color_override("font_color", Color(0.98, 0.88, 0.56))
	_stats_ledger_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	stats_box.add_child(_stats_ledger_lbl)

	var sep2 := HSeparator.new()
	stats_box.add_child(sep2)

	_stats_log_lbl = Label.new()
	_stats_log_lbl.add_theme_font_size_override("font_size", 11)
	_stats_log_lbl.add_theme_color_override("font_color", Color(0.72, 0.82, 0.92))
	_stats_log_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	stats_box.add_child(_stats_log_lbl)

	# --- LEFT EQUIPMENT & WAREHOUSE UPGRADE PANEL (M2-4, toggle with U) ---
	_upgrade_panel = PanelContainer.new()
	_upgrade_panel.name = "UpgradePanel"
	_upgrade_panel.anchor_left = 0.0
	_upgrade_panel.anchor_right = 0.0
	_upgrade_panel.anchor_top = 0.0
	_upgrade_panel.anchor_bottom = 0.0
	_upgrade_panel.offset_left = 10
	_upgrade_panel.offset_right = 318
	_upgrade_panel.offset_top = TOP_BAR_H + 8
	_upgrade_panel.offset_bottom = 496
	_upgrade_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_upgrade_panel.visible = false
	_upgrade_panel.add_theme_stylebox_override(
		"panel",
		_make_tex_style(_ui_tex.get("panel_flat"), Color(0.09, 0.13, 0.20, 0.95), 14, 14, 14, 14, 12, 10)
	)
	_hud_root.add_child(_upgrade_panel)

	var upg_outer := VBoxContainer.new()
	upg_outer.add_theme_constant_override("separation", 6)
	_upgrade_panel.add_child(upg_outer)

	var upg_hdr := HBoxContainer.new()
	upg_hdr.add_theme_constant_override("separation", 6)
	upg_outer.add_child(upg_hdr)
	upg_hdr.add_child(_make_icon_rect(_ui_tex.get("ico_upgrade"), 18, Color(0.42, 0.96, 0.68)))

	var upg_title := Label.new()
	upg_title.text = "设备升级与仓储扩建 (U)"
	upg_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	upg_title.add_theme_font_size_override("font_size", 14)
	upg_title.add_theme_color_override("font_color", Color(0.76, 0.96, 0.84))
	upg_hdr.add_child(upg_title)

	var btn_close_upg := Button.new()
	btn_close_upg.text = "×"
	_apply_button_theme(btn_close_upg, "grey")
	btn_close_upg.custom_minimum_size = Vector2(28, 24)
	btn_close_upg.pressed.connect(_on_toggle_upgrades_panel)
	upg_hdr.add_child(btn_close_upg)

	var upg_scroll := ScrollContainer.new()
	upg_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	upg_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	upg_outer.add_child(upg_scroll)

	_upgrade_list_box = VBoxContainer.new()
	_upgrade_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_upgrade_list_box.add_theme_constant_override("separation", 6)
	upg_scroll.add_child(_upgrade_list_box)
	_rebuild_upgrade_panel_rows()

	# --- LEFT TECH TREE PANEL (M3-1, toggle with K) ---
	_tech_panel = PanelContainer.new()
	_tech_panel.name = "TechPanel"
	_tech_panel.anchor_left = 0.0
	_tech_panel.anchor_right = 0.0
	_tech_panel.anchor_top = 0.0
	_tech_panel.anchor_bottom = 0.0
	_tech_panel.offset_left = 10
	_tech_panel.offset_right = 318
	_tech_panel.offset_top = TOP_BAR_H + 8
	_tech_panel.offset_bottom = 636
	_tech_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_tech_panel.visible = false
	_tech_panel.add_theme_stylebox_override(
		"panel",
		_make_tex_style(_ui_tex.get("panel_flat"), Color(0.09, 0.13, 0.20, 0.95), 14, 14, 14, 14, 12, 10)
	)
	_hud_root.add_child(_tech_panel)

	var tech_outer := VBoxContainer.new()
	tech_outer.add_theme_constant_override("separation", 6)
	_tech_panel.add_child(tech_outer)

	var tech_hdr := HBoxContainer.new()
	tech_hdr.add_theme_constant_override("separation", 6)
	tech_outer.add_child(tech_hdr)
	tech_hdr.add_child(_make_icon_rect(_ui_tex.get("ico_star"), 18, Color(0.98, 0.84, 0.42)))

	var tech_title := Label.new()
	tech_title.text = "科技树研发 (K)"
	tech_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tech_title.add_theme_font_size_override("font_size", 14)
	tech_title.add_theme_color_override("font_color", Color(0.98, 0.90, 0.66))
	tech_hdr.add_child(tech_title)

	var btn_close_tech := Button.new()
	btn_close_tech.text = "×"
	_apply_button_theme(btn_close_tech, "grey")
	btn_close_tech.custom_minimum_size = Vector2(28, 24)
	btn_close_tech.pressed.connect(_on_toggle_tech_panel)
	tech_hdr.add_child(btn_close_tech)

	var tech_scroll := ScrollContainer.new()
	tech_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tech_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tech_outer.add_child(tech_scroll)

	_tech_list_box = VBoxContainer.new()
	_tech_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tech_list_box.add_theme_constant_override("separation", 5)
	tech_scroll.add_child(_tech_list_box)
	_rebuild_tech_panel_rows()

	# --- LEFT ACHIEVEMENT PANEL (M3-2, toggle with J) ---
	_ach_panel = PanelContainer.new()
	_ach_panel.name = "AchievementPanel"
	_ach_panel.anchor_left = 0.0
	_ach_panel.anchor_right = 0.0
	_ach_panel.anchor_top = 0.0
	_ach_panel.anchor_bottom = 0.0
	_ach_panel.offset_left = 10
	_ach_panel.offset_right = 318
	_ach_panel.offset_top = TOP_BAR_H + 8
	_ach_panel.offset_bottom = 636
	_ach_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_ach_panel.visible = false
	_ach_panel.add_theme_stylebox_override(
		"panel",
		_make_tex_style(_ui_tex.get("panel_flat"), Color(0.09, 0.13, 0.20, 0.95), 14, 14, 14, 14, 12, 10)
	)
	_hud_root.add_child(_ach_panel)

	var ach_outer := VBoxContainer.new()
	ach_outer.add_theme_constant_override("separation", 6)
	_ach_panel.add_child(ach_outer)

	var ach_hdr := HBoxContainer.new()
	ach_hdr.add_theme_constant_override("separation", 6)
	ach_outer.add_child(ach_hdr)
	ach_hdr.add_child(_make_icon_rect(_ui_tex.get("ico_event_win"), 18, Color(0.98, 0.84, 0.42)))

	_ach_header_lbl = Label.new()
	_ach_header_lbl.text = "成就与里程碑 (J)"
	_ach_header_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ach_header_lbl.add_theme_font_size_override("font_size", 14)
	_ach_header_lbl.add_theme_color_override("font_color", Color(0.98, 0.90, 0.66))
	ach_hdr.add_child(_ach_header_lbl)

	var btn_close_ach := Button.new()
	btn_close_ach.text = "×"
	_apply_button_theme(btn_close_ach, "grey")
	btn_close_ach.custom_minimum_size = Vector2(28, 24)
	btn_close_ach.pressed.connect(_on_toggle_ach_panel)
	ach_hdr.add_child(btn_close_ach)

	var ach_scroll := ScrollContainer.new()
	ach_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ach_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	ach_outer.add_child(ach_scroll)

	_ach_list_box = VBoxContainer.new()
	_ach_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ach_list_box.add_theme_constant_override("separation", 5)
	ach_scroll.add_child(_ach_list_box)
	_rebuild_ach_panel_rows()

	# --- BOTTOM BUILD BAR ---
	var bottom_panel := PanelContainer.new()
	bottom_panel.name = "BottomBar"
	bottom_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom_panel.offset_top = -BOTTOM_BAR_H
	bottom_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	bottom_panel.add_theme_stylebox_override(
		"panel",
		_make_tex_style(_ui_tex.get("panel_flat"), Color(0.10, 0.14, 0.21, 0.96), 12, 12, 12, 12, 14, 8)
	)
	_hud_root.add_child(bottom_panel)

	var bottom_stack := VBoxContainer.new()
	bottom_stack.add_theme_constant_override("separation", 2)
	bottom_panel.add_child(bottom_stack)

	var bottom_row := HBoxContainer.new()
	bottom_row.add_theme_constant_override("separation", 3)
	bottom_row.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom_stack.add_child(bottom_row)

	var bottom_row2 := HBoxContainer.new()
	bottom_row2.add_theme_constant_override("separation", 3)
	bottom_row2.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom_stack.add_child(bottom_row2)

	var tool_defs: Array[Array] = [
		["shelf", "[1]货架%dG" % sim.get_building_cost("shelf"), "shelf_icon", "存储货架 · 价格 %dG\n容量 %d 格多品类储位\n作用：存放待发货商品，AGV 从中取货；左键建造，右键拆除返还 50%%" % [sim.get_building_cost("shelf"), sim.get_building_capacity("shelf")]],
		["pick_station", "[2]拣货%dG" % sim.get_building_cost("pick_station"), "pick_icon", "拣货打包站 · 价格 %dG\n并发 %d 工位 · 打包 %.1f 秒/单\n作用：订单必经打包环节，完成后由 AGV 送往出库口" % [sim.get_building_cost("pick_station"), sim.get_building_capacity("pick_station"), sim.get_pick_pack_duration()]],
		["charger", "[3]充电%dG" % sim.get_building_cost("charger"), "charger_icon", "充电桩 · 价格 %dG\n充能速率 %.0f%%/秒 · 单桩 1 台\n作用：AGV 低电自动前往补能，避免耗尽降速" % [sim.get_building_cost("charger"), sim.get_charger_rate()]],
		["conveyor", "[4]传送%dG" % sim.get_building_cost("conveyor"), "conveyor_icon", "定向传送带 · 价格 %dG\n速度 %.2f 格/秒 · 在途容量 %d 件\n作用：连续输送货物，末端支持 AGV 取货；R 旋转方向" % [sim.get_building_cost("conveyor"), sim.get_conveyor_speed(WarehouseGrid.TileType.CONVEYOR), sim.get_building_capacity("conveyor")]],
		["sorter", "[5]分拣%dG" % sim.get_building_cost("sorter"), "sorter_icon", "自动分拣口 · 价格 %dG\n速度 %.2f 格/秒 · 在途容量 %d 件\n作用：按目标自动分流至出库口/拣货站/货架；检视模式左键切换品类侧分" % [sim.get_building_cost("sorter"), sim.get_conveyor_speed(WarehouseGrid.TileType.SORTER), sim.get_building_capacity("sorter")]],
		["", "[6]检视", "ico_info", "检视模式\n作用：悬停查看地块/建筑/机器人属性；左键切换货架筛选、分拣模式或旋转传送带；右键拆除"],
	]
	for td in tool_defs:
		var tkey := str(td[0])
		var btn := Button.new()
		btn.name = "BtnTool_" + (tkey if tkey != "" else "inspect")
		btn.text = str(td[1])
		btn.icon = _ui_tex.get(str(td[2]))
		btn.tooltip_text = str(td[3])
		_apply_button_theme(btn, "grey", Color(0.10, 0.14, 0.20), tkey == "", true)
		btn.pressed.connect(func() -> void: _select_tool(tkey))
		bottom_row.add_child(btn)
		_tool_buttons[tkey] = btn

	_btn_rotate = Button.new()
	_btn_rotate.name = "BtnRotate"
	_btn_rotate.text = "[R]东→"
	_btn_rotate.icon = _ui_tex.get("arrow_blue_e")
	_btn_rotate.tooltip_text = "顺时针旋转传送带/分拣口铺设方向 (R / Q / E)"
	_apply_button_theme(_btn_rotate, "grey", Color(0.10, 0.14, 0.20), false, true)
	_btn_rotate.pressed.connect(_on_rotate_dir)
	bottom_row.add_child(_btn_rotate)

	var vsep := VSeparator.new()
	bottom_row.add_child(vsep)

	# M3-4: 6 JSON-driven AGV Robot Purchase Buttons (2 hotkey groups)
	var agv_hotkeys := {"standard": "B", "fast": "N", "heavy": "V", "shuttle": "Z", "picker": "X", "restocker": "C"}
	var agv_short_labels := {"standard": "标车", "fast": "速车", "heavy": "重车", "shuttle": "穿梭", "picker": "拣臂", "restocker": "堆垛"}
	var agv_btn_colors := {"standard": "yellow", "fast": "blue", "heavy": "green", "shuttle": "blue", "picker": "red", "restocker": "grey"}
	for tid in sim.get_agv_type_order():
		var tcfg := sim.get_agv_type_cfg(tid)
		var hk := str(agv_hotkeys.get(tid, "B"))
		var sname := str(agv_short_labels.get(tid, tcfg.get("short_name", tid)))
		var cost := int(tcfg.get("cost", 100))
		var bcol := str(agv_btn_colors.get(tid, "green"))
		var fcol := Color(0.97, 0.99, 1.0) if bcol == "blue" else Color(0.08, 0.11, 0.14)
		var btn := Button.new()
		btn.name = "BtnBuyAgv_" + tid
		btn.text = "[%s]%s%dG" % [hk, sname, cost]
		btn.icon = _ui_tex.get("agv_" + str(tcfg.get("sprite_key", tid)), _ui_tex.get("agv_icon"))
		btn.tooltip_text = "%s · 价格 %dG\n速度 %.1f 格/秒 · 载重 %d 格 · 电池 %.0f%% · 维护 %dG/周期\n%s\n快捷键 %s 购买" % [
			str(tcfg.get("name", sname)),
			cost,
			float(tcfg.get("speed_cells_per_sec", 3.4)) * sim.get_agv_speed_mult(),
			int(tcfg.get("carry_capacity", 1)),
			float(tcfg.get("battery_max", 100.0)) * sim.get_agv_battery_mult(),
			int(tcfg.get("upkeep_cost", 6)),
			str(tcfg.get("desc", "")),
			hk,
		]
		_apply_button_theme(btn, bcol, fcol, false, true)
		var cap_tid := tid
		btn.pressed.connect(func() -> void: _on_buy_agv(cap_tid))
		bottom_row2.add_child(btn)
		_agv_buy_buttons[tid] = btn

	var vsep2 := VSeparator.new()
	bottom_row2.add_child(vsep2)

	_btn_upgrades = Button.new()
	_btn_upgrades.name = "BtnUpgrades"
	_btn_upgrades.text = "[U]升级"
	_btn_upgrades.icon = _ui_tex.get("ico_upgrade")
	_btn_upgrades.tooltip_text = "打开 / 关闭设备升级与仓储扩建面板 (U)"
	_apply_button_theme(_btn_upgrades, "grey", Color(0.10, 0.14, 0.20), true, true)
	_btn_upgrades.pressed.connect(_on_toggle_upgrades_panel)
	bottom_row2.add_child(_btn_upgrades)

	_btn_tech = Button.new()
	_btn_tech.name = "BtnTech"
	_btn_tech.text = "[K]研发"
	_btn_tech.icon = _ui_tex.get("ico_star")
	_btn_tech.tooltip_text = "打开 / 关闭科技树研发面板 (K)：4 大分支 12 项科技，解锁即时生效"
	_apply_button_theme(_btn_tech, "grey", Color(0.10, 0.14, 0.20), true, true)
	_btn_tech.pressed.connect(_on_toggle_tech_panel)
	bottom_row2.add_child(_btn_tech)

	_btn_ach = Button.new()
	_btn_ach.name = "BtnAchievements"
	_btn_ach.text = "[J]成就"
	_btn_ach.icon = _ui_tex.get("ico_event_win")
	_btn_ach.tooltip_text = "打开 / 关闭成就与里程碑面板 (J)：%d 项成就，达成弹窗并持久记录" % ach.total_count()
	_apply_button_theme(_btn_ach, "grey", Color(0.10, 0.14, 0.20), true, true)
	_btn_ach.pressed.connect(_on_toggle_ach_panel)
	bottom_row2.add_child(_btn_ach)

	_btn_stats = Button.new()
	_btn_stats.name = "BtnStats"
	_btn_stats.text = "[T]统计"
	_btn_stats.icon = _ui_tex.get("ico_stats")
	_btn_stats.tooltip_text = "打开 / 关闭运营统计与账本面板 (T)"
	_apply_button_theme(_btn_stats, "grey", Color(0.10, 0.14, 0.20), true, true)
	_btn_stats.pressed.connect(_on_toggle_stats_panel)
	bottom_row2.add_child(_btn_stats)

	_btn_heatmap = Button.new()
	_btn_heatmap.name = "BtnHeatmap"
	_btn_heatmap.text = "[H]热力"
	_btn_heatmap.icon = _ui_tex.get("ico_list")
	_btn_heatmap.tooltip_text = "切换仓储通道交通热力视图 (H)"
	_apply_button_theme(_btn_heatmap, "grey", Color(0.10, 0.14, 0.20), true, true)
	_btn_heatmap.pressed.connect(_on_toggle_heatmap)
	bottom_row2.add_child(_btn_heatmap)

	# --- FLOATING HOVER COST & REASON TOOLTIP ---
	_hover_tooltip = PanelContainer.new()
	_hover_tooltip.name = "HoverTooltip"
	_hover_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_tooltip.visible = false
	_hover_tooltip.add_theme_stylebox_override(
		"panel",
		_make_flat_style(Color(0.08, 0.11, 0.17, 0.94), Color(0.34, 0.56, 0.78, 0.92), 6, 10, 6)
	)
	_hud_root.add_child(_hover_tooltip)

	var tt_box := VBoxContainer.new()
	tt_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tt_box.add_theme_constant_override("separation", 2)
	_hover_tooltip.add_child(tt_box)

	_hover_title_lbl = Label.new()
	_hover_title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_title_lbl.add_theme_font_size_override("font_size", 13)
	_hover_title_lbl.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
	tt_box.add_child(_hover_title_lbl)

	_hover_detail_lbl = Label.new()
	_hover_detail_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_detail_lbl.add_theme_font_size_override("font_size", 12)
	tt_box.add_child(_hover_detail_lbl)

	_hover_hint_lbl = Label.new()
	_hover_hint_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_hint_lbl.add_theme_font_size_override("font_size", 11)
	_hover_hint_lbl.add_theme_color_override("font_color", Color(0.70, 0.78, 0.88))
	tt_box.add_child(_hover_hint_lbl)

	# --- TOAST ---
	_toast_panel = PanelContainer.new()
	_toast_panel.anchor_left = 0.5
	_toast_panel.anchor_right = 0.5
	_toast_panel.anchor_top = 1.0
	_toast_panel.anchor_bottom = 1.0
	_toast_panel.offset_left = -180
	_toast_panel.offset_right = 180
	_toast_panel.offset_top = -98
	_toast_panel.offset_bottom = -66
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.add_theme_stylebox_override(
		"panel",
		_make_flat_style(Color(0.10, 0.14, 0.21, 0.94), Color(0.98, 0.78, 0.28, 0.90), 8, 12, 4)
	)
	_toast_panel.visible = false
	_hud_root.add_child(_toast_panel)

	_toast_label = Label.new()
	_toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.add_theme_font_size_override("font_size", 14)
	_toast_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.42))
	_toast_panel.add_child(_toast_label)

	# --- PEAK PROMOTION / RANDOM EVENT BANNER (M2-6) ---
	_event_panel = PanelContainer.new()
	_event_panel.name = "EventBanner"
	_event_panel.anchor_left = 0.5
	_event_panel.anchor_right = 0.5
	_event_panel.anchor_top = 0.0
	_event_panel.anchor_bottom = 0.0
	_event_panel.offset_left = -255
	_event_panel.offset_right = 175
	_event_panel.offset_top = TOP_BAR_H + 8
	_event_panel.offset_bottom = TOP_BAR_H + 62
	_event_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_event_panel.visible = false
	_event_panel.add_theme_stylebox_override(
		"panel",
		_make_flat_style(Color(0.16, 0.11, 0.06, 0.95), Color(0.99, 0.62, 0.20, 0.96), 8, 12, 6)
	)
	_hud_root.add_child(_event_panel)

	var ev_vbox := VBoxContainer.new()
	ev_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ev_vbox.add_theme_constant_override("separation", 3)
	_event_panel.add_child(ev_vbox)

	var ev_row := HBoxContainer.new()
	ev_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ev_row.add_theme_constant_override("separation", 7)
	ev_vbox.add_child(ev_row)

	_event_icon = _make_icon_rect(_ui_tex.get("ico_rush"), 20, Color(1.0, 0.78, 0.28))
	ev_row.add_child(_event_icon)

	_event_title_lbl = Label.new()
	_event_title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_event_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_event_title_lbl.add_theme_font_size_override("font_size", 13)
	_event_title_lbl.add_theme_color_override("font_color", Color(1.0, 0.92, 0.66))
	ev_row.add_child(_event_title_lbl)

	_event_detail_lbl = Label.new()
	_event_detail_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_event_detail_lbl.add_theme_font_size_override("font_size", 11)
	_event_detail_lbl.add_theme_color_override("font_color", Color(0.92, 0.95, 0.98))
	ev_vbox.add_child(_event_detail_lbl)

	_event_bar = ProgressBar.new()
	_event_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_event_bar.min_value = 0.0
	_event_bar.max_value = 1.0
	_event_bar.value = 1.0
	_event_bar.show_percentage = false
	_event_bar.custom_minimum_size = Vector2(0, 5)
	_event_bar.add_theme_stylebox_override("background", _make_flat_style(Color(0.08, 0.10, 0.14), Color(0.26, 0.30, 0.36), 3, 0, 0))
	_event_bar.add_theme_stylebox_override("fill", _make_flat_style(Color(0.99, 0.66, 0.22), Color(1.0, 0.84, 0.42), 3, 0, 0))
	ev_vbox.add_child(_event_bar)

	# --- LOW BATTERY / CRITICAL ALERT BANNER (M1-5) ---
	_alert_panel = PanelContainer.new()
	_alert_panel.name = "AlertBanner"
	_alert_panel.anchor_left = 0.5
	_alert_panel.anchor_right = 0.5
	_alert_panel.anchor_top = 0.0
	_alert_panel.anchor_bottom = 0.0
	_alert_panel.offset_left = -240
	_alert_panel.offset_right = 240
	_alert_panel.offset_top = TOP_BAR_H + 8
	_alert_panel.offset_bottom = TOP_BAR_H + 42
	_alert_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_alert_panel.add_theme_stylebox_override(
		"panel",
		_make_flat_style(Color(0.24, 0.07, 0.09, 0.96), Color(0.99, 0.34, 0.36, 0.96), 8, 12, 5)
	)
	_alert_panel.visible = false
	_hud_root.add_child(_alert_panel)

	var alert_row := HBoxContainer.new()
	alert_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	alert_row.alignment = BoxContainer.ALIGNMENT_CENTER
	alert_row.add_theme_constant_override("separation", 8)
	_alert_panel.add_child(alert_row)
	alert_row.add_child(_make_icon_rect(_ui_tex.get("ico_warning"), 18, Color(1.0, 0.42, 0.42)))

	_alert_label = Label.new()
	_alert_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_alert_label.add_theme_font_size_override("font_size", 13)
	_alert_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.88))
	alert_row.add_child(_alert_label)

	# --- GAME OVER MODAL OVERLAY ---
	_gameover_overlay = ColorRect.new()
	_gameover_overlay.name = "GameOverOverlay"
	_gameover_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_gameover_overlay.color = Color(0.03, 0.04, 0.07, 0.72)
	_gameover_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_gameover_overlay.visible = false
	_hud_root.add_child(_gameover_overlay)

	var go_panel := PanelContainer.new()
	go_panel.anchor_left = 0.5
	go_panel.anchor_right = 0.5
	go_panel.anchor_top = 0.5
	go_panel.anchor_bottom = 0.5
	go_panel.offset_left = -240
	go_panel.offset_right = 240
	go_panel.offset_top = -152
	go_panel.offset_bottom = 152
	go_panel.add_theme_stylebox_override(
		"panel",
		_make_tex_style(_ui_tex.get("panel_flat"), Color(0.14, 0.11, 0.16, 0.98), 16, 16, 16, 16, 22, 18)
	)
	_gameover_overlay.add_child(go_panel)

	var go_box := VBoxContainer.new()
	go_box.add_theme_constant_override("separation", 12)
	go_box.alignment = BoxContainer.ALIGNMENT_CENTER
	go_panel.add_child(go_box)

	var go_hdr := HBoxContainer.new()
	go_hdr.alignment = BoxContainer.ALIGNMENT_CENTER
	go_hdr.add_theme_constant_override("separation", 8)
	go_box.add_child(go_hdr)
	go_hdr.add_child(_make_icon_rect(_ui_tex.get("ico_warning"), 24, Color(0.98, 0.38, 0.40)))

	_gameover_title_label = Label.new()
	_gameover_title_label.text = "班次失败 · 游戏结束"
	_gameover_title_label.add_theme_font_size_override("font_size", 20)
	_gameover_title_label.add_theme_color_override("font_color", Color(0.99, 0.44, 0.44))
	go_hdr.add_child(_gameover_title_label)

	_gameover_reason_label = Label.new()
	_gameover_reason_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gameover_reason_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	_gameover_reason_label.add_theme_font_size_override("font_size", 14)
	_gameover_reason_label.add_theme_color_override("font_color", Color(0.95, 0.88, 0.88))
	go_box.add_child(_gameover_reason_label)

	_gameover_stats_label = Label.new()
	_gameover_stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gameover_stats_label.add_theme_font_size_override("font_size", 13)
	_gameover_stats_label.add_theme_color_override("font_color", Color(0.76, 0.86, 0.96))
	go_box.add_child(_gameover_stats_label)

	var go_btn := Button.new()
	go_btn.name = "BtnGameOverRestart"
	go_btn.text = "重新开始班次 (R)"
	go_btn.icon = _ui_tex.get("ico_restart")
	_apply_button_theme(go_btn, "green")
	go_btn.pressed.connect(_on_restart)
	go_box.add_child(go_btn)

	var go_mode_btn := Button.new()
	go_mode_btn.name = "BtnGameOverMode"
	go_mode_btn.text = "切换游戏模式 (P)"
	go_mode_btn.icon = _ui_tex.get("ico_list")
	_apply_button_theme(go_mode_btn, "blue", Color(0.97, 0.99, 1.0))
	go_mode_btn.pressed.connect(_on_toggle_mode_panel)
	go_box.add_child(go_mode_btn)

	var go_load_btn := Button.new()
	go_load_btn.name = "BtnGameOverLoad"
	go_load_btn.text = "读取存档 (S)"
	go_load_btn.icon = _ui_tex.get("ico_check")
	_apply_button_theme(go_load_btn, "grey", Color(0.10, 0.14, 0.20))
	go_load_btn.pressed.connect(_on_manual_load)
	go_box.add_child(go_load_btn)

	# --- ACHIEVEMENT UNLOCK POPUP (M3-2, auto-hide, drawn above all HUD) ---
	_ach_popup = PanelContainer.new()
	_ach_popup.name = "AchievementPopup"
	_ach_popup.anchor_left = 0.5
	_ach_popup.anchor_right = 0.5
	_ach_popup.anchor_top = 0.0
	_ach_popup.anchor_bottom = 0.0
	_ach_popup.offset_left = -218
	_ach_popup.offset_right = 218
	_ach_popup.offset_top = TOP_BAR_H + 14
	_ach_popup.offset_bottom = TOP_BAR_H + 92
	_ach_popup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ach_popup.visible = false
	_ach_popup.add_theme_stylebox_override(
		"panel",
		_make_flat_style(Color(0.16, 0.12, 0.04, 0.97), Color(0.99, 0.78, 0.26, 0.98), 10, 14, 8)
	)
	_hud_root.add_child(_ach_popup)

	var ach_pop_row := HBoxContainer.new()
	ach_pop_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ach_pop_row.add_theme_constant_override("separation", 10)
	_ach_popup.add_child(ach_pop_row)
	ach_pop_row.add_child(_make_icon_rect(_ui_tex.get("ico_event_win"), 40, Color(1.0, 0.86, 0.36)))

	var ach_pop_info := VBoxContainer.new()
	ach_pop_info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ach_pop_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ach_pop_info.add_theme_constant_override("separation", 2)
	ach_pop_row.add_child(ach_pop_info)

	_ach_popup_name = Label.new()
	_ach_popup_name.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ach_popup_name.add_theme_font_size_override("font_size", 15)
	_ach_popup_name.add_theme_color_override("font_color", Color(1.0, 0.90, 0.52))
	ach_pop_info.add_child(_ach_popup_name)

	_ach_popup_desc = Label.new()
	_ach_popup_desc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ach_popup_desc.add_theme_font_size_override("font_size", 11)
	_ach_popup_desc.add_theme_color_override("font_color", Color(0.94, 0.92, 0.84))
	ach_pop_info.add_child(_ach_popup_desc)

	# --- GAME MODE SELECT MODAL (M3-3, toggle with P) ---
	_mode_overlay = ColorRect.new()
	_mode_overlay.name = "ModeOverlay"
	_mode_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_mode_overlay.color = Color(0.03, 0.04, 0.07, 0.78)
	_mode_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_mode_overlay.visible = false
	_hud_root.add_child(_mode_overlay)

	var mode_card := PanelContainer.new()
	mode_card.name = "ModeCard"
	mode_card.anchor_left = 0.5
	mode_card.anchor_right = 0.5
	mode_card.anchor_top = 0.5
	mode_card.anchor_bottom = 0.5
	mode_card.offset_left = -292
	mode_card.offset_right = 292
	mode_card.offset_top = -222
	mode_card.offset_bottom = 222
	mode_card.add_theme_stylebox_override(
		"panel",
		_make_tex_style(_ui_tex.get("panel_flat"), Color(0.10, 0.14, 0.21, 0.98), 16, 16, 16, 16, 20, 16)
	)
	_mode_overlay.add_child(mode_card)

	var mode_outer := VBoxContainer.new()
	mode_outer.add_theme_constant_override("separation", 8)
	mode_card.add_child(mode_outer)

	var mode_hdr := HBoxContainer.new()
	mode_hdr.add_theme_constant_override("separation", 7)
	mode_outer.add_child(mode_hdr)
	mode_hdr.add_child(_make_icon_rect(_ui_tex.get("ico_list"), 20, Color(0.56, 0.86, 1.0)))

	var mode_title := Label.new()
	mode_title.text = "选择游戏模式 (P)"
	mode_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mode_title.add_theme_font_size_override("font_size", 17)
	mode_title.add_theme_color_override("font_color", Color(0.86, 0.94, 1.0))
	mode_hdr.add_child(mode_title)

	var btn_close_mode := Button.new()
	btn_close_mode.text = "×"
	_apply_button_theme(btn_close_mode, "grey")
	btn_close_mode.custom_minimum_size = Vector2(30, 26)
	btn_close_mode.pressed.connect(_on_toggle_mode_panel)
	mode_hdr.add_child(btn_close_mode)

	var mode_sub := Label.new()
	mode_sub.text = "切换模式会重置当前班次；订单密度与复杂度随营业天数自动提升。"
	mode_sub.add_theme_font_size_override("font_size", 11)
	mode_sub.add_theme_color_override("font_color", Color(0.68, 0.80, 0.92))
	mode_outer.add_child(mode_sub)

	_mode_list_box = VBoxContainer.new()
	_mode_list_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_mode_list_box.add_theme_constant_override("separation", 8)
	mode_outer.add_child(_mode_list_box)
	_rebuild_mode_rows()

	# --- SAVE / LOAD PANEL (M3-7, toggle with S) ---
	_save_panel = PanelContainer.new()
	_save_panel.name = "SavePanel"
	_save_panel.anchor_left = 1.0
	_save_panel.anchor_right = 1.0
	_save_panel.anchor_top = 1.0
	_save_panel.anchor_bottom = 1.0
	_save_panel.offset_left = -340
	_save_panel.offset_right = -10
	_save_panel.offset_top = -(BOTTOM_BAR_H + 194)
	_save_panel.offset_bottom = -(BOTTOM_BAR_H + 6)
	_save_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_save_panel.visible = false
	_save_panel.add_theme_stylebox_override(
		"panel",
		_make_tex_style(_ui_tex.get("panel_flat"), Color(0.09, 0.13, 0.20, 0.96), 14, 14, 14, 14, 12, 10)
	)
	_hud_root.add_child(_save_panel)

	var save_outer := VBoxContainer.new()
	save_outer.add_theme_constant_override("separation", 6)
	_save_panel.add_child(save_outer)

	var save_hdr := HBoxContainer.new()
	save_hdr.add_theme_constant_override("separation", 6)
	save_outer.add_child(save_hdr)
	save_hdr.add_child(_make_icon_rect(_ui_tex.get("ico_check"), 18, Color(0.52, 0.94, 0.68)))

	var save_title := Label.new()
	save_title.text = "存档与读档 (S)"
	save_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_title.add_theme_font_size_override("font_size", 14)
	save_title.add_theme_color_override("font_color", Color(0.78, 0.94, 0.88))
	save_hdr.add_child(save_title)

	var btn_close_save := Button.new()
	btn_close_save.text = "×"
	_apply_button_theme(btn_close_save, "grey")
	btn_close_save.custom_minimum_size = Vector2(28, 24)
	btn_close_save.pressed.connect(_on_toggle_save_panel)
	save_hdr.add_child(btn_close_save)

	_save_status_lbl = Label.new()
	_save_status_lbl.text = "尚未存档"
	_save_status_lbl.add_theme_font_size_override("font_size", 11)
	_save_status_lbl.add_theme_color_override("font_color", Color(0.72, 0.84, 0.92))
	_save_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
	save_outer.add_child(_save_status_lbl)

	var save_btn_row := HBoxContainer.new()
	save_btn_row.add_theme_constant_override("separation", 6)
	save_outer.add_child(save_btn_row)

	var btn_manual_save := Button.new()
	btn_manual_save.name = "BtnManualSave"
	btn_manual_save.text = "手动存档"
	btn_manual_save.icon = _ui_tex.get("ico_check")
	btn_manual_save.tooltip_text = "把当前网格、库存、机器人、订单、科技与账本写入 user:// 存档"
	_apply_button_theme(btn_manual_save, "green", Color(0.97, 0.99, 1.0))
	btn_manual_save.pressed.connect(_on_manual_save)
	save_btn_row.add_child(btn_manual_save)

	var btn_manual_load := Button.new()
	btn_manual_load.name = "BtnManualLoad"
	btn_manual_load.text = "读取存档"
	btn_manual_load.icon = _ui_tex.get("ico_restart")
	btn_manual_load.tooltip_text = "读取 user:// 存档并完整恢复对局（损坏存档会安全忽略）"
	_apply_button_theme(btn_manual_load, "blue", Color(0.97, 0.99, 1.0))
	btn_manual_load.pressed.connect(_on_manual_load)
	save_btn_row.add_child(btn_manual_load)

	_btn_auto_save = Button.new()
	_btn_auto_save.name = "BtnAutoSave"
	_btn_auto_save.text = "自动存档：开"
	_apply_button_theme(_btn_auto_save, "green", Color(0.97, 0.99, 1.0), true, true)
	_btn_auto_save.pressed.connect(_on_toggle_auto_save)
	save_outer.add_child(_btn_auto_save)

	var save_hint := Label.new()
	save_hint.text = "Web 端写入 IndexedDB，刷新页面自动读回。"
	save_hint.add_theme_font_size_override("font_size", 10)
	save_hint.add_theme_color_override("font_color", Color(0.62, 0.74, 0.86))
	save_hint.autowrap_mode = TextServer.AUTOWRAP_WORD
	save_outer.add_child(save_hint)
	_refresh_save_panel()


func _refresh_tool_buttons() -> void:
	for tkey in _tool_buttons.keys():
		var btn: Button = _tool_buttons[tkey]
		var is_inspect := str(tkey) == ""
		if str(tkey) == _selected_tool:
			_apply_button_theme(btn, "blue", Color(0.97, 0.99, 1.0), is_inspect, true)
		else:
			_apply_button_theme(btn, "grey", Color(0.10, 0.14, 0.20), is_inspect, true)
	_refresh_rotate_button()


func _refresh_speed_buttons() -> void:
	if _btn_speed_1x == null or _btn_speed_2x == null:
		return
	var is_fast := sim.sim_speed >= 1.5
	if is_fast:
		_apply_button_theme(_btn_speed_1x, "grey", Color(0.10, 0.14, 0.20))
		_apply_button_theme(_btn_speed_2x, "yellow", Color(0.12, 0.10, 0.04))
	else:
		_apply_button_theme(_btn_speed_1x, "blue", Color(0.97, 0.99, 1.0))
		_apply_button_theme(_btn_speed_2x, "grey", Color(0.10, 0.14, 0.20))
	if _pause_speed_btn != null:
		_pause_speed_btn.text = "倍速：2x" if is_fast else "倍速：1x"


func _refresh_mute_button() -> void:
	if _btn_mute == null:
		return
	_btn_mute.icon = _ui_tex.get("ico_audio_off") if sfx.muted else _ui_tex.get("ico_audio_on")
	_apply_button_theme(_btn_mute, "yellow" if sfx.muted else "grey")
	_btn_mute.custom_minimum_size = Vector2(38, 34)


func _on_volume_changed(value: float) -> void:
	sfx.set_volume(value / 100.0)
	sfx.save_settings()
	_refresh_volume_label()


func _refresh_volume_label() -> void:
	if _volume_lbl != null:
		_volume_lbl.text = "%d%%" % sfx.volume_pct()
	if _volume_slider != null and not is_equal_approx(float(_volume_slider.value), float(sfx.volume_pct())):
		_volume_slider.set_value_no_signal(float(sfx.volume_pct()))


func _get_order_type_icon(otype: String) -> Texture2D:
	if sim != null:
		var cfg := sim.get_order_type_cfg(otype)
		var icon_key := str(cfg.get("icon", ""))
		if icon_key != "" and _ui_tex.has(icon_key):
			return _ui_tex[icon_key]
	match otype:
		"express":
			return _ui_tex.get("ico_rush")
		"bulk":
			return _ui_tex.get("ico_bulk")
		"fragile":
			return _ui_tex.get("ico_star")
		"vip":
			return _ui_tex.get("ico_vip")
		"night":
			return _ui_tex.get("ico_night")
		"return":
			return _ui_tex.get("ico_return")
		"transfer":
			return _ui_tex.get("ico_transfer")
		_:
			return _ui_tex.get("ico_list")


func _rebuild_upgrade_panel_rows() -> void:
	if _upgrade_list_box == null:
		return
	for child in _upgrade_list_box.get_children():
		child.queue_free()
	_upgrade_rows.clear()
	_expansion_rows.clear()

	var eq_hdr := Label.new()
	eq_hdr.text = "设备性能升级"
	eq_hdr.add_theme_font_size_override("font_size", 12)
	eq_hdr.add_theme_color_override("font_color", Color(0.56, 0.88, 1.0))
	_upgrade_list_box.add_child(eq_hdr)

	for uid in sim.get_upgrade_order():
		var ucfg := sim.get_upgrade_cfg(uid)
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", _make_flat_style(Color(0.12, 0.17, 0.25, 0.94), Color(0.28, 0.42, 0.58, 0.85), 6, 8, 6))
		_upgrade_list_box.add_child(card)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		card.add_child(row)

		var ico_key := str(ucfg.get("icon", "ico_upgrade"))
		var ico_tex: Texture2D = _ui_tex.get(ico_key, _ui_tex.get("ico_upgrade"))
		row.add_child(_make_icon_rect(ico_tex, 24, Color.WHITE))

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 2)
		row.add_child(info)

		var lvl_lbl := Label.new()
		lvl_lbl.add_theme_font_size_override("font_size", 12)
		lvl_lbl.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
		info.add_child(lvl_lbl)

		var eff_lbl := Label.new()
		eff_lbl.add_theme_font_size_override("font_size", 11)
		eff_lbl.add_theme_color_override("font_color", Color(0.68, 0.86, 0.96))
		info.add_child(eff_lbl)

		var btn := Button.new()
		btn.name = "BtnUpgrade_" + uid
		btn.tooltip_text = str(ucfg.get("desc", ""))
		_apply_button_theme(btn, "green", Color(0.06, 0.12, 0.08), true, true)
		btn.custom_minimum_size = Vector2(74, 30)
		var cap_uid := uid
		btn.pressed.connect(func() -> void: _on_buy_upgrade(cap_uid))
		row.add_child(btn)

		_upgrade_rows[uid] = {"lvl_lbl": lvl_lbl, "eff_lbl": eff_lbl, "btn": btn}

	var sep := HSeparator.new()
	_upgrade_list_box.add_child(sep)

	var exp_hdr := Label.new()
	exp_hdr.text = "相邻仓储扩建区"
	exp_hdr.add_theme_font_size_override("font_size", 12)
	exp_hdr.add_theme_color_override("font_color", Color(0.98, 0.84, 0.42))
	_upgrade_list_box.add_child(exp_hdr)

	for z in sim.expansion_zones:
		var zid := str(z["id"])
		var r: Rect2i = z["rect"]
		var area := r.size.x * r.size.y
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", _make_flat_style(Color(0.13, 0.16, 0.23, 0.94), Color(0.46, 0.42, 0.24, 0.85), 6, 8, 6))
		_upgrade_list_box.add_child(card)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		card.add_child(row)

		var ico := _make_icon_rect(_ui_tex.get("ico_locked"), 22, Color(0.98, 0.82, 0.34))
		row.add_child(ico)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 2)
		row.add_child(info)

		var title_lbl := Label.new()
		title_lbl.text = "%s（%d格）" % [str(z["name"]), area]
		title_lbl.add_theme_font_size_override("font_size", 12)
		title_lbl.add_theme_color_override("font_color", Color(0.96, 0.94, 0.84))
		info.add_child(title_lbl)

		var info_lbl := Label.new()
		info_lbl.add_theme_font_size_override("font_size", 11)
		info_lbl.add_theme_color_override("font_color", Color(0.74, 0.84, 0.92))
		info.add_child(info_lbl)

		var btn := Button.new()
		btn.name = "BtnExpand_" + zid
		btn.tooltip_text = str(z.get("desc", ""))
		_apply_button_theme(btn, "yellow", Color(0.12, 0.10, 0.04), true, true)
		btn.custom_minimum_size = Vector2(74, 30)
		var cap_zid := zid
		btn.pressed.connect(func() -> void: _on_unlock_expansion(cap_zid))
		row.add_child(btn)

		_expansion_rows[zid] = {"info_lbl": info_lbl, "btn": btn, "ico": ico}

	_refresh_upgrade_panel()


func _refresh_upgrade_panel() -> void:
	for uid in _upgrade_rows.keys():
		var row_ref: Dictionary = _upgrade_rows[uid]
		var ucfg := sim.get_upgrade_cfg(str(uid))
		var lv := sim.get_upgrade_level(str(uid))
		var max_lv := sim.get_upgrade_max_level(str(uid))
		var cost := sim.get_upgrade_next_cost(str(uid))
		(row_ref["lvl_lbl"] as Label).text = "%s  Lv.%d/%d" % [str(ucfg.get("short_name", uid)), lv, max_lv]
		(row_ref["eff_lbl"] as Label).text = sim.get_upgrade_effect_summary(str(uid))
		var btn: Button = row_ref["btn"]
		if lv >= max_lv:
			btn.text = "已满级"
			btn.disabled = true
		else:
			btn.text = "%dG" % cost
			btn.disabled = (sim.gold < cost) or sim.game_over

	for z in sim.expansion_zones:
		var zid := str(z["id"])
		if not _expansion_rows.has(zid):
			continue
		var row_ref: Dictionary = _expansion_rows[zid]
		var unlocked := bool(z.get("unlocked", false))
		var cost := int(z.get("cost", 180))
		cost = sim.get_expansion_cost(zid) if not unlocked else cost
		var ico: TextureRect = row_ref["ico"]
		var btn: Button = row_ref["btn"]
		if unlocked:
			ico.texture = _ui_tex.get("ico_unlocked")
			ico.modulate = Color(0.36, 0.96, 0.62)
			(row_ref["info_lbl"] as Label).text = "已解锁 · 可自由建造与通行"
			btn.text = "已解锁"
			btn.disabled = true
		else:
			ico.texture = _ui_tex.get("ico_locked")
			ico.modulate = Color(0.98, 0.82, 0.34)
			(row_ref["info_lbl"] as Label).text = str(z.get("desc", "扩建可建仓储区域"))
			btn.text = "解锁%dG" % cost
			btn.disabled = (sim.gold < cost) or sim.game_over


func _rebuild_tech_panel_rows() -> void:
	if _tech_list_box == null:
		return
	for child in _tech_list_box.get_children():
		child.queue_free()
	_tech_rows.clear()

	for b in sim.get_tech_branches():
		var bid := str(b.get("id", ""))
		var bcol := Color.from_string(str(b.get("color", "#38bdf8")), Color(0.35, 0.85, 1.0))
		var hdr := Label.new()
		hdr.text = "%s · %s" % [str(b.get("name", bid)), str(b.get("desc", ""))]
		hdr.add_theme_font_size_override("font_size", 12)
		hdr.add_theme_color_override("font_color", bcol)
		_tech_list_box.add_child(hdr)

		for tid in sim.get_branch_tech_ids(bid):
			var t: Dictionary = sim.get_tech_entry(tid)
			var card := PanelContainer.new()
			card.add_theme_stylebox_override("panel", _make_flat_style(Color(0.12, 0.17, 0.25, 0.94), Color(0.30, 0.38, 0.52, 0.85), 6, 7, 5))
			_tech_list_box.add_child(card)

			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 7)
			card.add_child(row)

			var ico_tex: Texture2D = _ui_tex.get(str(b.get("icon", "ico_star")), _ui_tex.get("ico_star"))
			row.add_child(_make_icon_rect(ico_tex, 22, Color.WHITE))

			var info := VBoxContainer.new()
			info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			info.add_theme_constant_override("separation", 1)
			row.add_child(info)

			var name_lbl := Label.new()
			name_lbl.text = str(t.get("name", tid))
			name_lbl.add_theme_font_size_override("font_size", 12)
			name_lbl.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
			info.add_child(name_lbl)

			var desc_lbl := Label.new()
			desc_lbl.text = str(t.get("desc", ""))
			desc_lbl.add_theme_font_size_override("font_size", 10)
			desc_lbl.add_theme_color_override("font_color", Color(0.66, 0.82, 0.94))
			desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			info.add_child(desc_lbl)

			var btn := Button.new()
			btn.name = "BtnTech_" + tid
			btn.custom_minimum_size = Vector2(76, 30)
			_apply_button_theme(btn, "blue", Color(0.97, 0.99, 1.0), true, true)
			var cap_tid := tid
			btn.pressed.connect(func() -> void: _on_research_tech(cap_tid))
			row.add_child(btn)

			_tech_rows[tid] = {"desc_lbl": desc_lbl, "btn": btn}

	_refresh_tech_panel()


func _refresh_tech_panel() -> void:
	for tid in _tech_rows.keys():
		var ref: Dictionary = _tech_rows[tid]
		var t: Dictionary = sim.get_tech_entry(str(tid))
		var btn: Button = ref["btn"]
		var desc_lbl: Label = ref["desc_lbl"]
		if sim.is_tech_unlocked(str(tid)):
			btn.text = "已研发"
			btn.disabled = true
			btn.tooltip_text = str(t.get("desc", ""))
			desc_lbl.add_theme_color_override("font_color", Color(0.40, 0.92, 0.64))
		else:
			var req := str(t.get("requires", ""))
			var cost := int(t.get("cost", 0))
			if req != "" and not sim.is_tech_unlocked(req):
				var rname := str(sim.get_tech_entry(req).get("name", req))
				btn.text = "需前置"
				btn.disabled = true
				btn.tooltip_text = "需先研发「%s」" % rname
			else:
				btn.text = "%dG" % cost
				btn.disabled = (sim.gold < cost) or sim.game_over
				btn.tooltip_text = "%s（%dG）" % [str(t.get("desc", "")), cost]


func _rebuild_ach_panel_rows() -> void:
	if _ach_list_box == null or ach == null:
		return
	for child in _ach_list_box.get_children():
		child.queue_free()
	_ach_rows.clear()

	for c in ach.categories:
		var cid := str(c.get("id", ""))
		var cat_items := ach.get_items_in_category(cid)
		if cat_items.is_empty():
			continue
		var ccol := Color.from_string(str(c.get("color", "#fbbf24")), Color(0.98, 0.84, 0.42))

		var cat_hdr := HBoxContainer.new()
		cat_hdr.add_theme_constant_override("separation", 5)
		_ach_list_box.add_child(cat_hdr)
		var cat_ico: Texture2D = _ui_tex.get(str(c.get("icon", "ico_star")), _ui_tex.get("ico_star"))
		cat_hdr.add_child(_make_icon_rect(cat_ico, 15, ccol))
		var cat_lbl := Label.new()
		cat_lbl.text = "%s · %s" % [str(c.get("name", cid)), str(c.get("desc", ""))]
		cat_lbl.add_theme_font_size_override("font_size", 12)
		cat_lbl.add_theme_color_override("font_color", ccol)
		cat_hdr.add_child(cat_lbl)

		for it in cat_items:
			var aid := str(it.get("id", ""))
			var card := PanelContainer.new()
			card.add_theme_stylebox_override("panel", _make_flat_style(Color(0.12, 0.17, 0.25, 0.94), Color(0.30, 0.38, 0.52, 0.85), 6, 7, 5))
			_ach_list_box.add_child(card)

			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 7)
			card.add_child(row)

			var ico_tex: Texture2D = _ui_tex.get(str(it.get("icon", "ico_star")), _ui_tex.get("ico_star"))
			row.add_child(_make_icon_rect(ico_tex, 22, Color.WHITE))

			var info := VBoxContainer.new()
			info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			info.add_theme_constant_override("separation", 1)
			row.add_child(info)

			var name_lbl := Label.new()
			name_lbl.text = str(it.get("name", aid))
			name_lbl.add_theme_font_size_override("font_size", 12)
			name_lbl.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
			info.add_child(name_lbl)

			var desc_lbl := Label.new()
			desc_lbl.text = str(it.get("desc", ""))
			desc_lbl.add_theme_font_size_override("font_size", 10)
			desc_lbl.add_theme_color_override("font_color", Color(0.66, 0.82, 0.94))
			desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			info.add_child(desc_lbl)

			var right := VBoxContainer.new()
			right.custom_minimum_size = Vector2(66, 0)
			right.alignment = BoxContainer.ALIGNMENT_CENTER
			right.add_theme_constant_override("separation", 3)
			row.add_child(right)

			var status_lbl := Label.new()
			status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			status_lbl.add_theme_font_size_override("font_size", 10)
			status_lbl.add_theme_color_override("font_color", Color(0.70, 0.78, 0.88))
			right.add_child(status_lbl)

			var bar := ProgressBar.new()
			bar.min_value = 0.0
			bar.max_value = 1.0
			bar.value = 0.0
			bar.show_percentage = false
			bar.custom_minimum_size = Vector2(66, 6)
			bar.add_theme_stylebox_override("background", _make_flat_style(Color(0.08, 0.10, 0.14), Color(0.26, 0.30, 0.36), 3, 0, 0))
			bar.add_theme_stylebox_override("fill", _make_flat_style(ccol, ccol.lightened(0.25), 3, 0, 0))
			right.add_child(bar)

			_ach_rows[aid] = {"item": it, "name": name_lbl, "status": status_lbl, "bar": bar, "color": ccol}

	_refresh_ach_panel()


func _refresh_ach_panel() -> void:
	if ach == null:
		return
	if _ach_header_lbl != null:
		_ach_header_lbl.text = "成就与里程碑 %d/%d (J)" % [ach.unlocked_count(), ach.total_count()]
	if _ach_rows.is_empty():
		return
	var values := sim.get_achievement_values()
	for aid in _ach_rows.keys():
		var ref: Dictionary = _ach_rows[aid]
		var item: Dictionary = ref["item"]
		var p := ach.get_progress(item, values)
		var status_lbl: Label = ref["status"]
		var name_lbl: Label = ref["name"]
		var bar: ProgressBar = ref["bar"]
		var col: Color = ref["color"]
		bar.value = float(p["pct"])
		if bool(p["done"]):
			status_lbl.text = "已达成"
			status_lbl.tooltip_text = ach.get_unlock_date(str(aid))
			status_lbl.add_theme_color_override("font_color", Color(0.42, 0.94, 0.62))
			name_lbl.add_theme_color_override("font_color", Color(0.56, 0.96, 0.70))
			bar.add_theme_stylebox_override("fill", _make_flat_style(Color(0.20, 0.72, 0.42), Color(0.40, 0.95, 0.62), 3, 0, 0))
		else:
			status_lbl.text = "%d/%d%s" % [int(p["current"]), int(p["target"]), str(item.get("unit", ""))]
			status_lbl.tooltip_text = str(item.get("desc", ""))
			status_lbl.add_theme_color_override("font_color", Color(0.70, 0.78, 0.88))
			name_lbl.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
			bar.add_theme_stylebox_override("fill", _make_flat_style(col, col.lightened(0.25), 3, 0, 0))


func _refresh_event_banner() -> void:
	if _event_panel == null:
		return
	var ev := sim.get_event_status()
	var st := str(ev["state"])
	if st == "idle":
		_event_panel.visible = false
		if _alert_panel != null:
			_alert_panel.offset_top = TOP_BAR_H + 8
			_alert_panel.offset_bottom = TOP_BAR_H + 42
		return

	var cfg: Dictionary = ev["cfg"]
	var ev_col := Color.from_string(str(cfg.get("color", "#f97316")), Color.ORANGE)
	var ev_name := str(cfg.get("name", "随机工况"))
	var timer := float(ev["timer"])
	var dur := maxf(1.0, float(ev["duration"]))
	var ico_key := str(cfg.get("icon", "ico_rush"))
	_event_icon.texture = _ui_tex.get(ico_key, _ui_tex.get("ico_rush"))
	_event_icon.modulate = ev_col.lightened(0.25)

	if st == "preview":
		_event_panel.add_theme_stylebox_override(
			"panel",
			_make_flat_style(Color(0.11, 0.14, 0.22, 0.95), ev_col, 8, 12, 6)
		)
		_event_title_lbl.text = "[预告] 即将触发：%s（%.0f秒后）" % [ev_name, ceilf(timer)]
		_event_title_lbl.add_theme_color_override("font_color", ev_col.lightened(0.32))
		_event_detail_lbl.text = "%s · 达成奖 +%dG" % [str(cfg.get("preview_desc", "")), int(ev["bonus_gold"])]
		_event_bar.value = clampf(1.0 - timer / dur, 0.0, 1.0)
		_event_bar.add_theme_stylebox_override("fill", _make_flat_style(ev_col, ev_col.lightened(0.2), 3, 0, 0))
	else:
		_event_panel.add_theme_stylebox_override(
			"panel",
			_make_flat_style(Color(0.20, 0.11, 0.07, 0.96), ev_col.lightened(0.12), 8, 12, 6)
		)
		var done_n := int(ev["orders_completed"])
		var tgt_n := int(ev["target_orders"])
		var to_n := int(ev["timeouts_occurred"])
		var cond_txt := " · 0超时" if bool(ev["require_zero_timeouts"]) else ""
		if bool(ev["require_zero_timeouts"]) and to_n > 0:
			cond_txt = " · 已超时%d" % to_n
		_event_title_lbl.text = "[进行中] %s · 剩余 %.0f秒 · 目标 %d/%d单%s" % [ev_name, ceilf(timer), done_n, tgt_n, cond_txt]
		_event_title_lbl.add_theme_color_override("font_color", Color(1.0, 0.94, 0.72))
		_event_detail_lbl.text = "%s（结算奖 +%dG）" % [str(cfg.get("active_desc", "")), int(ev["bonus_gold"])]
		_event_bar.value = clampf(timer / dur, 0.0, 1.0)
		_event_bar.add_theme_stylebox_override("fill", _make_flat_style(ev_col.lightened(0.1), ev_col.lightened(0.3), 3, 0, 0))

	_event_panel.visible = true
	if _alert_panel != null:
		_alert_panel.offset_top = TOP_BAR_H + 68
		_alert_panel.offset_bottom = TOP_BAR_H + 102


func _get_sku_crate_icon(sku_id: String) -> Texture2D:
	match sku_id:
		"elec":
			return _ui_tex.get("crate_elec")
		"pack":
			return _ui_tex.get("crate_pack")
		"part":
			return _ui_tex.get("crate_part")
		"med":
			return _ui_tex.get("crate_med")
		_:
			return _ui_tex.get("crate_elec")


func _refresh_hover_tooltip() -> void:
	if _hover_tooltip == null:
		return
	var cell: Vector2i = warehouse_view.hover_cell
	if sim.paused or sim.game_over or not _mouse_in_world or not sim.grid.in_bounds(cell):
		_hover_tooltip.visible = false
		return

	var summary := sim.get_cell_summary(cell)
	if not bool(summary.get("valid", false)):
		_hover_tooltip.visible = false
		return

	if _selected_tool != "":
		if int(summary["tile_id"]) == WarehouseGrid.TileType.LOCKED:
			var lz := sim.get_expansion_zone_at_cell(cell)
			var lcost := int(lz.get("cost", 180))
			_hover_title_lbl.text = "%s [%d,%d]" % [str(lz.get("name", "未解锁扩建区")), cell.x, cell.y]
			if sim.gold >= lcost:
				_hover_detail_lbl.text = "左键：立即解锁该扩建区（-%dG）" % lcost
				_hover_detail_lbl.add_theme_color_override("font_color", Color(0.36, 0.96, 0.62))
			else:
				_hover_detail_lbl.text = "未解锁扩建区：金币不足（需 %dG）" % lcost
				_hover_detail_lbl.add_theme_color_override("font_color", Color(0.99, 0.65, 0.35))
			_hover_hint_lbl.text = str(lz.get("desc", "解锁相邻可建仓储区"))
			_hover_hint_lbl.visible = true
		else:
			var bcfg := sim.get_building_cfg(_selected_tool)
			var bname := str(bcfg.get("name", _selected_tool))
			var cost := int(bcfg.get("cost", 0))
			var check := sim.can_build(cell, _selected_tool)
			var dir_tag := " %s" % WarehouseGrid.dir_to_label(_build_dir) if (_selected_tool == "conveyor" or _selected_tool == "sorter") else ""
			_hover_title_lbl.text = "%s%s（-%dG） [%d,%d]" % [bname, dir_tag, cost, cell.x, cell.y]
			if bool(check["ok"]):
				_hover_detail_lbl.text = "左键：在此建造" + (" | R：旋转方向" if dir_tag != "" else "")
				_hover_detail_lbl.add_theme_color_override("font_color", Color(0.36, 0.96, 0.60))
			else:
				_hover_detail_lbl.text = "无法建造：%s" % str(check["reason"])
				_hover_detail_lbl.add_theme_color_override("font_color", Color(0.99, 0.45, 0.45))

			if bool(summary["demolishable"]):
				_hover_hint_lbl.text = "%s | 右键：拆除（+%dG）" % [str(summary["detail"]), int(summary["refund"])]
				_hover_hint_lbl.visible = true
			else:
				_hover_hint_lbl.text = str(summary["detail"])
				_hover_hint_lbl.visible = true
	else:
		_hover_title_lbl.text = "%s [%d,%d]" % [str(summary["title"]), cell.x, cell.y]
		_hover_detail_lbl.text = str(summary["detail"])
		_hover_detail_lbl.add_theme_color_override("font_color", Color(0.76, 0.90, 1.0))
		var tid := int(summary["tile_id"])
		if tid == WarehouseGrid.TileType.LOCKED:
			var lz := sim.get_expansion_zone_at_cell(cell)
			_hover_hint_lbl.text = "左键：解锁此扩建区（-%dG）| 按 U 打开升级面板" % int(lz.get("cost", 180))
			_hover_hint_lbl.visible = true
		elif tid == WarehouseGrid.TileType.SHELF:
			_hover_hint_lbl.text = "左键：切换专放品类 | 右键：拆除（返还 +%dG）" % int(summary["refund"])
			_hover_hint_lbl.visible = true
		elif tid == WarehouseGrid.TileType.SORTER:
			_hover_hint_lbl.text = "左键：切换分流模式 | R：旋转 | 右键：拆除（+%dG）" % int(summary["refund"])
			_hover_hint_lbl.visible = true
		elif tid == WarehouseGrid.TileType.CONVEYOR:
			_hover_hint_lbl.text = "左键/R：旋转方向 | 右键：拆除（+%dG）" % int(summary["refund"])
			_hover_hint_lbl.visible = true
		elif bool(summary["demolishable"]):
			_hover_hint_lbl.text = "右键：拆除（返还 +%dG）" % int(summary["refund"])
			_hover_hint_lbl.visible = true
		else:
			_hover_hint_lbl.visible = false

	_hover_tooltip.visible = true
	_hover_tooltip.reset_size()
	var vp := get_viewport_rect().size
	var tt_size := _hover_tooltip.size
	var pos := _mouse_screen_pos + Vector2(18.0, 18.0)
	if pos.x + tt_size.x > vp.x - 12.0:
		pos.x = _mouse_screen_pos.x - tt_size.x - 14.0
	if pos.y + tt_size.y > vp.y - BOTTOM_BAR_H - 8.0:
		pos.y = _mouse_screen_pos.y - tt_size.y - 14.0
	pos.x = clampf(pos.x, 8.0, maxf(8.0, vp.x - tt_size.x - 8.0))
	pos.y = clampf(pos.y, TOP_BAR_H + 6.0, maxf(TOP_BAR_H + 6.0, vp.y - BOTTOM_BAR_H - tt_size.y - 6.0))
	_hover_tooltip.position = pos


func _refresh_hud(rebuild_orders: bool = false) -> void:
	if _lbl_gold == null:
		return

	_lbl_gold.text = "%dG" % sim.gold
	if _tech_visible:
		_refresh_tech_panel()
	_lbl_orders.text = "交付 %d" % sim.completed_orders
	var rep_pct := sim.get_reputation_pct()
	_lbl_rep.text = "信誉 %d%% (%d/%d)" % [rep_pct, sim.timeouts, sim.max_timeouts]
	if rep_pct <= 40:
		_lbl_rep.add_theme_color_override("font_color", Color(1.0, 0.36, 0.38))
	elif rep_pct <= 70:
		_lbl_rep.add_theme_color_override("font_color", Color(1.0, 0.78, 0.32))
	else:
		_lbl_rep.add_theme_color_override("font_color", Color(0.72, 0.92, 0.80))

	_lbl_agvs.text = "AGV %d/%d" % [sim.agvs.size(), sim.get_agv_max_count()]
	if _lbl_battery != null:
		var bat_info := sim.get_fleet_battery_summary()
		var avg_p := int(bat_info["avg_pct"])
		var ch_n := int(bat_info["charging_count"])
		var dep_n := int(bat_info["depleted_count"])
		var low_n := int(bat_info["low_count"])
		if dep_n > 0:
			_lbl_battery.text = "电量 %d%% (耗尽%d)" % [avg_p, dep_n]
			_lbl_battery.add_theme_color_override("font_color", Color(1.0, 0.36, 0.38))
		elif ch_n > 0:
			_lbl_battery.text = "电量 %d%% (充%d)" % [avg_p, ch_n]
			_lbl_battery.add_theme_color_override("font_color", Color(0.36, 0.96, 0.72))
		elif low_n > 0:
			_lbl_battery.text = "电量 %d%% (低%d)" % [avg_p, low_n]
			_lbl_battery.add_theme_color_override("font_color", Color(1.0, 0.78, 0.30))
		else:
			_lbl_battery.text = "电量 %d%%" % avg_p
			_lbl_battery.add_theme_color_override("font_color", Color(0.42, 0.94, 0.66))
	if _lbl_stock != null:
		var inv := sim.get_total_inventory_summary()
		_lbl_stock.text = "库存 %d/%d" % [int(inv["stock"]), int(inv["capacity"])]
	var speed_tag := "2x" if sim.sim_speed >= 1.5 else "1x"
	var status_text := ""
	if sim.time_limit_sec > 0.0 and not sim.game_over:
		status_text = "剩%ds · %s" % [int(ceil(sim.remaining_time)), "暂停" if sim.paused else speed_tag]
	else:
		status_text = "已暂停" if sim.paused else ("已结束" if sim.game_over else "运行 %s" % speed_tag)
	_lbl_status.text = status_text
	_refresh_mode_button()
	var day_now := sim.get_day_index()
	if day_now != _last_day_seen:
		if day_now > _last_day_seen and not sim.game_over:
			_show_toast("第 %d 天：订单密度与复杂度提升" % day_now)
		_last_day_seen = day_now

	_btn_pause.text = "继续" if sim.paused else "暂停"
	_btn_pause.icon = _ui_tex.get("ico_play") if sim.paused else _ui_tex.get("ico_pause")
	_apply_button_theme(_btn_pause, "yellow" if sim.paused else "grey")

	for tid in _agv_buy_buttons.keys():
		var btn: Button = _agv_buy_buttons[tid]
		var can_afford := sim.gold >= sim.get_agv_cost(str(tid)) and sim.agvs.size() < sim.get_agv_max_count() and not sim.game_over
		btn.disabled = not can_afford

	if _order_header_label != null:
		_order_header_label.text = "订单队列 (%d)" % sim.orders.size()

	_refresh_event_banner()
	if _upgrades_visible:
		_refresh_upgrade_panel()

	if _stats_visible and _stats_kpi_lbl != null and rebuild_orders:
		var a := sim.get_analytics_summary()
		var led: Dictionary = a["ledger"]
		var tc := sim.get_agv_type_counts()
		var ulv: Dictionary = a.get("upgrade_levels", {})
		var cbt: Dictionary = a.get("orders_completed_by_type", {})
		var order_parts: Array[String] = []
		for otid in sim.get_order_type_order():
			order_parts.append("%s%d" % [str(sim.get_order_type_cfg(otid).get("badge", otid)), int(cbt.get(otid, 0))])
		var order_line1 := " · ".join(order_parts.slice(0, mini(4, order_parts.size())))
		var order_line2 := " · ".join(order_parts.slice(4)) if order_parts.size() > 4 else ""
		var fleet_parts: Array[String] = []
		var fleet_abbr := {"standard": "标", "fast": "速", "heavy": "重", "shuttle": "穿", "picker": "拣", "restocker": "堆"}
		for ftid in sim.get_agv_type_order():
			fleet_parts.append("%s%d" % [str(fleet_abbr.get(ftid, ftid)), int(tc.get(ftid, 0))])
		var fleet_line := " · ".join(fleet_parts)
		var order_block := ("订单：" + order_line1) if order_line2 == "" else ("订单：" + order_line1 + "\n　　　" + order_line2)
		_stats_kpi_lbl.text = "出单：%.1f 单/分 | 利用率：%.0f%% | 周转：%.2f\n升级：货架%d格 · 拣货%.2fx · 车速%.2fx · 扩建%d/%d\n%s\n车队：%s | 传送%d · 事件%d/%d" % [
			float(a["orders_per_min"]),
			float(a["agv_utilization_pct"]),
			float(a["shelf_turnover"]),
			int(a.get("shelf_capacity", 4)),
			float(a.get("pick_speed_mult", 1.0)),
			float(a.get("agv_speed_mult", 1.0)),
			int(a.get("expansions_unlocked", 0)),
			int(a.get("expansions_total", 0)),
			order_block,
			fleet_line,
			int(a.get("conveyor_delivered", 0)),
			int(a.get("events_succeeded", 0)),
			int(a.get("events_triggered", 0)),
		]
		var net := int(a["net_profit"])
		var net_sign := "+" if net >= 0 else ""
		_stats_ledger_lbl.text = "收支账本（净收益 %s%dG）\n订单收入：+%dG | 事件奖金：+%dG\n建造支出：-%dG | 升级扩建：-%dG\n购车支出：-%dG | 拆除返还：+%dG\n周期维护：-%dG（%.0f秒后-%dG）| 罚款：-%dG" % [
			net_sign, net,
			int(led.get("order_income", 0)),
			int(led.get("event_income", 0)),
			int(led.get("build_expense", 0)),
			int(led.get("upgrade_expense", 0)),
			int(led.get("agv_expense", 0)),
			int(led.get("demolish_refund", 0)),
			int(led.get("upkeep_expense", 0)),
			float(a["upkeep_countdown"]),
			int(a["projected_upkeep"]),
			int(led.get("penalty_expense", 0)),
		]
		var entries: Array = a["recent_entries"]
		var lines: Array[String] = ["近期流水："]
		var start_i := maxi(0, entries.size() - 4)
		for idx in range(entries.size() - 1, start_i - 1, -1):
			var e: Dictionary = entries[idx]
			var amt := int(e["amount"])
			var sgn := "+" if amt >= 0 else ""
			lines.append("· %s %s%dG" % [str(e["label"]), sgn, amt])
		if entries.is_empty():
			lines.append("· 暂无资金流水")
		_stats_log_lbl.text = "\n".join(lines)

	if rebuild_orders and not _orders_collapsed:
		for child in _order_list_box.get_children():
			child.queue_free()

		if sim.orders.is_empty():
			var empty_lbl := Label.new()
			empty_lbl.text = "等待新订单派发..."
			empty_lbl.add_theme_font_size_override("font_size", 12)
			empty_lbl.add_theme_color_override("font_color", Color(0.62, 0.72, 0.82))
			_order_list_box.add_child(empty_lbl)
		else:
			for order in sim.orders:
				var card := PanelContainer.new()
				var t_left := maxf(0.0, float(order["time_left"]))
				var dl := maxf(1.0, float(order["deadline"]))
				var ratio := clampf(t_left / dl, 0.0, 1.0)
				var urgent_th := float(sim.get_scheduler_cfg().get("urgent_threshold_sec", 12.0))
				var otype := str(order.get("order_type", "normal"))
				var type_lbl := str(order.get("type_label", "普通"))
				var type_col := sim.get_order_type_color(otype)
				var urgent := t_left <= urgent_th or ratio < 0.30
				var pinned := bool(order.get("pinned", false))
				var sku_id := str(order["sku"])
				var border_col := Color(0.98, 0.30, 0.34) if urgent else type_col
				if pinned:
					border_col = Color(0.99, 0.82, 0.28)
				var bg_col := Color(0.13, 0.17, 0.25, 0.94).lerp(type_col, 0.09)
				if pinned:
					bg_col = bg_col.lerp(Color(0.98, 0.76, 0.24), 0.10)
				card.add_theme_stylebox_override(
					"panel",
					_make_flat_style(bg_col, border_col, 6, 8, 5)
				)
				card.mouse_filter = Control.MOUSE_FILTER_STOP
				card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
				card.tooltip_text = "点击标记为优先订单，调度器会优先处理它"
				card.gui_input.connect(_on_order_card_gui_input.bind(int(order["id"])))
				_order_list_box.add_child(card)

				var cbox := VBoxContainer.new()
				cbox.add_theme_constant_override("separation", 3)
				card.add_child(cbox)

				# Top row: Order Type Pill Badge + Order ID & SKU + Reward & Countdown
				var row := HBoxContainer.new()
				row.add_theme_constant_override("separation", 5)
				cbox.add_child(row)

				row.add_child(_make_icon_rect(_get_sku_crate_icon(sku_id), 18, Color.WHITE))

				var badge_panel := PanelContainer.new()
				badge_panel.add_theme_stylebox_override(
					"panel",
					_make_flat_style(type_col.darkened(0.62), type_col, 4, 4, 1)
				)
				var badge_hb := HBoxContainer.new()
				badge_hb.add_theme_constant_override("separation", 2)
				badge_panel.add_child(badge_hb)
				if otype != "normal":
					badge_hb.add_child(_make_icon_rect(_get_order_type_icon(otype), 12, type_col.lightened(0.35)))
				var badge_lbl := Label.new()
				badge_lbl.text = type_lbl
				badge_lbl.add_theme_font_size_override("font_size", 10)
				badge_lbl.add_theme_color_override("font_color", type_col.lightened(0.38))
				badge_hb.add_child(badge_lbl)
				row.add_child(badge_panel)

				var lbl_sku := Label.new()
				var sku_lbl := sim.get_sku_label(sku_id)
				var qty_req := maxi(1, int(order.get("qty_required", 1)))
				var qty_del := int(order.get("qty_delivered", 0))
				var qty_tag := " %d/%d" % [qty_del, qty_req] if qty_req > 1 else ""
				lbl_sku.text = "#%d %s%s" % [int(order["id"]), sku_lbl, qty_tag]
				lbl_sku.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				lbl_sku.add_theme_font_size_override("font_size", 12)
				lbl_sku.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
				row.add_child(lbl_sku)

				if pinned:
					var pin_lbl := Label.new()
					pin_lbl.text = "★优先"
					pin_lbl.add_theme_font_size_override("font_size", 10)
					pin_lbl.add_theme_color_override("font_color", Color(0.99, 0.84, 0.32))
					row.add_child(pin_lbl)

				var lbl_right := Label.new()
				lbl_right.text = "+%dG %.0f秒" % [int(order["reward"]), t_left]
				lbl_right.add_theme_font_size_override("font_size", 12)
				lbl_right.add_theme_color_override("font_color", Color(1.0, 0.42, 0.44) if urgent else Color(0.99, 0.88, 0.44))
				row.add_child(lbl_right)

				# Second row: Live workflow status + Penalty / Early-bonus rule hint
				var sub_row := HBoxContainer.new()
				sub_row.add_theme_constant_override("separation", 4)
				cbox.add_child(sub_row)

				var raw_st := str(order["state"])
				var st_tag := "待取货"
				if qty_req > 1:
					var q_pend := int(order.get("qty_pending", 0))
					st_tag = "待取%d · 已交%d/%d" % [q_pend, qty_del, qty_req]
				else:
					match raw_st:
						"pending":
							st_tag = "待取货"
						"to_pick":
							st_tag = "取货中"
						"to_pack":
							st_tag = "送拣货"
						"packing":
							st_tag = "打包 %d%%" % int(round(float(order.get("pack_progress", 0.0)) * 100.0))
						"packed":
							st_tag = "待发运"
						"on_conveyor":
							st_tag = "输送中"
						"delivering":
							st_tag = "送出库"
						"returning":
							st_tag = "逆向取货中"
				var agv_id := int(order.get("agv_id", -1))
				var agv_suffix := " #%d" % agv_id if (agv_id != -1 and qty_req <= 1) else ""
				var lbl_st := Label.new()
				lbl_st.text = "%s%s" % [st_tag, agv_suffix]
				lbl_st.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				lbl_st.add_theme_font_size_override("font_size", 10)
				lbl_st.add_theme_color_override("font_color", Color(0.72, 0.84, 0.94))
				sub_row.add_child(lbl_st)

				var pen := int(order.get("penalty", 25))
				var rule_tag := "违约-%dG" % pen
				if otype == "express":
					rule_tag = "速达奖 · 罚-%dG" % pen
				elif otype == "fragile":
					rule_tag = "轻运精装 · 罚-%dG" % pen
				elif otype == "bulk":
					rule_tag = "3件大宗 · 罚-%dG" % pen
				elif otype == "vip":
					rule_tag = "尊享双件 · 罚-%dG" % pen
				elif otype == "night":
					rule_tag = "夜间预约 · 罚-%dG" % pen
				elif otype == "return":
					rule_tag = "出库口→货架 · 罚-%dG" % pen
				elif otype == "transfer":
					rule_tag = "跨仓冲刺 · 罚-%dG" % pen
				var lbl_rule := Label.new()
				lbl_rule.text = rule_tag
				lbl_rule.add_theme_font_size_override("font_size", 10)
				lbl_rule.add_theme_color_override("font_color", type_col.lightened(0.28) if otype != "normal" else Color(0.64, 0.74, 0.84))
				sub_row.add_child(lbl_rule)

				var bar := ProgressBar.new()
				bar.min_value = 0.0
				bar.max_value = 1.0
				bar.value = ratio
				bar.show_percentage = false
				bar.custom_minimum_size = Vector2(0, 6)
				var fill_col := Color(0.96, 0.34, 0.36) if ratio < 0.30 else (Color(0.98, 0.78, 0.24) if ratio < 0.60 else type_col)
				bar.add_theme_stylebox_override("background", _make_flat_style(Color(0.08, 0.11, 0.16), Color(0.22, 0.28, 0.36), 3, 0, 0))
				bar.add_theme_stylebox_override("fill", _make_flat_style(fill_col, fill_col.lightened(0.18), 3, 0, 0))
				cbox.add_child(bar)
				_tut_make_mouse_ignore(cbox)

	if _pause_overlay != null:
		_pause_overlay.visible = sim.paused and not sim.game_over
		if _pause_overlay.visible and _pause_stats_lbl != null:
			_pause_stats_lbl.text = "金币：%dG  |  已交付：%d  |  AGV：%d  |  时长：%.0f秒" % [
				sim.gold, sim.completed_orders, sim.agvs.size(), sim.elapsed_time
			]

	if _gameover_overlay != null:
		_gameover_overlay.visible = sim.game_over
		if sim.game_over:
			var completed_mode := sim.game_over_kind == "complete"
			if _gameover_title_label != null:
				_gameover_title_label.text = "挑战结束 · 本局完成" if completed_mode else "班次失败 · 游戏结束"
				_gameover_title_label.add_theme_color_override(
					"font_color",
					Color(0.99, 0.84, 0.36) if completed_mode else Color(0.99, 0.44, 0.44)
				)
			_gameover_reason_label.text = sim.game_over_reason
			_gameover_stats_label.text = "模式：%s · 第 %d 天  |  已交付：%d  |  超时：%d/%d  |  总收入：%dG  |  时长：%.0f秒" % [
				sim.get_current_mode_name(), sim.get_day_index(), sim.completed_orders, sim.timeouts, sim.max_timeouts, sim.total_earned, sim.elapsed_time
			]
