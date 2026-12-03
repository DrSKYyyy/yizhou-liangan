@tool
extends CharacterBody3D
## 《一舟两岸》通用 HD-2D 4/8 方向像素角色物理与战斗控制器（Jolt Physics + 战斗特效完整合流版）
## 与 Blender 摄影棚模板导出的精灵图集（行序：S, SE, E, NE, N, NW, W, SW）严格对齐。
## 完整整合：
## 1. Jolt Physics 真实碰撞移动：重力、墙体/水闸阻挡、上下石阶/拱桥/登城石梯、渡船甲板承托、落水溅花与安全复位、
##    实时贴地接触阴影射线、阵亡平躺胶囊体；
## 2. 战斗打击表现与特效：1:1 刀光判定边界、脚底扬尘、疾跑破风残影、三段甜蜜点飞踢、力传导刹停、黑白闪冲击帧与斩杀冲击波。

enum Dir8 { S = 0, SE = 1, E = 2, NE = 3, N = 4, NW = 5, W = 6, SW = 7 }

signal tanghe_damaged(damage: int, reason: String)
signal tanghe_fell_in_water(fall_pos: Vector3)
signal ladder_prompt_changed(visible: bool, text: String)

const DIR8_NAMES := ["S(正南)", "SE(东南)", "E(正东)", "NE(东北)", "N(正北)", "NW(西北)", "W(正西)", "SW(西南)"]
const ACTION_LABELS := {
	"idle": "待机 idle",
	"run": "奔跑 run",
	"sprint": "疾跑 sprint",
	"jump": "跳跃 jump",
	"attack": "挥剑 attack",
	"flying_kick": "踢击 kick",
	"hurt": "受击 hurt",
	"death": "阵亡 death",
}

const STAND_CAPSULE_HEIGHT := 1.44
const STAND_CAPSULE_Y := 0.72
const DEAD_CAPSULE_HEIGHT := 0.62
const DEAD_CAPSULE_Y := 0.31
const CELL_SIZE := 2.50
const HURT_FLASH_DURATION := 0.11

@export_group("精灵图集（64×64 无损像素）")
@export var idle_sheet: Texture2D
@export var idle_frames: int = 4
@export var idle_fps: float = 6.0

@export var run_sheet: Texture2D
@export var run_frames: int = 6
@export var run_fps: float = 10.0

@export var sprint_sheet: Texture2D
@export var sprint_frames: int = 6
@export var sprint_fps: float = 14.0

@export var jump_sheet: Texture2D
@export var jump_frames: int = 4
@export var jump_fps: float = 12.0

@export var attack_sheet: Texture2D
@export var attack_frames: int = 5
@export var attack_fps: float = 12.0

@export var flying_kick_sheet: Texture2D
@export var flying_kick_frames: int = 5
@export var flying_kick_fps: float = 12.0

@export var hurt_sheet: Texture2D
@export var hurt_frames: int = 2
@export var hurt_fps: float = 12.0

@export var death_sheet: Texture2D
@export var death_frames: int = 5
@export var death_fps: float = 12.0

@export_group("图集规格与锚点")
@export_enum("4向:4", "8向:8") var num_dirs: int = 8:
	set(v):
		num_dirs = v
		_sync_sprite_setup()

@export var frame_size_px: int = 64:
	set(v):
		frame_size_px = max(v, 8)
		_sync_sprite_setup()

@export var foot_margin_px: int = 5:
	set(v):
		foot_margin_px = v
		_sync_sprite_setup()

@export var sprite_pixel_size: float = 0.0375:
	set(v):
		sprite_pixel_size = max(v, 0.001)
		_sync_sprite_setup()

@export_group("编辑期预览 / 初始状态")
@export_enum("idle", "run", "sprint", "jump", "attack", "flying_kick", "hurt", "death") var preview_action: String = "idle":
	set(v):
		preview_action = v
		_action = v
		_frame_index = 0
		_apply_action_visual()

@export var preview_dir: Dir8 = Dir8.S:
	set(v):
		preview_dir = v
		_dir_index = int(v)
		_facing_world = _dir8_to_world_vec(_dir_index)
		_apply_frame_coords()

@export var preview_frame_col: int = 0:
	set(v):
		preview_frame_col = max(v, 0)
		_frame_index = preview_frame_col
		_apply_frame_coords()

@export var auto_animate_in_runtime: bool = true
@export var camera_relative_facing: bool = false

@export_group("物理与动作控制")
@export var player_controlled: bool = false
@export var enable_physics_when_npc: bool = false
@export var move_speed: float = 4.6
@export var sprint_speed: float = 7.4
@export var gravity: float = 24.0
@export var jump_arc_height: float = 1.15
@export var coyote_time: float = 0.10
@export var flying_kick_speed: float = 9.6
@export var flying_kick_duration: float = 0.46
@export var ground_kick_duration: float = 0.34
@export var hurt_hold_seconds: float = 0.16
@export var hurt_knockback_speed: float = 3.6
@export var water_surface_y: float = 0.0
@export var auto_recover_from_water: bool = true

@export_group("战斗判定与特效参数")
@export var enable_combat_vfx: bool = true
@export var show_hitbox_debug: bool = false:
	set(v):
		show_hitbox_debug = v
		_refresh_hitbox_debug_visibility()
@export var sword_attack_range: float = 1.50
@export var sword_attack_arc_deg: float = 105.0
@export var sword_close_radius: float = 0.45
@export var sword_damage: int = 1
@export var sword_knockback_cells: float = 0.30

@export var kick_max_reach: float = 1.50
@export var kick_foot_radius: float = 0.34
@export var kick_weak_damage: int = 1
@export var kick_perfect_damage: int = 2
@export var kick_weak_knockback_cells: float = 0.60
@export var kick_perfect_knockback_cells: float = 1.80
@export var kick_recoil_distance: float = 0.24
@export var kill_shockwave_radius: float = 3.60
@export var kill_shockwave_damage: int = 1
@export var kill_shockwave_knockback_cells: float = 1.20

@export_group("闪避位移技能参数")
@export var dodge_distance_cells: float = 1.00
@export_range(0.10, 0.45, 0.01) var dodge_duration: float = 0.22
@export_range(0.10, 0.55, 0.01) var dodge_invincible_duration: float = 0.25
@export_range(0.20, 2.50, 0.05) var dodge_cooldown: float = 0.75

@onready var _sprite: Sprite3D = get_node_or_null("PixelSprite")
@onready var _shadow: MeshInstance3D = get_node_or_null("ContactShadow")
@onready var _collision_shape: CollisionShape3D = get_node_or_null("CollisionShape3D")
@onready var _shadow_ray: RayCast3D = get_node_or_null("GroundShadowRay")

var _unique_shader_mat: ShaderMaterial = null
var _sprite_base_scale: Vector3 = Vector3.ONE
var _sprite_squash: Vector3 = Vector3.ONE
var _hurt_flash_timer: float = 0.0
var _action: String = "idle"
var _dir_index: int = 0
var _facing_world: Vector3 = Vector3(0.0, 0.0, 1.0)
var _frame_index: int = 0
var _anim_timer: float = 0.0

var _attack_locked: bool = false
var _attack_hit_fired: bool = false
var _slash_sweep_sign: float = 1.0
var _hurt_locked: bool = false
var _hurt_hold_timer: float = 0.0
var _dead: bool = false
var _in_air: bool = false
var _sprint_jumping: bool = false
var _jump_had_run_momentum: bool = false
var _is_sprinting: bool = false
var _flying_kicking: bool = false
var _kick_is_aerial: bool = false
var _kick_allow_perfect: bool = false
var _kick_elapsed: float = 0.0
var _kick_hit_connected: bool = false
var _kick_recoil_timer: float = 0.0
var _dodging: bool = false
var _dodge_elapsed: float = 0.0
var _dodge_dir: Vector3 = Vector3(0.0, 0.0, 1.0)
var _dodge_cooldown_timer: float = 0.0
var _invincible_timer: float = 0.0
var _dodge_ghost_timer: float = 0.0
var _coyote_timer: float = 0.0
var _in_water: bool = false
var _water_recover_timer: float = 0.0
var _spawn_pos: Vector3 = Vector3.ZERO
var _last_safe_pos: Vector3 = Vector3.ZERO

## 第 2 类显式平台参考系随动：由对局管理器注入 RiverGridManager，
## 彻底解耦“船体刚体运动 ΔT”与“角色自身输入/碰撞”，无输入时相对船只位置零误差锁定。
var gameplay_grid_manager: Node = null
var _riding_boat: Node3D = null
var _riding_local_pos: Vector3 = Vector3.ZERO

## 大船梯子攀爬状态（按 E 触发、0.6s 全程无敌、不可取消）
var _climbing_ladder: bool = false
var _climb_boat: Node3D = null
var _climb_side: int = -1
var _climb_start: Vector3 = Vector3.ZERO
var _climb_end: Vector3 = Vector3.ZERO
var _climb_elapsed: float = 0.0
var _climb_duration: float = 0.6
var _e_key_was_down: bool = false
var _last_ladder_prompt: String = ""
var _ladder_busy_flash_timer: float = 0.0
## 测试用常驻无敌开关（由 HUD 按钮控制）
var debug_god_mode: bool = false

var _dust_timer: float = 0.0
var _wind_timer: float = 0.0
var _afterimage_timer: float = 0.0
var _step_sfx_timer: float = 0.14

var _debug_mesh_node: MeshInstance3D = null
var _debug_imm: ImmediateMesh = null
var _debug_mat: StandardMaterial3D = null
var _debug_slash_flash: float = 0.0

var scripted_move_dir: Vector2 = Vector2.ZERO
var scripted_sprint: bool = false
## 外部多端输入（手柄左摇杆 / 手机虚拟摇杆），与键盘无缝融合且不干扰自动化脚本
var external_move_dir: Vector2 = Vector2.ZERO
var external_sprint: bool = false


func _ready() -> void:
	if not Engine.is_editor_hint() and not is_in_group("player_tanghe"):
		add_to_group("player_tanghe")
	# 船只 BoatEntity 优先级为 -20，角色默认 0，确保每帧先完成船只平移/旋转再执行角色随动与输入移动；
	# 关闭 Jolt 对 Layer 2 (BoatDeck) 的自动平台速度注入，避免与显式参考系随动双重叠加或旋转离心甩飞。
	process_physics_priority = 0
	platform_floor_layers = 0xFFFFFFFF & (~2)
	platform_on_leave = CharacterBody3D.PLATFORM_ON_LEAVE_DO_NOTHING
	floor_snap_length = 0.22
	_action = preview_action
	_dir_index = int(preview_dir)
	_facing_world = _dir8_to_world_vec(_dir_index)
	_frame_index = preview_frame_col
	_spawn_pos = global_position
	_last_safe_pos = global_position
	if _sprite:
		_sprite_base_scale = _sprite.scale
	_sprite_squash = Vector3.ONE
	_sync_sprite_setup()
	_apply_action_visual()
	_apply_capsule_posture(_action == "death")
	_update_contact_shadow()
	_ensure_hitbox_debug_node()
	_refresh_hitbox_debug_visibility()


func _vfx_parent() -> Node:
	return get_parent() if get_parent() else self


func _play_sfx(event_id: String, vol_db: float = 0.0, pitch_mul: float = 1.0) -> void:
	if Engine.is_editor_hint():
		return
	var am := get_node_or_null("/root/AudioManager")
	if am and am.has_method("play_sfx"):
		am.call("play_sfx", event_id, vol_db, pitch_mul)


func _play_sfx_at(event_id: String, world_pos: Vector3, vol_db: float = 0.0, pitch_mul: float = 1.0) -> void:
	if Engine.is_editor_hint():
		return
	var am := get_node_or_null("/root/AudioManager")
	if am == null:
		return
	if am.has_method("play_sfx_at"):
		am.call("play_sfx_at", event_id, world_pos, vol_db, pitch_mul)
	elif am.has_method("play_sfx"):
		am.call("play_sfx", event_id, vol_db, pitch_mul)


func _apply_sprite_squash(target_squash: Vector3) -> void:
	_sprite_squash = target_squash
	if _sprite:
		_sprite.scale = _sprite_base_scale * _sprite_squash


func _get_support_boat_for_rocking() -> Node3D:
	if is_instance_valid(_riding_boat):
		return _riding_boat
	var slide_cnt := get_slide_collision_count()
	for i in range(slide_cnt):
		var col := get_slide_collision(i)
		if col and col.get_normal().y >= 0.55:
			var b := _find_boat_from_node(col.get_collider() as Node)
			if b != null:
				return b
	if gameplay_grid_manager != null and is_instance_valid(gameplay_grid_manager) and gameplay_grid_manager.has_method("find_boat_supporting_world_pos"):
		return gameplay_grid_manager.call("find_boat_supporting_world_pos", global_position, 0.12, null) as Node3D
	return null


func _apply_boat_rocking_impulse(boat: Node3D, vertical_impulse: float, torque_mul: float) -> void:
	if is_instance_valid(boat) and boat.has_method("apply_rocking_impulse"):
		boat.call("apply_rocking_impulse", global_position, vertical_impulse, torque_mul)


func _notify_riding_boat_deck_load(force_standing: bool = false) -> void:
	if _dead or _in_water:
		return
	if not force_standing and (_in_air or not is_on_floor()):
		return
	if is_instance_valid(_riding_boat) and _riding_boat.has_method("register_deck_step_load"):
		var weight := 1.55 if _is_sprinting else 1.15
		_riding_boat.call("register_deck_step_load", global_position, weight)


func _detect_ground_surface() -> String:
	## 物理层自适应检测脚下材质：Layer 2 (BoatDeck) 识别为渡船木甲板，其余默认青石板岸面
	if _shadow_ray and _shadow_ray.is_inside_tree() and _shadow_ray.is_colliding():
		var col := _shadow_ray.get_collider()
		if col is CollisionObject3D:
			if ((col as CollisionObject3D).collision_layer & 2) != 0:
				return "wood"
	if global_position.y < 0.78 and absf(global_position.x) < 10.1:
		return "wood"
	return "stone"


func _dir8_to_world_vec(idx: int) -> Vector3:
	var ang := float(idx) * (PI * 0.25)
	return Vector3(sin(ang), 0.0, cos(ang)).normalized()


func _sync_sprite_setup() -> void:
	if not _sprite:
		return
	_sprite.centered = false
	_sprite.offset = Vector2(-float(frame_size_px) * 0.5, -float(foot_margin_px))
	_sprite.pixel_size = sprite_pixel_size
	_sprite.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	_sprite.shaded = true
	_sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_OPAQUE_PREPASS
	_sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_sprite.vframes = num_dirs
	_apply_action_visual()


func _apply_capsule_posture(lying_down: bool) -> void:
	if not _collision_shape:
		return
	var cap := _collision_shape.shape as CapsuleShape3D
	if cap == null:
		return
	if not cap.resource_local_to_scene:
		cap = cap.duplicate() as CapsuleShape3D
		cap.resource_local_to_scene = true
		_collision_shape.shape = cap
	if lying_down:
		cap.height = DEAD_CAPSULE_HEIGHT
		_collision_shape.position.y = DEAD_CAPSULE_Y
	else:
		cap.height = STAND_CAPSULE_HEIGHT
		_collision_shape.position.y = STAND_CAPSULE_Y


func _get_action_spec(act: String) -> Dictionary:
	match act:
		"run":
			return {"tex": run_sheet, "cols": run_frames, "fps": run_fps, "loop": true}
		"sprint":
			return {"tex": sprint_sheet if sprint_sheet else run_sheet, "cols": sprint_frames, "fps": sprint_fps, "loop": true}
		"jump":
			return {"tex": jump_sheet, "cols": jump_frames, "fps": jump_fps, "loop": false}
		"attack":
			return {"tex": attack_sheet, "cols": attack_frames, "fps": attack_fps, "loop": false}
		"flying_kick":
			return {"tex": flying_kick_sheet if flying_kick_sheet else attack_sheet, "cols": flying_kick_frames, "fps": flying_kick_fps, "loop": false}
		"hurt":
			return {"tex": hurt_sheet, "cols": hurt_frames, "fps": hurt_fps, "loop": false}
		"death":
			return {"tex": death_sheet, "cols": death_frames, "fps": death_fps, "loop": false}
		_:
			return {"tex": idle_sheet, "cols": idle_frames, "fps": idle_fps, "loop": true}


func _apply_action_visual() -> void:
	if not _sprite:
		return
	var spec := _get_action_spec(_action)
	if spec["tex"]:
		_sprite.texture = spec["tex"]
		_sync_shader_texture(spec["tex"])
	_sprite.hframes = max(int(spec["cols"]), 1)
	_sprite.vframes = num_dirs
	_frame_index = clampi(_frame_index, 0, _sprite.hframes - 1)
	_apply_frame_coords()


func _sync_shader_texture(tex: Texture2D) -> void:
	if not _sprite:
		return
	var mat := _sprite.material_override
	if mat is ShaderMaterial:
		if _unique_shader_mat == null:
			_unique_shader_mat = mat.duplicate() as ShaderMaterial
			_sprite.material_override = _unique_shader_mat
		_unique_shader_mat.set_shader_parameter("sprite_texture", tex)


func _apply_frame_coords() -> void:
	if not _sprite:
		return
	var row := _dir_index
	if num_dirs == 4:
		row = int(round(float(_dir_index) * 0.5)) % 4
	row = clampi(row, 0, _sprite.vframes - 1)
	var col := clampi(_frame_index, 0, max(_sprite.hframes - 1, 0))
	_sprite.frame_coords = Vector2i(col, row)


func _get_camera_xz_basis() -> Dictionary:
	var cam := get_viewport().get_camera_3d() if get_viewport() else null
	if cam:
		var back := cam.global_transform.basis.z
		back.y = 0.0
		if back.length_squared() < 0.0001:
			back = Vector3(0.0, 0.0, 1.0)
		else:
			back = back.normalized()
		var right := cam.global_transform.basis.x
		right.y = 0.0
		if right.length_squared() < 0.0001:
			right = Vector3(1.0, 0.0, 0.0)
		else:
			right = right.normalized()
		return {"right": right, "back": back}
	return {"right": Vector3(1.0, 0.0, 0.0), "back": Vector3(0.0, 0.0, 1.0)}


func _refresh_dir_from_camera() -> void:
	var basis := _get_camera_xz_basis()
	var screen_x: float = _facing_world.dot(basis["right"])
	var screen_z: float = _facing_world.dot(basis["back"])
	if absf(screen_x) < 0.001 and absf(screen_z) < 0.001:
		return
	var angle_rad := atan2(screen_x, screen_z)
	var sector := int(round(angle_rad / (PI * 0.25)))
	var new_dir := (sector % 8 + 8) % 8
	if new_dir != _dir_index:
		_dir_index = new_dir
		_apply_frame_coords()


func set_facing_from_xz(vec_x: float, vec_z: float) -> void:
	if absf(vec_x) < 0.01 and absf(vec_z) < 0.01:
		return
	_facing_world = Vector3(vec_x, 0.0, vec_z).normalized()
	if player_controlled or camera_relative_facing:
		_refresh_dir_from_camera()
	else:
		var angle_rad := atan2(vec_x, vec_z)
		var sector := int(round(angle_rad / (PI * 0.25)))
		_dir_index = (sector % 8 + 8) % 8
		_apply_frame_coords()


func play_action(act: String, force_restart: bool = false) -> void:
	if _action == act and not force_restart:
		return
	_action = act
	_frame_index = 0
	_anim_timer = 0.0
	_apply_action_visual()


func trigger_attack() -> void:
	## 地面普通挥剑攻击（J 键专属，空中不再触发飞踢）
	if _dead or _in_water or _in_air or _attack_locked or _hurt_locked or _flying_kicking or _dodging:
		return
	_attack_locked = true
	_attack_hit_fired = false
	_slash_sweep_sign = 1.0
	play_action("attack", true)


func trigger_dodge() -> void:
	## 闪避技能（全状态最高优先级反制手段 + 无敌帧 + 短 CD）：
	## 1. 只要 CD 就绪（非阵亡/非落水/非闪避中），无视并强制打断受击硬直、飞踢、挥剑与跳跃；
	## 2. 有方向键输入时沿输入方向闪避；无方向输入时默认向角色正后方快速后撤步躲避（保持面朝前方盯敌）。
	if _dead or _in_water or _dodging:
		return
	if _dodge_cooldown_timer > 0.0:
		return

	var sx := 0.0
	var sz := 0.0
	if player_controlled:
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			sx -= 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			sx += 1.0
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			sz -= 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			sz += 1.0
		if absf(sx) < 0.01 and absf(sz) < 0.01 and external_move_dir.length_squared() > 0.01:
			sx = external_move_dir.x
			sz = external_move_dir.y
	var in_v := Vector2(sx, sz)
	if in_v.length() > 0.05:
		in_v = in_v.normalized()
		var basis := _get_camera_xz_basis()
		_dodge_dir = (basis["right"] * in_v.x + basis["back"] * in_v.y).normalized()
		set_facing_from_xz(_dodge_dir.x, _dodge_dir.z)
	else:
		# 原地无方向键输入：默认向角色正后方后撤闪避，并保持面朝原方向（剑客急退步）
		var fwd := Vector3(_facing_world.x, 0.0, _facing_world.z)
		if fwd.length_squared() < 0.001:
			fwd = Vector3(0.0, 0.0, 1.0)
		_dodge_dir = -fwd.normalized()

	# 最高优先级：强制清零并打断一切进行中的受击、飞踢、攻击与跳跃冲刺态
	_attack_locked = false
	_attack_hit_fired = false
	_hurt_locked = false
	_hurt_hold_timer = 0.0
	_flying_kicking = false
	_kick_hit_connected = false
	_kick_recoil_timer = 0.0
	_sprint_jumping = false
	velocity.y = maxf(velocity.y, 0.0)

	_dodging = true
	_dodge_elapsed = 0.0
	_dodge_ghost_timer = 0.0
	_dodge_cooldown_timer = dodge_cooldown
	_hurt_flash_timer = 0.0
	_invincible_timer = maxf(_invincible_timer, dodge_invincible_duration)
	play_action("sprint", true)
	_set_invincible_visual(0.55)
	_apply_sprite_squash(Vector3(1.10, 0.92, 1.0))
	if is_on_floor():
		var dodge_boat := _get_support_boat_for_rocking()
		if dodge_boat != null:
			_apply_boat_rocking_impulse(dodge_boat, -0.16, 0.85)

	if enable_combat_vfx and not Engine.is_editor_hint():
		CombatVFXFactory.spawn_dodge_burst(_vfx_parent(), global_position, _dodge_dir)
		if _sprite:
			CombatVFXFactory.spawn_afterimage(_vfx_parent(), _sprite, Color(0.55, 0.94, 1.0, 0.72), 0.24)
	_play_sfx("dodge_dash")


func _set_invincible_visual(strength: float) -> void:
	if _unique_shader_mat:
		_unique_shader_mat.set_shader_parameter("flash_color", Color(0.56, 0.94, 1.0, 1.0))
		_unique_shader_mat.set_shader_parameter("flash_strength", clampf(strength, 0.0, 1.0))


func _set_hurt_flash_visual(strength: float) -> void:
	if _unique_shader_mat:
		if strength > 0.001:
			_unique_shader_mat.set_shader_parameter("flash_color", Color(1.0, 0.86, 0.82, 1.0))
			_unique_shader_mat.set_shader_parameter("flash_strength", clampf(strength, 0.0, 1.0))
		elif not is_invincible():
			_unique_shader_mat.set_shader_parameter("flash_strength", 0.0)


func trigger_kick() -> void:
	## I 键统一踢击入口（动作本身不抬升角色高度）：
	## - 唯一触发完整「凌空飞踢」的条件：处于空中 (not is_on_floor()) 且 本次离地锁定为疾跑态 (_sprint_jumping == true)；
	## - 其余所有情况（地面站立/行走/疾跑，或非疾跑普通起跳在空中）：一律执行普通踢击（不前冲、不检测完美飞踢，仅普通 1 血 / 0.6 格击退）。
	if _dead or _in_water or _hurt_locked or _flying_kicking or _dodging:
		return
	_attack_locked = false
	_flying_kicking = true
	_kick_elapsed = 0.0
	_kick_hit_connected = false
	_kick_recoil_timer = 0.0

	var is_sprint_aerial := (not is_on_floor()) and _sprint_jumping
	if is_sprint_aerial:
		_kick_is_aerial = true
		_kick_allow_perfect = true
		# 空中疾跑触发飞踢瞬间立刻锁死高度（消除起跳残余上升速度，整个飞踢动作期间不升不降）
		velocity.y = 0.0
		play_action("flying_kick", true)
		if enable_combat_vfx and not Engine.is_editor_hint():
			CombatVFXFactory.spawn_sprint_wind_streak(_vfx_parent(), global_position, _facing_world)
		_play_sfx("flying_kick_launch")
	else:
		# 地面原地踢击 或 普通非疾跑跳跃空中踢击：均不向前冲刺、不抬高、不检测完美飞踢
		_kick_is_aerial = false
		_kick_allow_perfect = false
		if is_on_floor():
			velocity.x = 0.0
			velocity.z = 0.0
			velocity.y = minf(velocity.y, 0.0)
		play_action("flying_kick", true)
		if enable_combat_vfx and not Engine.is_editor_hint() and is_on_floor():
			CombatVFXFactory.spawn_foot_dust(_vfx_parent(), global_position, _facing_world, 0.78, false)
		_play_sfx("kick_whoosh")


func trigger_flying_kick() -> void:
	trigger_kick()


func trigger_jump() -> void:
	if _dead or _in_water or _attack_locked or _hurt_locked or _flying_kicking or _dodging:
		return
	if not is_on_floor() and _coyote_timer <= 0.0:
		return
	var launch_boat := _get_support_boat_for_rocking()
	_coyote_timer = 0.0
	_in_air = true
	_riding_boat = null
	# 离地瞬间严格锁定本次跳跃是否处于疾跑态（仅真正处于地面疾跑中起跳才为 true；空中不可中途切换，直至落地）
	_sprint_jumping = _is_sprinting
	_jump_had_run_momentum = _sprint_jumping
	velocity.y = sqrt(2.0 * gravity * maxf(jump_arc_height, 0.2))
	play_action("jump", true)
	_apply_sprite_squash(Vector3(0.90, 1.13, 1.0))
	if launch_boat != null:
		_apply_boat_rocking_impulse(launch_boat, -0.18, 0.95)
		_play_sfx_at("wood_creak_step", global_position, -4.5, 1.05)
	if enable_combat_vfx and not Engine.is_editor_hint():
		CombatVFXFactory.spawn_foot_dust(_vfx_parent(), global_position, _facing_world, 1.05 if _sprint_jumping else 0.85, true)
	_play_sfx("jump_" + _detect_ground_surface(), 0.8 if _sprint_jumping else 0.0)


func apply_enemy_damage(damage: int, knock_dir: Vector3 = Vector3.ZERO, reason: String = "敌袭") -> bool:
	## 外部敌兵/机关调用的受击入口：严格遵循 L 键闪避无敌帧，无敌期播放闪避反馈且不扣血。
	if _dead or _in_water or damage <= 0:
		return false
	if is_invincible():
		if enable_combat_vfx and not Engine.is_editor_hint():
			CombatVFXFactory.spawn_starburst(_vfx_parent(), global_position + Vector3(0.0, 0.72, 0.0), 1.0, Color(0.85, 0.98, 1.0, 1.0), Color(0.28, 0.86, 1.0, 1.0), 0.16)
			CombatVFXFactory.spawn_floating_text(_vfx_parent(), global_position + Vector3(0.0, 1.55, 0.0), "闪避！", Color(0.58, 0.96, 1.0, 1.0), 0.95)
		_play_sfx("dodge_evade_chime")
		return false
	_attack_locked = false
	_flying_kicking = false
	_kick_hit_connected = false
	_sprint_jumping = false
	_is_sprinting = false
	_dodging = false
	_hurt_locked = true
	_hurt_hold_timer = 0.0
	_hurt_flash_timer = HURT_FLASH_DURATION
	_set_hurt_flash_visual(0.78)
	_apply_sprite_squash(Vector3(1.12, 0.88, 1.0))
	var kdir := Vector3(knock_dir.x, 0.0, knock_dir.z)
	if kdir.length_squared() < 0.001:
		kdir = -_facing_world
	else:
		kdir = kdir.normalized()
	velocity.x = kdir.x * hurt_knockback_speed
	velocity.z = kdir.z * hurt_knockback_speed
	play_action("hurt", true)
	_play_sfx("player_hurt")
	tanghe_damaged.emit(damage, reason)
	return true


func set_safe_respawn_pos(world_pos: Vector3) -> void:
	_last_safe_pos = world_pos


func trigger_hurt() -> void:
	if _dead or _in_water:
		return
	# 无敌帧期间完全躲避攻击！
	if is_invincible():
		if enable_combat_vfx and not Engine.is_editor_hint():
			CombatVFXFactory.spawn_starburst(_vfx_parent(), global_position + Vector3(0.0, 0.72, 0.0), 1.0, Color(0.85, 0.98, 1.0, 1.0), Color(0.28, 0.86, 1.0, 1.0), 0.16)
			CombatVFXFactory.spawn_floating_text(_vfx_parent(), global_position + Vector3(0.0, 1.55, 0.0), "闪避！", Color(0.58, 0.96, 1.0, 1.0), 0.95)
		_play_sfx("dodge_evade_chime")
		return
	_attack_locked = false
	_flying_kicking = false
	_kick_hit_connected = false
	_sprint_jumping = false
	_is_sprinting = false
	_dodging = false
	_hurt_locked = true
	_hurt_hold_timer = 0.0
	_hurt_flash_timer = HURT_FLASH_DURATION
	_set_hurt_flash_visual(0.78)
	_apply_sprite_squash(Vector3(1.12, 0.88, 1.0))
	velocity.x = -_facing_world.x * hurt_knockback_speed
	velocity.z = -_facing_world.z * hurt_knockback_speed
	play_action("hurt", true)
	_play_sfx("player_hurt")


func trigger_death() -> void:
	if _dead:
		return
	_attack_locked = false
	_hurt_locked = false
	_flying_kicking = false
	_kick_hit_connected = false
	_sprint_jumping = false
	_dodging = false
	_invincible_timer = 0.0
	_hurt_flash_timer = 0.0
	_set_invincible_visual(0.0)
	_apply_sprite_squash(Vector3.ONE)
	_in_water = false
	_dead = true
	velocity.x = 0.0
	velocity.z = 0.0
	_apply_capsule_posture(true)
	play_action("death", true)
	_play_sfx("player_death")


func revive(reset_to_spawn: bool = false) -> void:
	_dead = false
	_in_water = false
	_water_recover_timer = 0.0
	_attack_locked = false
	_hurt_locked = false
	_hurt_hold_timer = 0.0
	_in_air = false
	_sprint_jumping = false
	_is_sprinting = false
	_flying_kicking = false
	_kick_hit_connected = false
	_dodging = false
	_dodge_cooldown_timer = 0.0
	_invincible_timer = 0.0
	_hurt_flash_timer = 0.0
	_set_invincible_visual(0.0)
	_apply_sprite_squash(Vector3.ONE)
	velocity = Vector3.ZERO
	_apply_capsule_posture(false)
	if reset_to_spawn:
		global_position = _spawn_pos
		_last_safe_pos = _spawn_pos
		reset_physics_interpolation()
	play_action("idle", true)
	_update_contact_shadow()


func teleport_to(world_pos: Vector3) -> void:
	velocity = Vector3.ZERO
	_in_air = false
	_in_water = false
	_sprint_jumping = false
	_flying_kicking = false
	_kick_hit_connected = false
	_dodging = false
	_invincible_timer = 0.0
	_hurt_flash_timer = 0.0
	_set_invincible_visual(0.0)
	_apply_sprite_squash(Vector3.ONE)
	_riding_boat = null
	global_position = world_pos
	_last_safe_pos = world_pos
	reset_physics_interpolation()
	_refresh_riding_boat_binding(true)
	_update_contact_shadow()
	if not _dead:
		play_action("idle", true)


func get_riding_boat() -> Node3D:
	return _riding_boat if is_instance_valid(_riding_boat) else null


func set_gameplay_grid_manager(grid_mgr: Node) -> void:
	gameplay_grid_manager = grid_mgr
	_refresh_riding_boat_binding(true)


func _find_boat_from_node(node: Node) -> Node3D:
	var cur := node
	while cur != null:
		if cur.is_in_group("gameplay_boats") and cur is Node3D:
			return cur as Node3D
		cur = cur.get_parent()
	return null


func _apply_riding_boat_follow() -> void:
	## 帧首显式平台参考系积分：船体已于 priority=-20 完成本帧平移/绕枢轴旋转，
	## 此处直接将接地角色映射至 boat.to_global(_riding_local_pos)，保证无输入时与船的相对位置 0 误差锁定。
	if _dead or _in_water or _in_air or (_flying_kicking and _kick_is_aerial):
		_riding_boat = null
		return
	if not is_instance_valid(_riding_boat):
		_riding_boat = null
		return
	if _riding_boat.has_method("has_motion_this_frame") and bool(_riding_boat.call("has_motion_this_frame")):
		var carried: Vector3 = _riding_boat.to_global(_riding_local_pos)
		global_position = carried
		if velocity.y <= 0.05:
			velocity.y = minf(velocity.y, -0.08)


func _refresh_riding_boat_binding(force_check: bool = false) -> void:
	## 帧尾刷新脚下绑定的船只与最新局部坐标（支持两船相接时无缝自动切换绑定新船）
	if _dead or _in_water or (_flying_kicking and _kick_is_aerial) or velocity.y > 0.1:
		_riding_boat = null
		return
	if not force_check and not is_on_floor():
		_riding_boat = null
		return

	var detected: Node3D = null
	# 1. 优先从物理碰撞结果向上查找真实踩踏的 BoatEntity（兼容无缝跨船即时切换）
	if not force_check:
		var slide_cnt := get_slide_collision_count()
		for i in range(slide_cnt):
			var col := get_slide_collision(i)
			if col and col.get_normal().y >= 0.55:
				var b := _find_boat_from_node(col.get_collider() as Node)
				if b != null:
					detected = b
					break
	# 2. 兜底使用精确局部 OBB 支撑查询（如刚 teleport_to 或完全静止未触发滑动碰撞）
	if detected == null and gameplay_grid_manager != null and is_instance_valid(gameplay_grid_manager) and gameplay_grid_manager.has_method("find_boat_supporting_world_pos"):
		var pref := _riding_boat if is_instance_valid(_riding_boat) else null
		detected = gameplay_grid_manager.call("find_boat_supporting_world_pos", global_position, 0.06, pref) as Node3D

	if detected != null and is_instance_valid(detected):
		_riding_boat = detected
		_riding_local_pos = detected.to_local(global_position)
	else:
		_riding_boat = null


func _apply_ground_ledge_guard(delta: float) -> void:
	## 第 3 类地面边缘防掉落（Ledge Guard）：
	## - 仅在接地且非空中态时生效，防止持续移动/地面闪避直接走下空水边缘；
	## - 两船相接处自动无缝放行；空中态（跳跃/空中闪避/凌空飞踢）完全解放边界！
	if gameplay_grid_manager == null or not is_instance_valid(gameplay_grid_manager):
		return
	if _in_air or _in_water or _dead or not is_on_floor() or velocity.y > 0.05:
		return
	if not gameplay_grid_manager.has_method("constrain_grounded_horizontal_velocity"):
		return
	var pref := _riding_boat if is_instance_valid(_riding_boat) else null
	var guarded: Vector3 = gameplay_grid_manager.call(
		"constrain_grounded_horizontal_velocity",
		global_position,
		Vector3(velocity.x, 0.0, velocity.z),
		delta,
		0.26,
		pref
	)
	velocity.x = guarded.x
	velocity.z = guarded.z


func set_ground_height(new_y: float) -> void:
	global_position.y = new_y
	velocity.y = 0.0
	_update_contact_shadow()


func is_dead() -> bool:
	return _dead


func is_flying_kicking() -> bool:
	return _flying_kicking


func is_dodging() -> bool:
	return _dodging


func is_invincible() -> bool:
	return _invincible_timer > 0.0 or _climbing_ladder or debug_god_mode


func set_debug_god_mode(enabled: bool) -> void:
	debug_god_mode = enabled
	if debug_god_mode:
		_set_invincible_visual(0.45)
	elif _invincible_timer <= 0.0 and not _climbing_ladder:
		_set_invincible_visual(0.0)


func is_climbing_ladder() -> bool:
	return false


func try_climb_nearest_big_ship_ladder() -> bool:
	## 已取消大船梯子机制：玩家与敌兵统一通过跳跃上下大船
	return false


func _emit_ladder_prompt(txt: String) -> void:
	if txt == _last_ladder_prompt:
		return
	_last_ladder_prompt = txt
	ladder_prompt_changed.emit(txt != "", txt)


func _update_ladder_proximity_prompt() -> void:
	_emit_ladder_prompt("")


func get_dodge_cooldown_remaining() -> float:
	return maxf(_dodge_cooldown_timer, 0.0)


func get_status_summary() -> String:
	var act_label: String = "闪避瞬步" if _dodging else (
		("凌空飞踢" if _kick_allow_perfect else "普通踢击") if _flying_kicking else ACTION_LABELS.get(_action, _action)
	)
	var dir_label: String = DIR8_NAMES[clampi(_dir_index, 0, DIR8_NAMES.size() - 1)]
	var cols: int = max(int(_get_action_spec(_action)["cols"]), 1)
	var state_tag := "无敌" if is_invincible() else (
		"落水复位中" if _in_water else (
			("空中·疾跑" if _sprint_jumping else "空中") if (not is_on_floor() and not _dead) else "接地"
		)
	)
	var cd_tag := "闪避:就绪" if _dodge_cooldown_timer <= 0.0 else ("闪避:%.1fs" % _dodge_cooldown_timer)
	return "%s | %s | %s | 朝向:%s | 帧:%d/%d" % [act_label, state_tag, cd_tag, dir_label, _frame_index + 1, cols]


# ─── 战斗判定与特效结算 ───

func _fire_sword_slash_and_hit() -> void:
	## 挥剑出刃帧：精确“敌人受击圆 vs 挥剑扇形”几何相交判定（零贴身盲区，与地面绿色调试扇形 1:1 严格一致）
	_attack_hit_fired = true
	_debug_slash_flash = 0.20
	_play_sfx("sword_swing")
	var slash_pos := global_position + Vector3(0.0, 0.60, 0.0)
	if enable_combat_vfx:
		CombatVFXFactory.spawn_sword_slash(
			_vfx_parent(),
			slash_pos,
			_facing_world,
			sword_attack_range,
			sword_attack_arc_deg,
			1.0,
			0.36
		)

	var half_rad := deg_to_rad(sword_attack_arc_deg * 0.5)
	var any_hit := false

	for target in get_tree().get_nodes_in_group("combat_enemies"):
		if not is_instance_valid(target) or not target.has_method("is_alive_target"):
			continue
		if not target.call("is_alive_target"):
			continue
		var diff: Vector3 = (target as Node3D).global_position - global_position
		if absf(diff.y) > 1.35:
			continue
		var flat := Vector3(diff.x, 0.0, diff.z)
		var dist := flat.length()
		var t_rad: float = float(target.call("get_hit_radius")) if target.has_method("get_hit_radius") else 0.36

		# 1. 距离边界：敌人受击圆外沿是否进入挥剑半径
		if dist > sword_attack_range + t_rad:
			continue

		# 2. 角度边界（含近身保底半圆 + 敌人受击圆张角补偿，彻底消除贴身斜侧空刀）
		var hit_ok := false
		if dist <= sword_close_radius + t_rad:
			if dist <= 0.05:
				hit_ok = true
			else:
				hit_ok = (flat / dist).dot(_facing_world) >= -0.15
		else:
			var dir_to := flat / dist
			var ang := acos(clampf(dir_to.dot(_facing_world), -1.0, 1.0))
			var target_ang_pad := asin(clampf(t_rad / maxf(dist, 0.01), 0.0, 1.0))
			hit_ok = (ang <= half_rad + target_ang_pad)

		if not hit_ok:
			continue

		if target.has_method("apply_combat_hit"):
			var res: Dictionary = target.call("apply_combat_hit", sword_damage, _facing_world, sword_knockback_cells * CELL_SIZE, false, false, false)
			if res.get("hit", false):
				any_hit = true

	# 普通攻击挥剑命中被捆俘虏 1 次即可砍断绳索解救！
	for bn in get_tree().get_nodes_in_group("gameplay_boats"):
		if not is_instance_valid(bn) or not bn.has_method("is_captive_bound"):
			continue
		if not bool(bn.call("is_captive_bound")):
			continue
		var cap_pos: Vector3 = bn.call("get_captive_world_pos")
		var c_diff := cap_pos - global_position
		if absf(c_diff.y) > 1.65:
			continue
		var c_flat := Vector3(c_diff.x, 0.0, c_diff.z)
		var c_dist := c_flat.length()
		var c_rad := 0.65
		if c_dist > sword_attack_range + c_rad:
			continue
		var cap_hit := false
		if c_dist <= sword_close_radius + c_rad:
			cap_hit = true
		else:
			var c_dir := c_flat / maxf(c_dist, 0.01)
			var c_ang := acos(clampf(c_dir.dot(_facing_world), -1.0, 1.0))
			var c_pad := asin(clampf(c_rad / maxf(c_dist, 0.01), 0.0, 1.0))
			cap_hit = (c_ang <= half_rad + c_pad)
		if cap_hit and bool(bn.call("rescue_bound_captive")):
			any_hit = true
			if enable_combat_vfx:
				CombatVFXFactory.spawn_starburst(_vfx_parent(), cap_pos + Vector3(0.0, 0.65, 0.0), 1.15, Color(0.45, 1.0, 0.72, 1.0), Color(1.0, 0.96, 0.45, 1.0), 0.24)
			_play_sfx("dodge_evade_chime", 1.0, 1.12)

	if any_hit:
		_apply_sprite_squash(Vector3(1.08, 0.94, 1.0))
		if is_on_floor():
			var atk_boat := _get_support_boat_for_rocking()
			if atk_boat != null:
				_apply_boat_rocking_impulse(atk_boat, -0.16, 0.85)
		_play_sfx("sword_hit")
		var impact_ctrl := get_tree().get_first_node_in_group("impact_frame_controller")
		if impact_ctrl and impact_ctrl.has_method("trigger_camera_shake"):
			impact_ctrl.call("trigger_camera_shake", 0.09, 0.10)


func _check_flying_kick_collision(_kt: float) -> void:
	## 踢击碰撞检测：疾跑起跳释放的空中飞踢（_kick_allow_perfect == true）全程均为完美飞踢，
	## 取消原甜蜜点时间窗；地面原地踢击或非疾跑普通起跳踢击仍为普通踢击。
	if _kick_hit_connected:
		return

	# 踢击前向胶囊段判定（从角色中心 0m 延伸至最远边界 kick_max_reach=1.50m，与普通挥剑距离一致且零近身盲区）
	var seg_len := maxf(kick_max_reach - kick_foot_radius, 0.0)
	var fwd_xz := Vector2(_facing_world.x, _facing_world.z)
	if fwd_xz.length_squared() < 0.0001:
		fwd_xz = Vector2(0.0, 1.0)
	else:
		fwd_xz = fwd_xz.normalized()
	var best_target: Node3D = null
	var best_dist := 999.0

	for target in get_tree().get_nodes_in_group("combat_enemies"):
		if not is_instance_valid(target) or not target.has_method("is_alive_target"):
			continue
		if not target.call("is_alive_target"):
			continue
		var t_node := target as Node3D
		var diff := t_node.global_position - global_position
		if absf(diff.y) > 1.45:
			continue
		var rel_xz := Vector2(diff.x, diff.z)
		var proj := clampf(rel_xz.dot(fwd_xz), 0.0, seg_len)
		var closest := fwd_xz * proj
		var flat_dist := (rel_xz - closest).length()
		var t_rad: float = float(target.call("get_hit_radius")) if target.has_method("get_hit_radius") else 0.36
		if flat_dist <= (kick_foot_radius + t_rad) and rel_xz.length() < best_dist:
			best_dist = rel_xz.length()
			best_target = t_node

	if best_target == null:
		return

	# 命中结算：
	# - 空中飞踢命中时力传导刹停并微后弹；原地踢击仅原地站定不后弹
	_kick_hit_connected = true
	if _kick_is_aerial:
		_kick_recoil_timer = 0.16
		velocity.x = -_facing_world.x * (kick_recoil_distance / 0.16)
		velocity.z = -_facing_world.z * (kick_recoil_distance / 0.16)
		velocity.y = minf(velocity.y, 0.0)

	# 疾跑起跳释放的凌空飞踢在整个飞踢动画期间全程生效完美飞踢效果（取消时间窗）；
	# 地面原地踢击或非疾跑普通跳跃踢击仍仅触发普通踢击效果。
	var is_perfect := _kick_allow_perfect
	var dmg := kick_perfect_damage if is_perfect else kick_weak_damage
	var knock_dist_m := (kick_perfect_knockback_cells if is_perfect else kick_weak_knockback_cells) * CELL_SIZE

	var res: Dictionary = best_target.call("apply_combat_hit", dmg, _facing_world, knock_dist_m, true, is_perfect, false)
	if not res.get("hit", false):
		return

	_apply_sprite_squash(Vector3(1.08, 0.94, 1.0))
	if is_on_floor():
		var kick_boat := _get_support_boat_for_rocking()
		if kick_boat != null:
			_apply_boat_rocking_impulse(kick_boat, -0.16, 0.85)

	var killed: bool = bool(res.get("killed", false))
	var is_kill_kick: bool = is_perfect and killed
	var hit_pos: Vector3 = res.get("hit_pos", best_target.global_position + Vector3(0.0, 0.7, 0.0))
	var impact_ctrl := get_tree().get_first_node_in_group("impact_frame_controller")

	if is_perfect:
		# 完美飞踢触发黑白闪；仅当“完美飞踢且本次伤害正好杀死敌人”时升级为斩杀飞踢（延长卡顿黑白闪 + 范围冲击波）
		_play_sfx("kick_hit_kill_impact" if is_kill_kick else "kick_hit_perfect")
		if impact_ctrl and impact_ctrl.has_method("trigger_hit_impact"):
			impact_ctrl.call("trigger_hit_impact", hit_pos, is_kill_kick, true)
		if is_kill_kick:
			_trigger_kill_shockwave(best_target.global_position, best_target)
	else:
		_play_sfx("kick_hit_armor" if bool(res.get("is_elite", false)) else "kick_hit_normal")
		if impact_ctrl and impact_ctrl.has_method("trigger_camera_shake"):
			impact_ctrl.call("trigger_camera_shake", 0.11, 0.11)


func _trigger_kill_shockwave(center_world: Vector3, excluded_target: Node3D) -> void:
	## 斩杀飞踢（完美飞踢 + 伤害击杀）：在命中敌人的真实地面高度爆开 1:1 范围冲击波环，震退周围敌人！
	_play_sfx("kill_shockwave_boom")
	var ground_center := Vector3(center_world.x, center_world.y, center_world.z)
	if enable_combat_vfx:
		CombatVFXFactory.spawn_shockwave_ring(_vfx_parent(), ground_center, kill_shockwave_radius, 0.36)

	for target in get_tree().get_nodes_in_group("combat_enemies"):
		if not is_instance_valid(target) or target == excluded_target:
			continue
		if not target.has_method("is_alive_target") or not target.call("is_alive_target"):
			continue
		var t_node := target as Node3D
		var diff := t_node.global_position - center_world
		if absf(diff.y) > 1.5:
			continue
		var flat := Vector3(diff.x, 0.0, diff.z)
		var dist := flat.length()
		if dist <= kill_shockwave_radius:
			var push_dir := (flat / dist) if dist > 0.05 else _facing_world
			var falloff := lerpf(1.0, 0.65, clampf(dist / maxf(kill_shockwave_radius, 0.1), 0.0, 1.0))
			target.call("apply_combat_hit", kill_shockwave_damage, push_dir, kill_shockwave_knockback_cells * CELL_SIZE * falloff, false, false, true)


func _emit_movement_vfx(delta: float, moving: bool) -> void:
	if not enable_combat_vfx or _dead or _in_water:
		return
	if _flying_kicking and _kick_is_aerial and not _kick_hit_connected:
		_wind_timer += delta
		_afterimage_timer += delta
		if _wind_timer >= 0.045:
			_wind_timer = 0.0
			CombatVFXFactory.spawn_sprint_wind_streak(_vfx_parent(), global_position, _facing_world)
		if _afterimage_timer >= 0.055 and _sprite:
			_afterimage_timer = 0.0
			CombatVFXFactory.spawn_afterimage(_vfx_parent(), _sprite, Color(1.0, 0.42, 0.18, 0.56), 0.17)
		return

	# 疾跑离地滞空期间：即使松开所有按键也持续保留疾跑破风与残影特效，直观提示当前仍处于空中疾跑态（可按 I 飞踢）
	if _in_air:
		if _sprint_jumping:
			_wind_timer += delta
			_afterimage_timer += delta
			if _wind_timer >= 0.068:
				_wind_timer = 0.0
				CombatVFXFactory.spawn_sprint_wind_streak(_vfx_parent(), global_position, _facing_world)
			if _afterimage_timer >= 0.078 and _sprite:
				_afterimage_timer = 0.0
				CombatVFXFactory.spawn_afterimage(_vfx_parent(), _sprite, Color(0.92, 0.24, 0.20, 0.44), 0.18)
		return

	if not moving:
		return

	_dust_timer += delta
	_step_sfx_timer += delta
	var step_interval := 0.185 if _is_sprinting else 0.275
	if _step_sfx_timer >= step_interval:
		_step_sfx_timer = 0.0
		var surf := _detect_ground_surface()
		_play_sfx("footstep_" + surf, 1.2 if _is_sprinting else -1.2, 1.07 if _is_sprinting else 0.98)

	if _is_sprinting:
		if _dust_timer >= 0.105:
			_dust_timer = 0.0
			CombatVFXFactory.spawn_foot_dust(_vfx_parent(), global_position, _facing_world, 1.25, false)
		_wind_timer += delta
		if _wind_timer >= 0.062:
			_wind_timer = 0.0
			CombatVFXFactory.spawn_sprint_wind_streak(_vfx_parent(), global_position, _facing_world)
		_afterimage_timer += delta
		if _afterimage_timer >= 0.072 and _sprite:
			_afterimage_timer = 0.0
			CombatVFXFactory.spawn_afterimage(_vfx_parent(), _sprite, Color(0.92, 0.24, 0.20, 0.44), 0.18)
	else:
		if _dust_timer >= 0.23:
			_dust_timer = 0.0
			CombatVFXFactory.spawn_foot_dust(_vfx_parent(), global_position, _facing_world, 0.72, false)


# ─── 输入、Jolt Physics 物理移动与帧动画 ───

func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint() or not player_controlled:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_J:
				trigger_attack()
			KEY_I:
				trigger_flying_kick()
			KEY_K:
				trigger_jump()
			KEY_L:
				trigger_dodge()
			KEY_O:
				trigger_hurt()
			KEY_U:
				trigger_death()
			KEY_R:
				revive(false)


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if not player_controlled and not enable_physics_when_npc:
		# 即使处于汤和临时控船态（player_controlled=false），也必须同步消费脚下船只随动！
		_apply_riding_boat_follow()
		_notify_riding_boat_deck_load(true)
		_update_contact_shadow()
		return

	# 冷却与无敌帧计时维护
	if _dodge_cooldown_timer > 0.0:
		_dodge_cooldown_timer = maxf(_dodge_cooldown_timer - delta, 0.0)
	if _invincible_timer > 0.0:
		_invincible_timer = maxf(_invincible_timer - delta, 0.0)
		var inv_ratio := clampf(_invincible_timer / maxf(dodge_invincible_duration, 0.01), 0.0, 1.0)
		_set_invincible_visual(0.55 * inv_ratio)
		if _invincible_timer <= 0.0:
			_set_invincible_visual(0.45 if debug_god_mode else 0.0)
	if _hurt_flash_timer > 0.0:
		_hurt_flash_timer = maxf(_hurt_flash_timer - delta, 0.0)
		if not is_invincible():
			if _hurt_flash_timer > 0.0:
				var hurt_ratio := clampf(_hurt_flash_timer / HURT_FLASH_DURATION, 0.0, 1.0)
				_set_hurt_flash_visual(0.78 * hurt_ratio)
			else:
				_set_hurt_flash_visual(0.0)

	# 1. 落水恢复流程（真实坠入河道溅水后自动回到最近安全岸边/甲板）
	if _in_water:
		velocity.x = move_toward(velocity.x, 0.0, 12.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 12.0 * delta)
		velocity.y = move_toward(velocity.y, -1.2, 10.0 * delta)
		move_and_slide()
		_water_recover_timer -= delta
		if _water_recover_timer <= 0.0:
			_in_water = false
			velocity = Vector3.ZERO
			global_position = _last_safe_pos + Vector3(0.0, 0.12, 0.0)
			reset_physics_interpolation()
			if not _dead:
				play_action("idle", true)
		_update_contact_shadow()
		return

	# 2. 阵亡后仍受重力自然落平到地面/甲板上（绝不悬空）
	if _dead:
		velocity.x = move_toward(velocity.x, 0.0, 14.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 14.0 * delta)
		if not is_on_floor():
			velocity.y -= gravity * delta
		elif velocity.y < 0.0:
			velocity.y = 0.0
		move_and_slide()
		_update_contact_shadow()
		return

	# 2.5 帧首显式平台参考系随动（先同步船只本帧平移/绕枢轴旋转，再执行角色自身输入与碰撞解算）
	_apply_riding_boat_follow()

	# 3. 落地状态、落地扬尘与郊狼时间维护
	var grounded := is_on_floor()
	if grounded:
		_coyote_timer = coyote_time
		if global_position.y >= water_surface_y + 0.32:
			_last_safe_pos = global_position
		if _in_air and not _flying_kicking and velocity.y <= 0.05:
			_in_air = false
			_sprint_jumping = false
			_jump_had_run_momentum = false
			_apply_sprite_squash(Vector3(1.13, 0.87, 1.0))
			if enable_combat_vfx:
				CombatVFXFactory.spawn_foot_dust(_vfx_parent(), global_position, _facing_world, 0.9, true)
			_play_sfx("land_" + _detect_ground_surface())
			var land_boat := _get_support_boat_for_rocking()
			if land_boat != null:
				_apply_boat_rocking_impulse(land_boat, -0.34, 1.25)
				_play_sfx_at("wood_creak_step", global_position, -2.5, 0.94)
			if _action == "jump":
				play_action("idle", true)
	else:
		# 刚从地面走/冲出高台边缘离地的瞬间：按离地前的地面疾跑状态锁定本次滞空的 _sprint_jumping
		if not _in_air:
			_sprint_jumping = _is_sprinting
		_coyote_timer = maxf(_coyote_timer - delta, 0.0)
		_in_air = true

	# 3.5 闪避瞬步物理位移（精确总位移 = dodge_distance_cells * CELL_SIZE，前快后刹停 + 高密青白残影）
	if _dodging:
		_dodge_elapsed += delta
		var dt_norm := clampf(_dodge_elapsed / maxf(dodge_duration, 0.05), 0.0, 1.0)
		# 归一化速度曲线：∫_0^1 (1.35 - 0.70 * t^2) dt = 1.35 - 0.233 = 1.117 -> 归一化后位移精确吻合目标距离！
		var avg_speed := (dodge_distance_cells * CELL_SIZE) / maxf(dodge_duration, 0.05)
		var profile := (1.35 - 0.70 * dt_norm * dt_norm) / 1.1167
		var cur_spd := avg_speed * profile
		velocity.x = _dodge_dir.x * cur_spd
		velocity.z = _dodge_dir.z * cur_spd
		if not is_on_floor():
			# 空中打断飞踢/跳跃瞬步时大幅减轻下坠重力，确保能靠闪避救命回船（空中态解放边缘限制）
			velocity.y -= gravity * 0.25 * delta
		elif velocity.y < 0.0:
			velocity.y = 0.0
		_apply_ground_ledge_guard(delta)
		move_and_slide()

		_dodge_ghost_timer += delta
		if enable_combat_vfx and _dodge_ghost_timer >= 0.032:
			_dodge_ghost_timer = 0.0
			if _sprite:
				CombatVFXFactory.spawn_afterimage(_vfx_parent(), _sprite, Color(0.54, 0.93, 1.0, 0.64), 0.22)
			CombatVFXFactory.spawn_sprint_wind_streak(_vfx_parent(), global_position, _dodge_dir, Color(0.62, 0.96, 1.0, 0.78))

		if dt_norm >= 1.0:
			_dodging = false
			velocity.x *= 0.25
			velocity.z *= 0.25
			if enable_combat_vfx and is_on_floor():
				CombatVFXFactory.spawn_foot_dust(_vfx_parent(), global_position, _dodge_dir, 0.85, false)
			if is_on_floor():
				play_action("idle", true)
		_check_water_fall()
		_refresh_riding_boat_binding(false)
		_notify_riding_boat_deck_load()
		_update_contact_shadow()
		return

	# 4. 踢击物理推进：
	#    - 地面原地踢击 (_kick_is_aerial == false)：完全贴地原地出脚，不抬升高度、不做冲刺位移、不检完美飞踢；
	#    - 空中凌空飞踢 (_kick_is_aerial == true)：保留原有高速前冲、甜蜜点完美飞踢与力传导刹停！
	if _flying_kicking:
		if not _kick_is_aerial:
			# 普通踢击（地面原地踢 或 普通走路跳起在空中踢）：绝不向前冲刺、不抬高、不检完美飞踢
			_kick_elapsed += delta
			var stop_decel := 26.0 if is_on_floor() else 4.0
			velocity.x = move_toward(velocity.x, 0.0, stop_decel * delta)
			velocity.z = move_toward(velocity.z, 0.0, stop_decel * delta)
			if not is_on_floor():
				velocity.y -= gravity * delta
			elif velocity.y < 0.0:
				velocity.y = 0.0
			_apply_ground_ledge_guard(delta)
			move_and_slide()

			# 第 2 帧出脚起检测普通踢击命中（不触发完美飞踢）
			var g_kt := clampf(_kick_elapsed / maxf(ground_kick_duration, 0.05), 0.0, 1.0)
			if _frame_index >= 1 and not _kick_hit_connected:
				_check_flying_kick_collision(g_kt)

			if g_kt >= 1.0:
				_flying_kicking = false
				_kick_hit_connected = false
				if is_on_floor():
					_in_air = false
					_sprint_jumping = false
					play_action("idle", true)
				else:
					play_action("jump", true)
			_check_water_fall()
			_refresh_riding_boat_binding(false)
			_notify_riding_boat_deck_load()
			_update_contact_shadow()
			return

		if _kick_hit_connected:
			_kick_recoil_timer -= delta
			velocity.x = move_toward(velocity.x, 0.0, 12.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 12.0 * delta)
			if not is_on_floor():
				velocity.y -= gravity * 1.15 * delta
			else:
				velocity.y = 0.0
			move_and_slide()
			if _kick_recoil_timer <= 0.0:
				_flying_kicking = false
				_kick_hit_connected = false
				_sprint_jumping = false
				if is_on_floor():
					_in_air = false
					_jump_had_run_momentum = false
					_apply_sprite_squash(Vector3(1.13, 0.87, 1.0))
					var recoil_land_boat := _get_support_boat_for_rocking()
					if recoil_land_boat != null:
						_apply_boat_rocking_impulse(recoil_land_boat, -0.34, 1.25)
						_play_sfx_at("wood_creak_step", global_position, -2.5, 0.94)
					if enable_combat_vfx:
						CombatVFXFactory.spawn_foot_dust(_vfx_parent(), global_position, _facing_world, 0.95, true)
					play_action("idle", true)
				else:
					play_action("jump", true)
			_check_water_fall()
			_refresh_riding_boat_binding(false)
			_notify_riding_boat_deck_load()
			_update_contact_shadow()
			return

		_kick_elapsed += delta
		var kt := clampf(_kick_elapsed / maxf(flying_kick_duration, 0.05), 0.0, 1.0)
		var speed_curve := 1.0 - 0.58 * smoothstep(0.68, 1.0, kt)
		var dash_spd := flying_kick_speed if _kick_allow_perfect else (flying_kick_speed * 0.55)
		velocity.x = _facing_world.x * dash_spd * speed_curve
		velocity.z = _facing_world.z * dash_spd * speed_curve
		# 空中飞踢动作执行期间严格锁死当前高度（不上升也不下落），直到飞踢动作结束或命中才恢复重力
		velocity.y = 0.0
		move_and_slide()

		if _kick_allow_perfect:
			_emit_movement_vfx(delta, true)
		_check_flying_kick_collision(kt)

		if (kt >= 1.0 or (kt > 0.25 and is_on_floor())) and not _kick_hit_connected:
			_flying_kicking = false
			_sprint_jumping = false
			if is_on_floor():
				_in_air = false
				_jump_had_run_momentum = false
				_apply_sprite_squash(Vector3(1.13, 0.87, 1.0))
				var kick_end_boat := _get_support_boat_for_rocking()
				if kick_end_boat != null:
					_apply_boat_rocking_impulse(kick_end_boat, -0.34, 1.25)
					_play_sfx_at("wood_creak_step", global_position, -2.5, 0.94)
				if enable_combat_vfx:
					CombatVFXFactory.spawn_foot_dust(_vfx_parent(), global_position, _facing_world, 1.0, true)
				play_action("idle", true)
			else:
				play_action("jump", true)
		_check_water_fall()
		_refresh_riding_boat_binding(false)
		_notify_riding_boat_deck_load()
		_update_contact_shadow()
		return

	# 5. 受击硬直击退（地面态受 Ledge Guard 限制不直接被普通攻击滑下水）
	if _hurt_locked:
		velocity.x = move_toward(velocity.x, 0.0, 14.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, 14.0 * delta)
		if not grounded:
			velocity.y -= gravity * delta
		elif velocity.y < 0.0:
			velocity.y = 0.0
		_apply_ground_ledge_guard(delta)
		move_and_slide()
		_check_water_fall()
		_refresh_riding_boat_binding(false)
		_notify_riding_boat_deck_load()
		_update_contact_shadow()
		return

	# 6. 玩家 8 向走跑 / 疾跑 / 空中控制
	var sx := 0.0
	var sz := 0.0
	if scripted_move_dir.length_squared() > 0.001:
		sx = scripted_move_dir.x
		sz = scripted_move_dir.y
	elif player_controlled:
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			sx -= 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			sx += 1.0
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			sz -= 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			sz += 1.0
		if absf(sx) < 0.01 and absf(sz) < 0.01 and external_move_dir.length_squared() > 0.01:
			sx = external_move_dir.x
			sz = external_move_dir.y

	var input_vec := Vector2(sx, sz)
	var moving := input_vec.length() > 0.05
	var shift_held := scripted_sprint or (player_controlled and (Input.is_key_pressed(KEY_SHIFT) or external_sprint))
	# 疾跑态规则：
	# - 接地时按 shift + 移动实时切换地面疾跑态；
	# - 空中严格锁定为离地瞬间的 _sprint_jumping（松键不解除、普通起跳在空中按 Shift 也不中途进入疾跑，落地才重新评估）！
	if grounded and not _in_air:
		_is_sprinting = shift_held and moving
	else:
		_is_sprinting = _sprint_jumping

	if moving:
		input_vec = input_vec.normalized()
		var basis := _get_camera_xz_basis()
		var world_dir: Vector3 = (basis["right"] * input_vec.x + basis["back"] * input_vec.y).normalized()
		set_facing_from_xz(world_dir.x, world_dir.z)
		if not _attack_locked:
			var base_spd := sprint_speed if _is_sprinting else move_speed
			var air_mul := 0.88 if _in_air else 1.0
			velocity.x = world_dir.x * base_spd * air_mul
			velocity.z = world_dir.z * base_spd * air_mul
			if not _in_air:
				play_action("sprint" if _is_sprinting else "run")
				_emit_movement_vfx(delta, true)
		else:
			velocity.x = move_toward(velocity.x, 0.0, 26.0 * delta)
			velocity.z = move_toward(velocity.z, 0.0, 26.0 * delta)
	else:
		var decel := 32.0 if grounded else 6.0
		velocity.x = move_toward(velocity.x, 0.0, decel * delta)
		velocity.z = move_toward(velocity.z, 0.0, decel * delta)
		if grounded:
			_step_sfx_timer = 0.16
		if not _attack_locked and not _in_air:
			play_action("idle")

	# 空中疾跑滞空期间（无论是否继续按着方向键/Shift），持续发射疾跑破风与残影特效
	if _in_air and _sprint_jumping:
		_emit_movement_vfx(delta, moving)

	# 7. 重力与物理移动（地面态启用 Ledge Guard 贴边防掉落，空中态完全解放边界可跨水跳跃）
	if not grounded:
		velocity.y -= gravity * delta
		if _action != "jump" and velocity.y < -2.2 and not _attack_locked:
			play_action("jump")
	elif velocity.y < 0.0:
		velocity.y = 0.0

	_apply_ground_ledge_guard(delta)
	move_and_slide()
	_check_water_fall()
	_refresh_riding_boat_binding(false)
	_notify_riding_boat_deck_load()
	_update_contact_shadow()


func _check_water_fall() -> void:
	if not auto_recover_from_water or _in_water:
		return
	if global_position.y < water_surface_y - 0.16 and not is_on_floor():
		_in_water = true
		_riding_boat = null
		_water_recover_timer = 0.55
		_attack_locked = false
		_flying_kicking = false
		_kick_hit_connected = false
		_sprint_jumping = false
		_is_sprinting = false
		_in_air = false
		_dodging = false
		_invincible_timer = 0.0
		_hurt_flash_timer = 0.0
		_set_invincible_visual(0.0)
		_apply_sprite_squash(Vector3.ONE)
		_hurt_locked = false
		if enable_combat_vfx:
			CombatVFXFactory.spawn_water_splash(_vfx_parent(), Vector3(global_position.x, water_surface_y, global_position.z), 0.95)
		_play_sfx("water_splash")
		play_action("hurt", true)
		tanghe_fell_in_water.emit(global_position)


func _update_contact_shadow() -> void:
	if not _shadow:
		return
	var is_lying := _dead or _action == "death"
	var base_scale := Vector3(1.42, 1.0, 1.08) if is_lying else Vector3.ONE

	if _shadow_ray and _shadow_ray.is_inside_tree():
		_shadow_ray.force_raycast_update()
		if _shadow_ray.is_colliding():
			var hit_y := _shadow_ray.get_collision_point().y
			var height_above := maxf(global_position.y - hit_y, 0.0)
			if height_above > 6.0 or hit_y < water_surface_y - 0.1:
				_shadow.visible = false
				return
			_shadow.visible = true
			_shadow.position.y = (hit_y - global_position.y) + 0.018
			var shrink := lerpf(1.0, 0.45, clampf(height_above / 2.2, 0.0, 1.0))
			_shadow.scale = Vector3(base_scale.x * shrink, 1.0, base_scale.z * shrink)
			return

	_shadow.visible = not _in_water
	_shadow.position.y = 0.018
	_shadow.scale = base_scale


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		_redraw_hitbox_debug(delta)
		return

	if player_controlled or camera_relative_facing:
		_refresh_dir_from_camera()

	if _sprite:
		var squash_t := 1.0 - exp(-15.0 * delta)
		_sprite_squash = _sprite_squash.lerp(Vector3.ONE, squash_t)
		if _sprite_squash.distance_squared_to(Vector3.ONE) < 0.000004:
			_sprite_squash = Vector3.ONE
		_sprite.scale = _sprite_base_scale * _sprite_squash

	_redraw_hitbox_debug(delta)

	if not auto_animate_in_runtime:
		return

	var spec := _get_action_spec(_action)
	var fps: float = max(float(spec["fps"]), 1.0)
	var cols: int = max(int(spec["cols"]), 1)
	var loop: bool = bool(spec["loop"])

	if _action == "hurt" and _frame_index >= cols - 1:
		_hurt_hold_timer += delta
		if _hurt_hold_timer >= hurt_hold_seconds:
			_hurt_locked = false
			_hurt_hold_timer = 0.0
			if not _in_water:
				play_action("idle", true)
		return

	_anim_timer += delta * fps
	if _anim_timer >= 1.0:
		var steps := int(floor(_anim_timer))
		_anim_timer -= float(steps)
		if loop:
			_frame_index = (_frame_index + steps) % cols
		else:
			if _frame_index + steps >= cols:
				_frame_index = cols - 1
				if _action == "attack":
					_attack_locked = false
					play_action("idle", true)
			else:
				_frame_index += steps
		_apply_frame_coords()

	# 挥剑出刃帧（第 2 帧）精准发射像素刀光弧与扇形判定
	if _action == "attack" and not _attack_hit_fired and _frame_index >= 1:
		_fire_sword_slash_and_hit()


# ─── 攻击判定范围实时 3D 地面调试可视化（B 键开关，所见即所得） ───

func set_hitbox_debug(enabled: bool) -> void:
	show_hitbox_debug = enabled


func _ensure_hitbox_debug_node() -> void:
	if _debug_mesh_node != null and is_instance_valid(_debug_mesh_node):
		return
	_debug_imm = ImmediateMesh.new()
	_debug_mat = StandardMaterial3D.new()
	_debug_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_debug_mat.vertex_color_use_as_albedo = true
	_debug_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_debug_mat.no_depth_test = true
	_debug_mat.render_priority = 11

	_debug_mesh_node = MeshInstance3D.new()
	_debug_mesh_node.name = "HitboxDebugOverlay"
	_debug_mesh_node.mesh = _debug_imm
	_debug_mesh_node.material_override = _debug_mat
	_debug_mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_debug_mesh_node)


func _refresh_hitbox_debug_visibility() -> void:
	if _debug_mesh_node and is_instance_valid(_debug_mesh_node):
		_debug_mesh_node.visible = show_hitbox_debug
		if show_hitbox_debug:
			_redraw_hitbox_debug(0.0)


func _redraw_hitbox_debug(delta: float) -> void:
	if not show_hitbox_debug:
		if _debug_mesh_node and is_instance_valid(_debug_mesh_node):
			_debug_mesh_node.visible = false
		return
	_ensure_hitbox_debug_node()
	_debug_mesh_node.visible = true

	if _debug_slash_flash > 0.0:
		_debug_slash_flash = maxf(_debug_slash_flash - delta, 0.0)

	_debug_imm.clear_surfaces()
	var y_h := 0.06
	var fwd := Vector3(_facing_world.x, 0.0, _facing_world.z)
	if fwd.length_squared() < 0.001:
		fwd = Vector3(0.0, 0.0, 1.0)
	fwd = fwd.normalized()
	var base_ang := atan2(fwd.x, fwd.z)

	# 1. 挥剑扇形真实判定区（青绿；出刀瞬间闪亮纯白金）
	var slash_col := Color(1.0, 0.96, 0.55, 1.0) if _debug_slash_flash > 0.0 else Color(0.18, 0.96, 0.62, 0.92)
	var half_rad := deg_to_rad(sword_attack_arc_deg * 0.5)
	var segs := 24
	_debug_imm.surface_begin(Mesh.PRIMITIVE_LINES)

	var left_ang := base_ang + half_rad
	var right_ang := base_ang - half_rad
	var p_center := Vector3(0.0, y_h, 0.0)
	var p_left := Vector3(sin(left_ang) * sword_attack_range, y_h, cos(left_ang) * sword_attack_range)
	var p_right := Vector3(sin(right_ang) * sword_attack_range, y_h, cos(right_ang) * sword_attack_range)

	# 两条扇形边界射线
	_debug_imm.surface_set_color(slash_col)
	_debug_imm.surface_add_vertex(p_center)
	_debug_imm.surface_set_color(slash_col)
	_debug_imm.surface_add_vertex(p_left)
	_debug_imm.surface_set_color(slash_col)
	_debug_imm.surface_add_vertex(p_center)
	_debug_imm.surface_set_color(slash_col)
	_debug_imm.surface_add_vertex(p_right)

	# 扇形外弧线（半径严格等于 sword_attack_range）
	for i in range(segs):
		var a0 := lerpf(right_ang, left_ang, float(i) / float(segs))
		var a1 := lerpf(right_ang, left_ang, float(i + 1) / float(segs))
		_debug_imm.surface_set_color(slash_col)
		_debug_imm.surface_add_vertex(Vector3(sin(a0) * sword_attack_range, y_h, cos(a0) * sword_attack_range))
		_debug_imm.surface_set_color(slash_col)
		_debug_imm.surface_add_vertex(Vector3(sin(a1) * sword_attack_range, y_h, cos(a1) * sword_attack_range))

	# 近身保底弧（半径 sword_close_radius，消除贴身斜侧空刀）
	var close_col := Color(0.35, 0.85, 1.0, 0.72)
	var close_segs := 16
	for i in range(close_segs):
		var a0 := lerpf(base_ang - PI * 0.55, base_ang + PI * 0.55, float(i) / float(close_segs))
		var a1 := lerpf(base_ang - PI * 0.55, base_ang + PI * 0.55, float(i + 1) / float(close_segs))
		_debug_imm.surface_set_color(close_col)
		_debug_imm.surface_add_vertex(Vector3(sin(a0) * sword_close_radius, y_h, cos(a0) * sword_close_radius))
		_debug_imm.surface_set_color(close_col)
		_debug_imm.surface_add_vertex(Vector3(sin(a1) * sword_close_radius, y_h, cos(a1) * sword_close_radius))

	# 2. 踢击前向胶囊段命中判定区（0m 延伸至 kick_max_reach=1.50m，与普攻距离一致；空中疾跑飞踢全程亮金红）
	var in_perfect_kick := _flying_kicking and _kick_allow_perfect and not _kick_hit_connected
	var kick_col := Color(1.0, 0.22, 0.14, 1.0) if in_perfect_kick else Color(1.0, 0.58, 0.16, 0.85)
	var probe_offset := maxf(kick_max_reach - kick_foot_radius, 0.0)
	var kick_center := fwd * probe_offset
	var side_vec := Vector3(fwd.z, 0.0, -fwd.x) * kick_foot_radius
	# 胶囊左右两侧连线
	_debug_imm.surface_set_color(kick_col)
	_debug_imm.surface_add_vertex(Vector3(side_vec.x, y_h + 0.02, side_vec.z))
	_debug_imm.surface_set_color(kick_col)
	_debug_imm.surface_add_vertex(Vector3(kick_center.x + side_vec.x, y_h + 0.02, kick_center.z + side_vec.z))
	_debug_imm.surface_set_color(kick_col)
	_debug_imm.surface_add_vertex(Vector3(-side_vec.x, y_h + 0.02, -side_vec.z))
	_debug_imm.surface_set_color(kick_col)
	_debug_imm.surface_add_vertex(Vector3(kick_center.x - side_vec.x, y_h + 0.02, kick_center.z - side_vec.z))
	# 前端圆弧
	var k_segs := 24
	for i in range(k_segs):
		var a0 := float(i) / float(k_segs) * TAU
		var a1 := float(i + 1) / float(k_segs) * TAU
		_debug_imm.surface_set_color(kick_col)
		_debug_imm.surface_add_vertex(Vector3(kick_center.x + cos(a0) * kick_foot_radius, y_h + 0.02, kick_center.z + sin(a0) * kick_foot_radius))
		_debug_imm.surface_set_color(kick_col)
		_debug_imm.surface_add_vertex(Vector3(kick_center.x + cos(a1) * kick_foot_radius, y_h + 0.02, kick_center.z + sin(a1) * kick_foot_radius))

	# 3. 朝向中心线
	_debug_imm.surface_set_color(Color(1.0, 1.0, 1.0, 0.9))
	_debug_imm.surface_add_vertex(p_center)
	_debug_imm.surface_set_color(Color(1.0, 1.0, 1.0, 0.9))
	_debug_imm.surface_add_vertex(Vector3(fwd.x * sword_attack_range, y_h, fwd.z * sword_attack_range))

	_debug_imm.surface_end()
