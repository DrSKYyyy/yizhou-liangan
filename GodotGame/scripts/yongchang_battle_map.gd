@tool
extends Node3D
## 《一舟两岸》永昌堡内部主战场控制器（编辑期 + 运行期同步生效）
## 所有地图建筑、驳岸、堡墙、码头、突堤、水门、远景与地标均在场景节点树中静态摆放；
## 本脚本仅负责：HD-2D 微像素法线/光影氛围控制、水闸与渡船呼吸微动、预览相机与未来玩法网格接口。

@export_enum("江南午后", "暮色残阳", "永昌寒夜") var mood_index: int = 0:
	set(value):
		mood_index = clampi(value, 0, MOOD_KEYS.size() - 1)
		if _suppress_mood_setter:
			return
		if is_inside_tree():
			_apply_mood(MOOD_KEYS[mood_index])

@export var show_grid_guides: bool = false:
	set(value):
		show_grid_guides = value
		if is_inside_tree() and _grid_guides:
			_grid_guides.visible = show_grid_guides

@export_group("完整对局总装配置")
@export var enable_battle_match: bool = true
@export var gameplay_balance: GameplayBalance

# ─── 方案 A 永昌堡主战场网格基准参数（16×16 无岛开阔大河道版，单格 = 2.50 m） ───
const GRID_COLS: int = 16
const GRID_ROWS: int = 16
const CELL_SIZE: float = 2.5
const GRID_ORIGIN := Vector3(-20.0, 0.0, -20.0)
const WATER_Y: float = 0.0
const DECK_Y: float = 0.48
const CORRIDOR_Y: float = 0.52
const PIER_TOP_Y: float = 0.65
const BANK_Y: float = 1.45

# 上游刷怪缓冲水域（北水闸以北 2 行，供敌船生成并驶向闸门）
const UPSTREAM_ROW_START: int = -3
const UPSTREAM_ROW_END: int = -2

# 北水闸咽喉（row = -1，正中宽 6 格：col 5..10，两侧严密封闭）
const WATERGATE_ROW: int = -1
const WATERGATE_COLS: Array[int] = [5, 6, 7, 8, 9, 10]

# 默认取消中心岛（河道全贯通；场景保留默认隐藏的 OptionalCentralPier 供对照）
const CENTRAL_PIER_CELLS: Array[Vector2i] = []

# 左右居中 2 座水军营地 + Y=0.52m 青石长廊（保留 HARBOR_DEFINITIONS 常量名兼容外部读取）
const HARBOR_DEFINITIONS := {
	"camp_west": {
		"name": "西岸水军营地",
		"side": "west",
		"is_corridor": true,
		"bank_col": -1,
		"col_start": -1, "col_end": -1,
		"row_start": 4, "row_end": 11,
		"dispatch_pos": Vector3(-21.5, CORRIDOR_Y, 0.0),
		"initial_ferry_cells": [Vector2i(0, 7), Vector2i(1, 7)],
		"initial_ferry_bow": Vector2i(1, 7),
		"initial_ferry_facing": Vector2i(1, 0),
	},
	"camp_east": {
		"name": "东岸水军营地",
		"side": "east",
		"is_corridor": true,
		"bank_col": 16,
		"col_start": 16, "col_end": 16,
		"row_start": 4, "row_end": 11,
		"dispatch_pos": Vector3(21.5, CORRIDOR_Y, 0.0),
		"initial_ferry_cells": [Vector2i(15, 7), Vector2i(14, 7)],
		"initial_ferry_bow": Vector2i(14, 7),
		"initial_ferry_facing": Vector2i(-1, 0),
	},
}

# 下边缘居民区防线与全宽 40.0m 出水退场口
const DEFENSE_LINE_ROW: int = 16
const DEFENSE_LINE_Z: float = 20.0

# 兼容旧引用别名（指向江心石墩固定阻挡格）
const CATCH_SPUR_CELLS: Array[Vector2i] = CENTRAL_PIER_CELLS

const MOOD_KEYS := ["day", "dusk", "night"]

const NORMAL_DIR := "res://assets/textures/normals/"
const NORMAL_KEYS := [
	"px_stone_wall_a", "px_stone_wall_b", "px_stone_wall_c",
	"px_stone_cap", "px_stone_base_wet", "px_stone_pave",
	"px_stone_fort", "px_stone_fort_trim", "px_mortar_core",
	"px_gate_wood_light", "px_gate_wood", "px_gate_iron",
	"px_roof_tile", "px_wood_pillar", "px_rope_hemp", "px_plaster_warm",
]

const MOODS := {
	"day": {
		"label": "江南午后",
		"sun_color": Color(1.0, 0.91, 0.74),
		"sun_energy": 2.75,
		"sun_rot": Vector3(-36.0, -40.0, 0.0),
		"fill_color": Color(0.48, 0.70, 0.96),
		"fill_energy": 0.34,
		"ambient_color": Color(0.24, 0.36, 0.54),
		"ambient_energy": 0.26,
		"sky_top": Color(0.24, 0.44, 0.72),
		"sky_horizon": Color(0.86, 0.82, 0.74),
		"fog_color": Color(0.64, 0.76, 0.80),
		"fog_density": 0.0032,
		"exposure": 1.08,
		"glow_threshold": 0.88,
		"glow_intensity": 0.95,
		"glow_bloom": 0.14,
		"water_shallow": Color(0.14, 0.42, 0.39),
		"water_deep": Color(0.024, 0.115, 0.155),
		"water_sky": Color(0.58, 0.78, 0.88),
		"water_sparkle": Color(1.0, 0.95, 0.80),
		"water_sparkle_str": 0.72,
		"water_caustics": 0.36,
		"ray_color": Color(1.0, 0.92, 0.72),
		"ray_intensity": 0.24,
		"lantern_light": 2.35,
		"lantern_glow": 3.4,
		"mote_color": Color(1.0, 0.92, 0.70),
		"vig_intensity": 0.40,
		"vig_color": Color(0.03, 0.05, 0.07),
		"shadow_tint": Color(0.14, 0.26, 0.44),
		"highlight_tint": Color(1.0, 0.95, 0.84),
		"split_str": 0.16,
	},
	"dusk": {
		"label": "暮色残阳",
		"sun_color": Color(1.0, 0.64, 0.34),
		"sun_energy": 2.95,
		"sun_rot": Vector3(-23.0, -54.0, 0.0),
		"fill_color": Color(0.38, 0.44, 0.80),
		"fill_energy": 0.28,
		"ambient_color": Color(0.20, 0.22, 0.44),
		"ambient_energy": 0.24,
		"sky_top": Color(0.20, 0.24, 0.50),
		"sky_horizon": Color(0.96, 0.58, 0.36),
		"fog_color": Color(0.68, 0.48, 0.44),
		"fog_density": 0.0044,
		"exposure": 1.07,
		"glow_threshold": 0.82,
		"glow_intensity": 1.12,
		"glow_bloom": 0.18,
		"water_shallow": Color(0.14, 0.30, 0.32),
		"water_deep": Color(0.028, 0.072, 0.135),
		"water_sky": Color(0.88, 0.58, 0.44),
		"water_sparkle": Color(1.0, 0.78, 0.48),
		"water_sparkle_str": 0.84,
		"water_caustics": 0.26,
		"ray_color": Color(1.0, 0.70, 0.38),
		"ray_intensity": 0.34,
		"lantern_light": 4.5,
		"lantern_glow": 5.6,
		"mote_color": Color(1.0, 0.78, 0.44),
		"vig_intensity": 0.48,
		"vig_color": Color(0.05, 0.03, 0.06),
		"shadow_tint": Color(0.20, 0.20, 0.44),
		"highlight_tint": Color(1.0, 0.84, 0.62),
		"split_str": 0.20,
	},
	"night": {
		"label": "永昌寒夜",
		"sun_color": Color(0.42, 0.64, 1.0),
		"sun_energy": 0.98,
		"sun_rot": Vector3(-42.0, 32.0, 0.0),
		"fill_color": Color(0.18, 0.32, 0.58),
		"fill_energy": 0.26,
		"ambient_color": Color(0.10, 0.20, 0.40),
		"ambient_energy": 0.36,
		"sky_top": Color(0.03, 0.06, 0.16),
		"sky_horizon": Color(0.10, 0.20, 0.38),
		"fog_color": Color(0.09, 0.17, 0.34),
		"fog_density": 0.0052,
		"exposure": 1.08,
		"glow_threshold": 0.76,
		"glow_intensity": 1.26,
		"glow_bloom": 0.22,
		"water_shallow": Color(0.06, 0.17, 0.28),
		"water_deep": Color(0.010, 0.042, 0.105),
		"water_sky": Color(0.28, 0.46, 0.76),
		"water_sparkle": Color(0.76, 0.90, 1.0),
		"water_sparkle_str": 0.48,
		"water_caustics": 0.16,
		"ray_color": Color(0.50, 0.74, 1.0),
		"ray_intensity": 0.08,
		"lantern_light": 6.6,
		"lantern_glow": 7.6,
		"mote_color": Color(0.86, 0.94, 1.0),
		"vig_intensity": 0.54,
		"vig_color": Color(0.01, 0.02, 0.07),
		"shadow_tint": Color(0.08, 0.18, 0.40),
		"highlight_tint": Color(0.96, 0.92, 0.86),
		"split_str": 0.16,
	},
}

const PRESETS := [
	{
		"name": "16×16 低斜角透视实战（17.5°/22°）",
		"target": Vector3(0.0, 0.7, -2.1),
		"yaw": 0.0,
		"pitch": 22.0,
		"dist": 90.0,
		"fov": 17.5,
	},
	{
		"name": "主河道中游特写",
		"target": Vector3(0.0, 0.7, 0.0),
		"yaw": -14.0,
		"pitch": 35.0,
		"dist": 36.0,
		"fov": 28.0,
	},
	{
		"name": "北水闸咽喉与厚顶城墙",
		"target": Vector3(0.0, 1.8, -21.25),
		"yaw": 0.0,
		"pitch": 30.0,
		"dist": 36.0,
		"fov": 28.0,
	},
	{
		"name": "西南港湾小本营与亮灯民居门",
		"target": Vector3(-22.5, 1.2, 8.75),
		"yaw": 24.0,
		"pitch": 32.0,
		"dist": 24.0,
		"fov": 28.0,
	},
]

# 方案 A 弹性微跟随配置（12% 安全限幅，保证顶边城墙 0 露外、4 港湾常驻屏内）
const SOFT_LEAD_STRENGTH: float = 0.12
const SOFT_LEAD_MAX_X: float = 2.6
const SOFT_LEAD_MAX_Z: float = 2.0

@onready var _world_env: WorldEnvironment = get_node_or_null("HD2DWorldEnvironment")
@onready var _sun: DirectionalLight3D = get_node_or_null("Lighting/WarmSunLight")
@onready var _fill_light: DirectionalLight3D = get_node_or_null("Lighting/SkyFillLight")
@onready var _camera: Camera3D = get_node_or_null("BattleCamera")
@onready var _post_rect: ColorRect = get_node_or_null("HD2DPostProcess/PostRect")
@onready var _hud_layer: CanvasLayer = get_node_or_null("DebugHUD")
@onready var _hud_label: Label = get_node_or_null("DebugHUD/Panel/InfoLabel")
@onready var _stage_root: Node3D = get_node_or_null("Stage")
@onready var _water_node: MeshInstance3D = get_node_or_null("Stage/WaterAndRiverbed/HD2DRiverWater")
@onready var _god_rays_root: Node3D = get_node_or_null("AtmosphereFX/GodRays")
@onready var _motes_node: Node3D = get_node_or_null("AtmosphereFX/FloatingMotes")
@onready var _lanterns_root: Node3D = get_node_or_null("AtmosphereFX/Lanterns")
@onready var _grid_guides: Node3D = get_node_or_null("GameplayInterface/GridSubtleGuides")
@onready var _tanghe_actor: Node3D = get_node_or_null("Stage/ScaleReferenceUnits/TangHe_Actor")
@onready var _impact_ctrl: CanvasLayer = get_node_or_null("ImpactFrameOverlay")

var _normal_cache: Dictionary = {}
var _lantern_lights: Array[OmniLight3D] = []
var _lantern_base_energy: float = 1.15
var _lantern_glow_mat: StandardMaterial3D = null
var _manual_mood_override: bool = false
var _suppress_mood_setter: bool = false
var _match_time_progress: float = 0.0
var _applied_time_progress: float = -1.0
var _last_sky_update_progress: float = -1.0
var _static_batch_root: Node3D = null
var _current_spark_emit: float = 1.9
var _watergate_leaf: Node3D
var _winch_drums: Array[Node3D] = []
var _ref_ferries: Array[Node3D] = []
var _time: float = 0.0
var _phys_time: float = 0.0
var _control_tanghe: bool = true
var _capture_mode: bool = false
var _last_actor_status: String = ""
var _on_bank_height: bool = true
var _show_hitbox_debug: bool = false

var _gate_y_closed: float = -0.35
var _gate_y_half: float = 1.55
var _gate_y_open: float = 2.85
var _gate_target_y: float = 1.55

var _cam_target := Vector3(0.0, 0.5, -2.0)
var _cam_yaw_deg: float = 0.0
var _cam_pitch_deg: float = 44.0
var _cam_distance: float = 82.0
var _cam_fov: float = 32.0
var _rmb_dragging: bool = false
var _mmb_dragging: bool = false
var _dof_on: bool = true
var _fog_on: bool = true
var _match_manager: BattleMatchManager = null
var _battle_match_active: bool = false
var _free_cam_debug: bool = false
var _match_cam_pitch_deg: float = 22.0
var _match_cam_fov: float = 17.5
var _match_cam_distance: float = 91.0
var _match_cam_target_z: float = -2.1
var _portrait_layout_active: bool = false
var _compat_render_mode: bool = false
var _web_lite_mode: bool = false
var _web_lite_fx_tick: int = 0

# ─── 活态水乡微缩动态细节（仅运行期生效，零改动 .tscn） ───
const WATER_BASE_FLOW_SPEED: float = 0.24
const WATER_SURGE_FLOW_SPEED: float = 0.58
const WATER_BASE_WAVE_AMP: float = 0.010
const WATER_SURGE_WAVE_AMP: float = 0.022
const DEFENSE_FLASH_DURATION: float = 0.90

var _living_fx_root: Node3D = null
var _living_rng := RandomNumberGenerator.new()
var _brazier_spark_mats: Array[StandardMaterial3D] = []
var _sway_entries: Array[Dictionary] = []       # {node, base_rot, phase, amp_rad, speed, kind}
var _buoy_entries: Array[Dictionary] = []       # {node, base_y, base_rot, phase, meshes}
var _buoy_flash_overlay_mat: StandardMaterial3D = null
var _buoy_flash_applied: bool = false
var _defense_flash_timer: float = 0.0

var _drifting_leaves: Node3D = null
var _watergate_foam_emitters: Array[Node3D] = []
var _current_surge_target: float = 0.0
var _current_surge: float = 0.0
var _last_written_water_surge: float = -1.0

var _fish_ripple_timer: float = 14.0
var _bird_flyby_timer: float = 32.0
var _active_bird_flocks: Array[Dictionary] = [] # {root, birds, start_pos, end_pos, elapsed, duration, mat}
var _fallback_ripple_shader: Shader = null
var _bird_wing_mesh_l: ArrayMesh = null
var _bird_wing_mesh_r: ArrayMesh = null


func _ready() -> void:
	_web_lite_mode = (not Engine.is_editor_hint()) and OS.has_feature("web")
	if not _web_lite_mode:
		_load_normal_cache()
	if _stage_root:
		_configure_architecture_materials(_stage_root)
	_collect_dynamic_refs()
	if _grid_guides:
		_grid_guides.visible = show_grid_guides
	# 河道水面波形/波光/焦散/岸边白沫均在片元着色器逐像素计算，降至 24×24（1,152 面），直省 5 万+ 三角面！
	if not Engine.is_editor_hint() and _water_node != null and _water_node.mesh is PlaneMesh:
		var wm_plane := (_water_node.mesh as PlaneMesh).duplicate() as PlaneMesh
		wm_plane.subdivide_width = 24
		wm_plane.subdivide_depth = 24
		_water_node.mesh = wm_plane
	_apply_platform_render_fallback()
	_apply_mood(MOOD_KEYS[mood_index])

	if Engine.is_editor_hint():
		return

	_build_static_architecture_batches()
	_setup_living_diorama_fx()
	if _web_lite_mode:
		call_deferred("_prewarm_web_shaders_and_assets")

	# 相机在 _process 中追踪插值后的主角坐标，关闭相机自身物理插值防止双插值回弹
	if _camera:
		_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF

	var args := OS.get_cmdline_user_args()
	var is_legacy_capture := ("--capture-battle-map" in args) or ("--capture-pixel-verify" in args) or ("--capture-vfx-verify" in args)
	var is_match_cli := ("--smoke-test-match" in args) or ("--capture-match-verify" in args) or ("--capture-pause-verify" in args)
	_capture_mode = is_legacy_capture or is_match_cli

	if enable_battle_match and not is_legacy_capture:
		_battle_match_active = true
		_free_cam_debug = false
		_hide_training_dummies()
		if _hud_layer:
			_hud_layer.visible = false
		_apply_preset(0)
		set_tanghe_control_mode(true)
		_match_manager = BattleMatchManager.new()
		_match_manager.name = "BattleMatchManager"
		add_child(_match_manager)
		_match_manager.setup(self, _tanghe_actor, _camera, gameplay_balance)
	elif _tanghe_actor and not _capture_mode:
		set_tanghe_control_mode(true)
		_cam_target = _tanghe_actor.global_position + Vector3(0.0, 0.75, 0.0)
		_cam_yaw_deg = 0.0
		_cam_pitch_deg = 31.0
		_cam_distance = 13.5
		_cam_fov = 30.0
		_apply_camera_transform()
	else:
		set_tanghe_control_mode(false)
		_apply_preset(0)
	if not _capture_mode:
		var am := get_node_or_null("/root/AudioManager")
		if am and am.has_method("start_river_ambience"):
			am.call("start_river_ambience", -2.5)
		if am and am.has_method("start_battle_bgm"):
			am.call("start_battle_bgm", -3.0, 1.8)
	_refresh_hud()

	if "--capture-battle-map" in args:
		call_deferred("_run_battle_capture")
	elif "--capture-vfx-verify" in args:
		call_deferred("_run_vfx_verify_capture")
	elif "--smoke-test-match" in args:
		call_deferred("_run_match_smoke_test")
	elif "--capture-match-verify" in args:
		call_deferred("_run_match_verify_capture")
	elif "--capture-pause-verify" in args:
		call_deferred("_run_pause_verify_capture")


func _hide_training_dummies() -> void:
	## 对局模式下隐藏演武测试靶，避免与真实敌兵 EnemyRaider 混淆（非对局模式或 VFX 核验时不受影响）
	var refs := get_node_or_null("Stage/ScaleReferenceUnits")
	if refs:
		for c in refs.get_children():
			if c.name.begins_with("TrainingDummy") and c is Node3D:
				(c as Node3D).visible = false
				if c.is_in_group("combat_enemies"):
					c.remove_from_group("combat_enemies")
				c.set_process(false)
				c.set_physics_process(false)
				_disable_node_colliders(c)


func _disable_node_colliders(node: Node) -> void:
	if node is CollisionShape3D:
		(node as CollisionShape3D).disabled = true
	for ch in node.get_children():
		_disable_node_colliders(ch)


func set_tanghe_control_mode(enabled: bool) -> void:
	_control_tanghe = enabled and (_tanghe_actor != null)
	if _tanghe_actor:
		_tanghe_actor.set("player_controlled", _control_tanghe)
	_refresh_hud()


func activate_battle_match_from_menu(
	on_return_cb: Callable = Callable(),
	shared_story: StoryAndTutorialOverlay = null,
	skip_intro: bool = true
) -> void:
	## 主菜单原地激活对局：零场景重加载、零二次静态合批、秒进实战！
	_battle_match_active = true
	_free_cam_debug = false
	set_process_unhandled_input(true)
	set_process_input(true)
	_hide_training_dummies()
	if _hud_layer:
		_hud_layer.visible = false
	_apply_preset(0)
	set_tanghe_control_mode(true)

	if _match_manager == null or not is_instance_valid(_match_manager):
		_match_manager = BattleMatchManager.new()
		_match_manager.name = "BattleMatchManager"
		_match_manager.external_story_overlay = shared_story
		_match_manager.return_to_menu_callback = on_return_cb
		add_child(_match_manager)
		_match_manager.setup(self, _tanghe_actor, _camera, gameplay_balance, skip_intro)
	else:
		_match_manager.external_story_overlay = shared_story
		_match_manager.return_to_menu_callback = on_return_cb
		_match_manager.reactivate_from_menu()


func deactivate_battle_match_to_menu() -> void:
	_battle_match_active = false
	_free_cam_debug = false
	if _match_manager != null and is_instance_valid(_match_manager):
		_match_manager.deactivate_for_menu()
	set_tanghe_control_mode(false)
	set_process_unhandled_input(false)
	set_process_input(false)
	if _hud_layer:
		_hud_layer.visible = false
	_apply_preset(0)


# ─── 玩法接入公共接口（供后续棋盘/水流/船只管理器直接调用） ───

func grid_to_world(col: int, row: int, height_y: float = WATER_Y) -> Vector3:
	return Vector3(
		GRID_ORIGIN.x + (float(col) + 0.5) * CELL_SIZE,
		height_y,
		GRID_ORIGIN.z + (float(row) + 0.5) * CELL_SIZE
	)


func world_to_grid(world_pos: Vector3) -> Vector2i:
	var col := int(floor((world_pos.x - GRID_ORIGIN.x) / CELL_SIZE))
	var row := int(floor((world_pos.z - GRID_ORIGIN.z) / CELL_SIZE))
	return Vector2i(col, row)


func is_in_grid(col: int, row: int) -> bool:
	return col >= 0 and col < GRID_COLS and row >= 0 and row < GRID_ROWS


func is_in_main_river(col: int, row: int) -> bool:
	return is_in_grid(col, row)


func is_in_upstream_zone(col: int, row: int) -> bool:
	return col >= 0 and col < GRID_COLS and row >= UPSTREAM_ROW_START and row <= UPSTREAM_ROW_END


func is_watergate_cell(col: int, row: int) -> bool:
	return row == WATERGATE_ROW and (col in WATERGATE_COLS)


func is_central_pier_cell(col: int, row: int) -> bool:
	return Vector2i(col, row) in CENTRAL_PIER_CELLS


func get_harbor_at_cell(col: int, row: int) -> String:
	for hid in HARBOR_DEFINITIONS.keys():
		var h: Dictionary = HARBOR_DEFINITIONS[hid]
		if col >= int(h["col_start"]) and col <= int(h["col_end"]) and row >= int(h["row_start"]) and row <= int(h["row_end"]):
			return hid
	return ""


func is_in_harbor(col: int, row: int) -> bool:
	return get_harbor_at_cell(col, row) != ""


func is_cell_fixed_obstacle(col: int, row: int) -> bool:
	if is_central_pier_cell(col, row):
		return true
	if row == WATERGATE_ROW and not (col in WATERGATE_COLS):
		return true
	return false


func is_navigable_water_cell(col: int, row: int, gate_open: bool = true) -> bool:
	if is_central_pier_cell(col, row):
		return false
	if is_in_main_river(col, row):
		return true
	if is_in_upstream_zone(col, row):
		return true
	if is_watergate_cell(col, row):
		return gate_open
	return false


func is_past_defense_line(world_pos: Vector3) -> bool:
	return world_pos.z >= DEFENSE_LINE_Z


func get_harbor_dispatch_pos(harbor_id: String) -> Vector3:
	if HARBOR_DEFINITIONS.has(harbor_id):
		return HARBOR_DEFINITIONS[harbor_id]["dispatch_pos"]
	return Vector3(-21.5, CORRIDOR_Y, 0.0)


func get_all_harbor_ids() -> Array[String]:
	var ids: Array[String] = []
	for k in HARBOR_DEFINITIONS.keys():
		ids.append(str(k))
	return ids


func set_watergate_state(state: String) -> void:
	match state:
		"closed":
			_gate_target_y = _gate_y_closed
		"open":
			_gate_target_y = _gate_y_open
		_:
			_gate_target_y = _gate_y_half
	_refresh_hud()


func get_marker_nodes(group_path: String) -> Array[Marker3D]:
	var out: Array[Marker3D] = []
	var parent := get_node_or_null("GameplayInterface/" + group_path)
	if parent:
		for child in parent.get_children():
			if child is Marker3D:
				out.append(child as Marker3D)
	return out


# ─── 活态水乡微缩细节 & 水流/防线联动公共接口 ───

func set_river_current_surge(intensity: float) -> void:
	## 水流推进视觉联动接口（0.0 正常，0.0..1.0 预警/推进增强）
	_current_surge_target = clampf(intensity, 0.0, 1.0)


func trigger_defense_line_flash() -> void:
	## 防线受击视觉联动接口：南岸警戒浮标 0.9s 猩红高亮闪烁 + 水面急促颠簸
	if Engine.is_editor_hint():
		return
	_defense_flash_timer = DEFENSE_FLASH_DURATION
	_set_buoy_flash_overlay_enabled(true)


func _setup_living_diorama_fx() -> void:
	if Engine.is_editor_hint():
		return
	_living_rng.randomize()

	if _living_fx_root and is_instance_valid(_living_fx_root):
		_living_fx_root.queue_free()
	_living_fx_root = Node3D.new()
	_living_fx_root.name = "LivingDioramaFX"
	add_child(_living_fx_root)

	_brazier_spark_mats.clear()
	_sway_entries.clear()
	_buoy_entries.clear()
	_watergate_foam_emitters.clear()
	_active_bird_flocks.clear()
	_buoy_flash_applied = false
	_defense_flash_timer = 0.0
	_current_surge = 0.0
	_current_surge_target = 0.0

	_buoy_flash_overlay_mat = StandardMaterial3D.new()
	_buoy_flash_overlay_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_buoy_flash_overlay_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_buoy_flash_overlay_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_buoy_flash_overlay_mat.albedo_color = Color(1.0, 0.14, 0.10, 0.0)
	_buoy_flash_overlay_mat.emission_enabled = true
	_buoy_flash_overlay_mat.emission = Color(1.0, 0.16, 0.10)
	_buoy_flash_overlay_mat.emission_energy_multiplier = 2.8

	if _stage_root:
		_scan_living_nodes(_stage_root)
	if _lanterns_root:
		_scan_living_nodes(_lanterns_root)

	_create_drifting_leaves_fx()
	_create_watergate_surge_foam_fx()

	_fish_ripple_timer = _living_rng.randf_range(11.0, 19.0)
	_bird_flyby_timer = _living_rng.randf_range(26.0, 40.0)


func _scan_living_nodes(node: Node) -> void:
	if node == null:
		return
	var nname: String = String(node.name)
	if nname in ["ScaleReferenceUnits", "WaterAndRiverbed", "DistantLandscape", "LivingDioramaFX"]:
		return

	if node is Node3D:
		var n3 := node as Node3D
		if "Brazier" in nname:
			_attach_brazier_sparks(n3)
			return
		elif "DefenseBuoy" in nname:
			var meshes: Array[MeshInstance3D] = []
			_collect_mesh_instances_recursive(n3, meshes)
			_buoy_entries.append({
				"node": n3,
				"base_y": n3.position.y,
				"base_rot": n3.rotation,
				"phase": _living_rng.randf_range(0.0, TAU),
				"meshes": meshes,
			})
			return
		elif ("Tree" in nname) or ("Banyan" in nname):
			var target := _get_sway_visual_target(n3)
			_sway_entries.append({
				"node": target,
				"base_rot": target.rotation,
				"phase": _living_rng.randf_range(0.0, TAU),
				"amp_rad": deg_to_rad(0.7),
				"speed": _living_rng.randf_range(0.75, 1.05),
				"kind": "tree",
			})
			return
		elif "Reed" in nname:
			var target := _get_sway_visual_target(n3)
			_sway_entries.append({
				"node": target,
				"base_rot": target.rotation,
				"phase": _living_rng.randf_range(0.0, TAU),
				"amp_rad": deg_to_rad(2.4),
				"speed": _living_rng.randf_range(1.45, 2.05),
				"kind": "reed",
			})
			return
		elif "Banner" in nname:
			var target := _get_sway_visual_target(n3)
			_sway_entries.append({
				"node": target,
				"base_rot": target.rotation,
				"phase": _living_rng.randf_range(0.0, TAU),
				"amp_rad": deg_to_rad(2.1),
				"speed": _living_rng.randf_range(2.2, 2.9),
				"kind": "banner",
			})
			return
		elif ("Lantern" in nname) and nname != "Lanterns":
			var target := _get_sway_visual_target(n3)
			_sway_entries.append({
				"node": target,
				"base_rot": target.rotation,
				"phase": _living_rng.randf_range(0.0, TAU),
				"amp_rad": deg_to_rad(1.6),
				"speed": _living_rng.randf_range(1.30, 1.80),
				"kind": "lantern",
			})
			return

	for child in node.get_children():
		_scan_living_nodes(child)


func _get_sway_visual_target(node: Node3D) -> Node3D:
	## 优先微摆 VisualModel 子节点，避免每帧修改带有 StaticBody3D 碰撞体的父节点变换
	var vm := node.get_node_or_null("VisualModel") as Node3D
	return vm if vm != null else node


func _collect_mesh_instances_recursive(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out.append(node as MeshInstance3D)
	for child in node.get_children():
		_collect_mesh_instances_recursive(child, out)


func _attach_brazier_sparks(brazier_node: Node3D) -> void:
	if brazier_node.get_node_or_null("BrazierSparksFX") != null:
		return

	var spark_emit := _current_spark_emit
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.albedo_color = Color(1.0, 0.86, 0.52, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.56, 0.16)
	mat.emission_energy_multiplier = spark_emit
	_brazier_spark_mats.append(mat)

	var quad := QuadMesh.new()
	quad.size = Vector2(0.085, 0.085)
	quad.material = mat

	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.95, 0.68, 0.0))
	grad.add_point(0.12, Color(1.0, 0.78, 0.34, 0.96))
	grad.add_point(0.55, Color(1.0, 0.44, 0.14, 0.84))
	grad.set_color(grad.get_point_count() - 1, Color(0.86, 0.18, 0.06, 0.0))

	if _compat_render_mode:
		var cp := CPUParticles3D.new()
		cp.name = "BrazierSparksFX"
		cp.position = Vector3(0.0, 0.75, 0.0)
		cp.amount = 10
		cp.lifetime = 2.4
		cp.preprocess = 1.6
		cp.randomness = 0.35
		cp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cp.mesh = quad
		cp.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		cp.emission_sphere_radius = 0.24
		cp.direction = Vector3(0.0, 1.0, 0.0)
		cp.spread = 28.0
		cp.initial_velocity_min = 0.42
		cp.initial_velocity_max = 0.90
		cp.gravity = Vector3(0.08, 0.32, 0.06)
		cp.tangential_accel_min = 0.35
		cp.tangential_accel_max = 0.85
		cp.scale_amount_min = 0.65
		cp.scale_amount_max = 1.25
		cp.color_ramp = grad
		brazier_node.add_child(cp)
		return

	var gp := GPUParticles3D.new()
	gp.name = "BrazierSparksFX"
	gp.position = Vector3(0.0, 0.75, 0.0)
	gp.amount = 12
	gp.lifetime = 2.4
	gp.preprocess = 1.6
	gp.randomness = 0.35
	gp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gp.visibility_aabb = AABB(Vector3(-1.8, -0.5, -1.8), Vector3(3.6, 4.8, 3.6))
	gp.draw_pass_1 = quad

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 0.24
	pm.direction = Vector3(0.0, 1.0, 0.0)
	pm.spread = 28.0
	pm.initial_velocity_min = 0.42
	pm.initial_velocity_max = 0.90
	pm.gravity = Vector3(0.08, 0.32, 0.06)
	pm.tangential_accel_min = 0.35
	pm.tangential_accel_max = 0.85
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.55
	pm.turbulence_noise_scale = 2.4
	pm.turbulence_influence_min = 0.12
	pm.turbulence_influence_max = 0.26
	pm.scale_min = 0.65
	pm.scale_max = 1.25

	var gt := GradientTexture1D.new()
	gt.gradient = grad
	pm.color_ramp = gt

	gp.process_material = pm
	brazier_node.add_child(gp)


func _make_pixel_leaf_texture() -> ImageTexture:
	var img := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	var pattern: Array[String] = [
		"........",
		"...##...",
		"..####..",
		".##++##.",
		".##++##.",
		"..####..",
		"...##...",
		"....#...",
	]
	for y in range(8):
		var row: String = pattern[y]
		for x in range(8):
			var ch := row.substr(x, 1)
			if ch == "#":
				img.set_pixel(x, y, Color(0.92, 0.92, 0.90, 0.95))
			elif ch == "+":
				img.set_pixel(x, y, Color(1.0, 1.0, 1.0, 1.0))
	return ImageTexture.create_from_image(img)


func _create_drifting_leaves_fx() -> void:
	if _living_fx_root == null:
		return
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _make_pixel_leaf_texture()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 0.72

	var plane := PlaneMesh.new()
	plane.size = Vector2(0.24, 0.18)
	plane.material = mat

	# 秋叶、嫩叶与零星浅花瓣色板
	var init_grad := Gradient.new()
	init_grad.set_color(0, Color(0.84, 0.58, 0.20, 1.0))
	init_grad.add_point(0.38, Color(0.76, 0.36, 0.16, 1.0))
	init_grad.add_point(0.72, Color(0.46, 0.68, 0.32, 1.0))
	init_grad.set_color(init_grad.get_point_count() - 1, Color(0.98, 0.88, 0.86, 1.0))

	# 柔和淡入淡出
	var life_grad := Gradient.new()
	life_grad.set_color(0, Color(1.0, 1.0, 1.0, 0.0))
	life_grad.add_point(0.14, Color(1.0, 1.0, 1.0, 0.86))
	life_grad.add_point(0.84, Color(1.0, 1.0, 1.0, 0.86))
	life_grad.set_color(life_grad.get_point_count() - 1, Color(1.0, 1.0, 1.0, 0.0))

	if _compat_render_mode:
		var cp := CPUParticles3D.new()
		cp.name = "RiverDriftingLeaves"
		cp.position = Vector3(0.0, WATER_Y + 0.05, 0.0)
		cp.amount = 18
		cp.lifetime = 14.0
		cp.preprocess = 10.0
		cp.randomness = 0.25
		cp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cp.mesh = plane
		cp.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		cp.emission_box_extents = Vector3(19.0, 0.01, 19.0)
		cp.direction = Vector3(0.0, 0.0, 1.0)
		cp.spread = 7.0
		cp.initial_velocity_min = 0.58
		cp.initial_velocity_max = 0.72
		cp.gravity = Vector3.ZERO
		cp.particle_flag_rotate_y = true
		cp.angle_min = 0.0
		cp.angle_max = 360.0
		cp.angular_velocity_min = -28.0
		cp.angular_velocity_max = 28.0
		cp.scale_amount_min = 0.78
		cp.scale_amount_max = 1.24
		cp.color_initial_ramp = init_grad
		cp.color_ramp = life_grad
		_living_fx_root.add_child(cp)
		_drifting_leaves = cp
		return

	var gp := GPUParticles3D.new()
	gp.name = "RiverDriftingLeaves"
	gp.position = Vector3(0.0, WATER_Y + 0.05, 0.0)
	gp.amount = 22
	gp.lifetime = 14.0
	gp.preprocess = 10.0
	gp.randomness = 0.25
	gp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gp.visibility_aabb = AABB(Vector3(-22.0, -1.0, -22.0), Vector3(44.0, 3.0, 44.0))
	gp.draw_pass_1 = plane

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(19.0, 0.01, 19.0)
	pm.direction = Vector3(0.0, 0.0, 1.0)
	pm.spread = 7.0
	pm.initial_velocity_min = 0.58
	pm.initial_velocity_max = 0.72
	pm.gravity = Vector3.ZERO
	pm.particle_flag_rotate_y = true
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	pm.angular_velocity_min = -28.0
	pm.angular_velocity_max = 28.0
	pm.scale_min = 0.78
	pm.scale_max = 1.24

	var init_gt := GradientTexture1D.new()
	init_gt.gradient = init_grad
	pm.color_initial_ramp = init_gt

	var life_gt := GradientTexture1D.new()
	life_gt.gradient = life_grad
	pm.color_ramp = life_gt

	gp.process_material = pm
	_living_fx_root.add_child(gp)
	_drifting_leaves = gp


func _create_watergate_surge_foam_fx() -> void:
	if _living_fx_root == null:
		return
	var foam_mat := StandardMaterial3D.new()
	foam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	foam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	foam_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	foam_mat.vertex_color_use_as_albedo = true
	foam_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	foam_mat.albedo_color = Color(0.90, 0.96, 0.98, 0.86)
	foam_mat.emission_enabled = true
	foam_mat.emission = Color(0.84, 0.94, 0.98)
	foam_mat.emission_energy_multiplier = 0.35

	var shared_quad := QuadMesh.new()
	shared_quad.size = Vector2(0.22, 0.22)
	shared_quad.material = foam_mat

	var shared_grad := Gradient.new()
	shared_grad.set_color(0, Color(0.96, 0.99, 1.0, 0.0))
	shared_grad.add_point(0.15, Color(0.94, 0.98, 1.0, 0.85))
	shared_grad.add_point(0.65, Color(0.84, 0.94, 0.98, 0.55))
	shared_grad.set_color(shared_grad.get_point_count() - 1, Color(0.78, 0.90, 0.96, 0.0))

	var arch_xs: Array[float] = [-5.0, 0.0, 5.0]
	for i in range(arch_xs.size()):
		if _compat_render_mode:
			var cp := CPUParticles3D.new()
			cp.name = "WatergateSurgeFoam_%d" % i
			cp.position = Vector3(arch_xs[i], WATER_Y + 0.08, -21.2)
			cp.amount = 14
			cp.lifetime = 1.15
			cp.emitting = false
			cp.visible = false
			cp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			cp.mesh = shared_quad
			cp.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
			cp.emission_box_extents = Vector3(1.15, 0.04, 0.25)
			cp.direction = Vector3(0.0, 0.14, 1.0).normalized()
			cp.spread = 24.0
			cp.initial_velocity_min = 2.0
			cp.initial_velocity_max = 3.8
			cp.gravity = Vector3(0.0, -1.6, 0.4)
			cp.damping_min = 0.8
			cp.damping_max = 1.6
			cp.scale_amount_min = 0.70
			cp.scale_amount_max = 1.35
			cp.color_ramp = shared_grad
			_living_fx_root.add_child(cp)
			_watergate_foam_emitters.append(cp)
			continue

		var gp := GPUParticles3D.new()
		gp.name = "WatergateSurgeFoam_%d" % i
		gp.position = Vector3(arch_xs[i], WATER_Y + 0.08, -21.2)
		gp.amount = 16
		gp.lifetime = 1.15
		gp.emitting = false
		gp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gp.visibility_aabb = AABB(Vector3(-3.0, -1.0, -1.5), Vector3(6.0, 2.5, 7.5))
		gp.draw_pass_1 = shared_quad

		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		pm.emission_box_extents = Vector3(1.15, 0.04, 0.25)
		pm.direction = Vector3(0.0, 0.14, 1.0).normalized()
		pm.spread = 24.0
		pm.initial_velocity_min = 2.0
		pm.initial_velocity_max = 3.8
		pm.gravity = Vector3(0.0, -1.6, 0.4)
		pm.damping_min = 0.8
		pm.damping_max = 1.6
		pm.scale_min = 0.70
		pm.scale_max = 1.35

		var gt := GradientTexture1D.new()
		gt.gradient = shared_grad
		pm.color_ramp = gt

		gp.process_material = pm
		_living_fx_root.add_child(gp)
		_watergate_foam_emitters.append(gp)


func _set_buoy_flash_overlay_enabled(enabled: bool) -> void:
	if _buoy_flash_applied == enabled:
		return
	_buoy_flash_applied = enabled
	var ov: Material = _buoy_flash_overlay_mat if enabled else null
	for entry in _buoy_entries:
		var meshes: Array = entry.get("meshes", [])
		for m in meshes:
			var mi := m as MeshInstance3D
			if is_instance_valid(mi):
				mi.material_overlay = ov


func _update_living_diorama_fx(delta: float, do_cosmetic: bool = true) -> void:
	if Engine.is_editor_hint():
		return

	# 1. 水流推进强度平滑过渡与三处视觉联动（每帧保留：驱动水闸泡沫与水面流速反馈）
	var surge_k := 1.0 - exp(-5.2 * delta)
	_current_surge = lerpf(_current_surge, _current_surge_target, surge_k)
	if absf(_current_surge - _current_surge_target) < 0.0008:
		_current_surge = _current_surge_target

	if absf(_current_surge - _last_written_water_surge) > 0.002:
		_last_written_water_surge = _current_surge
		if _water_node and _water_node.material_override is ShaderMaterial:
			var wm := _water_node.material_override as ShaderMaterial
			wm.set_shader_parameter("flow_speed", lerpf(WATER_BASE_FLOW_SPEED, WATER_SURGE_FLOW_SPEED, _current_surge))
			wm.set_shader_parameter("wave_amp", lerpf(WATER_BASE_WAVE_AMP, WATER_SURGE_WAVE_AMP, _current_surge))
		if _drifting_leaves and is_instance_valid(_drifting_leaves):
			_drifting_leaves.set("speed_scale", lerpf(1.0, 2.8, _current_surge))

	var foam_active := _current_surge > 0.35
	for i in range(_watergate_foam_emitters.size()):
		var em := _watergate_foam_emitters[i]
		if not is_instance_valid(em):
			continue
		if foam_active:
			em.visible = true
			var pulse_on := (_current_surge > 0.72) or (sin(_time * 4.4 + float(i) * 1.25) > -0.25)
			em.set("emitting", pulse_on)
			em.set("speed_scale", lerpf(1.0, 1.65, _current_surge))
		else:
			if bool(em.get("emitting")):
				em.set("emitting", false)
			if _compat_render_mode and _current_surge <= 0.001 and em.visible:
				em.visible = false

	if do_cosmetic:
		# 2. 榕树、芦苇、明军旌旗与灯笼错相微风摇曳（网页雅致档减频后每两帧一次）
		var gust := 1.0 + sin(_time * 0.62) * 0.20 + _current_surge * 0.45
		for entry in _sway_entries:
			var n3 := entry.get("node") as Node3D
			if not is_instance_valid(n3):
				continue
			var base_rot: Vector3 = entry["base_rot"]
			var phase: float = entry["phase"]
			var amp: float = entry["amp_rad"]
			var spd: float = entry["speed"]
			var kind: String = entry["kind"]

			if kind == "banner":
				var slow_w := sin(_time * spd + phase) * amp * gust
				var flutter := sin(_time * 7.8 + phase * 1.9) * deg_to_rad(0.85) * gust
				var yaw_w := cos(_time * (spd * 0.75) + phase) * deg_to_rad(1.4) * gust
				n3.rotation = Vector3(
					base_rot.x + (slow_w * 0.45 + flutter * 0.5),
					base_rot.y + yaw_w,
					base_rot.z + slow_w + flutter
				)
			elif kind == "lantern":
				var swing_z := sin(_time * spd + phase) * amp * (0.9 + gust * 0.15)
				var swing_x := cos(_time * (spd * 0.82) + phase * 1.3) * (amp * 0.45)
				n3.rotation = Vector3(base_rot.x + swing_x, base_rot.y, base_rot.z + swing_z)
			elif kind == "reed":
				var w1 := sin(_time * spd + phase) * amp * gust
				var w2 := sin(_time * (spd * 1.85) + phase * 1.7) * (amp * 0.28)
				n3.rotation = Vector3(base_rot.x + w2 * 0.6, base_rot.y, base_rot.z + w1 + w2 * 0.4)
			else:
				# 古榕树慢频轻柔摇曳
				var sway_z := sin(_time * spd + phase) * amp
				var sway_x := cos(_time * (spd * 0.76) + phase * 1.4) * (amp * 0.55)
				n3.rotation = Vector3(base_rot.x + sway_x, base_rot.y, base_rot.z + sway_z)

	# 3. 南岸警戒浮标水面浮沉 + 防线受击 0.9s 猩红闪烁与颠簸（防线红闪反馈每帧保留）
	var flash_env := 0.0
	if _defense_flash_timer > 0.0:
		_defense_flash_timer = maxf(_defense_flash_timer - delta, 0.0)
		flash_env = clampf(_defense_flash_timer / DEFENSE_FLASH_DURATION, 0.0, 1.0)
		if _buoy_flash_overlay_mat:
			var strobe := 0.5 + 0.5 * sin((DEFENSE_FLASH_DURATION - _defense_flash_timer) * 42.0)
			var alpha := clampf((0.28 + 0.56 * strobe) * sqrt(flash_env), 0.0, 0.88)
			_buoy_flash_overlay_mat.albedo_color = Color(1.0, 0.12, 0.08, alpha)
			_buoy_flash_overlay_mat.emission_energy_multiplier = 1.6 + 2.8 * strobe * flash_env
		if _defense_flash_timer <= 0.0:
			_set_buoy_flash_overlay_enabled(false)

	if do_cosmetic:
		var wave_boost := 1.0 + _current_surge * 0.55
		for entry in _buoy_entries:
			var buoy := entry.get("node") as Node3D
			if not is_instance_valid(buoy):
				continue
			var base_y: float = entry["base_y"]
			var base_rot: Vector3 = entry["base_rot"]
			var phase: float = entry["phase"]

			var bob := sin(_time * 1.85 + phase) * 0.025 * wave_boost
			var tilt_x := sin(_time * 1.45 + phase * 1.3) * deg_to_rad(3.0) * wave_boost
			var tilt_z := cos(_time * 1.65 + phase) * deg_to_rad(2.6) * wave_boost
			if flash_env > 0.001:
				bob += sin(_time * 22.0 + phase * 2.1) * 0.090 * flash_env
				tilt_x += sin(_time * 18.0 + phase) * deg_to_rad(9.5) * flash_env
				tilt_z += cos(_time * 20.0 + phase * 1.4) * deg_to_rad(9.5) * flash_env
			buoy.position.y = base_y + bob
			buoy.rotation = Vector3(base_rot.x + tilt_x, base_rot.y, base_rot.z + tilt_z)

	# 4. 偶发水乡生态小点缀（小鱼跃水微涟漪 & 远景高空飞鸟剪影；网页雅致档关闭以省主线程瞬态生成）
	if not _capture_mode and not _web_lite_mode:
		_fish_ripple_timer -= delta
		if _fish_ripple_timer <= 0.0:
			_spawn_fish_jump_ripple()
			_fish_ripple_timer = _living_rng.randf_range(11.0, 19.0)

		_bird_flyby_timer -= delta
		if _bird_flyby_timer <= 0.0:
			_spawn_distant_bird_flyby()
			_bird_flyby_timer = _living_rng.randf_range(26.0, 40.0)

	_update_bird_flocks(delta)


func _has_vfx_static_method(method_name: String) -> bool:
	var script_res: Script = CombatVFXFactory
	if script_res == null:
		return false
	for m in script_res.get_script_method_list():
		if str(m.get("name", "")) == method_name:
			return true
	return false


func _spawn_fish_jump_ripple() -> void:
	if _living_fx_root == null or not is_instance_valid(_living_fx_root):
		return
	var rx := _living_rng.randf_range(-15.5, 15.5)
	var rz := _living_rng.randf_range(-14.5, 15.0)
	var pos := Vector3(rx, WATER_Y + 0.04, rz)

	if _has_vfx_static_method("spawn_water_ripple"):
		var vfx_cls: Variant = CombatVFXFactory
		vfx_cls.call("spawn_water_ripple", _living_fx_root, pos)
	else:
		_spawn_fallback_water_ripple(pos)

	_spawn_fish_splash_droplets(pos)


func _spawn_fallback_water_ripple(pos: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.2, 2.2)
	mi.mesh = plane
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	if _fallback_ripple_shader == null:
		_fallback_ripple_shader = Shader.new()
		_fallback_ripple_shader.code = """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform vec4 ripple_color : source_color = vec4(0.84, 0.95, 0.98, 0.62);
void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	vec2 qp = floor(p * 18.0) / 18.0;
	float r = length(qp);
	float target_r = mix(0.10, 0.92, progress);
	float band = 1.0 - smoothstep(0.03, 0.11, abs(r - target_r));
	float inner_r = mix(0.04, 0.62, progress);
	float band2 = (1.0 - smoothstep(0.02, 0.09, abs(r - inner_r))) * 0.55;
	float fade = sin(clamp(progress, 0.0, 1.0) * 3.14159265);
	float a = clamp((band + band2) * fade * ripple_color.a, 0.0, 1.0);
	if (a < 0.01) { discard; }
	ALBEDO = ripple_color.rgb;
	ALPHA = a;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = _fallback_ripple_shader
	mat.set_shader_parameter("progress", 0.0)
	mi.material_override = mat
	_living_fx_root.add_child(mi)
	mi.global_position = pos

	var tw := mi.create_tween()
	tw.tween_method(func(v: float) -> void:
		if is_instance_valid(mat):
			mat.set_shader_parameter("progress", v)
	, 0.0, 1.0, 0.95)
	tw.tween_callback(func() -> void:
		if is_instance_valid(mi):
			mi.queue_free()
	)


func _spawn_fish_splash_droplets(pos: Vector3) -> void:
	if _living_fx_root == null or not is_instance_valid(_living_fx_root):
		return
	CombatVFXFactory._spawn_burst_particles(
		_living_fx_root,
		pos + Vector3(0.0, 0.03, 0.0),
		_living_rng.randi_range(3, 4),
		0.42,
		0.06,
		Color(0.88, 0.96, 1.0, 0.85),
		Vector3.UP,
		32.0,
		1.5,
		2.4,
		Vector3(0.0, -9.8, 0.0),
		0.0,
		0.0
	)


func _build_bird_wing_mesh(side: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var p0 := Vector3(0.0, 0.0, 0.10)
	var p1 := Vector3(0.0, 0.0, -0.14)
	var p2 := Vector3(side * 0.42, 0.04, -0.02)
	var p3 := Vector3(side * 0.76, -0.03, 0.14)
	st.add_vertex(p0); st.add_vertex(p1); st.add_vertex(p2)
	st.add_vertex(p1); st.add_vertex(p3); st.add_vertex(p2)
	return st.commit()


func _spawn_distant_bird_flyby() -> void:
	if _living_fx_root == null or not is_instance_valid(_living_fx_root):
		return
	var flock_root := Node3D.new()
	flock_root.name = "DistantBirdFlock"
	_living_fx_root.add_child(flock_root)

	var y_alt := _living_rng.randf_range(12.0, 15.0)
	var from_west := _living_rng.randf() < 0.5
	var z_start := _living_rng.randf_range(-20.0, -8.0)
	var z_end := _living_rng.randf_range(8.0, 20.0)
	if _living_rng.randf() < 0.5:
		var tmp := z_start
		z_start = z_end
		z_end = tmp
	var start_pos := Vector3(-28.0 if from_west else 28.0, y_alt, z_start)
	var end_pos := Vector3(28.0 if from_west else -28.0, y_alt + _living_rng.randf_range(-0.8, 1.0), z_end)
	flock_root.global_position = start_pos
	flock_root.look_at(end_pos, Vector3.UP)

	var key: String = MOOD_KEYS[mood_index]
	var base_col := Color(0.96, 0.94, 0.88, 0.40) if key != "night" else Color(0.76, 0.84, 0.96, 0.32)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(base_col.r, base_col.g, base_col.b, 0.0)

	if _bird_wing_mesh_l == null:
		_bird_wing_mesh_l = _build_bird_wing_mesh(-1.0)
	if _bird_wing_mesh_r == null:
		_bird_wing_mesh_r = _build_bird_wing_mesh(1.0)
	var left_mesh := _bird_wing_mesh_l
	var right_mesh := _bird_wing_mesh_r
	var offsets: Array[Vector3] = [Vector3.ZERO, Vector3(-1.35, -0.32, 1.15)]
	var birds: Array[Dictionary] = []

	for i in range(2):
		var b_root := Node3D.new()
		b_root.position = offsets[i]
		b_root.scale = Vector3.ONE * (1.0 if i == 0 else 0.88)
		flock_root.add_child(b_root)

		var lw := MeshInstance3D.new()
		lw.mesh = left_mesh
		lw.material_override = mat
		lw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		b_root.add_child(lw)

		var rw := MeshInstance3D.new()
		rw.mesh = right_mesh
		rw.material_override = mat
		rw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		b_root.add_child(rw)

		birds.append({
			"left": lw,
			"right": rw,
			"phase": float(i) * 1.85,
		})

	_active_bird_flocks.append({
		"root": flock_root,
		"birds": birds,
		"start_pos": start_pos,
		"end_pos": end_pos,
		"elapsed": 0.0,
		"duration": 6.0,
		"mat": mat,
		"max_alpha": base_col.a,
	})


func _update_bird_flocks(delta: float) -> void:
	if _active_bird_flocks.is_empty():
		return
	for idx in range(_active_bird_flocks.size() - 1, -1, -1):
		var f: Dictionary = _active_bird_flocks[idx]
		var root := f.get("root") as Node3D
		if not is_instance_valid(root):
			_active_bird_flocks.remove_at(idx)
			continue
		var elapsed: float = float(f["elapsed"]) + delta
		var dur: float = float(f["duration"])
		f["elapsed"] = elapsed
		if elapsed >= dur:
			root.queue_free()
			_active_bird_flocks.remove_at(idx)
			continue

		var t := clampf(elapsed / dur, 0.0, 1.0)
		var start_pos: Vector3 = f["start_pos"]
		var end_pos: Vector3 = f["end_pos"]
		var arc_y := sin(t * PI) * 0.65
		root.global_position = start_pos.lerp(end_pos, t) + Vector3(0.0, arc_y, 0.0)

		var mat := f.get("mat") as StandardMaterial3D
		if mat:
			var fade_in := clampf(elapsed / 0.85, 0.0, 1.0)
			var fade_out := clampf((dur - elapsed) / 0.85, 0.0, 1.0)
			mat.albedo_color.a = float(f["max_alpha"]) * minf(fade_in, fade_out)

		var birds: Array = f["birds"]
		for b in birds:
			var lw := b.get("left") as Node3D
			var rw := b.get("right") as Node3D
			var ph: float = float(b["phase"])
			# 周期性扇翅 + 短暂滑翔
			var glide := clampf(sin(elapsed * 1.1 + ph) * 1.4 + 0.55, 0.15, 1.0)
			var flap := sin(elapsed * 8.6 + ph) * deg_to_rad(30.0) * glide
			if is_instance_valid(lw):
				lw.rotation.z = -flap
			if is_instance_valid(rw):
				rw.rotation.z = flap


# ─── HD-2D 材质与光影维护 ───

func _load_normal_cache() -> void:
	_normal_cache.clear()
	for k in NORMAL_KEYS:
		var p := "%s%s_nrm.png" % [NORMAL_DIR, k]
		if ResourceLoader.exists(p):
			_normal_cache[k] = load(p)


func _configure_architecture_materials(node: Node) -> void:
	if node.name in ["WaterAndRiverbed", "ScaleReferenceUnits", "DistantLandscape"]:
		return
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh:
			for s in range(mi.mesh.get_surface_count()):
				var mat := mi.get_active_material(s)
				if mat is StandardMaterial3D:
					var sm := mat as StandardMaterial3D
					if _web_lite_mode:
						# 网页平衡模式：仅关闭砖墙高频法线贴图与各向异性过滤，彻底杜绝无 MSAA 时的砖缝闪烁，保留立体光照与阴影
						sm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
						sm.normal_enabled = false
						sm.normal_texture = null
					else:
						sm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
						if sm.albedo_texture:
							var path_str := sm.albedo_texture.resource_path
							for k in NORMAL_KEYS:
								if k in path_str and _normal_cache.has(k):
									sm.normal_enabled = true
									sm.normal_texture = _normal_cache[k]
									sm.normal_scale = 0.48
									break
	for child in node.get_children():
		_configure_architecture_materials(child)


func _build_static_architecture_batches() -> void:
	## 全端通用、0 画质损失静态几何与材质合批器：
	## 1. 按微像素公共材质后缀（如 px_stone_wall_a / px_roof_tile 等）归一化去重完全相同的共用材质；
	## 2. 将 Stage 下全部纯静态建筑/城墙/驳岸/铺装/房屋/远景合并为极少数按材质分组的 ArrayMesh，并隐藏原静态网格（零双份绘制、碰撞体与动态节点 100% 不动）。
	if Engine.is_editor_hint() or _stage_root == null:
		return
	if _static_batch_root != null and is_instance_valid(_static_batch_root):
		return

	var groups: Dictionary = {} # mat_sig -> { "mat": Material, "cast_shadow": int, "entries": Array }
	var hidden_meshes: Array[MeshInstance3D] = []
	_collect_static_batch_candidates(_stage_root, groups, hidden_meshes)

	if groups.is_empty():
		return

	_static_batch_root = Node3D.new()
	_static_batch_root.name = "StaticBatchedArchitecture"
	add_child(_static_batch_root)

	var inv_root: Transform3D = _static_batch_root.global_transform.affine_inverse()
	var merged_count := 0

	# 将所有参与合批的静态网格按 (cast_shadow, mat_sig) 合并进共享网格，同时彻底隐藏原网格，杜绝双份绘制！
	for sig in groups.keys():
		var g: Dictionary = groups[sig]
		var entries: Array = g["entries"]
		if entries.is_empty():
			continue
		var shared_mat: Material = g["mat"] as Material
		var cast_sh: int = int(g["cast_shadow"])
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var any_added := false
		for e in entries:
			var mi: MeshInstance3D = e["mi"] as MeshInstance3D
			var si: int = int(e["surface"])
			var mesh_res: Mesh = mi.mesh
			if mesh_res == null or si >= mesh_res.get_surface_count():
				continue
			var rel_xform: Transform3D = inv_root * mi.global_transform
			st.append_from(mesh_res, si, rel_xform)
			any_added = true
		if not any_added:
			continue
		var batched_mesh := st.commit()
		if batched_mesh == null or batched_mesh.get_surface_count() == 0:
			continue
		batched_mesh.surface_set_material(0, shared_mat)
		var batch_mi := MeshInstance3D.new()
		batch_mi.name = "Batch_%d" % merged_count
		batch_mi.mesh = batched_mesh
		batch_mi.cast_shadow = cast_sh as GeometryInstance3D.ShadowCastingSetting
		_static_batch_root.add_child(batch_mi)
		merged_count += 1

	for mi in hidden_meshes:
		if is_instance_valid(mi):
			mi.visible = false

	# 对摇摆树木/灯笼/战旗/北水闸静态石构各自原地合批内部散装子网格（保持整体动画与互动不变，再砍数百 Draw Call）
	_batch_dynamic_prop_visuals(_stage_root)
	if _lanterns_root != null:
		_batch_dynamic_prop_visuals(_lanterns_root)


func _batch_dynamic_prop_visuals(node: Node) -> void:
	if node == null:
		return
	var nname := String(node.name)
	if nname in ["ScaleReferenceUnits", "WaterAndRiverbed", "LivingDioramaFX", "StaticBatchedArchitecture"]:
		return
	var vm := node.get_node_or_null("VisualModel") as Node3D
	if vm != null and vm.is_visible_in_tree():
		var is_target := ("Tree" in nname) or ("Banyan" in nname) or ("Reed" in nname) or ("Lantern" in nname) or ("Brazier" in nname) or ("CampBanner" in nname) or ("DefenseBuoy" in nname) or ("NorthWatergate" in nname)
		if is_target:
			var ckey := node.scene_file_path if node.scene_file_path != "" else ""
			MeshBatchHelper.batch_visual_subtree(vm, ckey, ["WaterGateLeaf", "WinchDrum", "Flame", "Fire", "Glow"])
			# 兼容渲染器（WebGL2/移动）下对水面小浮标/芦苇/细灯杆/火盆关闭阴影投射，保留城墙/房屋/大树/船只/战旗/人物完整阴影
			if _compat_render_mode and (("DefenseBuoy" in nname) or ("Reed" in nname) or ("Lantern" in nname) or ("Brazier" in nname)):
				_disable_cast_shadow_recursive(vm)
			return
	for ch in node.get_children():
		_batch_dynamic_prop_visuals(ch)


func _disable_cast_shadow_recursive(node: Node) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for ch in node.get_children():
		_disable_cast_shadow_recursive(ch)


func _normalize_shared_tex_key(path_str: String) -> String:
	## 同一套共用微像素贴图（如 *_px_stone_wall_a.png）在不同 GLB 里带各自文件前缀，归一化为同一键值以实现跨建筑深度合批！
	if path_str == "":
		return ""
	var fname := path_str.get_file()
	var px_idx := fname.find("px_")
	if px_idx >= 0:
		return fname.substr(px_idx)
	return path_str


func _is_dynamic_or_excluded_for_batch(node: Node) -> bool:
	var nname: String = String(node.name)
	if nname in [
		"ScaleReferenceUnits", "WaterAndRiverbed", "LivingDioramaFX",
		"NorthWatergate", "NorthWestWatergate", "Winches", "OptionalCentralPier",
		"StaticBatchedArchitecture", "GameplayInterface",
	]:
		return true
	if ("Brazier" in nname) or ("DefenseBuoy" in nname) or ("Tree" in nname) or ("Banyan" in nname):
		return true
	if ("Reed" in nname) or ("Flag" in nname) or ("Banner" in nname) or ("Lantern" in nname):
		return true
	if ("Ferry" in nname) or ("Boat" in nname) or ("WaterGateLeaf" in nname) or ("WinchDrum" in nname):
		return true
	return false


func _make_batch_material_sig(mat: Material, cast_shadow: int) -> String:
	if mat == null:
		return "null|%d" % cast_shadow
	if mat is StandardMaterial3D:
		var sm := mat as StandardMaterial3D
		var alb_tex := _normalize_shared_tex_key(sm.albedo_texture.resource_path) if sm.albedo_texture != null else ""
		var nrm_tex := _normalize_shared_tex_key(sm.normal_texture.resource_path) if (sm.normal_enabled and sm.normal_texture != null) else ""
		var em_col := sm.emission if sm.emission_enabled else Color.BLACK
		return "std|%d|%s|%s|%.2f,%.2f,%.2f,%.2f|%.2f|%.2f|%d|%d|%.2f,%.2f,%.2f,%.2f|%d" % [
			cast_shadow,
			alb_tex, nrm_tex,
			sm.albedo_color.r, sm.albedo_color.g, sm.albedo_color.b, sm.albedo_color.a,
			sm.roughness, sm.metallic,
			int(sm.transparency), int(sm.cull_mode),
			em_col.r, em_col.g, em_col.b, sm.emission_energy_multiplier if sm.emission_enabled else 0.0,
			int(sm.shading_mode),
		]
	return "res|%d|%d" % [cast_shadow, mat.get_instance_id()]


func _collect_static_batch_candidates(node: Node, groups: Dictionary, hidden_meshes: Array[MeshInstance3D], in_distant: bool = false) -> void:
	if node == null or _is_dynamic_or_excluded_for_batch(node):
		return
	if node is Node3D and not (node as Node3D).visible:
		return
	var next_distant := in_distant or (String(node.name) == "DistantLandscape")
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null and mi.skin == null and mi.material_overlay == null:
			var sc := mi.mesh.get_surface_count()
			var ok_all := sc > 0
			for si in range(sc):
				if mi.mesh is ArrayMesh and (mi.mesh as ArrayMesh).surface_get_primitive_type(si) != Mesh.PRIMITIVE_TRIANGLES:
					ok_all = false
					break
				var mat := mi.get_active_material(si)
				if mat != null and not (mat is StandardMaterial3D):
					ok_all = false
					break
				if mat is StandardMaterial3D and (mat as StandardMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
					ok_all = false
					break
			if ok_all:
				hidden_meshes.append(mi)
				for si in range(sc):
					var mat := mi.get_active_material(si)
					# 0 画质损失阴影瘦身：平铺地面(px_stone_pave)与远景山体(DistantLandscape)不可能向战场投射有效阴影，关闭其阴影投射直省 10 万+ 阴影三角面！
					var eff_cast_shadow: int = mi.cast_shadow
					if next_distant:
						eff_cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					elif mat is StandardMaterial3D and (mat as StandardMaterial3D).albedo_texture != null:
						var tkey := _normalize_shared_tex_key((mat as StandardMaterial3D).albedo_texture.resource_path)
						if tkey.begins_with("px_stone_pave"):
							eff_cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					var sig := _make_batch_material_sig(mat, eff_cast_shadow)
					if not groups.has(sig):
						groups[sig] = {"mat": mat, "cast_shadow": eff_cast_shadow, "entries": []}
					(groups[sig]["entries"] as Array).append({"mi": mi, "surface": si})
	for child in node.get_children():
		_collect_static_batch_candidates(child, groups, hidden_meshes, next_distant)


func _collect_dynamic_refs() -> void:
	_lantern_lights.clear()
	if _lanterns_root:
		for child in _lanterns_root.get_children():
			var light := child.find_child("LanternLight", true, false) as OmniLight3D
			if light == null:
				light = child.find_child("LanternGlow", true, false) as OmniLight3D
			if light:
				light.omni_range = maxf(light.omni_range, 12.0)
				light.light_color = Color(1.0, 0.64, 0.26)
				_lantern_lights.append(light)
	for pav_path in [
		"Stage/WestBankAndFortress/HomeBasePavilion/PavilionLanternLight",
		"Stage/WestBankAndFortress/HarborBasePavilion_NW/PavilionLanternLight",
		"Stage/WestBankAndFortress/HarborBasePavilion_SW/PavilionLanternLight",
		"Stage/EastBankAndFortress/HarborBasePavilion_NE/PavilionLanternLight",
		"Stage/EastBankAndFortress/HarborBasePavilion_SE/PavilionLanternLight",
	]:
		var pav_light := get_node_or_null(pav_path) as OmniLight3D
		if pav_light:
			_lantern_lights.append(pav_light)

	var gate := get_node_or_null("Stage/NorthWallAndWatergate/NorthWatergate")
	if gate == null:
		gate = get_node_or_null("Stage/NorthWallAndWatergate/NorthWestWatergate")
	if gate:
		_watergate_leaf = gate.find_child("WaterGateLeaf", true, false) as Node3D
		if _watergate_leaf:
			_gate_target_y = _watergate_leaf.position.y

	_winch_drums.clear()
	var winches := get_node_or_null("Stage/ConstructionAndDefenseProps/Winches")
	if winches:
		for w in winches.get_children():
			var drum := w.find_child("WinchDrum", true, false) as Node3D
			if drum:
				_winch_drums.append(drum)

	_ref_ferries.clear()
	var refs := get_node_or_null("Stage/ScaleReferenceUnits")
	if refs:
		for c in refs.get_children():
			if c.name.begins_with("RefFerry_") and c is Node3D:
				_ref_ferries.append(c as Node3D)


func _apply_mood(key: String) -> void:
	var m: Dictionary = MOODS[key]
	var ray_z_deg := -24.0 if key != "night" else 18.0
	var spark_emit := 1.9 if key == "day" else (2.4 if key == "dusk" else 2.8)
	_apply_mood_dict(m, ray_z_deg, spark_emit)


func _lerp_mood_dict(a: Dictionary, b: Dictionary, w: float) -> Dictionary:
	var cw := clampf(w, 0.0, 1.0)
	var out := {}
	for k in a.keys():
		var va = a[k]
		var vb = b.get(k, va)
		if va is Color and vb is Color:
			out[k] = (va as Color).lerp(vb as Color, cw)
		elif va is Vector3 and vb is Vector3:
			out[k] = (va as Vector3).lerp(vb as Vector3, cw)
		elif (va is float or va is int) and (vb is float or vb is int):
			out[k] = lerpf(float(va), float(vb), cw)
		else:
			out[k] = va if cw < 0.5 else vb
	return out


func _apply_mood_dict(m: Dictionary, ray_z_deg: float, spark_emit: float) -> void:
	if _sun:
		_sun.light_color = m["sun_color"]
		_sun.light_energy = m["sun_energy"]
		_sun.rotation_degrees = m["sun_rot"]

	if _fill_light:
		_fill_light.light_color = m["fill_color"]
		_fill_light.light_energy = m["fill_energy"]

	if _world_env and _world_env.environment:
		var env := _world_env.environment
		env.ambient_light_color = m["ambient_color"]
		env.ambient_light_energy = m["ambient_energy"]
		env.fog_light_color = m["fog_color"]
		env.fog_density = float(m["fog_density"]) * 0.22
		env.fog_enabled = _fog_on
		env.tonemap_exposure = m["exposure"]
		env.glow_hdr_threshold = m["glow_threshold"]
		env.glow_intensity = m["glow_intensity"]
		env.glow_bloom = m["glow_bloom"]
		if env.sky and env.sky.sky_material is ProceduralSkyMaterial:
			var need_sky_update := (_last_sky_update_progress < 0.0) or (absf(_match_time_progress - _last_sky_update_progress) >= 0.04) or _manual_mood_override
			if need_sky_update:
				_last_sky_update_progress = _match_time_progress
				var psm := env.sky.sky_material as ProceduralSkyMaterial
				psm.sky_top_color = m["sky_top"]
				psm.sky_horizon_color = m["sky_horizon"]
				psm.ground_horizon_color = m["fog_color"]
		elif _web_lite_mode:
			# 网页雅致档：无天空盒，直接用地平线色做低成本纯色背景，昼夜插值零 Cubemap 重烘
			env.background_color = m["sky_horizon"]

	if _water_node and _water_node.material_override is ShaderMaterial:
		var wm := _water_node.material_override as ShaderMaterial
		wm.set_shader_parameter("shallow_color", m["water_shallow"])
		wm.set_shader_parameter("deep_color", m["water_deep"])
		wm.set_shader_parameter("sky_tint", m["water_sky"])
		wm.set_shader_parameter("sparkle_color", m["water_sparkle"])
		wm.set_shader_parameter("sparkle_strength", m["water_sparkle_str"])
		wm.set_shader_parameter("caustics_strength", m["water_caustics"])

	if _god_rays_root and _god_rays_root.visible:
		var sun_yaw: float = (m["sun_rot"] as Vector3).y
		for ray_node in _god_rays_root.get_children():
			if ray_node is MeshInstance3D:
				var rmi := ray_node as MeshInstance3D
				rmi.rotation_degrees = Vector3(0.0, sun_yaw * 0.55, ray_z_deg)
				if rmi.material_override is ShaderMaterial:
					var rm := rmi.material_override as ShaderMaterial
					rm.set_shader_parameter("ray_color", m["ray_color"])
					rm.set_shader_parameter("intensity", m["ray_intensity"])

	_lantern_base_energy = float(m["lantern_light"])
	for l in _lantern_lights:
		if is_instance_valid(l):
			l.light_energy = _lantern_base_energy

	if _lantern_glow_mat == null:
		var glow_mat_path := "res://assets/materials/battle_lantern_glow.tres"
		if ResourceLoader.exists(glow_mat_path):
			_lantern_glow_mat = load(glow_mat_path) as StandardMaterial3D
	if _lantern_glow_mat:
		var g_mul: float = float(m["lantern_glow"])
		_lantern_glow_mat.albedo_color = Color(1.0 * g_mul, 0.62 * g_mul, 0.20 * g_mul, 1.0)

	if _motes_node and _motes_node.visible:
		var mote_mesh: Mesh = null
		if _motes_node is GPUParticles3D:
			mote_mesh = (_motes_node as GPUParticles3D).draw_pass_1
		elif _motes_node is CPUParticles3D:
			mote_mesh = (_motes_node as CPUParticles3D).mesh
		if mote_mesh != null and mote_mesh.surface_get_material(0) is StandardMaterial3D:
			var mm := mote_mesh.surface_get_material(0) as StandardMaterial3D
			mm.emission = m["mote_color"]
			mm.albedo_color = m["mote_color"]

	if _post_rect and _post_rect.material is ShaderMaterial:
		var pm := _post_rect.material as ShaderMaterial
		pm.set_shader_parameter("vignette_intensity", m["vig_intensity"])
		pm.set_shader_parameter("vignette_color", m["vig_color"])
		pm.set_shader_parameter("shadow_tint", m["shadow_tint"])
		pm.set_shader_parameter("highlight_tint", m["highlight_tint"])
		pm.set_shader_parameter("split_tone_strength", m["split_str"])

	_current_spark_emit = spark_emit
	for sm in _brazier_spark_mats:
		if is_instance_valid(sm):
			sm.emission_energy_multiplier = spark_emit

	if _hud_layer and _hud_layer.visible:
		_refresh_hud()


func set_match_time_progress(t: float, reset_manual_override: bool = false) -> void:
	if reset_manual_override:
		_manual_mood_override = false
		_last_sky_update_progress = -1.0
	if _manual_mood_override:
		return
	var clamped_t := clampf(t, 0.0, 1.0)
	# 每 0.0025 进度（约 0.45 秒）平滑更新一次昼夜插值，视觉完全连续且避免每帧 60Hz 重算光照/天空环境
	if not reset_manual_override and _applied_time_progress >= 0.0 and absf(clamped_t - _applied_time_progress) < 0.0025:
		return
	_applied_time_progress = clamped_t
	_match_time_progress = clamped_t

	if clamped_t <= 0.5:
		var w := clampf(clamped_t / 0.5, 0.0, 1.0)
		var m := _lerp_mood_dict(MOODS["day"], MOODS["dusk"], w)
		_apply_mood_dict(m, -24.0, lerpf(1.9, 2.4, w))
	else:
		var w := clampf((clamped_t - 0.5) / 0.5, 0.0, 1.0)
		var m := _lerp_mood_dict(MOODS["dusk"], MOODS["night"], w)
		_apply_mood_dict(m, lerpf(-24.0, 18.0, w), lerpf(2.4, 2.8, w))

	_suppress_mood_setter = true
	mood_index = 0 if clamped_t < 0.25 else (1 if clamped_t < 0.75 else 2)
	_suppress_mood_setter = false


func set_portrait_layout_active(active: bool) -> void:
	if _portrait_layout_active == active:
		return
	_portrait_layout_active = active
	_apply_camera_transform()


var _web_prewarm_refs: Array[Resource] = []

func _prewarm_web_shaders_and_assets() -> void:
	## 网页端在主菜单阶段提前异步/延后帧预热全部战斗着色器、敌兵图集与船只场景，消除实战中首次出招/首波刷兵 120ms 尖峰！
	CombatVFXFactory.prewarm_combat_shaders(self)
	var paths: Array[String] = [
		"res://scenes/placeables/battle_boats/jiajing_ferry_astra.tscn",
		"res://scenes/placeables/battle_boats/enemy_big_ship.tscn",
		"res://scenes/placeables/battle_props/boat_flag_pole.tscn",
		"res://scenes/placeables/battle_props/boat_bow_ornament.tscn",
		"res://assets/sprites/enemy_samurai/enemy_samurai_idle.png",
		"res://assets/sprites/enemy_samurai/enemy_samurai_walk.png",
		"res://assets/sprites/enemy_samurai/enemy_samurai_attack.png",
		"res://assets/sprites/enemy_samurai/enemy_samurai_hurt.png",
		"res://assets/sprites/enemy_samurai/enemy_samurai_death.png",
		"res://assets/sprites/enemy_boatman/enemy_boatman_idle.png",
		"res://assets/sprites/enemy_boatman/enemy_boatman_row.png",
		"res://assets/sprites/enemy_boatman/enemy_boatman_walk.png",
		"res://assets/sprites/enemy_elite/enemy_elite_idle.png",
		"res://assets/sprites/enemy_elite/enemy_elite_walk.png",
		"res://assets/sprites/enemy_elite/enemy_elite_attack.png",
		"res://assets/shaders/selection_border_hd2d.gdshader",
		"res://assets/shaders/current_arrows_hd2d.gdshader",
		"res://assets/shaders/boat_flag_wind_hd2d.gdshader",
	]
	for p in paths:
		if ResourceLoader.exists(p):
			var r := load(p)
			if r != null:
				_web_prewarm_refs.append(r)


func _enforce_web_lite_lighting_and_env() -> void:
	## 网页端极简性能模式：无实时阴影、无天空盒重烘、无雾效、无后期、无光柱/氛围粒子、普通平面水，专注核心玩法丝滑稳帧！
	if _sun:
		_sun.shadow_enabled = false
		_sun.light_color = Color(1.0, 0.96, 0.88)
		_sun.light_energy = 1.15
		_sun.rotation_degrees = Vector3(-42.0, -32.0, 0.0)
	if _fill_light:
		_fill_light.visible = false
		_fill_light.shadow_enabled = false
	for l in _lantern_lights:
		if is_instance_valid(l):
			l.visible = false
	if _god_rays_root:
		_god_rays_root.visible = false
	if _motes_node:
		_motes_node.visible = false
		if _motes_node is GPUParticles3D:
			(_motes_node as GPUParticles3D).emitting = false
		elif _motes_node is CPUParticles3D:
			(_motes_node as CPUParticles3D).emitting = false
	if _post_rect:
		_post_rect.visible = false
	if _world_env and _world_env.environment:
		var env := _world_env.environment
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.66, 0.78, 0.84)
		env.sky = null
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.82, 0.85, 0.88)
		env.ambient_light_energy = 0.78
		env.fog_enabled = false
		env.ssil_enabled = false
		env.ssao_enabled = false
		env.ssr_enabled = false
		env.sdfgi_enabled = false
		env.glow_enabled = false
		env.volumetric_fog_enabled = false
		env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
		env.tonemap_exposure = 1.0
	if _water_node:
		var plain_water := StandardMaterial3D.new()
		plain_water.albedo_color = Color(0.16, 0.45, 0.46, 1.0)
		plain_water.roughness = 0.92
		plain_water.metallic = 0.0
		plain_water.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_water_node.material_override = plain_water
		_water_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if get_viewport() != null:
		var vp := get_viewport()
		vp.msaa_3d = Viewport.MSAA_DISABLED
		vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
		# 重要：Godot 4.4-4.7 Compatibility 渲染器下 scaling_3d_scale < 1.0 会触发 WebGL2 FBO blit + getParameter 严重同步阻塞，Web 必须固定 1.0！
		vp.scaling_3d_scale = 1.0
	if _stage_root:
		var dist_land := _stage_root.get_node_or_null("DistantLandscape") as Node3D
		if dist_land:
			dist_land.visible = false


func _apply_platform_render_fallback() -> void:
	## PC 桌面 Forward+ 原版 100% 保持完整 HD-2D 画质；
	## Web / Android 兼容渲染器保留轻量流动水面、1024/2048 实时阴影、丁达尔光柱、昼夜氛围与活态水乡微动，仅规避不兼容特效与缩放 Bug。
	var method := RenderingServer.get_current_rendering_method()
	_compat_render_mode = (method == "gl_compatibility") or OS.has_feature("web") or OS.has_feature("android") or OS.has_feature("ios")
	if not _compat_render_mode:
		return
	if _web_lite_mode and _stage_root:
		var dist_land := _stage_root.get_node_or_null("DistantLandscape") as Node3D
		if dist_land:
			dist_land.visible = false

	if _web_lite_mode:
		# 网页「流畅优先·雅致档」：关闭丁达尔光柱与浮尘粒子、纯色天空 + 固定环境光 + 关雾效/线性色调映射，
		# 仅保留青碧流动水面、暖色昼夜氛围与微风摇曳，彻底消除 Compatibility 下光柱几何/浮尘粒子/天空 Cubemap 重烘的逐帧高开销。
		if _god_rays_root:
			_god_rays_root.visible = false
		if _fill_light:
			# 固定颜色环境光已承担补光，关闭第二盏方向补光，进一步减少光照通道
			_fill_light.visible = false
			_fill_light.shadow_enabled = false
		if _motes_node:
			_motes_node.visible = false
			if _motes_node is GPUParticles3D:
				(_motes_node as GPUParticles3D).emitting = false
			elif _motes_node is CPUParticles3D:
				(_motes_node as CPUParticles3D).emitting = false
		if _world_env and _world_env.environment:
			var env := _world_env.environment
			env.background_mode = Environment.BG_COLOR
			env.background_color = Color(0.66, 0.78, 0.84)
			env.sky = null
			env.fog_enabled = false
			env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
			env.tonemap_exposure = 1.0
			# 天空盒置空后必须切到固定颜色环境光，避免环境光随天空一起变黑；后续昼夜插值仍通过 _apply_mood_dict 驱动 ambient_color/energy
			env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			env.ambient_light_color = Color(0.82, 0.85, 0.88)
			env.ambient_light_energy = 0.78

	# 1. 环境效果安全降级（关闭兼容模式不支持或高开销的 SSIL/SSAO/SSR/SDFGI）
	if _world_env and _world_env.environment:
		var env := _world_env.environment
		env.ssil_enabled = false
		env.ssao_enabled = false
		env.ssr_enabled = false
		env.sdfgi_enabled = false
		env.glow_enabled = false
		env.volumetric_fog_enabled = false

	# 2. 关闭依赖 screen_texture mipmap 的全屏后期遮罩，防止 WebGL2/移动端黑屏
	if _post_rect:
		_post_rect.visible = false

	# 3. 关闭 3D 景深模糊（Compatibility 不支持或开销过大）
	_dof_on = false
	if _camera and _camera.attributes is CameraAttributesPractical:
		var attrs := _camera.attributes as CameraAttributesPractical
		attrs.dof_blur_far_enabled = false
		attrs.dof_blur_near_enabled = false

	# 4. 水面切换为 100% 兼容 WebGL2/ES3 的纯程序化细腻青碧流水着色器（不读 depth_texture / screen_texture，零黑屏、无粗斑）
	if _water_node:
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, specular_schlick_ggx;

uniform vec4 shallow_color : source_color = vec4(0.11, 0.31, 0.32, 1.0);
uniform vec4 deep_color : source_color = vec4(0.025, 0.095, 0.145, 1.0);
uniform vec4 sky_tint : source_color = vec4(0.46, 0.66, 0.78, 1.0);
uniform vec4 sparkle_color : source_color = vec4(0.95, 0.90, 0.76, 1.0);
uniform float flow_speed = 0.24;
uniform float wave_amp = 0.010;
uniform float sparkle_strength = 0.45;
uniform float caustics_strength = 0.20;

varying vec3 v_world_pos;

float wave_h(vec2 xz, float t) {
	float ft = t * (0.9 + flow_speed * 2.4);
	float w1 = sin(xz.y * 1.15 - ft + sin(xz.x * 0.65) * 0.7);
	float w2 = cos(xz.x * 2.35 + xz.y * 1.85 - ft * 1.35);
	float w3 = sin(xz.x * 4.80 - xz.y * 5.60 - ft * 1.80);
	return (w1 * 0.42 + w2 * 0.34 + w3 * 0.24) * 0.5 + 0.5;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	VERTEX.y += (wave_h(v_world_pos.xz, TIME) - 0.5) * wave_amp * 1.5;
}

void fragment() {
	vec2 xz = v_world_pos.xz;
	float h = wave_h(xz, TIME);
	float bank_edge = smoothstep(13.5, 20.0, abs(xz.x));
	vec3 base_col = mix(deep_color.rgb, shallow_color.rgb, clamp(0.24 + h * 0.22 + bank_edge * 0.44, 0.0, 1.0));
	float crest = smoothstep(0.76, 0.98, h);
	vec3 col = mix(base_col, sky_tint.rgb, 0.08 + crest * 0.12);
	col += sparkle_color.rgb * pow(crest, 3.0) * sparkle_strength * 0.18;
	// 岸线淡白水沫
	float foam = smoothstep(19.0, 20.0, abs(xz.x)) * (0.45 + 0.55 * h);
	col = mix(col, vec3(0.84, 0.90, 0.89), clamp(foam * 0.68, 0.0, 0.78));
	ALBEDO = col;
	ROUGHNESS = 0.42;
	METALLIC = 0.02;
	ALPHA = 0.94;
}
"""
		var wm := ShaderMaterial.new()
		wm.shader = sh
		_water_node.material_override = wm

	# 5. 保留完整画面质感（光柱、太阳实时阴影、流动水面、活态水乡微动全部保留），锁定 scaling_3d_scale=1.0 规避 WebGL2 FBO 阻塞缺陷
	if get_viewport() != null:
		var vp := get_viewport()
		vp.msaa_3d = Viewport.MSAA_DISABLED
		vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
		vp.scaling_3d_scale = 1.0
	if _sun:
		if _web_lite_mode:
			# 网页端只保留第一档画质（流动水面/光柱/昼夜/活态水乡），关闭实时阴影以获得极致顺滑帧率
			_sun.shadow_enabled = false
		else:
			_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
			_sun.shadow_blur = 0.6
	if _fill_light:
		_fill_light.shadow_enabled = false
	for l in _lantern_lights:
		if is_instance_valid(l):
			l.visible = false

	# 6. 将场景自带的 FloatingMotes GPUParticles3D 替换为等价 CPUParticles3D，彻底清零 WebGL2 Transform Feedback 同步开销（网页雅致档已直接隐藏浮尘，跳过转换）
	if not _web_lite_mode and _motes_node is GPUParticles3D:
		var old_gp := _motes_node as GPUParticles3D
		var cp_motes := CPUParticles3D.new()
		cp_motes.name = "FloatingMotesCPU"
		cp_motes.transform = old_gp.transform
		cp_motes.amount = mini(old_gp.amount, 18)
		cp_motes.lifetime = old_gp.lifetime
		cp_motes.preprocess = minf(old_gp.preprocess, 2.0)
		cp_motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cp_motes.mesh = old_gp.draw_pass_1
		cp_motes.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		cp_motes.emission_box_extents = Vector3(22.0, 5.0, 18.0)
		cp_motes.direction = Vector3(0.2, 0.4, 0.1).normalized()
		cp_motes.spread = 45.0
		cp_motes.initial_velocity_min = 0.15
		cp_motes.initial_velocity_max = 0.45
		cp_motes.gravity = Vector3(0.0, 0.04, 0.0)
		cp_motes.scale_amount_min = 0.7
		cp_motes.scale_amount_max = 1.3
		var motes_parent := old_gp.get_parent()
		if motes_parent != null:
			motes_parent.add_child(cp_motes)
		old_gp.emitting = false
		old_gp.visible = false
		_motes_node = cp_motes


func _apply_camera_transform() -> void:
	if not _camera:
		return
	var shake := Vector3.ZERO
	if _impact_ctrl and _impact_ctrl.has_method("get_camera_shake_offset"):
		shake = _impact_ctrl.call("get_camera_shake_offset")

	var eff_pitch := _cam_pitch_deg
	var eff_dist := _cam_distance
	var eff_fov := _cam_fov
	var eff_target := _cam_target
	_camera.keep_aspect = Camera3D.KEEP_HEIGHT

	var yaw := deg_to_rad(_cam_yaw_deg)
	var pitch := deg_to_rad(eff_pitch)
	var horiz := eff_dist * cos(pitch)
	var offset := Vector3(sin(yaw) * horiz, eff_dist * sin(pitch), cos(yaw) * horiz)
	_camera.fov = eff_fov
	_camera.position = eff_target + offset + shake
	_camera.look_at(eff_target + shake * 0.45, Vector3.UP)

	var attrs := _camera.attributes as CameraAttributesPractical
	if attrs:
		var use_dof := _dof_on and not _compat_render_mode
		attrs.dof_blur_far_enabled = use_dof
		attrs.dof_blur_near_enabled = use_dof
		if use_dof:
			if _cam_fov <= 12.0 or (_battle_match_active and not _free_cam_debug):
				# 精准收紧至战场真实纵深（90m 机位下：近景 <= 74m 柔焦，远景 >= 107m 柔焦，保护河道主战场与右侧战旗 100% 锐利）
				attrs.dof_blur_far_distance = _cam_distance * 1.19
				attrs.dof_blur_far_transition = maxf(_cam_distance * 0.16, 6.0)
				attrs.dof_blur_near_distance = maxf(_cam_distance * 0.82, 2.0)
				attrs.dof_blur_near_transition = maxf(_cam_distance * 0.14, 4.0)
				attrs.dof_blur_amount = 0.24
			else:
				attrs.dof_blur_far_distance = _cam_distance * 1.18
				attrs.dof_blur_far_transition = maxf(_cam_distance * 0.42, 5.0)
				attrs.dof_blur_near_distance = maxf(_cam_distance * 0.78, 1.8)
				attrs.dof_blur_near_transition = maxf(_cam_distance * 0.28, 3.0)
				attrs.dof_blur_amount = clampf(0.115 + (22.0 / maxf(_cam_distance, 12.0)) * 0.022, 0.11, 0.145)


func _apply_preset(idx: int) -> void:
	var p: Dictionary = PRESETS[clampi(idx, 0, PRESETS.size() - 1)]
	_cam_target = p["target"]
	_cam_yaw_deg = p["yaw"]
	_cam_pitch_deg = p["pitch"]
	_cam_distance = p["dist"]
	_cam_fov = p["fov"]
	if idx == 0:
		_match_cam_pitch_deg = float(p["pitch"])
		_match_cam_fov = float(p["fov"])
		_match_cam_distance = float(p["dist"])
		_match_cam_target_z = (p["target"] as Vector3).z
	_apply_camera_transform()


func get_match_camera_settings() -> Dictionary:
	return {
		"pitch": _match_cam_pitch_deg,
		"fov": _match_cam_fov,
		"dist": _match_cam_distance,
		"target_z": _match_cam_target_z,
	}


func set_match_camera_settings(pitch_deg: float, fov_deg: float, dist: float, target_z: float) -> void:
	var prev_z := _match_cam_target_z
	_match_cam_pitch_deg = clampf(pitch_deg, 12.0, 60.0)
	_match_cam_fov = clampf(fov_deg, 6.0, 21.0)
	_match_cam_distance = clampf(dist, 24.0, 90.0)
	_match_cam_target_z = clampf(target_z, -12.0, 0.0)
	if not _free_cam_debug:
		_cam_pitch_deg = _match_cam_pitch_deg
		_cam_fov = _match_cam_fov
		_cam_distance = _match_cam_distance
		_cam_target.z += (_match_cam_target_z - prev_z)
		_apply_camera_transform()


func reset_match_camera_settings() -> Dictionary:
	var p: Dictionary = PRESETS[0]
	var t: Vector3 = p["target"]
	set_match_camera_settings(float(p["pitch"]), float(p["fov"]), float(p["dist"]), t.z)
	return get_match_camera_settings()


func _refresh_hud() -> void:
	if not _hud_label:
		return
	var mood_txt: String = MOODS[MOOD_KEYS[mood_index]]["label"]
	var gate_txt := "半开" if abs(_gate_target_y - _gate_y_half) < 0.1 else ("全开" if _gate_target_y > 2.0 else "关闭")
	var mode_txt := "操控汤和(Tab切自由镜头)" if _control_tanghe else "自由镜头(Tab切操控汤和)"
	var height_txt := "岸顶1.15m" if _on_bank_height else "甲板0.48m"
	var actor_txt := ""
	if _tanghe_actor and _tanghe_actor.has_method("get_status_summary"):
		actor_txt = "  | 汤和: " + str(_tanghe_actor.call("get_status_summary"))
	var am := get_node_or_null("/root/AudioManager")
	var audio_txt := "静音" if (am and am.has_method("is_muted") and bool(am.call("is_muted"))) else "开"
	var bgm_txt := "关" if (am and am.has_method("is_bgm_muted") and bool(am.call("is_bgm_muted"))) else "开"
	_hud_label.text = (
		"《一舟两岸》1558 永昌堡主战场 · 汤和动作测试  [%s]  [时段(T): %s]%s\n" % [mode_txt, mood_txt, actor_txt]
		+ "[WASD/方向键]8向移动 [Shift]疾跑 [J]挥剑 [I]踢击/空中飞踢 [K]跳跃 [L]闪避 [B]判定范围:%s [V]重置靶子 [F9]试看黑白闪 [H]高度:%s\n" % ["开" if _show_hitbox_debug else "关", height_txt]
		+ "[F1~F4]机位 [G]网格:%s [空格]北水闸(%s) [M]总音:%s [N]音乐:%s [右键拖拽]旋转 [滚轮]缩放 [1]景深:%s [2]雾:%s" % ["开" if show_grid_guides else "关", gate_txt, audio_txt, bgm_txt, "开" if _dof_on else "关", "开" if _fog_on else "关"]
	)


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	_phys_time += delta
	if _watergate_leaf:
		_watergate_leaf.position.y = lerpf(_watergate_leaf.position.y, _gate_target_y, 1.0 - exp(-4.5 * delta))

	for i in range(_ref_ferries.size()):
		var f := _ref_ferries[i]
		f.position.y = WATER_Y + sin(_phys_time * 1.45 + float(i) * 1.7) * 0.012


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	_time += delta

	if not _compat_render_mode:
		for i in range(_lantern_lights.size()):
			# 多正弦有机火光呼吸摇曳（借鉴 Octopath lantern_flicker，暖光温润不频闪）
			var ph := float(i) * 1.93
			var flick := 1.0 + sin(_time * 2.4 + ph) * 0.065 + sin(_time * 5.1 + ph * 1.7) * 0.035 + sin(_time * 8.7 + ph * 0.6) * 0.018
			_lantern_lights[i].light_energy = _lantern_base_energy * flick

	if _web_lite_mode:
		# 网页单线程主循环：活态水乡微动减频至 1/2 帧率，砍半逐帧 GDScript 变换开销，视觉几乎无感
		_web_lite_fx_tick += 1
		_update_living_diorama_fx(delta, (_web_lite_fx_tick & 1) == 0)
	else:
		_update_living_diorama_fx(delta)

	if _battle_match_active and not _free_cam_debug:
		if _web_lite_mode:
			# 网页极简模式：锁定完全静止清晰全景镜头（彻底消除镜头微移导致的墙面砖缝闪烁），仅在有震屏时微调
			if _impact_ctrl != null and _impact_ctrl.has_method("get_camera_shake_offset"):
				var sk: Vector3 = _impact_ctrl.call("get_camera_shake_offset")
				if sk.length_squared() > 0.00001:
					_apply_camera_transform()
			return
		# 透视斜角满屏全景 + 弹性微跟随（支持暂停设置页实时调参，顶边城墙遮挡不露外、4 港湾与防线常驻屏内）
		var base_p: Dictionary = PRESETS[0]
		var base_target := Vector3((base_p["target"] as Vector3).x, (base_p["target"] as Vector3).y, _match_cam_target_z)
		var desired_target := base_target
		var desired_yaw := 0.0
		if _tanghe_actor and is_instance_valid(_tanghe_actor):
			var tpos: Vector3 = _tanghe_actor.get_global_transform_interpolated().origin
			var lead_x := clampf(tpos.x * 0.04, -0.65, 0.65)
			var lead_z := clampf(tpos.z * 0.05, -0.85, 0.85)
			desired_target = base_target + Vector3(lead_x, 0.0, lead_z)
			desired_yaw = -lead_x * 0.16
		var smooth_k := 1.0 - exp(-6.5 * delta)
		_cam_target = _cam_target.lerp(desired_target, smooth_k)
		_cam_yaw_deg = lerpf(_cam_yaw_deg, desired_yaw, smooth_k)
		_cam_pitch_deg = _match_cam_pitch_deg
		_cam_fov = _match_cam_fov
		_cam_distance = _match_cam_distance
		_apply_camera_transform()
		return

	if _control_tanghe and _tanghe_actor and not _capture_mode:
		# 使用物理插值后的实时渲染坐标 + 帧率无关指数平滑，彻底消除 60Hz 物理帧与高刷渲染帧不同步造成的移动抖动！
		var interp_pos: Vector3 = _tanghe_actor.get_global_transform_interpolated().origin
		var desired := interp_pos + Vector3(0.0, 0.75, 0.0)
		var smooth_w := 1.0 - exp(-10.0 * delta)
		_cam_target = _cam_target.lerp(desired, smooth_w)
		if Input.is_key_pressed(KEY_Q):
			_cam_yaw_deg -= 40.0 * delta
		if Input.is_key_pressed(KEY_E):
			_cam_yaw_deg += 40.0 * delta
		_apply_camera_transform()
		if _tanghe_actor.has_method("get_status_summary"):
			var st := str(_tanghe_actor.call("get_status_summary"))
			if st != _last_actor_status:
				_last_actor_status = st
				_refresh_hud()
	elif not _capture_mode:
		var pan_speed := 14.0 * delta
		var forward := Vector3(-sin(deg_to_rad(_cam_yaw_deg)), 0.0, -cos(deg_to_rad(_cam_yaw_deg)))
		var right := Vector3(cos(deg_to_rad(_cam_yaw_deg)), 0.0, -sin(deg_to_rad(_cam_yaw_deg)))
		var moved := false
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			_cam_target += forward * pan_speed; moved = true
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			_cam_target -= forward * pan_speed; moved = true
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			_cam_target -= right * pan_speed; moved = true
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			_cam_target += right * pan_speed; moved = true
		if Input.is_key_pressed(KEY_Q):
			_cam_yaw_deg -= 40.0 * delta; moved = true
		if Input.is_key_pressed(KEY_E):
			_cam_yaw_deg += 40.0 * delta; moved = true
		var has_shake := _impact_ctrl != null and _impact_ctrl.has_method("get_camera_shake_offset") and (_impact_ctrl.call("get_camera_shake_offset") as Vector3).length_squared() > 0.00001
		if moved or has_shake:
			_apply_camera_transform()


func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint():
		return
	var allow_preview_mouse := (not _battle_match_active) or _free_cam_debug
	if allow_preview_mouse and event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_rmb_dragging = event.pressed
		elif event.button_index == MOUSE_BUTTON_MIDDLE:
			_mmb_dragging = event.pressed
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_cam_distance = clampf(_cam_distance - maxf(2.0, _cam_distance * 0.06), 10.0, 320.0)
			_apply_camera_transform()
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_cam_distance = clampf(_cam_distance + maxf(2.0, _cam_distance * 0.06), 10.0, 320.0)
			_apply_camera_transform()
	elif allow_preview_mouse and event is InputEventMouseMotion:
		if _rmb_dragging:
			_cam_yaw_deg -= event.relative.x * 0.25
			_cam_pitch_deg = clampf(_cam_pitch_deg + event.relative.y * 0.20, 12.0, 85.0)
			_apply_camera_transform()
		elif _mmb_dragging:
			var pan_scale := _cam_distance * 0.0016
			var forward := Vector3(-sin(deg_to_rad(_cam_yaw_deg)), 0.0, -cos(deg_to_rad(_cam_yaw_deg)))
			var right := Vector3(cos(deg_to_rad(_cam_yaw_deg)), 0.0, -sin(deg_to_rad(_cam_yaw_deg)))
			_cam_target -= right * (event.relative.x * pan_scale)
			_cam_target += forward * (event.relative.y * pan_scale)
			_apply_camera_transform()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_TAB:
				if not _battle_match_active or _free_cam_debug:
					set_tanghe_control_mode(not _control_tanghe)
			KEY_H:
				if _tanghe_actor and _tanghe_actor.has_method("teleport_to"):
					_on_bank_height = not _on_bank_height
					var dest := Vector3(-15.0, BANK_Y, 15.0) if _on_bank_height else Vector3(0.0, PIER_TOP_Y, -2.5)
					_tanghe_actor.call("teleport_to", dest)
					_refresh_hud()
			KEY_V:
				for d in get_tree().get_nodes_in_group("combat_enemies"):
					if is_instance_valid(d) and d.has_method("reset_dummy"):
						d.call("reset_dummy")
				var am_v := get_node_or_null("/root/AudioManager")
				if am_v and am_v.has_method("play_sfx"):
					am_v.call("play_sfx", "ui_click")
			KEY_B:
				_show_hitbox_debug = not _show_hitbox_debug
				if _tanghe_actor and _tanghe_actor.has_method("set_hitbox_debug"):
					_tanghe_actor.call("set_hitbox_debug", _show_hitbox_debug)
				for d in get_tree().get_nodes_in_group("combat_enemies"):
					if is_instance_valid(d) and d.has_method("set_hitbox_debug"):
						d.call("set_hitbox_debug", _show_hitbox_debug)
				var am_b := get_node_or_null("/root/AudioManager")
				if am_b and am_b.has_method("play_sfx"):
					am_b.call("play_sfx", "ui_click")
				_refresh_hud()
			KEY_M:
				var am_m := get_node_or_null("/root/AudioManager")
				if am_m and am_m.has_method("toggle_mute"):
					var now_muted := bool(am_m.call("toggle_mute"))
					if not now_muted and am_m.has_method("play_sfx"):
						am_m.call("play_sfx", "ui_click")
				_refresh_hud()
			KEY_N:
				var am_n := get_node_or_null("/root/AudioManager")
				if am_n and am_n.has_method("toggle_bgm_mute"):
					am_n.call("toggle_bgm_mute")
				if am_n and am_n.has_method("play_sfx"):
					am_n.call("play_sfx", "ui_click")
				_refresh_hud()
			KEY_F9:
				if _impact_ctrl and _impact_ctrl.has_method("trigger_hit_impact"):
					var p := _tanghe_actor.global_position + Vector3(0.0, 0.75, 0.0) if _tanghe_actor else _cam_target
					_impact_ctrl.call("trigger_hit_impact", p, true, true)
					var am_f9 := get_node_or_null("/root/AudioManager")
					if am_f9 and am_f9.has_method("play_sfx"):
						am_f9.call("play_sfx", "kick_hit_kill_impact")
						am_f9.call("play_sfx", "kill_shockwave_boom")
			KEY_T:
				_manual_mood_override = true
				_applied_time_progress = -1.0
				mood_index = (mood_index + 1) % MOOD_KEYS.size()
			KEY_G:
				show_grid_guides = not show_grid_guides
				_refresh_hud()
			KEY_SPACE:
				if _battle_match_active:
					return
				if abs(_gate_target_y - _gate_y_half) < 0.1:
					set_watergate_state("open")
				elif _gate_target_y > 2.0:
					set_watergate_state("closed")
				else:
					set_watergate_state("half")
				var am_sp := get_node_or_null("/root/AudioManager")
				if am_sp and am_sp.has_method("play_sfx"):
					am_sp.call("play_sfx", "watergate_mech")
			KEY_1:
				_dof_on = not _dof_on
				_apply_camera_transform()
				_refresh_hud()
			KEY_2:
				_fog_on = not _fog_on
				if _world_env and _world_env.environment:
					_world_env.environment.fog_enabled = _fog_on
				_refresh_hud()
			KEY_F1:
				if _battle_match_active:
					_free_cam_debug = not _free_cam_debug
					_rmb_dragging = false
					_mmb_dragging = false
					if _hud_layer:
						_hud_layer.visible = _free_cam_debug
					if _free_cam_debug:
						set_tanghe_control_mode(false)
					else:
						_apply_preset(0)
						set_tanghe_control_mode(true)
				else:
					set_tanghe_control_mode(false)
					_apply_preset(0)
			KEY_R:
				if not _control_tanghe:
					_apply_preset(0)
			KEY_F2:
				set_tanghe_control_mode(false)
				_apply_preset(1)
			KEY_F3:
				set_tanghe_control_mode(false)
				_apply_preset(2)
			KEY_F4:
				set_tanghe_control_mode(false)
				_apply_preset(3)


func _run_battle_capture() -> void:
	if _hud_layer:
		_hud_layer.visible = false
	var out_dir := ProjectSettings.globalize_path("res://preview_shots")
	DirAccess.make_dir_recursive_absolute(out_dir)

	var shots := [
		{"mood": 0, "preset": 0, "grid": false, "file": "battle_01_永昌堡主战场_默认全景.png"},
		{"mood": 0, "preset": 1, "grid": false, "file": "battle_02_河道码头与渡船近景.png"},
		{"mood": 0, "preset": 2, "grid": false, "file": "battle_03_北水门与抢建缺口近景.png"},
		{"mood": 1, "preset": 0, "grid": false, "file": "battle_04_永昌堡主战场_暮色氛围.png"},
	]
	for s in shots:
		mood_index = s["mood"]
		show_grid_guides = s["grid"]
		_apply_preset(s["preset"])
		for _f in range(12):
			await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		var save_path := out_dir.path_join(s["file"])
		img.save_png(save_path)
		print("[BATTLE_SHOT] ", save_path)

	get_tree().quit(0)


func _run_vfx_verify_capture() -> void:
	## 自动化截屏核验全套战斗特效：1.挥剑刀光+血花 2.疾跑破风+残影+扬尘 3.黑白闪漫画冲击帧(黑底/白底) 4.完美飞踢斩杀冲击波环+冒烟弹飞
	if _hud_layer:
		_hud_layer.visible = false
	var out_dir := ProjectSettings.globalize_path("res://preview_shots")
	DirAccess.make_dir_recursive_absolute(out_dir)

	mood_index = 0
	show_grid_guides = false

	var focus_center := Vector3(-6.0, 0.9, 11.2)
	_cam_target = focus_center
	_cam_yaw_deg = 12.0
	_cam_pitch_deg = 30.0
	_cam_distance = 10.6
	_cam_fov = 30.0
	_apply_camera_transform()

	var actor := _tanghe_actor
	if actor:
		actor.set("player_controlled", false)
		actor.global_position = Vector3(-6.25, 0.48, 11.75)
		actor.call("set_ground_height", 0.48)
		actor.call("set_facing_from_xz", 0.0, -1.0)
		actor.call("play_action", "attack", true)

	for _i in range(4):
		await get_tree().process_frame

	# Shot 1: 挥剑立体斜劈刀光 - 面朝正右 E（检验贴手起刀 + 彻底解决侧面纸片一条缝！）
	if actor:
		actor.global_position = Vector3(-12.6, 1.15, 7.5)
		actor.call("set_ground_height", 1.15)
		actor.call("set_facing_from_xz", 1.0, 0.0)
		actor.call("play_action", "attack", true)
		actor.set("preview_frame_col", 2)
	_cam_target = Vector3(-11.9, 1.80, 7.4)
	_cam_yaw_deg = 0.0
	_cam_pitch_deg = 30.0
	_cam_distance = 8.4
	_apply_camera_transform()
	CombatVFXFactory.spawn_sword_slash(_stage_root, Vector3(-12.6, 1.75, 7.5), Vector3(1.0, 0.0, 0.0), 1.50, 105.0, 1.0, 0.55)
	for _i in range(6):
		await get_tree().process_frame
	var img1 := get_viewport().get_texture().get_image()
	img1.save_png(out_dir.path_join("vfx_verify_01_刀光边界与受击血花.png"))
	print("[VFX_VERIFY] 01 saved (right-facing peak)")

	# 紧接着再等 9 帧拍下同一道刀光的残影渐隐中后段！
	for _i in range(9):
		await get_tree().process_frame
	var img1b := get_viewport().get_texture().get_image()
	img1b.save_png(out_dir.path_join("vfx_verify_01b_刀光残影渐隐阶段.png"))
	print("[VFX_VERIFY] 01b saved (right-facing fade trail)")

	# 再拍一张斜前方（SE）贴手挥剑，验证多角度饱满度
	for _i in range(20):
		await get_tree().process_frame
	if actor:
		actor.call("set_facing_from_xz", 0.55, 0.84)
		actor.call("play_action", "attack", true)
		actor.set("preview_frame_col", 2)
	CombatVFXFactory.spawn_sword_slash(_stage_root, Vector3(-12.6, 1.93, 7.5), Vector3(0.55, 0.0, 0.84), 1.50, 105.0, 1.0, 0.55)
	for _i in range(6):
		await get_tree().process_frame
	var img1c := get_viewport().get_texture().get_image()
	img1c.save_png(out_dir.path_join("vfx_verify_01c_刀光斜前视角.png"))
	print("[VFX_VERIFY] 01c saved (front-right angle)")

	for _i in range(28):
		await get_tree().process_frame

	# Shot 2: 疾跑身后破风气浪 + 像素残影 + 脚底扬尘（开阔西岸青石广场，零遮挡）
	if actor:
		actor.global_position = Vector3(-11.4, 1.15, 7.6)
		actor.call("set_ground_height", 1.15)
		actor.call("set_facing_from_xz", -1.0, 0.0)
		actor.call("play_action", "sprint", true)
	_cam_target = Vector3(-12.8, 1.75, 6.8)
	_cam_yaw_deg = 12.0
	_cam_pitch_deg = 28.0
	_cam_distance = 10.6
	_apply_camera_transform()

	var spr := actor.get_node_or_null("PixelSprite") as Sprite3D if actor else null
	for k in range(3):
		if actor and spr:
			actor.global_position = Vector3(-11.4 - float(k) * 0.65, 1.15, 7.6)
			CombatVFXFactory.spawn_afterimage(_stage_root, spr, Color(0.95, 0.26, 0.20, 0.45 + float(k) * 0.12), 0.65)
			CombatVFXFactory.spawn_sprint_wind_streak(_stage_root, actor.global_position, Vector3(-1.0, 0.0, 0.0))
			CombatVFXFactory.spawn_sprint_wind_streak(_stage_root, actor.global_position, Vector3(-1.0, 0.0, 0.0))
			CombatVFXFactory.spawn_foot_dust(_stage_root, actor.global_position, Vector3(-1.0, 0.0, 0.0), 1.35, false)
	if actor:
		actor.global_position = Vector3(-13.4, 1.15, 7.6)
	for _i in range(3):
		await get_tree().process_frame
	var img2 := get_viewport().get_texture().get_image()
	img2.save_png(out_dir.path_join("vfx_verify_02_疾跑破风残影与扬尘.png"))
	print("[VFX_VERIFY] 02 saved")

	for _i in range(28):
		await get_tree().process_frame

	# Shot 3: 完美飞踢+斩杀 -> 地面范围冲击波环 + 大十字星芒 + 血花（开阔广场零遮挡）
	var kick_hit_pos := Vector3(-12.6, 1.85, 5.4)
	if actor:
		actor.global_position = Vector3(-12.0, 1.48, 6.0)
		actor.call("set_facing_from_xz", -0.65, -0.75)
		actor.call("play_action", "flying_kick", true)
		actor.set("preview_frame_col", 2)
	_cam_target = Vector3(-12.6, 1.75, 5.8)
	_cam_yaw_deg = 16.0
	_cam_pitch_deg = 29.0
	_cam_distance = 11.4
	_apply_camera_transform()

	CombatVFXFactory.spawn_shockwave_ring(_stage_root, Vector3(-12.6, 1.15, 5.4), 3.6, 0.65)
	CombatVFXFactory.spawn_hit_burst(_stage_root, kick_hit_pos, Vector3(-0.65, 0.0, -0.75), "kill_combo")
	for _i in range(5):
		await get_tree().process_frame
	var img3 := get_viewport().get_texture().get_image()
	img3.save_png(out_dir.path_join("vfx_verify_03_完美飞踢斩杀冲击波.png"))
	print("[VFX_VERIFY] 03 saved")

	# Shot 4 & 5: 动漫级黑白闪漫画冲击帧（黑底白墨帧 & 白底黑墨帧）
	if _impact_ctrl and _impact_ctrl.has_method("force_preview_frame"):
		_impact_ctrl.call("force_preview_frame", kick_hit_pos, 0.25, true, 0.95)
		for _i in range(3):
			await get_tree().process_frame
		var img4 := get_viewport().get_texture().get_image()
		img4.save_png(out_dir.path_join("vfx_verify_04_黑白闪冲击帧_黑底反转.png"))
		print("[VFX_VERIFY] 04 saved")

		_impact_ctrl.call("force_preview_frame", kick_hit_pos, 0.55, false, 0.95)
		for _i in range(3):
			await get_tree().process_frame
		var img5 := get_viewport().get_texture().get_image()
		img5.save_png(out_dir.path_join("vfx_verify_05_黑白闪冲击帧_白底墨线.png"))
		print("[VFX_VERIFY] 05 saved")
		_impact_ctrl.call("clear_preview_frame")

	# Shot 6: 打开 B 键判定范围可视化（绿=挥剑扇形、浅蓝=贴身保底、橙=飞踢圈、黄=敌人受击圈）
	if actor:
		actor.global_position = Vector3(-12.5, 1.15, 7.2)
		actor.call("set_ground_height", 1.15)
		actor.call("set_facing_from_xz", -0.35, -0.93)
		actor.call("play_action", "idle", true)
		actor.call("set_hitbox_debug", true)
	for d in get_tree().get_nodes_in_group("combat_enemies"):
		if is_instance_valid(d) and d.has_method("set_hitbox_debug"):
			d.call("set_hitbox_debug", true)
	_cam_target = Vector3(-12.6, 1.4, 6.4)
	_cam_yaw_deg = 16.0
	_cam_pitch_deg = 34.0
	_cam_distance = 10.5
	_apply_camera_transform()
	for _i in range(4):
		await get_tree().process_frame
	var img6 := get_viewport().get_texture().get_image()
	img6.save_png(out_dir.path_join("vfx_verify_06_攻击判定范围调试可视化.png"))
	print("[VFX_VERIFY] 06 saved")

	# Shot 7: 闪避瞬步残影与青白无敌辉光
	if actor:
		actor.call("set_hitbox_debug", false)
		actor.global_position = Vector3(-11.4, 1.15, 7.6)
		actor.call("set_ground_height", 1.15)
		actor.call("set_facing_from_xz", -1.0, 0.0)
		actor.call("play_action", "sprint", true)
	for d in get_tree().get_nodes_in_group("combat_enemies"):
		if is_instance_valid(d) and d.has_method("set_hitbox_debug"):
			d.call("set_hitbox_debug", false)
	_cam_target = Vector3(-12.8, 1.70, 7.3)
	_cam_yaw_deg = 8.0
	_cam_pitch_deg = 28.0
	_cam_distance = 10.2
	_apply_camera_transform()
	CombatVFXFactory.spawn_dodge_burst(_stage_root, Vector3(-11.4, 1.15, 7.6), Vector3(-1.0, 0.0, 0.0))
	var spr_d := actor.get_node_or_null("PixelSprite") as Sprite3D if actor else null
	for k in range(4):
		if actor and spr_d:
			actor.global_position = Vector3(-11.4 - float(k) * 0.50, 1.15, 7.6)
			CombatVFXFactory.spawn_afterimage(_stage_root, spr_d, Color(0.54, 0.93, 1.0, 0.35 + float(k) * 0.14), 0.65)
			CombatVFXFactory.spawn_sprint_wind_streak(_stage_root, actor.global_position, Vector3(-1.0, 0.0, 0.0), Color(0.60, 0.96, 1.0, 0.85))
	if actor:
		actor.global_position = Vector3(-13.45, 1.15, 7.6)
		actor.call("_set_invincible_visual", 0.55)
	for _i in range(3):
		await get_tree().process_frame
	var img7 := get_viewport().get_texture().get_image()
	img7.save_png(out_dir.path_join("vfx_verify_07_闪避瞬步残影与无敌辉光.png"))
	print("[VFX_VERIFY] 07 saved")

	get_tree().quit(0)


func _run_match_smoke_test() -> void:
	for _i in range(4):
		await get_tree().physics_frame
	if _match_manager == null:
		push_error("[SMOKE_TEST] BattleMatchManager 未初始化")
		get_tree().quit(1)
		return
	var res: Dictionary = _match_manager.run_smoke_test()
	print("[SMOKE_TEST_RESULT] ", JSON.stringify(res))
	if bool(res.get("passed", false)):
		print("[SMOKE_TEST] PASS")
		get_tree().quit(0)
	else:
		push_error("[SMOKE_TEST] FAIL: " + str(res.get("errors", [])))
		get_tree().quit(1)


func _run_match_verify_capture() -> void:
	var out_dir := ProjectSettings.globalize_path("res://preview_shots")
	DirAccess.make_dir_recursive_absolute(out_dir)

	mood_index = 0
	show_grid_guides = false
	_apply_preset(0)
	if _hud_layer:
		_hud_layer.visible = false

	# 截屏 1：对局开局全景与完整 HUD
	for _i in range(16):
		await get_tree().process_frame
	var img1 := get_viewport().get_texture().get_image()
	var p1 := out_dir.path_join("match_01_对局开局全景与HUD.png")
	img1.save_png(p1)
	print("[MATCH_SHOT] ", p1)

	# 截屏 2：P2 选中己方船显示绿色轴向高亮格 + 敌船/敌兵入闸交战
	if _match_manager:
		_match_manager.setup_verify_shot_2()
	for _i in range(14):
		await get_tree().process_frame
	var img2 := get_viewport().get_texture().get_image()
	var p2 := out_dir.path_join("match_02_控船高亮与敌船入闸.png")
	img2.save_png(p2)
	print("[MATCH_SHOT] ", p2)

	get_tree().quit(0)


func _send_joy_button(button_index: int, device: int = 0) -> void:
	## 自动化核验专用：注入一次真实手柄按键（按下 + 抬起），走标准 Input 管线。
	var press := InputEventJoypadButton.new()
	press.device = device
	press.button_index = button_index
	press.pressed = true
	Input.parse_input_event(press)
	var release := InputEventJoypadButton.new()
	release.device = device
	release.button_index = button_index
	release.pressed = false
	Input.parse_input_event(release)


func _run_pause_verify_capture() -> void:
	## 暂停设置页手柄导航专项核验：用真实十字键事件复现用户截图路径
	## 「横移到重新开始 → 连按上移到透视视野」，断言全页始终只有一处高亮、且无原生焦点残留，
	## 同时输出两张实机截屏供目视验收。
	var out_dir := ProjectSettings.globalize_path("res://preview_shots")
	DirAccess.make_dir_recursive_absolute(out_dir)

	mood_index = 0
	show_grid_guides = false
	_apply_preset(0)
	for _i in range(14):
		await get_tree().process_frame

	var hud: BattleHUD = null
	if _match_manager != null and is_instance_valid(_match_manager.hud):
		hud = _match_manager.hud
	if hud == null:
		push_error("[PAUSE_VERIFY] BattleHUD 未初始化")
		get_tree().quit(1)
		return

	var checks: Array[Dictionary] = []
	_send_joy_button(JOY_BUTTON_START)
	await get_tree().process_frame
	await get_tree().process_frame
	# 把鼠标挪到左上角空白处，避免鼠标悬停高亮干扰「手柄唯一选中」的目视核验
	Input.warp_mouse(Vector2(6, 6))
	var park_motion := InputEventMouseMotion.new()
	park_motion.position = Vector2(6, 6)
	park_motion.global_position = Vector2(6, 6)
	Input.parse_input_event(park_motion)
	await get_tree().process_frame
	checks.append({
		"context": "Start 呼出暂停页",
		"opened": hud.is_pause_menu_open(),
		"state": hud.debug_pause_selection_state(),
	})

	# 底部操作行横移到「重新开始」
	_send_joy_button(JOY_BUTTON_DPAD_RIGHT)
	await get_tree().process_frame
	_send_joy_button(JOY_BUTTON_DPAD_RIGHT)
	await get_tree().process_frame
	checks.append({"context": "横移到重新开始", "state": hud.debug_pause_selection_state()})

	# 连按上十字键停在「透视视野」：旧版本此处会同时留下重新开始的原生焦点金框
	for _i in range(3):
		_send_joy_button(JOY_BUTTON_DPAD_UP)
		await get_tree().process_frame
	# 视口贴图取的是上一帧渲染结果，多等一帧确保截屏与当前选中状态一致
	await get_tree().process_frame
	await get_tree().process_frame
	checks.append({"context": "上移到透视视野", "state": hud.debug_pause_selection_state()})
	var img1 := get_viewport().get_texture().get_image()
	var p1 := out_dir.path_join("pause_01_选中透视视野_底部无残留高亮.png")
	img1.save_png(p1)
	print("[PAUSE_SHOT] ", p1)

	# 回到底部操作行，确认唯一金色底板落在「重新开始」
	for _i in range(3):
		_send_joy_button(JOY_BUTTON_DPAD_DOWN)
		await get_tree().process_frame
	_send_joy_button(JOY_BUTTON_DPAD_RIGHT)
	await get_tree().process_frame
	_send_joy_button(JOY_BUTTON_DPAD_LEFT)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	checks.append({"context": "回到底部重新开始", "state": hud.debug_pause_selection_state()})
	var img2 := get_viewport().get_texture().get_image()
	var p2 := out_dir.path_join("pause_02_选中重新开始_唯一金色高亮.png")
	img2.save_png(p2)
	print("[PAUSE_SHOT] ", p2)

	var failures: Array[String] = []
	for chk in checks:
		var st: Dictionary = chk.get("state", {})
		var single := int(st.get("highlight_count", -1)) == 1
		var no_focus := int(st.get("pause_focus_count", -1)) == 0 and str(st.get("gui_focus_owner", "")) == ""
		var opened_ok := bool(chk.get("opened", true))
		if not (single and no_focus and opened_ok):
			failures.append("%s -> %s" % [str(chk.get("context", "?")), JSON.stringify(st)])
	var passed := failures.is_empty()
	print("[PAUSE_VERIFY_RESULT] ", JSON.stringify({"passed": passed, "failures": failures, "checks": checks}))
	get_tree().paused = false
	get_tree().quit(0 if passed else 1)
