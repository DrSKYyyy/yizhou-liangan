@tool
extends Node3D
## 《一舟两岸》通用 HD-2D 渲染底座与氛围控制器（编辑期 + 运行期同步生效）
## 底层完全依赖真实 3D 光源、微像素法线贴图、HDR+ACES+Bloom+SSAO、深度受光水面与轻量暗角后期，
## 任意调整太阳角度、移动灯笼、切换昼/暮/夜或新增建筑资产均自动遵循统一 HD-2D 光影逻辑。

@export_enum("江南午后", "暮色残阳", "永昌寒夜") var mood_index: int = 0:
	set(value):
		mood_index = clampi(value, 0, MOOD_KEYS.size() - 1)
		if is_inside_tree():
			_apply_mood(MOOD_KEYS[mood_index])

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
		"sun_color": Color(1.0, 0.90, 0.72),
		"sun_energy": 2.45,
		"sun_rot": Vector3(-34.0, -44.0, 0.0),
		"ambient_color": Color(0.28, 0.37, 0.50),
		"ambient_energy": 0.28,
		"sky_top": Color(0.28, 0.44, 0.68),
		"sky_horizon": Color(0.84, 0.80, 0.72),
		"fog_color": Color(0.68, 0.74, 0.75),
		"fog_density": 0.0052,
		"exposure": 1.06,
		"glow_threshold": 0.88,
		"glow_intensity": 0.95,
		"glow_bloom": 0.14,
		"water_shallow": Color(0.16, 0.34, 0.31),
		"water_deep": Color(0.028, 0.088, 0.115),
		"water_sky": Color(0.62, 0.74, 0.80),
		"water_sparkle": Color(1.0, 0.94, 0.78),
		"water_sparkle_str": 0.62,
		"water_caustics": 0.28,
		"ray_color": Color(1.0, 0.92, 0.72),
		"ray_intensity": 0.22,
		"lantern_light": 0.75,
		"lantern_glow": 2.0,
		"mote_color": Color(1.0, 0.92, 0.68),
		"vig_intensity": 0.50,
		"vig_color": Color(0.04, 0.04, 0.05),
		"shadow_tint": Color(0.15, 0.24, 0.38),
		"highlight_tint": Color(1.0, 0.94, 0.82),
		"split_str": 0.16,
	},
	"dusk": {
		"label": "暮色残阳",
		"sun_color": Color(1.0, 0.62, 0.34),
		"sun_energy": 2.75,
		"sun_rot": Vector3(-22.0, -56.0, 0.0),
		"ambient_color": Color(0.24, 0.23, 0.42),
		"ambient_energy": 0.25,
		"sky_top": Color(0.22, 0.24, 0.46),
		"sky_horizon": Color(0.95, 0.56, 0.36),
		"fog_color": Color(0.68, 0.46, 0.42),
		"fog_density": 0.0072,
		"exposure": 1.04,
		"glow_threshold": 0.82,
		"glow_intensity": 1.10,
		"glow_bloom": 0.18,
		"water_shallow": Color(0.18, 0.24, 0.25),
		"water_deep": Color(0.035, 0.058, 0.105),
		"water_sky": Color(0.86, 0.56, 0.42),
		"water_sparkle": Color(1.0, 0.76, 0.46),
		"water_sparkle_str": 0.82,
		"water_caustics": 0.22,
		"ray_color": Color(1.0, 0.68, 0.38),
		"ray_intensity": 0.32,
		"lantern_light": 2.6,
		"lantern_glow": 4.2,
		"mote_color": Color(1.0, 0.76, 0.42),
		"vig_intensity": 0.56,
		"vig_color": Color(0.06, 0.03, 0.05),
		"shadow_tint": Color(0.22, 0.18, 0.38),
		"highlight_tint": Color(1.0, 0.82, 0.62),
		"split_str": 0.20,
	},
	"night": {
		"label": "永昌寒夜",
		"sun_color": Color(0.38, 0.58, 0.96),
		"sun_energy": 0.88,
		"sun_rot": Vector3(-42.0, 34.0, 0.0),
		"ambient_color": Color(0.09, 0.17, 0.36),
		"ambient_energy": 0.32,
		"sky_top": Color(0.03, 0.06, 0.15),
		"sky_horizon": Color(0.10, 0.18, 0.34),
		"fog_color": Color(0.09, 0.16, 0.30),
		"fog_density": 0.0082,
		"exposure": 1.05,
		"glow_threshold": 0.78,
		"glow_intensity": 1.25,
		"glow_bloom": 0.22,
		"water_shallow": Color(0.06, 0.14, 0.24),
		"water_deep": Color(0.012, 0.036, 0.088),
		"water_sky": Color(0.26, 0.42, 0.70),
		"water_sparkle": Color(0.72, 0.86, 1.0),
		"water_sparkle_str": 0.42,
		"water_caustics": 0.12,
		"ray_color": Color(0.48, 0.72, 1.0),
		"ray_intensity": 0.08,
		"lantern_light": 4.4,
		"lantern_glow": 6.2,
		"mote_color": Color(0.86, 0.94, 1.0),
		"vig_intensity": 0.62,
		"vig_color": Color(0.01, 0.02, 0.06),
		"shadow_tint": Color(0.08, 0.16, 0.36),
		"highlight_tint": Color(0.95, 0.90, 0.84),
		"split_str": 0.14,
	},
}

@onready var _world_env: WorldEnvironment = get_node_or_null("HD2DWorldEnvironment")
@onready var _sun: DirectionalLight3D = get_node_or_null("Lighting/WarmSunLight")
@onready var _camera: Camera3D = get_node_or_null("HD2DCamera")
@onready var _post_rect: ColorRect = get_node_or_null("HD2DPostProcess/PostRect")
@onready var _hud_layer: CanvasLayer = get_node_or_null("DebugHUD")
@onready var _hud_label: Label = get_node_or_null("DebugHUD/Panel/InfoLabel")
@onready var _stage_root: Node3D = get_node_or_null("Stage")
@onready var _water_node: MeshInstance3D = get_node_or_null("Stage/Water/HD2DRiverWater")
@onready var _ferry_node: Node3D = get_node_or_null("Stage/JiajingFerry")
@onready var _god_rays_root: Node3D = get_node_or_null("AtmosphereFX/GodRays")
@onready var _motes_node: GPUParticles3D = get_node_or_null("AtmosphereFX/FloatingMotes")
@onready var _lanterns_root: Node3D = get_node_or_null("AtmosphereFX/Lanterns")
@onready var _tanghe_actor: Node3D = get_node_or_null("Stage/PixelActorPlaceholders/TangHe_Actor")

var _scene_materials: Array[StandardMaterial3D] = []
var _normal_cache: Dictionary = {}
var _lantern_lights: Array[OmniLight3D] = []
var _lantern_base_energy: float = 0.75
var _watergate_leaf: Node3D
var _ferry_base_y: float = 0.0
var _time: float = 0.0
var _control_tanghe: bool = true
var _capture_mode: bool = false
var _last_actor_status: String = ""

var _gate_y_closed: float = -0.35
var _gate_y_half: float = 1.45
var _gate_y_open: float = 2.75
var _gate_target_y: float = 1.45

var _cam_target := Vector3(0.2, 1.2, -0.8)
var _cam_yaw_deg: float = -34.0
var _cam_pitch_deg: float = 34.0
var _cam_distance: float = 22.0
var _rmb_dragging: bool = false
var _mmb_dragging: bool = false

var _dof_on: bool = true
var _fog_on: bool = true
var _ssao_on: bool = true
var _nearest_on: bool = false
var _post_on: bool = true
var _normals_on: bool = true

const PRESETS := [
	{"name": "全景河段", "target": Vector3(0.2, 1.2, -0.8), "yaw": -34.0, "pitch": 34.0, "dist": 22.0},
	{"name": "河埠渡船", "target": Vector3(-1.35, 0.72, 1.05), "yaw": 34.0, "pitch": 32.0, "dist": 11.2},
	{"name": "水门堡墙", "target": Vector3(0.3, 2.25, -5.2), "yaw": -28.0, "pitch": 27.0, "dist": 15.8},
]


func _ready() -> void:
	_load_normal_cache()
	_scene_materials.clear()
	if _stage_root:
		_configure_architecture_materials(_stage_root)
	_collect_lanterns()
	_apply_mood(MOOD_KEYS[mood_index])

	if Engine.is_editor_hint():
		return

	var gate := get_node_or_null("Stage/WatergateAndWalls/YongchangWatergate")
	if gate:
		_watergate_leaf = gate.find_child("WaterGateLeaf", true, false) as Node3D
		if _watergate_leaf:
			_gate_target_y = _watergate_leaf.position.y
	if _ferry_node:
		_ferry_base_y = _ferry_node.position.y

	_capture_mode = ("--capture-moods" in OS.get_cmdline_user_args()) or ("--capture-preview" in OS.get_cmdline_user_args())
	if _tanghe_actor and not _capture_mode:
		set_tanghe_control_mode(true)
		_cam_target = _tanghe_actor.global_position + Vector3(0.0, 0.75, 0.0)
		_cam_yaw_deg = 0.0
		_cam_pitch_deg = 31.0
		_cam_distance = 11.8
	else:
		set_tanghe_control_mode(false)

	_apply_camera_transform()
	_refresh_hud()

	if "--capture-moods" in OS.get_cmdline_user_args():
		call_deferred("_run_mood_capture")
	elif "--capture-preview" in OS.get_cmdline_user_args():
		call_deferred("_run_auto_capture")


func set_tanghe_control_mode(enabled: bool) -> void:
	_control_tanghe = enabled and (_tanghe_actor != null)
	if _tanghe_actor:
		_tanghe_actor.set("player_controlled", _control_tanghe)
	_refresh_hud()


func _load_normal_cache() -> void:
	_normal_cache.clear()
	for k in NORMAL_KEYS:
		var p := "%s%s_nrm.png" % [NORMAL_DIR, k]
		if ResourceLoader.exists(p):
			_normal_cache[k] = load(p)


func _configure_architecture_materials(node: Node) -> void:
	if node.name == "JiajingFerry" or node.name == "Water" or node.name == "PixelActorPlaceholders":
		return
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh:
			for s in range(mi.mesh.get_surface_count()):
				var mat := mi.get_active_material(s)
				if mat is StandardMaterial3D:
					var sm := mat as StandardMaterial3D
					if sm not in _scene_materials:
						_scene_materials.append(sm)
					sm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST if _nearest_on else BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
					# 自动按贴图名称匹配微像素法线贴图：新建筑导入后自动具备真实斜阳/灯笼立体受光！
					if sm.albedo_texture:
						var path_str := sm.albedo_texture.resource_path
						for k in NORMAL_KEYS:
							if k in path_str and _normal_cache.has(k):
								sm.normal_enabled = _normals_on
								sm.normal_texture = _normal_cache[k]
								sm.normal_scale = 0.48
								break
	for child in node.get_children():
		_configure_architecture_materials(child)


func _collect_lanterns() -> void:
	_lantern_lights.clear()
	if not _lanterns_root:
		return
	for child in _lanterns_root.get_children():
		var light := child.find_child("LanternLight", true, false) as OmniLight3D
		if light:
			_lantern_lights.append(light)


func _apply_mood(key: String) -> void:
	var m: Dictionary = MOODS[key]

	# 1. 主方向光（太阳/残阳/月光）
	if _sun:
		_sun.light_color = m["sun_color"]
		_sun.light_energy = m["sun_energy"]
		_sun.rotation_degrees = m["sun_rot"]

	# 2. 世界环境（阴影冷暖、天空、雾、ACES 曝光、Bloom 泛光）
	if _world_env and _world_env.environment:
		var env := _world_env.environment
		env.ambient_light_color = m["ambient_color"]
		env.ambient_light_energy = m["ambient_energy"]
		env.fog_light_color = m["fog_color"]
		env.fog_density = m["fog_density"]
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

	# 3. 河道水面同步当前时段天光与微闪星点（折射透底 + 顺流柔波 + 真实灯笼倒影）
	if _water_node and _water_node.material_override is ShaderMaterial:
		var wm := _water_node.material_override as ShaderMaterial
		wm.set_shader_parameter("shallow_color", m["water_shallow"])
		wm.set_shader_parameter("deep_color", m["water_deep"])
		wm.set_shader_parameter("sky_tint", m["water_sky"])
		wm.set_shader_parameter("sparkle_color", m["water_sparkle"])
		wm.set_shader_parameter("sparkle_strength", m["water_sparkle_str"])
		wm.set_shader_parameter("caustics_strength", m["water_caustics"])

	# 4. 丁达尔光束色温、强度，并自动对齐主方向光倾角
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

	# 5. 河埠与水门古风暖灯笼点光 + HDR 灯芯亮度（使用 UNSHADED 高亮暖橙颜色直接驱动 Bloom 暖晕）
	_lantern_base_energy = m["lantern_light"]
	for l in _lantern_lights:
		l.light_energy = _lantern_base_energy
	var glow_mat_path := "res://assets/materials/lantern_glow.tres"
	if ResourceLoader.exists(glow_mat_path):
		var lm := load(glow_mat_path) as StandardMaterial3D
		if lm:
			var g_mul: float = m["lantern_glow"]
			lm.albedo_color = Color(1.0 * g_mul, 0.62 * g_mul, 0.20 * g_mul, 1.0)
			lm.emission_energy_multiplier = g_mul

	# 6. 漂浮微尘粒子配色
	if _motes_node and _motes_node.draw_pass_1 and _motes_node.draw_pass_1.surface_get_material(0) is StandardMaterial3D:
		var mm := _motes_node.draw_pass_1.surface_get_material(0) as StandardMaterial3D
		mm.emission = m["mote_color"]
		mm.albedo_color = m["mote_color"]

	# 7. 轻量暗角与分离色调后期参数同步
	if _post_rect and _post_rect.material is ShaderMaterial:
		var pm := _post_rect.material as ShaderMaterial
		pm.set_shader_parameter("post_enabled", _post_on)
		pm.set_shader_parameter("vignette_intensity", m["vig_intensity"])
		pm.set_shader_parameter("vignette_color", m["vig_color"])
		pm.set_shader_parameter("shadow_tint", m["shadow_tint"])
		pm.set_shader_parameter("highlight_tint", m["highlight_tint"])
		pm.set_shader_parameter("split_tone_strength", m["split_str"])

	_refresh_hud()


func _refresh_hud() -> void:
	if not _hud_label:
		return
	var gate_txt := "半开" if abs(_gate_target_y - _gate_y_half) < 0.1 else ("全开" if _gate_target_y > 2.0 else "关闭")
	var mood_txt: String = MOODS[MOOD_KEYS[mood_index]]["label"]
	var mode_txt := "操控汤和(Tab切自由镜头)" if _control_tanghe else "自由镜头(Tab切操控汤和)"
	var actor_txt := ""
	if _tanghe_actor and _tanghe_actor.has_method("get_status_summary"):
		actor_txt = "  | 汤和: " + str(_tanghe_actor.call("get_status_summary"))
	_hud_label.text = (
		"《一舟两岸》汤和动画实机测试 · 永昌堡河段  [%s]  [时段(T): %s]%s\n" % [mode_txt, mood_txt, actor_txt]
		+ "[WASD/方向键]8向移动 [J]挥剑 [K]跳跃 [L]受击 [U]阵亡 [R]复活  |  [右键]旋转 [滚轮]缩放 [F1~F3]机位 [空格]水闸(%s)\n" % gate_txt
		+ "[1]景深:%s [2]雾:%s [3]SSAO:%s [4]像素滤波:%s [5]暗角后期:%s [6]像素法线:%s"
		% [
			"开" if _dof_on else "关",
			"开" if _fog_on else "关",
			"开" if _ssao_on else "关",
			"最近邻" if _nearest_on else "线性",
			"开" if _post_on else "关",
			"开" if _normals_on else "关",
		]
	)


func _apply_camera_transform() -> void:
	if not _camera:
		return
	var yaw := deg_to_rad(_cam_yaw_deg)
	var pitch := deg_to_rad(_cam_pitch_deg)
	var horiz := _cam_distance * cos(pitch)
	var offset := Vector3(sin(yaw) * horiz, _cam_distance * sin(pitch), cos(yaw) * horiz)
	_camera.position = _cam_target + offset
	_camera.look_at(_cam_target, Vector3.UP)

	var attrs := _camera.attributes as CameraAttributesPractical
	if attrs:
		attrs.dof_blur_far_enabled = _dof_on
		attrs.dof_blur_near_enabled = _dof_on
		# 按镜头焦距比例动态计算微缩前后景深：保证核心焦区锐利，前景底部与远景平滑柔焦无硬边光晕
		attrs.dof_blur_far_distance = _cam_distance * 1.18
		attrs.dof_blur_far_transition = maxf(_cam_distance * 0.42, 4.5)
		attrs.dof_blur_near_distance = maxf(_cam_distance * 0.78, 1.5)
		attrs.dof_blur_near_transition = maxf(_cam_distance * 0.28, 2.8)
		attrs.dof_blur_amount = clampf(0.12 + (22.0 / maxf(_cam_distance, 10.0)) * 0.02, 0.115, 0.15)


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	# 在物理帧更新水闸与木渡船（AnimatableBody3D sync_to_physics 稳定承托角色不抖动）
	if _watergate_leaf:
		_watergate_leaf.position.y = lerpf(_watergate_leaf.position.y, _gate_target_y, clampf(delta * 4.0, 0.0, 1.0))
	if _ferry_node:
		_ferry_node.position.y = _ferry_base_y + sin(_time * 1.55) * 0.012
		_ferry_node.rotation_degrees.z = sin(_time * 1.15) * 0.45


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	_time += delta

	# 暖灯笼自然火光柔和呼吸（舒缓低频微动，避免岸边石砖阴影高频闪动）
	for i in range(_lantern_lights.size()):
		var flick := 1.0 + sin(_time * 2.1 + i * 2.1) * 0.028 + sin(_time * 3.4 + i * 1.3) * 0.014
		_lantern_lights[i].light_energy = _lantern_base_energy * flick

	# 交互镜头控制 / 汤和动作测试跟随
	if _control_tanghe and _tanghe_actor and not _capture_mode:
		var desired := _tanghe_actor.global_position + Vector3(0.0, 0.75, 0.0)
		_cam_target = _cam_target.lerp(desired, clampf(delta * 8.0, 0.0, 1.0))
		if Input.is_key_pressed(KEY_Q):
			_cam_yaw_deg -= 42.0 * delta
		if Input.is_key_pressed(KEY_E):
			_cam_yaw_deg += 42.0 * delta
		_apply_camera_transform()
		if _tanghe_actor.has_method("get_status_summary"):
			var st := str(_tanghe_actor.call("get_status_summary"))
			if st != _last_actor_status:
				_last_actor_status = st
				_refresh_hud()
	elif not _capture_mode:
		var pan_speed := 9.0 * delta
		var forward := Vector3(-sin(deg_to_rad(_cam_yaw_deg)), 0.0, -cos(deg_to_rad(_cam_yaw_deg)))
		var right := Vector3(cos(deg_to_rad(_cam_yaw_deg)), 0.0, -sin(deg_to_rad(_cam_yaw_deg)))
		var moved := false
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			_cam_target += forward * pan_speed
			moved = true
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			_cam_target -= forward * pan_speed
			moved = true
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			_cam_target -= right * pan_speed
			moved = true
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			_cam_target += right * pan_speed
			moved = true
		if Input.is_key_pressed(KEY_Q):
			_cam_yaw_deg -= 42.0 * delta
			moved = true
		if Input.is_key_pressed(KEY_E):
			_cam_yaw_deg += 42.0 * delta
			moved = true
		if moved:
			_apply_camera_transform()


func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint():
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_rmb_dragging = event.pressed
		elif event.button_index == MOUSE_BUTTON_MIDDLE:
			_mmb_dragging = event.pressed
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_cam_distance = clampf(_cam_distance - 1.5, 7.0, 38.0)
			_apply_camera_transform()
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_cam_distance = clampf(_cam_distance + 1.5, 7.0, 38.0)
			_apply_camera_transform()
	elif event is InputEventMouseMotion:
		if _rmb_dragging:
			_cam_yaw_deg -= event.relative.x * 0.28
			_cam_pitch_deg = clampf(_cam_pitch_deg + event.relative.y * 0.22, -89.0, 89.0)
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
				set_tanghe_control_mode(not _control_tanghe)
			KEY_T:
				mood_index = (mood_index + 1) % MOOD_KEYS.size()
			KEY_SPACE:
				if abs(_gate_target_y - _gate_y_half) < 0.1:
					_gate_target_y = _gate_y_open
				elif _gate_target_y > 2.0:
					_gate_target_y = _gate_y_closed
				else:
					_gate_target_y = _gate_y_half
				_refresh_hud()
			KEY_1:
				_dof_on = not _dof_on
				_apply_camera_transform()
				_refresh_hud()
			KEY_2:
				_fog_on = not _fog_on
				if _world_env and _world_env.environment:
					_world_env.environment.fog_enabled = _fog_on
				_refresh_hud()
			KEY_3:
				_ssao_on = not _ssao_on
				if _world_env and _world_env.environment:
					_world_env.environment.ssao_enabled = _ssao_on
				_refresh_hud()
			KEY_4:
				_nearest_on = not _nearest_on
				var flt := BaseMaterial3D.TEXTURE_FILTER_NEAREST if _nearest_on else BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
				for m in _scene_materials:
					m.texture_filter = flt
				_refresh_hud()
			KEY_5:
				_post_on = not _post_on
				if _post_rect and _post_rect.material is ShaderMaterial:
					(_post_rect.material as ShaderMaterial).set_shader_parameter("post_enabled", _post_on)
				_refresh_hud()
			KEY_6:
				_normals_on = not _normals_on
				for m in _scene_materials:
					if m.normal_texture:
						m.normal_enabled = _normals_on
				_refresh_hud()
			KEY_F1:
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


func _apply_preset(idx: int) -> void:
	var p: Dictionary = PRESETS[idx]
	_cam_target = p["target"]
	_cam_yaw_deg = p["yaw"]
	_cam_pitch_deg = p["pitch"]
	_cam_distance = p["dist"]
	_apply_camera_transform()


func _run_auto_capture() -> void:
	await _capture_list([
		{"mood": 0, "preset": 0, "file": "godot_01_永昌堡河段全景.png"},
		{"mood": 0, "preset": 1, "file": "godot_02_河埠渡船与像素人特写.png"},
		{"mood": 0, "preset": 2, "file": "godot_03_水门堡墙与水闸特写.png"},
	])


func _run_mood_capture() -> void:
	await _capture_list([
		{"mood": 0, "preset": 0, "file": "hd2d_01_江南午后_全景.png"},
		{"mood": 0, "preset": 1, "file": "hd2d_02_江南午后_河埠渡船特写.png"},
		{"mood": 1, "preset": 0, "file": "hd2d_03_暮色残阳_全景.png"},
		{"mood": 2, "preset": 0, "file": "hd2d_04_永昌寒夜_冷月暖灯火.png"},
	])


func _capture_list(items: Array) -> void:
	if _hud_layer:
		_hud_layer.visible = false
	var out_dir := ProjectSettings.globalize_path("res://preview_shots")
	DirAccess.make_dir_recursive_absolute(out_dir)

	for it in items:
		mood_index = it["mood"]
		_apply_preset(it["preset"])
		for _f in range(10):
			await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		var save_path := out_dir.path_join(it["file"])
		img.save_png(save_path)
		print("[GODOT_SHOT] ", save_path)

	get_tree().quit(0)
