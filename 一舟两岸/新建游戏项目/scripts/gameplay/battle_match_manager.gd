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

const HEAL_POTION_SCENE_PATH := "res://scenes/placeables/battle_props/heal_potion_pickup.tscn"
const CURRENT_ARROWS_SHADER_PATH := "res://assets/shaders/current_arrows_hd2d.gdshader"

var battle_map: Node3D = null
var tanghe_actor: Node3D = null
var camera: Camera3D = null
var balance: GameplayBalance = null

var grid_manager: RiverGridManager = null
var watergate_ctrl: WatergateController = null
var p2_commander: P2Commander = null
var hud: BattleHUD = null
var wall_banner_hud: WallBannerHUD = null
var story_overlay: StoryAndTutorialOverlay = null
var external_story_overlay: StoryAndTutorialOverlay = null
var return_to_menu_callback: Callable = Callable()
var _has_shown_intro_once: bool = false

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

var _current_timer: float = 18.0
var _wave_timer: float = 4.0
var _wave_index: int = 0
var _boat_spawn_seq: int = 0
var _enemy_spawn_seq: int = 0
var _spawn_seq_id: int = 0
var _gate_entry_check_timer: float = 0.0
var _tanghe_hurt_inv_timer: float = 0.0
var _tanghe_temp_row_cd: float = 0.0
var _tanghe_was_in_water: bool = false
var _tanghe_standing_boat: BoatEntity = null
var _tanghe_rowing_mode: bool = false
var _external_rowing_dir: Vector2 = Vector2.ZERO
var multiplatform_overlay: MultiplatformInputOverlay = null
var _boat_clean_check_timer: float = 0.0

# 场上可拾取药包列表：{ "node": Node3D, "life": float, "base_y": float, "phase": float }
var _potions: Array[Dictionary] = []

# UIX-05：主河道低频水流预警波带（Y = +0.07 m）
var _current_wave_mesh: MeshInstance3D = null
var _current_wave_mat: ShaderMaterial = null
var _current_wave_alpha: float = 0.0
var _current_wave_scroll: float = 0.0
var _current_surge_timer: float = 0.0
var _current_surge_duration: float = 1.35

# 俘虏状态边沿追踪（boat instance_id -> BoatEntity.CaptiveState）
var _boat_captive_states: Dictionary = {}


func setup(
	p_battle_map: Node3D,
	p_tanghe: Node3D = null,
	p_camera: Camera3D = null,
	p_balance: GameplayBalance = null,
	p_skip_intro: bool = false
) -> void:
	battle_map = p_battle_map
	balance = p_balance if p_balance != null else GameplayBalance.new()
	if p_skip_intro:
		_has_shown_intro_once = true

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

	if wall_banner_hud == null or not is_instance_valid(wall_banner_hud):
		var banner_parent: Node = battle_map if is_instance_valid(battle_map) else self
		var existing_banner := banner_parent.get_node_or_null("WallBannerHUD") as WallBannerHUD
		if existing_banner != null:
			wall_banner_hud = existing_banner
		else:
			wall_banner_hud = WallBannerHUD.new()
			wall_banner_hud.name = "WallBannerHUD"
			banner_parent.add_child(wall_banner_hud)

	if hud == null:
		hud = BattleHUD.new()
		hud.name = "BattleHUD"
		add_child(hud)
		hud.restart_requested.connect(restart_match)
		hud.tanghe_god_mode_toggled.connect(_on_tanghe_god_mode_toggled)
		hud.debug_spawn_small_boat_requested.connect(_on_debug_spawn_small_boat_requested)
		hud.debug_spawn_big_ship_requested.connect(_on_debug_spawn_big_ship_requested)
		hud.debug_spawn_one_hp_big_ship_requested.connect(_on_debug_spawn_one_hp_big_ship_requested)
		hud.camera_settings_changed.connect(_on_hud_camera_settings_changed)
		hud.camera_settings_reset_requested.connect(_on_hud_camera_settings_reset_requested)
		hud.open_tutorial_requested.connect(_on_hud_open_tutorial_requested)
		_sync_hud_camera_settings()

	if story_overlay == null:
		if external_story_overlay != null and is_instance_valid(external_story_overlay):
			story_overlay = external_story_overlay
		else:
			story_overlay = StoryAndTutorialOverlay.new()
			story_overlay.name = "StoryAndTutorialOverlay"
			add_child(story_overlay)
		if not story_overlay.intro_sequence_finished.is_connected(_on_intro_sequence_finished):
			story_overlay.intro_sequence_finished.connect(_on_intro_sequence_finished)
		if not story_overlay.tutorial_closed.is_connected(_on_tutorial_closed):
			story_overlay.tutorial_closed.connect(_on_tutorial_closed)
		if not story_overlay.restart_requested.is_connected(restart_match):
			story_overlay.restart_requested.connect(restart_match)
		if not story_overlay.return_to_menu_requested.is_connected(_on_return_to_menu_requested):
			story_overlay.return_to_menu_requested.connect(_on_return_to_menu_requested)

	if hud != null and wall_banner_hud != null and hud.has_method("bind_wall_banner_hud"):
		hud.bind_wall_banner_hud(wall_banner_hud)

	if multiplatform_overlay == null:
		multiplatform_overlay = MultiplatformInputOverlay.new()
		multiplatform_overlay.name = "MultiplatformInputOverlay"
		add_child(multiplatform_overlay)
	multiplatform_overlay.setup(battle_map, self, tanghe_actor, p2_commander, hud)

	if _current_wave_mesh == null:
		_build_current_wave_overlay()


func _build_current_wave_overlay() -> void:
	## R2.6：主河道水面（Y = +0.07 m）像素风大面积向下（+Z）流动箭头阵列指示器
	_current_wave_mesh = MeshInstance3D.new()
	_current_wave_mesh.name = "RiverCurrentWarningBand"
	var plane := PlaneMesh.new()
	plane.size = Vector2(39.4, 39.4)
	_current_wave_mesh.mesh = plane
	_current_wave_mesh.position = Vector3(0.0, 0.07, 0.0)
	_current_wave_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_current_wave_mesh.visible = false

	var sh := load(CURRENT_ARROWS_SHADER_PATH) as Shader if ResourceLoader.exists(CURRENT_ARROWS_SHADER_PATH) else null
	if sh == null:
		sh = Shader.new()
		sh.code = """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled;
uniform float alpha_strength : hint_range(0.0, 1.0) = 0.0;
uniform float scroll_offset = 0.0;
uniform float surge_mix : hint_range(0.0, 1.0) = 0.0;
uniform vec4 tint_color : source_color = vec4(0.76, 0.96, 1.0, 1.0);
uniform vec4 outline_color : source_color = vec4(0.06, 0.24, 0.32, 0.95);
uniform vec2 band_size = vec2(39.4, 39.4);
void fragment() {
	if (alpha_strength <= 0.005) { discard; }
	ALBEDO = tint_color.rgb;
	ALPHA = 0.35 * alpha_strength;
}
"""
	_current_wave_mat = ShaderMaterial.new()
	_current_wave_mat.shader = sh
	_current_wave_mat.render_priority = 4
	_current_wave_mat.set_shader_parameter("alpha_strength", 0.0)
	_current_wave_mat.set_shader_parameter("scroll_offset", 0.0)
	_current_wave_mat.set_shader_parameter("surge_mix", 0.0)
	_current_wave_mat.set_shader_parameter("tint_color", Color(0.76, 0.96, 1.0, 1.0))
	_current_wave_mat.set_shader_parameter("outline_color", Color(0.06, 0.24, 0.32, 0.95))
	_current_wave_mat.set_shader_parameter("band_size", Vector2(39.4, 39.4))
	_current_wave_mesh.material_override = _current_wave_mat
	add_child(_current_wave_mesh)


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
	if tanghe_actor.has_signal("ladder_prompt_changed") and not tanghe_actor.is_connected("ladder_prompt_changed", _on_tanghe_ladder_prompt_changed):
		tanghe_actor.connect("ladder_prompt_changed", _on_tanghe_ladder_prompt_changed)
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
	if is_instance_valid(tanghe_actor) and tanghe_actor.has_method("set_gameplay_grid_manager"):
		tanghe_actor.call("set_gameplay_grid_manager", grid_manager)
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
	_big_ships_spawned_count = 0
	_gate_entry_check_timer = 0.0
	_boat_clean_check_timer = 0.0
	_tanghe_hurt_inv_timer = 0.0
	_tanghe_temp_row_cd = 0.0
	_tanghe_was_in_water = false
	_tanghe_standing_boat = null
	_current_wave_alpha = 0.0
	_current_wave_scroll = 0.0
	_current_surge_timer = 0.0
	_current_surge_duration = maxf(balance.river_current_push_duration, 1.0)
	_boat_captive_states.clear()
	if _current_wave_mesh:
		_current_wave_mesh.visible = false
	if _current_wave_mat:
		_current_wave_mat.set_shader_parameter("alpha_strength", 0.0)
		_current_wave_mat.set_shader_parameter("scroll_offset", 0.0)
		_current_wave_mat.set_shader_parameter("surge_mix", 0.0)
	_set_map_river_surge(0.0)
	if is_instance_valid(battle_map) and battle_map.has_method("set_match_time_progress"):
		battle_map.call("set_match_time_progress", 0.0, true)
	_exit_tanghe_rowing_mode(false)
	match_active = true

	_spawn_initial_harbor_boats()
	_reset_tanghe_position()

	if wall_banner_hud != null and is_instance_valid(wall_banner_hud):
		wall_banner_hud.reset_visual_state()
	if story_overlay != null and is_instance_valid(story_overlay):
		story_overlay.hide_all()
	hud.hide_result()
	hud.update_tanghe_hp(tanghe_hp, balance.tanghe_max_hp)
	hud.update_defense_hp(defense_hp, balance.defense_line_max_hp)
	hud.update_watergate(watergate_ctrl.hp, watergate_ctrl.max_hp, watergate_ctrl.is_open, watergate_ctrl.is_destroyed)
	hud.update_countdown(remaining_sec, _current_timer, false, balance.enable_river_current)
	hud.show_alert("倭寇将至北水闸！死守永昌堡直至援军抵达！", 3.0)
	match_started.emit()

	# 首次正式交互进入对局时，自动暂停并依次播放古风开场序幕与一页式动态操作图鉴（重开或自动化测试自动跳过）
	if not _has_shown_intro_once and not _is_automated_cli_mode() and story_overlay != null:
		_has_shown_intro_once = true
		get_tree().paused = true
		story_overlay.show_opening_prologue()


func _is_automated_cli_mode() -> bool:
	if DisplayServer.get_name() == "headless":
		return true
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a == "--smoke-test-match" or a == "--capture-match-verify" or a == "--capture-vfx-verify" or a == "--capture-story-verify" or a == "--capture-pause-verify":
			return true
	return false


func _on_intro_sequence_finished() -> void:
	get_tree().paused = false


func _on_hud_open_tutorial_requested() -> void:
	if story_overlay != null and is_instance_valid(story_overlay):
		get_tree().paused = true
		story_overlay.show_tutorial_sheet(false)


func _on_tutorial_closed() -> void:
	get_tree().paused = false


func _on_return_to_menu_requested() -> void:
	get_tree().paused = false
	if return_to_menu_callback.is_valid():
		return_to_menu_callback.call()
		return
	if ResourceLoader.exists("res://scenes/main_menu.tscn"):
		get_tree().change_scene_to_file("res://scenes/main_menu.tscn")


func deactivate_for_menu() -> void:
	get_tree().paused = false
	match_active = false
	_exit_tanghe_rowing_mode(false)
	if p2_commander != null and is_instance_valid(p2_commander):
		p2_commander.enabled = false
		if p2_commander.has_method("clear_selection"):
			p2_commander.call("clear_selection")
	_clear_dynamic_entities()
	if _current_wave_mesh != null and is_instance_valid(_current_wave_mesh):
		_current_wave_mesh.visible = false
	if hud != null and is_instance_valid(hud):
		hud.visible = false
	if multiplatform_overlay != null and is_instance_valid(multiplatform_overlay):
		multiplatform_overlay.visible = false
	if wall_banner_hud != null and is_instance_valid(wall_banner_hud):
		wall_banner_hud.set_banners_visible(false)
	if story_overlay != null and is_instance_valid(story_overlay):
		story_overlay.hide_all()


func reactivate_from_menu() -> void:
	_has_shown_intro_once = true
	if hud != null and is_instance_valid(hud):
		hud.visible = true
	if multiplatform_overlay != null and is_instance_valid(multiplatform_overlay):
		multiplatform_overlay.visible = true
	if wall_banner_hud != null and is_instance_valid(wall_banner_hud):
		wall_banner_hud.set_banners_visible(true)
	start_new_match()


func restart_match() -> void:
	start_new_match()


func _next_spawn_seq() -> int:
	_spawn_seq_id += 1
	return _spawn_seq_id


func _clear_dynamic_entities() -> void:
	if p2_commander != null and p2_commander.has_method("clear_selection"):
		p2_commander.call("clear_selection")
	_tanghe_standing_boat = null
	if is_instance_valid(tanghe_actor):
		tanghe_actor.set("_riding_boat", null)
	for root_n in [_boats_root, _enemies_root, _crews_root, _pickups_root]:
		if root_n != null:
			for c in root_n.get_children():
				if grid_manager != null and is_instance_valid(grid_manager):
					for conn in grid_manager.grid_changed.get_connections():
						var cb: Callable = conn.get("callable", Callable())
						if cb.is_valid() and cb.get_object() == c:
							grid_manager.grid_changed.disconnect(cb)
				for grp in ["gameplay_boats", "big_ships", "combat_enemies", "crew_units"]:
					if c.is_in_group(grp):
						c.remove_from_group(grp)
				root_n.remove_child(c)
				c.queue_free()
	_potions.clear()


func _spawn_initial_harbor_boats() -> void:
	## 在左右居中 2 座水军营地（camp_west / camp_east）紧靠青石长廊处各生成 1 艘初始横向己方小船
	for hid in grid_manager.get_all_harbor_ids():
		var h: Dictionary = grid_manager.harbor_definitions[hid]
		var rs := int(h.get("row_start", 4))
		var re := int(h.get("row_end", 11))
		var mid_r := (rs + re) / 2
		var side := str(h.get("side", "west"))
		var default_facing := Vector2i(1, 0) if side == "west" else Vector2i(-1, 0)
		var default_bow := Vector2i(1, mid_r) if side == "west" else Vector2i(grid_manager.grid_cols - 2, mid_r)
		var facing_v: Vector2i = h.get("initial_ferry_facing", default_facing) as Vector2i
		var bow_v: Vector2i = h.get("initial_ferry_bow", default_bow) as Vector2i
		var b := _spawn_boat(bow_v, facing_v, BoatEntity.OwnerState.ALLY, "InitBoat_" + hid)
		if b != null:
			var crew := CrewUnit.new()
			crew.name = "InitCrew_" + hid
			_crews_root.add_child(crew)
			crew.setup_stationed_on_boat(grid_manager, balance, b)
			b.stationed_crew = crew
			b._refresh_status_visuals()


func _reset_tanghe_position() -> void:
	if not is_instance_valid(tanghe_actor):
		return
	if tanghe_actor.has_method("revive"):
		tanghe_actor.call("revive", false)
	var pos: Vector3
	var start_boat: BoatEntity = null
	for bn in grid_manager.get_all_boats():
		if bn.name == "InitBoat_camp_west" or bn.name == "InitBoat_harbor_sw":
			start_boat = bn as BoatEntity
			break
	if start_boat != null:
		# 玩家 1 初始出生点固定在西岸水军营地初始己方小船（InitBoat_camp_west）甲板上
		pos = start_boat.global_position + Vector3(0.0, grid_manager.deck_y + 0.08, 0.0)
	elif not grid_manager.get_all_boats().is_empty():
		var first_boat: Node3D = grid_manager.get_all_boats()[0]
		pos = first_boat.global_position + Vector3(0.0, grid_manager.deck_y + 0.08, 0.0)
	else:
		# 无己方船时兜底出生在西岸青石长廊中心（Y = 0.52 + 0.08）
		pos = Vector3(-21.5, grid_manager.get_corridor_y() + 0.08, 0.0)
	if tanghe_actor.has_method("teleport_to"):
		tanghe_actor.call("teleport_to", pos)
	else:
		tanghe_actor.global_position = pos


func _spawn_boat(
	bow_cell: Vector2i,
	facing: Vector2i,
	initial_owner: int,
	p_id: String = "",
	boat_length: int = 2,
	boat_width: int = 1
) -> BoatEntity:
	_boat_spawn_seq += 1
	var boat := BoatEntity.new()
	boat.name = p_id if p_id != "" else ("Boat_%d" % _boat_spawn_seq)
	_boats_root.add_child(boat)
	boat.setup(grid_manager, balance, bow_cell, facing, initial_owner, boat.name, boat_length, boat_width)
	if not grid_manager.register_boat(boat):
		push_warning("[BattleMatchManager] 船只注册失败并已清理: %s bow=%s facing=%s" % [boat.name, str(bow_cell), str(facing)])
		boat.queue_free()
		return null
	boat.captive_executed.connect(_on_boat_captive_executed)
	boat.captive_rescued.connect(_on_boat_captive_rescued)
	boat.owner_state_changed.connect(_on_boat_owner_changed)
	boat.boat_sinking_started.connect(_on_boat_sinking_started)
	boat.boat_sunk_finished.connect(_on_boat_sunk_finished)
	boat.big_ship_rower_ejected.connect(_on_big_ship_rower_ejected)
	return boat


# ─── 主循环：倒计时、水流、波次刷船、汤和互动与药包拾取 ───

func _physics_process(delta: float) -> void:
	if not match_active:
		return

	elapsed_sec += delta
	remaining_sec = maxf(remaining_sec - delta, 0.0)
	if is_instance_valid(battle_map) and battle_map.has_method("set_match_time_progress"):
		var time_progress := clampf(elapsed_sec / maxf(balance.match_survive_duration, 1.0), 0.0, 1.0)
		battle_map.call("set_match_time_progress", time_progress)

	if _tanghe_hurt_inv_timer > 0.0:
		_tanghe_hurt_inv_timer = maxf(_tanghe_hurt_inv_timer - delta, 0.0)
	if _tanghe_temp_row_cd > 0.0:
		_tanghe_temp_row_cd = maxf(_tanghe_temp_row_cd - delta, 0.0)

	# 1. 坚守倒计时归零 -> 胜利！
	if remaining_sec <= 0.0:
		_finish_match(true, "成功坚守至援军抵达，永昌堡城防合拢！")
		return

	# 2. 单向水流周期驱动（仅在 balance.enable_river_current 开启时生效）
	if balance.enable_river_current:
		_current_timer -= delta
		if _current_timer <= 0.0:
			_current_timer = balance.river_current_interval
			_current_surge_duration = maxf(balance.river_current_push_duration, 1.0)
			_current_surge_timer = _current_surge_duration
			grid_manager.trigger_river_current()
			_on_river_current_triggered()
	if _current_surge_timer > 0.0:
		_current_surge_timer = maxf(_current_surge_timer - delta, 0.0)
	_update_current_wave_visual(delta)

	# 3. 波次刷船、大船定时刷新、大船补位掌舵与闸外待命敌船入场驱动
	_wave_timer -= delta
	if _wave_timer <= 0.0:
		_spawn_enemy_wave()
		_wave_timer = balance.get_wave_interval_at(elapsed_sec)

	_check_scheduled_big_ship_spawn()
	_process_big_ship_helmsman_replacements()

	_gate_entry_check_timer += delta
	if _gate_entry_check_timer >= 0.35:
		_gate_entry_check_timer = 0.0
		_process_pending_gate_entries()

	# 4. 定期核验船上敌兵清空状态（触发救俘虏或转无主）、整船越线突破与俘虏砍绳即时反馈
	_boat_clean_check_timer += delta
	if _boat_clean_check_timer >= 0.25:
		_boat_clean_check_timer = 0.0
		_sync_boat_enemy_clearance()
	_check_boats_breached_defense_line()
	_poll_captive_rescue_transitions()

	# 5. 汤和落水检测 & 临时控船（无主船）检测
	_update_tanghe_interactions()

	# 6. 回血药包旋转、过期与拾取检测
	_update_potions(delta)

	# 7. 更新 HUD
	var warn := balance.enable_river_current and (_current_timer <= balance.river_current_warning_lead)
	hud.update_countdown(remaining_sec, _current_timer, warn, balance.enable_river_current)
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


func _format_temp_row_enter_hint(prefix: String) -> String:
	if MultiplatformInputOverlay.has_any_real_gamepad():
		return prefix + "按 [Select/视图键 或 按下左摇杆(L3)] 临时控船（左摇杆划行 / L1 旋转）"
	if OS.has_feature("android") or OS.has_feature("ios") or DisplayServer.is_touchscreen_available():
		return prefix + "点击右下角「舵」临时控船（摇杆划行 / 点「旋」旋转）"
	return prefix + "按 [E] 临时控船（WASD 划行 / Q 旋转）"


func _enter_tanghe_rowing_mode() -> void:
	_tanghe_rowing_mode = true
	if is_instance_valid(tanghe_actor):
		tanghe_actor.set("player_controlled", false)
	if hud:
		if MultiplatformInputOverlay.has_any_real_gamepad():
			hud.show_alert("汤和临时控船：[左摇杆/十字键]沿轴划船 | [L1]90°旋转 | [Select/L3]退出控船", 2.8)
		elif OS.has_feature("android") or OS.has_feature("ios") or DisplayServer.is_touchscreen_available():
			hud.show_alert("汤和临时控船：[左下摇杆]沿轴划行 | 点「旋」90°旋转 | 点「舵」退出控船", 2.8)
		else:
			hud.show_alert("汤和临时控船：[WASD]沿轴向划船 | [Q]90°旋转 | [E]退出控船", 2.6)


func _exit_tanghe_rowing_mode(restore_control: bool = true) -> void:
	var was_rowing := _tanghe_rowing_mode
	_tanghe_rowing_mode = false
	if restore_control and is_instance_valid(tanghe_actor):
		tanghe_actor.set("player_controlled", true)
	if was_rowing and restore_control and hud:
		hud.show_alert("汤和已退出临时控船，恢复自由战斗", 1.6)


func _try_tanghe_temp_row_dir(input_dir: Vector2i, is_hold: bool = false) -> void:
	if not _can_enter_tanghe_rowing():
		return
	if not is_hold and _tanghe_temp_row_cd > 0.0:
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
	var target_bow := _tanghe_standing_boat.get_bow_cell() + axis * step_sign
	if _tanghe_standing_boat.command_sail_to_bow(target_bow, false, false):
		_tanghe_temp_row_cd = 0.05 if is_hold else balance.tanghe_temp_row_cooldown


func is_tanghe_rowing_mode() -> bool:
	return _tanghe_rowing_mode


func can_tanghe_enter_rowing() -> bool:
	return _can_enter_tanghe_rowing()


func toggle_tanghe_temp_rowing() -> void:
	if not match_active:
		return
	if _tanghe_rowing_mode:
		_exit_tanghe_rowing_mode(true)
	elif _can_enter_tanghe_rowing():
		_enter_tanghe_rowing_mode()


func trigger_tanghe_temp_rotate() -> void:
	if not match_active or not _tanghe_rowing_mode:
		return
	_try_tanghe_temp_rotate()


func set_external_rowing_dir(dir: Vector2) -> void:
	_external_rowing_dir = dir


func _poll_tanghe_hold_rowing() -> void:
	## 玩家 1 按 E 进入临时控船后，长按方向键或推摇杆可持续沿船轴连贯移动
	if not _tanghe_rowing_mode or not _can_enter_tanghe_rowing():
		return
	if _tanghe_standing_boat.is_busy():
		return
	var dx := 0
	var dy := 0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		dy -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		dy += 1
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		dx -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		dx += 1
	if dx == 0 and dy == 0 and _external_rowing_dir.length() > 0.35:
		if absf(_external_rowing_dir.x) >= absf(_external_rowing_dir.y):
			dx = 1 if _external_rowing_dir.x > 0.0 else -1
		else:
			dy = 1 if _external_rowing_dir.y > 0.0 else -1
	if dx != 0 or dy != 0:
		_try_tanghe_temp_row_dir(Vector2i(dx, dy), true)


func _try_tanghe_temp_rotate() -> void:
	if _tanghe_temp_row_cd > 0.0 or not _can_enter_tanghe_rowing():
		return
	if _tanghe_standing_boat.is_busy():
		return
	if _tanghe_standing_boat.command_rotate_90(true):
		_tanghe_temp_row_cd = balance.tanghe_temp_row_cooldown * 0.8


func _on_tanghe_fell_in_water(fall_pos: Vector3) -> void:
	if not match_active:
		return
	_tanghe_was_in_water = true
	_exit_tanghe_rowing_mode(true)
	_apply_damage_to_tanghe(balance.tanghe_water_fall_damage, "落水呛伤")
	if is_instance_valid(tanghe_actor) and grid_manager:
		# 玩家落水优先复活在最近的己方船甲板；无己方船时兜底复活在西/东最近青石长廊中心（Y = 0.52 + 0.08）
		var has_ally_boat := false
		for bn in grid_manager.get_all_boats():
			var b := bn as BoatEntity
			if b != null and b.owner_state == BoatEntity.OwnerState.ALLY and not b.is_sinking:
				has_ally_boat = true
				break
		var safe_respawn := grid_manager.get_nearest_ally_boat_respawn_world(fall_pos)
		if not has_ally_boat:
			safe_respawn.y = grid_manager.get_corridor_y() + 0.08
		if tanghe_actor.has_method("set_safe_respawn_pos"):
			tanghe_actor.call("set_safe_respawn_pos", safe_respawn)
		else:
			tanghe_actor.set("_last_safe_pos", safe_respawn)


func _update_tanghe_interactions() -> void:
	if not is_instance_valid(tanghe_actor):
		return

	# 1. 兜底检测汤和落水边沿与复活落脚边沿（若信号未接通时仍能生效）
	var in_water_now := bool(tanghe_actor.get("_in_water"))
	if in_water_now and not _tanghe_was_in_water:
		_on_tanghe_fell_in_water(tanghe_actor.global_position)
	elif not in_water_now:
		if _tanghe_was_in_water:
			_tanghe_was_in_water = false
			_on_tanghe_respawned_from_water()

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
				hud.show_alert(_format_temp_row_enter_hint("踏上无主船！"), 2.4)
	elif is_instance_valid(_tanghe_standing_boat) and _tanghe_standing_boat.owner_state == BoatEntity.OwnerState.NEUTRAL and not _tanghe_standing_boat.is_big_ship and not _tanghe_standing_boat.is_sinking:
		# 玩家已站在敌船上且刚击杀船手转中立时，当帧立即接管为临时控船态（无需先下船再回来）
		_tanghe_standing_boat.set_tanghe_standing(true)
		if _tanghe_standing_boat.owner_state == BoatEntity.OwnerState.TANGHE_TEMP and hud:
			hud.show_alert(_format_temp_row_enter_hint("击杀敌方船手，夺得无主船！"), 2.4)

	if _tanghe_rowing_mode and not _can_enter_tanghe_rowing():
		_exit_tanghe_rowing_mode(true)
	elif _tanghe_rowing_mode:
		_poll_tanghe_hold_rowing()


# ─── 波次刷船、闸口平滑入场与敌兵生成 ───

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

	var south_facing := Vector2i(0, 1)
	var spawned := 0
	for col in candidate_cols:
		if spawned >= boat_count:
			break
		var gate_bow := Vector2i(col, grid_manager.watergate_row) # row = -1，占 (-1, -2)，船头朝南正对主河道
		var wait_bow := Vector2i(col, grid_manager.upstream_row_end) # row = -2，占 (-2, -3)，闸外待命位
		var entry_target_bow := Vector2i(col, 1) # 主河道入口稳妥停靠位（占 row 0..1，全船清晰可见）

		var spawn_bow := Vector2i(-999, -999)
		var can_enter_immediately := false

		if grid_manager.watergate_open:
			var gate_cells := BoatEntity.compute_cells_from_pose(gate_bow, south_facing, 2)
			var entry_cells := BoatEntity.compute_cells_from_pose(entry_target_bow, south_facing, 2)
			if grid_manager.are_cells_free_for_boat(gate_cells, null, false, true) and grid_manager.are_cells_free_for_boat(entry_cells, null, false, false):
				spawn_bow = gate_bow
				can_enter_immediately = true

		if spawn_bow == Vector2i(-999, -999):
			var wait_cells := BoatEntity.compute_cells_from_pose(wait_bow, south_facing, 2)
			if grid_manager.are_cells_free_for_boat(wait_cells, null, false, true):
				spawn_bow = wait_bow

		if spawn_bow == Vector2i(-999, -999):
			continue

		var boat := _spawn_boat(
			spawn_bow,
			south_facing,
			BoatEntity.OwnerState.ENEMY,
			"EnemyBoat_W%d_%d" % [_wave_index, spawned],
			2
		)
		if boat == null:
			continue

		boat.pending_gate_entry = true
		# 每艘敌船固定编制：船尾 1 名专职敌方船手 + 船中/船头 1-2 名武士
		var boatman_pos := boat.get_helm_world_pos()
		_spawn_enemy_raider(boatman_pos, false, EnemyRaider.EnemyRole.BOATMAN, boat)

		var spawn_elite := randf() < elite_chance
		var samurai_role := EnemyRaider.EnemyRole.ELITE_SAMURAI if spawn_elite else EnemyRaider.EnemyRole.SAMURAI
		var s1_pos := boat.to_global(Vector3(0.0, grid_manager.deck_y, -0.35))
		_spawn_enemy_raider(s1_pos, spawn_elite, samurai_role, null)

		if elapsed_sec >= balance.elite_unlock_time and randf() < 0.42 and _count_alive_enemies() < balance.max_concurrent_enemies:
			var s2_pos := boat.to_global(Vector3(0.0, grid_manager.deck_y, -1.35))
			_spawn_enemy_raider(s2_pos, false, EnemyRaider.EnemyRole.SAMURAI, null)

		if can_enter_immediately:
			boat.command_sail_to_bow(entry_target_bow, true, false)

		spawned += 1


func _process_pending_gate_entries() -> void:
	## 驱动停在北水闸外的敌船在闸门开启且主河道入口空出后自动平稳驶入主河道，彻底根治“敌船卡墙外消失”
	if grid_manager == null or not grid_manager.watergate_open:
		return
	for bn in grid_manager.get_all_boats():
		var boat := bn as BoatEntity
		if boat == null or not boat.pending_gate_entry or boat.is_busy():
			continue
		if boat.bow_cell.y >= 0:
			boat.pending_gate_entry = false
			continue
		var col := boat.bow_cell.x
		# 优先直抵 row 1（整船露在主河道 row 0..1），若 row 1 已有船则先推进到 row 0
		for target_r in [1, 0]:
			var target_bow := Vector2i(col, target_r)
			if target_bow.y > boat.bow_cell.y and boat.command_sail_to_bow(target_bow, true, false):
				break


func _spawn_enemy_raider(
	world_pos: Vector3,
	is_elite: bool,
	p_role: int = -1,
	p_assigned_boat: BoatEntity = null
) -> EnemyRaider:
	_enemy_spawn_seq += 1
	var enemy := EnemyRaider.new()
	var prefix := "Boatman" if p_role == EnemyRaider.EnemyRole.BOATMAN else ("EliteSamurai" if is_elite else "Samurai")
	enemy.name = "%s_%d" % [prefix, _enemy_spawn_seq]
	_enemies_root.add_child(enemy)
	enemy.setup(grid_manager, balance, watergate_ctrl, tanghe_actor, is_elite, world_pos, p_role, p_assigned_boat)
	enemy.enemy_died.connect(_on_enemy_died)
	enemy.enemy_breached_defense.connect(_on_enemy_breached_defense)
	enemy.enemy_hit_tanghe.connect(_on_enemy_hit_tanghe)
	enemy.potion_requested.connect(_on_potion_requested)
	enemy.big_ship_cabin_deploy_requested.connect(_on_big_ship_cabin_deploy_requested)
	return enemy


var _big_ships_spawned_count: int = 0


func _count_alive_big_ships() -> int:
	var cnt := 0
	for b in grid_manager.get_all_boats():
		if bool(b.get("is_big_ship")) and not bool(b.get("is_sinking")):
			cnt += 1
	return cnt


func _check_scheduled_big_ship_spawn() -> void:
	if _big_ships_spawned_count >= balance.big_ship_max_per_match:
		return
	if _count_alive_big_ships() > 0:
		return
	var target_time := balance.big_ship_first_spawn_time if _big_ships_spawned_count == 0 else balance.big_ship_second_spawn_time
	if elapsed_sec >= target_time:
		if spawn_enemy_big_ship(-1) != null:
			_big_ships_spawned_count += 1
			if hud:
				hud.show_alert("⚠ 敌方 2×4 楼船入闸！选中己方小船可直撞其侧面削减耐久！", 3.5)


func _populate_big_ship_enemies(big_ship: BoatEntity) -> void:
	## 2026-12-02 简化规则：大船初始固定站在甲板上的 1 名掌舵船手 + 4 名桨位敌方船手 + 1 精英 + 2 武士
	big_ship.cabin_rowers = 0
	_spawn_enemy_raider(big_ship.get_helm_world_pos(), false, EnemyRaider.EnemyRole.BOATMAN, big_ship)
	var oar_crew_spots: Array[Vector3] = [
		Vector3(-1.22, 0.88, -1.65),
		Vector3(-1.22, 0.88, 1.65),
		Vector3(1.22, 0.88, -1.65),
		Vector3(1.22, 0.88, 1.65),
	]
	for spot in oar_crew_spots:
		_spawn_enemy_raider(big_ship.to_global(spot), false, EnemyRaider.EnemyRole.BOATMAN, null)
	_spawn_enemy_raider(big_ship.get_marker_world("EliteSpawnMarker", Vector3(0.0, 0.88, -1.8)), true, EnemyRaider.EnemyRole.ELITE_SAMURAI, null)
	_spawn_enemy_raider(big_ship.get_marker_world("SamuraiSpawn1", Vector3(-0.9, 0.88, -0.4)), false, EnemyRaider.EnemyRole.SAMURAI, null)
	_spawn_enemy_raider(big_ship.get_marker_world("SamuraiSpawn2", Vector3(0.9, 0.88, -0.4)), false, EnemyRaider.EnemyRole.SAMURAI, null)


func spawn_enemy_big_ship(arch_index: int = -1) -> BoatEntity:
	## 在北水闸三联拱中心线（西拱 5-6 -> bow_col=6，中拱 7-8 -> bow_col=8，东拱 9-10 -> bow_col=10）刷新 2×4 敌方大船
	var arch_bow_cols: Array[int] = [8, 6, 10]
	if arch_index >= 0 and arch_index < arch_bow_cols.size():
		arch_bow_cols = [arch_bow_cols[arch_index]]
	var south_facing := Vector2i(0, 1)
	for bow_col in arch_bow_cols:
		var spawn_bow := Vector2i(bow_col, 2) # 占 rows -1..2，船头已清晰驶出北水闸口
		var cand_cells := BoatEntity.compute_cells_from_pose(spawn_bow, south_facing, 4, 2)
		if not grid_manager.are_cells_free_for_boat(cand_cells, null, false, true, false):
			continue
		var big_ship := _spawn_boat(spawn_bow, south_facing, BoatEntity.OwnerState.ENEMY, "EnemyBigShip_%d" % (_big_ships_spawned_count + 1), 4, 2)
		if big_ship == null:
			continue
		_populate_big_ship_enemies(big_ship)
		_trigger_big_ship_entry_feedback(big_ship)
		return big_ship
	return null


func _process_big_ship_helmsman_replacements() -> void:
	for bn in grid_manager.get_all_boats():
		var b := bn as BoatEntity
		if b == null or not b.is_big_ship or b.is_sinking:
			continue
		if not b.enemy_helmsman_replacing:
			continue
		if b.has_active_enemy_driver():
			b.enemy_helmsman_replacing = false
			continue
		# 从甲板存活的 4 名敌方船手中选 1 名步行补位掌舵；若已无存活船手则失控转中立（永不可夺回）
		var already_walking := false
		var spare_boatman: EnemyRaider = null
		for en in get_tree().get_nodes_in_group("combat_enemies"):
			if is_instance_valid(en) and en is EnemyRaider:
				var er := en as EnemyRaider
				if not er.is_alive_target() or er.role != EnemyRaider.EnemyRole.BOATMAN:
					continue
				if er.get("_replacing_helm_boat") == b:
					already_walking = true
					break
				if spare_boatman == null and b.is_world_pos_on_deck(er.global_position, 0.35, false):
					spare_boatman = er
		if already_walking:
			continue
		if spare_boatman != null:
			spare_boatman.setup_as_helm_replacement(b)
			b._refresh_status_visuals()
		else:
			b.enemy_helmsman_replacing = false
			if b.owner_state == BoatEntity.OwnerState.ENEMY:
				b.set_owner_state(BoatEntity.OwnerState.NEUTRAL)


func _on_big_ship_cabin_deploy_requested(_big_ship: BoatEntity) -> void:
	## 2026-12-02 冻结测试：停用舱内划桨手出舱转弱武士设计
	return


func _on_big_ship_rower_ejected(big_ship: BoatEntity, spawn_pos: Vector3) -> void:
	if not is_instance_valid(big_ship):
		return
	var adj := grid_manager.find_adjacent_non_enemy_boat(big_ship) as BoatEntity
	if adj == null:
		return
	var crew := CrewUnit.new()
	crew.name = "EjectedRower_%d" % _next_spawn_seq()
	_crews_root.add_child(crew)
	crew.setup(grid_manager, balance, big_ship.get_hatch_outer_world(adj.global_position), adj, adj.get_anchor_cell())
	big_ship.spawn_hatch_ring_vfx(spawn_pos, Color(0.96, 0.86, 0.32, 0.92))


func _on_boat_sinking_started(boat: BoatEntity) -> void:
	if not is_instance_valid(boat):
		return
	# 己方船沉没：真实船手自动逃往紧邻非敌方船只，无船或附近为敌船则随船下沉落水
	var adj := grid_manager.find_adjacent_non_enemy_boat(boat) as BoatEntity
	if boat.is_big_ship and boat.owner_state == BoatEntity.OwnerState.ALLY:
		if adj != null:
			var evac_count := (1 if boat.ally_helmsman_present else 0) + boat.cabin_rowers
			var origin_p := boat.get_hatch_outer_world(adj.global_position)
			for _i in range(evac_count):
				var crew := CrewUnit.new()
				crew.name = "EvacCrew_%d_%d" % [_next_spawn_seq(), _i]
				_crews_root.add_child(crew)
				crew.setup(grid_manager, balance, origin_p, adj, adj.get_anchor_cell())
			boat.cabin_rowers = 0
			boat.oar_crew_slots = [false, false, false, false]
			boat.ally_helmsman_present = false
	elif adj != null:
		# 小船上的真实 CrewUnit 直接下令逃往紧邻非敌船（不再重复生成副本）
		for n in get_tree().get_nodes_in_group("crew_units"):
			if is_instance_valid(n) and n is CrewUnit:
				var cu := n as CrewUnit
				if cu.is_alive() and not cu.is_bound_captive and boat.is_world_pos_on_deck(cu.global_position, 0.30, false):
					cu.set_destination_boat(adj)

	# 敌船/沉船上的存活敌方船手（BOATMAN）：通知执行自动撤离（由 EnemyRaider 规划连通邻船/长廊）
	for n in get_tree().get_nodes_in_group("combat_enemies"):
		if is_instance_valid(n) and not n.is_queued_for_deletion() and n.has_method("evacuate_from_sinking_boat"):
			var er := n as EnemyRaider
			if er == null or er.role != EnemyRaider.EnemyRole.BOATMAN:
				continue
			var is_alive_e := er.is_alive_target()
			if is_alive_e and (boat.is_world_pos_on_deck(er.global_position, 0.35, false) or er.get("_driving_boat") == boat):
				er.call("evacuate_from_sinking_boat", boat)


func _on_boat_sunk_finished(boat: BoatEntity) -> void:
	if not is_instance_valid(boat):
		return
	# 敌方船沉没完成时，船上残余敌人同步沉没，不算破防
	for n in get_tree().get_nodes_in_group("combat_enemies"):
		if is_instance_valid(n) and n is EnemyRaider:
			var er := n as EnemyRaider
			if er.is_alive_target() and boat.is_world_pos_on_deck(er.global_position, 0.45):
				er.queue_free()
	if _tanghe_standing_boat == boat:
		_tanghe_standing_boat = null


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
		# 兜底：若敌船当前已无存活掌舵手（且非入闸途中），立即转为中立
		if boat.owner_state == BoatEntity.OwnerState.ENEMY and not boat.pending_gate_entry:
			var drv: Node3D = boat.enemy_driver
			var drv_alive := false
			if is_instance_valid(drv):
				drv_alive = (not drv.has_method("is_alive_target")) or bool(drv.call("is_alive_target"))
			if not drv_alive:
				boat.release_enemy_driver(drv, false)
				continue
		var has_enemy_on_boat := false
		for e in alive_enemies:
			if boat.is_world_pos_on_deck(e.global_position, 0.28):
				has_enemy_on_boat = true
				break
		if not has_enemy_on_boat:
			boat.on_all_enemies_cleared()


func _check_boats_breached_defense_line() -> void:
	## 整艘船所有占格均已完整穿过警戒线（row >= defense_line_row）且滑行到位后，触发突破防线并连船带人一并移除
	if grid_manager == null or not match_active:
		return
	var breached_boats: Array[BoatEntity] = []
	for bn in grid_manager.get_all_boats():
		if not is_instance_valid(bn) or not (bn is BoatEntity):
			continue
		var boat := bn as BoatEntity
		if boat.is_sinking or boat.is_busy():
			continue
		var cells: Array[Vector2i] = boat.get_occupied_cells()
		if cells.is_empty():
			continue
		var all_past := true
		for c in cells:
			if c.y < grid_manager.defense_line_row:
				all_past = false
				break
		if all_past:
			breached_boats.append(boat)
	for boat in breached_boats:
		if is_instance_valid(boat):
			grid_manager.unregister_boat(boat)
			_on_boat_exited_downstream(boat)


# ─── 事件回调与胜负判定 ───

func _on_boat_exited_downstream(boat_node: Node3D) -> void:
	var boat := boat_node as BoatEntity
	if boat == null or not is_instance_valid(boat):
		return
	# 1. 统计并一并移除整艘船上的所有存活敌人（精英扣 2 点，其余敌人含普通武士与船手均扣 1 点）
	var total_cost := 0
	var enemy_count := 0
	for n in get_tree().get_nodes_in_group("combat_enemies"):
		if is_instance_valid(n) and n is EnemyRaider:
			var er := n as EnemyRaider
			if not er.is_alive_target():
				continue
			var on_boat: bool = (er.get("_riding_boat") == boat) or (er.get("_driving_boat") == boat) or boat.is_world_pos_on_deck(er.global_position, 0.55)
			if on_boat:
				enemy_count += 1
				total_cost += (balance.elite_breach_cost if er.is_elite else balance.normal_breach_cost)
				er.set("_state", "dead")
				er.queue_free()
	# 2. 一并移除该船上的我方船手，避免悬空或残留
	for cn in get_tree().get_nodes_in_group("crew_units"):
		if not is_instance_valid(cn) or not (cn is Node3D):
			continue
		var cu := cn as Node3D
		var on_boat_crew: bool = (cu.get("stationed_boat") == boat) or (cu.get("_riding_boat") == boat) or boat.is_world_pos_on_deck(cu.global_position, 0.55)
		if on_boat_crew:
			if cu.has_method("detach_from_stationed_boat"):
				cu.call("detach_from_stationed_boat")
			cu.queue_free()
	# 3. 若汤和正站在此船上，解除引用并退出临时控船（交由物理落水复活，不销毁玩家）
	if _tanghe_standing_boat == boat:
		if _tanghe_rowing_mode:
			_exit_tanghe_rowing_mode(true)
		_tanghe_standing_boat = null
	if total_cost > 0:
		_damage_defense_line(total_cost, "敌船完整突破防线（%d 名敌兵，防线 -%d）" % [enemy_count, total_cost])
	boat.queue_free()


func _on_tanghe_ladder_prompt_changed(show: bool, txt: String) -> void:
	if hud and hud.has_method("update_ladder_prompt"):
		hud.update_ladder_prompt(show, txt)


func _on_hud_camera_settings_changed(pitch_deg: float, fov_deg: float, dist: float, target_z: float) -> void:
	if battle_map != null and battle_map.has_method("set_match_camera_settings"):
		battle_map.call("set_match_camera_settings", pitch_deg, fov_deg, dist, target_z)


func _on_hud_camera_settings_reset_requested() -> void:
	if battle_map != null and battle_map.has_method("reset_match_camera_settings"):
		var d: Dictionary = battle_map.call("reset_match_camera_settings")
		if hud != null and hud.has_method("sync_camera_settings_ui"):
			hud.call("sync_camera_settings_ui", float(d.get("pitch", 21.0)), float(d.get("fov", 17.5)), float(d.get("dist", 85.0)), float(d.get("target_z", -4.2)))


func _sync_hud_camera_settings() -> void:
	if battle_map != null and battle_map.has_method("get_match_camera_settings") and hud != null and hud.has_method("sync_camera_settings_ui"):
		var d: Dictionary = battle_map.call("get_match_camera_settings")
		hud.call("sync_camera_settings_ui", float(d.get("pitch", 21.0)), float(d.get("fov", 17.5)), float(d.get("dist", 85.0)), float(d.get("target_z", -4.2)))


func _on_tanghe_god_mode_toggled(enabled: bool) -> void:
	if is_instance_valid(tanghe_actor):
		if tanghe_actor.has_method("set_debug_god_mode"):
			tanghe_actor.call("set_debug_god_mode", enabled)
		else:
			tanghe_actor.set("debug_god_mode", enabled)
	if hud:
		hud.show_alert("【测试模式】玩家 1 汤和无敌已%s" % ("开启" if enabled else "关闭"), 1.8)


func _on_debug_spawn_small_boat_requested() -> void:
	if grid_manager == null:
		return
	var south := Vector2i(0, 1)
	var mid_c := grid_manager.grid_cols / 2
	var col_order: Array[int] = []
	for offset in range(grid_manager.grid_cols):
		var c1 := mid_c + offset
		if c1 >= 0 and c1 < grid_manager.grid_cols and not (c1 in col_order):
			col_order.append(c1)
		var c2 := mid_c - offset
		if c2 >= 0 and c2 < grid_manager.grid_cols and not (c2 in col_order):
			col_order.append(c2)
	for r in range(1, maxi(grid_manager.grid_rows - 1, 2)):
		for c in col_order:
			var bow := Vector2i(c, r)
			var cells := BoatEntity.compute_cells_from_pose(bow, south, 2, 1)
			if not grid_manager.are_cells_free_for_boat(cells, null, false, true, false):
				continue
			var boat := _spawn_boat(bow, south, BoatEntity.OwnerState.ENEMY, "DebugSmallBoat_%d" % _next_spawn_seq(), 2, 1)
			if boat != null:
				_spawn_enemy_raider(boat.get_helm_world_pos(), false, EnemyRaider.EnemyRole.BOATMAN, boat)
				_spawn_enemy_raider(boat.to_global(Vector3(0.0, grid_manager.deck_y, 0.35)), false, EnemyRaider.EnemyRole.SAMURAI, null)
				if hud:
					hud.show_alert("【测试模式】已召唤 1 艘敌方小船！", 2.0)
				return
	if hud:
		hud.show_alert("【测试模式】主河道暂无空闲 1×2 航道可召唤小船", 2.0)


func _spawn_debug_big_ship_any_lane(id_prefix: String) -> BoatEntity:
	if grid_manager == null:
		return null
	var south := Vector2i(0, 1)
	for bow_col in [8, 6, 10]:
		var spawn_bow := Vector2i(bow_col, 2)
		var cand_cells := BoatEntity.compute_cells_from_pose(spawn_bow, south, 4, 2)
		if not grid_manager.are_cells_free_for_boat(cand_cells, null, false, true, false):
			continue
		var big_arch := _spawn_boat(spawn_bow, south, BoatEntity.OwnerState.ENEMY, "%s_%d" % [id_prefix, _next_spawn_seq()], 4, 2)
		if big_arch != null:
			_populate_big_ship_enemies(big_arch)
			_trigger_big_ship_entry_feedback(big_arch)
			return big_arch
	for r in range(3, maxi(grid_manager.grid_rows - 1, 4)):
		for bow_col in [8, 6, 10, 4, 12, 2]:
			if bow_col < 1 or bow_col >= grid_manager.grid_cols:
				continue
			var bow := Vector2i(bow_col, r)
			var cells := BoatEntity.compute_cells_from_pose(bow, south, 4, 2)
			if not grid_manager.are_cells_free_for_boat(cells, null, false, true, false):
				continue
			var big := _spawn_boat(bow, south, BoatEntity.OwnerState.ENEMY, "%s_%d" % [id_prefix, _next_spawn_seq()], 4, 2)
			if big != null:
				_populate_big_ship_enemies(big)
				_trigger_big_ship_entry_feedback(big)
				return big
	return null


func _on_debug_spawn_big_ship_requested() -> void:
	if grid_manager == null:
		return
	var big := _spawn_debug_big_ship_any_lane("DebugBigShip")
	if big != null:
		_big_ships_spawned_count += 1
		if hud:
			hud.show_alert("【测试模式】已召唤 1 艘 2×4 敌方大船！", 2.2)
	elif hud:
		hud.show_alert("【测试模式】主河道暂无空闲 2×4 航道可召唤大船", 2.0)


func _on_debug_spawn_one_hp_big_ship_requested() -> void:
	if grid_manager == null:
		return
	var big := _spawn_debug_big_ship_any_lane("DebugOneHpBigShip")
	if big != null:
		big.apply_durability_damage(maxi(big.durability - 1, 0))
		if hud:
			hud.show_alert("【测试模式】已召唤 1 血 2×4 敌方大船（小船一撞即沉）！", 2.4)
	elif hud:
		hud.show_alert("【测试模式】主河道暂无空闲 2×4 航道可召唤 1 血大船", 2.0)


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
	var prev_hp := tanghe_hp
	tanghe_hp = maxi(tanghe_hp - damage, 0)
	_tanghe_hurt_inv_timer = balance.tanghe_hurt_invincible_sec
	hud.update_tanghe_hp(tanghe_hp, balance.tanghe_max_hp)
	if tanghe_hp < prev_hp:
		_trigger_camera_shake(0.12, 0.16)
		if hud and hud.has_method("flash_damage_vignette"):
			hud.flash_damage_vignette(Color(0.88, 0.12, 0.10, 0.36), 0.28)
	if _tanghe_rowing_mode and tanghe_hp > 0:
		# 2026-12-02 新规则：临时控船状态下被敌人击中立即退出操控状态
		_exit_tanghe_rowing_mode(true)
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
	_play_sfx("defense_breach_bell")
	_trigger_camera_shake(0.26, 0.32)
	if is_instance_valid(battle_map) and battle_map.has_method("trigger_defense_line_flash"):
		battle_map.call("trigger_defense_line_flash")
	if hud and hud.has_method("flash_damage_vignette"):
		hud.flash_damage_vignette(Color(0.95, 0.16, 0.10, 0.48), 0.42)
	hud.show_alert("⚠ %s（防线剩余 %d/%d）" % [alert_msg, defense_hp, balance.defense_line_max_hp], 3.0)
	if defense_hp <= 0:
		_finish_match(false, "居民区防线耐久耗尽，永昌堡失守！")


func _on_boat_captive_executed(boat: BoatEntity) -> void:
	if is_instance_valid(boat):
		_boat_captive_states[boat.get_instance_id()] = BoatEntity.CaptiveState.NONE
	hud.show_alert("⚠ 未能及时救回俘虏，一名船手遇害！", 2.8)


func _on_boat_captive_rescued(boat: BoatEntity) -> void:
	if is_instance_valid(boat):
		var bid := boat.get_instance_id()
		var prev_cs := int(_boat_captive_states.get(bid, BoatEntity.CaptiveState.NONE))
		_boat_captive_states[bid] = BoatEntity.CaptiveState.NONE
		var pitch_mul := 1.08 if prev_cs == BoatEntity.CaptiveState.RESCUED_WAITING_CLEAR else 1.02
		_spawn_captive_feedback(boat, "复权！", pitch_mul)
	hud.show_alert("✓ 成功救回俘虏，船只控制权回归己方！", 2.4)


func _on_boat_owner_changed(boat: BoatEntity, _old_s: int, new_s: int) -> void:
	if new_s == BoatEntity.OwnerState.CAPTIVE_COUNTDOWN:
		if is_instance_valid(boat):
			_boat_captive_states[boat.get_instance_id()] = boat.captive_state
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


func _on_river_current_triggered() -> void:
	_play_sfx("river_current_surge")
	_pulse_river_ambience(4.2, 2.8)
	if grid_manager == null:
		return
	for bn in grid_manager.get_all_boats():
		var b := bn as BoatEntity
		if b == null or b.is_sinking:
			continue
		var in_main := false
		for oc in b.get_occupied_cells():
			if grid_manager.get_cell_type(oc) == RiverGridManager.CellType.MAIN_RIVER:
				in_main = true
				break
		if in_main and b.has_method("apply_wave_nudge"):
			b.apply_wave_nudge(Vector3(0.0, 0.0, 1.0), 0.75)


func _on_tanghe_respawned_from_water() -> void:
	if not match_active or tanghe_hp <= 0 or not is_instance_valid(tanghe_actor) or grid_manager == null:
		return
	var pos := tanghe_actor.global_position
	var landing_boat := grid_manager.find_boat_supporting_world_pos(pos, 0.28) as BoatEntity
	if landing_boat == null:
		landing_boat = grid_manager.get_boat_at_cell(grid_manager.world_to_grid(pos)) as BoatEntity
	if landing_boat != null and not landing_boat.is_sinking:
		if landing_boat.has_method("apply_rocking_impulse"):
			landing_boat.apply_rocking_impulse(pos, -0.20, 0.8)
		if _boats_root != null and _boats_root.is_inside_tree():
			CombatVFXFactory.spawn_water_ripple(
				_boats_root,
				Vector3(pos.x, grid_manager.water_y, pos.z),
				1.75,
				0.58,
				Color(0.82, 0.95, 1.0, 0.85),
				true
			)


func _trigger_big_ship_entry_feedback(big_ship: BoatEntity) -> void:
	if not is_instance_valid(big_ship):
		return
	var entry_pos := Vector3(big_ship.global_position.x, grid_manager.water_y if grid_manager else 0.0, big_ship.global_position.z)
	_play_sfx_at("big_ship_horn", entry_pos)
	_trigger_camera_shake(0.16, 0.35)
	if _boats_root != null and _boats_root.is_inside_tree():
		CombatVFXFactory.spawn_water_ripple(
			_boats_root,
			entry_pos,
			4.6,
			0.95,
			Color(0.84, 0.96, 1.0, 0.92),
			true
		)


func _poll_captive_rescue_transitions() -> void:
	if grid_manager == null:
		return
	for bn in grid_manager.get_all_boats():
		var boat := bn as BoatEntity
		if boat == null or boat.is_sinking:
			continue
		var bid := boat.get_instance_id()
		var prev_cs := int(_boat_captive_states.get(bid, BoatEntity.CaptiveState.NONE))
		var cur_cs := boat.captive_state
		if prev_cs == BoatEntity.CaptiveState.BOUND and cur_cs == BoatEntity.CaptiveState.RESCUED_WAITING_CLEAR:
			_spawn_captive_feedback(boat, "解救！", 1.0)
		if cur_cs != BoatEntity.CaptiveState.NONE or _boat_captive_states.has(bid):
			_boat_captive_states[bid] = cur_cs


func _spawn_captive_feedback(boat: BoatEntity, label_text: String, pitch_mul: float = 1.0) -> void:
	if not is_instance_valid(boat):
		return
	var cap_pos := boat.get_captive_world_pos() if boat.has_method("get_captive_world_pos") else boat.global_position
	_play_sfx_at("captive_rescue", cap_pos, 0.0, pitch_mul)
	if _boats_root != null and _boats_root.is_inside_tree():
		CombatVFXFactory.spawn_floating_text(
			_boats_root,
			cap_pos + Vector3(0.0, 1.60, 0.0),
			label_text,
			Color(1.0, 0.88, 0.42, 1.0),
			1.15
		)


func _set_map_river_surge(intensity: float) -> void:
	if is_instance_valid(battle_map) and battle_map.has_method("set_river_current_surge"):
		battle_map.call("set_river_current_surge", clampf(intensity, 0.0, 1.0))


func _trigger_camera_shake(amplitude: float, duration: float) -> void:
	if not is_inside_tree():
		return
	var impact_ctrl := get_tree().get_first_node_in_group("impact_frame_controller")
	if impact_ctrl and impact_ctrl.has_method("trigger_camera_shake"):
		impact_ctrl.call("trigger_camera_shake", amplitude, duration)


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


func _pulse_river_ambience(boost_db: float, dur_sec: float) -> void:
	if not is_inside_tree():
		return
	var am := get_node_or_null("/root/AudioManager")
	if am and am.has_method("pulse_river_ambience"):
		am.call("pulse_river_ambience", boost_db, dur_sec)


func _update_current_wave_visual(delta: float) -> void:
	var warn_lead := maxf(balance.river_current_warning_lead, 0.1)
	var is_warning := balance.enable_river_current and (_current_timer <= warn_lead)
	var is_surging := _current_surge_timer > 0.0

	var surge_intensity := 0.0
	if is_surging:
		surge_intensity = clampf(_current_surge_timer / maxf(_current_surge_duration, 0.1), 0.0, 1.0)
	if is_warning:
		var warn_t := clampf(1.0 - (_current_timer / warn_lead), 0.0, 1.0)
		surge_intensity = maxf(surge_intensity, lerpf(0.0, 0.65, warn_t))
	_set_map_river_surge(surge_intensity)

	if _current_wave_mesh == null or _current_wave_mat == null:
		return
	var target_alpha := 1.0 if is_surging else (0.78 if is_warning else 0.0)
	var fade_spd := 2.6 if target_alpha > _current_wave_alpha else 1.8
	_current_wave_alpha = move_toward(_current_wave_alpha, target_alpha, delta * fade_spd)
	if _current_wave_alpha <= 0.005:
		_current_wave_mesh.visible = false
		return
	_current_wave_mesh.visible = true
	var scroll_spd := 2.15 if is_surging else 0.95
	_current_wave_scroll = fmod(_current_wave_scroll + delta * scroll_spd, 100.0)
	_current_wave_mat.set_shader_parameter("alpha_strength", _current_wave_alpha)
	_current_wave_mat.set_shader_parameter("scroll_offset", _current_wave_scroll)
	_current_wave_mat.set_shader_parameter("surge_mix", 1.0 if is_surging else 0.0)


# ─── 回血药包生成与拾取 ───

func _on_potion_requested(world_pos: Vector3, _is_elite_drop: bool) -> void:
	var p_root := Node3D.new()
	p_root.name = "HealPotion_%d" % _next_spawn_seq()
	_pickups_root.add_child(p_root)
	var base_y := world_pos.y + 0.35
	p_root.global_position = Vector3(world_pos.x, base_y, world_pos.z)

	var built_prop := false
	if ResourceLoader.exists(HEAL_POTION_SCENE_PATH):
		var packed := load(HEAL_POTION_SCENE_PATH) as PackedScene
		if packed:
			var prop := packed.instantiate() as Node3D
			prop.name = "HealPotionModel"
			p_root.add_child(prop)
			built_prop = true

	if not built_prop:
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
	lbl.position = Vector3(0.0, 0.62, 0.0)
	lbl.font_size = 30
	lbl.outline_size = 8
	lbl.modulate = Color(0.45, 1.0, 0.62)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	p_root.add_child(lbl)

	_potions.append({
		"node": p_root,
		"life": balance.potion_lifetime,
		"base_y": base_y,
		"phase": randf() * TAU,
	})


func _update_potions(delta: float) -> void:
	var t_pos := tanghe_actor.global_position if is_instance_valid(tanghe_actor) else Vector3(9999.0, 0.0, 9999.0)
	for i in range(_potions.size() - 1, -1, -1):
		var item: Dictionary = _potions[i]
		var n := item["node"] as Node3D
		if not is_instance_valid(n):
			_potions.remove_at(i)
			continue
		item["life"] = float(item["life"]) - delta
		item["phase"] = float(item.get("phase", 0.0)) + delta * 3.2
		n.rotation.y += delta * 2.4
		n.global_position.y = float(item.get("base_y", n.global_position.y)) + sin(float(item["phase"])) * 0.09
		if float(item["life"]) <= 0.0:
			n.queue_free()
			_potions.remove_at(i)
			continue
		var d := Vector2(n.global_position.x - t_pos.x, n.global_position.z - t_pos.z).length()
		if d <= 1.15 and tanghe_hp < balance.tanghe_max_hp:
			var heal_amt := balance.potion_heal_amount
			var pos := n.global_position
			tanghe_hp = mini(tanghe_hp + heal_amt, balance.tanghe_max_hp)
			hud.update_tanghe_hp(tanghe_hp, balance.tanghe_max_hp)
			hud.show_alert("拾取金疮药！汤和回复 +%d 血" % heal_amt, 1.8)
			_play_sfx_at("heal_pickup", pos)
			if _pickups_root != null and _pickups_root.is_inside_tree():
				CombatVFXFactory.spawn_heal_vfx(_pickups_root, pos)
				CombatVFXFactory.spawn_floating_text(
					_pickups_root,
					pos + Vector3(0.0, 1.35, 0.0),
					"+%d 气血" % heal_amt,
					Color(0.42, 1.0, 0.65, 1.0),
					1.05
				)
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
	if story_overlay != null and is_instance_valid(story_overlay) and not _is_automated_cli_mode():
		story_overlay.show_ending_epilogue(victory, reason, kill_count, elapsed_sec)
	else:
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
	## 一次性全链路冒烟验证（8 大项全指标覆盖）：
	## 1. 左右居中 2 座水军营地（camp_west / camp_east）+ 2 艘紧靠青石长廊的初始 ALLY 小船 + Y=0.52 长廊步行与外沿硬边界 + 统一水流推靠岸船 + WallBannerHUD 挂接与旧左上角面板隐藏；
	## 2. 双枢轴可逆滚轮虚影旋转（前滚绕船头逆时针 -> 后滚退回 -> 再后滚绕船尾顺时针 -> 前滚退回 -> 左键确认旋转 + 奇数船中心格纯函数验证）；
	## 3. 整段路径互斥防穿模 + 阻断船离开后高亮路线即时更新；
	## 4. 船手 A* 动态寻路（含沿青石长廊登船）与断路停步；
	## 5. 敌船入闸自动驶入主河道（零丢船）+ 北水闸常开；
	## 6. 汤和受击（无敌帧/扣血）+ 胜负结算 + 一键重开；
	## 7. 2×4 敌方大船专项验收；
	## 8. 红警式小人自动接管/备用补位 + 大船不可夺回 + 精英跨水 A* + ESC 暂停页开关与「手柄单一高亮/无原生焦点」导航校验。
	var results: Dictionary = {}
	var errors: Array[String] = []

	# 1. 验证开局 2 座居中营地、2 艘靠长廊初始 ALLY 船、青石长廊 Y=0.52 可步行/外沿边界、统一水流与 WallBannerHUD
	var boats := grid_manager.get_all_boats()
	var harbor_ids := grid_manager.get_all_harbor_ids()
	var camps_ok := (harbor_ids.size() == 2) and ("camp_west" in harbor_ids) and ("camp_east" in harbor_ids)
	var boats_ok := (boats.size() == 2) and balance.enable_river_current and (balance.river_current_interval >= 12.0)
	var init_west: BoatEntity = null
	var init_east: BoatEntity = null
	for bn in boats:
		var b := bn as BoatEntity
		if b == null or b.orientation != BoatEntity.Orientation.HORIZONTAL or b.owner_state != BoatEntity.OwnerState.ALLY or not b.has_stationed_crew():
			boats_ok = false
		else:
			if b.name == "InitBoat_camp_west":
				init_west = b
			elif b.name == "InitBoat_camp_east":
				init_east = b
			# 校验全船 2 格均在主河道且船尾紧靠长廊
			for oc in b.get_occupied_cells():
				if grid_manager.get_cell_type(oc) != RiverGridManager.CellType.MAIN_RIVER:
					boats_ok = false
	var dock_west := grid_manager.get_corridor_dock_boats("camp_west")
	var dock_east := grid_manager.get_corridor_dock_boats("camp_east")
	boats_ok = boats_ok and (init_west != null) and (init_east != null) and (init_west in dock_west) and (init_east in dock_east)

	# 验证左右长廊 col = -1 / 16, rows 4..11 为 BANK_PLATFORM、不可行船、Y=0.52 可步行、外沿 X=±23.0 不可逾越
	var corridor_ok := true
	for r in range(4, 12):
		if grid_manager.get_cell_type(Vector2i(-1, r)) != RiverGridManager.CellType.BANK_PLATFORM:
			corridor_ok = false
		if grid_manager.get_cell_type(Vector2i(16, r)) != RiverGridManager.CellType.BANK_PLATFORM:
			corridor_ok = false
		if grid_manager.is_cell_navigable_for_boat(Vector2i(-1, r), false, true) or grid_manager.is_cell_navigable_for_boat(Vector2i(16, r), false, true):
			corridor_ok = false
	if is_instance_valid(battle_map) and battle_map.has_method("is_navigable_water_cell"):
		if bool(battle_map.call("is_navigable_water_cell", -1, 7)) or bool(battle_map.call("is_navigable_water_cell", 16, 7)):
			corridor_ok = false
	var q_west := grid_manager.query_walkable_surface(Vector3(-21.5, 0.52, 0.0))
	var q_east := grid_manager.query_walkable_surface(Vector3(21.5, 0.52, 0.0))
	var q_out_w := grid_manager.query_walkable_surface(Vector3(-23.0, 0.52, 0.0))
	var q_out_e := grid_manager.query_walkable_surface(Vector3(23.0, 0.52, 0.0))
	corridor_ok = corridor_ok and bool(q_west.get("supported", false)) and absf(float(q_west.get("surface_y", 0.0)) - 0.52) < 0.01
	corridor_ok = corridor_ok and bool(q_east.get("supported", false)) and absf(float(q_east.get("surface_y", 0.0)) - 0.52) < 0.01
	corridor_ok = corridor_ok and (not bool(q_out_w.get("supported", true))) and (not bool(q_out_e.get("supported", true)))
	corridor_ok = corridor_ok and (not grid_manager.is_point_safe_walkable(Vector3(-23.0, 0.52, 0.0))) and (not grid_manager.is_point_safe_walkable(Vector3(23.0, 0.52, 0.0)))

	# 验证 WallBannerHUD 已挂载且原左上角/顶中面板默认隐藏
	var tl_panel := hud.get("_tl_panel") as Control if hud != null else null
	var tc_panel := hud.get("_tc_panel") as Control if hud != null else null
	var banner_ok := (
		is_instance_valid(wall_banner_hud)
		and wall_banner_hud.is_inside_tree()
		and wall_banner_hud.visible
		and hud != null
		and hud.use_wall_banner_hud
		and (tl_panel != null and tl_panel.visible)
		and (tc_panel == null or not tc_panel.visible)
	)

	# 验证统一水流：不再跳过靠岸小船，靠岸船同样顺流推向 row + 1
	var unified_current_ok := false
	if init_west != null and init_east != null:
		var prev_w_row := init_west.bow_cell.y
		var prev_e_row := init_east.bow_cell.y
		var moved_by_current := grid_manager.trigger_river_current()
		if init_west.is_busy():
			init_west._finish_motion_commit()
		if init_east.is_busy():
			init_east._finish_motion_commit()
		unified_current_ok = (init_west in moved_by_current) and (init_east in moved_by_current) and (init_west.bow_cell.y == prev_w_row + 1) and (init_east.bow_cell.y == prev_e_row + 1)

	var init_ok := camps_ok and boats_ok and corridor_ok and banner_ok and unified_current_ok
	results["initial_2_camps_corridor_current_and_wall_banner"] = init_ok
	if not init_ok:
		errors.append("新格局开局/长廊/统一水流/城墙大旗校验失败: camps=%s boats=%s(cnt=%d) corridor=%s banner=%s current=%s" % [str(camps_ok), str(boats_ok), boats.size(), str(corridor_ok), str(banner_ok), str(unified_current_ok)])

	# 复位到干净开局（2 艘船归位 row=7）以执行第 2~4 项
	restart_match()

	# 2. 双枢轴可逆滚轮虚影旋转 + 奇数船中心格旋转校验
	var west_boat: BoatEntity = null
	for bn in grid_manager.get_all_boats():
		if bn.name == "InitBoat_camp_west":
			west_boat = bn as BoatEntity
			break
	var dual_pivot_ok := false
	if west_boat != null and p2_commander != null:
		# 先把西岸初始船开进开阔主河道 (bow = (4, 7), facing = (1, 0), stern = (3, 7)) 并立即结算到位用于逻辑校验
		var sail_ok := west_boat.command_sail_to_bow(Vector2i(4, 7), false, false)
		west_boat._finish_motion_commit()
		p2_commander.select_boat_for_control(west_boat)

		# 2a. 前滚 1 次 -> 绕船头 (4,7) 逆时针 90°：新船头仍 (4,7)，朝北 (0,-1)，占 (4,7),(4,8)
		var st1 := p2_commander.step_rotation_preview(1)
		var p1_ok := bool(st1["active"]) and int(st1["pivot_mode"]) == BoatEntity.PivotMode.BOW and int(st1["steps"]) == 1 and bool(st1["valid"])
		var p1_pose: Dictionary = st1["preview"]
		p1_ok = p1_ok and (p1_pose.get("bow_cell") == Vector2i(4, 7)) and (p1_pose.get("facing") == Vector2i(0, -1))

		# 2b. 紧接着反向后滚 1 次 -> 依然绕船头退回原始态 (steps == 0, active == false)
		var st2 := p2_commander.step_rotation_preview(-1)
		var p2_ok := (not bool(st2["active"])) and int(st2["steps"]) == 0 and int(st2["pivot_mode"]) == BoatEntity.PivotMode.NONE

		# 2c. 回到原始态后继续后滚 1 次 -> 切换为绕船尾 (3,7) 顺时针 90°：新船头 (3,8)，朝南 (0,1)，占 (3,8),(3,7)
		var st3 := p2_commander.step_rotation_preview(-1)
		var p3_ok := bool(st3["active"]) and int(st3["pivot_mode"]) == BoatEntity.PivotMode.STERN and int(st3["steps"]) == -1 and bool(st3["valid"])
		var p3_pose: Dictionary = st3["preview"]
		p3_ok = p3_ok and (p3_pose.get("bow_cell") == Vector2i(3, 8)) and (p3_pose.get("facing") == Vector2i(0, 1))

		# 2d. 反向前滚 1 次 -> 沿船尾退回原始态
		var st4 := p2_commander.step_rotation_preview(1)
		var p4_ok := (not bool(st4["active"])) and int(st4["steps"]) == 0

		# 2e. 前滚 1 次再左键确认旋转 -> 真正执行绕船头旋转
		p2_commander.step_rotation_preview(1)
		var confirm_ok := p2_commander.confirm_rotation_preview()
		west_boat._finish_motion_commit()
		var after_rot_ok := confirm_ok and west_boat.bow_cell == Vector2i(4, 7) and west_boat.facing == Vector2i(0, -1)

		# 2f. 未来 3 格奇数船自动绕中心格旋转纯函数校验
		var odd_pose: Dictionary = BoatEntity.compute_rotated_pose(Vector2i(8, 6), Vector2i(1, 0), 3, BoatEntity.PivotMode.BOW, 1)
		var odd_ok: bool = (int(odd_pose["pivot_mode"]) == BoatEntity.PivotMode.CENTER) and (odd_pose["pivot_cell"] == Vector2i(7, 6)) and (odd_pose["bow_cell"] == Vector2i(7, 5)) and (odd_pose["facing"] == Vector2i(0, -1))

		dual_pivot_ok = sail_ok and p1_ok and p2_ok and p3_ok and p4_ok and after_rot_ok and odd_ok
		p2_commander.clear_selection()
	results["dual_pivot_ghost_rotation"] = dual_pivot_ok
	if not dual_pivot_ok:
		errors.append("双枢轴可逆滚轮虚影旋转或奇数船中心旋转校验失败")

	# 3. 整段路径互斥防穿模 + 阻断船离开后高亮即时刷新
	var mutex_highlight_ok := false
	var east_boat: BoatEntity = null
	for bn in grid_manager.get_all_boats():
		if bn.name == "InitBoat_camp_east":
			east_boat = bn as BoatEntity
			break
	if east_boat != null and p2_commander != null:
		# 东岸船在 row=7 朝西 (bow=(14,7))，在 (11,7)-(11,8) 放一艘纵向阻断船
		var blocker := _spawn_boat(Vector2i(11, 7), Vector2i(0, -1), BoatEntity.OwnerState.NEUTRAL, "SmokeBlocker")
		p2_commander.select_boat_for_control(east_boat)
		var blocked_reach := grid_manager.get_axis_reachable_bows(east_boat, false)
		# 被 (11,7) 阻断，最远只到 (12,7)，绝不能包含 (11,7) 或越过到 (9,7)
		var stop_before_blocker := (Vector2i(12, 7) in blocked_reach) and (not (Vector2i(11, 7) in blocked_reach)) and (not (Vector2i(9, 7) in blocked_reach))
		# 强行越过阻断船航行必须被拒绝（绝对禁止穿模）
		var pierce_rejected := not east_boat.command_sail_to_bow(Vector2i(8, 7), false, false)
		# 移走阻断船后，P2Commander 经由 grid_changed 自动即时更新 _reachable_bows
		if blocker != null:
			grid_manager.unregister_boat(blocker)
			blocker.queue_free()
		var auto_updated := Vector2i(8, 7) in p2_commander._reachable_bows
		mutex_highlight_ok = (blocker != null) and stop_before_blocker and pierce_rejected and auto_updated
		p2_commander.clear_selection()
	results["path_mutex_and_live_highlight"] = mutex_highlight_ok
	if not mutex_highlight_ok:
		errors.append("整段路径防穿模或阻断移开后高亮即时更新校验失败")

	# 4. 船手 A* 动态寻路（含沿青石长廊登船）与断路停步
	restart_match()
	var astar_ok := false
	var astar_west_boat: BoatEntity = null
	for bn in grid_manager.get_all_boats():
		if bn.name == "InitBoat_camp_west":
			astar_west_boat = bn as BoatEntity
			break
	if astar_west_boat != null:
		var w_row := astar_west_boat.get_bow_cell().y
		var dispatch_world := grid_manager.get_harbor_dispatch_world("camp_west")
		var w_moved := astar_west_boat.command_sail_to_bow(Vector2i(4, w_row), false, false)
		astar_west_boat._finish_motion_commit()
		var crew := CrewUnit.new()
		_crews_root.add_child(crew)
		crew.setup(grid_manager, balance, dispatch_world, astar_west_boat, astar_west_boat.get_bow_cell())
		var blocked_when_cut := crew.is_blocked()
		var w_back := astar_west_boat.command_sail_to_bow(Vector2i(1, w_row), false, false)
		astar_west_boat._finish_motion_commit()
		var unblocked_when_linked := not crew.is_blocked()
		# 额外验证沿青石长廊北端（row=5）靠岸船同样可 A* 连通
		var corridor_dock_test := _spawn_boat(Vector2i(1, 5), Vector2i(1, 0), BoatEntity.OwnerState.NEUTRAL, "SmokeCorridorDockBoat")
		var corridor_path_ok := false
		if corridor_dock_test != null:
			var cp := grid_manager.find_crew_path(grid_manager.world_to_grid(dispatch_world), Vector2i(0, 5))
			corridor_path_ok = not cp.is_empty()
			grid_manager.unregister_boat(corridor_dock_test)
			corridor_dock_test.queue_free()
		astar_ok = w_moved and blocked_when_cut and w_back and unblocked_when_linked and corridor_path_ok
		crew.queue_free()
	results["crew_astar_and_block_stop"] = astar_ok
	if not astar_ok:
		errors.append("船手 A* 动态寻路与断路停步校验失败")

	# 5. 敌船入闸自动驶入主河道（零丢船）+ 北水闸常开（2026-12-01 新规则：取消控闸夹伤）
	var wave_gate_ok := false
	_spawn_enemy_wave()
	var enemies_before := _count_alive_enemies()
	var enemy_boats_before := _count_enemy_boats()
	var entered_main := false
	var ferry_synced := true
	for bn in grid_manager.get_all_boats():
		var eb := bn as BoatEntity
		if eb != null and eb.owner_state == BoatEntity.OwnerState.ENEMY:
			if eb.is_busy():
				eb._finish_motion_commit()
			if eb.bow_cell.y >= 0:
				entered_main = true
			var fm := eb.get_node_or_null("FerryModel") as Node3D
			if fm != null and fm.global_position.distance_to(eb.global_position) > 0.08:
				ferry_synced = false
	var toggle_disabled := (not watergate_ctrl.toggle_gate()) and watergate_ctrl.is_open
	wave_gate_ok = (enemies_before >= 1 and enemy_boats_before >= 1 and entered_main and ferry_synced and toggle_disabled)
	results["wave_gate_entry_no_loss_and_always_open"] = wave_gate_ok
	if not wave_gate_ok:
		errors.append("敌船入闸防丢失/船体同步或北水闸常开校验失败: e=%d eb=%d main=%s sync=%s open=%s" % [enemies_before, enemy_boats_before, str(entered_main), str(ferry_synced), str(toggle_disabled)])

	# 6. 汤和受击（含无敌帧免伤 + 正常扣血）与胜负结算全链路
	var combat_finish_ok := false
	var hp_init := tanghe_hp
	if is_instance_valid(tanghe_actor) and tanghe_actor.has_method("trigger_dodge"):
		tanghe_actor.call("trigger_dodge")
	_apply_damage_to_tanghe(1, "无敌帧测试", Vector3(0, 0, 1))
	var inv_blocked := (tanghe_hp == hp_init)
	if is_instance_valid(tanghe_actor):
		tanghe_actor.set("_invincible_timer", 0.0)
		tanghe_actor.set("_dodging", false)
	_tanghe_hurt_inv_timer = 0.0
	_apply_damage_to_tanghe(1, "受击扣血测试", Vector3(0, 0, 1))
	var hurt_applied := (tanghe_hp == hp_init - 1)
	_damage_defense_line(balance.defense_line_max_hp, "冒烟防线归零测试")
	var defeat_ended := (not match_active) and (defense_hp == 0)
	restart_match()
	var restarted_ok := match_active and (defense_hp == balance.defense_line_max_hp) and (tanghe_hp == balance.tanghe_max_hp)
	_finish_match(true, "冒烟坚守胜利测试")
	var victory_ended := (not match_active)
	combat_finish_ok = inv_blocked and hurt_applied and defeat_ended and restarted_ok and victory_ended
	results["tanghe_damage_and_match_result"] = combat_finish_ok
	if not combat_finish_ok:
		errors.append("汤和受击/无敌帧/胜负结算/重开校验失败")

	# 7. 2×4 大船专项验收（2026-12-02 简化版）：刷出对齐中拱 + 5船手在甲板 + 中心旋转 + 首撞小船即停 + 船桨不掉血 + 失控不可夺回 + 耐久归零沉没
	restart_match()
	var big_ok := false
	var big_detail := "null"
	var big_ship := spawn_enemy_big_ship(0)
	if big_ship != null:
		var boatmen_on_big := 0
		for en in get_tree().get_nodes_in_group("combat_enemies"):
			if is_instance_valid(en) and not en.is_queued_for_deletion() and en is EnemyRaider and (en as EnemyRaider).role == EnemyRaider.EnemyRole.BOATMAN:
				if big_ship.is_world_pos_on_deck((en as Node3D).global_position, 0.35, false):
					boatmen_on_big += 1
		var spawn_ok := big_ship.is_big_ship and big_ship.boat_width == 2 and big_ship.boat_length == 4 and big_ship.durability == 6 and big_ship.get_intact_oar_count() == 4 and (boatmen_on_big == 5) and (not big_ship.can_be_captured())
		# 中心旋转几何中心零漂移校验
		var rot_p := BoatEntity.compute_rotated_pose(big_ship.bow_cell, big_ship.facing, 4, BoatEntity.PivotMode.CENTER, 1, 2)
		var old_c := grid_manager.get_cells_center_world(big_ship.get_occupied_cells(), 0.0)
		var new_c := grid_manager.get_cells_center_world(rot_p["cells"], 0.0)
		var center_rot_ok := old_c.distance_to(new_c) < 0.01
		# 在大船正前方放 1 艘小船：撞毁第一艘即停且扣 1 耐久，4 桨完好
		var victim := _spawn_boat(Vector2i(8, 5), Vector2i(0, 1), BoatEntity.OwnerState.NEUTRAL, "SmokeRamVictim")
		var ram_cmd_ok := big_ship.command_sail_to_bow(Vector2i(8, 6), false, false)
		big_ship._finish_motion_commit()
		var ram_small_ok := ram_cmd_ok and victim != null and victim.is_sinking and big_ship.durability == 5 and big_ship.get_intact_oar_count() == 4
		# 船桨不再掉血/破坏
		var b_res := big_ship.damage_nearest_oar(big_ship.get_oar_world_pos(0), 3)
		var oar_intact_ok := (not bool(b_res.get("hit", false))) and big_ship.get_intact_oar_count() == 4 and big_ship.durability == 5
		# P2 小船撞侧面：仅扣 1 耐久 (5->4)，4 桨依然完好
		var side_ram_boat := _spawn_boat(Vector2i(9, 4), Vector2i(-1, 0), BoatEntity.OwnerState.ALLY, "SmokeSideRammer")
		var side_ram_ok := false
		if side_ram_boat != null:
			side_ram_ok = side_ram_boat.command_ram_big_ship(big_ship, side_ram_boat.bow_cell, 1)
			side_ram_ok = side_ram_ok and side_ram_boat.is_sinking and big_ship.get_intact_oar_count() == 4 and big_ship.durability == 4
		# 丢失操控权转中立后不可被任何一方夺回
		big_ship.set_owner_state(BoatEntity.OwnerState.NEUTRAL)
		var no_reclaim_ok := (not big_ship.can_be_captured()) and (not big_ship.accept_ally_crew_into_big_ship(null)) and (not big_ship.assign_enemy_driver(big_ship, false))
		# 剩余 4 点耐久归零 -> 触发沉没
		big_ship.apply_durability_damage(4)
		var sink_ok := big_ship.is_sinking
		big_ok = spawn_ok and center_rot_ok and ram_small_ok and oar_intact_ok and side_ram_ok and no_reclaim_ok and sink_ok
		big_detail = "spawn=%s(b=%d) rot=%s ram=%s oar=%s side=%s norec=%s sink=%s" % [spawn_ok, boatmen_on_big, center_rot_ok, ram_small_ok, oar_intact_ok, side_ram_ok, no_reclaim_ok, sink_ok]
	results["big_ship_core_mechanics"] = big_ok
	if not big_ok:
		errors.append("2×4 大船专项验收失败: " + big_detail)

	# 8. 红警式小人实体化自动接管/备用补位 + 大船分槽位调出 + 精英 1 格跨水 A* + ESC 暂停页校验
	restart_match()
	var rts_ok := false
	# 8a. 验证中立船多小人自动随机选 1 名接管 + 被俘后备用小人立刻补位保持 ALLY
	var test_neutral := _spawn_boat(Vector2i(6, 8), Vector2i(0, 1), BoatEntity.OwnerState.NEUTRAL, "SmokeAutoTakeoverBoat")
	var takeover_ok := false
	if test_neutral != null:
		var c1 := CrewUnit.new()
		_crews_root.add_child(c1)
		c1.setup(grid_manager, balance, test_neutral.global_position + Vector3(0.0, grid_manager.deck_y, 0.3), null, test_neutral.bow_cell)
		c1._has_active_move_order = false
		var c2 := CrewUnit.new()
		_crews_root.add_child(c2)
		c2.setup(grid_manager, balance, test_neutral.global_position + Vector3(0.0, grid_manager.deck_y, -0.3), null, test_neutral.bow_cell)
		c2._has_active_move_order = false
		var took := test_neutral.try_auto_takeover_by_deck_crew()
		var first_driver := test_neutral.stationed_crew
		var cap_spare := test_neutral.capture_ally_crew()
		# 俘虏第 1 人后，第 2 名备用小人应立刻补位使船保持 ALLY
		takeover_ok = took and (test_neutral.owner_state == BoatEntity.OwnerState.ALLY) and is_instance_valid(first_driver) and cap_spare and (test_neutral.stationed_crew != first_driver) and is_instance_valid(test_neutral.stationed_crew)
	# 8b. 验证大船禁止玩家 2 争夺/占领
	var big_slot_ok := false
	var ally_big := _spawn_boat(Vector2i(10, 8), Vector2i(0, 1), BoatEntity.OwnerState.NEUTRAL, "SmokeAllyBigSlots", 4, 2)
	if ally_big != null:
		big_slot_ok = (not ally_big.can_be_captured()) and (not ally_big.accept_ally_crew_into_big_ship(null))
	# 8c. 验证精英 1 格跨水 A* 寻路
	var elite_gap_ok := false
	var b_left := _spawn_boat(Vector2i(3, 13), Vector2i(0, 1), BoatEntity.OwnerState.NEUTRAL, "SmokeGapLeft")
	var b_right := _spawn_boat(Vector2i(5, 13), Vector2i(0, 1), BoatEntity.OwnerState.NEUTRAL, "SmokeGapRight")
	if b_left != null and b_right != null:
		var ep := grid_manager.find_elite_path(Vector2i(3, 13), Vector2i(5, 13))
		var has_jump := false
		for step_d in ep:
			if bool(step_d.get("is_jump", false)):
				has_jump = true
				break
		elite_gap_ok = (ep.size() >= 2) and has_jump
	# 8d. 验证 ESC 暂停设置页开关与暂停状态
	var pause_ok := false
	if hud != null:
		hud.set_pause_menu_open(true)
		var opened := hud.is_pause_menu_open() and get_tree().paused
		hud.set_pause_menu_open(false)
		var closed := (not hud.is_pause_menu_open()) and (not get_tree().paused)
		pause_ok = opened and closed
	# 8e. 暂停页手柄导航专项：旧缺陷为「上行已选中 + 底部按钮仍残留原生焦点金框」同时亮两处，
	#     现要求任意时刻全页仅 1 处高亮、且没有任何控件持有 Godot 原生焦点（否则 D-pad 会被内置焦点导航吞掉）。
	var pause_nav_ok := false
	var pause_nav_notes: Array[String] = []
	if hud != null:
		hud.set_pause_menu_open(true)
		pause_nav_ok = _pause_single_selection_ok(hud, "打开暂停页", pause_nav_notes)
		var fov_slider := hud.get("_cam_fov_slider") as HSlider
		var fov_before := fov_slider.value if fov_slider != null else 0.0
		# 真实手柄事件路径：先横移到「重新开始」，再连按上十字键停在「透视视野」（即用户截图状态）
		var right_ev := InputEventJoypadButton.new()
		right_ev.device = 0
		right_ev.button_index = JOY_BUTTON_DPAD_RIGHT
		right_ev.pressed = true
		hud._unhandled_input(right_ev)
		hud._unhandled_input(right_ev)
		pause_nav_ok = _pause_single_selection_ok(hud, "底部横移到重新开始", pause_nav_notes) and pause_nav_ok
		var up_ev := InputEventJoypadButton.new()
		up_ev.device = 0
		up_ev.button_index = JOY_BUTTON_DPAD_UP
		up_ev.pressed = true
		for _i in range(3):
			hud._unhandled_input(up_ev)
		pause_nav_ok = _pause_single_selection_ok(hud, "上移到透视视野", pause_nav_notes) and pause_nav_ok
		var state_fov: Dictionary = hud.debug_pause_selection_state()
		var fov_row_ok := ("透视视野：" in (state_fov.get("arrow_rows", []) as Array))
		# 左右十字键直接调参，且调参后仍保持单一高亮
		var left_ev := InputEventJoypadButton.new()
		left_ev.device = 0
		left_ev.button_index = JOY_BUTTON_DPAD_LEFT
		left_ev.pressed = true
		hud._unhandled_input(left_ev)
		var fov_changed := fov_slider != null and absf(fov_slider.value - (fov_before - 0.5)) < 0.001
		pause_nav_ok = _pause_single_selection_ok(hud, "透视视野左调参", pause_nav_notes) and pause_nav_ok
		# 再回到底部操作行，确认金框只落在「重新开始」一个按钮上（回行后选中索引仍为重新开始，先右再左做一次往返）
		var down_ev := InputEventJoypadButton.new()
		down_ev.device = 0
		down_ev.button_index = JOY_BUTTON_DPAD_DOWN
		down_ev.pressed = true
		for _i in range(3):
			hud._unhandled_input(down_ev)
		hud._unhandled_input(right_ev)
		hud._unhandled_input(left_ev)
		pause_nav_ok = _pause_single_selection_ok(hud, "回到底部重新开始", pause_nav_notes) and pause_nav_ok
		var state_actions: Dictionary = hud.debug_pause_selection_state()
		var action_plate_ok := ("重新开始" in (state_actions.get("plate_buttons", []) as Array))
		pause_nav_ok = pause_nav_ok and fov_row_ok and fov_changed and action_plate_ok
		if not (fov_row_ok and fov_changed and action_plate_ok):
			pause_nav_notes.append("fov_row=%s fov_changed=%s action_plate=%s" % [str(fov_row_ok), str(fov_changed), str(action_plate_ok)])
		hud.set_pause_menu_open(false)
	rts_ok = takeover_ok and big_slot_ok and elite_gap_ok and pause_ok and pause_nav_ok
	results["rts_crew_box_elite_and_pause"] = rts_ok
	if not rts_ok:
		errors.append("RTS小人自动接管/大船槽位/精英跨水A*/ESC暂停校验失败: takeover=%s slot=%s elite=%s pause=%s pause_nav=%s notes=%s" % [str(takeover_ok), str(big_slot_ok), str(elite_gap_ok), str(pause_ok), str(pause_nav_ok), str(pause_nav_notes)])

	results["passed"] = errors.is_empty()
	results["errors"] = errors
	return results


func _pause_single_selection_ok(hud: BattleHUD, context: String, notes: Array[String]) -> bool:
	## 暂停页「只允许一处高亮且无原生焦点」断言，失败时把完整状态写进 notes 便于定位。
	if hud == null:
		notes.append("%s -> hud=null" % context)
		return false
	var ok := hud.pause_has_single_selection()
	if not ok:
		notes.append("%s -> %s" % [context, JSON.stringify(hud.debug_pause_selection_state())])
	return ok


func setup_verify_shot_2() -> void:
	## 为实机截屏 2 布置清晰战况：
	## 1. 在北水闸中拱（col 7-8）刷新 1 艘 2×4 敌方楼船（大船）并驶入中游（row 4..7），展示福船低楼、4 只船桨、左右梯子与状态标签；
	## 2. 选中西岸水军营地初始小船（InitBoat_camp_west），展示绿色航线与对大船侧面的红色攻击撞击提示。
	var west_boat: BoatEntity = null
	for bn in grid_manager.get_all_boats():
		if bn.name == "InitBoat_camp_west" or bn.name == "InitBoat_harbor_nw":
			west_boat = bn as BoatEntity
			break
	if west_boat == null:
		for bn in grid_manager.get_all_boats():
			var b := bn as BoatEntity
			if b != null and b.is_controllable_by_p2():
				west_boat = b
				break

	var big_ship := spawn_enemy_big_ship(0)
	if big_ship != null:
		big_ship.command_sail_to_bow(Vector2i(8, 7), true, false)
		big_ship._finish_motion_commit()

	var gate_c2: int = grid_manager.watergate_cols[grid_manager.watergate_cols.size() - 1] if not grid_manager.watergate_cols.is_empty() else 10
	var e_boat_2 := _spawn_boat(Vector2i(gate_c2, 2), Vector2i(0, 1), BoatEntity.OwnerState.ENEMY, "VerifyEnemyBoat_2", 2)
	if e_boat_2 != null:
		_spawn_enemy_raider(e_boat_2.get_helm_world_pos(), false, EnemyRaider.EnemyRole.BOATMAN, e_boat_2)
		_spawn_enemy_raider(e_boat_2.to_global(Vector3(0.0, grid_manager.deck_y, -0.45)), false, EnemyRaider.EnemyRole.SAMURAI, null)

	if west_boat != null and p2_commander != null:
		p2_commander.select_boat_for_control(west_boat, Vector2i(4, west_boat.get_bow_cell().y))

	if hud:
		hud.show_alert("⚠ 敌方 2×4 楼船入闸！选中己方小船可直撞其侧面削减耐久！", 4.0)
	_refresh_hud_counts()
