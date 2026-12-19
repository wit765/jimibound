extends Node
## 全局音频调度器（AutoLoad: AudioDirector）。
## 设计约束（见 docs/AUDIO_SYSTEM.md）：
##   1. BattleSim 永不持有音频引用，只发 cue_fired(cue, data) 字符串信号。
##   2. 本类在 headless 测试环境下自动禁用 —— 无头测试零副作用。
##   3. 一次操作最多 2 声；同 cue 60ms 冷却。这是「不花哨」的机械保障。
##
## 音色为程序化合成，无需素材即可听；真实录音到位后替换 _stream_for()。
## 四套可选音色（玩家在设置页「音乐 → 音效风格」自选，存 AppState.sfx_profile）：
##   ink     = 纸/木/石/竹，干燥克制的水墨基调（默认）
##   arcade  = 扫频/方波/软削波，明亮芯片感的电玩基调（原 esports，2026-11-25 更名）
##   crystal = 高频非谐波泛音簇 + 清脆瞬态，通透晶莹的水晶基调（2026-11-27 替换原 arena 电竞）
##   lol     = 整数谐波叠音 + 魔法扫频 + 和弦 stinger，魔幻史诗的竞技场基调（2026-11-30 新增）

const AppState := preload("res://scripts/AppState.gd")

## 音色方案表：设置页按钮文案由此生成，不要在各处硬编码。
const PROFILES: Array = [
	{"id": "ink", "label": "水墨 · 静"},
	{"id": "arcade", "label": "电玩 · 锐"},
	{"id": "crystal", "label": "水晶 · 透"},
	{"id": "lol", "label": "联盟 · 燃"},
]

const MAX_VOICES: int = 16
const SAME_CUE_COOLDOWN_MS: int = 60
const GLOBAL_GATE_MS: int = 24
const GLOBAL_GATE_MAX: int = 2

## kind: paper 纸牌 / wood 木击 / stone 石裂 / bamboo 竹梆 / click 界面
## var: 该 cue 需要的真实样本变体数（P1 用 pitch jitter 模拟）
## pri: 0=永不被抢占 / 1=玩家动作 / 2=战斗结果 / 3=次要
## dg: 仅做 cue 之间的相对微调（±5 dB 内）。分类电平由总线负责，
##     不可在此重复衰减，否则会与总线电平叠加成双重衰减。
const CUES: Dictionary = {
	"card_play":      {"kind": "paper",  "hz": 0.0,   "dur": 0.12, "var": 4, "pri": 1, "dg": -1.0},
	"card_draw":      {"kind": "paper",  "hz": 0.0,   "dur": 0.09, "var": 3, "pri": 1, "dg": -2.0},
	"card_discard":   {"kind": "paper",  "hz": 0.0,   "dur": 0.10, "var": 3, "pri": 3, "dg": -3.0},
	"card_banish":    {"kind": "paper",  "hz": 0.0,   "dur": 0.13, "var": 3, "pri": 2, "dg": -2.0},
	"damage_hit":     {"kind": "wood",   "hz": 168.0, "dur": 0.16, "var": 4, "pri": 2, "dg": 1.0},
	"unit_destroyed": {"kind": "stone",  "hz": 92.0,  "dur": 0.26, "var": 3, "pri": 2, "dg": 2.0},
	"score_up":       {"kind": "bamboo", "hz": 660.0, "dur": 0.20, "var": 2, "pri": 0, "dg": 0.0},
	"turn_start":     {"kind": "wood",   "hz": 232.0, "dur": 0.18, "var": 1, "pri": 1, "dg": -1.0},
	"turn_end":       {"kind": "wood",   "hz": 150.0, "dur": 0.20, "var": 1, "pri": 3, "dg": -3.0},
	"buff_apply":     {"kind": "bamboo", "hz": 470.0, "dur": 0.12, "var": 3, "pri": 3, "dg": -2.0},
	"chain_trigger":  {"kind": "bamboo", "hz": 780.0, "dur": 0.10, "var": 2, "pri": 2, "dg": 0.0},
	"legendary":      {"kind": "bamboo", "hz": 880.0, "dur": 0.34, "var": 1, "pri": 0, "dg": 1.0},
	"victory":        {"kind": "bamboo", "hz": 784.0, "dur": 0.55, "var": 1, "pri": 0, "dg": 3.0},
	"defeat":         {"kind": "stone",  "hz": 110.0, "dur": 0.55, "var": 1, "pri": 0, "dg": 0.0},
	"ui_click":       {"kind": "click",  "hz": 1150.0,"dur": 0.05, "var": 1, "pri": 0, "dg": -5.0},
}

var enabled: bool = true
## 切后台/来电/失焦时挂起：不再播放，并静音 SFX/UI 总线。
var _suspended: bool = false

var _streams: Dictionary = {}
var _pool: Array[AudioStreamPlayer] = []
var _last_cue_ms: Dictionary = {}
var _gate_start_ms: int = -99999
var _gate_count: int = 0


## 是否应禁用音频。抽成静态函数便于 headless 测试直接断言，
## 且顺带验证引擎是否真的加载了 SFX 总线。
static func should_disable() -> bool:
	if OS.has_feature("headless") or DisplayServer.get_name() == "headless":
		return true
	return AudioServer.get_bus_index("SFX") == -1


func _ready() -> void:
	# headless / 无音频驱动环境：不建池、不生成波形，播放请求全部空转。
	if should_disable():
		enabled = false
		if AudioServer.get_bus_index("SFX") == -1:
			push_warning("AudioDirector: 未找到 SFX 总线，音频已禁用（检查 default_bus_layout.tres）")
		return
	for i in MAX_VOICES:
		var p := AudioStreamPlayer.new()
		p.bus = &"SFX"
		add_child(p)
		_pool.append(p)


## 供 BattleScreen 在创建 BattleSim 后调用一次，完成信号接线。
## BattleSim 是 RefCounted（不继承 Node）：参数若标成 Node，类型检查会抛错并
## 打断调用方的 _ready，导致整套 UI 不构建。必须用 Variant。
func attach_sim(sim: Variant) -> void:
	if not enabled or sim == null:
		return
	if not sim.has_signal("cue_fired"):
		push_warning("AudioDirector: 目标没有 cue_fired 信号")
		return
	if not sim.is_connected("cue_fired", play):
		sim.connect("cue_fired", play)


## 信号回调 / 手动播放入口。
## 安卓生命周期：暂停/恢复音频与音频焦点。
func set_suspended(v: bool) -> void:
	if not enabled:
		return
	_suspended = v
	for bus_name in ["SFX", "UI", "Music", "Ambience"]:
		var idx := AudioServer.get_bus_index(bus_name)
		if idx >= 0:
			AudioServer.set_bus_mute(idx, v)


func play(cue: String, data: Dictionary = {}) -> void:
	if not enabled or _suspended:
		return
	var spec: Dictionary = CUES.get(cue, {})
	if spec.is_empty():
		push_warning("AudioDirector: 未知 cue '%s'" % cue)
		return

	var now: int = Time.get_ticks_msec()

	# 门控 1：同 cue 60ms 冷却 —— 防连锁/多段结算叠爆
	if now - int(_last_cue_ms.get(cue, -99999)) < SAME_CUE_COOLDOWN_MS:
		return

	# 门控 2：全局 24ms 窗口内最多 2 声 —— 一回合多次操作不糊成一片
	if now - _gate_start_ms >= GLOBAL_GATE_MS:
		_gate_start_ms = now
		_gate_count = 0
	if _gate_count >= GLOBAL_GATE_MAX:
		return

	var pri: int = int(spec.get("pri", 3))
	var player := _acquire(pri)
	if player == null:
		return

	_last_cue_ms[cue] = now
	_gate_count += 1

	player.set_meta("pri", pri)
	player.stream = _stream_for(cue, spec)
	player.bus = &"UI" if cue.begins_with("ui_") else &"SFX"
	player.volume_db = float(spec.get("dg", -6.0))
	player.pitch_scale = _pitch_for(cue, data)
	player.play()


## 取一个空闲播放器；池满时按优先级抢占。pri 0 永不抢占别人，也不被别人打断。
func _acquire(pri: int) -> AudioStreamPlayer:
	for p in _pool:
		if not p.playing:
			return p
	if pri == 0:
		return null
	var victim: AudioStreamPlayer = null
	var victim_pri: int = -1
	for p in _pool:
		var pp: int = int(p.get_meta("pri", 3))
		if pp == 0 or pp <= pri:
			continue
		if pp > victim_pri:
			victim_pri = pp
			victim = p
	return victim


## 当前音色方案。存档被改成非法值时回落 ink，不让游戏静音。
## id 用 lol 而非旧 arena：旧存档里的 arena（电竞·燃）已在 AppState 迁移到 crystal，
## 新联盟档用全新 id 与旧值彻底隔离，避免老存档静默换音色。
func _profile() -> String:
	var p := String(AppState.sfx_profile)
	return p if (p == "ink" or p == "arcade" or p == "crystal" or p == "lol") else "ink"


## 切换音色方案：只改运行时状态、清空波形缓存；持久化由设置页负责。
func set_profile(p: String) -> void:
	AppState.sfx_profile = p if (p == "ink" or p == "arcade" or p == "crystal" or p == "lol") else "ink"
	_streams.clear()


## 音高抖动：水墨 ±2%（>±3% 有卡通味）；电玩 ±4% 属能量感；
## 水晶 ±2.5%——轻微浮动模拟每次敲击的细微差异，又不过头破坏通透质感；
## 联盟 ±3%——技能/号角有自然的演奏浮动，但不像电玩那样电子化。
## 抽牌多张抬音高四方案共用。
func _pitch_for(cue: String, data: Dictionary) -> float:
	var prof := _profile()
	var jitter: float = 0.04
	if prof == "ink":
		jitter = 0.02
	elif prof == "crystal":
		jitter = 0.025
	elif prof == "lol":
		jitter = 0.03
	var ps: float = 1.0 + randf_range(-jitter, jitter)
	if cue == "card_draw" and data.has("count"):
		ps *= clampf(1.0 + (int(data["count"]) - 1) * 0.03, 1.0, 1.25)
	return ps


func _stream_for(cue: String, spec: Dictionary) -> AudioStream:
	# 缓存键带方案：切换后旧波形不会串味；直接改 AppState 也能自动同步。
	var profile := _profile()
	var key: String = cue + "|" + profile
	if not _streams.has(key):
		_streams[key] = synth(String(spec.get("kind", "click")),
			float(spec.get("hz", 440.0)), float(spec.get("dur", 0.1)), profile)
	return _streams[key]


## 合成入口：profile 缺省 ink，保持 export_audio_preview 等既有调用兼容。
func synth(kind: String, hz: float, dur: float, profile: String = "ink") -> AudioStreamWAV:
	match profile:
		"arcade":
			return _synth_arcade(kind, hz, dur)
		"crystal":
			return _synth_crystal(kind, hz, dur)
		"lol":
			return _synth_lol(kind, hz, dur)
		_:
			return _synth_ink(kind, hz, dur)


## 水墨音色：四种材质对应本作的听觉签名——纸、木、石、竹。
## 噪声经一阶低通/高通塑形 + 指数衰减包络，比纯正弦更接近真实击打质感。
func _synth_ink(kind: String, hz: float, dur: float) -> AudioStreamWAV:
	var rate: int = 44100
	var n: int = int(rate * dur)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(kind) + int(hz)
	var lp: float = 0.0
	var hp_prev: float = 0.0
	var atk: int = maxi(1, int(rate * 0.002))
	var buf := PackedFloat32Array()
	buf.resize(n)

	for i in n:
		var t: float = float(i) / float(rate)
		var white: float = rng.randf_range(-1.0, 1.0)
		var s: float = 0.0
		var env: float = 1.0
		match kind:
			"paper":
				# 纸牌：高通噪声（急促「沙」），衰减极快，几乎无音高
				hp_prev += 0.34 * (white - hp_prev)
				var hi: float = white - hp_prev
				env = exp(-t / 0.020)
				s = hi * env * 0.50
				# 牌落在桌面的一点点木质支撑感
				s += sin(TAU * 190.0 * t) * exp(-t / 0.012) * 0.12
			"wood":
				# 木击：低频正弦主体 + 低通噪声的木屑感
				lp += 0.24 * (white - lp)
				env = exp(-t / 0.032)
				s = (sin(TAU * hz * t) * 0.62 + lp * 0.55) * env * 0.58
				# 二次谐波让音头更「硬」
				s += sin(TAU * hz * 2.0 * t) * exp(-t / 0.010) * 0.16
			"stone":
				# 石裂：低通噪声碎裂 + 极低频闷响
				lp += 0.09 * (white - lp)
				env = exp(-t / 0.058)
				s = lp * env * 0.72
				s += sin(TAU * hz * t) * exp(-t / 0.045) * 0.30
				# 碎裂颗粒：高频短促抖动
				s += white * exp(-t / 0.006) * 0.20
			"bamboo":
				# 竹梆：干净的短促音高，带二次谐波，衰减快
				env = exp(-t / 0.026)
				s = (sin(TAU * hz * t) * 0.55 + sin(TAU * hz * 2.0 * t) * 0.18) * env * 0.46
			_:
				# click：极短界面音
				env = exp(-t / 0.008)
				s = sin(TAU * hz * t) * env * 0.38

		# 起音斜坡：消除 0 点突变造成的爆音
		if i < atk:
			s *= float(i) / float(atk)
		# 尾部斜坡：避免结尾截断产生咔哒
		var tail: int = n - i
		if tail < atk:
			s *= float(tail) / float(atk)

		buf[i] = s

	return _finish_wav(buf, n, rate)


## 电玩音色：锐利 · 电子 · 芯片感（街机/掌机的方波扫频语言）。
## 与水墨版共用 cue/hz/dur 接口，只换发声机理：
##   - 方波/锯齿代替纯正弦 → 谐波密度与科技感
##   - pitch envelope（扫频）代替恒定音高 → 运动感
##   - tanh 软削波代替干净叠加 → 冲击力
##   - attack 压到 0.5ms、衰减分层 → 干脆不拖泥带水
## 依旧干燥无长混响：回合制下 14 类 cue 高频触发，长尾会拖糊节奏。
func _synth_arcade(kind: String, hz: float, dur: float) -> AudioStreamWAV:
	var rate: int = 44100
	var n: int = int(rate * dur)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("arcade_" + kind) + int(hz)
	var lp: float = 0.0
	var hp_prev: float = 0.0
	var phase: float = 0.0
	var f: float = hz
	var sq: float = -1.0
	var atk: int = maxi(1, int(rate * 0.0005))
	var buf := PackedFloat32Array()
	buf.resize(n)

	for i in n:
		var t: float = float(i) / float(rate)
		var u: float = float(i) / float(maxi(n - 1, 1))
		var white: float = rng.randf_range(-1.0, 1.0)
		var env: float = 1.0
		var s: float = 0.0
		f = hz
		match kind:
			"paper":
				# Digital Swipe：锯齿 2600→700Hz 指数下滑 + 高通噪声，电子刷卡 whoosh
				f = 2600.0 * pow(0.27, u)
				phase = fmod(phase + f / float(rate), 1.0)
				var saw: float = 2.0 * phase - 1.0
				hp_prev += 0.28 * (white - hp_prev)
				var air: float = white - hp_prev
				env = exp(-t / maxf(dur * 0.42, 0.01))
				s = saw * env * 0.44 + air * exp(-t / maxf(dur * 0.22, 0.008)) * 0.26
			"wood":
				# Punch：经典 kick 的 pitch drop（2.35→0.75 倍频）+ 方波硬芯 + 软削波
				f = hz * (0.75 + 1.6 * exp(-t / 0.028))
				phase = fmod(phase + f / float(rate), 1.0)
				sq = 1.0 if phase < 0.5 else -1.0
				env = exp(-t / maxf(dur * 0.30, 0.012))
				var core: float = sin(TAU * f * t) * 0.68 + sq * 0.22
				s = tanh(core * 1.7) * env * 0.72
				# 高频瞬态：让音头「咬」一下
				s += white * exp(-t / 0.003) * 0.18
			"stone":
				# Impact Crash：sub drop + 失真宽带噪声爆裂，短促不轰鸣（<dur）
				f = hz * (0.55 + 1.4 * exp(-t / 0.040))
				env = exp(-t / maxf(dur * 0.32, 0.02))
				lp += 0.16 * (white - lp)
				var body: float = sin(TAU * f * t) * 0.62 + lp * 0.40
				s = tanh(body * 1.9) * env * 0.78
				# 碎裂颗粒：极短高频，不做长尾
				s += white * exp(-t / 0.008) * 0.30
			"bamboo":
				# Synth Chime：上扬 bend + 方波 + 五度叠音，MOBA 得分提示感
				f = hz * (1.18 - 0.32 * exp(-t / 0.018))
				phase = fmod(phase + f / float(rate), 1.0)
				sq = 1.0 if phase < 0.5 else -1.0
				env = exp(-t / maxf(dur * 0.26, 0.018))
				s = (sq * 0.42 + sin(TAU * f * 1.5 * t) * 0.30) * env * 0.66
				# 起音亮点
				s += sin(TAU * f * 2.0 * t) * exp(-t / 0.006) * 0.16
			_:
				# click：机械键程——方波瞬态 + 高频 tick，约 2ms 内结束
				phase = fmod(phase + hz / float(rate), 1.0)
				sq = 1.0 if phase < 0.5 else -1.0
				hp_prev += 0.40 * (white - hp_prev)
				env = exp(-t / 0.0022)
				s = (sq * 0.40 + (white - hp_prev) * 0.26) * env

		# 起音斜坡：电竞 attack 极短，仍保留以消除 0 点爆音
		if i < atk:
			s *= float(i) / float(atk)
		var tail: int = n - i
		if tail < atk:
			s *= float(tail) / float(atk)
		buf[i] = s

	return _finish_wav(buf, n, rate)


## 水晶音色：清脆 · 通透 · 晶莹（玻璃/水晶敲击的听感语言）。
## 与电竞档刻意反向：电竞重而暗（sub drop + 强饱和），水晶轻而亮（高频泛音 + 无饱和）。
## 四种机理：
##   - 非谐波泛音簇：玻璃棒/晶体的分音比例 1 : 2.31 : 3.87 : 6.11，非整数倍才有玻璃感
##   - 纯正弦叠加、不做 tanh 饱和 → 保留透明质感（饱和会让水晶变"脏"）
##   - 微失谐拍频：相邻分音轻微 detune 产生缓慢振幅起伏，模拟水晶共振的荡漾
##   - 高频闪烁瞬态：极短高通噪声 + 高频正弦，让音头"亮晶晶"
## 依旧干燥无长混响：衰减压在 dur 内，回合制高频触发下长尾会拖糊节奏。
func _synth_crystal(kind: String, hz: float, dur: float) -> AudioStreamWAV:
	var rate: int = 44100
	var n: int = int(rate * dur)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("crystal_" + kind) + int(hz)
	# 玻璃/晶体分音比例（非谐波，整数倍会变风琴）。刻意区别于电竞的 Rayleigh 钟比。
	const PARTIALS: Array = [1.0, 2.31, 3.87, 6.11]
	var lp: float = 0.0
	var hp_prev: float = 0.0
	var atk: int = maxi(1, int(rate * 0.0008))
	var buf := PackedFloat32Array()
	buf.resize(n)

	for i in n:
		var t: float = float(i) / float(rate)
		var white: float = rng.randf_range(-1.0, 1.0)
		var env: float = 1.0
		var s: float = 0.0
		var f: float = hz
		match kind:
			"paper":
				# Glass Flick：玻璃片轻弹——高频泛音簇 + 极短闪烁，"叮"一声脆响
				f = 1180.0
				env = exp(-t / maxf(dur * 0.30, 0.02))
				var ring: float = 0.0
				for k in PARTIALS:
					ring += sin(TAU * f * float(k) * t) / float(k)
				s = ring * env * 0.60
				# 闪烁瞬态：高通噪声 + 高频正弦，极短
				hp_prev += 0.42 * (white - hp_prev)
				s += (white - hp_prev) * exp(-t / 0.004) * 0.22
				s += sin(TAU * 5200.0 * t) * exp(-t / 0.006) * 0.14
			"wood":
				# Crystal Strike：水晶槌击——泛音簇主体 + 微失谐拍频 + 明亮音头
				f = maxf(hz * 2.0, 320.0)
				env = exp(-t / maxf(dur * 0.36, 0.024))
				var ring: float = 0.0
				for k in PARTIALS:
					var kf: float = float(k)
					ring += sin(TAU * f * kf * t) / kf
					ring += sin(TAU * f * kf * 1.006 * t) / (kf * 2.2)  # 微失谐拍频
				s = ring * env * 0.56
				s += sin(TAU * 4200.0 * t) * exp(-t / 0.005) * 0.16
			"stone":
				# Glass Shatter：玻璃碎裂——密集高频泛音 + 碎屑噪声 + 二次微裂
				f = maxf(hz * 5.0, 520.0)
				env = exp(-t / maxf(dur * 0.42, 0.03))
				var ring: float = 0.0
				for k in PARTIALS:
					ring += sin(TAU * f * 1.4 * float(k) * t) / float(k)
				lp += 0.20 * (white - lp)
				s = (ring * 0.46 + lp * 0.22) * env
				s += (white - lp) * exp(-t / 0.012) * 0.34  # 碎屑颗粒
				# 二次微裂：碎裂后段再来一簇高频，模拟碎片继续弹跳
				if t > dur * 0.14 and t < dur * 0.14 + 0.010:
					s += sin(TAU * 4800.0 * t) * 0.18
			"bamboo":
				# Crystal Chime：水晶风铃——纯泛音簇 + 拍频荡漾，透亮不刺耳
				env = exp(-t / maxf(dur * 0.48, 0.04))
				var ring: float = 0.0
				for k in PARTIALS:
					var kf: float = float(k)
					ring += sin(TAU * f * kf * t) / kf
					ring += sin(TAU * f * kf * 1.004 * t) / (kf * 2.0)
				s = ring * env * 0.62
				s += sin(TAU * f * 6.11 * t) * exp(-t / 0.010) * 0.12
			_:
				# click：玻璃 tick——极短高频正弦 + 高通噪声，干净利落
				env = exp(-t / 0.0026)
				hp_prev += 0.44 * (white - hp_prev)
				s = (sin(TAU * maxf(hz, 1600.0) * t) * 0.50 + (white - hp_prev) * 0.26) * env

		# 起音斜坡：水晶 attack 0.8ms，消除 0 点爆音
		if i < atk:
			s *= float(i) / float(atk)
		var tail: int = n - i
		if tail < atk:
			s *= float(tail) / float(atk)
		buf[i] = s

	return _finish_wav(buf, n, rate)


## 英雄联盟风格音色：魔幻 · 锐击 · 史诗（MOBA 竞技场的听感语言，纯程序化合成、非采样）。
## 与另外三档刻意区分：
##   - 水墨：噪声塑形、干燥克制 → 本档谐波饱满、有明确音高感
##   - 电玩：方波薄亮、芯片味 → 本档整数谐波叠音（管弦/铜管感），厚而不糊
##   - 水晶：非谐波纯正弦、晶莹冷感 → 本档整数倍谐波 + vibrato，温暖有生命感
## 四种机理：
##   - 整数谐波叠音：1:2:3:4:5:6 振幅 1/k 递减 + 5.5Hz vibrato → 弦乐/铜管的饱满有序
##   - 魔法扫频 chirp：出牌/施法类频率上扬，模拟"嗖"的施法尾
##   - 清晰打击瞬态：宽频噪声 + 中频谐波 body + 短金属边，剑刃命中的"啪"
##   - 史诗和弦 stinger：根音 + 大三度 + 纯五度 + 八度，得分/胜利的号角
##   - 短余韵：两个离散回声（11ms/23ms）模拟魔法空间感；不用长混响（回合制高频触发不能拖糊）
func _synth_lol(kind: String, hz: float, dur: float) -> AudioStreamWAV:
	var rate: int = 44100
	var n: int = int(rate * dur)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("lol_" + kind) + int(hz)
	# 整数谐波（管弦/铜管分音）：整数倍才有"有音高的乐音感"，区别于水晶的非谐波。
	const HARM: Array = [1.0, 2.0, 3.0, 4.0, 5.0, 6.0]
	var lp: float = 0.0
	var hp_prev: float = 0.0
	var atk: int = maxi(1, int(rate * 0.0012))
	var buf := PackedFloat32Array()
	buf.resize(n)
	var echo1: int = int(rate * 0.011)
	var echo2: int = int(rate * 0.023)

	for i in n:
		var t: float = float(i) / float(rate)
		var white: float = rng.randf_range(-1.0, 1.0)
		var env: float = 1.0
		var s: float = 0.0
		var f: float = maxf(hz, 110.0)
		# vibrato：5.5Hz 轻微音高起伏，让叠音像活奏而非电子琴
		var vib: float = 1.0 + 0.004 * sin(TAU * 5.5 * t)
		match kind:
			"paper":
				# Arcane Cast：魔法施法——上扬 chirp + 谐波尾，像甩出一张法术牌
				var ch: float = 380.0 + 1050.0 * (1.0 - exp(-t / 0.040))
				var tone: float = 0.0
				for k in HARM:
					tone += sin(TAU * ch * float(k) * vib * t) / float(k)
				env = exp(-t / maxf(dur * 0.42, 0.03))
				s = tone * env * 0.52
				hp_prev += 0.28 * (white - hp_prev)
				s += (white - hp_prev) * exp(-t / 0.008) * 0.18  # 施法气流
			"wood":
				# Blade Strike：剑刃命中——清晰瞬态 + 谐波 body + 短金属边
				env = exp(-t / maxf(dur * 0.38, 0.03))
				var tone: float = 0.0
				for k in HARM:
					tone += sin(TAU * f * float(k) * vib * t) / float(k)
				lp += 0.22 * (white - lp)
				s = (tone * 0.48 + lp * 0.20) * env
				s += (white - lp) * exp(-t / 0.004) * 0.30  # 命中"啪"
				s += sin(TAU * f * 4.0 * t) * exp(-t / 0.016) * 0.13
			"stone":
				# Arcane Burst：法术爆裂——低频冲击 + 谐波爆裂 + 碎裂颗粒
				env = exp(-t / maxf(dur * 0.44, 0.035))
				var boom: float = sin(TAU * f * 0.5 * (1.0 + 1.4 * exp(-t / 0.030)) * t)
				var tone: float = 0.0
				for k in HARM:
					tone += sin(TAU * f * float(k) * vib * t) / float(k)
				lp += 0.16 * (white - lp)
				s = (boom * 0.42 + tone * 0.34 + lp * 0.16) * env
				s += (white - lp) * exp(-t / 0.014) * 0.26
			"bamboo":
				# Epic Fanfare：史诗号角——大三和弦 + 八度 + 上行琶音 + 铃铛点缀
				# 三音依次进入（0 / 6% / 12% dur），营造号角吹响的推进感
				var a1: float = 0.0
				var a2: float = 0.0
				if t >= dur * 0.06:
					a1 = exp(-(t - dur * 0.06) / 0.090)
				if t >= dur * 0.12:
					a2 = exp(-(t - dur * 0.12) / 0.090)
				var chord: float = sin(TAU * f * vib * t) * 0.40 \
					+ sin(TAU * f * 1.26 * vib * t) * a1 * 0.34 \
					+ sin(TAU * f * 1.50 * vib * t) * a2 * 0.30 \
					+ sin(TAU * f * 2.0 * vib * t) * 0.18
				env = exp(-t / maxf(dur * 0.50, 0.04))
				s = chord * env * 0.76
				s += sin(TAU * f * 6.0 * t) * exp(-t / 0.012) * 0.12  # 铃铛点缀
			_:
				# click：魔法 tick——极短高频谐波 + 闪烁，干净利落
				env = exp(-t / 0.0030)
				var tone: float = 0.0
				for k in HARM:
					tone += sin(TAU * maxf(hz, 900.0) * float(k) * t) / float(k)
				hp_prev += 0.40 * (white - hp_prev)
				s = (tone * 0.46 + (white - hp_prev) * 0.22) * env

		# 起音斜坡：联盟 attack 1.2ms，承载瞬态又不爆音
		if i < atk:
			s *= float(i) / float(atk)
		var tail: int = n - i
		if tail < atk:
			s *= float(tail) / float(atk)
		buf[i] = s

	# 短余韵：在 dry 副本上混两个离散回声，避免原地迭代产生链式反馈
	var dry := buf.duplicate()
	for i in n:
		var e: float = dry[i]
		if i >= echo1:
			e += dry[i - echo1] * 0.16
		if i >= echo2:
			e += dry[i - echo2] * 0.09
		buf[i] = e

	return _finish_wav(buf, n, rate)


## 四方案共用收尾：归一化到 -5 dBFS，相对层级只由 cue 的 dg 决定。
## 不归一化会让「合成系数」与 dg 打架（水墨版曾出现 ui_click 几乎听不见）。
func _finish_wav(buf: PackedFloat32Array, n: int, rate: int) -> AudioStreamWAV:
	var peak: float = 0.0
	for i in n:
		peak = maxf(peak, absf(buf[i]))
	var gain: float = 0.5623 / maxf(peak, 0.0001)
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in n:
		data.encode_s16(i * 2, int(clampf(buf[i] * gain, -1.0, 1.0) * 32767.0))
	var st := AudioStreamWAV.new()
	st.format = AudioStreamWAV.FORMAT_16_BITS
	st.mix_rate = rate
	st.stereo = false
	st.data = data
	return st
