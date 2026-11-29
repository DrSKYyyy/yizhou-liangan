@tool
class_name GridBuilderDock
extends PanelContainer
## 地图编辑器停靠面板：分类标签页、搜索、缩略图卡片、高度预设、模式切换与规则快捷微调

signal rescan_requested()
signal config_changed()

var _config: GridBuilderConfig
var _controller: GridViewportController
var _thumb_gen: GridThumbnailGenerator
var _all_rules: Array[PlaceableRule] = []
var _filtered_rules: Array[PlaceableRule] = []
var _categories: Array[String] = [] # 第 0 项固定为 "" 代表全部
var _thumbnail_cache: Dictionary = {} # asset_id -> Texture2D
var _updating_ui: bool = false

# 顶部工具栏控件
var _btn_place: Button
var _btn_erase: Button
var _btn_off: Button
var _btn_rotate: Button
var _btn_rescan: Button

var _opt_snap_mode: OptionButton
var _opt_height_preset: OptionButton
var _spin_height_y: SpinBox

# 搜索与分类控件
var _search_edit: LineEdit
var _category_tabs: TabBar
var _asset_list: ItemList

# 当前规则快捷微调控件
var _rule_toggle_btn: Button
var _rule_panel: VBoxContainer
var _lbl_rule_info: Label
var _opt_rule_layer: OptionButton
var _opt_rule_mode: OptionButton
var _spin_fp_x: SpinBox
var _spin_fp_z: SpinBox
var _spin_y_offset: SpinBox
var _chk_surface_snap: CheckBox
var _chk_rand_rot: CheckBox
var _chk_rand_scale: CheckBox
var _btn_save_rule: Button
var _btn_recompute_aabb: Button

# 空间基准折叠设置控件
var _cfg_toggle_btn: Button
var _cfg_panel: VBoxContainer
var _spin_cell_size: SpinBox
var _spin_origin_x: SpinBox
var _spin_origin_z: SpinBox
var _chk_show_grid: CheckBox
var _btn_save_cfg: Button

# 状态栏
var _lbl_status: Label


func _init() -> void:
	name = "GridLevelBuilderDock"
	custom_minimum_size = Vector2(280, 220)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_build_ui()


func setup(config: GridBuilderConfig, controller: GridViewportController) -> void:
	_config = config
	_controller = controller

	if not _controller.status_message_changed.is_connected(_on_status_message):
		_controller.status_message_changed.connect(_on_status_message)
	if not _controller.state_changed.is_connected(_sync_from_controller):
		_controller.state_changed.connect(_sync_from_controller)
	if not _controller.eyedropper_picked.is_connected(_on_eyedropper_picked):
		_controller.eyedropper_picked.connect(_on_eyedropper_picked)

	_populate_height_presets()
	_sync_config_panel()
	_sync_from_controller()


func set_rules(rules: Array[PlaceableRule]) -> void:
	_all_rules = rules
	_rebuild_categories()
	_refresh_asset_list()
	_sync_rule_inspector()
	set_status("已识别 %d 个可摆放资产（%d 个分类）" % [_all_rules.size(), maxi(0, _categories.size() - 1)])


func set_status(text: String) -> void:
	if _lbl_status != null:
		_lbl_status.text = text


func _build_ui() -> void:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 6)
	margin.add_theme_constant_override("margin_right", 6)
	margin.add_theme_constant_override("margin_top", 6)
	margin.add_theme_constant_override("margin_bottom", 6)
	add_child(margin)

	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 6)
	margin.add_child(root_vbox)

	# 1. 模式与核心操作栏
	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 4)
	root_vbox.add_child(mode_row)

	_btn_place = Button.new()
	_btn_place.text = "放置"
	_btn_place.toggle_mode = true
	_btn_place.tooltip_text = "开启建造放置模式（左键放置）"
	_btn_place.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_place.pressed.connect(func(): _set_mode(GridViewportController.ToolMode.PLACE))
	mode_row.add_child(_btn_place)

	_btn_erase = Button.new()
	_btn_erase.text = "擦除 (E)"
	_btn_erase.toggle_mode = true
	_btn_erase.tooltip_text = "开启擦除模式（左键或右键短按删除）"
	_btn_erase.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_erase.pressed.connect(func(): _set_mode(GridViewportController.ToolMode.ERASE))
	mode_row.add_child(_btn_erase)

	_btn_off = Button.new()
	_btn_off.text = "暂停"
	_btn_off.toggle_mode = true
	_btn_off.tooltip_text = "暂停建造，恢复 Godot 原生选择与移动操作 (Esc)"
	_btn_off.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_off.pressed.connect(func(): _set_mode(GridViewportController.ToolMode.OFF))
	mode_row.add_child(_btn_off)

	_btn_rotate = Button.new()
	_btn_rotate.text = "0° (R)"
	_btn_rotate.tooltip_text = "顺时针旋转 90°（自动互换多格长宽占位）"
	_btn_rotate.pressed.connect(func():
		if _controller != null:
			_controller.rotate_clockwise()
	)
	mode_row.add_child(_btn_rotate)

	_btn_rescan = Button.new()
	_btn_rescan.text = "刷新"
	_btn_rescan.tooltip_text = "重新扫描资产目录并刷新缩略图（按住 Shift 点击强制重拍全部模型图）"
	_btn_rescan.pressed.connect(func():
		if Input.is_key_pressed(KEY_SHIFT):
			_thumbnail_cache.clear()
			if _thumb_gen != null:
				_thumb_gen.clear_queue()
				for r in _all_rules:
					_thumb_gen.request_thumbnail(r.asset_id, r.source_path, true)
		rescan_requested.emit()
	)
	mode_row.add_child(_btn_rescan)

	# 2. 吸附与高度层控制栏
	var snap_row := HBoxContainer.new()
	snap_row.add_theme_constant_override("separation", 4)
	root_vbox.add_child(snap_row)

	var lbl_snap := Label.new()
	lbl_snap.text = "吸附:"
	snap_row.add_child(lbl_snap)

	_opt_snap_mode = OptionButton.new()
	_opt_snap_mode.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_opt_snap_mode.add_item("整格 (2.5m)", PlaceableRule.PlacementMode.GRID)
	_opt_snap_mode.add_item("半格 (1.25m)", PlaceableRule.PlacementMode.HALF_GRID)
	_opt_snap_mode.add_item("自由贴面", PlaceableRule.PlacementMode.FREE)
	_opt_snap_mode.item_selected.connect(_on_snap_mode_selected)
	snap_row.add_child(_opt_snap_mode)

	var height_row := HBoxContainer.new()
	height_row.add_theme_constant_override("separation", 4)
	root_vbox.add_child(height_row)

	var lbl_h := Label.new()
	lbl_h.text = "高度:"
	height_row.add_child(lbl_h)

	_opt_height_preset = OptionButton.new()
	_opt_height_preset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_opt_height_preset.tooltip_text = "切换常用高度层预设（快捷键 [ / ] 或 PageDown / PageUp）"
	_opt_height_preset.item_selected.connect(_on_height_preset_selected)
	height_row.add_child(_opt_height_preset)

	_spin_height_y = SpinBox.new()
	_spin_height_y.min_value = -50.0
	_spin_height_y.max_value = 100.0
	_spin_height_y.step = 0.05
	_spin_height_y.suffix = "m"
	_spin_height_y.custom_minimum_size = Vector2(82, 0)
	_spin_height_y.value_changed.connect(_on_custom_height_changed)
	height_row.add_child(_spin_height_y)

	# 3. 关键词搜索与分类标签页
	_search_edit = LineEdit.new()
	_search_edit.placeholder_text = "搜索资产名称或目录..."
	_search_edit.clear_button_enabled = true
	_search_edit.text_changed.connect(func(_t): _refresh_asset_list())
	root_vbox.add_child(_search_edit)

	_category_tabs = TabBar.new()
	_category_tabs.tab_alignment = TabBar.ALIGNMENT_LEFT
	_category_tabs.scrolling_enabled = true
	_category_tabs.tab_changed.connect(func(_idx): _refresh_asset_list())
	root_vbox.add_child(_category_tabs)

	# 4. 资产缩略图网格列表（使用离屏 3D 实拍缩略图 + 双行清晰名称）
	_thumb_gen = GridThumbnailGenerator.new()
	_thumb_gen.name = "ThumbnailGenerator"
	_thumb_gen.thumbnail_ready.connect(_on_3d_thumbnail_ready)
	add_child(_thumb_gen)

	_asset_list = ItemList.new()
	_asset_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_asset_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_asset_list.custom_minimum_size = Vector2(0, 210)
	_asset_list.icon_mode = ItemList.ICON_MODE_TOP
	_asset_list.fixed_icon_size = Vector2i(96, 96)
	_asset_list.fixed_column_width = 114
	_asset_list.max_columns = 0
	_asset_list.same_column_width = true
	_asset_list.allow_reselect = true
	_asset_list.max_text_lines = 3
	_asset_list.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_asset_list.item_selected.connect(_on_asset_selected)
	root_vbox.add_child(_asset_list)

	# 5. 当前选中资产规则快捷预览/微调区
	_rule_toggle_btn = Button.new()
	_rule_toggle_btn.text = "▼ 当前资产规则微调 (.tres)"
	_rule_toggle_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_rule_toggle_btn.flat = true
	_rule_toggle_btn.pressed.connect(func():
		_rule_panel.visible = not _rule_panel.visible
		_rule_toggle_btn.text = ("▼ " if _rule_panel.visible else "▶ ") + "当前资产规则微调 (.tres)"
	)
	root_vbox.add_child(_rule_toggle_btn)

	_rule_panel = VBoxContainer.new()
	_rule_panel.add_theme_constant_override("separation", 4)
	root_vbox.add_child(_rule_panel)

	_lbl_rule_info = Label.new()
	_lbl_rule_info.text = "未选中资产"
	_lbl_rule_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lbl_rule_info.add_theme_font_size_override("font_size", 11)
	_rule_panel.add_child(_lbl_rule_info)

	var grid_rule := GridContainer.new()
	grid_rule.columns = 2
	grid_rule.add_theme_constant_override("h_separation", 6)
	grid_rule.add_theme_constant_override("v_separation", 4)
	_rule_panel.add_child(grid_rule)

	var l_layer := Label.new()
	l_layer.text = "所属层级"
	grid_rule.add_child(l_layer)

	_opt_rule_layer = OptionButton.new()
	_opt_rule_layer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_opt_rule_layer.add_item("Ground (铺装/地基)", PlaceableRule.LayerType.GROUND)
	_opt_rule_layer.add_item("Structure (建筑/驳岸)", PlaceableRule.LayerType.STRUCTURE)
	_opt_rule_layer.add_item("Gameplay (船只/机关)", PlaceableRule.LayerType.GAMEPLAY)
	_opt_rule_layer.add_item("Decor (装饰/自由)", PlaceableRule.LayerType.DECOR)
	_opt_rule_layer.item_selected.connect(_on_rule_field_changed)
	grid_rule.add_child(_opt_rule_layer)

	var l_mode := Label.new()
	l_mode.text = "默认吸附"
	grid_rule.add_child(l_mode)

	_opt_rule_mode = OptionButton.new()
	_opt_rule_mode.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_opt_rule_mode.add_item("整格模式", PlaceableRule.PlacementMode.GRID)
	_opt_rule_mode.add_item("半格模式", PlaceableRule.PlacementMode.HALF_GRID)
	_opt_rule_mode.add_item("自由模式", PlaceableRule.PlacementMode.FREE)
	_opt_rule_mode.item_selected.connect(_on_rule_field_changed)
	grid_rule.add_child(_opt_rule_mode)

	var l_fp := Label.new()
	l_fp.text = "占地格数 (X×Z)"
	grid_rule.add_child(l_fp)

	var fp_box := HBoxContainer.new()
	fp_box.add_theme_constant_override("separation", 4)
	grid_rule.add_child(fp_box)

	_spin_fp_x = SpinBox.new()
	_spin_fp_x.min_value = 1
	_spin_fp_x.max_value = 16
	_spin_fp_x.step = 1
	_spin_fp_x.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_spin_fp_x.value_changed.connect(_on_rule_field_changed)
	fp_box.add_child(_spin_fp_x)

	_spin_fp_z = SpinBox.new()
	_spin_fp_z.min_value = 1
	_spin_fp_z.max_value = 16
	_spin_fp_z.step = 1
	_spin_fp_z.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_spin_fp_z.value_changed.connect(_on_rule_field_changed)
	fp_box.add_child(_spin_fp_z)

	var l_yoff := Label.new()
	l_yoff.text = "贴地偏移 Y"
	grid_rule.add_child(l_yoff)

	_spin_y_offset = SpinBox.new()
	_spin_y_offset.min_value = -10.0
	_spin_y_offset.max_value = 10.0
	_spin_y_offset.step = 0.01
	_spin_y_offset.suffix = "m"
	_spin_y_offset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_spin_y_offset.value_changed.connect(_on_rule_field_changed)
	grid_rule.add_child(_spin_y_offset)

	var decor_flags := HBoxContainer.new()
	decor_flags.add_theme_constant_override("separation", 6)
	_rule_panel.add_child(decor_flags)

	_chk_surface_snap = CheckBox.new()
	_chk_surface_snap.text = "贴面"
	_chk_surface_snap.tooltip_text = "自由模式下通过射线自动贴合下方表面高度"
	_chk_surface_snap.toggled.connect(_on_rule_field_changed)
	decor_flags.add_child(_chk_surface_snap)

	_chk_rand_rot = CheckBox.new()
	_chk_rand_rot.text = "随机微旋"
	_chk_rand_rot.toggled.connect(_on_rule_field_changed)
	decor_flags.add_child(_chk_rand_rot)

	_chk_rand_scale = CheckBox.new()
	_chk_rand_scale.text = "随机微缩"
	_chk_rand_scale.toggled.connect(_on_rule_field_changed)
	decor_flags.add_child(_chk_rand_scale)

	var rule_btns := HBoxContainer.new()
	rule_btns.add_theme_constant_override("separation", 4)
	_rule_panel.add_child(rule_btns)

	_btn_save_rule = Button.new()
	_btn_save_rule.text = "保存规则 (.tres)"
	_btn_save_rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_save_rule.pressed.connect(_on_save_rule_pressed)
	rule_btns.add_child(_btn_save_rule)

	_btn_recompute_aabb = Button.new()
	_btn_recompute_aabb.text = "重测 AABB"
	_btn_recompute_aabb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_recompute_aabb.pressed.connect(_on_recompute_aabb_pressed)
	rule_btns.add_child(_btn_recompute_aabb)

	# 6. 空间基准折叠设置（供跨项目复用）
	_cfg_toggle_btn = Button.new()
	_cfg_toggle_btn.text = "▶ 空间基准设置 (跨项目可调)"
	_cfg_toggle_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_cfg_toggle_btn.flat = true
	_cfg_toggle_btn.pressed.connect(func():
		_cfg_panel.visible = not _cfg_panel.visible
		_cfg_toggle_btn.text = ("▼ " if _cfg_panel.visible else "▶ ") + "空间基准设置 (跨项目可调)"
	)
	root_vbox.add_child(_cfg_toggle_btn)

	_cfg_panel = VBoxContainer.new()
	_cfg_panel.visible = false
	_cfg_panel.add_theme_constant_override("separation", 4)
	root_vbox.add_child(_cfg_panel)

	var cfg_grid := GridContainer.new()
	cfg_grid.columns = 2
	cfg_grid.add_theme_constant_override("h_separation", 6)
	cfg_grid.add_theme_constant_override("v_separation", 4)
	_cfg_panel.add_child(cfg_grid)

	var lc := Label.new()
	lc.text = "基础格距"
	cfg_grid.add_child(lc)

	_spin_cell_size = SpinBox.new()
	_spin_cell_size.min_value = 0.25
	_spin_cell_size.max_value = 20.0
	_spin_cell_size.step = 0.05
	_spin_cell_size.suffix = "m"
	cfg_grid.add_child(_spin_cell_size)

	var lo := Label.new()
	lo.text = "原点 (X, Z)"
	cfg_grid.add_child(lo)

	var origin_box := HBoxContainer.new()
	origin_box.add_theme_constant_override("separation", 4)
	cfg_grid.add_child(origin_box)

	_spin_origin_x = SpinBox.new()
	_spin_origin_x.min_value = -500.0
	_spin_origin_x.max_value = 500.0
	_spin_origin_x.step = 0.5
	_spin_origin_x.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	origin_box.add_child(_spin_origin_x)

	_spin_origin_z = SpinBox.new()
	_spin_origin_z.min_value = -500.0
	_spin_origin_z.max_value = 500.0
	_spin_origin_z.step = 0.5
	_spin_origin_z.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	origin_box.add_child(_spin_origin_z)

	var cfg_bottom := HBoxContainer.new()
	cfg_bottom.add_theme_constant_override("separation", 6)
	_cfg_panel.add_child(cfg_bottom)

	_chk_show_grid = CheckBox.new()
	_chk_show_grid.text = "显示参考网格"
	cfg_bottom.add_child(_chk_show_grid)

	_btn_save_cfg = Button.new()
	_btn_save_cfg.text = "应用并保存配置"
	_btn_save_cfg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_btn_save_cfg.pressed.connect(_on_save_config_pressed)
	cfg_bottom.add_child(_btn_save_cfg)

	# 7. 底部状态与快捷键提示
	var sep := HSeparator.new()
	root_vbox.add_child(sep)

	_lbl_status = Label.new()
	_lbl_status.text = "就绪"
	_lbl_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lbl_status.add_theme_font_size_override("font_size", 11)
	root_vbox.add_child(_lbl_status)

	var lbl_keys := Label.new()
	lbl_keys.text = "[左键]放置  [右键/E]删除  [R]旋转  [G]网格/自由  [Alt+左键]吸管  [[/]]高度  [Esc]暂停"
	lbl_keys.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl_keys.add_theme_font_size_override("font_size", 10)
	lbl_keys.modulate = Color(0.75, 0.78, 0.84, 0.9)
	root_vbox.add_child(lbl_keys)


func _populate_height_presets() -> void:
	if _config == null or _opt_height_preset == null:
		return
	_updating_ui = true
	_opt_height_preset.clear()
	for i in range(_config.height_presets.size()):
		var p: Dictionary = _config.height_presets[i]
		var pname := str(p.get("name", "预设 %d" % i))
		var py := float(p.get("y", 0.0))
		_opt_height_preset.add_item("%s (%.2fm)" % [pname, py], i)
	_updating_ui = false


func _rebuild_categories() -> void:
	var prev_cat := ""
	if _category_tabs.current_tab >= 0 and _category_tabs.current_tab < _categories.size():
		prev_cat = _categories[_category_tabs.current_tab]

	var cat_set: Dictionary = {}
	for r in _all_rules:
		cat_set[r.category] = true
	var sorted_cats := cat_set.keys()
	sorted_cats.sort()

	_categories.clear()
	_categories.append("") # 全部
	for c in sorted_cats:
		_categories.append(str(c))

	_updating_ui = true
	_category_tabs.clear_tabs()
	_category_tabs.add_tab("全部 (%d)" % _all_rules.size())
	for i in range(1, _categories.size()):
		var cat_name := _categories[i]
		var label := _config.get_category_label(cat_name) if _config != null else cat_name
		_category_tabs.add_tab(label)

	var restore_idx := _categories.find(prev_cat)
	_category_tabs.current_tab = restore_idx if restore_idx >= 0 else 0
	_updating_ui = false


func _refresh_asset_list() -> void:
	_filtered_rules.clear()
	_asset_list.clear()

	var selected_cat := ""
	if _category_tabs.current_tab >= 0 and _category_tabs.current_tab < _categories.size():
		selected_cat = _categories[_category_tabs.current_tab]
	var query := _search_edit.text.strip_edges().to_lower()

	var fallback_icon := EditorInterface.get_editor_theme().get_icon("MeshInstance3D", "EditorIcons")
	var active_id := _controller.active_rule.asset_id if (_controller != null and _controller.active_rule != null) else ""
	var select_idx := -1

	for rule in _all_rules:
		if not selected_cat.is_empty() and rule.category != selected_cat:
			continue
		if not query.is_empty():
			var hay := ("%s %s %s" % [rule.display_name, rule.category, rule.asset_id]).to_lower()
			if not hay.contains(query):
				continue

		var idx := _filtered_rules.size()
		_filtered_rules.append(rule)

		var tex: Texture2D = _thumbnail_cache.get(rule.asset_id, null)
		if tex == null and _thumb_gen != null and not rule.source_path.is_empty():
			tex = _thumb_gen.request_thumbnail(rule.asset_id, rule.source_path, false)
			if tex != null:
				_thumbnail_cache[rule.asset_id] = tex
		if tex == null:
			tex = fallback_icon

		var short_layer := rule.get_layer_node_name().substr(0, 3)
		var wrapped_name := _format_card_name(rule.display_name)
		var caption := "%s\n[%s · %s]" % [wrapped_name, short_layer, rule.get_footprint_text()]
		_asset_list.add_item(caption, tex)
		_asset_list.set_item_tooltip(
			idx,
			"%s\n路径: %s\n层: %s | 占地: %s | AABB: %.2f×%.2f×%.2fm" % [
				rule.display_name,
				rule.source_path,
				rule.get_layer_display_name(),
				rule.get_footprint_text(),
				rule.measured_aabb_size.x,
				rule.measured_aabb_size.y,
				rule.measured_aabb_size.z,
			]
		)

		if rule.asset_id == active_id:
			select_idx = idx

	if select_idx >= 0:
		_asset_list.select(select_idx)


func _on_3d_thumbnail_ready(asset_id: String, tex: Texture2D) -> void:
	if tex == null:
		return
	_thumbnail_cache[asset_id] = tex
	for i in range(_filtered_rules.size()):
		if _filtered_rules[i].asset_id == asset_id:
			_asset_list.set_item_icon(i, tex)
			break


static func _format_card_name(raw_name: String) -> String:
	var words := raw_name.split(" ", false)
	if words.size() <= 1 or raw_name.length() <= 13:
		return raw_name
	var line1 := ""
	var line2 := ""
	for w in words:
		if line1.is_empty():
			line1 = w
		elif line1.length() + 1 + w.length() <= 13 and line2.is_empty():
			line1 += " " + w
		elif line2.is_empty():
			line2 = w
		else:
			line2 += " " + w
	return line1 + "\n" + line2 if not line2.is_empty() else line1


func _set_mode(mode: GridViewportController.ToolMode) -> void:
	if _controller == null:
		return
	_controller.set_tool_mode(mode)


func _on_asset_selected(index: int) -> void:
	if index < 0 or index >= _filtered_rules.size() or _controller == null:
		return
	var rule := _filtered_rules[index]
	_controller.set_active_rule(rule, true)
	_sync_rule_inspector()
	set_status("已选中：%s（%s，占地 %s）" % [rule.display_name, rule.get_layer_node_name(), rule.get_footprint_text()])


func _on_snap_mode_selected(index: int) -> void:
	if _updating_ui or _controller == null:
		return
	var mode_id := _opt_snap_mode.get_item_id(index)
	_controller.set_placement_mode(mode_id)


func _on_height_preset_selected(index: int) -> void:
	if _updating_ui or _controller == null:
		return
	_controller.set_height_preset(index)


func _on_custom_height_changed(value: float) -> void:
	if _updating_ui or _controller == null:
		return
	_controller.set_custom_height(value)


func _sync_from_controller() -> void:
	if _controller == null:
		return
	_updating_ui = true

	_btn_place.set_pressed_no_signal(_controller.tool_mode == GridViewportController.ToolMode.PLACE)
	_btn_erase.set_pressed_no_signal(_controller.tool_mode == GridViewportController.ToolMode.ERASE)
	_btn_off.set_pressed_no_signal(_controller.tool_mode == GridViewportController.ToolMode.OFF)
	_btn_rotate.text = "%d° (R)" % (_controller.rotation_steps * 90)

	if _config != null:
		_opt_snap_mode.set_item_text(0, "整格 (%.2fm)" % _config.cell_size)
		_opt_snap_mode.set_item_text(1, "半格 (%.2fm)" % (_config.cell_size * 0.5))

	var eff_mode := _controller.get_effective_placement_mode()
	var mode_idx := _opt_snap_mode.get_item_index(eff_mode)
	if mode_idx >= 0:
		_opt_snap_mode.select(mode_idx)

	if _opt_height_preset.item_count > 0:
		var clamped := clampi(_controller.current_height_preset_idx, 0, _opt_height_preset.item_count - 1)
		_opt_height_preset.select(clamped)
	_spin_height_y.set_value_no_signal(_controller.current_height_y)

	_updating_ui = false
	_sync_rule_inspector()


func _sync_rule_inspector() -> void:
	var rule: PlaceableRule = _controller.active_rule if _controller != null else null
	var has_rule := rule != null
	_opt_rule_layer.disabled = not has_rule
	_opt_rule_mode.disabled = not has_rule
	_spin_fp_x.editable = has_rule
	_spin_fp_z.editable = has_rule
	_spin_y_offset.editable = has_rule
	_chk_surface_snap.disabled = not has_rule
	_chk_rand_rot.disabled = not has_rule
	_chk_rand_scale.disabled = not has_rule
	_btn_save_rule.disabled = not has_rule
	_btn_recompute_aabb.disabled = not has_rule

	if not has_rule:
		_lbl_rule_info.text = "点击上方资产卡片以查看/微调摆放规则"
		return

	_updating_ui = true
	_lbl_rule_info.text = "%s\n%s\n实测 AABB: %.2f × %.2f × %.2f m" % [
		rule.display_name,
		rule.source_path,
		rule.measured_aabb_size.x,
		rule.measured_aabb_size.y,
		rule.measured_aabb_size.z,
	]
	_opt_rule_layer.select(_opt_rule_layer.get_item_index(int(rule.layer)))
	_opt_rule_mode.select(_opt_rule_mode.get_item_index(int(rule.placement_mode)))
	_spin_fp_x.set_value_no_signal(rule.footprint.x)
	_spin_fp_z.set_value_no_signal(rule.footprint.y)
	_spin_y_offset.set_value_no_signal(rule.y_offset)
	_chk_surface_snap.set_pressed_no_signal(rule.surface_snap)
	_chk_rand_rot.set_pressed_no_signal(rule.allow_random_rotation)
	_chk_rand_scale.set_pressed_no_signal(rule.allow_random_scale)
	_updating_ui = false


func _on_rule_field_changed(_val = null) -> void:
	if _updating_ui or _controller == null or _controller.active_rule == null:
		return
	var rule := _controller.active_rule
	rule.layer = _opt_rule_layer.get_selected_id() as PlaceableRule.LayerType
	rule.placement_mode = _opt_rule_mode.get_selected_id() as PlaceableRule.PlacementMode
	rule.footprint = Vector2i(int(_spin_fp_x.value), int(_spin_fp_z.value))
	rule.y_offset = _spin_y_offset.value
	rule.surface_snap = _chk_surface_snap.button_pressed
	rule.allow_random_rotation = _chk_rand_rot.button_pressed
	rule.allow_random_scale = _chk_rand_scale.button_pressed
	rule.auto_generated = false
	_controller.override_placement_mode = -1
	_sync_from_controller()
	_refresh_asset_list()


func _on_save_rule_pressed() -> void:
	if _config == null or _controller == null or _controller.active_rule == null:
		return
	var rule := _controller.active_rule
	rule.auto_generated = false
	var err := rule.save_to_disk(_config.rules_dir)
	if err == OK:
		set_status("规则已保存：%s/%s.tres" % [_config.rules_dir, rule.asset_id])
	else:
		set_status("规则保存失败（错误码 %d）" % err)


func _on_recompute_aabb_pressed() -> void:
	if _config == null or _controller == null or _controller.active_rule == null:
		return
	var rule := _controller.active_rule
	if GridAssetScanner.recompute_rule_from_asset(rule, _config.cell_size):
		rule.save_to_disk(_config.rules_dir)
		_sync_rule_inspector()
		_refresh_asset_list()
		set_status("已重测 AABB：%s -> 占地 %s，贴地偏移 %.2fm" % [rule.display_name, rule.get_footprint_text(), rule.y_offset])
	else:
		set_status("重测 AABB 失败，请检查模型路径是否有效")


func _sync_config_panel() -> void:
	if _config == null:
		return
	_updating_ui = true
	_spin_cell_size.set_value_no_signal(_config.cell_size)
	_spin_origin_x.set_value_no_signal(_config.grid_origin.x)
	_spin_origin_z.set_value_no_signal(_config.grid_origin.z)
	_chk_show_grid.set_pressed_no_signal(_config.show_reference_grid)
	_updating_ui = false


func _on_save_config_pressed() -> void:
	if _config == null:
		return
	_config.cell_size = _spin_cell_size.value
	_config.grid_origin = Vector3(_spin_origin_x.value, 0.0, _spin_origin_z.value)
	_config.show_reference_grid = _chk_show_grid.button_pressed
	var err := _config.save_to_disk()
	if err == OK:
		_sync_from_controller()
		config_changed.emit()
		set_status("空间基准已保存（格距 %.2fm，原点 %.1f, %.1f）" % [_config.cell_size, _config.grid_origin.x, _config.grid_origin.z])
	else:
		set_status("配置保存失败（错误码 %d）" % err)


func _on_eyedropper_picked(rule_id: String, _rot_steps: int, _height_y: float) -> void:
	# 切回“全部”标签并定位选中对应资产
	_search_edit.text = ""
	if _category_tabs.tab_count > 0:
		_category_tabs.current_tab = 0
	_refresh_asset_list()
	for i in range(_filtered_rules.size()):
		if _filtered_rules[i].asset_id == rule_id:
			_asset_list.select(i)
			_asset_list.ensure_current_is_visible()
			break
	_sync_from_controller()


func _on_status_message(text: String) -> void:
	set_status(text)
