class_name DeadzoneJoystick
extends Control
## Multi-touch translucent virtual joystick returning normalized direction vector.

signal joystick_changed(direction: Vector2)

const MAX_RADIUS := 58.0
const DEADZONE := 0.12

var _touch_index: int = -1
var _knob_offset := Vector2.ZERO
var _current_dir := Vector2.ZERO


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(152.0, 152.0)


func is_active() -> bool:
	return _touch_index != -1


func get_active_touch_index() -> int:
	return _touch_index


func is_point_in_capture_zone(screen_pos: Vector2) -> bool:
	var vp_size: Vector2 = get_viewport_rect().size
	if vp_size.x <= 1.0 or vp_size.y <= 1.0:
		return false
	return screen_pos.x < vp_size.x * 0.34 and screen_pos.y > vp_size.y * 0.42


func try_claim_touch(touch_idx: int, screen_pos: Vector2) -> bool:
	if _touch_index != -1:
		return false
	if not is_point_in_capture_zone(screen_pos):
		return false
	_touch_index = touch_idx
	_update_from_screen_pos(screen_pos)
	return true


func handle_touch_release(touch_idx: int) -> bool:
	if touch_idx != _touch_index:
		return false
	_release()
	return true


func handle_drag(touch_idx: int, screen_pos: Vector2) -> bool:
	if touch_idx != _touch_index:
		return false
	_update_from_screen_pos(screen_pos)
	return true


func _update_from_screen_pos(screen_pos: Vector2) -> void:
	var center: Vector2 = global_position + size * 0.5
	var delta_vec: Vector2 = screen_pos - center
	var dist: float = delta_vec.length()
	if dist > MAX_RADIUS:
		delta_vec = (delta_vec / dist) * MAX_RADIUS
	_knob_offset = delta_vec

	var norm: Vector2 = delta_vec / MAX_RADIUS
	if norm.length() < DEADZONE:
		norm = Vector2.ZERO
	if norm != _current_dir:
		_current_dir = norm
		joystick_changed.emit(_current_dir)
	queue_redraw()


func _release() -> void:
	_touch_index = -1
	_knob_offset = Vector2.ZERO
	if _current_dir != Vector2.ZERO:
		_current_dir = Vector2.ZERO
		joystick_changed.emit(Vector2.ZERO)
	queue_redraw()


func _draw() -> void:
	var center: Vector2 = size * 0.5
	var outer_r: float = minf(size.x, size.y) * 0.45
	draw_circle(center, outer_r, Color(0.06, 0.10, 0.08, 0.40))
	draw_arc(center, outer_r, 0.0, TAU, 36, Color(0.62, 0.80, 0.58, 0.72), 2.5)
	draw_arc(center, outer_r * 0.42, 0.0, TAU, 24, Color(0.62, 0.80, 0.58, 0.25), 1.5)

	var knob_pos: Vector2 = center + _knob_offset
	var knob_color: Color = Color(0.76, 0.92, 0.70, 0.78) if _touch_index != -1 else Color(0.70, 0.82, 0.68, 0.55)
	draw_circle(knob_pos, 26.0, knob_color)
	draw_arc(knob_pos, 26.0, 0.0, TAU, 24, Color(0.14, 0.22, 0.16, 0.85), 2.0)
