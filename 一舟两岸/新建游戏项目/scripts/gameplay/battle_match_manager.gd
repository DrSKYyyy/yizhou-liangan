class_name BattleMatchManager
extends Node3D
## 《一舟两岸》完整对局总控协调器
## 职责：
## 1. 统一创建并挂载 RiverGridManager、WatergateController、P2Commander、BattleHUD 与实体容器；
## 2. 开局将 4 个港湾的 4 艘初始横向小船生成为正式 BoatEntity（己方控制，一船一人）；
## 3. 波次刷船（从上游闸外生成敌船+敌兵顺流进门，随时间递增加入精英与多船波次）；
## 4. 水流定时驱动、船只清空敌兵自动转无主/救回俘虏、底边防线 3 点耐久扣血检测；
## 5. 汤和血量/受击/落水扣血复活、站在无主船上触发 TANGHE_TEMP 并支持 F 键沿朝向临时划行；
## 6. 掉落回血药包拾取、坚守倒计时胜利与阵亡/防线归零失败判定、一键重开。

signal match_started()
signal match_ended(victory: bool, reason: String)

var battle_map: Node3D = null
var tanghe_actor: Node3D = null
var camera: Camera3D = null
var balance: GameplayBalance = null

var grid_manager: RiverGridManager = null
var watergate_ctrl: WatergateController = null
var p2_commander: P2Commander = null
var hud: BattleHUD = null

var _boats_root: Node3D = null
var _enemies_root: Node3D = null
var _crews_root: Node3D = null
var _pickups_root: Node3D = null

# 对局运行态
var match_active: bool = false
var elapsed_sec: float = 0.0
var remaining_sec: float = 180.0
var defense_hp: int = 3
var tanghe_hp: int = 5
var kill_count: int = 0

var _current_timer: float = 7.5
var _wave_timer: float = 4.0
var _wave_index: int = 0
var _tanghe_hurt_inv_timer: float = 0.0
var _tanghe_temp_row_cd: float = 0.0
var _tanghe_was_in_water: bool = false
var _tanghe_standing_boat: BoatEntity = null
var _tanghe_rowing_mode: bool = false
var _boat_clean_check_timer: float = 0.0

# 场上可拾取药包列表：{ "node": Node3D, "life": float }
var _potions: Array[Dictionary] = []


func setup(
	p_battle_map: Node3D,
	p_tanghe: Node3D = null,
	p_camera: Camera3D = null,
	p_balance: GameplayBalance = null
) -> void:
	battle_map = p_battle_map
	balance = p_balance if p_balance != null else GameplayBalance.new()

	if p_tanghe != null:
		tanghe_actor = p_tanghe
	elif battle_map != null:
		tanghe_actor = battle_map.get_node_or_null("Stage/ScaleReferenceUnits/TangHe_Actor") as Node3D

	if p_camera != null:
		camera = p_camera
	elif battle_map != null:
		camera = battle_map.get_node_or_null("BattleCamera") as Camera3D

	_ensure_subsystems()
	_hide_reference_ferries()
	_configure_tanghe_actor()
	start_new_match()


func _ensure_subsystems() -> void:
	if _boats_root == null:
		_boats_root = Node3D.new()
		_boats_root.name = "BoatsRoot"
		add_child(_boats_root)
	if _enemies_root == null:
		_enemies_root = Node3D.new()
		_enemies_root.name = "EnemiesRoot"
		add_child(_enemies_root)
	if _crews_root == null:
		_crews_root = Node3D.new()
		_crews_root.name = "CrewsRoot"
		add_child(_crews_root)
	if _pickups_root == null:
		_pickups_root = Node3D.new()
		_pickups_root.name = "PickupsRoot"
		add_child(_pickups_root)

	if grid_manager == null:
		grid_manager = RiverGridManager.new()
		grid_manager.name = "RiverGridManager"
		add_child(grid_manager)
		grid_manager.boat_exited_downstream.connect(_on_boat_exited_downstream)

	if watergate_ctrl == null:
		watergate_ctrl = WatergateController.new()
		watergate_ctrl.name = "WatergateController"
		add_child(watergate_ctrl)
		watergate_ctrl.gate_hp_changed.connect(_on_gate_hp_changed)
		watergate_ctrl.gate_state_changed.connect(_on_gate_state_changed)
		watergate_ctrl.gate_destroyed.connect(_on_gate_destroyed)
		watergate_ctrl.gate_crushed_targets.connect(_on_gate_crushed)

	if p2_commander == null:
		p2_commander = P2Commander.new()
		p2_commander.name = "P2Commander"
		add_child(p2_commander)
		p2_commander.selection_hint_changed.connect(_on_p2_hint_changed)

	if hud == null:
		hud = BattleHUD.new()
		hud.name = "BattleHUD"
		add_child(hud)
		hud.restart_requested.connect(restart_match)


func _hide_reference_ferries() -> void:
	if battle_map == null:
		return
	var refs := battle_map.get_node_or_null("Stage/ScaleReferenceUnits")
	if refs == null:
		return
	for c in refs.get_children():
		if c.name.begins_with("RefFerry_") and c is Node3D:
			(c as Node3D).visible = false
			# 禁用参考静态船碰撞，避免与正式 BoatEntity 重叠
			_disable_colliders_recursive(c)


func _disable_colliders_recursive(node: Node) -> void:
	if node is CollisionShape3D:
		(node as CollisionShape3D).disabled = true
	for child in node.get_children():
		_disable_colliders_recursive(child)


func _configure_tanghe_actor() -> void:
	if not is_instance_valid(tanghe_actor):
		return
	if not tanghe_actor.is_in_group("player_tanghe"):
		tanghe_actor.add_to_group("player_tanghe")
	if tanghe_actor.has_signal("tanghe_fell_in_water") and not tanghe_actor.is_connected("tanghe_fell_in_water", _on_tanghe_fell_in_water):
		tanghe_actor.connect("tanghe_fell_in_water", _on_tanghe_fell_in_water)
	if balance != null and absf(balance.tanghe_speed_scale - 1.0) > 0.001:
		var base_move = tanghe_actor.get("move_speed")
		var base_sprint = tanghe_actor.get("sprint_speed")
		if base_move is float:
			tanghe_actor.set("move_speed", float(base_move) * balance.tanghe_speed_scale)
		if base_sprint is float:
			tanghe_actor.set("sprint_speed", float(base_sprint) * balance.tanghe_speed_scale)


# ─── 开局与重开 ───

func start_new_match() -> void:
	_clear_dynamic_entities()

	grid_manager.initialize(battle_map, balance)
	watergate_ctrl.setup(battle_map, grid_manager, balance)
	p2_commander.setup(grid_manager, balance, watergate_ctrl, camera, _crews_root)
	p2_commander.enabled = true

	elapsed_sec = 0.0
	remaining_sec = balance.match_survive_duration
	defense_hp = balance.defense_line_max_hp
	tanghe_hp = balance.tanghe_max_hp
	kill_count = 0
	_current_timer = balance.river_current_interval
	_wave_timer = balance.first_wave_delay
	_wave_index = 0
	_tanghe_hurt_inv_timer = 0.0
	_tanghe_temp_row_cd = 0.0
	_tanghe_was_in_water = false
	_tanghe_standing_boat = null
	_exit_tanghe_rowing_mode(false)
	match_active = true

	_spawn_initial_harbor_boats()
	_reset_tanghe_position()

	hud.hide_result()
	hud.update_tanghe_hp(tanghe_hp, balance.tanghe_max_hp)
	hud.update_defense_hp(defense_hp, balance.defense_line_max_hp)
	hud.update_watergate(watergate_ctrl.hp, watergate_ctrl.max_hp, watergate_ctrl.is_open, watergate_ctrl.is_destroyed)
	hud.update_countdown(remaining_sec, _current_timer, false)
	hud.show_alert("倭寇将至北水闸！死守永昌堡直至援军抵达！", 3.0)
	match_started.emit()


func restart_match() -> void:
	start_new_match()


func _clear_dynamic_entities() -> void:
	for root_n in [_boats_root, _enemies_root, _crews_root, _pickups_root]:
		if root_n != null:
			for c in root_n.get_children():
				c.queue_free()
	_potions.clear()


func _spawn_initial_harbor_boats() -> void:
	## 在 4 个 2×3 港湾小本营中各生成 1 艘初始横向己方小船（一船一人，横停中间行可直接沿轴向出港）
	for hid in grid_manager.get_all_harbor_ids():
		var h: Dictionary = grid_manager.harbor_definitions[hid]
		var cs := int(h.get("col_start", 0))
		var rs := int(h.get("row_start", 0))
		var anchor := Vector2i(cs, rs + 1)
		_spawn_boat(anchor, BoatEntity.Orientation.HORIZONTAL, BoatEntity.OwnerState.ALLY, "InitBoat_" + hid)


func _reset_tanghe_position() -> void:
	if not is_instance_valid(tanghe_actor):
		return
	if tanghe_actor.has_method("revive"):
		tanghe_actor.call("revive", false)
	var pos: Vector3
	if not grid_manager.central_pier_cells.is_empty():
		var spawn_cell := grid_manager.central_pier_cells[grid_manager.central_pier_cells.size() / 2]
		pos = grid_manager.grid_to_world(spawn_cell, grid_manager.pier_top_y + 0.05)
	elif not grid_manager.get_all_boats().is_empty():
		# 无中心岛格局：开局稳稳站立在西北港湾初始己方渡船甲板中央，绝不落水
		var first_boat: Node3D = grid_manager.get_all_boats()[0]
		pos = first_boat.global_position + Vector3(0.0, grid_manager.deck_y + 0.08, 0.0)
	else:
		var spawn_cell := Vector2i(grid_manager.grid_cols / 2, grid_manager.grid_rows / 2)
		pos = grid_manager.grid_to_world(spawn_cell, grid_manager.bank_y + 0.05)
	if tanghe_actor.has_method("teleport_to"):
		tanghe_actor.call("teleport_to", pos)
	else:
		tanghe_actor.global_position = pos


func _spawn_boat(anchor: Vector2i, orient: int, initial_owner: int, p_id: String = "") -> BoatEntity:
	var boat := BoatEntity.new()
	boat.name = p_id if p_id != "" else ("Boat_%d" % Time.get_ticks_msec())
	_boats_root.add_child(boat)
	boat.setup(grid_manager, balance, anchor, orient, initial_owner, boat.name)
	if not grid_manager.register_boat(boat):
		boat.queue_free()
		return null
	boat.captive_executed.connect(_on_boat_captive_executed)
	boat.captive_rescued.connect(_on_boat_captive_rescued)
	boat.owner_state_changed.connect(_on_boat_owner_changed)
	return boat


# ─── 主循环：倒计时、水流、波次刷船、汤和互动与药包拾取 ───

func _physics_process(delta: float) -> void:
	if not match_active:
		return

	elapsed_sec += delta
	remaining_sec = maxf(remaining_sec - delta, 0.0)

	if _tanghe_hurt_inv_timer > 0.0:
		_tanghe_hurt_inv_timer = maxf(_tanghe_hurt_inv_timer - delta, 0.0)
	if _tanghe_temp_row_cd > 0.0:
		_tanghe_temp_row_cd = maxf(_tanghe_temp_row_cd - delta, 0.0)

	# 1. 坚守倒计时归零 -> 胜利！
	if remaining_sec <= 0.0:
		_finish_match(true, "成功坚守至援军抵达，永昌堡城防合拢！")
		return

	# 2. 单向水流周期驱动
	_current_timer -= delta
	if _current_timer <= 0.0:
		_current_timer = balance.river_current_interval
		grid_manager.trigger_river_current()

	# 3. 波次刷船驱动
	_wave_timer -= delta
	if _wave_timer <= 0.0:
		_spawn_enemy_wave()
		_wave_timer = balance.get_wave_interval_at(elapsed_sec)

	# 4. 定期核验船上敌兵清空状态（触发救俘虏或转无主）
	_boat_clean_check_timer += delta
	if _boat_clean_check_timer >= 0.25:
		_boat_clean_check_timer = 0.0
		_sync_boat_enemy_clearance()

	# 5. 汤和落水检测 & 临时控船（无主船）检测
	_update_tanghe_interactions()

	# 6. 回血药包旋转、过期与拾取检测
	_update_potions(delta)

	# 7. 更新 HUD
	var warn := _current_timer <= balance.river_current_warning_lead
	hud.update_countdown(remaining_sec, _current_timer, warn)
	_refresh_hud_counts()


func _unhandled_input(event: InputEvent) -> void:
	if not match_active:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kc := (event as InputEventKey).keycode
		# 汤和站立无主船（TANGHE_TEMP）时：按 E 切入/退出临时控船模式（WASD 沿轴向划行 + Q 旋转 90°）
		if kc == KEY_E:
			if _tanghe_rowing_mode:
				_exit_tanghe_rowing_mode(true)
				get_viewport().set_input_as_handled()
			elif _can_enter_tanghe_rowing():
				_enter_tanghe_rowing_mode()
				get_viewport().set_input_as_handled()
		elif _tanghe_rowing_mode:
			match kc:
				KEY_Q:
					_try_tanghe_temp_rotate()
					get_viewport().set_input_as_handled()
				KEY_W, KEY_UP:
					_try_tanghe_temp_row_dir(Vector2i(0, -1))
					get_viewport().set_input_as_handled()
				KEY_S, KEY_DOWN:
					_try_tanghe_temp_row_dir(Vector2i(0, 1))
					get_viewport().set_input_as_handled()
				KEY_A, KEY_LEFT:
					_try_tanghe_temp_row_dir(Vector2i(-1, 0))
					get_viewport().set_input_as_handled()
				KEY_D, KEY_RIGHT:
					_try_tanghe_temp_row_dir(Vector2i(1, 0))
					get_viewport().set_input_as_handled()


func _can_enter_tanghe_rowing() -> bool:
	return (
		is_instance_valid(_tanghe_standing_boat)
		and is_instance_valid(tanghe_actor)
		and _tanghe_standing_boat.owner_state == BoatEntity.OwnerState.TANGHE_TEMP
		and not bool(tanghe_actor.call("is_dead"))
	)


func _enter_tanghe_rowing_mode() -> void:
	_tanghe_rowing_mode = true
	if is_instance_valid(tanghe_actor):
		tanghe_actor.set("player_controlled", false)
	if hud:
		hud.show_alert("汤和临时控船：[WASD]沿轴向划船 | [Q]90°旋转 | [E]退出控船", 2.6)


func _exit_tanghe_rowing_mode(restore_control: bool = true) -> void:
	var was_rowing := _tanghe_rowing_mode
	_tanghe_rowing_mode = false
	if restore_control and is_instance_valid(tanghe_actor):
		tanghe_actor.set("player_controlled", true)
	if was_rowing and restore_control and hud:
		hud.show_alert("汤和已退出临时控船，恢复自由战斗", 1.6)


func _try_tanghe_temp_row_dir(input_dir: Vector2i) -> void:
	if _tanghe_temp_row_cd > 0.0 or not _can_enter_tanghe_rowing():
		return
	if _tanghe_standing_boat.is_busy():
		return
	var axis := _tanghe_standing_boat.get_axis_dir()
	var step_sign := 0
	if axis == Vector2i(0, 1):
		step_sign = input_dir.y
	else:
		step_sign = input_dir.x
	if step_sign == 0:
		return
	var target_anc := _tanghe_standing_boat.get_anchor_cell() + axis * step_sign
	if _tanghe_standing_boat.command_sail_to(target_anc):
		_tanghe_temp_row_cd = balance.tanghe_temp_row_cooldown


func _try_tanghe_temp_rotate() -> void:
	if _tanghe_temp_row_cd > 0.0 or not _can_enter_tanghe_rowing():
		return
	if _tanghe_standing_boat.is_busy():
		return
	if _tanghe_standing_boat.command_rotate_90():
		_tanghe_temp_row_cd = balance.tanghe_temp_row_cooldown * 0.8


func _on_tanghe_fell_in_water(fall_pos: Vector3) -> void:
	if not match_active:
		return
	_tanghe_was_in_water = true
	_exit_tanghe_rowing_mode(true)
	_apply_damage_to_tanghe(balance.tanghe_water_fall_damage, "落水呛伤")
	if is_instance_valid(tanghe_actor) and grid_manager:
		var safe_bank := grid_manager.get_nearest_safe_bank_world(fall_pos)
		if tanghe_actor.has_method("set_safe_respawn_pos"):
			tanghe_actor.call("set_safe_respawn_pos", safe_bank)
		else:
			tanghe_actor.set("_last_safe_pos", safe_bank)


func _update_tanghe_interactions() -> void:
	if not is_instance_valid(tanghe_actor):
		return

	# 1. 兜底检测汤和落水边沿（若信号未接通时仍能生效）
	var in_water_now := bool(tanghe_actor.get("_in_water"))
	if in_water_now and not _tanghe_was_in_water:
		_on_tanghe_fell_in_water(tanghe_actor.global_position)
	elif not in_water_now:
		_tanghe_was_in_water = false

	# 2. 检测汤和是否站在无主船上（切换 TANGHE_TEMP）
	var cell := grid_manager.world_to_grid(tanghe_actor.global_position)
	var b := grid_manager.get_boat_at_cell(cell) as BoatEntity
	var on_deck := (b != null and tanghe_actor.global_position.y <= grid_manager.deck_y + 0.55 and tanghe_actor.global_position.y >= grid_manager.deck_y - 0.35)
	var new_standing: BoatEntity = b if on_deck else null

	if new_standing != _tanghe_standing_boat:
		if is_instance_valid(_tanghe_standing_boat):
			_tanghe_standing_boat.set_tanghe_standing(false)
		_tanghe_standing_boat = new_standing
		if is_instance_valid(_tanghe_standing_boat):
			_tanghe_standing_boat.set_tanghe_standing(true)
			if _tanghe_standing_boat.owner_state == BoatEntity.OwnerState.TANGHE_TEMP and hud:
				hud.show_alert("踏上无主船！按 [E] 临时控船（WASD 划行 / Q 旋转）", 2.2)

	if _tanghe_rowing_mode and not _can_enter_tanghe_rowing():
		_exit_tanghe_rowing_mode(true)


# ─── 波次刷船与敌兵生成 ───

func _spawn_enemy_wave() -> void:
	var cur_enemies := _count_alive_enemies()
	var cur_enemy_boats := _count_enemy_boats()
	if cur_enemies >= balance.max_concurrent_enemies or cur_enemy_boats >= balance.max_concurrent_enemy_boats:
		return

	_wave_index += 1
	var boat_count := balance.get_wave_boat_count_at(elapsed_sec)
	var elite_chance := balance.get_elite_chance_at(elapsed_sec)

	var candidate_cols: Array[int] = grid_manager.watergate_cols.duplicate()
	candidate_cols.shuffle()

	var spawned := 0
	for col in candidate_cols:
		if spawned >= boat_count:
			break
		var anchor := Vector2i(col, grid_manager.upstream_row_start)
		var cells: Array[Vector2i] = [anchor, anchor + Vector2i(0, 1)]
		if not grid_manager.are_cells_free_for_boat(cells, null, false):
			continue
		var boat := _spawn_boat(anchor, BoatEntity.Orientation.VERTICAL, BoatEntity.OwnerState.ENEMY, "EnemyBoat_W%d_%d" % [_wave_index, spawned])
		if boat == null:
			continue

		var spawn_elite := randf() < elite_chance
		var e_pos := boat.global_position + Vector3(0.0, grid_manager.deck_y, 0.45)
		_spawn_enemy_raider(e_pos, spawn_elite)

		# 后期强船概率搭载第 2 名普通敌兵
		if elapsed_sec >= balance.elite_unlock_time and randf() < 0.38 and _count_alive_enemies() < balance.max_concurrent_enemies:
			var e2_pos := boat.global_position + Vector3(0.0, grid_manager.deck_y, -0.75)
			_spawn_enemy_raider(e2_pos, false)
		spawned += 1


func _spawn_enemy_raider(world_pos: Vector3, is_elite: bool) -> EnemyRaider:
	var enemy := EnemyRaider.new()
	enemy.name = ("EliteRaider_%d" if is_elite else "Raider_%d") % Time.get_ticks_msec()
	_enemies_root.add_child(enemy)
	enemy.setup(grid_manager, balance, watergate_ctrl, tanghe_actor, is_elite, world_pos)
	enemy.enemy_died.connect(_on_enemy_died)
	enemy.enemy_breached_defense.connect(_on_enemy_breached_defense)
	enemy.enemy_hit_tanghe.connect(_on_enemy_hit_tanghe)
	enemy.potion_requested.connect(_on_potion_requested)
	return enemy


func _sync_boat_enemy_clearance() -> void:
	var alive_enemies: Array[EnemyRaider] = []
	for n in get_tree().get_nodes_in_group("combat_enemies"):
		if is_instance_valid(n) and n is EnemyRaider and (n as EnemyRaider).is_alive_target():
			alive_enemies.append(n as EnemyRaider)

	for bn in grid_manager.get_all_boats():
		var boat := bn as BoatEntity
		if boat == null:
			continue
		if boat.owner_state != BoatEntity.OwnerState.ENEMY and boat.owner_state != BoatEntity.OwnerState.CAPTIVE_COUNTDOWN:
			continue
		var has_enemy_on_boat := false
		for e in alive_enemies:
			if boat.is_world_pos_on_deck(e.global_position, 0.28):
				has_enemy_on_boat = true
				break
		if not has_enemy_on_boat:
			boat.on_all_enemies_cleared()


# ─── 事件回调与胜负判定 ───

func _on_boat_exited_downstream(boat_node: Node3D) -> void:
	var boat := boat_node as BoatEntity
	if boat == null:
		return
	# 检查退场船上是否还载有存活敌兵 -> 触发居民区防线扣血！
	for n in get_tree().get_nodes_in_group("combat_enemies"):
		if is_instance_valid(n) and n is EnemyRaider:
			var er := n as EnemyRaider
			if er.is_alive_target() and boat.is_world_pos_on_deck(er.global_position, 0.45):
				var cost := balance.elite_breach_cost if er.is_elite else balance.normal_breach_cost
				er.queue_free()
				_damage_defense_line(cost, "敌兵乘船突破居民区防线！")
	if _tanghe_standing_boat == boat:
		_tanghe_standing_boat = null
	boat.queue_free()


func _on_enemy_died(_enemy: EnemyRaider, _by_water: bool, _drop_pos: Vector3) -> void:
	kill_count += 1
	_sync_boat_enemy_clearance()


func _on_enemy_breached_defense(_enemy: EnemyRaider, breach_cost: int) -> void:
	_damage_defense_line(breach_cost, "倭寇突破下边缘居民区防线！")


func _on_enemy_hit_tanghe(_enemy: EnemyRaider, damage: int, knock_dir: Vector3) -> void:
	_apply_damage_to_tanghe(damage, "受敌斩伤", knock_dir)


func _apply_damage_to_tanghe(damage: int, reason: String, knock_dir: Vector3 = Vector3.ZERO) -> void:
	if not match_active or damage <= 0 or _tanghe_hurt_inv_timer > 0.0:
		return
	if is_instance_valid(tanghe_actor) and tanghe_actor.has_method("is_invincible") and bool(tanghe_actor.call("is_invincible")):
		# 触发 L 键无敌闪避视觉星芒与清脆叮响，且不扣血
		if tanghe_actor.has_method("apply_enemy_damage"):
			tanghe_actor.call("apply_enemy_damage", damage, knock_dir, reason)
		elif tanghe_actor.has_method("trigger_hurt"):
			tanghe_actor.call("trigger_hurt")
		return
	tanghe_hp = maxi(tanghe_hp - damage, 0)
	_tanghe_hurt_inv_timer = balance.tanghe_hurt_invincible_sec
	hud.update_tanghe_hp(tanghe_hp, balance.tanghe_max_hp)
	if is_instance_valid(tanghe_actor):
		if tanghe_hp <= 0:
			_exit_tanghe_rowing_mode(false)
			if tanghe_actor.has_method("trigger_death"):
				tanghe_actor.call("trigger_death")
			_finish_match(false, "汤和力战阵亡！")
		else:
			if tanghe_actor.has_method("apply_enemy_damage"):
				tanghe_actor.call("apply_enemy_damage", damage, knock_dir, reason)
			elif tanghe_actor.has_method("trigger_hurt"):
				tanghe_actor.call("trigger_hurt")


func _damage_defense_line(cost: int, alert_msg: String) -> void:
	if not match_active or cost <= 0:
		return
	defense_hp = maxi(defense_hp - cost, 0)
	hud.update_defense_hp(defense_hp, balance.defense_line_max_hp)
	hud.show_alert("⚠ %s（防线剩余 %d/%d）" % [alert_msg, defense_hp, balance.defense_line_max_hp], 3.0)
	if defense_hp <= 0:
		_finish_match(false, "居民区防线耐久耗尽，永昌堡失守！")


func _on_boat_captive_executed(_boat: BoatEntity) -> void:
	hud.show_alert("⚠ 未能及时救回俘虏，一名船手遇害！", 2.8)


func _on_boat_captive_rescued(_boat: BoatEntity) -> void:
	hud.show_alert("✓ 成功救回俘虏，船只控制权回归己方！", 2.4)


func _on_boat_owner_changed(_boat: BoatEntity, _old_s: int, new_s: int) -> void:
	if new_s == BoatEntity.OwnerState.CAPTIVE_COUNTDOWN:
		hud.show_alert("⚠ 己方船只遭敌占领！快救回俘虏船手！", 2.8)


func _on_gate_hp_changed(hp: int, max_hp: int) -> void:
	hud.update_watergate(hp, max_hp, watergate_ctrl.is_open, watergate_ctrl.is_destroyed)


func _on_gate_state_changed(is_open: bool, is_destroyed: bool) -> void:
	hud.update_watergate(watergate_ctrl.hp, watergate_ctrl.max_hp, is_open, is_destroyed)


func _on_gate_destroyed() -> void:
	hud.show_alert("⚠ 北水闸已被敌军拆毁，永久常开！", 3.2)


func _on_gate_crushed(enemy_hits: int, boat_clamped: bool) -> void:
	if enemy_hits > 0:
		hud.show_alert("北水闸关门夹伤 %d 名敌兵！" % enemy_hits, 2.0)
	elif boat_clamped:
		hud.show_alert("北水闸强夹敌船，闸门承受反伤！", 2.0)


func _on_p2_hint_changed(hint_text: String) -> void:
	if hud:
		hud.set_p2_hint(hint_text)


# ─── 回血药包生成与拾取 ───

func _on_potion_requested(world_pos: Vector3, _is_elite_drop: bool) -> void:
	var p_root := Node3D.new()
	p_root.name = "HealPotion_%d" % Time.get_ticks_msec()
	p_root.global_position = world_pos + Vector3(0.0, 0.35, 0.0)

	var body := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.24
	sph.height = 0.48
	body.mesh = sph
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.24, 0.96, 0.46, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(0.24, 0.96, 0.46)
	mat.emission_energy_multiplier = 1.6
	body.material_override = mat
	p_root.add_child(body)

	var lbl := Label3D.new()
	lbl.text = "+1 伤药"
	lbl.position = Vector3(0.0, 0.55, 0.0)
	lbl.font_size = 30
	lbl.outline_size = 8
	lbl.modulate = Color(0.45, 1.0, 0.62)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	p_root.add_child(lbl)

	_pickups_root.add_child(p_root)
	_potions.append({"node": p_root, "life": balance.potion_lifetime})


func _update_potions(delta: float) -> void:
	var t_pos := tanghe_actor.global_position if is_instance_valid(tanghe_actor) else Vector3(9999.0, 0.0, 9999.0)
	for i in range(_potions.size() - 1, -1, -1):
		var item: Dictionary = _potions[i]
		var n := item["node"] as Node3D
		if not is_instance_valid(n):
			_potions.remove_at(i)
			continue
		item["life"] = float(item["life"]) - delta
		n.rotation.y += delta * 2.4
		if float(item["life"]) <= 0.0:
			n.queue_free()
			_potions.remove_at(i)
			continue
		var d := Vector2(n.global_position.x - t_pos.x, n.global_position.z - t_pos.z).length()
		if d <= 1.15 and tanghe_hp < balance.tanghe_max_hp:
			tanghe_hp = mini(tanghe_hp + balance.potion_heal_amount, balance.tanghe_max_hp)
			hud.update_tanghe_hp(tanghe_hp, balance.tanghe_max_hp)
			hud.show_alert("拾取金疮药！汤和回复 +%d 血" % balance.potion_heal_amount, 1.8)
			var am := get_node_or_null("/root/AudioManager")
			if am and am.has_method("play_sfx"):
				am.call("play_sfx", "ui_click", 0.0, 1.25)
			n.queue_free()
			_potions.remove_at(i)


# ─── 结算与统计 ───

func _finish_match(victory: bool, reason: String) -> void:
	if not match_active:
		return
	match_active = false
	if p2_commander:
		p2_commander.enabled = false
		p2_commander.clear_selection()
	hud.show_result(victory, reason, kill_count, elapsed_sec)
	match_ended.emit(victory, reason)


func _count_alive_enemies() -> int:
	var cnt := 0
	for n in get_tree().get_nodes_in_group("combat_enemies"):
		if is_instance_valid(n) and n is EnemyRaider and (n as EnemyRaider).is_alive_target():
			cnt += 1
	return cnt


func _count_enemy_boats() -> int:
	var cnt := 0
	for bn in grid_manager.get_all_boats():
		var b := bn as BoatEntity
		if b != null and (b.owner_state == BoatEntity.OwnerState.ENEMY or b.owner_state == BoatEntity.OwnerState.CAPTIVE_COUNTDOWN):
			cnt += 1
	return cnt


func _refresh_hud_counts() -> void:
	var ally_boats := 0
	for bn in grid_manager.get_all_boats():
		var b := bn as BoatEntity
		if b != null and b.owner_state == BoatEntity.OwnerState.ALLY:
			ally_boats += 1
	hud.update_battle_stats(ally_boats, _count_alive_enemies(), kill_count)


# ─── 自动化冒烟测试与验收布景接口 ───

func run_smoke_test() -> Dictionary:
	## 一次性全链路冒烟验证（零报错、初始 4 船、P2 轴向查询+旋转+平移、水闸开关夹伤、A* 寻路与断路停步、敌船入闸、汤和受击、胜负结算）
	var results: Dictionary = {}
	var errors: Array[String] = []

	# 1. 验证开局 4 港湾 4 艘横向 ALLY 船
	var boats := grid_manager.get_all_boats()
	var init_ok := boats.size() == 4
	for bn in boats:
		var b := bn as BoatEntity
		if b == null or b.orientation != BoatEntity.Orientation.HORIZONTAL or b.owner_state != BoatEntity.OwnerState.ALLY or not b.has_stationed_crew():
			init_ok = false
	results["initial_4_harbor_boats"] = init_ok
	if not init_ok:
		errors.append("开局 4 港湾横向 ALLY 船校验失败: count=%d" % boats.size())

	# 2. P2 轴向可移动格查询 + 平移 + 90° 旋转
	var nw_boat: BoatEntity = null
	for bn in boats:
		if bn.name == "InitBoat_harbor_nw":
			nw_boat = bn as BoatEntity
			break
	var move_rot_ok := false
	if nw_boat != null:
		var anchors := grid_manager.get_axis_reachable_anchors(nw_boat)
		var nw_row := nw_boat.get_anchor_cell().y
		var target_anc := Vector2i(1, nw_row)
		var sailed := (target_anc in anchors) and nw_boat.command_sail_to(target_anc)
		var rotated := sailed and grid_manager.can_rotate_boat(nw_boat) and nw_boat.command_rotate_90()
		move_rot_ok = anchors.size() >= 3 and sailed and rotated and nw_boat.orientation == BoatEntity.Orientation.VERTICAL
	results["p2_axis_move_and_rotate"] = move_rot_ok
	if not move_rot_ok:
		errors.append("P2 轴向查询/平移/90°旋转失败")

	# 3. 船手 A* 动态寻路与断路停步
	var astar_ok := false
	var sw_boat: BoatEntity = null
	for bn in grid_manager.get_all_boats():
		if bn.name == "InitBoat_harbor_sw":
			sw_boat = bn as BoatEntity
			break
	if sw_boat != null:
		var sw_row := sw_boat.get_anchor_cell().y
		var bridge_boat := _spawn_boat(Vector2i(-1, sw_row), BoatEntity.Orientation.HORIZONTAL, BoatEntity.OwnerState.NEUTRAL, "SmokeNeutralBoat")
		var start_cell := grid_manager.get_harbor_dispatch_cell("harbor_sw")
		var sw_moved := sw_boat.command_sail_to(Vector2i(1, sw_row))
		if bridge_boat != null:
			grid_manager.unregister_boat(bridge_boat)
			bridge_boat.queue_free()
		var crew := CrewUnit.new()
		_crews_root.add_child(crew)
		crew.setup(grid_manager, balance, grid_manager.grid_to_world(start_cell, grid_manager.bank_y), sw_boat, sw_boat.get_anchor_cell())
		var blocked_when_cut := crew.is_blocked()
		var sw_back := sw_boat.command_sail_to(Vector2i(-2, sw_row))
		var unblocked_when_linked := not crew.is_blocked()
		astar_ok = sw_moved and blocked_when_cut and sw_back and unblocked_when_linked
		crew.queue_free()
	results["crew_astar_and_block_stop"] = astar_ok
	if not astar_ok:
		errors.append("船手 A* 动态寻路与断路停步校验失败")

	# 4. 上游敌船/敌兵刷新入闸 + 北水闸开关与夹伤
	var wave_gate_ok := false
	_spawn_enemy_wave()
	var enemies_before := _count_alive_enemies()
	var enemy_boats_before := _count_enemy_boats()
	# 推一次水流让敌船入闸，再放一名敌兵在闸门格测试关闸夹伤
	grid_manager.trigger_river_current()
	var gate_mid_col: int = grid_manager.watergate_cols[1]
	var gate_world := grid_manager.grid_to_world(Vector2i(gate_mid_col, grid_manager.watergate_row), grid_manager.deck_y)
	var gate_enemy := _spawn_enemy_raider(gate_world, false)
	var hp_before_crush := gate_enemy._hp
	var closed_ok := watergate_ctrl.toggle_gate()
	var hp_after_crush := gate_enemy._hp
	var opened_ok := true
	watergate_ctrl._toggle_cd = 0.0
	opened_ok = watergate_ctrl.toggle_gate()
	wave_gate_ok = (enemies_before >= 1 and enemy_boats_before >= 1 and closed_ok and (hp_after_crush < hp_before_crush) and opened_ok and watergate_ctrl.is_open)
	results["wave_spawn_and_watergate_crush"] = wave_gate_ok
	if not wave_gate_ok:
		errors.append("波次刷船或北水闸开关夹伤校验失败: e=%d eb=%d hp=%d->%d" % [enemies_before, enemy_boats_before, hp_before_crush, hp_after_crush])

	# 5. 汤和受击（含无敌帧免伤 + 正常扣血）与胜负结算全链路
	var combat_finish_ok := false
	var hp_init := tanghe_hp
	if is_instance_valid(tanghe_actor) and tanghe_actor.has_method("trigger_dodge"):
		tanghe_actor.call("trigger_dodge")
	_apply_damage_to_tanghe(1, "无敌帧测试", Vector3(0, 0, 1))
	var inv_blocked := (tanghe_hp == hp_init)
	# 清除无敌计时后再次受击应扣血
	if is_instance_valid(tanghe_actor):
		tanghe_actor.set("_invincible_timer", 0.0)
		tanghe_actor.set("_dodging", false)
	_tanghe_hurt_inv_timer = 0.0
	_apply_damage_to_tanghe(1, "受击扣血测试", Vector3(0, 0, 1))
	var hurt_applied := (tanghe_hp == hp_init - 1)
	# 测试防线扣血直至失败结算
	_damage_defense_line(balance.defense_line_max_hp, "冒烟防线归零测试")
	var defeat_ended := (not match_active) and (defense_hp == 0)
	# 测试重开与胜利结算
	restart_match()
	var restarted_ok := match_active and (defense_hp == balance.defense_line_max_hp) and (tanghe_hp == balance.tanghe_max_hp)
	_finish_match(true, "冒烟坚守胜利测试")
	var victory_ended := (not match_active)
	combat_finish_ok = inv_blocked and hurt_applied and defeat_ended and restarted_ok and victory_ended
	results["tanghe_damage_and_match_result"] = combat_finish_ok
	if not combat_finish_ok:
		errors.append("汤和受击/无敌帧/胜负结算/重开校验失败")

	results["passed"] = errors.is_empty()
	results["errors"] = errors
	return results


func setup_verify_shot_2() -> void:
	## 为实机截屏 2 布置清晰战况：选中西北己方船显示绿色轴向高亮格与悬停船影，同时两艘敌船/敌兵穿过北水闸入场交战
	# 1. 选西北初始船并预览向东滑入主河道的悬停船影
	var nw_boat: BoatEntity = null
	for bn in grid_manager.get_all_boats():
		if bn.name == "InitBoat_harbor_nw":
			nw_boat = bn as BoatEntity
			break
	if nw_boat != null and p2_commander != null:
		p2_commander.select_boat_for_control(nw_boat, Vector2i(2, nw_boat.get_anchor_cell().y))

	# 2. 在北水闸与主河道上段生成 2 艘敌船 + 敌兵（含 1 名精英倭寇）
	var gate_c1: int = grid_manager.watergate_cols[1] if grid_manager.watergate_cols.size() > 1 else 6
	var gate_c2: int = grid_manager.watergate_cols[grid_manager.watergate_cols.size() - 2] if grid_manager.watergate_cols.size() > 2 else 9
	var e_boat_1 := _spawn_boat(Vector2i(gate_c1, 1), BoatEntity.Orientation.VERTICAL, BoatEntity.OwnerState.ENEMY, "VerifyEnemyBoat_1")
	if e_boat_1 != null:
		_spawn_enemy_raider(e_boat_1.global_position + Vector3(0.0, grid_manager.deck_y, 0.55), true)
		_spawn_enemy_raider(e_boat_1.global_position + Vector3(0.0, grid_manager.deck_y, -0.75), false)
	var e_boat_2 := _spawn_boat(Vector2i(gate_c2, 0), BoatEntity.Orientation.VERTICAL, BoatEntity.OwnerState.ENEMY, "VerifyEnemyBoat_2")
	if e_boat_2 != null:
		_spawn_enemy_raider(e_boat_2.global_position + Vector3(0.0, grid_manager.deck_y, 0.35), false)

	if hud:
		hud.show_alert("敌船突破北水闸！P2 左键移船拼路，P1 汤和迎击倭寇！", 4.0)
	_refresh_hud_counts()
