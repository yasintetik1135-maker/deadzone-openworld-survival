class_name CameraRig
extends Node3D
## Dual FPS (Layer 2 zero-clipping SubViewport viewmodel with sculpted gloved hands,
## Quaternius Axe & matte Torch) / TPS (clamped SpringArm3D with canopy avoidance) camera rig.

const STANDING_EYE_HEIGHT := 1.60
const CROUCH_EYE_HEIGHT := 1.04
const CROUCH_TPS_EYE_HEIGHT := 1.40
const TPS_SHOULDER_OFFSET := Vector3(0.44, 0.28, 0.0)

const FPS_MIN_PITCH_RAD := deg_to_rad(-78.0)
const FPS_MAX_PITCH_RAD := deg_to_rad(78.0)
const TPS_MIN_PITCH_RAD := deg_to_rad(-35.0)
const TPS_MAX_PITCH_RAD := deg_to_rad(42.0)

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
var _right_shoulder_pivot: Node3D
var _left_shoulder_pivot: Node3D
var _torch_lens_mat: StandardMaterial3D

var _current_mode: int = GameConfig.CameraMode.FPS
var _lighting_mood: int = 0  # 0=Day, 1=Sunset, 2=Night
var _pitch_rad: float = 0.0
var _bob_phase: float = 0.0
var _swing_timer: float = 0.0
var _swing_duration: float = 0.36
var _flashlight_on: bool = false

var _right_sh_rest_pos := Vector3(0.42, -0.44, -0.04)
var _right_sh_rest_rot := Vector3(deg_to_rad(22.0), deg_to_rad(12.0), deg_to_rad(-8.0))
var _left_sh_rest_pos := Vector3(-0.42, -0.44, -0.04)
var _left_sh_rest_rot := Vector3(deg_to_rad(20.0), deg_to_rad(-11.0), deg_to_rad(6.0))


func _ready() -> void:
	_build_rig()
	_build_viewmodel_layer()
	set_camera_mode(GameConfig.camera_mode)
	set_flashlight(false)
	set_lighting_mood(0)


func _process(_delta: float) -> void:
	if _vm_camera != null and _main_camera != null and _current_mode == GameConfig.CameraMode.FPS:
		_vm_camera.global_transform = _main_camera.global_transform
	if _vm_root != null and _main_camera != null:
		_vm_root.global_transform = _main_camera.global_transform

	if _current_mode == GameConfig.CameraMode.TPS and _main_camera != null and _head_pivot != null and _spring_arm != null:
		var owner_body: CollisionObject3D = get_parent() as CollisionObject3D
		var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
		var exclude: Array[RID] = []
		if owner_body != null:
			exclude.append(owner_body.get_rid())

		# Prevent SpringArm3D origin from poking inside airliner fuselage/wings
		if space != null:
			var from_pos: Vector3 = _head_pivot.global_position
			var to_pos: Vector3 = _head_pivot.to_global(TPS_SHOULDER_OFFSET)
			var sh_query := PhysicsRayQueryParameters3D.create(from_pos, to_pos, 1 | 32, exclude)
			var sh_hit: Dictionary = space.intersect_ray(sh_query)
			if not sh_hit.is_empty():
				var hit_pos: Vector3 = sh_hit["position"] as Vector3
				var frac: float = clampf(from_pos.distance_to(hit_pos) / maxf(0.001, from_pos.distance_to(to_pos)), 0.0, 1.0)
				var pulled: Vector3 = TPS_SHOULDER_OFFSET * (frac * 0.80)
				_spring_arm.position = Vector3(pulled.x, maxf(0.12, pulled.y), pulled.z)
			else:
				_spring_arm.position = TPS_SHOULDER_OFFSET

		# Prevent TPS camera from dipping down into grass blades unless blocked by overhead wing/roof
		if owner_body != null:
			var min_cam_y: float = owner_body.global_position.y + 1.05
			if _main_camera.global_position.y < min_cam_y:
				var gp: Vector3 = _main_camera.global_position
				var allow_lift := true
				if space != null:
					var up_query := PhysicsRayQueryParameters3D.create(gp, gp + Vector3(0.0, 0.35, 0.0), 1 | 32, exclude)
					var up_hit: Dictionary = space.intersect_ray(up_query)
					if not up_hit.is_empty():
						allow_lift = false
				if allow_lift:
					gp.y = min_cam_y
					_main_camera.global_position = gp


func _build_rig() -> void:
	_head_pivot = Node3D.new()
	_head_pivot.name = "HeadPivot"
	_head_pivot.position = Vector3(0.0, STANDING_EYE_HEIGHT, 0.0)
	add_child(_head_pivot)

	_main_camera = Camera3D.new()
	_main_camera.name = "MainCamera"
	_main_camera.fov = 72.0
	_main_camera.near = 0.06
	_main_camera.far = 280.0
	_main_camera.cull_mask = WORLD_LAYER
	_main_camera.current = true
	_head_pivot.add_child(_main_camera)

	_spring_arm = SpringArm3D.new()
	_spring_arm.name = "SpringArm"
	_spring_arm.position = TPS_SHOULDER_OFFSET
	var arm_sphere := SphereShape3D.new()
	arm_sphere.radius = 0.24
	_spring_arm.shape = arm_sphere
	_spring_arm.spring_length = 3.10
	_spring_arm.margin = 0.08
	# Collide with Layer 1 world solids AND Layer 6 canopy/airliner camera blockers
	_spring_arm.collision_mask = 1 | 32
	var owner_body: CollisionObject3D = get_parent() as CollisionObject3D
	if owner_body != null:
		_spring_arm.add_excluded_object(owner_body.get_rid())
	_head_pivot.add_child(_spring_arm)

	_tps_anchor = Node3D.new()
	_tps_anchor.name = "TpsCameraAnchor"
	_tps_anchor.position = Vector3(0.0, 0.0, 3.10)
	_spring_arm.add_child(_tps_anchor)

	# Soft feathered flashlight cone (attenuation prevents close-range white blowout)
	_flashlight = SpotLight3D.new()
	_flashlight.name = "FlashlightSpot"
	_flashlight.position = Vector3(-0.20, -0.14, -0.18)
	_flashlight.light_color = Color(1.0, 0.93, 0.80)
	_flashlight.light_energy = 0.45
	_flashlight.spot_range = 16.0
	_flashlight.spot_angle = 48.0
	_flashlight.spot_angle_attenuation = 3.0
	_flashlight.spot_attenuation = 1.05
	_flashlight.shadow_enabled = false
	_flashlight.visible = false
	_head_pivot.add_child(_flashlight)

	_flashlight_spill = OmniLight3D.new()
	_flashlight_spill.name = "FlashlightSpill"
	_flashlight_spill.position = Vector3(-0.18, -0.14, -0.55)
	_flashlight_spill.light_color = Color(1.0, 0.92, 0.78)
	_flashlight_spill.light_energy = 0.0
	_flashlight_spill.omni_range = 4.2
	_flashlight_spill.omni_attenuation = 1.8
	_flashlight_spill.shadow_enabled = false
	_flashlight_spill.visible = false
	_head_pivot.add_child(_flashlight_spill)

	_interact_ray = RayCast3D.new()
	_interact_ray.name = "InteractRay"
	_interact_ray.target_position = Vector3(0.0, 0.0, -4.2)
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
	_vm_viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	if OS.has_feature("mobile") or OS.has_feature("android"):
		_vm_viewport.scaling_3d_scale = 0.85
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
	_vm_camera.near = 0.02
	_vm_camera.far = 5.0
	_vm_camera.environment = _vm_env
	_vm_viewport.add_child(_vm_camera)

	_vm_root = Node3D.new()
	_vm_root.name = "ViewmodelRoot"
	add_child(_vm_root)

	_build_axe_viewmodel()
	_build_flashlight_viewmodel()


func _build_axe_viewmodel() -> void:
	_right_shoulder_pivot = Node3D.new()
	_right_shoulder_pivot.name = "RightShoulderPivot"
	_right_shoulder_pivot.position = _right_sh_rest_pos
	_right_shoulder_pivot.rotation = _right_sh_rest_rot
	_vm_root.add_child(_right_shoulder_pivot)

	var tool_socket: Node3D = _build_fps_arm_chain(_right_shoulder_pivot, true)
	var axe_scene: Node3D = GlbMeshUtils.load_scene(AXE_GLB_PATH)
	if axe_scene != null:
		GlbMeshUtils.normalize_height(axe_scene, 0.60, false)
		axe_scene.position = Vector3(0.0, -0.04, 0.0)
		axe_scene.rotation_degrees = Vector3(-28.0, -56.0, 12.0)
		_style_axe_materials(axe_scene)
		tool_socket.add_child(axe_scene)

	GlbMeshUtils.set_render_layers_recursive(
		_right_shoulder_pivot,
		VIEWMODEL_LAYER,
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	)


func _build_flashlight_viewmodel() -> void:
	_left_shoulder_pivot = Node3D.new()
	_left_shoulder_pivot.name = "LeftShoulderPivot"
	_left_shoulder_pivot.position = _left_sh_rest_pos
	_left_shoulder_pivot.rotation = _left_sh_rest_rot
	_vm_root.add_child(_left_shoulder_pivot)

	var tool_socket: Node3D = _build_fps_arm_chain(_left_shoulder_pivot, false)
	tool_socket.rotation_degrees = Vector3(-24.0, 10.0, -6.0)
	var flash_scene: Node3D = GlbMeshUtils.load_scene(TORCH_GLB_PATH)
	if flash_scene != null:
		GlbMeshUtils.normalize_max_extent(flash_scene, 0.25, false)
		var rot_basis: Basis = Basis.from_euler(Vector3(deg_to_rad(-90.0), 0.0, 0.0)) * Basis.from_euler(Vector3(0.0, PI, 0.0))
		flash_scene.transform = Transform3D(rot_basis, Vector3.ZERO).scaled_local(flash_scene.scale)
		_style_torch_materials(flash_scene)
		tool_socket.add_child(flash_scene)

	GlbMeshUtils.set_render_layers_recursive(
		_left_shoulder_pivot,
		VIEWMODEL_LAYER,
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	)


func _build_fps_arm_chain(shoulder_pivot: Node3D, is_right: bool) -> Node3D:
	var sign_x: float = 1.0 if is_right else -1.0

	# Matched directly to TPS Adventurer.glb warm-tan bare arms (no dark sleeve/cuff)
	var skin_mat := StandardMaterial3D.new()
	skin_mat.albedo_color = Color(0.76, 0.58, 0.44)
	skin_mat.roughness = 0.86
	skin_mat.metallic_specular = 0.06

	# Unbroken tapered forearm extending from behind/below camera edge (z=+0.12) to wrist (z=-0.56)
	var forearm_cyl := CylinderMesh.new()
	forearm_cyl.top_radius = 0.032
	forearm_cyl.bottom_radius = 0.044
	forearm_cyl.height = 0.68
	forearm_cyl.radial_segments = 10
	forearm_cyl.rings = 2
	var forearm_mesh := MeshInstance3D.new()
	forearm_mesh.name = "ForearmMesh"
	forearm_mesh.mesh = forearm_cyl
	forearm_mesh.material_override = skin_mat
	forearm_mesh.position = Vector3(0.0, 0.0, -0.22)
	forearm_mesh.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	shoulder_pivot.add_child(forearm_mesh)

	# Wrist/Hand mesh anchored literally at the distal tip (+Y=0.34) of ForearmMesh; +90 X restores -Z forward
	var wrist_hand := Node3D.new()
	wrist_hand.name = "WristHandMesh"
	wrist_hand.position = Vector3(0.0, 0.34, 0.0)
	wrist_hand.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	forearm_mesh.add_child(wrist_hand)

	var wrist_sphere := SphereMesh.new()
	wrist_sphere.radius = 0.032
	wrist_sphere.radial_segments = 10
	wrist_sphere.rings = 6
	var wrist_joint := MeshInstance3D.new()
	wrist_joint.name = "WristJoint"
	wrist_joint.mesh = wrist_sphere
	wrist_joint.material_override = skin_mat
	wrist_hand.add_child(wrist_joint)

	var palm_cap := CapsuleMesh.new()
	palm_cap.radius = 0.028
	palm_cap.height = 0.072
	palm_cap.radial_segments = 10
	palm_cap.rings = 4
	var palm := MeshInstance3D.new()
	palm.name = "PalmMesh"
	palm.mesh = palm_cap
	palm.material_override = skin_mat
	palm.position = Vector3(sign_x * 0.006, -0.004, -0.036)
	palm.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	palm.scale = Vector3(1.18, 0.84, 1.15)
	wrist_hand.add_child(palm)

	var fingers_cap := CapsuleMesh.new()
	fingers_cap.radius = 0.017
	fingers_cap.height = 0.064
	fingers_cap.radial_segments = 8
	fingers_cap.rings = 2
	var fingers := MeshInstance3D.new()
	fingers.name = "FingersMesh"
	fingers.mesh = fingers_cap
	fingers.material_override = skin_mat
	fingers.position = Vector3(-sign_x * 0.022, -0.006, -0.056)
	fingers.rotation_degrees = Vector3(0.0, sign_x * 16.0, sign_x * 10.0)
	wrist_hand.add_child(fingers)

	var thumb_cap := CapsuleMesh.new()
	thumb_cap.radius = 0.013
	thumb_cap.height = 0.052
	thumb_cap.radial_segments = 8
	thumb_cap.rings = 2
	var thumb := MeshInstance3D.new()
	thumb.name = "ThumbMesh"
	thumb.mesh = thumb_cap
	thumb.material_override = skin_mat
	thumb.position = Vector3(sign_x * 0.018, 0.022, -0.048)
	thumb.rotation_degrees = Vector3(76.0, -sign_x * 20.0, 0.0)
	wrist_hand.add_child(thumb)

	var tool_socket := Node3D.new()
	tool_socket.name = "ToolSocket"
	tool_socket.position = Vector3(0.0, 0.0, -0.045)
	wrist_hand.add_child(tool_socket)

	return tool_socket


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
						mat.albedo_color = Color(0.70, 0.74, 0.78)
						mat.roughness = 0.35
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
						mat.emission_energy_multiplier = 2.2
						_torch_lens_mat = mat as StandardMaterial3D
					elif "yellow" in nlow:
						mat.albedo_color = Color(0.46, 0.37, 0.13)
						mat.roughness = 0.86
						mat.metallic = 0.08
						mat.metallic_specular = 0.16
					else:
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


func reset_viewmodel_poses() -> void:
	_swing_timer = 0.0
	_bob_phase = 0.0
	if _right_shoulder_pivot != null:
		_right_shoulder_pivot.position = _right_sh_rest_pos
		_right_shoulder_pivot.rotation = _right_sh_rest_rot
	if _left_shoulder_pivot != null:
		_left_shoulder_pivot.position = _left_sh_rest_pos
		_left_shoulder_pivot.rotation = _left_sh_rest_rot


func set_camera_mode(mode: int) -> void:
	_current_mode = mode
	reset_viewmodel_poses()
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
		if _flashlight != null:
			_flashlight.position = Vector3(-0.20, -0.14, -0.18)
			_flashlight.rotation = Vector3.ZERO
		if _flashlight_spill != null:
			_flashlight_spill.position = Vector3(-0.18, -0.14, -0.55)
		if _vm_container != null:
			_vm_container.visible = true
		if _vm_viewport != null:
			_vm_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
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
		if _vm_viewport != null:
			_vm_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		if _vm_root != null:
			_vm_root.visible = false

	if _vm_camera != null:
		_vm_camera.global_transform = _main_camera.global_transform
	if _vm_root != null:
		_vm_root.global_transform = _main_camera.global_transform


func get_pitch_rad() -> float:
	return _pitch_rad


func sync_tps_flashlight_origin(world_pos: Vector3) -> void:
	if _current_mode != GameConfig.CameraMode.TPS or _head_pivot == null:
		return
	if _flashlight != null:
		_flashlight.global_position = world_pos
		_flashlight.global_basis = _head_pivot.global_transform.basis
	if _flashlight_spill != null:
		_flashlight_spill.global_position = world_pos + (-_head_pivot.global_transform.basis.z) * 0.45


func set_flashlight(enabled: bool) -> void:
	_flashlight_on = enabled
	_apply_flashlight_state()


func set_lighting_mood(mood: int) -> void:
	_lighting_mood = mood
	if _vm_env != null:
		if mood == 2:
			_vm_env.ambient_light_color = Color(0.34, 0.44, 0.62)
			_vm_env.ambient_light_energy = 0.44
		elif mood == 1:
			_vm_env.ambient_light_color = Color(0.70, 0.56, 0.48)
			_vm_env.ambient_light_energy = 0.60
		else:
			_vm_env.ambient_light_color = Color(0.68, 0.73, 0.78)
			_vm_env.ambient_light_energy = 0.72
	_apply_flashlight_state()


func _apply_flashlight_state() -> void:
	if _flashlight != null:
		_flashlight.visible = _flashlight_on
		if _lighting_mood == 0:
			# Subtle daytime beam so rocks/trees never blow out into harsh white spots
			_flashlight.light_energy = 0.45
			_flashlight.spot_range = 16.0
		elif _lighting_mood == 1:
			_flashlight.light_energy = 1.35
			_flashlight.spot_range = 32.0
		else:
			_flashlight.light_energy = 2.35
			_flashlight.spot_range = 46.0

	if _flashlight_spill != null:
		_flashlight_spill.visible = _flashlight_on and (_lighting_mood > 0)
		_flashlight_spill.light_energy = 0.16 if _lighting_mood == 1 else 0.26

	if _torch_lens_mat != null:
		_torch_lens_mat.emission_enabled = _flashlight_on
		_torch_lens_mat.albedo_color = Color(1.0, 0.95, 0.78) if _flashlight_on else Color(0.35, 0.38, 0.42)


func trigger_axe_swing() -> void:
	if _current_mode == GameConfig.CameraMode.FPS and _swing_timer <= 0.0:
		_swing_timer = _swing_duration


func update_procedural_motion(
	delta: float,
	speed_ratio: float,
	on_floor: bool,
	is_crouching: bool
) -> void:
	if _head_pivot != null:
		var crouch_h: float = CROUCH_TPS_EYE_HEIGHT if _current_mode == GameConfig.CameraMode.TPS else CROUCH_EYE_HEIGHT
		var target_y: float = crouch_h if is_crouching else STANDING_EYE_HEIGHT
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
		if _swing_timer > 0.0:
			var t: float = clampf(1.0 - (_swing_timer / _swing_duration), 0.0, 1.0)
			if t < 0.25:
				var u: float = _smoothstep(t / 0.25)
				swing_rot = Vector3(
					deg_to_rad(10.0) * u,
					deg_to_rad(-5.0) * u,
					deg_to_rad(-6.0) * u
				)
			elif t < 0.65:
				var u: float = _smoothstep((t - 0.25) / 0.40)
				swing_rot = Vector3(
					lerpf(deg_to_rad(10.0), deg_to_rad(-12.0), u),
					lerpf(deg_to_rad(-5.0), deg_to_rad(18.0), u),
					lerpf(deg_to_rad(-6.0), deg_to_rad(14.0), u)
				)
				swing_off = Vector3(-0.025 * u, 0.01 * u, -0.02 * u)
			else:
				var u: float = _smoothstep((t - 0.65) / 0.35)
				swing_rot = Vector3(
					lerpf(deg_to_rad(-12.0), 0.0, u),
					lerpf(deg_to_rad(18.0), 0.0, u),
					lerpf(deg_to_rad(14.0), 0.0, u)
				)
				swing_off = Vector3(-0.025 * (1.0 - u), 0.01 * (1.0 - u), -0.02 * (1.0 - u))

	if _right_shoulder_pivot != null:
		_right_shoulder_pivot.position = _right_sh_rest_pos + Vector3(bob_x * 0.6, bob_y * 0.6, 0.0) + swing_off
		_right_shoulder_pivot.rotation = _right_sh_rest_rot + swing_rot

	if _left_shoulder_pivot != null:
		_left_shoulder_pivot.position = _left_sh_rest_pos + Vector3(-bob_x * 0.5, bob_y * 0.5, 0.0)
		_left_shoulder_pivot.rotation = _left_sh_rest_rot


func _smoothstep(x: float) -> float:
	var c: float = clampf(x, 0.0, 1.0)
	return c * c * (3.0 - 2.0 * c)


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
