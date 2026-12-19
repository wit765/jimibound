extends RefCounted
## BattleReplayOps（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func request_trash_replay(sim: Variant, s: int, cid: String, cost: Dictionary, mode: String,
		opts: Dictionary = {}, title: String = "", hint: String = "") -> void:
	if not sim._cost_affordable(s, cost, false, false, mode != "spell"):
		sim.log_line("%s：无法支付 %s → 放弃从废牌堆打出「%s」" % [
			sim.side_name(s), sim._cost_desc([cost]), sim.card_name(cid)], "sys")
		return
	var req: Dictionary = {
		"side": s, "cid": cid, "options": [cid], "cost": cost, "mode": mode,
		"opts": opts.duplicate(true), "source": cid,
		"title": title if title != "" else ("从废牌堆打出「%s」" % sim.card_name(cid)),
		"hint": hint,
	}
	if sim.pending_trash_replay.is_empty():
		sim.pending_trash_replay = req
		sim.log_line("%s：%s（费用 %s）→ 等待确认" % [
			sim.side_name(s), String(req["title"]), sim._cost_desc([cost])], "sys")
		sim.changed.emit()
	else:
		sim.trash_replay_queue.append(req)
		sim.log_line("%s：%s（费用 %s）→ 排队等待确认" % [
			sim.side_name(s), String(req["title"]), sim._cost_desc([cost])], "sys")




static func _promote_trash_replay(sim: Variant) -> void:
	if not sim.pending_trash_replay.is_empty() or sim.trash_replay_queue.is_empty():
		return
	sim.pending_trash_replay = sim.trash_replay_queue.pop_front()
	sim.changed.emit()




static func resolve_trash_replay(sim: Variant, s: int, accept: bool, cid: String = "") -> bool:
	if sim.pending_trash_replay.is_empty():
		return false
	if int(sim.pending_trash_replay.get("side", -1)) != s:
		return false
	var q: Dictionary = sim.pending_trash_replay.duplicate(true)
	sim.pending_trash_replay = {}
	var target_cid = cid if cid != "" else String(q.get("cid", ""))
	if not accept:
		sim.log_line("%s 放弃从废牌堆打出「%s」" % [sim.side_name(s), sim.card_name(target_cid)], "sys")
		if not (sim.trash_replay_declined as Array).has(target_cid):
			(sim.trash_replay_declined as Array).append(target_cid)
	else:
		var cost: Dictionary = q.get("cost", {})
		sim.play_from_trash_generic(s, target_cid, cost, String(q.get("mode", "spell")),
			q.get("opts", {}))
	sim._promote_trash_replay()
	sim._offer_trash_self_replays(s)
	sim.changed.emit()
	return true




static func auto_resolve_trash_replay(sim: Variant, s: int) -> void:
	if sim.pending_trash_replay.is_empty():
		return
	if int(sim.pending_trash_replay.get("side", -1)) != s:
		return
	var cid: Variant = String(sim.pending_trash_replay.get("cid", ""))
	var cost: Dictionary = sim.pending_trash_replay.get("cost", {})
	if not sim._cost_affordable(s, cost, false, false,
			String(sim.pending_trash_replay.get("mode", "spell")) != "spell"):
		sim.resolve_trash_replay(s, false)
		return
	sim.log_line("%s（自动）：支付 %s，从废牌堆打出「%s」" % [
		sim.side_name(s), sim._cost_desc([cost]), sim.card_name(cid)], "gold")
	sim.resolve_trash_replay(s, true)




static func trash_self_replay_candidates(sim: Variant, s: int) -> Array:
	var out: Array = []
	for cid in (sim.ps[s]["trash"] as Array):
		var cids = String(cid)
		var spec: Dictionary = sim.eff_of(cids).get("trash_self_replay", {}) as Dictionary
		if spec.is_empty():
			continue
		if (sim.trash_replay_declined as Array).has(cids):
			continue
		if bool(spec.get("legion", false)) and not sim.legion_active(s, cids):
			continue
		var cost: Dictionary = spec.get("cost", {})
		if not sim._cost_affordable(s, cost, false, false,
				sim.primary_type(sim.cards.get(cids, {})) != sim.CT_SPELL):
			continue
		if not out.has(cids):
			out.append(cids)
	return out




static func _offer_trash_self_replays(sim: Variant, s: int) -> void:
	if sim.side != s:
		return
	if not sim.pending_target.is_empty() or not sim.pending_peek.is_empty() \
			or not sim.pending_discard.is_empty() or not sim.pending_extra_cost.is_empty() \
			or not sim.pending_blade_ready.is_empty() or not sim.pending_wrist_choice.is_empty() \
			or not sim.pending_morde_choice.is_empty() \
			or not sim.pending_echo_repeat.is_empty() or not sim.pending_repeat_exec.is_empty() \
			or not sim.pending_counter.is_empty():
		return
	var cands: Variant = sim.trash_self_replay_candidates(s)
	if cands.is_empty():
		return
	var cid0 = String(cands[0])
	# 已经挂起 / 已排队就不重复问
	if String(sim.pending_trash_replay.get("cid", "")) == cid0:
		return
	for q in (sim.trash_replay_queue as Array):
		if String((q as Dictionary).get("cid", "")) == cid0:
			return
	var spec: Dictionary = sim.eff_of(cid0).get("trash_self_replay", {}) as Dictionary
	var cost: Dictionary = spec.get("cost", {})
	sim.request_trash_replay(s, cid0, cost, "unit", {},
		String(spec.get("title", "从废牌堆打出「%s」" % sim.card_name(cid0))),
		String(spec.get("hint", "")))




static func request_repeat_exec(sim: Variant, s: int, owner_side: int, cid: String, n: int, base_n: int,
		cost: Dictionary, title: String = "", hint: String = "") -> void:
	if not sim._cost_affordable(s, cost):
		sim.log_line("%s：无法支付 %s → 不重复执行「%s」" % [
			sim.side_name(s), sim._cost_desc([cost]), sim.card_name(cid)], "sys")
		return
	sim.pending_repeat_exec = {
		"side": s, "owner_side": owner_side, "cid": cid, "n": n, "base_n": base_n,
		"cost": cost.duplicate(true),
		"title": title if title != "" else ("%s · 再次打出此法术" % sim.card_name(cid)),
		"hint": hint,
	}
	sim.log_line("%s：%s 等待其控制者决定是否支付 %s 重复执行" % [
		sim.side_name(s), String(sim.pending_repeat_exec["title"]), sim._cost_desc([cost])], "sys")
	sim.changed.emit()




static func resolve_repeat_exec(sim: Variant, s: int, accept: bool) -> bool:
	if sim.pending_repeat_exec.is_empty():
		return false
	if int(sim.pending_repeat_exec.get("side", -1)) != s:
		return false
	var q: Dictionary = sim.pending_repeat_exec.duplicate(true)
	sim.pending_repeat_exec = {}
	var owner_side = int(q.get("owner_side", s))
	var cid = String(q.get("cid", ""))
	var n = int(q.get("n", 0))
	var base_n = int(q.get("base_n", n))
	var cost: Dictionary = q.get("cost", {})
	if not accept:
		sim.log_line("%s 放弃支付费用重复执行「%s」" % [sim.side_name(s), sim.card_name(cid)], "sys")
		sim._finish_spell_owner(owner_side, cid)
		sim.changed.emit()
		return true
	if not sim._cost_affordable(s, cost):
		sim.log_line("%s：费用不足 → 无法重复执行「%s」" % [sim.side_name(s), sim.card_name(cid)], "sys")
		sim._finish_spell_owner(owner_side, cid)
		sim.changed.emit()
		return true
	sim._pay_single(s, cost)
	sim.sync_rune_counters(s)
	sim.log_line("%s 支付 %s → 「%s」再次打出（本次造成 %d 点伤害）" % [
		sim.side_name(s), sim._cost_desc([cost]), sim.card_name(cid), n], "gold")
	sim.fx_push("repeat_exec", {"cid": cid, "name": sim.card_name(cid),
		"cost": sim._cost_desc([cost]), "damage": n, "side": s})
	# 重复执行：同一张牌只算施放一次（Core Rules 820.3.a）→
	# 不再计一次出牌、不重复触发「施放法术时」触发；但目标由支付方重新指定。
	sim.pending_target = {
		"side": s, "owner_side": owner_side, "kind": "spell_damage",
		"src_uid": -1, "cid": cid, "spell": true, "n": n,
		"scope": "any", "bf_only": false, "base_only": false,
		"repeat_by_target_controller": true, "repeat_cost": cost.duplicate(true),
		"base_n": base_n,
	}
	sim.changed.emit()
	return true




static func auto_resolve_repeat_exec(sim: Variant, s: int) -> void:
	if sim.pending_repeat_exec.is_empty():
		return
	if int(sim.pending_repeat_exec.get("side", -1)) != s:
		return
	var cid: Variant = String(sim.pending_repeat_exec.get("cid", ""))
	var cost: Dictionary = sim.pending_repeat_exec.get("cost", {})
	if not sim._cost_affordable(s, cost):
		sim.resolve_repeat_exec(s, false)
		return
	sim.log_line("%s（自动）：支付 %s，「%s」再次打出" % [
		sim.side_name(s), sim._cost_desc([cost]), sim.card_name(cid)], "gold")
	sim.resolve_repeat_exec(s, true)




static func _promote_replay_req(sim: Variant, default_side: int, only_cid: String = "") -> void:
	if sim.pending_replay_req.is_empty():
		return
	if only_cid != "" and String(sim.pending_replay_req.get("cid", "")) != only_cid:
		return
	var rq: Dictionary = sim.pending_replay_req.duplicate(true)
	sim.pending_replay_req = {}
	sim.request_trash_replay(int(rq.get("side", default_side)), String(rq.get("cid", "")),
		rq.get("cost", {}), String(rq.get("mode", "spell")), rq.get("opts", {}),
		String(rq.get("title", "")), String(rq.get("hint", "")))




static func _finish_spell_owner(sim: Variant, owner_side: int, cid: String) -> void:
	if sim.pending_spell.is_empty():
		return
	if String(sim.pending_spell.get("cid", "")) != cid:
		return
	sim._finish_spell(owner_side, cid)




static func hunt_on_score(sim: Variant, s: int, bf: int) -> void:
	for u in sim.units_in_bf(s, bf):
		var h: Variant = int(sim.kw_of(u).get("hunt", 0))
		if h > 0:
			sim.gain_xp(s, h)




static func level_bonus_s(sim: Variant, u: Dictionary) -> int:
	var lv: Variant = int(sim.kw_of(u).get("level", 0))
	if lv <= 0:
		return 0
	if sim.level_ok(int(u["side"]), lv):
		return int(sim.eff_of(String(u["cid"])).get("level_might_plus", 0))
	return 0




static func unit_level_ok(sim: Variant, u: Dictionary) -> bool:
	var lv: Variant = int(sim.kw_of(u).get("level", 0))
	return lv <= 0 or sim.level_ok(int(u["side"]), lv)




static func level_of_card_ok(sim: Variant, s: int, cid: String) -> bool:
	var lv: Variant = int(sim.eff_of(cid).get("level", 0))
	return lv <= 0 or sim.level_ok(s, lv)




static func _opp_has_stunned_unit(sim: Variant, s: int) -> bool:
	for u in sim.units:
		if int(u["side"]) != s and bool(u.get("stunned", false)):
			return true
	return false




static func _jhin_alt_cost(sim: Variant, s: int, cid: String) -> Dictionary:
	var ja: Dictionary = sim.eff_of(cid).get("alt_cost_if_spell4", {}) as Dictionary
	if ja.is_empty():
		return {}
	if int(sim.max_spell_cost_turn[s]) < int(ja.get("min_spell_cost", 4)):
		return {}
	return ja




static func _on_spell_cast_triggers(sim: Variant, s: int, cid: String, paid_energy: int) -> void:
	sim.spell_energy_spent_turn[s] = int(sim.spell_energy_spent_turn[s]) + paid_energy
	# UNL 第 17 批 烬：记录本回合单次施放的最高法力费用（「消耗了不低于4的费用
	# 来打出一个法术」= 单次 ≥4，不是累计）
	if paid_energy > int(sim.max_spell_cost_turn[s]):
		sim.max_spell_cost_turn[s] = paid_energy
	# 传奇补充表：打出法术事件（光辉女郎 / 戏命师等）
	sim.legend_trigger("play_spell", s, {"cid": cid, "energy": paid_energy})
	for u in sim.units:
		if int(u["side"]) != s:
			continue
		var need: Variant = int(sim.eff_of(String(u["cid"])).get("on_spell_cost_ge_ready", 0))
		if need > 0 and paid_energy >= need and bool(u.get("exhausted", false)):
			u["exhausted"] = false
			sim.log_line("  「%s」：你打出 %d 费法术「%s」→ 我变为活跃" % [
				sim.card_name(String(u["cid"])), paid_energy, sim.card_name(cid)], "good")
		# 黛安娜 / 皎月教派信徒：你打出法术 → 我本回合 [S]+N
		var scb: Variant = int(sim.eff_of(String(u["cid"])).get("on_spell_cast_buff_s", 0))
		if scb > 0:
			u["buff_s"] = int(u.get("buff_s", 0)) + scb
			sim.log_line("  「%s」：你打出法术「%s」→ 我本回合 [S]+%d（现 %d）" % [
				sim.card_name(String(u["cid"])), sim.card_name(cid), scb, sim._eff_might(u)], "good")
		# 拉克丝：你打出费用不低于 5 的法术 → 我本回合 [S]+N
		var hs: Variant = int(sim.eff_of(String(u["cid"])).get("on_high_spell_buff_s", 0))
		if hs > 0 and paid_energy >= 5:
			u["buff_s"] = int(u.get("buff_s", 0)) + hs
			sim.log_line("  「%s」：你打出 %d 费法术 → 我本回合 [S]+%d（现 %d）" % [
				sim.card_name(String(u["cid"])), paid_energy, hs, sim._eff_might(u)], "good")
	# 炼金科技桶：你在对手的回合内打出法术 → 可横置此装备，打出一个休眠的「金币」
	if sim.side != s:
		for g_ck in (sim.gear[s] as Array):
			var gk = g_ck as Dictionary
			if bool(gk.get("exhausted", false)) \
					or not bool(sim.gear_eff_of(gk).get("on_spell_opp_turn_coin", false)):
				continue
			gk["exhausted"] = true
			sim.deploy_coin(s, false)
			sim.log_line("  「%s」：你在对手的回合打出法术 → 横置并打出休眠「金币」" % [
				sim.card_name(String(gk["cid"]))], "good")
			break
	# 失落书库：控制时，消耗 ≥4 法力打出的法术 → [洞察]。
	for b_li in range(3 if sim.pit_active else 2):
		if int(sim.control[b_li]) == s and sim.bf_id(b_li) == "unl-211-219" and paid_energy >= 4:
			sim.predict(s, 1, cid)
			sim.log_line("  「失落书库」：打出 ≥4 费法术 → [洞察]", "good")
	# 废弃大厅：玩家打出法术 → **可以选择**让此处一名单位本回合 [S]+1。
	# 人类明确列出候选单位 + 不发动；AI 自动选最值得的单位（活跃优先、战力高）。
	for b_ab in range(3 if sim.pit_active else 2):
		if sim.bf_id(b_ab) != "unl-205-219":
			continue
		var hall_cands: Array = sim.units_in_bf(s, b_ab)
		if hall_cands.is_empty():
			continue
		if sim.ui_reactions and not sim._ai_decides(s):
			if not sim.pending_target.is_empty() or not sim.pending_discard.is_empty() 					or not sim.pending_peek.is_empty() or not sim.pending_counter.is_empty():
				sim.log_line("  「废弃大厅」：因其它待决未结算 → 本次不发动", "sys")
				break
			var hall_opts: Array = []
			var hall_acts: Array = []
			for u_ab in hall_cands:
				hall_opts.append("让「%s」本回合 [S]+1" % sim.card_name(
					String((u_ab as Dictionary)["cid"])))
				hall_acts.append({"type": "bf_hall_buff", "s": s,
					"uid": int((u_ab as Dictionary)["uid"]), "bf": b_ab})
			hall_opts.append("不发动")
			hall_acts.append({"type": "skip"})
			sim.pending_target = {"side": s, "kind": "choice", "cid": "unl-205-219",
				"src_uid": -1,
				"title": "废弃大厅：是否让此处一名单位本回合 [S]+1？",
				"options": hall_opts, "option_actions": hall_acts}
			sim.log_line("%s：战场「%s」可选触发 → 等待确认" % [
				sim.side_name(s), sim.bf_label(b_ab)], "sys")
			sim.changed.emit()
			break
		var hall_best: Dictionary = hall_cands[0]
		for u_ab2 in hall_cands:
			var ua2: Dictionary = u_ab2
			var hb2: Dictionary = hall_best
			var act_a2 = not bool(ua2.get("exhausted", false))
			var act_b2 = not bool(hb2.get("exhausted", false))
			if (act_a2 and not act_b2) 					or (act_a2 == act_b2 and sim._eff_might(ua2) > sim._eff_might(hb2)):
				hall_best = ua2
		hall_best["buff_s"] = int(hall_best.get("buff_s", 0)) + 1
		sim.log_line("  「废弃大厅」：「%s」本回合 [S]+1" % [
			sim.card_name(String(hall_best["cid"]))], "good")
		break




static func _on_power_card_triggers(sim: Variant, s: int, cid: String, power_paid: int) -> void:
	for u in sim.units:
		if int(u["side"]) != s:
			continue
		var need: Variant = int(sim.eff_of(String(u["cid"])).get("on_power_card_draw", 0))
		if need > 0 and power_paid >= need:
			sim.draw_cards(s, 1)
			sim.log_line("  「%s」：你打出 %d 点符能费用的「%s」→ 抽 1 张" % [
				sim.card_name(String(u["cid"])), power_paid, sim.card_name(cid)], "good")


