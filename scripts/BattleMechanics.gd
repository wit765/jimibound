extends RefCounted
## BattleMechanics（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _has_aura_tag_kw(sim: Variant, u: Dictionary, key: String) -> bool:
	var tags_ak: Array = ((u.get("card", {}) as Dictionary).get("tags", []))
	for au_k in sim.units:
		if int(au_k["side"]) != int(u.get("side", -1)):
			continue
		var ak: Dictionary = sim.eff_of(String((au_k as Dictionary)["cid"])).get("aura_tag_keywords", {})
		if ak.is_empty():
			continue
		if not tags_ak.has(String(ak.get("tag", ""))):
			continue
		if bool(ak.get(key, false)):
			return true
	return false




static func spell_shield_cost(sim: Variant, target: Dictionary, cast_targets: Array = []) -> int:
	if target.is_empty():
		return 0
	if sim._cast_shield_ignore:
		return 0
	# 世界之壳 亥宿：目标本身位于此处 → 无视其法盾。
	if sim._unit_at_world_shell(target):
		return 0
	# 本次施放的其他目标位于亥宿 → 全局无视（不只是被选中那个）。
	if sim._cast_has_world_shell_target(cast_targets):
		return 0
	var kw: Variant = sim.kw_of(target)
	var n = int(kw.get("spell_shield_n", 0))
	if n > 0:
		return n
	# 达到强化次数授予的永久 [法盾N]（凯尔 3 次）
	var un = int(target.get("spell_shield_n", 0))
	if un > 0:
		return un
	if bool(kw.get("spell_shield", false)):
		return 1
	# UNL 易 [等级6][>] 获得 [法盾]
	if bool(kw.get("level_spell_shield", false)) and sim.unit_level_ok(target):
		return 1
	# 菲奥娜：[强力]（战力 ≥5）时获得 [法盾]
	if bool(kw.get("spell_shield_if_mighty", false)) and sim._unit_is_mighty(target):
		return 1
	# 装备授予的 [法盾N]（海克斯饮魔刀）
	for gg_ss in sim._plan_gear_of(int(target.get("uid", -2))):
		var ss_n: Variant = int(sim.gear_eff_of(gg_ss).get("equipped_spell_shield", 0))
		if ss_n > 0:
			return ss_n
	# 疾驰机械 / 禁魔石丰碑：友方单位获得 [法盾]
	if sim._has_aura_tag_kw(target, "spell_shield"):
		return 1
	# 禁魔石丰碑：友方单位获得 [法盾]（光环作用于所有友方，不限标签）
	var tside_f = int(target.get("side", -1))
	if tside_f >= 0:
		# UNL 艾蕾：位于战场上时，此处其他友方单位获得 [法盾]（仅限同战场）
		var bf_ts: Variant = sim.bf_of(int(target.get("col", -1)), int(target.get("row", -1)))
		if bf_ts >= 0:
			for au_h in sim.units:
				if int(au_h["side"]) != tside_f \
						or int(au_h["uid"]) == int(target.get("uid", -2)):
					continue
				if sim.bf_of(int(au_h["col"]), int(au_h["row"])) != bf_ts:
					continue
				if bool(sim.eff_of(String(au_h["cid"])).get("aura_here_spell_shield", false)):
					return 1
		for au_f in sim.units:
			if int(au_f["side"]) == tside_f \
					and bool(sim.eff_of(String(au_f["cid"])).get("aura_friendly_spell_shield", false)):
				return 1
		# 禁魔石丰碑本身是装备：法宝区内的光环同样作用于同方所有单位
		if tside_f < sim.gear.size():
			for g_f in (sim.gear[tside_f] as Array):
				if bool(sim.eff_of(String((g_f as Dictionary)["cid"])).get("aura_friendly_spell_shield", false)):
					return 1
				# 奥义！魂佑（装备）：所有「拥有增益」的友方单位获得 [法盾]
				if bool(sim.eff_of(String((g_f as Dictionary)["cid"])).get("aura_buffed_spell_shield", false)) \
						and int(target.get("gain", 0)) > 0:
					return 1
	return 0




static func _unit_at_world_shell(sim: Variant, u: Dictionary) -> bool:
	if u.is_empty():
		return false
	var bf: Variant = sim.bf_of(int(u.get("col", -1)), int(u.get("row", -1)))
	return bf >= 0 and sim.bf_id(bf) == "ven-158-166"




static func _cast_has_world_shell_target(sim: Variant, cast_targets: Array) -> bool:
	for v in cast_targets:
		var uid_t = int((v as Dictionary).get("uid", -1)) \
			if typeof(v) == TYPE_DICTIONARY else int(v)
		var tu: Variant = sim.unit_by_id(uid_t)
		if not tu.is_empty() and sim._unit_at_world_shell(tu):
			return true
	return false




static func _selected_has_world_shell(sim: Variant, chosen: Array) -> bool:
	return sim._cast_has_world_shell_target(chosen)




static func _pay_multi_damage_shields(sim: Variant, s: int, pt: Dictionary) -> bool:
	var chosen: Array = pt.get("chosen", [])
	var prev_ignore: Variant = sim._cast_shield_ignore
	sim._cast_shield_ignore = sim._cast_has_world_shell_target(chosen)
	if sim._cast_shield_ignore and not prev_ignore:
		sim.log_line("  「世界之壳 亥宿」：本次施放至少一个目标位于此处 → 支付费用期间无视所有 [法盾]", "good")
	for v in chosen:
		var uid_t = int((v as Dictionary).get("uid", -1)) \
			if typeof(v) == TYPE_DICTIONARY else int(v)
		var t: Variant = sim.unit_by_id(uid_t)
		if t.is_empty() or int(t["side"]) == s:
			continue
		var cost: Variant = sim.spell_shield_cost(t, chosen)
		if cost <= 0:
			continue
		if not sim.shield_gate(s, t, chosen):
			sim._cast_shield_ignore = false
			sim.log_line("  「%s」：无法支付 [法盾] → 取消本次施放" % [
				sim.card_name(String(pt.get("cid", "")))], "sys")
			return false
	sim._cast_shield_ignore = false
	return true




static func shield_ok(sim: Variant, by_side: int, target: Dictionary) -> bool:
	if target.is_empty() or int(target["side"]) == by_side:
		return true
	# kw_of 会读已强化分支（VEN：巴凯旋沙者 [强化]→[法盾]）
	var cost: Variant = sim.spell_shield_cost(target)
	if cost <= 0:
		return true
	# [A] 是符能费用：符能池优先，池不足再回收任意符文（已横置的也可以），
	# 不是横置已准备符文。
	return sim.available_power(by_side, "") >= cost




static func shield_gate(sim: Variant, by_side: int, target: Dictionary, cast_targets: Array = []) -> bool:
	if target.is_empty() or int(target["side"]) == by_side:
		return true
	# kw_of 读已强化分支（VEN：巴凯旋沙者 [强化]→[法盾]）
	# cast_targets：本次施放的完整目标集合（FAQ 50，含 each_location 等路径）。
	var cost: Variant = sim.spell_shield_cost(target, cast_targets)
	if cost <= 0:
		return true
	var field: Array = sim.ps[by_side]["rune_field"]
	# 符能池优先，池不足的部分再回收符文。
	if sim.available_power(by_side, "") < cost:
		sim.log_line("[法盾] 「%s」：%s 符能不足，无法支付 [%d] → 无法指定其为目标" % [
			sim.card_name(String(target["cid"])), sim.side_name(by_side), cost], "sys")
		return false
	var need: Variant = cost - sim._consume_power_pool(by_side, cost, "")
	# 与 spend_runes 的符能支付同口径：优先回收已横置符文，再动已准备符文。
	var cand_ex: Array = []
	var cand_ready: Array = []
	for i in range(field.size()):
		if bool(field[i]["exhausted"]):
			cand_ex.append(i)
		else:
			cand_ready.append(i)
	var drop: Array = (cand_ex + cand_ready).slice(0, need)
	drop.sort()
	drop.reverse()
	var bonus: Variant = sim._recycle_field_runes(by_side, field, drop)
	if bonus > 0:
		sim.log_line("  回收 %d 枚活跃符文 → 法力池 +%d（先横置再回收）" % [bonus, bonus], "sys")
	sim.stat_shield_pays += 1
	sim.stat_power_paid += cost
	sim.stat_runes_recycled += drop.size()
	sim.power_spent_this_turn[by_side] = int(sim.power_spent_this_turn[by_side]) + cost
	sim.sync_rune_counters(by_side)
	# 符能支付（含 [法盾]）与 spend_runes 同口径：触发「回收符文」传奇事件。
	if not drop.is_empty():
		sim.legend_trigger("recycle_rune", by_side, {"n": drop.size()})
	sim.log_line("[法盾] %s 支付 [%d] 符能（回收 %d 枚符文），穿透并指定「%s」为目标" % [
		sim.side_name(by_side), cost, drop.size(), sim.card_name(String(target["cid"]))], "sys")
	return true




static func shield_affordable(sim: Variant, by_side: int, target: Dictionary) -> bool:
	if target.is_empty() or int(target["side"]) == by_side:
		return true
	return sim.spell_shield_cost(target) <= sim.available_power(by_side, "")




static func _ai_should_pay_shield(sim: Variant, s: int, pt: Dictionary, t: Dictionary, cost: int) -> bool:
	if cost <= 0:
		return true
	if not sim.shield_affordable(s, t):
		return false
	var avail: Variant = sim.available_power(s, "")
	var v: Variant = sim._ai_shield_play_value(s, pt, t)
	# 每点 [A] 的基准价值约 3：2 战力以下的无关目标不值得专门付盾。
	if v >= float(cost) * 3.0:
		return true
	# 符能宽裕（付完还剩 ≥2）时，效果一般也照付，别浪费已经选好的牌。
	if avail - cost >= 2 and v >= float(cost) * 2.0:
		return true
	return false




static func _ai_shield_play_value(sim: Variant, s: int, pt: Dictionary, t: Dictionary) -> float:
	if t.is_empty():
		return 0.0
	var m: Variant = float(sim._eff_might(t))
	var v = 0.0
	# 这笔效果能让目标减少多少「战斗战力」（最低夹到 1）。
	var reducer = 0.0
	var sp: Variant = sim.spell_of(String(pt.get("cid", "")))
	for op in (sp.get("ops", []) as Array):
		var on = String((op as Dictionary).get("op", ""))
		var n = int((op as Dictionary).get("n", 0))
		if on == "damage":
			v = maxf(v, m * 3.0)
			reducer = maxf(reducer, minf(m, float(n)))
		elif on == "debuff_s":
			v = maxf(v, m * 2.0)
			reducer = maxf(reducer, minf(float(n), maxf(0.0, m - 1.0)))
		elif on in ["stun", "stun_s"]:
			# 眩晕：本次战斗不造成战斗伤害 ≈ 少一个敌方战力。
			v = maxf(v, m * 2.0)
			reducer = maxf(reducer, m)
		elif on in ["bounce", "return_hand", "move_base", "steal"]:
			v = maxf(v, 8.0 + m * 2.0)
			reducer = maxf(reducer, m)
		elif on in ["draw", "add", "predict", "draw_if_not_ambush"]:
			v += 4.0
		elif on in ["buff_s", "buff_and_debuff"]:
			v += 3.0
	# 触发式技能（pt 不是法术牌）没有 ops → 按目标战力给个下限。
	if v <= 0.0:
		v = m * 1.5
	# ---- 战局语境：自己要死的单位 / 战斗胜负 / 分数 ----
	var bf: Variant = sim.bf_of(int(t.get("col", -1)), int(t.get("row", -1)))
	if bf < 0 and not sim.pending_combat_showdown.is_empty():
		bf = int(sim.pending_combat_showdown.get("bf", -1))
	if bf >= 0:
		var mine = 0
		var foe = 0
		for u_m in sim.units_in_bf(s, bf):
			mine += sim._eff_might(u_m)
		for u_f in sim.units_in_bf(1 - s, bf):
			foe += sim._eff_might(u_f)
		var after = foe - int(ceil(reducer))
		# 本场本来会输（自己的单位会死）：能把结果翻回来就大幅加值；
		# 翻不回来也按「少死/少亏」加值，自己快死的单位越多越舍得付盾。
		if mine <= foe:
			if mine > after:
				v += 10.0
			else:
				v += reducer * 2.0
			for u_own in sim.units_in_bf(s, bf):
				if sim._eff_might(u_own) <= after:
					v += 1.0
		elif reducer > 0.0:
			v += reducer
	# 对手接近胜利：挡下这波 / 抢关键分更值。
	if int(sim.ps[1 - s]["score"]) >= sim.win_score() - 2 and reducer > 0.0:
		v += 3.0
	return v




static func resolve_target(sim: Variant, s: int, uid: int) -> bool:
	if not sim.ui_reactions:
		return sim._resolve_target_impl(s, uid)
	sim._fepr_enter(sim.FeprStage.CONFIRM)
	var ok: Variant = sim._resolve_target_impl(s, uid)
	sim._fepr_exit()
	return ok




static func _resolve_target_impl(sim: Variant, s: int, uid: int) -> bool:
	return sim.EFFECT_TARGETING.resolve_target(sim, s, uid)




static func _restore_multi_pending(sim: Variant, extra: Dictionary, chosen: Array) -> void:
	var spec: Dictionary = (extra.get("multi_spec", {}) as Dictionary).duplicate(true)
	if spec.is_empty():
		return
	spec["chosen"] = chosen.duplicate()
	sim.pending_target = spec




static func _multi_targets_remain(sim: Variant, s: int, extra: Dictionary, chosen: Array) -> bool:
	# 透体圣光「战场上的一名单位…另一名单位」：只有第一发限战场。
	var bf_req = bool(extra.get("bf_only", false)) \
		and not (bool(extra.get("bf_only_first", false)) and not chosen.is_empty())
	for u in sim.units:
		# 星落允许两次选同一名单位；「另一名单位」类卡牌（exclude_prev）才排除已选。
		if bool(extra.get("exclude_prev", false)) and chosen.has(int(u.get("uid", -1))):
			continue
		# 「同一位置」：本次施放后续几发必须与第一发同位置（回响第二次施放同理）。
		if bool(extra.get("same_loc", false)) and not chosen.is_empty():
			var sl0: Variant = sim.unit_by_id(int(chosen[0]))
			if not sl0.is_empty() and sim.loc_of(u) != sim.loc_of(sl0):
				continue
		if bf_req and sim.bf_of(int(u["col"]), int(u["row"])) == -1:
			continue
		if bool(extra.get("base_only", false)) \
				and sim.bf_of(int(u["col"]), int(u["row"])) != -1:
			continue
		if int(u["side"]) != s and sim._untargetable_by_enemy(u):
			continue
		if not sim.shield_ok(s, u):
			continue
		return true
	return false




static func _multi_damage_apply(sim: Variant, s: int, src_cid: String, chosen: Array,
		extra: Dictionary) -> void:
	var n0 = int(extra.get("n", 0))
	# 星落 / 星芒凝汇是两次独立伤害，可以打同一名单位（同一目标吃两段）。
	# 只有卡面明确「另一名单位」的（透体圣光 / 风箱炎息，exclude_prev）才去重。
	var dedupe_m = bool(extra.get("exclude_prev", false))
	var seen_m: Dictionary = {}
	for uid_m in chosen:
		if dedupe_m and seen_m.has(int(uid_m)):
			continue
		seen_m[int(uid_m)] = true
		var t_m: Variant = sim.unit_by_id(int(uid_m))
		if t_m.is_empty():
			continue
		if sim._outside_combat_immune(t_m):
			sim.log_line("  「%s」[已强化]：不在战斗中 → 不受伤害" % [
				sim.card_name(String(t_m.get("cid", "")))], "sys")
			continue
		var dmg_m = n0
		if bool(t_m.get("damage_double", false)):
			dmg_m *= 2
		if bool(t_m.get("prevent_next_d", false)) and dmg_m > 0:
			t_m["prevent_next_d"] = false
			sim.log_line("  「%s」抵挡了下一次受到的伤害" % [
				sim.card_name(String(t_m["cid"]))], "good")
			continue
		var pv_m = int(t_m.get("prevent_d", 0))
		if pv_m > 0 and dmg_m > 0:
			var used_m = mini(pv_m, dmg_m)
			t_m["prevent_d"] = pv_m - used_m
			dmg_m -= used_m
			sim.log_line("  「%s」的伤害护盾抵挡 %d 点（剩余 %d 点）" % [
				sim.card_name(String(t_m["cid"])), used_m, int(t_m["prevent_d"])], "good")
		if dmg_m <= 0:
			continue
		t_m["damage"] = int(t_m["damage"]) + dmg_m
		# UI 标记：被法术打伤过的单位（本回合内显示「法」角标）
		if src_cid != "" and sim.is_spell(src_cid):
			t_m["spell_damaged"] = true
		sim.log_line("「%s」对「%s」造成 %d 点伤害（承伤 %d/%d）" % [
			sim.card_name(src_cid), sim.card_name(String(t_m["cid"])), dmg_m,
			int(t_m["damage"]), sim._eff_might(t_m)], "bad")
		if sim._lethal_or_replacement(t_m):
			sim.kill_unit(t_m)




static func _redirect_event_happens(sim: Variant, t: Dictionary, kind: String, extra: Dictionary) -> bool:
	if kind == "stun_s":
		return not bool(t.get("stunned", false))
	if kind == "debuff_s":
		var dn = int(extra.get("n", 0))
		if dn <= 0:
			return false
		var before: Variant = sim._eff_might(t)
		var after = int((t.get("card", {}) as Dictionary).get("might", 0)) \
			+ int(t.get("buff_s", 0)) - dn
		var fl = int(extra.get("floor", 0))
		if fl > 0:
			after = maxi(fl, after)
		return after < before
	return true




static func _card_has_domain(sim: Variant, cid: String, dom: String) -> bool:
	var c: Dictionary = sim.cards.get(cid, {})
	return ((c.get("domains", []) as Array)).has(dom)




static func _ven040_target_ok(sim: Variant, s: int, u: Dictionary) -> bool:
	if u.is_empty() or int(u["side"]) != s:
		return false
	if int(u.get("targeted_by_fury_enemy_turn", -1)) == sim.turn:
		return true
	if sim.pending_combat_showdown.is_empty() \
			or bool(sim.pending_combat_showdown.get("noncombat", false)):
		return false
	var combat_bf: Variant = int(sim.pending_combat_showdown.get("bf", -1))
	if combat_bf < 0:
		return false
	var ubf: Variant = sim.bf_of(int(u["col"]), int(u["row"]))
	if ubf != combat_bf:
		return false
	for e in sim.units_in_bf(1 - s, combat_bf):
		if sim._card_has_domain(String(e["cid"]), "fury"):
			return true
	return false




static func _do_target(sim: Variant, s: int, kind: String, src_uid: int, uid: int, extra: Dictionary = {}) -> bool:
	return sim.EFFECT_TARGETING.do_target(sim, s, kind, src_uid, uid, extra)




static func _recruit_commit(sim: Variant, s: int, spell_cid: String, unit_cid: String, bf: int,
		disc: int, roost: bool = false) -> bool:
	if bf < 0:
		sim.log_line("「%s」：目标战场不合法 → 不打出" % sim.card_name(spell_cid), "sys")
		return false
	if not roost and int(sim.control[bf]) != s:
		sim.log_line("「%s」：目标战场不归你控制 → 不打出" % sim.card_name(spell_cid), "sys")
		return false
	var hand: Array = sim.ps[s]["hand"]
	var hi = hand.rfind(unit_cid)
	if hi < 0:
		sim.log_line("「%s」：所选单位已不在手牌 → 不打出" % sim.card_name(spell_cid), "sys")
		return false
	var rc: Dictionary = sim.cards.get(unit_cid, {})
	if rc.is_empty():
		return false
	# 龙栖峰 [A][A]：只有「龙」属性单位能走这条授权落点。
	if roost:
		if sim.bf_id(bf) != "ven-157-166" \
				or not ((rc.get("tags", []) as Array).has("Dragon")):
			sim.log_line("「%s」：只有龙属性单位能靠龙栖峰 [A][A] 打出 → 不打出" % [
				sim.card_name(spell_cid)], "sys")
			return false
	# FAQ 45 / 规则 355.17.b：单位自身的打出限制优先于「前来相助」的强制要求。
	# 不满足 → 「无法完成确认」：牌留在手牌、不支付、不进场。
	if not sim._confirm_unit_land_ok(s, unit_cid, bf, sim.BF_ROW):
		sim.log_line("「%s」：目标位置不满足「%s」自身的打出限制 → 无法完成确认，撤销打出（牌留在手牌）" % [
			sim.card_name(spell_cid), sim.card_name(unit_cid)], "sys")
		return false
	var cost = {"energy": maxi(0, int(rc.get("energy", 0)) - disc),
		"power": int(rc.get("power", 0)),
		"domain": String(rc.get("power_domain", ""))}
	var roost_cost = {"power_any": 2}
	if not sim._cost_affordable(s, cost) \
			or (roost and not sim._cost_affordable(s, roost_cost)):
		sim.log_line("「%s」：付不起「%s」的减费后费用%s → 不打出" % [
			sim.card_name(spell_cid), sim.card_name(unit_cid),
			"（含龙栖峰 [A][A]）" if roost else ""], "sys")
		return false
	if roost:
		# 基础符能与 [A][A] 不能重复计算同一批符文。
		if sim.available_power(s, "") + sim.available_coin_power(s) \
				< int(cost.get("power", 0)) + 2:
			sim.log_line("「%s」：符能不足以同时支付「%s」与龙栖峰 [A][A] → 不打出" % [
				sim.card_name(spell_cid), sim.card_name(unit_cid)], "sys")
			return false
	# 付款前快照；付款后复核失败则完整撤销（规则 355.15 / 355.17.b）。
	var refund = {
		"runes": (sim.ps[s]["rune_field"] as Array).duplicate(true),
		"mana_pool": int(sim.mana_pool[s]),
		"duel_mana_pool": int(sim.duel_mana_pool[s]),
		"power_pool": (sim.power_pool[s] as Dictionary).duplicate(true),
		"coin_power": int(sim.coin_power[s]),
		"spell_mana": int(sim.spell_mana[s]),
		"spell_power": int(sim.spell_power[s]),
		"unit_mana": int(sim.unit_mana[s]),
		"stat_power_paid": int(sim.stat_power_paid),
		"stat_runes_recycled": int(sim.stat_runes_recycled),
	}
	hand.remove_at(hi)
	sim._pay_single(s, cost)
	if roost:
		sim._pay_single(s, roost_cost)
		sim.sync_rune_counters(s)
	if not sim._confirm_unit_land_ok(s, unit_cid, bf, sim.BF_ROW):
		hand.insert(hi, unit_cid)
		sim.ps[s]["rune_field"] = (refund["runes"] as Array).duplicate(true)
		sim.mana_pool[s] = int(refund["mana_pool"])
		sim.duel_mana_pool[s] = int(refund["duel_mana_pool"])
		sim.power_pool[s] = (refund["power_pool"] as Dictionary).duplicate(true)
		sim.coin_power[s] = int(refund["coin_power"])
		sim.spell_mana[s] = int(refund["spell_mana"])
		sim.spell_power[s] = int(refund["spell_power"])
		sim.unit_mana[s] = int(refund["unit_mana"])
		sim.stat_power_paid = int(refund["stat_power_paid"])
		sim.stat_runes_recycled = int(refund["stat_runes_recycled"])
		sim.sync_rune_counters(s)
		sim.log_line("「%s」：付款后落点非法 → 撤销打出：费用返还，「%s」回到手牌" % [
			sim.card_name(spell_cid), sim.card_name(unit_cid)], "bad")
		return false
	var rec_uid: Variant = sim.uid_seq
	sim.uid_seq += 1
	sim.units.append({
		"uid": rec_uid, "cid": unit_cid, "side": s,
		"col": sim._first_bf_col(bf), "row": sim.BF_ROW,
		"exhausted": true, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": rc
	})
	sim.log_line("%s「%s」：从手牌减费 [%d] 打出「%s」到%s%s" % [
		sim.side_name(s), sim.card_name(spell_cid), disc, sim.card_name(unit_cid),
		sim.bf_label(bf), "（支付 [A][A]）" if roost else ""], "good")
	sim.apply_on_play(s, rc, rec_uid)
	sim.recompute_control()
	return true




static func _ai_should_pull(sim: Variant, s: int, to_bf: int, pull_v: Dictionary) -> bool:
	if to_bf < 0 or pull_v.is_empty():
		return false
	var mine = 0
	for u in sim.units_in_bf(s, to_bf):
		mine += sim._eff_might(u)
	var foes = 0
	for u in sim.units_in_bf(1 - s, to_bf):
		foes += sim._eff_might(u)
	var pm: Variant = sim._eff_might(pull_v)
	# 拉过来后我方总战力仍压过「原守军 + 被拉单位」→ 这场战斗能赢。
	if mine > foes + pm:
		return true
	# 把对手唯一据守单位拉走 → 破坏其下个开始阶段的据守分。
	var from_bf: Variant = sim.bf_of(int(pull_v["col"]), int(pull_v["row"]))
	if from_bf >= 0 and int(sim.control[from_bf]) == 1 - s \
			and sim.units_in_bf(1 - s, from_bf).size() == 1:
		return true
	# 目标战场本就是我方控制、且拉进来也翻不了控制 → 可消耗对手单位。
	if int(sim.control[to_bf]) == s and mine >= foes + pm:
		return true
	return false




static func _effect_move_to(sim: Variant, u: Dictionary, to_loc: String) -> bool:
	if u.is_empty():
		return false
	var from_loc: Variant = sim.loc_of(u)
	if from_loc == to_loc:
		return false
	var from_bf: Variant = sim.loc_bf(from_loc)
	var to_bf: Variant = sim.loc_bf(to_loc)
	var oc = int(u.get("col", -1))
	var orow = int(u.get("row", -1))
	sim.place_unit(u, to_loc)
	u["move_count"] = int(u.get("move_count", 0)) + 1
	# 效果移动进入有敌方的战场：条件在这里判定（远见面具「每当」）。
	if to_bf >= 0 and from_bf != to_bf \
			and not sim.units_in_bf(1 - int(u["side"]), to_bf).is_empty():
		sim._far_sight_begin_entry(to_bf)
		sim._trigger_far_sight_solo(to_bf)
	# 仙灵互拉可能递归，深度封顶避免无限链。
	if sim._effect_move_depth < 8:
		sim._effect_move_depth += 1
		sim._fire_move_triggers(int(u["side"]), u, from_bf, to_bf, oc, orow)
		sim._effect_move_depth -= 1
	return true




static func _effect_move_at(sim: Variant, u: Dictionary, c: int, r: int) -> bool:
	var tb: Variant = sim.bf_of(c, r)
	return sim._effect_move_to(u, sim.LOC_BASE if tb < 0 else ("bf%d" % tb))




static func _effect_swap(sim: Variant, a: Dictionary, b: Dictionary) -> bool:
	if a.is_empty() or b.is_empty():
		return false
	var la: Variant = sim.loc_of(a)
	var lb: Variant = sim.loc_of(b)
	if la == lb:
		return false
	var ac = int(a.get("col", -1))
	var ar = int(a.get("row", -1))
	var bc = int(b.get("col", -1))
	var br = int(b.get("row", -1))
	if not sim.swap_unit_locs(a, b):
		return false
	a["move_count"] = int(a.get("move_count", 0)) + 1
	b["move_count"] = int(b.get("move_count", 0)) + 1
	# 换位后进入有敌方的战场：远见面具的「独自战斗」条件在换位瞬间判定。
	# 镜中幻影的莉莉娅换家线：换上去的单位此刻是独自一人（起点精灵还没上链结算）。
	for sw_pair in [[a, lb], [b, la]]:
		var sw_u: Dictionary = sw_pair[0]
		var sw_bf: Variant = sim.loc_bf(String(sw_pair[1]))
		if sw_bf >= 0 and not sim.units_in_bf(1 - int(sw_u["side"]), sw_bf).is_empty():
			sim._far_sight_begin_entry(sw_bf)
			sim._trigger_far_sight_solo(sw_bf)
	if sim._effect_move_depth < 8:
		sim._effect_move_depth += 1
		sim._fire_move_triggers(int(a["side"]), a, sim.loc_bf(la), sim.loc_bf(lb), ac, ar)
		sim._fire_move_triggers(int(b["side"]), b, sim.loc_bf(lb), sim.loc_bf(la), bc, br)
		sim._effect_move_depth -= 1
	return true




static func _pull_enemy_to_bf(sim: Variant, eu: Dictionary, bf: int) -> void:
	if eu.is_empty() or bf < 0:
		return
	# 必须走 place_unit：同步 u["loc"]，否则规则位置仍停在原战场，
	# 323.8 不会在新战场开战（战报/控制权也与画面不一致）。
	if sim._effect_move_to(eu, "bf%d" % bf):
		eu["defending"] = false




static func resolve_equip_pay(sim: Variant, s: int) -> void:
	if sim.pending_target.is_empty() \
			or String(sim.pending_target.get("kind", "")) != "equip_pay":
		return
	var p: Variant = sim.pending_target
	sim.pending_target = {}
	var gu = int(p.get("gear_uid", -1))
	var gs = int(p.get("s", s))
	if not sim.begin_equip(gu, gs, false, "pay"):
		sim.log_line("  [装配]：支付后仍无法装配（费用不足/无宿主）", "sys")
	sim._chain_tick()
	sim.changed.emit()




static func cancel_equip_pay(sim: Variant, s: int) -> void:
	if sim.pending_target.is_empty() \
			or String(sim.pending_target.get("kind", "")) != "equip_pay":
		return
	sim.pending_target = {}
	sim.clear_manual_recycle(s)
	sim.log_line("  [装配]：取消支付 → 装备留在装备区", "sys")
	sim.changed.emit()




static func resolve_equip_dynamic_pay(sim: Variant, s: int) -> void:
	if sim.pending_target.is_empty() \
			or String(sim.pending_target.get("kind", "")) != "equip_dynamic_pay":
		return
	var p: Variant = sim.pending_target
	sim.pending_target = {}
	var gu = int(p.get("gear_uid", -1))
	var uid = int(p.get("host_uid", -1))
	var gap = int(p.get("gap", 0))
	var src_cid = String(p.get("src_cid", ""))
	if sim.available_energy(s) < gap:
		sim.log_line("  「%s」：按所选单位战力需补付 %d 法力，资源不足 → 无法装配" % [
			sim.card_name(src_cid), gap], "bad")
		sim._chain_tick()
		sim.changed.emit()
		return
	sim._pay_single(s, {"energy": gap})
	sim.sync_rune_counters(s)
	sim.log_line("  「%s」：费用按所选单位战力结算，补付 %d 法力" % [
		sim.card_name(src_cid), gap], "sys")
	sim.attach_gear(gu, uid)
	sim._chain_tick()
	sim.changed.emit()




static func cancel_equip_dynamic_pay(sim: Variant, s: int) -> void:
	if sim.pending_target.is_empty() \
			or String(sim.pending_target.get("kind", "")) != "equip_dynamic_pay":
		return
	sim.pending_target = {}
	sim.clear_manual_recycle(s)
	sim.log_line("  [装配]：取消补付 → 装备留在装备区", "sys")
	sim._chain_tick()
	sim.changed.emit()




static func _choice_pay_cost(sim: Variant, s: int, act: Dictionary, src_cid: String = "") -> Dictionary:
	var typ = String(act.get("type", ""))
	match typ:
		"pay_debuff":
			return (act.get("cost", {}) as Dictionary).duplicate()
		"portal_ready":
			# 便携传送门：支付 [C] 让此处一名单位变为活跃。
			# [C] = 来源牌自身领域（多色卡 = 任一领域），支付页/图标都按这个口径。
			var pr_dom = ""
			if src_cid != "":
				pr_dom = sim.domain_key_of(sim.cards.get(src_cid, {}))
			return {"power": 1, "domain": pr_dom}
		"standby_play", "ambush_pay_power":
			# 艾娃 / 迅捷斥候：支付 [A] 从手牌正面打出待命单位 / 支付 [C] 待命。
			return {"power_any": 1}
		"trash_spell", "peek2_play":
			# 从废牌堆打出法术/单位：卡面符能费用照付。
			var tcid = String(act.get("cid", ""))
			var tc: Dictionary = sim.cards.get(tcid, {})
			var tpw = int(tc.get("power", 0))
			if tpw <= 0:
				return {}
			return {"power": tpw, "domain": String(tc.get("power_domain", ""))}
		"unit_skill":
			# 单位技能菜单：费用已由 _open_unit_skill_menu 按 [C] 口径填好领域。
			return (act.get("cost", {}) as Dictionary).duplicate()
		"gear_activate":
			# 符刃铁砧弹窗里的「发动 [T]」：费用在 open_anvil_choice 里按 gear_t 算好。
			return (act.get("cost", {}) as Dictionary).duplicate()
		"replay_haste":
			# 时空裂隙：基础费用无视，但选择支付 [急速] 时仍要付额外费用。
			if not bool(act.get("pay", false)):
				return {}
			var rhc: Variant = sim.haste_extra_cost(s, String(act.get("cid", "")))
			return {"energy": int(rhc["energy"]), "power": int(rhc["power"]),
				"domain": String(rhc["power_domain"])}
		"offhand_haste":
			# 雷克塞光环：费用在弹窗时算好并随选项带下来；
			# 指示物用 power_any（[A] 任意色），普通卡用 power + domain。
			if not bool(act.get("pay", false)):
				return {}
			return (act.get("cost", {}) as Dictionary).duplicate()
		_:
			return {}




static func _defer_choice_pay(sim: Variant, s: int, act: Dictionary, src_cid: String = "") -> bool:
	if not sim._human_controls(s):
		return false
	var cost: Variant = sim._choice_pay_cost(s, act, src_cid)
	if cost.is_empty():
		return false
	var pw = int(cost.get("power", 0)) + int(cost.get("power_any", 0))
	var en = int(cost.get("energy", 0))
	if pw <= 0 and (en <= 0 or not sim.manual_mana_ui):
		return false
	if pw > 0 and not sim.manual_pay_ui and not sim.manual_mana_ui:
		return false
	if not sim._cost_affordable(s, cost):
		return false
	var pd = String(cost.get("domain", ""))
	if int(cost.get("power_any", 0)) > 0 and int(cost.get("power", 0)) <= 0:
		pd = ""
	sim.pending_target = {"side": s, "kind": "choice_pay", "act": act.duplicate(true),
		"pw": pw, "pd": pd, "energy": en}
	sim.log_line("  选择：请选择回收哪几枚符文支付费用", "sys")
	return true




static func resolve_choice_pay(sim: Variant, s: int) -> void:
	if sim.pending_target.is_empty() \
			or String(sim.pending_target.get("kind", "")) != "choice_pay" \
			or int(sim.pending_target.get("side", -1)) != s:
		return
	var act: Dictionary = (sim.pending_target.get("act", {}) as Dictionary).duplicate(true)
	sim.pending_target = {}
	sim._resolve_choice_action(s, act)
	sim._finish_pending_attack()
	sim._chain_tick()
	sim.changed.emit()




static func cancel_choice_pay(sim: Variant, s: int) -> void:
	if sim.pending_target.is_empty() \
			or String(sim.pending_target.get("kind", "")) != "choice_pay" \
			or int(sim.pending_target.get("side", -1)) != s:
		return
	var act_c: Dictionary = (sim.pending_target.get("act", {}) as Dictionary).duplicate(true)
	sim.pending_target = {}
	sim.clear_manual_recycle(s)
	if String(act_c.get("type", "")) == "replay_haste" \
			or String(act_c.get("type", "")) == "offhand_haste":
		# 取消支付页 = 不支付 [急速]。单位已经在场上：
		#   replay_haste（时空裂隙）还要继续结算它的打出效果；
		#   offhand_haste（雷克塞光环）打出效果已在进场时结算，只需保持休眠。
		# 不能按通用「该选项不结算」直接丢掉。
		act_c["pay"] = false
		sim._resolve_choice_action(s, act_c)
	else:
		sim.log_line("  选择：取消支付 → 该选项不结算", "sys")
	sim._finish_pending_attack()
	sim._chain_tick()
	sim.changed.emit()




static func _resolve_choice_action(sim: Variant, s: int, act: Dictionary) -> void:
	sim.EFFECT_RUNTIME.resolve_choice_action(sim, s, act)




static func resolve_target_index(sim: Variant, s: int, idx: int) -> bool:
	return sim.EFFECT_TARGETING.resolve_target_index(sim, s, idx)




static func _resolve_target_index_impl(sim: Variant, s: int, idx: int) -> bool:
	return sim.EFFECT_TARGETING._resolve_target_index_impl(sim, s, idx)




static func _ai_hint_pick(sim: Variant, s: int, kind: String, pt: Dictionary, hint: int) -> int:
	return sim.EFFECT_TARGETING._ai_hint_pick(sim, s, kind, pt, hint)




static func _ai_prechain_target(sim: Variant, s: int, ppt: Dictionary) -> int:
	return sim.EFFECT_TARGETING._ai_prechain_target(sim, s, ppt)




static func _ai_rad_unit_pick(sim: Variant, s: int, opts: Array, op: Dictionary) -> int:
	return sim.EFFECT_TARGETING._ai_rad_unit_pick(sim, s, opts, op)




static func auto_resolve_target(sim: Variant, s: int) -> void:
	sim.EFFECT_TARGETING.auto_resolve_target(sim, s)


