extends RefCounted
## BattleSfd（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _syndra_on_field(sim: Variant, s: int) -> bool:
	for u in sim.units:
		if int(u["side"]) == s and String(u["cid"]) == "unl-146-219":
			return true
	return false




static func _echo_cost_of(sim: Variant, cid: String, s: int = -1) -> Dictionary:
	var sp: Dictionary = sim.spell_of(cid)
	var ec: Dictionary = (sp.get("echo", {}) as Dictionary).duplicate()
	# [重复]（Repeat）与 [回响] 在原型中统一按「支付额外费用再结算一次」处理
	if ec.is_empty():
		ec = (sp.get("repeat", {}) as Dictionary).duplicate()
	# 预时之门：本回合下一个法术「获得等同于其费用的[回响]」。
	# 官方 FAQ 143-144：这是**可选支付**的额外费用，不是免费立即重复；
	# 费用按印刷费用（御衡守念的 -2 只减基础费用一次，不重复减回响）。
	if ec.is_empty() and s >= 0 and int(sim.next_spell_echo[s]) > 0:
		var gc: Dictionary = sim.cards.get(cid, {})
		ec = {"energy": int(gc.get("energy", 0)),
			"power": int(gc.get("power", 0))}
		var gdom: Variant = sim.domain_key_of(gc)
		if gdom != "":
			ec["domain"] = gdom
		if int(ec.get("power", 0)) <= 0:
			ec.erase("power")
	# 辛德拉 [精确]：法术自身无 [回响] 且辛德拉在场 → 你的法术获得 [回响][2]+[K]
	# （收费授权：每次打出都可选支付 [2]和[K] 重复执行，不是免费）
	if ec.is_empty() and s >= 0 and sim._syndra_on_field(s):
		ec = {"energy": 2, "power": 1, "domain": "chaos"}
	if ec.is_empty():
		return {}
	if int(ec.get("power", 0)) > 0 and String(ec.get("domain", "")) == "":
		ec["domain"] = sim.domain_key_of(sim.cards.get(cid, {}))
	# 玛莱尖塔：控制此战场时，友方 [回响] 费用减少 [1]。
	if s >= 0:
		for b_m in range(3 if sim.pit_active else 2):
			if int(sim.control[b_m]) == s and sim.bf_id(b_m) == "sfd-211-221":
				ec["energy"] = maxi(0, int(ec.get("energy", 0)) - 1)
				break
	# 伊泽瑞尔：可选额外费用（[回响]）减少 [1] 或 [A]
	if s >= 0:
		ec = sim._apply_optional_cost_reduce(s, ec)
	return ec


## 基础费用 + 回响费用是否能同时支付（只看当前符文状态）


static func _echo_affordable(sim: Variant, s: int, cid: String) -> bool:
	var ec: Variant = sim._echo_cost_of(cid, s)
	if ec.is_empty():
		return false
	var c: Dictionary = sim.cards.get(cid, {})
	var base_e: Variant = maxi(0, sim.spell_energy_cost(s, cid) - int(sim.next_spell_discount[s]))
	var base_pw = int(c.get("power", 0))
	var base_pd: Variant = sim.domain_key_of(c)
	var add_e = int(ec.get("energy", 0))
	var add_pw = int(ec.get("power", 0))
	var add_pd = String(ec.get("domain", base_pd))
	if add_pd == "" or add_pd == "own":
		add_pd = base_pd
	# [回响] 以弃牌为额外费用（怒吼清算）：法术自身不算可弃的牌，手牌须多出 dc 张
	if int(ec.get("discard", 0)) > 0 \
			and (sim.ps[s]["hand"] as Array).size() <= int(ec["discard"]):
		return false
	if sim.available_energy(s) < base_e + add_e:
		return false
	var need = {base_pd: base_pw}
	need[add_pd] = int(need.get(add_pd, 0)) + add_pw
	for d in need.keys():
		if sim.available_power(s, String(d)) < int(need[d]):
			return false
	return true




static func _pay_spell_echo(sim: Variant, s: int, cid: String, skip_hi: int = -1) -> Dictionary:
	var ec: Variant = sim._echo_cost_of(cid, s)
	if ec.is_empty() or not sim._cost_affordable(s, ec):
		return {}
	var dc = int(ec.get("discard", 0))
	if dc > 0:
		var hand_e: Array = sim.ps[s]["hand"]
		if hand_e.size() < dc + 1:
			return {}
		for _d in range(dc):
			if hand_e.is_empty():
				break
			var idx_disc = hand_e.size() - 1
			if skip_hi >= 0 and idx_disc == skip_hi:
				idx_disc -= 1
			if idx_disc < 0:
				break
			var dcid = String(hand_e[idx_disc])
			hand_e.remove_at(idx_disc)
			if skip_hi >= 0 and idx_disc < skip_hi:
				skip_hi -= 1
			if sim.eff_of(dcid).get("discard_to_play", false):
				sim.offer_alt_play(s, dcid)
			else:
				sim._trash_add(s, dcid)
			sim.discarded_this_turn[s] = int(sim.discarded_this_turn[s]) + 1
			sim.log_line("%s [回响]：弃置「%s」" % [sim.side_name(s), sim.card_name(dcid)], "sys")
		sim._trigger_discard_ready_buff(s)
	sim._pay_single(s, ec)
	sim._echo_last_cost = ec.duplicate(true)
	return ec


## 回响重复施放：抑制本次再次触发回响，避免递归


static func _replay_spell_echo(sim: Variant, s: int, cid: String) -> void:
	sim.spell_echo_suppress = true
	# 结算呈现：回响是「同一张法术又结算了一遍」，最能被玩家误解成没生效或双倍生效。
	sim.fx_push("echo", {
		"cid": cid, "name": sim.card_name(cid), "side": s,
		"cost": sim._cost_desc([sim._echo_last_cost]) if not sim._echo_last_cost.is_empty() else "",
	})
	sim._echo_last_cost = {}
	sim._apply_spell(s, cid)
	sim.spell_echo_suppress = false


## 一次目标结算完成后：若还需回响，挂到后续 pending 或立刻重复施放


static func _schedule_echo_after_target(sim: Variant, s: int, cid: String) -> void:
	if not sim.pending_target.is_empty():
		sim.pending_target["echo_again"] = true
		return
	sim._replay_spell_echo(s, cid)




static func _gear_by_uid(sim: Variant, gu: int) -> Dictionary:
	for side in range(2):
		for g in (sim.gear[side] as Array):
			if int(g["uid"]) == gu:
				return g
	return {}


## 本张法术里第一个「指向装备」的 op（供上链前选目标 / 链项记录真实目标）。


static func _first_gear_prechain_op(sim: Variant, cid: String) -> String:
	for op_v in (sim.spell_of(cid).get("ops", []) as Array):
		var on = String((op_v as Dictionary).get("op", ""))
		if sim.SPELL_GEAR_PRECHAIN_OPS.has(on):
			return on
	return ""


## AI / 无交互路径的装备目标自动选择（与各 op 原本的自动取向一致）。


static func _gear_prechain_auto_uid(sim: Variant, s: int, cid: String) -> int:
	var op_name: Variant = sim._first_gear_prechain_op(cid)
	if op_name == "":
		return -1
	var cands: Array = sim._all_gears_for_scope(s, "any")
	if cands.is_empty():
		return -1
	var pick: Dictionary = {}
	match op_name:
		"gear_fleeting":
			# 敌方优先；同类优先已装配
			for gs in [1 - s, s]:
				for g in cands:
					if int((g as Dictionary).get("side", -1)) != gs:
						continue
					if bool((g as Dictionary).get("fleeting", false)):
						continue
					if pick.is_empty() or int((g as Dictionary).get("host_uid", -1)) >= 0:
						pick = g
				if not pick.is_empty():
					break
		"destroy_gear", "destroy_gear_then_coin":
			pick = sim._pick_gear_to_destroy(s)
			if pick.is_empty():
				pick = cands[0]
		"destroy_gear_draw2":
			for g2 in cands:
				if int((g2 as Dictionary).get("side", -1)) != s:
					pick = g2
					break
			if pick.is_empty():
				pick = cands[0]
		"return_gear_hand":
			for g3 in cands:
				if int((g3 as Dictionary).get("side", -1)) == s \
						and int((g3 as Dictionary).get("host_uid", -1)) < 0:
					pick = g3
					break
			if pick.is_empty():
				pick = cands[0]
		_:
			pick = cands[0]
	return int(pick.get("uid", -1)) if not pick.is_empty() else -1


## 全场地装备（装备区 + 部署区），按 uid 去重。


static func _all_gears_for_scope(sim: Variant, s: int, scope: String) -> Array:
	var out: Array = []
	var seen = {}
	for side in range(2):
		if scope == "own" and side != s:
			continue
		if scope == "enemy" and side == s:
			continue
		for g in (sim.gear[side] as Array):
			var gu = int((g as Dictionary).get("uid", -1))
			if gu < 0 or seen.has(gu):
				continue
			seen[gu] = true
			out.append(g)
	for bf in range(sim.deployed.size()):
		for g2 in (sim.deployed[bf] as Array):
			var gu2 = int((g2 as Dictionary).get("uid", -1))
			if gu2 < 0 or seen.has(gu2):
				continue
			var gs2 = int((g2 as Dictionary).get("side", -1))
			if scope == "own" and gs2 != s:
				continue
			if scope == "enemy" and gs2 == s:
				continue
			seen[gu2] = true
			out.append(g2)
	return out


## 任意区域的装备按 uid 查找（装备区 / 部署区）。


static func _any_gear_by_uid(sim: Variant, gu: int) -> Dictionary:
	var g: Variant = sim._gear_by_uid(gu)
	if not g.is_empty():
		return g
	for bf in range(sim.deployed.size()):
		for g2 in (sim.deployed[bf] as Array):
			if int((g2 as Dictionary).get("uid", -1)) == gu:
				return g2
	return {}


## 让一件装备返回其控制者手牌（不触发摧毁）


static func _return_gear_to_hand(sim: Variant, gu: int) -> void:
	for side in range(2):
		var gs: Array = sim.gear[side]
		for i in range(gs.size()):
			if int((gs[i] as Dictionary)["uid"]) == gu:
				var g: Dictionary = gs[i]
				var owner = int(g["side"])
				var gcid_r = String(g["cid"])
				gs.remove_at(i)
				(sim.ps[owner]["hand"] as Array).append(gcid_r)
				sim.log_line("装备「%s」返回%s手牌" % [
					sim.card_name(gcid_r), sim.side_name(owner)], "good")
				sim._on_gear_leave_field(owner, gcid_r, gu)
				return
	# [部署] 装备可能位于战场部署区，也要能返回手牌。
	for bf in range(sim.deployed.size()):
		var ds: Array = sim.deployed[bf]
		for i in range(ds.size()):
			if int((ds[i] as Dictionary).get("uid", -1)) == gu:
				var dg: Dictionary = ds[i]
				var downer = int(dg.get("side", -1))
				var dgcid = String(dg.get("cid", ""))
				ds.remove_at(i)
				if downer >= 0:
					(sim.ps[downer]["hand"] as Array).append(dgcid)
					sim.log_line("装备「%s」返回%s手牌" % [
						sim.card_name(dgcid), sim.side_name(downer)], "good")
					sim._on_gear_leave_field(downer, dgcid, gu)
				return
	sim.log_line("  「紧急召回」：装备已不在场", "sys")


## 奇妙行囊：把一张友方正面朝下的 [待命] 卡牌收回手牌（不触发翻开/撤回费用返还）。


static func _return_facedown_to_hand(sim: Variant, s: int, idx: int) -> bool:
	var az: Array = sim.ambush[s]
	if idx < 0 or idx >= az.size():
		return false
	var cid = String(az[idx])
	az.remove_at(idx)
	for arr_v in [sim.ambush_loc[s], sim.ambush_turn[s], sim.ambush_paid[s]]:
		var arr: Array = arr_v
		if idx < arr.size():
			arr.remove_at(idx)
	(sim.ps[s]["hand"] as Array).append(cid)
	sim.log_line("  「奇妙行囊」：正面朝下的「%s」返回手牌" % sim.card_name(cid), "good")
	sim.sync_rune_counters(s)
	sim.changed.emit()
	return true


## 海兽钓钩：选择要摧毁的友方单位（人类）/ 自动选最弱（AI）。


static func _harpoon_open_choice(sim: Variant, s: int, gcid: String) -> void:
	var opts: Array = []
	var acts: Array = []
	for h_u in sim.units:
		if int(h_u["side"]) != s:
			continue
		opts.append("摧毁「%s」（%d[S]）" % [
			sim.card_name(String(h_u.get("cid", ""))), sim._eff_might(h_u)])
		acts.append({"type": "harpoon_victim", "uid": int(h_u["uid"]), "gcid": gcid})
	if opts.is_empty():
		sim.log_line("  「%s」：没有友方单位可摧毁 → 效果空放" % sim.card_name(gcid), "sys")
	elif sim._human_controls(s) and sim.ui_reactions and not sim._ai_decides(s):
		sim.pending_target = {"side": s, "kind": "choice", "cid": gcid,
			"src_uid": -1, "options": opts, "option_actions": acts,
			"title": "海兽钓钩：选择要摧毁的友方单位"}
	else:
		# AI / 无头：优先妖姬映像，其次战力最低。
		var victim: Dictionary = {}
		for h_u in sim.units:
			if int(h_u["side"]) != s:
				continue
			if bool(h_u.get("legend_mirror", false)):
				victim = h_u
				break
			if victim.is_empty() or sim._eff_might(h_u) < sim._eff_might(victim):
				victim = h_u
		if not victim.is_empty():
			sim._harpoon_after_victim(s, gcid, victim)


## 海兽钓钩：摧毁所选友方 → 翻顶 5 → 选一张「战力 ≤ 被摧毁单位+1」的单位免费打出。


static func _harpoon_after_victim(sim: Variant, s: int, gcid: String, victim: Dictionary) -> void:
	if victim.is_empty() or sim.unit_by_id(int(victim["uid"])).is_empty():
		return
	var h_m: Variant = sim._eff_might(victim)
	sim.log_line("  「%s」：摧毁友方「%s」（%d[S]）→ 翻顶 5 张" % [
		sim.card_name(gcid), sim.card_name(String(victim["cid"])), h_m], "bad")
	sim.kill_unit(victim)
	var h_deck: Array = sim.ps[s]["deck"]
	var h_top: Array = []
	for _hi in range(mini(5, h_deck.size())):
		h_top.append(String(h_deck[h_deck.size() - 1]))
		h_deck.remove_at(h_deck.size() - 1)
	var opts: Array = []
	var acts: Array = []
	for _hi2 in range(h_top.size()):
		var hcid = String(h_top[_hi2])
		var hc: Dictionary = sim.cards.get(hcid, {})
		if sim.primary_type(hc) != sim.CT_UNIT or int(hc.get("might", 0)) > h_m + 1:
			continue
		var others: Array = h_top.duplicate()
		others.erase(hcid)
		opts.append("放逐并免费打出「%s」（%d[S]）" % [
			sim.card_name(hcid), int(hc.get("might", 0))])
		acts.append({"type": "harpoon_play", "cid": hcid, "others": others})
	opts.append("不打出（全部回收）")
	acts.append({"type": "harpoon_skip", "cards": h_top})
	if sim._ai_decides(s) or not sim.ui_reactions:
		# AI / 无头：取符合条件里战力最高的一张。
		var best_cid = ""
		var best_m = -1
		for hcid2 in h_top:
			var hc2: Dictionary = sim.cards.get(String(hcid2), {})
			if sim.primary_type(hc2) != sim.CT_UNIT or int(hc2.get("might", 0)) > h_m + 1:
				continue
			if int(hc2.get("might", 0)) > best_m:
				best_m = int(hc2.get("might", 0))
				best_cid = String(hcid2)
		var others2: Array = h_top.duplicate()
		if best_cid != "":
			others2.erase(best_cid)
			sim._play_revealed_free(s, best_cid)
			sim.log_line("  「%s」：从翻顶 5 张中放逐并免费打出「%s」" % [
				sim.card_name(gcid), sim.card_name(best_cid)], "good")
		for o_c in others2:
			(sim.ps[s]["deck"] as Array).insert(0, String(o_c))
	else:
		sim.pending_target = {"side": s, "kind": "choice", "cid": gcid,
			"src_uid": -1, "options": opts, "option_actions": acts,
			"harpoon_cards": h_top,
			"title": "海兽钓钩：是否从翻顶 5 张中打出一张单位？"}


## 不朽凤凰：当你使用法术摧毁一名单位时，可支付 [1]+[C] 从废牌堆打出。


static func _offer_trash_phoenix(sim: Variant, s: int) -> void:
	if not sim.pending_target.is_empty():
		return
	var tr: Array = sim.ps[s]["trash"]
	var at = tr.rfind("ogn-037-298")
	if at < 0:
		return
	var tpk: Dictionary = sim.eff_of("ogn-037-298").get("trash_play_on_spell_kill", {})
	var cost = {"energy": int(tpk.get("energy", 1)),
		"power": int(tpk.get("power", 1)), "domain": "fury"}
	if not sim._cost_affordable(s, cost):
		return
	if sim._ai_decides(s):
		sim._phoenix_play(s)
		return
	sim.pending_target = {"side": s, "kind": "choice", "cid": "ogn-037-298",
		"src_uid": -1, "options": ["支付 [1]+[C] 从废牌堆打出不朽凤凰", "不打出"],
		"option_actions": [{"type": "phoenix_play"}, {"type": "skip"}],
		"title": "不朽凤凰：法术摧毁单位 → 是否从废牌堆打出？"}




static func _phoenix_play(sim: Variant, s: int) -> void:
	var tr: Array = sim.ps[s]["trash"]
	var at = tr.rfind("ogn-037-298")
	if at < 0:
		return
	var tpk2: Dictionary = sim.eff_of("ogn-037-298").get("trash_play_on_spell_kill", {})
	var cost = {"energy": int(tpk2.get("energy", 1)),
		"power": int(tpk2.get("power", 1)), "domain": "fury"}
	if not sim._cost_affordable(s, cost):
		sim.log_line("  「不朽凤凰」：费用不足 → 不打出", "sys")
		return
	tr.remove_at(at)
	sim._pay_single(s, cost)
	sim.sync_rune_counters(s)
	var c: Dictionary = sim.cards.get("ogn-037-298", {})
	var nuid: Variant = sim.uid_seq
	sim.uid_seq += 1
	var nu = {"uid": nuid, "cid": "ogn-037-298", "side": s,
		"col": sim._first_deploy_col(s), "row": sim.DEPLOY[s], "exhausted": true,
		"damage": 0, "buff_s": 0, "move_count": 0, "immune": false,
		"card": c, "empowered": 0}
	sim.units.append(nu)
	sim.place_unit(nu, sim.LOC_BASE)
	sim._apply_offhand_entry(s, nu)
	sim.recompute_control()
	sim.log_line("  「不朽凤凰」：支付 [1]+[C] → 从废牌堆打出到基地", "gold")
	sim.apply_on_play(s, c, nuid)


## 圣裁之刻：一名玩家保留 2 单位 / 2 装备 / 2 符文 / 2 手牌，其余回收进主牌堆底。
## 原型按确定规则替每名玩家挑选（单位取战力最高、手牌取估值最高），并在战报写明。


static func _sanctify_side(sim: Variant, sd: int) -> void:
	var rec = 0
	# 单位：保留战力最高的 2 名。
	var sdu: Array = []
	for u in sim.units:
		if int(u["side"]) == sd:
			sdu.append(u)
	sdu.sort_custom(func(a, b): return sim._eff_might(a) > sim._eff_might(b))
	for i in range(2, sdu.size()):
		var du: Dictionary = sdu[i]
		var dcid = String(du.get("cid", ""))
		sim.detach_gear_of(int(du["uid"]))
		sim.units.erase(du)
		if dcid != "":
			(sim.ps[sd]["deck"] as Array).insert(0, dcid)
			rec += 1
	# 装备：装备区 + 部署区，保留前 2 件。
	var sdg: Array = []
	for g in (sim.gear[sd] as Array):
		sdg.append({"g": g, "where": "gear", "bf": -1})
	for bf in range(sim.deployed.size()):
		for g2 in (sim.deployed[bf] as Array):
			if int((g2 as Dictionary).get("side", -1)) == sd:
				sdg.append({"g": g2, "where": "deployed", "bf": bf})
	for i in range(2, sdg.size()):
		var ent: Dictionary = sdg[i]
		var gg: Dictionary = ent["g"]
		var gcid = String(gg.get("cid", ""))
		if String(ent.get("where", "")) == "gear":
			(sim.gear[sd] as Array).erase(gg)
		else:
			(sim.deployed[int(ent.get("bf", 0))] as Array).erase(gg)
		if gcid != "":
			(sim.ps[sd]["deck"] as Array).insert(0, gcid)
			sim._on_gear_leave_field(sd, gcid, int(gg.get("uid", -1)))
			rec += 1
	# 符文：保留前 2 枚，其余回收进符文牌堆底。
	var sdr: Array = sim.ps[sd]["rune_field"]
	while sdr.size() > 2:
		var rr: Dictionary = sdr.pop_back()
		(sim.ps[sd]["rune_deck"] as Array).insert(0, rr)
	# 手牌：保留估值最高的 2 张，其余回收。
	var sdh: Array = sim.ps[sd]["hand"]
	var scored: Array = []
	for i in range(sdh.size()):
		scored.append({"i": i, "v": sim.ai_discard_value(sd, String(sdh[i]))})
	scored.sort_custom(func(a, b): return float(a["v"]) > float(b["v"]))
	var drop_idx: Array = []
	for j in range(2, scored.size()):
		drop_idx.append(int((scored[j] as Dictionary)["i"]))
	drop_idx.sort()
	drop_idx.reverse()
	for di in drop_idx:
		var hcid = String(sdh[di])
		sdh.remove_at(di)
		(sim.ps[sd]["deck"] as Array).insert(0, hcid)
		rec += 1
	if rec > 0:
		sim._on_cards_recycled(sd, rec)
	sim.log_line("  「圣裁之刻」：%s 保留 2 单位 / 2 装备 / 2 符文 / 2 手牌，其余 %d 张回收" % [
		sim.side_name(sd), rec], "good")
	sim.recompute_control()

## 据守时「看顶 N 张、选 1 张入手」的通用入口（奥恩只能选装备 / 艾翁只能选单位）。


static func _open_peek_pick_pending(sim: Variant, s: int, cid: String, spec: Dictionary) -> bool:
	var deck_p: Array = sim.ps[s]["deck"]
	var take_n = mini(int(spec.get("n", 3)), deck_p.size())
	if take_n <= 0:
		sim.log_line("「%s」：主牌堆为空 → 看顶为空" % sim.card_name(cid), "sys")
		return false
	var only_unit = bool(spec.get("only_unit", false))
	var only_gear = bool(spec.get("only_gear", false))
	var min_spell_e = int(spec.get("only_spell_min_energy", 0))
	var opts: Array = []
	var seen: Array = []
	for pi in range(deck_p.size() - take_n, deck_p.size()):
		var pc_id = String(deck_p[pi])
		seen.append(pc_id)
		if only_unit and not sim._is_unit_card(pc_id):
			continue
		if only_gear and sim.primary_type(sim.cards.get(pc_id, {})) != sim.CT_GEAR:
			continue
		if min_spell_e > 0:
			var pc_c: Dictionary = sim.cards.get(pc_id, {})
			if not sim._is_spell_card(pc_c) or int(pc_c.get("energy", 0)) < min_spell_e:
				continue
		opts.append(pc_id)
	# 即使一张都不符合条件也要弹：玩家要看到牌面，不符合的暗置，
	# 只保留「全部回收」出口（维护者 2026-12-03 奥恩反馈）。
	sim.pending_target = {"side": s, "kind": "peek_pick", "src_uid": -1,
		"cid": cid, "spell": false, "options": opts, "take": take_n,
		"seen": seen, "only_unit": only_unit, "only_gear": only_gear,
		"min_spell_e": min_spell_e,
		"animal_gain": bool(spec.get("animal_gain", false))}
	sim.log_line("%s「%s」：查看主牌堆顶 %d 张，展示 1 张符合条件的牌并抽取（本批符合 %d 张）" % [
		sim.side_name(s), sim.card_name(cid), take_n, opts.size()], "sys")
	return true


## 未来熔炉：从双方废牌堆选择最多 left 张回收到手牌。


static func _forge_open_pick(sim: Variant, s: int, left: int) -> void:
	if left <= 0:
		sim.log_line("  「未来熔炉」：回收选择完成", "good")
		return
	var opts: Array = []
	var acts: Array = []
	for fg_sd in [s, 1 - s]:
		for fg_c in (sim.ps[fg_sd]["trash"] as Array):
			opts.append("回收「%s」（%s 废牌堆）" % [
				sim.card_name(String(fg_c)), sim.side_name(fg_sd)])
			acts.append({"type": "forge_pick", "owner": fg_sd,
				"cid": String(fg_c), "left": left - 1})
	if opts.is_empty():
		sim.log_line("  「未来熔炉」：废牌堆已空 → 结束回收", "sys")
		return
	opts.append("完成选择")
	acts.append({"type": "skip"})
	sim.pending_target = {"side": s, "kind": "choice", "cid": "ogn-212-298",
		"src_uid": -1, "options": opts, "option_actions": acts,
		"title": "未来熔炉：还可回收 %d 张" % left}


## 奇妙行囊的候选：友方单位 / 友方装备（含部署装备）/ 友方正面朝下的卡牌。


static func _pouch_return_candidates(sim: Variant, s: int, self_gu: int) -> Array:
	var out: Array = []
	for u in sim.units:
		if int(u["side"]) == s and String(u.get("cid", "")) != "" \
				and not bool(u.get("is_token", false)):
			out.append({"kind": "unit", "uid": int(u["uid"]),
				"label": "单位「%s」%d[S]" % [sim.card_name(String(u["cid"])),
					sim._eff_might(u)]})
	for g in (sim.gear[s] as Array):
		if int((g as Dictionary).get("uid", -1)) != self_gu:
			out.append({"kind": "gear", "gu": int((g as Dictionary)["uid"]),
				"label": "装备「%s」" % sim.card_name(String((g as Dictionary)["cid"]))})
	for bf in range(sim.deployed.size()):
		for g2 in (sim.deployed[bf] as Array):
			if int((g2 as Dictionary).get("side", -1)) == s:
				out.append({"kind": "gear", "gu": int((g2 as Dictionary)["uid"]),
					"label": "部署装备「%s」" % sim.card_name(String(
						(g2 as Dictionary).get("cid", "")))})
	for i in range((sim.ambush[s] as Array).size()):
		out.append({"kind": "facedown", "idx": i,
			"label": "正面朝下的「%s」" % sim.card_name(String((sim.ambush[s] as Array)[i]))})
	return out

## 支付 N 点符能（回收任意色符文回符文牌库底；优先回收已横置的）


static func pay_power_any(sim: Variant, s: int, n: int) -> bool:
	if sim.available_power(s, "") < n:
		return false
	var field: Array = sim.ps[s]["rune_field"]
	# 符能池优先，池不足的部分再回收符文。
	var need: Variant = n - sim._consume_power_pool(s, n, "")
	var picked: Array = []
	for i in range(field.size()):
		if bool(field[i]["exhausted"]):
			picked.append(i)
	for i in range(field.size()):
		if not bool(field[i]["exhausted"]):
			picked.append(i)
	var drop: Array = picked.slice(0, need)
	drop.sort()
	drop.reverse()
	var bonus: Variant = sim._recycle_field_runes(s, field, drop)
	if bonus > 0:
		sim.log_line("  回收 %d 枚活跃符文 → 法力池 +%d（先横置再回收）" % [bonus, bonus], "sys")
	sim.stat_power_paid += n
	sim.stat_runes_recycled += drop.size()
	sim.power_spent_this_turn[s] = int(sim.power_spent_this_turn[s]) + n
	sim.sync_rune_counters(s)
	return true


## [百炼]：把你在装备区的一件武装装配到刚打出的单位上。
## 卡面「你可以选择」+ 可选已贴附的武装 → 人类必须自己决定是否装配、装哪件；
## AI / 无头路径仍自动选一件收益最高的武装。


static func _weaponmaster_attach(sim: Variant, s: int, uid: int) -> void:
	var wm_host: Variant = sim.unit_by_id(uid)
	if wm_host.is_empty() or int(wm_host["side"]) != s:
		return
	var cands: Variant = sim._weaponmaster_candidates(s, uid)
	if cands.is_empty():
		sim.log_line("  [百炼]：你控制中没有可装配的武装 → 跳过", "sys")
		return
	if sim._human_controls(s):
		sim.pending_weaponmaster.append({"side": s, "uid": uid})
		return
	var g: Variant = sim._weaponmaster_best_for_ai(cands, uid)
	if g.is_empty():
		sim.log_line("  [百炼]：没有值得装配的武装 → 跳过", "sys")
		return
	sim._weaponmaster_apply(s, uid, g)


## 百炼可选目标：带 [装配] 的己方武装（含已贴附在别的单位上的），
## 排除已经贴附在本次目标自己身上的（再装一次是空操作）。


static func _weaponmaster_candidates(sim: Variant, s: int, uid: int) -> Array:
	var out: Array = []
	for cand in (sim.gear[s] as Array):
		var g: Dictionary = cand
		if not bool(sim.gear_eff_of(g).get("equip", false)):
			continue
		if int(g.get("host_uid", -1)) == uid:
			continue
		out.append(g)
	return out


## AI / 无头：优先未贴附的武装，其次按装配增益挑收益最高的一件。
## 不要把战场单位身上的武装扒给基地里休眠的沙兵：那会直接削弱当前战斗，
## 只从「未贴附」或「同在基地」的装备里选；没有就跳过本次百炼。


static func _weaponmaster_best_for_ai(sim: Variant, cands: Array, host_uid: int = -1) -> Dictionary:
	var host: Variant = sim.unit_by_id(host_uid)
	var host_bf: Variant = sim.loc_bf(sim.loc_of(host)) if not host.is_empty() else -1
	var best: Dictionary = {}
	var best_score = -9999
	for cand in cands:
		var g: Dictionary = cand
		var e: Dictionary = sim.gear_eff_of(g)
		var score = int(e.get("equipped_might_plus", 0)) * 3 \
			+ int(e.get("equipped_assault", 0)) * 2 \
			+ int(e.get("equipped_bulwark", 0)) * 2 \
			+ int(e.get("equipped_might_plus_here", 0)) * 3
		var old_uid = int(g.get("host_uid", -1))
		if old_uid >= 0:
			var old_host: Variant = sim.unit_by_id(old_uid)
			var old_bf: Variant = sim.loc_bf(sim.loc_of(old_host)) if not old_host.is_empty() else -1
			# 新宿主在基地、旧宿主在战场 → 不拆战场装备。
			if host_bf < 0 and old_bf >= 0:
				continue
			# 从别的单位身上拿走会损失那边的加成 → 轻微扣分，能装空地/新装时优先。
			score -= 2
			if host_bf < 0:
				score -= 2
		if score > best_score:
			best_score = score
			best = g
	return best




static func _weaponmaster_apply(sim: Variant, s: int, uid: int, g: Dictionary) -> void:
	if g.is_empty():
		return
	sim.attach_gear(int(g["uid"]), uid)
	sim.log_line("  [百炼]：将「%s」装配到「%s」（装配费用减少 [A]）" % [
		sim.card_name(String(g["cid"])), sim.card_name(String((sim.unit_by_id(uid)).get("cid", "?")))], "good")


## 反制窗口是否真的开着（"closed" 是收尾残留下的占位字典，不算待决）。


static func _counter_window_open(sim: Variant) -> bool:
	# 闭环（closed）和开环（duel_open）都是真实响应窗。[百炼] 等可选确认
	# 必须在窗口关闭后再弹：旧实现把 closed 排除，导致奥恩/黄沙士兵的
	# [百炼] 提示在响应窗里抢先生成 pending_target → UI 的
	# _pending_chain_block() 冻结 AI 节拍 → 链永远停在「结算中」（2026-12-03 截图）。
	return not sim.pending_counter.is_empty()


## 人类侧百炼确认队列：每次只弹一项；目标/武装已失效则跳过。


static func _process_weaponmaster_queue(sim: Variant) -> void:
	while not sim.pending_weaponmaster.is_empty() \
			and sim.pending_target.is_empty() and sim.pending_discard.is_empty() \
			and sim.pending_peek.is_empty() and not sim._counter_window_open():
		var item: Dictionary = sim.pending_weaponmaster.pop_front()
		var s = int(item.get("side", -1))
		var uid = int(item.get("uid", -1))
		var u: Variant = sim.unit_by_id(uid)
		if u.is_empty() or int(u["side"]) != s:
			continue
		if not sim._human_controls(s):
			var ai_g: Variant = sim._weaponmaster_best_for_ai(sim._weaponmaster_candidates(s, uid), uid)
			if not ai_g.is_empty():
				sim._weaponmaster_apply(s, uid, ai_g)
			continue
		var cands: Variant = sim._weaponmaster_candidates(s, uid)
		if cands.is_empty():
			continue
		var opts: Array = []
		var acts: Array = []
		for cand in cands:
			var g: Dictionary = cand
			var where = ""
			var host: Variant = sim.unit_by_id(int(g.get("host_uid", -1)))
			if not host.is_empty():
				where = "（已贴附于「%s」）" % sim.unit_name(host)
			opts.append("「%s」%s" % [sim.card_name(String(g["cid"])), where])
			acts.append({"type": "weaponmaster_pick", "s": s, "uid": uid,
				"gear_uid": int(g["uid"])})
		opts.append("不装配")
		acts.append({"type": "weaponmaster_skip", "s": s, "uid": uid})
		sim.pending_target = {"side": s, "kind": "choice", "cid": "",
			"src_uid": -1, "options": opts, "option_actions": acts,
			"title": "百炼：是否为「%s」装配一件武装？" % sim.unit_name(u),
			"description": "可以选择已贴附在其他单位上的武装；也可以不装配。"}
		sim.log_line("%s：[百炼]「%s」可选择装配的武装 → 等待选择" % [
			sim.side_name(s), sim.unit_name(u)], "sys")
		sim.changed.emit()
		return


## SFD 芮尔：进攻时免费打出一件法力 ≤N 的装备并装配到自身


static func _try_attack_free_gear(sim: Variant, s: int, host: Dictionary, max_energy: int) -> void:
	var hand: Array = sim.ps[s]["hand"]
	var pick = -1
	var best_e = 999
	for i in range(hand.size()):
		var cid = String(hand[i])
		var c: Dictionary = sim.cards.get(cid, {})
		if sim.primary_type(c) != sim.CT_GEAR:
			continue
		if not bool(sim.eff_of(cid).get("equip", false)):
			continue
		var e = int(c.get("energy", 0))
		if e <= max_energy and e < best_e:
			best_e = e
			pick = i
	if pick < 0:
		sim.log_line("  「%s」进攻触发：手牌中没有法力 ≤%d 的装备 → 跳过" % [
			sim.card_name(String(host["cid"])), max_energy], "sys")
		return
	var cid = String(hand[pick])
	var c: Dictionary = sim.cards[cid]
	hand.remove_at(pick)
	var gu: Variant = sim.gear_uid_seq
	sim.gear_uid_seq += 1
	(sim.gear[s] as Array).append({
		"uid": gu, "cid": cid, "side": s, "host_uid": -1,
		"empowered": 0, "exhausted": false, "card": c,
	})
	sim._note_gear_played(s, c)
	sim.attach_gear(gu, int(host["uid"]))
	sim.log_line("  「%s」进攻触发：无视费用打出并装配「%s」" % [
		sim.card_name(String(host["cid"])), sim.card_name(cid)], "good")


## SFD 大力仙灵：付 [C] 把另一名友方单位移到同一战场


static func _move_ally_paid(sim: Variant, s: int, bf: int, exclude_uid: int, cost: int) -> void:
	if not sim.pay_power_any(s, cost):
		sim.log_line("  「大力仙灵」：没有可回收的符文支付 [C] → 不移动另一名友方", "sys")
		return
	# 搜魔人巡管 [精确]：对手把多名单位同时移动到巡管所在战场，
	# 第 2 名起每名多付 1 枚 [A]；付不起则该名不移动
	var mv_tax: Variant = sim.group_move_tax_due(s, bf, 2)
	if mv_tax > 0:
		if sim.pay_power_any(s, mv_tax):
			sim.log_line("  「搜魔人巡管」移动税：第 2 名单位额外支付 %d 枚 [A]" % mv_tax, "bad")
		else:
			sim.log_line("  「搜魔人巡管」移动税：付不起额外 [A] → 该单位不移动", "bad")
			return
	var pick: Dictionary = {}
	for u in sim.units:
		if int(u["side"]) != s or int(u["uid"]) == exclude_uid:
			continue
		if sim.bf_of(int(u["col"]), int(u["row"])) == bf:
			continue
		pick = u
		break
	if pick.is_empty():
		sim.log_line("  「大力仙灵」：没有其他友方单位可移动 → [C] 已支付", "sys")
		return
	# 必须走 place_unit：同步 u["loc"]，否则规则位置仍停在原处。
	sim._effect_move_to(pick, "bf%d" % bf)
	pick["exhausted"] = true
	sim.log_line("  「大力仙灵」支付 [C]：将「%s」移动到战场 %s 的 (%d,%d)" % [
		sim.card_name(String(pick["cid"])), sim.bf_label(bf),
		int(pick["col"]), sim.BF_ROW], "good")


## 战斗开始前：忠诚的猎犬可从别处移入正在防守的战场


static func _defender_reinforce(sim: Variant, bf: int, def: int) -> void:
	if int(sim.control[bf]) != def:
		return
	for u in sim.units:
		if int(u["side"]) != def:
			continue
		if not bool(sim.eff_of(String(u["cid"])).get("defend_move_to_bf", false)):
			continue
		if sim.bf_of(int(u["col"]), int(u["row"])) == bf:
			continue
		# 必须走 place_unit：同步 u["loc"]，否则规则位置仍停在原处。
		sim._effect_move_to(u, "bf%d" % bf)
		u["exhausted"] = true
		sim.log_line("  「%s」防守触发：移动到战场 %s（%d,%d）" % [
			sim.card_name(String(u["cid"])), sim.bf_label(bf), int(u["col"]), sim.BF_ROW], "good")
		return


## 战斗胜利触发（攻守双方都算「赢得战斗」：战斗结束后只剩你方单位）


static func _on_combat_win(sim: Variant, s: int, bf: int) -> void:
	# 传奇补充表：赢得战斗事件（虚空掠夺者获得经验等）
	sim.legend_trigger("win_combat", s, {"bf": bf, "overkill": sim.last_combat_overkill})
	# 幻梦之根（[部署] 装备）：当你在此处赢得一场战斗 → 抽 N 张
	var gwd: Variant = sim.deployed_gear_sum(s, bf, "on_win_bf_draw")
	if gwd > 0:
		sim.draw_cards(s, gwd)
		sim.log_line("  「幻梦之根」：在此处赢得战斗 → 抽 %d 张" % gwd, "good")
	# 荣耀行刑官（SFD 传奇）：当你赢得一场战斗时，抽 1 张
	if sim.legend_effect_for(s) == "legend_sfd_185_221" or String(sim.legend.get("id", "")) == "sfd-185-221":
		sim.draw_cards(s, 1)
		sim.stat_legend_draws += 1
		sim.stat_side[s]["legend_draws"] += 1
		sim.log_line("传奇「%s」生效：你赢得一场战斗 → 抽 1 张" % [
			String(sim.legend.get("name", "传奇"))], "good")
	# 腐化执法官等：赢得战斗时抽牌
	for u in sim.units_in_bf(s, bf):
		var n: Variant = int(sim.eff_of(String(u["cid"])).get("on_win_combat_draw", 0))
		if n > 0:
			sim.draw_cards(s, n)
			sim.log_line("  「%s」赢得战斗 → 抽 %d 张" % [sim.card_name(String(u["cid"])), n], "good")
		# 德莱文 · 血斧飞旋：赢得战斗 → 打出一个休眠「金币」
		var coin_n: Variant = int(sim.eff_of(String(u["cid"])).get("on_win_combat_coin", 0))
		if coin_n > 0:
			for _ci in range(coin_n):
				sim.deploy_coin(s, false)
			sim.log_line("  「%s」赢得战斗 → 打出 %d 个休眠「金币」" % [
				sim.card_name(String(u["cid"])), coin_n], "good")
		# UNL 视死如归：本回合赢得战斗 → 获得经验
		var xw = int(u.get("xp_on_win", 0))
		if xw > 0:
			sim.gain_xp(s, xw)
			u["xp_on_win"] = 0
			sim.log_line("  「%s」赢得战斗 → 获得 %d 经验" % [
				sim.card_name(String(u["cid"])), xw], "good")
	# 德莱文（英雄槽）：每回合首次赢得战斗 → 1 分
	var hero_s: Dictionary = sim.hero_for_side(s)
	if not hero_s.is_empty():
		var hid = String(hero_s.get("id", ""))
		var hero_here = false
		for u in sim.units_in_bf(s, bf):
			if String(u["cid"]) == hid:
				hero_here = true
				break
		if hero_here and bool(sim.eff_of(hid).get("hero_first_win_score", false)) \
				and not bool(sim.hero_win_scored[s]):
			sim.hero_win_scored[s] = true
			sim._grant_bonus_score(s, "德莱文·本回合首次赢得战斗")


## 把废牌堆里的一张单位打出到基地（无视费用）


static func _play_unit_from_trash_free(sim: Variant, s: int, cid: String) -> void:
	var trash: Array = sim.ps[s]["trash"]
	var at = trash.rfind(cid)
	if at >= 0:
		trash.remove_at(at)
	var c: Dictionary = sim.cards.get(cid, {})
	var new_uid: Variant = sim.uid_seq
	sim.uid_seq += 1
	sim.units.append({
		"uid": new_uid, "cid": cid, "side": s, "col": sim._first_deploy_col(s),
		"row": sim.DEPLOY[s], "exhausted": true, "damage": 0, "buff_s": 0,
		"move_count": 0, "immune": false, "card": c, "empowered": 0
	})
	sim._apply_offhand_entry(s, sim.units[sim.units.size() - 1])
	sim.log_line("%s 从废牌堆打出「%s」（无视费用）" % [sim.side_name(s), sim.card_name(cid)], "good")
	sim.legend_trigger("play_outside_hand", s, {"cid": cid})
	sim.apply_on_play(s, c, new_uid)


## 放逐一个单位（移出游戏，不进废牌堆）


static func _banish_unit(sim: Variant, t: Dictionary) -> void:
	var owner: Variant = sim.unit_owner(t)
	for ch in sim.units:
		if int(ch["uid"]) == int(t["uid"]):
			sim.units.erase(ch)
			break
	(sim.banished[owner] as Array).append(String(t["cid"]))
	sim.log_line("「%s」被放逐（移出游戏）" % sim.card_name(String(t["cid"])), "bad")


## 该单位当前是否无法被对手的法术/技能选为目标。
##   我流奥义！霞阵：本回合获得该状态（untargetable_turn）
##   阿卡丽：除非处于战斗中（所在战场有敌方单位），否则不可被指定


static func _untargetable_by_enemy(sim: Variant, u: Dictionary) -> bool:
	if int(u.get("untargetable_turn", 0)) > 0:
		return true
	var ue: Dictionary = sim.eff_of(String(u.get("cid", "")))
	# SFD 沙墟啸匪：敌方法术和技能无法将我选作目标
	if bool(ue.get("untargetable_by_enemy", false)):
		return true
	# UNL 易：[等级16] 后无法被敌方法术和技能选作目标。
	var uil = int(ue.get("untargetable_if_level", 0))
	if uil > 0 and sim.level_ok(int(u["side"]), uil):
		return true
	# UNL 野爪兽王：你此处战力低于我的单位无法被敌方法术或技能选作目标
	var ub_bf: Variant = sim.bf_of(int(u["col"]), int(u["row"]))
	if ub_bf >= 0:
		for ub_src in sim.units:
			if int(ub_src["side"]) != int(u["side"]) \
					or int(ub_src["uid"]) == int(u["uid"]):
				continue
			if sim.bf_of(int(ub_src["col"]), int(ub_src["row"])) != ub_bf:
				continue
			if bool(sim.eff_of(String(ub_src["cid"])).get("untargetable_weaker_here", false)) \
					and sim._eff_might(u) < sim._eff_might(ub_src):
				return true
	if not bool(ue.get("untargetable_unless_combat", false)):
		return false
	var bf: Variant = sim.bf_of(int(u["col"]), int(u["row"]))
	if bf < 0:
		return true
	for o in sim.units:
		if int(o["side"]) != int(u["side"]) \
				and sim.bf_of(int(o["col"]), int(o["row"])) == bf:
			return false
	return true




static func _spell_targets(sim: Variant, s: int, bf_only: bool, max_might: int, who: String = "any") -> Array:
	var out: Array = []
	for u in sim.units:
		if who == "enemy" and int(u["side"]) == s:
			continue
		if who == "own" and int(u["side"]) != s:
			continue
		if bf_only and sim.bf_of(int(u["col"]), int(u["row"])) == -1:
			continue
		if max_might > 0 and sim._eff_might(u) > max_might:
			continue
		# 对手视角：不可被指定的单位从候选中剔除
		if int(u["side"]) != s and sim._untargetable_by_enemy(u):
			continue
		out.append(u)
	return out


## 按领域筛选目标（VEN 常用：「对一名具有[ G ]特性的敌方单位」）


static func _spell_targets_domain(sim: Variant, s: int, bf_only: bool, domain: String, who: String = "any") -> Array:
	var out: Array = []
	for u in sim._spell_targets(s, bf_only, 0, who):
		var c: Dictionary = u.get("card", {})
		var doms: Array = c.get("domains", [])
		if domain in doms:
			out.append(u)
	return out


## 「这些单位总计战力不得高于 N」的分组筛选（不和箴言：任意数量但总战力 ≤5）


static func _pick_group_by_total_might(sim: Variant, s: int, domain: String, cap: int) -> Array:
	var out: Array = []
	var total = 0
	for u in sim._spell_targets_domain(s, false, domain, "enemy"):
		var m: Variant = sim._eff_might(u)
		if total + m > cap:
			continue
		total += m
		out.append(u)
	return out


## 结算 SPELLS 里的 op 列表。同一次施放可先挂起目标、再结算立即效果（如伤害后抽牌）。
## ==========================================================================
## RAD 全量补完：通用效果解释器
## 74 张新接入卡统一以 rad_ 前缀的 op 描述，选中目标后把 chosen_* 写回再递归，
## 因此「选目标 / 选模式 / 额外费用」全部复用同一套真实挑选浮层。
## ==========================================================================


static func _rad_aura_int(sim: Variant, s: int, key: String) -> int:
	var total = 0
	for u in sim.units:
		if int(u["side"]) == s:
			total += int((sim.eff_of(String(u["cid"])).get("aura", {}) as Dictionary).get(key, 0))
	for pc in (sim.rad_persistent[s] as Array):
		total += int((sim.RAD_EXT.ALL.get(String(pc), {}).get("aura", {}) as Dictionary).get(key, 0))
	return total




static func _rad_aura_has(sim: Variant, s: int, key: String) -> bool:
	return sim._rad_aura_int(s, key) > 0


## 持续触发统一派发：扫描己方在场单位 / 装备 / 持续法术的 hooks 表。
## ctx 可带 cid / uid / bf 等上下文，供具体 op 使用。


static func _rad_hook(sim: Variant, ev: String, s: int, ctx: Dictionary = {}) -> void:
	var pl: Array = sim.rad_persistent[s]
	var sources: Array = []
	for u in sim.units.duplicate():
		if int(u["side"]) == s:
			sources.append({"cid": String(u["cid"]), "uid": int(u["uid"])})
	# [部署] 装备同时存在 gear[s] 和 deployed[bf] 两份存储：gear[s] 这份不带
	# 战场信息，若参与判定会让「当你征服此处时」在别的战场误触发，同一张牌还会
	# 被算两次、第二个可选待决覆盖第一个（2026-12-08 战报：演出海报部署在 B，
	# 征服 A 也弹支付，征服 B 弹两次）。这里跳过 deployed，下面按战场补一次。
	for g in (sim.gear[s] as Array).duplicate():
		if bool((g as Dictionary).get("deployed", false)):
			continue
		sources.append({"cid": String((g as Dictionary)["cid"]),
			"uid": int((g as Dictionary)["uid"])})
	# 战场类事件只看「此处」的那件（演出海报：当你征服此处时…）；其余事件
	#（on_move / on_turn_end 等）对部署装备同样生效。
	var bf_scoped = ev in ["on_conquer", "on_conquer_uncontrolled", "on_hold", "on_attack_here"]
	var ctx_bf = int(ctx.get("bf", -1))
	for bf_d in range((sim.deployed as Array).size()):
		if bf_scoped and ctx_bf >= 0 and bf_d != ctx_bf:
			continue
		for gd in (sim.deployed[bf_d] as Array):
			if int((gd as Dictionary).get("side", -1)) == s:
				sources.append({"cid": String((gd as Dictionary)["cid"]),
					"uid": int((gd as Dictionary)["uid"])})
	# 废牌堆里也能触发的 hooks：细心的修复师「当你打出一张法力费用不低于[7]的
	# 卡牌时，你可以选择从你的废牌堆中以[C]的费用将我打出」——该能力在废牌堆时生效。
	if ev == "on_play_card_high":
		for tc in (sim.ps[s]["trash"] as Array):
			var tcid = String(tc)
			if sim.eff_of(tcid).get("hooks", {}).has(ev):
				sources.append({"cid": tcid, "uid": -1})
	for pc in pl.duplicate():
		sources.append({"cid": String(pc), "uid": -1})
	for src in sources:
		var scid = String(src["cid"])
		var h: Dictionary = sim.eff_of(scid).get("hooks", {})
		if not h.has(ev):
			continue
		for op in (h[ev] as Array):
			var o = (op as Dictionary).duplicate(true)
			for ck in ctx.keys():
				if not o.has(ck):
					o[ck] = ctx[ck]
			sim._apply_rad_op(s, scid, o, int(src["uid"]), false)




static func _rad_units(sim: Variant, s: int, scope: String, bf_only: bool) -> Array:
	var out: Array = []
	for u in sim.units:
		var mine = int(u["side"]) == s
		if scope == "own" and not mine:
			continue
		if scope == "enemy" and mine:
			continue
		# 沙墟啸匪 / 纳什男爵：敌方法术和技能无法将其选作目标。
		# 己方增益/指定仍允许（只按拥有者过滤，不按卡面绝对过滤）。
		if not mine and sim._untargetable_by_enemy(u):
			continue
		if bf_only and sim.bf_of(int(u["col"]), int(u["row"])) < 0:
			continue
		out.append(int(u["uid"]))
	return out


## UNL 远古巨龙：该方是否拥有「任意数量伤害都足以摧毁」的光环单位。


static func _any_damage_lethal(sim: Variant, s: int) -> bool:
	for u in sim.units:
		if int(u["side"]) == s \
				and bool(sim.eff_of(String(u["cid"])).get("any_damage_lethal", false)):
			return true
	return false


## 安蓓萨（[已强化]）：除非处于战斗中，否则无法受到伤害。
## 战斗中 = 所在战场有敌方单位（323.8 会开战）；在基地则肯定不在战斗中。


static func _outside_combat_immune(sim: Variant, u: Dictionary) -> bool:
	if u.is_empty() or not sim.is_empowered(u):
		return false
	if not bool(sim.kw_of(u).get("no_damage_outside_combat", false)):
		return false
	var b: Variant = sim.bf_of(int(u.get("col", -1)), int(u.get("row", -1)))
	if b < 0:
		return true
	return sim.units_in_bf(1 - int(u["side"]), b).is_empty()




static func _rad_hit(sim: Variant, t: Dictionary, n: int, cid: String) -> void:
	if t.is_empty() or n <= 0:
		return
	# 坚毅不倒：本回合内所有法术或技能的伤害被无效化。
	if sim.deny_spell_damage_turn == sim.turn:
		sim.log_line("  「坚毅不倒」：本回合法术/技能伤害被无效化 → 「%s」不受伤" % [
			sim.card_name(String(t.get("cid", "")))], "good")
		return
	if sim._outside_combat_immune(t):
		sim.log_line("  「%s」[已强化]：不在战斗中 → 不受伤害" % [
			sim.card_name(String(t.get("cid", "")))], "sys")
		return
	# 虚空之门：法术和技能对此处的单位造成的伤害 +1（每段伤害都 +1）。
	var hbf: Variant = sim.bf_of(int(t.get("col", -1)), int(t.get("row", -1)))
	if hbf >= 0 and sim.bf_id(hbf) == "ogn-296-298":
		n += 1
		# 每段伤害都 +1。多段技能（如比港追捕者两段各 1）容易看成「两个 1 叠给了同一单位」，
		# 这里显式记一行，战报里能区分是战场加成而不是重复结算。
		sim.log_line("  「虚空之门」：对此处的伤害 +1（本段 %d）" % n, "sys")
	# UNL 远古巨龙：己方造成的任意数量伤害足以摧毁敌方单位
	if sim._any_damage_lethal(1 - int(t["side"])):
		n = maxi(n, sim._eff_might(t))
	# 反击风暴：抵挡下一次受到的伤害
	if bool(t.get("prevent_next_d", false)):
		t["prevent_next_d"] = false
		sim.log_line("  「%s」抵挡了下一次受到的伤害" % sim.card_name(String(t["cid"])), "good")
		return
	t["damage"] = int(t.get("damage", 0)) + n
	sim.log_line("  「%s」对「%s」造成 %d 点伤害（承伤 %d/%d）" % [sim.card_name(cid),
		sim.card_name(String(t["cid"])), n, int(t["damage"]), sim._eff_might(t)], "bad")
	if sim._lethal_or_replacement(t):
		var ph_side = 1 - int(t.get("side", 0))
		sim.kill_unit(t)
		if sim.is_spell(cid) and sim.unit_by_id(int(t.get("uid", -1))).is_empty():
			sim._offer_trash_phoenix(ph_side)


## 本次伤害是否应当摧毁该单位：
##   · 常规：累计伤害 ≥ 当前战力；
##   · 帝国谕令：本回合内任意单位只要承受伤害就直接摧毁（未致命也摧毁）。


static func _lethal_or_replacement(sim: Variant, t: Dictionary) -> bool:
	# 诺克萨斯断头台：本回合内该单位再次受到伤害 → 直接摧毁（与伤害量无关）。
	if int(t.get("death_mark_turn", -1)) == sim.turn \
			and int(t.get("damage", 0)) > int(t.get("death_mark_damage", 0)):
		t.erase("death_mark_turn")
		t.erase("death_mark_damage")
		sim.log_line("  「诺克萨斯断头台」：「%s」本回合再次受到伤害 → 直接摧毁" % [
			sim.card_name(String(t.get("cid", "")))], "bad")
		return true
	var lethal = int(t.get("damage", 0)) >= sim._eff_might(t)
	if sim.damage_destroys_turn == sim.turn:
		if not lethal:
			# 「每当任意单位承受伤害时，直接将它摧毁」是触发式技能（383.1）：
			# 非致命伤害先把它放进结算链，等连锁结算后再摧毁（对手可响应）。
			if sim._decree_trigger_destroy(t):
				return false
			sim.log_line("  「帝国谕令」：本回合承受伤害 → 「%s」被直接摧毁" % [
				sim.card_name(String(t.get("cid", "")))], "bad")
		return true
	return lethal


## 帝国谕令：非致命伤害 → 把「摧毁该单位」作为触发式技能入链。
## 返回 true = 已改走结算链（调用方不要立刻 kill_unit）。


static func _decree_trigger_destroy(sim: Variant, t: Dictionary) -> bool:
	if sim.damage_destroys_turn != sim.turn or not sim._use_trigger_chain():
		return false
	var uid = int(t.get("uid", -1))
	if uid < 0 or sim.unit_by_id(uid).is_empty():
		return false
	if int(t.get("damage", 0)) >= sim._eff_might(t):
		return false   # 致命伤害走正常清理，不需要重复触发
	# 同一单位本场战斗只入链一次：多次受伤仍只摧毁一次。
	if sim._decree_trigger_uids.has(uid):
		return true
	sim._decree_trigger_uids.append(uid)
	var owner: Variant = sim.damage_destroys_side if sim.damage_destroys_side >= 0 else 0
	sim._place_trigger_items([{
		"owner": owner, "cid": "ogn-221-298", "kind": "decree_destroy",
		# victim_uid 给结算用；target_uid 只给链窗指向线（从法术卡画到目标）。
		"payload": {"victim_uid": uid, "target_uid": uid,
			"cid": String(t.get("cid", "")),
			"src_cid": sim.damage_destroys_src,
			"owner": owner},
	}])
	sim.log_line("  「帝国谕令」：承受伤害 → 「%s」的摧毁触发进入结算链" % [
		sim.card_name(String(t.get("cid", "")))], "sys")
	return true


## 进攻时分摊伤害（沃利贝尔）：按「优先击杀战力最低者、溢出继续分配」结算。
## 可在多名敌方单位之间分摊；无合法目标时记为伤害落空。


static func _attack_spread_damage(sim: Variant, s: int, bf: int, src: Dictionary, total: int) -> void:
	var left = total
	var cid = String(src.get("cid", ""))
	var targets: Variant = sim.units_in_bf(1 - s, bf)
	if targets.is_empty():
		sim.log_line("  「%s」进攻触发：此处没有敌方单位 → %d 点伤害落空" % [
			sim.card_name(cid), total], "sys")
		return
	sim.log_line("  「%s」进攻触发：对此处敌方单位分摊 %d 点伤害" % [sim.card_name(cid), total], "bad")
	while left > 0:
		var living: Variant = sim.units_in_bf(1 - s, bf)
		if living.is_empty():
			break
		living.sort_custom(func(a, b): return sim._eff_might(a) < sim._eff_might(b))
		var t: Dictionary = living[0]
		var need: int = maxi(1, sim._eff_might(t) - int(t.get("damage", 0)))
		var deal: int = mini(left, need)
		sim._rad_hit(t, deal, cid)
		left -= deal




static func _rad_pick(sim: Variant, s: int, cid: String, opts: Array, op: Dictionary, uid: int,
		pk: String, title: String, hint_txt: String = "") -> bool:
	if opts.is_empty() and not bool(op.get("_show_none", false)):
		sim.log_line("  「%s」：%s → 没有合法候选，效果空放" % [sim.card_name(cid), title], "sys")
		return false
	var o = op.duplicate(true)
	o["_cid"] = cid
	sim.pending_target = {"side": s, "kind": "rad_pick", "cid": cid, "src_uid": uid,
		"options": opts, "op": o, "pick_kind": pk, "title": title, "hint": hint_txt}
	sim.log_line("  「%s」：%s（%d 个候选，或点「放弃选择」）" % [
		sim.card_name(cid), title, opts.size()], "sys")
	return true




static func _rad_self(sim: Variant, uid: int) -> Dictionary:
	return sim.unit_by_id(uid)


## 挑选项被点选后的统一入口：写回 chosen_* 再递归，模式/额外费用则直接展开 ops。


static func _do_rad_pick(sim: Variant, s: int, idx: int, opts: Array, o: Dictionary, uid: int, pk: String) -> void:
	var cid = String(o.get("_cid", ""))
	var chosen: Variant = opts[idx]
	match pk:
		"unit", "gear":
			if typeof(chosen) == TYPE_INT and int(chosen) < 0:
				# 「最多 N 名单位」的可选语义：玩家主动停止 → 剩余伤害不再结算
				sim.log_line("  「%s」：停止造成剩余伤害（可选目标，已结束）" % sim.card_name(cid), "sys")
				return
			o["chosen_uid"] = int(chosen)
			if sim._use_trigger_chain() and bool(o.get("_chain", false)):
				sim._place_trigger_items([{"owner": s, "cid": cid, "kind": "rad_op",
					"payload": {"op": o.duplicate(true), "uid": uid}}])
			else:
				sim._apply_rad_op(s, cid, o, uid, false)
		"card":
			o["chosen_cid"] = String(chosen)
			if sim._use_trigger_chain() and bool(o.get("_chain", false)):
				var card_it = {"owner": s, "cid": cid, "kind": "rad_op",
					"payload": {"op": o.duplicate(true), "uid": uid}}
				# 链窗展示被拿走的牌（崔法利队长）：来源仍是队长，卡面换成所选单位/装备。
				if String(chosen) != "":
					card_it["display_cid"] = String(chosen)
				sim._place_trigger_items([card_it])
			else:
				sim._apply_rad_op(s, cid, o, uid, false)
		"bf":
			sim._rad_finish_bf(s, cid, o, uid, int(chosen))
		"mode", "mode2":
			var modes: Array = o.get("modes", [])
			var midx = int(chosen)
			if midx < 0 or midx >= modes.size():
				return
			var sub: Dictionary = (modes[midx] as Dictionary).duplicate(true)
			if bool(o.get("no_repeat", false)):
				var k = "%s_%d" % [cid, s]
				var used: Array = sim.rad_choice_used.get(k, [])
				used.append(midx)
				sim.rad_choice_used[k] = used
			for so in (sub.get("ops", []) as Array):
				sim._apply_rad_op(s, cid, so as Dictionary, uid, false)
			var remain = int(o.get("pick", 1)) - 1
			if remain > 0:
				var left: Array = []
				for mi in range(modes.size()):
					if mi != midx:
						left.append(mi)
				if not left.is_empty():
					var nx = o.duplicate(true)
					nx["pick"] = remain
					nx["modes"] = modes
					sim._rad_pick(s, cid, left, nx, uid, "mode2", "再选择一个效果")
		"text":
			sim._rad_finish_text(s, cid, o, uid, idx)


## 战场选择（[坚守] 光环等）。


static func _rad_finish_bf(sim: Variant, s: int, cid: String, o: Dictionary, uid: int, bf: int) -> void:
	var n = int(o.get("n", 2))
	for u in sim.units:
		if int(u["side"]) == s and sim.bf_of(int(u["col"]), int(u["row"])) == bf:
			u["defender_s"] = int(u.get("defender_s", 0)) + n
			sim.log_line("  「%s」：战场 %s 的「%s」本回合获得 [坚守%d]" % [sim.card_name(cid),
				"A" if bf == 0 else "B", sim.card_name(String(u["cid"])), n], "good")


## 文字选项结算：额外费用 / 可选效果 / 多选一。


static func _rad_finish_text(sim: Variant, s: int, cid: String, o: Dictionary, uid: int, idx: int) -> void:
	return sim.BATTLE_RAD_TEXT._rad_finish_text(sim, s, cid, o, uid, idx)
## 执行列表（模式/额外费用展开后共用）。


static func _rad_run_ops(sim: Variant, s: int, cid: String, ops: Array, uid: int) -> void:
	for x in ops:
		sim._apply_rad_op(s, cid, x as Dictionary, uid, false)




static func _apply_rad_op(sim: Variant, s: int, cid: String, op: Dictionary, uid: int, from_spell: bool) -> void:
	sim.EFFECT_RUNTIME.apply_rad_op(sim, s, cid, op, uid, from_spell)


## 强制额外费用：执行选定的友方单位代价，然后继续原法术的 then 效果。


static func _rad_extra_unit_cost(sim: Variant, s: int, cid: String, mode: String, uid: int,
		then_ops: Array, src_uid: int) -> void:
	var u: Variant = sim.unit_by_id(uid)
	if u.is_empty() or int(u["side"]) != s:
		sim.log_line("  「%s」：额外费用目标已离场 → 法术空放" % sim.card_name(cid), "sys")
		sim.changed.emit()
		return
	if mode == "exhaust_ally":
		u["exhausted"] = true
		sim.log_line("  「%s」：休眠「%s」作为额外费用" % [
			sim.card_name(cid), sim.card_name(String(u["cid"]))], "sys")
	elif mode == "bounce_ally":
		var bcid = String(u["cid"])
		sim.units.erase(u)
		(sim.ps[s]["hand"] as Array).append(bcid)
		sim.log_line("  「%s」：「%s」返回手牌作为额外费用" % [
			sim.card_name(cid), sim.card_name(bcid)], "sys")
	else:
		return
	sim._rad_run_ops(s, cid, then_ops, src_uid)
	sim.changed.emit()


## 「可以」类可选效果的统一实现：真实挑选浮层，选中后执行对应代价与收益。


static func _rad_optional(sim: Variant, s: int, cid: String, op: Dictionary, uid: int) -> void:
	var nm = String(op.get("op", ""))
	# 细心的修复师：不在废牌堆或付不起 [C] 时不弹「执行/放弃」，避免死选项。
	if nm == "rad_offer_trash_replay":
		var nk_cost = {"energy": 0, "power": 1,
			"domain": sim.domain_key_of(sim.cards.get(cid, {}))}
		if not (sim.ps[s]["trash"] as Array).has(cid) \
				or not sim._cost_affordable(s, nk_cost, false, false, true):
			sim.log_line("  「%s」：没有合法且付得起的废牌堆重播 → 跳过" % sim.card_name(cid), "sys")
			return
	# 2026-12-03：启发式 AI 的可选效果直接结算。旧路径依赖 UI 收口；
	# 触发链里挂起的 rad_pick 若没被 AI tick 及时处理，莫德凯撒的打出效果会丢。
	# 策略侧仍保留待决（训练/锚点需要真实决策点）。
	if sim._ai_decides(s) and not sim._policy_controls(s) \
			and (nm == "rad_optional_discard_destroy" or nm == "rad_optional_pay_token"
				or nm == "rad_offer_trash_replay"):
		var do_it = true
		if nm == "rad_optional_discard_destroy":
			do_it = not (sim.ps[s]["hand"] as Array).is_empty() \
				and (not sim._rad_units(s, "enemy", false).is_empty() \
				or not sim._all_gears_for_scope(s, "enemy").is_empty())
		elif nm == "rad_offer_trash_replay":
			var ao_cost = {"energy": 0, "power": 1,
				"domain": sim.domain_key_of(sim.cards.get(cid, {}))}
			do_it = (sim.ps[s]["trash"] as Array).has(cid) \
				and sim._cost_affordable(s, ao_cost, false, false, true)
		else:
			do_it = sim.available_energy(s) >= 1
		sim._rad_finish_text(s, cid, op, uid, 0 if do_it else 1)
		return
	var labels: Array = ["执行", "放弃选择"]
	var title = "是否执行可选效果？"
	match nm:
		"rad_extra_return_gear", "rad_extra_return_gear_discount":
			title = "让一件友方装备返回手牌作为额外费用？"
		"rad_extra_destroy_ally":
			title = "摧毁一名友方单位作为额外费用？"
		"rad_optional_pay_token":
			title = "支付 [1] 打出一名 1[S] 随从？"
		"rad_optional_discard_destroy":
			title = "弃一张手牌以摧毁一个单位或装备？"
		"rad_optional_move_ally_here":
			title = "将一名友方单位移动到此处？"
		"rad_destroy_here_optional":
			title = "摧毁此处的一个单位或装备？"
		"rad_offer_gear_return":
			title = "支付 [1] 让被摧毁的装备返回手牌？"
		"rad_offer_trash_replay":
			title = "从废牌堆以 [C] 费用打出我？"
	sim._rad_pick(s, cid, labels, op, uid, "text", title)




static func _rad_odd_ask_target(sim: Variant, s: int, cid: String) -> void:
	var us: Array = sim._rad_units(s, "enemy", false)
	var gs: Array = sim._all_gears_for_scope(s, "enemy")
	if us.is_empty() and gs.is_empty():
		sim.log_line("  「%s」：没有可摧毁的敌方单位/装备" % sim.card_name(cid), "sys")
		return
	if not us.is_empty() and not gs.is_empty():
		sim._rad_pick(s, cid, [0, 1], {"op": "rad_odd_mode"}, -1, "text",
			"选择要摧毁单位还是装备")
	elif not us.is_empty():
		sim._rad_pick(s, cid, us, {"op": "rad_odd_unit"}, -1, "unit",
			"选择要摧毁的敌方单位")
	else:
		var gu: Array = []
		for g_o in gs:
			gu.append(int((g_o as Dictionary).get("uid", -1)))
		sim._rad_pick(s, cid, gu, {"op": "rad_odd_gear"}, -1, "gear",
			"选择要摧毁的敌方装备")


## 记录「数据里声明了但引擎没处理」的 op。
## 运行时只记账 + 日志，不中断对局；由 tests/verify_effect_schema.gd 静态审计兜底。


static func _note_unknown_op(sim: Variant, cid: String, op_name: String, where: String) -> void:
	sim.EFFECT_RUNTIME.note_unknown_op(sim, cid, op_name, where)




static func _apply_spell(sim: Variant, s: int, cid: String, override_ops: Array = [],
		src_gear_uid: int = -1) -> void:
	sim.EFFECT_RUNTIME.apply_spell(sim, s, cid, override_ops, src_gear_uid)


# ---------- OGN 收尾法术：暴怒冲动 / 飓风席卷 / 驭风而行 ----------

## 暴怒冲动：展示对手牌库顶，然后当作自己的牌无视费用打出。
## 2 人局只有一名对手、只展示一张，因此「从中选择」无分支；多人局才需要挑选 UI。


static func _opponent_top_free_play(sim: Variant, s: int, spell_cid: String) -> void:
	var foe = 1 - s
	var fdeck: Array = sim.ps[foe]["deck"]
	if fdeck.is_empty():
		sim.log_line("「%s」：对手牌库为空 → 无牌可展示" % sim.card_name(spell_cid), "sys")
		return
	var pcid = String(fdeck.pop_back())
	sim.log_line("%s「%s」：%s 展示牌库顶「%s」" % [
		sim.side_name(s), sim.card_name(spell_cid), sim.side_name(foe), sim.card_name(pcid)], "gold")
	# FAQ 87（暴怒冲动勘误）：先把牌放逐，然后当作自己的牌打出；若打出失败，
	# 牌留在放逐区（不再直接进废牌堆/丢失）。
	sim.to_banish(s, pcid, "「%s」放逐后打出" % sim.card_name(spell_cid))
	if not sim._play_banished_free(s, pcid):
		sim.log_line("  「%s」：展示牌无法打出 → 保持在放逐区" % sim.card_name(pcid), "sys")


## 从放逐区免费打出一张牌；成功时移出放逐区，失败则保持放逐（FAQ 87）。
## owner_side：原所属者（FAQ 17 Phase 3）。默认 -1 = 与打出者相同，保持旧行为。


static func _play_banished_free(sim: Variant, s: int, cid: String, owner_side: int = -1) -> bool:
	var c: Dictionary = sim.cards.get(cid, {})
	if c.is_empty():
		return false
	var ptype: Variant = sim.primary_type(c)
	if ptype != sim.CT_UNIT and ptype != sim.CT_GEAR and ptype != sim.CT_SPELL:
		return false
	var ba: Array = sim.banished[s]
	var at = ba.rfind(cid)
	if at < 0:
		return false
	ba.remove_at(at)
	sim._play_revealed_free(s, cid, owner_side)
	return true


## 把一张展示出来的牌当作施法者自己的牌免费打出（单位进场休眠 / 法术直接结算）。
## owner_side：原所属者（FAQ 17 Phase 3）。默认 -1 = 与打出者相同，保持旧行为。


static func _play_revealed_free(sim: Variant, s: int, cid: String, owner_side: int = -1) -> void:
	var c: Dictionary = sim.cards.get(cid, {})
	if c.is_empty():
		return
	var ptype: Variant = sim.primary_type(c)
	if ptype == sim.CT_UNIT:
		var new_uid: Variant = sim.uid_seq
		sim.uid_seq += 1
		sim.units.append({
			"uid": new_uid, "cid": cid, "side": s, "col": sim._first_deploy_col(s),
			"row": sim.DEPLOY[s], "exhausted": true, "damage": 0, "buff_s": 0,
			"move_count": 0, "immune": false, "card": c, "empowered": 0,
			"owner": (owner_side if owner_side >= 0 else s),
		})
		sim._apply_offhand_entry(s, sim.units[sim.units.size() - 1])
		sim.log_line("%s 将展示的「%s」当作自己的单位免费打出（无视费用）" % [
			sim.side_name(s), sim.card_name(cid)], "good")
		sim.legend_trigger("play_outside_hand", s, {"cid": cid})
		sim.apply_on_play(s, c, new_uid)
		sim.recompute_control()
	elif ptype == sim.CT_SPELL:
		sim._trash_add(s, cid)
		sim.log_line("%s 将展示的「%s」当作自己的法术免费打出（无视费用）" % [
			sim.side_name(s), sim.card_name(cid)], "good")
		sim._apply_spell(s, cid)
	elif ptype == sim.CT_GEAR:
		sim.log_line("%s 将展示的「%s」当作自己的装备免费打出（无视费用）" % [
			sim.side_name(s), sim.card_name(cid)], "good")
		# 走统一的装备进场路径：手搓装备对象会漏掉 [部署] 的战场落点与
		# [装配]/[灵便] 的结算，装备就停在装备区（基地）不再进战场。
		sim._enter_gear(s, cid, c, sim.eff_of(cid), {"energy": 0, "power": 0})
	else:
		(sim.ps[s]["trash"] as Array).append(cid)
		sim.log_line("「%s」不是可打出的牌 → 放入废牌堆" % sim.card_name(cid), "sys")


## 「展示并减费打出」（虚空猛冲）：支付减费后的费用，把展示的牌打出；付不起返回 false。


static func _play_revealed_paid(sim: Variant, s: int, cid: String, discount: int) -> bool:
	var c: Dictionary = sim.cards.get(cid, {})
	if c.is_empty():
		return false
	var ptype: Variant = sim.primary_type(c)
	if ptype != sim.CT_UNIT and ptype != sim.CT_GEAR and ptype != sim.CT_SPELL:
		return false
	var cost = {"energy": maxi(0, int(c.get("energy", 0)) - discount),
		"power": int(c.get("power", 0)),
		"domain": String(c.get("power_domain", ""))}
	if not sim._cost_affordable(s, cost):
		return false
	sim._pay_single(s, cost)
	if ptype == sim.CT_UNIT:
		var new_uid: Variant = sim.uid_seq
		sim.uid_seq += 1
		sim.units.append({
			"uid": new_uid, "cid": cid, "side": s, "col": sim._first_deploy_col(s),
			"row": sim.DEPLOY[s], "exhausted": true, "damage": 0, "buff_s": 0,
			"move_count": 0, "immune": false, "card": c, "empowered": 0
		})
		sim._apply_offhand_entry(s, sim.units[sim.units.size() - 1])
		sim.log_line("%s 减费打出展示的「%s」（法力 -%d）" % [
			sim.side_name(s), sim.card_name(cid), discount], "good")
		sim.legend_trigger("play_outside_hand", s, {"cid": cid})
		sim.apply_on_play(s, c, new_uid)
		sim.recompute_control()
	elif ptype == sim.CT_GEAR:
		sim.log_line("%s 减费打出展示的装备「%s」（法力 -%d）" % [
			sim.side_name(s), sim.card_name(cid), discount], "good")
		# 同 _play_revealed_free：统一走 _enter_gear，[部署] 才会去选战场。
		sim._enter_gear(s, cid, c, sim.eff_of(cid), cost)
	else:
		sim._trash_add(s, cid)
		sim.log_line("%s 减费打出展示的法术「%s」（法力 -%d）" % [
			sim.side_name(s), sim.card_name(cid), discount], "good")
		sim._apply_spell(s, cid)
	return true


## 兰博：从废牌堆打出一名「机械」单位，法力费用减去被回收单位的战力（最低 0），
## 仍需支付符能。打出到基地，按正常进场结算 on_play。


static func _play_trash_unit_reduced(sim: Variant, s: int, cid: String, discount: int) -> bool:
	var c: Dictionary = sim.cards.get(cid, {})
	if c.is_empty() or sim.primary_type(c) != sim.CT_UNIT:
		return false
	var cost = {"energy": maxi(0, int(c.get("energy", 0)) - discount),
		"power": int(c.get("power", 0)),
		"domain": String(c.get("power_domain", ""))}
	if not sim._cost_affordable(s, cost):
		sim.log_line("  「兰博」：支付减费后的费用失败 → 不打出「%s」" % sim.card_name(cid), "sys")
		return false
	var tr: Array = sim.ps[s]["trash"]
	var at = tr.rfind(cid)
	if at < 0:
		return false
	sim._pay_single(s, cost)
	sim.sync_rune_counters(s)
	tr.remove_at(at)
	var nuid: Variant = sim.uid_seq
	sim.uid_seq += 1
	sim.units.append({"uid": nuid, "cid": cid, "side": s,
		"col": sim._first_deploy_col(s), "row": sim.DEPLOY[s], "exhausted": true,
		"damage": 0, "buff_s": 0, "move_count": 0, "immune": false,
		"card": c, "empowered": 0})
	sim.place_unit(sim.units[sim.units.size() - 1], sim.LOC_BASE)
	sim._apply_offhand_entry(s, sim.units[sim.units.size() - 1])
	sim.recompute_control()
	sim.log_line("  「兰博」：从废牌堆打出「%s」（法力费用 -%d）" % [sim.card_name(cid), discount], "good")
	sim.apply_on_play(s, c, nuid)
	return true


## 光明未来：每名玩家看顶 5、放逐 1、回收其余；随后从下一名玩家开始免费打出。


static func _start_promising_future(sim: Variant, s: int, cid: String) -> void:
	sim.promise_future = {"caster": s, "cid": cid, "n": 5,
		"look_order": [s, 1 - s], "look_i": 0,
		"banished": {"0": "", "1": ""}}
	sim._promise_look_advance()




static func _promise_look_advance(sim: Variant) -> void:
	if sim.promise_future.is_empty():
		return
	while int(sim.promise_future.get("look_i", 0)) < 2:
		var who: Variant = int((sim.promise_future["look_order"] as Array)[int(sim.promise_future["look_i"])])
		var deck: Array = sim.ps[who]["deck"]
		if deck.is_empty():
			sim.promise_future["look_i"] = int(sim.promise_future["look_i"]) + 1
			continue
		var n: Variant = mini(int(sim.promise_future.get("n", 5)), deck.size())
		var opts: Array = []
		for i in range(n):
			opts.append(String(deck[deck.size() - 1 - i]))
		if sim._human_controls(who) and sim.ui_reactions:
			var labels: Array = []
			var acts: Array = []
			for cid_v in opts:
				labels.append("放逐「%s」，其余 %d 张回收" % [
					sim.card_name(String(cid_v)), n - 1])
				acts.append({"type": "promise_banish", "side": who,
					"card": String(cid_v)})
			sim.pending_target = {"side": who, "kind": "choice",
				"cid": String(sim.promise_future.get("cid", "")),
				"options": labels, "option_actions": acts,
				"title": "光明未来 · %s 看顶 %d 张并放逐 1 张" % [
					sim.side_name(who), n],
				"description": "查看主牌堆顶 %d 张：放逐其中 1 张，其余回收到牌堆底。随后从下一名玩家开始，各自免费打出被放逐的牌。" % n}
			sim.log_line("%s「光明未来」：%s 查看牌库顶 %d 张，选择放逐 1 张" % [
				sim.side_name(int(sim.promise_future["caster"])), sim.side_name(who), n], "sys")
			return
		# AI / 无头：放逐价值最高的一张（免费打出的收益最大）。
		var best = String(opts[0])
		var best_v = -1e9
		for cid_v2 in opts:
			var v2: Variant = sim.ai_discard_value(who, String(cid_v2))
			if v2 > best_v:
				best_v = v2
				best = String(cid_v2)
		sim._promise_banish_apply(who, best)
		# 递归里已经推进到下一名玩家 / 已放入打出链，外层不再继续。
		return
	# 两边都看完了 → 从下一名玩家开始，把放逐的牌逐张上链打出。
	var items: Array = []
	var caster: Variant = int(sim.promise_future.get("caster", 0))
	var pf_cid: Variant = String(sim.promise_future.get("cid", ""))
	# 结算链后入先出：把「下一名玩家」排在后面入链，才会先打出。
	var pf_prio = 0
	for who2 in [caster, 1 - caster]:
		var bc: Variant = String((sim.promise_future["banished"] as Dictionary).get(str(who2), ""))
		pf_prio += 1
		if bc == "":
			continue
		items.append({"owner": int(who2), "cid": pf_cid, "promise_prio": pf_prio,
			"kind": "promise_play", "payload": {"side": int(who2), "card": bc}})
	sim.promise_future = {}
	if items.is_empty():
		sim.log_line("「%s」：双方都没有被放逐的牌" % sim.card_name(pf_cid), "sys")
		return
	sim.log_line("「%s」：从下一名玩家开始，免费打出本次放逐的牌" % sim.card_name(pf_cid), "sys")
	sim._place_trigger_items(items)


## 执行一次「看顶 N → 放逐 1 → 其余回收」。


static func _promise_banish_apply(sim: Variant, s: int, banished_cid: String) -> void:
	if sim.promise_future.is_empty():
		return
	var deck: Array = sim.ps[s]["deck"]
	var n: Variant = mini(int(sim.promise_future.get("n", 5)), deck.size())
	var top: Array = []
	for i in range(n):
		top.append(String(deck[deck.size() - 1 - i]))
	if not top.has(banished_cid):
		sim.log_line("  「光明未来」：所选牌不在牌库顶 %d 张内 → 不改动" % n, "sys")
		sim.promise_future["look_i"] = int(sim.promise_future["look_i"]) + 1
		sim._promise_look_advance()
		return
	for _i in range(n):
		deck.pop_back()
	var placed = false
	var recycled = 0
	var pf_ban: Dictionary = sim.promise_future["banished"]
	for cid_v in top:
		if not placed and String(cid_v) == banished_cid:
			placed = true
			sim.to_banish(s, String(cid_v), "「光明未来」放逐")
			pf_ban[str(s)] = String(cid_v)
			continue
		deck.insert(0, String(cid_v))
		recycled += 1
	sim._on_cards_recycled(s, recycled)
	sim.log_line("  %s：放逐「%s」，其余 %d 张回收到牌堆底" % [
		sim.side_name(s), sim.card_name(banished_cid), recycled], "good")
	sim.promise_future["look_i"] = int(sim.promise_future["look_i"]) + 1
	sim._promise_look_advance()


## 飓风席卷：按「下一名玩家 → 施法者」的顺序逐人选择。
## AI 无法在玩家回合交互，若施法者是 AI（玩家先选）则两侧都由 AI 代选。


static func _start_bounce_each(sim: Variant, cast_side: int, cid: String) -> void:
	var order: Array = [1 - cast_side, cast_side]
	var auto_all: Variant = sim._ai_side_of(cast_side)
	sim._bounce_each_advance(cast_side, cid, order, 0, auto_all)




static func _bounce_each_advance(sim: Variant, cast_side: int, cid: String, order: Array, step: int,
		auto_all: bool = false) -> void:
	while step < order.size():
		var who = int(order[step])
		var do_auto: Variant = auto_all or sim._ai_side_of(who)
		if do_auto:
			var pick: Variant = sim._ai_bounce_pick(who)
			if pick.is_empty():
				sim.log_line("%s 选择不让单位返回手牌" % sim.side_name(who), "sys")
			else:
				sim._do_target(who, "bounce", -1, int(pick["uid"]),
					{"spell": true, "src_cid": cid})
			step += 1
			continue
		sim.pending_target = {"side": who, "kind": "bounce_choice", "cid": cid,
			"spell": true, "cast_side": cast_side, "order": order, "step": step}
		sim.log_line("%s「%s」：%s 选择一名单位返回其所属手牌（或取消放弃）" % [
			sim.side_name(cast_side), sim.card_name(cid), sim.side_name(who)], "sys")
		return


## AI 为自己选弹回目标：优先弹走对方最强战场单位；没有对方单位就放弃。


static func _ai_bounce_pick(sim: Variant, who: int) -> Dictionary:
	var best: Dictionary = {}
	for u in sim.units:
		if int(u["side"]) == who:
			continue
		if sim.bf_of(int(u["col"]), int(u["row"])) == -1:
			continue
		if best.is_empty() or sim._eff_might(u) > sim._eff_might(best):
			best = u
	return best


## 法术/效果移动的第二段：把第一段选中的单位移动到指定落点。
##   · 默认（驭风而行）：移动后变为活跃；
##   · enemy_move（魅惑妖术）：允许移动敌方单位；只移动位置，不横置该单位。


static func resolve_move_dest(sim: Variant, s: int, c: int, r: int) -> bool:
	if sim.pending_target.is_empty() or int(sim.pending_target.get("side", -1)) != s \
			or String(sim.pending_target.get("kind", "")) != "move_dest":
		return false
	var uid: Variant = int(sim.pending_target["src_uid"])
	var src_cid: Variant = String(sim.pending_target.get("cid", ""))
	var enemy_move: Variant = bool(sim.pending_target.get("enemy_move", false))
	# 驭风而行移动后变活跃；隼舞等只移动、不改活跃状态。
	var ready_after: Variant = bool(sim.pending_target.get("ready_after", true))
	var u: Variant = sim.unit_by_id(uid)
	if u.is_empty() or (enemy_move and int(u["side"]) == s) \
			or (not enemy_move and int(u["side"]) != s):
		sim.pending_target = {}
		sim.changed.emit()
		return false
	# 落点按「位置」判定，而不是按代表格坐标：点击基地里任意一格、或
# 隔壁战场上任意一格都应等价于选那个落点（2026-12-04 维护者：对面进攻时
# 用驭风而行点隔壁战场没反应，点基地一下就好——旧实现只认代表格）。
	var dest_bf: Variant = sim.bf_of(c, r)
	var dest_loc: Variant = sim.LOC_BASE if dest_bf < 0 else ("bf%d" % dest_bf)
	var valid = false
	for t in sim.effect_move_cells(uid):
		var tloc = String((t as Dictionary).get("loc", ""))
		if tloc == "":
			var tbf: Variant = sim.bf_of(int(t["c"]), int(t["r"]))
			tloc = sim.LOC_BASE if tbf < 0 else ("bf%d" % tbf)
		if tloc == dest_loc:
			valid = true
			break
	if not valid:
		return false
	sim.pending_target = {}
	if enemy_move:
		# 强制移动敌方单位：不走「己方回合」的 move_unit_loc（它要求 mover == 当前
		# 行动方），只做位置移动 + 横置，落点由施法者选。
		var moved_e: Variant = sim._forced_move_unit(u, c, r)
		if not moved_e:
			sim.log_line("「%s」：移动失败（落点非法）" % sim.card_name(src_cid), "sys")
		if not sim.pending_spell.is_empty() and String(sim.pending_spell.get("cid", "")) == src_cid:
			sim._finish_spell(s, src_cid)
		sim._chain_tick()
		sim.changed.emit()
		return moved_e
	# 驭风而行：法术移动不受「已横置」限制，也不受标准移动的 [游走] 限制
	# （355.4.a），因此这里走 force 版移动：落点合法性已用 effect_move_cells 校验。
	var was_exhausted = bool(u["exhausted"])
	if ready_after:
		u["exhausted"] = false
	# 非当前行动方也能用 [迅捷]/[反应] 施放本法术（例如对手回合响应战斗）：
	# move_unit_loc 默认要求 mover == 当前行动方，这里临时切到单位所属方，
	# 让移动/进入战斗的触发按正确的“进攻方”结算，返回前再恢复。
	var prev_side: Variant = sim.side
	var swap_side = int(u["side"]) != sim.side
	if swap_side:
		sim.side = int(u["side"])
	var moved: Variant = sim.move_unit_loc(uid, dest_loc, true)
	if swap_side:
		sim.side = prev_side
	if moved:
		if ready_after:
			u["exhausted"] = false
			sim.log_line("「%s」：移动后变为活跃状态" % sim.card_name(String(u["cid"])), "good")
		else:
			u["exhausted"] = was_exhausted
	else:
		u["exhausted"] = was_exhausted
		sim.log_line("「%s」：移动失败（落点非法）" % sim.card_name(src_cid), "sys")
	if not sim.pending_spell.is_empty() and String(sim.pending_spell.get("cid", "")) == src_cid:
		sim._finish_spell(s, src_cid)
	sim._chain_tick()
	sim.changed.emit()
	return moved


# ---------- 卡牌效果（on-play / 战斗加成） ----------

## 单次 plan_action 内的有效战力缓存。
## _eff_might 会遍历全场光环/装备/关键词（19 次/决策），是启发式 AI 的第一热点；
## 决策期间局面不变（buff 试算会临时改 buff_s，已计入 key），可以安全复用。
## 只在 plan_action 的入口打开、出口关闭，平时不缓存，避免跨回合脏读。


static func _apply_aura_key(sim: Variant) -> Array:
	return sim.BATTLE_CARD_EFFECTS._apply_aura_key(sim)
## 有效战力：默认取卡面 might；对决中若被 [强攻N] 等加成写入 eff_might 则取之。


static func _eff_might(sim: Variant, u: Dictionary) -> int:
	return sim.BATTLE_CARD_EFFECTS._eff_might(sim, u)


static func _verify_might_cached(sim: Variant, u: Dictionary, cached: int) -> void:
	return sim.BATTLE_CARD_EFFECTS._verify_might_cached(sim, u, cached)
## 某方光环 + 装备战力加成的汇总（决策期间不变，缓存；平时现算）。


static func _plan_aura_data(sim: Variant, s: int) -> Dictionary:
	return sim.BATTLE_CARD_EFFECTS._plan_aura_data(sim, s)


static func _plan_gear_of(sim: Variant, uid: int) -> Array:
	return sim.BATTLE_CARD_EFFECTS._plan_gear_of(sim, uid)
## 「强力」判定（战力 ≥5）。条件关键词（菲奥娜：强力时获得 [法盾]/[坚守]）在
## _eff_might / spell_shield_cost 内部回调本函数，用重入标记避免无限递归。


static func _unit_is_mighty(sim: Variant, u: Dictionary) -> bool:
	return sim.BATTLE_CARD_EFFECTS._unit_is_mighty(sim, u)
## 单位卡面基础战力（不含增益/光环）。指示物与还原后的临时单位可能是 `card: {}`，
## 甚至没有 card 键；统一回退 0，避免 AI 评分/落点选择直接崩。


static func _base_card_might(sim: Variant, u: Dictionary) -> int:
	return sim.BATTLE_CARD_EFFECTS._base_card_might(sim, u)
## 该卡的减力效果能把目标战力压到多低：卡面写着「不得低于1[S]」才夹在 1，
## 其余（UNL/SFD/VEN…）可降到 0 甚至负数。OGN 的减力牌普遍带这句旧措辞，
## 所以表现为「OGN 最低 1、其他系列可负」；以卡面原文为准而非按系列硬编码。
## 负数战力在战斗中按 0 计，加战力时从负值起算（官方 FAQ 133-136 / 维护者 2026-11-25）。


static func _power_floor_of(sim: Variant, cid: String) -> int:
	return sim.BATTLE_CARD_EFFECTS._power_floor_of(sim, cid)


static func _eff_might_uncached(sim: Variant, u: Dictionary) -> int:
	return sim.BATTLE_CARD_EFFECTS._eff_might_uncached(sim, u)
## 某方装备提供的光环战力加成（[已强化] 后可提升）


static func gear_aura_might(sim: Variant, s: int) -> int:
	return sim.BATTLE_CARD_EFFECTS.gear_aura_might(sim, s)
## 某方装备区里某条效果字段的数值合计（布尔 true 记 1）。
## 用于「装备给单位/战斗加光环」的被动卡（远见面具等）：这些字段写在装备上，
## 不能只按单位自身 eff 读取，否则装备永远不生效。


static func gear_eff_sum(sim: Variant, s: int, key: String) -> int:
	return sim.BATTLE_CARD_EFFECTS.gear_eff_sum(sim, s, key)
## 某方部署在某战场的装备，其某条效果字段的数值合计（布尔 true 记 1）。


static func deployed_gear_sum(sim: Variant, s: int, bf: int, key: String) -> int:
	return sim.BATTLE_CARD_EFFECTS.deployed_gear_sum(sim, s, bf, key)
## 展示用战力（含临时加成/德莱文等），供 UI 角标读取。


static func eff_might_display(sim: Variant, u: Dictionary) -> int:
	return sim.BATTLE_CARD_EFFECTS.eff_might_display(sim, u)
## 打出时结算 on-play 效果。弃牌类（金克丝等）写入 pending_discard 交由你层浮层；
## 其余效果在此自动结算（原型无交互浮层，目标自动选第一个合法）。


static func apply_on_play(sim: Variant, s: int, c: Dictionary, uid: int = -1, ops_only: bool = false,
		earlier_snap: bool = false, paid_snap: bool = false,
		src_gear_uid: int = -1) -> void:
	return sim.BATTLE_CARD_EFFECTS.apply_on_play(sim, s, c, uid, ops_only, earlier_snap, paid_snap, src_gear_uid)
## 坠落猫咪：对手战场上的「坠落猫咪」宣告的法术名，你无法打出。
## 猫咪离场后禁令自动失效（名字保留在状态里，条件按在场重新判定）。


static func _spell_name_banned_for(sim: Variant, s: int, cid: String) -> bool:
	return sim.BATTLE_CARD_EFFECTS._spell_name_banned_for(sim, s, cid)
## 金克丝等强制弃牌：写入 pending_discard，交给你层浮层（人类）或自动结算（AI/无头）。


static func _queue_discard(sim: Variant, s: int, cid: String, count: int, then_draw: int = 0,
		src_label: String = "") -> void:
	return sim.BATTLE_CARD_EFFECTS._queue_discard(sim, s, cid, count, then_draw, src_label)
## 自动弃牌（无浮层）：从手牌头部移除 n 张；嚼火者被弃到时改挂「改为打出」。


static func _auto_discard(sim: Variant, s: int, n: int) -> void:
	return sim.BATTLE_CARD_EFFECTS._auto_discard(sim, s, n)
## 人类在 UI 浮层里选定要弃的手牌下标后调用：移入废牌堆并清 pending。


static func resolve_discard(sim: Variant, s: int, indices: Array) -> void:
	return sim.BATTLE_CARD_EFFECTS.resolve_discard(sim, s, indices)
## 弃牌收尾：批量 resolve_discard 与逐张 discard_one_pending 共用。


static func _finish_pending_discard(sim: Variant, s: int, removed: Array) -> void:
	return sim.BATTLE_CARD_EFFECTS._finish_pending_discard(sim, s, removed)
## 逐张弃牌（策略 / 交互用）：弃掉手牌 hi，count 递减；弃够后走统一收尾。
## 与 resolve_discard 的「一次选够」并行，供 P0 动作空间按单张决策。


static func discard_one_pending(sim: Variant, s: int, hi: int) -> bool:
	return sim.BATTLE_CARD_EFFECTS.discard_one_pending(sim, s, hi)
## 无交互环境（AI 行动 / 无头回归）下自动弃置：贪心弃掉费用最高的若干张。
## AI 弃牌估值：分越低越先弃。单位看「战力/费用」，其余看效果强度；
## 现在就能打的牌略留一手；被弃置会触发的牌（嚼火者）尽量别弃。


static func ai_discard_value(sim: Variant, s: int, cid: String) -> float:
	return sim.BATTLE_CARD_EFFECTS.ai_discard_value(sim, s, cid)
## AI / 无头自动弃牌：弃 ai_discard_value 最低的 need 张（原先按费用最高弃——
## 那等于「优先扔掉手里最贵的牌」，方向反了）。


static func auto_resolve_discard(sim: Variant, s: int) -> void:
	return sim.BATTLE_CARD_EFFECTS.auto_resolve_discard(sim, s)
# ---------- 本轮新增机制：法盾 / 定向目标 / 待命 / 看顶 / 弃置改打出 / 跟随 / 展示符文 ----------

## 检查「同方单位提供的、按属性标签生效的光环关键词」（疾驰机械：你的机械获得[法盾]/[游走]）


static func _has_aura_tag_kw(sim: Variant, u: Dictionary, key: String) -> bool:
	return sim.BATTLE_MECHANICS._has_aura_tag_kw(sim, u, key)
## [法盾] 的穿透费用：普通 [法盾] = 1，[法盾N] = N；[等级 N] 分支达标后获得 1。
## cast_targets = 本次施放已选的目标集合（uid 或 {uid}）。
## FAQ 50「世界之壳 亥宿」：只要本次法术/技能的至少一个目标位于亥宿，
## 为该法术支付费用期间无视**所有**目标的全部 [法盾]；仅限该次施放。


static func spell_shield_cost(sim: Variant, target: Dictionary, cast_targets: Array = []) -> int:
	return sim.BATTLE_MECHANICS.spell_shield_cost(sim, target, cast_targets)
## 单位是否位于「世界之壳 亥宿」（ven-158-166）战场。


static func _unit_at_world_shell(sim: Variant, u: Dictionary) -> bool:
	return sim.BATTLE_MECHANICS._unit_at_world_shell(sim, u)
## cast_targets 里是否有任一单位位于亥宿（元素可为 uid 或 {uid}）。


static func _cast_has_world_shell_target(sim: Variant, cast_targets: Array) -> bool:
	return sim.BATTLE_MECHANICS._cast_has_world_shell_target(sim, cast_targets)
## 已选目标列表（chosen）里是否有单位位于亥宿。


static func _selected_has_world_shell(sim: Variant, chosen: Array) -> bool:
	return sim.BATTLE_MECHANICS._selected_has_world_shell(sim, chosen)
## 多段伤害的目标集合已确定：统一结算 [法盾]。
## 返回 false = 付不起（调用方取消整次施放）。


static func _pay_multi_damage_shields(sim: Variant, s: int, pt: Dictionary) -> bool:
	return sim.BATTLE_MECHANICS._pay_multi_damage_shields(sim, s, pt)
## [法盾] 只做「能否支付」的判定（不扣费）；真正的扣费在 shield_gate。
## 自动选目标用它来筛候选，避免「筛选 + 结算」重复付费。


static func shield_ok(sim: Variant, by_side: int, target: Dictionary) -> bool:
	return sim.BATTLE_MECHANICS.shield_ok(sim, by_side, target)
## [法盾]（呸呸魄罗）：对手必须支付 [A] 符能才能将其指定为法术/技能目标。
## [A] = 回收 N 枚任意色符文回符文牌库底（可回收已横置的符文），
## 不是横置已准备符文——2026-11-21 维护者纠正。


static func shield_gate(sim: Variant, by_side: int, target: Dictionary, cast_targets: Array = []) -> bool:
	return sim.BATTLE_MECHANICS.shield_gate(sim, by_side, target, cast_targets)
## 只判断能否支付 [法盾]，不实际支付（枚举可选目标时用，避免白扣符文）。


static func shield_affordable(sim: Variant, by_side: int, target: Dictionary) -> bool:
	return sim.BATTLE_MECHANICS.shield_affordable(sim, by_side, target)
## AI 是否值得为穿透 [法盾] 支付 cost 点符能。
## 走到这里时 AI 已经选好要打的牌/目标（选牌阶段估过值），这里只判断
## 「多付这点 [A] 换这个目标值不值」：目标越高战力/效果越实打实越值得；
## 太贵且目标无关紧要时取消响应，把牌和符能都省下来。


static func _ai_should_pay_shield(sim: Variant, s: int, pt: Dictionary, t: Dictionary, cost: int) -> bool:
	return sim.BATTLE_MECHANICS._ai_should_pay_shield(sim, s, pt, t, cost)
## 这次「穿透 [法盾] 打这个目标」的效果估值（AI 付盾决策用）。
## 除了目标本身的价值，还要看战局：自己的单位是不是快死了、这一下能不能
## 把必输的战斗翻回来、对手是不是接近胜利（分数）——这些比单纯战力更重要。


static func _ai_shield_play_value(sim: Variant, s: int, pt: Dictionary, t: Dictionary) -> float:
	return sim.BATTLE_MECHANICS._ai_shield_play_value(sim, s, pt, t)
## 人类在选目标浮层点选单位 uid 后结算 pending_target（换位 / 移回基地）。
## FAQ 59：人类确认目标（确认步骤的收尾）属于 CONFIRM 阶段；
## 选择后若同步结算，则内部的 EXECUTE 阶段继续挡住清理。


static func resolve_target(sim: Variant, s: int, uid: int) -> bool:
	return sim.BATTLE_MECHANICS.resolve_target(sim, s, uid)


static func _resolve_target_impl(sim: Variant, s: int, uid: int) -> bool:
	return sim.BATTLE_MECHANICS._resolve_target_impl(sim, s, uid)
## 多段选目标被拒绝时保留待决：resolve_target 在进 _do_target 前已清空
## pending_target，不恢复的话玩家点错一次就得重选整段（回响第二次施放尤甚）。


static func _restore_multi_pending(sim: Variant, extra: Dictionary, chosen: Array) -> void:
	return sim.BATTLE_MECHANICS._restore_multi_pending(sim, extra, chosen)
## 多段伤害法术：是否还有可选目标（用于收齐全部目标后再结算）。


static func _multi_targets_remain(sim: Variant, s: int, extra: Dictionary, chosen: Array) -> bool:
	return sim.BATTLE_MECHANICS._multi_targets_remain(sim, s, extra, chosen)
## 多段伤害法术的统一结算：目标在收集阶段已支付 [法盾]。


static func _multi_damage_apply(sim: Variant, s: int, src_cid: String, chosen: Array,
		extra: Dictionary) -> void:
	return sim.BATTLE_MECHANICS._multi_damage_apply(sim, s, src_cid, chosen, extra)
## 普朗克替换效果的事件存在性：眩晕已处于该状态 / 减益被下限吸收时不替换。


static func _redirect_event_happens(sim: Variant, t: Dictionary, kind: String, extra: Dictionary) -> bool:
	return sim.BATTLE_MECHANICS._redirect_event_happens(sim, t, kind, extra)
## 卡牌是否具有某领域（用于「炽烈」等卡面限定）。


static func _card_has_domain(sim: Variant, cid: String, dom: String) -> bool:
	return sim.BATTLE_MECHANICS._card_has_domain(sim, cid, dom)
## 专注箴言（ven-040）目标限定：
##   · 本回合被敌方炽烈法术选为目标的友方单位；或
##   · 正在战斗：当前战斗对决所在战场，且该处有敌方炽烈单位。


static func _ven040_target_ok(sim: Variant, s: int, u: Dictionary) -> bool:
	return sim.BATTLE_MECHANICS._ven040_target_ok(sim, s, u)


static func _do_target(sim: Variant, s: int, kind: String, src_uid: int, uid: int, extra: Dictionary = {}) -> bool:
	return sim.BATTLE_MECHANICS._do_target(sim, s, kind, src_uid, uid, extra)
## 人类在选牌浮层点选「第 idx 个候选」后结算 pending_target（废牌堆挑选 / 对手手牌指定）。
## 通用「选择一项」动作结算。
## 前来相助：减费打出手牌中的一名单位到指定己方战场。
## roost=true：改为支付龙栖峰 [A][A] 把「龙」单位打到龙栖峰（FAQ 45）。


static func _recruit_commit(sim: Variant, s: int, spell_cid: String, unit_cid: String, bf: int,
		disc: int, roost: bool = false) -> bool:
	return sim.BATTLE_MECHANICS._recruit_commit(sim, s, spell_cid, unit_cid, bf, disc, roost)
## 诱人仙灵 AI：只有「拉过来能打赢」或「拆掉对手唯一据守点」才值得拉。
## 拉人会把该敌方单位送进目标战场并触发战斗，无脑拉最强等于送头。


static func _ai_should_pull(sim: Variant, s: int, to_bf: int, pull_v: Dictionary) -> bool:
	return sim.BATTLE_MECHANICS._ai_should_pull(sim, s, to_bf, pull_v)
## 诱人仙灵：把一名敌方单位拉到指定战场（优先放到该处第一个空格）。
## 效果移动统一收口（法术/技能把单位移到新位置）：
## 同步 loc（place_unit）+ 移动计数 + 「当我移动时」触发组（彗/莉莉娅/妮菈/
## 寻宝猎人/天角牧者/诱人仙灵互拉等）。不主动 recompute_control：各调用方的
## 战斗/计分收尾顺序不同（有的依赖移动前的控制权）。


static func _effect_move_to(sim: Variant, u: Dictionary, to_loc: String) -> bool:
	return sim.BATTLE_MECHANICS._effect_move_to(sim, u, to_loc)
## 效果移动（显示格口径）：落点先换算成规则位置再走 _effect_move_to。


static func _effect_move_at(sim: Variant, u: Dictionary, c: int, r: int) -> bool:
	return sim.BATTLE_MECHANICS._effect_move_at(sim, u, c, r)
## 效果换位：两名单位互换位置 = 双方各移动一次，触发各自的「当我移动时」。


static func _effect_swap(sim: Variant, a: Dictionary, b: Dictionary) -> bool:
	return sim.BATTLE_MECHANICS._effect_swap(sim, a, b)


static func _pull_enemy_to_bf(sim: Variant, eu: Dictionary, bf: int) -> void:
	return sim.BATTLE_MECHANICS._pull_enemy_to_bf(sim, eu, bf)
## 放逐之锋：人类在手动支付弹窗确认后，用玩家选的符文付 [A] 并继续装配。


static func resolve_equip_pay(sim: Variant, s: int) -> void:
	return sim.BATTLE_MECHANICS.resolve_equip_pay(sim, s)


static func cancel_equip_pay(sim: Variant, s: int) -> void:
	return sim.BATTLE_MECHANICS.cancel_equip_pay(sim, s)
## 动态装配费用（海克斯护手补差）：玩家选完横置符文后补付差额并贴附。


static func resolve_equip_dynamic_pay(sim: Variant, s: int) -> void:
	return sim.BATTLE_MECHANICS.resolve_equip_dynamic_pay(sim, s)


static func cancel_equip_dynamic_pay(sim: Variant, s: int) -> void:
	return sim.BATTLE_MECHANICS.cancel_equip_dynamic_pay(sim, s)
## 选择项自带的符能费用（人类手动回费时先弹支付页）。
## 只列「玩家明确选择支付」的选项；效果内部自动结算的支付不在此列。
