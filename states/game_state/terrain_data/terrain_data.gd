class_name TerrainData
extends Resource

enum MoveType {
	FOOT,
	HOOVES,
	WHEELS
}

@export var id: StringName = &"plains"
@export var display_name: String = "Plains"
@export_range(0, 4) var defense_stars: int = 1
@export var debug_color: Color = Color(0.45, 0.72, 0.35)
@export var blocks_los: bool = false

## Movement cost per MoveType. Use -1 for impassable.
@export var move_costs: Dictionary[MoveType, int] = {
	MoveType.FOOT: 1,
	MoveType.HOOVES: 1,
	MoveType.WHEELS: 1,
}

func get_move_cost(move_type: MoveType) -> int:
	return move_costs.get(move_type, -1)
