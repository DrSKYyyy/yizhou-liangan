@tool
extends CanvasLayer
## 《一舟两岸》黑白闪漫画冲击帧 + 顿帧(Hitstop) + 镜头震动总控器
## 所有核心视觉与节奏参数均在检查器暴露，支持编辑期一键预览微调，运行期使用真实时钟驱动防卡死。

@export_group("总开关与顿帧节奏")
@export var enable_impact_frame: bool = true
@export_range(0.02, 0.25, 0.005) var perfect_kick_duration: float = 0.070
@export_range(0.04, 0.45, 0.005) var kill_combo_duration: float = 0.220
@export_range(0.002, 0.2, 0.002) var hitstop_time_scale: float = 0.008
@export_range(1, 5, 1) var perfect_flash_flips: int = 2
@export_range(2, 6, 1) var kill_flash_flips: int = 4

@export_group("黑白版画与墨线质感")
@export_range(0.05, 0.95, 0.01) var luma_threshold: float = 0.38:
	set(v):
		luma_threshold = v
		_sync_static_params()
@export_range(0.001, 0.25, 0.005) var edge_softness: float = 0.04:
	set(v):
		edge_softness = v
		_sync_static_params()
@export_range(0.0, 2.0, 0.05) var outline_strength: float = 0.95:
	set(v):
		outline_strength = v
		_sync_static_params()
@export_range(0.5, 4.0, 0.1) var outline_thickness: float = 1.6:
	set(v):
		outline_thickness = v
		_sync_static_params()
@export var ink_dark_color: Color = Color(0.03, 0.03, 0.05, 1.0):
	set(v):
		ink_dark_color = v
		_sync_static_params()
@export var ink_light_color: Color = Color(0.97, 0.96, 0.93, 1.0):
	set(v):
		ink_light_color = v
		_sync_static_params()

@export_group("点睛猩红保留（0=纯黑白闪）")
@export_range(0.0, 1.0, 0.05) var accent_red_strength: float = 0.45:
	set(v):
		accent_red_strength = v
		_sync_static_params()
@export var accent_red_color: Color = Color(0.92, 0.14, 0.12, 1.0):
	set(v):
		accent_red_color = v
		_sync_static_params()

@export_group("漫画放射集中线与动态畸变")
@export_range(12.0, 220.0, 2.0) var ray_density: float = 132.0:
	set(v):
		ray_density = v
		_sync_static_params()
@export_range(0.0, 1.0, 0.05) var ray_strength_perfect: float = 0.62
@export_range(0.0, 1.0, 0.05) var ray_strength_kill: float = 0.95
@export_range(0.04, 0.55, 0.01) var center_clear_radius: float = 0.19:
	set(v):
		center_clear_radius = v
		_sync_static_params()
@export_range(0.0, 0.05, 0.001) var chromatic_strength: float = 0.016:
	set(v):
		chromatic_strength = v
		_sync_static_params()
@export_range(0.0, 0.15, 0.005) var radial_zoom_strength: float = 0.048:
	set(v):
		radial_zoom_strength = v
		_sync_static_params()

@export_group("镜头震动幅度")
@export_range(0.0, 1.0, 0.02) var shake_perfect: float = 0.18
@export_range(0.0, 1.5, 0.02) var shake_kill: float = 0.42
@export_range(0.05, 0.6, 0.02) var shake_duration: float = 0.28

@export_group("编辑期实时预览（勾选即可调参）")
@export var editor_preview_active: bool = false:
	set(v):
		editor_preview_active = v
		_apply_editor_preview()
@export_range(0.0, 1.0, 0.02) var editor_preview_progress: float = 0.32:
	set(v):
		editor_preview_progress = v
		_apply_editor_preview()
@export var editor_preview_invert: bool = true:
	set(v):
		editor_preview_invert = v
		_apply_editor_preview()

@onready var _rect: ColorRect = get_node_or_null("ImpactRect")

var _mat: ShaderMaterial = null
var _active: bool = false
var _start_usec: int = 0
var _duration_sec: float = 0.1
var _flash_flips: int = 2
var _active_ray_strength: float = 0.8
var _saved_time_scale: float = 1.0
var _time_scale_frozen: bool = false

var _shake_active: bool = false
var _shake_start_usec: int = 0
var _shake_dur_sec: float = 0.2
var _shake_amp: float = 0.0
var _shake_offset: Vector3 = Vector3.ZERO


func _ready() -> void:
	add_to_group("impact_frame_controller")
	if _rect and _rect.material is ShaderMaterial:
		_mat = _rect.material as ShaderMaterial
	_sync_static_params()
	if Engine.is_editor_hint():
		_apply_editor_preview()
	else:
		_hide_overlay()


func _exit_tree() -> void:
	if not Engine.is_editor_hint() and _time_scale_frozen:
		Engine.time_scale = 1.0
		_time_scale_frozen = false


func _sync_static_params() -> void:
	if _mat == null and _rect and _rect.material is ShaderMaterial:
		_mat = _rect.material as ShaderMaterial
	if _mat == null:
		return
	_mat.set_shader_parameter("luma_threshold", luma_threshold)
	_mat.set_shader_parameter("edge_softness", edge_softness)
	_mat.set_shader_parameter("outline_strength", outline_strength)
	_mat.set_shader_parameter("outline_thickness", outline_thickness)
	_mat.set_shader_parameter("ink_dark_color", ink_dark_color)
	_mat.set_shader_parameter("ink_light_color", ink_light_color)
	_mat.set_shader_parameter("accent_red_strength", accent_red_strength)
	_mat.set_shader_parameter("accent_red_color", accent_red_color)
	_mat.set_shader_parameter("ray_density", ray_density)
	_mat.set_shader_parameter("center_clear_radius", center_clear_radius)
	_mat.set_shader_parameter("chromatic_strength", chromatic_strength)
	_mat.set_shader_parameter("radial_zoom_strength", radial_zoom_strength)


func _apply_editor_preview() -> void:
	if not Engine.is_editor_hint() or not _rect:
		return
	_sync_static_params()
	if editor_preview_active and _mat:
		_rect.visible = true
		_mat.set_shader_parameter("effect_intensity", 1.0)
		_mat.set_shader_parameter("progress", editor_preview_progress)
		_mat.set_shader_parameter("invert_mode", 1.0 if editor_preview_invert else 0.0)
		_mat.set_shader_parameter("ray_strength", ray_strength_kill)
		_mat.set_shader_parameter("impact_center", Vector2(0.5, 0.5))
	else:
		_hide_overlay()


func _hide_overlay() -> void:
	if _rect:
		_rect.visible = false
	if _mat:
		_mat.set_shader_parameter("effect_intensity", 0.0)
		_mat.set_shader_parameter("progress", 0.0)


func trigger_hit_impact(world_pos: Vector3, is_kill_combo: bool = false, freeze_time: bool = true) -> void:
	if Engine.is_editor_hint() or not enable_impact_frame:
		return
	if _mat == null and _rect and _rect.material is ShaderMaterial:
		_mat = _rect.material as ShaderMaterial
	if _mat == null or _rect == null:
		return

	_sync_static_params()

	# 将 3D 命中点精准投影为屏幕 UV，确保集中线与冲击波锁定在飞踢那一脚上
	var center_uv := Vector2(0.5, 0.5)
	var vp := get_viewport()
	if vp:
		var cam := vp.get_camera_3d()
		var vp_size := vp.get_visible_rect().size
		if cam and vp_size.x > 1.0 and vp_size.y > 1.0 and not cam.is_position_behind(world_pos):
			var sp := cam.unproject_position(world_pos)
			center_uv = Vector2(
				clampf(sp.x / vp_size.x, 0.08, 0.92),
				clampf(sp.y / vp_size.y, 0.08, 0.92)
			)

	_active = true
	_start_usec = Time.get_ticks_usec()
	_duration_sec = kill_combo_duration if is_kill_combo else perfect_kick_duration
	_flash_flips = kill_flash_flips if is_kill_combo else perfect_flash_flips
	_active_ray_strength = ray_strength_kill if is_kill_combo else ray_strength_perfect

	_mat.set_shader_parameter("impact_center", center_uv)
	_mat.set_shader_parameter("ray_strength", _active_ray_strength)
	_mat.set_shader_parameter("effect_intensity", 1.0)
	_mat.set_shader_parameter("progress", 0.0)
	_mat.set_shader_parameter("invert_mode", 1.0)
	_rect.visible = true

	if freeze_time:
		if not _time_scale_frozen:
			_saved_time_scale = Engine.time_scale
			_time_scale_frozen = true
		Engine.time_scale = hitstop_time_scale

	var am := get_node_or_null("/root/AudioManager")
	if am and am.has_method("trigger_impact_audio_focus"):
		am.call(
			"trigger_impact_audio_focus",
			_duration_sec,
			-18.5 if is_kill_combo else -9.0,
			1.05 if is_kill_combo else 0.30,
			520.0 if is_kill_combo else 2200.0
		)

	trigger_camera_shake(shake_kill if is_kill_combo else shake_perfect, shake_duration)


func trigger_camera_shake(amplitude: float, duration: float = 0.16) -> void:
	if Engine.is_editor_hint() or amplitude <= 0.001:
		return
	_shake_active = true
	_shake_start_usec = Time.get_ticks_usec()
	_shake_dur_sec = maxf(duration, 0.04)
	_shake_amp = maxf(_shake_amp, amplitude)


func get_camera_shake_offset() -> Vector3:
	return _shake_offset


func is_impact_active() -> bool:
	return _active


func force_preview_frame(world_pos: Vector3, progress_val: float, invert_flag: bool, ray_str: float = 0.95) -> void:
	## 供自动化截图验证使用的定格接口（不冻结引擎时钟，直接定格在指定冲击帧状态）
	if _mat == null and _rect and _rect.material is ShaderMaterial:
		_mat = _rect.material as ShaderMaterial
	if _mat == null or _rect == null:
		return
	_sync_static_params()
	var center_uv := Vector2(0.5, 0.5)
	var vp := get_viewport()
	if vp:
		var cam := vp.get_camera_3d()
		var vp_size := vp.get_visible_rect().size
		if cam and vp_size.x > 1.0 and vp_size.y > 1.0 and not cam.is_position_behind(world_pos):
			var sp := cam.unproject_position(world_pos)
			center_uv = Vector2(clampf(sp.x / vp_size.x, 0.08, 0.92), clampf(sp.y / vp_size.y, 0.08, 0.92))
	_active = false
	_rect.visible = true
	_mat.set_shader_parameter("impact_center", center_uv)
	_mat.set_shader_parameter("effect_intensity", 1.0)
	_mat.set_shader_parameter("progress", clampf(progress_val, 0.0, 1.0))
	_mat.set_shader_parameter("invert_mode", 1.0 if invert_flag else 0.0)
	_mat.set_shader_parameter("ray_strength", ray_str)


func clear_preview_frame() -> void:
	_active = false
	_hide_overlay()


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		return

	var now_usec := Time.get_ticks_usec()

	if _active:
		var elapsed := float(now_usec - _start_usec) / 1000000.0
		var t := clampf(elapsed / maxf(_duration_sec, 0.01), 0.0, 1.0)
		if t >= 1.0:
			_active = false
			_hide_overlay()
			if _time_scale_frozen:
				Engine.time_scale = _saved_time_scale if _saved_time_scale > 0.05 else 1.0
				_time_scale_frozen = false
		else:
			# 交替黑白反转：例如 flips=3 => [0..0.33] 黑底白墨, [0.33..0.66] 白底黑墨, [0.66..1.0] 黑底白墨回弹
			var seg := int(floor(t * float(max(_flash_flips, 1))))
			var inv := 1.0 if (seg % 2 == 0) else 0.0
			_mat.set_shader_parameter("progress", t)
			_mat.set_shader_parameter("invert_mode", inv)
			_mat.set_shader_parameter("effect_intensity", 1.0)

	if _shake_active:
		var s_elapsed := float(now_usec - _shake_start_usec) / 1000000.0
		var st := clampf(s_elapsed / maxf(_shake_dur_sec, 0.01), 0.0, 1.0)
		if st >= 1.0:
			_shake_active = false
			_shake_amp = 0.0
			_shake_offset = Vector3.ZERO
		else:
			var decay := (1.0 - st) * (1.0 - st)
			var freq := s_elapsed * 62.0
			_shake_offset = Vector3(
				sin(freq * 1.13) * _shake_amp * decay,
				cos(freq * 1.47) * _shake_amp * 0.65 * decay,
				sin(freq * 0.89 + 1.2) * _shake_amp * 0.5 * decay
			)
