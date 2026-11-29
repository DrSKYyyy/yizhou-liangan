class_name P2Commander
extends Node3D
## 《一舟两岸》玩家 2 纯上帝视角单鼠标指挥官
## 严格遵守定稿象棋式单鼠标交互：
## - 左键：统一选中/确认（小本营->派人；己方船->控船显示绿色轴向格与悬停虚影，再左键确认航行；
##         跑路船手->改道；北水闸->控闸；敌船/无主船无效果，重复左键同目标无多余触发）
## - 滚轮（仅控船态）：90° 旋转选中船只，立即刷新绿色轴向高亮格与悬停虚影
## - 右键：控船态->切为选中该船船手（再左键派其出舱接力，再右键取消）；控闸态->开关北水闸；其他态->取消选中

signal selection_hint_changed(hint_text: String)
signal crew_dispatched(crew: CrewUnit)
signal boat_commanded(boat: BoatEntity, action_name: String)

enum Mode {
	IDLE,
	HARBOR_DISPATCH,
	BOAT_CONTROL,
	BOAT_CREW_TRANSFER,
	CREW_REDIRECT,
	WATERGATE_CONTROL,
}

var grid_manager: RiverGridManager = null
var balance: GameplayBalance = null
var watergate_ctrl: WatergateController = null
var camera: Camera3D = null
var crew_parent: Node3D = null
var enabled: bool = true

var mode: int = Mode.IDLE
var selected_harbor_id: String = ""
var selected_boat: BoatEntity = null
var selected_crew: CrewUnit = null

var _reachable_anchors: Array[Vector2i] = []
var _hovered_anchor: Vector2i = Vector2i(-999, -999)
var _has_hovered_anchor: bool = false

var _highlight_root: Node3D = null
var _ghost_boat_mesh: MeshInstance3D = null
var _harbor_markers_root: Node3D = null
var _harbor_ring_map: Dictionary = {} # harbor_id -> MeshInstance3D

var _mat_tile_green: StandardMaterial3D = null
var _mat_tile_hover: StandardMaterial3D = null
var _mat_ghost_boat: StandardMaterial3D = null


func setup(
	p_grid: RiverGridManager,
	p_balance: GameplayBalance,
	p_watergate: WatergateController,
	p_camera: Camera3D,
	p_crew_parent: Node3D
) -> void:
	grid_manager = p_grid
	balance = p_balance if p_balance != null else GameplayBalance.new()
	watergate_ctrl = p_watergate
	camera = p_camera
	crew_parent = p_crew_parent if p_crew_parent != null else self

	_init_materials()
	_build_overlay_nodes()
	_build_harbor_select_rings()

	if grid_manager and not grid_manager.grid_changed.is_connected(_on_grid_changed):
		grid_manager.grid_changed.connect(_on_grid_changed)

	clear_selection()


func _exit_tree() -> void:
	if grid_manager and is_instance_valid(grid_manager) and grid_manager.grid_changed.is_connected(_on_grid_changed):
		grid_manager.grid_changed.disconnect(_on_grid_changed)


func _init_materials() -> void:
	_mat_tile_green = StandardMaterial3D.new()
	_mat_tile_green.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_tile_green.albedo_color = Color(0.22, 0.98, 0.48, 0.56)
	_mat_tile_green.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_tile_green.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat_tile_green.render_priority = 6

	_mat_tile_hover = StandardMaterial3D.new()
	_mat_tile_hover.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_tile_hover.albedo_color = Color(0.38, 1.0, 0.66, 0.72)
	_mat_tile_hover.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_tile_hover.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat_tile_hover.render_priority = 7

	_mat_ghost_boat = StandardMaterial3D.new()
	_mat_ghost_boat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_ghost_boat.albedo_color = Color(0.32, 1.0, 0.76, 0.54)
	_mat_ghost_boat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_ghost_boat.render_priority = 7


func _build_overlay_nodes() -> void:
	if _highlight_root != null and is_instance_valid(_highlight_root):
		_clear_highlight_tiles()
	else:
		_highlight_root = Node3D.new()
		_highlight_root.name = "AxisHighlightTiles"
		add_child(_highlight_root)

	if _ghost_boat_mesh == null or not is_instance_valid(_ghost_boat_mesh):
		_ghost_boat_mesh = MeshInstance3D.new()
		_ghost_boat_mesh.name = "HoverBoatGhost"
		var bm := BoxMesh.new()
		bm.size = Vector3(1.96, 0.46, 4.52)
		_ghost_boat_mesh.mesh = bm
		_ghost_boat_mesh.material_override = _mat_ghost_boat
		_ghost_boat_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_ghost_boat_mesh)
	_ghost_boat_mesh.visible = false


func _build_harbor_select_rings() -> void:
	if _harbor_markers_root != null and is_instance_valid(_harbor_markers_root):
		for c in _harbor_markers_root.get_children():
			c.queue_free()
	else:
		_harbor_markers_root = Node3D.new()
		_harbor_markers_root.name = "HarborRings"
		add_child(_harbor_markers_root)
	_harbor_ring_map.clear()
	if grid_manager == null:
		return
	for hid in grid_manager.get_all_harbor_ids():
		var pos := grid_manager.get_harbor_dispatch_world(hid)
		var mi := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 1.05
		torus.outer_radius = 1.28
		mi.mesh = torus
		mi.position = pos + Vector3(0.0, 0.08, 0.0)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(0.24, 0.88, 1.0, 0.85)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		_harbor_markers_root.add_child(mi)
		_harbor_ring_map[hid] = mi


func select_boat_for_control(boat: BoatEntity, preview_anchor: Vector2i = Vector2i(-999, -999)) -> bool:
	## 供自动化核验或外部调用的显式选中己方船接口（点亮绿色轴向可滑行格与可选悬停船影）
	if not is_instance_valid(boat) or not boat.is_controllable_by_p2():
		return false
	clear_selection()
	selected_boat = boat
	selected_boat.set_selected_highlight(true)
	mode = Mode.BOAT_CONTROL
	_refresh_boat_axis_highlights()
	if preview_anchor != Vector2i(-999, -999) and (preview_anchor in _reachable_anchors) and _ghost_boat_mesh:
		var cells := selected_boat.compute_cells_for(preview_anchor, selected_boat.orientation)
		_ghost_boat_mesh.global_position = grid_manager.get_cells_center_world(cells, grid_manager.water_y + 0.36)
		_ghost_boat_mesh.rotation.y = 0.0 if selected_boat.orientation == BoatEntity.Orientation.VERTICAL else (PI * 0.5)
		_ghost_boat_mesh.visible = true
	_emit_hint()
	return true


func clear_selection() -> void:
	if is_instance_valid(selected_boat):
		selected_boat.set_selected_highlight(false)
	if is_instance_valid(selected_crew):
		selected_crew.set_selected(false)
	if watergate_ctrl:
		watergate_ctrl.set_selected_highlight(false)
	for hid in _harbor_ring_map.keys():
		(_harbor_ring_map[hid] as MeshInstance3D).visible = false

	selected_harbor_id = ""
	selected_boat = null
	selected_crew = null
	mode = Mode.IDLE
	_reachable_anchors.clear()
	_has_hovered_anchor = false
	_clear_highlight_tiles()
	if _ghost_boat_mesh:
		_ghost_boat_mesh.visible = false
	_emit_hint()


func _on_grid_changed() -> void:
	if mode == Mode.BOAT_CONTROL:
		if not is_instance_valid(selected_boat) or not selected_boat.is_controllable_by_p2():
			clear_selection()
		else:
			_refresh_boat_axis_highlights()
	elif mode == Mode.BOAT_CREW_TRANSFER:
		if not is_instance_valid(selected_boat) or not selected_boat.is_controllable_by_p2():
			clear_selection()
	elif mode == Mode.CREW_REDIRECT:
		if not is_instance_valid(selected_crew) or not selected_crew.is_alive():
			clear_selection()


# ─── 输入处理（左键选中/确认、滚轮旋转、右键子操作/取消） ───

func _unhandled_input(event: InputEvent) -> void:
	if not enabled or grid_manager == null:
		return
	var cam := _resolve_camera()
	if cam == null:
		return

	if event is InputEventMouseMotion:
		if mode == Mode.BOAT_CONTROL:
			_update_boat_hover_ghost((event as InputEventMouseMotion).position)
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			return

		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				_handle_left_click(mb.position)
				get_viewport().set_input_as_handled()
			MOUSE_BUTTON_RIGHT:
				_handle_right_click()
				get_viewport().set_input_as_handled()
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if mode == Mode.BOAT_CONTROL and is_instance_valid(selected_boat):
					_handle_rotate_selected_boat()
					get_viewport().set_input_as_handled()


func _handle_left_click(screen_pos: Vector2) -> void:
	var hit_world := _raycast_water_plane(screen_pos)
	var hit_cell := grid_manager.world_to_grid(hit_world)

	# 1. 若处于“派人 / 船手出舱转移 / 船手改道”态 -> 左键确认目的地
	if mode == Mode.HARBOR_DISPATCH:
		_confirm_harbor_dispatch(hit_world, hit_cell)
		return

	if mode == Mode.BOAT_CREW_TRANSFER:
		_confirm_boat_crew_transfer(hit_world, hit_cell)
		return

	if mode == Mode.CREW_REDIRECT:
		_confirm_crew_redirect(hit_world, hit_cell)
		return

	# 2. 若处于“控船态” -> 优先检查是否点中绿色可滑行格
	if mode == Mode.BOAT_CONTROL and is_instance_valid(selected_boat):
		var chosen_anchor := _match_reachable_anchor_for_cell(hit_cell)
		if chosen_anchor != Vector2i(-999, -999):
			if selected_boat.command_sail_to(chosen_anchor):
				_play_sfx("ui_click")
				boat_commanded.emit(selected_boat, "sail")
				_refresh_boat_axis_highlights()
			return
		# 重复点击同一艘船 -> 无多余触发
		var clicked_same := grid_manager.get_boat_at_cell(hit_cell)
		if clicked_same == selected_boat:
			return

	# 3. 通用选中检测优先级：跑路中船手 -> 己方船只 -> 北水闸 -> 港湾小本营
	var crew := _pick_crew_near_world(hit_world, 1.35)
	if crew != null:
		if mode == Mode.CREW_REDIRECT and selected_crew == crew:
			return
		clear_selection()
		selected_crew = crew
		selected_crew.set_selected(true)
		mode = Mode.CREW_REDIRECT
		_play_sfx("ui_click")
		_emit_hint()
		return

	var boat := grid_manager.get_boat_at_cell(hit_cell) as BoatEntity
	if boat != null:
		if boat.is_controllable_by_p2():
			if mode == Mode.BOAT_CONTROL and selected_boat == boat:
				return
			clear_selection()
			selected_boat = boat
			selected_boat.set_selected_highlight(true)
			mode = Mode.BOAT_CONTROL
			_refresh_boat_axis_highlights()
			_update_boat_hover_ghost(screen_pos)
			_play_sfx("ui_click")
			_emit_hint()
		# 敌船 / 无主船：左键无效果
		return

	if grid_manager.is_watergate_cell(hit_cell) and watergate_ctrl != null and not watergate_ctrl.is_destroyed:
		if mode == Mode.WATERGATE_CONTROL:
			return
		clear_selection()
		mode = Mode.WATERGATE_CONTROL
		watergate_ctrl.set_selected_highlight(true)
		_play_sfx("ui_click")
		_emit_hint()
		return

	var harbor_id := _pick_harbor_at(hit_world, hit_cell)
	if harbor_id != "":
		if mode == Mode.HARBOR_DISPATCH and selected_harbor_id == harbor_id:
			return
		clear_selection()
		selected_harbor_id = harbor_id
		mode = Mode.HARBOR_DISPATCH
		if _harbor_ring_map.has(harbor_id):
			(_harbor_ring_map[harbor_id] as MeshInstance3D).visible = true
		_play_sfx("ui_click")
		_emit_hint()
		return


func _handle_right_click() -> void:
	match mode:
		Mode.BOAT_CONTROL:
			if is_instance_valid(selected_boat) and selected_boat.is_controllable_by_p2():
				mode = Mode.BOAT_CREW_TRANSFER
				_clear_highlight_tiles()
				if _ghost_boat_mesh:
					_ghost_boat_mesh.visible = false
				_play_sfx("ui_click")
				_emit_hint()
			else:
				clear_selection()
		Mode.BOAT_CREW_TRANSFER:
			# 未选目的地时再次右键取消选中船手
			clear_selection()
		Mode.WATERGATE_CONTROL:
			if watergate_ctrl and not watergate_ctrl.is_destroyed:
				watergate_ctrl.toggle_gate()
				_emit_hint()
			else:
				clear_selection()
		Mode.HARBOR_DISPATCH, Mode.CREW_REDIRECT:
			clear_selection()
		_:
			pass


func _handle_rotate_selected_boat() -> void:
	if not is_instance_valid(selected_boat) or not selected_boat.is_controllable_by_p2():
		clear_selection()
		return
	if selected_boat.command_rotate_90():
		_play_sfx("ui_click")
		boat_commanded.emit(selected_boat, "rotate")
		_refresh_boat_axis_highlights()
		var mouse_pos := get_viewport().get_mouse_position()
		_update_boat_hover_ghost(mouse_pos)


# ─── 船手派发、出舱接力与改道 ───

func _confirm_harbor_dispatch(_hit_world: Vector3, hit_cell: Vector2i) -> void:
	if selected_harbor_id == "":
		clear_selection()
		return
	var target_boat := grid_manager.get_boat_at_cell(hit_cell) as BoatEntity
	var spawn_world := grid_manager.get_harbor_dispatch_world(selected_harbor_id)
	var crew := _spawn_crew_unit(spawn_world, target_boat, hit_cell)
	_play_sfx("ui_click")
	crew_dispatched.emit(crew)
	clear_selection()


func _confirm_boat_crew_transfer(_hit_world: Vector3, hit_cell: Vector2i) -> void:
	if not is_instance_valid(selected_boat) or not selected_boat.is_controllable_by_p2():
		clear_selection()
		return
	var target_boat := grid_manager.get_boat_at_cell(hit_cell) as BoatEntity
	if target_boat == selected_boat:
		clear_selection()
		return
	var origin_world := selected_boat.global_position
	origin_world.y = grid_manager.deck_y
	if selected_boat.release_stationed_crew():
		var crew := _spawn_crew_unit(origin_world, target_boat, hit_cell)
		_play_sfx("ui_click")
		crew_dispatched.emit(crew)
	clear_selection()


func _confirm_crew_redirect(_hit_world: Vector3, hit_cell: Vector2i) -> void:
	if not is_instance_valid(selected_crew) or not selected_crew.is_alive():
		clear_selection()
		return
	var target_boat := grid_manager.get_boat_at_cell(hit_cell) as BoatEntity
	if target_boat != null:
		selected_crew.set_destination_boat(target_boat)
	else:
		selected_crew.set_destination_cell(hit_cell)
	_play_sfx("ui_click")
	clear_selection()


func _spawn_crew_unit(spawn_world: Vector3, target_boat: BoatEntity, target_cell: Vector2i) -> CrewUnit:
	var crew := CrewUnit.new()
	crew.name = "CrewUnit_%d" % Time.get_ticks_msec()
	crew_parent.add_child(crew)
	crew.setup(grid_manager, balance, spawn_world, target_boat, target_cell)
	return crew


# ─── 轴向绿色高亮格与悬停船只虚影 ───

func _clear_highlight_tiles() -> void:
	if not _highlight_root:
		return
	for c in _highlight_root.get_children():
		c.queue_free()


func _refresh_boat_axis_highlights() -> void:
	_clear_highlight_tiles()
	_reachable_anchors.clear()
	if not is_instance_valid(selected_boat) or grid_manager == null:
		return

	_reachable_anchors = grid_manager.get_axis_reachable_anchors(selected_boat)
	# 收集所有可抵达锚点覆盖的格子（去重）
	var unique_cells: Dictionary = {}
	for anc in _reachable_anchors:
		for c in selected_boat.compute_cells_for(anc, selected_boat.orientation):
			unique_cells[c] = true

	var tile_sz := grid_manager.cell_size * 0.90
	for cell_key in unique_cells.keys():
		var c := cell_key as Vector2i
		var mi := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(tile_sz, tile_sz)
		mi.mesh = plane
		mi.material_override = _mat_tile_green
		mi.position = grid_manager.grid_to_world(c, grid_manager.water_y + 0.16)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_highlight_root.add_child(mi)


func _update_boat_hover_ghost(screen_pos: Vector2) -> void:
	if mode != Mode.BOAT_CONTROL or not is_instance_valid(selected_boat) or _ghost_boat_mesh == null:
		if _ghost_boat_mesh:
			_ghost_boat_mesh.visible = false
		return
	var hit_world := _raycast_water_plane(screen_pos)
	var hit_cell := grid_manager.world_to_grid(hit_world)
	var anc := _match_reachable_anchor_for_cell(hit_cell)
	if anc != Vector2i(-999, -999):
		_has_hovered_anchor = true
		_hovered_anchor = anc
		var cells := selected_boat.compute_cells_for(anc, selected_boat.orientation)
		_ghost_boat_mesh.global_position = grid_manager.get_cells_center_world(cells, grid_manager.water_y + 0.30)
		_ghost_boat_mesh.rotation.y = 0.0 if selected_boat.orientation == BoatEntity.Orientation.VERTICAL else (PI * 0.5)
		_ghost_boat_mesh.visible = true
	else:
		_has_hovered_anchor = false
		_ghost_boat_mesh.visible = false


func _match_reachable_anchor_for_cell(clicked_cell: Vector2i) -> Vector2i:
	if not is_instance_valid(selected_boat):
		return Vector2i(-999, -999)
	# 优先精确命中锚点
	if clicked_cell in _reachable_anchors:
		return clicked_cell
	# 其次命中该锚点所占的第 2 格（更符合直觉，点船头/船尾格都能滑过去）
	for anc in _reachable_anchors:
		var cells := selected_boat.compute_cells_for(anc, selected_boat.orientation)
		if clicked_cell in cells:
			return anc
	return Vector2i(-999, -999)


# ─── 拾取辅助 ───

func _resolve_camera() -> Camera3D:
	if is_instance_valid(camera):
		return camera
	if get_viewport():
		camera = get_viewport().get_camera_3d()
	return camera


func _raycast_water_plane(screen_pos: Vector2) -> Vector3:
	var cam := _resolve_camera()
	if cam == null:
		return Vector3.ZERO
	var ray_origin := cam.project_ray_origin(screen_pos)
	var ray_dir := cam.project_ray_normal(screen_pos)
	var plane := Plane(Vector3.UP, grid_manager.water_y if grid_manager else 0.0)
	var hit = plane.intersects_ray(ray_origin, ray_dir)
	if hit is Vector3:
		return hit as Vector3
	return Vector3.ZERO


func _pick_crew_near_world(world_pos: Vector3, max_radius: float) -> CrewUnit:
	var best: CrewUnit = null
	var best_d := max_radius
	for n in get_tree().get_nodes_in_group("crew_units"):
		if not is_instance_valid(n) or not (n is CrewUnit):
			continue
		var cu := n as CrewUnit
		if not cu.is_alive():
			continue
		var d := Vector2(cu.global_position.x - world_pos.x, cu.global_position.z - world_pos.z).length()
		if d < best_d:
			best_d = d
			best = cu
	return best


func _pick_harbor_at(world_pos: Vector3, cell: Vector2i) -> String:
	# 1. 点中港湾水域（且无船）直接识别
	var hid := grid_manager.get_harbor_at_cell(cell)
	if hid != "":
		return hid
	# 2. 点中岸边小本营岸台格或派兵点附近 2.6m 内
	for candidate in grid_manager.get_all_harbor_ids():
		if cell in grid_manager.get_harbor_bank_cells(candidate):
			return candidate
		var dp := grid_manager.get_harbor_dispatch_world(candidate)
		if Vector2(dp.x - world_pos.x, dp.z - world_pos.z).length() <= 2.6:
			return candidate
	return ""


func _emit_hint() -> void:
	var txt := ""
	match mode:
		Mode.IDLE:
			txt = "P2 待命：左键点选【己方船 / 港湾小本营 / 跑路船手 / 北水闸】"
		Mode.HARBOR_DISPATCH:
			txt = "已选小本营：左键点地图目标船/格派出船手 | 右键取消"
		Mode.BOAT_CONTROL:
			txt = "控船中：左键点绿色高亮格航行 | 滚轮 90° 旋转 | 右键选出船手接力"
		Mode.BOAT_CREW_TRANSFER:
			txt = "已选该船船手：左键点新目标船/格出舱转移（本船将变无主） | 右键取消"
		Mode.CREW_REDIRECT:
			txt = "船手改道中：左键点新目的地立刻重算路线 | 右键取消"
		Mode.WATERGATE_CONTROL:
			var st := "开启" if (watergate_ctrl and watergate_ctrl.is_open) else "关闭"
			txt = "控闸中（当前%s）：右键切换开/关（关门夹伤门洞敌军）" % st
	selection_hint_changed.emit(txt)


func _play_sfx(event_id: String) -> void:
	var am := get_node_or_null("/root/AudioManager")
	if am and am.has_method("play_sfx"):
		am.call("play_sfx", event_id, 0.0, 1.0)
