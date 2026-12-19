extends RefCounted
## BattleAmbush（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func has_controlled_bf(sim: Variant, s: int) -> bool:
	for b in range(3 if sim.pit_active else 2):
		if b < sim.control.size() and int(sim.control[b]) == s:
			return true
	return false




static func ambush_zone_count(sim: Variant, loc: String) -> int:
	if loc == "":
		return 0
	var n = 0
	for sd in range(sim.ambush_loc.size()):
		for lv in (sim.ambush_loc[sd] as Array):
			if String(lv) == loc:
				n += 1
	return n




static func _ambush_capacity_at(sim: Variant, s: int, bf: int) -> int:
	var cap = 1
	if bf < 0 or bf >= sim.deployed.size():
		return cap
	for g in (sim.deployed[bf] as Array):
		if int((g as Dictionary).get("side", -1)) != s:
			continue
		if int(sim.eff_of(String((g as Dictionary).get("cid", "")))
				.get("ambush_capacity_plus", 0)) > 0:
			cap += int(sim.eff_of(String((g as Dictionary).get("cid", "")))
				.get("ambush_capacity_plus", 1))
	return cap




static func ambush_zone_used(sim: Variant, loc: String, s: int = -1) -> bool:
	var bf: Variant = sim.loc_bf(loc)
	var cap = 1
	if s >= 0 and bf >= 0:
		cap = sim._ambush_capacity_at(s, bf)
	return sim.ambush_zone_count(loc) >= cap




static func ambush_zone_free(sim: Variant, s: int, loc: String) -> bool:
	var bf: Variant = sim.loc_bf(loc)
	if bf < 0 or bf >= sim.control.size() or int(sim.control[bf]) != s:
		return false
	return sim.ambush_zone_count(loc) < sim._ambush_capacity_at(s, bf)




static func ambush_card_ok(sim: Variant, s: int, hi: int) -> bool:
	var hand: Array = sim.ps[s]["hand"]
	if hi < 0 or hi >= hand.size():
		return false
	if not sim.eff_of(String(hand[hi])).get("ambush", false):
		return false
	# 只能布置到「你控制的战场」：没有控制的战场就无法待命。
	if not sim.has_controlled_bf(s):
		return false
	# 待命区域容量 1：至少要有一处「你控制且该处没有待命牌」的战场。
	var any_free = false
	for b in range(3 if sim.pit_active else 2):
		if b < sim.control.size() and int(sim.control[b]) == s \
				and not sim.ambush_zone_used("bf%d" % b, s):
			any_free = true
			break
	if not any_free:
		return false
	# 游击战：本回合可以无视费用地正面朝下布置 [待命] 牌。
	if int(sim.ambush_free_turn[s]) == sim.turn:
		return true
	# [A] = 任意特性 1 点符能：回收一枚符文，而不是横置法力。
	# 迅捷斥候：可以支付 [1]（横置符文）代替 [A]。
	if sim.legend_name_for(s) == "迅捷斥候" and sim._cost_affordable(s, {"energy": 1}):
		return true
	return sim._cost_affordable(s, {"power_any": 1})




static func ambush_set(sim: Variant, s: int, hi: int, loc: String = "") -> bool:
	if sim.phase != "MAIN" or sim.winner != -1 or sim.side != s or not sim.ambush_card_ok(s, hi):
		return false
	var hand: Array = sim.ps[s]["hand"]
	var cid = String(hand[hi])
	var place_loc = loc
	if place_loc == "":
		# 自动落位：跳过待命区域已有牌的战场（容量 1，107.3.b）。
		for b_amb in range(3 if sim.pit_active else 2):
			if int(sim.control[b_amb]) == s and not sim.ambush_zone_used("bf%d" % b_amb, s):
				place_loc = "bf%d" % b_amb
				break
	if place_loc == "":
		sim.log_line("[待命] 没有可布置的空待命区域 → 无法布置", "bad")
		return false
	var amb_bf: Variant = sim.loc_bf(place_loc)
	if amb_bf < 0 or amb_bf >= sim.control.size() or int(sim.control[amb_bf]) != s:
		sim.log_line("[待命] 只能布置到你控制的战场 → 无法布置到 %s" % [
			sim.loc_label(place_loc)], "bad")
		return false
	if sim.ambush_zone_used(place_loc, s):
		sim.log_line("[待命] %s的待命区域已有正面朝下的卡牌（容量 1）→ 无法再布置" % [
			sim.loc_label(place_loc)], "bad")
		return false
	# 游击战：本回合无视费用 → 不询问费用直接布置。
	if int(sim.ambush_free_turn[s]) == sim.turn:
		return sim._finish_ambush_set(s, hi, place_loc, false)
	# 迅捷斥候：可以把「支付 [C]（回收符文）」换成「支付 [1]（横置符文）」。
	var teemo: Variant = sim.legend_name_for(s) == "迅捷斥候"
	var can_e: Variant = sim._cost_affordable(s, {"energy": 1})
	var can_p: Variant = sim._cost_affordable(s, {"power_any": 1})
	if teemo and can_e and can_p and (sim._human_controls(s) or sim._policy_controls(s)):
		sim.pending_ambush_cost = {"s": s, "hi": hi, "loc": place_loc}
		# [C] 取的是传奇（迅捷斥候）自身的领域，不是被放置的待命牌领域。
		# 多色传奇（mind+chaos）把两个领域的符能图都显示出来。
		var tele_dom = "any"
		var tele_lid: Variant = sim.legend_id_for(s)
		if tele_lid != "":
			var tele_d: Variant = sim.domain_key_of(sim.cards.get(tele_lid, {}))
			if tele_d != "":
				tele_dom = tele_d
		if tele_dom == "any":
			var tele_doms: Array = sim.legend.get("domains", []) as Array
			if not tele_doms.is_empty():
				tele_dom = "|".join(tele_doms)
		sim.pending_target = {"side": s, "kind": "choice", "cid": cid, "src_uid": -1,
			"options": ["支付 [1]（横置 1 枚符文）", "支付 [C]（回收 1 枚符文）"],
			"option_actions": [
				{"type": "ambush_pay_energy", "s": s},
				{"type": "ambush_pay_power", "s": s}],
			"option_power_domains": ["", tele_dom],
			"title": "迅捷斥候：选择 [待命] 的费用"}
		sim.log_line("%s：迅捷斥候可选择 [待命] 费用 → 等待确认" % sim.side_name(s), "sys")
		sim.changed.emit()
		return true
	return sim._finish_ambush_set(s, hi, place_loc, teemo and can_e and not can_p)




static func _finish_ambush_set(sim: Variant, s: int, hi: int, place_loc: String, pay_energy: bool) -> bool:
	var hand: Array = sim.ps[s]["hand"]
	if hi < 0 or hi >= hand.size():
		return false
	var cid = String(hand[hi])
	# 游击战：本回合无视费用 → 不支付，撤回时也不返还。
	var free_amb: Variant = int(sim.ambush_free_turn[s]) == sim.turn
	# 金币来源包含「已发动产出的 coin_power」与「场上活跃金币」：
	# 支付时活跃金币会被横置并摧毁，coin_power 本身可能不变，故按总数对比。
	var cp_before_amb: Variant = sim.available_coin_power(s)
	if not free_amb:
		sim._pay_single(s, {"energy": 1} if pay_energy else {"power_any": 1})
	hand.remove_at(hi)
	(sim.ambush[s] as Array).append(cid)
	(sim.ambush_turn[s] as Array).append(sim.own_turn_number(s))
	(sim.ambush_loc[s] as Array).append(place_loc)
	# 与 ambush 对齐：记录这次支付的是 [A]（回收符文）/[1]（横置符文）/金币 [A]，
	# 同回合撤回时据此返还。旧数据/直接构造缺项时按 power 兜底。
	var paid_by_coin_amb: Variant = sim.available_coin_power(s) < cp_before_amb
	var paid_arr: Array = sim.ambush_paid[s]
	while paid_arr.size() < (sim.ambush[s] as Array).size() - 1:
		paid_arr.append({"kind": "power"})
	paid_arr.append({"kind": "free"} if free_amb \
		else ({"kind": "coin"} if paid_by_coin_amb \
			else {"kind": "energy" if pay_energy else "power"}))
	sim.stat_ambush_set += 1
	sim.sync_rune_counters(s)
	if free_amb:
		sim.log_line("%s（游击战：无视费用）将「%s」面朝下置于 %s（[待命]，对手回合可反应打出）" % [
			sim.side_name(s), sim.card_name(cid), sim.loc_label(place_loc)], "sys")
	else:
		sim.log_line("%s 支付 %s，将「%s」面朝下置于 %s（[待命]，对手回合可反应打出）" % [
			sim.side_name(s), "[1]（横置 1 枚符文）" if pay_energy \
				else ("[A]（金币 [A]）" if paid_by_coin_amb else "[A]（回收 1 枚符文）"),
			sim.card_name(cid), sim.loc_label(place_loc)], "sys")
	# 班德尔斥候学院：在此处布置 [待命] → 打出一个休眠「金币」。
	var ab_bf: Variant = sim.loc_bf(place_loc)
	if ab_bf >= 0 and (sim.bf_id(ab_bf) == "rad-157-167" or sim.bf_id(ab_bf) == "rad-157p-167"):
		sim.deploy_coin(s, false)
		sim.log_line("  「班德尔斥候学院」：布置待命 → 打出休眠「金币」", "good")
	# UNL 卡特琳娜：当你正面朝下放置一张卡牌时，让我变为活跃
	for u in sim.units:
		if int(u["side"]) == s and bool(sim.eff_of(String(u["cid"])).get("on_ambush_set_ready", false)):
			if bool(u.get("exhausted", false)):
				u["exhausted"] = false
				sim.log_line("  「%s」：你正面朝下放置卡牌 → 我变为活跃" % [
					sim.card_name(String(u["cid"]))], "good")
	sim.changed.emit()
	return true




static func ambush_can_withdraw(sim: Variant, s: int, idx: int) -> bool:
	if sim.phase != "MAIN" or sim.winner != -1 or sim.side != s:
		return false
	# 结算链/响应窗中不允许改变待命区，避免把正在响应的牌抽走。
	if not sim.spell_chain.is_empty() or not sim.pending_counter.is_empty():
		return false
	var az: Array = sim.ambush[s]
	if idx < 0 or idx >= az.size():
		return false
	var turns: Array = sim.ambush_turn[s]
	if idx >= turns.size():
		return false
	return int(turns[idx]) == sim.own_turn_number(s)




static func ambush_withdraw(sim: Variant, s: int, idx: int) -> bool:
	if not sim.ambush_can_withdraw(s, idx):
		return false
	var az: Array = sim.ambush[s]
	var locs: Array = sim.ambush_loc[s]
	var turns: Array = sim.ambush_turn[s]
	var paid: Array = sim.ambush_paid[s]
	var cid = String(az[idx])
	var receipt: Dictionary = paid[idx] if idx < paid.size() else {}
	var kind = String(receipt.get("kind", "power"))
	# 返还费用：power = 从符文牌库取回 1 枚放回场上；energy = 恢复 1 枚横置符文；
	# coin = 用金币 [A] 付的 → 退回 1 点金币符能；free = 游击战，不返还。
	if kind == "free":
		pass
	elif kind == "coin":
		sim.coin_power[s] = int(sim.coin_power[s]) + 1
	elif kind == "energy":
		var field_e: Array = sim.ps[s]["rune_field"]
		for i in range(field_e.size()):
			if bool((field_e[i] as Dictionary).get("exhausted", false)):
				(field_e[i] as Dictionary)["exhausted"] = false
				break
	else:
		var deck: Array = sim.ps[s]["rune_deck"]
		if not deck.is_empty():
			var rune: Variant = deck.pop_front()
			if rune is Dictionary:
				(rune as Dictionary)["exhausted"] = false
			(sim.ps[s]["rune_field"] as Array).append(rune)
		sim.stat_power_paid = maxi(0, sim.stat_power_paid - 1)
		sim.stat_runes_recycled = maxi(0, sim.stat_runes_recycled - 1)
	az.remove_at(idx)
	if idx < turns.size():
		turns.remove_at(idx)
	if idx < locs.size():
		locs.remove_at(idx)
	if idx < paid.size():
		paid.remove_at(idx)
	(sim.ps[s]["hand"] as Array).append(cid)
	sim.stat_ambush_set = maxi(0, sim.stat_ambush_set - 1)
	sim.sync_rune_counters(s)
	sim.log_line("%s 撤回 [待命]「%s」：%s，卡牌回到手牌" % [
		sim.side_name(s), sim.card_name(cid),
		"无需返还费用（游击战）" if kind == "free" \
			else ("退回 1 点金币 [A]" if kind == "coin" \
				else ("返还 [1]（恢复 1 枚符文）" if kind == "energy" \
					else "返还 [A]（取回 1 枚符文）"))], "sys")
	sim.changed.emit()
	return true




static func bf_side_of_col(sim: Variant, c: int) -> int:
	if c < 0 or c >= sim.W or c == sim.RIFT:
		return -1
	return 0 if c < sim.RIFT else 1




static func ambush_blocked_at(sim: Variant, s: int, col: int) -> bool:
	var half: int = sim.bf_side_of_col(col)
	if half < 0:
		return true
	for u in sim.units:
		if int(u["side"]) == s:
			continue
		if not sim.eff_of(String(u["cid"])).get("anti_ambush", false):
			continue
		if sim.bf_side_of_col(int(u["col"])) == half:
			return true
	return false




static func can_view_foe_facedown(sim: Variant, viewer: int) -> bool:
	return viewer >= 0 and viewer < 2 and int(sim.view_foe_facedown_turn[viewer]) == sim.turn




static func mark_hand_revealed(sim: Variant, viewer: int, side: int) -> void:
	if viewer < 0 or viewer > 1 or side < 0 or side > 1:
		return
	var cnt: Dictionary = {}
	for cid_v in (sim.ps[side]["hand"] as Array):
		var cid = String(cid_v)
		cnt[cid] = int(cnt.get(cid, 0)) + 1
	sim.known_hand[viewer] = {"turn": sim.turn, "cards": cnt}




static func can_ambush_flip(sim: Variant, s: int, allow_own_turn: bool = false) -> bool:
	if sim.phase != "MAIN" or sim.winner != -1:
		return false
	if sim.in_start_phase and sim.spell_chain.is_empty() and sim.pending_counter.is_empty():
		return false
	# 自己主阶段主动翻开：_ai_own_turn_flip_best / _ambush_flip_impl / UI 待命按钮
	# 都以 allow_own_turn=true 调用。此前该参数被完全忽略，只有响应窗/链/对决能翻，
	# 导致「自己回合翻上一回合布下的待命」全线失效（verify_gear_ambush 7 项失败）。
	# 仍须满足：轮到自己（side==s）、不是开始阶段、有待命牌；「不能翻本回合刚放的」
	# 由 ambush_index_flippable 的 ambush_turn 检查负责。
	if allow_own_turn and sim.side == s:
		return not (sim.ambush[s] as Array).is_empty()
	# 对手回合 / 无主阶段主动权：必须持有优先行动权（闭环响应窗 / 链上轮到自己 / 对决焦点）。
	var has_window = false
	if not sim.pending_counter.is_empty() \
			and int(sim.pending_counter.get("actor", -1)) == s:
		has_window = true
	elif not sim.spell_chain.is_empty() and sim.priority_side == s:
		has_window = true
	elif sim.duel_active and (sim.focus_side == s or sim.priority_side == s):
		has_window = true
	if not has_window:
		return false
	if (sim.ambush[s] as Array).is_empty():
		return false
	for c in range(sim.W):
		if c == sim.RIFT:
			continue
		if not sim.ambush_blocked_at(s, c):
			return true
	return false




static func ambush_index_flippable(sim: Variant, s: int, idx: int, allow_own_turn: bool = true) -> bool:
	if not sim.can_ambush_flip(s, allow_own_turn):
		return false
	var az: Array = sim.ambush[s]
	if idx < 0 or idx >= az.size():
		return false
	# 对手回合翻出恒合法；只有自己回合翻自己本回合刚放的牌非法。
	if sim.side == s:
		var ats: Array = sim.ambush_turn[s]
		if idx < ats.size() and int(ats[idx]) == sim.own_turn_number(s):
			return false
	# 「此处」半区：按放置时的战场判断是否被诺克萨斯破坏者压制。
	var face_loc = ""
	var locs: Array = sim.ambush_loc[s]
	if idx < locs.size():
		face_loc = String(locs[idx])
	var face_bf: Variant = sim.loc_bf(face_loc) if face_loc != "" else -1
	var face_col = 0 if face_bf == 0 else (4 if face_bf == 1 else -1)
	if face_col >= 0 and sim.ambush_blocked_at(s, face_col):
		return false
	return true




static func has_flippable_ambush(sim: Variant, s: int, allow_own_turn: bool = true) -> bool:
	for i in range((sim.ambush[s] as Array).size()):
		if sim.ambush_index_flippable(s, i, allow_own_turn):
			return true
	return false




static func ambush_flip(sim: Variant, s: int, idx: int, col: int) -> bool:
	# 统一入口校验：任何路径（UI 点击 / AI / apply_action 直接调用）都必须满足
	# 「法术对决 / 开链响应窗」或「自己主阶段」的时机，且不能翻本回合刚放的牌。
	if not sim.ambush_index_flippable(s, idx, sim.side == s):
		return false
	sim._ambush_flip_new_window = false
	sim._ambush_flip_chain_item = false
	var ok: Variant = sim._ambush_flip_impl(s, idx, col)
	# 刚翻出的 [待命] 法术自己开了新的反制窗口：这个窗口要留着给对手响应，
	# 不能被「翻牌用掉本步优先权」的旧收尾顺手清掉。
	if ok and sim._ambush_flip_new_window:
		return ok
	# 嵌套翻牌：法术已压进链尾 → 关掉旧窗，交给链尾控制者推进；
	# 对手先拿到优先权（响应或让过），让过之后才结算，不能当场生效。
	if ok and sim._ambush_flip_chain_item:
		sim.pending_counter = {}
		sim.pass_count = 0
		sim.grant_priority(int((sim.spell_chain.back() as Dictionary).get("side", s)))
		sim._advance_cycle()
		return true
	if ok and not sim.pending_counter.is_empty():
		sim.pending_counter = {}
		sim.pass_count = 0
		if not sim.spell_chain.is_empty():
			sim.grant_priority(int((sim.spell_chain.back() as Dictionary).get("side", s)))
			sim._advance_cycle()
	return ok




static func _ambush_preselect_target(sim: Variant, s: int, cid: String, face_bf: int = -1) -> int:
	for o_v in (sim.eff_of(cid).get("ops", []) as Array):
		var o: Dictionary = o_v
		if String(o.get("op", "")) != "destroy_unit_draw_owner":
			continue
		var cands: Array = sim._spell_targets(s, true, 0, "any")
		if face_bf >= 0:
			var bf_c: Array = []
			for u_c in cands:
				if sim.bf_of(int(u_c["col"]), int(u_c["row"])) == face_bf:
					bf_c.append(u_c)
			cands = bf_c
		if cands.is_empty():
			return -1
		# 同战力先打敌方：摧毁是「杀掉最疼的那个」，敌方收益恒高于自残。
		cands.sort_custom(func(a, b):
			var ea: bool = int(a["side"]) != s
			var eb: bool = int(b["side"]) != s
			var ma: int = sim._eff_might(a)
			var mb: int = sim._eff_might(b)
			if ma != mb:
				return ma > mb
			return ea and not eb)
		var tgt = int((cands[0] as Dictionary)["uid"])
		sim._prechain_target = tgt
		sim._prechain_kind = "destroy_unit"
		sim._prechain_extra = {"spell": true, "bf_only": true, "scope": "any",
			"draw_owner": int(o.get("n", 2)), "src_cid": cid}
		sim._prechain_consumed = false
		return tgt
	# 通用预选：stun / debuff / damage / bounce / move_base 等有目标的待命法术。
	# 只在 AI 侧自动选（人类要自己点目标），且只选原待命战场上的合法目标。
	if not sim._ai_side_of(s):
		return -1
	var spec: Variant = sim._prechain_spec_for_ops((sim.eff_of(cid).get("ops", []) as Array), cid)
	if spec.is_empty():
		return -1
	# 多段伤害要一次收齐所有目标（chosen 列表），单目标预选帮不上忙 → 交给
	# 正常 pending_target 流程，避免只记一个目标、结算时半途而废。
	if String(spec["kind"]) in ["spell_damage_multi", "rad_damage_multi"]:
		return -1
	var pt: Dictionary = (spec["pt"] as Dictionary).duplicate(true)
	pt["side"] = s
	pt["kind"] = String(spec["kind"])
	pt["cid"] = cid
	pt["prechain"] = true
	pt["prechain_extra"] = (spec["extra"] as Dictionary).duplicate(true)
	if face_bf >= 0:
		pt["only_bf"] = face_bf
	if not sim._prechain_has_candidate(s, -1, pt):
		return -1
	var tgt: Variant = sim._ai_prechain_target(s, pt)
	if tgt < 0:
		return -1
	sim._prechain_target = tgt
	sim._prechain_kind = String(pt["kind"])
	sim._prechain_extra = (spec["extra"] as Dictionary).duplicate(true)
	sim._prechain_consumed = false
	return tgt




static func _push_ambush_spell_item(sim: Variant, s: int, cid: String) -> void:
	var c: Dictionary = sim.cards.get(cid, {})
	var ct: Variant = sim._timing_flags(cid)
	var ct_kind = "normal"
	if bool(ct.get("quick", false)):
		ct_kind = "quick"
	elif bool(ct.get("reaction", false)):
		ct_kind = "reaction"
	sim.spell_chain.append({
		"side": s, "cid": cid, "timing": ct_kind,
		# 翻牌时已经定好的目标（暗刃等）随链项走，结算时才注入 _prechain_*。
		"target_uid": sim._prechain_target, "target_gear_uid": -1,
		"prechain_kind": sim._prechain_kind,
		"prechain_extra": sim._prechain_extra.duplicate(true),
		# 811.1.d.2：链项记住原待命战场，结算时目标仍只能从这里选。
		"ambush_bf": int(sim.pending_spell.get("ambush_bf", -1)),
		"seq": sim._chain_seq, "confirmed": true, "resolving": false,
		"confirm_side": s,
		"via": "ambush_spell", "echo": false, "paid_energy": 0,
		"trashed": false, "energy": int(c.get("energy", 0)),
		"power": int(c.get("power", 0)),
		"counter": false, "counter_target_seq": -1,
	})
	sim._note_spell_confirmed(s, cid, sim._chain_seq)
	sim._chain_seq += 1
	sim.log_line("  「%s」进入结算链（链深 %d）· 翻开[待命]用掉本步优先行动权" % [
		sim.card_name(cid), sim.spell_chain.size()], "sys")
	if sim.ui_reactions:
		sim.fx_push("spell_play", {"side": s, "cid": cid})




static func _ambush_bf_has_candidate(sim: Variant, s: int, pt: Dictionary, amb_bf: int) -> bool:
	var k = String(pt.get("kind", ""))
	if k not in ["stun_s", "debuff_s", "destroy_unit", "bounce", "move_base",
			"move_unit", "spell_damage", "rad_damage", "buff_s", "assault_s",
			"banish_replay", "ready_unit", "prevent_next_d", "mutual_damage",
			"steal", "damage_marked"]:
		return false
	if pt.has("options"):
		return false
	var sc = String(pt.get("scope", "any"))
	for u in sim.units:
		var su = int(u["side"])
		if sc == "enemy" and su == s:
			continue
		if sc == "own" and su != s:
			continue
		if su != s and sim._untargetable_by_enemy(u):
			continue
		if sim.bf_of(int(u["col"]), int(u["row"])) != amb_bf:
			continue
		return true
	return false




static func _resolve_flipped_spell(sim: Variant, s: int, cid: String, amb_bf: int = -1) -> void:
	var c: Dictionary = sim.cards.get(cid, {})
	if c.is_empty():
		return
	if sim.pending_spell.is_empty() or String(sim.pending_spell.get("cid", "")) != cid:
		sim.pending_spell = {"side": s, "cid": cid, "from_ambush": true,
			"ambush_bf": amb_bf}
	elif amb_bf >= 0 and not sim.pending_spell.has("ambush_bf"):
		sim.pending_spell["ambush_bf"] = amb_bf
	sim.apply_on_play(s, c, -1)
	# 811.1.d.2：翻开[待命]时的目标选择只能落在原待命战场。结算里挂出来的
	# 单目标待决补上 only_bf，AI 自动选目标 / 人类点选都按这条校验。
	# 多步链（镜中幻影「第二个目标可在任意位置」）不套这条；811.1.d 的例外
	# 也保留：该战场根本没有合法目标时，不强行锁死。
	var amb_rt: Variant = int(sim.pending_spell.get("ambush_bf", -1))
	if not sim.pending_target.is_empty() and amb_rt >= 0 and not sim.pending_target.has("only_bf") \
			and sim._ambush_bf_has_candidate(s, sim.pending_target, amb_rt):
		sim.pending_target["only_bf"] = amb_rt
	if sim.pending_target.is_empty() and sim.pending_peek.is_empty() and sim.pending_discard.is_empty() \
			and sim.pending_repeat_exec.is_empty():
		sim._finish_spell(s, cid)
	sim._on_spell_cast_triggers(s, cid, 0)
	# 翻开[待命] 也是「打出一张牌」：计入本回合出牌数，触发「打出每回合首张牌」
	# 类效果（星界灵鹭等）——触发式技能照常入链，对手可响应。
	sim.spell_played_this_turn[s] = int(sim.spell_played_this_turn[s]) + 1
	sim._note_card_played(s, cid)
	sim._trigger_second_card_play(s)
	sim.recompute_control()




static func _trigger_eve_legend_flip(sim: Variant, s: int) -> void:
	if not sim._legend_is("rad-175-167", s) or bool(sim.rad_legend_once[s]):
		return
	sim.rad_legend_once[s] = true
	sim.draw_cards(s, 1)
	sim.log_line("  传奇「痛苦之拥」：正面朝下打出 → 抽 1 张", "gold")
	if s != sim.side:
		sim._queue_discard(s, "rad-175-167", 1, 0)
		sim.log_line("  传奇「痛苦之拥」：不是你的回合 → 弃 1 张", "sys")




static func _ambush_flip_impl(sim: Variant, s: int, idx: int, col: int) -> bool:
	if not sim.can_ambush_flip(s, true):
		return false
	var az: Array = sim.ambush[s]
	if idx < 0 or idx >= az.size():
		return false
	# 与 ambush 对齐：外部（测试/存档回放）可能直接构造 ambush，缺记录时补 -1，
	# 视为「不是本回合放置」，不误伤也不越界。
	var ats: Array = sim.ambush_turn[s]
	while ats.size() < az.size():
		ats.append(-1)
	# 与 ambush 对齐：记录面朝下牌所在的战场；旧测试直接构造时为空。
	var locs: Array = sim.ambush_loc[s]
	while locs.size() < az.size():
		locs.append("")
	# 与 ambush 对齐：撤回凭据；旧测试/旧存档缺项时按 power 兜底。
	var pays: Array = sim.ambush_paid[s]
	while pays.size() < az.size():
		pays.append({"kind": "power"})
	var face_loc = String(locs[idx])
	var cid = String(az[idx])
	if col == sim.RIFT:
		return false
	var face_bf: Variant = sim.loc_bf(face_loc) if face_loc != "" else -1
	if face_bf >= 0:
		col = 0 if face_bf == 0 else (4 if face_bf == 1 else sim.RIFT)
	# 官方校验（APK 实证）：「刚放置的待命牌本回合不能打出」。
	# 只在「自己回合翻自己刚放下的那张」时非法；对手回合翻出恒合法。
	if sim.side == s and idx < (sim.ambush_turn[s] as Array).size() \
			and int((sim.ambush_turn[s] as Array)[idx]) == sim.own_turn_number(s):
		sim.log_line("「%s」刚在本回合放置，按官方规则本回合不能翻出" % sim.card_name(cid), "bad")
		return false
	# 「此处」位置约束：同半区有对手压制者时该列不可翻开
	if sim.ambush_blocked_at(s, col):
		return false
	az.remove_at(idx)
	(sim.ambush_turn[s] as Array).remove_at(idx)
	if idx < (sim.ambush_loc[s] as Array).size():
		(sim.ambush_loc[s] as Array).remove_at(idx)
	if idx < (sim.ambush_paid[s] as Array).size():
		(sim.ambush_paid[s] as Array).remove_at(idx)
	var c: Dictionary = sim.cards[cid]
	# 痛苦之拥：任何类型从正面朝下打出都触发（单位/法术/装备）。
	sim._trigger_eve_legend_flip(s)
	# [待命] 法术（回音击）：翻开时按 [反应] 打出，不进驻战场。
	# 翻开 = 打出一张法术 → 必须先进结算链，给对手 [反应]/反制窗口；
	# 旧实现直接 apply_on_play，人类侧完全没有弹窗（2026-11-24 反馈）。
	if sim.primary_type(c) == sim.CT_SPELL:
		sim.stat_ambush_flips += 1
		# 目标随「打出」入链（官方口径）：先定目标、写进战报，再开反应窗。
		# 旧实现等到结算才选目标，对手只看到「暗刃打出」却不知道打谁，
		# 根本没法决定要不要反制（维护者 2026-12-03 反馈）。
		var amb_tgt: Variant = sim._ambush_preselect_target(s, cid, face_bf)
		var amb_note = ""
		if amb_tgt >= 0:
			var amb_u: Variant = sim.unit_by_id(amb_tgt)
			amb_note = " → 目标「%s」（%s · %d 战力）" % [
				sim.unit_name(amb_u),
				"敌方" if int(amb_u.get("side", -1)) != s else "己方",
				sim._eff_might(amb_u)]
		sim.log_line("⚡ %s 翻开[待命]法术：「%s」反应打出（支付 [0]）%s" % [
			sim.side_name(s), sim.card_name(cid), amb_note], "gold")
		# ambush_bf：811.1.d.2 的「原待命战场」——结算时所有目标都必须落在这里。
		sim.pending_spell = {"side": s, "cid": cid, "from_ambush": true,
			"ambush_bf": face_bf}
		if sim._open_counter_window(s, cid, 0, "ambush_spell", false):
			# 目标已写进链项；全局预选目标立刻清掉，避免被反制后泄漏给下一张法术。
			sim._prechain_target = -1
			sim._prechain_kind = ""
			sim._prechain_extra = {}
			sim._prechain_consumed = false
			sim._ambush_flip_new_window = true
			return true
		# 已经处在结算链/响应窗里（嵌套翻牌）：作为新链项压入链尾，
		# 由对手先响应或让过，让过之后才结算——绝不在这里直接生效。
		if sim.ui_reactions and (not sim.spell_chain.is_empty() or not sim.pending_counter.is_empty()):
			sim._push_ambush_spell_item(s, cid)
			sim._prechain_target = -1
			sim._prechain_kind = ""
			sim._prechain_extra = {}
			sim._prechain_consumed = false
			sim._ambush_flip_chain_item = true
			return true
		sim._resolve_flipped_spell(s, cid)
		# 本轮翻牌用的预选目标只服务这一张：不清会把目标泄漏给下一张法术。
		sim._prechain_target = -1
		sim._prechain_kind = ""
		sim._prechain_extra = {}
		sim._prechain_consumed = false
		sim.changed.emit()
		return true
	# [待命] 装备：从正面朝下打出 → 进入装备区。
	# 只有带 [装配] 的装备（夜之锋刃）才「贴附到此处的单位」；中娅沙漏等没有
	# [装配]，翻出后就是普通装备（留在装备区），不能硬贴到单位上
	# （维护者 2026-11-18：金身不是可装配的装备）。
	if sim.primary_type(c) == sim.CT_GEAR:
		var gu_a: Variant = sim.gear_uid_seq
		sim.gear_uid_seq += 1
		var g_a = {
			"uid": gu_a, "cid": cid, "side": s, "host_uid": -1,
			"empowered": 0, "exhausted": false, "card": c, "deploy": false,
			"deployed": false, "bf": -1, "fleeting": false,
		}
		(sim.gear[s] as Array).append(g_a)
		sim._note_gear_played(s, c)
		var attached = false
		var nb_pending = false
		if bool(sim.gear_eff_of(g_a).get("equip", false)):
			# 夜之锋刃：装配到「此处的友方单位」；此处没有单位时退回任意友方单位。
			var hosts_a: Array = []
			for u_a in sim.units:
				if int(u_a["side"]) != s:
					continue
				if face_bf >= 0:
					if sim.bf_of(int(u_a["col"]), int(u_a["row"])) == face_bf:
						hosts_a.append(u_a)
				elif int(u_a["col"]) == col and int(u_a["row"]) == sim.DEPLOY[s]:
					hosts_a.append(u_a)
			if hosts_a.is_empty():
				for u_a in sim.units:
					if int(u_a["side"]) == s:
						hosts_a.append(u_a)
			if (hosts_a.size() > 1 and (sim._human_controls(s) or sim._policy_controls(s))
					and sim.pending_target.is_empty()):
				# 人类：自己选装配目标。
				var nb_opts: Array = []
				var nb_acts: Array = []
				for h_a in hosts_a:
					nb_opts.append("装配到「%s」" % sim.unit_name(h_a))
					nb_acts.append({"type": "attach_night_blade", "s": s,
						"gu": gu_a, "uid": int(h_a["uid"])})
				sim.pending_target = {"side": s, "kind": "choice", "cid": cid,
					"src_uid": -1, "title": "夜之锋刃：装配到哪名友方单位？",
					"options": nb_opts, "option_actions": nb_acts}
				nb_pending = true
				sim.log_line("⚡ 「%s」：等待选择装配目标（%d 名可选）" % [
					sim.card_name(cid), hosts_a.size()], "sys")
			elif not hosts_a.is_empty():
				# AI：优先战场上的单位，其次战力最高（装配 +2[S] 的收益最大）。
				hosts_a.sort_custom(func(a, b):
					var ab: Variant = sim.bf_of(int(a["col"]), int(a["row"])) >= 0
					var bb: Variant = sim.bf_of(int(b["col"]), int(b["row"])) >= 0
					if ab != bb:
						return ab
					return sim._eff_might(a) > sim._eff_might(b))
				sim.attach_gear(gu_a, int((hosts_a[0] as Dictionary)["uid"]))
				attached = true
		if not nb_pending:
			sim.log_line("⚡ %s 翻开[待命]装备：「%s」打出%s" % [
				sim.side_name(s), sim.card_name(cid), "并贴附" if attached else "到装备区"], "gold")
		sim.apply_on_play(s, c, -1)
		# 翻开[待命] = 打出一张牌（见法术分支）。
		sim._note_card_played(s, cid)
		sim._trigger_second_card_play(s)
		sim.recompute_control()
		sim.changed.emit()
		return true
	var new_uid: Variant = sim.uid_seq
	var spawn_row: int = sim.BF_ROW if face_bf >= 0 else sim.DEPLOY[s]
	sim.units.append({
		"uid": new_uid, "cid": cid, "side": s, "col": col, "row": spawn_row,
		"exhausted": true, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": c
	})
	sim._apply_offhand_entry(s, sim.units[sim.units.size() - 1])
	sim.uid_seq += 1
	sim.stat_ambush_flips += 1
	sim.log_line("⚡ %s%s翻开[待命]：「%s」反应打出（支付 [0]）于 (%d,%d) · 进场休眠" % [
		sim.side_name(s), "（自己的回合）" if s == sim.side else "", sim.card_name(cid), col, spawn_row], "gold")
	# 薇古丝「冷眼旁观」（对手打出单位 → 眩晕 + 本回合无法移动）与打出单位自身的
	# 触发式异能同时触发时，按「回合玩家先入链、后入链者先结算」（383.3.d.1/340.1）：
	#   * 打出者是回合玩家（自己的回合翻开）→ 打出单位先入链，薇古丝先结算；
	#   * 打出者是对手（对手回合反应翻开）→ 薇古丝先入链，打出单位后入链并先结算
	#     （控潮者先换位，之后才被晕 / 锁移动）。
	# 交互模式下两者都由 apply_on_play 收集为触发式技能入链；无交互时保留同步顺序。
	# 811.1.d.3：翻出的单位 on-play 选目标时，只能选它落地的这处战场。
	var amb_unit_bf: Variant = sim.bf_side_of_col(col) if spawn_row == sim.BF_ROW else -1
	sim._ambush_flip_unit_bf = amb_unit_bf
	if not sim._use_trigger_chain():
		var vex_after_play: Variant = s != sim.side and sim._opp_has_unit_play_stun(s)
		if not vex_after_play:
			sim._on_unit_played_opp_triggers(s, new_uid)
		sim.apply_on_play(s, c, new_uid)
		if vex_after_play:
			if sim.pending_target.is_empty():
				sim._on_unit_played_opp_triggers(s, new_uid)
			else:
				# 待选目标（换位）结算完再触发，见 resolve_target / auto_resolve_target / cancel_target
				sim.pending_target["vex_after_uid"] = new_uid
	else:
		sim.apply_on_play(s, c, new_uid)
	sim._ambush_flip_unit_bf = -1
	if not sim.pending_target.is_empty() and amb_unit_bf >= 0 \
			and not sim.pending_target.has("only_bf") \
			and sim._ambush_bf_has_candidate(s, sim.pending_target, amb_unit_bf):
		sim.pending_target["only_bf"] = amb_unit_bf
	# 临时舞伴：非己方回合从正面朝下打出 → 给予自身 [瞬息]（2026-11-26 补实装）。
	if bool(sim.eff_of(cid).get("fleeting_if_enemy_turn", false)) and s != sim.side:
		var fl_u: Variant = sim.unit_by_id(new_uid)
		if not fl_u.is_empty():
			fl_u["fleeting"] = true
			sim.log_line("  「%s」：非你的回合打出 → 获得 [瞬息]" % sim.card_name(cid), "sys")
	# 旋风武者：从正面朝下打出 → 可以选择强化此处的一个物体；回合结束时解除强化。
	if sim.pending_target.is_empty() and bool(sim.eff_of(cid).get("on_ambush_flip_empower", false)):
		sim._offer_ambush_flip_empower(s, new_uid,
			sim.bf_side_of_col(col) if spawn_row == sim.BF_ROW else -1)
	# 厄努克牛群：从正面朝下打出 → 将自身回收（放回主牌堆底）
	if bool(sim.eff_of(cid).get("recycle_if_flipped", false)):
		var ru: Variant = sim.unit_by_id(new_uid)
		if not ru.is_empty():
			sim.units.erase(ru)
			(sim.ps[s]["deck"] as Array).insert(0, cid)
			sim.log_line("  「%s」：从正面朝下打出 → 回收自身（放回主牌堆底）" % [
				sim.card_name(cid)], "good")
			sim.recompute_control()
	# UNL 伊芙琳：在你的回合把她从正面朝下打出 → 可以选择移动一名位于不同位置的
	# 敌方单位到她所在的战场。官方为「可以选择」，因此浮层提供「不移动」选项。
	if s == sim.side and sim.pending_target.is_empty() \
			and bool(sim.eff_of(cid).get("on_ambush_flip_own_pull", false)):
		var ev_bf: Variant = sim.bf_side_of_col(col)
		var ev_opts: Array = []
		for ev_u in sim.units:
			if int(ev_u["side"]) == s:
				continue
			if sim.bf_of(int(ev_u["col"]), int(ev_u["row"])) == ev_bf:
				continue
			ev_opts.append(int(ev_u["uid"]))
		ev_opts.append(-1)
		if ev_opts.size() > 1:
			sim.pending_target = {"side": s, "kind": "ambush_pull", "src_uid": new_uid,
				"cid": cid, "options": ev_opts, "to_bf": ev_bf}
			sim.log_line("%s「%s」：你在你的回合从正面朝下打出 → 可选择移动一名敌方单位到「%s」" % [
				sim.side_name(s), sim.card_name(cid), sim.bf_label(ev_bf)], "sys")
		else:
			sim.log_line("  「%s」：没有位于不同位置的敌方单位 → 移动跳过" % sim.card_name(cid), "sys")
	# 提莫（勘误 2026-10-16）：只保留「当我防守时」触发；从正面朝下的 [待命]
	# 状态打出不再触发展示与伤害。
	# 黑市掮客：你将一张牌从正面朝下的状态打出时 → 打出一个休眠的「金币」指示物
	for u_c in sim.units:
		if int(u_c["side"]) != s \
				or not bool(sim.eff_of(String(u_c["cid"])).get("on_facedown_play_coin", false)):
			continue
		sim.deploy_coin(s, false)
		sim.log_line("  「%s」：你从正面朝下打出卡牌 → 打出休眠「金币」" % [
			sim.card_name(String(u_c["cid"]))], "good")
	# UNL 卡特琳娜：当你将一张卡牌从正面朝下的状态打出时，对一名敌方单位造成 2 点伤害
	# OGN 余火修士：每当你从正面朝下 [待命] 打出时，让我本回合 [S]+2
	for u2 in sim.units:
		if int(u2["side"]) != s:
			continue
		var frb: Variant = int(sim.eff_of(String(u2["cid"])).get("on_ambush_flip_ready_buff", 0))
		if frb > 0:
			if bool(u2.get("exhausted", false)):
				u2["exhausted"] = false
				sim._on_unit_ready(u2)
			u2["buff_s"] = int(u2.get("buff_s", 0)) + frb
			sim.log_line("  「%s」：你从正面朝下打出 → 变为活跃且本回合 [S]+%d（现 %d）" % [
				sim.card_name(String(u2["cid"])), frb, sim._eff_might(u2)], "good")
		var fb: Variant = int(sim.eff_of(String(u2["cid"])).get("on_ambush_flip_buff_s", 0))
		if fb > 0:
			u2["buff_s"] = int(u2.get("buff_s", 0)) + fb
			sim.log_line("  「%s」：你从正面朝下打出 → 本回合 [S]+%d（现 %d）" % [
				sim.card_name(String(u2["cid"])), fb, sim._eff_might(u2)], "good")
		var fd: Variant = int(sim.eff_of(String(u2["cid"])).get("on_ambush_flip_damage", 0))
		if fd <= 0:
			continue
		var cands: Variant = sim._spell_targets(s, false, 0, "enemy")
		if cands.is_empty():
			sim.log_line("  「%s」：没有敌方单位 → 伤害落空" % sim.card_name(String(u2["cid"])), "sys")
			continue
		var t: Dictionary = cands[0]
		t["damage"] = int(t["damage"]) + fd
		sim.log_line("  「%s」：你翻开[待命] → 对「%s」造成 %d 点伤害" % [
			sim.card_name(String(u2["cid"])), sim.card_name(String(t["cid"])), fd], "bad")
		if sim._lethal_or_replacement(t):
			sim.kill_unit(t)
	# 翻开[待命] 也是「打出一张牌」：计入本回合出牌数，触发「打出每回合首张牌」
	# 类效果（星界灵鹭等），并让 [鼓舞] / 连击等「本回合已打出其他牌」条件生效。
	sim.unit_played_this_turn[s] = int(sim.unit_played_this_turn[s]) + 1
	sim._note_card_played(s, cid)
	sim._trigger_second_card_play(s)
	sim._rad_hook("on_play_card", s, {"energy": 0})
	if sim.mode == "AI" and (sim._ai_side_of(s) or not sim.ui_reactions):
		sim._auto_resolve_pending()
	sim.recompute_control()
	sim.changed.emit()
	return true




static func _ai_ambush_set_value(sim: Variant, s: int, hi: int) -> float:
	if not sim.ambush_card_ok(s, hi):
		return -1.0
	var hand: Array = sim.ps[s]["hand"]
	if hi < 0 or hi >= hand.size():
		return -1.0
	var cid = String(hand[hi])
	var c: Dictionary = sim.cards.get(cid, {})
	if c.is_empty():
		return -1.0
	var ct: Variant = sim.primary_type(c)
	var v = 0.0
	if ct == sim.CT_SPELL:
		# 防守/反应型法术：留到对手回合当 [反应]（换换乐、护盾、减益等）。
		v = 14.0 if sim._is_combat_trick_cid(cid) else 9.0
		if bool(sim.eff_of(cid).get("reaction", false)):
			v += 2.0
	elif ct == sim.CT_UNIT:
		# 伏兵：看「翻出时能干什么」，不是只看战力。
		var eff_u: Variant = sim.eff_of(cid)
		if bool(eff_u.get("on_ambush_flip_own_pull", false)):
			# 伊芙琳：下个自己回合翻出可把敌方单位拉到此处开战击杀——
			# 就算对面不进攻也有用，按当前可击杀目标估值（低战力也值得盖）。
			v = 13.0 + sim._ai_ambush_set_pull_value(s, int(c.get("might", 0))) * 0.35
		elif int(eff_u.get("on_ambush_flip_damage", 0)) > 0:
			v = 8.0 + float(int(eff_u.get("on_ambush_flip_damage", 0))) * 3.0
		elif int(eff_u.get("defend_reveal_ambush_damage", 0)) > 0:
			# 提莫这类防守翻出造成伤害的：留作防守反击。
			v = 11.0
		else:
			# 普通伏兵：战力越高越值；低战力不如直接正面打出。
			v = 4.0 + float(int(c.get("might", 0))) * 0.8
		if bool(eff_u.get("vanguard", false)):
			v += 2.0
		if bool(eff_u.get("recycle_if_flipped", false)):
			v -= 4.0
	elif ct == sim.CT_GEAR:
		v = 5.0
	else:
		v = 4.0
	# [A] 费用（回收 1 枚符文）：准备符文紧张时降权。
	if sim.ready_runes(s) <= 2:
		v -= 4.0
	# 每处战场待命区只能 1 张；已有待命牌时边际收益递减。
	v -= 5.0 * float((sim.ambush[s] as Array).size())
	return v




static func _ai_wants_ambush_set(sim: Variant, s: int, hi: int) -> bool:
	return sim._ai_ambush_set_value(s, hi) >= sim.AI_AMBUSH_SET_MIN




static func _ai_ambush_pull_kill_value(sim: Variant, s: int, bf: int, flip_might: int) -> float:
	if bf < 0:
		return 0.0
	var mine = flip_might
	for u in sim.units_in_bf(s, bf):
		mine += sim._eff_might(u)
	var hold = 0
	for x in sim.units_in_bf(1 - s, bf):
		hold += sim._eff_might(x)
	var best = 0.0
	for e in sim.units:
		if int(e["side"]) == s:
			continue
		if sim.loc_bf(sim.loc_of(e)) == bf:
			continue
		var em: Variant = sim._eff_might(e)
		if mine < em + hold:
			continue
		best = maxf(best, 10.0 + float(em) * 5.0
			+ float(maxi(0, mine - em - hold)) * 2.0)
	return best




static func _ai_ambush_set_pull_value(sim: Variant, s: int, flip_might: int) -> float:
	var best = 0.0
	for b in range(3 if sim.pit_active else 2):
		if int(sim.control[b]) != s:
			continue
		best = maxf(best, sim._ai_ambush_pull_kill_value(s, b, flip_might))
	return best




static func _ai_own_turn_flip_best(sim: Variant, s: int) -> int:
	if not sim.can_ambush_flip(s, true):
		return -1
	var best = -1
	var best_v: Variant = sim.AI_AMBUSH_FLIP_MIN
	var az: Array = sim.ambush[s]
	var ats: Array = sim.ambush_turn[s]
	for i in range(az.size()):
		var cid = String(az[i])
		if not bool(sim.eff_of(cid).get("on_ambush_flip_own_pull", false)):
			continue
		if i < ats.size() and int(ats[i]) == sim.own_turn_number(s):
			continue
		var v: Variant = sim._ai_ambush_flip_value(s, i)
		if v >= best_v:
			best_v = v
			best = i
	return best




static func _ai_ambush_flip_value(sim: Variant, s: int, idx: int) -> float:
	var az: Array = sim.ambush[s]
	if idx < 0 or idx >= az.size():
		return 0.0
	var cid = String(az[idx])
	var c: Dictionary = sim.cards.get(cid, {})
	if c.is_empty():
		return 0.0
	var locs: Array = sim.ambush_loc[s]
	var loc = String(locs[idx]) if idx < locs.size() else ""
	var bf: Variant = sim.loc_bf(loc) if loc != "" else -1
	var combat_bf = -1
	if not sim.pending_combat_showdown.is_empty():
		combat_bf = int(sim.pending_combat_showdown.get("bf", -1))
	var ct: Variant = sim.primary_type(c)
	# 自己回合主动翻「翻出拉人」的伏兵（伊芙琳）：拉过来能击杀才有价值。
	if s == sim.side and bf >= 0 \
			and bool(sim.eff_of(cid).get("on_ambush_flip_own_pull", false)):
		return sim._ai_ambush_pull_kill_value(s, bf, int(c.get("might", 0)))
	if bf >= 0 and bf == combat_bf:
		var mine = 0
		for u in sim.units_in_bf(s, bf):
			mine += sim._eff_might(u)
		var foe = 0
		for u in sim.units_in_bf(1 - s, bf):
			foe += sim._eff_might(u)
		if ct == sim.CT_UNIT:
			var um = int(c.get("might", 0))
			# 战斗中翻出能翻盘（守方补单位 / 攻方加码）。
			if mine <= foe and mine + um > foe:
				return 50.0
			if mine > foe:
				return 18.0
			return 4.0
		# 防守型法术（换换乐等 trick）：只在对应战斗里翻。
		return 30.0 if sim._is_combat_trick_cid(cid) else 6.0
	# 不在战斗中：单位只按「铺场 / 抢空战场」估值；法术、装备留给防守时机。
	if bf < 0:
		return 5.0 if ct == sim.CT_UNIT else 0.0
	if not sim.units_in_bf(1 - s, bf).is_empty():
		return 0.0
	if ct == sim.CT_UNIT:
		if sim.units_in_bf(s, bf).is_empty() or int(sim.control[bf]) != s:
			return 12.0
		return 3.0
	return 0.0




static func _ai_ambush_flip_best(sim: Variant, s: int) -> int:
	if not sim.can_ambush_flip(s):
		return -1
	var best = -1
	var best_v: Variant = sim.AI_AMBUSH_FLIP_MIN
	for i in range((sim.ambush[s] as Array).size()):
		var locs: Array = sim.ambush_loc[s]
		var loc = String(locs[i]) if i < locs.size() else ""
		var bfc: Variant = sim.loc_bf(loc) if loc != "" else -1
		var colc: int = 0 if bfc == 0 else (4 if bfc == 1 else sim.RIFT)
		if colc == sim.RIFT or sim.ambush_blocked_at(s, colc):
			continue
		var v: Variant = sim._ai_ambush_flip_value(s, i)
		if v >= best_v:
			best_v = v
			best = i
	return best




static func _ai_ambush_flip_now(sim: Variant, s: int) -> bool:
	var best: Variant = sim._ai_ambush_flip_best(s)
	if best < 0:
		return false
	var duel_open: Variant = not sim.pending_counter.is_empty() \
		and String(sim.pending_counter.get("phase", "closed")) == "duel_open"
	var had_window: Variant = not sim.pending_counter.is_empty()
	if not had_window:
		var tail_ai: Variant = sim._cycle_target_item()
		sim.pending_counter = {"phase": "closed", "actor": s, "opts": [],
			"caster": int(tail_ai.get("side", -1)),
			"cid": String(tail_ai.get("cid", "")),
			"energy": 0, "power": 0}
	var ok: Variant = sim.ambush_flip(s, best, 0)
	if not ok:
		if not had_window:
			sim.pending_counter = {}
		return false
	# 战斗法术对决：翻牌用掉本步优先权 → 交给对决开环问另一方（与 [伏击] 单位同口径）。
	if duel_open and sim.pending_counter.is_empty() \
			and sim.pending_target.is_empty() and sim.pending_extra_cost.is_empty():
		sim._duel_open_after_action(s)
	return true


