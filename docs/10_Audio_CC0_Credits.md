# 第三方音频素材与 `CC0 1.0` 来源登记表

本表依据 [比赛核验表](07_Competition_Checklist.md) 与 [技术与资产生产规范](04_Technical_and_Asset_Pipeline.md) 建立，逐项登记《一舟两岸》项目中引入的全部第三方开源实录音频素材、许可证与二次剪辑处理记录。原件留档于 `一舟两岸/美术源文件/音频工程/cc0_sources/`，二次剪辑与混音脚本留档于 [build_cc0_combat_sfx.py](../一舟两岸/美术源文件/音频工程/build_cc0_combat_sfx.py)。

## 1. 第三方实录音频明细（全部为 `CC0 1.0 Universal` 公有领域）

| 游戏内音效资产 | 原始素材名称 | 作者 / 来源平台 | 许可证 | 原始页面链接 | 本地人工剪辑与处理 |
| --- | --- | --- | --- | --- | --- |
| `sword_swing_01..03.wav` | *Sword Through the Air* (#0128)、*Sword That Cuts* (#0127) | Joseph SARDIN / BigSoundBank | `CC0 1.0` | https://bigsoundbank.com/sword-through-the-air-s0128.html <br> https://bigsoundbank.com/sword-that-cuts-s0127.html | 切除开头静音、高通去低频杂噪、微调速率变体与峰值归一化 |
| `sword_swing_03.wav`（叠加层） | *Sword stab 3* (#395372) | ihitokage / Freesound | `CC0 1.0` | https://freesound.org/people/ihitokage/sounds/395372 | 截取高频破空瞬态叠加至变体 3 |
| `sword_hit_01..03.wav` | *Hit Impact Sword* (#547035)、*Hit Impact Sword 2* (#547036)、*Hit Impact Sword 3* (#547042) | Eponn & CogFireStudios / Freesound | `CC0 1.0` | https://freesound.org/people/Eponn/sounds/547035 <br> https://freesound.org/people/Eponn/sounds/547036 <br> https://freesound.org/people/CogFireStudios/sounds/547042 | 精剪为 0.40s 紧凑街机斩击并与飙血层混音 |
| `sword_hit_01..03.wav`（飙血层） | *Bullet Blood 1 / 3 / 4* (#138478, #138480, #138481) | JustInvoke / Freesound | `CC0 1.0` | https://freesound.org/people/JustInvoke/sounds/138478 <br> https://freesound.org/people/JustInvoke/sounds/138480 <br> https://freesound.org/people/JustInvoke/sounds/138481 | 错开 8~30ms 叠入斩击瞬态，塑造经典街机格斗砍血肉质感 |
| `kick_hit_kill_impact.wav` | *Explosion #2* (#1808) | Joseph SARDIN / BigSoundBank | `CC0 1.0` | https://bigsoundbank.com/explosion-2-s1808.html | 作为 0ms 近距实录爆炸起爆瞬态层 |
| `kick_hit_kill_impact.wav` | *Musket Explosion* (#244345)、*Supernatural Explosion* (#256960) | Willlewis / Quaker540 / Freesound | `CC0 1.0` | https://freesound.org/people/Willlewis/sounds/244345 <br> https://freesound.org/people/Quaker540/sounds/256960 | 精剪混音构建斩杀飞踢情绪释放爆炸点 |
| `kill_shockwave_boom.wav` | *Explosion with Debris.wav* (#367622) | FxKid2 / Freesound | `CC0 1.0` | https://freesound.org/people/FxKid2/sounds/367622 | 截取 0.14s~1.25s 爆炸气浪与碎石层叠加低频冲击波 |
| `enemy_launch_rocket_01..02.wav` | *whistlingrocket_3.wav* (#140725)、*Bottle Rocket Launch #2.wav* (#695731) | j1987 / Bryce835 / Freesound | `CC0 1.0` | https://freesound.org/people/j1987/sounds/140725 <br> https://freesound.org/people/Bryce835/sounds/695731 | 精准截取 0.85~0.96s 窜天猴升空啸叫段并柔化首尾淡入淡出 |

## 2. 本项目 100% 本地原创程序化音频

其余脚步声（青石板/木甲板双材质）、起跳/落地、闪避瞬步、飞踢钝击、撞墙、落水溅水、北水门绞盘、河道环境底噪及《永昌守望》明代守城 `BGM` 均由项目自研物理建模脚本 [generate_game_sfx.py](../一舟两岸/美术源文件/音频工程/generate_game_sfx.py) 本地生成，属团队原创资产，无第三方版权限制。
