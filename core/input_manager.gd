extends Node

signal input_lock_changed(locked: bool)

var input_locked: bool = false

func set_input_lock(locked: bool) -> void:
	if input_locked == locked:
		return
	input_locked = locked
	input_lock_changed.emit(input_locked)
