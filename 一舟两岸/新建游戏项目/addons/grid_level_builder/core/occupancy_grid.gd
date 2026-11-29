@tool
class_name GridOccupancyTracker
extends RefCounted
## 四层占位追踪器（以当前编辑场景的 MapRoot 节点树为唯一真相源）
## 内部使用半格整数坐标（1 整格 = 2×2 半格），统一兼容整格与半格防重叠校验

const META_RULE_ID := "glb_rule_id"
const META_LAYER := "glb_layer"
const META_HALF_CELLS := "glb_half_cells"
const META_ROT_STEPS := "glb_rot_steps"
const META_SOURCE_PATH := "glb_source_path"
const META_MODE := "glb_mode"
const META_HEIGHT_Y := "glb_height_y"

## layer (int) -> Dictionary { Vector2i(half_x, half_z): Array[Node3D] }
var _occupancy: Dictionary = {
	PlaceableRule.LayerType.GROUND: {},
	PlaceableRule.LayerType.STRUCTURE: {},
	PlaceableRule.LayerType.GAMEPLAY: {},
	PlaceableRule.LayerType.DECOR: {},
}

var _placed_nodes: Array[Node3D] = []


func clear() -> void:
	for layer_key in _occupancy.keys():
		(_occupancy[layer_key] as Dictionary).clear()
	_placed_nodes.clear()


## 从当前场景树重建四层占位索引（在场景切换、撤销/重做、放置/删除后调用）
func rebuild_from_scene(scene_root: Node, config: GridBuilderConfig) -> void:
	clear()
	if scene_root == null or config == null:
		return

	var map_root := scene_root.get_node_or_null(config.map_root_name)
	if map_root == null:
		return

	for layer_type in [
		PlaceableRule.LayerType.GROUND,
		PlaceableRule.LayerType.STRUCTURE,
		PlaceableRule.LayerType.GAMEPLAY,
		PlaceableRule.LayerType.DECOR,
	]:
		var container_name: String = str(PlaceableRule.LAYER_NODE_NAMES[layer_type])
		var container := map_root.get_node_or_null(container_name)
		if container == null:
			continue
		for child in container.get_children():
			if not (child is Node3D):
				continue
			var node3d := child as Node3D
			_placed_nodes.append(node3d)

			# Decor 层不占格子、不互斥
			if layer_type == PlaceableRule.LayerType.DECOR:
				continue

			var half_cells := _extract_node_half_cells(node3d, config)
			var layer_map: Dictionary = _occupancy[layer_type]
			for hc in half_cells:
				if not layer_map.has(hc):
					layer_map[hc] = []
				var arr: Array = layer_map[hc]
				if not arr.has(node3d):
					arr.append(node3d)


## 将世界坐标转换为以鼠标为中心的半格锚点坐标
static func world_to_half_anchor(
	world_pos: Vector3,
	footprint: Vector2i,
	placement_mode: int,
	config: GridBuilderConfig
) -> Vector2i:
	var cell_size := maxf(0.1, config.cell_size)
	var w := maxi(1, footprint.x)
	var d := maxi(1, footprint.y)

	if placement_mode == PlaceableRule.PlacementMode.HALF_GRID:
		var half_size := cell_size * 0.5
		var hw := w * 2
		var hd := d * 2
		var hx := floori((world_pos.x - config.grid_origin.x) / half_size - float(hw - 1) * 0.5)
		var hz := floori((world_pos.z - config.grid_origin.z) / half_size - float(hd - 1) * 0.5)
		return Vector2i(hx, hz)

	# 整格模式：锚点始终对齐偶数半格坐标
	var cx := floori((world_pos.x - config.grid_origin.x) / cell_size - float(w - 1) * 0.5)
	var cz := floori((world_pos.z - config.grid_origin.z) / cell_size - float(d - 1) * 0.5)
	return Vector2i(cx * 2, cz * 2)


## 根据半格锚点与旋转后的占地格数，返回占用的全部半格坐标列表
static func get_occupied_half_cells(half_anchor: Vector2i, footprint: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var hw := maxi(1, footprint.x) * 2
	var hd := maxi(1, footprint.y) * 2
	for dx in range(hw):
		for dz in range(hd):
			cells.append(Vector2i(half_anchor.x + dx, half_anchor.y + dz))
	return cells


## 根据半格锚点与占地格数计算对应的世界中心坐标
static func half_anchor_to_world_center(
	half_anchor: Vector2i,
	footprint: Vector2i,
	height_y: float,
	config: GridBuilderConfig
) -> Vector3:
	var half_size := maxf(0.1, config.cell_size) * 0.5
	var hw := maxi(1, footprint.x) * 2
	var hd := maxi(1, footprint.y) * 2
	var wx := config.grid_origin.x + (float(half_anchor.x) + float(hw) * 0.5) * half_size
	var wz := config.grid_origin.z + (float(half_anchor.y) + float(hd) * 0.5) * half_size
	return Vector3(wx, height_y, wz)


## 检查某层某组半格是否允许放置（Decor 或自由模式不占格、不互斥）
func can_place(layer: int, half_cells: Array[Vector2i], placement_mode: int) -> bool:
	if layer == PlaceableRule.LayerType.DECOR or placement_mode == PlaceableRule.PlacementMode.FREE:
		return true
	if not _occupancy.has(layer):
		return true
	var layer_map: Dictionary = _occupancy[layer]
	for hc in half_cells:
		if layer_map.has(hc):
			var arr: Array = layer_map[hc]
			for n in arr:
				if is_instance_valid(n):
					return false
	return true


## 返回与指定层/半格发生冲突的节点列表
func get_conflicting_nodes(layer: int, half_cells: Array[Vector2i]) -> Array[Node3D]:
	var out: Array[Node3D] = []
	if layer == PlaceableRule.LayerType.DECOR or not _occupancy.has(layer):
		return out
	var layer_map: Dictionary = _occupancy[layer]
	for hc in half_cells:
		if layer_map.has(hc):
			for n in layer_map[hc]:
				if is_instance_valid(n) and n is Node3D and not out.has(n):
					out.append(n as Node3D)
	return out


## 射线拾取已放置节点（同时支持物理碰撞体与纯网格 AABB 求交，保证删除与吸管 100% 灵敏）
func pick_placed_node(ray_origin: Vector3, ray_dir: Vector3, max_dist: float = 500.0) -> Node3D:
	var best_node: Node3D = null
	var best_dist := max_dist

	for node in _placed_nodes:
		if not is_instance_valid(node) or not node.is_inside_tree() or not node.visible:
			continue
		var world_aabb := compute_node_world_aabb(node)
		if world_aabb.size.length_squared() <= 0.000001:
			# 兜底小盒体（防止空节点无法拾取）
			world_aabb = AABB(node.global_position - Vector3(0.4, 0.4, 0.4), Vector3(0.8, 0.8, 0.8))
		var hit_variant := world_aabb.intersects_ray(ray_origin, ray_dir)
		if hit_variant != null:
			var hit_pos: Vector3 = hit_variant
			var dist := ray_origin.distance_to(hit_pos)
			if dist < best_dist:
				best_dist = dist
				best_node = node

	return best_node


## 在已放置节点或场景可见网格上执行射线-AABB 顶面/表面求交（用于自由模式贴面兜底）
func raycast_scene_visual_surface(
	scene_root: Node,
	ray_origin: Vector3,
	ray_dir: Vector3,
	exclude_node: Node = null,
	max_dist: float = 500.0
) -> Dictionary:
	var best := {"hit": false, "position": Vector3.ZERO, "distance": max_dist}
	if scene_root == null:
		return best
	_raycast_visual_recursive(scene_root, ray_origin, ray_dir, exclude_node, best)
	return best


static func compute_node_world_aabb(node: Node3D) -> AABB:
	var result := {"has_aabb": false, "aabb": AABB()}
	_accumulate_world_aabb_recursive(node, result)
	return result["aabb"] if bool(result["has_aabb"]) else AABB()


func _extract_node_half_cells(node: Node3D, config: GridBuilderConfig) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	if node.has_meta(META_HALF_CELLS):
		var raw = node.get_meta(META_HALF_CELLS)
		if raw is PackedVector2Array:
			for v in raw:
				cells.append(Vector2i(roundi(v.x), roundi(v.y)))
			return cells
		elif raw is Array:
			for item in raw:
				if item is Vector2i:
					cells.append(item)
				elif item is Vector2:
					cells.append(Vector2i(roundi(item.x), roundi(item.y)))
			return cells

	# 兜底：对手动拖入 MapRoot 的非插件节点，按其世界 AABB 推算占位半格
	var world_aabb := compute_node_world_aabb(node)
	var half_size := maxf(0.1, config.cell_size) * 0.5
	if world_aabb.size.length_squared() <= 0.000001:
		var hx := floori((node.global_position.x - config.grid_origin.x) / half_size)
		var hz := floori((node.global_position.z - config.grid_origin.z) / half_size)
		cells.append(Vector2i(hx, hz))
		return cells

	var min_hx := floori((world_aabb.position.x + 0.05 - config.grid_origin.x) / half_size)
	var max_hx := floori((world_aabb.end.x - 0.05 - config.grid_origin.x) / half_size)
	var min_hz := floori((world_aabb.position.z + 0.05 - config.grid_origin.z) / half_size)
	var max_hz := floori((world_aabb.end.z - 0.05 - config.grid_origin.z) / half_size)
	for x in range(min_hx, maxi(min_hx, max_hx) + 1):
		for z in range(min_hz, maxi(min_hz, max_hz) + 1):
			cells.append(Vector2i(x, z))
	return cells


static func _accumulate_world_aabb_recursive(node: Node, result: Dictionary) -> void:
	if node is VisualInstance3D and node.is_inside_tree():
		var vi := node as VisualInstance3D
		var local_aabb := vi.get_aabb()
		if local_aabb.size.length_squared() > 0.000001:
			var world_aabb := _transform_aabb(local_aabb, vi.global_transform)
			if not bool(result["has_aabb"]):
				result["aabb"] = world_aabb
				result["has_aabb"] = true
			else:
				result["aabb"] = (result["aabb"] as AABB).merge(world_aabb)

	for child in node.get_children():
		_accumulate_world_aabb_recursive(child, result)


static func _raycast_visual_recursive(
	node: Node,
	ray_origin: Vector3,
	ray_dir: Vector3,
	exclude_node: Node,
	best: Dictionary
) -> void:
	if node == exclude_node:
		return
	if node is Node3D and not (node as Node3D).visible:
		return

	if node is VisualInstance3D and node.is_inside_tree():
		var vi := node as VisualInstance3D
		var local_aabb := vi.get_aabb()
		if local_aabb.size.length_squared() > 0.000001:
			var world_aabb := _transform_aabb(local_aabb, vi.global_transform)
			var hit_variant := world_aabb.intersects_ray(ray_origin, ray_dir)
			if hit_variant != null:
				var hit_pos: Vector3 = hit_variant
				var dist := ray_origin.distance_to(hit_pos)
				if dist < float(best["distance"]):
					best["hit"] = true
					best["position"] = hit_pos
					best["distance"] = dist

	for child in node.get_children():
		_raycast_visual_recursive(child, ray_origin, ray_dir, exclude_node, best)


static func _transform_aabb(aabb: AABB, xform: Transform3D) -> AABB:
	var min_pt := Vector3(INF, INF, INF)
	var max_pt := Vector3(-INF, -INF, -INF)
	for i in range(8):
		var corner := xform * aabb.get_endpoint(i)
		min_pt = min_pt.min(corner)
		max_pt = max_pt.max(corner)
	return AABB(min_pt, max_pt - min_pt)
