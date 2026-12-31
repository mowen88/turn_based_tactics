class_name HUDLayer
extends CanvasLayer

signal end_turn_requested()
signal objectives_requested()
signal action_confirm_requested()
signal action_fire_requested()
signal action_charge_requested()
signal action_square_requested()
signal action_reform_requested()
signal action_wait_requested()
signal action_cycle_requested()
signal action_cancel_requested()

enum ActionMenuId {
	CONFIRM = 10,
	CYCLE_TILE = 11,
	CANCEL = 12,
	WAIT = 13,
	FIRE = 14,
	CHARGE = 15,
	FORM_SQUARE = 16,
	REFORM = 17,
	INFO_HEADER = 99,
}

enum MenuAction {
	END_TURN = 1,
	OBJECTIVES = 2,
}

@export var margin_x: float = 32.0
@export var duration: float = 0.2
@export var ui_theme: Theme = preload("res://UI/ui_theme.tres")
@export var action_menu_gap: float = 12.0
@export var action_menu_edge_padding: float = 12.0

@onready var slide_container: PanelContainer = $SlideContainer
@onready var hbox: HBoxContainer = $SlideContainer/HBoxContainer
@onready var options_menu: MenuButton = $SlideContainer/HBoxContainer/OptionsMenu
@onready var switch_side_button: TextureButton = $SlideContainer/HBoxContainer/SwitchSideButton
@onready var actions_menu: PopupMenu = $ActionsMenu

var _damage_popup: PanelContainer
var _damage_label: Label

var _slide_tween: Tween
var _on_right: bool = false
var _action_dispatching: bool = false
var _menu_active: bool = false
var _opened_frame: int = -1
var _last_anchor_cell: Vector2i = Vector2i(-1, -1)

func _ready() -> void:
	_setup_popup()
	_setup_actions_menu()
	_setup_damage_popup()
	switch_side_button.pressed.connect(_on_switch_sides_pressed)
	get_viewport().size_changed.connect(_on_viewport_resized)

	call_deferred("_snap_to_rest")

func get_last_anchor_cell() -> Vector2i:
	return _last_anchor_cell

func _setup_popup() -> void:
	var popup := options_menu.get_popup()
	if ui_theme != null:
		popup.theme = ui_theme

	popup.clear()
	popup.add_item("End Turn", MenuAction.END_TURN)
	popup.add_item("Objectives", MenuAction.OBJECTIVES)
	if not popup.id_pressed.is_connected(_on_menu_id_pressed):
		popup.id_pressed.connect(_on_menu_id_pressed)

func _setup_actions_menu() -> void:
	if actions_menu == null:
		return
	if ui_theme != null:
		actions_menu.theme = ui_theme
	if not actions_menu.id_pressed.is_connected(_on_action_menu_id_pressed):
		actions_menu.id_pressed.connect(_on_action_menu_id_pressed)
	if not actions_menu.popup_hide.is_connected(_on_actions_menu_hidden):
		actions_menu.popup_hide.connect(_on_actions_menu_hidden)

func _setup_damage_popup() -> void:
	_damage_popup = PanelContainer.new()
	_damage_popup.name = "DamagePopup"
	_damage_popup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_damage_popup.visible = false
	if ui_theme != null:
		_damage_popup.theme = ui_theme

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_top", 4)
	margin.add_theme_constant_override("margin_bottom", 4)
	_damage_popup.add_child(margin)

	_damage_label = Label.new()
	_damage_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(_damage_label)

	add_child(_damage_popup)

func show_damage_popup(
	anchor_screen_pos: Vector2,
	est_damage: int,
	launch_cell: Vector2i,
	anchor_cell: Vector2i = Vector2i(-1, -1),
	attack_kind: String = ""
) -> void:
	if _damage_popup == null or _damage_label == null:
		return
	_last_anchor_cell = anchor_cell
	hide_actions_menu()
	var prefix := "%s " % attack_kind if attack_kind != "" else ""
	_damage_label.text = "%sDMG: %d  (from %d,%d)" % [prefix, est_damage, launch_cell.x, launch_cell.y]
	_damage_popup.reset_size()
	var sz := _damage_popup.get_combined_minimum_size()
	var vp_size := get_viewport().get_visible_rect().size
	var pos := _compute_smart_popup_pos(anchor_screen_pos, sz, vp_size)
	_damage_popup.position = pos.round()
	_damage_popup.visible = true

func hide_damage_popup() -> void:
	if _damage_popup != null and _damage_popup.visible:
		_damage_popup.visible = false

func show_actions_for_move(
	anchor_screen_pos: Vector2,
	dest_cell: Vector2i,
	can_fire: bool = false,
	can_charge: bool = false,
	est_damage: int = -1,
	can_square: bool = false,
	can_reform: bool = false
) -> void:
	if actions_menu == null:
		return

	_last_anchor_cell = dest_cell
	hide_damage_popup()
	_menu_active = false
	_action_dispatching = false
	actions_menu.clear()

	var dmg_suffix := " (DMG %d)" % est_damage if est_damage >= 0 else ""
	if can_charge:
		actions_menu.add_item("Charge%s" % dmg_suffix, ActionMenuId.CHARGE)
	if can_fire:
		actions_menu.add_item("Fire%s" % dmg_suffix, ActionMenuId.FIRE)
	if can_square:
		actions_menu.add_item("Form Square", ActionMenuId.FORM_SQUARE)
	if can_reform:
		actions_menu.add_item("Reform", ActionMenuId.REFORM)

	actions_menu.add_item("Wait", ActionMenuId.WAIT)
	actions_menu.add_item("Cancel", ActionMenuId.CANCEL)
	_popup_actions_menu_at(anchor_screen_pos)

func show_actions_for_attack(
	anchor_screen_pos: Vector2,
	est_damage: int,
	launch_cell: Vector2i,
	can_cycle: bool = false,
	target_cell: Vector2i = Vector2i(-1, -1),
	can_fire: bool = true,
	can_charge: bool = false
) -> void:
	if actions_menu == null:
		return

	_last_anchor_cell = target_cell
	hide_damage_popup()
	_menu_active = false
	_action_dispatching = false
	actions_menu.clear()

	var header := "Est. DMG: %d  (from %d,%d)" % [est_damage, launch_cell.x, launch_cell.y]
	var header_idx := actions_menu.item_count
	actions_menu.add_item(header, ActionMenuId.INFO_HEADER)
	actions_menu.set_item_disabled(header_idx, true)

	if can_charge:
		actions_menu.add_item("Charge", ActionMenuId.CHARGE)
	if can_fire:
		actions_menu.add_item("Fire", ActionMenuId.FIRE)
	if not can_charge and not can_fire:
		actions_menu.add_item("Attack", ActionMenuId.CONFIRM)

	actions_menu.add_item("Wait", ActionMenuId.WAIT)
	if can_cycle:
		actions_menu.add_item("Cycle Tile", ActionMenuId.CYCLE_TILE)
	actions_menu.add_item("Cancel", ActionMenuId.CANCEL)
	_popup_actions_menu_at(anchor_screen_pos)

func hide_actions_menu() -> void:
	_menu_active = false
	if actions_menu != null and actions_menu.visible:
		_action_dispatching = true
		actions_menu.hide()
		call_deferred("_finish_action_dispatch")

func _popup_actions_menu_at(anchor_pos: Vector2) -> void:
	actions_menu.reset_size()
	var menu_size := Vector2(actions_menu.get_contents_minimum_size())
	if menu_size.x <= 0.0 or menu_size.y <= 0.0:
		menu_size = Vector2(actions_menu.size)

	var vp_size := get_viewport().get_visible_rect().size
	var pos := _compute_smart_popup_pos(anchor_pos, menu_size, vp_size)

	_opened_frame = Engine.get_process_frames()
	_menu_active = true
	actions_menu.popup(Rect2i(pos.round(), menu_size.round()))

func _compute_smart_popup_pos(anchor: Vector2, size: Vector2, vp_size: Vector2) -> Vector2:
	var gap := action_menu_gap
	var pad := action_menu_edge_padding

	var x := (anchor.x - size.x - gap) if (vp_size.x - anchor.x < anchor.x) else (anchor.x + gap)
	x = clampf(x, pad, maxf(pad, vp_size.x - size.x - pad))

	var y := clampf(anchor.y - size.y * 0.5, 0.0, maxf(0.0, vp_size.y - size.y))

	return Vector2(x, y)

func _on_action_menu_id_pressed(id: int) -> void:
	if _action_dispatching:
		return
	_action_dispatching = true
	_menu_active = false
	print("[HUD] id_pressed=%d anchor_cell=%s" % [id, _last_anchor_cell])
	match id:
		ActionMenuId.CONFIRM:
			action_confirm_requested.emit()
		ActionMenuId.FIRE:
			action_fire_requested.emit()
		ActionMenuId.CHARGE:
			action_charge_requested.emit()
		ActionMenuId.FORM_SQUARE:
			action_square_requested.emit()
		ActionMenuId.REFORM:
			action_reform_requested.emit()
		ActionMenuId.WAIT:
			action_wait_requested.emit()
		ActionMenuId.CYCLE_TILE:
			action_cycle_requested.emit()
		ActionMenuId.CANCEL:
			action_cancel_requested.emit()
	call_deferred("_finish_action_dispatch")

func _finish_action_dispatch() -> void:
	_action_dispatching = false

func _on_actions_menu_hidden() -> void:
	var frames_open := Engine.get_process_frames() - _opened_frame
	print("[HUD] popup_hide dispatching=%s active=%s frames_open=%d" % [_action_dispatching, _menu_active, frames_open])
	if _action_dispatching or not _menu_active:
		return
	_menu_active = false
	call_deferred("_deferred_cancel_if_not_dispatched")

func _deferred_cancel_if_not_dispatched() -> void:
	if _action_dispatching:
		return
	action_cancel_requested.emit()

func _on_switch_sides_pressed() -> void:
	toggle_side()

func _on_menu_id_pressed(id: int) -> void:
	match id:
		MenuAction.END_TURN:
			end_turn_requested.emit()
		MenuAction.OBJECTIVES:
			objectives_requested.emit()

func _on_viewport_resized() -> void:
	if _slide_tween and _slide_tween.is_valid():
		return
	_snap_to_rest()

func _snap_to_rest() -> void:
	slide_container.reset_size()
	slide_container.position.x = _rest_x(_on_right)
	_flip_switch_icon(_on_right)

func toggle_side(margin: float = -1.0) -> void:
	var pad := margin_x if margin < 0.0 else margin
	var going_right := not _on_right
	var vw := _viewport_w()

	slide_container.reset_size()
	var bar_w := _bar_width()

	var exit_x := -bar_w - pad if going_right else vw + pad
	var enter_x := vw + pad if going_right else -bar_w - pad
	var final_x := (vw - bar_w - pad) if going_right else pad

	_on_right = going_right
	options_menu.disabled = true

	if _slide_tween and _slide_tween.is_valid():
		_slide_tween.kill()

	_slide_tween = create_tween().set_trans(Tween.TRANS_CUBIC)
	_slide_tween.tween_property(slide_container, ^"position:x", exit_x, duration).set_ease(Tween.EASE_IN)
	_slide_tween.tween_callback(func() -> void:
		slide_container.position.x = enter_x
		_flip_switch_icon(_on_right)
	)
	_slide_tween.tween_property(slide_container, ^"position:x", final_x, duration).set_ease(Tween.EASE_OUT)
	_slide_tween.finished.connect(func() -> void:
		options_menu.disabled = false
	, CONNECT_ONE_SHOT)

func _flip_switch_icon(flipped: bool) -> void:
	switch_side_button.pivot_offset = switch_side_button.size * 0.5
	switch_side_button.scale.x = -1.0 if flipped else 1.0

func _viewport_w() -> float:
	return slide_container.get_viewport_rect().size.x

func _bar_width() -> float:
	var min_w := slide_container.get_combined_minimum_size().x
	return maxf(slide_container.size.x, min_w)

func _rest_x(on_right: bool) -> float:
	if on_right:
		return _viewport_w() - _bar_width() - margin_x
	return margin_x
