class_name GridOverlay
extends Node2D

@export var board: GridBoard
@export var cyan_color: Color = Color(0.15, 0.85, 0.95, 0.92)
@export var potential_blue_color: Color = Color(0.20, 0.45, 0.95, 0.85)
@export var crimson_color: Color = Color(0.95, 0.18, 0.24, 0.95)
@export var pending_target_color: Color = Color(1.0, 0.28, 0.10, 0.95)
@export var arrow_color: Color = Color(1.0, 0.88, 0.15, 0.95)
@export var grid_line_color: Color = Color(0.0, 0.0, 0.0, 0.25)
@export var out_of_bounds_color: Color = Color(0.0, 0.0, 0.0, 0.45)
@export var playable_border_color: Color = Color(1.0, 1.0, 1.0, 0.22)
@export var overflow_margin_tiles: int = 64
@export var highlight_border_width: float = 2.0
@export var target_box_color: Color = Color(1.0, 1.0, 1.0, 0.95)
@export var target_box_width: float = 2.0
@export var show_hover_box: bool = true

var highlights_visible: bool = false
var arrow_visible: bool = false
var pending_target_cells: Array[Vector2i] = []

func _draw() -> void:
	if board == null:
		return

	var ts := float(board.tile_size)
	var selected_pos := board.selected_unit.grid_pos if board.selected_unit != null else Vector2i(-1, -1)

	_draw_out_of_bounds_mask(ts)

	if board.show_grid_lines:
		_draw_grid_lines(ts)

	if highlights_visible:
		# 1. Potential attackable tiles (blue border, no enemy)
		for cell: Vector2i in board.potential_attack_cells:
			if board.attack_cells.has(cell) or board.reachable_cells.has(cell):
				continue
			_draw_tile_border(cell, ts, potential_blue_color, highlight_border_width)

		# 2. Available move tiles (cyan border)
		for cell: Vector2i in board.reachable_cells.keys():
			if cell != selected_pos and not board.is_occupied(cell):
				_draw_tile_border(cell, ts, cyan_color, highlight_border_width)

		# 3. Attackable tiles with enemy (crimson border)
		for cell: Vector2i in board.attack_cells:
			_draw_tile_border(cell, ts, crimson_color, highlight_border_width)

	# Pending target selection (hidden while path arrow is active)
	if not arrow_visible:
		for cell: Vector2i in pending_target_cells:
			_draw_tile_border(cell, ts, pending_target_color, highlight_border_width)

	# Shortest path arrow + white box around destination tile
	var has_arrow := arrow_visible and board.preview_path.size() >= 2
	if has_arrow:
		_draw_path_arrow(board.preview_path, ts)
		_draw_tile_border(board.preview_path[board.preview_path.size() - 1], ts, target_box_color, target_box_width)

	# Hover cursor box when not already showing the arrow destination box
	if show_hover_box and board.in_bounds(board.hovered_cell):
		var dest_cell := board.preview_path[board.preview_path.size() - 1] if has_arrow else Vector2i(-1, -1)
		if board.hovered_cell != dest_cell:
			_draw_tile_border(board.hovered_cell, ts, target_box_color, target_box_width)

func _draw_tile_border(cell: Vector2i, ts: float, color: Color, width: float) -> void:
	const EDGE_GAP := 2.0
	var pad := EDGE_GAP + width * 0.5
	var r := _cell_rect(cell, ts).grow(-pad)
	r.position = r.position.round()
	r.size = r.size.round()
	draw_rect(r, color, false, width)

func _draw_path_arrow(path: Array[Vector2i], ts: float) -> void:
	var pts := PackedVector2Array()
	for cell: Vector2i in path:
		var center := (Vector2(cell) * ts + Vector2(ts, ts) * 0.5).round()
		pts.append(center)

	var tip := pts[pts.size() - 1]
	var prev := pts[pts.size() - 2]
	var dir := (tip - prev).normalized()
	if dir == Vector2.ZERO:
		return

	var perp := Vector2(-dir.y, dir.x)
	var head_len := roundf(ts * 0.32)
	var head_w := roundf(ts * 0.22)
	var base := (tip - dir * head_len).round()
	var wing_a := (base + perp * head_w).round()
	var wing_b := (base - perp * head_w).round()

	for i in range(pts.size() - 2):
		draw_line(pts[i], pts[i + 1], arrow_color, 3.0, false)

	if prev.distance_to(base) > 1.0:
		draw_line(prev, base, arrow_color, 3.0, false)

	draw_colored_polygon(PackedVector2Array([tip, wing_a, wing_b]), arrow_color)
	
func _draw_out_of_bounds_mask(ts: float) -> void:
	var play := board.playable_rect
	var play_rect := Rect2(Vector2(play.position) * ts, Vector2(play.size) * ts)

	var ext := board.camera_bounds_rect
	var mask_rect := Rect2(Vector2(ext.position) * ts, Vector2(ext.size) * ts)
	if mask_rect.size == Vector2.ZERO:
		mask_rect = play_rect

	var fallback_pad := float(maxi(0, overflow_margin_tiles)) * ts
	mask_rect = mask_rect.grow(fallback_pad)

	# Top band
	if play_rect.position.y > mask_rect.position.y:
		draw_rect(
			Rect2(
				mask_rect.position.x,
				mask_rect.position.y,
				mask_rect.size.x,
				play_rect.position.y - mask_rect.position.y
			),
			out_of_bounds_color,
			true
		)
	# Bottom band
	if mask_rect.end.y > play_rect.end.y:
		draw_rect(
			Rect2(
				mask_rect.position.x,
				play_rect.end.y,
				mask_rect.size.x,
				mask_rect.end.y - play_rect.end.y
			),
			out_of_bounds_color,
			true
		)
	# Left band
	if play_rect.position.x > mask_rect.position.x:
		draw_rect(
			Rect2(
				mask_rect.position.x,
				play_rect.position.y,
				play_rect.position.x - mask_rect.position.x,
				play_rect.size.y
			),
			out_of_bounds_color,
			true
		)
	# Right band
	if mask_rect.end.x > play_rect.end.x:
		draw_rect(
			Rect2(
				play_rect.end.x,
				play_rect.position.y,
				mask_rect.end.x - play_rect.end.x,
				play_rect.size.y
			),
			out_of_bounds_color,
			true
		)

	if playable_border_color.a > 0.0:
		draw_rect(play_rect, playable_border_color, false, 1.5)

func _cell_rect(cell: Vector2i, ts: float) -> Rect2:
	return Rect2(Vector2(cell) * ts, Vector2(ts, ts))

func _draw_grid_lines(ts: float) -> void:
	var r := board.playable_rect
	for x in range(r.position.x, r.end.x + 1):
		var px := float(x) * ts
		draw_line(Vector2(px, r.position.y * ts), Vector2(px, r.end.y * ts), grid_line_color, 1.0)
	for y in range(r.position.y, r.end.y + 1):
		var py := float(y) * ts
		draw_line(Vector2(r.position.x * ts, py), Vector2(r.end.x * ts, py), grid_line_color, 1.0)
