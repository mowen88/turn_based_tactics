class_name UnitActor
extends Node2D

enum MoraleState {
	STEADY,
	DISORDERED,
	ROUTING,
}

signal morale_state_changed(unit: UnitActor, old_state: MoraleState, new_state: MoraleState)
signal square_state_changed(unit: UnitActor, formed: bool)

@export var data: UnitData
@export var faction: int = 0 # Permanent army ID (0 = French, 1 = British, etc.)
@export var tile_size: float = 32.0
@export var fallback_frames: SpriteFrames

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var morale_label: Label = $Label

var hp: int = 100
var morale_state: MoraleState = MoraleState.STEADY
var facing: Vector2i = Vector2i.RIGHT
var in_square: bool = false
var routing_turns_left: int = 0

var grid_pos: Vector2i = Vector2i(-1, -1)
var has_moved: bool = false
var has_acted: bool = false

func _ready() -> void:
	if data:
		hp = data.max_hp
	morale_state = MoraleState.STEADY
	in_square = false
	routing_turns_left = 0
	apply_visuals()
	_sync_morale_label()
	queue_redraw()

func get_max_hp() -> int:
	return data.max_hp if data != null else 100

func can_form_square() -> bool:
	if morale_state != MoraleState.STEADY:
		return false
	if data == null:
		return false
	if "can_form_square" in data:
		return bool(data.can_form_square)
	if "unit_class" in data:
		return data.unit_class == UnitData.UnitClass.INFANTRY
	return false

func set_square(formed: bool) -> void:
	var next := formed and can_form_square()
	if in_square == next:
		return
	in_square = next
	square_state_changed.emit(self, in_square)
	_sync_morale_label()
	queue_redraw()

func form_square() -> void:
	if not can_form_square():
		return
	set_square(true)
	mark_acted()

func set_morale_state(next_state: MoraleState) -> void:
	var old_state := morale_state
	if next_state == old_state:
		return

	morale_state = next_state

	if morale_state != MoraleState.STEADY and in_square:
		in_square = false
		square_state_changed.emit(self, false)

	if morale_state == MoraleState.ROUTING:
		routing_turns_left = 1
	else:
		routing_turns_left = 0

	set_spent_visual(has_acted)
	_sync_morale_label()
	morale_state_changed.emit(self, old_state, morale_state)
	queue_redraw()

func step_morale_down(steps: int = 1) -> void:
	if steps <= 0:
		return
	var target := morale_state
	for _i in range(steps):
		match target:
			MoraleState.STEADY:
				target = MoraleState.DISORDERED
			MoraleState.DISORDERED, MoraleState.ROUTING:
				target = MoraleState.ROUTING
				break
	set_morale_state(target)

func rally_morale(steps: int = 1, rally_from_routing: bool = false) -> void:
	if steps <= 0:
		return
	if morale_state == MoraleState.ROUTING and not rally_from_routing:
		return
	var target := morale_state
	for _i in range(steps):
		match target:
			MoraleState.ROUTING:
				target = MoraleState.DISORDERED
			MoraleState.DISORDERED:
				target = MoraleState.STEADY
			MoraleState.STEADY:
				break
	set_morale_state(target)

func reform() -> void:
	if morale_state == MoraleState.DISORDERED:
		set_morale_state(MoraleState.STEADY)
	mark_acted()

func set_facing_toward(target_cell: Vector2i) -> void:
	var delta := target_cell - grid_pos
	if delta == Vector2i.ZERO:
		return
	if absi(delta.x) >= absi(delta.y):
		facing = Vector2i(signi(delta.x), 0)
	else:
		facing = Vector2i(0, signi(delta.y))
	if sprite != null and facing.x != 0:
		sprite.flip_h = facing.x < 0
	queue_redraw()

func apply_visuals() -> void:
	if sprite == null:
		return

	var frames: SpriteFrames = data.sprite_frames if data else null
	if frames == null:
		frames = fallback_frames

	sprite.sprite_frames = frames
	if frames != null:
		play_anim(&"idle")
	else:
		sprite.stop()

	set_spent_visual(has_acted)
	_sync_morale_label()
	queue_redraw()

func play_anim(anim_name: StringName) -> void:
	if sprite == null or sprite.sprite_frames == null:
		return
	if sprite.sprite_frames.has_animation(anim_name):
		sprite.play(anim_name)
	elif sprite.sprite_frames.has_animation(&"default"):
		sprite.play(&"default")

func set_spent_visual(spent: bool) -> void:
	has_acted = spent
	if sprite != null:
		var tint := Color(0.65, 0.65, 0.65, 1.0) if spent else Color(1.0, 1.0, 1.0, 1.0)
		match morale_state:
			MoraleState.DISORDERED:
				tint = tint.lerp(Color(1.0, 0.85, 0.35, 1.0), 0.25)
			MoraleState.ROUTING:
				tint = tint.lerp(Color(1.0, 0.35, 0.35, 1.0), 0.35)
		sprite.modulate = tint
	queue_redraw()

func mark_acted() -> void:
	has_acted = true
	set_spent_visual(true)

func reset_turn() -> void:
	has_moved = false
	has_acted = false
	if morale_state == MoraleState.ROUTING:
		if routing_turns_left > 0:
			routing_turns_left -= 1
		if routing_turns_left <= 0:
			set_morale_state(MoraleState.DISORDERED)
	set_spent_visual(false)
	_sync_morale_label()
	play_anim(&"idle")

func _sync_morale_label() -> void:
	if morale_label == null:
		return
	match morale_state:
		MoraleState.STEADY:
			morale_label.text = "SQ" if in_square else "STD"
			morale_label.modulate = Color(0.95, 0.95, 0.65, 1.0) if in_square else Color(0.45, 1.0, 0.55, 1.0)
		MoraleState.DISORDERED:
			morale_label.text = "DIS"
			morale_label.modulate = Color(1.0, 0.82, 0.25, 1.0)
		MoraleState.ROUTING:
			morale_label.text = "RT"
			morale_label.modulate = Color(1.0, 0.35, 0.35, 1.0)

func _draw() -> void:
	var has_sprite: bool = sprite != null and sprite.sprite_frames != null

	if not has_sprite:
		var pad: float = maxf(2.0, tile_size * 0.16)
		var size: float = tile_size - pad * 2.0
		var rect := Rect2(Vector2(-size * 0.5, -size * 0.5), Vector2(size, size))

		var base_color: Color = data.debug_color if data else Color.DODGER_BLUE
		if faction == 1:
			base_color = base_color.lerp(Color.CRIMSON, 0.65)
		if has_acted:
			base_color = base_color.darkened(0.45)

		draw_rect(rect, base_color, true)
		draw_rect(rect, Color.WHITE, false, 1.5)

	# HP bar along the bottom edge
	var bar_w: float = tile_size * 0.72
	var bar_h: float = 3.0
	var bar_y: float = tile_size * 0.5 - bar_h - 1.0
	var max_val: float = float(maxi(1, get_max_hp()))
	var ratio: float = clampf(float(hp) / max_val, 0.0, 1.0)
	draw_rect(Rect2(Vector2(-bar_w * 0.5, bar_y), Vector2(bar_w, bar_h)), Color(0, 0, 0, 0.75), true)
	draw_rect(Rect2(Vector2(-bar_w * 0.5, bar_y), Vector2(bar_w * ratio, bar_h)), Color(0.25, 0.9, 0.35), true)

	# Traffic-light morale dot in the top-left corner
	_draw_morale_dot()

	# Compact square-formation pip in the top-right corner
	if in_square:
		var sq_pos := Vector2(tile_size * 0.42 - 4.0, -tile_size * 0.42).round()
		draw_rect(Rect2(sq_pos - Vector2.ONE, Vector2(6, 6)), Color(0.08, 0.08, 0.08, 0.95), true)
		draw_rect(Rect2(sq_pos, Vector2(4, 4)), Color(1.0, 0.96, 0.65, 1.0), true)

func _draw_morale_dot() -> void:
	var dot_color := Color(0.25, 0.90, 0.35, 1.0)
	match morale_state:
		MoraleState.STEADY:
			dot_color = Color(0.25, 0.90, 0.35, 1.0)
		MoraleState.DISORDERED:
			dot_color = Color(1.0, 0.80, 0.18, 1.0)
		MoraleState.ROUTING:
			dot_color = Color(0.95, 0.20, 0.20, 1.0)

	var pos := Vector2(-tile_size * 0.42, -tile_size * 0.42).round()
	draw_rect(Rect2(pos - Vector2.ONE, Vector2(6, 6)), Color(0.08, 0.08, 0.08, 0.95), true)
	draw_rect(Rect2(pos, Vector2(4, 4)), dot_color, true)
