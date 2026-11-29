@tool
class_name PlaceableRule
extends Resource
## 单个可摆放资产的规则描述（.tres 持久化保存，重导覆盖 .glb 不丢配置）

enum LayerType {
	GROUND = 0,    ## 铺装/地基：网格模式，同层互斥，归入 MapRoot/Ground
	STRUCTURE = 1, ## 驳岸/水门/堡墙/河埠/建筑：多格网格，90° 旋转互换长宽，同层互斥可压 Ground，归入 MapRoot/Structures
	GAMEPLAY = 2,  ## 船只/机关/交互点：网格或半格模式，同层互斥，归入 MapRoot/Gameplay
	DECOR = 3,     ## 装饰物与小道具：自由贴面，不占格子不互斥，可选随机微旋转/微缩放，归入 MapRoot/Decor
}

enum PlacementMode {
	GRID = 0,      ## 整格吸附 (cell_size)
	HALF_GRID = 1, ## 半格吸附 (cell_size * 0.5)
	FREE = 2,      ## 自由摆放（可选贴合下方表面）
}

const LAYER_NODE_NAMES := {
	LayerType.GROUND: "Ground",
	LayerType.STRUCTURE: "Structures",
	LayerType.GAMEPLAY: "Gameplay",
	LayerType.DECOR: "Decor",
}

const LAYER_DISPLAY_NAMES := {
	LayerType.GROUND: "Ground (铺装/地基)",
	LayerType.STRUCTURE: "Structure (建筑/驳岸)",
	LayerType.GAMEPLAY: "Gameplay (船只/机关)",
	LayerType.DECOR: "Decor (装饰/道具)",
}

@export_group("资产身份")
## 稳定唯一标识（category__stem），重导 .glb 或升级 .tscn 时保持一致
@export var asset_id: String = ""
## 面板显示名称
@export var display_name: String = ""
## 所属分类目录名
@export var category: String = ""
## 实际实例化的资源路径（优先同名 .tscn，其次 .glb）
@export var source_path: String = ""

@export_group("摆放与分层规则")
## 所属占位层级
@export var layer: LayerType = LayerType.STRUCTURE
## 默认摆放吸附模式
@export var placement_mode: PlacementMode = PlacementMode.GRID
## 未旋转时的占地格数 (X 宽 × Z 深)
@export var footprint: Vector2i = Vector2i(1, 1)
## 底部贴地偏移（自动根据 AABB 底部推导，可人工微调）
@export var y_offset: float = 0.0
## 水平中心修正偏移（自动让几何中心对齐所占格子中心）
@export var center_offset: Vector3 = Vector3.ZERO
## 推荐默认高度预设索引
@export var default_height_preset: int = 2

@export_group("装饰自由摆放选项")
## 自由摆放时是否通过射线检测自动贴合下方表面高度
@export var surface_snap: bool = false
## 放置时是否叠加随机微旋转（围绕 Y 轴）
@export var allow_random_rotation: bool = false
## 随机微旋转幅度（度，正负范围）
@export var random_rotation_range_deg: float = 12.0
## 放置时是否叠加随机微缩放
@export var allow_random_scale: bool = false
@export var random_scale_min: float = 0.92
@export var random_scale_max: float = 1.08

@export_group("自动测算元数据")
## 是否仍处于自动推导状态（人工保存后设为 false，后续扫描保留人工参数）
@export var auto_generated: bool = true
## 自动测算出的模型包围盒尺寸（米，仅供参考）
@export var measured_aabb_size: Vector3 = Vector3.ZERO


func get_rotated_footprint(rotation_steps: int) -> Vector2i:
	var steps := posmod(rotation_steps, 4)
	if steps % 2 == 1:
		return Vector2i(maxi(1, footprint.y), maxi(1, footprint.x))
	return Vector2i(maxi(1, footprint.x), maxi(1, footprint.y))


func get_layer_node_name() -> String:
	return str(LAYER_NODE_NAMES.get(layer, "Structures"))


func get_layer_display_name() -> String:
	return str(LAYER_DISPLAY_NAMES.get(layer, "Structure"))


func get_footprint_text() -> String:
	if layer == LayerType.DECOR or placement_mode == PlacementMode.FREE:
		return "自由"
	return "%d×%d" % [maxi(1, footprint.x), maxi(1, footprint.y)]


func save_to_disk(rules_dir: String) -> Error:
	if asset_id.is_empty():
		return ERR_INVALID_PARAMETER
	var abs_dir := ProjectSettings.globalize_path(rules_dir)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	var save_path := rules_dir.path_join("%s.tres" % asset_id)
	return ResourceSaver.save(self, save_path)
