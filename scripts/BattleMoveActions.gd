extends RefCounted
## BattleMoveActions（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func unit_play_landing_bf(sim: Variant, s: int, cid: String, col: int) -> int:
	if col < 0 or col == sim.RIFT:
		return -1
	for cell in sim.open_bf_cells(s, cid):
		if int(cell["c"]) == col:
			return sim.bf_of(col, sim.BF_ROW)
	return -1




static func _cost_destroy_preview(sim: Variant, s: int, eff: Dictionary) -> Dictionary:
	var tags_d: Array = eff.get("optional_destroy_friendly_tags", [])
	var min_m = int(eff.get("optional_destroy_friendly_min_might", 0))
	var best: Dictionary = {}
	for u in sim.units:
		if int(u["side"]) != s:
			continue
		if not tags_d.is_empty():
			var ut: Array = ((u.get("card", {}) as Dictionary).get("tags", [])) as Array
			var ok = false
			for t in tags_d:
				if ut.has(String(t)):
					ok = true
					break
			if not ok:
				continue
		if sim._eff_might(u) < min_m:
			continue
		if best.is_empty() or sim._eff_might(u) < sim._eff_might(best):
			best = u
	if best.is_empty():
		return {}
	var cd: Dictionary = sim.cards.get(String(best["cid"]), {})
	return {"energy": int(cd.get("energy", 0)), "power": int(cd.get("power", 0)),
		"uid": int(best["uid"])}




static func _prepay_optional(sim: Variant, s: int, cid: String, c: Dictionary, eff: Dictionary) -> void:
	sim.play_extra = {}
	# 可选支付符能（UNL 娜美）
	var pp: Dictionary = eff.get("optional_pay_power", {})
	var base_e0: Variant = sim.spell_energy_cost(s, cid) if sim._is_spell_card(c) else sim.unit_energy_cost(s, cid)
	if not pp.is_empty() and sim._cost_affordable(s, pp) \
			and sim.available_energy(s) >= base_e0:
		sim._pay_single(s, pp)
		sim.sync_rune_counters(s)
		sim.play_extra["paid"] = true
		sim.log_line("  「%s」：支付 %s 作为额外费用" % [
			sim.card_name(cid), sim._cost_desc([pp])], "gold")
	# 可选消耗经验（UNL 安全检查员）
	var px = int(eff.get("optional_pay_xp", 0))
	if px > 0 and int(sim.xp[s]) >= px:
		sim.xp[s] = int(sim.xp[s]) - px
		sim.play_extra["paid"] = true
		sim.log_line("  「%s」：消耗 %d 经验作为额外费用" % [sim.card_name(cid), px], "gold")
	# 可选消耗经验换减费（UNL 波比）：实际扣除放在付款之后
	var xr: Dictionary = eff.get("optional_pay_xp_reduce_cost", {})
	if not xr.is_empty() and int(sim.xp[s]) >= int(xr.get("xp", 0)):
		sim.play_extra["xp_reduce"] = int(xr.get("xp", 0))
		sim.play_extra["paid"] = true
		sim.log_line("  「%s」：消耗 %d 经验作为额外费用 → 费用 -%d" % [
			sim.card_name(cid), int(xr.get("xp", 0)), int(xr.get("reduce", 0))], "gold")
	# 摧毁友方单位作为额外费用（UNL 厄塔汗可选 / 追猎雪狼强制）
	var tags_d: Array = eff.get("extra_destroy_friendly_tags", [])
	if bool(eff.get("optional_destroy_friendly_cost", false)) or not tags_d.is_empty():
		var pv = {}
		# 追猎雪狼：玩家已在打出前选定要摧毁的友方单位。
		if not tags_d.is_empty() and int(sim.preplay_tag_destroy_uid[s]) >= 0:
			var pu: Variant = sim.unit_by_id(int(sim.preplay_tag_destroy_uid[s]))
			if not pu.is_empty() and int(pu["side"]) == s:
				var pcd: Dictionary = sim.cards.get(String(pu["cid"]), {})
				pv = {"energy": int(pcd.get("energy", 0)),
					"power": int(pcd.get("power", 0)), "uid": int(pu["uid"])}
		if pv.is_empty():
			pv = sim._cost_destroy_preview(s, eff)
		if not pv.is_empty():
			var du: Variant = sim.unit_by_id(int(pv["uid"]))
			if not du.is_empty():
				sim.play_extra["destroyed_bf"] = sim.bf_of(int(du["col"]), int(du["row"]))
				sim.play_extra["destroyed_col"] = int(du["col"])
				if bool(eff.get("optional_destroy_friendly_cost", false)):
					sim.play_extra["energy_reduce"] = int(pv.get("energy", 0))
					sim.play_extra["power_reduce"] = int(pv.get("power", 0))
				# 官方 FAQ / 规则 357.1-357.2：先付法力/符能，再付「摧毁一名友方
				# 单位」这类非标准费用。这里只预览并记录目标，实际 kill_unit 由
				# _resolve_deferred_destroy_cost 在 spend_runes 之后执行。
				sim.play_extra["destroy_uid"] = int(pv["uid"])
	sim.last_play_extra = sim.play_extra.duplicate(true)




static func _resolve_deferred_destroy_cost(sim: Variant, s: int, cid: String) -> void:
	var duid: Variant = int(sim.play_extra.get("destroy_uid", -1))
	if duid < 0:
		return
	sim.play_extra.erase("destroy_uid")
	sim.last_play_extra.erase("destroy_uid")
	var du: Variant = sim.unit_by_id(duid)
	if du.is_empty():
		return
	sim.log_line("  「%s」：摧毁友方「%s」作为额外费用" % [
		sim.card_name(cid), sim.card_name(String(du["cid"]))], "gold")
	sim.kill_unit(du)




static func _resolve_deferred_extra_destroy_cost(sim: Variant, s: int, cid: String) -> void:
	if String(sim.play_extra.get("deferred_destroy_cid", "")) != cid:
		return
	var uids: Array = sim.play_extra.get("deferred_destroy_uids", [])
	sim.play_extra.erase("deferred_destroy_uids")
	sim.last_play_extra.erase("deferred_destroy_uids")
	sim.play_extra.erase("deferred_destroy_cid")
	sim.last_play_extra.erase("deferred_destroy_cid")
	if uids.is_empty():
		return
	for uid_v in uids:
		var du: Variant = sim.unit_by_id(int(uid_v))
		if du.is_empty():
			continue
		var dc2: Dictionary = sim.cards.get(String(du["cid"]), {})
		# 指示物 / 复制体的 cid 可能不在卡表里，回退到场上实例自带的卡面。
		if dc2.is_empty():
			dc2 = (du.get("card", {}) as Dictionary)
		sim.extra_cost_destroyed_cost = {
			"energy": int(dc2.get("energy", 0)),
			"power": int(dc2.get("power", 0)),
			"cid": String(du["cid"]), "side": s,
		}
		sim.log_line("  → 摧毁友方「%s」作为额外费用（法力 %d / 符能 %d）" % [
			sim.card_name(String(du["cid"])), int(dc2.get("energy", 0)),
			int(dc2.get("power", 0))], "gold")
		sim.kill_unit(du)
	if not sim.extra_cost_destroyed_cost.is_empty():
		sim.play_extra["destroyed_cost"] = sim.extra_cost_destroyed_cost.duplicate(true)
		sim.last_play_extra["destroyed_cost"] = sim.extra_cost_destroyed_cost.duplicate(true)




static func extra_cost_desc(sim: Variant, spec: Dictionary) -> String:
	var parts: Array = []
	if int(spec.get("xp", 0)) > 0:
		parts.append("%d 经验" % int(spec["xp"]))
	if int(spec.get("energy", 0)) > 0:
		parts.append("[%d]" % int(spec["energy"]))
	if int(spec.get("power", 0)) > 0:
		parts.append("%d[C]" % int(spec["power"]))
	if int(spec.get("power_any", 0)) > 0:
		parts.append("%d[A]" % int(spec["power_any"]))
	if int(spec.get("discard", 0)) > 0:
		parts.append("弃 %d 张手牌" % int(spec["discard"]))
	if int(spec.get("consume_gain", 0)) > 0:
		parts.append("消耗 %d 个增益" % int(spec["consume_gain"]))
	var dn = int(spec.get("destroy_friendly", 0))
	if dn > 0:
		var lo = int(spec.get("destroy_friendly_min_might", 0))
		parts.append("摧毁 %d 名友方单位%s" % [
			dn, ("（%d[S]+）" % lo) if lo > 0 else ""])
	if bool(spec.get("destroy_self", false)):
		parts.append("摧毁此装备")
	if int(spec.get("return_friendly", 0)) > 0:
		parts.append("让 %d 名友方单位返回手牌" % int(spec["return_friendly"]))
	if parts.is_empty():
		return String(spec.get("label", "额外费用"))
	return " + ".join(parts)




static func _extra_cost_domain(sim: Variant, s: int, spec: Dictionary) -> String:
	var pd = String(spec.get("domain", ""))
	if pd != "":
		return pd
	var rf: Array = sim.ps[s]["rune_field"]
	return String(rf[0]["domain"]) if rf.size() > 0 else ""




static func _extra_cost_destroy_candidates(sim: Variant, s: int, spec: Dictionary) -> Array:
	var lo = int(spec.get("destroy_friendly_min_might", 0))
	var hi = int(spec.get("destroy_friendly_max_might", 0))
	var out: Array = []
	for u in sim.units:
		if int(u["side"]) != s:
			continue
		var m: Variant = sim._eff_might(u)
		if m < lo or (hi > 0 and m > hi):
			continue
		out.append(u)
	return out




static func extra_cost_affordable(sim: Variant, s: int, spec: Dictionary) -> bool:
	if spec.is_empty():
		return true
	if int(spec.get("xp", 0)) > 0 and int(sim.xp[s]) < int(spec["xp"]):
		return false
	if int(spec.get("energy", 0)) > 0 and sim.available_energy(s) < int(spec["energy"]):
		return false
	# 金币 [A]（含场上活跃金币）可抵任意色符能，支付由 pay_extra_cost → _pay_single 完成。
	if int(spec.get("power_any", 0)) > 0 \
			and sim.available_power(s, "") + sim.available_coin_power(s) < int(spec["power_any"]):
		return false
	if int(spec.get("power", 0)) > 0 \
			and sim.available_power(s, sim._extra_cost_domain(s, spec)) \
				+ sim.available_coin_power(s) < int(spec["power"]):
		return false
	if int(spec.get("discard", 0)) > 0 \
			and (sim.ps[s]["hand"] as Array).size() < int(spec["discard"]):
		return false
	if int(spec.get("destroy_friendly", 0)) > 0 \
			and sim._extra_cost_destroy_candidates(s, spec).size() < int(spec["destroy_friendly"]):
		return false
	if int(spec.get("consume_gain", 0)) > 0 \
			and sim._gain_units(s).size() < int(spec["consume_gain"]):
		return false
	if int(spec.get("return_friendly", 0)) > 0:
		var rf_n = 0
		for rf_u in sim.units:
			if int(rf_u["side"]) == s and String(rf_u.get("cid", "")) != "" \
					and not bool(rf_u.get("is_token", false)):
				rf_n += 1
		if rf_n < int(spec["return_friendly"]):
			return false
	return true




static func _gain_units(sim: Variant, s: int) -> Array:
	var out: Array = []
	for u in sim.units:
		if int(u["side"]) == s and int(u.get("gain", 0)) > 0:
			out.append(u)
	return out




static func _extra_cost_gain_candidates(sim: Variant, s: int, spec: Dictionary) -> Array:
	var cands: Variant = sim._gain_units(s)
	var want = int(spec.get("gain_uid", -1))
	if want >= 0:
		var picked: Dictionary = {}
		var rest: Array = []
		for u in cands:
			if int(u.get("uid", -1)) == want:
				picked = u
			else:
				rest.append(u)
		if not picked.is_empty():
			rest.push_front(picked)
			return rest
	cands.sort_custom(func(a, b):
		var ga = int((a as Dictionary).get("gain", 0))
		var gb = int((b as Dictionary).get("gain", 0))
		if ga != gb:
			return ga > gb
		return sim._eff_might(a) < sim._eff_might(b))
	return cands




static func pay_extra_cost(sim: Variant, s: int, spec: Dictionary, gear_uid: int = -1,
		defer_destroy: bool = false, deferred_uids: Array = []) -> bool:
	if spec.is_empty():
		return true
	if not sim.extra_cost_affordable(s, spec):
		sim.log_line("  「%s」：额外费用不足 → 效果取消" % sim.extra_cost_desc(spec), "sys")
		return false
	var xc = int(spec.get("xp", 0))
	if xc > 0:
		sim.xp[s] = maxi(0, int(sim.xp[s]) - xc)
		sim.log_line("  → 消耗 %d 经验作为额外费用（剩余 %d）" % [xc, int(sim.xp[s])], "gold")
	var rune_cost: Dictionary = {}
	for k in ["energy", "power", "power_any", "domain"]:
		if spec.has(k):
			rune_cost[k] = spec[k]
	if not rune_cost.is_empty():
		sim._pay_single(s, rune_cost)
		sim.sync_rune_counters(s)
	var dc = int(spec.get("discard", 0))
	if dc > 0:
		for _i in range(dc):
			var h: Array = sim.ps[s]["hand"]
			if h.is_empty():
				break
			var dropped = String(h.pop_back())
			sim._trash_add(s, dropped)
			sim.discarded_this_turn[s] = int(sim.discarded_this_turn[s]) + 1
			sim.log_line("  → 弃掉「%s」作为额外费用" % sim.card_name(dropped), "gold")
	var cg = int(spec.get("consume_gain", 0))
	if cg > 0:
		var gain_cands: Variant = sim._extra_cost_gain_candidates(s, spec)
		for j in range(mini(cg, gain_cands.size())):
			var gu: Dictionary = gain_cands[j]
			gu["gain"] = int(gu.get("gain", 0)) - 1
			sim.log_line("  → 消耗 1 个 [增益]（「%s」）作为额外费用" % [
				sim.card_name(String(gu["cid"]))], "gold")
			# 仙灵龙：每当你消耗一个增益 → 打出一个休眠「金币」
			for gu_c in sim.units:
				if int(gu_c["side"]) == s \
						and bool(sim.eff_of(String(gu_c["cid"])).get("gain_consume_coin", false)):
					sim.deploy_coin(s, false)
					sim.log_line("  「%s」：你消耗 [增益] → 打出一个休眠「金币」" % [
						sim.card_name(String(gu_c["cid"]))], "good")
					break
	var dn = int(spec.get("destroy_friendly", 0))
	if dn > 0:
		var cand: Variant = sim._extra_cost_destroy_candidates(s, spec)
		# 人类在响应窗里自己挑过要摧毁的单位（「牺牲」等强制额外费用）→ 精确摧毁它。
		var forced_uid = int(spec.get("destroy_uid", -1))
		if forced_uid >= 0:
			var picked: Dictionary = {}
			for cu in cand:
				if int(cu["uid"]) == forced_uid:
					picked = cu
					break
			if not picked.is_empty():
				cand = [picked]
		# 自动支付时优先牺牲最弱的合格单位（保护场面）。
		cand.sort_custom(func(a, b): return sim._eff_might(a) < sim._eff_might(b))
		for j in range(mini(dn, cand.size())):
			var du: Dictionary = cand[j]
			if sim.unit_by_id(int(du["uid"])).is_empty():
				continue
			if defer_destroy:
				deferred_uids.append(int(du["uid"]))
				continue
			var dc2: Dictionary = sim.cards.get(String(du["cid"]), {})
			# 指示物 / 复制体的 cid 可能不在卡表里，回退到场上实例自带的卡面
			if dc2.is_empty():
				dc2 = (du.get("card", {}) as Dictionary)
			sim.extra_cost_destroyed_cost = {
				"energy": int(dc2.get("energy", 0)),
				"power": int(dc2.get("power", 0)),
				"cid": String(du["cid"]), "side": s,
			}
			sim.log_line("  → 摧毁友方「%s」作为额外费用（法力 %d / 符能 %d）" % [
				sim.card_name(String(du["cid"])), int(dc2.get("energy", 0)),
				int(dc2.get("power", 0))], "gold")
			sim.kill_unit(du)
	var rfn = int(spec.get("return_friendly", 0))
	if rfn > 0:
		var rf_cand: Array = []
		for rf_u in sim.units:
			if int(rf_u["side"]) == s and String(rf_u.get("cid", "")) != "" \
					and not bool(rf_u.get("is_token", false)):
				rf_cand.append(rf_u)
		rf_cand.sort_custom(func(a, b): return sim._eff_might(a) < sim._eff_might(b))
		for j in range(mini(rfn, rf_cand.size())):
			var rf_du: Dictionary = rf_cand[j]
			if sim.unit_by_id(int(rf_du["uid"])).is_empty():
				continue
			sim.log_line("  → 让友方「%s」返回手牌作为额外费用" % [
				sim.card_name(String(rf_du["cid"]))], "gold")
			sim._return_unit_to_hand(rf_du)
	if bool(spec.get("destroy_self", false)) and gear_uid >= 0:
		var g: Variant = sim._gear_by_uid(gear_uid)
		if not g.is_empty():
			sim.log_line("  → 摧毁「%s」作为额外费用" % sim.card_name(String(g["cid"])), "gold")
			sim._destroy_gear_by_uid(gear_uid)
	return true




static func extra_cost_block_reason(sim: Variant, s: int, cid: String) -> String:
	var spec: Dictionary = sim.all_kw_of(cid).get("extra_cost", {})
	if spec.is_empty() or bool(spec.get("optional", false)):
		return ""
	if not sim.extra_cost_affordable(s, spec):
		return "额外费用不足：%s" % sim.extra_cost_desc(spec)
	return ""




static func _er_open_mode(sim: Variant, s: int) -> void:
	if sim.echo_repeat.is_empty():
		return
	if not sim.pending_target.is_empty() or not sim.pending_peek.is_empty() \
			or not sim.pending_discard.is_empty():
		sim.echo_repeat["await"] = true
		return
	sim.echo_repeat["await"] = false
	var em: Array = sim.echo_repeat.get("modes", [])
	var eu: Array = sim.echo_repeat.get("used_modes", [])
	var labels: Array = []
	var idxs: Array = []
	for i in range(em.size()):
		if eu.has(i):
			continue
		idxs.append(i)
		labels.append(String((em[i] as Dictionary).get("text", "效果 %d" % (i + 1))))
	if labels.is_empty():
		sim._er_close(s, "所有效果都已选过")
		return
	sim.pending_echo_repeat = {"side": s, "phase": "mode",
		"cid": String(sim.echo_repeat.get("cid", "")),
		"options": labels, "indices": idxs,
		"title": "%s · 第 %d 次 · 选择一个未选过的效果" % [
			String(sim.echo_repeat.get("title", "完美谢幕")), eu.size() + 1],
		"hint": "官方原文：从以下中选择一个未选过的效果。之后可选择支付 [1] / [A] / [1]和[A] 各一次，重复本法术。"}




static func _er_open_cost(sim: Variant, s: int) -> void:
	if sim.echo_repeat.is_empty():
		return
	var ec: Array = sim.echo_repeat.get("costs", [])
	var used: Array = sim.echo_repeat.get("used_costs", [])
	var opts: Array = []
	var idxs: Array = []
	for i in range(ec.size()):
		if used.has(i):
			continue
		var cd: Dictionary = ec[i] as Dictionary
		if not sim._cost_affordable(s, cd):
			continue
		idxs.append(i)
		opts.append("支付 %s → 再重复一次" % String(cd.get("text", "费用")))
	opts.append("结束（不再重复）")
	idxs.append(-1)
	if opts.size() <= 1:
		sim._er_close(s, "没有付得起的额外费用")
		return
	sim.pending_echo_repeat = {"side": s, "phase": "cost",
		"cid": String(sim.echo_repeat.get("cid", "")),
		"options": opts, "indices": idxs,
		"title": "完美谢幕 · 是否支付额外费用重复",
		"hint": "官方原文：你可以选择支付各额外费用一次，以重复多次此法术效果。每种费用最多付一次。"}




static func _er_maybe_resume(sim: Variant, s: int) -> void:
	if sim.echo_repeat.is_empty():
		return
	if not sim.pending_target.is_empty() or not sim.pending_peek.is_empty() \
			or not sim.pending_discard.is_empty():
		sim.echo_repeat["await"] = true
		return
	var em: Array = sim.echo_repeat.get("modes", [])
	var eu: Array = sim.echo_repeat.get("used_modes", [])
	if em.size() - eu.size() <= 0:
		sim._er_close(s, "所有效果都已选过")
		return
	var ec: Array = sim.echo_repeat.get("costs", [])
	var used: Array = sim.echo_repeat.get("used_costs", [])
	var left = 0
	for i in range(ec.size()):
		if used.has(i):
			continue
		if sim._cost_affordable(s, ec[i] as Dictionary):
			left += 1
	if left <= 0:
		sim._er_close(s, "没有付得起的额外费用")
		return
	sim._er_open_cost(s)




static func _er_close(sim: Variant, s: int, why: String) -> void:
	if sim.echo_repeat.is_empty():
		return
	var ec_cid: Variant = String(sim.echo_repeat.get("cid", ""))
	var casts: Variant = int(sim.echo_repeat.get("casts", 0))
	# 直接调 _apply_spell 的路径（反应窗 / 待命翻开）没有 play_spell 的送牌步骤，
	# 重复链收尾时补送一次，保证整张法术只进一次废牌堆。
	if not bool(sim.echo_repeat.get("card_moved", false)) \
			and not (sim.ps[s]["trash"] as Array).has(ec_cid):
		sim._trash_add(s, ec_cid)
	sim.log_line("%s「%s」：[回响] 结束，共结算 %d 次效果（%s）" % [
		sim.side_name(s), sim.card_name(ec_cid), casts, why], "sys")
	sim.echo_repeat = {}
	sim.pending_echo_repeat = {}




static func resolve_echo_repeat(sim: Variant, s: int, idx: int) -> bool:
	var q: Dictionary = sim.pending_echo_repeat
	if q.is_empty() or int(q.get("side", -1)) != s:
		return false
	var opts: Array = q.get("options", [])
	if idx < 0 or idx >= opts.size():
		return false
	sim.pending_echo_repeat = {}
	var phase = String(q.get("phase", ""))
	var cid: Variant = String(sim.echo_repeat.get("cid", ""))
	var idxs: Array = q.get("indices", [])
	if idx >= idxs.size():
		sim._er_close(s, "待决数据异常")
		return false
	var pick = int(idxs[idx])
	if phase == "mode":
		var modes: Array = sim.echo_repeat.get("modes", [])
		if pick < 0 or pick >= modes.size():
			sim._er_close(s, "模式下标越界")
			return false
		(sim.echo_repeat["used_modes"] as Array).append(pick)
		sim.echo_repeat["casts"] = int(sim.echo_repeat.get("casts", 0)) + 1
		var md: Dictionary = modes[pick] as Dictionary
		sim.log_line("%s「%s」第 %d 次：选择「%s」" % [sim.side_name(s), sim.card_name(cid),
			int(sim.echo_repeat.get("casts", 0)), String(md.get("text", ""))], "good")
		sim._apply_spell(s, cid, md.get("ops", []) as Array)
		sim._er_maybe_resume(s)
		return true
	if pick < 0:
		sim._er_close(s, "玩家选择不再重复")
		return true
	var costs: Array = sim.echo_repeat.get("costs", [])
	var cd: Dictionary = costs[pick] as Dictionary
	(sim.echo_repeat["used_costs"] as Array).append(pick)
	if not sim._cost_affordable(s, cd):
		sim.log_line("  付不起 %s → 该次重复跳过" % String(cd.get("text", "费用")), "sys")
		sim._er_maybe_resume(s)
		return true
	sim._pay_single(s, cd)
	sim.log_line("%s 支付 %s → 「%s」再结算一次" % [sim.side_name(s),
		String(cd.get("text", "费用")), sim.card_name(cid)], "gold")
	sim._er_open_mode(s)
	return true




static func resume_echo_repeat(sim: Variant) -> bool:
	if sim.echo_repeat.is_empty() or not sim.pending_echo_repeat.is_empty():
		return false
	if not bool(sim.echo_repeat.get("await", false)):
		return false
	if not sim.pending_target.is_empty() or not sim.pending_peek.is_empty() \
			or not sim.pending_discard.is_empty():
		return false
	sim._er_maybe_resume(int(sim.echo_repeat.get("side", 0)))
	return true


