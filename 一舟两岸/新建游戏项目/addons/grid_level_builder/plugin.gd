@tool
extends EditorPlugin
## Grid Level Builder 主插件入口：生命周期管理、Dock 注册、文件系统自动刷新与 3D 视口事件转发

var _config: GridBuilderConfig
var _occupancy: GridOccupancyTracker
var _controller: GridViewportController
var _dock: GridBuilderDock
var _rescan_timer: Timer


func _enter_tree() -> void:
	_config = GridBuilderConfig.load_or_create()
	_occupancy = GridOccupancyTracker.new()
	_controller = GridViewportController.new(self, _config, _occupancy)

	_dock = GridBuilderDock.new()
	add_control_to_dock(DOCK_SLOT_RIGHT_UL, _dock)
	_dock.setup(_config, _controller)
	_dock.rescan_requested.connect(_rescan_assets)
	_dock.config_changed.connect(_on_config_changed)

	# 防抖计时器：避免批量拖入资产/生成 .import 时高频重复扫描
	_rescan_timer = Timer.new()
	_rescan_timer.one_shot = true
	_rescan_timer.wait_time = 0.45
	_rescan_timer.timeout.connect(_rescan_assets)
	add_child(_rescan_timer)

	var fs := EditorInterface.get_resource_filesystem()
	if fs != null and not fs.filesystem_changed.is_connected(_on_filesystem_changed):
		fs.filesystem_changed.connect(_on_filesystem_changed)

	if not scene_changed.is_connected(_on_scene_changed):
		scene_changed.connect(_on_scene_changed)

	# 延迟执行首次扫描与占位重建，确保编辑器初始化完成
	call_deferred("_initial_sync")


func _exit_tree() -> void:
	var fs := EditorInterface.get_resource_filesystem()
	if fs != null and fs.filesystem_changed.is_connected(_on_filesystem_changed):
		fs.filesystem_changed.disconnect(_on_filesystem_changed)

	if scene_changed.is_connected(_on_scene_changed):
		scene_changed.disconnect(_on_scene_changed)

	if _controller != null:
		_controller.cleanup_preview()
		_controller = null

	if is_instance_valid(_rescan_timer):
		_rescan_timer.stop()
		_rescan_timer.queue_free()
		_rescan_timer = null

	if is_instance_valid(_dock):
		remove_control_from_docks(_dock)
		_dock.queue_free()
		_dock = null

	_occupancy = null
	_config = null


func _handles(object: Object) -> bool:
	# 仅当建造模式或擦除模式激活时接管 3D 视口输入；暂停建造时完全交还 Godot 原生交互
	if _controller == null or not _controller.is_active():
		return false
	return object is Node


func _forward_3d_gui_input(viewport_camera: Camera3D, event: InputEvent) -> int:
	if _controller == null:
		return EditorPlugin.AFTER_GUI_INPUT_PASS
	return _controller.handle_3d_gui_input(viewport_camera, event)


func _save_external_data() -> void:
	if _config != null:
		_config.save_to_disk()


func _initial_sync() -> void:
	_rescan_assets()
	_on_scene_changed(EditorInterface.get_edited_scene_root())


func _rescan_assets() -> void:
	if _config == null or _controller == null or not is_instance_valid(_dock):
		return
	var rules := GridAssetScanner.scan_assets(_config)
	_controller.set_rules_catalog(rules)
	_dock.set_rules(rules)


func _on_filesystem_changed() -> void:
	if is_instance_valid(_rescan_timer):
		_rescan_timer.start()


func _on_scene_changed(scene_root: Node) -> void:
	if _controller != null:
		_controller.on_scene_changed(scene_root)


func _on_config_changed() -> void:
	var scene_root := EditorInterface.get_edited_scene_root()
	if _occupancy != null and _config != null:
		_occupancy.rebuild_from_scene(scene_root, _config)
