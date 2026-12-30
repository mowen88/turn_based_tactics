class_name GameScene
extends Node2D

@export var combat_rules: CombatRules

@onready var input_controller: BoardInputController = $GridBoard/BoardInputController
@onready var grid_board: GridBoard = $GridBoard
@onready var turn_manager: TurnManager = $TurnManager
@onready var camera: Camera = $Camera
@onready var tile_info_layer: TileInfoLayer = $TileInfoLayer
@onready var hud_layer: HUDLayer = $HUDLayer

func _ready() -> void:
	input_controller.inspect_requested.connect(_on_inspect_requested)
	input_controller.action_ui_cleared.connect(_on_action_ui_cleared)
	input_controller.move_menu_requested.connect(_on_move_menu_requested)
	input_controller.attack_damage_popup_requested.connect(_on_attack_damage_popup_requested)
	input_controller.attack_menu_requested.connect(_on_attack_menu_requested)
	input_controller.attack_confirmed.connect(_on_attack_confirmed)

	grid_board.cell_clicked.connect(_on_cell_clicked)
	if grid_board.has_signal(&"selection_cleared"):
		grid_board.selection_cleared.connect(tile_info_layer.hide_inspect)

	tile_info_layer.closed.connect(_on_tile_info_closed)
	hud_layer.end_turn_requested.connect(_on_end_turn_requested)

	if hud_layer.has_signal(&"action_confirm_requested"):
		hud_layer.action_confirm_requested.connect(_on_action_confirm_requested)
	if hud_layer.has_signal(&"action_wait_requested"):
		hud_layer.action_wait_requested.connect(_on_action_wait_requested)
	if hud_layer.has_signal(&"action_cycle_requested"):
		hud_layer.action_cycle_requested.connect(_on_action_cycle_requested)
	if hud_layer.has_signal(&"action_cancel_requested"):
		hud_layer.action_cancel_requested.connect(_on_action_cancel_requested)

func _on_action_cancel_requested() -> void:
	if input_controller.has_method(&"on_menu_cancel_or_dismissed"):
		input_controller.on_menu_cancel_or_dismissed()
	elif input_controller.has_method(&"clear_pending_actions"):
		input_controller.clear_pending_actions()

func _on_move_menu_requested(unit: UnitActor, dest_cell: Vector2i, can_attack: bool) -> void:
	if unit == null:
		return
	tile_info_layer.hide_inspect()

	var est_damage := -1
	if can_attack and combat_rules != null:
		var targets := grid_board.get_attackable_enemies_from(unit, dest_cell)
		if not targets.is_empty():
			var defender := grid_board.get_unit(targets[0])
			if defender != null:
				var def_terrain: TerrainData = grid_board.get_terrain(defender.grid_pos)
				est_damage = combat_rules.compute_attack_damage(unit, defender, def_terrain)

	hud_layer.show_actions_for_move(_unit_to_screen_pos(unit), dest_cell, can_attack, est_damage)

func _on_attack_damage_popup_requested(
	attacker: UnitActor,
	_target_cell: Vector2i,
	target_unit: UnitActor,
	launch_cell: Vector2i
) -> void:
	if attacker == null or target_unit == null:
		return
	tile_info_layer.hide_inspect()

	var est_dmg := 0
	if combat_rules != null:
		var def_terrain: TerrainData = grid_board.get_terrain(target_unit.grid_pos)
		est_dmg = combat_rules.compute_attack_damage(attacker, target_unit, def_terrain)

	if hud_layer.has_method(&"show_damage_popup"):
		hud_layer.show_damage_popup(_unit_to_screen_pos(target_unit), est_dmg, launch_cell)
	else:
		hud_layer.show_actions_for_attack(_unit_to_screen_pos(attacker), est_dmg, launch_cell, false)

func _on_attack_menu_requested(
	attacker: UnitActor,
	_target_cell: Vector2i,
	target_unit: UnitActor,
	launch_cell: Vector2i
) -> void:
	if attacker == null:
		return
	tile_info_layer.hide_inspect()

	var est_dmg := 0
	if combat_rules != null and target_unit != null:
		var def_terrain: TerrainData = grid_board.get_terrain(target_unit.grid_pos)
		est_dmg = combat_rules.compute_attack_damage(attacker, target_unit, def_terrain)

	hud_layer.show_actions_for_attack(_unit_to_screen_pos(attacker), est_dmg, launch_cell, false)

func _on_action_ui_cleared() -> void:
	tile_info_layer.hide_inspect()
	hud_layer.hide_actions_menu()
	if hud_layer.has_method(&"hide_damage_popup"):
		hud_layer.hide_damage_popup()

func _on_action_confirm_requested() -> void:
	input_controller.on_menu_attack_pressed()

func _on_action_wait_requested() -> void:
	input_controller.on_menu_wait_pressed()

func _on_action_cycle_requested() -> void:
	if input_controller.has_method(&"cycle_attack_launch_position"):
		input_controller.cycle_attack_launch_position()
		if input_controller.has_pending_attack() and grid_board.selected_unit != null:
			_on_attack_menu_requested(
				grid_board.selected_unit,
				input_controller.staged_target_cell,
				grid_board.get_unit(input_controller.staged_target_cell),
				input_controller.staged_launch_cell
			)

func _on_attack_confirmed(attacker: UnitActor, _target_cell: Vector2i, defender: UnitActor) -> void:
	if attacker == null or not is_instance_valid(attacker) or defender == null or not is_instance_valid(defender):
		return
	if combat_rules == null:
		push_warning("[GameScene] combat_rules is not assigned; combat skipped")
		return

	hud_layer.hide_actions_menu()
	if hud_layer.has_method(&"hide_damage_popup"):
		hud_layer.hide_damage_popup()

	var def_terrain: TerrainData = grid_board.get_terrain(defender.grid_pos)
	var dmg: int = combat_rules.compute_attack_damage(attacker, defender, def_terrain)
	_apply_damage(defender, dmg)

	if (
		combat_rules.allow_counterattack
		and is_instance_valid(defender)
		and defender.hp > 0
		and _can_counterattack(defender, attacker)
	):
		var atk_terrain: TerrainData = grid_board.get_terrain(attacker.grid_pos)
		var raw_counter: float = float(combat_rules.compute_attack_damage(defender, attacker, atk_terrain))
		var counter_dmg: int = maxi(combat_rules.min_damage, int(round(raw_counter * combat_rules.counter_damage_scale)))
		_apply_damage(attacker, counter_dmg)

	grid_board._request_redraw()

func _apply_damage(unit: UnitActor, amount: int) -> void:
	if unit == null or not is_instance_valid(unit):
		return
	unit.hp = maxi(0, unit.hp - amount)
	unit.queue_redraw()
	if unit.hp <= 0:
		grid_board.units.erase(unit.grid_pos)
		unit.queue_free()

func _can_counterattack(defender: UnitActor, attacker: UnitActor) -> bool:
	if defender == null or defender.data == null or attacker == null:
		return false
	var min_rng: int = defender.data.min_range
	var max_rng: int = defender.data.max_range
	var dist := absi(defender.grid_pos.x - attacker.grid_pos.x) + absi(defender.grid_pos.y - attacker.grid_pos.y)
	return dist >= min_rng and dist <= max_rng

func _unit_to_screen_pos(unit: UnitActor) -> Vector2:
	return get_viewport().get_canvas_transform() * unit.global_position

func _on_inspect_requested(cell: Vector2i, terrain: TerrainData, unit: UnitActor) -> void:
	camera.camera_locked = true
	tile_info_layer.show_inspect(cell, terrain, unit)

func _on_cell_clicked(_cell: Vector2i) -> void:
	tile_info_layer.hide_inspect()

func _on_tile_info_closed() -> void:
	camera.camera_locked = false
	var mouse_pos := get_viewport().get_mouse_position()
	var world_pos := grid_board.get_canvas_transform().affine_inverse() * mouse_pos
	var cell := grid_board.world_to_grid(world_pos)
	grid_board.hovered_cell = cell if grid_board.in_bounds(cell) else Vector2i(-1, -1)
	grid_board._update_path_preview(grid_board.hovered_cell)
	grid_board._request_redraw()

func _on_end_turn_requested() -> void:
	_on_action_ui_cleared()
	input_controller.cancel_to_idle()

	if turn_manager.has_method(&"end_turn"):
		turn_manager.end_turn()
	elif turn_manager.has_method(&"next_turn"):
		turn_manager.next_turn()
