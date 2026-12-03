class_name StoryAndTutorialOverlay
extends CanvasLayer
## 《一舟两岸》古风叙事序幕、一页式动态动画双人操作图鉴与「守·望」升华终幕
## 纯独立 CanvasLayer（layer = 30，PROCESS_MODE_ALWAYS），零侵入核心玩法逻辑：
## 1. show_opening_prologue()：古风文字开场序幕（点题「守」），支持点击/空格逐段加速或一键跳过；
## 2. show_tutorial_sheet(is_pre_battle)：一页式左右分栏双人操作图鉴，内嵌 6 组 60fps 2D 动态示意动画 + 简明文字；
## 3. show_ending_epilogue(victory, reason, kills, elapsed)：古风结局升华（点题「守」与「望」及代代坚守之太平盛世，附史实创作小注）。

signal intro_sequence_finished
signal tutorial_closed
signal restart_requested
signal return_to_menu_requested

const TEX_PANEL_DARK_GOLD := "res://assets/ui/hud/panel_dark_gold_9patch.png"
const TEX_PANEL_SCROLL := "res://assets/ui/hud/panel_scroll_result_9patch.png"
const TEX_BTN_NORMAL := "res://assets/ui/hud/btn_normal.png"
const TEX_BTN_HOVER := "res://assets/ui/hud/btn_hover.png"
const TEX_BTN_PRESSED := "res://assets/ui/hud/btn_pressed.png"

enum Mode {
	NONE,
	PROLOGUE,
	TUTORIAL,
	EPILOGUE,
}

var _mode: int = Mode.NONE
var _pre_battle_mode: bool = false
var _root: Control = null

# 开场序幕节点
var _prologue_box: ColorRect = null
var _prologue_lines: Array[Label] = []
var _prologue_step: int = 0
var _prologue_next_btn: Button = null
var _prologue_tween: Tween = null

# 一页式动态动画图鉴节点
var _tutorial_box: ColorRect = null
var _tutorial_action_btn: Button = null
var _tut_p1_title_lbl: Label = null
var _tut_p2_title_lbl: Label = null
var _tut_desc_labels: Dictionary = {} # anim_id -> Label

# 结局终幕节点
var _epilogue_box: ColorRect = null
var _epilogue_title: Label = null
var _epilogue_sub: Label = null
var _epilogue_lines: Array[Label] = []
var _epilogue_stats: Label = null
var _epilogue_note: Label = null
var _epilogue_tween: Tween = null
var _epilogue_buttons: Array[Button] = []
var _epilogue_focus_idx: int = 0
var _suspended_3d_for_overlay: bool = false


## 真实游戏实机特写循环序列帧播放器（10fps 丝滑循环，零视频解码开销；若图集缺失则自动回退 2D 示意）
class _TutorialAnimCanvas:
	extends Control

	const CLIP_DIR := "res://assets/ui/tutorial_clips/"
	const CLIP_FRAME_W: float = 240.0
	const CLIP_FRAME_H: float = 135.0
	const CLIP_FPS: float = 10.0

	var anim_id: String = ""
	var _t: float = 0.0
	var _strip_tex: Texture2D = null
	var _tex_loaded: bool = false
	var _cols: int = 1
	var _rows: int = 1
	var _frame_count: int = 1
	var _last_drawn_idx: int = -1

	func _ready() -> void:
		custom_minimum_size = Vector2(196, 110)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip_contents = true

	func _ensure_texture_loaded() -> void:
		if _tex_loaded:
			return
		_tex_loaded = true
		var clip_path := "%s%s.png" % [CLIP_DIR, anim_id]
		if ResourceLoader.exists(clip_path):
			_strip_tex = load(clip_path) as Texture2D
			if _strip_tex != null:
				_cols = maxi(int(round(_strip_tex.get_width() / CLIP_FRAME_W)), 1)
				_rows = maxi(int(round(_strip_tex.get_height() / CLIP_FRAME_H)), 1)
				_frame_count = maxi(_cols * _rows, 1)

	func _process(delta: float) -> void:
		if is_visible_in_tree():
			_ensure_texture_loaded()
			_t = fmod(_t + delta, 1000.0)
			var idx := int(floor(_t * CLIP_FPS)) % maxi(_frame_count, 1)
			if idx != _last_drawn_idx:
				_last_drawn_idx = idx
				queue_redraw()

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w <= 4.0 or h <= 4.0:
			return

		if _strip_tex != null and _frame_count > 0:
			var idx := int(floor(_t * CLIP_FPS)) % _frame_count
			var col := idx % maxi(_cols, 1)
			var row := idx / maxi(_cols, 1)
			var src := Rect2(float(col) * CLIP_FRAME_W, float(row) * CLIP_FRAME_H, CLIP_FRAME_W, CLIP_FRAME_H)
			draw_texture_rect_region(_strip_tex, Rect2(0.0, 0.0, w, h), src)
			# 古风暗金双线画框 + 右下角微小进度细条
			draw_rect(Rect2(1.0, 1.0, w - 2.0, h - 2.0), Color(0.84, 0.68, 0.36, 0.90), false, 2.0)
			var prog := float(idx + 1) / float(_frame_count)
			draw_rect(Rect2(2.0, h - 4.0, (w - 4.0) * prog, 2.5), Color(1.0, 0.88, 0.48, 0.78), true)
			return

		# 兜底：若图集缺失则绘制简约青碧底色
		draw_rect(Rect2(0.0, 0.0, w, h), Color(0.07, 0.21, 0.24, 1.0), true)
		draw_rect(Rect2(1.0, 1.0, w - 2.0, h - 2.0), Color(0.76, 0.62, 0.34, 0.72), false, 1.5)


func _ready() -> void:
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	hide_all()


func _unhandled_input(event: InputEvent) -> void:
	if _mode == Mode.NONE:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kc := (event as InputEventKey).keycode
		if _mode == Mode.PROLOGUE and (kc == KEY_SPACE or kc == KEY_ENTER or kc == KEY_KP_ENTER):
			_advance_prologue()
			get_viewport().set_input_as_handled()
		elif _mode == Mode.PROLOGUE and kc == KEY_ESCAPE:
			_on_prologue_skip()
			get_viewport().set_input_as_handled()
		elif _mode == Mode.TUTORIAL and (kc == KEY_ESCAPE or kc == KEY_SPACE or kc == KEY_ENTER):
			_on_tutorial_confirm()
			get_viewport().set_input_as_handled()
	elif event is InputEventJoypadButton and event.pressed:
		MultiplatformInputOverlay.record_joypad_activity((event as InputEventJoypadButton).device)
		var bi := (event as InputEventJoypadButton).button_index
		if _mode == Mode.PROLOGUE:
			if bi == JOY_BUTTON_A or bi == JOY_BUTTON_START:
				_advance_prologue()
				get_viewport().set_input_as_handled()
			elif bi == JOY_BUTTON_B:
				_on_prologue_skip()
				get_viewport().set_input_as_handled()
		elif _mode == Mode.TUTORIAL:
			if bi == JOY_BUTTON_A or bi == JOY_BUTTON_B or bi == JOY_BUTTON_START:
				_on_tutorial_confirm()
				get_viewport().set_input_as_handled()
		elif _mode == Mode.EPILOGUE:
			if bi == JOY_BUTTON_DPAD_LEFT or bi == JOY_BUTTON_DPAD_RIGHT:
				if not _epilogue_buttons.is_empty():
					_epilogue_focus_idx = (_epilogue_focus_idx + 1) % _epilogue_buttons.size()
					_epilogue_buttons[_epilogue_focus_idx].grab_focus()
					_refresh_epilogue_focus_visual()
				get_viewport().set_input_as_handled()
			elif bi == JOY_BUTTON_A or bi == JOY_BUTTON_START:
				if _epilogue_focus_idx >= 0 and _epilogue_focus_idx < _epilogue_buttons.size():
					_epilogue_buttons[_epilogue_focus_idx].pressed.emit()
				get_viewport().set_input_as_handled()
			elif bi == JOY_BUTTON_B:
				hide_all()
				return_to_menu_requested.emit()
				get_viewport().set_input_as_handled()


func _refresh_epilogue_focus_visual() -> void:
	for i in range(_epilogue_buttons.size()):
		var b := _epilogue_buttons[i]
		var base_t := str(b.get_meta("base_text", b.text))
		if not b.has_meta("base_text"):
			b.set_meta("base_text", base_t)
		var sel := (i == _epilogue_focus_idx)
		b.text = ("▶ " + base_t + " ◀") if sel else base_t
		b.modulate = Color(1.26, 1.18, 0.86, 1.0) if sel else Color.WHITE


func _exit_tree() -> void:
	_set_compat_3d_suspended(false)


func _is_compat_or_mobile() -> bool:
	return (
		RenderingServer.get_current_rendering_method() == "gl_compatibility"
		or OS.has_feature("web")
		or OS.has_feature("android")
		or OS.has_feature("ios")
	)


func _set_compat_3d_suspended(suspend: bool) -> void:
	if not _is_compat_or_mobile():
		return
	var vp := get_viewport()
	if vp == null:
		return
	if suspend:
		if not _suspended_3d_for_overlay:
			_suspended_3d_for_overlay = true
			vp.disable_3d = true
	else:
		if _suspended_3d_for_overlay:
			_suspended_3d_for_overlay = false
			vp.disable_3d = false


func is_active() -> bool:
	return _mode != Mode.NONE


func hide_all() -> void:
	_mode = Mode.NONE
	if _prologue_box:
		_prologue_box.visible = false
	if _tutorial_box:
		_tutorial_box.visible = false
	if _epilogue_box:
		_epilogue_box.visible = false
	_set_compat_3d_suspended(false)


func show_opening_prologue() -> void:
	hide_all()
	_mode = Mode.PROLOGUE
	_pre_battle_mode = true
	_prologue_step = 0
	_set_compat_3d_suspended(true)
	if _prologue_box:
		_prologue_box.color = Color(0.025, 0.032, 0.048, 1.0 if _suspended_3d_for_overlay else 0.90)
		_prologue_box.visible = true
	for lbl in _prologue_lines:
		lbl.modulate.a = 0.0
	if _prologue_next_btn:
		_prologue_next_btn.text = "继续阅读"
	_reveal_prologue_step(0)


func show_tutorial_sheet(is_pre_battle: bool) -> void:
	hide_all()
	_mode = Mode.TUTORIAL
	_pre_battle_mode = is_pre_battle
	_refresh_tutorial_platform_texts()
	_set_compat_3d_suspended(true)
	if _tutorial_box:
		_tutorial_box.color = Color(0.025, 0.032, 0.048, 1.0 if _suspended_3d_for_overlay else 0.90)
		_tutorial_box.visible = true
	if _tutorial_action_btn:
		_tutorial_action_btn.text = "已晓军令 · 立即守城" if is_pre_battle else "返回"


func _get_active_input_profile() -> String:
	## 自动区分多端操控文案：gamepad(KTR2掌机/手柄) / touch(手机/平板/触屏) / web_hybrid(桌面网页兼顾触屏与键鼠) / desktop(PC键鼠)
	if MultiplatformInputOverlay.has_any_real_gamepad():
		return "gamepad"
	if OS.has_feature("android") or OS.has_feature("ios") or DisplayServer.is_touchscreen_available():
		return "touch"
	if OS.has_feature("web"):
		return "web_hybrid"
	return "desktop"


func _refresh_tutorial_platform_texts() -> void:
	var prof := _get_active_input_profile()
	var p1_title := "玩家一 · 汤和（键盘前线）"
	var p2_title := "玩家二 · 水师（鼠标全局）"
	var descs := {
		"p1_combat": "WASD 移动 · J 挥剑 · I 踢击 · K 跳跃 · L 闪避\nShift+WASD 疾跑起跳按 I 凌空飞踢落水！",
		"p1_temp_boat": "击杀敌船手后小船转中立，站上按 E\n可临时控船（WASD 划行 / Q 转向 90°）。",
		"p1_potion": "落水扣血并岸边复活；斩敌/击落敌兵\n掉落青玉药包，踏上即刻回血。",
		"p2_camp": "左键点击东西青石营地派船手登船，\n白旗中立小船即转为海青己方船。",
		"p2_boat_ctrl": "左键选船滑行 · 滚轮 90° 旋船\n右键点己方船直派船手 · 拖拽框选调人。",
		"p2_ram_big": "指挥小船侧撞敌方 2×4 大船削耐久直至沉没！\n严防敌船完整越过底部红线。",
	}
	if prof == "gamepad":
		var dual_gp := MultiplatformInputOverlay.is_dual_gamepad_active()
		p1_title = "玩家一 · 汤和（1号手柄）" if dual_gp else "玩家一 · 汤和（单手柄模式）"
		p2_title = "玩家二 · 水师（2号手柄 · 免肩键）" if dual_gp else "玩家二 · 水师（单手柄紧凑 / 可触屏）"
		descs["p1_combat"] = "左摇杆/十字键移动（推满或 L2 疾跑）\nX 挥剑 · Y 踢击/飞踢 · A 跳跃 · B 瞬步！"
		descs["p1_temp_boat"] = "敌船转中立后，站上按 Select(视图键) 或 L3(按下左摇杆)\n临时控船（左摇杆沿轴划行 / L1 旋转 90°）。"
		if dual_gp:
			descs["p2_camp"] = "2号手柄左摇杆移光标 + A 键点营地派人，\n白旗中立小船即转为海青己方船（无需肩键）。"
			descs["p2_boat_ctrl"] = "左摇杆选中 · A 左键/按住框选 · B 右键派人\nX 逆时针旋船 · Y 顺时针旋船（双手柄完全解放！）"
		else:
			descs["p2_camp"] = "单手柄可用右摇杆+R1（或直接触屏）点营地，\n接入第2支手柄按任意键即自动解放 P2 面板键！"
			descs["p2_boat_ctrl"] = "单手柄(较紧凑)：右摇杆移光标 · R1左键/R2右键/L1旋船\n推荐双手柄：2号手柄左摇杆 + ABXY 轻松免肩键！"
	elif prof == "touch":
		p1_title = "玩家一 · 汤和（横屏半透明按键）"
		p2_title = "玩家二 · 水师（直接点击画面）"
		descs["p1_combat"] = "左下摇杆移动（推满疾跑）· 右下「剑/踢/跳/闪」\n疾跑起跳点「踢」凌空飞踢击落敌兵！"
		descs["p1_temp_boat"] = "击杀敌船手后小船转中立，站上点「舵」\n进入临时控船（摇杆划行 / 点「旋」90°）。"
		descs["p2_camp"] = "直接点击东西两岸青石营地派船手登船，\n白旗中立小船即转为海青己方船。"
		descs["p2_boat_ctrl"] = "直接点船滑行 · 选船后点右侧「左旋/右旋」\n滑动拖框调人 · 长按 0.4s 触发右键派人。"
	elif prof == "web_hybrid":
		p1_title = "玩家一 · 汤和（键盘 / 触屏摇杆）"
		p2_title = "玩家二 · 水师（鼠标 / 直接点屏）"
		descs["p1_combat"] = "WASD+Shift / 触屏摇杆 · J/剑 · I/踢 · K/跳 · L/闪\n疾跑起跳按 I（或点「踢」）凌空飞踢！"
		descs["p1_temp_boat"] = "中立小船上按 E（或点「舵」）临时控船，\nWASD/摇杆沿轴划行，Q/「旋」旋转 90°。"
		descs["p2_boat_ctrl"] = "左键/点屏选船滑行 · 滚轮或「左旋/右旋」旋船\n右键/长按派人 · 拖拽框选调动水手。"

	if _tut_p1_title_lbl != null:
		_tut_p1_title_lbl.text = p1_title
	if _tut_p2_title_lbl != null:
		_tut_p2_title_lbl.text = p2_title
	for k in descs.keys():
		var lbl := _tut_desc_labels.get(k, null) as Label
		if lbl != null:
			lbl.text = str(descs[k])


func show_ending_epilogue(victory: bool, reason_text: String, kill_count: int, elapsed_sec: float) -> void:
	hide_all()
	_mode = Mode.EPILOGUE
	_set_compat_3d_suspended(true)
	if _epilogue_box:
		_epilogue_box.color = Color(0.025, 0.032, 0.048, 1.0 if _suspended_3d_for_overlay else 0.90)
		_epilogue_box.visible = true
	_epilogue_focus_idx = 0
	if not _epilogue_buttons.is_empty():
		_epilogue_buttons[0].call_deferred("grab_focus")
	_refresh_epilogue_focus_visual()

	if _epilogue_title:
		_epilogue_title.text = "守城大捷 · 永昌落成" if victory else "北闸暂失 · 薪火未熄"
		_epilogue_title.add_theme_color_override("font_color", Color(1.0, 0.88, 0.44) if victory else Color(1.0, 0.40, 0.30))
	if _epilogue_sub:
		_epilogue_sub.text = "— 一舟守两岸 · 万代望山河 —" if victory else "— 重整舟师 · 再守永昌 —"

	var texts: Array[String] = []
	if victory:
		texts = [
			"三刻死守，北水闸安然无恙，永昌堡石城终于合拢。晨雾散尽，内河两岸重燃炊烟灯火。",
			"四百余载光阴流转，昔日抗倭水渠化作今日温州龙湾静谧水乡；宁村汤和公香火绵延，永昌古堡至今静静伫立。",
			"昔日以一舟「守」两岸，今朝凭薪火「望」山河——人间每一寸太平盛世，皆赖一代又一代人的接续坚守。",
		]
	else:
		texts = [
			reason_text,
			"潮声未息，石城犹在。汤和与两岸水师仍立于渠畔，只待重整旗鼓、再联舟阵。",
			"一舟虽微，聚两岸同心则成铜墙铁壁；再守一回，必能护得永昌平安！",
		]

	for i in range(_epilogue_lines.size()):
		var lbl := _epilogue_lines[i]
		lbl.text = texts[i] if i < texts.size() else ""
		lbl.modulate.a = 0.0

	if _epilogue_stats:
		_epilogue_stats.text = "坚守时长：%d 秒   |   击溃倭寇：%d 名" % [int(elapsed_sec), kill_count]
	if _epilogue_note:
		_epilogue_note.visible = victory

	if _epilogue_tween and _epilogue_tween.is_valid():
		_epilogue_tween.kill()
	_epilogue_tween = create_tween()
	for lbl in _epilogue_lines:
		_epilogue_tween.tween_property(lbl, "modulate:a", 1.0, 0.65).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_epilogue_tween.tween_interval(0.18)


func _reveal_prologue_step(idx: int) -> void:
	if _prologue_tween and _prologue_tween.is_valid():
		_prologue_tween.kill()
	_prologue_tween = create_tween()
	for i in range(idx, _prologue_lines.size()):
		var lbl := _prologue_lines[i]
		_prologue_tween.tween_property(lbl, "modulate:a", 1.0, 0.72).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_prologue_tween.tween_callback(func() -> void:
			_prologue_step = i + 1
			if _prologue_step >= _prologue_lines.size() and _prologue_next_btn:
				_prologue_next_btn.text = "展开双人操作图解 →"
		)
		_prologue_tween.tween_interval(0.28)


func _advance_prologue() -> void:
	if _prologue_step < _prologue_lines.size():
		if _prologue_tween and _prologue_tween.is_valid():
			_prologue_tween.kill()
		for lbl in _prologue_lines:
			lbl.modulate.a = 1.0
		_prologue_step = _prologue_lines.size()
		if _prologue_next_btn:
			_prologue_next_btn.text = "展开双人操作图解 →"
	else:
		show_tutorial_sheet(true)


func _on_prologue_skip() -> void:
	show_tutorial_sheet(true)


func _on_tutorial_confirm() -> void:
	var was_pre := _pre_battle_mode
	hide_all()
	if was_pre:
		intro_sequence_finished.emit()
	else:
		tutorial_closed.emit()


# ─── UI 构建 ───

func _build_ui() -> void:
	_root = Control.new()
	_root.name = "StoryTutorialRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_build_prologue_ui()
	_build_tutorial_ui()
	_build_epilogue_ui()


func _build_prologue_ui() -> void:
	_prologue_box = ColorRect.new()
	_prologue_box.name = "PrologueOverlay"
	_prologue_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	_prologue_box.color = Color(0.025, 0.032, 0.048, 0.90)
	_prologue_box.visible = false
	_root.add_child(_prologue_box)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_prologue_box.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(840, 470)
	card.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	card.add_theme_stylebox_override("panel", _make_9patch_style(
		TEX_PANEL_SCROLL, 24, 48, 34,
		Color(0.07, 0.075, 0.095, 0.97), Color(0.86, 0.70, 0.34, 0.95)
	))
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 20)
	card.add_child(vbox)

	var era := _make_label("嘉靖三十七年（一五五八） · 温州龙湾永昌堡", 17, Color(0.86, 0.74, 0.44))
	era.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(era)

	var title := _make_label("序 · 一舟守两岸", 34, Color(1.0, 0.90, 0.52))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	var story_paragraphs := [
		"嘉靖年间，倭患频仍，龙湾义士筑永昌堡以护乡里。城墙未合之际，倭船已循内河直逼北水闸，两岸生民危在旦夕。",
		"千钧一发之时，百年前曾于宁村筑城御倭的明初名将汤和跨越岁月显灵驰援，执刃登舟，独当北闸前锋。",
		"一人冲阵破敌，两岸水师调舟接应——以一舟之力「守」两岸灯火，死守三刻，待堡成退敌、望山河永安！",
	]
	_prologue_lines.clear()
	for p_txt in story_paragraphs:
		var lbl := _make_label(p_txt, 19, Color(0.95, 0.92, 0.84))
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.custom_minimum_size = Vector2(720, 0)
		vbox.add_child(lbl)
		_prologue_lines.append(lbl)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 6)
	vbox.add_child(spacer)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 20)
	vbox.add_child(btn_row)

	_prologue_next_btn = _make_styled_button("继续阅读", Vector2(210, 44), 17)
	_prologue_next_btn.pressed.connect(_advance_prologue)
	btn_row.add_child(_prologue_next_btn)

	var skip_btn := _make_styled_button("跳过序幕", Vector2(130, 44), 16)
	skip_btn.pressed.connect(_on_prologue_skip)
	btn_row.add_child(skip_btn)


func _build_tutorial_ui() -> void:
	_tutorial_box = ColorRect.new()
	_tutorial_box.name = "TutorialOverlay"
	_tutorial_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tutorial_box.color = Color(0.02, 0.03, 0.045, 0.84)
	_tutorial_box.visible = false
	_root.add_child(_tutorial_box)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tutorial_box.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(1150, 645)
	card.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	card.add_theme_stylebox_override("panel", _make_9patch_style(
		TEX_PANEL_SCROLL, 24, 24, 16,
		Color(0.075, 0.08, 0.10, 0.97), Color(0.90, 0.74, 0.36, 0.96)
	))
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 12)
	card.add_child(vbox)

	var head := _make_label("双人协防军令图解（一页速览）", 26, Color(1.0, 0.90, 0.48))
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(head)

	var cols := HBoxContainer.new()
	cols.alignment = BoxContainer.ALIGNMENT_CENTER
	cols.add_theme_constant_override("separation", 22)
	vbox.add_child(cols)

	# 左栏：玩家 1 汤和
	var p1_col := _make_role_column("p1", "玩家一 · 汤和（键盘前线）", Color(1.0, 0.72, 0.44), [
		["p1_combat", "斩击与疾跑飞踢", "WASD 移动 · J 挥剑 · I 踢击 · K 跳跃 · L 闪避\nShift+WASD 疾跑起跳按 I 凌空飞踢落水！"],
		["p1_temp_boat", "无主小船临时划行", "击杀敌船手后小船转中立，站上按 E\n可临时控船（WASD 划行 / Q 转向）。"],
		["p1_potion", "防落水与拾药回血", "落水扣血并岸边复活；斩敌/击落敌兵\n掉落青玉药包，踏上即刻回血。"],
	])
	cols.add_child(p1_col)

	# 右栏：玩家 2 水师
	var p2_col := _make_role_column("p2", "玩家二 · 水师（鼠标全局）", Color(0.56, 0.94, 1.0), [
		["p2_camp", "营地派人 · 掌舵接管", "左键点击东西青石营地派船手登船，\n白旗中立小船即转为海青己方船。"],
		["p2_boat_ctrl", "移船 · 旋船 · 右键直派", "左键选船滑行 · 滚轮 90° 旋船\n右键点己方船直派船手 · 拖拽框选调人。"],
		["p2_ram_big", "小船撞大船 · 守警戒线", "指挥小船侧撞敌方 2×4 大船削耐久直至沉没！\n严防敌船完整越过底部红线。"],
	])
	cols.add_child(p2_col)
	_refresh_tutorial_platform_texts()

	var goal_lbl := _make_label("★ 守城目标：双人配合死守 3 分钟（180 秒），保护汤和存活且底部防线不归零即获大捷！", 14, Color(1.0, 0.90, 0.62))
	goal_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(goal_lbl)

	var btn_box := HBoxContainer.new()
	btn_box.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(btn_box)

	_tutorial_action_btn = _make_styled_button("已晓军令 · 立即守城", Vector2(240, 44), 18)
	_tutorial_action_btn.pressed.connect(_on_tutorial_confirm)
	btn_box.add_child(_tutorial_action_btn)


func _make_role_column(role_key: String, col_title: String, title_col: Color, items: Array) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(536, 480)
	panel.add_theme_stylebox_override("panel", _make_9patch_style(
		TEX_PANEL_DARK_GOLD, 12, 12, 10,
		Color(0.055, 0.07, 0.095, 0.92), Color(0.76, 0.62, 0.34, 0.78)
	))

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	panel.add_child(vb)

	var tl := _make_label(col_title, 18, title_col)
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(tl)
	if role_key == "p1":
		_tut_p1_title_lbl = tl
	elif role_key == "p2":
		_tut_p2_title_lbl = tl

	var sp := HSeparator.new()
	vb.add_child(sp)

	for item in items:
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_BEGIN
		row.add_theme_constant_override("separation", 12)
		vb.add_child(row)

		var anim := _TutorialAnimCanvas.new()
		anim.anim_id = str(item[0])
		row.add_child(anim)

		var text_vb := VBoxContainer.new()
		text_vb.alignment = BoxContainer.ALIGNMENT_CENTER
		text_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text_vb.add_theme_constant_override("separation", 4)
		row.add_child(text_vb)

		var h_lbl := _make_label(str(item[1]), 15, Color(1.0, 0.90, 0.58))
		text_vb.add_child(h_lbl)

		var d_lbl := _make_label(str(item[2]), 13, Color(0.90, 0.90, 0.86))
		d_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		text_vb.add_child(d_lbl)
		_tut_desc_labels[str(item[0])] = d_lbl

	return panel


func _build_epilogue_ui() -> void:
	_epilogue_box = ColorRect.new()
	_epilogue_box.name = "EpilogueOverlay"
	_epilogue_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	_epilogue_box.color = Color(0.02, 0.028, 0.045, 0.88)
	_epilogue_box.visible = false
	_root.add_child(_epilogue_box)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_epilogue_box.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(860, 510)
	card.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	card.add_theme_stylebox_override("panel", _make_9patch_style(
		TEX_PANEL_SCROLL, 24, 48, 30,
		Color(0.075, 0.08, 0.10, 0.97), Color(0.92, 0.76, 0.36, 0.96)
	))
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 16)
	card.add_child(vbox)

	_epilogue_title = _make_label("守城大捷 · 永昌落成", 34, Color(1.0, 0.88, 0.44))
	_epilogue_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_epilogue_title)

	_epilogue_sub = _make_label("— 一舟守两岸 · 万代望山河 —", 17, Color(0.88, 0.78, 0.52))
	_epilogue_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_epilogue_sub)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	_epilogue_lines.clear()
	for i in range(3):
		var lbl := _make_label("", 18 if i < 2 else 19, Color(0.95, 0.92, 0.84) if i < 2 else Color(1.0, 0.92, 0.62))
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.custom_minimum_size = Vector2(740, 0)
		vbox.add_child(lbl)
		_epilogue_lines.append(lbl)

	_epilogue_stats = _make_label("", 15, Color(0.70, 0.92, 0.98))
	_epilogue_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_epilogue_stats)

	_epilogue_note = _make_label(
		"史实小注：明洪武年间汤和筑宁村卫城御倭、嘉靖三十七年温州龙湾建永昌堡抗倭皆为史实；本作跨时空驰援与水渠攻防系围绕「守·望」主题之艺术创作。",
		12,
		Color(0.76, 0.74, 0.68, 0.88)
	)
	_epilogue_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_epilogue_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_epilogue_note.custom_minimum_size = Vector2(740, 0)
	vbox.add_child(_epilogue_note)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 20)
	vbox.add_child(btn_row)

	_epilogue_buttons.clear()
	_epilogue_focus_idx = 0
	var again_btn := _make_styled_button("再守一局", Vector2(168, 44), 17)
	again_btn.focus_mode = Control.FOCUS_ALL
	again_btn.pressed.connect(func() -> void:
		hide_all()
		restart_requested.emit()
	)
	btn_row.add_child(again_btn)
	_epilogue_buttons.append(again_btn)

	var menu_btn := _make_styled_button("返回主菜单", Vector2(168, 44), 17)
	menu_btn.focus_mode = Control.FOCUS_ALL
	menu_btn.pressed.connect(func() -> void:
		hide_all()
		return_to_menu_requested.emit()
	)
	btn_row.add_child(menu_btn)
	_epilogue_buttons.append(menu_btn)


func _load_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


func _make_9patch_style(tex_path: String, tex_margin: int, content_h: int, content_v: int, fallback_bg: Color, fallback_border: Color) -> StyleBox:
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
	sb.set_corner_radius_all(6)
	sb.content_margin_left = float(content_h)
	sb.content_margin_right = float(content_h)
	sb.content_margin_top = float(content_v)
	sb.content_margin_bottom = float(content_v)
	return sb


func _make_styled_button(txt: String, min_size: Vector2, font_size: int) -> Button:
	var btn := Button.new()
	btn.text = txt
	btn.custom_minimum_size = min_size
	btn.focus_mode = Control.FOCUS_NONE
	btn.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_color_override("font_color", Color(0.98, 0.92, 0.76))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.97, 0.84))
	btn.add_theme_color_override("font_pressed_color", Color(0.94, 0.82, 0.56))
	btn.add_theme_stylebox_override("normal", _make_9patch_style(TEX_BTN_NORMAL, 10, 14, 8, Color(0.20, 0.16, 0.12, 0.96), Color(0.84, 0.68, 0.36, 0.92)))
	btn.add_theme_stylebox_override("hover", _make_9patch_style(TEX_BTN_HOVER, 10, 14, 8, Color(0.30, 0.23, 0.16, 0.98), Color(1.0, 0.84, 0.44, 0.98)))
	btn.add_theme_stylebox_override("pressed", _make_9patch_style(TEX_BTN_PRESSED, 10, 14, 8, Color(0.14, 0.11, 0.08, 0.98), Color(0.88, 0.72, 0.38, 0.96)))
	btn.add_theme_stylebox_override("focus", _make_9patch_style(TEX_BTN_HOVER, 10, 14, 8, Color(0.32, 0.25, 0.16, 0.98), Color(1.0, 0.90, 0.48, 1.0)))
	return btn


func _make_label(txt: String, font_size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0.03, 0.03, 0.04, 0.95))
	l.add_theme_constant_override("outline_size", 2)
	return l
