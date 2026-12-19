extends RefCounted
## PIMC v1（Stage 3，2026-12-07）
##
## 关键决策上用「对手手牌信念采样世界 → 逐个候选动作回放 → 取均值」。
##   · 战斗响应 / 反制 / 对决开环：choose_pending()
##   · 主阶段结束回合：should_end_turn()
## 动作执行统一走 DecisionInterface.apply（pending_choice_apply / enumerate_actions），
## 回放中的对手与后续决策用启发式（快），PIMC 只负责根决策。
## 预算：调用方给 budget_ms；超时立即停止并返回当前最优（或 {} 回落原策略）。
## 注意：本文件不调用自身，避免 PIMC 递归；回放只用 plan_action / _auto_resolve_pending。

const DI := preload("res://scripts/DecisionInterface.gd")
const BS := preload("res://scripts/BeliefSampler.gd")
const BCPOLICY := preload("res://scripts/BCPolicy.gd")

## 叶节点估值：启发式 + PPO value head（JSON 带 value.w 时）。
## 权重先按「启发式 0.5、学习价值 ×100」混合；value 头通常是 [-1,1] 的回报尺度。
const HEUR_WEIGHT := 0.5
const VALUE_WEIGHT := 100.0
static var _dbg_value_n := 0

const VALUE_WIN := 1000.0
const PLAYOUT_CAP := 80
## PPO 先验：根决策给 PPO 首选一个小加成；回放仍用启发式（延迟）。
## 只作同分/近分 tie-break；太大会让 PIMC 退化成「永远复制 PPO」。
const PRIOR_BONUS := 0.5
## 主阶段攻击宣言的 PIMC 重排（2026-12-09）：候选是「PPO 首选 + 走位候选」，
## 只做低世界数短预算，避免每个主阶段决策都拖 240ms。
const MAIN_PRIOR_BONUS := 1.5
## PIMC 回放期间禁止再进 PIMC（主阶段钩子会检查这个标记，防止递归）。
static var _busy := false


static func busy() -> bool:
	return _busy


## 评估所有 pending 候选；返回 {"idx", "value", "worlds", "ms"}，空 = 不接管。
## prior_idx = PPO/BC 当前首选下标（-1 = 无先验）。
static func choose_pending(sim: Variant, side: int, worlds: int = 4,
		budget_ms: int = 80, prior_idx: int = -1) -> Dictionary:
	if _busy or sim == null or int(sim.winner) != -1:
		return {}
	if int(sim.pending_actor()) != side:
		return {}
	var opts: Array = sim.pending_choice_options(side)
	var n := opts.size()
	if n <= 1:
		return {}
	var t0 := Time.get_ticks_msec()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(sim.run_seed) * 131 + int(sim.turn) * 17 + side * 7
	var totals: Array = []
	totals.resize(n)
	for i in range(n):
		totals[i] = 0.0
	var scores := _belief_scores(sim, side)
	var used := 0
	for wi in range(worlds):
		if Time.get_ticks_msec() - t0 > budget_ms:
			break
		var world: Variant = BS.sample_world(sim, 1 - side, rng, scores)
		for ai in range(n):
			if Time.get_ticks_msec() - t0 > budget_ms:
				break
			var c: Variant = DI.clone_live(world)
			var kind := DI.apply(c, side, ai)
			if kind == "invalid":
				totals[ai] += -9999.0
				continue
			totals[ai] += _rollout_value(c, side, t0, budget_ms, "chain")
		used += 1
	if used == 0:
		return {}
	if prior_idx >= 0 and prior_idx < n:
		totals[prior_idx] = float(totals[prior_idx]) + PRIOR_BONUS * float(used)
	var best := 0
	var best_v: float = -1e30
	for i in range(n):
		if float(totals[i]) > best_v:
			best_v = float(totals[i])
			best = i
	return {"idx": best, "value": best_v / float(used), "worlds": used,
		"ms": Time.get_ticks_msec() - t0}


## 主阶段动作评估（2026-12-09）：攻击宣言等关键主阶段动作。
## candidates 由调用方给出（通常是 [PPO 首选, 走位候选...]），返回最佳下标。
## 回放用 "round"：执行候选后继续打到本侧下一次主阶段，让对手响应窗和后续
## 回合都进入估值；预算上限由 budget_ms 截断。
static func choose_main(sim: Variant, side: int, candidates: Array,
		prior_idx: int = -1, worlds: int = 2, budget_ms: int = 160) -> Dictionary:
	if _busy or sim == null or int(sim.winner) != -1:
		return {}
	if String(sim.phase) != "MAIN" or int(sim.side) != side:
		return {}
	if int(sim.pending_actor()) >= 0 or candidates.size() <= 1:
		return {}
	var t0 := Time.get_ticks_msec()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(sim.run_seed) * 263 + int(sim.turn) * 31 + side * 13
	var n := candidates.size()
	var totals: Array = []
	totals.resize(n)
	for i in range(n):
		totals[i] = 0.0
	var scores := _belief_scores(sim, side)
	var used := 0
	_busy = true
	for wi in range(worlds):
		if Time.get_ticks_msec() - t0 > budget_ms:
			break
		var world: Variant = BS.sample_world(sim, 1 - side, rng, scores)
		for ai in range(n):
			if Time.get_ticks_msec() - t0 > budget_ms:
				break
			var c: Variant = DI.clone_live(world)
			var act: Dictionary = candidates[ai] as Dictionary
			var kind := String(c.apply_action(act))
			if kind == "invalid":
				totals[ai] += -9999.0
				continue
			c._auto_resolve_pending()
			totals[ai] += _rollout_value(c, side, t0, budget_ms, "round")
		used += 1
	_busy = false
	if used == 0:
		return {}
	if prior_idx >= 0 and prior_idx < n:
		# 先验加成可调：太大就退化成「永远复制 PPO」，A/B 时可设 0。
		var pb := MAIN_PRIOR_BONUS
		var pbe := OS.get_environment("PIMC_MAIN_PRIOR")
		if pbe != "":
			pb = float(pbe)
		totals[prior_idx] = float(totals[prior_idx]) + pb * float(used)
	var best := 0
	var best_v: float = -1e30
	for i in range(n):
		if float(totals[i]) > best_v:
			best_v = float(totals[i])
			best = i
	return {"idx": best, "value": best_v / float(used), "worlds": used,
		"ms": Time.get_ticks_msec() - t0}


## 主阶段：比较「立即结束」与「继续做当前最佳动作」到对手回合结束的价值。
## 返回 true = 建议结束；false = 继续；{} 无法评估时返回 false 由调用方回落。
static func should_end_turn(sim: Variant, side: int, worlds: int = 4,
		budget_ms: int = 100) -> Dictionary:
	if _busy or sim == null or int(sim.winner) != -1 or int(sim.side) != side:
		return {}
	if String(sim.phase) != "MAIN":
		return {}
	if not sim.pending_actor() == -1:
		return {}
	var acts: Array = sim.enumerate_actions(side)
	if acts.is_empty():
		return {}
	# 当前启发式最佳动作；若它就是 end，直接结束。
	var best_a: Dictionary = sim.plan_action(side)
	if String(best_a.get("type", "")) == "end":
		return {"end": true, "value": 0.0, "worlds": 0, "ms": 0}
	var t0 := Time.get_ticks_msec()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(sim.run_seed) * 197 + int(sim.turn) * 23 + side * 11
	var v_end := 0.0
	var v_act := 0.0
	var scores := _belief_scores(sim, side)
	var used := 0
	for wi in range(worlds):
		if Time.get_ticks_msec() - t0 > budget_ms:
			break
		var world: Variant = BS.sample_world(sim, 1 - side, rng, scores)
		var ce: Variant = DI.clone_live(world)
		ce.end_turn()
		v_end += _rollout_value(ce, side, t0, budget_ms, "turn")
		var ca: Variant = DI.clone_live(world)
		ca.apply_action(best_a)
		ca._auto_resolve_pending()
		v_act += _rollout_value(ca, side, t0, budget_ms, "turn")
		used += 1
	if used == 0:
		return {}
	return {"end": v_end >= v_act, "value": (v_end - v_act) / float(used),
		"worlds": used, "ms": Time.get_ticks_msec() - t0}


## 信念头：一次决策只算一遍对手完整卡组的概率；缺权重/关闭时返回空。
## BELIEF_HEAD=0 可强制回落到均匀采样（对比验收用）。
static func _belief_scores(sim: Variant, side: int) -> Dictionary:
	if OS.get_environment("BELIEF_HEAD") == "0":
		return {}
	var script = load("res://scripts/BeliefHead.gd")
	if script == null or not script.active():
		return {}
	var head: Variant = script.instance()   # 静态缓存：不要每次待决都重读 1.3MB 权重
	if head == null:
		return {}
	return head.score_deck(sim, side, 1 - side)


## 从当前状态回放；stop_mode：
##   chain = 当前结算链/战斗收尾就停；turn = 本侧下一回合开始（或对手回合结束）就停；
##   round = 攻击宣言评估：打到本侧下一次主阶段（对手回合也走完）。
static func _rollout_value(sim: Variant, side: int, t0: int,
		budget_ms: int, stop_mode: String) -> float:
	var n := 0
	var start_turn := int(sim.turn)
	var start_side := int(sim.side)
	while n < PLAYOUT_CAP and int(sim.winner) == -1:
		n += 1
		if Time.get_ticks_msec() - t0 > budget_ms:
			break
		if stop_mode == "chain":
			if sim.pending_combat_showdown.is_empty() \
					and sim.pending_counter.is_empty() \
					and sim.pending_damage.is_empty() \
					and sim.spell_chain.is_empty():
				break
		elif stop_mode == "turn":
			if int(sim.turn) != start_turn and int(sim.side) == side:
				break
			if int(sim.turn) > start_turn + 1:
				break
		elif stop_mode == "round":
			# 攻击宣言评估：一直打到本侧下一次主阶段（对手整个回合也走完）。
			if int(sim.turn) != start_turn and int(sim.side) == side:
				break
			if int(sim.turn) > start_turn + 2:
				break
		# 待决：响应窗必须由 _ai_cycle_decide 推进（_auto_resolve_pending
		# 遇到 pending_counter 会直接返回，回放会空转）；其余待决走自动兜底。
		if int(sim.pending_actor()) >= 0:
			# PIMC_ROLLOUT_RESP=0 复现旧回放口径（响应窗不推进、回放停在窗口），
			# 用于 A/B 隔离「响应感知回放」本身的影响。
			if not sim.pending_counter.is_empty() \
					and OS.get_environment("PIMC_ROLLOUT_RESP") != "0":
				var who := int(sim.pending_counter.get("actor", -1))
				if who >= 0:
					sim._ai_cycle_decide(who)
				else:
					sim.pending_counter = {}
			else:
				sim._auto_resolve_pending()
			continue
		if stop_mode != "round" and int(sim.side) == side \
				and String(sim.phase) == "MAIN" \
				and sim.pending_combat_showdown.is_empty() \
				and sim.spell_chain.is_empty() and sim.pending_counter.is_empty():
			# 主阶段已经回到己方且没有当前战斗 → 该决策点结束。
			break
		var a: Dictionary = sim.plan_action(int(sim.side))
		if String(a.get("type", "")) == "end":
			sim.end_turn()
		else:
			sim.apply_action(a)
			sim._auto_resolve_pending()
	return _value(sim, side)


## 局面估值：终局胜负优先；否则比分差 + 控制数 + 场上战力/单位数。
static func _value(sim: Variant, side: int) -> float:
	if int(sim.winner) == side:
		return VALUE_WIN + float(int(sim.ps[side]["score"])
			- int(sim.ps[1 - side]["score"])) * 10.0
	if int(sim.winner) == 1 - side:
		return -VALUE_WIN
	var sd := float(int(sim.ps[side]["score"]) - int(sim.ps[1 - side]["score"]))
	var ctrl := 0
	for b in range((sim.control as Array).size()):
		if int(sim.control[b]) == side:
			ctrl += 1
		elif int(sim.control[b]) == 1 - side:
			ctrl -= 1
	var might := 0
	var cnt := 0
	for u in sim.units:
		var m := int(sim._eff_might(u))
		if int(u["side"]) == side:
			might += m
			cnt += 1
		else:
			might -= m
			cnt -= 1
	var hv := sd * 10.0 + float(ctrl) * 3.0 + float(might) * 0.5 + float(cnt) * 2.0
	var lv := 0.0
	if BCPOLICY.active(sim, side):
		lv = BCPOLICY.value(sim, side)
	# 权重可调：value 头是 [-1,1] 回报，启发式是 ~10 分制；
	# 100 倍会让叶节点几乎只听 value，A/B 时用 PIMC_HEUR_W / PIMC_VALUE_W 调。
	var hw := HEUR_WEIGHT
	var vw := VALUE_WEIGHT
	var hwe := OS.get_environment("PIMC_HEUR_W")
	var vwe := OS.get_environment("PIMC_VALUE_W")
	if hwe != "":
		hw = float(hwe)
	if vwe != "":
		vw = float(vwe)
	var val := hv * hw + lv * vw
	if OS.get_environment("PIMC_VALUE_DEBUG") == "1" and _dbg_value_n < 12:
		_dbg_value_n += 1
		print("PIMC_VALUE hv=%.2f lv=%.4f hw=%.2f vw=%.2f -> %.2f" % [
			hv, lv, hw, vw, val])
	return val