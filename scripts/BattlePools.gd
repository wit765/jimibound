extends RefCounted
## BattlePools（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func available_energy(sim: Variant, s: int) -> int:
	return sim.ready_runes(s) + int(sim.mana_pool[s]) + int(sim.duel_mana_pool[s]) \
		+ sim._duel_legend_potential(s)




static func _duel_legend_potential(sim: Variant, s: int) -> int:
	if not sim.duel_active or sim.winner != -1 or sim.phase != "MAIN":
		return 0
	if s < 0 or s > 1 or bool(sim.legend_t_used[s]) or not bool(sim.legend_ready[s]):
		return 0
	var t: Dictionary = sim._legend_t_def_for(s)
	if t.is_empty():
		return 0
	for op_v in (t.get("ops", []) as Array):
		var op: Dictionary = op_v
		if String(op.get("op", "")) == "resource" \
				and bool(op.get("showdown_only", false)) \
				and int(op.get("energy", 0)) > 0:
			return 1
	return 0




static func _legend_resource_potential(sim: Variant, s: int, scope: String) -> Dictionary:
	var res = {"energy": 0, "power": 0}
	if s < 0 or s > 1 or sim.phase != "MAIN" or sim.winner != -1:
		return res
	if bool(sim.legend_t_used[s]) or not bool(sim.legend_ready[s]):
		return res
	var t: Dictionary = sim._legend_t_def_for(s)
	if t.is_empty():
		return res
	var react = bool(t.get("reaction", false)) or bool(t.get("quick", false))
	if not react and s != sim.side:
		return res
	if int(t.get("xp_cost", 0)) > int(sim.xp[s]):
		return res
	# 只自动发动「免费」的资源型 [T]（奥恩/卡莎/皎月）。荒漠屠夫这类要付
	# 2 符能的 [T] 不在这里替玩家横置，也不把它的产出算进可用资源。
	var tcost: Variant = sim._legend_t_cost(s, t)
	if int(tcost.get("energy", 0)) > 0 or int(tcost.get("power", 0)) > 0:
		return res
	for op_v in (t.get("ops", []) as Array):
		var op: Dictionary = op_v
		if String(op.get("op", "")) != "resource":
			continue
		var op_scope = "any"
		if bool(op.get("gear_only", false)):
			op_scope = "gear"
		elif bool(op.get("unit_only", false)):
			op_scope = "unit"
		elif bool(op.get("spell_only", false)):
			op_scope = "spell"
		elif bool(op.get("showdown_only", false)):
			op_scope = "duel"
		if scope != op_scope:
			continue
		if op_scope == "duel" and not sim.duel_active:
			continue
		res["energy"] = int(op.get("energy", 0))
		res["power"] = int(op.get("power", 0))
		return res
	return res




static func _legend_scope_for_card(sim: Variant, c: Dictionary) -> String:
	if c.is_empty():
		return ""
	if sim._is_spell_card(c):
		return "spell"
	var cid = String(c.get("id", ""))
	if sim.primary_type(c) == sim.CT_GEAR or (cid != "" and sim.is_unit_gear(cid)):
		return "gear"
	if sim.primary_type(c) == sim.CT_UNIT:
		return "unit"
	return ""




static func _prefer_legend_resource(sim: Variant, s: int, scope: String,
		need_energy: int = -1, need_power: int = -1) -> void:
	if sim._prefer_legend_busy or scope == "":
		return
	var pot: Variant = sim._legend_resource_potential(s, scope)
	if int(pot.get("energy", 0)) + int(pot.get("power", 0)) <= 0:
		return
	# 给了「本次要付多少」时，只在真正能用上这类资源时发动：
	# 例：0 符能费的装备不必为它横置山隐之焰。
	if need_energy >= 0 or need_power >= 0:
		var usable = (int(pot.get("energy", 0)) > 0 and need_energy > 0) \
			or (int(pot.get("power", 0)) > 0 and need_power > 0)
		if not usable:
			return
	if sim.legend_t_block_reason(s) != "":
		return
	sim._prefer_legend_busy = true
	sim.activate_legend(s)
	sim._prefer_legend_busy = false




static func _prefer_duel_legend(sim: Variant, s: int) -> void:
	sim._prefer_legend_resource(s, "duel")




static func _ai_use_seal_power(sim: Variant, s: int, need: int, domain: String) -> void:
	if need <= 0 or not sim._ai_decides(s):
		return
	var d = "" if domain == "own" else domain
	var ds: Variant = sim.domain_key_list(d)
	for g_v in (sim.gear[s] as Array):
		if need <= 0:
			break
		var g: Dictionary = g_v
		if bool(g.get("exhausted", false)):
			continue
		if String(g.get("cid", "")) == "coin_token":
			continue
		var gt: Dictionary = sim.gear_eff_of(g).get("gear_t", {})
		if String(gt.get("op", "")) != "gain_power":
			continue
		if int(gt.get("energy", 0)) > 0:
			continue
		# 非自己回合只有 [反应] 装备技能能发动（与 activate_gear 同口径）。
		if s != sim.side and not bool(gt.get("reaction", false)):
			continue
		var gd = String(gt.get("domain", ""))
		if gd == "":
			gd = sim.power_domain_for_card(String(g.get("cid", "")))
		if not ds.is_empty() and not ds.has(gd):
			continue
		if sim.activate_gear(int(g["uid"]), s):
			need -= int(gt.get("n", 1))




static func _ai_seal_in_hand(sim: Variant, s: int) -> int:
	var hand: Array = sim.ps[s]["hand"]
	for i in range(hand.size()):
		var cid = String(hand[i])
		var c: Dictionary = sim.cards.get(cid, {})
		if sim.primary_type(c) != sim.CT_GEAR or int(c.get("energy", 0)) != 0:
			continue
		var gt: Dictionary = sim.gear_eff_of({"cid": cid}).get("gear_t", {})
		if String(gt.get("op", "")) == "gain_power":
			return i
	return -1




static func power_pool_total(sim: Variant, s: int) -> int:
	var n = 0
	for k in (sim.power_pool[s] as Dictionary).keys():
		n += int((sim.power_pool[s] as Dictionary)[k])
	return n




static func power_pool_for(sim: Variant, s: int, domain: String) -> int:
	var d: Dictionary = sim.power_pool[s]
	var ds: Variant = sim.domain_key_list(domain)
	if ds.is_empty():
		return sim.power_pool_total(s)
	var n = int(d.get("any", 0))
	for k in ds:
		n += int(d.get(String(k), 0))
	return n




static func set_manual_recycle(sim: Variant, s: int, idxs: Array, cid: String) -> void:
	sim.manual_recycle[s] = idxs.duplicate()
	sim.manual_recycle_cid[s] = cid




static func clear_manual_recycle(sim: Variant, s: int) -> void:
	sim.manual_recycle[s] = []
	sim.manual_recycle_cid[s] = ""
	# 法力横置 / 金币 [A] 与符能回收是同一笔支付的偏好；清一边就整笔作废。
	sim.manual_tap[s] = []
	sim.manual_tap_cid[s] = ""
	sim.manual_coin[s] = 0
	sim.manual_coin_cid[s] = ""




static func set_manual_tap(sim: Variant, s: int, idxs: Array, cid: String) -> void:
	sim.manual_tap[s] = idxs.duplicate()
	sim.manual_tap_cid[s] = cid




static func clear_manual_tap(sim: Variant, s: int) -> void:
	sim.manual_tap[s] = []
	sim.manual_tap_cid[s] = ""




static func set_manual_coin(sim: Variant, s: int, n: int, cid: String) -> void:
	sim.manual_coin[s] = maxi(0, n)
	sim.manual_coin_cid[s] = cid




static func clear_manual_coin(sim: Variant, s: int) -> void:
	sim.manual_coin[s] = 0
	sim.manual_coin_cid[s] = ""




static func energy_cost_total(sim: Variant, s: int, c: Dictionary, extra: int = 0, discount: int = 0) -> int:
	var base_e = int(c.get("energy", 0))
	var cost_cid = String(c.get("id", ""))
	if sim._is_spell_card(c):
		base_e = sim.spell_energy_cost(s, cost_cid)
	elif cost_cid != "" and not bool(c.get("_no_dynamic_cost", false)):
		base_e = sim.unit_energy_cost(s, cost_cid)
	var e = maxi(0, base_e - maxi(0, discount)) + maxi(0, extra)
	if sim._is_spell_card(c) and int(sim.next_spell_discount[s]) > 0:
		e = maxi(0, e - int(sim.next_spell_discount[s]))
	return e




static func energy_tap_preview(sim: Variant, s: int, c: Dictionary, extra: int = 0, discount: int = 0) -> int:
	var e: Variant = sim.energy_cost_total(s, c, extra, discount)
	if sim._is_spell_card(c) and int(sim.spell_mana[s]) > 0:
		e -= mini(e, int(sim.spell_mana[s]))
	if not sim._is_spell_card(c) and sim.primary_type(c) == sim.CT_UNIT \
			and int(sim.unit_mana[s]) > 0 and e > 0:
		e -= mini(e, int(sim.unit_mana[s]))
	# _consume_mana_pool 先扣对决专用，再扣普通法力池；合计抵扣即可。
	# 皎月的对决传奇 [T] 还没发动时也算可用（支付时自动发动）。
	e -= mini(e, int(sim.mana_pool[s]) + int(sim.duel_mana_pool[s]) + sim._duel_legend_potential(s))
	return maxi(0, e)




static func energy_tap_gap(sim: Variant, s: int, raw: int) -> int:
	return maxi(0, raw - int(sim.mana_pool[s]) - int(sim.duel_mana_pool[s])
		- sim._duel_legend_potential(s))




static func available_power(sim: Variant, s: int, domain: String, gear_scope: bool = false) -> int:
	var d = "" if domain == "own" else domain
	var n: Variant = sim.field_runes_of(s, d) + sim.power_pool_for(s, d)
	# 限装备符能（山隐之焰）只在付装备/装配/装备技能时才算进来。
	# 传奇 [T] 还没发动时也算可用，支付时自动横置（_prefer_legend_resource）。
	if gear_scope:
		n += int(sim.gear_power[s]) + int(sim._legend_resource_potential(s, "gear").get("power", 0))
	# 「印」还没发动时也算可用（支付时自动横置；同类资源差 1 点也能出牌）。
	n += sim._seal_power_potential(s, d)
	return n




static func _seal_power_potential(sim: Variant, s: int, domain: String) -> int:
	if s < 0 or s > 1 or sim.phase != "MAIN" or sim.winner != -1:
		return 0
	var d = "" if domain == "own" else domain
	var ds: Variant = sim.domain_key_list(d)
	var n = 0
	for g_v in (sim.gear[s] as Array):
		var g: Dictionary = g_v
		if bool(g.get("exhausted", false)):
			continue
		if String(g.get("cid", "")) == "coin_token":
			continue
		var gt: Dictionary = sim.gear_eff_of(g).get("gear_t", {})
		if String(gt.get("op", "")) != "gain_power":
			continue
		if int(gt.get("energy", 0)) > 0:
			continue
		# 非自己回合只有 [反应] 装备技能能发动（与 activate_gear 同口径）。
		if s != sim.side and not bool(gt.get("reaction", false)):
			continue
		var gd = String(gt.get("domain", ""))
		if gd == "":
			gd = sim.power_domain_for_card(String(g.get("cid", "")))
		if not ds.is_empty() and not ds.has(gd):
			continue
		n += int(gt.get("n", 1))
	return n




static func _consume_mana_pool(sim: Variant, s: int, need: int) -> int:
	var got = 0
	var d: Variant = mini(need, int(sim.duel_mana_pool[s]))
	sim.duel_mana_pool[s] = int(sim.duel_mana_pool[s]) - d
	got += d
	var m: Variant = mini(need - got, int(sim.mana_pool[s]))
	sim.mana_pool[s] = int(sim.mana_pool[s]) - m
	got += m
	return got




static func _consume_power_pool(sim: Variant, s: int, need: int, domain: String) -> int:
	if need <= 0:
		return 0
	var d: Dictionary = sim.power_pool[s]
	var got = 0
	var ds: Variant = sim.domain_key_list(domain)
	if ds.is_empty():
		# 任意色：先扣同额度的普通领域，最后扣 "any"。
		for k in d.keys():
			if String(k) == "any":
				continue
			var use = mini(need - got, int(d[k]))
			if use > 0:
				d[k] = int(d[k]) - use
				got += use
			if got >= need:
				break
	else:
		for k in ds:
			var use_k = mini(need - got, int(d.get(String(k), 0)))
			if use_k > 0:
				d[String(k)] = int(d[String(k)]) - use_k
				got += use_k
			if got >= need:
				break
	var use_any = mini(need - got, int(d.get("any", 0)))
	if use_any > 0:
		d["any"] = int(d["any"]) - use_any
		got += use_any
	# 清掉归零的键，便于 UI / 存档保持干净。
	for k in d.keys():
		if int(d[k]) <= 0:
			d.erase(k)
	return got




static func _grant_recycled_rune_mana(sim: Variant, s: int, r: Dictionary) -> void:
	if bool(r.get("duel_only", false)):
		sim.duel_mana_pool[s] = int(sim.duel_mana_pool[s]) + 1
	else:
		sim.mana_pool[s] = int(sim.mana_pool[s]) + 1




static func field_runes_of(sim: Variant, s: int, d: String) -> int:
	# 空 domain = [A] 任意色符能（无色卡如「妮蔻」带符能费用时），任意色符文都可用；
	# "a|b" = 多色卡的 [c]，两种颜色的场上符文都算。
	var ds: Variant = sim.domain_key_list(d)
	var n = 0
	for r in (sim.ps[s]["rune_field"] as Array):
		if ds.is_empty() or ds.has(String(r["domain"])):
			n += 1
	return n




static func sync_rune_counters(sim: Variant, s: int) -> void:
	var p: Dictionary = sim.ps[s]
	p["mana"] = sim.ready_runes(s)
	p["runes"] = (p["rune_field"] as Array).size()




static func rune_summary(sim: Variant, s: int) -> String:
	var parts: Array = []
	for d in sim.domain_identity:
		var dd = String(d)
		var total: Variant = sim.field_runes_of(s, dd)
		var ready = 0
		for r in (sim.ps[s]["rune_field"] as Array):
			if String(r["domain"]) == dd and not bool(r["exhausted"]):
				ready += 1
		parts.append("%s %d(备%d)" % [sim.domain_label(dd), total, ready])
	var txt = ""
	for p in parts:
		if txt != "":
			txt += "  ·  "
		txt += String(p)
	return txt




static func channel_runes(sim: Variant, s: int, n: int) -> void:
	var p: Dictionary = sim.ps[s]
	var rd: Array = p["rune_deck"]
	var got: Array = []
	for i in range(n):
		if rd.is_empty():
			break
		var r: Dictionary = (rd.pop_back() as Dictionary).duplicate()
		r["exhausted"] = false
		(p["rune_field"] as Array).append(r)
		got.append(sim.domain_label(String(r["domain"])))
	var shown = ""
	for g in got:
		if shown != "":
			shown += " "
		shown += String(g)
	var rc_bonus: Variant = sim._rad_aura_int(s, "rune_channel_bonus")
	if rc_bonus > 0 and not rd.is_empty():
		var r2: Dictionary = (rd.pop_back() as Dictionary).duplicate()
		r2["exhausted"] = true
		(p["rune_field"] as Array).append(r2)
		sim.log_line("  「天界双足龙」：额外召出 %d 枚休眠符文" % rc_bonus, "good")
	sim.log_line("Channel：召出 %d 枚符文 [%s] → 场上 %d 枚 · %s" % [
		got.size(), shown, (p["rune_field"] as Array).size(), sim.rune_summary(s)], "sys")
	sim.sync_rune_counters(s)




static func channel_exhausted_rune(sim: Variant, s: int, n: int = 1) -> int:
	var p: Dictionary = sim.ps[s]
	var rd: Array = p["rune_deck"]
	var got = 0
	for i in range(n):
		if rd.is_empty():
			break
		var r: Dictionary = (rd.pop_back() as Dictionary).duplicate()
		r["exhausted"] = true
		(p["rune_field"] as Array).append(r)
		got += 1
	sim.sync_rune_counters(s)
	return got




static func _owns_bf_with_two_units(sim: Variant, s: int) -> bool:
	for b in range(3 if sim.pit_active else 2):
		if int(sim.control[b]) != s:
			continue
		var cnt = 0
		for u in sim.units:
			if int(u["side"]) == s and sim.bf_of(int(u["col"]), int(u["row"])) == b:
				cnt += 1
		if cnt == 2:
			return true
	return false




static func _equip_host_gap(sim: Variant, s: int, host_uid: int) -> int:
	var mx: int = 0
	for u in sim.units:
		if int(u["side"]) == s:
			mx = maxi(mx, sim._eff_might(u))
	var hu: Variant = sim.unit_by_id(host_uid)
	if hu.is_empty():
		return 0
	return maxi(0, mx - sim._eff_might(hu))




static func _dynamic_cost_reduce(sim: Variant, s: int, cid: String, base: int) -> int:
	var e: int = base
	var eff: Dictionary = sim.eff_of(cid)
	# 忠诚不渝：废牌堆里有「鸟类/猫科/犬形/魄罗」且费用不高于 [2] 的单位 → 费用减少 [2]
	var ts: Dictionary = eff.get("cost_reduce_if_trash_tag", {})
	if not ts.is_empty():
		var tags: Array = ts.get("tags", [])
		var cap: int = int(ts.get("max_energy", 2))
		var hit: bool = false
		for tc in (sim.ps[s]["trash"] as Array):
			var tcid: String = String(tc)
			if not sim._is_unit_card(tcid):
				continue
			var tc2: Dictionary = sim.cards.get(tcid, {})
			if int(tc2.get("energy", 99)) > cap:
				continue
			for tg in (tc2.get("tags", []) as Array):
				if tags.has(String(tg)):
					hit = true
					break
			if hit:
				break
		if hit:
			e = maxi(0, e - int(ts.get("n", 2)))
	# 海克斯科技护手：法力费用减少所选单位的战力。
	# 原型没有「先选宿主再付费」的浮层，取己方可装配单位中的最高战力。
	if int(eff.get("cost_minus_max_ally_might", 0)) > 0:
		var mx: int = 0
		for u in sim.units:
			if int(u["side"]) == s:
				mx = maxi(mx, sim._eff_might(u))
		e = maxi(0, e - mx)
	return e




static func _unit_level_cost_reduce(sim: Variant, s: int, cid: String) -> Dictionary:
	var out = {"energy": 0, "power": 0}
	var best = -1
	for step_v in (sim.eff_of(cid).get("cost_level_reduce", []) as Array):
		var step: Dictionary = step_v
		var lv = int(step.get("level", 0))
		if lv > best and sim.level_ok(s, lv):
			best = lv
			out["energy"] = int(step.get("energy", 0))
			out["power"] = int(step.get("power", 0))
	return out




static func unit_energy_cost(sim: Variant, s: int, cid: String, source: String = "hand") -> int:
	var c: Dictionary = sim.cards.get(cid, {})
	var e = int(c.get("energy", 0))
	var eff: Dictionary = sim.eff_of(cid)
	# 易：按 [等级] 档位减费
	var lcr: Variant = sim._unit_level_cost_reduce(s, cid)
	e = maxi(0, e - int(lcr.get("energy", 0)))
	# 传奇「时间刺客」：下一名单位费用 -[2]
	var ld0: Dictionary = sim.rad_legend_discount[s]
	if not ld0.is_empty() and sim.primary_type(c) == sim.CT_UNIT:
		e = maxi(0, e - int(ld0.get("energy", 0)))
	# RAD：不速之客（每名休眠单位 -1）/ 觅血虫群（每次征服 -2）/ 奥莉安娜（装备 -1）
	var ex_n = 0
	for eu0 in sim.units:
		if int(eu0["side"]) == s and bool(eu0.get("exhausted", false)):
			ex_n += 1
	for au1 in sim.units:
		if int(au1["side"]) != s:
			continue
		var ae1: Dictionary = sim.eff_of(String(au1["cid"])).get("aura", {})
		e -= int(ae1.get("cost_reduce_per_exhausted", 0)) * ex_n
		e -= int(ae1.get("cost_reduce_per_conquer", 0)) * (sim.conquered_this_turn[s] as Array).size()
		if sim.primary_type(c) == sim.CT_GEAR and int(ae1.get("gear_cost_reduce", 0)) > 0 \
				and not bool(sim.rad_gear_cost_used[s]):
			e -= int(ae1.get("gear_cost_reduce", 0))
	e = maxi(0, e)
	var per = int(eff.get("cost_reduce_per_play", 0))
	if per > 0:
		e = maxi(int(eff.get("cost_floor", 1)), e - per * int(sim.plays_this_turn[s]))
	# [鼓舞]—我的费用减少 N（诺克萨斯新兵）：本回合已打出过其他牌时生效。
	# 规则 812.1.c：这张牌自己不计入，plays_this_turn 在付款完成后才 +1。
	var cr_legion = int(eff.get("cost_reduce", 0))
	if cr_legion > 0 and bool(eff.get("require_earlier_play", false)) \
			and int(sim.plays_this_turn[s]) > 0:
		e = maxi(0, e - cr_legion)
	# 粗鲁的海盗：可弃 1 张手牌作为额外费用 → 费用 -N（手里至少还有另一张可弃）
	var crd = int(eff.get("cost_reduce_discard", 0))
	if crd > 0 and source == "hand" and (sim.ps[s]["hand"] as Array).size() > 1:
		e = maxi(0, e - crd)
	# 裂魂者喇煞：废牌堆每有 1 张牌 → 费用 -N
	var cpt = int(eff.get("cost_reduce_per_trash", 0))
	if cpt > 0:
		e = maxi(0, e - cpt * (sim.ps[s]["trash"] as Array).size())
	# 影刃潜伏者：废牌堆每有一张同名卡 → 费用 -N
	var csn = int(eff.get("cost_reduce_same_name_trash", 0))
	if csn > 0:
		for csn_c in (sim.ps[s]["trash"] as Array):
			if String(csn_c) == cid:
				e = maxi(0, e - csn)
	if source != "hand":
		e = maxi(0, e - int(eff.get("cost_reduce_outside_hand", 0)))
	# 广场守卫：你每控制一件装备，我的费用便减少 [1]
	var cpg = int(eff.get("cost_reduce_per_gear", 0))
	if cpg > 0:
		e = maxi(0, e - cpg * sim.gear_count(s))
	# 打出前「任意数量」选择：预览按最大可减费，选定后按实际数量
	if bool(eff.get("prepay_consume_gains_any", false)):
		if bool(sim.preplay_decided[s]):
			e = maxi(0, e - int(sim.preplay_discount[s]))
		else:
			var pg_total = 0
			for pg_u in sim.units:
				if int(pg_u["side"]) == s:
					pg_total += int(pg_u.get("gain", 0))
			e = maxi(0, e - pg_total)
	if bool(eff.get("prepay_destroy_friends_any", false)):
		if bool(sim.preplay_decided[s]):
			e = maxi(0, e - int(sim.preplay_discount[s]))
		else:
			var pd_total = 0
			for pd_u in sim.units:
				if int(pd_u["side"]) == s:
					pd_total += 1
			for pd_g in (sim.gear[s] as Array):
				if int(pd_g.get("host_uid", -1)) < 0:
					pd_total += 1
			e = maxi(0, e - pd_total)
	# 鹰翼中队：以「将一件友方装备返回手牌」为额外费用 → 费用 -N
	var ceg = int(eff.get("cost_reduce_if_extra_gear", 0))
	if ceg > 0 and not (sim.gear[s] as Array).is_empty():
		e = maxi(0, e - ceg)
	# 以战养战：本回合有敌方单位被摧毁 → 费用 -N（按侧统计，只算敌方单位）
	var ced = int(eff.get("cost_reduce_if_enemy_destroyed", 0))
	if ced > 0 and int(sim.enemy_units_destroyed_turn[s]) > 0:
		e = maxi(0, e - ced)
	# 海妖猎手：有可消耗的 [增益] → 费用 -N（打出时消耗 1 个）
	var crg = int(eff.get("cost_reduce_if_any_gain", 0))
	if crg > 0:
		for cg_u in sim.units:
			if int(cg_u["side"]) == s and int(cg_u.get("gain", 0)) > 0:
				e = maxi(0, e - crg)
				break
	# 唤龙使者：你的「龙」属性单位费用 -N（不低于 floor）
	var atr: Dictionary = eff.get("aura_cost_reduce_tag", {})
	if atr.is_empty():
		for ac_u in sim.units:
			if int(ac_u["side"]) != s:
				continue
			# 卡面没有「此处」限制：位于基地的唤龙使者也应生效。
			var at2: Dictionary = sim.eff_of(String(ac_u["cid"])).get("aura_cost_reduce_tag", {})
			if at2.is_empty():
				continue
			if (((c.get("tags", []) as Array)).has(String(at2.get("tag", "")))):
				e = maxi(int(at2.get("floor", 1)), e - int(at2.get("n", 0)))
				break
	# UNL 啃啃：对手控制着被眩晕的单位 → 费用 -N
	var crs = int(eff.get("cost_reduce_if_opp_stunned", 0))
	if crs > 0 and sim._opp_has_stunned_unit(s):
		e = maxi(0, e - crs)
	# 律法守护者：你控制着一处恰好两名单位的战场 → 费用减少 [2]
	if sim._owns_bf_with_two_units(s):
		e = maxi(0, e - int(eff.get("cost_reduce_if_bf_two_energy", 0)))
	# 琢珥鱼：你每控制一名 [强力] 单位（战力 ≥5），费用减少 N
	var cpp = int(eff.get("cost_reduce_per_powerful", 0))
	if cpp > 0:
		var np = 0
		for up in sim.units:
			if int(up["side"]) == s and sim._eff_might(up) >= 5:
				np += 1
		e = maxi(0, e - cpp * np)
	# 超大型约德尔人：本回合你每通过据守得 1 分 → 费用减少
	var cph = int(eff.get("cost_reduce_per_hold_energy", 0))
	if cph > 0:
		e = maxi(0, e - cph * sim._holds_this_turn(s))
	# 星界灵鹭：本回合下一张卡牌费用 -[2]
	e = maxi(0, e - int((sim.next_card_discount[s] as Dictionary).get("energy", 0)))
	# UNL Daisy!：你的单位中每有一种指定标签 → 费用减少 N
	var tagc: Dictionary = eff.get("cost_reduce_per_tag_count", {})
	if not tagc.is_empty():
		var seen_tags = {}
		var tlist: Array = tagc.get("tags", [])
		for tu_t in sim.units:
			if int(tu_t["side"]) != s:
				continue
			for tt in (((tu_t.get("card", {}) as Dictionary).get("tags", [])) as Array):
				if tlist.has(String(tt)):
					seen_tags[String(tt)] = true
		e = maxi(0, e - int(tagc.get("n", 1)) * seen_tags.size())
	# UNL 波比：可选消耗经验作为额外费用 → 费用减少
	var pxc: Dictionary = eff.get("optional_pay_xp_reduce_cost", {})
	if not pxc.is_empty() and int(sim.xp[s]) >= int(pxc.get("xp", 0)):
		e = maxi(0, e - int(pxc.get("reduce", 0)))
	# UNL 厄塔汗：可选摧毁友方单位作为额外费用 → 按其费用减少
	if bool(eff.get("optional_destroy_friendly_cost", false)) and source == "hand":
		if sim.play_extra.has("energy_reduce"):
			e = maxi(0, e - int(sim.play_extra["energy_reduce"]))
		else:
			var pv_e: Variant = sim._cost_destroy_preview(s, eff)
			if not pv_e.is_empty():
				e = maxi(0, e - int(pv_e.get("energy", 0)))
	# 烬 [精确]：本回合已消耗 ≥4 法力打出一个法术 → [M] 替代全部法力费用
	if not sim._jhin_alt_cost(s, cid).is_empty():
		e = 0
	# 海力亚秘库：据守后本回合非指示物单位费用 +1。
	if sim.primary_type(c) == sim.CT_UNIT and int(sim.bf_unit_penalty_turn[s]) == sim.turn:
		e += 1
	# 奥恩的锻炉：控制时，每回合第一件非指示物装备费用 -1。
	if sim.primary_type(c) == sim.CT_GEAR and int(sim.gear_played_this_turn[s]) == 0 \
			and not bool(c.get("is_token", false)):
		for b_o in range(3 if sim.pit_active else 2):
			if int(sim.control[b_o]) == s and sim.bf_id(b_o) == "sfd-213-221":
				e = maxi(0, e - 1)
				break
	return sim._dynamic_cost_reduce(s, cid, e)




static func _spell_cost_reduce_aura(sim: Variant, s: int) -> Dictionary:
	for u in sim.units:
		if int(u["side"]) != s:
			continue
		if sim.bf_of(int(u["col"]), int(u["row"])) == -1:
			continue
		# [已强化] 分支的 spell_cost_reduce
		if sim.is_empowered(u):
			var sc: Dictionary = sim.kw_of(u).get("spell_cost_reduce", {})
			if not sc.is_empty():
				return sc
		# 踊跃的学徒：只要在战场上，你的法术法力费用 -N（不低于 1）
		var asr: Variant = int(sim.kw_of(u).get("aura_spell_cost_reduce", 0))
		if asr > 0:
			return {"energy": asr}
	return {}




static func spell_energy_cost(sim: Variant, s: int, cid: String) -> int:
	var c: Dictionary = sim.cards.get(cid, {})
	var e = int(c.get("energy", 0))
	var sp: Dictionary = sim.spell_of(cid)
	# UNL 聚心凝神：[等级6] 费用 -2，[等级11] 改为 -4（取满足的最高档）
	var clr_n = 0
	for lv in (sp.get("cost_level_reduce", []) as Array):
		if sim.level_ok(s, int((lv as Dictionary).get("level", 0))):
			clr_n = maxi(clr_n, int((lv as Dictionary).get("n", 0)))
	if clr_n > 0:
		e = maxi(0, e - clr_n)
	# 御衡守念：对手得分距离胜利不超过 3 分 → 费用 -2（只减基础费用一次；
	# [回响] 额外费用按印刷费用，不再享受这笔减费，见 _echo_cost_of）。
	var opp_close_red = int(sp.get("cost_reduce_if_opp_close", 0))
	if opp_close_red > 0 and int(sim.ps[1 - s]["score"]) >= sim.WIN_SCORE - 3:
		e = maxi(0, e - opp_close_red)
	# RAD 先打再跟：本回合已将单位或装备打出到场 → 费用 -2
	var se_red: Variant = int((sim.RAD_EXT.ALL.get(cid, {}) as Dictionary).get("cost_reduce_if_played_to_bf", 0))
	if se_red > 0 and int(sim.plays_this_turn[s]) > 0:
		e = maxi(0, e - se_red)
	if String(sp.get("cost", "")) == "minus_max_might":
		var mx = 0
		for u in sim.units:
			if int(u["side"]) == s:
				mx = maxi(mx, sim._eff_might(u))
		e = maxi(0, e - mx)
	# 电能震荡：你控制着 [已强化] 的物体 → 费用 -2
	var erc = int(sp.get("cost_reduce_if_empowered_control", 0))
	if erc > 0:
		var has_emp = false
		for u in sim.units:
			if int(u["side"]) == s and sim.is_empowered(u):
				has_emp = true
				break
		if not has_emp:
			for g in (sim.gear[s] as Array):
				if int(g.get("empowered", 0)) > 0:
					has_emp = true
					break
		if has_emp:
			e = maxi(0, e - erc)
	# SFD 产量激增：控制着指定属性（如「机械」）的单位 → 费用 -N
	var crtag = int(sp.get("cost_reduce_if_tag_control", 0))
	if crtag > 0:
		var need_tag = String(sp.get("cost_reduce_tag", "Mech"))
		for u in sim.units:
			if int(u["side"]) == s \
					and (((u.get("card", {}) as Dictionary).get("tags", [])) as Array).has(need_tag):
				e = maxi(0, e - crtag)
				break
	# 薇古丝的光环只在它真正处于战斗中（所在战场双方都有单位）时生效
	for u in sim.units:
		var aura: Dictionary = sim.eff_of(String(u["cid"])).get("spell_cost_aura", {})
		if aura.is_empty():
			continue
		var bf: Variant = sim.bf_of(int(u["col"]), int(u["row"]))
		if bf == -1:
			continue
		if sim.units_in_bf(0, bf).is_empty() or sim.units_in_bf(1, bf).is_empty():
			continue
		if int(u["side"]) == s:
			e = maxi(1, e + int(aura.get("ally", 0)))
		else:
			e = maxi(0, e + int(aura.get("enemy", 0)))
	# 实干研究员 [已强化]：你的法术费用减少 [1]（最低 [1]）
	var scr: Variant = int(sim._spell_cost_reduce_aura(s).get("energy", 0))
	if scr > 0:
		e = maxi(1, e - scr)
	# 抑制之盔：对手的法术费用增加 [1]（[已强化] 时的 +[A] 在符能段处理）
	e += int(sim._spell_cost_increase_aura(s).get("energy", 0))
	# 星界灵鹭：本回合下一张卡牌费用 -[2]
	e = maxi(0, e - int((sim.next_card_discount[s] as Dictionary).get("energy", 0)))
	# 以「将一件友方装备返回手牌」为额外费用的法术 → 费用 -N
	var ceg_sp = int(sp.get("cost_reduce_if_extra_gear", 0))
	if ceg_sp > 0 and not (sim.gear[s] as Array).is_empty():
		e = maxi(0, e - ceg_sp)
	# 以战养战：本回合有敌方单位被摧毁 → 费用 -N（按侧统计，只算敌方单位）
	var ced_sp = int(sp.get("cost_reduce_if_enemy_destroyed", 0))
	if ced_sp > 0 and int(sim.enemy_units_destroyed_turn[s]) > 0:
		e = maxi(0, e - ced_sp)
	# 艾瑞莉娅：你以她为目标的法术费用减少 [1]（法力为 0 时改减 [A]，见 spend_runes）。
	if e > 0 and sim._irelia_target_discount(s):
		e = maxi(0, e - 1)
	return sim._dynamic_cost_reduce(s, cid, e)




static func _spell_cost_increase_aura(sim: Variant, s: int) -> Dictionary:
	var inc = {"energy": 0, "power": 0}
	for g in (sim.gear[1 - s] as Array):
		var gk: Dictionary = sim.gear_kw(g)
		inc["energy"] = int(inc["energy"]) + int(gk.get("enemy_spell_energy_plus", 0))
		inc["power"] = int(inc["power"]) + int(gk.get("enemy_spell_power_plus", 0))
	return inc


