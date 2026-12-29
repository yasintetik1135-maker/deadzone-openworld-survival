class_name PlayerController
extends CharacterBody3D
## Playable CharacterBody3D controller using human-proportioned Quaternius Adventurer.glb
## (CC0, 6,808 tris, 4 clean skinned meshes, ZERO stray weapon nodes, 24 animations),
## FPS/TPS camera toggle, stamina, flashlight, night fill light, and separate swing/interact.

signal stamina_changed(current: float, max_val: float, exhausted: bool)
signal flashlight_changed(enabled: bool)
signal stance_changed(stance_label: String)
signal interact_prompt_changed(prompt_text: String)
signal status_message(msg: String)

const WALK_SPEED := 4.4
const SPRINT_SPEED := 7.6
const CROUCH_SPEED := 2.4
const JUMP_VELOCITY := 5.2
const GROUND_ACCEL := 14.0
const AIR_ACCEL := 4.0

const STAND_HEIGHT := 1.82
const CROUCH_HEIGHT := 1.20
const CAPSULE_RADIUS := 0.36

const MAX_STAMINA := 100.0
const STAMINA_SPRINT_DRAIN := 22.0
const STAMINA_JUMP_COST := 12.0
const STAMINA_EXHAUST_RECOVER := 20.0
const STAMINA_REGEN_DELAY := 0.85

const MOUSE_SENSITIVITY := 0.0024
const TOUCH_SENSITIVITY := 0.0052

const CHARACTER_GLB_PATH := "res://assets/models/characters/quaternius_modular_men/Adventurer.glb"

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)
var _collider: CollisionShape3D
var _capsule: CapsuleShape3D
var _ceiling_ray: RayCast3D
var _camera_rig: CameraRig
var _tps_visual: Node3D
var _tps_anim: AnimationPlayer
var _tps_skel: Skeleton3D
var _tps_night_fill: OmniLight3D
var _tps_torch_holder: Node3D
var _tps_torch_tip: Marker3D
var _tps_torch_lens_mat: StandardMaterial3D
var _tps_torch_cap: MeshInstance3D
var _tps_axe_holder: Node3D
var _anim_map: Dictionary = {}
var _current_anim: String = ""
var _action_anim_timer: float = 0.0

var _b_root: int = -1
var _b_body: int = -1
var _b_torso: int = -1
var _b_head: int = -1
var _b_uleg_l: int = -1
var _b_lleg_l: int = -1
var _b_foot_l: int = -1
var _b_uleg_r: int = -1
var _b_lleg_r: int = -1
var _b_foot_r: int = -1
var _b_uarm_l: int = -1
var _b_larm_l: int = -1
var _b_uarm_r: int = -1
var _b_larm_r: int = -1
var _b_wrist_l: int = -1
var _b_wrist_r: int = -1
var _bone_u_per_m: float = 0.01
var _body_up_dir := Vector3.UP
var _foot_l_in_shin := Vector3(0.0, 0.00535, 0.0)
var _foot_r_in_shin := Vector3(0.0, 0.00535, 0.0)
var _proc_bones: PackedInt32Array = PackedInt32Array()
var _saved_pos: Dictionary = {}
var _saved_rot: Dictionary = {}
var _has_saved_pose: bool = false

var _crouch_weight: float = 0.0
var _air_weight: float = 0.0
var _flash_arm_weight: float = 0.0

var _mobile_move := Vector2.ZERO
var _sprint_toggled: bool = false
var _is_crouching: bool = false
var _flashlight_on: bool = false
var _lighting_mood: int = 0  # 0=Day, 1=Sunset, 2=Night
var _jump_queued: bool = false
var _stamina: float = MAX_STAMINA
var _exhausted: bool = false
var _regen_delay_timer: float = 0.0
var _last_stance_label: String = ""
var _last_prompt: String = ""
var _prompt_timer: float = 0.0


func _ready() -> void:
	collision_layer = 2
	collision_mask = 1  # World solids only (Layer 6 pine canopy blockers are strictly for SpringArm3D)
	floor_snap_length = 0.25

	_setup_collision()
	_setup_tps_visual()
	_setup_camera_rig()

	GameConfig.camera_mode_changed.connect(_on_camera_mode_changed)
	_on_camera_mode_changed(GameConfig.camera_mode)
	_emit_stamina()
	_update_stance_label(0.0, false)


func _setup_collision() -> void:
	_capsule = CapsuleShape3D.new()
	_capsule.radius = CAPSULE_RADIUS
	_capsule.height = STAND_HEIGHT

	_collider = CollisionShape3D.new()
	_collider.name = "BodyCollider"
	_collider.shape = _capsule
	_collider.position = Vector3(0.0, STAND_HEIGHT * 0.5, 0.0)
	add_child(_collider)

	_ceiling_ray = RayCast3D.new()
	_ceiling_ray.name = "CeilingRay"
	_ceiling_ray.position = Vector3(0.0, CROUCH_HEIGHT - 0.1, 0.0)
	_ceiling_ray.target_position = Vector3(0.0, (STAND_HEIGHT - CROUCH_HEIGHT) + 0.18, 0.0)
	_ceiling_ray.collision_mask = 1
	add_child(_ceiling_ray)


func _setup_tps_visual() -> void:
	_tps_visual = Node3D.new()
	_tps_visual.name = "TpsVisualRoot"
	add_child(_tps_visual)

	var char_model: Node3D = GlbMeshUtils.load_scene(CHARACTER_GLB_PATH)
	if char_model == null:
		return

	# Clean human-proportioned Quaternius Adventurer (1.82m tall, faces +Z -> rotate 180 deg so back faces TPS camera)
	GlbMeshUtils.normalize_height(char_model, STAND_HEIGHT, true)
	char_model.rotation_degrees = Vector3(0.0, 180.0, 0.0)
	GlbMeshUtils.apply_stylized_matte_pass(char_model, 0.84, 0.08, 0.14)
	_style_adventurer_materials(char_model)
	GlbMeshUtils.set_render_layers_recursive(
		char_model,
		1,
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	)
	_tps_visual.add_child(char_model)

	# Subtle moonlit fill light so TPS character stays readable at night without disappearing
	_tps_night_fill = OmniLight3D.new()
	_tps_night_fill.name = "TpsNightFill"
	_tps_night_fill.position = Vector3(0.0, 1.55, 1.05)
	_tps_night_fill.light_color = Color(0.62, 0.76, 1.0)
	_tps_night_fill.light_energy = 0.56
	_tps_night_fill.omni_range = 3.8
	_tps_night_fill.omni_attenuation = 1.6
	_tps_night_fill.shadow_enabled = false
	_tps_night_fill.visible = false
	_tps_visual.add_child(_tps_night_fill)

	_tps_skel = GlbMeshUtils.find_skeleton(char_model)
	if _tps_skel != null:
		_cache_skeleton_bones()
		_setup_tps_handheld_props()

	_tps_anim = GlbMeshUtils.find_animation_player(char_model)
	if _tps_anim != null:
		_tps_anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		var available: PackedStringArray = _tps_anim.get_animation_list()
		_anim_map["idle"] = _find_best_anim(available, ["CharacterArmature|Idle_Neutral", "CharacterArmature|Idle", "Idle"])
		_anim_map["walk"] = _find_best_anim(available, ["CharacterArmature|Walk", "Walk"])
		_anim_map["sprint"] = _find_best_anim(available, ["CharacterArmature|Run", "Run", "Walk"])
		_anim_map["slash"] = _find_best_anim(available, ["CharacterArmature|Sword_Slash", "CharacterArmature|Punch_Right", "Slash"])
		_anim_map["interact"] = _find_best_anim(available, ["CharacterArmature|Interact", "Interact"])
		_set_anim_loop(_anim_map.get("idle", ""))
		_set_anim_loop(_anim_map.get("walk", ""))
		_set_anim_loop(_anim_map.get("sprint", ""))
		_play_anim("idle")
		_tps_anim.advance(0.0)


func _style_adventurer_materials(node: Node) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		var mesh_name: String = mi.name.to_lower()
		if mi.mesh != null:
			var sc: int = mi.mesh.get_surface_count()
			for s_idx in range(sc):
				var existing: Material = mi.get_surface_override_material(s_idx)
				if existing == null:
					existing = mi.mesh.surface_get_material(s_idx)
				if not (existing is BaseMaterial3D):
					continue
				var mat: BaseMaterial3D = existing.duplicate() as BaseMaterial3D
				var mname: String = mat.resource_name.to_lower()
				if "legs" in mesh_name and ("skin" in mname or "white" in mname):
					# Replace bare leg / pale sock stripe with matte dark-khaki cargo trousers
					# to eliminate flat-shaded vertical pale calf highlights from behind
					mat.albedo_color = Color(0.24, 0.21, 0.16)
					mat.roughness = 0.98
					mat.metallic = 0.0
					mat.metallic_specular = 0.0
				elif "body" in mesh_name and "white" in mname:
					# Match FPS weathered field-grey long sleeve
					mat.albedo_color = Color(0.46, 0.48, 0.44)
					mat.roughness = 0.92
					mat.metallic_specular = 0.06
				elif ("body" in mesh_name or "head" in mesh_name) and "skin" in mname:
					# Match FPS warm-tan bare hand skin tone
					mat.albedo_color = Color(0.76, 0.58, 0.44)
					mat.roughness = 0.86
					mat.metallic_specular = 0.06
				mi.set_surface_override_material(s_idx, mat)
	for child in node.get_children():
		_style_adventurer_materials(child)


func _cache_skeleton_bones() -> void:
	_b_root = _tps_skel.find_bone("Root")
	_b_body = _tps_skel.find_bone("Body")
	_b_torso = _tps_skel.find_bone("Torso")
	_b_head = _tps_skel.find_bone("Head")
	_b_uleg_l = _tps_skel.find_bone("UpperLeg.L")
	_b_lleg_l = _tps_skel.find_bone("LowerLeg.L")
	_b_foot_l = _tps_skel.find_bone("Foot.L")
	_b_uleg_r = _tps_skel.find_bone("UpperLeg.R")
	_b_lleg_r = _tps_skel.find_bone("LowerLeg.R")
	_b_foot_r = _tps_skel.find_bone("Foot.R")
	_b_uarm_l = _tps_skel.find_bone("UpperArm.L")
	_b_larm_l = _tps_skel.find_bone("LowerArm.L")
	_b_uarm_r = _tps_skel.find_bone("UpperArm.R")
	_b_larm_r = _tps_skel.find_bone("LowerArm.R")
	_b_wrist_l = _tps_skel.find_bone("Wrist.L")
	_b_wrist_r = _tps_skel.find_bone("Wrist.R")

	# Auto-calibrate bone-local unit scale so procedural offsets stay exact regardless of GLB import scale
	if _b_lleg_l >= 0:
		var thigh_len: float = _tps_skel.get_bone_rest(_b_lleg_l).origin.length()
		if thigh_len > 0.0001:
			_bone_u_per_m = thigh_len / 0.46
	if _b_body >= 0:
		var body_orig: Vector3 = _tps_skel.get_bone_rest(_b_body).origin
		if body_orig.length_squared() > 0.000001:
			_body_up_dir = body_orig.normalized()
	if _b_lleg_l >= 0 and _b_foot_l >= 0:
		_foot_l_in_shin = _tps_skel.get_bone_global_rest(_b_lleg_l).affine_inverse() * _tps_skel.get_bone_global_rest(_b_foot_l).origin
	if _b_lleg_r >= 0 and _b_foot_r >= 0:
		_foot_r_in_shin = _tps_skel.get_bone_global_rest(_b_lleg_r).affine_inverse() * _tps_skel.get_bone_global_rest(_b_foot_r).origin

	var all_idx: Array[int] = [
		_b_body, _b_torso, _b_head,
		_b_uleg_l, _b_lleg_l, _b_foot_l,
		_b_uleg_r, _b_lleg_r, _b_foot_r,
		_b_uarm_l, _b_larm_l, _b_uarm_r, _b_larm_r,
	]
	_proc_bones = PackedInt32Array()
	for idx in all_idx:
		if idx >= 0:
			_proc_bones.append(idx)


func _setup_tps_handheld_props() -> void:
	# Parent directly to _tps_visual (scale = 1.0) instead of BoneAttachment3D so we NEVER
	# inherit CharacterArmature's 100x parent node scale (which caused the giant sky-high torch!)
	_tps_torch_holder = Node3D.new()
	_tps_torch_holder.name = "TpsTorchHolder"
	_tps_torch_holder.visible = false
	_tps_visual.add_child(_tps_torch_holder)

	var torch_model: Node3D = GlbMeshUtils.load_scene(CameraRig.TORCH_GLB_PATH)
	if torch_model != null:
		GlbMeshUtils.normalize_max_extent(torch_model, 0.28, false)
		torch_model.position = Vector3(0.0, 0.075, -0.020)
		_style_tps_torch_materials(torch_model)
		GlbMeshUtils.set_render_layers_recursive(
			torch_model,
			1,
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		)
		_tps_torch_holder.add_child(torch_model)

	var cap_mesh := CylinderMesh.new()
	cap_mesh.top_radius = 0.026
	cap_mesh.bottom_radius = 0.024
	cap_mesh.height = 0.014
	cap_mesh.radial_segments = 10
	var cap_mat := StandardMaterial3D.new()
	cap_mat.albedo_color = Color(1.0, 0.96, 0.82)
	cap_mat.emission_enabled = true
	cap_mat.emission = Color(1.0, 0.93, 0.72)
	cap_mat.emission_energy_multiplier = 3.2
	_tps_torch_cap = MeshInstance3D.new()
	_tps_torch_cap.name = "TorchLensCap"
	_tps_torch_cap.mesh = cap_mesh
	_tps_torch_cap.material_override = cap_mat
	_tps_torch_cap.position = Vector3(0.0, 0.205, -0.020)
	_tps_torch_cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_tps_torch_cap.layers = 1
	_tps_torch_cap.visible = false
	_tps_torch_holder.add_child(_tps_torch_cap)

	_tps_torch_tip = Marker3D.new()
	_tps_torch_tip.name = "TorchTip"
	_tps_torch_tip.position = Vector3(0.0, 0.225, -0.020)
	_tps_torch_holder.add_child(_tps_torch_tip)

	_tps_axe_holder = Node3D.new()
	_tps_axe_holder.name = "TpsAxeHolder"
	_tps_visual.add_child(_tps_axe_holder)

	var axe_model: Node3D = GlbMeshUtils.load_scene(CameraRig.AXE_GLB_PATH)
	if axe_model != null:
		GlbMeshUtils.normalize_height(axe_model, 0.62, false)
		axe_model.position = Vector3(-0.04, 0.045, 0.01)
		axe_model.rotation_degrees = Vector3(0.0, 0.0, 90.0)
		_style_tps_axe_materials(axe_model)
		GlbMeshUtils.set_render_layers_recursive(
			axe_model,
			1,
			GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		)
		_tps_axe_holder.add_child(axe_model)


func _style_tps_axe_materials(node: Node) -> void:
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
						mat.roughness = 0.36
						mat.metallic = 0.68
						mat.metallic_specular = 0.58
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
		_style_tps_axe_materials(child)


func _style_tps_torch_materials(node: Node) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null:
			for s_idx in range(mi.mesh.get_surface_count()):
				var src: Material = mi.mesh.surface_get_material(s_idx)
				if src is BaseMaterial3D:
					var mat: BaseMaterial3D = src.duplicate() as BaseMaterial3D
					var nlow: String = mat.resource_name.to_lower()
					if "blue" in nlow or "glass" in nlow or "lens" in nlow:
						mat.albedo_color = Color(1.0, 0.96, 0.80)
						mat.roughness = 0.20
						mat.emission_enabled = true
						mat.emission = Color(1.0, 0.94, 0.72)
						mat.emission_energy_multiplier = 3.2
						_tps_torch_lens_mat = mat as StandardMaterial3D
					elif "yellow" in nlow:
						mat.albedo_color = Color(0.68, 0.54, 0.16)
						mat.roughness = 0.68
						mat.metallic = 0.10
						mat.metallic_specular = 0.22
					else:
						mat.albedo_color = Color(0.18, 0.20, 0.23)
						mat.roughness = 0.72
						mat.metallic = 0.24
						mat.metallic_specular = 0.26
					mi.set_surface_override_material(s_idx, mat)
	for child in node.get_children():
		_style_tps_torch_materials(child)


func _setup_camera_rig() -> void:
	_camera_rig = CameraRig.new()
	_camera_rig.name = "CameraRig"
	add_child(_camera_rig)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		_camera_rig.apply_look(-mm.relative.x * MOUSE_SENSITIVITY, -mm.relative.y * MOUSE_SENSITIVITY)
	elif event is InputEventKey and event.is_pressed() and not event.is_echo():
		var key_ev: InputEventKey = event as InputEventKey
		if key_ev.keycode == KEY_ESCAPE and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	elif event.is_action_pressed("toggle_camera"):
		GameConfig.toggle_camera_mode()
	elif event.is_action_pressed("crouch"):
		toggle_crouch()
	elif event.is_action_pressed("toggle_flashlight"):
		toggle_flashlight()
	elif event.is_action_pressed("interact"):
		trigger_interact()
	elif event.is_action_pressed("jump"):
		request_jump()
	elif event.is_action_pressed("primary_action"):
		if not OS.has_feature("mobile"):
			if Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
				Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
			else:
				trigger_axe_swing()


func _physics_process(delta: float) -> void:
	var kb_move: Vector2 = Input.get_vector("move_left", "move_right", "move_forward", "move_backward")
	var move_input: Vector2 = kb_move if kb_move.length_squared() > 0.01 else _mobile_move
	if move_input.length() > 1.0:
		move_input = move_input.normalized()

	var is_moving: bool = move_input.length() > 0.1
	var wants_sprint: bool = (_sprint_toggled or Input.is_action_pressed("sprint")) and not _is_crouching
	var can_sprint: bool = wants_sprint and is_moving and not _exhausted and _stamina > 0.5

	if not is_on_floor():
		velocity.y -= _gravity * delta

	if _jump_queued:
		_jump_queued = false
		if is_on_floor() and _stamina >= STAMINA_JUMP_COST and not _exhausted:
			if _is_crouching and _can_stand():
				_set_crouch_state(false)
			velocity.y = JUMP_VELOCITY
			_consume_stamina(STAMINA_JUMP_COST)

	var target_speed: float = WALK_SPEED
	if _is_crouching:
		target_speed = CROUCH_SPEED
	elif can_sprint:
		target_speed = SPRINT_SPEED

	var forward: Vector3 = -global_transform.basis.z
	var right: Vector3 = global_transform.basis.x
	var wish_dir: Vector3 = (right * move_input.x + forward * (-move_input.y))
	wish_dir.y = 0.0
	if wish_dir.length_squared() > 0.001:
		wish_dir = wish_dir.normalized()

	var accel: float = GROUND_ACCEL if is_on_floor() else AIR_ACCEL
	velocity.x = lerpf(velocity.x, wish_dir.x * target_speed, clampf(delta * accel, 0.0, 1.0))
	velocity.z = lerpf(velocity.z, wish_dir.z * target_speed, clampf(delta * accel, 0.0, 1.0))

	move_and_slide()

	if can_sprint and is_on_floor():
		_consume_stamina(STAMINA_SPRINT_DRAIN * delta)
	else:
		if _regen_delay_timer > 0.0:
			_regen_delay_timer = maxf(0.0, _regen_delay_timer - delta)
		elif _stamina < MAX_STAMINA:
			var regen_rate: float = 18.0
			if is_moving:
				regen_rate = 11.0
			elif _is_crouching:
				regen_rate = 22.0
			_stamina = minf(MAX_STAMINA, _stamina + regen_rate * delta)
			if _exhausted and _stamina >= STAMINA_EXHAUST_RECOVER:
				_exhausted = false
			_emit_stamina()

	var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
	var speed_ratio: float = horiz_speed / SPRINT_SPEED

	if _camera_rig != null:
		_camera_rig.update_procedural_motion(delta, speed_ratio, is_on_floor(), _is_crouching)

	# Procedural Skeleton3D crouch/jump/flashlight poses run in _process() after AnimationPlayer
	if _action_anim_timer > 0.0:
		_action_anim_timer = maxf(0.0, _action_anim_timer - delta)

	_update_tps_animation(horiz_speed, can_sprint)
	_update_stance_label(horiz_speed, can_sprint)

	_prompt_timer += delta
	if _prompt_timer >= 0.12:
		_prompt_timer = 0.0
		_refresh_interact_prompt()


func _process(delta: float) -> void:
	if _tps_visual == null or not _tps_visual.visible or _tps_skel == null or _tps_anim == null:
		return

	var target_crouch: float = 1.0 if (_is_crouching and is_on_floor()) else 0.0
	var target_air: float = 1.0 if not is_on_floor() else 0.0
	var target_flash: float = 1.0 if _flashlight_on else 0.0
	_crouch_weight = lerpf(_crouch_weight, target_crouch, clampf(delta * 12.0, 0.0, 1.0))
	_air_weight = lerpf(_air_weight, target_air, clampf(delta * 14.0, 0.0, 1.0))
	_flash_arm_weight = lerpf(_flash_arm_weight, target_flash, clampf(delta * 11.0, 0.0, 1.0))

	# Step A: Restore pre-offset animated poses so unkeyed bones never drift across frames
	if _has_saved_pose:
		for b_idx in _proc_bones:
			if _saved_pos.has(b_idx):
				_tps_skel.set_bone_pose_position(b_idx, _saved_pos[b_idx] as Vector3)
			if _saved_rot.has(b_idx):
				_tps_skel.set_bone_pose_rotation(b_idx, _saved_rot[b_idx] as Quaternion)

	# Step B: Advance AnimationPlayer manually
	_tps_anim.advance(delta)

	# Step C: Snapshot fresh animated bone transforms
	for b_idx in _proc_bones:
		_saved_pos[b_idx] = _tps_skel.get_bone_pose_position(b_idx)
		_saved_rot[b_idx] = _tps_skel.get_bone_pose_rotation(b_idx)
	_has_saved_pose = true

	# Step D: Character-space basis (Root cancels -90 deg X on CharacterArmature)
	var char_basis: Basis = _get_live_bone_global_basis(_b_root) if _b_root >= 0 else Basis.IDENTITY

	# Step E: Asymmetric tactical stealth crouch (clearly visible bent knees from behind + shin-locked boots)
	if _crouch_weight > 0.005:
		if _b_body >= 0:
			_tps_skel.set_bone_pose_position(
				_b_body,
				_tps_skel.get_bone_pose_position(_b_body) - _body_up_dir * (0.38 * _bone_u_per_m * _crouch_weight)
			)
		_rotate_bone_in_char_space(_b_uleg_l, char_basis, Vector3.RIGHT, deg_to_rad(-66.0) * _crouch_weight)
		_rotate_bone_in_char_space(_b_uleg_l, char_basis, Vector3.BACK, deg_to_rad(-10.0) * _crouch_weight)
		_rotate_bone_in_char_space(_b_lleg_l, char_basis, Vector3.RIGHT, deg_to_rad(102.0) * _crouch_weight)
		_rotate_bone_in_char_space(_b_uleg_r, char_basis, Vector3.RIGHT, deg_to_rad(-30.0) * _crouch_weight)
		_rotate_bone_in_char_space(_b_uleg_r, char_basis, Vector3.BACK, deg_to_rad(12.0) * _crouch_weight)
		_rotate_bone_in_char_space(_b_lleg_r, char_basis, Vector3.RIGHT, deg_to_rad(106.0) * _crouch_weight)
		_rotate_bone_in_char_space(_b_torso, char_basis, Vector3.RIGHT, deg_to_rad(34.0) * _crouch_weight)
		_rotate_bone_in_char_space(_b_head, char_basis, Vector3.RIGHT, deg_to_rad(-24.0) * _crouch_weight)
		if _action_anim_timer <= 0.0:
			_rotate_bone_in_char_space(_b_uarm_r, char_basis, Vector3.RIGHT, deg_to_rad(-24.0) * _crouch_weight)
		if _flash_arm_weight < 0.995:
			_rotate_bone_in_char_space(_b_uarm_l, char_basis, Vector3.RIGHT, deg_to_rad(-24.0) * _crouch_weight * (1.0 - _flash_arm_weight))
		_tps_skel.force_update_all_bone_transforms()
		if _b_root >= 0:
			var root_inv: Transform3D = _tps_skel.get_bone_global_pose(_b_root).affine_inverse()
			if _b_lleg_l >= 0 and _b_foot_l >= 0:
				var ankle_l: Vector3 = root_inv * (_tps_skel.get_bone_global_pose(_b_lleg_l) * _foot_l_in_shin)
				var cur_fl: Vector3 = _tps_skel.get_bone_pose_position(_b_foot_l)
				_tps_skel.set_bone_pose_position(_b_foot_l, cur_fl.lerp(Vector3(ankle_l.x, maxf(cur_fl.y, ankle_l.y), ankle_l.z), _crouch_weight))
			if _b_lleg_r >= 0 and _b_foot_r >= 0:
				var ankle_r: Vector3 = root_inv * (_tps_skel.get_bone_global_pose(_b_lleg_r) * _foot_r_in_shin)
				var cur_fr: Vector3 = _tps_skel.get_bone_pose_position(_b_foot_r)
				_tps_skel.set_bone_pose_position(_b_foot_r, cur_fr.lerp(Vector3(ankle_r.x, maxf(cur_fr.y, ankle_r.y), ankle_r.z), _crouch_weight))
				_rotate_bone_in_char_space(_b_foot_r, char_basis, Vector3.RIGHT, deg_to_rad(24.0) * _crouch_weight)

	# Step F: Jump / Fall pose (clearly readable asymmetric mid-air stride + balance arms)
	if _air_weight > 0.005:
		var rise_t: float = clampf(velocity.y / JUMP_VELOCITY, -1.0, 1.0)
		if _b_body >= 0:
			_tps_skel.set_bone_pose_position(
				_b_body,
				_tps_skel.get_bone_pose_position(_b_body) + _body_up_dir * (0.05 * maxf(0.0, rise_t) * _bone_u_per_m * _air_weight)
			)
		_rotate_bone_in_char_space(_b_uleg_l, char_basis, Vector3.RIGHT, deg_to_rad(-54.0) * _air_weight)
		_rotate_bone_in_char_space(_b_lleg_l, char_basis, Vector3.RIGHT, deg_to_rad(90.0) * _air_weight)
		_rotate_bone_in_char_space(_b_uleg_r, char_basis, Vector3.RIGHT, deg_to_rad(14.0) * _air_weight)
		_rotate_bone_in_char_space(_b_lleg_r, char_basis, Vector3.RIGHT, deg_to_rad(62.0) * _air_weight)
		if _b_foot_l >= 0:
			_tps_skel.set_bone_pose_position(
				_b_foot_l,
				_tps_skel.get_bone_pose_position(_b_foot_l) + Vector3(0.0, 0.30, 0.18) * (_bone_u_per_m * _air_weight)
			)
			_rotate_bone_in_char_space(_b_foot_l, char_basis, Vector3.RIGHT, deg_to_rad(20.0) * _air_weight)
		if _b_foot_r >= 0:
			_tps_skel.set_bone_pose_position(
				_b_foot_r,
				_tps_skel.get_bone_pose_position(_b_foot_r) + Vector3(0.0, 0.22, -0.14) * (_bone_u_per_m * _air_weight)
			)
			_rotate_bone_in_char_space(_b_foot_r, char_basis, Vector3.RIGHT, deg_to_rad(28.0) * _air_weight)
		var air_torso_deg: float = lerpf(18.0, -6.0, (rise_t + 1.0) * 0.5)
		_rotate_bone_in_char_space(_b_torso, char_basis, Vector3.RIGHT, deg_to_rad(air_torso_deg) * _air_weight)
		if _action_anim_timer <= 0.0:
			_rotate_bone_in_char_space(_b_uarm_r, char_basis, Vector3.RIGHT, deg_to_rad(-32.0) * _air_weight)
			_rotate_bone_in_char_space(_b_uarm_r, char_basis, Vector3.BACK, deg_to_rad(-36.0) * _air_weight)
			_rotate_bone_in_char_space(_b_larm_r, char_basis, Vector3.RIGHT, deg_to_rad(-40.0) * _air_weight)
		var l_balance: float = (1.0 - _flash_arm_weight) * _air_weight
		if l_balance > 0.005:
			_rotate_bone_in_char_space(_b_uarm_l, char_basis, Vector3.RIGHT, deg_to_rad(-32.0) * l_balance)
			_rotate_bone_in_char_space(_b_uarm_l, char_basis, Vector3.BACK, deg_to_rad(36.0) * l_balance)
	elif _action_anim_timer <= 0.0:
		# Subtle grounded right-hand hatchet carry pose
		_rotate_bone_in_char_space(_b_uarm_r, char_basis, Vector3.RIGHT, deg_to_rad(-10.0))
		_rotate_bone_in_char_space(_b_larm_r, char_basis, Vector3.RIGHT, deg_to_rad(-24.0))

	# Step G: TPS left-arm flashlight pose swung outward-left so hand & torch stay clearly visible from over-right-shoulder camera
	if _flash_arm_weight > 0.005:
		var slash_scale: float = 0.35 if _action_anim_timer > 0.0 else 1.0
		var lw: float = _flash_arm_weight * slash_scale
		var pitch: float = clampf(_camera_rig.get_pitch_rad(), -0.38, 0.38) if _camera_rig != null else 0.0
		_rotate_bone_in_char_space(_b_uarm_l, char_basis, Vector3.BACK, deg_to_rad(28.0) * lw)
		_rotate_bone_in_char_space(_b_uarm_l, char_basis, Vector3.RIGHT, (deg_to_rad(-36.0) - deg_to_rad(32.0) * _crouch_weight - pitch * 0.45) * lw)
		_rotate_bone_in_char_space(_b_larm_l, char_basis, Vector3.RIGHT, (deg_to_rad(-58.0) - pitch * 0.35) * lw)
		_rotate_bone_in_char_space(_b_larm_l, char_basis, Vector3.UP, deg_to_rad(-10.0) * lw)

	# Step H: Rebuild skeleton global poses and sync orthonormalized scale-(1,1,1) Torch & Axe holders
	_tps_skel.force_update_all_bone_transforms()
	if _tps_torch_holder != null and _b_wrist_l >= 0:
		var wl: Transform3D = _tps_skel.global_transform * _tps_skel.get_bone_global_pose(_b_wrist_l)
		_tps_torch_holder.global_transform = Transform3D(wl.basis.orthonormalized(), wl.origin)
	if _tps_axe_holder != null and _b_wrist_r >= 0:
		var wr: Transform3D = _tps_skel.global_transform * _tps_skel.get_bone_global_pose(_b_wrist_r)
		_tps_axe_holder.global_transform = Transform3D(wr.basis.orthonormalized(), wr.origin)
	if _flashlight_on and _tps_torch_tip != null and _camera_rig != null:
		_camera_rig.sync_tps_flashlight_origin(_tps_torch_tip.global_position)


func _get_live_bone_global_basis(b_idx: int) -> Basis:
	var q := Quaternion.IDENTITY
	var cur: int = b_idx
	while cur >= 0:
		q = _tps_skel.get_bone_pose_rotation(cur) * q
		cur = _tps_skel.get_bone_parent(cur)
	return Basis(q)


func _rotate_bone_in_char_space(b_idx: int, char_basis: Basis, axis: Vector3, angle_rad: float) -> void:
	if b_idx < 0 or absf(angle_rad) < 0.0005:
		return
	var parent_idx: int = _tps_skel.get_bone_parent(b_idx)
	var parent_g_basis: Basis = _get_live_bone_global_basis(parent_idx) if parent_idx >= 0 else Basis.IDENTITY
	var local_axis: Vector3 = (parent_g_basis.inverse() * (char_basis * axis)).normalized()
	if local_axis.length_squared() < 0.001:
		return
	var cur_rot: Quaternion = _tps_skel.get_bone_pose_rotation(b_idx)
	var delta_q := Quaternion(local_axis, angle_rad)
	_tps_skel.set_bone_pose_rotation(b_idx, (delta_q * cur_rot).normalized())


func set_mobile_move(vec: Vector2) -> void:
	_mobile_move = vec


func add_mobile_look(delta_px: Vector2) -> void:
	if _camera_rig != null:
		_camera_rig.apply_look(-delta_px.x * TOUCH_SENSITIVITY, -delta_px.y * TOUCH_SENSITIVITY)


func set_sprint_toggled(active: bool) -> void:
	_sprint_toggled = active
	if active and _is_crouching and _can_stand():
		_set_crouch_state(false)


func toggle_crouch() -> void:
	if _is_crouching:
		if _can_stand():
			_set_crouch_state(false)
		else:
			status_message.emit("Tavan alçak, ayağa kalkılamıyor.")
	else:
		_sprint_toggled = false
		_set_crouch_state(true)


func request_jump() -> void:
	_jump_queued = true


func toggle_flashlight() -> void:
	_flashlight_on = not _flashlight_on
	if _camera_rig != null:
		_camera_rig.set_flashlight(_flashlight_on)
	_update_tps_torch_visibility()
	flashlight_changed.emit(_flashlight_on)


func set_lighting_mood(mood: int) -> void:
	_lighting_mood = mood
	if _camera_rig != null:
		_camera_rig.set_lighting_mood(mood)
	_update_tps_night_fill()


func trigger_axe_swing() -> void:
	if _camera_rig != null:
		_camera_rig.trigger_axe_swing()
	if _tps_visual != null and _tps_visual.visible and _action_anim_timer <= 0.0:
		_action_anim_timer = 0.50
		_play_anim("slash", 1.15)


func trigger_interact() -> void:
	if _camera_rig == null:
		return
	var target: Node = _camera_rig.get_interact_target()
	if target != null and target.has_method("interact"):
		if _tps_visual != null and _tps_visual.visible and _action_anim_timer <= 0.0:
			_action_anim_timer = 0.45
			_play_anim("interact", 1.1)
		var msg: Variant = target.call("interact", self)
		if typeof(msg) == TYPE_STRING and not str(msg).is_empty():
			status_message.emit(str(msg))
		_refresh_interact_prompt()


func _set_crouch_state(crouching: bool) -> void:
	_is_crouching = crouching
	var h: float = CROUCH_HEIGHT if crouching else STAND_HEIGHT
	if _capsule != null and _collider != null:
		_capsule.height = h
		_collider.position.y = h * 0.5


func _can_stand() -> bool:
	if _ceiling_ray == null:
		return true
	_ceiling_ray.force_raycast_update()
	return not _ceiling_ray.is_colliding()


func _consume_stamina(amount: float) -> void:
	_stamina = maxf(0.0, _stamina - amount)
	_regen_delay_timer = STAMINA_REGEN_DELAY
	if _stamina <= 0.01:
		_exhausted = true
		_sprint_toggled = false
	_emit_stamina()


func _emit_stamina() -> void:
	stamina_changed.emit(_stamina, MAX_STAMINA, _exhausted)


func _on_camera_mode_changed(mode: int) -> void:
	_action_anim_timer = 0.0
	if _camera_rig != null:
		_camera_rig.set_camera_mode(mode)
	if _tps_visual != null:
		_tps_visual.visible = (mode == GameConfig.CameraMode.TPS)
	_update_tps_torch_visibility()
	_update_tps_night_fill()


func _update_tps_torch_visibility() -> void:
	if _tps_torch_holder != null:
		_tps_torch_holder.visible = _flashlight_on and (GameConfig.camera_mode == GameConfig.CameraMode.TPS)
	if _tps_torch_cap != null:
		_tps_torch_cap.visible = _flashlight_on
	if _tps_torch_lens_mat != null:
		_tps_torch_lens_mat.emission_enabled = _flashlight_on


func _update_tps_night_fill() -> void:
	if _tps_night_fill != null:
		_tps_night_fill.visible = (_lighting_mood == 2) and (GameConfig.camera_mode == GameConfig.CameraMode.TPS)


func _refresh_interact_prompt() -> void:
	if _camera_rig == null:
		return
	var target: Node = _camera_rig.get_interact_target()
	var prompt := ""
	if target != null:
		if target.has_method("get_interact_prompt"):
			prompt = str(target.call("get_interact_prompt"))
		else:
			prompt = "Etkileşim"
	if prompt != _last_prompt:
		_last_prompt = prompt
		interact_prompt_changed.emit(prompt)


func _update_stance_label(horiz_speed: float, is_sprinting: bool) -> void:
	var label := "Duruyor"
	if not is_on_floor():
		label = "Havada"
	elif _is_crouching:
		label = "Eğilmiş"
	elif is_sprinting:
		label = "Koşuyor"
	elif horiz_speed > 0.35:
		label = "Yürüyor"

	if label != _last_stance_label:
		_last_stance_label = label
		stance_changed.emit(label)


func _update_tps_animation(horiz_speed: float, is_sprinting: bool) -> void:
	if _tps_anim == null or _tps_visual == null or not _tps_visual.visible:
		return
	if _action_anim_timer > 0.0:
		return
	if not is_on_floor():
		# Keep clean upright pose in mid-air without deformed Roll/Stretch
		_play_anim("walk" if horiz_speed > 0.35 else "idle", 0.35)
	elif is_sprinting:
		_play_anim("sprint", 1.0)
	elif horiz_speed > 0.35:
		_play_anim("walk", 0.72 if _is_crouching else 1.0)
	else:
		_play_anim("idle", 1.0)


func _find_best_anim(available: PackedStringArray, candidates: Array[String]) -> String:
	for cand in candidates:
		for name_str in available:
			if str(name_str) == cand:
				return str(name_str)
	for cand in candidates:
		for name_str in available:
			if cand.to_lower() in str(name_str).to_lower():
				return str(name_str)
	return ""


func _set_anim_loop(anim_name: String) -> void:
	if _tps_anim == null or anim_name.is_empty():
		return
	var anim: Animation = _tps_anim.get_animation(anim_name)
	if anim != null:
		anim.loop_mode = Animation.LOOP_LINEAR


func _play_anim(key: String, speed: float = 1.0) -> void:
	if _tps_anim == null:
		return
	_tps_anim.speed_scale = speed
	var target: String = str(_anim_map.get(key, ""))
	if target.is_empty() or target == _current_anim:
		return
	_current_anim = target
	_tps_anim.play(target, 0.14)


func is_crouching() -> bool:
	return _is_crouching


func is_sprint_toggled() -> bool:
	return _sprint_toggled


func is_flashlight_on() -> bool:
	return _flashlight_on
