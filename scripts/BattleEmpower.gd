extends RefCounted
## BattleEmpower（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func empower_cost_of(sim: Variant, kw: Dictionary, s: int, u: Dictionary = {}) -> Dictionary:
	var ec: Dictionary = kw.get("empower_cost", {})
	if ec.is_empty():
		return {}
	var cost = ec.duplicate(true)
	# 「[C]」口径：未写领域时按该牌自身领域支付；多色卡两种颜色任选
	# （135.2.e.6.c，power_domain 是 "a|b" 键）。
	if int(cost.get("power", 0)) > 0 \
			and (String(cost.get("domain", "")) == "" or String(cost.get("domain", "")) == "own") \
			and not u.is_empty():
		cost["domain"] = sim.domain_key_of(u.get("card", {}))
	# 每枚符文减费（官方：此技能的费用便减少[1]）
	if int(cost.get("rune_reduce", 0)) > 0:
		var base_e = int(cost.get("energy", 0))
		var red = int(cost["rune_reduce"]) * (sim.ps[s]["rune_field"] as Array).size()
		cost["energy"] = maxi(0, base_e - red)
	# 升格圣坛：你在此处的单位 [强化] 费用减少 [1]。
	if not u.is_empty():
		var eb_bf: Variant = sim.bf_of(int(u.get("col", -1)), int(u.get("row", -1)))
		if eb_bf >= 0 and sim.bf_id(eb_bf) == "ven-163-166":
			cost["energy"] = maxi(0, int(cost.get("energy", 0)) - 1)
	return cost




static func empower_block_reason(sim: Variant, s: int, u: Dictionary) -> String:
	var kw: Variant = sim.kw_of(u)
	var cost: Variant = sim.empower_cost_of(kw, s, u)
	if cost.is_empty():
		return "该卡没有 [强化] 能力"
	var mx = int(kw.get("empower_max", 1))
	if int(u.get("empowered", 0)) >= mx:
		return "已达强化上限（%d 次）" % mx
	# [强化] 费用里带 [T]（剑头蛟的卵）：必须活跃，支付后横置。
	if bool(cost.get("tap", false)) and bool(u.get("exhausted", false)):
		return "该牌已休眠，无法支付 [T] 强化费用"
	# 脱逃的灰背：[强化] 的费用是摧毁一名友方单位（不含自身）
	if bool(cost.get("destroy_ally", false)):
		var al_v = 0
		for au in sim.units:
			if int(au["side"]) == s and int(au["uid"]) != int(u["uid"]):
				al_v += 1
		return "" if al_v > 0 else "没有其他友方单位可摧毁（强化费用不足）"
	if cost.has("either"):
		var opts: Array = cost["either"]
		for o in opts:
			if sim._cost_affordable(s, o as Dictionary):
				return ""
		return "强化费用不足（%s）" % sim._cost_desc(opts)
	return "" if sim._cost_affordable(s, cost) else "强化费用不足（%s）" % sim._cost_desc([cost])




static func _cost_desc(sim: Variant, opts: Array) -> String:
	var parts = []
	for o in opts:
		var od: Dictionary = o
		if int(od.get("energy", 0)) > 0:
			parts.append("法力 %d" % int(od["energy"]))
		if int(od.get("power", 0)) > 0:
			parts.append("符能 %d" % int(od["power"]))
		if int(od.get("discard", 0)) > 0:
			parts.append("弃 %d 张手牌" % int(od["discard"]))
	# 单一费用用「+」连接（法力与符能是两条独立费用）；
	# 多选项（二选一）才用「或」。
	return " + ".join(parts)




static func _cost_affordable(sim: Variant, s: int, cost: Dictionary, unit_scope: bool = false,
		gear_scope: bool = false, restricted_scope: bool = false) -> bool:
	if int(cost.get("xp", 0)) > 0 and int(sim.xp[s]) < int(cost["xp"]):
		return false
	var need_e = int(cost.get("energy", 0))
	if unit_scope and need_e > 0:
		# 限单位法力（荒漠屠夫）：传奇 [T] 未发动时也算可用（支付时自动发动）。
		need_e = maxi(0, need_e - mini(need_e,
			int(sim.unit_mana[s]) + int(sim._legend_resource_potential(s, "unit").get("energy", 0))))
	if need_e > 0 and sim.available_energy(s) < need_e:
		return false
	# [A] 通用符能：任意领域的符能都可用（终极统治「[A][A]：让我变为活跃」）。
	# 金币 [A] 也是任意色符能，计入可付来源（不足时 _coin_use_for 会兜底动用）。
	# 「金币 [A]」包含已发动产出的 coin_power 与场上活跃的金币指示物——
	# 后者支付时由 _spend_coin_power 横置并摧毁，玩家不必先手动发动再付。
	if int(cost.get("power_any", 0)) > 0 \
			and sim.available_power(s, "", gear_scope) + sim.available_coin_power(s) < int(cost["power_any"]):
		return false
	if int(cost.get("power", 0)) > 0:
		var pd = String(cost.get("domain", ""))
		if pd == "" or pd == "own":
			# 未指定领域 → 取场上符能的色（官方 [C] 口径：与本牌领域相同）
			var rf: Array = sim.ps[s]["rune_field"]
			pd = String(rf[0]["domain"]) if rf.size() > 0 else ""
		# 铁铠冥魂：限用符能可抵付单位/装备的符能费用（废牌堆重播同样适用）。
		var need_pw = int(cost.get("power", 0))
		if restricted_scope:
			need_pw = maxi(0, need_pw - int(sim.rad_restricted_power[s]))
		if sim.available_power(s, pd, gear_scope) + sim.available_coin_power(s) < need_pw:
			return false
	return true




static func optional_extra_cost_reduce(sim: Variant, s: int) -> int:
	var red = 0
	for u in sim.units:
		if int(u["side"]) != s:
			continue
		red += int(sim.eff_of(String(u["cid"])).get("extra_cost_reduce", 0))
		# 伊泽瑞尔：你支付的可选额外费用减少 [1] 或 [A]
		red += int(sim.eff_of(String(u["cid"])).get("cost_reduce_any", 0))
	return red




static func haste_extra_cost(sim: Variant, s: int, cid: String) -> Dictionary:
	var c: Dictionary = sim.cards.get(cid, {})
	var dom: Variant = sim.domain_key_of(c)
	var en: Variant = sim.HASTE_EXTRA
	var pw = 1
	var red: Variant = maxi(0, sim.optional_extra_cost_reduce(s))
	var use = mini(red, en)
	en -= use
	red -= use
	if red > 0 and pw > 0:
		pw -= mini(red, pw)
	return {"energy": en, "power": pw, "power_domain": dom}




static func can_pay_haste(sim: Variant, s: int, cid: String) -> bool:
	var c: Dictionary = sim.cards.get(cid, {})
	var hc: Variant = sim.haste_extra_cost(s, cid)
	if sim.available_energy(s) < sim.unit_energy_cost(s, cid) + int(hc["energy"]):
		return false
	var base_pw = int(c.get("power", 0))
	var base_dom: Variant = sim.domain_key_of(c)
	var extra_pw = int(hc["power"])
	var extra_dom = String(hc["power_domain"])
	# 金币 [A] 可抵任意领域，计入可付来源；基础费用先占，剩余额度再给额外费用。
	var coin: Variant = sim.available_coin_power(s)
	if base_pw > 0 and base_dom != extra_dom:
		if sim.available_power(s, base_dom) + coin < base_pw:
			return false
		coin = maxi(0, coin - maxi(0, base_pw - sim.available_power(s, base_dom)))
		return extra_pw <= 0 or sim.available_power(s, extra_dom) + coin >= extra_pw
	if extra_pw > 0 and sim.available_power(s, extra_dom) + coin < base_pw + extra_pw:
		return false
	return true




static func can_pay_haste_extra(sim: Variant, s: int, cid: String) -> bool:
	var hc: Variant = sim.haste_extra_cost(s, cid)
	if sim.available_energy(s) < int(hc["energy"]):
		return false
	var pw = int(hc["power"])
	if pw <= 0:
		return true
	return sim.available_power(s, String(hc["power_domain"])) \
		+ sim.available_coin_power(s) >= pw




static func _pay_return_gear_cost(sim: Variant, s: int, cid: String) -> void:
	if not bool(sim.eff_of(cid).get("cost_return_gear", false)):
		return
	var arr: Array = sim.gear[s]
	if arr.is_empty():
		return
	var g: Dictionary = arr[0]
	var gcid = String(g.get("cid", ""))
	arr.erase(g)
	(sim.ps[s]["hand"] as Array).append(gcid)
	sim.log_line("  「%s」：将友方装备「%s」返回其所属手牌作为额外费用" % [
		sim.card_name(cid), sim.card_name(gcid)], "sys")
	sim.recompute_control()




static func _apply_optional_cost_reduce(sim: Variant, s: int, cost: Dictionary) -> Dictionary:
	var red: Variant = sim.optional_extra_cost_reduce(s)
	if red <= 0 or cost.is_empty():
		return cost
	var out = cost.duplicate(true)
	var e0 = int(out.get("energy", 0))
	var e1 = maxi(0, e0 - red)
	out["energy"] = e1
	var left = red - (e0 - e1)
	if left > 0 and int(out.get("power_any", 0)) > 0:
		out["power_any"] = maxi(0, int(out["power_any"]) - left)
	elif left > 0 and int(out.get("power", 0)) > 0:
		out["power"] = maxi(0, int(out["power"]) - left)
	return out




static func _pay_cost(sim: Variant, s: int, cost: Dictionary, unit_scope: bool = false,
		gear_scope: bool = false) -> bool:
	if cost.has("either"):
		for o in (cost["either"] as Array):
			if sim._cost_affordable(s, o as Dictionary, unit_scope, gear_scope):
				sim._pay_cost_single_with_unit_mana(s, o as Dictionary, unit_scope, gear_scope)
				return true
		return false
	if not sim._cost_affordable(s, cost, unit_scope, gear_scope):
		return false
	sim._pay_cost_single_with_unit_mana(s, cost, unit_scope, gear_scope)
	return true




static func _pay_cost_single_with_unit_mana(sim: Variant, s: int, cost: Dictionary, unit_scope: bool,
		gear_scope: bool = false) -> void:
	var use = 0
	if unit_scope:
		var e = int(cost.get("energy", 0))
		use = mini(e, int(sim.unit_mana[s]))
	if use <= 0:
		sim._pay_single(s, cost, "", gear_scope)
		return
	var pay = cost.duplicate()
	pay["energy"] = int(cost.get("energy", 0)) - use
	sim.unit_mana[s] = int(sim.unit_mana[s]) - use
	sim._pay_single(s, pay, "", gear_scope)
	sim.log_line("  传奇「荒漠屠夫」的限单位法力：抵付 %d 点法力（剩余 %d）" % [
		use, int(sim.unit_mana[s])], "sys")




static func _pay_single(sim: Variant, s: int, cost: Dictionary, manual_cid: String = "",
		gear_scope: bool = false, restricted_scope: bool = false) -> void:
	# [装配] / 装备技能的费用：先发动山隐之焰这类「限装备符能」传奇 [T]。
	if gear_scope:
		sim._prefer_legend_resource(s, "gear", int(cost.get("energy", 0)),
			int(cost.get("power", 0)))
	var xc = int(cost.get("xp", 0))
	if xc > 0:
		sim.xp[s] = maxi(0, int(sim.xp[s]) - xc)
		sim.log_line("%s 支付 %d 点经验（剩余 %d）" % [sim.side_name(s), xc, int(sim.xp[s])], "sys")
	var field: Array = sim.ps[s]["rune_field"]
	var e = int(cost.get("energy", 0))
	var any_pw_decl = int(cost.get("power_any", 0))
	var pw_decl = int(cost.get("power", 0))
	# 手动回费：主动技能用 "__ability__"；菲兹这类内部施法用被复打法术的 cid。
	var manual_key: Variant = String(sim.manual_recycle_cid[s])
	var manual_sel: Array = []
	if (pw_decl > 0 or any_pw_decl > 0) \
			and (manual_key == "__ability__" \
				or (manual_cid != "" and manual_key == manual_cid)):
		for mi in (sim.manual_recycle[s] as Array):
			var mii = int(mi)
			if mii >= 0 and mii < field.size() and not manual_sel.has(mii):
				manual_sel.append(mii)
		sim.clear_manual_recycle(s)
	# 手动法力横置：主动技用 "__ability__"；内部施法用被复打法术的 cid。
	var manual_tap_key: Variant = String(sim.manual_tap_cid[s])
	var manual_taps: Array = []
	if manual_tap_key != "" and (manual_tap_key == "__ability__" \
			or (manual_cid != "" and manual_tap_key == manual_cid)):
		for ti in (sim.manual_tap[s] as Array):
			var tii = int(ti)
			if tii >= 0 and tii < field.size() and not bool(field[tii]["exhausted"]) \
					and not manual_sel.has(tii) and not manual_taps.has(tii):
				manual_taps.append(tii)
		sim.clear_manual_tap(s)
	# 法力池优先（含对决专用）；不够的部分再横置已准备符文。
	# 对决里先发动皎月传奇 [T]，让这笔 1 点专用法力优先抵付。
	if e > 0:
		sim._prefer_duel_legend(s)
	e -= sim._consume_mana_pool(s, e)
	# 横置顺序与 spend_runes 同口径：先横置非符能色，别把要回收的符文拿去产能
	# （旧实现按场上顺序硬点，1 紫 + 2 橙时会先烧掉橙，再回收橙 → 紫闲置）。
	# 玩家手动点选要回收的符文也跳过横置，避免刚选完就被拿去产法力。
	var tap_order: Array = []
	var pd_decl = String(cost.get("domain", ""))
	var pd_decl_list: Variant = sim.domain_key_list(pd_decl)
	if pw_decl > 0 and not pd_decl_list.is_empty():
		for i in range(field.size()):
			if not pd_decl_list.has(String(field[i]["domain"])):
				tap_order.append(i)
		for i in range(field.size()):
			if pd_decl_list.has(String(field[i]["domain"])):
				tap_order.append(i)
	else:
		for i in range(field.size()):
			tap_order.append(i)
	if not manual_sel.is_empty():
		var tap_keep: Array = []
		var tap_sel: Array = []
		for i in tap_order:
			if manual_sel.has(int(i)):
				tap_sel.append(i)
			else:
				tap_keep.append(i)
		tap_order = tap_keep + tap_sel
	# 玩家点选的法力横置符文优先（已回收的不会被选中）。
	if not manual_taps.is_empty():
		var tap_rest: Array = []
		for i in tap_order:
			if not manual_taps.has(int(i)):
				tap_rest.append(i)
		tap_order = manual_taps + tap_rest
	for i in tap_order:
		if e <= 0:
			break
		if not bool(field[i]["exhausted"]):
			field[i]["exhausted"] = true
			e -= 1
	var any_pw = any_pw_decl
	# 金币 [A]：任意色符能，可先抵付任意领域的符能费用（人类默认不动用）。
	if any_pw > 0 and sim.available_coin_power(s) > 0:
		var cp_any: Variant = sim._coin_use_for(s, any_pw, "", manual_cid)
		if cp_any > 0:
			any_pw -= cp_any
			sim.log_line("  「金币」的 [A]：抵付 %d 点符能（剩余 %d）" % [
				cp_any, sim.available_coin_power(s)], "sys")
	if any_pw > 0:
		# 符能池（任意领域）优先，再回收符文。
		any_pw -= sim._consume_power_pool(s, any_pw, "")
		# 回收顺序：手动点选 > 已横置（不浪费产能）> 活跃。
		var order_any: Array = []
		for i in manual_sel:
			order_any.append(int(i))
		for i in range(field.size()):
			if bool(field[i]["exhausted"]) and not order_any.has(i):
				order_any.append(i)
		for i in range(field.size()):
			if not bool(field[i]["exhausted"]) and not order_any.has(i):
				order_any.append(i)
		var drop_any: Array = order_any.slice(0, any_pw)
		drop_any.sort()
		drop_any.reverse()
		var any_bonus: Variant = sim._recycle_field_runes(s, field, drop_any)
		sim.stat_power_paid += any_pw
		sim.stat_runes_recycled += drop_any.size()
		if any_bonus > 0:
			sim.log_line("  回收 %d 枚活跃符文 → 法力池 +%d（先横置再回收）" % [
				any_bonus, any_bonus], "sys")
	var pw = pw_decl
	# 铁铠冥魂：限用符能可抵付单位/装备的符能费用（官方 FAQ 4）。
	# 与 play_block_reason / spend_runes 同口径：先于金币与符文回收动用。
	if restricted_scope and pw > 0 and int(sim.rad_restricted_power[s]) > 0:
		var rp_use: Variant = mini(pw, int(sim.rad_restricted_power[s]))
		pw -= rp_use
		sim.rad_restricted_power[s] = int(sim.rad_restricted_power[s]) - rp_use
		sim.log_line("  传奇「铁铠冥魂」：消耗 %d 点限定符能" % rp_use, "gold")
	# 限装备符能（山隐之焰的 [A]）：只有装备 / [装配] / 装备技能的支付才动它。
	if gear_scope and pw > 0 and int(sim.gear_power[s]) > 0:
		var gp_use: Variant = mini(pw, int(sim.gear_power[s]))
		pw -= gp_use
		sim.gear_power[s] = int(sim.gear_power[s]) - gp_use
		sim.log_line("  「山隐之焰」的 [A]：抵付 %d 点符能（剩余 %d）" % [
			gp_use, int(sim.gear_power[s])], "sys")
	if pw > 0:
		var pd = String(cost.get("domain", ""))
		if pd == "" or pd == "own":
			pd = String(field[0]["domain"]) if field.size() > 0 else ""
		# 多色卡（"a|b"）两种颜色都能回收支付（135.2.e.6.c）。
		var pd_list: Variant = sim.domain_key_list(pd)
		# 金币 [A]：任意色符能，可先抵付本段（人类默认不动用）。
		if pw > 0 and sim.available_coin_power(s) > 0:
			var cp_one: Variant = sim._coin_use_for(s, pw, pd, manual_cid)
			if cp_one > 0:
				pw -= cp_one
				sim.log_line("  「金币」的 [A]：抵付 %d 点符能（剩余 %d）" % [
					cp_one, sim.available_coin_power(s)], "sys")
		# 先横置「印」（0 费产符能），再吃符能池，最后才回收符文。
		sim._ai_use_seal_power(s, pw, pd)
		# 符能池优先（同色 + 任意领域），再回收符文。
		pw -= sim._consume_power_pool(s, pw, pd)
		# 回收顺序：手动点选 > 已横置（不浪费活跃符文的产能）> 活跃符文。
		var cand_ex: Array = []
		var cand_ready: Array = []
		for i in range(field.size()):
			if not pd_list.is_empty() and not pd_list.has(String(field[i]["domain"])):
				continue
			if bool(field[i]["exhausted"]):
				cand_ex.append(i)
			else:
				cand_ready.append(i)
		var order_pw: Array = []
		for i in manual_sel:
			if (cand_ex + cand_ready).has(int(i)):
				order_pw.append(int(i))
		for i in cand_ex + cand_ready:
			if not order_pw.has(int(i)):
				order_pw.append(int(i))
		var drop = order_pw.slice(0, pw)
		drop.sort()
		drop.reverse()
		var pw_bonus: Variant = sim._recycle_field_runes(s, field, drop)
		sim.stat_power_paid += pw
		sim.stat_runes_recycled += drop.size()
		if pw_bonus > 0:
			sim.log_line("  回收 %d 枚活跃符文 → 法力池 +%d（先横置再回收）" % [
				pw_bonus, pw_bonus], "sys")
	sim.sync_rune_counters(s)




static func _recycle_field_runes(sim: Variant, s: int, field: Array, idxs: Array,
		grant_mana: bool = true) -> int:
	var bonus = 0
	for i in idxs:
		var r: Dictionary = field[int(i)]
		var was_ready = not bool(r.get("exhausted", false))
		(sim.ps[s]["rune_deck"] as Array).insert(0, r)
		field.remove_at(int(i))
		if was_ready and grant_mana:
			sim._grant_recycled_rune_mana(s, r)
			bonus += 1
	return bonus




static func do_empower(sim: Variant, s: int, u: Dictionary, allow_free: bool = false) -> bool:
	var kw: Variant = sim.kw_of(u)
	var cost = {}
	if allow_free:
		var mx_f = int(kw.get("empower_max", 1))
		if int(u.get("empowered", 0)) >= mx_f:
			sim.log_line("  「%s」已 [已强化] → 本次强化不生效" % sim.card_name(String(u["cid"])), "sys")
			return false
	else:
		var reason: Variant = sim.empower_block_reason(s, u)
		if reason != "":
			sim.log_line("「%s」无法强化：%s" % [sim.card_name(String(u["cid"])), reason], "sys")
			return false
		cost = sim.empower_cost_of(kw, s, u)
		if bool(cost.get("destroy_ally", false)):
			# 摧毁战力最低的其他友方单位作为强化费用
			var victim_e: Dictionary = {}
			for au in sim.units:
				if int(au["side"]) != s or int(au["uid"]) == int(u["uid"]):
					continue
				if victim_e.is_empty() or sim._eff_might(au) < sim._eff_might(victim_e):
					victim_e = au
			if victim_e.is_empty():
				return false
			sim.log_line("  「%s」的 [强化] 费用：摧毁友方「%s」" % [
				sim.card_name(String(u["cid"])), sim.card_name(String(victim_e["cid"]))], "bad")
			sim.kill_unit(victim_e)
		elif not sim._pay_cost(s, cost):
			return false
		# [T] 作为强化费用（剑头蛟的卵）：支付后横置该物体。
		if bool(cost.get("tap", false)):
			# 单位有 col/row；装备没有。单位 uid 与装备 uid 是两套序列，不能按 uid 猜类型。
			if u.has("col"):
				sim._exhaust_unit(u)
				u["t_used"] = true
			else:
				u["exhausted"] = true
			sim.log_line("  → 横置「%s」支付 [T] 强化费用" % sim.card_name(String(u["cid"])), "sys")
		# 沙漠死神：「使用费用 ≥7 的主动技能」也包括 [强化] 这个主动技能。
		sim._legend_ability_trigger(s, int(cost.get("energy", 0)))
	u["empowered"] = int(u.get("empowered", 0)) + 1
	if allow_free:
		# 旋风武者：回合结束时解除这次（临时）强化。
		u["temp_empower_up"] = int(u.get("temp_empower_up", 0)) + 1
	var n = int(u["empowered"])
	sim.log_line("%s 强化「%s」（第 %d 次）· %s" % [
		sim.side_name(s), sim.card_name(String(u["cid"])), n,
		"由效果强化" if allow_free else "费用 %s" % sim._cost_desc([cost])], "gold")
	# 传奇补充表：当你强化其他物体时（铁血狼母 / 流光镜影）
	sim.legend_trigger("empower_other", s, {"uid": int(u["uid"])})
	# 重新取关键词：此刻 on_empowered 分支才开始生效（首次强化）
	kw = sim.kw_of(u)
	# 达到指定强化次数时的永久获得（凯尔：3 次 → [法盾3][游走]）
	var atmap: Dictionary = kw.get("on_empower_at", {})
	if not atmap.is_empty():
		var atv: Variant = atmap.get(str(n), atmap.get(n, null))
		if atv is Dictionary:
			var ad: Dictionary = atv
			if bool(ad.get("wander", false)):
				u["wander_perm"] = true
			if int(ad.get("spell_shield_n", 0)) > 0:
				u["spell_shield_n"] = maxi(int(u.get("spell_shield_n", 0)),
					int(ad["spell_shield_n"]))
			if int(ad.get("might_plus", 0)) > 0:
				u["buff_s"] = int(u.get("buff_s", 0)) + int(ad["might_plus"])
			sim.log_line("  「%s」达到第 %d 次强化 → 获得 [已强化] 永久效果" % [
				sim.card_name(String(u["cid"])), n], "gold")
	# [已强化] 分支里的一次性效果（官方「当我变为[已强化]时…」）
	var emp: Dictionary = kw.get("on_empowered", {})
	var ops: Array = emp.get("on_empower_op", [])
	for op in ops:
		sim._run_empower_op(s, u, op)
	sim.cue_fired.emit("buff_apply", {"side": s})
	sim.changed.emit()
	return true




static func _run_empower_op(sim: Variant, s: int, u: Dictionary, op: Dictionary) -> void:
	var name = String(op.get("op", ""))
	var cid = String(u["cid"])
	match name:
		"buff_self_s":
			u["buff_s"] = int(u.get("buff_s", 0)) + int(op.get("n", 0))
			sim.log_line("  [已强化]「%s」本回合战力 +%d" % [sim.card_name(cid), int(op.get("n", 0))], "good")
		"draw":
			sim.draw_cards(s, int(op.get("n", 0)))
		"burn_opponent":
			var foe = 1 - s
			sim.burn_cards(foe, int(op.get("n", 0)))
		"buff_unit_s":
			sim.pending_target = {"side": s, "kind": "buff_s", "src_uid": int(u["uid"]),
				"cid": cid, "n": int(op.get("n", 0))}
			sim.log_line("  [已强化]「%s」：选择一名单位，本回合 [S]+%d" % [
				sim.card_name(cid), int(op.get("n", 0))], "sys")
		"predict":
			sim.predict(s, int(op.get("n", 1)), cid)
			sim.log_line("  [已强化]「%s」：[洞察%d]" % [sim.card_name(cid), int(op.get("n", 1))], "good")
		_:
			sim.log_line("  [已强化] 效果「%s」未实现 → 跳过" % name, "sys")




static func _burn_out(sim: Variant, s: int) -> bool:
	var p: Dictionary = sim.ps[s]
	sim.burnouts[s] = int(sim.burnouts[s]) + 1
	var rec: int = (p["trash"] as Array).size()
	if rec > 0:
		# 432.2.b：多张同时回收至主牌堆时，必须先行洗匀
		p["deck"] = sim.shuffled(p["trash"])
		(p["trash"] as Array).clear()
	var opp = 1 - s
	var op: Dictionary = sim.ps[opp]
	op["score"] = int(op["score"]) + 1
	sim.cue_fired.emit("score_up", {"side": opp, "score": int(op["score"]), "burnout": true})
	sim.log_line("💀 %s 燃尽（第 %d 次）：废牌堆 %d 张洗回主牌堆 → %s +1 分（%d/%d）" % [
		sim.side_name(s), int(sim.burnouts[s]), rec, sim.side_name(opp),
		int(op["score"]), sim.win_score()], "bad")
	# 432.3.b：燃尽所获得的分数无法通过任何方式替换或阻止
	# （故不走 _grant_bonus_score —— 那里有缇亚娜的得分拦截）。
	if int(op["score"]) >= sim.win_score() and sim.winner == -1:
		sim.winner = opp
		sim.log_line("🏆 %s 因对手燃尽达到 %d 分，对局结束（T%d）" % [
			sim.side_name(opp), sim.win_score(), sim.turn], "gold")
		sim.finished.emit(sim.winner)
	return not (p["deck"] as Array).is_empty()




static func burn_cards(sim: Variant, s: int, n: int) -> void:
	var p: Dictionary = sim.ps[s]
	var cnt = 0
	for i in range(n):
		if (p["deck"] as Array).is_empty():
			sim._burn_out(s)
			if (p["deck"] as Array).is_empty():
				var guard_b = 0
				while (p["deck"] as Array).is_empty() and sim.winner == -1 and guard_b < 40:
					guard_b += 1
					sim._burn_out(s)
				if (p["deck"] as Array).is_empty() or sim.winner != -1:
					break
		var cid = String((p["deck"] as Array).pop_back())
		(p["trash"] as Array).append(cid)
		cnt += 1
	if cnt > 0:
		sim.log_line("%s [燃烧]：主牌堆顶 %d 张进入废牌堆" % [sim.side_name(s), cnt], "bad")




static func add_resource(sim: Variant, s: int, n_energy: int, n_power: int, power_domain: String = "") -> void:
	# [获得] 不再把符文从牌库搬到场上：官方 Core Rules 164.2 / 166 / 204.4.b.1
	# 规定符文产出进入「符文池」，资源本身不绑定在符文上。放进法力池/符能池后，
	# 付费用池优先扣，回合结束清零；这样皎月等「获得[1]」不会凭空飞出一枚活跃符文。
	if n_energy > 0:
		sim.mana_pool[s] = int(sim.mana_pool[s]) + n_energy
	if n_power > 0:
		var pd = power_domain
		if pd == "" or pd == "own":
			pd = "any"
		elif pd.contains("|"):
			# 多色卡的 [c] 池按第一种颜色记账（池子只认单色 / any 两个维度）。
			pd = String(sim.domain_key_list(pd)[0])
		var d: Dictionary = sim.power_pool[s]
		d[pd] = int(d.get(pd, 0)) + n_power
	sim.sync_rune_counters(s)
	sim.log_line("%s [获得]：法力池 +%d · 符能池 +%d%s" % [sim.side_name(s), n_energy, n_power,
		("" if power_domain == "" or power_domain == "own"
			else "（%s）" % sim.domain_label(power_domain))], "good")




static func _ready_runes_n(sim: Variant, s: int, n: int) -> int:
	var done = 0
	for r in (sim.ps[s]["rune_field"] as Array):
		if done >= n:
			break
		if bool(r["exhausted"]):
			r["exhausted"] = false
			done += 1
	sim.sync_rune_counters(s)
	return done




static func predict(sim: Variant, s: int, n: int, cid: String,
		then_reveal_draw_if_spell: bool = false) -> void:
	sim._voidling_precheck(s)
	var p: Dictionary = sim.ps[s]
	var deck: Array = p["deck"]
	if deck.is_empty():
		sim.log_line("%s [洞察]：主牌堆为空 → 无牌可看" % sim.side_name(s), "sys")
		return
	var cnt = mini(n, deck.size())
	var peeked: Array = []
	for i in range(cnt):
		# 与牌堆顶同序：peeked[0] = 最上面一张。
		peeked.append(String(deck[deck.size() - 1 - i]))
	sim.pending_peek = {"side": s, "stage": "predict", "cid": cid,
		"n": cnt, "options": peeked,
		"then_reveal_draw_if_spell": then_reveal_draw_if_spell}
	# 垓兽：如果从你的主牌堆中被展示 → 你 [获得][N]
	var rg_n = 0
	for rc in peeked:
		rg_n += int(sim.eff_of(String(rc)).get("reveal_gain", 0))
	if rg_n > 0:
		sim.add_resource(s, rg_n, 0, "")
		sim.log_line("  「垓兽」被展示 → %s [获得] %d 法力" % [sim.side_name(s), rg_n], "good")
	sim.log_line("%s [洞察%d]：查看主牌堆顶 %d 张（%s），可回收任意张" % [
		sim.side_name(s), n, cnt, ", ".join(peeked.map(func(x): return sim.card_name(String(x))))], "sys")




static func flow_block_reason(sim: Variant, s: int, cid: String) -> String:
	var fl: Dictionary = sim.all_kw_of(cid).get("flow", {})
	if fl.is_empty():
		return "该卡没有 [流转] 能力"
	if not (sim.ps[s]["trash"] as Array).has(cid):
		return "废牌堆中没有这张牌"
	var cost: Dictionary = fl.get("cost", {})
	if cost.is_empty():
		return ""
	return "" if sim._cost_affordable(s, cost) else "流转费用不足（%s）" % sim._cost_desc([cost])




static func play_from_trash(sim: Variant, s: int, cid: String, col: int) -> bool:
	var reason: Variant = sim.flow_block_reason(s, cid)
	if reason != "":
		sim.log_line("「%s」无法以 [流转] 打出：%s" % [sim.card_name(cid), reason], "sys")
		return false
	var eff: Variant = sim.eff_of(cid)
	var fl: Dictionary = eff.get("flow", {})
	var cost: Dictionary = fl.get("cost", {})
	# 观星者：你从废牌堆打出的 [流转] 法术费用减少 [2]，不得低于 [1]。
	var fd = 0
	for fd_u in sim.units:
		if int(fd_u["side"]) == s:
			fd = maxi(fd, int(sim.eff_of(String(fd_u.get("cid", ""))).get("flow_discount", 0)))
	if fd > 0 and int(cost.get("energy", 0)) > 0:
		cost = cost.duplicate(true)
		cost["energy"] = maxi(1, int(cost["energy"]) - fd)
		sim.log_line("  「观星者」：[流转] 费用减少 %d（本次法力 %d）" % [
			fd, int(cost["energy"])], "sys")
	if not cost.is_empty():
		sim._pay_single(s, cost)
	var trash: Array = sim.ps[s]["trash"]
	var at = trash.rfind(cid)
	if at >= 0:
		trash.remove_at(at)
	sim.log_line("%s 以 [流转] 从废牌堆打出「%s」· 费用 %s" % [
		sim.side_name(s), sim.card_name(cid), sim._cost_desc([cost])], "gold")
	# 打出本体（法术走法术路径，单位走单位路径）
	var c: Dictionary = sim.cards[cid]
	var ptype: Variant = sim.primary_type(c)
	if ptype == sim.CT_SPELL:
		sim.pending_spell = {"side": s, "cid": cid}
		sim.apply_on_play(s, c, -1)
		if sim.pending_target.is_empty() and sim.pending_peek.is_empty() and sim.pending_discard.is_empty():
			sim.to_banish(s, cid)
			sim.pending_spell = {}
	else:
		# 单位：从废牌堆直接放到基地（费用已付，跳过手牌路径）
		var new_uid: Variant = sim.uid_seq
		sim.uid_seq += 1
		sim.units.append({
			"uid": new_uid, "cid": cid, "side": s, "col": col, "row": sim.DEPLOY[s],
			"exhausted": true, "damage": 0, "buff_s": 0, "move_count": 0,
			"immune": false, "card": c, "empowered": 0
		})
		sim._apply_offhand_entry(s, sim.units[sim.units.size() - 1])
		sim.apply_on_play(s, c, new_uid)
		sim.to_banish(s, cid)
	sim.recompute_control()
	sim.changed.emit()
	return true


