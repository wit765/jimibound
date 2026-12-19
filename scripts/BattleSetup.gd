extends RefCounted
## 开局调度 / 备牌阶段（从 BattleSim 拆分，2026-12-10）。
##
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload
## 造成循环依赖。状态仍在 sim：phase / hand_dealt / mulligan_done /
## sideboard_pending / ps 等。

const DeckAI := preload("res://scripts/DeckAI.gd")
## 与 BattleSim.MULLIGAN_MAX 同步（官方：每局一次，最多换 2 张）。
const MULLIGAN_MAX := 2


static func mulligan_actor(sim: Variant) -> int:
	if sim.phase != "MULLIGAN" or not sim.hand_dealt:
		return -1
	for s in range(2):
		if not bool(sim.mulligan_done[s]):
			return s
	return -1


## 调度选项：换 0 / 1 / 2 张的所有组合；选项 0 = 不调度。
static func mulligan_options(sim: Variant, s: int) -> Array:
	if sim.phase != "MULLIGAN" or bool(sim.mulligan_done[s]):
		return []
	var hand: Array = sim.ps[s]["hand"]
	var n := hand.size()
	var out: Array = []
	var cap := mini(MULLIGAN_MAX, n)
	for k in range(cap + 1):
		for combo in _combinations(n, k):
			var rec: Array = combo
			var mask := 0
			for i in rec:
				mask |= 1 << int(i)
			out.append({"type": "option", "i": out.size(),
				"recycle": rec, "recycle_mask": mask})
			if out.size() >= 32:
				return out
	return out


## 从 n 个下标里取 k 个的全部组合（起手规模很小，直接枚举）。
static func _combinations(n: int, k: int) -> Array:
	var out: Array = []
	if k <= 0:
		out.append([])
		return out
	if k > n:
		return out
	var idx: Array = []
	for i in range(k):
		idx.append(i)
	while true:
		out.append(idx.duplicate())
		var i := k - 1
		while i >= 0 and int(idx[i]) == n - k + i:
			i -= 1
		if i < 0:
			break
		idx[i] = int(idx[i]) + 1
		for j in range(i + 1, k):
			idx[j] = int(idx[j - 1]) + 1
	return out


## 按下标执行调度；返回 false = 状态已变化。
static func mulligan_apply(sim: Variant, s: int, idx: int) -> bool:
	var opts: Array = mulligan_options(sim, s)
	if idx < 0 or idx >= opts.size():
		return false
	var rec: Array = (opts[idx] as Dictionary).get("recycle", [])
	return sim.mulligan(s, rec)


## 启发式调度会换掉的下标（老师标签 / 无策略时的兜底）。
static func mulligan_indices_for(sim: Variant, s: int) -> Array:
	if DeckAI.enabled_for(sim, s):
		var di: Array = DeckAI.mulligan_indices(sim, s)
		return di.slice(0, MULLIGAN_MAX) if di.size() > MULLIGAN_MAX else di
	var hand: Array = sim.ps[s]["hand"]
	var cand: Array = []
	for i in range(hand.size()):
		var cid := String(hand[i])
		if sim.cards.has(cid) and int(sim.cards[cid].get("energy", 0)) >= 7:
			cand.append({"i": i, "e": int(sim.cards[cid].get("energy", 0))})
	cand.sort_custom(func(a, b): return int(a["e"]) > int(b["e"]))
	var idx: Array = []
	for x in cand.slice(0, MULLIGAN_MAX):
		idx.append(int(x["i"]))
	return idx


## 启发式在同一选项集里的下标；找不到匹配时回到 0（不调度）。
static func mulligan_heuristic_index(sim: Variant, s: int) -> int:
	var opts: Array = mulligan_options(sim, s)
	if opts.is_empty():
		return -1
	var want: Array = mulligan_indices_for(sim, s)
	want.sort()
	for i in range(opts.size()):
		var rec: Array = ((opts[i] as Dictionary).get("recycle", []) as Array).duplicate()
		rec.sort()
		if rec == want:
			return i
	return 0


## AI 调度：优先策略钩子；否则换掉费用最高且 >=7 的牌，最多 2 张。
static func auto_mulligan(sim: Variant, s: int) -> void:
	if sim.external_mulligan_policy.is_valid() \
			and bool(sim.external_mulligan_policy.call(sim, s)):
		return
	sim.mulligan(s, mulligan_indices_for(sim, s))


# ---- 备牌阶段（训练 actor） ----

## 当前有待决备牌的一侧；-1 = 无。
static func sideboard_actor(sim: Variant) -> int:
	for s in [0, 1]:
		var sb: Dictionary = sim.sideboard_pending[s]
		if not sb.is_empty() and not bool(sb.get("done", false)):
			return s
	return -1


## 备牌计划选项：0 = DeckAI 老师计划（攻略表/通用），1 = 不换备，其后为单张换入候选。
static func sideboard_options(sim: Variant, s: int) -> Array:
	if int(sideboard_actor(sim)) != s:
		return []
	var sb: Dictionary = sim.sideboard_pending[s]
	return DeckAI.sideboard_plan_actions(sim, s, sim.ps[s]["deck"],
		(sb.get("pool", []) as Array))


static func sideboard_heuristic_index(sim: Variant, s: int) -> int:
	var opts: Array = sideboard_options(sim, s)
	return 0 if not opts.is_empty() else -1


## 应用选项里的换备计划；全部换完后洗牌，进入发牌/调度。
static func sideboard_apply(sim: Variant, s: int, idx: int) -> bool:
	if int(sideboard_actor(sim)) != s:
		return false
	var opts: Array = sideboard_options(sim, s)
	if idx < 0 or idx >= opts.size():
		return false
	var plan: Dictionary = opts[idx]
	var deck: Array = sim.ps[s]["deck"]
	for sw_v in (plan.get("swaps", []) as Array):
		var sw: Array = sw_v as Array
		if sw.size() < 2:
			continue
		var cin := String(sw[0])
		var cout := String(sw[1])
		var k := deck.find(cout)
		if k < 0:
			continue
		deck[k] = cin
	sim.sideboard_pending[s]["done"] = true
	if int(sideboard_actor(sim)) < 0:
		_finish_sideboard_phase(sim)
	return true


## 钩子不可用/弃权：按老师计划（选项 0）换备。
static func auto_sideboard(sim: Variant, s: int) -> void:
	if not sideboard_apply(sim, s, 0):
		if not (sim.sideboard_pending[s] as Dictionary).is_empty():
			sim.sideboard_pending[s]["done"] = true
		if int(sideboard_actor(sim)) < 0:
			_finish_sideboard_phase(sim)


static func _finish_sideboard_phase(sim: Variant) -> void:
	for s in [0, 1]:
		if (sim.sideboard_pending[s] as Dictionary).is_empty():
			continue
		sim.ps[s]["deck"] = sim.shuffled(sim.ps[s]["deck"])
		sim.sideboard_pending[s] = {}


static func finish_mulligan(sim: Variant) -> void:
	if sim.phase != "MULLIGAN":
		return
	if not bool(sim.mulligan_done[0]):
		sim.mulligan(0, [])
	if not bool(sim.mulligan_done[1]):
		sim.mulligan(1, [])
	sim._seed_drawn_after_mulligan()
	sim.start_turn(sim.first_side)