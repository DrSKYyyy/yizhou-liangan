class_name CrewUnit
extends Node3D
## 《一舟两岸》玩家 2 派出的水军船手
## 职责：
## 1. 清晰 3D 占位人物（青蓝水军服 + 笠帽 + 选中光圈 + 断路“!”气泡）；
## 2. 订阅 RiverGridManager.grid_changed，实时 A* 动态重算路径；
## 3. 目标船移动时自动追踪其最新格位；断路时当帧原地停止等待（绝不走入水中），通路恢复立刻续跑；
## 4. 抵达目标无主船自动登船接管并转为该船驻守船手；支持中途被 P2 点击改道；途中被敌击杀则接管失败。

signal arrived_and_boarded(crew: CrewUnit, boat: BoatEntity)
signal crew_killed(crew: CrewUnit)
signal path_blocked_changed(crew: CrewUnit, is_blocked: bool)

var grid_manager: RiverGridManager = null
var balance: GameplayBalance = null

var max_hp: int = 2
var hp: int = 2
var target_boat: BoatEntity = null
var target_cell: Vector2i = Vector2i.ZERO
var has_target_boat: bool = false

var _path: Array[Vector2i] = []
var _path_index: int = 0
var _is_blocked: bool = false
var _is_selected: bool = false
var _dead: bool = false
var _hit_flash_timer: float = 0.0
var _walk_bob_t: float = 0.0

var _visual_root: Node3D = null
var _body_mat: StandardMaterial3D = null
var _select_ring: MeshInstance3D = null
var _blocked_label: Label3D = null
var _hp_label: Label3D = null


func setup(
	p_grid: RiverGridManager,
	p_balance: GameplayBalance,
	start_world: Vector3,
	p_target_boat: BoatEntity = null,
	p_target_cell: Vector2i = Vector2i.ZERO
) -> void:
	grid_manager = p_grid
	balance = p_balance if p_balance != null else GameplayBalance.new()
	max_hp = balance.crew_max_hp
	hp = max_hp
	global_position = start_world

	add_to_group("crew_units")
	_build_visuals()

	if grid_manager and not grid_manager.grid_changed.is_connected(_on_grid_changed):
		grid_manager.grid_changed.connect(_on_grid_changed)

	if p_target_boat != null and is_instance_valid(p_target_boat):
		set_destination_boat(p_target_boat)
	else:
		set_destination_cell(p_target_cell)


func _exit_tree() -> void:
	if grid_manager and is_instance_valid(grid_manager) and grid_manager.grid_changed.is_connected(_on_grid_changed):
		grid_manager.grid_changed.disconnect(_on_grid_changed)


func _build_visuals() -> void:
	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	add_child(_visual_root)

	# 躯干（水军青蓝号衣）
	var body := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.22
	cap.height = 0.78
	body.mesh = cap
	body.position = Vector3(0.0, 0.58, 0.0)
	_body_mat = StandardMaterial3D.new()
	_body_mat.albedo_color = Color(0.14, 0.56, 0.86)
	body.material_override = _body_mat
	_visual_root.add_child(body)

	# 头部
	var head := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.16
	sph.height = 0.32
	head.mesh = sph
	head.position = Vector3(0.0, 1.06, 0.0)
	var head_mat := StandardMaterial3D.new()
	head_mat.albedo_color = Color(0.92, 0.78, 0.64)
	head.material_override = head_mat
	_visual_root.add_child(head)

	# 水军竹笠帽
	var hat := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.04
	cone.bottom_radius = 0.36
	cone.height = 0.18
	hat.mesh = cone
	hat.position = Vector3(0.0, 1.24, 0.0)
	var hat_mat := StandardMaterial3D.new()
	hat_mat.albedo_color = Color(0.84, 0.72, 0.40)
	hat.material_override = hat_mat
	_visual_root.add_child(hat)

	# 选中光圈
	_select_ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.42
	torus.outer_radius = 0.54
	_select_ring.mesh = torus
	_select_ring.position = Vector3(0.0, 0.06, 0.0)
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.albedo_color = Color(0.24, 0.96, 0.58, 0.92)
	ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_select_ring.material_override = ring_mat
	_select_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_select_ring.visible = false
	add_child(_select_ring)

	# 断路“!”提示气泡
	_blocked_label = Label3D.new()
	_blocked_label.name = "BlockedBadge"
	_blocked_label.text = "! 断路等待"
	_blocked_label.position = Vector3(0.0, 1.72, 0.0)
	_blocked_label.font_size = 38
	_blocked_label.outline_size = 10
	_blocked_label.modulate = Color(1.0, 0.84, 0.20, 1.0)
	_blocked_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_blocked_label.no_depth_test = true
	_blocked_label.visible = false
	add_child(_blocked_label)

	# 简洁血量标识
	_hp_label = Label3D.new()
	_hp_label.name = "HpBadge"
	_hp_label.position = Vector3(0.0, 1.46, 0.0)
	_hp_label.font_size = 28
	_hp_label.outline_size = 8
	_hp_label.modulate = Color(0.45, 0.92, 1.0, 1.0)
	_hp_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_hp_label.no_depth_test = true
	add_child(_hp_label)
	_refresh_hp_badge()


func set_selected(selected: bool) -> void:
	_is_selected = selected
	if _select_ring:
		_select_ring.visible = selected


func set_destination_boat(boat: BoatEntity) -> void:
	target_boat = boat
	has_target_boat = is_instance_valid(boat)
	if has_target_boat:
		target_cell = boat.get_anchor_cell()
	recalculate_path()


func set_destination_cell(cell: Vector2i) -> void:
	target_boat = null
	has_target_boat = false
	target_cell = cell
	recalculate_path()


func _on_grid_changed() -> void:
	if _dead:
		return
	recalculate_path()


func recalculate_path() -> void:
	if grid_manager == null or _dead:
		return
	var cur_cell := grid_manager.world_to_grid(global_position)
	# 如果当前脚下正好没注册行走格，尝试钳制到最近相邻可行走格
	if not grid_manager.is_cell_walkable_for_crew(cur_cell):
		cur_cell = _find_nearest_walkable_neighbor(cur_cell)

	var new_path: Array[Vector2i] = []
	if has_target_boat:
		if not is_instance_valid(target_boat):
			has_target_boat = false
			_set_blocked(true)
			_path.clear()
			return
		var goal_cells := target_boat.get_occupied_cells()
		new_path = grid_manager.find_crew_path_to_any(cur_cell, goal_cells)
	else:
		new_path = grid_manager.find_crew_path(cur_cell, target_cell)

	if new_path.is_empty():
		_path.clear()
		_path_index = 0
		_set_blocked(true)
	else:
		_path = new_path
		_path_index = 1 if _path.size() > 1 else 0
		_set_blocked(false)


func _find_nearest_walkable_neighbor(cell: Vector2i) -> Vector2i:
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var n: Vector2i = cell + (d as Vector2i)
		if grid_manager.is_cell_walkable_for_crew(n):
			return n
	return cell


func _set_blocked(blocked: bool) -> void:
	if _is_blocked == blocked:
		return
	_is_blocked = blocked
	if _blocked_label:
		_blocked_label.visible = blocked
	path_blocked_changed.emit(self, blocked)


func is_blocked() -> bool:
	return _is_blocked


func is_alive() -> bool:
	return not _dead


func apply_enemy_damage(dmg: int) -> void:
	if _dead:
		return
	hp = maxi(hp - maxi(dmg, 1), 0)
	_hit_flash_timer = 0.16
	if _body_mat:
		_body_mat.albedo_color = Color(1.0, 0.35, 0.28)
	_refresh_hp_badge()
	if hp <= 0:
		_die()


func _die() -> void:
	if _dead:
		return
	_dead = true
	crew_killed.emit(self)
	queue_free()


func _refresh_hp_badge() -> void:
	if not _hp_label:
		return
	var s := ""
	for i in range(max_hp):
		s += "●" if i < hp else "○"
	_hp_label.text = s


func _physics_process(delta: float) -> void:
	if _dead or grid_manager == null:
		return

	if _hit_flash_timer > 0.0:
		_hit_flash_timer -= delta
		if _hit_flash_timer <= 0.0 and _body_mat:
			_body_mat.albedo_color = Color(0.14, 0.56, 0.86)

	# 若目标船已被抢回/消失，仍允许走到该格或等待改道
	if has_target_boat and not is_instance_valid(target_boat):
		has_target_boat = false
		_set_blocked(true)
		return

	# 检查是否已踩在目标无主船上 -> 自动登船接管
	if has_target_boat and is_instance_valid(target_boat):
		var cur_cell := grid_manager.world_to_grid(global_position)
		if cur_cell in target_boat.get_occupied_cells():
			_try_board_target_boat()
			return

	# 断路时原地严格停止，绝不走入水中
	if _is_blocked or _path.is_empty():
		return

	var next_cell: Vector2i = _path[clampi(_path_index, 0, _path.size() - 1)]
	# 实时安全校验：如果下一步格子在移动瞬间变空（例如移船/水流），当帧立刻急停并重算！
	if not grid_manager.is_cell_walkable_for_crew(next_cell):
		recalculate_path()
		return

	var target_y := grid_manager.get_walkable_surface_y(next_cell)
	var waypoint := grid_manager.grid_to_world(next_cell, target_y)
	var cur_flat := Vector3(global_position.x, 0.0, global_position.z)
	var dst_flat := Vector3(waypoint.x, 0.0, waypoint.z)
	var diff := dst_flat - cur_flat
	var dist := diff.length()
	var spd := balance.crew_move_speed if balance else 4.2

	if dist <= spd * delta + 0.08:
		global_position = waypoint
		if _path_index < _path.size() - 1:
			_path_index += 1
		else:
			# 到达路径终点
			if has_target_boat and is_instance_valid(target_boat):
				_try_board_target_boat()
			else:
				# 检查终点格上是否正好停着一艘无主船
				var b := grid_manager.get_boat_at_cell(next_cell) as BoatEntity
				if b != null and (b.owner_state == BoatEntity.OwnerState.NEUTRAL or b.owner_state == BoatEntity.OwnerState.TANGHE_TEMP):
					target_boat = b
					has_target_boat = true
					_try_board_target_boat()
				else:
					_path.clear()
	else:
		var dir := diff / dist
		global_position.x += dir.x * spd * delta
		global_position.z += dir.z * spd * delta
		global_position.y = lerpf(global_position.y, target_y, clampf(delta * 14.0, 0.0, 1.0))
		_walk_bob_t += delta * 12.0
		if _visual_root:
			_visual_root.position.y = absf(sin(_walk_bob_t)) * 0.08
			_visual_root.rotation.y = atan2(dir.x, dir.z)


func _try_board_target_boat() -> void:
	if not is_instance_valid(target_boat):
		return
	if target_boat.owner_state == BoatEntity.OwnerState.NEUTRAL or target_boat.owner_state == BoatEntity.OwnerState.TANGHE_TEMP:
		target_boat.on_crew_boarded(null)
		arrived_and_boarded.emit(self, target_boat)
		_dead = true
		queue_free()
	else:
		# 目标船已经被敌方占领或已被其他船手接管：原地停下等待玩家改道
		_path.clear()
		_set_blocked(true)
