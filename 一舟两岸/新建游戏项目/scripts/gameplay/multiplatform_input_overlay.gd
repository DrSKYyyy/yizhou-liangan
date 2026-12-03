class_name MultiplatformInputOverlay
extends CanvasLayer
## 《一舟两岸》多端统一横屏操控层（手机/平板横屏半透明虚拟按键 + KTR2 掌机手柄/触屏 + 百度 H5 安全区适配）
## 职责：
## 1. PC 桌面键鼠未触发触屏且未插手柄时完全隐身，对原键鼠体验 0 侵入；
## 2. 手机/平板/Web 触屏横屏模式：左下角半透明 P1 虚拟摇杆（自动避让百度 App 左下角 86px 返回区）+ 右下角半透明矢量图标 P1 动作圆钮（剑/踢/跳/闪/舵/旋）；屏幕其余战场区域直接归 P2 单指点击、拖拽框选、长按 0.42s 触发右键（选船时右中浮现轻量左旋/右旋钮）；
## 3. KTR2 掌机 / 手柄：连接手柄时自动隐藏 P1 虚拟摇杆按键，P1 由实体左摇杆/十字键 + A/X/Y/B/L2/Select 操控，P2 可直接触屏点击或用右摇杆+R1/R2/L1 操控。

const LONG_PRESS_RIGHT_CLICK_SEC: float = 0.42
const TOUCH_DRAG_THRESHOLD_PX: float = 14.0
const GAMEPAD_DEADZONE: float = 0.22
const GAMEPAD_CURSOR_SPEED_PX: float = 680.0

## 全局真实手柄追踪：过滤系统虚拟/传感器/键盘假手柄，并仅当 2 支不同实体手柄均产生真实输入时才激活双手柄模式！
static var _active_joy_devices: Array[int] = []


static func is_phantom_joypad(dev: int) -> bool:
	var jname := Input.get_joy_name(dev).to_lower()
	if jname == "":
		return true
	for kw in ["fingerprint", "sensor", "touch", "mouse", "keyboard", "power", "volume", "gpio", "uinput", "virtual", "vjoy", "hid-compliant consumer", "system control"]:
		if kw in jname:
			return true
	return false


static func get_real_joypads() -> Array[int]:
	var connected := Input.get_connected_joypads()
	# 清理已断开的活跃手柄
	var pruned: Array[int] = []
	for d in _active_joy_devices:
		if d in connected and not is_phantom_joypad(d):
			pruned.append(d)
	_active_joy_devices = pruned

	var out: Array[int] = []
	for d in _active_joy_devices:
		out.append(d)
	for d in connected:
		if not (d in out) and not is_phantom_joypad(d):
			out.append(d)
	return out


static func record_joypad_activity(dev: int) -> void:
	if dev < 0 or is_phantom_joypad(dev):
		return
	var connected := Input.get_connected_joypads()
	if not (dev in connected):
		return
	if not (dev in _active_joy_devices):
		_active_joy_devices.append(dev)


static func has_any_real_gamepad() -> bool:
	return not get_real_joypads().is_empty()


static func is_dual_gamepad_active() -> bool:
	get_real_joypads()
	return _active_joy_devices.size() >= 2

var battle_map: Node3D = null
var match_manager: Node = null
var tanghe_actor: Node3D = null
var p2_commander: P2Commander = null
var hud: BattleHUD = null

var _draw_ctrl: Control = null
var _force_touch_sim: bool = false
var _touch_seen_runtime: bool = false
var _touch_ui_visible: bool = false
var _last_vp_size: Vector2 = Vector2.ZERO
var _last_has_gamepad: bool = false

# P1 虚拟摇杆状态（左下角半透明浮层）
var _joy_touch_idx: int = -1
var _joy_center: Vector2 = Vector2.ZERO
var _joy_radius: float = 64.0
var _joy_vec: Vector2 = Vector2.ZERO
var _joy_sprint: bool = false

# P1 虚拟按钮布局 [{id, icon, label, center, radius, touch_idx, highlight}]
var _p1_buttons: Array[Dictionary] = []
# P2 选船旋转浮钮 [{id, icon, label, center, radius, touch_idx}]
var _p2_rot_buttons: Array[Dictionary] = []

# P2 触屏单指交互（直接点击画面：轻点=左键、拖拽=框选、长按=右键）
var _p2_touch_idx: int = -1
var _p2_touch_start_pos: Vector2 = Vector2.ZERO
var _p2_touch_cur_pos: Vector2 = Vector2.ZERO
var _p2_touch_elapsed: float = 0.0
var _p2_touch_moved: bool = false
var _p2_touch_right_fired: bool = false

# 手柄 P2 虚拟光标状态（支持单手柄右摇杆+肩键，及双手柄 P2 左摇杆+ABXY 免肩键）
var _gp_cursor_pos: Vector2 = Vector2(640.0, 360.0)
var _gp_cursor_alpha: float = 0.0
var _gp_cursor_idle_timer: float = 0.0
var _gp_r1_held: bool = false
var _gp_r2_was_down: bool = false
var _gp_l1_was_down: bool = false
var _gp2_a_held: bool = false
var _last_boat_ctrl_visible: bool = false


func setup(p_map: Node3D, p_mgr: Node, p_tanghe: Node3D, p_p2: P2Commander, p_hud: BattleHUD) -> void:
	battle_map = p_map
	match_manager = p_mgr
	tanghe_actor = p_tanghe
	p2_commander = p_p2
	hud = p_hud
	if is_inside_tree():
		_refresh_layout(true)


func _ready() -> void:
	layer = 24
	process_mode = Node.PROCESS_MODE_PAUSABLE
	var args := OS.get_cmdline_user_args()
	_force_touch_sim = ("--simulate-mobile-touch" in args) or ("--simulate-mobile-portrait" in args)

	_draw_ctrl = _MultiplatformDrawCanvas.new()
	_draw_ctrl.name = "MultiplatformInputCanvas"
	_draw_ctrl.set_anchors_preset(Control.PRESET_FULL_RECT)
	_draw_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_draw_ctrl.set("owner_overlay", self)
	add_child(_draw_ctrl)

	if get_viewport() != null:
		_gp_cursor_pos = get_viewport().get_visible_rect().size * 0.5
		_refresh_layout(true)


func is_portrait_layout() -> bool:
	return false


func is_touch_ui_visible() -> bool:
	return _touch_ui_visible


func _is_gameplay_accepting_input() -> bool:
	if get_tree().paused:
		return false
	if hud != null and is_instance_valid(hud) and hud.is_pause_menu_open():
		return false
	if match_manager != null and is_instance_valid(match_manager):
		if not bool(match_manager.get("match_active")):
			return false
	return true


func _should_show_touch_controls(has_gamepad: bool) -> bool:
	if _force_touch_sim:
		return true
	# KTR2 掌机 / 实体手柄已连接时，P1 用实体按键更爽，隐藏半透明虚拟摇杆以免挡画面（P2 仍可随时直接点屏）
	if has_gamepad:
		return false
	return OS.has_feature("android") or OS.has_feature("ios") or DisplayServer.is_touchscreen_available() or _touch_seen_runtime


func _refresh_layout(force: bool = false) -> void:
	var vp := get_viewport()
	if vp == null:
		return
	var sz := vp.get_visible_rect().size
	var has_gp := has_any_real_gamepad()
	if not force and sz.is_equal_approx(_last_vp_size) and has_gp == _last_has_gamepad:
		return
	_last_vp_size = sz
	_last_has_gamepad = has_gp
	_touch_ui_visible = _should_show_touch_controls(has_gp)

	if battle_map != null and is_instance_valid(battle_map) and battle_map.has_method("set_portrait_layout_active"):
		battle_map.call("set_portrait_layout_active", false)
	if hud != null and is_instance_valid(hud) and hud.has_method("set_mobile_portrait_mode"):
		hud.call("set_mobile_portrait_mode", false)

	_p1_buttons.clear()
	_p2_rot_buttons.clear()

	# 横屏统一比例因子（以 1280×720 逻辑高为基准，自动适配各类手机/平板宽屏）
	var ui_scale := clampf(sz.y / 720.0, 0.62, 1.45)

	# 1. 左下角 P1 半透明虚拟摇杆（底部抬高避让百度 App 左下角 86px 退出区）
	_joy_radius = 66.0 * ui_scale
	_joy_center = Vector2(
		_joy_radius + 54.0 * ui_scale,
		sz.y - _joy_radius - 94.0 * ui_scale
	)

	# 2. 右下角 P1 半透明弧形矢量圆钮群（剑最大居主拇指位，周遭环绕踢/跳/闪/舵/旋）
	var btn_r := 37.0 * ui_scale
	var anchor_x := sz.x - btn_r - 36.0 * ui_scale
	var anchor_y := sz.y - btn_r - 44.0 * ui_scale
	var gap := btn_r * 2.25

	_p1_buttons.append({
		"id": "attack", "icon": "sword", "label": "剑",
		"center": Vector2(anchor_x - gap * 0.42, anchor_y - btn_r * 0.25),
		"radius": btn_r * 1.15, "touch_idx": -1, "highlight": false,
	})
	_p1_buttons.append({
		"id": "kick", "icon": "kick", "label": "踢",
		"center": Vector2(anchor_x - btn_r * 0.05, anchor_y - gap * 1.12),
		"radius": btn_r * 0.94, "touch_idx": -1, "highlight": false,
	})
	_p1_buttons.append({
		"id": "jump", "icon": "jump", "label": "跳",
		"center": Vector2(anchor_x - gap * 1.44, anchor_y + btn_r * 0.08),
		"radius": btn_r * 0.94, "touch_idx": -1, "highlight": false,
	})
	_p1_buttons.append({
		"id": "dodge", "icon": "dodge", "label": "闪",
		"center": Vector2(anchor_x - gap * 1.12, anchor_y - gap * 0.94),
		"radius": btn_r * 0.90, "touch_idx": -1, "highlight": false,
	})
	_p1_buttons.append({
		"id": "row_toggle", "icon": "oar", "label": "舵",
		"center": Vector2(anchor_x - gap * 2.08, anchor_y - gap * 0.62),
		"radius": btn_r * 0.82, "touch_idx": -1, "highlight": false,
	})
	_p1_buttons.append({
		"id": "row_rotate", "icon": "rotate", "label": "旋",
		"center": Vector2(anchor_x - gap * 1.98, anchor_y - gap * 1.56),
		"radius": btn_r * 0.80, "touch_idx": -1, "highlight": false,
	})

	# 3. P2 选船旋转浮钮（位于右侧中偏上，仅 P2 选中可控船时显示，绝不与 P1 按键重叠）
	var rot_r := 27.0 * ui_scale
	var rot_y := sz.y * 0.40
	_p2_rot_buttons.append({
		"id": "p2_rot_ccw", "icon": "rot_ccw", "label": "左旋",
		"center": Vector2(sz.x - rot_r * 3.55 - 16.0 * ui_scale, rot_y), "radius": rot_r, "touch_idx": -1,
	})
	_p2_rot_buttons.append({
		"id": "p2_rot_cw", "icon": "rot_cw", "label": "右旋",
		"center": Vector2(sz.x - rot_r - 16.0 * ui_scale, rot_y), "radius": rot_r, "touch_idx": -1,
	})

	if _draw_ctrl:
		_draw_ctrl.queue_redraw()


func _process(delta: float) -> void:
	_refresh_layout(false)
	var accepting := _is_gameplay_accepting_input()

	if not accepting:
		_release_virtual_inputs()
		if _draw_ctrl:
			_draw_ctrl.queue_redraw()
		return

	# 1. 处理 P2 触屏长按触发右键
	if _p2_touch_idx != -1 and not _p2_touch_moved and not _p2_touch_right_fired:
		_p2_touch_elapsed += delta
		if _p2_touch_elapsed >= LONG_PRESS_RIGHT_CLICK_SEC:
			_p2_touch_right_fired = true
			if p2_commander != null and is_instance_valid(p2_commander):
				p2_commander.handle_pointer_right_click(_p2_touch_cur_pos)

	# 2. 处理手柄双人/单人实时输入（左摇杆/D-Pad 控 P1，右摇杆+R1/R2 控 P2 光标）
	_poll_gamepad(delta)

	# 3. 合并虚拟摇杆与手柄左摇杆向量至汤和或临时控船
	var combined_dir := _joy_vec
	var combined_sprint := _joy_sprint
	var gp_move := _read_gamepad_p1_move()
	if gp_move.length_squared() > combined_dir.length_squared():
		combined_dir = gp_move
	if _read_gamepad_p1_sprint(gp_move):
		combined_sprint = true

	var in_rowing := _is_tanghe_rowing()
	if in_rowing:
		if is_instance_valid(tanghe_actor):
			tanghe_actor.set("external_move_dir", Vector2.ZERO)
			tanghe_actor.set("external_sprint", false)
		if match_manager != null and is_instance_valid(match_manager) and match_manager.has_method("set_external_rowing_dir"):
			match_manager.call("set_external_rowing_dir", combined_dir)
	else:
		if match_manager != null and is_instance_valid(match_manager) and match_manager.has_method("set_external_rowing_dir"):
			match_manager.call("set_external_rowing_dir", Vector2.ZERO)
		if is_instance_valid(tanghe_actor):
			tanghe_actor.set("external_move_dir", combined_dir)
			tanghe_actor.set("external_sprint", combined_sprint)

	# 4. 仅在状态发生变化/动态交互中按需重绘（静止帧零 2D 重绘开销）
	var need_redraw := false
	var can_row := _can_tanghe_enter_rowing() or in_rowing
	for b in _p1_buttons:
		var bid := str(b["id"])
		var prev_hi := bool(b.get("highlight", false))
		var new_hi := can_row if bid == "row_toggle" else (in_rowing if bid == "row_rotate" else prev_hi)
		if new_hi != prev_hi:
			b["highlight"] = new_hi
			need_redraw = true
	if _joy_touch_idx != -1 or _p2_touch_idx != -1 or _gp_cursor_alpha > 0.02:
		need_redraw = true
	var boat_ctrl_now := (p2_commander != null and is_instance_valid(p2_commander) and p2_commander.is_boat_control_active())
	if boat_ctrl_now != _last_boat_ctrl_visible:
		_last_boat_ctrl_visible = boat_ctrl_now
		need_redraw = true

	if need_redraw and _draw_ctrl:
		_draw_ctrl.queue_redraw()


func _release_virtual_inputs() -> void:
	_joy_touch_idx = -1
	_joy_vec = Vector2.ZERO
	_joy_sprint = false
	_gp_r1_held = false
	_gp2_a_held = false
	for b in _p1_buttons:
		b["touch_idx"] = -1
	for rb in _p2_rot_buttons:
		rb["touch_idx"] = -1
	if _p2_touch_idx != -1:
		_p2_touch_idx = -1
		if p2_commander != null and is_instance_valid(p2_commander):
			p2_commander.cancel_pointer_drag()
	if is_instance_valid(tanghe_actor):
		tanghe_actor.set("external_move_dir", Vector2.ZERO)
		tanghe_actor.set("external_sprint", false)
	if match_manager != null and is_instance_valid(match_manager) and match_manager.has_method("set_external_rowing_dir"):
		match_manager.call("set_external_rowing_dir", Vector2.ZERO)


func _is_tanghe_rowing() -> bool:
	if match_manager != null and is_instance_valid(match_manager) and match_manager.has_method("is_tanghe_rowing_mode"):
		return bool(match_manager.call("is_tanghe_rowing_mode"))
	return false


func _can_tanghe_enter_rowing() -> bool:
	if match_manager != null and is_instance_valid(match_manager) and match_manager.has_method("can_tanghe_enter_rowing"):
		return bool(match_manager.call("can_tanghe_enter_rowing"))
	return false


func _trigger_p1_action(action_id: String) -> void:
	if not _is_gameplay_accepting_input():
		return
	match action_id:
		"attack":
			if is_instance_valid(tanghe_actor) and tanghe_actor.has_method("trigger_attack"):
				tanghe_actor.call("trigger_attack")
		"kick":
			if is_instance_valid(tanghe_actor) and tanghe_actor.has_method("trigger_kick"):
				tanghe_actor.call("trigger_kick")
		"jump":
			if is_instance_valid(tanghe_actor) and tanghe_actor.has_method("trigger_jump"):
				tanghe_actor.call("trigger_jump")
		"dodge":
			if is_instance_valid(tanghe_actor) and tanghe_actor.has_method("trigger_dodge"):
				tanghe_actor.call("trigger_dodge")
		"row_toggle":
			if match_manager != null and is_instance_valid(match_manager) and match_manager.has_method("toggle_tanghe_temp_rowing"):
				match_manager.call("toggle_tanghe_temp_rowing")
		"row_rotate":
			if match_manager != null and is_instance_valid(match_manager) and match_manager.has_method("trigger_tanghe_temp_rotate"):
				match_manager.call("trigger_tanghe_temp_rotate")


func _is_point_on_p1_control(pos: Vector2) -> bool:
	if not _touch_ui_visible:
		return false
	if pos.distance_to(_joy_center) <= _joy_radius * 1.48:
		return true
	for b in _p1_buttons:
		var bid := str(b["id"])
		if bid == "row_rotate" and not _is_tanghe_rowing():
			continue
		if pos.distance_to(b["center"] as Vector2) <= float(b["radius"]) + 10.0:
			return true
	return false


func _input(event: InputEvent) -> void:
	if not _is_gameplay_accepting_input():
		return

	# 1. 触屏多点事件处理（手机/平板横屏半透明 P1 按键 + P2 直接点击画面）
	if event is InputEventScreenTouch:
		if not _touch_seen_runtime:
			_touch_seen_runtime = true
			_refresh_layout(true)
		_handle_screen_touch(event as InputEventScreenTouch)
		return
	if event is InputEventScreenDrag:
		_handle_screen_drag(event as InputEventScreenDrag)
		return

	# 2. 触屏模拟调试模式允许电脑鼠标直接点击半透明虚拟摇杆与按钮
	if _force_touch_sim and event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and (mb.pressed and _is_point_on_p1_control(mb.position) or (not mb.pressed and _joy_touch_idx == 99)):
			var fake_touch := InputEventScreenTouch.new()
			fake_touch.index = 99
			fake_touch.pressed = mb.pressed
			fake_touch.position = mb.position
			_handle_screen_touch(fake_touch)
			get_viewport().set_input_as_handled()
			return
	if _force_touch_sim and event is InputEventMouseMotion and _joy_touch_idx == 99:
		var mm := event as InputEventMouseMotion
		var fake_drag := InputEventScreenDrag.new()
		fake_drag.index = 99
		fake_drag.position = mm.position
		_handle_screen_drag(fake_drag)
		get_viewport().set_input_as_handled()
		return

	# 3. 手柄按键事件（先记录真实实体手柄活动；仅当 2 支不同实体手柄均产生输入后才进入双手柄模式）
	if event is InputEventJoypadMotion:
		var jm := event as InputEventJoypadMotion
		if absf(jm.axis_value) >= 0.45:
			record_joypad_activity(jm.device)
		return
	if event is InputEventJoypadButton:
		var jb := event as InputEventJoypadButton
		if jb.pressed:
			record_joypad_activity(jb.device)
		var pads := get_real_joypads()
		var dual_now := is_dual_gamepad_active()
		var is_p2_pad := (dual_now and pads.size() >= 2 and jb.device == pads[1])
		if is_p2_pad:
			_handle_p2_gamepad_button(jb)
			return
		if not jb.pressed:
			return
		match jb.button_index:
			JOY_BUTTON_A:
				_trigger_p1_action("jump")
				get_viewport().set_input_as_handled()
			JOY_BUTTON_X:
				_trigger_p1_action("attack")
				get_viewport().set_input_as_handled()
			JOY_BUTTON_Y:
				_trigger_p1_action("kick")
				get_viewport().set_input_as_handled()
			JOY_BUTTON_B:
				_trigger_p1_action("dodge")
				get_viewport().set_input_as_handled()
			JOY_BUTTON_BACK, JOY_BUTTON_LEFT_STICK:
				_trigger_p1_action("row_toggle")
				get_viewport().set_input_as_handled()
			JOY_BUTTON_RIGHT_STICK:
				if (not dual_now) and p2_commander != null and is_instance_valid(p2_commander):
					if p2_commander.is_boat_control_active():
						p2_commander.step_rotation_preview(-1)
					else:
						p2_commander.handle_pointer_right_click(_gp_cursor_pos)
					get_viewport().set_input_as_handled()


func _handle_p2_gamepad_button(jb: InputEventJoypadButton) -> void:
	## 双手柄模式 P2（2 号手柄）：免肩键！左摇杆移光标 + A 左键(按住框选) / B 右键(取消或派人) / X 左旋 / Y 右旋
	if p2_commander == null or not is_instance_valid(p2_commander):
		return
	match jb.button_index:
		JOY_BUTTON_A:
			_gp_cursor_alpha = 1.0
			_gp_cursor_idle_timer = 0.0
			if jb.pressed and not _gp2_a_held:
				_gp2_a_held = true
				p2_commander.handle_pointer_left_down(_gp_cursor_pos)
			elif not jb.pressed and _gp2_a_held:
				_gp2_a_held = false
				p2_commander.handle_pointer_left_up(_gp_cursor_pos)
			get_viewport().set_input_as_handled()
		JOY_BUTTON_B:
			if jb.pressed:
				_gp_cursor_alpha = 1.0
				_gp_cursor_idle_timer = 0.0
				p2_commander.handle_pointer_right_click(_gp_cursor_pos)
			get_viewport().set_input_as_handled()
		JOY_BUTTON_X:
			if jb.pressed and p2_commander.is_boat_control_active():
				_gp_cursor_alpha = 1.0
				_gp_cursor_idle_timer = 0.0
				p2_commander.step_rotation_preview(1)
			get_viewport().set_input_as_handled()
		JOY_BUTTON_Y:
			if jb.pressed and p2_commander.is_boat_control_active():
				_gp_cursor_alpha = 1.0
				_gp_cursor_idle_timer = 0.0
				p2_commander.step_rotation_preview(-1)
			get_viewport().set_input_as_handled()


func _handle_screen_touch(ev: InputEventScreenTouch) -> void:
	var pos := ev.position
	var idx := ev.index
	if ev.pressed:
		# 0. 最高优先：放行/响应右上角「暂停」按钮，避免被 P2 战场点击拦截吃掉！
		if hud != null and is_instance_valid(hud) and hud.has_method("is_point_on_mobile_pause_button"):
			if bool(hud.call("is_point_on_mobile_pause_button", pos)):
				hud.toggle_pause_menu()
				get_viewport().set_input_as_handled()
				return

		# A. 检查 P2 选船旋船浮钮（仅选船时激活）
		if p2_commander != null and is_instance_valid(p2_commander) and p2_commander.is_boat_control_active():
			if _touch_ui_visible or OS.has_feature("android") or OS.has_feature("ios") or OS.has_feature("web"):
				for rb in _p2_rot_buttons:
					if pos.distance_to(rb["center"] as Vector2) <= float(rb["radius"]) + 10.0:
						rb["touch_idx"] = idx
						p2_commander.step_rotation_preview(1 if str(rb["id"]) == "p2_rot_ccw" else -1)
						if _draw_ctrl:
							_draw_ctrl.queue_redraw()
						get_viewport().set_input_as_handled()
						return

		# B. 半透明悬浮 P1 动作圆钮与左下虚拟摇杆（仅命中控件圆区时拦截，不挡画面其他位置）
		if _touch_ui_visible:
			for b in _p1_buttons:
				var bid := str(b["id"])
				if bid == "row_rotate" and not _is_tanghe_rowing():
					continue
				if pos.distance_to(b["center"] as Vector2) <= float(b["radius"]) + 10.0:
					b["touch_idx"] = idx
					_trigger_p1_action(bid)
					if _draw_ctrl:
						_draw_ctrl.queue_redraw()
					get_viewport().set_input_as_handled()
					return

			if _joy_touch_idx == -1 and pos.distance_to(_joy_center) <= _joy_radius * 1.48:
				_joy_touch_idx = idx
				_update_joystick_from_pos(pos)
				if _draw_ctrl:
					_draw_ctrl.queue_redraw()
				get_viewport().set_input_as_handled()
				return

		# C. 屏幕其余全部区域直接归 P2 触屏指挥（单指点击、拖拽框选、长按右键）
		if _p2_touch_idx == -1 and p2_commander != null and is_instance_valid(p2_commander):
			_p2_touch_idx = idx
			_p2_touch_start_pos = pos
			_p2_touch_cur_pos = pos
			_p2_touch_elapsed = 0.0
			_p2_touch_moved = false
			_p2_touch_right_fired = false
			p2_commander.handle_pointer_left_down(pos)
			get_viewport().set_input_as_handled()
	else:
		# 释放虚拟摇杆
		if idx == _joy_touch_idx:
			_joy_touch_idx = -1
			_joy_vec = Vector2.ZERO
			_joy_sprint = false
			if _draw_ctrl:
				_draw_ctrl.queue_redraw()
			get_viewport().set_input_as_handled()
			return
		# 释放 P1 虚拟按钮
		for b in _p1_buttons:
			if int(b["touch_idx"]) == idx:
				b["touch_idx"] = -1
				if _draw_ctrl:
					_draw_ctrl.queue_redraw()
				get_viewport().set_input_as_handled()
				return
		# 释放 P2 旋船浮钮
		for rb in _p2_rot_buttons:
			if int(rb["touch_idx"]) == idx:
				rb["touch_idx"] = -1
				if _draw_ctrl:
					_draw_ctrl.queue_redraw()
				get_viewport().set_input_as_handled()
				return
		# 释放 P2 战场手指
		if idx == _p2_touch_idx:
			_p2_touch_idx = -1
			if p2_commander != null and is_instance_valid(p2_commander):
				if _p2_touch_right_fired:
					p2_commander.cancel_pointer_drag()
				else:
					p2_commander.handle_pointer_left_up(pos)
			if _draw_ctrl:
				_draw_ctrl.queue_redraw()
			get_viewport().set_input_as_handled()


func _handle_screen_drag(ev: InputEventScreenDrag) -> void:
	var idx := ev.index
	var pos := ev.position
	if idx == _joy_touch_idx:
		_update_joystick_from_pos(pos)
		get_viewport().set_input_as_handled()
		return
	if idx == _p2_touch_idx:
		_p2_touch_cur_pos = pos
		if not _p2_touch_moved and _p2_touch_start_pos.distance_to(pos) >= TOUCH_DRAG_THRESHOLD_PX:
			_p2_touch_moved = true
		if not _p2_touch_right_fired and p2_commander != null and is_instance_valid(p2_commander):
			p2_commander.handle_pointer_motion(pos)
		get_viewport().set_input_as_handled()


func _update_joystick_from_pos(pos: Vector2) -> void:
	var diff := pos - _joy_center
	var dist := diff.length()
	if dist < 6.0:
		_joy_vec = Vector2.ZERO
		_joy_sprint = false
		return
	var norm_mag := clampf(dist / maxf(_joy_radius, 1.0), 0.0, 1.0)
	_joy_vec = (diff / dist) * norm_mag
	_joy_sprint = norm_mag >= 0.84


func _read_gamepad_p1_move() -> Vector2:
	var pads := get_real_joypads()
	if pads.is_empty():
		return Vector2.ZERO
	var dev: int = pads[0]
	var lx := Input.get_joy_axis(dev, JOY_AXIS_LEFT_X)
	var ly := Input.get_joy_axis(dev, JOY_AXIS_LEFT_Y)
	var v := Vector2(lx, ly)
	if v.length() < GAMEPAD_DEADZONE:
		v = Vector2.ZERO
	var dx := 0.0
	var dy := 0.0
	if Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_LEFT):
		dx -= 1.0
	if Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_RIGHT):
		dx += 1.0
	if Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_UP):
		dy -= 1.0
	if Input.is_joy_button_pressed(dev, JOY_BUTTON_DPAD_DOWN):
		dy += 1.0
	if absf(dx) > 0.1 or absf(dy) > 0.1:
		return Vector2(dx, dy).normalized()
	return v


func _read_gamepad_p1_sprint(move_v: Vector2) -> bool:
	var pads := get_real_joypads()
	if pads.is_empty():
		return false
	var dev: int = pads[0]
	var l2 := Input.get_joy_axis(dev, JOY_AXIS_TRIGGER_LEFT)
	return l2 > 0.35 or move_v.length() >= 0.85


func _poll_gamepad(delta: float) -> void:
	var pads := get_real_joypads()
	if pads.is_empty():
		_gp_cursor_alpha = move_toward(_gp_cursor_alpha, 0.0, delta * 3.0)
		return
	var dev: int = pads[0]
	var dual_mode := is_dual_gamepad_active() and pads.size() >= 2
	var vp := get_viewport()
	if vp == null:
		return
	var vp_sz := vp.get_visible_rect().size

	# P2 光标移动：双手柄模式由 2 号手柄左摇杆/十字键驱动（无需肩键）；单手柄模式由 1 号手柄右摇杆驱动
	var cv := Vector2.ZERO
	if dual_mode:
		var dev2: int = pads[1]
		var p2x := Input.get_joy_axis(dev2, JOY_AXIS_LEFT_X)
		var p2y := Input.get_joy_axis(dev2, JOY_AXIS_LEFT_Y)
		cv = Vector2(p2x, p2y)
		if cv.length() < GAMEPAD_DEADZONE:
			cv = Vector2.ZERO
		var d2x := 0.0
		var d2y := 0.0
		if Input.is_joy_button_pressed(dev2, JOY_BUTTON_DPAD_LEFT): d2x -= 1.0
		if Input.is_joy_button_pressed(dev2, JOY_BUTTON_DPAD_RIGHT): d2x += 1.0
		if Input.is_joy_button_pressed(dev2, JOY_BUTTON_DPAD_UP): d2y -= 1.0
		if Input.is_joy_button_pressed(dev2, JOY_BUTTON_DPAD_DOWN): d2y += 1.0
		if absf(d2x) > 0.1 or absf(d2y) > 0.1:
			cv = Vector2(d2x, d2y).normalized()
	else:
		var rx := Input.get_joy_axis(dev, JOY_AXIS_RIGHT_X)
		var ry := Input.get_joy_axis(dev, JOY_AXIS_RIGHT_Y)
		cv = Vector2(rx, ry)

	if cv.length() >= GAMEPAD_DEADZONE:
		var mag := clampf((cv.length() - GAMEPAD_DEADZONE) / (1.0 - GAMEPAD_DEADZONE), 0.0, 1.0)
		_gp_cursor_pos += cv.normalized() * (mag * GAMEPAD_CURSOR_SPEED_PX * delta)
		_gp_cursor_pos.x = clampf(_gp_cursor_pos.x, 8.0, vp_sz.x - 8.0)
		_gp_cursor_pos.y = clampf(_gp_cursor_pos.y, 8.0, vp_sz.y - 8.0)
		_gp_cursor_alpha = 1.0
		_gp_cursor_idle_timer = 0.0
		if p2_commander != null and is_instance_valid(p2_commander):
			p2_commander.handle_pointer_motion(_gp_cursor_pos)
	else:
		_gp_cursor_idle_timer += delta
		if _gp_cursor_idle_timer > 4.0 and not _gp_r1_held and not _gp2_a_held:
			_gp_cursor_alpha = move_toward(_gp_cursor_alpha, 0.0, delta * 2.0)

	# 1 号手柄 L1：汤和控船态旋转 90°（单手柄模式非控船时也兼顾 P2 旋船）
	var l1_now := Input.is_joy_button_pressed(dev, JOY_BUTTON_LEFT_SHOULDER)
	if l1_now and not _gp_l1_was_down:
		if _is_tanghe_rowing():
			_trigger_p1_action("row_rotate")
		elif (not dual_mode) and p2_commander != null and is_instance_valid(p2_commander) and p2_commander.is_boat_control_active():
			p2_commander.step_rotation_preview(1)
	_gp_l1_was_down = l1_now

	if dual_mode:
		# 双手柄模式下 P2 完全交由 2 号手柄左摇杆 + ABXY 面板键，不再抢占 1 号手柄 R1/R2
		_gp_r1_held = false
		_gp_r2_was_down = false
		return

	# 单手柄模式：R1 = P2 左键（单击选船/确认，按住推右摇杆=框选），R2 = P2 右键（取消 / 船手转移）
	var r1_now := Input.is_joy_button_pressed(dev, JOY_BUTTON_RIGHT_SHOULDER)
	if r1_now and not _gp_r1_held:
		_gp_r1_held = true
		_gp_cursor_alpha = 1.0
		_gp_cursor_idle_timer = 0.0
		if p2_commander != null and is_instance_valid(p2_commander):
			p2_commander.handle_pointer_left_down(_gp_cursor_pos)
	elif not r1_now and _gp_r1_held:
		_gp_r1_held = false
		if p2_commander != null and is_instance_valid(p2_commander):
			p2_commander.handle_pointer_left_up(_gp_cursor_pos)

	var r2_now := Input.get_joy_axis(dev, JOY_AXIS_TRIGGER_RIGHT) > 0.45
	if r2_now and not _gp_r2_was_down:
		_gp_cursor_alpha = 1.0
		_gp_cursor_idle_timer = 0.0
		if p2_commander != null and is_instance_valid(p2_commander):
			p2_commander.handle_pointer_right_click(_gp_cursor_pos)
	_gp_r2_was_down = r2_now


func draw_overlay(canvas: Control) -> void:
	var font := ThemeDB.fallback_font

	# 1. 横屏半透明悬浮 P1 摇杆与矢量圆钮（绝不铺底托盘、不挡 HD-2D 河道画面）
	if _touch_ui_visible:
		_draw_virtual_joystick(canvas)
		for b in _p1_buttons:
			var bid := str(b["id"])
			if bid == "row_rotate" and not _is_tanghe_rowing():
				continue
			_draw_icon_button(canvas, b, font)

	# 2. P2 选船旋船半透明浮钮（触屏/移动端选船时可见）
	if p2_commander != null and is_instance_valid(p2_commander) and p2_commander.is_boat_control_active():
		if _touch_ui_visible or OS.has_feature("android") or OS.has_feature("ios") or OS.has_feature("web"):
			for rb in _p2_rot_buttons:
				_draw_icon_button(canvas, rb, font)

	# 3. P2 触屏长按右键金色蓄力环反馈
	if _p2_touch_idx != -1 and not _p2_touch_moved and not _p2_touch_right_fired and _p2_touch_elapsed > 0.10:
		var frac := clampf((_p2_touch_elapsed - 0.10) / maxf(LONG_PRESS_RIGHT_CLICK_SEC - 0.10, 0.05), 0.0, 1.0)
		canvas.draw_arc(_p2_touch_cur_pos, 26.0, -PI * 0.5, -PI * 0.5 + TAU * frac, 24, Color(1.0, 0.84, 0.32, 0.90), 3.2, true)

	# 4. 手柄 P2 暗金准星光标
	if _gp_cursor_alpha > 0.02:
		var a := _gp_cursor_alpha
		var c := _gp_cursor_pos
		canvas.draw_circle(c, 13.0, Color(0.06, 0.08, 0.12, 0.45 * a))
		canvas.draw_arc(c, 13.0, 0.0, TAU, 24, Color(0.96, 0.82, 0.36, 0.95 * a), 2.2, true)
		canvas.draw_line(c + Vector2(-18.0, 0.0), c + Vector2(-6.0, 0.0), Color(0.42, 0.96, 0.88, 0.95 * a), 2.0)
		canvas.draw_line(c + Vector2(6.0, 0.0), c + Vector2(18.0, 0.0), Color(0.42, 0.96, 0.88, 0.95 * a), 2.0)
		canvas.draw_line(c + Vector2(0.0, -18.0), c + Vector2(0.0, -6.0), Color(0.42, 0.96, 0.88, 0.95 * a), 2.0)
		canvas.draw_line(c + Vector2(0.0, 6.0), c + Vector2(0.0, 18.0), Color(0.42, 0.96, 0.88, 0.95 * a), 2.0)
		canvas.draw_circle(c, 2.5, Color(1.0, 0.94, 0.64, a))


func _draw_virtual_joystick(canvas: Control) -> void:
	var c := _joy_center
	var r := _joy_radius
	var active := (_joy_touch_idx != -1)
	var a_mul := 0.86 if active else 0.46

	var ring_col := Color(0.38, 0.96, 0.86, 0.92 * a_mul) if _joy_sprint else Color(0.90, 0.74, 0.38, 0.84 * a_mul)
	canvas.draw_circle(c, r, Color(0.05, 0.07, 0.10, 0.50 * a_mul))
	canvas.draw_arc(c, r, 0.0, TAU, 36, ring_col, 2.4 if active else 1.8, true)
	canvas.draw_arc(c, r * 0.54, 0.0, TAU, 24, Color(0.84, 0.72, 0.42, 0.34 * a_mul), 1.1, true)

	# 四向小箭头刻度
	var arrow_col := Color(0.96, 0.88, 0.68, 0.65 * a_mul)
	var dirs: Array[Vector2] = [Vector2(0, -1), Vector2(0, 1), Vector2(-1, 0), Vector2(1, 0)]
	for dir in dirs:
		var p: Vector2 = c + dir * (r - 10.0)
		var side: Vector2 = Vector2(-dir.y, dir.x) * 4.2
		canvas.draw_colored_polygon(PackedVector2Array([p + dir * 4.8, p - dir * 1.8 + side, p - dir * 1.8 - side]), arrow_col)

	var knob_pos := c + _joy_vec * (r * 0.68)
	var knob_r := r * 0.36
	var knob_col := Color(0.36, 0.92, 0.84, 0.95 * a_mul) if _joy_sprint else Color(0.96, 0.80, 0.42, 0.92 * a_mul)
	canvas.draw_circle(knob_pos, knob_r, Color(0.12, 0.11, 0.09, 0.64 * a_mul))
	canvas.draw_arc(knob_pos, knob_r, 0.0, TAU, 24, knob_col, 2.2, true)
	canvas.draw_circle(knob_pos, knob_r * 0.36, knob_col)


func _draw_icon_button(canvas: Control, b: Dictionary, font: Font) -> void:
	var c: Vector2 = b["center"] as Vector2
	var r: float = float(b["radius"])
	var pressed: bool = int(b.get("touch_idx", -1)) != -1
	var hi: bool = bool(b.get("highlight", false))
	var icon_name: String = str(b.get("icon", ""))
	var lbl: String = str(b.get("label", ""))

	var a_mul := 0.90 if pressed else (0.76 if hi else 0.48)
	var bg_col := Color(0.24, 0.19, 0.11, 0.68 * a_mul) if pressed else (
		Color(0.18, 0.15, 0.09, 0.62 * a_mul) if hi else Color(0.06, 0.08, 0.12, 0.56 * a_mul)
	)
	var border_col := Color(1.0, 0.90, 0.48, 0.98 * a_mul) if (pressed or hi) else Color(0.88, 0.74, 0.40, 0.88 * a_mul)
	var ic_col := Color(1.0, 0.96, 0.82, 0.98 * minf(a_mul + 0.18, 1.0))

	canvas.draw_circle(c, r, bg_col)
	canvas.draw_arc(c, r, 0.0, TAU, 28, border_col, 2.4 if (pressed or hi) else 1.7, true)

	# 清晰简洁的矢量动作图标（居上偏中，下方留给精简汉字标签）
	var ic := c + Vector2(0.0, -4.0)
	var s := r * 0.42
	match icon_name:
		"sword":
			canvas.draw_line(ic + Vector2(-s * 0.85, s * 0.85), ic + Vector2(s * 0.95, -s * 0.95), ic_col, 2.8, true)
			canvas.draw_line(ic + Vector2(-s * 0.58, s * 0.12), ic + Vector2(-s * 0.12, s * 0.58), border_col, 2.4, true)
			canvas.draw_circle(ic + Vector2(-s * 0.85, s * 0.85), 2.2, border_col)
		"kick":
			canvas.draw_line(ic + Vector2(-s * 0.8, s * 0.35), ic + Vector2(s * 0.25, -s * 0.15), ic_col, 2.8, true)
			canvas.draw_line(ic + Vector2(s * 0.25, -s * 0.15), ic + Vector2(s * 0.85, -s * 0.45), ic_col, 3.2, true)
			canvas.draw_arc(ic + Vector2(s * 0.35, -s * 0.2), s * 0.65, -0.9, 0.9, 10, Color(1.0, 0.64, 0.28, ic_col.a), 2.0, true)
		"jump":
			canvas.draw_polyline(PackedVector2Array([
				ic + Vector2(-s * 0.65, s * 0.15), ic + Vector2(0.0, -s * 0.65), ic + Vector2(s * 0.65, s * 0.15)
			]), ic_col, 2.6, true)
			canvas.draw_polyline(PackedVector2Array([
				ic + Vector2(-s * 0.48, s * 0.62), ic + Vector2(0.0, s * 0.05), ic + Vector2(s * 0.48, s * 0.62)
			]), border_col, 2.0, true)
		"dodge":
			var cyan := Color(0.56, 0.96, 1.0, ic_col.a)
			canvas.draw_line(ic + Vector2(-s * 0.8, -s * 0.45), ic + Vector2(s * 0.7, -s * 0.45), cyan, 2.2, true)
			canvas.draw_line(ic + Vector2(-s * 0.45, 0.0), ic + Vector2(s * 0.9, 0.0), ic_col, 2.6, true)
			canvas.draw_line(ic + Vector2(-s * 0.8, s * 0.45), ic + Vector2(s * 0.5, s * 0.45), cyan, 2.2, true)
		"oar":
			canvas.draw_arc(ic, s * 0.58, 0.0, TAU, 16, ic_col, 2.0, true)
			for i in range(4):
				var ang := float(i) * PI * 0.25
				var d := Vector2(cos(ang), sin(ang)) * (s * 0.92)
				canvas.draw_line(ic - d, ic + d, ic_col, 1.7, true)
			canvas.draw_circle(ic, 2.4, border_col)
		"rotate", "rot_ccw", "rot_cw":
			var cw := (icon_name == "rot_cw")
			canvas.draw_arc(ic, s * 0.66, -2.4 if not cw else -0.7, 0.7 if not cw else 2.4, 16, ic_col, 2.2, true)
			var tip := ic + (Vector2(-s * 0.55, -s * 0.42) if not cw else Vector2(s * 0.55, -s * 0.42))
			canvas.draw_circle(tip, 2.8, border_col)

	if font and lbl != "":
		var fs := clampi(int(round(r * 0.34)), 12, 24)
		canvas.draw_string(
			font,
			Vector2(c.x - r, c.y + r * 0.68),
			lbl,
			HORIZONTAL_ALIGNMENT_CENTER,
			r * 2.0,
			fs,
			Color(1.0, 0.95, 0.80, ic_col.a)
		)


class _MultiplatformDrawCanvas extends Control:
	var owner_overlay: MultiplatformInputOverlay = null

	func _draw() -> void:
		if owner_overlay != null and is_instance_valid(owner_overlay):
			owner_overlay.draw_overlay(self)
