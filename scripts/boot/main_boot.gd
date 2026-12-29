extends Node3D
## Phase 0 smoke-test boot scene.
## Verifies Godot 4.3 Mobile rendering, AssetRegistry manifest loading, and FPS/TPS toggle on Android.

var _camera: Camera3D
var _player_proxy: MeshInstance3D
var _info_label: Label
var _camera_btn: Button
var _orbit_time: float = 0.0
var _hud_timer: float = 0.0


func _ready() -> void:
	_setup_environment()
	_setup_world_placeholders()
	_setup_camera()
	_setup_hud()
	GameConfig.camera_mode_changed.connect(_on_camera_mode_changed)
	_apply_camera_mode(GameConfig.camera_mode)
	_refresh_hud()


func _process(delta: float) -> void:
	_orbit_time += delta
	_apply_camera_mode(GameConfig.camera_mode)

	_hud_timer += delta
	if _hud_timer >= 0.25:
		_hud_timer = 0.0
		_refresh_hud()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_camera"):
		GameConfig.toggle_camera_mode()


func _setup_environment() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.18, 0.29, 0.42)
	sky_mat.sky_horizon_color = Color(0.55, 0.62, 0.66)
	sky_mat.ground_bottom_color = Color(0.08, 0.11, 0.09)
	sky_mat.ground_horizon_color = Color(0.32, 0.36, 0.34)

	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.65
	env.fog_enabled = true
	env.fog_light_color = Color(0.42, 0.48, 0.5)
	env.fog_density = 0.008

	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42.0, -35.0, 0.0)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	add_child(sun)


func _setup_world_placeholders() -> void:
	# Placeholder terrain plane (128x128 m = 1 chunk)
	var ground_mesh := PlaneMesh.new()
	ground_mesh.size = Vector2(GameConfig.CHUNK_SIZE_M, GameConfig.CHUNK_SIZE_M)

	var ground_mat := StandardMaterial3D.new()
	ground_mat.albedo_color = Color(0.18, 0.26, 0.17)
	ground_mat.roughness = 0.95

	var ground := MeshInstance3D.new()
	ground.name = "GroundChunkPlaceholder"
	ground.mesh = ground_mesh
	ground.material_override = ground_mat
	add_child(ground)

	# Placeholder landmark for mint_poi_airliner (Commercial Passenger Airliner, ~19k tris)
	var airliner_mesh := BoxMesh.new()
	airliner_mesh.size = Vector3(4.5, 4.2, 28.0)

	var airliner_mat := StandardMaterial3D.new()
	airliner_mat.albedo_color = Color(0.76, 0.78, 0.8)
	airliner_mat.roughness = 0.65

	var airliner := MeshInstance3D.new()
	airliner.name = "AirlinerPlaceholder"
	airliner.mesh = airliner_mesh
	airliner.material_override = airliner_mat
	airliner.position = Vector3(0.0, 1.9, -22.0)
	airliner.rotation_degrees = Vector3(3.0, 28.0, -8.0)
	add_child(airliner)

	# Placeholder survivor capsule for TPS camera preview (quaternius_zombie_apocalypse_kit)
	var capsule_mesh := CapsuleMesh.new()
	capsule_mesh.radius = 0.35
	capsule_mesh.height = 1.8

	var capsule_mat := StandardMaterial3D.new()
	capsule_mat.albedo_color = Color(0.85, 0.42, 0.23)
	capsule_mat.roughness = 0.8

	_player_proxy = MeshInstance3D.new()
	_player_proxy.name = "PlayerPlaceholder"
	_player_proxy.mesh = capsule_mesh
	_player_proxy.material_override = capsule_mat
	_player_proxy.position = Vector3(0.0, 0.9, 0.0)
	add_child(_player_proxy)


func _setup_camera() -> void:
	_camera = Camera3D.new()
	_camera.fov = 72.0
	_camera.far = 350.0
	add_child(_camera)


func _apply_camera_mode(mode: int) -> void:
	if _camera == null or _player_proxy == null:
		return

	var sway := sin(_orbit_time * 0.45) * 0.35
	if mode == GameConfig.CameraMode.FPS:
		_player_proxy.visible = false
		_camera.position = Vector3(0.0, 1.65, 0.0)
		_camera.look_at(Vector3(sway * 8.0, 2.0, -22.0), Vector3.UP)
	else:
		_player_proxy.visible = true
		_camera.position = Vector3(1.6 + sway * 1.4, 2.6, 5.2)
		_camera.look_at(Vector3(0.0, 1.5, -14.0), Vector3.UP)


func _setup_hud() -> void:
	var canvas := CanvasLayer.new()
	add_child(canvas)

	var panel := PanelContainer.new()
	panel.position = Vector2(20, 20)
	panel.custom_minimum_size = Vector2(520, 0)
	canvas.add_child(panel)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.1, 0.09, 0.82)
	style.border_color = Color(0.45, 0.65, 0.4, 0.9)
	style.set_border_width_all(2)
	style.set_corner_radius_all(10)
	style.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", style)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "DEADZONE SURVIVAL — Faz 0 Temel Derleme"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.75, 0.92, 0.68))
	vbox.add_child(title)

	_info_label = Label.new()
	_info_label.add_theme_font_size_override("font_size", 15)
	_info_label.add_theme_color_override("font_color", Color(0.92, 0.95, 0.9))
	vbox.add_child(_info_label)

	var note := Label.new()
	note.text = "Placeholder: mint_poi_airliner (kutu) & quaternius_zombie_apocalypse_kit (kapsul)"
	note.add_theme_font_size_override("font_size", 12)
	note.add_theme_color_override("font_color", Color(0.72, 0.78, 0.72))
	vbox.add_child(note)

	_camera_btn = Button.new()
	_camera_btn.custom_minimum_size = Vector2(220, 48)
	_camera_btn.pressed.connect(func() -> void: GameConfig.toggle_camera_mode())
	canvas.add_child(_camera_btn)
	_camera_btn.anchor_left = 1.0
	_camera_btn.anchor_right = 1.0
	_camera_btn.anchor_top = 1.0
	_camera_btn.anchor_bottom = 1.0
	_camera_btn.offset_left = -244
	_camera_btn.offset_right = -24
	_camera_btn.offset_top = -72
	_camera_btn.offset_bottom = -24


func _on_camera_mode_changed(mode: int) -> void:
	_apply_camera_mode(mode)
	_refresh_hud()


func _refresh_hud() -> void:
	if _info_label == null or _camera_btn == null:
		return

	var adapter := RenderingServer.get_video_adapter_name()
	if adapter.is_empty():
		adapter = "N/A (headless/software)"

	var vp_size := get_viewport().get_visible_rect().size
	var fps := Engine.get_frames_per_second()
	var manifest_status := "OK" if AssetRegistry.manifest_loaded else ("HATA: " + AssetRegistry.last_error)

	_info_label.text = (
		"Surum: %s (code %d)\n"
		+ "Renderer / GPU: Mobile | %s\n"
		+ "FPS: %d | Cozunurluk: %dx%d\n"
		+ "Kamera Modu: %s (V veya buton)\n"
		+ "Manifest: %s | Toplam: %d | Placeholder: %d | CC BY 4.0: %d\n"
		+ "Dunya Plani: %dm x %dm (%dx%d chunk, 1K doku siniri)"
	) % [
		GameConfig.GAME_VERSION,
		GameConfig.VERSION_CODE,
		adapter,
		fps,
		int(vp_size.x),
		int(vp_size.y),
		GameConfig.get_camera_mode_label(),
		manifest_status,
		AssetRegistry.total_count,
		AssetRegistry.placeholder_count,
		AssetRegistry.cc_by_count,
		int(GameConfig.WORLD_SIZE_M),
		int(GameConfig.WORLD_SIZE_M),
		GameConfig.CHUNKS_PER_AXIS,
		GameConfig.CHUNKS_PER_AXIS,
	]

	_camera_btn.text = "Kamera: %s (Degistir)" % GameConfig.get_camera_mode_label()
