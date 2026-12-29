class_name GlbMeshUtils
extends RefCounted
## Shared helpers for loading GLBs, computing transformed AABBs,
## applying Stylized Atmospheric Survival matte/dirty passes (with optional PBR map clearing),
## applying triplanar bark detail to tree trunks, and extracting MultiMeshInstance3D meshes.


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


static func extract_all_mesh_instances(
	glb_path: String,
	matte_min_roughness: float = 0.86,
	matte_specular: float = 0.14,
	bark_albedo: Texture2D = null,
	bark_normal: Texture2D = null
) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	var root: Node3D = load_scene(glb_path)
	if root == null:
		return entries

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
				for s_idx in range(sc):
					var surf_mat: Material = mi.get_surface_override_material(s_idx)
					if surf_mat == null:
						surf_mat = cloned_mesh.surface_get_material(s_idx)
					if surf_mat is BaseMaterial3D:
						var m: BaseMaterial3D = clone_matte_material(
							surf_mat,
							matte_min_roughness,
							0.08,
							matte_specular,
							Color.WHITE,
							false
						) as BaseMaterial3D
						var mname: String = m.resource_name.to_lower()
						var is_bark: bool = (
							"wood" in mname
							or "bark" in mname
							or "trunk" in mname
							or "log" in mname
						)
						if is_bark and bark_albedo != null:
							m.albedo_texture = bark_albedo
							m.albedo_color = m.albedo_color.lerp(Color.WHITE, 0.45)
							m.uv1_triplanar = true
							m.uv1_world_triplanar = true
							m.uv1_scale = Vector3(0.45, 0.45, 0.45)
							m.roughness = 0.92
							m.metallic_specular = 0.10
							if bark_normal != null:
								m.normal_enabled = true
								m.normal_texture = bark_normal
								m.normal_scale = 0.58
						cloned_mesh.surface_set_material(s_idx, m)
				entries.append({
					"mesh": cloned_mesh,
					"local_transform": cur_xf,
					"aabb": visual_aabb,
				})

		for child in n.get_children():
			stack.append({"node": child, "xform": cur_xf})

	root.queue_free()
	return entries
