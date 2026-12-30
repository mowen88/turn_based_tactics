class_name UnitData
extends Resource

@export var id: StringName = &"infantry"
@export var display_name: String = "Line Infantry"
@export var sprite_frames: SpriteFrames = null
@export var move_type: TerrainData.MoveType = TerrainData.MoveType.FOOT
@export var move_range: int = 3
@export var min_range: int = 1
@export var max_range: int = 1
@export var base_attack: int = 55
@export var max_hp: int = 100
@export var cost: int = 150
@export var can_capture: bool = true
@export var debug_color: Color = Color(0.20, 0.45, 0.90)
