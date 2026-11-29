# Grid Level Builder（Godot 4.7 原生 3D / HD-2D 地图编辑器插件）

一套可长期跨项目复用的 `Godot 4.7` 原生 3D/HD-2D 建造类地图编辑器插件。支持目录自动分类与缩略图刷新、`AABB`（轴对齐包围盒）自动推导占地格数与贴地偏移、四层防重叠占位、网格/半格/自由贴面双模式、常用高度层预设以及完整 `EditorUndoRedoManager` 撤销重做。

---

## 目录结构

```text
addons/grid_level_builder/
├── plugin.cfg                    # 插件清单
├── plugin.gd                     # 主 EditorPlugin（生命周期、文件系统监听、3D 视口转发）
├── resources/
│   ├── builder_config.gd         # 全局可配置空间基准与目录映射（GridBuilderConfig）
│   └── placeable_rule.gd         # 单资产规则资源（PlaceableRule）
├── core/
│   ├── asset_scanner.gd          # 目录自动扫描、同名 .tscn 优先、AABB 自动测算
│   ├── occupancy_grid.gd         # 四层半格/整格防重叠追踪与射线拾取
│   └── viewport_controller.gd    # 虚影预览、脚底绿/红占位框、表面贴合、UndoRedo
├── ui/
│   └── builder_dock.gd           # 停靠面板（分类标签、搜索、缩略图、规则快捷微调）
├── config/
│   └── default_config.tres       # 自动生成的持久化空间基准配置
└── rules/
    └── <category>__<stem>.tres   # 自动生成并可人工微调的单资产规则（重导 .glb 不丢配置）
```

---

## 核心空间基准（默认值，可在面板中修改并跨项目复用）

- **水平基础格距**：`2.50 m × 2.50 m`（支持切换半格 `1.25 m` 微调）
- **网格原点**：`(-10.0, 0.0, -15.0)`（与《一舟两岸》`yongchang_battle_map.gd` 河道网格严格对齐；跨项目使用时可在面板底部「空间基准设置」中改为 `(0, 0)`）
- **默认高度层预设**：
  1. 水线：`Y = 0.00 m`
  2. 码头低台 / 船甲板：`Y = 0.48 m`
  3. 岸顶 / 青石板：`Y = 1.15 m`
  4. 堡墙顶：`Y = 4.95 m`
  （支持在高度 `SpinBox` 中输入任意自定义高度）

---

## 目录即分类 & 资产自动识别

- 默认扫描根目录：`res://scenes/placeables`（优先）与 `res://assets/models`。
- **同名优先规则**：同一分类与文件名下，若存在包装场景 `.tscn`，优先实例化 `.tscn`；否则直接实例化 `.glb` / `.gltf`。
- **热刷新**：监听 `EditorFileSystem.filesystem_changed`（内置 `0.45s` 防抖），将新资产拖入子目录后自动刷新分类标签、3D 缩略图并生成对应的 `.tres` 规则文件。
- **重导不丢配置**：所有人工微调（占地格数、贴地偏移 `Y`、所属层级、贴面/随机微旋转开关）均独立保存在 `addons/grid_level_builder/rules/*.tres` 中，外部重新导出覆盖 `.glb` 时规则不会丢失。

---

## 四层占位与节点树规范

所有放置的节点均作为标准 `.tscn` 子节点落盘在当前编辑场景的 `MapRoot` 下（所见即所得，可随时在场景树中选中微调）：

| 层级 | 节点树容器 | 默认模式 | 防重叠规则 | 适用对象 |
| --- | --- | --- | --- | --- |
| `Ground` | `MapRoot/Ground` | 整格 | 同层互斥 | 铺装、青石板、地基 |
| `Structure` | `MapRoot/Structures` | 多格整格 | 同层互斥，可压在 `Ground` 上；`90°` 旋转自动互换长宽占位 | 驳岸、水门、堡墙、河埠码头、桥梁、建筑 |
| `Gameplay` | `MapRoot/Gameplay` | 整格 / 半格 | 同层互斥 | 船只、机关、交互点 |
| `Decor` | `MapRoot/Decor` | 自由贴面 | 不占格子、不互斥；支持射线贴合表面与随机微旋转/微缩放 | 路障、木栅、河桩、绞盘等装饰道具 |

---

## 3D 视口快捷键速查

> 仅在面板处于 **「放置」** 或 **「擦除」** 模式时拦截视口操作；点击 **「暂停」** 或按 `Esc` 立即交还 Godot 原生 3D 交互。

| 操作 | 功能 |
| --- | --- |
| `左键` | 放置当前选中资产（擦除模式下为删除） |
| `右键短按`（不拖拽） | 快速删除指针命中的已放置资产（拖拽右键仍正常旋转视口相机） |
| `R` | 顺时针旋转 `90°`（多格资产自动互换 X/Z 占位） |
| `G` | 临时切换网格吸附 / 自由摆放 |
| `E` | 快速切换放置 / 擦除模式 |
| `Alt + 左键` | 吸管：吸取场景中已有资产及其旋转角度与高度层 |
| `[` / `]` 或 `PageDown` / `PageUp` | 快捷切换上一 / 下一高度层预设 |
| `Ctrl + Z` / `Ctrl + Y` | 原生撤销 / 重做（接入 `EditorUndoRedoManager`） |
| `Esc` | 暂停建造，恢复 Godot 原生选择模式 |

---

## 跨项目复用指南

1. 将整个 `addons/grid_level_builder/` 文件夹复制到新 Godot 4.x 工程中（可删除旧项目的 `rules/` 与 `config/default_config.tres` 让其自动重建）。
2. 在「项目 -> 项目设置 -> 插件」中启用 **Grid Level Builder**。
3. 在停靠面板底部的「空间基准设置」中按新项目需求调整基础格距、原点坐标并保存即可。
