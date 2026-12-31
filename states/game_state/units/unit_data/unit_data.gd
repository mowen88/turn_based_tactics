class_name UnitData
extends Resource

enum UnitClass {
	INFANTRY,
	SKIRMISHER,
	CAVALRY,
	ARTILLERY,
	COMMANDER,
}

enum MoveType {
	FOOT,
	MOUNTED,
	WHEELS,
}

@export var id: StringName = &""
@export var display_name: String = ""
@export var unit_class: UnitClass = UnitClass.INFANTRY

@export_group("Stats")
@export var max_hp: int = 100
@export var base_attack: int = 10
@export var move_type: MoveType = MoveType.FOOT
@export var move_range: int = 3
@export var min_attack_range: int = 1
@export var max_attack_range: int = 1

@export_group("Tactical & Formation")
@export var can_form_square: bool = false
@export var aura_radius: int = 0 # Used by Commander to rally / support nearby units

@export_group("Visuals")
@export var sprite_frames: SpriteFrames
@export var debug_color: Color = Color.DODGER_BLUE
