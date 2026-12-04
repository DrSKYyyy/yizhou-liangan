@tool
extends Node3D
## 《一舟两岸》场景资产库展台控制器（复用通用 HD-2D 光影底座，用于集中检阅与直接复制拖用已入库资产）
## 快捷键：[WASD]平移 [Q/E]旋转 [滚轮]缩放 [T]切换昼/暮/夜 [空格]演示绞盘摇柄转动 [F1/F2]切全景/近景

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
		"sun_color": Color(1.0, 0.90, 0.72), "sun_energy": 2.45, "sun_rot": Vector3(-34.0, -44.0, 0.0),
		"ambient_color": Color(0.28, 0.37, 0.50), "ambient_energy": 0.28,
		"fog_color": Color(0.68, 0.74, 0.75), "fog_density": 0.0045, "exposure": 1.06,
		"water_shallow": Color(0.11, 0.26, 0.24), "water_deep": Color(0.025, 0.075, 0.095),
		"water_sky": Color(0.60, 0.72, 0.78), "water_sparkle": Color(1.0, 0.94, 0.78), "water_sparkle_str": 0.90,
		"lamp_energy": 1.1, "vig_intensity": 0.46, "vig_color": Color(0.04, 0.04, 0.05),
	},
	"dusk": {
		"sun_color": Color(1.0, 0.62, 0.34), "sun_energy": 2.75, "sun_rot": Vector3(-22.0, -56.0, 0.0),
		"ambient_color": Color(0.24, 0.23, 0.42), "ambient_energy": 0.25,
		"fog_color": Color(0.68, 0.46, 0.42), "fog_density": 0.0068, "exposure": 1.04,
		"water_shallow": Color(0.12, 0.18, 0.20), "water_deep": Color(0.03, 0.05, 0.09),
		"water_sky": Color(0.84, 0.54, 0.40), "water_sparkle": Color(1.0, 0.74, 0.44), "water_sparkle_str": 1.2,
		"lamp_energy": 3.0, "vig_intensity": 0.54, "vig_color": Color(0.06, 0.03, 0.05),
	},
	"night": {
		"sun_color": Color(0.38, 0.58, 0.96), "sun_energy": 0.88, "sun_rot": Vector3(-42.0, 34.0, 0.0),
		"ambient_color": Color(0.09, 0.17, 0.36), "ambient_energy": 0.34,
		"fog_color": Color(0.09, 0.16, 0.30), "fog_density": 0.0075, "exposure": 1.06,
		"water_shallow": Color(0.04, 0.10, 0.18), "water_deep": Color(0.01, 0.03, 0.08),
		"water_sky": Color(0.24, 0.40, 0.68), "water_sparkle": Color(0.68, 0.84, 1.0), "water_sparkle_str": 0.50,
		"lamp_energy": 4.8, "vig_intensity": 0.60, "vig_color": Color(0.01, 0.02, 0.06),
	},
}

@onready var _world_env: WorldEnvironment = get_node_or_null("HD2DWorldEnvironment")
@onready var _sun: DirectionalLight3D = get_node_or_null("Lighting/WarmSunLight")
@onready var _camera: Camera3D = get_node_or_null("GalleryCamera")
@onready var _post_rect: ColorRect = get_node_or_null("HD2DPostProcess/PostRect")
@onready var _water_node: MeshInstance3D = get_node_or_null("GalleryStage/Water/HD2DRiverWater")
@onready var _pav_light: OmniLight3D = get_node_or_null("GalleryStage/BatchA_Assets/SafePavilion/PavilionLanternLight")

var _normal_cache: Dictionary = {}
var _winch_drum: Node3D
var _spin_winch: bool = true
var _cam_target := Vector3(0.5, 1.8, -0.5)
var _cam_yaw_deg: float = -30.0
var _cam_pitch_deg: float = 31.0
var _cam_distance: float = 23.0
var _rmb_dragging: bool = false
var _mmb_dragging: bool = false


func _ready() -> void:
	_load_normals()
	var stage := get_node_or_null("GalleryStage")
	if stage:
		_configure_materials(stage)
	_apply_mood(MOOD_KEYS[mood_index])
	if Engine.is_editor_hint():
		return
	var winch := get_node_or_null("GalleryStage/BatchA_Assets/WatergateWinch")
	if winch:
		_winch_drum = winch.find_child("WinchDrum", true, false) as Node3D
	_apply_camera()
	if "--capture-gallery" in OS.get_cmdline_user_args():
		call_deferred("_run_capture")


func _load_normals() -> void:
	_normal_cache.clear()
	for k in NORMAL_KEYS:
		var p := "%s%s_nrm.png" % [NORMAL_DIR, k]
		if ResourceLoader.exists(p):
			_normal_cache[k] = load(p)


func _configure_materials(node: Node) -> void:
	if node.name == "JiajingFerry" or node.name == "Water":
		return
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh:
			for s in range(mi.mesh.get_surface_count()):
				var mat := mi.get_active_material(s)
				if mat is StandardMaterial3D:
					var sm := mat as StandardMaterial3D
					sm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
					if sm.albedo_texture:
						var path_str := sm.albedo_texture.resource_path
						for k in NORMAL_KEYS:
							if k in path_str and _normal_cache.has(k):
								sm.normal_enabled = true
								sm.normal_texture = _normal_cache[k]
								sm.normal_scale = 0.78
								break
	for c in node.get_children():
		_configure_materials(c)


func _apply_mood(key: String) -> void:
	var m: Dictionary = MOODS[key]
	if _sun:
		_sun.light_color = m["sun_color"]
		_sun.light_energy = m["sun_energy"]
		_sun.rotation_degrees = m["sun_rot"]
	if _world_env and _world_env.environment:
		var env := _world_env.environment
		env.ambient_light_color = m["ambient_color"]
		env.ambient_light_energy = m["ambient_energy"]
		env.fog_light_color = m["fog_color"]
		env.fog_density = m["fog_density"]
		env.tonemap_exposure = m["exposure"]
	if _water_node and _water_node.material_override is ShaderMaterial:
		var wm := _water_node.material_override as ShaderMaterial
		wm.set_shader_parameter("shallow_color", m["water_shallow"])
		wm.set_shader_parameter("deep_color", m["water_deep"])
		wm.set_shader_parameter("sky_tint", m["water_sky"])
		wm.set_shader_parameter("sparkle_color", m["water_sparkle"])
		wm.set_shader_parameter("sparkle_strength", m["water_sparkle_str"])
	if _pav_light:
		_pav_light.light_energy = m["lamp_energy"]
	if _post_rect and _post_rect.material is ShaderMaterial:
		var pm := _post_rect.material as ShaderMaterial
		pm.set_shader_parameter("vignette_intensity", m["vig_intensity"])
		pm.set_shader_parameter("vignette_color", m["vig_color"])


func _apply_camera() -> void:
	if not _camera:
		return
	var yaw := deg_to_rad(_cam_yaw_deg)
	var pitch := deg_to_rad(_cam_pitch_deg)
	var horiz := _cam_distance * cos(pitch)
	_camera.position = _cam_target + Vector3(sin(yaw) * horiz, _cam_distance * sin(pitch), cos(yaw) * horiz)
	_camera.look_at(_cam_target, Vector3.UP)
	var attrs := _camera.attributes as CameraAttributesPractical
	if attrs:
		attrs.dof_blur_far_distance = _cam_distance + 7.5
		attrs.dof_blur_near_distance = max(_cam_distance - 8.5, 1.0)


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if _winch_drum and _spin_winch:
		_winch_drum.rotate_x(delta * 1.4)
	var pan := 9.0 * delta
	var fwd := Vector3(-sin(deg_to_rad(_cam_yaw_deg)), 0.0, -cos(deg_to_rad(_cam_yaw_deg)))
	var rgt := Vector3(cos(deg_to_rad(_cam_yaw_deg)), 0.0, -sin(deg_to_rad(_cam_yaw_deg)))
	var moved := false
	if Input.is_key_pressed(KEY_W): _cam_target += fwd * pan; moved = true
	if Input.is_key_pressed(KEY_S): _cam_target -= fwd * pan; moved = true
	if Input.is_key_pressed(KEY_A): _cam_target -= rgt * pan; moved = true
	if Input.is_key_pressed(KEY_D): _cam_target += rgt * pan; moved = true
	if Input.is_key_pressed(KEY_Q): _cam_yaw_deg -= 42.0 * delta; moved = true
	if Input.is_key_pressed(KEY_E): _cam_yaw_deg += 42.0 * delta; moved = true
	if moved:
		_apply_camera()


func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint():
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_rmb_dragging = event.pressed
		elif event.button_index == MOUSE_BUTTON_MIDDLE:
			_mmb_dragging = event.pressed
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_cam_distance = clampf(_cam_distance - 1.5, 6.0, 38.0); _apply_camera()
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_cam_distance = clampf(_cam_distance + 1.5, 6.0, 38.0); _apply_camera()
	elif event is InputEventMouseMotion:
		if _rmb_dragging:
			_cam_yaw_deg -= event.relative.x * 0.28
			_cam_pitch_deg = clampf(_cam_pitch_deg + event.relative.y * 0.22, -89.0, 89.0)
			_apply_camera()
		elif _mmb_dragging:
			var pan_scale := _cam_distance * 0.0016
			var fwd := Vector3(-sin(deg_to_rad(_cam_yaw_deg)), 0.0, -cos(deg_to_rad(_cam_yaw_deg)))
			var rgt := Vector3(cos(deg_to_rad(_cam_yaw_deg)), 0.0, -sin(deg_to_rad(_cam_yaw_deg)))
			_cam_target -= rgt * (event.relative.x * pan_scale)
			_cam_target += fwd * (event.relative.y * pan_scale)
			_apply_camera()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_T: mood_index = (mood_index + 1) % MOOD_KEYS.size()
			KEY_SPACE: _spin_winch = not _spin_winch
			KEY_F1: _cam_target = Vector3(0.5, 1.8, -0.5); _cam_yaw_deg = -30.0; _cam_pitch_deg = 31.0; _cam_distance = 23.0; _apply_camera()
			KEY_F2: _cam_target = Vector3(-5.2, 2.0, 1.2); _cam_yaw_deg = -24.0; _cam_pitch_deg = 25.0; _cam_distance = 12.5; _apply_camera()


func _run_capture() -> void:
	var out_dir := ProjectSettings.globalize_path("res://preview_shots")
	DirAccess.make_dir_recursive_absolute(out_dir)
	var shots := [
		{"mood": 0, "target": Vector3(0.5, 1.8, -0.8), "yaw": -28.0, "pitch": 31.0, "dist": 23.5, "file": "batchA_01_资产展台_午后全景.png"},
		{"mood": 0, "target": Vector3(-5.4, 2.1, 1.5), "yaw": -24.0, "pitch": 24.0, "dist": 12.2, "file": "batchA_02_敞亭与绞盘布障特写.png"},
		{"mood": 2, "target": Vector3(0.5, 1.8, -0.8), "yaw": -28.0, "pitch": 31.0, "dist": 23.5, "file": "batchA_03_资产展台_寒夜灯火.png"},
	]
	for s in shots:
		mood_index = s["mood"]
		_cam_target = s["target"]
		_cam_yaw_deg = s["yaw"]
		_cam_pitch_deg = s["pitch"]
		_cam_distance = s["dist"]
		_apply_camera()
		for _f in range(10):
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out_dir.path_join(s["file"]))
		print("[GALLERY_SHOT] ", out_dir.path_join(s["file"]))
	get_tree().quit(0)
