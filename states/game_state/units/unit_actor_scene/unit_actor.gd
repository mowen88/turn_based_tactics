class_name UnitActor
extends Node2D

@export var data: UnitData
@export var faction: int = 0 # Permanent army ID (0 = French, 1 = British, etc.)
@export var tile_size: float = 24.0
@export var fallback_frames: SpriteFrames

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D

var hp: int = 100
var grid_pos: Vector2i = Vector2i(-1, -1)
var has_moved: bool = false
var has_acted: bool = false

func _ready() -> void:
	if data:
		hp = data.max_hp
	apply_visuals()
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
		sprite.modulate = Color(0.65, 0.65, 0.65, 1.0) if spent else Color(1.0, 1.0, 1.0, 1.0)
	queue_redraw()

func mark_acted() -> void:
	has_acted = true
	set_spent_visual(true)

func reset_turn() -> void:
	has_moved = false
	has_acted = false
	set_spent_visual(false)
	play_anim(&"idle")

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
	var bar_w: float = tile_size * 0.7
	var bar_h: float = 3.0
	var bar_y: float = tile_size * 0.5 - bar_h - 1.0
	var max_val: float = float(data.max_hp) if data else 100.0
	var ratio: float = clampf(float(hp) / max_val, 0.0, 1.0)
	draw_rect(Rect2(Vector2(-bar_w * 0.5, bar_y), Vector2(bar_w, bar_h)), Color(0, 0, 0, 0.75), true)
	draw_rect(Rect2(Vector2(-bar_w * 0.5, bar_y), Vector2(bar_w * ratio, bar_h)), Color(0.25, 0.9, 0.35), true)
