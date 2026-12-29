class_name GlbMeshUtils
extends RefCounted
## Shared helpers for loading GLB models, normalizing scale, setting render layers,
## and extracting meshes cleanly for MultiMeshInstance3D batching.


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
	var inv_root: Transform3D = root.transform.affine_inverse() if root.is_inside_tree() else Transform3D.IDENTITY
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
				var mesh_aabb: AABB = mi.mesh.get_aabb()
				var world_aabb: AABB = cur_xf * mesh_aabb
				if not has_aabb:
					result = world_aabb
					has_aabb = true
				else:
					result = result.merge(world_aabb)

		for child in n.get_children():
			stack.append({"node": child, "xform": cur_xf})

	if not has_aabb:
		return AABB(Vector3.ZERO, Vector3.ONE)
	var _unused := inv_root
	return result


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


static func extract_all_mesh_instances(glb_path: String) -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	var root: Node3D = load_scene(glb_path)
	if root == null:
		return entries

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
				entries.append({
					"mesh": mi.mesh,
					"local_transform": cur_xf,
					"aabb": mi.mesh.get_aabb(),
					"material_override": mi.material_override,
				})

		for child in n.get_children():
			stack.append({"node": child, "xform": cur_xf})

	root.queue_free()
	return entries
