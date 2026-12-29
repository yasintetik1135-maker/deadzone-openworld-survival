class_name SurvivorPoseModifier
extends SkeletonModifier3D
## Godot 4.8 SkeletonModifier3D applying geometrically exact crouch (zero ground sinking),
## readable mid-air stride, diagonal front-right-to-front-left hatchet chop (zero self-clipping),
## and left-arm flashlight aim AFTER AnimationPlayer and BEFORE BoneAttachment3D / skinning.

var crouch_weight: float = 0.0
var air_weight: float = 0.0
var air_vel_y: float = 0.0
var flash_arm_weight: float = 0.0
var look_pitch_rad: float = 0.0
var axe_swing_t: float = -1.0  # -1.0 = idle carry, 0.0..1.0 = active diagonal chop
var action_busy: bool = false

var _bones_cached: bool = false
var _b_root: int = -1
var _b_body: int = -1
var _b_hips: int = -1
var _b_abdomen: int = -1
var _b_torso: int = -1
var _b_chest: int = -1
var _b_head: int = -1
var _b_uleg_l: int = -1
var _b_lleg_l: int = -1
var _b_foot_l: int = -1
var _b_uleg_r: int = -1
var _b_lleg_r: int = -1
var _b_foot_r: int = -1
var _b_uarm_l: int = -1
var _b_larm_l: int = -1
var _b_wrist_l: int = -1
var _b_uarm_r: int = -1
var _b_larm_r: int = -1
var _b_wrist_r: int = -1

var _bone_u_per_m: float = 0.01
var _body_up_dir := Vector3.UP
var _foot_l_in_shin := Vector3(0.0, 0.00535, 0.0)
var _foot_r_in_shin := Vector3(0.0, 0.00535, 0.0)


func setup_bones(skel: Skeleton3D) -> void:
	if skel == null:
		return
	_b_root = skel.find_bone("Root")
	_b_body = skel.find_bone("Body")
	_b_hips = skel.find_bone("Hips")
	_b_abdomen = skel.find_bone("Abdomen")
	_b_torso = skel.find_bone("Torso")
	_b_chest = skel.find_bone("Chest")
	_b_head = skel.find_bone("Head")
	_b_uleg_l = skel.find_bone("UpperLeg.L")
	_b_lleg_l = skel.find_bone("LowerLeg.L")
	_b_foot_l = skel.find_bone("Foot.L")
	_b_uleg_r = skel.find_bone("UpperLeg.R")
	_b_lleg_r = skel.find_bone("LowerLeg.R")
	_b_foot_r = skel.find_bone("Foot.R")
	_b_uarm_l = skel.find_bone("UpperArm.L")
	_b_larm_l = skel.find_bone("LowerArm.L")
	_b_wrist_l = skel.find_bone("Wrist.L")
	_b_uarm_r = skel.find_bone("UpperArm.R")
	_b_larm_r = skel.find_bone("LowerArm.R")
	_b_wrist_r = skel.find_bone("Wrist.R")

	if _b_lleg_l >= 0:
		var thigh_len: float = skel.get_bone_rest(_b_lleg_l).origin.length()
		if thigh_len > 0.0001:
			_bone_u_per_m = thigh_len / 0.46
	if _b_body >= 0:
		var body_orig: Vector3 = skel.get_bone_rest(_b_body).origin
		if body_orig.length_squared() > 0.000001:
			_body_up_dir = body_orig.normalized()
	if _b_lleg_l >= 0 and _b_foot_l >= 0:
		_foot_l_in_shin = skel.get_bone_global_rest(_b_lleg_l).affine_inverse() * skel.get_bone_global_rest(_b_foot_l).origin
	if _b_lleg_r >= 0 and _b_foot_r >= 0:
		_foot_r_in_shin = skel.get_bone_global_rest(_b_lleg_r).affine_inverse() * skel.get_bone_global_rest(_b_foot_r).origin

	_bones_cached = true


func reset_action_poses() -> void:
	axe_swing_t = -1.0
	action_busy = false


func _process_modification_with_delta(_delta: float) -> void:
	var skel: Skeleton3D = get_skeleton()
	if skel == null:
		return
	if not _bones_cached:
		setup_bones(skel)

	var char_basis: Basis = _get_live_bone_global_basis(skel, _b_root) if _b_root >= 0 else Basis.IDENTITY

	# 1) Geometrically exact crouch: bend knees first, drop pelvis by exact ankle rise so feet stay at y ~= 0
	if crouch_weight > 0.005 and _b_root >= 0 and _b_body >= 0:
		skel.force_update_all_bone_transforms()
		var root_inv: Transform3D = skel.get_bone_global_pose(_b_root).affine_inverse()
		var stand_min_y: float = 0.0
		var has_ankle_ref := false
		if _b_lleg_l >= 0 and _b_foot_l >= 0:
			var stand_ankle_l: Vector3 = root_inv * (skel.get_bone_global_pose(_b_lleg_l) * _foot_l_in_shin)
			stand_min_y = stand_ankle_l.y
			has_ankle_ref = true
		if _b_lleg_r >= 0 and _b_foot_r >= 0:
			var stand_ankle_r: Vector3 = root_inv * (skel.get_bone_global_pose(_b_lleg_r) * _foot_r_in_shin)
			stand_min_y = minf(stand_min_y, stand_ankle_r.y) if has_ankle_ref else stand_ankle_r.y
			has_ankle_ref = true

		var stand_foot_l_y: float = skel.get_bone_pose_position(_b_foot_l).y if _b_foot_l >= 0 else 0.0
		var stand_foot_r_y: float = skel.get_bone_pose_position(_b_foot_r).y if _b_foot_r >= 0 else 0.0

		# Thighs forward ~53 deg, shins/knees back ~74 deg
		_rotate_bone_in_char_space(skel, _b_uleg_l, char_basis, Vector3.RIGHT, deg_to_rad(-53.0) * crouch_weight)
		_rotate_bone_in_char_space(skel, _b_lleg_l, char_basis, Vector3.RIGHT, deg_to_rad(74.0) * crouch_weight)
		_rotate_bone_in_char_space(skel, _b_uleg_r, char_basis, Vector3.RIGHT, deg_to_rad(-53.0) * crouch_weight)
		_rotate_bone_in_char_space(skel, _b_lleg_r, char_basis, Vector3.RIGHT, deg_to_rad(74.0) * crouch_weight)

		skel.force_update_all_bone_transforms()
		var exact_drop_y: float = 0.0
		if has_ankle_ref:
			var bent_min_y: float = 0.0
			var has_bent := false
			if _b_lleg_l >= 0 and _b_foot_l >= 0:
				var bent_ankle_l: Vector3 = root_inv * (skel.get_bone_global_pose(_b_lleg_l) * _foot_l_in_shin)
				bent_min_y = bent_ankle_l.y
				has_bent = true
			if _b_lleg_r >= 0 and _b_foot_r >= 0:
				var bent_ankle_r: Vector3 = root_inv * (skel.get_bone_global_pose(_b_lleg_r) * _foot_r_in_shin)
				bent_min_y = minf(bent_min_y, bent_ankle_r.y) if has_bent else bent_ankle_r.y
				has_bent = true
			if has_bent:
				exact_drop_y = maxf(0.0, bent_min_y - stand_min_y)

		var bp: Vector3 = skel.get_bone_pose_position(_b_body)
		skel.set_bone_pose_position(_b_body, Vector3(bp.x, bp.y - exact_drop_y, bp.z))

		# Spine leans forward ~16 deg (split across Torso + Chest), Head counters slightly to stay level
		_rotate_bone_in_char_space(skel, _b_torso, char_basis, Vector3.RIGHT, deg_to_rad(10.0) * crouch_weight)
		_rotate_bone_in_char_space(skel, _b_chest, char_basis, Vector3.RIGHT, deg_to_rad(6.0) * crouch_weight)
		_rotate_bone_in_char_space(skel, _b_head, char_basis, Vector3.RIGHT, deg_to_rad(-10.0) * crouch_weight)

		skel.force_update_all_bone_transforms()
		if _b_lleg_l >= 0 and _b_foot_l >= 0:
			var final_ankle_l: Vector3 = root_inv * (skel.get_bone_global_pose(_b_lleg_l) * _foot_l_in_shin)
			var cur_fl: Vector3 = skel.get_bone_pose_position(_b_foot_l)
			skel.set_bone_pose_position(_b_foot_l, cur_fl.lerp(Vector3(final_ankle_l.x, maxf(stand_foot_l_y, final_ankle_l.y), final_ankle_l.z), crouch_weight))
		if _b_lleg_r >= 0 and _b_foot_r >= 0:
			var final_ankle_r: Vector3 = root_inv * (skel.get_bone_global_pose(_b_lleg_r) * _foot_r_in_shin)
			var cur_fr: Vector3 = skel.get_bone_pose_position(_b_foot_r)
			skel.set_bone_pose_position(_b_foot_r, cur_fr.lerp(Vector3(final_ankle_r.x, maxf(stand_foot_r_y, final_ankle_r.y), final_ankle_r.z), crouch_weight))

	# 2) Jump / Fall mid-air stride & balance arms
	if air_weight > 0.005:
		var rise_t: float = clampf(air_vel_y / 5.2, -1.0, 1.0)
		if _b_body >= 0:
			skel.set_bone_pose_position(
				_b_body,
				skel.get_bone_pose_position(_b_body) + _body_up_dir * (0.05 * maxf(0.0, rise_t) * _bone_u_per_m * air_weight)
			)
		_rotate_bone_in_char_space(skel, _b_uleg_l, char_basis, Vector3.RIGHT, deg_to_rad(-54.0) * air_weight)
		_rotate_bone_in_char_space(skel, _b_lleg_l, char_basis, Vector3.RIGHT, deg_to_rad(90.0) * air_weight)
		_rotate_bone_in_char_space(skel, _b_uleg_r, char_basis, Vector3.RIGHT, deg_to_rad(14.0) * air_weight)
		_rotate_bone_in_char_space(skel, _b_lleg_r, char_basis, Vector3.RIGHT, deg_to_rad(62.0) * air_weight)
		if _b_foot_l >= 0:
			skel.set_bone_pose_position(
				_b_foot_l,
				skel.get_bone_pose_position(_b_foot_l) + Vector3(0.0, 0.30, 0.18) * (_bone_u_per_m * air_weight)
			)
			_rotate_bone_in_char_space(skel, _b_foot_l, char_basis, Vector3.RIGHT, deg_to_rad(20.0) * air_weight)
		if _b_foot_r >= 0:
			skel.set_bone_pose_position(
				_b_foot_r,
				skel.get_bone_pose_position(_b_foot_r) + Vector3(0.0, 0.22, -0.14) * (_bone_u_per_m * air_weight)
			)
			_rotate_bone_in_char_space(skel, _b_foot_r, char_basis, Vector3.RIGHT, deg_to_rad(28.0) * air_weight)
		var air_torso_deg: float = lerpf(18.0, -6.0, (rise_t + 1.0) * 0.5)
		_rotate_bone_in_char_space(skel, _b_torso, char_basis, Vector3.RIGHT, deg_to_rad(air_torso_deg) * air_weight)
		if axe_swing_t < 0.0 and not action_busy:
			_rotate_bone_in_char_space(skel, _b_uarm_r, char_basis, Vector3.RIGHT, deg_to_rad(-32.0) * air_weight)
			_rotate_bone_in_char_space(skel, _b_uarm_r, char_basis, Vector3.BACK, deg_to_rad(-36.0) * air_weight)
			_rotate_bone_in_char_space(skel, _b_larm_r, char_basis, Vector3.RIGHT, deg_to_rad(-40.0) * air_weight)
		var l_balance: float = (1.0 - flash_arm_weight) * air_weight
		if l_balance > 0.005:
			_rotate_bone_in_char_space(skel, _b_uarm_l, char_basis, Vector3.RIGHT, deg_to_rad(-32.0) * l_balance)
			_rotate_bone_in_char_space(skel, _b_uarm_l, char_basis, Vector3.BACK, deg_to_rad(36.0) * l_balance)

	# 3) Right-arm diagonal hatchet chop (front-right high -> front-left low, zero head/shoulder clipping)
	if axe_swing_t >= 0.0:
		var t: float = clampf(axe_swing_t, 0.0, 1.0)
		var ua_x: float
		var ua_z: float
		var ua_y: float
		var la_x: float
		var wr_x: float
		var torso_y: float
		var torso_x: float
		if t < 0.28:
			var u: float = _smoothstep(t / 0.28)
			ua_x = lerpf(-10.0, -80.0, u)
			ua_z = lerpf(0.0, -40.0, u)
			ua_y = lerpf(0.0, -20.0, u)
			la_x = lerpf(-24.0, -26.0, u)
			wr_x = lerpf(0.0, 18.0, u)
			torso_y = lerpf(0.0, -14.0, u)
			torso_x = lerpf(0.0, -4.0, u)
		elif t < 0.68:
			var u: float = _smoothstep((t - 0.28) / 0.40)
			ua_x = lerpf(-80.0, -22.0, u)
			ua_z = lerpf(-40.0, -4.0, u)
			ua_y = lerpf(-20.0, 36.0, u)
			la_x = lerpf(-26.0, -10.0, u)
			wr_x = lerpf(18.0, -52.0, u)
			torso_y = lerpf(-14.0, 18.0, u)
			torso_x = lerpf(-4.0, 10.0, u)
		else:
			var u: float = _smoothstep((t - 0.68) / 0.32)
			ua_x = lerpf(-22.0, -10.0, u)
			ua_z = lerpf(-4.0, 0.0, u)
			ua_y = lerpf(36.0, 0.0, u)
			la_x = lerpf(-10.0, -24.0, u)
			wr_x = lerpf(-52.0, 0.0, u)
			torso_y = lerpf(18.0, 0.0, u)
			torso_x = lerpf(10.0, 0.0, u)

		_rotate_bone_in_char_space(skel, _b_torso, char_basis, Vector3.UP, deg_to_rad(torso_y))
		_rotate_bone_in_char_space(skel, _b_torso, char_basis, Vector3.RIGHT, deg_to_rad(torso_x))
		_rotate_bone_in_char_space(skel, _b_uarm_r, char_basis, Vector3.BACK, deg_to_rad(ua_z))
		_rotate_bone_in_char_space(skel, _b_uarm_r, char_basis, Vector3.UP, deg_to_rad(ua_y))
		_rotate_bone_in_char_space(skel, _b_uarm_r, char_basis, Vector3.RIGHT, deg_to_rad(ua_x))
		_rotate_bone_in_char_space(skel, _b_larm_r, char_basis, Vector3.RIGHT, deg_to_rad(la_x))
		_rotate_bone_in_char_space(skel, _b_wrist_r, char_basis, Vector3.RIGHT, deg_to_rad(wr_x))
	elif not action_busy and air_weight <= 0.005:
		# Subtle grounded right-hand hatchet carry pose
		_rotate_bone_in_char_space(skel, _b_uarm_r, char_basis, Vector3.RIGHT, deg_to_rad(-10.0))
		_rotate_bone_in_char_space(skel, _b_larm_r, char_basis, Vector3.RIGHT, deg_to_rad(-24.0))

	# 4) Left-arm flashlight aiming pose (clearly visible outward-left from over-right-shoulder camera)
	if flash_arm_weight > 0.005:
		var slash_scale: float = 0.65 if (axe_swing_t >= 0.0 or action_busy) else 1.0
		var lw: float = flash_arm_weight * slash_scale
		var pitch: float = clampf(look_pitch_rad, -0.38, 0.38)
		_rotate_bone_in_char_space(skel, _b_uarm_l, char_basis, Vector3.BACK, deg_to_rad(24.0) * lw)
		_rotate_bone_in_char_space(skel, _b_uarm_l, char_basis, Vector3.RIGHT, (deg_to_rad(-42.0) - deg_to_rad(14.0) * crouch_weight - pitch * 0.45) * lw)
		_rotate_bone_in_char_space(skel, _b_larm_l, char_basis, Vector3.RIGHT, (deg_to_rad(-46.0) - pitch * 0.35) * lw)


func _smoothstep(x: float) -> float:
	var c: float = clampf(x, 0.0, 1.0)
	return c * c * (3.0 - 2.0 * c)


func _get_live_bone_global_basis(skel: Skeleton3D, b_idx: int) -> Basis:
	var q := Quaternion.IDENTITY
	var cur: int = b_idx
	while cur >= 0:
		q = skel.get_bone_pose_rotation(cur) * q
		cur = skel.get_bone_parent(cur)
	return Basis(q)


func _rotate_bone_in_char_space(
	skel: Skeleton3D,
	b_idx: int,
	char_basis: Basis,
	axis: Vector3,
	angle_rad: float
) -> void:
	if b_idx < 0 or absf(angle_rad) < 0.0005:
		return
	var parent_idx: int = skel.get_bone_parent(b_idx)
	var parent_g_basis: Basis = _get_live_bone_global_basis(skel, parent_idx) if parent_idx >= 0 else Basis.IDENTITY
	var local_axis: Vector3 = (parent_g_basis.inverse() * (char_basis * axis)).normalized()
	if local_axis.length_squared() < 0.001:
		return
	var cur_rot: Quaternion = skel.get_bone_pose_rotation(b_idx)
	var delta_q := Quaternion(local_axis, angle_rad)
	skel.set_bone_pose_rotation(b_idx, (delta_q * cur_rot).normalized())
