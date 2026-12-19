extends RefCounted
## BattleGear（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func activate_gear(sim: Variant, gu: int, s: int = -1) -> bool:
	if not sim.ui_reactions:
		return sim._activate_gear_impl(gu, s)
	sim._fepr_enter(sim.FeprStage.CONFIRM)
	var ok: Variant = sim._activate_gear_impl(gu, s)
	sim._fepr_exit()
	return ok




static func _activate_gear_impl(sim: Variant, gu: int, s: int = -1) -> bool:
	var g: Variant = sim._gear_by_uid(gu)
	if g.is_empty():
		return false
	var gs = int(g.get("side", -1))
	var who: Variant = s if s >= 0 else sim.side
	# 「金币」装备指示物（官方规则 187.5）：[反应] — 摧毁此牌，[T]：[获得][A]。
	# 费用 = 横置 + 摧毁此牌，**没有**额外法力（卡面原文与 187.5 的 [e] 是横置符号）。
	# 休眠中的金币不能用（要等下个活跃阶段唤醒）。
	# [A] 记为任意色符能池 coin_power：可抵付后续 1 点任意色符能（支付时由玩家自选）。
	if String(g.get("cid", "")) == "coin_token":
		if who != gs or sim.winner != -1 or bool(sim.play_ban[gs]) \
				or bool(g.get("exhausted", false)):
			return false
		sim._destroy_gear_by_uid(gu)
		sim.coin_power[gs] = int(sim.coin_power[gs]) + 1
		sim.log_line("%s 发动「金币」：横置并摧毁此牌 → [获得][A]（可抵付 1 点任意色符能，支付时自选）" % [
			sim.side_name(gs)], "gold")
		sim.changed.emit()
		return true
	var eff_g: Dictionary = sim.gear_eff_of(g)
	var gt: Dictionary = eff_g.get("gear_t", {})
	# [装配] 是装备区主动技能：未装配的纯装配装备点击后进入选宿主流程。
	var aa0: Dictionary = eff_g.get("add_active", {})
	if bool(eff_g.get("equip", false)) and int(g.get("host_uid", -1)) < 0 \
			and gt.is_empty() and aa0.is_empty():
		return sim.begin_equip(gu, who)
	# UNL 第 15 批：[迅捷→] 写在启动式能力上（Core Rules 806.1.d「Action→」）。
	# 806.1.b 允许在法术对决 / 非自己回合启动；309.1.a 规定链上有待结算项时
	# 只有 [反应] 能插队 → [迅捷] 能力必须占链头（chain_is_head）。
	var gt_action = bool(gt.get("action_timing", false))
	var gt_reaction = bool(gt.get("reaction", false))
	if who != gs:
		return false
	# [反应] 装备技能（剑头蛟的卵）可在对手回合发动；[迅捷] 仍要求占链头（见下）。
	if gs != sim.side and not gt_action and not gt_reaction:
		return false
	if sim.phase != "MAIN" or sim.winner != -1 or bool(sim.play_ban[gs]) or bool(g.get("exhausted", false)):
		return false
	if gt_action and not sim.chain_is_head():
		sim.log_line("  「%s」[迅捷]：法术对决链已有 %d 项待结算 → 不能插队（只有 [反应] 可插队）" % [
			sim.card_name(String(g["cid"])), sim.chain_depth()], "sys")
		return false
	var aa: Dictionary = eff_g.get("add_active", {})
	if aa.is_empty() and gt.is_empty():
		return false
	# 装备 [T] 启动式异能（猩红玫瑰 / 剑头蛟的卵 / 可疑之书 / 帝国工具 / 发光石）
	if not gt.is_empty():
		var need_xp = int(gt.get("xp", 0))
		if sim.xp_of(gs) < need_xp:
			return false
		# 解除强化作为费用（发光石 / 可疑之书）：未强化时不可用
		if bool(gt.get("unempower_cost", false)) and int(g.get("empowered", 0)) <= 0:
			return false
		# 额外法力费用（可疑之书 [1]）
		var extra_e = int(gt.get("energy", 0))
		# 皮城锻炉：控制时，每回合首次装备主动技能费用 -1。
		if not bool(sim.bf_gear_t_used[gs]) and extra_e > 0:
			for b_g in range(3 if sim.pit_active else 2):
				if int(sim.control[b_g]) == gs and sim.bf_id(b_g) == "ven-161-166":
					extra_e = maxi(0, extra_e - 1)
					break
		sim.bf_gear_t_used[gs] = true
		if sim.available_energy(gs) < extra_e:
			return false
		# [T] 的额外费用（倾颓宫殿弃牌 / 占卜花朵与贝壳摧毁自身 + 法力）
		var ec_g: Dictionary = gt.get("extra_cost", {})
		if not ec_g.is_empty() and not sim.extra_cost_affordable(gs, ec_g):
			return false
		var gop = String(gt.get("op", ""))
		if gop in ["ready_unit", "buff_unit"] \
				and sim._spell_targets(gs, false, 0, "any").is_empty():
			return false
		if gop == "save_death_ward" and sim._spell_targets(gs, false, 0, "own").is_empty():
			return false
		if gop == "pouch_return" \
				and sim._pouch_return_candidates(gs, int(g["uid"])).is_empty():
			return false
		if gop == "grant_gain_sleeping":
			var gg_any = false
			for gg_u in sim.units:
				if int(gg_u["side"]) == gs and bool(gg_u.get("exhausted", false)):
					gg_any = true
					break
			if not gg_any:
				return false
		if gop == "power_to_energy" and not sim._cost_affordable(gs, {"power_any": 1}, false, true):
			return false
		if gop == "energy_to_power" and sim.available_energy(gs) < 1:
			return false
		if gop == "next_spell_echo" and not sim._cost_affordable(gs, {"power_any": 1}, false, true):
			return false
		if gop == "exhaust_ally_mighty_draw" \
				and sim._strong_ally_unit_list(gs).is_empty():
			# 醒神花：没有可休眠的活跃[强力]单位 → 不能发动。
			return false
		if gop == "play_exiled_unit":
			# 受诅咒的石棺 [T]：至少要有一名「付得起全额费用」的被放逐单位，
			# 否则不横置装备（官方：必须支付卡牌费用）。
			var pe_key = String(gt.get("pocket", "sarcophagus"))
			var pe_any = false
			for pe_cid in sim.exile_pocket(gs, pe_key):
				var pe_card: Dictionary = sim.cards.get(String(pe_cid), {})
				if pe_card.is_empty():
					continue
				var pe_cost = {"energy": int(pe_card.get("energy", 0)),
					"power": int(pe_card.get("power", 0)),
					"domain": String(pe_card.get("power_domain", ""))}
				if sim._cost_affordable(gs, pe_cost):
					pe_any = true
					break
			if not pe_any:
				return false
		if gop == "chain_pick":
			# 被遗忘的路标：需要两名不同位置的友方单位，否则链会挂死
			var cp_ally: Array = []
			for cp_u in sim.units:
				if int(cp_u["side"]) == gs:
					cp_ally.append(cp_u)
			var cp_has_diff = false
			for cp_a2 in cp_ally:
				for cp_b2 in cp_ally:
					if int(cp_a2["uid"]) != int(cp_b2["uid"]) \
							and (int(cp_a2["col"]) != int(cp_b2["col"]) \
							or int(cp_a2["row"]) != int(cp_b2["row"])):
						cp_has_diff = true
						break
				if cp_has_diff:
					break
			if not cp_has_diff:
				return false
		if gop == "empower_other_gear":
			var other_ok = false
			for og in (sim.gear[gs] as Array):
				if int((og as Dictionary)["uid"]) != int(g["uid"]) \
						and int((og as Dictionary).get("empowered", 0)) <= 0:
					other_ok = true
					break
			if not other_ok:
				for og in (sim.gear[1 - gs] as Array):
					if int((og as Dictionary).get("empowered", 0)) <= 0:
						other_ok = true
						break
			if not other_ok:
				return false
		# 拾荒小能手：「从废牌堆回收三张牌」作为发动费用。
		# 人类 UI 会先手动选好并在 gear_recycle_prepaid 标记；AI / 无头 / 联机房主在这里自动回收。
		var recycle_need = int(gt.get("recycle_trash", 0))
		if recycle_need > 0:
			if (sim.ps[gs]["trash"] as Array).size() < recycle_need:
				return false
			if sim.gear_recycle_prepaid.has(str(gu)):
				sim.gear_recycle_prepaid.erase(str(gu))
			else:
				for _rr in range(recycle_need):
					var trc: Variant = String((sim.ps[gs]["trash"] as Array).pop_back())
					(sim.ps[gs]["deck"] as Array).insert(0, trc)
				sim._on_cards_recycled(gs, recycle_need)
				sim.log_line("  「%s」：从废牌堆回收 %d 张作为发动费用" % [
					sim.card_name(String(g["cid"])), recycle_need], "sys")
		# 记录发动时的强化状态（能力可能随后解除强化）
		var was_emp = int(g.get("empowered", 0)) > 0
		if need_xp > 0:
			sim.xp[gs] = int(sim.xp[gs]) - need_xp
		if extra_e > 0:
			var paid_e = 0
			for r in (sim.ps[gs]["rune_field"] as Array):
				if paid_e >= extra_e:
					break
				if not bool((r as Dictionary).get("exhausted", false)):
					(r as Dictionary)["exhausted"] = true
					paid_e += 1
			sim.sync_rune_counters(gs)
		sim._legend_ability_trigger(gs, extra_e)
		if bool(gt.get("unempower_cost", false)):
			g["empowered"] = 0
			sim.log_line("  → 解除「%s」的强化作为费用" % sim.card_name(String(g["cid"])), "sys")
		g["exhausted"] = true
		sim.log_line("%s 横置装备「%s」%s" % [sim.side_name(gs), sim.card_name(String(g["cid"])),
			("→ 消耗 %d 经验" % need_xp) if need_xp > 0 else ""], "good")
		if not ec_g.is_empty():
			sim.log_line("  「%s」：支付额外费用 %s" % [
				sim.card_name(String(g["cid"])), sim.extra_cost_desc(ec_g)], "gold")
			sim.pay_extra_cost(gs, ec_g, int(g["uid"]))
		# 占卜花朵：官方顺序是「[T] → [洞察2] → 抽 1 → 获得 1 经验」
		if int(gt.get("predict_n", 0)) > 0:
			sim.predict(gs, int(gt["predict_n"]), String(g["cid"]))
		if int(gt.get("gain_xp", 0)) > 0:
			sim.xp[gs] = int(sim.xp[gs]) + int(gt["gain_xp"])
			sim.log_line("  → 获得 %d 经验（现 %d）" % [int(gt["gain_xp"]), int(sim.xp[gs])], "good")
		match gop:
			"exhaust_ally_mighty_draw":
				# 醒神花 [T]：让一名活跃的友方[强力]单位休眠 → 抽 N。
				var ea_cands: Variant = sim._strong_ally_unit_list(gs)
				if ea_cands.is_empty():
					sim.log_line("  「%s」：没有可休眠的活跃[强力]单位 → 效果空放" % [
						sim.card_name(String(g["cid"]))], "sys")
				elif sim._human_controls(gs) or sim._policy_controls(gs):
					var ea_uids: Array = []
					for ea_u in ea_cands:
						ea_uids.append(int(ea_u["uid"]))
					sim.pending_target = {"side": gs, "kind": "exhaust_ally_mighty",
						"src_uid": -1, "cid": String(g["cid"]), "n": int(gt.get("n", 1)),
						"options": ea_uids}
					sim.log_line("  → 选择一名活跃的友方[强力]单位休眠，然后抽 %d 张" % [
						int(gt.get("n", 1))], "sys")
				else:
					var ea_pick: Variant = sim._ai_exhaust_ally_pick(ea_cands)
					if not ea_pick.is_empty():
						var ea_n = int(gt.get("n", 1))
						sim._exhaust_unit(ea_pick)
						sim.draw_cards(gs, ea_n)
						sim.log_line("  「%s」：休眠「%s」→ 抽 %d 张" % [
							sim.card_name(String(g["cid"])),
							sim.card_name(String(ea_pick.get("cid", ""))), ea_n], "good")
			"harpoon":
				# 海兽钓钩（ogn-242）：摧毁一名友方单位 → 翻顶 5 →
				# 可放逐并免费打出「战力 ≤ 被摧毁单位+1」的单位牌 → 其余回收。
				sim._harpoon_open_choice(gs, String(g["cid"]))
			"destroy_self":
				# 无主宝藏：[T] 摧毁此牌（额外费用 [C] 已在上面支付）
				var ds_g: Variant = sim.gear_by_uid(int(g["uid"]))
				if not ds_g.is_empty():
					sim._destroy_gear_by_uid(int(g["uid"]))
			"ready_unit":
				sim.pending_target = {"side": gs, "kind": "ready_unit", "src_uid": -1,
					"cid": String(g["cid"]), "spell": true}
				sim.log_line("  → 选择一名单位令其变为活跃", "sys")
			"buff_unit":
				# 帝国工具：[T] → 一名单位本回合 [S]+N（已强化则 +N2）
				var bn = int(gt.get("n", 2))
				if was_emp:
					bn = int(gt.get("n_empowered", bn))
				sim.pending_target = {"side": gs, "kind": "buff_s", "src_uid": -1,
					"cid": String(g["cid"]), "spell": true, "n": bn}
				sim.log_line("  → 选择一名单位，本回合 [S]+%d" % bn, "sys")
			"damage":
				# 钢铁弩炮：[T] 对战场上的一名单位造成 N 点伤害
				var gd_n = int(gt.get("n", 2)) + sim._gear_skill_damage_bonus(gs)
				if sim._spell_targets(gs, bool(gt.get("bf_only", false)), 0,
						String(gt.get("scope", "any"))).is_empty():
					sim.log_line("  「%s」：没有合法目标 → 伤害落空" % sim.card_name(String(g["cid"])), "sys")
				else:
					sim.pending_target = {"side": gs, "kind": "spell_damage", "src_uid": -1,
						"cid": String(g["cid"]), "spell": true, "n": gd_n,
						"bf_only": bool(gt.get("bf_only", false)),
						"scope": String(gt.get("scope", "any")), "shots": 1}
					sim.log_line("  → 选择一名单位，造成 %d 点伤害" % gd_n, "sys")
			"debuff_unit":
				# 懊悔法球：[T] 一名单位本回合 [S]-N（不低于 1）
				var gdb_n = int(gt.get("n", 1))
				if sim._spell_targets(gs, false, 0, String(gt.get("scope", "any"))).is_empty():
					sim.log_line("  「%s」：没有合法目标 → 减益落空" % sim.card_name(String(g["cid"])), "sys")
				else:
					sim.pending_target = {"side": gs, "kind": "debuff_s", "src_uid": -1,
						"cid": String(g["cid"]), "spell": true, "n": gdb_n,
						"scope": String(gt.get("scope", "any")),
						"floor": int(gt.get("floor", 0))}
					sim.log_line("  → 选择一名单位，本回合 [S]-%d" % gdb_n, "sys")
			"move_ally_base":
				# 塞壬号：[T] 将战场上的一名友方单位移回其所属基地
				if sim._spell_targets(gs, true, 0, "own").is_empty():
					sim.log_line("  「%s」：没有战场上的友方单位 → 效果空放" % sim.card_name(String(g["cid"])), "sys")
				else:
					sim.pending_target = {"side": gs, "kind": "move_base", "src_uid": -1,
						"cid": String(g["cid"]), "spell": true, "scope": "own"}
					sim.log_line("  → 选择一名战场上的友方单位移回其基地", "sys")
			"chain_pick":
				# 被遗忘的路标 [T]：两步真实挑选（先指定要休眠的 A，再指定要移动的 B）
				var cp_spec: Dictionary = gt.get("chain", {})
				if cp_spec.is_empty():
					sim.log_line("  「%s」：缺少挑选链定义 → 效果空放" % [
						sim.card_name(String(g["cid"]))], "sys")
				else:
					sim._chain_open(gs, String(g["cid"]), cp_spec)
					sim.log_line("  → 依次指定两名友方单位（第一步为将变为休眠的单位）", "sys")
			"debuff_declared_tag":
				# 夺命名单 [T]：只让具有「打出时已宣告」标签的单位本回合 [S]-N
				var ddt_cid = String(g["cid"])
				var ddt_tag: Variant = String(sim.declared_tag.get(ddt_cid, ""))
				if ddt_tag == "":
					sim.log_line("  「%s」尚未宣告属性标签 → 需先打出时宣告" % [
						sim.card_name(ddt_cid)], "sys")
				else:
					var ddt_opts: Array = []
					for ddt_u in sim.units:
						if sim._unit_has_tag(ddt_u, ddt_tag):
							ddt_opts.append(int(ddt_u["uid"]))
					if ddt_opts.is_empty():
						sim.log_line("  场上没有具有「%s」标签的单位 → 效果空放" % [
							sim.tag_display(ddt_tag)], "sys")
					else:
						sim.pending_target = {"side": gs, "kind": "debuff_tag",
							"src_uid": -1, "cid": ddt_cid, "spell": true,
							"options": ddt_opts, "buff_n": -int(gt.get("n", 2))}
						sim.log_line("  → 选择一名具有「%s」的单位，本回合 [S]-%d" % [
							sim.tag_display(ddt_tag), int(gt.get("n", 2))], "sys")
			"gain_power":
				# UNL 第 13 批（蜜糖果实）：[反应][T] [获得][A]（符能 +1）；
				# [等级6] 时改为 [获得][1]和[A]（法力 +1、符能 +1）。
				var gpn = int(gt.get("n", 1))
				var ge6 = 0
				var gplv = int(gt.get("level6_at", 6))
				if int(gt.get("level6_energy", 0)) > 0 and sim.level_ok(gs, gplv):
					ge6 = int(gt.get("level6_energy", 0))
				var gpd = String(gt.get("domain", ""))
				if gpd == "":
					gpd = sim.power_domain_for_card(String(g["cid"]))
				sim.add_resource(gs, ge6, gpn, gpd)
				var gp_txt = ""
				if ge6 > 0:
					gp_txt = " / 法力 +%d（[等级%d]）" % [ge6, gplv]
				sim.log_line("  → [获得] 符能 +%d%s" % [gpn, gp_txt], "good")
			"gain_energy":
				# 剑头蛟的卵：[反应][>] [T]：[获得][1]；[已强化] 改为 [获得][2]
				# UNL 第 13 批（蜜糖果实）：[等级6] 时改为 [获得][1]和[A]，即法力 + 符能
				var gn = int(gt.get("n", 1))
				if was_emp:
					gn = int(gt.get("n_empowered", gn))
				var gp6 = 0
				var lv6_at = int(gt.get("level6_at", 6))
				if int(gt.get("level6_power", 0)) > 0 and sim.level_ok(gs, lv6_at):
					gp6 = int(gt.get("level6_power", 0))
				sim.add_resource(gs, gn, gp6, "")
				var gp6_txt = ""
				if gp6 > 0:
					gp6_txt = " / 符能 +%d（[等级%d]）" % [gp6, lv6_at]
				sim.log_line("  → [获得] 法力 +%d%s" % [gn, gp6_txt], "good")
			"draw":
				# 可疑之书：解除强化 + 支付[1] + [T] → 抽 1 张
				sim.draw_cards(gs, int(gt.get("n", 1)))
				sim.log_line("  → 抽 %d 张" % int(gt.get("n", 1)), "good")
			"spawn_token":
				# 海克斯圆盘：解除强化 + 支付[1] + [T] → 打出一名 3[S]「机器人」到基地
				# UNL 第 13 批：kw 让指示物带关键词（倾颓宫殿的战鹰 [法盾]）
				var stn = int(gt.get("n", 1))
				var stm = int(gt.get("might", 3))
				var stname = String(gt.get("token_name", "机器人"))
				var stkw: Dictionary = gt.get("kw", {})
				for _sti in range(stn):
					sim._spawn_token(gs, stm, stname, stkw)
				sim.log_line("  → 打出一名 %d[S]「%s」到基地%s" % [stm, stname,
					"（带关键词）" if not stkw.is_empty() else ""], "good")
			"play_exiled_unit":
				# 受诅咒的石棺 [T]：从「以此方式放逐」的单位中选 1 名，支付其卡牌费用打出。
				var pe2_key = String(gt.get("pocket", "sarcophagus"))
				var pe2_opts: Array = (sim.exile_pocket(gs, pe2_key) as Array).duplicate()
				if pe2_opts.is_empty():
					sim.log_line("  「%s」：放逐区没有可打出的单位 → 效果空放" % [
						sim.card_name(String(g["cid"]))], "sys")
				else:
					sim.pending_target = {"side": gs, "kind": "exile_play_unit",
						"src_uid": -1, "cid": String(g["cid"]), "spell": true,
						"options": pe2_opts, "pocket": pe2_key}
					sim.log_line("  → 从放逐区选择 1 名单位打出（必须支付卡牌费用，共 %d 名可选）" % [
						pe2_opts.size()], "sys")
			"empower_other_gear":
				# 海克斯方程式：[T] → 强化另一件尚未强化的装备（原型自动选第一件）
				var eg_pick: Dictionary = {}
				for og2 in (sim.gear[gs] as Array):
					if int((og2 as Dictionary)["uid"]) != int(g["uid"]) \
							and int((og2 as Dictionary).get("empowered", 0)) <= 0:
						eg_pick = og2 as Dictionary
						break
				if eg_pick.is_empty():
					for og2 in (sim.gear[1 - gs] as Array):
						if int((og2 as Dictionary).get("empowered", 0)) <= 0:
							eg_pick = og2 as Dictionary
							break
				if not eg_pick.is_empty():
					eg_pick["empowered"] = maxi(1, int(eg_pick.get("empowered", 0)))
					sim.log_line("  → 强化装备「%s」" % sim.card_name(String(eg_pick["cid"])), "gold")
			"give_away":
				# 发光石：把控制权交给对手，并召回（离开装配、回到对方装备区）
				var foe_g = 1 - gs
				(sim.gear[gs] as Array).erase(g)
				g["side"] = foe_g
				g["host_uid"] = -1
				sim._gear_attach_gen += 1
				g["exhausted"] = false
				(sim.gear[foe_g] as Array).append(g)
				sim.log_line("  → 「%s」的控制权交给%s，并召回其基地" % [
					sim.card_name(String(g["cid"])), sim.side_name(foe_g)], "gold")
			"power_to_energy":
				# 海克斯异常体：支付 1 点 [A] → [获得] 1 点法力
				sim._pay_single(gs, {"power_any": 1}, "", true)
				sim.sync_rune_counters(gs)
				sim.add_resource(gs, 1, 0, "")
				sim.log_line("  → 支付 [A] 1 点 → [获得] 法力 +1", "good")
			"energy_to_power":
				# 远古簇碑：支付 1 点法力 → [获得] 1 点 [A]
				sim._pay_single(gs, {"energy": 1})
				sim.sync_rune_counters(gs)
				sim.add_resource(gs, 0, 1, "")
				sim.log_line("  → 支付法力 1 点 → [获得] 符能 +1", "good")
			"next_spell_echo":
				# 预时之门：支付 [A] → 你本回合打出的下一个法术获得 [回响]
				sim._pay_single(gs, {"power_any": 1}, "", true)
				sim.sync_rune_counters(gs)
				sim.next_spell_echo[gs] = 1
				sim.log_line("  → 你本回合打出的下一个法术获得 [回响]", "good")
			"ready_next_unit":
				# 太阳圆盘：[鼓舞] → 本回合打出的下一名单位以活跃状态进场。
				sim.next_unit_active_entry[gs] = true
				sim.log_line("  → 本回合打出的下一名单位以活跃状态进场", "good")
			"save_death_ward":
				# 来路不明的武器：选择一名友方单位，本回合它下次被摧毁时可支付 [C] 改为休眠召回。
				if sim._spell_targets(gs, false, 0, "own").is_empty():
					sim.log_line("  「%s」：没有友方单位 → 效果空放" % [
						sim.card_name(String(g["cid"]))], "sys")
				else:
					sim.pending_target = {"side": gs, "kind": "save_death_ward",
						"src_uid": -1, "cid": String(g["cid"]), "spell": true,
						"scope": "own", "power_cost": int(gt.get("power_cost", 1))}
					sim.log_line("  → 选择一名友方单位，本回合下次被摧毁时可支付 [A] 改为休眠召回", "sys")
			"grant_gain_sleeping":
				# 竞技场酒吧：给予一名休眠的友方单位 [增益]。
				var ggs_opts: Array = []
				var ggs_acts: Array = []
				for ggs_u in sim.units:
					if int(ggs_u["side"]) != gs or not bool(ggs_u.get("exhausted", false)):
						continue
					ggs_opts.append("给予「%s」[增益]" % sim.card_name(String(ggs_u["cid"])))
					ggs_acts.append({"type": "grant_gain_uid", "uid": int(ggs_u["uid"])})
				if ggs_opts.is_empty():
					sim.log_line("  「%s」：没有休眠的友方单位 → 效果空放" % [
						sim.card_name(String(g["cid"]))], "sys")
				elif sim._ai_decides(gs):
					var ggs_best: Dictionary = {}
					for ggs_u2 in sim.units:
						if int(ggs_u2["side"]) != gs or not bool(ggs_u2.get("exhausted", false)):
							continue
						if ggs_best.is_empty() or sim._eff_might(ggs_u2) > sim._eff_might(ggs_best):
							ggs_best = ggs_u2
					if not ggs_best.is_empty():
						sim._grant_gain(ggs_best)
						sim.log_line("  「%s」：「%s」获得 [增益]" % [
							sim.card_name(String(g["cid"])),
							sim.card_name(String(ggs_best["cid"]))], "good")
				else:
					sim.pending_target = {"side": gs, "kind": "choice", "cid": "",
						"src_uid": -1, "options": ggs_opts,
						"option_actions": ggs_acts,
						"title": "竞技场酒吧：选择一名休眠友方获得 [增益]"}
			"pouch_return":
				# 奇妙行囊：让另一张友方装备、单位或正面朝下的卡牌返回其手牌。
				var pcands: Variant = sim._pouch_return_candidates(gs, int(g["uid"]))
				if pcands.is_empty():
					sim.log_line("  「%s」：没有其他友方装备/单位/正面朝下的卡牌 → 效果空放" % [
						sim.card_name(String(g["cid"]))], "sys")
				else:
					var popts: Array = []
					var pacts: Array = []
					for pc_v in pcands:
						var pc: Dictionary = pc_v
						popts.append(String(pc.get("label", "卡牌")))
						var pact = {"type": "pouch_return_" + String(pc.get("kind", ""))}
						if pc.has("uid"):
							pact["uid"] = int(pc["uid"])
						if pc.has("gu"):
							pact["gu"] = int(pc["gu"])
						if pc.has("idx"):
							pact["idx"] = int(pc["idx"])
						pacts.append(pact)
					sim.pending_target = {"side": gs, "kind": "choice", "cid": "",
						"options": popts, "option_actions": pacts,
						"title": "奇妙行囊：选择要收回手牌的卡牌"}
					sim.log_line("  → 选择一张友方单位/装备/正面朝下的卡牌返回手牌", "sys")
			"next_spell_damage_plus":
				# 邪鸦魔典：本回合打出的下一个法术每段伤害 +N。
				sim.next_spell_damage_plus[gs] = int(sim.next_spell_damage_plus[gs]) \
					+ int(gt.get("n", 1))
				sim.log_line("  → 本回合打出的下一个法术每段伤害 +%d" % int(gt.get("n", 1)), "good")
			"spawn_coin":
				# 旋转陀螺机：[T] → 打出一个休眠「金币」装备指示物
				sim.deploy_coin(gs, false)
				sim.log_line("  → 打出一个休眠「金币」", "good")
			"stun_enemy":
				# 喷射球果：休眠本装备 → [眩晕]一名战场上的敌方单位。
				# 同步自动选战力最高者，不挂 pending_target，避免与法术链争抢响应窗。
				var se_cands: Array = sim._spell_targets(gs, true, 0, "enemy")
				if se_cands.is_empty():
					sim.log_line("  → 战场上没有敌方单位可 [眩晕]", "sys")
				else:
					var se_pick: Dictionary = se_cands[0]
					for se_u in se_cands:
						if sim._eff_might(se_u) > sim._eff_might(se_pick):
							se_pick = se_u
					se_pick["stunned"] = true
					sim.log_line("  → [眩晕]「%s」（本回合无法造成战斗伤害）" % [
						sim.card_name(String(se_pick["cid"]))], "good")
			"recycle_trash_unit_robot":
				# 装配架：支付 [1][C] 从废牌堆回收一名单位；否则打出一名 3[S]「机器人」
				var tr19: Array = sim.ps[gs]["trash"]
				var pick19 = -1
				for i19 in range(tr19.size() - 1, -1, -1):
					if sim._is_unit_card(String(tr19[i19])):
						pick19 = i19
						break
				if pick19 >= 0 and sim._cost_affordable(gs, {"energy": 1, "power": 1,
						"domain": "order"}):
					sim._pay_single(gs, {"energy": 1, "power": 1, "domain": "order"}, "", true)
					sim.sync_rune_counters(gs)
					var c19 = String(tr19[pick19])
					tr19.remove_at(pick19)
					(sim.ps[gs]["hand"] as Array).append(c19)
					sim.log_line("  → 支付 [1][C]，从废牌堆回收单位「%s」" % [
						sim.card_name(c19)], "good")
				else:
					sim._spawn_token(gs, 3, "机器人")
					sim.log_line("  → 打出一名 3[S]「机器人」到基地", "good")
			_:
				# RAD 装备的 [T] 技能（严审透镜等）：op 以 rad_ 开头 → 通用解释器
				if gop.begins_with("rad_"):
					sim._apply_rad_op(gs, String(g["cid"]), gt, int(g["uid"]), false)
		# 进步荣光：你使用装备的主动技能时 → 让我本回合 [S]+N
		for u_ga in sim.units:
			if int(u_ga["side"]) != gs:
				continue
			var ga_n: Variant = int(sim.eff_of(String(u_ga["cid"])).get("on_gear_activate_buff_s", 0))
			if ga_n > 0:
				u_ga["buff_s"] = int(u_ga.get("buff_s", 0)) + ga_n
				sim.log_line("  「%s」：装备主动技能发动 → 本回合 [S]+%d" % [
					sim.card_name(String(u_ga["cid"])), ga_n], "good")
		sim.changed.emit()
		return true
	g["exhausted"] = true
	# 印装备的 [T] 产自己领域的符能（[C]），不能因为 power_domain 为空就退化成 [A]。
	var pd: Variant = sim.power_domain_for_card(String(g["cid"]))
	sim.add_resource(gs, int(aa.get("energy", 0)), int(aa.get("power", 0)), pd)
	sim.log_line("%s 横置装备「%s」→ [获得] 法力 +%d / 符能 +%d" % [
		sim.side_name(gs), sim.card_name(String(g["cid"])),
		int(aa.get("energy", 0)), int(aa.get("power", 0))], "good")
	sim.changed.emit()
	return true


## 单位打出后的装备/传奇触发。
##   · UNL 猩红玫瑰：可支付 [1] 获得 1 经验（原型默认付得起就支付）。
##   · UNL 传奇 傲之追猎者：当你打出一名单位时，让一名单位本回合 [S]+1
##     （原型直接选择刚打出的该单位，避免额外的目标浮层）。
