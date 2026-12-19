extends RefCounted
## 对手手牌信念采样（Stage 3 v1，2026-12-07）
##
## 前提（维护者口径）：对局中能通过卡组签名/注册表拿到对手完整卡组列表。
## 因此「对手还剩哪些牌」是公开的：用当前 hidden 区（hand + deck）的 multiset
## 作为剩余牌池，只把「哪些在手里、牌库顺序」当作隐藏信息来采样。
## 已展示手牌（known_hand）作为硬约束：本回合展示过的牌必须出现在手里。
##
## 这是 PIMC 的 v1 信念；学习型信念头（公共信息 → 手牌分布）后续替换/融合。
## 注意：采样只改对手的 hand/deck，不动 pending_*；用 DI.clone_live 保留决策点。

const DI := preload("res://scripts/DecisionInterface.gd")


## 采样 n 个世界；返回 clone_live 后的 sim 数组（原 sim 不被修改）。
static func sample_worlds(sim: Variant, opp: int, n: int,
		seed_base: int = 0x5EED, scores: Dictionary = {}) -> Array:
	var out: Array = []
	for i in range(maxi(0, n)):
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_base + i * 7919
		out.append(sample_world(sim, opp, rng, scores))
	return out


## 采样一个世界：对手手牌大小不变，已展示手牌优先放入，其余从剩余牌池抽。
## scores 非空时按信念概率加权（不放回）；空则保持原来的均匀采样。
static func sample_world(sim: Variant, opp: int, rng: RandomNumberGenerator,
		scores: Dictionary = {}) -> Variant:
	var w: Variant = DI.clone_live(sim)
	if opp < 0 or opp > 1:
		return w
	var hand: Array = w.ps[opp]["hand"]
	var deck: Array = w.ps[opp]["deck"]
	var pool: Array = []
	for c in hand:
		pool.append(String(c))
	for c in deck:
		pool.append(String(c))
	var hs := hand.size()
	# 已展示手牌：只有「本回合展示」才当硬约束；旧展示可能已经被打出/弃掉。
	var forced: Array = []
	var viewer := 1 - opp
	if viewer >= 0 and viewer < (w.known_hand as Array).size():
		var kh: Dictionary = w.known_hand[viewer]
		if not kh.is_empty() and int(kh.get("turn", -1)) == int(w.turn):
			var cnt: Dictionary = kh.get("cards", {})
			for cid_v in cnt.keys():
				var cid := String(cid_v)
				var k := int(cnt[cid])
				for _i in range(k):
					if forced.size() >= hs:
						break
					var idx := pool.find(cid)
					if idx < 0:
						break
					pool.remove_at(idx)
					forced.append(cid)
	var new_hand: Array = forced.duplicate()
	if not scores.is_empty() and not pool.is_empty():
		# 按信念概率的 odds 做不放回加权抽样（Efraimidis–Spirakis）。
		var remain: Array = pool.duplicate()
		while new_hand.size() < hs and not remain.is_empty():
			var best_i := -1
			var best_key := -1.0
			for idx in range(remain.size()):
				var cid := String(remain[idx])
				var p := clampf(float(scores.get(cid, 0.5)), 0.002, 0.998)
				var odds := p / (1.0 - p)
				var key := pow(rng.randf(), 1.0 / maxf(odds, 0.01))
				if key > best_key:
					best_key = key
					best_i = idx
			new_hand.append(remain[best_i])
			remain.remove_at(best_i)
		pool = remain
	else:
		_shuffle(pool, rng)
		while new_hand.size() < hs and not pool.is_empty():
			new_hand.append(pool.pop_back())
	# 牌池异常（例如 pending 已经把牌移走）时保留原手牌，避免把对局改坏。
	if new_hand.size() != hs:
		return w
	_shuffle(pool, rng)
	w.ps[opp]["hand"] = new_hand
	w.ps[opp]["deck"] = pool.duplicate()
	return w


static func _shuffle(a: Array, rng: RandomNumberGenerator) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t: Variant = a[i]
		a[i] = a[j]
		a[j] = t