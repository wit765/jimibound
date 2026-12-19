extends RefCounted
## BattleAiMoves（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _compute_move_sums(sim: Variant, s: int) -> Dictionary:
	var n_bf: Variant = 3 if sim.pit_active else 2
	var sum_s = [0, 0, 0]
	var sum_o = [0, 0, 0]
	var sum_o_def = [0, 0, 0]
	var cnt_s = [0, 0, 0]
	for x in sim.units:
		var xb: Variant = sim.bf_of(int(x["col"]), int(x["row"]))
		if xb < 0 or xb >= n_bf:
			continue
		if int(x["side"]) == s:
			sum_s[xb] += sim._eff_might(x)
			cnt_s[xb] += 1
		else:
			sum_o[xb] += sim._eff_might(x)
			# 被进攻时守军会进入 defending 身份（[坚守]/无极剑圣独守等只在
			# 那时生效）；移动评分用它判断真实对拼结果。
			sum_o_def[xb] += sim._ai_defender_might(x)
	return {"s": sum_s, "o": sum_o, "o_def": sum_o_def, "c": cnt_s}




static func _ai_move_actions(sim: Variant, s: int, top_n: int) -> Array:
	var scored_move_list: Array
	if sim._might_memo_on and sim._move_buff_ctx.is_empty():
		scored_move_list = sim._plan_scored_moves(s)
	else:
		scored_move_list = sim._ai_scored_moves(s)
	var out: Array = []
	for i in range(mini(top_n, scored_move_list.size())):
		out.append((scored_move_list[i] as Dictionary)["a"])
	return out




static func _plan_scored_moves(sim: Variant, s: int) -> Array:
	if sim._might_memo_on and sim._move_scored_cache.has(s):
		return sim._move_scored_cache[s]
	var r: Array = sim._ai_scored_moves(s)
	if sim._might_memo_on:
		sim._move_scored_cache[s] = r
	return r




static func _ai_scored_moves(sim: Variant, s: int, only_uid: int = -1, only_tb: int = -99) -> Array:
	var scored_moves: Array = []
	var my_score: Variant = int(sim.ps[s]["score"])
	var foe_score: Variant = int(sim.ps[1 - s]["score"])
	var win: Variant = sim.win_score()
	var need = win - my_score
	var winning_soon = need <= 1
	var opp_near = foe_score >= win - 2
	var _ms0: Variant = Time.get_ticks_usec() if sim.prof_seg else 0
	var threat: Variant = sim._ai_opp_threat(1 - s)
	var deckai_on: Variant = sim.DeckAI.enabled_for(sim, s)
	# 预计算每处战场的战力总和 / 己方单位数：整次评分期间战场不变，
	# 但每个候选都重新 units_in_bf + _eff_might 扫全场是无头自对弈的最大热点之一。
	var use_cache: bool = sim._might_memo_on and sim._move_sums_cache.has(s)
	var sums: Dictionary
	if use_cache:
		sums = sim._move_sums_cache[s]
	else:
		sums = sim._compute_move_sums(s)
		# buff 试算期间算出的总和含临时增益，不能写回缓存。
		if sim._might_memo_on and sim._move_buff_ctx.is_empty():
			sim._move_sums_cache[s] = sums
	var sum_s: Array = (sums["s"] as Array).duplicate()
	var sum_o: Array = sums["o"]
	# 守军按 defending 身份算出的总战力（含 [坚守] / 无极剑圣独守 +2 等）；
	# 只在真正被进攻时才生效，不能拿平时战力判断这一脚能不能赢。
	var sum_o_def: Array = sums.get("o_def", sum_o)
	var cnt_s: Array = sums["c"]
	# buff 试算走缓存时，只有被 buff 的单位所在战场的己方总战力变化。
	if use_cache and not sim._move_buff_ctx.is_empty():
		var bb: Variant = int(sim._move_buff_ctx.get("bf", -1))
		if bb >= 0:
			sum_s[bb] = int(sum_s[bb]) + int(sim._move_buff_ctx.get("gain", 0))
	sim._pseg("scan:pre", _ms0)
	var _msL: Variant = Time.get_ticks_usec() if sim.prof_seg else 0
	for u in sim.units:
		if int(u["side"]) != s or bool(u["exhausted"]):
			continue
		if only_uid >= 0 and int(u["uid"]) != only_uid:
			continue
		var from_bf: Variant = sim.bf_of(int(u["col"]), int(u["row"]))
		var um: Variant = sim._eff_might(u)
		var leaving_hold: bool = from_bf >= 0 and int(sim.control[from_bf]) == s \
			and int(cnt_s[from_bf]) <= 1
		# 直接走位置制，省掉 reachable() 为每个落点重复 units_in_bf。
		for p in sim.reachable_locs(int(u["uid"])):
			var tb: int = int(p["bf"])
			if only_tb != -99 and tb != only_tb:
				continue
			var warp = tb >= 0 and tb != from_bf
			var tc: Variant = sim.RIFT if tb == 2 else (sim._first_bf_col(tb) if tb >= 0 else sim._first_deploy_col(s))
			var tr: int = sim.BF_ROW if tb >= 0 else int(sim.DEPLOY[s])
			var enemy = 0
			var enemy_def = 0
			var mine = 0
			if tb != -1:
				enemy = int(sum_o[tb])
				enemy_def = int(sum_o_def[tb])
				mine = int(sum_s[tb])
			var v = 0.0
			var controlled: bool = tb >= 0 and int(sim.control[tb]) == s
			var score_here = tb >= 0 \
				and not bool(sim.scored.get("%d_%d" % [s, tb], false))
			var can_score: bool = tb >= 0 and not controlled and score_here
			if tb != -1:
				# 战场收益：抢到/守住有「据守 / 征服」收益的战场（帝柳之林等）。
				# 从对手手里抢 = 取得收益 + 剥夺他的收益，所以翻控制时翻倍。
				var bfv: Variant = sim._ai_bf_value(tb)
				var bfv_take: Variant = bfv * (2.0 if int(sim.control[tb]) == 1 - s else 1.0) \
					if int(sim.control[tb]) != s else 0.0
				if enemy == 0:
					v = 140.0 + (0.5 if warp else 0.0)
					if can_score:
						# 得分节奏：能拿分的落点优先；只差 1 分时一锤定音
						v += 60.0 + (80.0 if winning_soon else 0.0)
					v += bfv_take
				else:
					var fight_power = mine + um
					var deny_hold: Variant = int(sim.control[tb]) == 1 - s and sim._ai_holds_only(1 - s, tb)
					if sim._heur_v(s) >= 2:
						# v2：按真实伤害分配预测这次进攻（谁真的会死、战场会不会易手），
						# 不再用「战力总和差」当胜负判据。
						var fc: Dictionary = sim._ai_forecast_combat(s, tb, u)
						var trade = float(fc.get("trade", 0.0))
						if bool(fc.get("conquer", false)):
							v = 100.0
							# 只有「打得过」的进攻才叠加征服得分奖励；
							# 打不过的团不能因为「赢了能得分」就变成好棋。
							if can_score:
								v += 70.0 + (100.0 if winning_soon else 0.0)
							# 打穿对手唯一控制的战场 = 同时掐掉他下个开始阶段的据守分。
							# 剥夺分与我们自己的得分同价，否则「空场征服 200」会永远压过
							# 一场稳赢的进攻（战报 2026-11-19 T5：大鸟装刀活跃后去了空场 A，
							# 放任卡莎在 B 据守，白送对手 1 分）。
							if deny_hold:
								v += 55.0
							v += bfv_take
							# 征服但打光了自己的单位：按损失打折（换关键战场仍划算）。
							v -= float(fc.get("my_loss", 0.0)) * 0.6
						else:
							# 拿不下战场：只按交换价值估值（换掉对手更贵的单位才打）。
							v = trade * 0.9
							if deny_hold and trade > 0.0:
								v += 30.0
							# 守军仍在 → 我方残兵被召回基地，损失一次行动节奏。
							v -= float(fc.get("recall_n", 0)) * 10.0
							# 对手留有费用/手牌：反应牌能把接近的交换翻成亏本。
							v -= threat * 14.0
							# 对手无威胁时允许「一换一」的平手团（旧行为：4 撞 4+4）。
							if threat < 0.5 and trade >= -1.0:
								v += 12.0
						# 领先且不需要抢分时，不做亏本交换
						if not opp_near and not winning_soon and trade < 0.0:
							v -= 25.0
					else:
						# 威胁折算：对手留有费用/手牌时，同等战力不轻易开团
						var margin = float(fight_power - enemy_def) - threat * 0.6
						if margin > 0.0:
							v = 100.0
							# 只有「打得过」的进攻才叠加征服得分奖励；
							# 打不过的团不能因为「赢了能得分」就变成好棋。
							if can_score:
								v += 70.0 + (100.0 if winning_soon else 0.0)
							# 打穿对手唯一控制的战场 = 同时掐掉他下个开始阶段的据守分。
							# 剥夺分与我们自己的得分同价，否则「空场征服 200」会永远压过
							# 一场稳赢的进攻（战报 2026-11-19 T5：大鸟装刀活跃后去了空场 A，
							# 放任卡莎在 B 据守，白送对手 1 分）。
							if deny_hold:
								v += 55.0
							# 战力必须真的高过守军才会翻控制，平手不加战场收益。
							if fight_power > enemy_def:
								v += bfv_take
							# 领先且不需要抢分时，不做亏本交换
							if not opp_near and not winning_soon and margin < 2.0:
								v -= 25.0
						else:
							# margin <= 0：双方同时吃满伤害。margin == 0 会双亡且不会
							# 翻控制（拿不到征服/据守分），不能按「稳赢 + 得分」估值；
							# 只有换掉对手唯一据守点时才保留一点价值。
							v = margin * 10.0
							if margin >= 0.0 and deny_hold:
								v += 30.0
							# 平手/打不过还会丢掉自己控制的战场 → 明确扣分。
							if margin >= 0.0 and int(sim.control[tb]) == s:
								v -= 30.0
				# 蓝莉莉娅换家线：本体冲进战场后，用镜中幻影把基地 [瞬息] 精灵
				# 换上来，配合起点精灵 + 远见面具在这一场战斗里翻盘。
				# 只在手里真有镜中幻影、付得起、且换完确实能赢时才加这条分。
				var lillia_v: Variant = sim._ai_lillia_swap_attack_value(s, tb, u)
				# 0.0 = 没有镜中幻影换家线；不能拿它覆盖已经为负的亏本进攻分，
				# 否则 2 攻撞 4 攻会被抬回 0，再被噪声抬成正分（战报 2026-11-30）。
				if lillia_v > 0.0 and lillia_v > v:
					v = lillia_v
			else:
				# [瞬息] 单位回基地也会在下个开始阶段必死 → 白送一次移动，
				# 妖姬 0[S] 映像因此会出现「莫名往基地走」。留在战场更有价值。
				if bool(u.get("fleeting", false)):
					continue
				v = 20.0 - float(absi(sim.BF_ROW - tr)) * 6.0
				if winning_soon and leaving_hold:
					v += 30.0
			# 离开己方唯一控制的战场 = 可能丢掉下个开始阶段的据守分；
			# 有据守收益的战场（帝柳之林等）额外不舍得走。
			if leaving_hold and tb != from_bf:
				v -= 45.0 + (55.0 if winning_soon else 0.0) \
					+ maxf(0.0, sim._ai_bf_value(from_bf))
			if sim.ai_move_noise > 0.0:
				v += float(sim.rng.randi_range(0, 2)) * sim.ai_move_noise
			# 卡组专用 AI：按笔记的据分纪律 / 对局类型给落点加减分
			if deckai_on:
				v = sim.DeckAI.adjust_move(sim, s, int(u["uid"]), tb, v)
			# 明显亏本的进攻直接不列为候选（AI 宁可结束回合，也不送人头）
			if v <= 0.0:
				continue
			scored_moves.append({"v": v, "a": {"type": "move", "uid": int(u["uid"]),
				"c": tc, "r": tr}})
	sim._pseg("scan:loop", _msL)
	scored_moves.sort_custom(func(x, y): return float(x["v"]) > float(y["v"]))
	return scored_moves


