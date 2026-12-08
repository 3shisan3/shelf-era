extends Node2D

const PAN_SPEED := 520.0
const MIN_ZOOM := 0.55
const MAX_ZOOM := 2.0

var sim: WarehouseSimulation
var _is_panning: bool = false
var _selected_tool: String = "shelf"
var _toast_timer: float = 0.0
var _hud_order_timer: float = 0.0

@onready var warehouse_view: Node2D = $WarehouseView
@onready var camera: Camera2D = $Camera2D
@onready var hud_layer: CanvasLayer = $HudLayer

# HUD references
var _lbl_gold: Label
var _lbl_orders: Label
var _lbl_timeouts: Label
var _lbl_agvs: Label
var _lbl_status: Label
var _btn_pause: Button
var _order_list_box: VBoxContainer
var _tool_buttons: Dictionary = {}
var _toast_label: Label
var _gameover_panel: PanelContainer
var _gameover_reason_label: Label
var _gameover_stats_label: Label


func _ready() -> void:
	sim = WarehouseSimulation.new()
	warehouse_view.sim = sim
	warehouse_view.selected_tool = _selected_tool

	_center_camera()
	_build_hud()
	_refresh_tool_buttons()
	warehouse_view.sync_visuals()
	_refresh_hud(true)


func _center_camera() -> void:
	var ws := sim.grid.get_world_size()
	# Slight right offset so right-side order sidebar never overlaps outbound docks
	camera.position = Vector2(ws.x * 0.5 + 88.0, ws.y * 0.5 + 8.0)
	camera.zoom = Vector2(0.95, 0.95)


func _process(delta: float) -> void:
	_handle_camera_pan(delta)
	sim.step(delta)
	warehouse_view.sync_visuals()
	_hud_order_timer -= delta
	var rebuild_orders := _hud_order_timer <= 0.0
	if rebuild_orders:
		_hud_order_timer = 0.25
	_refresh_hud(rebuild_orders)

	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast_label != null:
			_toast_label.visible = false


func _handle_camera_pan(delta: float) -> void:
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
	camera.position.x = clampf(camera.position.x, -120.0, ws.x + 260.0)
	camera.position.y = clampf(camera.position.y, -120.0, ws.y + 160.0)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var world_pos := get_global_mouse_position()
		warehouse_view.hover_cell = sim.grid.world_to_cell(world_pos)
		if _is_panning:
			camera.position -= event.relative / camera.zoom
			_clamp_camera()
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			_is_panning = event.pressed
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			var nz := clampf(camera.zoom.x * 1.12, MIN_ZOOM, MAX_ZOOM)
			camera.zoom = Vector2(nz, nz)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			var nz := clampf(camera.zoom.x / 1.12, MIN_ZOOM, MAX_ZOOM)
			camera.zoom = Vector2(nz, nz)
		elif event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			var cell := sim.grid.world_to_cell(get_global_mouse_position())
			warehouse_view.hover_cell = cell
			if _selected_tool != "" and sim.grid.in_bounds(cell):
				var res := sim.try_build(cell, _selected_tool)
				if not res["ok"]:
					_show_toast(str(res["reason"]))
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			var cell := sim.grid.world_to_cell(get_global_mouse_position())
			warehouse_view.hover_cell = cell
			if sim.grid.in_bounds(cell):
				var res := sim.try_demolish(cell)
				if not res["ok"]:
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
			KEY_R:
				if sim.game_over:
					_on_restart()


func _select_tool(tool_key: String) -> void:
	_selected_tool = tool_key
	warehouse_view.selected_tool = tool_key
	_refresh_tool_buttons()


func _on_buy_agv() -> void:
	var res := sim.try_buy_agv()
	if not res["ok"]:
		_show_toast(str(res["reason"]))


func _on_toggle_pause() -> void:
	if sim.game_over:
		return
	sim.paused = not sim.paused
	_refresh_hud(true)


func _on_restart() -> void:
	sim.reset()
	_center_camera()
	_refresh_hud(true)
	_show_toast("Warehouse restarted")


func _show_toast(msg: String) -> void:
	if _toast_label == null:
		return
	_toast_label.text = msg
	_toast_label.visible = true
	_toast_timer = 1.6


func _make_panel_style(bg: Color, border: Color, radius: int = 6) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	return sb


func _build_hud() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(root)

	# --- TOP BAR ---
	var top_panel := PanelContainer.new()
	top_panel.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_panel.offset_bottom = 48
	top_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.08, 0.11, 0.15, 0.94), Color(0.24, 0.34, 0.45), 0))
	root.add_child(top_panel)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 20)
	top_panel.add_child(top_row)

	var title := Label.new()
	title.text = "SHELF ERA  |  M0"
	title.add_theme_font_size_override("font_size", 17)
	title.add_theme_color_override("font_color", Color(0.38, 0.85, 0.98))
	top_row.add_child(title)

	_lbl_gold = Label.new()
	_lbl_gold.add_theme_font_size_override("font_size", 16)
	_lbl_gold.add_theme_color_override("font_color", Color(0.99, 0.82, 0.28))
	top_row.add_child(_lbl_gold)

	_lbl_orders = Label.new()
	_lbl_orders.add_theme_font_size_override("font_size", 16)
	_lbl_orders.add_theme_color_override("font_color", Color(0.35, 0.92, 0.58))
	top_row.add_child(_lbl_orders)

	_lbl_timeouts = Label.new()
	_lbl_timeouts.add_theme_font_size_override("font_size", 16)
	_lbl_timeouts.add_theme_color_override("font_color", Color(0.96, 0.44, 0.44))
	top_row.add_child(_lbl_timeouts)

	_lbl_agvs = Label.new()
	_lbl_agvs.add_theme_font_size_override("font_size", 16)
	_lbl_agvs.add_theme_color_override("font_color", Color(0.98, 0.62, 0.24))
	top_row.add_child(_lbl_agvs)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(spacer)

	_lbl_status = Label.new()
	_lbl_status.add_theme_font_size_override("font_size", 14)
	_lbl_status.add_theme_color_override("font_color", Color(0.75, 0.84, 0.94))
	top_row.add_child(_lbl_status)

	_btn_pause = Button.new()
	_btn_pause.text = "Pause"
	_btn_pause.pressed.connect(_on_toggle_pause)
	top_row.add_child(_btn_pause)

	var btn_restart := Button.new()
	btn_restart.text = "Restart"
	btn_restart.pressed.connect(_on_restart)
	top_row.add_child(btn_restart)

	# --- RIGHT ORDER PANEL ---
	var order_panel := PanelContainer.new()
	order_panel.anchor_left = 1.0
	order_panel.anchor_right = 1.0
	order_panel.anchor_top = 0.0
	order_panel.anchor_bottom = 0.0
	order_panel.offset_left = -224
	order_panel.offset_right = -10
	order_panel.offset_top = 58
	order_panel.offset_bottom = 410
	order_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.08, 0.11, 0.15, 0.90), Color(0.24, 0.34, 0.45), 8))
	root.add_child(order_panel)

	var order_outer := VBoxContainer.new()
	order_outer.add_theme_constant_override("separation", 6)
	order_panel.add_child(order_outer)

	var order_title := Label.new()
	order_title.text = "ACTIVE ORDERS"
	order_title.add_theme_font_size_override("font_size", 14)
	order_title.add_theme_color_override("font_color", Color(0.72, 0.86, 0.98))
	order_outer.add_child(order_title)

	_order_list_box = VBoxContainer.new()
	_order_list_box.add_theme_constant_override("separation", 5)
	order_outer.add_child(_order_list_box)

	# --- BOTTOM BUILD BAR ---
	var bottom_panel := PanelContainer.new()
	bottom_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom_panel.offset_top = -54
	bottom_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.08, 0.11, 0.15, 0.94), Color(0.24, 0.34, 0.45), 0))
	root.add_child(bottom_panel)

	var bottom_row := HBoxContainer.new()
	bottom_row.add_theme_constant_override("separation", 10)
	bottom_panel.add_child(bottom_row)

	var tool_defs: Array[Array] = [
		["shelf", "[1] Shelf (%dG)" % sim.get_building_cost("shelf")],
		["pick_station", "[2] Pick (%dG)" % sim.get_building_cost("pick_station")],
		["charger", "[3] Charger (%dG)" % sim.get_building_cost("charger")],
		["", "[4] Inspect"],
	]
	for td in tool_defs:
		var tkey := str(td[0])
		var btn := Button.new()
		btn.text = str(td[1])
		btn.pressed.connect(func() -> void: _select_tool(tkey))
		bottom_row.add_child(btn)
		_tool_buttons[tkey] = btn

	var btn_buy := Button.new()
	btn_buy.text = "[B] Buy AGV (%dG)" % sim.get_agv_cost()
	btn_buy.pressed.connect(_on_buy_agv)
	bottom_row.add_child(btn_buy)

	var b_spacer := Control.new()
	b_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom_row.add_child(b_spacer)

	var hint := Label.new()
	hint.text = "LMB: Build  |  RMB: Demolish  |  WASD/MMB: Pan  |  Wheel: Zoom"
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(0.65, 0.74, 0.84))
	bottom_row.add_child(hint)

	# --- TOAST ---
	_toast_label = Label.new()
	_toast_label.anchor_left = 0.5
	_toast_label.anchor_right = 0.5
	_toast_label.anchor_top = 1.0
	_toast_label.anchor_bottom = 1.0
	_toast_label.offset_left = -160
	_toast_label.offset_right = 160
	_toast_label.offset_top = -90
	_toast_label.offset_bottom = -64
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.add_theme_font_size_override("font_size", 15)
	_toast_label.add_theme_color_override("font_color", Color(1.0, 0.82, 0.35))
	_toast_label.visible = false
	root.add_child(_toast_label)

	# --- GAME OVER MODAL ---
	_gameover_panel = PanelContainer.new()
	_gameover_panel.anchor_left = 0.5
	_gameover_panel.anchor_right = 0.5
	_gameover_panel.anchor_top = 0.5
	_gameover_panel.anchor_bottom = 0.5
	_gameover_panel.offset_left = -220
	_gameover_panel.offset_right = 220
	_gameover_panel.offset_top = -110
	_gameover_panel.offset_bottom = 110
	_gameover_panel.add_theme_stylebox_override("panel", _make_panel_style(Color(0.11, 0.12, 0.16, 0.97), Color(0.95, 0.36, 0.38), 10))
	_gameover_panel.visible = false
	root.add_child(_gameover_panel)

	var go_box := VBoxContainer.new()
	go_box.add_theme_constant_override("separation", 12)
	go_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_gameover_panel.add_child(go_box)

	var go_title := Label.new()
	go_title.text = "SHIFT FAILED — GAME OVER"
	go_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	go_title.add_theme_font_size_override("font_size", 20)
	go_title.add_theme_color_override("font_color", Color(0.98, 0.38, 0.40))
	go_box.add_child(go_title)

	_gameover_reason_label = Label.new()
	_gameover_reason_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gameover_reason_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	go_box.add_child(_gameover_reason_label)

	_gameover_stats_label = Label.new()
	_gameover_stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gameover_stats_label.add_theme_color_override("font_color", Color(0.80, 0.88, 0.96))
	go_box.add_child(_gameover_stats_label)

	var go_btn := Button.new()
	go_btn.text = "Restart Shift (R)"
	go_btn.pressed.connect(_on_restart)
	go_box.add_child(go_btn)


func _refresh_tool_buttons() -> void:
	for tkey in _tool_buttons.keys():
		var btn: Button = _tool_buttons[tkey]
		if str(tkey) == _selected_tool:
			btn.modulate = Color(0.55, 0.95, 1.0)
		else:
			btn.modulate = Color.WHITE


func _refresh_hud(rebuild_orders: bool = false) -> void:
	if _lbl_gold == null:
		return
	_lbl_gold.text = "Gold: %dG" % sim.gold
	_lbl_orders.text = "Delivered: %d" % sim.completed_orders
	_lbl_timeouts.text = "Timeouts: %d/%d" % [sim.timeouts, sim.max_timeouts]
	_lbl_agvs.text = "AGVs: %d" % sim.agvs.size()
	_lbl_status.text = "PAUSED" if sim.paused else ("GAME OVER" if sim.game_over else "RUNNING")
	_btn_pause.text = "Resume" if sim.paused else "Pause"

	if rebuild_orders:
		# Rebuild compact order list at 4Hz instead of every frame
		for child in _order_list_box.get_children():
			child.queue_free()

		for order in sim.orders:
			var card := PanelContainer.new()
			var t_left := maxf(0.0, float(order["time_left"]))
			var urgent := t_left < 8.0
			var border := Color(0.95, 0.35, 0.36) if urgent else sim.get_sku_color(str(order["sku"]))
			card.add_theme_stylebox_override("panel", _make_panel_style(Color(0.12, 0.16, 0.22, 0.92), border, 5))
			_order_list_box.add_child(card)

			var row := HBoxContainer.new()
			card.add_child(row)

			var lbl_left := Label.new()
			var sku_lbl := sim.get_sku_label(str(order["sku"]))
			var st := str(order["state"]).substr(0, 4).to_upper()
			lbl_left.text = "#%d %s [%s]" % [int(order["id"]), sku_lbl, st]
			lbl_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			lbl_left.add_theme_font_size_override("font_size", 12)
			lbl_left.add_theme_color_override("font_color", sim.get_sku_color(str(order["sku"])))
			row.add_child(lbl_left)

			var lbl_right := Label.new()
			lbl_right.text = "+%dG  %.0fs" % [int(order["reward"]), t_left]
			lbl_right.add_theme_font_size_override("font_size", 12)
			lbl_right.add_theme_color_override("font_color", Color(1.0, 0.45, 0.45) if urgent else Color(0.92, 0.94, 0.96))
			row.add_child(lbl_right)

	_gameover_panel.visible = sim.game_over
	if sim.game_over:
		_gameover_reason_label.text = sim.game_over_reason
		_gameover_stats_label.text = "Delivered: %d  |  Total Earned: %dG  |  Time: %.0fs" % [sim.completed_orders, sim.total_earned, sim.elapsed_time]
