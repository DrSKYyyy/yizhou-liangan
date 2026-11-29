@tool
class_name GridThumbnailGenerator
extends Node
## 离屏 3D 缩略图渲染器：使用独立 SubViewport 自动按 AABB 对焦拍摄 .glb/.tscn 真实模型图
## 缓存目录自带 .gdignore，避免触发 Godot 重复导入与 filesystem_changed 循环

signal thumbnail_ready(asset_id: String, texture: Texture2D)

const THUMB_SIZE := Vector2i(144, 144)
const CACHE_DIR := "res://addons/grid_level_builder/cache/thumbs"
const META_FILE := "meta.json"

var _viewport: SubViewport
var _camera: Camera3D
var _stage_holder: Node3D
var _queue: Array[Dictionary] = [] # {"asset_id": String, "source_path": String, "force": bool}
var _queued_ids: Dictionary = {}
var _is_processing: bool = false
var _mtime_meta: Dictionary = {}


func _ready() -> void:
	_ensure_cache_dir_with_gdignore()
	_load_mtime_meta()
	_setup_offscreen_stage()


func _exit_tree() -> void:
	_queue.clear()
	_queued_ids.clear()
	_is_processing = false


## 请求单个资产的 3D 缩略图；若磁盘缓存有效则立即返回 Texture2D，否则加入异步渲染队列并返回 null
func request_thumbnail(asset_id: String, source_path: String, force_rerender: bool = false) -> Texture2D:
	if asset_id.is_empty() or source_path.is_empty():
		return null
	if DisplayServer.get_name() == "headless":
		return null

	var abs_src := ProjectSettings.globalize_path(source_path)
	if not FileAccess.file_exists(abs_src):
		return null
	var src_mtime := FileAccess.get_modified_time(abs_src)

	if not force_rerender:
		var cached := _try_load_cached_texture(asset_id, src_mtime)
		if cached != null:
			return cached

	if _queued_ids.has(asset_id):
		return null

	_queued_ids[asset_id] = true
	_queue.append({
		"asset_id": asset_id,
		"source_path": source_path,
		"mtime": src_mtime,
	})

	if not _is_processing and is_inside_tree():
		_is_processing = true
		call_deferred("_process_queue")

	return null


func clear_queue() -> void:
	_queue.clear()
	_queued_ids.clear()


func _setup_offscreen_stage() -> void:
	_viewport = SubViewport.new()
	_viewport.name = "ThumbSubViewport"
	_viewport.size = THUMB_SIZE
	_viewport.own_world_3d = true
	_viewport.transparent_bg = false
	_viewport.msaa_3d = Viewport.MSAA_4X
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)

	# 独立柔和背景与环境光，确保亮/暗材质轮廓清晰
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.16, 0.19, 0.23, 1.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.72, 0.78, 0.88, 1.0)
	env.ambient_light_energy = 0.65
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC

	var world_env := WorldEnvironment.new()
	world_env.environment = env
	_viewport.add_child(world_env)

	var key_light := DirectionalLight3D.new()
	key_light.light_color = Color(1.0, 0.95, 0.86)
	key_light.light_energy = 1.65
	key_light.rotation_degrees = Vector3(-42.0, -35.0, 0.0)
	_viewport.add_child(key_light)

	var rim_light := DirectionalLight3D.new()
	rim_light.light_color = Color(0.68, 0.82, 1.0)
	rim_light.light_energy = 0.65
	rim_light.rotation_degrees = Vector3(-20.0, 145.0, 0.0)
	_viewport.add_child(rim_light)

	_camera = Camera3D.new()
	_camera.fov = 34.0
	_camera.current = true
	_viewport.add_child(_camera)

	_stage_holder = Node3D.new()
	_stage_holder.name = "StageHolder"
	_viewport.add_child(_stage_holder)


func _process_queue() -> void:
	while not _queue.is_empty():
		if not is_inside_tree() or not is_instance_valid(_viewport):
			break
		var job: Dictionary = _queue.pop_front()
		var asset_id: String = str(job["asset_id"])
		var source_path: String = str(job["source_path"])
		var src_mtime: int = int(job["mtime"])
		_queued_ids.erase(asset_id)

		var tex := await _render_single_asset(asset_id, source_path, src_mtime)
		if tex != null:
			thumbnail_ready.emit(asset_id, tex)

	_is_processing = false
	_save_mtime_meta()


func _render_single_asset(asset_id: String, source_path: String, src_mtime: int) -> Texture2D:
	if not ResourceLoader.exists(source_path):
		return null
	var res := ResourceLoader.load(source_path)
	if not (res is PackedScene):
		return null

	var inst := (res as PackedScene).instantiate()
	if not (inst is Node3D):
		if inst != null:
			inst.free()
		return null

	# 清理上一次残留节点
	for old in _stage_holder.get_children():
		_stage_holder.remove_child(old)
		old.queue_free()

	var node3d := inst as Node3D
	_strip_scripts_and_physics(node3d)
	_stage_holder.add_child(node3d)

	# 测算精确 AABB 并自动架设 3/4 立体俯视机位
	var aabb := GridAssetScanner.measure_scene_aabb(source_path)
	if aabb.size.length_squared() <= 0.000001:
		aabb = AABB(Vector3(-0.5, 0.0, -0.5), Vector3(1.0, 1.0, 1.0))

	var center := aabb.get_center()
	var radius := maxf(0.25, aabb.size.length() * 0.5)
	var half_fov_rad := deg_to_rad(_camera.fov * 0.5)
	var dist := (radius / sin(half_fov_rad)) * 0.94

	var yaw := deg_to_rad(38.0)
	var pitch := deg_to_rad(28.0)
	var horiz := dist * cos(pitch)
	var cam_offset := Vector3(sin(yaw) * horiz, dist * sin(pitch), cos(yaw) * horiz)

	_camera.near = maxf(0.05, dist * 0.02)
	_camera.far = maxf(120.0, dist * 4.5)
	_camera.position = center + cam_offset
	_camera.look_at(center, Vector3.UP)

	# 触发离屏单帧渲染并等待画面就绪
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	if not is_inside_tree() or not is_instance_valid(_viewport):
		return null

	var img := _viewport.get_texture().get_image()
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED

	# 及时释放临时模型实例
	if is_instance_valid(node3d):
		_stage_holder.remove_child(node3d)
		node3d.queue_free()

	if img == null or img.is_empty():
		return null

	# 写入磁盘缓存（有 .gdignore 不会触发重新导入）
	var png_abs := _get_thumb_abs_path(asset_id)
	img.save_png(png_abs)
	_mtime_meta[asset_id] = src_mtime

	return ImageTexture.create_from_image(img)


func _strip_scripts_and_physics(node: Node) -> void:
	node.set_script(null)
	if node is CollisionShape3D:
		(node as CollisionShape3D).disabled = true
	elif node is CollisionObject3D:
		(node as CollisionObject3D).collision_layer = 0
		(node as CollisionObject3D).collision_mask = 0
	for child in node.get_children():
		_strip_scripts_and_physics(child)


func _try_load_cached_texture(asset_id: String, src_mtime: int) -> Texture2D:
	if int(_mtime_meta.get(asset_id, -1)) != src_mtime:
		return null
	var png_abs := _get_thumb_abs_path(asset_id)
	if not FileAccess.file_exists(png_abs):
		return null
	var img := Image.load_from_file(png_abs)
	if img == null or img.is_empty():
		return null
	return ImageTexture.create_from_image(img)


func _ensure_cache_dir_with_gdignore() -> void:
	var abs_dir := ProjectSettings.globalize_path(CACHE_DIR)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var gdignore_path := abs_dir.path_join(".gdignore")
	if not FileAccess.file_exists(gdignore_path):
		var f := FileAccess.open(gdignore_path, FileAccess.WRITE)
		if f != null:
			f.store_string("")
			f.close()


func _get_thumb_abs_path(asset_id: String) -> String:
	return ProjectSettings.globalize_path(CACHE_DIR).path_join("%s.png" % asset_id)


func _get_meta_abs_path() -> String:
	return ProjectSettings.globalize_path(CACHE_DIR).path_join(META_FILE)


func _load_mtime_meta() -> void:
	_mtime_meta.clear()
	var meta_abs := _get_meta_abs_path()
	if not FileAccess.file_exists(meta_abs):
		return
	var txt := FileAccess.get_file_as_string(meta_abs)
	if txt.is_empty():
		return
	var parsed = JSON.parse_string(txt)
	if parsed is Dictionary:
		_mtime_meta = parsed


func _save_mtime_meta() -> void:
	var meta_abs := _get_meta_abs_path()
	var f := FileAccess.open(meta_abs, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_mtime_meta))
		f.close()
