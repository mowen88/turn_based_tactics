class_name BoardInputController
extends Node

enum Phase {
	IDLE,
	SELECTING_ACTION_TILE,     # Steps 1-3: tiles + arrow visible
	ATTACK_DAMAGE_PREVIEW,     # Step 4a: damage popup shown, tiles + arrow visible
	MENU_ATTACK_WAIT_CANCEL,     # Step 4b / Step 7: menu open, tiles + arrow hidden
	MENU_WAIT_CANCEL,            # Step 6: move-only menu open, tiles + arrow hidden
	PENDING_TARGET_SELECTION,    # Step 7 -> Attack: crimson pending targets highlighted
}

signal move_menu_requested(
	unit: UnitActor,
	dest_cell: Vector2i,
	can_fire: bool,
	can_charge: bool,
	can_square: bool,
	can_reform: bool
)
signal attack_damage_popup_requested(
	attacker: UnitActor,
	target_cell: Vector2i,
	target_unit: UnitActor,
	launch_cell: Vector2i,
	attack_kind: String
)
signal attack_menu_requested(
	attacker: UnitActor,
	target_cell: Vector2i,
	target_unit: UnitActor,
	launch_cell: Vector2i,
	can_fire: bool,
	can_charge: bool
)
signal attack_confirmed(attacker: UnitActor, target_cell: Vector2i, target_unit: UnitActor, attack_kind: String)
signal inspect_requested(cell: Vector2i, terrain: TerrainData, unit: UnitActor)
signal action_ui_cleared()

@export var board: GridBoard
@export var camera: Camera

var phase: Phase = Phase.IDLE
var staged_move_cell: Vector2i = Vector2i(-1, -1)
var staged_target_cell: Vector2i = Vector2i(-1, -1)
var staged_launch_cell: Vector2i = Vector2i(-1, -1)
var staged_attack_kind: String = "FIRE"
var move_attack_targets: Array[Vector2i] = []
var input_locked: bool = false
var _resolving_action: bool = false

func _ready() -> void:
	if board == null and get_parent() is GridBoard:
		board = get_parent() as GridBoard

func _unhandled_input(event: InputEvent) -> void:
	if board == null or input_locked or _resolving_action:
		return

	if event is InputEventMouseMotion:
		_handle_hover(_screen_to_grid(event.position))
		return

	if event is InputEventMouseButton and event.pressed:
		var cell := _screen_to_grid(event.position)
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_handle_right_click(cell)
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			_handle_left_click(cell)
			get_viewport().set_input_as_handled()

func _screen_to_grid(screen_pos: Vector2) -> Vector2i:
	var world_pos := board.get_canvas_transform().affine_inverse() * screen_pos
	return board.world_to_grid(world_pos)

func _is_extended_bounds(cell: Vector2i) -> bool:
	return board.in_extended_bounds(cell) if board.has_method(&"in_extended_bounds") else board.in_bounds(cell)

func _handle_hover(cell: Vector2i) -> void:
	board.hovered_cell = cell

	if phase == Phase.SELECTING_ACTION_TILE and board.selected_unit != null:
		board.preview_path.clear()
		if board.in_bounds(cell):
			board.cell_hovered.emit(cell)
			var enemy := _enemy_at(cell)
			if enemy != null and board.attack_cells.has(cell):
				board.set_path_preview_for_target(cell)
				board.set_overlay_visibility(true, true, [])
			elif board.reachable_cells.has(cell) and not board.is_occupied(cell):
				board._update_path_preview(cell)
				board.set_overlay_visibility(true, true, [])
			else:
				board.set_overlay_visibility(true, false, [])
		else:
			board.set_overlay_visibility(true, false, [])
		return

	board._request_redraw()

func _handle_right_click(cell: Vector2i) -> void:
	cancel_to_idle()
	if _is_extended_bounds(cell):
		var terrain := board.get_display_terrain(cell)
		var unit := board.get_unit(cell) if board.in_bounds(cell) else null
		inspect_requested.emit(cell, terrain, unit)

func _handle_left_click(cell: Vector2i) -> void:
	if not board.in_bounds(cell):
		match phase:
			Phase.ATTACK_DAMAGE_PREVIEW, \
			Phase.MENU_ATTACK_WAIT_CANCEL, \
			Phase.MENU_WAIT_CANCEL, \
			Phase.PENDING_TARGET_SELECTION:
				_return_to_tile_selection()
			_:
				cancel_to_idle()
		return

	board.hovered_cell = cell
	board.cell_clicked.emit(cell)

	match phase:
		Phase.ATTACK_DAMAGE_PREVIEW:
			if cell == staged_target_cell:
				var enemy := _enemy_at(cell)
				if enemy != null:
					var caps := _get_attack_capabilities(board.selected_unit, staged_launch_cell, cell)
					phase = Phase.MENU_ATTACK_WAIT_CANCEL
					board.set_overlay_visibility(false, false, [])
					attack_menu_requested.emit(
						board.selected_unit,
						cell,
						enemy,
						staged_launch_cell,
						caps.can_fire,
						caps.can_charge
					)
					return
			_return_to_tile_selection()

		Phase.MENU_ATTACK_WAIT_CANCEL, Phase.MENU_WAIT_CANCEL:
			_return_to_tile_selection()

		Phase.PENDING_TARGET_SELECTION:
			if move_attack_targets.has(cell):
				var enemy := _enemy_at(cell)
				if enemy != null:
					_resolving_action = true
					_execute_move_and_attack(staged_move_cell, cell, enemy, staged_attack_kind)
					_resolving_action = false
					return
			_return_to_tile_selection()

		Phase.SELECTING_ACTION_TILE, Phase.IDLE:
			var unit := board.selected_unit
			if unit != null:
				var enemy := _enemy_at(cell)
				if enemy != null and board.attack_cells.has(cell):
					staged_move_cell = Vector2i(-1, -1)
					staged_target_cell = cell
					staged_launch_cell = board.get_best_attack_launch_cell(unit, cell)
					var caps := _get_attack_capabilities(unit, staged_launch_cell, cell)
					staged_attack_kind = "CHARGE" if (caps.can_charge and not caps.can_fire) else "FIRE"
					board.set_path_preview_for_target(cell, staged_launch_cell)
					board.set_overlay_visibility(true, true, [])
					phase = Phase.ATTACK_DAMAGE_PREVIEW
					attack_damage_popup_requested.emit(unit, cell, enemy, staged_launch_cell, staged_attack_kind)
					return

				var is_own_cell := cell == unit.grid_pos
				var is_free_reachable := board.reachable_cells.has(cell) and not board.is_occupied(cell)
				if is_own_cell or is_free_reachable:
					staged_move_cell = cell
					staged_launch_cell = cell
					staged_target_cell = Vector2i(-1, -1)
					move_attack_targets = board.get_attackable_enemies_from(unit, cell)
					var can_fire := false
					var can_charge := false
					for t_cell: Vector2i in move_attack_targets:
						var caps := _get_attack_capabilities(unit, cell, t_cell)
						can_fire = can_fire or caps.can_fire
						can_charge = can_charge or caps.can_charge
					var can_square := unit.can_form_square() and not unit.in_square
					var can_reform := unit.morale_state == UnitActor.MoraleState.DISORDERED
					board._update_path_preview(cell)
					board.set_overlay_visibility(false, false, [])
					if move_attack_targets.is_empty():
						phase = Phase.MENU_WAIT_CANCEL
					else:
						phase = Phase.MENU_ATTACK_WAIT_CANCEL
					move_menu_requested.emit(unit, cell, can_fire, can_charge, can_square, can_reform)
					return

			var clicked := board.get_unit(cell)
			if clicked != null and clicked.faction == board.active_faction and not clicked.has_acted:
				_clear_staging()
				phase = Phase.SELECTING_ACTION_TILE
				board.select_unit(clicked)
			else:
				cancel_to_idle()

func _get_attack_capabilities(unit: UnitActor, from_cell: Vector2i, target_cell: Vector2i) -> Dictionary:
	if unit == null or unit.data == null or not board.in_bounds(from_cell):
		return {"can_fire": false, "can_charge": false}
	var dist := absi(target_cell.x - from_cell.x) + absi(target_cell.y - from_cell.y)
	var in_range := dist >= unit.data.min_attack_range and dist <= unit.data.max_attack_range
	var is_adjacent := dist == 1
	return {
		"can_fire": in_range,
		"can_charge": is_adjacent,
	}

# --- Menu Callbacks (called by GameScene) ---

func on_menu_wait_pressed() -> void:
	if _resolving_action:
		return
	_resolving_action = true

	var unit := board.selected_unit
	if unit == null or not is_instance_valid(unit):
		_resolving_action = false
		_return_to_tile_selection()
		return

	var dest := _resolve_staged_dest(unit)
	if dest != unit.grid_pos and (not board.reachable_cells.has(dest) or board.is_occupied(dest)):
		push_warning("[Action] WAIT rejected: dest %s not reachable/free" % dest)
		_resolving_action = false
		_return_to_tile_selection()
		return

	_execute_move_and_finish(unit, dest)
	_resolving_action = false

func on_menu_square_pressed() -> void:
	if _resolving_action:
		return
	_resolving_action = true

	var unit := board.selected_unit
	if unit == null or not is_instance_valid(unit):
		_resolving_action = false
		_return_to_tile_selection()
		return

	var dest := _resolve_staged_dest(unit)
	var from := unit.grid_pos
	if dest != from and not _commit_unit_move(unit, from, dest):
		_resolving_action = false
		_return_to_tile_selection()
		return

	unit.form_square()
	cancel_to_idle()
	_resolving_action = false

func on_menu_reform_pressed() -> void:
	if _resolving_action:
		return
	_resolving_action = true

	var unit := board.selected_unit
	if unit == null or not is_instance_valid(unit):
		_resolving_action = false
		_return_to_tile_selection()
		return

	var dest := _resolve_staged_dest(unit)
	var from := unit.grid_pos
	if dest != from and not _commit_unit_move(unit, from, dest):
		_resolving_action = false
		_return_to_tile_selection()
		return

	unit.reform()
	cancel_to_idle()
	_resolving_action = false

func on_menu_fire_pressed() -> void:
	_commit_attack_kind("FIRE")

func on_menu_charge_pressed() -> void:
	_commit_attack_kind("CHARGE")

func on_menu_attack_pressed() -> void:
	_commit_attack_kind(staged_attack_kind)

func _commit_attack_kind(kind: String) -> void:
	if _resolving_action:
		return
	_resolving_action = true
	staged_attack_kind = kind

	var unit := board.selected_unit
	if unit == null or not is_instance_valid(unit):
		_resolving_action = false
		_return_to_tile_selection()
		return

	if phase == Phase.MENU_ATTACK_WAIT_CANCEL and board.in_bounds(staged_target_cell):
		var enemy := _enemy_at(staged_target_cell)
		if enemy != null and is_instance_valid(enemy):
			var launch := staged_launch_cell if board.in_bounds(staged_launch_cell) else unit.grid_pos
			_execute_move_and_attack(launch, staged_target_cell, enemy, kind)
			_resolving_action = false
			return
		push_warning("[Action] ATTACK bailed: enemy missing at %s" % staged_target_cell)

	if board.in_bounds(staged_move_cell):
		move_attack_targets = board.get_attackable_enemies_from(unit, staged_move_cell)
		if move_attack_targets.size() == 1:
			var target_cell := move_attack_targets[0]
			var enemy := _enemy_at(target_cell)
			if enemy != null and is_instance_valid(enemy):
				_execute_move_and_attack(staged_move_cell, target_cell, enemy, kind)
				_resolving_action = false
				return
		if move_attack_targets.size() > 1:
			phase = Phase.PENDING_TARGET_SELECTION
			board.preview_path.clear()
			board.set_overlay_visibility(false, false, move_attack_targets)
			_resolving_action = false
			return
		push_warning("[Action] ATTACK bailed: no targets from move_cell %s" % staged_move_cell)

	_resolving_action = false
	_return_to_tile_selection()

func _resolve_staged_dest(unit: UnitActor) -> Vector2i:
	if board.in_bounds(staged_move_cell):
		return staged_move_cell
	if board.in_bounds(staged_launch_cell):
		return staged_launch_cell
	return unit.grid_pos

func on_menu_cancel_or_dismissed() -> void:
	if _resolving_action:
		return
	if phase == Phase.MENU_ATTACK_WAIT_CANCEL and board.in_bounds(staged_target_cell):
		var enemy := _enemy_at(staged_target_cell)
		if enemy != null:
			phase = Phase.ATTACK_DAMAGE_PREVIEW
			board.set_path_preview_for_target(staged_target_cell, staged_launch_cell)
			board.set_overlay_visibility(true, true, [])
			attack_damage_popup_requested.emit(
				board.selected_unit,
				staged_target_cell,
				enemy,
				staged_launch_cell,
				staged_attack_kind
			)
			return
	_return_to_tile_selection()

func has_pending_attack() -> bool:
	return board != null and board.in_bounds(staged_target_cell)

func get_current_anchor_cell() -> Vector2i:
	if board != null and board.in_bounds(staged_target_cell):
		return staged_target_cell
	if board != null and board.in_bounds(staged_move_cell):
		return staged_move_cell
	if board != null and board.selected_unit != null:
		return board.selected_unit.grid_pos
	return Vector2i(-1, -1)

func cycle_attack_launch_position() -> void:
	if board == null or board.selected_unit == null or not board.in_bounds(staged_target_cell):
		return
	var candidates := board.get_attack_launch_candidates(board.selected_unit, staged_target_cell)
	if candidates.is_empty():
		return
	var idx := candidates.find(staged_launch_cell)
	staged_launch_cell = candidates[(idx + 1) % candidates.size()]
	board.set_path_preview_for_target(staged_target_cell, staged_launch_cell)

func clear_pending_actions() -> void:
	cancel_to_idle()

func cancel_interaction() -> void:
	cancel_to_idle()

func _return_to_tile_selection() -> void:
	_clear_staging()
	action_ui_cleared.emit()
	if board.selected_unit != null:
		phase = Phase.SELECTING_ACTION_TILE
		board.display_available_action_tiles(board.selected_unit)
	else:
		phase = Phase.IDLE
		board.clear_highlights()

func cancel_to_idle() -> void:
	_clear_staging()
	phase = Phase.IDLE
	action_ui_cleared.emit()
	board.clear_selection()

func _clear_staging() -> void:
	staged_move_cell = Vector2i(-1, -1)
	staged_target_cell = Vector2i(-1, -1)
	staged_launch_cell = Vector2i(-1, -1)
	staged_attack_kind = "FIRE"
	move_attack_targets.clear()

func _execute_move_and_finish(unit: UnitActor, dest: Vector2i) -> void:
	if unit == null or not is_instance_valid(unit):
		_return_to_tile_selection()
		return

	var from := unit.grid_pos
	var resolved_dest := _resolve_move_dest(unit, dest)
	if resolved_dest != from:
		if not _commit_unit_move(unit, from, resolved_dest):
			_return_to_tile_selection()
			return

	unit.mark_acted()
	cancel_to_idle()

func _execute_move_and_attack(dest: Vector2i, target_cell: Vector2i, defender: UnitActor, attack_kind: String) -> void:
	var attacker := board.selected_unit
	if attacker == null or not is_instance_valid(attacker) or defender == null or not is_instance_valid(defender):
		_return_to_tile_selection()
		return

	var from := attacker.grid_pos
	var resolved_dest := _resolve_move_dest(attacker, dest)
	if resolved_dest != from:
		if not _commit_unit_move(attacker, from, resolved_dest):
			_return_to_tile_selection()
			return

	attacker.mark_acted()
	cancel_to_idle()
	attack_confirmed.emit(attacker, target_cell, defender, attack_kind)

func _resolve_move_dest(unit: UnitActor, dest: Vector2i) -> Vector2i:
	if board != null and board.in_bounds(dest):
		return dest
	return unit.grid_pos

func _commit_unit_move(unit: UnitActor, from: Vector2i, dest: Vector2i) -> bool:
	if board == null or not board.in_bounds(dest):
		push_warning("[Action] Move rejected: out of bounds %s" % dest)
		return false
	if not board.reachable_cells.has(dest):
		push_warning("[Action] Move rejected: %s not in reachable_cells" % dest)
		return false
	if board.is_occupied(dest):
		push_warning("[Action] Move rejected: %s is occupied" % dest)
		return false

	board.move_unit(from, dest)
	unit.has_moved = true
	board.unit_moved.emit(unit, from, dest)
	return true

func _enemy_at(cell: Vector2i) -> UnitActor:
	if board.selected_unit == null:
		return null
	var u := board.get_unit(cell)
	return u if (u != null and u.faction != board.selected_unit.faction) else null
