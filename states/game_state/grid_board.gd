class_name GridBoard
extends Node2D

signal cell_hovered(cell: Vector2i)
signal cell_clicked(cell: Vector2i)
signal unit_selected(unit: UnitActor)
signal unit_moved(unit: UnitActor, from_cell: Vector2i, to_cell: Vector2i)
signal selection_cleared()

const TERRAIN_IDS: Array[StringName] = [
	&"plain", &"mountain", &"building", &"ruin", &"wood",
	&"road", &"water", &"shore", &"bridge",
]

const DIRS: Array[Vector2i] = [
	Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT,
]

@export var map_size: Vector2i = Vector2i(20, 15)
@export var tile_size: int = 24
@export var show_grid_lines: bool = true
@export var draw_debug_tiles: bool = false
@export var ground_layer: TileMapLayer
@export var overlay: GridOverlay
@export var input_controller: BoardInputController
@export var playable_area_ref: ReferenceRect
@export var camera: Camera2D
@export var border_tiles: int = 12
@export var default_terrain: TerrainData
@export var border_terrain: TerrainData
@export var terrain_library: Dictionary[StringName, TerrainData] = {}
@export var units_container: Node
@export var active_faction: int = 0

var tiles: Dictionary[Vector2i, TerrainData] = {}
var units: Dictionary[Vector2i, UnitActor] = {}

var playable_rect: Rect2i = Rect2i(Vector2i.ZERO, Vector2i(20, 15))
var camera_bounds_rect: Rect2i = Rect2i(Vector2i.ZERO, Vector2i(20, 15))
var camera_bounds_world: Rect2 = Rect2()

var hovered_cell: Vector2i = Vector2i(-1, -1)
var selected_unit: UnitActor = null
var reachable_cells: Dictionary[Vector2i, int] = {}
var potential_attack_cells: Array[Vector2i] = []
var attack_cells: Array[Vector2i] = []
var came_from: Dictionary[Vector2i, Vector2i] = {}
var preview_path: Array[Vector2i] = []

func _ready() -> void:
	if overlay != null and overlay.board == null:
		overlay.board = self
	_ensure_terrain_library_defaults()
	_sync_rects_from_refs()
	_load_map_from_tilemap_or_fallback()
	register_existing_units()
	_request_redraw()
	call_deferred("_apply_camera_limits")

func _sync_rects_from_refs() -> void:
	var ts := float(tile_size)
	if playable_area_ref != null:
		var r := playable_area_ref.get_rect()
		var pos := Vector2i(floori(r.position.x / ts), floori(r.position.y / ts))
		var sz := Vector2i(maxi(1, roundi(r.size.x / ts)), maxi(1, roundi(r.size.y / ts)))
		playable_rect = Rect2i(pos, sz)
		map_size = sz
		playable_area_ref.hide()
	else:
		playable_rect = Rect2i(Vector2i.ZERO, map_size)

	var pad := maxi(0, border_tiles)
	camera_bounds_rect = playable_rect.grow(pad)
	var world_rect := Rect2(Vector2(camera_bounds_rect.position) * ts, Vector2(camera_bounds_rect.size) * ts)
	camera_bounds_world = Rect2(to_global(world_rect.position), world_rect.size)
	_apply_camera_limits()

func _apply_camera_limits() -> void:
	if camera == null or camera_bounds_world.size == Vector2.ZERO:
		return
	if camera.has_method("set_bounds_world"):
		camera.set_bounds_world(camera_bounds_world)
		return
	camera.limit_left = int(floor(camera_bounds_world.position.x))
	camera.limit_top = int(floor(camera_bounds_world.position.y))
	camera.limit_right = int(ceil(camera_bounds_world.end.x))
	camera.limit_bottom = int(ceil(camera_bounds_world.end.y))

func _request_redraw() -> void:
	queue_redraw()
	if overlay != null:
		overlay.queue_redraw()

func set_overlay_visibility(show_tiles: bool, show_arrow: bool, targets: Array[Vector2i] = []) -> void:
	if overlay == null:
		return
	overlay.highlights_visible = show_tiles
	overlay.arrow_visible = show_arrow
	overlay.pending_target_cells = targets.duplicate()
	_request_redraw()

func _ensure_terrain_library_defaults() -> void:
	for id in TERRAIN_IDS:
		if not terrain_library.has(id) or terrain_library[id] == null:
			terrain_library[id] = _make_fallback_terrain(id)

func register_existing_units(container: Node = units_container) -> void:
	units.clear()
	if container == null:
		return
	for child in container.get_children():
		if child is UnitActor:
			child.tile_size = float(tile_size)
			var cell := world_to_grid(child.global_position)
			if in_bounds(cell) and not is_occupied(cell):
				units[cell] = child
				child.grid_pos = cell
				child.global_position = grid_to_world(cell)
				child.apply_visuals()

func _load_map_from_tilemap_or_fallback() -> void:
	tiles.clear()
	if ground_layer != null and ground_layer.tile_set != null:
		var any_tile_found := false
		for y in range(playable_rect.position.y, playable_rect.end.y):
			for x in range(playable_rect.position.x, playable_rect.end.x):
				var cell := Vector2i(x, y)
				var tile_data := ground_layer.get_cell_tile_data(cell)
				if tile_data != null:
					any_tile_found = true
				tiles[cell] = _terrain_from_tile_data(tile_data)
		if any_tile_found:
			draw_debug_tiles = false
			return
	_fill_empty_fallback_map()

func _fill_empty_fallback_map() -> void:
	var fallback_plain: TerrainData = default_terrain if default_terrain != null else terrain_library[&"plain"]
	for y in range(playable_rect.position.y, playable_rect.end.y):
		for x in range(playable_rect.position.x, playable_rect.end.x):
			tiles[Vector2i(x, y)] = fallback_plain

func _terrain_from_tile_data(tile_data: TileData) -> TerrainData:
	if tile_data != null and tile_data.has_custom_data("terrain_id"):
		var raw_id: String = str(tile_data.get_custom_data("terrain_id")).strip_edges().to_lower()
		var key := StringName(raw_id)
		if terrain_library.has(key) and terrain_library[key] != null:
			return terrain_library[key]
	return default_terrain if default_terrain != null else terrain_library[&"plain"]

func _make_fallback_terrain(id: StringName = &"plain") -> TerrainData:
	var t := TerrainData.new()
	t.id = id
	t.display_name = String(id).capitalize()
	t.move_costs = {
		TerrainData.MoveType.FOOT: 1,
		TerrainData.MoveType.HOOVES: 1,
		TerrainData.MoveType.WHEELS: 1,
	}
	match id:
		&"plain", &"plains":
			t.defense_stars = 1
			t.debug_color = Color(0.38, 0.62, 0.30)
		&"road":
			t.defense_stars = 0
			t.debug_color = Color(0.68, 0.60, 0.45)
		&"wood", &"woods":
			t.defense_stars = 2
			t.move_costs[TerrainData.MoveType.FOOT] = 2
			t.move_costs[TerrainData.MoveType.HOOVES] = 2
			t.move_costs[TerrainData.MoveType.WHEELS] = -1
			t.debug_color = Color(0.18, 0.42, 0.22)
		&"mountain":
			t.defense_stars = 4
			t.blocks_los = true
			t.move_costs[TerrainData.MoveType.FOOT] = 2
			t.move_costs[TerrainData.MoveType.HOOVES] = 2
			t.move_costs[TerrainData.MoveType.WHEELS] = -1
			t.debug_color = Color(0.46, 0.44, 0.42)
		&"building":
			t.defense_stars = 3
			t.debug_color = Color(0.75, 0.72, 0.66)
		&"ruin":
			t.defense_stars = 2
			t.debug_color = Color(0.55, 0.52, 0.46)
		&"shore":
			t.defense_stars = 1
			t.debug_color = Color(0.78, 0.72, 0.50)
		&"water":
			t.defense_stars = 0
			t.move_costs[TerrainData.MoveType.FOOT] = 3
			t.move_costs[TerrainData.MoveType.HOOVES] = 3
			t.move_costs[TerrainData.MoveType.WHEELS] = -1
			t.debug_color = Color(0.18, 0.42, 0.72)
		&"bridge":
			t.defense_stars = 0
			t.debug_color = Color(0.52, 0.34, 0.20)
	return t

func select_unit(unit: UnitActor) -> void:
	selected_unit = unit
	display_available_action_tiles(unit)
	unit_selected.emit(unit)

func display_available_action_tiles(unit: UnitActor) -> void:
	_compute_bfs_range(unit)
	_compute_attack_tiles(unit)
	_update_path_preview(hovered_cell)
	set_overlay_visibility(true, true, [])

func get_attackable_enemies_from(unit: UnitActor, from_cell: Vector2i) -> Array[Vector2i]:
	var targets: Array[Vector2i] = []
	if unit == null or unit.data == null:
		return targets
	var min_rng: int = unit.data.min_range
	var max_rng: int = unit.data.max_range
	for y in range(from_cell.y - max_rng, from_cell.y + max_rng + 1):
		for x in range(from_cell.x - max_rng, from_cell.x + max_rng + 1):
			var target := Vector2i(x, y)
			if not in_bounds(target):
				continue
			var dist := absi(target.x - from_cell.x) + absi(target.y - from_cell.y)
			if dist < min_rng or dist > max_rng:
				continue
			var occupant := get_unit(target)
			if occupant != null and occupant.faction != unit.faction:
				targets.append(target)
	return targets

func get_best_attack_launch_cell(unit: UnitActor, target_cell: Vector2i) -> Vector2i:
	var candidates := get_attack_launch_candidates(unit, target_cell)
	return Vector2i(-1, -1) if candidates.is_empty() else candidates[0]

func get_attack_launch_candidates(unit: UnitActor, target_cell: Vector2i) -> Array[Vector2i]:
	var candidates: Array[Vector2i] = []
	if unit == null or unit.data == null:
		return candidates
	var min_rng: int = unit.data.min_range
	var max_rng: int = unit.data.max_range

	for cell: Vector2i in reachable_cells.keys():
		if cell != unit.grid_pos and is_occupied(cell):
			continue
		var dist := absi(cell.x - target_cell.x) + absi(cell.y - target_cell.y)
		if dist < min_rng or dist > max_rng:
			continue
		candidates.append(cell)

	candidates.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		if a == unit.grid_pos:
			return true
		if b == unit.grid_pos:
			return false
		var rem_a: int = reachable_cells.get(a, -1)
		var rem_b: int = reachable_cells.get(b, -1)
		if rem_a != rem_b:
			return rem_a > rem_b
		var d_a := absi(a.x - target_cell.x) + absi(a.y - target_cell.y)
		var d_b := absi(b.x - target_cell.x) + absi(b.y - target_cell.y)
		if d_a != d_b:
			return d_a < d_b
		return a.distance_squared_to(target_cell) < b.distance_squared_to(target_cell)
	)
	return candidates

func _compute_attack_tiles(unit: UnitActor) -> void:
	potential_attack_cells.clear()
	attack_cells.clear()
	if unit == null or unit.data == null or unit.has_acted:
		return

	var min_rng: int = unit.data.min_range
	var max_rng: int = unit.data.max_range
	var origins: Array[Vector2i] = [unit.grid_pos]
	for cell: Vector2i in reachable_cells.keys():
		if cell != unit.grid_pos and not is_occupied(cell):
			origins.append(cell)

	var seen_potential: Dictionary[Vector2i, bool] = {}
	var seen_enemies: Dictionary[Vector2i, bool] = {}
	for origin: Vector2i in origins:
		for y in range(origin.y - max_rng, origin.y + max_rng + 1):
			for x in range(origin.x - max_rng, origin.x + max_rng + 1):
				var target := Vector2i(x, y)
				if not in_bounds(target):
					continue
				var dist := absi(target.x - origin.x) + absi(target.y - origin.y)
				if dist < min_rng or dist > max_rng:
					continue
				if not seen_potential.has(target):
					seen_potential[target] = true
					potential_attack_cells.append(target)
				var occupant := get_unit(target)
				if occupant != null and occupant.faction != unit.faction and not seen_enemies.has(target):
					seen_enemies[target] = true
					attack_cells.append(target)

func clear_highlights() -> void:
	reachable_cells.clear()
	potential_attack_cells.clear()
	attack_cells.clear()
	came_from.clear()
	preview_path.clear()
	set_overlay_visibility(false, false, [])

func clear_selection() -> void:
	selected_unit = null
	clear_highlights()
	selection_cleared.emit()

func _compute_bfs_range(unit: UnitActor) -> void:
	reachable_cells.clear()
	came_from.clear()
	if unit == null or unit.data == null:
		return

	var start := unit.grid_pos
	var max_mp := unit.data.move_range
	var move_type := unit.data.move_type

	reachable_cells[start] = max_mp
	var frontier: Array[Vector2i] = [start]

	while not frontier.is_empty():
		var best_idx := 0
		var best_mp: int = reachable_cells[frontier[0]]
		for i in range(1, frontier.size()):
			var mp: int = reachable_cells[frontier[i]]
			if mp > best_mp:
				best_mp = mp
				best_idx = i
		var current: Vector2i = frontier[best_idx]
		frontier.remove_at(best_idx)

		var current_mp: int = reachable_cells.get(current, -1)
		if current_mp <= 0:
			continue

		for dir in DIRS:
			var next_cell: Vector2i = current + dir
			if not in_bounds(next_cell):
				continue
			var occupant := get_unit(next_cell)
			if occupant != null and occupant.faction != unit.faction:
				continue
			var cost := get_move_cost(next_cell, move_type)
			if cost < 0 or cost >= 99:
				continue
			var next_mp := current_mp - cost
			if next_mp < 0:
				continue
			if not reachable_cells.has(next_cell) or next_mp > reachable_cells[next_cell]:
				reachable_cells[next_cell] = next_mp
				came_from[next_cell] = current
				if not frontier.has(next_cell):
					frontier.append(next_cell)

	for cell in reachable_cells.keys():
		if cell != start and is_occupied(cell):
			reachable_cells.erase(cell)

func _update_path_preview(target: Vector2i) -> void:
	preview_path.clear()
	if selected_unit == null or not reachable_cells.has(target):
		return
	var path: Array[Vector2i] = []
	var curr := target
	var guard := 0
	while curr != selected_unit.grid_pos and came_from.has(curr) and guard < 256:
		path.append(curr)
		curr = came_from[curr]
		guard += 1
	path.append(selected_unit.grid_pos)
	path.reverse()
	preview_path = path

func set_path_preview_for_target(target_cell: Vector2i, preferred_launch: Vector2i = Vector2i(-1, -1)) -> void:
	preview_path.clear()
	if selected_unit == null:
		return
	var launch_cell := preferred_launch
	if launch_cell == Vector2i(-1, -1) or not reachable_cells.has(launch_cell):
		launch_cell = get_best_attack_launch_cell(selected_unit, target_cell)
	if launch_cell != Vector2i(-1, -1) and reachable_cells.has(launch_cell):
		_update_path_preview(launch_cell)

func _draw() -> void:
	if not draw_debug_tiles:
		return
	for cell: Vector2i in tiles:
		var rect := Rect2(Vector2(cell * tile_size), Vector2(tile_size, tile_size))
		var col: Color = tiles[cell].debug_color
		if (cell.x + cell.y) % 2 == 0:
			col = col.lightened(0.06)
		draw_rect(rect, col, true)

func in_bounds(cell: Vector2i) -> bool: return playable_rect.has_point(cell)
func in_extended_bounds(cell: Vector2i) -> bool: return camera_bounds_rect.has_point(cell)
func grid_to_world(cell: Vector2i) -> Vector2: return Vector2(cell * tile_size) + Vector2(tile_size, tile_size) * 0.5
func world_to_grid(world_pos: Vector2) -> Vector2i:
	var local_pos := to_local(world_pos)
	return Vector2i(floori(local_pos.x / tile_size), floori(local_pos.y / tile_size))
func get_terrain(cell: Vector2i) -> TerrainData: return tiles.get(cell, null)
func get_display_terrain(cell: Vector2i) -> TerrainData:
	return get_terrain(cell) if in_bounds(cell) else (border_terrain if in_extended_bounds(cell) else null)
func get_move_cost(cell: Vector2i, move_type: TerrainData.MoveType) -> int:
	var t := get_terrain(cell)
	if t == null:
		return -1
	if t.has_method(&"get_move_cost"):
		return t.get_move_cost(move_type)
	return 1
func get_unit(cell: Vector2i) -> UnitActor: return units.get(cell, null)
func is_occupied(cell: Vector2i) -> bool: return units.has(cell)

func set_unit(cell: Vector2i, unit: UnitActor) -> void:
	if not in_bounds(cell) or is_occupied(cell):
		return
	unit.tile_size = float(tile_size)
	units[cell] = unit
	unit.grid_pos = cell
	unit.global_position = grid_to_world(cell)
	unit.apply_visuals()

func move_unit(from: Vector2i, to: Vector2i) -> void:
	if not units.has(from) or is_occupied(to):
		return
	var unit: UnitActor = units[from]
	units.erase(from)
	units[to] = unit
	unit.grid_pos = to
	unit.global_position = grid_to_world(to)
	unit.queue_redraw()
