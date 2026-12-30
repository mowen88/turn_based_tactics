class_name GridOverlay
extends Node2D

@export var board: GridBoard
@export var cyan_color: Color = Color(0.15, 0.85, 0.95, 0.35)
@export var potential_blue_color: Color = Color(0.10, 0.25, 0.65, 0.32)
@export var crimson_color: Color = Color(0.88, 0.14, 0.20, 0.48)
@export var pending_target_color: Color = Color(1.0, 0.28, 0.10, 0.72)
@export var arrow_color: Color = Color(1.0, 0.88, 0.15, 0.95)
@export var grid_line_color: Color = Color(0.0, 0.0, 0.0, 0.25)

var highlights_visible: bool = false
var arrow_visible: bool = false
var pending_target_cells: Array[Vector2i] = []

func _draw() -> void:
	if board == null:
		return

	var ts := float(board.tile_size)

	if board.show_grid_lines:
		_draw_grid_lines(ts)

	if highlights_visible:
		# 1. Potential attackable tiles (dark blue, no enemy)
		for cell: Vector2i in board.potential_attack_cells:
			if board.attack_cells.has(cell):
				continue
			draw_rect(_cell_rect(cell, ts), potential_blue_color, true)

		# 2. Available move tiles (cyan)
		for cell: Vector2i in board.reachable_cells.keys():
			if cell != board.selected_unit.grid_pos if board.selected_unit != null else true:
				if not board.is_occupied(cell):
					draw_rect(_cell_rect(cell, ts), cyan_color, true)

		# 3. Attackable tiles with enemy (crimson/red)
		for cell: Vector2i in board.attack_cells:
			draw_rect(_cell_rect(cell, ts), crimson_color, true)

	# Pending target selection (Step 7 -> Attack)
	for cell: Vector2i in pending_target_cells:
		var r := _cell_rect(cell, ts)
		draw_rect(r, pending_target_color, true)
		draw_rect(r.grow(-1.0), Color(1.0, 1.0, 0.4, 0.95), false, 2.0)

	# Shortest path arrow
	if arrow_visible and board.preview_path.size() >= 2:
		_draw_path_arrow(board.preview_path, ts)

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

func _draw_path_arrow(path: Array[Vector2i], ts: float) -> void:
	var pts := PackedVector2Array()
	for cell: Vector2i in path:
		pts.append(Vector2(cell) * ts + Vector2(ts, ts) * 0.5)
	for i in range(pts.size() - 1):
		draw_line(pts[i], pts[i + 1], arrow_color, 3.0, true)

	var tip := pts[pts.size() - 1]
	var prev := pts[pts.size() - 2]
	var dir := (tip - prev).normalized()
	if dir == Vector2.ZERO:
		return
	var perp := Vector2(-dir.y, dir.x)
	var head_len := ts * 0.32
	var head_w := ts * 0.22
	var wing_a := tip - dir * head_len + perp * head_w
	var wing_b := tip - dir * head_len - perp * head_w
	draw_colored_polygon(PackedVector2Array([tip, wing_a, wing_b]), arrow_color)
