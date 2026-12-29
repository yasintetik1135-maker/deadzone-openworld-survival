class_name GlbMeshUtils
extends RefCounted
## Shared helpers for loading GLBs, computing transformed AABBs,
## applying Stylized Atmospheric Survival matte/dirty passes (with optional PBR map clearing),
## applying lightweight 1-fetch world-space bark shader to tree trunks,
## lifting low pine foliage above FPS eye level, finding Skeleton3D nodes,
## and extracting MultiMeshInstance3D meshes.

const BARK_SHADER_PATH := "res://scripts/world/stylized_bark.gdshader"


static func load_scene(glb_path: String) -> Node3D:
	if not ResourceLoader.exists(glb_path):
		push_warning("GlbMeshUtils: Missing resource %s" % glb_path)
		return null
	var packed: PackedScene = load(glb_path) as PackedScene
	if packed == null:
		push_warning("GlbMeshUtils: Not a PackedScene %s" % glb_path)
		return null
	var instance: Node = packed.instantiate()
	if instance is Node3D:
		return instance as Node3D
	instance.queue_free()
	return null


static func compute_visual_aabb(root: Node3D) -> AABB:
	var result := AABB()
	var has_aabb := false
	var stack: Array[Dictionary] = [{"node": root, "xform": Transform3D.IDENTITY}]

	while not stack.is_empty():
		var item: Dictionary = stack.pop_back()
		var n: Node = item["node"] as Node
		var cur_xf: Transform3D = item["xform"] as Transform3D
		if n != root and n is Node3D:
			cur_xf = cur_xf * (n as Node3D).transform

		if n is MeshInstance3D:
			var mi: MeshInstance3D = n as MeshInstance3D
			if mi.mesh != null:
				var world_aabb: AABB = cur_xf * mi.mesh.get_aabb()
				if not has_aabb:
					result = world_aabb
					has_aabb = true
				else:
					result = result.merge(world_aabb)

		for child in n.get_children():
			stack.append({"node": child, "xform": cur_xf})

	if not has_aabb:
		return AABB(Vector3.ZERO, Vector3.ONE)
	return result


static func compute_world_bounds_after_transform(root: Node3D) -> AABB:
	var result := AABB()
	var has_aabb := false
	var stack: Array[Dictionary] = [{"node": root, "xform": root.transform}]

	while not stack.is_empty():
		var item: Dictionary = stack.pop_back()
		var n: Node = item["node"] as Node
		var cur_xf: Transform3D = item["xform"] as Transform3D
		if n != root and n is Node3D:
			cur_xf = cur_xf * (n as Node3D).transform

		if n is MeshInstance3D:
			var mi: MeshInstance3D = n as MeshInstance3D
			if mi.mesh != null:
				var world_aabb: AABB = cur_xf * mi.mesh.get_aabb()
				if not has_aabb:
					result = world_aabb
					has_aabb = true
				else:
					result = result.merge(world_aabb)

		for child in n.get_children():
			stack.append({"node": child, "xform": cur_xf})

	if not has_aabb:
		return AABB(Vector3.ZERO, Vector3.ONE)
	return result


static func get_visual_height(root: Node3D) -> float:
	return compute_visual_aabb(root).size.y


static func normalize_max_extent(root: Node3D, target_max_extent: float, ground_align: bool = false) -> AABB:
	var bounds: AABB = compute_visual_aabb(root)
	var max_dim: float = maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z))
	if max_dim > 0.0001:
		var s: float = target_max_extent / max_dim
		root.scale = Vector3.ONE * s
		if ground_align:
			root.position.y -= bounds.position.y * s
	return bounds


static func normalize_height(root: Node3D, target_height: float, ground_align: bool = true) -> AABB:
	var bounds: AABB = compute_visual_aabb(root)
	if bounds.size.y > 0.0001:
		var s: float = target_height / bounds.size.y
		root.scale = Vector3.ONE * s
		if ground_align:
			root.position.y -= bounds.position.y * s
	return bounds


static func clone_matte_material(
	src_mat: Material,
	min_roughness: float,
	metallic_cap: float,
	specular_val: float,
	tint: Color,
	clear_pbr_maps: bool = false
) -> Material:
	if not (src_mat is BaseMaterial3D):
		return src_mat
	var mat: BaseMaterial3D = src_mat.duplicate() as BaseMaterial3D
	if clear_pbr_maps:
		mat.roughness_texture = null
		mat.metallic_texture = null
	mat.roughness = maxf(mat.roughness, min_roughness)
	mat.metallic = minf(mat.metallic, metallic_cap)
	mat.metallic_specular = specular_val
	if tint != Color.WHITE:
		mat.albedo_color = mat.albedo_color * tint
	return mat


static func apply_stylized_matte_pass(
	root: Node,
	min_roughness: float = 0.82,
	metallic_cap: float = 0.16,
	specular_val: float = 0.18,
	tint: Color = Color.WHITE,
	clear_pbr_maps: bool = false
) -> void:
	if root is MeshInstance3D:
		var mi: MeshInstance3D = root as MeshInstance3D
		if mi.material_override != null:
			mi.material_override = clone_matte_material(
				mi.material_override,
				min_roughness,
				metallic_cap,
				specular_val,
				tint,
				clear_pbr_maps
			)
		elif mi.mesh != null:
			var sc: int = mi.mesh.get_surface_count()
			for s_idx in range(sc):
				var existing: Material = mi.get_surface_override_material(s_idx)
				if existing == null:
					existing = mi.mesh.surface_get_material(s_idx)
				if existing != null:
					mi.set_surface_override_material(
						s_idx,
						clone_matte_material(
							existing,
							min_roughness,
							metallic_cap,
							specular_val,
							tint,
							clear_pbr_maps
						)
					)
	for child in root.get_children():
		apply_stylized_matte_pass(child, min_roughness, metallic_cap, specular_val, tint, clear_pbr_maps)


static func set_render_layers_recursive(
	node: Node,
	layer_mask: int,
	cast_shadows: GeometryInstance3D.ShadowCastingSetting
) -> void:
	if node is VisualInstance3D:
		var vi: VisualInstance3D = node as VisualInstance3D
		vi.layers = layer_mask
		if vi is GeometryInstance3D:
			(vi as GeometryInstance3D).cast_shadow = cast_shadows
	for child in node.get_children():
		set_render_layers_recursive(child, layer_mask, cast_shadows)


static func find_animation_player(root: Node) -> AnimationPlayer:
	if root is AnimationPlayer:
		return root as AnimationPlayer
	for child in root.get_children():
		var found: AnimationPlayer = find_animation_player(child)
		if found != null:
			return found
	return null


static func find_skeleton(root: Node) -> Skeleton3D:
	if root is Skeleton3D:
		return root as Skeleton3D
	for child in root.get_children():
		var found: Skeleton3D = find_skeleton(child)
		if found != null:
			return found
	return null


static func _build_bark_shader_material(
	bark_shader: Shader,
	bark_albedo: Texture2D,
	base_color: Color,
	contrast: float,
	uv_scale: Vector2
) -> ShaderMaterial:
	var sm := ShaderMaterial.new()
	sm.shader = bark_shader
	sm.set_shader_parameter("u_bark_albedo", bark_albedo)
	sm.set_shader_parameter("u_base_color", base_color)
	sm.set_shader_parameter("u_contrast", contrast)
	sm.set_shader_parameter("u_uv_scale", uv_scale)
	return sm


static func _raise_foliage_surfaces(
	src_mesh: ArrayMesh,
	local_xf: Transform3D,
	min_foliage_ratio: float,
	is_foliage_flags: Array[bool],
	surf_materials: Array[Material]
) -> ArrayMesh:
	var up_local: Vector3 = (local_xf.basis.inverse() * Vector3.UP).normalized()
	if up_local.length_squared() < 0.001:
		up_local = Vector3.UP

	var sc: int = src_mesh.get_surface_count()
	var tree_min_u: float = 1e20
	var tree_max_u: float = -1e20
	var surf_mins: Array[float] = []
	var surf_maxs: Array[float] = []
	var mdts: Array[MeshDataTool] = []

	for s_idx in range(sc):
		var mdt := MeshDataTool.new()
		var err: int = mdt.create_from_surface(src_mesh, s_idx)
		if err != OK:
			return src_mesh
		var s_min: float = 1e20
		var s_max: float = -1e20
		var vc: int = mdt.get_vertex_count()
		for vi in range(vc):
			var u: float = mdt.get_vertex(vi).dot(up_local)
			if u < s_min:
				s_min = u
			if u > s_max:
				s_max = u
		if s_min < tree_min_u:
			tree_min_u = s_min
		if s_max > tree_max_u:
			tree_max_u = s_max
		surf_mins.append(s_min)
		surf_maxs.append(s_max)
		mdts.append(mdt)

	var span_u: float = tree_max_u - tree_min_u
	if span_u <= 0.00001:
		return src_mesh

	var target_min_u: float = tree_min_u + span_u * min_foliage_ratio
	var modified := false
	for s_idx in range(sc):
		if not is_foliage_flags[s_idx]:
			continue
		var s_min: float = surf_mins[s_idx]
		var s_max: float = surf_maxs[s_idx]
		var s_span: float = s_max - s_min
		if s_min < target_min_u and s_span > 0.00001 and s_max > target_min_u + 0.0001:
			var mdt: MeshDataTool = mdts[s_idx]
			var vc: int = mdt.get_vertex_count()
			for vi in range(vc):
				var v: Vector3 = mdt.get_vertex(vi)
				var u: float = v.dot(up_local)
				var t: float = clampf((u - s_min) / s_span, 0.0, 1.0)
				var new_u: float = lerpf(target_min_u, s_max, t)
				v += up_local * (new_u - u)
				mdt.set_vertex(vi, v)
			modified = true

	if not modified:
		return src_mesh

	var rebuilt := ArrayMesh.new()
	for s_idx in range(sc):
		var mdt: MeshDataTool = mdts[s_idx]
		mdt.commit_to_surface(rebuilt)
		var mat: Material = surf_materials[s_idx]
		if mat != null:
			rebuilt.surface_set_material(s_idx, mat)
	return rebuilt


static func extract_all_mesh_instances(
	glb_path: String,
	matte_min_roughness: float = 0.86,
	matte_specular: float = 0.14,
	bark_albedo: Texture2D = null,
	_bark_normal: Texture2D = null,
	raise_low_foliage_ratio: float = 0.0,
	is_birch: bool = false
) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	var root: Node3D = load_scene(glb_path)
	if root == null:
		return entries

	var bark_shader: Shader = null
	if bark_albedo != null and ResourceLoader.exists(BARK_SHADER_PATH):
		bark_shader = load(BARK_SHADER_PATH) as Shader

	var visual_aabb: AABB = compute_visual_aabb(root)
	var stack: Array[Dictionary] = [{"node": root, "xform": Transform3D.IDENTITY}]
	while not stack.is_empty():
		var item: Dictionary = stack.pop_back()
		var n: Node = item["node"] as Node
		var cur_xf: Transform3D = item["xform"] as Transform3D
		if n != root and n is Node3D:
			cur_xf = cur_xf * (n as Node3D).transform

		if n is MeshInstance3D:
			var mi: MeshInstance3D = n as MeshInstance3D
			if mi.mesh != null:
				var cloned_mesh: Mesh = mi.mesh.duplicate() as Mesh
				var sc: int = cloned_mesh.get_surface_count()
				var is_foliage_flags: Array[bool] = []
				var surf_materials: Array[Material] = []
				for s_idx in range(sc):
					var surf_mat: Material = mi.get_surface_override_material(s_idx)
					if surf_mat == null:
						surf_mat = cloned_mesh.surface_get_material(s_idx)
					var out_mat: Material = surf_mat
					var foliage_flag := false
					if surf_mat is BaseMaterial3D:
						var src_name: String = (surf_mat as BaseMaterial3D).resource_name.to_lower()
						foliage_flag = ("green" in src_name) or ("leaf" in src_name)
						var is_wood: bool = (
							"wood" in src_name
							or "bark" in src_name
							or "trunk" in src_name
							or "log" in src_name
						)
						var is_birch_bark: bool = is_birch and ("white" in src_name)
						if bark_shader != null and bark_albedo != null and is_birch_bark:
							out_mat = _build_bark_shader_material(
								bark_shader,
								bark_albedo,
								Color(0.76, 0.77, 0.72),
								0.45,
								Vector2(0.95, 0.60)
							)
						elif bark_shader != null and bark_albedo != null and is_wood:
							out_mat = _build_bark_shader_material(
								bark_shader,
								bark_albedo,
								Color(0.30, 0.19, 0.12),
								0.72,
								Vector2(0.85, 0.45)
							)
						else:
							out_mat = clone_matte_material(
								surf_mat,
								matte_min_roughness,
								0.08,
								matte_specular,
								Color.WHITE,
								false
							)
						cloned_mesh.surface_set_material(s_idx, out_mat)
					is_foliage_flags.append(foliage_flag)
					surf_materials.append(out_mat)

				if raise_low_foliage_ratio > 0.0 and cloned_mesh is ArrayMesh:
					cloned_mesh = _raise_foliage_surfaces(
						cloned_mesh as ArrayMesh,
						cur_xf,
						raise_low_foliage_ratio,
						is_foliage_flags,
						surf_materials
					)

				entries.append({
					"mesh": cloned_mesh,
					"local_transform": cur_xf,
					"aabb": visual_aabb,
				})

		for child in n.get_children():
			stack.append({"node": child, "xform": cur_xf})

	root.queue_free()
	return entries
