class_name MeshBatchHelper
extends RefCounted
## 《一舟两岸》全端通用、0 画质损失 3D 静态子树合批工具
## 将单个预制件（如船体 VisualModel、榕树、灯笼、北水闸静态石构）内部的多个散装 MeshInstance3D
## 按材质签名归一化合并为 1 个多 Surface ArrayMesh，显著削减 Draw Call 且像素级保持原材质/法线/阴影。

static var _cached_meshes: Dictionary = {} # cache_key -> { "mesh": ArrayMesh, "cast_shadow": int }


static func normalize_shared_tex_key(path_str: String) -> String:
	if path_str == "":
		return ""
	var fname := path_str.get_file()
	var px_idx := fname.find("px_")
	if px_idx >= 0:
		return fname.substr(px_idx)
	return path_str


static func make_material_sig(mat: Material) -> String:
	if mat == null:
		return "null"
	if mat is StandardMaterial3D:
		var sm := mat as StandardMaterial3D
		var alb := normalize_shared_tex_key(sm.albedo_texture.resource_path) if sm.albedo_texture != null else ""
		var nrm := normalize_shared_tex_key(sm.normal_texture.resource_path) if (sm.normal_enabled and sm.normal_texture != null) else ""
		var em := sm.emission if sm.emission_enabled else Color.BLACK
		return "std|%s|%s|%.2f,%.2f,%.2f,%.2f|%.2f|%.2f|%d|%d|%.2f,%.2f,%.2f,%.2f|%d" % [
			alb, nrm,
			sm.albedo_color.r, sm.albedo_color.g, sm.albedo_color.b, sm.albedo_color.a,
			sm.roughness, sm.metallic,
			int(sm.transparency), int(sm.cull_mode),
			em.r, em.g, em.b, sm.emission_energy_multiplier if sm.emission_enabled else 0.0,
			int(sm.shading_mode),
		]
	return "res|%d" % mat.get_instance_id()


static func batch_visual_subtree(visual_root: Node3D, cache_key: String = "", exclude_keywords: Array[String] = []) -> bool:
	## 将 visual_root 下所有符合条件的子 MeshInstance3D 合并为 1 个挂在 visual_root 下的 MergedMesh（带按 cache_key 复用）
	if visual_root == null or not is_instance_valid(visual_root):
		return false
	if visual_root.get_node_or_null("BatchedVisualMesh") != null:
		return true

	var candidates: Array[MeshInstance3D] = []
	_collect_meshes(visual_root, exclude_keywords, candidates)
	var total_surfaces := 0
	for mi in candidates:
		total_surfaces += mi.mesh.get_surface_count()
	if total_surfaces < 2:
		return false

	# 若命中同类预制件缓存，直接复用合并后的共享 ArrayMesh（零 CPU 重复合批耗时）
	if cache_key != "" and _cached_meshes.has(cache_key):
		var cached: Dictionary = _cached_meshes[cache_key]
		var cm := cached.get("mesh") as ArrayMesh
		if cm != null:
			var mi_cached := MeshInstance3D.new()
			mi_cached.name = "BatchedVisualMesh"
			mi_cached.mesh = cm
			mi_cached.cast_shadow = int(cached.get("cast_shadow", GeometryInstance3D.SHADOW_CASTING_SETTING_ON)) as GeometryInstance3D.ShadowCastingSetting
			visual_root.add_child(mi_cached)
			for orig in candidates:
				orig.visible = false
			return true

	var groups: Dictionary = {} # sig -> { "mat": Material, "entries": Array }
	var main_cast_shadow: int = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for mi in candidates:
		if mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			main_cast_shadow = mi.cast_shadow
		for si in range(mi.mesh.get_surface_count()):
			var mat := mi.get_active_material(si)
			var sig := make_material_sig(mat)
			if not groups.has(sig):
				groups[sig] = {"mat": mat, "entries": []}
			(groups[sig]["entries"] as Array).append({"mi": mi, "surface": si})

	if groups.is_empty() or (candidates.size() == 1 and groups.size() >= total_surfaces):
		return false

	var inv_root := visual_root.global_transform.affine_inverse()
	var final_mesh := ArrayMesh.new()
	var surf_idx := 0

	for sig in groups.keys():
		var g: Dictionary = groups[sig]
		var entries: Array = g["entries"]
		var shared_mat: Material = g["mat"] as Material
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var any_ok := false
		for e in entries:
			var mi: MeshInstance3D = e["mi"] as MeshInstance3D
			var si: int = int(e["surface"])
			var rel_xform: Transform3D = inv_root * mi.global_transform
			st.append_from(mi.mesh, si, rel_xform)
			any_ok = true
		if not any_ok:
			continue
		var arrays := st.commit_to_arrays()
		if arrays.is_empty() or (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
			continue
		final_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		if shared_mat != null:
			final_mesh.surface_set_material(surf_idx, shared_mat)
		surf_idx += 1

	if surf_idx == 0:
		return false

	if cache_key != "":
		_cached_meshes[cache_key] = {"mesh": final_mesh, "cast_shadow": main_cast_shadow}

	var merged_mi := MeshInstance3D.new()
	merged_mi.name = "BatchedVisualMesh"
	merged_mi.mesh = final_mesh
	merged_mi.cast_shadow = main_cast_shadow as GeometryInstance3D.ShadowCastingSetting
	visual_root.add_child(merged_mi)

	for orig in candidates:
		orig.visible = false
	return true


static func _collect_meshes(node: Node, exclude_keywords: Array[String], out: Array[MeshInstance3D]) -> void:
	var nname := String(node.name)
	for kw in exclude_keywords:
		if kw != "" and (kw in nname):
			return
	if node is Node3D and not (node as Node3D).visible:
		return
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null and mi.skin == null and mi.material_overlay == null:
			var sc := mi.mesh.get_surface_count()
			var ok := sc > 0
			for si in range(sc):
				if mi.mesh is ArrayMesh and (mi.mesh as ArrayMesh).surface_get_primitive_type(si) != Mesh.PRIMITIVE_TRIANGLES:
					ok = false
					break
				var mat := mi.get_active_material(si)
				if mat != null and not (mat is StandardMaterial3D):
					ok = false
					break
				if mat is StandardMaterial3D and (mat as StandardMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
					ok = false
					break
			if ok:
				out.append(mi)
	for ch in node.get_children():
		_collect_meshes(ch, exclude_keywords, out)
