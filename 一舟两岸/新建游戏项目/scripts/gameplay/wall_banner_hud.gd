class_name WallBannerHUD
extends Node3D
## 《一舟两岸》北城墙融合式 3D 古风战旗 UI
## 悬挂于北水闸左右两侧突出的敌台（NorthBastion_West / East）正面平整石墙（面向 +Z 主河道）：
## - 左旗（西敌台，X=-15.5, Y=4.15, Z=-19.02）：汤和血量心形 + 居民区防线盾牌
## - 右旗（东敌台，X=+15.5, Y=4.15, Z=-19.02）：坚守倒计时（最后 30s 炽红脉动）+ 水流推进/预警
## 采用独立 640×380 SubViewport + UPDATE_ONCE 按需重绘，静态帧零逐帧渲染开销。

const LEFT_BANNER_POS := Vector3(-15.5, 4.15, -19.02)
const RIGHT_BANNER_POS := Vector3(15.5, 4.15, -19.02)

const BANNER_WIDTH: float = 5.2
const BANNER_HEIGHT: float = 3.25
const VP_SIZE := Vector2i(640, 380)

const TEX_HEART_FULL := "res://assets/ui/hud/icon_heart_full.png"
const TEX_HEART_EMPTY := "res://assets/ui/hud/icon_heart_empty.png"
const TEX_SHIELD_FULL := "res://assets/ui/hud/icon_shield_full.png"
const TEX_SHIELD_EMPTY := "res://assets/ui/hud/icon_shield_empty.png"
const TEX_CURRENT_WAVE := "res://assets/ui/hud/icon_current_wave.png"

const BASE_BANNER_ALBEDO := Color(0.95, 0.95, 0.95, 1.0)
const WIND_MAX_DEG: float = 1.2

var _tex_heart_full: Texture2D = null
var _tex_heart_empty: Texture2D = null
var _tex_shield_full: Texture2D = null
var _tex_shield_empty: Texture2D = null
var _tex_current_wave: Texture2D = null

var _mat_wood: StandardMaterial3D = null
var _mat_bronze: StandardMaterial3D = null
var _mat_rope: StandardMaterial3D = null
var _mat_tassel: StandardMaterial3D = null

# 左旗（汤和 + 防线）
var _left_root: Node3D = null
var _left_pivot: Node3D = null
var _left_mat: StandardMaterial3D = null
var _left_vp: SubViewport = null
var _left_bg: _BannerBackdropControl = null
var _tanghe_icons_box: HBoxContainer = null
var _tanghe_hp_label: Label = null
var _defense_icons_box: HBoxContainer = null
var _defense_hp_label: Label = null

# 右旗（坚守倒计时 + 水流推进）
var _right_root: Node3D = null
var _right_pivot: Node3D = null
var _right_mat: StandardMaterial3D = null
var _right_vp: SubViewport = null
var _right_bg: _BannerBackdropControl = null
var _timer_title_label: Label = null
var _timer_value_label: Label = null
var _current_icon: TextureRect = null
var _current_label: Label = null

# 状态追踪（用于脏检测与受击/回血/脉冲动效）
var _last_tanghe_hp: int = -1
var _last_tanghe_max: int = -1
var _last_defense_hp: int = -1
var _last_defense_max: int = -1
var _last_countdown_secs: int = -1
var _last_countdown_urgent_tier: int = -1
var _last_current_text: String = ""
var _last_current_mode: int = -1 # 0=disabled, 1=normal, 2=warning

# 风动与反馈动画状态
var _wind_time: float = 0.0
var _left_shake_time: float = 0.0
var _left_shake_dur: float = 0.0
var _left_shake_amp: float = 0.0
var _left_flash_tween: Tween = null
var _right_pulse_tween: Tween = null
var _initial_refresh_frames: int = 2


## 古风深玄青/暗朱锦缎 + 暗金双线回纹镶边绘制控件
class _BannerBackdropControl:
	extends Control

	var accent_crimson: bool = false
	var show_emblem: bool = false
	var border_flash_color: Color = Color(0.0, 0.0, 0.0, 0.0)
	var divider_y_ratio: float = 0.50

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w <= 4.0 or h <= 4.0:
			return

		var outer := Rect2(Vector2.ZERO, size)
		# 1. 深玄青 / 暗朱锦缎底色（上下微暗渐变，中间沉稳厚重）
		var bg_top := Color(0.08, 0.09, 0.13, 0.96) if not accent_crimson else Color(0.11, 0.07, 0.10, 0.96)
		var bg_mid := Color(0.055, 0.075, 0.115, 0.97) if not accent_crimson else Color(0.085, 0.058, 0.085, 0.97)
		var bg_bot := Color(0.04, 0.055, 0.085, 0.98) if not accent_crimson else Color(0.06, 0.042, 0.065, 0.98)

		draw_rect(outer, bg_mid, true)
		draw_rect(Rect2(0.0, 0.0, w, h * 0.28), bg_top, true)
		draw_rect(Rect2(0.0, h * 0.72, w, h * 0.28), bg_bot, true)

		# 暗朱锦缎顶部/底部窄装饰带，增添明代军旗华贵层次
		var crimson_band := Color(0.32, 0.08, 0.07, 0.62)
		draw_rect(Rect2(12.0, 12.0, w - 24.0, 14.0), crimson_band, true)
		draw_rect(Rect2(12.0, h - 26.0, w - 24.0, 14.0), crimson_band, true)

		# 极淡织锦菱格暗纹（不干扰文字对比度）
		var weave_col := Color(0.76, 0.62, 0.34, 0.045)
		var step := 44.0
		var x := -h
		while x < w + h:
			draw_line(Vector2(x, 22.0), Vector2(x + h - 44.0, h - 22.0), weave_col, 1.0)
			draw_line(Vector2(x + h - 44.0, 22.0), Vector2(x, h - 22.0), weave_col, 1.0)
			x += step

		# 2. 暗金双线镶边 + 回纹折角纹饰
		var gold_outer := Color(0.86, 0.69, 0.34, 0.96)
		var gold_inner := Color(0.68, 0.52, 0.24, 0.88)
		var gold_bright := Color(1.0, 0.88, 0.52, 0.95)
		if border_flash_color.a > 0.01:
			gold_outer = gold_outer.lerp(Color(border_flash_color.r, border_flash_color.g, border_flash_color.b, 1.0), border_flash_color.a)
			gold_inner = gold_inner.lerp(Color(border_flash_color.r, border_flash_color.g, border_flash_color.b, 1.0), border_flash_color.a * 0.85)
			gold_bright = gold_bright.lerp(Color(border_flash_color.r, border_flash_color.g, border_flash_color.b, 1.0), border_flash_color.a)

		# 最外暗墨压边
		draw_rect(Rect2(2.0, 2.0, w - 4.0, h - 4.0), Color(0.02, 0.02, 0.03, 0.96), false, 4.0)
		# 外金粗线
		draw_rect(Rect2(8.0, 8.0, w - 16.0, h - 16.0), gold_outer, false, 4.5)
		# 内金细线
		draw_rect(Rect2(19.0, 19.0, w - 38.0, h - 38.0), gold_inner, false, 2.5)

		# 四角古典回纹角花（手工几何折线）
		_draw_corner_fret(Vector2(19.0, 19.0), 1.0, 1.0, gold_bright)
		_draw_corner_fret(Vector2(w - 19.0, 19.0), -1.0, 1.0, gold_bright)
		_draw_corner_fret(Vector2(19.0, h - 19.0), 1.0, -1.0, gold_bright)
		_draw_corner_fret(Vector2(w - 19.0, h - 19.0), -1.0, -1.0, gold_bright)

		# 左右中腰装饰菱形铆钉（divider_y_ratio > 0 时绘制）
		if divider_y_ratio > 0.0:
			var div_y := h * divider_y_ratio
			draw_line(Vector2(44.0, div_y), Vector2(w * 0.5 - 18.0, div_y), Color(0.80, 0.64, 0.32, 0.55), 2.0)
			draw_line(Vector2(w * 0.5 + 18.0, div_y), Vector2(w - 44.0, div_y), Color(0.80, 0.64, 0.32, 0.55), 2.0)
			var diamond := PackedVector2Array([
				Vector2(w * 0.5, div_y - 7.0),
				Vector2(w * 0.5 + 10.0, div_y),
				Vector2(w * 0.5, div_y + 7.0),
				Vector2(w * 0.5 - 10.0, div_y),
			])
			draw_colored_polygon(diamond, gold_outer)

		# 纯装饰明代水师暗金八角云纹菱徽（用于左战旗，无 UI 信息、庄重对称）
		if show_emblem:
			var c := Vector2(w * 0.5, h * 0.5)
			var em_gold := Color(0.82, 0.66, 0.33, 0.68)
			var em_soft := Color(0.76, 0.58, 0.28, 0.36)
			var em_fill := Color(0.28, 0.09, 0.08, 0.42)
			# 外大菱形与内衬暗朱底
			var outer_d := PackedVector2Array([
				c + Vector2(0.0, -92.0),
				c + Vector2(126.0, 0.0),
				c + Vector2(0.0, 92.0),
				c + Vector2(-126.0, 0.0),
			])
			draw_colored_polygon(outer_d, em_fill)
			draw_polyline(PackedVector2Array([outer_d[0], outer_d[1], outer_d[2], outer_d[3], outer_d[0]]), em_gold, 3.0)
			# 内细金菱形
			var inner_d := PackedVector2Array([
				c + Vector2(0.0, -68.0),
				c + Vector2(94.0, 0.0),
				c + Vector2(0.0, 68.0),
				c + Vector2(-94.0, 0.0),
			])
			draw_polyline(PackedVector2Array([inner_d[0], inner_d[1], inner_d[2], inner_d[3], inner_d[0]]), em_soft, 2.0)
			# 左右延伸金羽饰线
			draw_line(c + Vector2(-210.0, 0.0), c + Vector2(-136.0, 0.0), em_soft, 2.5)
			draw_line(c + Vector2(136.0, 0.0), c + Vector2(210.0, 0.0), em_soft, 2.5)
			draw_circle(c + Vector2(-216.0, 0.0), 4.5, em_gold)
			draw_circle(c + Vector2(216.0, 0.0), 4.5, em_gold)
			# 中心古铜双环圆印与四向星芒
			draw_arc(c, 34.0, 0.0, TAU, 32, em_gold, 3.0)
			draw_arc(c, 22.0, 0.0, TAU, 24, em_soft, 2.0)
			var star := PackedVector2Array([
				c + Vector2(0.0, -16.0),
				c + Vector2(16.0, 0.0),
				c + Vector2(0.0, 16.0),
				c + Vector2(-16.0, 0.0),
			])
			draw_colored_polygon(star, Color(0.90, 0.74, 0.38, 0.78))

		# 受击/回血闪边光晕
		if border_flash_color.a > 0.01:
			var glow_col := Color(border_flash_color.r, border_flash_color.g, border_flash_color.b, border_flash_color.a * 0.42)
			draw_rect(Rect2(12.0, 12.0, w - 24.0, h - 24.0), glow_col, false, 14.0)

	func _draw_corner_fret(origin: Vector2, sx: float, sy: float, col: Color) -> void:
		var pts := PackedVector2Array([
			origin + Vector2(0.0, 28.0 * sy),
			origin + Vector2(28.0 * sx, 28.0 * sy),
			origin + Vector2(28.0 * sx, 10.0 * sy),
			origin + Vector2(12.0 * sx, 10.0 * sy),
			origin + Vector2(12.0 * sx, 20.0 * sy),
			origin + Vector2(20.0 * sx, 20.0 * sy),
		])
		draw_polyline(pts, col, 2.5, true)
		var pts2 := PackedVector2Array([
			origin + Vector2(28.0 * sx, 0.0),
			origin + Vector2(28.0 * sx, 10.0 * sy),
		])
		draw_polyline(pts2, col, 2.5, true)


func _ready() -> void:
	name = "WallBannerHUD"
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_textures()
	_build_shared_materials()
	_build_left_banner()
	_build_right_banner()

	# 初始化默认显示，不触发受击/回血动效
	reset_visual_state()
	update_tanghe_hp(5, 5)
	update_defense_hp(3, 3)
	update_countdown(180.0, 16.0, false, true)
	call_deferred("_refresh_all_viewports")


func _load_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


func _load_textures() -> void:
	_tex_heart_full = _load_tex(TEX_HEART_FULL)
	_tex_heart_empty = _load_tex(TEX_HEART_EMPTY)
	_tex_shield_full = _load_tex(TEX_SHIELD_FULL)
	_tex_shield_empty = _load_tex(TEX_SHIELD_EMPTY)
	_tex_current_wave = _load_tex(TEX_CURRENT_WAVE)


func _build_shared_materials() -> void:
	# 深胡桃木横杆材质
	_mat_wood = StandardMaterial3D.new()
	_mat_wood.albedo_color = Color(0.24, 0.15, 0.09, 1.0)
	_mat_wood.roughness = 0.74
	_mat_wood.metallic = 0.05

	# 古铜两端帽头与扣环材质
	_mat_bronze = StandardMaterial3D.new()
	_mat_bronze.albedo_color = Color(0.76, 0.58, 0.28, 1.0)
	_mat_bronze.roughness = 0.36
	_mat_bronze.metallic = 0.65

	# 暗棕系绳材质
	_mat_rope = StandardMaterial3D.new()
	_mat_rope.albedo_color = Color(0.32, 0.24, 0.14, 1.0)
	_mat_rope.roughness = 0.90
	_mat_rope.metallic = 0.0

	# 底部暗金流苏材质
	_mat_tassel = StandardMaterial3D.new()
	_mat_tassel.albedo_color = Color(0.74, 0.56, 0.22, 1.0)
	_mat_tassel.roughness = 0.55
	_mat_tassel.metallic = 0.28


func _create_banner_viewport(vp_name: String) -> SubViewport:
	var vp := SubViewport.new()
	vp.name = vp_name
	vp.size = VP_SIZE
	vp.transparent_bg = true
	vp.disable_3d = true
	vp.gui_disable_input = true
	vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(vp)
	return vp


func _build_banner_assembly(assembly_name: String, pos: Vector3, vp: SubViewport) -> Dictionary:
	var root := Node3D.new()
	root.name = assembly_name
	root.position = pos
	add_child(root)

	var half_w := BANNER_WIDTH * 0.5
	var half_h := BANNER_HEIGHT * 0.5
	var bar_y := half_h + 0.11

	# ─── 顶部固定结构：深胡桃木横杆 + 古铜两端帽头 + 两条系绳扣环 ───
	var top_bar_group := Node3D.new()
	top_bar_group.name = "TopBarGroup"
	root.add_child(top_bar_group)

	# 1. 深胡桃木主横杆
	var rod_mesh := CylinderMesh.new()
	rod_mesh.top_radius = 0.092
	rod_mesh.bottom_radius = 0.092
	rod_mesh.height = BANNER_WIDTH + 0.64
	rod_mesh.radial_segments = 12
	var rod := MeshInstance3D.new()
	rod.name = "WalnutCrossbar"
	rod.mesh = rod_mesh
	rod.material_override = _mat_wood
	rod.position = Vector3(0.0, bar_y, 0.03)
	rod.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	rod.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	top_bar_group.add_child(rod)

	# 2. 古铜两端帽头（套箍 + 莲珠圆头）
	var cap_sleeve_mesh := CylinderMesh.new()
	cap_sleeve_mesh.top_radius = 0.118
	cap_sleeve_mesh.bottom_radius = 0.118
	cap_sleeve_mesh.height = 0.22
	cap_sleeve_mesh.radial_segments = 12

	var cap_knob_mesh := SphereMesh.new()
	cap_knob_mesh.radius = 0.138
	cap_knob_mesh.height = 0.276
	cap_knob_mesh.radial_segments = 12
	cap_knob_mesh.rings = 8

	for side in [-1.0, 1.0]:
		var sleeve := MeshInstance3D.new()
		sleeve.mesh = cap_sleeve_mesh
		sleeve.material_override = _mat_bronze
		sleeve.position = Vector3(side * (half_w + 0.30), bar_y, 0.03)
		sleeve.rotation_degrees = Vector3(0.0, 0.0, 90.0)
		sleeve.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		top_bar_group.add_child(sleeve)

		var knob := MeshInstance3D.new()
		knob.mesh = cap_knob_mesh
		knob.material_override = _mat_bronze
		knob.position = Vector3(side * (half_w + 0.44), bar_y, 0.03)
		knob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		top_bar_group.add_child(knob)

	# 3. 两条系绳扣环 + 墙面承重挂环（将横杆自然挂靠在北城墙立面）
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 0.095
	ring_mesh.outer_radius = 0.135
	ring_mesh.rings = 12
	ring_mesh.ring_segments = 8

	var rope_mesh := CylinderMesh.new()
	rope_mesh.top_radius = 0.032
	rope_mesh.bottom_radius = 0.032
	rope_mesh.height = 0.72
	rope_mesh.radial_segments = 8

	var wall_stud_mesh := CylinderMesh.new()
	wall_stud_mesh.top_radius = 0.14
	wall_stud_mesh.bottom_radius = 0.14
	wall_stud_mesh.height = 0.12
	wall_stud_mesh.radial_segments = 12

	for side in [-1.0, 1.0]:
		var anchor_x: float = side * (half_w * 0.68)

		# 横杆古铜扣环
		var ring := MeshInstance3D.new()
		ring.mesh = ring_mesh
		ring.material_override = _mat_bronze
		ring.position = Vector3(anchor_x, bar_y, 0.03)
		ring.rotation_degrees = Vector3(0.0, 0.0, 90.0)
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		top_bar_group.add_child(ring)

		# 上挂系绳（向后上方斜连入城墙壁扣）
		var rope := MeshInstance3D.new()
		rope.mesh = rope_mesh
		rope.material_override = _mat_rope
		rope.position = Vector3(anchor_x, bar_y + 0.28, -0.18)
		rope.rotation_degrees = Vector3(-34.0, 0.0, 0.0)
		rope.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		top_bar_group.add_child(rope)

		# 城墙古铜挂钉圆盘
		var stud := MeshInstance3D.new()
		stud.mesh = wall_stud_mesh
		stud.material_override = _mat_bronze
		stud.position = Vector3(anchor_x, bar_y + 0.54, -0.40)
		stud.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		stud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		top_bar_group.add_child(stud)

	# 4. 穿旗挂耳小铜环（4 枚）
	var tab_mesh := BoxMesh.new()
	tab_mesh.size = Vector3(0.14, 0.18, 0.06)
	for tx in [-2.15, -0.72, 0.72, 2.15]:
		var tab := MeshInstance3D.new()
		tab.mesh = tab_mesh
		tab.material_override = _mat_bronze
		tab.position = Vector3(tx, bar_y - 0.06, 0.04)
		tab.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		top_bar_group.add_child(tab)
	MeshBatchHelper.batch_visual_subtree(top_bar_group, "wall_banner_top_bar")

	# ─── 可摆动旗布枢轴（转轴与横杆重合，微风时自然绕横杆轻摆） ───
	var pivot := Node3D.new()
	pivot.name = "ClothPivot"
	pivot.position = Vector3(0.0, bar_y, 0.02)
	root.add_child(pivot)

	# 主旗面 QuadMesh（默认法线即朝向 +Z 主河道）
	var quad := QuadMesh.new()
	quad.size = Vector2(BANNER_WIDTH, BANNER_HEIGHT)

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.albedo_color = BASE_BANNER_ALBEDO
	mat.albedo_texture = vp.get_texture()

	var cloth := MeshInstance3D.new()
	cloth.name = "BannerCloth"
	cloth.mesh = quad
	cloth.material_override = mat
	cloth.position = Vector3(0.0, -half_h - 0.11, 0.0)
	cloth.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pivot.add_child(cloth)

	# 旗布底边压脚细木坠杆 + 小铜头（增加军旗厚重垂感）
	var bottom_y := -BANNER_HEIGHT - 0.14
	var foot_rod_mesh := CylinderMesh.new()
	foot_rod_mesh.top_radius = 0.052
	foot_rod_mesh.bottom_radius = 0.052
	foot_rod_mesh.height = BANNER_WIDTH + 0.18
	foot_rod_mesh.radial_segments = 10
	var foot_rod := MeshInstance3D.new()
	foot_rod.name = "BottomWeightRod"
	foot_rod.mesh = foot_rod_mesh
	foot_rod.material_override = _mat_wood
	foot_rod.position = Vector3(0.0, bottom_y, 0.0)
	foot_rod.rotation_degrees = Vector3(0.0, 0.0, 90.0)
	foot_rod.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pivot.add_child(foot_rod)

	var small_cap_mesh := SphereMesh.new()
	small_cap_mesh.radius = 0.072
	small_cap_mesh.height = 0.144
	small_cap_mesh.radial_segments = 10
	small_cap_mesh.rings = 6
	for side in [-1.0, 1.0]:
		var sc := MeshInstance3D.new()
		sc.mesh = small_cap_mesh
		sc.material_override = _mat_bronze
		sc.position = Vector3(side * (half_w + 0.12), bottom_y, 0.0)
		sc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pivot.add_child(sc)

	# 底边 5 枚短暗金垂穗（极轻量装饰，增强明代战旗剪影）
	var tassel_mesh := BoxMesh.new()
	tassel_mesh.size = Vector3(0.08, 0.24, 0.04)
	for i in range(5):
		var frac := (float(i) / 4.0) * 2.0 - 1.0
		var ts := MeshInstance3D.new()
		ts.mesh = tassel_mesh
		ts.material_override = _mat_tassel
		ts.position = Vector3(frac * (half_w - 0.55), bottom_y - 0.16, 0.0)
		ts.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pivot.add_child(ts)

	return {"root": root, "pivot": pivot, "mat": mat}


func _build_left_banner() -> void:
	_left_vp = _create_banner_viewport("LeftBannerViewport")

	var bg := _BannerBackdropControl.new()
	bg.name = "LeftBackdrop"
	bg.accent_crimson = false
	bg.show_emblem = true
	bg.divider_y_ratio = -1.0
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_left_vp.add_child(bg)
	_left_bg = bg

	# 左旗保留纯古风锦缎与回纹镶边（汤和血量与防线血量已回归屏幕左上角常驻 HUD）
	_tanghe_icons_box = null
	_tanghe_hp_label = null
	_defense_icons_box = null
	_defense_hp_label = null

	var built := _build_banner_assembly("LeftWallBanner", LEFT_BANNER_POS, _left_vp)
	_left_root = built["root"] as Node3D
	_left_pivot = built["pivot"] as Node3D
	_left_mat = built["mat"] as StandardMaterial3D


func _build_right_banner() -> void:
	_right_vp = _create_banner_viewport("RightBannerViewport")

	var bg := _BannerBackdropControl.new()
	bg.name = "RightBackdrop"
	bg.accent_crimson = true
	bg.divider_y_ratio = 0.67
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_right_vp.add_child(bg)
	_right_bg = bg

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 32)
	margin.add_theme_constant_override("margin_right", 32)
	margin.add_theme_constant_override("margin_top", 26)
	margin.add_theme_constant_override("margin_bottom", 26)
	bg.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 8)
	margin.add_child(vbox)

	# ─── 上区（第一行主视觉）：大号「坚守倒计时」+ 超大粗体暖金 03:00 ───
	var timer_box := VBoxContainer.new()
	timer_box.alignment = BoxContainer.ALIGNMENT_CENTER
	timer_box.add_theme_constant_override("separation", -4)
	vbox.add_child(timer_box)

	_timer_title_label = _make_banner_label("坚 守 倒 计 时", 38, Color(0.98, 0.88, 0.64), 6)
	_timer_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timer_box.add_child(_timer_title_label)

	_timer_value_label = _make_banner_label("03:00", 118, Color(1.0, 0.90, 0.46), 10)
	_timer_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timer_box.add_child(_timer_value_label)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 14)
	vbox.add_child(spacer)

	# ─── 下区（第二行）：水流波纹图标 + 水流推进 / 预警 ───
	var cur_row := HBoxContainer.new()
	cur_row.alignment = BoxContainer.ALIGNMENT_CENTER
	cur_row.add_theme_constant_override("separation", 14)
	vbox.add_child(cur_row)

	_current_icon = _make_icon_rect(_tex_current_wave, Vector2(46, 46))
	cur_row.add_child(_current_icon)

	_current_label = _make_banner_label("水流推进 16.0s", 42, Color(0.66, 0.94, 1.0), 7)
	_current_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cur_row.add_child(_current_label)

	var built := _build_banner_assembly("RightWallBanner", RIGHT_BANNER_POS, _right_vp)
	_right_root = built["root"] as Node3D
	_right_pivot = built["pivot"] as Node3D
	_right_mat = built["mat"] as StandardMaterial3D


func _make_banner_label(txt: String, font_sz: int, col: Color, outline_px: int = 7) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", font_sz)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0.03, 0.03, 0.05, 0.96))
	l.add_theme_constant_override("outline_size", outline_px)
	l.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.78))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 3)
	return l


func _make_icon_rect(tex: Texture2D, sz: Vector2) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = tex
	tr.custom_minimum_size = sz
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr


func _rebuild_icon_bar(box: HBoxContainer, current_val: int, max_val: int, full_tex: Texture2D, empty_tex: Texture2D, icon_sz: Vector2) -> void:
	if box == null:
		return
	var target_cnt := maxi(max_val, 0)
	while box.get_child_count() > target_cnt:
		var last := box.get_child(box.get_child_count() - 1)
		box.remove_child(last)
		last.queue_free()
	while box.get_child_count() < target_cnt:
		box.add_child(_make_icon_rect(empty_tex, icon_sz))
	for i in range(target_cnt):
		var tr := box.get_child(i) as TextureRect
		if tr:
			tr.texture = full_tex if i < current_val else empty_tex


func _request_left_refresh() -> void:
	if _left_bg != null and is_instance_valid(_left_bg):
		_left_bg.queue_redraw()
	if _left_vp != null and is_instance_valid(_left_vp):
		_left_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func _request_right_refresh() -> void:
	if _right_bg != null and is_instance_valid(_right_bg):
		_right_bg.queue_redraw()
	if _right_vp != null and is_instance_valid(_right_vp):
		_right_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func _refresh_all_viewports() -> void:
	_request_left_refresh()
	_request_right_refresh()


func _trigger_left_damage_fx(amplitude: float = 0.075) -> void:
	_left_shake_dur = 0.26
	_left_shake_time = _left_shake_dur
	_left_shake_amp = amplitude

	if _left_flash_tween and _left_flash_tween.is_valid():
		_left_flash_tween.kill()
	if _left_bg != null:
		_left_bg.border_flash_color = Color(1.0, 0.22, 0.16, 0.92)
		_request_left_refresh()
	if _left_mat != null:
		_left_mat.albedo_color = Color(1.18, 0.74, 0.70, 1.0)

	_left_flash_tween = create_tween()
	if _left_mat != null:
		_left_flash_tween.tween_property(_left_mat, "albedo_color", BASE_BANNER_ALBEDO, 0.30).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	else:
		_left_flash_tween.tween_interval(0.30)
	_left_flash_tween.tween_callback(func() -> void:
		if is_instance_valid(_left_bg):
			_left_bg.border_flash_color = Color(0.0, 0.0, 0.0, 0.0)
			_request_left_refresh()
	)


func _trigger_left_heal_fx() -> void:
	if _left_flash_tween and _left_flash_tween.is_valid():
		_left_flash_tween.kill()
	if _left_bg != null:
		_left_bg.border_flash_color = Color(0.48, 1.0, 0.64, 0.88)
		_request_left_refresh()
	if _left_mat != null:
		_left_mat.albedo_color = Color(0.92, 1.15, 0.92, 1.0)

	_left_flash_tween = create_tween()
	if _left_mat != null:
		_left_flash_tween.tween_property(_left_mat, "albedo_color", BASE_BANNER_ALBEDO, 0.34).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	else:
		_left_flash_tween.tween_interval(0.34)
	_left_flash_tween.tween_callback(func() -> void:
		if is_instance_valid(_left_bg):
			_left_bg.border_flash_color = Color(0.0, 0.0, 0.0, 0.0)
			_request_left_refresh()
	)


func _trigger_right_urgent_pulse(strong: bool) -> void:
	if _right_pivot == null or not is_instance_valid(_right_pivot):
		return
	if _right_pulse_tween and _right_pulse_tween.is_valid():
		_right_pulse_tween.kill()
	var peak := 1.045 if strong else 1.028
	_right_pivot.scale = Vector3.ONE
	_right_pulse_tween = create_tween().set_parallel(true)
	_right_pulse_tween.tween_property(_right_pivot, "scale", Vector3(peak, peak, 1.0), 0.09).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if _right_mat != null:
		_right_mat.albedo_color = Color(1.12, 0.88, 0.84, 1.0) if strong else Color(1.06, 0.93, 0.88, 1.0)
		_right_pulse_tween.tween_property(_right_mat, "albedo_color", BASE_BANNER_ALBEDO, 0.24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_right_pulse_tween.chain().tween_property(_right_pivot, "scale", Vector3.ONE, 0.20).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


# ─── 公共接口 ───

func update_tanghe_hp(hp: int, max_hp: int) -> void:
	_last_tanghe_hp = hp
	_last_tanghe_max = max_hp


func update_defense_hp(hp: int, max_hp: int) -> void:
	_last_defense_hp = hp
	_last_defense_max = max_hp


func update_countdown(remaining_sec: float, current_remaining_sec: float, current_warning: bool, current_enabled: bool = true) -> void:
	var dirty := false
	var secs := maxi(int(ceil(remaining_sec)), 0)
	var urgent_tier := 0
	if secs <= 10 and secs > 0:
		urgent_tier = 2
	elif secs <= 30 and secs > 0:
		urgent_tier = 1

	if secs != _last_countdown_secs or urgent_tier != _last_countdown_urgent_tier:
		dirty = true
		if _timer_value_label:
			var mm := secs / 60
			var ss := secs % 60
			_timer_value_label.text = "%02d:%02d" % [mm, ss]
			if urgent_tier == 2:
				_timer_value_label.add_theme_color_override("font_color", Color(1.0, 0.28, 0.20))
			elif urgent_tier == 1:
				_timer_value_label.add_theme_color_override("font_color", Color(1.0, 0.48, 0.22))
			else:
				_timer_value_label.add_theme_color_override("font_color", Color(1.0, 0.90, 0.46))

		if _last_countdown_secs > 0 and secs < _last_countdown_secs and secs <= 30 and secs > 0:
			_trigger_right_urgent_pulse(secs <= 10)

		_last_countdown_secs = secs
		_last_countdown_urgent_tier = urgent_tier

	var cur_mode := 0
	var cur_txt := ""
	if not current_enabled:
		cur_mode = 0
		cur_txt = "水流：已暂停"
	elif current_warning:
		cur_mode = 2
		var rem_w := maxf(current_remaining_sec, 0.0)
		cur_txt = "⚠ 水流将至 %.1fs" % (floor(rem_w * 2.0 + 0.5) * 0.5)
	else:
		cur_mode = 1
		cur_txt = "水流推进 %ds" % maxi(int(ceil(current_remaining_sec)), 0)

	if cur_txt != _last_current_text or cur_mode != _last_current_mode:
		dirty = true
		if _current_label:
			_current_label.text = cur_txt
			if cur_mode == 0:
				_current_label.add_theme_color_override("font_color", Color(0.72, 0.78, 0.84))
			elif cur_mode == 2:
				_current_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.28))
			else:
				_current_label.add_theme_color_override("font_color", Color(0.66, 0.94, 1.0))
		if _current_icon:
			if cur_mode == 0:
				_current_icon.modulate = Color(0.65, 0.72, 0.78, 0.70)
			elif cur_mode == 2:
				_current_icon.modulate = Color(1.0, 0.88, 0.34, 1.0)
			else:
				_current_icon.modulate = Color(1.0, 1.0, 1.0, 1.0)
		_last_current_text = cur_txt
		_last_current_mode = cur_mode

	if dirty:
		_request_right_refresh()


func reset_visual_state() -> void:
	_last_tanghe_hp = -1
	_last_tanghe_max = -1
	_last_defense_hp = -1
	_last_defense_max = -1
	_last_countdown_secs = -1
	_last_countdown_urgent_tier = -1
	_last_current_text = ""
	_last_current_mode = -1

	_left_shake_time = 0.0
	_left_shake_dur = 0.0
	if _left_flash_tween and _left_flash_tween.is_valid():
		_left_flash_tween.kill()
	if _right_pulse_tween and _right_pulse_tween.is_valid():
		_right_pulse_tween.kill()

	if _left_bg != null:
		_left_bg.border_flash_color = Color(0.0, 0.0, 0.0, 0.0)
	if _left_mat != null:
		_left_mat.albedo_color = BASE_BANNER_ALBEDO
	if _right_mat != null:
		_right_mat.albedo_color = BASE_BANNER_ALBEDO
	if _left_root != null:
		_left_root.position = LEFT_BANNER_POS
	if _right_root != null:
		_right_root.position = RIGHT_BANNER_POS
	if _right_pivot != null:
		_right_pivot.scale = Vector3.ONE

	_refresh_all_viewports()


func set_banners_visible(vis: bool) -> void:
	visible = vis
	if _left_root != null:
		_left_root.visible = vis
	if _right_root != null:
		_right_root.visible = vis
	if vis:
		_refresh_all_viewports()


func _process(delta: float) -> void:
	# 初始前 2 帧补刷一次，确保容器完成初次排版后贴图 100% 居中锐利
	if _initial_refresh_frames > 0:
		_initial_refresh_frames -= 1
		_refresh_all_viewports()

	if not visible:
		return
	if get_tree() != null and get_tree().paused:
		return

	_wind_time += delta

	# 克制微风轻摆：严格控制在 ±1.2° 以内，绝不晃眼影响阅读
	var left_sway_deg := sin(_wind_time * 1.12) * 0.98 + sin(_wind_time * 2.05 + 0.4) * 0.18
	var right_sway_deg := sin(_wind_time * 1.06 + 1.42) * 0.98 + sin(_wind_time * 1.92 + 1.1) * 0.18
	left_sway_deg = clampf(left_sway_deg, -WIND_MAX_DEG, WIND_MAX_DEG)
	right_sway_deg = clampf(right_sway_deg, -WIND_MAX_DEG, WIND_MAX_DEG)

	var shake_x := 0.0
	var shake_rot_z := 0.0
	if _left_shake_time > 0.0:
		_left_shake_time = maxf(_left_shake_time - delta, 0.0)
		var decay := (_left_shake_time / maxf(_left_shake_dur, 0.001))
		var osc := sin((_left_shake_dur - _left_shake_time) * 58.0)
		shake_x = osc * _left_shake_amp * decay
		shake_rot_z = osc * 1.8 * decay

	if _left_root != null:
		_left_root.position = LEFT_BANNER_POS + Vector3(shake_x, 0.0, 0.0)
	if _left_pivot != null:
		_left_pivot.rotation_degrees = Vector3(left_sway_deg, 0.0, shake_rot_z)
	if _right_pivot != null:
		_right_pivot.rotation_degrees = Vector3(right_sway_deg, 0.0, 0.0)
