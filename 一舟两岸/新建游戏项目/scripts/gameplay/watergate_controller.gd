class_name WatergateController
extends Node3D
## 《一舟两岸》北水闸耐久与夹伤控制器
## 职责：
## 1. 绑定主战场 NorthWatergate 节点（自动同步 battle_map.set_watergate_state 升降门叶与碰撞体）；
## 2. 维护水闸血量耐久与 3D 顶部分段简洁血条；归零后永久损坏常开且不可再控；
## 3. 开关切换 toggle_gate()：关门瞬间检测门洞内敌兵与敌船，造成夹伤扣血 + 击退，若强夹船只则水闸承受少量反伤。

signal gate_state_changed(is_open: bool, is_destroyed: bool)
signal gate_hp_changed(hp: int, max_hp: int)
signal gate_destroyed()
signal gate_crushed_targets(enemy_hits: int, boat_clamped: bool)

var battle_map: Node3D = null
var grid_manager: RiverGridManager = null
var balance: GameplayBalance = null

var max_hp: int = 24
var hp: int = 24
var is_open: bool = true
var is_destroyed: bool = false

var _gate_node: Node3D = null
var _toggle_cd: float = 0.0
var _selected_highlight: bool = false

var _hp_bar_root: Node3D = null
var _hp_fill_mesh: MeshInstance3D = null
var _hp_fill_mat: StandardMaterial3D = null
var _status_label: Label3D = null
var _select_outline: MeshInstance3D = null


func setup(p_battle_map: Node3D, p_grid: RiverGridManager, p_balance: GameplayBalance) -> void:
	battle_map = p_battle_map
	grid_manager = p_grid
	balance = p_balance if p_balance != null else GameplayBalance.new()
	max_hp = balance.watergate_max_hp
	hp = max_hp
	is_open = true
	is_destroyed = false
	_toggle_cd = 0.0

	if battle_map:
		_gate_node = battle_map.get_node_or_null("Stage/NorthWallAndWatergate/NorthWatergate") as Node3D
		if _gate_node == null:
			_gate_node = battle_map.get_node_or_null("Stage/NorthWallAndWatergate/NorthWestWatergate") as Node3D

	if grid_manager:
		var mid_col := 3
		if not grid_manager.watergate_cols.is_empty():
			mid_col = grid_manager.watergate_cols[grid_manager.watergate_cols.size() / 2]
		var center := grid_manager.grid_to_world(Vector2i(mid_col, grid_manager.watergate_row), grid_manager.water_y)
		# 若为偶数宽 4 格，取水闸中心
		if grid_manager.watergate_cols.size() >= 2:
			var first_w := grid_manager.grid_to_world(Vector2i(grid_manager.watergate_cols[0], grid_manager.watergate_row), grid_manager.water_y)
			var last_w := grid_manager.grid_to_world(Vector2i(grid_manager.watergate_cols[grid_manager.watergate_cols.size() - 1], grid_manager.watergate_row), grid_manager.water_y)
			center = (first_w + last_w) * 0.5
		global_position = center

	_build_3d_ui()
	_apply_gate_state_to_world()
	_refresh_ui()
	gate_hp_changed.emit(hp, max_hp)
	gate_state_changed.emit(is_open, is_destroyed)


func _build_3d_ui() -> void:
	if _hp_bar_root != null and is_instance_valid(_hp_bar_root):
		_hp_bar_root.queue_free()
		_hp_bar_root = null
	if _select_outline != null and is_instance_valid(_select_outline):
		_select_outline.queue_free()
		_select_outline = null

	_hp_bar_root = Node3D.new()
	_hp_bar_root.name = "WatergateHpBar"
	_hp_bar_root.position = Vector3(0.0, 4.35, 0.0)
	add_child(_hp_bar_root)

	var bg := MeshInstance3D.new()
	var bg_q := QuadMesh.new()
	bg_q.size = Vector2(3.4, 0.34)
	bg.mesh = bg_q
	var bg_mat := StandardMaterial3D.new()
	bg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bg_mat.albedo_color = Color(0.06, 0.07, 0.10, 0.88)
	bg_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bg_mat.no_depth_test = true
	bg_mat.render_priority = 8
	bg.material_override = bg_mat
	bg.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_hp_bar_root.add_child(bg)

	_hp_fill_mesh = MeshInstance3D.new()
	var fill_q := QuadMesh.new()
	fill_q.size = Vector2(3.26, 0.22)
	_hp_fill_mesh.mesh = fill_q
	_hp_fill_mesh.position = Vector3(0.0, 0.0, 0.01)
	_hp_fill_mat = StandardMaterial3D.new()
	_hp_fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_hp_fill_mat.albedo_color = Color(0.28, 0.82, 0.56, 1.0)
	_hp_fill_mat.no_depth_test = true
	_hp_fill_mat.render_priority = 9
	_hp_fill_mesh.material_override = _hp_fill_mat
	_hp_fill_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_hp_bar_root.add_child(_hp_fill_mesh)

	_status_label = Label3D.new()
	_status_label.position = Vector3(0.0, 0.44, 0.0)
	_status_label.font_size = 38
	_status_label.outline_size = 10
	_status_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_status_label.no_depth_test = true
	_hp_bar_root.add_child(_status_label)

	# 选中高亮框
	_select_outline = MeshInstance3D.new()
	var box := BoxMesh.new()
	var width := float(maxi(grid_manager.watergate_cols.size(), 4)) * (grid_manager.cell_size if grid_manager else 2.5)
	box.size = Vector3(width, 0.18, (grid_manager.cell_size if grid_manager else 2.5) * 0.85)
	_select_outline.mesh = box
	_select_outline.position = Vector3(0.0, 0.25, 0.0)
	var sel_mat := StandardMaterial3D.new()
	sel_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sel_mat.albedo_color = Color(0.98, 0.84, 0.22, 0.52)
	sel_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_select_outline.material_override = sel_mat
	_select_outline.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_select_outline.visible = false
	add_child(_select_outline)


func set_selected_highlight(enabled: bool) -> void:
	_selected_highlight = enabled
	if _select_outline:
		_select_outline.visible = enabled and not is_destroyed


func toggle_gate() -> bool:
	if is_destroyed or _toggle_cd > 0.0:
		return false
	_toggle_cd = balance.watergate_toggle_cooldown if balance else 0.55
	is_open = not is_open
	_apply_gate_state_to_world()
	_play_sfx("watergate_mech")

	if not is_open:
		_perform_crush_check()

	_refresh_ui()
	gate_state_changed.emit(is_open, is_destroyed)
	return true


func force_open() -> void:
	if is_open:
		return
	is_open = true
	_apply_gate_state_to_world()
	_refresh_ui()
	gate_state_changed.emit(is_open, is_destroyed)


func apply_siege_damage(amount: int) -> void:
	if is_destroyed or amount <= 0:
		return
	hp = maxi(hp - amount, 0)
	_refresh_ui()
	gate_hp_changed.emit(hp, max_hp)
	if hp <= 0:
		is_destroyed = true
		is_open = true
		_selected_highlight = false
		if _select_outline:
			_select_outline.visible = false
		_apply_gate_state_to_world()
		_refresh_ui()
		gate_destroyed.emit()
		gate_state_changed.emit(is_open, is_destroyed)


func _apply_gate_state_to_world() -> void:
	if grid_manager:
		grid_manager.set_watergate_open(is_open)
	if battle_map and battle_map.has_method("set_watergate_state"):
		battle_map.call("set_watergate_state", "open" if is_open else "closed")


func _perform_crush_check() -> void:
	if grid_manager == null:
		return
	var enemy_hits := 0
	var boat_clamped := false
	var crush_dmg := balance.watergate_crush_damage if balance else 2

	# 1. 检测门洞内敌兵：造成夹伤 + 向南/北轻微击退
	for e in get_tree().get_nodes_in_group("combat_enemies"):
		if not is_instance_valid(e) or not (e is Node3D):
			continue
		if e.has_method("is_alive_target") and not bool(e.call("is_alive_target")):
			continue
		var en := e as Node3D
		var cell := grid_manager.world_to_grid(en.global_position)
		if grid_manager.is_watergate_cell(cell):
			var push_dir := Vector3(0.0, 0.0, -1.0) if en.global_position.z < global_position.z else Vector3(0.0, 0.0, 1.0)
			if e.has_method("apply_combat_hit"):
				e.call("apply_combat_hit", crush_dmg, push_dir, grid_manager.cell_size * 0.65, true, false, false)
				enemy_hits += 1

	# 2. 检测门洞内是否有船只被强夹：对船上敌兵补夹伤，同时水闸自身承受少量反伤
	var clamped_boats: Array[Node3D] = []
	for col in grid_manager.watergate_cols:
		var b := grid_manager.get_boat_at_cell(Vector2i(col, grid_manager.watergate_row))
		if b != null and not (b in clamped_boats):
			clamped_boats.append(b)

	if not clamped_boats.is_empty():
		boat_clamped = true
		var self_dmg := balance.watergate_clamp_boat_self_damage if balance else 2
		if self_dmg > 0:
			apply_siege_damage(self_dmg)

	if enemy_hits > 0 or boat_clamped:
		var impact_ctrl := get_tree().get_first_node_in_group("impact_frame_controller")
		if impact_ctrl and impact_ctrl.has_method("trigger_camera_shake"):
			impact_ctrl.call("trigger_camera_shake", 0.14, 0.12)
		gate_crushed_targets.emit(enemy_hits, boat_clamped)


func _refresh_ui() -> void:
	var ratio := clampf(float(hp) / float(maxi(max_hp, 1)), 0.0, 1.0)
	if _hp_fill_mesh:
		_hp_fill_mesh.scale.x = maxf(ratio, 0.001)
		_hp_fill_mesh.position.x = -1.63 * (1.0 - ratio)
	if _hp_fill_mat:
		if is_destroyed:
			_hp_fill_mat.albedo_color = Color(0.45, 0.45, 0.48, 0.7)
		elif ratio < 0.35:
			_hp_fill_mat.albedo_color = Color(0.95, 0.24, 0.18, 1.0)
		elif ratio < 0.65:
			_hp_fill_mat.albedo_color = Color(0.96, 0.74, 0.22, 1.0)
		else:
			_hp_fill_mat.albedo_color = Color(0.28, 0.84, 0.56, 1.0)

	if _status_label:
		if is_destroyed:
			_status_label.text = "北水闸已毁（常开）"
			_status_label.modulate = Color(1.0, 0.35, 0.28)
		else:
			var st := "开启" if is_open else "关闭阻敌"
			_status_label.text = "北水闸 [%s] %d/%d" % [st, hp, max_hp]
			_status_label.modulate = Color(0.86, 0.96, 1.0) if is_open else Color(1.0, 0.86, 0.32)


func _process(delta: float) -> void:
	if _toggle_cd > 0.0:
		_toggle_cd = maxf(_toggle_cd - delta, 0.0)
	if _hp_bar_root and get_viewport():
		var cam := get_viewport().get_camera_3d()
		if cam:
			_hp_bar_root.global_basis = cam.global_basis


func _play_sfx(event_id: String, vol_db: float = 0.0) -> void:
	var am := get_node_or_null("/root/AudioManager")
	if am and am.has_method("play_sfx"):
		am.call("play_sfx", event_id, vol_db, 1.0)
