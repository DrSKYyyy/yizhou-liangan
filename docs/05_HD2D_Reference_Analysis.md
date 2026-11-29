# HD-2D 参考项目研究

核对日期为 2026 年 11 月 23 日。依据本地 `project.godot`、主场景、关键脚本、Shader、导入设置和已有截图。本文中的文件链接均指向只读参考副本。已查阅实际实现和现有截图，尚无本机窗口运行、Shader 实际编译和帧率测试证据。

## 版本与入口

| 参考项目及本地绝对路径 | 本地配置与启动入口 | README 与运行边界 |
| --- | --- | --- |
| **Meowa HD2D** · `F:/比赛/HD-2D学习项目/01-Meowa-HD2D完整游戏模板` | [project.godot](../HD-2D学习项目/01-Meowa-HD2D完整游戏模板/project.godot) 标记 `4.7`、Forward Plus，入口 [Title.tscn](../HD-2D学习项目/01-Meowa-HD2D完整游戏模板/scenes/Title.tscn)。 | README 仍写 Godot 4.6。优先用与本地配置同系列的 4.7 标准版核验，完整桌面效果需支持 Forward+ 的显卡和驱动。另有独立 Web 兼容预设。 |
| **Octopath Shader** · `F:/比赛/HD-2D学习项目/02-Octopath-HD2D-Shader演示` | [project.godot](../HD-2D学习项目/02-Octopath-HD2D-Shader演示/project.godot) 标记 `4.7`、Forward Plus，入口 [octopath_demo.tscn](../HD-2D学习项目/02-Octopath-HD2D-Shader演示/scenes/octopath_demo.tscn)。 | README 和项目描述注明原始制作版本为 Godot 4.3。本地文件宜先按 4.7 系列核验。完整视觉依赖 Forward+，其他渲染器的效果及深度计算需重新确认。 |
| **Lumen Hollow** · `F:/比赛/HD-2D学习项目/03-Lumen-Hollow-HD2D进阶项目` | [project.godot](../HD-2D学习项目/03-Lumen-Hollow-HD2D进阶项目/project.godot) 标记 `4.7`、Forward Plus，入口 [main.tscn](../HD-2D学习项目/03-Lumen-Hollow-HD2D进阶项目/scenes/main.tscn)。 | README 要求 Godot 4.7+ 标准版，无需 .NET。Forward+ 用于完整的景深、环境遮蔽及泛光组合。 |

`config/features` 给出打开该工作副本的版本系列，无法确定最初作者使用的补丁版本。三者均可通过标准 Godot 编辑器打开对应 `project.godot`，用主场景入口观察。编辑器会写入导入缓存，后续需要试跑时使用经授权的独立副本。

## Meowa HD2D · 完整流程与人物接地

| 位置 | 已看到的实现及本作借鉴 |
| --- | --- |
| [Title.gd](../HD-2D学习项目/01-Meowa-HD2D完整游戏模板/scripts/Title.gd)、[Field.tscn](../HD-2D学习项目/01-Meowa-HD2D完整游戏模板/scenes/Field.tscn)、[Battle.tscn](../HD-2D学习项目/01-Meowa-HD2D完整游戏模板/scenes/Battle.tscn)、[SceneManager.gd](../HD-2D学习项目/01-Meowa-HD2D完整游戏模板/scripts/SceneManager.gd) | 标题进入探索，遭遇切入战斗，结束返回。探索和战斗场景根挂脚本，运行时搭建场景。可借鉴清楚的入口、过渡与结束回路，本作规模只需救援关卡及必要状态。 |
| [Player.gd](../HD-2D学习项目/01-Meowa-HD2D完整游戏模板/scripts/Player.gd#L44)、[HD2D.gd](../HD-2D学习项目/01-Meowa-HD2D完整游戏模板/scripts/HD2D.gd#L13)、[AnimatedBillboard.gd](../HD-2D学习项目/01-Meowa-HD2D完整游戏模板/scripts/AnimatedBillboard.gd) | 人物为 `CharacterBody3D` 配胶囊和受光的 Y 轴广告牌 `Sprite3D`。最近邻、透明精灵的不透明预通道和脚下软影帮助接地。像素大小由目标世界高度除以帧高得到。主角对角移动复用侧向帧。角色脚本直接查询分层地形高度并写位置，移动甲板物理与登船需另做。 |
| [Field.gd](../HD-2D学习项目/01-Meowa-HD2D完整游戏模板/scripts/Field.gd#L303)、[HD2DStage.gd](../HD-2D学习项目/01-Meowa-HD2D完整游戏模板/scripts/HD2DStage.gd)、[HD2DEnvironment.gd](../HD-2D学习项目/01-Meowa-HD2D完整游戏模板/scripts/HD2DEnvironment.gd)、[DebugTuner.gd](../HD-2D学习项目/01-Meowa-HD2D完整游戏模板/scripts/DebugTuner.gd) | 斜俯相机跟随单玩家，探索和战斗分别调用共用配置来设置光线、环境和 `CameraAttributesPractical`。探索可按 F2 调参。适合借鉴统一的环境配置和单项调试。同屏镜头需要覆盖两名玩家。 |
| [英雄图集](../HD-2D学习项目/01-Meowa-HD2D完整游戏模板/assets/sprites/hero_walk)、[导入设置示例](../HD-2D学习项目/01-Meowa-HD2D完整游戏模板/assets/sprites/hero_walk/font.png.import)、[Web 预设](../HD-2D学习项目/01-Meowa-HD2D完整游戏模板/export_presets.cfg) | 正式精灵、贴图、UI、音频与生成中间资产分区。主角从 3×3 PNG 图集选帧，样例导入无损、无 mipmap，节点设最近邻。Web 预设排除生成中间资产和开发文件。这套参考没有给本作提供 Blender 或 GLB 生产标准。 |
| [TieredTerrain.gd](../HD-2D学习项目/01-Meowa-HD2D完整游戏模板/scripts/TieredTerrain.gd#L159)、[water.gdshader](../HD-2D学习项目/01-Meowa-HD2D完整游戏模板/shaders/water.gdshader)、[WebCompatibility.gd](../HD-2D学习项目/01-Meowa-HD2D完整游戏模板/scripts/WebCompatibility.gd) | 湖面用平面网格、顶点微波、固定半透明和闪点，未读屏幕深度。Web 分支主动取消景深，关闭部分环境表现，压低草、道具散布和粒子密度。可借鉴针对目标平台简化效果的思路。 |

已有 [探索截图](../HD-2D学习项目/01-Meowa-HD2D完整游戏模板/docs/superpowers/specs/field-cb-final-look.png) 展示像素角色、立式道具与分层地形同屏。浓密草地容易淹没脚部轮廓。本作当前不采用大范围程序地形、DualGrid 地表混合、密集 MultiMesh 草、天气昼夜和回合制遭遇系统。

## Octopath Shader · 对照渲染与后期

| 位置 | 已看到的实现及本作借鉴 |
| --- | --- |
| [octopath_demo.tscn](../HD-2D学习项目/02-Octopath-HD2D-Shader演示/scenes/octopath_demo.tscn#L25) | `WorldEnvironment` 设置 SSAO、辉光与体积雾，`Sun` 和局部 `OmniLight3D` 投影。灯笼强度由 [lantern_flicker.gd](../HD-2D学习项目/02-Octopath-HD2D-Shader演示/scripts/lantern_flicker.gd) 多个正弦叠加驱动，光束由 [god_rays.gdshader](../HD-2D学习项目/02-Octopath-HD2D-Shader演示/shaders/god_rays.gdshader) 以加法透明面片表现。可只采纳主光、少量局部光和分层雾的组合。 |
| [sprite_hd2d.gdshader](../HD-2D学习项目/02-Octopath-HD2D-Shader演示/shaders/sprite_hd2d.gdshader)、[foliage_hd2d.gdshader](../HD-2D学习项目/02-Octopath-HD2D-Shader演示/shaders/foliage_hd2d.gdshader)、[SVG 资源](../HD-2D学习项目/02-Octopath-HD2D-Shader演示/assets) | 人物是带 `QuadMesh` 的 `MeshInstance3D`。Shader 重建朝相机的 Y 轴矩阵，最近邻采样、透明裁切，场景可照亮角色并给轮廓加光。植被增加顶点摇摆。自定义 Shader 适用于研究特殊受光需求。常规人物先检验内建 `Sprite3D`。 |
| [octopath_post.gdshader](../HD-2D学习项目/02-Octopath-HD2D-Shader演示/shaders/octopath_post.gdshader)、[demo_controller.gd](../HD-2D学习项目/02-Octopath-HD2D-Shader演示/scripts/demo_controller.gd)、[hd2d_camera.gd](../HD-2D学习项目/02-Octopath-HD2D-Shader演示/scripts/hd2d_camera.gd) | `CanvasLayer` 上的全屏 `ColorRect` 读带 mipmap 的屏幕纹理，按屏幕纵向焦带模拟移轴模糊，与真实场景距离不同。脚本可分别开关移轴、暗角、调色、颗粒和色差。UI 在更高层。镜头可平移、旋转、缩放，用于审看布景。借鉴独立开关的对照方式，避免叠加屏幕焦带和原生景深。 |
| [water_hd2d.gdshader](../HD-2D学习项目/02-Octopath-HD2D-Shader演示/shaders/water_hd2d.gdshader#L37) | 细分平面通过噪声产生波动，反投影背景深度做深浅渐变和接触泡沫，加一层边缘泡沫与自发光闪点。此实现按 Forward+、Mobile 的 NDC 深度范围重建深度，切换 Compatibility 时需调整算法并验证透明交叠。 |

当前适合借鉴效果拆分和对照方法。体积雾加手作光束、大范围全屏色差与颗粒、复杂水面读深度都先列为选做，优先保留人物、河岸和甲板的像素可读性。

## Lumen Hollow · 场景结构、像素生成和水面

| 位置 | 已看到的实现及本作借鉴 |
| --- | --- |
| [main.gd](../HD-2D学习项目/03-Lumen-Hollow-HD2D进阶项目/scripts/game/flow/main.gd)、[field.gd](../HD-2D学习项目/03-Lumen-Hollow-HD2D进阶项目/scripts/game/field/field.gd)、[field_view.gd](../HD-2D学习项目/03-Lumen-Hollow-HD2D进阶项目/scripts/view/world/field_view.gd)、[map_data.gd](../HD-2D学习项目/03-Lumen-Hollow-HD2D进阶项目/scripts/data/map_data.gd)、[world_builder.gd](../HD-2D学习项目/03-Lumen-Hollow-HD2D进阶项目/scripts/view/world/world_builder.gd#L194) | 主入口管理流程，场地脚本驱动交互，场地视图建构画面。ASCII 区块数据由构建器生成地表、岩面、设施与水域，静态碰撞另建，植被可实例批量绘制。借鉴视觉和碰撞分开管理。单河段可在编辑器手工布置，无需地图编译器或多层状态机。 |
| [character_sprite.gd](../HD-2D学习项目/03-Lumen-Hollow-HD2D进阶项目/scripts/view/world/character_sprite.gd)、[pixel_canvas.gd](../HD-2D学习项目/03-Lumen-Hollow-HD2D进阶项目/scripts/view/gfx/pixel_canvas.gd)、[sprite_factory.gd](../HD-2D学习项目/03-Lumen-Hollow-HD2D进阶项目/scripts/view/gfx/sprite_factory.gd)、[texture_factory.gd](../HD-2D学习项目/03-Lumen-Hollow-HD2D进阶项目/scripts/view/gfx/texture_factory.gd) | `Image` 通过点、线、形状与描边生成像素贴图，角色图集和道具按类型缓存，地表用固定种子出纹理。人物是四向 `Sprite3D` 动画，Y 轴朝相机、最近邻、透明裁切并投影。可借鉴固定调色、像素密度和缓存小纹理。整个程序化绘制体系不会降低本作主要像素人物的制作成本。 |
| [visuals.gd](../HD-2D学习项目/03-Lumen-Hollow-HD2D进阶项目/scripts/view/gfx/visuals.gd)、[lamp_flicker.gd](../HD-2D学习项目/03-Lumen-Hollow-HD2D进阶项目/scripts/view/world/lamp_flicker.gd)、[follow_camera.gd](../HD-2D学习项目/03-Lumen-Hollow-HD2D进阶项目/scripts/view/world/follow_camera.gd) | 共用光照和色调配置，方向光投影、环境雾、SSAO、泛光叠出微缩层次。局部灯按不同相位改变亮度。窄视角俯视相机按边界夹取、平滑追踪单目标，按镜头距离设置近远景深范围。[村落截图](../HD-2D学习项目/03-Lumen-Hollow-HD2D进阶项目/docs/screenshots/village.png) 可看到清晰玩法中景、远景模糊、人物接地投影和局部灯光。可借鉴控制局部灯数量并保护玩法焦区。 |
| [world_builder.gd 的水面构建](../HD-2D学习项目/03-Lumen-Hollow-HD2D进阶项目/scripts/view/world/world_builder.gd#L367)、[water.gdshader](../HD-2D学习项目/03-Lumen-Hollow-HD2D进阶项目/shaders/water.gdshader) | 从地图水域建水面网格，用世界 XZ 坐标量化波带、细闪点和移动细纹，未读屏幕深度。文件开头提到岸边泡沫，当前片元实现可直接确认的是波带、闪点与细纹，未见基于岸线接触距离的泡沫。可借鉴这种轻量水面，再按需要独立处理船尾迹和岸边表现。 |

不采用 RPG 商店、随机战斗、首领流程、完整的程序化地图/资产工具或音频合成体系。它们属于参考项目自身的内容规模。

## 综合判断与授权

- **人物**先参考 Meowa 与 Lumen 的脚底、像素密度、透明裁切和接地。先把普通精灵放在岸、船和水门同屏验证。参考中的角色、参数及动画帧数不作为本作定值。
- **水和氛围**可用 Lumen 的世界坐标水纹或 Meowa 的少量波纹思路做基线，再比较 Octopath 的深度泡沫是否值得。环境与镜头优先用 Godot 原生能力，效果按开关对比。三者均未提供本作可直接采用的双人共享镜头、靠岸规则或移动平台方案。
- **渲染兼容性**以实际运行证据为准。按 Godot 4.7 文档，原生景深在 Forward+ 与 Mobile 可用，Compatibility 不支持。SSAO、体积雾和辉光表现也须查对应渲染器能力。屏幕深度采样可用性与深度反投影正确性是两件事。Octopath 的水面使用未经转换的深度做 NDC Z，直接切 Compatibility 会有坐标范围差异。Web 适配若纳入范围，单独验证浏览器与输入。[渲染器对照](https://docs.godotengine.org/en/4.7/tutorials/rendering/renderers.html) · [深度重建说明](https://docs.godotengine.org/en/4.7/tutorials/shaders/advanced_postprocessing.html)
- 三份参考副本中均未找到独立的项目许可证文件。Meowa README 的生成记录和 Lumen 的程序生成实现说明了产物来源。再分发与代码使用的许可仍待核实。Octopath 的原始仓库来源未核实。当前只借鉴技术方法，项目内直接引用代码、模型、Shader、素材或音频前，须逐项核对权利人、许可、来源及适用范围。[Meowa 上游仓库](https://github.com/Meowa-AI/HD2D-template-meowa) · [Lumen Hollow 上游仓库](https://github.com/katryo/claude-hd2d-godot)
