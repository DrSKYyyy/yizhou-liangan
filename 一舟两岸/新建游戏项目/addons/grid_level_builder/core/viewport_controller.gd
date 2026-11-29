@tool
class_name GridViewportController
extends RefCounted
## 3D 视口建造控制器：虚影预览、脚底绿/红占位框、表面贴合射线、快捷键交互与 UndoRedo 落盘

signal status_message_changed(text: String)
signal eyedropper_picked(rule_id: String, rot_steps: int, height_y: float)
signal state_changed()

enum ToolMode {
	OFF = 0,   ## 暂停建造（交还 Godot 原生 3D 选择与操作）
	PLACE = 1, ## 放置模式
	ERASE = 2, ## 擦除模式
}

const PREVIEW_ROOT_NAME := "__GridLevelBuilderPreview__"

var _plugin: EditorPlugin
var _config: GridBuilderConfig
var _occupancy: GridOccupancyTracker
var _rules_by_id: Dictionary = {}

var tool_mode: ToolMode = ToolMode.OFF
var active_rule: PlaceableRule = null
var override_placement_mode: int = -1 # -1 表示遵循 active_rule.placement_mode
var rotation_steps: int = 0 # 0, 1, 2, 3（每次顺时针 90°）
var current_height_y: float = 1.15
var current_height_preset_idx: int = 2

# 预览节点（使用 INTERNAL_MODE_BACK 挂在当前编辑场景根下，不可见且不落盘）
var _preview_owner_scene: Node = null
var _preview_root: Node3D = null
var _ghost_holder: Node3D = null
var _ghost_instance: Node3D = null
var _ghost_rule_id: String = ""
var _footprint_mesh_node: MeshInstance3D = null
var _grid_lines_node: MeshInstance3D = null
var _erase_highlight_node: MeshInstance3D = null

var _ghost_valid_mat: StandardMaterial3D
var _ghost_invalid_mat: StandardMaterial3D
var _footprint_valid_mat: StandardMaterial3D
var _footprint_invalid_mat: StandardMaterial3D
var _grid_line_mat: StandardMaterial3D
var _erase_mat: StandardMaterial3D

# 悬停状态缓存
var _has_valid_hover: bool = false
var _hover_can_place: bool = false
var _hover_world_pos: Vector3 = Vector3.ZERO
var _hover_anchor: Vector2i = Vector2i.ZERO
var _hover_half_cells: Array[Vector2i] = []
var _hover_erase_target: Node3D = null

# 右键防误触（区分短按删除与拖拽旋转视口相机）
var _rmb_pressed: bool = false
var _rmb_press_pos: Vector2 = Vector2.ZERO
const RMB_CLICK_MAX_DRAG_PX := 6.0


func _init(plugin: EditorPlugin, config: GridBuilderConfig, occupancy: GridOccupancyTracker) -> void:
	_plugin = plugin
	_config = config
	_occupancy = occupancy
	_init_materials()


func _init_materials() -> void:
	_ghost_valid_mat = StandardMaterial3D.new()
	_ghost_valid_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_valid_mat.albedo_color = Color(0.28, 0.92, 0.62, 0.45)
	_ghost_valid_mat.emission_enabled = true
	_ghost_valid_mat.emission = Color(0.18, 0.72, 0.46)
	_ghost_valid_mat.emission_energy_multiplier = 0.55
	_ghost_valid_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_valid_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	_ghost_invalid_mat = StandardMaterial3D.new()
	_ghost_invalid_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ghost_invalid_mat.albedo_color = Color(0.96, 0.25, 0.22, 0.48)
	_ghost_invalid_mat.emission_enabled = true
	_ghost_invalid_mat.emission = Color(0.95, 0.18, 0.18)
	_ghost_invalid_mat.emission_energy_multiplier = 0.65
	_ghost_invalid_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost_invalid_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	_footprint_valid_mat = StandardMaterial3D.new()
	_footprint_valid_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_footprint_valid_mat.albedo_color = Color(0.20, 0.95, 0.45, 0.92)
	_footprint_valid_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_footprint_valid_mat.no_depth_test = true

	_footprint_invalid_mat = StandardMaterial3D.new()
	_footprint_invalid_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_footprint_invalid_mat.albedo_color = Color(1.0, 0.22, 0.20, 0.95)
	_footprint_invalid_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_footprint_invalid_mat.no_depth_test = true

	_grid_line_mat = StandardMaterial3D.new()
	_grid_line_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_grid_line_mat.albedo_color = Color(0.85, 0.92, 1.0, 0.28)
	_grid_line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	_erase_mat = StandardMaterial3D.new()
	_erase_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_erase_mat.albedo_color = Color(1.0, 0.28, 0.18, 0.85)
	_erase_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_erase_mat.no_depth_test = true


func set_rules_catalog(rules: Array[PlaceableRule]) -> void:
	_rules_by_id.clear()
	for r in rules:
		_rules_by_id[r.asset_id] = r
	if active_rule != null and _rules_by_id.has(active_rule.asset_id):
		active_rule = _rules_by_id[active_rule.asset_id]
		_rebuild_ghost_mesh()


func set_tool_mode(mode: ToolMode) -> void:
	tool_mode = mode
	if tool_mode == ToolMode.OFF:
		hide_preview()
	else:
		_ensure_preview_nodes()
		_ensure_valid_editor_selection()
		if tool_mode == ToolMode.PLACE and active_rule != null:
			_rebuild_ghost_mesh()
	state_changed.emit()


func set_active_rule(rule: PlaceableRule, apply_rule_defaults: bool = true) -> void:
	active_rule = rule
	override_placement_mode = -1
	if active_rule != null and apply_rule_defaults:
		current_height_preset_idx = clampi(
			active_rule.default_height_preset,
			0,
			maxi(0, _config.height_presets.size() - 1)
		)
		current_height_y = _config.get_height_preset_y(current_height_preset_idx)
	if active_rule != null:
		if tool_mode == ToolMode.OFF:
			tool_mode = ToolMode.PLACE
		_ensure_preview_nodes()
		_ensure_valid_editor_selection()
		_rebuild_ghost_mesh()
	else:
		hide_preview()
	state_changed.emit()


func get_effective_placement_mode() -> int:
	if override_placement_mode >= 0:
		return override_placement_mode
	if active_rule != null:
		return active_rule.placement_mode
	return PlaceableRule.PlacementMode.GRID


func set_placement_mode(mode: int) -> void:
	override_placement_mode = mode
	state_changed.emit()


func toggle_grid_free_mode() -> void:
	var cur := get_effective_placement_mode()
	if cur == PlaceableRule.PlacementMode.FREE:
		override_placement_mode = PlaceableRule.PlacementMode.GRID
		status_message_changed.emit("已切换为：整格吸附 (%.2fm)" % _config.cell_size)
	else:
		override_placement_mode = PlaceableRule.PlacementMode.FREE
		status_message_changed.emit("已切换为：自由摆放模式")
	state_changed.emit()


func rotate_clockwise() -> void:
	rotation_steps = (rotation_steps + 1) % 4
	status_message_changed.emit("旋转角度：%d°" % (rotation_steps * 90))
	state_changed.emit()


func set_height_preset(index: int) -> void:
	if _config.height_presets.is_empty():
		return
	current_height_preset_idx = clampi(index, 0, _config.height_presets.size() - 1)
	current_height_y = _config.get_height_preset_y(current_height_preset_idx)
	var preset_name: String = str(_config.height_presets[current_height_preset_idx].get("name", ""))
	status_message_changed.emit("高度层：%s (Y = %.2fm)" % [preset_name, current_height_y])
	state_changed.emit()


func set_custom_height(y: float) -> void:
	current_height_y = y
	state_changed.emit()


func step_height_preset(delta: int) -> void:
	if _config.height_presets.is_empty():
		return
	var next_idx := clampi(current_height_preset_idx + delta, 0, _config.height_presets.size() - 1)
	set_height_preset(next_idx)


func is_active() -> bool:
	return tool_mode != ToolMode.OFF


func cleanup_preview() -> void:
	if is_instance_valid(_preview_root):
		var p := _preview_root.get_parent()
		if p != null:
			p.remove_child(_preview_root)
		_preview_root.queue_free()
	_preview_root = null
	_ghost_holder = null
	_ghost_instance = null
	_ghost_rule_id = ""
	_footprint_mesh_node = null
	_grid_lines_node = null
	_erase_highlight_node = null
	_preview_owner_scene = null
	_has_valid_hover = false
	_hover_erase_target = null


func hide_preview() -> void:
	if is_instance_valid(_preview_root):
		_preview_root.visible = false
	_has_valid_hover = false
	_hover_erase_target = null


func on_scene_changed(scene_root: Node) -> void:
	cleanup_preview()
	_occupancy.rebuild_from_scene(scene_root, _config)
	if is_active() and scene_root is Node3D:
		_ensure_preview_nodes()
		_rebuild_ghost_mesh()


func _on_scene_mutated() -> void:
	var scene_root := EditorInterface.get_edited_scene_root()
	_occupancy.rebuild_from_scene(scene_root, _config)


## 处理 3D 视口输入事件（由 EditorPlugin._forward_3d_gui_input 转发）
func handle_3d_gui_input(viewport_camera: Camera3D, event: InputEvent) -> int:
	if not is_active():
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	var scene_root := EditorInterface.get_edited_scene_root()
	if not (scene_root is Node3D):
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	# 键盘快捷键
	if event is InputEventKey:
		var key_ev := event as InputEventKey
		if key_ev.pressed and not key_ev.echo and not key_ev.ctrl_pressed and not key_ev.meta_pressed:
			match key_ev.keycode:
				KEY_R:
					rotate_clockwise()
					return EditorPlugin.AFTER_GUI_INPUT_STOP
				KEY_G:
					toggle_grid_free_mode()
					return EditorPlugin.AFTER_GUI_INPUT_STOP
				KEY_E:
					if tool_mode == ToolMode.ERASE:
						set_tool_mode(ToolMode.PLACE)
						status_message_changed.emit("切换为：放置模式")
					else:
						set_tool_mode(ToolMode.ERASE)
						status_message_changed.emit("切换为：擦除模式")
					return EditorPlugin.AFTER_GUI_INPUT_STOP
				KEY_BRACKETLEFT, KEY_PAGEDOWN:
					step_height_preset(-1)
					return EditorPlugin.AFTER_GUI_INPUT_STOP
				KEY_BRACKETRIGHT, KEY_PAGEUP:
					step_height_preset(1)
					return EditorPlugin.AFTER_GUI_INPUT_STOP
				KEY_ESCAPE:
					set_tool_mode(ToolMode.OFF)
					status_message_changed.emit("已暂停建造（恢复 Godot 原生选择模式）")
					return EditorPlugin.AFTER_GUI_INPUT_STOP

	# 鼠标移动：更新虚影或擦除高亮
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		_update_hover(viewport_camera, motion.position, scene_root as Node3D)
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	# 鼠标按键：左键放置 / Alt+左键吸管 / 右键短按快速删除 / 擦除模式左键删除
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton

		# 右键短按删除（不阻断右键拖拽旋转 3D 视口相机）
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				_rmb_pressed = true
				_rmb_press_pos = mb.position
				return EditorPlugin.AFTER_GUI_INPUT_PASS
			else:
				var was_short_click := _rmb_pressed and mb.position.distance_to(_rmb_press_pos) <= RMB_CLICK_MAX_DRAG_PX
				_rmb_pressed = false
				if was_short_click:
					var ray_origin := viewport_camera.project_ray_origin(mb.position)
					var ray_dir := viewport_camera.project_ray_normal(mb.position)
					var hit_node := _occupancy.pick_placed_node(ray_origin, ray_dir)
					if hit_node != null:
						_erase_node_with_undo(hit_node, scene_root)
						return EditorPlugin.AFTER_GUI_INPUT_STOP
				return EditorPlugin.AFTER_GUI_INPUT_PASS

		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			# Alt + 左键：吸管吸取场景中已有同类资产
			if mb.alt_pressed:
				var ray_origin := viewport_camera.project_ray_origin(mb.position)
				var ray_dir := viewport_camera.project_ray_normal(mb.position)
				var picked := _occupancy.pick_placed_node(ray_origin, ray_dir)
				if picked != null:
					_handle_eyedropper(picked)
					return EditorPlugin.AFTER_GUI_INPUT_STOP
				status_message_changed.emit("吸管未命中已放置资产")
				return EditorPlugin.AFTER_GUI_INPUT_STOP

			# 擦除模式：左键删除
			if tool_mode == ToolMode.ERASE:
				var ray_origin := viewport_camera.project_ray_origin(mb.position)
				var ray_dir := viewport_camera.project_ray_normal(mb.position)
				var target := _occupancy.pick_placed_node(ray_origin, ray_dir)
				if target != null:
					_erase_node_with_undo(target, scene_root)
				return EditorPlugin.AFTER_GUI_INPUT_STOP

			# 放置模式：左键放置
			if tool_mode == ToolMode.PLACE and active_rule != null:
				_update_hover(viewport_camera, mb.position, scene_root as Node3D)
				if _has_valid_hover and _hover_can_place:
					_place_active_rule_with_undo(scene_root as Node3D)
				elif _has_valid_hover and not _hover_can_place:
					status_message_changed.emit("目标格子已被同层资产占用，无法放置")
				return EditorPlugin.AFTER_GUI_INPUT_STOP

	return EditorPlugin.AFTER_GUI_INPUT_PASS


func _update_hover(camera: Camera3D, mouse_pos: Vector2, scene_root: Node3D) -> void:
	_ensure_preview_nodes()
	if not is_instance_valid(_preview_root):
		return

	var ray_origin := camera.project_ray_origin(mouse_pos)
	var ray_dir := camera.project_ray_normal(mouse_pos)

	if tool_mode == ToolMode.ERASE:
		_preview_root.visible = true
		if is_instance_valid(_ghost_holder):
			_ghost_holder.visible = false
		if is_instance_valid(_footprint_mesh_node):
			_footprint_mesh_node.visible = false
		if is_instance_valid(_grid_lines_node):
			_grid_lines_node.visible = false

		_hover_erase_target = _occupancy.pick_placed_node(ray_origin, ray_dir)
		_draw_erase_highlight(_hover_erase_target)
		return

	# 放置模式
	if is_instance_valid(_erase_highlight_node):
		_erase_highlight_node.visible = false

	if active_rule == null:
		hide_preview()
		return

	var mode := get_effective_placement_mode()
	var hit_pos := Vector3.ZERO
	var got_hit := false

	if mode == PlaceableRule.PlacementMode.FREE and active_rule.surface_snap:
		var snap_res := _raycast_surface_for_free_mode(scene_root, ray_origin, ray_dir)
		if bool(snap_res["hit"]):
			hit_pos = snap_res["position"]
			got_hit = true

	if not got_hit:
		var work_plane := Plane(Vector3.UP, current_height_y)
		var plane_hit = work_plane.intersects_ray(ray_origin, ray_dir)
		if plane_hit != null:
			hit_pos = plane_hit
			got_hit = true

	if not got_hit:
		_preview_root.visible = false
		_has_valid_hover = false
		return

	_preview_root.visible = true
	_has_valid_hover = true

	var rot_rad := -deg_to_rad(90.0 * float(rotation_steps))
	var rotated_fp := active_rule.get_rotated_footprint(rotation_steps)
	var rotated_center_offset := Basis(Vector3.UP, rot_rad) * active_rule.center_offset

	if mode == PlaceableRule.PlacementMode.FREE:
		_hover_anchor = Vector2i.ZERO
		_hover_half_cells = []
		_hover_can_place = true
		_hover_world_pos = hit_pos + Vector3(rotated_center_offset.x, active_rule.y_offset, rotated_center_offset.z)
	else:
		_hover_anchor = GridOccupancyTracker.world_to_half_anchor(hit_pos, rotated_fp, mode, _config)
		_hover_half_cells = GridOccupancyTracker.get_occupied_half_cells(_hover_anchor, rotated_fp)
		_hover_can_place = _occupancy.can_place(active_rule.layer, _hover_half_cells, mode)
		var base_center := GridOccupancyTracker.half_anchor_to_world_center(_hover_anchor, rotated_fp, current_height_y, _config)
		_hover_world_pos = base_center + Vector3(rotated_center_offset.x, active_rule.y_offset, rotated_center_offset.z)

	# 更新虚影位置与材质
	if is_instance_valid(_ghost_holder):
		_ghost_holder.visible = true
		_ghost_holder.global_position = _hover_world_pos
		_ghost_holder.rotation = Vector3(0.0, rot_rad, 0.0)
		_apply_ghost_material(_ghost_instance, _hover_can_place)

	# 更新脚底绿/红占位框
	_draw_footprint_indicator(mode, rotated_fp, hit_pos, rot_rad, _hover_can_place)

	# 更新局部参考网格线
	if _config.show_reference_grid and mode != PlaceableRule.PlacementMode.FREE:
		_draw_reference_grid(hit_pos, current_height_y)
	elif is_instance_valid(_grid_lines_node):
		_grid_lines_node.visible = false


func _raycast_surface_for_free_mode(scene_root: Node3D, ray_origin: Vector3, ray_dir: Vector3) -> Dictionary:
	# 1. 优先尝试物理空间射线（命中带碰撞体的地面/建筑）
	var world_3d := scene_root.get_world_3d()
	if world_3d != null:
		var space := world_3d.direct_space_state
		if space != null:
			var query := PhysicsRayQueryParameters3D.create(ray_origin, ray_origin + ray_dir * 500.0)
			query.collide_with_areas = false
			query.collide_with_bodies = true
			var res := space.intersect_ray(query)
			if not res.is_empty():
				return {"hit": true, "position": res["position"]}

	# 2. 兜底：对场景内所有可见 MeshInstance3D 做 AABB 射线求交（支持纯 .glb 无碰撞体贴面）
	return _occupancy.raycast_scene_visual_surface(scene_root, ray_origin, ray_dir, _preview_root, 500.0)


func _place_active_rule_with_undo(scene_root: Node3D) -> void:
	if active_rule == null or active_rule.source_path.is_empty():
		return
	if not ResourceLoader.exists(active_rule.source_path):
		status_message_changed.emit("资源不存在：%s" % active_rule.source_path)
		return

	var packed := ResourceLoader.load(active_rule.source_path) as PackedScene
	if packed == null:
		status_message_changed.emit("无法实例化资源：%s" % active_rule.source_path)
		return

	var instance := packed.instantiate()
	if not (instance is Node3D):
		if instance != null:
			instance.free()
		status_message_changed.emit("资产根节点不是 Node3D：%s" % active_rule.source_path)
		return

	var node3d := instance as Node3D
	var mode := get_effective_placement_mode()
	var rot_rad := -deg_to_rad(90.0 * float(rotation_steps))

	# Decor 可选随机微旋转与微缩放
	var final_scale := Vector3.ONE
	if active_rule.layer == PlaceableRule.LayerType.DECOR or mode == PlaceableRule.PlacementMode.FREE:
		if active_rule.allow_random_rotation and active_rule.random_rotation_range_deg > 0.0:
			rot_rad += deg_to_rad(randf_range(-active_rule.random_rotation_range_deg, active_rule.random_rotation_range_deg))
		if active_rule.allow_random_scale:
			var s := randf_range(
				minf(active_rule.random_scale_min, active_rule.random_scale_max),
				maxf(active_rule.random_scale_min, active_rule.random_scale_max)
			)
			final_scale = Vector3(s, s, s)

	node3d.name = _make_clean_node_name(active_rule.asset_id)
	node3d.position = _hover_world_pos
	node3d.rotation = Vector3(0.0, rot_rad, 0.0)
	node3d.scale = final_scale

	# 写入轻量元数据用于重建占位、吸管吸取与规则溯源
	node3d.set_meta(GridOccupancyTracker.META_RULE_ID, active_rule.asset_id)
	node3d.set_meta(GridOccupancyTracker.META_LAYER, int(active_rule.layer))
	node3d.set_meta(GridOccupancyTracker.META_ROT_STEPS, rotation_steps)
	node3d.set_meta(GridOccupancyTracker.META_SOURCE_PATH, active_rule.source_path)
	node3d.set_meta(GridOccupancyTracker.META_MODE, mode)
	node3d.set_meta(GridOccupancyTracker.META_HEIGHT_Y, current_height_y)

	var packed_cells := PackedVector2Array()
	for hc in _hover_half_cells:
		packed_cells.append(Vector2(hc.x, hc.y))
	node3d.set_meta(GridOccupancyTracker.META_HALF_CELLS, packed_cells)

	var undo_redo := _plugin.get_undo_redo()
	undo_redo.create_action("GridBuilder: 放置 %s" % active_rule.display_name)

	# 确保 MapRoot 与目标层容器存在（纳入同一 UndoRedo 事务）
	var map_root := scene_root.get_node_or_null(_config.map_root_name) as Node3D
	var created_map_root := false
	if map_root == null:
		map_root = Node3D.new()
		map_root.name = _config.map_root_name
		created_map_root = true
		undo_redo.add_do_method(scene_root, "add_child", map_root, true)
		undo_redo.add_do_property(map_root, "owner", scene_root)
		undo_redo.add_do_reference(map_root)
		undo_redo.add_undo_method(scene_root, "remove_child", map_root)

	var layer_name := active_rule.get_layer_node_name()
	var layer_container: Node3D = null if created_map_root else (map_root.get_node_or_null(layer_name) as Node3D)
	if layer_container == null:
		layer_container = Node3D.new()
		layer_container.name = layer_name
		undo_redo.add_do_method(map_root, "add_child", layer_container, true)
		undo_redo.add_do_property(layer_container, "owner", scene_root)
		undo_redo.add_do_reference(layer_container)
		undo_redo.add_undo_method(map_root, "remove_child", layer_container)

	undo_redo.add_do_method(layer_container, "add_child", node3d, true)
	undo_redo.add_do_property(node3d, "owner", scene_root)
	undo_redo.add_do_reference(node3d)
	undo_redo.add_undo_method(layer_container, "remove_child", node3d)
	undo_redo.add_do_method(self, "_on_scene_mutated")
	undo_redo.add_undo_method(self, "_on_scene_mutated")
	undo_redo.commit_action()

	status_message_changed.emit("已放置：%s -> %s/%s" % [active_rule.display_name, _config.map_root_name, layer_name])


func _erase_node_with_undo(target: Node3D, scene_root: Node) -> void:
	if not is_instance_valid(target):
		return
	var parent := target.get_parent()
	if parent == null:
		return
	var idx := target.get_index()
	var target_name := target.name

	var undo_redo := _plugin.get_undo_redo()
	undo_redo.create_action("GridBuilder: 删除 %s" % target_name)
	undo_redo.add_do_method(parent, "remove_child", target)
	undo_redo.add_undo_method(parent, "add_child", target)
	undo_redo.add_undo_method(parent, "move_child", target, idx)
	undo_redo.add_undo_property(target, "owner", scene_root)
	undo_redo.add_undo_reference(target)
	undo_redo.add_do_method(self, "_on_scene_mutated")
	undo_redo.add_undo_method(self, "_on_scene_mutated")
	undo_redo.commit_action()

	_hover_erase_target = null
	_draw_erase_highlight(null)
	status_message_changed.emit("已删除：%s（支持 Ctrl+Z 撤销）" % target_name)


func _handle_eyedropper(picked: Node3D) -> void:
	var rule_id := ""
	if picked.has_meta(GridOccupancyTracker.META_RULE_ID):
		rule_id = str(picked.get_meta(GridOccupancyTracker.META_RULE_ID))
	elif not picked.scene_file_path.is_empty():
		for rid in _rules_by_id.keys():
			var r: PlaceableRule = _rules_by_id[rid]
			if r.source_path == picked.scene_file_path:
				rule_id = rid
				break

	if rule_id.is_empty() or not _rules_by_id.has(rule_id):
		status_message_changed.emit("吸管命中的节点未关联已知资产规则：%s" % picked.name)
		return

	var rot_steps := int(picked.get_meta(GridOccupancyTracker.META_ROT_STEPS, 0))
	var height_y := float(picked.get_meta(GridOccupancyTracker.META_HEIGHT_Y, picked.global_position.y))

	rotation_steps = posmod(rot_steps, 4)
	current_height_y = height_y
	tool_mode = ToolMode.PLACE
	set_active_rule(_rules_by_id[rule_id], false)
	eyedropper_picked.emit(rule_id, rotation_steps, current_height_y)
	status_message_changed.emit("吸管已吸取：%s（旋转 %d°，Y=%.2fm）" % [active_rule.display_name, rotation_steps * 90, current_height_y])


func _ensure_preview_nodes() -> void:
	var scene_root := EditorInterface.get_edited_scene_root()
	if not (scene_root is Node3D):
		return
	if is_instance_valid(_preview_root) and _preview_owner_scene == scene_root:
		return

	cleanup_preview()
	_preview_owner_scene = scene_root

	_preview_root = Node3D.new()
	_preview_root.name = PREVIEW_ROOT_NAME
	_preview_root.top_level = true
	scene_root.add_child(_preview_root, false, Node.INTERNAL_MODE_BACK)

	_ghost_holder = Node3D.new()
	_ghost_holder.name = "GhostHolder"
	_preview_root.add_child(_ghost_holder)

	_footprint_mesh_node = MeshInstance3D.new()
	_footprint_mesh_node.name = "FootprintIndicator"
	_footprint_mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_preview_root.add_child(_footprint_mesh_node)

	_grid_lines_node = MeshInstance3D.new()
	_grid_lines_node.name = "ReferenceGridLines"
	_grid_lines_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_preview_root.add_child(_grid_lines_node)

	_erase_highlight_node = MeshInstance3D.new()
	_erase_highlight_node.name = "EraseHighlight"
	_erase_highlight_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_preview_root.add_child(_erase_highlight_node)


func _rebuild_ghost_mesh() -> void:
	if not is_instance_valid(_ghost_holder):
		return
	if is_instance_valid(_ghost_instance):
		_ghost_instance.queue_free()
		_ghost_instance = null
	_ghost_rule_id = ""

	if active_rule == null or active_rule.source_path.is_empty():
		return
	if not ResourceLoader.exists(active_rule.source_path):
		return

	var packed := ResourceLoader.load(active_rule.source_path) as PackedScene
	if packed == null:
		return
	var inst := packed.instantiate()
	if not (inst is Node3D):
		if inst != null:
			inst.free()
		return

	_ghost_instance = inst as Node3D
	_ghost_rule_id = active_rule.asset_id
	_strip_physics_and_scripts(_ghost_instance)
	_ghost_holder.add_child(_ghost_instance)
	_apply_ghost_material(_ghost_instance, true)


func _strip_physics_and_scripts(node: Node) -> void:
	node.set_script(null)
	if node is CollisionShape3D:
		(node as CollisionShape3D).disabled = true
	elif node is CollisionObject3D:
		(node as CollisionObject3D).collision_layer = 0
		(node as CollisionObject3D).collision_mask = 0
	elif node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for child in node.get_children():
		_strip_physics_and_scripts(child)


func _apply_ghost_material(node: Node, is_valid: bool) -> void:
	if not is_instance_valid(node):
		return
	var mat := _ghost_valid_mat if is_valid else _ghost_invalid_mat
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).material_override = mat
	for child in node.get_children():
		_apply_ghost_material(child, is_valid)


func _draw_footprint_indicator(
	mode: int,
	rotated_fp: Vector2i,
	hit_pos: Vector3,
	rot_rad: float,
	is_valid: bool
) -> void:
	if not is_instance_valid(_footprint_mesh_node):
		return
	_footprint_mesh_node.visible = true

	var mesh := ImmediateMesh.new()
	var mat := _footprint_valid_mat if is_valid else _footprint_invalid_mat
	mesh.surface_begin(Mesh.PRIMITIVE_LINES, mat)

	var y := (hit_pos.y if mode == PlaceableRule.PlacementMode.FREE else current_height_y) + 0.04
	var cell_size := maxf(0.1, _config.cell_size)

	if mode == PlaceableRule.PlacementMode.FREE:
		# 自由模式绘制脚底圆形准星 + 朝向箭头
		var radius := maxf(0.45, maxf(active_rule.measured_aabb_size.x, active_rule.measured_aabb_size.z) * 0.5)
		var segs := 24
		for i in range(segs):
			var a0 := TAU * float(i) / float(segs)
			var a1 := TAU * float(i + 1) / float(segs)
			mesh.surface_add_vertex(Vector3(hit_pos.x + cos(a0) * radius, y, hit_pos.z + sin(a0) * radius))
			mesh.surface_add_vertex(Vector3(hit_pos.x + cos(a1) * radius, y, hit_pos.z + sin(a1) * radius))
		_add_direction_arrow(mesh, Vector3(hit_pos.x, y, hit_pos.z), rot_rad, radius * 0.85)
	else:
		# 网格/半格模式绘制外框 + 内部逐格分割线 + 冲突交叉线 + 朝向箭头
		var center := GridOccupancyTracker.half_anchor_to_world_center(_hover_anchor, rotated_fp, y, _config)
		var width := float(rotated_fp.x) * cell_size
		var depth := float(rotated_fp.y) * cell_size
		var min_x := center.x - width * 0.5
		var max_x := center.x + width * 0.5
		var min_z := center.z - depth * 0.5
		var max_z := center.z + depth * 0.5

		# 外框（双层抬高线框，远近都清晰）
		for lift: float in [0.0, 0.06]:
			var ly: float = y + lift
			_add_rect_lines(mesh, min_x, max_x, min_z, max_z, ly)

		# 内部网格分割线
		for ix in range(1, rotated_fp.x):
			var lx := min_x + float(ix) * cell_size
			mesh.surface_add_vertex(Vector3(lx, y, min_z))
			mesh.surface_add_vertex(Vector3(lx, y, max_z))
		for iz in range(1, rotated_fp.y):
			var lz := min_z + float(iz) * cell_size
			mesh.surface_add_vertex(Vector3(min_x, y, lz))
			mesh.surface_add_vertex(Vector3(max_x, y, lz))

		# 冲突时绘制红色 X 交叉警示线
		if not is_valid:
			mesh.surface_add_vertex(Vector3(min_x, y + 0.05, min_z))
			mesh.surface_add_vertex(Vector3(max_x, y + 0.05, max_z))
			mesh.surface_add_vertex(Vector3(max_x, y + 0.05, min_z))
			mesh.surface_add_vertex(Vector3(min_x, y + 0.05, max_z))

		# 朝向指示箭头（-Z 为默认正向）
		_add_direction_arrow(mesh, Vector3(center.x, y + 0.03, center.z), rot_rad, minf(width, depth) * 0.38)

	mesh.surface_end()
	_footprint_mesh_node.mesh = mesh


func _draw_reference_grid(around_pos: Vector3, height_y: float) -> void:
	if not is_instance_valid(_grid_lines_node):
		return
	_grid_lines_node.visible = true

	var cell_size := maxf(0.1, _config.cell_size)
	var center_cx := floori((around_pos.x - _config.grid_origin.x) / cell_size)
	var center_cz := floori((around_pos.z - _config.grid_origin.z) / cell_size)
	var radius_cells := 6
	var y := height_y + 0.015

	var min_x := _config.grid_origin.x + float(center_cx - radius_cells) * cell_size
	var max_x := _config.grid_origin.x + float(center_cx + radius_cells + 1) * cell_size
	var min_z := _config.grid_origin.z + float(center_cz - radius_cells) * cell_size
	var max_z := _config.grid_origin.z + float(center_cz + radius_cells + 1) * cell_size

	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_LINES, _grid_line_mat)

	for ix in range(center_cx - radius_cells, center_cx + radius_cells + 2):
		var x := _config.grid_origin.x + float(ix) * cell_size
		mesh.surface_add_vertex(Vector3(x, y, min_z))
		mesh.surface_add_vertex(Vector3(x, y, max_z))

	for iz in range(center_cz - radius_cells, center_cz + radius_cells + 2):
		var z := _config.grid_origin.z + float(iz) * cell_size
		mesh.surface_add_vertex(Vector3(min_x, y, z))
		mesh.surface_add_vertex(Vector3(max_x, y, z))

	mesh.surface_end()
	_grid_lines_node.mesh = mesh


func _draw_erase_highlight(target: Node3D) -> void:
	if not is_instance_valid(_erase_highlight_node):
		return
	if not is_instance_valid(target):
		_erase_highlight_node.visible = false
		return

	_erase_highlight_node.visible = true
	var aabb := GridOccupancyTracker.compute_node_world_aabb(target)
	if aabb.size.length_squared() <= 0.000001:
		aabb = AABB(target.global_position - Vector3(0.5, 0.5, 0.5), Vector3(1.0, 1.0, 1.0))
	aabb = aabb.grow(0.06)

	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_LINES, _erase_mat)
	var p := aabb.position
	var e := aabb.end
	_add_rect_lines(mesh, p.x, e.x, p.z, e.z, p.y)
	_add_rect_lines(mesh, p.x, e.x, p.z, e.z, e.y)
	for corner: Vector2 in [Vector2(p.x, p.z), Vector2(e.x, p.z), Vector2(e.x, e.z), Vector2(p.x, e.z)]:
		mesh.surface_add_vertex(Vector3(corner.x, p.y, corner.y))
		mesh.surface_add_vertex(Vector3(corner.x, e.y, corner.y))
	mesh.surface_end()
	_erase_highlight_node.mesh = mesh


static func _add_rect_lines(mesh: ImmediateMesh, min_x: float, max_x: float, min_z: float, max_z: float, y: float) -> void:
	mesh.surface_add_vertex(Vector3(min_x, y, min_z))
	mesh.surface_add_vertex(Vector3(max_x, y, min_z))
	mesh.surface_add_vertex(Vector3(max_x, y, min_z))
	mesh.surface_add_vertex(Vector3(max_x, y, max_z))
	mesh.surface_add_vertex(Vector3(max_x, y, max_z))
	mesh.surface_add_vertex(Vector3(min_x, y, max_z))
	mesh.surface_add_vertex(Vector3(min_x, y, max_z))
	mesh.surface_add_vertex(Vector3(min_x, y, min_z))


static func _add_direction_arrow(mesh: ImmediateMesh, center: Vector3, rot_rad: float, length: float) -> void:
	var forward := Basis(Vector3.UP, rot_rad) * Vector3(0.0, 0.0, -1.0)
	var right := Basis(Vector3.UP, rot_rad) * Vector3(1.0, 0.0, 0.0)
	var tip := center + forward * length
	var tail := center - forward * (length * 0.4)
	var head_l := tip - forward * (length * 0.35) - right * (length * 0.25)
	var head_r := tip - forward * (length * 0.35) + right * (length * 0.25)
	mesh.surface_add_vertex(tail)
	mesh.surface_add_vertex(tip)
	mesh.surface_add_vertex(tip)
	mesh.surface_add_vertex(head_l)
	mesh.surface_add_vertex(tip)
	mesh.surface_add_vertex(head_r)


func _ensure_valid_editor_selection() -> void:
	# 确保场景中有节点被选中，这样 Godot 才会将 3D 视口输入转发给 EditorPlugin._forward_3d_gui_input
	var selection := EditorInterface.get_selection()
	if selection == null:
		return
	var selected := selection.get_selected_nodes()
	if selected.is_empty():
		var scene_root := EditorInterface.get_edited_scene_root()
		if scene_root != null:
			selection.add_node(scene_root)


static func _make_clean_node_name(asset_id: String) -> String:
	var parts := asset_id.split("__")
	var base := parts[parts.size() - 1] if not parts.is_empty() else "PlacedAsset"
	return base.to_pascal_case()
