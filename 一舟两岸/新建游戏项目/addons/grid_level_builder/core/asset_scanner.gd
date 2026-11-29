@tool
class_name GridAssetScanner
extends RefCounted
## 目录自动扫描器：目录即分类、同名 .tscn 优先于 .glb、自动测算 AABB 并生成持久化 .tres 规则

const SUPPORTED_EXTENSIONS := ["tscn", "scn", "glb", "gltf"]


## 扫描所有配置的根目录，返回按分类与名称排序的 PlaceableRule 数组
static func scan_assets(config: GridBuilderConfig) -> Array[PlaceableRule]:
	var candidates: Dictionary = {} # asset_id -> Dictionary {category, stem, path, priority}

	for root_idx in range(config.scan_roots.size()):
		var root_path := config.scan_roots[root_idx].rstrip("/")
		if root_path.is_empty():
			continue
		if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(root_path)):
			continue
		_scan_root_directory(root_path, root_idx, candidates)

	var rules: Array[PlaceableRule] = []
	var sorted_ids := candidates.keys()
	sorted_ids.sort()

	for asset_id in sorted_ids:
		var info: Dictionary = candidates[asset_id]
		var rule := _load_or_build_rule(
			str(asset_id),
			str(info["category"]),
			str(info["stem"]),
			str(info["path"]),
			config
		)
		if rule != null:
			rules.append(rule)

	return rules


## 供面板按钮调用：重新加载资产测算 AABB 并覆盖当前规则的占地与贴地偏移
static func recompute_rule_from_asset(rule: PlaceableRule, cell_size: float) -> bool:
	if rule == null or rule.source_path.is_empty():
		return false
	var aabb := measure_scene_aabb(rule.source_path)
	if aabb.size.length_squared() <= 0.000001:
		return false
	_apply_aabb_to_rule(rule, aabb, cell_size)
	return true


## 离屏实例化资源并递归计算所有 VisualInstance3D 合并后的精确本地 AABB
static func measure_scene_aabb(res_path: String) -> AABB:
	if not ResourceLoader.exists(res_path):
		return AABB()
	var res := ResourceLoader.load(res_path)
	if not (res is PackedScene):
		return AABB()
	var packed := res as PackedScene
	var instance := packed.instantiate()
	if instance == null:
		return AABB()

	var result := {"has_aabb": false, "aabb": AABB()}
	_accumulate_aabb_recursive(instance, Transform3D.IDENTITY, result)
	instance.free()
	return result["aabb"] if bool(result["has_aabb"]) else AABB()


static func _scan_root_directory(root_path: String, root_idx: int, candidates: Dictionary) -> void:
	var dir := DirAccess.open(root_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if not entry.begins_with("."):
			var full_path := root_path.path_join(entry)
			if dir.current_is_dir():
				_scan_category_recursive(full_path, entry, root_idx, candidates)
			else:
				_try_register_candidate(full_path, "general", root_idx, candidates)
		entry = dir.get_next()
	dir.list_dir_end()


static func _scan_category_recursive(dir_path: String, category: String, root_idx: int, candidates: Dictionary) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if not entry.begins_with("."):
			var full_path := dir_path.path_join(entry)
			if dir.current_is_dir():
				_scan_category_recursive(full_path, category, root_idx, candidates)
			else:
				_try_register_candidate(full_path, category, root_idx, candidates)
		entry = dir.get_next()
	dir.list_dir_end()


static func _try_register_candidate(file_path: String, category: String, root_idx: int, candidates: Dictionary) -> void:
	var ext := file_path.get_extension().to_lower()
	if ext not in SUPPORTED_EXTENSIONS:
		return
	var stem := file_path.get_file().get_basename()
	if stem.is_empty():
		return

	var asset_id := _make_asset_id(category, stem)
	# 优先级：.tscn/.scn (100) 永远高于 .glb/.gltf (10)；同扩展名时靠前的 scan_roots 优先
	var ext_score := 100 if (ext == "tscn" or ext == "scn") else 10
	var priority := ext_score * 100 - root_idx

	if candidates.has(asset_id):
		var existing: Dictionary = candidates[asset_id]
		if priority <= int(existing["priority"]):
			return

	candidates[asset_id] = {
		"category": category,
		"stem": stem,
		"path": file_path,
		"priority": priority,
	}


static func _load_or_build_rule(
	asset_id: String,
	category: String,
	stem: String,
	source_path: String,
	config: GridBuilderConfig
) -> PlaceableRule:
	var rule_path := config.rules_dir.path_join("%s.tres" % asset_id)

	if ResourceLoader.exists(rule_path):
		var loaded := ResourceLoader.load(rule_path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if loaded is PlaceableRule:
			var existing_rule := loaded as PlaceableRule
			var dirty := false
			if existing_rule.source_path != source_path:
				existing_rule.source_path = source_path
				dirty = true
			if existing_rule.category != category:
				existing_rule.category = category
				dirty = true
			if existing_rule.asset_id != asset_id:
				existing_rule.asset_id = asset_id
				dirty = true
			if dirty:
				existing_rule.save_to_disk(config.rules_dir)
			return existing_rule

	var rule := PlaceableRule.new()
	rule.asset_id = asset_id
	rule.display_name = _prettify_name(stem)
	rule.category = category
	rule.source_path = source_path
	rule.auto_generated = true

	var defaults := config.get_category_default(category)
	rule.layer = int(defaults.get("layer", PlaceableRule.LayerType.STRUCTURE)) as PlaceableRule.LayerType
	rule.placement_mode = int(defaults.get("mode", PlaceableRule.PlacementMode.GRID)) as PlaceableRule.PlacementMode
	rule.default_height_preset = int(defaults.get("height_preset", 2))
	rule.surface_snap = bool(defaults.get("surface_snap", rule.layer == PlaceableRule.LayerType.DECOR))

	var aabb := measure_scene_aabb(source_path)
	if aabb.size.length_squared() > 0.000001:
		_apply_aabb_to_rule(rule, aabb, config.cell_size)

	rule.save_to_disk(config.rules_dir)
	return rule


static func _apply_aabb_to_rule(rule: PlaceableRule, aabb: AABB, cell_size: float) -> void:
	var safe_cell := maxf(0.1, cell_size)
	rule.measured_aabb_size = aabb.size

	# 按格距自动推导占地格数，留出 12% 容差避免浮点误差或轻微装饰边缘多算一整格
	var tolerance := safe_cell * 0.12
	var cols := maxi(1, int(ceil((aabb.size.x - tolerance) / safe_cell)))
	var rows := maxi(1, int(ceil((aabb.size.z - tolerance) / safe_cell)))
	rule.footprint = Vector2i(cols, rows)

	# 底部贴地偏移：若包围盒底面明显偏离 Y=0，自动补偿使其底部贴合目标高度层
	if absf(aabb.position.y) > 0.015:
		rule.y_offset = snappedf(-aabb.position.y, 0.005)
	else:
		rule.y_offset = 0.0

	# 水平几何中心修正：若资产枢轴不在水平中心，自动计算微调偏移
	var center := aabb.get_center()
	var cx := -center.x if absf(center.x) > 0.02 else 0.0
	var cz := -center.z if absf(center.z) > 0.02 else 0.0
	rule.center_offset = Vector3(snappedf(cx, 0.005), 0.0, snappedf(cz, 0.005))


static func _accumulate_aabb_recursive(node: Node, parent_xform: Transform3D, result: Dictionary) -> void:
	var current_xform := parent_xform
	if node is Node3D:
		current_xform = parent_xform * (node as Node3D).transform

	if node is VisualInstance3D:
		var vi := node as VisualInstance3D
		var local_aabb := vi.get_aabb()
		if local_aabb.size.length_squared() > 0.000001:
			var transformed := _transform_aabb(local_aabb, current_xform)
			if not bool(result["has_aabb"]):
				result["aabb"] = transformed
				result["has_aabb"] = true
			else:
				result["aabb"] = (result["aabb"] as AABB).merge(transformed)

	for child in node.get_children():
		_accumulate_aabb_recursive(child, current_xform, result)


static func _transform_aabb(aabb: AABB, xform: Transform3D) -> AABB:
	var min_pt := Vector3(INF, INF, INF)
	var max_pt := Vector3(-INF, -INF, -INF)
	for i in range(8):
		var corner := xform * aabb.get_endpoint(i)
		min_pt = min_pt.min(corner)
		max_pt = max_pt.max(corner)
	return AABB(min_pt, max_pt - min_pt)


static func _make_asset_id(category: String, stem: String) -> String:
	var clean_cat := category.to_lower().replace(" ", "_")
	var clean_stem := stem.to_lower().replace(" ", "_")
	return "%s__%s" % [clean_cat, clean_stem]


static func _prettify_name(stem: String) -> String:
	var parts := stem.replace("-", "_").split("_", false)
	var out: PackedStringArray = []
	for p in parts:
		if not p.is_empty():
			out.append(p.capitalize())
	return " ".join(out) if not out.is_empty() else stem
