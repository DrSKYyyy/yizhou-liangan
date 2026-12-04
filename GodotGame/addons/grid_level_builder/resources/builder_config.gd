@tool
class_name GridBuilderConfig
extends Resource
## 地图编辑器全局配置资源（支持跨项目复用与面板持久化修改）

const DEFAULT_CONFIG_PATH := "res://addons/grid_level_builder/config/default_config.tres"

@export_group("资产扫描与规则存储")
## 扫描根目录列表（靠前的目录优先级更高；同一资产优先使用同名 .tscn，其次 .glb/.gltf）
@export var scan_roots: PackedStringArray = PackedStringArray([
	"res://scenes/placeables",
	"res://assets/models",
])
## 自动生成与人工微调后的 PlaceableRule (.tres) 存放目录（重导覆盖 .glb 不丢配置）
@export var rules_dir: String = "res://addons/grid_level_builder/rules"

@export_group("空间与网格基准")
## 水平基础网格尺寸（米）
@export var cell_size: float = 2.5
## 网格世界坐标原点（用于与玩法棋盘网格严格对齐）
@export var grid_origin: Vector3 = Vector3(-10.0, 0.0, -15.0)
## 放置节点的父级容器名称（其下自动分为 Ground / Structures / Gameplay / Decor）
@export var map_root_name: String = "MapRoot"
## 是否在 3D 视口中绘制局部工作高度参考网格线
@export var show_reference_grid: bool = true

@export_group("高度层预设")
## 预设数组，每项为 {"name": String, "y": float}
@export var height_presets: Array[Dictionary] = [
	{"name": "水线", "y": 0.00},
	{"name": "码头低台 / 船甲板", "y": 0.48},
	{"name": "岸顶 / 青石板", "y": 1.15},
	{"name": "堡墙顶", "y": 4.95},
]

@export_group("目录默认分类映射")
## 目录名 -> {"label": String, "layer": int, "mode": int, "height_preset": int, "surface_snap": bool}
@export var category_defaults: Dictionary = {
	"paving": {
		"label": "铺装 (paving)",
		"layer": 0, # GROUND
		"mode": 0,  # GRID
		"height_preset": 2,
		"surface_snap": false,
	},
	"embankment": {
		"label": "驳岸 (embankment)",
		"layer": 1, # STRUCTURE
		"mode": 0,
		"height_preset": 0,
		"surface_snap": false,
	},
	"watergate": {
		"label": "水门 (watergate)",
		"layer": 1, # STRUCTURE
		"mode": 0,
		"height_preset": 0,
		"surface_snap": false,
	},
	"fortress_wall": {
		"label": "堡墙 (fortress_wall)",
		"layer": 1, # STRUCTURE
		"mode": 0,
		"height_preset": 2,
		"surface_snap": false,
	},
	"pier": {
		"label": "河埠码头 (pier)",
		"layer": 1, # STRUCTURE
		"mode": 0,
		"height_preset": 1,
		"surface_snap": false,
	},
	"bridge": {
		"label": "桥梁 (bridge)",
		"layer": 1, # STRUCTURE
		"mode": 0,
		"height_preset": 0,
		"surface_snap": false,
	},
	"buildings": {
		"label": "建筑 (buildings)",
		"layer": 1, # STRUCTURE
		"mode": 0,
		"height_preset": 2,
		"surface_snap": false,
	},
	"ferry": {
		"label": "船只 (ferry)",
		"layer": 2, # GAMEPLAY
		"mode": 0,
		"height_preset": 0,
		"surface_snap": false,
	},
	"gameplay": {
		"label": "机关交互 (gameplay)",
		"layer": 2, # GAMEPLAY
		"mode": 0,
		"height_preset": 2,
		"surface_snap": false,
	},
	"props": {
		"label": "装饰道具 (props)",
		"layer": 3, # DECOR
		"mode": 2,  # FREE
		"height_preset": 2,
		"surface_snap": true,
	},
	"decor": {
		"label": "装饰 (decor)",
		"layer": 3, # DECOR
		"mode": 2,  # FREE
		"height_preset": 2,
		"surface_snap": true,
	},
}


func get_category_label(category: String) -> String:
	var key := category.to_lower()
	if category_defaults.has(key):
		var entry: Dictionary = category_defaults[key]
		return str(entry.get("label", category))
	return category


func get_category_default(category: String) -> Dictionary:
	var key := category.to_lower()
	if category_defaults.has(key):
		return category_defaults[key]
	return {
		"label": category,
		"layer": 1, # 默认归入 Structure
		"mode": 0,  # 默认网格模式
		"height_preset": 2,
		"surface_snap": false,
	}


func get_height_preset_y(index: int) -> float:
	if height_presets.is_empty():
		return 0.0
	var clamped := clampi(index, 0, height_presets.size() - 1)
	return float(height_presets[clamped].get("y", 0.0))


func save_to_disk(path: String = DEFAULT_CONFIG_PATH) -> Error:
	var dir := path.get_base_dir()
	var abs_dir := ProjectSettings.globalize_path(dir)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	return ResourceSaver.save(self, path)


static func load_or_create(path: String = DEFAULT_CONFIG_PATH) -> GridBuilderConfig:
	if ResourceLoader.exists(path):
		var loaded := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if loaded is GridBuilderConfig:
			return loaded as GridBuilderConfig
	var cfg := GridBuilderConfig.new()
	cfg.save_to_disk(path)
	return cfg
