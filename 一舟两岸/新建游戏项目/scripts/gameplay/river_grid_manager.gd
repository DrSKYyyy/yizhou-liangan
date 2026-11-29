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
# cell(Vector2i) -> BoatEntity (Node3D)
var _boat_occupancy: Dictionary = {}
# 注册在场的全部船只列表
var _boats: Array[Node3D] = []
# harbor_id -> Array[Vector2i] 小本营岸台入口格（供船手起点/A*连通）
var _harbor_bank_cells: Dictionary = {}
# cell(Vector2i) -> harbor_id
var _cell_to_harbor: Dictionary = {}


func initialize(map_node: Node3D, cfg: GameplayBalance) -> void:
	battle_map = map_node
	balance = cfg if cfg != null else GameplayBalance.new()
	_read_map_config()
	_rebuild_static_grid()
	_boat_occupancy.clear()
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
		min_col = mini(min_col, int(h.get("col_start", -2)) - 1)
		max_col = maxi(max_col, int(h.get("col_end", grid_cols + 1)) + 1)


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

	# 4 个内凹港湾水域 + 紧邻港湾外侧的小本营岸台格（供船手出生并无缝走入港湾船只）
	for hid_key in harbor_definitions.keys():
		var hid := str(hid_key)
		var h: Dictionary = harbor_definitions[hid_key]
		var cs := int(h.get("col_start", 0))
		var ce := int(h.get("col_end", 0))
		var rs := int(h.get("row_start", 0))
		var re := int(h.get("row_end", 0))
		var side := str(h.get("side", "west"))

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


func is_in_harbor_cell(cell: Vector2i) -> bool:
	return _cell_to_harbor.has(cell)


func get_harbor_bank_cells(harbor_id: String) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if _harbor_bank_cells.has(harbor_id):
		for c in _harbor_bank_cells[harbor_id]:
			out.append(c as Vector2i)
	return out


func get_harbor_dispatch_cell(harbor_id: String) -> Vector2i:
	var cells := get_harbor_bank_cells(harbor_id)
	if cells.is_empty():
		return Vector2i(-3, 3)
	return cells[cells.size() / 2]


func get_harbor_dispatch_world(harbor_id: String) -> Vector3:
	if harbor_definitions.has(harbor_id):
		var h: Dictionary = harbor_definitions[harbor_id]
		if h.has("dispatch_pos"):
			return h["dispatch_pos"] as Vector3
	return grid_to_world(get_harbor_dispatch_cell(harbor_id), bank_y)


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


func is_cell_navigable_for_boat(cell: Vector2i, allow_exit_downstream: bool = false) -> bool:
	# 允许水流将船只推出底边防线格以触发退场
	if allow_exit_downstream and cell.y >= defense_line_row and cell.x >= 0 and cell.x < grid_cols:
		return true
	var ctype := get_cell_type(cell)
	match ctype:
		CellType.MAIN_RIVER, CellType.UPSTREAM, CellType.HARBOR_WATER:
			return true
		CellType.WATERGATE:
			return watergate_open
		_:
			return false


# ─── 船只注册与占用维护 ───

func register_boat(boat: Node3D) -> bool:
	if boat == null or boat in _boats:
		return false
	var cells: Array[Vector2i] = boat.call("get_occupied_cells")
	for c in cells:
		if _boat_occupancy.has(c):
			return false
	_boats.append(boat)
	for c in cells:
		_boat_occupancy[c] = boat
	grid_changed.emit()
	return true


func unregister_boat(boat: Node3D) -> void:
	if boat == null:
		return
	_boats.erase(boat)
	var to_erase: Array[Vector2i] = []
	for k in _boat_occupancy.keys():
		if _boat_occupancy[k] == boat:
			to_erase.append(k as Vector2i)
	for k in to_erase:
		_boat_occupancy.erase(k)
	grid_changed.emit()


func update_boat_occupancy(boat: Node3D, old_cells: Array[Vector2i], new_cells: Array[Vector2i]) -> void:
	for c in old_cells:
		if _boat_occupancy.get(c) == boat:
			_boat_occupancy.erase(c)
	for c in new_cells:
		_boat_occupancy[c] = boat
	grid_changed.emit()


func get_boat_at_cell(cell: Vector2i) -> Node3D:
	var b = _boat_occupancy.get(cell, null)
	if is_instance_valid(b):
		return b as Node3D
	return null


func get_all_boats() -> Array[Node3D]:
	var alive: Array[Node3D] = []
	for b in _boats:
		if is_instance_valid(b):
			alive.append(b)
	return alive


func are_cells_free_for_boat(cells: Array[Vector2i], ignore_boat: Node3D = null, allow_exit_downstream: bool = false) -> bool:
	for c in cells:
		if not is_cell_navigable_for_boat(c, allow_exit_downstream):
			return false
		var occ: Node3D = get_boat_at_cell(c)
		if occ != null and occ != ignore_boat:
			return false
	return true


# ─── 象棋“城堡式”轴向滑行查询 & 90° 旋转合法性检测 ───

func get_axis_reachable_anchors(boat: Node3D) -> Array[Vector2i]:
	## 沿船只当前朝向的前/后轴线逐格扫描，遇岸壁/石墩/关闭水闸/其他船即停。
	## 返回所有合法目标锚点（不含当前锚点）。
	var results: Array[Vector2i] = []
	if not is_instance_valid(boat):
		return results
	var anchor: Vector2i = boat.call("get_anchor_cell")
	var axis_dir: Vector2i = boat.call("get_axis_dir") # 纵向 Vector2i(0, 1)，横向 Vector2i(1, 0)

	for sign_step in [-1, 1]:
		var step := 1
		while step <= maxi(grid_cols, grid_rows) + 6:
			var test_anchor: Vector2i = anchor + axis_dir * (step * int(sign_step))
			var test_cells: Array[Vector2i] = boat.call("compute_cells_for", test_anchor, boat.get("orientation"))
			# 玩家主动移船不可驶入上游刷怪区或冲出底边退场线
			var blocked := false
			for tc in test_cells:
				var ct := get_cell_type(tc)
				if ct == CellType.UPSTREAM or tc.y >= defense_line_row:
					blocked = true
					break
				if not is_cell_navigable_for_boat(tc, false):
					blocked = true
					break
				var occ := get_boat_at_cell(tc)
				if occ != null and occ != boat:
					blocked = true
					break
			if blocked:
				break
			results.append(test_anchor)
			step += 1
	return results


func can_rotate_boat(boat: Node3D) -> bool:
	if not is_instance_valid(boat):
		return false
	var next_orient: int = (int(boat.get("orientation")) + 1) % 2
	var anchor: Vector2i = boat.call("get_anchor_cell")
	var test_cells: Array[Vector2i] = boat.call("compute_cells_for", anchor, next_orient)
	for tc in test_cells:
		if tc.y >= defense_line_row or get_cell_type(tc) == CellType.UPSTREAM:
			return false
	return are_cells_free_for_boat(test_cells, boat, false)


func is_boat_in_safe_harbor(boat: Node3D) -> bool:
	if not is_instance_valid(boat):
		return false
	var cells: Array[Vector2i] = boat.call("get_occupied_cells")
	if cells.is_empty():
		return false
	# 只要船体全部（或至少完全）停在港湾水域内，就免受水流推进与敌方争夺
	for c in cells:
		if not is_in_harbor_cell(c):
			return false
	return true


# ─── 单向水流定时推格 ───

func trigger_river_current() -> Array[Node3D]:
	## 自下而上遍历所有未在安全港湾内的船只，尝试统一顺流（row + 1）下推 1 格。
	## 若下方被石墩、关闭水闸或已卡住船只阻挡则原地不动；超出 defense_line_row 则触发退场。
	## 返回本次成功被推动的船只列表。
	var moved_boats: Array[Node3D] = []
	var candidates: Array[Node3D] = get_all_boats()

	# 按最大 row 降序排列（自下而上，先处理下游船只腾出空位）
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
		if is_boat_in_safe_harbor(boat):
			continue
		var cur_anchor: Vector2i = boat.call("get_anchor_cell")
		var next_anchor := cur_anchor + Vector2i(0, 1)
		var next_cells: Array[Vector2i] = boat.call("compute_cells_for", next_anchor, int(boat.get("orientation")))

		# 判断是否完全越过底边防线
		var all_past_line := true
		for nc in next_cells:
			if nc.y < defense_line_row:
				all_past_line = false
				break

		if all_past_line:
			exited.append(boat)
			continue

		# 只要目标格（允许部分越过底边防线流出）全合法且无其他船只占用，即可下推 1 格
		if are_cells_free_for_boat(next_cells, boat, true):
			var old_cells: Array[Vector2i] = boat.call("get_occupied_cells")
			boat.call("push_by_current_to", next_anchor, push_dur)
			update_boat_occupancy(boat, old_cells, next_cells)
			moved_boats.append(boat)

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
	var ctype := get_cell_type(cell)
	if ctype == CellType.BANK_PLATFORM or ctype == CellType.CENTRAL_PIER:
		return true
	var boat := get_boat_at_cell(cell)
	if boat != null:
		return true
	return false


func get_walkable_surface_y(cell: Vector2i) -> float:
	var ctype := get_cell_type(cell)
	if ctype == CellType.BANK_PLATFORM:
		return bank_y
	if ctype == CellType.CENTRAL_PIER:
		return pier_top_y
	if get_boat_at_cell(cell) != null:
		return deck_y
	return water_y


func find_crew_path(from_cell: Vector2i, to_cell: Vector2i) -> Array[Vector2i]:
	## 4 邻接 A* 网格寻路：仅经由小本营岸台、江心石墩与当前船只甲板。
	## 若目标格本身不可行走或无通路，返回空数组（调用方立即原地停止并显示断路提示）。
	if from_cell == to_cell:
		return [from_cell] if is_cell_walkable_for_crew(to_cell) else ([] as Array[Vector2i])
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
	var best_pos := Vector3(-17.0, bank_y, 3.75)
	var best_d2 := INF
	for hid in get_all_harbor_ids():
		var p := get_harbor_dispatch_world(hid)
		var d2 := p.distance_squared_to(from_world)
		if d2 < best_d2:
			best_d2 = d2
			best_pos = p
	return best_pos
