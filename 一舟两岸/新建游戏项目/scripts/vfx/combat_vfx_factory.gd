class_name CombatVFXFactory
extends RefCounted
## 《一舟两岸》HD-2D 像素战斗特效统一生成工厂
## 涵盖：攻击边界刀光弧、脚底扬尘、疾跑破风条与残影、分级受击血花/金属火花/打击星芒、
##       完美飞踢斩杀范围冲击波环、撞墙反弹烟团、落水像素水花。

const SHADER_SLASH := preload("res://assets/shaders/pixel_slash_arc.gdshader")
const SHADER_SHOCKWAVE := preload("res://assets/shaders/pixel_shockwave.gdshader")
const SHADER_STARBURST := preload("res://assets/shaders/pixel_starburst.gdshader")
const SHADER_WATER_RIPPLE := preload("res://assets/shaders/water_ripple_ring_hd2d.gdshader")

static var _pixel_quad_cache: Dictionary = {}
static var _slash_mesh_cache: Dictionary = {}
static var _burst_color_ramp_cache: Gradient = null
static var _smoke_scale_curve_cache: Curve = null
static var _smoke_color_ramp_cache: Gradient = null
static var _prewarmed_once: bool = false


static func prewarm_combat_shaders(parent: Node) -> void:
	## 网页/全端启动期离线预热全部战斗着色器与粒子管线（仅绘制 2 帧微缩不可见面片后释放），
	## 彻底消灭实战首次按 J 挥剑、I 飞踢、受击火花、斩杀波时的 100-150ms WebGL2 同步编译卡顿尖峰！
	if _prewarmed_once or parent == null or not is_instance_valid(parent):
		return
	_prewarmed_once = true
	var holder := Node3D.new()
	holder.name = "VFXShaderPrewarm"
	holder.position = Vector3(0.0, -8.0, 0.0)
	holder.scale = Vector3(0.001, 0.001, 0.001)
	parent.add_child(holder)

	var shaders_to_warm: Array[Shader] = [SHADER_SLASH, SHADER_SHOCKWAVE, SHADER_STARBURST, SHADER_WATER_RIPPLE]
	var q := QuadMesh.new()
	q.size = Vector2(0.1, 0.1)
	for sh in shaders_to_warm:
		if sh != null:
			var mi := MeshInstance3D.new()
			mi.mesh = q
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var sm := ShaderMaterial.new()
			sm.shader = sh
			mi.material_override = sm
			holder.add_child(mi)

	# 预热 CPUParticles3D 像素粒子管线 + 刀光网格缓存
	var cp := CPUParticles3D.new()
	cp.amount = 1
	cp.one_shot = true
	cp.lifetime = 0.08
	cp.mesh = _make_pixel_quad_mesh(0.085, Color(1.0, 0.84, 0.38, 0.96), 1.35)
	cp.color_ramp = _get_shared_burst_ramp()
	cp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(cp)
	cp.emitting = true

	var lbl := Label3D.new()
	lbl.text = "斩"
	lbl.font_size = 24
	holder.add_child(lbl)

	_get_cached_volumetric_slash_mesh(1.50, 105.0, 1.0)
	_get_cached_volumetric_slash_mesh(1.50, 105.0, -1.0)

	var tw := holder.create_tween()
	tw.tween_interval(0.12)
	tw.tween_callback(func() -> void:
		if is_instance_valid(holder):
			holder.queue_free()
	)


static func _make_quad_mat(col: Color, emission_mul: float = 0.0, unshaded: bool = true) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if unshaded else BaseMaterial3D.SHADING_MODE_PER_PIXEL
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	if emission_mul > 0.01:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = emission_mul
	return m


static func _make_pixel_quad_mesh(sz: float, col: Color, emission_mul: float = 0.0) -> QuadMesh:
	var key := "%.3f|%.2f,%.2f,%.2f,%.2f|%.2f" % [sz, col.r, col.g, col.b, col.a, emission_mul]
	if _pixel_quad_cache.has(key):
		return _pixel_quad_cache[key] as QuadMesh
	var q := QuadMesh.new()
	q.size = Vector2(sz, sz)
	q.material = _make_quad_mat(col, emission_mul)
	_pixel_quad_cache[key] = q
	return q


static func _get_shared_burst_ramp() -> Gradient:
	if _burst_color_ramp_cache == null:
		var grad := Gradient.new()
		grad.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
		grad.add_point(0.65, Color(1.0, 1.0, 1.0, 0.92))
		grad.set_color(grad.get_point_count() - 1, Color(0.9, 0.9, 0.9, 0.0))
		_burst_color_ramp_cache = grad
	return _burst_color_ramp_cache


static func _spawn_burst_particles(
	parent: Node,
	world_pos: Vector3,
	amount: int,
	lifetime: float,
	pixel_size: float,
	base_color: Color,
	dir: Vector3,
	spread_deg: float,
	vel_min: float,
	vel_max: float,
	gravity: Vector3,
	emission_mul: float = 0.0,
	flat_ring_radius: float = 0.0
) -> CPUParticles3D:
	## 全端零编译卡顿爆发粒子（CPUParticles3D + 静态共享 QuadMesh/Gradient）：
	## 视觉 100% 保持像素块爆发质感，彻底消除 WebGL2 Transform Feedback 运行期着色器编译卡顿！
	var cp := CPUParticles3D.new()
	cp.amount = max(amount, 1)
	cp.one_shot = true
	cp.explosiveness = 0.92
	cp.lifetime = lifetime
	cp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cp.mesh = _make_pixel_quad_mesh(pixel_size, base_color, emission_mul)

	if flat_ring_radius > 0.01:
		cp.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
		cp.emission_ring_axis = Vector3.UP
		cp.emission_ring_radius = flat_ring_radius
		cp.emission_ring_inner_radius = flat_ring_radius * 0.4
		cp.emission_ring_height = 0.05
	cp.direction = dir.normalized() if dir.length_squared() > 0.001 else Vector3.UP
	cp.spread = spread_deg
	cp.initial_velocity_min = vel_min
	cp.initial_velocity_max = vel_max
	cp.gravity = gravity
	cp.damping_min = 1.6
	cp.damping_max = 3.2
	cp.scale_amount_min = 0.65
	cp.scale_amount_max = 1.35
	cp.color_ramp = _get_shared_burst_ramp()

	parent.add_child(cp)
	cp.global_position = world_pos
	cp.emitting = true

	var tw := cp.create_tween()
	tw.tween_interval(lifetime + 0.35)
	tw.tween_callback(cp.queue_free)
	return cp


static func _build_volumetric_slash_mesh(attack_radius: float, arc_deg: float, sweep_dir: float = 1.0) -> ArrayMesh:
	## 构建双层立体交错斜劈剑弧 ArrayMesh：
	## 1) 主弧面：内缘紧贴手持剑柄(0.18~0.34m)起手，外缘严格对齐 attack_radius，右肩高举 -> 左前下斜劈并带微弧碗度；
	## 2) 副立体厚度翼面：沿外刃垂直主弧面立起流线型立体厚度脊(中段厚 0.44m)，彻底杜绝侧面朝向时“扁成一条缝”！
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var segs := 28
	var half_rad := deg_to_rad(arc_deg * 0.5)

	var p_in_arr: Array[Vector3] = []
	var p_mid_arr: Array[Vector3] = []
	var p_out_arr: Array[Vector3] = []
	var p_ridge_top_arr: Array[Vector3] = []
	var p_ridge_mid_arr: Array[Vector3] = []
	var p_ridge_bot_arr: Array[Vector3] = []

	for i in range(segs + 1):
		var u := float(i) / float(segs)
		# u=0 从右肩前方(+half_rad)起刀 -> u=1 扫到左前下方(-half_rad)
		var ang := lerpf(half_rad * sweep_dir, -half_rad * sweep_dir, u)
		var rad_dir := Vector3(sin(ang), 0.0, -cos(ang))
		var env := sin(u * PI)

		# 贴手内径：从 0.18m~0.34m 紧贴汤和手臂/持剑点出发，不再半空悬空起手
		var r_in := lerpf(0.18, 0.34, env)
		# 外径严格对齐真实攻击距离边界，两头自然收锋
		var r_out := attack_radius * lerpf(0.76, 1.00, pow(maxf(env, 0.0), 0.35))
		var r_mid := lerpf(r_in, r_out, 0.54)

		# 右肩持剑高举(+0.42m) -> 左前下(-0.22m) 自然立体斜劈高度轨迹（紧贴手持高度，不擦头盔）
		var y_in := lerpf(0.14, -0.06, u)
		var y_out := lerpf(0.42, -0.22, u) + env * 0.05
		var y_mid := lerpf(y_in, y_out, 0.54) + env * 0.05

		var p_in := rad_dir * r_in + Vector3(0.0, y_in, 0.0)
		var p_mid := rad_dir * r_mid + Vector3(0.0, y_mid, 0.0)
		var p_out := rad_dir * r_out + Vector3(0.0, y_out, 0.0)

		p_in_arr.append(p_in)
		p_mid_arr.append(p_mid)
		p_out_arr.append(p_out)

		# 副立体厚度翼面：沿外刃脊线垂直于主弧面上下撑开立体剑气厚壁
		var tangent := Vector3(-cos(ang) * sweep_dir, -0.45, -sin(ang) * sweep_dir).normalized()
		var radial_vec := (p_out - p_in).normalized()
		var normal := radial_vec.cross(tangent)
		if normal.length_squared() < 0.001:
			normal = Vector3.UP
		else:
			normal = normal.normalized()
		if normal.y < 0.0:
			normal = -normal

		var ridge_center := p_in.lerp(p_out, 0.78)
		var half_thick := 0.22 * pow(maxf(env, 0.0), 0.50)
		p_ridge_top_arr.append(ridge_center + normal * half_thick)
		p_ridge_mid_arr.append(ridge_center)
		p_ridge_bot_arr.append(ridge_center - normal * half_thick)

	# 写入主弧面（2 条纵向带：in->mid->out，保证饱满碗状曲面）
	for i in range(segs):
		var u0 := float(i) / float(segs)
		var u1 := float(i + 1) / float(segs)
		# 带 A: in (v=0.05) -> mid (v=0.55)
		st.set_uv(Vector2(u0, 0.05)); st.add_vertex(p_in_arr[i])
		st.set_uv(Vector2(u1, 0.05)); st.add_vertex(p_in_arr[i + 1])
		st.set_uv(Vector2(u1, 0.55)); st.add_vertex(p_mid_arr[i + 1])

		st.set_uv(Vector2(u0, 0.05)); st.add_vertex(p_in_arr[i])
		st.set_uv(Vector2(u1, 0.55)); st.add_vertex(p_mid_arr[i + 1])
		st.set_uv(Vector2(u0, 0.55)); st.add_vertex(p_mid_arr[i])

		# 带 B: mid (v=0.55) -> out (v=1.0)
		st.set_uv(Vector2(u0, 0.55)); st.add_vertex(p_mid_arr[i])
		st.set_uv(Vector2(u1, 0.55)); st.add_vertex(p_mid_arr[i + 1])
		st.set_uv(Vector2(u1, 1.00)); st.add_vertex(p_out_arr[i + 1])

		st.set_uv(Vector2(u0, 0.55)); st.add_vertex(p_mid_arr[i])
		st.set_uv(Vector2(u1, 1.00)); st.add_vertex(p_out_arr[i + 1])
		st.set_uv(Vector2(u0, 1.00)); st.add_vertex(p_out_arr[i])

		# 写入副立体厚度翼面（垂直交错：bot(v=0.22) -> ridge_mid(v=0.96) -> top(v=0.22)）
		st.set_uv(Vector2(u0, 0.22)); st.add_vertex(p_ridge_bot_arr[i])
		st.set_uv(Vector2(u1, 0.22)); st.add_vertex(p_ridge_bot_arr[i + 1])
		st.set_uv(Vector2(u1, 0.96)); st.add_vertex(p_ridge_mid_arr[i + 1])

		st.set_uv(Vector2(u0, 0.22)); st.add_vertex(p_ridge_bot_arr[i])
		st.set_uv(Vector2(u1, 0.96)); st.add_vertex(p_ridge_mid_arr[i + 1])
		st.set_uv(Vector2(u0, 0.96)); st.add_vertex(p_ridge_mid_arr[i])

		st.set_uv(Vector2(u0, 0.96)); st.add_vertex(p_ridge_mid_arr[i])
		st.set_uv(Vector2(u1, 0.96)); st.add_vertex(p_ridge_mid_arr[i + 1])
		st.set_uv(Vector2(u1, 0.22)); st.add_vertex(p_ridge_top_arr[i + 1])

		st.set_uv(Vector2(u0, 0.96)); st.add_vertex(p_ridge_mid_arr[i])
		st.set_uv(Vector2(u1, 0.22)); st.add_vertex(p_ridge_top_arr[i + 1])
		st.set_uv(Vector2(u0, 0.22)); st.add_vertex(p_ridge_top_arr[i])

	return st.commit()


static func _get_cached_volumetric_slash_mesh(attack_radius: float, arc_deg: float, sweep_dir: float = 1.0) -> ArrayMesh:
	var key := "%.2f|%.1f|%.1f" % [attack_radius, arc_deg, sweep_dir]
	if _slash_mesh_cache.has(key):
		return _slash_mesh_cache[key] as ArrayMesh
	var m := _build_volumetric_slash_mesh(attack_radius, arc_deg, sweep_dir)
	_slash_mesh_cache[key] = m
	return m


static func spawn_sword_slash(
	parent: Node,
	world_pos: Vector3,
	facing_dir: Vector3,
	attack_radius: float = 1.50,
	arc_deg: float = 105.0,
	sweep_dir: float = 1.0,
	duration: float = 0.36
) -> Node3D:
	## 挥剑 3D 立体双层交错斜劈刀光：贴手起刀、全 8 方向饱满无纸片缝、极速出刃 + 慢渐隐残影拉丝
	var holder := Node3D.new()
	parent.add_child(holder)
	holder.global_position = world_pos

	var fwd := Vector3(facing_dir.x, 0.0, facing_dir.z)
	if fwd.length_squared() < 0.001:
		fwd = Vector3(0.0, 0.0, 1.0)
	fwd = fwd.normalized()
	holder.look_at(world_pos + fwd, Vector3.UP)

	var mi := MeshInstance3D.new()
	mi.mesh = _get_cached_volumetric_slash_mesh(attack_radius, arc_deg, sweep_dir)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var mat := ShaderMaterial.new()
	mat.shader = SHADER_SLASH
	mat.set_shader_parameter("progress", 0.0)
	mat.set_shader_parameter("pixel_grid_u", 52.0)
	mat.set_shader_parameter("pixel_grid_v", 18.0)
	mi.material_override = mat
	holder.add_child(mi)

	# 沿挥剑轨迹撒出缓缓飘散的金红像素余烬火星，强化残影留存感
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	_spawn_burst_particles(
		parent,
		world_pos + fwd * (attack_radius * 0.62) + right * 0.22 + Vector3(0.0, 0.10, 0.0),
		8,
		0.36,
		0.085,
		Color(1.0, 0.84, 0.38, 0.96),
		(fwd - right * 0.55 + Vector3(0.0, -0.15, 0.0)).normalized(),
		58.0,
		1.2,
		3.2,
		Vector3(0.0, -2.2, 0.0),
		1.35
	)

	var tw := holder.create_tween()
	tw.tween_method(func(v: float) -> void:
		if is_instance_valid(mat):
			mat.set_shader_parameter("progress", v)
	, 0.0, 1.0, duration)
	tw.tween_callback(func() -> void:
		if is_instance_valid(holder):
			holder.queue_free()
	)
	return holder


static func spawn_foot_dust(
	parent: Node,
	world_pos: Vector3,
	move_dir: Vector3,
	scale_mul: float = 1.0,
	is_ring: bool = false
) -> void:
	if OS.has_feature("web"):
		return
	## 移动/起跳/落地脚底像素灰尘
	var back := -Vector3(move_dir.x, 0.0, move_dir.z)
	if back.length_squared() < 0.001:
		back = Vector3(0.0, 1.0, 0.0)
	else:
		back = (back.normalized() + Vector3(0.0, 0.55, 0.0)).normalized()

	var count := int(round((10.0 if is_ring else 4.0) * scale_mul))
	var px_sz := (0.14 if is_ring else 0.11) * clampf(scale_mul, 0.8, 1.45)
	_spawn_burst_particles(
		parent,
		world_pos + Vector3(0.0, 0.06, 0.0),
		count,
		0.34 if is_ring else 0.26,
		px_sz,
		Color(0.84, 0.80, 0.72, 0.82),
		Vector3.UP if is_ring else back,
		88.0 if is_ring else 42.0,
		1.2 * scale_mul,
		2.8 * scale_mul,
		Vector3(0.0, -1.6, 0.0),
		0.0,
		0.32 if is_ring else 0.0
	)


static func spawn_sprint_wind_streak(
	parent: Node,
	world_pos: Vector3,
	facing_dir: Vector3,
	streak_color: Color = Color(0.95, 0.98, 1.0, 0.78)
) -> void:
	## 疾跑/闪避身后拉风破风气浪条（像素锐利长条高速向后抽离）
	var fwd := Vector3(facing_dir.x, 0.0, facing_dir.z)
	if fwd.length_squared() < 0.001:
		fwd = Vector3(0.0, 0.0, 1.0)
	fwd = fwd.normalized()
	var right := Vector3(-fwd.z, 0.0, fwd.x)

	var streak := MeshInstance3D.new()
	var q := BoxMesh.new()
	var len_z := randf_range(0.65, 1.25)
	q.size = Vector3(0.072, 0.072, len_z)
	streak.mesh = q
	streak.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = streak_color
	mat.emission_enabled = true
	mat.emission = Color(streak_color.r, streak_color.g, streak_color.b, 1.0)
	mat.emission_energy_multiplier = 1.15
	streak.material_override = mat

	var lateral := randf_range(-0.42, 0.42)
	var height := randf_range(0.28, 1.08)
	var spawn_p := world_pos - fwd * randf_range(0.25, 0.55) + right * lateral + Vector3(0.0, height, 0.0)
	parent.add_child(streak)
	streak.global_position = spawn_p
	streak.look_at(spawn_p + fwd, Vector3.UP)

	var drift_target := spawn_p - fwd * randf_range(0.95, 1.45)
	var dur := randf_range(0.14, 0.21)
	var tw := streak.create_tween().set_parallel(true)
	tw.tween_property(streak, "global_position", drift_target, dur)
	tw.tween_property(streak, "scale", Vector3(0.2, 0.2, 1.45), dur)
	tw.tween_method(func(a: float) -> void:
		if is_instance_valid(mat):
			mat.albedo_color.a = a
	, streak_color.a, 0.0, dur)
	tw.chain().tween_callback(func() -> void:
		if is_instance_valid(streak):
			streak.queue_free()
	)


static func spawn_dodge_burst(parent: Node, world_pos: Vector3, dash_dir: Vector3) -> void:
	## 闪避瞬步起手特效：青白破风尘环 + 多道高速青白破风线
	var back := -Vector3(dash_dir.x, 0.0, dash_dir.z)
	if back.length_squared() < 0.001:
		back = Vector3(0.0, 1.0, 0.0)
	else:
		back = (back.normalized() + Vector3(0.0, 0.35, 0.0)).normalized()

	_spawn_burst_particles(
		parent,
		world_pos + Vector3(0.0, 0.10, 0.0),
		12,
		0.30,
		0.14,
		Color(0.68, 0.95, 1.0, 0.90),
		back,
		62.0,
		2.0,
		4.8,
		Vector3(0.0, -2.0, 0.0),
		0.85,
		0.36
	)
	for _i in range(3):
		spawn_sprint_wind_streak(parent, world_pos, dash_dir, Color(0.58, 0.95, 1.0, 0.88))


static func spawn_afterimage(
	parent: Node,
	source_sprite: Sprite3D,
	tint: Color = Color(0.95, 0.28, 0.22, 0.48),
	duration: float = 0.18
) -> void:
	## 疾跑/飞踢专属像素残影（严格复刻当前 8 向帧，短暂残影淡出）
	if not is_instance_valid(source_sprite) or source_sprite.texture == null:
		return
	var ghost := Sprite3D.new()
	ghost.texture = source_sprite.texture
	ghost.hframes = source_sprite.hframes
	ghost.vframes = source_sprite.vframes
	ghost.frame_coords = source_sprite.frame_coords
	ghost.centered = source_sprite.centered
	ghost.offset = source_sprite.offset
	ghost.pixel_size = source_sprite.pixel_size
	ghost.billboard = source_sprite.billboard
	ghost.shaded = false
	ghost.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	ghost.modulate = tint
	ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ghost.render_priority = -1

	parent.add_child(ghost)
	ghost.global_transform = source_sprite.global_transform

	var tw := ghost.create_tween()
	tw.tween_property(ghost, "modulate:a", 0.0, duration)
	tw.tween_callback(func() -> void:
		if is_instance_valid(ghost):
			ghost.queue_free()
	)


static func spawn_starburst(
	parent: Node,
	world_pos: Vector3,
	scale_m: float = 1.25,
	core_col: Color = Color(1.0, 1.0, 0.94, 1.0),
	outer_col: Color = Color(1.0, 0.42, 0.16, 1.0),
	duration: float = 0.16
) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(scale_m, scale_m)
	mi.mesh = q
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var mat := ShaderMaterial.new()
	mat.shader = SHADER_STARBURST
	mat.set_shader_parameter("progress", 0.0)
	mat.set_shader_parameter("core_color", core_col)
	mat.set_shader_parameter("outer_color", outer_col)
	mi.material_override = mat

	parent.add_child(mi)
	mi.global_position = world_pos

	var tw := mi.create_tween()
	tw.tween_method(func(v: float) -> void:
		if is_instance_valid(mat):
			mat.set_shader_parameter("progress", v)
	, 0.0, 1.0, duration)
	tw.tween_callback(func() -> void:
		if is_instance_valid(mi):
			mi.queue_free()
	)
	return mi


static func spawn_shockwave_ring(
	parent: Node,
	world_pos: Vector3,
	radius_m: float = 3.6,
	duration: float = 0.30
) -> MeshInstance3D:
	## 完美飞踢+斩杀触发的地面范围震退冲击波环（半径 1:1 绑定实际震退判定范围）
	var mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(radius_m * 2.0, radius_m * 2.0)
	mi.mesh = plane
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var mat := ShaderMaterial.new()
	mat.shader = SHADER_SHOCKWAVE
	mat.set_shader_parameter("progress", 0.0)
	mi.material_override = mat

	parent.add_child(mi)
	mi.global_position = world_pos + Vector3(0.0, 0.08, 0.0)

	# 同步扬起一圈贴地外冲像素白烟
	_spawn_burst_particles(
		parent,
		world_pos + Vector3(0.0, 0.12, 0.0),
		18,
		0.42,
		0.18,
		Color(0.95, 0.93, 0.88, 0.9),
		Vector3.UP,
		90.0,
		3.8,
		6.8,
		Vector3(0.0, -2.5, 0.0),
		0.4,
		radius_m * 0.25
	)

	var tw := mi.create_tween()
	tw.tween_method(func(v: float) -> void:
		if is_instance_valid(mat):
			mat.set_shader_parameter("progress", v)
	, 0.0, 1.0, duration)
	tw.tween_callback(func() -> void:
		if is_instance_valid(mi):
			mi.queue_free()
	)
	return mi


static func spawn_hit_burst(
	parent: Node,
	world_pos: Vector3,
	hit_dir: Vector3,
	style: String = "blood"
) -> void:
	## 分级命中反馈：
	## - "blood"        : 常规剑击/普通飞踢（明快像素暗红血花 + 亮白星芒）
	## - "armor_spark"  : 精英重甲未破防（金白金属火花四溅）
	## - "perfect_kick" : 完美飞踢破防暴击（大号金红星芒 + 强血花 + 爆气粒子）
	## - "kill_combo"   : 完美飞踢+斩杀（巨型冲击星芒 + 浓烈血花 + 气浪粒子）
	var d := Vector3(hit_dir.x, 0.32, hit_dir.z).normalized()
	match style:
		"armor_spark":
			spawn_starburst(parent, world_pos, 0.95, Color(1.0, 0.98, 0.85, 1.0), Color(0.95, 0.78, 0.25, 1.0), 0.13)
			_spawn_burst_particles(
				parent, world_pos, 10, 0.28, 0.09,
				Color(1.0, 0.88, 0.42, 1.0),
				-d + Vector3(0.0, 0.6, 0.0), 68.0, 2.8, 5.8, Vector3(0.0, -9.5, 0.0), 1.8
			)
		"perfect_kick":
			spawn_starburst(parent, world_pos, 1.65, Color(1.0, 1.0, 0.95, 1.0), Color(1.0, 0.36, 0.14, 1.0), 0.18)
			_spawn_burst_particles(
				parent, world_pos, 14, 0.38, 0.13,
				Color(0.78, 0.10, 0.10, 1.0),
				d, 48.0, 3.2, 6.8, Vector3(0.0, -11.0, 0.0), 0.25
			)
			_spawn_burst_particles(
				parent, world_pos, 8, 0.26, 0.12,
				Color(1.0, 0.96, 0.84, 0.95),
				d, 75.0, 2.5, 5.5, Vector3(0.0, -2.0, 0.0), 1.2
			)
		"kill_combo":
			spawn_starburst(parent, world_pos, 2.25, Color(1.0, 1.0, 0.98, 1.0), Color(0.96, 0.18, 0.12, 1.0), 0.22)
			_spawn_burst_particles(
				parent, world_pos, 22, 0.48, 0.15,
				Color(0.76, 0.08, 0.08, 1.0),
				d, 58.0, 4.0, 8.6, Vector3(0.0, -12.0, 0.0), 0.35
			)
			_spawn_burst_particles(
				parent, world_pos, 14, 0.34, 0.15,
				Color(1.0, 0.92, 0.58, 1.0),
				Vector3.UP, 85.0, 3.5, 7.2, Vector3(0.0, -4.0, 0.0), 1.6
			)
		_:
			spawn_starburst(parent, world_pos, 1.05, Color(1.0, 0.98, 0.90, 1.0), Color(0.95, 0.32, 0.18, 1.0), 0.13)
			_spawn_burst_particles(
				parent, world_pos, 9, 0.32, 0.11,
				Color(0.75, 0.10, 0.10, 1.0),
				d, 52.0, 2.2, 4.8, Vector3(0.0, -10.5, 0.0), 0.15
			)


static func spawn_wall_bounce_puff(parent: Node, world_pos: Vector3, normal: Vector3) -> void:
	## 斩杀弹飞敌人撞到城墙/船舷/石堆反弹时的烟团与火星
	spawn_starburst(parent, world_pos, 1.15, Color(1.0, 0.96, 0.88, 1.0), Color(0.95, 0.65, 0.30, 1.0), 0.14)
	_spawn_burst_particles(
		parent, world_pos, 12, 0.42, 0.17,
		Color(0.86, 0.84, 0.78, 0.92),
		normal + Vector3(0.0, 0.4, 0.0), 62.0, 2.2, 5.0, Vector3(0.0, -3.5, 0.0), 0.2
	)


static func spawn_water_splash(parent: Node, world_pos: Vector3, scale_mul: float = 1.0) -> void:
	## 敌人被踢下船落水时的像素白浪水花大喷发（地形杀终结反馈！）
	var p := Vector3(world_pos.x, 0.06, world_pos.z)
	_spawn_burst_particles(
		parent, p, int(22 * scale_mul), 0.62, 0.17 * scale_mul,
		Color(0.90, 0.97, 1.0, 0.96),
		Vector3.UP, 34.0, 3.8 * scale_mul, 7.6 * scale_mul, Vector3(0.0, -13.5, 0.0), 0.45, 0.28
	)
	_spawn_burst_particles(
		parent, p, int(14 * scale_mul), 0.48, 0.22 * scale_mul,
		Color(0.68, 0.88, 0.94, 0.85),
		Vector3.UP, 78.0, 1.8 * scale_mul, 4.2 * scale_mul, Vector3(0.0, -5.0, 0.0), 0.15, 0.45
	)
	spawn_shockwave_ring(parent, p, 2.1 * scale_mul, 0.34)


static func spawn_rocket_smoke_puff(parent: Node, world_pos: Vector3, fly_vel: Vector3) -> void:
	## 斩杀飞踢窜天猴高空弹飞沿途定期喷出的浓密火药烟团 + 橙红火星，强化火箭拉烟视觉！
	var back := -fly_vel
	if back.length_squared() < 0.01:
		back = Vector3(0.0, -1.0, 0.0)
	else:
		back = back.normalized()
	_spawn_burst_particles(
		parent, world_pos, 6, 0.68, 0.34,
		Color(0.92, 0.90, 0.87, 0.92),
		back, 42.0, 0.6, 1.8, Vector3(0.0, 1.4, 0.0), 0.15, 0.22
	)
	_spawn_burst_particles(
		parent, world_pos, 4, 0.26, 0.12,
		Color(1.0, 0.68, 0.24, 1.0),
		back, 55.0, 1.5, 4.2, Vector3(0.0, -4.5, 0.0), 1.8, 0.12
	)


static func create_smoke_trail_emitter() -> CPUParticles3D:
	## 斩杀大吹飞时挂载在敌人身上的“窜天猴火箭式浓烟尾迹”（高密度大烟团 + 橙红尾焰起烟，全端零 TF 卡顿）
	var cp := CPUParticles3D.new()
	cp.amount = 72
	cp.lifetime = 0.95
	cp.one_shot = false
	cp.emitting = false
	cp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cp.mesh = _make_pixel_quad_mesh(0.42, Color(0.95, 0.93, 0.90, 0.96), 0.28)

	cp.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	cp.emission_sphere_radius = 0.24
	cp.direction = Vector3(0.0, 1.0, 0.0)
	cp.spread = 48.0
	cp.initial_velocity_min = 0.5
	cp.initial_velocity_max = 1.9
	cp.gravity = Vector3(0.0, 2.2, 0.0)
	cp.scale_amount_min = 0.95
	cp.scale_amount_max = 2.35

	if _smoke_scale_curve_cache == null:
		var sc := Curve.new()
		sc.add_point(Vector2(0.0, 0.65))
		sc.add_point(Vector2(0.28, 1.45))
		sc.add_point(Vector2(1.0, 2.15))
		_smoke_scale_curve_cache = sc
	cp.scale_amount_curve = _smoke_scale_curve_cache

	if _smoke_color_ramp_cache == null:
		var grad := Gradient.new()
		grad.set_color(0, Color(1.0, 0.66, 0.24, 1.0))
		grad.add_point(0.16, Color(0.96, 0.94, 0.90, 0.96))
		grad.add_point(0.60, Color(0.72, 0.72, 0.75, 0.80))
		grad.set_color(grad.get_point_count() - 1, Color(0.48, 0.49, 0.54, 0.0))
		_smoke_color_ramp_cache = grad
	cp.color_ramp = _smoke_color_ramp_cache
	return cp


static func _spawn_ripple_ring_at(
	parent: Node,
	exact_pos: Vector3,
	radius_m: float,
	duration: float,
	col: Color,
	double_ring: bool
) -> MeshInstance3D:
	if OS.has_feature("web"):
		return null
	if parent == null or not is_instance_valid(parent) or not parent.is_inside_tree():
		return null
	var mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	var d := maxf(radius_m, 0.25) * 2.0
	plane.size = Vector2(d, d)
	mi.mesh = plane
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var mat := ShaderMaterial.new()
	mat.shader = SHADER_WATER_RIPPLE
	mat.set_shader_parameter("progress", 0.0)
	mat.set_shader_parameter("ring_color", col)
	mat.set_shader_parameter("pixel_grid", clampf(round(radius_m * 24.0), 24.0, 64.0))
	mat.set_shader_parameter("double_ring", 1.0 if double_ring else 0.0)
	mi.material_override = mat

	parent.add_child(mi)
	mi.global_position = exact_pos

	var dur := maxf(duration, 0.08)
	var tw := mi.create_tween()
	tw.tween_method(func(v: float) -> void:
		if is_instance_valid(mat):
			mat.set_shader_parameter("progress", v)
	, 0.0, 1.0, dur)
	tw.tween_callback(func() -> void:
		if is_instance_valid(mi):
			mi.queue_free()
	)
	return mi


static func spawn_water_ripple(
	parent: Node,
	world_pos: Vector3,
	radius_m: float = 1.6,
	duration: float = 0.55,
	col: Color = Color(0.84, 0.95, 1.0, 0.82),
	double_ring: bool = true
) -> MeshInstance3D:
	## 水面同心像素波纹扩散环（Y 严格贴水面 +0.04 m）
	return _spawn_ripple_ring_at(
		parent,
		Vector3(world_pos.x, 0.04, world_pos.z),
		radius_m,
		duration,
		col,
		double_ring
	)


static func spawn_floating_text(
	parent: Node,
	world_pos: Vector3,
	text: String,
	col: Color = Color(1.0, 0.94, 0.62, 1.0),
	scale_mul: float = 1.0
) -> Label3D:
	## 极简清晰古风像素浮字：微弹放大回稳 + 匀速上浮 0.75 m 淡出（总计约 0.85 s）
	if parent == null or not is_instance_valid(parent) or not parent.is_inside_tree():
		return null
	var lbl := Label3D.new()
	lbl.text = text
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.shaded = false
	lbl.render_priority = 12
	lbl.font_size = 38
	lbl.pixel_size = 0.0085 * clampf(scale_mul, 0.5, 2.5)
	lbl.modulate = col
	lbl.outline_modulate = Color(0.07, 0.05, 0.04, clampf(col.a, 0.0, 1.0))
	lbl.outline_size = 12
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	parent.add_child(lbl)
	lbl.global_position = world_pos
	lbl.scale = Vector3(0.68, 0.68, 0.68)

	# 弹性微放大回正
	var tw_scale := lbl.create_tween()
	tw_scale.tween_property(lbl, "scale", Vector3(1.22, 1.22, 1.22), 0.11).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw_scale.tween_property(lbl, "scale", Vector3.ONE, 0.12).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	# 匀速上浮 + 末段柔和淡出
	var tw_move := lbl.create_tween().set_parallel(true)
	tw_move.tween_property(lbl, "global_position:y", world_pos.y + 0.75, 0.85).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw_move.tween_property(lbl, "modulate:a", 0.0, 0.40).set_delay(0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw_move.tween_property(lbl, "outline_modulate:a", 0.0, 0.40).set_delay(0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw_move.chain().tween_callback(func() -> void:
		if is_instance_valid(lbl):
			lbl.queue_free()
	)
	return lbl


static func spawn_telegraph_gleam(
	parent: Node,
	world_pos: Vector3,
	col: Color = Color(1.0, 0.28, 0.22, 1.0),
	duration: float = 0.24
) -> Node3D:
	## 敌兵出刀前高对比度预警星芒闪光（亮白核心 + 猩红/暗金十字星芒，清晰提示闪避时机）
	if parent == null or not is_instance_valid(parent) or not parent.is_inside_tree():
		return null
	var holder := Node3D.new()
	holder.name = "TelegraphGleam"
	parent.add_child(holder)
	holder.global_position = world_pos

	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(1.18, 1.18)
	mi.mesh = q
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var mat := ShaderMaterial.new()
	mat.shader = SHADER_STARBURST
	mat.render_priority = 8
	mat.set_shader_parameter("progress", 0.0)
	mat.set_shader_parameter("pixel_grid", 28.0)
	mat.set_shader_parameter("core_color", Color(1.0, 1.0, 0.96, 1.0))
	mat.set_shader_parameter("outer_color", col)
	mat.set_shader_parameter("outline_color", Color(0.12, 0.03, 0.03, 1.0))
	mi.material_override = mat
	holder.add_child(mi)

	# 核心聚光亮点（短促收缩聚焦，增强预警读秒感）
	var core := MeshInstance3D.new()
	var cq := QuadMesh.new()
	cq.size = Vector2(0.32, 0.32)
	var cmat := _make_quad_mat(Color(1.0, 0.98, 0.90, 0.96), 2.2, true)
	cmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	cmat.no_depth_test = true
	cq.material = cmat
	core.mesh = cq
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(core)

	var dur := maxf(duration, 0.10)
	holder.scale = Vector3(0.45, 0.45, 0.45)
	var tw := holder.create_tween().set_parallel(true)
	tw.tween_method(func(v: float) -> void:
		if is_instance_valid(mat):
			mat.set_shader_parameter("progress", v)
	, 0.0, 1.0, dur)
	tw.tween_property(holder, "scale", Vector3(1.18, 1.18, 1.18), dur * 0.42).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(holder, "scale", Vector3(0.28, 0.28, 0.28), dur * 0.58).set_delay(dur * 0.42).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(cmat, "albedo_color:a", 0.0, dur * 0.45).set_delay(dur * 0.55)
	tw.chain().tween_callback(func() -> void:
		if is_instance_valid(holder):
			holder.queue_free()
	)
	return holder


static func spawn_heal_vfx(parent: Node, world_pos: Vector3) -> void:
	## 拾取金疮药葫芦回春特效：暖金 + 翠绿上升像素光点粒子 + 贴地柔和翠金扩散环
	if parent == null or not is_instance_valid(parent) or not parent.is_inside_tree():
		return
	_spawn_burst_particles(
		parent,
		world_pos + Vector3(0.0, 0.22, 0.0),
		12,
		0.72,
		0.11,
		Color(0.42, 0.98, 0.66, 0.96),
		Vector3.UP,
		32.0,
		0.9,
		2.2,
		Vector3(0.0, 1.6, 0.0),
		1.5,
		0.38
	)
	_spawn_burst_particles(
		parent,
		world_pos + Vector3(0.0, 0.30, 0.0),
		10,
		0.68,
		0.095,
		Color(1.0, 0.90, 0.44, 0.98),
		Vector3.UP,
		42.0,
		1.1,
		2.5,
		Vector3(0.0, 1.9, 0.0),
		1.8,
		0.28
	)
	_spawn_ripple_ring_at(
		parent,
		world_pos + Vector3(0.0, 0.06, 0.0),
		1.35,
		0.52,
		Color(0.54, 1.0, 0.72, 0.88),
		true
	)


static func spawn_p2_command_marker(parent: Node, world_pos: Vector3, style: String = "sail") -> void:
	## P2 确认指令落点反馈：
	## - "sail": 青绿水波环 + 上升水花微点
	## - "crew": 金青落点环 + 短促微标
	## - "ram" : 猩红冲击双环 + 警示火花
	if parent == null or not is_instance_valid(parent) or not parent.is_inside_tree():
		return
	match style:
		"crew":
			_spawn_ripple_ring_at(
				parent,
				world_pos + Vector3(0.0, 0.07, 0.0),
				1.10,
				0.46,
				Color(0.95, 0.88, 0.42, 0.92),
				true
			)
			_spawn_burst_particles(
				parent,
				world_pos + Vector3(0.0, 0.14, 0.0),
				8,
				0.38,
				0.09,
				Color(0.58, 0.96, 0.86, 0.94),
				Vector3.UP,
				48.0,
				1.0,
				2.3,
				Vector3(0.0, -2.0, 0.0),
				1.2,
				0.26
			)
			# 短促古风金青菱标下坠弹点
			var beacon := MeshInstance3D.new()
			var prism := PrismMesh.new()
			prism.size = Vector3(0.32, 0.36, 0.12)
			beacon.mesh = prism
			beacon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var bmat := StandardMaterial3D.new()
			bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			bmat.albedo_color = Color(1.0, 0.92, 0.45, 0.95)
			bmat.emission_enabled = true
			bmat.emission = Color(0.60, 0.96, 0.82)
			bmat.emission_energy_multiplier = 1.2
			beacon.material_override = bmat
			parent.add_child(beacon)
			beacon.global_position = world_pos + Vector3(0.0, 0.85, 0.0)
			beacon.rotation = Vector3(PI, 0.0, 0.0)
			var tw := beacon.create_tween().set_parallel(true)
			tw.tween_property(beacon, "global_position:y", world_pos.y + 0.32, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			tw.tween_property(beacon, "rotation:y", PI * 1.2, 0.40)
			tw.tween_property(bmat, "albedo_color:a", 0.0, 0.22).set_delay(0.20)
			tw.chain().tween_callback(func() -> void:
				if is_instance_valid(beacon):
					beacon.queue_free()
			)
		"ram":
			spawn_water_ripple(parent, world_pos, 2.05, 0.48, Color(1.0, 0.28, 0.20, 0.94), true)
			spawn_starburst(
				parent,
				world_pos + Vector3(0.0, 0.38, 0.0),
				1.15,
				Color(1.0, 0.96, 0.86, 1.0),
				Color(1.0, 0.22, 0.16, 1.0),
				0.20
			)
			_spawn_burst_particles(
				parent,
				world_pos + Vector3(0.0, 0.16, 0.0),
				12,
				0.38,
				0.10,
				Color(1.0, 0.42, 0.22, 0.98),
				Vector3.UP,
				68.0,
				1.8,
				4.2,
				Vector3(0.0, -7.5, 0.0),
				1.6,
				0.35
			)
		_:
			# "sail" 默认：青绿水波环 + 上升水花微点
			spawn_water_ripple(parent, world_pos, 1.65, 0.52, Color(0.46, 0.96, 0.86, 0.88), true)
			_spawn_burst_particles(
				parent,
				Vector3(world_pos.x, 0.06, world_pos.z),
				9,
				0.42,
				0.10,
				Color(0.84, 0.97, 1.0, 0.90),
				Vector3.UP,
				46.0,
				1.1,
				2.6,
				Vector3(0.0, -4.8, 0.0),
				0.45,
				0.34
			)


static func spawn_wood_debris_water(parent: Node, world_pos: Vector3, scale_mul: float = 1.0) -> void:
	## 沉船过程涌出的像素泡沫粒子 + 2-4 块极轻浮木碎屑漂浮微沉淡出
	if parent == null or not is_instance_valid(parent) or not parent.is_inside_tree():
		return
	var s := clampf(scale_mul, 0.5, 2.2)
	var p := Vector3(world_pos.x, 0.04, world_pos.z)

	# 涌出像素水沫气泡
	_spawn_burst_particles(
		parent,
		p + Vector3(0.0, 0.03, 0.0),
		int(round(11.0 * s)),
		0.62,
		0.13 * clampf(s, 0.8, 1.4),
		Color(0.86, 0.96, 1.0, 0.90),
		Vector3.UP,
		72.0,
		0.75 * s,
		2.1 * s,
		Vector3(0.0, -3.4, 0.0),
		0.25,
		0.45 * s
	)

	# 2-4 块轻质浮木碎屑漂浮并缓慢下沉淡出
	var plank_count := randi_range(2, 4)
	for _i in range(plank_count):
		var plank := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(
			randf_range(0.24, 0.48) * s,
			0.042 * clampf(s, 0.8, 1.3),
			randf_range(0.08, 0.14) * s
		)
		plank.mesh = bm
		plank.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		var mat := StandardMaterial3D.new()
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.roughness = 0.92
		mat.albedo_color = Color(
			randf_range(0.32, 0.46),
			randf_range(0.20, 0.30),
			randf_range(0.11, 0.18),
			0.95
		)
		plank.material_override = mat

		var ang := randf() * TAU
		var rad := randf_range(0.18, 0.72) * s
		var start_pos := p + Vector3(cos(ang) * rad, randf_range(0.01, 0.06), sin(ang) * rad)
		var drift_pos := start_pos + Vector3(cos(ang) * randf_range(0.35, 0.95) * s, -0.14, sin(ang) * randf_range(0.35, 0.95) * s)
		parent.add_child(plank)
		plank.global_position = start_pos
		plank.rotation = Vector3(randf_range(-0.14, 0.14), randf() * TAU, randf_range(-0.18, 0.18))

		var dur := randf_range(1.10, 1.55)
		var tw := plank.create_tween().set_parallel(true)
		tw.tween_property(plank, "global_position:x", drift_pos.x, dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(plank, "global_position:z", drift_pos.z, dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(plank, "global_position:y", start_pos.y + 0.05, dur * 0.28).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		tw.tween_property(plank, "global_position:y", drift_pos.y, dur * 0.72).set_delay(dur * 0.28).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		tw.tween_property(plank, "rotation:y", plank.rotation.y + randf_range(-0.9, 0.9), dur)
		tw.tween_property(plank, "rotation:x", plank.rotation.x + randf_range(-0.35, 0.35), dur)
		tw.tween_property(mat, "albedo_color:a", 0.0, dur * 0.45).set_delay(dur * 0.55)
		tw.chain().tween_callback(func() -> void:
			if is_instance_valid(plank):
				plank.queue_free()
		)
