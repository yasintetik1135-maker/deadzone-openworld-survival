extends Node3D
## Phase 1.6 Forest Test Arena (240m x 240m, playable ±74m + forested horizon ridges).
## Fixes: triplanar 1K leafy_grass ground & bark_brown_02 tree bark, zero rock-tree clipping
## via spatial obstacle registry, Layer 6 pine-canopy camera blockers, dirty weathered airliner
## with dual smoke plumes, raycast-aligned flat camp props, and dense 40-50m undergrowth.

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
	var gy: float = _raycast_terrain_y(x, z)
	node.position = Vector3(x, gy - bounds.position.y - sink, z)


func _build_soft_puff_texture() -> GradientTexture2D:
	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color(1.0, 1.0, 1.0, 0.72), Color(1.0, 1.0, 1.0, 0.0)])
	grad.offsets = PackedFloat32Array([0.0, 1.0])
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
	_sun.directional_shadow_blend_splits = true
	_sun.directional_shadow_max_distance = 95.0
	_sun.shadow_bias = 0.04
	_sun.shadow_normal_bias = 1.6
	_sun.shadow_blur = 1.6
	_sun.shadow_opacity = 0.76
	add_child(_sun)


func _apply_mood(mood: int) -> void:
	_mood = mood
	var label := "Gündüz"
	var highlighted := false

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
		label = "Gece"
		highlighted = true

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
	holder.position = Vector3(AIRLINER_POS.x, ground_y + 3.65, AIRLINER_POS.y)
	holder.rotation_degrees = Vector3(4.2, AIRLINER_YAW_DEG, -14.0)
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

	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	holder.add_child(body)

	var fuse_col := CollisionShape3D.new()
	var fuse_box := BoxShape3D.new()
	fuse_box.size = Vector3(4.2, 4.4, 27.0)
	fuse_col.shape = fuse_box
	fuse_col.position = Vector3(0.0, -2.3, 0.0)
	body.add_child(fuse_col)

	var wing_col := CollisionShape3D.new()
	var wing_box := BoxShape3D.new()
	wing_box.size = Vector3(26.0, 1.4, 4.8)
	wing_col.shape = wing_box
	wing_col.position = Vector3(0.0, -3.2, -1.5)
	body.add_child(wing_col)

	# Impact berm rocks, knocked-over stump, and debris logs around nose & wingtip
	var nose_y: float = _sample_height(NOSE_POS.x, NOSE_POS.y)
	var debris_rocks: Array[Dictionary] = [
		{"f": "Rock_Moss_1.glb", "off": Vector2(-2.2, 1.8), "h": 1.75, "yaw": 24.0},
		{"f": "Rock_1.glb", "off": Vector2(2.6, 1.1), "h": 2.0, "yaw": 110.0},
		{"f": "Rock_Moss_3.glb", "off": Vector2(0.8, -2.5), "h": 1.5, "yaw": -40.0},
		{"f": "Rock_3.glb", "off": Vector2(-3.2, -0.7), "h": 1.35, "yaw": 75.0},
		{"f": "Rock_Moss_1.glb", "off": Vector2(-11.0, 7.5), "h": 1.55, "yaw": 140.0},
	]
	for d in debris_rocks:
		var m: Node3D = GlbMeshUtils.load_scene(NATURE_DIR + str(d["f"]))
		if m != null:
			GlbMeshUtils.normalize_height(m, float(d["h"]), false)
			GlbMeshUtils.apply_stylized_matte_pass(m, 0.88, 0.05, 0.14)
			var off: Vector2 = d["off"] as Vector2
			m.rotation_degrees = Vector3(0.0, float(d["yaw"]), 0.0)
			_snap_to_ground_exact(m, NOSE_POS.x + off.x, NOSE_POS.y + off.y, 0.25)
			add_child(m)

	var debris_stump: Node3D = GlbMeshUtils.load_scene(NATURE_DIR + "TreeStump_Moss.glb")
	if debris_stump != null:
		GlbMeshUtils.normalize_height(debris_stump, 0.95, false)
		GlbMeshUtils.apply_stylized_matte_pass(debris_stump, 0.90, 0.04, 0.12)
		debris_stump.rotation_degrees = Vector3(0.0, 18.0, 0.0)
		_snap_to_ground_exact(debris_stump, NOSE_POS.x - 4.4, NOSE_POS.y + 4.0, 0.10)
		add_child(debris_stump)

	var debris_log: Node3D = GlbMeshUtils.load_scene(SURVIVAL_DIR + "WoodLog.glb")
	if debris_log != null:
		GlbMeshUtils.normalize_max_extent(debris_log, 3.6, false)
		GlbMeshUtils.apply_stylized_matte_pass(debris_log, 0.88, 0.05, 0.12)
		debris_log.rotation_degrees = Vector3(0.0, 52.0, 0.0)
		_snap_to_ground_exact(debris_log, NOSE_POS.x - 2.6, NOSE_POS.y + 3.2, 0.08)
		add_child(debris_log)

	# Dual rising dark smoke plumes (thick plume at buried nose + lighter engine smoke near wing)
	var nose_smoke := _create_smoke_particles(
		20,
		4.6,
		Color(0.14, 0.14, 0.16, 0.56),
		Vector3(NOSE_POS.x - 1.1, nose_y + 1.0, NOSE_POS.y + 0.5),
		2.8
	)
	nose_smoke.name = "AirlinerNoseSmoke"
	add_child(nose_smoke)

	var engine_smoke := _create_smoke_particles(
		14,
		3.8,
		Color(0.28, 0.29, 0.32, 0.38),
		Vector3(AIRLINER_POS.x - 4.2, ground_y + 1.5, AIRLINER_POS.y + 3.8),
		2.0
	)
	engine_smoke.name = "AirlinerEngineSmoke"
	add_child(engine_smoke)

	# Ground-aligned emergency supply drop beside fuselage
	_place_survival_prop(
		"FirstAidKit.glb",
		5.2,
		-12.8,
		0.48,
		22.0,
		0.01,
		"Acil İlk Yardım Çantasını İncele",
		"Bandaj (x2) ve antiseptik bulundu (Faz 3 envanterine bağlanacak)."
	)
	_place_survival_prop("Backpack.glb", 4.3, -12.3, 0.78, -32.0, 0.02, "Sırt Çantasını İncele", "Pil, su ve işaret fişeği tespit edildi.")
	_place_survival_prop("GasCan.glb", 6.1, -12.2, 0.58, 12.0, 0.015, "", "")


func _create_smoke_particles(
	amount: int,
	lifetime: float,
	tint: Color,
	world_pos: Vector3,
	quad_size: float
) -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.amount = amount
	particles.lifetime = lifetime
	particles.position = world_pos
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var proc := ParticleProcessMaterial.new()
	proc.direction = Vector3(0.18, 1.0, 0.08)
	proc.spread = 16.0
	proc.initial_velocity_min = 1.4
	proc.initial_velocity_max = 2.6
	proc.gravity = Vector3(0.2, 0.35, 0.0)
	proc.scale_min = 0.65
	proc.scale_max = 1.85

	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([
		Color(tint.r, tint.g, tint.b, 0.0),
		Color(tint.r, tint.g, tint.b, tint.a),
		Color(tint.r * 1.15, tint.g * 1.15, tint.b * 1.15, 0.0),
	])
	ramp.offsets = PackedFloat32Array([0.0, 0.25, 1.0])
	var ramp_tex := GradientTexture1D.new()
	ramp_tex.gradient = ramp
	proc.color_ramp = ramp_tex
	particles.process_material = proc

	var quad := QuadMesh.new()
	quad.size = Vector2(quad_size, quad_size)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _smoke_tex
	quad.material = mat
	particles.draw_pass_1 = quad
	return particles


func _place_survival_camp() -> void:
	# Entire camp clearing is flattened to y=0.0 and every prop uses exact post-transform grounding
	_place_survival_prop("Tent.glb", CAMP_POS.x - 4.0, CAMP_POS.y - 1.6, 2.35, 34.0, 0.02, "", "")
	_place_survival_prop("Backpack.glb", CAMP_POS.x - 2.3, CAMP_POS.y + 0.6, 0.72, -48.0, 0.015, "", "")
	_place_survival_prop("PropaneTank.glb", CAMP_POS.x + 2.8, CAMP_POS.y - 1.4, 0.92, 18.0, 0.015, "", "")
	_place_survival_prop("GasCan.glb", CAMP_POS.x + 3.5, CAMP_POS.y - 0.6, 0.56, -24.0, 0.01, "", "")
	_place_survival_prop("WaterBottle_1.glb", CAMP_POS.x - 1.2, CAMP_POS.y + 1.5, 0.36, 0.0, 0.005, "", "")
	_place_survival_prop("Can_Closed.glb", CAMP_POS.x - 0.7, CAMP_POS.y + 1.7, 0.22, 15.0, 0.005, "", "")
	_place_survival_prop("Shovel.glb", CAMP_POS.x - 2.8, CAMP_POS.y - 3.3, 1.32, 65.0, 0.04, "", "")
	_place_survival_prop(
		"Radio.glb",
		CAMP_POS.x + 2.2,
		CAMP_POS.y + 0.4,
		0.48,
		-30.0,
		0.01,
		"Telsizi Kontrol Et",
		"Statik cızırtı geliyor... Kuzeydeki askeri frekanstan zayıf sinyal var."
	)
	_place_survival_prop(
		"FirstAidKit.glb",
		CAMP_POS.x + 2.0,
		CAMP_POS.y + 1.2,
		0.44,
		14.0,
		0.01,
		"İlk Yardım Çantasını İncele",
		"Kamp ilk yardım seti hazır."
	)

	_place_survival_prop("WoodLog.glb", CAMP_POS.x + 0.3, CAMP_POS.y - 2.3, 2.1, 14.0, 0.04, "", "", true)
	_place_survival_prop("WoodLog.glb", CAMP_POS.x - 2.1, CAMP_POS.y + 0.1, 1.9, 106.0, 0.04, "", "", true)

	var fire_x: float = CAMP_POS.x
	var fire_z: float = CAMP_POS.y
	var fire_y: float = _raycast_terrain_y(fire_x, fire_z)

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
		10,
		2.8,
		Color(0.55, 0.56, 0.60, 0.28),
		Vector3(fire_x, fire_y + 1.15, fire_z),
		0.95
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


func _place_survival_prop(
	filename: String,
	x: float,
	z: float,
	target_size: float,
	yaw_deg: float,
	sink: float,
	prompt: String,
	msg: String,
	use_max_extent: bool = false
) -> void:
	var model: Node3D = GlbMeshUtils.load_scene(SURVIVAL_DIR + filename)
	if model == null:
		return
	if use_max_extent:
		GlbMeshUtils.normalize_max_extent(model, target_size, false)
	else:
		GlbMeshUtils.normalize_height(model, target_size, false)
	GlbMeshUtils.apply_stylized_matte_pass(model, 0.84, 0.14, 0.16)
	model.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	_snap_to_ground_exact(model, x, z, sink)
	add_child(model)

	if target_size >= 0.9:
		var bounds: AABB = GlbMeshUtils.compute_world_bounds_after_transform(model)
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(maxf(0.4, bounds.size.x * 0.85), maxf(0.5, bounds.size.y * 0.9), maxf(0.4, bounds.size.z * 0.85))
		cs.shape = box
		cs.position = Vector3(x, _raycast_terrain_y(x, z) + box.size.y * 0.5, z)
		_static_colliders.add_child(cs)

	if not prompt.is_empty():
		var area := InteractableProp.new()
		area.prompt_text = prompt
		area.interact_message = msg
		area.collision_layer = 4
		area.collision_mask = 0
		area.position = Vector3(x, _raycast_terrain_y(x, z) + maxf(0.45, target_size * 0.5), z)
		var acs := CollisionShape3D.new()
		var sph := SphereShape3D.new()
		sph.radius = maxf(0.75, target_size * 0.7)
		acs.shape = sph
		area.add_child(acs)
		add_child(area)


func _populate_forest_multimesh() -> void:
	# Order matters: place ROCKS FIRST and register obstacle radii so TREES NEVER clip inside rocks!

	# 1) Boulders & rocks (120: mixed large boulders + small stones)
	var rock_variants: Array[String] = ["Rock_1.glb", "Rock_3.glb", "Rock_Moss_1.glb", "Rock_Moss_3.glb"]
	_scatter_rocks(rock_variants, 120, 8.5, 72.0)

	# 2) Playable-zone dense trees with triplanar bark, strict rock clearance, and Layer 6 pine-canopy camera blockers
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
	_scatter_trees(tree_variants, 148, 13.5, 71.0, 6.8, 11.8)

	# 3) Distant horizon ridge silhouette pines (r: 72..115m, shadowless, no colliders)
	var horizon_pines: Array[String] = ["PineTree_2.glb", "PineTree_4.glb"]
	_scatter_horizon_trees(horizon_pines, 86, 72.0, 115.0, 10.5, 15.5)

	# 4) Very dense 3D Grass Tufts around player (40-50m radius, 8-sector spatial culling for 50+ FPS!)
	var grass_variants: Array[String] = ["Grass.glb", "Grass_2.glb", "Grass_Short.glb"]
	_scatter_multimesh_sectors("Grass", grass_variants, 1400, 2.8, 50.0, 0.42, 0.84, 46.0)

	# 5) Ferns & woodland plants in 40-52m radius
	var plant_variants: Array[String] = ["Plant_1.glb", "Plant_2.glb", "Plant_3.glb"]
	_scatter_multimesh_sectors("FernsAndPlants", plant_variants, 360, 4.2, 52.0, 0.56, 1.04, 52.0)

	# 6) Bushes & berry bushes
	var bush_variants: Array[String] = ["Bush_1.glb", "Bush_2.glb", "BushBerries_1.glb"]
	_scatter_multimesh_sectors("Bushes", bush_variants, 170, 6.5, 68.0, 1.02, 1.78, 74.0)

	# 7) Tree stumps & mossy stumps (respect rock clearance)
	var stump_variants: Array[String] = ["TreeStump.glb", "TreeStump_Moss.glb"]
	_scatter_stumps(stump_variants, 52, 9.5, 66.0)


func _scatter_rocks(filenames: Array[String], total_count: int, min_r: float, max_r: float) -> void:
	var group_node := Node3D.new()
	group_node.name = "Rocks"
	add_child(group_node)

	var variants: Array[Dictionary] = _load_mesh_variants(filenames, false)
	var per_variant: Array[Array] = []
	for _i in range(variants.size()):
		per_variant.append([])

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
		if p.distance_to(AIRLINER_POS) < 16.0 or p.distance_to(NOSE_POS) < 8.5 or p.distance_to(CAMP_POS) < 8.2:
			continue

		var is_boulder: bool = placed < 58
		var target_h: float = _rng.randf_range(1.25, 2.35) if is_boulder else _rng.randf_range(0.32, 0.78)
		var v_idx: int = _rng.randi_range(0, variants.size() - 1)
		var vinfo: Dictionary = variants[v_idx]
		var base_aabb: AABB = vinfo["aabb"] as AABB
		var base_h: float = maxf(0.05, base_aabb.size.y)
		var s: float = target_h / base_h
		var horiz_rad: float = maxf(base_aabb.size.x, base_aabb.size.z) * s * 0.52

		if is_boulder and not _is_clear_of_obstacles(p, horiz_rad + 1.4):
			continue

		var y: float = _sample_height(x, z) - base_aabb.position.y * s - (0.14 if is_boulder else 0.05)
		var yaw: float = _rng.randf_range(0.0, TAU)
		var basis := Basis.from_euler(Vector3(0.0, yaw, 0.0)).scaled(Vector3.ONE * s)
		per_variant[v_idx].append(Transform3D(basis, Vector3(x, y, z)))

		if is_boulder:
			_register_obstacle(p, horiz_rad)
			var cs := CollisionShape3D.new()
			var sph := SphereShape3D.new()
			sph.radius = maxf(0.65, horiz_rad * 0.82)
			cs.shape = sph
			cs.position = Vector3(x, y + target_h * 0.40, z)
			_static_colliders.add_child(cs)
		placed += 1

	_build_multimesh_nodes(group_node, variants, per_variant, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, 118.0)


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

	var variants: Array[Dictionary] = _load_mesh_variants(filenames, true)
	var per_variant: Array[Array] = []
	for _i in range(variants.size()):
		per_variant.append([])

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
		# Strict rock/POI/camp clearance (2.6m buffer) + minimum tree-to-tree spacing (3.8m)
		if not _is_clear_of_obstacles(p, 2.6):
			continue
		if not _is_clear_of_trees(p, 3.8):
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
		per_variant[v_idx].append(Transform3D(basis, Vector3(x, y, z)))
		_placed_tree_positions.append(p)
		_register_obstacle(p, 0.95)

		# Solid trunk collider on Layer 1 (wider radius prevents walking inside low needles)
		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = 0.72
		cyl.height = 5.5
		cs.shape = cyl
		cs.position = Vector3(x, y + 2.75, z)
		_static_colliders.add_child(cs)

		# Camera-only blocker on Layer 6 so TPS SpringArm3D pulls clear of low pine canopies
		if "PineTree" in vname:
			var cam_cs := CollisionShape3D.new()
			var cam_sph := SphereShape3D.new()
			cam_sph.radius = 1.85
			cam_cs.shape = cam_sph
			cam_cs.position = Vector3(x, y + 2.75, z)
			_canopy_cam_blockers.add_child(cam_cs)

		placed += 1

	_build_multimesh_nodes(group_node, variants, per_variant, GeometryInstance3D.SHADOW_CASTING_SETTING_ON, 155.0)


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

	var variants: Array[Dictionary] = _load_mesh_variants(filenames, true)
	var per_variant: Array[Array] = []
	for _i in range(variants.size()):
		per_variant.append([])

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
		per_variant[v_idx].append(Transform3D(basis, Vector3(x, y, z)))

	_build_multimesh_nodes(group_node, variants, per_variant, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, 260.0)


func _scatter_stumps(filenames: Array[String], total_count: int, min_r: float, max_r: float) -> void:
	var group_node := Node3D.new()
	group_node.name = "Stumps"
	add_child(group_node)

	var variants: Array[Dictionary] = _load_mesh_variants(filenames, true)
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

	_build_multimesh_nodes(group_node, variants, per_variant, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, 84.0)


func _scatter_multimesh_sectors(
	group_name: String,
	filenames: Array[String],
	total_count: int,
	min_r: float,
	max_r: float,
	min_height: float,
	max_height: float,
	vis_end: float
) -> void:
	var group_node := Node3D.new()
	group_node.name = group_name
	add_child(group_node)

	var variants: Array[Dictionary] = _load_mesh_variants(filenames, false)
	# 8 radial pie sectors around origin for tight mobile frustum culling
	var sector_count := 8
	var sectors: Array[Array] = []
	for _s in range(sector_count):
		var arr: Array[Array] = []
		for _v in range(variants.size()):
			arr.append([])
		sectors.append(arr)

	var placed := 0
	var attempts := 0
	while placed < total_count and attempts < total_count * 6:
		attempts += 1
		var ang: float = _rng.randf_range(0.0, TAU)
		var rad: float = sqrt(_rng.randf_range(0.0, 1.0)) * (max_r - min_r) + min_r
		var x: float = cos(ang) * rad
		var z: float = sin(ang) * rad
		if absf(x) > PLAY_BOUND - 2.0 or absf(z) > PLAY_BOUND - 2.0:
			continue
		var p := Vector2(x, z)
		# Allow grass/ferns right around camp & airliner perimeter, keep bonfire & fuselage core clear
		if p.distance_to(CAMP_POS) < 2.6:
			continue
		if p.distance_to(AIRLINER_POS) < 5.6:
			continue

		var s_idx: int = clampi(int(ang / TAU * float(sector_count)), 0, sector_count - 1)
		var v_idx: int = _rng.randi_range(0, variants.size() - 1)
		var vinfo: Dictionary = variants[v_idx]
		var base_aabb: AABB = vinfo["aabb"] as AABB
		var base_h: float = maxf(0.05, base_aabb.size.y)
		var s: float = _rng.randf_range(min_height, max_height) / base_h
		var y: float = _sample_height(x, z) - base_aabb.position.y * s - 0.04
		var yaw: float = _rng.randf_range(0.0, TAU)
		var basis := Basis.from_euler(Vector3(0.0, yaw, 0.0)).scaled(Vector3.ONE * s)
		sectors[s_idx][v_idx].append(Transform3D(basis, Vector3(x, y, z)))
		placed += 1

	for s_idx in range(sector_count):
		var snode := Node3D.new()
		snode.name = "S%d" % s_idx
		group_node.add_child(snode)
		_build_multimesh_nodes(
			snode,
			variants,
			sectors[s_idx],
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
			vis_end
		)


func _load_mesh_variants(filenames: Array[String], apply_bark_tex: bool) -> Array[Dictionary]:
	var variants: Array[Dictionary] = []
	for fn in filenames:
		var entries: Array[Dictionary] = GlbMeshUtils.extract_all_mesh_instances(
			NATURE_DIR + fn,
			0.88,
			0.14,
			_bark_diff if apply_bark_tex else null,
			_bark_norm if apply_bark_tex else null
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
	vis_end: float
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
			mmi.visibility_range_end_margin = 14.0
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
	_hud.show_toast("v0.1.6-tps-polish: İnsan oranlı Adventurer, triplanar zemin/kabuk ve sık çim aktif.")
