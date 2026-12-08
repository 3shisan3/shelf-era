extends Node2D

const PAN_SPEED := 520.0
const MIN_ZOOM := 0.55
const MAX_ZOOM := 2.0
const TOP_BAR_H := 52.0
const BOTTOM_BAR_H := 58.0

var sim: WarehouseSimulation
var sfx: SfxPlayer
var _is_panning: bool = false
var _selected_tool: String = "shelf"
var _orders_collapsed: bool = false
var _toast_timer: float = 0.0
var _hud_order_timer: float = 0.0
var _mouse_screen_pos: Vector2 = Vector2(-999.0, -999.0)
var _mouse_in_world: bool = false

@onready var warehouse_view: Node2D = $WarehouseView
@onready var camera: Camera2D = $Camera2D
@onready var hud_layer: CanvasLayer = $HudLayer

# UI Texture cache
var _ui_tex: Dictionary = {}
var _btn_styles: Dictionary = {}

# HUD references
var _hud_root: Control
var _lbl_gold: Label
var _lbl_orders: Label
var _lbl_rep: Label
var _lbl_agvs: Label
var _lbl_status: Label
var _btn_speed_1x: Button
var _btn_speed_2x: Button
var _btn_pause: Button
var _btn_mute: Button
var _btn_buy_agv: Button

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

var _pause_overlay: ColorRect
var _pause_stats_lbl: Label
var _pause_speed_btn: Button

var _gameover_overlay: ColorRect
var _gameover_reason_label: Label
var _gameover_stats_label: Label


func _ready() -> void:
	sim = WarehouseSimulation.new()
	sfx = SfxPlayer.new()
	sfx.name = "SfxPlayer"
	add_child(sfx)

	warehouse_view.sim = sim
	warehouse_view.selected_tool = _selected_tool

	_load_ui_assets()
	_center_camera()
	_build_hud()
	_refresh_tool_buttons()
	_refresh_speed_buttons()
	warehouse_view.sync_visuals()
	_refresh_hud(true)


func _load_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		var res := load(path)
		if res is Texture2D:
			return res
	return null


func _load_ui_assets() -> void:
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
		"icon_coin": "res://assets/sprites/icon_coin.png",
		"agv_icon": "res://assets/sprites/agv_icon.png",
		"shelf_icon": "res://assets/sprites/shelf_base.png",
		"pick_icon": "res://assets/sprites/pick_station.png",
		"charger_icon": "res://assets/sprites/charger_coil.png",
		"crate_elec": "res://assets/sprites/crate_elec.png",
		"crate_pack": "res://assets/sprites/crate_pack.png",
		"crate_part": "res://assets/sprites/crate_part.png",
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
	tint_icon: bool = true
) -> void:
	var styles: Dictionary = _btn_styles.get(color_key, {})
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
	btn.add_theme_font_size_override("font_size", 13)
	btn.add_theme_constant_override("icon_max_width", 20)
	btn.expand_icon = false
	btn.custom_minimum_size = Vector2(0, 34)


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
	# Shift camera right so the full 20x12 warehouse + outer walls sit cleanly left of the Order Panel
	camera.position = Vector2(ws.x * 0.5 + 138.0, ws.y * 0.5 + 2.0)
	camera.zoom = Vector2(0.86, 0.86)


func _process(delta: float) -> void:
	_handle_camera_pan(delta)
	sim.step(delta)

	for ev in sim.drain_events():
		sfx.play(ev)

	warehouse_view.sync_visuals()
	_hud_order_timer -= delta
	var rebuild_orders := _hud_order_timer <= 0.0
	if rebuild_orders:
		_hud_order_timer = 0.25
	_refresh_hud(rebuild_orders)
	_refresh_hover_tooltip()

	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast_panel != null:
			_toast_panel.visible = false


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
				var res := sim.try_build(cell, _selected_tool)
				if res["ok"]:
					sfx.play("build")
				else:
					sfx.play("error")
					_show_toast(str(res["reason"]))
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
		match event.keycode:
			KEY_1:
				_select_tool("shelf")
			KEY_2:
				_select_tool("pick_station")
			KEY_3:
				_select_tool("charger")
			KEY_4, KEY_ESCAPE:
				_select_tool("")
			KEY_B:
				_on_buy_agv()
			KEY_SPACE:
				_on_toggle_pause()
			KEY_F, KEY_TAB:
				_on_set_speed(2.0 if sim.sim_speed < 1.5 else 1.0)
			KEY_O:
				_on_toggle_orders_collapsed()
			KEY_M:
				_on_toggle_mute()
			KEY_R:
				if sim.game_over:
					_on_restart()


func _select_tool(tool_key: String) -> void:
	_selected_tool = tool_key
	warehouse_view.selected_tool = tool_key
	sfx.play("click", -9.0)
	_refresh_tool_buttons()


func _on_buy_agv() -> void:
	var res := sim.try_buy_agv()
	if res["ok"]:
		sfx.play("buy_agv")
		_show_toast("AGV deployed (-%dG)" % sim.get_agv_cost())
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
	sfx.muted = not sfx.muted
	if not sfx.muted:
		sfx.play("click", -8.0)
	_refresh_mute_button()


func _on_toggle_orders_collapsed() -> void:
	_orders_collapsed = not _orders_collapsed
	sfx.play("click", -9.0)
	if _order_scroll != null:
		_order_scroll.visible = not _orders_collapsed
	if _order_panel != null:
		_order_panel.offset_bottom = 102.0 if _orders_collapsed else 448.0
	if _btn_collapse_orders != null:
		_btn_collapse_orders.icon = _ui_tex.get("ico_down") if _orders_collapsed else _ui_tex.get("ico_up")
		_btn_collapse_orders.tooltip_text = "Expand Orders (O)" if _orders_collapsed else "Collapse Orders (O)"


func _on_restart() -> void:
	sim.reset()
	sfx.play("toggle")
	_center_camera()
	_refresh_speed_buttons()
	_refresh_hud(true)
	_show_toast("Warehouse shift restarted")


func _show_toast(msg: String) -> void:
	if _toast_label == null or _toast_panel == null:
		return
	_toast_label.text = msg
	_toast_panel.visible = true
	_toast_timer = 1.8


func _build_hud() -> void:
	_hud_root = Control.new()
	_hud_root.name = "HudRoot"
	_hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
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
	pause_card.offset_top = -108
	pause_card.offset_bottom = 108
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
	p_title.text = "SHIFT PAUSED"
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
	btn_resume.text = "Resume (Space)"
	btn_resume.icon = _ui_tex.get("ico_play")
	_apply_button_theme(btn_resume, "green")
	btn_resume.pressed.connect(_on_toggle_pause)
	p_btn_row.add_child(btn_resume)

	_pause_speed_btn = Button.new()
	_pause_speed_btn.text = "Speed: 1x"
	_pause_speed_btn.icon = _ui_tex.get("ico_fast")
	_apply_button_theme(_pause_speed_btn, "blue")
	_pause_speed_btn.pressed.connect(func() -> void: _on_set_speed(2.0 if sim.sim_speed < 1.5 else 1.0))
	p_btn_row.add_child(_pause_speed_btn)

	var btn_p_restart := Button.new()
	btn_p_restart.text = "Restart Shift"
	btn_p_restart.icon = _ui_tex.get("ico_restart")
	_apply_button_theme(btn_p_restart, "yellow")
	btn_p_restart.pressed.connect(_on_restart)
	pause_box.add_child(btn_p_restart)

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
	top_row.add_theme_constant_override("separation", 14)
	top_row.alignment = BoxContainer.ALIGNMENT_CENTER
	top_panel.add_child(top_row)

	var title := Label.new()
	title.text = "SHELF ERA"
	title.add_theme_font_size_override("font_size", 17)
	title.add_theme_color_override("font_color", Color(0.38, 0.86, 0.99))
	top_row.add_child(title)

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
	_btn_speed_1x.tooltip_text = "Normal Speed (1x)"
	_btn_speed_1x.pressed.connect(func() -> void: _on_set_speed(1.0))
	top_row.add_child(_btn_speed_1x)

	_btn_speed_2x = Button.new()
	_btn_speed_2x.name = "BtnSpeed2x"
	_btn_speed_2x.text = "2x"
	_btn_speed_2x.icon = _ui_tex.get("ico_fast")
	_btn_speed_2x.tooltip_text = "Fast Speed (2x, Key F)"
	_btn_speed_2x.pressed.connect(func() -> void: _on_set_speed(2.0))
	top_row.add_child(_btn_speed_2x)

	_btn_pause = Button.new()
	_btn_pause.name = "BtnPause"
	_btn_pause.text = "Pause"
	_btn_pause.icon = _ui_tex.get("ico_pause")
	_btn_pause.tooltip_text = "Pause / Resume (Space)"
	_apply_button_theme(_btn_pause, "grey")
	_btn_pause.pressed.connect(_on_toggle_pause)
	top_row.add_child(_btn_pause)

	_btn_mute = Button.new()
	_btn_mute.name = "BtnMute"
	_btn_mute.text = ""
	_btn_mute.icon = _ui_tex.get("ico_audio_on")
	_btn_mute.tooltip_text = "Mute / Unmute SFX (M)"
	_apply_button_theme(_btn_mute, "grey")
	_btn_mute.custom_minimum_size = Vector2(38, 34)
	_btn_mute.pressed.connect(_on_toggle_mute)
	top_row.add_child(_btn_mute)

	var btn_restart := Button.new()
	btn_restart.name = "BtnRestart"
	btn_restart.text = "Reset"
	btn_restart.icon = _ui_tex.get("ico_restart")
	btn_restart.tooltip_text = "Restart Shift"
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
	_order_header_label.text = "ORDERS (0)"
	_order_header_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_order_header_label.add_theme_font_size_override("font_size", 14)
	_order_header_label.add_theme_color_override("font_color", Color(0.76, 0.90, 1.0))
	order_hdr.add_child(_order_header_label)

	_btn_collapse_orders = Button.new()
	_btn_collapse_orders.name = "BtnCollapseOrders"
	_btn_collapse_orders.icon = _ui_tex.get("ico_up")
	_btn_collapse_orders.tooltip_text = "Collapse Orders (O)"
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

	var bottom_row := HBoxContainer.new()
	bottom_row.add_theme_constant_override("separation", 8)
	bottom_row.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom_panel.add_child(bottom_row)

	var tool_defs: Array[Array] = [
		["shelf", "[1] Shelf (%dG)" % sim.get_building_cost("shelf"), "shelf_icon", "Build Storage Shelf (4 SKU slots)"],
		["pick_station", "[2] Pick (%dG)" % sim.get_building_cost("pick_station"), "pick_icon", "Build Pick Station (+reward & faster handling)"],
		["charger", "[3] Charger (%dG)" % sim.get_building_cost("charger"), "charger_icon", "Build AGV Charging Pad"],
		["", "[4] Inspect", "ico_info", "Inspect tiles & demolish with RMB"],
	]
	for td in tool_defs:
		var tkey := str(td[0])
		var btn := Button.new()
		btn.name = "BtnTool_" + (tkey if tkey != "" else "inspect")
		btn.text = str(td[1])
		btn.icon = _ui_tex.get(str(td[2]))
		btn.tooltip_text = str(td[3])
		_apply_button_theme(btn, "grey")
		btn.pressed.connect(func() -> void: _select_tool(tkey))
		bottom_row.add_child(btn)
		_tool_buttons[tkey] = btn

	_btn_buy_agv = Button.new()
	_btn_buy_agv.name = "BtnBuyAgv"
	_btn_buy_agv.text = "[B] Buy AGV (%dG)" % sim.get_agv_cost()
	_btn_buy_agv.icon = _ui_tex.get("agv_icon")
	_btn_buy_agv.tooltip_text = "Deploy a new autonomous AGV carrier"
	_apply_button_theme(_btn_buy_agv, "green", Color(0.06, 0.14, 0.08), false)
	_btn_buy_agv.pressed.connect(_on_buy_agv)
	bottom_row.add_child(_btn_buy_agv)

	var b_spacer := Control.new()
	b_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_row.add_child(b_spacer)

	var hint := Label.new()
	hint.text = "LMB Build | RMB Demolish | WASD/MMB Pan | Wheel Zoom | Space Pause | F 2x"
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.66, 0.76, 0.86))
	bottom_row.add_child(hint)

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
	go_panel.offset_top = -126
	go_panel.offset_bottom = 126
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

	var go_title := Label.new()
	go_title.text = "SHIFT FAILED — GAME OVER"
	go_title.add_theme_font_size_override("font_size", 20)
	go_title.add_theme_color_override("font_color", Color(0.99, 0.44, 0.44))
	go_hdr.add_child(go_title)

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
	go_btn.text = "Restart Shift (R)"
	go_btn.icon = _ui_tex.get("ico_restart")
	_apply_button_theme(go_btn, "green")
	go_btn.pressed.connect(_on_restart)
	go_box.add_child(go_btn)


func _refresh_tool_buttons() -> void:
	for tkey in _tool_buttons.keys():
		var btn: Button = _tool_buttons[tkey]
		var is_inspect := str(tkey) == ""
		if str(tkey) == _selected_tool:
			_apply_button_theme(btn, "blue", Color(0.97, 0.99, 1.0), is_inspect)
		else:
			_apply_button_theme(btn, "grey", Color(0.10, 0.14, 0.20), is_inspect)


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
		_pause_speed_btn.text = "Speed: 2x" if is_fast else "Speed: 1x"


func _refresh_mute_button() -> void:
	if _btn_mute == null:
		return
	_btn_mute.icon = _ui_tex.get("ico_audio_off") if sfx.muted else _ui_tex.get("ico_audio_on")
	_apply_button_theme(_btn_mute, "yellow" if sfx.muted else "grey")
	_btn_mute.custom_minimum_size = Vector2(38, 34)


func _get_sku_crate_icon(sku_id: String) -> Texture2D:
	match sku_id:
		"elec":
			return _ui_tex.get("crate_elec")
		"pack":
			return _ui_tex.get("crate_pack")
		"part":
			return _ui_tex.get("crate_part")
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
		var bcfg := sim.get_building_cfg(_selected_tool)
		var bname := str(bcfg.get("name", _selected_tool))
		var cost := int(bcfg.get("cost", 0))
		var check := sim.can_build(cell, _selected_tool)
		_hover_title_lbl.text = "%s  (-%dG)  [%d,%d]" % [bname, cost, cell.x, cell.y]
		if bool(check["ok"]):
			_hover_detail_lbl.text = "LMB: Build here"
			_hover_detail_lbl.add_theme_color_override("font_color", Color(0.36, 0.96, 0.60))
		else:
			_hover_detail_lbl.text = "Blocked: %s" % str(check["reason"])
			_hover_detail_lbl.add_theme_color_override("font_color", Color(0.99, 0.45, 0.45))

		if bool(summary["demolishable"]):
			_hover_hint_lbl.text = "%s | RMB: Demolish (+%dG)" % [str(summary["detail"]), int(summary["refund"])]
			_hover_hint_lbl.visible = true
		else:
			_hover_hint_lbl.text = str(summary["detail"])
			_hover_hint_lbl.visible = true
	else:
		_hover_title_lbl.text = "%s  [%d,%d]" % [str(summary["title"]), cell.x, cell.y]
		_hover_detail_lbl.text = str(summary["detail"])
		_hover_detail_lbl.add_theme_color_override("font_color", Color(0.76, 0.90, 1.0))
		if bool(summary["demolishable"]):
			_hover_hint_lbl.text = "RMB: Demolish (+%dG refund)" % int(summary["refund"])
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
	_lbl_orders.text = "Delivered: %d" % sim.completed_orders
	var rep_pct := sim.get_reputation_pct()
	_lbl_rep.text = "Rep %d%% (%d/%d)" % [rep_pct, sim.timeouts, sim.max_timeouts]
	if rep_pct <= 40:
		_lbl_rep.add_theme_color_override("font_color", Color(1.0, 0.36, 0.38))
	elif rep_pct <= 70:
		_lbl_rep.add_theme_color_override("font_color", Color(1.0, 0.78, 0.32))
	else:
		_lbl_rep.add_theme_color_override("font_color", Color(0.72, 0.92, 0.80))

	_lbl_agvs.text = "AGVs: %d/%d" % [sim.agvs.size(), sim.get_agv_max_count()]
	var speed_tag := "2x" if sim.sim_speed >= 1.5 else "1x"
	_lbl_status.text = "PAUSED" if sim.paused else ("GAME OVER" if sim.game_over else "RUN %s" % speed_tag)

	_btn_pause.text = "Resume" if sim.paused else "Pause"
	_btn_pause.icon = _ui_tex.get("ico_play") if sim.paused else _ui_tex.get("ico_pause")
	_apply_button_theme(_btn_pause, "yellow" if sim.paused else "grey")

	if _btn_buy_agv != null:
		var can_afford_agv := sim.gold >= sim.get_agv_cost() and sim.agvs.size() < sim.get_agv_max_count() and not sim.game_over
		_btn_buy_agv.disabled = not can_afford_agv

	if _order_header_label != null:
		_order_header_label.text = "ORDERS (%d)" % sim.orders.size()

	if rebuild_orders and not _orders_collapsed:
		for child in _order_list_box.get_children():
			child.queue_free()

		if sim.orders.is_empty():
			var empty_lbl := Label.new()
			empty_lbl.text = "Awaiting next dispatch..."
			empty_lbl.add_theme_font_size_override("font_size", 12)
			empty_lbl.add_theme_color_override("font_color", Color(0.62, 0.72, 0.82))
			_order_list_box.add_child(empty_lbl)
		else:
			for order in sim.orders:
				var card := PanelContainer.new()
				var t_left := maxf(0.0, float(order["time_left"]))
				var dl := maxf(1.0, float(order["deadline"]))
				var ratio := clampf(t_left / dl, 0.0, 1.0)
				var urgent := t_left < 8.0
				var sku_id := str(order["sku"])
				var border_col := Color(0.98, 0.34, 0.36) if urgent else sim.get_sku_color(sku_id)
				card.add_theme_stylebox_override(
					"panel",
					_make_flat_style(Color(0.13, 0.18, 0.26, 0.94), border_col, 6, 8, 6)
				)
				_order_list_box.add_child(card)

				var cbox := VBoxContainer.new()
				cbox.add_theme_constant_override("separation", 4)
				card.add_child(cbox)

				var row := HBoxContainer.new()
				row.add_theme_constant_override("separation", 6)
				cbox.add_child(row)

				row.add_child(_make_icon_rect(_get_sku_crate_icon(sku_id), 20, Color.WHITE))

				var lbl_left := Label.new()
				var sku_lbl := sim.get_sku_label(sku_id)
				var raw_st := str(order["state"])
				var st_tag := "WAIT" if raw_st == "pending" else ("ASGN" if raw_st == "assigned" else "CARRY")
				lbl_left.text = "#%d %s [%s]" % [int(order["id"]), sku_lbl, st_tag]
				lbl_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				lbl_left.add_theme_font_size_override("font_size", 12)
				lbl_left.add_theme_color_override("font_color", sim.get_sku_color(sku_id).lightened(0.15))
				row.add_child(lbl_left)

				var lbl_right := Label.new()
				lbl_right.text = "+%dG %.0fs" % [int(order["reward"]), t_left]
				lbl_right.add_theme_font_size_override("font_size", 12)
				lbl_right.add_theme_color_override("font_color", Color(1.0, 0.45, 0.45) if urgent else Color(0.94, 0.96, 0.98))
				row.add_child(lbl_right)

				var bar := ProgressBar.new()
				bar.min_value = 0.0
				bar.max_value = 1.0
				bar.value = ratio
				bar.show_percentage = false
				bar.custom_minimum_size = Vector2(0, 7)
				var fill_col := Color(0.96, 0.34, 0.36) if ratio < 0.30 else (Color(0.98, 0.78, 0.24) if ratio < 0.60 else Color(0.26, 0.88, 0.54))
				bar.add_theme_stylebox_override("background", _make_flat_style(Color(0.08, 0.11, 0.16), Color(0.22, 0.28, 0.36), 3, 0, 0))
				bar.add_theme_stylebox_override("fill", _make_flat_style(fill_col, fill_col.lightened(0.18), 3, 0, 0))
				cbox.add_child(bar)

	if _pause_overlay != null:
		_pause_overlay.visible = sim.paused and not sim.game_over
		if _pause_overlay.visible and _pause_stats_lbl != null:
			_pause_stats_lbl.text = "Gold: %dG  |  Delivered: %d  |  AGVs: %d  |  Time: %.0fs" % [
				sim.gold, sim.completed_orders, sim.agvs.size(), sim.elapsed_time
			]

	if _gameover_overlay != null:
		_gameover_overlay.visible = sim.game_over
		if sim.game_over:
			_gameover_reason_label.text = sim.game_over_reason
			_gameover_stats_label.text = "Delivered: %d  |  Timeouts: %d/%d  |  Earned: %dG  |  Time: %.0fs" % [
				sim.completed_orders, sim.timeouts, sim.max_timeouts, sim.total_earned, sim.elapsed_time
			]
