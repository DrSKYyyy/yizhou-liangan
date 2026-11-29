@tool
extends Node3D
## 《一舟两岸》永昌堡内部主战场控制器（编辑期 + 运行期同步生效）
## 所有地图建筑、驳岸、堡墙、码头、突堤、水门、远景与地标均在场景节点树中静态摆放；
## 本脚本仅负责：HD-2D 微像素法线/光影氛围控制、水闸与渡船呼吸微动、预览相机与未来玩法网格接口。

@export_enum("江南午后", "暮色残阳", "永昌寒夜") var mood_index: int = 0:
	set(value):
		mood_index = clampi(value, 0, MOOD_KEYS.size() - 1)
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

# 左右 4 个内凹 2×3 港湾小本营（完全不侵占主河道 col 0..15；初始小船横向占 2×1 格，船头正对主河道）
const HARBOR_DEFINITIONS := {
	"harbor_nw": {
		"name": "西北港湾小本营",
		"side": "west",
		"col_start": -2, "col_end": -1,
		"row_start": 2, "row_end": 4,
		"dispatch_pos": Vector3(-26.5, BANK_Y, -11.25),
		"initial_ferry_cells": [Vector2i(-2, 3), Vector2i(-1, 3)],
		"initial_ferry_facing": Vector2i(1, 0),
	},
	"harbor_sw": {
		"name": "西南港湾小本营",
		"side": "west",
		"col_start": -2, "col_end": -1,
		"row_start": 10, "row_end": 12,
		"dispatch_pos": Vector3(-26.5, BANK_Y, 8.75),
		"initial_ferry_cells": [Vector2i(-2, 11), Vector2i(-1, 11)],
		"initial_ferry_facing": Vector2i(1, 0),
	},
	"harbor_ne": {
		"name": "东北港湾小本营",
		"side": "east",
		"col_start": 16, "col_end": 17,
		"row_start": 2, "row_end": 4,
		"dispatch_pos": Vector3(26.5, BANK_Y, -11.25),
		"initial_ferry_cells": [Vector2i(16, 3), Vector2i(17, 3)],
		"initial_ferry_facing": Vector2i(-1, 0),
	},
	"harbor_se": {
		"name": "东南港湾小本营",
		"side": "east",
		"col_start": 16, "col_end": 17,
		"row_start": 10, "row_end": 12,
		"dispatch_pos": Vector3(26.5, BANK_Y, 8.75),
		"initial_ferry_cells": [Vector2i(16, 11), Vector2i(17, 11)],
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
		"sun_color": Color(1.0, 0.91, 0.75),
		"sun_energy": 2.38,
		"sun_rot": Vector3(-36.0, -40.0, 0.0),
		"fill_color": Color(0.62, 0.76, 0.92),
		"fill_energy": 0.34,
		"ambient_color": Color(0.30, 0.39, 0.52),
		"ambient_energy": 0.32,
		"sky_top": Color(0.28, 0.45, 0.68),
		"sky_horizon": Color(0.84, 0.80, 0.72),
		"fog_color": Color(0.68, 0.75, 0.76),
		"fog_density": 0.0036,
		"exposure": 1.06,
		"glow_threshold": 0.90,
		"glow_intensity": 0.90,
		"glow_bloom": 0.13,
		"water_shallow": Color(0.16, 0.34, 0.31),
		"water_deep": Color(0.028, 0.088, 0.115),
		"water_sky": Color(0.62, 0.74, 0.80),
		"water_sparkle": Color(1.0, 0.94, 0.78),
		"water_sparkle_str": 0.58,
		"water_caustics": 0.28,
		"ray_color": Color(1.0, 0.92, 0.72),
		"ray_intensity": 0.10,
		"lantern_light": 1.15,
		"lantern_glow": 2.4,
		"mote_color": Color(1.0, 0.92, 0.68),
		"vig_intensity": 0.44,
		"vig_color": Color(0.04, 0.04, 0.05),
		"shadow_tint": Color(0.15, 0.24, 0.38),
		"highlight_tint": Color(1.0, 0.94, 0.82),
		"split_str": 0.14,
	},
	"dusk": {
		"label": "暮色残阳",
		"sun_color": Color(1.0, 0.62, 0.34),
		"sun_energy": 2.68,
		"sun_rot": Vector3(-23.0, -54.0, 0.0),
		"fill_color": Color(0.46, 0.48, 0.76),
		"fill_energy": 0.28,
		"ambient_color": Color(0.24, 0.24, 0.42),
		"ambient_energy": 0.28,
		"sky_top": Color(0.22, 0.24, 0.46),
		"sky_horizon": Color(0.94, 0.56, 0.36),
		"fog_color": Color(0.68, 0.48, 0.43),
		"fog_density": 0.0046,
		"exposure": 1.05,
		"glow_threshold": 0.84,
		"glow_intensity": 1.08,
		"glow_bloom": 0.17,
		"water_shallow": Color(0.18, 0.24, 0.25),
		"water_deep": Color(0.035, 0.058, 0.105),
		"water_sky": Color(0.86, 0.56, 0.42),
		"water_sparkle": Color(1.0, 0.76, 0.46),
		"water_sparkle_str": 0.76,
		"water_caustics": 0.22,
		"ray_color": Color(1.0, 0.68, 0.38),
		"ray_intensity": 0.14,
		"lantern_light": 3.0,
		"lantern_glow": 4.2,
		"mote_color": Color(1.0, 0.76, 0.42),
		"vig_intensity": 0.52,
		"vig_color": Color(0.06, 0.03, 0.05),
		"shadow_tint": Color(0.22, 0.18, 0.38),
		"highlight_tint": Color(1.0, 0.82, 0.62),
		"split_str": 0.18,
	},
	"night": {
		"label": "永昌寒夜",
		"sun_color": Color(0.40, 0.60, 0.96),
		"sun_energy": 0.92,
		"sun_rot": Vector3(-42.0, 32.0, 0.0),
		"fill_color": Color(0.18, 0.30, 0.54),
		"fill_energy": 0.22,
		"ambient_color": Color(0.10, 0.18, 0.36),
		"ambient_energy": 0.34,
		"sky_top": Color(0.03, 0.06, 0.15),
		"sky_horizon": Color(0.10, 0.18, 0.34),
		"fog_color": Color(0.09, 0.16, 0.30),
		"fog_density": 0.0054,
		"exposure": 1.06,
		"glow_threshold": 0.78,
		"glow_intensity": 1.22,
		"glow_bloom": 0.20,
		"water_shallow": Color(0.06, 0.14, 0.24),
		"water_deep": Color(0.012, 0.036, 0.088),
		"water_sky": Color(0.26, 0.42, 0.70),
		"water_sparkle": Color(0.72, 0.86, 1.0),
		"water_sparkle_str": 0.40,
		"water_caustics": 0.12,
		"ray_color": Color(0.48, 0.72, 1.0),
		"ray_intensity": 0.07,
		"lantern_light": 4.6,
		"lantern_glow": 6.0,
		"mote_color": Color(0.86, 0.94, 1.0),
		"vig_intensity": 0.58,
		"vig_color": Color(0.01, 0.02, 0.06),
		"shadow_tint": Color(0.08, 0.16, 0.36),
		"highlight_tint": Color(0.95, 0.90, 0.84),
		"split_str": 0.14,
	},
}

const PRESETS := [
	{
		"name": "16×16 准正交满屏实战（8°/35°）",
		"target": Vector3(0.0, 0.7, 0.8),
		"yaw": 0.0,
		"pitch": 35.0,
		"dist": 219.0,
		"fov": 8.0,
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
@onready var _motes_node: GPUParticles3D = get_node_or_null("AtmosphereFX/FloatingMotes")
@onready var _lanterns_root: Node3D = get_node_or_null("AtmosphereFX/Lanterns")
@onready var _grid_guides: Node3D = get_node_or_null("GameplayInterface/GridSubtleGuides")
@onready var _tanghe_actor: Node3D = get_node_or_null("Stage/ScaleReferenceUnits/TangHe_Actor")
@onready var _impact_ctrl: CanvasLayer = get_node_or_null("ImpactFrameOverlay")

var _normal_cache: Dictionary = {}
var _lantern_lights: Array[OmniLight3D] = []
var _lantern_base_energy: float = 1.15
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


func _ready() -> void:
	_load_normal_cache()
	if _stage_root:
		_configure_architecture_materials(_stage_root)
	_collect_dynamic_refs()
	if _grid_guides:
		_grid_guides.visible = show_grid_guides
	_apply_mood(MOOD_KEYS[mood_index])

	if Engine.is_editor_hint():
		return

	# 相机在 _process 中追踪插值后的主角坐标，关闭相机自身物理插值防止双插值回弹
	if _camera:
		_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF

	var args := OS.get_cmdline_user_args()
	var is_legacy_capture := ("--capture-battle-map" in args) or ("--capture-pixel-verify" in args) or ("--capture-vfx-verify" in args)
	var is_match_cli := ("--smoke-test-match" in args) or ("--capture-match-verify" in args)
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
	if is_in_harbor(col, row):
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
	return Vector3(-19.5, BANK_Y, 8.75)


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


func _collect_dynamic_refs() -> void:
	_lantern_lights.clear()
	if _lanterns_root:
		for child in _lanterns_root.get_children():
			var light := child.find_child("LanternLight", true, false) as OmniLight3D
			if light:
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
			var psm := env.sky.sky_material as ProceduralSkyMaterial
			psm.sky_top_color = m["sky_top"]
			psm.sky_horizon_color = m["sky_horizon"]
			psm.ground_horizon_color = m["fog_color"]

	if _water_node and _water_node.material_override is ShaderMaterial:
		var wm := _water_node.material_override as ShaderMaterial
		wm.set_shader_parameter("shallow_color", m["water_shallow"])
		wm.set_shader_parameter("deep_color", m["water_deep"])
		wm.set_shader_parameter("sky_tint", m["water_sky"])
		wm.set_shader_parameter("sparkle_color", m["water_sparkle"])
		wm.set_shader_parameter("sparkle_strength", m["water_sparkle_str"])
		wm.set_shader_parameter("caustics_strength", m["water_caustics"])

	if _god_rays_root:
		var sun_yaw: float = m["sun_rot"].y
		for ray_node in _god_rays_root.get_children():
			if ray_node is MeshInstance3D:
				var rmi := ray_node as MeshInstance3D
				rmi.rotation_degrees = Vector3(0.0, sun_yaw * 0.55, -24.0 if key != "night" else 18.0)
				if rmi.material_override is ShaderMaterial:
					var rm := rmi.material_override as ShaderMaterial
					rm.set_shader_parameter("ray_color", m["ray_color"])
					rm.set_shader_parameter("intensity", m["ray_intensity"])

	_lantern_base_energy = m["lantern_light"]
	for l in _lantern_lights:
		l.light_energy = _lantern_base_energy

	var glow_mat_path := "res://assets/materials/battle_lantern_glow.tres"
	if ResourceLoader.exists(glow_mat_path):
		var lm := load(glow_mat_path) as StandardMaterial3D
		if lm:
			var g_mul: float = m["lantern_glow"]
			lm.albedo_color = Color(1.0 * g_mul, 0.62 * g_mul, 0.20 * g_mul, 1.0)

	if _motes_node and _motes_node.draw_pass_1 and _motes_node.draw_pass_1.surface_get_material(0) is StandardMaterial3D:
		var mm := _motes_node.draw_pass_1.surface_get_material(0) as StandardMaterial3D
		mm.emission = m["mote_color"]
		mm.albedo_color = m["mote_color"]

	if _post_rect and _post_rect.material is ShaderMaterial:
		var pm := _post_rect.material as ShaderMaterial
		pm.set_shader_parameter("vignette_intensity", m["vig_intensity"])
		pm.set_shader_parameter("vignette_color", m["vig_color"])
		pm.set_shader_parameter("shadow_tint", m["shadow_tint"])
		pm.set_shader_parameter("highlight_tint", m["highlight_tint"])
		pm.set_shader_parameter("split_tone_strength", m["split_str"])

	_refresh_hud()


func _apply_camera_transform() -> void:
	if not _camera:
		return
	var shake := Vector3.ZERO
	if _impact_ctrl and _impact_ctrl.has_method("get_camera_shake_offset"):
		shake = _impact_ctrl.call("get_camera_shake_offset")
	var yaw := deg_to_rad(_cam_yaw_deg)
	var pitch := deg_to_rad(_cam_pitch_deg)
	var horiz := _cam_distance * cos(pitch)
	var offset := Vector3(sin(yaw) * horiz, _cam_distance * sin(pitch), cos(yaw) * horiz)
	_camera.fov = _cam_fov
	_camera.position = _cam_target + offset + shake
	_camera.look_at(_cam_target + shake * 0.45, Vector3.UP)

	var attrs := _camera.attributes as CameraAttributesPractical
	if attrs:
		attrs.dof_blur_far_enabled = _dof_on
		attrs.dof_blur_near_enabled = _dof_on
		if _cam_fov <= 12.0:
			attrs.dof_blur_far_distance = _cam_distance * 1.32
			attrs.dof_blur_far_transition = maxf(_cam_distance * 0.48, 8.0)
			attrs.dof_blur_near_distance = maxf(_cam_distance * 0.68, 2.0)
			attrs.dof_blur_near_transition = maxf(_cam_distance * 0.34, 5.0)
			attrs.dof_blur_amount = 0.055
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
	_apply_camera_transform()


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

	for i in range(_lantern_lights.size()):
		var flick := 1.0 + sin(_time * 2.1 + float(i) * 2.3) * 0.025 + sin(_time * 3.2 + float(i) * 1.4) * 0.012
		_lantern_lights[i].light_energy = _lantern_base_energy * flick

	if _battle_match_active and not _free_cam_debug:
		# 方案 A：8° 准正交满屏全景 + 12% 弹性微跟随（仅在安全限幅内柔和呼吸，4 港湾与防线常驻屏内，顶边城墙 0 露外）
		var base_p: Dictionary = PRESETS[0]
		var base_target: Vector3 = base_p["target"]
		var desired_target := base_target
		var desired_yaw := 0.0
		if _tanghe_actor and is_instance_valid(_tanghe_actor):
			var tpos: Vector3 = _tanghe_actor.get_global_transform_interpolated().origin
			var lead_x := clampf(tpos.x * SOFT_LEAD_STRENGTH * 1.4, -SOFT_LEAD_MAX_X, SOFT_LEAD_MAX_X)
			var lead_z := clampf(tpos.z * SOFT_LEAD_STRENGTH * 1.2, -SOFT_LEAD_MAX_Z, SOFT_LEAD_MAX_Z)
			desired_target = base_target + Vector3(lead_x, 0.0, lead_z)
			desired_yaw = -lead_x * 0.35
		var smooth_k := 1.0 - exp(-6.5 * delta)
		_cam_target = _cam_target.lerp(desired_target, smooth_k)
		_cam_yaw_deg = lerpf(_cam_yaw_deg, desired_yaw, smooth_k)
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
