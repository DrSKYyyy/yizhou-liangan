class_name GameplayBalance
extends Resource
## 《一舟两岸》完整对局集中式数值与平衡配置表
## 所有移动速度、水流周期、血量、防线耐久、波次节奏与掉落概率统一在此调节。

@export_group("船只与水流")
## 是否开启单向水流定时推格（第 6 类低频水流已正式开启）
@export var enable_river_current: bool = true
## 船只轴向平滑划行巡航速度（格/秒，缓慢真实划船手感）
@export_range(0.4, 8.0, 0.05) var boat_move_speed_cells: float = 1.25
## 船只起步划桨加速度（格/秒²）
@export_range(0.4, 10.0, 0.05) var boat_accel_cells: float = 1.65
## 船只收尾水阻减速度（格/秒²）
@export_range(0.4, 10.0, 0.05) var boat_decel_cells: float = 1.30
## 船只 90° 双枢轴旋转耗时（秒，柔和起转与收尾回正）
@export_range(0.15, 1.5, 0.02) var boat_rotate_duration: float = 0.58
## 单向水流定时下推周期（秒，低频舒缓节奏）
@export_range(4.0, 60.0, 0.5) var river_current_interval: float = 16.0
## 水流推格前的视觉预警时长（秒）
@export_range(0.5, 5.0, 0.1) var river_current_warning_lead: float = 2.5
## 水流单次推格的平滑耗时（秒，柔和顺流滑行）
@export_range(0.3, 3.0, 0.05) var river_current_push_duration: float = 1.35
## 汤和临时划行无主船的推格冷却（秒）
@export_range(0.2, 2.0, 0.05) var tanghe_temp_row_cooldown: float = 0.48

@export_group("敌方大船（2×4 楼船）与沉没")
## 大船默认总耐久（点）
@export_range(2, 20, 1) var big_ship_max_durability: int = 6
## 大船单只船桨血量（滴，仅普攻可扣）
@export_range(1, 10, 1) var big_ship_oar_hp: int = 3
## 大船船桨总数（左右舷各半）
@export_range(2, 6, 2) var big_ship_oar_count: int = 4
## 大船满有效桨巡航速度（格/秒，沉重缓慢）
@export_range(0.2, 3.0, 0.05) var big_ship_move_speed_cells: float = 0.72
## 大船 90° 中心旋转耗时（秒）
@export_range(0.4, 2.5, 0.05) var big_ship_rotate_duration: float = 1.05
## 大船甲板标高（米，比小船 +0.48 m 高 0.40 m）
@export_range(0.5, 1.5, 0.02) var big_ship_deck_y: float = 0.88
## 小船被撞毁折断沉没时长（秒）
@export_range(1.0, 8.0, 0.1) var small_boat_sink_duration: float = 3.0
## 大船耐久归零沉没时长（秒）
@export_range(2.0, 12.0, 0.1) var big_ship_sink_duration: float = 5.0
## 攀爬大船梯子固定耗时（秒，全程无敌不可取消）
@export_range(0.2, 1.5, 0.05) var ladder_climb_duration: float = 0.6
## 每局大船最大出场数量（且不同时出现）
@export_range(0, 4, 1) var big_ship_max_per_match: int = 2
## 首艘大船出场时间（秒）
@export_range(5.0, 150.0, 1.0) var big_ship_first_spawn_time: float = 35.0
## 第二艘大船出场时间（秒）
@export_range(20.0, 240.0, 1.0) var big_ship_second_spawn_time: float = 100.0

@export_group("玩家 1（汤和）")
## 汤和移动速度倍率（相对 pixel_actor_8dir 默认移速）
@export_range(0.5, 2.0, 0.05) var tanghe_speed_scale: float = 1.0
## 汤和总次数血量（滴）
@export_range(1, 12, 1) var tanghe_max_hp: int = 5
## 汤和受击后的短暂无敌保护（秒）
@export_range(0.2, 2.0, 0.05) var tanghe_hurt_invincible_sec: float = 0.85
## 汤和落水扣血点数
@export_range(0, 3, 1) var tanghe_water_fall_damage: int = 1

@export_group("玩家 2 船手与俘虏")
## 寻路船手移动速度（米/秒）
@export_range(1.5, 10.0, 0.1) var crew_move_speed: float = 4.2
## 寻路船手生命值（滴）
@export_range(1, 6, 1) var crew_max_hp: int = 2
## 己方船被敌占领后的俘虏处决倒计时（秒）
@export_range(3.0, 25.0, 0.5) var captive_execute_duration: float = 10.0
## 港湾内船只是否受安全保护（免水流、免敌方争夺）
@export var harbor_safe_protection: bool = true

@export_group("敌兵数值与 AI")
## 普通倭寇血量（滴）
@export_range(1, 10, 1) var normal_enemy_hp: int = 3
## 普通倭寇移动速度（米/秒）
@export_range(0.8, 6.0, 0.1) var normal_enemy_speed: float = 2.15
## 普通倭寇攻击间隔（秒）
@export_range(0.5, 4.0, 0.1) var normal_enemy_attack_interval: float = 1.35
## 普通倭寇单次攻击伤害（滴）
@export_range(1, 4, 1) var normal_enemy_damage: int = 1

## 精英倭寇血量（滴）
@export_range(2, 15, 1) var elite_enemy_hp: int = 5
## 精英倭寇移动速度（米/秒）
@export_range(0.8, 6.0, 0.1) var elite_enemy_speed: float = 2.45
## 精英倭寇攻击间隔（秒）
@export_range(0.5, 4.0, 0.1) var elite_enemy_attack_interval: float = 1.25
## 精英倭寇单次攻击伤害（滴）
@export_range(1, 5, 1) var elite_enemy_damage: int = 2
## 精英倭寇跳跃跨越 1 格冷却（秒）
@export_range(0.8, 6.0, 0.1) var elite_jump_cooldown: float = 2.2

## 敌兵近战攻击判定半径（米）
@export_range(0.6, 2.5, 0.05) var enemy_attack_range: float = 1.25
## 敌军越位冲线触发距离阈值（米）：敌人 Z > 汤和 Z 且与汤和距离超此值时放弃回头，全力冲向居民区
@export_range(2.0, 15.0, 0.25) var enemy_offside_rush_distance: float = 5.5
## 敌方船手/临时代驾划船间歇（秒，保持持续划船感而非长时间发呆）
@export_range(0.2, 6.0, 0.1) var enemy_boat_row_interval: float = 0.75
## 敌方船手血量（滴）
@export_range(1, 6, 1) var enemy_boatman_hp: int = 2
## 敌方主动追击/划船靠近玩家 1 的最大感知距离（米）；超出则停止主动行动，跟随低频水流下漂至底线
@export_range(8.0, 80.0, 1.0) var enemy_engage_max_distance: float = 24.0
## 敌船刚失去专职船手转中立后，船上武士反应并尝试临时接管的短暂间隔（秒），给玩家清晰夺船反馈
@export_range(0.3, 4.0, 0.1) var enemy_temp_takeover_delay: float = 1.4

@export_group("北水闸")
## 北水闸总血量耐久
@export_range(5, 60, 1) var watergate_max_hp: int = 24
## 关门瞬间对门洞内敌兵造成的夹伤（滴）
@export_range(1, 5, 1) var watergate_crush_damage: int = 2
## 强行夹中敌船时水闸自身承受的反伤
@export_range(0, 6, 1) var watergate_clamp_boat_self_damage: int = 2
## 敌兵/敌船拆门每次伤害
@export_range(1, 5, 1) var watergate_enemy_siege_damage: int = 1
## 水闸开关操作冷却（秒）
@export_range(0.2, 2.0, 0.05) var watergate_toggle_cooldown: float = 0.55

@export_group("防线、胜负与补给")
## 居民区防线总耐久
@export_range(1, 10, 1) var defense_line_max_hp: int = 3
## 普通敌兵越线扣除防线耐久
@export_range(1, 3, 1) var normal_breach_cost: int = 1
## 精英敌兵越线扣除防线耐久
@export_range(1, 4, 1) var elite_breach_cost: int = 2
## 坚守胜利目标时长（秒）
@export_range(30.0, 600.0, 5.0) var match_survive_duration: float = 180.0

## 普通敌兵死亡掉落回血药概率（0..1）
@export_range(0.0, 1.0, 0.05) var normal_potion_drop_chance: float = 0.18
## 精英敌兵死亡掉落回血药概率（0..1）
@export_range(0.0, 1.0, 0.05) var elite_potion_drop_chance: float = 0.65
## 回血药包回复滴数
@export_range(1, 4, 1) var potion_heal_amount: int = 1
## 回血药包存在时长（秒）
@export_range(6.0, 45.0, 1.0) var potion_lifetime: float = 22.0

@export_group("波次刷船曲线")
## 首波开局延迟（秒）
@export_range(1.0, 15.0, 0.5) var first_wave_delay: float = 4.0
## 初期波次刷船间隔（秒）
@export_range(4.0, 30.0, 0.5) var wave_interval_start: float = 13.5
## 后期波次刷船最小间隔（秒）
@export_range(3.0, 15.0, 0.5) var wave_interval_min: float = 6.5
## 精英敌兵开始出现的已进行时长阈值（秒）
@export_range(10.0, 120.0, 5.0) var elite_unlock_time: float = 40.0
## 同屏敌船最大并发数（防止极端卡死）
@export_range(2, 16, 1) var max_concurrent_enemy_boats: int = 8
## 同屏敌兵最大并发数
@export_range(4, 30, 1) var max_concurrent_enemies: int = 14


func get_wave_interval_at(elapsed_sec: float) -> float:
	var progress := clampf(elapsed_sec / maxf(match_survive_duration, 1.0), 0.0, 1.0)
	return lerpf(wave_interval_start, wave_interval_min, smoothstep(0.0, 1.0, progress))


func get_wave_boat_count_at(elapsed_sec: float) -> int:
	var progress := clampf(elapsed_sec / maxf(match_survive_duration, 1.0), 0.0, 1.0)
	if progress < 0.30:
		return 1
	if progress < 0.72:
		return 2 if randf() < 0.65 else 1
	return 2


func get_elite_chance_at(elapsed_sec: float) -> float:
	if elapsed_sec < elite_unlock_time:
		return 0.0
	var denom := maxf(match_survive_duration - elite_unlock_time, 1.0)
	var p := clampf((elapsed_sec - elite_unlock_time) / denom, 0.0, 1.0)
	return lerpf(0.22, 0.58, p)
