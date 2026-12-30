class_name Camera
extends Camera2D

@export var pan_speed: float = 400.0
@export var min_zoom: float = 0.5
@export var max_zoom: float = 3.0
@export var zoom_step: float = 0.25
@export var clamp_zoom_to_bounds: bool = true

var _is_dragging: bool = false
var _bounds_world: Rect2 = Rect2()
var _has_bounds: bool = false
var camera_locked: bool = false

func _ready() -> void:
	position_smoothing_enabled = false
	_sync_initial_limits()

func set_bounds_world(rect: Rect2) -> void:
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		_has_bounds = false
		return
	_bounds_world = rect
	_has_bounds = true
	limit_left = int(floor(rect.position.x))
	limit_top = int(floor(rect.position.y))
	limit_right = int(ceil(rect.end.x))
	limit_bottom = int(ceil(rect.end.y))
	_set_zoom(zoom.x)
	_clamp_position()

func _sync_initial_limits() -> void:
	if limit_right > limit_left and limit_bottom > limit_top:
		_bounds_world = Rect2(
			Vector2(limit_left, limit_top),
			Vector2(limit_right - limit_left, limit_bottom - limit_top)
		)
		_has_bounds = true

func _unhandled_input(event: InputEvent) -> void:
	if camera_locked:
		_is_dragging = false
		return

	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_MIDDLE or event.button_index == MOUSE_BUTTON_RIGHT:
			_is_dragging = event.pressed
		elif event.pressed:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				_set_zoom(zoom.x + zoom_step)
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_set_zoom(zoom.x - zoom_step)

	elif event is InputEventMouseMotion and _is_dragging:
		global_position -= event.relative / zoom
		_clamp_position()

func _process(delta: float) -> void:
	if camera_locked:
		return

	var dir := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	if dir != Vector2.ZERO:
		global_position += dir * (pan_speed / zoom.x) * delta
		_clamp_position()

func _get_effective_min_zoom() -> float:
	var floor_zoom := min_zoom
	if clamp_zoom_to_bounds and _has_bounds:
		var vp_size := get_viewport_rect().size
		if vp_size.x > 0.0 and vp_size.y > 0.0:
			var fit_x := vp_size.x / _bounds_world.size.x
			var fit_y := vp_size.y / _bounds_world.size.y
			floor_zoom = maxf(floor_zoom, maxf(fit_x, fit_y))
	return minf(floor_zoom, max_zoom)

func _set_zoom(target: float) -> void:
	var z := clampf(target, _get_effective_min_zoom(), max_zoom)
	zoom = Vector2(z, z)
	_clamp_position()

func _clamp_position() -> void:
	if not _has_bounds:
		return
	var vp_size := get_viewport_rect().size
	if vp_size.x <= 0.0 or vp_size.y <= 0.0:
		return

	var half_view := (vp_size * 0.5) / zoom

	var min_x := _bounds_world.position.x + half_view.x
	var max_x := _bounds_world.end.x - half_view.x
	if min_x <= max_x:
		global_position.x = clampf(global_position.x, min_x, max_x)
	else:
		global_position.x = _bounds_world.get_center().x

	var min_y := _bounds_world.position.y + half_view.y
	var max_y := _bounds_world.end.y - half_view.y
	if min_y <= max_y:
		global_position.y = clampf(global_position.y, min_y, max_y)
	else:
		global_position.y = _bounds_world.get_center().y
