# 跨会话开发变更日志（Session Worklog）

> **强制协作铁律（已写入 [AGENTS.md](../AGENTS.md)）**：
> 1. **开工必读**：任何新会话或并行代理在正式修改文件前，**必须先通读本页最近条目**，核对已有机制与共享热文件，严禁基于过时副本整文件覆写其他会话的成果。
> 2. **收工必记**：每次完成开发任务后，**必须在本页顶部按精简格式追加 1 条记录**（时间、主题、改动文件、关键机制/防覆盖红线、验证状态）。

---

## 共享热文件防覆盖红线（修改前务必先 Read 最新版再局部 Edit）

| 热文件路径 | 当前已集成的多会话核心机制（改时严禁丢弃任何一方） |
| --- | --- |
| `一舟两岸/新建游戏项目/scripts/pixel_actor_8dir.gd` | ① `Jolt Physics` 真实碰撞移动（`_physics_process` + `move_and_slide` + 重力/爬坡/落水复位/`GroundShadowRay` 贴地阴影/阵亡胶囊体切换）；② 战斗打击特效（1:1 像素刀光与扇形判定、脚底扬尘、疾跑破风残影、三段甜蜜点飞踢、力传导刹停、黑白闪冲击帧与斩杀冲击波）；③ 对局受击/复活钩子（`player_tanghe` 分组、`apply_enemy_damage` 严格遵循 `L` 键无敌帧、`set_safe_respawn_pos` 与 `tanghe_damaged`/`tanghe_fell_in_water` 信号）。 |
| `一舟两岸/新建游戏项目/scripts/yongchang_battle_map.gd` | ① 比例自适应前后景深（`near=0.78×dist`, `far=1.18×dist`）与折射水面时段同步；② `_physics_process` 驱动水闸与渡船；③ `ImpactFrameOverlay` 黑白闪/震屏集成、`B`/`V`/`F9`/`M`/`N` 与 `--capture-vfx-verify`；④ 方案 A 扩容 `10×14` 网格坐标系常量与查询接口；⑤ 完整对局总装入口（`enable_battle_match`/`gameplay_balance` 导出、`BattleMatchManager` 挂载、全景镜头与鼠标让渡给 `P2Commander`、`F1` 自由镜头调试、`--smoke-test-match` 与 `--capture-match-verify`）。 |
| `一舟两岸/新建游戏项目/scenes/yongchang_battle_map.tscn` | ① 全部模块化建筑均指向 `res://scenes/placeables/.../*.tscn`（勿改回 `.glb`）；② 方案 A 格局（居中 4 格北水闸 `NorthWatergate`、`CentralConstructionPier` 2×3 江心石墩、4 个内凹 2×3 港湾与 4 艘初始小船、`SouthDefenseLine` 全宽出水防线）；③ 保留 `RiverBedBody`、`StoneStackColliders`、`TrainingDummy` 与 `ImpactFrameOverlay`。 |
| `一舟两岸/新建游戏项目/assets/shaders/water_hd2d.gdshader` | 防渗边屏幕折射 + Beer-Lambert 深度吸收 + 四尺度顺流（`+Z`）碎波法线 + 浅滩焦散 + 分层岸线泡沫 + 单通道深度写入（勿改回不透明塑料高光）。 |

---

## 变更记录（最新在最前）

### 2026-11-29 15:47 · Godot 主战场正式实装 16×16 无岛格局、几何体占位连续民居、8° 准正交 + 12% 弹性微跟随镜头与 Git 版本提交
- **改动文件**：`一舟两岸/新建游戏项目/scenes/yongchang_battle_map.tscn`、`一舟两岸/新建游戏项目/scripts/yongchang_battle_map.gd`、`一舟两岸/新建游戏项目/scripts/gameplay/battle_match_manager.gd`、`一舟两岸/新建游戏项目/tools/build_plan_a_battle_map.py`、`一舟两岸/新建游戏项目/tools/build_plan_a_battle_map.mjs`、`一舟两岸/新建游戏项目/preview_shots/match_01_对局开局全景与HUD.png`、`一舟两岸/新建游戏项目/preview_shots/match_02_控船高亮与敌船入闸.png`、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - **16×16 无岛格局实装（保持 `CELL_SIZE = 2.5 m` 零物理破坏）**：主河道升级为 `16×16` 格（`40 m × 40 m`，`GRID_ORIGIN=(-20, 0, -20)`），北水闸居中 `6` 格（`col 5..10`，`sx=3.0`）配 `12.5 m` 厚顶花岗岩城墙彻底封死城外防刷怪穿帮；左右 4 处内凹 `2×3` 港湾排布于 `row 2..4` 与 `row 10..12`；默认清空 `CENTRAL_PIER_CELLS` 并在节点树保留默认隐藏的 `Stage/OptionalCentralPier` 节点供随时开关对比；
  - **节点树静态几何体占位民居与南岸退台画框**：复用既有 `scenes/placeables/**/*.tscn`（驳岸、水闸、渡船、码头、护桩），暂无正式美术资产的东西连续浙南马头墙民居、亮灯港湾正门、古榕树、家门口生活杂物、南岸退台贴水低宅与极低平板青石桥全部用哑光几何体直接写入 `.tscn` 节点树（带清晰命名与碰撞体），编辑器内所见即所得便于后续逐件替换；
  - **8° 准正交微透视 + 方案 A 12% 弹性微跟随**：`PRESETS[0]` 升级为 `FOV 8.0° / 俯角 35.0° / dist 219.0 m`，对局模式下随汤和插值坐标柔和限幅偏移（`X ±2.6m / Z ±2.0m`），同步适配远机位雾浓度与景深焦带；`battle_match_manager.gd` 适配无中心岛时汤和开局稳站西北港湾初始船甲板，并消除冒烟测试与验证截屏对旧行号的硬编码。
- **验证状态**：`Godot 4.7.2` 无头 `--smoke-test-match` 5 大项全绿通过（`EXIT=0`）+ `Forward+`（RTX 3060, `1440×810`）实机截屏 `match_01` / `match_02` 四边目视验收通过（顶边 0 露城外、底边仅露浮标与低石桥屋檐前缘、左右 4 港湾与连续民居笔直贴边、绿色轴向高亮格与敌船入闸清晰无报错）。

### 2026-11-29 15:28 · 3D 离线预览网页升级为 16×16 高密无岛开阔战场（留中心岛对比开关 + 默认 8°/35°/12% 镜头）
- **改动文件**：`yongchang_battle_map_3d.html`（离线单文件更新）、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - **16×16 加密网格（256 格）与建筑相对放大**：保持总河道外框约 `30.4 m × 30.4 m` 不变，将单格调细为 `CELL = 1.90 m`、船与人物按 `UNIT_SCALE = 0.76` 等比缩小（北水闸居中 `6` 格、4 处港湾分布于 `row 2..4` 与 `row 10..12`），周边民居与城墙相对更宏伟，战场空间感大幅提升；
  - **默认取消中心岛 + 新增对比开关**：将江心抢建石墩独立归入 `pierGroup` 且默认隐藏（面板新增「显示江心抢建石墩（中心岛）」勾选开关，支持随时对照，汤和落脚高度联动适配）；
  - **固化实测镜头默认值**：直接采用负责人实测调优的 **`FOV 8° / 俯角 35° / 微跟随 12% / 横向画幅 41.5m`** 作为默认配置。
- **验证状态**：`1440×810`（16:9）实机截屏四边核验通过（控制台 `0` Errors / `0` Warnings，顶边城墙 0 露外、底边仅露浮标与石桥屋檐前缘、左右 4 港湾与民居笔直贴边、整片 `16×16` 河面彻底开阔贯通）。

### 2026-11-29 15:11 · 3D 离线预览网页改用 10° 准正交微透视镜头 + 12×13 匹配比例，彻底根治顶部露城外与南港湾裁切
- **改动文件**：`yongchang_battle_map_3d.html`（离线单文件更新）、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - **根因修正与准正交镜头**：将相机改为 `FOV = 10°` 准正交微透视（面板支持 `4°-28°` 实时拖动且自动反推机位距离保持画幅恒定），消除宽屏近大远小梯形裁切；同时按 `16:9 × sin(38°)` 投影比将主河道校准为 **`12×13` 格（`30 m × 32.5 m`）**，`gameWorldSpanX = 48.5 m`、`BASE_TARGET_Z = 0.65`；
  - **四边逐项封口与防遮挡**：北城墙顶面加厚至 `9.5 m`，实战顶边严格切在石城墙身与水闸内（0 像素露城外）；东西 4 处港湾（`row 1..3` 与 `row 8..10`）从北到南笔直对齐屏幕左右边沿且压低港湾南邻凸出屋檐减少遮挡；底边精准压在警戒红线浮标、极低石桥与南岸屋檐前缘。
- **验证状态**：`1440×810`（16:9）实机截屏逐边核验通过（控制台 `0` Errors / `0` Warnings，顶边 0 露城外、底边仅露浮标与石桥屋檐前缘、左右 4 港湾完整在屏内）。

### 2026-11-29 14:59 · 3D 离线预览网页定型「剧场阶梯高程 + 非对称裁剪构图」（14×11 大战场 / 北墙厚顶防穿帮 / 南岸退台低屋檐零遮挡）
- **改动文件**：`yongchang_battle_map_3d.html`（离线单文件定型版）、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - **北侧厚重贴顶石城墙（100% 防刷怪穿帮）**：移除占屏过高的二层闸楼，改为与城墙马道平齐的厚重石水关门额与矮垛口，并将城墙顶面加厚至 `5.8 m`；默认视角下城墙严密贴顶、城外刷怪区 100% 不可见，即便汤和北上触发弹性微跟随上移也仅露出厚实马道与女墙厚度；
  - **南侧江南退台贴水低屋檐（零遮挡 + 封死底边）**：南岸地基微沉至 `Y=0.48 m`（贴水老街形制），中央改为退后 `1.45 m`、桥面仅 `Y=0.82 m` 的极低江南平板青石桥，前排民居退后至 `Z=+17.35` 并压低檐口，在 `38°` 低俯角下对最后一行可玩水面实现真正零遮挡，同时青瓦屋檐与石桥严密封死屏幕最底端 ~9% 画框；
  - **中央 `14×11` 大战场与 `7.5 m` 中段繁华街区**：主河道定型为 `14×11` 格（`35 m × 27.5 m`），东西 4 处港湾对称分布于 `row 1..3` 与 `row 7..9`，中段 `row 4..6` 形成 `7.5 m` 宽连排茶楼/民居/古榕临水街区；配合 `26°` 长焦 FOV + `38°` 俯角 + 方案 A 非对称限幅弹性微跟随，中间近 80% 画面全为开阔可战水域且可直接 1:1 迁移至 Godot。
- **验证状态**：`1440×810`（16:9）无头 Chromium 实机截屏目视验收通过（控制台 `0` Errors / `0` Warnings，顶部城墙 0 穿帮、底部南岸 0 遮挡水面、左右街区饱满无穿模）。

### 2026-11-29 14:39 · 3D 离线预览网页进一步升级为 14×10 大战场格局 + Hades 2 低俯角长焦视角 + 南岸底边画框裁剪
- **改动文件**：`yongchang_battle_map_3d.html`（离线单文件更新）、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - **大战场尺度升级**：主河道扩展至 **`14×10` 格（`35 m × 25 m`）**，东西 4 处内凹港湾排布在 `row 1..3` 与 `row 6..8`（中段 `row 4..5` 升级为 `5 m` 宽二层临水茶楼与古榕街区），北城墙抬高至 `5.5 m` 并升级重檐跨河闸楼，彻底摆脱小水池感；
  - **Hades 2 风格低俯角长焦镜头 + 底线下移构图**：采用 **`27°` 长焦 FOV + `36°` 低俯角（`gameBaseDist=57.5 m`, `BASE_TARGET_Z=-3.3`）**，建筑正立面与城墙压迫感拉满且远近网格畸变极小；南岸民居与石水桥精准下压至屏幕最底端仅露前缘画框与警戒浮标，将黄金视野全部让给核心河道战场；
  - **新增实时俯角滑杆（`25°-55°`）**：折叠控制面板内可实时拖动俯角、弹性微跟随幅度与视距。
- **验证状态**：`1440×810`（16:9）无头 Chromium 实机截屏复验通过（控制台 `0` Errors / `0` Warnings，顶部贴齐城楼、底部仅露南岸前缘屋檐与桥栏、左右 4 港湾与民居完整入画）。

### 2026-11-29 14:28 · 3D 离线预览网页升级为 16:9 满屏大河道构图 + 方案 A 弹性微跟随实机试跑体验
- **改动文件**：`yongchang_battle_map_3d.html`（662 KB 离线单文件更新）、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - **16:9 满屏水道重构**：主河道从 `8×10` 扩展并重构为更贴合 `16:9` 宽屏的 **`12×9` 格（`30 m × 22.5 m`）**，4 处内凹 `2×3` 港湾对称排布在 `row 1..3` 与 `row 5..7`，北城墙水闸紧贴屏幕上沿、东西连续民居与港湾紧贴左右边沿、南岸居民区与石水桥紧贴下沿，右侧控制面板默认收起，第一眼即无遮挡满屏水道；
  - **方案 A 镜头实机可试玩**：新增 `WASD` 试跑汤和（含脚底暖金双环强锚点、`Space` 跳跃、`J`/`K` 挥剑与飞踢动作微推拉 `Zoom Punch` + 震屏），顶部悬浮栏支持一键切换 **「方案 A 弹性微跟随（默认 7% 安全限幅偏移+微倾，4 港湾与防线常驻屏内）」/「固定全景对照」/「自由 3D 观察」**，折叠面板内支持实时拖动微跟随幅度（`0%-15%`）与实战视距。
- **验证状态**：`1440×810`（16:9）无头 Chromium 实机截屏目视验收通过（屏幕四边紧贴建筑与城墙、水道吃满主体画面、控制台 `0` Errors / `0` Warnings）。

### 2026-11-29 13:57 · 新增主战场 3D 离线地图预览网页（永昌堡连续民居围合 + 嵌入港湾 + 南岸灯火居民区防线）
- **改动文件**：`yongchang_battle_map_3d.html`（新建，约 661 KB 单文件离线版，不覆盖既有 `yongchang-fort-3d.html` 与 Godot 工程）、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - 内联 `Three.js r147` 与阻尼轨道控制，100% 离线双击可开，所有地图尺度与分区参数集中置于脚本顶部 `CONFIG`（单格 `2.5 m`、主河道 `8×10` 格、北水闸 `4` 格、4 处内凹 `2×3` 港湾、江心 `2×3` 古桥墩），方便后续快速调整；
  - 依据现实永昌堡“沿河建街、枕河而居”格局与《哈迪斯2》地表第一章高密度街区围合感重构空间：北侧花岗岩斜砌城墙+敌台+可升降 4 格水闸与闸楼；东西两岸一至三排连续错落浙南马头墙民居，4 处港湾小本营直接嵌入民居门前（亮灯木门+下水青石阶+木桶/陶缸/竹匾/晾衣竿/柴火/米袋/拴船桩/古树等生活细节）；中段江心抢建古桥墩带平顶三角形分水尖、脚手架、石料与火盆；南侧底边改为灯火通明的南岸居民区+低矮三孔石拱水桥+深处水巷民居（敌人破线即闯入百姓家门），并配暖红警戒浮标；
  - 提供视角预设（游戏斜俯/高空全景/北水闸/南岸居民区/西港湾民居门/江心石墩）、黄昏/夜战/白昼氛围切换、河道玩法网格开关、南岸前景半透明防遮挡测试开关、北水闸升降演示与示意船只/人物开关。
- **验证状态**：本地 HTTP + Playwright 无头 Chromium 实机渲染验证通过（控制台 `0` Errors / `0` Warnings，完成默认游戏斜俯视角、西港湾民居门特写与南岸居民区正面特写多角度目视验收并完成分水尖、夹角古树与镜头距离精修）。

### 2026-11-29 13:37 · 根目录初始化 Git 仓库与 `.gitignore` 精细配置
- **改动文件**：`.gitignore`、`docs/09_Session_Worklog.md`（并初始化 `.git/`，主分支 `main`）。
- **关键变更**：
  - 在 `F:/比赛` 根目录建立 Git 仓库（默认分支 `main`），将 `一舟两岸/新建游戏项目/`（核心代码、场景、着色器与精简资产）、`docs/`、`AGENTS.md` 与 `yongchang-fort-3d.html` 统一纳入版本管理；
  - 通过根目录 `.gitignore` 排除 `HD-2D学习项目/`（只读参考工程）、`资料/`、`汤和角色图/`、`一舟两岸/美术源文件/`（3.6 GB 源工程与视频）、`.godot/` 缓存与 `preview_shots/` 调试截屏，保留 `*.import` 导入元数据，确保仓库轻量且适合开源提交。
- **验证状态**：`git status` 与提交体量核验通过，首次提交已完成且工作区干净。

### 2026-11-28 16:12 · 完整对局玩法总装接入、全链路冒烟验证与实机截屏验收通过
- **改动文件**：`一舟两岸/新建游戏项目/scripts/pixel_actor_8dir.gd`、`一舟两岸/新建游戏项目/scripts/yongchang_battle_map.gd`、`一舟两岸/新建游戏项目/scripts/gameplay/battle_match_manager.gd`、`一舟两岸/新建游戏项目/scripts/gameplay/p2_commander.gd`、`一舟两岸/新建游戏项目/scripts/gameplay/battle_hud.gd`、`一舟两岸/新建游戏项目/scripts/gameplay/river_grid_manager.gd`、`一舟两岸/新建游戏项目/scripts/gameplay/crew_unit.gd`、`一舟两岸/新建游戏项目/scripts/gameplay/watergate_controller.gd`、`一舟两岸/新建游戏项目/preview_shots/match_01_对局开局全景与HUD.png`、`一舟两岸/新建游戏项目/preview_shots/match_02_控船高亮与敌船入闸.png`、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - **`pixel_actor_8dir.gd` 局部增量扩展**：运行期加入 `player_tanghe` 分组，新增 `tanghe_damaged` / `tanghe_fell_in_water` 信号、`apply_enemy_damage()`（严格遵循 `L` 键闪避无敌帧并触发闪避星芒与清脆叮响，免疫伤害）与 `set_safe_respawn_pos()`（落水优先复活至最近港湾安全岸台），原有动作、打击特效与物理插值 100% 保留；
  - **`yongchang_battle_map.gd` 完整对局总装**：新增 `@export var enable_battle_match: bool = true` 与 `@export var gameplay_balance: GameplayBalance`（Inspector 一键调全单位数值）；对局模式默认挂载 `BattleMatchManager`、保持双人同屏全景视角（`PRESETS[0]`）与 `_tanghe.player_controlled = true`、隐藏静态 `TrainingDummy` 与旧 `DebugHUD`、将鼠标左/右/滚轮 100% 让渡给 `P2Commander`（按 `F1` 可随时切换自由镜头调试），非对局及 `--capture-vfx-verify` 保持原样；
  - **汤和临时控船升级与视觉/编译细节修补**：`BattleMatchManager` 将无主船临时划行由 `F` 升级为 **`E` 键切入/退出临时控船模式（`WASD` 沿轴向划行 + `Q` 90° 旋转）** 并同步更新 `BattleHUD` 键位提示；修复 `river_grid_manager.gd` 与 `crew_unit.gd` 2 处 GDScript 严格类型推断、为 `P2Commander` / `WatergateController` 补充重开防节点重复保护，并提升 `P2Commander` 绿色轴向高亮格与悬停船影 `render_priority`（`6/7`）与水面高度（`water_y + 0.16`），确保在折射水面上 100% 清晰可见。
- **验证状态**：`Godot 4.7.2` 无头 `--import` + `--smoke-test-match` 全链路 5 大项全绿通过（`EXIT=0`：初始 4 港湾横向 `ALLY` 船、P2 轴向查询+平移+90°旋转、船手 `A*` 寻路与断路停步、上游波次刷船+北水闸开关夹伤、汤和无敌帧/受击扣血/防线归零/重开/胜负结算）+ `Forward+` 实机截屏 `match_01` / `match_02` 目视验收通过。

### 2026-11-28 15:48 · 永昌堡主战场地图「方案 A」全面改造与实机验收通过
- **改动文件**：`一舟两岸/新建游戏项目/scenes/yongchang_battle_map.tscn`、`一舟两岸/新建游戏项目/scripts/yongchang_battle_map.gd`、`一舟两岸/新建游戏项目/tools/build_plan_a_battle_map.py`、`一舟两岸/新建游戏项目/preview_shots/battle_01~04.png`、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - 按方案 A 重建主战场格局（单格 `2.50 m`，`GRID_ORIGIN=(-10, 0, -15)`）：正中 **`4` 格宽北水闸**（`NorthWatergate`，`row=-1, col 2..5`，`scale.x=2.0` 严丝合缝对齐门洞与碰撞）+ 上游 `2` 行刷怪缓冲水域（`row -3..-2`）；中央主河道 `8×10` 格（上段 `3` 行缓冲 → 中段正中 `2×3` **江心抢建石墩** `col 3..4, row 3..5` 顶面 `Y=0.56 m` 带精准静态碰撞与抢建细节 → 下段 `4` 行重汇水域）；左右各 `2` 个内凹 `2×3` **港湾小本营**（西 `col -2..-1` / 东 `col 8..9`，`row 2..4` & `6..8`，各配敞亭、内嵌河埠石阶、暖灯与 `1` 艘初始 `jiajing_ferry_astra.tscn` 共 `4` 艘小船）；底边 `Z=+10.0` 全宽敞开出水退场并加设克制暖红防线引导光带与 7 枚警戒浮标；
  - `yongchang_battle_map.gd` 完整保留热文件既有机制，新增方案 A 区域常量与查询接口（`is_in_main_river` / `is_in_upstream_zone` / `is_watergate_cell` / `is_central_pier_cell` / `get_harbor_at_cell` / `is_navigable_water_cell` / `is_past_defense_line` / `get_harbor_dispatch_pos`），更新俯视全景预设与汤和/演武靶安全开阔站位；
  - 所有建筑均在 `.tscn` 节点树中直接实例化 `res://scenes/placeables/**/*.tscn`，可直接在 Godot 编辑器中配合 `Grid Level Builder` 插件所见即所得微调，或通过 `tools/build_plan_a_battle_map.py` 一键重生成。
- **验证状态**：`Godot 4.7.2` 无头模式加载 `yongchang_battle_map.tscn` 零报错（`EXIT=0`）+ `Forward+` 实机截屏 `battle_01~04.png` 目视验收通过（4 港湾内凹无穿模、北水闸居中、江心石墩居中、底边全宽敞开、HD-2D 观感统一）。

### 2026-11-28 15:33 · 核心玩法与地图方案 A 正式定稿入档（半封闭水闸格局 / 4 港湾小本营 / 纯上帝视角象棋式控船与动态寻路）
- **改动文件**：`docs/02_Core_Gameplay.md`、`docs/06_Open_Questions.md`、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - **地图方案 A 定稿**：上方宽 `4` 格可破坏北水闸唯一入口（可开关夹人/干扰拆门，毁后常开）→ 上段宽阔缓冲水域 → 中段 `2×3` 江心抢建石墩（左右双分流、上下互通）→ 下段重汇水域 → 底部全宽敞开出水退场与居民区防线（`3` 点缓冲耐久：普敌越线扣 `1`、精英扣 `2`）；取消底部大本营，改为左右各 `2` 个内凹 `2×3` 港湾小本营（永不破坏、开局各 `1` 艘初始小船且损毁不刷新，当前版本停船暂不被争夺）；
  - **敌军越位冲线与节奏收敛**：敌军默认攻打汤和，纵坐标越过汤和且超距后直冲下边缘居民区；前期船少由汤和临时划船送至小本营，后期船多由 P2 拼路、P1 专心前线；
  - **P2 纯上帝视角象棋式操控与一船一人动态寻路**：取消 P2 手操小人，改为左键统一选中/确认（选己方船绿高亮前后单轴城堡式可移动格 + 悬停半透明船影 + 滚轮 `90°` 旋转 + 平滑航行随动；右键切选该船船手接力外推或再右键取消；选北水闸右键开关；选小本营左键派人），船手自动动态寻路（路变重算、断路即停、通路续跑、点击改道）；
  - **第一版玩法验证收敛**：仅复用现有 `1×2` 小船资产验证完整玩法闭环，新船型美术待玩法验证后统一制作；全单位移速预留可调参数以反推校准地图最终尺度。
- **验证状态**：文档同步完成（未改动任何工程代码或场景），待负责人下达下一步开发指令。

### 2026-11-27 18:54 · 窜天猴升级为敌人挂载 `AudioStreamPlayer3D` 空间音频（同步由低渐高起播 + 长尾距离衰减与多普勒）
- **改动文件**：`美术源文件/音频工程/build_cc0_combat_sfx.py`、`assets/audio/sfx/combat/enemy_launch_rocket_01..02.wav`、`scripts/audio/audio_manager.gd`、`scripts/actors/training_dummy.gd`、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - 重新精剪 `enemy_launch_rocket_01..02.wav` 恢复饱满响度并拉长啸叫尾音至 **`1.64~1.72s`**；
  - `training_dummy.gd` 挂载 **`AudioStreamPlayer3D`**（`unit_size=13.5`、`max_distance=68.0`、`ATTENUATION_INVERSE_DISTANCE`、`DOPPLER_TRACKING_PHYSICS_STEP`，直连 `Impact` 总线不被 `WorldMix` 低通锁喉），斩杀触发时与爆炸同步起播，前 `0.26s` 由真实系统时钟驱动音量从 `-14 dB` 平滑爬升至 `+1.8 dB`，随敌人高空飞远自然按距离衰减并带立体声方向追踪与多普勒降调，落水或消散时 `0.18s` 顺滑淡出。
- **验证状态**：`Godot 4.7.2` 重导 + 自检（7 轨总线、25 事件 / 50 SFX 流，`PASS=true`）+ 主战场无头启动零报错。

### 2026-11-27 18:45 · 飞踢全程锁高 + 斩杀黑白闪「近距巨响听力暂阻恢复」聚焦混音 + 窜天猴高昂抛物线与浓烟加强
- **改动文件**：`scripts/pixel_actor_8dir.gd`、`default_bus_layout.tres`、`scripts/audio/audio_manager.gd`、`scripts/vfx/impact_frame_controller.gd`、`scripts/vfx/combat_vfx_factory.gd`、`scripts/actors/training_dummy.gd`、`美术源文件/音频工程/build_cc0_combat_sfx.py`、`assets/audio/sfx/combat/enemy_launch_rocket_01..02.wav`、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - **空中疾跑飞踢锁定高度**：触发空中飞踢瞬间立刻 `velocity.y = 0.0`，整个飞踢前冲动作执行期间保持 `velocity.y = 0.0`（既不再因早按而继续上升、也不下落），动作结束或命中反冲后才恢复重力；
  - **斩杀飞踢音频聚焦与听力暂阻恢复**：音频总线升级为 7 轨，新增 `WorldMix`（承载 `SFX/Ambience/BGM/UI` 并挂载 `AudioEffectLowPassFilter`），`Impact`（爆炸声）独立直连 `Master`；进入黑白闪冲击帧瞬间立刻将 `WorldMix` 压低 `-18.5 dB` 并收闷低通至 `520 Hz`（爆炸声 100% 清晰不变），冲击帧结束后在 `1.05s` 内平滑恢复音量与高频清晰度；大幅压低并平衡 `enemy_launch_rocket` 音量与触发时机，彻底避免窜天猴盖过爆炸；
  - **窜天猴高昂抛物线与浓烟升级**：斩杀弹飞初速度上调至 `dir * 19.5 + Vector3(0, 12.2, 0)`（重力 `16.0`，最高冲上约 `+4.65 m` 高空弧线，最长飞行 `1.85s`）；`create_smoke_trail_emitter` 升级为 `110` 粒子高密橙焰转厚白灰烟柱，且飞行沿途每 `0.065s` 追加一簇 `spawn_rocket_smoke_puff` 火药烟团与火星。
- **验证状态**：`Godot 4.7.2` 7 轨总线（含 `WorldMix` 低通与独立 `Impact` 路由）、25 事件 / 50 流全量校验通过（`PASS=true`），主战场无头启动零报错。

### 2026-11-27 18:08 · 引入 CC0 1.0 实录战斗音频：真刀破空、古早街机飙血斩击、斩杀爆炸与敌人飞走「窜天猴」啸叫
- **改动文件**：`美术源文件/音频工程/cc0_sources/**`、`美术源文件/音频工程/build_cc0_combat_sfx.py`、`assets/audio/sfx/combat/{sword_swing_01..03,sword_hit_01..03,kick_hit_kill_impact,kill_shockwave_boom,enemy_launch_rocket_01..02}.wav`、`scripts/audio/audio_manager.gd`、`scripts/actors/training_dummy.gd`、`docs/10_Audio_CC0_Credits.md`、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - 检索并引入 `BigSoundBank` 与 `Freesound` 全部为 `CC0 1.0`（公有领域）的真实实录音频，经精剪去首尾静音与分层混音替换：`sword_swing_01..03`（真刀棚录破空，零迟滞、彻底区别于闪避）、`sword_hit_01..03`（实录斩肉 + 短促 `Bullet Blood` 飙血瞬态，还原古早街机格斗血肉斩击感）、`kick_hit_kill_impact` & `kill_shockwave_boom`（近距 10m 实录爆炸 + 明代火药轰鸣 + 爆炸碎屑，给斩杀飞踢清晰的情绪释放节点）；
  - 新增 `enemy_launch_rocket`（实录带哨音窜天猴 `whistlingrocket_3` / `Bottle Rocket Launch #2` 精剪啸叫段），挂在 `training_dummy.gd` 敌人进入 `launched_dead` 离开顿帧真正窜飞起飞的瞬间（`_state_timer >= 0.012`）播放，形成「爆炸定格 → 窜天猴啸叫冒烟飞走 → 撞墙/落水」完整爽感链；
  - 完整登记全部 `CC0 1.0` 素材作者、来源链接与剪辑记录于 `docs/10_Audio_CC0_Credits.md`。
- **验证状态**：`Godot 4.7.2` 全量重导与自检通过（6 总线、25 事件 / 50 SFX 流 + 14s 河道底噪 + 48s BGM，`PASS=true`），主战场无头启动零报错。

### 2026-11-27 17:43 · 战斗音效听感精修（锋刃破空/去“叮”锐器斩击/沉闷透体飞踢）+ 明代守城物理建模 BGM 接入
- **改动文件**：`美术源文件/音频工程/generate_game_sfx.py`、`assets/audio/sfx/combat/*.wav`、`assets/audio/sfx/ui/ui_click.wav`、`assets/audio/bgm/yongchang_watch_loop.wav`、`scripts/audio/audio_manager.gd`、`scripts/yongchang_battle_map.gd`、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - **挥剑破空重做（与闪避彻底区分）**：保留闪避衣袂呼风不变；挥剑彻底高通切除 `1550 Hz` 以下粗钝木棍风噪，改为 `0.15s` 极窄高频（`2500~12500 Hz`）利刃破空尖啸；
  - **挥剑命中去“叮”重构**：彻底移除带固定音高的金属正弦模态（根治类似 AI/按钮的“叮”声），改为纯非周期性锋刃瞬态切口 + 高频划裂「唰哧！」+ 极短无音高实感阻滞；
  - **飞踢命中全面沉闷化**：大幅低通压暗并移除完美/斩杀飞踢的高频叮当声，普通踢压实在 `40~650 Hz` 重闷「咚！」，完美飞踢采用 `0ms` 皮靴重砸 + `14ms` 延迟透体次低音内爆「咚—轰！」，斩杀飞踢改为巨型明军堂鼓蒙皮贝塞尔模态 + 低频深潜震荡；
  - **新增 48 秒无缝循环明代守城原声 BGM**（`bgm/yongchang_watch_loop.wav`）：Karplus-Strong 蚕丝古琴/古筝留白 D 羽五声拨弦 + 远处明军堂鼓心跳 + 极克制远岸低音洞箫 + 石院混响，接入 `AudioManager.start_battle_bgm()`、黑白闪顿帧自动压低与 `[N]` 独立音乐开关。
- **验证状态**：`Godot 4.7.2` 50 条 WAV（48 SFX + 14s 河道底噪 + 48s BGM）全量导入与自动校验通过（`PASS=true`），主战场无头启动零报错。

### 2026-11-27 17:19 · 游戏音效系统全面落地：物理建模多变体拟音库（49 条 WAV）+ 全局 AudioManager 与总线混音
- **改动文件**：`default_bus_layout.tres`、`project.godot`、`scripts/audio/audio_manager.gd`、`scripts/pixel_actor_8dir.gd`、`scripts/actors/training_dummy.gd`、`scripts/vfx/impact_frame_controller.gd`、`scripts/yongchang_battle_map.gd`、`assets/audio/**`（49 条 `.wav`）、`美术源文件/音频工程/generate_game_sfx.py`、`docs/04_Technical_and_Asset_Pipeline.md`、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - **100% 原创物理建模拟音（拒绝廉价 AI 糊味与机械单调）**：使用欧拉-伯努利非谐波钢刃共鸣、空腔木甲板 vs 青石板物理模态、Minnaert 气泡水声模型、明代青铜编钟泛音与永昌堡石院早期反射，批量生成 49 条 44.1kHz 16-bit 立体声 `.wav`（含青石板/木甲板双材质脚步各 4 变体、起跳/落地各材质 2 变体、挥剑/命中各 3 变体、普通踢/飞踢发射/普通命中/精英重甲铿锵/完美飞踢暴击/斩杀黑白闪/冲击波轰鸣、闪避瞬步与无敌帧青铜叮响、撞墙反弹、落水溅水、北水门铁链绞盘、竹木 UI 轻叩及 14 秒零接缝江南河道环境底噪）；
  - **全局 `AudioManager`（Autoload）与 6 轨总线**：配置 `Master(含柔限幅器)/SFX/Impact/Ambience/BGM/UI` 总线，内置**防连续重复抽样、音高/响度微随机、同帧节流防爆音、16+4 复音池**，以及黑白闪顿帧期间自动压低 `Ambience`（`-9~-14 dB`）的电影级留白；主战场接入 `[M]` 静音快捷键，并预留 `play_bgm()` 与同名覆盖无痛替换机制。
- **验证状态**：`Godot 4.7.2` 49 条 WAV 全量导入成功，主战场无头加载 + 自动校验 6 总线与 24 事件/48 SFX 流/1 环境流全部就绪，零报错。

### 2026-11-27 17:04 · 空中疾跑态严格锁定与特效延续 + 飞踢唯一条件约束为「空中且疾跑态」
- **改动文件**：`scripts/pixel_actor_8dir.gd`、`docs/02_Core_Gameplay.md`、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - 离地瞬间严格锁定 `_sprint_jumping`（仅真正处于地面疾跑中起跳或冲出高台时为 `true`）：滞空全程保留疾跑态与破风/红影残影特效（即使松开方向键与 `Shift` 也不解除，直到落地）；非疾跑起跳在空中按 `Shift` 不会中途改态，仅落地后才进入疾跑；
  - 凌空飞踢严格约束为 `not is_on_floor() and _sprint_jumping`（移除易被原地跳下落误触发的下坠速度判断）；普通走路/站立起跳在空中按 `I` 与地面按 `I` 完全一致，执行无前冲、无完美判定的普通踢击。
- **验证状态**：`Godot 4.7.2` 无头加载主战场零报错通过。

### 2026-11-27 16:46 · 按键操作重构：I 键独立踢击/空中飞踢、移除空中 J 触发、原地踢击不抬高不判完美
- **改动文件**：`scripts/pixel_actor_8dir.gd`、`scripts/yongchang_battle_map.gd`、`docs/02_Core_Gameplay.md`、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - `J` 键收拢为纯地面挥剑攻击（空中不再触发飞踢）；`I` 键统一为「踢击」入口，且动作本身不再额外抬升角色高度；
  - 接地按 `I` 执行**原地踢击**（紧贴地面不抬升、不长冲、不检完美飞踢，仅普通 `1` 血 / `0.6` 格击退）；空中按 `I` 且具备**跑跳动量或高处下落重力势能**（`velocity.y <= -1.8` 或带跑动起跳）时完整触发**凌空飞踢**（含甜蜜点完美飞踢与斩杀飞踢）；纯原地静止小跳按 `I` 亦不触发完美飞踢。
- **验证状态**：`Godot 4.7.2` 无头加载主战场零报错通过。

### 2026-11-27 16:37 · 闪避升为全状态最高打断优先级 + 原地无输入默认正后方后撤步
- **改动文件**：`scripts/pixel_actor_8dir.gd`、`docs/02_Core_Gameplay.md`、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - `trigger_dodge()` 提升为最高优先级：只要 `CD` 就绪（非阵亡/非落水/非闪避中），强制打断受击硬直、空中飞踢（含反冲阶段，并减缓闪避期空中坠落重力便于飞踢过头救命回船）、挥剑与跳跃；
  - 原地无方向键输入单按 `L` 改为向角色**正后方后撤步躲避**（`_dodge_dir = -_facing_world`，同时保持面朝原方向盯敌）。
- **验证状态**：`Godot 4.7.2` 无头加载主战场零报错通过。

### 2026-11-27 16:24 · 主角新增「闪避」瞬步位移技能（L 键 · 无敌帧 · 短 CD · 青白残影）
- **改动文件**：`assets/shaders/pixel_actor_hd2d.gdshader`、`scripts/vfx/combat_vfx_factory.gd`、`scripts/pixel_actor_8dir.gd`、`scripts/yongchang_battle_map.gd`、`docs/02_Core_Gameplay.md`、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - 按方案 B 复用 `sprint` 低伏前冲帧实现「闪避」位移技能（`L` 键触发，原测试受击移至 `O` 键）：沿输入/面朝方向高速前冲 **`1.0` 格（`2.50 m`，`0.22 s`）**、支持取消挥剑后摇、附带 **`0.25 s` 无敌帧**（`is_invincible()` 供敌方判定查询，且免疫受击）、较短冷却 **`CD = 0.75 s`**（HUD 实时显示就绪/倒计时）；
  - 为 `pixel_actor_hd2d.gdshader` 补充向后兼容的 `flash_color`/`flash_strength`，闪避无敌期主角泛起青白辉光，配合起手青白破风尘环与高密度青白瞬步残影（与疾跑红影清晰区分）。
- **验证状态**：`Godot 4.7.2 Forward+` 实机截屏（`vfx_verify_07_闪避瞬步残影与无敌辉光.png`）目视验收通过，零报错。

### 2026-11-27 16:12 · 挥剑刀光彻底重构：3D 立体双层交错曲面 + 贴手起刀 + 两段式残影渐隐
- **改动文件**：`assets/shaders/pixel_slash_arc.gdshader`、`scripts/vfx/combat_vfx_factory.gd`、`scripts/pixel_actor_8dir.gd`、`scripts/yongchang_battle_map.gd`、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - 彻底放弃单片 `PlaneMesh`，改用程序化 `ArrayMesh` 构建**双层立体交错斜劈剑弧**：主弧面内缘紧贴手持剑柄高度（`Y + 0.60 m`、内径 `0.18~0.34 m`）起手延伸至真实攻击边界 `1.50 m`，外刃垂直立起 `0.44 m` 流线型立体剑气厚壁，彻底根治角色朝右侧挥剑时“纸片只剩一条缝”的痛点；
  - 着色器升级为**两段式非对称节奏**（总时长 `0.36 s`：前 `0.08 s` 极速划满整道剑弧，后 `0.28 s` 保留暖金→朱红平行拉丝剑纹与像素碎点渐隐残影，辅以沿弧飘落的金红余烬火星）。
- **验证状态**：`Godot 4.7.2 Forward+` 实机多角度截屏（含正东右侧出刀峰值 `vfx_verify_01` 与残影渐隐阶段 `vfx_verify_01b`）目视验收通过，零报错。

### 2026-11-27 15:57 · 飞踢判定精准对齐靴底最远视觉边界 + 彻底根治移动相机抖动
- **改动文件**：`project.godot`、`scripts/pixel_actor_8dir.gd`、`scripts/yongchang_battle_map.gd`、`scripts/actors/training_dummy.gd`、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - 实测 `tanghe_flying_kick.png` 第 3 帧蹬直靴底像素最远前探距离为 `20~21 px`（`0.75~0.7875 m`），将飞踢前脚判定圆精准校准为 `kick_max_reach = 0.77 m`、`kick_foot_radius = 0.28 m`（前缘紧贴靴底，彻底消除之前 `1.50 m` 隔空踢人的不合理感），`B` 键调试橙圈同步对齐；普通挥剑保持不变；
  - 排查确认移动抖动根因为「角色在 60Hz `_physics_process` 移动 + 相机在变帧率 `_process` 追踪裸 `global_position` + 未开启 3D 物理插值」以及渡船呼吸跨频共用 `_time`；已在 `project.godot` 开启 `physics/common/physics_interpolation=true`，相机关闭自身物理插值并在 `_process` 中通过 `get_global_transform_interpolated().origin` + 帧率无关指数平滑跟随，瞬移/复活自动 `reset_physics_interpolation()`，渡船改用独立 `_phys_time`。
- **验证状态**：`Godot 4.7.2 Forward+` 实机运行与 `vfx_verify_06` 截屏核验零报错通过。

### 2026-11-27 15:50 · 挥剑精确圆-扇形相交判定修复 + B 键 3D 地面实时判定边界可视化
- **改动文件**：`scripts/pixel_actor_8dir.gd`、`scripts/actors/training_dummy.gd`、`scripts/vfx/combat_vfx_factory.gd`、`scripts/yongchang_battle_map.gd`、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - 将敌人受击半径 `hit_radius` 校准为与碰撞体一致的 `0.36 m`（精英 `0.42 m`），挥剑判定升级为精确“敌人受击圆 vs 挥剑扇形”几何相交（补齐近身 `0.45 m` 保底弧与敌人半径张角补偿，彻底消除贴身斜侧空刀），刀光圆心回归角色中心并微调斜劈角至 `28°` 实现视觉与判定 1:1 对齐；
  - 新增主战场 `B` 键一键开关（及 `show_hitbox_debug` 属性）的 3D 地面实时判定可视化：青绿=挥剑扇形（出刀闪金白）、浅蓝=近身保底弧、橙=飞踢判定圈（甜蜜点期闪金红）、黄=敌人受击圆环。
- **验证状态**：`Godot 4.7.2 Forward+` 实机截屏（`vfx_verify_06_攻击判定范围调试可视化.png`）目视验收通过，零报错。

### 2026-11-27 15:42 · 斩杀飞踢冲击波补齐 1 滴血伤害与统一范围规范
- **改动文件**：`scripts/pixel_actor_8dir.gd`、`docs/02_Core_Gameplay.md`、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - `pixel_actor_8dir.gd` 新增 `kill_shockwave_damage = 1`，斩杀飞踢爆出的范围冲击波对附近敌人造成 **`1` 滴血伤害** + 范围震退；明确普通与高级敌人的斩杀飞踢冲击波触发范围完全相同（统一 `kill_shockwave_radius = 3.60 m`）。
- **验证状态**：`Godot 4.7.2` 无头加载主战场零报错通过。

### 2026-11-27 15:37 · 挥剑斜劈刀光重构、攻击范围收紧与全击退距离 0.6× 缩放
- **改动文件**：`assets/shaders/pixel_slash_arc.gdshader`、`scripts/vfx/combat_vfx_factory.gd`、`scripts/pixel_actor_8dir.gd`、`scripts/yongchang_battle_map.gd`、`docs/02_Core_Gameplay.md`、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - 挥剑刀光重构为贴合汤和真实挥剑轨迹的「**右上 → 左下**」`42°` 倾斜月牙斜劈弧（前倾 `12°`、取消左右交替反扫、内径收窄至 `0.58`）；
  - 普通挥剑攻击范围收紧至 **`1.50 m`（`0.6` 格）半径、`105°` 张角**；
  - 全部非斩杀击退距离按 `0.3 / 0.5 = 0.6×` 等比缩减：普通敌人普攻 **`0.3` 格（`0.75 m`）** / 普踢 **`0.6` 格（`1.50 m`）** / 完美飞踢 **`1.8` 格（`4.50 m`）** / 斩杀冲击波 **`1.2` 格（`3.00 m`）**；精英敌人一律减半，斩杀飞踢冒烟弹飞不变。
- **验证状态**：`Godot 4.7.2 Forward+` 实机截屏（`vfx_verify_01_刀光边界与受击血花.png`）目视验收通过，零报错。

### 2026-11-27 15:28 · 飞踢甜蜜点校准、滴血制次数血条、精确网格击退与斩杀飞踢延长顿帧
- **改动文件**：`scripts/pixel_actor_8dir.gd`、`scripts/actors/training_dummy.gd`、`scenes/actors/training_dummy.tscn`、`scripts/vfx/impact_frame_controller.gd`、`scenes/yongchang_battle_map.tscn`、`docs/02_Core_Gameplay.md`、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - 完美飞踢时间窗校准为**与第 2 帧同步进入（`0.0833s`）至 `0.30s` 结束**；**斩杀飞踢**严格改为仅当“触发完美飞踢且本次 2 滴血伤害正好击杀敌人”时触发（普通飞踢/普攻致死不再触发冒烟弹飞与黑白闪）；
  - 改为整数滴血制（普通敌人 `3` 滴血 / 精英敌人 `5` 滴血；普攻与普通飞踢扣 `1` 滴，完美飞踢扣 `2` 滴），敌人头顶重做为直观的**分段次数格血条**；
  - 精确网格击退物理（`1` 格 = `2.50 m`）：普通敌人普攻半格（`1.25 m`）/ 普踢 `1` 格（`2.50 m`）/ 完美飞踢 `3` 格（`7.50 m`）；精英非斩杀击退一律减半，斩杀飞踢保持同等超级冒烟弹飞与撞墙反弹；
  - 斩杀飞踢黑白闪时长延长至 `0.220s`、`hitstop_time_scale = 0.008`、`4` 段反转，强化顿帧卡顿蓄爆感；同步将敌人设计专节写入 `docs/02_Core_Gameplay.md`（§6.2）。
- **验证状态**：`Godot 4.7.2 Forward+` 实机场景加载与分段次数格血条渲染截屏核验通过，零报错。

### 2026-11-27 15:05 · 双会话冲突修复（角色物理 + 战斗特效无损合流）与日志建制
- **改动文件**：`scripts/pixel_actor_8dir.gd`、`docs/09_Session_Worklog.md`、`AGENTS.md`、`docs/00_Project_Overview.md`。
- **关键变更**：
  - 将另一会话在 `pixel_actor_8dir.gd` 中新增的全套战斗特效与判定（刀光、扬尘、破风残影、三段甜蜜点飞踢、力传导刹停、黑白闪、斩杀冲击波）无损合流进 `_physics_process()` 真实 `Jolt Physics` 移动框架，并补齐落水水花与按真实地形高度生成冲击波环。
  - 建立本日志文档并在 `AGENTS.md` 固化“开工必读、收工必记”防覆盖铁律。
- **验证状态**：`Jolt Physics` 7/7 项碰撞回归全通过 + 主战场战斗特效/靶子接口零报错实测通过。

### 2026-11-27 14:46 · 战斗打击特效、演武测试靶与黑白闪冲击帧（另一并行会话）
- **改动文件**：`scripts/vfx/combat_vfx_factory.gd`、`scripts/vfx/impact_frame_controller.gd`、`scenes/vfx/impact_frame_overlay.tscn`、`assets/shaders/pixel_slash_arc.gdshader`、`pixel_shockwave.gdshader`、`pixel_starburst.gdshader`、`impact_frame.gdshader`、`assets/materials/vfx_impact_frame.tres`、`scenes/actors/training_dummy.tscn`、`scripts/actors/training_dummy.gd`、`scenes/yongchang_battle_map.tscn`、`scripts/yongchang_battle_map.gd`、`scripts/pixel_actor_8dir.gd`（后者已于 15:05 完成与物理系统的无损合并）。
- **关键变更**：
  - 实现 1:1 像素刀光边界、脚底扬尘、疾跑破风残影、三段甜蜜点飞踢、力传导刹停、完美飞踢黑白闪漫画冲击帧、斩杀范围冲击波及可受击/弹飞/落水地形杀的演武测试靶（`V` 重置、`F9` 预览黑白闪）。
- **验证状态**：已产出 `preview_shots/vfx_verify_01~05.png` 核验图。

### 2026-11-27 14:13 · 四项核心细节全面修复（碰撞体系 / 前景景深 / 折射水面 / 汤和阵亡贴地）
- **改动文件**：`scenes/placeables/**/*.tscn`（20 件包装场景）、`scripts/watergate_leaf_collider.gd`、`addons/grid_level_builder/rules/*.tres`、`project.godot`、`scenes/actors/tanghe_pixel_actor.tscn`、`scripts/pixel_actor_8dir.gd`、`scenes/yongchang_battle_map.tscn`、`scripts/yongchang_battle_map.gd`、`scenes/yongchang_hd2d_showcase.tscn`、`scripts/hd2d_showcase.gd`、`scripts/pixel_sprite_battle_verify.gd`、`assets/shaders/water_hd2d.gdshader`、`assets/materials/*water*.tres`、`assets/materials/*camera_attributes*.tres`、`assets/materials/hd2d_environment.tres`、`美术源文件/角色_汤和/修复汤和阵亡贴地动作.py`、`assets/sprites/tanghe/tanghe_death.png`、`docs/04_Technical_and_Asset_Pipeline.md`。
- **关键变更**：
  - 20 件模块化地图资产全部绑定精准碰撞并接入地图编辑器同名 `.tscn` 优先加载；规范 5 层 3D 物理层级并接入 `CharacterBody3D` 真实重力/爬坡/阻挡/落水复位；
  - 清理冗余 `FXAA/TAA`（保留 `MSAA 4x` + 六边形抖动散景），前后景深改为按镜头距离比例自适应；
  - 重构水面为屏幕折射 + Beer-Lambert 深度吸收 + 四尺度顺流碎波法线 + 浅滩焦散与分层涟漪泡沫；
  - 从 `Blender` 源头修正 `death` 动作披风与剑鞘穿地撑起身体的问题，重渲并重导平躺贴地的 8 向 `tanghe_death.png`。
- **验证状态**：`Jolt Physics` 7/7 项自动测试全通过；`Godot 4.7 Forward+` 实机截图（`battle_01~04`、`tanghe_verify_01~04`、`hd2d_01~04`）目视验收通过。
