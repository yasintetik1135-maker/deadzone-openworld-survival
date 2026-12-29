class_name MinimapWidget
extends Control
## Lightweight player-centered circular minimap with Airplane (Airliner) & Camp icons.

const RADAR_RANGE_M := 62.0

var _player: Node3D
var _airliner_xz := Vector2(0.0, -20.0)
var _camp_xz := Vector2(-8.0, -5.0)
var _redraw_timer: float = 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(116.0, 116.0)


func bind_player(player: Node3D, airliner_xz: Vector2, camp_xz: Vector2) -> void:
	_player = player
	_airliner_xz = airliner_xz
	_camp_xz = camp_xz
	queue_redraw()


func _process(delta: float) -> void:
	_redraw_timer += delta
	if _redraw_timer >= 0.08:
		_redraw_timer = 0.0
		queue_redraw()


func _world_to_radar(world_xz: Vector2, center: Vector2, radius: float) -> Vector2:
	if _player == null:
		return center
	var p_xz := Vector2(_player.global_position.x, _player.global_position.z)
	var rel: Vector2 = world_xz - p_xz
	# Rotate by player's yaw so "up" on minimap matches where the player is looking (-Z forward)
	var yaw: float = _player.global_rotation.y
	var c: float = cos(yaw)
	var s: float = sin(yaw)
	var local_x: float = rel.x * c - rel.y * s
	var local_y: float = rel.x * s + rel.y * c

	var max_r: float = radius - 12.0
	var offset: Vector2 = Vector2(local_x, local_y) / RADAR_RANGE_M * max_r
	if offset.length() > max_r:
		offset = offset.normalized() * max_r
	return center + offset


func _draw() -> void:
	var center: Vector2 = size * 0.5
	var radius: float = minf(size.x, size.y) * 0.48

	# Radar background & rings
	draw_circle(center, radius, Color(0.05, 0.09, 0.08, 0.76))
	draw_arc(center, radius, 0.0, TAU, 36, Color(0.46, 0.64, 0.45, 0.85), 2.0)
	draw_arc(center, radius * 0.52, 0.0, TAU, 24, Color(0.46, 0.64, 0.45, 0.28), 1.0)

	# Rotating North marker
	if _player != null:
		var yaw: float = _player.global_rotation.y
		var north_dir := Vector2(sin(yaw), -cos(yaw))
		var n_pos: Vector2 = center + north_dir * (radius - 9.0)
		draw_circle(n_pos, 3.0, Color(0.92, 0.42, 0.34, 0.9))

	# Airliner crash icon (cool cyan-white minimalist airplane silhouette)
	var plane_pt: Vector2 = _world_to_radar(_airliner_xz, center, radius)
	var plane_col := Color(0.72, 0.90, 1.0, 0.95)
	draw_line(plane_pt + Vector2(0.0, -5.5), plane_pt + Vector2(0.0, 5.5), plane_col, 2.2)
	draw_line(plane_pt + Vector2(-5.5, 0.5), plane_pt + Vector2(5.5, 0.5), plane_col, 2.0)
	draw_line(plane_pt + Vector2(-2.5, 4.5), plane_pt + Vector2(2.5, 4.5), plane_col, 1.6)

	# Campfire icon (warm amber triangle/flame)
	var camp_pt: Vector2 = _world_to_radar(_camp_xz, center, radius)
	var flame_pts := PackedVector2Array([
		camp_pt + Vector2(0.0, -5.5),
		camp_pt + Vector2(4.6, 4.0),
		camp_pt + Vector2(-4.6, 4.0),
	])
	draw_colored_polygon(flame_pts, Color(1.0, 0.64, 0.24, 0.96))
	draw_circle(camp_pt + Vector2(0.0, 1.5), 2.0, Color(1.0, 0.92, 0.58, 0.95))

	# Center player forward arrow
	var arrow_pts := PackedVector2Array([
		center + Vector2(0.0, -6.0),
		center + Vector2(4.5, 4.5),
		center + Vector2(0.0, 2.2),
		center + Vector2(-4.5, 4.5),
	])
	draw_colored_polygon(arrow_pts, Color(0.84, 0.98, 0.78, 0.98))
