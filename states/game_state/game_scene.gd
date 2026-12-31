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
	if hud_layer.has_signal(&"action_fire_requested"):
		hud_layer.action_fire_requested.connect(_on_action_fire_requested)
	if hud_layer.has_signal(&"action_charge_requested"):
		hud_layer.action_charge_requested.connect(_on_action_charge_requested)
	if hud_layer.has_signal(&"action_square_requested"):
		hud_layer.action_square_requested.connect(_on_action_square_requested)
	if hud_layer.has_signal(&"action_reform_requested"):
		hud_layer.action_reform_requested.connect(_on_action_reform_requested)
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

func _on_move_menu_requested(
	unit: UnitActor,
	dest_cell: Vector2i,
	can_fire: bool,
	can_charge: bool,
	can_square: bool,
	can_reform: bool
) -> void:
	if unit == null:
		return
	tile_info_layer.hide_inspect()

	var has_attack := can_fire or can_charge
	var est_damage := -1
	if has_attack and combat_rules != null:
		var targets := grid_board.get_attackable_enemies_from(unit, dest_cell)
		if not targets.is_empty():
			var defender := grid_board.get_unit(targets[0])
			if defender != null:
				var def_terrain: TerrainData = grid_board.get_terrain(defender.grid_pos)
				est_damage = combat_rules.compute_attack_damage(unit, defender, def_terrain)

	var anchor_pos := _cell_to_screen_pos(dest_cell)
	hud_layer.show_actions_for_move(
		anchor_pos,
		dest_cell,
		can_fire,
		can_charge,
		est_damage,
		can_square,
		can_reform
	)

func _on_attack_damage_popup_requested(
	attacker: UnitActor,
	target_cell: Vector2i,
	target_unit: UnitActor,
	launch_cell: Vector2i,
	attack_kind: String = ""
) -> void:
	if attacker == null or target_unit == null:
		return
	tile_info_layer.hide_inspect()

	var est_dmg := 0
	if combat_rules != null:
		var def_terrain: TerrainData = grid_board.get_terrain(target_unit.grid_pos)
		est_dmg = combat_rules.compute_attack_damage(attacker, target_unit, def_terrain)

	var anchor_pos := _cell_to_screen_pos(target_cell)
	if hud_layer.has_method(&"show_damage_popup"):
		hud_layer.show_damage_popup(anchor_pos, est_dmg, launch_cell, target_cell, attack_kind)
	else:
		hud_layer.show_actions_for_attack(anchor_pos, est_dmg, launch_cell, false, target_cell)

func _on_attack_menu_requested(
	attacker: UnitActor,
	target_cell: Vector2i,
	target_unit: UnitActor,
	launch_cell: Vector2i,
	can_fire: bool = true,
	can_charge: bool = false
) -> void:
	if attacker == null:
		return
	tile_info_layer.hide_inspect()

	var est_dmg := 0
	if combat_rules != null and target_unit != null:
		var def_terrain: TerrainData = grid_board.get_terrain(target_unit.grid_pos)
		est_dmg = combat_rules.compute_attack_damage(attacker, target_unit, def_terrain)

	var anchor_pos := _cell_to_screen_pos(target_cell)
	hud_layer.show_actions_for_attack(
		anchor_pos,
		est_dmg,
		launch_cell,
		false,
		target_cell,
		can_fire,
		can_charge
	)

func _on_action_ui_cleared() -> void:
	tile_info_layer.hide_inspect()
	hud_layer.hide_actions_menu()
	if hud_layer.has_method(&"hide_damage_popup"):
		hud_layer.hide_damage_popup()

func _on_action_confirm_requested() -> void:
	input_controller.on_menu_attack_pressed()

func _on_action_fire_requested() -> void:
	if input_controller.has_method(&"on_menu_fire_pressed"):
		input_controller.on_menu_fire_pressed()
	else:
		input_controller.on_menu_attack_pressed()

func _on_action_charge_requested() -> void:
	if input_controller.has_method(&"on_menu_charge_pressed"):
		input_controller.on_menu_charge_pressed()
	else:
		input_controller.on_menu_attack_pressed()

func _on_action_square_requested() -> void:
	if input_controller.has_method(&"on_menu_square_pressed"):
		input_controller.on_menu_square_pressed()

func _on_action_reform_requested() -> void:
	if input_controller.has_method(&"on_menu_reform_pressed"):
		input_controller.on_menu_reform_pressed()

func _on_action_wait_requested() -> void:
	input_controller.on_menu_wait_pressed()

func _on_action_cycle_requested() -> void:
	if input_controller.has_method(&"cycle_attack_launch_position"):
		input_controller.cycle_attack_launch_position()
		if input_controller.has_pending_attack() and grid_board.selected_unit != null:
			var target_cell: Vector2i = input_controller.staged_target_cell
			var launch_cell: Vector2i = input_controller.staged_launch_cell
			var enemy := grid_board.get_unit(target_cell)
			var dist := absi(target_cell.x - launch_cell.x) + absi(target_cell.y - launch_cell.y)
			var unit := grid_board.selected_unit
			var can_fire := unit.data != null and dist >= unit.data.min_attack_range and dist <= unit.data.max_attack_range
			var can_charge := dist == 1
			_on_attack_menu_requested(unit, target_cell, enemy, launch_cell, can_fire, can_charge)

func _on_attack_confirmed(
	attacker: UnitActor,
	_target_cell: Vector2i,
	defender: UnitActor,
	attack_kind: String = "FIRE"
) -> void:
	if attacker == null or not is_instance_valid(attacker) or defender == null or not is_instance_valid(defender):
		return
	if combat_rules == null:
		push_warning("[GameScene] combat_rules is not assigned; combat skipped")
		return

	hud_layer.hide_actions_menu()
	if hud_layer.has_method(&"hide_damage_popup"):
		hud_layer.hide_damage_popup()

	var def_terrain: TerrainData = grid_board.get_terrain(defender.grid_pos)
	var has_aura := _has_commander_aura(defender)
	var preview: Dictionary = combat_rules.preview_attack(attacker, defender, def_terrain, has_aura)

	_apply_damage(defender, int(preview.get("hp_damage", 0)))
	if is_instance_valid(defender) and defender.hp > 0:
		defender.set_morale_state(preview.get("morale_after", defender.morale_state))

	var is_charge := attack_kind == "CHARGE"
	if is_charge and is_instance_valid(attacker) and attacker.hp > 0 and combat_rules.is_square_bounce(attacker, defender):
		attacker.set_morale_state(combat_rules.compute_attacker_bounce_shock(attacker, defender))

	if (
		is_instance_valid(defender)
		and defender.hp > 0
		and is_instance_valid(attacker)
		and attacker.hp > 0
		and combat_rules.can_counterattack(defender, attacker)
		and _is_in_attack_range(defender, attacker)
	):
		var atk_terrain: TerrainData = grid_board.get_terrain(attacker.grid_pos)
		var raw_counter: float = float(combat_rules.compute_attack_damage(defender, attacker, atk_terrain))
		var counter_dmg: int = maxi(combat_rules.min_damage, int(round(raw_counter * combat_rules.counter_damage_scale)))
		_apply_damage(attacker, counter_dmg)

	grid_board._request_redraw()

func _has_commander_aura(unit: UnitActor) -> bool:
	if unit == null or unit.data == null:
		return false
	for other: UnitActor in grid_board.units.values():
		if other == null or not is_instance_valid(other) or other == unit:
			continue
		if other.faction != unit.faction or other.data == null:
			continue
		if other.data.unit_class != UnitData.UnitClass.COMMANDER:
			continue
		var radius: int = other.data.aura_radius
		if radius <= 0:
			continue
		var dist := absi(other.grid_pos.x - unit.grid_pos.x) + absi(other.grid_pos.y - unit.grid_pos.y)
		if dist <= radius:
			return true
	return false

func _apply_damage(unit: UnitActor, amount: int) -> void:
	if unit == null or not is_instance_valid(unit):
		return
	unit.hp = maxi(0, unit.hp - amount)
	unit.queue_redraw()
	if unit.hp <= 0:
		grid_board.units.erase(unit.grid_pos)
		unit.queue_free()

func _is_in_attack_range(defender: UnitActor, attacker: UnitActor) -> bool:
	if defender == null or defender.data == null or attacker == null:
		return false
	var min_rng: int = defender.data.min_attack_range
	var max_rng: int = defender.data.max_attack_range
	var dist := absi(defender.grid_pos.x - attacker.grid_pos.x) + absi(defender.grid_pos.y - attacker.grid_pos.y)
	return dist >= min_rng and dist <= max_rng

func _cell_to_screen_pos(cell: Vector2i) -> Vector2:
	var local_pos: Vector2
	if grid_board.has_method(&"grid_to_world_center"):
		local_pos = grid_board.call(&"grid_to_world_center", cell)
	else:
		local_pos = grid_board.grid_to_world(cell)
		if "tile_size" in grid_board:
			var ts = grid_board.get("tile_size")
			if ts is Vector2:
				local_pos += ts * 0.5
			elif ts is Vector2i:
				local_pos += Vector2(ts) * 0.5
	var world_pos := grid_board.to_global(local_pos)
	return get_viewport().get_canvas_transform() * world_pos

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
