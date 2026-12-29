extends Node3D
## Phase 1 Forest Test Arena (160m x 160m).
## Uses real CC0 assets: Kenney Nature Kit (MultiMesh), Kenney Survival Kit,
## Mint Commercial Airliner, Poly Haven 1K forest_leaves_02 PBR, and Kenney Mini Character TPS rig.

const ARENA_SIZE := 160.0
const GRID_RES := 64
const HALF_SIZE := ARENA_SIZE * 0.5
const PLAY_BOUND := 74.0

const NATURE_DIR := "res://assets/models/nature/kenney_nature/"
const SURVIVAL_DIR := "res://assets/models/weapons_loot/kenney_survival/"
const AIRLINER_PATH := "res://assets/models/pois/commercial_airliner.glb"
const TEX_DIFF := "res://assets/textures/polyhaven/forest_leaves_02_diffuse_1k.jpg"
const TEX_NORM := "res://assets/textures/polyhaven/forest_leaves_02_nor_gl_1k.jpg"
const TEX_ROUGH := "res://assets/textures/polyhaven/forest_leaves_02_rough_1k.jpg"

const AIRLINER_POS := Vector2(0.0, -20.0)
const CAMP_POS := Vector2(-8.0, -5.0)

var _noise: FastNoiseLite
var _rng := RandomNumberGenerator.new()
var _sun: DirectionalLight3D
var _env: Environment
var _sky_mat: ProceduralSkyMaterial
var _player: PlayerController
var _hud: MobileHUD
var _is_night: bool = false
var _static_colliders: StaticBody3D


func _ready() -> void:
	_noise = FastNoiseLite.new()
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_noise.seed = 1337
	_noise.frequency = 0.018
	_rng.seed = 4242

	_setup_lighting()
	_build_terrain()
	_build_boundaries()

	_static_colliders = StaticBody3D.new()
	_static_colliders.name = "ForestColliders"
	_static_colliders.collision_layer = 1
	_static_colliders.collision_mask = 0
	add_child(_static_colliders)

	_place_airliner()
	_place_survival_camp()
	_populate_forest_multimesh()
	_spawn_player_and_hud()
	_apply_day_night(false)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.is_pressed() and not event.is_echo():
		var k: InputEventKey = event as InputEventKey
		if k.keycode == KEY_N:
			_apply_day_night(not _is_night)


func _sample_height(x: float, z: float) -> float:
	var dist_center: float = Vector2(x, z).length()
	var n: float = _noise.get_noise_2d(x, z) * 0.5 + 0.5  # 0..1
	var h: float = n * 4.4

	# Flatten central crash-site & camp clearing
	var flat_t: float = clampf((dist_center - 14.0) / 14.0, 0.0, 1.0)
	flat_t = flat_t * flat_t * (3.0 - 2.0 * flat_t)
	h *= flat_t

	# Gentle outer forest ridge
	if dist_center > 64.0:
		var rim: float = clampf((dist_center - 64.0) / 16.0, 0.0, 1.0)
		h += rim * rim * 6.5
	return h


func _setup_lighting() -> void:
	_sky_mat = ProceduralSkyMaterial.new()
	var sky := Sky.new()
	sky.sky_material = _sky_mat

	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	_env.sky = sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.fog_enabled = true
	_env.fog_density = 0.0085
	_env.fog_aerial_perspective = 0.35

	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = _env
	add_child(world_env)

	_sun = DirectionalLight3D.new()
	_sun.name = "SunLight"
	_sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = 110.0
	add_child(_sun)


func _apply_day_night(night: bool) -> void:
	_is_night = night
	if night:
		_sky_mat.sky_top_color = Color(0.02, 0.04, 0.09)
		_sky_mat.sky_horizon_color = Color(0.05, 0.08, 0.14)
		_sky_mat.ground_bottom_color = Color(0.01, 0.02, 0.02)
		_sky_mat.ground_horizon_color = Color(0.03, 0.05, 0.07)
		_sun.rotation_degrees = Vector3(-52.0, 145.0, 0.0)
		_sun.light_color = Color(0.45, 0.58, 0.85)
		_sun.light_energy = 0.24
		_env.ambient_light_energy = 0.18
		_env.fog_light_color = Color(0.04, 0.06, 0.10)
		_env.fog_density = 0.016
	else:
		_sky_mat.sky_top_color = Color(0.24, 0.39, 0.56)
		_sky_mat.sky_horizon_color = Color(0.68, 0.64, 0.56)
		_sky_mat.ground_bottom_color = Color(0.09, 0.12, 0.08)
		_sky_mat.ground_horizon_color = Color(0.38, 0.42, 0.36)
		_sun.rotation_degrees = Vector3(-34.0, -40.0, 0.0)
		_sun.light_color = Color(1.0, 0.91, 0.76)
		_sun.light_energy = 1.25
		_env.ambient_light_energy = 0.65
		_env.fog_light_color = Color(0.54, 0.56, 0.52)
		_env.fog_density = 0.0075

	if _hud != null:
		_hud.set_night_state(night)


func _build_terrain() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var step: float = ARENA_SIZE / float(GRID_RES)
	var uv_scale: float = 24.0 / float(GRID_RES)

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

			var uv00 := Vector2(float(ix) * uv_scale, float(iz) * uv_scale)
			var uv10 := Vector2(float(ix + 1) * uv_scale, float(iz) * uv_scale)
			var uv01 := Vector2(float(ix) * uv_scale, float(iz + 1) * uv_scale)
			var uv11 := Vector2(float(ix + 1) * uv_scale, float(iz + 1) * uv_scale)

			# Clockwise winding viewed from +Y for upward normals
			st.set_uv(uv00); st.add_vertex(v00)
			st.set_uv(uv10); st.add_vertex(v10)
			st.set_uv(uv01); st.add_vertex(v01)

			st.set_uv(uv10); st.add_vertex(v10)
			st.set_uv(uv11); st.add_vertex(v11)
			st.set_uv(uv01); st.add_vertex(v01)

	st.generate_normals()
	var mesh: ArrayMesh = st.commit()

	var mat := StandardMaterial3D.new()
	if ResourceLoader.exists(TEX_DIFF):
		mat.albedo_texture = load(TEX_DIFF) as Texture2D
	else:
		mat.albedo_color = Color(0.20, 0.27, 0.17)
	if ResourceLoader.exists(TEX_NORM):
		mat.normal_enabled = true
		mat.normal_texture = load(TEX_NORM) as Texture2D
		mat.normal_scale = 0.85
	if ResourceLoader.exists(TEX_ROUGH):
		mat.roughness_texture = load(TEX_ROUGH) as Texture2D
	mat.roughness = 0.96

	var terrain_inst := MeshInstance3D.new()
	terrain_inst.name = "ForestTerrain"
	terrain_inst.mesh = mesh
	terrain_inst.material_override = mat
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
		{"pos": Vector3(0.0, 10.0, -PLAY_BOUND), "size": Vector3(ARENA_SIZE, 24.0, 2.0)},
		{"pos": Vector3(0.0, 10.0, PLAY_BOUND), "size": Vector3(ARENA_SIZE, 24.0, 2.0)},
		{"pos": Vector3(-PLAY_BOUND, 10.0, 0.0), "size": Vector3(2.0, 24.0, ARENA_SIZE)},
		{"pos": Vector3(PLAY_BOUND, 10.0, 0.0), "size": Vector3(2.0, 24.0, ARENA_SIZE)},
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
	holder.position = Vector3(AIRLINER_POS.x, ground_y + 4.8, AIRLINER_POS.y)
	holder.rotation_degrees = Vector3(4.0, 118.0, -7.0)
	add_child(holder)

	GlbMeshUtils.normalize_max_extent(plane_root, 30.0, false)
	holder.add_child(plane_root)

	# Simplified fuselage + wing colliders aligned with lower fuselage AABB
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	holder.add_child(body)

	var fuse_col := CollisionShape3D.new()
	var fuse_box := BoxShape3D.new()
	fuse_box.size = Vector3(4.2, 4.4, 27.5)
	fuse_col.shape = fuse_box
	fuse_col.position = Vector3(0.0, -2.5, 0.0)
	body.add_child(fuse_col)

	var wing_col := CollisionShape3D.new()
	var wing_box := BoxShape3D.new()
	wing_box.size = Vector3(26.0, 1.4, 4.8)
	wing_col.shape = wing_box
	wing_col.position = Vector3(0.0, -3.4, -1.5)
	body.add_child(wing_col)

	# Interactive emergency kit beside nose
	var kit_pos := Vector3(5.5, _sample_height(5.5, -13.5), -13.5)
	_place_interactable_survival_prop(
		"box-large-open.glb",
		kit_pos,
		4.0,
		Vector3(0.0, 28.0, 0.0),
		"Acil Durum Sandığını İncele",
		"Bandaj (x2), konserve ve pil bulundu (Faz 3 envanterine bağlanacak).",
		Vector3(1.1, 1.1, 1.8)
	)


func _place_survival_camp() -> void:
	var cy: float = _sample_height(CAMP_POS.x, CAMP_POS.y)

	# Tent
	_place_static_survival_prop("tent-canvas.glb", Vector3(CAMP_POS.x - 3.6, cy, CAMP_POS.y - 1.2), 4.6, Vector3(0.0, 35.0, 0.0), Vector3(2.5, 2.2, 2.5))
	# Supply crates, barrel, workbench, bucket, spare axe
	_place_interactable_survival_prop(
		"chest.glb",
		Vector3(CAMP_POS.x + 2.4, cy, CAMP_POS.y - 1.6),
		4.2,
		Vector3(0.0, -24.0, 0.0),
		"Kamp Sandığını Aç",
		"Temel hayatta kalma malzemeleri hazır (Faz 3 crafting).",
		Vector3(1.2, 1.0, 1.6)
	)
	_place_static_survival_prop("workbench-anvil.glb", Vector3(CAMP_POS.x - 1.0, cy, CAMP_POS.y - 3.8), 4.0, Vector3(0.0, 12.0, 0.0), Vector3(1.4, 1.2, 1.2))
	_place_static_survival_prop("barrel-open.glb", Vector3(CAMP_POS.x + 3.6, cy, CAMP_POS.y + 0.4), 3.8, Vector3.ZERO, Vector3(0.95, 1.3, 0.95))
	_place_static_survival_prop("box-large.glb", Vector3(CAMP_POS.x + 2.2, cy, CAMP_POS.y + 1.4), 3.6, Vector3(0.0, 18.0, 0.0), Vector3(1.0, 1.0, 1.8))
	_place_static_survival_prop("bucket.glb", Vector3(CAMP_POS.x - 1.6, cy, CAMP_POS.y + 1.8), 3.4, Vector3.ZERO, Vector3.ZERO)
	_place_static_survival_prop("tool-axe.glb", Vector3(CAMP_POS.x - 0.8, cy + 0.52, CAMP_POS.y - 3.5), 3.6, Vector3(85.0, 35.0, 0.0), Vector3.ZERO)

	# Interactive Campfire with warm flickering OmniLight3D (shadow_enabled=false for mobile FPS)
	var fire_pos := Vector3(CAMP_POS.x, cy, CAMP_POS.y)
	var pit: Node3D = GlbMeshUtils.load_scene(SURVIVAL_DIR + "campfire-pit.glb")
	if pit != null:
		pit.scale = Vector3.ONE * 4.4
		pit.position = fire_pos
		add_child(pit)
	var stand: Node3D = GlbMeshUtils.load_scene(SURVIVAL_DIR + "campfire-fishing-stand.glb")
	if stand != null:
		stand.scale = Vector3.ONE * 4.2
		stand.position = fire_pos + Vector3(0.0, 0.05, 0.0)
		stand.rotation_degrees = Vector3(0.0, 22.0, 0.0)
		add_child(stand)

	var fire_light := OmniLight3D.new()
	fire_light.name = "CampfireLight"
	fire_light.position = fire_pos + Vector3(0.0, 1.05, 0.0)
	fire_light.light_color = Color(1.0, 0.58, 0.24)
	fire_light.light_energy = 4.5
	fire_light.omni_range = 16.0
	fire_light.omni_attenuation = 1.25
	fire_light.shadow_enabled = false
	add_child(fire_light)

	var fire_area := InteractableProp.new()
	fire_area.name = "CampfireInteract"
	fire_area.collision_layer = 4  # layer 3 interactable
	fire_area.collision_mask = 0
	fire_area.position = fire_pos + Vector3(0.0, 0.6, 0.0)
	var fire_cs := CollisionShape3D.new()
	var fire_sph := SphereShape3D.new()
	fire_sph.radius = 1.15
	fire_cs.shape = fire_sph
	fire_area.add_child(fire_cs)
	add_child(fire_area)
	fire_area.setup_campfire(fire_light, true)


func _place_static_survival_prop(
	filename: String,
	pos: Vector3,
	uniform_scale: float,
	rot_deg: Vector3,
	col_size: Vector3
) -> void:
	var model: Node3D = GlbMeshUtils.load_scene(SURVIVAL_DIR + filename)
	if model == null:
		return
	model.scale = Vector3.ONE * uniform_scale
	model.position = pos
	model.rotation_degrees = rot_deg
	add_child(model)

	if col_size != Vector3.ZERO:
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = col_size
		cs.shape = box
		cs.position = pos + Vector3(0.0, col_size.y * 0.5, 0.0)
		cs.rotation_degrees = rot_deg
		_static_colliders.add_child(cs)


func _place_interactable_survival_prop(
	filename: String,
	pos: Vector3,
	uniform_scale: float,
	rot_deg: Vector3,
	prompt: String,
	msg: String,
	col_size: Vector3
) -> void:
	_place_static_survival_prop(filename, pos, uniform_scale, rot_deg, col_size)

	var area := InteractableProp.new()
	area.prompt_text = prompt
	area.interact_message = msg
	area.collision_layer = 4
	area.collision_mask = 0
	area.position = pos + Vector3(0.0, maxf(0.55, col_size.y * 0.5), 0.0)
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(maxf(1.2, col_size.x + 0.35), maxf(1.1, col_size.y + 0.3), maxf(1.2, col_size.z + 0.35))
	cs.shape = box
	area.add_child(cs)
	add_child(area)


func _is_clear_spot(x: float, z: float, min_center_r: float) -> bool:
	var p := Vector2(x, z)
	if p.length() < min_center_r:
		return false
	if p.distance_to(AIRLINER_POS) < 16.5:
		return false
	if p.distance_to(CAMP_POS) < 8.5:
		return false
	return true


func _populate_forest_multimesh() -> void:
	var tree_variants: Array[String] = [
		"tree_pineDefaultA.glb",
		"tree_pineDefaultB.glb",
		"tree_pineGroundA.glb",
		"tree_oak.glb",
		"tree_detailed.glb",
		"tree_default.glb",
	]
	_scatter_multimesh_group(
		"Trees",
		tree_variants,
		132,
		14.0,
		70.0,
		5.4,
		8.6,
		155.0,
		GeometryInstance3D.SHADOW_CASTING_SETTING_ON,
		0.45
	)

	var rock_variants: Array[String] = [
		"rock_largeA.glb",
		"rock_largeB.glb",
		"rock_tallA.glb",
		"rock_smallA.glb",
	]
	_scatter_multimesh_group(
		"Rocks",
		rock_variants,
		56,
		12.5,
		69.0,
		1.5,
		3.2,
		120.0,
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		0.0
	)

	var log_variants: Array[String] = [
		"stump_old.glb",
		"log_large.glb",
		"log_stack.glb",
		"log.glb",
	]
	_scatter_multimesh_group(
		"LogsAndStumps",
		log_variants,
		26,
		11.5,
		62.0,
		2.0,
		3.4,
		85.0,
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		0.0
	)

	var flora_variants: Array[String] = [
		"grass_large.glb",
		"grass.glb",
		"plant_bush.glb",
		"plant_bushDetailed.glb",
		"mushroom_red.glb",
	]
	_scatter_multimesh_group(
		"Undergrowth",
		flora_variants,
		260,
		6.5,
		66.0,
		1.6,
		2.9,
		62.0,
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
		0.0
	)


func _scatter_multimesh_group(
	group_name: String,
	filenames: Array[String],
	total_count: int,
	min_r: float,
	max_r: float,
	min_scale: float,
	max_scale: float,
	vis_end: float,
	shadow_mode: GeometryInstance3D.ShadowCastingSetting,
	trunk_collider_radius: float
) -> void:
	var group_node := Node3D.new()
	group_node.name = group_name
	add_child(group_node)

	var per_variant: Array[Array] = []
	for _i in range(filenames.size()):
		per_variant.append([])

	var placed := 0
	var attempts := 0
	while placed < total_count and attempts < total_count * 6:
		attempts += 1
		var ang: float = _rng.randf_range(0.0, TAU)
		var rad: float = sqrt(_rng.randf()) * (max_r - min_r) + min_r
		var x: float = cos(ang) * rad
		var z: float = sin(ang) * rad
		if absf(x) > PLAY_BOUND - 3.0 or absf(z) > PLAY_BOUND - 3.0:
			continue
		if not _is_clear_spot(x, z, min_r):
			continue

		var y: float = _sample_height(x, z) - 0.06
		var s: float = _rng.randf_range(min_scale, max_scale)
		var yaw: float = _rng.randf_range(0.0, TAU)
		var basis := Basis.from_euler(Vector3(0.0, yaw, 0.0)).scaled(Vector3.ONE * s)
		var xf := Transform3D(basis, Vector3(x, y, z))
		var v_idx: int = _rng.randi_range(0, filenames.size() - 1)
		per_variant[v_idx].append(xf)

		if trunk_collider_radius > 0.0:
			var cs := CollisionShape3D.new()
			var cyl := CylinderShape3D.new()
			cyl.radius = trunk_collider_radius
			cyl.height = 5.5
			cs.shape = cyl
			cs.position = Vector3(x, y + 2.75, z)
			_static_colliders.add_child(cs)
		placed += 1

	for v_idx in range(filenames.size()):
		var xforms: Array = per_variant[v_idx]
		if xforms.is_empty():
			continue
		var mesh_entries: Array[Dictionary] = GlbMeshUtils.extract_all_mesh_instances(NATURE_DIR + filenames[v_idx])
		for entry_idx in range(mesh_entries.size()):
			var entry: Dictionary = mesh_entries[entry_idx]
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
			mmi.name = "%s_%d" % [filenames[v_idx].get_basename(), entry_idx]
			mmi.multimesh = mm
			mmi.cast_shadow = shadow_mode
			mmi.visibility_range_end = vis_end
			mmi.visibility_range_end_margin = 14.0
			mmi.material_override = entry.get("material_override", null) as Material
			group_node.add_child(mmi)


func _spawn_player_and_hud() -> void:
	var player_scene: PackedScene = load("res://scenes/player/player.tscn") as PackedScene
	_player = player_scene.instantiate() as PlayerController
	var spawn_x := 0.0
	var spawn_z := 8.5
	_player.position = Vector3(spawn_x, _sample_height(spawn_x, spawn_z) + 0.12, spawn_z)
	add_child(_player)

	var hud_scene: PackedScene = load("res://scenes/ui/mobile_hud.tscn") as PackedScene
	_hud = hud_scene.instantiate() as MobileHUD
	add_child(_hud)
	_hud.bind_player(_player)
	_hud.day_night_toggle_requested.connect(func() -> void: _apply_day_night(not _is_night))
	_hud.show_toast("Faz 1 Orman Testi: Sol joystick yürü, sağ ekran bak, Fener/Gece ile test et.")
