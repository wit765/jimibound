extends RefCounted
## 信念特征块（2026-12-09）：把学习型信念头输出的「对手手牌分布」压成固定
## 维度，追加到全局观测末尾，供策略（BC / PPO）使用。
##
## 设计约束：
##  - 只用公共信息；不引入新的隐藏信息。信念头本身只读观测前 1071 维。
##  - 一次前向约 17ms（1071→256 + 逐牌头），按「回合 × 视角 × 公共签名」缓存，
##    同一回合内多次决策不重复计算。
##  - BeliefHead.score_deck 内部会调 DI.observe；用 _computing 防递归，此时
##    内层观测跳过本块（只用 1071 维前缀），与训练信念头时的输入逐位一致。
##
## 特征（20 维，全部按期望手牌数归一）：
##   0..5   单位/法术/装备/传奇/战场/符文的期望占比
##   6..13  伤害/摧毁/弹回/抽牌/增益/减益/生成/移动 的期望占比
##   14     期望平均费用 /10（下限 0）
##   15     期望平均战力 /15
##   16     费用 ≤2 的牌占比
##   17     最高在手指概率（top-1）
##   18     手牌分布的归一化熵
##   19     信念是否可用（1/0，缺权重时为 0）

const DI := preload("res://scripts/DecisionInterface.gd")
const BeliefHead := preload("res://scripts/BeliefHead.gd")

const BASE_GLOBAL_DIM := 1071   # DECK_V2_BASE + DECK_V2_DIM
const DIM := 20

static var _cache: Dictionary = {}
static var _computing := false


## 是否启用：显式环境变量优先；BCPolicy 载入「需要信念特征」的权重时
## 会置 DI.belief_feat_force，保证线上推理与训练观测同分布。
static func enabled() -> bool:
	var env := OS.get_environment("BELIEF_FEATURES")
	if env == "0":
		return false
	if env == "1":
		return true
	return DI.belief_feat_force


static func computing() -> bool:
	return _computing


## 对手手牌分布 → 20 维特征；不可用时返回全零（且不缓存，等权重就绪）。
static func summary(sim: Variant, viewer: int, opp: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(DIM)
	if _computing or not BeliefHead.active():
		return out
	var key := _cache_key(sim, viewer, opp)
	if _cache.has(key):
		if OS.get_environment("BELIEF_FEATURES_DEBUG") == "1":
			print("[BF] hit ", key)
		return _cache[key] as PackedFloat32Array
	if OS.get_environment("BELIEF_FEATURES_DEBUG") == "1":
		print("[BF] miss ", key)
	var head: Variant = BeliefHead.instance()
	if head == null:
		return out
	_computing = true
	var scores: Dictionary = head.score_deck(sim, viewer, opp)
	_computing = false
	if scores.is_empty():
		out[DIM - 1] = 0.0
		return out
	var deck: Array = BeliefHead.opponent_deck(sim, opp)
	if deck.is_empty():
		return out
	var hs := maxf(1.0, float((sim.ps[opp]["hand"] as Array).size()))
	var base_p := clampf(hs / maxf(1.0, float(deck.size())), 0.0, 1.0)
	var agg := PackedFloat32Array()
	agg.resize(DI.CARD_DIM)
	var cheap := 0.0
	var top := 0.0
	var wsum := 0.0
	var uniq := {}
	for cid_v in deck:
		var cid := String(cid_v)
		var p: float = float(scores.get(cid, base_p))
		p = clampf(p, 0.0, 1.0)
		if p > top:
			top = p
		# 同一 cid 在卡组里出现多次时按张数累加期望。
		var vec: PackedFloat32Array = DI._card_vec(sim, cid)
		for d in range(DI.CARD_DIM):
			agg[d] += p * vec[d]
		# 取整后再比：float32 的 0.2*10 可能比 2.0 大一点点，直接比会把费用 2 漏掉。
		if int(roundf(vec[0] * 10.0)) <= 2:
			cheap += p
		wsum += p
		uniq[cid] = float(uniq.get(cid, 0.0)) + p
	# 类型占比 = 期望张数 / 手牌数（vec[4..9] 是类型 one-hot）。
	# 多张同名牌的 p 并非独立，期望和可能超过手牌数 → 单项截断到 1。
	for i in range(6):
		out[i] = minf(1.0, agg[4 + i] / hs)
	# 效果桶占比（vec[16..23] 与 EFFECT_TAGS 同序）；一张牌可落多个桶，单项截断。
	for i in range(8):
		out[6 + i] = minf(1.0, agg[16 + i] / hs)
	# vec[0] = 费用/10，vec[2] = 战力/15；直接是归一化后的均值。
	out[14] = agg[0] / hs
	out[15] = agg[2] / hs
	out[16] = cheap / hs
	if OS.get_environment("BELIEF_FEATURES_DEBUG") == "1":
		print("[BF] cheap=%.4f hs=%.1f deck=%d wsum=%.4f" % [cheap, hs, deck.size(), wsum])
	out[17] = top
	# 归一化熵：分布取「每张唯一牌的在手概率」。
	var ent := 0.0
	if wsum > 0.0 and uniq.size() > 1:
		for cid_v in uniq.keys():
			var q: float = float(uniq[cid_v]) / wsum
			if q > 0.0:
				ent -= q * log(q)
		ent /= log(float(uniq.size()))
	out[18] = clampf(ent, 0.0, 1.0)
	out[19] = 1.0
	if _cache.size() > 256:
		_cache.clear()
	_cache[key] = out
	return out


## 缓存键：只放「对手手牌后验」真正依赖的公共量——回合/视角、对手手牌/牌库/
## 废牌堆数量、对手本回合已展示手牌。自己这一侧出的牌不改变对手手牌分布
## （只改变自己的场面），所以不放进键里：同一回合内每个视角只算一次。
static func _cache_key(sim: Variant, viewer: int, opp: int) -> String:
	var kh: Dictionary = {}
	if viewer >= 0 and viewer < (sim.known_hand as Array).size():
		kh = sim.known_hand[viewer] as Dictionary
	return "%d|%d|%d|%d|%d|%d|%d|%s|%s" % [
		sim.get_instance_id(), int(sim.turn), viewer, opp,
		(sim.ps[opp]["hand"] as Array).size(),
		(sim.ps[opp]["deck"] as Array).size(),
		(sim.ps[opp]["trash"] as Array).size(),
		str(kh.get("turn", -1)), str(kh.get("cards", {}))]