class_name CameraRig
extends Node3D
## Dual FPS (Layer 2 zero-clipping SubViewport viewmodel) / TPS (SpringArm3D) camera rig.

const STANDING_EYE_HEIGHT := 1.55
const CROUCH_EYE_HEIGHT := 1.00
const MIN_PITCH_RAD := deg_to_rad(-78.0)
const MAX_PITCH_RAD := deg_to_rad(78.0)
const VIEWMODEL_LAYER := 2
const WORLD_LAYER := 1

const AXE_GLB_PATH := "res://assets/models/weapons_loot/mint_rustic_axe.glb"
const FLASHLIGHT_GLB_PATH := "res://assets/models/weapons_loot/mint_flashlight.glb"

var _head_pivot: Node3D
var _main_camera: Camera3D
var _spring_arm: SpringArm3D
var _tps_anchor: Node3D
var _flashlight: SpotLight3D
var _interact_ray: RayCast3D

var _vm_layer: CanvasLayer
var _vm_container: SubViewportContainer
var _vm_viewport: SubViewport
var _vm_camera: Camera3D
var _vm_root: Node3D
var _axe_pivot: Node3D
var _flashlight_pivot: Node3D
var _lens_glow: MeshInstance3D
var _lens_mat: StandardMaterial3D

var _current_mode: int = GameConfig.CameraMode.FPS
var _pitch_rad: float = 0.0
var _bob_phase: float = 0.0
var _swing_timer: float = 0.0
var _swing_duration: float = 0.36
var _flashlight_on: bool = false

var _axe_rest_pos := Vector3(0.32, -0.32, -0.52)
var _axe_rest_rot := Vector3(deg_to_rad(-12.0), deg_to_rad(-20.0), deg_to_rad(8.0))
var _flash_rest_pos := Vector3(-0.30, -0.26, -0.47)
var _flash_rest_rot := Vector3(deg_to_rad(-4.0), deg_to_rad(14.0), deg_to_rad(-4.0))


func _ready() -> void:
	_build_rig()
	_build_viewmodel_layer()
	set_camera_mode(GameConfig.camera_mode)
	set_flashlight(false)


func _process(_delta: float) -> void:
	if _vm_camera != null and _main_camera != null and _current_mode == GameConfig.CameraMode.FPS:
		_vm_camera.global_transform = _main_camera.global_transform
	if _vm_root != null and _main_camera != null:
		_vm_root.global_transform = _main_camera.global_transform


func _build_rig() -> void:
	_head_pivot = Node3D.new()
	_head_pivot.name = "HeadPivot"
	_head_pivot.position = Vector3(0.0, STANDING_EYE_HEIGHT, 0.0)
	add_child(_head_pivot)

	_main_camera = Camera3D.new()
	_main_camera.name = "MainCamera"
	_main_camera.fov = 72.0
	_main_camera.near = 0.08
	_main_camera.far = 260.0
	_main_camera.cull_mask = WORLD_LAYER
	_main_camera.current = true
	_head_pivot.add_child(_main_camera)

	_spring_arm = SpringArm3D.new()
	_spring_arm.name = "SpringArm"
	_spring_arm.position = Vector3(0.52, 0.24, 0.0)
	_spring_arm.spring_length = 3.25
	_spring_arm.margin = 0.28
	_spring_arm.collision_mask = 1 | 32  # layer 1 world + layer 6 building
	_head_pivot.add_child(_spring_arm)

	_tps_anchor = Node3D.new()
	_tps_anchor.name = "TpsCameraAnchor"
	_tps_anchor.position = Vector3(0.0, 0.0, 3.25)
	_spring_arm.add_child(_tps_anchor)

	_flashlight = SpotLight3D.new()
	_flashlight.name = "FlashlightSpot"
	_flashlight.position = Vector3(-0.18, -0.10, -0.12)
	_flashlight.light_color = Color(1.0, 0.96, 0.88)
	_flashlight.light_energy = 5.2
	_flashlight.spot_range = 46.0
	_flashlight.spot_angle = 36.0
	_flashlight.spot_attenuation = 1.1
	_flashlight.shadow_enabled = false
	_flashlight.visible = false
	_head_pivot.add_child(_flashlight)

	_interact_ray = RayCast3D.new()
	_interact_ray.name = "InteractRay"
	_interact_ray.target_position = Vector3(0.0, 0.0, -3.8)
	_interact_ray.collision_mask = 1 | 4  # layer 1 world + layer 3 interactable
	_interact_ray.collide_with_areas = true
	_interact_ray.collide_with_bodies = true
	_head_pivot.add_child(_interact_ray)


func _build_viewmodel_layer() -> void:
	# Dedicated transparent overlay CanvasLayer (layer 0 = behind HUD layer 1)
	_vm_layer = CanvasLayer.new()
	_vm_layer.name = "ViewmodelCanvas"
	_vm_layer.layer = 0
	add_child(_vm_layer)

	_vm_container = SubViewportContainer.new()
	_vm_container.name = "ViewmodelContainer"
	_vm_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vm_container.stretch = true
	_vm_container.anchor_left = 0.0
	_vm_container.anchor_top = 0.0
	_vm_container.anchor_right = 1.0
	_vm_container.anchor_bottom = 1.0
	_vm_layer.add_child(_vm_container)

	_vm_viewport = SubViewport.new()
	_vm_viewport.name = "ViewmodelViewport"
	_vm_viewport.transparent_bg = true
	_vm_viewport.own_world_3d = false
	_vm_viewport.msaa_3d = Viewport.MSAA_DISABLED
	_vm_viewport.positional_shadow_atlas_size = 0
	_vm_container.add_child(_vm_viewport)

	# Separate Environment with BG_CLEAR_COLOR so transparent_bg preserves alpha=0
	var vm_env := Environment.new()
	vm_env.background_mode = Environment.BG_CLEAR_COLOR
	vm_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	vm_env.ambient_light_color = Color(0.70, 0.74, 0.78)
	vm_env.ambient_light_energy = 0.90

	_vm_camera = Camera3D.new()
	_vm_camera.name = "ViewmodelCamera"
	_vm_camera.cull_mask = VIEWMODEL_LAYER
	_vm_camera.fov = 62.0
	_vm_camera.near = 0.03
	_vm_camera.far = 6.0
	_vm_camera.environment = vm_env
	_vm_viewport.add_child(_vm_camera)

	# Root node holding actual Layer 2 viewmodel meshes, synced to MainCamera transform
	_vm_root = Node3D.new()
	_vm_root.name = "ViewmodelRoot"
	add_child(_vm_root)

	# Right-hand Rustic Wood Axe (mint_rustic_axe.glb: height=1.9 along Y, blade extends +Z -> rotate Y 180)
	_axe_pivot = Node3D.new()
	_axe_pivot.name = "AxePivot"
	_axe_pivot.position = _axe_rest_pos
	_axe_pivot.rotation = _axe_rest_rot
	_vm_root.add_child(_axe_pivot)

	var axe_scene: Node3D = GlbMeshUtils.load_scene(AXE_GLB_PATH)
	if axe_scene != null:
		GlbMeshUtils.normalize_height(axe_scene, 0.62, false)
		axe_scene.rotation_degrees = Vector3(0.0, 180.0, 0.0)
		axe_scene.position = Vector3(0.0, -0.22, 0.0)
		GlbMeshUtils.set_render_layers_recursive(
			axe_scene,
			VIEWMODEL_LAYER,
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		)
		_axe_pivot.add_child(axe_scene)

	# Left-hand 6V Lantern Torch (mint_flashlight.glb: length=0.224 along Z, lens at +Z -> rotate Y 180)
	_flashlight_pivot = Node3D.new()
	_flashlight_pivot.name = "FlashlightPivot"
	_flashlight_pivot.position = _flash_rest_pos
	_flashlight_pivot.rotation = _flash_rest_rot
	_vm_root.add_child(_flashlight_pivot)

	var flash_scene: Node3D = GlbMeshUtils.load_scene(FLASHLIGHT_GLB_PATH)
	if flash_scene != null:
		GlbMeshUtils.normalize_max_extent(flash_scene, 0.25, false)
		flash_scene.rotation_degrees = Vector3(0.0, 180.0, 0.0)
		GlbMeshUtils.set_render_layers_recursive(
			flash_scene,
			VIEWMODEL_LAYER,
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		)
		_flashlight_pivot.add_child(flash_scene)

	# Subtle glowing lens indicator synced with flashlight ON/OFF
	var lens_mesh := SphereMesh.new()
	lens_mesh.radius = 0.036
	lens_mesh.height = 0.036
	_lens_mat = StandardMaterial3D.new()
	_lens_mat.albedo_color = Color(0.25, 0.28, 0.3)
	_lens_mat.roughness = 0.2
	_lens_mat.emission_enabled = false
	_lens_mat.emission = Color(1.0, 0.94, 0.72)
	_lens_mat.emission_energy_multiplier = 2.6

	_lens_glow = MeshInstance3D.new()
	_lens_glow.mesh = lens_mesh
	_lens_glow.material_override = _lens_mat
	_lens_glow.position = Vector3(0.0, 0.004, -0.145)
	_lens_glow.layers = VIEWMODEL_LAYER
	_lens_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flashlight_pivot.add_child(_lens_glow)


func apply_look(yaw_delta: float, pitch_delta: float) -> void:
	var owner_body: Node3D = get_parent() as Node3D
	if owner_body != null:
		owner_body.rotate_y(yaw_delta)
	_pitch_rad = clampf(_pitch_rad + pitch_delta, MIN_PITCH_RAD, MAX_PITCH_RAD)
	if _head_pivot != null:
		_head_pivot.rotation.x = _pitch_rad


func set_camera_mode(mode: int) -> void:
	_current_mode = mode
	if _main_camera == null:
		return

	if mode == GameConfig.CameraMode.FPS:
		if _main_camera.get_parent() != _head_pivot:
			_main_camera.reparent(_head_pivot, false)
		_main_camera.position = Vector3.ZERO
		_main_camera.rotation = Vector3.ZERO
		_main_camera.fov = 72.0
		if _vm_container != null:
			_vm_container.visible = true
		if _vm_root != null:
			_vm_root.visible = true
	else:
		if _main_camera.get_parent() != _tps_anchor:
			_main_camera.reparent(_tps_anchor, false)
		_main_camera.position = Vector3.ZERO
		_main_camera.rotation = Vector3.ZERO
		_main_camera.fov = 68.0
		if _vm_container != null:
			_vm_container.visible = false
		if _vm_root != null:
			_vm_root.visible = false


func set_flashlight(enabled: bool) -> void:
	_flashlight_on = enabled
	if _flashlight != null:
		_flashlight.visible = enabled
	if _lens_mat != null:
		_lens_mat.emission_enabled = enabled
		_lens_mat.albedo_color = Color(1.0, 0.96, 0.8) if enabled else Color(0.25, 0.28, 0.3)


func trigger_axe_swing() -> void:
	if _swing_timer <= 0.0:
		_swing_timer = _swing_duration


func update_procedural_motion(
	delta: float,
	speed_ratio: float,
	on_floor: bool,
	is_crouching: bool
) -> void:
	if _head_pivot != null:
		var target_y: float = CROUCH_EYE_HEIGHT if is_crouching else STANDING_EYE_HEIGHT
		_head_pivot.position.y = lerpf(_head_pivot.position.y, target_y, clampf(delta * 10.0, 0.0, 1.0))

	if _current_mode != GameConfig.CameraMode.FPS:
		return

	var bob_rate: float = lerpf(1.4, 9.8, clampf(speed_ratio, 0.0, 1.2))
	if on_floor:
		_bob_phase += delta * bob_rate
	var amp: float = lerpf(0.004, 0.022, clampf(speed_ratio, 0.0, 1.0)) if on_floor else 0.004
	var bob_x: float = cos(_bob_phase * 0.5) * amp
	var bob_y: float = sin(_bob_phase) * amp

	var swing_rot := Vector3.ZERO
	var swing_off := Vector3.ZERO
	if _swing_timer > 0.0:
		_swing_timer = maxf(0.0, _swing_timer - delta)
		var t: float = 1.0 - (_swing_timer / _swing_duration)
		var arc: float = sin(t * PI)
		swing_rot = Vector3(deg_to_rad(-52.0) * arc, deg_to_rad(28.0) * arc, deg_to_rad(18.0) * arc)
		swing_off = Vector3(-0.08 * arc, 0.06 * arc, -0.14 * arc)

	if _axe_pivot != null:
		_axe_pivot.position = _axe_rest_pos + Vector3(bob_x, bob_y, 0.0) + swing_off
		_axe_pivot.rotation = _axe_rest_rot + swing_rot

	if _flashlight_pivot != null:
		_flashlight_pivot.position = _flash_rest_pos + Vector3(-bob_x * 0.7, bob_y * 0.7, 0.0)


func get_interact_target() -> Node:
	if _interact_ray == null:
		return null
	_interact_ray.force_raycast_update()
	if not _interact_ray.is_colliding():
		return null
	var hit: Object = _interact_ray.get_collider()
	if hit is Node:
		var node: Node = hit as Node
		var cur: Node = node
		while cur != null:
			if cur.has_method("interact"):
				return cur
			cur = cur.get_parent()
	return null


func get_forward_horizontal() -> Vector3:
	return -global_transform.basis.z.normalized()


func is_flashlight_on() -> bool:
	return _flashlight_on
