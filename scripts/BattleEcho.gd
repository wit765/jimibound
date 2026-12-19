extends RefCounted
## BattleEcho（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _er_open_mode(sim: Variant, s: int) -> void:
	return sim.BATTLE_MOVE_ACTIONS._er_open_mode(sim, s)


static func _er_open_cost(sim: Variant, s: int) -> void:
	return sim.BATTLE_MOVE_ACTIONS._er_open_cost(sim, s)


static func _er_maybe_resume(sim: Variant, s: int) -> void:
	return sim.BATTLE_MOVE_ACTIONS._er_maybe_resume(sim, s)


static func _er_close(sim: Variant, s: int, why: String) -> void:
	return sim.BATTLE_MOVE_ACTIONS._er_close(sim, s, why)


static func resolve_echo_repeat(sim: Variant, s: int, idx: int) -> bool:
	return sim.BATTLE_MOVE_ACTIONS.resolve_echo_repeat(sim, s, idx)


static func resume_echo_repeat(sim: Variant) -> bool:
	return sim.BATTLE_MOVE_ACTIONS.resume_echo_repeat(sim)


static func _resolve_haste_choice(sim: Variant, s: int, accept: bool) -> bool:
	if sim.pending_haste_choice.is_empty() \
			or int(sim.pending_haste_choice.get("side", -1)) != s:
		return false
	var q: Dictionary = sim.pending_haste_choice.duplicate(true)
	sim.pending_haste_choice = {}
	var ok: Variant = sim.play_card(int(q.get("hi", -1)), int(q.get("col", -1)),
		accept, int(q.get("row", -1)))
	if ok:
		sim._auto_resolve_pending()
	return ok




static func resolve_extra_cost(sim: Variant, s: int, accept: bool) -> bool:
	if sim.pending_extra_cost.is_empty() or int(sim.pending_extra_cost.get("side", -1)) != s:
		return false
	var q: Dictionary = sim.pending_extra_cost.duplicate(true)
	sim.pending_extra_cost = {}
	sim.pending_haste_choice = {}
	# 「消耗一个增益」作为额外费用：人类要自己选消耗谁的（荣耀召唤）。
	# 多个候选时插一层浮层，选定后再真正进入支付/打出流程。
	var spec_q: Dictionary = q.get("spec", {}) as Dictionary
	if accept and int(spec_q.get("consume_gain", 0)) > 0 \
			and sim.ui_reactions and not sim._ai_side_of(s) and not sim._ai_decides(s) \
			and sim.pending_target.is_empty():
		var gain_cands: Variant = sim._gain_units(s)
		if gain_cands.size() > 1:
			var g_opts: Array = []
			var g_acts: Array = []
			for gu in gain_cands:
				g_opts.append("消耗「%s」的 [增益]（%d[S]）" % [
					sim.card_name(String(gu["cid"])), sim._eff_might(gu)])
				g_acts.append({"type": "extra_cost_gain_pick", "uid": int(gu["uid"]),
					"q": q.duplicate(true)})
			g_opts.append("取消支付（按基础费用结算）")
			g_acts.append({"type": "extra_cost_gain_cancel", "q": q.duplicate(true)})
			sim.pending_target = {"side": s, "kind": "choice",
				"cid": String(q.get("cid", "")), "src_uid": -1,
				"title": "选择消耗谁的 [增益]？",
				"description": "「%s」可以选择消耗一个增益作为额外费用；若如此做，则无视此法术的费用。" % sim.card_name(String(q.get("cid", ""))),
				"options": g_opts, "option_actions": g_acts}
			sim.log_line("%s：%s → 选择消耗谁的 [增益]" % [
				sim.side_name(s), sim.card_name(String(q.get("cid", "")))], "sys")
			sim.changed.emit()
			return true
	return sim._resume_extra_cost(s, q, accept, -1)




static func _resume_extra_cost(sim: Variant, s: int, q: Dictionary, accept: bool, gain_uid: int = -1) -> bool:
	var via = String(q.get("via", "play_card"))
	var spec: Dictionary = (q.get("spec", {}) as Dictionary).duplicate(true)
	if gain_uid >= 0:
		spec["gain_uid"] = gain_uid
	q["spec"] = spec
	if via == "react":
		# 链上 [反应]：付款由 cycle_react 的入链付款处执行，这里只记决定并回到响应窗。
		# 不走 extra_cost_decision（那是 play_card 的口径，会把决定串到之后的普通打出）。
		sim._react_extra_decision = {"cid": String(q.get("cid", "")),
			"hi": int(q.get("hi", -1)), "paid": accept}
		if gain_uid >= 0:
			sim._react_extra_decision["gain_uid"] = gain_uid
		if not accept:
			sim.log_line("  「%s」：选择不支付额外费用 → 按正常费用结算" % [
				sim.card_name(String(q.get("cid", "")))], "sys")
			# 不在这里置 extra_cost_declined_cid：cycle_react 开头还会用它校验一次
			# 普通费用；放弃的校验由 cycle_react 内的临时标记完成。
		return sim.cycle_react(s, int(q.get("hi", -1)))
	if accept:
		# 支付延后到 play_card 的「已决定」分支里做：必须先让 can_play 通过费用校验，
		# 再扣增益。否则「消耗一个增益 → 无视此法术费用」（荣耀召唤）在扣掉增益后
		# extra_cost_affordable 变 false，重进 play_card 时被「法力不足」拦下 ——
		# 增益白吃、牌还在手里。
		sim.extra_cost_decision = {"cid": String(q.get("cid", "")), "paid": true,
			"pay_later": true}
		if gain_uid >= 0:
			sim.extra_cost_decision["gain_uid"] = gain_uid
	else:
		sim.log_line("  「%s」：选择不支付额外费用 → 按基础效果结算" % [
			sim.card_name(String(q.get("cid", "")))], "sys")
		sim.extra_cost_decision = {"cid": String(q.get("cid", "")), "paid": false}
		# 「无视费用」类额外费用被放弃后，本次必须按正常费用校验；
		# 付不起时 play_card 会直接失败，牌留在手里。
		sim.extra_cost_declined_cid = String(q.get("cid", ""))
	if via == "gear_t":
		return sim.activate_gear(int(q.get("gear_uid", -1)), s)
	return sim.play_card(int(q.get("hi", -1)), int(q.get("col", -1)),
		bool(q.get("haste_pay", false)), int(q.get("row", -1)))




static func _preplay_max_discount(sim: Variant, s: int, cid: String) -> int:
	var eff: Variant = sim.eff_of(cid)
	if bool(eff.get("prepay_consume_gains_any", false)):
		var n = 0
		for u in sim.units:
			if int(u["side"]) == s:
				n += int(u.get("gain", 0))
		return n
	if bool(eff.get("prepay_destroy_friends_any", false)):
		var n2 = 0
		for u in sim.units:
			if int(u["side"]) == s:
				n2 += 1
		for g in (sim.gear[s] as Array):
			if int((g as Dictionary).get("host_uid", -1)) < 0:
				n2 += 1
		return n2
	return 0




static func _open_preplay_choice(sim: Variant, s: int) -> void:
	if sim.preplay_choice.is_empty():
		return
	var cid: Variant = String(sim.preplay_choice.get("cid", ""))
	var eff: Variant = sim.eff_of(cid)
	var opts: Array = []
	var acts: Array = []
	if bool(eff.get("prepay_consume_gains_any", false)):
		var total: Variant = sim._preplay_max_discount(s, cid)
		for n in range(total + 1):
			opts.append("消耗 %d 个 [增益]（费用 -%d）" % [n, n])
			acts.append({"type": "preplay_gain", "n": n, "s": s})
	else:
		# 莱卓斯：逐个选择要摧毁的友方单位/装备，可随时完成
		for u in sim.units:
			if int(u["side"]) != s:
				continue
			opts.append("摧毁友方单位「%s」" % sim.card_name(String(u["cid"])))
			acts.append({"type": "preplay_destroy", "uid": int(u["uid"]),
				"unit": true, "s": s})
		for g in (sim.gear[s] as Array):
			if int((g as Dictionary).get("host_uid", -1)) < 0:
				opts.append("摧毁友方装备「%s」" % sim.card_name(String((g as Dictionary)["cid"])))
				acts.append({"type": "preplay_destroy", "uid": int((g as Dictionary)["uid"]),
					"unit": false, "s": s})
		opts.append("完成选择（已选 %d 个）" % int(sim.preplay_discount[s]))
		acts.append({"type": "preplay_done", "s": s})
		opts.append("取消打出")
		acts.append({"type": "preplay_cancel", "s": s})
	sim.pending_target = {"side": s, "kind": "choice", "cid": cid, "src_uid": -1,
		"options": opts, "option_actions": acts,
		"title": "打出「%s」：额外费用选择" % sim.card_name(cid)}
	sim.log_line("%s「%s」：选择额外费用（%s）" % [
		sim.side_name(s), sim.card_name(cid), "消耗增益" if bool(
			eff.get("prepay_consume_gains_any", false)) else "摧毁友方单位"], "sys")




static func _resume_preplay(sim: Variant, s: int) -> void:
	var pc: Variant = sim.preplay_choice
	sim.preplay_choice = {}
	if pc.is_empty():
		return
	var cid = String(pc.get("cid", ""))
	var hand: Array = sim.ps[s]["hand"]
	var hi = hand.rfind(cid)
	if hi < 0:
		sim.preplay_decided[s] = false
		sim.preplay_discount[s] = 0
		return
	sim.play_card(hi, int(pc.get("col", -1)), bool(pc.get("haste", false)),
		int(pc.get("row", -1)))
	sim.preplay_decided[s] = false
	sim.preplay_discount[s] = 0




static func play_card(sim: Variant, hi: int, col: int, haste_pay: bool = false, row: int = -1,
		allow_uncontrolled_bf: bool = false) -> bool:
	return sim.BATTLE_PLAY.play_card(sim, hi, col, haste_pay, row, allow_uncontrolled_bf)




static func _play_card_impl(sim: Variant, hi: int, col: int, haste_pay: bool = false, row: int = -1,
		allow_uncontrolled_bf: bool = false) -> bool:
	return sim.BATTLE_PLAY._play_card_impl(sim, hi, col, haste_pay, row, allow_uncontrolled_bf)




static func _on_unit_played_opp_triggers(sim: Variant, owner_side: int, played_uid: int) -> void:
	for vu in sim.units:
		if int(vu["side"]) == owner_side:
			continue
		if not bool(sim.eff_of(String(vu["cid"])).get("on_opp_unit_play_stun", false)):
			continue
		if sim.bf_of(int(vu["col"]), int(vu["row"])) < 0:
			continue
		sim._apply_opp_stun(int(vu["side"]), String(vu["cid"]), played_uid)
		break




static func _apply_opp_stun(sim: Variant, vex_side: int, vex_cid: String, played_uid: int) -> void:
	var played: Variant = sim.unit_by_id(played_uid)
	if played.is_empty():
		return
	played["stunned"] = true
	played["move_locked_turn"] = sim.turn
	sim.log_line("  「%s」：对手打出单位「%s」→ 眩晕该单位，本回合无法移动" % [
		sim.card_name(vex_cid), sim.unit_name(played)], "bad")
	sim.legend_trigger("stun_enemy", 1 - vex_side, {"uid": played_uid})




static func _opp_has_unit_play_stun(sim: Variant, by_side: int) -> bool:
	for vu in sim.units:
		if int(vu["side"]) == by_side:
			continue
		if not bool(sim.eff_of(String(vu["cid"])).get("on_opp_unit_play_stun", false)):
			continue
		if sim.bf_of(int(vu["col"]), int(vu["row"])) >= 0:
			return true
	return false




static func _objects_here(sim: Variant, bf: int) -> Array:
	var out: Array = []
	for u in sim.units:
		if sim.bf_of(int(u["col"]), int(u["row"])) == bf:
			out.append({"kind": "unit", "uid": int(u["uid"]),
				"side": int(u["side"]),
				"label": "「%s」%d[S]（%s）" % [sim.unit_name(u), sim._eff_might(u),
					sim.side_name(int(u["side"]))]})
	for gsd in range(2):
		for cand in (sim.gear[gsd] as Array):
			var g: Dictionary = cand
			if not sim._gear_is_here(g, bf):
				continue
			out.append({"kind": "gear", "uid": int(g["uid"]), "side": gsd,
				"label": "装备「%s」（%s）" % [
					sim.card_name(String(g["cid"])), sim.side_name(gsd)]})
	return out




static func _gear_is_here(sim: Variant, g: Dictionary, bf: int) -> bool:
	var host: Variant = sim.unit_by_id(int(g.get("host_uid", -1)))
	if not host.is_empty():
		return sim.bf_of(int(host["col"]), int(host["row"])) == bf
	if bool(g.get("deployed", false)):
		return int(g.get("bf", -1)) == bf
	# 未贴附、未部署的装备留在装备区（视为基地）。
	return bf == -1




static func _object_by_kind(sim: Variant, kind: String, uid: int) -> Dictionary:
	if kind == "gear":
		return sim._gear_by_uid(uid)
	return sim.unit_by_id(uid)




static func _offer_ambush_flip_empower(sim: Variant, s: int, src_uid: int, bf: int) -> void:
	var objs: Variant = sim._objects_here(bf)
	if objs.is_empty():
		sim.log_line("  「旋风武者」：此处没有物体 → 强化跳过", "sys")
		return
	if sim._human_controls(s):
		var opts: Array = []
		var acts: Array = []
		for o_v in objs:
			var o: Dictionary = o_v
			opts.append(String(o["label"]))
			acts.append({"type": "ambush_flip_empower", "s": s,
				"kind": String(o["kind"]), "uid": int(o["uid"])})
		opts.append("不强化")
		acts.append({"type": "skip"})
		sim.pending_target = {"side": s, "kind": "choice", "cid": "ven-099-166",
			"src_uid": src_uid,
			"title": "旋风武者：选择要强化的物体（回合结束时解除）",
			"description": "可选择此处任意物体（含敌方）；不选则跳过。",
			"options": opts, "option_actions": acts}
		sim.log_line("%s：「旋风武者」翻出 → 选择强化此处的物体" % sim.side_name(s), "sys")
		sim.changed.emit()
		return
	# AI：只强化友方、且词条含 [强化] / [已强化] 收益的物体；没有就跳过。
	var best: Dictionary = {}
	var best_score = 0
	for o_v in objs:
		var o: Dictionary = o_v
		if int(o["side"]) != s:
			continue
		var obj: Variant = sim._object_by_kind(String(o["kind"]), int(o["uid"]))
		if obj.is_empty():
			continue
		var kw: Variant = sim.kw_of(obj)
		var score = 0
		if kw.has("empower_cost") or kw.has("on_empowered") \
				or kw.has("on_empower_at") or kw.has("on_empowered_text"):
			score += 20
		if String(o["kind"]) == "unit":
			score += sim._eff_might(obj)
		if score > best_score:
			best_score = score
			best = obj
	if best.is_empty():
		sim.log_line("  「旋风武者」：没有值得强化的友方物体 → 跳过", "sys")
		return
	sim.do_empower(s, best, true)




static func hero_for_side(sim: Variant, s: int) -> Dictionary:
	if s >= 0 and s < sim.hero_side.size():
		return sim.hero_side[s] as Dictionary
	return {}




static func hero_block_reason(sim: Variant, s: int) -> String:
	var hs: Dictionary = sim.hero_for_side(s)
	if hs.is_empty():
		return "未配置同名英雄"
	if bool(sim.hero_played[s]):
		return "本局英雄已上场"
	var cid = String(hs.get("id", ""))
	if not sim.cards.has(cid):
		return "英雄卡数据缺失"
	return sim.play_block_reason(s, cid)




static func play_hero(sim: Variant, col: int, s: int = -1, row: int = -1, haste_pay: bool = false) -> bool:
	var sd = s
	if sd < 0:
		sd = sim.side
	if sim.phase != "MAIN" or sim.winner != -1 or bool(sim.play_ban[sd]):
		return false
	if sim.hero_block_reason(sd) != "":
		return false
	var hs: Dictionary = sim.hero_for_side(sd)
	var cid = String(hs.get("id", ""))
	if col == sim.RIFT or col < 0 or col >= sim.W:
		return false
	var c: Dictionary = sim.cards[cid]
	# 英雄默认落基地；直接落战场与手牌单位同一口径（open_bf_cells）：
	#   己方控制 / 开放战场 / [伏击]（有己方单位的战场）/ 雷恩加尔（有敌方单位）/
	#   正在进攻的战场 等；落岩之径这类「单位无法被打出到此处」的战场一律排除。
	var land_row: int = sim.DEPLOY[sd]
	# 只有「明确点战场格」才尝试落战场。row 是基地/部署行时（玩家点基地），
	# 即使 col 恰好是战场列也必须落基地——否则 _on_base_zone 传进来的
	# _first_deploy_col 落在 0..2 / 4..6 时会把英雄误送到已控制的战场。
	var want_bf: Variant = row == sim.BF_ROW or (row < 0 and (col <= 2 or col >= 4))
	if want_bf:
		var hb: Variant = sim.bf_of(col, sim.BF_ROW)
		if hb >= 0:
			var allowed = false
			for cell_ok in sim.open_bf_cells(sd, cid):
				if int(cell_ok["r"]) == sim.BF_ROW and sim.bf_of(int(cell_ok["c"]), sim.BF_ROW) == hb:
					allowed = true
					break
			if allowed:
				land_row = sim.BF_ROW
			else:
				sim.log_line("该战场不是英雄的合法落点（未控制 / 无友方单位可 [伏击] / 单位禁落）→ 英雄改为落到基地：%s" % sim.bf_label(hb), "sys")
	# [急速] 英雄（卡莎 4 费等）：与手牌单位同一套口径——可选额外支付
	# 「1 法力 + 1 枚对应色符能」，以活跃状态进场。
	var hcost: Variant = sim.haste_extra_cost(sd, cid)
	var haste: Variant = bool(sim.eff_of(cid).get("haste", false)) and haste_pay
	if haste and not sim.can_pay_haste(sd, cid):
		haste = false
	var extra_energy = int(hcost["energy"]) if haste else 0
	var pay_c: Dictionary = c
	if haste and int(hcost["power"]) > 0:
		pay_c = c.duplicate(true)
		pay_c["power"] = int(c.get("power", 0)) + int(hcost["power"])
		if int(c.get("power", 0)) == 0:
			pay_c["power_domain"] = String(hcost["power_domain"])
	# 额外费用直接并进这次 spend_runes（与手牌单位 play_card 同口径；
	# 单独再 spend_runes({energy:1}) 会因为拿不到卡 id 而算成 0 费）。
	var pay: Dictionary = sim.spend_runes(sd, pay_c, extra_energy)
	if haste and (extra_energy > 0 or int(hcost["power"]) > 0):
		var htxt = " + [急速]额外 %d 法力" % extra_energy
		if int(hcost["power"]) > 0:
			htxt += " + %d 枚%s符能" % [int(hcost["power"]),
				sim.domain_label(String(hcost["power_domain"]))]
		sim.log_line("%s 「%s」%s → 以活跃状态进场" % [
			sim.side_name(sd), sim.card_name(cid), htxt], "good")
	sim._pay_return_gear_cost(sd, cid)
	# 熔浆巨龙等光环：友方以活跃状态进场
	var active = haste
	for u in sim.units:
		if int(u["side"]) == sd and sim.eff_of(String(u["cid"])).get("aura_active_entry", false):
			active = true
			break
	# 传奇「放逐之刃」：从英雄槽打出到所控制战场的单位同样以活跃状态进场。
	# 英雄槽走的是独立 play_hero 路径，漏了这一步会让「锐雯」等英雄白丢传奇加成。
	if not active and sim._legend_is("rad-173-167", sd):
		var lb: Variant = sim.bf_of(col, land_row)
		if lb >= 0 and sim.control[lb] == sd:
			sim.log_line("  传奇「放逐之刃」：%s 从英雄槽打出到受控战场 → 以活跃状态进场" % [
				sim.card_name(cid)], "good")
			active = true
	var new_uid: Variant = sim.uid_seq
	sim.units.append({
		"uid": new_uid, "cid": cid, "side": sd, "col": col, "row": land_row,
		"exhausted": not active, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": c
	})
	sim.uid_seq += 1
	sim.hero_played[sd] = true
	# 英雄槽打出同样走飞卡动画（双方一致，维护者 2026-11-16）
	if sim.ui_reactions:
		sim.fx_push("unit_play", {"side": sd, "cid": cid,
			"col": col, "row": land_row})
	sim.apply_on_play(sd, c, new_uid)
	sim._on_unit_played_gear_triggers(sd, new_uid)
	# 英雄以 5[S]+ 从英雄槽进场同样要问「无双剑姬」。
	sim._scan_strong_units()
	var cost_txt = "法力 %d（符文 / 法力池）" % int(pay["energy"])
	if int(pay["power"]) > 0:
		cost_txt += " + 符能 %d（回收 %d 枚%s符文回符文牌库底）" % [
			int(pay["power"]), int(pay["recycled"]), sim.domain_label(String(pay["domain"]))]
	sim.log_line("%s 从英雄槽打出「%s」于 (%d,%d) · %s · 战力 %d · 移速 %d 格 · %s" % [
		sim.side_name(sd), sim.card_name(cid), col, land_row, cost_txt,
		int(c.get("might", 0)), int(c.get("move", 1)),
		"活跃进场" if active else "进场休眠"], "good")
	if land_row == sim.BF_ROW:
		var bf: Variant = sim.bf_of(col, land_row)
		var was_ctrl: int = int(sim.control[bf])
		sim.recompute_control()
		if was_ctrl == sd:
			sim.log_line("  英雄增援己方控制的战场 %s（不重复计征服分）" % sim.bf_label(bf), "")
		else:
			sim.log_line("  打出到开放战场 %s" % sim.bf_label(bf), "")
			if sim.control[bf] == sd:
				sim.try_score(sd, bf, "conquer")
	sim.unit_played_this_turn[sd] = int(sim.unit_played_this_turn[sd]) + 1
	sim._note_card_played(sd, cid)
	sim._trigger_second_card_play(sd)
	sim.recompute_control()
	sim.changed.emit()
	return true




static func play_spell(sim: Variant, hi: int, s: int = -1, echo: bool = false) -> bool:
	if not sim.ui_reactions:
		return sim._play_spell_action_impl(hi, s, echo)
	sim._fepr_enter(sim.FeprStage.CONFIRM)
	var ok: Variant = sim._play_spell_action_impl(hi, s, echo)
	sim._fepr_exit()
	return ok




static func _play_spell_action_impl(sim: Variant, hi: int, s: int = -1, echo: bool = false) -> bool:
	var sd = s
	if sd < 0:
		sd = sim.side
	if sim.phase != "MAIN" or sim.winner != -1 or bool(sim.play_ban[sd]) or bool(sim.spell_ban[sd]):
		return false
	if not sim.pending_target.is_empty() or not sim.pending_discard.is_empty():
		return false
	if not sim.pending_counter.is_empty():
		return false
	# 新的一次施放开始：世界之壳的全局无视法盾标记只属于上一次施放。
	sim._cast_shield_ignore = false
	sim.last_cast_countered = false
	var hand: Array = sim.ps[sd]["hand"]
	if hi < 0 or hi >= hand.size():
		return false
	var cid = String(hand[hi])
	if not sim.is_spell(cid):
		return false
	# 完整结算链循环（338.1.a）：响应窗中优先行动权玩家打出符合时机的法术
	#（闭环：[反应]；法术对决开环：[迅捷]/[反应]）。合法性由 cycle_react 校验。
	if not sim.pending_counter.is_empty():
		return sim.cycle_react(sd, hi)
	# 反制牌只能在反应窗口中使用，不能当作普通法术主动打出。
	if sim.COUNTER_SPELLS.has(cid):
		sim.log_line("%s「%s」：[反应] 反制牌只能在对手打出法术时响应使用" % [
			sim.side_name(sd), sim.card_name(cid)], "sys")
		return false
	if sim.play_block_reason(sd, cid) != "":
		return false
	# 法术的「强制额外费用」（牺牲：摧毁一名友方 5[S]+ 单位）：
	# play_block_reason 已校验可支付，但之前 play_spell 没有真正支付 → 牺牲白嫖了抽牌+符文。
	var ec_sp: Dictionary = sim.all_kw_of(cid).get("extra_cost", {})
	if not ec_sp.is_empty() and not bool(ec_sp.get("optional", false)):
		var sp_deferred_destroy: Array = []
		if not sim.pay_extra_cost(sd, ec_sp, -1, true, sp_deferred_destroy):
			sim.log_line("%s「%s」：额外费用支付失败 → 取消施放" % [
				sim.side_name(sd), sim.card_name(cid)], "sys")
			return false
		if not sp_deferred_destroy.is_empty():
			sim.play_extra["deferred_destroy_uids"] = sp_deferred_destroy.duplicate()
			sim.play_extra["deferred_destroy_cid"] = cid
		sim.play_extra["extra_paid"] = true
		sim.last_play_extra["extra_paid"] = true
	# [回响]：支付额外费用后，本法术效果额外结算一次（不是再次支付整张牌的费用）。
	# 先整体校验，避免付了基础费用才发现付不起回响。
	if echo and sim._echo_cost_of(cid, sd).is_empty():
		sim.log_line("%s「%s」：该法术没有[回响] → 普通施放" % [
			sim.side_name(sd), sim.card_name(cid)], "sys")
		echo = false
	elif echo and not sim._echo_affordable(sd, cid):
		sim.log_line("%s「%s」：[回响] 额外费用不足，改为普通施放" % [
			sim.side_name(sd), sim.card_name(cid)], "sys")
		echo = false
	# 指向类法术：没有合法目标就不能打出（不支付费用）。
	var pre_req: Variant = sim._prechain_spec_for_ops((sim.spell_of(cid).get("ops", []) as Array), cid)
	if not pre_req.is_empty():
		var pt_req: Dictionary = (pre_req["pt"] as Dictionary).duplicate(true)
		pt_req["side"] = sd
		pt_req["kind"] = String(pre_req["kind"])
		if not sim._prechain_has_candidate(sd, -1, pt_req):
			sim.log_line("%s 「%s」：没有合法目标 → 不能打出" % [sim.side_name(sd), sim.card_name(cid)], "sys")
			return false
	var c: Dictionary = sim.cards[cid]
	# 「取消释放」要能完整返还：付款前存一份可恢复的资源快照。
	var refund_snap = {
		"runes": (sim.ps[sd]["rune_field"] as Array).duplicate(true),
		"spell_mana": int(sim.spell_mana[sd]),
		"spell_power": int(sim.spell_power[sd]),
		"unit_mana": int(sim.unit_mana[sd]),
		"mana_pool": int(sim.mana_pool[sd]),
		"duel_mana_pool": int(sim.duel_mana_pool[sd]),
		"power_pool": (sim.power_pool[sd] as Dictionary).duplicate(true),
		"next_spell_discount": int(sim.next_spell_discount[sd]),
		"next_card_discount": (sim.next_card_discount[sd] as Dictionary).duplicate(true),
		"power_spent_this_turn": int(sim.power_spent_this_turn[sd]),
		"stat_power_paid": int(sim.stat_power_paid),
		"stat_runes_recycled": int(sim.stat_runes_recycled),
	}
	var pay: Dictionary = sim.spend_runes(sd, c)
	sim.last_play_extra["sandswept_cid"] = cid
	sim.last_play_extra["sandswept_refunded"] = false
	sim._pay_return_gear_cost(sd, cid)
	# FAQ 5：法力/符能付完后再执行通用「摧毁友方单位」额外费用。
	sim._resolve_deferred_destroy_cost(sd, cid)
	sim._resolve_deferred_extra_destroy_cost(sd, cid)
	var echo_pay = {}
	if echo:
		echo_pay = sim._pay_spell_echo(sd, cid, hi)
		if echo_pay.is_empty():
			sim.log_line("%s「%s」：[回响] 额外费用支付失败，改为普通施放" % [
				sim.side_name(sd), sim.card_name(cid)], "sys")
			echo = false
	hand.remove_at(hi)
	# 「放逐此牌」：放逐即移出游戏，不进废牌堆（时间扭曲等）。
	if bool(sim.spell_of(cid).get("banish_on_resolve", false)):
		sim.log_line("  「%s」于结算后放逐（不进废牌堆）" % sim.card_name(cid), "sys")
	else:
		sim._trash_add(sd, cid)
	var cost_txt = "法力 %d（符文 / 法力池）" % int(pay["energy"])
	if int(pay["power"]) > 0:
		cost_txt += " + 符能 %d（回收 %d 枚%s符文回符文牌库底）" % [
			int(pay["power"]), int(pay["recycled"]), sim.domain_label(String(pay["domain"]))]
	if echo:
		cost_txt += " · [回响] 额外支付 %s" % sim._cost_desc([echo_pay])
	sim.log_line("%s 打出法术「%s」· %s" % [sim.side_name(sd), sim.card_name(cid), cost_txt], "good")
	if int(sim.next_spell_discount[sd]) > 0:
		sim.log_line("  [狂暴龙怪] 法术减费 -%d 已生效" % int(sim.next_spell_discount[sd]), "sys")
		sim.next_spell_discount[sd] = 0
	# 指向类法术（玩家侧）：先选目标 → 再入链；AI 侧仍走旧时序。
	if sim.ui_reactions and sim.prechain_spells_ui:
		var pre_sp: Variant = sim._prechain_spec_for_ops((sim.spell_of(cid).get("ops", []) as Array), cid)
		if not pre_sp.is_empty():
			var pt_sp: Dictionary = (pre_sp["pt"] as Dictionary).duplicate(true)
			pt_sp["side"] = sd
			pt_sp["kind"] = String(pre_sp["kind"])
			pt_sp["cid"] = cid
			pt_sp["prechain"] = true
			pt_sp["prechain_extra"] = (pre_sp["extra"] as Dictionary).duplicate(true)
			pt_sp["title"] = String(pre_sp["title"])
			if sim._prechain_has_candidate(sd, -1, pt_sp):
				sim._pending_spell_cast = {"cid": cid, "paid": int(pay["energy"]),
					"echo": echo, "side": sd, "refund": refund_snap}
				if String(pt_sp.get("kind", "")) == "gear_target":
					var gsel: Array = sim._all_gears_for_scope(sd,
						String(pt_sp.get("gear_scope", "any")))
					var gopts: Array = []
					var gacts: Array = []
					for gsel_g in gsel:
						var gsel_d: Dictionary = gsel_g
						gopts.append("「%s」%s%s" % [
							sim.card_name(String(gsel_d.get("cid", ""))),
							"（你的）" if int(gsel_d.get("side", -1)) == sd else "（对手的）",
							"（已装配）" if int(gsel_d.get("host_uid", -1)) >= 0 else ""])
						gacts.append({"type": "prechain_gear",
							"uid": int(gsel_d.get("uid", -1)), "s": sd})
					sim.pending_target = {"side": sd, "kind": "choice", "cid": cid,
						"src_uid": -1, "options": gopts,
						"option_actions": gacts,
						"title": "选择一件装备作为目标"}
					sim.log_line("%s「%s」：上链前先选择装备目标" % [
						sim.side_name(sd), sim.card_name(cid)], "sys")
					return true
				sim.pending_target = pt_sp
				return true
	# [反应] 窗口：对手可在效果结算前无效化本法术。
	if sim._open_counter_window(sd, cid, int(pay["energy"]), "play_spell", echo):
		return true
	sim._continue_play_spell(sd, cid, int(pay["energy"]), echo)
	return true




static func _continue_play_spell(sim: Variant, s: int, cid: String, paid_energy: int, echo: bool,
		confirm_side: int = -1) -> void:
	# 确认者（原施法者）与结算控制者可能不同（灵魂折镜夺取控制权）：
	# FAQ 36：拉文布鲁姆学生按「你控制的法术结算」触发（用 s）；
	# 攻城锤/鼓舞按「谁完成了确认」统计（用 confirm_side）。
	var conf_s = confirm_side if confirm_side >= 0 else s
	var gate_echo: Variant = int(sim.next_spell_echo[s]) > 0
	if gate_echo:
		sim.next_spell_echo[s] = 0
		sim.log_line("  「预时之门」：本回合下一个法术获得 [回响]（需选择性支付）", "good")
	# 邪鸦魔典：本次法术继承「下一个法术」的伤害加成。
	sim.cast_spell_damage_plus[s] = int(sim.next_spell_damage_plus[s])
	sim.next_spell_damage_plus[s] = 0
	# 指向装备的法术：没有人类预选目标时（AI / 无交互）在结算前自动选定，
	# 让效果与链项记录的目标一致。
	if sim._prechain_gear_uid < 0 and sim._first_gear_prechain_op(cid) != "":
		sim._prechain_gear_uid = sim._gear_prechain_auto_uid(s, cid)
	# 预时之门只授权「可支付的回响」；真正重复结算必须已在 echo 路径付过费用，
	# 不再用 gate_echo 免费重复（FAQ 143-144）。
	sim.spell_echo_this_cast = echo
	sim.spell_echo_suppress = false
	# UNL 第 14 批：本次施放重新开始统计「此法术已造成伤害次数」（曼舞手雷）
	sim.spell_damage_hits[cid] = 0
	sim._apply_spell(s, cid)
	sim.spell_echo_this_cast = false
	sim._on_spell_cast_triggers(s, cid, paid_energy)
	sim.spell_played_this_turn[conf_s] = int(sim.spell_played_this_turn[conf_s]) + 1
	sim._note_card_played(conf_s, cid)
	sim._trigger_second_card_play(conf_s)
	sim._prechain_gear_uid = -1
	sim._chain_tick()   # 340：链上法术结算完成 → 继续后续判定（340.2/340.4）
	sim.changed.emit()




static func _bounce_to_hand(sim: Variant, t: Dictionary) -> void:
	var owner: Variant = sim.unit_owner(t)
	for ch in sim.units:
		if int(ch["uid"]) == int(t["uid"]):
			sim.units.erase(ch)
			break
	(sim.ps[owner]["hand"] as Array).append(String(t["cid"]))
	sim.log_line("「%s」被返回其所属手牌" % sim.card_name(String(t["cid"])), "good")




static func _retreat_friendly_bf(sim: Variant, s: int, bf: int, cid: String = "") -> void:
	var n = 0
	for u in sim.units:
		if int(u["side"]) != s:
			continue
		if sim.bf_of(int(u["col"]), int(u["row"])) != bf:
			continue
		sim.place_unit(u, sim.LOC_BASE)
		n += 1
	sim.log_line("%s「%s」：%d 名友方单位从战场 %s 移回基地" % [
		sim.side_name(s), sim.card_name(cid), n, sim.bf_label(bf)], "good")
	sim.changed.emit()




static func _return_unit_to_hand(sim: Variant, u: Dictionary) -> void:
	var us = int(u["side"])
	var uid = int(u["uid"])
	var rb_bf: Variant = sim.bf_of(int(u.get("col", -1)), int(u.get("row", -1)))
	# 鬼影湾：此处单位返回手牌时，其控制者可支付 [1] 召出 1 枚休眠符文。
	if rb_bf >= 0 and sim.bf_id(rb_bf) == "unl-214-219" \
			and sim._cost_affordable(us, {"energy": 1}):
		sim._pay_single(us, {"energy": 1})
		sim.channel_exhausted_rune(us, 1)
		sim.log_line("  「鬼影湾」：单位返回手牌 → 支付 [1] 召出 1 枚休眠符文", "good")
	sim.detach_gear_of(uid)
	for ch in sim.units:
		if int(ch["uid"]) == uid:
			sim.units.erase(ch)
			break
	(sim.ps[sim.unit_owner(u)]["hand"] as Array).append(String(u["cid"]))
	sim._revert_stolen_gear(uid)
	sim.log_line("「%s」返回其所属手牌" % sim.card_name(String(u["cid"])), "good")




static func _revert_stolen_gear(sim: Variant, uid: int) -> void:
	for si in range(2):
		for gg in (sim.gear[si] as Array).duplicate():
			var g = gg as Dictionary
			if int(g.get("temp_owner_uid", -1)) != uid:
				continue
			var to = 1 - si
			(sim.gear[si] as Array).erase(g)
			g["side"] = to
			g["temp_owner_uid"] = -1
			g["host_uid"] = -1
			sim._gear_attach_gen += 1
			(sim.gear[to] as Array).append(g)
			sim.log_line("  「%s」：来源单位离场 → 控制权归还" % sim.card_name(String(g["cid"])), "sys")




static func _gear_destroy_score(sim: Variant, g: Dictionary, s: int) -> float:
	var gs = int(g.get("side", -1))
	var cid = String(g.get("cid", ""))
	var c: Dictionary = sim.cards.get(cid, {})
	if c.is_empty() or cid == "coin_token":
		return -1e9
	var eff: Variant = sim.eff_of(cid)
	var v = float(int(c.get("energy", 0))) + float(int(c.get("might", 0))) * 0.5
	if bool(eff.get("equip", false)):
		v += 2.0
	var host: Variant = sim.unit_by_id(int(g.get("host_uid", -1)))
	if not host.is_empty():
		v += 2.0 + float(sim._eff_might(host)) * 0.4
		if not bool(host.get("exhausted", false)):
			v += 2.0
		var hb: Variant = sim.bf_of(int(host.get("col", -1)), int(host.get("row", -1)))
		if hb >= 0:
			v += 2.0
			if not sim.units_in_bf(1 - gs, hb).is_empty():
				v += 3.0
	var has_ability = not (eff.get("gear_t", {}) as Dictionary).is_empty() \
		or not (eff.get("add_active", {}) as Dictionary).is_empty()
	if has_ability:
		v += 1.5
		if bool(g.get("exhausted", false)):
			v -= 1.0
	if String(c.get("name", "")).contains("印"):
		v -= 4.0
	if not (eff.get("deathknell", {}) as Dictionary).is_empty():
		v -= 3.0
	if gs == s:
		v = -v - 2.0
		if not (eff.get("deathknell", {}) as Dictionary).is_empty():
			v += 8.0
	else:
		# 摧毁敌方装备 → 对方打出 1 枚休眠金币 [A]，略抵消收益。
		v -= 1.0
	return v




static func _pick_gear_to_destroy(sim: Variant, s: int) -> Dictionary:
	var best = {}
	var best_v = -1e9
	for g_v in sim._all_gears_for_scope(s, "any"):
		var g: Dictionary = g_v
		var v: Variant = sim._gear_destroy_score(g, s)
		if v > best_v:
			best_v = v
			best = g
	return best




static func _destroy_gear_then_coin(sim: Variant, s: int, cid: String, gu: int) -> void:
	var tg: Variant = sim._any_gear_by_uid(gu)
	if tg.is_empty():
		sim.log_line("%s「%s」：所选装备已失效 → 效果落空" % [
			sim.side_name(s), sim.card_name(cid)], "sys")
		return
	var tside = int(tg.get("side", 0))
	sim._destroy_gear_by_uid(gu)
	sim.deploy_coin(tside, false)
	sim.log_line("%s「%s」：摧毁装备 → 其控制者%s打出休眠「金币」" % [
		sim.side_name(s), sim.card_name(cid), sim.side_name(tside)], "good")




static func _destroy_gear_by_uid(sim: Variant, gu: int) -> void:
	for side in range(2):
		for i in range((sim.gear[side] as Array).size()):
			if int((sim.gear[side] as Array)[i]["uid"]) == gu:
				var g: Dictionary = (sim.gear[side] as Array)[i]
				var g_cid = String(g["cid"])
				var g_eff: Dictionary = sim.eff_of(g_cid)
				# 同步从「部署」数组移除，避免留下指向已摧毁装备的悬空引用
				var g_bf_d = int(g.get("bf", -1))
				if g_bf_d >= 0 and g_bf_d < sim.deployed.size():
					(sim.deployed[g_bf_d] as Array).erase(g)
				sim._restore_gear_copy(g)
				(sim.gear[side] as Array).remove_at(i)
				if sim.cards.has(g_cid):
					sim._trash_add(side, g_cid)
				sim.log_line("装备「%s」被摧毁" % sim.card_name(g_cid), "bad")
				sim._rad_hook("on_gear_destroyed", side, {"cid": g_cid})
				# 装备的 [绝念]（精灵提灯 / 重力场等）：被摧毁时结算
				var dk_g: Dictionary = g_eff.get("deathknell", {})
				var dk_gops: Array = (dk_g.get("ops", []) as Array) if dk_g is Dictionary else []
				for dk_op in dk_gops:
					if String((dk_op as Dictionary).get("op", "")).begins_with("rad_"):
						sim._apply_rad_op(side, g_cid, dk_op, -1, false)
					else:
						sim._apply_spell(side, g_cid, [dk_op], int(g["uid"]))
				# 废料堆：此牌被打出、弃置或摧毁时 → 抽 1（打出已在 on_play 结算）
				var osd = int(g_eff.get("on_self_destroy_draw", 0))
				if osd > 0:
					sim.draw_cards(side, osd)
					sim.log_line("  「%s」被摧毁 → 抽 %d 张" % [sim.card_name(g_cid), osd], "good")
				# 无主宝藏：此牌离场 → 抽 1，然后召出 1 枚休眠符文
				var olc = int(g_eff.get("on_leave_draw_channel", 0))
				if olc > 0:
					sim.draw_cards(side, olc)
					sim.channel_exhausted_rune(side, 1)
					sim.log_line("  「%s」离场 → 抽 %d 张并召出 1 枚休眠符文" % [
						sim.card_name(g_cid), olc], "good")
				return




static func gear_activate_pay_preview(sim: Variant, gu: int) -> Dictionary:
	var g: Variant = sim._gear_by_uid(gu)
	if g.is_empty():
		return {}
	var gt: Dictionary = (sim.gear_eff_of(g).get("gear_t", {}) as Dictionary)
	if gt.is_empty():
		return {}
	var gs = int(g.get("side", 0))
	var cost: Dictionary = {}
	match String(gt.get("op", "")):
		"power_to_energy", "next_spell_echo":
			cost = {"power_any": 1}
		"recycle_trash_unit_robot":
			# 有可回收的单位才付 [1][C]；否则走「打出一个机器人」分支不收费。
			for tr_c in (sim.ps[gs]["trash"] as Array):
				if sim._is_unit_card(String(tr_c)):
					cost = {"energy": 1, "power": 1, "domain": "order"}
					break
		"draw", "destroy_self":
			# 魄罗佳肴 / 符刃铁砧 [N][C] + 摧毁自身：把 extra_cost 里的法力/符能
			# 暴露给手动支付页，点装备才会弹窗让玩家选回收哪枚符文付 [C]。
			# 可疑之书（unempower + [1] 横置产费）不走符能，保持原样。
			var dc: Dictionary = gt.get("extra_cost", {})
			if int(dc.get("power", 0)) > 0 or int(dc.get("power_any", 0)) > 0:
				cost = {"energy": int(gt.get("energy", 0)) + int(dc.get("energy", 0)),
					"power": int(dc.get("power", 0)),
					"power_any": int(dc.get("power_any", 0)),
					"domain": String(dc.get("domain", ""))}
	if cost.is_empty() or not sim._cost_affordable(gs, cost):
		return {}
	return cost




static func activate_gear(sim: Variant, gu: int, s: int = -1) -> bool:
	return sim.BATTLE_GEAR.activate_gear(sim, gu, s)




static func _activate_gear_impl(sim: Variant, gu: int, s: int = -1) -> bool:
	return sim.BATTLE_GEAR._activate_gear_impl(sim, gu, s)




static func _on_unit_played_gear_triggers(sim: Variant, s: int, uid: int = -1) -> void:
	# 大喇叭：本回合接下来三次打出单位 → 各抽 1 张。
	if int(sim.next_unit_draw[s]) > 0:
		sim.next_unit_draw[s] = int(sim.next_unit_draw[s]) - 1
		sim.draw_cards(s, 1)
		sim.log_line("  「大喇叭」：你打出一名单位 → 抽 1 张（剩余 %d 次）" % [
			int(sim.next_unit_draw[s])], "good")
	# 传奇补充表：无极宗师 [等级11][>] 你的单位以活跃状态进场
	if bool(sim.legend_passive("level_aura", false)) and int(sim.xp[s]) >= 11 and uid >= 0:
		var lu0: Variant = sim.unit_by_id(uid)
		if not lu0.is_empty() and bool(lu0.get("exhausted", false)):
			lu0["exhausted"] = false
			sim.log_line("  传奇「%s」[等级11]：「%s」以活跃状态进场" % [
				String(sim.legend.get("name", "传奇")), sim.card_name(String(lu0["cid"]))], "good")
	# 传奇补充表：打出一名单位事件（[强力] 判定按当前有效战力 ≥5）
	var pu: Variant = sim.unit_by_id(uid) if uid >= 0 else {}
	var pu_strong: Variant = not pu.is_empty() and sim._eff_might(pu) >= 5
	var pu_energy = int((pu.get("card", {}) as Dictionary).get("energy", 0)) if not pu.is_empty() else 0
	sim.legend_trigger("play_unit", s, {"uid": uid, "strong": pu_strong, "energy": pu_energy})
	# 泰坦圣祠（RAD-089）：当你打出一名战力高于场上其他所有单位的单位时 →
	# 让此装备休眠，以此抽一张牌（hooks.on_play_strongest）。
	if not pu.is_empty():
		var pu_m: Variant = sim._eff_might(pu)
		var higher = false
		for ou in sim.units:
			if int(ou["uid"]) == uid:
				continue
			if sim._eff_might(ou) >= pu_m:
				higher = true
				break
		if not higher:
			sim._rad_hook("on_play_strongest", s, {"uid": uid})
	# 草包队长：当你打出另一名单位时 → 我本回合 [S]+N
	for au in sim.units:
		if int(au["side"]) != s or int(au["uid"]) == uid:
			continue
		var ab: Variant = int(sim.eff_of(String(au["cid"])).get("on_ally_played_buff_s", 0))
		if ab > 0:
			au["buff_s"] = int(au.get("buff_s", 0)) + ab
			sim.log_line("  「%s」：你打出另一名单位 → 本回合 [S]+%d（现 %d）" % [
				sim.card_name(String(au["cid"])), ab, sim._eff_might(au)], "good")
		if bool(sim.eff_of(String(au["cid"])).get("on_ally_played_grant_gain", false)):
			sim._grant_gain(au)
			sim.log_line("  「%s」：你打出另一名单位 → 获得 [增益]（现 %d）" % [
				sim.card_name(String(au["cid"])), int(au["gain"])], "good")
	# 注：UNL 传奇「傲之追猎者」的「打出一名单位 → 一名单位 [S]+1」由
	# LegendEffects 声明式表（play_unit）统一结算；这里不再重复硬编码，
	# 否则一次打出会 +2（2026-11-20 回归 verify_unl T19）。
	for g in (sim.gear[s] as Array).duplicate():
		var geff: Dictionary = sim.gear_eff_of(g)
		# 除灵结界：当你打出一名单位时，摧毁此牌。
		if bool(geff.get("destroy_self_when_unit_played", false)):
			sim._destroy_gear_by_uid(int((g as Dictionary)["uid"]))
			sim.log_line("  「%s」：你打出一名单位 → 摧毁自身" % [
				sim.card_name(String((g as Dictionary)["cid"]))], "sys")
			continue
		var trig: Dictionary = geff.get("on_play_unit_pay_xp", {})
		if not trig.is_empty():
			var cost: Dictionary = trig.get("cost", {})
			if sim._cost_affordable(s, cost):
				sim._pay_cost(s, cost)
				var n = int(trig.get("xp", 1))
				sim.gain_xp(s, n)
				sim.log_line("  「%s」：你打出一名单位 → 支付 %s，获得 %d 经验" % [
					sim.card_name(String(g["cid"])), sim._cost_desc([cost]), n], "good")
		# UNL 魔法鲜豆：法术对决期间打出单位 → 休眠装备抽 1。
		# 原型没有独立的「法术对决」窗口：按「你打出一名单位时」触发（每回合一次）。这是唯一剩余的时机近似。
		var duel_draw = int(geff.get("spell_duel_unit_draw", 0))
		if duel_draw > 0 and not bool(g.get("exhausted", false)):
			g["exhausted"] = true
			sim.draw_cards(s, duel_draw)
			sim.log_line("  「%s」：你打出一名单位（近似法术对决时机）→ 休眠装备，抽 %d 张" % [
				sim.card_name(String(g["cid"])), duel_draw], "good")




static func _trigger_second_card_play(sim: Variant, s: int) -> void:
	if int(sim.plays_this_turn[s]) != 2:
		return
	for u in sim.units:
		if int(u["side"]) != s:
			continue
		var trig: Dictionary = sim.eff_of(String(u["cid"])).get("on_second_card_play", {})
		if (trig as Dictionary).is_empty():
			continue
		var bs = int((trig as Dictionary).get("buff_s", 0))
		if bs != 0:
			u["buff_s"] = int(u.get("buff_s", 0)) + bs
		if bool((trig as Dictionary).get("ready", false)):
			u["exhausted"] = false
		sim.log_line("  「%s」：本回合第二张牌 → 本回合 [S]+%d 并变为活跃" % [
			sim.card_name(String(u["cid"])), bs], "good")




static func _on_card_discarded(sim: Variant, s: int, cid: String) -> void:
	var od: Dictionary = sim.eff_of(cid).get("on_discard_pay_buff", {})
	if od.is_empty():
		return
	var oe = int(od.get("energy", 0))
	if oe > 0 and not sim._cost_affordable(s, {"energy": oe}):
		sim.log_line("  「%s」被弃置：法力不足 → 不支付 [%d]" % [sim.card_name(cid), oe], "sys")
		return
	if sim._spell_targets(s, false, 0, "own").is_empty():
		sim.log_line("  「%s」被弃置：没有友方单位 → 效果落空" % sim.card_name(cid), "sys")
		return
	if oe > 0:
		sim._pay_single(s, {"energy": oe})
		sim.sync_rune_counters(s)
		sim.log_line("  「%s」被弃置：支付 [%d]" % [sim.card_name(cid), oe], "gold")
	var on = int(od.get("n", 2))
	if sim._ai_decides(s):
		var od_pick: Dictionary = {}
		for od_u in sim.units:
			if int(od_u["side"]) == s \
					and (od_pick.is_empty() or sim._eff_might(od_u) > sim._eff_might(od_pick)):
				od_pick = od_u
		if not od_pick.is_empty():
			od_pick["buff_s"] = int(od_pick.get("buff_s", 0)) + on
			sim.log_line("  「%s」：让「%s」本回合 [S]+%d" % [
				sim.card_name(cid), sim.card_name(String(od_pick["cid"])), on], "good")
	else:
		sim.pending_target = {"side": s, "kind": "buff_s", "src_uid": -1,
			"cid": cid, "spell": true, "n": on, "scope": "own"}
		sim.log_line("  「%s」：选择一名友方单位本回合 [S]+%d" % [sim.card_name(cid), on], "sys")




static func _trigger_discard_ready_buff(sim: Variant, s: int) -> void:
	for u in sim.units:
		if int(u["side"]) != s:
			continue
		var n: Variant = int(sim.eff_of(String(u["cid"])).get("on_discard_ready_buff", 0))
		if n <= 0:
			continue
		u["exhausted"] = false
		u["buff_s"] = int(u.get("buff_s", 0)) + n
		sim.log_line("  「%s」：你弃置手牌 → 变为活跃，本回合 [S]+%d（现 %d）" % [
			sim.card_name(String(u["cid"])), n, sim._eff_might(u)], "good")




static func global_active_lock_on(sim: Variant) -> bool:
	for u in sim.units:
		if String(u.get("cid", "")) == "rad-019-167":
			return true
	return false




static func extra_legend_effect_for(sim: Variant, side_idx: int) -> String:
	return sim.BATTLE_LEGEND.extra_legend_effect_for(sim, side_idx)


static func extra_legend_name_for(sim: Variant, side_idx: int) -> String:
	return sim.BATTLE_LEGEND.extra_legend_name_for(sim, side_idx)


static func _set_extra_legend(sim: Variant, side_idx: int, legend_cid: String) -> void:
	return sim.BATTLE_LEGEND._set_extra_legend(sim, side_idx, legend_cid)


static func neeko_legend_options_for(sim: Variant, side_idx: int) -> Array:
	return sim.BATTLE_LEGEND.neeko_legend_options_for(sim, side_idx)


static func set_neeko_legend_options(sim: Variant, side_idx: int, ids: Array) -> void:
	return sim.BATTLE_LEGEND.set_neeko_legend_options(sim, side_idx, ids)


static func _side_has_neeko(sim: Variant, side_idx: int) -> bool:
	return sim.BATTLE_LEGEND._side_has_neeko(sim, side_idx)


static func is_bomb_legend(sim: Variant, side_idx: int = 0) -> bool:
	return sim.BATTLE_LEGEND.is_bomb_legend(sim, side_idx)
