class_name EnemyRaider
extends CharacterBody3D
## 《一舟两岸》敌方单位实体（完整职责状态机重构版）
## 角色编制：
## - BOATMAN       : 专职敌方船手（2血，水手服+船桨，按与 P2 一致的轴向滑行+双枢轴旋转规则划船靠近玩家 1；
##                   杀死船手后敌船立刻转为中立 NEUTRAL，敌方丢失控制权！）
## - SAMURAI       : 普通敌方武士（3血，浪人服+武士刀，不跳跃、不走下水；有路直追玩家 1，无路在敌船等船手划船，
##                   无路在中立船时由唯一 1 名武士临时接管划船并在通路瞬间脱驾还原中立船，
##                   无路在我方船时俘虏我方水手并由至多 1 名武士接管，额外武士负责超时处决！）
## - ELITE_SAMURAI : 精英敌方武士（5血，重甲金兜，非斩杀击退减半，可跨 1 格船缝跳跃）
## 100% 兼容：
## - pixel_actor_8dir.gd 的挥剑/踢击/完美飞踢/斩杀飞踢/冲击波/黑白闪/3D窜天猴音频；
## - 第 2 类显式平台参考系随动（0 误差跟随平移与绕枢轴旋转）；
## - 第 3 类边界分化（普通挥剑击退锁在船边不落水，仅踢击与冲击波解放边界可踢落水）。

signal enemy_died(enemy: EnemyRaider, by_water: bool, drop_pos: Vector3)
signal enemy_breached_defense(enemy: EnemyRaider, breach_cost: int)
signal enemy_hit_tanghe(enemy: EnemyRaider, damage: int, knock_dir: Vector3)
signal potion_requested(world_pos: Vector3, is_elite_drop: bool)
signal big_ship_cabin_deploy_requested(big_ship: BoatEntity)

const KNOCKBACK_DECEL: float = 22.0
const HURT_FLASH_DURATION: float = 0.10

enum EnemyRole {
	BOATMAN = 0,        ## 专职敌方船手
	SAMURAI = 1,        ## 普通敌方武士
	ELITE_SAMURAI = 2,  ## 精英敌方武士
}

@export var display_name: String = "倭寇武士"
@export var role: int = EnemyRole.SAMURAI
@export var is_elite: bool = false
@export var max_hp: int = 3
@export var hit_radius: float = 0.38
@export var show_hitbox_debug: bool = false:
	set(v):
		show_hitbox_debug = v
		_update_debug_ring_visibility()

var grid_manager: RiverGridManager = null
var balance: GameplayBalance = null
var watergate_ctrl: WatergateController = null
var tanghe_ref: Node3D = null

var _hp: int = 3
var _vel: Vector3 = Vector3.ZERO
var _state: String = "alive" # alive | dying_slide | launched_dead | dead
var _flash_timer: float = 0.0
var _hurt_flash_timer: float = 0.0
var _armor_block_tag_cd: float = 0.0
var _state_timer: float = 0.0
var _attack_cd: float = 0.0
var _windup_active: bool = false
var _windup_timer: float = 0.0
var _windup_target_type: String = "" # "tanghe" | "crew"
var _windup_target_crew: CrewUnit = null
var _jump_cd: float = 0.0
var _row_cd: float = 1.4
var _siege_cd: float = 0.0
var _stun_timer: float = 0.0
var _path_refresh_timer: float = 0.0
var _cached_path: Array[Vector2i] = []
var _cached_elite_path: Array[Dictionary] = []
var _cached_path_idx: int = 0
var _capture_cd: float = 0.0
var _is_jumping: bool = false
var _jump_start: Vector3 = Vector3.ZERO
var _jump_end: Vector3 = Vector3.ZERO
var _jump_elapsed: float = 0.0
var _jump_duration: float = 0.38
var _jump_arc_height: float = 1.15
var _stopped_too_far: bool = false
var _is_pursuing_tanghe: bool = false

## 沉船自动撤离状态
var _is_evacuating: bool = false
var _evac_sinking_boat: BoatEntity = null
var _evac_target_boat: BoatEntity = null
var _evac_waypoints: Array[Vector3] = []
var _evac_wp_idx: int = 0
var _evac_exit_world: Vector3 = Vector3.ZERO
var _evac_landing_world: Vector3 = Vector3.ZERO
var _evac_check_cd: float = 0.0

## 非追击南向推进缓存
var _south_path: Array[Vector2i] = []
var _south_path_idx: int = 0
var _south_goal_cell: Vector2i = Vector2i(-999, -999)
var _south_path_refresh_timer: float = 0.0
var _last_sidestep_dir_x: int = 0
var _launch_landed_settle: float = 0.0

## 第 2 类显式平台参考系随动
var _riding_boat: BoatEntity = null
var _riding_local_pos: Vector3 = Vector3.ZERO
var _last_riding_boat: BoatEntity = null
var _last_riding_boat_timer: float = 0.0
var _fell_by_support_loss: bool = false
var _fell_from_moved_or_ally_boat: bool = false
## 第 3 类边界分化：仅踢击/冲击波允许将敌人击落水中
var _knockback_allow_fall_off: bool = false
## 第 4 类船只驾驶绑定（专职船手 或 武士临时代驾）
var _driving_boat: BoatEntity = null
var _is_temp_driver: bool = false
## 船上武士全部阵亡且玩家 1 登船后由船手转化而来的普通人弱武士（1血、失去控船权且不再重新掌舵）
var _is_converted_boatman: bool = false
var _boatman_spawn_grace: float = 0.45

## 大船梯子攀爬状态（全程无敌、单人占用、下梯中途落脚点消失则直接落水）
var _climbing_ladder: bool = false
var _climb_boat: BoatEntity = null
var _climb_side: int = -1
var _climb_ascending: bool = false
var _climb_start: Vector3 = Vector3.ZERO
var _climb_end: Vector3 = Vector3.ZERO
var _climb_elapsed: float = 0.0
var _climb_duration: float = 0.6

## 大船划桨手出舱补位掌舵（步行走向 HelmMarker，到位前敌方临时失控）
var _replacing_helm_boat: BoatEntity = null

var _bounce_count: int = 0
var _rocket_puff_timer: float = 0.0
static var _shared_hp_bg_mats: Dictionary = {}
static var _shared_hp_pip_full_mats: Dictionary = {}
static var _shared_hp_pip_empty_mat: StandardMaterial3D = null
static var _shared_hp_pip_mesh: QuadMesh = null

var _smoke_emitter: CPUParticles3D = null
var _rocket_player_3d: AudioStreamPlayer3D = null
var _rocket_ramp_active: bool = false
var _rocket_ramp_start_usec: int = 0
var _rocket_fade_active: bool = false
var _rocket_fade_start_usec: int = 0
var _rocket_fade_from_db: float = 1.5
var _death_notified: bool = false

var _visual_root: Node3D = null
var _sprite: Sprite3D = null
var _sprite_mat: ShaderMaterial = null
var _sprite_base_scale: Vector3 = Vector3.ONE
var _sprite_squash: Vector3 = Vector3.ONE
var _contact_shadow: MeshInstance3D = null
var _action_specs: Dictionary = {}
var _anim_action: String = "idle"
var _anim_frame: int = 0
var _anim_timer: float = 0.0
var _dir_index: int = 0
var _facing_world: Vector3 = Vector3(0.0, 0.0, 1.0)
var _attack_anim_timer: float = 0.0
var _moved_this_frame: bool = false
var _launch_spin_timer: float = 0.0
var _base_tint: Color = Color(0.76, 0.22, 0.20)
var _hp_bar_root: Node3D = null
var _info_label: Label3D = null
var _pip_meshes: Array[MeshInstance3D] = []
var _mat_pip_full: StandardMaterial3D = null
var _mat_pip_empty: StandardMaterial3D = null
var _debug_ring_node: MeshInstance3D = null


func setup(
	p_grid: RiverGridManager,
	p_balance: GameplayBalance,
	p_watergate: WatergateController,
	p_tanghe: Node3D,
	p_is_elite: bool,
	spawn_world: Vector3,
	p_role: int = -1,
	p_assigned_boat: BoatEntity = null
) -> void:
	grid_manager = p_grid
	balance = p_balance if p_balance != null else GameplayBalance.new()
	watergate_ctrl = p_watergate
	tanghe_ref = p_tanghe

	if p_role >= 0:
		role = p_role
	else:
		role = EnemyRole.ELITE_SAMURAI if p_is_elite else EnemyRole.SAMURAI
	is_elite = (role == EnemyRole.ELITE_SAMURAI)

	match role:
		EnemyRole.BOATMAN:
			display_name = "敌船手"
			max_hp = balance.enemy_boatman_hp
			_base_tint = Color(0.28, 0.24, 0.44) # 深靛紫水手服，与赤红武士一眼区分
		EnemyRole.ELITE_SAMURAI:
			display_name = "精英武士"
			max_hp = balance.elite_enemy_hp
			_base_tint = Color(0.86, 0.56, 0.16)
		_:
			display_name = "倭寇武士"
			max_hp = balance.normal_enemy_hp
			_base_tint = Color(0.78, 0.24, 0.22)

	_hp = max_hp
	global_position = spawn_world

	collision_layer = 4
	collision_mask = 1 | 2
	process_physics_priority = 0
	platform_floor_layers = 0xFFFFFFFF & (~2)
	platform_on_leave = CharacterBody3D.PLATFORM_ON_LEAVE_DO_NOTHING
	add_to_group("combat_enemies")

	_build_collider_and_visuals()
	_build_vfx_and_audio()
	_build_segmented_hp_bar()
	_build_debug_hitbox_ring()
	_refresh_riding_boat_binding()

	if role == EnemyRole.BOATMAN and p_assigned_boat != null and is_instance_valid(p_assigned_boat):
		if p_assigned_boat.assign_enemy_driver(self, false):
			_driving_boat = p_assigned_boat
			_is_temp_driver = false

	if grid_manager and not grid_manager.grid_changed.is_connected(_on_grid_changed):
		grid_manager.grid_changed.connect(_on_grid_changed)

	_update_visual_ui()


func _exit_tree() -> void:
	if grid_manager and is_instance_valid(grid_manager) and grid_manager.grid_changed.is_connected(_on_grid_changed):
		grid_manager.grid_changed.disconnect(_on_grid_changed)


func _on_grid_changed() -> void:
	_path_refresh_timer = 0.0
	_south_path_refresh_timer = 0.0


# ─── 角色身份查询接口 ───

func is_boatman_role() -> bool:
	return role == EnemyRole.BOATMAN


func is_samurai_role() -> bool:
	return role == EnemyRole.SAMURAI or role == EnemyRole.ELITE_SAMURAI


func is_temp_driving() -> bool:
	return _is_temp_driver and is_instance_valid(_driving_boat)


func get_driving_boat() -> BoatEntity:
	return _driving_boat if is_instance_valid(_driving_boat) else null


func get_riding_boat() -> BoatEntity:
	return _riding_boat if is_instance_valid(_riding_boat) else null


func is_stopped_due_to_distance() -> bool:
	return _stopped_too_far


func is_converted_weak_samurai() -> bool:
	return _is_converted_boatman


func is_climbing_ladder() -> bool:
	return _climbing_ladder


func is_evacuating() -> bool:
	return _is_evacuating


func is_available_for_boatman_takeover() -> bool:
	return _state == "alive" and role == EnemyRole.BOATMAN and not _is_evacuating and not _is_jumping and _replacing_helm_boat == null


func is_pursuing_tanghe() -> bool:
	return _is_pursuing_tanghe


func setup_as_helm_replacement(big_ship: BoatEntity) -> void:
	## 从大船舱口出舱后步行至舵位接任掌舵手
	_replacing_helm_boat = big_ship
	_driving_boat = null
	_is_temp_driver = false
	_boatman_spawn_grace = 0.2


func force_convert_to_weak_samurai() -> void:
	## 大船舱内划桨手出舱直接转为 1 血弱武士（不可逆）
	_release_driving_boat(false)
	_replacing_helm_boat = null
	role = EnemyRole.SAMURAI
	is_elite = false
	_is_converted_boatman = true
	display_name = "反抗水手"
	max_hp = 1
	_hp = 1
	_base_tint = Color(0.58, 0.34, 0.38)
	_build_segmented_hp_bar()
	_update_visual_ui()


# ─── 外观、血条与音频构建 ───

func _load_role_sprite_specs(p_role: int) -> Dictionary:
	match p_role:
		EnemyRole.BOATMAN:
			return {
				"idle": {"tex": load("res://assets/sprites/enemy_boatman/enemy_boatman_idle.png"), "cols": 4, "fps": 6.0, "loop": true},
				"row": {"tex": load("res://assets/sprites/enemy_boatman/enemy_boatman_row.png"), "cols": 6, "fps": 9.0, "loop": true},
				"walk": {"tex": load("res://assets/sprites/enemy_boatman/enemy_boatman_walk.png"), "cols": 6, "fps": 10.0, "loop": true},
				"attack": {"tex": load("res://assets/sprites/enemy_boatman/enemy_boatman_attack.png"), "cols": 4, "fps": 11.0, "loop": false},
				"hurt": {"tex": load("res://assets/sprites/enemy_boatman/enemy_boatman_hurt.png"), "cols": 2, "fps": 12.0, "loop": false},
				"death": {"tex": load("res://assets/sprites/enemy_boatman/enemy_boatman_death.png"), "cols": 4, "fps": 10.0, "loop": false},
			}
		EnemyRole.ELITE_SAMURAI:
			return {
				"idle": {"tex": load("res://assets/sprites/enemy_elite/enemy_elite_idle.png"), "cols": 4, "fps": 6.0, "loop": true},
				"walk": {"tex": load("res://assets/sprites/enemy_elite/enemy_elite_walk.png"), "cols": 6, "fps": 10.0, "loop": true},
				"jump": {"tex": load("res://assets/sprites/enemy_elite/enemy_elite_jump.png"), "cols": 4, "fps": 11.0, "loop": false},
				"attack": {"tex": load("res://assets/sprites/enemy_elite/enemy_elite_attack.png"), "cols": 6, "fps": 13.0, "loop": false},
				"row": {"tex": load("res://assets/sprites/enemy_elite/enemy_elite_row.png"), "cols": 4, "fps": 8.0, "loop": true},
				"hurt": {"tex": load("res://assets/sprites/enemy_elite/enemy_elite_hurt.png"), "cols": 2, "fps": 12.0, "loop": false},
				"death": {"tex": load("res://assets/sprites/enemy_elite/enemy_elite_death.png"), "cols": 5, "fps": 10.0, "loop": false},
			}
		_:
			return {
				"idle": {"tex": load("res://assets/sprites/enemy_samurai/enemy_samurai_idle.png"), "cols": 4, "fps": 6.0, "loop": true},
				"walk": {"tex": load("res://assets/sprites/enemy_samurai/enemy_samurai_walk.png"), "cols": 6, "fps": 10.0, "loop": true},
				"attack": {"tex": load("res://assets/sprites/enemy_samurai/enemy_samurai_attack.png"), "cols": 5, "fps": 12.0, "loop": false},
				"row": {"tex": load("res://assets/sprites/enemy_samurai/enemy_samurai_row.png"), "cols": 4, "fps": 8.0, "loop": true},
				"hurt": {"tex": load("res://assets/sprites/enemy_samurai/enemy_samurai_hurt.png"), "cols": 2, "fps": 12.0, "loop": false},
				"death": {"tex": load("res://assets/sprites/enemy_samurai/enemy_samurai_death.png"), "cols": 4, "fps": 10.0, "loop": false},
			}


func _build_collider_and_visuals() -> void:
	var col := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.34 if is_elite else 0.28
	cap.height = 1.48 if is_elite else 1.28
	col.shape = cap
	col.position = Vector3(0.0, cap.height * 0.5, 0.0)
	add_child(col)

	_visual_root = Node3D.new()
	_visual_root.name = "VisualRoot"
	add_child(_visual_root)

	_action_specs = _load_role_sprite_specs(role)

	# 2D 8向无损像素角色精灵（与汤和一致的 HD-2D 实时受光与暗部防黑剪影着色器）
	_sprite = Sprite3D.new()
	_sprite.name = "PixelSprite"
	_sprite.centered = false
	_sprite.offset = Vector2(-32.0, -5.0)
	_sprite.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	_sprite.shaded = true
	_sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_sprite.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	_sprite.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_sprite.pixel_size = 0.041406 if is_elite else 0.0375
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
	_sprite_base_scale = _sprite.scale
	_sprite_squash = Vector3.ONE
	_visual_root.add_child(_sprite)

	# 脚底贴地接触柔影（复用汤和同款柔影材质，y = 0.03 防与甲板 Z-fighting）
	_contact_shadow = MeshInstance3D.new()
	_contact_shadow.name = "ContactShadow"
	var shadow_plane := PlaneMesh.new()
	shadow_plane.size = Vector2(1.12, 0.80) if is_elite else Vector2(0.96, 0.68)
	_contact_shadow.mesh = shadow_plane
	_contact_shadow.material_override = load("res://assets/materials/pixel_actor_shadow.tres")
	_contact_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_contact_shadow.position = Vector3(0.0, 0.03, 0.0)
	add_child(_contact_shadow)

	_facing_world = Vector3(0.0, 0.0, 1.0)
	_dir_index = 0
	_play_sprite_action("idle", true)

	_hp_bar_root = Node3D.new()
	_hp_bar_root.name = "HpBarRoot"
	_hp_bar_root.position = Vector3(0.0, 2.28 if is_elite else 1.95, 0.0)
	add_child(_hp_bar_root)

	_info_label = Label3D.new()
	_info_label.name = "InfoLabel"
	_info_label.position = Vector3(0.0, 2.56 if is_elite else 2.22, 0.0)
	_info_label.font_size = 30
	_info_label.outline_size = 8
	_info_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_info_label.no_depth_test = true
	add_child(_info_label)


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


func _apply_sprite_squash(target_squash: Vector3) -> void:
	_sprite_squash = target_squash
	if _sprite != null:
		_sprite.scale = _sprite_base_scale * _sprite_squash


func _apply_hurt_flash(ratio: float) -> void:
	if _sprite_mat == null:
		return
	if ratio > 0.001:
		_sprite_mat.set_shader_parameter("flash_color", Color(1.0, 0.96, 0.92, 1.0))
		_sprite_mat.set_shader_parameter("flash_strength", 0.85 * clampf(ratio, 0.0, 1.0))
	else:
		_sprite_mat.set_shader_parameter("flash_strength", 0.0)


func _set_hit_flash(active: bool) -> void:
	if active:
		_hurt_flash_timer = HURT_FLASH_DURATION
		_apply_hurt_flash(1.0)
	elif _hurt_flash_timer <= 0.0:
		_apply_hurt_flash(0.0)


func _update_sprite_animation(delta: float) -> void:
	if _sprite == null:
		return
	var squash_t := 1.0 - exp(-15.0 * delta)
	_sprite_squash = _sprite_squash.lerp(Vector3.ONE, squash_t)
	if _sprite_squash.distance_squared_to(Vector3.ONE) < 0.000004:
		_sprite_squash = Vector3.ONE
	_sprite.scale = _sprite_base_scale * _sprite_squash

	if _attack_anim_timer > 0.0:
		_attack_anim_timer = maxf(_attack_anim_timer - delta, 0.0)
	if _contact_shadow != null:
		_contact_shadow.visible = (_state == "alive" and not _is_jumping)

	var desired_act := "idle"
	if _state == "dead" or _state == "dying_slide":
		desired_act = "death"
	elif _state == "launched_dead":
		desired_act = "hurt"
		_launch_spin_timer += delta
		if _launch_spin_timer >= 0.045:
			_launch_spin_timer = 0.0
			_dir_index = (_dir_index + 1) % 8
			_apply_sprite_frame_coords()
	elif _stun_timer > 0.0 or _flash_timer > 0.0:
		desired_act = "hurt"
	elif _windup_active or _attack_anim_timer > 0.0:
		desired_act = "attack"
	elif _is_jumping and _action_specs.has("jump"):
		desired_act = "jump"
	elif is_instance_valid(_driving_boat) and (_driving_boat.is_busy() or _driving_boat.has_motion_this_frame() or _driving_boat.pending_gate_entry):
		desired_act = "row"
		var bf := Vector3(float(_driving_boat.facing.x), 0.0, float(_driving_boat.facing.y))
		if bf.length_squared() > 0.01:
			_face_dir(bf)
	elif _moved_this_frame:
		desired_act = "walk"
	else:
		desired_act = "idle"

	if desired_act != _anim_action:
		_play_sprite_action(desired_act, true)

	if _state != "launched_dead":
		_update_dir_index_from_facing()

	# 出刀前摇阶段定格于举刀第 0 帧蓄力，出刃瞬间再流畅挥出后续帧
	if _windup_active and _anim_action == "attack":
		_anim_frame = 0
		_anim_timer = 0.0
		_apply_sprite_frame_coords()
		return

	var spec: Dictionary = _action_specs.get(_anim_action, {})
	var cols := maxi(int(spec.get("cols", 1)), 1)
	var fps := maxf(float(spec.get("fps", 8.0)), 1.0)
	var loop := bool(spec.get("loop", true))
	if cols > 1:
		_anim_timer += delta
		var step := 1.0 / fps
		while _anim_timer >= step:
			_anim_timer -= step
			if loop:
				_anim_frame = (_anim_frame + 1) % cols
			else:
				_anim_frame = mini(_anim_frame + 1, cols - 1)
		_apply_sprite_frame_coords()


func _build_vfx_and_audio() -> void:
	## 延迟懒创建：常规敌兵出生不预创建 110 粒子烟雾与 3D 音频节点，仅在触发完美飞踢窜天猴斩杀时按需生成，极大降低刷兵卡顿与显存占用！
	pass


func _ensure_launched_vfx_and_audio() -> void:
	if _smoke_emitter == null or not is_instance_valid(_smoke_emitter):
		_smoke_emitter = CombatVFXFactory.create_smoke_trail_emitter()
		add_child(_smoke_emitter)
		_smoke_emitter.position = Vector3(0.0, 0.55, 0.0)

	if _rocket_player_3d == null or not is_instance_valid(_rocket_player_3d):
		_rocket_player_3d = AudioStreamPlayer3D.new()
		_rocket_player_3d.name = "RocketWhistle3D"
		_rocket_player_3d.position = Vector3(0.0, 0.65, 0.0)
		_rocket_player_3d.bus = &"Impact" if AudioServer.get_bus_index("Impact") >= 0 else &"Master"
		_rocket_player_3d.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		_rocket_player_3d.unit_size = 13.5
		_rocket_player_3d.max_distance = 68.0
		_rocket_player_3d.max_db = 4.0
		_rocket_player_3d.panning_strength = 1.25
		_rocket_player_3d.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP
		add_child(_rocket_player_3d)


func _build_segmented_hp_bar() -> void:
	if not _hp_bar_root:
		return
	for c in _hp_bar_root.get_children():
		c.queue_free()
	_pip_meshes.clear()

	var pip_w := 0.165
	var pip_h := 0.095
	var gap := 0.042
	var pad_x := 0.055
	var pad_y := 0.045
	var total_w := float(max_hp) * pip_w + float(maxi(max_hp - 1, 0)) * gap

	var bg_key := "elite" if is_elite else "norm"
	if not _shared_hp_bg_mats.has(bg_key):
		var bg_mat := StandardMaterial3D.new()
		bg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bg_mat.albedo_color = Color(0.24, 0.18, 0.08, 0.94) if is_elite else Color(0.06, 0.07, 0.09, 0.90)
		bg_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bg_mat.no_depth_test = true
		bg_mat.render_priority = 8
		_shared_hp_bg_mats[bg_key] = bg_mat

	var bg_mesh := QuadMesh.new()
	bg_mesh.size = Vector2(total_w + pad_x * 2.0, pip_h + pad_y * 2.0)
	bg_mesh.material = _shared_hp_bg_mats[bg_key] as StandardMaterial3D
	var bg_node := MeshInstance3D.new()
	bg_node.mesh = bg_mesh
	bg_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_hp_bar_root.add_child(bg_node)

	var full_key := "boatman" if role == EnemyRole.BOATMAN else ("elite" if is_elite else "norm")
	if not _shared_hp_pip_full_mats.has(full_key):
		var fm := StandardMaterial3D.new()
		fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		if role == EnemyRole.BOATMAN:
			fm.albedo_color = Color(0.72, 0.42, 0.98, 1.0)
		elif is_elite:
			fm.albedo_color = Color(0.98, 0.62, 0.16, 1.0)
		else:
			fm.albedo_color = Color(0.94, 0.22, 0.18, 1.0)
		fm.no_depth_test = true
		fm.render_priority = 9
		_shared_hp_pip_full_mats[full_key] = fm
	_mat_pip_full = _shared_hp_pip_full_mats[full_key] as StandardMaterial3D

	if _shared_hp_pip_empty_mat == null:
		var em := StandardMaterial3D.new()
		em.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		em.albedo_color = Color(0.22, 0.23, 0.26, 0.85)
		em.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		em.no_depth_test = true
		em.render_priority = 9
		_shared_hp_pip_empty_mat = em
	_mat_pip_empty = _shared_hp_pip_empty_mat

	if _shared_hp_pip_mesh == null:
		var pm := QuadMesh.new()
		pm.size = Vector2(pip_w, pip_h)
		_shared_hp_pip_mesh = pm

	var start_x := -total_w * 0.5 + pip_w * 0.5
	for i in range(max_hp):
		var pm := _shared_hp_pip_mesh
		var mi := MeshInstance3D.new()
		mi.mesh = pm
		mi.material_override = _mat_pip_full
		mi.position = Vector3(start_x + float(i) * (pip_w + gap), 0.0, 0.008)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_hp_bar_root.add_child(mi)
		_pip_meshes.append(mi)


func _build_debug_hitbox_ring() -> void:
	var imm := ImmediateMesh.new()
	var r := get_hit_radius()
	var segs := 24
	imm.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for i in range(segs + 1):
		var a := float(i) / float(segs) * TAU
		imm.surface_add_vertex(Vector3(cos(a) * r, 0.06, sin(a) * r))
	imm.surface_end()

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.88, 0.18, 0.95)
	mat.no_depth_test = true
	mat.render_priority = 10

	_debug_ring_node = MeshInstance3D.new()
	_debug_ring_node.mesh = imm
	_debug_ring_node.material_override = mat
	_debug_ring_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_debug_ring_node)
	_update_debug_ring_visibility()


func set_hitbox_debug(enabled: bool) -> void:
	show_hitbox_debug = enabled


func _update_debug_ring_visibility() -> void:
	if _debug_ring_node:
		_debug_ring_node.visible = show_hitbox_debug and (_state == "alive")


# ─── 与 pixel_actor_8dir.gd 100% 兼容的战斗受击接口 ───

func is_alive_target() -> bool:
	return _state == "alive"


func get_hit_radius() -> float:
	return hit_radius * (1.18 if is_elite else 1.0)


func apply_player_hit(
	damage: int,
	knock_dir: Vector3,
	base_knockback_dist_m: float,
	is_kick: bool = false,
	is_perfect_kick: bool = false,
	from_shockwave: bool = false
) -> Dictionary:
	return apply_combat_hit(damage, knock_dir, base_knockback_dist_m, is_kick, is_perfect_kick, from_shockwave)


func apply_combat_hit(
	damage: int,
	knock_dir: Vector3,
	base_knockback_dist_m: float,
	is_kick: bool = false,
	is_perfect_kick: bool = false,
	from_shockwave: bool = false
) -> Dictionary:
	# 2026-12-01 新规则：攀爬大船梯子期间无敌
	if _state != "alive" or _climbing_ladder:
		return {"hit": false}

	var dir := Vector3(knock_dir.x, 0.0, knock_dir.z)
	if dir.length_squared() < 0.001:
		dir = Vector3(0.0, 0.0, -1.0)
	dir = dir.normalized()

	var effective_damage: int = maxi(damage, 0)
	var elite_half: bool = is_elite and not (is_perfect_kick and (_hp - effective_damage) <= 0)
	var target_dist_m: float = base_knockback_dist_m * (0.5 if elite_half else 1.0)

	_hp = maxi(_hp - effective_damage, 0)
	var killed := (_hp <= 0)
	var is_kill_kick := killed and is_perfect_kick
	var hit_world := global_position + Vector3(0.0, 0.68, 0.0)
	var parent := get_parent() if get_parent() else self

	_cancel_attack_windup()
	_clear_evacuation_state()
	_is_jumping = false
	_knockback_allow_fall_off = is_kick or from_shockwave
	if _knockback_allow_fall_off:
		_fell_by_support_loss = false
		_fell_from_moved_or_ally_boat = false
	_stun_timer = maxf(_stun_timer, 0.35 if is_perfect_kick else 0.22)
	_flash_timer = 0.14
	_set_hit_flash(true)
	_apply_sprite_squash(Vector3(1.12, 0.88, 1.0))

	var is_elite_unbroken := is_elite and not is_perfect_kick and not from_shockwave and not killed
	if is_kill_kick:
		_spawn_floating_tag("斩杀飞踢!!", Color(1.0, 0.26, 0.16, 1.0))
		if is_elite:
			CombatVFXFactory.spawn_floating_text(parent, global_position + Vector3(0.0, 1.78, 0.0), "破防！", Color(1.0, 0.88, 0.26, 1.0), 0.96)
	elif is_perfect_kick:
		if is_elite:
			CombatVFXFactory.spawn_floating_text(parent, global_position + Vector3(0.0, 2.15, 0.0), "破防！", Color(1.0, 0.88, 0.26, 1.0), 1.08)
		else:
			_spawn_floating_tag("完美飞踢 -2", Color(1.0, 0.86, 0.22, 1.0))
	elif is_elite_unbroken:
		if _armor_block_tag_cd <= 0.0:
			_armor_block_tag_cd = 0.70
			CombatVFXFactory.spawn_floating_text(parent, global_position + Vector3(0.0, 2.08, 0.0), "格挡", Color(0.96, 0.88, 0.56, 1.0), 0.88)
	elif from_shockwave:
		_spawn_floating_tag("冲击波震退!", Color(0.95, 0.96, 1.0, 1.0))

	if is_kill_kick:
		CombatVFXFactory.spawn_hit_burst(parent, hit_world, dir, "kill_combo")
	elif is_perfect_kick:
		CombatVFXFactory.spawn_hit_burst(parent, hit_world, dir, "perfect_kick")
	elif is_elite_unbroken or (is_elite and is_kick and not is_perfect_kick):
		CombatVFXFactory.spawn_hit_burst(parent, hit_world, dir, "armor_spark")
	else:
		CombatVFXFactory.spawn_hit_burst(parent, hit_world, dir, "blood")

	if is_kill_kick:
		_state = "launched_dead"
		_state_timer = 0.0
		_bounce_count = 0
		_launch_landed_settle = 0.0
		_rocket_puff_timer = 0.0
		_vel = dir * 19.5 + Vector3(0.0, 12.2, 0.0)
		_release_driving_boat(role == EnemyRole.BOATMAN)
		_ensure_launched_vfx_and_audio()
		if _smoke_emitter:
			_smoke_emitter.emitting = true
		_start_rocket_whistle_3d()
		_emit_death_and_drop(false)
	elif killed:
		_state = "dying_slide"
		_state_timer = 0.0
		var v0 := sqrt(2.0 * KNOCKBACK_DECEL * maxf(target_dist_m, 0.1))
		var die_hop := 1.2 if _knockback_allow_fall_off else 0.0
		_vel = dir * v0 + Vector3(0.0, die_hop, 0.0)
		_release_driving_boat(role == EnemyRole.BOATMAN)
		_play_sfx("enemy_defeat", 0.5 if is_elite else 0.0, 0.90 if is_elite else 1.02)
		_emit_death_and_drop(false)
	else:
		var v0 := sqrt(2.0 * KNOCKBACK_DECEL * maxf(target_dist_m, 0.05))
		var hop_y := 0.0
		if _knockback_allow_fall_off:
			hop_y = 2.4 if is_perfect_kick else (0.7 if not elite_half else 0.25)
		_vel = dir * v0 + Vector3(0.0, hop_y, 0.0)
		if from_shockwave:
			_play_sfx("kick_hit_normal", -3.5, 0.88)

	_update_visual_ui()
	return {
		"hit": true,
		"killed": killed,
		"is_kill_kick": is_kill_kick,
		"is_elite": is_elite,
		"hit_pos": hit_world,
	}


func _release_driving_boat(start_takeover_cd: bool) -> void:
	if is_instance_valid(_driving_boat):
		_driving_boat.release_enemy_driver(self, start_takeover_cd)
	_driving_boat = null
	_is_temp_driver = false
	_update_visual_ui()


func _emit_death_and_drop(by_water: bool) -> void:
	if _death_notified:
		return
	_death_notified = true
	var drop_pos := global_position
	if not by_water:
		var drop_chance := balance.elite_potion_drop_chance if is_elite else balance.normal_potion_drop_chance
		if randf() < drop_chance:
			potion_requested.emit(drop_pos, is_elite)
	enemy_died.emit(self, by_water, drop_pos)


# ─── 主循环：平台随动、受击滑行与第 4 类核心策略 AI ───

func _process(delta: float) -> void:
	_orient_hp_bar_to_camera()
	_update_rocket_audio_envelope()
	_update_sprite_animation(delta)


func _physics_process(delta: float) -> void:
	_moved_this_frame = false
	if _flash_timer > 0.0:
		_flash_timer = maxf(_flash_timer - delta, 0.0)
	if _hurt_flash_timer > 0.0:
		_hurt_flash_timer = maxf(_hurt_flash_timer - delta, 0.0)
		var hf_ratio := clampf(_hurt_flash_timer / HURT_FLASH_DURATION, 0.0, 1.0)
		_apply_hurt_flash(hf_ratio)
	if _armor_block_tag_cd > 0.0:
		_armor_block_tag_cd = maxf(_armor_block_tag_cd - delta, 0.0)
	if _last_riding_boat_timer > 0.0:
		_last_riding_boat_timer = maxf(_last_riding_boat_timer - delta, 0.0)

	if _state == "dead":
		return
	if _state == "launched_dead":
		_step_launched_dead(delta)
		return
	if _state == "dying_slide":
		_step_dying_slide(delta)
		return

	if _attack_cd > 0.0:
		_attack_cd = maxf(_attack_cd - delta, 0.0)
	if _jump_cd > 0.0:
		_jump_cd = maxf(_jump_cd - delta, 0.0)
	if _row_cd > 0.0:
		_row_cd = maxf(_row_cd - delta, 0.0)
	if _siege_cd > 0.0:
		_siege_cd = maxf(_siege_cd - delta, 0.0)
	if _stun_timer > 0.0:
		_stun_timer = maxf(_stun_timer - delta, 0.0)
	if _path_refresh_timer > 0.0:
		_path_refresh_timer = maxf(_path_refresh_timer - delta, 0.0)
	if _south_path_refresh_timer > 0.0:
		_south_path_refresh_timer = maxf(_south_path_refresh_timer - delta, 0.0)
	if _boatman_spawn_grace > 0.0:
		_boatman_spawn_grace = maxf(_boatman_spawn_grace - delta, 0.0)
	if _capture_cd > 0.0:
		_capture_cd = maxf(_capture_cd - delta, 0.0)
	if _evac_check_cd > 0.0:
		_evac_check_cd = maxf(_evac_check_cd - delta, 0.0)

	# 0. 帧首显式平台参考系随动
	if not _is_jumping and not _climbing_ladder and _vel.length_squared() <= 0.002:
		_apply_riding_boat_follow()

	# 0.5 梯子攀爬进行中（全程无敌、不可取消；下梯中途落脚点被移走或沉没则直接落水！）
	if _climbing_ladder:
		_step_ladder_climb(delta)
		return

	# 1. 受击击退滑行（普通攻击锁边不落水，仅踢击/冲击波解放边界可踢落水）
	if _vel.length_squared() > 0.002:
		if _knockback_allow_fall_off:
			_riding_boat = null
		var surf_y := _sample_support_surface_y(global_position)
		if surf_y < 0.0:
			_riding_boat = null
			_release_driving_boat(role == EnemyRole.BOATMAN)
			_vel.y -= 20.0 * delta
			global_position += _vel * delta
			if _visual_root:
				_visual_root.rotation.z += delta * 9.0
			if global_position.y <= (grid_manager.water_y if grid_manager else 0.0) + 0.12:
				_trigger_water_ko()
			return
		else:
			if not _knockback_allow_fall_off and grid_manager != null:
				var pref_b: Node3D = _riding_boat if is_instance_valid(_riding_boat) else null
				var guarded_v := grid_manager.constrain_grounded_horizontal_velocity(global_position, _vel, delta, 0.26, pref_b)
				_vel.x = guarded_v.x
				_vel.z = guarded_v.z
			var prev_kb_pos := global_position
			_vel.y -= 18.0 * delta
			global_position += _vel * delta
			if global_position.y <= surf_y:
				global_position.y = surf_y
				_vel.y = 0.0
			var h_spd := Vector2(_vel.x, _vel.z).length()
			if h_spd > 0.001:
				var next_spd := maxf(h_spd - KNOCKBACK_DECEL * delta, 0.0)
				var ratio := next_spd / h_spd
				_vel.x *= ratio
				_vel.z *= ratio
			_clamp_to_river_walls(prev_kb_pos)
			if not _knockback_allow_fall_off:
				_refresh_riding_boat_binding()
		return

	# 2. 抛物线跳跃位移（精英跨 1 格空水 / 全敌兵上下大船通用）
	if _is_jumping:
		_jump_elapsed += delta
		var jt := clampf(_jump_elapsed / maxf(_jump_duration, 0.12), 0.0, 1.0)
		var pos := _jump_start.lerp(_jump_end, jt)
		pos.y += sin(jt * PI) * _jump_arc_height
		global_position = pos
		_moved_this_frame = true
		if jt >= 1.0:
			_is_jumping = false
			var land_y := _sample_support_surface_y(global_position)
			if land_y < 0.0:
				_fell_by_support_loss = true
				_fell_from_moved_or_ally_boat = true
				_trigger_water_ko()
				return
			global_position.y = land_y
			_apply_sprite_squash(Vector3(1.13, 0.87, 1.0))
			_refresh_riding_boat_binding()
			_clear_evacuation_state()
			if role == EnemyRole.BOATMAN and is_instance_valid(_riding_boat) and not _riding_boat.is_sinking and _riding_boat.owner_state == BoatEntity.OwnerState.NEUTRAL:
				_riding_boat.try_auto_takeover_by_enemy_boatman()
			if is_instance_valid(_riding_boat) and _riding_boat.has_method("apply_rocking_impulse"):
				_riding_boat.call("apply_rocking_impulse", global_position, -0.36 if is_elite else -0.26, 1.30 if is_elite else 1.05)
				_play_sfx_at("wood_creak_step", global_position, -2.5 if is_elite else -4.0, 0.88 if is_elite else 0.98)
			_register_riding_boat_load()
		return

	# 3. 脚下支撑检查（脚下船被撤走拆桥 -> 立刻落水淹死）
	var foot_y := _sample_support_surface_y(global_position)
	if foot_y < 0.0:
		_cancel_attack_windup()
		_fell_by_support_loss = true
		var lost_boat: BoatEntity = _riding_boat if is_instance_valid(_riding_boat) else (_last_riding_boat if (_last_riding_boat_timer > 0.0 and is_instance_valid(_last_riding_boat)) else null)
		var moved_or_ally := false
		if is_instance_valid(lost_boat):
			moved_or_ally = lost_boat.is_busy() or lost_boat.has_motion_this_frame() or lost_boat.is_sinking or lost_boat.owner_state == BoatEntity.OwnerState.ALLY or lost_boat.owner_state == BoatEntity.OwnerState.TANGHE_TEMP
		elif _last_riding_boat_timer > 0.0:
			moved_or_ally = true
		_fell_from_moved_or_ally_boat = moved_or_ally
		_release_driving_boat(role == EnemyRole.BOATMAN)
		_vel = Vector3(0.0, -1.5, 0.0)
		return
	_fell_by_support_loss = false
	_fell_from_moved_or_ally_boat = false
	global_position.y = lerpf(global_position.y, foot_y, clampf(delta * 16.0, 0.0, 1.0))

	# 4. 底线突破检查：站在船上时交由整艘船完整穿过警戒线后统一结算移除；仅无船徒步越线时做兜底（精英=2，其余敌人=1）
	var on_any_boat := is_instance_valid(_riding_boat) or (grid_manager != null and grid_manager.find_boat_supporting_world_pos(global_position, 0.15) != null)
	if not on_any_boat and grid_manager and global_position.z >= grid_manager.defense_line_z - 0.15:
		var cost := balance.elite_breach_cost if is_elite else balance.normal_breach_cost
		_release_driving_boat(false)
		_state = "dead"
		if cost > 0:
			enemy_breached_defense.emit(self, cost)
		queue_free()
		return

	if _stun_timer > 0.0:
		_refresh_riding_boat_binding()
		_register_riding_boat_load()
		return

	# 4.5 沉船自动撤离检测与执行（敌方 BOATMAN 站在未过半沉的沉船上时自动规划撤离路线）
	if grid_manager != null and role == EnemyRole.BOATMAN and not _is_evacuating and _evac_check_cd <= 0.0:
		var cur_evac_boat := _riding_boat if is_instance_valid(_riding_boat) else (grid_manager.find_boat_supporting_world_pos(global_position, 0.08) as BoatEntity)
		if cur_evac_boat != null and cur_evac_boat.is_sinking and not cur_evac_boat.is_sinking_past_walkable:
			if not evacuate_from_sinking_boat(cur_evac_boat):
				_evac_check_cd = 0.25

	if _is_evacuating:
		_step_sinking_evacuation(delta)
	else:
		# 5. 第 4 类核心策略 AI（按船手 / 武士职责精确执行）
		_run_role_ai(delta)

	# 6. 帧尾刷新脚下船只绑定（若离开所驾驶的船则同步释放驾驶权）
	_refresh_riding_boat_binding()
	_register_riding_boat_load()
	if is_instance_valid(_driving_boat) and _riding_boat != _driving_boat:
		_release_driving_boat(role == EnemyRole.BOATMAN)


func _run_role_ai(delta: float) -> void:
	if grid_manager == null:
		return
	var cur_boat := _riding_boat if is_instance_valid(_riding_boat) else (grid_manager.find_boat_supporting_world_pos(global_position, 0.08) as BoatEntity)

	# 5.0 补位掌舵手步行至舵位（优先级高于其他 AI）
	if _replacing_helm_boat != null:
		_step_helm_replacement(delta)
		return

	# 5.05 船手转化检测（2026-12-01 新规则，大小船统一）：船上无敌方武士且玩家 1 站上该船时，船手转为 1 血弱武士（不回退）
	if role == EnemyRole.BOATMAN:
		if _check_boatman_isolation_convert(cur_boat):
			return

	# 5.2 检查玩家 1 状态与距离阈值（取消冻结早退：未追击时改为持续慢速向南推进）
	var tanghe_alive := is_instance_valid(tanghe_ref) and (not tanghe_ref.has_method("is_dead") or not bool(tanghe_ref.call("is_dead")))
	var diff_t := (tanghe_ref.global_position - global_position) if tanghe_alive else Vector3.ZERO
	var flat_dist := Vector2(diff_t.x, diff_t.z).length() if tanghe_alive else INF
	var max_engage := balance.enemy_engage_max_distance if balance else 24.0
	var in_engage_range := tanghe_alive and (flat_dist <= max_engage)
	_stopped_too_far = false
	_is_pursuing_tanghe = false

	# 5.25 正在执行出刀前摇预警（每次攻击仅触发一次闪光+声效，前摇结束结算真实挥刀判定）
	if _windup_active:
		_step_attack_windup(delta)
		return

	# 5.3 顺手攻击贴身跑路的我方船手（仅武士可攻击，船手始终不攻击）
	var atk_range := balance.enemy_attack_range if balance else 1.25
	var near_crew := _find_nearest_crew(atk_range + 0.25)
	if near_crew != null and is_samurai_role() and absf(near_crew.global_position.y - global_position.y) <= 0.35:
		_face_dir(Vector3(near_crew.global_position.x - global_position.x, 0.0, near_crew.global_position.z - global_position.z))
		if _attack_cd <= 0.0:
			_start_attack_windup("crew", near_crew)
		return

	# 5.4 玩家 1 就在近战攻击范围内 -> 仅武士发起攻击（不忽略大船高度差：需下梯子攻击！）
	if is_samurai_role() and tanghe_alive and flat_dist <= atk_range and absf(diff_t.y) <= 0.35:
		_is_pursuing_tanghe = true
		if _is_temp_driver:
			_release_driving_boat(false)
		_face_dir(Vector3(diff_t.x, 0.0, diff_t.z))
		if _attack_cd <= 0.0:
			_start_attack_windup("tanghe", null)
		return

	# 5.5 分角色执行策略
	var target_world := tanghe_ref.global_position if tanghe_alive else global_position
	if role == EnemyRole.BOATMAN:
		_run_boatman_ai(delta, cur_boat, in_engage_range)
	else:
		_run_samurai_ai(delta, cur_boat, target_world, in_engage_range)


func _cancel_attack_windup() -> void:
	_windup_active = false
	_windup_timer = 0.0
	_windup_target_type = ""
	_windup_target_crew = null


func _start_attack_windup(target_type: String, crew_target: CrewUnit = null) -> void:
	if _windup_active or _state != "alive":
		return
	_windup_active = true
	_windup_timer = 0.27 if is_elite else 0.23
	_windup_target_type = target_type
	_windup_target_crew = crew_target
	_play_sprite_action("attack", true)
	_apply_sprite_squash(Vector3(1.06, 0.94, 1.0))

	var parent := get_parent() if get_parent() else self
	var gleam_pos := global_position + _facing_world * 0.36 + Vector3(0.0, 1.48 if is_elite else 1.30, 0.0)
	var gleam_col := Color(1.0, 0.62, 0.16, 1.0) if is_elite else Color(1.0, 0.24, 0.20, 1.0)
	CombatVFXFactory.spawn_telegraph_gleam(parent, gleam_pos, gleam_col, _windup_timer)
	_play_sfx_at("enemy_telegraph", global_position, -2.0 if is_elite else -3.5, 0.92 if is_elite else 1.05)


func _step_attack_windup(delta: float) -> void:
	if _windup_target_type == "crew" and is_instance_valid(_windup_target_crew) and _windup_target_crew.is_alive():
		_face_dir(Vector3(_windup_target_crew.global_position.x - global_position.x, 0.0, _windup_target_crew.global_position.z - global_position.z))
	elif is_instance_valid(tanghe_ref):
		_face_dir(Vector3(tanghe_ref.global_position.x - global_position.x, 0.0, tanghe_ref.global_position.z - global_position.z))

	_windup_timer -= delta
	if _windup_timer > 0.0:
		return

	var t_type := _windup_target_type
	var t_crew := _windup_target_crew
	_cancel_attack_windup()

	var base_iv := balance.elite_enemy_attack_interval if is_elite else balance.normal_enemy_attack_interval
	_attack_cd = base_iv * (1.25 if _is_converted_boatman else 1.0)
	_attack_anim_timer = 0.38
	_play_sprite_action("attack", true)
	_apply_sprite_squash(Vector3(1.09, 0.93, 1.0))

	var atk_range := balance.enemy_attack_range if balance else 1.25
	var dmg := balance.elite_enemy_damage if is_elite else balance.normal_enemy_damage

	if t_type == "crew":
		var hit_crew: CrewUnit = null
		if is_instance_valid(t_crew) and t_crew.is_alive():
			var d_c := Vector2(t_crew.global_position.x - global_position.x, t_crew.global_position.z - global_position.z).length()
			if d_c <= atk_range + 0.55 and absf(t_crew.global_position.y - global_position.y) <= 0.45:
				hit_crew = t_crew
		if hit_crew == null:
			var fallback_crew := _find_nearest_crew(atk_range + 0.45)
			if fallback_crew != null and absf(fallback_crew.global_position.y - global_position.y) <= 0.45:
				hit_crew = fallback_crew
		if hit_crew != null:
			hit_crew.apply_enemy_damage(dmg)
		_play_sfx("sword_swing", -4.0)
		return

	# 默认结算对玩家 1 的近战挥斩
	var tanghe_alive := is_instance_valid(tanghe_ref) and (not tanghe_ref.has_method("is_dead") or not bool(tanghe_ref.call("is_dead")))
	if tanghe_alive:
		var diff_t := tanghe_ref.global_position - global_position
		var flat_dist := Vector2(diff_t.x, diff_t.z).length()
		if flat_dist <= atk_range + 0.38 and absf(diff_t.y) <= 0.45:
			var kdir := Vector3(diff_t.x, 0.0, diff_t.z)
			kdir = kdir.normalized() if kdir.length_squared() > 0.001 else _facing_world
			enemy_hit_tanghe.emit(self, dmg, kdir)
	var splash_crew := _find_nearest_crew(atk_range + 0.35)
	if splash_crew != null and absf(splash_crew.global_position.y - global_position.y) <= 0.45:
		splash_crew.apply_enemy_damage(dmg)
	_play_sfx("sword_swing", -2.5)


func _step_helm_replacement(delta: float) -> void:
	if not is_instance_valid(_replacing_helm_boat) or _replacing_helm_boat.is_sinking:
		_replacing_helm_boat = null
		return
	var helm_pos := _replacing_helm_boat.get_helm_world_pos()
	var diff := Vector3(helm_pos.x - global_position.x, 0.0, helm_pos.z - global_position.z)
	var dist := diff.length()
	if dist <= 0.45:
		global_position.x = helm_pos.x
		global_position.z = helm_pos.z
		global_position.y = _replacing_helm_boat.get_current_deck_y()
		if _replacing_helm_boat.assign_enemy_driver(self, false):
			_driving_boat = _replacing_helm_boat
			_is_temp_driver = false
		_replacing_helm_boat.enemy_helmsman_replacing = false
		_replacing_helm_boat._refresh_status_visuals()
		_replacing_helm_boat = null
		_spawn_floating_tag("补位掌舵!", Color(0.84, 0.66, 1.0))
		return
	var dir := diff / dist
	_face_dir(dir)
	var spd := (balance.normal_enemy_speed if balance else 2.15) * 0.95
	global_position.x += dir.x * spd * delta
	global_position.z += dir.z * spd * delta
	global_position.y = _replacing_helm_boat.get_current_deck_y()
	_moved_this_frame = true


func _start_parabolic_jump_to(dest_world: Vector3, dur: float = 0.40, arc_h: float = 1.05, tag: String = "") -> void:
	## 通用抛物线位移跳跃（不依赖额外动画：精英播放 jump，普通敌兵沿用现有奔跑/动作帧直接做抛物线位置插值）
	_cancel_attack_windup()
	var launch_boat: BoatEntity = _riding_boat if is_instance_valid(_riding_boat) else (grid_manager.find_boat_supporting_world_pos(global_position, 0.12) as BoatEntity if grid_manager else null)
	if is_instance_valid(launch_boat) and launch_boat.has_method("apply_rocking_impulse"):
		launch_boat.call("apply_rocking_impulse", global_position, -0.22 if is_elite else -0.16, 1.15 if is_elite else 0.90)
		_play_sfx_at("wood_creak_step", global_position, -4.0 if is_elite else -5.5, 0.90 if is_elite else 1.04)
	_is_jumping = true
	_riding_boat = null
	_jump_start = global_position
	_jump_end = dest_world
	_jump_elapsed = 0.0
	_jump_duration = dur
	_jump_arc_height = arc_h
	_apply_sprite_squash(Vector3(0.90, 1.13, 1.0))
	_face_dir(Vector3(dest_world.x - global_position.x, 0.0, dest_world.z - global_position.z))
	if tag != "":
		_spawn_floating_tag(tag, Color(1.0, 0.80, 0.25))


func _compute_big_ship_jump_landing(wp_cell: Vector2i, wp_boat: BoatEntity) -> Vector3:
	var land_y := grid_manager.get_walkable_surface_y(wp_cell)
	if wp_boat != null and is_instance_valid(wp_boat):
		land_y = wp_boat.get_current_deck_y()
	var land_pos := grid_manager.grid_to_world(wp_cell, land_y)
	if wp_boat != null and is_instance_valid(wp_boat):
		# 向目标船中心微收 0.35 m，确保落点严格位于大船/小船真实船壳轮廓内部
		var to_center := Vector3(wp_boat.global_position.x - land_pos.x, 0.0, wp_boat.global_position.z - land_pos.z)
		if to_center.length() > 0.45:
			land_pos += to_center.normalized() * 0.35
		land_pos.y = wp_boat.get_current_deck_y()
	return land_pos


func _step_ladder_climb(_delta: float) -> void:
	_climbing_ladder = false
	_climb_boat = null


func _try_start_ladder_climb(_big_ship: BoatEntity, _side: int, _ascending: bool) -> bool:
	return false


func _check_boatman_isolation_convert(_cur_boat: BoatEntity) -> bool:
	## 2026-12-02 冻结测试：停用所有敌方船手转变为弱武士的设计，简化玩法
	return false


func _hold_helm_position(delta: float, cur_boat: BoatEntity) -> void:
	## 普通小船掌舵手（专职船手或临时代驾武士）固定站定在船头小旗子处的掌舵位
	if cur_boat == null or cur_boat.is_big_ship or cur_boat.is_sinking:
		return
	var helm_p := cur_boat.get_helm_world_pos()
	var diff := Vector3(helm_p.x - global_position.x, 0.0, helm_p.z - global_position.z)
	var dist := diff.length()
	if dist > 0.16:
		var spd := (balance.normal_enemy_speed if balance else 2.15) * 1.15
		var step_len := minf(dist, spd * delta)
		var dir := diff / dist
		_face_dir(dir)
		global_position.x += dir.x * step_len
		global_position.z += dir.z * step_len
		_moved_this_frame = true


func evacuate_from_sinking_boat(sinking_boat: BoatEntity) -> bool:
	## 敌船沉没时规划撤离路径：跨越沉船自身占格走向出口边缘，再抛物线跳上非沉没邻船或青石长廊
	if role != EnemyRole.BOATMAN:
		return false
	if _state != "alive" or grid_manager == null or sinking_boat == null or not is_instance_valid(sinking_boat):
		return false
	if sinking_boat.is_sinking_past_walkable:
		return false
	if _is_evacuating and _evac_sinking_boat == sinking_boat:
		return true

	if _driving_boat == sinking_boat:
		_release_driving_boat(false)
	if _replacing_helm_boat == sinking_boat:
		_replacing_helm_boat = null
	_cancel_attack_windup()

	var plan: Dictionary = grid_manager.find_sinking_evacuation_path(global_position, sinking_boat)
	if not bool(plan.get("found", false)):
		return false

	_is_evacuating = true
	_evac_sinking_boat = sinking_boat
	_evac_target_boat = plan.get("target_boat", null) as BoatEntity
	_evac_exit_world = plan.get("exit_world", global_position) as Vector3
	_evac_landing_world = plan.get("landing_world", global_position) as Vector3
	_evac_waypoints.clear()
	for wp in plan.get("waypoints", []):
		_evac_waypoints.append(wp as Vector3)
	_evac_wp_idx = 0
	_spawn_floating_tag("弃船撤离!", Color(1.0, 0.78, 0.30))
	return true


func _clear_evacuation_state() -> void:
	_is_evacuating = false
	_evac_sinking_boat = null
	_evac_target_boat = null
	_evac_waypoints.clear()
	_evac_wp_idx = 0
	_evac_exit_world = Vector3.ZERO
	_evac_landing_world = Vector3.ZERO


func _verify_evac_landing_world() -> bool:
	if grid_manager == null:
		return false
	if _evac_target_boat != null:
		if not is_instance_valid(_evac_target_boat) or _evac_target_boat.is_sinking or _evac_target_boat.is_sinking_past_walkable:
			return false
		_evac_landing_world.y = _evac_target_boat.get_current_deck_y()
		var q_b := grid_manager.query_walkable_surface(_evac_landing_world, 0.05, _evac_target_boat)
		if not bool(q_b.get("supported", false)) or q_b.get("boat", null) != _evac_target_boat:
			return false
		_evac_landing_world.y = float(q_b.get("surface_y", _evac_landing_world.y))
		return true
	var q_bank := grid_manager.query_walkable_surface(_evac_landing_world, 0.05, null)
	if not bool(q_bank.get("supported", false)) or q_bank.get("boat", null) != null:
		return false
	_evac_landing_world.y = float(q_bank.get("surface_y", grid_manager.corridor_y))
	return true


func _step_sinking_evacuation(delta: float) -> void:
	if grid_manager == null or not is_instance_valid(_evac_sinking_boat) or _evac_sinking_boat.is_sinking_past_walkable:
		_clear_evacuation_state()
		return
	if is_instance_valid(_riding_boat) and _riding_boat != _evac_sinking_boat and not _riding_boat.is_sinking:
		_clear_evacuation_state()
		return

	var sink_y := _evac_sinking_boat.get_current_deck_y()
	while _evac_wp_idx < _evac_waypoints.size():
		var cur_wp := _evac_waypoints[_evac_wp_idx]
		if Vector2(cur_wp.x - global_position.x, cur_wp.z - global_position.z).length() <= 0.44:
			_evac_wp_idx += 1
		else:
			break

	var d_exit := Vector2(_evac_exit_world.x - global_position.x, _evac_exit_world.z - global_position.z).length()
	if _evac_wp_idx >= _evac_waypoints.size() or d_exit <= 0.48:
		if not _verify_evac_landing_world():
			var replan: Dictionary = grid_manager.find_sinking_evacuation_path(global_position, _evac_sinking_boat)
			if bool(replan.get("found", false)):
				_evac_target_boat = replan.get("target_boat", null) as BoatEntity
				_evac_exit_world = replan.get("exit_world", global_position) as Vector3
				_evac_landing_world = replan.get("landing_world", global_position) as Vector3
				_evac_waypoints.clear()
				for wp in replan.get("waypoints", []):
					_evac_waypoints.append(wp as Vector3)
				_evac_wp_idx = 0
				return
			_clear_evacuation_state()
			_evac_check_cd = 0.25
			return
		var jump_dest := _evac_landing_world
		_clear_evacuation_state()
		_start_parabolic_jump_to(jump_dest, 0.36, 0.72, "撤离!")
		return

	var target_wp := _evac_waypoints[_evac_wp_idx]
	target_wp.y = sink_y
	var move_dir := Vector3(target_wp.x - global_position.x, 0.0, target_wp.z - global_position.z)
	if move_dir.length_squared() <= 0.002:
		return
	move_dir = move_dir.normalized()
	_face_dir(move_dir)

	var base_spd := balance.elite_enemy_speed if is_elite else balance.normal_enemy_speed
	var spd := base_spd * 1.15
	var guarded_vel := grid_manager.constrain_grounded_horizontal_velocity(global_position, move_dir * spd, delta, 0.22, _evac_sinking_boat)
	if guarded_vel.length() > 0.05:
		_moved_this_frame = true
		global_position.x += guarded_vel.x * delta
		global_position.z += guarded_vel.z * delta
		var ny := _sample_support_surface_y(global_position)
		if ny >= 0.0:
			global_position.y = lerpf(global_position.y, ny, clampf(delta * 16.0, 0.0, 1.0))
	elif d_exit <= 1.35:
		if _verify_evac_landing_world():
			var jump_dest := _evac_landing_world
			_clear_evacuation_state()
			_start_parabolic_jump_to(jump_dest, 0.36, 0.72, "撤离!")
		else:
			_clear_evacuation_state()
			_evac_check_cd = 0.25


func _run_boatman_ai(delta: float, cur_boat: BoatEntity, in_engage_range: bool) -> void:
	## 专职敌方船手：
	## - 若在船上且无驾驶员则接管非沉没 ENEMY/NEUTRAL 小船；
	## - 接战距离内尝试为武士拼路靠近玩家 1；
	## - 非追击状态（玩家 1 阵亡或超距）以较慢稳健节奏向南推进；
	## - 徒步在长廊/船群上时优先向最靠南可达格缓慢推进。
	if cur_boat == null:
		if is_instance_valid(_driving_boat):
			_release_driving_boat(true)
		_advance_on_foot_south(delta)
		return
	if cur_boat.is_sinking:
		return

	if _driving_boat != cur_boat:
		var can_take := (not cur_boat.is_big_ship) and (cur_boat.owner_state == BoatEntity.OwnerState.NEUTRAL or cur_boat.owner_state == BoatEntity.OwnerState.ENEMY) and cur_boat.enemy_takeover_cooldown <= 0.0 and not cur_boat.has_active_enemy_driver()
		if can_take and cur_boat.assign_enemy_driver(self, false):
			_driving_boat = cur_boat
			_is_temp_driver = false
			_update_visual_ui()
		else:
			# 大船甲板备用船手留在甲板等待补位掌舵；其余已有驾驶员的小船若非追击则可沿连通格慢推
			if cur_boat.is_big_ship and cur_boat.owner_state == BoatEntity.OwnerState.ENEMY and cur_boat.has_active_enemy_driver():
				return
			if not in_engage_range and not cur_boat.is_big_ship:
				_advance_on_foot_south(delta)
			return

	_hold_helm_position(delta, cur_boat)
	if cur_boat.is_busy() or cur_boat.pending_gate_entry or _row_cd > 0.0:
		return

	if in_engage_range:
		# 若已存在连通玩家 1 的船路，则稳稳把船停住作为桥梁供武士冲锋
		var path := grid_manager.find_walkable_path_between_world(global_position, tanghe_ref.global_position)
		if not path.is_empty():
			_is_pursuing_tanghe = true
			return
		_try_drive_boat_toward_target(cur_boat, tanghe_ref.global_position)
	else:
		_try_drive_boat_south_toward_defense(cur_boat)


func _run_samurai_ai(delta: float, cur_boat: BoatEntity, target_world: Vector3, in_engage_range: bool) -> void:
	## 敌方武士完整策略：
	## 1. 在接战距离内且有连通路线通向玩家 1 -> 优先追击玩家 1；
	## 2. 否则若站在我方船（ALLY）上 -> 走向掌舵船手俘虏；
	## 3. 否则进入非追击态：
	##    - 正在临时代驾且接战距离内 -> 划船靠近玩家 1；接战距离外 -> 慢速向南推进；
	##    - 在无驾驶员中立/俘虏小船 -> 唯一 1 名武士临时代驾；
	##    - 在长廊/连通船群/已有驾驶员船只上 -> 沿最靠南可达格缓慢推进至底线。
	if in_engage_range:
		var tanghe_boat: BoatEntity = grid_manager.find_boat_supporting_world_pos(target_world, 0.12) as BoatEntity
		if cur_boat != null and cur_boat.is_big_ship and tanghe_boat == cur_boat:
			_is_pursuing_tanghe = true
			_follow_direct_on_same_boat(delta, target_world)
			return

		# 定期（或网格变更时）用 A* 查询是否存在连通玩家 1 的步行路线（精英自动将 1 格空水视为可跳跃抵达）
		if _path_refresh_timer <= 0.0:
			_path_refresh_timer = 0.25
			if is_elite:
				_cached_elite_path = grid_manager.find_elite_path_between_world(global_position, target_world)
				_cached_path.clear()
				for step_d in _cached_elite_path:
					_cached_path.append(step_d["cell"] as Vector2i)
			else:
				_cached_elite_path.clear()
				_cached_path = grid_manager.find_walkable_path_between_world(global_position, target_world)
			_cached_path_idx = 1 if _cached_path.size() > 1 else 0

		var has_route := not _cached_path.is_empty()

		# 优先级 1：有连通路线可抵达玩家 1 -> 优先追击玩家 1！
		if has_route:
			_is_pursuing_tanghe = true
			if _is_temp_driver:
				_release_driving_boat(false)
				_spawn_floating_tag("通路! 拔刀追击", Color(1.0, 0.72, 0.30))
			# 1a. 普通与精英统一：寻路下一步需要跳上或跳下大船时，强校验落点真实有船壳/岸台承托后才起跳（严防跳空水自杀！）
			if _cached_path_idx < _cached_path.size():
				var next_cell := _cached_path[_cached_path_idx]
				var next_boat := grid_manager.get_boat_at_cell(next_cell) as BoatEntity
				var cur_is_big := (cur_boat != null and cur_boat.is_big_ship)
				var next_is_big := (next_boat != null and next_boat.is_big_ship)
				if cur_is_big != next_is_big:
					var jump_dest := _compute_big_ship_jump_landing(next_cell, next_boat)
					var q_land := grid_manager.query_walkable_surface(jump_dest, 0.05, next_boat)
					var land_valid := bool(q_land.get("supported", false))
					if next_boat != null and (next_boat.is_sinking or not next_boat.is_world_pos_on_deck(jump_dest, 0.08, false)):
						land_valid = false
					if not land_valid:
						_cached_path.clear()
						_cached_elite_path.clear()
						return
					var d_jump := Vector2(jump_dest.x - global_position.x, jump_dest.z - global_position.z).length()
					if d_jump <= 2.95:
						_start_parabolic_jump_to(jump_dest, 0.42, 1.05, "跳上大船!" if next_is_big else "跳下大船!")
						_cached_path_idx += 1
						return
					var before_p := global_position
					_follow_direct_on_same_boat(delta, jump_dest)
					if d_jump <= 3.60 and global_position.distance_squared_to(before_p) < 0.0001:
						_start_parabolic_jump_to(jump_dest, 0.42, 1.05, "跳上大船!" if next_is_big else "跳下大船!")
						_cached_path_idx += 1
					return
			# 1b. 精英沿带跳跃边的 A* 路径走到跳跃点时自动起跳跨 1 格空水（同样强校验落点有真实承托）
			if is_elite and _jump_cd <= 0.0 and _cached_path_idx < _cached_elite_path.size():
				var wp_info: Dictionary = _cached_elite_path[_cached_path_idx]
				if bool(wp_info.get("is_jump", false)):
					var land_cell: Vector2i = wp_info["cell"]
					var land_y := grid_manager.get_walkable_surface_y(land_cell)
					var jump_dest := grid_manager.grid_to_world(land_cell, land_y)
					if not bool(grid_manager.query_walkable_surface(jump_dest, 0.05).get("supported", false)):
						_cached_path.clear()
						_cached_elite_path.clear()
						return
					_start_parabolic_jump_to(jump_dest, 0.36, 1.15, "跃船!")
					_jump_cd = balance.elite_jump_cooldown if balance else 2.2
					_cached_path_idx += 1
					return
			_follow_route_toward_target(delta, target_world)
			return

	# 优先级 2：无法抵达玩家 1 且站在我方船（ALLY）上 -> 优先走向掌舵船手绑架（带 1.2s 绑架间隔防瞬绑多小人）
	if cur_boat != null and not cur_boat.in_safe_harbor and cur_boat.owner_state == BoatEntity.OwnerState.ALLY:
		var crew_pos := cur_boat.get_captive_world_pos()
		if is_instance_valid(cur_boat.stationed_crew) and cur_boat.stationed_crew is Node3D:
			crew_pos = (cur_boat.stationed_crew as Node3D).global_position
		var d_crew := Vector2(crew_pos.x - global_position.x, crew_pos.z - global_position.z).length()
		if d_crew > 1.05:
			_follow_direct_on_same_boat(delta, crew_pos)
		elif _capture_cd <= 0.0:
			_capture_cd = 1.2
			_attack_anim_timer = 0.35
			_play_sprite_action("attack", true)
			cur_boat.capture_ally_crew()
			_spawn_floating_tag("俘虏船手!", Color(1.0, 0.48, 0.20))
		return

	# 优先级 3：非追击状态 -> 划船（或临时代驾）或徒步向最靠南可达格缓慢推进
	if cur_boat == null:
		_advance_on_foot_south(delta)
		return

	# B1: 自己已经是该船的唯一临时驾驶员 -> 站到船头小旗掌舵位并按是否接战决定划行目标
	if _is_temp_driver and _driving_boat == cur_boat:
		_hold_helm_position(delta, cur_boat)
		if not cur_boat.is_busy() and not cur_boat.pending_gate_entry and _row_cd <= 0.0:
			if in_engage_range:
				_try_drive_boat_toward_target(cur_boat, target_world)
			else:
				_try_drive_boat_south_toward_defense(cur_boat)
		return

	# B2: 在已有驾驶员的船上 -> 若可徒步向南跨船/上岸推进则缓慢南移，否则随船待命
	if cur_boat.has_active_enemy_driver():
		_advance_on_foot_south(delta)
		return

	# B3: 在中立船或我方俘虏船上且尚无敌方驾驶员 -> 申请成为唯一 1 名临时代驾武士
	#     （注意：已放弃控船的孤立转化水手 _is_converted_boatman 不再重新接管船只！）
	if not _is_converted_boatman and cur_boat.can_accept_enemy_temp_driver():
		if cur_boat.assign_enemy_driver(self, true):
			_driving_boat = cur_boat
			_is_temp_driver = true
			_row_cd = 0.45
			_update_visual_ui()
			_spawn_floating_tag("接管掌舵!", Color(1.0, 0.56, 0.24))
			return

	_advance_on_foot_south(delta)


func _follow_direct_on_same_boat(delta: float, dest_world: Vector3) -> void:
	var base_spd := balance.elite_enemy_speed if is_elite else balance.normal_enemy_speed
	var spd := base_spd * (0.78 if _is_converted_boatman else 1.0)
	var move_dir := Vector3(dest_world.x - global_position.x, 0.0, dest_world.z - global_position.z)
	if move_dir.length_squared() <= 0.005:
		return
	move_dir = move_dir.normalized()
	_face_dir(move_dir)
	var pref_b: Node3D = _riding_boat if is_instance_valid(_riding_boat) else null
	var guarded_vel := grid_manager.constrain_grounded_horizontal_velocity(global_position, move_dir * spd, delta, 0.26, pref_b)
	if guarded_vel.length() > 0.05:
		_moved_this_frame = true
		global_position.x += guarded_vel.x * delta
		global_position.z += guarded_vel.z * delta
		var ny := _sample_support_surface_y(global_position)
		if ny >= 0.0:
			global_position.y = lerpf(global_position.y, ny, clampf(delta * 14.0, 0.0, 1.0))


func _follow_route_toward_target(delta: float, target_world: Vector3) -> void:
	## 沿连通 A* 路径在相邻船只之间平滑行走（普通敌人不跳、不走下水，直接平走跨船）
	var base_spd := balance.elite_enemy_speed if is_elite else balance.normal_enemy_speed
	var spd := base_spd * (0.78 if _is_converted_boatman else 1.0)
	var waypoint := target_world
	if _cached_path.size() > 1 and _cached_path_idx < _cached_path.size() - 1:
		var wp_cell := _cached_path[_cached_path_idx]
		var wp_y := grid_manager.get_walkable_surface_y(wp_cell)
		waypoint = grid_manager.grid_to_world(wp_cell, wp_y)
		if Vector2(waypoint.x - global_position.x, waypoint.z - global_position.z).length() <= 0.55:
			_cached_path_idx += 1
			if _cached_path_idx < _cached_path.size() - 1:
				var next_c := _cached_path[_cached_path_idx]
				waypoint = grid_manager.grid_to_world(next_c, grid_manager.get_walkable_surface_y(next_c))
			else:
				waypoint = target_world

	var move_dir := Vector3(waypoint.x - global_position.x, 0.0, waypoint.z - global_position.z)
	if move_dir.length_squared() <= 0.005:
		return
	move_dir = move_dir.normalized()
	_face_dir(move_dir)

	var pref_b: Node3D = _riding_boat if is_instance_valid(_riding_boat) else null
	var guarded_vel := grid_manager.constrain_grounded_horizontal_velocity(global_position, move_dir * spd, delta, 0.26, pref_b)
	if guarded_vel.length() > 0.05:
		_moved_this_frame = true
		global_position.x += guarded_vel.x * delta
		global_position.z += guarded_vel.z * delta
		var ny := _sample_support_surface_y(global_position)
		if ny >= 0.0:
			global_position.y = lerpf(global_position.y, ny, clampf(delta * 14.0, 0.0, 1.0))


# ─── 与玩家 2 逻辑完全一致的划船与双枢轴旋转 AI ───

func _min_manhattan_cells_to_cell(cells: Array[Vector2i], goal_cell: Vector2i) -> int:
	var best := 999999
	for c in cells:
		var d := absi(c.x - goal_cell.x) + absi(c.y - goal_cell.y)
		if d < best:
			best = d
	return best


func _try_drive_boat_toward_target(boat: BoatEntity, target_world: Vector3) -> void:
	if grid_manager == null or boat == null or boat.is_busy():
		return
	var target_cell := grid_manager.world_to_grid(target_world)
	var cur_cells := boat.get_occupied_cells()
	var cur_dist := _min_manhattan_cells_to_cell(cur_cells, target_cell)

	# 1. 优先评估与 P2 完全一致的轴向可滑行目标（单次规划最多 6 格连贯划行，呈现持续划船推进感而非频停急冲）
	var reachable_bows := grid_manager.get_axis_reachable_bows(boat, false)
	var best_bow := Vector2i(-999, -999)
	var best_score := float(cur_dist)

	for rb in reachable_bows:
		var move_steps := absi(rb.x - boat.bow_cell.x) + absi(rb.y - boat.bow_cell.y)
		if move_steps > 6:
			continue
		var cand_cells := BoatEntity.compute_cells_from_pose(rb, boat.facing, boat.boat_length, boat.boat_width)
		var d := _min_manhattan_cells_to_cell(cand_cells, target_cell)
		var score := float(d) + float(move_steps) * 0.02
		# 大船 AI 自动倾向高收益路线（撞己方船加分，撞同阵营船轻微扣分但不严格禁止）
		if boat.is_big_ship:
			var ram_prev := grid_manager.preview_big_ship_sail_ram(boat, rb, false)
			for rsn in ram_prev.get("will_ram_small", []):
				if not is_instance_valid(rsn):
					continue
				var rsb := rsn as BoatEntity
				if rsb != null:
					if rsb.owner_state == BoatEntity.OwnerState.ALLY:
						score -= 2.2
					elif rsb.owner_state == BoatEntity.OwnerState.ENEMY:
						score += 1.4
		if (d < cur_dist or (boat.is_big_ship and score < best_score - 0.8)) and score < best_score:
			best_score = score
			best_bow = rb

	if best_bow != Vector2i(-999, -999):
		if boat.command_sail_to_bow(best_bow, false, false):
			_row_cd = balance.enemy_boat_row_interval if balance else 0.75
			return

	# 2. 若沿当前轴向无法更靠近玩家 1（例如需从纵向转横向朝玩家靠近）-> 评估双枢轴 90° 旋转！
	var best_pivot := BoatEntity.PivotMode.NONE
	var best_rot_steps := 0
	var best_rot_gain := 0.0

	var rot_options := [
		[BoatEntity.PivotMode.BOW, 1],    # 绕船头逆时针 90°
		[BoatEntity.PivotMode.STERN, -1], # 绕船尾顺时针 90°
	]
	for opt in rot_options:
		var pm: int = int(opt[0])
		var st: int = int(opt[1])
		var chk := grid_manager.can_rotate_boat_pose(boat, pm, st, false)
		if not bool(chk.get("ok", false)):
			continue
		var prev: Dictionary = chk["preview"]
		var r_bow: Vector2i = prev["bow_cell"]
		var r_facing: Vector2i = prev["facing"]
		var r_cells: Array[Vector2i] = prev["cells"]
		var r_dist := _min_manhattan_cells_to_cell(r_cells, target_cell)
		# 评估旋转后沿新轴向推进 1..3 格能否显著靠近玩家
		var future_best := r_dist
		for sgn in [1, -1]:
			for step in range(1, 4):
				var tb := r_bow + r_facing * (step * int(sgn))
				var tc := BoatEntity.compute_cells_from_pose(tb, r_facing, boat.boat_length, boat.boat_width)
				if not grid_manager.are_cells_free_for_boat(tc, boat, false, false, not boat.is_big_ship):
					break
				future_best = mini(future_best, _min_manhattan_cells_to_cell(tc, target_cell))
		var gain := float(cur_dist - future_best) + float(cur_dist - r_dist) * 0.25
		if gain > best_rot_gain:
			best_rot_gain = gain
			best_pivot = pm
			best_rot_steps = st

	if best_pivot != BoatEntity.PivotMode.NONE and best_rot_gain > 0.2:
		if boat.command_rotate_around_pivot(best_pivot, best_rot_steps):
			_row_cd = (balance.enemy_boat_row_interval if balance else 0.75) * 0.85
			return

	_row_cd = 1.1


func _try_drive_boat_south_toward_defense(boat: BoatEntity) -> void:
	## R1.5 非追击状态：以较慢稳定节奏（~1.4-1.6s）向南（+Z 底线）推进，
	## 优先 1-2 格轴向南滑；受阻或横向时评估 90° 旋转打开南下航道，或 ±X 1 格横移绕开障碍船。
	if grid_manager == null or boat == null or boat.is_busy():
		return
	var slow_iv := (balance.enemy_boat_row_interval if balance else 0.75) * 1.85
	var cur_cells := boat.get_occupied_cells()
	var cur_max_row := -999
	var cur_sum_row := 0
	for c in cur_cells:
		cur_max_row = maxi(cur_max_row, c.y)
		cur_sum_row += c.y

	# 1. 优先 1-2 格轴向南向滑行（最大化 +Z 推进）
	var reachable_bows := grid_manager.get_axis_reachable_bows(boat, false)
	var best_bow := Vector2i(-999, -999)
	var best_score := 0.01

	for rb in reachable_bows:
		var move_steps := absi(rb.x - boat.bow_cell.x) + absi(rb.y - boat.bow_cell.y)
		if move_steps < 1 or move_steps > 2:
			continue
		var cand_cells := BoatEntity.compute_cells_from_pose(rb, boat.facing, boat.boat_length, boat.boat_width)
		var cand_max_r := -999
		var cand_sum_r := 0
		for cc in cand_cells:
			cand_max_r = maxi(cand_max_r, cc.y)
			cand_sum_r += cc.y
		var south_gain := float(cand_max_r - cur_max_row) * 2.0 + float(cand_sum_r - cur_sum_row) * 0.5
		if south_gain <= 0.0:
			continue
		var score := south_gain - float(move_steps) * 0.01
		if boat.is_big_ship:
			var ram_prev := grid_manager.preview_big_ship_sail_ram(boat, rb, false)
			for rsn in ram_prev.get("will_ram_small", []):
				if not is_instance_valid(rsn):
					continue
				var rsb := rsn as BoatEntity
				if rsb != null:
					if rsb.owner_state == BoatEntity.OwnerState.ALLY:
						score += 1.2
					elif rsb.owner_state == BoatEntity.OwnerState.ENEMY:
						score -= 0.4
		if score > best_score:
			best_score = score
			best_bow = rb

	if best_bow != Vector2i(-999, -999):
		_last_sidestep_dir_x = 0
		if boat.command_sail_to_bow(best_bow, false, false):
			_row_cd = slow_iv
			return

	# 2. 若沿当前轴向无法向南滑行 -> 评估 90° 旋转打开南向航道（或从受阻纵向转为横向以准备横移绕障）
	var best_pivot := BoatEntity.PivotMode.NONE
	var best_rot_steps := 0
	var best_rot_gain := 0.25

	var rot_options := [
		[BoatEntity.PivotMode.BOW, 1],
		[BoatEntity.PivotMode.STERN, -1],
		[BoatEntity.PivotMode.BOW, -1],
		[BoatEntity.PivotMode.STERN, 1],
	]
	for opt in rot_options:
		var pm: int = int(opt[0])
		var st: int = int(opt[1])
		var chk := grid_manager.can_rotate_boat_pose(boat, pm, st, false)
		if not bool(chk.get("ok", false)):
			continue
		var prev: Dictionary = chk["preview"]
		var r_bow: Vector2i = prev["bow_cell"]
		var r_facing: Vector2i = prev["facing"]
		var r_cells: Array[Vector2i] = prev["cells"]
		var r_max_r := -999
		for rc in r_cells:
			r_max_r = maxi(r_max_r, rc.y)
		var future_max_r := r_max_r
		var can_sidestep_south := false

		if r_facing.y != 0:
			for sgn in [1, -1]:
				if (r_facing.y * int(sgn)) <= 0:
					continue
				for step in range(1, 3):
					var tb := r_bow + r_facing * (step * int(sgn))
					var tc := BoatEntity.compute_cells_from_pose(tb, r_facing, boat.boat_length, boat.boat_width)
					if not grid_manager.are_cells_free_for_boat(tc, boat, false, false, not boat.is_big_ship):
						break
					for t_c in tc:
						future_max_r = maxi(future_max_r, t_c.y)
		elif boat.facing.y != 0 and r_facing.x != 0:
			# 纵向受阻时，检查转横向后 1-2 格左右横移能否到达前方南格空闲的车道
			for sgn in [1, -1]:
				for step in range(1, 3):
					var tb := r_bow + r_facing * (step * int(sgn))
					var tc := BoatEntity.compute_cells_from_pose(tb, r_facing, boat.boat_length, boat.boat_width)
					if not grid_manager.are_cells_free_for_boat(tc, boat, false, false, not boat.is_big_ship):
						break
					var south_shifted: Array[Vector2i] = []
					for t_c in tc:
						south_shifted.append(t_c + Vector2i(0, 1))
					if grid_manager.are_cells_free_for_boat(south_shifted, boat, false, false, not boat.is_big_ship):
						can_sidestep_south = true
						break

		var rot_gain := float(future_max_r - cur_max_row) * 2.0 + float(r_max_r - cur_max_row) * 0.5
		if r_facing.y != 0 and boat.facing.y == 0 and future_max_r > cur_max_row:
			rot_gain += 0.35
		elif can_sidestep_south:
			rot_gain += 0.55

		if rot_gain > best_rot_gain:
			best_rot_gain = rot_gain
			best_pivot = pm
			best_rot_steps = st

	if best_pivot != BoatEntity.PivotMode.NONE:
		if boat.command_rotate_around_pivot(best_pivot, best_rot_steps):
			_row_cd = slow_iv * 0.90
			return

	# 3. 横向姿态下评估 1 格左右横移（±X）绕开前方大船/障碍船
	if boat.facing.x != 0:
		var center_col := float(grid_manager.grid_cols - 1) * 0.5
		var best_lat_bow := Vector2i(-999, -999)
		var best_lat_score := -INF
		for rb in reachable_bows:
			var dx := rb.x - boat.bow_cell.x
			if absi(dx) != 1 or rb.y != boat.bow_cell.y:
				continue
			var cand_cells := BoatEntity.compute_cells_from_pose(rb, boat.facing, boat.boat_length, boat.boat_width)
			var south_cells: Array[Vector2i] = []
			var sum_x := 0.0
			for cc in cand_cells:
				south_cells.append(cc + Vector2i(0, 1))
				sum_x += float(cc.x)
			var south_open := grid_manager.are_cells_free_for_boat(south_cells, boat, false, false, not boat.is_big_ship)
			var lat_score := (10.0 if south_open else 0.0) - absf(sum_x / float(maxi(cand_cells.size(), 1)) - center_col) * 0.1
			var step_dir_x := 1 if dx > 0 else -1
			if _last_sidestep_dir_x != 0 and step_dir_x == -_last_sidestep_dir_x and not south_open:
				lat_score -= 3.0
			if lat_score > best_lat_score:
				best_lat_score = lat_score
				best_lat_bow = rb
		if best_lat_bow != Vector2i(-999, -999) and best_lat_score > -1.5:
			_last_sidestep_dir_x = 1 if (best_lat_bow.x > boat.bow_cell.x) else -1
			if boat.command_sail_to_bow(best_lat_bow, false, false):
				_row_cd = slow_iv
				return

	_row_cd = slow_iv


func _find_southernmost_walkable_bfs(start_cell: Vector2i) -> Dictionary:
	var queue: Array[Vector2i] = [start_cell]
	var head := 0
	var came_from: Dictionary = {}
	var dist_map: Dictionary = {start_cell: 0}
	var dirs: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var center_col := float(grid_manager.grid_cols - 1) * 0.5

	var best_cell := start_cell
	var best_y := start_cell.y
	var best_cx := absf(float(start_cell.x) - center_col)
	var best_steps := 0

	while head < queue.size() and dist_map.size() < 512:
		var cur := queue[head]
		head += 1
		var cur_steps := int(dist_map.get(cur, 0))
		var cur_cx := absf(float(cur.x) - center_col)
		if cur.y > best_y or (cur.y == best_y and (cur_cx < best_cx - 0.01 or (absf(cur_cx - best_cx) <= 0.01 and cur_steps < best_steps))):
			best_cell = cur
			best_y = cur.y
			best_cx = cur_cx
			best_steps = cur_steps

		for d in dirs:
			var nxt := cur + d
			if dist_map.has(nxt):
				continue
			if not grid_manager.is_cell_walkable_for_crew(nxt):
				continue
			dist_map[nxt] = cur_steps + 1
			came_from[nxt] = cur
			queue.append(nxt)

	var path: Array[Vector2i] = [best_cell]
	var c := best_cell
	while came_from.has(c):
		c = came_from[c] as Vector2i
		path.append(c)
	path.reverse()
	return {"goal_cell": best_cell, "path": path}


func _advance_on_foot_south(delta: float) -> void:
	## R1.5 徒步非追击推进：在当前可行走连通片内寻找最靠南可达格并缓慢向其推进
	if grid_manager == null:
		return
	if is_instance_valid(_riding_boat) and _riding_boat.is_busy():
		return

	var start_cell := grid_manager.world_to_grid(global_position)
	if not grid_manager.is_cell_walkable_for_crew(start_cell):
		var fq := grid_manager.query_walkable_surface(global_position, 0.12, _riding_boat)
		if bool(fq.get("supported", false)):
			var fb := fq.get("boat", null) as BoatEntity
			if fb != null:
				for fc in fb.get_occupied_cells():
					if grid_manager.is_cell_walkable_for_crew(fc):
						start_cell = fc
						break
			elif fq.has("cell"):
				var fc2 := fq["cell"] as Vector2i
				if grid_manager.is_cell_walkable_for_crew(fc2):
					start_cell = fc2
	if not grid_manager.is_cell_walkable_for_crew(start_cell):
		return

	if _south_path_refresh_timer <= 0.0 or _south_path.is_empty():
		_south_path_refresh_timer = 0.28
		var bfs_res := _find_southernmost_walkable_bfs(start_cell)
		_south_goal_cell = bfs_res.get("goal_cell", start_cell) as Vector2i
		_south_path.clear()
		for sc in bfs_res.get("path", []):
			_south_path.append(sc as Vector2i)
		_south_path_idx = 1 if _south_path.size() > 1 else 0

	var base_spd := balance.elite_enemy_speed if is_elite else balance.normal_enemy_speed
	var spd := base_spd * 0.55
	var pref_b: Node3D = _riding_boat if is_instance_valid(_riding_boat) else null
	var waypoint := Vector3.ZERO

	if start_cell == _south_goal_cell or _south_path.size() <= 1:
		var gy := grid_manager.get_walkable_surface_y(_south_goal_cell)
		var gc_world := grid_manager.grid_to_world(_south_goal_cell, gy)
		waypoint = Vector3(gc_world.x, gy, gc_world.z + grid_manager.cell_size * 0.48)
		if Vector2(waypoint.x - global_position.x, waypoint.z - global_position.z).length() <= 0.18:
			return
	else:
		if _south_path_idx >= _south_path.size():
			_south_path_idx = _south_path.size() - 1
		var wp_cell := _south_path[_south_path_idx]
		var next_boat := grid_manager.get_boat_at_cell(wp_cell) as BoatEntity
		var cur_is_big := (is_instance_valid(_riding_boat) and _riding_boat.is_big_ship)
		var next_is_big := (next_boat != null and next_boat.is_big_ship)
		if is_samurai_role() and cur_is_big != next_is_big:
			var jump_dest := _compute_big_ship_jump_landing(wp_cell, next_boat)
			var q_land := grid_manager.query_walkable_surface(jump_dest, 0.05, next_boat)
			var land_valid := bool(q_land.get("supported", false))
			if next_boat != null and (next_boat.is_sinking or not next_boat.is_world_pos_on_deck(jump_dest, 0.08, false)):
				land_valid = false
			if land_valid:
				var d_jump := Vector2(jump_dest.x - global_position.x, jump_dest.z - global_position.z).length()
				if d_jump <= 2.95:
					_start_parabolic_jump_to(jump_dest, 0.42, 1.05, "跳上大船!" if next_is_big else "跳下大船!")
					_south_path_idx += 1
					return
				waypoint = jump_dest
			else:
				_south_path.clear()
				return
		else:
			var wp_y := grid_manager.get_walkable_surface_y(wp_cell)
			waypoint = grid_manager.grid_to_world(wp_cell, wp_y)
			if Vector2(waypoint.x - global_position.x, waypoint.z - global_position.z).length() <= 0.55 and _south_path_idx < _south_path.size() - 1:
				_south_path_idx += 1
				wp_cell = _south_path[_south_path_idx]
				waypoint = grid_manager.grid_to_world(wp_cell, grid_manager.get_walkable_surface_y(wp_cell))

	var move_dir := Vector3(waypoint.x - global_position.x, 0.0, waypoint.z - global_position.z)
	if move_dir.length_squared() <= 0.005:
		return
	move_dir = move_dir.normalized()
	_face_dir(move_dir)
	var guarded_vel := grid_manager.constrain_grounded_horizontal_velocity(global_position, move_dir * spd, delta, 0.26, pref_b)
	if guarded_vel.length() > 0.08:
		_moved_this_frame = true
		global_position.x += guarded_vel.x * delta
		global_position.z += guarded_vel.z * delta
		var ny := _sample_support_surface_y(global_position)
		if ny >= 0.0:
			global_position.y = lerpf(global_position.y, ny, clampf(delta * 14.0, 0.0, 1.0))


# ─── 平台随动与通用辅助 ───

func _apply_riding_boat_follow() -> void:
	if not is_instance_valid(_riding_boat):
		_riding_boat = null
		return
	if _riding_boat.has_motion_this_frame():
		global_position = _riding_boat.to_global(_riding_local_pos)


func _refresh_riding_boat_binding() -> void:
	if grid_manager == null or _state != "alive" or _is_jumping:
		_riding_boat = null
		return
	var pref: Node3D = _riding_boat if is_instance_valid(_riding_boat) else null
	var b := grid_manager.find_boat_supporting_world_pos(global_position, 0.06, pref) as BoatEntity
	if b != null:
		_riding_boat = b
		_riding_local_pos = b.to_local(global_position)
		_last_riding_boat = b
		_last_riding_boat_timer = 0.85
	else:
		_riding_boat = null


func _register_riding_boat_load() -> void:
	if _state == "alive" and not _is_jumping and is_instance_valid(_riding_boat) and _riding_boat.has_method("register_deck_step_load"):
		_riding_boat.call("register_deck_step_load", global_position, 1.35 if is_elite else 0.90)


func _find_nearest_crew(max_dist: float) -> CrewUnit:
	var best: CrewUnit = null
	var best_d := max_dist
	for n in get_tree().get_nodes_in_group("crew_units"):
		if not is_instance_valid(n) or not (n is CrewUnit):
			continue
		var cu := n as CrewUnit
		if not cu.is_alive():
			continue
		var d := Vector2(cu.global_position.x - global_position.x, cu.global_position.z - global_position.z).length()
		if d < best_d:
			best_d = d
			best = cu
	return best


func _face_dir(dir: Vector3) -> void:
	if Vector2(dir.x, dir.z).length_squared() > 0.001:
		_facing_world = Vector3(dir.x, 0.0, dir.z).normalized()
		_update_dir_index_from_facing()
		if _visual_root:
			_visual_root.rotation.y = atan2(dir.x, dir.z)


func _sample_support_surface_y(pos: Vector3) -> float:
	if grid_manager == null:
		return 0.48
	var pref: Node3D = _riding_boat if is_instance_valid(_riding_boat) else null
	var q: Dictionary = grid_manager.query_walkable_surface(pos, 0.06, pref)
	if bool(q.get("supported", false)):
		return float(q.get("surface_y", q.get("y", grid_manager.deck_y)))
	return -1.0


func _clamp_to_river_walls(prev_pos: Vector3 = Vector3.INF) -> void:
	if grid_manager == null:
		return
	var ref_prev := global_position if prev_pos == Vector3.INF else prev_pos
	var clamped := grid_manager.clamp_world_pos_to_map_walls(global_position, ref_prev, 0.22)
	if absf(clamped.x - global_position.x) > 0.0001:
		_vel.x = 0.0
	if absf(clamped.z - global_position.z) > 0.0001:
		_vel.z = 0.0
	global_position = clamped


# ─── 死亡击飞、滑行、落水淹死与窜天猴空间音频 ───

func _step_launched_dead(delta: float) -> void:
	_state_timer += delta
	_vel.y -= 16.0 * delta
	var col := move_and_collide(_vel * delta)
	var surf_y := _sample_support_surface_y(global_position)
	var landed_solid_floor := false
	if col:
		var n := col.get_normal()
		var flat_n := Vector3(n.x, 0.0, n.z)
		if n.y >= 0.7:
			if absf(_vel.y) > 2.2 and _bounce_count < 3:
				_vel.y = absf(_vel.y) * 0.48
				_vel.x *= 0.72
				_vel.z *= 0.72
				_bounce_count += 1
				_launch_landed_settle = 0.0
			else:
				_vel.y = 0.0
				if surf_y >= 0.0:
					global_position.y = surf_y
				landed_solid_floor = true
		else:
			if _bounce_count < 3:
				if flat_n.length() > 0.1:
					var horiz := Vector3(_vel.x, 0.0, _vel.z).bounce(flat_n.normalized()) * 0.78
					_vel.x = horiz.x
					_vel.z = horiz.z
				_vel.y = maxf(absf(_vel.y) * 0.52, 3.8)
				_bounce_count += 1
				_launch_landed_settle = 0.0
				var parent := get_parent() if get_parent() else self
				CombatVFXFactory.spawn_wall_bounce_puff(parent, global_position + Vector3(0.0, 0.65, 0.0), n)
				_play_sfx("wall_bounce")
			else:
				_vel.x *= 0.35
				_vel.z *= 0.35
				_vel.y = minf(_vel.y, 0.0)

	_rocket_puff_timer += delta
	if _rocket_puff_timer >= 0.065:
		_rocket_puff_timer = 0.0
		var puff_parent := get_parent() if get_parent() else self
		CombatVFXFactory.spawn_rocket_smoke_puff(puff_parent, global_position + Vector3(0.0, 0.55, 0.0), _vel)

	if _visual_root:
		_visual_root.rotation.z += delta * 18.0

	surf_y = _sample_support_surface_y(global_position)
	var wy := grid_manager.water_y if grid_manager else 0.0
	if surf_y < 0.0 and global_position.y <= wy + 0.12:
		_trigger_water_ko()
		return
	elif landed_solid_floor or (surf_y >= 0.0 and global_position.y <= surf_y + 0.05 and _vel.y <= 0.0):
		if surf_y >= 0.0:
			global_position.y = surf_y
		if not landed_solid_floor and absf(_vel.y) > 2.2 and _bounce_count < 3:
			_vel.y = -_vel.y * 0.48
			_vel.x *= 0.72
			_vel.z *= 0.72
			_bounce_count += 1
			_launch_landed_settle = 0.0
		else:
			_vel.y = 0.0
			var h_spd := Vector2(_vel.x, _vel.z).length()
			if h_spd > 0.05:
				var next_spd := maxf(h_spd - KNOCKBACK_DECEL * 0.85 * delta, 0.0)
				var ratio := next_spd / h_spd
				_vel.x *= ratio
				_vel.z *= ratio
				_launch_landed_settle = 0.0
			else:
				_vel.x = 0.0
				_vel.z = 0.0
				_launch_landed_settle += delta
				if _launch_landed_settle >= 0.25:
					_finish_cleanup()
					return

	if _state_timer >= 10.0:
		_finish_cleanup()


func _step_dying_slide(delta: float) -> void:
	_state_timer += delta
	var surf_y := _sample_support_surface_y(global_position)
	var wy := grid_manager.water_y if grid_manager else 0.0
	if surf_y < 0.0:
		_vel.y -= 20.0 * delta
		global_position += _vel * delta
		if _visual_root:
			_visual_root.rotation.z += delta * 9.0
		if global_position.y <= wy + 0.12:
			_trigger_water_ko()
			return
	else:
		if not _knockback_allow_fall_off and grid_manager != null:
			var guarded_d := grid_manager.constrain_grounded_horizontal_velocity(global_position, _vel, delta, 0.26, _riding_boat)
			_vel.x = guarded_d.x
			_vel.z = guarded_d.z
		var prev_slide_pos := global_position
		_vel.y -= 18.0 * delta
		global_position += _vel * delta
		if global_position.y <= surf_y:
			global_position.y = surf_y
			_vel.y = 0.0
		var h_spd := Vector2(_vel.x, _vel.z).length()
		var next_spd := maxf(h_spd - KNOCKBACK_DECEL * delta, 0.0)
		if h_spd > 0.001:
			var ratio := next_spd / h_spd
			_vel.x *= ratio
			_vel.z *= ratio
		_clamp_to_river_walls(prev_slide_pos)
		if _visual_root:
			_visual_root.rotation.z = lerpf(_visual_root.rotation.z, 1.45, clampf(delta * 10.0, 0.0, 1.0))

	var post_surf_y := _sample_support_surface_y(global_position)
	var is_over_water_or_airborne := (post_surf_y < 0.0) or (global_position.y > maxf(wy, post_surf_y) + 0.12)
	if _state_timer >= 8.0:
		_finish_cleanup()
	elif not is_over_water_or_airborne and _state_timer >= 0.65:
		_finish_cleanup()


func _trigger_water_ko() -> void:
	if _state == "dead":
		return
	var is_support_loss_ko := (_state == "alive") and _fell_by_support_loss
	_cancel_attack_windup()
	_clear_evacuation_state()
	_release_driving_boat(role == EnemyRole.BOATMAN)
	_state = "dead"
	if _smoke_emitter:
		_smoke_emitter.emitting = false
	_fade_out_rocket_whistle_3d()
	var parent := get_parent() if get_parent() else self
	var wy := grid_manager.water_y if grid_manager else 0.0
	var splash_pos := Vector3(global_position.x, wy, global_position.z)
	if is_support_loss_ko:
		CombatVFXFactory.spawn_water_splash(parent, splash_pos, 1.35)
		CombatVFXFactory.spawn_water_ripple(parent, splash_pos, 2.35, 0.62, Color(0.76, 0.96, 1.0, 0.90), true)
		var impact_ctrl := get_tree().get_first_node_in_group("impact_frame_controller")
		if impact_ctrl and impact_ctrl.has_method("trigger_camera_shake"):
			impact_ctrl.call("trigger_camera_shake", 0.12, 0.16)
		var tag_scale := 1.18 if _fell_from_moved_or_ally_boat else 1.05
		CombatVFXFactory.spawn_floating_text(parent, Vector3(global_position.x, wy + 1.45, global_position.z), "落水！", Color(0.68, 0.96, 1.0, 1.0), tag_scale)
		_play_sfx_at("water_splash", splash_pos, 1.8 if _fell_from_moved_or_ally_boat else 1.2, 0.88 if is_elite else 0.98)
	else:
		CombatVFXFactory.spawn_water_splash(parent, splash_pos, 1.05 if is_elite else 0.90)
		CombatVFXFactory.spawn_water_ripple(parent, splash_pos, 1.75, 0.55, Color(0.84, 0.95, 1.0, 0.82), true)
		_play_sfx_at("water_splash", splash_pos, 1.2 if is_elite else 0.2, 0.90 if is_elite else 1.05)
		_spawn_floating_tag("落水淹死!", Color(0.45, 0.88, 1.0, 1.0))
	_emit_death_and_drop(true)
	_finish_cleanup()


func _finish_cleanup() -> void:
	_state = "dead"
	if _climbing_ladder and is_instance_valid(_climb_boat):
		_climb_boat.release_ladder(_climb_side, self)
	_climbing_ladder = false
	_climb_boat = null
	_release_driving_boat(false)
	if _smoke_emitter:
		_smoke_emitter.emitting = false
	_fade_out_rocket_whistle_3d()
	visible = false
	queue_free()


func _update_visual_ui() -> void:
	for i in range(_pip_meshes.size()):
		_pip_meshes[i].material_override = _mat_pip_full if i < _hp else _mat_pip_empty
	if _info_label:
		if _state != "alive":
			_info_label.visible = false
		else:
			_info_label.visible = true
			if role == EnemyRole.BOATMAN:
				_info_label.text = "【敌船手】%d/%d" % [_hp, max_hp]
				_info_label.modulate = Color(0.84, 0.66, 1.0)
			elif _is_temp_driver:
				_info_label.text = "【%s·临时代驾】%d/%d" % [display_name, _hp, max_hp]
				_info_label.modulate = Color(1.0, 0.72, 0.28)
			else:
				_info_label.text = "%s %d/%d" % [display_name, _hp, max_hp]
				_info_label.modulate = Color(1.0, 0.86, 0.36) if is_elite else Color(1.0, 0.76, 0.72)
	_update_debug_ring_visibility()


func _orient_hp_bar_to_camera() -> void:
	if not _hp_bar_root or not get_viewport():
		return
	var cam := get_viewport().get_camera_3d()
	if cam:
		_hp_bar_root.global_basis = cam.global_basis


func _spawn_floating_tag(txt: String, col: Color) -> void:
	var lbl := Label3D.new()
	lbl.text = txt
	lbl.font_size = 40
	lbl.outline_size = 10
	lbl.modulate = col
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	var parent := get_parent() if get_parent() else self
	parent.add_child(lbl)
	lbl.global_position = global_position + Vector3(0.0, 2.1, 0.0)
	var tw := lbl.create_tween()
	tw.set_parallel(true)
	tw.tween_property(lbl, "global_position:y", lbl.global_position.y + 0.9, 0.55)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.55)
	tw.chain().tween_callback(lbl.queue_free)


func _start_rocket_whistle_3d() -> void:
	if not _rocket_player_3d:
		return
	var am := get_node_or_null("/root/AudioManager")
	if not am or not am.has_method("get_random_stream"):
		return
	var stream: AudioStream = am.call("get_random_stream", "enemy_launch_rocket")
	if stream == null:
		return
	_rocket_player_3d.stream = stream
	_rocket_player_3d.pitch_scale = randf_range(0.95, 1.06)
	_rocket_player_3d.volume_db = -14.0
	_rocket_player_3d.play()
	_rocket_ramp_active = true
	_rocket_fade_active = false
	_rocket_ramp_start_usec = Time.get_ticks_usec()


func _fade_out_rocket_whistle_3d() -> void:
	if not _rocket_player_3d or not _rocket_player_3d.playing or _rocket_fade_active:
		return
	_rocket_ramp_active = false
	_rocket_fade_active = true
	_rocket_fade_start_usec = Time.get_ticks_usec()
	_rocket_fade_from_db = _rocket_player_3d.volume_db


func _update_rocket_audio_envelope() -> void:
	if not _rocket_player_3d or not _rocket_player_3d.playing:
		_rocket_ramp_active = false
		_rocket_fade_active = false
		return
	var now_usec := Time.get_ticks_usec()
	if _rocket_ramp_active:
		var t := clampf(float(now_usec - _rocket_ramp_start_usec) / 260000.0, 0.0, 1.0)
		_rocket_player_3d.volume_db = lerpf(-14.0, 1.8, t * t * (3.0 - 2.0 * t))
		if t >= 1.0:
			_rocket_ramp_active = false
	elif _rocket_fade_active:
		var ft := clampf(float(now_usec - _rocket_fade_start_usec) / 180000.0, 0.0, 1.0)
		_rocket_player_3d.volume_db = lerpf(_rocket_fade_from_db, -48.0, ft)
		if ft >= 1.0:
			_rocket_player_3d.stop()
			_rocket_fade_active = false


func _play_sfx(event_id: String, vol_db: float = 0.0, pitch_mul: float = 1.0) -> void:
	var am := get_node_or_null("/root/AudioManager")
	if am and am.has_method("play_sfx"):
		am.call("play_sfx", event_id, vol_db, pitch_mul)


func _play_sfx_at(event_id: String, world_pos: Vector3, vol_db: float = 0.0, pitch_mul: float = 1.0) -> void:
	var am := get_node_or_null("/root/AudioManager")
	if am == null:
		return
	if am.has_method("play_sfx_at"):
		am.call("play_sfx_at", event_id, world_pos, vol_db, pitch_mul)
	elif am.has_method("play_sfx"):
		am.call("play_sfx", event_id, vol_db, pitch_mul)
