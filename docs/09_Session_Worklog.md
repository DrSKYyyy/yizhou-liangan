# 跨会话开发变更日志（Session Worklog）

> **强制协作铁律（已写入 [AGENTS.md](../AGENTS.md)）**：
> 1. **开工必读**：任何新会话或并行代理在正式修改文件前，**必须先通读本页最近条目**，核对已有机制与共享热文件，严禁基于过时副本整文件覆写其他会话的成果。
> 2. **收工必记**：每次完成开发任务后，**必须在本页顶部按精简格式追加 1 条记录**（时间、主题、改动文件、关键机制/防覆盖红线、验证状态）。

---

## 共享热文件防覆盖红线（修改前务必先 Read 最新版再局部 Edit）

| 热文件路径 | 当前已集成的多会话核心机制（改时严禁丢弃任何一方） |
| --- | --- |
| `一舟两岸/新建游戏项目/scripts/pixel_actor_8dir.gd` | ① `Jolt Physics` 真实碰撞移动（`_physics_process` + `move_and_slide` + 重力/爬坡/落水复位/`GroundShadowRay` 贴地阴影/阵亡胶囊体切换）；② 战斗打击特效（1:1 像素刀光与扇形判定、脚底扬尘、疾跑破风残影、疾跑起跳全程完美飞踢、力传导刹停、黑白闪冲击帧与斩杀冲击波）；③ 对局受击/复活钩子（`player_tanghe` 分组、`apply_enemy_damage` 严格遵循 `L` 键无敌帧且受击清空 `_is_sprinting`/`_sprint_jumping`、`set_safe_respawn_pos` 与 `tanghe_damaged`/`tanghe_fell_in_water` 信号）；④ 沉浸细节（精灵克制弹性挤压/拉伸、受击白红闪与闪避青白闪互斥、精准闪避浮字、踩船压舷与起跳/落地摇船脉冲）。 |
| `一舟两岸/新建游戏项目/scripts/yongchang_battle_map.gd` | ① 比例自适应前后景深（`near=0.78×dist`, `far=1.18×dist`）与折射水面时段同步；② `_physics_process` 驱动水闸与渡船；③ `ImpactFrameOverlay` 黑白闪/震屏集成、`B`/`V`/`F9`/`M`/`N` 与 `--capture-vfx-verify`；④ 方案 A 扩容 `10×14` 网格坐标系常量与查询接口；⑤ 完整对局总装入口（`enable_battle_match`/`gameplay_balance` 导出、`BattleMatchManager` 挂载、全景镜头与鼠标让渡给 `P2Commander`、`F1` 自由镜头调试、`--smoke-test-match` 与 `--capture-match-verify`）；⑥ 活态水乡环境动态（火盆上升火星、树/苇/旌旗/灯笼/浮标微摆、顺流飘叶、偶发跃鱼涟漪与高空飞鸟、`set_river_current_surge` 水流增速/北闸涌沫联动及 `trigger_defense_line_flash` 防线浮标红闪）；⑦ 网页「雅致档」`_web_lite_mode` 渲染降级（关光柱/浮尘/补光/天空盒→`BG_COLOR`，`_update_living_diorama_fx(delta, do_cosmetic)` 活态减频 + 关鱼/鸟瞬态）——非 web 端须保持每帧全量，勿合并分支。 |
| `一舟两岸/新建游戏项目/scenes/yongchang_battle_map.tscn` | ① 全部模块化建筑均指向 `res://scenes/placeables/.../*.tscn`（勿改回 `.glb`）；② 方案 A 格局（居中 4 格北水闸 `NorthWatergate`、`CentralConstructionPier` 2×3 江心石墩、4 个内凹 2×3 港湾与 4 艘初始小船、`SouthDefenseLine` 全宽出水防线）；③ 保留 `RiverBedBody`、`StoneStackColliders`、`TrainingDummy` 与 `ImpactFrameOverlay`。 |
| `一舟两岸/新建游戏项目/assets/shaders/water_hd2d.gdshader` | 防渗边屏幕折射 + Beer-Lambert 深度吸收 + 四尺度顺流（`+Z`）碎波法线 + 浅滩焦散 + 分层岸线泡沫 + 单通道深度写入（勿改回不透明塑料高光）。 |
| `一舟两岸/新建游戏项目/scripts/gameplay/battle_hud.gd` | 暂停设置页「唯一选中源」契约：可选中控件必须 `FOCUS_NONE` 且禁止 `grab_focus()`（否则原生金框 + 自绘 `▶` 双高亮、D-pad 被内置 `ui_up/ui_down` 吞键）；按钮选中只走 `_apply_pause_button_highlight()`（金色底板 + 提亮，不再加 `▶ ◀` 造成换宽）；`debug_pause_selection_state()` / `pause_has_single_selection()` 为冒烟回归入口。 |

---

## 变更记录（最新在最前）

### 2026-12-03 22:35 · 整理积压改动为单次提交，准备公开仓库首发（收尾 6 步 · 第 1 步）
- **改动文件**：仅 Git 索引与 `docs/09_Session_Worklog.md`；**代码、场景与资产内容零修改**。
- **内容**：把工作区积压的 1000+ 个改动/新增文件（主菜单 `main_menu`、多端输入 `multiplatform_input_overlay`、叙事图鉴 `story_and_tutorial_overlay`、`battle_env`/`battle_props` 模块化场景与模型、原创战斗/UI/环境音效、一页式操作图鉴片段、UI 图标与字体子集等）整理为单次提交；仓库根 `README.md` / `LICENSE` / `build_baidu_h5.mjs` 纳入版本管理；核实 `.gitignore` 已排除 `参赛交付包/`、`HD-2D学习项目/`、`资料/`、`美术源文件/`、`.godot/`、`preview_shots/`、`builds/`、`exports/`。
- **体量**：入库 1508 个文件、约 41.2 MB，最大单文件 4.79 MB（`yongchang_watch_loop.wav`），无需 Git LFS。
- **验证状态**：全仓扫描 `*.gd/cfg/md/mjs/py/json` 未发现 API Key、密码、私钥；仓库内无 `.jks/.keystore/.p12/.pem`；`git diff --cached --stat` 无 `.godot/`、`preview_shots/`、构建产物混入。
- **防覆盖红线**：纯版本管理操作，未触碰任何共享热文件逻辑；后续会话仍按常规先 `git status` 核对再改动。

### 2026-12-03 18:20 · 网页端「流畅优先·雅致档」性能优化 + 三端交付包重导
- **改动文件**：`scripts/yongchang_battle_map.gd`；恢复 `build_baidu_h5.mjs`（仓库根）；新增 `参赛交付包/百度审核工具/{check.py,screenshot.py,web_smoke_check.mjs}`；`docs/09_Session_Worklog.md`。
- **根因**：上一版网页实际跑的是「平衡档」——丁达尔光柱、浮尘粒子、昼夜天空 Cubemap 重烘、每帧活态水乡微动、鱼跃/飞鸟瞬态生成全部开启；而真正的「第一档极速」`_enforce_web_lite_lighting_and_env()` 是**从未被调用的死代码**。`web_nothreads` 单线程下主线程 CPU 与填充率偏重，弱机型 WebView 持续卡顿。
- **核心优化（全部以 `_web_lite_mode` 隔离，PC Forward+ / KTR2 APK 零影响）**：
  1. **渲染层**：网页雅致档关闭丁达尔光柱（`_god_rays_root`）、浮尘粒子（`_motes_node`）、第二盏方向补光（`_fill_light`）；天空盒置空改 `BG_COLOR` + `AMBIENT_SOURCE_COLOR` 固定颜色环境光 + 关雾效 + 线性 tonemap，杜绝 `ProceduralSkyMaterial` 逐帧重烘与 Cubemap 重建；**保留青碧流动水面与暖色昼夜氛围**（背景色/太阳/环境光/水面色仍随 `mood` 插值）；
  2. **主线程 CPU 减负**：活态水乡微动（树/苇/旌旗/灯笼摇曳 + 浮标沉浮）在网页减频至 1/2 帧率（`_update_living_diorama_fx(delta, do_cosmetic)` 新增参数），鱼跃/飞鸟瞬态 `spawn` 在网页直接关闭；水流增速反馈与防线红闪每帧保留；
  3. **无效写入跳过**：`_apply_mood_dict` 中光柱/浮尘按 `visible` 跳过，天空走 `elif _web_lite_mode` 纯色背景，零逐帧无谓参数写入。
- **验证状态**：`--smoke-test-match` 8/8 `PASS`；H5 重导后 `node build_baidu_h5.mjs` 成功（wasm 5 片 + pck 4 片）；百度 `check.py <zip> --orientation landscape` 通过 `result=pass`（`CHECK_EXIT=0`）；Headless Chrome（SwiftShader WebGL2）加载交付目录 `canvasOk=true`、`pageErrors=0`，截屏亮度/色彩分析确认场景正常渲染（均值亮度 70.8、绿水面+暖色、非黑屏）；Windows 重导 `一舟两岸.exe` headless 启动 `EXIT=0`；KTR2 APK 重导并用同证书签名（`apksigner verify` 通过，`CN=Android Debug`）。
- **防覆盖红线**：网页性能档只允许经 `_web_lite_mode` 分支调节；`_update_living_diorama_fx` 现已带 `do_cosmetic` 参数，非 web 端必须保持每帧全量；恢复的 `build_baidu_h5.mjs` 与 `百度审核工具/`（check.py / screenshot.py / web_smoke_check.mjs）为交付链工具，勿再删除。

### 2026-12-03 17:21 · 修复暂停设置页手柄双重高亮（上下两处同时选中）与十字键被原生焦点吞键
- **改动文件**：`scripts/gameplay/battle_hud.gd`、`scripts/gameplay/battle_match_manager.gd`、`scripts/yongchang_battle_map.gd`、`docs/09_Session_Worklog.md`。
- **根因**：暂停页同时存在两套选中系统——自绘行 `▶` 箭头与 Godot 原生按钮焦点。底部 4 按钮 `FOCUS_ALL` 且 `_refresh_pause_focus_visuals()` 只对新选中按钮 `grab_focus()`、向上切到滑块行时从不释放旧焦点；同时按钮聚焦后十字键会被内置 `ui_up/ui_down` 焦点导航吞掉（实测焦点按钮时 `_unhandled_input` 收不到 D-pad），于是出现「上行已选中 + 底部按钮仍亮原生金框」并存，`A` 还会让焦点按钮进入按下态。
- **核心修复**：
  1. **暂停页退出原生焦点体系**：`CameraResetBtn` 与「继续游戏/操作图鉴/重新开始/退出游戏」统一 `focus_mode = FOCUS_NONE`，删除全部 `grab_focus()` 与 `focus` 样式覆盖；开/关暂停页调用 `get_viewport().gui_release_focus()` 清残留焦点，选中只由 `_pause_row_idx`/`_pause_focus_idx` 决定；
  2. **单一高亮表现**：滑块/下拉行保持 `▶` + 亮金文字；按钮行改为唯一金色底板（`_apply_pause_button_highlight()`）+ 提亮描字，不再叠加 `"▶ ◀"`，避免按钮换宽导致底排整体位移；
  3. **键鼠不退化**：`_unhandled_input` 新增键盘 `↑↓←→`/`WASD`/`Enter`/`Space` 走同一套自绘导航（`KEY_ESCAPE` 行为不变）；
  4. **新增回归接口**：`debug_pause_selection_state()` 输出 `highlight_count`/`arrow_rows`/`plate_buttons`/`pause_focus_count`/`gui_focus_owner`/`hover_buttons`，`pause_has_single_selection()` 供断言；
  5. **冒烟测试扩展**：`run_smoke_test()` 8d/8e 用真实 `_unhandled_input` D-pad 事件复现「横移到重新开始 → 上移 3 次到透视视野」路径，逐步断言仅 1 处高亮、0 原生焦点、焦点属主为空，并验证 FOV 左调 `-0.5°` 生效；
  6. **新增 `--capture-pause-verify`**：自动跳过序幕、`Start` 呼出暂停页、注入真实十字键并输出 `preview_shots/pause_01_选中透视视野_底部无残留高亮.png`、`pause_02_选中重新开始_唯一金色高亮.png` 与 `[PAUSE_VERIFY_RESULT]` JSON。
- **防覆盖红线**：暂停页可选中控件禁止再设 `focus_mode`/`grab_focus()`（否则原生金框与自绘箭头双高亮、D-pad 再次被内置焦点导航吞键）；按钮选中只走 `_apply_pause_button_highlight()`，勿再加 `▶ ◀` 文本。
- **验证状态**：`--smoke-test-match` 8/8 `PASS`（`errors: []`）；`--capture-pause-verify` `passed=true`，4 个检查点均 `highlight_count=1 / pause_focus_count=0 / gui_focus_owner=""`，实机截屏目视确认「▶ 透视视野」时底排无金框、选中「重新开始」时仅一处金底；`--capture-match-verify` 回归通过；Windows 版重导（`一舟两岸.exe` + `.pck`，headless 启动 `EXIT=0`）并重打 `一舟两岸_Windows版.zip`；KTR2 APK 重导并用原调试证书签名（`apksigner verify` 通过，`CN=Android Debug`，既有安装可覆盖升级；release 导出需先设 `GODOT_ANDROID_KEYSTORE_RELEASE_PATH/USER/PASSWORD` 指向既有调试库，否则会报找不到发布密钥库）；百度 H5 包按负责人指定范围本轮未重导，仍为 16:25 版本。

### 2026-12-03 16:25 · 修复单手柄误判双手柄 + 临时控船多端文案适配 + 暂停设置全参数手柄接管与高亮聚焦
- **改动文件**：`scripts/main_menu.gd`、`scripts/gameplay/{multiplatform_input_overlay,battle_match_manager,story_and_tutorial_overlay,battle_hud}.gd`。
- **核心改进**：
  1. **修复单手柄误识别为双手柄**：在 `MultiplatformInputOverlay` 中新增幽灵/虚拟 HID 设备名过滤（`is_phantom_joypad`/`get_real_joypads`）及真实活跃设备追踪（`record_joypad_activity`），仅当 2 支不同的实体手柄均产生真实按键/摇杆输入后才切换至双手柄模式，彻底解决单手柄时误判双柄的问题；
  2. **临时控船多端 UI 提示完整适配**：在 `BattleMatchManager` 中新增 `_format_temp_row_enter_hint()`，踏上无主船、击杀船手夺船及进入临时控船态的顶部告警条均按当前操控形态自动显示手柄（`Select(视图键) / L3(按下左摇杆)`、`左摇杆划行 / L1 旋转`）、触屏（`点右下「舵」`）或键鼠（`[E]`/`WASD`/`Q`）提示；
  3. **暂停设置页全参数手柄完全接管与强高亮反馈**：暂停页支持左摇杆/十字键上下遍历全部设置项（声音大小滑块、分辨率选项、恢复默认按钮、4 个相机参数滑块及底部 4 个主操作按钮），左右直接调参/切换，`A` 键确认、`B` 键关闭；当前选中行与按钮统一叠加亮金 `"▶ ... ◀"` 箭头、高对比明黄字体、3px 金框聚焦样式与提亮高亮，彻底解决选中状态不明显问题。
- **验证状态**：`--smoke-test-match` 全绿 `8/8 PASS`；Windows 桌面版 / KTR2 安卓 APK / 百度 H5 版三端交付包全部重编更新并通过百度 `check.py --set-orientation landscape`（`CHECK_EXIT=0`）。

### 2026-12-03 16:10 · 全 UI 手柄导航确认支持 + 双手柄免肩键方案（2 号手柄左摇杆+ABXY 控 P2）与单/双手柄差异提示
- **改动文件**：`scripts/main_menu.gd`、`scripts/gameplay/{multiplatform_input_overlay,story_and_tutorial_overlay,battle_hud}.gd`。
- **核心改进**：
  1. **全流程 UI 手柄可交互**：主菜单（摇杆/十字键切按钮 + `A/Start` 确认，带高亮聚焦框）、开场序幕与动态图鉴（`A/Start` 推进与确认、`B` 跳过/关闭）、暂停设置页（`Start` 呼出、`B` 继续、十字键切按钮 + `A` 确认）及结算终幕（十字键切换「再守一局/返回主菜单」+ `A` 确认、`B` 返回菜单）全部支持手柄零阻碍操作；
  2. **双手柄完全解放（P2 免肩键）**：接入 2 支手柄时严格按 `device` 分离——1 号手柄纯控 P1 汤和，**2 号手柄由「左摇杆/十字键移光标 + `A` 左键(按住框选) + `B` 右键/派人 + `X` 左旋 + `Y` 右旋」全权控 P2，无需任何肩键**；单手柄仍保留兼容方案（右摇杆+`R1/R2/L1` 或直接触屏）；
  3. **设置页与图鉴明确区分单/双手柄说明**：暂停设置页与军令图解动态提示“单手柄较紧凑、推荐双手柄解放 P2（左摇杆+ABXY 免肩键）”。
- **验证状态**：`--smoke-test-match` 8/8 `PASS`；Windows / KTR2 APK / 百度 H5 三端成品包全部同步重打，百度 `check.py --set-orientation landscape` 全项通过（`result=pass`）。

### 2026-12-03 16:00 · 多端操作图鉴/暂停页键位文案自适应 + 平板右上角暂停按钮触控冲突修复 + 三端定制古风游戏图标
- **改动文件**：`scripts/gameplay/{story_and_tutorial_overlay,battle_hud,multiplatform_input_overlay}.gd`、`project.godot`、`export_presets.cfg`、新增 `assets/ui/app_icon{,_192,_432}.png`。
- **核心改进**：
  1. **修复平板/手机点击右上角「暂停」无效**：`MultiplatformInputOverlay._handle_screen_touch()` 最高优先级检测 `BattleHUD.is_point_on_mobile_pause_button(pos)`（附 `+12px` 触控容错与放大至 `90×42` 按钮），避免被 P2 战场单指点击在 `_input` 阶段提前截走；
  2. **多端操作图鉴与暂停说明动态适配**：按运行环境（手柄/KTR2 掌机、触屏手机/平板、Web 混合端、PC 键鼠）自动切换「双人协防军令图解」6 组卡片与暂停页操作说明文案（不再在平板/掌机端写死 `WASD`）；
  3. **三端专属定制图标**：生成明代永昌堡水闸渡舟 HD-2D 方圆古风图标并制作透明圆角与安卓自适应满幅裁切版，完整接入 Windows 窗口图标、Android KTR2 启动器图标与 Web H5 图标。
- **验证状态**：`--smoke-test-match` 8/8 `PASS`；三端包体全部重新导出，百度 H5 `check.py --set-orientation landscape` 全项通过（`result=pass`）。

### 2026-12-03 15:44 · 网页端定版「第一档极速雅致画质」（仅保留流动水面/光柱/昼夜/活态水乡，关闭太阳实时阴影）
- **改动文件**：`scripts/yongchang_battle_map.gd`（`_web_lite_mode` 下关闭 `_sun.shadow_enabled = false`）。
- **说明**：网页 H5 保留第一档几乎零开销的青碧流动水面、丁达尔光柱、昼夜光影变化、活态水乡与船只摇晃/尾迹，关闭中等开销的实时阴影与易闪烁砖墙法线贴图，兼顾画面韵味与极致流畅；PC `Forward+` 与 KTR2 APK 不受影响。百度 `check.py --set-orientation landscape` 已重新通过（`result=pass`）。

### 2026-12-03 15:42 · 网页端切换「甜点平衡画质档」（加回流动水面/光柱/昼夜/活态水乡/太阳阴影，保留 0 卡顿尖峰与 0 砖缝闪烁）
- **改动文件**：`scripts/yongchang_battle_map.gd`、`scripts/gameplay/boat_entity.gd`。
- **核心配置（Web H5 专属平衡档，PC `Forward+` 满特效不变）**：保留全部底层性能根治成果（`getParameter` 影子状态缓存、`scaling_3d_scale = 1.0`、`DPR=1`、原生 Web Audio `Sample` 单总线、战斗着色器/刀光网格/敌兵图集启动预热、静止全景镜头与关闭砖墙法线贴图杜绝砖缝闪烁），同时恢复 24×24 轻量青碧流动水面、1024 太阳实时阴影、丁达尔光柱、午后→暮色→寒夜光影变化、活态水乡微动与船只尾迹/摇晃。

### 2026-12-03 15:19 · Chrome DevTools CPU 剖析定位并修复 WebGL2 `scaling_3d_scale < 1.0` FBO 阻塞缺陷与 Web AudioWorklet 混音桥接开销
- **改动文件**：`scripts/yongchang_battle_map.gd`、`scripts/audio/audio_manager.gd`、`project.godot`（`audio/general/default_playback_type.web=1`）、`build_baidu_h5.mjs`（高分屏 `devicePixelRatio` 温和限幅至 `1`）。
- **实测定位与修复**：通过 Chrome CDP CPU 采样及用户 240Hz 实机数据（平均 `208.4 FPS / 4.8ms`，仅 `2/626` 帧因首次编译/出招飙到 `129.2ms`）完成双重根治：① 锁定 `scaling_3d_scale = 1.0`、HTML 层限幅 `DPR=1` 并注入 `WebGL2RenderingContext` 影子状态缓存（消除 `373.2ms` `getParameter` 跨进程同步阻塞）；② Web 端切换原生 Web Audio `Sample` 播放并关闭 DSP 滤波器与额外声像总线；③ 在 `CombatVFXFactory` 增加挥剑立体刀光 `ArrayMesh` 静态缓存与 `prewarm_combat_shaders()`，并在 `yongchang_battle_map.gd` 主菜单阶段预热战斗着色器、敌兵图集与船只场景，彻底消灭实战首次出招/刷兵的 `129ms` 同步编译卡顿尖峰。复测 Chrome WebGL2 帧率 **`200+ FPS`（`avg ~4.9ms`）**，`0 Error`，百度 `check.py --set-orientation landscape` 全项通过。

### 2026-12-03 15:12 · 网页端专属极简无光影/无特化 Shader 性能版（保留 PC Forward+ 100% 原画质）
- **改动文件**：`scripts/yongchang_battle_map.gd`、`scripts/main_menu.gd`、`scripts/gameplay/boat_entity.gd`、`scripts/vfx/combat_vfx_factory.gd`（全部以 `OS.has_feature("web")` 隔离，PC/Android 零影响）。
- **核心瘦身（仅作用于 Web H5）**：
  1. **根治砖缝闪烁与阴影开销**：关闭太阳光/补光全部实时阴影（`shadow_enabled = false`，零阴影通道）、关闭全部建筑法线贴图与各向异性过滤（`normal_enabled = false`，`LINEAR_WITH_MIPMAPS`）、锁定战斗与主菜单镜头静止不微摆；
  2. **去特化 Shader 与装饰动态**：河面改为 `1×1`（2 面）普通无光纯色 `StandardMaterial3D`；天空改纯色无雾无后期（`BG_COLOR`、`sky = null`、`TONE_MAPPER_LINEAR`）；关闭全部活态水乡微摆、光柱、飘尘、船只尾迹/摇晃、脚尘与水波环，冻结昼夜光影变化，Web 3D 内部分辨率按 `960×540` 温和守护（2D UI 仍 100% 原生锐利）。
- **验证状态**：`--smoke-test-match` 8/8 `PASS`；百度 H5 重新导出并通过 `check.py --set-orientation landscape`（`result=pass`）；Chrome WebGL2 实机帧率与无闪烁画面已验收。

### 2026-12-03 15:01 · 根治 WebGL2 全链路卡顿（零重载秒开序幕 + 零 Transform Feedback 粒子重构 + 河面/阴影瘦身）并切换全端统一横屏半透明触控
- **改动文件**：
  - **主菜单原地复用 & 60fps 序幕**：`scripts/main_menu.gd`、`scripts/yongchang_battle_map.gd`、`scripts/gameplay/battle_match_manager.gd`、`scripts/gameplay/story_and_tutorial_overlay.gd`；
  - **零 Transform Feedback 粒子与资源缓存**：`scripts/vfx/combat_vfx_factory.gd`、`scripts/gameplay/enemy_raider.gd`、`scripts/gameplay/boat_entity.gd`、`scripts/actors/training_dummy.gd`、`scripts/gameplay/battle_hud.gd`；
  - **横屏半透明触控重构与三端打包**：`scripts/gameplay/multiplatform_input_overlay.gd`、`project.godot`、`README.md`、`参赛交付包/宣传文案_3篇开发者日志与B站视频脚本.md`。
- **核心机制与防覆盖注意点**：
  1. **消除「点击开始守城」与「序幕」卡顿**：`main_menu.gd` 不再调用 `change_scene_to_file()` 销毁重建永昌堡，而是隐藏菜单层、零耗时秒开共享 `StoryAndTutorialOverlay` 序幕，并在序幕/图鉴结束后通过 `yongchang_battle_map.activate_battle_match_from_menu()` 原地复用已合批地图启动 `BattleMatchManager`；兼容渲染器（WebGL2/移动）下开启全屏不透明暗墨序幕/图鉴/终幕期间自动挂起 `viewport.disable_3d = true`（关闭自动恢复），彻底杜绝序幕掉帧；
  2. **清零 WebGL2 `GPUParticles3D` Transform Feedback 编译与管线同步卡顿**：`CombatVFXFactory` 爆发粒子与火箭尾烟、`BoatEntity` 船尾/船头水花、兼容模式下的 `FloatingMotes`/`BrazierSparksFX`/`RiverDriftingLeaves`/`WatergateSurgeFoam` 统一改用静态共享 `QuadMesh`/`Gradient` 的 `CPUParticles3D`（PC `Forward+` 仍保留原版氛围粒子）；`EnemyRaider` 延迟懒创建窜天猴尾烟与 3D 音频节点并共享血条材质；
  3. **0 画质损失三角面与阴影瘦身**：`HD2DRiverWater` 河道网格由 `160×160`（`51,842` 面）降至 `24×24`（`1,152` 面，波浪/焦散全片元计算视觉一致）；对平铺石板地面（`px_stone_pave`）、`DistantLandscape` 及兼容模式水面小浮标/芦苇/细灯杆关闭 `cast_shadow`，阴影三角面直降 8.6 万+；Web 高分屏增加温和 `scaling_3d_scale` 守护（仅超过 1280×720 时温和限幅，2D UI 保持原生锐利）；
  4. **手机/H5 统一横屏 + 半透明浮层操控**：移除竖屏 `KEEP_WIDTH` 相机与底部黑托盘，锁定 `project.godot` `window/handheld/orientation=0` 与百度 H5 `orientation=landscape`；移动端/触屏下左下角悬浮半透明 P1 虚拟摇杆（自动避让百度左下角 86px 退出区）、右下角悬浮半透明矢量圆钮（剑/踢/跳/闪/舵/旋），屏幕其余区域直接归 P2 单指点击/拖框/长按右键；连接手柄（KTR2 掌机）时自动隐藏虚拟摇杆按键。
- **验证状态**：`Godot 4.7.2 --smoke-test-match` **8/8 全绿 `PASS`（`errors: []`）**；PC `Forward+` 实机截屏验证 100% 保持原版 HD-2D 景深/折射/SSIL/光柱画质；横屏半透明触控实机截屏通过；三端重新导出完成（Windows `53.64 MB`、KTR2 APK `48.01 MB`、百度 H5 `27.96 MB`）；百度官方 `aiapp-package-check --set-orientation landscape` 全项通过（`result=pass`）；Playwright Chrome WebGL2 端到端实测 **0 Error / 0 Warning**，主菜单 `158.9 FPS`、点击「开始守城」秒进序幕（首帧 `3.1ms`、序幕 `243.5 FPS`、图鉴 `240.1 FPS`）、进局首帧 `19.6ms`（`128.3 FPS`）、实战稳态 `p95 = 8.9-10.0ms`（`100-182 FPS`）。

### 2026-12-03 14:27 · 全端零画质损失性能深度优化（跨建筑/船体静态网格合批 + 天空盒重烘节流 + 图鉴安全重排与懒加载 + 字体子集瘦身）
- **改动文件**：
  - **新建通用静态合批工具**：`一舟两岸/新建游戏项目/scripts/vfx/mesh_batch_helper.gd`；
  - **热路径与渲染优化**：`scripts/yongchang_battle_map.gd`、`scripts/gameplay/{boat_entity,wall_banner_hud,story_and_tutorial_overlay,multiplatform_input_overlay}.gd`、`project.godot`、`export_presets.cfg`；
  - **资产瘦身与移动端纹理合规**：将 `assets/fonts/LXGWWenKaiLite-Subset.ttf` 裁剪至 `629 KB`（涵盖全工程 1447 字符，`SIL OFL 1.1`），并将 6 张 `5760×135` 超宽图鉴序列帧无损重排为 `1440×540`（6×4 网格，完美满足移动端/WebGL2 安全纹理边长上限）。
- **核心优化（PC `Forward+` 画质 100% 保持原样，Web/Android 完整保留阴影、丁达尔光柱、原分辨率与活态水乡）**：
  1. **跨建筑/船体/装饰静态合批**：按微像素纹理后缀归一化去重材质并将 `Stage` 纯静态建筑、`BoatEntity` 船体（缓存复用）、战旗木杆、船头饰与装饰 `VisualModel` 合并，使 `gl_compatibility` Draw Call 由 `1,895` 降至 `722`（船体 Surface 由 `155` 降至 `19`），`Forward+` Draw Call 由 `412` 降至 `261`；
  2. **根治隐形周期卡顿**：`set_match_time_progress()` 节流至 `0.45s` 并避免每帧修改 `ProceduralSkyMaterial` 强制重烘环境 Cubemap；`WallBannerHUD` 右战旗水流倒计时改为整秒刷新降低 10 倍离屏 SubViewport 重绘频率；`BoatEntity` 中立接管扫描加 `0.15s` 节流；`StoryAndTutorialOverlay` 改为按需懒加载 + `10fps` 帧变化重绘；`MultiplatformInputOverlay` 改为按需重绘；
  3. **导出净化与 Web 阴影配置**：`project.godot` 为 Web/Mobile 分别配置 `1024`/`2048` 阴影贴图尺寸（PC 仍保持 `4096` + `quality=3`）；`export_presets.cfg` 剔除旧展示/测试场景，三端包体同步直降 ~9 MB（百度 H5 `27.95 MB`、KTR2 APK `48.0 MB`、Windows `53.64 MB`）。
- **验证状态**：`Godot 4.7.2 --smoke-test-match` **8 大项全绿 `PASS`（`errors: []`）**；百度官方 `aiapp-package-check` 全项通过（`result=pass`、`orientation=portrait`）；Playwright Chrome WebGL2 手机竖屏实测 **0 Error / 0 Warning**，帧率达 `120-209 FPS`（`p50 = 4.2ms`、`max = 8.5ms`）。

### 2026-12-03 13:48 · 终轮多端适配与三端参赛包全链路收官（PC 暂停页清理+真实分辨率 / KTR2 掌机 APK / 百度 H5 竖屏面对面分片包 + 开源合规与文案）
- **改动文件**：
  - **暂停页清理与真实分辨率**：`一舟两岸/新建游戏项目/scripts/gameplay/battle_hud.gd`（隐藏玩家 1 测试无敌与全部刷船测试按钮；「窗口大小」升级为实际可用的「分辨率」下拉框并居中对齐显示器工作区，移动端/Web 自动隐藏并右上补齐轻量「暂停」按钮与手柄 `Start` 开关）；
  - **多端统一操控层与竖屏面对面双人**：新建 `一舟两岸/新建游戏项目/scripts/gameplay/multiplatform_input_overlay.gd`，联动 `scripts/pixel_actor_8dir.gd`、`scripts/gameplay/{p2_commander.gd,battle_match_manager.gd}`；支持 KTR2 掌机手柄（P1 左摇杆/十字键+A/X/Y/B/L2/Select，P2 右摇杆暗金光标+R1/R2/L1 及触屏直控）与手机竖屏面对面双人（下方留白避开百度底部 86px 禁用区放置 P1 虚拟摇杆与 5 枚自绘矢量图标古风圆钮，上方战场由 P2 轻点/拖框/长按 0.42s 触发右键+旋船浮钮）；
  - **渲染器自动降级、竖屏相机与开源古风字体**：`scripts/yongchang_battle_map.gd`、`project.godot`（PC 桌面 `Forward+` 零改动；`gl_compatibility` / Android / Web 自动关闭不兼容屏幕空间特效与后处理并切换轻量流动水波，竖屏自动切换 `KEEP_WIDTH` 相机将 16×16 战场完整置于屏幕上方；内置 `SIL OFL 1.1` 开源字体 `assets/fonts/LXGWWenKaiLite-Regular.ttf` 并开启移动端 `ETC2/ASTC` 压缩）；
  - **导出配置、开源合规与宣传材料**：新建 `一舟两岸/新建游戏项目/export_presets.cfg`、根目录 `LICENSE`（代码 `AGPL-3.0` + 原创资产 `CC BY 4.0`）、`README.md`（含 Dora `Godot 4.7` 运行说明与完整《AI 使用与素材声明》）、更新 `.gitignore`；产出三端交付包与宣传文案于 `参赛交付包/`（未入库）。
- **验证状态**：`Godot 4.7.2 --smoke-test-match` **8 大项全绿 `PASS`（`errors: []`）**；`Forward+` PC 暂停页与 `gl_compatibility` 9:16 竖屏实机截屏目视验收通过；Windows 发行版（`一舟两岸_Windows版.zip`）独立启动稳定运行；KTR2 Android APK（`yizhouliangan_ktr2.apk`，`apksigner` 签名）导出成功；百度 H5 分片离线包（`yizhouliangan_baidu_h5.zip`，单文件 `≤ 8 MB`）通过百度官方 `aiapp-package-check` 校验（`result=pass`、`orientation=portrait`）及 Playwright 手机竖屏浏览器实机零报错加载验证。

### 2026-12-03 12:29 · 修复开局左右初始小船（及北半河道船只）航行拖尾与水花被水面覆盖丢失 Bug
- **改动文件**：`一舟两岸/新建游戏项目/scripts/gameplay/boat_entity.gd`、`docs/09_Session_Worklog.md`。
- **根因与修复**：`HD2DRiverWater` 因屏幕折射位于透明通道且 `render_priority = 0`（原点在 `(0,0,0)`），开局左右两艘初始小船（`X = ±17.5, Z = -1.25`）距相机比水面原点更远，导致同样 `render_priority = 0` 的 `WakeRibbonMesh` / `SternWakeParticles` / `BowSprayParticles` 被排在水面之前绘制并遭水面覆盖；现将 `WakeRibbonMesh` 材质设为 `render_priority = 4`（高度微抬至 `Y = 0.045`）、船尾/船头水花粒子设为 `render_priority = 5`，确保全河道任意位置航行尾迹始终清晰浮于水面之上。
- **验证状态**：`Godot 4.7.2 --smoke-test-match` 8 大项全绿 `PASS` + `Forward+` 实机操控初始两船移动截屏目视确认 V 字尾迹与船尾碎浪清晰可见。

### 2026-12-03 11:37 · 取消像素角色暖金外描边，恢复纯净无描边像素立牌受光质感
- **改动文件**：`一舟两岸/新建游戏项目/assets/shaders/pixel_actor_hd2d.gdshader`、`docs/09_Session_Worklog.md`。
- **关键改动**：移除 `pixel_actor_hd2d.gdshader` 中的 `rim_color`/`rim_strength` 像素轮廓描边采样，恢复原先纯净无描边的像素立牌受光与闪避青白辉光表现。
- **验证状态**：`Forward+` 实机截屏验证零报错通过。

### 2026-12-03 10:38 · 实装古风开场序幕 + 一页式 6 组动态动画双人操作图鉴 + 「守·望」胜利升华终幕
- **改动文件**：
  - **新建独立叙事与动画图鉴层**：`一舟两岸/新建游戏项目/scripts/gameplay/story_and_tutorial_overlay.gd`；
  - **流程与复看入口接入**：`一舟两岸/新建游戏项目/scripts/gameplay/{battle_match_manager.gd,battle_hud.gd}`、`一舟两岸/新建游戏项目/scripts/main_menu.gd`、`docs/09_Session_Worklog.md`。
- **关键改动**：
  1. **古风开场序幕（`show_opening_prologue`）**：复用古风暗金卷轴 9-patch 面板，以 3 段逐行淡入的古风文字交代嘉靖三十七年（1558）温州龙湾永昌堡危局、汤和跨越岁月驰援与「以一舟『守』两岸」主题，支持点击/空格加速与一键跳过；
  2. **一页式「真实实机动画 + 文字」双人操作图鉴（`show_tutorial_sheet`）**：通过临时自动化导演脚本在 Forward+ 真实永昌堡战场录制 6 段高清特写操作循环并拼合为 `assets/ui/tutorial_clips/{p1_combat,p1_temp_boat,p1_potion,p2_camp,p2_boat_ctrl,p2_ram_big}.png`（每张 `5760×135` / `24` 帧，零视频解码开销、10fps 丝滑循环），展示框扩至 `196×110` 配古风暗金画框与底部微小进度条；首次交互进局自动展示、重开不打扰，并同步接入主菜单「双人操作指南」与 ESC 暂停页「操作图鉴」按钮随时复看；
  3. **胜利/失守古风终幕（`show_ending_epilogue`）**：守城胜利后呈现从 1558 永昌堡合拢望向四百余年后今日龙湾太平盛世的古风升华词，点题「守」与「望」及代代坚守，附战绩条、精简「史实与艺术创作小注」与「再守一局 / 返回主菜单」双按钮；自动化无头/截屏 CLI 模式自动跳过开场遮罩，确保回归测试零阻断。
- **验证状态**：`Godot 4.7.2 --headless --import` 零报错注册 `StoryAndTutorialOverlay`；`--smoke-test-match` **8 大项全绿 `PASS`（`EXIT=0`，`errors: []`）**；`Forward+` 实机截屏验收开场序幕、一页式动态动画图鉴与胜利终幕三幕画面排版规整、画风 100% 统一、零裁切零报错。

### 2026-12-03 09:56 · 台阶侧面频闪根治 + 站敌船清船手即时转中立 + 整船完整越线突破 + 北闸放大 + 相机上限/左上角血量回归 + 终轮 HD-2D 画面质感升级
- **改动文件**：
  - **场景与频闪/水闸**：`一舟两岸/新建游戏项目/tools/build_plan_a_battle_map.mjs`、`一舟两岸/新建游戏项目/scenes/yongchang_battle_map.tscn`；
  - **玩法、UI 与相机**：`一舟两岸/新建游戏项目/scripts/gameplay/{battle_match_manager.gd,river_grid_manager.gd,enemy_raider.gd,battle_hud.gd,wall_banner_hud.gd}`、`一舟两岸/新建游戏项目/scripts/yongchang_battle_map.gd`；
  - **终轮 HD-2D 画面质感**：`一舟两岸/新建游戏项目/assets/materials/battle_hd2d_environment.tres`、`一舟两岸/新建游戏项目/assets/shaders/hd2d_post.gdshader`、`一舟两岸/新建游戏项目/preview_shots/match_{01,02}_*.png`、`docs/09_Session_Worklog.md`。
- **关键改动**：
  1. **根治东/西营地北南端台阶侧面频闪**：`CorridorEndStone_N/S` 南/北侧面向长廊外推 `60 mm`（`Z ∈ [±9.94, ±10.24]`）、`X ∈ [±19.96, ±22.96]`、底面 `Y = 0.50`（高于 `WaterEdgeCurb` 顶 `0.48`），彻底封死 `MainBank_N/S` 在 `Z = ±10.00` 的共面与空心端面；
  2. **北水闸微放大防穿模**：`NorthWatergate` 与 `NorthGateBridgePlaque` 整体缩放 `(1.14, 1.12, 1.02)`，绞盘与闸口壁灯同步微调，大船过闸零擦边穿模；
  3. **站敌船击杀船手即时转中立/临时控船**：`BattleMatchManager._update_tanghe_interactions()` 补齐同船状态由 `ENEMY -> NEUTRAL` 时当帧立即调用 `set_tanghe_standing(true)`（无需离船再回），并在 `_sync_boat_enemy_clearance()` 增加无存活 `enemy_driver` 的敌船即时转中立兜底；
  4. **整船完整穿过警戒线突破规则**：水流不再在 `row 15` 瞬间销毁船只，改为先平滑推过红线，由 `_check_boats_breached_defense_line()` 在整船全部占格 `>= defense_line_row` 且滑行到位后统一触发 `_on_boat_exited_downstream()`，连船带船上全部单位一并移除，并按船上存活敌人数扣血（精英 `-2`，其余所有敌人含船手均为 `-1`）；敌人站在船上时不再单独提前破防；
  5. **相机上限收紧与左上角血量 UI 回归**：透视视野上限 `21°`、相机距离上限 `90 m`（默认同步收为 `90 m`）、前后偏移上限 `0 m`；清空北城墙左战旗的血量文字/图标（保留纯古风锦缎战旗实体），右旗倒计时保持不变，直接恢复启用 `battle_hud.gd` 原左上角常驻 `_tl_panel` 血量/防线面板并同步冒烟测试断言；
  6. **终轮 HD-2D 画面质感与移轴微缩景深升级**：`battle_hd2d_environment.tres` 开启轻量 `SSIL` 间接光并强化 `SSAO` 接触阴影、柔和 `Glow` 与饱和度/对比度；`hd2d_post.gdshader` 新增非对称五点多级 Mipmap 移轴景深（`tilt_top_focus_y = 0.095`, `tilt_bottom_focus_y = 0.78`, `tilt_blur_strength = 2.4`，保护「永昌堡」匾额、右侧倒计时战旗与主河道 100% 锐利，柔焦最顶远景与最底近景）及克制外圈移轴微色差；`yongchang_battle_map.gd` 精准收紧 90m 机位原生 3D 前后景深（`far = 1.19×dist`, `near = 0.82×dist`, `dof_blur_amount = 0.24`），提纯白/暮/夜江南青碧通透水色、拉大暖阳冷影反差、提亮北水闸丁达尔光柱并升级灯笼暖橙光晕（`omni_range >= 12m`）与多正弦火光呼吸摇曳；`water_hd2d.gdshader` + `battle_water_hd2d.tres` 强化像素风岸线/柱脚/船周接触白沫（`foam_distance = 0.62`）、水际湿润压暗咬合与聚拢鳞波高光；`pixel_actor_hd2d.gdshader` 新增顶/侧像素暖金轮廓边光（`Rim Light`）；`wall_banner_hud.gd` 为左战旗中央补齐纯装饰古风暗金水师菱徽；柔和化 `FloatingMotes` 消除水面杂点感。
- **验证状态**：`Godot 4.7.2 --headless --import` 零报错；`--smoke-test-match` **8 大项全绿 `PASS`（`EXIT=0`，`errors: []`）**；`Forward+` 实机截屏 `match_01` / `match_02` 目视确认东营地台阶侧面零黑洞零频闪、北水闸宽裕无穿模、左旗清空+左上角血量常驻回归及青碧通透 HD-2D 画面质感达标。

### 2026-12-03 00:08 · 沉浸与玩法体验全面优化（11 项全量实装）+ R4 全量 60Hz 压测抓虫修复与 Forward+ 目视验收
- **改动文件**：
  - **音频重制**：`一舟两岸/美术源文件/音频工程/generate_game_sfx.py`、`一舟两岸/新建游戏项目/assets/audio/bgm/yongchang_watch_loop.wav`、`docs/10_Audio_CC0_Credits.md`；
  - **场景与防频闪**：`一舟两岸/新建游戏项目/tools/build_plan_a_battle_map.mjs`、`一舟两岸/新建游戏项目/scenes/yongchang_battle_map.tscn`；
  - **着色器与昼夜光照**：`一舟两岸/新建游戏项目/assets/shaders/{water_hd2d,current_arrows_hd2d,selection_hd2d}.gdshader`、`一舟两岸/新建游戏项目/scripts/yongchang_battle_map.gd`；
  - **玩法交互、AI、VFX 与 UI**：`一舟两岸/新建游戏项目/scripts/gameplay/{p2_commander,crew_unit,battle_hud,battle_match_manager,boat_entity,enemy_raider,river_grid_manager}.gd`、`一舟两岸/新建游戏项目/scripts/vfx/combat_vfx_factory.gd`、`docs/09_Session_Worklog.md`。
- **关键机制与防覆盖注意**：
  1. **P2 交互与测试工具（R1.1 / R1.2 / R2.7）**：`P2Commander` 新增右键直点含船手己方小船直入 `BOAT_CREW_TRANSFER`（以本地顶点缓存防空 `ImmediateMesh` 报错，点空仍取消）；`BattleHUD` 暂停页新增「1血大船」测试按钮直刷 `durability = 1` 敌方 `2×4` 大船；新建 `selection_hd2d.gdshader`，全面替换 `CrewUnit` / `P2Commander` / `BoatEntity` 选框、倒三角与特效环为像素回纹方框与暗金浪纹船框（`wall_banner_hud.gd` 3D 古铜扣环硬件豁免保留）；
  2. **AI 与物理水花修复（R1.3 / R1.4 / R1.5）**：`EnemyRaider` 取消飞踢抛物线半途短计时器截断，确保落水穿过 `Y <= water_y` 必触水花与空间音效，并修正高岸 `OuterBankCol` 顶面及墙体碰撞反弹上限（`<= 3` 次后自然落稳清理）；敌方 `BOATMAN` 站上非沉没 `NEUTRAL` 小船自动接管为 `ENEMY`（大船不可夺回）；敌船沉没时仅 `BOATMAN` 规划撤离（跳过航行中船只且限制跨缝跳距 `<= 3.8 m`），`CrewUnit` 同步补齐沉船边缘跨缝跃离邻船逻辑防止被 `Ledge Guard` 阻断；非追击敌兵/船只持续慢速向 `+Z` 底线推进；
  3. **河道流水、向下阵列箭头与昼夜过渡（R2.6 / R3.8）**：强化 `water_hd2d.gdshader` 常态顺流波纹，`RiverCurrentWarningBand` 改用 `current_arrows_hd2d.gdshader` 绘制像素风向下流动阵列箭头并按预警/推进期驱动 `surge_mix`；`yongchang_battle_map.gd` 新增 `set_match_time_progress(t, reset_manual_override)` 实现 `day -> dusk -> night` 全参平滑插值，兼容 `T` 键手动调试且重开回正白天；
  4. **南岸开阔水域、东西营地频闪根治与高燃 BGM（R3.9 / R3.10 / R3.11）**：移除 `SouthBankBase`、`SouthFlatStoneBridge`、`SouthFrontHouse_0..5` 与 `SouthDeepHall_Center`，东西岸南延防露边；消除东西营地 `CorridorEndStone` / `CorridorRetainingCap` / `CorridorWaterEdgeCurb` 静态共面穿插并将 `DockGlowStrip`/`Halo` 改为单面分层禁写深度；`generate_game_sfx.py` 重制 `135 BPM` 原创明代守城 `BGM`（`28.444 s`，44.1kHz 16-bit 立体声无缝循环零削波）；
  5. **压测暴露缺陷热修（R4）**：修复 `CombatVFXFactory._spawn_burst_particles()` 与 `yongchang_battle_map.gd` 改用挂载于粒子节点自身的 `Tween` 清理，根治重开/节点提前销毁时的 `Lambda capture at index 0 was freed` C++ 报错；修复 `CrewUnit` 沉船撤离跨缝跳跃与 `EnemyRaider` 墙面反弹上限。
- **验证状态**：`Godot 4.7.2 --headless --import` 零报错退出 `0`；全量 60Hz 压测 `16/16` 全绿 `PASS`（`errors: []`，连续 5 次重开节点数恒定 `1206`、`mangled: []`、`stale: 0`）；`--smoke-test-match` **8 大项全绿 `PASS`（`EXIT=0`，`errors: []`）**；`Forward+` 实机截屏确认白天/暮色/夜晚三阶段过渡、开阔南岸零露边、像素选框/水流箭头及静止/微跟随东西营地零 `Z-fighting` 频闪；`yongchang_watch_loop.wav`（44.1kHz/16-bit/立体声/`0` 削波/无缝循环）核验通过。

### 2026-12-02 19:33 · 左右居中单营地 + 全员可通行青石长廊/地图边界 + 北城墙双战旗融合 UI + 统一水流与默认相机构图定稿
- **改动文件**：
  - **场景与构建脚本**：`一舟两岸/新建游戏项目/tools/build_plan_a_battle_map.mjs`、`一舟两岸/新建游戏项目/scenes/yongchang_battle_map.tscn`；
  - **北城墙融合 UI 与瘦身 HUD**：`一舟两岸/新建游戏项目/scripts/gameplay/wall_banner_hud.gd`（新建）、`一舟两岸/新建游戏项目/scripts/gameplay/battle_hud.gd`；
  - **网格/边界/统一水流/P2 引导与主控**：`一舟两岸/新建游戏项目/scripts/gameplay/{river_grid_manager.gd,boat_entity.gd,crew_unit.gd,enemy_raider.gd,p2_commander.gd,battle_match_manager.gd}`、`一舟两岸/新建游戏项目/scripts/yongchang_battle_map.gd`、`一舟两岸/新建游戏项目/preview_shots/match_{01,02}_*.png`、`docs/09_Session_Worklog.md`。
- **关键机制与防覆盖注意**：
  1. **左右居中单营地 + 临水青石长廊 + 正式地图硬边界**：取消原 4 个内凹港湾，岸线拉直于 `X = ±20.0`；在左右中段（`rows 4..11`, `Z ∈ [-10, +10]`, `col = -1 / 16`）建成 `3.0 m` 宽平坦青石长廊（`CORRIDOR_Y = 0.52 m`，紧贴甲板 `0.48 m`），兵站主屋与配房整体后缩至 `X = ±26.8` 高台后彻底根治 `21-22°` 低斜角遮挡；长廊外沿 `X = ±22.65` 与南北端 `Z = ±10.05` 设立 Layer 1 实体挡墙 + `RiverGridManager` `WALL` 硬截断，汤和、我方船手、敌兵全员可在长廊无缝行走、靠岸平步跨船与交战且不可走出地图边界；
  2. **开局 2 艘初始小船 + 全面移除免疫水流**：开局改为左右长廊边各 1 艘己方小船（`InitBoat_camp_west` / `InitBoat_camp_east`）；移除 `HARBOR_WATER` 与 `in_safe_harbor` 水流免疫，全河道船只统一遵循同一水流规则；
  3. **北城墙敌台双战旗 3D 融合 UI（`WallBannerHUD`）+ HUD 大瘦身**：在北水闸左右敌台正面平整石墙（`X = ±15.5, Y = 4.15, Z = -19.02`，`5.2 × 3.25 m`）挂设两面带木杆铜帽的古风 3D 战旗（独立 `640×380` `SubViewport` + `UPDATE_ONCE` 按需重绘零逐帧开销），左旗展示汤和气血与防线盾牌、右旗展示坚守倒计时与水流推进；彻底移除右上角统计与底部操作栏（操作说明已迁入 `ESC` 暂停设置页）；原左上角与顶部中央 HUD 面板**完整保留未删**，默认经 `use_wall_banner_hud = true` 隐藏以便随时一键回滚；临时告警横幅上移至 `top = 18 px` 与战旗/「永昌堡」匾额零遮挡；
  4. **P2 营地视觉引导与默认相机构图定稿**：左右长廊临水沿铺设青金登船光带与悬浮古风牌标（`西营/东营 · 点击派人`），点击长廊或后方营地大门均可高容错选中，实时高亮所有靠岸/连通可达船只并绘制沿廊 3D 登船路线；基于用户实测参数微调定稿「恢复默认」相机为 **`倾斜俯角 22.0° / 透视视野 17.5° / 距离 91 m / 前后偏移 -2.1 m`**（适度收紧水平微跟随至 `±0.65 m`），实机画面四边 0 露馅且左右双营地、北墙双战旗与南岸防线全入画。
- **验证状态**：`Godot 4.7.2 --headless --import` 零报错；新长廊网格/边界/60Hz 全员跨船踢击专项测试全绿；`--smoke-test-match` **8 大项全绿 `PASS`（`EXIT=0`，`errors: []`）**；`Forward+` 实机截屏（`match_01`、`match_02`、暮色选营地与 `ESC` 暂停页）目视终验全项通过。

### 2026-12-02 18:40 · 升级默认对局相机为透视斜角构图（22°/27°/76m，零露边）并在 ESC 设置页开放实时调参
- **改动文件**：`一舟两岸/新建游戏项目/scripts/yongchang_battle_map.gd`、`一舟两岸/新建游戏项目/scripts/gameplay/{battle_hud.gd,battle_match_manager.gd}`、`一舟两岸/新建游戏项目/preview_shots/match_{01,02}_*.png`、`docs/09_Session_Worklog.md`。
- **关键改动**：
  1. **透视斜角默认机位**：将 `PRESETS[0]` 由超长焦准正交（`FOV 8° / Pitch 35° / Dist 219m / Z +0.8m`）调整为更具纵深立体感的透视斜角（`FOV 22° / Pitch 27° / Dist 76m / Z +2.4m`），保持对局模式温和景深（`dof_blur_amount=0.055`）并略收微跟随安全限幅，确保四座港湾、底部防线全入画且顶边北城墙严密遮挡、0 露馅；
  2. **ESC 暂停设置实时调参**：在 `yongchang_battle_map.gd` 暴露 `get_match_camera_settings()`、`set_match_camera_settings()`、`reset_match_camera_settings()`；在 `BattleHUD` 暂停设置页新增「视角与相机（拖动实时预览）」区块（倾斜俯角 `12-55°`、透视视野 `8-48°`、相机距离 `28-240 m`、前后偏移 `-8.0 至 +12.0 m` 与「恢复默认」按钮），并将暂停遮罩透光度调轻至 `0.36` 便于所见即所得实时预览。
- **验证状态**：`Forward+` 实机截屏（`match_01`、`match_02` 及暂停设置面板截屏）目视确认构图立体、四边 0 露馅、面板排版齐整；暂停态实时改参 & 恢复默认自动化校验通过（`live=true, reset=true`）；`Godot 4.7.2 --smoke-test-match` 8 大项全绿 `PASS`（`EXIT=0`，`errors: []`）。

### 2026-12-02 18:29 · 全量沉浸感细节与配套情境音效全链路实装（船体晃动 + HD-2D V字尾迹水花 + 活态水乡 + 战斗/P2手感 + 18组原创音效）
- **改动文件**：
  - **新增原创音效与音频引擎**：`一舟两岸/美术源文件/音频工程/generate_immersion_sfx.py`、`一舟两岸/新建游戏项目/assets/audio/sfx/{env,ui,combat}/*.wav`（18 组 34 个原创 WAV）、`一舟两岸/新建游戏项目/scripts/audio/audio_manager.gd`、`docs/10_Audio_CC0_Credits.md`；
  - **新增/升级 HD-2D 着色器与特效工厂**：`一舟两岸/新建游戏项目/assets/shaders/{boat_wake_hd2d,water_ripple_ring_hd2d,flag_wind_hd2d,pixel_actor_hd2d}.gdshader`、`一舟两岸/新建游戏项目/scripts/vfx/combat_vfx_factory.gd`；
  - **玩法、角色、环境与 HUD 全联动**：`一舟两岸/新建游戏项目/scripts/gameplay/{boat_entity,enemy_raider,crew_unit,p2_commander,battle_match_manager,battle_hud}.gd`、`一舟两岸/新建游戏项目/scripts/{pixel_actor_8dir,yongchang_battle_map}.gd`、`一舟两岸/新建游戏项目/preview_shots/match_{01,02}_*.png`、`docs/09_Session_Worklog.md`。
- **关键机制与防覆盖注意**：
  1. **船体纯视觉二阶弹簧阻尼晃动（零碰撞漂移）**：`BoatEntity` 仅对 `VisualModel`/`Oars` 等纯视觉子节点与 `_flag_root` 施加垂向沉浮与横/纵摇，暴露 `register_deck_step_load()`、`apply_rocking_impulse()`、`apply_wave_nudge()`；`_ferry_body` 刚体、`CollisionShape3D`、船壳 SDF 与 `last_frame_delta_transform` 保持 `100%` 零偏移；
  2. **HD-2D 像素风全套水体交互**：新增像素量化 V 字破浪尾迹（`boat_wake_hd2d.gdshader`，按真实速度矢量对齐、兼容 1×2 小船与 2×4 大船）、船头水珠、转向外弧甩水、划桨/摇橹入水涟漪、沉船周期涌泡与浮木、撞船震屏与邻船水波传导，以及水流前兆动态提速水面 `flow_speed` + 北水闸三联拱进水白沫；
  3. **战斗、角色与 P2 沙盘手感**：`pixel_actor_hd2d.gdshader` 补齐 `MODEL_MATRIX` 缩放保留（保持单位法线防受光闪烁），三类角色接入克制弹性挤压/拉伸与 `0.10 s` 受击白闪；敌兵新增可打断出刀前摇预警闪光 + `enemy_telegraph` 声效、拆桥落水强化水花/轻震屏/浮字；水手新增 `play_order_ack_hop()` 应答轻跳；P2 全面升级为 6 类语义分态沙盘拟音 + 3D 落点水纹确认标；
  4. **活态水乡与 HUD 微动效**：零改动 `.tscn`，运行期自动挂载火盆火星、24 处榕树/芦苇/旌旗/灯笼微摆、15 处浮标浮沉与防线受击红闪、河道顺流飘叶、偶发跃鱼涟漪与远景飞鸟；HUD 新增平滑弹性告警横幅、心形/盾牌抖动与回血弹跳、边缘受击暗角、最后 30s 倒计时战鼓心跳，并清理过时的「打桨 / 爬梯 / 毁桨」文案；
  5. **18 组新增原创音效与左右声像**：`AudioManager` 新增 4 条运行时 `SFX_L2/L1/R1/R2` 声像子总线（自动归入 `SFX -> WorldMix`）、`play_sfx_at()` 与 `pulse_river_ambience()`。
- **验证状态**：`Godot 4.7.2 --headless --import`（34 个新 WAV 与 3 个新着色器零报错导入）+ 音频/船水/角色/对局四项专项 60Hz 自测全绿 + `Godot 4.7.2 --smoke-test-match` **8 大项全绿 `PASS`（`EXIT=0`，`errors: []`）** + `Forward+` 实机截屏（`match_01`、`match_02` 及航行尾迹/受击暗角/回血浮字特写）目视验收通过。

### 2026-12-02 17:36 · 修复从船上派船手凭空复制多出一人及刚派出时原船操控短暂卡住 Bug
- **改动文件**：`一舟两岸/新建游戏项目/scripts/gameplay/{p2_commander.gd,boat_entity.gd,crew_unit.gd}`、`docs/09_Session_Worklog.md`。
- **根因与修复**：
  1. `P2Commander._confirm_boat_crew_transfer()` 原先在 `withdraw_one_ally_crew()` 解绑旧 `CrewUnit` 后又调用 `_spawn_crew_unit()` 凭空新建 1 人，导致每次从船上派人都复制多出 1 名船手；现改为新增 `BoatEntity.pick_crew_for_transfer()`，直接调度原船上现有的真实 `CrewUnit`（有空闲船手优先派空闲船手，仅剩掌舵手时派掌舵手），确保船手总数严格恒定；
  2. `CrewUnit.set_destination_boat()` / `set_destination_cell()` 原先在置位 `_has_active_move_order = true` 前就调用 `detach_from_stationed_boat()`，且 `BoatEntity._pick_idle_deck_crew()` 未排除正在离开的本人，导致刚要离开的船手被原船当场重新抓回掌舵、原船操控短暂卡死；现改为先置位 `_has_active_move_order = true` 再脱离原船，并在 `on_stationed_crew_detached(crew)` 中向 `_pick_idle_deck_crew(crew)` 传入排除对象。
- **验证状态**：60Hz 专项测试 7/7 全绿（1 人船/2 人船派船手总人数均 100% 恒定、1 人船瞬间转中立且不回抓、2 人船保持 `ALLY` 且零卡顿立即可控、目标船抵达转 `ALLY`）+ `Godot 4.7.2 --smoke-test-match` 8 大项全绿 `PASS`（`EXIT=0`，`errors: []`）。

### 2026-12-02 17:16 · 修复大船撞小船提前隔空沉船 Bug（改为真实船壳几何接触帧触发）
- **改动文件**：`一舟两岸/新建游戏项目/scripts/gameplay/boat_entity.gd`、`docs/09_Session_Worklog.md`。
- **根因与修复**：
  1. 原 `_update_sailing_progressive_unlock()` 在大船航行途中按 `_trigger_ram_for_step_index(cur_idx + 1)` 提前 1 整格（`2.5 m`）结算撞击（1 格短距也在 `progress >= 0.45` 提前触发），导致大船尚未触及小船就隔空触发 `start_sinking()`；
  2. 新增双向真实船壳接触检测 `_check_big_ship_real_hull_contact()` 与逐帧检测 `_check_big_ship_active_ram_contacts()`，仅当大船前进端船壳与小船真实船壳发生几何接触的那一帧才触发小船沉没与大船扣耐久；终点 `_trigger_ram_for_step_index()` 同步校验接触或占格重叠，避免躲开的小船被隔空撞沉。
- **验证状态**：60Hz 专项撞船时机测试通过（大船驶向隔 1 格小船全程无提前沉船，直到第 `229` 帧船头肩部真实触碰小船船尾瞬间才触发沉没，`no_premature_sink=true`）+ `Godot 4.7.2 --smoke-test-match` 8 大项全绿 `PASS`（`EXIT=0`，`errors: []`）。

### 2026-12-02 17:00 · 延长玩家 1 踢击判定距离至与普攻一致（1.50 m）并升级为无盲区前向胶囊判定
- **改动文件**：`一舟两岸/新建游戏项目/scripts/pixel_actor_8dir.gd`、`docs/09_Session_Worklog.md`。
- **关键改动**：将 `kick_max_reach` 由 `0.77 m` 延长至 `1.50 m`（与 `sword_attack_range` 完全一致，胶囊半径 `0.34 m`），并将 `_check_flying_kick_collision()` 由单圆升级为从角色中心向前延伸至 `1.50 m` 的前向胶囊段判定（消除近身盲区），同步更新 `B` 键调试判定可视化。
- **验证状态**：`Godot 4.7.2 --smoke-test-match` 8 大项全绿 `PASS`（`EXIT=0`，`errors: []`）。

### 2026-12-02 16:52 · 大船玩法大幅简化（去船桨掉血/首撞即停/禁争夺/5船手实装）+ 修复武士跳水自杀 + 玩家 1 控船长按连移与受击退出 + 冻结船手转弱武士
- **改动文件**：`一舟两岸/新建游戏项目/scripts/pixel_actor_8dir.gd`、`一舟两岸/新建游戏项目/scripts/gameplay/{boat_entity.gd,river_grid_manager.gd,enemy_raider.gd,battle_match_manager.gd}`、`docs/09_Session_Worklog.md`。
- **关键改动**：
  1. **移除大船船桨掉血与破坏**：`damage_nearest_oar` / `destroy_nearest_oar_on_side` 停用，玩家 1 普攻不再打桨、小船侧撞仅扣大船耐久，4 只船桨全程保持完好随大船共沉；大船总耐久保持 `6`，撞击规则简化为**撞毁第一艘撞到的小船（不分阵营）并立即停下**；
  2. **修复大船武士跳水自杀 Bug**：`RiverGridManager.is_cell_walkable_for_crew()` 排除航行/旋转船只的未来空水路径锁格；`EnemyRaider` 触发抛物线跳上下大船与精英跨缝跳跃前强制校验 `query_walkable_surface()` 与真实船壳承托，杜绝向空水起跳；
  3. **升级玩家 1 按 `E` 临时控船**：新增 `_poll_tanghe_hold_rowing()` 支持长按方向键持续沿船轴连贯移动；在 `_apply_damage_to_tanghe()` 中补齐受击立即调用 `_exit_tanghe_rowing_mode(true)` 退出控船状态；
  4. **大船改为纯敌方船只 + 初始 4 船手 + 1 掌舵手实体站甲板**：`can_be_captured()` / `set_tanghe_standing()` / `assign_enemy_driver()` 禁止玩家 2 争夺大船且大船失控转中立后永不可被任何一方夺回（自然随水流漂流）；大船生成时直接在甲板 4 桨位旁与船尾矮舵位实体生成 `4` 名敌方船手 + `1` 名掌舵船手；
  5. **冻结敌方船手转弱武士设计**：停用 `_check_boatman_isolation_convert()` 与 `_on_big_ship_cabin_deploy_requested()`，简化核心玩法，同步更新冒烟测试项 7 与 8b。
- **验证状态**：专项 60Hz 测试 4/4 全绿（大船初始 5 船手在甲板、孤立大船航行期间 `0` 武士跳水、控船受击立即退出）+ `Godot 4.7.2 --smoke-test-match` 8 大项全绿 `PASS`（`EXIT=0`，`errors: []`）。

### 2026-12-02 16:29 · 在 ESC 暂停设置页新增「召唤小船 / 召唤大船」测试功能按钮
- **改动文件**：`一舟两岸/新建游戏项目/scripts/gameplay/{battle_hud.gd,battle_match_manager.gd}`、`docs/09_Session_Worklog.md`。
- **关键改动**：在 `BattleHUD` 暂停设置页的「玩家 1 测试无敌」下方新增「测试刷船」一行（含「召唤小船」与「召唤大船」两个古风三态按钮，`FOCUS_NONE`），接入 `BattleMatchManager._on_debug_spawn_small_boat_requested()` 与 `_on_debug_spawn_big_ship_requested()`，点击即可自动在主河道上方空闲航道直接刷出 1 艘完整编制的敌方小船或 2×4 敌方大船。
- **验证状态**：`Godot 4.7.2 --smoke-test-match` 8 大项全绿 `PASS`（`EXIT=0`，`errors: []`）。

### 2026-12-02 16:24 · 移除大船船尾小房子与梯子机制（全敌兵抛物线跳上下大船）+ 小船掌舵手固定至船头小旗处与旗色强化
- **改动文件**：`一舟两岸/美术源文件/大船与折断小船/build_enemy_big_ship.py`、`一舟两岸/新建游戏项目/assets/models/battle_props/enemy_big_ship.glb`、`一舟两岸/新建游戏项目/scenes/placeables/battle_props/enemy_big_ship.tscn`、`一舟两岸/新建游戏项目/scripts/pixel_actor_8dir.gd`、`一舟两岸/新建游戏项目/scripts/gameplay/{boat_entity.gd,enemy_raider.gd,crew_unit.gd,battle_match_manager.gd}`、`docs/09_Session_Worklog.md`。
- **关键改动**：
  1. **大船模型精简（保留矮木舵）**：移除 `build_enemy_big_ship.py` 中的船尾小房子（`add_stern_cabin`）与左右绳梯（`add_rope_ladders`），护舷女墙连成完整一体，保留船尾矮木舵柄座并经 `Blender 5.2` 重新导出 `enemy_big_ship.glb`；清理 `enemy_big_ship.tscn` 中 4 个梯子 `Marker3D`；
  2. **彻底取消梯子、改为全员跳跃上下大船**：移除玩家 1 按 `E` 爬梯与 HUD 梯子提示；在 `EnemyRaider` 中移除爬梯状态机，改为普通敌兵与精英敌兵在 A* 寻路跨越“大船 ↔ 相邻小船/岸台/石墩”时，直接触发抛物线位置插值位移（`_start_parabolic_jump_to`，弧高 `1.05 m`、耗时 `0.42 s`，不新增美术动画，落脚船被撤走仍正常落水）；
  3. **小船掌舵手固定船头小旗处 + 强化旗色区分操控权**：将普通小船 `get_helm_world_pos()`、`_crew_avatar_root`、己方驻守 `CrewUnit`、敌方 `BOATMAN` 及临时代驾武士统一固定到船头小旗杆处（局部 `Z = -1.35 m`，紧贴 `-1.72 m` 船头旗杆）；同时在 `BoatEntity._refresh_status_visuals()` 中为 5 态阵营小旗叠加高辨识度阵营色与柔和自发光（己方海青蓝 / 敌方猩红 / 中立素白 / 俘虏琥珀橙 / 汤和临时控船亮金黄）。
- **验证状态**：`Blender` 重导预览图目视验收通过 + `Godot 4.7.2 --headless --import` 零报错 + 专项 60Hz 测试 8/8 全绿（普通/精英敌兵抛物线跳上/跳下大船 + 船头小旗掌舵位）+ `--smoke-test-match` 8 大项全绿 `PASS`（`EXIT=0`，`errors: []`）。

### 2026-12-02 16:06 · 修复船壳边界热路径性能瓶颈（消除贴边异常卡顿）
- **改动文件**：`一舟两岸/新建游戏项目/scripts/gameplay/{boat_entity.gd,river_grid_manager.gd}`、`docs/09_Session_Worklog.md`。
- **根因与优化**：
  1. 原船壳边界判定在热路径中每帧对场上所有船只无差别执行完整 2D 凸多边形 `SDF`（含大量 `sqrt` 与 `Dictionary` 分配），叠加 8 向外探与 6 角度出口导流试探，导致单次贴边约束高达 `0.676 ms/次`（8 船 100 次调用耗时 `67.55 ms`）；
  2. 在 `BoatEntity` 预计算静态边法线缓存（`_small_hull_edges` / `_big_hull_edges`），新增零分配、无 `sqrt` 的 `fast_walkable_depth_world()`（包围半径 + 局部包络粗筛 + 半空间早退）与 `is_world_pos_deep_inside_hull()`；
  3. 在 `RiverGridManager` 中加入 `prefer_boat` 短路、凸多边形内缩充要条件早退（大船与孤立小船彻底跳过 8 向外探）、小步长（`<= 0.16 m`）去重采样，并将出口导流试探限定为仅在存在邻接桥接带的小船上执行（4 角度）。
- **验证状态**：同场景复测 100 次贴边约束耗时由 `67.55 ms` 降至 `10.27-13.64 ms`（且大船/孤立小船跳过 8 向外探提速超 40 倍），60Hz 专项物理测试 4/4 全绿 + `Godot 4.7.2 --smoke-test-match` 8 大项全绿 `PASS`（`EXIT=0`，`errors: []`）。

### 2026-12-02 15:56 · 船只边界重构为真实船壳凸多边形 + 沿船帮切向滑行导流 + 邻接动态桥接带
- **改动文件**：`一舟两岸/新建游戏项目/scenes/placeables/ferry/jiajing_ferry_astra.tscn`、`一舟两岸/新建游戏项目/scenes/placeables/battle_props/{enemy_raider_boat.tscn,enemy_big_ship.tscn}`、`一舟两岸/新建游戏项目/scripts/gameplay/{boat_entity.gd,river_grid_manager.gd}`、`docs/09_Session_Worklog.md`。
- **关键改动**：
  1. **物理碰撞体与视觉船壳 1:1 对齐**：实测大小船 `GLB` 甲板高度处真实截面，将三套船只场景的 `DeckWalkable` 由整格 `BoxShape3D` 替换为贴合船头收尖与船尾微收的 `ConvexPolygonShape3D`（小船 10 顶点、2×4 大船 12 顶点），根治玩家与敌人在大船/小船边缘“踩在空中”的问题；
  2. **船壳 `SDF` + 邻接边动态桥接带（`BoatEntity`）**：新增 `SMALL_BOAT_HULL_POLY` / `BIG_SHIP_HULL_POLY` 与精确 2D 凸多边形有向距离场（`signed_distance_to_walkable_local`）；小船仅在紧邻其他静止非沉没小船、岸台或江心石墩的对接边动态启停物理与逻辑跨船桥接带（航行/旋转/沉没即时收回；大船保持纯船壳轮廓，不与小船建立平走桥接）；
  3. **沿船帮斜边切向滑行 + 出口导流防卡角（`RiverGridManager`）**：`constrain_grounded_horizontal_velocity()` 优先按真实船壳外法线投影切向滑行，辅以 `±22°/±42°/±62°` 出口导流偏转，人物触碰船头斜帮时自动顺滑导入邻船出口，跨船无阻且空水侧绝不悬空。
- **验证状态**：60Hz 专项物理测试 4/4 全绿（大船船头贴壳滑行 `max_sdf=-0.130`、孤立小船不踩空气 `max_sdf=-0.135`、并排小船跨船 `ever_air=false`、首尾小船偏心直走沿船头斜帮自动滑入出口 `ever_air=false`）+ `Godot 4.7.2 --smoke-test-match` 8 大项全绿 `PASS`（`EXIT=0`，`errors: []`）。

### 2026-12-02 15:42 · 玩家 1 飞踢取消时间窗（疾跑起跳全程完美飞踢）与受击彻底退出疾跑态
- **改动文件**：`一舟两岸/新建游戏项目/scripts/pixel_actor_8dir.gd`、`docs/09_Session_Worklog.md`。
- **关键改动**：
  1. 取消飞踢三段甜蜜点时间窗（移除 `kick_sweetspot_start_sec` / `kick_sweetspot_end_sec`），在 `_check_flying_kick_collision()` 中改为 `is_perfect = _kick_allow_perfect`——凡疾跑状态下起跳释放的凌空飞踢，整个飞踢动画期间命中均为当前完美飞踢效果（含伤害、击退、力传导刹停、黑白闪及斩杀冲击波），地面原地踢与非疾跑普通起跳踢仍保持普通踢击；同步更新 `B` 键调试判定圈全程亮金红；
  2. 在 `apply_enemy_damage()` 与 `trigger_hurt()` 中补齐 `_is_sprinting = false`，确保疾跑状态下受击彻底退出疾跑态并避免推离台缘时误继承疾跑滞空。
- **验证状态**：`Godot 4.7.2 --smoke-test-match` 8 大项全绿 `PASS`（`EXIT=0`，`errors: []`）；待玩家实机试玩复核手感。

### 2026-12-02 15:15 · 优化 P2 船只点击检测：3D 船体碰撞射线优先选中可控船只
- **改动文件**：`scripts/gameplay/p2_commander.gd`、`docs/09_Session_Worklog.md`。
- **关键改动**：新增 `_raycast_boat_hull()` 直接检测 Layer 2（`BoatDeck` 船体碰撞层），并将左键单击可控己方船体设为第一优先级，彻底解决甲板站满多名小人时难以选中小船的问题（选船上小人仍通过左键拖拽框选或选船后右键完成）。
- **验证状态**：`Godot 4.7.2 --smoke-test-match` 8 大项全绿 `PASS`（`EXIT=0`，`errors: []`）。

### 2026-12-02 15:10 · 彻底重构小人移动与物理支撑管道（根治水面悬空/水流错开/出港堆叠）+ 暂停页窗口大小下拉框
- **改动文件**：`scripts/gameplay/{crew_unit.gd,river_grid_manager.gd,p2_commander.gd,battle_match_manager.gd,battle_hud.gd}`、`docs/09_Session_Worklog.md`。
- **关键修复**：
  1. **小人物理 100% 对齐玩家/敌人管道（`CrewUnit`）**：帧首优先执行 `_riding_boat` 精确 ΔT 随动（水流/移船期间移动零错开）；每帧水平速度强制经过 `constrain_grounded_horizontal_velocity`（`Ledge Guard` 防走下水）；每帧检测 `query_walkable_surface`，船沉没至不可站立或脚下撤船时真实重力下坠落水淹死（含水花与音效），彻底杜绝悬空在水面；
  2. **甲板内部自然散开站位与防重叠分离**：移除踩到船边 1 像素即急停的旧逻辑，小人完整走入甲板安全内缘并通过 `_pick_natural_deck_spot()` 选择最空旷点，辅以受 `Ledge Guard` 约束的 `_apply_idle_separation()`，彻底解决出港堆在船最左边重合问题；
  3. **移除「! 断路等待」头顶标识，改为自动走到最远可达点**：`RiverGridManager.find_best_reachable_crew_path()` 通过 BFS 规划到达最接近目标的可达格，小人走至最远点自然散开停下，`P2Commander` 轨迹预览同步分段显示；
  4. **小船沉没防重复生成船手**：`BattleMatchManager._on_boat_sinking_started()` 改为直接指挥小船甲板上的真实 `CrewUnit` 撤离至紧邻非敌船，不再额外生成重复副本；
  5. **ESC 暂停页窗口大小改为 `OptionButton` 下拉框**（复用古风三态 9-patch 样式）。
- **验证状态**：专项 60Hz 物理测试 4/4 全绿（多小人出港散开 `min_sep=0.79 m`、水流中移动 `ever_floating=false`、孤立沉船真实落水淹死、断路走最远点无悬空且无 `BlockedBadge`）+ `--smoke-test-match` 8 大项全绿 `PASS`（`EXIT=0`，`errors: []`）。

### 2026-12-02 14:52 · P2 红警式框选与小人实体化、大船分槽位标注、精英跨缝 A* 与 ESC 古风暂停设置页实装
- **改动文件**：`scripts/gameplay/{crew_unit.gd,boat_entity.gd,p2_commander.gd,river_grid_manager.gd,enemy_raider.gd,battle_match_manager.gd,battle_hud.gd}`、`preview_shots/match_{01,02}_*.png`、`docs/09_Session_Worklog.md`。
- **关键机制**：
  - **小人统一实体化与防重复接管**：所有我方船手统一为真实 2 血 `CrewUnit` 实体（含血条、受击波及、随船 ΔT 随动），开局 4 艘港湾船直接生成真实驻守 `CrewUnit`；中立小船由 `BoatEntity.try_auto_takeover_by_deck_crew()` 统一仲裁随机选 1 名空闲小人接管（防多小人重复接管）；掌舵手被调走、阵亡或被俘时，甲板剩余空闲小人立即补位；
  - **红警式左键框选 + 实时 A* 轨迹预览 + 大船分槽位**：左键拖拽框选仅选中小人（含按实际 3D 位置投影分别框选大船 4 个桨位与 1 个掌舵位，每个完好桨位带 `●有人 / ○空位` 标注）；仅在左键确认移动时才脱离控船/桨位并按格中心寻路（多小人同格环形微偏移防重叠），悬停实时绘制 3D 路线折线与目标环，右键取消选中；
  - **敌人双优先级 AI 与精英跨缝 A***：普通/精英统一为「可抵达优先追击玩家 1（攻击顺带波及贴身小人）→ 否则在我方船上走向掌舵船手绑架（含 `1.2 s` 绑架间隔）」；`RiverGridManager.find_elite_path()` 将「跨 1 格空水（非大船）」作为 `cost=2.5` 连通边纳入精英 A*，走到跳跃点自动起跳；
  - **ESC 古风暂停设置页**：复用游戏深墨暗金 9-patch 与三态按钮样式，整合玩家 1 测试无敌开关（已从战斗主画面左上角移入）、Master 主音量滑块、窗口大小/全屏循环切换、继续游戏 / 重新开始 / 退出游戏。
- **验证状态**：`Godot 4.7.2 --smoke-test-match` **8 大项全绿 `PASS`**（含新增 `rts_crew_box_elite_and_pause` 专项用例，`EXIT=0`，`errors: []`）；`Forward+` 实机截屏 `match_01` / `match_02` 经 `read_file` 目视验收通过。

### 2026-12-02 14:15 · 为玩家 1（汤和）添加 HUD 测试无敌开关按钮
- **改动文件**：`scripts/gameplay/{battle_hud.gd,battle_match_manager.gd}`、`scripts/pixel_actor_8dir.gd`、`docs/09_Session_Worklog.md`。
- **关键机制**：在战斗 HUD 左上角血量面板下方新增「测试无敌：关 / 开」切换按钮（`FOCUS_NONE` 不抢占键盘焦点），联动 `pixel_actor_8dir.gd` 的 `debug_god_mode` 接入 `is_invincible()`，开启后免疫所有敌兵伤害与落水扣血（落水仍正常复位）。
- **验证状态**：`Godot 4.7.2 --smoke-test-match` 7 大项全绿 `PASS`（`EXIT=0`，`errors: []`）。

### 2026-12-01 17:40 · 修复小船被撞毁沉没时 Godot 4 已释放对象强转崩溃 Bug
- **改动文件**：`scripts/gameplay/{boat_entity.gd,enemy_raider.gd,p2_commander.gd}`、`docs/09_Session_Worklog.md`。
- **根因与修复**：
  1. `BoatEntity._trigger_ram_for_step_index()`、`BoatEntity._resolve_small_ram_impact()`、`P2Commander._refresh_boat_visuals()` 与 `EnemyRaider._try_drive_boat_toward_target()` 在对已沉没并 `queue_free()` 的船只执行 `as BoatEntity` 之前未先调用 `is_instance_valid()`，导致 Godot 4 触发 `Trying to cast a freed object` 报错崩溃；
  2. `BoatEntity.get_ladder_info()` / `try_acquire_ladder()` / `release_ladder()` 中 `_ladder_occupants` 在敌人落水释放后残留失效引用，直接 `as Node3D` 触发连环 `Invalid access to property 'bottom'` 崩溃；同步在 `EnemyRaider._finish_cleanup()` 中补全离树前释放梯子占用，并在 `BoatEntity.start_sinking()` 时触发 `grid_changed` 即时清理 P2 选中态。
- **验证状态**：通过 500 帧实机复现脚本（大船撞沉带汤和站立的小船 + P2 小船撞大船侧面沉没）零报错（`EXIT=0`）及 `--smoke-test-match` 7 大项全绿 `PASS`。

### 2026-12-01 17:35 · 敌方高级船只（`2×4` 楼船）全套 3D 资产与配套新机制全链路实装收官
- **改动文件**：
  - **新增 3D 资产（`hd2d-asset-pipeline` 轨道 B，0 积分）**：`一舟两岸/美术源文件/大船与折断小船/{build_enemy_big_ship.py,build_broken_ferry.py,*.blend,preview_*.png}`、`assets/models/battle_props/{enemy_big_ship.glb,big_ship_oar_intact.glb,big_ship_oar_broken.glb}`、`assets/models/ferry/{jiajing_ferry_broken_bow.glb,jiajing_ferry_broken_stern.glb}`、`scenes/placeables/battle_props/enemy_big_ship.tscn`、`scenes/placeables/ferry/jiajing_ferry_broken.tscn`；
  - **玩法与热文件改造**：`scripts/gameplay/{gameplay_balance.gd,watergate_controller.gd,river_grid_manager.gd,boat_entity.gd,enemy_raider.gd,crew_unit.gd,p2_commander.gd,battle_match_manager.gd,battle_hud.gd}`、`scripts/pixel_actor_8dir.gd`、`preview_shots/match_{01,02}_*.png`。
- **关键机制与防覆盖注意**：
  - **北水闸常开化**：取消 P2 控闸、夹伤与拆门，大船按三联拱中心线（`cols 5-6 / 7-8 / 9-10`）刷入，`enemy_big_ship.glb` 船宽 `3.832 m` 无穿模通过 `3.98 m` 净拱；
  - **宽船网格、有效桨撞击与沉没**：`BoatEntity`/`RiverGridManager` 泛化为 `W×L`（支持 `2×4` 半格整数中心原地旋转）；大船耐久 `6`、`4` 桨各 `3` 血、`有效桨 = min(完好桨数, 舱内划桨手数)`；有效桨 `≥2` 撞毁一切路径小船不停（紧靠小船仅挡旋转不挡起步），`=1` 撞第一艘即停，`=0` 无法移动；大船撞大船各扣 `2` 耐久并停下；港湾内小船免疫撞击；小船沉没 `3.0 s`（切换 `jiajing_ferry_broken.tscn` 锯齿折断旋转下沉 + 木屑水花），大船沉没 `5.0 s`，沉没开始触发己方船手向附近非敌船自动转移、沉没完成才释放网格锁；耐久 `≤0` 沉没优先于桨全毁转中立；
  - **梯子、入口与船手新规则**：左右梯子单人占用、`0.6 s` 攀爬全程无敌，玩家 `E` 键登船/跳下，敌人上下船必走梯子且下梯中途落脚点消失直接落水；大小船统一「无敌方武士且玩家 1 站上」触发船手（含大船舱内划桨手出舱）不可逆转 `1` 血弱武士，杀大船掌舵手由划桨手出舱步行补位；敌武士禁代驾大船；敌方夺回己方大船一次性全俘（解救任意 `1` 人复权）；玩家 1 普攻一次扣最近 `1` 桨 `1` 血（桨毁同时耐久 −1）；P2 选小船可点击路径红标大船主动冲撞（撞侧面扣 `1` 耐久 + 毁该侧最近 `1` 桨，可被新命令覆盖中断）；破防仅计武士（弱武士/普通 `1`、精英 `2`），未转换船手不计。
- **验证状态**：`Godot 4.7.2` 无头 `--import` 零报错、`--smoke-test-match` 7 大项（含新增 `big_ship_core_mechanics`）全绿 `PASS`（`EXIT=0`，`errors: []`）、`Forward+` 实机截屏 `match_01` / `match_02` 经 `read_file` 目视验收通过。

### 2026-12-01 17:05 · 隐藏船尾独立 3D 尾橹（`SternOar`），消除与 2D 像素船手摇橹的双桨冲突
- **改动文件**：`一舟两岸/新建游戏项目/scripts/gameplay/boat_entity.gd`、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - 在 `BoatEntity._build_ferry_visual()` 中隐藏独立 3D 尾橹 `SternOar`（保留原 `.glb` 资产不破坏），移除尾橹摆动代码；划船表现统一由 2D 像素船手摇橹动画 + 船尾白浪尾迹承担，同时消除首尾拼船时外伸尾橹穿模问题。
- **验证状态**：`Godot 4.7.2` 无头 `--smoke-test-match` 6 大项全绿 `PASS`（`EXIT=0`，`errors: []`）。

### 2026-12-01 17:00 · 大船新设计覆盖旧文档并登记新旧差异（仅文档）
- **改动文件**：`docs/12_Big_Ship_Design.md`（第十二节重写为文档差异、代码差异、速查表）、`docs/02_Core_Gameplay.md`（大船 `2×4`、闸门常开、港湾不停大船、状态机覆盖说明）、`docs/11_Full_Art_Asset_Inventory.md`（`SHP-06` 改为 `2×4` 楼船）、`docs/06_Open_Questions.md`（加指向）、`docs/09_Session_Worklog.md`（三处旧条目加警示注）。
- **关键点**：后续改代码前必须先读 `12_Big_Ship_Design.md` 第 12.2 节的代码差异表；旧条目的正文保留为历史，不要按旧条目的规则回退。
- **验证状态**：仅文档，未运行游戏；`02_Core_Gameplay.md` 的 §3.2 示意图和 §5 状态机图仍为旧图，已加文字覆盖说明，未重画。

### 2026-12-01 16:52 · 敌方大船（楼船）设计规则定稿并落档（仅文档，未改代码）
- **改动文件**：`docs/12_Big_Ship_Design.md`（新建）、`docs/00_Project_Overview.md`（索引加入口）、`docs/09_Session_Worklog.md`。
- **关键机制**：大船 `2×4` 格、耐久 `6`、`4` 个桨每个 `3` 血；有效桨 `≥2` 撞毁一切路径船只不停、`=1` 撞一艘即停、`=0` 不能移动；玩家 2 小船撞侧面毁 `1` 桨且耐久 −1；梯子（`E` 键，攀爬无敌，同时仅 `1` 人）与入口、船手转弱武士改为「无武士且玩家 1 站上」、杀掌舵手由划桨手补位、敌方夺回时一次性俘虏全部船手；水闸保留但删除开关控制。
- **防覆盖注意**：本条规则与 `02_Core_Gameplay.md` 的 `2×3` 大船、闸门开关、港湾停大船，以及本日志 11-29 17:35 / 17:46 的「杀船手即中立」「孤立船手转弱武士」冲突，冲突清单见 `12_Big_Ship_Design.md` 第十二节，实现时需同步修订原文；`--smoke-test-match` 相关断言需要同步更新。
- **验证状态**：仅文档，未运行游戏；新文档内链接路径已按现有文档命名核对。

### 2026-12-01 15:45 · 沉淀项目级 Skill：`hd2d-asset-pipeline`（全自动生图/Tripo/Blender/Godot 资产工作流）
- **改动文件**：`.agents/skills/hd2d-asset-pipeline/SKILL.md`（新建）、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - 按 Antigravity 工作区发现规范在项目根目录创建 `.agents/skills/hd2d-asset-pipeline/SKILL.md`，固化本机全部工具路径、三轨分流规则（2D 像素人物 / Blender 程序化建筑 / Tripo 有机 Props 分流上色）、生图防文生硬代红线、白模先行体检、Tripo 78 骨朝向避坑、64×64 无损渲染规范与 Godot 无头/Forward+ 终验命令，确保跨对话自动发现沿用。
- **验证状态**：路径规范与内容核验完成；未改动任何游戏代码或场景。

### 2026-12-01 15:35 · `CHR-05` 我方水军船手与 `CHR-06` 被捆俘虏全流程实装收官（全战场 100% 零胶囊体占位）
- **改动文件**：
  - **新增源资产与 8 向 `64×64 px` 无损精灵图集（一模双态共 8 套图集 + 2 份 manifest）**：`一舟两岸/美术源文件/角色_我方水军/{CHR05_我方水军_正面.jpg,CHR05_white.glb,CHR05_textured_unrigged.glb,CHR05_我方水军_rigged.glb,build_and_render_ally_crew.py}`、`assets/sprites/ally_crew/`（`idle/run/row/hurt/death` 5 套）、`assets/sprites/ally_captive/`（`bound/rescue/crouch` 3 套，浅金黄粗麻绳左右双瓣弹开动画）；
  - **Godot 源码接入**：`一舟两岸/新建游戏项目/scripts/gameplay/crew_unit.gd`、`一舟两岸/新建游戏项目/scripts/gameplay/boat_entity.gd`、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - 基于用户提供的 `CHR-05` 微 Q 版正面图完成 Tripo 四视图 → HD v3.1 白模体检 → 2K 去光照贴图 → 78 骨自动绑骨 → Blender 挂木桨与双瓣粗麻绳批量渲染与无损 `.import` 校验；
  - `crew_unit.gd` 与 `boat_entity.gd` 全面替换最后 4 处蓝色胶囊体为统一 `pixel_actor_hd2d.gdshader` 受光 `Sprite3D` + `ContactShadow` 柔影，完整联动 `ALLY` 静止/摇橹、`BOUND` 被捆挣扎、`rescue_bound_captive` 砍绳弹开、`RESCUED_WAITING_CLEAR` 半蹲戒备及寻路/断路/受击态。
- **验证状态**：`Godot 4.7.2` 无头 `--import` 零报错、`--smoke-test-match` 6 大项全绿 `PASS`（`EXIT=0`，`errors: []`）、`Forward+` 实机截屏 `match_01` / `match_02` 双重目视复核通过（场上所有角色、船只、建筑、Props、HUD 均已实现 100% 正式 HD-2D 资产实装）。

### 2026-11-29 19:31 · 全量 HD-2D 美术资产批量生产与全链路实装收官（城防民居 + Props + 敌船旗帜 + 敌方三角色 64×64 八向像素精灵 + 古风 HUD 与主菜单）
- **改动文件**：
  - **新增 3D 城防与水乡建筑（15 套 `.glb` + `.tscn`）**：`assets/models/battle_env/*`、`scenes/placeables/battle_env/*`（原生 `6` 格三联拱北水闸 `north_watergate_6cell`、`12.5 m` 厚城墙与敌台、闸顶石桥与「永昌堡」金字匾额、浙南 1/2 层马头墙民居 A/B、低矮防遮挡拐角屋、港湾亮灯正门 1/2 层兵站、南岸退台低宅、极低平板青石桥、南岸二层宗祠与红漆警戒浮标）；
  - **新增 3D 植被 Props、船件与敌船（18 套 `.glb` + `.tscn`）**：`assets/models/battle_props/*`、`scenes/placeables/battle_props/*`（大/中古榕树、灌木芦苇、木桶陶缸货箱米袋竹匾鱼篓、带暖光的古风灯笼柱/壁挂宫灯、拴船桩、铜火盆与明军旌旗、5 态船头旗杆、铜首饰件、黑漆竹盾倭寇敌船变体 `enemy_raider_boat`、青瓷红绳金疮药葫芦 `heal_potion_pickup`）；
  - **新增敌方三角色 8 向无损 `64×64 px` 像素精灵（19 套图集 + 3 份 manifest）**：`assets/sprites/{enemy_boatman,enemy_samurai,enemy_elite}/*`（敌船手/反抗水手 6 动作、普通倭寇武士 6 动作、精英武士 7 动作含跨缝跳跃，全部由微 Q 版参考图 → Tripo 四视图/HD v3.1 白模/去光照贴图/78 骨自动绑骨 → Blender 挂木桨/太刀/大太刀 + 摄影棚无损渲染）；
  - **新增 26 张 2D 古风 UI/HUD/棋盘/旗帜/标题 Logo 贴图**：`assets/ui/**`（5 态阵营旗、水墨暗金 P2 棋盘格、9-patch 古风木石暗金面板/卷轴/三态按钮、心/盾/水闸/水流/断路/俘虏图标、《一舟两岸》标题 Logo）；
  - **主战场与玩法/界面接入**：`tools/build_plan_a_battle_map.mjs`、`scenes/yongchang_battle_map.tscn`、`scripts/yongchang_battle_map.gd`（2 行灯笼节点名兼容）、`scripts/gameplay/{boat_entity.gd,p2_commander.gd,battle_match_manager.gd,battle_hud.gd,enemy_raider.gd,crew_unit.gd}`、`scenes/main_menu.tscn` & `scripts/main_menu.gd`（新建）、`project.godot`（`run/main_scene` 切至 `main_menu.tscn`）。
- **关键机制与红线说明**：
  - 彻底清除主战场所有纯色几何体灰盒占位与敌方 3D 胶囊体占位；`enemy_raider.gd` 接入 `pixel_actor_hd2d.gdshader` 统一受光、8 向帧驱动与贴地柔影；`boat_entity.gd` 接入敌船外观分化、5 态旗面、铜首、尾橹摆动与白浪尾迹、解救斩绳特效；`battle_match_manager.gd` 接入金疮药葫芦与水流前兆流向波带；
  - **待补项（严格遵循停机红线）**：`CHR-05`（我方水军船手，兼衍生 `CHR-06` 被捆俘虏）因内置生图配额触发 `HTTP 429` 且本地 ChatGPT 桌面端无 CLI，已按红线暂停生图（未用文生强代），目录 `一舟两岸/美术源文件/角色_我方水军/` 已就位，待补 1 张正面参考图即可一键跑完剩余 1 个角色并接入 `crew_unit.gd` / `boat_entity.gd`。
- **验证状态**：`Godot 4.7.2` 无头 `--import` 零报错、`--smoke-test-match` 6 大项全绿 `PASS`（`EXIT=0`，`errors: []`）、`main_menu.tscn` 无头加载零报错、`Forward+` 实机截屏 `match_01` / `match_02` 经主副代理双重目视验收通过。

### 2026-11-29 18:38 · 搭建 Tripo Studio MCP + Blender + Godot 全自动 3D 资产验收与入库工作流
- **改动文件**：`C:\Users\天天\.gemini\config\mcp_config.json`（追加 `tripo_studio`）、`C:\Users\天天\.gemini\config\tripo_mcp\{client_info.json,client_metadata.json}`（新建）、`一舟两岸/美术源文件/_自动资产管线/{01_inspect_white_mesh.py,02_finalize_asset.py,03_pack_godot_placeable.py,PIPELINE_SOP.md}`（新建）、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - **Tripo Studio 网页会员 OAuth MCP 接入**：实测确认 Tripo 授权端未开放动态注册，通过 `npx mcp-remote@0.17.2` + 预注册 PKCE 客户端（`client_id=studio-codex`）+ 本地回调 `127.0.0.1:18765/callback` 无损追加 `tripo_studio`（`https://msapi.tripo3d.ai/mcp`），直接复用 Tripo Studio 网页会员积分，零额外 API 费用；保留既有 5 个 MCP 配置完整无损，并明确 `Playwright MCP` 降级接管方案；
  - **Blender 无头白模体检 + 标准化分流 + Godot 自动打包管线**：在 `一舟两岸/美术源文件/_自动资产管线/` 落地 3 个一键脚本与 `PIPELINE_SOP.md`——支持白模 4 视图（含 `1.80 m` 人尺/基准渡船同框参照）与双坐标系 `AABB`/面数/流形 JSON 体检、双材质分流（`keep_matte` 保留贴图降采样哑光化 vs `shared_pixel` 零积分绑定 16 套共用微像素材质 + Smart UV）、`Apply Scale (1,1,1)` 原点归零减面导出，以及自动生成 `Layer 1 WorldTerrain` 碰撞 `.tscn` 并触发 `Godot 4.7.2 --headless --import` 零报错校验。
- **验证状态**：`tripo_studio` OAuth 端点实测 `302 -> auth.tripo3d.ai/oauth/consent` 正常（待用户在浏览器完成首次会员登录授权）；3 个本地管线脚本已以 `river_piling_cluster.glb` 在 `Blender 5.2.0`（`D:\Blender\blender.exe`）与 `Godot 4.7.2` 无头模式下全链路实跑通过（`EXIT=0`，`keep_matte` / `shared_pixel` / `cylinder` 碰撞打包与无头导入均零报错）。

### 2026-11-29 18:10 · 新一轮全量美术资产审计与总清单规范定稿（HD-2D 五大类 61 项资产 + 4 批次单人量产路线图）
- **改动文件**：`docs/11_Full_Art_Asset_Inventory.md`（新建）、`docs/00_Project_Overview.md`（补充文档索引）、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - 完成对现有 20 件 `GLB`、16 套微像素贴图/法线、8 个 `Shader`、主角汤和 8 动作精灵、主战场 `16×16` 无岛构建脚本（`build_plan_a_battle_map.mjs`）及全部 `scripts/gameplay/` 源码的只读深度审计，零改动现有工程代码、场景与模型；
  - 输出工业级全量美术资产总账 `docs/11_Full_Art_Asset_Inventory.md`，逐项列出 **2D 像素人物（`CHR-01` 至 `CHR-07`）**、**3D 船只载具（`SHP-01` 至 `SHP-08`）**、**3D 场景建筑结构（`ENV-01` 至 `ENV-18`）**、**3D 植被与生活烟火 Props（`PRP-01` 至 `PRP-14`）** 及 **拾取物/VFX/UI-HUD（`UIX-01` 至 `UIX-13`）** 的唯一编号、状态、双轨实现路线、精确尺寸/帧数规格、代码挂载点与 `P0/P1/P2` 优先级；
  - 明确点破并规范化主战场 `BANK_Y = +1.45 m` 与早期 `+1.15 m` 驳岸标高差异、北水闸 `sx=3.0` 横向拉伸待升级为原生 6 格宽版等技术美术红线，并制定 `Batch 1-4` 分批生产排期与一模多态/模块化复用降本策略。
- **验证状态**：文档落盘与相对路径链接核验通过；未改动任何游戏代码、场景或 `HD-2D学习项目/` 只读目录。

> ⚠ **2026-12-01 注**：本条中「所有武士阵亡后船手立刻转 `1/1` 弱武士并弃舵」已改为「船上无武士且玩家 1 站上」，见 [大船设计规则表](12_Big_Ship_Design.md) 第四节。

### 2026-11-29 17:46 · 核心玩法第 6 类与手感打磨收官：真实划船三段物理加减速、船手禁攻与孤立转 1 血弱武士弃舵、低频慢速水流回归
- **改动文件**：`一舟两岸/新建游戏项目/scripts/gameplay/boat_entity.gd`、`一舟两岸/新建游戏项目/scripts/gameplay/enemy_raider.gd`、`一舟两岸/新建游戏项目/scripts/gameplay/gameplay_balance.gd`、`一舟两岸/新建游戏项目/scripts/gameplay/battle_match_manager.gd`、`一舟两岸/新建游戏项目/preview_shots/match_01_对局开局全景与HUD.png`、`一舟两岸/新建游戏项目/preview_shots/match_02_控船高亮与敌船入闸.png`、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - **真实划船三段物理运动学与慢速厚重转向（`BoatEntity` + `GameplayBalance`）**：取消急冲式插值，改用物理速度积分（`boat_move_speed_cells=1.25`、`boat_accel_cells=1.65`、`boat_decel_cells=1.30`），实现「起步柔和加速 → 稳速持续巡航 → 收尾水阻滑停」（4 格约 `3.90s`，峰值 `3.13 m/s`）；双枢轴旋转升级为五次 S 缓动曲线（`0.58s`）；缩短敌船手划船间歇至 `0.75s` 且单次规划最多 `6` 格，呈现连贯划船感；
  - **敌方船手禁攻与孤立转 1 血普通人弱武士（`EnemyRaider`）**：船上有存活武士时船手禁止发起任何攻击，专注掌舵；当同船所有武士阵亡仅剩船手时，立刻调用 `_release_driving_boat()` 取消控船权（敌船转 `NEUTRAL`），船手转化为 **`1` 滴血普通人战力弱武士**（`反抗水手 1/1`，移速 `0.78×`、攻速较慢，且不再重新接管划船）；
  - **第 6 类低频水流正式回归与远距漂流闭环**：启用 `enable_river_current = true`（`16.0s` 周期、`2.5s` 预警、单次顺流下推柔和耗时 `1.35s`），并校准 `enemy_engage_max_distance = 24.0 m`——靠近玩家 1 时主动划船拼路交战，距离过远时停止行动随低频水流慢漂至底线破防。
- **验证状态**：`Godot 4.7.2` 零报错全绿通过——第 6 类 4 大场景自动化验收通过（4 格速度包络 `0.41 -> 3.13 -> 0.65 m/s` / `3.90s`、有武士时船手 `0` 攻击、孤立船手立刻弃舵转 `1/1` 弱武士且不复夺船、超距停步 + 低频水流下推且港湾船免疫）；同步全量回归第 2 类（`0.00002m` 平移误差 / `0.00000m` 旋转误差 / `0` 帧跨船悬空）与 `--smoke-test-match` 6 大项全绿 `PASS`（`EXIT=0`）+ `Forward+` 实机截屏复验通过。

> ⚠ **2026-12-01 注**：本条中「杀死船手即转 `NEUTRAL`」「孤立船手转弱武士」「无路时武士临时接管中立船」的规则已被 [大船设计规则表](12_Big_Ship_Design.md) 覆盖，改动前先看其第十二节差异表。

### 2026-11-29 17:35 · 核心玩法第 4 & 第 5 类落地：敌船手+武士编制重构、临时接管与还原、捆绑俘虏普攻解救/额外武士处决与落水最近己船复活
- **改动文件**：`一舟两岸/新建游戏项目/scripts/gameplay/enemy_raider.gd`（重写）、`一舟两岸/新建游戏项目/scripts/gameplay/boat_entity.gd`、`一舟两岸/新建游戏项目/scripts/gameplay/river_grid_manager.gd`、`一舟两岸/新建游戏项目/scripts/gameplay/battle_match_manager.gd`、`一舟两岸/新建游戏项目/scripts/gameplay/gameplay_balance.gd`、`一舟两岸/新建游戏项目/scripts/pixel_actor_8dir.gd`、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - **敌船固定编制与唯一驾驶员制**：每艘敌船固定生成 `1` 名专职敌方船手（`BOATMAN`，靛紫水手服+船桨，2 血）+ `1-2` 名武士（`SAMURAI` / `ELITE_SAMURAI`）；`BoatEntity` 新增唯一驾驶员引用 `enemy_driver`——杀死船手后敌船当场立刻转为 `NEUTRAL`（敌方丢失控制权）；
  - **与 P2 一致的敌方划船/双枢轴转向 AI & 武士完整状态机**：船手及临时代驾武士复用 `get_axis_reachable_bows()` 与 `can_rotate_boat_pose()` 主动轴向滑行 + 绕船头/船尾 90° 转向靠近玩家 1；武士通过 `find_walkable_path_between_world()` 动态判定连通性——有路直接跨船 `A*` 追击玩家 1，无路在敌船待命等船手划船，无路在中立船由**唯一 1 名**武士临时接管划船（通路瞬间立刻脱离水手身份变回纯武士并还原中立船 `NEUTRAL`），无路在我方船俘虏我方水手并由至多 1 名武士接管；距玩家 1 超过 `enemy_engage_max_distance` 则停止主动行动（预留后续水流漂流接口）；
  - **捆绑俘虏 + 普攻一次解救 + 额外武士处决**：`BoatEntity` 新增 `CaptiveState`（`NONE / BOUND / RESCUED_WAITING_CLEAR`）及清晰 3D 文字状态提示；`pixel_actor_8dir.gd` 挥剑命中被捆俘虏 1 次即砍断绳索解救（解救并清敌后我方水手立即复权 `ALLY`）；仅当船上除敌方驾驶员外至少还有 1 名额外武士时才推进处决倒计时并执行处决；
  - **玩家 1 落水复活升级 & 2 处隐性警告清零**：落水后优先在最近己方船只（`ALLY`）甲板刷新（无己方船兜底最近小本营）；顺手修复 `find_crew_path` 同格数组严格类型推断与 `_on_potion_requested` 节点入树顺序。
- **验证状态**：`Godot 4.7.2` 零报错、零警告全量通过——第 4/5 类 7 大场景自动化验证全绿（杀船手即转中立、落水最近己船 `0.000m`、中立船 2 武士仅 1 人代驾+通路即脱驾还原中立、船手自动滑行+90°转向靠近、双武士俘虏处决 vs 单武士不处决、清敌未砍绳仍被捆+汤和普攻一击解救复权）、第 3 类 6 大场景全绿、第 2 类随动与跨船全绿、`--smoke-test-match` 6 大项全绿 `PASS`（`EXIT=0`）+ `Forward+` 实机截屏 `match_02` 目视验收通过。

### 2026-11-29 17:25 · 核心玩法第 3 类落地：地面边缘防掉落（`Ledge Guard`）、空中解放边界与普攻锁边/踢击落水分化
- **改动文件**：`一舟两岸/新建游戏项目/scripts/gameplay/river_grid_manager.gd`、`一舟两岸/新建游戏项目/scripts/pixel_actor_8dir.gd`、`一舟两岸/新建游戏项目/scripts/gameplay/enemy_raider.gd`、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - **统一联合安全区与贴边切向滑动算法（`RiverGridManager`）**：新增 `is_point_safe_walkable()`（四向局部外探 `edge_inset=0.26 m`：孤立船空水侧精准锁在视觉木船舷内沿 `~0.99 m`，相邻两船/岸台接缝处外探点落入邻船甲板 100% 放行）与 `constrain_grounded_horizontal_velocity()`（按脚下船局部正交轴分解截断越界法向、保留沿边切向滑动，含高速位移防单帧穿边细分，且脚下被拆桥撤船时不干预以便自然落水）；
  - **汤和地面防掉落 & 空中解放边界（`pixel_actor_8dir.gd`）**：接地行走、疾跑、地面闪避与受击硬直接入 `_apply_ground_ledge_guard()`，彻底杜绝“持续移动自己走进水里”；一旦进入空中态（跳跃、空中闪避、凌空飞踢）完全解放边界，允许跨水跳跃与真实落水；
  - **敌兵普攻锁边 vs 踢击出界分化（`enemy_raider.gd`）**：新增 `_knockback_allow_fall_off = is_kick or from_shockwave`——普通挥剑攻击击退贴地后滑并在空水边缘稳稳被挡住（不落水），仅踢击（普通踢/飞踢/斩杀飞踢）与斩杀冲击波解放边界可将敌人踢出船外落水地形杀；敌兵常规寻路同步接入 `Ledge Guard`，不会自己走下水且可沿相连船只直接平走追击。
- **验证状态**：`Godot 4.7.2` 60Hz 物理自动化测试 6 大场景全绿通过（疾跑冲边锁在 `local.x=0.99m`、斜向贴边顺滑滑动 `1.52m`、地面闪避不掉水、起跳空中解放边界真实落水、普攻猛推船边敌兵锁在 `0.91m` 不落水、踢击立刻踢落水淹死）；同步回归第 2 类（并排/首尾跨船均 `0` 帧悬空）与 `--smoke-test-match` 6 大项全绿 `PASS`（`EXIT=0`）。

### 2026-11-29 17:19 · 核心玩法第 2 类落地 + `AnimatableBody3D` 船体撕裂根治：显式平台参考系 0 误差随动与相邻船无缝平走跨船
- **改动文件**：`一舟两岸/新建游戏项目/scenes/placeables/ferry/jiajing_ferry_astra.tscn`、`一舟两岸/新建游戏项目/scripts/gameplay/boat_entity.gd`、`一舟两岸/新建游戏项目/scripts/gameplay/river_grid_manager.gd`、`一舟两岸/新建游戏项目/scripts/pixel_actor_8dir.gd`、`一舟两岸/新建游戏项目/scripts/gameplay/enemy_raider.gd`、`一舟两岸/新建游戏项目/scripts/gameplay/crew_unit.gd`、`一舟两岸/新建游戏项目/scripts/gameplay/battle_match_manager.gd`、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - **根治动态敌船模型撕裂至战场中央 Bug**：查明 Godot 4 中 `AnimatableBody3D` 作为 `Node3D` 子节点在 `sync_to_physics = true` 时的物理回写偏移缺陷；将 `jiajing_ferry_astra.tscn` 与 `BoatEntity` 改为先定位根节点并 `reset_physics_interpolation()` 再挂载模型，显式关闭 `sync_to_physics = false` 并锁死局部 `X/Z/rot = 0`，冒烟测试补齐模型同步断言；
  - **显式平台参考系随动管道（彻底解耦船体运动与角色输入）**：`BoatEntity` 设置 `process_physics_priority = -20` 先于所有角色（`priority = 0`）更新平移/绕枢轴圆弧旋转；`pixel_actor_8dir.gd` 与 `enemy_raider.gd` 关闭 `Jolt` 对 Layer 2（`BoatDeck`）的自动平台速度注入（`platform_floor_layers = ~2`, `PLATFORM_ON_LEAVE_DO_NOTHING`）；三大单位（汤和、敌兵、船手）统一采用 `_riding_boat + _riding_local_pos` 帧首映射与帧尾重绑机制（汤和临时控船态亦同步消费随动，起跳/落水/受击飞离立刻解绑）；
  - **无缝平走跨船与统一支撑服务**：移除 `jiajing_ferry_astra.tscn` 挡脚的 `BowRim` / `SternRim` 碰撞体，将 `DeckWalkable` 扩展对齐 `2.50 m × 5.00 m` 网格尺寸实现相邻船零缝隙平顶拼接；`RiverGridManager` 新增 `find_boat_supporting_world_pos()`、`query_walkable_surface()` 与 `get_nearest_ally_boat_respawn_world()` 统一接口，为第 3 类边缘防掉落铺路。
- **验证状态**：`Godot 4.7.2` 真实 60Hz 物理帧自动化验证全绿通过（平移 4 格相对误差 `0.00000 m`、绕船头旋转 90° 船尾最大半径处汤和/敌兵误差均 `0.00000 m`、并排与首尾跨船均 `0` 帧悬空且自动切换绑定新船、边旋转边自由走动正常、旋转瞬间起跳水平甩飞 `0.0000 m/s`）+ `--smoke-test-match` 6 大项全绿 `PASS`（`EXIT=0`）。

> ⚠ **2026-12-01 注**：本条中的水闸夹伤与 `pending_gate_entry` 入闸队列将随闸门常开而简化，见 [大船设计规则表](12_Big_Ship_Design.md) 第九节与第十二节。

### 2026-11-29 16:58 · 核心玩法第 1 类重构：1×3 港湾半露停船、网格路径锁防穿模、敌船入闸防丢失、双枢轴可逆滚轮虚影旋转与无水流开关
- **改动文件**：`一舟两岸/新建游戏项目/scripts/gameplay/boat_entity.gd`（重写）、`一舟两岸/新建游戏项目/scripts/gameplay/p2_commander.gd`（重写）、`一舟两岸/新建游戏项目/scripts/gameplay/river_grid_manager.gd`、`一舟两岸/新建游戏项目/scripts/gameplay/battle_match_manager.gd`、`一舟两岸/新建游戏项目/scripts/gameplay/enemy_raider.gd`、`一舟两岸/新建游戏项目/scripts/gameplay/gameplay_balance.gd`、`一舟两岸/新建游戏项目/scripts/gameplay/battle_hud.gd`、`一舟两岸/新建游戏项目/scripts/yongchang_battle_map.gd`、`一舟两岸/新建游戏项目/scenes/yongchang_battle_map.tscn`、`一舟两岸/新建游戏项目/tools/build_plan_a_battle_map.py`、`一舟两岸/新建游戏项目/tools/build_plan_a_battle_map.mjs`、`docs/09_Session_Worklog.md`。
- **关键变更**：
  - **1×3 缩窄港湾与半露停泊**：4 处内凹港湾横向缩窄 1 格（西 `col -1` / 东 `col 16`），初始 `1×2` 横向己方船停泊为船尾入港、船头露出主河道 1 格（仍享受 `is_boat_in_safe_harbor` 安全保护），玩家 1 汤和默认出生在左下角西南港湾初始船上；
  - **彻底根治船只穿模与敌船丢失**：`BoatEntity` 重构为 `(bow_cell, facing, boat_length)` 无歧义姿态源（天然支持未来 1×3 等奇数长度船绕中心格旋转）并暴露精确局部 OBB 甲板判定与每帧刚体 `last_frame_delta_transform`；`RiverGridManager` 引入原子扫掠路径校验与运动锁格 `_boat_locked_cells`（写前严格互斥绝不覆写他船，航行中逐步释放身后脱离格即时更新阻断路线）；敌船刷新后自动驶入主河道 `row 0..1` 并支持闸外待命队列 `pending_gate_entry`（防止卡死在厚城墙外或被误清）；
  - **双枢轴可逆滚轮虚影旋转 + 左键统一确认**：选中己方船立即高亮可到达绿格（阻断处截断，阻断船离开即时刷新）；偶数船前滚绕船头逆时针 90°、后滚绕船尾顺时针 90°（奇数船自动绕中心格），偏离后反向滚轮沿原枢轴逐步退回原态，归零后再继续反向滚才切换另一枢轴；虚影偏离原船时下一次左键统一确认旋转，归零则取消旋转恢复左键移动；
  - **暂时关闭水流**：`GameplayBalance` 新增 `enable_river_current = false`（默认关闭，周期预调至 `18.0s` 留待后置验证），HUD 明确显示无水流验证状态。
- **验证状态**：`Godot 4.7.2` 无头 `--smoke-test-match` 6 大项全绿通过（`EXIT=0`，覆盖半露停船、双枢轴可逆虚影+奇数船中心旋转、防穿模与阻断即时刷新、船手 A*、无水流敌船入闸零丢失+水闸夹伤、受击与胜负结算）+ `Forward+` 实机截屏 `match_01` / `match_02` 目视验收通过，零报错。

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
