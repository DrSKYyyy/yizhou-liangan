extends Node
## 《一舟两岸》正式古风标题主菜单
## 背景使用永昌堡 3D 实景（禁用对局逻辑与调试 HUD），前景叠加柔和暗角、主标题 Logo、
## 古风三态按钮与双人键位指南卷轴卡。

const BATTLE_MAP_SCENE_PATH := "res://scenes/yongchang_battle_map.tscn"
const TEX_LOGO := "res://assets/ui/logo_yizhou_liangan.png"
const TEX_PANEL_DARK_GOLD := "res://assets/ui/hud/panel_dark_gold_9patch.png"
const TEX_PANEL_SCROLL := "res://assets/ui/hud/panel_scroll_result_9patch.png"
const TEX_BTN_NORMAL := "res://assets/ui/hud/btn_normal.png"
const TEX_BTN_HOVER := "res://assets/ui/hud/btn_hover.png"
const TEX_BTN_PRESSED := "res://assets/ui/hud/btn_pressed.png"

@onready var _bg_map: Node3D = get_node_or_null("BackgroundMap")
@onready var _menu_layer: CanvasLayer = get_node_or_null("MenuLayer")

var _mute_btn: Button = null
var _story_tutorial_overlay: StoryAndTutorialOverlay = null
var _cam_sway_time: float = 0.0
var _in_battle_mode: bool = false
var _has_played_intro_once: bool = false
var _menu_buttons: Array[Button] = []
var _menu_focus_idx: int = 0
var _joy_nav_cd: float = 0.0


func _ready() -> void:
	_build_menu_ui()
	call_deferred("_setup_background_stage")


func _setup_background_stage() -> void:
	if _bg_map == null or not is_instance_valid(_bg_map):
		return
	if _bg_map.has_method("set_tanghe_control_mode"):
		_bg_map.call("set_tanghe_control_mode", false)
	if _bg_map.has_method("_hide_training_dummies"):
		_bg_map.call("_hide_training_dummies")
	var debug_hud := _bg_map.get_node_or_null("DebugHUD")
	if debug_hud is CanvasLayer:
		(debug_hud as CanvasLayer).visible = false
	_bg_map.set_process_unhandled_input(false)
	_bg_map.set_process_input(false)
	if _bg_map.has_method("_apply_preset"):
		_bg_map.call("_apply_preset", 0)


func _process(delta: float) -> void:
	if _in_battle_mode:
		return
	if _joy_nav_cd > 0.0:
		_joy_nav_cd = maxf(_joy_nav_cd - delta, 0.0)
	elif (_story_tutorial_overlay == null or not _story_tutorial_overlay.is_active()) and MultiplatformInputOverlay.has_any_real_gamepad():
		var pads := MultiplatformInputOverlay.get_real_joypads()
		var dev: int = pads[0]
		var ly := Input.get_joy_axis(dev, JOY_AXIS_LEFT_Y)
		if ly > 0.55:
			MultiplatformInputOverlay.record_joypad_activity(dev)
			_move_menu_focus(1)
			_joy_nav_cd = 0.22
		elif ly < -0.55:
			MultiplatformInputOverlay.record_joypad_activity(dev)
			_move_menu_focus(-1)
			_joy_nav_cd = 0.22
	if OS.has_feature("web"):
		return
	_cam_sway_time += delta
	if _bg_map != null and is_instance_valid(_bg_map):
		# 极柔和的古风实景镜头微摇（不干扰渲染性能，营造静谧水乡氛围）
		_bg_map.set("_cam_yaw_deg", sin(_cam_sway_time * 0.22) * 3.2)
		if _bg_map.has_method("_apply_camera_transform"):
			_bg_map.call("_apply_camera_transform")


func _unhandled_input(event: InputEvent) -> void:
	if _in_battle_mode:
		return
	if _story_tutorial_overlay != null and is_instance_valid(_story_tutorial_overlay) and _story_tutorial_overlay.is_active():
		return
	if event is InputEventJoypadButton and event.pressed:
		MultiplatformInputOverlay.record_joypad_activity((event as InputEventJoypadButton).device)
		var bi := (event as InputEventJoypadButton).button_index
		if bi == JOY_BUTTON_DPAD_UP:
			_move_menu_focus(-1)
			get_viewport().set_input_as_handled()
		elif bi == JOY_BUTTON_DPAD_DOWN:
			_move_menu_focus(1)
			get_viewport().set_input_as_handled()
		elif bi == JOY_BUTTON_A or bi == JOY_BUTTON_START:
			if _menu_focus_idx >= 0 and _menu_focus_idx < _menu_buttons.size():
				_menu_buttons[_menu_focus_idx].pressed.emit()
				get_viewport().set_input_as_handled()


func _refresh_menu_focus_visual() -> void:
	for i in range(_menu_buttons.size()):
		var b := _menu_buttons[i]
		var base_t := str(b.get_meta("base_text", b.text))
		if not b.has_meta("base_text"):
			b.set_meta("base_text", base_t)
		var sel := (i == _menu_focus_idx)
		b.text = ("▶ " + base_t + " ◀") if sel else base_t
		b.modulate = Color(1.20, 1.12, 0.88, 1.0) if sel else Color.WHITE


func _move_menu_focus(step: int) -> void:
	if _menu_buttons.is_empty():
		return
	_menu_focus_idx = (_menu_focus_idx + step + _menu_buttons.size()) % _menu_buttons.size()
	_menu_buttons[_menu_focus_idx].grab_focus()
	_refresh_menu_focus_visual()
	_play_click()


func _build_menu_ui() -> void:
	var layer_node := _menu_layer
	if layer_node == null:
		layer_node = CanvasLayer.new()
		layer_node.name = "MenuLayer"
		layer_node.layer = 10
		add_child(layer_node)
		_menu_layer = layer_node

	var root := Control.new()
	root.name = "MenuRoot"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer_node.add_child(root)

	# 柔和深墨暗角遮罩，衬托古风标题与按钮
	var vignette := ColorRect.new()
	vignette.name = "SoftBackdrop"
	vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	vignette.color = Color(0.03, 0.04, 0.06, 0.42)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(vignette)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)

	var main_col := VBoxContainer.new()
	main_col.alignment = BoxContainer.ALIGNMENT_CENTER
	main_col.add_theme_constant_override("separation", 18)
	center.add_child(main_col)

	# ─── 居中主标题 Logo ───
	var logo_tex := _load_tex(TEX_LOGO)
	if logo_tex != null:
		var logo_rect := TextureRect.new()
		logo_rect.name = "TitleLogo"
		logo_rect.texture = logo_tex
		logo_rect.custom_minimum_size = Vector2(560, 200)
		logo_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		logo_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		logo_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		logo_rect.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		main_col.add_child(logo_rect)
	else:
		var fallback_title := _make_label("一舟两岸", 56, Color(1.0, 0.90, 0.56))
		fallback_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		main_col.add_child(fallback_title)

	var subtitle_panel := PanelContainer.new()
	subtitle_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	subtitle_panel.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	subtitle_panel.add_theme_stylebox_override("panel", _make_9patch_style(
		TEX_PANEL_DARK_GOLD, 12, 24, 6,
		Color(0.06, 0.08, 0.10, 0.80), Color(0.76, 0.64, 0.36, 0.78)
	))
	main_col.add_child(subtitle_panel)

	var subtitle := _make_label("明嘉靖 · 温州永昌堡双人协防抗倭战", 16, Color(0.95, 0.89, 0.72))
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle_panel.add_child(subtitle)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 8)
	main_col.add_child(spacer)

	# ─── 按钮组 ───
	var btn_col := VBoxContainer.new()
	btn_col.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_col.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	btn_col.add_theme_constant_override("separation", 12)
	main_col.add_child(btn_col)

	_menu_buttons.clear()
	var start_btn := _make_styled_button("开始守城", Vector2(260, 54), 22)
	start_btn.pressed.connect(_on_start_pressed)
	btn_col.add_child(start_btn)
	_menu_buttons.append(start_btn)

	var guide_btn := _make_styled_button("双人操作指南", Vector2(260, 48), 19)
	guide_btn.pressed.connect(_on_guide_pressed)
	btn_col.add_child(guide_btn)
	_menu_buttons.append(guide_btn)

	_mute_btn = _make_styled_button(_get_mute_label(), Vector2(260, 48), 19)
	_mute_btn.pressed.connect(_on_mute_pressed)
	btn_col.add_child(_mute_btn)
	_menu_buttons.append(_mute_btn)

	if not OS.has_feature("web"):
		var quit_btn := _make_styled_button("退出游戏", Vector2(260, 46), 18)
		quit_btn.pressed.connect(_on_quit_pressed)
		btn_col.add_child(quit_btn)
		_menu_buttons.append(quit_btn)
	start_btn.call_deferred("grab_focus")

	# ─── 底部版本与操作简注 ───
	var is_touch_or_web := OS.has_feature("web") or OS.has_feature("android") or OS.has_feature("ios")
	var footer_txt := "横屏双人协作 · P1 汤和（键盘/摇杆/半透明按键） × P2 水军（鼠标/触屏直点）" if is_touch_or_web else "P1 键盘（汤和冲阵） × P2 鼠标（水军调舟） · 本地双人协作"
	var footer := _make_label(footer_txt, 13, Color(0.86, 0.84, 0.78, 0.88))
	footer.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	footer.offset_left = -360
	footer.offset_right = 360
	footer.offset_top = -36
	footer.offset_bottom = -12
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(footer)

	# ─── 共享古风叙事序幕与动态操作图鉴（点击开始守城直接秒开，零重加载） ───
	_story_tutorial_overlay = StoryAndTutorialOverlay.new()
	_story_tutorial_overlay.name = "MainMenuTutorialOverlay"
	add_child(_story_tutorial_overlay)
	_story_tutorial_overlay.intro_sequence_finished.connect(_on_menu_intro_finished)


func _on_start_pressed() -> void:
	_play_click()
	if _bg_map == null or not is_instance_valid(_bg_map) or not _bg_map.has_method("activate_battle_match_from_menu"):
		get_tree().change_scene_to_file(BATTLE_MAP_SCENE_PATH)
		return

	# 原地复用已加载并合批完成的永昌堡 3D 场景，彻底消除点击「开始守城」二次读图卡顿！
	_in_battle_mode = true
	set_process(false)
	if _menu_layer:
		_menu_layer.visible = false

	# 首次开局先秒开序幕（零建船、零着色器编译），序幕+图鉴完成后再原地激活对局总控
	if not _has_played_intro_once and _story_tutorial_overlay != null and is_instance_valid(_story_tutorial_overlay):
		_has_played_intro_once = true
		_story_tutorial_overlay.show_opening_prologue()
	else:
		_enter_battle_in_place()


func _on_menu_intro_finished() -> void:
	if not _in_battle_mode:
		return
	_enter_battle_in_place()


func _enter_battle_in_place() -> void:
	if _bg_map != null and is_instance_valid(_bg_map) and _bg_map.has_method("activate_battle_match_from_menu"):
		_bg_map.call("activate_battle_match_from_menu", Callable(self, "_on_return_from_battle"), _story_tutorial_overlay, true)


func _on_return_from_battle() -> void:
	_in_battle_mode = false
	if _bg_map != null and is_instance_valid(_bg_map) and _bg_map.has_method("deactivate_battle_match_to_menu"):
		_bg_map.call("deactivate_battle_match_to_menu")
	if _menu_layer:
		_menu_layer.visible = true
	set_process(true)


func _on_guide_pressed() -> void:
	_play_click()
	if _story_tutorial_overlay != null and is_instance_valid(_story_tutorial_overlay):
		_story_tutorial_overlay.show_tutorial_sheet(false)


func _on_mute_pressed() -> void:
	var am := get_node_or_null("/root/AudioManager")
	if am and am.has_method("toggle_mute"):
		am.call("toggle_mute")
	if _mute_btn:
		_mute_btn.text = _get_mute_label()
	_play_click()


func _on_quit_pressed() -> void:
	_play_click()
	get_tree().quit()


func _get_mute_label() -> String:
	var am := get_node_or_null("/root/AudioManager")
	if am and am.has_method("is_muted") and bool(am.call("is_muted")):
		return "开启音频"
	return "静音音频"


func _play_click() -> void:
	var am := get_node_or_null("/root/AudioManager")
	if am and am.has_method("play_sfx"):
		am.call("play_sfx", "ui_click", -2.0, 1.0)


func _load_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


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
		TEX_BTN_NORMAL, 12, 20, 8, Color(0.14, 0.12, 0.10, 0.92), Color(0.78, 0.64, 0.34, 0.90)
	))
	b.add_theme_stylebox_override("hover", _make_9patch_style(
		TEX_BTN_HOVER, 12, 20, 8, Color(0.22, 0.18, 0.12, 0.95), Color(0.98, 0.84, 0.46, 0.96)
	))
	b.add_theme_stylebox_override("pressed", _make_9patch_style(
		TEX_BTN_PRESSED, 12, 20, 8, Color(0.10, 0.08, 0.07, 0.96), Color(0.84, 0.66, 0.30, 0.96)
	))
	b.add_theme_stylebox_override("focus", _make_9patch_style(
		TEX_BTN_HOVER, 12, 20, 8, Color(0.24, 0.20, 0.12, 0.96), Color(1.0, 0.88, 0.44, 1.0)
	))
	return b


func _make_label(txt: String, font_sz: int, col: Color) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", font_sz)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.70))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	return l
