class_name GameScene
extends Node2D

signal turn_intro_state_changed(locked: bool)

@export var combat_rules: CombatRules
@export var faction_flags: Array[Texture2D] = [
	preload("res://UI/elements/british_flag_21x14.png"),
	preload("res://UI/elements/french_flag_21x14.png"),
]
@export var rally_pan_duration: float = 0.30
@export var rally_step_delay: float = 0.30
@export var rally_return_to_start: bool = false

const DEFAULT_COMBAT_RULES := preload("res://states/game_state/rules/default_combat_rules.tres")

@onready var input_controller: BoardInputController = $GridBoard/BoardInputController
@onready var grid_board: GridBoard = $GridBoard
@onready var turn_manager: TurnManager = $TurnManager
@onready var camera: Camera = $Camera
@onready var tile_info_layer: TileInfoLayer = $TileInfoLayer
@onready var hud_layer: HUDLayer = $HUDLayer

const BRITISH_FLAG: Texture2D = preload("res://UI/elements/british_flag_21x14.png")
const FRENCH_FLAG: Texture2D = preload("res://UI/elements/french_flag_21x14.png")

# Maps unit instance_id -> turn_number when it entered ROUTING.
var _rout_turn_by_id: Dictionary = {}

# Start-of-turn rally sequence state (locks selection/input until finished).
var _rally_sequence_active: bool = false
var _rally_tween: Tween
var _rally_prev_camera_locked: bool = false
var _rally_start_camera_pos: Vector2 = Vector2.ZERO
var _rally_generation: int = 0
var _last_rally_turn_key: String = ""
var _last_rally_msec: int = -1

func is_turn_intro_locked() -> bool:
	return _rally_sequence_active

func _flag_for_faction(faction: int) -> Texture2D:
	match faction:
		0: return BRITISH_FLAG
		1: return FRENCH_FLAG
		_: return null

func _ready() -> void:
	if combat_rules == null:
		combat_rules = DEFAULT_COMBAT_RULES
	if turn_manager != null and turn_manager.board == null:
		turn_manager.board = grid_board

	input_controller.inspect_requested.connect(_on_inspect_requested)
	input_controller.action_ui_cleared.connect(_on_action_ui_cleared)
	input_controller.move_menu_requested.connect(_on_move_menu_requested)
	input_controller.attack_damage_popup_requested.connect(_on_attack_damage_popup_requested)
	input_controller.attack_menu_requested.connect(_on_attack_menu_requested)
	input_controller.attack_confirmed.connect(_on_attack_confirmed)

	grid_board.cell_clicked.connect(func(_c: Vector2i) -> void: tile_info_layer.hide_inspect())
	if grid_board.has_signal(&"selection_cleared"):
		grid_board.selection_cleared.connect(tile_info_layer.hide_inspect)

	tile_info_layer.closed.connect(_on_tile_info_closed)
	hud_layer.end_turn_requested.connect(_on_end_turn_requested)
	hud_layer.action_confirm_requested.connect(input_controller.on_menu_attack_pressed)
	hud_layer.action_fire_requested.connect(_dispatch_menu_attack.bind(&"on_menu_fire_pressed"))
	hud_layer.action_charge_requested.connect(_dispatch_menu_attack.bind(&"on_menu_charge_pressed"))
	hud_layer.action_square_requested.connect(func() -> void:
		if input_controller.has_method(&"on_menu_square_pressed"):
			input_controller.on_menu_square_pressed()
	)
	hud_layer.action_reform_requested.connect(func() -> void:
		if input_controller.has_method(&"on_menu_reform_pressed"):
			input_controller.on_menu_reform_pressed()
	)
	hud_layer.action_wait_requested.connect(input_controller.on_menu_wait_pressed)
	hud_layer.action_cycle_requested.connect(_on_action_cycle_requested)
	hud_layer.action_cancel_requested.connect(_on_action_cancel_requested)

	if turn_manager != null:
		if turn_manager.has_signal(&"turn_changed"):
			turn_manager.turn_changed.connect(_on_turn_changed)
		elif turn_manager.has_signal(&"turn_started"):
			turn_manager.turn_started.connect(_on_turn_started)
		elif turn_manager.has_signal(&"faction_turn_started"):
			turn_manager.faction_turn_started.connect(_on_turn_started)

func _on_turn_changed(turn_number: int, active_faction: int) -> void:
	var key := "%d:%d" % [active_faction, turn_number]
	var now := Time.get_ticks_msec()
	if key == _last_rally_turn_key and (_rally_sequence_active or (_last_rally_msec >= 0 and (now - _last_rally_msec) < 250)):
		return
	_last_rally_turn_key = key
	_last_rally_msec = now
	_begin_turn_rally_sequence(active_faction)

func _dispatch_menu_attack(method: StringName) -> void:
	if _rally_sequence_active:
		return
	if input_controller.has_method(method):
		input_controller.call(method)
	else:
		input_controller.on_menu_attack_pressed()

func _on_action_cancel_requested() -> void:
	if input_controller.has_method(&"on_menu_cancel_or_dismissed"):
		input_controller.on_menu_cancel_or_dismissed()
	elif input_controller.has_method(&"clear_pending_actions"):
		input_controller.clear_pending_actions()

func _get_faction_flag(faction: int) -> Texture2D:
	if faction >= 0 and faction < faction_flags.size():
		return faction_flags[faction]
	return null

func _get_attack_capabilities(unit: UnitActor, from_cell: Vector2i, target_cell: Vector2i) -> Dictionary:
	if unit == null or unit.data == null or not grid_board.in_bounds(target_cell):
		return {"can_fire": false, "can_charge": false}
	if unit.morale_state == UnitActor.MoraleState.ROUTING:
		return {"can_fire": false, "can_charge": false}

	var can_fire := false
	if grid_board.in_bounds(from_cell):
		var fire_dist := _manhattan(from_cell, target_cell)
		can_fire = fire_dist >= unit.data.min_attack_range and fire_dist <= unit.data.max_attack_range

	var origin := unit.grid_pos if grid_board.in_bounds(unit.grid_pos) else from_cell
	var can_charge := _manhattan(origin, target_cell) == 1 and _can_unit_charge(unit)
	return {"can_fire": can_fire, "can_charge": can_charge}


func _can_unit_charge(unit: UnitActor) -> bool:
	if unit == null or unit.data == null or unit.in_square or unit.morale_state == UnitActor.MoraleState.ROUTING:
		return false
	return not ("unit_class" in unit.data) or unit.data.unit_class in [
		UnitData.UnitClass.CAVALRY,
		UnitData.UnitClass.INFANTRY,
		UnitData.UnitClass.SKIRMISHER,
	]

func _can_preview_charge(attacker: UnitActor, launch_cell: Vector2i, target_cell: Vector2i, can_charge_now: bool) -> bool:
	if can_charge_now:
		return true
	if not _can_unit_charge(attacker) or not grid_board.in_bounds(attacker.grid_pos):
		return false
	for dir in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		var cell: Vector2i = target_cell + dir
		if not grid_board.in_bounds(cell):
			continue
		if cell == launch_cell:
			return true
		if grid_board.has_method(&"is_cell_reachable") and grid_board.call(&"is_cell_reachable", attacker, cell):
			return true
		if "reachable_cells" in grid_board:
			var reachable: Variant = grid_board.reachable_cells
			if reachable is Dictionary and reachable.has(cell):
				return true
			if reachable is Array and cell in reachable:
				return true
	return false

func _format_outcome_status(outcome: Dictionary) -> String:
	if bool(outcome.get("will_destroy", false)):
		return "WIPE"
	var before := int(outcome.get("morale_before", -1))
	var after := int(outcome.get("morale_after", -1))
	if after == before:
		return ""
	match after:
		UnitActor.MoraleState.DISORDERED: return "->DIS"
		UnitActor.MoraleState.ROUTING: return "->RT"
		_: return ""

func _on_move_menu_requested(unit: UnitActor, dest_cell: Vector2i, can_fire: bool, can_charge: bool, can_square: bool, can_reform: bool) -> void:
	if unit == null or _rally_sequence_active:
		return
	tile_info_layer.hide_inspect()
	hud_layer.show_actions_for_move(
		_cell_to_screen_pos(dest_cell),
		dest_cell,
		can_fire,
		can_charge,
		can_square,
		can_reform,
		unit.in_square
	)

func _on_attack_damage_popup_requested(
	attacker: UnitActor,
	target_cell: Vector2i,
	target_unit: UnitActor,
	launch_cell: Vector2i,
	attack_kind: String = ""
) -> void:
	if attacker == null or target_unit == null or combat_rules == null or _rally_sequence_active:
		return
	if attacker.morale_state == UnitActor.MoraleState.ROUTING:
		return
	tile_info_layer.hide_inspect()

	var kind := attack_kind.to_upper()
	var is_locked := input_controller != null and input_controller.phase == BoardInputController.Phase.PENDING_TARGET_SELECTION
	var def_terrain: TerrainData = grid_board.get_terrain(target_unit.grid_pos)
	var caps := _get_attack_capabilities(attacker, launch_cell, target_cell)
	var can_fire := bool(caps["can_fire"])
	var can_charge := bool(caps["can_charge"])
	var def_aura := _has_commander_aura(target_unit)
	var atk_aura := _has_commander_aura(attacker)

	var include_fire := can_fire and (not is_locked or kind == "FIRE")
	var include_charge := _can_preview_charge(attacker, launch_cell, target_cell, can_charge) and (not is_locked or kind == "CHARGE")

	var data := {
		"attacker_flag": _get_faction_flag(attacker.faction),
		"defender_flag": _get_faction_flag(target_unit.faction),
		"attacker_in_square": attacker.in_square,
		"show_fire": include_fire,
		"show_charge": include_charge,
		"fire_label": "FIRE",
		"fire_done": "",
		"fire_taken": "",
		"charge_label": "CHG",
		"charge_done": "",
		"charge_taken": "",
		"charge_percent": "",
	}

	if include_fire:
		var atk_terrain: TerrainData = grid_board.get_terrain(launch_cell)
		var can_reply := _is_in_attack_range_from_cell(target_unit, target_unit.grid_pos, launch_cell)
		var volley := combat_rules.preview_volley_exchange(attacker, target_unit, def_terrain, atk_terrain, def_aura, can_reply, atk_aura)
		var dmg := int(volley.get("volley_damage", volley.get("hp_damage", 0)))
		var ctr_dmg := int(volley.get("counter_damage", -1))
		var can_ctr := bool(volley.get("can_counter", false))
		var status := _format_outcome_status(volley)
		data["fire_done"] = ("-%d %s" % [dmg, status]).strip_edges()
		data["fire_taken"] = ("CTR -%d" % ctr_dmg) if (can_ctr and ctr_dmg >= 0) else "N/A"

	if include_charge:
		var charge := combat_rules.preview_attack_kind(attacker, target_unit, def_terrain, def_aura, "CHARGE", atk_aura)
		var pct := int(round(float(charge.get("charge_success_chance", 0.0)) * 100.0))
		var status := _format_outcome_status(charge)
		var hp_label := "%d/%d" % [target_unit.hp, maxi(1, target_unit.get_max_hp())]
		data["charge_done"] = ""
		data["charge_taken"] = ("%s %s" % [status, hp_label]).strip_edges() if status != "" else hp_label
		data["charge_percent"] = "%d%%" % pct

	hud_layer.show_attack_preview_data(_cell_to_screen_pos(target_cell), data, target_cell, attacker.in_square)

func _on_attack_menu_requested(
	attacker: UnitActor,
	target_cell: Vector2i,
	_target_unit: UnitActor,
	launch_cell: Vector2i,
	can_fire: bool = true,
	can_charge: bool = false
) -> void:
	if attacker == null or _rally_sequence_active:
		return
	if attacker.morale_state == UnitActor.MoraleState.ROUTING:
		return
	tile_info_layer.hide_inspect()
	var caps := _get_attack_capabilities(attacker, launch_cell, target_cell)
	hud_layer.show_actions_for_attack(
		_cell_to_screen_pos(target_cell),
		launch_cell,
		false,
		target_cell,
		can_fire and bool(caps["can_fire"]),
		can_charge and bool(caps["can_charge"]),
		attacker.in_square
	)

func _on_action_ui_cleared() -> void:
	tile_info_layer.hide_inspect()
	hud_layer.hide_actions_menu()
	hud_layer.hide_damage_popup()

func _on_action_cycle_requested() -> void:
	if _rally_sequence_active or not input_controller.has_method(&"cycle_attack_launch_position"):
		return
	input_controller.cycle_attack_launch_position()
	if input_controller.has_pending_attack() and grid_board.selected_unit != null:
		var target_cell: Vector2i = input_controller.staged_target_cell
		var launch_cell: Vector2i = input_controller.staged_launch_cell
		var unit := grid_board.selected_unit
		var caps := _get_attack_capabilities(unit, launch_cell, target_cell)
		_on_attack_menu_requested(unit, target_cell, grid_board.get_unit(target_cell), launch_cell, bool(caps["can_fire"]), bool(caps["can_charge"]))

func _on_attack_confirmed(attacker: UnitActor, _target_cell: Vector2i, defender: UnitActor, attack_kind: String = "FIRE") -> void:
	if _rally_sequence_active:
		return
	if attacker == null or not is_instance_valid(attacker) or defender == null or not is_instance_valid(defender):
		return
	if attacker.morale_state == UnitActor.MoraleState.ROUTING:
		return
	if combat_rules == null:
		push_warning("[GameScene] combat_rules is not assigned; combat skipped")
		return

	_on_action_ui_cleared()
	var def_terrain: TerrainData = grid_board.get_terrain(defender.grid_pos)
	var def_aura := _has_commander_aura(defender)
	var atk_aura := _has_commander_aura(attacker)

	if attack_kind.to_upper() == "CHARGE":
		var was_routing := defender.morale_state == UnitActor.MoraleState.ROUTING
		var vacated_cell := defender.grid_pos
		var roll := randf()
		var chance := combat_rules.compute_charge_success_chance(attacker, defender, def_terrain, atk_aura, def_aura)
		var atk_terrain: TerrainData = grid_board.get_terrain(attacker.grid_pos)
		var charge_dmg := combat_rules.compute_attack_damage(attacker, defender, def_terrain, "CHARGE")

		if roll < chance:
			_apply_damage(defender, charge_dmg)
			if not is_instance_valid(defender) or defender.hp <= 0:
				_rout_turn_by_id.erase(defender.get_instance_id())
				_try_charge_pursuit_advance(attacker, vacated_cell)
				if is_instance_valid(attacker):
					attacker.mark_acted()
				grid_board._request_redraw()
				return

			if was_routing:
				_rout_turn_by_id.erase(defender.get_instance_id())
				grid_board.remove_unit_at(vacated_cell)
				_try_charge_pursuit_advance(attacker, vacated_cell)
				if is_instance_valid(attacker):
					attacker.mark_acted()
				grid_board._request_redraw()
				return

			_apply_rout_state(defender)
			var survived := _apply_charge_rout_retreat(attacker, defender, 2)
			_try_charge_pursuit_advance(attacker, vacated_cell)
			if survived and is_instance_valid(defender):
				defender.queue_redraw()
			if is_instance_valid(attacker):
				attacker.mark_acted()
		else:
			_apply_damage(defender, charge_dmg)
			if is_instance_valid(defender) and defender.hp > 0 and is_instance_valid(attacker) and attacker.hp > 0:
				if combat_rules.charge_repulsed_counterattack and _is_in_attack_range(defender, attacker):
					_apply_damage(attacker, combat_rules.compute_counter_damage(defender, attacker, atk_terrain, true))
			if is_instance_valid(attacker):
				attacker.mark_acted()
		grid_board._request_redraw()
		return

	var preview: Dictionary = combat_rules.preview_attack_kind(attacker, defender, def_terrain, def_aura, "FIRE", atk_aura)
	_apply_damage(defender, int(preview.get("hp_damage", 0)))
	if is_instance_valid(defender) and defender.hp > 0:
		var next_morale: int = preview.get("morale_after", defender.morale_state)
		if next_morale == UnitActor.MoraleState.ROUTING:
			_apply_rout_state(defender)
		else:
			defender.set_morale_state(next_morale)

	# Volleys never push back, even when routing.
	if is_instance_valid(defender) and defender.hp > 0 and is_instance_valid(attacker) and attacker.hp > 0 and _is_in_attack_range(defender, attacker):
		var atk_terrain: TerrainData = grid_board.get_terrain(attacker.grid_pos)
		_apply_damage(attacker, combat_rules.compute_counter_damage(defender, attacker, atk_terrain, true))

	grid_board._request_redraw()

func _try_charge_pursuit_advance(attacker: UnitActor, vacated_cell: Vector2i) -> void:
	if attacker == null or not is_instance_valid(attacker) or attacker.hp <= 0:
		return
	if attacker.morale_state != UnitActor.MoraleState.STEADY or attacker.in_square:
		return
	if not grid_board.in_bounds(vacated_cell):
		return
	if _is_cell_impassable_for_retreat(vacated_cell, attacker):
		return
	if grid_board.is_occupied(vacated_cell):
		return
	var from_cell := attacker.grid_pos
	if from_cell == vacated_cell:
		return
	grid_board.move_unit(from_cell, vacated_cell)
	attacker.grid_pos = vacated_cell
	attacker.queue_redraw()

func _apply_rout_state(unit: UnitActor) -> void:
	if unit == null or not is_instance_valid(unit) or unit.hp <= 0:
		return
	if "in_square" in unit:
		unit.in_square = false
	unit.set_morale_state(UnitActor.MoraleState.ROUTING)
	var current_turn := int(turn_manager.turn_number) if (turn_manager != null and "turn_number" in turn_manager) else -1
	_rout_turn_by_id[unit.get_instance_id()] = current_turn
	unit.queue_redraw()

func _apply_charge_rout_retreat(attacker: UnitActor, defender: UnitActor, tiles: int = 2) -> bool:
	if defender == null or not is_instance_valid(defender) or defender.hp <= 0:
		return false
	if defender.morale_state != UnitActor.MoraleState.ROUTING:
		return true

	var delta := defender.grid_pos - attacker.grid_pos
	var step := Vector2i(signi(delta.x), signi(delta.y))
	if step == Vector2i.ZERO:
		return true

	var mp_budget := tiles
	if defender.data != null and "move_points" in defender.data:
		mp_budget = mini(tiles, maxi(0, int(defender.data.move_points)))

	for _i in range(mp_budget):
		if not is_instance_valid(defender) or defender.hp <= 0:
			return false
		var from_cell := defender.grid_pos
		var next_cell := from_cell + step
		if _is_cell_impassable_for_retreat(next_cell, defender) or grid_board.is_occupied(next_cell):
			_rout_turn_by_id.erase(defender.get_instance_id())
			_apply_damage(defender, defender.hp)
			return false
		grid_board.move_unit(from_cell, next_cell)
		defender.grid_pos = next_cell
		defender.queue_redraw()
	return true

func _is_cell_impassable_for_retreat(cell: Vector2i, unit: UnitActor = null) -> bool:
	if grid_board == null:
		return false
	if not grid_board.in_bounds(cell):
		return true
	if grid_board.has_method(&"is_cell_passable_for_retreat"):
		var move_type := UnitData.MoveType.FOOT
		if unit != null and unit.data != null and "move_type" in unit.data:
			move_type = unit.data.move_type
		return not grid_board.is_cell_passable_for_retreat(cell, move_type)
	var terrain: TerrainData = grid_board.get_terrain(cell)
	if terrain == null:
		return false
	if "passable" in terrain and not bool(terrain.passable):
		return true
	if "movement_cost" in terrain and float(terrain.movement_cost) <= 0.0:
		return true
	return false

func _on_turn_started(faction: int) -> void:
	var turn_num := int(turn_manager.turn_number) if (turn_manager != null and "turn_number" in turn_manager) else -1
	_on_turn_changed(turn_num, faction)

func _begin_turn_rally_sequence(faction: int) -> void:
	if _rally_tween != null and _rally_tween.is_valid():
		_rally_tween.kill()
	_rally_generation += 1
	var gen := _rally_generation

	_cleanup_stale_rally_ids()
	_on_action_ui_cleared()
	if input_controller != null and input_controller.has_method(&"cancel_to_idle"):
		input_controller.cancel_to_idle()

	var queue := _collect_routing_rally_queue(faction)
	if queue.is_empty():
		_restore_rally_camera_and_unlock()
		return

	if not _rally_sequence_active:
		_rally_prev_camera_locked = bool(camera.camera_locked) if (camera != null and "camera_locked" in camera) else false
		_rally_start_camera_pos = camera.global_position if camera != null else Vector2.ZERO

	_set_rally_locked(true)
	if camera != null and "camera_locked" in camera:
		camera.camera_locked = true

	_run_rally_queue(queue, 0, gen)
	debug_audit_rally_units(faction)

func debug_audit_rally_units(faction: int = -1) -> void:
	if grid_board == null:
		push_warning("[RALLY AUDIT] grid_board is null")
		return

	var target_faction := faction
	if target_faction < 0 and turn_manager != null and "active_faction" in turn_manager:
		target_faction = int(turn_manager.active_faction)

	var dict_ids: Dictionary = {}
	if "units" in grid_board and grid_board.units is Dictionary:
		for cell: Variant in grid_board.units.keys():
			var u: Variant = grid_board.units[cell]
			if u is UnitActor and is_instance_valid(u):
				dict_ids[u.get_instance_id()] = cell

	var tree_ids: Dictionary = {}
	var container: Node = grid_board.units_container if ("units_container" in grid_board and grid_board.units_container != null) else grid_board.get_node_or_null(^"Units")
	if container != null:
		for child: Node in container.get_children():
			if child is UnitActor and is_instance_valid(child):
				tree_ids[child.get_instance_id()] = child

	print("[RALLY AUDIT] turn=%d faction=%d dict_count=%d tree_count=%d tracked_rout_ids=%s" % [
		int(turn_manager.turn_number) if (turn_manager != null and "turn_number" in turn_manager) else -1,
		target_faction,
		dict_ids.size(),
		tree_ids.size(),
		str(_rout_turn_by_id),
	])

	for uid: Variant in tree_ids.keys():
		var unit: UnitActor = tree_ids[uid]
		if unit.faction != target_faction:
			continue
		var in_dict := dict_ids.has(uid)
		var dict_cell: Variant = dict_ids.get(uid, Vector2i(-1, -1))
		var routed_turn: Variant = _rout_turn_by_id.get(uid, null)
		print("  - %s uid=%d pos=%s dict_cell=%s in_dict=%s morale=%d hp=%d/%d routed_turn=%s" % [
			unit.name,
			int(uid),
			str(unit.grid_pos),
			str(dict_cell),
			str(in_dict),
			unit.morale_state,
			unit.hp,
			unit.get_max_hp(),
			str(routed_turn),
		])
		
func _collect_routing_rally_queue(faction: int) -> Array[UnitActor]:
	var queue: Array[UnitActor] = []
	if grid_board == null:
		return queue
	var seen: Dictionary = {}
	for unit: UnitActor in grid_board.units.values():
		if unit == null or not is_instance_valid(unit) or unit.hp <= 0:
			continue
		var uid := unit.get_instance_id()
		if seen.has(uid):
			continue
		seen[uid] = true
		if unit.faction != faction:
			continue
		if unit.morale_state == UnitActor.MoraleState.ROUTING:
			queue.append(unit)
	queue.sort_custom(func(a: UnitActor, b: UnitActor) -> bool:
		if a.grid_pos.y != b.grid_pos.y:
			return a.grid_pos.y < b.grid_pos.y
		return a.grid_pos.x < b.grid_pos.x
	)
	return queue

func _run_rally_queue(queue: Array[UnitActor], index: int, gen: int) -> void:
	if gen != _rally_generation:
		return
	if index >= queue.size():
		_finish_rally_sequence(gen)
		return

	var unit := queue[index]
	if unit == null or not is_instance_valid(unit) or unit.hp <= 0:
		_run_rally_queue(queue, index + 1, gen)
		return

	var target_pos := _cell_to_world_center_global(unit.grid_pos)
	_rally_tween = create_tween()
	if camera != null and rally_pan_duration > 0.0:
		_rally_tween.tween_property(camera, ^"global_position", target_pos, rally_pan_duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_rally_tween.tween_interval(rally_step_delay * 0.5)
	_rally_tween.tween_callback(func() -> void:
		if gen == _rally_generation:
			_step_single_unit_rally(unit)
	)
	_rally_tween.tween_interval(rally_step_delay)
	_rally_tween.tween_callback(func() -> void:
		_run_rally_queue(queue, index + 1, gen)
	)

func _finish_rally_sequence(gen: int) -> void:
	if gen != _rally_generation:
		return
	if rally_return_to_start and camera != null and rally_pan_duration > 0.0:
		_rally_tween = create_tween()
		_rally_tween.tween_property(camera, ^"global_position", _rally_start_camera_pos, rally_pan_duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_rally_tween.tween_callback(func() -> void:
			if gen != _rally_generation:
				return
			_restore_rally_camera_and_unlock()
		)
		return
	_restore_rally_camera_and_unlock()

func _restore_rally_camera_and_unlock() -> void:
	if camera != null and "camera_locked" in camera:
		camera.camera_locked = _rally_prev_camera_locked
	_set_rally_locked(false)
	if grid_board != null:
		grid_board._request_redraw()

func _set_rally_locked(locked: bool) -> void:
	if _rally_sequence_active == locked:
		return
	_rally_sequence_active = locked
	turn_intro_state_changed.emit(locked)

func _step_single_unit_rally(unit: UnitActor) -> void:
	if unit == null or not is_instance_valid(unit) or unit.hp <= 0:
		return
	if unit.morale_state != UnitActor.MoraleState.ROUTING:
		_rout_turn_by_id.erase(unit.get_instance_id())
		return

	var uid := unit.get_instance_id()
	var current_turn := int(turn_manager.turn_number) if (turn_manager != null and "turn_number" in turn_manager) else -1
	var routed_turn := int(_rout_turn_by_id.get(uid, -999))

	# Hold on the immediate next turn after routing; rally to DISORDERED on the following turn.
	if routed_turn != -999 and current_turn <= routed_turn + 1:
		print("[RALLY HOLD] faction=%d unit=%s uid=%d routed_turn=%d turn=%d state=%d" % [
			unit.faction, unit.name, uid, routed_turn, current_turn, unit.morale_state
		])
		unit.queue_redraw()
		grid_board._request_redraw()
		return

	_rout_turn_by_id.erase(uid)
	if unit.has_method(&"set_morale_state"):
		unit.set_morale_state(UnitActor.MoraleState.DISORDERED)
	else:
		unit.morale_state = UnitActor.MoraleState.DISORDERED
	if unit.has_method(&"_sync_morale_label"):
		unit.call(&"_sync_morale_label")
	unit.queue_redraw()
	grid_board._request_redraw()
	print("[RALLY -> DIS] faction=%d unit=%s uid=%d turn=%d state=%d" % [
		unit.faction, unit.name, uid, current_turn, unit.morale_state
	])

func _cleanup_stale_rally_ids() -> void:
	var stale_ids: Array = []
	for id: Variant in _rout_turn_by_id.keys():
		if not (instance_from_id(int(id)) is UnitActor):
			stale_ids.append(id)
	for id: Variant in stale_ids:
		_rout_turn_by_id.erase(id)

func _cell_to_world_center_global(cell: Vector2i) -> Vector2:
	if grid_board == null:
		return Vector2.ZERO
	var local_pos: Vector2
	if grid_board.has_method(&"grid_to_world_center"):
		local_pos = grid_board.call(&"grid_to_world_center", cell)
	else:
		local_pos = grid_board.grid_to_world(cell)
		if "tile_size" in grid_board:
			var ts: Variant = grid_board.get("tile_size")
			if ts is Vector2:
				local_pos += ts * 0.5
			elif ts is Vector2i:
				local_pos += Vector2(ts) * 0.5
	return grid_board.to_global(local_pos)

func _advance_faction_rally_ladder(faction: int) -> void:
	_cleanup_stale_rally_ids()
	for unit in _collect_routing_rally_queue(faction):
		_step_single_unit_rally(unit)
	if grid_board != null:
		grid_board._request_redraw()

func _has_commander_aura(unit: UnitActor) -> bool:
	if unit == null or unit.data == null:
		return false
	for other: UnitActor in grid_board.units.values():
		if other == null or not is_instance_valid(other) or other == unit:
			continue
		if other.faction != unit.faction or other.data == null or other.data.unit_class != UnitData.UnitClass.COMMANDER:
			continue
		var radius: int = other.data.aura_radius
		if radius > 0 and _manhattan(other.grid_pos, unit.grid_pos) <= radius:
			return true
	return false

func _apply_damage(unit: UnitActor, amount: int) -> void:
	if unit == null or not is_instance_valid(unit):
		return
	if unit.has_method(&"set_hp"):
		unit.set_hp(unit.hp - amount)
	else:
		unit.hp = maxi(0, unit.hp - amount)
		unit.queue_redraw()
	if unit.hp <= 0:
		_rout_turn_by_id.erase(unit.get_instance_id())
		if grid_board != null and grid_board.has_method(&"remove_unit_at"):
			grid_board.remove_unit_at(unit.grid_pos)
		else:
			if grid_board != null:
				grid_board.units.erase(unit.grid_pos)
			unit.queue_free()

func _is_in_attack_range(defender: UnitActor, attacker: UnitActor) -> bool:
	return _is_in_attack_range_from_cell(defender, defender.grid_pos, attacker.grid_pos)

func _is_in_attack_range_from_cell(defender: UnitActor, from_cell: Vector2i, target_cell: Vector2i) -> bool:
	if defender == null or defender.data == null:
		return false
	var dist := _manhattan(from_cell, target_cell)
	return dist >= defender.data.min_attack_range and dist <= defender.data.max_attack_range

func _manhattan(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)

func _cell_to_screen_pos(cell: Vector2i) -> Vector2:
	var local_pos: Vector2
	if grid_board.has_method(&"grid_to_world_center"):
		local_pos = grid_board.call(&"grid_to_world_center", cell)
	else:
		local_pos = grid_board.grid_to_world(cell)
		if "tile_size" in grid_board:
			var ts: Variant = grid_board.get("tile_size")
			if ts is Vector2:
				local_pos += ts * 0.5
			elif ts is Vector2i:
				local_pos += Vector2(ts) * 0.5
	return get_viewport().get_canvas_transform() * grid_board.to_global(local_pos)

func _on_inspect_requested(cell: Vector2i, terrain: TerrainData, unit: UnitActor) -> void:
	if _rally_sequence_active:
		return
	camera.camera_locked = true
	tile_info_layer.show_inspect(cell, terrain, unit)

func _on_tile_info_closed() -> void:
	camera.camera_locked = false
	var world_pos := grid_board.get_canvas_transform().affine_inverse() * get_viewport().get_mouse_position()
	var cell := grid_board.world_to_grid(world_pos)
	grid_board.hovered_cell = cell if grid_board.in_bounds(cell) else Vector2i(-1, -1)
	grid_board._update_path_preview(grid_board.hovered_cell)
	grid_board._request_redraw()

func _on_end_turn_requested() -> void:
	_on_action_ui_cleared()
	input_controller.cancel_to_idle()
	var had_turn_signal := turn_manager != null and (
		turn_manager.has_signal(&"turn_changed")
		or turn_manager.has_signal(&"turn_started")
		or turn_manager.has_signal(&"faction_turn_started")
	)
	if turn_manager != null:
		if turn_manager.has_method(&"end_turn"):
			turn_manager.end_turn()
		elif turn_manager.has_method(&"next_turn"):
			turn_manager.next_turn()
	if not had_turn_signal and grid_board != null and "active_faction" in grid_board:
		_begin_turn_rally_sequence(int(grid_board.active_faction))
