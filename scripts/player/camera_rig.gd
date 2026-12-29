class_name CameraRig
extends Node3D
## Dual FPS (Layer 2 zero-clipping SubViewport viewmodel with gloved hands,
## Quaternius Axe & matte Torch) / TPS (clamped SpringArm3D) camera rig.

const STANDING_EYE_HEIGHT := 1.58
const CROUCH_EYE_HEIGHT := 1.02

const FPS_MIN_PITCH_RAD := deg_to_rad(-78.0)
const FPS_MAX_PITCH_RAD := deg_to_rad(78.0)
const TPS_MIN_PITCH_RAD := deg_to_rad(-35.0)
const TPS_MAX_PITCH_RAD := deg_to_rad(58.0)

const VIEWMODEL_LAYER := 2
const WORLD_LAYER := 1

const AXE_GLB_PATH := "res://assets/models/weapons_loot/quaternius_survival/Axe.glb"
const TORCH_GLB_PATH := "res://assets/models/weapons_loot/quaternius_survival/Torch.glb"

var _head_pivot: Node3D
var _main_camera: Camera3D
var _spring_arm: SpringArm3D
var _tps_anchor: Node3D
var _flashlight: SpotLight3D
var _flashlight_spill: OmniLight3D
var _interact_ray: RayCast3D

var _vm_layer: CanvasLayer
var _vm_container: SubViewportContainer
var _vm_viewport: SubViewport
var _vm_camera: Camera3D
var _vm_env: Environment
var _vm_root: Node3D
var _axe_pivot: Node3D
var _flashlight_pivot: Node3D
var _torch_lens_mat: StandardMaterial3D

var _current_mode: int = GameConfig.CameraMode.FPS
var _pitch_rad: float = 0.0
var _bob_phase: float = 0.0
var _swing_timer: float = 0.0
var _swing_duration: float = 0.38
var _flashlight_on: bool = false

# Pulled slightly back and down so tools sit cleanly in the lower corners
var _axe_rest_pos := Vector3(0.35, -0.35, -0.62)
var _axe_rest_rot := Vector3(deg_to_rad(-10.0), deg_to_rad(-12.0), deg_to_rad(8.0))
var _flash_rest_pos := Vector3(-0.34, -0.33, -0.58)
var _flash_rest_rot := Vector3(deg_to_rad(-4.0), deg_to_rad(10.0), deg_to_rad(-3.0))


func _ready() -> void:
	_build_rig()
	_build_viewmodel_layer()
	set_camera_mode(GameConfig.camera_mode)
	set_flashlight(false)
	set_night_mode(false)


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
	_main_camera.far = 280.0
	_main_camera.cull_mask = WORLD_LAYER
	_main_camera.current = true
	_head_pivot.add_child(_main_camera)

	_spring_arm = SpringArm3D.new()
	_spring_arm.name = "SpringArm"
	_spring_arm.position = Vector3(0.46, 0.30, 0.0)
	_spring_arm.spring_length = 3.15
	_spring_arm.margin = 0.30
	_spring_arm.collision_mask = 1 | 32  # world + building
	var owner_body: CollisionObject3D = get_parent() as CollisionObject3D
	if owner_body != null:
		_spring_arm.add_excluded_object(owner_body.get_rid())
	_head_pivot.add_child(_spring_arm)

	_tps_anchor = Node3D.new()
	_tps_anchor.name = "TpsCameraAnchor"
	_tps_anchor.position = Vector3(0.0, 0.0, 3.15)
	_spring_arm.add_child(_tps_anchor)

	# Soft feathered flashlight cone (no harsh circle cutoff)
	_flashlight = SpotLight3D.new()
	_flashlight.name = "FlashlightSpot"
	_flashlight.position = Vector3(-0.20, -0.14, -0.18)
	_flashlight.light_color = Color(1.0, 0.94, 0.82)
	_flashlight.light_energy = 3.8
	_flashlight.spot_range = 46.0
	_flashlight.spot_angle = 44.0
	_flashlight.spot_angle_attenuation = 2.4
	_flashlight.spot_attenuation = 1.35
	_flashlight.shadow_enabled = false
	_flashlight.visible = false
	_head_pivot.add_child(_flashlight)

	# Gentle close-range bounce spill so nearby grass/logs look natural
	_flashlight_spill = OmniLight3D.new()
	_flashlight_spill.name = "FlashlightSpill"
	_flashlight_spill.position = Vector3(-0.18, -0.14, -0.55)
	_flashlight_spill.light_color = Color(1.0, 0.92, 0.78)
	_flashlight_spill.light_energy = 0.38
	_flashlight_spill.omni_range = 4.2
	_flashlight_spill.omni_attenuation = 1.8
	_flashlight_spill.shadow_enabled = false
	_flashlight_spill.visible = false
	_head_pivot.add_child(_flashlight_spill)

	_interact_ray = RayCast3D.new()
	_interact_ray.name = "InteractRay"
	_interact_ray.target_position = Vector3(0.0, 0.0, -4.0)
	_interact_ray.collision_mask = 1 | 4  # world + interactable
	_interact_ray.collide_with_areas = true
	_interact_ray.collide_with_bodies = true
	_head_pivot.add_child(_interact_ray)


func _build_viewmodel_layer() -> void:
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

	_vm_env = Environment.new()
	_vm_env.background_mode = Environment.BG_CLEAR_COLOR
	_vm_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_vm_env.ambient_light_color = Color(0.68, 0.73, 0.78)
	_vm_env.ambient_light_energy = 0.72

	_vm_camera = Camera3D.new()
	_vm_camera.name = "ViewmodelCamera"
	_vm_camera.cull_mask = VIEWMODEL_LAYER
	_vm_camera.fov = 60.0
	_vm_camera.near = 0.03
	_vm_camera.far = 6.0
	_vm_camera.environment = _vm_env
	_vm_viewport.add_child(_vm_camera)

	_vm_root = Node3D.new()
	_vm_root.name = "ViewmodelRoot"
	add_child(_vm_root)

	_build_axe_viewmodel()
	_build_flashlight_viewmodel()


func _build_axe_viewmodel() -> void:
	# Quaternius Axe.glb: handle along Y (-0.8..+1.7), sharp LightGrey blade along -X (-0.87..-0.66).
	# Rotating Y by -48 deg aims the sharp metal blade forward-left (-X, -Z) so the full profile reads clearly!
	_axe_pivot = Node3D.new()
	_axe_pivot.name = "AxePivot"
	_axe_pivot.position = _axe_rest_pos
	_axe_pivot.rotation = _axe_rest_rot
	_vm_root.add_child(_axe_pivot)

	var axe_scene: Node3D = GlbMeshUtils.load_scene(AXE_GLB_PATH)
	if axe_scene != null:
		GlbMeshUtils.normalize_height(axe_scene, 0.60, false)
		axe_scene.position = Vector3(0.0, -0.02, 0.0)
		axe_scene.rotation_degrees = Vector3(-6.0, -48.0, 5.0)
		_style_axe_materials(axe_scene)
		GlbMeshUtils.set_render_layers_recursive(
			axe_scene,
			VIEWMODEL_LAYER,
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		)
		_axe_pivot.add_child(axe_scene)

	# Stylized dark-gloved right hand + matte olive jacket sleeve (no bare tan cylinders!)
	_attach_gloved_hand_and_sleeve(
		_axe_pivot,
		Vector3(0.0, -0.04, 0.01),
		Vector3(0.11, -0.18, 0.28),
		Vector3(deg_to_rad(32.0), deg_to_rad(-18.0), deg_to_rad(6.0))
	)


func _build_flashlight_viewmodel() -> void:
	# Quaternius Torch.glb: body stands upright along +Y, LightBlue lens at +Y (+1.05), DarkYellow switch at +Z.
	# Basis X(-90) * Y(180) points the lens straight along -Z and keeps the switch cleanly on top (+Y).
	_flashlight_pivot = Node3D.new()
	_flashlight_pivot.name = "FlashlightPivot"
	_flashlight_pivot.position = _flash_rest_pos
	_flashlight_pivot.rotation = _flash_rest_rot
	_vm_root.add_child(_flashlight_pivot)

	var flash_scene: Node3D = GlbMeshUtils.load_scene(TORCH_GLB_PATH)
	if flash_scene != null:
		GlbMeshUtils.normalize_max_extent(flash_scene, 0.25, false)
		var rot_basis: Basis = Basis.from_euler(Vector3(deg_to_rad(-90.0), 0.0, 0.0)) * Basis.from_euler(Vector3(0.0, PI, 0.0))
		flash_scene.transform = Transform3D(rot_basis, Vector3(0.0, 0.0, 0.0)).scaled_local(flash_scene.scale)
		_style_torch_materials(flash_scene)
		GlbMeshUtils.set_render_layers_recursive(
			flash_scene,
			VIEWMODEL_LAYER,
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		)
		_flashlight_pivot.add_child(flash_scene)

	# Stylized dark-gloved left hand + matte olive jacket sleeve cleanly gripping flashlight from below
	_attach_gloved_hand_and_sleeve(
		_flashlight_pivot,
		Vector3(0.0, -0.025, 0.05),
		Vector3(-0.10, -0.16, 0.28),
		Vector3(deg_to_rad(30.0), deg_to_rad(16.0), deg_to_rad(-6.0))
	)


func _attach_gloved_hand_and_sleeve(
	parent_node: Node3D,
	grip_pos: Vector3,
	sleeve_pos: Vector3,
	sleeve_rot: Vector3
) -> void:
	var glove_mat := StandardMaterial3D.new()
	glove_mat.albedo_color = Color(0.11, 0.12, 0.13)
	glove_mat.roughness = 0.86
	glove_mat.metallic_specular = 0.18

	var sleeve_mat := StandardMaterial3D.new()
	sleeve_mat.albedo_color = Color(0.16, 0.20, 0.15)
	sleeve_mat.roughness = 0.92
	sleeve_mat.metallic_specular = 0.12

	var hand_mesh := BoxMesh.new()
	hand_mesh.size = Vector3(0.088, 0.092, 0.098)
	var hand := MeshInstance3D.new()
	hand.mesh = hand_mesh
	hand.material_override = glove_mat
	hand.position = grip_pos
	hand.layers = VIEWMODEL_LAYER
	hand.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent_node.add_child(hand)

	var sleeve_mesh := BoxMesh.new()
	sleeve_mesh.size = Vector3(0.108, 0.108, 0.34)
	var sleeve := MeshInstance3D.new()
	sleeve.mesh = sleeve_mesh
	sleeve.material_override = sleeve_mat
	sleeve.position = sleeve_pos
	sleeve.rotation = sleeve_rot
	sleeve.layers = VIEWMODEL_LAYER
	sleeve.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent_node.add_child(sleeve)


func _style_axe_materials(node: Node) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null:
			for s_idx in range(mi.mesh.get_surface_count()):
				var src: Material = mi.mesh.surface_get_material(s_idx)
				if src is BaseMaterial3D:
					var mat: BaseMaterial3D = src.duplicate() as BaseMaterial3D
					var nlow: String = mat.resource_name.to_lower()
					if "grey" in nlow or "steel" in nlow or "metal" in nlow:
						mat.albedo_color = Color(0.68, 0.72, 0.76)
						mat.roughness = 0.36
						mat.metallic = 0.68
						mat.metallic_specular = 0.60
					elif "red" in nlow:
						mat.albedo_color = Color(0.32, 0.11, 0.10)
						mat.roughness = 0.74
						mat.metallic = 0.15
						mat.metallic_specular = 0.25
					else:
						mat.albedo_color = Color(0.24, 0.16, 0.10)
						mat.roughness = 0.88
						mat.metallic = 0.0
						mat.metallic_specular = 0.12
					mi.set_surface_override_material(s_idx, mat)
	for child in node.get_children():
		_style_axe_materials(child)


func _style_torch_materials(node: Node) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null:
			for s_idx in range(mi.mesh.get_surface_count()):
				var src: Material = mi.mesh.surface_get_material(s_idx)
				if src is BaseMaterial3D:
					var mat: BaseMaterial3D = src.duplicate() as BaseMaterial3D
					var nlow: String = mat.resource_name.to_lower()
					if "blue" in nlow or "glass" in nlow or "lens" in nlow:
						mat.albedo_color = Color(0.35, 0.38, 0.42)
						mat.roughness = 0.22
						mat.emission_enabled = false
						mat.emission = Color(1.0, 0.93, 0.72)
						mat.emission_energy_multiplier = 2.4
						_torch_lens_mat = mat as StandardMaterial3D
					elif "yellow" in nlow:
						# Matte muted dark ochre-yellow (no glossy toy plastic)
						mat.albedo_color = Color(0.46, 0.37, 0.13)
						mat.roughness = 0.86
						mat.metallic = 0.08
						mat.metallic_specular = 0.16
					else:
						# Matte dark charcoal rubber/metal grip
						mat.albedo_color = Color(0.11, 0.12, 0.13)
						mat.roughness = 0.86
						mat.metallic = 0.14
						mat.metallic_specular = 0.18
					mi.set_surface_override_material(s_idx, mat)
	for child in node.get_children():
		_style_torch_materials(child)


func apply_look(yaw_delta: float, pitch_delta: float) -> void:
	var owner_body: Node3D = get_parent() as Node3D
	if owner_body != null:
		owner_body.rotate_y(yaw_delta)
	_pitch_rad = _clamp_pitch(_pitch_rad + pitch_delta)
	if _head_pivot != null:
		_head_pivot.rotation.x = _pitch_rad


func _clamp_pitch(pitch_val: float) -> float:
	if _current_mode == GameConfig.CameraMode.TPS:
		return clampf(pitch_val, TPS_MIN_PITCH_RAD, TPS_MAX_PITCH_RAD)
	return clampf(pitch_val, FPS_MIN_PITCH_RAD, FPS_MAX_PITCH_RAD)


func set_camera_mode(mode: int) -> void:
	_current_mode = mode
	_pitch_rad = _clamp_pitch(_pitch_rad)
	if _head_pivot != null:
		_head_pivot.rotation.x = _pitch_rad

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
		_main_camera.fov = 66.0
		if _vm_container != null:
			_vm_container.visible = false
		if _vm_root != null:
			_vm_root.visible = false


func set_flashlight(enabled: bool) -> void:
	_flashlight_on = enabled
	if _flashlight != null:
		_flashlight.visible = enabled
	if _flashlight_spill != null:
		_flashlight_spill.visible = enabled
	if _torch_lens_mat != null:
		_torch_lens_mat.emission_enabled = enabled
		_torch_lens_mat.albedo_color = Color(1.0, 0.95, 0.78) if enabled else Color(0.35, 0.38, 0.42)


func set_night_mode(is_night: bool) -> void:
	if _vm_env != null:
		_vm_env.ambient_light_color = Color(0.34, 0.44, 0.62) if is_night else Color(0.68, 0.73, 0.78)
		_vm_env.ambient_light_energy = 0.44 if is_night else 0.72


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

	var bob_rate: float = lerpf(1.3, 9.6, clampf(speed_ratio, 0.0, 1.2))
	if on_floor:
		_bob_phase += delta * bob_rate
	var amp: float = lerpf(0.003, 0.020, clampf(speed_ratio, 0.0, 1.0)) if on_floor else 0.003
	var bob_x: float = cos(_bob_phase * 0.5) * amp
	var bob_y: float = sin(_bob_phase) * amp

	var swing_rot := Vector3.ZERO
	var swing_off := Vector3.ZERO
	if _swing_timer > 0.0:
		_swing_timer = maxf(0.0, _swing_timer - delta)
		var t: float = 1.0 - (_swing_timer / _swing_duration)
		# Subtle wind-up then brisk diagonal chop inward-down
		var arc: float = sin(t * PI)
		swing_rot = Vector3(deg_to_rad(-48.0) * arc, deg_to_rad(24.0) * arc, deg_to_rad(32.0) * arc)
		swing_off = Vector3(-0.10 * arc, 0.05 * arc, -0.15 * arc)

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
		var cur: Node = hit as Node
		while cur != null:
			if cur.has_method("interact"):
				return cur
			cur = cur.get_parent()
	return null


func is_flashlight_on() -> bool:
	return _flashlight_on
