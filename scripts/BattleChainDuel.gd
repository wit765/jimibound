extends RefCounted
## BattleChainDuel（从 BattleTriggers.gd 拆分，2026-12-11）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态。

static func _resolve_counter_item(sim: Variant, item: Dictionary) -> void:
	sim.BATTLE_CHAIN.resolve_counter_item(sim, item)


## 实现见 BattleChain。




static func _resolve_counter_item_effect(sim: Variant, item: Dictionary) -> void:
	sim.BATTLE_CHAIN.resolve_counter_item_effect(sim, item)


## 340 结算后的后续判定：340.3 有待处理项 → 步骤 1；340.4 链非空 → 最新项控制者
## 获得优先行动权 → 步骤 2；340.2 链空 → 开环继续（对决期间焦点轮转 340.2.a）。




static func _after_resolution(sim: Variant, item: Dictionary) -> void:
	if sim.winner != -1:
		sim.spell_chain.clear()
		sim.deferred_trigger_items.clear()
		sim.pending_death_triggers.clear()
		sim._end_duel()
		return
	sim._scan_strong_units()
	if not sim.spell_chain.is_empty():
		# 父链项已结算完、只因结算过程中生成的子链项还压在上面才留栈：
		# 不再给它开让过窗（否则挑完牌后还要对一个空技能反复让过），直接出栈。
		if bool((sim.spell_chain.back() as Dictionary).get("resolving", false)):
			sim._chain_tick()
			return
		# 340.3：本引擎所有链项均即时确认，不存在待处理项 → 直接 340.4
		sim.pass_count = 0
		sim.grant_priority(int((sim.spell_chain.back() as Dictionary).get("side", sim.side)))
		sim._advance_cycle()
		return
	sim._after_chain_empty(item)
	if sim.spell_chain.is_empty():
		sim._flush_deferred_triggers()
		# 帝国谕令：战斗伤害触发的摧毁结算完 → 继续被挂起的战斗结果判定。
		sim._resume_decree_combat_if_ready()


## 帝国谕令挂起中的战斗：链/触发/待决全部清空后恢复结算。
## 链变空可能发生在 _chain_tick 内部（最后一项刚出栈），所以这里也要主动检查一次。




static func _resume_decree_combat_if_ready(sim: Variant) -> bool:
	if sim._combat_resume.is_empty() \
			or not bool(sim._combat_resume.get("_resume_after_decree", false)):
		return false
	if not sim.spell_chain.is_empty() or not sim.deferred_trigger_items.is_empty():
		return false
	if not sim.pending_target.is_empty() or not sim.pending_counter.is_empty() \
			or not sim.pending_peek.is_empty() or not sim.pending_damage.is_empty() \
			or sim.winner != -1:
		return false
	var dr: Variant = sim._combat_resume
	sim._combat_resume = {}
	sim._finish_showdown(dr, [])
	return true


## 340.2：结算链为空 → 开环继续。法术对决期间焦点按回合顺序传给下一名玩家
##（340.2.a），该玩家同时获得优先行动权（313.2），可续招或让过结束对决。
## FAQ 59：链清空后的收尾属于 RESOLVE 阶段；清理等到外层阶段退出后再泵。




static func _after_chain_empty(sim: Variant, item: Dictionary) -> void:
	if not sim.ui_reactions:
		sim._after_chain_empty_impl(item)
		return
	sim._fepr_enter(sim.FeprStage.RESOLVE)
	sim._after_chain_empty_impl(item)
	sim._fepr_exit()






static func _after_chain_empty_impl(sim: Variant, item: Dictionary) -> void:
	# 链清空 → 先补算控制权（结算期间单位死亡/移走造成的翻转，结算管线本身
	# 不重算——星落打死卡莎后 control 仍是旧归属），再移除已失守战场上的
	# 待命牌（468.5.c）。此前 control 过期导致清理条件不成立，待命牌要拖到
	# 回合结束才消失（2026-11-18 战报现场）。
	# 这里是明确的「链已清空」结算点，显式允许失守；不能依赖自动门禁
	# （_after_chain_empty 外层仍处于 FEPR RESOLVE）。
	sim.recompute_control(1)
	sim._cleanup_lost_control_ambush()
	# 链清空后补结算被挂起的进攻：战斗胜利的征服分在这里才真正判定。
	if not sim.pending_attack.is_empty():
		sim._finish_pending_attack()
	# 「对决在此处开始」触发链结算完 → 补上原本被触发挂起的开环询问。
	if not sim._duel_open_resume.is_empty() and sim.duel_active \
			and not sim.pending_combat_showdown.is_empty():
		var rs: Variant = sim._duel_open_resume
		sim._duel_open_resume = {}
		sim._ask_combat_duel(int(rs.get("atk", sim.side)),
			"进入方" if bool(rs.get("noncombat", false)) else "进攻方")
		return
	if sim.duel_active and not bool(item.get("from_trigger", false)):
		sim.grant_focus(sim.next_player(int(item.get("side", sim.side))))
		sim.pass_count = 0
		sim.log_line("  340.2.a 结算链清空 → 焦点传给 %s（同时获得优先行动权，313.2）" % [
			sim.side_name(sim.focus_side)], "sys")
		sim._advance_duel_open()
	else:
		# 链是在战斗法术对决结束后才清空的（死亡触发/结算期触发）：
		# duel_active 已为 false，但 pending_combat_showdown 还在。直接
		# _end_duel 会把 showdown 留成半空，之后每次 end_turn 都被
		# 「还有战斗/伤害分配未结算」挡住（2026-11-21 seed 770135 卡死）。
		if not sim.pending_combat_showdown.is_empty():
			sim._resolve_duel_after_both_passed()
			return
		sim._end_duel()
	# 323.8：链结算后若出现「双方单位同处一个战场」→ 战斗待发生。
	sim._scan_contested_battles()
	# 当前战斗/对决彻底收尾 → 处理排队中的「战斗待发生」。
	sim._process_pending_battles()
	# 巨神峰唤符已上链：链清空 → 继续「回合结束」的后半段（Ending / 交给下一位玩家）。
	if sim._end_turn_resume >= 0 and sim.spell_chain.is_empty() and sim.pending_counter.is_empty() \
			and not sim._battle_in_progress() and sim.pending_battles.is_empty() \
			and sim.pending_damage.is_empty() and sim.pending_combat_showdown.is_empty():
		sim._end_turn_resume = -1
		sim._end_turn_finish()


## 法术对决开环（310.3）：只有焦点持有者可自决行动（313.1）。可打出 [迅捷]/[反应]
## 法术续招，或让过结束对决。




static func _advance_duel_open(sim: Variant) -> void:
	var s: Variant = sim.priority_side
	if s < 0 or sim.winner != -1:
		sim._end_duel()
		return
	# 战斗开始的法术对决：无论有没有牌都依次询问（进攻方 → 防守方）
	if not sim.pending_combat_showdown.is_empty():
		var atk_c: Variant = int(sim.pending_combat_showdown.get("atk", -1))
		sim._ask_combat_duel(s, "进攻方" if s == atk_c else "防守方")
		return
	var opts: Variant = sim._duel_open_options(s)
	if opts.is_empty() or sim._ai_side_of(s):
		if not opts.is_empty():
			sim.log_line("  AI %s 让过 → 法术对决结束" % sim.side_name(s), "sys")
		sim._end_duel()
		return
	sim._open_cycle_window(s, opts, "duel_open")


## 战斗开始 → 法术对决：先问进攻方，再问防守方，双方让过后继续战斗结算。
## 实现见 BattleChain。




static func _start_combat_duel(sim: Variant, bf: int, atk: int) -> void:
	sim.BATTLE_CHAIN.start_combat_duel(sim, bf, atk)


## 非战斗法术对决（316.8.b.1 / 344.2）：单位进入未控制的空战场时开启。
## 返回 true = 对决已开启，控制权与计分推迟到 decline_counter 双方让过后
##（348.2.a：只剩某一方单位且其尚未控制该战场 → 确立控制并按征服计分）。
## control_before 必须由调用方传入「进入前」的归属：编队同时移动时逐单位
## cleanup() 会提前 recompute_control()，这里再读 control[bf] 会读到进入后的值，
## 导致对决结束按「本就是你控制的」跳过征服分（2026-11-24 战报）。




static func _start_noncombat_duel(sim: Variant, bf: int, atk: int, control_before: int = -999) -> bool:
	if not (sim.ui_reactions and sim.pending_combat_showdown.is_empty() \
			and sim.spell_chain.is_empty() and sim.pending_counter.is_empty() \
			and sim.pending_target.is_empty() and sim.pending_peek.is_empty() \
			and sim.pending_discard.is_empty() and sim.winner == -1):
		return false
	var ctrl_before: Variant = int(sim.control[bf]) if control_before == -999 else control_before
	sim.pending_combat_showdown = {"bf": bf, "atk": atk,
		"control_before": ctrl_before, "noncombat": true}
	sim._combat_duel_asked_defender = false
	sim._duel_open_passed = {}
	sim.duel_active = true
	sim.focus_side = atk       # 345：令战场进入争夺的玩家获得焦点
	sim.priority_side = atk
	sim.pass_count = 0
	sim.spell_chain.clear()
	sim.log_line("⚔ 单位进入未控制的空战场 → 非战斗法术对决：先问进入方 %s 是否打出 [迅捷]/[反应]" % [
		sim.side_name(atk)], "sys")
	# 「对决在此处开始」触发（黛安娜）：进入方若把黛安娜打进这块空战场，
	# 她此刻就在「此处」→ 触发先上链，链结算完再进入开环询问。
	var tci: Variant = sim._duel_start_trigger_items()
	if not tci.is_empty() and sim._use_trigger_chain() \
			and not sim._chain_busy and sim.pending_counter.is_empty():
		sim._duel_open_resume = {"atk": atk, "noncombat": true}
		sim._place_trigger_items(tci)
		return true
	sim._ask_combat_duel(atk, "进入方")
	return true


## 向一方打开「是否打法术」的确认窗（零选项也问；AI 自动让过）。
## 实现见 BattleChain。




static func _ask_combat_duel(sim: Variant, s: int, who: String) -> void:
	sim.BATTLE_CHAIN.ask_combat_duel(sim, s, who)


## 法术对决里 AI 选法术：只为「赢下这场战斗」交牌（维护者口径 2026-11-27）。
##   · 已经领先 → 不打；
##   · 落后/平手 → 优先选「能翻盘且费用最低」的最小效果；
##   · 单张翻不了 → 先打收益最大的一张，链结算后下一轮对决继续补，
##     直到翻盘 / 没牌 / 没费用（不设每场 1 张的上限）。
## 保留一个很高的安全阀，防止链/费用异常时空转；正常资源会先耗尽。




static func _ai_pick_duel_spell(sim: Variant, s: int, opts: Array) -> int:
	if sim.pending_combat_showdown.is_empty():
		return -1
	if bool(sim.pending_combat_showdown.get("noncombat", false)):
		return -1
	var bf: Variant = int(sim.pending_combat_showdown.get("bf", -1))
	if bf < 0:
		return -1
	var key = "ai_casts_%d" % s
	if int(sim.pending_combat_showdown.get(key, 0)) >= 12:
		return -1
	var mine = 0
	var foe = 0
	for u in sim.units_in_bf(s, bf):
		mine += sim._eff_might(u)
	for u in sim.units_in_bf(1 - s, bf):
		foe += sim._eff_might(u)
	if mine > foe:
		return -1   # 已经能赢：不浪费牌
	var best_win = -1
	var best_win_cost = 1 << 30
	var best_win_after = 1 << 30
	var best_partial = -1
	var best_partial_v = 0.0
	var best_partial_cost = 1 << 30
	for o in opts:
		var hi = int(o.get("hi", -1))
		# [灵便] 装备：能靠 +might 翻盘时作为候选（护手/长剑等战斗 trick）。
		if bool(o.get("gear", false)):
			var gcid = String(o.get("cid", ""))
			var gv: Variant = sim._ai_flex_gear_react_value(s, gcid)
			if gv > 0.0:
				var gcost = int(o.get("energy", 0))
				var gafter: Variant = mine + int(sim.eff_of(gcid).get("equipped_might_plus", 0))
				if gcost < best_win_cost \
						or (gcost == best_win_cost and gafter < best_win_after):
					best_win = hi
					best_win_cost = gcost
					best_win_after = gafter
			continue
		var plan: Variant = sim._ai_duel_spell_plan(s, hi, bf, mine, foe)
		if plan.is_empty():
			continue
		var after = int(plan.get("after", mine))
		var cost = int(plan.get("cost", 0))
		var val = float(plan.get("value", 0.0))
		if bool(plan.get("win", false)):
			# 能翻盘：费用最低优先；同费用取「刚好过线」的（最小效果）。
			if cost < best_win_cost \
					or (cost == best_win_cost and after < best_win_after):
				best_win = hi
				best_win_cost = cost
				best_win_after = after
		elif val > 0.0 and (val > best_partial_v or
				(val == best_partial_v and cost < best_partial_cost)):
			# 单张翻不了：先补收益最大（同收益取更便宜）的一张，下一轮继续。
			best_partial = hi
			best_partial_v = val
			best_partial_cost = cost
	var pick = best_win if best_win >= 0 else best_partial
	if pick < 0:
		return -1
	sim.pending_combat_showdown[key] = int(sim.pending_combat_showdown.get(key, 0)) + 1
	return pick


## 一张对决法术的「结算后战力」预估：只为了判断能不能翻盘 / 是不是最小效果。
## 返回 {win, after, foe_after, cost, value}；空 = 这张牌在这场战斗里没用。




static func _ai_duel_spell_plan(sim: Variant, s: int, hi: int, bf: int, mine: int, foe: int) -> Dictionary:
	var hand: Array = sim.ps[s]["hand"]
	if hi < 0 or hi >= hand.size() or bf < 0:
		return {}
	var cid = String(hand[hi])
	var cc: Dictionary = sim.cards.get(cid, {})
	var cost = int(cc.get("energy", 0)) + int(cc.get("power", 0))
	var after_mine = mine
	var after_foe = foe
	var value = 0.0
	# [伏击]/[反应] 单位：进场加它的战力（必须能落到这场战斗）。
	if sim._is_react_unit_card(cid):
		if not sim._ambush_react_bfs(s, cid).has(bf):
			return {}
		var um = int(cc.get("might", 0))
		after_mine += um
		return {"win": after_mine > after_foe, "after": after_mine,
			"foe_after": after_foe, "cost": cost, "value": float(um)}
	var sp: Variant = sim.spell_of(cid)
	if sp.is_empty():
		return {}
	for op_v in (sp.get("ops", []) as Array):
		var op: Dictionary = op_v
		var on = String(op.get("op", ""))
		match on:
			"buff_s", "buff_and_debuff":
				var bn = int(op.get("n", 2))
				# 独自加成（决斗架势）：此处只有 1 名友方时额外 +N。
				if int(op.get("solo_extra", 0)) > 0 \
						and sim.units_in_bf(s, bf).size() <= 1:
					bn += int(op.get("solo_extra", 0))
				after_mine += bn
				value += float(bn)
			"debuff_s":
				# -N 不得低于 floor：按此处最高敌方战力截断（8[S] 挨敲诈就是 -1）。
				var dn = int(op.get("n", 0))
				var mx_d = 0
				for eu in sim.units_in_bf(1 - s, bf):
					mx_d = maxi(mx_d, sim._eff_might(eu))
				dn = mini(dn, maxi(0, mx_d - int(op.get("floor", 0))))
				after_foe -= dn
				value += float(dn)
			"stun_s":
				# 眩晕：该敌方本回合不造成战斗伤害 → 近似为去掉此处最大一名。
				var mx = 0
				for eu in sim.units_in_bf(1 - s, bf):
					mx = maxi(mx, sim._eff_might(eu))
				after_foe -= mx
				value += float(mx)
			"damage":
				var n2 = int(op.get("n", 0))
				for eu in sim.units_in_bf(1 - s, bf):
					if n2 + int(eu.get("damage", 0)) >= sim._eff_might(eu):
						after_foe -= sim._eff_might(eu)
						value += float(sim._eff_might(eu))
						break
			"destroy", "destroy_unit":
				for eu in sim.units_in_bf(1 - s, bf):
					if int(op.get("max_might", 99)) >= sim._eff_might(eu):
						after_foe -= sim._eff_might(eu)
						value += float(sim._eff_might(eu))
						break
			"double_might":
				var bm = 0
				for au in sim.units_in_bf(s, bf):
					bm = maxi(bm, sim._eff_might(au))
				after_mine += bm
				value += float(bm)
			"pick_chain":
				# 镜中幻影：换家后的实际战力（含起点精灵 / 面具）。
				if String(op.get("then", "")) == "mirror_phantom":
					var ma: Variant = sim._ai_mirror_best_after(s, bf, mine)
					if ma > after_mine:
						value += float(ma - after_mine)
						after_mine = ma
	return {"win": after_mine > after_foe, "after": after_mine,
		"foe_after": after_foe, "cost": cost, "value": value}






static func _unit_is_fleeting(sim: Variant, u: Dictionary) -> bool:
	return bool(u.get("fleeting", false)) \
		or bool((u.get("card", {}) as Dictionary).get("fleeting", false))


## 镜中幻影的一对换位估值：a = 从战场换下去的单位，b = 从别处换上来。
## 只按「当前这场战斗」的战力变化估值：换人 + 被换下者的起点精灵 + 面具独战。




static func _ai_mirror_pair_value(sim: Variant, s: int, a: Dictionary, b: Dictionary) -> float:
	if a.is_empty() or b.is_empty():
		return 0.0
	if int(a["side"]) != s or int(b["side"]) != s or sim.loc_of(a) == sim.loc_of(b):
		return 0.0
	if not sim._unit_is_fleeting(a) and not sim._unit_is_fleeting(b):
		return 0.0
	var abf: Variant = sim.loc_bf(sim.loc_of(a))
	if abf < 0:
		return 0.0
	var mine = 0
	for u in sim.units_in_bf(s, abf):
		mine += sim._eff_might(u)
	var foe = 0
	for u in sim.units_in_bf(1 - s, abf):
		foe += sim._eff_might(u)
	if foe <= 0:
		return 0.0
	var new_mine: Variant = mine - sim._eff_might(a) + sim._eff_might(b)
	# a 离开战场 → 「当我移动时」起点精灵落在原战场（蓝莉莉娅）。
	var sp: Dictionary = sim.eff_of(String(a["cid"])).get("on_move_spawn_token_origin", {})
	if not sp.is_empty():
		new_mine += int(sp.get("might", 3)) * int(sp.get("n", 1))
	# 换位瞬间我方在该处只有 1 名 → 远见面具 +N（条件先判，效果上链）。
	var mask_n: Variant = sim.gear_eff_sum(s, "on_solo_attack_defend_buff_s")
	if mask_n > 0 and sim.units_in_bf(s, abf).size() == 1:
		new_mine += mask_n
	if new_mine > foe:
		return 40.0 if mine <= foe else 10.0
	return 0.0


## 镜中幻影换位后，我方在该战场的最高战力（用于对决「能不能翻盘」）。




static func _ai_mirror_best_after(sim: Variant, s: int, bf: int, mine: int) -> int:
	if bf < 0:
		return mine
	var here: Variant = sim.units_in_bf(s, bf)
	var best = mine
	for a in here:
		for b in sim.units:
			if int(b["side"]) != s or sim.loc_of(b) == sim.loc_of(a):
				continue
			if not sim._unit_is_fleeting(a) and not sim._unit_is_fleeting(b):
				continue
			var after: Variant = mine - sim._eff_might(a) + sim._eff_might(b)
			var sp: Dictionary = sim.eff_of(String(a["cid"])).get(
				"on_move_spawn_token_origin", {})
			if not sp.is_empty():
				after += int(sp.get("might", 3)) * int(sp.get("n", 1))
			var mask_n: Variant = sim.gear_eff_sum(s, "on_solo_attack_defend_buff_s")
			if mask_n > 0 and here.size() == 1:
				after += mask_n
			best = maxi(best, after)
	return best


## 镜中幻影在指定战斗里的最佳换位估值（0 = 不打）。




static func _ai_mirror_swap_value(sim: Variant, s: int, bf: int) -> float:
	if bf < 0:
		return 0.0
	var best = 0.0
	for a in sim.units_in_bf(s, bf):
		for b in sim.units:
			if int(b["side"]) != s or sim.loc_of(b) == sim.loc_of(a):
				continue
			best = maxf(best, sim._ai_mirror_pair_value(s, a, b))
	return best


## 手里可用 [反应] 战斗技巧能补多少战力：训练有素 +2 / 战前仪式 +2 /
## 决斗架势 +1（独自再 +1）/ 敲诈等减敌 -N / 眩晕相当于去掉最大一名敌方。
## 按费用从低到高贪心取，只算当前资源付得起的
##（AI 对决里会按「能赢的最小效果」顺序继续补牌）。




static func _ai_line_trick_gain(sim: Variant, s: int, solo: bool, bf: int = -1) -> int:
	var tricks: Array = []
	for hc in (sim.ps[s]["hand"] as Array):
		var cid = String(hc)
		var eff: Variant = sim.eff_of(cid)
		if not bool(eff.get("reaction", false)):
			continue
		if sim.play_block_reason(s, cid) != "":
			continue
		var gain = 0
		for op_v in (eff.get("ops", []) as Array):
			var op: Dictionary = op_v
			match String(op.get("op", "")):
				"buff_s", "buff_and_debuff":
					gain += int(op.get("n", 0))
					if solo:
						gain += int(op.get("solo_extra", 0))
				"debuff_s":
					var dn_g = int(op.get("n", 0))
					if bf >= 0:
						var mx_g = 0
						for eu in sim.units_in_bf(1 - s, bf):
							mx_g = maxi(mx_g, sim._eff_might(eu))
						dn_g = mini(dn_g, maxi(0, mx_g - int(op.get("floor", 0))))
					gain += dn_g
				"stun_s":
					# 眩晕：该敌方本回合不造成战斗伤害 → 相当于去掉该处最大一名。
					var mx = 0
					if bf >= 0:
						for eu in sim.units_in_bf(1 - s, bf):
							mx = maxi(mx, sim._eff_might(eu))
					gain += maxi(1, mx)
		if gain <= 0:
			continue
		var cost: Variant = int((sim.cards.get(cid, {}) as Dictionary).get("energy", 0))
		tricks.append({"gain": gain, "cost": cost})
	if tricks.is_empty():
		return 0
	tricks.sort_custom(func(a, b): return int(a["cost"]) < int(b["cost"]))
	var gain_sum = 0
	var spent = 0
	for tr in tricks:
		var c = int(tr["cost"])
		if not sim._cost_affordable(s, {"energy": spent + c}):
			break
		spent += c
		gain_sum += int(tr["gain"])
	return gain_sum


## 蓝莉莉娅换家线的进攻估值：u 冲进 tb 后，手里有镜中幻影 + 基地 [瞬息] 伙伴，
## 换位后「基地伙伴 + 起点精灵 + 远见面具」能否赢下这一场战斗。
## 返回 0 = 不值得；>0 = 这条线能赢（用于让 AI 敢把本来打不过的莉莉娅送上去）。




static func _ai_lillia_swap_attack_value(sim: Variant, s: int, tb: int, u: Dictionary) -> float:
	if tb < 0:
		return 0.0
	var sp: Dictionary = sim.eff_of(String(u.get("cid", ""))).get(
		"on_move_spawn_token_origin", {})
	if sp.is_empty():
		return 0.0
	# 手里必须有镜中幻影，且当前资源付得起。
	var has_mirror = false
	for hc in (sim.ps[s]["hand"] as Array):
		if String(hc) == "unl-083-219":
			has_mirror = true
			break
	if not has_mirror or sim.play_block_reason(s, "unl-083-219") != "":
		return 0.0
	# 基地的 [瞬息] 伙伴（休眠也能换上去）。
	var ally: Dictionary = {}
	for x in sim.units:
		if int(x["side"]) != s or sim.loc_bf(sim.loc_of(x)) >= 0:
			continue
		if not sim._unit_is_fleeting(x) or int(x["uid"]) == int(u["uid"]):
			continue
		if ally.is_empty() or sim._eff_might(x) > sim._eff_might(ally):
			ally = x
	if ally.is_empty():
		return 0.0
	var foe = 0
	for e in sim.units_in_bf(1 - s, tb):
		foe += sim._eff_might(e)
	if foe <= 0:
		return 0.0
	var here_cnt: Variant = sim.units_in_bf(s, tb).size()
	var mine_now = 0
	for x in sim.units_in_bf(s, tb):
		mine_now += sim._eff_might(x)
	# 冲进去后：mine_now + u；换位后：mine_now + ally + 起点精灵（+ 面具）。
	var after: Variant = mine_now + sim._eff_might(ally)
	after += int(sp.get("might", 3)) * int(sp.get("n", 1))
	var mask_n: Variant = sim.gear_eff_sum(s, "on_solo_attack_defend_buff_s")
	if mask_n > 0 and here_cnt + 1 == 1:
		after += mask_n
	# 手里还有 [反应] 战斗技巧（训练有素/决斗架势/战前仪式/敲诈等减敌）→ 继续补战力。
	after += sim._ai_line_trick_gain(s, here_cnt + 1 == 1, tb)
	if after <= foe:
		return 0.0
	# 本来就能赢的进攻不用靠这条线（避免给普通进攻错误加分）。
	if mine_now + sim._eff_might(u) > foe:
		return 0.0
	return 100.0


## 镜中幻影链的 AI 选择：第一步优先战斗战场上的友方（换下去的一方）；
## 第二步选与他不同位置、收益最大的 [瞬息] 伙伴（基地的休眠精灵）。




static func _ai_mirror_chain_pick(sim: Variant, s: int, opts: Array) -> int:
	var ch: Array = sim.pick_chain.get("choices", [])
	var bf: Variant = int(sim.pending_combat_showdown.get("bf", -1))
	if ch.is_empty():
		var best_i = 0
		var best_m = -1.0e9
		for i in range(opts.size()):
			var u: Variant = sim.unit_by_id(int(opts[i]))
			if u.is_empty():
				continue
			var m: Variant = float(sim._eff_might(u))
			if bf >= 0 and sim.loc_bf(sim.loc_of(u)) == bf:
				m += 100.0
			if m > best_m:
				best_m = m
				best_i = i
		return best_i
	var first: Variant = sim.unit_by_id(int(ch[0])) if ch.size() > 0 else {}
	if first.is_empty():
		return 0
	var first_bf: Variant = sim.loc_bf(sim.loc_of(first))
	var best_i2 = 0
	var best_v = -1.0e9
	for i in range(opts.size()):
		var u2: Variant = sim.unit_by_id(int(opts[i]))
		if u2.is_empty():
			continue
		var a = first
		var b = u2
		if first_bf < 0:
			# 第一步选的是基地单位 → 它是换上去的 b，候选必须在战场。
			a = u2
			b = first
		var v: Variant = sim._ai_mirror_pair_value(s, a, b)
		if sim._unit_is_fleeting(u2):
			v += 0.5
		if v > best_v:
			best_v = v
			best_i2 = i
	return best_i2



## 法术对决开环可打出的牌：[迅捷]/[反应] 法术、[伏击]/[反应] 单位、[灵便] 装备；
## 反制牌没有反制对象，不列。付得起且其余合法性通过才列出。




static func _duel_open_options(sim: Variant, s: int) -> Array:
	var out: Array = []
	var hand: Array = sim.ps[s]["hand"]
	for i in range(hand.size()):
		var cid = String(hand[i])
		var cc: Dictionary = sim.cards.get(cid, {})
		var flex_gear: bool = sim._gear_is_flexible(s, cid)
		var react_unit: bool = sim._is_react_unit_card(cid)
		if (not sim.is_spell(cid) and not flex_gear and not react_unit) or sim.COUNTER_SPELLS.has(cid):
			continue
		if react_unit and not bool(sim._timing_flags(cid).get("reaction", false)) \
				and sim._ambush_react_bfs(s, cid).is_empty():
			continue
		if sim.play_block_reason(s, cid) != "":
			continue
		out.append({"hi": i, "cid": cid, "name": sim.card_name(cid),
			"energy": int(cc.get("energy", 0)), "gear": flex_gear,
			"vanguard": react_unit})
	return out


## 法术对决结束 → 普通状态：无焦点（313.5），回合玩家获得优先行动权（312.2.a）。




static func _end_duel(sim: Variant) -> void:
	if sim.duel_active:
		sim.log_line("  法术对决结束 → 普通状态 · 焦点清除（313.5）· %s 获得优先行动权（312.2.a）" % [
			sim.side_name(sim.side)], "sys")
	sim.duel_active = false
	sim.focus_side = -1
	sim.priority_side = sim.side
	sim.pass_count = 0
	sim._duel_open_passed = {}
	sim._duel_open_resume = {}
	# 皎月女神：「仅可在法术对决期间消耗」的临时法力在对决结束时移除。
	sim.duel_mana_pool = [0, 0]
	# 兼容旧存档：历史版本用带 duel_only 标记的真实符文表示这份临时法力。
	for _ds in [0, 1]:
		for _dk in ["rune_field", "rune_deck"]:
			var _darr: Array = sim.ps[_ds][_dk]
			for _di in range(_darr.size() - 1, -1, -1):
				if bool((_darr[_di] as Dictionary).get("duel_only", false)):
					_darr.remove_at(_di)
		sim.sync_rune_counters(_ds)
	# 对决期间结算出的触发（[绝念] 等）此前被暂存在 deferred_trigger_items：
	# _flush_deferred_triggers 会被「对决开环响应窗」挡住，而窗关掉后没人再补这一下。
	# 结果是死亡触发一直躺着，直到下一次无关的触发才一起冒出（2026-11-18 战报：
	# T5 死掉的教官/哨兵拖到 T7 才上链，中间还夹了一次「多个触发同时结算」）。
	sim._flush_deferred_triggers()


## 防御：一次性结算所有残留链项（回合结束兜底，正常流程已在响应窗收口）。
## v2（2026-11-14 卡死排查）：链尾已是 resolving=true 时效果早已分发过，
## 绝不能经 _resolve_chain_top 重放效果（每帧重复执行的卡死根源），
## 只补收尾回调 _chain_tick；若效果确实还挂着待决则停手等玩家。




static func _resolve_all_chain_now(sim: Variant) -> void:
	for guard in range(16):
		if sim.spell_chain.is_empty() or sim.winner != -1:
			break
		var rt_top: Dictionary = sim.spell_chain.back()
		if bool(rt_top.get("resolving", false)):
			if not sim.pending_target.is_empty() or not sim.pending_peek.is_empty() \
					or not sim.pending_discard.is_empty() or not sim.pending_repeat_exec.is_empty() \
					or not sim.pending_extra_cost.is_empty() or not sim.pending_blade_ready.is_empty() \
					or not sim.pending_wrist_choice.is_empty() \
					or not sim.pending_morde_choice.is_empty() \
					or not sim.pending_echo_repeat.is_empty():
				break  # 真实待决：等玩家/AI，不能替他推进
			var before: int = sim.spell_chain.size()
			sim._chain_tick()
			if sim.spell_chain.size() == before:
				break  # 收尾回调没推进（_chain_busy 等）→ 停手防自旋
		else:
			sim._resolve_chain_top()
	# 链清空后补弹人类 [百炼] 队列：_chain_tick 在链结算中被 `_chain_busy`
	# 挡住，链结束又没有下一拍时，待决会一直不出现（headless 测试/某些 UI 路径）。
	# 收尾残留的 "closed" 占位响应窗要先清掉，否则 _counter_window_open()
	# 会一直把 [百炼] 队列挡在门外。
	if sim.spell_chain.is_empty() and sim.winner == -1 and not sim.pending_counter.is_empty() \
			and String(sim.pending_counter.get("phase", "")) == "closed":
		sim.pending_counter = {}
	if sim.spell_chain.is_empty() and sim.winner == -1 and sim.pending_target.is_empty() \
			and not sim.pending_weaponmaster.is_empty():
		sim._process_weaponmaster_queue()


## 装备：官方规则「在你的回合中以活跃状态打出，放置到基地」。
## 装备不移动不攻击、无战力、不受伤害、不参与战斗。
## [装配] 装备额外要求选择一名己方单位作为宿主。
## RAD 的 [部署] 装备例外：只能打到战场（官方：可打到任何战场），
## 且对手据守该战场时该装备被摧毁。




static func _play_gear(sim: Variant, hi: int, cid: String, c: Dictionary, eff: Dictionary,
		free: bool = false, deploy_bf: int = -1) -> bool:
	var p: Dictionary = sim.ps[sim.side]
	var pay: Dictionary = {"energy": 0, "power": 0}
	if not free:
		# 杰斯：本回合可从手牌无视法力费用打出一件装备（仍需支付符能费用）
		var fgl: Variant = int(sim.free_gear_limit[sim.side])
		if fgl > 0 and int(c.get("energy", 0)) <= fgl:
			sim.free_gear_limit[sim.side] = 0
			var fg_pw = int(c.get("power", 0))
			var fg_pd = String(c.get("power_domain", ""))
			if fg_pw > 0:
				sim._pay_single(sim.side, {"power": fg_pw, "domain": fg_pd})
			pay = {"energy": 0, "power": fg_pw, "recycled": fg_pw, "domain": fg_pd}
			sim.log_line("  杰斯：无视「%s」的法力费用（仅支付符能 %d）" % [
				sim.card_name(cid), fg_pw], "good")
		else:
			var pay_c = c
			# 奥恩的锻炉：控制时每回合第一件非指示物装备 -1。
			if int(sim.gear_played_this_turn[sim.side]) == 0:
				for b_o in range(3 if sim.pit_active else 2):
					if int(sim.control[b_o]) == sim.side and sim.bf_id(b_o) == "sfd-213-221":
						var cc_o = c.duplicate(true)
						cc_o["energy"] = maxi(0, int(cc_o.get("energy", 0)) - 1)
						pay_c = cc_o
						break
			pay = sim.spend_runes(sim.side, pay_c)
	# FAQ 5 / 357.1-357.2：法力/符能付完后再付「摧毁友方单位」。
	sim._resolve_deferred_destroy_cost(sim.side, cid)
	sim._resolve_deferred_extra_destroy_cost(sim.side, cid)
	var flex_now: Variant = sim._gear_is_flexible(sim.side, cid)
	var use_chain: Variant = flex_now and sim._use_trigger_chain() \
		and not sim._chain_busy and sim.pending_counter.is_empty() \
		and sim.pending_target.is_empty() and sim.pending_peek.is_empty() \
		and sim.pending_discard.is_empty() and sim.pending_repeat_exec.is_empty()
	(p["hand"] as Array).remove_at(hi)
	if use_chain:
		# [灵便]：打出 → 选择目标/基地 → 上链；结算时才进场并直接贴附。
		# 上链期间先放废牌堆（与法术同口径）；被反制就留在废牌堆。
		sim._trash_add(sim.side, cid)
		sim.log_line("%s 打出装备「%s」· 法力 %d%s · [灵便] 选择目标/基地后上链" % [
			sim.side_name(sim.side), sim.card_name(cid), int(pay["energy"]),
			(" + 符能 %d" % int(pay["power"])) if int(pay["power"]) > 0 else ""], "good")
		sim._offer_flexible_target(sim.side, cid, pay)
		return true
	# 无交互 / 普通装备：立即进场。
	var host_uid = -1
	if flex_now:
		host_uid = sim._strongest_ally_uid(sim.side)
	sim._enter_gear(sim.side, cid, c, eff, pay, host_uid, deploy_bf)
	return true


## [灵便] 打出时的目标选择：选一名己方单位直接贴附，或选择基地（不贴附）。
## 选完才上链；结算时才真正进场并贴附。




static func _offer_flexible_target(sim: Variant, s: int, cid: String, pay: Dictionary) -> void:
	var opts: Array = []
	for u in sim.units:
		if int(u["side"]) == s:
			opts.append(int(u["uid"]))
	# AI / 没有友方单位：直接选最强友方（没有则基地）上链。
	# 战斗中优先贴当前交战战场的单位；否则贴全局最强。
	if opts.is_empty() or sim._ai_decides(s):
		var react_bf = -1
		if not sim.pending_combat_showdown.is_empty():
			react_bf = int(sim.pending_combat_showdown.get("bf", -1))
		sim._push_gear_play_chain(s, cid, sim._strongest_ally_uid(s, react_bf), pay)
		return
	opts.append(-1)   # -1 = 基地（不贴附）
	sim.pending_target = {
		"side": s, "kind": "flexible_target", "cid": cid,
		"options": opts, "gear_pay": pay.duplicate(true),
		"title": "[灵便] 选择贴附目标",
	}
	sim.log_line("[灵便]：选择一名己方单位直接贴附，或选择不贴附（装备留在装备区）", "sys")
	sim.changed.emit()






static func _strongest_ally_uid(sim: Variant, s: int, bf: int = -1) -> int:
	var best = -1
	var best_m = -1
	var pool: Array = sim.units_in_bf(s, bf) if bf >= 0 else []
	if pool.is_empty():
		pool = sim.units
	for u in pool:
		if int(u["side"]) != s:
			continue
		if sim._eff_might(u) > best_m:
			best_m = sim._eff_might(u)
			best = int(u["uid"])
	return best


## [灵便] 装备上链：结算时才进场；选定的宿主随链项记录。




static func _push_gear_play_chain(sim: Variant, s: int, cid: String, host_uid: int, pay: Dictionary) -> void:
	sim.pending_target = {}
	sim._prechain_target = host_uid
	sim._prechain_kind = "flexible_target"
	# 费用随链项创建即写入：无头/AI 下 _open_counter_window 可能同步结算并清空链，
	# 事后补写 spell_chain.back() 会拿到 Nil（2026-11-20 BC 导出 p4 崩溃）。
	sim._prechain_extra = {"gear_pay": pay.duplicate(true)}
	var opened: Variant = sim._open_counter_window(s, cid, int(pay.get("energy", 0)), "play_gear", false)
	sim._prechain_target = -1
	sim._prechain_kind = ""
	sim._prechain_extra = {}
	if opened:
		# 链可能已被同步结算掉 → 只在链尾仍为本次装备时补冗余字段。
		if not sim.spell_chain.is_empty():
			var it: Dictionary = sim.spell_chain.back()
			if String(it.get("cid", "")) == cid \
					and String(it.get("via", "")) == "play_gear":
				it["gear_pay"] = pay.duplicate(true)
				it["target_uid"] = host_uid
		return
	# 链不可用 → 立即进场（兜底，避免卡牌停在废牌堆）。
	var tr: Array = sim.ps[s]["trash"]
	var at = tr.rfind(cid)
	if at >= 0:
		tr.remove_at(at)
	sim._enter_gear(s, cid, sim.cards.get(cid, {}), sim.eff_of(cid), pay, host_uid)


## [部署] 装备落到指定战场，并结算它的 on-play 效果。
## 直接点战场打出 / 部署选择浮层 / AI 自动选择共用这一条。




static func _resolve_deploy_gear(sim: Variant, s: int, cid: String, gu: int, bf_i: int) -> void:
	if bf_i < 0 or bf_i >= (sim.deployed as Array).size():
		return
	sim.deploy_gear(gu, bf_i)
	# 猎风广场：本回合首个在此处打出的装备同样 -[1]。
	# [部署] 装备的战场是付款后才选，所以这里按「返还 1 点法力」结算。
	if sim.bf_id(bf_i) == "rad-163-167" and sim._gale_ready(s, bf_i):
		sim._bf_first(s, bf_i, "gale")
		var refunded = false
		for rr in (sim.ps[s]["rune_field"] as Array):
			if bool((rr as Dictionary).get("exhausted", false)):
				(rr as Dictionary)["exhausted"] = false
				refunded = true
				break
		sim.sync_rune_counters(s)
		sim.log_line("  「猎风广场」：本回合首个在此处打出的装备 → 费用 -[1]%s" % [
			"（返还 1 法力）" if refunded else ""], "good")
	var dep_card: Dictionary = sim.cards.get(cid, {})
	if not dep_card.is_empty():
		sim.apply_on_play(s, dep_card, -1)
	# 码头囚笼：打出时放逐此处一名单位（打出时效果需要知道部署战场与装备 uid）。
	if cid == "rad-136-167":
		sim._dock_offer_exile(s, gu, bf_i)
	# RAD 狩猎掩体：打出此牌时，你可以选择将一名敌方单位移动到此战场。
	if bool(sim.eff_of(cid).get("on_deploy_pull_enemy", false)) and sim.pending_target.is_empty():
		var hb_any = false
		for hb_u in sim.units:
			if int(hb_u["side"]) != s \
					and sim.bf_of(int(hb_u["col"]), int(hb_u["row"])) != bf_i:
				hb_any = true
				break
		if hb_any:
			sim.pending_target = {"side": s, "kind": "pull_enemy_here", "src_uid": -1,
				"cid": cid, "spell": false, "bf": bf_i}
			sim.log_line("  「%s」：选择一名敌方单位拉到此战场（可取消）" % [
				sim.card_name(cid)], "sys")
	# RAD 便携传送门：可支付 [C]，让此处一名单位变为活跃状态。
	if bool(sim.eff_of(cid).get("on_deploy_pay_ready", false)) and sim.pending_target.is_empty():
		var pr_cands: Array = []
		for pr_u in sim.units:
			if sim.bf_of(int(pr_u["col"]), int(pr_u["row"])) == bf_i:
				pr_cands.append(pr_u)
		var pr_cost = {"power": 1, "domain": ""}
		if pr_cands.is_empty():
			sim.log_line("  「%s」：此处没有单位可变为活跃" % sim.card_name(cid), "sys")
		elif (not sim.ui_reactions or (sim.mode == "AI" and (sim._ai_side_of(s)))) \
				or not sim.pending_target.is_empty():
			# AI / 无头：付得起就唤醒此处战力最高的休眠单位。
			var pr_best: Dictionary = {}
			for pr_c in pr_cands:
				if not bool(pr_c.get("exhausted", false)):
					continue
				if pr_best.is_empty() or sim._eff_might(pr_c) > sim._eff_might(pr_best):
					pr_best = pr_c
			if pr_best.is_empty():
				sim.log_line("  「%s」：此处没有休眠单位 → 不支付" % sim.card_name(cid), "sys")
			elif sim._cost_affordable(s, pr_cost):
				sim._pay_single(s, pr_cost)
				sim.sync_rune_counters(s)
				pr_best["exhausted"] = false
				sim._on_unit_ready(pr_best)
				sim.log_line("  「%s」：支付 [C] → 「%s」变为活跃" % [
					sim.card_name(cid), sim.card_name(String(pr_best["cid"]))], "good")
			else:
				sim.log_line("  「%s」：付不起 [C] → 不唤醒" % sim.card_name(cid), "sys")
		elif not sim._cost_affordable(s, pr_cost):
			sim.log_line("  「%s」：付不起 [C] → 不唤醒" % sim.card_name(cid), "sys")
		else:
			var pr_opts: Array = []
			var pr_acts: Array = []
			for pr_c2 in pr_cands:
				pr_opts.append("支付 [C]：让「%s」变为活跃" % sim.card_name(String(pr_c2["cid"])))
				pr_acts.append({"type": "portal_ready", "uid": int(pr_c2["uid"]),
					"bf": int(bf_i)})
			pr_opts.append("不支付")
			pr_acts.append({"type": "skip"})
			sim.pending_target = {"side": s, "kind": "choice", "cid": cid,
				"src_uid": -1, "options": pr_opts, "option_actions": pr_acts,
				"title": "便携传送门：是否支付 [C] 唤醒此处一名单位？",
				"description": "官方原文：当你打出此牌时，你可以选择支付[C]，以此让此处的一名单位变为活跃状态。"}
			sim.log_line("  「%s」：选择是否支付 [C] 唤醒此处一名单位" % [
				sim.card_name(cid)], "sys")
	# 传奇「德玛西亚皇子」：打出拥有[部署]的装备时的可选异能
	if sim._legend_is("rad-176-167", s) and sim.field_runes_of(s, "") >= 1:
		var jal: Variant = sim._rad_units(s, "own", false)
		if not jal.is_empty():
			sim._rad_pick(s, String(sim.legend.get("id", "")),
				["让我休眠并支付[A]，移动一名友方单位到该战场", "放弃"],
				{"op": "rad_legend_j4", "bf": bf_i}, -1, "text",
				"德玛西亚皇子 · 是否发动？", "官方原文：可让我变为休眠状态并支付[A]，将一名友方单位移动到该战场。")


## 记「本回合打出了一件装备 / 一件武装（Equipment 标签）」。
## 奥恩的锻炉、斯维因看装备数；沙漠皇帝 [T] 只看武装（规则 150）。




static func _note_gear_played(sim: Variant, s: int, c: Dictionary) -> void:
	sim.gear_played_this_turn[s] = int(sim.gear_played_this_turn[s]) + 1
	if (c.get("tags", []) as Array).has("Equipment"):
		sim.equipment_played_this_turn[s] = int(sim.equipment_played_this_turn[s]) + 1


## 「打出一件装备」后的通用触发：杰斯 / 竞技场勤务小队。
## 单位装备（规则 149/152：散装机械魄罗等）打出时同样是装备，也必须走这里。
## 调用方先 `_note_gear_played` 计数，再调用本函数。




static func _trigger_gear_played_ready(sim: Variant, s: int, cid: String) -> void:
	# 杰斯（英雄）：每回合首次打出非指示物装备 → 可让另一个休眠物体变为活跃。
	if sim.gear_played_this_turn[s] == 1 and cid != "coin_token" and sim.pending_target.is_empty():
		for ju in sim.units:
			if int(ju["side"]) != s \
					or not bool(sim.eff_of(String(ju["cid"])).get("on_first_gear_ready_object", false)):
				continue
			var jc_cands: Variant = sim._ready_object_candidates(s, int(ju["uid"]))
			if jc_cands.is_empty():
				break
			if sim._human_controls(s) and sim.ui_reactions:
				sim.begin_ready_object_pick(s, 1,
					"杰斯 · 每回合首次装备：让另一个休眠物体变为活跃", int(ju["uid"]))
			else:
				sim._auto_ready_best(s, jc_cands, 1, int(ju["uid"]))
			break
	# 竞技场勤务小队：当你打出一件装备时 → 让我变为活跃
	for gpr_u in sim.units:
		if int(gpr_u["side"]) != s \
				or not bool(sim.eff_of(String(gpr_u["cid"])).get("on_gear_played_ready_self", false)):
			continue
		if bool(gpr_u.get("exhausted", false)):
			gpr_u["exhausted"] = false
			sim._on_unit_ready(gpr_u)
			sim.log_line("  「%s」：你打出装备 → 我变为活跃" % sim.card_name(String(gpr_u["cid"])), "good")


## 装备真正进场：创建装备对象并结算「打出装备」触发。
## host_uid >= 0 且仍是友方单位 → 直接贴附（[灵便] 结算路径）；-1 = 留在装备区。




static func _enter_gear(sim: Variant, s: int, cid: String, c: Dictionary, eff: Dictionary,
		pay: Dictionary, host_uid: int = -1, deploy_bf: int = -1) -> void:
	var gu: Variant = sim.gear_uid_seq
	sim.gear_uid_seq += 1
	var g = {
		"uid": gu, "cid": cid, "side": s, "host_uid": -1,
		"empowered": 0, "exhausted": bool(eff.get("enter_exhausted", false)), "card": c,
		"deploy": bool(eff.get("deploy", false)), "deployed": false, "bf": -1,
		"fleeting": bool(eff.get("fleeting", false)),
	}
	(sim.gear[s] as Array).append(g)
	sim.log_line("%s 打出装备「%s」· 法力 %d%s · 进入装备区（活跃）" % [
		sim.side_name(s), sim.card_name(cid), int(pay.get("energy", 0)),
		(" + 符能 %d" % int(pay.get("power", 0))) if int(pay.get("power", 0)) > 0 else ""], "good")
	sim._fx_notify_play(s, cid, pay)
	sim._note_gear_played(s, c)
	sim._trigger_gear_played_ready(s, cid)
	# 拉文布鲁姆级长：对手打出一件装备时，放逐自身以放逐该装备（自动发动）
	for cu in sim.units.duplicate():
		if int(cu["side"]) == s \
				or not bool(sim.eff_of(String(cu["cid"])).get("banish_self_on_enemy_gear", false)):
			continue
		sim.log_line("  「%s」：对手打出装备 → 放逐自身以放逐「%s」" % [
			sim.card_name(String(cu["cid"])), sim.card_name(cid)], "gold")
		sim._banish_unit(cu)
		(sim.gear[s] as Array).erase(g)
		(sim.banished[s] as Array).append(cid)
		sim._on_gear_leave_field(s, cid, gu)
		sim.recompute_control()
		sim.changed.emit()
		return
	# 传奇补充表：打出装备事件（沙漠死神等）
	sim.legend_trigger("play_gear", s, {"cid": cid, "deploy": bool(eff.get("deploy", false))})
	# [部署]：装备必须打到战场（RAD 官方规则）
	if bool(eff.get("deploy", false)):
		# 玩家直接点了战场落点（或 AI 已给出落点）→ 直接部署，不再二次询问。
		if deploy_bf >= 0:
			sim._resolve_deploy_gear(s, cid, gu, deploy_bf)
			sim.recompute_control()
			sim.changed.emit()
			return
		# 没有指定战场（拖到基地/旧入口）：弹战场选择。
		sim.pending_target = {"side": s, "kind": "deploy_bf", "src_uid": -1,
			"cid": cid, "gear_uid": gu, "options": [0, 1]}
		sim.log_line("  [部署]：选择一处战场（%s）" % sim.bf_label(0), "sys")
		sim.recompute_control()
		sim.changed.emit()
		return
	# [装配] 是装备区里的主动技能：打出时只进装备区，不立刻选宿主。
	# [灵便] 例外：打出时直接贴附（host_uid 由选目标阶段确定）。
	if bool(eff.get("equip", false)):
		if sim._gear_is_flexible(s, cid):
			var hu: Variant = sim.unit_by_id(host_uid)
			if host_uid >= 0 and not hu.is_empty() and int(hu["side"]) == s:
				sim.log_line("[灵便] 结算 → 「%s」直接贴附到「%s」" % [
					sim.card_name(cid), sim.unit_name(hu)], "good")
				sim.attach_gear(gu, host_uid)
				# 刀锋舞者等「把友方单位选为目标」的传奇：结算后补触发。
				sim.legend_trigger("target_friendly", s, {"uid": host_uid, "cid": cid})
			else:
				sim.log_line("[灵便]：选择基地 / 目标已不在场 → 「%s」留在装备区" % [
					sim.card_name(cid)], "sys")
		else:
			sim.log_line("  「%s」进入装备区（未装配）；点击装备可支付装配费用并选择宿主" % [
				sim.card_name(cid)], "sys")
	# 装备的打出时效果（on_play）
	sim.apply_on_play(s, c, -1, false, false, false, gu)
	sim.recompute_control()
	sim.changed.emit()


## 码头囚笼：打出时选此处一名单位放逐（记录在装备上，据守时重播）。




static func _dock_offer_exile(sim: Variant, s: int, gu: int, bf: int) -> void:
	var cands: Array = []
	for u in sim.units:
		if sim.bf_of(int(u["col"]), int(u["row"])) == bf:
			cands.append(u)
	if cands.is_empty():
		sim.log_line("  「码头囚笼」：此处没有单位 → 不放逐", "sys")
		return
	if sim._human_controls(s) or sim._policy_controls(s):
		var uids: Array = []
		for u2 in cands:
			uids.append(int(u2["uid"]))
		sim.pending_target = {"side": s, "kind": "dock_exile_unit",
			"cid": "rad-136-167", "gear_uid": gu, "bf": bf, "spell": true,
			"options": uids}
		sim.log_line("  「码头囚笼」：选择此处一名单位放逐", "sys")
		return
	# AI：优先放逐此处最强的敌方单位；没有敌方则放逐最弱的友方。
	var best: Dictionary = {}
	var best_v = -1.0e30
	for u3 in cands:
		var ud: Dictionary = u3 as Dictionary
		var v: Variant = float(sim._eff_might(ud))
		if int(ud["side"]) != s:
			v += 100.0
		else:
			v = -v
		if v > best_v:
			best_v = v
			best = ud
	if not best.is_empty():
		sim._dock_exile_unit(s, gu, best)






static func _dock_exile_unit(sim: Variant, s: int, gu: int, u: Dictionary) -> void:
	var g: Variant = sim.gear_by_uid(gu)
	if g.is_empty() or not bool(g.get("deployed", false)):
		return
	if int(u.get("side", -1)) < 0 \
			or sim.bf_of(int(u["col"]), int(u["row"])) != int(g.get("bf", -1)):
		sim.log_line("  「码头囚笼」：目标已不在该战场 → 不放逐", "sys")
		return
	var cid = String(u.get("cid", ""))
	if cid == "" or bool(u.get("is_token", false)):
		for ch in sim.units:
			if int(ch["uid"]) == int(u["uid"]):
				sim.units.erase(ch)
				break
		sim.log_line("  「码头囚笼」：放逐指示物（不是卡牌，之后不会重播）", "sys")
	else:
		g["dock_exiled_cid"] = cid
		g["dock_exiled_owner"] = int(u["side"])
		sim._banish_unit(u)
		sim.log_line("  「码头囚笼」：放逐「%s」并记录（据守此处时可免费打出）" % [
			sim.card_name(cid)], "good")
	sim.recompute_control()


## 码头囚笼：你据守此处 → 摧毁自身并免费打出所放逐的牌。




static func _dock_replay(sim: Variant, s: int, gu: int) -> void:
	var g: Variant = sim.gear_by_uid(gu)
	if g.is_empty():
		return
	var ex_cid = String(g.get("dock_exiled_cid", ""))
	var ex_owner = int(g.get("dock_exiled_owner", -1))
	sim._destroy_gear_by_uid(gu)
	if ex_cid == "":
		sim.log_line("  「码头囚笼」：没有放逐的卡牌 → 只摧毁自身", "sys")
		return
	if ex_owner >= 0 and ex_owner < sim.banished.size():
		var ba: Array = sim.banished[ex_owner]
		var bi = ba.rfind(ex_cid)
		if bi >= 0:
			ba.remove_at(bi)
	sim.log_line("  「码头囚笼」：摧毁自身 → 无视费用打出放逐的「%s」" % [
		sim.card_name(ex_cid)], "good")
	sim._play_revealed_free(s, ex_cid)
	sim.recompute_control()


## 按 uid 在装备区（含战场部署区）中找一件装备；找不到返回空字典。




static func gear_by_uid(sim: Variant, gu: int) -> Dictionary:
	for si in range(2):
		for g in (sim.gear[si] as Array):
			if int((g as Dictionary)["uid"]) == gu:
				return g as Dictionary
	for dbf in sim.deployed:
		for gd in (dbf as Array):
			if int((gd as Dictionary)["uid"]) == gu:
				return gd as Dictionary
	return {}


## 装备的 [装配] 费用（若未写领域，按装备自身的符能领域）。




static func _equip_cost_for(sim: Variant, g: Dictionary) -> Dictionary:
	var cid = String(g.get("cid", ""))
	var raw: Variant = sim.eff_of(cid).get("equip_cost", {})
	if typeof(raw) != TYPE_DICTIONARY or (raw as Dictionary).is_empty():
		return {}
	var ec: Dictionary = (raw as Dictionary).duplicate(true)
	if String(ec.get("domain", "")) == "" or String(ec.get("domain", "")) == "own":
		var scd: Dictionary = sim.cards.get(cid, {})
		# 多色装备的 [c] 两种颜色任选（135.2.e.6.c）。
		ec["domain"] = sim.domain_key_of(scd)
	return ec


## [装配] 主动技能：点击装备区中未装配的装备 → 支付装配费用 → 选一名己方单位。
## 打出装备本身只把它放进装备区，不会自动贴附。




static func begin_equip(sim: Variant, gu: int, s: int = -1, from_flexible: bool = false,
		cost_mode: String = "", destroy_paid: bool = false) -> bool:
	var g: Variant = sim._gear_by_uid(gu)
	if g.is_empty():
		return false
	var gs = int(g.get("side", -1))
	var who: Variant = s if s >= 0 else sim.side
	if who != gs or gs != sim.side:
		return false
	if sim.phase != "MAIN" or sim.winner != -1 or bool(sim.play_ban[gs]):
		return false
	var geff: Dictionary = sim.gear_eff_of(g)
	if not bool(geff.get("equip", false)):
		return false
	if int(g.get("host_uid", -1)) >= 0:
		return false
	var allies: Array = []
	for u in sim.units:
		if int(u["side"]) == gs:
			allies.append(int(u["uid"]))
	if allies.is_empty():
		sim.log_line("[装配] 没有己方单位可作为宿主 → 「%s」留在装备区" % [
			sim.card_name(String(g.get("cid", "")))], "sys")
		return false
	# 破败王者之刃：额外费用 —— 摧毁一名友方单位。
	# 人类自己选摧毁谁；AI/无头取战力最低者。
	if bool(geff.get("equip_cost_destroy_unit", false)) and not destroy_paid:
		if sim.ui_reactions and not sim._ai_decides(gs):
			var d_opts: Array = []
			var d_acts: Array = []
			for u_d in sim.units:
				if int(u_d["side"]) != gs:
					continue
				d_opts.append("摧毁友方「%s」%d[S]" % [
					sim.card_name(String(u_d["cid"])), sim._eff_might(u_d)])
				d_acts.append({"type": "equip_destroy_cost", "gear_uid": gu,
					"s": gs, "uid": int(u_d["uid"])})
			if d_opts.is_empty():
				return false
			sim.pending_target = {"side": gs, "kind": "choice",
				"cid": String(g.get("cid", "")), "src_uid": -1, "gear_uid": gu,
				"options": d_opts, "option_actions": d_acts,
				"title": "破败王者之刃：选择要摧毁的友方单位"}
			sim.log_line("[装配]「%s」：选择要摧毁的友方单位作为费用" % [
				sim.card_name(String(g.get("cid", "")))], "sys")
			return true
		var victim: Dictionary = {}
		for u_e in sim.units:
			if int(u_e["side"]) != gs:
				continue
			if victim.is_empty() or sim._eff_might(u_e) < sim._eff_might(victim):
				victim = u_e
		if victim.is_empty():
			return false
		sim.log_line("  [装配] 费用：「%s」摧毁友方单位「%s」" % [
			sim.card_name(String(g.get("cid", ""))), sim.card_name(String(victim["cid"]))], "bad")
		sim.kill_unit(victim)
		allies = []
		for u in sim.units:
			if int(u["side"]) == gs:
				allies.append(int(u["uid"]))
		if allies.is_empty():
			return false
	# 标准装配费用在打开宿主选择前先检查；动态费用（海克斯护手）在选定宿主后补差。
	# [灵便] 是「打出此牌时将其贴附」的卡牌效果，不属于 [装配] 能力 → 不收费。
	var ec: Variant = sim._equip_cost_for(g)
	# 放逐之锋：[装配] — 支付 [A]，或让一名友方单位变为休眠状态。
	# 「休眠」是独立选择的费用：先选一名未休眠友方并休眠它，再选宿主（可以是它）。
	var cost_paid = destroy_paid
	if bool(geff.get("equip_cost_or_exhaust_ally", false)) and not from_flexible:
		var ready_allies: Array = []
		for au in allies:
			var au_u: Variant = sim.unit_by_id(int(au))
			if not au_u.is_empty() and not bool(au_u.get("exhausted", false)):
				ready_allies.append(int(au))
		# [装配] 费用可以用传奇「山隐之焰」那笔限装备符能。
		var can_pay: Variant = ec.is_empty() or sim._cost_affordable(gs, ec, false, true)
		if cost_mode == "":
			if sim.ui_reactions and not sim._ai_decides(gs):
				if can_pay and not ready_allies.is_empty():
					sim.pending_target = {"side": gs, "kind": "choice",
						"cid": String(g.get("cid", "")), "src_uid": -1,
						"gear_uid": gu, "options": [
							"支付 %s" % sim.extra_cost_desc(ec),
							"让一名友方单位休眠"],
						"option_actions": [
							{"type": "equip_alt_pay", "gear_uid": gu, "s": gs},
							{"type": "equip_alt_exhaust", "gear_uid": gu, "s": gs}],
						"title": "放逐之锋：选择 [装配] 费用"}
					sim.log_line("%s「%s」：选择 [装配] 费用（支付 [A] / 让一名友方休眠）" % [
						sim.side_name(gs), sim.card_name(String(g.get("cid", "")))], "sys")
					return true
				elif can_pay:
					cost_mode = "pay"
				elif not ready_allies.is_empty():
					cost_mode = "exhaust"
				else:
					sim.log_line("[装配]「%s」：付不起 [A] 且没有可休眠的友方 → 留在装备区" % [
						sim.card_name(String(g.get("cid", "")))], "bad")
					return false
			else:
				cost_mode = "pay" if can_pay else (
					"exhaust" if not ready_allies.is_empty() else "")
				if cost_mode == "":
					sim.log_line("[装配]「%s」：付不起 [A] 且没有可休眠的友方 → 留在装备区" % [
						sim.card_name(String(g.get("cid", "")))], "bad")
					return false
		if cost_mode == "exhaust":
			if sim.ui_reactions and not sim._ai_decides(gs):
				return sim._offer_equip_exhaust_ally(gu, gs)
			# AI / 无交互：自动休眠战力最低的未休眠友方
			var auto_victim: Dictionary = {}
			for au2 in ready_allies:
				var au2_u: Variant = sim.unit_by_id(int(au2))
				if auto_victim.is_empty() or sim._eff_might(au2_u) < sim._eff_might(auto_victim):
					auto_victim = au2_u
			if auto_victim.is_empty():
				return false
			sim._exhaust_unit(auto_victim)
			sim.log_line("[装配]「%s」：让「%s」休眠作为费用" % [
				sim.card_name(String(g.get("cid", ""))),
				sim.card_name(String(auto_victim["cid"]))], "sys")
			cost_mode = "exhaust_paid"
		if cost_mode == "exhaust_paid":
			cost_paid = true
	if not from_flexible and not cost_paid and not ec.is_empty() \
			and int(geff.get("cost_minus_max_ally_might", 0)) <= 0 \
			and not sim._cost_affordable(gs, ec, false, true):
		sim.log_line("[装配] 支付 %s 的费用不足 → 「%s」留在装备区" % [
			sim.extra_cost_desc(ec), sim.card_name(String(g.get("cid", "")))], "bad")
		return false
	sim.pending_target = {"side": gs, "kind": "equip", "src_uid": -1,
		"cid": String(g.get("cid", "")), "gear_uid": gu, "options": allies,
		"from_flexible": from_flexible, "cost_paid": cost_paid}
	if from_flexible:
		sim.log_line("[灵便]：选择一名己方单位贴附「%s」（打出时贴附，无需支付 [装配] 费用）" % [
			sim.card_name(String(g.get("cid", "")))], "sys")
	elif cost_paid:
		sim.log_line("[装配]：费用已用「让友方休眠」支付，选择一名己方单位贴附「%s」" % [
			sim.card_name(String(g.get("cid", "")))], "sys")
	else:
		sim.log_line("[装配]：支付 %s 选择一名己方单位贴附「%s」" % [
			sim.extra_cost_desc(ec) if not ec.is_empty() else "无额外费用",
			sim.card_name(String(g.get("cid", "")))], "sys")
	sim.changed.emit()
	return true


## 放逐之锋：选择一名未休眠友方单位作为 [装配] 费用。




static func _offer_equip_exhaust_ally(sim: Variant, gu: int, s: int) -> bool:
	var opts: Array = []
	var acts: Array = []
	for u in sim.units:
		if int(u["side"]) != s or bool(u.get("exhausted", false)):
			continue
		opts.append("休眠「%s」%d[S]" % [sim.unit_name(u), sim._eff_might(u)])
		acts.append({"type": "equip_alt_exhaust_pick", "gear_uid": gu,
			"s": s, "uid": int(u["uid"])})
	if opts.is_empty():
		sim.log_line("[装配]：没有可休眠的未休眠友方单位 → 留在装备区", "bad")
		return false
	sim.pending_target = {"side": s, "kind": "choice",
		"cid": String(sim._gear_by_uid(gu).get("cid", "")), "src_uid": -1,
		"gear_uid": gu, "options": opts, "option_actions": acts,
		"title": "放逐之锋：选择要休眠的友方单位"}
	sim.log_line("%s 放逐之锋：选择一名未休眠友方单位作为 [装配] 费用" % sim.side_name(s), "sys")
	return true


## 无任何单位的「开放战场」下标；没有则 -1。




static func _open_bf_free(sim: Variant, _s: int) -> int:
	for bf in range(2):
		if sim.units_in_bf(0, bf).is_empty() and sim.units_in_bf(1, bf).is_empty():
			return int(bf)
	return -1


## 厄斐琉斯：每当一件武装贴附到我身上 → 三选一（本回合未选过）：
## 让两枚符文变为活跃 / 召出一枚休眠符文 / 给予一名友方 [增益]。
## FAQ 132：「本回合未选过」按**技能实例**独立判定。原技能（instance_key="unit"）
## 与斯弗尔尚歌复制出来的第二份技能（instance_key="gear:<uid>:<attach_gen>"）
## 可以各选同一选项，但分别记账。人类/策略由真实选择决定；AI 沿用旧口径。




static func _aphelios_attach(sim: Variant, u: Dictionary, instance_key: String = "unit",
		instance_label: String = "") -> void:
	var us = int(u["side"])
	if int(u.get("aph_turn", -1)) != sim.turn:
		u["aph_turn"] = sim.turn
		u["aph_used_by"] = {}
		u["aph_used"] = []   # 兼容旧字段（仅日志/存档展示，不再作为判定依据）
	var used_by: Dictionary = u.get("aph_used_by", {})
	var used: Array = used_by.get(instance_key, [])
	var avail: Array = []
	for i in range(3):
		if not used.has(i):
			avail.append(i)
	if avail.is_empty():
		sim.log_line("  「%s」：%s本回合三种效果均已选过 → 跳过" % [
			sim.card_name(String(u["cid"])),
			("「%s」" % instance_label) if instance_label != "" else ""], "sys")
		return
	# 人类 / 策略侧：真实选择；多个技能实例同时触发时排队，逐个问。
	if sim._human_controls(us) or sim._policy_controls(us):
		if sim.pending_target.is_empty() and sim.pending_discard.is_empty() \
				and sim.pending_peek.is_empty() and sim.pending_counter.is_empty() \
				and sim.pending_repeat_exec.is_empty():
			sim._open_aphelios_choice(u, instance_key, instance_label)
		else:
			sim._aph_choice_queue.append({"uid": int(u["uid"]),
				"key": instance_key, "label": instance_label})
		return
	# AI / 无头：沿用旧口径，取第一个未选过的效果。
	sim._apply_aphelios_effect(u, int(avail[0]), instance_key, instance_label)






static func _aphelios_effect_name(sim: Variant, pick: int) -> String:
	match pick:
		0: return "让两枚符文变为活跃"
		1: return "召出一枚休眠符文"
		2: return "给予一名友方单位 [增益]"
	return "效果 %d" % pick






static func _open_aphelios_choice(sim: Variant, u: Dictionary, instance_key: String,
		instance_label: String) -> void:
	var us = int(u["side"])
	var used: Array = (u.get("aph_used_by", {}) as Dictionary).get(instance_key, [])
	var opts: Array = []
	var acts: Array = []
	for i in range(3):
		if used.has(i):
			continue
		var nm: Variant = sim._aphelios_effect_name(i)
		opts.append(("「%s」%s" % [instance_label, nm]) if instance_label != "" else nm)
		acts.append({"type": "aphelios_pick", "uid": int(u["uid"]),
			"key": instance_key, "pick": i})
	sim.pending_target = {"side": us, "kind": "choice", "cid": String(u["cid"]),
		"src_uid": int(u["uid"]), "options": opts, "option_actions": acts,
		"title": "厄斐琉斯：选择本回合未选过的效果"}
	sim.log_line("  「%s」：%s选择本回合未选过的效果（%d 项）" % [
		sim.card_name(String(u["cid"])),
		("「%s」" % instance_label) if instance_label != "" else "",
		opts.size()], "sys")
	sim.changed.emit()


## 上一个实例选完后，若还有排队中的复制技能实例 → 打开下一个选择。




static func _open_next_aph_choice(sim: Variant) -> void:
	var guard = 0
	while not sim._aph_choice_queue.is_empty() and sim.pending_target.is_empty() \
			and guard < 4:
		guard += 1
		var it: Dictionary = sim._aph_choice_queue.pop_front()
		var au: Variant = sim.unit_by_id(int(it.get("uid", -1)))
		if au.is_empty():
			continue
		var used: Array = (au.get("aph_used_by", {}) as Dictionary).get(
			String(it.get("key", "unit")), [])
		if used.size() >= 3:
			continue
		sim._aphelios_attach(au, String(it.get("key", "unit")),
			String(it.get("label", "")))
		if not sim.pending_target.is_empty():
			return






static func _apply_aphelios_effect(sim: Variant, u: Dictionary, pick: int, instance_key: String,
		instance_label: String = "") -> void:
	var us = int(u["side"])
	var used_by: Dictionary = u.get("aph_used_by", {})
	var used: Array = used_by.get(instance_key, [])
	used.append(pick)
	used_by[instance_key] = used
	u["aph_used_by"] = used_by
	var legacy: Array = u.get("aph_used", [])
	if not legacy.has(pick):
		legacy.append(pick)
	u["aph_used"] = legacy
	var who: Variant = sim.card_name(String(u["cid"]))
	if instance_label != "":
		who += "「%s」" % instance_label
	match pick:
		0:
			var n = 0
			for r in (sim.ps[us]["rune_field"] as Array):
				if n >= 2:
					break
				if bool(r["exhausted"]):
					r["exhausted"] = false
					n += 1
			sim.sync_rune_counters(us)
			sim.log_line("  「%s」：%d 枚符文变为活跃" % [who, n], "good")
		1:
			var got: Variant = sim.channel_exhausted_rune(us, 1)
			sim.log_line("  「%s」：召出 %d 枚休眠符文" % [who, got], "good")
		2:
			var best: Dictionary = {}
			for a in sim.units:
				if int(a["side"]) != us:
					continue
				if best.is_empty() or sim._eff_might(a) > sim._eff_might(best):
					best = a
			if best.is_empty():
				sim.log_line("  「%s」：没有友方单位可获得 [增益]" % who, "sys")
			else:
				sim._grant_gain(best)
				sim.log_line("  「%s」：给予「%s」[增益]" % [
					who, sim.card_name(String(best["cid"]))], "good")


## 卡尔玛：每当你回收任意数量的卡牌 → 给予一名友方单位 [增益]（符文不算卡牌）。




static func _on_cards_recycled(sim: Variant, s: int, n: int) -> void:
	if n <= 0:
		return
	var has = false
	for u in sim.units:
		if int(u["side"]) == s and bool(sim.eff_of(String(u["cid"])).get("recycle_gain_ally", false)):
			has = true
			break
	if not has:
		return
	var best: Dictionary = {}
	for u in sim.units:
		if int(u["side"]) != s:
			continue
		if best.is_empty() or sim._eff_might(u) > sim._eff_might(best):
			best = u
	if best.is_empty():
		return
	sim._grant_gain(best)
	sim.log_line("  卡尔玛：你回收了 %d 张卡牌 → 给予「%s」[增益]" % [
		n, sim.card_name(String(best["cid"]))], "good")


## 虚空兽苗：当你要展示某个牌堆的卡牌时，先查看顶部第一张，你可以选择将其回收。
## 原型自动取舍：顶牌本回合无法打出 → 回收（放回牌库底）；否则保留，再继续展示。




static func _voidling_precheck(sim: Variant, s: int) -> void:
	var has_v = false
	for u_v in sim.units:
		if int(u_v["side"]) == s \
				and bool(sim.eff_of(String(u_v["cid"])).get("reveal_precheck_recycle", false)):
			has_v = true
			break
	if not has_v:
		return
	var deck: Array = sim.ps[s]["deck"]
	if deck.is_empty():
		return
	var top_v = String(deck[deck.size() - 1])
	if sim.can_play_for(s, top_v):
		sim.log_line("  「虚空兽苗」：查看牌库顶「%s」→ 保留" % sim.card_name(top_v), "sys")
		return
	deck.pop_back()
	deck.insert(0, top_v)
	sim.log_line("  「虚空兽苗」：查看牌库顶「%s」→ 回收（放回牌库底）" % sim.card_name(top_v), "good")


## 提莫：展示牌库顶 N 张，每有一张带 [待命] 的卡 → 对此处一名敌方单位造成 1 点伤害，
## 然后将展示的牌回收（放回牌库底）。bf = -1 时目标为任一战场上的敌方单位。




static func _teemo_reveal(sim: Variant, s: int, bf: int, n: int = 5) -> void:
	sim._voidling_precheck(s)
	var deck: Array = sim.ps[s]["deck"]
	var shown: Array = []
	for i in range(n):
		if deck.is_empty():
			break
		shown.append(String(deck.pop_back()))
	var hits = 0
	for cid_t in shown:
		if bool(sim.eff_of(String(cid_t)).get("ambush", false)):
			hits += 1
	for cid_t in shown:
		deck.insert(0, cid_t)
	var t: Dictionary = {}
	if bf >= 0:
		for e in sim.units_in_bf(1 - s, bf):
			if t.is_empty() or sim._eff_might(e) > sim._eff_might(t):
				t = e
	else:
		for e in sim.units:
			if int(e["side"]) != 1 - s:
				continue
			if sim.bf_of(int(e["col"]), int(e["row"])) < 0:
				continue
			if t.is_empty() or sim._eff_might(e) > sim._eff_might(t):
				t = e
	sim.log_line("  提莫：展示 %d 张，其中 %d 张带 [待命]" % [shown.size(), hits], "good")
	for i in range(hits):
		if t.is_empty() or not sim.units.has(t):
			break
		sim._rad_hit(t, 1, "提莫")


## 雷克塞：进攻时展示主牌堆顶 2 张，可打出其中一张（单位可打到此处），其余回收。
## 原型自动取舍：按展示顺序打出第一张本回合负担得起的牌；单位落到该战场上。




static func _rexai_reveal_play(sim: Variant, s: int, to: int) -> void:
	sim._voidling_precheck(s)
	var deck: Array = sim.ps[s]["deck"]
	if deck.is_empty():
		sim.log_line("  「雷克塞」进攻：主牌堆为空 → 无牌可展示", "sys")
		return
	var shown: Array = []
	for i in range(2):
		if deck.is_empty():
			break
		shown.append(String(deck.pop_back()))
	sim.log_line("  「雷克塞」进攻：展示 %d 张（%s）" % [shown.size(),
		", ".join(shown.map(func(x): return sim.card_name(String(x))))], "sys")
	var played = -1
	for i in range(shown.size()):
		var pcid = String(shown[i])
		if not sim.can_play_for(s, pcid):
			continue
		var hand_s: Array = sim.ps[s]["hand"]
		hand_s.append(pcid)
		var hi = hand_s.size() - 1
		# 官方原文：「如果打出的卡牌为单位，则可以选择将其打出到此处」——
		# 进攻触发发生在新战场控制权确立之前，必须允许直接落到「此处」。
		var ok: bool = sim.side == s and sim.play_card(hi, sim._first_bf_col(to), false, sim.BF_ROW, true)
		if ok:
			played = i
			break
		if hand_s.size() > hi and String(hand_s[hi]) == pcid:
			hand_s.remove_at(hi)
	for i in range(shown.size()):
		if i == played:
			continue
		deck.insert(0, String(shown[i]))
	if played < 0:
		sim.log_line("  「雷克塞」进攻：没有可打出的牌 → 全部回收", "sys")
	else:
		sim.log_line("  「雷克塞」进攻：打出「%s」，其余回收" % sim.card_name(String(shown[played])), "good")


## 把装备装配到指定单位上（宿主被摧毁时装备自动回到装备区）




static func attach_gear(sim: Variant, gear_uid: int, host_uid: int) -> void:
	for s in range(2):
		for g in (sim.gear[s] as Array):
			if int(g["uid"]) == gear_uid:
				# 规则：只有带装配技能的「武装」才能贴附；被动 / 基地启动式装备不行。
				if not bool(sim.gear_eff_of(g).get("equip", false)):
					sim.log_line("「%s」没有装配技能 → 无法贴附" % [
						sim.card_name(String(g.get("cid", "")))], "bad")
					return
				g["host_uid"] = host_uid
				# 「本回合贴附」类效果（残暴之力 +2）用全局回合序号判断：
				# own_turns[0]+own_turns[1] 每开始一位玩家的回合就 +1，
				# 比只按轮的 turn 更精确（不会拖到对手的回合）。
				g["attached_turn_total"] = int(sim.own_turns[0]) + int(sim.own_turns[1])
				sim._gear_attach_gen += 1
				g["attach_gen"] = sim._gear_attach_gen
				var host_u: Dictionary = sim.unit_by_id(host_uid)
				sim.log_line("「%s」已装配到「%s」" % [
					sim.card_name(String(g["cid"])),
					sim.unit_name(host_u) if not host_u.is_empty() else "?"], "good")
				# 斯弗尔尚歌：贴附期间复制宿主单位的技能描述
				if bool(sim.eff_of(String(g["cid"])).get("copy_host_abilities", false)):
					var cp_host: Variant = sim.unit_by_id(host_uid)
					if not cp_host.is_empty():
						var cp_eff: Dictionary = sim.eff_of(String(cp_host["cid"])).duplicate(true)
						for ck in ["equip", "equip_cost", "equipped_might_plus",
								"gear_t", "add_active", "unique", "copy_host_abilities"]:
							cp_eff.erase(ck)
						g["copied_eff"] = cp_eff
						sim.log_line("  「%s」复制「%s」的技能描述（贴附期间生效）" % [
							sim.card_name(String(g["cid"])),
							sim.card_name(String(cp_host["cid"]))], "gold")
				sim._rad_hook("on_equip", s, {"uid": host_uid})
				# 贾克斯：当一件武装贴附到我身上时，可支付 [1] → 抽 1 张
				var eh: Variant = sim.unit_by_id(host_uid)
				if not eh.is_empty() \
						and bool(sim.eff_of(String(eh.get("cid", ""))).get("equip_pay_draw", false)) \
						and sim.available_energy(s) >= 1:
					sim._pay_single(s, {"energy": 1})
					sim.sync_rune_counters(s)
					sim.draw_cards(s, 1)
					sim.log_line("  「%s」被装配 → 支付 [1] 抽 1 张" % [
						sim.card_name(String(eh.get("cid", "")))], "good")
				# 厄斐琉斯：每当一件武装贴附到我身上 → 三选一（本回合未选过）
				if not eh.is_empty() \
						and bool(sim.eff_of(String(eh.get("cid", ""))).get("aphelios_attach", false)):
					sim._aphelios_attach(eh)
				# FAQ 132：斯弗尔尚歌复制了厄斐琉斯的技能文本 → 这是同一贴附事件里
				# 的「第二份技能实例」，也会触发；它和原技能各自独立记录已选效果。
				if not eh.is_empty():
					var gcopied: Dictionary = g.get("copied_eff", {})
					if bool(gcopied.get("aphelios_attach", false)):
						var gkey = "gear:%d:%d" % [int(g["uid"]),
							int(g.get("attach_gen", 0))]
						sim._aphelios_attach(eh, gkey, "斯弗尔尚歌")
				# 可疑的眼镜：装配时该单位变为另一名友方单位的复制体
				if bool(sim.eff_of(String(g["cid"])).get("equip_copy_ally", false)):
					sim._apply_gear_copy(g, host_uid)
				# 装备 +[S] 可能把宿主推过 5（牧人的传家宝 +2）：装配一完成就补扫传奇。
				sim._scan_strong_units_if_idle()
				return


## 可疑的眼镜：此牌所装配的单位变为另一名友方单位的复制体。
## 原型自动选择战力最高的其他友方；卸下/摧毁时还原原卡面。




static func _apply_gear_copy(sim: Variant, g: Dictionary, host_uid: int) -> void:
	var host: Variant = sim.unit_by_id(host_uid)
	if host.is_empty():
		return
	var cands: Array = []
	for u in sim.units:
		if int(u["side"]) == int(host["side"]) and int(u["uid"]) != host_uid:
			cands.append(u)
	if cands.is_empty():
		sim.log_line("  「%s」：没有其他友方单位可复制" % sim.card_name(String(g["cid"])), "sys")
		return
	# 人类 / 策略侧：真实选择复制对象；AI 侧仍自动取最高战力。
	if (sim._human_controls(int(host["side"])) or sim._policy_controls(int(host["side"]))):
		sim.pending_target = {"side": int(host["side"]), "kind": "gear_copy_pick",
			"src_uid": host_uid, "cid": String(g["cid"]), "scope": "own",
			"gear": g, "host_uid": host_uid}
		sim.log_line("  「%s」：选择另一名友方单位作为复制对象" % sim.card_name(String(g["cid"])), "sys")
		sim.changed.emit()
		return
	var best: Dictionary = {}
	for u in cands:
		if best.is_empty() or sim._eff_might(u) > sim._eff_might(best):
			best = u
	sim._apply_gear_copy_to(g, host_uid, best)






static func _apply_gear_copy_to(sim: Variant, g: Dictionary, host_uid: int, best: Dictionary) -> void:
	var host: Variant = sim.unit_by_id(host_uid)
	if host.is_empty() or best.is_empty():
		return
	g["copy_saved"] = {"cid": String(host["cid"])}
	g["copy_host"] = host_uid
	# FAQ 28：每次复制都是新的技能实例。用「装备 uid + 本次贴附世代」标记；
	# 同一件眼镜卸下再贴附会得到新的世代 → 复制所得主动技刷新（不使用单位级 t_used）。
	g["copy_gen"] = int(g.get("attach_gen", sim._gear_attach_gen))
	g["copy_skill_used"] = []
	host["copy_gear_uid"] = int(g["uid"])
	host["copy_gen"] = int(g["copy_gen"])
	host["cid"] = String(best["cid"])
	host["card"] = best["card"]
	host.erase("eff_might")
	sim._cid_gen += 1
	sim.log_line("  「%s」：装配单位变为友方「%s」的复制体" % [
		sim.card_name(String(g["cid"])), sim.card_name(String(best["cid"]))], "gold")


## 还原被可疑的眼镜复制过的单位卡面。




static func _restore_gear_copy(sim: Variant, g: Dictionary) -> void:
	if not g.has("copy_saved"):
		return
	var hu: Variant = sim.unit_by_id(int(g.get("copy_host", -1)))
	if not hu.is_empty():
		var sv: Dictionary = g["copy_saved"]
		hu["cid"] = String(sv.get("cid", String(hu["cid"])))
		if sim.cards.has(String(hu["cid"])):
			hu["card"] = sim.cards[String(hu["cid"])]
		hu.erase("eff_might")
		hu.erase("copy_gear_uid")
		hu.erase("copy_gen")
		sim._cid_gen += 1
	g.erase("copy_saved")
	g.erase("copy_host")
	g.erase("copy_gen")
	g.erase("copy_skill_used")


## 宿主单位被摧毁 → 其上的装备回装备区（官方：装备随单位移动，单位离场则装备离场）
