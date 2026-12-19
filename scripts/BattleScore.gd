extends RefCounted
## 计分 / 胜利判定共享层（从 BattleSim 拆分）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 造成循环依赖。


## 艾翁：我方有艾翁，且我方全部单位的属性标签合计覆盖鸟类/猫科/犬形/魄罗
static func _has_ivern_all_tags(sim: Variant, s: int) -> bool:
	var has_ivern := false
	for u in sim.units:
		if int(u["side"]) == s \
				and bool(sim.eff_of(String(u["cid"])).get("score_if_all_animal_tags", false)):
			has_ivern = true
			break
	if not has_ivern:
		return false
	var have := {}
	for u in sim.units:
		if int(u["side"]) != s:
			continue
		var uc: Dictionary = u.get("card", {})
		if uc.is_empty():
			uc = sim.cards.get(String(u["cid"]), {})
		for t in (uc.get("tags", []) as Array):
			have[String(t)] = true
		for t in (sim.unit_extra_tags.get(int(u["uid"]), []) as Array):
			have[String(t)] = true
	for t in ["Bird", "Cat", "Dog", "Poro"]:
		if not have.has(t):
			return false
	return true


## 攀圣长阶：使赢得游戏所需的分数加 +1。
static func win_score(sim: Variant) -> int:
	for b in range(3 if sim.pit_active else 2):
		var bid: String = String(sim.bf_id(b))
		if bid == "ogn-276-298" or bid == "ogn-276a-298":
			return sim.WIN_SCORE + 1
	return sim.WIN_SCORE


## 遗忘丰碑（SFD-209）：每名玩家在各自第三回合开始前，不能从此处得分，
## 也不会触发征服/据守效果（官方 FAQ VEN 114-115）。
static func _bf_blocks_scoring(sim: Variant, bf: int, s: int) -> bool:
	return sim.bf_id(bf) == "sfd-209-221" and sim.own_turn_number(s) < 3


## 缇亚娜：战场上的敌方单位令本玩家无法获得分数。
static func _enemy_score_blocked(sim: Variant, s: int) -> bool:
	for bu in sim.units:
		if int(bu["side"]) != s and sim.bf_of(int(bu["col"]), int(bu["row"])) >= 0 \
				and bool(sim.eff_of(String(bu["cid"])).get("block_enemy_score_here", false)):
			return true
	return false


## 计分主入口：本回合在某战场得分（含征服 / 据守触发与胜利判定）。
static func try_score(sim: Variant, s: int, bf: int, kind: String) -> void:
	if sim.winner != -1:
		return
	# 遗忘丰碑：第三回合开始前，此处既不得分，也不触发征服/据守效果。
	if sim._bf_blocks_scoring(bf, s):
		sim.log_line("  「遗忘丰碑」：%s 尚未到第三回合 → 此处本次得分与触发均被阻止" % [
			sim.side_name(s)], "sys")
		return
	var key := "%d_%d" % [s, bf]
	if bool(sim.scored.get(key, false)):
		sim.log_line("%s 本回合在战场 %s 已得过 1 分（每战场每回合上限 1 分）" % [
			sim.side_name(s), "A" if bf == 0 else ("B" if bf == 1 else "巢穴")], "sys")
		return
	# [部署]：对手据守此处 → 摧毁其部署在该战场的装备。
	# 这是「据守行动」本身的触发，先于得分结算（得分被替换/阻止也照常摧毁）。
	if kind == "hold":
		sim._destroy_deploy_gears_held_by(s, bf)
	# 章獭：任一玩家在其第一或第二个回合通过征服/据守得分 → 改为抽 1 张
	var oct_on := false
	for ou in sim.units:
		if sim.bf_of(int(ou["col"]), int(ou["row"])) >= 0 \
				and bool(sim.eff_of(String(ou["cid"])).get("score_to_draw_first_two_turns", false)):
			oct_on = true
			break
	# 得分被替换 ≠ 征服/据守没发生：章獭只替换「得分」，单位与战场的
	# 「当我征服/据守」触发仍须结算（否则卡莎等会整段不触发）。
	var score_replaced := false
	if oct_on and sim.own_turn_number(s) <= 2:
		sim.scored[key] = true
		sim.draw_cards(s, 1)
		sim.log_line("  「章獭」：%s 在其第 %d 回合得分 → 改为抽 1 张" % [
			sim.side_name(s), sim.own_turn_number(s)], "good")
		score_replaced = true
	var p: Dictionary = sim.ps[s]
	if kind == "hold":
		sim._rad_hook("on_hold", s, {"bf": bf})
	elif kind == "conquer":
		sim._rad_hook("on_conquer", s, {"bf": bf})
		sim._rad_hook("on_conquer_uncontrolled", s, {"bf": bf})
	# 俄洛伊：得分（征服 / 据守）时，打出一名具有「比尔吉沃特」属性的 1[S]「触手」
	if kind == "conquer" or kind == "hold":
		for u_ct in sim.units_in_bf(s, bf):
			if bool(sim.eff_of(String(u_ct["cid"])).get("on_conquer_token", false)):
				sim._spawn_token_at(s, 1, bf, false, "触手")
				sim.log_line("  「%s」：得分 → 打出一名 1[S]「触手」" % [
					sim.card_name(String(u_ct["cid"]))], "good")
				break
	sim._rad_hook("on_attack_here", s, {"bf": bf})
	# 通用战场触发（征服 / 据守）：有 UI 时先上结算链，给对手响应机会（383.3）；
	# 无 UI / AI 自对弈仍走同步结算，保持原回归口径。
	# 每回合每处战场只处理一次：开始阶段会因触发链暂停后重入本函数，
	# 必须靠标记避免把同一个触发再次入链 / 再次同步执行。
	var bf_chained := false
	if kind == "conquer":
		if sim._bf_first(s, bf, "bf_trigger_conquer"):
			bf_chained = sim._bf_place_trigger(bf, s, "conquer")
			if not bf_chained:
				sim._bf_on_conquer(bf, s)
		else:
			bf_chained = true
	elif kind == "hold":
		if sim._bf_first(s, bf, "bf_trigger_hold"):
			if not sim._bf_place_trigger(bf, s, "hold"):
				sim._bf_on_hold(bf, s)
	# 缇亚娜（SFD）：只阻止「获得分数」，不阻止征服/据守动作及其触发式技能。
	# 官方 FAQ VEN 43：你依然可以征服并据守战场，并获得相应的征服与据守触发效果。
	var score_blocked: bool = bool(sim._enemy_score_blocked(s))
	if score_blocked:
		sim.log_line("  「缇亚娜」位于战场 → %s 无法获得分数" % sim.side_name(s), "sys")
	# 沉没神庙：征服时以 [强力] 单位触发（与是否得分无关）。
	# 已上链的战场触发由链结算统一补这两段，避免重复执行。
	if kind == "conquer" and not bf_chained:
		sim._bf_powerful_conquer_draw(bf, s)
		# 巨神峰之巅：征服此处 → 本回合结束时让最多两枚符文变为活跃。
		if sim.bf_id(bf) == "ogn-289-298":
			sim.bf_peak_pending[s] = int(sim.bf_peak_pending[s]) + 2
			sim.log_line("  「巨神峰之巅」：%s 征服此处 → 本回合结束唤醒最多 2 枚符文" % [
				sim.side_name(s)], "good")
	if not score_blocked and not score_replaced:
		if int(p["score"]) + 1 >= sim.win_score():
			# 规则 473.1.b.1：只有「征服」获得的最后一分受限制——本回合必须已在
			# 每个战场得分（本次征服的战场算作本次得分），否则改为抽一张牌。
			# 旧实现把「本次征服」排除在外，导致「据守 A + 征服 B」拿不到第 8 分。
			var bf_total := 3 if sim.pit_active else 2
			var every_other_scored := true
			for x in range(bf_total):
				if x == bf:
					continue
				if not bool(sim.scored.get("%d_%d" % [s, x], false)):
					every_other_scored = false
					break
			if kind != "hold" and not every_other_scored:
				sim.scored[key] = true
				sim.log_line("⚠ 第 8 分条件不满足：本回合尚未在每个战场得分 → 改为抽 1 张牌", "bad")
				sim.draw_cards(s, 1)
				score_replaced = true
		if not score_replaced:
			p["score"] = int(p["score"]) + 1
			sim.scored[key] = true
			if kind == "hold":
				sim.stat_holds += 1
				var st_h: Dictionary = sim.stat_side[s]
				st_h["holds"] = int(st_h["holds"]) + 1
			else:
				sim.stat_conquers += 1
				var st_c: Dictionary = sim.stat_side[s]
				st_c["conquers"] = int(st_c["conquers"]) + 1
			# 翠神：得分后把「草丛」换回原战场。
			if bf >= 0 and bf < sim.bf_grass.size() and bool(sim.bf_grass[bf]) \
					and int(sim.bf_grass_owner[bf]) == s:
				sim.bf_grass[bf] = false
				sim.bf_grass_owner[bf] = -1
				sim.log_line("  「翠神」：得分后「草丛」换回原战场", "sys")
			sim.log_line("+1 分 · %s · %s → %s %d/%d" % [
				"据守 Hold" if kind == "hold" else "征服 Conquer",
				"男爵巢穴" if bf == 2 else ("战场 A" if bf == 0 else "战场 B"),
				sim.side_name(s), p["score"], sim.win_score()], "good")
			# VEN 内瑟斯 [已强化]：当我征服一处战场时，你获得 1 分。
			if kind == "conquer":
				for u_cb in sim.units_in_bf(s, bf):
					var cb_n := int(sim.kw_of(u_cb).get("on_conquer_bonus_score", 0))
					if cb_n > 0:
						p["score"] = int(p["score"]) + cb_n
						sim.log_line("  「%s」[已强化]：征服此处 → 额外获得 %d 分（现 %d）" % [
							sim.card_name(String(u_cb["cid"])), cb_n, int(p["score"])], "gold")
						break
			# UNL 艾翁：征服或据守时，我方单位合计拥有四种动物标签 → 额外获得 1 分
			if sim._has_ivern_all_tags(s):
				p["score"] = int(p["score"]) + 1
				sim.log_line("  「艾翁」：鸟类 / 猫科 / 犬形 / 魄罗 齐备 → 额外获得 1 分（现 %d）" % [
					int(p["score"])], "gold")
	# UNL 延迟状态：艾希放逐归还（仅据守）/ 地沟区地图对手得分抽牌
	if kind == "hold":
		sim._return_exiled_on_hold(s)
	# 得分被替换（章獭 / 末分规则）时没有真正得分，对手的「得分后」钩子不触发；
	# 但下面的征服/据守触发仍照常结算。
	if not score_blocked and not score_replaced:
		sim._opponent_score_hooks(s)
	# 传奇补充表：征服 / 据守事件
	if kind == "conquer":
		sim.legend_trigger("conquer", s, {"bf": bf, "overkill": sim.last_combat_overkill})
	else:
		sim.legend_trigger("hold", s, {"bf": bf})
	# [狩猎]：征服或据守时获得经验
	sim.hunt_on_score(s, bf)
	# SFD 征服/据守触发
	if kind == "conquer" and not (sim.conquered_this_turn[s] as Array).has(bf):
		(sim.conquered_this_turn[s] as Array).append(bf)
	var score_units: Array = sim.units_in_bf(s, bf).duplicate()
	if kind == "hold":
		# UNL 苍蓝雕纹魔像：你据守此处时的据守效果额外触发一次（其他单位的据守效果）
		for hu_x in score_units.duplicate():
			if not bool(sim.eff_of(String(hu_x["cid"])).get("double_hold_trigger", false)):
				continue
			var extra_hold: Array = []
			for hu_y in sim.units_in_bf(s, bf):
				if int(hu_y["uid"]) != int(hu_x["uid"]):
					extra_hold.append(hu_y)
			if not extra_hold.is_empty():
				score_units = score_units + extra_hold
				sim.log_line("  「%s」：此处据守效果额外触发一次" % [
					sim.card_name(String(hu_x["cid"]))], "gold")
			break
	for u in score_units:
		var ue: Dictionary = sim.eff_of(String(u["cid"]))
		if kind == "hold":
			var hd := int(ue.get("on_hold_draw", 0))
			if hd > 0:
				sim.draw_cards(s, hd)
				sim.log_line("  「%s」据守战场 → 抽 %d 张" % [sim.card_name(String(u["cid"])), hd], "good")
			# 奎桑提：据守一处战场 → 召出一枚符文（2026-11-26 补实装）。
			var hcr := int(ue.get("on_hold_channel_rune", 0))
			if hcr > 0:
				sim.channel_runes(s, hcr)
				sim.log_line("  「%s」据守战场 → 召出 %d 枚符文" % [
					sim.card_name(String(u["cid"])), hcr], "good")
			# 慎：此处受你控制的其他单位有且仅有一个 → 抽 1 张
			if bool(ue.get("on_hold_draw_if_solo_ally", false)):
				var others_h := 0
				for ou_h in sim.units_in_bf(s, bf):
					if int(ou_h["uid"]) != int(u["uid"]):
						others_h += 1
				if others_h == 1:
					sim.draw_cards(s, 1)
					sim.log_line("  「%s」据守战场：此处另有一名友方单位（恰好一名）→ 抽 1 张" % [
						sim.card_name(String(u["cid"]))], "good")
				else:
					sim.log_line("  「%s」据守战场：此处其他友方单位数为 %d（非 1）→ 不抽牌" % [
						sim.card_name(String(u["cid"])), others_h], "sys")
			# UNL 特雷弗·达顿尔：据守一处战场 → 在此处打出一名活跃的 3[S]「精灵」（[瞬息]）
			var hst: Dictionary = ue.get("on_hold_spawn_token", {})
			if not hst.is_empty():
				for _hs in range(int(hst.get("n", 1))):
					sim._spawn_token_at(s, int(hst.get("might", 3)), bf,
						bool(hst.get("active", true)),
						String(hst.get("token_name", "精灵")),
						(hst.get("kw", {}) as Dictionary),
						bool(hst.get("fleeting", false)))
				sim.log_line("  「%s」据守战场 → 在此处打出一名 %d[S]「%s」" % [
					sim.card_name(String(u["cid"])), int(hst.get("might", 3)),
					String(hst.get("token_name", "精灵"))], "good")
			# 奥恩 / 艾翁：据守时也「看顶 N 张、选 1 张入手机」。
			var hpp: Dictionary = ue.get("on_hold_peek_pick", {})
			if not hpp.is_empty():
				sim._open_peek_pick_pending(s, String(u["cid"]), hpp)
				if sim._ai_decides(s) and not sim.pending_target.is_empty():
					sim._auto_resolve_pending()
			# ---------- RAD 孤儿据守标记收口（此前仅有数据、无派发） ----------
			var hpn := int(ue.get("on_hold_predict", 0))
			if hpn > 0:
				# 钟塔守护者：据守此处时 [洞察N]
				sim.predict(s, hpn, String(u["cid"]))
				if sim._ai_side_of(s) and not sim.pending_peek.is_empty():
					sim._auto_resolve_pending()
			# SFD 显赫金主：据守此处 → 打出 N 个休眠「金币」
			var hcn := int(ue.get("on_hold_coin", 0))
			if hcn > 0:
				for _ci in range(hcn):
					sim.deploy_coin(s, false)
				sim.log_line("  「%s」据守战场 → 打出 %d 个休眠「金币」" % [
					sim.card_name(String(u["cid"])), hcn], "good")
			var hbn := int(ue.get("on_hold_bomb", 0))
			if hbn > 0:
				# 爆破猿：据守此处 → 该战场部署 N 个「炸弹」（同一战场，无需选点）
				for _bi in range(hbn):
					sim._deploy_bomb_at(s, bf)
				sim.log_line("  「%s」据守战场 → 此处部署 %d 个「炸弹」" % [
					sim.card_name(String(u["cid"])), hbn], "good")
			# 阿狸：当我据守一处战场时 → 你获得的分数 +1
			if bool(ue.get("on_hold_bonus_score", false)):
				sim._grant_bonus_score(s, "「%s」据守" % sim.card_name(String(u["cid"])))
				sim.log_line("  「%s」据守 → 额外 +1 分" % sim.card_name(String(u["cid"])), "gold")
			# 布里茨：当我据守一处战场时 → 把我送回所属手牌
			if bool(ue.get("on_hold_return_self_hand", false)):
				var hb_cid := String(u["cid"])
				sim.units.erase(u)
				sim.detach_gear_of(int(u["uid"]))
				(sim.ps[s]["hand"] as Array).append(hb_cid)
				sim.log_line("  「%s」据守 → 返回其所属手牌" % sim.card_name(hb_cid), "good")
			# 幽径守卫：据守时 → 可让废牌堆里的一名单位或装备返回手牌
			if bool(ue.get("on_hold_recall_trash", false)):
				var rt_i := -1
				for i_rt in range((sim.ps[s]["trash"] as Array).size()):
					var rt_cid := String((sim.ps[s]["trash"] as Array)[i_rt])
					var rt_ty: String = String(sim.primary_type(sim.cards.get(rt_cid, {})))
					if rt_ty == sim.CT_UNIT or rt_ty == sim.CT_GEAR:
						rt_i = i_rt
						break
				if rt_i < 0:
					sim.log_line("  「%s」据守：废牌堆没有单位/装备牌 → 效果落空" % [
						sim.card_name(String(u["cid"]))], "sys")
				else:
					var rt_got := String((sim.ps[s]["trash"] as Array)[rt_i])
					(sim.ps[s]["trash"] as Array).remove_at(rt_i)
					(sim.ps[s]["hand"] as Array).append(rt_got)
					sim.log_line("  「%s」据守：废牌堆「%s」返回手牌" % [
						sim.card_name(String(u["cid"])), sim.card_name(rt_got)], "good")
			# 兰博：据守 → 在你的基地打出一名 3[S]「机器人」
			var hr := int(ue.get("on_hold_robot", 0))
			if hr > 0:
				sim._spawn_token(s, hr, "机器人")
				sim.log_line("  「%s」据守 → 在基地打出一名 %d[S]「机器人」" % [
					sim.card_name(String(u["cid"])), hr], "good")
			if bool(ue.get("on_hold_facedown_score", false)) and not (sim.ambush[s] as Array).is_empty():
				# 伊芙琳：据守时若己方有正面朝下的待命牌 → 额外 1 分
				sim._grant_bonus_score(s, "伊芙琳·此处有正面朝下卡牌")
			# UNL 热情的播报员：据守 → 给予此处所有单位 [增益]
			if bool(ue.get("on_hold_gain_all_here", false)):
				var hg_n := 0
				for hg_u in sim.units_in_bf(s, bf):
					sim._grant_gain(hg_u)
					hg_n += 1
				if hg_n > 0:
					sim.log_line("  「%s」据守 → 此处 %d 个单位获得 [增益]" % [
						sim.card_name(String(u["cid"])), hg_n], "good")
			# UNL 娜美：据守 → 本回合下一名打出的单位以活跃状态进场并获得 [增益]
			if bool(ue.get("on_hold_next_unit_ready_gain", false)):
				sim.next_unit_ready_gain[s] = true
				sim.log_line("  「%s」据守 → 本回合下一名单位将以活跃状态进场并获得 [增益]" % [
					sim.card_name(String(u["cid"]))], "good")
			# UNL 娅希拉 / 苍蓝雕纹魔像：据守 → 在下一个主阶段开始时结算
			var hnm: Dictionary = ue.get("on_hold_next_main", {})
			if not hnm.is_empty():
				sim.next_main_queue.append({"side": s, "cid": String(u["cid"]),
					"bf": bf, "op": (hnm as Dictionary).duplicate(true)})
				sim.log_line("  「%s」据守 → 下一个主阶段开始时结算「%s」" % [
					sim.card_name(String(u["cid"])), String(hnm.get("op", ""))], "sys")
		if kind == "conquer":
			sim._apply_unit_conquer_effects(s, bf, u, true)
	if int(p["score"]) == 7:
		sim.log_line("⚠ 末分预警：第 8 分必须来自 Hold，或本回合已在每个战场得分；否则该分改为抽 1 张牌", "bad")
	# 194.2 / 194.2.b：≥胜利分且严格高于所有对手才获胜；同分则继续。
	sim._cleanup_check_victory()
	sim.request_cleanup(sim.CLEANUP_REASON_SCORE)


## 破例额外得分（泰达米尔/亚索等官方卡允许超出每战场每回合 1 分上限）。
static func _grant_bonus_score(sim: Variant, s: int, reason: String) -> void:
	if sim.winner != -1:
		return
	# 缇亚娜：任何来源的「获得分数」都被阻止（FAQ VEN 43-45）。
	if sim._enemy_score_blocked(s):
		sim.log_line("  「缇亚娜」位于战场 → %s 无法获得额外分数（%s）" % [
			sim.side_name(s), reason], "sys")
		return
	var p: Dictionary = sim.ps[s]
	p["score"] = int(p["score"]) + 1
	sim.cue_fired.emit("score_up", {"side": s, "score": int(p["score"])})
	sim.log_line("+1 分（额外·%s）· %s → %d/%d" % [reason, sim.side_name(s), p["score"], sim.win_score()], "good")
	sim._cleanup_check_victory()
	sim.request_cleanup(sim.CLEANUP_REASON_SCORE)


## 194.2 / 194.2.b：分数 ≥ 胜利分且严格高于所有对手才获胜；
## 同分达到胜利分时游戏继续，等待清理时拉开分差。
static func _cleanup_check_victory(sim: Variant) -> bool:
	if sim.winner != -1:
		return true
	var best := -1
	var best_score := -1
	var tie := false
	for s in range(2):
		var sc := int((sim.ps[s] as Dictionary).get("score", 0))
		if sc > best_score:
			best_score = sc
			best = s
			tie = false
		elif sc == best_score:
			tie = true
	if best_score >= sim.win_score() and not tie:
		sim.winner = best
		sim.log_line("🏆 %s 分数 %d 且高于对手 → 对局结束（T%d）" % [
			sim.side_name(best), best_score, sim.turn], "gold")
		sim.finished.emit(sim.winner)
		return true
	if best_score >= sim.win_score() and tie and sim._cleanup_tie_logged_turn != sim.turn:
		sim._cleanup_tie_logged_turn = sim.turn
		sim.log_line("ℹ 双方均达到 %d 分且同分 → 游戏继续，等待清理时拉开分差" % sim.win_score(), "sys")
	return false


## 地沟区地图：当一名对手得分时抽 1 张（挂在真实得分结算之后）。
static func _opponent_score_hooks(sim: Variant, scorer: int) -> void:
	for os in [0, 1]:
		if os == scorer:
			continue
		for g in (sim.gear[os] as Array):
			var n: int = int(sim.gear_eff_of(g).get("on_opponent_score_draw", 0))
			if n > 0:
				sim.draw_cards(os, n)
				sim.log_line("  「%s」：%s 得分 → %s 抽 %d 张" % [
					sim.card_name(String(g["cid"])), sim.side_name(scorer),
					sim.side_name(os), n], "good")