extends Node
## 《一舟两岸》全局音频总控器 (Autoload: AudioManager)
## 核心职责：
## 1. 管理多变体物理拟音音效池（防连续重复 + 微随机音高/响度 + 同帧节流防叠加爆音）；
## 2. 管理江南河道无缝环境底噪（支持黑白闪顿帧期间瞬间自动压低 Ambience，形成电影级冲击留白）；
## 3. 预留 BGM 淡入淡出通道，后续放入古风 .ogg/.wav 配乐即可一行调用无缝接入；
## 4. 任何音效文件均可直接用同名 .wav / .ogg 覆盖 res://assets/audio/ 对应路径完成无痛升级。

const AUDIO_ROOT := "res://assets/audio/"
const SFX_POOL_SIZE: int = 20
const IMPACT_POOL_SIZE: int = 6

const SFX_PAN_BUS_SPECS := [
	{"name": "SFX_L2", "pan": -0.44},
	{"name": "SFX_L1", "pan": -0.22},
	{"name": "SFX_R1", "pan": 0.22},
	{"name": "SFX_R2", "pan": 0.44},
]

## 事件定义表：files(多变体路径), bus(总线), vol_db(基准响度), pitch_var(音高随机幅度), vol_var(响度随机幅度), cooldown(防连发最小间隔)
const EVENT_SPECS := {
	"footstep_stone": {
		"files": [
			"sfx/footsteps/footstep_stone_01.wav",
			"sfx/footsteps/footstep_stone_02.wav",
			"sfx/footsteps/footstep_stone_03.wav",
			"sfx/footsteps/footstep_stone_04.wav",
		],
		"bus": "SFX", "vol_db": -10.5, "pitch_var": 0.075, "vol_var": 1.6, "cooldown": 0.08,
	},
	"footstep_wood": {
		"files": [
			"sfx/footsteps/footstep_wood_01.wav",
			"sfx/footsteps/footstep_wood_02.wav",
			"sfx/footsteps/footstep_wood_03.wav",
			"sfx/footsteps/footstep_wood_04.wav",
		],
		"bus": "SFX", "vol_db": -9.5, "pitch_var": 0.065, "vol_var": 1.5, "cooldown": 0.08,
	},
	"jump_stone": {
		"files": ["sfx/footsteps/jump_stone_01.wav", "sfx/footsteps/jump_stone_02.wav"],
		"bus": "SFX", "vol_db": -6.5, "pitch_var": 0.05, "vol_var": 1.0, "cooldown": 0.08,
	},
	"jump_wood": {
		"files": ["sfx/footsteps/jump_wood_01.wav", "sfx/footsteps/jump_wood_02.wav"],
		"bus": "SFX", "vol_db": -6.0, "pitch_var": 0.05, "vol_var": 1.0, "cooldown": 0.08,
	},
	"land_stone": {
		"files": ["sfx/footsteps/land_stone_01.wav", "sfx/footsteps/land_stone_02.wav"],
		"bus": "SFX", "vol_db": -5.5, "pitch_var": 0.06, "vol_var": 1.2, "cooldown": 0.09,
	},
	"land_wood": {
		"files": ["sfx/footsteps/land_wood_01.wav", "sfx/footsteps/land_wood_02.wav"],
		"bus": "SFX", "vol_db": -5.0, "pitch_var": 0.06, "vol_var": 1.2, "cooldown": 0.09,
	},
	"sword_swing": {
		"files": [
			"sfx/combat/sword_swing_01.wav",
			"sfx/combat/sword_swing_02.wav",
			"sfx/combat/sword_swing_03.wav",
		],
		"bus": "SFX", "vol_db": -3.5, "pitch_var": 0.06, "vol_var": 1.0, "cooldown": 0.07,
	},
	"sword_hit": {
		"files": [
			"sfx/combat/sword_hit_01.wav",
			"sfx/combat/sword_hit_02.wav",
			"sfx/combat/sword_hit_03.wav",
		],
		"bus": "SFX", "vol_db": -2.0, "pitch_var": 0.065, "vol_var": 1.2, "cooldown": 0.045,
	},
	"kick_whoosh": {
		"files": ["sfx/combat/kick_whoosh_01.wav", "sfx/combat/kick_whoosh_02.wav"],
		"bus": "SFX", "vol_db": -4.5, "pitch_var": 0.055, "vol_var": 1.0, "cooldown": 0.07,
	},
	"flying_kick_launch": {
		"files": ["sfx/combat/flying_kick_launch_01.wav", "sfx/combat/flying_kick_launch_02.wav"],
		"bus": "SFX", "vol_db": -2.5, "pitch_var": 0.045, "vol_var": 0.9, "cooldown": 0.10,
	},
	"kick_hit_normal": {
		"files": ["sfx/combat/kick_hit_normal_01.wav", "sfx/combat/kick_hit_normal_02.wav"],
		"bus": "SFX", "vol_db": -2.0, "pitch_var": 0.055, "vol_var": 1.0, "cooldown": 0.05,
	},
	"kick_hit_armor": {
		"files": ["sfx/combat/kick_hit_armor_01.wav", "sfx/combat/kick_hit_armor_02.wav"],
		"bus": "SFX", "vol_db": -1.5, "pitch_var": 0.05, "vol_var": 1.0, "cooldown": 0.05,
	},
	"kick_hit_perfect": {
		"files": ["sfx/combat/kick_hit_perfect_01.wav", "sfx/combat/kick_hit_perfect_02.wav"],
		"bus": "Impact", "vol_db": -0.8, "pitch_var": 0.035, "vol_var": 0.6, "cooldown": 0.06,
	},
	"kick_hit_kill_impact": {
		"files": ["sfx/combat/kick_hit_kill_impact.wav"],
		"bus": "Impact", "vol_db": 0.8, "pitch_var": 0.02, "vol_var": 0.3, "cooldown": 0.10,
	},
	"kill_shockwave_boom": {
		"files": ["sfx/combat/kill_shockwave_boom.wav"],
		"bus": "Impact", "vol_db": -1.5, "pitch_var": 0.025, "vol_var": 0.4, "cooldown": 0.12,
	},
	"enemy_launch_rocket": {
		"files": ["sfx/combat/enemy_launch_rocket_01.wav", "sfx/combat/enemy_launch_rocket_02.wav"],
		"bus": "Impact", "vol_db": -1.0, "pitch_var": 0.045, "vol_var": 0.5, "cooldown": 0.10,
	},
	"dodge_dash": {
		"files": ["sfx/combat/dodge_dash_01.wav", "sfx/combat/dodge_dash_02.wav"],
		"bus": "SFX", "vol_db": -4.0, "pitch_var": 0.05, "vol_var": 0.9, "cooldown": 0.08,
	},
	"dodge_evade_chime": {
		"files": ["sfx/combat/dodge_evade_chime.wav"],
		"bus": "Impact", "vol_db": -2.0, "pitch_var": 0.025, "vol_var": 0.5, "cooldown": 0.10,
	},
	"wall_bounce": {
		"files": ["sfx/combat/wall_bounce_01.wav", "sfx/combat/wall_bounce_02.wav"],
		"bus": "SFX", "vol_db": -2.5, "pitch_var": 0.065, "vol_var": 1.2, "cooldown": 0.075,
	},
	"water_splash": {
		"files": ["sfx/env/water_splash_heavy_01.wav", "sfx/env/water_splash_heavy_02.wav"],
		"bus": "SFX", "vol_db": -2.5, "pitch_var": 0.07, "vol_var": 1.2, "cooldown": 0.09,
	},
	"player_hurt": {
		"files": ["sfx/combat/player_hurt_01.wav", "sfx/combat/player_hurt_02.wav"],
		"bus": "SFX", "vol_db": -2.5, "pitch_var": 0.05, "vol_var": 0.8, "cooldown": 0.10,
	},
	"player_death": {
		"files": ["sfx/combat/player_death.wav"],
		"bus": "Impact", "vol_db": -1.5, "pitch_var": 0.015, "vol_var": 0.4, "cooldown": 0.25,
	},
	"enemy_defeat": {
		"files": ["sfx/combat/enemy_defeat_01.wav", "sfx/combat/enemy_defeat_02.wav"],
		"bus": "SFX", "vol_db": -3.5, "pitch_var": 0.06, "vol_var": 1.0, "cooldown": 0.06,
	},
	"watergate_mech": {
		"files": ["sfx/env/watergate_mech.wav"],
		"bus": "SFX", "vol_db": -4.0, "pitch_var": 0.04, "vol_var": 0.6, "cooldown": 0.25,
	},
	"ui_click": {
		"files": ["sfx/ui/ui_click.wav"],
		"bus": "UI", "vol_db": -6.0, "pitch_var": 0.03, "vol_var": 0.5, "cooldown": 0.04,
	},
	# ── 新增沉浸感情境音效（18 组：水战船体 / P2 指挥官 UI / 战斗提示与回春） ──
	"boat_ram_crash": {
		"files": ["sfx/env/boat_ram_crash_01.wav", "sfx/env/boat_ram_crash_02.wav"],
		"bus": "Impact", "vol_db": -0.5, "pitch_var": 0.045, "vol_var": 0.6, "cooldown": 0.15,
	},
	"boat_sink_groan": {
		"files": ["sfx/env/boat_sink_groan_01.wav", "sfx/env/boat_sink_groan_02.wav"],
		"bus": "SFX", "vol_db": -2.0, "pitch_var": 0.05, "vol_var": 0.8, "cooldown": 0.35,
	},
	"oar_splash": {
		"files": [
			"sfx/env/oar_splash_01.wav",
			"sfx/env/oar_splash_02.wav",
			"sfx/env/oar_splash_03.wav",
		],
		"bus": "SFX", "vol_db": -8.5, "pitch_var": 0.08, "vol_var": 1.4, "cooldown": 0.22,
	},
	"river_current_surge": {
		"files": ["sfx/env/river_current_surge_01.wav", "sfx/env/river_current_surge_02.wav"],
		"bus": "SFX", "vol_db": -4.5, "pitch_var": 0.04, "vol_var": 0.7, "cooldown": 0.80,
	},
	"big_ship_horn": {
		"files": ["sfx/env/big_ship_horn.wav"],
		"bus": "Impact", "vol_db": -1.5, "pitch_var": 0.02, "vol_var": 0.4, "cooldown": 1.00,
	},
	"defense_breach_bell": {
		"files": ["sfx/env/defense_breach_bell.wav"],
		"bus": "Impact", "vol_db": -1.0, "pitch_var": 0.02, "vol_var": 0.4, "cooldown": 0.50,
	},
	"boat_capture": {
		"files": ["sfx/env/boat_capture_01.wav", "sfx/env/boat_capture_02.wav"],
		"bus": "SFX", "vol_db": -2.5, "pitch_var": 0.045, "vol_var": 0.7, "cooldown": 0.18,
	},
	"wood_creak_step": {
		"files": [
			"sfx/env/wood_creak_step_01.wav",
			"sfx/env/wood_creak_step_02.wav",
			"sfx/env/wood_creak_step_03.wav",
		],
		"bus": "SFX", "vol_db": -11.5, "pitch_var": 0.09, "vol_var": 1.6, "cooldown": 0.20,
	},
	"p2_select_boat": {
		"files": ["sfx/ui/p2_select_boat_01.wav", "sfx/ui/p2_select_boat_02.wav"],
		"bus": "UI", "vol_db": -4.5, "pitch_var": 0.04, "vol_var": 0.6, "cooldown": 0.06,
	},
	"p2_order_sail": {
		"files": ["sfx/ui/p2_order_sail_01.wav", "sfx/ui/p2_order_sail_02.wav"],
		"bus": "UI", "vol_db": -5.5, "pitch_var": 0.04, "vol_var": 0.6, "cooldown": 0.10,
	},
	"p2_rotate_click": {
		"files": ["sfx/ui/p2_rotate_click_01.wav", "sfx/ui/p2_rotate_click_02.wav"],
		"bus": "UI", "vol_db": -4.2, "pitch_var": 0.05, "vol_var": 0.7, "cooldown": 0.05,
	},
	"p2_order_crew": {
		"files": ["sfx/ui/p2_order_crew_01.wav", "sfx/ui/p2_order_crew_02.wav"],
		"bus": "UI", "vol_db": -4.0, "pitch_var": 0.05, "vol_var": 0.7, "cooldown": 0.10,
	},
	"p2_order_ram": {
		"files": ["sfx/ui/p2_order_ram_01.wav", "sfx/ui/p2_order_ram_02.wav"],
		"bus": "UI", "vol_db": -2.5, "pitch_var": 0.035, "vol_var": 0.5, "cooldown": 0.14,
	},
	"p2_invalid": {
		"files": ["sfx/ui/p2_invalid.wav"],
		"bus": "UI", "vol_db": -4.5, "pitch_var": 0.03, "vol_var": 0.5, "cooldown": 0.10,
	},
	"countdown_drum": {
		"files": ["sfx/ui/countdown_drum.wav"],
		"bus": "UI", "vol_db": -3.0, "pitch_var": 0.02, "vol_var": 0.4, "cooldown": 0.25,
	},
	"enemy_telegraph": {
		"files": ["sfx/combat/enemy_telegraph_01.wav", "sfx/combat/enemy_telegraph_02.wav"],
		"bus": "SFX", "vol_db": -6.5, "pitch_var": 0.055, "vol_var": 0.9, "cooldown": 0.14,
	},
	"captive_rescue": {
		"files": ["sfx/combat/captive_rescue_01.wav", "sfx/combat/captive_rescue_02.wav"],
		"bus": "SFX", "vol_db": -2.0, "pitch_var": 0.03, "vol_var": 0.5, "cooldown": 0.15,
	},
	"heal_pickup": {
		"files": ["sfx/combat/heal_pickup_01.wav", "sfx/combat/heal_pickup_02.wav"],
		"bus": "SFX", "vol_db": -2.5, "pitch_var": 0.03, "vol_var": 0.5, "cooldown": 0.15,
	},
}

const AMBIENCE_RIVER_PATH := "res://assets/audio/ambience/yongchang_river_loop.wav"
const BGM_WATCH_PATH := "res://assets/audio/bgm/yongchang_watch_loop.wav"

var _banks: Dictionary = {}              # event_id -> Array[AudioStream]
var _last_variant: Dictionary = {}       # event_id -> int
var _last_play_usec: Dictionary = {}     # event_id -> int
var _sfx_pool: Array[AudioStreamPlayer] = []
var _sfx_cursor: int = 0
var _impact_pool: Array[AudioStreamPlayer] = []
var _impact_cursor: int = 0
var _ambience_player: AudioStreamPlayer = null
var _ambience_base_db: float = -3.0
var _ambience_tween: Tween = null
var _bgm_player: AudioStreamPlayer = null

var _rng := RandomNumberGenerator.new()
var _muted: bool = false
var _bgm_muted: bool = false
var _capture_silent: bool = false

# 顿帧「近距巨响听力暂阻 → 渐进恢复」聚焦控制器（实时时钟驱动，不受 Engine.time_scale 冻结影响）
# WorldMix 承载 SFX/Ambience/BGM/UI，Impact(爆炸声) 独立直连 Master 完全不受压低！
var _duck_active: bool = false
var _duck_start_usec: int = 0
var _duck_hold_sec: float = 0.22
var _duck_release_sec: float = 1.05
var _duck_target_db: float = -18.5
var _duck_lowpass_hz: float = 520.0
var _world_mix_base_db: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()

	var args := OS.get_cmdline_user_args()
	_capture_silent = ("--capture-battle-map" in args) or ("--capture-pixel-verify" in args) or ("--capture-vfx-verify" in args)

	_init_pools()
	_preload_banks()

	var wm_idx := AudioServer.get_bus_index("WorldMix")
	if wm_idx >= 0:
		_world_mix_base_db = AudioServer.get_bus_volume_db(wm_idx)


func _init_pools() -> void:
	var is_web := OS.has_feature("web")
	if is_web:
		# 网页单线程 Web Audio 极简总线：关闭全部实时 DSP 滤波器并跳过 4 条额外声像总线，极大减轻 AudioWorklet 主线程桥接负担
		for b_idx in range(AudioServer.bus_count):
			for e_idx in range(AudioServer.get_bus_effect_count(b_idx)):
				AudioServer.set_bus_effect_enabled(b_idx, e_idx, false)
	else:
		_ensure_sfx_pan_buses()

	var sfx_cnt := 6 if is_web else SFX_POOL_SIZE
	var imp_cnt := 3 if is_web else IMPACT_POOL_SIZE

	for i in range(sfx_cnt):
		var p := AudioStreamPlayer.new()
		p.name = "SFX_%02d" % i
		p.bus = &"Master" if is_web else _safe_bus("SFX")
		add_child(p)
		_sfx_pool.append(p)

	for i in range(imp_cnt):
		var p := AudioStreamPlayer.new()
		p.name = "Impact_%02d" % i
		p.bus = &"Master" if is_web else _safe_bus("Impact")
		add_child(p)
		_impact_pool.append(p)

	_ambience_player = AudioStreamPlayer.new()
	_ambience_player.name = "AmbienceRiver"
	_ambience_player.bus = &"Master" if is_web else _safe_bus("Ambience")
	add_child(_ambience_player)

	_bgm_player = AudioStreamPlayer.new()
	_bgm_player.name = "BGMPlayer"
	_bgm_player.bus = &"Master" if is_web else _safe_bus("BGM")
	add_child(_bgm_player)


func _ensure_sfx_pan_buses() -> void:
	## 动态创建 4 条轻量左右声像子总线（全部路由至 SFX，自动继承 WorldMix 压低与 Master 限幅）
	var sfx_send := _safe_bus("SFX")
	for item in SFX_PAN_BUS_SPECS:
		var bname: String = str(item["name"])
		if AudioServer.get_bus_index(bname) >= 0:
			continue
		AudioServer.add_bus(-1)
		var idx := AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, bname)
		AudioServer.set_bus_send(idx, sfx_send)
		var panner := AudioEffectPanner.new()
		panner.pan = float(item["pan"])
		AudioServer.add_bus_effect(idx, panner)


func _safe_bus(bus_name: String) -> StringName:
	if AudioServer.get_bus_index(bus_name) >= 0:
		return StringName(bus_name)
	return &"Master"


func _preload_banks() -> void:
	_banks.clear()
	for event_id in EVENT_SPECS.keys():
		var spec: Dictionary = EVENT_SPECS[event_id]
		var files: Array = spec.get("files", [])
		var streams: Array[AudioStream] = []
		for rel in files:
			var full := AUDIO_ROOT + str(rel)
			if ResourceLoader.exists(full):
				var res := load(full)
				if res is AudioStream:
					streams.append(res as AudioStream)
			elif full.ends_with(".wav") and FileAccess.file_exists(full):
				# 兼容尚未执行 Godot 编辑器导入的新增 WAV，零依赖即时发声
				var wav := AudioStreamWAV.load_from_file(full)
				if wav is AudioStream:
					streams.append(wav as AudioStream)
		_banks[event_id] = streams


func get_random_stream(event_id: String) -> AudioStream:
	## 供 AudioStreamPlayer3D（如窜天猴飞走敌人）复用全局多变体防连续重复音效库
	if not _banks.has(event_id):
		return null
	var streams: Array = _banks[event_id]
	if streams.is_empty():
		return null
	var count := streams.size()
	var idx := 0
	if count > 1:
		var prev_idx: int = int(_last_variant.get(event_id, -1))
		idx = _rng.randi_range(0, count - 1)
		if idx == prev_idx:
			idx = (idx + _rng.randi_range(1, count - 1)) % count
	_last_variant[event_id] = idx
	return streams[idx] as AudioStream


func is_audio_suppressed() -> bool:
	return _muted or _capture_silent or DisplayServer.get_name() == "headless"


func play_sfx(event_id: String, volume_offset_db: float = 0.0, pitch_scale_mul: float = 1.0) -> void:
	_play_sfx_internal(event_id, "", volume_offset_db, pitch_scale_mul)


func play_sfx_at(event_id: String, world_pos: Vector3, volume_offset_db: float = 0.0, pitch_scale_mul: float = 1.0) -> void:
	## 按世界 X 坐标映射至轻度左右声像子总线（仅对 SFX 总线生效；Web 端直走 Master 零额外混音开销）
	if not EVENT_SPECS.has(event_id):
		return
	if OS.has_feature("web"):
		_play_sfx_internal(event_id, "Master", volume_offset_db, pitch_scale_mul)
		return
	var spec: Dictionary = EVENT_SPECS[event_id]
	var base_bus: String = str(spec.get("bus", "SFX"))
	var target_bus := base_bus
	if base_bus == "SFX":
		var nx := clampf(world_pos.x / 20.0, -1.0, 1.0)
		var ax := absf(nx)
		if ax >= 0.18:
			if nx < 0.0:
				target_bus = "SFX_L2" if ax > 0.55 else "SFX_L1"
			else:
				target_bus = "SFX_R2" if ax > 0.55 else "SFX_R1"
	_play_sfx_internal(event_id, target_bus, volume_offset_db, pitch_scale_mul)


func _play_sfx_internal(event_id: String, bus_override: String, volume_offset_db: float, pitch_scale_mul: float) -> void:
	if _muted or _capture_silent or DisplayServer.get_name() == "headless":
		return
	if not EVENT_SPECS.has(event_id):
		return
	var streams: Array = _banks.get(event_id, [])
	if streams.is_empty():
		return

	var spec: Dictionary = EVENT_SPECS[event_id]
	var now_usec := Time.get_ticks_usec()
	var cd_sec: float = float(spec.get("cooldown", 0.05))
	var prev_usec: int = int(_last_play_usec.get(event_id, 0))
	if prev_usec > 0 and float(now_usec - prev_usec) / 1000000.0 < cd_sec:
		return
	_last_play_usec[event_id] = now_usec

	# 防连续重复随机抽样（多变体绝不连续播同一个！）
	var count := streams.size()
	var idx := 0
	if count > 1:
		var prev_idx: int = int(_last_variant.get(event_id, -1))
		idx = _rng.randi_range(0, count - 1)
		if idx == prev_idx:
			idx = (idx + _rng.randi_range(1, count - 1)) % count
	_last_variant[event_id] = idx

	var base_bus: String = str(spec.get("bus", "SFX"))
	var target_bus: String = bus_override if not bus_override.is_empty() else base_bus
	var player := _acquire_player(base_bus)
	if player == null:
		return

	var base_vol: float = float(spec.get("vol_db", -3.0))
	var vol_var: float = float(spec.get("vol_var", 0.8))
	var pitch_var: float = float(spec.get("pitch_var", 0.05))

	player.stream = streams[idx]
	player.bus = _safe_bus(target_bus)
	player.volume_db = base_vol + volume_offset_db + _rng.randf_range(-vol_var, vol_var)
	player.pitch_scale = clampf(pitch_scale_mul * (1.0 + _rng.randf_range(-pitch_var, pitch_var)), 0.55, 1.85)
	player.play()


func _acquire_player(bus_name: String) -> AudioStreamPlayer:
	var pool := _impact_pool if bus_name == "Impact" else _sfx_pool
	if pool.is_empty():
		return null
	# 优先找空闲通道
	for p in pool:
		if not p.playing:
			return p
	# 满载时轮转复用最老通道
	if bus_name == "Impact":
		var p := _impact_pool[_impact_cursor % _impact_pool.size()]
		_impact_cursor = (_impact_cursor + 1) % _impact_pool.size()
		return p
	var p := _sfx_pool[_sfx_cursor % _sfx_pool.size()]
	_sfx_cursor = (_sfx_cursor + 1) % _sfx_pool.size()
	return p


func start_river_ambience(volume_db: float = -3.0) -> void:
	if _capture_silent or DisplayServer.get_name() == "headless":
		return
	if not _ambience_player:
		return
	if _ambience_player.playing:
		return
	if not ResourceLoader.exists(AMBIENCE_RIVER_PATH):
		return
	var stream := load(AMBIENCE_RIVER_PATH)
	if stream is AudioStreamWAV:
		var wav := (stream as AudioStreamWAV).duplicate() as AudioStreamWAV
		if wav.loop_mode == AudioStreamWAV.LOOP_DISABLED:
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wav.loop_begin = 0
			wav.loop_end = int(round(wav.get_length() * float(wav.mix_rate)))
		_ambience_player.stream = wav
	elif stream is AudioStream:
		_ambience_player.stream = stream as AudioStream
	else:
		return

	_ambience_base_db = volume_db
	_ambience_player.volume_db = -30.0
	_ambience_player.play()
	if is_instance_valid(_ambience_tween):
		_ambience_tween.kill()
	_ambience_tween = create_tween()
	_ambience_tween.tween_property(_ambience_player, "volume_db", _ambience_base_db, 1.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func pulse_river_ambience(boost_db: float = 4.5, dur_sec: float = 2.6) -> void:
	## 水流推进时短暂抬升河水底噪再平滑回落；始终锚定 _ambience_base_db，连发绝不越推越高
	if _muted or _capture_silent or DisplayServer.get_name() == "headless":
		return
	if not _ambience_player or not _ambience_player.playing:
		return
	var clamped_boost := clampf(boost_db, 0.0, 9.0)
	var total_dur := maxf(dur_sec, 0.35)
	var peak_db := _ambience_base_db + clamped_boost
	if is_instance_valid(_ambience_tween):
		_ambience_tween.kill()
	_ambience_tween = create_tween()
	_ambience_tween.tween_property(_ambience_player, "volume_db", peak_db, total_dur * 0.28).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_ambience_tween.tween_interval(total_dur * 0.14)
	_ambience_tween.tween_property(_ambience_player, "volume_db", _ambience_base_db, total_dur * 0.58).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func stop_river_ambience() -> void:
	if is_instance_valid(_ambience_tween):
		_ambience_tween.kill()
		_ambience_tween = null
	if _ambience_player and _ambience_player.playing:
		_ambience_player.stop()


func start_battle_bgm(volume_db: float = -3.5, fade_sec: float = 1.8) -> void:
	play_bgm(BGM_WATCH_PATH, volume_db, fade_sec)


func play_bgm(res_path: String, volume_db: float = -3.5, fade_sec: float = 1.6) -> void:
	## 播放循环古风背景音乐（兼容 .wav 与 .ogg，自动确保无缝循环并平滑淡入）
	if _capture_silent or DisplayServer.get_name() == "headless":
		return
	if not _bgm_player or not ResourceLoader.exists(res_path):
		return
	if _bgm_player.playing and _bgm_player.stream and _bgm_player.stream.resource_path == res_path:
		return
	var s := load(res_path)
	if s is AudioStreamWAV:
		var wav := (s as AudioStreamWAV).duplicate() as AudioStreamWAV
		if wav.loop_mode == AudioStreamWAV.LOOP_DISABLED:
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wav.loop_begin = 0
			wav.loop_end = int(round(wav.get_length() * float(wav.mix_rate)))
		_bgm_player.stream = wav
	elif s is AudioStream:
		_bgm_player.stream = s as AudioStream
	else:
		return
	_bgm_player.volume_db = -32.0
	_bgm_player.play()
	var tw := create_tween()
	tw.tween_property(_bgm_player, "volume_db", volume_db, maxf(fade_sec, 0.1)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func toggle_bgm_mute() -> bool:
	_bgm_muted = not _bgm_muted
	var bgm_idx := AudioServer.get_bus_index("BGM")
	if bgm_idx >= 0:
		AudioServer.set_bus_mute(bgm_idx, _bgm_muted)
	return _bgm_muted


func is_bgm_muted() -> bool:
	return _bgm_muted


func trigger_impact_audio_focus(
	hold_sec: float = 0.22,
	duck_db: float = -18.5,
	release_sec: float = 1.05,
	lowpass_hz: float = 520.0
) -> void:
	## 斩杀/完美飞踢黑白闪瞬间：立刻压低并闷化 WorldMix（所有普通音效、窜天猴、河水、BGM），
	## 唯独 Impact 总线（爆炸声）保持 100% 原响度；冲击帧结束后再在 release_sec 内逐渐把音量与清晰度拉回，
	## 真实模拟近距离巨响后听力短暂受阻再缓慢恢复的震撼聚焦感！
	if _capture_silent or DisplayServer.get_name() == "headless":
		return
	_duck_active = true
	_duck_start_usec = Time.get_ticks_usec()
	_duck_hold_sec = maxf(hold_sec, 0.04)
	_duck_release_sec = maxf(release_sec, 0.18)
	_duck_target_db = duck_db
	_duck_lowpass_hz = clampf(lowpass_hz, 240.0, 18000.0)
	_apply_world_mix_stun(1.0)


func duck_ambience(hold_sec: float = 0.22, duck_db: float = -18.5, release_sec: float = 1.05) -> void:
	trigger_impact_audio_focus(hold_sec, duck_db, release_sec, 520.0)


func _apply_world_mix_stun(stun_amount: float) -> void:
	## stun_amount: 1.0 = 完全听力受阻（最闷最轻），0.0 = 完全恢复正常清晰
	var wm_idx := AudioServer.get_bus_index("WorldMix")
	if wm_idx < 0:
		return
	var s := clampf(stun_amount, 0.0, 1.0)
	AudioServer.set_bus_volume_db(wm_idx, _world_mix_base_db + _duck_target_db * s)
	if AudioServer.get_bus_effect_count(wm_idx) > 0:
		var fx := AudioServer.get_bus_effect(wm_idx, 0)
		if fx is AudioEffectLowPassFilter:
			if s <= 0.002:
				(fx as AudioEffectLowPassFilter).cutoff_hz = 20500.0
				AudioServer.set_bus_effect_enabled(wm_idx, 0, false)
			else:
				# 对数/指数频率展开（符合人耳音高听感：从 520Hz 平滑自然打开至 20500Hz）
				var open_t := 1.0 - s
				var hz := _duck_lowpass_hz * pow(20500.0 / maxf(_duck_lowpass_hz, 200.0), open_t)
				(fx as AudioEffectLowPassFilter).cutoff_hz = clampf(hz, 240.0, 20500.0)
				AudioServer.set_bus_effect_enabled(wm_idx, 0, true)


func toggle_mute() -> bool:
	_muted = not _muted
	var master_idx := AudioServer.get_bus_index("Master")
	if master_idx >= 0:
		AudioServer.set_bus_mute(master_idx, _muted)
	return _muted


func is_muted() -> bool:
	return _muted


func get_loaded_bank_summary() -> Dictionary:
	var total_streams := 0
	for k in _banks.keys():
		total_streams += (_banks[k] as Array).size()
	return {"events": _banks.size(), "streams": total_streams}


func _process(_delta: float) -> void:
	if not _duck_active:
		return
	var elapsed := float(Time.get_ticks_usec() - _duck_start_usec) / 1000000.0
	if elapsed < _duck_hold_sec:
		_apply_world_mix_stun(1.0)
	elif elapsed < _duck_hold_sec + _duck_release_sec:
		var t := (elapsed - _duck_hold_sec) / _duck_release_sec
		# 平滑恢复曲线：先稍慢留白，再自然渐快恢复清亮听觉
		var recover := smoothstep(0.0, 1.0, t)
		_apply_world_mix_stun(1.0 - recover)
	else:
		_apply_world_mix_stun(0.0)
		_duck_active = false
