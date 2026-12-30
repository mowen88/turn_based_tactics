class_name TileInfoLayer
extends CanvasLayer

signal closed()

@onready var _backdrop: Control = $Backdrop
@onready var _panel: PanelContainer = $Backdrop/TileInfoPanel
@onready var _terrain_label: Label = $Backdrop/TileInfoPanel/VBoxContainer/TerrainDataLabel
@onready var _unit_label: Label = $Backdrop/TileInfoPanel/VBoxContainer/UnitDataLabel

func _ready() -> void:
	visible = false
	if _backdrop != null and not _backdrop.gui_input.is_connected(_on_backdrop_gui_input):
		_backdrop.gui_input.connect(_on_backdrop_gui_input)

func show_inspect(cell: Vector2i, terrain: TerrainData, unit: UnitActor) -> void:
	_terrain_label.text = "Terrain: %s" % _terrain_name(terrain, cell)
	_unit_label.text = "Unit: %s" % _unit_name(unit) if unit != null else "Unit: None"
	_panel.reset_size()
	visible = true

func hide_inspect() -> void:
	if not visible:
		return
	visible = false
	closed.emit()

func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		hide_inspect()

func _on_backdrop_gui_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_backdrop.accept_event()
		hide_inspect()

func _unit_name(unit: UnitActor) -> String:
	if "unit_name" in unit and str(unit.unit_name) != "":
		return str(unit.unit_name)
	if "data" in unit and unit.data != null and "display_name" in unit.data:
		return str(unit.data.display_name)
	return unit.name

func _terrain_name(terrain: TerrainData, cell: Vector2i) -> String:
	if terrain != null:
		if "display_name" in terrain and str(terrain.display_name) != "":
			return str(terrain.display_name)
		if "terrain_name" in terrain and str(terrain.terrain_name) != "":
			return str(terrain.terrain_name)
		if terrain.resource_name != "":
			return terrain.resource_name
	return "Border (%d, %d)" % [cell.x, cell.y]
