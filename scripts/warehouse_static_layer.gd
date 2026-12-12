extends Node2D

## M4-3 性能预算：仓库静态层缓存。
## 地板 / 外墙 / 建筑底座在布局变化时渲染到 SubViewport，之后每帧只作为 1 张纹理绘制，
## 把原先每帧约 450 次 draw_* 调用压缩成 1 次，动态信息（库存条、传送带箭头、AGV）仍由
## warehouse_view._draw 每帧绘制。

var view: Node2D = null


func _draw() -> void:
	if view == null or view.sim == null:
		return
	var sim = view.sim
	var g = sim.grid
	var cs: float = g.cell_size
	var world_size: Vector2 = g.get_world_size()
	var wall_tex: Texture2D = view._tex_wall
	var floor_tex: Texture2D = view._tex_floor
	var aisle_tex: Texture2D = view._tex_aisle
	var floor_locked_tex: Texture2D = view._tex_floor_locked

	# 外围混凝土墙环
	if wall_tex != null:
		var wall_tint := Color(0.50, 0.56, 0.64, 1.0)
		for x in range(-1, g.width + 1):
			draw_texture_rect(wall_tex, Rect2(Vector2(float(x) * cs, -cs), Vector2(cs, cs)), false, wall_tint)
			draw_texture_rect(wall_tex, Rect2(Vector2(float(x) * cs, float(g.height) * cs), Vector2(cs, cs)), false, wall_tint)
		for y in range(0, g.height):
			draw_texture_rect(wall_tex, Rect2(Vector2(-cs, float(y) * cs), Vector2(cs, cs)), false, wall_tint)
			draw_texture_rect(wall_tex, Rect2(Vector2(float(g.width) * cs, float(y) * cs), Vector2(cs, cs)), false, wall_tint)
	else:
		draw_rect(Rect2(Vector2(-10.0, -10.0), world_size + Vector2(20.0, 20.0)), Color(0.11, 0.14, 0.18), true)

	var floor_tint := Color(0.44, 0.49, 0.56, 1.0)
	var floor_alt := Color(0.40, 0.45, 0.52, 1.0)
	var in_lane_tint := Color(0.42, 0.66, 0.84, 1.0)
	var out_lane_tint := Color(0.82, 0.62, 0.38, 1.0)

	for y in range(g.height):
		for x in range(g.width):
			var cell := Vector2i(x, y)
			var rect := Rect2(Vector2(float(x) * cs, float(y) * cs), Vector2(cs, cs))
			var center := rect.get_center()
			var tile: int = g.get_tile(cell)

			if tile == WarehouseGrid.TileType.LOCKED:
				if sim.static_obstacle_set.has(cell):
					if wall_tex != null:
						draw_texture_rect(wall_tex, rect, false, Color(0.62, 0.66, 0.72, 1.0))
						draw_rect(rect.grow(-cs * 0.16), Color(0.18, 0.22, 0.28, 0.42), true)
					else:
						draw_rect(rect, Color(0.30, 0.34, 0.40), true)
					continue
				if floor_locked_tex != null:
					draw_texture_rect(floor_locked_tex, rect, false, Color(0.26, 0.31, 0.38, 1.0))
				else:
					draw_rect(rect, Color(0.10, 0.13, 0.18), true)
				draw_rect(rect, Color(0.05, 0.07, 0.11, 0.45), true)
				continue
			elif x < 2 and aisle_tex != null:
				draw_texture_rect(aisle_tex, rect, false, in_lane_tint)
			elif x >= g.width - 2 and aisle_tex != null:
				draw_texture_rect(aisle_tex, rect, false, out_lane_tint)
			elif floor_tex != null:
				var ftint := floor_tint if ((x + y) % 2 == 0) else floor_alt
				draw_texture_rect(floor_tex, rect, false, ftint)
			else:
				draw_rect(rect, Color(0.15, 0.19, 0.24), true)

			var inner := rect.grow(-2.0)
			var building_rect := rect.grow(-4.0)
			match tile:
				WarehouseGrid.TileType.SHELF:
					if view._tex_shelf_base != null:
						draw_texture_rect(view._tex_shelf_base, inner, false, Color(0.84, 0.90, 0.96, 1.0))
					if view._tex_shelf_brackets != null:
						draw_texture_rect(view._tex_shelf_brackets, inner, false, Color(0.75, 0.88, 1.0, 0.78))
				WarehouseGrid.TileType.PICK_STATION:
					if view._tex_pad_pick != null:
						draw_texture_rect(view._tex_pad_pick, inner, false, Color.WHITE)
					if view._tex_pick_station != null:
						draw_texture_rect(view._tex_pick_station, building_rect, false, Color(0.92, 0.95, 1.0, 1.0))
				WarehouseGrid.TileType.CHARGER:
					if view._tex_pad_charger != null:
						draw_texture_rect(view._tex_pad_charger, inner, false, Color.WHITE)
					if view._tex_charger_coil != null:
						draw_texture_rect(view._tex_charger_coil, building_rect, false, Color(0.88, 1.0, 0.92, 1.0))
				WarehouseGrid.TileType.INBOUND:
					if view._tex_pad_inbound != null:
						draw_texture_rect(view._tex_pad_inbound, inner, false, Color.WHITE)
					if view._tex_dock_inbound != null:
						draw_texture_rect(view._tex_dock_inbound, building_rect, false, Color(0.84, 0.96, 1.0, 1.0))
					if view._tex_arrow_in != null:
						var ar := Rect2(rect.position + Vector2(cs * 0.66, cs * 0.34), Vector2(cs * 0.28, cs * 0.32))
						draw_texture_rect(view._tex_arrow_in, ar, false, Color.WHITE)
				WarehouseGrid.TileType.OUTBOUND:
					if view._tex_pad_outbound != null:
						draw_texture_rect(view._tex_pad_outbound, inner, false, Color.WHITE)
					if view._tex_dock_outbound != null:
						draw_texture_rect(view._tex_dock_outbound, building_rect, false, Color(1.0, 0.94, 0.84, 1.0))
					if view._tex_arrow_out != null:
						var ar2 := Rect2(rect.position + Vector2(cs * 0.66, cs * 0.34), Vector2(cs * 0.28, cs * 0.32))
						draw_texture_rect(view._tex_arrow_out, ar2, false, Color.WHITE)
				WarehouseGrid.TileType.CONVEYOR:
					if view._tex_pad_conveyor != null:
						draw_texture_rect(view._tex_pad_conveyor, rect.grow(-2.0), false, Color(0.76, 0.88, 0.98, 0.95))
					if view._tex_conveyor_track != null:
						var d: int = g.get_tile_dir(cell)
						var ang: float = WarehouseGrid.dir_to_angle(d)
						_draw_rot(view._tex_conveyor_track, center, Vector2(cs - 6.0, cs - 6.0), ang + PI * 0.5, Color(0.78, 0.92, 1.0, 0.96))
				WarehouseGrid.TileType.SORTER:
					if view._tex_pad_sorter != null:
						draw_texture_rect(view._tex_pad_sorter, rect.grow(-2.0), false, Color(0.88, 0.76, 1.0, 0.96))
					if view._tex_sorter_hub != null:
						draw_texture_rect(view._tex_sorter_hub, rect.grow(-5.0), false, Color(0.84, 0.78, 1.0, 1.0))

	# 技术网格线
	var grid_col := Color(0.16, 0.22, 0.28, 0.32)
	for x in range(g.width + 1):
		var px := float(x) * cs
		draw_line(Vector2(px, 0.0), Vector2(px, world_size.y), grid_col, 1.0)
	for y in range(g.height + 1):
		var py := float(y) * cs
		draw_line(Vector2(0.0, py), Vector2(world_size.x, py), grid_col, 1.0)


func _draw_rot(tex: Texture2D, center: Vector2, size: Vector2, angle: float, tint: Color) -> void:
	draw_set_transform(center, angle, Vector2.ONE)
	draw_texture_rect(tex, Rect2(-size * 0.5, size), false, tint)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
