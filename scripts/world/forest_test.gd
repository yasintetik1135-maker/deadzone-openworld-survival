extends Node3D
## Phase 1.7 Forest Test Arena (240m x 240m, playable ±74m + forested horizon ridges).
## Optimizations & fixes: 2D spatial grid culling (24m flora / 48m trees+rocks),
## fast 3-fetch terrain & 1-fetch bark shaders, raised pine foliage + wider trunk colliders,
## natural low-boulder rock scaling, oriented airliner exclusion + impact debris,
## upright flat camp GasCan, gunmetal propane wheel valve, and reduced smoke overdraw.

enum LightingMood { DAY, SUNSET, NIGHT }

const ARENA_SIZE := 240.0
const GRID_RES := 80
const HALF_SIZE := ARENA_SIZE * 0.5
const PLAY_BOUND := 74.0

const NATURE_DIR := "res://assets/models/nature/quaternius_stylized_nature/"
const SURVIVAL_DIR := "res://assets/models/weapons_loot/quaternius_survival/"
const AIRLINER_PATH := "res://assets/models/pois/commercial_airliner.glb"
const TERRAIN_SHADER_PATH := "res://scripts/world/stylized_terrain.gdshader"
const GROUND_DIFF_PATH := "res://assets/textures/polyhaven/leafy_grass_diff_1k.jpg"
const GROUND_NORM_PATH := "res://assets/textures/polyhaven/leafy_grass_nor_gl_1k.jpg"
const BARK_DIFF_PATH := "res://assets/textures/polyhaven/bark_brown_02_diff_1k.jpg"
const BARK_NORM_PATH := "res://assets/textures/polyhaven/bark_brown_02_nor_gl_1k.jpg"

const AIRLINER_POS := Vector2(0.0, -20.0)
const AIRLINER_YAW_DEG := 118.0
const NOSE_POS := Vector2(13.2, -27.0)
const CAMP_POS := Vector2(-8.0, -5.0)

var _noise: FastNoiseLite
var _rng := RandomNumberGenerator.new()
var _sun: DirectionalLight3D
var _env: Environment
var _sky_mat: ProceduralSkyMaterial
var _player: PlayerController
var _hud: MobileHUD
var _mood: int = LightingMood.DAY
var _static_colliders: StaticBody3D
var _canopy_cam_blockers: StaticBody3D
var _smoke_tex: GradientTexture2D
var _smoke_entries: Array[Dictionary] = []
var _bark_diff: Texture2D
var _bark_norm: Texture2D

# Spatial clearance list: [{"pos": Vector2, "radius": float}]
var _placed_obstacles: Array[Dictionary] = []
var _placed_tree_positions: Array[Vector2] = []


func _ready() -> void:
	_noise = FastNoiseLite.new()
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_noise.seed = 1337
	_noise.frequency = 0.015
	_rng.seed = 4242

	_smoke_tex = _build_soft_puff_texture()
	if ResourceLoader.exists(BARK_DIFF_PATH):
		_bark_diff = load(BARK_DIFF_PATH) as Texture2D
	if ResourceLoader.exists(BARK_NORM_PATH):
		_bark_norm = load(BARK_NORM_PATH) as Texture2D

	_setup_lighting()
	_build_terrain()
	_build_boundaries()

	_static_colliders = StaticBody3D.new()
	_static_colliders.name = "ForestColliders"
	_static_colliders.collision_layer = 1
	_static_colliders.collision_mask = 0
	add_child(_static_colliders)

	# Dedicated Layer 6 blockers strictly for TPS SpringArm3D so camera never clips inside pine leaves
	_canopy_cam_blockers = StaticBody3D.new()
	_canopy_cam_blockers.name = "CanopyCamBlockers"
	_canopy_cam_blockers.collision_layer = 32  # layer 6
	_canopy_cam_blockers.collision_mask = 0
	add_child(_canopy_cam_blockers)

	_register_obstacle(AIRLINER_POS, 16.5)
	_register_obstacle(NOSE_POS, 8.2)
	_register_obstacle(CAMP_POS, 8.6)

	_place_airliner()
	_place_survival_camp()
	_populate_forest_multimesh()
	_spawn_player_and_hud()
	_apply_mood(LightingMood.DAY)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.is_pressed() and not event.is_echo():
		var k: InputEventKey = event as InputEventKey
		if k.keycode == KEY_N:
			_cycle_mood()


func _cycle_mood() -> void:
	_apply_mood((_mood + 1) % 3)


func _register_obstacle(pos_xz: Vector2, radius: float) -> void:
	_placed_obstacles.append({"pos": pos_xz, "radius": radius})


func _is_clear_of_obstacles(pos_xz: Vector2, extra_margin: float) -> bool:
	for obs in _placed_obstacles:
		var o_pos: Vector2 = obs["pos"] as Vector2
		var o_rad: float = float(obs["radius"])
		if pos_xz.distance_to(o_pos) < o_rad + extra_margin:
			return false
	return true


func _is_clear_of_trees(pos_xz: Vector2, min_spacing: float) -> bool:
	for tp in _placed_tree_positions:
		if pos_xz.distance_to(tp) < min_spacing:
			return false
	return true


func _sample_height(x: float, z: float) -> float:
	var p := Vector2(x, z)
	var dist_center: float = p.length()
	var n: float = _noise.get_noise_2d(x, z) * 0.5 + 0.5
	var h: float = n * 4.2

	# Smoothly flatten central clearing around player spawn & camp so camp props sit completely level
	var flat_t: float = clampf((dist_center - 16.0) / 16.0, 0.0, 1.0)
	flat_t = flat_t * flat_t * (3.0 - 2.0 * flat_t)
	h *= flat_t

	var d_camp: float = p.distance_to(CAMP_POS)
	if d_camp < 10.5:
		var camp_t: float = clampf((d_camp - 5.5) / 5.0, 0.0, 1.0)
		camp_t = camp_t * camp_t * (3.0 - 2.0 * camp_t)
		h *= camp_t

	# Sculpt natural dirt impact berm around buried airliner nose
	var d_nose: float = p.distance_to(NOSE_POS)
	if d_nose < 8.8:
		var berm_t: float = 1.0 - (d_nose / 8.8)
		h += berm_t * berm_t * 1.25

	# Shallow skid furrow slightly behind nose under fuselage
	var d_crash: float = p.distance_to(AIRLINER_POS)
	if d_crash < 10.0:
		var trench_t: float = 1.0 - (d_crash / 10.0)
		h -= trench_t * 0.24

	# Surrounding forested horizon ridge hills (64..120m)
	if dist_center > 64.0:
		var rim: float = clampf((dist_center - 64.0) / 52.0, 0.0, 1.0)
		h += rim * rim * 17.5 + n * rim * 5.0

	return h


func _raycast_terrain_y(x: float, z: float) -> float:
	if is_inside_tree():
		var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
		if space != null:
			var query := PhysicsRayQueryParameters3D.create(
				Vector3(x, 40.0, z),
				Vector3(x, -20.0, z),
				1
			)
			var result: Dictionary = space.intersect_ray(query)
			if not result.is_empty():
				return (result["position"] as Vector3).y
	return _sample_height(x, z)


func _snap_to_ground_exact(node: Node3D, x: float, z: float, sink: float = 0.015) -> void:
	node.position = Vector3.ZERO
	var bounds: AABB = GlbMeshUtils.compute_world_bounds_after_transform(node)
	var gy: float = _sample_height(x, z)
	node.position = Vector3(x, gy - bounds.position.y - sink, z)


func _is_inside_airliner_footprint(p: Vector2, pad: float) -> bool:
	var d: Vector2 = p - AIRLINER_POS
	var yaw_rad: float = deg_to_rad(AIRLINER_YAW_DEG)
	var c: float = cos(yaw_rad)
	var s: float = sin(yaw_rad)
	var lx: float = d.x * c - d.y * s
	var lz: float = d.x * s + d.y * c
	var in_fuselage: bool = absf(lx) < (3.9 + pad) and absf(lz) < (16.5 + pad)
	var in_wings: bool = absf(lx) < (15.2 + pad) and lz > (-6.8 - pad) and lz < (4.8 + pad)
	return in_fuselage or in_wings


func _build_soft_puff_texture() -> GradientTexture2D:
	var grad := Gradient.new()
	grad.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 1.0),
		Color(1.0, 1.0, 1.0, 0.65),
		Color(1.0, 1.0, 1.0, 0.22),
		Color(1.0, 1.0, 1.0, 0.0),
	])
	grad.offsets = PackedFloat32Array([0.0, 0.35, 0.70, 1.0])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	tex.width = 64
	tex.height = 64
	return tex


func _setup_lighting() -> void:
	_sky_mat = ProceduralSkyMaterial.new()
	var sky := Sky.new()
	sky.sky_material = _sky_mat

	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_env.fog_enabled = true
	_env.fog_aerial_perspective = 0.42
	_env.fog_sky_affect = 0.58

	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = _env
	add_child(world_env)

	_sun = DirectionalLight3D.new()
	_sun.name = "SunLight"
	_sun.shadow_enabled = true
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	_sun.directional_shadow_split_1 = 0.28
	_sun.directional_shadow_blend_splits = false
	_sun.directional_shadow_max_distance = 58.0
	_sun.shadow_bias = 0.04
	_sun.shadow_normal_bias = 1.6
	_sun.shadow_blur = 1.25
	_sun.shadow_opacity = 0.76
	add_child(_sun)


func _apply_mood(mood: int) -> void:
	_mood = mood
	var label := "Gündüz"
	var highlighted := false

	var smoke_tint := Color(0.290, 0.290, 0.290, 0.32)
	if mood == LightingMood.DAY:
		_sky_mat.sky_top_color = Color(0.28, 0.44, 0.62)
		_sky_mat.sky_horizon_color = Color(0.64, 0.72, 0.78)
		_sky_mat.ground_bottom_color = Color(0.14, 0.19, 0.14)
		_sky_mat.ground_horizon_color = Color(0.46, 0.52, 0.54)
		_sun.rotation_degrees = Vector3(-38.0, -38.0, 0.0)
		_sun.light_color = Color(1.0, 0.94, 0.84)
		_sun.light_energy = 1.18
		_sun.shadow_opacity = 0.76
		_env.ambient_light_color = Color(0.56, 0.64, 0.70)
		_env.ambient_light_energy = 0.62
		_env.fog_light_color = Color(0.56, 0.64, 0.70)
		_env.fog_density = 0.0080
		smoke_tint = Color(0.290, 0.290, 0.290, 0.32)  # #4a4a4a
		label = "Gündüz"
	elif mood == LightingMood.SUNSET:
		_sky_mat.sky_top_color = Color(0.22, 0.20, 0.34)
		_sky_mat.sky_horizon_color = Color(0.84, 0.52, 0.34)
		_sky_mat.ground_bottom_color = Color(0.12, 0.10, 0.08)
		_sky_mat.ground_horizon_color = Color(0.56, 0.38, 0.28)
		_sun.rotation_degrees = Vector3(-16.0, -68.0, 0.0)
		_sun.light_color = Color(1.0, 0.68, 0.42)
		_sun.light_energy = 1.05
		_sun.shadow_opacity = 0.72
		_env.ambient_light_color = Color(0.66, 0.48, 0.38)
		_env.ambient_light_energy = 0.52
		_env.fog_light_color = Color(0.72, 0.50, 0.36)
		_env.fog_density = 0.0092
		smoke_tint = Color(0.227, 0.188, 0.173, 0.30)  # #3a302c
		label = "Gün Batımı"
		highlighted = true
	else:
		_sky_mat.sky_top_color = Color(0.03, 0.06, 0.14)
		_sky_mat.sky_horizon_color = Color(0.10, 0.16, 0.28)
		_sky_mat.ground_bottom_color = Color(0.02, 0.04, 0.08)
		_sky_mat.ground_horizon_color = Color(0.07, 0.11, 0.20)
		_sun.rotation_degrees = Vector3(-48.0, 142.0, 0.0)
		_sun.light_color = Color(0.58, 0.72, 0.96)
		_sun.light_energy = 0.44
		_sun.shadow_opacity = 0.55
		_env.ambient_light_color = Color(0.24, 0.33, 0.50)
		_env.ambient_light_energy = 0.56
		_env.fog_light_color = Color(0.08, 0.12, 0.22)
		_env.fog_density = 0.0102
		smoke_tint = Color(0.078, 0.094, 0.125, 0.24)  # #141820
		label = "Gece"
		highlighted = true

	for entry in _smoke_entries:
		var smat: StandardMaterial3D = entry["mat"] as StandardMaterial3D
		var a_scale: float = float(entry["alpha_scale"])
		if smat != null:
			smat.albedo_color = Color(smoke_tint.r, smoke_tint.g, smoke_tint.b, smoke_tint.a * a_scale)

	if _player != null:
		_player.set_lighting_mood(mood)
	if _hud != null:
		_hud.set_mood_label(label, highlighted)


func _build_terrain() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var step: float = ARENA_SIZE / float(GRID_RES)
	var uv_s := 0.25
	for iz in range(GRID_RES):
		for ix in range(GRID_RES):
			var x0: float = -HALF_SIZE + float(ix) * step
			var z0: float = -HALF_SIZE + float(iz) * step
			var x1: float = x0 + step
			var z1: float = z0 + step

			var v00 := Vector3(x0, _sample_height(x0, z0), z0)
			var v10 := Vector3(x1, _sample_height(x1, z0), z0)
			var v01 := Vector3(x0, _sample_height(x0, z1), z1)
			var v11 := Vector3(x1, _sample_height(x1, z1), z1)

			st.set_uv(Vector2(x0 * uv_s, z0 * uv_s))
			st.add_vertex(v00)
			st.set_uv(Vector2(x1 * uv_s, z0 * uv_s))
			st.add_vertex(v10)
			st.set_uv(Vector2(x0 * uv_s, z1 * uv_s))
			st.add_vertex(v01)

			st.set_uv(Vector2(x1 * uv_s, z0 * uv_s))
			st.add_vertex(v10)
			st.set_uv(Vector2(x1 * uv_s, z1 * uv_s))
			st.add_vertex(v11)
			st.set_uv(Vector2(x0 * uv_s, z1 * uv_s))
			st.add_vertex(v01)

	st.generate_normals()
	st.generate_tangents()
	var mesh: ArrayMesh = st.commit()

	var shader_mat := ShaderMaterial.new()
	var shader: Shader = load(TERRAIN_SHADER_PATH) as Shader
	shader_mat.shader = shader
	shader_mat.set_shader_parameter("u_camp_pos", CAMP_POS)
	shader_mat.set_shader_parameter("u_crash_pos", AIRLINER_POS)
	shader_mat.set_shader_parameter("u_nose_pos", NOSE_POS)
	if ResourceLoader.exists(GROUND_DIFF_PATH):
		shader_mat.set_shader_parameter("u_ground_albedo", load(GROUND_DIFF_PATH) as Texture2D)
	if ResourceLoader.exists(GROUND_NORM_PATH):
		shader_mat.set_shader_parameter("u_ground_normal", load(GROUND_NORM_PATH) as Texture2D)

	var terrain_inst := MeshInstance3D.new()
	terrain_inst.name = "StylizedForestTerrain"
	terrain_inst.mesh = mesh
	terrain_inst.material_override = shader_mat
	terrain_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(terrain_inst)

	var body := StaticBody3D.new()
	body.name = "TerrainBody"
	body.collision_layer = 1
	body.collision_mask = 0
	var col := CollisionShape3D.new()
	col.shape = mesh.create_trimesh_shape()
	body.add_child(col)
	add_child(body)


func _build_boundaries() -> void:
	var walls := StaticBody3D.new()
	walls.name = "ArenaBounds"
	walls.collision_layer = 1
	walls.collision_mask = 0
	add_child(walls)

	var configs: Array[Dictionary] = [
		{"pos": Vector3(0.0, 12.0, -PLAY_BOUND), "size": Vector3(ARENA_SIZE, 28.0, 2.0)},
		{"pos": Vector3(0.0, 12.0, PLAY_BOUND), "size": Vector3(ARENA_SIZE, 28.0, 2.0)},
		{"pos": Vector3(-PLAY_BOUND, 12.0, 0.0), "size": Vector3(2.0, 28.0, ARENA_SIZE)},
		{"pos": Vector3(PLAY_BOUND, 12.0, 0.0), "size": Vector3(2.0, 28.0, ARENA_SIZE)},
	]
	for cfg in configs:
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = cfg["size"] as Vector3
		cs.shape = box
		cs.position = cfg["pos"] as Vector3
		walls.add_child(cs)


func _place_airliner() -> void:
	var plane_root: Node3D = GlbMeshUtils.load_scene(AIRLINER_PATH)
	if plane_root == null:
		return

	var ground_y: float = _sample_height(AIRLINER_POS.x, AIRLINER_POS.y)
	var holder := Node3D.new()
	holder.name = "CrashedAirliner"
	# Seated lower into the skid trench to bury white landing gear struts & underside wing-root spikes
	holder.position = Vector3(AIRLINER_POS.x, ground_y + 2.85, AIRLINER_POS.y)
	holder.rotation_degrees = Vector3(5.5, AIRLINER_YAW_DEG, -9.5)
	add_child(holder)

	GlbMeshUtils.normalize_max_extent(plane_root, 30.0, false)
	# clear_pbr_maps=true clears embedded metallicRoughnessTexture so fuselage is truly weathered matte!
	GlbMeshUtils.apply_stylized_matte_pass(
		plane_root,
		0.94,
		0.05,
		0.08,
		Color(0.58, 0.59, 0.55),
		true
	)
	holder.add_child(plane_root)

	# Closed multi-part collision on Layer 1 (player) | Layer 6 (TPS SpringArm3D camera blocker)
	var body := StaticBody3D.new()
	body.name = "AirlinerCollider"
	body.collision_layer = 1 | 32
	body.collision_mask = 0
	holder.add_child(body)

	var fuselage_cs := CollisionShape3D.new()
	fuselage_cs.name = "FuselageCapsule"
	var fuselage_cap := CapsuleShape3D.new()
	fuselage_cap.radius = 2.15
	fuselage_cap.height = 30.2
	fuselage_cs.shape = fuselage_cap
	fuselage_cs.position = Vector3(0.0, -1.75, 0.0)
	fuselage_cs.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	body.add_child(fuselage_cs)

	var airliner_boxes: Array[Dictionary] = [
		{"name": "BellySkirt", "size": Vector3(4.3, 3.6, 28.5), "pos": Vector3(0.0, -3.85, 0.4), "rot": Vector3.ZERO},
		{"name": "InnerWingL", "size": Vector3(5.8, 2.2, 7.2), "pos": Vector3(-4.6, -2.35, 1.55), "rot": Vector3(0.0, -14.0, 0.0)},
		{"name": "InnerWingR", "size": Vector3(5.8, 2.2, 7.2), "pos": Vector3(4.6, -2.35, 1.55), "rot": Vector3(0.0, 14.0, 0.0)},
		{"name": "OuterWingL", "size": Vector3(7.8, 1.8, 4.2), "pos": Vector3(-10.5, -2.10, -0.95), "rot": Vector3(0.0, -22.0, 0.0)},
		{"name": "OuterWingR", "size": Vector3(7.8, 1.8, 4.2), "pos": Vector3(10.5, -2.10, -0.95), "rot": Vector3(0.0, 22.0, 0.0)},
		{"name": "EngineNacelleL", "size": Vector3(4.8, 3.2, 7.2), "pos": Vector3(-4.8, -3.95, 2.10), "rot": Vector3.ZERO},
		{"name": "EngineNacelleR", "size": Vector3(4.8, 3.2, 7.2), "pos": Vector3(4.8, -3.95, 2.10), "rot": Vector3.ZERO},
		{"name": "VerticalTail", "size": Vector3(1.2, 5.2, 6.4), "pos": Vector3(0.0, 2.95, -11.8), "rot": Vector3.ZERO},
		{"name": "HorizontalTail", "size": Vector3(11.6, 2.4, 5.2), "pos": Vector3(0.0, -1.15, -12.5), "rot": Vector3.ZERO},
	]
	for ab in airliner_boxes:
		var cs := CollisionShape3D.new()
		cs.name = str(ab["name"])
		var bx := BoxShape3D.new()
		bx.size = ab["size"] as Vector3
		cs.shape = bx
		cs.position = ab["pos"] as Vector3
		cs.rotation_degrees = ab["rot"] as Vector3
		body.add_child(cs)

	# Low weathered dirt/rock debris mound masking the left wing-root underside seam
	var mound_rock: Node3D = GlbMeshUtils.load_scene(NATURE_DIR + "Rock_Moss_3.glb")
	if mound_rock != null:
		GlbMeshUtils.normalize_height(mound_rock, 1.05, false)
		mound_rock.scale = Vector3(mound_rock.scale.x * 1.95, mound_rock.scale.y * 0.62, mound_rock.scale.z * 1.65)
		GlbMeshUtils.apply_stylized_matte_pass(mound_rock, 0.94, 0.03, 0.08, Color(0.55, 0.48, 0.40))
		mound_rock.rotation_degrees = Vector3(3.0, 32.0, -4.0)
		_snap_to_ground_exact(mound_rock, AIRLINER_POS.x + 2.6, AIRLINER_POS.y + 4.2, 0.28)
		add_child(mound_rock)

	# Low, wide flattened impact berm boulders + scattered small stones around buried nose & wingtip
	var nose_y: float = _sample_height(NOSE_POS.x, NOSE_POS.y)
	var debris_rocks: Array[Dictionary] = [
		{"f": "Rock_Moss_1.glb", "off": Vector2(-2.2, 1.8), "h": 1.15, "yaw": 24.0, "tall": true},
		{"f": "Rock_1.glb", "off": Vector2(2.6, 1.1), "h": 1.25, "yaw": 110.0, "tall": true},
		{"f": "Rock_Moss_3.glb", "off": Vector2(0.8, -2.5), "h": 1.05, "yaw": -40.0, "tall": false},
		{"f": "Rock_3.glb", "off": Vector2(-3.2, -0.7), "h": 0.92, "yaw": 75.0, "tall": false},
		{"f": "Rock_Moss_1.glb", "off": Vector2(-11.0, 7.5), "h": 1.00, "yaw": 140.0, "tall": true},
		{"f": "Rock_3.glb", "off": Vector2(-1.4, 3.2), "h": 0.48, "yaw": 12.0, "tall": false},
		{"f": "Rock_1.glb", "off": Vector2(3.6, -1.6), "h": 0.42, "yaw": -65.0, "tall": true},
		{"f": "Rock_Moss_3.glb", "off": Vector2(-4.8, 2.4), "h": 0.54, "yaw": 148.0, "tall": false},
		{"f": "Rock_3.glb", "off": Vector2(1.4, 2.9), "h": 0.36, "yaw": 88.0, "tall": false},
	]
	for d in debris_rocks:
		var fn_rock: String = str(d["f"])
		var m: Node3D = GlbMeshUtils.load_scene(NATURE_DIR + fn_rock)
		if m != null:
			GlbMeshUtils.normalize_height(m, float(d["h"]), false)
			var is_tall: bool = bool(d["tall"])
			var mult: Vector3 = Vector3(1.60, 0.58, 1.48) if is_tall else Vector3(1.22, 0.74, 1.16)
			m.scale = Vector3(m.scale.x * mult.x, m.scale.y * mult.y, m.scale.z * mult.z)
			GlbMeshUtils.apply_stylized_matte_pass(m, 0.88, 0.05, 0.14)
			var off: Vector2 = d["off"] as Vector2
			m.rotation_degrees = Vector3(6.0 if is_tall else -4.0, float(d["yaw"]), 5.0 if is_tall else -3.0)
			_snap_to_ground_exact(m, NOSE_POS.x + off.x, NOSE_POS.y + off.y, 0.22 if float(d["h"]) > 0.7 else 0.08)
			add_child(m)

	# Weathered matte dark fuselage debris panels half-buried in scorched berm & skid trench
	var panel_mat := StandardMaterial3D.new()
	panel_mat.albedo_color = Color(0.32, 0.34, 0.36)
	panel_mat.roughness = 0.88
	panel_mat.metallic = 0.28
	panel_mat.metallic_specular = 0.22
	var panel_specs: Array[Dictionary] = [
		{"off": Vector2(-2.9, 2.8), "size": Vector3(1.85, 0.08, 0.95), "rot": Vector3(16.0, 38.0, -12.0), "sink": 0.14},
		{"off": Vector2(-6.2, 4.9), "size": Vector3(1.45, 0.07, 0.72), "rot": Vector3(-12.0, 124.0, 8.0), "sink": 0.12},
		{"off": Vector2(1.9, 2.4), "size": Vector3(1.25, 0.08, 0.68), "rot": Vector3(22.0, -52.0, 14.0), "sink": 0.16},
	]
	for ps in panel_specs:
		var p_mesh := BoxMesh.new()
		p_mesh.size = ps["size"] as Vector3
		var p_mi := MeshInstance3D.new()
		p_mi.mesh = p_mesh
		p_mi.material_override = panel_mat
		p_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		p_mi.rotation_degrees = ps["rot"] as Vector3
		var poff: Vector2 = ps["off"] as Vector2
		_snap_to_ground_exact(p_mi, NOSE_POS.x + poff.x, NOSE_POS.y + poff.y, float(ps["sink"]))
		add_child(p_mi)

	var debris_stump: Node3D = GlbMeshUtils.load_scene(NATURE_DIR + "TreeStump_Moss.glb")
	if debris_stump != null:
		GlbMeshUtils.normalize_height(debris_stump, 0.95, false)
		GlbMeshUtils.apply_stylized_matte_pass(debris_stump, 0.90, 0.04, 0.12)
		debris_stump.rotation_degrees = Vector3(0.0, 18.0, 0.0)
		_snap_to_ground_exact(debris_stump, NOSE_POS.x - 4.4, NOSE_POS.y + 4.0, 0.10)
		add_child(debris_stump)

	var debris_logs: Array[Dictionary] = [
		{"off": Vector2(-2.6, 3.2), "ext": 3.6, "yaw": 52.0},
		{"off": Vector2(-7.8, 5.6), "ext": 2.9, "yaw": -28.0},
	]
	for dl in debris_logs:
		var dlog: Node3D = GlbMeshUtils.load_scene(SURVIVAL_DIR + "WoodLog.glb")
		if dlog != null:
			GlbMeshUtils.normalize_max_extent(dlog, float(dl["ext"]), false)
			GlbMeshUtils.apply_stylized_matte_pass(dlog, 0.88, 0.05, 0.12)
			dlog.rotation_degrees = Vector3(0.0, float(dl["yaw"]), 0.0)
			var loff: Vector2 = dl["off"] as Vector2
			_snap_to_ground_exact(dlog, NOSE_POS.x + loff.x, NOSE_POS.y + loff.y, 0.08)
			add_child(dlog)

	# Dual rising dark shaded smoke plumes (atmosphere-matched tint + low alpha 0.24..0.32)
	var nose_smoke := _create_smoke_particles(
		14,
		4.6,
		1.0,
		Vector3(NOSE_POS.x - 1.1, nose_y + 1.1, NOSE_POS.y + 0.5),
		1.85,
		80.0
	)
	nose_smoke.name = "AirlinerNoseSmoke"
	add_child(nose_smoke)

	var eng_pos: Vector3 = holder.to_global(Vector3(-4.8, -2.5, 2.2))
	eng_pos.y = maxf(eng_pos.y, _sample_height(eng_pos.x, eng_pos.z) + 0.8)
	var engine_smoke := _create_smoke_particles(
		10,
		3.8,
		0.88,
		eng_pos,
		1.35,
		80.0
	)
	engine_smoke.name = "AirlinerEngineSmoke"
	add_child(engine_smoke)

	# Ground-aligned emergency supply drop moved clear of low wing onto flat ground
	_place_survival_prop(
		"FirstAidKit.glb",
		6.0,
		-10.8,
		0.46,
		22.0,
		0.004,
		"Acil İlk Yardım Çantasını İncele",
		"Bandaj (x2) ve antiseptik bulundu (Faz 3 envanterine bağlanacak).",
		true,
		Color.WHITE,
		Vector3(-90.0, 0.0, 0.0)
	)
	_place_survival_prop(
		"Backpack.glb",
		5.0,
		-10.4,
		0.72,
		-32.0,
		0.006,
		"Sırt Çantasını İncele",
		"Pil, su ve işaret fişeği tespit edildi.",
		true,
		Color.WHITE,
		Vector3(-90.0, 0.0, 0.0)
	)
	_place_survival_prop("GasCan.glb", 6.9, -10.3, 0.58, 12.0, 0.002, "", "")


func _create_smoke_particles(
	amount: int,
	lifetime: float,
	alpha_scale: float,
	world_pos: Vector3,
	quad_size: float,
	vis_end: float = 80.0
) -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.amount = amount
	particles.lifetime = lifetime
	particles.position = world_pos
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.visibility_range_end = vis_end
	particles.visibility_range_end_margin = 10.0

	var proc := ParticleProcessMaterial.new()
	proc.direction = Vector3(0.16, 1.0, 0.08)
	proc.spread = 18.0
	proc.initial_velocity_min = 1.1
	proc.initial_velocity_max = 2.0
	proc.gravity = Vector3(0.15, 0.25, 0.0)
	proc.scale_min = 0.60
	proc.scale_max = 1.25

	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 0.0),
		Color(1.0, 1.0, 1.0, 1.0),
		Color(1.0, 1.0, 1.0, 0.72),
		Color(1.0, 1.0, 1.0, 0.0),
	])
	ramp.offsets = PackedFloat32Array([0.0, 0.18, 0.65, 1.0])
	var ramp_tex := GradientTexture1D.new()
	ramp_tex.gradient = ramp
	proc.color_ramp = ramp_tex
	particles.process_material = proc

	var quad := QuadMesh.new()
	quad.size = Vector2(quad_size, quad_size)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
	mat.roughness = 1.0
	mat.metallic = 0.0
	mat.metallic_specular = 0.0
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(0.290, 0.290, 0.290, 0.32 * alpha_scale)
	mat.albedo_texture = _smoke_tex
	_smoke_entries.append({"mat": mat, "alpha_scale": alpha_scale})
	quad.material = mat
	particles.draw_pass_1 = quad
	return particles


func _place_survival_camp() -> void:
	# Entire camp clearing is flattened to y=0.0 and every prop sits flat on exact ground height
	_place_survival_prop("Tent.glb", CAMP_POS.x - 4.0, CAMP_POS.y - 1.6, 2.35, 34.0, 0.02, "", "")
	_place_survival_prop("Backpack.glb", CAMP_POS.x - 2.3, CAMP_POS.y + 0.6, 0.72, -48.0, 0.006, "", "", true, Color.WHITE, Vector3(-90.0, 0.0, 0.0))
	_place_survival_prop("PropaneTank.glb", CAMP_POS.x + 2.8, CAMP_POS.y - 1.4, 0.92, 18.0, 0.008, "", "")
	# Strictly flat upright red GasCan on cleared camp ground (zero grass clipping)
	_place_survival_prop("GasCan.glb", CAMP_POS.x + 3.2, CAMP_POS.y - 0.7, 0.54, -24.0, 0.002, "", "")
	# Small tucked muted-olive canteen & tin can right beside backpack/log (no stray blue cylinders)
	_place_survival_prop("WaterBottle_1.glb", CAMP_POS.x - 1.95, CAMP_POS.y + 0.92, 0.20, 12.0, 0.003, "", "", false, Color(0.45, 0.52, 0.42))
	_place_survival_prop("Can_Closed.glb", CAMP_POS.x - 1.65, CAMP_POS.y + 0.72, 0.13, 15.0, 0.002, "", "")
	# Shovel lying naturally flat beside tent
	_place_survival_prop("Shovel.glb", CAMP_POS.x - 2.8, CAMP_POS.y - 3.3, 1.32, 65.0, 0.01, "", "", true, Color.WHITE, Vector3(90.0, 0.0, 0.0))
	_place_survival_prop(
		"Radio.glb",
		CAMP_POS.x + 2.2,
		CAMP_POS.y + 0.4,
		0.48,
		-30.0,
		0.008,
		"Telsizi Kontrol Et",
		"Statik cızırtı geliyor... Kuzeydeki askeri frekanstan zayıf sinyal var."
	)
	_place_survival_prop(
		"FirstAidKit.glb",
		CAMP_POS.x + 2.0,
		CAMP_POS.y + 1.2,
		0.46,
		14.0,
		0.004,
		"İlk Yardım Çantasını İncele",
		"Kamp ilk yardım seti hazır.",
		true,
		Color.WHITE,
		Vector3(-90.0, 0.0, 0.0)
	)

	_place_survival_prop("WoodLog.glb", CAMP_POS.x + 0.3, CAMP_POS.y - 2.3, 2.1, 14.0, 0.04, "", "", true)
	_place_survival_prop("WoodLog.glb", CAMP_POS.x - 2.1, CAMP_POS.y + 0.1, 1.9, 106.0, 0.04, "", "", true)

	var fire_x: float = CAMP_POS.x
	var fire_z: float = CAMP_POS.y
	var fire_y: float = _sample_height(fire_x, fire_z)

	var bonfire: Node3D = GlbMeshUtils.load_scene(SURVIVAL_DIR + "Bonfire.glb")
	if bonfire != null:
		GlbMeshUtils.normalize_max_extent(bonfire, 1.65, false)
		GlbMeshUtils.apply_stylized_matte_pass(bonfire, 0.88, 0.05, 0.12)
		_snap_to_ground_exact(bonfire, fire_x, fire_z, 0.025)
		add_child(bonfire)

	var fire_flames: Node3D = GlbMeshUtils.load_scene(SURVIVAL_DIR + "Bonfire_Fire.glb")
	if fire_flames != null:
		GlbMeshUtils.normalize_max_extent(fire_flames, 1.65, false)
		_snap_to_ground_exact(fire_flames, fire_x, fire_z, 0.025)
		add_child(fire_flames)

	var fire_light := OmniLight3D.new()
	fire_light.name = "CampfireLight"
	fire_light.position = Vector3(fire_x, fire_y + 1.38, fire_z)
	fire_light.light_color = Color(1.0, 0.66, 0.34)
	fire_light.light_energy = 2.6
	fire_light.omni_range = 19.5
	fire_light.omni_attenuation = 1.65
	fire_light.shadow_enabled = false
	add_child(fire_light)

	var camp_smoke := _create_smoke_particles(
		7,
		2.6,
		0.72,
		Vector3(fire_x, fire_y + 1.15, fire_z),
		0.75,
		60.0
	)
	camp_smoke.name = "CampfireSmoke"
	add_child(camp_smoke)

	var fire_area := InteractableProp.new()
	fire_area.name = "CampfireInteract"
	fire_area.collision_layer = 4
	fire_area.collision_mask = 0
	fire_area.position = Vector3(fire_x, fire_y + 0.65, fire_z)
	var fire_cs := CollisionShape3D.new()
	var fire_sph := SphereShape3D.new()
	fire_sph.radius = 1.25
	fire_cs.shape = fire_sph
	fire_area.add_child(fire_cs)
	add_child(fire_area)
	fire_area.setup_campfire(fire_light, fire_flames, camp_smoke, true)


func _strip_orange_valve_surface(node: Node) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh is ArrayMesh:
			var src_mesh: ArrayMesh = mi.mesh as ArrayMesh
			var rebuilt := ArrayMesh.new()
			var kept_any := false
			for s_idx in range(src_mesh.get_surface_count()):
				var mat: Material = mi.get_surface_override_material(s_idx)
				if mat == null:
					mat = src_mesh.surface_get_material(s_idx)
				var mname: String = mat.resource_name.to_lower() if mat != null else ""
				if "orange" in mname:
					continue
				var arrays: Array = src_mesh.surface_get_arrays(s_idx)
				if arrays.is_empty():
					continue
				var new_idx: int = rebuilt.get_surface_count()
				rebuilt.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
				if mat != null:
					rebuilt.surface_set_material(new_idx, mat)
				kept_any = true
			if kept_any:
				mi.mesh = rebuilt
	for child in node.get_children():
		_strip_orange_valve_surface(child)


func _attach_metal_propane_wheel(model: Node3D) -> void:
	var inv_s: float = 1.0 / maxf(0.001, model.scale.x)
	var bounds: AABB = GlbMeshUtils.compute_world_bounds_after_transform(model)
	var metal_mat := StandardMaterial3D.new()
	metal_mat.albedo_color = Color(0.28, 0.31, 0.35)
	metal_mat.metallic = 0.78
	metal_mat.roughness = 0.34
	metal_mat.metallic_specular = 0.55

	var valve_root := Node3D.new()
	valve_root.name = "MetalValveWheel"
	valve_root.scale = Vector3.ONE * inv_s
	valve_root.position = Vector3(
		(bounds.position.x + bounds.end.x) * 0.5 * inv_s,
		(bounds.end.y - 0.095) * inv_s,
		(bounds.position.z + bounds.end.z) * 0.5 * inv_s
	)
	model.add_child(valve_root)

	var stem_mesh := CylinderMesh.new()
	stem_mesh.top_radius = 0.015
	stem_mesh.bottom_radius = 0.019
	stem_mesh.height = 0.088
	stem_mesh.radial_segments = 10
	var stem := MeshInstance3D.new()
	stem.mesh = stem_mesh
	stem.material_override = metal_mat
	stem.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	valve_root.add_child(stem)

	var wheel_mesh := TorusMesh.new()
	wheel_mesh.inner_radius = 0.036
	wheel_mesh.outer_radius = 0.056
	wheel_mesh.rings = 14
	wheel_mesh.ring_segments = 6
	var wheel := MeshInstance3D.new()
	wheel.mesh = wheel_mesh
	wheel.position = Vector3(0.0, 0.044, 0.0)
	wheel.material_override = metal_mat
	wheel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	valve_root.add_child(wheel)

	for i in range(2):
		var spoke_mesh := BoxMesh.new()
		spoke_mesh.size = Vector3(0.092, 0.010, 0.012)
		var spoke := MeshInstance3D.new()
		spoke.mesh = spoke_mesh
		spoke.position = Vector3(0.0, 0.044, 0.0)
		spoke.rotation_degrees = Vector3(0.0, float(i) * 90.0, 0.0)
		spoke.material_override = metal_mat
		spoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		valve_root.add_child(spoke)


func _place_survival_prop(
	filename: String,
	x: float,
	z: float,
	target_size: float,
	yaw_deg: float,
	sink: float,
	prompt: String,
	msg: String,
	use_max_extent: bool = false,
	tint: Color = Color.WHITE,
	tilt_deg: Vector3 = Vector3.ZERO
) -> void:
	var model: Node3D = GlbMeshUtils.load_scene(SURVIVAL_DIR + filename)
	if model == null:
		return
	if use_max_extent:
		GlbMeshUtils.normalize_max_extent(model, target_size, false)
	else:
		GlbMeshUtils.normalize_height(model, target_size, false)
	if filename == "PropaneTank.glb":
		_strip_orange_valve_surface(model)
	GlbMeshUtils.apply_stylized_matte_pass(model, 0.84, 0.14, 0.16, tint)
	if filename == "PropaneTank.glb":
		_attach_metal_propane_wheel(model)
	model.rotation_degrees = Vector3(tilt_deg.x, yaw_deg, tilt_deg.z)
	_snap_to_ground_exact(model, x, z, sink)
	add_child(model)

	var gy: float = _sample_height(x, z)
	if target_size >= 0.9:
		var bounds: AABB = GlbMeshUtils.compute_world_bounds_after_transform(model)
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(maxf(0.4, bounds.size.x * 0.85), maxf(0.5, bounds.size.y * 0.9), maxf(0.4, bounds.size.z * 0.85))
		cs.shape = box
		cs.position = Vector3(x, gy + box.size.y * 0.5, z)
		_static_colliders.add_child(cs)

	if not prompt.is_empty():
		var area := InteractableProp.new()
		area.prompt_text = prompt
		area.interact_message = msg
		area.collision_layer = 4
		area.collision_mask = 0
		area.position = Vector3(x, gy + maxf(0.45, target_size * 0.5), z)
		var acs := CollisionShape3D.new()
		var sph := SphereShape3D.new()
		sph.radius = maxf(0.75, target_size * 0.7)
		acs.shape = sph
		area.add_child(acs)
		add_child(area)


func _populate_forest_multimesh() -> void:
	# Order matters: place ROCKS FIRST and register obstacle radii so TREES NEVER clip inside rocks!

	# 1) Boulders & rocks (84: 42 wide flattened boulders + 42 small stones, 48m spatial grid)
	var rock_variants: Array[String] = ["Rock_1.glb", "Rock_3.glb", "Rock_Moss_1.glb", "Rock_Moss_3.glb"]
	_scatter_rocks(rock_variants, 84, 8.5, 72.0)

	# 2) Playable-zone trees (116: 1-fetch bark shader, raised pine boughs, wider colliders, 48m grid)
	var tree_variants: Array[String] = [
		"PineTree_1.glb",
		"PineTree_2.glb",
		"PineTree_3.glb",
		"PineTree_4.glb",
		"CommonTree_1.glb",
		"CommonTree_2.glb",
		"BirchTree_1.glb",
		"CommonTree_Dead_1.glb",
	]
	_scatter_trees(tree_variants, 116, 13.5, 71.0, 6.8, 11.8)

	# 3) Distant horizon ridge silhouette pines (64 across 4 quadrants, shadowless)
	var horizon_pines: Array[String] = ["PineTree_2.glb", "PineTree_4.glb"]
	_scatter_horizon_trees(horizon_pines, 64, 72.0, 115.0, 10.5, 15.5)

	# 4) 3D Grass Tufts (640 in 24m spatial grid tiles centered per tile for accurate distance culling)
	var grass_variants: Array[String] = ["Grass.glb", "Grass_2.glb", "Grass_Short.glb"]
	_scatter_multimesh_grid("Grass", grass_variants, 640, 6.2, 46.0, 0.42, 0.80, 30.0, 24.0, 6.0)

	# 5) Ferns & woodland plants (160, omits heavy 600-tri Plant_3.glb)
	var plant_variants: Array[String] = ["Plant_1.glb", "Plant_2.glb"]
	_scatter_multimesh_grid("FernsAndPlants", plant_variants, 160, 6.8, 48.0, 0.54, 0.96, 34.0, 24.0, 6.0)

	# 6) Bushes & occasional berry bushes (96, weighted so 891-tri BushBerries_1 is ~12%)
	var bush_variants: Array[String] = ["Bush_1.glb", "Bush_2.glb", "Bush_1.glb", "Bush_2.glb", "Bush_1.glb", "Bush_2.glb", "Bush_1.glb", "BushBerries_1.glb"]
	_scatter_multimesh_grid("Bushes", bush_variants, 96, 7.5, 64.0, 0.96, 1.62, 48.0, 24.0, 8.0)

	# 7) Tree stumps & mossy stumps (36)
	var stump_variants: Array[String] = ["TreeStump.glb", "TreeStump_Moss.glb"]
	_scatter_stumps(stump_variants, 36, 9.5, 66.0)


func _tile_key_for_xz(x: float, z: float, tile_size: float) -> Vector2i:
	return Vector2i(int(floor((x + PLAY_BOUND) / tile_size)), int(floor((z + PLAY_BOUND) / tile_size)))


func _tile_center_xz(key: Vector2i, tile_size: float) -> Vector2:
	return Vector2(
		-PLAY_BOUND + (float(key.x) + 0.5) * tile_size,
		-PLAY_BOUND + (float(key.y) + 0.5) * tile_size
	)


func _scatter_rocks(filenames: Array[String], total_count: int, min_r: float, max_r: float) -> void:
	var group_node := Node3D.new()
	group_node.name = "Rocks"
	add_child(group_node)

	var variants: Array[Dictionary] = _load_mesh_variants(filenames, false, false)
	var tile_size := 48.0
	var tiles: Dictionary = {}

	var placed := 0
	var attempts := 0
	while placed < total_count and attempts < total_count * 10:
		attempts += 1
		var ang: float = _rng.randf_range(0.0, TAU)
		var rad: float = sqrt(_rng.randf_range(0.0, 1.0)) * (max_r - min_r) + min_r
		var x: float = cos(ang) * rad
		var z: float = sin(ang) * rad
		if absf(x) > PLAY_BOUND - 2.0 or absf(z) > PLAY_BOUND - 2.0:
			continue
		var p := Vector2(x, z)
		if _is_inside_airliner_footprint(p, 2.2) or p.distance_to(NOSE_POS) < 8.5 or p.distance_to(CAMP_POS) < 8.2:
			continue

		var is_boulder: bool = placed < 42
		var v_idx: int = _rng.randi_range(0, variants.size() - 1)
		var vinfo: Dictionary = variants[v_idx]
		var vname: String = str(vinfo["name"])
		var is_tall_rock: bool = ("Rock_1" in vname) or ("Rock_Moss_1" in vname)
		var target_h: float = _rng.randf_range(0.90, 1.50) if is_boulder else _rng.randf_range(0.28, 0.56)
		var base_aabb: AABB = vinfo["aabb"] as AABB
		var base_h: float = maxf(0.05, base_aabb.size.y)
		var s: float = target_h / base_h
		# Flatten tall vertical rocks into wide natural boulders (no gravestone silhouettes!)
		var mult: Vector3 = Vector3(1.68, 0.58, 1.52) if is_tall_rock else Vector3(1.24, 0.76, 1.18)
		var scale_vec := Vector3(s * mult.x, s * mult.y, s * mult.z)
		var actual_h: float = target_h * mult.y
		var horiz_rad: float = maxf(base_aabb.size.x * scale_vec.x, base_aabb.size.z * scale_vec.z) * 0.52

		if is_boulder and not _is_clear_of_obstacles(p, horiz_rad + 1.4):
			continue

		var y: float = _sample_height(x, z) - base_aabb.position.y * scale_vec.y - (0.18 if is_boulder else 0.06)
		var yaw: float = _rng.randf_range(0.0, TAU)
		var pitch: float = deg_to_rad(_rng.randf_range(-7.0, 7.0))
		var roll: float = deg_to_rad(_rng.randf_range(-7.0, 7.0))
		var basis := Basis.from_euler(Vector3(pitch, yaw, roll)).scaled(scale_vec)

		var tkey: Vector2i = _tile_key_for_xz(x, z, tile_size)
		if not tiles.has(tkey):
			var empty_arr: Array[Array] = []
			for _v in range(variants.size()):
				empty_arr.append([])
			tiles[tkey] = empty_arr
		var bucket: Array = tiles[tkey] as Array
		(bucket[v_idx] as Array).append(Transform3D(basis, Vector3(x, y, z)))

		if is_boulder:
			_register_obstacle(p, horiz_rad)
			var cs := CollisionShape3D.new()
			var sph := SphereShape3D.new()
			sph.radius = maxf(0.60, horiz_rad * 0.78)
			cs.shape = sph
			cs.position = Vector3(x, y + actual_h * 0.42, z)
			_static_colliders.add_child(cs)
		placed += 1

	_build_tiled_multimesh_nodes(
		group_node,
		variants,
		tiles,
		tile_size,
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		95.0,
		10.0,
		false
	)


func _scatter_trees(
	filenames: Array[String],
	total_count: int,
	min_r: float,
	max_r: float,
	min_height: float,
	max_height: float
) -> void:
	var group_node := Node3D.new()
	group_node.name = "Trees"
	add_child(group_node)

	var variants: Array[Dictionary] = _load_mesh_variants(filenames, true, true)
	var tile_size := 48.0
	var tiles: Dictionary = {}

	var placed := 0
	var attempts := 0
	while placed < total_count and attempts < total_count * 12:
		attempts += 1
		var ang: float = _rng.randf_range(0.0, TAU)
		var rad: float = sqrt(_rng.randf_range(0.0, 1.0)) * (max_r - min_r) + min_r
		var x: float = cos(ang) * rad
		var z: float = sin(ang) * rad
		if absf(x) > PLAY_BOUND - 2.5 or absf(z) > PLAY_BOUND - 2.5:
			continue
		var p := Vector2(x, z)
		if _is_inside_airliner_footprint(p, 3.0):
			continue
		# Strict rock/POI/camp clearance (2.6m buffer) + minimum tree-to-tree spacing (4.2m)
		if not _is_clear_of_obstacles(p, 2.6):
			continue
		if not _is_clear_of_trees(p, 4.2):
			continue

		var v_idx: int = _rng.randi_range(0, variants.size() - 1)
		var vinfo: Dictionary = variants[v_idx]
		var vname: String = str(vinfo["name"])
		var base_aabb: AABB = vinfo["aabb"] as AABB
		var base_h: float = maxf(0.05, base_aabb.size.y)
		var target_h: float = _rng.randf_range(min_height, max_height)
		var s: float = target_h / base_h
		var y: float = _sample_height(x, z) - base_aabb.position.y * s - 0.08
		var yaw: float = _rng.randf_range(0.0, TAU)
		var basis := Basis.from_euler(Vector3(0.0, yaw, 0.0)).scaled(Vector3.ONE * s)

		var tkey: Vector2i = _tile_key_for_xz(x, z, tile_size)
		if not tiles.has(tkey):
			var empty_arr: Array[Array] = []
			for _v in range(variants.size()):
				empty_arr.append([])
			tiles[tkey] = empty_arr
		var bucket: Array = tiles[tkey] as Array
		(bucket[v_idx] as Array).append(Transform3D(basis, Vector3(x, y, z)))
		_placed_tree_positions.append(p)
		_register_obstacle(p, 1.15 if "PineTree" in vname else 0.95)

		# Solid trunk collider on Layer 1 (wider on pines & dead trees so camera stays clear of low branches)
		var is_pine: bool = "PineTree" in vname
		var is_dead: bool = "Dead" in vname
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 1.15 if is_dead else (1.05 if is_pine else 0.82)
		cyl.height = 5.8
		cs.shape = cyl
		cs.position = Vector3(x, y + 2.9, z)
		_static_colliders.add_child(cs)

		# Camera-only blockers on Layer 6 so TPS SpringArm3D pulls clear of pines, dead branches & broadleaf canopies
		var cam_cs := CollisionShape3D.new()
		var cam_sph := SphereShape3D.new()
		if is_dead:
			cam_sph.radius = 2.05
			cam_cs.position = Vector3(x, y + 2.8, z)
		elif is_pine:
			cam_sph.radius = 1.90
			cam_cs.position = Vector3(x, y + 3.2, z)
		else:
			cam_sph.radius = 1.65
			cam_cs.position = Vector3(x, y + 3.0, z)
		cam_cs.shape = cam_sph
		_canopy_cam_blockers.add_child(cam_cs)

		placed += 1

	_build_tiled_multimesh_nodes(
		group_node,
		variants,
		tiles,
		tile_size,
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON,
		135.0,
		12.0,
		false
	)


func _scatter_horizon_trees(
	filenames: Array[String],
	total_count: int,
	min_r: float,
	max_r: float,
	min_height: float,
	max_height: float
) -> void:
	var group_node := Node3D.new()
	group_node.name = "HorizonTrees"
	add_child(group_node)

	var variants: Array[Dictionary] = _load_mesh_variants(filenames, true, false)
	var quad_names: Array[String] = ["NW", "NE", "SW", "SE"]
	var quads: Array[Array] = []
	var quad_centers: Array[Vector3] = [
		Vector3(-68.0, 0.0, -68.0),
		Vector3(68.0, 0.0, -68.0),
		Vector3(-68.0, 0.0, 68.0),
		Vector3(68.0, 0.0, 68.0),
	]
	for _q in range(4):
		var arr: Array[Array] = []
		for _v in range(variants.size()):
			arr.append([])
		quads.append(arr)

	for _i in range(total_count):
		var ang: float = _rng.randf_range(0.0, TAU)
		var rad: float = sqrt(_rng.randf_range(0.0, 1.0)) * (max_r - min_r) + min_r
		var x: float = cos(ang) * rad
		var z: float = sin(ang) * rad
		var v_idx: int = _rng.randi_range(0, variants.size() - 1)
		var vinfo: Dictionary = variants[v_idx]
		var base_aabb: AABB = vinfo["aabb"] as AABB
		var base_h: float = maxf(0.05, base_aabb.size.y)
		var s: float = _rng.randf_range(min_height, max_height) / base_h
		var y: float = _sample_height(x, z) - base_aabb.position.y * s - 0.12
		var yaw: float = _rng.randf_range(0.0, TAU)
		var basis := Basis.from_euler(Vector3(0.0, yaw, 0.0)).scaled(Vector3.ONE * s)
		var q_idx: int = (1 if x >= 0.0 else 0) + (2 if z >= 0.0 else 0)
		quads[q_idx][v_idx].append(Transform3D(basis, Vector3(x, y, z) - quad_centers[q_idx]))

	for q_idx in range(4):
		var qnode := Node3D.new()
		qnode.name = "H_%s" % quad_names[q_idx]
		qnode.position = quad_centers[q_idx]
		group_node.add_child(qnode)
		_build_multimesh_nodes(
			qnode,
			variants,
			quads[q_idx],
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
			250.0,
			16.0
		)


func _scatter_stumps(filenames: Array[String], total_count: int, min_r: float, max_r: float) -> void:
	var group_node := Node3D.new()
	group_node.name = "Stumps"
	add_child(group_node)

	var variants: Array[Dictionary] = _load_mesh_variants(filenames, true, false)
	var per_variant: Array[Array] = []
	for _i in range(variants.size()):
		per_variant.append([])

	var placed := 0
	var attempts := 0
	while placed < total_count and attempts < total_count * 6:
		attempts += 1
		var ang: float = _rng.randf_range(0.0, TAU)
		var rad: float = sqrt(_rng.randf_range(0.0, 1.0)) * (max_r - min_r) + min_r
		var x: float = cos(ang) * rad
		var z: float = sin(ang) * rad
		var p := Vector2(x, z)
		if absf(x) > PLAY_BOUND - 2.0 or absf(z) > PLAY_BOUND - 2.0:
			continue
		if _is_inside_airliner_footprint(p, 2.0):
			continue
		if not _is_clear_of_obstacles(p, 1.4):
			continue
		var v_idx: int = _rng.randi_range(0, variants.size() - 1)
		var vinfo: Dictionary = variants[v_idx]
		var base_aabb: AABB = vinfo["aabb"] as AABB
		var base_h: float = maxf(0.05, base_aabb.size.y)
		var s: float = _rng.randf_range(0.68, 1.22) / base_h
		var y: float = _sample_height(x, z) - base_aabb.position.y * s - 0.06
		var yaw: float = _rng.randf_range(0.0, TAU)
		var basis := Basis.from_euler(Vector3(0.0, yaw, 0.0)).scaled(Vector3.ONE * s)
		per_variant[v_idx].append(Transform3D(basis, Vector3(x, y, z)))
		placed += 1

	_build_multimesh_nodes(group_node, variants, per_variant, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, 65.0, 8.0)


func _scatter_multimesh_grid(
	group_name: String,
	filenames: Array[String],
	total_count: int,
	min_r: float,
	max_r: float,
	min_height: float,
	max_height: float,
	vis_end: float,
	tile_size: float,
	vis_margin: float
) -> void:
	var group_node := Node3D.new()
	group_node.name = group_name
	add_child(group_node)

	var variants: Array[Dictionary] = _load_mesh_variants(filenames, false, false)
	if variants.is_empty():
		return
	var tiles: Dictionary = {}

	var placed := 0
	var attempts := 0
	while placed < total_count and attempts < total_count * 8:
		attempts += 1
		var ang: float = _rng.randf_range(0.0, TAU)
		var rad: float = sqrt(_rng.randf_range(0.0, 1.0)) * (max_r - min_r) + min_r
		var x: float = cos(ang) * rad
		var z: float = sin(ang) * rad
		if absf(x) > PLAY_BOUND - 2.0 or absf(z) > PLAY_BOUND - 2.0:
			continue
		var p := Vector2(x, z)
		if p.distance_to(CAMP_POS) < 6.4:
			continue
		if _is_inside_airliner_footprint(p, 1.4):
			continue
		if p.distance_to(NOSE_POS) < 5.5:
			continue

		var v_idx: int = _rng.randi_range(0, variants.size() - 1)
		var vinfo: Dictionary = variants[v_idx]
		var base_aabb: AABB = vinfo["aabb"] as AABB
		var base_h: float = maxf(0.05, base_aabb.size.y)
		var s: float = _rng.randf_range(min_height, max_height) / base_h
		var y: float = _sample_height(x, z) - base_aabb.position.y * s - 0.04
		var yaw: float = _rng.randf_range(0.0, TAU)
		var basis := Basis.from_euler(Vector3(0.0, yaw, 0.0)).scaled(Vector3.ONE * s)

		var tkey: Vector2i = _tile_key_for_xz(x, z, tile_size)
		if not tiles.has(tkey):
			var empty_arr: Array[Array] = []
			for _v in range(variants.size()):
				empty_arr.append([])
			tiles[tkey] = empty_arr
		var bucket: Array = tiles[tkey] as Array
		(bucket[v_idx] as Array).append(Transform3D(basis, Vector3(x, y, z)))
		placed += 1

	_build_tiled_multimesh_nodes(
		group_node,
		variants,
		tiles,
		tile_size,
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		vis_end,
		vis_margin,
		false
	)


func _build_tiled_multimesh_nodes(
	group_node: Node3D,
	variants: Array[Dictionary],
	tiles: Dictionary,
	tile_size: float,
	shadow_mode: GeometryInstance3D.ShadowCastingSetting,
	vis_end: float,
	vis_margin: float,
	use_terrain_y: bool
) -> void:
	for key_var in tiles.keys():
		var tkey: Vector2i = key_var as Vector2i
		var center_xz: Vector2 = _tile_center_xz(tkey, tile_size)
		var cy: float = _sample_height(center_xz.x, center_xz.y) if use_terrain_y else 0.0
		var tile_origin := Vector3(center_xz.x, cy, center_xz.y)

		var tnode := Node3D.new()
		tnode.name = "T_%d_%d" % [tkey.x, tkey.y]
		tnode.position = tile_origin
		group_node.add_child(tnode)

		var bucket: Array = tiles[tkey] as Array
		var local_bucket: Array = []
		for v_idx in range(bucket.size()):
			var xforms: Array = bucket[v_idx] as Array
			var shifted: Array = []
			for i in range(xforms.size()):
				var xf: Transform3D = xforms[i] as Transform3D
				shifted.append(Transform3D(xf.basis, xf.origin - tile_origin))
			local_bucket.append(shifted)

		_build_multimesh_nodes(tnode, variants, local_bucket, shadow_mode, vis_end, vis_margin)


func _load_mesh_variants(
	filenames: Array[String],
	apply_bark_tex: bool,
	raise_pine_foliage: bool
) -> Array[Dictionary]:
	var variants: Array[Dictionary] = []
	for fn in filenames:
		var lift_ratio: float = 0.0
		if raise_pine_foliage and (fn == "PineTree_1.glb" or fn == "PineTree_2.glb" or fn == "PineTree_3.glb"):
			lift_ratio = 0.25
		var is_birch: bool = (fn == "BirchTree_1.glb")
		var entries: Array[Dictionary] = GlbMeshUtils.extract_all_mesh_instances(
			NATURE_DIR + fn,
			0.88,
			0.14,
			_bark_diff if apply_bark_tex else null,
			_bark_norm if apply_bark_tex else null,
			lift_ratio,
			is_birch
		)
		if entries.is_empty():
			continue
		variants.append({
			"name": fn.get_basename(),
			"entries": entries,
			"aabb": entries[0]["aabb"] as AABB,
		})
	return variants


func _build_multimesh_nodes(
	parent_node: Node3D,
	variants: Array[Dictionary],
	per_variant: Array,
	shadow_mode: GeometryInstance3D.ShadowCastingSetting,
	vis_end: float,
	vis_margin: float = 10.0
) -> void:
	for v_idx in range(variants.size()):
		var xforms: Array = per_variant[v_idx] as Array
		if xforms.is_empty():
			continue
		var vinfo: Dictionary = variants[v_idx]
		var entries: Array = vinfo["entries"] as Array
		for e_idx in range(entries.size()):
			var entry: Dictionary = entries[e_idx] as Dictionary
			var mesh: Mesh = entry["mesh"] as Mesh
			var local_xf: Transform3D = entry["local_transform"] as Transform3D

			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = mesh
			mm.instance_count = xforms.size()
			for i in range(xforms.size()):
				var inst_xf: Transform3D = xforms[i] as Transform3D
				mm.set_instance_transform(i, inst_xf * local_xf)

			var mmi := MultiMeshInstance3D.new()
			mmi.name = "%s_%d" % [str(vinfo["name"]), e_idx]
			mmi.multimesh = mm
			mmi.cast_shadow = shadow_mode
			mmi.visibility_range_end = vis_end
			mmi.visibility_range_end_margin = vis_margin
			parent_node.add_child(mmi)


func _spawn_player_and_hud() -> void:
	var player_scene: PackedScene = load("res://scenes/player/player.tscn") as PackedScene
	_player = player_scene.instantiate() as PlayerController
	var spawn_x := 0.0
	var spawn_z := 9.5
	_player.position = Vector3(spawn_x, _sample_height(spawn_x, spawn_z) + 0.12, spawn_z)
	add_child(_player)

	var hud_scene: PackedScene = load("res://scenes/ui/mobile_hud.tscn") as PackedScene
	_hud = hud_scene.instantiate() as MobileHUD
	add_child(_hud)
	_hud.bind_player(_player, AIRLINER_POS, CAMP_POS)
	_hud.lighting_mood_cycle_requested.connect(_cycle_mood)
	_hud.show_toast("v0.1.10-phase1-gold: Faz 1 final kilidi — FPS kollar, gerçek çömelme, TPS balta/fener, uçak çarpışma/duman & debounce.")
