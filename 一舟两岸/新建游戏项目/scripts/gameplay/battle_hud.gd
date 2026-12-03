class_name BattleHUD
extends CanvasLayer
## 《一舟两岸》完整对局 HUD（古风深墨暗金 9-patch + 像素图标 + 卷轴结算 + 北城墙战旗融合版）
## 显示：
## - 默认融合至北城墙左右双面 3D 战旗（WallBannerHUD）：汤和血量、防线耐久、坚守倒计时与水流推进
## - 保留原有左上角/顶部中央 2D 面板隐藏以便一键回滚（use_wall_banner_hud = false）
## - 屏幕中上告警条（红/金双态古风 9-patch 横幅）与受击边缘暗角
## - ESC 暂停设置面板（含相机实时调参与双人操作说明）
## - 胜利 / 失败卷轴结算面板与三态古风按钮

@export var use_wall_banner_hud: bool = true

signal restart_requested()
signal tanghe_god_mode_toggled(enabled: bool)
signal debug_spawn_small_boat_requested()
signal debug_spawn_big_ship_requested()
signal debug_spawn_one_hp_big_ship_requested()
signal camera_settings_changed(pitch_deg: float, fov_deg: float, dist: float, target_z: float)
signal camera_settings_reset_requested()
signal open_tutorial_requested()

const TEX_PANEL_DARK_GOLD := "res://assets/ui/hud/panel_dark_gold_9patch.png"
const TEX_PANEL_ALERT_RED := "res://assets/ui/hud/panel_alert_red_9patch.png"
const TEX_PANEL_ALERT_GOLD := "res://assets/ui/hud/panel_alert_gold_9patch.png"
const TEX_PANEL_SCROLL := "res://assets/ui/hud/panel_scroll_result_9patch.png"

const TEX_BTN_NORMAL := "res://assets/ui/hud/btn_normal.png"
const TEX_BTN_HOVER := "res://assets/ui/hud/btn_hover.png"
const TEX_BTN_PRESSED := "res://assets/ui/hud/btn_pressed.png"

const TEX_HEART_FULL := "res://assets/ui/hud/icon_heart_full.png"
const TEX_HEART_EMPTY := "res://assets/ui/hud/icon_heart_empty.png"
const TEX_SHIELD_FULL := "res://assets/ui/hud/icon_shield_full.png"
const TEX_SHIELD_EMPTY := "res://assets/ui/hud/icon_shield_empty.png"
const TEX_GATE_OPEN := "res://assets/ui/hud/icon_gate_open.png"
const TEX_GATE_CLOSED := "res://assets/ui/hud/icon_gate_closed.png"
const TEX_GATE_BROKEN := "res://assets/ui/hud/icon_gate_broken.png"
const TEX_CURRENT_WAVE := "res://assets/ui/hud/icon_current_wave.png"

var _tex_heart_full: Texture2D = null
var _tex_heart_empty: Texture2D = null
var _tex_shield_full: Texture2D = null
var _tex_shield_empty: Texture2D = null
var _tex_gate_open: Texture2D = null
var _tex_gate_closed: Texture2D = null
var _tex_gate_broken: Texture2D = null
var _tex_current_wave: Texture2D = null

const ALERT_BASE_TOP: float = 18.0
const ALERT_HEIGHT: float = 44.0
const ALERT_SLIDE_OFFSET: float = 14.0
const ALERT_FADE_IN_SEC: float = 0.22
const ALERT_FADE_OUT_SEC: float = 0.25
const TL_PANEL_BASE_LEFT: float = 18.0
const TL_PANEL_BASE_RIGHT: float = 338.0

var _style_alert_red: StyleBox = null
var _style_alert_gold: StyleBox = null

var _hurt_vignette: ColorRect = null
var _hurt_vignette_mat: ShaderMaterial = null
var _vignette_tween: Tween = null

var _tl_panel: PanelContainer = null
var _tc_panel: PanelContainer = null
var _tl_shake_tween: Tween = null
var _last_tanghe_hp: int = -1
var _last_defense_hp: int = -1

var _wall_banner_hud: Node3D = null
var _cached_tanghe_hp: int = 5
var _cached_tanghe_max: int = 5
var _cached_defense_hp: int = 3
var _cached_defense_max: int = 3
var _cached_has_countdown: bool = false
var _cached_remaining_sec: float = 180.0
var _cached_current_remaining_sec: float = 16.0
var _cached_current_warning: bool = false
var _cached_current_enabled: bool = true
var _last_p2_hint: String = ""

var _timer_label: Label = null
var _timer_pulse_tween: Tween = null
var _last_countdown_whole_sec: int = -1
var _current_icon: TextureRect = null
var _current_label: Label = null
var _tanghe_icons_box: HBoxContainer = null
var _tanghe_hp_label: Label = null
var _defense_icons_box: HBoxContainer = null
var _defense_hp_label: Label = null
var _alert_panel: PanelContainer = null
var _alert_label: Label = null
var _alert_timer: float = 0.0
var _alert_tween: Tween = null
var _alert_fading_out: bool = false

var _result_overlay: ColorRect = null
var _result_title: Label = null
var _result_desc: Label = null
var _restart_btn: Button = null


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_textures()
	_build_ui()
	_build_pause_settings_overlay()


func _load_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


func _load_textures() -> void:
	_tex_heart_full = _load_tex(TEX_HEART_FULL)
	_tex_heart_empty = _load_tex(TEX_HEART_EMPTY)
	_tex_shield_full = _load_tex(TEX_SHIELD_FULL)
	_tex_shield_empty = _load_tex(TEX_SHIELD_EMPTY)
	_tex_gate_open = _load_tex(TEX_GATE_OPEN)
	_tex_gate_closed = _load_tex(TEX_GATE_CLOSED)
	_tex_gate_broken = _load_tex(TEX_GATE_BROKEN)
	_tex_current_wave = _load_tex(TEX_CURRENT_WAVE)

	_style_alert_red = _make_9patch_style(
		TEX_PANEL_ALERT_RED, 14, 18, 8,
		Color(0.32, 0.08, 0.06, 0.90), Color(1.0, 0.45, 0.25, 0.92)
	)
	_style_alert_gold = _make_9patch_style(
		TEX_PANEL_ALERT_GOLD, 14, 18, 8,
		Color(0.24, 0.18, 0.07, 0.90), Color(0.95, 0.78, 0.34, 0.92)
	)


func _build_ui() -> void:
	var root := Control.new()
	root.name = "HUDRoot"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# ─── 最底层：全屏边缘柔和暗红受击暗角（Hurt Vignette，默认隐藏、完全穿透鼠标） ───
	_build_hurt_vignette(root)

	# ─── 左上角：汤和血量心形 & 居民区防线盾牌 ───
	var tl_panel := _make_dark_panel()
	_tl_panel = tl_panel
	tl_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	tl_panel.offset_left = TL_PANEL_BASE_LEFT
	tl_panel.offset_top = 14
	tl_panel.offset_right = TL_PANEL_BASE_RIGHT
	tl_panel.offset_bottom = 108
	root.add_child(tl_panel)

	var tl_box := VBoxContainer.new()
	tl_box.alignment = BoxContainer.ALIGNMENT_CENTER
	tl_box.add_theme_constant_override("separation", 8)
	tl_panel.add_child(tl_box)

	var hp_row := HBoxContainer.new()
	hp_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	hp_row.add_theme_constant_override("separation", 6)
	tl_box.add_child(hp_row)

	var hp_title := _make_label("汤和", 16, Color(0.98, 0.88, 0.68))
	hp_title.custom_minimum_size = Vector2(44, 0)
	hp_row.add_child(hp_title)

	_tanghe_icons_box = HBoxContainer.new()
	_tanghe_icons_box.add_theme_constant_override("separation", 4)
	hp_row.add_child(_tanghe_icons_box)

	_tanghe_hp_label = _make_label("5/5", 15, Color(1.0, 0.62, 0.54))
	hp_row.add_child(_tanghe_hp_label)

	var def_row := HBoxContainer.new()
	def_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	def_row.add_theme_constant_override("separation", 6)
	tl_box.add_child(def_row)

	var def_title := _make_label("防线", 16, Color(0.76, 0.92, 0.98))
	def_title.custom_minimum_size = Vector2(44, 0)
	def_row.add_child(def_title)

	_defense_icons_box = HBoxContainer.new()
	_defense_icons_box.add_theme_constant_override("separation", 5)
	def_row.add_child(_defense_icons_box)

	_defense_hp_label = _make_label("3/3", 15, Color(0.55, 0.90, 1.0))
	def_row.add_child(_defense_hp_label)

	# ─── 顶部中央：坚守倒计时 & 水流周期（保留完整节点，供 use_wall_banner_hud = false 一键回滚） ───
	var tc_panel := _make_dark_panel()
	_tc_panel = tc_panel
	tc_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	tc_panel.offset_left = -168
	tc_panel.offset_top = 12
	tc_panel.offset_right = 168
	tc_panel.offset_bottom = 98
	root.add_child(tc_panel)

	var tc_box := VBoxContainer.new()
	tc_box.alignment = BoxContainer.ALIGNMENT_CENTER
	tc_box.add_theme_constant_override("separation", 4)
	tc_panel.add_child(tc_box)

	_timer_label = _make_label("坚守倒计时 03:00", 23, Color(1.0, 0.91, 0.58))
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tc_box.add_child(_timer_label)

	var cur_row := HBoxContainer.new()
	cur_row.alignment = BoxContainer.ALIGNMENT_CENTER
	cur_row.add_theme_constant_override("separation", 6)
	tc_box.add_child(cur_row)

	_current_icon = _make_icon_rect(_tex_current_wave, Vector2(18, 18))
	cur_row.add_child(_current_icon)

	_current_label = _make_label("单向水流推进：16.0s", 14, Color(0.68, 0.92, 1.0))
	_current_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cur_row.add_child(_current_label)

	# ─── 中上动态告警横幅 ───
	_alert_panel = PanelContainer.new()
	_alert_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_alert_panel.add_theme_stylebox_override("panel", _style_alert_gold)
	_alert_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_alert_panel.offset_left = -290
	_alert_panel.offset_top = ALERT_BASE_TOP
	_alert_panel.offset_right = 290
	_alert_panel.offset_bottom = ALERT_BASE_TOP + ALERT_HEIGHT
	_alert_panel.visible = false
	root.add_child(_alert_panel)

	_alert_label = _make_label("", 17, Color(1.0, 0.94, 0.78))
	_alert_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_alert_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_alert_panel.add_child(_alert_label)

	# ─── 胜利/失败古风卷轴结算面板 ───
	_result_overlay = ColorRect.new()
	_result_overlay.name = "ResultOverlay"
	_result_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_overlay.color = Color(0.03, 0.03, 0.05, 0.74)
	_result_overlay.visible = false
	root.add_child(_result_overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_overlay.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(520, 290)
	card.add_theme_stylebox_override("panel", _make_9patch_style(
		TEX_PANEL_SCROLL, 24, 34, 24,
		Color(0.10, 0.09, 0.08, 0.96), Color(0.92, 0.76, 0.36, 0.95)
	))
	center.add_child(card)

	var card_box := VBoxContainer.new()
	card_box.alignment = BoxContainer.ALIGNMENT_CENTER
	card_box.add_theme_constant_override("separation", 18)
	card.add_child(card_box)

	_result_title = _make_label("守城大捷！", 34, Color(1.0, 0.88, 0.42))
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card_box.add_child(_result_title)

	_result_desc = _make_label("援军已至，永昌堡固若金汤。", 17, Color(0.94, 0.91, 0.84))
	_result_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card_box.add_child(_result_desc)

	_restart_btn = _make_styled_button("再来一局", Vector2(200, 50), 20)
	_restart_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_restart_btn.pressed.connect(func() -> void:
		restart_requested.emit()
	)
	card_box.add_child(_restart_btn)

	# 默认初始化血量与防线图标，并按 use_wall_banner_hud 切换旧面板显隐
	update_tanghe_hp(5, 5)
	update_defense_hp(3, 3)
	_apply_wall_banner_mode()


func bind_wall_banner_hud(banner: Node3D) -> void:
	_wall_banner_hud = banner
	_apply_wall_banner_mode()
	if _wall_banner_hud != null and is_instance_valid(_wall_banner_hud):
		if _wall_banner_hud.has_method("reset_visual_state"):
			_wall_banner_hud.call("reset_visual_state")
		if _wall_banner_hud.has_method("update_tanghe_hp"):
			_wall_banner_hud.call("update_tanghe_hp", _cached_tanghe_hp, _cached_tanghe_max)
		if _wall_banner_hud.has_method("update_defense_hp"):
			_wall_banner_hud.call("update_defense_hp", _cached_defense_hp, _cached_defense_max)
		if _cached_has_countdown and _wall_banner_hud.has_method("update_countdown"):
			_wall_banner_hud.call(
				"update_countdown",
				_cached_remaining_sec,
				_cached_current_remaining_sec,
				_cached_current_warning,
				_cached_current_enabled
			)


func set_use_wall_banner_hud(enabled: bool) -> void:
	use_wall_banner_hud = enabled
	_apply_wall_banner_mode()


func _apply_wall_banner_mode() -> void:
	var show_legacy := not use_wall_banner_hud
	# 汤和血量与防线血量面板常驻显示于屏幕左上角（左战旗仅保留纯战旗外观）
	if _tl_panel != null and is_instance_valid(_tl_panel):
		_tl_panel.visible = true
	if _tc_panel != null and is_instance_valid(_tc_panel):
		_tc_panel.visible = show_legacy
	if _wall_banner_hud != null and is_instance_valid(_wall_banner_hud) and _wall_banner_hud.has_method("set_banners_visible"):
		_wall_banner_hud.call("set_banners_visible", use_wall_banner_hud)


func _make_9patch_style(
	tex_path: String,
	tex_margin: int,
	content_h: int,
	content_v: int,
	fallback_bg: Color,
	fallback_border: Color
) -> StyleBox:
	var tex := _load_tex(tex_path)
	if tex != null:
		var sbt := StyleBoxTexture.new()
		sbt.texture = tex
		sbt.texture_margin_left = float(tex_margin)
		sbt.texture_margin_right = float(tex_margin)
		sbt.texture_margin_top = float(tex_margin)
		sbt.texture_margin_bottom = float(tex_margin)
		sbt.content_margin_left = float(content_h)
		sbt.content_margin_right = float(content_h)
		sbt.content_margin_top = float(content_v)
		sbt.content_margin_bottom = float(content_v)
		sbt.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
		sbt.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_STRETCH
		return sbt
	var sb := StyleBoxFlat.new()
	sb.bg_color = fallback_bg
	sb.border_color = fallback_border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = float(content_h)
	sb.content_margin_right = float(content_h)
	sb.content_margin_top = float(content_v)
	sb.content_margin_bottom = float(content_v)
	return sb


func _make_dark_panel() -> PanelContainer:
	var pc := PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	pc.add_theme_stylebox_override("panel", _make_9patch_style(
		TEX_PANEL_DARK_GOLD, 14, 16, 8,
		Color(0.06, 0.08, 0.11, 0.84), Color(0.72, 0.62, 0.38, 0.72)
	))
	return pc


func _make_styled_button(txt: String, min_sz: Vector2, font_sz: int) -> Button:
	var b := Button.new()
	b.text = txt
	b.custom_minimum_size = min_sz
	b.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	b.add_theme_font_size_override("font_size", font_sz)
	b.add_theme_color_override("font_color", Color(1.0, 0.94, 0.78))
	b.add_theme_color_override("font_hover_color", Color(1.0, 0.98, 0.88))
	b.add_theme_color_override("font_pressed_color", Color(0.95, 0.82, 0.48))
	b.add_theme_stylebox_override("normal", _make_9patch_style(
		TEX_BTN_NORMAL, 12, 18, 8, Color(0.14, 0.12, 0.10, 0.92), Color(0.78, 0.64, 0.34, 0.90)
	))
	b.add_theme_stylebox_override("hover", _make_9patch_style(
		TEX_BTN_HOVER, 12, 18, 8, Color(0.22, 0.18, 0.12, 0.95), Color(0.98, 0.84, 0.46, 0.96)
	))
	b.add_theme_stylebox_override("pressed", _make_9patch_style(
		TEX_BTN_PRESSED, 12, 18, 8, Color(0.10, 0.08, 0.07, 0.96), Color(0.84, 0.66, 0.30, 0.96)
	))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return b


func _make_icon_rect(tex: Texture2D, sz: Vector2) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = tex
	tr.custom_minimum_size = sz
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr


func _make_label(txt: String, font_sz: int, col: Color) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", font_sz)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.65))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	return l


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


func _build_hurt_vignette(root: Control) -> void:
	_hurt_vignette = ColorRect.new()
	_hurt_vignette.name = "HurtVignette"
	_hurt_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hurt_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hurt_vignette.color = Color.WHITE
	_hurt_vignette.visible = false

	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
uniform vec4 vignette_color : source_color = vec4(0.88, 0.12, 0.10, 0.42);
uniform float intensity : hint_range(0.0, 1.0) = 0.0;
uniform float inner_radius : hint_range(0.1, 0.9) = 0.46;
uniform float outer_radius : hint_range(0.4, 1.4) = 0.96;

void fragment() {
	vec2 d = (UV - vec2(0.5)) * vec2(1.18, 1.0);
	float dist = length(d) * 1.41421356;
	float edge = smoothstep(inner_radius, outer_radius, dist);
	float alpha = edge * edge * vignette_color.a * intensity;
	COLOR = vec4(vignette_color.rgb, alpha);
}
"""
	_hurt_vignette_mat = ShaderMaterial.new()
	_hurt_vignette_mat.shader = sh
	_hurt_vignette_mat.set_shader_parameter("vignette_color", Color(0.88, 0.12, 0.10, 0.42))
	_hurt_vignette_mat.set_shader_parameter("intensity", 0.0)
	_hurt_vignette.material = _hurt_vignette_mat
	root.add_child(_hurt_vignette)


func flash_damage_vignette(col: Color = Color(0.88, 0.12, 0.10, 0.42), duration: float = 0.32) -> void:
	## 全屏边缘柔和暗红受击暗角：一闪即退，绝不糊屏
	if _hurt_vignette == null or _hurt_vignette_mat == null:
		return
	if _vignette_tween and _vignette_tween.is_valid():
		_vignette_tween.kill()
	var dur := maxf(duration, 0.12)
	var rise_t := clampf(dur * 0.22, 0.03, 0.09)
	var fade_t := maxf(dur - rise_t, 0.08)

	_hurt_vignette_mat.set_shader_parameter("vignette_color", col)
	_hurt_vignette_mat.set_shader_parameter("intensity", 0.35)
	_hurt_vignette.visible = true

	_vignette_tween = create_tween()
	_vignette_tween.tween_method(func(v: float) -> void:
		if is_instance_valid(_hurt_vignette_mat):
			_hurt_vignette_mat.set_shader_parameter("intensity", v)
	, 0.35, 1.0, rise_t).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_vignette_tween.tween_method(func(v: float) -> void:
		if is_instance_valid(_hurt_vignette_mat):
			_hurt_vignette_mat.set_shader_parameter("intensity", v)
	, 1.0, 0.0, fade_t).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_vignette_tween.tween_callback(func() -> void:
		if is_instance_valid(_hurt_vignette):
			_hurt_vignette.visible = false
	)


func _shake_tl_panel(amplitude: float = 6.0) -> void:
	if _tl_panel == null or not is_instance_valid(_tl_panel):
		return
	if _tl_shake_tween and _tl_shake_tween.is_valid():
		_tl_shake_tween.kill()
	_tl_panel.offset_left = TL_PANEL_BASE_LEFT
	_tl_panel.offset_right = TL_PANEL_BASE_RIGHT

	var offsets: Array[float] = [-amplitude, amplitude * 0.78, -amplitude * 0.50, amplitude * 0.28, 0.0]
	var step_t := 0.044
	var prev_dx := 0.0
	_tl_shake_tween = create_tween()
	for dx in offsets:
		_tl_shake_tween.tween_method(func(val: float) -> void:
			if is_instance_valid(_tl_panel):
				_tl_panel.offset_left = TL_PANEL_BASE_LEFT + val
				_tl_panel.offset_right = TL_PANEL_BASE_RIGHT + val
		, prev_dx, dx, step_t).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		prev_dx = dx
	_tl_shake_tween.tween_callback(func() -> void:
		if is_instance_valid(_tl_panel):
			_tl_panel.offset_left = TL_PANEL_BASE_LEFT
			_tl_panel.offset_right = TL_PANEL_BASE_RIGHT
	)


func _prepare_icon_fx_tween(tr: TextureRect) -> void:
	if tr.has_meta("_fx_tween"):
		var old_tw: Variant = tr.get_meta("_fx_tween")
		if old_tw is Tween and (old_tw as Tween).is_valid():
			(old_tw as Tween).kill()
	var sz := tr.size if tr.size.length_squared() > 1.0 else tr.custom_minimum_size
	tr.pivot_offset = sz * 0.5


func _animate_icon_damage(tr: TextureRect) -> void:
	if tr == null or not is_instance_valid(tr):
		return
	_prepare_icon_fx_tween(tr)
	tr.scale = Vector2(1.32, 1.32)
	tr.modulate = Color(1.85, 0.24, 0.20, 1.0)
	var tw := tr.create_tween().set_parallel(true)
	tw.tween_property(tr, "scale", Vector2.ONE, 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(tr, "modulate", Color.WHITE, 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tr.set_meta("_fx_tween", tw)


func _animate_icon_heal(tr: TextureRect) -> void:
	if tr == null or not is_instance_valid(tr):
		return
	_prepare_icon_fx_tween(tr)
	tr.scale = Vector2.ONE
	tr.modulate = Color(0.52, 1.48, 0.88, 1.0)
	var tw := tr.create_tween()
	tw.set_parallel(true)
	tw.tween_property(tr, "scale", Vector2(1.42, 1.42), 0.11).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(tr, "modulate", Color(1.22, 1.16, 0.56, 1.0), 0.11).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.chain().set_parallel(true)
	tw.tween_property(tr, "scale", Vector2.ONE, 0.20).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(tr, "modulate", Color.WHITE, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tr.set_meta("_fx_tween", tw)


func _pulse_timer_label() -> void:
	if _timer_label == null or not is_instance_valid(_timer_label):
		return
	if _timer_pulse_tween and _timer_pulse_tween.is_valid():
		_timer_pulse_tween.kill()
	if _timer_label.size.length_squared() > 1.0:
		_timer_label.pivot_offset = _timer_label.size * 0.5
	_timer_label.scale = Vector2.ONE
	_timer_pulse_tween = _timer_label.create_tween()
	_timer_pulse_tween.tween_property(_timer_label, "scale", Vector2(1.12, 1.12), 0.09).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_timer_pulse_tween.tween_property(_timer_label, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


# ─── 外部状态更新接口（100% 保持原签名兼容） ───

func update_countdown(remaining_sec: float, current_remaining_sec: float, current_warning: bool, current_enabled: bool = true) -> void:
	_cached_has_countdown = true
	_cached_remaining_sec = remaining_sec
	_cached_current_remaining_sec = current_remaining_sec
	_cached_current_warning = current_warning
	_cached_current_enabled = current_enabled

	if _timer_label:
		var secs := maxi(int(ceil(remaining_sec)), 0)
		if secs != _last_countdown_whole_sec:
			var mm := secs / 60
			var ss := secs % 60
			_timer_label.text = "坚守倒计时 %02d:%02d" % [mm, ss]

			if secs <= 30 and secs > 0:
				var urgent_col := Color(1.0, 0.34, 0.24) if secs <= 10 else Color(1.0, 0.54, 0.26)
				_timer_label.add_theme_color_override("font_color", urgent_col)
				if _last_countdown_whole_sec > 0 and secs < _last_countdown_whole_sec:
					var should_pulse := (secs <= 10) or (secs % 5 == 0)
					if should_pulse:
						_pulse_timer_label()
						var am := get_node_or_null("/root/AudioManager")
						if am and am.has_method("play_sfx"):
							am.call("play_sfx", "countdown_drum", -6.0)
			else:
				_timer_label.add_theme_color_override("font_color", Color(1.0, 0.91, 0.58))
			_last_countdown_whole_sec = secs
	if _current_label and _tc_panel != null and _tc_panel.visible:
		if not current_enabled:
			if _current_label.text != "单向水流：已暂停":
				_current_label.text = "单向水流：已暂停"
				_current_label.add_theme_color_override("font_color", Color(0.72, 0.78, 0.84))
				if _current_icon:
					_current_icon.modulate = Color(0.65, 0.72, 0.78, 0.7)
		elif current_warning:
			var warn_txt := "⚠ 水流即将下推 %.1fs" % maxf(current_remaining_sec, 0.0)
			if _current_label.text != warn_txt:
				_current_label.text = warn_txt
				_current_label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.28))
				if _current_icon:
					_current_icon.modulate = Color(1.0, 0.86, 0.36, 1.0)
		else:
			var norm_txt := "单向水流推进：%.1fs" % maxf(current_remaining_sec, 0.0)
			if _current_label.text != norm_txt:
				_current_label.text = norm_txt
				_current_label.add_theme_color_override("font_color", Color(0.68, 0.92, 1.0))
				if _current_icon:
					_current_icon.modulate = Color(1.0, 1.0, 1.0, 1.0)

	if _wall_banner_hud != null and is_instance_valid(_wall_banner_hud) and _wall_banner_hud.has_method("update_countdown"):
		_wall_banner_hud.call("update_countdown", remaining_sec, current_remaining_sec, current_warning, current_enabled)


func update_tanghe_hp(hp: int, max_hp: int) -> void:
	_cached_tanghe_hp = hp
	_cached_tanghe_max = max_hp
	var prev_hp := _last_tanghe_hp
	_rebuild_icon_bar(_tanghe_icons_box, hp, max_hp, _tex_heart_full, _tex_heart_empty, Vector2(22, 22))
	if _tanghe_hp_label:
		_tanghe_hp_label.text = "%d/%d" % [hp, max_hp]
		_tanghe_hp_label.add_theme_color_override("font_color", Color(1.0, 0.34, 0.28) if hp <= 1 else Color(1.0, 0.68, 0.56))
	if prev_hp >= 0 and _tanghe_icons_box:
		if hp < prev_hp:
			_shake_tl_panel(6.0)
			flash_damage_vignette(Color(0.88, 0.12, 0.10, 0.42), 0.32)
			var cnt := _tanghe_icons_box.get_child_count()
			for idx in range(maxi(hp, 0), mini(prev_hp, cnt)):
				_animate_icon_damage(_tanghe_icons_box.get_child(idx) as TextureRect)
			if hp > 0 and hp - 1 < cnt:
				_animate_icon_damage(_tanghe_icons_box.get_child(hp - 1) as TextureRect)
		elif hp > prev_hp:
			var cnt := _tanghe_icons_box.get_child_count()
			for idx in range(maxi(prev_hp, 0), mini(hp, cnt)):
				_animate_icon_heal(_tanghe_icons_box.get_child(idx) as TextureRect)
	_last_tanghe_hp = hp

	if _wall_banner_hud != null and is_instance_valid(_wall_banner_hud) and _wall_banner_hud.has_method("update_tanghe_hp"):
		_wall_banner_hud.call("update_tanghe_hp", hp, max_hp)


func update_defense_hp(hp: int, max_hp: int) -> void:
	_cached_defense_hp = hp
	_cached_defense_max = max_hp
	var prev_hp := _last_defense_hp
	_rebuild_icon_bar(_defense_icons_box, hp, max_hp, _tex_shield_full, _tex_shield_empty, Vector2(22, 22))
	if _defense_hp_label:
		_defense_hp_label.text = "%d/%d" % [hp, max_hp]
		_defense_hp_label.add_theme_color_override("font_color", Color(1.0, 0.36, 0.28) if hp <= 1 else Color(0.55, 0.90, 1.0))
	if prev_hp >= 0 and _defense_icons_box:
		if hp < prev_hp:
			_shake_tl_panel(7.5)
			flash_damage_vignette(Color(0.92, 0.10, 0.08, 0.46), 0.38)
			var cnt := _defense_icons_box.get_child_count()
			for idx in range(maxi(hp, 0), mini(prev_hp, cnt)):
				_animate_icon_damage(_defense_icons_box.get_child(idx) as TextureRect)
			if hp > 0 and hp - 1 < cnt:
				_animate_icon_damage(_defense_icons_box.get_child(hp - 1) as TextureRect)
		elif hp > prev_hp:
			var cnt := _defense_icons_box.get_child_count()
			for idx in range(maxi(prev_hp, 0), mini(hp, cnt)):
				_animate_icon_heal(_defense_icons_box.get_child(idx) as TextureRect)
	_last_defense_hp = hp

	if _wall_banner_hud != null and is_instance_valid(_wall_banner_hud) and _wall_banner_hud.has_method("update_defense_hp"):
		_wall_banner_hud.call("update_defense_hp", hp, max_hp)


func update_watergate(_hp: int, _max_hp: int, _is_open: bool, _is_destroyed: bool) -> void:
	# 右上角北水闸面板已移除，保留空安全兼容签名避免外部调用报错
	pass


var _ladder_prompt_label: Label = null
var _god_mode_btn: Button = null
var _pause_overlay: ColorRect = null
var _pause_panel: PanelContainer = null
var _mobile_pause_btn: Button = null
var _pause_p1_guide_lbl: Label = null
var _pause_p2_guide_lbl: Label = null
var _pause_action_buttons: Array[Button] = []
var _pause_focus_idx: int = 0
var _pause_nav_rows: Array[Dictionary] = []
var _pause_row_idx: int = 0
var _pause_joy_cd: float = 0.0
var _pause_focus_style: StyleBoxFlat = null
var _volume_slider: HSlider = null
var _volume_val_label: Label = null
var _win_row: HBoxContainer = null
var _window_size_opt: OptionButton = null
var _window_preset_idx: int = 0
var _cam_pitch_slider: HSlider = null
var _cam_pitch_val_label: Label = null
var _cam_fov_slider: HSlider = null
var _cam_fov_val_label: Label = null
var _cam_dist_slider: HSlider = null
var _cam_dist_val_label: Label = null
var _cam_z_slider: HSlider = null
var _cam_z_val_label: Label = null
var _syncing_cam_ui: bool = false
var _syncing_res_ui: bool = false
const WINDOW_PRESETS := [
	{"label": "1280 × 720 (720P)", "size": Vector2i(1280, 720), "fullscreen": false},
	{"label": "1600 × 900 (900P)", "size": Vector2i(1600, 900), "fullscreen": false},
	{"label": "1920 × 1080 (1080P)", "size": Vector2i(1920, 1080), "fullscreen": false},
	{"label": "2560 × 1440 (2K)", "size": Vector2i(2560, 1440), "fullscreen": false},
	{"label": "全屏模式", "size": Vector2i(1920, 1080), "fullscreen": true},
]


func _build_pause_settings_overlay() -> void:
	# 触屏/掌机/竖屏右上角轻量暂停按钮（PC 默认隐藏，不打扰原画面）
	_mobile_pause_btn = _make_styled_button("暂停", Vector2(90, 42), 16)
	_mobile_pause_btn.name = "MobilePauseButton"
	_mobile_pause_btn.focus_mode = Control.FOCUS_NONE
	_mobile_pause_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_mobile_pause_btn.offset_left = -106.0
	_mobile_pause_btn.offset_top = 14.0
	_mobile_pause_btn.offset_right = -16.0
	_mobile_pause_btn.offset_bottom = 56.0
	_mobile_pause_btn.visible = OS.has_feature("android") or OS.has_feature("ios") or OS.has_feature("web") or DisplayServer.is_touchscreen_available()
	_mobile_pause_btn.pressed.connect(func() -> void:
		if _result_overlay and _result_overlay.visible:
			return
		toggle_pause_menu()
	)
	add_child(_mobile_pause_btn)

	_pause_overlay = ColorRect.new()
	_pause_overlay.name = "PauseSettingsOverlay"
	_pause_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_overlay.color = Color(0.03, 0.04, 0.06, 0.36)
	_pause_overlay.visible = false
	_pause_overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_pause_overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_overlay.add_child(center)

	var panel := _make_dark_panel()
	_pause_panel = panel
	panel.custom_minimum_size = Vector2(540, 470)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var title := _make_label("暂 停 与 设 置", 24, Color(1.0, 0.90, 0.56))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var sep1 := HSeparator.new()
	vbox.add_child(sep1)

	# 1. 正式参赛版隐藏所有测试开关（无敌开关与刷船测试按钮均隐藏，仅保留节点引用防兼容回归）
	var god_row := HBoxContainer.new()
	god_row.visible = false
	vbox.add_child(god_row)
	_god_mode_btn = _make_styled_button("测试无敌：关", Vector2(180, 36), 15)
	_god_mode_btn.name = "TangheGodModeToggleBtn"
	_god_mode_btn.toggle_mode = true
	_god_mode_btn.focus_mode = Control.FOCUS_NONE
	_god_mode_btn.toggled.connect(func(pressed: bool) -> void:
		set_tanghe_god_mode_ui(pressed)
		tanghe_god_mode_toggled.emit(pressed)
	)
	god_row.add_child(_god_mode_btn)
	set_tanghe_god_mode_ui(false)

	# 2. 声音大小滑块（Master 总线）
	var vol_row := HBoxContainer.new()
	vol_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vol_row.add_theme_constant_override("separation", 12)
	vbox.add_child(vol_row)
	var vol_lbl := _make_label("声音大小：", 16, Color(0.92, 0.88, 0.78))
	vol_lbl.custom_minimum_size = Vector2(100, 0)
	vol_row.add_child(vol_lbl)
	_volume_slider = HSlider.new()
	_volume_slider.min_value = 0.0
	_volume_slider.max_value = 100.0
	_volume_slider.step = 5.0
	var cur_lin := clampf(db_to_linear(AudioServer.get_bus_volume_db(0)), 0.0, 1.0)
	_volume_slider.value = round(cur_lin * 100.0)
	_volume_slider.custom_minimum_size = Vector2(170, 24)
	_volume_slider.focus_mode = Control.FOCUS_NONE
	_volume_slider.value_changed.connect(_on_volume_slider_changed)
	vol_row.add_child(_volume_slider)
	_volume_val_label = _make_label("%d%%" % int(_volume_slider.value), 15, Color(1.0, 0.90, 0.56))
	_volume_val_label.custom_minimum_size = Vector2(48, 0)
	vol_row.add_child(_volume_val_label)

	# 3. 分辨率下拉框（实际切换窗口分辨率/全屏并居中；Web/Android 移动端自动隐藏）
	var win_row := HBoxContainer.new()
	_win_row = win_row
	win_row.alignment = BoxContainer.ALIGNMENT_CENTER
	win_row.add_theme_constant_override("separation", 12)
	win_row.visible = not (OS.has_feature("web") or OS.has_feature("android") or OS.has_feature("ios"))
	vbox.add_child(win_row)
	var win_lbl := _make_label("分辨率：", 16, Color(0.92, 0.88, 0.78))
	win_lbl.custom_minimum_size = Vector2(100, 0)
	win_row.add_child(win_lbl)
	_window_size_opt = OptionButton.new()
	_window_size_opt.name = "WindowSizeOptionButton"
	_window_size_opt.custom_minimum_size = Vector2(215, 36)
	_window_size_opt.focus_mode = Control.FOCUS_NONE
	_window_size_opt.add_theme_font_size_override("font_size", 14)
	_window_size_opt.add_theme_color_override("font_color", Color(0.96, 0.90, 0.74))
	_window_size_opt.add_theme_color_override("font_hover_color", Color(1.0, 0.96, 0.82))
	var opt_norm := _make_9patch_style(TEX_BTN_NORMAL, 10, 10, 6, Color(0.16, 0.14, 0.12, 0.96), Color(0.76, 0.62, 0.34, 0.90))
	var opt_hov := _make_9patch_style(TEX_BTN_HOVER, 10, 10, 6, Color(0.24, 0.20, 0.15, 0.98), Color(0.94, 0.80, 0.46, 0.98))
	var opt_pre := _make_9patch_style(TEX_BTN_PRESSED, 10, 10, 6, Color(0.12, 0.10, 0.08, 0.98), Color(0.86, 0.72, 0.38, 0.95))
	_window_size_opt.add_theme_stylebox_override("normal", opt_norm)
	_window_size_opt.add_theme_stylebox_override("hover", opt_hov)
	_window_size_opt.add_theme_stylebox_override("pressed", opt_pre)
	for preset in WINDOW_PRESETS:
		_window_size_opt.add_item(str(preset["label"]))
	_window_size_opt.item_selected.connect(_on_window_size_selected)
	win_row.add_child(_window_size_opt)
	_sync_resolution_option_ui()

	var sep_cam := HSeparator.new()
	vbox.add_child(sep_cam)

	# 3.5 相机视角实时调参区（拖动时背景 3D 画面实时更新）
	var cam_head := HBoxContainer.new()
	cam_head.alignment = BoxContainer.ALIGNMENT_CENTER
	cam_head.add_theme_constant_override("separation", 14)
	vbox.add_child(cam_head)
	var cam_title := _make_label("视角与相机（拖动实时预览）", 15, Color(1.0, 0.90, 0.56))
	cam_head.add_child(cam_title)
	var cam_reset_btn := _make_styled_button("恢复默认", Vector2(96, 28), 13)
	cam_reset_btn.name = "CameraResetBtn"
	cam_reset_btn.set_meta("base_text", "恢复默认")
	_remember_pause_nav_button(cam_reset_btn)
	cam_reset_btn.pressed.connect(func() -> void:
		camera_settings_reset_requested.emit()
	)
	cam_head.add_child(cam_reset_btn)

	var r_pitch := _make_cam_slider_row("倾斜俯角：", 12.0, 55.0, 0.5, 22.0, "%.1f°")
	_cam_pitch_slider = r_pitch["slider"] as HSlider
	_cam_pitch_val_label = r_pitch["label"] as Label
	vbox.add_child(r_pitch["row"] as Control)

	var r_fov := _make_cam_slider_row("透视视野：", 8.0, 21.0, 0.5, 17.5, "%.1f°")
	_cam_fov_slider = r_fov["slider"] as HSlider
	_cam_fov_val_label = r_fov["label"] as Label
	vbox.add_child(r_fov["row"] as Control)

	var r_dist := _make_cam_slider_row("相机距离：", 28.0, 90.0, 1.0, 90.0, "%.0fm")
	_cam_dist_slider = r_dist["slider"] as HSlider
	_cam_dist_val_label = r_dist["label"] as Label
	vbox.add_child(r_dist["row"] as Control)

	var r_z := _make_cam_slider_row("前后偏移：", -8.0, 0.0, 0.2, -2.1, "%+.1fm")
	_cam_z_slider = r_z["slider"] as HSlider
	_cam_z_val_label = r_z["label"] as Label
	vbox.add_child(r_z["row"] as Control)

	var sep2 := HSeparator.new()
	vbox.add_child(sep2)

	# 3.8 操作说明信息框（由原底部操作栏迁入暂停设置页）
	var controls_box_panel := PanelContainer.new()
	controls_box_panel.name = "ControlsGuidePanel"
	var guide_sb := StyleBoxFlat.new()
	guide_sb.bg_color = Color(0.05, 0.065, 0.095, 0.86)
	guide_sb.border_color = Color(0.76, 0.62, 0.32, 0.72)
	guide_sb.set_border_width_all(1)
	guide_sb.set_corner_radius_all(6)
	guide_sb.content_margin_left = 12.0
	guide_sb.content_margin_right = 12.0
	guide_sb.content_margin_top = 7.0
	guide_sb.content_margin_bottom = 7.0
	controls_box_panel.add_theme_stylebox_override("panel", guide_sb)
	vbox.add_child(controls_box_panel)

	var guide_vbox := VBoxContainer.new()
	guide_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	guide_vbox.add_theme_constant_override("separation", 3)
	controls_box_panel.add_child(guide_vbox)

	var guide_title := _make_label("操作说明", 13, Color(1.0, 0.89, 0.54))
	guide_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	guide_vbox.add_child(guide_title)

	_pause_p1_guide_lbl = _make_label(
		"P1 (汤和)：WASD 移动 · Shift 疾跑 · J 挥剑 · I 踢击/飞踢 · K 跳 · L 瞬步 · E 临时控船",
		12,
		Color(0.95, 0.91, 0.82)
	)
	_pause_p1_guide_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_p1_guide_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	guide_vbox.add_child(_pause_p1_guide_lbl)

	_pause_p2_guide_lbl = _make_label(
		"P2 (后勤)：左键选船/营地派人/框选 · 滚轮旋船 · 右键取消 · 选船点红标大船冲撞",
		12,
		Color(0.76, 0.94, 0.92)
	)
	_pause_p2_guide_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_p2_guide_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	guide_vbox.add_child(_pause_p2_guide_lbl)
	_refresh_pause_controls_guide_text()

	# 4. 基础操作按键：继续游戏 / 重新开始 / 退出游戏
	var btn_box := HBoxContainer.new()
	btn_box.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_box.add_theme_constant_override("separation", 12)
	vbox.add_child(btn_box)

	_pause_focus_style = StyleBoxFlat.new()
	_pause_focus_style.bg_color = Color(0.36, 0.28, 0.08, 0.96)
	_pause_focus_style.border_color = Color(1.0, 0.94, 0.36, 1.0)
	_pause_focus_style.set_border_width_all(3)
	_pause_focus_style.set_corner_radius_all(6)
	_pause_focus_style.content_margin_left = 10.0
	_pause_focus_style.content_margin_right = 10.0
	_pause_focus_style.content_margin_top = 6.0
	_pause_focus_style.content_margin_bottom = 6.0

	_pause_action_buttons.clear()
	var resume_btn := _make_styled_button("继续游戏", Vector2(106, 40), 15)
	resume_btn.set_meta("base_text", "继续游戏")
	_remember_pause_nav_button(resume_btn)
	resume_btn.pressed.connect(func() -> void: set_pause_menu_open(false))
	btn_box.add_child(resume_btn)
	_pause_action_buttons.append(resume_btn)

	var guide_btn := _make_styled_button("操作图鉴", Vector2(106, 40), 15)
	guide_btn.set_meta("base_text", "操作图鉴")
	_remember_pause_nav_button(guide_btn)
	guide_btn.pressed.connect(func() -> void:
		set_pause_menu_open(false)
		open_tutorial_requested.emit()
	)
	btn_box.add_child(guide_btn)
	_pause_action_buttons.append(guide_btn)

	var restart_btn := _make_styled_button("重新开始", Vector2(106, 40), 15)
	restart_btn.set_meta("base_text", "重新开始")
	_remember_pause_nav_button(restart_btn)
	restart_btn.pressed.connect(func() -> void:
		set_pause_menu_open(false)
		restart_requested.emit()
	)
	btn_box.add_child(restart_btn)
	_pause_action_buttons.append(restart_btn)

	var quit_btn := _make_styled_button("退出游戏", Vector2(106, 40), 15)
	quit_btn.set_meta("base_text", "退出游戏")
	_remember_pause_nav_button(quit_btn)
	quit_btn.pressed.connect(func() -> void:
		get_tree().paused = false
		get_tree().quit()
	)
	btn_box.add_child(quit_btn)
	_pause_action_buttons.append(quit_btn)

	_pause_nav_rows = [
		{"type": "slider", "row": vol_row, "label": vol_lbl, "base_label": "声音大小：", "slider": _volume_slider, "step": 5.0},
		{"type": "option", "row": win_row, "label": win_lbl, "base_label": "分辨率：", "option": _window_size_opt},
		{"type": "button", "row": cam_head, "label": cam_title, "base_label": "视角与相机（拖动实时预览）", "button": cam_reset_btn},
		{"type": "slider", "row": r_pitch["row"], "label": r_pitch["title_label"], "base_label": "倾斜俯角：", "slider": _cam_pitch_slider, "step": 1.0},
		{"type": "slider", "row": r_fov["row"], "label": r_fov["title_label"], "base_label": "透视视野：", "slider": _cam_fov_slider, "step": 0.5},
		{"type": "slider", "row": r_dist["row"], "label": r_dist["title_label"], "base_label": "相机距离：", "slider": _cam_dist_slider, "step": 2.0},
		{"type": "slider", "row": r_z["row"], "label": r_z["title_label"], "base_label": "前后偏移：", "slider": _cam_z_slider, "step": 0.4},
		{"type": "actions", "row": btn_box, "buttons": _pause_action_buttons},
	]
	_pause_row_idx = _pause_nav_rows.size() - 1


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var kc := (event as InputEventKey).keycode
		if kc == KEY_ESCAPE:
			if _result_overlay and _result_overlay.visible:
				return
			toggle_pause_menu()
			get_viewport().set_input_as_handled()
			return
		if is_pause_menu_open() and not (_result_overlay and _result_overlay.visible):
			# 键盘与手柄共用同一套自绘导航：暂停页控件已全部退出 Godot 原生焦点体系，
			# 因此方向键/回车不会再被内置焦点导航截走，也不会出现两处同时高亮。
			var nav_handled := true
			match kc:
				KEY_UP, KEY_W:
					_move_pause_row(-1)
				KEY_DOWN, KEY_S:
					_move_pause_row(1)
				KEY_LEFT, KEY_A:
					_adjust_pause_current_row(-1)
				KEY_RIGHT, KEY_D:
					_adjust_pause_current_row(1)
				KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
					_activate_pause_current_row()
				_:
					nav_handled = false
			if nav_handled:
				get_viewport().set_input_as_handled()
	elif event is InputEventJoypadButton and event.pressed:
		MultiplatformInputOverlay.record_joypad_activity((event as InputEventJoypadButton).device)
		var bi := (event as InputEventJoypadButton).button_index
		if _result_overlay and _result_overlay.visible:
			if bi == JOY_BUTTON_A or bi == JOY_BUTTON_START:
				restart_requested.emit()
				get_viewport().set_input_as_handled()
			return
		if bi == JOY_BUTTON_START:
			toggle_pause_menu()
			get_viewport().set_input_as_handled()
			return
		if is_pause_menu_open():
			if bi == JOY_BUTTON_B:
				set_pause_menu_open(false)
				get_viewport().set_input_as_handled()
			elif bi == JOY_BUTTON_DPAD_UP:
				_move_pause_row(-1)
				get_viewport().set_input_as_handled()
			elif bi == JOY_BUTTON_DPAD_DOWN:
				_move_pause_row(1)
				get_viewport().set_input_as_handled()
			elif bi == JOY_BUTTON_DPAD_LEFT:
				_adjust_pause_current_row(-1)
				get_viewport().set_input_as_handled()
			elif bi == JOY_BUTTON_DPAD_RIGHT:
				_adjust_pause_current_row(1)
				get_viewport().set_input_as_handled()
			elif bi == JOY_BUTTON_A:
				_activate_pause_current_row()
				get_viewport().set_input_as_handled()


func _move_pause_row(step: int) -> void:
	if _pause_nav_rows.is_empty():
		return
	var total := _pause_nav_rows.size()
	for _attempt in range(total):
		_pause_row_idx = (_pause_row_idx + step + total) % total
		var row_ctrl := _pause_nav_rows[_pause_row_idx].get("row", null) as Control
		if row_ctrl == null or row_ctrl.visible:
			break
	_refresh_pause_focus_visuals()


func _adjust_pause_current_row(dir: int) -> void:
	if _pause_row_idx < 0 or _pause_row_idx >= _pause_nav_rows.size():
		return
	var item: Dictionary = _pause_nav_rows[_pause_row_idx]
	var rtype := str(item.get("type", ""))
	if rtype == "slider":
		var sl := item.get("slider", null) as HSlider
		if sl != null:
			var step_v := float(item.get("step", sl.step))
			sl.value = clampf(sl.value + float(dir) * step_v, sl.min_value, sl.max_value)
	elif rtype == "option":
		var opt := item.get("option", null) as OptionButton
		if opt != null and opt.item_count > 0:
			var next_i := (opt.selected + dir + opt.item_count) % opt.item_count
			opt.selected = next_i
			opt.item_selected.emit(next_i)
	elif rtype == "actions":
		if not _pause_action_buttons.is_empty():
			_pause_focus_idx = (_pause_focus_idx + dir + _pause_action_buttons.size()) % _pause_action_buttons.size()
	_refresh_pause_focus_visuals()


func _activate_pause_current_row() -> void:
	if _pause_row_idx < 0 or _pause_row_idx >= _pause_nav_rows.size():
		return
	var item: Dictionary = _pause_nav_rows[_pause_row_idx]
	var rtype := str(item.get("type", ""))
	if rtype == "button":
		var btn := item.get("button", null) as Button
		if btn != null:
			btn.pressed.emit()
	elif rtype == "option":
		_adjust_pause_current_row(1)
	elif rtype == "actions":
		if _pause_focus_idx >= 0 and _pause_focus_idx < _pause_action_buttons.size():
			_pause_action_buttons[_pause_focus_idx].pressed.emit()


func _remember_pause_nav_button(btn: Button) -> void:
	## 暂停页导航按钮彻底退出 Godot 原生焦点体系：
	## 原生焦点会与自绘选中行各亮一处（旧缺陷「上下两处同时选中」），
	## 且 D-pad 会被内置 ui_up/ui_down 焦点导航吞掉，导致十字键切项失效。
	if btn == null:
		return
	btn.focus_mode = Control.FOCUS_NONE
	if not btn.has_meta("pause_base_normal_sb"):
		btn.set_meta("pause_base_normal_sb", btn.get_theme_stylebox("normal"))


func _apply_pause_button_highlight(btn: Button, selected: bool) -> void:
	## 唯一的按钮选中表现：金色底板 + 提亮描字。不再加 "▶ ◀"，避免按钮换宽导致底排整体抖动。
	if btn == null:
		return
	btn.text = str(btn.get_meta("base_text", btn.text))
	btn.modulate = Color(1.32, 1.22, 0.80, 1.0) if selected else Color.WHITE
	btn.add_theme_color_override("font_color", Color(1.0, 0.98, 0.46) if selected else Color(0.96, 0.90, 0.74))
	var base_sb := btn.get_meta("pause_base_normal_sb", null) as StyleBox
	if selected and _pause_focus_style != null:
		btn.add_theme_stylebox_override("normal", _pause_focus_style)
	elif base_sb != null:
		btn.add_theme_stylebox_override("normal", base_sb)


func _refresh_pause_focus_visuals() -> void:
	## 暂停页唯一选中源：滑块/下拉行用 "▶" 箭头，按钮行只亮当前按钮的金色底板。
	## 全页同一时刻至多一处高亮，且任何控件都不持有原生焦点（详见 _remember_pause_nav_button）。
	for i in range(_pause_nav_rows.size()):
		var item: Dictionary = _pause_nav_rows[i]
		var active := (i == _pause_row_idx)
		var rtype := str(item.get("type", ""))
		var lbl := item.get("label", null) as Label
		if lbl != null:
			var base_l := str(item.get("base_label", lbl.text))
			if rtype == "button":
				lbl.text = base_l
				lbl.add_theme_color_override("font_color", Color(1.0, 0.96, 0.44) if active else Color(1.0, 0.90, 0.56))
			else:
				lbl.text = ("▶ " + base_l) if active else base_l
				lbl.add_theme_color_override("font_color", Color(1.0, 0.95, 0.36) if active else Color(0.92, 0.88, 0.78))
		if rtype == "slider":
			var sl := item.get("slider", null) as HSlider
			if sl != null:
				sl.modulate = Color(1.30, 1.22, 0.78, 1.0) if active else Color.WHITE
		elif rtype == "option":
			var opt := item.get("option", null) as OptionButton
			if opt != null:
				opt.modulate = Color(1.28, 1.20, 0.80, 1.0) if active else Color.WHITE
		elif rtype == "button":
			_apply_pause_button_highlight(item.get("button", null) as Button, active)
		elif rtype == "actions":
			for bi in range(_pause_action_buttons.size()):
				_apply_pause_button_highlight(_pause_action_buttons[bi], active and (bi == _pause_focus_idx))


func debug_pause_selection_state() -> Dictionary:
	## 自动化核验专用：统计暂停页当前高亮处数与原生焦点残留。
	## 正常状态应为 highlight_count == 1 且 pause_focus_count == 0、gui_focus_owner 为空。
	var arrow_rows: Array[String] = []
	for item in _pause_nav_rows:
		var lbl := item.get("label", null) as Label
		if lbl != null and lbl.text.begins_with("▶"):
			arrow_rows.append(str(item.get("base_label", lbl.text)))
	var plate_buttons: Array[String] = []
	var pause_buttons: Array[Button] = []
	for item in _pause_nav_rows:
		var row_btn := item.get("button", null) as Button
		if row_btn != null:
			pause_buttons.append(row_btn)
			if _pause_focus_style != null and row_btn.get_theme_stylebox("normal") == _pause_focus_style:
				plate_buttons.append(str(row_btn.get_meta("base_text", row_btn.text)))
	for ab in _pause_action_buttons:
		pause_buttons.append(ab)
		if _pause_focus_style != null and ab.get_theme_stylebox("normal") == _pause_focus_style:
			plate_buttons.append(str(ab.get_meta("base_text", ab.text)))
	var focus_count := 0
	var hover_buttons: Array[String] = []
	for b in pause_buttons:
		if b.has_focus():
			focus_count += 1
		if b.is_hovered():
			hover_buttons.append(str(b.get_meta("base_text", b.text)))
	var focus_owner_name := ""
	var vp := get_viewport()
	if vp != null:
		var fo := vp.gui_get_focus_owner()
		if fo != null:
			focus_owner_name = str(fo.name)
	return {
		"row_index": _pause_row_idx,
		"row_count": _pause_nav_rows.size(),
		"action_index": _pause_focus_idx,
		"arrow_rows": arrow_rows,
		"plate_buttons": plate_buttons,
		"highlight_count": arrow_rows.size() + plate_buttons.size(),
		"pause_focus_count": focus_count,
		"hover_buttons": hover_buttons,
		"gui_focus_owner": focus_owner_name,
	}


func pause_has_single_selection() -> bool:
	## 供冒烟测试断言：暂停页只允许一处高亮，且不得有任何控件持有原生焦点。
	var state := debug_pause_selection_state()
	return (
		int(state.get("highlight_count", -1)) == 1
		and int(state.get("pause_focus_count", -1)) == 0
		and str(state.get("gui_focus_owner", "")) == ""
	)


func set_mobile_portrait_mode(_enabled: bool) -> void:
	## 已统一为横屏游玩，保留兼容接口；触屏/Web/Android 端常驻右上角轻量「暂停」按钮
	if _mobile_pause_btn != null and is_instance_valid(_mobile_pause_btn):
		_mobile_pause_btn.visible = OS.has_feature("android") or OS.has_feature("ios") or OS.has_feature("web") or DisplayServer.is_touchscreen_available()
	if _tl_panel != null and is_instance_valid(_tl_panel):
		_tl_panel.scale = Vector2.ONE


func is_pause_menu_open() -> bool:
	return _pause_overlay != null and _pause_overlay.visible


func toggle_pause_menu() -> void:
	set_pause_menu_open(not is_pause_menu_open())


func is_point_on_mobile_pause_button(screen_pos: Vector2) -> bool:
	if _mobile_pause_btn == null or not is_instance_valid(_mobile_pause_btn) or not _mobile_pause_btn.visible:
		return false
	if is_pause_menu_open() or (_result_overlay != null and _result_overlay.visible):
		return false
	return _mobile_pause_btn.get_global_rect().grow(12.0).has_point(screen_pos)


func _refresh_pause_controls_guide_text() -> void:
	if _pause_p1_guide_lbl == null or _pause_p2_guide_lbl == null:
		return
	if MultiplatformInputOverlay.is_dual_gamepad_active():
		_pause_p1_guide_lbl.text = "【双手柄已解放】P1(1号)：左摇杆移动(推满/L2疾跑) · X剑 · Y踢 · A跳 · B闪 · Select/L3控船(L1旋)"
		_pause_p2_guide_lbl.text = "P2(2号 · 免肩键)：左摇杆移光标 · A左键(按住框选) · B右键 · X左旋 · Y右旋（设置页：上下切项/左右调参/A确认）"
	elif MultiplatformInputOverlay.has_any_real_gamepad():
		_pause_p1_guide_lbl.text = "【单手柄模式】P1：左摇杆/十字键 · X剑 · Y踢 · A跳 · B闪 · Select/L3控船(L1旋)（设置页：上下切项/左右调参/A确认）"
		_pause_p2_guide_lbl.text = "单手柄P2较紧凑：右摇杆光标+R1左键/R2右键/L1旋船（接入2号手柄按任意键即解放左摇杆+ABXY免肩键！）"
	elif OS.has_feature("android") or OS.has_feature("ios") or DisplayServer.is_touchscreen_available():
		_pause_p1_guide_lbl.text = "P1 (汤和 · 触屏)：左下摇杆移动(推满疾跑) · 右下半透明圆钮：剑/踢/跳/闪/舵(控船态点旋)"
		_pause_p2_guide_lbl.text = "P2 (水师 · 点屏)：直接点击选船/营地派人 · 滑动框选 · 长按0.4s=右键 · 选船点右侧左旋/右旋"
	elif OS.has_feature("web"):
		_pause_p1_guide_lbl.text = "P1 (汤和)：键盘 WASD+Shift/J/I/K/L/E，或横屏触屏左下摇杆+右下圆钮，或1号手柄"
		_pause_p2_guide_lbl.text = "P2 (水师)：鼠标左键/滚轮/右键，或触屏直点，或2号手柄(左摇杆+ABXY免肩键，单手柄可用右摇杆+肩键)"
	else:
		_pause_p1_guide_lbl.text = "P1 (汤和)：WASD 移动 · Shift 疾跑 · J 挥剑 · I 踢击/飞踢 · K 跳 · L 瞬步 · E 临时控船（或1号手柄）"
		_pause_p2_guide_lbl.text = "P2 (水师)：鼠标左键/滚轮/右键；手柄支持：单手柄(右摇杆+R1/R2/L1较紧凑) / 双手柄(2号手柄左摇杆+ABXY免肩键)"


func set_pause_menu_open(open: bool) -> void:
	if _pause_overlay == null:
		return
	if open:
		_sync_resolution_option_ui()
		_refresh_pause_controls_guide_text()
		if _pause_panel != null and get_viewport() != null:
			var vp_sz := get_viewport().get_visible_rect().size
			var max_w := clampf(vp_sz.x - 24.0, 320.0, 540.0)
			_pause_panel.custom_minimum_size = Vector2(max_w, 450.0 if vp_sz.y >= 560.0 else maxf(vp_sz.y - 40.0, 320.0))
		_pause_focus_idx = 0
		_pause_row_idx = maxi(_pause_nav_rows.size() - 1, 0)
		_pause_joy_cd = 0.18
		_pause_overlay.visible = true
		get_tree().paused = true
		# 进入暂停页先清空全局 GUI 焦点，确保没有隐藏按钮继续吃 D-pad / 保留焦点金框
		if get_viewport() != null:
			get_viewport().gui_release_focus()
		_refresh_pause_focus_visuals()
	else:
		_pause_overlay.visible = false
		get_tree().paused = false
		if get_viewport() != null:
			get_viewport().gui_release_focus()


func _make_cam_slider_row(title_text: String, min_v: float, max_v: float, step_v: float, init_v: float, fmt: String) -> Dictionary:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	var lbl := _make_label(title_text, 14, Color(0.92, 0.88, 0.78))
	lbl.custom_minimum_size = Vector2(92, 0)
	row.add_child(lbl)

	var sl := HSlider.new()
	sl.min_value = min_v
	sl.max_value = max_v
	sl.step = step_v
	sl.value = init_v
	sl.custom_minimum_size = Vector2(215, 22)
	sl.focus_mode = Control.FOCUS_NONE
	row.add_child(sl)

	var val_lbl := _make_label(fmt % init_v, 14, Color(1.0, 0.90, 0.56))
	val_lbl.custom_minimum_size = Vector2(64, 0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(val_lbl)

	sl.value_changed.connect(func(_v: float) -> void:
		_on_camera_slider_changed()
	)
	return {"row": row, "slider": sl, "label": val_lbl, "title_label": lbl}


func _refresh_cam_value_labels() -> void:
	if _cam_pitch_slider and _cam_pitch_val_label:
		_cam_pitch_val_label.text = "%.1f°" % _cam_pitch_slider.value
	if _cam_fov_slider and _cam_fov_val_label:
		_cam_fov_val_label.text = "%.1f°" % _cam_fov_slider.value
	if _cam_dist_slider and _cam_dist_val_label:
		_cam_dist_val_label.text = "%.0fm" % _cam_dist_slider.value
	if _cam_z_slider and _cam_z_val_label:
		_cam_z_val_label.text = "%+.1fm" % _cam_z_slider.value


func _on_camera_slider_changed() -> void:
	_refresh_cam_value_labels()
	if _syncing_cam_ui:
		return
	if _cam_pitch_slider and _cam_fov_slider and _cam_dist_slider and _cam_z_slider:
		camera_settings_changed.emit(
			_cam_pitch_slider.value,
			_cam_fov_slider.value,
			_cam_dist_slider.value,
			_cam_z_slider.value
		)


func sync_camera_settings_ui(pitch_deg: float, fov_deg: float, dist: float, target_z: float) -> void:
	_syncing_cam_ui = true
	if _cam_pitch_slider:
		_cam_pitch_slider.value = pitch_deg
	if _cam_fov_slider:
		_cam_fov_slider.value = fov_deg
	if _cam_dist_slider:
		_cam_dist_slider.value = dist
	if _cam_z_slider:
		_cam_z_slider.value = target_z
	_refresh_cam_value_labels()
	_syncing_cam_ui = false


func _on_volume_slider_changed(val: float) -> void:
	var lin := clampf(val / 100.0, 0.0, 1.0)
	AudioServer.set_bus_mute(0, lin <= 0.001)
	if lin > 0.001:
		AudioServer.set_bus_volume_db(0, linear_to_db(lin))
	if _volume_val_label:
		_volume_val_label.text = "%d%%" % int(round(val))


func _sync_resolution_option_ui() -> void:
	if _window_size_opt == null:
		return
	if OS.has_feature("web") or OS.has_feature("android") or OS.has_feature("ios"):
		return
	_syncing_res_ui = true
	var mode := DisplayServer.window_get_mode()
	var matched := 0
	if mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
		for i in range(WINDOW_PRESETS.size()):
			if bool(WINDOW_PRESETS[i]["fullscreen"]):
				matched = i
				break
	else:
		var cur_sz := DisplayServer.window_get_size()
		var best_diff := 999999
		for i in range(WINDOW_PRESETS.size()):
			if bool(WINDOW_PRESETS[i]["fullscreen"]):
				continue
			var psz: Vector2i = WINDOW_PRESETS[i]["size"] as Vector2i
			var d := absi(cur_sz.x - psz.x) + absi(cur_sz.y - psz.y)
			if d < best_diff:
				best_diff = d
				matched = i
	_window_preset_idx = matched
	_window_size_opt.selected = matched
	_syncing_res_ui = false


func _on_window_size_selected(idx: int) -> void:
	if _syncing_res_ui:
		return
	if idx < 0 or idx >= WINDOW_PRESETS.size():
		return
	if OS.has_feature("web") or OS.has_feature("android") or OS.has_feature("ios"):
		return
	_window_preset_idx = idx
	var preset: Dictionary = WINDOW_PRESETS[_window_preset_idx]
	var win := get_window()
	if bool(preset["fullscreen"]):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
		var req_sz: Vector2i = preset["size"] as Vector2i
		var usable := DisplayServer.screen_get_usable_rect()
		# 若用户选择的分辨率大于当前显示器可用工作区，保持 16:9 比例安全贴合屏幕工作区，避免标题栏/底边出屏
		var final_sz := req_sz
		if usable.size.x > 320 and usable.size.y > 240:
			if final_sz.x > usable.size.x or final_sz.y > usable.size.y:
				var scale_f := minf(float(usable.size.x - 16) / float(req_sz.x), float(usable.size.y - 36) / float(req_sz.y))
				final_sz = Vector2i(maxi(int(round(float(req_sz.x) * scale_f)), 640), maxi(int(round(float(req_sz.y) * scale_f)), 360))
		DisplayServer.window_set_size(final_sz)
		if win != null:
			win.size = final_sz
		var pos := usable.position + (usable.size - final_sz) / 2
		pos.x = maxi(pos.x, usable.position.x)
		pos.y = maxi(pos.y, usable.position.y + 24)
		DisplayServer.window_set_position(pos)
	# 触发视口与缩放重算，确保分辨率切换实时清晰生效
	if win != null:
		win.content_scale_factor = 1.0


func set_tanghe_god_mode_ui(enabled: bool) -> void:
	if _god_mode_btn == null:
		return
	_god_mode_btn.set_pressed_no_signal(enabled)
	if enabled:
		_god_mode_btn.text = "测试无敌：开"
		_god_mode_btn.add_theme_color_override("font_color", Color(0.45, 1.0, 0.62))
		_god_mode_btn.add_theme_color_override("font_hover_color", Color(0.65, 1.0, 0.78))
		_god_mode_btn.add_theme_color_override("font_pressed_color", Color(0.45, 1.0, 0.62))
	else:
		_god_mode_btn.text = "测试无敌：关"
		_god_mode_btn.add_theme_color_override("font_color", Color(0.88, 0.84, 0.76))
		_god_mode_btn.add_theme_color_override("font_hover_color", Color(1.0, 0.94, 0.76))
		_god_mode_btn.add_theme_color_override("font_pressed_color", Color(0.88, 0.84, 0.76))


func update_ladder_prompt(show: bool, text: String) -> void:
	if _ladder_prompt_label == null:
		_ladder_prompt_label = Label.new()
		_ladder_prompt_label.name = "LadderPromptLabel"
		_ladder_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_ladder_prompt_label.add_theme_font_size_override("font_size", 22)
		_ladder_prompt_label.add_theme_color_override("font_color", Color(1.0, 0.94, 0.62))
		_ladder_prompt_label.add_theme_color_override("font_outline_color", Color(0.08, 0.06, 0.04, 0.95))
		_ladder_prompt_label.add_theme_constant_override("outline_size", 5)
		_ladder_prompt_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		_ladder_prompt_label.offset_left = -220.0
		_ladder_prompt_label.offset_right = 220.0
		_ladder_prompt_label.offset_top = -118.0
		_ladder_prompt_label.offset_bottom = -82.0
		add_child(_ladder_prompt_label)
	_ladder_prompt_label.text = text
	_ladder_prompt_label.visible = show and text != ""


func update_battle_stats(_ally_boats: int, _enemies_alive: int, _kill_count: int) -> void:
	# 右上角战场统计面板已移除，保留空安全兼容签名避免外部调用报错
	pass


func set_p2_hint(hint_text: String) -> void:
	# 底部操作栏已移除，仅做内部记录不占用屏幕底部视线
	_last_p2_hint = hint_text


func show_alert(msg: String, duration: float = 2.6) -> void:
	if not _alert_panel or not _alert_label:
		return
	var is_danger := ("⚠" in msg) or ("失守" in msg) or ("遇害" in msg) or ("拆毁" in msg) or ("突破" in msg) or ("占领" in msg)
	if is_danger and _style_alert_red:
		_alert_panel.add_theme_stylebox_override("panel", _style_alert_red)
		_alert_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.78))
	elif _style_alert_gold:
		_alert_panel.add_theme_stylebox_override("panel", _style_alert_gold)
		_alert_label.add_theme_color_override("font_color", Color(1.0, 0.95, 0.78))
	_alert_label.text = msg

	if _alert_tween and _alert_tween.is_valid():
		_alert_tween.kill()
	_alert_fading_out = false
	_alert_panel.visible = true
	_alert_panel.modulate.a = 0.0
	var start_top := ALERT_BASE_TOP - ALERT_SLIDE_OFFSET
	_alert_panel.offset_top = start_top
	_alert_panel.offset_bottom = start_top + ALERT_HEIGHT

	_alert_tween = _alert_panel.create_tween().set_parallel(true)
	_alert_tween.tween_property(_alert_panel, "offset_top", ALERT_BASE_TOP, ALERT_FADE_IN_SEC).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_alert_tween.tween_property(_alert_panel, "offset_bottom", ALERT_BASE_TOP + ALERT_HEIGHT, ALERT_FADE_IN_SEC).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_alert_tween.tween_property(_alert_panel, "modulate:a", 1.0, ALERT_FADE_IN_SEC).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

	_alert_timer = maxf(duration, ALERT_FADE_IN_SEC + ALERT_FADE_OUT_SEC + 0.15)


func _start_alert_fade_out() -> void:
	if not _alert_panel or not is_instance_valid(_alert_panel):
		return
	_alert_fading_out = true
	if _alert_tween and _alert_tween.is_valid():
		_alert_tween.kill()
	var end_top := ALERT_BASE_TOP - 6.0
	_alert_tween = _alert_panel.create_tween().set_parallel(true)
	_alert_tween.tween_property(_alert_panel, "modulate:a", 0.0, ALERT_FADE_OUT_SEC).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_alert_tween.tween_property(_alert_panel, "offset_top", end_top, ALERT_FADE_OUT_SEC).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_alert_tween.tween_property(_alert_panel, "offset_bottom", end_top + ALERT_HEIGHT, ALERT_FADE_OUT_SEC).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_alert_tween.chain().tween_callback(func() -> void:
		if is_instance_valid(_alert_panel):
			_alert_panel.visible = false
			_alert_panel.offset_top = ALERT_BASE_TOP
			_alert_panel.offset_bottom = ALERT_BASE_TOP + ALERT_HEIGHT
		_alert_fading_out = false
	)


func show_result(victory: bool, reason_text: String, kill_count: int, elapsed_sec: float) -> void:
	if not _result_overlay:
		return
	_result_overlay.visible = true
	if _result_title:
		_result_title.text = "守城大捷 · 永昌落成！" if victory else "防线失守 · 战局告负"
		_result_title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.42) if victory else Color(1.0, 0.34, 0.28))
	if _result_desc:
		_result_desc.text = "%s\n坚守时长：%d 秒  |  共击溃倭寇：%d 名" % [reason_text, int(elapsed_sec), kill_count]


func hide_result() -> void:
	if _result_overlay:
		_result_overlay.visible = false
	# 重置追踪状态，避免重开对局初始化满血/满倒计时时误触发受击或回血动效
	_last_tanghe_hp = -1
	_last_defense_hp = -1
	_last_countdown_whole_sec = -1
	if _wall_banner_hud != null and is_instance_valid(_wall_banner_hud) and _wall_banner_hud.has_method("reset_visual_state"):
		_wall_banner_hud.call("reset_visual_state")


func _process(delta: float) -> void:
	if is_pause_menu_open():
		_pause_joy_cd = maxf(_pause_joy_cd - delta, 0.0)
		if _pause_joy_cd <= 0.0:
			var pads := MultiplatformInputOverlay.get_real_joypads()
			for dev in pads:
				var lx := Input.get_joy_axis(dev, JOY_AXIS_LEFT_X)
				var ly := Input.get_joy_axis(dev, JOY_AXIS_LEFT_Y)
				if absf(ly) > 0.55 and absf(ly) >= absf(lx):
					MultiplatformInputOverlay.record_joypad_activity(dev)
					_move_pause_row(1 if ly > 0.0 else -1)
					_pause_joy_cd = 0.18
					break
				elif absf(lx) > 0.55:
					MultiplatformInputOverlay.record_joypad_activity(dev)
					_adjust_pause_current_row(1 if lx > 0.0 else -1)
					_pause_joy_cd = 0.14
					break
	if _alert_timer > 0.0:
		_alert_timer -= delta
		if _alert_timer <= ALERT_FADE_OUT_SEC and not _alert_fading_out:
			_start_alert_fade_out()
		if _alert_timer <= 0.0:
			_alert_timer = 0.0
			if not _alert_fading_out and _alert_panel and (not _alert_tween or not _alert_tween.is_valid()):
				_alert_panel.visible = false
