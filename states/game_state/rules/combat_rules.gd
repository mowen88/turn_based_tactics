class_name CombatRules
extends Resource

@export var min_damage: int = 8
@export var defense_star_weight: float = 1.25
@export var cover_percent_per_star: float = 0.05
@export var max_cover_reduction: float = 0.35
@export var allow_counterattack: bool = true
@export var counter_damage_scale: float = 0.90
@export var charge_damage_multiplier: float = 1.40
@export var square_fire_damage_multiplier: float = 0.65
@export var matchup_multipliers: Dictionary = {} # e.g. {"light_cavalry:line_infantry": 1.35}

@export_group("Charge Rout Chance")
@export var charge_base_chance_cavalry: float = 0.70
@export var charge_base_chance_infantry: float = 0.45
@export var charge_base_chance_skirmisher: float = 0.30
@export var charge_base_chance_default: float = 0.35
@export var charge_disordered_bonus: float = 0.25
@export var charge_square_penalty: float = 0.50
@export var charge_aura_bonus: float = 0.10
@export var charge_enemy_aura_penalty: float = 0.10
@export var charge_terrain_star_penalty: float = 0.07
@export var charge_min_chance: float = 0.05
@export var charge_max_chance: float = 0.95
@export var charge_repulsed_counterattack: bool = true

@export_group("Deterministic Morale & HP Scaling")
@export var hp_damage_floor: float = 0.65
@export var low_hp_shock_threshold: float = 0.40
@export var heavy_hit_shock_threshold: float = 0.25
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
	defender_terrain: TerrainData,
	attack_kind: String = "FIRE"
) -> int:
	if attacker == null or attacker.data == null or defender == null:
		return 0

	var floor_dmg := maxi(1, min_damage)
	var base_atk := float(attacker.data.base_attack)
	var mult := get_multiplier(attacker, defender)
	var hp_factor := get_hp_power_factor(attacker)

	var def_stars := float(defender_terrain.defense_stars) if defender_terrain != null else 0.0
	var effective_stars := def_stars + (square_defense_bonus if defender.in_square else 0.0)

	var raw := (base_atk * mult * hp_factor) - (effective_stars * defense_star_weight)
	var kind := attack_kind.to_upper()
	if kind == "FIRE" and attacker.in_square:
		raw *= square_fire_damage_multiplier
	elif kind == "CHARGE" and _unit_class(attacker.data) == UnitData.UnitClass.CAVALRY:
		raw *= charge_damage_multiplier

	# Proportional cover reduction so woods (~10% at 2 stars) stay meaningful on 100 HP units.
	var cover_mult := 1.0 - minf(max_cover_reduction, def_stars * cover_percent_per_star)
	raw *= cover_mult

	return maxi(floor_dmg, int(round(raw)))

func compute_counter_damage(
	defender: UnitActor,
	attacker: UnitActor,
	attacker_terrain: TerrainData,
	defender_in_range: bool = true
) -> int:
	if not defender_in_range or not can_counterattack(defender, attacker):
		return 0
	var floor_dmg := maxi(1, min_damage)
	var raw_counter := float(compute_attack_damage(defender, attacker, attacker_terrain, "FIRE"))
	return maxi(floor_dmg, int(round(raw_counter * counter_damage_scale)))

func can_counterattack(defender: UnitActor, attacker: UnitActor) -> bool:
	if not allow_counterattack or defender == null or attacker == null:
		return false
	if defender.hp <= 0 or defender.morale_state != UnitActor.MoraleState.STEADY:
		return false
	if defender.in_square:
		return false
	return true

func compute_charge_success_chance(
	attacker: UnitActor,
	defender: UnitActor,
	defender_terrain: TerrainData,
	attacker_has_aura: bool = false,
	defender_has_aura: bool = false
) -> float:
	if attacker == null or attacker.data == null or defender == null:
		return 0.0
	if attacker.in_square or attacker.morale_state == UnitActor.MoraleState.ROUTING:
		return 0.0
	if defender.morale_state == UnitActor.MoraleState.ROUTING:
		return charge_max_chance

	var chance := _charge_base_chance(_unit_class(attacker.data))

	if defender.morale_state == UnitActor.MoraleState.DISORDERED:
		chance += charge_disordered_bonus
	if defender.in_square:
		chance -= charge_square_penalty

	var def_stars := float(defender_terrain.defense_stars) if defender_terrain != null else 0.0
	chance -= def_stars * charge_terrain_star_penalty

	var atk_hp_factor := get_hp_power_factor(attacker)
	var denom := maxf(0.0001, 1.0 - hp_damage_floor)
	var hp_t := clampf((atk_hp_factor - hp_damage_floor) / denom, 0.0, 1.0)
	chance *= lerpf(0.90, 1.05, hp_t)

	if attacker_has_aura:
		chance += charge_aura_bonus
	if defender_has_aura:
		chance -= charge_enemy_aura_penalty
	
	return clampf(chance, charge_min_chance, charge_max_chance)

func preview_volley_exchange(
	attacker: UnitActor,
	defender: UnitActor,
	defender_terrain: TerrainData,
	attacker_terrain: TerrainData,
	defender_has_aura: bool = false,
	defender_can_reply: bool = true,
	attacker_has_aura: bool = false
) -> Dictionary:
	var volley_dmg := compute_attack_damage(attacker, defender, defender_terrain, "FIRE")
	var can_ctr := defender_can_reply and can_counterattack(defender, attacker)
	var counter_dmg := compute_counter_damage(defender, attacker, attacker_terrain, can_ctr) if can_ctr else -1

	var max_hp := maxi(1, defender.get_max_hp()) if defender != null else 100
	var hp_before := defender.hp if defender != null else max_hp
	var hp_after := maxi(0, hp_before - volley_dmg)

	var morale_before := defender.morale_state if defender != null else UnitActor.MoraleState.STEADY
	var morale_after := compute_morale_after_attack(
		attacker,
		defender,
		volley_dmg,
		defender_has_aura,
		"FIRE",
		attacker_has_aura
	)

	return {
		"volley_damage": volley_dmg,
		"counter_damage": counter_dmg,
		"can_counter": can_ctr,
		"hp_after": hp_after,
		"morale_before": morale_before,
		"morale_after": morale_after,
		"morale_changed": morale_after != morale_before,
		"attacker_has_aura": attacker_has_aura,
	}

func preview_attack(
	attacker: UnitActor,
	defender: UnitActor,
	defender_terrain: TerrainData,
	has_commander_aura: bool = false
) -> Dictionary:
	return preview_attack_kind(attacker, defender, defender_terrain, has_commander_aura, "FIRE")

func preview_attack_kind(
	attacker: UnitActor,
	defender: UnitActor,
	defender_terrain: TerrainData,
	has_commander_aura: bool = false,
	attack_kind: String = "FIRE",
	attacker_has_aura: bool = false
) -> Dictionary:
	var kind := attack_kind.to_upper()
	var is_charge := kind == "CHARGE"
	var morale_before := defender.morale_state if defender != null else UnitActor.MoraleState.STEADY
	var is_overrun := is_charge and defender != null and morale_before == UnitActor.MoraleState.ROUTING

	var hp_damage := 0 if is_charge else compute_attack_damage(attacker, defender, defender_terrain, kind)
	var max_hp := maxi(1, defender.get_max_hp()) if defender != null else 100
	var hp_before := defender.hp if defender != null else max_hp
	var hp_after := 0 if is_overrun else maxi(0, hp_before - hp_damage)
	var hp_percent := int(round(float(hp_before if is_overrun else hp_damage) / float(max_hp) * 100.0))
	var hp_before_percent := int(round(float(hp_before) / float(max_hp) * 100.0))
	var hp_after_percent := int(round(float(hp_after) / float(max_hp) * 100.0))

	var charge_chance := compute_charge_success_chance(
		attacker,
		defender,
		defender_terrain,
		attacker_has_aura,
		has_commander_aura
	)
	var morale_after := UnitActor.MoraleState.ROUTING if is_charge else compute_morale_after_attack(
		attacker,
		defender,
		hp_damage,
		has_commander_aura,
		kind,
		attacker_has_aura
	)

	var atk_hp_ratio := float(attacker.hp) / float(maxi(1, attacker.get_max_hp())) if attacker != null else 1.0
	var heavy_hit := float(hp_damage) / float(max_hp) >= heavy_hit_shock_threshold

	return {
		"attack_kind": kind,
		"hp_damage": hp_damage,
		"hp_after": hp_after,
		"hp_percent": hp_percent,
		"hp_before_percent": hp_before_percent,
		"hp_after_percent": hp_after_percent,
		"morale_before": morale_before,
		"morale_after": morale_after,
		"morale_changed": morale_after != morale_before,
		"can_counter": false if is_charge else can_counterattack(defender, attacker),
		"heavy_hit": heavy_hit,
		"low_hp_attacker": atk_hp_ratio < low_hp_shock_threshold,
		"will_retreat": is_charge and not is_overrun and charge_chance > 0.0,
		"will_destroy": is_overrun,
		"charge_success_chance": charge_chance,
	}

func compute_morale_after_attack(
	attacker: UnitActor,
	defender: UnitActor,
	hp_damage: int,
	has_commander_aura: bool = false,
	attack_kind: String = "FIRE",
	attacker_has_aura: bool = false
) -> UnitActor.MoraleState:
	if defender == null:
		return UnitActor.MoraleState.STEADY

	var kind := attack_kind.to_upper()
	if kind == "CHARGE":
		return UnitActor.MoraleState.ROUTING

	var current := defender.morale_state
	var shock := _compute_shock_points(
		attacker,
		defender,
		hp_damage,
		has_commander_aura,
		kind,
		attacker_has_aura
	)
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

func _compute_shock_points(
	attacker: UnitActor,
	defender: UnitActor,
	hp_damage: int,
	has_commander_aura: bool,
	attack_kind: String = "FIRE",
	attacker_has_aura: bool = false
) -> int:
	if attacker == null or attacker.data == null:
		return 0

	var shock := 1
	var atk_class := _unit_class(attacker.data)

	if atk_class == UnitData.UnitClass.ARTILLERY:
		shock += artillery_shock_bonus
	elif atk_class == UnitData.UnitClass.CAVALRY and attack_kind.to_upper() == "CHARGE":
		shock += cavalry_charge_shock_bonus

	if attacker_has_aura:
		shock += 1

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

func _charge_base_chance(unit_class: UnitData.UnitClass) -> float:
	match unit_class:
		UnitData.UnitClass.CAVALRY:
			return charge_base_chance_cavalry
		UnitData.UnitClass.INFANTRY:
			return charge_base_chance_infantry
		UnitData.UnitClass.SKIRMISHER:
			return charge_base_chance_skirmisher
		_:
			return charge_base_chance_default

func _unit_class(data: Resource) -> UnitData.UnitClass:
	if "unit_class" in data:
		return data.unit_class
	return UnitData.UnitClass.INFANTRY

func _unit_key(data: Resource) -> String:
	if "id" in data and str(data.id) != "":
		return str(data.id)
	return data.resource_name
