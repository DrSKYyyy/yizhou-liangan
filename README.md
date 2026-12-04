<a href="https://2026gamejam.osgame.org/"><img src="https://atompie.osgame.org/api/v1/promotions/9/revisions/14/image?file_id=2963" alt="2026 开源游戏开发大赛" width="100%" /></a>

# 一舟两岸

![Dora SSR 1.10.2](https://img.shields.io/badge/Dora%20SSR-1.10.2-526D82?style=for-the-badge)
![Godot 4.7.2](https://img.shields.io/badge/Godot-4.7.2-478CBF?style=for-the-badge)
[![代码许可 AGPL-3.0-only](https://img.shields.io/badge/License-AGPL--3.0--only-527A35?style=for-the-badge)](LICENSE)
[![原创资产 CC BY 4.0](https://img.shields.io/badge/Assets-CC%20BY%204.0-647B36?style=for-the-badge)](LICENSES/CC-BY-4.0.txt)

## 游戏介绍

明嘉靖三十七年（1558），倭患逼近浙江温州龙湾，永昌堡正值抢建合拢的关键时刻。曾于明初在宁村筑城御倭的名将汤和跨越岁月现身驰援，与堡内水军后勤并肩死守内河水门，直至堡成退敌。赛题「守·望」落在两处：**「守」** 是当下死守水门防线，**「望」** 是胜利后从 1558 年的永昌堡望向四百余年后的今日龙湾。

**本地同屏、非对称双人合作**，两位玩家的操作方式和视野完全不同：

- **玩家 1（汤和 · 键盘）**：3D 微缩水乡中的 2D 像素立牌，在船只与青石长廊间走位、挥剑砍绳救俘、疾跑起跳凌空飞踢（自带黑白闪冲击帧与斩杀冲击波），可临时接管中立船只。
- **玩家 2（水军后勤 · 鼠标）**：上帝视角统筹整条 16×16 网格河道，派人登船、拖框批量调船、滚轮双枢轴旋船，用小船撞击敌方 2×4 楼船，也能撤走敌船脚下的船完成「拆桥落水」地形杀。

对局从「江南午后 → 暮色残阳 → 永昌寒夜」持续递进，防守倒计时 3 分钟；水流会随时间加速推进，北水闸与防线告警同步变化。

![一舟两岸实机画面](art/gameplay.png)

![永昌堡主战场全景](art/overview.png)

## 操作说明

1. **启动方式（Windows 10 / 11 x64）**　从 [v1.0.0 发行版](https://atomgit.com/gcw_vURKdbAY/yizhou-liangan/releases/tag/v1.0.0) 下载 `yizhouliangan_windows.zip`，完整解压后双击 `一舟两岸.exe`。
2. **Godot 编辑器运行**　用 Godot 4.7.2 打开 `GodotGame/project.godot`，按 F5 运行；命令行：`godot --path GodotGame`。
3. **Dora SSR 运行（兼容工程）**　在 Dora SSR Web IDE 中导入本仓库，选中仓库根目录点击「运行」即可——根目录 `init.lua` 通过 `Dora.GodotNode` 加载 `GodotGame`（Godot 4.7 GDScript 工程，1280×720）。
4. **退出方式**　按 `Esc` 打开暂停页后选择「退出游戏」，或直接关闭游戏窗口。
5. **其它平台**　KTR2 掌机版见发行版中的 `yizhouliangan_ktr2.apk`（触屏 + 手柄双模）；另有手机/平板横屏 H5 离线包，适用于百度专属赛道。

**玩家 1（汤和 · 键盘）**

| 动作 | 操作 |
| --- | --- |
| 移动 | `WASD` / 方向键 |
| 疾跑 | `Shift` |
| 挥剑（可砍绳救俘） | `J` |
| 踢击 / 疾跑起跳凌空飞踢 | `I` |
| 跳跃 | `K` |
| 瞬步闪避（无敌帧） | `L` |
| 临时控船（靠近中立船） | `E`，控船态下 `WASD` 划行、`Q` 旋转 90° |

**玩家 2（水军后勤 · 鼠标）**

| 动作 | 操作 |
| --- | --- |
| 选船 / 点绿格移船 / 点两岸营地派人 | 鼠标左键 |
| 拖拽框选船手 | 按住左键拖拽 |
| 双枢轴虚影旋船 | 鼠标滚轮，左键确认 |
| 取消选中 / 船上船手转移 | 鼠标右键 |
| 撞击敌方大船 | 选己方小船后左键点击红色大船 |

**KTR2 掌机（手柄 / 触屏）**：左摇杆或十字键移动（推满疾跑）、`X` 挥剑、`Y` 踢击、`A` 跳跃、`B` 闪避、`Select/L3` 切换控船、`Start` 暂停；P2 支持触屏点击拖拽、长按 0.42 秒替代右键，或用右摇杆光标配 `R1/R2/L1`。

## 开源协议

| 范围 | 适用许可 | 署名 |
| --- | --- | --- |
| 项目原创代码及工程文件（全部 `.gd` 脚本、`.gdshader` 着色器、`.tscn`/`.tres` 场景与资源配置、`project.godot`、`export_presets.cfg`） | [AGPL-3.0-only](LICENSE) | 《一舟两岸》开发团队 |
| 团队原创非代码资产（3D 模型、64×64 像素精灵图集、UI 图标与图鉴片段、原创程序化配乐《永昌守望·急阵》与情境音效、实机截图 `art/`） | [CC BY 4.0](LICENSES/CC-BY-4.0.txt) | 《一舟两岸》开发团队；再利用时请注明[项目来源](https://atomgit.com/gcw_vURKdbAY/yizhou-liangan)、许可及所作修改 |

## 第三方素材与组件

| 素材或组件 | 作者与来源 | 许可证或授权依据 | 使用位置及修改 |
| --- | --- | --- | --- |
| Godot 4.7.2 引擎运行时及依赖 | [Godot Engine 及其贡献者](https://godotengine.org/license/) | [MIT](LICENSES/Godot-MIT.txt) | 3D 场景渲染、物理、输入与多端导出 |
| 霞鹜文楷 Lite（`LXGWWenKaiLite-Subset.ttf`） | [LXGW 落霞孤鹜](https://github.com/lxgw/LxgwWenKai-Lite) | [SIL OFL 1.1](LICENSES/OFL-1.1-LXGWWenKai.txt) | 全局 UI、开场序幕、操作图鉴与胜利终幕文字；已裁剪为项目用字子集 |
| 战斗与情境实录音效（挥剑、斩击、爆炸、火箭等 8 组底层素材） | Joseph SARDIN (BigSoundBank)、Eponn、CogFireStudios、JustInvoke、ihitokage、Willlewis、Quaker540、FxKid2、j1987、Bryce835 (Freesound) | `CC0 1.0 Universal`（公有领域，逐项来源见 [docs/10_Audio_CC0_Credits.md](docs/10_Audio_CC0_Credits.md)） | 经脚本二次精剪、降噪与多层混音后用于战斗打击反馈 |
| Universal Animation Library（仅开发期参考） | Quaternius | `CC0 1.0 Universal` | 仅用于 Blender 动作重定向参考，渲染为原创像素图集，**未直接分发原文件** |

关于赛前已有内容：本项目的场景建模、像素管线脚本、玩法代码与文化资料整理均在 16 天赛期内完成；编辑器插件 `grid_level_builder` 为赛前已使用的开源工具（见工程 `addons/` 目录）。按游戏内单独引入的图像、音频与字体统计，**第三方素材占比约 5%**（主要为 CC0 打击音效），远低于 50%。

## AIGC 声明

| 工具或模型 | 生成或辅助的内容 | 人工修改与核对 |
| --- | --- | --- |
| 大语言模型编程助手（Antigravity / Codex / DeepSeek Harness） | 辅助编写 GDScript 玩法模块、Shader、Blender 建模与像素渲染脚本、自动化冒烟测试与本文档初稿 | 玩法设计、架构拆分、逐项实机试玩调参、缺陷排查与多端适配验收由作者主导；代码经实机运行验证 |
| AI 图像生成工具 | 生成前期风格概念参考图、角色四视图参考、部分 UI 卷轴与图标底图 | 经人工筛选、裁剪、尺寸对齐、去底与像素化修整后接入 HD-2D 管线，未直接使用原始生成图 |
| Tripo Studio（AI 3D 建模） | 辅助生成部分角色与道具白模网格 | 全部导入 Blender 进行人工拓扑整理、绑骨、动作重定向，再由自建 64×64 八向正交摄影棚逐帧渲染为像素图集 |

**说明**：三篇开发日志与演示视频的脚本初稿由 AI 辅助整理，实际玩法、素材与运行结果均以仓库工程和实机产物为准。
