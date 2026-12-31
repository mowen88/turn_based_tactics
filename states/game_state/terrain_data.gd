class_name TerrainData
extends Resource

enum MoveType { FOOT, MOUNTED, WHEELS }

@export var id: StringName = &"plain"
@export var display_name: String = "Plain"
@export var defense_stars: int = 0
@export var blocks_los: bool = false
@export var debug_color: Color = Color(0.38, 0.62, 0.30)
@export var move_costs: Dictionary = {
	MoveType.FOOT: 1,
	MoveType.MOUNTED: 1,
	MoveType.WHEELS: 1,
}

func get_move_cost(move_type: MoveType) -> int:
	return int(move_costs.get(move_type, 1))
