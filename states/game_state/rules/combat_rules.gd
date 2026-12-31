class_name CombatRules
extends Resource

@export var min_damage: int = 1
@export var defense_star_weight: float = 1.0
@export var allow_counterattack: bool = true
@export var counter_damage_scale: float = 0.75
@export var matchup_multipliers: Dictionary = {} # e.g. {"light_cavalry:line_infantry": 1.25}

@export_group("Deterministic Morale & HP Scaling")
@export var hp_damage_floor: float = 0.65
@export var low_hp_shock_threshold: float = 0.40
@export var heavy_hit_shock_threshold: float = 0.35
@export var square_defense_bonus: float = 2.0
@export var artillery_shock_bonus: int = 1
@export var cavalry_charge_shock_bonus: int = 1

func get_multiplier(attacker: UnitActor, defender: UnitActor) -> float:
	if attacker == null or attacker.data == null or defender == null or defender.data == null:
		return 1.0
	var atk_key := _unit_key(attacker.data)
	var def_key := _unit_key(defender.data)
	return float(matchup_multipliers.get("%s:%s" % [atk_key, def_key], 1.0))

func get_hp_power_factor(unit: UnitActor) -> float:
	if unit == null:
		return hp_damage_floor
	var max_hp := maxi(1, unit.get_max_hp())
	var ratio := clampf(float(unit.hp) / float(max_hp), 0.0, 1.0)
	return lerpf(hp_damage_floor, 1.0, ratio)

func compute_attack_damage(
	attacker: UnitActor,
	defender: UnitActor,
	defender_terrain: TerrainData
) -> int:
	if attacker == null or attacker.data == null or defender == null:
		return 0

	var base_atk: float = float(attacker.data.base_attack)
	var mult := get_multiplier(attacker, defender)
	var hp_factor := get_hp_power_factor(attacker)

	var def_stars: float = float(defender_terrain.defense_stars) if defender_terrain != null else 0.0
	if defender.in_square:
		def_stars += square_defense_bonus

	var raw := (base_atk * mult * hp_factor) - (def_stars * defense_star_weight)
	return maxi(min_damage, int(round(raw)))

func can_counterattack(defender: UnitActor, attacker: UnitActor) -> bool:
	if not allow_counterattack or defender == null or attacker == null:
		return false
	if defender.hp <= 0 or defender.morale_state != UnitActor.MoraleState.STEADY:
		return false
	if defender.in_square:
		return false
	return true

func is_square_bounce(attacker: UnitActor, defender: UnitActor) -> bool:
	if attacker == null or attacker.data == null or defender == null:
		return false
	return defender.in_square and _unit_class(attacker.data) == UnitData.UnitClass.CAVALRY

func preview_attack(
	attacker: UnitActor,
	defender: UnitActor,
	defender_terrain: TerrainData,
	has_commander_aura: bool = false
) -> Dictionary:
	var hp_damage := compute_attack_damage(attacker, defender, defender_terrain)
	var max_hp := maxi(1, defender.get_max_hp()) if defender != null else 100
	var hp_before := defender.hp if defender != null else max_hp
	var hp_after := maxi(0, hp_before - hp_damage)
	var hp_percent := int(round(float(hp_damage) / float(max_hp) * 100.0))
	var hp_before_percent := int(round(float(hp_before) / float(max_hp) * 100.0))
	var hp_after_percent := int(round(float(hp_after) / float(max_hp) * 100.0))

	var morale_before := defender.morale_state if defender != null else UnitActor.MoraleState.STEADY
	var morale_after := compute_morale_after_attack(attacker, defender, hp_damage, has_commander_aura)

	var bounce := is_square_bounce(attacker, defender)
	var atk_hp_ratio := float(attacker.hp) / float(maxi(1, attacker.get_max_hp())) if attacker != null else 1.0
	var heavy_hit := float(hp_damage) / float(max_hp) >= heavy_hit_shock_threshold

	return {
		"hp_damage": hp_damage,
		"hp_after": hp_after,
		"hp_percent": hp_percent,
		"hp_before_percent": hp_before_percent,
		"hp_after_percent": hp_after_percent,
		"morale_before": morale_before,
		"morale_after": morale_after,
		"morale_changed": morale_after != morale_before,
		"can_counter": can_counterattack(defender, attacker),
		"tag": &"SQUARE_BOUNCE" if bounce else &"",
		"heavy_hit": heavy_hit,
		"low_hp_attacker": atk_hp_ratio < low_hp_shock_threshold,
		"will_retreat": morale_after == UnitActor.MoraleState.ROUTING,
	}

func compute_morale_after_attack(
	attacker: UnitActor,
	defender: UnitActor,
	hp_damage: int,
	has_commander_aura: bool = false
) -> UnitActor.MoraleState:
	if defender == null:
		return UnitActor.MoraleState.STEADY

	var current := defender.morale_state
	var shock := _compute_shock_points(attacker, defender, hp_damage, has_commander_aura)
	var threshold := _morale_threshold(current, defender)

	if shock < threshold:
		return current

	match current:
		UnitActor.MoraleState.STEADY:
			return UnitActor.MoraleState.DISORDERED
		UnitActor.MoraleState.DISORDERED:
			return UnitActor.MoraleState.ROUTING
		_:
			return UnitActor.MoraleState.ROUTING

func compute_attacker_bounce_shock(attacker: UnitActor, defender: UnitActor) -> UnitActor.MoraleState:
	if not is_square_bounce(attacker, defender):
		return attacker.morale_state if attacker != null else UnitActor.MoraleState.STEADY

	match attacker.morale_state:
		UnitActor.MoraleState.STEADY:
			return UnitActor.MoraleState.DISORDERED
		UnitActor.MoraleState.DISORDERED:
			return UnitActor.MoraleState.ROUTING
		_:
			return UnitActor.MoraleState.ROUTING

func _compute_shock_points(
	attacker: UnitActor,
	defender: UnitActor,
	hp_damage: int,
	has_commander_aura: bool
) -> int:
	if attacker == null or attacker.data == null:
		return 0

	var shock := 1
	var atk_class := _unit_class(attacker.data)

	if atk_class == UnitData.UnitClass.ARTILLERY:
		shock += artillery_shock_bonus
	elif atk_class == UnitData.UnitClass.CAVALRY and not is_square_bounce(attacker, defender):
		shock += cavalry_charge_shock_bonus

	var atk_hp_ratio := float(attacker.hp) / float(maxi(1, attacker.get_max_hp()))
	if atk_hp_ratio < low_hp_shock_threshold:
		shock -= 1

	var max_hp := maxi(1, defender.get_max_hp()) if defender != null else 100
	if float(hp_damage) / float(max_hp) >= heavy_hit_shock_threshold:
		shock += 1

	if has_commander_aura:
		shock -= 1

	return maxi(0, shock)

func _morale_threshold(state: UnitActor.MoraleState, defender: UnitActor) -> int:
	var base := 2 if state == UnitActor.MoraleState.STEADY else 1
	if defender != null and defender.in_square and state == UnitActor.MoraleState.STEADY:
		base += 1
	return base

func _unit_class(data: Resource) -> UnitData.UnitClass:
	if "unit_class" in data:
		return data.unit_class
	return UnitData.UnitClass.INFANTRY

func _unit_key(data: Resource) -> String:
	if "id" in data and str(data.id) != "":
		return str(data.id)
	return data.resource_name
