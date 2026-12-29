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
var _tps_night_fill: OmniLight3D
var _anim_map: Dictionary = {}
var _current_anim: String = ""
var _action_anim_timer: float = 0.0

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

	_tps_anim = GlbMeshUtils.find_animation_player(char_model)
	if _tps_anim != null:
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

	# Smooth clean upright crouch scaling (no distorted Roll or broken bone stretch)
	if _tps_visual != null:
		var target_sy: float = 0.80 if _is_crouching else 1.0
		_tps_visual.scale.y = lerpf(_tps_visual.scale.y, target_sy, clampf(delta * 12.0, 0.0, 1.0))

	if _action_anim_timer > 0.0:
		_action_anim_timer = maxf(0.0, _action_anim_timer - delta)

	_update_tps_animation(horiz_speed, can_sprint)
	_update_stance_label(horiz_speed, can_sprint)

	_prompt_timer += delta
	if _prompt_timer >= 0.12:
		_prompt_timer = 0.0
		_refresh_interact_prompt()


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
	if _camera_rig != null:
		_camera_rig.set_camera_mode(mode)
	if _tps_visual != null:
		_tps_visual.visible = (mode == GameConfig.CameraMode.TPS)
	_update_tps_night_fill()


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
