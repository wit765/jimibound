extends RefCounted
## BattleHeuristics（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _heur_v(sim: Variant, s: int) -> int:
	var st: Variant = String(sim.ai_strength_for(s))
	# 显式的旧口径 / 入门档保持 v1（A/B 与旧锚点可复现）。
	if st == "heur1":
		return 1
	# 标准 = 完整启发式（v2 + 走位复核 + 反应费保留），产品三档：标准/强化/专家。
	if st == "heur5" or st == "easy":
		return 5
	# 最贵的一档：走位再做应用后局面复核（评测/上限用，不要当老师）。
	if st == "heur3":
		return 3
	# v2 + 反应费保留（实验档，验收前不进默认）。
	if st == "heur4":
		return 4
	return 2
