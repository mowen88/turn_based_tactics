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
}

enum MenuAction {
	END_TURN = 1,
	OBJECTIVES = 2,
}

const BRITISH_FLAG: Texture2D = preload("res://UI/elements/british_flag_21x14.png")
const FRENCH_FLAG: Texture2D = preload("res://UI/elements/french_flag_21x14.png")

@export var margin_x: float = 32.0
@export var duration: float = 0.2
@export var ui_theme: Theme = preload("res://UI/ui_theme.tres")
@export var action_menu_gap: float = 12.0
@export var action_menu_edge_padding: float = 12.0
@export var faction_flags: Dictionary = {
	0: BRITISH_FLAG,
	1: FRENCH_FLAG,
}

@onready var slide_container: PanelContainer = $SlideContainer
@onready var options_menu: MenuButton = $SlideContainer/HBoxContainer/OptionsMenu
@onready var switch_side_button: TextureButton = $SlideContainer/HBoxContainer/SwitchSideButton
@onready var actions_menu: PopupMenu = $ActionsMenu

@onready var damage_popup: PanelContainer = $DamagePopup
@onready var fire_row: HBoxContainer = $DamagePopup/VBoxContainer/FireRow
@onready var fire_attacker_flag: TextureRect = $DamagePopup/VBoxContainer/FireRow/AttackerFlag
@onready var fire_dmg_done: Label = $DamagePopup/VBoxContainer/FireRow/VBoxContainer/DmgDoneLabel
@onready var fire_dmg_taken: Label = $DamagePopup/VBoxContainer/FireRow/VBoxContainer/DmgTakenLabel
@onready var fire_defender_flag: TextureRect = $DamagePopup/VBoxContainer/FireRow/DefenderFlag

@onready var charge_row: HBoxContainer = $DamagePopup/VBoxContainer/ChargeRow
@onready var charge_success_percent: Label = $DamagePopup/VBoxContainer/ChargeRow/ChargeSuccessPercent

var _slide_tween: Tween
var _on_right: bool = false
var _action_dispatching: bool = false
var _menu_active: bool = false
var _opened_frame: int = -1
var _last_anchor_cell: Vector2i = Vector2i(-1, -1)

func _ready() -> void:
	_setup_options_menu()
	_setup_actions_menu()
	_setup_damage_popup()
	switch_side_button.pressed.connect(toggle_side.bind(-1.0))
	get_viewport().size_changed.connect(_on_viewport_resized)
	call_deferred("_snap_to_rest")

func get_last_anchor_cell() -> Vector2i:
	return _last_anchor_cell

func get_flag_for_faction(faction: int) -> Texture2D:
	if faction_flags.has(faction) and faction_flags[faction] is Texture2D:
		return faction_flags[faction] as Texture2D
	match faction:
		0:
			return BRITISH_FLAG
		1:
			return FRENCH_FLAG
		_:
			return null

func _setup_options_menu() -> void:
	var popup := options_menu.get_popup()
	if ui_theme != null:
		popup.theme = ui_theme
	popup.clear()
	popup.add_item("End Turn", MenuAction.END_TURN)
	popup.add_item("Objectives", MenuAction.OBJECTIVES)
	popup.id_pressed.connect(_on_menu_id_pressed)

func _setup_actions_menu() -> void:
	if ui_theme != null:
		actions_menu.theme = ui_theme
	actions_menu.id_pressed.connect(_on_action_menu_id_pressed)
	actions_menu.popup_hide.connect(_on_actions_menu_hidden)

func _setup_damage_popup() -> void:
	if damage_popup == null:
		return
	damage_popup.visible = false
	_set_mouse_ignore_recursive(damage_popup)
	if ui_theme != null and damage_popup.theme == null:
		damage_popup.theme = ui_theme

func _set_mouse_ignore_recursive(node: Node) -> void:
	if node is Control:
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children():
		_set_mouse_ignore_recursive(child)

func _normalize_na_text(value: Variant, fallback: String = "0") -> String:
	var text := str(value).strip_edges()
	if text == "" or text.to_upper() == "N/A":
		return fallback
	return text

func _resolve_flag_texture(preview_data: Dictionary, texture_key: String, faction_key: String) -> Texture2D:
	var tex: Variant = preview_data.get(texture_key, null)
	if tex is Texture2D:
		return tex as Texture2D
	if preview_data.has(faction_key):
		return get_flag_for_faction(int(preview_data[faction_key]))
	return null

func show_attack_preview_data(
	anchor_screen_pos: Vector2,
	preview_data: Dictionary,
	anchor_cell: Vector2i = Vector2i(-1, -1),
	actor_in_square: bool = false
) -> void:
	_last_anchor_cell = anchor_cell
	hide_actions_menu()

	var in_square := actor_in_square or bool(preview_data.get("attacker_in_square", false))
	var show_fire := bool(preview_data.get("show_fire", false))
	var show_charge := bool(preview_data.get("show_charge", false)) and not in_square
	if not show_fire and not show_charge:
		hide_damage_popup()
		return

	var atk_flag := _resolve_flag_texture(preview_data, "attacker_flag", "attacker_faction")
	var def_flag := _resolve_flag_texture(preview_data, "defender_flag", "defender_faction")

	fire_row.visible = show_fire
	if show_fire:
		fire_attacker_flag.texture = atk_flag
		fire_defender_flag.texture = def_flag
		fire_dmg_done.text = _normalize_na_text(preview_data.get("fire_done", "0"))
		fire_dmg_taken.text = _normalize_na_text(preview_data.get("fire_taken", "0"))

	charge_row.visible = show_charge
	if show_charge:
		var raw_pct: Variant = preview_data.get("charge_percent", "")
		if str(raw_pct).strip_edges() == "":
			raw_pct = preview_data.get("charge_done", "0")
		var pct_text := _normalize_na_text(raw_pct, "0")
		charge_success_percent.visible = true
		charge_success_percent.text = pct_text
	else:
		charge_success_percent.visible = false
		charge_success_percent.text = "0"

	damage_popup.reset_size()
	var sz := damage_popup.get_combined_minimum_size()
	var vp_size := get_viewport().get_visible_rect().size
	damage_popup.position = _compute_smart_popup_pos(anchor_screen_pos, sz, vp_size).round()
	damage_popup.visible = true

func show_attack_preview_lines(
	anchor_screen_pos: Vector2,
	lines: Array[String],
	anchor_cell: Vector2i = Vector2i(-1, -1)
) -> void:
	var clean: PackedStringArray = []
	for line in lines:
		var t := line.strip_edges()
		if t != "":
			clean.append(t)

	if clean.is_empty():
		hide_damage_popup()
		return

	show_attack_preview_data(anchor_screen_pos, {
		"show_fire": true,
		"fire_done": _normalize_na_text(clean[0]),
		"fire_taken": _normalize_na_text(clean[1] if clean.size() > 1 else "0"),
		"show_charge": false,
	}, anchor_cell)

func hide_damage_popup() -> void:
	if damage_popup == null:
		return
	damage_popup.visible = false
	fire_dmg_done.text = "0"
	fire_dmg_taken.text = "0"
	charge_success_percent.text = "0"
	charge_success_percent.visible = false

func show_actions_for_move(
	anchor_screen_pos: Vector2,
	dest_cell: Vector2i,
	can_fire: bool = false,
	can_charge: bool = false,
	can_square: bool = false,
	can_reform: bool = false,
	actor_in_square: bool = false
) -> void:
	_prepare_menu(dest_cell)
	var allow_charge := can_charge and not actor_in_square
	if allow_charge:
		actions_menu.add_item("Charge", ActionMenuId.CHARGE)
	if can_fire:
		actions_menu.add_item("Fire", ActionMenuId.FIRE)
	if can_square:
		actions_menu.add_item("Square", ActionMenuId.FORM_SQUARE)
	if can_reform:
		actions_menu.add_item("Reform", ActionMenuId.REFORM)
	actions_menu.add_item("Wait", ActionMenuId.WAIT)
	actions_menu.add_item("Cancel", ActionMenuId.CANCEL)
	_popup_actions_menu_at(anchor_screen_pos)

func show_actions_for_attack(
	anchor_screen_pos: Vector2,
	_launch_cell: Vector2i,
	can_cycle: bool = false,
	target_cell: Vector2i = Vector2i(-1, -1),
	can_fire: bool = true,
	can_charge: bool = false,
	actor_in_square: bool = false
) -> void:
	_prepare_menu(target_cell)
	var allow_charge := can_charge and not actor_in_square
	if allow_charge:
		actions_menu.add_item("Charge", ActionMenuId.CHARGE)
	if can_fire:
		actions_menu.add_item("Fire", ActionMenuId.FIRE)
	if not allow_charge and not can_fire:
		actions_menu.add_item("Attack", ActionMenuId.CONFIRM)
	actions_menu.add_item("Wait", ActionMenuId.WAIT)
	if can_cycle:
		actions_menu.add_item("Cycle", ActionMenuId.CYCLE_TILE)
	actions_menu.add_item("Cancel", ActionMenuId.CANCEL)
	_popup_actions_menu_at(anchor_screen_pos)

func _prepare_menu(anchor_cell: Vector2i) -> void:
	_last_anchor_cell = anchor_cell
	hide_damage_popup()
	_menu_active = false
	_action_dispatching = false
	actions_menu.clear()

func hide_actions_menu() -> void:
	_menu_active = false
	if actions_menu.visible:
		_action_dispatching = true
		actions_menu.hide()
		call_deferred("_finish_action_dispatch")

func _popup_actions_menu_at(anchor_pos: Vector2) -> void:
	actions_menu.reset_size()
	var menu_size := Vector2(actions_menu.get_contents_minimum_size())
	if menu_size <= Vector2.ZERO:
		menu_size = Vector2(actions_menu.size)
	var vp_size := get_viewport().get_visible_rect().size
	_opened_frame = Engine.get_process_frames()
	_menu_active = true
	actions_menu.popup(Rect2i(_compute_smart_popup_pos(anchor_pos, menu_size, vp_size).round(), menu_size.round()))

func _compute_smart_popup_pos(anchor: Vector2, size: Vector2, vp_size: Vector2) -> Vector2:
	var x := (anchor.x - size.x - action_menu_gap) if (vp_size.x - anchor.x < anchor.x) else (anchor.x + action_menu_gap)
	x = clampf(x, action_menu_edge_padding, maxf(action_menu_edge_padding, vp_size.x - size.x - action_menu_edge_padding))
	var y := clampf(anchor.y - size.y * 0.5, 0.0, maxf(0.0, vp_size.y - size.y))
	return Vector2(x, y)

func _on_action_menu_id_pressed(id: int) -> void:
	if _action_dispatching:
		return
	_action_dispatching = true
	_menu_active = false
	match id:
		ActionMenuId.CONFIRM: action_confirm_requested.emit()
		ActionMenuId.FIRE: action_fire_requested.emit()
		ActionMenuId.CHARGE: action_charge_requested.emit()
		ActionMenuId.FORM_SQUARE: action_square_requested.emit()
		ActionMenuId.REFORM: action_reform_requested.emit()
		ActionMenuId.WAIT: action_wait_requested.emit()
		ActionMenuId.CYCLE_TILE: action_cycle_requested.emit()
		ActionMenuId.CANCEL: action_cancel_requested.emit()
	call_deferred("_finish_action_dispatch")

func _finish_action_dispatch() -> void:
	_action_dispatching = false

func _on_actions_menu_hidden() -> void:
	if _action_dispatching or not _menu_active:
		return
	_menu_active = false
	call_deferred("_deferred_cancel_if_not_dispatched")

func _deferred_cancel_if_not_dispatched() -> void:
	if not _action_dispatching:
		action_cancel_requested.emit()

func _on_menu_id_pressed(id: int) -> void:
	if id == MenuAction.END_TURN:
		end_turn_requested.emit()
	elif id == MenuAction.OBJECTIVES:
		objectives_requested.emit()

func _on_viewport_resized() -> void:
	if _slide_tween == null or not _slide_tween.is_valid():
		_snap_to_rest()

func _snap_to_rest() -> void:
	slide_container.reset_size()
	slide_container.position.x = _rest_x(_on_right)
	_flip_switch_icon(_on_right)

func toggle_side(margin: float = -1.0) -> void:
	var pad := margin_x if margin < 0.0 else margin
	var going_right := not _on_right
	var vw := slide_container.get_viewport_rect().size.x

	slide_container.reset_size()
	var bar_w := maxf(slide_container.size.x, slide_container.get_combined_minimum_size().x)
	var exit_x := -bar_w - pad if going_right else vw + pad
	var enter_x := vw + pad if going_right else -bar_w - pad
	var final_x := (vw - bar_w - pad) if going_right else pad

	_on_right = going_right
	options_menu.disabled = true

	if _slide_tween != null and _slide_tween.is_valid():
		_slide_tween.kill()

	_slide_tween = create_tween().set_trans(Tween.TRANS_CUBIC)
	_slide_tween.tween_property(slide_container, ^"position:x", exit_x, duration).set_ease(Tween.EASE_IN)
	_slide_tween.tween_callback(func() -> void:
		slide_container.position.x = enter_x
		_flip_switch_icon(_on_right)
	)
	_slide_tween.tween_property(slide_container, ^"position:x", final_x, duration).set_ease(Tween.EASE_OUT)
	_slide_tween.finished.connect(func() -> void: options_menu.disabled = false, CONNECT_ONE_SHOT)

func _flip_switch_icon(flipped: bool) -> void:
	switch_side_button.pivot_offset = switch_side_button.size * 0.5
	switch_side_button.scale.x = -1.0 if flipped else 1.0

func _rest_x(on_right: bool) -> float:
	var vw := slide_container.get_viewport_rect().size.x
	var bar_w := maxf(slide_container.size.x, slide_container.get_combined_minimum_size().x)
	return (vw - bar_w - margin_x) if on_right else margin_x
