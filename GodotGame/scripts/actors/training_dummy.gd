extends CharacterBody3D
## 《一舟两岸》演武敌人靶（普通敌人 3 滴血 / 高级精英 5 滴血）
## 严格执行网格击退规则（1 格 = 2.5m）：
## - 普通敌人：普攻半格(1.25m) / 普通飞踢 1 格(2.50m) / 完美飞踢 3 格(7.50m)；
## - 精英敌人：非斩杀击退距离一律减半（0.25 / 0.5 / 1.5 格）；
## - 斩杀飞踢（仅限完美飞踢且本次 2 滴血伤害正好击杀）：无视精英减半，触发超级冒烟弹飞+撞墙反弹；
## - 头顶使用清晰直观的「次数格血条」。

const KNOCKBACK_DECEL: float = 22.0

@export var display_name: String = "倭寇小兵"
@export var is_elite: bool = false
@export var max_hp: int = 3
@export var hit_radius: float = 0.36
@export var auto_respawn_seconds: float = 3.2
@export var show_hitbox_debug: bool = false:
	set(v):
		show_hitbox_debug = v
		_update_debug_ring_visibility()

@onready var _sprite: Sprite3D = get_node_or_null("DummySprite")
@onready var _shadow: MeshInstance3D = get_node_or_null("ContactShadow")
@onready var _hp_label: Label3D = get_node_or_null("InfoLabel")
@onready var _hp_bar_root: Node3D = get_node_or_null("HpBarRoot")

var _hp: int = 3
var _spawn_pos: Vector3 = Vector3.ZERO
var _base_tint: Color = Color.WHITE
var _vel: Vector3 = Vector3.ZERO
var _state: String = "alive" # alive | dying_slide | launched_dead | sunk
var _flash_timer: float = 0.0
var _state_timer: float = 0.0
var _respawn_timer: float = 0.0
var _bounce_count: int = 0
var _rocket_puff_timer: float = 0.0
var _smoke_emitter: CPUParticles3D = null
var _rocket_player_3d: AudioStreamPlayer3D = null
var _rocket_ramp_active: bool = false
var _rocket_ramp_start_usec: int = 0
var _rocket_fade_active: bool = false
var _rocket_fade_start_usec: int = 0
var _rocket_fade_from_db: float = 1.5
var _ground_y: float = 0.48
var _base_pixel_size: float = 0.072

var _pip_meshes: Array[MeshInstance3D] = []
var _mat_pip_full: StandardMaterial3D = null
var _mat_pip_empty: StandardMaterial3D = null
var _debug_ring_node: MeshInstance3D = null
var _debug_ring_mat: StandardMaterial3D = null


func _ready() -> void:
	add_to_group("combat_enemies")
	_spawn_pos = global_position
	_ground_y = _spawn_pos.y
	if max_hp <= 0:
		max_hp = 5 if is_elite else 3
	_hp = max_hp

	if is_elite:
		_base_tint = Color(0.95, 0.72, 0.36, 1.0)
		_base_pixel_size = 0.088
	else:
		_base_tint = Color(0.76, 0.84, 0.92, 1.0)
		_base_pixel_size = 0.072

	if _sprite:
		_sprite.pixel_size = _base_pixel_size
		_sprite.modulate = _base_tint

	_smoke_emitter = CombatVFXFactory.create_smoke_trail_emitter()
	add_child(_smoke_emitter)
	_smoke_emitter.position = Vector3(0.0, 0.55, 0.0)

	# 3D 空间窜天猴播放器：挂载在敌人本体上，随高空抛物线飞远自动按距离衰减 + 立体声方位追踪 + 物理多普勒！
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

	_build_segmented_hp_bar()
	_build_debug_hitbox_ring()
	_update_visual_ui()
	_update_debug_ring_visibility()


func _play_sfx(event_id: String, vol_db: float = 0.0, pitch_mul: float = 1.0) -> void:
	var am := get_node_or_null("/root/AudioManager")
	if am and am.has_method("play_sfx"):
		am.call("play_sfx", event_id, vol_db, pitch_mul)


func _start_rocket_whistle_3d() -> void:
	## 与斩杀爆炸同步启动 3D 空间窜天猴啸叫：前 0.26s 音量由低(-14 dB)平滑拉高至正常(+1.8 dB)，
	## 既不盖过第一瞬大爆炸，又紧接着随敌人飞远自动 3D 距离衰减与多普勒拖长尾音！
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
	## 使用真实系统时钟驱动 3D 窜天猴音量包络，不受黑白闪 Engine.time_scale 冻结影响！
	if not _rocket_player_3d:
		return
	if not _rocket_player_3d.playing:
		_rocket_ramp_active = false
		_rocket_fade_active = false
		return
	var now_usec := Time.get_ticks_usec()
	if _rocket_ramp_active:
		var t := clampf(float(now_usec - _rocket_ramp_start_usec) / 260000.0, 0.0, 1.0)
		# 从低(-14 dB)平滑拉升至正常响亮(+1.8 dB)，前 0.22s 完美让位给爆炸主爆点，随后顺势顶起长啸！
		var eased := smoothstep(0.0, 1.0, t)
		_rocket_player_3d.volume_db = lerpf(-14.0, 1.8, eased)
		if t >= 1.0:
			_rocket_ramp_active = false
	elif _rocket_fade_active:
		var ft := clampf(float(now_usec - _rocket_fade_start_usec) / 180000.0, 0.0, 1.0)
		_rocket_player_3d.volume_db = lerpf(_rocket_fade_from_db, -36.0, ft)
		if ft >= 1.0:
			_rocket_fade_active = false
			_rocket_player_3d.stop()


func set_hitbox_debug(enabled: bool) -> void:
	show_hitbox_debug = enabled


func _build_debug_hitbox_ring() -> void:
	var imm := ImmediateMesh.new()
	var r := get_hit_radius()
	var segs := 28
	imm.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for i in range(segs + 1):
		var a := float(i) / float(segs) * TAU
		imm.surface_add_vertex(Vector3(cos(a) * r, 0.06, sin(a) * r))
	imm.surface_end()

	_debug_ring_mat = StandardMaterial3D.new()
	_debug_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_debug_ring_mat.albedo_color = Color(1.0, 0.88, 0.18, 0.95)
	_debug_ring_mat.no_depth_test = true
	_debug_ring_mat.render_priority = 10

	_debug_ring_node = MeshInstance3D.new()
	_debug_ring_node.mesh = imm
	_debug_ring_node.material_override = _debug_ring_mat
	_debug_ring_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_debug_ring_node)


func _update_debug_ring_visibility() -> void:
	if _debug_ring_node:
		_debug_ring_node.visible = show_hitbox_debug and (_state == "alive")


func _build_segmented_hp_bar() -> void:
	## 构建直观易读的次数格血条（每 1 滴血 1 个独立分格，普通 3 格 / 精英 5 格）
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
	var total_w := float(max_hp) * pip_w + float(max(max_hp - 1, 0)) * gap

	# 深墨外框（精英带暗金描边底板）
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


func is_alive_target() -> bool:
	return _state == "alive"


func get_hit_radius() -> float:
	return hit_radius * (1.18 if is_elite else 1.0)


func reset_dummy() -> void:
	_state = "alive"
	_hp = max_hp
	_vel = Vector3.ZERO
	_flash_timer = 0.0
	_state_timer = 0.0
	_respawn_timer = 0.0
	_bounce_count = 0
	_rocket_puff_timer = 0.0
	_rocket_ramp_active = false
	_rocket_fade_active = false
	if _rocket_player_3d and _rocket_player_3d.playing:
		_rocket_player_3d.stop()
	global_position = _spawn_pos
	_ground_y = _spawn_pos.y
	reset_physics_interpolation()
	if _sprite:
		_sprite.visible = true
		_sprite.rotation = Vector3.ZERO
		_sprite.scale = Vector3.ONE
		_sprite.modulate = _base_tint
	if _shadow:
		_shadow.visible = true
	if _smoke_emitter:
		_smoke_emitter.emitting = false
	_update_visual_ui()


func apply_combat_hit(
	damage: int,
	knock_dir: Vector3,
	base_knockback_dist_m: float,
	is_kick: bool = false,
	is_perfect_kick: bool = false,
	from_shockwave: bool = false
) -> Dictionary:
	## 精确击退结算：
	## - base_knockback_dist_m 为对普通敌人的标准击退距离（米）：普攻 1.25m / 普踢 2.50m / 完美飞踢 7.50m；
	## - 精英敌人所有非斩杀击退距离一律减半（* 0.5）；
	## - 仅“完美飞踢 + 本次伤害正好杀死敌人”触发斩杀飞踢（超级冒烟弹射反弹，精英不减半）。
	if _state != "alive":
		return {"hit": false}

	var dir := Vector3(knock_dir.x, 0.0, knock_dir.z)
	if dir.length_squared() < 0.001:
		dir = Vector3(0.0, 0.0, -1.0)
	dir = dir.normalized()

	var effective_damage: int = maxi(damage, 0)
	var elite_half: bool = is_elite and not (is_perfect_kick and (_hp - effective_damage) <= 0)
	var target_dist_m: float = base_knockback_dist_m * (0.5 if is_elite else 1.0)

	_hp = maxi(_hp - effective_damage, 0)
	var killed := (_hp <= 0)
	var is_kill_kick := killed and is_perfect_kick
	var hit_world := global_position + Vector3(0.0, 0.68, 0.0)
	var parent := get_parent() if get_parent() else self

	# 闪白反馈
	_flash_timer = 0.14
	if _sprite:
		_sprite.modulate = Color(2.2, 2.2, 2.2, 1.0)

	# 浮动状态提示
	if is_kill_kick:
		_spawn_floating_tag("斩杀飞踢!!", Color(1.0, 0.26, 0.16, 1.0))
	elif is_perfect_kick:
		_spawn_floating_tag("完美飞踢 -2", Color(1.0, 0.86, 0.22, 1.0))
	elif is_kick and is_elite:
		_spawn_floating_tag("重甲半退 -1", Color(0.75, 0.86, 1.0, 1.0))
	elif from_shockwave:
		_spawn_floating_tag("冲击波震退!", Color(0.95, 0.96, 1.0, 1.0))

	# 分级受击特效
	if is_kill_kick:
		CombatVFXFactory.spawn_hit_burst(parent, hit_world, dir, "kill_combo")
	elif is_perfect_kick:
		CombatVFXFactory.spawn_hit_burst(parent, hit_world, dir, "perfect_kick")
	elif is_elite and is_kick and not is_perfect_kick:
		CombatVFXFactory.spawn_hit_burst(parent, hit_world, dir, "armor_spark")
	else:
		CombatVFXFactory.spawn_hit_burst(parent, hit_world, dir, "blood")

	# 精确物理速度求解：恒定减速度 KNOCKBACK_DECEL 下 v0 = sqrt(2 * a * S)
	if is_kill_kick:
		# 斩杀飞踢（精英/普通同等力度）-> 窜天猴式高昂抛物线浓烟弹飞 + 撞墙反弹！
		_state = "launched_dead"
		_state_timer = 0.0
		_bounce_count = 0
		_rocket_puff_timer = 0.0
		_vel = dir * 19.5 + Vector3(0.0, 12.2, 0.0)
		if _smoke_emitter:
			_smoke_emitter.emitting = true
		if _shadow:
			_shadow.visible = false
		_start_rocket_whistle_3d()
	elif killed:
		# 普通挥剑或普通飞踢击杀 -> 按标准击退距离滑动后倒地消散（不冒烟弹飞）
		_state = "dying_slide"
		_state_timer = 0.0
		var v0 := sqrt(2.0 * KNOCKBACK_DECEL * maxf(target_dist_m, 0.1))
		_vel = dir * v0 + Vector3(0.0, 1.2, 0.0)
		if _shadow:
			_shadow.visible = false
		_play_sfx("enemy_defeat", 0.5 if is_elite else 0.0, 0.90 if is_elite else 1.02)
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
	lbl.global_position = global_position + Vector3(0.0, 1.62, 0.0)

	var tw := lbl.create_tween().set_parallel(true)
	tw.tween_property(lbl, "global_position:y", lbl.global_position.y + 0.72, 0.58)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.58)
	tw.chain().tween_callback(func() -> void:
		if is_instance_valid(lbl):
			lbl.queue_free()
	)


func _update_visual_ui() -> void:
	var show_ui := (_state == "alive")
	if _hp_label:
		if show_ui:
			_hp_label.text = ("[精英] " + display_name) if is_elite else display_name
			_hp_label.visible = true
		else:
			_hp_label.visible = false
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


func _estimate_support_surface_y(pos: Vector3) -> float:
	if pos.x <= -10.35 or pos.x >= 10.35:
		return 1.15
	if absf(pos.x - (-6.25)) <= 1.20 and absf(pos.z - 12.2) <= 2.55:
		return 0.48
	if absf(pos.x - (-8.65)) <= 1.20 and absf(pos.z - (-7.5)) <= 2.55:
		return 0.48
	if absf(pos.x - (-2.5)) <= 2.55 and absf(pos.z - 1.25) <= 1.20:
		return 0.48
	if absf(pos.x - 3.75) <= 1.20 and absf(pos.z - (-12.5)) <= 2.55:
		return 0.48
	return -1.0


func _handle_wall_bounds_bounce(allow_bounce_vfx: bool) -> void:
	var bounced := false
	var normal := Vector3.ZERO
	var p := global_position

	if p.x < -16.6:
		p.x = -16.6
		normal = Vector3(1.0, 0.0, 0.0)
		bounced = true
	elif p.x > 16.6:
		p.x = 16.6
		normal = Vector3(-1.0, 0.0, 0.0)
		bounced = true
	if p.z < -15.6:
		p.z = -15.6
		normal = Vector3(0.0, 0.0, 1.0)
		bounced = true
	elif p.z > 16.4:
		p.z = 16.4
		normal = Vector3(0.0, 0.0, -1.0)
		bounced = true

	if _state == "launched_dead" and p.y < 1.05:
		if p.x < -10.05 and _vel.x < -0.5 and _spawn_pos.x > -10.35:
			p.x = -10.05
			normal = Vector3(1.0, 0.0, 0.0)
			bounced = true
		elif p.x > 10.05 and _vel.x > 0.5 and _spawn_pos.x < 10.35:
			p.x = 10.05
			normal = Vector3(-1.0, 0.0, 0.0)
			bounced = true

	if bounced:
		global_position = p
		if allow_bounce_vfx:
			var horiz := Vector3(_vel.x, 0.0, _vel.z).bounce(normal) * 0.78
			_vel.x = horiz.x
			_vel.z = horiz.z
			_vel.y = maxf(_vel.y * 0.55, 4.2)
			_bounce_count += 1
			var parent := get_parent() if get_parent() else self
			CombatVFXFactory.spawn_wall_bounce_puff(parent, global_position + Vector3(0.0, 0.65, 0.0), normal)
			_play_sfx("wall_bounce")
			var impact_ctrl := get_tree().get_first_node_in_group("impact_frame_controller")
			if impact_ctrl and impact_ctrl.has_method("trigger_camera_shake"):
				impact_ctrl.call("trigger_camera_shake", 0.14, 0.12)
		else:
			_vel.x = 0.0
			_vel.z = 0.0


func _process(_delta: float) -> void:
	_orient_hp_bar_to_camera()
	_update_rocket_audio_envelope()


func _physics_process(delta: float) -> void:
	if _flash_timer > 0.0:
		_flash_timer -= delta
		if _flash_timer <= 0.0 and _sprite:
			_sprite.modulate = _base_tint

	if _state == "sunk":
		_respawn_timer += delta
		if _respawn_timer >= auto_respawn_seconds:
			reset_dummy()
		return

	if _state == "launched_dead":
		# 斩杀飞踢专属：窜天猴式高空抛物线浓烟弹飞 + 撞墙物理反弹 + 翻滚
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

		_handle_wall_bounds_bounce(true)

		# 飞行沿途每隔 0.065s 喷出一簇浓密火药烟团与火星，形成极明显的窜天猴拉烟弧线！
		_rocket_puff_timer += delta
		if _rocket_puff_timer >= 0.065:
			_rocket_puff_timer = 0.0
			var puff_parent := get_parent() if get_parent() else self
			CombatVFXFactory.spawn_rocket_smoke_puff(puff_parent, global_position + Vector3(0.0, 0.55, 0.0), _vel)

		if _sprite:
			_sprite.rotation.z += delta * 18.0

		var surf_y := _estimate_support_surface_y(global_position)
		if surf_y < 0.0 and global_position.y <= 0.12:
			_trigger_water_ko()
			return
		elif surf_y >= 0.0 and global_position.y <= surf_y and _vel.y < 0.0:
			global_position.y = surf_y
			if absf(_vel.y) > 2.2 and _bounce_count < 3:
				_vel.y = -_vel.y * 0.48
				_vel.x *= 0.72
				_vel.z *= 0.72
				_bounce_count += 1
				var parent := get_parent() if get_parent() else self
				CombatVFXFactory.spawn_foot_dust(parent, global_position, _vel, 1.35, true)
			else:
				_vel *= 0.75

		if _state_timer >= 1.85:
			_state = "sunk"
			_respawn_timer = 0.0
			if _sprite:
				_sprite.visible = false
			if _smoke_emitter:
				_smoke_emitter.emitting = false
			_fade_out_rocket_whistle_3d()
			_update_visual_ui()
		return

	if _state == "dying_slide":
		# 非斩杀击杀（剑斩或普通飞踢扣完最后一滴血）：按精确距离滑退并倾倒消散
		_state_timer += delta
		var surf_y := _estimate_support_surface_y(global_position)
		if surf_y < 0.0:
			_vel.y -= 20.0 * delta
			global_position += _vel * delta
			if _sprite:
				_sprite.rotation.z += delta * 9.0
			if global_position.y <= 0.12:
				_trigger_water_ko()
				return
		else:
			_ground_y = surf_y
			_vel.y -= 18.0 * delta
			global_position += _vel * delta
			if global_position.y <= _ground_y:
				global_position.y = _ground_y
				_vel.y = 0.0
			var h_spd := Vector2(_vel.x, _vel.z).length()
			var next_spd := maxf(h_spd - KNOCKBACK_DECEL * delta, 0.0)
			if h_spd > 0.001:
				var ratio := next_spd / h_spd
				_vel.x *= ratio
				_vel.z *= ratio
			_handle_wall_bounds_bounce(false)
			if _sprite:
				_sprite.rotation.z = lerpf(_sprite.rotation.z, 1.45, clampf(delta * 10.0, 0.0, 1.0))
		if _state_timer >= 0.65:
			_state = "sunk"
			_respawn_timer = 0.0
			if _sprite:
				_sprite.visible = false
			_update_visual_ui()
		return

	# 存活态精确网格距离击退滑行（v0 = sqrt(2 * KNOCKBACK_DECEL * S)）
	if _vel.length_squared() > 0.0004:
		var surf_y := _estimate_support_surface_y(global_position)
		if surf_y < 0.0:
			_vel.y -= 20.0 * delta
			global_position += _vel * delta
			if _sprite:
				_sprite.rotation.z += delta * 9.0
			if global_position.y <= 0.12:
				_trigger_water_ko()
				return
		else:
			_ground_y = surf_y
			_vel.y -= 18.0 * delta
			global_position.x += _vel.x * delta
			global_position.z += _vel.z * delta
			global_position.y += _vel.y * delta
			if global_position.y <= _ground_y:
				global_position.y = _ground_y
				_vel.y = 0.0
			# 无论短暂腾空还是着地，水平方向统一按恒定减速度精确制动，保证实测位移精确等于 0.5/1/3 格！
			var h_spd := Vector2(_vel.x, _vel.z).length()
			if h_spd > 0.001:
				var next_spd := maxf(h_spd - KNOCKBACK_DECEL * delta, 0.0)
				var ratio := next_spd / h_spd
				_vel.x *= ratio
				_vel.z *= ratio
			_handle_wall_bounds_bounce(false)


func _trigger_water_ko() -> void:
	_state = "sunk"
	_respawn_timer = 0.0
	if _sprite:
		_sprite.visible = false
	if _shadow:
		_shadow.visible = false
	if _smoke_emitter:
		_smoke_emitter.emitting = false
	_fade_out_rocket_whistle_3d()
	var parent := get_parent() if get_parent() else self
	CombatVFXFactory.spawn_water_splash(parent, global_position, 1.25 if is_elite else 1.0)
	_play_sfx("water_splash", 1.2 if is_elite else 0.0, 0.88 if is_elite else 1.03)
	_spawn_floating_tag("落水地形杀!!", Color(0.55, 0.92, 1.0, 1.0))
	_update_visual_ui()
