extends RefCounted
## BattleBfTriggers（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _bf_on_conquer(sim: Variant, bf: int, s: int, force_optional: bool = false) -> void:
	var bid: Variant = sim.bf_id(bf)
	# 卡莎（ogn-039/039a/ven-sp1）：「当我征服一处战场时，抽一张牌。」
	# 旧实现只在「战斗胜利全灭守方」路径直接抽 —— 和平征服（进占空战场）不触发
	# （2026-11-18 用户实测）。统一在此结算；战斗胜利路径的直接抽牌已移除，避免双倍。
	for u_cd in sim.units_in_bf(s, bf):
		if bool(sim.eff_of(String(u_cd["cid"])).get("on_conquer_draw", false)):
			sim.draw_cards(s, 1)
			sim.log_line("  「%s」：征服一处战场 → 抽 1 张" % [
				sim.card_name(String(u_cd["cid"]))], "good")
	match bid:
		"sfd-210-221":  # 传奇殿堂：付 [1] 让传奇变为活跃
			if not force_optional and sim._cost_affordable(s, {"energy": 1}) \
					and sim._bf_offer_optional(s, bf, bid, "conquer",
						"你可以选择支付 [1]，以此让你的传奇变为活跃状态。"):
				return
			if sim._cost_affordable(s, {"energy": 1}):
				sim._pay_single(s, {"energy": 1})
				sim.legend_t_used[s] = false
				sim.log_line("  「传奇殿堂」：支付 [1] → 传奇变为活跃", "good")
		"ogn-287-298":  # 雷霆之纹：必须回收一枚符文
			if not (sim.ps[s]["rune_field"] as Array).is_empty():
				sim._pay_single(s, {"power_any": 1})
				sim.sync_rune_counters(s)
				sim.log_line("  「雷霆之纹」：回收 1 枚符文", "sys")
		"ogn-298-298":  # 祖安地沟：弃 1 抽 1（必发；弃哪张由该侧自己选）
			var gh: Array = sim.ps[s]["hand"]
			if gh.is_empty():
				sim.draw_cards(s, 1)
			elif sim.pending_discard.is_empty():
				# 真人：挂弃牌浮层自己选；AI / 无头：同一套流程里按估值弃最没用的一张。
				# 弃完由 _finish_pending_discard 补抽 1（then_draw=1）。
				sim._queue_discard(s, bid, 1, 1, "「祖安地沟」征服")
				if not sim._human_controls(s):
					sim.auto_resolve_discard(s)
				else:
					return
			else:
				# 已有别的弃牌待决（极端重叠）：保持旧的即时弃牌，避免覆盖待决。
				var dc = String(gh.pop_back())
				sim._trash_add(s, dc)
				sim.discarded_this_turn[s] = int(sim.discarded_this_turn[s]) + 1
				sim.log_line("  「祖安地沟」：弃置「%s」" % sim.card_name(dc), "sys")
				sim.draw_cards(s, 1)
		"sfd-212-221":  # 雷区：烧 2
			sim.burn_cards(s, 2)
			sim.log_line("  「雷区」：主牌堆顶 2 张进入废牌堆", "bad")
		"sfd-220-221":  # 珍宝堆：付 [1] 打金币
			if sim._cost_affordable(s, {"energy": 1}) and not force_optional \
					and sim._bf_offer_optional(s, bf, bid, "conquer",
						"你可以选择支付 [1]，以此打出一名休眠的「金币」装备指示物。"):
				return
			if sim._cost_affordable(s, {"energy": 1}):
				sim._pay_single(s, {"energy": 1})
				sim.deploy_coin(s, false)
				sim.log_line("  「珍宝堆」：支付 [1] → 打出休眠「金币」", "good")
		"sfd-207-221":  # 帝王神坛：付 [1] 让此处一名友方回手，在此处打出 2[S] 黄沙士兵
			var dais_u: Array = sim.units_in_bf(s, bf)
			if not dais_u.is_empty() and sim._cost_affordable(s, {"energy": 1}) \
					and not force_optional \
					and sim._bf_offer_optional(s, bf, bid, "conquer",
						"你可以选择支付 [1]，并让此处你控制的一名单位返回手牌。若如此做，在此处打出一名 2[S]「黄沙士兵」。"):
				return
			if not dais_u.is_empty() and sim._cost_affordable(s, {"energy": 1}):
				dais_u.sort_custom(func(a, b): return sim._eff_might(a) < sim._eff_might(b))
				var du0: Dictionary = dais_u[0]
				var dun: Variant = sim.card_name(String(du0["cid"]))
				sim._pay_single(s, {"energy": 1})
				sim._return_unit_to_hand(du0)
				sim._spawn_token_at(s, 2, bf, false, "黄沙士兵")
				sim.recompute_control()
				sim.log_line("  「帝王神坛」：支付 [1]，「%s」返回手牌 → 在此处打出 2[S]「黄沙士兵」" % [
					dun], "good")
		"unl-217-219":  # 捕猎场：过量伤害 ≥3 → 1[S] 战鹰（法盾）
			if sim.last_combat_overkill >= 3:
				sim._spawn_token(s, 1, "战鹰", {"spell_shield": true})
				sim.log_line("  「捕猎场」：过量伤害 %d ≥3 → 打出 1[S]「战鹰」" % [
					sim.last_combat_overkill], "good")
		"sfd-221-221":  # 月帷祭坛：让一件友方装备活跃 / 卸除武装
			# 装备包括「单位装备」（规则 149/152：散装机械魄罗等既是单位也是装备）。
			# 优先让刚在此处征服的休眠单位装备活跃（通常是刚进场的那只魄罗），
			# 其次才是装备区里的休眠装备，最后是其他战场的单位装备。
			var rg_u: Dictionary = {}
			var rg_u_might = -1
			for u0 in sim.units:
				if int(u0["side"]) != s \
						or not sim.is_unit_gear(String(u0.get("cid", ""))) \
						or not bool(u0.get("exhausted", false)):
					continue
				if sim.bf_of(int(u0.get("col", -1)), int(u0.get("row", -1))) != bf:
					continue
				var m0: Variant = sim._eff_might(u0)
				if m0 > rg_u_might:
					rg_u_might = m0
					rg_u = u0
			var rg_g: Dictionary = {}
			for g0 in (sim.gear[s] as Array):
				if bool(g0.get("exhausted", false)):
					rg_g = g0
					break
			if rg_u.is_empty() and rg_g.is_empty():
				for u1 in sim.units:
					if int(u1["side"]) != s \
							or not sim.is_unit_gear(String(u1.get("cid", ""))) \
							or not bool(u1.get("exhausted", false)):
						continue
					var m1: Variant = sim._eff_might(u1)
					if m1 > rg_u_might:
						rg_u_might = m1
						rg_u = u1
			var has_ex_gear = not rg_u.is_empty() or not rg_g.is_empty()
			if has_ex_gear and not force_optional \
					and sim._bf_offer_optional(s, bf, bid, "conquer",
						"你可以选择让一件友方装备（含单位装备）变为活跃状态。"):
				return
			if not rg_u.is_empty():
				rg_u["exhausted"] = false
				sim.log_line("  「月帷祭坛」：单位装备「%s」变为活跃" % [
					sim.card_name(String(rg_u["cid"]))], "good")
			elif not rg_g.is_empty():
				rg_g["exhausted"] = false
				sim.log_line("  「月帷祭坛」：一件友方装备变为活跃", "good")
		"sfd-217-221":  # 权能之座：每控制一处其他战场抽 1
			var other_n = 0
			for b in range(3):
				if b != bf and int(sim.control[b]) == s:
					other_n += 1
			if other_n > 0:
				sim.draw_cards(s, other_n)
				sim.log_line("  「权能之座」：控制 %d 处其他战场 → 抽 %d 张" % [other_n, other_n], "good")
		"ogn-282-298":  # 希拉娜修道院：消耗增益抽 1
			var has_gain = false
			for u_g0 in sim.units_in_bf(s, bf):
				if int(u_g0.get("gain", 0)) > 0:
					has_gain = true
					break
			if has_gain and not force_optional \
					and sim._bf_offer_optional(s, bf, bid, "conquer",
						"你可以选择消耗此处一名友方单位的一个 [增益]，以此抽一张牌。"):
				return
			for u_g in sim.units_in_bf(s, bf):
				if int(u_g.get("gain", 0)) > 0:
					u_g["gain"] = int(u_g["gain"]) - 1
					sim.draw_cards(s, 1)
					sim.log_line("  「希拉娜修道院」：消耗「%s」的增益 → 抽 1 张" % [
						sim.card_name(String(u_g["cid"]))], "good")
					break
		"sfd-207-221":  # 帝王神坛：付1 回手本单位 → 此处 2[S] 沙兵
			var back_u: Dictionary = {}
			for u_b in sim.units_in_bf(s, bf):
				if not bool(u_b.get("is_token", false)):
					back_u = u_b
					break
			if not back_u.is_empty() and sim._cost_affordable(s, {"energy": 1}):
				sim._pay_single(s, {"energy": 1})
				var bcid = String(back_u["cid"])
				sim.units.erase(back_u)
				(sim.ps[s]["hand"] as Array).append(bcid)
				sim._spawn_token_at(s, 2, bf, true, "黄沙士兵")
				sim.log_line("  「帝王神坛」：回收「%s」→ 此处打出 2[S]「黄沙士兵」" % [
					sim.card_name(bcid)], "good")
		"ogn-291-298":  # 烛光圣殿：看顶 2 可回收
			sim.predict(s, 2, "ogn-291-298")
			sim.log_line("  「烛光圣殿」：查看主牌堆顶 2 张", "good")
		"ven-162-166":  # 藏古之漠：符文 ≤4 → 付1 抽1
			if (sim.ps[s]["rune_field"] as Array).size() <= 4 \
					and sim._cost_affordable(s, {"energy": 1}) and not force_optional \
					and sim._bf_offer_optional(s, bf, bid, "conquer",
						"你控制的符文数量不多于四枚。你可以选择支付 [1]，以此抽一张牌。"):
				return
			if (sim.ps[s]["rune_field"] as Array).size() <= 4 \
					and sim._cost_affordable(s, {"energy": 1}):
				sim._pay_single(s, {"energy": 1})
				sim.draw_cards(s, 1)
				sim.log_line("  「藏古之漠」：控制符文 ≤4 → 支付 [1] 抽 1 张", "good")
		"rad-166-167":  # 破败修道院：弃1 + 休眠符文（选发；弃哪张由玩家决定）
			var rh: Array = sim.ps[s]["hand"]
			if rh.is_empty():
				sim.log_line("  「破败修道院」：手牌为空 → 无法发动", "sys")
				return
			if not force_optional \
					and sim._bf_offer_optional(s, bf, bid, "conquer",
						"你可以选择弃置一张手牌。若如此做，召出一枚休眠的符文。"):
				return
			if sim.ui_reactions and not sim._ai_decides(s):
				# 弃牌是费用：交给弃牌浮层让玩家自己挑，弃完由 resolve_discard 召符文。
				sim._queue_discard(s, bid, 1, 0, "战场「%s」" % sim.bf_label(bf))
				if not sim.pending_discard.is_empty():
					sim.pending_discard["then_channel"] = 1
			else:
				var rc = String(rh.pop_back())
				sim._trash_add(s, rc)
				sim.discarded_this_turn[s] = int(sim.discarded_this_turn[s]) + 1
				sim.log_line("  「破败修道院」：弃置「%s」" % sim.card_name(rc), "sys")
				sim.channel_exhausted_rune(s, 1)
				sim.log_line("  「破败修道院」：召出 1 枚休眠符文", "good")
		"rad-162-167":  # 野火帮秘密基地：本回合下一名单位获得 [急速]
			sim.bf_next_unit_haste[s] = true
			sim.log_line("  「野火帮秘密基地」：本回合下一名单位获得 [急速]", "good")
		_:
			pass




static func _bf_on_hold(sim: Variant, bf: int, s: int, force_optional: bool = false) -> void:
	var bid: Variant = sim.bf_id(bf)
	match bid:
		"ogn-275-298":  # 团结圣坛：1[S] 随从到基地
			sim._spawn_token(s, 1, "随从")
			sim.log_line("  「团结圣坛」：打出 1[S]「随从」到基地", "good")
		"ogn-280-298":  # 帝柳之林：抽 1
			sim.draw_cards(s, 1)
			sim.log_line("  「帝柳之林」：据守 → 抽 1 张", "good")
		"ogn-288-298":  # 星尖峰：可召 1 休眠符文
			if not force_optional \
					and sim._bf_offer_optional(s, bf, bid, "hold",
						"你可以选择召出一枚休眠的符文。"):
				return
			if sim.channel_exhausted_rune(s, 1) > 0:
				sim.log_line("  「星尖峰」：召出 1 枚休眠符文", "good")
		"rad-160-167":  # 星界绝景：符文牌堆为空 → 得 1 分
			if (sim.ps[s]["rune_deck"] as Array).is_empty():
				sim._grant_bonus_score(s, "星界绝景")
				sim.log_line("  「星界绝景」：符文牌堆为空 → 获得 1 分", "good")
		"ven-165-166":  # 影流寺院：燃烧 3
			sim.burn_cards(s, 3)
			sim.log_line("  「影流寺院」：燃烧 3", "bad")
		"sfd-219-221":  # 彩纸灵树：每名玩家召 1 休眠符文
			for sd in range(2):
				sim.channel_exhausted_rune(sd, 1)
			sim.log_line("  「彩纸灵树」：每名玩家召出 1 枚休眠符文", "good")
		"sfd-214-221":  # 能量枢纽：付 [A][A][A][A] 额外 1 分
			var cost4 = {"power_any": 4}
			if sim._cost_affordable(s, cost4) and not force_optional \
					and sim._bf_offer_optional(s, bf, bid, "hold",
						"你可以选择支付 [A][A][A][A]，以此额外获得 1 分。"):
				return
			if sim._cost_affordable(s, cost4):
				sim._pay_single(s, cost4)
				sim.sync_rune_counters(s)
				sim._grant_bonus_score(s, "能量枢纽")
				sim.log_line("  「能量枢纽」：支付 [A][A][A][A] → 额外 1 分", "good")
		"unl-207-219":  # 业余排练厅：可将此处一名单位移回基地
			if not sim.units_in_bf(s, bf).is_empty() and not force_optional \
					and sim._bf_offer_optional(s, bf, bid, "hold",
						"你可以选择将此处的一名单位移动到其基地。"):
				return
			var mv_u: Dictionary = {}
			for u_m in sim.units_in_bf(s, bf):
				mv_u = u_m
				break
			if not mv_u.is_empty():
				sim.place_unit(mv_u, sim.LOC_BASE)
				sim.log_line("  「业余排练厅」：「%s」移回基地" % [
					sim.card_name(String(mv_u["cid"]))], "good")
		"ogn-281-298":  # 圣化之墓：英雄区为空时，英雄从废牌堆返回英雄区
			var hid_s: Variant = String(sim.hero_for_side(s).get("id", ""))
			if hid_s != "" and bool(sim.hero_played[s]):
				var ht: Array = sim.ps[s]["trash"]
				var hi_s = ht.rfind(hid_s)
				if hi_s >= 0 and not force_optional \
						and sim._bf_offer_optional(s, bf, bid, "hold",
							"你的英雄区域已无英雄单位牌。你可以选择让该英雄从废牌堆中返回英雄区域。"):
					return
				if hi_s >= 0:
					ht.remove_at(hi_s)
					sim.hero_played[s] = false
					sim.log_line("  「圣化之墓」：英雄「%s」从废牌堆返回英雄区" % [
						sim.card_name(hid_s)], "good")
		"ogn-293-298":  # 宏伟广场：此处 ≥7 名单位 → 立即胜利
			if sim.units_in_bf(s, bf).size() >= 7 and sim.winner == -1:
				sim.winner = s
				sim.log_line("  「宏伟广场」：此处 %d 名单位 ≥7 → %s 获胜" % [
					sim.units_in_bf(s, bf).size(), sim.side_name(s)], "gold")
				sim.finished.emit(s)
		"ogn-283-298":  # 纳沃利角斗场：给予此处一名单位增益
			var ng_u: Dictionary = {}
			for u_n in sim.units_in_bf(s, bf):
				ng_u = u_n
				break
			if not ng_u.is_empty():
				sim._grant_gain(ng_u)
				sim.log_line("  「纳沃利角斗场」：「%s」获得 [增益]" % [
					sim.card_name(String(ng_u["cid"]))], "good")
		"unl-216-219":  # 皮城学院：下一个法术获得回响
			sim.next_spell_echo[s] = 1
			sim.log_line("  「皮城学院」：本回合下一个法术获得 [回响]", "good")
		"unl-219-219":  # 海力亚秘库：本回合非指示物单位费用 +1
			sim.bf_unit_penalty_turn[s] = sim.turn
			sim.log_line("  「海力亚秘库」：本回合非指示物单位费用 +1", "sys")
		# 流星疗泉的效果是「在此处打出单位时」触发，不在据守时触发（见 play_card）。
		"ogn-286-298":  # 清算人竞技场：激活此处单位的征服效果（不实际征服）
			# FAQ 65：等同于假设此处发生了征服，检查单位的征服触发条件；
			# 但征服本身没有发生 → 不调用 try_score（不会得分），且
			# 「未受控制的战场」等剩余条件仍按实际情况判定（永恩不触发）。
			for u_c in sim.units_in_bf(s, bf):
				var ce: Variant = sim.eff_of(String(u_c["cid"]))
				# on_conquer_draw 在真征服时由 _bf_on_conquer 结算；据守不是征服，
				# 这里按「激活征服效果」补触发。
				if bool(ce.get("on_conquer_draw", false)):
					sim.draw_cards(s, 1)
					sim.log_line("  「%s」：征服效果被激活 → 抽 1 张" % [
						sim.card_name(String(u_c["cid"]))], "good")
				sim._apply_unit_conquer_effects(s, bf, u_c, false)
			sim.log_line("  「清算人竞技场」：激活此处单位的征服效果（未实际征服）", "good")
		_:
			pass


