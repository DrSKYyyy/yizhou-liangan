class_name BoatEntity
extends Node3D
## 《一舟两岸》统一控制权 1×2 小船实体
## 职责：
## 1. 动态实例化现有 jiajing_ferry_astra.tscn 作为船体模型与物理甲板；
## 2. 统一控制权状态机：ALLY / CAPTIVE_COUNTDOWN / NEUTRAL / ENEMY / TANGHE_TEMP；
## 3. 平滑轴向航行与 90° 旋转，并用真实 delta_pos / 绕枢轴旋转带动甲板上的汤和、船手、敌兵平稳随动；
## 4. 轻量化程序化 3D 状态旗帜与俘虏倒计时环；
## 5. 一船一人制驻守船手管理 & 港湾安全保护判定。

signal owner_state_changed(boat: BoatEntity, old_state: int, new_state: int)
signal captive_countdown_updated(boat: BoatEntity, remaining: float, duration: float)
signal captive_executed(boat: BoatEntity)
signal captive_rescued(boat: BoatEntity)
signal movement_finished(boat: BoatEntity)

const FERRY_SCENE_PATH := "res://scenes/placeables/ferry/jiajing_ferry_astra.tscn"

enum OwnerState {
	ALLY,               ## 己方控制（驻守 1 名船手，P2 可控）
	CAPTIVE_COUNTDOWN,  ## 俘虏倒计时（敌占己方船，倒计时内清敌救回秒变 ALLY，超时处决变 ENEMY）
	NEUTRAL,            ## 无主状态（清敌后等待船手登船或汤和临时划行）
	ENEMY,              ## 敌方控制（敌兵占领中）
	TANGHE_TEMP,        ## 汤和临时控船（汤和站在无主船上可临时划行）
}

## 0 = 纵向（沿 Z 轴占 (col, row) 和 (col, row+1)）；1 = 横向（沿 X 轴占 (col, row) 和 (col+1, row)）
enum Orientation {
	VERTICAL = 0,
	HORIZONTAL = 1,
}

var grid_manager: RiverGridManager = null
var balance: GameplayBalance = null

var boat_id: String = ""
var anchor_cell: Vector2i = Vector2i.ZERO
var orientation: int = Orientation.VERTICAL
var owner_state: int = OwnerState.NEUTRAL
var in_safe_harbor: bool = false

## 一船一人制：当前驻守船手节点引用（可为空）
var stationed_crew: Node3D = null
## 俘虏倒计时剩余秒数
var captive_timer: float = 0.0
var captive_duration: float = 10.0

var _ferry_body: Node3D = null
var _flag_root: Node3D = null
var _flag_banner_mesh: MeshInstance3D = null
var _flag_banner_mat: StandardMaterial3D = null
var _status_ring_mesh: MeshInstance3D = null
var _status_ring_mat: StandardMaterial3D = null
var _captive_label: Label3D = null
var _crew_avatar_root: Node3D = null

# 平滑移动与旋转状态
var _is_moving: bool = false
var _move_start_pos: Vector3 = Vector3.ZERO
var _move_target_pos: Vector3 = Vector3.ZERO
var _move_elapsed: float = 0.0
var _move_duration: float = 0.3

var _is_rotating: bool = false
var _rot_start_y: float = 0.0
var _rot_target_y: float = 0.0
var _rot_elapsed: float = 0.0
var _rot_duration: float = 0.2

var _prev_world_pos: Vector3 = Vector3.ZERO
var _prev_rot_y: float = 0.0
var _bob_phase: float = 0.0
var _blink_time: float = 0.0
var _selected_highlight: bool = false


func setup(
	p_grid: RiverGridManager,
	p_balance: GameplayBalance,
	p_anchor: Vector2i,
	p_orientation: int,
	p_initial_owner: int,
	p_id: String = ""
) -> void:
	grid_manager = p_grid
	balance = p_balance if p_balance != null else GameplayBalance.new()
	anchor_cell = p_anchor
	orientation = p_orientation % 2
	owner_state = p_initial_owner
	boat_id = p_id if p_id != "" else ("Boat_%d" % get_instance_id())
	captive_duration = balance.captive_execute_duration
	_bob_phase = randf() * TAU

	add_to_group("gameplay_boats")
	_build_ferry_visual()
	_build_status_indicators()

	var center := _compute_world_center(anchor_cell, orientation)
	global_position = center
	rotation.y = _orientation_to_yaw(orientation)
	_prev_world_pos = global_position
	_prev_rot_y = rotation.y

	_refresh_safe_harbor_flag()
	_refresh_status_visuals()


func _build_ferry_visual() -> void:
	if _ferry_body != null and is_instance_valid(_ferry_body):
		return
	if ResourceLoader.exists(FERRY_SCENE_PATH):
		var packed := load(FERRY_SCENE_PATH) as PackedScene
		if packed:
			_ferry_body = packed.instantiate() as Node3D
			_ferry_body.name = "FerryModel"
			add_child(_ferry_body)
			return
	# 兜底占位体（若场景资源缺失）
	var fallback := AnimatableBody3D.new()
	fallback.name = "FerryModelFallback"
	fallback.collision_layer = 2
	fallback.collision_mask = 0
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.96, 0.72, 4.52)
	col.shape = box
	col.position = Vector3(0.0, 0.12, 0.0)
	fallback.add_child(col)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.96, 0.45, 4.52)
	mi.mesh = bm
	mi.position = Vector3(0.0, 0.24, 0.0)
	fallback.add_child(mi)
	add_child(fallback)
	_ferry_body = fallback


func _build_status_indicators() -> void:
	_flag_root = Node3D.new()
	_flag_root.name = "StatusFlagRoot"
	_flag_root.position = Vector3(0.0, 0.55, -1.65)
	add_child(_flag_root)

	# 旗杆
	var pole := MeshInstance3D.new()
	var pole_mesh := CylinderMesh.new()
	pole_mesh.top_radius = 0.035
	pole_mesh.bottom_radius = 0.045
	pole_mesh.height = 1.65
	pole.mesh = pole_mesh
	pole.position = Vector3(0.0, 0.82, 0.0)
	var pole_mat := StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.28, 0.20, 0.13)
	pole.material_override = pole_mat
	_flag_root.add_child(pole)

	# 旗面
	_flag_banner_mesh = MeshInstance3D.new()
	var banner := BoxMesh.new()
	banner.size = Vector3(0.72, 0.46, 0.04)
	_flag_banner_mesh.mesh = banner
	_flag_banner_mesh.position = Vector3(0.38, 1.38, 0.0)
	_flag_banner_mat = StandardMaterial3D.new()
	_flag_banner_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flag_banner_mesh.material_override = _flag_banner_mat
	_flag_banner_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flag_root.add_child(_flag_banner_mesh)

	# 船体底部/甲板周围状态环（选中高亮 / 俘虏闪环 / 汤和金环）
	_status_ring_mesh = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 1.25
	torus.outer_radius = 1.42
	_status_ring_mesh.mesh = torus
	_status_ring_mesh.position = Vector3(0.0, 0.54, 0.0)
	_status_ring_mesh.scale = Vector3(0.85, 0.3, 1.68)
	_status_ring_mat = StandardMaterial3D.new()
	_status_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_status_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_status_ring_mesh.material_override = _status_ring_mat
	_status_ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_status_ring_mesh.visible = false
	add_child(_status_ring_mesh)

	# 俘虏倒计时 3D 文字提示
	_captive_label = Label3D.new()
	_captive_label.name = "CaptiveLabel"
	_captive_label.position = Vector3(0.0, 2.35, 0.0)
	_captive_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_captive_label.no_depth_test = true
	_captive_label.font_size = 42
	_captive_label.outline_size = 10
	_captive_label.visible = false
	add_child(_captive_label)

	# 驻守船手在船尾的轻量化剪影（有驻守船手时可见，强化“一船一人”可读性）
	_crew_avatar_root = Node3D.new()
	_crew_avatar_root.name = "StationedCrewAvatar"
	_crew_avatar_root.position = Vector3(0.0, 0.48, 1.35)
	var body_mi := MeshInstance3D.new()
	var body_cap := CapsuleMesh.new()
	body_cap.radius = 0.20
	body_cap.height = 0.72
	body_mi.mesh = body_cap
	body_mi.position = Vector3(0.0, 0.56, 0.0)
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.18, 0.52, 0.78)
	body_mi.material_override = body_mat
	_crew_avatar_root.add_child(body_mi)

	var hat_mi := MeshInstance3D.new()
	var hat_cone := CylinderMesh.new()
	hat_cone.top_radius = 0.05
	hat_cone.bottom_radius = 0.34
	hat_cone.height = 0.18
	hat_mi.mesh = hat_cone
	hat_mi.position = Vector3(0.0, 1.05, 0.0)
	var hat_mat := StandardMaterial3D.new()
	hat_mat.albedo_color = Color(0.76, 0.64, 0.36)
	hat_mi.material_override = hat_mat
	_crew_avatar_root.add_child(hat_mi)
	add_child(_crew_avatar_root)


# ─── 网格占位与坐标辅助 ───

func get_anchor_cell() -> Vector2i:
	return anchor_cell


func get_axis_dir() -> Vector2i:
	return Vector2i(0, 1) if orientation == Orientation.VERTICAL else Vector2i(1, 0)


func compute_cells_for(p_anchor: Vector2i, p_orient: int) -> Array[Vector2i]:
	if (p_orient % 2) == Orientation.VERTICAL:
		return [p_anchor, p_anchor + Vector2i(0, 1)]
	return [p_anchor, p_anchor + Vector2i(1, 0)]


func get_occupied_cells() -> Array[Vector2i]:
	return compute_cells_for(anchor_cell, orientation)


func _orientation_to_yaw(p_orient: int) -> float:
	return 0.0 if (p_orient % 2) == Orientation.VERTICAL else (PI * 0.5)


func _compute_world_center(p_anchor: Vector2i, p_orient: int) -> Vector3:
	if grid_manager == null:
		return global_position
	var cells := compute_cells_for(p_anchor, p_orient)
	return grid_manager.get_cells_center_world(cells, grid_manager.water_y)


func is_busy() -> bool:
	return _is_moving or _is_rotating


func is_controllable_by_p2() -> bool:
	return owner_state == OwnerState.ALLY


func has_stationed_crew() -> bool:
	return owner_state == OwnerState.ALLY or owner_state == OwnerState.CAPTIVE_COUNTDOWN


func set_selected_highlight(enabled: bool) -> void:
	_selected_highlight = enabled
	_refresh_status_visuals()


# ─── 航行、旋转与水流推格 ───

func command_sail_to(target_anchor: Vector2i) -> bool:
	if grid_manager == null or target_anchor == anchor_cell:
		return false
	var old_cells := get_occupied_cells()
	var new_cells := compute_cells_for(target_anchor, orientation)
	if not grid_manager.are_cells_free_for_boat(new_cells, self, false):
		return false

	var cell_dist := absi(target_anchor.x - anchor_cell.x) + absi(target_anchor.y - anchor_cell.y)
	var spd_cells := balance.boat_move_speed_cells if balance else 3.6
	var dur := maxf(float(cell_dist) / maxf(spd_cells, 0.5), 0.12)

	anchor_cell = target_anchor
	grid_manager.update_boat_occupancy(self, old_cells, new_cells)
	_start_smooth_move(_compute_world_center(anchor_cell, orientation), dur)
	_refresh_safe_harbor_flag()
	return true


func command_rotate_90() -> bool:
	if grid_manager == null:
		return false
	if not grid_manager.can_rotate_boat(self):
		return false
	var old_cells := get_occupied_cells()
	var next_orient := (orientation + 1) % 2
	var new_cells := compute_cells_for(anchor_cell, next_orient)

	orientation = next_orient
	grid_manager.update_boat_occupancy(self, old_cells, new_cells)

	var rot_dur := balance.boat_rotate_duration if balance else 0.20
	_start_smooth_move(_compute_world_center(anchor_cell, orientation), rot_dur)
	_rot_start_y = rotation.y
	_rot_target_y = _orientation_to_yaw(orientation)
	_rot_elapsed = 0.0
	_rot_duration = rot_dur
	_is_rotating = true
	_refresh_safe_harbor_flag()
	return true


func push_by_current_to(next_anchor: Vector2i, duration: float) -> void:
	anchor_cell = next_anchor
	_start_smooth_move(_compute_world_center(anchor_cell, orientation), maxf(duration, 0.15))
	_refresh_safe_harbor_flag()


func _start_smooth_move(target_world: Vector3, duration: float) -> void:
	_move_start_pos = global_position
	_move_target_pos = target_world
	_move_elapsed = 0.0
	_move_duration = maxf(duration, 0.08)
	_is_moving = true


func _refresh_safe_harbor_flag() -> void:
	if grid_manager == null:
		in_safe_harbor = false
		return
	var protect := balance.harbor_safe_protection if balance else true
	in_safe_harbor = protect and grid_manager.is_boat_in_safe_harbor(self)


# ─── 控制权状态机流转 ───

func set_owner_state(new_state: int) -> void:
	if owner_state == new_state:
		return
	var old := owner_state
	owner_state = new_state
	if new_state == OwnerState.CAPTIVE_COUNTDOWN:
		captive_duration = balance.captive_execute_duration if balance else 10.0
		captive_timer = captive_duration
	else:
		captive_timer = 0.0
	_refresh_status_visuals()
	owner_state_changed.emit(self, old, new_state)


func on_enemy_boarded() -> void:
	if in_safe_harbor:
		return
	match owner_state:
		OwnerState.ALLY:
			set_owner_state(OwnerState.CAPTIVE_COUNTDOWN)
		OwnerState.NEUTRAL, OwnerState.TANGHE_TEMP:
			set_owner_state(OwnerState.ENEMY)


func on_all_enemies_cleared() -> void:
	match owner_state:
		OwnerState.CAPTIVE_COUNTDOWN:
			set_owner_state(OwnerState.ALLY)
			captive_rescued.emit(self)
		OwnerState.ENEMY:
			set_owner_state(OwnerState.NEUTRAL)


func on_crew_boarded(crew_node: Node3D = null) -> void:
	if owner_state == OwnerState.NEUTRAL or owner_state == OwnerState.TANGHE_TEMP:
		stationed_crew = crew_node
		set_owner_state(OwnerState.ALLY)


func release_stationed_crew() -> bool:
	## P2 右键选出该船船手出舱转移：释放后本船立即变为无主状态（一船一人制）
	if owner_state != OwnerState.ALLY:
		return false
	stationed_crew = null
	set_owner_state(OwnerState.NEUTRAL)
	return true


func set_tanghe_standing(is_standing: bool) -> void:
	if is_standing:
		if owner_state == OwnerState.NEUTRAL:
			set_owner_state(OwnerState.TANGHE_TEMP)
	else:
		if owner_state == OwnerState.TANGHE_TEMP:
			set_owner_state(OwnerState.NEUTRAL)


# ─── 物理随动与每帧更新 ───

func _physics_process(delta: float) -> void:
	_bob_phase += delta * 1.65
	_blink_time += delta

	# 1. 俘虏倒计时推进
	if owner_state == OwnerState.CAPTIVE_COUNTDOWN:
		captive_timer = maxf(captive_timer - delta, 0.0)
		captive_countdown_updated.emit(self, captive_timer, captive_duration)
		if _captive_label:
			_captive_label.visible = true
			_captive_label.text = "俘虏危急 %.1fs" % captive_timer
			_captive_label.modulate = Color(1.0, 0.25, 0.18) if int(_blink_time * 8.0) % 2 == 0 else Color(1.0, 0.88, 0.25)
		if _status_ring_mesh and _status_ring_mat:
			_status_ring_mesh.visible = true
			_status_ring_mat.albedo_color = Color(1.0, 0.22, 0.15, 0.85) if int(_blink_time * 7.0) % 2 == 0 else Color(1.0, 0.82, 0.16, 0.85)
		if captive_timer <= 0.0:
			stationed_crew = null
			set_owner_state(OwnerState.ENEMY)
			captive_executed.emit(self)

	# 2. 平滑位移与旋转插值
	var prev_pos := _prev_world_pos
	var prev_yaw := _prev_rot_y

	if _is_moving:
		_move_elapsed += delta
		var t := clampf(_move_elapsed / _move_duration, 0.0, 1.0)
		var eased := smoothstep(0.0, 1.0, t)
		global_position = _move_start_pos.lerp(_move_target_pos, eased)
		if t >= 1.0:
			_is_moving = false
			global_position = _move_target_pos
			movement_finished.emit(self)

	if _is_rotating:
		_rot_elapsed += delta
		var rt := clampf(_rot_elapsed / _rot_duration, 0.0, 1.0)
		var reased := smoothstep(0.0, 1.0, rt)
		rotation.y = lerp_angle(_rot_start_y, _rot_target_y, reased)
		if rt >= 1.0:
			_is_rotating = false
			rotation.y = _rot_target_y

	# 轻微水波呼吸浮沉（仅视觉微动）
	if _ferry_body:
		_ferry_body.position.y = sin(_bob_phase) * 0.012

	# 3. 带动站在甲板上的单位平稳随动（平移差 + 绕枢轴旋转）
	var delta_pos := global_position - prev_pos
	var delta_yaw := wrapf(rotation.y - prev_yaw, -PI, PI)
	if delta_pos.length_squared() > 0.0000001 or absf(delta_yaw) > 0.00001:
		_carry_deck_riders(prev_pos, delta_pos, delta_yaw)

	_prev_world_pos = global_position
	_prev_rot_y = rotation.y


func _carry_deck_riders(pivot_before: Vector3, delta_pos: Vector3, delta_yaw: float) -> void:
	## 将站在当前船甲板范围内的汤和、敌兵与船手平稳随船平移/绕枢轴旋转
	var deck_top := grid_manager.deck_y if grid_manager else 0.48
	var half_x := 1.08 if orientation == Orientation.VERTICAL else 2.38
	var half_z := 2.38 if orientation == Orientation.VERTICAL else 1.08

	var riders: Array[Node] = []
	for grp in ["player_tanghe", "combat_enemies", "crew_units"]:
		for n in get_tree().get_nodes_in_group(grp):
			if is_instance_valid(n) and n is Node3D:
				riders.append(n)

	for r in riders:
		var n3 := r as Node3D
		if n3.has_method("is_alive_target") and not bool(n3.call("is_alive_target")):
			continue
		var rel := n3.global_position - pivot_before
		# 仅携带位于本船甲板投影内且贴近甲板高度（非高空跳跃）的单位
		if absf(rel.x) > half_x or absf(rel.z) > half_z:
			continue
		if n3.global_position.y < deck_top - 0.35 or n3.global_position.y > deck_top + 0.55:
			continue
		var new_rel := rel
		if absf(delta_yaw) > 0.00001:
			new_rel = rel.rotated(Vector3.UP, delta_yaw)
		n3.global_position = pivot_before + new_rel + delta_pos


func is_world_pos_on_deck(world_pos: Vector3, margin: float = 0.12) -> bool:
	var rel := world_pos - global_position
	var half_x := (1.02 if orientation == Orientation.VERTICAL else 2.32) + margin
	var half_z := (2.32 if orientation == Orientation.VERTICAL else 1.02) + margin
	return absf(rel.x) <= half_x and absf(rel.z) <= half_z


func _refresh_status_visuals() -> void:
	if _flag_banner_mat:
		match owner_state:
			OwnerState.ALLY:
				_flag_banner_mat.albedo_color = Color(0.14, 0.72, 0.96, 1.0)  # 己方青蓝旗
			OwnerState.CAPTIVE_COUNTDOWN:
				_flag_banner_mat.albedo_color = Color(1.0, 0.62, 0.14, 1.0)   # 俘虏告警橙黄
			OwnerState.NEUTRAL:
				_flag_banner_mat.albedo_color = Color(0.82, 0.85, 0.88, 1.0)  # 无主白灰旗
			OwnerState.ENEMY:
				_flag_banner_mat.albedo_color = Color(0.92, 0.18, 0.18, 1.0)  # 敌方赤红旗
			OwnerState.TANGHE_TEMP:
				_flag_banner_mat.albedo_color = Color(0.98, 0.82, 0.22, 1.0)  # 汤和金旗

	if _crew_avatar_root:
		_crew_avatar_root.visible = (owner_state == OwnerState.ALLY or owner_state == OwnerState.CAPTIVE_COUNTDOWN)

	if _captive_label and owner_state != OwnerState.CAPTIVE_COUNTDOWN:
		_captive_label.visible = false

	if _status_ring_mesh and _status_ring_mat:
		if owner_state == OwnerState.CAPTIVE_COUNTDOWN:
			_status_ring_mesh.visible = true
			_status_ring_mat.albedo_color = Color(1.0, 0.32, 0.16, 0.85)
		elif owner_state == OwnerState.TANGHE_TEMP:
			_status_ring_mesh.visible = true
			_status_ring_mat.albedo_color = Color(1.0, 0.84, 0.20, 0.85)
		elif _selected_highlight:
			_status_ring_mesh.visible = true
			_status_ring_mat.albedo_color = Color(0.24, 0.96, 0.48, 0.85)
		else:
			_status_ring_mesh.visible = false
