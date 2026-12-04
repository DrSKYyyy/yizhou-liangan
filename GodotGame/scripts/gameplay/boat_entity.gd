class_name BoatEntity
extends Node3D
## 《一舟两岸》统一控制权网格船只实体（重构版）
## 核心设计：
## 1. 以 (bow_cell, facing, boat_length) 作为唯一无歧义姿态源，天然支持 1×2 及未来 1×3/1×4 奇偶长度船只；
## 2. 精确双枢轴旋转：
##    - 偶数长度船：前滚绕船头格（BOW）逆时针 90°，后滚绕船尾格（STERN）顺时针 90°；
##    - 奇数长度船：统一绕中心格（CENTER）旋转；
##    - 旋转动画严格以枢轴格世界坐标为中心做圆弧刚体插值，零漂移；
## 3. 全程经由 RiverGridManager 申请路径锁与提交占位，航行中随进度释放身后脱离格，100% 杜绝穿模；
## 4. 对外暴露精确局部甲板判定 is_world_pos_on_deck() 与每帧刚体增量变换 last_frame_delta_transform，
##    为第 2 类角色随动与第 3 类边缘防掉落提供零耦合基础接口。

signal owner_state_changed(boat: BoatEntity, old_state: int, new_state: int)
signal captive_countdown_updated(boat: BoatEntity, remaining: float, duration: float)
signal captive_executed(boat: BoatEntity)
signal captive_rescued(boat: BoatEntity)
signal movement_finished(boat: BoatEntity)
signal boat_sinking_started(boat: BoatEntity)
signal boat_sunk_finished(boat: BoatEntity)
signal boat_rammed_target(attacker: BoatEntity, target: BoatEntity, hit_side: int)
signal big_ship_oar_broken(boat: BoatEntity, oar_index: int, remaining_oars: int)
signal big_ship_durability_changed(boat: BoatEntity, durability: int, max_durability: int)
signal big_ship_rower_ejected(boat: BoatEntity, spawn_pos: Vector3)

const FERRY_SCENE_PATH := "res://scenes/placeables/ferry/jiajing_ferry_astra.tscn"
const FERRY_BROKEN_SCENE_PATH := "res://scenes/placeables/ferry/jiajing_ferry_broken.tscn"
const ENEMY_BOAT_SCENE_PATH := "res://scenes/placeables/battle_props/enemy_raider_boat.tscn"
const BIG_SHIP_SCENE_PATH := "res://scenes/placeables/battle_props/enemy_big_ship.tscn"
const FLAG_POLE_SCENE_PATH := "res://scenes/placeables/battle_props/boat_flag_pole.tscn"
const BOW_ORNAMENT_SCENE_PATH := "res://scenes/placeables/battle_props/boat_bow_ornament.tscn"
const SHADER_BOAT_WAKE := preload("res://assets/shaders/boat_wake_hd2d.gdshader")
const SHADER_FLAG_WIND := preload("res://assets/shaders/flag_wind_hd2d.gdshader")
const SHADER_SELECTION_HD2D := preload("res://assets/shaders/selection_hd2d.gdshader")

const FLAG_TEXTURE_PATHS := {
	0: "res://assets/ui/flags/flag_ally.png",      # OwnerState.ALLY
	1: "res://assets/ui/flags/flag_captive.png",   # OwnerState.CAPTIVE_COUNTDOWN
	2: "res://assets/ui/flags/flag_neutral.png",   # OwnerState.NEUTRAL
	3: "res://assets/ui/flags/flag_enemy.png",     # OwnerState.ENEMY
	4: "res://assets/ui/flags/flag_tanghe.png",    # OwnerState.TANGHE_TEMP
}

static var _flag_tex_cache: Dictionary = {}
static var _crew_sprite_specs_cache: Dictionary = {}
static var _am_play_sfx_at_argc: int = -1

## 小船真实船壳凸多边形轮廓（局部 XZ 平面，-Z 船头收尖、+Z 船尾微收，与 DeckWalkable 1:1 对齐）
const SMALL_BOAT_HULL_POLY: Array[Vector2] = [
	Vector2(-0.34, -2.36),
	Vector2(0.34, -2.36),
	Vector2(0.90, -1.65),
	Vector2(1.02, -0.90),
	Vector2(1.02, 1.15),
	Vector2(0.78, 2.36),
	Vector2(-0.78, 2.36),
	Vector2(-1.02, 1.15),
	Vector2(-1.02, -0.90),
	Vector2(-0.90, -1.65),
]

## 大船（2×4 楼船）真实船壳凸多边形轮廓（局部 XZ 平面，-Z 船头尖缩、+Z 船尾饱满，与 DeckWalkable 1:1 对齐）
const BIG_SHIP_HULL_POLY: Array[Vector2] = [
	Vector2(-0.35, -4.60),
	Vector2(0.35, -4.60),
	Vector2(1.20, -3.80),
	Vector2(1.76, -2.40),
	Vector2(1.90, -1.40),
	Vector2(1.90, 2.40),
	Vector2(1.62, 4.40),
	Vector2(-1.62, 4.40),
	Vector2(-1.90, 2.40),
	Vector2(-1.90, -1.40),
	Vector2(-1.76, -2.40),
	Vector2(-1.20, -3.80),
]

## 仅在紧邻其他可走小船/岸台/石墩的对接边动态开放的局部跨船桥接带（逻辑 + 物理同步）
var _active_bridge_rects: Array[Rect2] = []
var _bridge_colliders: Array[CollisionShape3D] = []

## 预计算船壳凸多边形边法线缓存：Vector4(ax, az, nx, nz)，热路径零分配无 sqrt
static var _small_hull_edges: Array[Vector4] = []
static var _big_hull_edges: Array[Vector4] = []

enum OwnerState {
	ALLY,               ## 己方控制（驻守 1 名船手，P2 可控）
	CAPTIVE_COUNTDOWN,  ## 俘虏倒计时（敌占己方船）
	NEUTRAL,            ## 无主状态（中立船）
	ENEMY,              ## 敌方控制
	TANGHE_TEMP,        ## 汤和临时控船
}

## 兼容旧只读查询的朝向枚举（实际以 4 向向量 facing 为准）
enum Orientation {
	VERTICAL = 0,
	HORIZONTAL = 1,
}

## 旋转枢轴模式
enum PivotMode {
	NONE = 0,
	BOW = 1,      ## 船头格（偶数船前滚逆时针）
	STERN = 2,    ## 船尾格（偶数船后滚顺时针）
	CENTER = 3,   ## 中心格（奇数长度船统一枢轴）
}

enum MotionState {
	IDLE = 0,
	SAILING = 1,
	ROTATING = 2,
}

## 我方水手俘虏状态（正交于敌方驾驶员状态）
enum CaptiveState {
	NONE = 0,                 ## 无俘虏
	BOUND = 1,                ## 被捆绑（需玩家 1 普通攻击 1 次解救；存在额外武士时倒计时处决）
	RESCUED_WAITING_CLEAR = 2,## 已被玩家 1 普攻解救，清光船上敌人后立刻重新接管为 ALLY
}

var grid_manager: RiverGridManager = null
var balance: GameplayBalance = null

var boat_id: String = ""
## 船头所在逻辑格（姿态唯一核心点）
var bow_cell: Vector2i = Vector2i.ZERO
## 船头朝向正交单位向量：N(0,-1) / S(0,1) / E(1,0) / W(-1,0)
var facing: Vector2i = Vector2i(0, 1)
## 船只所占格数长度（小船 2 格，大船 4 格）
var boat_length: int = 2
## 船只所占格数宽度（小船 1 格，大船 2 格）
var boat_width: int = 1
## 是否为 2×4 大船（楼船）
var is_big_ship: bool = false

## 大船耐久与船桨系统
var max_durability: int = 6
var durability: int = 6
var oar_hps: Array[int] = [] # [L1, L2, R1, R2]，每只默认 3 血
var oar_crew_slots: Array[bool] = [false, false, false, false] # 己方大船 4 个桨位是否有人（按实际位置分别框选与标注）
var _oar_crew_badges: Array[Label3D] = []
var cabin_rowers: int = 0 # 敌方或己方当前舱内划桨手数量
var ally_helmsman_present: bool = false
var enemy_cabin_deployed: bool = false # 敌方舱内划桨手是否已触发出舱转弱武士
var enemy_helmsman_replacing: bool = false # 杀掌舵手后划桨手正步行补位中（期间临时失控）
var captive_crew_count: int = 0 # 己方大船被夺回时一次性俘虏的船手总数（最多 5）
var _big_captive_nodes: Array[Node3D] = []

## 沉没状态
var is_sinking: bool = false
var is_sinking_past_walkable: bool = false
var sink_elapsed: float = 0.0
var sink_duration: float = 3.0
var _broken_bow_half: Node3D = null
var _broken_stern_half: Node3D = null

## 撞击计划状态
var _sail_ram_steps: Dictionary = {} # step_idx -> Array[Node3D]
var _sail_ram_big_ship: Node3D = null
var _sail_rammed_ids: Dictionary = {} # instance_id -> true
var _small_ram_target_big: Node3D = null
var _small_ram_hit_side: int = 0
var _last_ram_frame_with: Dictionary = {} # instance_id -> physics_frame

## 梯子单人占用（-1 左舷, 1 右舷 -> climber Node3D）
var _ladder_occupants: Dictionary = {-1: null, 1: null}
var _oar_nodes: Array[Node3D] = []
var _oar_base_rots: Array[Vector3] = []
var _big_status_label: Label3D = null

## 兼容旧只读属性：纵向 VERTICAL / 横向 HORIZONTAL
var orientation: int:
	get:
		return Orientation.VERTICAL if facing.y != 0 else Orientation.HORIZONTAL

var owner_state: int = OwnerState.NEUTRAL
var in_safe_harbor: bool = false
## 敌船刚在北水闸外生成、等待入闸进入主河道的标记（防止入闸前被误判清敌或丢弃）
var pending_gate_entry: bool = false

## 一船一人制：当前驻守我方船手引用
var stationed_crew: Node3D = null
## 唯一敌方驾驶员引用（专职敌方船手或临时接管驾驶的 1 名武士，保证同船至多 1 人掌舵）
var enemy_driver: Node3D = null
var enemy_driver_is_temp: bool = false
## 失去船手转中立后，阻挡敌方武士瞬间同帧抢回的短暂窗口（让玩家清晰看到船转中立）
var enemy_takeover_cooldown: float = 0.0
## 我方水手俘虏状态（BOUND 需普攻一次解救，RESCUED_WAITING_CLEAR 清敌后立刻恢复 ALLY）
var captive_state: int = CaptiveState.NONE
var captive_timer: float = 0.0
var captive_duration: float = 10.0

## 供第 2 类角色随动使用的本帧刚体增量变换：T_now * T_prev^-1
var last_frame_delta_transform: Transform3D = Transform3D.IDENTITY
var _moved_this_frame: bool = false


func _ready() -> void:
	# 船只必须在所有角色（priority=0）之前完成本帧平移/绕枢轴旋转，
	# 保证角色在同一物理帧内读到零滞后的最新船体变换！
	process_physics_priority = -20

static var _wake_quad_cache: Dictionary = {}
static var _wake_grad_cache: Gradient = null
static var _bow_grad_cache: Gradient = null

var _ferry_body: Node3D = null
var _hull_visual_nodes: Array[Node3D] = []
var _hull_visual_base_xforms: Array[Transform3D] = []
var _wake_particles: CPUParticles3D = null
var _bow_spray_particles: CPUParticles3D = null
var _wake_ribbon_mesh: MeshInstance3D = null
var _wake_ribbon_mat: ShaderMaterial = null
var _wake_ribbon_plane_len: float = 7.8
var _wake_intensity: float = 0.0
var _wake_scroll_phase: float = 0.0
var _last_wake_local_dir: Vector3 = Vector3(0.0, 0.0, -1.0)
var _rot_splash_timer: float = 0.0
var _oar_stroke_phase: float = 0.0
var _small_oar_splash_timer: float = 0.0
var _oar_sfx_cooldown: float = 0.0
var _sink_fx_timer: float = 0.0
var _auto_takeover_poll_timer: float = 0.0

var _flag_root: Node3D = null
var _flag_base_pos: Vector3 = Vector3.ZERO
var _flag_base_scale: Vector3 = Vector3.ONE
var _flag_bounce_tween: Tween = null
var _flag_wind_phase: float = 0.0
var _flag_banner_mesh: MeshInstance3D = null
var _flag_banner_mat: ShaderMaterial = null
var _bow_marker_mesh: Node3D = null
var _bow_marker_base_xform: Transform3D = Transform3D.IDENTITY
var _status_ring_mesh: MeshInstance3D = null
var _status_ring_mat: ShaderMaterial = null
var _captive_label: Label3D = null
var _crew_avatar_root: Node3D = null
var _crew_avatar_base_pos: Vector3 = Vector3.ZERO
var _crew_sprite: Sprite3D = null
var _crew_sprite_mat: ShaderMaterial = null
var _crew_contact_shadow: MeshInstance3D = null
var _crew_anim_action: String = ""
var _crew_anim_frame: int = 0
var _crew_anim_timer: float = 0.0
var _crew_dir_index: int = 0
var _captive_rescue_anim_timer: float = 0.0

# 二阶弹簧阻尼船体视觉晃动系统（严格仅作用于视觉子节点，零改动根节点与碰撞体）
var _rock_heave: float = 0.0
var _rock_heave_vel: float = 0.0
var _rock_pitch: float = 0.0
var _rock_pitch_vel: float = 0.0
var _rock_roll: float = 0.0
var _rock_roll_vel: float = 0.0
var _frame_load_pos_sum: Vector3 = Vector3.ZERO
var _frame_load_weight: float = 0.0
var _frame_load_torque_x: float = 0.0
var _frame_load_torque_z: float = 0.0
var _prev_forward_speed_for_rock: float = 0.0
var _prev_rot_angle_for_rock: float = 0.0
var _rock_ripple_cooldown: float = 0.0

# 运动状态机
var _motion_state: int = MotionState.IDLE
var _target_bow_cell: Vector2i = Vector2i.ZERO
var _target_facing: Vector2i = Vector2i(0, 1)

# 真实划船物理速度积分参数（起步柔和加速 -> 稳速巡航 -> 收尾水阻减速）
var _sail_start_pos: Vector3 = Vector3.ZERO
var _sail_target_pos: Vector3 = Vector3.ZERO
var _sail_dir: Vector3 = Vector3.ZERO
var _sail_total_dist: float = 0.0
var _sail_traveled: float = 0.0
var _sail_speed: float = 0.0
var _sail_max_speed: float = 3.125
var _sail_accel: float = 4.125
var _sail_decel: float = 3.25
var _sail_path_bows: Array[Vector2i] = []
var _sail_last_released_idx: int = -1

# 精确绕枢轴旋转参数
var _rot_pivot_world: Vector3 = Vector3.ZERO
var _rot_start_offset: Vector3 = Vector3.ZERO
var _rot_start_yaw: float = 0.0
var _rot_total_angle: float = 0.0
var _rot_elapsed: float = 0.0
var _rot_duration: float = 0.22

var _prev_global_transform: Transform3D = Transform3D.IDENTITY
var _bob_phase: float = 0.0
var _blink_time: float = 0.0
var _selected_highlight: bool = false


# ─── 纯函数姿态与旋转数学库（单一真理源，P2/AI/网格共用） ───

static func normalize_facing(v: Vector2i) -> Vector2i:
	if absi(v.x) >= absi(v.y):
		return Vector2i(1, 0) if v.x >= 0 else Vector2i(-1, 0)
	return Vector2i(0, 1) if v.y >= 0 else Vector2i(0, -1)


static func rotate_vec_ccw(v: Vector2i) -> Vector2i:
	## 俯视 XZ 平面逆时针 90°（+X 右, +Z 下）：N(0,-1)->W(-1,0)->S(0,1)->E(1,0)->N(0,-1)
	return Vector2i(v.y, -v.x)


static func rotate_vec_cw(v: Vector2i) -> Vector2i:
	## 俯视 XZ 平面顺时针 90°（+X 右, +Z 下）：N(0,-1)->E(1,0)->S(0,1)->W(-1,0)->N(0,-1)
	return Vector2i(-v.y, v.x)


static func facing_to_yaw(p_facing: Vector2i) -> float:
	## 匹配 jiajing_ferry_astra.tscn（yaw=0 时船头指向 -Z 北向）
	## 右手定则：+yaw 为俯视逆时针，-yaw 为俯视顺时针
	var f := normalize_facing(p_facing)
	return atan2(float(-f.x), float(-f.y))


static func compute_cells_from_pose(p_bow: Vector2i, p_facing: Vector2i, p_length: int = 2, p_width: int = 1) -> Array[Vector2i]:
	var f := normalize_facing(p_facing)
	var len_i := maxi(p_length, 1)
	var wid_i := maxi(p_width, 1)
	var right := rotate_vec_cw(f)
	var cells: Array[Vector2i] = []
	for l in range(len_i):
		for w in range(wid_i):
			cells.append(p_bow - f * l + right * w)
	return cells


static func compute_stern_cell(p_bow: Vector2i, p_facing: Vector2i, p_length: int = 2) -> Vector2i:
	var f := normalize_facing(p_facing)
	return p_bow - f * maxi(p_length - 1, 0)


static func resolve_pivot_mode_for_length(p_length: int, requested_mode: int, p_width: int = 1) -> int:
	if p_width >= 2 or (p_length % 2) == 1:
		return PivotMode.CENTER
	if requested_mode == PivotMode.STERN:
		return PivotMode.STERN
	if requested_mode == PivotMode.BOW:
		return PivotMode.BOW
	return PivotMode.BOW


static func compute_pivot_cell(p_bow: Vector2i, p_facing: Vector2i, p_length: int, pivot_mode: int, p_width: int = 1) -> Vector2i:
	var f := normalize_facing(p_facing)
	var len_i := maxi(p_length, 1)
	var eff_mode := resolve_pivot_mode_for_length(len_i, pivot_mode, p_width)
	match eff_mode:
		PivotMode.CENTER:
			return p_bow - f * (len_i / 2)
		PivotMode.STERN:
			return p_bow - f * (len_i - 1)
		_:
			return p_bow


static func compute_rotated_pose(
	p_bow: Vector2i,
	p_facing: Vector2i,
	p_length: int,
	pivot_mode: int,
	ccw_steps: int,
	p_width: int = 1
) -> Dictionary:
	## 计算绕指定枢轴旋转 ccw_steps * 90°（正=逆时针，负=顺时针）后的精确整数网格姿态。
	## 宽船（p_width >= 2，如 2×4）采用半格整数中心精确原地旋转，旋转前后几何中心零漂移！
	var f := normalize_facing(p_facing)
	var len_i := maxi(p_length, 1)
	var wid_i := maxi(p_width, 1)
	var eff_mode := resolve_pivot_mode_for_length(len_i, pivot_mode, wid_i)
	var count := absi(ccw_steps)

	if wid_i >= 2:
		var old_cells := compute_cells_from_pose(p_bow, f, len_i, wid_i)
		var sum_x2 := 0
		var sum_z2 := 0
		for c in old_cells:
			sum_x2 += c.x * 2 + 1
			sum_z2 += c.y * 2 + 1
		var cx2 := int(round(float(sum_x2) / float(maxi(old_cells.size(), 1))))
		var cz2 := int(round(float(sum_z2) / float(maxi(old_cells.size(), 1))))
		var rel2 := Vector2i(p_bow.x * 2 + 1 - cx2, p_bow.y * 2 + 1 - cz2)
		var cur_f := f
		for _i in range(count):
			if ccw_steps > 0:
				rel2 = rotate_vec_ccw(rel2)
				cur_f = rotate_vec_ccw(cur_f)
			else:
				rel2 = rotate_vec_cw(rel2)
				cur_f = rotate_vec_cw(cur_f)
		var new_bow := Vector2i((cx2 + rel2.x - 1) / 2, (cz2 + rel2.y - 1) / 2)
		return {
			"bow_cell": new_bow,
			"facing": cur_f,
			"pivot_cell": compute_pivot_cell(p_bow, f, len_i, eff_mode, wid_i),
			"pivot_mode": eff_mode,
			"use_center_pivot": true,
			"cells": compute_cells_from_pose(new_bow, cur_f, len_i, wid_i),
			"yaw": facing_to_yaw(cur_f),
			"ccw_steps": ccw_steps,
		}

	var pivot := compute_pivot_cell(p_bow, f, len_i, eff_mode, wid_i)
	var rel := p_bow - pivot
	var cur_f2 := f
	for _i in range(count):
		if ccw_steps > 0:
			rel = rotate_vec_ccw(rel)
			cur_f2 = rotate_vec_ccw(cur_f2)
		else:
			rel = rotate_vec_cw(rel)
			cur_f2 = rotate_vec_cw(cur_f2)
	var new_bow2 := pivot + rel
	return {
		"bow_cell": new_bow2,
		"facing": cur_f2,
		"pivot_cell": pivot,
		"pivot_mode": eff_mode,
		"use_center_pivot": false,
		"cells": compute_cells_from_pose(new_bow2, cur_f2, len_i, wid_i),
		"yaw": facing_to_yaw(cur_f2),
		"ccw_steps": ccw_steps,
	}


# ─── 初始化与视觉构建 ───

func setup(
	p_grid: RiverGridManager,
	p_balance: GameplayBalance,
	p_bow_cell: Vector2i,
	p_facing: Vector2i,
	p_initial_owner: int,
	p_id: String = "",
	p_length: int = 2,
	p_width: int = 1
) -> void:
	grid_manager = p_grid
	balance = p_balance if p_balance != null else GameplayBalance.new()
	bow_cell = p_bow_cell
	facing = normalize_facing(p_facing)
	boat_length = maxi(p_length, 1)
	boat_width = maxi(p_width, 1)
	is_big_ship = (boat_width >= 2)
	owner_state = p_initial_owner
	boat_id = p_id if p_id != "" else ("Boat_%d" % get_instance_id())
	captive_duration = balance.captive_execute_duration
	_bob_phase = randf() * TAU
	_flag_wind_phase = randf() * TAU
	_motion_state = MotionState.IDLE
	_target_bow_cell = bow_cell
	_target_facing = facing

	# 初始化大船耐久、4 只船桨与舱内划桨手
	max_durability = balance.big_ship_max_durability if is_big_ship else 1
	durability = max_durability
	oar_hps.clear()
	if is_big_ship:
		var oar_cnt := maxi(balance.big_ship_oar_count, 4)
		for _i in range(oar_cnt):
			oar_hps.append(balance.big_ship_oar_hp)
		# 2026-12-02 简化规则：4 名大船敌方船手改为直接实体化站在甲板桨位旁，不再隐藏在舱内
		cabin_rowers = 0
		ally_helmsman_present = false
		sink_duration = balance.big_ship_sink_duration
	else:
		cabin_rowers = 0
		ally_helmsman_present = (owner_state == OwnerState.ALLY)
		sink_duration = balance.small_boat_sink_duration

	add_to_group("gameplay_boats")
	if is_big_ship:
		add_to_group("big_ships")

	# 必须在挂入 AnimatableBody3D 子节点之前先将根节点定位到位并重置物理插值，
	# 避免子 AnimatableBody3D 在原点 (0,0,0) 注册后被 Godot 物理回写撕裂位置！
	var center := _compute_world_center(bow_cell, facing)
	global_position = center
	rotation.y = facing_to_yaw(facing)
	reset_physics_interpolation()

	_build_ferry_visual()
	_build_status_indicators()

	_prev_global_transform = global_transform
	last_frame_delta_transform = Transform3D.IDENTITY

	_refresh_safe_harbor_flag()
	_refresh_status_visuals()
	if grid_manager != null and not grid_manager.grid_changed.is_connected(refresh_neighbor_bridges):
		grid_manager.grid_changed.connect(refresh_neighbor_bridges)
	refresh_neighbor_bridges()


func _build_ferry_visual() -> void:
	if _ferry_body != null and is_instance_valid(_ferry_body):
		return
	var target_scene_path := FERRY_SCENE_PATH
	if is_big_ship:
		target_scene_path = BIG_SHIP_SCENE_PATH
	elif owner_state == OwnerState.ENEMY:
		target_scene_path = ENEMY_BOAT_SCENE_PATH
	if not ResourceLoader.exists(target_scene_path):
		target_scene_path = FERRY_SCENE_PATH if not is_big_ship else ""
	if target_scene_path != "" and ResourceLoader.exists(target_scene_path):
		var packed := load(target_scene_path) as PackedScene
		if packed:
			_ferry_body = packed.instantiate() as Node3D
			_ferry_body.name = "FerryModel"
			if _ferry_body is AnimatableBody3D:
				(_ferry_body as AnimatableBody3D).sync_to_physics = false
			_ferry_body.transform = Transform3D.IDENTITY
			add_child(_ferry_body)
			_ferry_body.reset_physics_interpolation()
			if not is_big_ship:
				var stern_oar := _ferry_body.find_child("SternOar", true, false) as Node3D
				if stern_oar != null:
					stern_oar.visible = false
			else:
				_bind_big_ship_oar_nodes()
			# 全端通用船体视觉合批（按船型路径全局缓存共享 ArrayMesh，把每船 ~30 Surface 压至 2-4 Surface，画面 100% 一致）
			var vm := _ferry_body.get_node_or_null("VisualModel") as Node3D
			if vm != null:
				MeshBatchHelper.batch_visual_subtree(vm, target_scene_path, ["Oar", "Flag", "Cloth"])
			_cache_hull_visual_nodes()
			return
	# 兜底占位体（尺寸严格对齐 boat_width×boat_length 网格）
	var fallback := AnimatableBody3D.new()
	fallback.name = "FerryModelFallback"
	fallback.sync_to_physics = false
	fallback.collision_layer = 2
	fallback.collision_mask = 0
	var cell_sz := grid_manager.cell_size if grid_manager else 2.5
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	var deck_h := (balance.big_ship_deck_y if balance else 0.88) if is_big_ship else 0.48
	box.size = Vector3(float(boat_width) * cell_sz * (0.88 if is_big_ship else 1.0), 0.72, float(boat_length) * cell_sz * (0.94 if is_big_ship else 1.0))
	col.shape = box
	col.position = Vector3(0.0, deck_h - 0.36, 0.0)
	fallback.add_child(col)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(float(boat_width) * cell_sz - 1.15 if is_big_ship else 1.96, deck_h, float(boat_length) * cell_sz - 0.56)
	mi.mesh = bm
	mi.position = Vector3(0.0, deck_h * 0.5, 0.0)
	fallback.add_child(mi)
	fallback.transform = Transform3D.IDENTITY
	add_child(fallback)
	fallback.reset_physics_interpolation()
	_ferry_body = fallback
	if is_big_ship:
		_bind_big_ship_oar_nodes()
	_cache_hull_visual_nodes()


func _cache_hull_visual_nodes() -> void:
	## 仅收集纯视觉船壳子节点（VisualModel / Oars / 兜底网格），严禁包含 AnimatableBody3D 或任何 CollisionShape3D，
	## 保证物理甲板碰撞面与所有 Marker3D 在船体晃动期间 100% 保持原位精度！
	_hull_visual_nodes.clear()
	_hull_visual_base_xforms.clear()
	if _ferry_body == null or not is_instance_valid(_ferry_body):
		return
	if _ferry_body is CollisionObject3D:
		for ch in _ferry_body.get_children():
			if ch is CollisionShape3D or ch is Marker3D or ch is Area3D:
				continue
			if ch is Node3D and (ch.name == "VisualModel" or ch.name == "Oars" or ch is MeshInstance3D):
				var n3 := ch as Node3D
				_hull_visual_nodes.append(n3)
				_hull_visual_base_xforms.append(n3.transform)
	else:
		_hull_visual_nodes.append(_ferry_body)
		_hull_visual_base_xforms.append(_ferry_body.transform)


func _build_status_indicators() -> void:
	# 1. 船头古风 5 态阵营旗杆（置于局部 -Z 船头位置，既标示阵营又让玩家一眼分清船头/船尾）
	_flag_root = Node3D.new()
	_flag_root.name = "StatusFlagRoot"
	_flag_root.position = Vector3(0.0, 0.96, -4.10) if is_big_ship else Vector3(0.0, 0.55, -1.72)
	if is_big_ship:
		_flag_root.scale = Vector3(1.45, 1.45, 1.45)
	_flag_base_pos = _flag_root.position
	_flag_base_scale = _flag_root.scale
	add_child(_flag_root)

	var flag_built := false
	if ResourceLoader.exists(FLAG_POLE_SCENE_PATH):
		var flag_packed := load(FLAG_POLE_SCENE_PATH) as PackedScene
		if flag_packed:
			var flag_inst := flag_packed.instantiate() as Node3D
			flag_inst.name = "BoatFlagPoleModel"
			_flag_root.add_child(flag_inst)
			_bind_flag_cloth_material(flag_inst)
			var flag_vm := flag_inst.get_node_or_null("VisualModel") as Node3D
			if flag_vm != null:
				MeshBatchHelper.batch_visual_subtree(flag_vm, FLAG_POLE_SCENE_PATH + "#static", ["FlagCloth", "Cloth"])
			flag_built = (_flag_banner_mat != null)

	if not flag_built:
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

		_flag_banner_mesh = MeshInstance3D.new()
		var banner := BoxMesh.new()
		banner.size = Vector3(0.72, 0.46, 0.04)
		banner.subdivide_width = 6
		_flag_banner_mesh.mesh = banner
		_flag_banner_mesh.position = Vector3(0.38, 1.38, 0.0)
		_flag_banner_mat = _create_flag_wind_material()
		_flag_banner_mesh.material_override = _flag_banner_mat
		_flag_banner_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_flag_root.add_child(_flag_banner_mesh)

	# 2. 船头暖金铜首饰件（强化局部 -Z 船头朝向可读性，方便判断前滚/后滚枢轴）
	if ResourceLoader.exists(BOW_ORNAMENT_SCENE_PATH):
		var bow_packed := load(BOW_ORNAMENT_SCENE_PATH) as PackedScene
		if bow_packed:
			var bow_inst := bow_packed.instantiate() as Node3D
			bow_inst.name = "BowTipMarker"
			bow_inst.position = Vector3(0.0, 0.56, -2.06)
			add_child(bow_inst)
			var bow_vm := bow_inst.get_node_or_null("VisualModel") as Node3D
			if bow_vm != null:
				MeshBatchHelper.batch_visual_subtree(bow_vm, BOW_ORNAMENT_SCENE_PATH)
			_bow_marker_mesh = bow_inst

	if _bow_marker_mesh == null:
		var fallback_bow := MeshInstance3D.new()
		fallback_bow.name = "BowTipMarker"
		var bow_prism := PrismMesh.new()
		bow_prism.size = Vector3(0.42, 0.14, 0.56)
		fallback_bow.mesh = bow_prism
		fallback_bow.position = Vector3(0.0, 0.62, -2.06)
		fallback_bow.rotation = Vector3(-PI * 0.5, 0.0, 0.0)
		var bow_mat := StandardMaterial3D.new()
		bow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bow_mat.albedo_color = Color(1.0, 0.86, 0.36, 0.92)
		fallback_bow.material_override = bow_mat
		fallback_bow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(fallback_bow)
		_bow_marker_mesh = fallback_bow
	if _bow_marker_mesh != null:
		_bow_marker_base_xform = _bow_marker_mesh.transform

	# 2.5 船尾像素白浪航行尾迹（UIX-03：Y = +0.05 m，仅航行或旋转时喷射）
	_build_wake_particles()

	# 3. 船体周围像素古风浪纹/虚线选框（贴合 1×2 / 2×4 底格尺寸）
	_status_ring_mesh = MeshInstance3D.new()
	_status_ring_mesh.name = "BoatSelectionFrame"
	var frame_plane := PlaneMesh.new()
	var frame_size := Vector2(4.94, 9.94) if is_big_ship else Vector2(2.44, 4.94)
	frame_plane.size = frame_size
	_status_ring_mesh.mesh = frame_plane
	_status_ring_mesh.position = Vector3(0.0, 0.16 if is_big_ship else 0.14, 0.0)
	_status_ring_mat = ShaderMaterial.new()
	_status_ring_mat.shader = SHADER_SELECTION_HD2D
	_status_ring_mat.render_priority = 7
	_status_ring_mat.set_shader_parameter("mode", 2)
	_status_ring_mat.set_shader_parameter("world_size", frame_size)
	_status_ring_mat.set_shader_parameter("pixel_density", 24.0)
	_status_ring_mat.set_shader_parameter("primary_color", Color(0.92, 0.76, 0.30, 0.96))
	_status_ring_mat.set_shader_parameter("secondary_color", Color(0.32, 0.88, 0.84, 0.92))
	_status_ring_mat.set_shader_parameter("outline_color", Color(0.08, 0.06, 0.05, 0.95))
	_status_ring_mat.set_shader_parameter("pulse_speed", 2.6)
	_status_ring_mat.set_shader_parameter("dash_speed", 1.4)
	_status_ring_mat.set_shader_parameter("alpha_scale", 1.0)
	_status_ring_mesh.material_override = _status_ring_mat
	_status_ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_status_ring_mesh.visible = false
	add_child(_status_ring_mesh)

	# 4. 俘虏倒计时文字 & 大船状态文字（耐久 / 桨 / 划桨手）
	_captive_label = Label3D.new()
	_captive_label.name = "CaptiveLabel"
	_captive_label.position = Vector3(0.0, 3.15 if is_big_ship else 2.35, 0.0)
	_captive_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_captive_label.no_depth_test = true
	_captive_label.font_size = 42
	_captive_label.outline_size = 10
	_captive_label.visible = false
	add_child(_captive_label)

	if is_big_ship:
		_big_status_label = Label3D.new()
		_big_status_label.name = "BigShipStatusLabel"
		_big_status_label.position = Vector3(0.0, 2.75, -0.6)
		_big_status_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_big_status_label.no_depth_test = true
		_big_status_label.font_size = 38
		_big_status_label.outline_size = 10
		add_child(_big_status_label)

	# 5. 驻守水军 / 被捆俘虏 8 向无损像素精灵（大船在船尾矮舵位 +3.20，小船固定在船头小旗杆处 -1.35）
	_crew_avatar_root = Node3D.new()
	_crew_avatar_root.name = "StationedCrewAvatar"
	_crew_avatar_root.position = Vector3(0.0, 0.88, 3.20) if is_big_ship else Vector3(0.0, 0.48, -1.35)
	_crew_avatar_base_pos = _crew_avatar_root.position
	add_child(_crew_avatar_root)

	_ensure_crew_sprite_specs()

	_crew_sprite = Sprite3D.new()
	_crew_sprite.name = "PixelSprite"
	_crew_sprite.centered = false
	_crew_sprite.offset = Vector2(-32.0, -5.0)
	_crew_sprite.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	_crew_sprite.shaded = true
	_crew_sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_crew_sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	_crew_sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_crew_sprite.pixel_size = 0.0375
	_crew_sprite.vframes = 8

	var base_mat := load("res://assets/materials/pixel_actor_hd2d.tres")
	if base_mat is ShaderMaterial:
		_crew_sprite_mat = (base_mat as ShaderMaterial).duplicate() as ShaderMaterial
	else:
		_crew_sprite_mat = ShaderMaterial.new()
		_crew_sprite_mat.shader = load("res://assets/shaders/pixel_actor_hd2d.gdshader")
		_crew_sprite_mat.set_shader_parameter("alpha_scissor", 0.5)
		_crew_sprite_mat.set_shader_parameter("shadow_floor", 0.14)
		_crew_sprite_mat.set_shader_parameter("direct_light_scale", 0.62)
		_crew_sprite_mat.set_shader_parameter("lantern_boost", 0.85)
	_crew_sprite_mat.set_shader_parameter("flash_strength", 0.0)
	_crew_sprite.material_override = _crew_sprite_mat
	_crew_avatar_root.add_child(_crew_sprite)

	_crew_contact_shadow = MeshInstance3D.new()
	_crew_contact_shadow.name = "ContactShadow"
	var shadow_plane := PlaneMesh.new()
	shadow_plane.size = Vector2(0.92, 0.66)
	_crew_contact_shadow.mesh = shadow_plane
	_crew_contact_shadow.material_override = load("res://assets/materials/pixel_actor_shadow.tres")
	_crew_contact_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_crew_contact_shadow.position = Vector3(0.0, 0.03, 0.0)
	_crew_avatar_root.add_child(_crew_contact_shadow)

	_play_crew_sprite_action("crew_idle", true)
	_update_crew_sprite_dir()


static func _ensure_crew_sprite_specs() -> void:
	if not _crew_sprite_specs_cache.is_empty():
		return
	_crew_sprite_specs_cache = {
		"crew_idle": {"tex": load("res://assets/sprites/ally_crew/ally_crew_idle.png"), "cols": 4, "fps": 6.0, "loop": true},
		"crew_row": {"tex": load("res://assets/sprites/ally_crew/ally_crew_row.png"), "cols": 6, "fps": 8.0, "loop": true},
		"captive_bound": {"tex": load("res://assets/sprites/ally_captive/ally_captive_bound.png"), "cols": 4, "fps": 6.0, "loop": true},
		"captive_rescue": {"tex": load("res://assets/sprites/ally_captive/ally_captive_rescue.png"), "cols": 3, "fps": 14.0, "loop": false},
		"captive_crouch": {"tex": load("res://assets/sprites/ally_captive/ally_captive_crouch.png"), "cols": 3, "fps": 6.0, "loop": true},
	}


func _play_crew_sprite_action(act: String, force_restart: bool = false) -> void:
	if _crew_sprite == null:
		return
	var target_act := act if _crew_sprite_specs_cache.has(act) else "crew_idle"
	if _crew_anim_action == target_act and not force_restart:
		return
	_crew_anim_action = target_act
	_crew_anim_frame = 0
	_crew_anim_timer = 0.0
	var spec: Dictionary = _crew_sprite_specs_cache.get(_crew_anim_action, {})
	var tex: Texture2D = spec.get("tex", null)
	if tex != null:
		_crew_sprite.texture = tex
		if _crew_sprite_mat != null:
			_crew_sprite_mat.set_shader_parameter("sprite_texture", tex)
	_crew_sprite.hframes = maxi(int(spec.get("cols", 1)), 1)
	_crew_sprite.vframes = 8
	_apply_crew_sprite_frame_coords()


func _apply_crew_sprite_frame_coords() -> void:
	if _crew_sprite == null:
		return
	var row := clampi(_crew_dir_index, 0, _crew_sprite.vframes - 1)
	var col := clampi(_crew_anim_frame, 0, maxi(_crew_sprite.hframes - 1, 0))
	_crew_sprite.frame_coords = Vector2i(col, row)


func _update_crew_sprite_dir() -> void:
	# 船头朝向为局部 -Z，旋转动画中实时跟随船体实际朝向
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	if fwd.length_squared() < 0.0001:
		fwd = Vector3(float(facing.x), 0.0, float(facing.y))
	else:
		fwd = fwd.normalized()

	var screen_x := fwd.x
	var screen_z := fwd.z
	var vp := get_viewport()
	var cam := vp.get_camera_3d() if vp else null
	if cam != null:
		var back := cam.global_transform.basis.z
		back.y = 0.0
		back = back.normalized() if back.length_squared() >= 0.0001 else Vector3(0.0, 0.0, 1.0)
		var right := cam.global_transform.basis.x
		right.y = 0.0
		right = right.normalized() if right.length_squared() >= 0.0001 else Vector3(1.0, 0.0, 0.0)
		screen_x = fwd.dot(right)
		screen_z = fwd.dot(back)
	if absf(screen_x) < 0.001 and absf(screen_z) < 0.001:
		return
	var angle_rad := atan2(screen_x, screen_z)
	var sector := int(round(angle_rad / (PI * 0.25)))
	var new_dir := (sector % 8 + 8) % 8
	if new_dir != _crew_dir_index:
		_crew_dir_index = new_dir
		_apply_crew_sprite_frame_coords()


func _update_crew_sprite_animation(delta: float, is_moving: bool) -> void:
	if _crew_avatar_root == null or not _crew_avatar_root.visible or _crew_sprite == null:
		return
	if _captive_rescue_anim_timer > 0.0:
		_captive_rescue_anim_timer = maxf(_captive_rescue_anim_timer - delta, 0.0)

	var desired_act := "crew_idle"
	if _captive_rescue_anim_timer > 0.0:
		desired_act = "captive_rescue"
	elif owner_state == OwnerState.CAPTIVE_COUNTDOWN:
		if captive_state == CaptiveState.BOUND:
			desired_act = "captive_bound"
		else:
			desired_act = "captive_crouch"
	elif owner_state == OwnerState.ALLY:
		desired_act = "crew_row" if is_moving else "crew_idle"

	if desired_act != _crew_anim_action:
		_play_crew_sprite_action(desired_act, true)

	_update_crew_sprite_dir()

	var spec: Dictionary = _crew_sprite_specs_cache.get(_crew_anim_action, {})
	var cols := maxi(int(spec.get("cols", 1)), 1)
	var fps := float(spec.get("fps", 6.0))
	var loop := bool(spec.get("loop", true))
	if cols > 1 and fps > 0.0:
		_crew_anim_timer += delta
		var frame_dur := 1.0 / fps
		while _crew_anim_timer >= frame_dur:
			_crew_anim_timer -= frame_dur
			if loop:
				_crew_anim_frame = (_crew_anim_frame + 1) % cols
			else:
				_crew_anim_frame = mini(_crew_anim_frame + 1, cols - 1)
		_apply_crew_sprite_frame_coords()


func _create_flag_wind_material() -> ShaderMaterial:
	var smat := ShaderMaterial.new()
	smat.resource_name = "BoatFlagCloth_WindHD2D"
	smat.shader = SHADER_FLAG_WIND
	smat.set_shader_parameter("tint_color", Color(0.95, 0.95, 0.95, 1.0))
	smat.set_shader_parameter("emission_boost", 0.34)
	smat.set_shader_parameter("wind_speed", 3.6)
	smat.set_shader_parameter("wind_amp", 0.042)
	smat.set_shader_parameter("phase_offset", _flag_wind_phase)
	return smat


func _bind_flag_cloth_material(root_node: Node) -> void:
	if root_node is MeshInstance3D:
		var mi := root_node as MeshInstance3D
		if mi.mesh != null:
			for s in range(mi.mesh.get_surface_count()):
				var mat := mi.get_active_material(s)
				if mat == null:
					mat = mi.mesh.surface_get_material(s)
				if mat != null and mat.resource_name == "BoatFlagCloth":
					var wind_mat := _create_flag_wind_material()
					mi.set_surface_override_material(s, wind_mat)
					_flag_banner_mesh = mi
					_flag_banner_mat = wind_mat
					return
	for ch in root_node.get_children():
		_bind_flag_cloth_material(ch)
		if _flag_banner_mat != null:
			return


static func _get_shared_wake_quad(key: String, sz: float, col: Color) -> QuadMesh:
	if _wake_quad_cache.has(key):
		return _wake_quad_cache[key] as QuadMesh
	var q := QuadMesh.new()
	q.size = Vector2(sz, sz)
	var qm := StandardMaterial3D.new()
	qm.albedo_color = col
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qm.vertex_color_use_as_albedo = true
	qm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	qm.render_priority = 5
	q.material = qm
	_wake_quad_cache[key] = q
	return q


func _build_wake_particles() -> void:
	var ext := get_deck_half_extents(true)
	# 1. 船尾碎浪翻涌粒子（全端零 Transform Feedback 卡顿 CPUParticles3D + 静态共享材质与色带）
	if _wake_particles == null or not is_instance_valid(_wake_particles):
		var cp := CPUParticles3D.new()
		cp.name = "SternWakeParticles"
		cp.position = Vector3(0.0, 0.05, ext.y * 0.95)
		cp.amount = 28 if is_big_ship else 18
		cp.lifetime = 0.85 if is_big_ship else 0.72
		cp.local_coords = false
		cp.emitting = false
		cp.visible = false
		cp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		var qsz := 0.28 if is_big_ship else 0.21
		cp.mesh = _get_shared_wake_quad("stern_big" if is_big_ship else "stern_small", qsz, Color(0.88, 0.96, 1.0, 0.78))
		cp.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		cp.emission_box_extents = Vector3(ext.x * 0.58, 0.02, 0.18 if is_big_ship else 0.14)
		cp.direction = Vector3(0.0, 0.14, 1.0)
		cp.spread = 38.0
		cp.initial_velocity_min = 0.55 if is_big_ship else 0.45
		cp.initial_velocity_max = 1.45 if is_big_ship else 1.15
		cp.gravity = Vector3(0.0, -0.45, 0.0)
		cp.damping_min = 1.6
		cp.damping_max = 2.6
		cp.scale_amount_min = 0.65
		cp.scale_amount_max = 1.35

		if _wake_grad_cache == null:
			var grad := Gradient.new()
			grad.set_color(0, Color(1.0, 1.0, 1.0, 0.90))
			grad.add_point(0.55, Color(0.82, 0.94, 0.99, 0.58))
			grad.set_color(grad.get_point_count() - 1, Color(0.68, 0.90, 0.96, 0.0))
			_wake_grad_cache = grad
		cp.color_ramp = _wake_grad_cache

		add_child(cp)
		_wake_particles = cp

	# 2. 动态方向船头破浪细水珠粒子（沿行进前沿两侧溅起像素水花）
	if _bow_spray_particles == null or not is_instance_valid(_bow_spray_particles):
		var bp := CPUParticles3D.new()
		bp.name = "BowSprayParticles"
		bp.position = Vector3(0.0, 0.06, -ext.y * 0.96)
		bp.amount = 22 if is_big_ship else 14
		bp.lifetime = 0.48 if is_big_ship else 0.38
		bp.local_coords = false
		bp.emitting = false
		bp.visible = false
		bp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		var bsz := 0.14 if is_big_ship else 0.105
		bp.mesh = _get_shared_wake_quad("bow_big" if is_big_ship else "bow_small", bsz, Color(0.94, 0.98, 1.0, 0.88))
		bp.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		bp.emission_box_extents = Vector3(0.42 if is_big_ship else 0.24, 0.04, 0.12)
		bp.direction = Vector3(0.0, 0.85, 0.55).normalized()
		bp.spread = 56.0
		bp.initial_velocity_min = 1.15 if is_big_ship else 0.85
		bp.initial_velocity_max = 2.45 if is_big_ship else 1.85
		bp.gravity = Vector3(0.0, -7.8, 0.0)
		bp.damping_min = 0.8
		bp.damping_max = 1.6
		bp.scale_amount_min = 0.65
		bp.scale_amount_max = 1.25

		if _bow_grad_cache == null:
			var bgrad := Gradient.new()
			bgrad.set_color(0, Color(1.0, 1.0, 1.0, 0.96))
			bgrad.add_point(0.65, Color(0.86, 0.96, 1.0, 0.72))
			bgrad.set_color(bgrad.get_point_count() - 1, Color(0.76, 0.92, 0.98, 0.0))
			_bow_grad_cache = bgrad
		bp.color_ramp = _bow_grad_cache

		add_child(bp)
		_bow_spray_particles = bp

	# 3. 贴水 V 字破浪尾迹面片（boat_wake_hd2d.gdshader，实时朝向真实行进方向）
	if _wake_ribbon_mesh == null or not is_instance_valid(_wake_ribbon_mesh):
		var wm := MeshInstance3D.new()
		wm.name = "WakeRibbonMesh"
		var wplane := PlaneMesh.new()
		var plane_w := 6.4 if is_big_ship else 3.4
		_wake_ribbon_plane_len = 13.2 if is_big_ship else 7.8
		wplane.size = Vector2(plane_w, _wake_ribbon_plane_len)
		wm.mesh = wplane
		wm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wm.visible = false

		_wake_ribbon_mat = ShaderMaterial.new()
		_wake_ribbon_mat.shader = SHADER_BOAT_WAKE
		_wake_ribbon_mat.render_priority = 4
		_wake_ribbon_mat.set_shader_parameter("wake_intensity", 0.0)
		_wake_ribbon_mat.set_shader_parameter("scroll_phase", 0.0)
		_wake_ribbon_mat.set_shader_parameter("foam_color", Color(0.88, 0.96, 0.99, 1.0))
		_wake_ribbon_mat.set_shader_parameter("sub_color", Color(0.55, 0.84, 0.92, 0.92))
		_wake_ribbon_mat.set_shader_parameter("pixel_res", Vector2(56.0, 96.0) if is_big_ship else Vector2(48.0, 72.0))
		wm.material_override = _wake_ribbon_mat

		wm.position = Vector3(0.0, 0.045, _wake_ribbon_plane_len * 0.5 - ext.y - 0.18)
		add_child(wm)
		_wake_ribbon_mesh = wm


static func _get_flag_texture(state_id: int) -> Texture2D:
	if _flag_tex_cache.has(state_id):
		return _flag_tex_cache[state_id] as Texture2D
	var path: String = str(FLAG_TEXTURE_PATHS.get(state_id, ""))
	if path != "" and ResourceLoader.exists(path):
		var tex := load(path) as Texture2D
		if tex != null:
			_flag_tex_cache[state_id] = tex
			return tex
	return null


# ─── 姿态查询与兼容辅助 ───

func get_bow_cell() -> Vector2i:
	return bow_cell


func get_stern_cell() -> Vector2i:
	return compute_stern_cell(bow_cell, facing, boat_length)


func get_facing() -> Vector2i:
	return facing


func get_axis_dir() -> Vector2i:
	## 返回无符号轴向（兼容旧代码；前进请直接用 facing）
	return Vector2i(0, 1) if facing.y != 0 else Vector2i(1, 0)


func get_anchor_cell() -> Vector2i:
	## 兼容旧接口：等价返回船头格
	return bow_cell


func get_occupied_cells() -> Array[Vector2i]:
	return compute_cells_from_pose(bow_cell, facing, boat_length, boat_width)


func get_target_cells() -> Array[Vector2i]:
	return compute_cells_from_pose(_target_bow_cell, _target_facing, boat_length, boat_width)


func get_pivot_cell(pivot_mode: int) -> Vector2i:
	return compute_pivot_cell(bow_cell, facing, boat_length, pivot_mode, boat_width)


func compute_rotated_preview(pivot_mode: int, ccw_steps: int) -> Dictionary:
	return compute_rotated_pose(bow_cell, facing, boat_length, pivot_mode, ccw_steps, boat_width)


func compute_cells_for_bow(p_bow: Vector2i, p_facing: Vector2i = Vector2i.ZERO) -> Array[Vector2i]:
	var f := facing if p_facing == Vector2i.ZERO else normalize_facing(p_facing)
	return compute_cells_from_pose(p_bow, f, boat_length, boat_width)


func _compute_world_center(p_bow: Vector2i, p_facing: Vector2i) -> Vector3:
	if grid_manager == null:
		return global_position
	var cells := compute_cells_from_pose(p_bow, p_facing, boat_length, boat_width)
	return grid_manager.get_cells_center_world(cells, grid_manager.water_y)


func get_current_deck_y() -> float:
	var base_y := (balance.big_ship_deck_y if balance else 0.88) if is_big_ship else (grid_manager.deck_y if grid_manager else 0.48)
	if is_sinking:
		var prog := clampf(sink_elapsed / maxf(sink_duration, 0.1), 0.0, 1.0)
		return base_y - prog * (1.35 if is_big_ship else 0.95)
	return base_y


func is_busy() -> bool:
	return _motion_state != MotionState.IDLE or is_sinking


func is_controllable_by_p2() -> bool:
	return owner_state == OwnerState.ALLY and not is_sinking


func can_be_captured() -> bool:
	## 2026-12-02 简化规则：大船仅作为敌方船只，不允许玩家 2 争夺；失去操控权转中立后不可被任何一方夺回
	if is_sinking or is_big_ship:
		return false
	return true


func has_stationed_crew() -> bool:
	return owner_state == OwnerState.ALLY or owner_state == OwnerState.CAPTIVE_COUNTDOWN


func set_selected_highlight(enabled: bool) -> void:
	_selected_highlight = enabled
	_refresh_status_visuals()


# ─── 大船耐久、船桨、梯子与船舱入口 API ───

func _bind_big_ship_oar_nodes() -> void:
	_oar_nodes.clear()
	_oar_base_rots.clear()
	_oar_crew_badges.clear()
	if _ferry_body == null:
		return
	for o_name in ["Oar_L1", "Oar_L2", "Oar_R1", "Oar_R2"]:
		var n := _ferry_body.find_child(o_name, true, false) as Node3D
		if n != null:
			_oar_nodes.append(n)
			_oar_base_rots.append(n.rotation)
			var badge := Label3D.new()
			badge.name = "OarCrewBadge"
			badge.position = Vector3(0.0, 0.95, 0.0)
			badge.font_size = 30
			badge.outline_size = 8
			badge.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			badge.no_depth_test = true
			n.add_child(badge)
			_oar_crew_badges.append(badge)
	_refresh_oar_visuals()


func _refresh_oar_visuals() -> void:
	if not is_big_ship:
		return
	for i in range(mini(_oar_nodes.size(), oar_hps.size())):
		var n := _oar_nodes[i]
		if n == null or not is_instance_valid(n):
			continue
		var intact := oar_hps[i] > 0
		var intact_m := n.get_node_or_null("IntactMesh") as Node3D
		var broken_m := n.get_node_or_null("BrokenMesh") as Node3D
		if intact_m:
			intact_m.visible = intact
		if broken_m:
			broken_m.visible = not intact
		if i < _oar_crew_badges.size() and is_instance_valid(_oar_crew_badges[i]):
			var badge := _oar_crew_badges[i]
			if not intact or is_sinking:
				badge.visible = false
			elif owner_state == OwnerState.ALLY:
				badge.visible = true
				var occ := i < oar_crew_slots.size() and oar_crew_slots[i]
				badge.text = "●有人" if occ else "○空位"
				badge.modulate = Color(0.36, 1.0, 0.62) if occ else Color(0.82, 0.85, 0.88, 0.85)
			else:
				badge.visible = false


func get_intact_oar_count() -> int:
	## 2026-12-02 简化规则：大船 4 只船桨不再单独掉血/破坏，始终保持完好直至随大船沉没
	return 4 if is_big_ship else 1


func get_intact_oar_count_on_side(_side: int) -> int:
	return 2 if is_big_ship else 0


func get_effective_oars() -> int:
	if not is_big_ship:
		return 1
	if is_sinking or owner_state != OwnerState.ENEMY or not has_active_enemy_driver():
		return 0
	return 4


func get_oar_world_pos(oar_index: int) -> Vector3:
	if oar_index >= 0 and oar_index < _oar_nodes.size() and is_instance_valid(_oar_nodes[oar_index]):
		return _oar_nodes[oar_index].global_position
	var local_defaults := [
		Vector3(-1.90, 0.42, -1.65),
		Vector3(-1.90, 0.42, 1.65),
		Vector3(1.90, 0.42, -1.65),
		Vector3(1.90, 0.42, 1.65),
	]
	return to_global(local_defaults[clampi(oar_index, 0, 3)])


func damage_nearest_oar(_hit_world_pos: Vector3, _amount: int = 1, _max_range: float = 2.65) -> Dictionary:
	## 已移除船桨单独掉血设计：船桨始终保持完好
	return {"hit": false}


func destroy_nearest_oar_on_side(_hit_world_pos: Vector3, _side: int) -> bool:
	## 已移除船桨单独破坏设计：船桨始终保持完好
	return false


func _on_oar_broken(oar_index: int, deduct_durability: bool) -> void:
	_refresh_oar_visuals()
	_spawn_oar_hit_vfx(get_oar_world_pos(oar_index), true)
	var rem := get_intact_oar_count()
	big_ship_oar_broken.emit(self, oar_index, rem)
	if deduct_durability:
		apply_durability_damage(1)
	if is_sinking:
		return
	# 己方大船桨毁时，若该桨位正好有人则弹出至附近非敌船
	if owner_state == OwnerState.ALLY:
		if oar_index >= 0 and oar_index < oar_crew_slots.size() and oar_crew_slots[oar_index]:
			oar_crew_slots[oar_index] = false
			_sync_cabin_rowers_from_slots()
			big_ship_rower_ejected.emit(self, get_hatch_inner_world())
		elif cabin_rowers > rem:
			var overflow := cabin_rowers - rem
			cabin_rowers = rem
			for _i in range(overflow):
				big_ship_rower_ejected.emit(self, get_hatch_inner_world())
	# 桨全毁且未沉没：敌方转中立不可占领，己方保持己方成不动平台
	if rem <= 0:
		if owner_state == OwnerState.ENEMY:
			enemy_driver = null
			enemy_driver_is_temp = false
			set_owner_state(OwnerState.NEUTRAL)
	_refresh_status_visuals()


func apply_durability_damage(amount: int) -> void:
	if not is_big_ship or is_sinking or amount <= 0:
		return
	durability = maxi(durability - amount, 0)
	big_ship_durability_changed.emit(self, durability, max_durability)
	_refresh_status_visuals()
	if durability <= 0:
		# 耐久 <= 0 沉没优先级最高，高于桨全毁转中立
		start_sinking()


func _spawn_oar_hit_vfx(world_pos: Vector3, is_break: bool) -> void:
	var vfx_parent := get_parent()
	if vfx_parent == null or not is_inside_tree():
		return
	CombatVFXFactory._spawn_burst_particles(
		vfx_parent, world_pos, 18 if is_break else 8, 0.48 if is_break else 0.28, 0.12,
		Color(0.62, 0.42, 0.22, 1.0), Vector3.UP, 75.0, 1.6, 4.2, Vector3(0.0, -9.8, 0.0), 0.25, 0.25
	)
	if is_break:
		CombatVFXFactory._spawn_burst_particles(
			vfx_parent, world_pos - Vector3(0.0, 0.2, 0.0), 14, 0.55, 0.16,
			Color(0.86, 0.95, 1.0, 0.92), Vector3.UP, 70.0, 1.4, 3.2, Vector3(0.0, -7.5, 0.0), 0.35, 0.3
		)


func get_marker_world(marker_name: String, fallback_local: Vector3) -> Vector3:
	if _ferry_body != null and is_instance_valid(_ferry_body):
		var m := _ferry_body.find_child(marker_name, true, false) as Node3D
		if m != null:
			return m.global_position
	return to_global(fallback_local)


func get_helm_world_pos() -> Vector3:
	## 大船掌舵位在船尾矮木舵处 (0, 0.88, 3.2)；普通小船掌舵手固定在船头小旗子处 (0, 0.48, -1.35)
	return get_marker_world("HelmMarker", Vector3(0.0, 0.88, 3.2) if is_big_ship else Vector3(0.0, 0.48, -1.35))


func get_hatch_inner_world() -> Vector3:
	return get_marker_world("HatchInner", Vector3(0.0, 0.88, 0.85))


func get_hatch_outer_world(from_world: Vector3) -> Vector3:
	var left_p := get_marker_world("HatchOuterLeft", Vector3(-2.50, 0.48, 0.85))
	var right_p := get_marker_world("HatchOuterRight", Vector3(2.50, 0.48, 0.85))
	return left_p if from_world.distance_squared_to(left_p) <= from_world.distance_squared_to(right_p) else right_p


func spawn_hatch_ring_vfx(world_pos: Vector3, ring_color: Color = Color(0.35, 0.95, 0.72, 0.92)) -> void:
	var vfx_parent := get_parent()
	if vfx_parent == null or not is_inside_tree():
		return
	var ring := MeshInstance3D.new()
	var frame_plane := PlaneMesh.new()
	var frame_size := Vector2(0.84, 0.84)
	frame_plane.size = frame_size
	ring.mesh = frame_plane
	var rmat := ShaderMaterial.new()
	rmat.shader = SHADER_SELECTION_HD2D
	rmat.render_priority = 8
	rmat.set_shader_parameter("mode", 0)
	rmat.set_shader_parameter("world_size", frame_size)
	rmat.set_shader_parameter("pixel_density", 24.0)
	rmat.set_shader_parameter("primary_color", ring_color)
	rmat.set_shader_parameter("secondary_color", Color(minf(ring_color.r + 0.22, 1.0), minf(ring_color.g + 0.22, 1.0), minf(ring_color.b + 0.22, 1.0), ring_color.a))
	rmat.set_shader_parameter("outline_color", Color(0.08, 0.06, 0.05, 0.95))
	rmat.set_shader_parameter("pulse_speed", 0.0)
	rmat.set_shader_parameter("dash_speed", 1.8)
	rmat.set_shader_parameter("alpha_scale", 1.0)
	ring.material_override = rmat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	vfx_parent.add_child(ring)
	ring.global_position = world_pos + Vector3(0.0, 0.12, 0.0)
	ring.scale = Vector3(0.45, 1.0, 0.45)
	var tw := ring.create_tween()
	tw.set_parallel(true)
	tw.tween_property(ring, "scale", Vector3(2.1, 1.0, 2.1), 0.36).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(v: float) -> void:
		if is_instance_valid(rmat):
			rmat.set_shader_parameter("alpha_scale", v)
	, 1.0, 0.0, 0.36).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(ring.queue_free)


func get_ladder_info(side: int) -> Dictionary:
	## side: -1 左舷, +1 右舷
	var bot_name := "LadderLeftBottom" if side < 0 else "LadderRightBottom"
	var top_name := "LadderLeftTop" if side < 0 else "LadderRightTop"
	var bot := get_marker_world(bot_name, Vector3(-2.55 if side < 0 else 2.55, 0.48, 0.0))
	var top := get_marker_world(top_name, Vector3(-1.45 if side < 0 else 1.45, 0.88, 0.0))
	var landing_boat: Node3D = null
	var valid_landing := false
	if grid_manager != null:
		var q := grid_manager.query_walkable_surface(bot, 0.22, null)
		var b := q.get("boat", null) as Node3D
		if bool(q.get("supported", false)) and b != self:
			if b == null or not bool(b.get("is_sinking")):
				valid_landing = true
				landing_boat = b
	var raw_occ: Variant = _ladder_occupants.get(side, null)
	var occ: Node3D = null
	if raw_occ != null:
		if is_instance_valid(raw_occ):
			occ = raw_occ as Node3D
		else:
			_ladder_occupants[side] = null
	return {
		"side": side,
		"bottom": bot,
		"top": top,
		"valid_landing": valid_landing,
		"landing_boat": landing_boat,
		"occupied": occ != null,
		"occupant": occ,
	}


func try_acquire_ladder(side: int, climber: Node3D) -> bool:
	var raw_occ: Variant = _ladder_occupants.get(side, null)
	if raw_occ != null:
		if is_instance_valid(raw_occ):
			if raw_occ != climber:
				return false
		else:
			_ladder_occupants[side] = null
	_ladder_occupants[side] = climber
	return true


func release_ladder(side: int, climber: Node3D) -> void:
	var raw_occ: Variant = _ladder_occupants.get(side, null)
	if raw_occ == null or not is_instance_valid(raw_occ) or raw_occ == climber:
		_ladder_occupants[side] = null


func find_nearest_ladder_for_board(world_pos: Vector3, max_dist: float = 1.95) -> Dictionary:
	if not is_big_ship or is_sinking:
		return {}
	var best: Dictionary = {}
	var best_d2 := max_dist * max_dist
	for s in [-1, 1]:
		var info := get_ladder_info(s)
		var bot: Vector3 = info["bottom"]
		var dx := bot.x - world_pos.x
		var dz := bot.z - world_pos.z
		var d2 := dx * dx + dz * dz
		if d2 <= best_d2:
			best_d2 = d2
			best = info
			best["boat"] = self
	return best


func get_best_ladder_for_descend(from_world: Vector3) -> Dictionary:
	if not is_big_ship or is_sinking:
		return {}
	var best: Dictionary = {}
	var best_d2 := INF
	for s in [-1, 1]:
		var info := get_ladder_info(s)
		if not bool(info.get("valid_landing", false)):
			continue
		var top: Vector3 = info["top"]
		var d2 := top.distance_squared_to(from_world)
		if d2 < best_d2:
			best_d2 = d2
			best = info
			best["boat"] = self
	return best


func get_captive_slot_world_pos(slot_idx: int) -> Vector3:
	if not is_big_ship:
		return get_captive_world_pos()
	var idx := clampi(slot_idx, 0, 4)
	var fallbacks := [
		Vector3(0.0, 0.88, 2.2),
		Vector3(-1.1, 0.88, 1.5),
		Vector3(1.1, 0.88, 1.5),
		Vector3(-1.1, 0.88, -0.6),
		Vector3(1.1, 0.88, -0.6),
	]
	return get_marker_world("CaptivePos%d" % (idx + 1), fallbacks[idx])


func get_needed_crews_to_capture() -> int:
	if not is_big_ship:
		return 1
	var cur := (1 if ally_helmsman_present else 0) + cabin_rowers
	return maxi(2 - cur, 0)


func can_accept_more_ally_crew() -> bool:
	if is_sinking:
		return false
	if not is_big_ship:
		return owner_state == OwnerState.NEUTRAL or owner_state == OwnerState.TANGHE_TEMP
	if not can_be_captured():
		return false
	if owner_state == OwnerState.ALLY:
		return cabin_rowers < get_intact_oar_count()
	if owner_state == OwnerState.NEUTRAL or owner_state == OwnerState.TANGHE_TEMP:
		return count_alive_enemies_on_deck() <= 0 and not has_active_enemy_driver()
	return false


func _sync_cabin_rowers_from_slots() -> void:
	if not is_big_ship:
		return
	var cnt := 0
	for i in range(mini(oar_crew_slots.size(), oar_hps.size())):
		if oar_crew_slots[i] and oar_hps[i] > 0:
			cnt += 1
		else:
			oar_crew_slots[i] = false
	cabin_rowers = cnt


func get_selectable_big_ship_slots() -> Array[Dictionary]:
	## 返回己方大船当前所有有人的具体槽位（4 个桨位 + 1 个掌舵位）及其精确世界坐标，供框选按实际位置分别选中！
	var out: Array[Dictionary] = []
	if not is_big_ship or is_sinking or owner_state != OwnerState.ALLY:
		return out
	if ally_helmsman_present:
		out.append({
			"boat": self,
			"slot_type": "helm",
			"slot_index": -1,
			"world_pos": get_helm_world_pos(),
		})
	for i in range(mini(oar_crew_slots.size(), oar_hps.size())):
		if oar_crew_slots[i] and oar_hps[i] > 0:
			out.append({
				"boat": self,
				"slot_type": "oar",
				"slot_index": i,
				"world_pos": get_oar_world_pos(i),
			})
	return out


func withdraw_specific_slot(slot_type: String, slot_index: int) -> bool:
	## 玩家 2 框选并确认移动后，精准从大船指定桨位或掌舵位调出船手
	if not is_big_ship or is_sinking or owner_state != OwnerState.ALLY:
		return false
	if slot_type == "oar":
		if slot_index >= 0 and slot_index < oar_crew_slots.size() and oar_crew_slots[slot_index]:
			oar_crew_slots[slot_index] = false
			_sync_cabin_rowers_from_slots()
			spawn_hatch_ring_vfx(get_oar_world_pos(slot_index), Color(0.96, 0.86, 0.32, 0.92))
			_refresh_oar_visuals()
			_refresh_status_visuals()
			return true
		return false
	if slot_type == "helm":
		if ally_helmsman_present:
			ally_helmsman_present = false
			stationed_crew = null
			# 若仍有划桨手，保持大船无掌舵（转中立）
			set_owner_state(OwnerState.NEUTRAL)
			_refresh_oar_visuals()
			return true
		return false
	return false


func accept_ally_crew_into_big_ship(crew_node: Node3D = null) -> bool:
	## 玩家 2 船手到达大船入口并进舱：第 1 人为掌舵手，后续按空位补入完好桨位
	if not is_big_ship or not can_accept_more_ally_crew():
		return false
	spawn_hatch_ring_vfx(get_hatch_inner_world(), Color(0.32, 0.96, 0.65, 0.92))
	if not ally_helmsman_present:
		ally_helmsman_present = true
		stationed_crew = crew_node
	else:
		var placed := false
		for i in range(mini(oar_crew_slots.size(), oar_hps.size())):
			if oar_hps[i] > 0 and not oar_crew_slots[i]:
				oar_crew_slots[i] = true
				placed = true
				break
		if placed:
			_sync_cabin_rowers_from_slots()
		else:
			cabin_rowers = mini(cabin_rowers + 1, get_intact_oar_count())
	if ally_helmsman_present and cabin_rowers >= 1 and owner_state != OwnerState.ALLY:
		captive_state = CaptiveState.NONE
		set_owner_state(OwnerState.ALLY)
	_refresh_oar_visuals()
	_refresh_status_visuals()
	return true


func withdraw_one_ally_crew() -> bool:
	## 玩家 2 调走大船船手：优先取划桨手，最后才取掌舵手
	if not is_big_ship:
		return release_stationed_crew()
	if owner_state != OwnerState.ALLY:
		return false
	for i in range(oar_crew_slots.size() - 1, -1, -1):
		if oar_crew_slots[i]:
			return withdraw_specific_slot("oar", i)
	if cabin_rowers > 0:
		cabin_rowers -= 1
		spawn_hatch_ring_vfx(get_hatch_inner_world(), Color(0.96, 0.86, 0.32, 0.92))
		_refresh_oar_visuals()
		_refresh_status_visuals()
		return true
	if ally_helmsman_present:
		return withdraw_specific_slot("helm", -1)
	return false


func start_sinking() -> void:
	if is_sinking:
		return
	is_sinking = true
	is_sinking_past_walkable = false
	sink_elapsed = 0.0
	_sink_fx_timer = 0.0
	sink_duration = (balance.big_ship_sink_duration if balance else 5.0) if is_big_ship else (balance.small_boat_sink_duration if balance else 3.0)
	_motion_state = MotionState.IDLE
	_sail_speed = 0.0
	_wake_intensity = 0.0
	_sail_ram_steps.clear()
	_sail_ram_big_ship = null
	_small_ram_target_big = null
	_selected_highlight = false

	# 停止航行尾迹与水花粒子，交由沉没动画接管
	if _wake_particles != null and is_instance_valid(_wake_particles):
		_wake_particles.emitting = false
	if _bow_spray_particles != null and is_instance_valid(_bow_spray_particles):
		_bow_spray_particles.emitting = false
	if _wake_ribbon_mesh != null and is_instance_valid(_wake_ribbon_mesh):
		_wake_ribbon_mesh.visible = false
	if _wake_ribbon_mat != null:
		_wake_ribbon_mat.set_shader_parameter("wake_intensity", 0.0)

	# 沉没前将视觉船壳复位至基准姿态，避免与沉没倾斜冲突
	for i in range(mini(_hull_visual_nodes.size(), _hull_visual_base_xforms.size())):
		var vn := _hull_visual_nodes[i]
		if vn != null and is_instance_valid(vn):
			vn.transform = _hull_visual_base_xforms[i]
	_rock_heave = 0.0
	_rock_heave_vel = 0.0
	_rock_pitch = 0.0
	_rock_pitch_vel = 0.0
	_rock_roll = 0.0
	_rock_roll_vel = 0.0

	_play_boat_sfx("boat_sink_groan", global_position, 0.0)

	# 小船撞毁切换为折断两半模型
	if not is_big_ship and ResourceLoader.exists(FERRY_BROKEN_SCENE_PATH):
		var packed := load(FERRY_BROKEN_SCENE_PATH) as PackedScene
		if packed:
			if _ferry_body != null and is_instance_valid(_ferry_body):
				_ferry_body.queue_free()
			_hull_visual_nodes.clear()
			_hull_visual_base_xforms.clear()
			_ferry_body = packed.instantiate() as Node3D
			_ferry_body.name = "BrokenFerryModel"
			add_child(_ferry_body)
			_broken_bow_half = _ferry_body.get_node_or_null("BowHalf") as Node3D
			_broken_stern_half = _ferry_body.get_node_or_null("SternHalf") as Node3D

	# 断口/沉没木屑、水花粒子、扩散波纹与浮木碎屑
	var vfx_parent := get_parent()
	if vfx_parent != null and is_inside_tree():
		CombatVFXFactory._spawn_burst_particles(
			vfx_parent, global_position + Vector3(0.0, 0.45, 0.0), 26, 0.65, 0.16,
			Color(0.58, 0.38, 0.20, 1.0), Vector3.UP, 85.0, 2.0, 5.2, Vector3(0.0, -9.8, 0.0), 0.35, 0.35
		)
		CombatVFXFactory._spawn_burst_particles(
			vfx_parent, global_position + Vector3(0.0, 0.12, 0.0), 28, 0.78, 0.22,
			Color(0.86, 0.96, 1.0, 0.92), Vector3.UP, 78.0, 1.6, 4.0, Vector3(0.0, -7.2, 0.0), 0.55, 0.42
		)
		CombatVFXFactory.spawn_water_ripple(
			vfx_parent,
			global_position,
			2.9 if is_big_ship else 1.95,
			0.70,
			Color(0.84, 0.96, 1.0, 0.88),
			true
		)
		CombatVFXFactory.spawn_wood_debris_water(vfx_parent, global_position, 1.35 if is_big_ship else 1.0)

	_refresh_status_visuals()
	boat_sinking_started.emit(self)
	if grid_manager != null:
		grid_manager.grid_changed.emit()


# ─── 航行、双枢轴旋转与水流推格（全部经由 RiverGridManager 原子校验与锁格） ───

func _start_sail_motion(target_bow: Vector2i, path_bows: Array[Vector2i], is_river_current: bool = false, current_dur: float = 1.35) -> void:
	var cell_sz := grid_manager.cell_size if grid_manager else 2.5
	_motion_state = MotionState.SAILING
	if grid_manager != null and grid_manager.has_method("refresh_all_boat_bridges"):
		grid_manager.call("refresh_all_boat_bridges")
	else:
		refresh_neighbor_bridges()
	_target_bow_cell = target_bow
	_target_facing = facing
	_sail_start_pos = global_position
	_sail_target_pos = _compute_world_center(target_bow, facing)
	var diff := _sail_target_pos - _sail_start_pos
	_sail_total_dist = diff.length()
	_sail_dir = diff / maxf(_sail_total_dist, 0.0001)
	_sail_traveled = 0.0
	_sail_speed = 0.0
	_prev_forward_speed_for_rock = 0.0
	var init_local_dir := global_basis.inverse() * _sail_dir
	init_local_dir.y = 0.0
	if init_local_dir.length_squared() > 0.001:
		_last_wake_local_dir = init_local_dir.normalized()
	_sail_path_bows = path_bows
	_sail_last_released_idx = 0

	if is_river_current:
		# 水流顺推：柔和启动与收尾，整体耗时约 current_dur 秒
		var avg_spd := _sail_total_dist / maxf(current_dur, 0.4)
		_sail_max_speed = maxf(avg_spd * 1.42, 1.2)
		_sail_accel = maxf(_sail_max_speed / 0.55, 1.8)
		_sail_decel = maxf(_sail_max_speed / 0.65, 1.5)
	elif is_big_ship:
		# 大船速度随有效桨数线性缩放，起步厚重
		var eff_ratio := clampf(float(get_effective_oars()) / float(maxi(oar_hps.size(), 4)), 0.25, 1.0)
		var spd_cells := (balance.big_ship_move_speed_cells if balance else 0.72) * eff_ratio
		_sail_max_speed = maxf(spd_cells * cell_sz, 0.45)
		_sail_accel = maxf(0.85 * cell_sz * eff_ratio, 0.55)
		_sail_decel = maxf(0.95 * cell_sz, 0.65)
	else:
		# 真实划船手感：起步柔和加速 -> 稳速持续巡航 -> 临近目标水阻柔和滑停
		var spd_cells := balance.boat_move_speed_cells if balance else 1.25
		var acc_cells := balance.boat_accel_cells if balance else 1.65
		var dec_cells := balance.boat_decel_cells if balance else 1.30
		_sail_max_speed = maxf(spd_cells * cell_sz, 1.0)
		_sail_accel = maxf(acc_cells * cell_sz, 1.0)
		_sail_decel = maxf(dec_cells * cell_sz, 0.8)


func command_sail_to_bow(
	target_bow: Vector2i,
	allow_upstream: bool = false,
	allow_exit_downstream: bool = false
) -> bool:
	if grid_manager == null or is_sinking or target_bow == bow_cell:
		return false
	if is_busy():
		# 允许玩家 2 用新命令覆盖中断小船正在进行的撞击
		if _small_ram_target_big != null:
			_abort_small_ram_at_current_cell()
		else:
			return false
	var plan: Dictionary = grid_manager.request_boat_sail(self, target_bow, allow_upstream, allow_exit_downstream)
	if not bool(plan.get("ok", false)):
		return false

	var final_bow: Vector2i = plan.get("final_bow", target_bow) as Vector2i
	var pb: Array[Vector2i] = plan.get("path_bows", [bow_cell, final_bow]) as Array[Vector2i]
	_sail_ram_steps = (plan.get("ram_steps", {}) as Dictionary).duplicate(true)
	_sail_ram_big_ship = plan.get("ram_big_ship", null) as Node3D
	_sail_rammed_ids.clear()
	_small_ram_target_big = null
	_start_sail_motion(final_bow, pb, false)
	return true


func command_ram_big_ship(target_big: BoatEntity, stop_bow: Vector2i, hit_side: int) -> bool:
	## 玩家 2 命令小船主动冲撞大船（含紧贴距离 0，允许撞击己方大船，中途可被新命令覆盖中断）
	if grid_manager == null or is_big_ship or is_sinking or target_big == null or not is_instance_valid(target_big) or target_big.is_sinking:
		return false
	if is_busy():
		if _small_ram_target_big != null:
			_abort_small_ram_at_current_cell()
		else:
			return false
	_small_ram_target_big = target_big
	_small_ram_hit_side = hit_side
	if stop_bow == bow_cell:
		# 紧贴大船（距离 0）：立刻结算撞击！
		_resolve_small_ram_impact()
		return true
	var plan: Dictionary = grid_manager.request_boat_sail(self, stop_bow, false, false)
	if not bool(plan.get("ok", false)):
		_small_ram_target_big = null
		return false
	var pb: Array[Vector2i] = plan.get("path_bows", [bow_cell, stop_bow]) as Array[Vector2i]
	_sail_ram_steps.clear()
	_sail_ram_big_ship = null
	_sail_rammed_ids.clear()
	_start_sail_motion(stop_bow, pb, false)
	return true


func _abort_small_ram_at_current_cell() -> void:
	## 玩家 2 用新命令覆盖中断小船冲撞：就近落回当前所在整数格并释放旧锁格
	_small_ram_target_big = null
	_small_ram_hit_side = 0
	if _sail_path_bows.size() >= 2 and _sail_total_dist > 0.01:
		var prog := clampf(_sail_traveled / _sail_total_dist, 0.0, 1.0)
		var idx := clampi(int(round(prog * float(_sail_path_bows.size() - 1))), 0, _sail_path_bows.size() - 1)
		bow_cell = _sail_path_bows[idx]
	_target_bow_cell = bow_cell
	_target_facing = facing
	_motion_state = MotionState.IDLE
	_sail_speed = 0.0
	_sail_path_bows.clear()
	global_position = _compute_world_center(bow_cell, facing)
	if grid_manager != null:
		grid_manager.commit_boat_motion(self, get_occupied_cells(), get_occupied_cells())


func _try_dedup_ram_frame(other: BoatEntity) -> bool:
	var f_id := Engine.get_physics_frames()
	var oid := other.get_instance_id()
	if int(_last_ram_frame_with.get(oid, -1)) == f_id:
		return false
	_last_ram_frame_with[oid] = f_id
	other._last_ram_frame_with[get_instance_id()] = f_id
	return true


func _resolve_small_ram_impact() -> void:
	var raw_target := _small_ram_target_big
	var side := _small_ram_hit_side
	_small_ram_target_big = null
	_small_ram_hit_side = 0
	if is_instance_valid(raw_target):
		var target := raw_target as BoatEntity
		if target != null and not target.is_sinking:
			if _try_dedup_ram_frame(target):
				_trigger_ram_impact_feedback(target)
				if side != 0:
					# 撞击侧面：毁掉该侧最近 1 个完好桨（若无完好桨则仅扣耐久）
					target.destroy_nearest_oar_on_side(global_position, side)
				target.apply_durability_damage(1)
				boat_rammed_target.emit(self, target, side)
	start_sinking()


func command_sail_to(target_bow: Vector2i) -> bool:
	## 兼容便捷入口
	return command_sail_to_bow(target_bow, false, false)


func command_rotate_around_pivot(pivot_mode: int, ccw_steps: int) -> bool:
	## 绕指定枢轴旋转 ccw_steps * 90°（正=逆时针，负=顺时针）
	if grid_manager == null or is_sinking:
		return false
	if is_busy():
		if _small_ram_target_big != null:
			_abort_small_ram_at_current_cell()
		else:
			return false
	var norm_steps := ccw_steps % 4
	if norm_steps == 0:
		return false
	var anim_steps := norm_steps
	if anim_steps == 3:
		anim_steps = -1
	elif anim_steps == -3:
		anim_steps = 1

	var plan: Dictionary = grid_manager.request_boat_rotate(self, pivot_mode, ccw_steps)
	if not bool(plan.get("ok", false)):
		return false

	var preview: Dictionary = plan["preview"]
	var pivot_cell: Vector2i = preview["pivot_cell"]
	var new_bow: Vector2i = preview["bow_cell"]
	var new_facing: Vector2i = preview["facing"]

	var base_dur := (balance.big_ship_rotate_duration if balance else 1.05) if is_big_ship else (balance.boat_rotate_duration if balance else 0.58)
	var dur := maxf(base_dur * float(maxi(absi(anim_steps), 1)), 0.28)

	_motion_state = MotionState.ROTATING
	if grid_manager != null and grid_manager.has_method("refresh_all_boat_bridges"):
		grid_manager.call("refresh_all_boat_bridges")
	else:
		refresh_neighbor_bridges()
	_target_bow_cell = new_bow
	_target_facing = new_facing
	if bool(preview.get("use_center_pivot", false)):
		_rot_pivot_world = _compute_world_center(bow_cell, facing)
	else:
		_rot_pivot_world = grid_manager.grid_to_world(pivot_cell, grid_manager.water_y)
	_rot_start_offset = global_position - _rot_pivot_world
	_rot_start_yaw = rotation.y
	_rot_total_angle = float(anim_steps) * (PI * 0.5)
	_rot_elapsed = 0.0
	_rot_duration = dur
	_prev_rot_angle_for_rock = 0.0
	_rot_splash_timer = 0.0
	return true


func command_rotate_90(ccw: bool = true) -> bool:
	## 便捷 90° 旋转：ccw=true 绕船头逆时针，ccw=false 绕船尾顺时针（奇数船自动绕中心）
	var pmode := PivotMode.BOW if ccw else PivotMode.STERN
	return command_rotate_around_pivot(pmode, 1 if ccw else -1)


func push_by_current_to(next_bow: Vector2i, duration: float) -> void:
	## 仅由 RiverGridManager.trigger_river_current() 调用（调用方已完成互斥校验与锁格）
	_start_sail_motion(next_bow, [bow_cell, next_bow], true, duration)
	apply_wave_nudge(Vector3(0.0, 0.0, 1.0), 0.55)


func get_current_sail_speed() -> float:
	return _sail_speed if _motion_state == MotionState.SAILING else 0.0


func _finish_motion_commit() -> void:
	var old_cells := get_occupied_cells()
	bow_cell = _target_bow_cell
	facing = _target_facing
	_motion_state = MotionState.IDLE
	_sail_speed = 0.0
	_sail_traveled = _sail_total_dist
	_sail_path_bows.clear()
	_sail_last_released_idx = -1

	global_position = _compute_world_center(bow_cell, facing)
	rotation.y = facing_to_yaw(facing)

	if bow_cell.y >= 0:
		pending_gate_entry = false

	# 结算终点处尚未触发的撞击（含大船撞大船、小船撞大船）
	_trigger_ram_for_step_index(9999)
	if _sail_ram_big_ship != null and is_instance_valid(_sail_ram_big_ship) and not bool(_sail_ram_big_ship.get("is_sinking")):
		var target_big := _sail_ram_big_ship as BoatEntity
		_sail_ram_big_ship = null
		if target_big != null and _try_dedup_ram_frame(target_big):
			_trigger_ram_impact_feedback(target_big)
			target_big.apply_durability_damage(2)
			apply_durability_damage(2)
			boat_rammed_target.emit(self, target_big, 0)
	_sail_ram_steps.clear()
	_sail_ram_big_ship = null

	if _small_ram_target_big != null:
		_resolve_small_ram_impact()

	if grid_manager != null and not is_sinking:
		grid_manager.commit_boat_motion(self, old_cells, get_occupied_cells())
	_refresh_safe_harbor_flag()
	movement_finished.emit(self)


func _check_big_ship_real_hull_contact(tb: BoatEntity) -> bool:
	## 双向真实船壳接触检测：仅当大船前进端船壳与小船真实船壳发生几何重叠时才算真正撞上（严防提前隔空沉船）
	if tb == null or not is_instance_valid(tb) or tb.is_sinking:
		return false
	# 1. 检测大船前进方向前端 5 个船壳点是否已触及小船真实船壳
	var sail_local := global_basis.inverse() * _sail_dir
	var moving_forward := (sail_local.z <= 0.0) # 局部 -Z 为船头
	var front_pts: Array[Vector3]
	if moving_forward:
		front_pts = [
			Vector3(0.0, 0.48, -4.60),
			Vector3(-0.95, 0.48, -3.95),
			Vector3(0.95, 0.48, -3.95),
			Vector3(-1.55, 0.48, -2.90),
			Vector3(1.55, 0.48, -2.90),
		]
	else:
		front_pts = [
			Vector3(0.0, 0.48, 4.40),
			Vector3(-0.85, 0.48, 4.40),
			Vector3(0.85, 0.48, 4.40),
			Vector3(-1.55, 0.48, 4.30),
			Vector3(1.55, 0.48, 4.30),
		]
	for p in front_pts:
		if tb.fast_walkable_depth_world(to_global(p), 0.06, false) <= 0.06:
			return true
	# 2. 反向检测小船船壳关键点是否已进入大船真实船壳（覆盖横船被船头顶撞的情形）
	var small_pts: Array[Vector3] = [
		Vector3(0.0, 0.88, 0.0),
		Vector3(0.0, 0.88, -2.30),
		Vector3(0.0, 0.88, 2.30),
		Vector3(-0.98, 0.88, 0.0),
		Vector3(0.98, 0.88, 0.0),
	]
	for sp in small_pts:
		if fast_walkable_depth_world(tb.to_global(sp), 0.06, false) <= 0.06:
			return true
	return false


func _boats_share_any_cell(tb: BoatEntity) -> bool:
	if tb == null or not is_instance_valid(tb):
		return false
	var my_cells := get_occupied_cells()
	var tb_cells := tb.get_occupied_cells()
	for mc in my_cells:
		if mc in tb_cells:
			return true
	return false


func _check_big_ship_active_ram_contacts() -> void:
	## 大船航行中每物理帧检查计划撞击目标：仅当船体真实接触那一帧才触发小船沉没与扣耐久！
	if not is_big_ship or is_sinking or _sail_ram_steps.is_empty():
		return
	var keys := _sail_ram_steps.keys()
	for k in keys:
		var targets: Array = _sail_ram_steps[k] as Array
		var remaining: Array = []
		var dmg_total := 0
		for tn in targets:
			if not is_instance_valid(tn):
				continue
			var tb := tn as BoatEntity
			if tb == null or tb.is_sinking:
				continue
			if _sail_rammed_ids.has(tb.get_instance_id()):
				continue
			if not _check_big_ship_real_hull_contact(tb):
				remaining.append(tb)
				continue
			if not _try_dedup_ram_frame(tb):
				remaining.append(tb)
				continue
			_sail_rammed_ids[tb.get_instance_id()] = true
			_trigger_ram_impact_feedback(tb)
			tb.start_sinking()
			dmg_total += 1
			boat_rammed_target.emit(self, tb, 0)
		if remaining.is_empty():
			_sail_ram_steps.erase(k)
		else:
			_sail_ram_steps[k] = remaining
		if dmg_total > 0:
			apply_durability_damage(dmg_total)
			if is_sinking:
				return


func _trigger_ram_for_step_index(step_idx: int) -> void:
	## 抵达终点提交时的兜底结算：仅对确实与大船船壳接触或占格重叠的目标触发沉船（躲开的小船不再隔空被沉）
	if not is_big_ship or is_sinking or _sail_ram_steps.is_empty():
		return
	var keys := _sail_ram_steps.keys()
	keys.sort()
	for k in keys:
		var ki := int(k)
		if ki > step_idx:
			continue
		var targets: Array = _sail_ram_steps[k] as Array
		_sail_ram_steps.erase(k)
		var dmg_total := 0
		for tn in targets:
			if not is_instance_valid(tn):
				continue
			var tb := tn as BoatEntity
			if tb == null or tb.is_sinking:
				continue
			if _sail_rammed_ids.has(tb.get_instance_id()):
				continue
			if not _check_big_ship_real_hull_contact(tb) and not _boats_share_any_cell(tb):
				continue
			if not _try_dedup_ram_frame(tb):
				continue
			_sail_rammed_ids[tb.get_instance_id()] = true
			_trigger_ram_impact_feedback(tb)
			tb.start_sinking()
			dmg_total += 1
			boat_rammed_target.emit(self, tb, 0)
		if dmg_total > 0:
			apply_durability_damage(dmg_total)
			if is_sinking:
				return


func _refresh_safe_harbor_flag() -> void:
	# 彻底移除港湾安全区保护与免疫水流功能，保留字段名以兼容外部只读引用
	in_safe_harbor = false


# ─── 控制权、唯一敌方驾驶员与俘虏状态机流转 ───

func set_owner_state(new_state: int) -> void:
	if owner_state == new_state:
		return
	var old := owner_state
	owner_state = new_state
	if new_state == OwnerState.CAPTIVE_COUNTDOWN:
		captive_duration = balance.captive_execute_duration if balance else 10.0
		if captive_timer <= 0.0:
			captive_timer = captive_duration
	elif new_state == OwnerState.ALLY:
		captive_state = CaptiveState.NONE
		captive_timer = 0.0
		enemy_driver = null
		enemy_driver_is_temp = false
	elif new_state != OwnerState.CAPTIVE_COUNTDOWN:
		if captive_state == CaptiveState.NONE:
			captive_timer = 0.0
	_refresh_status_visuals()
	_trigger_flag_capture_bounce()
	if new_state == OwnerState.ALLY:
		_play_boat_sfx("boat_capture", global_position, 0.0)
	owner_state_changed.emit(self, old, new_state)


func has_active_enemy_driver() -> bool:
	if not is_instance_valid(enemy_driver):
		enemy_driver = null
		enemy_driver_is_temp = false
		return false
	if enemy_driver.has_method("is_alive_target") and not bool(enemy_driver.call("is_alive_target")):
		enemy_driver = null
		enemy_driver_is_temp = false
		return false
	return true


func can_accept_enemy_temp_driver() -> bool:
	# 2026-12-01 新规则：敌方武士禁止代驾大船
	if is_big_ship or is_sinking:
		return false
	if in_safe_harbor or enemy_takeover_cooldown > 0.0:
		return false
	if has_active_enemy_driver():
		return false
	return owner_state == OwnerState.NEUTRAL or owner_state == OwnerState.TANGHE_TEMP or owner_state == OwnerState.CAPTIVE_COUNTDOWN


func assign_enemy_driver(driver: Node3D, is_temp: bool = false) -> bool:
	## 分配唯一敌方驾驶员（专职敌船手 或 临时接管的 1 名武士）：
	## - 若已有其他有效驾驶员则拒绝（确保多名武士同船时至多 1 人接管）；
	## - 在中立船/无主船上接管后转为 ENEMY；在俘虏船上保持 CAPTIVE_COUNTDOWN 但允许该武士划船。
	if driver == null or not is_instance_valid(driver):
		return false
	if is_sinking:
		return false
	if is_big_ship and owner_state != OwnerState.ENEMY:
		# 大船丢失操控权转为中立后不可被任何一方夺回，自然随水流漂流
		return false
	if in_safe_harbor and owner_state == OwnerState.ALLY:
		return false
	if has_active_enemy_driver() and enemy_driver != driver:
		return false
	enemy_driver = driver
	enemy_driver_is_temp = is_temp
	if owner_state == OwnerState.NEUTRAL or owner_state == OwnerState.TANGHE_TEMP:
		set_owner_state(OwnerState.ENEMY)
	elif owner_state == OwnerState.ALLY:
		capture_ally_crew()
	_refresh_status_visuals()
	return true


func release_enemy_driver(driver: Node3D, start_takeover_cooldown: bool = false) -> void:
	## 船手被杀或临时接管武士脱离水手身份时调用：
	## - 立刻清除敌方控制权：若无俘虏则船只立刻变为 NEUTRAL（中立）；
	## - 若本船仍有未解救/待清敌的我方俘虏，保持 CAPTIVE_COUNTDOWN 等待清敌与普攻解救。
	if enemy_driver != driver and is_instance_valid(enemy_driver):
		return
	enemy_driver = null
	enemy_driver_is_temp = false
	if start_takeover_cooldown:
		enemy_takeover_cooldown = balance.enemy_temp_takeover_delay if balance else 1.4
	if owner_state == OwnerState.ENEMY:
		set_owner_state(OwnerState.NEUTRAL)
	else:
		_refresh_status_visuals()


func capture_ally_crew() -> bool:
	## 敌方武士登上我方船（非安全港湾）：捆绑当前掌舵船手；
	## 2026-12-02 新规则：若甲板上还有多余空闲小人，则该小人立刻自动补位掌舵（船保持 ALLY，敌武士需间隔后再俘虏下一个）！
	if in_safe_harbor or is_sinking:
		return false
	if owner_state == OwnerState.ALLY:
		if is_big_ship:
			captive_state = CaptiveState.BOUND
			captive_duration = balance.captive_execute_duration if balance else 10.0
			captive_timer = captive_duration
			captive_crew_count = clampi((1 if ally_helmsman_present else 0) + cabin_rowers, 1, 5)
			cabin_rowers = 0
			oar_crew_slots = [false, false, false, false]
			ally_helmsman_present = false
			spawn_hatch_ring_vfx(get_hatch_inner_world(), Color(1.0, 0.42, 0.22, 0.92))
			_refresh_oar_visuals()
			set_owner_state(OwnerState.CAPTIVE_COUNTDOWN)
			return true
		# 小船：若有真实 CrewUnit 掌舵手，将其设为被捆俘虏并检查是否有备用小人立刻补位
		if is_instance_valid(stationed_crew) and stationed_crew.has_method("set_bound_captive"):
			var old_crew := stationed_crew
			stationed_crew = null
			old_crew.set("stationed_boat", null)
			old_crew.call("set_bound_captive", true)
			var spare := _pick_idle_deck_crew()
			if spare != null:
				stationed_crew = spare
				spare.call("assign_as_stationed_on_boat", self)
				_refresh_status_visuals()
				return true
		captive_state = CaptiveState.BOUND
		captive_duration = balance.captive_execute_duration if balance else 10.0
		captive_timer = captive_duration
		set_owner_state(OwnerState.CAPTIVE_COUNTDOWN)
		return true
	return owner_state == OwnerState.CAPTIVE_COUNTDOWN


func is_captive_bound() -> bool:
	return captive_state == CaptiveState.BOUND


func get_captive_world_pos() -> Vector3:
	if _crew_avatar_root and is_instance_valid(_crew_avatar_root):
		return _crew_avatar_root.global_position
	return to_global(Vector3(0.0, 0.88, 2.2) if is_big_ship else Vector3(0.0, 0.55, -1.35))


func rescue_bound_captive() -> bool:
	## 玩家 1 普通攻击命中一次解救被捆绑的我方水手：
	## - 大船规则：解救任意 1 人即恢复己方归属（其余俘虏自动回归或继续待救），小船需清敌复权
	if captive_state != CaptiveState.BOUND:
		return false
	_captive_rescue_anim_timer = 0.24
	_play_crew_sprite_action("captive_rescue", true)
	_spawn_captive_rescue_vfx()
	if is_big_ship:
		captive_crew_count = maxi(captive_crew_count - 1, 0)
		ally_helmsman_present = true
		if captive_crew_count > 0:
			var restored := 0
			for i in range(mini(oar_crew_slots.size(), oar_hps.size())):
				if restored >= captive_crew_count:
					break
				if oar_hps[i] > 0:
					oar_crew_slots[i] = true
					restored += 1
			_sync_cabin_rowers_from_slots()
		captive_state = CaptiveState.NONE
		captive_timer = 0.0
		_refresh_oar_visuals()
		set_owner_state(OwnerState.ALLY)
		captive_rescued.emit(self)
		return true
	# 同步解救甲板上被捆的真实 CrewUnit 实体
	for n in get_tree().get_nodes_in_group("crew_units"):
		if is_instance_valid(n) and bool(n.get("is_bound_captive")) and is_world_pos_on_deck((n as Node3D).global_position, 0.35, false):
			n.call("set_bound_captive", false)
			if not is_instance_valid(stationed_crew):
				stationed_crew = n as Node3D
				n.call("assign_as_stationed_on_boat", self)
	captive_state = CaptiveState.RESCUED_WAITING_CLEAR
	captive_timer = 0.0
	if count_alive_enemies_on_deck() <= 0:
		captive_state = CaptiveState.NONE
		set_owner_state(OwnerState.ALLY)
		captive_rescued.emit(self)
	else:
		_refresh_status_visuals()
	return true


func _spawn_captive_rescue_vfx() -> void:
	## UIX-04：斩绳解救俘虏视觉反馈（断绳金褐碎屑 + 翠金星芒粒子 + 扩散翠金光环）
	var vfx_parent: Node = get_parent()
	if vfx_parent == null or not is_inside_tree():
		return
	var pos := get_captive_world_pos() + Vector3(0.0, 0.55, 0.0)
	# 1. 断绳金褐麻绳碎屑崩散
	CombatVFXFactory._spawn_burst_particles(
		vfx_parent, pos, 16, 0.52, 0.11,
		Color(0.84, 0.66, 0.32, 1.0),
		Vector3(0.0, 0.65, 0.0), 82.0, 1.8, 4.2,
		Vector3(0.0, -9.8, 0.0), 0.25, 0.28
	)
	# 2. 翠金星芒粒子上浮
	CombatVFXFactory._spawn_burst_particles(
		vfx_parent, pos + Vector3(0.0, 0.12, 0.0), 14, 0.62, 0.16,
		Color(0.45, 1.0, 0.68, 1.0),
		Vector3.UP, 68.0, 1.2, 3.0,
		Vector3(0.0, 0.5, 0.0), 1.8, 0.35
	)
	# 3. 扩散翠金像素方框反馈
	var ring := MeshInstance3D.new()
	ring.name = "CaptiveRescueRing"
	var frame_plane := PlaneMesh.new()
	var frame_size := Vector2(0.96, 0.96)
	frame_plane.size = frame_size
	ring.mesh = frame_plane
	var rmat := ShaderMaterial.new()
	rmat.shader = SHADER_SELECTION_HD2D
	rmat.render_priority = 8
	rmat.set_shader_parameter("mode", 0)
	rmat.set_shader_parameter("world_size", frame_size)
	rmat.set_shader_parameter("pixel_density", 24.0)
	rmat.set_shader_parameter("primary_color", Color(0.42, 1.0, 0.68, 0.96))
	rmat.set_shader_parameter("secondary_color", Color(0.96, 0.84, 0.38, 0.94))
	rmat.set_shader_parameter("outline_color", Color(0.08, 0.06, 0.05, 0.95))
	rmat.set_shader_parameter("pulse_speed", 0.0)
	rmat.set_shader_parameter("dash_speed", 2.0)
	rmat.set_shader_parameter("alpha_scale", 1.0)
	ring.material_override = rmat
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	vfx_parent.add_child(ring)
	ring.global_position = pos - Vector3(0.0, 0.35, 0.0)
	ring.scale = Vector3(0.45, 1.0, 0.45)
	var tw := ring.create_tween()
	tw.set_parallel(true)
	tw.tween_property(ring, "scale", Vector3(2.6, 1.0, 2.6), 0.42).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(v: float) -> void:
		if is_instance_valid(rmat):
			rmat.set_shader_parameter("alpha_scale", v)
	, 1.0, 0.0, 0.42).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(ring.queue_free)


func count_alive_enemies_on_deck() -> int:
	var cnt := 0
	for n in get_tree().get_nodes_in_group("combat_enemies"):
		if not is_instance_valid(n) or not (n is Node3D):
			continue
		if n.has_method("is_alive_target") and not bool(n.call("is_alive_target")):
			continue
		if is_world_pos_on_deck((n as Node3D).global_position, 0.24, false):
			cnt += 1
	return cnt


func has_extra_samurai_for_execution() -> bool:
	## 仅当船上除了敌方驾驶员（船手）之外，至少还有 1 名存活敌方武士时，才会处决被捆人质！
	var cur_driver := enemy_driver if has_active_enemy_driver() else null
	for n in get_tree().get_nodes_in_group("combat_enemies"):
		if not is_instance_valid(n) or not (n is Node3D):
			continue
		if n == cur_driver:
			continue
		if n.has_method("is_alive_target") and not bool(n.call("is_alive_target")):
			continue
		if n.has_method("is_samurai_role") and not bool(n.call("is_samurai_role")):
			continue
		if is_world_pos_on_deck((n as Node3D).global_position, 0.24, false):
			return true
	return false


func on_enemy_boarded() -> void:
	if in_safe_harbor:
		return
	if owner_state == OwnerState.ALLY:
		capture_ally_crew()


func on_all_enemies_cleared() -> void:
	if pending_gate_entry:
		return
	enemy_driver = null
	enemy_driver_is_temp = false
	match owner_state:
		OwnerState.CAPTIVE_COUNTDOWN:
			# 只有“已解救水手”且船上无敌兵时才自动恢复 ALLY；若水手仍被捆着，则继续等待玩家普攻一刀解救！
			if captive_state == CaptiveState.RESCUED_WAITING_CLEAR:
				captive_state = CaptiveState.NONE
				set_owner_state(OwnerState.ALLY)
				captive_rescued.emit(self)
			else:
				_refresh_status_visuals()
		OwnerState.ENEMY:
			set_owner_state(OwnerState.NEUTRAL)


func _pick_idle_deck_crew(exclude_crew: Node3D = null) -> Node3D:
	## 统一仲裁：从甲板上筛选所有空闲、未被捆的真实 CrewUnit，随机选 1 名（防多小人同时抵达重复接管或把正在离开的船手抓回）
	if is_big_ship or is_sinking or not is_inside_tree():
		return null
	var candidates: Array[Node3D] = []
	for n in get_tree().get_nodes_in_group("crew_units"):
		if not is_instance_valid(n) or not (n is Node3D) or n == exclude_crew:
			continue
		if not n.has_method("is_idle_for_auto_takeover") or not bool(n.call("is_idle_for_auto_takeover")):
			continue
		if is_world_pos_on_deck((n as Node3D).global_position, 0.25, false):
			candidates.append(n as Node3D)
	if candidates.is_empty():
		return null
	return candidates[randi() % candidates.size()]


func pick_crew_for_transfer() -> Node3D:
	## 从本小船挑选 1 名真实存活的 CrewUnit 用于派往他船：优先派多余空闲船手（保持本船可控），其次派当前掌舵手
	if is_big_ship or is_sinking:
		return null
	var idle_spare := _pick_idle_deck_crew(stationed_crew)
	if idle_spare != null:
		return idle_spare
	if is_instance_valid(stationed_crew) and stationed_crew.has_method("is_selectable_by_p2") and bool(stationed_crew.call("is_selectable_by_p2")):
		return stationed_crew
	return null


func try_auto_takeover_by_deck_crew() -> bool:
	## 2026-12-02 新规则：中立/无主小船只要有空闲小人在甲板上且无敌兵，由船只统一随机选 1 名接管，绝不重复触发
	if is_big_ship or is_sinking:
		return false
	if owner_state != OwnerState.NEUTRAL and owner_state != OwnerState.TANGHE_TEMP:
		return false
	if count_alive_enemies_on_deck() > 0 or has_active_enemy_driver():
		return false
	var chosen := _pick_idle_deck_crew()
	if chosen == null:
		return false
	stationed_crew = chosen
	chosen.call("assign_as_stationed_on_boat", self)
	captive_state = CaptiveState.NONE
	set_owner_state(OwnerState.ALLY)
	return true


func try_auto_takeover_by_enemy_boatman() -> bool:
	## 敌方船手自动接管：非沉没中立小船上若站有存活、未在撤离/跳跃中的敌方 BOATMAN 且无敌方驾驶员，自动接管掌舵转为 ENEMY
	if is_big_ship or is_sinking or not is_inside_tree():
		return false
	if owner_state != OwnerState.NEUTRAL or has_active_enemy_driver():
		return false
	if enemy_takeover_cooldown > 0.0:
		return false
	var helm_pos := get_helm_world_pos()
	var best_bman: Node3D = null
	var best_d2 := INF
	for n in get_tree().get_nodes_in_group("combat_enemies"):
		if not is_instance_valid(n) or not (n is Node3D):
			continue
		if n.has_method("is_alive_target") and not bool(n.call("is_alive_target")):
			continue
		var is_bman := bool(n.call("is_boatman_role")) if n.has_method("is_boatman_role") else (int(n.get("role")) == 0)
		if not is_bman:
			continue
		if n.has_method("is_available_for_boatman_takeover"):
			if not bool(n.call("is_available_for_boatman_takeover")):
				continue
		elif bool(n.get("_is_evacuating")) or bool(n.get("_is_jumping")):
			continue
		var en3d := n as Node3D
		if not is_world_pos_on_deck(en3d.global_position, 0.25, false):
			continue
		var d2 := en3d.global_position.distance_squared_to(helm_pos)
		if d2 < best_d2:
			best_d2 = d2
			best_bman = en3d
	if best_bman == null:
		return false
	if assign_enemy_driver(best_bman, false):
		best_bman.set("_driving_boat", self)
		best_bman.set("_is_temp_driver", false)
		if best_bman.has_method("_update_visual_ui"):
			best_bman.call("_update_visual_ui")
		return true
	return false


func on_stationed_crew_detached(crew: Node3D) -> void:
	## 掌舵小人转移或死亡时，优先从甲板剩余空闲小人（严格排除正在离开的 crew 本人）中立刻补位；无剩余小人则立刻转 NEUTRAL
	if stationed_crew == crew:
		stationed_crew = null
	if owner_state == OwnerState.ALLY and not is_big_ship and not is_sinking:
		var spare := _pick_idle_deck_crew(crew)
		if spare != null:
			stationed_crew = spare
			spare.call("assign_as_stationed_on_boat", self)
			_refresh_status_visuals()
			return
		set_owner_state(OwnerState.NEUTRAL)


func on_crew_boarded(crew_node: Node3D = null) -> void:
	if owner_state == OwnerState.NEUTRAL or owner_state == OwnerState.TANGHE_TEMP:
		stationed_crew = crew_node
		if is_instance_valid(crew_node) and crew_node.has_method("assign_as_stationed_on_boat"):
			crew_node.call("assign_as_stationed_on_boat", self)
		captive_state = CaptiveState.NONE
		set_owner_state(OwnerState.ALLY)


func release_stationed_crew() -> bool:
	if owner_state != OwnerState.ALLY:
		return false
	if is_instance_valid(stationed_crew) and stationed_crew.has_method("detach_from_stationed_boat"):
		stationed_crew.call("detach_from_stationed_boat")
		return true
	stationed_crew = null
	set_owner_state(OwnerState.NEUTRAL)
	return true


func set_tanghe_standing(is_standing: bool) -> void:
	## 大船丢失操控权后不可被任何一方夺回（含汤和临时控船）
	if is_big_ship:
		return
	if is_standing:
		if owner_state == OwnerState.NEUTRAL:
			set_owner_state(OwnerState.TANGHE_TEMP)
	else:
		if owner_state == OwnerState.TANGHE_TEMP:
			set_owner_state(OwnerState.NEUTRAL)


# ─── 二阶弹簧阻尼船体视觉晃动、水花尾迹与撞船反馈接口 ───

func register_deck_step_load(world_pos: Vector3, weight: float = 1.0) -> void:
	## 累加本物理帧甲板站立/踩踏偏心载荷（仅作用于视觉船体倾斜与自然下沉，在 _physics_process 消费后清零）
	var w := maxf(weight, 0.0)
	if w <= 0.0001 or is_sinking:
		return
	var lp := to_local(world_pos)
	var ext := get_deck_half_extents(true)
	var nx := clampf(lp.x / maxf(ext.x, 0.25), -1.2, 1.2)
	var nz := clampf(lp.z / maxf(ext.y, 0.25), -1.2, 1.2)
	_frame_load_pos_sum += lp * w
	_frame_load_weight += w
	# 右手系：+pitch(绕+X) 抬船头(-Z)压船尾(+Z) 与 nz 同号；+roll(绕+Z) 抬右舷(+X)压左舷(-X) 与 -nx 同号
	_frame_load_torque_x += nz * w
	_frame_load_torque_z += -nx * w


func apply_rocking_impulse(world_pos: Vector3, vertical_impulse: float = -0.22, torque_mul: float = 1.0) -> void:
	## 人物起跳/重落地/闪避/飞踢/撞击时注入瞬时下沉速度与偏心角速度脉冲；幅度足够时在船舷水面泛起水波环
	if is_sinking:
		return
	var mass_scale := 0.36 if is_big_ship else 1.0
	var lp := to_local(world_pos)
	var ext := get_deck_half_extents(true)
	var nx := clampf(lp.x / maxf(ext.x, 0.25), -1.25, 1.25)
	var nz := clampf(lp.z / maxf(ext.y, 0.25), -1.25, 1.25)

	_rock_heave_vel = clampf(_rock_heave_vel + vertical_impulse * mass_scale, -1.2, 0.8)
	var down_mag := -vertical_impulse * mass_scale * torque_mul
	var pitch_gain := 0.72 if is_big_ship else 1.35
	var roll_gain := 1.05 if is_big_ship else 2.10
	_rock_pitch_vel = clampf(_rock_pitch_vel + nz * down_mag * pitch_gain, -2.4, 2.4)
	_rock_roll_vel = clampf(_rock_roll_vel - nx * down_mag * roll_gain, -3.0, 3.0)

	var intensity := absf(vertical_impulse) * maxf(torque_mul, 0.5)
	if intensity >= 0.24 and _rock_ripple_cooldown <= 0.0 and is_inside_tree():
		_rock_ripple_cooldown = 0.24
		_spawn_hull_edge_ripple(world_pos, clampf(intensity * 1.4, 0.65, 1.5))


func apply_wave_nudge(dir_world: Vector3, strength: float = 1.0) -> void:
	## 水流推进或邻船撞沉传导水波时给船身注入一记涌浪颠簸脉冲
	if is_sinking:
		return
	var hdir := Vector3(dir_world.x, 0.0, dir_world.z)
	if hdir.length_squared() < 0.0001:
		hdir = Vector3(0.5, 0.0, 0.866)
	else:
		hdir = hdir.normalized()
	var ldir := global_basis.inverse() * hdir
	var s := clampf(strength, 0.1, 3.0) * (0.42 if is_big_ship else 1.0)
	_rock_heave_vel = clampf(_rock_heave_vel - 0.14 * s, -1.0, 0.8)
	_rock_pitch_vel = clampf(_rock_pitch_vel - ldir.z * 0.46 * s, -2.2, 2.2)
	_rock_roll_vel = clampf(_rock_roll_vel - ldir.x * 0.62 * s, -2.8, 2.8)


func _play_boat_sfx(event_id: String, world_pos: Vector3, vol_offset_db: float = 0.0, pitch_mul: float = 1.0) -> void:
	if not is_inside_tree():
		return
	var am := get_node_or_null("/root/AudioManager")
	if am == null:
		return
	if am.has_method("play_sfx_at"):
		if _am_play_sfx_at_argc < 0:
			_am_play_sfx_at_argc = 2
			for m in am.get_method_list():
				if str(m.get("name", "")) == "play_sfx_at":
					var args_arr: Array = m.get("args", [])
					_am_play_sfx_at_argc = args_arr.size()
					break
		if _am_play_sfx_at_argc >= 4:
			am.call("play_sfx_at", event_id, world_pos, vol_offset_db, pitch_mul)
		elif _am_play_sfx_at_argc == 3:
			am.call("play_sfx_at", event_id, world_pos, vol_offset_db)
		else:
			am.call("play_sfx_at", event_id, world_pos)
	elif am.has_method("play_sfx"):
		am.call("play_sfx", event_id, vol_offset_db, pitch_mul)


func _trigger_flag_capture_bounce() -> void:
	if _flag_root == null or not is_instance_valid(_flag_root) or not is_inside_tree():
		return
	if _flag_bounce_tween != null and is_instance_valid(_flag_bounce_tween):
		_flag_bounce_tween.kill()
	_flag_root.scale = _flag_base_scale
	_flag_bounce_tween = _flag_root.create_tween()
	_flag_bounce_tween.tween_property(_flag_root, "scale", _flag_base_scale * 1.32, 0.10).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_flag_bounce_tween.tween_property(_flag_root, "scale", _flag_base_scale, 0.18).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _spawn_hull_edge_ripple(ref_world_pos: Vector3, strength_mul: float = 1.0) -> void:
	var vfx_parent := get_parent()
	if vfx_parent == null or not is_inside_tree():
		return
	var lp := to_local(ref_world_pos)
	var ext := get_deck_half_extents(true)
	var side_x := (ext.x + 0.26) * (1.0 if lp.x >= 0.0 else -1.0)
	var clamped_z := clampf(lp.z, -ext.y * 0.85, ext.y * 0.85)
	var edge_world := to_global(Vector3(side_x, 0.04, clamped_z))
	var radius := (1.55 if is_big_ship else 1.15) * clampf(strength_mul, 0.7, 1.5)
	CombatVFXFactory.spawn_water_ripple(
		vfx_parent,
		edge_world,
		radius,
		0.48,
		Color(0.84, 0.95, 1.0, 0.68),
		false
	)


func _trigger_ram_impact_feedback(other: BoatEntity) -> void:
	## 撞船戏剧反馈：强摇晃脉冲 + 周围 6.5m 静止船水波传导 + 撞击波纹 + 空间撞船音效 + 短促震屏
	var hit_pos := global_position
	if other != null and is_instance_valid(other):
		hit_pos = global_position.lerp(other.global_position, 0.5)
		other.apply_rocking_impulse(hit_pos, -0.68, 1.8)
	apply_rocking_impulse(hit_pos, -0.52, 1.6)

	var vfx_parent := get_parent()
	if vfx_parent != null and is_inside_tree():
		CombatVFXFactory.spawn_water_ripple(
			vfx_parent,
			hit_pos,
			2.85 if is_big_ship else 2.15,
			0.64,
			Color(0.90, 0.98, 1.0, 0.90),
			true
		)

	if is_inside_tree():
		for node in get_tree().get_nodes_in_group("gameplay_boats"):
			if not is_instance_valid(node) or node == self or node == other:
				continue
			var b := node as BoatEntity
			if b == null or b.is_sinking:
				continue
			var diff := b.global_position - hit_pos
			diff.y = 0.0
			var dist := diff.length()
			if dist <= 6.5:
				var falloff := clampf(1.0 - dist / 6.5, 0.22, 1.0)
				b.apply_wave_nudge(diff, falloff * 1.45)

		var ifc := get_tree().get_first_node_in_group("impact_frame_controller")
		if ifc != null and ifc.has_method("trigger_camera_shake"):
			ifc.call("trigger_camera_shake", 0.20, 0.24)

	_play_boat_sfx("boat_ram_crash", hit_pos, 0.0)


func _spawn_oar_water_splash(world_pos: Vector3, scale_mul: float = 1.0) -> void:
	var vfx_parent := get_parent()
	if vfx_parent == null or not is_inside_tree():
		return
	var p := Vector3(world_pos.x, 0.04, world_pos.z)
	CombatVFXFactory.spawn_water_ripple(
		vfx_parent,
		p,
		0.95 * scale_mul,
		0.44,
		Color(0.84, 0.95, 1.0, 0.68),
		false
	)
	CombatVFXFactory._spawn_burst_particles(
		vfx_parent,
		p + Vector3(0.0, 0.04, 0.0),
		maxi(int(round(5.0 * scale_mul)), 3),
		0.32,
		0.085 * clampf(scale_mul, 0.75, 1.2),
		Color(0.90, 0.97, 1.0, 0.86),
		Vector3.UP,
		52.0,
		0.9 * scale_mul,
		1.9 * scale_mul,
		Vector3(0.0, -6.8, 0.0),
		0.20,
		0.14 * scale_mul
	)
	if _oar_sfx_cooldown <= 0.0:
		_oar_sfx_cooldown = 0.38 if is_big_ship else 0.50
		_play_boat_sfx("oar_splash", p, -3.5 if is_big_ship else -6.0)


func _spawn_rot_sweep_splash(world_pos: Vector3, sweep_dir_world: Vector3) -> void:
	var vfx_parent := get_parent()
	if vfx_parent == null or not is_inside_tree():
		return
	var p := Vector3(world_pos.x, 0.05, world_pos.z)
	var emit_dir := (Vector3(sweep_dir_world.x, 0.55, sweep_dir_world.z)).normalized()
	CombatVFXFactory._spawn_burst_particles(
		vfx_parent,
		p,
		8 if is_big_ship else 5,
		0.36,
		0.11 if is_big_ship else 0.085,
		Color(0.88, 0.96, 1.0, 0.84),
		emit_dir,
		46.0,
		1.1,
		2.3,
		Vector3(0.0, -6.2, 0.0),
		0.20,
		0.22 if is_big_ship else 0.14
	)
	CombatVFXFactory.spawn_water_ripple(
		vfx_parent,
		p,
		1.25 if is_big_ship else 0.88,
		0.40,
		Color(0.82, 0.94, 1.0, 0.62),
		false
	)


func _update_hull_rocking_visuals(delta: float) -> void:
	var dt := minf(delta, 0.05)

	# 1. 基础水波双频轻摇（小船柔和 ~0.9°，大船沉稳 ~0.4°）
	var target_heave: float
	var target_pitch: float
	var target_roll: float
	if is_big_ship:
		target_heave = sin(_bob_phase * 0.72) * 0.009 + cos(_bob_phase * 1.31) * 0.004
		target_roll = deg_to_rad(0.40) * sin(_bob_phase * 0.62 + 0.5)
		target_pitch = deg_to_rad(0.26) * cos(_bob_phase * 0.54 + 1.4)
	else:
		target_heave = sin(_bob_phase) * 0.014 + sin(_bob_phase * 1.73 + 1.1) * 0.006
		target_roll = deg_to_rad(0.90) * sin(_bob_phase * 0.85 + 0.4) + deg_to_rad(0.26) * cos(_bob_phase * 1.62)
		target_pitch = deg_to_rad(0.55) * cos(_bob_phase * 0.72 + 1.7)

	# 2. 消费本帧甲板踩踏偏心载荷（小船上限 ±4.8° / 下沉 0.01-0.04m；大船上限 ±1.8°）
	if _frame_load_weight > 0.0001:
		var max_roll := deg_to_rad(1.8) if is_big_ship else deg_to_rad(4.8)
		var max_pitch := deg_to_rad(1.3) if is_big_ship else deg_to_rad(3.6)
		var load_heave := -clampf(_frame_load_weight * (0.0045 if is_big_ship else 0.014), 0.0, 0.020 if is_big_ship else 0.042)
		var roll_per_unit := deg_to_rad(0.75) if is_big_ship else deg_to_rad(3.2)
		var pitch_per_unit := deg_to_rad(0.55) if is_big_ship else deg_to_rad(2.4)
		target_heave += load_heave
		target_roll += clampf(_frame_load_torque_z * roll_per_unit, -max_roll, max_roll)
		target_pitch += clampf(_frame_load_torque_x * pitch_per_unit, -max_pitch, max_pitch)
	_frame_load_pos_sum = Vector3.ZERO
	_frame_load_weight = 0.0
	_frame_load_torque_x = 0.0
	_frame_load_torque_z = 0.0

	# 3. 航行加速抬头 / 减速点头 + 旋转离心外倾
	if _motion_state == MotionState.SAILING:
		var sail_local := global_basis.inverse() * _sail_dir
		var fwd_speed := -sail_local.z * _sail_speed
		var fwd_accel := clampf((fwd_speed - _prev_forward_speed_for_rock) / maxf(dt, 0.001), -8.0, 8.0)
		_prev_forward_speed_for_rock = fwd_speed
		var pitch_cap := deg_to_rad(1.2) if is_big_ship else deg_to_rad(2.6)
		target_pitch += clampf(
			fwd_accel * (0.0038 if is_big_ship else 0.0085) + fwd_speed * (0.0020 if is_big_ship else 0.0045),
			-pitch_cap,
			pitch_cap
		)
		if absf(sail_local.x) > 0.35:
			var lat_ratio := clampf(_sail_speed / maxf(_sail_max_speed, 0.5), 0.0, 1.0)
			target_roll += -sail_local.x * lat_ratio * (deg_to_rad(0.6) if is_big_ship else deg_to_rad(1.4))
		_prev_rot_angle_for_rock = 0.0
	elif _motion_state == MotionState.ROTATING:
		var rt := clampf(_rot_elapsed / maxf(_rot_duration, 0.01), 0.0, 1.0)
		var reased := rt * rt * rt * (rt * (rt * 6.0 - 15.0) + 10.0)
		var cur_angle := _rot_total_angle * reased
		var ang_vel := clampf((cur_angle - _prev_rot_angle_for_rock) / maxf(dt, 0.001), -5.0, 5.0)
		_prev_rot_angle_for_rock = cur_angle
		var bank_cap := deg_to_rad(1.1) if is_big_ship else deg_to_rad(2.4)
		target_roll += clampf(-ang_vel * (0.009 if is_big_ship else 0.018), -bank_cap, bank_cap)
		_prev_forward_speed_for_rock = 0.0
	else:
		_prev_forward_speed_for_rock = move_toward(_prev_forward_speed_for_rock, 0.0, dt * 8.0)
		_prev_rot_angle_for_rock = 0.0

	# 4. 二阶弹簧阻尼积分（仅作用于视觉子节点！）
	var k_heave := 16.0 if is_big_ship else 34.0
	var c_heave := 5.2 if is_big_ship else 6.2
	var k_pitch := 13.0 if is_big_ship else 26.0
	var c_pitch := 4.6 if is_big_ship else 5.4
	var k_roll := 11.5 if is_big_ship else 22.0
	var c_roll := 4.2 if is_big_ship else 4.6

	_rock_heave_vel += ((target_heave - _rock_heave) * k_heave - _rock_heave_vel * c_heave) * dt
	_rock_heave = clampf(_rock_heave + _rock_heave_vel * dt, -0.08 if is_big_ship else -0.14, 0.05 if is_big_ship else 0.09)

	_rock_pitch_vel += ((target_pitch - _rock_pitch) * k_pitch - _rock_pitch_vel * c_pitch) * dt
	var pitch_lim := deg_to_rad(3.8) if is_big_ship else deg_to_rad(8.5)
	_rock_pitch = clampf(_rock_pitch + _rock_pitch_vel * dt, -pitch_lim, pitch_lim)

	_rock_roll_vel += ((target_roll - _rock_roll) * k_roll - _rock_roll_vel * c_roll) * dt
	var roll_lim := deg_to_rad(4.8) if is_big_ship else deg_to_rad(10.5)
	_rock_roll = clampf(_rock_roll + _rock_roll_vel * dt, -roll_lim, roll_lim)

	# 5. 严格锁死 _ferry_body（AnimatableBody3D 与所有 CollisionShape3D）在零位，仅驱动纯视觉子节点！
	if _ferry_body != null and is_instance_valid(_ferry_body):
		_ferry_body.position = Vector3.ZERO
		_ferry_body.rotation = Vector3.ZERO

	var rock_basis := Basis.from_euler(Vector3(_rock_pitch, 0.0, _rock_roll))
	var rock_xform := Transform3D(rock_basis, Vector3(0.0, _rock_heave, 0.0))

	for i in range(mini(_hull_visual_nodes.size(), _hull_visual_base_xforms.size())):
		var vn := _hull_visual_nodes[i]
		if vn != null and is_instance_valid(vn):
			vn.transform = rock_xform * _hull_visual_base_xforms[i]

	if _bow_marker_mesh != null and is_instance_valid(_bow_marker_mesh):
		_bow_marker_mesh.transform = rock_xform * _bow_marker_base_xform

	if _crew_avatar_root != null and is_instance_valid(_crew_avatar_root):
		_crew_avatar_root.position = rock_xform * _crew_avatar_base_pos

	if _flag_root != null and is_instance_valid(_flag_root):
		var wind_boost := 1.55 if _motion_state != MotionState.IDLE else 1.0
		var wind_sway := Basis.from_euler(Vector3(
			0.0,
			sin(_bob_phase * 1.45 * wind_boost) * 0.065,
			sin(_bob_phase * 2.15 * wind_boost) * 0.032
		))
		_flag_root.position = rock_xform * _flag_base_pos
		_flag_root.rotation = (rock_basis * wind_sway).get_euler()


func _update_water_wake_and_splashes(delta: float, is_moving: bool) -> void:
	var ext := get_deck_half_extents(true)
	var spd_ratio := clampf(_sail_speed / maxf(_sail_max_speed, 0.5), 0.0, 1.0) if _motion_state == MotionState.SAILING else 0.0

	# 1. 更新旗帜迎风着色器参数（随航速增强飘动）
	if _flag_banner_mat != null:
		var wind_t := spd_ratio if _motion_state == MotionState.SAILING else (0.55 if _motion_state == MotionState.ROTATING else 0.0)
		_flag_banner_mat.set_shader_parameter("wind_speed", lerpf(3.4, 8.8, wind_t))
		_flag_banner_mat.set_shader_parameter("wind_amp", lerpf(0.038, 0.095, wind_t))

	# 2. 确定真实行进局部方向（前进、倒行、横推水流均精准对齐！）
	if _motion_state == MotionState.SAILING and _sail_dir.length_squared() > 0.0001:
		var m_local := global_basis.inverse() * _sail_dir
		m_local.y = 0.0
		if m_local.length_squared() > 0.0001:
			_last_wake_local_dir = m_local.normalized()

	var move_dir := _last_wake_local_dir
	var lead_len := Vector2(move_dir.x * ext.x, move_dir.z * ext.y).length()
	var wake_yaw := atan2(-move_dir.x, -move_dir.z)

	# 3. 贴水 V 字破浪尾迹面片（平滑淡入淡出 + 随真实航速滚浪）
	var target_wake := clampf(spd_ratio * 1.08, 0.0, 1.0) if _motion_state == MotionState.SAILING else (0.24 if _motion_state == MotionState.ROTATING else 0.0)
	var wake_lerp_rate := 5.5 if target_wake > _wake_intensity else 2.2
	_wake_intensity = move_toward(_wake_intensity, target_wake, delta * wake_lerp_rate)
	var eff_scroll_spd := _sail_speed if _motion_state == MotionState.SAILING else (0.85 if _wake_intensity > 0.02 else 0.0)
	_wake_scroll_phase += eff_scroll_spd * delta * (0.34 if is_big_ship else 0.52)

	if _wake_ribbon_mesh != null and is_instance_valid(_wake_ribbon_mesh) and _wake_ribbon_mat != null:
		_wake_ribbon_mesh.visible = (_wake_intensity > 0.008)
		if _wake_ribbon_mesh.visible:
			var center_back := _wake_ribbon_plane_len * 0.5 - lead_len - 0.18
			_wake_ribbon_mesh.position = Vector3(-move_dir.x * center_back, 0.045, -move_dir.z * center_back)
			_wake_ribbon_mesh.rotation = Vector3(0.0, wake_yaw, 0.0)
			_wake_ribbon_mat.set_shader_parameter("wake_intensity", _wake_intensity)
			_wake_ribbon_mat.set_shader_parameter("scroll_phase", _wake_scroll_phase)

	# 4. 动态方向船头破浪水珠 + 船尾碎浪粒子（静止且残余衰减完时自动隐藏零绘制开销）
	var emit_sailing := (_motion_state == MotionState.SAILING and _sail_speed > 0.25)
	if _wake_particles != null and is_instance_valid(_wake_particles):
		var want_stern := emit_sailing or (_motion_state == MotionState.ROTATING)
		if want_stern:
			_wake_particles.visible = true
			_wake_particles.position = Vector3(-move_dir.x * lead_len * 0.95, 0.05, -move_dir.z * lead_len * 0.95)
			_wake_particles.rotation = Vector3(0.0, wake_yaw, 0.0)
		if _wake_particles.emitting != want_stern:
			_wake_particles.emitting = want_stern
		if not want_stern and _wake_intensity <= 0.008 and _wake_particles.visible:
			_wake_particles.visible = false

	if _bow_spray_particles != null and is_instance_valid(_bow_spray_particles):
		var want_bow := emit_sailing and (_sail_speed > 0.45)
		if want_bow:
			_bow_spray_particles.visible = true
			_bow_spray_particles.position = Vector3(move_dir.x * lead_len * 0.96, 0.06, move_dir.z * lead_len * 0.96)
			_bow_spray_particles.rotation = Vector3(0.0, wake_yaw, 0.0)
		if _bow_spray_particles.emitting != want_bow:
			_bow_spray_particles.emitting = want_bow
		if not want_bow and _wake_intensity <= 0.008 and _bow_spray_particles.visible:
			_bow_spray_particles.visible = false

	# 5. 旋转时外弧侧扫水花
	if _motion_state == MotionState.ROTATING:
		var rt := clampf(_rot_elapsed / maxf(_rot_duration, 0.01), 0.0, 1.0)
		if rt >= 0.12 and rt <= 0.88:
			_rot_splash_timer += delta
			var rot_step := 0.14 if is_big_ship else 0.11
			if _rot_splash_timer >= rot_step:
				_rot_splash_timer -= rot_step
				var bow_w := to_global(Vector3(0.0, 0.05, -ext.y * 0.92))
				var stern_w := to_global(Vector3(0.0, 0.05, ext.y * 0.92))
				var bow_r := bow_w.distance_squared_to(_rot_pivot_world)
				var stern_r := stern_w.distance_squared_to(_rot_pivot_world)
				var sweep_pt := bow_w if bow_r >= stern_r else stern_w
				var r_vec := sweep_pt - _rot_pivot_world
				r_vec.y = 0.0
				var rot_sign := 1.0 if _rot_total_angle >= 0.0 else -1.0
				var tan_dir := Vector3(r_vec.z * rot_sign, 0.0, -r_vec.x * rot_sign)
				_spawn_rot_sweep_splash(sweep_pt, tan_dir)
				if is_big_ship:
					var opp_pt := stern_w if bow_r >= stern_r else bow_w
					_spawn_rot_sweep_splash(opp_pt, -tan_dir)
	else:
		_rot_splash_timer = 0.0

	# 6. 大船 4 支完好船桨相位入水点 & 小船航行摇橹周期水花 + 节流划桨音效
	if is_big_ship and not _oar_nodes.is_empty():
		var oar_active := is_moving and get_effective_oars() > 0
		var prev_phase := _oar_stroke_phase
		_oar_stroke_phase += delta * (5.9 if oar_active else 1.5)
		var oar_amp := 0.34 if oar_active else 0.05
		for i in range(mini(_oar_nodes.size(), oar_hps.size())):
			var onode := _oar_nodes[i]
			if onode == null or not is_instance_valid(onode):
				continue
			if oar_hps[i] <= 0:
				continue
			var base_r: Vector3 = _oar_base_rots[i] if i < _oar_base_rots.size() else Vector3.ZERO
			var side_sign := -1.0 if i < 2 else 1.0
			var ph_off := float(i % 2) * 0.65 + (0.32 if i >= 2 else 0.0)
			var prev_p := prev_phase + ph_off
			var cur_p := _oar_stroke_phase + ph_off
			onode.rotation = Vector3(base_r.x, base_r.y + sin(cur_p) * oar_amp * side_sign, base_r.z + cos(cur_p) * oar_amp * 0.35)
			if oar_active and floorf(prev_p / TAU) < floorf(cur_p / TAU):
				var blade_tip := get_oar_world_pos(i) + global_basis.x * (side_sign * 1.25)
				_spawn_oar_water_splash(blade_tip, 1.0)
	elif not is_big_ship:
		if is_moving and (_motion_state == MotionState.ROTATING or _sail_speed > 0.35):
			_small_oar_splash_timer += delta
			if _small_oar_splash_timer >= 0.58:
				_small_oar_splash_timer -= 0.58
				var scull_pt := to_global(Vector3(sin(_bob_phase * 2.1) * 0.28, 0.04, ext.y + 0.08))
				_spawn_oar_water_splash(scull_pt, 0.72)
		else:
			_small_oar_splash_timer = 0.22


# ─── 每物理帧更新：运动插值、精确 ΔT 与实时释格 ───

func _physics_process(delta: float) -> void:
	_bob_phase += delta * 1.65
	_blink_time += delta

	if enemy_takeover_cooldown > 0.0:
		enemy_takeover_cooldown = maxf(enemy_takeover_cooldown - delta, 0.0)
	if _rock_ripple_cooldown > 0.0:
		_rock_ripple_cooldown = maxf(_rock_ripple_cooldown - delta, 0.0)
	if _oar_sfx_cooldown > 0.0:
		_oar_sfx_cooldown = maxf(_oar_sfx_cooldown - delta, 0.0)

	# 中立小船自动接管仲裁（0.15s 节流，消除每帧每船全图 get_nodes_in_group 遍历开销，手感无损）
	if not is_big_ship and not is_sinking:
		_auto_takeover_poll_timer -= delta
		if _auto_takeover_poll_timer <= 0.0:
			_auto_takeover_poll_timer = 0.15
			if owner_state == OwnerState.NEUTRAL or owner_state == OwnerState.TANGHE_TEMP:
				try_auto_takeover_by_deck_crew()
			if owner_state == OwnerState.NEUTRAL and not has_active_enemy_driver() and enemy_takeover_cooldown <= 0.0:
				try_auto_takeover_by_enemy_boatman()

	# 0. 沉没动画处理（沉没完成时才释放网格锁）
	if is_sinking:
		_frame_load_pos_sum = Vector3.ZERO
		_frame_load_weight = 0.0
		_frame_load_torque_x = 0.0
		_frame_load_torque_z = 0.0
		sink_elapsed += delta
		var prog := clampf(sink_elapsed / maxf(sink_duration, 0.1), 0.0, 1.0)
		if prog >= 0.72:
			is_sinking_past_walkable = true
		var sink_drop := -prog * (1.65 if is_big_ship else 1.15)
		if _ferry_body != null and is_instance_valid(_ferry_body):
			if not is_big_ship and _broken_bow_half != null and _broken_stern_half != null:
				var tilt := deg_to_rad(13.5) * prog
				var drop_y := -prog * 1.15
				_broken_bow_half.position = Vector3(0.0, drop_y, -prog * 0.22)
				_broken_bow_half.rotation = Vector3(-tilt, 0.0, 0.0)
				_broken_stern_half.position = Vector3(0.0, drop_y, prog * 0.22)
				_broken_stern_half.rotation = Vector3(tilt, 0.0, 0.0)
			else:
				_ferry_body.position = Vector3(0.0, sink_drop, 0.0)
				_ferry_body.rotation = Vector3(deg_to_rad(7.0) * prog, 0.0, deg_to_rad(11.0) * prog)
		if _flag_root != null and is_instance_valid(_flag_root):
			_flag_root.position = _flag_base_pos + Vector3(0.0, sink_drop, 0.0)
		if _bow_marker_mesh != null and is_instance_valid(_bow_marker_mesh):
			_bow_marker_mesh.position = _bow_marker_base_xform.origin + Vector3(0.0, sink_drop, 0.0)
		if _crew_avatar_root != null and is_instance_valid(_crew_avatar_root):
			_crew_avatar_root.position = _crew_avatar_base_pos + Vector3(0.0, sink_drop, 0.0)

		# 沉船过程每 0.42s 持续在船体周围生成扩散水波环、冒泡水花与浮木碎屑
		_sink_fx_timer += delta
		if _sink_fx_timer >= 0.42 and prog < 0.94:
			_sink_fx_timer -= 0.42
			var vfx_parent := get_parent()
			if vfx_parent != null and is_inside_tree():
				var ext := get_deck_half_extents(true)
				var rx := randf_range(-ext.x * 0.85, ext.x * 0.85)
				var rz := randf_range(-ext.y * 0.88, ext.y * 0.88)
				var wp := to_global(Vector3(rx, 0.04, rz))
				CombatVFXFactory.spawn_water_ripple(
					vfx_parent,
					wp,
					2.2 if is_big_ship else 1.45,
					0.62,
					Color(0.82, 0.94, 1.0, 0.80),
					true
				)
				CombatVFXFactory.spawn_wood_debris_water(vfx_parent, wp, 1.25 if is_big_ship else 0.90)

		last_frame_delta_transform = Transform3D.IDENTITY
		_moved_this_frame = false
		_prev_global_transform = global_transform
		if prog >= 1.0:
			boat_sunk_finished.emit(self)
			if grid_manager != null:
				grid_manager.unregister_boat(self)
			queue_free()
		return

	# 清理已失效/已死亡的敌方驾驶员引用（大船若还有舱内划桨手则保持 ENEMY 等待补位，由 BattleMatchManager 派划桨手出舱补位）
	if enemy_driver != null and not has_active_enemy_driver():
		if owner_state == OwnerState.ENEMY:
			if is_big_ship and cabin_rowers > 0 and not enemy_cabin_deployed:
				enemy_helmsman_replacing = true
				_refresh_status_visuals()
			else:
				enemy_takeover_cooldown = balance.enemy_temp_takeover_delay if balance else 1.4
				set_owner_state(OwnerState.NEUTRAL)
		else:
			_refresh_status_visuals()

	# 1. 俘虏状态与处决倒计时推进（仅当被捆绑且船上除敌船手外还有额外武士时，才推进倒计时并处决！）
	if owner_state == OwnerState.CAPTIVE_COUNTDOWN:
		if captive_state == CaptiveState.BOUND:
			var has_executer := has_extra_samurai_for_execution()
			var enemies_left := count_alive_enemies_on_deck()
			if has_executer:
				captive_timer = maxf(captive_timer - delta, 0.0)
				captive_countdown_updated.emit(self, captive_timer, captive_duration)
				if _captive_label:
					_captive_label.visible = true
					_captive_label.text = "【被捆俘虏·普攻解救】\n武士处决倒计时 %.1fs" % captive_timer
					_captive_label.modulate = Color(1.0, 0.25, 0.18) if int(_blink_time * 8.0) % 2 == 0 else Color(1.0, 0.88, 0.25)
				if _status_ring_mesh and _status_ring_mat:
					_status_ring_mesh.visible = true
					var pulse_c := Color(1.0, 0.34, 0.16, 0.98) if int(_blink_time * 7.0) % 2 == 0 else Color(1.0, 0.62, 0.18, 0.98)
					_apply_status_frame_style(pulse_c, Color(1.0, 0.86, 0.24, 0.94), 6.2, 2.8, 1.0)
				if captive_timer <= 0.0:
					captive_state = CaptiveState.NONE
					stationed_crew = null
					set_owner_state(OwnerState.ENEMY if has_active_enemy_driver() else OwnerState.NEUTRAL)
					captive_executed.emit(self)
			else:
				if _captive_label:
					_captive_label.visible = true
					_captive_label.text = "【我方水手被捆·普攻解救】" if enemies_left > 0 else "【水手仍被捆·普攻一次解救】"
					_captive_label.modulate = Color(1.0, 0.86, 0.30)
				if _status_ring_mesh and _status_ring_mat:
					_status_ring_mesh.visible = true
					_apply_status_frame_style(Color(1.0, 0.34, 0.16, 0.98), Color(1.0, 0.80, 0.22, 0.92), 3.4, 1.6, 0.92)
		elif captive_state == CaptiveState.RESCUED_WAITING_CLEAR:
			if _captive_label:
				_captive_label.visible = true
				_captive_label.text = "✓ 已解救水手（清敌后复权）"
				_captive_label.modulate = Color(0.38, 1.0, 0.62)
			if count_alive_enemies_on_deck() <= 0:
				captive_state = CaptiveState.NONE
				set_owner_state(OwnerState.ALLY)
				captive_rescued.emit(self)

	var prev_xform := _prev_global_transform

	# 2. 执行三段物理划船（柔和起步加速 -> 稳速持续巡航 -> 水阻柔和滑停）或五次缓动绕枢轴旋转
	if _motion_state == MotionState.SAILING:
		if _sail_total_dist <= 0.002:
			_finish_motion_commit()
		else:
			var remaining := maxf(_sail_total_dist - _sail_traveled, 0.0)
			var brake_dist := (_sail_speed * _sail_speed) / (2.0 * maxf(_sail_decel, 0.2))
			if remaining <= brake_dist + 0.025:
				# 收尾水阻柔和减速段（保留极低靠岸滑行速度，平滑泊稳绝不卡尾）
				var min_dock_spd := 0.26
				_sail_speed = maxf(_sail_speed - _sail_decel * delta, min_dock_spd)
			else:
				# 起步柔和加速 -> 稳速持续巡航段
				_sail_speed = move_toward(_sail_speed, _sail_max_speed, _sail_accel * delta)

			_sail_traveled = minf(_sail_traveled + _sail_speed * delta, _sail_total_dist)
			global_position = _sail_start_pos + _sail_dir * _sail_traveled
			var progress := clampf(_sail_traveled / _sail_total_dist, 0.0, 1.0)
			_update_sailing_progressive_unlock(progress)
			if _sail_traveled >= _sail_total_dist - 0.002:
				_finish_motion_commit()
	elif _motion_state == MotionState.ROTATING:
		_rot_elapsed += delta
		var rt := clampf(_rot_elapsed / _rot_duration, 0.0, 1.0)
		# 五次 S 曲线（Quintic Smootherstep）：起转零加速度柔和摆尾，收尾丝滑回正
		var reased := rt * rt * rt * (rt * (rt * 6.0 - 15.0) + 10.0)
		var cur_angle := _rot_total_angle * reased
		global_position = _rot_pivot_world + _rot_start_offset.rotated(Vector3.UP, cur_angle)
		rotation.y = _rot_start_yaw + cur_angle
		if rt >= 1.0:
			_finish_motion_commit()

	# 二阶弹簧阻尼船体视觉晃动（严格仅作用于视觉子节点，零改动碰撞体）
	_update_hull_rocking_visuals(delta)

	# HD-2D 像素风全套水花与尾迹（动态 V 字尾迹、破浪水珠、旋转侧扫、桨叶入水与迎风旗帜）
	var is_moving := (_motion_state != MotionState.IDLE)
	_update_water_wake_and_splashes(delta, is_moving)

	_update_crew_sprite_animation(delta, is_moving)

	# 3. 计算本帧精确刚体增量变换 ΔT = T_now * T_prev^-1，由角色在各自 _physics_process (priority=0) 中主动消费
	#    （彻底消除 BoatEntity 与 CharacterBody3D 互相改写 global_position 的竞态与相位滞后！）
	last_frame_delta_transform = global_transform * prev_xform.affine_inverse()
	var pos_moved := global_position.distance_squared_to(prev_xform.origin) > 0.00000001
	var rot_moved := absf(wrapf(rotation.y - prev_xform.basis.get_euler().y, -PI, PI)) > 0.000001
	_moved_this_frame = pos_moved or rot_moved

	_prev_global_transform = global_transform


func has_motion_this_frame() -> bool:
	return _moved_this_frame


func get_hull_polygon_xz() -> Array[Vector2]:
	return BIG_SHIP_HULL_POLY if is_big_ship else SMALL_BOAT_HULL_POLY


static func _build_hull_edges(poly: Array[Vector2]) -> Array[Vector4]:
	var edges: Array[Vector4] = []
	var n := poly.size()
	for i in range(n):
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[(i + 1) % n]
		var e := b - a
		var elen := e.length()
		if elen < 0.00001:
			continue
		edges.append(Vector4(a.x, a.y, e.y / elen, -e.x / elen))
	return edges


func _get_hull_edges() -> Array[Vector4]:
	if is_big_ship:
		if _big_hull_edges.is_empty():
			_big_hull_edges = _build_hull_edges(BIG_SHIP_HULL_POLY)
		return _big_hull_edges
	if _small_hull_edges.is_empty():
		_small_hull_edges = _build_hull_edges(SMALL_BOAT_HULL_POLY)
	return _small_hull_edges


func has_active_bridges() -> bool:
	return not _active_bridge_rects.is_empty()


func fast_walkable_depth_world(world_pos: Vector3, margin: float = 0.04, include_bridges: bool = true) -> float:
	## 零分配、无 sqrt 高速船壳+桥接带内部深度查询：
	## 返回 <= margin 表示在可走区内（值越负越靠内）；返回 999.0 表示在船外。
	var dx := world_pos.x - global_position.x
	var dz := world_pos.z - global_position.z
	var max_r2 := 30.0 if is_big_ship else 9.5
	if dx * dx + dz * dz > max_r2:
		return 999.0
	var lp := to_local(world_pos)
	var lx := lp.x
	var lz := lp.z
	var lim_x := (1.96 if is_big_ship else 1.36) + margin
	var lim_z := (4.65 if is_big_ship else 2.62) + margin
	if absf(lx) > lim_x or absf(lz) > lim_z:
		return 999.0

	var best := 999.0
	var hull_max := -999.0
	var hull_ok := true
	for e in _get_hull_edges():
		var d := (lx - e.x) * e.z + (lz - e.y) * e.w
		if d > margin:
			hull_ok = false
			break
		if d > hull_max:
			hull_max = d
	if hull_ok:
		best = hull_max

	if include_bridges and not is_big_ship and not _active_bridge_rects.is_empty():
		for r in _active_bridge_rects:
			var rx0 := r.position.x
			var rz0 := r.position.y
			var rx1 := rx0 + r.size.x
			var rz1 := rz0 + r.size.y
			var bx := maxf(rx0 - lx, lx - rx1)
			var bz := maxf(rz0 - lz, lz - rz1)
			var bd := maxf(bx, bz)
			if bd <= margin and bd < best:
				best = bd
	return best


func is_world_pos_deep_inside_hull(world_pos: Vector3, inset: float) -> bool:
	## 快速判断点是否严格位于船壳安全内缘之内（全边距离 <= -inset），命中后可跳过 8 向外探
	var lp := to_local(world_pos)
	var lx := lp.x
	var lz := lp.z
	var neg_inset := -inset
	for e in _get_hull_edges():
		if (lx - e.x) * e.z + (lz - e.y) * e.w > neg_inset:
			return false
	return true


func get_deck_half_extents(visual_tight: bool = false) -> Vector2:
	## 返回局部坐标系甲板半宽(x)与半长(z)的外接包络：
	## - visual_tight=false：网格全尺寸包络；
	## - visual_tight=true ：贴合木船视觉船舷内缘。
	var cell_sz := grid_manager.cell_size if grid_manager else 2.5
	if is_big_ship:
		if visual_tight:
			return Vector2(1.88, 4.45)
		return Vector2(1.92, 4.60)
	if visual_tight:
		return Vector2(0.98, 2.32)
	return Vector2(cell_sz * 0.5, float(boat_length) * cell_sz * 0.5)


static func _signed_distance_convex_poly_2d(p: Vector2, poly: Array[Vector2]) -> Dictionary:
	## 计算点 p 到凸多边形 poly（局部 XZ 平面）的精确有向距离与外法线：
	## sdf < 0 表示在船壳内部，sdf == 0 在边界上，sdf > 0 在外部；normal 为单位外法线。
	var n := poly.size()
	if n < 3:
		return {"sdf": 999.0, "normal": Vector2(1.0, 0.0)}
	var max_plane := -INF
	var max_normal := Vector2(1.0, 0.0)
	var outside := false
	for i in range(n):
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[(i + 1) % n]
		var e := b - a
		var elen := e.length()
		if elen < 0.00001:
			continue
		var out_n := Vector2(e.y / elen, -e.x / elen)
		var d_plane := (p - a).dot(out_n)
		if d_plane > max_plane:
			max_plane = d_plane
			max_normal = out_n
		if d_plane > 0.0:
			outside = true
	if not outside:
		return {"sdf": max_plane, "normal": max_normal}

	var best_d2 := INF
	var best_vec := max_normal
	for i in range(n):
		var a: Vector2 = poly[i]
		var b: Vector2 = poly[(i + 1) % n]
		var ab := b - a
		var ab2 := ab.length_squared()
		var t := clampf((p - a).dot(ab) / maxf(ab2, 0.000001), 0.0, 1.0)
		var closest := a + ab * t
		var diff := p - closest
		var d2 := diff.length_squared()
		if d2 < best_d2:
			best_d2 = d2
			best_vec = diff
	var dist := sqrt(best_d2)
	var out_dir := (best_vec / dist) if dist > 0.00001 else max_normal
	return {"sdf": dist, "normal": out_dir}


static func _signed_distance_rect_2d(p: Vector2, rect: Rect2) -> Dictionary:
	var c := rect.position + rect.size * 0.5
	var h := rect.size * 0.5
	var d := Vector2(absf(p.x - c.x) - h.x, absf(p.y - c.y) - h.y)
	if d.x <= 0.0 and d.y <= 0.0:
		if d.x > d.y:
			return {"sdf": d.x, "normal": Vector2(1.0 if p.x >= c.x else -1.0, 0.0)}
		return {"sdf": d.y, "normal": Vector2(0.0, 1.0 if p.y >= c.y else -1.0)}
	var q := Vector2(maxf(d.x, 0.0), maxf(d.y, 0.0))
	var dist := q.length()
	var n := Vector2(
		(q.x / dist) * (1.0 if p.x >= c.x else -1.0),
		(q.y / dist) * (1.0 if p.y >= c.y else -1.0)
	) if dist > 0.00001 else Vector2(1.0, 0.0)
	return {"sdf": dist, "normal": n}


func signed_distance_to_walkable_local(local_xz: Vector2, include_bridges: bool = true) -> Dictionary:
	## 联合可走区 SDF：真实船壳轮廓 ∪（小船邻接边动态跨船桥接带）
	var best := _signed_distance_convex_poly_2d(local_xz, get_hull_polygon_xz())
	if include_bridges and not is_big_ship and not _active_bridge_rects.is_empty():
		var best_sdf: float = float(best["sdf"])
		for rect in _active_bridge_rects:
			var r_info := _signed_distance_rect_2d(local_xz, rect)
			var r_sdf: float = float(r_info["sdf"])
			if r_sdf < best_sdf:
				best_sdf = r_sdf
				best = r_info
	return best


func get_walkable_outward_normal_world(world_pos: Vector3, include_bridges: bool = true) -> Vector3:
	var local_p := to_local(world_pos)
	var info := signed_distance_to_walkable_local(Vector2(local_p.x, local_p.z), include_bridges)
	var n2: Vector2 = info["normal"]
	var n_world := global_basis * Vector3(n2.x, 0.0, n2.y)
	n_world.y = 0.0
	if n_world.length_squared() < 0.0001:
		return Vector3(1.0, 0.0, 0.0)
	return n_world.normalized()


func _sync_bridge_physics_colliders() -> void:
	## 在 AnimatableBody3D (_ferry_body) 上按需启停邻接桥接碰撞块，保证跨船平走零漏缝、空水侧零外扩
	if _ferry_body == null or not is_instance_valid(_ferry_body) or not (_ferry_body is CollisionObject3D):
		return
	var needed := _active_bridge_rects.size()
	while _bridge_colliders.size() < needed:
		var col := CollisionShape3D.new()
		col.name = "BridgeCollider_%d" % _bridge_colliders.size()
		col.shape = BoxShape3D.new()
		_ferry_body.add_child(col)
		_bridge_colliders.append(col)
	for i in range(_bridge_colliders.size()):
		var col := _bridge_colliders[i]
		if not is_instance_valid(col):
			continue
		if i < needed:
			var r: Rect2 = _active_bridge_rects[i]
			var box := col.shape as BoxShape3D
			if box == null:
				box = BoxShape3D.new()
				col.shape = box
			box.size = Vector3(r.size.x, 0.72, r.size.y)
			col.position = Vector3(r.position.x + r.size.x * 0.5, 0.12, r.position.y + r.size.y * 0.5)
			col.disabled = false
		else:
			col.disabled = true


func refresh_neighbor_bridges() -> void:
	## 根据当前相邻网格状态动态刷新小船跨船桥接带：
	## - 仅静止、非沉没小船启用；大船改由梯子登船，绝不与小船建立平走桥接；
	## - 空水侧严格贴合船壳多边形，仅紧邻其他小船/岸台/石墩的对接边开放桥接带。
	_active_bridge_rects.clear()
	if is_big_ship or is_sinking or _motion_state != MotionState.IDLE or grid_manager == null or not is_instance_valid(grid_manager):
		_sync_bridge_physics_colliders()
		return

	var my_cells := get_occupied_cells()
	var my_set: Dictionary = {}
	for mc in my_cells:
		my_set[mc] = true

	var cell_sz := grid_manager.cell_size
	var half_w := cell_sz * 0.5
	var half_l := float(boat_length) * cell_sz * 0.5
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

	for c in my_cells:
		var c_local := to_local(grid_manager.grid_to_world(c, global_position.y))
		for d in dirs:
			var nb := c + d
			if my_set.has(nb):
				continue
			var connected := false
			var nb_boat := grid_manager.get_boat_at_cell(nb)
			if nb_boat != null and nb_boat != self:
				if not bool(nb_boat.get("is_big_ship")) and not bool(nb_boat.get("is_sinking")):
					if int(nb_boat.get("_motion_state")) == MotionState.IDLE:
						connected = true
			else:
				if grid_manager.is_cell_walkable_land(nb):
					connected = true
			if not connected:
				continue

			var nb_local := to_local(grid_manager.grid_to_world(nb, global_position.y))
			var dl := Vector2(nb_local.x - c_local.x, nb_local.z - c_local.z)
			if absf(dl.x) > absf(dl.y):
				# 左右舷对接：覆盖该格对应侧舷并向船中心延展 0.05m，两格均邻接时无缝拼成整段侧桥
				var sx := 1.0 if dl.x > 0.0 else -1.0
				var x0 := sx * 0.65
				var x1 := sx * (half_w + 0.06)
				var z_min := -1.75 if c_local.z < 0.0 else -0.05
				var z_max := 0.05 if c_local.z < 0.0 else 1.75
				_active_bridge_rects.append(Rect2(Vector2(minf(x0, x1), z_min), Vector2(absf(x1 - x0), z_max - z_min)))
			else:
				# 船头 / 船尾对接：沿首尾中轴开放平滑跨船通道
				var sz := 1.0 if dl.y > 0.0 else -1.0
				var z0 := sz * (half_l - 0.85)
				var z1 := sz * (half_l + 0.06)
				var bx := 0.74 if sz < 0.0 else 0.78
				_active_bridge_rects.append(Rect2(Vector2(-bx, minf(z0, z1)), Vector2(bx * 2.0, absf(z1 - z0))))

	_sync_bridge_physics_colliders()


func _update_sailing_progressive_unlock(progress: float) -> void:
	## 航行途中实时释放身后已经完全脱离船体的旧格；大船撞击改为逐帧真实船壳接触检测（严防提前隔空沉船）
	if is_big_ship:
		_check_big_ship_active_ram_contacts()
		if is_sinking:
			return
	if grid_manager == null or _sail_path_bows.size() <= 2:
		return
	var max_step := _sail_path_bows.size() - 1
	var cur_idx := clampi(int(floor(progress * float(max_step))), 0, max_step)
	if cur_idx <= _sail_last_released_idx:
		return
	_sail_last_released_idx = cur_idx
	var keep_set: Dictionary = {}
	for i in range(cur_idx, _sail_path_bows.size()):
		for c in compute_cells_from_pose(_sail_path_bows[i], facing, boat_length, boat_width):
			keep_set[c] = true
	var keep_cells: Array[Vector2i] = []
	for k in keep_set.keys():
		keep_cells.append(k as Vector2i)
	grid_manager.update_boat_transit_lock(self, keep_cells)


func is_world_pos_on_deck(world_pos: Vector3, margin: float = 0.06, visual_tight: bool = false) -> bool:
	## 精确局部船壳凸多边形（+ 小船邻接动态桥接带）高速甲板判定
	return fast_walkable_depth_world(world_pos, margin, not visual_tight) <= margin


func _refresh_status_visuals() -> void:
	if _flag_banner_mat:
		var flag_col := Color(0.86, 0.89, 0.92, 1.0)
		var em_boost := 0.34
		match owner_state:
			OwnerState.ALLY:
				flag_col = Color(0.18, 0.78, 1.0, 1.0)
				em_boost = 0.40
			OwnerState.CAPTIVE_COUNTDOWN:
				flag_col = Color(1.0, 0.62, 0.12, 1.0)
				em_boost = 0.42
			OwnerState.NEUTRAL:
				flag_col = Color(0.86, 0.89, 0.92, 1.0)
				em_boost = 0.22
			OwnerState.ENEMY:
				flag_col = Color(1.0, 0.20, 0.18, 1.0)
				em_boost = 0.42
			OwnerState.TANGHE_TEMP:
				flag_col = Color(1.0, 0.88, 0.22, 1.0)
				em_boost = 0.44
		var flag_tex := _get_flag_texture(owner_state)
		_flag_banner_mat.set_shader_parameter("flag_tex", flag_tex)
		# 无论是否加载旗面贴图，均叠加鲜明阵营色与柔和提亮，确保全局俯视下通过小旗颜色一眼分辨操控权
		_flag_banner_mat.set_shader_parameter("tint_color", flag_col)
		_flag_banner_mat.set_shader_parameter("emission_boost", em_boost)

	if _crew_avatar_root:
		var has_real_crew := is_instance_valid(stationed_crew)
		if is_big_ship:
			_crew_avatar_root.visible = (ally_helmsman_present or owner_state == OwnerState.CAPTIVE_COUNTDOWN)
		else:
			_crew_avatar_root.visible = (not has_real_crew) and (owner_state == OwnerState.ALLY or owner_state == OwnerState.CAPTIVE_COUNTDOWN)

	if _captive_label and owner_state != OwnerState.CAPTIVE_COUNTDOWN:
		_captive_label.visible = false

	if _big_status_label:
		if is_sinking:
			_big_status_label.text = "【楼船沉没中】"
			_big_status_label.modulate = Color(1.0, 0.35, 0.25)
		else:
			var state_tag := " · 失控漂流" if owner_state == OwnerState.NEUTRAL else ""
			_big_status_label.text = "楼船 耐久 %d/%d%s" % [durability, max_durability, state_tag]
			if durability <= 2:
				_big_status_label.modulate = Color(1.0, 0.26, 0.20)
			elif owner_state == OwnerState.ALLY:
				_big_status_label.modulate = Color(0.45, 0.96, 0.68)
			elif owner_state == OwnerState.NEUTRAL:
				_big_status_label.modulate = Color(0.95, 0.88, 0.45)
			else:
				_big_status_label.modulate = Color(1.0, 0.72, 0.42)

	if _status_ring_mesh and _status_ring_mat:
		if is_sinking:
			_status_ring_mesh.visible = false
		elif owner_state == OwnerState.CAPTIVE_COUNTDOWN:
			_status_ring_mesh.visible = true
			_apply_status_frame_style(Color(1.0, 0.34, 0.16, 0.98), Color(1.0, 0.82, 0.22, 0.94), 5.6, 2.4, 1.0)
		elif owner_state == OwnerState.TANGHE_TEMP:
			_status_ring_mesh.visible = true
			_apply_status_frame_style(Color(1.0, 0.86, 0.28, 0.98), Color(1.0, 0.96, 0.68, 0.92), 3.0, 1.6, 1.0)
		elif _selected_highlight:
			_status_ring_mesh.visible = true
			_apply_status_frame_style(Color(0.92, 0.76, 0.30, 0.96), Color(0.32, 0.88, 0.84, 0.92), 2.6, 1.4, 1.0)
		else:
			_status_ring_mesh.visible = false


func _apply_status_frame_style(primary: Color, secondary: Color, pulse_spd: float, dash_spd: float, alpha_s: float) -> void:
	if _status_ring_mat == null:
		return
	_status_ring_mat.set_shader_parameter("primary_color", primary)
	_status_ring_mat.set_shader_parameter("secondary_color", secondary)
	_status_ring_mat.set_shader_parameter("pulse_speed", pulse_spd)
	_status_ring_mat.set_shader_parameter("dash_speed", dash_spd)
	_status_ring_mat.set_shader_parameter("alpha_scale", alpha_s)
