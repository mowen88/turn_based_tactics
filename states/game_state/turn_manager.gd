class_name TurnManager
extends Node

signal turn_changed(turn_number: int, active_faction: int)

@export var board: GridBoard
@export var turn_order: Array[int] = [0, 1]

var turn_number: int = 1
var turn_slot: int = 0
var active_faction: int = 0

func _ready() -> void:
	_normalize_turn_order()
	active_faction = turn_order[turn_slot]
	_sync_board_faction()
	turn_changed.emit(turn_number, active_faction)

func end_turn() -> void:
	if board == null:
		return
	_normalize_turn_order()

	# 1. Clear any staged move/attack/selection before switching sides.
	if "input_controller" in board and board.input_controller != null:
		if board.input_controller.has_method("cancel_interaction"):
			board.input_controller.cancel_interaction()

	# 2. Advance turn slot; increment turn_number when wrapping back to slot 0.
	turn_slot = (turn_slot + 1) % turn_order.size()
	if turn_slot == 0:
		turn_number += 1
	active_faction = turn_order[turn_slot]

	# 3. Reset per-turn flags for the incoming faction.
	_reset_units_for_faction(active_faction)
	_sync_board_faction()

	turn_changed.emit(turn_number, active_faction)

func set_turn_order(factions: Array[int], starting_turn: int = 1) -> void:
	turn_order = factions.duplicate()
	_normalize_turn_order()
	turn_number = max(1, starting_turn)
	turn_slot = 0
	active_faction = turn_order[turn_slot]
	_reset_units_for_faction(active_faction)
	_sync_board_faction()
	turn_changed.emit(turn_number, active_faction)

func _normalize_turn_order() -> void:
	if turn_order.is_empty():
		turn_order = [0, 1]
	turn_slot = clampi(turn_slot, 0, turn_order.size() - 1)

func _reset_units_for_faction(faction: int) -> void:
	if not ("units_container" in board) or board.units_container == null:
		return

	for unit in board.units_container.get_children():
		if not ("faction" in unit) or unit.faction != faction:
			continue
		if "has_moved" in unit:
			unit.has_moved = false
		if "has_acted" in unit:
			unit.has_acted = false
		if unit.has_method("set_spent_visual"):
			unit.set_spent_visual(false)

func _sync_board_faction() -> void:
	if board == null:
		return
	if "active_faction" in board:
		board.active_faction = active_faction
	if board.has_method("clear_highlights"):
		board.clear_highlights()
	board.queue_redraw()
