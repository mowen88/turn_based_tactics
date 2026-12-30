class_name CombatRules
extends Resource

@export var min_damage: int = 1
@export var defense_star_weight: float = 1.0
@export var allow_counterattack: bool = true
@export var counter_damage_scale: float = 0.75
@export var matchup_multipliers: Dictionary = {} # e.g. {"light_cavalry:line_infantry": 1.25}

func get_multiplier(attacker: UnitActor, defender: UnitActor) -> float:
	if attacker == null or attacker.data == null or defender == null or defender.data == null:
		return 1.0
	var atk_key := _unit_key(attacker.data)
	var def_key := _unit_key(defender.data)
	return float(matchup_multipliers.get("%s:%s" % [atk_key, def_key], 1.0))

func compute_attack_damage(attacker: UnitActor, defender: UnitActor, defender_terrain: TerrainData) -> int:
	if attacker == null or attacker.data == null or defender == null:
		return 0
	var base_atk: float = float(attacker.data.base_attack)
	var def_stars: float = float(defender_terrain.defense_stars) if defender_terrain != null else 0.0
	var mult := get_multiplier(attacker, defender)
	var raw := (base_atk * mult) - (def_stars * defense_star_weight)
	return maxi(min_damage, int(round(raw)))

func _unit_key(data: Resource) -> String:
	if "id" in data and str(data.id) != "":
		return str(data.id)
	return data.resource_name
