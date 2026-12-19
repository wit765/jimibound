extends RefCounted
## AI 主阶段规划共享层（从 BattleSim 拆分）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 造成循环依赖。

## 对手是否只靠这一处战场拿「据守」分（打穿它 = 直接剥夺对手下回合的 1 分）。
static func _ai_holds_only(sim: Variant, opp: int, tb: int) -> bool:
	if tb < 0 or int(sim.control[tb]) != opp:
		return false
	var held = 0
	for b in range(3 if sim.pit_active else 2):
		if int(sim.control[b]) == opp:
			held += 1
	return held == 1

## 所有 AI 档位共用：不要裸拍 [鼓舞] 减费单位（诺克萨斯新兵等）。
## 策略/老师若选了「鼓舞未激活」的减费单位，而手里有更便宜的序曲牌，
## 先打序曲把它点亮。启发式本身已顺序出牌；这里是训练型/LLM 的兜底。
static func ai_guard_legion(sim: Variant, s: int, a: Dictionary) -> Dictionary:
	if String(a.get("type", "")) != "play":
		return a
	var hi = int(a.get("hi", -1))
	var hand: Array = sim.ps[s]["hand"]
	if hi < 0 or hi >= hand.size():
		return a
	var cid = String(hand[hi])
	var eff: Dictionary = sim.eff_of(cid)
	if int(eff.get("cost_reduce", 0)) <= 0 \
			or not bool(eff.get("require_earlier_play", false)):
		return a
	if int(sim.plays_this_turn[s]) > 0:
		return a
	var setup: Dictionary = sim._ai_legion_setup(s, true)
	return setup if not setup.is_empty() else a

## 所有 AI 档位共用：已经决定「移动」时，若启发式最优落点是一场稳赢且能
## 剥夺对手唯一据守点的进攻，而当前选择去了别处 → 改走那一场。
## 启发式本身已按评分选它；训练型 / LLM 档位自己挑动作，这里兜底同一条规则。
static func ai_guard_move(sim: Variant, s: int, a: Dictionary) -> Dictionary:
	if String(a.get("type", "")) != "move":
		return a
	# 亏本进攻兜底：策略档可能选「3 攻撞 4 攻」这种必亏团。
	# 直接否决（不再「手里有 trick 就放行」——兜底无法保证 AI 真会在对决里打出那张
	# trick，放行等于把送头风险重新打开）。改成启发式最优安全走位，没有就结束回合。
	var tb_chk = sim.bf_of(int(a.get("c", 0)), int(a.get("r", 0)))
	if tb_chk >= 0:
		var mv_chk = sim.unit_by_id(int(a.get("uid", -1)))
		if not mv_chk.is_empty() and not sim.units_in_bf(1 - s, tb_chk).is_empty():
			var losing = false
			if sim._heur_v(s) >= 2:
				# v2：用真实战斗预测判「亏本」，允许换掉更贵单位的进攻。
				var fc_g: Dictionary = sim._ai_forecast_combat(s, tb_chk, mv_chk)
				losing = not bool(fc_g.get("conquer", false)) \
					and float(fc_g.get("trade", 0.0)) <= 0.0
			else:
				var sums_chk = sim._compute_move_sums(s)
				var mine_chk = int((sums_chk["s"] as Array)[tb_chk]) + sim._eff_might(mv_chk)
				var def_chk = int((sums_chk["o_def"] as Array)[tb_chk])
				losing = mine_chk < def_chk
			if losing:
				var safe_moves: Array = sim._ai_move_actions(s, 4)
				for sm in safe_moves:
					var stb = sim.bf_of(int((sm as Dictionary).get("c", 0)),
						int((sm as Dictionary).get("r", 0)))
					if stb != tb_chk:
						return sm
				return {"type": "end"}
	# 征服抽牌顺序守卫：权能之座在「其他战场控制数 = 0」时征服不会抽牌。
	# 本回合还能用另一名单位先征服别处 → 先做那一步，再回来拿抽牌。
	var deferred = _ai_defer_draw_conquest(sim, s, a)
	if not deferred.is_empty():
		return deferred
	var moves: Array = sim._ai_move_actions(s, 1)
	if moves.is_empty():
		return a
	var best: Dictionary = moves[0]
	var tb = sim.bf_of(int(best.get("c", 0)), int(best.get("r", 0)))
	if tb < 0 or int(sim.control[tb]) != 1 - s or not sim._ai_holds_only(1 - s, tb):
		return a
	if sim.bf_of(int(a.get("c", 0)), int(a.get("r", 0))) == tb:
		return a
	# 兜底本身也会把顺序改成「先打唯一据守点」。若那个点正是权能之座、
	# 现在征服 0 抽，而本回合还有别的征服 → 不要把先抽牌的走位改掉。
	var defer_best = _ai_defer_draw_conquest(sim, s, best)
	if not defer_best.is_empty():
		return defer_best
	return best

## 权能之座：征服时按「其他已控制战场数」抽牌（sfd-217-221）。
const CONQUER_DRAW_OTHER_BFS := ["sfd-217-221"]


static func _bf_conquer_draw_other_n(sim: Variant, s: int, tb: int) -> int:
	if tb < 0 or tb >= sim.bf_cards.size():
		return -1
	var bid = String((sim.bf_cards[tb] as Dictionary).get("id", ""))
	if not CONQUER_DRAW_OTHER_BFS.has(bid):
		return -1
	var n = 0
	for b in range(sim.control.size()):
		if b != tb and int(sim.control[b]) == s:
			n += 1
	return n

## 本回合另一名单位能否立刻征服别处（用于把「征服抽牌战场」放到最后）。
static func _ai_other_conquer_move(sim: Variant, s: int, exclude_tb: int, exclude_uid: int) -> Dictionary:
	for m in sim._ai_move_actions(s, 4):
		var md: Dictionary = m as Dictionary
		var tb2 = sim.bf_of(int(md.get("c", 0)), int(md.get("r", 0)))
		if tb2 < 0 or tb2 == exclude_tb:
			continue
		if int(md.get("uid", -1)) == exclude_uid:
			continue
		if sim._move_scores_now(s, md):
			return md
	return {}

## a 若是「征服权能之座、但当前 0 抽」的走位 → 返回先征服别处的走位；空 = 不拦。
static func _ai_defer_draw_conquest(sim: Variant, s: int, a: Dictionary) -> Dictionary:
	if String(a.get("type", "")) != "move":
		return {}
	var tb = sim.bf_of(int(a.get("c", 0)), int(a.get("r", 0)))
	if tb < 0 or not sim._move_scores_now(s, a):
		return {}
	if _bf_conquer_draw_other_n(sim, s, tb) != 0:
		return {}
	return _ai_other_conquer_move(sim, s, tb, int(a.get("uid", -1)))

## 学习型策略（PPO / BC / 打分器）的兜底：有「空场白拿分」的走位时不许直接结束回合。
## 2026-11-21 战报 T2：AI 基地里有一名活跃的 2[S] 单位，两处战场皆空且未计分，
## PPO 却选择「结束回合」，白送一个征服分。启发式本来就会先走这一步。
## 只兜底 end：策略若已经选了其它动作（出牌/走位），说明它有自己的计划，不抢。
## 「空场白拿分」的走位：目标战场未控制、本回合未计分、且没有敌军。
## 有这种走位时，AI 不应该结束回合（战报 2026-11-21 T2：基地活跃 2[S] 单位、
## 两处空场且未计分，PPO 却选 end，白送一个征服分）。
static func _free_conquest_move(sim: Variant, s: int, moves: Array = []) -> Dictionary:
	var list: Array = moves if not moves.is_empty() else sim._ai_move_actions(s, 4)
	# 取前 4 个走位候选：最高分那一步未必是空场，但列表里可能还有一处空场。
	for mv in list:
		var m: Dictionary = mv
		var tb = sim.bf_of(int(m.get("c", 0)), int(m.get("r", 0)))
		if tb < 0 or int(sim.control[tb]) == s:
			continue
		if bool(sim.scored.get("%d_%d" % [s, tb], false)):
			continue
		# 只兜底空战场：有敌军的战场交给策略自己判断得失。
		if not sim.units_in_bf(1 - s, tb).is_empty():
			continue
		return m
	return {}

static func ai_guard_end(sim: Variant, s: int, a: Dictionary) -> Dictionary:
	if String(a.get("type", "")) != "end":
		return a
	var m = sim._free_conquest_move(s)
	return a if m.is_empty() else m

## 这次移动能否在目标战场翻控制并拿分（只用于「只差 1 分」的优先判定）。
static func _move_scores_now(sim: Variant, s: int, a: Dictionary) -> bool:
	var u = sim.unit_by_id(int(a.get("uid", -1)))
	if u.is_empty():
		return false
	var tb = sim.bf_of(int(a.get("c", 0)), int(a.get("r", 0)))
	if tb < 0 or int(sim.control[tb]) == s:
		return false
	if bool(sim.scored.get("%d_%d" % [s, tb], false)):
		return false
	if sim._heur_v(s) >= 2:
		# v2：能不能拿分取决于守军是否真的死光，而不是战力总和领先。
		# 空场（没有守军）时预测返回空字典 —— 走进去就是征服，不能判成 false。
		var fc: Dictionary = sim._ai_forecast_combat(s, tb, u)
		if fc.is_empty():
			return true
		return bool(fc.get("conquer", false))
	var mine = 0
	for x in sim.units_in_bf(s, tb):
		if int(x["uid"]) != int(u["uid"]):
			mine += sim._eff_might(x)
	var enemy = 0
	for x in sim.units_in_bf(1 - s, tb):
		enemy += sim._ai_defender_might(x)
	return mine + sim._eff_might(u) > enemy


## 这次移动若征服，实际能拿多少分：基础 1 分 + 战场上 [已强化] 内瑟斯的
## on_conquer_bonus_score + 艾翁四动物标签的额外 1 分。
## 只用于「差 2/3 分时能否直接终结」的判定；不改变 try_score 的真实结算。
static func _move_conquer_points(sim: Variant, s: int, a: Dictionary) -> int:
	if not sim._move_scores_now(s, a):
		return 0
	var u = sim.unit_by_id(int(a.get("uid", -1)))
	if u.is_empty():
		return 0
	var tb = sim.bf_of(int(a.get("c", 0)), int(a.get("r", 0)))
	if tb < 0:
		return 0
	var pts := 1 + int(sim.kw_of(u).get("on_conquer_bonus_score", 0))
	for x in sim.units_in_bf(s, tb):
		if int(x["uid"]) == int(u["uid"]):
			continue
		var bonus := int(sim.kw_of(x).get("on_conquer_bonus_score", 0))
		pts = maxi(pts, 1 + bonus)
	if sim._has_ivern_all_tags(s):
		pts += 1
	return pts


static func _move_wins_now(sim: Variant, s: int, a: Dictionary, need_pts: int) -> bool:
	return _move_conquer_points(sim, s, a) >= need_pts


## 记录一次主阶段决策（BC 采样与推理共用的历史口径）。
static func note_decision(sim: Variant, a: Dictionary) -> void:
	sim.bc_history.append(a.duplicate(true))
	if sim.bc_history.size() > 64:
		sim.bc_history.pop_front()

## 主阶段决策入口。所有调用方的动作都会进 bc_history（BC 观测的 history 口径与
## tools/export_bc.gd 一致：两侧动作按时间顺序，最多 64 条）。
static func plan_action(sim: Variant, s: int) -> Dictionary:
	var a = sim._plan_action_impl(s)
	if String(sim.phase) == "MAIN" and not a.is_empty():
		sim.note_decision(a)
		sim._trace_decision("M", s, a)
	return a

## AI parity 轨迹：AI_TRACE=<file> 时逐决策追加一行（主阶段 + 待决）。
## 训练 actor 与游戏内 selfplay 共用同一格式，可直接 diff 定位分叉。
static func _trace_decision(sim: Variant, kind: String, s: int, a: Dictionary, idx: int = -1) -> void:
	var path = OS.get_environment("AI_TRACE")
	if path == "":
		return
	var usig: Array = []
	for u in sim.units:
		usig.append("%d:%s:%d:%s:%d:%d" % [int(u["uid"]), String(u["cid"]),
			int(u["side"]), sim.loc_of(u), sim._eff_might(u), int(u.get("damage", 0))])
	usig.sort()
	var line = "%s|s%d|t%d|cur%d|sc%d:%d|hand=%s|ctl=%s|u=%s|idx=%d|a=%s" % [
		kind, s, sim.turn, sim.side, int(sim.ps[0]["score"]), int(sim.ps[1]["score"]),
		",".join(sim.ps[s]["hand"]), str(sim.control), ",".join(usig), idx,
		JSON.stringify(a)]
	var f: FileAccess = FileAccess.open(path, FileAccess.READ_WRITE)
	if f == null:
		f = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	f.store_line(line)
	f.close()

static func _plan_action_impl(sim: Variant, s: int) -> Dictionary:
	if sim.winner != -1:
		return {"type": "end"}
	# PPO 外部策略（tools/ppo_actor.gd）：主阶段第一优先。
	if sim.external_policy.is_valid() and String(sim.phase) == "MAIN":
		var ext: Variant = sim.external_policy.call(sim, s)
		if ext is Dictionary and not (ext as Dictionary).is_empty():
			return sim.ai_guard_end(s, sim.ai_guard_move(s, sim.ai_guard_legion(s, ext as Dictionary)))
	# 克隆策略（纯 BC / PPO 导出策略）：DecisionInterface 观测 + 选项打分（只在主阶段接管）。
	if String(sim.ai_strength_for(s)) in ["bc", "ppo", "league"]:
		var bs = sim._bc_script()
		if bs != null and bs.active(sim, s):
			var bc_a: Dictionary = bs.pick(sim, s, sim.bc_history)
			if not bc_a.is_empty():
				# 联赛档 PIMC：攻击宣言重排。BC/PPO 先出首选，再用信念世界回放
				# 比较「首选 + 走位候选」，让手牌信念真正进入攻击决策。
				if String(sim.ai_strength_for(s)) == "league" and sim._pimc_league_on() \
						and sim._pimc_attack_on():
					var pimc_s = sim._pimc_script()
					if pimc_s != null and not pimc_s.busy():
						var cands: Array = sim._pimc_attack_candidates(s, bc_a)
						if cands.size() > 1:
							var pimc2 = pimc_s.new()
							var rr: Dictionary = pimc2.choose_main(sim, s, cands, 0, 2, 180)
							if not rr.is_empty():
								bc_a = cands[int(rr["idx"])] as Dictionary
				var bc_final: Dictionary = sim.ai_guard_end(s, sim.ai_guard_move(s, sim.ai_guard_legion(s, bc_a)))
				if OS.get_environment("BC_DEBUG") == "1" and sim._dbg_final < sim._bc_debug_cap():
					sim._dbg_final += 1
					print("[FINAL] s=", s, " pick=", bc_a, " final=", bc_final)
				return bc_final
	# 学习型打分器：在启发式候选里重排（若有权重）。
	if sim.PolicyScorer.active(sim, s):
		var pol: Dictionary = sim.PolicyScorer.pick(sim, s, sim.enumerate_actions(s))
		if not pol.is_empty():
			# 训练型会自己挑动作：同样兜底「剥夺对手唯一据守点」的进攻 + 空场抢分。
			return sim.ai_guard_end(s, sim.ai_guard_move(s, sim.ai_guard_legion(s, pol)))
	# 搜索老师（search 档）：在全部候选上做 1 层前瞻，只有明显优于启发式才覆盖。
	if String(sim.ai_strength_for(s)) == "search" and not sim._search_active:
		var sa: Dictionary = _ai_search_choice(sim, s)
		if not sa.is_empty():
			return sim.ai_guard_end(s, sim.ai_guard_move(s, sim.ai_guard_legion(s, sa)))
	# 启发式决策期间局面冻结 → 打开 _eff_might 缓存（决策结束立刻关闭）。
	sim._might_memo.clear()
	sim._move_sums_cache.clear()
	sim._move_scored_cache.clear()
	sim._move_buff_ctx = {}
	sim._threat_memo.clear()
	sim._fc_might.clear()
	sim._aura_memo.clear()
	sim._gear_unit_memo.clear()
	sim._might_memo_on = true
	var act: Dictionary = sim._plan_action_heuristic(s)
	# v2：走位再做一次「应用后局面」复核（应用前先关掉规划缓存，避免跨快照脏读）。
	var move_cands: Array = []
	# v3：走位再做一次「应用后局面」复核（最贵的一档，低延迟场景不要开）。
	if (sim._heur_v(s) == 3 or sim._heur_v(s) >= 5) and not sim._search_active:
		if String(act.get("type", "")) == "move":
			move_cands = sim._plan_scored_moves(s)
	sim._might_memo_on = false
	if move_cands.size() > 1:
		var refined: Dictionary = _ai_search_move_best(sim, s, act, move_cands)
		if not refined.is_empty():
			act = refined
	# BC 守卫：老师动作在 BC 的 top-2 内就保持老师，否则用 BC 首选。
	# 「标准」= guard（bc_model_dg），bcg 是它的旧名（无头评估/固定锚点仍用）。
	# 缺权重时 pick_guarded 返回空字典，自动回落上面的启发式。
	# 注意：normal 保持纯启发式，数据管线（BC 导出/自对弈）的默认值不受影响。
	if String(sim.ai_strength_for(s)) in ["bcg", "guard"]:
		var bp = sim._bc_script()
		if bp != null:
			var g: Dictionary = bp.pick_guarded(sim, s, sim.bc_history, act, 2)
			if not g.is_empty():
				return sim.ai_guard_legion(s, sim.ai_guard_move(s, g))
	# 权能之座征服顺序：启发式老师也要会「先占别的，再回来拿抽牌」。
	var defer_act: Dictionary = _ai_defer_draw_conquest(sim, s, act)
	if not defer_act.is_empty():
		act = defer_act
	return sim.ai_guard_legion(s, act)

## 搜索老师的静态评估（从 s 视角）：分数 > 控制 > 场面战力 > 手牌/法力 > 节奏。
static func _search_eval(sim: Variant, s: int) -> float:
	if int(sim.winner) == s:
		return 1e9
	if int(sim.winner) == 1 - s:
		return -1e9
	var v = float(int(sim.ps[s]["score"]) - int(sim.ps[1 - s]["score"])) * 100.0
	var ctrl = 0
	for b in [0, 1]:
		if int(sim.control[b]) == s:
			ctrl += 1
		elif int(sim.control[b]) == 1 - s:
			ctrl -= 1
	v += float(ctrl) * 12.0
	if sim._heur_v(s) >= 2:
		# v2：场面按「单位价值」估，而不是单纯战力（引擎/关键单位更值钱）。
		var vo = 0.0
		var vf = 0.0
		for u in sim.units:
			var ubf = sim.bf_of(int(u["col"]), int(u["row"]))
			var uv = sim._ai_unit_value(u) * (1.0 if ubf >= 0 else 0.35)
			if int(u["side"]) == s:
				vo += uv
			else:
				vf += uv
		v += (vo - vf) * 1.2
		v += float((sim.ps[s]["hand"] as Array).size()
			- (sim.ps[1 - s]["hand"] as Array).size()) * 1.5
		v += float(sim.available_energy(s) - sim.available_energy(1 - s)) * 0.5
		if int(sim.side) != s:
			v -= 4.0
		return v
	var mo = 0.0
	var mf = 0.0
	for u in sim.units:
		var ubf = sim.bf_of(int(u["col"]), int(u["row"]))
		var m = float(sim._eff_might(u)) * (1.0 if ubf >= 0 else 0.4)
		if int(u["side"]) == s:
			mo += m
		else:
			mf += m
	v += (mo - mf) * 3.0
	v += float((sim.ps[s]["hand"] as Array).size()
		- (sim.ps[1 - s]["hand"] as Array).size()) * 1.5
	v += float(sim.available_energy(s) - sim.available_energy(1 - s)) * 0.5
	# 结束回合 = 把下一步让给对手；给一个小的 tempo 代价，避免搜索乱 end。
	if int(sim.side) != s:
		v -= 4.0
	return v

## 搜索老师：枚举 → 逐个 snapshot/apply/评估 → 只有明显更优才覆盖启发式。
## 成本约 1.8ms/候选（离线老师可接受）；游戏中只有 search 档会走这里。
static func _ai_search_choice(sim: Variant, s: int) -> Dictionary:
	if sim._search_active:
		return {}
	var acts: Array = sim.enumerate_actions(s)
	if acts.size() <= 1:
		return {}
	var base_a: Dictionary = sim._plan_action_heuristic(s)
	# 只在「走位/进攻」上做前瞻：法术/装备/出牌的静态评估不可靠，
	# 2026-11-25 A/B 实测全动作搜索对控制类卡组是负收益。
	if String(base_a.get("type", "")) != "move":
		return base_a
	var cands: Array = []
	for a in acts:
		if String((a as Dictionary).get("type", "")) == "move":
			cands.append(a)
	if cands.size() <= 1:
		return base_a
	sim._search_active = true
	var snap = sim.capture_snapshot()
	var rs = sim.rng.state
	var base_v = -1e18
	sim.apply_action(base_a.duplicate(true))
	base_v = _search_eval(sim, s)
	sim.restore_snapshot(snap)
	sim.rng.state = rs
	var best_v = -1e30
	var best_a: Dictionary = {}
	for a in cands:
		sim.restore_snapshot(snap)
		sim.rng.state = rs
		sim.apply_action((a as Dictionary).duplicate(true))
		var av = _search_eval(sim, s)
		if av > best_v:
			best_v = av
			best_a = a
	sim.restore_snapshot(snap)
	sim.rng.state = rs
	sim._search_active = false
	if best_a.is_empty() or best_v <= base_v + sim.AI_SEARCH_MARGIN:
		return base_a
	return best_a

## v2：对已选定的走位做一次「应用后局面」复核（候选来自 _plan_scored_moves，
## 复用启发式刚算好的排序，不再重复枚举全部动作枚举）。
## 只在前 4 个候选上做；只有明显更优才覆盖。
static func _ai_search_move_best(sim: Variant, s: int, base_a: Dictionary, scored: Array) -> Dictionary:
	if sim._search_active or scored.size() <= 1:
		return base_a
	var cands: Array = []
	for i in range(mini(4, scored.size())):
		cands.append((scored[i] as Dictionary).get("a", {}))
	if cands.is_empty():
		return base_a
	sim._search_active = true
	var snap: Dictionary = sim.capture_snapshot()
	var rs: int = sim.rng.state
	sim.apply_action(base_a.duplicate(true))
	var base_v: float = _search_eval(sim, s)
	sim.restore_snapshot(snap)
	sim.rng.state = rs
	var best_v = -1e30
	var best_a: Dictionary = {}
	for a in cands:
		sim.restore_snapshot(snap)
		sim.rng.state = rs
		sim.apply_action((a as Dictionary).duplicate(true))
		var av: float = _search_eval(sim, s)
		if av > best_v:
			best_v = av
			best_a = a
	sim.restore_snapshot(snap)
	sim.rng.state = rs
	sim._search_active = false
	if best_a.is_empty() or best_v <= base_v + sim.AI_SEARCH_MARGIN:
		return base_a
	return best_a

static func _plan_action_heuristic(sim: Variant, s: int) -> Dictionary:
	if sim.winner != -1:
		return {"type": "end"}
	# 僵局破局：连续多回合无进展时，无视常规风险模型强制进攻一次。
	# 否则双方会一直「挂机等对方送」，RL 也会学成缩头乌龟。
	var stalled_n = maxi(sim.no_progress_turns, sim.no_score_turns)
	if sim.force_attack_after > 0 and stalled_n >= sim.force_attack_after:
		var forced: Dictionary = sim._ai_forced_attack(s)
		if not forced.is_empty():
			sim.forced_attacks += 1
			sim.log_line("⚔ 连续 %d 回合无进展 → %s 强制进攻打破僵局" % [
				stalled_n, sim.side_name(s)], "sys")
			return forced
	# 0) 铺场优先思路：先有单位再考虑打架（法术/装备/进攻全部让路）。
	var establish = sim._ai_establish(s)
	# 1ab) 英雄槽 = 额外的固定手牌：能出就优先拍（每局一次的高质量核心单位）。
	#  必须排在下面的「1) 出牌」之前：旧实现放在出牌之后，AI 手里只要有能打的
	#  普通单位就一直 return play、把能量花光，英雄永远轮不到（5 局里 3 局整局
	#  没出英雄）。人类玩家的英雄是核心战力，先落场再由普通牌补位更合理。
	#  不要加回合门槛：后手首回合召出 3 枚符能（RUNES_PER_TURN+1），正好拍得起
	#  3 费英雄；旧的 own_turn_number >= 2 会让后手 3 费明明拍得起却空过。先手首
	#  回合只有 2 费，费用本身就会挡住 3 费英雄，无需额外 T 门槛。
	if sim.hero_block_reason(s) == "":
		# 反应/伏击英雄（雷恩加尔等）：能直接打到有敌方单位的战场就先跳进去，
		# 不要一律先拍基地等一回合。打不过时 _ai_deploy_col 会回基地。
		var hero_jump: Dictionary = sim._ai_hero_deploy(s)
		if not hero_jump.is_empty():
			return hero_jump
		return {"type": "hero", "col": sim._first_deploy_col(s), "row": sim.DEPLOY[s]}
	# 1) 出牌：按 战力/费用 性价比逐张打出，落点按余量选战场
	# v4：下回合反应费保留（没有危险时恒为 0）。
	# 沙漠皇帝：还要给「一件武装 + [T] 召兵」留法力，不能先把单位/法术铺满。
	var mana_reserve = maxi(sim._ai_mana_reserve(s), sim._ai_azir_combo_reserve(s))
	if int(sim.plays_this_turn[s]) < sim.AI_PLAYS_FUSE:
		# [鼓舞] 序曲：手里有新兵这类「打出过其他牌才减费」的单位时，
		# 先用一张便宜牌点亮，再打它；不要裸拍吃满费。
		var legion_a: Dictionary = sim._ai_legion_setup(s, not establish)
		if not legion_a.is_empty():
			return legion_a
		var p: Dictionary = sim.ps[s]
		var hand: Array = p["hand"]
		# 手牌有「印」（0 费、[T] 产符能）且有需要符能的单位 → 先打印，
		# 再用印的 [T] 付符能，而不是先打单位再回收符文（维护者口径）。
		var seal_hi = sim._ai_seal_in_hand(s)
		if seal_hi >= 0:
			var need_pw_unit = false
			for i in range(hand.size()):
				var ucid = String(hand[i])
				if sim.is_spell(ucid):
					continue
				var uc: Dictionary = sim.cards.get(ucid, {})
				if sim.primary_type(uc) != sim.CT_UNIT:
					continue
				if int(uc.get("power", 0)) <= 0:
					continue
				if sim.available_energy(s) - sim.unit_energy_cost(s, ucid) >= mana_reserve:
					need_pw_unit = true
					break
			if need_pw_unit and sim._ai_gear_ok(s, String(hand[seal_hi])):
				return {"type": "gear", "hi": seal_hi}
		var best = -1
		var best_ratio = -1.0
		for i in range(hand.size()):
			var cid = String(hand[i])
			var c_t: Dictionary = sim.cards.get(cid, {})
			# 装备走下面的 1c 分支；这里返回 "play" 会与 enumerate_actions 的
			# "gear" 候选不一致，BC 标签会找不到对选项。
			if sim.is_spell(cid) or sim.primary_type(c_t) == sim.CT_GEAR or not sim.can_play_for(s, cid):
				continue
			# [反应]/[伏击] 单位：本回合有战斗机会时留手，不在主阶段先拍基地。
			# 橙狮子狗 sfd-025：应先由别的单位进攻，再在响应窗打到正在进攻的战场。
			if sim._is_react_unit_card(cid) and sim._ai_hold_react_unit(s, cid):
				continue
			var c: Dictionary = sim.cards[cid]
			# 用当前有效费用（含 [鼓舞] 减费）算性价比：点亮鼓舞后，
			# 新兵 4[S]/2 费应排在 4[S]/4 费之前。
			if sim.available_energy(s) - sim.unit_energy_cost(s, cid) < mana_reserve:
				continue
			var ratio = float(int(c.get("might", 0))) \
				/ float(maxi(1, sim.unit_energy_cost(s, cid)))
			# 开局防御：对手后手有 ≤3 费英雄、下回合就能拍 → 优先 2 战力身体，
			# 而不是 0 战力抽牌单位（迅捷蟹 vs 哀哀魄罗，2026-11-26 手评）。
			if sim.own_turn_number(s) <= 2 and sim._ai_opp_hero_soon(s):
				var cm = int(c.get("might", 0))
				if cm >= 2 and sim.unit_energy_cost(s, cid) <= 2:
					ratio += 0.30
				elif cm <= 0:
					ratio -= 0.10
			# [伏击] 单位（卡兹克）：手里还有别的单位可先上场时，优先留手伏击，
			# 而不是当普通单位直接拍。另一个单位进战场后再在响应窗打出。
			if sim._is_react_unit_card(cid) and sim._hand_has_other_unit(s, cid):
				ratio -= 0.30
			# 通用效果估值：同费同战力时按 ops 强弱排序（大鸟减费、抽牌、伤害等）。
			ratio += sim.DeckAI.effect_bias(sim, s, cid)
			ratio += sim._ai_combo_debuff_bonus(s, cid)
			if sim.DeckAI.enabled_for(sim, s):
				ratio += sim.DeckAI.play_bias(sim, s, cid)
			if ratio > best_ratio:
				best_ratio = ratio
				best = i
		if best >= 0:
			return {"type": "play", "hi": best, "col": sim._ai_deploy_col(s, sim.cards[String(hand[best])])}
	# 1a2) 分数判断：能直接拿分（含 [已强化] 内瑟斯 / 艾翁的额外分）时，
	# 能翻控制拿分的移动优先于法术/装备。6→8 这类两分斩杀必须在这里识别。
	var need_pts: int = sim.win_score() - int(sim.ps[s]["score"])
	if need_pts > 0 and need_pts <= 3:
		for mv in sim._ai_move_actions(s, 3):
			if _move_wins_now(sim, s, mv as Dictionary, need_pts):
				return mv
	# 只差 1 分时保持旧口径：任何能拿分的移动都优先（不要求额外分）。
	if need_pts == 1:
		for mv in sim._ai_move_actions(s, 3):
			if sim._move_scores_now(s, mv as Dictionary):
				return mv
	# 1a3) 单位 [T] 主动技：按真实局面 payoff 估值，只在高收益时发动。
	# 放在「有可铺单位先铺场」和「直接拿分移动」之后：不抢发育/不误事，
	# 但排在法术/装备/移动之前，抽牌/得分/解场/眩晕/召回能真正进入决策。
	var unit_skill_a = sim._ai_unit_skill_action(s)
	if not unit_skill_a.is_empty():
		return unit_skill_a
	# 1a4) 卡莎：本回合要打法术前先发动 [T] 拿限法术符能（省符文/补足符能）。
	# 「限装备」的资源（山隐之焰）不在这里发动，排到 1c 装备步骤前（见下）。
	if sim.legend_t_block_reason(s) == "" and sim._legend_t_resource_scope(s) != "gear" \
			and sim._ai_wants_legend_t(s):
		return {"type": "legend_t"}
	# 1b) 法术：伤害只用来击杀，弹回/移回用来解敌方战场单位（铺场阶段让路）
	if not establish and int(sim.plays_this_turn[s]) < sim.AI_PLAYS_FUSE:
		var hs: Array = sim.ps[s]["hand"]
		# 1b-0) 一张全清优先：手里有「一张就能杀 ≥2 个」的伤害牌时先打它，
		# 而不是按手牌顺序先打便宜的单体伤害（射线 1 费杀 1 → 星落 2 费杀 1，
		# 本可一张星落双杀；2026-12-02 手评）。同覆盖取更便宜的。
		var clear_hi = -1
		var clear_cover = 1
		var clear_cost = 99
		for hi_c in range(hs.size()):
			var cid_c = String(hs[hi_c])
			if not sim.is_spell(cid_c) or sim.COUNTER_SPELLS.has(cid_c) \
					or not sim.can_play_for(s, cid_c):
				continue
			var scost_c = int((sim.cards.get(cid_c, {}) as Dictionary).get("energy", 0))
			if sim.available_energy(s) - scost_c < mana_reserve:
				continue
			var cov_c = sim._ai_spell_kill_cover(s, cid_c)
			if cov_c > clear_cover \
					or (cov_c == clear_cover and cov_c >= 2 and scost_c < clear_cost):
				clear_cover = cov_c
				clear_cost = scost_c
				clear_hi = hi_c
		if clear_hi >= 0:
			var sa_c: Dictionary = sim._ai_spell_action(s, clear_hi)
			if not sa_c.is_empty():
				return sa_c
		for hi_s in range(hs.size()):
			var sa: Dictionary = sim._ai_spell_action(s, hi_s)
			if not sa.is_empty():
				var scid_r = String(hs[hi_s])
				var scost_r = int((sim.cards.get(scid_r, {}) as Dictionary).get("energy", 0))
				if sim.available_energy(s) - scost_r < mana_reserve:
					continue
				return sa
	# 1c) 装备：空场不打；多件可选时按效果估值排序（效果强的装备优先）
	# 山隐之焰这类「限装备」的 [A]：确定本回合要打装备了才发动（血手/三相之力/
	# 残暴之力/精灵提灯的装配费 [C] 用得上），法术步骤已经走完，不会被顺手花掉。
	if not establish and int(sim.plays_this_turn[s]) < sim.AI_PLAYS_FUSE:
		if sim.legend_t_block_reason(s) == "" and sim._legend_t_resource_scope(s) == "gear" \
				and sim._ai_wants_legend_t(s):
			return {"type": "legend_t"}
	# 沙漠皇帝：铺场阶段也要先打一件武装点亮 [T]（其余单位可能正为「武装+[T]」留费）；
	# 战场打不过时允许额外铺战力装备（不再死守每回合 1 件）。
	var azir_light = sim._ai_azir_t_pending(s) and sim._ai_azir_more_gear_ok(s)
	var azir_extra = sim._ai_azir_legend(s) and sim._ai_azir_combat_pressure(s) \
		and int(sim.equipment_played_this_turn[s]) > 0
	if (not establish or azir_light or azir_extra) and int(sim.plays_this_turn[s]) < sim.AI_PLAYS_FUSE:
		var hg: Array = sim.ps[s]["hand"]
		var best_g = -1
		var best_gv = -1e30
		for hi_g in range(hg.size()):
			var gcid = String(hg[hi_g])
			if not sim._ai_gear_ok(s, gcid):
				continue
			# 海兽钓钩：翻顶 5 张没有可免费打出的单位 → 不白丢友方单位，跳过
			if gcid == "ogn-242-298" and not sim._ai_harpoon_worth(s):
				continue
			var gv = sim.DeckAI.effect_bias(sim, s, gcid)
			# 奥恩：装备按卡组打法排序。精灵提灯是「精灵偷分 / 残暴+精灵杀人」的
			# 起点，不能因为 effect_bias 把 [瞬息] 当负面就排到魄罗佳肴后面；
			# 唤醒勤务小队时 play_bias 会给到 0.34+，让提灯先落地（2026-12-03 战报）。
			if sim.DeckAI.profile_for(sim, s) == "ornn":
				gv += sim.DeckAI.play_bias(sim, s, gcid)
			if gv > best_gv:
				best_gv = gv
				best_g = hi_g
		if best_g >= 0:
			return {"type": "gear", "hi": best_g}
	# 1d) 单位 [强化]：付得起且有明确战力/关键词收益（放在移动之前，强化后立刻进攻）。
	if not establish:
		var emp_a = sim._ai_empower_action(s)
		if not emp_a.is_empty():
			return emp_a
	# 1e) 基地活跃单位需要战力去打战场敌军：先装配再移动，别裸着上去送。
	if sim._ai_azir_legend(s) and sim._ai_equip_need(s) and sim._ai_has_active_base_ally(s):
		var pre_gu = sim._ai_equip_candidate(s)
		if pre_gu >= 0:
			return {"type": "equip", "gu": pre_gu}
	# 2) 移动：空战场进占优先；有敌军的战场打得过才交战
	var moves: Array = sim._ai_move_actions(s, 1)
	if not moves.is_empty():
		return moves[0]
	# 2a) 主动翻 [待命]：伊芙琳这类「翻出拉人」的伏兵，能拉过来击杀就翻。
	var flip_idx = sim._ai_own_turn_flip_best(s)
	if flip_idx >= 0:
		return {"type": "ambush_flip", "idx": flip_idx}
	# 2b) [装配]：装备区里有付得起的未贴附装备 → 贴到最强友方单位
	#     （战报里的轻灵之靴；放在移动之后，不抢抢分节奏）
	var ge_main = sim._ai_equip_candidate(s)
	if ge_main >= 0:
		return {"type": "equip", "gu": ge_main}
	# 3) [待命]：无事可做时也不是「有就盖」——按价值决定（防守型法术优先）。
	var p2: Dictionary = sim.ps[s]
	var best_amb = -1
	var best_amb_v = sim.AI_AMBUSH_SET_MIN
	for i in range((p2["hand"] as Array).size()):
		if not sim.ambush_card_ok(s, i):
			continue
		var amb_v = sim._ai_ambush_set_value(s, i)
		if amb_v >= best_amb_v:
			best_amb_v = amb_v
			best_amb = i
	if best_amb >= 0:
		return {"type": "ambush_set", "hi": best_amb}
	return {"type": "end"}
