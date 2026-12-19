extends RefCounted
## BattleRadText（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _rad_finish_text(sim: Variant, s: int, cid: String, o: Dictionary, uid: int, idx: int) -> void:
	var nm = String(o.get("op", ""))
	# 凯南：可选支付 [N] → 支付后再选眩晕目标。
	if nm == "pay_stun_confirm":
		if idx != 0:
			sim.log_line("  「%s」：选择不支付 [%d] → 不眩晕" % [sim.card_name(cid), int(o.get("n", 2))], "sys")
			return
		var ps_n2 = int(o.get("n", 2))
		if sim.available_energy(s) < ps_n2:
			return
		sim._pay_single(s, {"energy": ps_n2})
		sim.sync_rune_counters(s)
		if sim._spell_targets(s, false, 0, "any").is_empty():
			sim.log_line("  「%s」：支付 [%d] 但场上无单位可眩晕" % [sim.card_name(cid), ps_n2], "sys")
		else:
			sim.pending_target = {"side": s, "kind": "stun_s", "src_uid": uid,
				"cid": cid, "spell": true}
			sim.log_line("  「%s」：支付 [%d] → 选择一名单位眩晕" % [sim.card_name(cid), ps_n2], "sys")
		return
	# 9 费莫德凯撒：先选「摧毁单位 / 装备」，再选具体目标。
	if nm == "rad_odd_mode":
		if idx == 0:
			var mu: Variant = sim._rad_units(s, "enemy", false)
			if not mu.is_empty():
				sim._rad_pick(s, cid, mu, {"op": "rad_odd_unit"}, -1, "unit",
					"选择要摧毁的敌方单位")
		else:
			var mg: Variant = sim._all_gears_for_scope(s, "enemy")
			var mgu: Array = []
			for g_o in mg:
				mgu.append(int((g_o as Dictionary).get("uid", -1)))
			if not mgu.is_empty():
				sim._rad_pick(s, cid, mgu, {"op": "rad_odd_gear"}, -1, "gear",
					"选择要摧毁的敌方装备")
		return
	if idx != 0:
		sim.log_line("  「%s」：玩家选择放弃可选效果" % sim.card_name(cid), "sys")
		return
	match nm:
		"rad_choose":
			return   # rad_choose 走 mode 通道
		"rad_extra":
			# 强制额外费用：由玩家选择具体支付对象（休眠一名友方 / 一名友方回手）。
			var mode = String(o.get("mode", ""))
			var then_ops: Array = (o.get("then", []) as Array).duplicate(true)
			var cands: Array = []
			for au in sim._rad_units(s, "own", false):
				var cu: Variant = sim.unit_by_id(au)
				if cu.is_empty():
					continue
				if mode == "exhaust_ally" and bool(cu.get("exhausted", false)):
					continue
				if mode == "bounce_ally" and String(cu.get("cid", "")) == "":
					continue
				cands.append(int(cu["uid"]))
			if cands.is_empty():
				sim.log_line("  「%s」：没有可支付额外费用的友方单位 → 法术空放" % sim.card_name(cid), "sys")
				return
			if cands.size() == 1:
				sim._rad_extra_unit_cost(s, cid, mode, int(cands[0]), then_ops, uid)
			else:
				var verb = "休眠" if mode == "exhaust_ally" else "返回手牌"
				sim.pending_target = {"side": s, "kind": "rad_extra_unit_cost",
					"cid": cid, "src_uid": uid, "mode": mode,
					"options": cands, "option_uids": cands,
					"then_ops": then_ops,
					"title": "选择一名友方单位%s作为额外费用" % verb}
				sim.log_line("  「%s」：选择一名友方单位%s作为额外费用" % [
					sim.card_name(cid), verb], "sys")
				sim.changed.emit()
		"rad_extra_return_gear", "rad_extra_return_gear_discount":
			var gp: Array = sim.gear[s]
			if not gp.is_empty():
				var g0 = (gp[0] as Dictionary).duplicate(true)
				var ge = int((g0.get("card", {}) as Dictionary).get("energy", 0))
				sim._destroy_gear_by_uid(int(g0["uid"]))
				(sim.ps[s]["hand"] as Array).append(String(g0["cid"]))
				var su: Variant = sim._rad_self(uid)
				if not su.is_empty():
					su["exhausted"] = false
					su["buff_s"] = int(su.get("buff_s", 0)) + ge
				sim.log_line("  「%s」：支付额外费用 → 活跃进场且本回合 [S]+%d" % [
					sim.card_name(cid), ge], "good")
		"rad_extra_destroy_ally":
			var aa: Variant = sim._rad_units(s, "own", false)
			for au2 in aa:
				var au2d: Variant = sim.unit_by_id(au2)
				if int(au2d.get("uid", -1)) != uid:
					sim.kill_unit(au2d)
					sim.log_line("  「%s」：摧毁一名友方单位作为额外费用" % sim.card_name(cid), "sys")
					break
		"rad_optional_pay_token":
			if sim.available_energy(s) >= 1:
				sim.spend_runes(s, {"energy": 1, "power": 0})
				sim._spawn_token(s, 1)
				sim.log_line("  「%s」：支付 [1] → 打出一名 1[S] 随从" % sim.card_name(cid), "good")
		"rad_optional_discard_destroy":
			var hd: Array = sim.ps[s]["hand"]
			if hd.is_empty():
				sim.log_line("  「%s」：没有手牌可弃 → 效果落空" % sim.card_name(cid), "sys")
				return
			var tg_u: Array = sim._rad_units(s, "enemy", false)
			var tg_g: Array = sim._all_gears_for_scope(s, "enemy")
			if tg_u.is_empty() and tg_g.is_empty():
				sim.log_line("  「%s」：没有可摧毁的敌方单位/装备 → 不弃牌" % sim.card_name(cid), "sys")
				return
			# 真人 / 策略：确认执行后，弃哪张手牌、摧毁哪个目标都由玩家选。
			if (sim._human_controls(s) or sim._policy_controls(s)):
				sim._rad_pick(s, cid, hd.duplicate(), {"op": "rad_odd_discard_pick"},
					uid, "card", "选择要弃置的手牌")
				return
			# 弃价值最低的一张（别把心眼刀/关键牌丢出去）。
			var drop_i = 0
			var drop_v: Variant = sim.ai_discard_value(s, String(hd[0]))
			for di in range(1, hd.size()):
				var dv: Variant = sim.ai_discard_value(s, String(hd[di]))
				if dv < drop_v:
					drop_v = dv
					drop_i = di
			var drop_cid = String(hd[drop_i])
			hd.remove_at(drop_i)
			sim._trash_add(s, drop_cid)
			# 目标：敌方单位 vs 装备，取当前影响力最高者。
			var best_kind = ""
			var best_uid = -1
			var best_g_cid = ""
			var best_v = -1.0e30
			for tu_v in tg_u:
				var tu: Variant = sim.unit_by_id(int(tu_v))
				if tu.is_empty():
					continue
				var uv: Variant = float(sim._eff_might(tu))
				if not bool(tu.get("exhausted", false)):
					uv += 1.0
				if sim.loc_bf(sim.loc_of(tu)) >= 0:
					uv += 1.5
				if uv > best_v:
					best_v = uv
					best_kind = "unit"
					best_uid = int(tu_v)
			for g_v in tg_g:
				var g: Dictionary = g_v
				var gv: Variant = sim._gear_destroy_score(g, s)
				if gv > best_v:
					best_v = gv
					best_kind = "gear"
					best_uid = int(g.get("uid", -1))
					best_g_cid = String(g.get("cid", ""))
			if best_kind == "unit":
				var bu: Variant = sim.unit_by_id(best_uid)
				if not bu.is_empty():
					sim.kill_unit(bu)
					sim.log_line("  「%s」：弃「%s」→ 摧毁单位「%s」" % [
						sim.card_name(cid), sim.card_name(drop_cid),
						sim.card_name(String(bu["cid"]))], "good")
			elif best_kind == "gear":
				sim._destroy_gear_by_uid(best_uid)
				sim.log_line("  「%s」：弃「%s」→ 摧毁装备「%s」" % [
					sim.card_name(cid), sim.card_name(drop_cid),
					sim.card_name(best_g_cid)], "good")
		"rad_odd_mode":
			if int(o.get("chosen_i", 0)) == 0:
				var ou: Variant = sim._rad_units(s, "enemy", false)
				if not ou.is_empty():
					sim._rad_pick(s, cid, ou, {"op": "rad_odd_unit"}, -1, "unit",
						"选择要摧毁的敌方单位")
			else:
				var og: Variant = sim._all_gears_for_scope(s, "enemy")
				var gu: Array = []
				for g_o in og:
					gu.append(int((g_o as Dictionary).get("uid", -1)))
				if not gu.is_empty():
					sim._rad_pick(s, cid, gu, {"op": "rad_odd_gear"}, -1, "gear",
						"选择要摧毁的敌方装备")
		"rad_optional_move_ally_here":
			var su2: Variant = sim._rad_self(uid)
			var sbf: Variant = sim.loc_bf(sim.loc_of(su2)) if not su2.is_empty() else 0
			var sdest: Variant = sim.LOC_BASE if sbf < 0 else ("bf%d" % sbf)
			for fu in sim.units:
				if int(fu["side"]) == s and sim.loc_of(fu) != sdest:
					# 必须走 place_unit：同步 u["loc"]，否则规则位置不更新。
					sim.place_unit(fu, sdest)
					sim.log_line("  「%s」：将「%s」移动到我所在战场" % [sim.card_name(cid),
						sim.card_name(String(fu["cid"]))], "good")
					break
		"rad_return_self_hand_optional":
			var g2: Variant = sim.gear_by_uid(uid)
			if not g2.is_empty():
				sim._destroy_gear_by_uid(uid)
				(sim.ps[s]["hand"] as Array).append(String(g2["cid"]))
		"rad_destroy_here_optional":
			for du in sim.units.duplicate():
				var db: Variant = sim.bf_of(int(du["col"]), int(du["row"]))
				if db >= 0:
					sim.kill_unit(du)
					sim.log_line("  「%s」[绝念]：摧毁此处一个单位" % sim.card_name(cid), "good")
					return
		"rad_offer_gear_return":
			if sim.available_energy(s) >= 1:
				sim.spend_runes(s, {"energy": 1, "power": 0})
				sim.log_line("  「%s」：支付 [1] → 被摧毁装备返回手牌" % sim.card_name(cid), "good")
		"rad_offer_trash_replay":
			# 细心的修复师：从废牌堆支付 [C] 打出自身（替代费用）。
			# 费用走 request_trash_replay → _cost_affordable / _pay_single，
			# 因此铁铠冥魂的限用符能可以抵付（官方 FAQ 4）。
			if not (sim.ps[s]["trash"] as Array).has(cid):
				sim.log_line("  「%s」：已不在废牌堆 → 不从废牌堆打出" % sim.card_name(cid), "sys")
				return
			var rp_cost = {"energy": 0, "power": 1,
				"domain": sim.domain_key_of(sim.cards.get(cid, {}))}
			sim.request_trash_replay(s, cid, rp_cost, "gear", {},
				"从废牌堆以 [C] 费用打出「%s」" % sim.card_name(cid),
				"官方原文：当你打出一张法力费用不低于[7]的卡牌时，你可以选择从你的废牌堆中以[C]的费用将我打出。")
		"rad_legend_j4":
			if sim.field_runes_of(s, "") < 1:
				return
			sim.spend_runes(s, {"energy": 0, "power": 1, "power_domain": ""})
			var jbf = int(o.get("bf", 0))
			for ju in sim.units:
				if int(ju["side"]) == s and sim.loc_bf(sim.loc_of(ju)) != jbf:
					# 必须走 place_unit：同步 u["loc"]，否则规则位置不更新。
					sim._effect_move_to(ju, "bf%d" % jbf)
					sim.log_line("  传奇「德玛西亚皇子」：「%s」移动到战场 %s" % [
						sim.card_name(String(ju["cid"])), "A" if jbf == 0 else "B"], "gold")
					break
			sim.recompute_control()


