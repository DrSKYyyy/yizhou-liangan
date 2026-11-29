class_name EnemyRaider
extends CharacterBody3D
## 《一舟两岸》敌兵实体（普通倭寇 3 血 / 精英倭寇 5 血）
## 100% 兼容 pixel_actor_8dir.gd 的挥剑/普通踢/完美飞踢/斩杀飞踢/冲击波/黑白闪/3D窜天猴音频！
## 核心特性：
## - 严格实现 apply_combat_hit(...) 及别名 apply_player_hit(...)、is_alive_target()、get_hit_radius()；
## - 头顶清晰次数格血条（普通 3 格赤红 / 精英 5 格暗金）；
## - 越位冲线 AI：默认追踪汤和，顺手攻击途经船手/拆关闭水闸/占领己方船触发俘虏倒计时；
##   一旦自身 Z > 汤和 Z 且距离 > enemy_offside_rush_distance，立刻全力向底边居民区推进；
## - 精英可跳跃跨越 1 格船缝、非斩杀击退减半；
## - 落水淹死触发水花 + 死亡按概率在当前甲板/岸台掉落可拾取回血药包。

signal enemy_died(enemy: EnemyRaider, by_water: bool, drop_pos: Vector3)
signal enemy_breached_defense(enemy: EnemyRaider, breach_cost: int)
signal enemy_hit_tanghe(enemy: EnemyRaider, damage: int, knock_dir: Vector3)
signal potion_requested(world_pos: Vector3, is_elite_drop: bool)

const KNOCKBACK_DECEL: float = 22.0

@export var display_name: String = "倭寇兵"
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
var _state_timer: float = 0.0
var _attack_cd: float = 0.0
var _jump_cd: float = 0.0
var _row_cd: float = 2.0
var _siege_cd: float = 0.0
var _stun_timer: float = 0.0
var _is_jumping: bool = false
var _jump_start: Vector3 = Vector3.ZERO
var _jump_end: Vector3 = Vector3.ZERO
var _jump_elapsed: float = 0.0
var _jump_duration: float = 0.36
var _offside_rushing: bool = false

var _bounce_count: int = 0
var _rocket_puff_timer: float = 0.0
var _smoke_emitter: GPUParticles3D = null
var _rocket_player_3d: AudioStreamPlayer3D = null
var _rocket_ramp_active: bool = false
var _rocket_ramp_start_usec: int = 0
var _rocket_fade_active: bool = false
var _rocket_fade_start_usec: int = 0
var _rocket_fade_from_db: float = 1.5

var _visual_root: Node3D = null
var _body_mat: StandardMaterial3D = null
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
	spawn_world: Vector3
) -> void:
	grid_manager = p_grid
	balance = p_balance if p_balance != null else GameplayBalance.new()
	watergate_ctrl = p_watergate
	tanghe_ref = p_tanghe
	is_elite = p_is_elite
	display_name = "倭寇武士" if is_elite else "倭寇兵"
	max_hp = balance.elite_enemy_hp if is_elite else balance.normal_enemy_hp
	_hp = max_hp
	_base_tint = Color(0.86, 0.56, 0.16) if is_elite else Color(0.78, 0.24, 0.22)
	global_position = spawn_world

	collision_layer = 4
	collision_mask = 1 | 2
	add_to_group("combat_enemies")

	_build_collider_and_visuals()
	_build_vfx_and_audio()
	_build_segmented_hp_bar()
	_build_debug_hitbox_ring()
	_update_visual_ui()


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

	var scale_mul := 1.22 if is_elite else 1.0
	var body := MeshInstance3D.new()
	var bm := CapsuleMesh.new()
	bm.radius = 0.25 * scale_mul
	bm.height = 0.85 * scale_mul
	body.mesh = bm
	body.position = Vector3(0.0, 0.62 * scale_mul, 0.0)
	_body_mat = StandardMaterial3D.new()
	_body_mat.albedo_color = _base_tint
	body.material_override = _body_mat
	_visual_root.add_child(body)

	# 浪人斗笠 / 精英兜盔
	var helm := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.08 * scale_mul
	cm.bottom_radius = 0.38 * scale_mul
	cm.height = 0.22 * scale_mul
	helm.mesh = cm
	helm.position = Vector3(0.0, 1.28 * scale_mul, 0.0)
	var helm_mat := StandardMaterial3D.new()
	helm_mat.albedo_color = Color(0.18, 0.16, 0.18) if not is_elite else Color(0.92, 0.72, 0.20)
	helm.material_override = helm_mat
	_visual_root.add_child(helm)

	# 武器刀身（增加朝向与攻击可读性）
	var blade := MeshInstance3D.new()
	var blade_m := BoxMesh.new()
	blade_m.size = Vector3(0.06, 0.08, 0.92 * scale_mul)
	blade.mesh = blade_m
	blade.position = Vector3(0.32 * scale_mul, 0.75 * scale_mul, 0.35 * scale_mul)
	var blade_mat := StandardMaterial3D.new()
	blade_mat.albedo_color = Color(0.86, 0.88, 0.92)
	blade.material_override = blade_mat
	_visual_root.add_child(blade)

	# 头顶血条容器与名称
	_hp_bar_root = Node3D.new()
	_hp_bar_root.name = "HpBarRoot"
	_hp_bar_root.position = Vector3(0.0, 1.72 * scale_mul, 0.0)
	add_child(_hp_bar_root)

	_info_label = Label3D.new()
	_info_label.name = "InfoLabel"
	_info_label.position = Vector3(0.0, 1.96 * scale_mul, 0.0)
	_info_label.font_size = 30
	_info_label.outline_size = 8
	_info_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_info_label.no_depth_test = true
	add_child(_info_label)


func _build_vfx_and_audio() -> void:
	_smoke_emitter = CombatVFXFactory.create_smoke_trail_emitter()
	add_child(_smoke_emitter)
	_smoke_emitter.position = Vector3(0.0, 0.55, 0.0)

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

	var bg_mat := StandardMaterial3D.new()
	bg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bg_mat.albedo_color = Color(0.24, 0.18, 0.08, 0.94) if is_elite else Color(0.06, 0.07, 0.09, 0.90)
	bg_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bg_mat.no_depth_test = true
	bg_mat.render_priority = 8

	var bg_mesh := QuadMesh.new()
	bg_mesh.size = Vector2(total_w + pad_x * 2.0, pip_h + pad_y * 2.0)
	bg_mesh.material = bg_mat
	var bg_node := MeshInstance3D.new()
	bg_node.mesh = bg_mesh
	bg_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_hp_bar_root.add_child(bg_node)

	_mat_pip_full = StandardMaterial3D.new()
	_mat_pip_full.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_pip_full.albedo_color = Color(0.98, 0.62, 0.16, 1.0) if is_elite else Color(0.94, 0.22, 0.18, 1.0)
	_mat_pip_full.no_depth_test = true
	_mat_pip_full.render_priority = 9

	_mat_pip_empty = StandardMaterial3D.new()
	_mat_pip_empty.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_pip_empty.albedo_color = Color(0.22, 0.23, 0.26, 0.85)
	_mat_pip_empty.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_pip_empty.no_depth_test = true
	_mat_pip_empty.render_priority = 9

	var start_x := -total_w * 0.5 + pip_w * 0.5
	for i in range(max_hp):
		var pm := QuadMesh.new()
		pm.size = Vector2(pip_w, pip_h)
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
	if _state != "alive":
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

	_is_jumping = false
	_stun_timer = maxf(_stun_timer, 0.35 if is_perfect_kick else 0.22)
	_flash_timer = 0.14
	if _body_mat:
		_body_mat.albedo_color = Color(2.2, 2.2, 2.2, 1.0)

	if is_kill_kick:
		_spawn_floating_tag("斩杀飞踢!!", Color(1.0, 0.26, 0.16, 1.0))
	elif is_perfect_kick:
		_spawn_floating_tag("完美飞踢 -2", Color(1.0, 0.86, 0.22, 1.0))
	elif is_kick and is_elite:
		_spawn_floating_tag("重甲半退 -1", Color(0.75, 0.86, 1.0, 1.0))
	elif from_shockwave:
		_spawn_floating_tag("冲击波震退!", Color(0.95, 0.96, 1.0, 1.0))

	if is_kill_kick:
		CombatVFXFactory.spawn_hit_burst(parent, hit_world, dir, "kill_combo")
	elif is_perfect_kick:
		CombatVFXFactory.spawn_hit_burst(parent, hit_world, dir, "perfect_kick")
	elif is_elite and is_kick and not is_perfect_kick:
		CombatVFXFactory.spawn_hit_burst(parent, hit_world, dir, "armor_spark")
	else:
		CombatVFXFactory.spawn_hit_burst(parent, hit_world, dir, "blood")

	if is_kill_kick:
		_state = "launched_dead"
		_state_timer = 0.0
		_bounce_count = 0
		_rocket_puff_timer = 0.0
		_vel = dir * 19.5 + Vector3(0.0, 12.2, 0.0)
		if _smoke_emitter:
			_smoke_emitter.emitting = true
		_start_rocket_whistle_3d()
		_emit_death_and_drop(false)
	elif killed:
		_state = "dying_slide"
		_state_timer = 0.0
		var v0 := sqrt(2.0 * KNOCKBACK_DECEL * maxf(target_dist_m, 0.1))
		_vel = dir * v0 + Vector3(0.0, 1.2, 0.0)
		_play_sfx("enemy_defeat", 0.5 if is_elite else 0.0, 0.90 if is_elite else 1.02)
		_emit_death_and_drop(false)
	else:
		var v0 := sqrt(2.0 * KNOCKBACK_DECEL * maxf(target_dist_m, 0.05))
		var hop_y := 2.4 if is_perfect_kick else (0.7 if not elite_half else 0.25)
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


var _death_notified: bool = false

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


# ─── 主循环与 AI 决策 ───

func _process(_delta: float) -> void:
	_orient_hp_bar_to_camera()
	_update_rocket_audio_envelope()


func _physics_process(delta: float) -> void:
	if _flash_timer > 0.0:
		_flash_timer -= delta
		if _flash_timer <= 0.0 and _body_mat:
			_body_mat.albedo_color = _base_tint

	if _state == "dead":
		return

	if _state == "launched_dead":
		_step_launched_dead(delta)
		return

	if _state == "dying_slide":
		_step_dying_slide(delta)
		return

	# 存活态冷却递减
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

	# 1. 受击击退滑行优先结算（可被打落水实现地形杀！）
	if _vel.length_squared() > 0.002:
		var surf_y := _sample_support_surface_y(global_position)
		if surf_y < 0.0:
			_vel.y -= 20.0 * delta
			global_position += _vel * delta
			if _visual_root:
				_visual_root.rotation.z += delta * 9.0
			if global_position.y <= (grid_manager.water_y if grid_manager else 0.0) + 0.12:
				_trigger_water_ko()
			return
		else:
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
			_clamp_to_river_walls()
		return

	# 2. 精英跨缝跳跃执行
	if _is_jumping:
		_jump_elapsed += delta
		var jt := clampf(_jump_elapsed / _jump_duration, 0.0, 1.0)
		var pos := _jump_start.lerp(_jump_end, jt)
		pos.y += sin(jt * PI) * 1.15
		global_position = pos
		if jt >= 1.0:
			_is_jumping = false
			var land_y := _sample_support_surface_y(global_position)
			if land_y < 0.0:
				_trigger_water_ko()
				return
			global_position.y = land_y
		return

	# 3. 检查脚下支撑：如果被 P2 撤船导致脚下变空，立刻坠水淹死！
	var foot_y := _sample_support_surface_y(global_position)
	if foot_y < 0.0:
		_vel = Vector3(0.0, -1.5, 0.0)
		return
	global_position.y = lerpf(global_position.y, foot_y, clampf(delta * 16.0, 0.0, 1.0))

	# 4. 检查是否突破下边缘居民区防线
	if grid_manager and global_position.z >= grid_manager.defense_line_z - 0.15:
		var cost := balance.elite_breach_cost if is_elite else balance.normal_breach_cost
		_state = "dead"
		enemy_breached_defense.emit(self, cost)
		queue_free()
		return

	if _stun_timer > 0.0:
		return

	# 5. AI 决策（拆门 -> 占船 -> 攻击途经船手 -> 越位冲线 or 追击汤和 -> 划船推进）
	_run_ai(delta)


func _run_ai(delta: float) -> void:
	if grid_manager == null:
		return
	var my_cell := grid_manager.world_to_grid(global_position)
	var cur_boat := grid_manager.get_boat_at_cell(my_cell) as BoatEntity

	# 5.1 脚下是己方/无主船且不在安全港湾 -> 立即登船占领（触发俘虏倒计时）
	if cur_boat != null and not cur_boat.in_safe_harbor:
		if cur_boat.owner_state == BoatEntity.OwnerState.ALLY or cur_boat.owner_state == BoatEntity.OwnerState.NEUTRAL or cur_boat.owner_state == BoatEntity.OwnerState.TANGHE_TEMP:
			cur_boat.on_enemy_boarded()

	# 5.2 若前方被关闭的北水闸拦住 -> 拆门
	if watergate_ctrl != null and not watergate_ctrl.is_open and not watergate_ctrl.is_destroyed:
		if my_cell.y == grid_manager.watergate_row - 1 and (my_cell.x in grid_manager.watergate_cols):
			if _siege_cd <= 0.0:
				_siege_cd = balance.elite_enemy_attack_interval if is_elite else balance.normal_enemy_attack_interval
				var dmg := balance.watergate_enemy_siege_damage * (2 if is_elite else 1)
				watergate_ctrl.apply_siege_damage(dmg)
				_spawn_floating_tag("拆闸!", Color(1.0, 0.55, 0.25))
			return

	# 5.3 顺手攻击近身跑路中的船手
	var atk_range := balance.enemy_attack_range if balance else 1.25
	var near_crew := _find_nearest_crew(atk_range + 0.25)
	if near_crew != null:
		if _attack_cd <= 0.0:
			_attack_cd = balance.elite_enemy_attack_interval if is_elite else balance.normal_enemy_attack_interval
			var c_dmg := balance.elite_enemy_damage if is_elite else balance.normal_enemy_damage
			near_crew.apply_enemy_damage(c_dmg)
			_play_sfx("sword_swing", -4.0)
		return

	# 5.4 判断是否触发“越位冲线”
	var tanghe_alive := is_instance_valid(tanghe_ref) and (not tanghe_ref.has_method("is_dead") or not bool(tanghe_ref.call("is_dead")))
	if tanghe_alive:
		var dist_to_t := Vector2(tanghe_ref.global_position.x - global_position.x, tanghe_ref.global_position.z - global_position.z).length()
		var rush_th := balance.enemy_offside_rush_distance if balance else 5.5
		if global_position.z > tanghe_ref.global_position.z + 0.8 and dist_to_t >= rush_th:
			_offside_rushing = true
		elif dist_to_t <= atk_range * 1.15:
			_offside_rushing = false
	else:
		_offside_rushing = true

	# 5.5 非冲线态且汤和在攻击距离内 -> 近战攻击汤和
	if tanghe_alive and not _offside_rushing:
		var diff_t := tanghe_ref.global_position - global_position
		var flat_dist := Vector2(diff_t.x, diff_t.z).length()
		if flat_dist <= atk_range and absf(diff_t.y) <= 1.25:
			_face_dir(Vector3(diff_t.x, 0.0, diff_t.z))
			if _attack_cd <= 0.0:
				_attack_cd = balance.elite_enemy_attack_interval if is_elite else balance.normal_enemy_attack_interval
				var dmg := balance.elite_enemy_damage if is_elite else balance.normal_enemy_damage
				var kdir := Vector3(diff_t.x, 0.0, diff_t.z).normalized()
				enemy_hit_tanghe.emit(self, dmg, kdir)
				_play_sfx("sword_swing", -2.5)
			return

	# 5.6 确定目标世界点（冲线目标为居民区底边，否则追踪汤和）
	var goal_world := Vector3(global_position.x, global_position.y, grid_manager.defense_line_z + 1.0)
	if tanghe_alive and not _offside_rushing:
		goal_world = tanghe_ref.global_position

	var move_dir := Vector3(goal_world.x - global_position.x, 0.0, goal_world.z - global_position.z)
	if move_dir.length_squared() > 0.01:
		move_dir = move_dir.normalized()
		_face_dir(move_dir)
		var spd := balance.elite_enemy_speed if is_elite else balance.normal_enemy_speed
		var probe := global_position + move_dir * (spd * delta + 0.42)
		var probe_y := _sample_support_surface_y(probe)
		if probe_y >= 0.0:
			global_position.x += move_dir.x * spd * delta
			global_position.z += move_dir.z * spd * delta
			global_position.y = lerpf(global_position.y, probe_y, clampf(delta * 14.0, 0.0, 1.0))
			return
		elif is_elite and _jump_cd <= 0.0:
			# 精英专属：尝试向前跳跃 1 格（2.5m）跨越船缝！
			var jump_target := global_position + move_dir * grid_manager.cell_size
			var jump_land_y := _sample_support_surface_y(jump_target)
			if jump_land_y >= 0.0:
				_is_jumping = true
				_jump_start = global_position
				_jump_end = Vector3(jump_target.x, jump_land_y, jump_target.z)
				_jump_elapsed = 0.0
				_jump_cd = balance.elite_jump_cooldown if balance else 2.2
				_spawn_floating_tag("跃船!", Color(1.0, 0.80, 0.25))
				return

	# 5.7 若被水域隔开且站在敌方控制船上 -> 尝试划船向目标/下游推进 1 格
	if cur_boat != null and not cur_boat.is_busy() and _row_cd <= 0.0:
		if cur_boat.owner_state == BoatEntity.OwnerState.ENEMY or cur_boat.owner_state == BoatEntity.OwnerState.CAPTIVE_COUNTDOWN:
			_try_row_boat_toward(cur_boat, goal_world)


func _try_row_boat_toward(boat: BoatEntity, goal_world: Vector3) -> void:
	if grid_manager == null:
		return
	var axis := boat.get_axis_dir()
	var desired := Vector2(goal_world.x - boat.global_position.x, goal_world.z - boat.global_position.z)
	var step_sign := 1
	if axis == Vector2i(0, 1):
		step_sign = 1 if desired.y >= -0.2 else -1
	else:
		step_sign = 1 if desired.x >= 0.0 else -1

	var target_anchor := boat.get_anchor_cell() + axis * step_sign
	if boat.command_sail_to(target_anchor):
		_row_cd = balance.enemy_boat_row_interval if balance else 4.2
	else:
		_row_cd = 1.6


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
	if _visual_root and Vector2(dir.x, dir.z).length_squared() > 0.001:
		_visual_root.rotation.y = atan2(dir.x, dir.z)


func _sample_support_surface_y(pos: Vector3) -> float:
	if grid_manager == null:
		return 0.48
	var cell := grid_manager.world_to_grid(pos)
	var ctype := grid_manager.get_cell_type(cell)
	if ctype == RiverGridManager.CellType.BANK_PLATFORM:
		return grid_manager.bank_y
	if ctype == RiverGridManager.CellType.CENTRAL_PIER:
		return grid_manager.pier_top_y
	var boat := grid_manager.get_boat_at_cell(cell) as BoatEntity
	if boat != null and boat.is_world_pos_on_deck(pos, 0.16):
		return grid_manager.deck_y
	return -1.0


func _clamp_to_river_walls() -> void:
	if grid_manager == null:
		return
	var min_x := grid_manager.grid_origin.x - 2.0 * grid_manager.cell_size + 0.35
	var max_x := grid_manager.grid_origin.x + float(grid_manager.grid_cols + 2) * grid_manager.cell_size - 0.35
	var min_z := grid_manager.grid_origin.z + float(grid_manager.upstream_row_start) * grid_manager.cell_size
	var max_z := grid_manager.defense_line_z + 1.5
	global_position.x = clampf(global_position.x, min_x, max_x)
	global_position.z = clampf(global_position.z, min_z, max_z)


func _step_launched_dead(delta: float) -> void:
	_state_timer += delta
	_vel.y -= 16.0 * delta
	var col := move_and_collide(_vel * delta)
	if col:
		var n := col.get_normal()
		var flat_n := Vector3(n.x, 0.0, n.z)
		if flat_n.length() > 0.1:
			var horiz := Vector3(_vel.x, 0.0, _vel.z).bounce(flat_n.normalized()) * 0.78
			_vel.x = horiz.x
			_vel.z = horiz.z
		_vel.y = maxf(absf(_vel.y) * 0.52, 3.8)
		_bounce_count += 1
		var parent := get_parent() if get_parent() else self
		CombatVFXFactory.spawn_wall_bounce_puff(parent, global_position + Vector3(0.0, 0.65, 0.0), n)
		_play_sfx("wall_bounce")

	_rocket_puff_timer += delta
	if _rocket_puff_timer >= 0.065:
		_rocket_puff_timer = 0.0
		var puff_parent := get_parent() if get_parent() else self
		CombatVFXFactory.spawn_rocket_smoke_puff(puff_parent, global_position + Vector3(0.0, 0.55, 0.0), _vel)

	if _visual_root:
		_visual_root.rotation.z += delta * 18.0

	var surf_y := _sample_support_surface_y(global_position)
	if surf_y < 0.0 and global_position.y <= (grid_manager.water_y if grid_manager else 0.0) + 0.12:
		_trigger_water_ko()
		return
	elif surf_y >= 0.0 and global_position.y <= surf_y and _vel.y < 0.0:
		global_position.y = surf_y
		if absf(_vel.y) > 2.2 and _bounce_count < 3:
			_vel.y = -_vel.y * 0.48
			_vel.x *= 0.72
			_vel.z *= 0.72
			_bounce_count += 1
		else:
			_vel *= 0.75

	if _state_timer >= 1.85:
		_finish_cleanup()


func _step_dying_slide(delta: float) -> void:
	_state_timer += delta
	var surf_y := _sample_support_surface_y(global_position)
	if surf_y < 0.0:
		_vel.y -= 20.0 * delta
		global_position += _vel * delta
		if _visual_root:
			_visual_root.rotation.z += delta * 9.0
		if global_position.y <= (grid_manager.water_y if grid_manager else 0.0) + 0.12:
			_trigger_water_ko()
			return
	else:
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
		if _visual_root:
			_visual_root.rotation.z = lerpf(_visual_root.rotation.z, 1.45, clampf(delta * 10.0, 0.0, 1.0))

	if _state_timer >= 0.65:
		_finish_cleanup()


func _trigger_water_ko() -> void:
	if _state == "dead":
		return
	_state = "dead"
	if _smoke_emitter:
		_smoke_emitter.emitting = false
	_fade_out_rocket_whistle_3d()
	var parent := get_parent() if get_parent() else self
	CombatVFXFactory.spawn_water_splash(parent, global_position, 1.25 if is_elite else 1.0)
	_play_sfx("water_splash", 1.2 if is_elite else 0.0, 0.88 if is_elite else 1.03)
	_spawn_floating_tag("落水淹死!!", Color(0.55, 0.92, 1.0, 1.0))
	_emit_death_and_drop(true)
	queue_free()


func _finish_cleanup() -> void:
	_state = "dead"
	if _smoke_emitter:
		_smoke_emitter.emitting = false
	_fade_out_rocket_whistle_3d()
	queue_free()


# ─── 视觉 UI 与 3D 窜天猴音频 ───

func _update_visual_ui() -> void:
	var show_ui := (_state == "alive")
	if _info_label:
		if show_ui:
			var tag := " [冲线!]" if _offside_rushing else ""
			_info_label.text = (("[精英] " if is_elite else "") + display_name + tag)
			_info_label.visible = true
		else:
			_info_label.visible = false
	if _hp_bar_root:
		_hp_bar_root.visible = show_ui
		for i in range(_pip_meshes.size()):
			_pip_meshes[i].material_override = _mat_pip_full if i < _hp else _mat_pip_empty
	_update_debug_ring_visibility()


func _orient_hp_bar_to_camera() -> void:
	if not _hp_bar_root or not _hp_bar_root.visible:
		return
	var vp := get_viewport()
	if not vp:
		return
	var cam := vp.get_camera_3d()
	if cam:
		_hp_bar_root.global_basis = cam.global_basis


func _spawn_floating_tag(text_str: String, col: Color) -> void:
	var lbl := Label3D.new()
	lbl.text = text_str
	lbl.font_size = 38
	lbl.outline_size = 10
	lbl.modulate = col
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	var parent := get_parent() if get_parent() else self
	parent.add_child(lbl)
	lbl.global_position = global_position + Vector3(0.0, 1.65, 0.0)

	var tw := lbl.create_tween().set_parallel(true)
	tw.tween_property(lbl, "global_position:y", lbl.global_position.y + 0.72, 0.58)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.58)
	tw.chain().tween_callback(func() -> void:
		if is_instance_valid(lbl):
			lbl.queue_free()
	)


func _play_sfx(event_id: String, vol_db: float = 0.0, pitch_mul: float = 1.0) -> void:
	var am := get_node_or_null("/root/AudioManager")
	if am and am.has_method("play_sfx"):
		am.call("play_sfx", event_id, vol_db, pitch_mul)


func _start_rocket_whistle_3d() -> void:
	if not _rocket_player_3d:
		return
	var am := get_node_or_null("/root/AudioManager")
	if am == null or (am.has_method("is_audio_suppressed") and bool(am.call("is_audio_suppressed"))):
		return
	if not am.has_method("get_random_stream"):
		return
	var stream := am.call("get_random_stream", "enemy_launch_rocket") as AudioStream
	if stream == null:
		return
	_rocket_player_3d.stream = stream
	_rocket_player_3d.bus = &"Impact" if AudioServer.get_bus_index("Impact") >= 0 else &"Master"
	_rocket_player_3d.pitch_scale = (0.94 if is_elite else 1.02) * randf_range(0.96, 1.04)
	_rocket_player_3d.volume_db = -14.0
	_rocket_player_3d.play()
	_rocket_fade_active = false
	_rocket_ramp_active = true
	_rocket_ramp_start_usec = Time.get_ticks_usec()


func _fade_out_rocket_whistle_3d() -> void:
	if not _rocket_player_3d or not _rocket_player_3d.playing:
		_rocket_ramp_active = false
		_rocket_fade_active = false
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
		_rocket_player_3d.volume_db = lerpf(-14.0, 1.8, smoothstep(0.0, 1.0, t))
		if t >= 1.0:
			_rocket_ramp_active = false
	elif _rocket_fade_active:
		var ft := clampf(float(now_usec - _rocket_fade_start_usec) / 180000.0, 0.0, 1.0)
		_rocket_player_3d.volume_db = lerpf(_rocket_fade_from_db, -36.0, ft)
		if ft >= 1.0:
			_rocket_fade_active = false
			_rocket_player_3d.stop()
