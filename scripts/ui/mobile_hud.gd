class_name MobileHUD
extends CanvasLayer
## Non-overlapping multi-touch HUD for 1560x720 and compact mobile screens.
## Separate Balta and Etkileşim buttons, 3-mode time-of-day toggle, and minimap radar.

signal lighting_mood_cycle_requested()

var _player: PlayerController
var _safe_root: Control
var _crosshair_dot: ColorRect
var _joystick: VirtualJoystick
var _minimap: MinimapWidget
var _stamina_bar: ProgressBar
var _stamina_label: Label
var _telemetry_label: Label
var _prompt_panel: PanelContainer
var _prompt_label: Label
var _toast_panel: PanelContainer
var _toast_label: Label

var _btn_sprint: Button
var _btn_crouch: Button
var _btn_jump: Button
var _btn_flashlight: Button
var _btn_axe: Button
var _btn_interact: Button
var _btn_camera: Button
var _btn_mood: Button
var _hud_buttons: Array[Control] = []

var _look_touch_index: int = -1
var _last_look_pos := Vector2.ZERO
var _stance_label: String = "Duruyor"
var _has_interact_target: bool = false
var _hud_timer: float = 0.0
var _toast_timer: float = 0.0

var _style_normal: StyleBoxFlat
var _style_active: StyleBoxFlat
var _style_dimmed: StyleBoxFlat
var _style_flash_on: StyleBoxFlat


func _ready() -> void:
	layer = 1
	_safe_root = Control.new()
	_safe_root.name = "SafeAreaRoot"
	_safe_root.anchor_left = 0.0
	_safe_root.anchor_top = 0.0
	_safe_root.anchor_right = 1.0
	_safe_root.anchor_bottom = 1.0
	_safe_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_safe_root)

	_init_styles()
	_build_telemetry_panel()
	_build_crosshair()
	_build_prompt_and_toast()
	_build_joystick()
	_build_action_buttons()
	_build_utility_buttons()
	_build_minimap()

	var vp: Viewport = get_viewport()
	if vp != null:
		vp.size_changed.connect(_apply_safe_area)
	_apply_safe_area()

	GameConfig.camera_mode_changed.connect(_on_camera_mode_changed)
	_on_camera_mode_changed(GameConfig.camera_mode)
	_refresh_telemetry()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		if OS.has_feature("android") or OS.has_feature("mobile"):
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		_apply_safe_area()


func _apply_safe_area() -> void:
	if _safe_root == null:
		return
	var safe: Rect2i = DisplayServer.get_display_safe_area()
	var win_sz: Vector2i = DisplayServer.window_get_size()
	var vp: Viewport = get_viewport()
	var vp_sz: Vector2 = vp.get_visible_rect().size if vp != null else Vector2.ZERO

	var left_pad := 0.0
	var top_pad := 0.0
	var right_pad := 0.0
	var bottom_pad := 0.0
	if win_sz.x > 0 and win_sz.y > 0 and safe.size.x > 0 and safe.size.y > 0 and vp_sz.x > 0.0 and vp_sz.y > 0.0:
		var sx: float = vp_sz.x / float(win_sz.x)
		var sy: float = vp_sz.y / float(win_sz.y)
		left_pad = clampf(float(safe.position.x) * sx, 0.0, 96.0)
		top_pad = clampf(float(safe.position.y) * sy, 0.0, 48.0)
		right_pad = clampf(float(win_sz.x - (safe.position.x + safe.size.x)) * sx, 0.0, 96.0)
		bottom_pad = clampf(float(win_sz.y - (safe.position.y + safe.size.y)) * sy, 0.0, 48.0)

	if OS.has_feature("android") or OS.has_feature("mobile"):
		left_pad = maxf(left_pad, 10.0)
		right_pad = maxf(right_pad, 14.0)

	_safe_root.offset_left = left_pad
	_safe_root.offset_top = top_pad
	_safe_root.offset_right = -right_pad
	_safe_root.offset_bottom = -bottom_pad


func bind_player(player: PlayerController, airliner_xz: Vector2, camp_xz: Vector2) -> void:
	_player = player
	_player.stamina_changed.connect(_on_stamina_changed)
	_player.flashlight_changed.connect(_on_flashlight_changed)
	_player.stance_changed.connect(_on_stance_changed)
	_player.interact_prompt_changed.connect(_on_interact_prompt_changed)
	_player.status_message.connect(show_toast)
	_joystick.joystick_changed.connect(_player.set_mobile_move)
	_minimap.bind_player(_player, airliner_xz, camp_xz)
	_on_flashlight_changed(_player.is_flashlight_on())
	_on_interact_prompt_changed("")
	_update_toggle_styles()


func set_mood_label(label_text: String, highlighted: bool) -> void:
	if _btn_mood != null:
		_btn_mood.text = label_text
		_btn_mood.add_theme_stylebox_override("normal", _style_active if highlighted else _style_normal)


func show_toast(msg: String) -> void:
	if _toast_label == null or _toast_panel == null:
		return
	_toast_label.text = msg
	_toast_panel.visible = true
	_toast_timer = 2.8


func _process(delta: float) -> void:
	_hud_timer += delta
	if _hud_timer >= 0.25:
		_hud_timer = 0.0
		_refresh_telemetry()

	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast_panel != null:
			_toast_panel.visible = false


func _input(event: InputEvent) -> void:
	if _player == null:
		return

	if event is InputEventScreenTouch:
		var ev: InputEventScreenTouch = event as InputEventScreenTouch
		if ev.pressed:
			if ev.index == _joystick.get_active_touch_index():
				return
			if _joystick.is_point_in_capture_zone(ev.position):
				return
			if _is_point_over_button(ev.position):
				return
			if _look_touch_index == -1:
				_look_touch_index = ev.index
				_last_look_pos = ev.position
		else:
			if ev.index == _look_touch_index:
				_look_touch_index = -1
	elif event is InputEventScreenDrag:
		var drag: InputEventScreenDrag = event as InputEventScreenDrag
		if drag.index == _look_touch_index:
			var delta_px: Vector2 = drag.position - _last_look_pos
			_last_look_pos = drag.position
			_player.add_mobile_look(delta_px)


func _is_point_over_button(screen_pos: Vector2) -> bool:
	for ctrl in _hud_buttons:
		if ctrl.visible and ctrl.get_global_rect().has_point(screen_pos):
			return true
	return false


func _init_styles() -> void:
	_style_normal = StyleBoxFlat.new()
	_style_normal.bg_color = Color(0.08, 0.12, 0.10, 0.78)
	_style_normal.border_color = Color(0.45, 0.62, 0.44, 0.85)
	_style_normal.set_border_width_all(2)
	_style_normal.set_corner_radius_all(10)

	_style_active = StyleBoxFlat.new()
	_style_active.bg_color = Color(0.20, 0.38, 0.22, 0.90)
	_style_active.border_color = Color(0.72, 0.94, 0.64, 0.96)
	_style_active.set_border_width_all(2)
	_style_active.set_corner_radius_all(10)

	_style_dimmed = StyleBoxFlat.new()
	_style_dimmed.bg_color = Color(0.06, 0.08, 0.08, 0.46)
	_style_dimmed.border_color = Color(0.32, 0.38, 0.34, 0.52)
	_style_dimmed.set_border_width_all(1)
	_style_dimmed.set_corner_radius_all(10)

	_style_flash_on = StyleBoxFlat.new()
	_style_flash_on.bg_color = Color(0.38, 0.32, 0.12, 0.90)
	_style_flash_on.border_color = Color(0.95, 0.82, 0.38, 0.96)
	_style_flash_on.set_border_width_all(2)
	_style_flash_on.set_corner_radius_all(10)


func _make_button(label_text: String, font_size: int = 14) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_color_override("font_color", Color(0.92, 0.96, 0.90))
	btn.add_theme_stylebox_override("normal", _style_normal)
	btn.add_theme_stylebox_override("hover", _style_normal)
	btn.add_theme_stylebox_override("pressed", _style_active)
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	_safe_root.add_child(btn)
	_hud_buttons.append(btn)
	return btn


func _build_telemetry_panel() -> void:
	var panel := PanelContainer.new()
	panel.position = Vector2(18, 16)
	panel.custom_minimum_size = Vector2(352, 0)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_safe_root.add_child(panel)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.09, 0.08, 0.72)
	style.border_color = Color(0.42, 0.60, 0.40, 0.78)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(10)
	panel.add_theme_stylebox_override("panel", style)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "DEADZONE  v%s" % GameConfig.GAME_VERSION
	title.add_theme_font_size_override("font_size", 14)
	title.add_theme_color_override("font_color", Color(0.76, 0.92, 0.68))
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(title)

	var stam_row := HBoxContainer.new()
	stam_row.add_theme_constant_override("separation", 8)
	stam_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(stam_row)

	_stamina_bar = ProgressBar.new()
	_stamina_bar.min_value = 0.0
	_stamina_bar.max_value = 100.0
	_stamina_bar.value = 100.0
	_stamina_bar.show_percentage = false
	_stamina_bar.custom_minimum_size = Vector2(200, 16)
	_stamina_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stam_row.add_child(_stamina_bar)

	_stamina_label = Label.new()
	_stamina_label.text = "Stamina 100%"
	_stamina_label.add_theme_font_size_override("font_size", 12)
	_stamina_label.add_theme_color_override("font_color", Color(0.88, 0.94, 0.86))
	_stamina_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stam_row.add_child(_stamina_label)

	_telemetry_label = Label.new()
	_telemetry_label.add_theme_font_size_override("font_size", 12)
	_telemetry_label.add_theme_color_override("font_color", Color(0.84, 0.90, 0.82))
	_telemetry_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_telemetry_label)


func _build_crosshair() -> void:
	_crosshair_dot = ColorRect.new()
	_crosshair_dot.color = Color(0.92, 0.98, 0.88, 0.82)
	_crosshair_dot.size = Vector2(6, 6)
	_crosshair_dot.anchor_left = 0.5
	_crosshair_dot.anchor_right = 0.5
	_crosshair_dot.anchor_top = 0.5
	_crosshair_dot.anchor_bottom = 0.5
	_crosshair_dot.offset_left = -3
	_crosshair_dot.offset_right = 3
	_crosshair_dot.offset_top = -3
	_crosshair_dot.offset_bottom = 3
	_crosshair_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_crosshair_dot)


func _build_prompt_and_toast() -> void:
	_prompt_panel = PanelContainer.new()
	_prompt_panel.visible = false
	_prompt_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_panel.anchor_left = 0.34
	_prompt_panel.anchor_right = 0.66
	_prompt_panel.anchor_top = 1.0
	_prompt_panel.anchor_bottom = 1.0
	_prompt_panel.offset_top = -142
	_prompt_panel.offset_bottom = -102
	_safe_root.add_child(_prompt_panel)

	var pstyle := StyleBoxFlat.new()
	pstyle.bg_color = Color(0.08, 0.14, 0.10, 0.86)
	pstyle.border_color = Color(0.75, 0.90, 0.56, 0.92)
	pstyle.set_border_width_all(1)
	pstyle.set_corner_radius_all(8)
	pstyle.set_content_margin_all(6)
	_prompt_panel.add_theme_stylebox_override("panel", pstyle)

	_prompt_label = Label.new()
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_prompt_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_prompt_label.add_theme_font_size_override("font_size", 14)
	_prompt_label.add_theme_color_override("font_color", Color(0.95, 0.98, 0.90))
	_prompt_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt_panel.add_child(_prompt_label)

	_toast_panel = PanelContainer.new()
	_toast_panel.visible = false
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.anchor_left = 0.32
	_toast_panel.anchor_right = 0.68
	_toast_panel.anchor_top = 0.0
	_toast_panel.anchor_bottom = 0.0
	_toast_panel.offset_top = 16
	_toast_panel.offset_bottom = 54
	_safe_root.add_child(_toast_panel)

	var tstyle := StyleBoxFlat.new()
	tstyle.bg_color = Color(0.09, 0.12, 0.10, 0.86)
	tstyle.border_color = Color(0.88, 0.72, 0.36, 0.92)
	tstyle.set_border_width_all(1)
	tstyle.set_corner_radius_all(8)
	tstyle.set_content_margin_all(6)
	_toast_panel.add_theme_stylebox_override("panel", tstyle)

	_toast_label = Label.new()
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast_label.add_theme_font_size_override("font_size", 13)
	_toast_label.add_theme_color_override("font_color", Color(0.98, 0.94, 0.82))
	_toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.add_child(_toast_label)


func _build_joystick() -> void:
	_joystick = VirtualJoystick.new()
	_joystick.name = "VirtualJoystick"
	_joystick.anchor_left = 0.0
	_joystick.anchor_right = 0.0
	_joystick.anchor_top = 1.0
	_joystick.anchor_bottom = 1.0
	_joystick.offset_left = 30
	_joystick.offset_right = 182
	_joystick.offset_top = -178
	_joystick.offset_bottom = -26
	_safe_root.add_child(_joystick)


func _build_action_buttons() -> void:
	# Bottom row: Koş | Eğil | Zıpla
	_btn_jump = _make_button("Zıpla", 14)
	_btn_jump.anchor_left = 1.0
	_btn_jump.anchor_right = 1.0
	_btn_jump.anchor_top = 1.0
	_btn_jump.anchor_bottom = 1.0
	_btn_jump.offset_left = -96
	_btn_jump.offset_right = -20
	_btn_jump.offset_top = -84
	_btn_jump.offset_bottom = -22
	_btn_jump.pressed.connect(func() -> void:
		if _player != null:
			_player.request_jump()
	)

	_btn_crouch = _make_button("Eğil", 14)
	_btn_crouch.anchor_left = 1.0
	_btn_crouch.anchor_right = 1.0
	_btn_crouch.anchor_top = 1.0
	_btn_crouch.anchor_bottom = 1.0
	_btn_crouch.offset_left = -184
	_btn_crouch.offset_right = -108
	_btn_crouch.offset_top = -84
	_btn_crouch.offset_bottom = -22
	_btn_crouch.pressed.connect(func() -> void:
		if _player != null:
			_player.toggle_crouch()
			_update_toggle_styles()
	)

	_btn_sprint = _make_button("Koş", 14)
	_btn_sprint.anchor_left = 1.0
	_btn_sprint.anchor_right = 1.0
	_btn_sprint.anchor_top = 1.0
	_btn_sprint.anchor_bottom = 1.0
	_btn_sprint.offset_left = -272
	_btn_sprint.offset_right = -196
	_btn_sprint.offset_top = -84
	_btn_sprint.offset_bottom = -22
	_btn_sprint.pressed.connect(func() -> void:
		if _player != null:
			_player.set_sprint_toggled(not _player.is_sprint_toggled())
			_update_toggle_styles()
	)

	# Mid row: Fener | Balta (Balta always swings!)
	_btn_axe = _make_button("Balta", 14)
	_btn_axe.anchor_left = 1.0
	_btn_axe.anchor_right = 1.0
	_btn_axe.anchor_top = 1.0
	_btn_axe.anchor_bottom = 1.0
	_btn_axe.offset_left = -104
	_btn_axe.offset_right = -20
	_btn_axe.offset_top = -154
	_btn_axe.offset_bottom = -96
	_btn_axe.pressed.connect(func() -> void:
		if _player != null:
			_player.trigger_axe_swing()
	)

	_btn_flashlight = _make_button("Fener", 13)
	_btn_flashlight.anchor_left = 1.0
	_btn_flashlight.anchor_right = 1.0
	_btn_flashlight.anchor_top = 1.0
	_btn_flashlight.anchor_bottom = 1.0
	_btn_flashlight.offset_left = -198
	_btn_flashlight.offset_right = -114
	_btn_flashlight.offset_top = -154
	_btn_flashlight.offset_bottom = -96
	_btn_flashlight.pressed.connect(func() -> void:
		if _player != null:
			_player.toggle_flashlight()
	)

	# Dedicated Etkileşim button above Balta (never overrides Balta!)
	_btn_interact = _make_button("Etkileşim", 13)
	_btn_interact.anchor_left = 1.0
	_btn_interact.anchor_right = 1.0
	_btn_interact.anchor_top = 1.0
	_btn_interact.anchor_bottom = 1.0
	_btn_interact.offset_left = -132
	_btn_interact.offset_right = -20
	_btn_interact.offset_top = -220
	_btn_interact.offset_bottom = -166
	_btn_interact.pressed.connect(func() -> void:
		if _player != null:
			_player.trigger_interact()
	)


func _build_utility_buttons() -> void:
	_btn_camera = _make_button("Kamera: FPS", 13)
	_btn_camera.anchor_left = 1.0
	_btn_camera.anchor_right = 1.0
	_btn_camera.anchor_top = 0.0
	_btn_camera.anchor_bottom = 0.0
	_btn_camera.offset_left = -130
	_btn_camera.offset_right = -18
	_btn_camera.offset_top = 16
	_btn_camera.offset_bottom = 62
	_btn_camera.pressed.connect(func() -> void: GameConfig.toggle_camera_mode())

	_btn_mood = _make_button("Gündüz", 13)
	_btn_mood.anchor_left = 1.0
	_btn_mood.anchor_right = 1.0
	_btn_mood.anchor_top = 0.0
	_btn_mood.anchor_bottom = 0.0
	_btn_mood.offset_left = -268
	_btn_mood.offset_right = -140
	_btn_mood.offset_top = 16
	_btn_mood.offset_bottom = 62
	_btn_mood.pressed.connect(func() -> void: lighting_mood_cycle_requested.emit())


func _build_minimap() -> void:
	_minimap = MinimapWidget.new()
	_minimap.name = "MinimapWidget"
	_minimap.anchor_left = 1.0
	_minimap.anchor_right = 1.0
	_minimap.anchor_top = 0.0
	_minimap.anchor_bottom = 0.0
	_minimap.offset_left = -134
	_minimap.offset_right = -18
	_minimap.offset_top = 74
	_minimap.offset_bottom = 190
	_safe_root.add_child(_minimap)


func _on_stamina_changed(current: float, max_val: float, exhausted: bool) -> void:
	var pct: float = (current / maxf(1.0, max_val)) * 100.0
	_stamina_bar.value = pct
	_stamina_label.text = "Yorgun!" if exhausted else ("Stamina %d%%" % int(round(pct)))

	var fill := StyleBoxFlat.new()
	fill.set_corner_radius_all(4)
	if exhausted or pct < 25.0:
		fill.bg_color = Color(0.86, 0.28, 0.24)
	elif pct < 55.0:
		fill.bg_color = Color(0.88, 0.68, 0.24)
	else:
		fill.bg_color = Color(0.36, 0.78, 0.42)
	_stamina_bar.add_theme_stylebox_override("fill", fill)
	_update_toggle_styles()


func _on_flashlight_changed(enabled: bool) -> void:
	if _btn_flashlight != null:
		_btn_flashlight.add_theme_stylebox_override("normal", _style_flash_on if enabled else _style_normal)
		_btn_flashlight.text = "Fener: ON" if enabled else "Fener"


func _on_stance_changed(stance_label: String) -> void:
	_stance_label = stance_label
	_update_toggle_styles()


func _on_interact_prompt_changed(prompt_text: String) -> void:
	_has_interact_target = not prompt_text.is_empty()
	if _prompt_panel != null and _prompt_label != null:
		if _has_interact_target:
			_prompt_label.text = prompt_text
			_prompt_panel.visible = true
		else:
			_prompt_panel.visible = false

	if _btn_interact != null:
		_btn_interact.disabled = not _has_interact_target
		_btn_interact.add_theme_stylebox_override("normal", _style_active if _has_interact_target else _style_dimmed)
		_btn_interact.add_theme_color_override(
			"font_color",
			Color(0.95, 1.0, 0.92) if _has_interact_target else Color(0.58, 0.64, 0.60)
		)


func _on_camera_mode_changed(mode: int) -> void:
	if _btn_camera != null:
		_btn_camera.text = "Kamera: %s" % GameConfig.get_camera_mode_label()
	if _crosshair_dot != null:
		_crosshair_dot.visible = (mode == GameConfig.CameraMode.FPS)


func _update_toggle_styles() -> void:
	if _player == null:
		return
	if _btn_sprint != null:
		_btn_sprint.add_theme_stylebox_override("normal", _style_active if _player.is_sprint_toggled() else _style_normal)
	if _btn_crouch != null:
		_btn_crouch.add_theme_stylebox_override("normal", _style_active if _player.is_crouching() else _style_normal)


func _refresh_telemetry() -> void:
	if _telemetry_label == null:
		return
	var fps: int = Engine.get_frames_per_second()
	var adapter: String = RenderingServer.get_video_adapter_name()
	if adapter.length() > 16:
		adapter = adapter.substr(0, 16)
	elif adapter.is_empty():
		adapter = "Mobile"
	var draw_calls: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var prims: float = float(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)) / 1000.0
	var vp: Viewport = get_viewport()
	var scale_pct: int = int(round(vp.scaling_3d_scale * 100.0)) if vp != null else 100
	var manifest_txt: String = "%d/%d pkt (%d dosya, %d ph)" % [
		AssetRegistry.ready_count,
		AssetRegistry.total_count,
		AssetRegistry.integrated_file_count,
		AssetRegistry.placeholder_count,
	]
	if not AssetRegistry.manifest_loaded:
		manifest_txt = "Manifest HATA"
	_telemetry_label.text = "FPS: %d | %s | %s\nDC: %d | Tris: %.1fk | 3D: %d%% | %s\nAssets: %s" % [
		fps,
		adapter,
		_stance_label,
		draw_calls,
		prims,
		scale_pct,
		GameConfig.get_camera_mode_label(),
		manifest_txt,
	]
