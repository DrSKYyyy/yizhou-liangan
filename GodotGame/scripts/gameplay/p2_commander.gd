class_name P2Commander
extends Node3D
## 《一舟两岸》玩家 2 纯上帝视角单鼠标指挥官（重构版）
## 核心交互规范：
## 1. 选中己方船只 -> 立即绿色高亮所有可轴向滑行路线（遇阻断停在阻断前一格；阻断船离开后经由 grid_changed 即时更新）；
## 2. 双枢轴可逆滚轮虚影旋转（旋转不直接生效，先以虚影预览）：
##    - 偶数长度船（1×2）：前滚绕船头逆时针 90°，后滚绕船尾顺时针 90°；
##    - 奇数长度船（未来 1×3 等）：统一绕中心格旋转；
##    - 偏离原始状态后反向滚轮，沿当前锁定枢轴逐步回退至原始状态；归零后再继续反向滚，才切换至另一端枢轴；
## 3. 左键统一确认（零多余按键）：
##    - 虚影与船当前状态不一致（preview_steps != 0）时：下一次左键点击 = 确认旋转（合法才执行）；
##    - 虚影与船当前状态一致（preview_steps == 0）时：取消旋转，左键直接点击绿色路线格确认移动；
## 4. 右键：旋转预览态先取消预览；正常控船态切选该船船手出舱转移；控闸态开关北水闸；其他态取消选中。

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
## 2026-12-02 红警式多选：同时支持多个真实 CrewUnit 与大船具体槽位（4桨位+1掌舵位）
var selected_crews: Array[CrewUnit] = []
var selected_big_slots: Array[Dictionary] = []

## 拖拽框选状态
var _is_left_down: bool = false
var _is_dragging_box: bool = false
var _drag_start_pos: Vector2 = Vector2.ZERO
var _drag_cur_pos: Vector2 = Vector2.ZERO
const DRAG_THRESHOLD_PX: float = 10.0

var _box_canvas: CanvasLayer = null
var _box_rect: Panel = null
var _path_preview_mesh: MeshInstance3D = null
var _path_preview_imm: ImmediateMesh = null
var _path_preview_mat: StandardMaterial3D = null
var _path_target_ring: MeshInstance3D = null
var _path_target_tri: MeshInstance3D = null
var _big_slot_markers_root: Node3D = null
var _big_slot_markers: Array[Dictionary] = []
var _crew_seq_id: int = 0

# 轴向移动预览状态
var _reachable_bows: Array[Vector2i] = []
var _rammable_big_ships: Array[Dictionary] = []
var _ram_attack_labels: Array[Label3D] = []

# 双枢轴可逆旋转虚影状态
var _rot_preview_pivot: int = BoatEntity.PivotMode.NONE
var _rot_preview_steps: int = 0   # >0 逆时针步数，<0 顺时针步数，0 与原船一致（移动态）
var _rot_preview_valid: bool = false
var _rot_preview_data: Dictionary = {}

# 3D 可视化节点
var _highlight_root: Node3D = null
var _ghost_root: Node3D = null
var _ghost_body_mesh: MeshInstance3D = null
var _ghost_bow_arrow: MeshInstance3D = null
var _pivot_marker_mesh: MeshInstance3D = null
var _harbor_markers_root: Node3D = null
var _harbor_ring_map: Dictionary = {} # harbor_id -> MeshInstance3D
var _camp_visuals_map: Dictionary = {} # camp_id -> {side, strip, strip_mat, halo, halo_mat, label, label_base_pos, phase, idle_text}
var _camp_dock_highlights_root: Node3D = null
var _camp_dock_rings: Array[Dictionary] = [] # {node, base_scale, phase}
var _hovered_harbor_id: String = ""
var _mat_camp_dock_tile: StandardMaterial3D = null
var _mat_camp_dock_ring: StandardMaterial3D = null

const TEX_TILE_GREEN := "res://assets/ui/tile_move_green.png"
const TEX_TILE_ROT_VALID := "res://assets/ui/tile_rot_valid.png"
const TEX_TILE_ROT_BLOCKED := "res://assets/ui/tile_rot_blocked.png"
const SELECTION_SHADER_PATH := "res://assets/shaders/selection_hd2d.gdshader"

# 共享材质
var _selection_shader: Shader = null
var _mat_tile_green: StandardMaterial3D = null
var _mat_tile_rot_valid: StandardMaterial3D = null
var _mat_tile_rot_blocked: StandardMaterial3D = null
var _mat_ghost_valid: StandardMaterial3D = null
var _mat_ghost_blocked: StandardMaterial3D = null
var _mat_ghost_arrow: StandardMaterial3D = null
var _mat_pivot_gold: StandardMaterial3D = null
var _anim_time: float = 0.0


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
	if ResourceLoader.exists(SELECTION_SHADER_PATH):
		_selection_shader = load(SELECTION_SHADER_PATH) as Shader
	_mat_tile_green = _make_tile_mat(TEX_TILE_GREEN, Color(1.05, 1.08, 1.02, 0.90), Color(0.22, 0.98, 0.48, 0.56), 6)
	_mat_tile_rot_valid = _make_tile_mat(TEX_TILE_ROT_VALID, Color(1.06, 1.08, 1.08, 0.92), Color(0.26, 0.95, 0.88, 0.62), 6)
	_mat_tile_rot_blocked = _make_tile_mat(TEX_TILE_ROT_BLOCKED, Color(1.08, 1.02, 1.02, 0.92), Color(0.98, 0.24, 0.20, 0.62), 6)
	_mat_ghost_valid = _make_unshaded_mat(Color(0.30, 1.0, 0.74, 0.52), 7, false)
	_mat_ghost_blocked = _make_unshaded_mat(Color(1.0, 0.24, 0.22, 0.52), 7, false)
	_mat_ghost_arrow = _make_unshaded_mat(Color(1.0, 0.92, 0.34, 0.95), 8, false)
	_mat_pivot_gold = _make_unshaded_mat(Color(1.0, 0.84, 0.22, 0.92), 8, true)
	_mat_camp_dock_tile = _make_tile_mat(TEX_TILE_ROT_VALID, Color(0.58, 1.0, 0.86, 0.62), Color(0.24, 0.96, 0.78, 0.42), 6)
	_mat_camp_dock_ring = _make_unshaded_mat(Color(0.32, 1.0, 0.78, 0.86), 8, true)


func _make_tile_mat(tex_path: String, tint_col: Color, fallback_col: Color, prio: int) -> StandardMaterial3D:
	var m := _make_unshaded_mat(fallback_col, prio, true)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	if ResourceLoader.exists(tex_path):
		var tex := load(tex_path) as Texture2D
		if tex != null:
			m.albedo_texture = tex
			m.albedo_color = tint_col
	return m


func _process(delta: float) -> void:
	_anim_time += delta
	if _pivot_marker_mesh != null and _pivot_marker_mesh.visible:
		var pulse := 1.0 + sin(_anim_time * 4.2) * 0.035
		_pivot_marker_mesh.scale = Vector3(pulse, 1.0, pulse)
	for hid in _harbor_ring_map.keys():
		var ring := _harbor_ring_map[hid] as MeshInstance3D
		if ring != null and ring.visible:
			var hpulse := 1.0 + sin(_anim_time * 3.8) * 0.03
			ring.scale = Vector3(hpulse, 1.0, hpulse)
	_update_camp_guide_visuals(delta)
	for entry in _camp_dock_rings:
		var rn := entry.get("node") as Node3D
		if is_instance_valid(rn) and rn.visible:
			var ph: float = float(entry.get("phase", 0.0))
			var bs: Vector3 = entry.get("base_scale", Vector3.ONE)
			var p := 1.0 + sin(_anim_time * 3.8 + ph) * 0.02
			rn.scale = Vector3(bs.x * p, bs.y, bs.z * p)
	for sm_entry in _big_slot_markers:
		var mroot := sm_entry.get("root") as Node3D
		var boat := sm_entry.get("boat") as BoatEntity
		if is_instance_valid(mroot) and is_instance_valid(boat):
			var stype := str(sm_entry.get("slot_type", "oar"))
			var sidx := int(sm_entry.get("slot_index", -1))
			mroot.global_position = boat.get_helm_world_pos() if stype == "helm" else boat.get_oar_world_pos(sidx)


func _make_unshaded_mat(col: Color, prio: int, double_sided: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.render_priority = prio
	if double_sided:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _make_selection_mat(
	p_mode: int,
	p_primary: Color,
	p_secondary: Color,
	p_world_size: Vector2,
	p_prio: int,
	p_density: float = 24.0
) -> Material:
	if _selection_shader == null and ResourceLoader.exists(SELECTION_SHADER_PATH):
		_selection_shader = load(SELECTION_SHADER_PATH) as Shader
	if _selection_shader != null:
		var sm := ShaderMaterial.new()
		sm.shader = _selection_shader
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
	return _make_unshaded_mat(p_primary, p_prio, true)


func _build_overlay_nodes() -> void:
	if _highlight_root != null and is_instance_valid(_highlight_root):
		_clear_highlight_tiles()
	else:
		_highlight_root = Node3D.new()
		_highlight_root.name = "AxisHighlightTiles"
		add_child(_highlight_root)

	if _ghost_root == null or not is_instance_valid(_ghost_root):
		_ghost_root = Node3D.new()
		_ghost_root.name = "BoatGhostPreviewRoot"
		add_child(_ghost_root)

		_ghost_body_mesh = MeshInstance3D.new()
		_ghost_body_mesh.name = "GhostHull"
		var bm := BoxMesh.new()
		bm.size = Vector3(1.96, 0.46, 4.52)
		_ghost_body_mesh.mesh = bm
		_ghost_body_mesh.material_override = _mat_ghost_valid
		_ghost_body_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ghost_root.add_child(_ghost_body_mesh)

		# 虚影船头方向三角标（局部 -Z 为船头）
		_ghost_bow_arrow = MeshInstance3D.new()
		_ghost_bow_arrow.name = "GhostBowArrow"
		var prism := PrismMesh.new()
		prism.size = Vector3(0.75, 0.16, 0.85)
		_ghost_bow_arrow.mesh = prism
		_ghost_bow_arrow.position = Vector3(0.0, 0.30, -1.78)
		_ghost_bow_arrow.rotation = Vector3(-PI * 0.5, 0.0, 0.0)
		_ghost_bow_arrow.material_override = _mat_ghost_arrow
		_ghost_bow_arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ghost_root.add_child(_ghost_bow_arrow)
	_ghost_root.visible = false

	if _pivot_marker_mesh == null or not is_instance_valid(_pivot_marker_mesh):
		_pivot_marker_mesh = MeshInstance3D.new()
		_pivot_marker_mesh.name = "RotationPivotMarker"
		var p_plane := PlaneMesh.new()
		p_plane.size = Vector2(1.65, 1.65)
		_pivot_marker_mesh.mesh = p_plane
		_pivot_marker_mesh.material_override = _make_selection_mat(
			0,
			Color(0.98, 0.80, 0.24, 0.98),
			Color(1.0, 0.94, 0.56, 0.95),
			Vector2(1.65, 1.65),
			9,
			24.0
		)
		_pivot_marker_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_pivot_marker_mesh)
	_pivot_marker_mesh.visible = false

	# 实时小人寻路轨迹指示器（3D 折线 + 目标格像素选框与倒三角标）
	if _path_preview_mesh == null or not is_instance_valid(_path_preview_mesh):
		_path_preview_imm = ImmediateMesh.new()
		_path_preview_mesh = MeshInstance3D.new()
		_path_preview_mesh.name = "CrewPathPreviewLines"
		_path_preview_mesh.mesh = _path_preview_imm
		_path_preview_mat = StandardMaterial3D.new()
		_path_preview_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_path_preview_mat.vertex_color_use_as_albedo = true
		_path_preview_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_path_preview_mat.no_depth_test = true
		_path_preview_mat.render_priority = 11
		_path_preview_mesh.material_override = _path_preview_mat
		_path_preview_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_path_preview_mesh)
	_path_preview_mesh.visible = false

	if _path_target_ring == null or not is_instance_valid(_path_target_ring):
		_path_target_ring = MeshInstance3D.new()
		_path_target_ring.name = "CrewPathTargetBox"
		var rt_plane := PlaneMesh.new()
		rt_plane.size = Vector2(1.45, 1.45)
		_path_target_ring.mesh = rt_plane
		_path_target_ring.material_override = _make_selection_mat(
			0,
			Color(0.88, 0.72, 0.30, 0.96),
			Color(0.32, 0.96, 0.80, 0.95),
			Vector2(1.45, 1.45),
			11,
			24.0
		)
		_path_target_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_path_target_ring)

		_path_target_tri = MeshInstance3D.new()
		_path_target_tri.name = "CrewPathTargetTri"
		var tri_q := QuadMesh.new()
		tri_q.size = Vector2(0.42, 0.42)
		_path_target_tri.mesh = tri_q
		_path_target_tri.position = Vector3(0.0, 0.95, 0.0)
		_path_target_tri.rotation_degrees = Vector3(-22.0, 0.0, 0.0)
		_path_target_tri.material_override = _make_selection_mat(
			1,
			Color(0.96, 0.80, 0.30, 0.98),
			Color(0.32, 0.96, 0.80, 0.95),
			Vector2(0.42, 0.42),
			12,
			32.0
		)
		_path_target_tri.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_path_target_ring.add_child(_path_target_tri)
	_path_target_ring.visible = false

	if _big_slot_markers_root == null or not is_instance_valid(_big_slot_markers_root):
		_big_slot_markers_root = Node3D.new()
		_big_slot_markers_root.name = "BigSlotMarkers"
		add_child(_big_slot_markers_root)

	# 2D 拖拽框选矩形（红警式绿金半透明框）
	if _box_canvas == null or not is_instance_valid(_box_canvas):
		_box_canvas = CanvasLayer.new()
		_box_canvas.name = "BoxSelectLayer"
		_box_canvas.layer = 18
		add_child(_box_canvas)
		_box_rect = Panel.new()
		_box_rect.name = "BoxSelectRect"
		_box_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.24, 0.92, 0.58, 0.18)
		sb.border_color = Color(0.55, 1.0, 0.72, 0.92)
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(3)
		_box_rect.add_theme_stylebox_override("panel", sb)
		_box_rect.visible = false
		_box_canvas.add_child(_box_rect)


func _build_harbor_select_rings() -> void:
	if _harbor_markers_root != null and is_instance_valid(_harbor_markers_root):
		for c in _harbor_markers_root.get_children():
			_harbor_markers_root.remove_child(c)
			c.queue_free()
	else:
		_harbor_markers_root = Node3D.new()
		_harbor_markers_root.name = "HarborRings"
		add_child(_harbor_markers_root)
	if _camp_dock_highlights_root != null and is_instance_valid(_camp_dock_highlights_root):
		for c in _camp_dock_highlights_root.get_children():
			_camp_dock_highlights_root.remove_child(c)
			c.queue_free()
	else:
		_camp_dock_highlights_root = Node3D.new()
		_camp_dock_highlights_root.name = "CampDockTargetHighlights"
		add_child(_camp_dock_highlights_root)

	_harbor_ring_map.clear()
	_camp_visuals_map.clear()
	_camp_dock_rings.clear()
	_hovered_harbor_id = ""
	if grid_manager == null:
		return

	var idx := 0
	for hid in grid_manager.get_all_harbor_ids():
		var h: Dictionary = grid_manager.harbor_definitions.get(hid, {})
		var side := str(h.get("side", "west"))
		var is_west := (side == "west")
		var sign_x := -1.0 if is_west else 1.0
		var pos := grid_manager.get_harbor_dispatch_world(hid)

		# 1. 营地地面出发点像素框与头顶倒三角（选中时显示）
		var mi := MeshInstance3D.new()
		mi.name = "CampRing_" + hid
		var camp_plane := PlaneMesh.new()
		camp_plane.size = Vector2(2.20, 2.20)
		mi.mesh = camp_plane
		mi.position = pos + Vector3(0.0, 0.055, 0.0)
		mi.material_override = _make_selection_mat(
			0,
			Color(0.90, 0.74, 0.30, 0.96),
			Color(0.34, 0.94, 0.86, 0.94),
			Vector2(2.20, 2.20),
			8,
			24.0
		)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		_harbor_markers_root.add_child(mi)

		var camp_tri := MeshInstance3D.new()
		camp_tri.name = "CampTri_" + hid
		var tri_q := QuadMesh.new()
		tri_q.size = Vector2(0.52, 0.52)
		camp_tri.mesh = tri_q
		camp_tri.position = Vector3(0.0, 1.25, 0.0)
		camp_tri.rotation_degrees = Vector3(-22.0, 0.0, 0.0)
		camp_tri.material_override = _make_selection_mat(
			1,
			Color(0.96, 0.80, 0.30, 0.98),
			Color(0.36, 0.94, 0.88, 0.95),
			Vector2(0.52, 0.52),
			12,
			32.0
		)
		camp_tri.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.add_child(camp_tri)
		_harbor_ring_map[hid] = mi

		# 2. 临水登船光带（单面无交叉分层 PlaneMesh + CULL_BACK + DEPTH_DRAW_DISABLED 彻底根治频闪）
		var cb: Dictionary = grid_manager.get_corridor_world_bounds(hid)
		var strip_z_min := float(cb.get("z_min", -10.0)) + 0.20
		var strip_z_max := float(cb.get("z_max", 10.0)) - 0.20
		var strip_len := maxf(strip_z_max - strip_z_min, 4.0)
		var strip_z_mid := (strip_z_min + strip_z_max) * 0.5
		var strip_x := sign_x * 20.14
		var corridor_y := grid_manager.get_corridor_y()

		var strip_mat := _make_unshaded_mat(Color(0.38, 0.90, 0.80, 0.38), 6, false)
		strip_mat.cull_mode = BaseMaterial3D.CULL_BACK
		strip_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		strip_mat.emission_enabled = true
		strip_mat.emission = Color(0.42, 0.92, 0.78)
		strip_mat.emission_energy_multiplier = 0.65
		var strip_mesh := PlaneMesh.new()
		strip_mesh.size = Vector2(0.20, strip_len)
		var strip := MeshInstance3D.new()
		strip.name = "DockGlowStrip_" + hid
		strip.mesh = strip_mesh
		strip.material_override = strip_mat
		strip.position = Vector3(strip_x, corridor_y + 0.028, strip_z_mid)
		strip.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_harbor_markers_root.add_child(strip)

		# 柔和内侧光晕陪衬带（低一层 0.010 m 且单面禁写深度，零共面穿插）
		var halo_mat := _make_unshaded_mat(Color(0.36, 0.88, 0.78, 0.14), 5, false)
		halo_mat.cull_mode = BaseMaterial3D.CULL_BACK
		halo_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		var halo_mesh := PlaneMesh.new()
		halo_mesh.size = Vector2(0.56, strip_len)
		var halo := MeshInstance3D.new()
		halo.name = "DockGlowHalo_" + hid
		halo.mesh = halo_mesh
		halo.material_override = halo_mat
		halo.position = Vector3(strip_x + sign_x * 0.14, corridor_y + 0.018, strip_z_mid)
		halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_harbor_markers_root.add_child(halo)

		# 3. 营地悬浮古风牌标（Vector3(±21.6, 2.55, 0.0)）
		var idle_txt := "西营 · 点击派人" if is_west else "东营 · 点击派人"
		var lbl := Label3D.new()
		lbl.name = "CampBannerLabel_" + hid
		lbl.text = idle_txt
		lbl.font_size = 44
		lbl.pixel_size = 0.0115
		lbl.outline_size = 12
		lbl.modulate = Color(0.98, 0.92, 0.74, 0.94)
		lbl.outline_modulate = Color(0.06, 0.08, 0.10, 0.96)
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.no_depth_test = true
		lbl.render_priority = 12
		var lbl_base := Vector3(sign_x * 21.6, 2.55, strip_z_mid)
		lbl.position = lbl_base
		_harbor_markers_root.add_child(lbl)

		_camp_visuals_map[hid] = {
			"side": side,
			"strip": strip,
			"strip_mat": strip_mat,
			"halo": halo,
			"halo_mat": halo_mat,
			"label": lbl,
			"label_base_pos": lbl_base,
			"phase": float(idx) * 1.55,
			"idle_text": idle_txt,
			"cur_alpha": 0.38,
			"cur_scale": 1.0,
		}
		idx += 1


func _update_camp_guide_visuals(delta: float) -> void:
	for hid in _camp_visuals_map.keys():
		var info: Dictionary = _camp_visuals_map[hid]
		var is_selected := (mode == Mode.HARBOR_DISPATCH and selected_harbor_id == str(hid))
		var is_hovered := (_hovered_harbor_id == str(hid))
		var phase: float = float(info.get("phase", 0.0))

		var target_alpha := 0.38 + sin(_anim_time * 2.0 + phase) * 0.04
		var target_col := Color(0.38, 0.88, 0.78)
		var target_emit := 0.55
		var target_scale := 1.0
		var lbl_col := Color(0.98, 0.92, 0.74, 0.94)
		var desired_txt: String = str(info.get("idle_text", "点击派人"))

		if is_selected:
			var pulse := 0.5 + 0.5 * sin(_anim_time * 5.2 + phase)
			target_alpha = lerpf(0.84, 0.98, pulse)
			target_col = Color(0.46, 1.0, 0.84).lerp(Color(0.98, 0.92, 0.54), pulse * 0.38)
			target_emit = lerpf(1.35, 2.10, pulse)
			target_scale = 1.18 + pulse * 0.04
			lbl_col = Color(0.55, 1.0, 0.86, 1.0)
			desired_txt = "点击靠岸船只登船"
		elif is_hovered:
			target_alpha = 0.78
			target_col = Color(0.48, 0.96, 0.84)
			target_emit = 1.15
			target_scale = 1.12
			lbl_col = Color(0.72, 1.0, 0.88, 1.0)

		var k := clampf(delta * 10.0, 0.0, 1.0)
		var cur_a := lerpf(float(info.get("cur_alpha", 0.38)), target_alpha, k)
		var cur_s := lerpf(float(info.get("cur_scale", 1.0)), target_scale, k)
		info["cur_alpha"] = cur_a
		info["cur_scale"] = cur_s

		var strip_mat := info.get("strip_mat") as StandardMaterial3D
		if strip_mat != null:
			strip_mat.albedo_color = Color(target_col.r, target_col.g, target_col.b, cur_a)
			strip_mat.emission = target_col
			strip_mat.emission_energy_multiplier = target_emit

		var halo_mat := info.get("halo_mat") as StandardMaterial3D
		if halo_mat != null:
			halo_mat.albedo_color = Color(target_col.r, target_col.g, target_col.b, cur_a * 0.34)

		var lbl := info.get("label") as Label3D
		if is_instance_valid(lbl):
			if lbl.text != desired_txt:
				lbl.text = desired_txt
			lbl.modulate = lbl_col
			var base_p: Vector3 = info.get("label_base_pos", lbl.position)
			var bob := sin(_anim_time * 2.1 + phase) * 0.075
			lbl.position = base_p + Vector3(0.0, bob + (0.08 if is_selected else 0.0), 0.0)
			lbl.scale = Vector3.ONE * cur_s


func _clear_camp_dock_highlights() -> void:
	if _camp_dock_highlights_root != null and is_instance_valid(_camp_dock_highlights_root):
		for c in _camp_dock_highlights_root.get_children():
			c.queue_free()
	_camp_dock_rings.clear()


func _refresh_harbor_dispatch_visuals() -> void:
	## 选中营地后，高亮所有经由长廊/拼船连通可达的非敌方船只（优先靠岸直达船），方便玩家一眼识别登船目标
	_clear_camp_dock_highlights()
	if mode != Mode.HARBOR_DISPATCH or selected_harbor_id == "" or grid_manager == null or _camp_dock_highlights_root == null:
		return

	var dispatch_world := grid_manager.get_harbor_dispatch_world(selected_harbor_id)
	var from_cell := grid_manager.world_to_grid(dispatch_world)
	if not grid_manager.is_cell_walkable_for_crew(from_cell):
		from_cell = grid_manager.get_harbor_dispatch_cell(selected_harbor_id)

	var dock_boats: Array[Node3D] = grid_manager.get_corridor_dock_boats(selected_harbor_id)
	var candidates: Array[BoatEntity] = []
	for db in dock_boats:
		var be := db as BoatEntity
		if be != null and is_instance_valid(be) and not (be in candidates):
			candidates.append(be)
	for bn in grid_manager.get_all_boats():
		var be := bn as BoatEntity
		if be != null and is_instance_valid(be) and not (be in candidates):
			candidates.append(be)

	var tile_sz := grid_manager.cell_size * 0.90
	var idx := 0
	for boat in candidates:
		if boat.is_sinking:
			continue
		if boat.owner_state == BoatEntity.OwnerState.ENEMY or boat.owner_state == BoatEntity.OwnerState.CAPTIVE_COUNTDOWN:
			continue
		if boat.is_big_ship and (not boat.has_method("can_accept_more_ally_crew") or not bool(boat.call("can_accept_more_ally_crew"))):
			continue
		var occ := boat.get_occupied_cells()
		if occ.is_empty():
			continue
		var path := grid_manager.find_crew_path_to_any(from_cell, occ)
		if path.is_empty():
			continue

		# 在可达船只占格面铺柔和青绿高亮，并在船周绘制脉冲登船光圈
		for c in occ:
			var tile := MeshInstance3D.new()
			var plane := PlaneMesh.new()
			plane.size = Vector2(tile_sz, tile_sz)
			tile.mesh = plane
			tile.material_override = _mat_camp_dock_tile
			tile.position = grid_manager.grid_to_world(c, grid_manager.water_y + 0.16)
			tile.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_camp_dock_highlights_root.add_child(tile)

		var cell_sz := grid_manager.cell_size
		var box_w := float(boat.boat_width) * cell_sz - 0.06
		var box_l := float(boat.boat_length) * cell_sz - 0.06
		var ring := MeshInstance3D.new()
		var box_plane := PlaneMesh.new()
		box_plane.size = Vector2(box_w, box_l)
		ring.mesh = box_plane
		ring.material_override = _make_selection_mat(
			2,
			Color(0.36, 0.98, 0.86, 0.96),
			Color(0.96, 0.82, 0.34, 0.94),
			Vector2(box_w, box_l),
			8,
			20.0 if boat.is_big_ship else 24.0
		)
		var center_w := grid_manager.get_cells_center_world(occ, grid_manager.water_y + 0.19)
		ring.position = center_w
		ring.rotation.y = BoatEntity.facing_to_yaw(boat.facing)
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_camp_dock_highlights_root.add_child(ring)
		_camp_dock_rings.append({
			"node": ring,
			"base_scale": Vector3.ONE,
			"phase": float(idx) * 0.95,
		})
		idx += 1


# ─── 对外公开控制与测试接口 ───

func is_in_rotation_preview() -> bool:
	return mode == Mode.BOAT_CONTROL and is_instance_valid(selected_boat) and _rot_preview_steps != 0


func get_rotation_preview_state() -> Dictionary:
	return {
		"active": is_in_rotation_preview(),
		"pivot_mode": _rot_preview_pivot,
		"steps": _rot_preview_steps,
		"valid": _rot_preview_valid,
		"preview": _rot_preview_data,
	}


func select_boat_for_control(boat: BoatEntity, preview_bow: Vector2i = Vector2i(-999, -999)) -> bool:
	if not is_instance_valid(boat) or not boat.is_controllable_by_p2():
		return false
	clear_selection()
	selected_boat = boat
	selected_boat.set_selected_highlight(true)
	mode = Mode.BOAT_CONTROL
	_reset_rotation_preview()
	_refresh_boat_visuals()
	if preview_bow != Vector2i(-999, -999) and (preview_bow in _reachable_bows):
		_show_move_ghost_at_bow(preview_bow)
	_emit_hint()
	return true


func step_rotation_preview(wheel_dir: int) -> Dictionary:
	## 滚轮推进/回退虚拟旋转预览（wheel_dir = +1 前滚逆时针，-1 后滚顺时针）。
	## 严格遵循双枢轴可逆回退语义：
	## - 从原始态 (0) 前滚 -> 锁定船头（奇数船为中心），+1；
	## - 从原始态 (0) 后滚 -> 锁定船尾（奇数船为中心），-1；
	## - 偏离态下反向滚轮 -> 保持原枢轴逐步退回 0（取消旋转恢复移动态）；
	## - 归 0 后若继续反向滚 -> 才切换至另一端枢轴。
	if mode != Mode.BOAT_CONTROL or not is_instance_valid(selected_boat) or not selected_boat.is_controllable_by_p2():
		clear_selection()
		return get_rotation_preview_state()
	if selected_boat.is_busy():
		if not (selected_boat.get("_small_ram_target_big") != null):
			return get_rotation_preview_state()
	if wheel_dir == 0:
		return get_rotation_preview_state()

	var sgn := 1 if wheel_dir > 0 else -1
	if _rot_preview_steps == 0:
		var req_pivot := BoatEntity.PivotMode.BOW if sgn > 0 else BoatEntity.PivotMode.STERN
		_rot_preview_pivot = BoatEntity.resolve_pivot_mode_for_length(selected_boat.boat_length, req_pivot, selected_boat.boat_width)
		_rot_preview_steps = sgn
	else:
		_rot_preview_steps += sgn
		if (_rot_preview_steps % 4) == 0:
			_rot_preview_steps = 0
			_rot_preview_pivot = BoatEntity.PivotMode.NONE

	_refresh_boat_visuals()
	if _rot_preview_steps != 0:
		if _rot_preview_valid:
			_play_sfx_at("p2_rotate_click", selected_boat.global_position, 0.0, 1.0)
		else:
			_play_sfx_at("p2_invalid", selected_boat.global_position, 0.0, 1.0)
	else:
		_play_sfx_at("p2_rotate_click", selected_boat.global_position, -1.0, 0.94)
	_emit_hint()
	return get_rotation_preview_state()


func confirm_rotation_preview() -> bool:
	## 当处于旋转虚影态（_rot_preview_steps != 0）时，左键确认执行旋转
	if not is_in_rotation_preview():
		return false
	if selected_boat.is_busy():
		return false
	_recompute_rotation_preview_validity()
	if not _rot_preview_valid:
		_play_sfx_at("p2_invalid", selected_boat.global_position)
		selection_hint_changed.emit("旋转目标格被阻挡！可继续滚轮调整或反向滚回取消")
		return false

	var pmode := _rot_preview_pivot
	var steps := _rot_preview_steps
	var ok := selected_boat.command_rotate_around_pivot(pmode, steps)
	if ok:
		var boat_pos := selected_boat.global_position
		_reset_rotation_preview()
		_play_sfx_at("p2_rotate_click", boat_pos, 0.5, 1.08)
		boat_commanded.emit(selected_boat, "rotate")
		_refresh_boat_visuals()
		_emit_hint()
	else:
		_play_sfx_at("p2_invalid", selected_boat.global_position)
	return ok


func clear_selection() -> void:
	if is_instance_valid(selected_boat):
		selected_boat.set_selected_highlight(false)
	if is_instance_valid(selected_crew):
		selected_crew.set_selected(false)
	for cu in selected_crews:
		if is_instance_valid(cu):
			cu.set_selected(false)
	selected_crews.clear()
	selected_big_slots.clear()
	_clear_big_slot_markers()
	if watergate_ctrl:
		watergate_ctrl.set_selected_highlight(false)
	for hid in _harbor_ring_map.keys():
		(_harbor_ring_map[hid] as MeshInstance3D).visible = false

	selected_harbor_id = ""
	selected_boat = null
	selected_crew = null
	mode = Mode.IDLE
	_reachable_bows.clear()
	_reset_rotation_preview()
	_clear_highlight_tiles()
	_clear_camp_dock_highlights()
	if _ghost_root:
		_ghost_root.visible = false
	if _pivot_marker_mesh:
		_pivot_marker_mesh.visible = false
	if _path_preview_mesh:
		_path_preview_mesh.visible = false
	if _path_target_ring:
		_path_target_ring.visible = false
	if _box_rect:
		_box_rect.visible = false
	_is_left_down = false
	_is_dragging_box = false
	_emit_hint()


func _reset_rotation_preview() -> void:
	_rot_preview_pivot = BoatEntity.PivotMode.NONE
	_rot_preview_steps = 0
	_rot_preview_valid = false
	_rot_preview_data = {}


func _on_grid_changed() -> void:
	## 网格或阻断船只发生变化时，立即实时刷新高亮路线与旋转虚影合法性！
	if mode == Mode.BOAT_CONTROL:
		if not is_instance_valid(selected_boat) or not selected_boat.is_controllable_by_p2():
			clear_selection()
		else:
			_refresh_boat_visuals()
			if _rot_preview_steps == 0 and get_viewport():
				_update_move_hover_ghost(get_viewport().get_mouse_position())
			_emit_hint()
	elif mode == Mode.HARBOR_DISPATCH:
		if selected_harbor_id == "":
			clear_selection()
		else:
			_refresh_harbor_dispatch_visuals()
			if get_viewport():
				_update_crew_path_preview(get_viewport().get_mouse_position())
	elif mode == Mode.BOAT_CREW_TRANSFER:
		if not is_instance_valid(selected_boat) or not selected_boat.is_controllable_by_p2():
			clear_selection()
		elif get_viewport():
			var vp := get_viewport()
			var mpos := vp.get_mouse_position()
			if vp.get_visible_rect().has_point(mpos):
				_update_crew_path_preview(mpos)
	elif mode == Mode.CREW_REDIRECT:
		var alive_crews: Array[CrewUnit] = []
		for cu in selected_crews:
			if is_instance_valid(cu) and cu.is_selectable_by_p2():
				alive_crews.append(cu)
		selected_crews = alive_crews
		selected_crew = selected_crews[0] if not selected_crews.is_empty() else null
		var valid_slots: Array[Dictionary] = []
		for sl in selected_big_slots:
			var raw_b = sl.get("boat")
			if is_instance_valid(raw_b):
				valid_slots.append(sl)
		selected_big_slots = valid_slots
		_refresh_big_slot_markers()
		if selected_crews.is_empty() and selected_big_slots.is_empty():
			clear_selection()
		elif get_viewport():
			var vp := get_viewport()
			var mpos := vp.get_mouse_position()
			if vp.get_visible_rect().has_point(mpos):
				_update_crew_path_preview(mpos)


# ─── 输入处理（左键单击/拖拽框选、左键确认移动、滚轮双枢轴虚影旋转、右键取消/子操作） ───

func _unhandled_input(event: InputEvent) -> void:
	if not enabled or grid_manager == null:
		return
	if _resolve_camera() == null:
		return

	if event is InputEventMouseMotion:
		handle_pointer_motion((event as InputEventMouseMotion).position)
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				handle_pointer_left_down(mb.position)
				get_viewport().set_input_as_handled()
			else:
				if handle_pointer_left_up(mb.position):
					get_viewport().set_input_as_handled()
			return
		if not mb.pressed:
			return
		match mb.button_index:
			MOUSE_BUTTON_RIGHT:
				handle_pointer_right_click(mb.position)
				get_viewport().set_input_as_handled()
			MOUSE_BUTTON_WHEEL_UP:
				if mode == Mode.BOAT_CONTROL and is_instance_valid(selected_boat):
					step_rotation_preview(1)
					get_viewport().set_input_as_handled()
			MOUSE_BUTTON_WHEEL_DOWN:
				if mode == Mode.BOAT_CONTROL and is_instance_valid(selected_boat):
					step_rotation_preview(-1)
					get_viewport().set_input_as_handled()


# ─── 多端统一指针接口（供鼠标、手机触屏与掌机手柄光标共用） ───

func is_boat_control_active() -> bool:
	return mode == Mode.BOAT_CONTROL and is_instance_valid(selected_boat)


func handle_pointer_motion(mpos: Vector2) -> void:
	if not enabled or grid_manager == null or _resolve_camera() == null:
		return
	if _is_left_down:
		_hovered_harbor_id = ""
		_drag_cur_pos = mpos
		if not _is_dragging_box and _drag_start_pos.distance_to(_drag_cur_pos) >= DRAG_THRESHOLD_PX:
			_is_dragging_box = true
		if _is_dragging_box and _box_rect:
			var r := _make_drag_rect()
			_box_rect.position = r.position
			_box_rect.size = r.size
			_box_rect.visible = true
	else:
		var hover_world := _raycast_water_plane(mpos)
		var hover_cell := grid_manager.world_to_grid(hover_world)
		_hovered_harbor_id = _pick_harbor_at_screen(mpos, hover_world, hover_cell)
		if mode == Mode.BOAT_CONTROL and _rot_preview_steps == 0:
			_update_move_hover_ghost(mpos)
		elif mode == Mode.CREW_REDIRECT or mode == Mode.HARBOR_DISPATCH or mode == Mode.BOAT_CREW_TRANSFER:
			_update_crew_path_preview(mpos)


func handle_pointer_left_down(screen_pos: Vector2) -> void:
	if not enabled or grid_manager == null or _resolve_camera() == null:
		return
	_is_left_down = true
	_is_dragging_box = false
	_drag_start_pos = screen_pos
	_drag_cur_pos = screen_pos


func handle_pointer_left_up(screen_pos: Vector2) -> bool:
	if not _is_left_down:
		return false
	_is_left_down = false
	if _box_rect:
		_box_rect.visible = false
	if not enabled or grid_manager == null or _resolve_camera() == null:
		_is_dragging_box = false
		return false
	if _is_dragging_box:
		_is_dragging_box = false
		_finish_box_select(_make_drag_rect())
	else:
		_handle_left_click(screen_pos)
	return true


func cancel_pointer_drag() -> void:
	_is_left_down = false
	_is_dragging_box = false
	if _box_rect:
		_box_rect.visible = false


func handle_pointer_right_click(screen_pos: Vector2) -> void:
	if not enabled or grid_manager == null or _resolve_camera() == null:
		return
	cancel_pointer_drag()
	_handle_right_click(screen_pos)


func _make_drag_rect() -> Rect2:
	var p0 := Vector2(minf(_drag_start_pos.x, _drag_cur_pos.x), minf(_drag_start_pos.y, _drag_cur_pos.y))
	var sz := Vector2(absf(_drag_cur_pos.x - _drag_start_pos.x), absf(_drag_cur_pos.y - _drag_start_pos.y))
	return Rect2(p0, sz)


func _finish_box_select(rect: Rect2) -> void:
	## 红警式左键框选：只选中小人（含正在掌舵的真实小人 + 大船实际位置落在框内的桨位/掌舵位），不选船；确认移动时才脱离控船
	var cam := _resolve_camera()
	if cam == null:
		return
	var found_crews: Array[CrewUnit] = []
	for n in get_tree().get_nodes_in_group("crew_units"):
		if not is_instance_valid(n) or not (n is CrewUnit):
			continue
		var cu := n as CrewUnit
		if not cu.is_selectable_by_p2():
			continue
		var sp := cam.unproject_position(cu.global_position + Vector3(0.0, 0.55, 0.0))
		if rect.has_point(sp):
			found_crews.append(cu)

	var found_slots: Array[Dictionary] = []
	for bn in get_tree().get_nodes_in_group("big_ships"):
		if not is_instance_valid(bn) or not bn.has_method("get_selectable_big_ship_slots"):
			continue
		var slots: Array = bn.call("get_selectable_big_ship_slots")
		for sl in slots:
			var wp: Vector3 = sl["world_pos"]
			var sp := cam.unproject_position(wp + Vector3(0.0, 0.45, 0.0))
			if rect.has_point(sp):
				found_slots.append(sl)

	if found_crews.is_empty() and found_slots.is_empty():
		clear_selection()
		return

	clear_selection()
	selected_crews = found_crews
	selected_big_slots = found_slots
	for cu in selected_crews:
		cu.set_selected(true)
		_ack_crew_hop(cu)
	_refresh_big_slot_markers()
	selected_crew = selected_crews[0] if not selected_crews.is_empty() else null
	mode = Mode.CREW_REDIRECT
	var sfx_pos := selected_crew.global_position if is_instance_valid(selected_crew) else (selected_big_slots[0]["world_pos"] as Vector3)
	_play_sfx_at("p2_select_boat", sfx_pos, 0.0, 1.18)
	if get_viewport():
		_update_crew_path_preview(get_viewport().get_mouse_position())
	_emit_hint()


func _handle_left_click(screen_pos: Vector2) -> void:
	var hit_world := _raycast_water_plane(screen_pos)
	var hit_cell := grid_manager.world_to_grid(hit_world)

	# 1. 派人 / 出舱转移 / 改道确认
	if mode == Mode.HARBOR_DISPATCH:
		_confirm_harbor_dispatch(hit_world, hit_cell, screen_pos)
		return
	if mode == Mode.BOAT_CREW_TRANSFER:
		_confirm_boat_crew_transfer(hit_world, hit_cell, screen_pos)
		return
	if mode == Mode.CREW_REDIRECT:
		_confirm_crew_redirect(hit_world, hit_cell)
		return

	# 2. 控船态：虚影不一致时，下一次左键统一为“确认旋转”而非移动！
	if mode == Mode.BOAT_CONTROL and is_instance_valid(selected_boat):
		if _rot_preview_steps != 0:
			confirm_rotation_preview()
			return

		# 虚影与原船一致 -> 先检查是否点选了可撞击的大船（支持直接点击大船 3D 船体或所在格）
		if not selected_boat.is_big_ship and not _rammable_big_ships.is_empty():
			var clicked_boat := _raycast_boat_hull(screen_pos)
			if clicked_boat == null:
				clicked_boat = grid_manager.get_boat_at_cell(hit_cell) as BoatEntity
			if clicked_boat != null and clicked_boat.is_big_ship:
				for rinfo in _rammable_big_ships:
					if rinfo.get("big_ship") == clicked_boat:
						if selected_boat.command_ram_big_ship(clicked_boat, rinfo["stop_bow"] as Vector2i, int(rinfo["hit_side"])):
							var ram_world := _compute_ram_marker_world(clicked_boat, rinfo)
							_play_sfx_at("p2_order_ram", ram_world)
							CombatVFXFactory.spawn_p2_command_marker(_vfx_parent(), ram_world, "ram")
							boat_commanded.emit(selected_boat, "ram_big_ship")
							_refresh_boat_visuals()
						else:
							_play_sfx_at("p2_invalid", clicked_boat.global_position)
						return

		# 正常点击绿色可到达格确认轴向移动
		var chosen_bow := _match_reachable_bow_for_cell(hit_cell)
		if chosen_bow != Vector2i(-999, -999):
			if selected_boat.command_sail_to_bow(chosen_bow, false, false):
				var target_world := grid_manager.grid_to_world(chosen_bow, grid_manager.water_y)
				_play_sfx_at("p2_order_sail", target_world)
				CombatVFXFactory.spawn_p2_command_marker(_vfx_parent(), target_world, "sail")
				boat_commanded.emit(selected_boat, "sail")
				_refresh_boat_visuals()
			else:
				_play_sfx_at("p2_invalid", hit_world)
			return

		var clicked_same := _raycast_boat_hull(screen_pos)
		if clicked_same == null:
			clicked_same = grid_manager.get_boat_at_cell(hit_cell) as BoatEntity
		if clicked_same == selected_boat:
			return

	# 3. 通用选中优先级（2026-12-02 优化）：
	#    ① 优先 3D 船体射线命中可控己方船体（彻底解决甲板站满小人时点不到船的问题；选船上小人用左键拖拽框选或选船后右键）
	#    ② 其次单点非可控船上/岸台上的小人
	#    ③ 最后港湾小本营
	var boat := _raycast_boat_hull(screen_pos)
	if boat == null:
		boat = grid_manager.get_boat_at_cell(hit_cell) as BoatEntity
	if boat != null and boat.is_controllable_by_p2():
		if mode == Mode.BOAT_CONTROL and selected_boat == boat:
			return
		clear_selection()
		selected_boat = boat
		selected_boat.set_selected_highlight(true)
		mode = Mode.BOAT_CONTROL
		_reset_rotation_preview()
		_refresh_boat_visuals()
		_update_move_hover_ghost(screen_pos)
		_play_sfx_at("p2_select_boat", boat.global_position)
		_emit_hint()
		return

	var crew := _pick_crew_near_world(hit_world, 0.95)
	if crew != null and crew.is_selectable_by_p2():
		if mode == Mode.CREW_REDIRECT and selected_crews.size() == 1 and selected_crews[0] == crew:
			return
		clear_selection()
		selected_crews = [crew]
		selected_crew = crew
		crew.set_selected(true)
		mode = Mode.CREW_REDIRECT
		_play_sfx_at("p2_select_boat", crew.global_position, 0.0, 1.18)
		_ack_crew_hop(crew)
		_update_crew_path_preview(screen_pos)
		_emit_hint()
		return

	if boat != null:
		_play_sfx_at("p2_invalid", boat.global_position)
		return

	# 2026-12-01 新规则：北水闸永远常开，取消控闸选中；未点中可控船或船手时高容错判定居中营地（长廊/兵站大门/悬浮牌标）
	var harbor_id := _pick_harbor_at_screen(screen_pos, hit_world, hit_cell)
	if harbor_id != "":
		if mode == Mode.HARBOR_DISPATCH and selected_harbor_id == harbor_id:
			return
		_select_harbor_for_dispatch(harbor_id, screen_pos)
		return

	if mode == Mode.BOAT_CONTROL:
		_play_sfx_at("p2_invalid", hit_world)


func _handle_right_click(screen_pos: Vector2 = Vector2(-99999.0, -99999.0)) -> void:
	if mode == Mode.BOAT_CONTROL and _rot_preview_steps != 0:
		# 处于旋转虚影态时，右键快捷取消预览并回到移动态
		_reset_rotation_preview()
		_refresh_boat_visuals()
		_play_sfx("ui_click", -3.0, 1.0)
		_emit_hint()
		return

	if screen_pos.x > -90000.0 and screen_pos.y > -90000.0 and grid_manager != null:
		var boat := _raycast_boat_hull(screen_pos)
		if boat == null:
			var hit_world := _raycast_water_plane(screen_pos)
			var hit_cell := grid_manager.world_to_grid(hit_world)
			boat = grid_manager.get_boat_at_cell(hit_cell) as BoatEntity
		if boat != null and not boat.is_big_ship and boat.is_controllable_by_p2():
			var xfer_crew := boat.pick_crew_for_transfer()
			if xfer_crew != null:
				clear_selection()
				selected_boat = boat
				selected_boat.set_selected_highlight(true)
				mode = Mode.BOAT_CREW_TRANSFER
				_play_sfx_at("p2_select_boat", selected_boat.global_position, 0.0, 1.18)
				_ack_crew_hop(xfer_crew)
				_emit_hint()
				_update_crew_path_preview(screen_pos)
				return

	if mode == Mode.WATERGATE_CONTROL:
		if watergate_ctrl and not watergate_ctrl.is_destroyed:
			watergate_ctrl.toggle_gate()
			_emit_hint()
			return

	if mode != Mode.IDLE:
		_play_sfx("ui_click", -3.0, 1.0)
	clear_selection()


# ─── 船手派发、出舱接力与改道 ───

func _select_harbor_for_dispatch(harbor_id: String, screen_pos: Vector2 = Vector2.ZERO) -> void:
	clear_selection()
	selected_harbor_id = harbor_id
	mode = Mode.HARBOR_DISPATCH
	if _harbor_ring_map.has(harbor_id):
		(_harbor_ring_map[harbor_id] as MeshInstance3D).visible = true
	_refresh_harbor_dispatch_visuals()
	if screen_pos != Vector2.ZERO:
		_update_crew_path_preview(screen_pos)
	elif get_viewport():
		_update_crew_path_preview(get_viewport().get_mouse_position())
	_play_sfx_at("p2_select_boat", grid_manager.get_harbor_dispatch_world(harbor_id), -1.0, 1.06)
	_emit_hint()


func _confirm_harbor_dispatch(hit_world: Vector3, hit_cell: Vector2i, screen_pos: Vector2 = Vector2.ZERO) -> void:
	if selected_harbor_id == "":
		clear_selection()
		return
	var target_boat: BoatEntity = _raycast_boat_hull(screen_pos) if screen_pos != Vector2.ZERO else null
	if target_boat == null:
		target_boat = grid_manager.get_boat_at_cell(hit_cell) as BoatEntity

	# 未点到船但点中了另一座水军营地 -> 顺滑切换选中该营地
	if target_boat == null:
		var other_harbor := _pick_harbor_at_screen(screen_pos, hit_world, hit_cell) if screen_pos != Vector2.ZERO else _pick_harbor_at(hit_world, hit_cell)
		if other_harbor != "" and other_harbor != selected_harbor_id:
			_select_harbor_for_dispatch(other_harbor, screen_pos)
			return

	var dest_cell := hit_cell
	var crew_target_boat: BoatEntity = null
	if target_boat != null and not target_boat.is_big_ship:
		crew_target_boat = target_boat
		if not (dest_cell in target_boat.get_occupied_cells()):
			dest_cell = target_boat.get_anchor_cell()

	var spawn_world := grid_manager.get_harbor_dispatch_world(selected_harbor_id)
	var crew := _spawn_crew_unit(spawn_world, crew_target_boat, dest_cell)
	var target_world := _resolve_crew_target_world(dest_cell, crew_target_boat)
	_play_sfx_at("p2_order_crew", target_world)
	CombatVFXFactory.spawn_p2_command_marker(_vfx_parent(), target_world, "crew")
	_ack_crew_hop(crew)
	crew_dispatched.emit(crew)
	clear_selection()


func _confirm_boat_crew_transfer(_hit_world: Vector3, hit_cell: Vector2i, screen_pos: Vector2 = Vector2(-1.0, -1.0)) -> void:
	if not is_instance_valid(selected_boat) or not selected_boat.is_controllable_by_p2():
		clear_selection()
		return
	var target_boat: BoatEntity = _raycast_boat_hull(screen_pos) if screen_pos.x >= 0.0 and screen_pos.y >= 0.0 else null
	if target_boat == null:
		target_boat = grid_manager.get_boat_at_cell(hit_cell) as BoatEntity
	if target_boat == selected_boat:
		_play_sfx_at("p2_invalid", selected_boat.global_position)
		clear_selection()
		return
	var dest_cell := hit_cell
	if target_boat != null and not target_boat.is_big_ship:
		if not (dest_cell in target_boat.get_occupied_cells()):
			dest_cell = target_boat.get_anchor_cell()
	# 严格保持我方船手总数恒定：直接调度原船上现有的真实 CrewUnit（严禁凭空 _spawn_crew_unit 复制新人！）
	var existing_crew := selected_boat.pick_crew_for_transfer() as CrewUnit
	if existing_crew != null:
		if target_boat != null and not target_boat.is_big_ship:
			existing_crew.set_destination_boat(target_boat)
		else:
			existing_crew.set_destination_cell(dest_cell)
		var target_world := _resolve_crew_target_world(dest_cell, target_boat)
		_play_sfx_at("p2_order_crew", target_world)
		CombatVFXFactory.spawn_p2_command_marker(_vfx_parent(), target_world, "crew")
		_ack_crew_hop(existing_crew)
		crew_dispatched.emit(existing_crew)
	else:
		_play_sfx_at("p2_invalid", selected_boat.global_position)
	clear_selection()


func _confirm_crew_redirect(_hit_world: Vector3, hit_cell: Vector2i) -> void:
	var valid_crews: Array[CrewUnit] = []
	for cu in selected_crews:
		if is_instance_valid(cu) and cu.is_selectable_by_p2():
			valid_crews.append(cu)
	var valid_slots: Array[Dictionary] = []
	for sl in selected_big_slots:
		var raw_b = sl.get("boat")
		if is_instance_valid(raw_b):
			valid_slots.append(sl)
	if valid_crews.is_empty() and valid_slots.is_empty():
		clear_selection()
		return

	var total := valid_crews.size() + valid_slots.size()
	var idx := 0
	var dispatched_any := false
	for cu in valid_crews:
		var off := _compute_sub_cell_offset(idx, total)
		cu.set_destination_cell(hit_cell, off)
		_ack_crew_hop(cu)
		dispatched_any = true
		idx += 1

	for sl in valid_slots:
		var b := sl["boat"] as BoatEntity
		var stype := str(sl.get("slot_type", "oar"))
		var sidx := int(sl.get("slot_index", -1))
		if b != null and b.withdraw_specific_slot(stype, sidx):
			var spawn_p := b.get_hatch_outer_world(grid_manager.grid_to_world(hit_cell, grid_manager.deck_y))
			spawn_p.y = grid_manager.deck_y
			var off := _compute_sub_cell_offset(idx, total)
			var crew := _spawn_crew_unit(spawn_p, null, hit_cell)
			crew.sub_cell_offset = off
			_ack_crew_hop(crew)
			crew_dispatched.emit(crew)
			dispatched_any = true
			idx += 1

	var target_boat := grid_manager.get_boat_at_cell(hit_cell) as BoatEntity
	var target_world := _resolve_crew_target_world(hit_cell, target_boat)
	if dispatched_any:
		_play_sfx_at("p2_order_crew", target_world)
		CombatVFXFactory.spawn_p2_command_marker(_vfx_parent(), target_world, "crew")
	else:
		_play_sfx_at("p2_invalid", target_world)
	clear_selection()


func _compute_sub_cell_offset(index: int, total: int) -> Vector3:
	if total <= 1:
		return Vector3.ZERO
	var ang := float(index) * (TAU / float(total))
	return Vector3(cos(ang) * 0.36, 0.0, sin(ang) * 0.36)


func _update_crew_path_preview(screen_pos: Vector2) -> void:
	## 实时同步绘制所有选中船手（含营地派人与大船槽位）到鼠标悬停船/格的 A* 路线轨迹指示器
	if _path_preview_mesh == null or _path_preview_imm == null or grid_manager == null:
		return
	var hit_world := _raycast_water_plane(screen_pos)
	var hit_cell := grid_manager.world_to_grid(hit_world)
	var hover_boat := _raycast_boat_hull(screen_pos)
	if hover_boat == null:
		hover_boat = grid_manager.get_boat_at_cell(hit_cell) as BoatEntity

	var goal_cells: Array[Vector2i] = []
	if hover_boat != null and not hover_boat.is_sinking and (mode == Mode.HARBOR_DISPATCH or mode == Mode.BOAT_CREW_TRANSFER):
		for oc in hover_boat.get_occupied_cells():
			goal_cells.append(oc as Vector2i)
	if goal_cells.is_empty():
		goal_cells.append(hit_cell)

	var origins: Array[Vector3] = []
	if mode == Mode.CREW_REDIRECT:
		for cu in selected_crews:
			if is_instance_valid(cu) and cu.is_selectable_by_p2():
				origins.append(cu.global_position)
		for sl in selected_big_slots:
			var raw_b = sl.get("boat")
			if is_instance_valid(raw_b):
				var b := raw_b as BoatEntity
				if b != null:
					origins.append(b.get_hatch_outer_world(hit_world))
	elif mode == Mode.HARBOR_DISPATCH and selected_harbor_id != "":
		origins.append(grid_manager.get_harbor_dispatch_world(selected_harbor_id))
	elif mode == Mode.BOAT_CREW_TRANSFER and is_instance_valid(selected_boat):
		origins.append(selected_boat.get_hatch_outer_world(hit_world) if selected_boat.is_big_ship else selected_boat.global_position)

	if origins.is_empty():
		_path_preview_mesh.visible = false
		if _path_target_ring:
			_path_target_ring.visible = false
		return

	_path_preview_imm.clear_surfaces()
	var any_valid := false
	var final_ring_cell := hit_cell
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	for ori in origins:
		var from_c := grid_manager.world_to_grid(ori)
		if not grid_manager.is_cell_walkable_for_crew(from_c) and mode == Mode.HARBOR_DISPATCH and selected_harbor_id != "":
			from_c = grid_manager.get_harbor_dispatch_cell(selected_harbor_id)
		var res := grid_manager.find_best_reachable_crew_path(from_c, goal_cells)
		var path: Array[Vector2i] = []
		for pc in res.get("path", []):
			path.append(pc as Vector2i)
		var reached := bool(res.get("reached", false))
		var col := Color(0.32, 1.0, 0.78, 0.96)
		var prev_p := Vector3(ori.x, ori.y + 0.28, ori.z)
		if path.size() >= 2:
			for i in range(1, path.size()):
				var wp := grid_manager.grid_to_world(path[i], grid_manager.get_walkable_surface_y(path[i]) + 0.28)
				cols.append(col)
				verts.append(prev_p)
				cols.append(col)
				verts.append(wp)
				# 轻微偏移第二根平行高亮线，让远距低斜角视角下路线更清晰易读
				var off_y := Vector3(0.0, 0.05, 0.0)
				var col_hi := Color(0.82, 1.0, 0.88, 0.78)
				cols.append(col_hi)
				verts.append(prev_p + off_y)
				cols.append(col_hi)
				verts.append(wp + off_y)
				prev_p = wp
		if reached:
			any_valid = true
			if not path.is_empty():
				final_ring_cell = path[path.size() - 1]
		else:
			var col_bad := Color(1.0, 0.36, 0.24, 0.85)
			var bad_cell := goal_cells[0]
			var p1 := grid_manager.grid_to_world(bad_cell, grid_manager.water_y + 0.35)
			cols.append(col_bad)
			verts.append(prev_p)
			cols.append(col_bad)
			verts.append(p1)
			final_ring_cell = bad_cell
	if verts.size() >= 2:
		_path_preview_imm.surface_begin(Mesh.PRIMITIVE_LINES)
		for vi in range(verts.size()):
			_path_preview_imm.surface_set_color(cols[vi])
			_path_preview_imm.surface_add_vertex(verts[vi])
		_path_preview_imm.surface_end()
		_path_preview_mesh.visible = true
	else:
		_path_preview_mesh.visible = false

	if _path_target_ring:
		var ty := grid_manager.get_walkable_surface_y(final_ring_cell) + 0.08
		_path_target_ring.global_position = grid_manager.grid_to_world(final_ring_cell, ty)
		var prim_col := Color(0.88, 0.72, 0.30, 0.96) if any_valid else Color(1.0, 0.34, 0.22, 0.96)
		var sec_col := Color(0.32, 0.96, 0.80, 0.95) if any_valid else Color(1.0, 0.62, 0.28, 0.94)
		var rmat := _path_target_ring.material_override as ShaderMaterial
		if rmat:
			rmat.set_shader_parameter("primary_color", prim_col)
			rmat.set_shader_parameter("secondary_color", sec_col)
		if _path_target_tri:
			var tmat := _path_target_tri.material_override as ShaderMaterial
			if tmat:
				tmat.set_shader_parameter("primary_color", Color(0.96, 0.80, 0.30, 0.98) if any_valid else prim_col)
				tmat.set_shader_parameter("secondary_color", sec_col)
		_path_target_ring.visible = true


func _clear_big_slot_markers() -> void:
	if _big_slot_markers_root != null and is_instance_valid(_big_slot_markers_root):
		for c in _big_slot_markers_root.get_children():
			c.queue_free()
	_big_slot_markers.clear()


func _refresh_big_slot_markers() -> void:
	_clear_big_slot_markers()
	if _big_slot_markers_root == null or not is_instance_valid(_big_slot_markers_root) or selected_big_slots.is_empty():
		return
	for sl in selected_big_slots:
		var boat := sl.get("boat") as BoatEntity
		if not is_instance_valid(boat):
			continue
		var wp: Vector3 = sl.get("world_pos", boat.global_position)
		var marker_root := Node3D.new()
		marker_root.position = wp

		var box_mi := MeshInstance3D.new()
		var box_plane := PlaneMesh.new()
		box_plane.size = Vector2(0.90, 0.90)
		box_mi.mesh = box_plane
		box_mi.position = Vector3(0.0, 0.055, 0.0)
		box_mi.material_override = _make_selection_mat(
			0,
			Color(0.88, 0.72, 0.30, 0.96),
			Color(0.32, 0.88, 0.84, 0.92),
			Vector2(0.90, 0.90),
			9,
			24.0
		)
		box_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		marker_root.add_child(box_mi)

		var tri_mi := MeshInstance3D.new()
		var tri_q := QuadMesh.new()
		tri_q.size = Vector2(0.36, 0.36)
		tri_mi.mesh = tri_q
		tri_mi.position = Vector3(0.0, 1.25, 0.0)
		tri_mi.rotation_degrees = Vector3(-22.0, 0.0, 0.0)
		tri_mi.material_override = _make_selection_mat(
			1,
			Color(0.96, 0.80, 0.30, 0.98),
			Color(0.36, 0.94, 0.88, 0.95),
			Vector2(0.36, 0.36),
			12,
			32.0
		)
		tri_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		marker_root.add_child(tri_mi)

		_big_slot_markers_root.add_child(marker_root)
		_big_slot_markers.append({
			"root": marker_root,
			"boat": boat,
			"slot_type": str(sl.get("slot_type", "oar")),
			"slot_index": int(sl.get("slot_index", -1)),
		})


func _spawn_crew_unit(spawn_world: Vector3, target_boat: BoatEntity, target_cell: Vector2i) -> CrewUnit:
	_crew_seq_id += 1
	var crew := CrewUnit.new()
	crew.name = "CrewUnit_%d" % _crew_seq_id
	crew_parent.add_child(crew)
	crew.setup(grid_manager, balance, spawn_world, target_boat, target_cell)
	return crew


# ─── 高亮格与移动/旋转虚影统一刷新 ───

func _clear_highlight_tiles() -> void:
	if _highlight_root:
		for c in _highlight_root.get_children():
			c.queue_free()
	_ram_attack_labels.clear()


func _recompute_rotation_preview_validity() -> void:
	if not is_instance_valid(selected_boat) or grid_manager == null or _rot_preview_steps == 0:
		_rot_preview_valid = false
		_rot_preview_data = {}
		return
	var res := grid_manager.can_rotate_boat_pose(selected_boat, _rot_preview_pivot, _rot_preview_steps, false)
	_rot_preview_valid = bool(res.get("ok", false))
	_rot_preview_data = res.get("preview", {})


func _refresh_boat_visuals() -> void:
	_clear_highlight_tiles()
	_reachable_bows.clear()
	if not is_instance_valid(selected_boat) or grid_manager == null:
		if _ghost_root:
			_ghost_root.visible = false
		if _pivot_marker_mesh:
			_pivot_marker_mesh.visible = false
		return

	# 正在航行或旋转中：暂时隐藏预览，待到达触发 grid_changed 后自动立刻点亮新路线
	if selected_boat.is_busy():
		if _ghost_root:
			_ghost_root.visible = false
		if _pivot_marker_mesh:
			_pivot_marker_mesh.visible = false
		return

	# 分支 A：处于双枢轴旋转虚影态（_rot_preview_steps != 0）
	if _rot_preview_steps != 0:
		_recompute_rotation_preview_validity()
		var cells: Array[Vector2i] = _rot_preview_data.get("cells", [])
		var pivot_cell: Vector2i = _rot_preview_data.get("pivot_cell", selected_boat.bow_cell)
		var yaw: float = float(_rot_preview_data.get("yaw", selected_boat.rotation.y))

		var tile_mat := _mat_tile_rot_valid if _rot_preview_valid else _mat_tile_rot_blocked
		var tile_sz := grid_manager.cell_size * 0.90
		for c in cells:
			_spawn_highlight_tile(c, tile_sz, tile_mat)

		if _ghost_root and _ghost_body_mesh:
			_sync_ghost_mesh_length(selected_boat.boat_length, selected_boat.boat_width)
			_ghost_body_mesh.material_override = _mat_ghost_valid if _rot_preview_valid else _mat_ghost_blocked
			_ghost_root.global_position = grid_manager.get_cells_center_world(cells, grid_manager.water_y + 0.36)
			_ghost_root.rotation.y = yaw
			_ghost_root.visible = true

		if _pivot_marker_mesh:
			if bool(_rot_preview_data.get("use_center_pivot", false)):
				_pivot_marker_mesh.global_position = grid_manager.get_cells_center_world(selected_boat.get_occupied_cells(), grid_manager.water_y + 0.56)
			else:
				_pivot_marker_mesh.global_position = grid_manager.grid_to_world(pivot_cell, grid_manager.water_y + 0.56)
			_pivot_marker_mesh.visible = true
		return

	# 分支 B：正常轴向移动态（_rot_preview_steps == 0）
	if _pivot_marker_mesh:
		_pivot_marker_mesh.visible = false

	_reachable_bows = grid_manager.get_axis_reachable_bows(selected_boat, false)
	_rammable_big_ships.clear()
	var unique_cells: Dictionary = {}
	var red_warn_cells: Dictionary = {}
	for rb in _reachable_bows:
		for c in BoatEntity.compute_cells_from_pose(rb, selected_boat.facing, selected_boat.boat_length, selected_boat.boat_width):
			unique_cells[c] = true
			if selected_boat.is_big_ship:
				var occ := grid_manager.get_boat_at_cell(c)
				if occ != null and occ != selected_boat:
					red_warn_cells[c] = true

	var tile_sz := grid_manager.cell_size * 0.90
	for cell_key in unique_cells.keys():
		var ck := cell_key as Vector2i
		var mat := _mat_tile_rot_blocked if red_warn_cells.has(ck) else _mat_tile_green
		_spawn_highlight_tile(ck, tile_sz, mat)

	# 若选中的是小船，高亮路径上可主动冲撞的大船（显示红色高亮 + 攻击图标标识）
	if not selected_boat.is_big_ship:
		_rammable_big_ships = grid_manager.get_small_boat_rammable_big_ships(selected_boat)
		for rinfo in _rammable_big_ships:
			var raw_b = rinfo.get("big_ship")
			if not is_instance_valid(raw_b):
				continue
			var bship := raw_b as BoatEntity
			if bship == null:
				continue
			for bc in bship.get_occupied_cells():
				_spawn_highlight_tile(bc, tile_sz, _mat_tile_rot_blocked)
			var atk_lbl := Label3D.new()
			var side_i := int(rinfo.get("hit_side", 0))
			atk_lbl.text = "⚔ 撞击侧面\n(-1耐久)" if side_i != 0 else "⚔ 撞击\n(-1耐久)"
			atk_lbl.font_size = 40
			atk_lbl.outline_size = 10
			atk_lbl.modulate = Color(1.0, 0.32, 0.22, 1.0)
			atk_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			atk_lbl.no_depth_test = true
			atk_lbl.position = bship.global_position + Vector3(0.0, 2.25, 0.0)
			_highlight_root.add_child(atk_lbl)
			_ram_attack_labels.append(atk_lbl)

	if _ghost_root:
		_ghost_root.visible = false


func _spawn_highlight_tile(cell: Vector2i, tile_sz: float, mat: StandardMaterial3D) -> void:
	var mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(tile_sz, tile_sz)
	mi.mesh = plane
	mi.material_override = mat
	mi.position = grid_manager.grid_to_world(cell, grid_manager.water_y + 0.16)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_highlight_root.add_child(mi)


func _sync_ghost_mesh_length(boat_len: int, boat_w: int = 1) -> void:
	if _ghost_body_mesh == null:
		return
	var cell_sz := grid_manager.cell_size if grid_manager else 2.5
	var target_len := maxf(float(boat_len) * cell_sz - 0.48, 1.8)
	var target_w := maxf(float(boat_w) * cell_sz - (1.10 if boat_w >= 2 else 0.54), 1.8)
	var bm := _ghost_body_mesh.mesh as BoxMesh
	if bm and (absf(bm.size.z - target_len) > 0.05 or absf(bm.size.x - target_w) > 0.05):
		bm.size = Vector3(target_w, 0.46, target_len)
	if _ghost_bow_arrow:
		_ghost_bow_arrow.position = Vector3(0.0, 0.30, -target_len * 0.5 + 0.48)


func _show_move_ghost_at_bow(target_bow: Vector2i) -> void:
	if not is_instance_valid(selected_boat) or _ghost_root == null or _ghost_body_mesh == null:
		return
	_sync_ghost_mesh_length(selected_boat.boat_length, selected_boat.boat_width)
	var cells := BoatEntity.compute_cells_from_pose(target_bow, selected_boat.facing, selected_boat.boat_length, selected_boat.boat_width)
	_ghost_body_mesh.material_override = _mat_ghost_valid
	_ghost_root.global_position = grid_manager.get_cells_center_world(cells, grid_manager.water_y + 0.36)
	_ghost_root.rotation.y = BoatEntity.facing_to_yaw(selected_boat.facing)
	_ghost_root.visible = true


func _update_move_hover_ghost(screen_pos: Vector2) -> void:
	if mode != Mode.BOAT_CONTROL or _rot_preview_steps != 0 or not is_instance_valid(selected_boat) or selected_boat.is_busy():
		return
	var hit_world := _raycast_water_plane(screen_pos)
	var hit_cell := grid_manager.world_to_grid(hit_world)
	var matched := _match_reachable_bow_for_cell(hit_cell)
	if matched != Vector2i(-999, -999):
		_show_move_ghost_at_bow(matched)
	elif _ghost_root:
		_ghost_root.visible = false


func _match_reachable_bow_for_cell(cell: Vector2i) -> Vector2i:
	if not is_instance_valid(selected_boat) or _reachable_bows.is_empty():
		return Vector2i(-999, -999)
	# 1. 优先精确匹配目标船头格
	if cell in _reachable_bows:
		return cell
	# 2. 否则匹配覆盖该格且离当前船最远（拖曳更符合直觉）的可达目标船头格
	var cur_bow := selected_boat.bow_cell
	var best_bow := Vector2i(-999, -999)
	var best_dist := -1
	for rb in _reachable_bows:
		var cells := BoatEntity.compute_cells_from_pose(rb, selected_boat.facing, selected_boat.boat_length, selected_boat.boat_width)
		if cell in cells:
			var d := absi(rb.x - cur_bow.x) + absi(rb.y - cur_bow.y)
			if d > best_dist:
				best_dist = d
				best_bow = rb
	return best_bow


# ─── 射线与拾取辅助 ───

func _resolve_camera() -> Camera3D:
	if is_instance_valid(camera):
		return camera
	if get_viewport():
		camera = get_viewport().get_camera_3d()
	return camera


func _raycast_boat_hull(screen_pos: Vector2) -> BoatEntity:
	## 3D 物理射线直接检测 Layer 2（船体/甲板碰撞层），点击船体任意位置均可精准命中所属 BoatEntity
	var cam := _resolve_camera()
	if cam == null or not is_inside_tree():
		return null
	var space := get_world_3d().direct_space_state
	if space == null:
		return null
	var ray_from := cam.project_ray_origin(screen_pos)
	var ray_to := ray_from + cam.project_ray_normal(screen_pos) * 420.0
	var params := PhysicsRayQueryParameters3D.create(ray_from, ray_to, 2)
	params.collide_with_areas = false
	params.collide_with_bodies = true
	var res := space.intersect_ray(params)
	if res.is_empty():
		return null
	var node: Node = res.get("collider", null) as Node
	while node != null:
		if node is BoatEntity:
			return node as BoatEntity
		node = node.get_parent()
	return null


func _raycast_water_plane(screen_pos: Vector2) -> Vector3:
	var target_y := grid_manager.water_y + 0.25 if grid_manager else 0.25
	return _raycast_plane_at_y(screen_pos, target_y)


func _raycast_plane_at_y(screen_pos: Vector2, target_y: float) -> Vector3:
	var cam := _resolve_camera()
	if cam == null:
		return Vector3.ZERO
	var ray_origin := cam.project_ray_origin(screen_pos)
	var ray_dir := cam.project_ray_normal(screen_pos)
	if absf(ray_dir.y) < 0.0001:
		return Vector3(ray_origin.x, target_y, ray_origin.z)
	var t := (target_y - ray_origin.y) / ray_dir.y
	if t < 0.0:
		return Vector3.ZERO
	return ray_origin + ray_dir * t


func _pick_crew_near_world(world_pos: Vector3, radius: float) -> CrewUnit:
	var best: CrewUnit = null
	var best_d := radius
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


func _is_point_in_camp_zone(world_pos: Vector3, side: String) -> bool:
	if world_pos.z < -10.0 or world_pos.z > 10.0:
		return false
	if side == "west":
		return world_pos.x >= -29.0 and world_pos.x <= -20.0
	return world_pos.x >= 20.0 and world_pos.x <= 29.0


func _pick_harbor_at_screen(screen_pos: Vector2, hit_world: Vector3, hit_cell: Vector2i) -> String:
	## 居中双营地高容错拾取：
	## 1. 直接点中长廊格（col = -1 / 16, rows 4..11）或兵站大门建筑区域（西 X∈[-29,-20] / 东 X∈[+20,+29], Z∈[-10,+10]）；
	## 2. 兼容长廊高度平面（Y=0.52）与兵站建筑立面高度平面（Y=1.8）斜角点击；
	## 3. 兼容点击营地悬浮古风牌标（屏幕投影 76px 容错）。
	var direct := _pick_harbor_at(hit_world, hit_cell)
	if direct != "":
		return direct

	if grid_manager == null:
		return ""
	var p_corr := _raycast_plane_at_y(screen_pos, grid_manager.get_corridor_y())
	var direct_corr := _pick_harbor_at(p_corr, grid_manager.world_to_grid(p_corr))
	if direct_corr != "":
		return direct_corr

	var p_gate := _raycast_plane_at_y(screen_pos, 1.80)
	for hid in grid_manager.get_all_harbor_ids():
		var h: Dictionary = grid_manager.harbor_definitions.get(hid, {})
		var side := str(h.get("side", "west"))
		if _is_point_in_camp_zone(p_gate, side):
			return hid

	var cam := _resolve_camera()
	if cam != null:
		for hid in _camp_visuals_map.keys():
			var info: Dictionary = _camp_visuals_map[hid]
			var lbl := info.get("label") as Label3D
			if is_instance_valid(lbl) and not cam.is_position_behind(lbl.global_position):
				var sp := cam.unproject_position(lbl.global_position)
				if absf(screen_pos.x - sp.x) <= 84.0 and absf(screen_pos.y - sp.y) <= 34.0:
					return str(hid)
	return ""


func _pick_harbor_at(hit_world: Vector3, hit_cell: Vector2i) -> String:
	var h := grid_manager.get_harbor_at_cell(hit_cell)
	if h != "":
		return h
	for hid in grid_manager.get_all_harbor_ids():
		var bank_cells := grid_manager.get_harbor_bank_cells(hid)
		if hit_cell in bank_cells:
			return hid
		var hdef: Dictionary = grid_manager.harbor_definitions.get(hid, {})
		var side := str(hdef.get("side", "west"))
		if _is_point_in_camp_zone(hit_world, side):
			return hid
		var dp := grid_manager.get_harbor_dispatch_world(hid)
		if Vector2(dp.x - hit_world.x, dp.z - hit_world.z).length() <= 3.0:
			return hid
	return ""


func _emit_hint() -> void:
	match mode:
		Mode.IDLE:
			selection_hint_changed.emit("P2 水军后勤：左键点选己方船 / 左右水军营地 / 跑路船手（选小船可点击红标大船主动冲撞）")
		Mode.HARBOR_DISPATCH:
			var camp_name := "西岸水军营地" if selected_harbor_id == "camp_west" else ("东岸水军营地" if selected_harbor_id == "camp_east" else selected_harbor_id)
			selection_hint_changed.emit("已选 [%s]：左键点击青绿高亮靠岸船/连通船派水手登船 | 右键取消" % camp_name)
		Mode.BOAT_CONTROL:
			if _rot_preview_steps != 0:
				var p_name := "中心格"
				if _rot_preview_pivot == BoatEntity.PivotMode.BOW:
					p_name = "船头"
				elif _rot_preview_pivot == BoatEntity.PivotMode.STERN:
					p_name = "船尾"
				var state_str := "左键确认旋转" if _rot_preview_valid else "目标格受阻(不可转)"
				selection_hint_changed.emit("旋转虚影 [轴心:%s]：%s | 反向滚轮退回原位 | 右键取消" % [p_name, state_str])
			else:
				selection_hint_changed.emit("已选己方船：左键点击绿格航行 | 前滚绕船头逆转 / 后滚绕船尾顺转 | 右键派船手")
		Mode.BOAT_CREW_TRANSFER:
			selection_hint_changed.emit("已选该船船手：左键点击目标无主船接力出舱（原船变无主）| 右键取消")
		Mode.CREW_REDIRECT:
			selection_hint_changed.emit("已选跑路船手：左键点击新目标格/无主船即时改道 | 右键取消")
		Mode.WATERGATE_CONTROL:
			var st := "开启" if (watergate_ctrl and watergate_ctrl.is_open) else "关闭"
			selection_hint_changed.emit("已选北水闸（当前%s）：右键开关水闸（关门可夹伤敌兵）| 左键点别处切换" % st)


func _vfx_parent() -> Node:
	if is_instance_valid(crew_parent) and crew_parent.is_inside_tree():
		return crew_parent
	if get_parent() != null and get_parent().is_inside_tree():
		return get_parent()
	return self


func _ack_crew_hop(crew: Node) -> void:
	if is_instance_valid(crew) and crew.has_method("play_order_ack_hop"):
		crew.call("play_order_ack_hop")


func _resolve_crew_target_world(hit_cell: Vector2i, target_boat: BoatEntity = null) -> Vector3:
	if grid_manager == null:
		return Vector3.ZERO
	var ty := grid_manager.get_walkable_surface_y(hit_cell)
	if is_instance_valid(target_boat) and target_boat.has_method("get_current_deck_y"):
		ty = float(target_boat.call("get_current_deck_y"))
	return grid_manager.grid_to_world(hit_cell, ty)


func _compute_ram_marker_world(big_ship: BoatEntity, rinfo: Dictionary) -> Vector3:
	if not is_instance_valid(big_ship):
		return Vector3.ZERO
	var water_y := grid_manager.water_y if grid_manager else 0.0
	var hit_side := int(rinfo.get("hit_side", 0))
	if hit_side != 0:
		var ref_world := grid_manager.grid_to_world(rinfo.get("ram_bow", big_ship.bow_cell) as Vector2i, water_y) if grid_manager else big_ship.global_position
		var local_ref := big_ship.to_local(ref_world)
		var side_local := Vector3(float(hit_side) * 2.05, 0.0, clampf(local_ref.z, -3.2, 3.2))
		var wp := big_ship.to_global(side_local)
		wp.y = water_y
		return wp
	if grid_manager and rinfo.has("ram_bow"):
		return grid_manager.grid_to_world(rinfo["ram_bow"] as Vector2i, water_y)
	return Vector3(big_ship.global_position.x, water_y, big_ship.global_position.z)


func _play_sfx(event_id: String, vol_db: float = 0.0, pitch_mul: float = 1.0) -> void:
	if not is_inside_tree():
		return
	var am := get_node_or_null("/root/AudioManager")
	if am and am.has_method("play_sfx"):
		am.call("play_sfx", event_id, vol_db, pitch_mul)


func _play_sfx_at(event_id: String, world_pos: Vector3, vol_db: float = 0.0, pitch_mul: float = 1.0) -> void:
	if not is_inside_tree():
		return
	var am := get_node_or_null("/root/AudioManager")
	if am == null:
		return
	if am.has_method("play_sfx_at"):
		am.call("play_sfx_at", event_id, world_pos, vol_db, pitch_mul)
	elif am.has_method("play_sfx"):
		am.call("play_sfx", event_id, vol_db, pitch_mul)
