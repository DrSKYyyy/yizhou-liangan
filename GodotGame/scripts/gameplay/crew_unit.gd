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

const ACK_HOP_DURATION: float = 0.24
const HURT_FLASH_DURATION: float = 0.10
const SELECTION_SHADER_PATH := "res://assets/shaders/selection_hd2d.gdshader"

var grid_manager: RiverGridManager = null
var balance: GameplayBalance = null

var max_hp: int = 2
var hp: int = 2
var target_boat: BoatEntity = null
var target_cell: Vector2i = Vector2i.ZERO
var has_target_boat: bool = false
var sub_cell_offset: Vector3 = Vector3.ZERO
## 真实驻守状态：当前正在掌舵的船只（非空表示该小人正在操控此船）
var stationed_boat: BoatEntity = null
## 是否正被敌方捆绑俘虏（被绑期间不可选、不可动，需汤和普攻一刀解救）
var is_bound_captive: bool = false
var _has_active_move_order: bool = false

var _path: Array[Vector2i] = []
var _path_index: int = 0
var _is_blocked: bool = false
var _is_selected: bool = false
var _dead: bool = false
var _falling_in_water: bool = false
var _fall_vel_y: float = 0.0
var _hit_flash_timer: float = 0.0
var _hurt_flash_timer: float = 0.0
var _ack_hop_timer: float = 0.0
var _walk_bob_t: float = 0.0
var _dest_local_boat: BoatEntity = null
var _dest_local_pos: Vector3 = Vector3.ZERO
var _has_dest_local: bool = false
var _stuck_repath_timer: float = 0.0

var _visual_root: Node3D = null
var _sprite: Sprite3D = null
var _sprite_mat: ShaderMaterial = null
var _sprite_base_pos: Vector3 = Vector3.ZERO
var _sprite_base_scale: Vector3 = Vector3.ONE
var _sprite_squash: Vector3 = Vector3.ONE
var _contact_shadow: MeshInstance3D = null
var _action_specs: Dictionary = {}
var _anim_action: String = "idle"
var _anim_frame: int = 0
var _anim_timer: float = 0.0
var _dir_index: int = 0
var _facing_world: Vector3 = Vector3(0.0, 0.0, 1.0)
var _moved_this_frame: bool = false
var _select_ring: MeshInstance3D = null
var _select_marker_tri: MeshInstance3D = null
var _blocked_label: Label3D = null
var _blocked_icon: Sprite3D = null
var _hp_label: Label3D = null

## 第 2 类显式平台参考系随动：船手断路待命或航行经过船只时精准随船平移/旋转
var _riding_boat: BoatEntity = null
var _riding_local_pos: Vector3 = Vector3.ZERO

## 沉船撤离跨缝跳跃状态（防止沉船移除桥接带后被 Ledge Guard 拦在船边淹死）
var _is_evac_jumping: bool = false
var _evac_jump_start: Vector3 = Vector3.ZERO
var _evac_jump_end: Vector3 = Vector3.ZERO
var _evac_jump_elapsed: float = 0.0
var _evac_jump_duration: float = 0.32
var _evac_jump_arc_h: float = 0.72
var _evac_jump_target_boat: BoatEntity = null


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
	process_physics_priority = 0

	add_to_group("crew_units")
	_build_visuals()
	_refresh_riding_boat_binding()

	if grid_manager and not grid_manager.grid_changed.is_connected(_on_grid_changed):
		grid_manager.grid_changed.connect(_on_grid_changed)

	if p_target_boat != null and is_instance_valid(p_target_boat):
		set_destination_boat(p_target_boat)
	else:
		set_destination_cell(p_target_cell)


func setup_stationed_on_boat(p_grid: RiverGridManager, p_balance: GameplayBalance, boat: BoatEntity) -> void:
	## 直接作为真实驻守船手实体生成在己方小船甲板船尾位（不再用假贴图占位）
	grid_manager = p_grid
	balance = p_balance if p_balance != null else GameplayBalance.new()
	max_hp = balance.crew_max_hp
	hp = max_hp
	global_position = boat.get_helm_world_pos()
	process_physics_priority = 0
	add_to_group("crew_units")
	_build_visuals()
	assign_as_stationed_on_boat(boat)
	if grid_manager and not grid_manager.grid_changed.is_connected(_on_grid_changed):
		grid_manager.grid_changed.connect(_on_grid_changed)


func _exit_tree() -> void:
	if grid_manager and is_instance_valid(grid_manager) and grid_manager.grid_changed.is_connected(_on_grid_changed):
		grid_manager.grid_changed.disconnect(_on_grid_changed)


func _build_visuals() -> void:
	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	add_child(_visual_root)

	_action_specs = {
		"idle": {"tex": load("res://assets/sprites/ally_crew/ally_crew_idle.png"), "cols": 4, "fps": 6.0, "loop": true},
		"run": {"tex": load("res://assets/sprites/ally_crew/ally_crew_run.png"), "cols": 6, "fps": 12.0, "loop": true},
		"hurt": {"tex": load("res://assets/sprites/ally_crew/ally_crew_hurt.png"), "cols": 2, "fps": 12.0, "loop": false},
		"death": {"tex": load("res://assets/sprites/ally_crew/ally_crew_death.png"), "cols": 4, "fps": 12.0, "loop": false},
	}

	# 2D 8向无损像素水军精灵（与汤和/敌军一致的 HD-2D 实时受光与防黑剪影着色器）
	_sprite = Sprite3D.new()
	_sprite.name = "PixelSprite"
	_sprite.centered = false
	_sprite.offset = Vector2(-32.0, -5.0)
	_sprite.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	_sprite.shaded = true
	_sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	_sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_sprite.pixel_size = 0.0375
	_sprite.vframes = 8

	var base_mat := load("res://assets/materials/pixel_actor_hd2d.tres")
	if base_mat is ShaderMaterial:
		_sprite_mat = (base_mat as ShaderMaterial).duplicate() as ShaderMaterial
	else:
		_sprite_mat = ShaderMaterial.new()
		_sprite_mat.shader = load("res://assets/shaders/pixel_actor_hd2d.gdshader")
		_sprite_mat.set_shader_parameter("alpha_scissor", 0.5)
		_sprite_mat.set_shader_parameter("shadow_floor", 0.14)
		_sprite_mat.set_shader_parameter("direct_light_scale", 0.62)
		_sprite_mat.set_shader_parameter("lantern_boost", 0.85)
	_sprite_mat.set_shader_parameter("flash_strength", 0.0)
	_sprite.material_override = _sprite_mat
	_sprite_base_pos = _sprite.position
	_sprite_base_scale = _sprite.scale
	_sprite_squash = Vector3.ONE
	_visual_root.add_child(_sprite)

	# 脚底贴地接触柔影（y = 0.03 防与甲板 Z-fighting）
	_contact_shadow = MeshInstance3D.new()
	_contact_shadow.name = "ContactShadow"
	var shadow_plane := PlaneMesh.new()
	shadow_plane.size = Vector2(0.92, 0.66)
	_contact_shadow.mesh = shadow_plane
	_contact_shadow.material_override = load("res://assets/materials/pixel_actor_shadow.tres")
	_contact_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_contact_shadow.position = Vector3(0.0, 0.03, 0.0)
	add_child(_contact_shadow)

	_facing_world = Vector3(0.0, 0.0, 1.0)
	_dir_index = 0
	_play_sprite_action("idle", true)

	# 像素风古风暗金/青金四角回纹选框 + 头顶小巧像素倒三角标
	_select_ring = MeshInstance3D.new()
	_select_ring.name = "PixelSelectBox"
	var select_plane := PlaneMesh.new()
	select_plane.size = Vector2(1.15, 1.15)
	_select_ring.mesh = select_plane
	_select_ring.position = Vector3(0.0, 0.055, 0.0)
	_select_ring.material_override = _make_selection_mat(
		0,
		Color(0.88, 0.72, 0.30, 0.96),
		Color(0.32, 0.88, 0.84, 0.92),
		Vector2(1.15, 1.15),
		8,
		24.0
	)
	_select_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_select_ring.visible = false
	add_child(_select_ring)

	_select_marker_tri = MeshInstance3D.new()
	_select_marker_tri.name = "PixelSelectTri"
	var tri_quad := QuadMesh.new()
	tri_quad.size = Vector2(0.38, 0.38)
	_select_marker_tri.mesh = tri_quad
	_select_marker_tri.position = Vector3(0.0, 1.65, 0.0)
	_select_marker_tri.rotation_degrees = Vector3(-22.0, 0.0, 0.0)
	_select_marker_tri.material_override = _make_selection_mat(
		1,
		Color(0.96, 0.80, 0.30, 0.98),
		Color(0.36, 0.94, 0.88, 0.95),
		Vector2(0.38, 0.38),
		12,
		32.0
	)
	_select_marker_tri.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_select_marker_tri.visible = false
	add_child(_select_marker_tri)

	# 简洁血量标识（已按新规范移除头顶「! 断路等待」文字与图标）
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


func _make_selection_mat(
	p_mode: int,
	p_primary: Color,
	p_secondary: Color,
	p_world_size: Vector2,
	p_prio: int,
	p_density: float = 24.0
) -> Material:
	var sh := load(SELECTION_SHADER_PATH) as Shader if ResourceLoader.exists(SELECTION_SHADER_PATH) else null
	if sh != null:
		var sm := ShaderMaterial.new()
		sm.shader = sh
		sm.render_priority = p_prio
		sm.set_shader_parameter("mode", p_mode)
		sm.set_shader_parameter("primary_color", p_primary)
		sm.set_shader_parameter("secondary_color", p_secondary)
		sm.set_shader_parameter("outline_color", Color(0.08, 0.06, 0.05, 0.95))
		sm.set_shader_parameter("world_size", p_world_size)
		sm.set_shader_parameter("pixel_density", p_density)
		sm.set_shader_parameter("pulse_speed", 2.6)
		sm.set_shader_parameter("dash_speed", 1.4)
		sm.set_shader_parameter("alpha_scale", 1.0)
		return sm
	var fb := StandardMaterial3D.new()
	fb.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fb.albedo_color = p_primary
	fb.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fb.render_priority = p_prio
	fb.cull_mode = BaseMaterial3D.CULL_DISABLED
	return fb


func set_selected(selected: bool) -> void:
	_is_selected = selected and not is_bound_captive
	if _select_ring:
		_select_ring.visible = _is_selected
	if _select_marker_tri:
		_select_marker_tri.visible = _is_selected


func is_selectable_by_p2() -> bool:
	return not _dead and not is_bound_captive


func is_idle_for_auto_takeover() -> bool:
	return not _dead and not is_bound_captive and not is_instance_valid(stationed_boat) and not _has_active_move_order


func assign_as_stationed_on_boat(boat: BoatEntity) -> void:
	stationed_boat = boat
	_has_active_move_order = false
	has_target_boat = false
	target_boat = null
	_path.clear()
	_set_blocked(false)
	_refresh_riding_boat_binding()


func detach_from_stationed_boat() -> void:
	if is_instance_valid(stationed_boat):
		var old_b := stationed_boat
		stationed_boat = null
		old_b.on_stationed_crew_detached(self)
	else:
		stationed_boat = null


func set_bound_captive(bound: bool) -> void:
	is_bound_captive = bound
	if bound:
		set_selected(false)
		_has_active_move_order = false
		_path.clear()
		_set_blocked(false)


func set_destination_boat(boat: BoatEntity, p_sub_offset: Vector3 = Vector3.ZERO) -> void:
	if is_bound_captive:
		return
	# 必须先标记正在移动，再脱离原船，防止原船 on_stationed_crew_detached 误把刚要离开的本人重新抓回掌舵！
	sub_cell_offset = p_sub_offset
	target_boat = boat
	has_target_boat = is_instance_valid(boat)
	_has_active_move_order = true
	if has_target_boat:
		target_cell = boat.get_anchor_cell()
	if is_instance_valid(stationed_boat) and stationed_boat != boat:
		detach_from_stationed_boat()
	recalculate_path()


func set_destination_cell(cell: Vector2i, p_sub_offset: Vector3 = Vector3.ZERO) -> void:
	if is_bound_captive:
		return
	sub_cell_offset = p_sub_offset
	var b := grid_manager.get_boat_at_cell(cell) as BoatEntity if grid_manager else null
	if b != null and b.is_big_ship and b.can_accept_more_ally_crew():
		target_boat = b
		has_target_boat = true
		target_cell = cell
	else:
		target_boat = null
		has_target_boat = false
		target_cell = cell
	_has_active_move_order = true
	if is_instance_valid(stationed_boat):
		var cur_cells := stationed_boat.get_occupied_cells()
		if not (cell in cur_cells):
			detach_from_stationed_boat()
	recalculate_path()


func _on_grid_changed() -> void:
	if _dead or not _has_active_move_order:
		return
	recalculate_path()


func recalculate_path() -> void:
	if grid_manager == null or _dead or _falling_in_water:
		return
	var cur_cell := grid_manager.world_to_grid(global_position)
	if not grid_manager.is_cell_walkable_for_crew(cur_cell):
		if is_instance_valid(_riding_boat) and not _riding_boat.is_sinking:
			var bcells := _riding_boat.get_occupied_cells()
			if not bcells.is_empty():
				cur_cell = bcells[0]
		else:
			var cur_q := grid_manager.query_walkable_surface(global_position, 0.12)
			var q_boat := cur_q.get("boat", null) as BoatEntity
			if bool(cur_q.get("supported", false)) and cur_q.has("cell"):
				var q_cell := cur_q["cell"] as Vector2i
				if grid_manager.is_cell_walkable_for_crew(q_cell):
					cur_cell = q_cell
			if not grid_manager.is_cell_walkable_for_crew(cur_cell) and q_boat != null and q_boat.is_sinking:
				var best_nb := cur_cell
				var best_d2 := INF
				for sc in q_boat.get_occupied_cells():
					var cand_nb := _find_nearest_walkable_neighbor(sc)
					if grid_manager.is_cell_walkable_for_crew(cand_nb):
						var d2 := grid_manager.grid_to_world(cand_nb, grid_manager.deck_y).distance_squared_to(global_position)
						if d2 < best_d2:
							best_d2 = d2
							best_nb = cand_nb
				cur_cell = best_nb
			if not grid_manager.is_cell_walkable_for_crew(cur_cell):
				cur_cell = _find_nearest_walkable_neighbor(cur_cell)

	var goal_cells: Array[Vector2i] = []
	if has_target_boat:
		if not is_instance_valid(target_boat) or target_boat.is_sinking:
			has_target_boat = false
			_has_active_move_order = false
			_set_blocked(true)
			_path.clear()
			return
		if target_boat.is_big_ship:
			if not target_boat.can_accept_more_ally_crew():
				_has_active_move_order = false
				_set_blocked(true)
				_path.clear()
				return
			var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
			var big_cells := target_boat.get_occupied_cells()
			for bc in big_cells:
				for d in dirs:
					var nc := bc + d
					if not (nc in big_cells) and not (nc in goal_cells) and grid_manager.is_cell_walkable_for_crew(nc):
						goal_cells.append(nc)
		else:
			goal_cells = target_boat.get_occupied_cells()
	else:
		goal_cells = [target_cell]

	var res := grid_manager.find_best_reachable_crew_path(cur_cell, goal_cells)
	var new_path: Array[Vector2i] = []
	for pc in res.get("path", []):
		new_path.append(pc as Vector2i)
	var reached_full := bool(res.get("reached", false))
	_set_blocked(not reached_full)

	if new_path.is_empty():
		_path.clear()
		_path_index = 0
		_has_dest_local = false
		return

	_path = new_path
	_path_index = 1 if _path.size() > 1 else 0
	# 为路径终点所在的船只预先选定甲板内部的自然散开落点（杜绝堆在船最左边边缘重合！）
	var end_cell := _path[_path.size() - 1]
	var end_boat := grid_manager.get_boat_at_cell(end_cell) as BoatEntity
	if end_boat != null and not end_boat.is_big_ship and not end_boat.is_sinking:
		_dest_local_boat = end_boat
		_dest_local_pos = _pick_natural_deck_spot(end_boat)
		_has_dest_local = true
	else:
		_dest_local_boat = null
		_has_dest_local = false


func _pick_natural_deck_spot(boat: BoatEntity) -> Vector3:
	## 在船只甲板安全内缘（visual_tight）上选取离同船其他小人最远的自然散开站位
	var deck_y_local := grid_manager.deck_y if grid_manager else 0.48
	var candidates: Array[Vector3] = [
		Vector3(0.0, deck_y_local, 1.32),    # 船尾
		Vector3(-0.46, deck_y_local, 0.42),  # 中左
		Vector3(0.46, deck_y_local, 0.42),   # 中右
		Vector3(-0.44, deck_y_local, -0.45), # 前左（避让船头掌舵位）
		Vector3(0.44, deck_y_local, -0.45),  # 前右
		Vector3(0.0, deck_y_local, -0.10),   # 中央
	]
	var others_local: Array[Vector3] = []
	for n in get_tree().get_nodes_in_group("crew_units"):
		if not is_instance_valid(n) or n == self or not (n is CrewUnit):
			continue
		var cu := n as CrewUnit
		if not cu.is_alive():
			continue
		# 既避开已站在该船上的小人，也避开正准备走到该船落点的同行小人
		if cu._has_dest_local and cu._dest_local_boat == boat:
			others_local.append(cu._dest_local_pos)
		elif boat.is_world_pos_on_deck(cu.global_position, 0.25, false):
			others_local.append(boat.to_local(cu.global_position))

	if others_local.is_empty():
		return candidates[0]

	var best_spot := candidates[0]
	var best_min_d2 := -1.0
	for cand in candidates:
		var min_d2 := INF
		for op in others_local:
			var dx := cand.x - op.x
			var dz := cand.z - op.z
			var d2 := dx * dx + dz * dz
			if d2 < min_d2:
				min_d2 = d2
		if min_d2 > best_min_d2:
			best_min_d2 = min_d2
			best_spot = cand
	return best_spot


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
	if _blocked_icon:
		_blocked_icon.visible = blocked
	path_blocked_changed.emit(self, blocked)


func is_blocked() -> bool:
	return _is_blocked


func is_alive() -> bool:
	return not _dead


func play_order_ack_hop() -> void:
	## 收到 P2 指挥调度时原地轻快视觉微跳应答（仅作用于精灵视觉高度与拉伸，绝不改动物理坐标）
	if _dead or _falling_in_water or is_bound_captive:
		return
	_ack_hop_timer = ACK_HOP_DURATION
	_apply_sprite_squash(Vector3(0.92, 1.12, 1.0))


func _apply_sprite_squash(target_squash: Vector3) -> void:
	_sprite_squash = target_squash
	if _sprite != null:
		_sprite.scale = _sprite_base_scale * _sprite_squash


func _apply_hurt_flash(ratio: float) -> void:
	if _sprite_mat == null:
		return
	if ratio > 0.001:
		_sprite_mat.set_shader_parameter("flash_color", Color(1.0, 0.84, 0.80, 1.0))
		_sprite_mat.set_shader_parameter("flash_strength", 0.80 * clampf(ratio, 0.0, 1.0))
	else:
		_sprite_mat.set_shader_parameter("flash_strength", 0.0)


func apply_enemy_damage(dmg: int) -> void:
	if _dead:
		return
	hp = maxi(hp - maxi(dmg, 1), 0)
	_hit_flash_timer = 0.18
	_hurt_flash_timer = HURT_FLASH_DURATION
	_apply_hurt_flash(1.0)
	_apply_sprite_squash(Vector3(1.12, 0.88, 1.0))
	_refresh_hp_badge()
	if hp <= 0:
		_die()


func _set_hit_flash(active: bool) -> void:
	if active:
		_hurt_flash_timer = HURT_FLASH_DURATION
		_apply_hurt_flash(1.0)
	elif _hurt_flash_timer <= 0.0:
		_apply_hurt_flash(0.0)


func _play_sprite_action(act: String, force_restart: bool = false) -> void:
	if _sprite == null:
		return
	var target_act := act if _action_specs.has(act) else "idle"
	if _anim_action == target_act and not force_restart:
		return
	_anim_action = target_act
	_anim_frame = 0
	_anim_timer = 0.0
	var spec: Dictionary = _action_specs.get(_anim_action, {})
	var tex: Texture2D = spec.get("tex", null)
	if tex != null:
		_sprite.texture = tex
		if _sprite_mat != null:
			_sprite_mat.set_shader_parameter("sprite_texture", tex)
	_sprite.hframes = maxi(int(spec.get("cols", 1)), 1)
	_sprite.vframes = 8
	_apply_sprite_frame_coords()


func _apply_sprite_frame_coords() -> void:
	if _sprite == null:
		return
	var row := clampi(_dir_index, 0, _sprite.vframes - 1)
	var col := clampi(_anim_frame, 0, maxi(_sprite.hframes - 1, 0))
	_sprite.frame_coords = Vector2i(col, row)


func _update_dir_index_from_facing() -> void:
	var screen_x := _facing_world.x
	var screen_z := _facing_world.z
	var vp := get_viewport()
	var cam := vp.get_camera_3d() if vp else null
	if cam != null:
		var back := cam.global_transform.basis.z
		back.y = 0.0
		back = back.normalized() if back.length_squared() >= 0.0001 else Vector3(0.0, 0.0, 1.0)
		var right := cam.global_transform.basis.x
		right.y = 0.0
		right = right.normalized() if right.length_squared() >= 0.0001 else Vector3(1.0, 0.0, 0.0)
		screen_x = _facing_world.dot(right)
		screen_z = _facing_world.dot(back)
	if absf(screen_x) < 0.001 and absf(screen_z) < 0.001:
		return
	var angle_rad := atan2(screen_x, screen_z)
	var sector := int(round(angle_rad / (PI * 0.25)))
	var new_dir := (sector % 8 + 8) % 8
	if new_dir != _dir_index:
		_dir_index = new_dir
		_apply_sprite_frame_coords()


func _update_sprite_animation(delta: float) -> void:
	if _sprite == null:
		return
	var desired_act := "idle"
	if is_bound_captive:
		desired_act = "captive_bound"
	elif _hit_flash_timer > 0.0:
		desired_act = "hurt"
	elif _moved_this_frame:
		desired_act = "run"
	elif is_instance_valid(stationed_boat) and (stationed_boat.is_busy() or stationed_boat.has_motion_this_frame()):
		desired_act = "row"
	else:
		desired_act = "idle"

	if desired_act != _anim_action:
		_play_sprite_action(desired_act, true)

	_update_dir_index_from_facing()

	var spec: Dictionary = _action_specs.get(_anim_action, {})
	var cols := maxi(int(spec.get("cols", 1)), 1)
	var fps := float(spec.get("fps", 8.0))
	var loop := bool(spec.get("loop", true))
	if cols > 1 and fps > 0.0:
		_anim_timer += delta
		var frame_dur := 1.0 / fps
		while _anim_timer >= frame_dur:
			_anim_timer -= frame_dur
			if loop:
				_anim_frame = (_anim_frame + 1) % cols
			else:
				_anim_frame = mini(_anim_frame + 1, cols - 1)
		_apply_sprite_frame_coords()


func _die() -> void:
	if _dead:
		return
	_dead = true
	detach_from_stationed_boat()
	crew_killed.emit(self)
	queue_free()


func _refresh_hp_badge() -> void:
	if not _hp_label:
		return
	var s := ""
	for i in range(max_hp):
		s += "●" if i < hp else "○"
	_hp_label.text = s


func _process(delta: float) -> void:
	if _dead:
		return
	if _hurt_flash_timer > 0.0:
		_hurt_flash_timer = maxf(_hurt_flash_timer - delta, 0.0)
		var hf_ratio := clampf(_hurt_flash_timer / HURT_FLASH_DURATION, 0.0, 1.0)
		_apply_hurt_flash(hf_ratio)
	if _sprite != null:
		if _ack_hop_timer > 0.0:
			_ack_hop_timer = maxf(_ack_hop_timer - delta, 0.0)
			if _ack_hop_timer > 0.0:
				var hop_t := 1.0 - clampf(_ack_hop_timer / ACK_HOP_DURATION, 0.0, 1.0)
				_sprite.position = Vector3(_sprite_base_pos.x, _sprite_base_pos.y + sin(hop_t * PI) * 0.16, _sprite_base_pos.z)
			else:
				_sprite.position = _sprite_base_pos
		var squash_t := 1.0 - exp(-15.0 * delta)
		_sprite_squash = _sprite_squash.lerp(Vector3.ONE, squash_t)
		if _sprite_squash.distance_squared_to(Vector3.ONE) < 0.000004:
			_sprite_squash = Vector3.ONE
		_sprite.scale = _sprite_base_scale * _sprite_squash


func _physics_process(delta: float) -> void:
	if _dead or grid_manager == null:
		return

	_moved_this_frame = false

	# -1. 落水下坠状态（脚下失去支撑后真实落水淹死，绝不悬浮在水面上！）
	if _falling_in_water:
		_fall_vel_y -= 20.0 * delta
		global_position.y += _fall_vel_y * delta
		if _visual_root:
			_visual_root.rotation.z += delta * 8.0
		if global_position.y <= grid_manager.water_y + 0.12:
			var parent := get_parent() if get_parent() else self
			CombatVFXFactory.spawn_water_splash(parent, Vector3(global_position.x, grid_manager.water_y, global_position.z), 0.78)
			var am := get_node_or_null("/root/AudioManager")
			if am and am.has_method("play_sfx"):
				am.call("play_sfx", "water_splash", -1.0, 1.12)
			_die()
		return

	# -0.5 沉船撤离跨缝跳跃（从正在下沉的己方船跳向紧邻非敌船）
	if _is_evac_jumping:
		_step_evac_jump(delta)
		return

	# 0. 帧首显式平台参考系随动（与玩家/敌人 100% 一致：无论移动还是站立，先随船同步 ΔT，彻底根治水流错开！）
	if is_instance_valid(_riding_boat) and _riding_boat.has_motion_this_frame():
		global_position = _riding_boat.to_global(_riding_local_pos)

	if _hit_flash_timer > 0.0:
		_hit_flash_timer = maxf(_hit_flash_timer - delta, 0.0)

	# 1. 实时脚下支撑面检测（与 EnemyRaider 完全一致：失去支撑立刻真实坠落入水，杜绝悬空）
	var pref_b: Node3D = _riding_boat if is_instance_valid(_riding_boat) else null
	var sup_q := grid_manager.query_walkable_surface(global_position, 0.12, pref_b)
	if not bool(sup_q.get("supported", false)):
		_riding_boat = null
		detach_from_stationed_boat()
		_falling_in_water = true
		_fall_vel_y = -1.2
		return
	var foot_y := float(sup_q.get("surface_y", sup_q.get("y", grid_manager.deck_y)))
	global_position.y = lerpf(global_position.y, foot_y, clampf(delta * 18.0, 0.0, 1.0))

	# 若当前脚下船刚开始沉没且尚未逃生，自动尝试逃往紧邻非敌船
	var sup_boat := sup_q.get("boat", null) as BoatEntity
	if sup_boat != null and sup_boat.is_sinking and not _has_active_move_order and not is_bound_captive:
		var esc := grid_manager.find_adjacent_non_enemy_boat(sup_boat) as BoatEntity
		if esc != null:
			set_destination_boat(esc)

	# 2. 被捆绑俘虏或无活跃移动指令：
	#    - 若正在小船掌舵（stationed_boat），自动走到并固定站定在船头小旗子处的掌舵位；
	#    - 其他空闲小人保持在甲板上自然微分离并随船待命。
	if is_bound_captive or (not _has_active_move_order):
		if not is_bound_captive:
			if is_instance_valid(stationed_boat) and not stationed_boat.is_big_ship and not stationed_boat.is_sinking:
				var helm_p := stationed_boat.get_helm_world_pos()
				var to_helm := Vector3(helm_p.x - global_position.x, 0.0, helm_p.z - global_position.z)
				var d_helm := to_helm.length()
				if d_helm > 0.14:
					var h_spd := (balance.crew_move_speed if balance else 3.6) * 0.95
					var step_len := minf(d_helm, h_spd * delta)
					var h_dir := to_helm / d_helm
					global_position.x += h_dir.x * step_len
					global_position.z += h_dir.z * step_len
					_facing_world = h_dir
					_moved_this_frame = true
			else:
				_apply_idle_separation(delta, pref_b)
		_refresh_riding_boat_binding()
		_register_riding_boat_load()
		_update_sprite_animation(delta)
		return

	# 3. 检查大船舷侧入口（走近即可直接进舱）
	if has_target_boat and is_instance_valid(target_boat) and target_boat.is_big_ship:
		var hatch_out := target_boat.get_hatch_outer_world(global_position)
		if Vector2(hatch_out.x - global_position.x, hatch_out.z - global_position.z).length() <= 1.85 and target_boat.can_accept_more_ally_crew():
			_try_board_target_boat()
			return

	if _path.is_empty():
		_has_active_move_order = false
		_refresh_riding_boat_binding()
		_register_riding_boat_load()
		_update_sprite_animation(delta)
		return

	var next_cell: Vector2i = _path[clampi(_path_index, 0, _path.size() - 1)]
	var is_last_wp := (_path_index >= _path.size() - 1)

	# 实时动态计算当前目标点（若终点是移动中的船只，先穿过对接格中心踏上甲板，再走向甲板内部自然落点，随水流也不错开！）
	var waypoint: Vector3
	if is_last_wp and _has_dest_local and is_instance_valid(_dest_local_boat) and not _dest_local_boat.is_sinking:
		if _dest_local_boat.is_world_pos_on_deck(global_position, 0.04, false):
			waypoint = _dest_local_boat.to_global(_dest_local_pos)
		else:
			if not grid_manager.is_cell_walkable_for_crew(next_cell):
				recalculate_path()
				_refresh_riding_boat_binding()
				_register_riding_boat_load()
				_update_sprite_animation(delta)
				return
			waypoint = grid_manager.grid_to_world(next_cell, grid_manager.get_walkable_surface_y(next_cell))
	else:
		if not grid_manager.is_cell_walkable_for_crew(next_cell):
			recalculate_path()
			_refresh_riding_boat_binding()
			_register_riding_boat_load()
			_update_sprite_animation(delta)
			return
		var target_y := grid_manager.get_walkable_surface_y(next_cell)
		waypoint = grid_manager.grid_to_world(next_cell, target_y)
		if is_last_wp:
			waypoint += sub_cell_offset

	var diff := Vector3(waypoint.x - global_position.x, 0.0, waypoint.z - global_position.z)
	var dist := diff.length()
	var spd := balance.crew_move_speed if balance else 4.2

	if dist <= (0.20 if is_last_wp else 0.45):
		if not is_last_wp:
			_path_index += 1
		else:
			# 若目标船当前断路尚未靠岸（停在长廊/邻船最远可达点）：保持指令等待通路恢复，切勿提前误触发登船！
			if has_target_boat and is_instance_valid(target_boat):
				var on_target_deck := (not target_boat.is_big_ship) and target_boat.is_world_pos_on_deck(global_position, 0.28, false)
				if _is_blocked and not on_target_deck:
					_refresh_riding_boat_binding()
					_register_riding_boat_load()
					_update_sprite_animation(delta)
					return
				_try_board_target_boat()
			else:
				# 真正走到目标点/甲板内部后再停下并交由船只统一仲裁！
				_has_active_move_order = false
				_path.clear()
				var end_b := grid_manager.find_boat_supporting_world_pos(global_position, 0.12) as BoatEntity
				if end_b != null:
					end_b.try_auto_takeover_by_deck_crew()
	else:
		var dir := diff / dist
		var desired_vel := dir * spd
		# 强制经过 Ledge Guard（与玩家/敌人 100% 一致）：绝不自己走出船边悬浮到水面上！
		var guarded_vel := grid_manager.constrain_grounded_horizontal_velocity(global_position, desired_vel, delta, 0.26, pref_b)
		if guarded_vel.length() > 0.06:
			_stuck_repath_timer = 0.0
			global_position.x += guarded_vel.x * delta
			global_position.z += guarded_vel.z * delta
			_facing_world = Vector3(dir.x, 0.0, dir.z)
			_moved_this_frame = true
		else:
			if sup_boat != null and sup_boat.is_sinking and not sup_boat.is_sinking_past_walkable and has_target_boat and is_instance_valid(target_boat) and not target_boat.is_sinking and not target_boat.is_big_ship:
				if _try_start_evac_jump_to(target_boat):
					return
			# 前方船只刚被水流/P2移走被 Ledge Guard 拦住 -> 立刻重算最远可达路径，绝不越界悬空！
			_stuck_repath_timer += delta
			if _stuck_repath_timer >= 0.12:
				_stuck_repath_timer = 0.0
				recalculate_path()
				if _path.size() <= 1:
					_has_active_move_order = false

	_refresh_riding_boat_binding()
	_register_riding_boat_load()
	_update_sprite_animation(delta)


func _apply_idle_separation(delta: float, pref_b: Node3D) -> void:
	## 同船/同岸台空闲小人轻量防重叠排斥（严格受 Ledge Guard 约束，绝不挤下水）
	var push := Vector3.ZERO
	for n in get_tree().get_nodes_in_group("crew_units"):
		if not is_instance_valid(n) or n == self or not (n is CrewUnit):
			continue
		var cu := n as CrewUnit
		if not cu.is_alive() or cu._falling_in_water:
			continue
		var d := Vector3(global_position.x - cu.global_position.x, 0.0, global_position.z - cu.global_position.z)
		var len_d := d.length()
		if len_d < 0.62:
			if len_d < 0.005:
				var ang := float(get_instance_id() % 360) * 0.01745
				d = Vector3(cos(ang), 0.0, sin(ang))
				len_d = 1.0
			push += (d / len_d) * (0.62 - len_d) * 3.2
	if push.length_squared() > 0.002:
		var guarded := grid_manager.constrain_grounded_horizontal_velocity(global_position, push, delta, 0.28, pref_b)
		if guarded.length() > 0.02:
			global_position.x += guarded.x * delta
			global_position.z += guarded.z * delta


func _refresh_riding_boat_binding() -> void:
	if grid_manager == null or _dead:
		_riding_boat = null
		return
	var pref: Node3D = _riding_boat if is_instance_valid(_riding_boat) else null
	var b := grid_manager.find_boat_supporting_world_pos(global_position, 0.06, pref) as BoatEntity
	if b != null:
		_riding_boat = b
		_riding_local_pos = b.to_local(global_position)
	else:
		_riding_boat = null


func _register_riding_boat_load() -> void:
	if _dead or _falling_in_water:
		return
	var load_boat: BoatEntity = _riding_boat if is_instance_valid(_riding_boat) else (stationed_boat if is_instance_valid(stationed_boat) else null)
	if is_instance_valid(load_boat) and load_boat.has_method("register_deck_step_load"):
		load_boat.call("register_deck_step_load", global_position, 0.60)


func _try_start_evac_jump_to(dest_boat: BoatEntity) -> bool:
	if grid_manager == null or not is_instance_valid(dest_boat) or dest_boat.is_sinking or dest_boat.is_big_ship:
		return false
	var cand_pos: Vector3 = dest_boat.to_global(_dest_local_pos) if (_has_dest_local and _dest_local_boat == dest_boat) else dest_boat.global_position + Vector3(0.0, dest_boat.get_current_deck_y(), 0.0)
	cand_pos.y = dest_boat.get_current_deck_y()
	var q_land := grid_manager.query_walkable_surface(cand_pos, 0.06, dest_boat)
	if not bool(q_land.get("supported", false)):
		var occ := dest_boat.get_occupied_cells()
		if occ.is_empty():
			return false
		cand_pos = grid_manager.grid_to_world(occ[0], dest_boat.get_current_deck_y())
		q_land = grid_manager.query_walkable_surface(cand_pos, 0.06, dest_boat)
		if not bool(q_land.get("supported", false)):
			return false
	if Vector2(cand_pos.x - global_position.x, cand_pos.z - global_position.z).length() > 3.8:
		return false
	_is_evac_jumping = true
	_riding_boat = null
	_evac_jump_target_boat = dest_boat
	_evac_jump_start = global_position
	_evac_jump_end = cand_pos
	_evac_jump_elapsed = 0.0
	_evac_jump_duration = 0.30
	_evac_jump_arc_h = 0.72
	_facing_world = Vector3(cand_pos.x - global_position.x, 0.0, cand_pos.z - global_position.z).normalized()
	_apply_sprite_squash(Vector3(0.90, 1.13, 1.0))
	return true


func _step_evac_jump(delta: float) -> void:
	_evac_jump_elapsed += delta
	var t := clampf(_evac_jump_elapsed / maxf(_evac_jump_duration, 0.05), 0.0, 1.0)
	var dest_p := _evac_jump_end
	if is_instance_valid(_evac_jump_target_boat) and not _evac_jump_target_boat.is_sinking:
		if _has_dest_local and _dest_local_boat == _evac_jump_target_boat:
			dest_p = _evac_jump_target_boat.to_global(_dest_local_pos)
		dest_p.y = _evac_jump_target_boat.get_current_deck_y()
	var pos := _evac_jump_start.lerp(dest_p, t)
	pos.y += sin(t * PI) * _evac_jump_arc_h
	global_position = pos
	_moved_this_frame = true
	_update_sprite_animation(delta)
	if t >= 1.0:
		_is_evac_jumping = false
		global_position = dest_p
		_refresh_riding_boat_binding()
		_register_riding_boat_load()
		if is_instance_valid(_evac_jump_target_boat) and not _evac_jump_target_boat.is_sinking:
			if has_target_boat and target_boat == _evac_jump_target_boat:
				_try_board_target_boat()
			else:
				_evac_jump_target_boat.try_auto_takeover_by_deck_crew()
		_evac_jump_target_boat = null


func _try_board_target_boat() -> void:
	if not is_instance_valid(target_boat) or target_boat.is_sinking:
		_path.clear()
		_has_active_move_order = false
		_set_blocked(true)
		return
	if target_boat.is_big_ship:
		if target_boat.accept_ally_crew_into_big_ship(null):
			arrived_and_boarded.emit(self, target_boat)
			_dead = true
			queue_free()
		else:
			_path.clear()
			_has_active_move_order = false
			_set_blocked(true)
		return
	# 小船统一为真实实体留驻甲板，不再销毁 CrewUnit：交由船只统一仲裁（防多小人重复接管）
	var dest_b := target_boat
	_has_active_move_order = false
	has_target_boat = false
	target_boat = null
	_path.clear()
	_set_blocked(false)
	dest_b.try_auto_takeover_by_deck_crew()
	arrived_and_boarded.emit(self, dest_b)
