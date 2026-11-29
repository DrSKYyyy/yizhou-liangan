class_name BattleHUD
extends CanvasLayer
## 《一舟两岸》完整对局 HUD（简洁古风深墨暗金样式）
## 显示：
## - 坚守倒计时 + 水流推进预警
## - 居民区防线 3 格心/盾耐久
## - 汤和次数血量
## - 北水闸耐久与状态
## - P2 当前选中提示与操作速查
## - 屏幕中上告警条（防线告急 / 俘虏倒计时 / 水流预警）
## - 胜利 / 失败结算面板与「再来一局」按钮

signal restart_requested()

var _timer_label: Label = null
var _current_label: Label = null
var _tanghe_hp_label: Label = null
var _defense_hp_label: Label = null
var _gate_status_label: Label = null
var _stats_label: Label = null
var _p2_hint_label: Label = null
var _alert_panel: PanelContainer = null
var _alert_label: Label = null
var _alert_timer: float = 0.0

var _result_overlay: ColorRect = null
var _result_title: Label = null
var _result_desc: Label = null
var _restart_btn: Button = null


func _ready() -> void:
	layer = 20
	_build_ui()


func _build_ui() -> void:
	var root := Control.new()
	root.name = "HUDRoot"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# ─── 左上角：汤和血量 & 居民区防线 ───
	var tl_panel := _make_dark_panel()
	tl_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	tl_panel.offset_left = 18
	tl_panel.offset_top = 16
	tl_panel.offset_right = 330
	tl_panel.offset_bottom = 112
	root.add_child(tl_panel)

	var tl_box := VBoxContainer.new()
	tl_box.add_theme_constant_override("separation", 6)
	tl_panel.add_child(tl_box)

	_tanghe_hp_label = _make_label("汤和血量：♥♥♥♥♥ (5/5)", 18, Color(1.0, 0.42, 0.38))
	tl_box.add_child(_tanghe_hp_label)

	_defense_hp_label = _make_label("居民区防线：■■■ (3/3)", 18, Color(0.45, 0.88, 1.0))
	tl_box.add_child(_defense_hp_label)

	# ─── 顶部中央：坚守倒计时 & 水流周期 ───
	var tc_panel := _make_dark_panel()
	tc_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	tc_panel.offset_left = -155
	tc_panel.offset_top = 14
	tc_panel.offset_right = 155
	tc_panel.offset_bottom = 98
	root.add_child(tc_panel)

	var tc_box := VBoxContainer.new()
	tc_box.alignment = BoxContainer.ALIGNMENT_CENTER
	tc_panel.add_child(tc_box)

	_timer_label = _make_label("坚守倒计时 03:00", 24, Color(1.0, 0.90, 0.56))
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tc_box.add_child(_timer_label)

	_current_label = _make_label("单向水流推进：7.5s", 14, Color(0.68, 0.90, 1.0))
	_current_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tc_box.add_child(_current_label)

	# ─── 右上角：北水闸状态 & 战场统计 ───
	var tr_panel := _make_dark_panel()
	tr_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tr_panel.offset_left = -320
	tr_panel.offset_top = 16
	tr_panel.offset_right = -18
	tr_panel.offset_bottom = 112
	root.add_child(tr_panel)

	var tr_box := VBoxContainer.new()
	tr_box.add_theme_constant_override("separation", 6)
	tr_panel.add_child(tr_box)

	_gate_status_label = _make_label("北水闸：[开启] 24/24", 17, Color(0.42, 0.94, 0.66))
	_gate_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tr_box.add_child(_gate_status_label)

	_stats_label = _make_label("己方船: 4  |  敌兵: 0  |  击杀: 0", 15, Color(0.88, 0.90, 0.94))
	_stats_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tr_box.add_child(_stats_label)

	# ─── 中上动态告警横幅 ───
	_alert_panel = _make_dark_panel(Color(0.32, 0.08, 0.06, 0.88), Color(1.0, 0.45, 0.25, 0.9))
	_alert_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_alert_panel.offset_left = -260
	_alert_panel.offset_top = 110
	_alert_panel.offset_right = 260
	_alert_panel.offset_bottom = 152
	_alert_panel.visible = false
	root.add_child(_alert_panel)

	_alert_label = _make_label("", 18, Color(1.0, 0.92, 0.72))
	_alert_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_alert_panel.add_child(_alert_label)

	# ─── 底部中央：P2 选中提示 & 双人操作速查 ───
	var bot_panel := _make_dark_panel()
	bot_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bot_panel.offset_left = -460
	bot_panel.offset_top = -84
	bot_panel.offset_right = 460
	bot_panel.offset_bottom = -14
	root.add_child(bot_panel)

	var bot_box := VBoxContainer.new()
	bot_box.alignment = BoxContainer.ALIGNMENT_CENTER
	bot_box.add_theme_constant_override("separation", 4)
	bot_panel.add_child(bot_box)

	_p2_hint_label = _make_label("P2 待命：左键点选【己方船 / 港湾小本营 / 跑路船手 / 北水闸】", 16, Color(0.56, 0.95, 0.78))
	_p2_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bot_box.add_child(_p2_hint_label)

	var quick_ref := _make_label(
		"P1(汤和): WASD移动 · Shift疾跑 · J挥剑 · I踢击/飞踢 · K跳 · L瞬步 · E控无主船(WASD划/Q旋)  |  P2(鼠标): 左键选/确认 · 滚轮旋船 · 右键选船手/开关闸/取消",
		13,
		Color(0.80, 0.84, 0.88)
	)
	quick_ref.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bot_box.add_child(quick_ref)

	# ─── 胜利/失败结算遮罩面板 ───
	_result_overlay = ColorRect.new()
	_result_overlay.name = "ResultOverlay"
	_result_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_overlay.color = Color(0.03, 0.04, 0.06, 0.76)
	_result_overlay.visible = false
	root.add_child(_result_overlay)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_overlay.add_child(center)

	var card := _make_dark_panel(Color(0.08, 0.09, 0.12, 0.96), Color(0.92, 0.76, 0.36, 0.95))
	card.custom_minimum_size = Vector2(460, 250)
	center.add_child(card)

	var card_box := VBoxContainer.new()
	card_box.alignment = BoxContainer.ALIGNMENT_CENTER
	card_box.add_theme_constant_override("separation", 16)
	card.add_child(card_box)

	_result_title = _make_label("守城大捷！", 34, Color(1.0, 0.88, 0.42))
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card_box.add_child(_result_title)

	_result_desc = _make_label("援军已至，永昌堡固若金汤。", 17, Color(0.90, 0.92, 0.95))
	_result_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card_box.add_child(_result_desc)

	_restart_btn = Button.new()
	_restart_btn.text = "再来一局"
	_restart_btn.custom_minimum_size = Vector2(180, 46)
	_restart_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_restart_btn.add_theme_font_size_override("font_size", 20)
	_restart_btn.pressed.connect(func() -> void:
		restart_requested.emit()
	)
	card_box.add_child(_restart_btn)


func _make_dark_panel(bg_col: Color = Color(0.06, 0.08, 0.11, 0.82), border_col: Color = Color(0.72, 0.62, 0.38, 0.65)) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_col
	sb.border_color = border_col
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	pc.add_theme_stylebox_override("panel", sb)
	return pc


func _make_label(txt: String, font_sz: int, col: Color) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", font_sz)
	l.add_theme_color_override("font_color", col)
	return l


# ─── 外部状态更新接口 ───

func update_countdown(remaining_sec: float, current_remaining_sec: float, current_warning: bool) -> void:
	if _timer_label:
		var secs := maxi(int(ceil(remaining_sec)), 0)
		var mm := secs / 60
		var ss := secs % 60
		_timer_label.text = "坚守倒计时 %02d:%02d" % [mm, ss]
	if _current_label:
		if current_warning:
			_current_label.text = "⚠ 水流即将下推 %.1fs" % maxf(current_remaining_sec, 0.0)
			_current_label.add_theme_color_override("font_color", Color(1.0, 0.82, 0.25))
		else:
			_current_label.text = "单向水流推进：%.1fs" % maxf(current_remaining_sec, 0.0)
			_current_label.add_theme_color_override("font_color", Color(0.68, 0.90, 1.0))


func update_tanghe_hp(hp: int, max_hp: int) -> void:
	if not _tanghe_hp_label:
		return
	var hearts := ""
	for i in range(max_hp):
		hearts += "♥" if i < hp else "♡"
	_tanghe_hp_label.text = "汤和血量：%s (%d/%d)" % [hearts, hp, max_hp]


func update_defense_hp(hp: int, max_hp: int) -> void:
	if not _defense_hp_label:
		return
	var shields := ""
	for i in range(max_hp):
		shields += "■" if i < hp else "□"
	_defense_hp_label.text = "居民区防线：%s (%d/%d)" % [shields, hp, max_hp]
	_defense_hp_label.add_theme_color_override("font_color", Color(1.0, 0.35, 0.28) if hp <= 1 else Color(0.45, 0.88, 1.0))


func update_watergate(hp: int, max_hp: int, is_open: bool, is_destroyed: bool) -> void:
	if not _gate_status_label:
		return
	if is_destroyed:
		_gate_status_label.text = "北水闸：[已毁常开] 0/%d" % max_hp
		_gate_status_label.add_theme_color_override("font_color", Color(1.0, 0.36, 0.28))
	else:
		var st := "开启" if is_open else "关闭"
		_gate_status_label.text = "北水闸：[%s] %d/%d" % [st, hp, max_hp]
		_gate_status_label.add_theme_color_override("font_color", Color(0.42, 0.94, 0.66) if is_open else Color(1.0, 0.86, 0.34))


func update_battle_stats(ally_boats: int, enemies_alive: int, kill_count: int) -> void:
	if _stats_label:
		_stats_label.text = "己方船: %d  |  敌兵: %d  |  击杀: %d" % [ally_boats, enemies_alive, kill_count]


func set_p2_hint(hint_text: String) -> void:
	if _p2_hint_label:
		_p2_hint_label.text = hint_text


func show_alert(msg: String, duration: float = 2.6) -> void:
	if not _alert_panel or not _alert_label:
		return
	_alert_label.text = msg
	_alert_panel.visible = true
	_alert_timer = maxf(duration, 0.5)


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


func _process(delta: float) -> void:
	if _alert_timer > 0.0:
		_alert_timer -= delta
		if _alert_timer <= 0.0 and _alert_panel:
			_alert_panel.visible = false
