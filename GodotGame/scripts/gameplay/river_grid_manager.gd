class_name RiverGridManager
extends Node
## 《一舟两岸》全图逻辑网格与动态寻路管理器
## 严禁写死地图行列：所有维度与区域均由注入的 battle_map 节点动态读取。
## 职责：
## 1. 维护全图水域/岸壁/北水闸/江心石墩/4个港湾/主河道/上游区的逻辑占用表；
## 2. 轴向“城堡式”可滑行锚点查询 & 90° 旋转合法性检测；
## 3. 单向水流定时下推（自下而上，阻挡传递 + 底边全宽自然退场）；
## 4. 实时动态 A* 网格寻路（岸台 + 石墩 + 船只甲板），暴露 grid_changed 信号。

signal grid_changed()
signal boat_exited_downstream(boat: Node3D)

enum CellType {
	WALL,           ## 岸壁/堡墙（不可行船、不可步行）
	BANK_PLATFORM,  ## 小本营岸台（不可行船、可步行）
	MAIN_RIVER,     ## 主河道水域（可行船、无船不可步行）
	UPSTREAM,       ## 上游刷怪水域（可行船）
	WATERGATE,      ## 北水闸水域（开时可行船、关时阻挡）
	CENTRAL_PIER,   ## 江心石墩（不可行船、可步行/跳跃）
	HARBOR_WATER,   ## 4个内凹港湾水域（可行船、安全保护区）
}

var battle_map: Node3D = null
var balance: GameplayBalance = null

# 动态读取自 battle_map 的维度与常量
var grid_cols: int = 8
var grid_rows: int = 10
var cell_size: float = 2.5
var grid_origin: Vector3 = Vector3(-10.0, 0.0, -15.0)
var water_y: float = 0.0
var deck_y: float = 0.48
var pier_top_y: float = 0.56
var bank_y: float = 1.15
var corridor_y: float = 0.52
var upstream_row_start: int = -3
var upstream_row_end: int = -2
var watergate_row: int = -1
var watergate_cols: Array[int] = [2, 3, 4, 5]
var central_pier_cells: Array[Vector2i] = []
var harbor_definitions: Dictionary = {}
var defense_line_row: int = 10
var defense_line_z: float = 10.0

var min_col: int = -2
var max_col: int = 9
var min_row: int = -3
var max_row: int = 10

var watergate_open: bool = true

# cell(Vector2i) -> CellType
var _cell_types: Dictionary = {}
# cell(Vector2i) -> BoatEntity (Node3D)，包含静止占格与运动期扫掠锁格（绝对互斥，严禁覆写他船）
var _boat_occupancy: Dictionary = {}
# BoatEntity -> Array[Vector2i]，记录每艘船当前在 _boat_occupancy 中锁定的全部格子
var _boat_locked_cells: Dictionary = {}
# 注册在场的全部船只列表
var _boats: Array[Node3D] = []
# harbor_id -> Array[Vector2i] 小本营岸台/长廊格（供船手起点/全员步行/A*连通）
var _harbor_bank_cells: Dictionary = {}
# cell(Vector2i) -> harbor_id / camp_id
var _cell_to_harbor: Dictionary = {}
# camp_id -> true（标记采用左右青石长廊格局的新营地）
var _corridor_camp_ids: Dictionary = {}
# camp_id -> Dictionary（精确长廊世界边界：surf_x_min/max, hard_outer_x, water_edge_x, z_min/max 等）
var _corridor_bounds: Dictionary = {}


func initialize(map_node: Node3D, cfg: GameplayBalance) -> void:
	battle_map = map_node
	balance = cfg if cfg != null else GameplayBalance.new()
	_read_map_config()
	_rebuild_static_grid()
	_boat_occupancy.clear()
	_boat_locked_cells.clear()
	_boats.clear()
	grid_changed.emit()


func _read_map_config() -> void:
	if battle_map == null:
		return
	grid_cols = int(_get_map_prop("GRID_COLS", 8))
	grid_rows = int(_get_map_prop("GRID_ROWS", 10))
	cell_size = float(_get_map_prop("CELL_SIZE", 2.5))
	grid_origin = _get_map_prop("GRID_ORIGIN", Vector3(-10.0, 0.0, -15.0))
	water_y = float(_get_map_prop("WATER_Y", 0.0))
	deck_y = float(_get_map_prop("DECK_Y", 0.48))
	pier_top_y = float(_get_map_prop("PIER_TOP_Y", 0.56))
	bank_y = float(_get_map_prop("BANK_Y", 1.15))
	corridor_y = float(_get_map_prop("CORRIDOR_Y", 0.52))

	# 兼容 UPSTREAM_ROW_START/END 或 UPSTREAM_ROWS 数组
	var up_rows = _get_map_prop("UPSTREAM_ROWS", null)
	if up_rows is Array and not up_rows.is_empty():
		var r_min := int(up_rows[0])
		var r_max := int(up_rows[0])
		for rv in up_rows:
			r_min = mini(r_min, int(rv))
			r_max = maxi(r_max, int(rv))
		upstream_row_start = r_min
		upstream_row_end = r_max
	else:
		upstream_row_start = int(_get_map_prop("UPSTREAM_ROW_START", -3))
		upstream_row_end = int(_get_map_prop("UPSTREAM_ROW_END", -2))

	watergate_row = int(_get_map_prop("WATERGATE_ROW", -1))
	watergate_cols.clear()
	var wg_raw = _get_map_prop("WATERGATE_COLS", [2, 3, 4, 5])
	if wg_raw is Array:
		for c in wg_raw:
			watergate_cols.append(int(c))

	central_pier_cells.clear()
	var pier_raw = _get_map_prop("CENTRAL_PIER_CELLS", [])
	if pier_raw is Array:
		for v in pier_raw:
			if v is Vector2i:
				central_pier_cells.append(v)

	# 兼容 HARBOR_DEFINITIONS 或 HARBORS
	var h_raw = _get_map_prop("HARBOR_DEFINITIONS", null)
	if h_raw == null:
		h_raw = _get_map_prop("HARBORS", {})
	harbor_definitions = h_raw.duplicate(true) if h_raw is Dictionary else {}

	defense_line_row = int(_get_map_prop("DEFENSE_LINE_ROW", grid_rows))
	defense_line_z = float(_get_map_prop("DEFENSE_LINE_Z", grid_origin.z + float(defense_line_row) * cell_size))

	min_col = -2
	max_col = grid_cols + 1
	min_row = mini(upstream_row_start, -3)
	max_row = maxi(defense_line_row, grid_rows)
	for hid in harbor_definitions.keys():
		var h: Dictionary = harbor_definitions[hid]
		var h_cs := int(h.get("col_start", -2))
		var h_ce := int(h.get("col_end", grid_cols + 1))
		var h_bc := int(h.get("bank_col", h_cs))
		min_col = mini(min_col, mini(h_cs, h_bc) - 1)
		max_col = maxi(max_col, maxi(h_ce, h_bc) + 1)


func _get_map_prop(prop_name: String, fallback: Variant) -> Variant:
	if battle_map == null:
		return fallback
	var v = battle_map.get(prop_name)
	if v != null:
		return v
	var scr: Script = battle_map.get_script() as Script
	if scr != null:
		var cmap: Dictionary = scr.get_script_constant_map()
		if cmap.has(prop_name):
			return cmap[prop_name]
	return fallback


func _rebuild_static_grid() -> void:
	_cell_types.clear()
	_cell_to_harbor.clear()
	_harbor_bank_cells.clear()
	_corridor_camp_ids.clear()
	_corridor_bounds.clear()

	for c in range(min_col, max_col + 1):
		for r in range(min_row, max_row + 1):
			var cell := Vector2i(c, r)
			_cell_types[cell] = CellType.WALL

	# 主河道
	for c in range(0, grid_cols):
		for r in range(0, grid_rows):
			_cell_types[Vector2i(c, r)] = CellType.MAIN_RIVER

	# 上游刷怪区
	for c in range(0, grid_cols):
		for r in range(upstream_row_start, upstream_row_end + 1):
			_cell_types[Vector2i(c, r)] = CellType.UPSTREAM

	# 北水闸
	for c in watergate_cols:
		_cell_types[Vector2i(c, watergate_row)] = CellType.WATERGATE

	# 江心石墩
	for p in central_pier_cells:
		_cell_types[p] = CellType.CENTRAL_PIER

	# 营地区域：新格局（is_corridor=true 或 bank_col == col_start..col_end）取消 HARBOR_WATER，
	# 直接在左右侧建立 BANK_PLATFORM 青石长廊；旧格局配置自动兼容回退
	for hid_key in harbor_definitions.keys():
		var hid := str(hid_key)
		var h: Dictionary = harbor_definitions[hid_key]
		var cs := int(h.get("col_start", 0))
		var ce := int(h.get("col_end", 0))
		var rs := int(h.get("row_start", 0))
		var re := int(h.get("row_end", 0))
		var side := str(h.get("side", "west"))
		var is_corridor := bool(h.get("is_corridor", false)) or (h.has("bank_col") and int(h.get("bank_col", -999)) == cs and cs == ce)

		if is_corridor:
			var bank_col := int(h.get("bank_col", cs))
			var bank_list: Array[Vector2i] = []
			for r in range(rs, re + 1):
				var bc := Vector2i(bank_col, r)
				_cell_types[bc] = CellType.BANK_PLATFORM
				_cell_to_harbor[bc] = hid
				bank_list.append(bc)
			_harbor_bank_cells[hid] = bank_list
			_corridor_camp_ids[hid] = true

			var cell_x_min := grid_origin.x + float(bank_col) * cell_size
			var cell_x_max := grid_origin.x + float(bank_col + 1) * cell_size
			var z_min := grid_origin.z + float(rs) * cell_size
			var z_max := grid_origin.z + float(re + 1) * cell_size
			var is_west := (side == "west" or bank_col < 0)
			_corridor_bounds[hid] = {
				"side": "west" if is_west else "east",
				"bank_col": bank_col,
				"dock_col": 0 if is_west else (grid_cols - 1),
				"row_start": rs,
				"row_end": re,
				"surf_x_min": (cell_x_min + 0.05) if is_west else cell_x_min,
				"surf_x_max": cell_x_max if is_west else (cell_x_max - 0.05),
				"hard_outer_x": (cell_x_min + 0.15) if is_west else (cell_x_max - 0.15),
				"water_edge_x": cell_x_max if is_west else cell_x_min,
				"z_min": z_min,
				"z_max": z_max,
				"center_x": (cell_x_min + cell_x_max) * 0.5,
			}
		else:
			for c in range(cs, ce + 1):
				for r in range(rs, re + 1):
					var cell := Vector2i(c, r)
					_cell_types[cell] = CellType.HARBOR_WATER
					_cell_to_harbor[cell] = hid

			var bank_col := (cs - 1) if side == "west" else (ce + 1)
			var bank_list: Array[Vector2i] = []
			for r in range(rs, re + 1):
				var bc := Vector2i(bank_col, r)
				_cell_types[bc] = CellType.BANK_PLATFORM
				_cell_to_harbor[bc] = hid
				bank_list.append(bc)
			_harbor_bank_cells[hid] = bank_list


# ─── 坐标互转与区域查询 ───

func grid_to_world(cell: Vector2i, height_y: float = -999.0) -> Vector3:
	var y_val := water_y if height_y < -900.0 else height_y
	return Vector3(
		grid_origin.x + (float(cell.x) + 0.5) * cell_size,
		y_val,
		grid_origin.z + (float(cell.y) + 0.5) * cell_size
	)


func world_to_grid(world_pos: Vector3) -> Vector2i:
	var c := int(floor((world_pos.x - grid_origin.x) / cell_size))
	var r := int(floor((world_pos.z - grid_origin.z) / cell_size))
	return Vector2i(c, r)


func get_cells_center_world(cells: Array[Vector2i], height_y: float = -999.0) -> Vector3:
	if cells.is_empty():
		return Vector3.ZERO
	var sum := Vector3.ZERO
	for cell in cells:
		sum += grid_to_world(cell, height_y)
	return sum / float(cells.size())


func get_cell_type(cell: Vector2i) -> CellType:
	return _cell_types.get(cell, CellType.WALL) as CellType


func get_harbor_at_cell(cell: Vector2i) -> String:
	return str(_cell_to_harbor.get(cell, ""))


func is_cell_in_harbor(cell: Vector2i) -> bool:
	return get_cell_type(cell) == CellType.HARBOR_WATER


func is_in_harbor_cell(cell: Vector2i) -> bool:
	return is_cell_in_harbor(cell)


func is_cell_walkable_land(cell: Vector2i) -> bool:
	var ctype := get_cell_type(cell)
	return ctype == CellType.CENTRAL_PIER or ctype == CellType.BANK_PLATFORM


func get_corridor_y() -> float:
	return corridor_y


func get_camp_corridor_cells(camp_id: String) -> Array[Vector2i]:
	return get_harbor_bank_cells(camp_id)


func get_camp_id_at_bank_cell(cell: Vector2i) -> String:
	if get_cell_type(cell) != CellType.BANK_PLATFORM:
		return ""
	return str(_cell_to_harbor.get(cell, ""))


func get_corridor_world_bounds(camp_id: String) -> Dictionary:
	if _corridor_bounds.has(camp_id):
		return (_corridor_bounds[camp_id] as Dictionary).duplicate()
	return {}


func is_corridor_layout() -> bool:
	return not _corridor_bounds.is_empty()


func _is_valid_corridor_dock_boat(boat: Node3D) -> bool:
	if boat == null or not is_instance_valid(boat):
		return false
	if bool(boat.get("is_sinking")):
		return false
	if int(boat.get("_motion_state")) != BoatEntity.MotionState.IDLE:
		return false
	if bool(boat.get("is_big_ship")):
		return boat.has_method("can_accept_more_ally_crew") and bool(boat.call("can_accept_more_ally_crew"))
	return true


func get_corridor_dock_boats(camp_id: String) -> Array[Node3D]:
	## 返回当前紧靠该侧长廊（西侧 col=0 / 东侧 col=grid_cols-1）且在 row_start..row_end 范围内、
	## 静止、非沉没、可登船的船只列表（供 P2 高亮引导与派兵检验使用）。
	var out: Array[Node3D] = []
	if not harbor_definitions.has(camp_id):
		return out
	var h: Dictionary = harbor_definitions[camp_id]
	var side := str(h.get("side", "west"))
	var rs := int(h.get("row_start", 0))
	var re := int(h.get("row_end", 0))
	var dock_col := 0 if side == "west" else (grid_cols - 1)
	if not _corridor_camp_ids.has(camp_id):
		# 兼容旧港湾格局回退
		var cs := int(h.get("col_start", dock_col))
		var ce := int(h.get("col_end", dock_col))
		for c in range(mini(cs, dock_col), maxi(ce, dock_col) + 1):
			for r in range(rs, re + 1):
				var cell_fb := Vector2i(c, r)
				var b_fb := get_boat_at_cell(cell_fb)
				if not _is_valid_corridor_dock_boat(b_fb) or (b_fb in out):
					continue
				var occ_fb: Array[Vector2i] = b_fb.call("get_occupied_cells")
				if cell_fb in occ_fb:
					out.append(b_fb)
		return out

	for r in range(rs, re + 1):
		var cell := Vector2i(dock_col, r)
		var b := get_boat_at_cell(cell)
		if not _is_valid_corridor_dock_boat(b) or (b in out):
			continue
		var occ_cells: Array[Vector2i] = b.call("get_occupied_cells")
		if cell in occ_cells:
			out.append(b)
	return out


func get_harbor_bank_cells(harbor_id: String) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if _harbor_bank_cells.has(harbor_id):
		for c in _harbor_bank_cells[harbor_id]:
			out.append(c as Vector2i)
	return out


func get_harbor_dispatch_cell(harbor_id: String) -> Vector2i:
	var cells := get_harbor_bank_cells(harbor_id)
	if cells.is_empty():
		return Vector2i(-1, 7)
	return cells[cells.size() / 2]


func get_harbor_dispatch_world(harbor_id: String) -> Vector3:
	if harbor_definitions.has(harbor_id):
		var h: Dictionary = harbor_definitions[harbor_id]
		if h.has("dispatch_pos"):
			return h["dispatch_pos"] as Vector3
	var y_val := corridor_y if _corridor_camp_ids.has(harbor_id) else bank_y
	return grid_to_world(get_harbor_dispatch_cell(harbor_id), y_val)


func get_all_harbor_ids() -> Array[String]:
	var ids: Array[String] = []
	for k in harbor_definitions.keys():
		ids.append(str(k))
	return ids


func is_watergate_cell(cell: Vector2i) -> bool:
	return cell.y == watergate_row and (cell.x in watergate_cols)


func set_watergate_open(is_open: bool) -> void:
	if watergate_open == is_open:
		return
	watergate_open = is_open
	grid_changed.emit()


func is_cell_navigable_for_boat(cell: Vector2i, allow_exit_downstream: bool = false, allow_harbor: bool = true) -> bool:
	# 允许水流将船只推出底边防线格以触发退场
	if allow_exit_downstream and cell.y >= defense_line_row and cell.x >= 0 and cell.x < grid_cols:
		return true
	var ctype := get_cell_type(cell)
	match ctype:
		CellType.MAIN_RIVER, CellType.UPSTREAM:
			return true
		CellType.HARBOR_WATER:
			return allow_harbor
		CellType.WATERGATE:
			return true # 2026-12-01 新规则：水闸永远常开
		_:
			return false


# ─── 船只注册与严格互斥占位锁（杜绝穿模与覆盖丢船） ───

func register_boat(boat: Node3D) -> bool:
	if boat == null or boat in _boats:
		return false
	var cells: Array[Vector2i] = boat.call("get_occupied_cells")
	if cells.is_empty():
		return false
	for c in cells:
		if not is_cell_navigable_for_boat(c, false):
			push_warning("[RiverGridManager] 注册船只失败（不可航行格 %s）: %s" % [str(c), boat.name])
			return false
		var occ := get_boat_at_cell(c)
		if occ != null and occ != boat:
			push_warning("[RiverGridManager] 注册船只失败（格子 %s 已被 %s 占用）: %s" % [str(c), occ.name, boat.name])
			return false
	_boats.append(boat)
	_set_boat_locked_cells_internal(boat, cells)
	grid_changed.emit()
	return true


func unregister_boat(boat: Node3D) -> void:
	if boat == null:
		return
	_boats.erase(boat)
	if _boat_locked_cells.has(boat):
		for c in _boat_locked_cells[boat]:
			if _boat_occupancy.get(c) == boat:
				_boat_occupancy.erase(c)
		_boat_locked_cells.erase(boat)
	# 兜底清理任何残留引用
	var to_erase: Array[Vector2i] = []
	for k in _boat_occupancy.keys():
		if _boat_occupancy[k] == boat:
			to_erase.append(k as Vector2i)
	for k in to_erase:
		_boat_occupancy.erase(k)
	grid_changed.emit()


func _set_boat_locked_cells_internal(boat: Node3D, new_locked: Array[Vector2i], allow_skip_other: bool = false) -> bool:
	## 原子替换单艘船的锁定格集合：写前严格校验绝不覆盖其他有效船只
	var unique_new: Array[Vector2i] = []
	var seen: Dictionary = {}
	for c in new_locked:
		if seen.has(c):
			continue
		seen[c] = true
		var occ := get_boat_at_cell(c)
		if occ != null and occ != boat:
			if allow_skip_other:
				continue
			push_error("[RiverGridManager] 严重互斥冲突：船 %s 试图锁定已被 %s 占用的格 %s" % [boat.name, occ.name, str(c)])
			return false
		unique_new.append(c)

	if _boat_locked_cells.has(boat):
		for old_c in _boat_locked_cells[boat]:
			if not seen.has(old_c) and _boat_occupancy.get(old_c) == boat:
				_boat_occupancy.erase(old_c)

	for c in unique_new:
		_boat_occupancy[c] = boat
	_boat_locked_cells[boat] = unique_new
	return true


func update_boat_transit_lock(boat: Node3D, keep_cells: Array[Vector2i]) -> void:
	## 船只航行途中逐步释放身后已经脱离的旧格，即时打通阻断路线
	if not is_instance_valid(boat) or not (boat in _boats):
		return
	var is_big := bool(boat.get("is_big_ship"))
	if _set_boat_locked_cells_internal(boat, keep_cells, is_big):
		grid_changed.emit()


func commit_boat_motion(boat: Node3D, _old_cells: Array[Vector2i], final_cells: Array[Vector2i]) -> void:
	## 船只运动/旋转结束时收束占位格为最终静止占格
	if not is_instance_valid(boat) or not (boat in _boats):
		return
	var is_big := bool(boat.get("is_big_ship"))
	if _set_boat_locked_cells_internal(boat, final_cells, is_big):
		grid_changed.emit()


func get_boat_at_cell(cell: Vector2i) -> Node3D:
	var b = _boat_occupancy.get(cell, null)
	if is_instance_valid(b):
		return b as Node3D
	if b != null:
		_boat_occupancy.erase(cell)
	return null


func get_all_boats() -> Array[Node3D]:
	var alive: Array[Node3D] = []
	for b in _boats:
		if is_instance_valid(b):
			alive.append(b)
	return alive


func are_cells_free_for_boat(
	cells: Array[Vector2i],
	ignore_boat: Node3D = null,
	allow_exit_downstream: bool = false,
	allow_upstream: bool = true,
	allow_harbor: bool = true
) -> bool:
	for c in cells:
		if not allow_upstream and get_cell_type(c) == CellType.UPSTREAM:
			return false
		if not allow_exit_downstream and c.y >= defense_line_row:
			return false
		if not is_cell_navigable_for_boat(c, allow_exit_downstream, allow_harbor):
			return false
		var occ: Node3D = get_boat_at_cell(c)
		if occ != null and occ != ignore_boat:
			return false
	return true


func _are_cells_terrain_navigable(
	cells: Array[Vector2i],
	allow_exit_downstream: bool = false,
	allow_upstream: bool = true,
	allow_harbor: bool = true
) -> bool:
	for c in cells:
		if not allow_upstream and get_cell_type(c) == CellType.UPSTREAM:
			return false
		if not allow_exit_downstream and c.y >= defense_line_row:
			return false
		if not is_cell_navigable_for_boat(c, allow_exit_downstream, allow_harbor):
			return false
	return true


func _get_other_boats_in_cells(cells: Array[Vector2i], ignore_boat: Node3D) -> Array[Node3D]:
	var found: Array[Node3D] = []
	for c in cells:
		var occ := get_boat_at_cell(c)
		if occ != null and occ != ignore_boat and not (occ in found):
			found.append(occ)
	return found


# ─── 象棋“城堡式”轴向滑行查询、整段路径互斥锁 & 双枢轴/中心旋转合法性检测 ───

func get_axis_reachable_bows(boat: Node3D, allow_upstream: bool = false) -> Array[Vector2i]:
	## 沿船只当前朝向的前/后轴线逐格扫描。
	## - 小船：遇岸壁/石墩/他船立即终止；
	## - 大船（2×4）：有效桨 =0 不可移动；=1 紧靠小船阻挡，否则可撞毁首艘小船后停下；≥2 紧靠小船不阻挡起步且撞毁一切路径小船不停；港湾内小船免疫撞击视为地形；大船间紧挨互阻，远距撞击双方扣 2 耐久并停下。
	var results: Array[Vector2i] = []
	if not is_instance_valid(boat):
		return results
	if bool(boat.get("is_sinking")):
		return results
	var cur_bow: Vector2i = boat.call("get_bow_cell")
	var f: Vector2i = boat.call("get_facing")
	var boat_len: int = int(boat.get("boat_length"))
	var boat_w: int = maxi(int(boat.get("boat_width")), 1)
	var is_big: bool = bool(boat.get("is_big_ship"))
	var allow_harbor: bool = not is_big

	if is_big:
		var eff_oars: int = int(boat.call("get_effective_oars"))
		if eff_oars <= 0:
			return results
		for sign_step in [1, -1]:
			var step := 1
			var hit_small_once := false
			while step <= maxi(grid_cols, grid_rows) + 6:
				var test_bow: Vector2i = cur_bow + f * (step * int(sign_step))
				var test_cells := BoatEntity.compute_cells_from_pose(test_bow, f, boat_len, boat_w)
				if not _are_cells_terrain_navigable(test_cells, false, allow_upstream, allow_harbor):
					break
				var others := _get_other_boats_in_cells(test_cells, boat)
				var blocked_terrain := false
				var hit_big := false
				var hit_small := false
				for ob in others:
					if is_boat_in_safe_harbor(ob):
						blocked_terrain = true
						break
					if bool(ob.get("is_big_ship")):
						hit_big = true
					else:
						hit_small = true
				if blocked_terrain:
					break
				if hit_big:
					# 紧挨大船（step == 1）直接阻挡；有距离则允许驶向撞击点并停下
					if step > 1:
						results.append(test_bow)
					break
				if hit_small:
					# 2026-12-02 简化规则：大船撞毁第一艘撞到的小船（不分阵营）并立即停下
					results.append(test_bow)
					hit_small_once = true
					break
				else:
					results.append(test_bow)
				if hit_small_once:
					break
				step += 1
		return results

	for sign_step in [1, -1]:
		var step := 1
		while step <= maxi(grid_cols, grid_rows) + 6:
			var test_bow: Vector2i = cur_bow + f * (step * int(sign_step))
			var test_cells := BoatEntity.compute_cells_from_pose(test_bow, f, boat_len, boat_w)
			if not are_cells_free_for_boat(test_cells, boat, false, allow_upstream, allow_harbor):
				break
			results.append(test_bow)
			step += 1
	return results


func preview_big_ship_sail_ram(boat: Node3D, target_bow: Vector2i, allow_upstream: bool = false) -> Dictionary:
	## 预览大船驶向 target_bow 路径上会被撞毁的所有船只（用于 P2 标红预警与实际撞击计划）
	var out := {"ok": false, "will_ram_small": [], "ram_big_ship": null, "stop_bow": target_bow}
	if not is_instance_valid(boat) or not bool(boat.get("is_big_ship")):
		return out
	var eff_oars: int = int(boat.call("get_effective_oars"))
	if eff_oars <= 0:
		return out
	var cur_bow: Vector2i = boat.call("get_bow_cell")
	var f: Vector2i = boat.call("get_facing")
	var boat_len: int = int(boat.get("boat_length"))
	var boat_w: int = maxi(int(boat.get("boat_width")), 1)
	var diff := target_bow - cur_bow
	var step_dir := Vector2i.ZERO
	var dist := 0
	if f.x != 0 and diff.y == 0:
		step_dir = Vector2i(1 if diff.x > 0 else -1, 0)
		dist = absi(diff.x)
	elif f.y != 0 and diff.x == 0:
		step_dir = Vector2i(0, 1 if diff.y > 0 else -1)
		dist = absi(diff.y)
	else:
		return out

	var ram_small: Array[Node3D] = []
	var ram_big: Node3D = null
	var stop_bow := cur_bow
	for s in range(1, dist + 1):
		var step_bow := cur_bow + step_dir * s
		var step_cells := BoatEntity.compute_cells_from_pose(step_bow, f, boat_len, boat_w)
		if not _are_cells_terrain_navigable(step_cells, false, allow_upstream, false):
			return out
		var others := _get_other_boats_in_cells(step_cells, boat)
		for ob in others:
			if is_boat_in_safe_harbor(ob):
				return out
			if bool(ob.get("is_big_ship")):
				if s == 1:
					return out
				ram_big = ob
				break
			else:
				if not (ob in ram_small):
					ram_small.append(ob)
		if ram_big != null:
			# 大船撞大船停在紧贴对方的前一格
			stop_bow = cur_bow + step_dir * (s - 1)
			break
		stop_bow = step_bow
		if not ram_small.is_empty():
			# 2026-12-02 简化规则：大船撞毁第一艘小船即停
			break

	out["ok"] = true
	out["will_ram_small"] = ram_small
	out["ram_big_ship"] = ram_big
	out["stop_bow"] = stop_bow
	return out


func get_small_boat_rammable_big_ships(small_boat: Node3D) -> Array[Dictionary]:
	## 查询小船沿当前前后轴线可直接冲撞的大船列表（含紧贴距离 0，允许撞击敌方/中立/己方大船）
	var results: Array[Dictionary] = []
	if not is_instance_valid(small_boat) or bool(small_boat.get("is_big_ship")) or bool(small_boat.get("is_sinking")):
		return results
	var cur_bow: Vector2i = small_boat.call("get_bow_cell")
	var f: Vector2i = small_boat.call("get_facing")
	var boat_len: int = int(small_boat.get("boat_length"))

	for sign_step in [1, -1]:
		var step := 1
		var last_free_bow := cur_bow
		while step <= maxi(grid_cols, grid_rows) + 4:
			var test_bow: Vector2i = cur_bow + f * (step * int(sign_step))
			var test_cells := BoatEntity.compute_cells_from_pose(test_bow, f, boat_len, 1)
			if not _are_cells_terrain_navigable(test_cells, false, false, true):
				break
			var others := _get_other_boats_in_cells(test_cells, small_boat)
			if not others.is_empty():
				for ob in others:
					if bool(ob.get("is_big_ship")) and not bool(ob.get("is_sinking")):
						var move_dir := f * int(sign_step)
						var big_f: Vector2i = ob.call("get_facing")
						# 判定撞击点是否在大船侧面：小船前进轴向与大船朝向垂直即为侧面！
						var is_side := (move_dir.x * big_f.x + move_dir.y * big_f.y) == 0
						var hit_side := 0
						if is_side:
							var big_right := BoatEntity.rotate_vec_cw(big_f)
							var dot_r := move_dir.x * big_right.x + move_dir.y * big_right.y
							# 从左侧向右撞（move_dir == +big_right）命中左侧(-1)；从右侧向左撞命中右侧(+1)
							hit_side = -1 if dot_r > 0 else 1
						results.append({
							"big_ship": ob,
							"stop_bow": last_free_bow,
							"ram_bow": test_bow,
							"hit_side": hit_side,
							"dist": step - 1,
						})
				break
			last_free_bow = test_bow
			step += 1
	return results


func get_axis_reachable_anchors(boat: Node3D) -> Array[Vector2i]:
	## 兼容旧接口名：等价返回可达船头格列表
	return get_axis_reachable_bows(boat, false)


func request_boat_sail(
	boat: Node3D,
	target_bow: Vector2i,
	allow_upstream: bool = false,
	allow_exit_downstream: bool = false
) -> Dictionary:
	## 原子校验整段轴向滑行路径（起点到终点每一格均无阻挡、无他船），通过后立即锁定整段扫掠格。
	if not is_instance_valid(boat) or not (boat in _boats):
		return {"ok": false}
	if bool(boat.get("is_sinking")):
		return {"ok": false}
	var cur_bow: Vector2i = boat.call("get_bow_cell")
	var f: Vector2i = boat.call("get_facing")
	var boat_len: int = int(boat.get("boat_length"))
	var boat_w: int = maxi(int(boat.get("boat_width")), 1)
	var is_big: bool = bool(boat.get("is_big_ship"))
	var diff := target_bow - cur_bow
	if diff == Vector2i.ZERO:
		return {"ok": false}

	# 必须严格沿当前轴线滑行
	var step_dir := Vector2i.ZERO
	var dist := 0
	if f.x != 0 and diff.y == 0:
		step_dir = Vector2i(1 if diff.x > 0 else -1, 0)
		dist = absi(diff.x)
	elif f.y != 0 and diff.x == 0:
		step_dir = Vector2i(0, 1 if diff.y > 0 else -1)
		dist = absi(diff.y)
	else:
		return {"ok": false}

	if is_big:
		var eff_oars: int = int(boat.call("get_effective_oars"))
		if eff_oars <= 0:
			return {"ok": false}
		var path_bows: Array[Vector2i] = [cur_bow]
		var swept_cells: Array[Vector2i] = []
		var ram_steps: Dictionary = {} # step_idx -> Array[Node3D]
		var ram_big_ship: Node3D = null
		var final_bow := cur_bow
		for c0 in BoatEntity.compute_cells_from_pose(cur_bow, f, boat_len, boat_w):
			swept_cells.append(c0)
		for s in range(1, dist + 1):
			var step_bow := cur_bow + step_dir * s
			var step_cells := BoatEntity.compute_cells_from_pose(step_bow, f, boat_len, boat_w)
			if not _are_cells_terrain_navigable(step_cells, allow_exit_downstream, allow_upstream, false):
				return {"ok": false}
			var others := _get_other_boats_in_cells(step_cells, boat)
			var step_smalls: Array[Node3D] = []
			for ob in others:
				if is_boat_in_safe_harbor(ob):
					return {"ok": false}
				if bool(ob.get("is_big_ship")):
					if s == 1:
						return {"ok": false}
					ram_big_ship = ob
					break
				else:
					step_smalls.append(ob)
			if ram_big_ship != null:
				# 停在紧贴对方大船的前一格，抵达时触发互撞各扣 2 耐久
				break
			path_bows.append(step_bow)
			final_bow = step_bow
			if not step_smalls.is_empty():
				ram_steps[path_bows.size() - 1] = step_smalls
			for sc in step_cells:
				if not (sc in swept_cells):
					swept_cells.append(sc)
			if not step_smalls.is_empty():
				# 2026-12-02 简化规则：大船撞毁第一艘小船即停
				break
		if path_bows.size() <= 1 and ram_big_ship == null:
			return {"ok": false}
		if not _set_boat_locked_cells_internal(boat, swept_cells, true):
			return {"ok": false}
		grid_changed.emit()
		return {
			"ok": true,
			"path_bows": path_bows,
			"swept_cells": swept_cells,
			"final_bow": final_bow,
			"ram_steps": ram_steps,
			"ram_big_ship": ram_big_ship,
		}

	var path_bows: Array[Vector2i] = [cur_bow]
	var swept_cells: Array[Vector2i] = []
	for c0 in BoatEntity.compute_cells_from_pose(cur_bow, f, boat_len, boat_w):
		swept_cells.append(c0)

	for s in range(1, dist + 1):
		var step_bow := cur_bow + step_dir * s
		var step_cells := BoatEntity.compute_cells_from_pose(step_bow, f, boat_len, boat_w)
		if not are_cells_free_for_boat(step_cells, boat, allow_exit_downstream, allow_upstream, true):
			return {"ok": false}
		path_bows.append(step_bow)
		for sc in step_cells:
			if not (sc in swept_cells):
				swept_cells.append(sc)

	if not _set_boat_locked_cells_internal(boat, swept_cells, false):
		return {"ok": false}
	grid_changed.emit()
	return {
		"ok": true,
		"path_bows": path_bows,
		"swept_cells": swept_cells,
		"final_bow": target_bow,
	}


func can_rotate_boat_pose(boat: Node3D, pivot_mode: int, ccw_steps: int, allow_upstream: bool = false) -> Dictionary:
	## 校验绕指定枢轴旋转 ccw_steps * 90° 的目标格是否全部可航行且无他船冲突
	if not is_instance_valid(boat) or bool(boat.get("is_sinking")):
		return {"ok": false}
	var is_big: bool = bool(boat.get("is_big_ship"))
	if is_big and int(boat.call("get_effective_oars")) <= 0:
		return {"ok": false}
	var cur_bow: Vector2i = boat.call("get_bow_cell")
	var f: Vector2i = boat.call("get_facing")
	var boat_len: int = int(boat.get("boat_length"))
	var boat_w: int = maxi(int(boat.get("boat_width")), 1)
	var preview := BoatEntity.compute_rotated_pose(cur_bow, f, boat_len, pivot_mode, ccw_steps, boat_w)
	var new_cells: Array[Vector2i] = preview["cells"]
	# 旋转时任何紧靠小船或大船均阻挡旋转（大船不允许停入港湾）
	var ok := are_cells_free_for_boat(new_cells, boat, false, allow_upstream, not is_big)
	return {
		"ok": ok,
		"preview": preview,
	}


func request_boat_rotate(boat: Node3D, pivot_mode: int, ccw_steps: int, allow_upstream: bool = false) -> Dictionary:
	if not is_instance_valid(boat) or not (boat in _boats):
		return {"ok": false}
	var check := can_rotate_boat_pose(boat, pivot_mode, ccw_steps, allow_upstream)
	if not bool(check.get("ok", false)):
		return check
	var preview: Dictionary = check["preview"]
	var locked: Array[Vector2i] = []
	for oc in boat.call("get_occupied_cells"):
		locked.append(oc as Vector2i)
	for nc in preview["cells"]:
		if not (nc in locked):
			locked.append(nc as Vector2i)
	if not _set_boat_locked_cells_internal(boat, locked):
		return {"ok": false}
	grid_changed.emit()
	return check


func can_rotate_boat(boat: Node3D, pivot_mode: int = BoatEntity.PivotMode.BOW, ccw_steps: int = 1) -> bool:
	## 兼容旧布尔接口
	return bool(can_rotate_boat_pose(boat, pivot_mode, ccw_steps, false).get("ok", false))


func is_boat_in_safe_harbor(_boat: Node3D) -> bool:
	# 彻底移除港湾安全区保护与免疫水流功能
	return false


# ─── 单向水流定时推格（所有非沉没船只一律平等顺流下推） ───

func execute_river_current_push() -> Array[Node3D]:
	return trigger_river_current()


func trigger_river_current() -> Array[Node3D]:
	## 自下而上遍历所有静止且非沉没船只，一律平等尝试顺流（row + 1）下推 1 格。
	var moved_boats: Array[Node3D] = []
	var candidates: Array[Node3D] = get_all_boats()

	candidates.sort_custom(func(a: Node3D, b: Node3D) -> bool:
		var a_max_r := _get_boat_max_row(a)
		var b_max_r := _get_boat_max_row(b)
		if a_max_r != b_max_r:
			return a_max_r > b_max_r
		return int(a.get_instance_id()) < int(b.get_instance_id())
	)

	var push_dur := balance.river_current_push_duration if balance else 0.42
	var exited: Array[Node3D] = []

	for boat in candidates:
		if not is_instance_valid(boat):
			continue
		if bool(boat.call("is_busy")) or bool(boat.get("is_sinking")):
			continue
		var cur_bow: Vector2i = boat.call("get_bow_cell")
		var f: Vector2i = boat.call("get_facing")
		var boat_len: int = int(boat.get("boat_length"))
		var boat_w: int = maxi(int(boat.get("boat_width")), 1)
		var is_big: bool = bool(boat.get("is_big_ship"))
		var next_bow := cur_bow + Vector2i(0, 1)
		var next_cells := BoatEntity.compute_cells_from_pose(next_bow, f, boat_len, boat_w)

		var cur_cells: Array[Vector2i] = boat.call("get_occupied_cells")
		var cur_all_past := true
		for oc in cur_cells:
			if oc.y < defense_line_row:
				cur_all_past = false
				break

		if cur_all_past:
			exited.append(boat)
			continue

		if are_cells_free_for_boat(next_cells, boat, true, true, not is_big):
			var lock_union: Array[Vector2i] = []
			for oc in cur_cells:
				lock_union.append(oc as Vector2i)
			for nc in next_cells:
				if not (nc in lock_union):
					lock_union.append(nc)
			if _set_boat_locked_cells_internal(boat, lock_union):
				boat.call("push_by_current_to", next_bow, push_dur)
				moved_boats.append(boat)

	if not moved_boats.is_empty():
		grid_changed.emit()

	for eb in exited:
		if is_instance_valid(eb):
			unregister_boat(eb)
			boat_exited_downstream.emit(eb)

	return moved_boats


func _get_boat_max_row(boat: Node3D) -> int:
	var cells: Array[Vector2i] = boat.call("get_occupied_cells")
	var mr := -999
	for c in cells:
		mr = maxi(mr, c.y)
	return mr


# ─── 实时动态 A* 网格寻路（供船手自动寻路） ───

func is_cell_walkable_for_crew(cell: Vector2i) -> bool:
	if is_cell_walkable_land(cell):
		return true
	var boat := get_boat_at_cell(cell)
	if boat != null and not bool(boat.get("is_sinking")):
		# 航行/旋转中的船只会在 _boat_occupancy 中锁住前方未来路径空水格，严禁把未抵达的空水格误判为当前可走！
		if int(boat.get("_motion_state")) != BoatEntity.MotionState.IDLE:
			var b_ent := boat as BoatEntity
			if b_ent != null:
				return b_ent.fast_walkable_depth_world(grid_to_world(cell, b_ent.get_current_deck_y()), 0.35, false) <= 0.35
		return true
	return false


func get_walkable_surface_y(cell: Vector2i) -> float:
	var ctype := get_cell_type(cell)
	if ctype == CellType.BANK_PLATFORM:
		var cid := str(_cell_to_harbor.get(cell, ""))
		if _corridor_camp_ids.has(cid):
			return corridor_y
		return bank_y
	if ctype == CellType.CENTRAL_PIER:
		return pier_top_y
	var b := get_boat_at_cell(cell)
	if b != null:
		if b.has_method("get_current_deck_y"):
			return float(b.call("get_current_deck_y"))
		return deck_y
	return water_y


func find_adjacent_non_enemy_boat(from_boat: Node3D) -> Node3D:
	## 查找与 from_boat 逻辑格四向紧邻的非敌方（ALLY / NEUTRAL / TANGHE_TEMP）、未沉没船只（供沉没船手自动转移）
	if not is_instance_valid(from_boat):
		return null
	var cells: Array[Vector2i] = from_boat.call("get_occupied_cells")
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var best: Node3D = null
	for c in cells:
		for d in dirs:
			var occ := get_boat_at_cell(c + d)
			if occ == null or occ == from_boat or bool(occ.get("is_sinking")):
				continue
			var st := int(occ.get("owner_state"))
			if st == BoatEntity.OwnerState.ENEMY or st == BoatEntity.OwnerState.CAPTIVE_COUNTDOWN:
				continue
			if st == BoatEntity.OwnerState.ALLY:
				return occ
			if best == null:
				best = occ
	return best


func find_sinking_evacuation_path(from_world: Vector3, sinking_boat: Node) -> Dictionary:
	## 沉船撤离专用寻路（不改动 is_cell_walkable_for_crew 语义）：
	## 允许跨越 sinking_boat 自身所占格（即便 is_sinking == true），并在四邻接边界寻找最近可达的
	## 非沉没邻船（优先 NEUTRAL/ENEMY 小船，其次其他非沉没小船/大船）或东西青石长廊 BANK_PLATFORM，
	## 并用 query_walkable_surface() 强校验落脚点，绝不向空水起跳。
	var empty_wps: Array[Vector3] = []
	var empty_res := {
		"found": false,
		"target_boat": null,
		"exit_world": Vector3.ZERO,
		"landing_world": Vector3.ZERO,
		"waypoints": empty_wps,
	}
	if not is_instance_valid(sinking_boat) or not sinking_boat.has_method("get_occupied_cells"):
		return empty_res
	if bool(sinking_boat.get("is_sinking_past_walkable")):
		return empty_res

	var sinking_cells: Array[Vector2i] = sinking_boat.call("get_occupied_cells")
	if sinking_cells.is_empty():
		return empty_res
	var sinking_set: Dictionary = {}
	for sc in sinking_cells:
		sinking_set[sc] = true

	var sinking_deck_y := float(sinking_boat.call("get_current_deck_y")) if sinking_boat.has_method("get_current_deck_y") else deck_y
	var start_cell := world_to_grid(from_world)
	if not sinking_set.has(start_cell):
		var best_d2 := INF
		for sc in sinking_cells:
			var d2 := grid_to_world(sc, sinking_deck_y).distance_squared_to(from_world)
			if d2 < best_d2:
				best_d2 = d2
				start_cell = sc

	var queue: Array[Vector2i] = [start_cell]
	var head := 0
	var came_from: Dictionary = {}
	var dist_map: Dictionary = {start_cell: 0}
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

	var best_tier := 999
	var best_steps := 999999
	var best_d2 := INF
	var best_exit_cell := start_cell
	var best_exit_world := Vector3.ZERO
	var best_landing_world := Vector3.ZERO
	var best_target_boat: BoatEntity = null
	var found_any := false

	while head < queue.size():
		var cur := queue[head]
		head += 1
		var cur_steps := int(dist_map.get(cur, 0))

		for d in dirs:
			var nb := cur + d
			if sinking_set.has(nb):
				if not dist_map.has(nb):
					dist_map[nb] = cur_steps + 1
					came_from[nb] = cur
					queue.append(nb)
				continue

			var cand_tier := 999
			var cand_boat: BoatEntity = null
			var cand_landing := Vector3.ZERO

			var nb_node := get_boat_at_cell(nb)
			if nb_node != null and nb_node != sinking_boat:
				if bool(nb_node.get("is_sinking")) or bool(nb_node.get("is_sinking_past_walkable")):
					continue
				if int(nb_node.get("_motion_state")) != BoatEntity.MotionState.IDLE:
					continue
				cand_boat = nb_node as BoatEntity
				if cand_boat == null:
					continue
				var target_y := cand_boat.get_current_deck_y()
				cand_landing = grid_to_world(nb, target_y)
				if not cand_boat.is_world_pos_deep_inside_hull(cand_landing, 0.22):
					var center_w := Vector3(cand_boat.global_position.x, target_y, cand_boat.global_position.z)
					for frac in [0.35, 0.65, 0.90]:
						var try_p := cand_landing.lerp(center_w, frac)
						try_p.y = target_y
						if cand_boat.is_world_pos_deep_inside_hull(try_p, 0.22):
							cand_landing = try_p
							break
				var q_boat := query_walkable_surface(cand_landing, 0.05, cand_boat)
				if not bool(q_boat.get("supported", false)) or q_boat.get("boat", null) != cand_boat:
					continue
				cand_landing.y = float(q_boat.get("surface_y", target_y))

				if not cand_boat.is_big_ship:
					if cand_boat.owner_state == BoatEntity.OwnerState.NEUTRAL:
						cand_tier = 0 if not cand_boat.has_active_enemy_driver() else 1
					elif cand_boat.owner_state == BoatEntity.OwnerState.ENEMY:
						cand_tier = 2
					else:
						cand_tier = 3
				else:
					cand_tier = 4
			elif get_cell_type(nb) == CellType.BANK_PLATFORM:
				var cid := get_harbor_at_cell(nb)
				var surf_y := corridor_y if _corridor_camp_ids.has(cid) else bank_y
				cand_landing = _get_static_surface_interior_point(grid_to_world(nb, surf_y), 0.45)
				var q_bank := query_walkable_surface(cand_landing, 0.05, null)
				if not bool(q_bank.get("supported", false)) or q_bank.get("boat", null) != null:
					continue
				cand_landing.y = float(q_bank.get("surface_y", surf_y))
				cand_tier = 5
			else:
				continue

			var cur_w := grid_to_world(cur, sinking_deck_y)
			var dir_v := Vector3(float(d.x), 0.0, float(d.y))
			var cand_exit := cur_w + dir_v * 0.55
			cand_exit.y = sinking_deck_y
			if sinking_boat is BoatEntity:
				var sb_ent := sinking_boat as BoatEntity
				if not sb_ent.is_world_pos_deep_inside_hull(cand_exit, 0.20):
					if sb_ent.is_world_pos_deep_inside_hull(cur_w, 0.20):
						cand_exit = cur_w
					else:
						var sb_c := Vector3(sb_ent.global_position.x, sinking_deck_y, sb_ent.global_position.z)
						cand_exit = cur_w.lerp(sb_c, 0.35)
						cand_exit.y = sinking_deck_y

			if Vector2(cand_exit.x - cand_landing.x, cand_exit.z - cand_landing.z).length() > 3.8:
				continue

			var cand_d2 := from_world.distance_squared_to(cand_exit)
			var is_better := false
			if not found_any:
				is_better = true
			elif cand_tier < best_tier:
				is_better = true
			elif cand_tier == best_tier and cur_steps < best_steps:
				is_better = true
			elif cand_tier == best_tier and cur_steps == best_steps and cand_d2 < best_d2:
				is_better = true

			if is_better:
				found_any = true
				best_tier = cand_tier
				best_steps = cur_steps
				best_d2 = cand_d2
				best_exit_cell = cur
				best_exit_world = cand_exit
				best_landing_world = cand_landing
				best_target_boat = cand_boat

	if not found_any:
		return empty_res

	var cell_path := _reconstruct_path(came_from, best_exit_cell)
	var waypoints: Array[Vector3] = []
	var sb_node := sinking_boat as BoatEntity
	for i in range(cell_path.size()):
		if i == 0 and cell_path.size() > 1:
			continue
		var cp := grid_to_world(cell_path[i], sinking_deck_y)
		if sb_node != null and not sb_node.is_world_pos_deep_inside_hull(cp, 0.20):
			var sb_c2 := Vector3(sb_node.global_position.x, sinking_deck_y, sb_node.global_position.z)
			cp = cp.lerp(sb_c2, 0.35)
			cp.y = sinking_deck_y
		waypoints.append(cp)
	if waypoints.is_empty() or waypoints[waypoints.size() - 1].distance_squared_to(best_exit_world) > 0.04:
		waypoints.append(best_exit_world)

	return {
		"found": true,
		"target_boat": best_target_boat,
		"exit_world": best_exit_world,
		"landing_world": best_landing_world,
		"waypoints": waypoints,
	}


func find_crew_path(from_cell: Vector2i, to_cell: Vector2i) -> Array[Vector2i]:
	## 4 邻接 A* 网格寻路：仅经由小本营岸台、江心石墩与当前船只甲板。
	## 若目标格本身不可行走或无通路，返回空数组（调用方立即原地停止并显示断路提示）。
	if from_cell == to_cell:
		if is_cell_walkable_for_crew(to_cell):
			var single: Array[Vector2i] = [from_cell]
			return single
		var empty_arr: Array[Vector2i] = []
		return empty_arr
	if not is_cell_walkable_for_crew(to_cell):
		return []

	var open_set: Array[Vector2i] = [from_cell]
	var came_from: Dictionary = {}
	var g_score: Dictionary = {from_cell: 0}
	var f_score: Dictionary = {from_cell: _manhattan(from_cell, to_cell)}
	var closed: Dictionary = {}

	var dirs: Array[Vector2i] = [
		Vector2i(1, 0), Vector2i(-1, 0),
		Vector2i(0, 1), Vector2i(0, -1),
	]

	while not open_set.is_empty():
		var best_idx := 0
		var best_f := int(f_score.get(open_set[0], 999999))
		for i in range(1, open_set.size()):
			var fi := int(f_score.get(open_set[i], 999999))
			if fi < best_f:
				best_f = fi
				best_idx = i

		var current: Vector2i = open_set[best_idx]
		if current == to_cell:
			return _reconstruct_path(came_from, current)

		open_set.remove_at(best_idx)
		closed[current] = true

		for d in dirs:
			var nxt := current + d
			if closed.has(nxt):
				continue
			if not is_cell_walkable_for_crew(nxt):
				continue
			var tentative_g := int(g_score.get(current, 999999)) + 1
			if tentative_g < int(g_score.get(nxt, 999999)):
				came_from[nxt] = current
				g_score[nxt] = tentative_g
				f_score[nxt] = tentative_g + _manhattan(nxt, to_cell)
				if not (nxt in open_set):
					open_set.append(nxt)

	return []


func find_crew_path_to_any(from_cell: Vector2i, goal_cells: Array[Vector2i]) -> Array[Vector2i]:
	## 寻路至多个候选目标格（例如目标船只所占的 2 格）中的最短可达路径。
	var best_path: Array[Vector2i] = []
	for gc in goal_cells:
		var p := find_crew_path(from_cell, gc)
		if not p.is_empty():
			if best_path.is_empty() or p.size() < best_path.size():
				best_path = p
	return best_path


func find_best_reachable_crew_path(from_cell: Vector2i, goal_cells: Array[Vector2i]) -> Dictionary:
	## 健壮船手寻路：
	## 1. 若存在直达任一 goal_cell 的通路，返回最短路径与 reached=true；
	## 2. 若断路不可直达，BFS 遍历当前连通片内所有可行走格，返回离目标最近的最远可达格路径与 reached=false。
	if goal_cells.is_empty():
		return {"path": [], "reached": false}
	var direct := find_crew_path_to_any(from_cell, goal_cells)
	if not direct.is_empty():
		return {"path": direct, "reached": true}
	if not is_cell_walkable_for_crew(from_cell):
		return {"path": [], "reached": false}

	var queue: Array[Vector2i] = [from_cell]
	var head := 0
	var came_from: Dictionary = {}
	var visited: Dictionary = {from_cell: true}
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

	var best_cell := from_cell
	var best_dist := INF
	for gc in goal_cells:
		var d0 := Vector2(float(from_cell.x - gc.x), float(from_cell.y - gc.y)).length()
		if d0 < best_dist:
			best_dist = d0

	while head < queue.size() and visited.size() < 512:
		var cur := queue[head]
		head += 1
		for gc in goal_cells:
			var d := Vector2(float(cur.x - gc.x), float(cur.y - gc.y)).length()
			if d < best_dist - 0.001:
				best_dist = d
				best_cell = cur
		for dir in dirs:
			var nxt := cur + dir
			if visited.has(nxt):
				continue
			if not is_cell_walkable_for_crew(nxt):
				continue
			visited[nxt] = true
			came_from[nxt] = cur
			queue.append(nxt)

	if best_cell == from_cell:
		return {"path": [from_cell], "reached": false}
	return {"path": _reconstruct_path(came_from, best_cell), "reached": false}


func find_walkable_path_between_world(from_world: Vector3, to_world: Vector3) -> Array[Vector2i]:
	## 判断两个世界坐标之间是否存在经由船只甲板/左右青石长廊/石墩的连续步行通路（用于敌方武士判断能否直追玩家 1）
	var from_cell := world_to_grid(from_world)
	if not is_cell_walkable_for_crew(from_cell):
		var fq := query_walkable_surface(from_world, 0.12)
		if bool(fq.get("supported", false)):
			var fb := fq.get("boat", null) as Node3D
			if fb != null:
				var fcells: Array[Vector2i] = fb.call("get_occupied_cells")
				if not fcells.is_empty():
					from_cell = fcells[0]
			elif fq.has("cell"):
				from_cell = fq["cell"] as Vector2i

	var to_cell := world_to_grid(to_world)
	var goal_cells: Array[Vector2i] = []
	if is_cell_walkable_for_crew(to_cell):
		goal_cells.append(to_cell)
	var tq := query_walkable_surface(to_world, 0.12)
	if bool(tq.get("supported", false)):
		var tb := tq.get("boat", null) as Node3D
		if tb != null:
			for tc in tb.call("get_occupied_cells"):
				if not (tc in goal_cells):
					goal_cells.append(tc as Vector2i)
		elif tq.has("cell"):
			var t_cell := tq["cell"] as Vector2i
			if is_cell_walkable_for_crew(t_cell) and not (t_cell in goal_cells):
				goal_cells.append(t_cell)

	if not is_cell_walkable_for_crew(from_cell) or goal_cells.is_empty():
		return []
	return find_crew_path_to_any(from_cell, goal_cells)


func _is_cell_valid_elite_jump_land(cell: Vector2i) -> bool:
	if not is_cell_walkable_for_crew(cell):
		return false
	var b := get_boat_at_cell(cell)
	# 大船必须走梯子上船，禁止直接跳过 1 格空水跳上大船甲板
	if b != null and bool(b.get("is_big_ship")):
		return false
	return true


func find_elite_path(from_cell: Vector2i, to_cell: Vector2i) -> Array[Dictionary]:
	## 精英敌人 A* 寻路：将「跨 1 格空水（非大船）」视为可抵达边（cost = 2.5，平走 = 1.0），
	## 返回 [{"cell": Vector2i, "is_jump": bool}, ...]，使“是否可抵达”判断与实际跳跃寻路完全一致！
	if from_cell == to_cell:
		if is_cell_walkable_for_crew(to_cell):
			return [{"cell": from_cell, "is_jump": false}]
		return []
	if not is_cell_walkable_for_crew(to_cell):
		return []

	var open_set: Array[Vector2i] = [from_cell]
	var came_from: Dictionary = {}
	var came_by_jump: Dictionary = {}
	var g_score: Dictionary = {from_cell: 0.0}
	var f_score: Dictionary = {from_cell: float(_manhattan(from_cell, to_cell))}
	var closed: Dictionary = {}
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

	while not open_set.is_empty():
		var best_idx := 0
		var best_f := float(f_score.get(open_set[0], 999999.0))
		for i in range(1, open_set.size()):
			var fi := float(f_score.get(open_set[i], 999999.0))
			if fi < best_f:
				best_f = fi
				best_idx = i

		var current: Vector2i = open_set[best_idx]
		if current == to_cell:
			var rev: Array[Dictionary] = []
			var cur := current
			while came_from.has(cur):
				rev.append({"cell": cur, "is_jump": bool(came_by_jump.get(cur, false))})
				cur = came_from[cur] as Vector2i
			rev.append({"cell": from_cell, "is_jump": false})
			rev.reverse()
			return rev

		open_set.remove_at(best_idx)
		closed[current] = true
		var cur_g := float(g_score.get(current, 999999.0))

		for d in dirs:
			var nxt := current + d
			if not closed.has(nxt) and is_cell_walkable_for_crew(nxt):
				var tg := cur_g + 1.0
				if tg < float(g_score.get(nxt, 999999.0)):
					came_from[nxt] = current
					came_by_jump[nxt] = false
					g_score[nxt] = tg
					f_score[nxt] = tg + float(_manhattan(nxt, to_cell))
					if not (nxt in open_set):
						open_set.append(nxt)
			elif not is_cell_walkable_for_crew(nxt) and get_cell_type(nxt) != CellType.WALL:
				# 前方为 1 格空水：检查跨过这 1 格后的落点是否可行走（含长廊与非大船）
				var jump_land := current + d * 2
				if not closed.has(jump_land) and _is_cell_valid_elite_jump_land(jump_land):
					var jg := cur_g + 2.5
					if jg < float(g_score.get(jump_land, 999999.0)):
						came_from[jump_land] = current
						came_by_jump[jump_land] = true
						g_score[jump_land] = jg
						f_score[jump_land] = jg + float(_manhattan(jump_land, to_cell))
						if not (jump_land in open_set):
							open_set.append(jump_land)
	return []


func find_elite_path_between_world(from_world: Vector3, to_world: Vector3) -> Array[Dictionary]:
	var from_cell := world_to_grid(from_world)
	if not is_cell_walkable_for_crew(from_cell):
		var fq := query_walkable_surface(from_world, 0.12)
		if bool(fq.get("supported", false)):
			var fb := fq.get("boat", null) as Node3D
			if fb != null:
				var fcells: Array[Vector2i] = fb.call("get_occupied_cells")
				if not fcells.is_empty():
					from_cell = fcells[0]
			elif fq.has("cell"):
				from_cell = fq["cell"] as Vector2i
	var to_cell := world_to_grid(to_world)
	var goal_cells: Array[Vector2i] = []
	if is_cell_walkable_for_crew(to_cell):
		goal_cells.append(to_cell)
	var tq := query_walkable_surface(to_world, 0.12)
	if bool(tq.get("supported", false)):
		var tb := tq.get("boat", null) as Node3D
		if tb != null:
			for tc in tb.call("get_occupied_cells"):
				if not (tc in goal_cells):
					goal_cells.append(tc as Vector2i)
		elif tq.has("cell"):
			var t_cell := tq["cell"] as Vector2i
			if is_cell_walkable_for_crew(t_cell) and not (t_cell in goal_cells):
				goal_cells.append(t_cell)
	if not is_cell_walkable_for_crew(from_cell) or goal_cells.is_empty():
		return []
	var best: Array[Dictionary] = []
	for gc in goal_cells:
		var p := find_elite_path(from_cell, gc)
		if not p.is_empty() and (best.is_empty() or p.size() < best.size()):
			best = p
	return best


func _manhattan(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)


func _reconstruct_path(came_from: Dictionary, current: Vector2i) -> Array[Vector2i]:
	var path: Array[Vector2i] = [current]
	var cur := current
	while came_from.has(cur):
		cur = came_from[cur] as Vector2i
		path.append(cur)
	path.reverse()
	return path


func get_nearest_safe_bank_world(from_world: Vector3) -> Vector3:
	var best_pos := Vector3(grid_origin.x - cell_size * 0.6, corridor_y, 0.0)
	var best_d2 := INF
	for hid in get_all_harbor_ids():
		var p := get_harbor_dispatch_world(hid)
		var d2 := p.distance_squared_to(from_world)
		if d2 < best_d2:
			best_d2 = d2
			best_pos = p
	return best_pos


# ─── 联合可走地面支撑查询服务（供第 2 类随动跨船 & 第 3 类边缘防掉落共用） ───

func refresh_all_boat_bridges() -> void:
	for bn in get_all_boats():
		if is_instance_valid(bn) and bn.has_method("refresh_neighbor_bridges"):
			bn.call("refresh_neighbor_bridges")


func find_boat_supporting_world_pos(world_pos: Vector3, margin: float = 0.04, prefer_boat: Node3D = null) -> Node3D:
	## 使用船体高速粗筛 + 预计算凸多边形半空间（+ 小船邻接动态桥接带）查找承托 world_pos 的船只：
	## 优先检测 prefer_boat，若在其内部较深处直接短路返回，大幅降低热路径开销。
	var best_boat: Node3D = null
	var best_score := INF

	if prefer_boat != null and is_instance_valid(prefer_boat):
		var pb := prefer_boat as BoatEntity
		if pb != null:
			var p_sdf := pb.fast_walkable_depth_world(world_pos, margin, true)
			if p_sdf <= -0.18:
				return pb
			if p_sdf <= margin:
				best_boat = pb
				best_score = p_sdf - 0.06

	for bn in get_all_boats():
		var b := bn as BoatEntity
		if b == null or b == prefer_boat:
			continue
		var sdf := b.fast_walkable_depth_world(world_pos, margin, true)
		if sdf <= margin:
			if sdf < best_score:
				best_score = sdf
				best_boat = b
	return best_boat


func _find_corridor_at_world_pos(world_pos: Vector3) -> String:
	const EPS := 0.0005
	for hid_key in _corridor_bounds.keys():
		var b: Dictionary = _corridor_bounds[hid_key]
		if world_pos.x >= float(b["surf_x_min"]) - EPS and world_pos.x <= float(b["surf_x_max"]) + EPS and world_pos.z >= float(b["z_min"]) - EPS and world_pos.z <= float(b["z_max"]) + EPS:
			return str(hid_key)
	return ""


func query_walkable_surface(world_pos: Vector3, margin: float = 0.04, prefer_boat: Node3D = null) -> Dictionary:
	## 统一查询任意世界点是否落在可步行地面（船只甲板 / 左右青石长廊 BANK_PLATFORM / 江心石墩），
	## 优先船只（支持旋转中跨格无缝承托），其次静态长廊/岸台与石墩。
	var boat := find_boat_supporting_world_pos(world_pos, margin, prefer_boat)
	if boat != null:
		var sy := deck_y
		if boat.has_method("get_current_deck_y"):
			sy = float(boat.call("get_current_deck_y"))
		var ok := not bool(boat.get("is_sinking_past_walkable"))
		var b_cell := world_to_grid(world_pos)
		return {
			"supported": ok,
			"walkable": ok,
			"type": "boat",
			"surface_y": sy,
			"y": sy,
			"boat": boat,
			"cell_type": CellType.MAIN_RIVER,
			"cell": b_cell,
		}

	if not _corridor_bounds.is_empty():
		var cid := _find_corridor_at_world_pos(world_pos)
		if cid != "":
			var cb: Dictionary = _corridor_bounds[cid]
			var r := clampi(int(floor((world_pos.z - grid_origin.z) / cell_size)), int(cb["row_start"]), int(cb["row_end"]))
			var c_cell := Vector2i(int(cb["bank_col"]), r)
			return {
				"supported": true,
				"walkable": true,
				"type": "bank",
				"surface_y": corridor_y,
				"y": corridor_y,
				"boat": null,
				"cell_type": CellType.BANK_PLATFORM,
				"cell": c_cell,
				"camp_id": cid,
			}

	var cell := world_to_grid(world_pos)
	var ctype := get_cell_type(cell)
	if ctype == CellType.BANK_PLATFORM:
		var cell_cid := str(_cell_to_harbor.get(cell, ""))
		# 新格局长廊的精确外沿已在上方 [-22.45,-20.0] / [+20.0,+22.45] 裁剪，超出外沿不再判定为可走
		if not _corridor_camp_ids.has(cell_cid):
			return {
				"supported": true,
				"walkable": true,
				"type": "bank",
				"surface_y": bank_y,
				"y": bank_y,
				"boat": null,
				"cell_type": ctype,
				"cell": cell,
				"camp_id": cell_cid,
			}
	if ctype == CellType.CENTRAL_PIER:
		return {
			"supported": true,
			"walkable": true,
			"type": "pier",
			"surface_y": pier_top_y,
			"y": pier_top_y,
			"boat": null,
			"cell_type": ctype,
			"cell": cell,
		}
	return {
		"supported": false,
		"walkable": false,
		"type": "water",
		"surface_y": -1.0,
		"y": -1.0,
		"boat": null,
		"cell_type": ctype,
		"cell": cell,
	}


func get_nearest_ally_boat_respawn_world(from_world: Vector3) -> Vector3:
	## 优先返回距离 from_world 最近的己方船只（ALLY）甲板安全位置；若无己方船则兜底返回最近小本营岸台/长廊
	var best_pos := Vector3.ZERO
	var best_d2 := INF
	var found := false
	for bn in get_all_boats():
		var b := bn as BoatEntity
		if b != null and b.owner_state == BoatEntity.OwnerState.ALLY and not b.is_sinking:
			var p := b.global_position + Vector3(0.0, b.get_current_deck_y() + 0.08, 0.0)
			var d2 := p.distance_squared_to(from_world)
			if d2 < best_d2:
				best_d2 = d2
				best_pos = p
				found = true
	if found:
		return best_pos
	return get_nearest_safe_bank_world(from_world)


# ─── 第 3 类：地面边缘防掉落（Ledge Guard）联合安全区、长廊地图硬边界与切向滑动投影 ───

func _is_raw_point_supported(world_pos: Vector3, prefer_boat: Node3D = null) -> bool:
	var q := query_walkable_surface(world_pos, 0.02, prefer_boat)
	return bool(q.get("supported", false))


func _is_corridor_water_probe_supported(probe_pos: Vector3) -> bool:
	var q := query_walkable_surface(probe_pos, 0.02, null)
	if not bool(q.get("supported", false)):
		return false
	var b := q.get("boat", null) as Node3D
	if b != null:
		if bool(b.get("is_sinking")) or bool(b.get("is_big_ship")):
			return false
		if int(b.get("_motion_state")) != BoatEntity.MotionState.IDLE:
			return false
	return true


func _get_static_surface_interior_point(world_pos: Vector3, edge_inset: float) -> Vector3:
	var cid := _find_corridor_at_world_pos(world_pos)
	if cid != "" and _corridor_bounds.has(cid):
		var cb: Dictionary = _corridor_bounds[cid]
		var is_west := (str(cb["side"]) == "west")
		var safe_x_min := (float(cb["hard_outer_x"]) + edge_inset) if is_west else (float(cb["water_edge_x"]) + edge_inset)
		var safe_x_max := (float(cb["water_edge_x"]) - edge_inset) if is_west else (float(cb["hard_outer_x"]) - edge_inset)
		var lo_x := minf(safe_x_min, safe_x_max)
		var hi_x := maxf(safe_x_min, safe_x_max)
		var tx := clampf(world_pos.x, lo_x, hi_x)
		var tz := clampf(world_pos.z, float(cb["z_min"]) + edge_inset, float(cb["z_max"]) - edge_inset)
		return Vector3(tx, corridor_y, tz)
	return grid_to_world(world_to_grid(world_pos), bank_y)


func clamp_world_pos_to_map_walls(pos: Vector3, prev_pos: Vector3, radius: float = 0.22) -> Vector3:
	## 正式地图外沿硬边界约束（供击退滑行等跳过 Ledge Guard 的位移调用）：
	## - 新长廊格局：左右长廊外沿 X ∈ [-22.35+r, +22.35-r]，长廊南北端 Z ∈ [-10.0+r, +10.0-r]，
	##   临水内沿 X = ±20.0 完全开放（踢飞可落水）；非长廊纬度段河岸壁为 X ∈ [origin.x+r, origin.x+W-r]。
	## - 旧港湾格局：回退原河壁夹紧范围。
	var out := pos
	var min_z_map := grid_origin.z + float(upstream_row_start) * cell_size
	var max_z_map := defense_line_z + 1.5
	out.z = clampf(out.z, min_z_map, max_z_map)

	if _corridor_bounds.is_empty():
		var old_min_x := grid_origin.x - 2.0 * cell_size + 0.35
		var old_max_x := grid_origin.x + float(grid_cols + 2) * cell_size - 0.35
		out.x = clampf(out.x, old_min_x, old_max_x)
		return out

	var river_min_x := grid_origin.x
	var river_max_x := grid_origin.x + float(grid_cols) * cell_size
	var west_hard_x := river_min_x + radius
	var east_hard_x := river_max_x - radius
	var west_z_min := 0.0
	var west_z_max := 0.0
	var has_west := false
	var east_z_min := 0.0
	var east_z_max := 0.0
	var has_east := false

	for hid_key in _corridor_bounds.keys():
		var cb: Dictionary = _corridor_bounds[hid_key]
		if str(cb["side"]) == "west":
			has_west = true
			west_hard_x = float(cb["hard_outer_x"]) + radius
			west_z_min = float(cb["z_min"])
			west_z_max = float(cb["z_max"])
		else:
			has_east = true
			east_hard_x = float(cb["hard_outer_x"]) - radius
			east_z_min = float(cb["z_min"])
			east_z_max = float(cb["z_max"])

	# 西侧越过主河道西沿：若在西长廊纬度内则夹在西长廊外沿与南北石壁内；否则挡在主河道西岸石壁
	if out.x < river_min_x:
		var in_west_z := has_west and (prev_pos.z >= west_z_min - 0.05 and prev_pos.z <= west_z_max + 0.05)
		if in_west_z:
			out.x = maxf(out.x, west_hard_x)
			out.z = clampf(out.z, west_z_min + radius, west_z_max - radius)
		else:
			out.x = maxf(out.x, river_min_x + radius)
	elif out.x > river_max_x:
		var in_east_z := has_east and (prev_pos.z >= east_z_min - 0.05 and prev_pos.z <= east_z_max + 0.05)
		if in_east_z:
			out.x = minf(out.x, east_hard_x)
			out.z = clampf(out.z, east_z_min + radius, east_z_max - radius)
		else:
			out.x = minf(out.x, river_max_x - radius)
	return out


func is_point_safe_walkable(world_pos: Vector3, edge_inset: float = 0.26, prefer_boat: Node3D = null) -> bool:
	## 判断世界点是否处于“安全地面可走区”：
	## 1. 点本身必须落在真实船壳轮廓（+ 邻接桥接带）/ 左右青石长廊 / 江心石墩上；
	## 2. 长廊外沿严格执行正式地图硬边界（西 X >= -22.35+inset, 东 X <= +22.35-inset, Z ∈ [-10+inset, +10-inset]），
	##    临水内沿（X = ±20.0）有静止非沉没小船靠岸时无缝平步跨船，空水时正常触发 Ledge Guard；
	## 3. 船体按真实凸多边形内缩 + 8 向外探，邻船/长廊桥接通道 100% 放行。
	var center_q := query_walkable_surface(world_pos, 0.02, prefer_boat)
	if not bool(center_q.get("supported", false)):
		return false
	if edge_inset <= 0.001:
		return true

	var boat := center_q.get("boat", null) as Node3D

	# 新格局左右青石长廊：显式外沿硬边界 + 临水内沿跨船无缝放行
	if boat == null and int(center_q.get("cell_type", CellType.WALL)) == CellType.BANK_PLATFORM:
		var cid := str(center_q.get("camp_id", ""))
		if cid != "" and _corridor_bounds.has(cid):
			var cb: Dictionary = _corridor_bounds[cid]
			var is_west := (str(cb["side"]) == "west")
			var inset_x := edge_inset
			var inset_z := edge_inset
			# 1. 长廊外沿 & 南北端严格地图硬边界截断
			if is_west:
				if world_pos.x < float(cb["hard_outer_x"]) + inset_x:
					return false
			else:
				if world_pos.x > float(cb["hard_outer_x"]) - inset_x:
					return false
			if world_pos.z < float(cb["z_min"]) + inset_z or world_pos.z > float(cb["z_max"]) - inset_z:
				return false
			# 2. 长廊内侧安全区快速路径
			var water_edge_x := float(cb["water_edge_x"])
			if is_west and world_pos.x <= water_edge_x - inset_x:
				return true
			if (not is_west) and world_pos.x >= water_edge_x + inset_x:
				return true
			# 3. 临水内沿：仅当紧邻 col=0 / col=15 有静止非沉没小船承托时无缝放行
			var water_dir := Vector3(1.0, 0.0, 0.0) if is_west else Vector3(-1.0, 0.0, 0.0)
			var diag_w := inset_x * 0.70710678
			var w_probes: Array[Vector3] = [
				water_dir * inset_x,
				water_dir * diag_w + Vector3(0.0, 0.0, diag_w),
				water_dir * diag_w - Vector3(0.0, 0.0, diag_w),
			]
			for wp in w_probes:
				if not _is_corridor_water_probe_supported(world_pos + wp):
					return false
			return true

	var eff_inset := minf(edge_inset, 0.14) if boat != null else edge_inset
	# 快速路径：凸多边形内缩充要条件 ——
	# 1. 严格位于船壳安全内缘以内时直接放行；
	# 2. 大船或无邻接桥接带的孤立小船若不在内缘内则必为空水边，直接返回 false，免去 8 向外探！
	if boat != null and is_instance_valid(boat):
		var b_ent := boat as BoatEntity
		if b_ent != null:
			if b_ent.is_world_pos_deep_inside_hull(world_pos, eff_inset):
				return true
			if b_ent.is_big_ship or not b_ent.has_active_bridges():
				return false

	var axis_x := Vector3(1.0, 0.0, 0.0)
	var axis_z := Vector3(0.0, 0.0, 1.0)
	if boat != null and is_instance_valid(boat):
		axis_x = Vector3(boat.global_basis.x.x, 0.0, boat.global_basis.x.z).normalized()
		axis_z = Vector3(boat.global_basis.z.x, 0.0, boat.global_basis.z.z).normalized()

	var diag := eff_inset * 0.70710678
	var offsets: Array[Vector3] = [
		axis_x * eff_inset,
		-axis_x * eff_inset,
		axis_z * eff_inset,
		-axis_z * eff_inset,
		axis_x * diag + axis_z * diag,
		axis_x * diag - axis_z * diag,
		-axis_x * diag + axis_z * diag,
		-axis_x * diag - axis_z * diag,
	]
	for off in offsets:
		if not _is_raw_point_supported(world_pos + off, boat):
			return false
	return true


func _is_segment_safe_walkable(from_pos: Vector3, disp_xz: Vector3, edge_inset: float, prefer_boat: Node3D) -> bool:
	var dist := Vector2(disp_xz.x, disp_xz.z).length()
	if dist < 0.0001:
		return true
	var steps := maxi(int(ceil(dist / 0.16)), 1)
	for i in range(1, steps + 1):
		var t := float(i) / float(steps)
		var sample := from_pos + Vector3(disp_xz.x * t, 0.0, disp_xz.z * t)
		if not is_point_safe_walkable(sample, edge_inset, prefer_boat):
			return false
	return true


func constrain_grounded_horizontal_velocity(
	current_pos: Vector3,
	desired_vel_xz: Vector3,
	delta: float,
	edge_inset: float = 0.26,
	prefer_boat: Node3D = null
) -> Vector3:
	## 地面移动边缘防掉落（Ledge Guard）速度约束器：
	## - 预测落点安全时 100% 放行；
	## - 预测落点越过空水边缘或长廊地图硬边界时，截断冲出法向分量、保留沿边切向滑动，绝不卡死；
	## - 若当前脚下已无支撑（如船被撤走拆桥），不干预以便自然落水。
	var flat_vel := Vector3(desired_vel_xz.x, 0.0, desired_vel_xz.z)
	var spd := flat_vel.length()
	if spd < 0.001 or delta <= 0.0:
		return flat_vel

	# 若当前点本身不在支撑面上（例如脚下被撤船），直接放行让其自然落水或移回
	var cur_q := query_walkable_surface(current_pos, 0.06, prefer_boat)
	if not bool(cur_q.get("supported", false)):
		return flat_vel

	var boat := cur_q.get("boat", null) as Node3D
	var cur_safe := is_point_safe_walkable(current_pos, edge_inset, boat)
	var disp := flat_vel * delta
	var disp_len := disp.length()
	var probe_dist := maxf(disp_len, 0.09)
	var probe_disp := (flat_vel / spd) * probe_dist

	# 1. 完整移动方向安全 -> 直接放行（小步长 <= 0.16m 时仅查 probe_disp 避免重复采样）
	var full_ok := is_point_safe_walkable(current_pos + probe_disp, edge_inset, boat)
	if full_ok and disp_len > 0.16:
		full_ok = _is_segment_safe_walkable(current_pos, disp, edge_inset, boat)
	if full_ok:
		return flat_vel

	# 若当前已略微探出 edge_inset（如刚擦边着陆于船边或长廊边），只放行能拉回更安全中心区域的方向
	if not cur_safe:
		if is_point_safe_walkable(current_pos + probe_disp, edge_inset, boat):
			return flat_vel
		if _is_raw_point_supported(current_pos + probe_disp, boat):
			if boat != null and is_instance_valid(boat):
				var to_center := Vector3(boat.global_position.x - current_pos.x, 0.0, boat.global_position.z - current_pos.z)
				if to_center.dot(flat_vel) > 0.0:
					return flat_vel
			else:
				var interior := _get_static_surface_interior_point(current_pos, edge_inset)
				var to_in := Vector3(interior.x - current_pos.x, 0.0, interior.z - current_pos.z)
				if to_in.dot(flat_vel) > 0.0:
					return flat_vel
		return Vector3.ZERO

	# 2. 优先沿船壳真实轮廓外法线的切线方向滑行（撞到尖船头/斜船帮时自动丝滑导流向邻船/长廊出口！）
	if boat != null and is_instance_valid(boat) and boat.has_method("get_walkable_outward_normal_world"):
		var n_world: Vector3 = boat.call("get_walkable_outward_normal_world", current_pos + probe_disp, true)
		var out_dot := flat_vel.dot(n_world)
		if out_dot > 0.0:
			var tangent_vel := flat_vel - n_world * out_dot
			var t_spd := tangent_vel.length()
			if t_spd > 0.05:
				var t_disp := tangent_vel * delta
				var t_probe := (tangent_vel / t_spd) * maxf(t_disp.length(), 0.09)
				if _is_segment_safe_walkable(current_pos, t_disp, edge_inset, boat) and is_point_safe_walkable(current_pos + t_probe, edge_inset, boat):
					return tangent_vel
				# 船壳多边形拐角微内收：向船内轻拉 14% 防止卡在多边形顶点
				var guided_dir := (tangent_vel / t_spd - n_world * 0.14).normalized()
				var guided_vel := guided_dir * t_spd
				var g_disp := guided_vel * delta
				var g_probe := guided_dir * maxf(g_disp.length(), 0.09)
				if _is_segment_safe_walkable(current_pos, g_disp, edge_inset, boat) and is_point_safe_walkable(current_pos + g_probe, edge_inset, boat):
					return guided_vel

		# 出口导流防卡角（Doorway Corner Assist）：仅当当前小船确实存在邻接桥接出口时启用，避免空水孤立船做无意义试探
		if boat is BoatEntity and not (boat as BoatEntity).is_big_ship and (boat as BoatEntity).has_active_bridges():
			var fwd_dir := flat_vel / spd
			for deg_off in [28.0, -28.0, 52.0, -52.0]:
				var ang := deg_to_rad(deg_off)
				var c_a := cos(ang)
				var s_a := sin(ang)
				var test_dir := Vector3(fwd_dir.x * c_a - fwd_dir.z * s_a, 0.0, fwd_dir.x * s_a + fwd_dir.z * c_a)
				var test_vel := test_dir * (spd * maxf(c_a, 0.45))
				var test_disp := test_vel * delta
				var test_probe := test_dir * maxf(test_disp.length(), 0.09)
				if is_point_safe_walkable(current_pos + test_probe, edge_inset, boat):
					return test_vel

	# 3. 兜底按当前船局部正交轴（或世界轴）分解为两正交分量，实现贴边滑动
	var axis_x := Vector3(1.0, 0.0, 0.0)
	var axis_z := Vector3(0.0, 0.0, 1.0)
	if boat != null and is_instance_valid(boat):
		axis_x = Vector3(boat.global_basis.x.x, 0.0, boat.global_basis.x.z).normalized()
		axis_z = Vector3(boat.global_basis.z.x, 0.0, boat.global_basis.z.z).normalized()

	var vx_comp: Vector3 = axis_x * flat_vel.dot(axis_x)
	var vz_comp: Vector3 = axis_z * flat_vel.dot(axis_z)

	var ok_x := false
	if vx_comp.length() > 0.01:
		var dx := vx_comp * delta
		var px := vx_comp.normalized() * maxf(dx.length(), 0.09)
		ok_x = _is_segment_safe_walkable(current_pos, dx, edge_inset, boat) and is_point_safe_walkable(current_pos + px, edge_inset, boat)

	var ok_z := false
	if vz_comp.length() > 0.01:
		var dz := vz_comp * delta
		var pz := vz_comp.normalized() * maxf(dz.length(), 0.09)
		ok_z = _is_segment_safe_walkable(current_pos, dz, edge_inset, boat) and is_point_safe_walkable(current_pos + pz, edge_inset, boat)

	if ok_x and not ok_z:
		return vx_comp
	if ok_z and not ok_x:
		return vz_comp
	if ok_x and ok_z:
		# 对角方向撞角，保留较大切向分量
		return vx_comp if vx_comp.length() >= vz_comp.length() else vz_comp

	# 4. 高速位移（如闪避瞬步）在紧贴边前还剩少量安全余距时，按最大安全比例贴近边缘停下
	if disp.length() > 0.12:
		var safe_t := 0.0
		for step_i in range(1, 5):
			var frac := float(step_i) * 0.20
			if _is_segment_safe_walkable(current_pos, disp * frac, edge_inset, boat):
				safe_t = frac
			else:
				break
		if safe_t > 0.0:
			return flat_vel * safe_t

	return Vector3.ZERO
