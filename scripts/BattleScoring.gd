extends RefCounted
## BattleScoring（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func own_turn_number(sim: Variant, s: int) -> int:
	return int(sim.own_turns[s])




static func _holds_this_turn(sim: Variant, s: int) -> int:
	var n = 0
	var pre = "%d_" % s
	for k in sim.scored.keys():
		if String(k).begins_with(pre):
			n += 1
	return n




static func _enemy_score_blocked(sim: Variant, s: int) -> bool:
	return sim.BATTLE_SCORE._enemy_score_blocked(sim, s)




static func _apply_unit_conquer_effects(sim: Variant, s: int, bf: int, u: Dictionary,
		allow_uncontrolled: bool = true) -> void:
	var ue: Dictionary = sim.eff_of(String(u["cid"]))
	# 瑟提：当我征服一处战场时 → 获得 [增益]
	if bool(ue.get("on_conquer_gain_self", false)):
		sim._grant_gain(u)
		sim.log_line("  「%s」征服战场 → 获得 [增益]（现 %d）" % [
			sim.card_name(String(u["cid"])), int(u["gain"])], "good")
	# 劫·落影无声：当我征服一处战场时 → 打出一名 0[S]「影分身」到你的基地
	if bool(ue.get("on_conquer_spawn_shadow_clone", false)):
		sim._spawn_shadow_clone_token(s)
		sim.log_line("  「%s」征服 → 基地打出一名 0[S]「影分身」" % [
			sim.card_name(String(u["cid"]))], "good")
	# 奇亚娜：征服 → 抽 1 或召出 1 枚休眠符文（声明式流程）
	if bool(ue.get("on_conquer_draw_or_channel", false)):
		sim.log_line("  「%s」征服：选择抽 1 或召出休眠符文" % [
			sim.card_name(String(u["cid"]))], "sys")
		sim.EffectFlow.start(sim, s, "qiyana_conquer",
			{"uid": int(u["uid"]), "cid": String(u["cid"])})
	# 卡莎：征服 → 从废牌堆免费打出一张费用低于你当前分数的法术，然后回收
	if bool(ue.get("on_conquer_play_trash_spell_below_score", false)):
		var ks_max: Variant = int((sim.ps[s] as Dictionary).get("score", 0))
		var ks_tr: Array = sim.ps[s]["trash"]
		var ks_opts: Array = []
		var ks_acts: Array = []
		for i_ks in range(ks_tr.size() - 1, -1, -1):
			var ksc: Dictionary = sim.cards.get(String(ks_tr[i_ks]), {})
			if sim.primary_type(ksc) != sim.CT_SPELL:
				continue
			if int(ksc.get("energy", 0)) >= ks_max:
				continue
			var ks_pw = int(ksc.get("power", 0))
			if ks_pw > 0 and not sim._cost_affordable(s,
					{"power": ks_pw, "domain": String(ksc.get("power_domain", ""))}):
				continue
			var ks_cid = String(ks_tr[i_ks])
			ks_opts.append("打出「%s」（费 %d）" % [sim.card_name(ks_cid),
				int(ksc.get("energy", 0))])
			ks_acts.append({"type": "trash_spell", "cid": ks_cid})
		if ks_opts.is_empty():
			sim.log_line("  「%s」征服：废牌堆没有费用低于 %d 的可支付法术" % [
				sim.card_name(String(u["cid"])), ks_max], "sys")
		else:
			ks_opts.append("不打出")
			ks_acts.append({"type": "skip"})
			sim.pending_target = {"side": s, "kind": "choice", "cid": String(u["cid"]),
				"src_uid": int(u["uid"]), "options": ks_opts,
				"option_actions": ks_acts,
				"title": "卡莎：从废牌堆打出一张法术"}
			sim.log_line("  「%s」征服：选择一张废牌堆法术打出（或跳过）" % [
				sim.card_name(String(u["cid"]))], "sys")
	# 嘉文四世：征服 → 此处有 [部署] 友方装备则召出一枚休眠符文。
	if bool(ue.get("on_conquer_channel_if_deployed_gear", false)):
		var j4_has = false
		if bf >= 0 and bf < sim.deployed.size():
			for j4_g in (sim.deployed[bf] as Array):
				if int((j4_g as Dictionary).get("side", -1)) == s \
						and bool(sim.eff_of(String((j4_g as Dictionary).get("cid", "")))
							.get("deploy", false)):
					j4_has = true
					break
		if j4_has:
			sim.channel_exhausted_rune(s, 1)
			sim.log_line("  「%s」征服：此处有 [部署] 友方装备 → 召出 1 枚休眠符文" % [
				sim.card_name(String(u["cid"]))], "good")
		else:
			sim.log_line("  「%s」征服：此处没有 [部署] 友方装备 → 不召符文" % [
				sim.card_name(String(u["cid"]))], "sys")
	# 凯南：征服 → 可支付某张废牌堆法术的等额 [流转] 费用将其打出，然后放逐。
	if bool(ue.get("on_conquer_flow_play_trash_spell", false)):
		var kn_opts: Array = []
		var kn_acts: Array = []
		var kn_best = ""
		var kn_best_e = -1
		for kn_t in (sim.ps[s]["trash"] as Array):
			var kn_cid = String(kn_t)
			var kn_c: Dictionary = sim.cards.get(kn_cid, {})
			if sim.primary_type(kn_c) != sim.CT_SPELL:
				continue
			var kn_cost = {"energy": int(kn_c.get("energy", 0)),
				"power": int(kn_c.get("power", 0)),
				"domain": String(kn_c.get("power_domain", ""))}
			if not sim._cost_affordable(s, kn_cost):
				continue
			kn_opts.append("以 [流转] 打出「%s」（费 %d）" % [
				sim.card_name(kn_cid), int(kn_cost["energy"])])
			kn_acts.append({"type": "kennen_flow_play", "cid": kn_cid,
				"src": String(u["cid"])})
			if int(kn_cost["energy"]) > kn_best_e:
				kn_best_e = int(kn_cost["energy"])
				kn_best = kn_cid
		if kn_opts.is_empty():
			sim.log_line("  「%s」征服：废牌堆没有可支付 [流转] 费用的法术 → 不打出" % [
				sim.card_name(String(u["cid"]))], "sys")
		elif sim._ai_decides(s):
			sim._resolve_choice_action(s, {"type": "kennen_flow_play",
				"cid": kn_best, "src": String(u["cid"])})
		else:
			kn_opts.append("不打出")
			kn_acts.append({"type": "skip"})
			sim.pending_target = {"side": s, "kind": "choice", "cid": String(u["cid"]),
				"src_uid": int(u["uid"]), "options": kn_opts,
				"option_actions": kn_acts,
				"title": "凯南：从废牌堆以 [流转] 打出一张法术"}
			sim.log_line("  「%s」征服：选择一张废牌堆法术以 [流转] 打出（或跳过）" % [
				sim.card_name(String(u["cid"]))], "sys")
	# 兰博：征服 → 可回收另一名友方单位，从废牌堆打出一名「机械」单位（减其战力费用）
	if bool(ue.get("on_conquer_recycle_play_mech", false)):
		var rb_opts: Array = []
		var rb_acts: Array = []
		for rb_u in sim.units:
			if int(rb_u["side"]) != s or int(rb_u["uid"]) == int(u["uid"]):
				continue
			if String(rb_u.get("cid", "")) == "" or bool(rb_u.get("is_token", false)):
				continue
			rb_opts.append("回收「%s」（%d[S]）" % [
				sim.card_name(String(rb_u["cid"])), sim._eff_might(rb_u)])
			rb_acts.append({"type": "rumble_recycle", "uid": int(rb_u["uid"]),
				"cid": String(u["cid"])})
		if rb_opts.is_empty():
			sim.log_line("  「%s」征服：没有其他友方单位可回收 → 不发动" % [
				sim.card_name(String(u["cid"]))], "sys")
		else:
			rb_opts.append("不发动")
			rb_acts.append({"type": "skip"})
			sim.pending_target = {"side": s, "kind": "choice", "cid": String(u["cid"]),
				"src_uid": int(u["uid"]), "options": rb_opts,
				"option_actions": rb_acts,
				"title": "兰博：回收一名友方单位以从废牌堆打出机械单位"}
			sim.log_line("  「%s」征服：选择回收一名友方单位（或跳过）" % [
				sim.card_name(String(u["cid"]))], "sys")
	# 自适应机器人：征服 → 可摧毁一件装备；若如此做，获得 [增益]（声明式流程）
	if bool(ue.get("on_conquer_destroy_gear_gain", false)):
		sim.log_line("  「%s」征服：选择一件装备摧毁（或跳过）" % [
			sim.card_name(String(u["cid"]))], "sys")
		sim.EffectFlow.start(sim, s, "adaptive_destroy_gear_gain",
			{"uid": int(u["uid"]), "cid": String(u["cid"])})
	# 冷酷追击：本回合内该单位征服后 → 可移回基地（原型默认执行）
	if bool(u.get("conquer_move_base", false)):
		u["conquer_move_base"] = false
		sim.place_unit(u, sim.LOC_BASE)
		sim.log_line("  「%s」征服后移回基地（冷酷追击）" % [
			sim.card_name(String(u["cid"]))], "good")
	# 永恩：当我征服一处战场时 → 对基地中的一名敌方单位造成等同我战力的伤害
	if allow_uncontrolled and bool(ue.get("on_conquer_damage_base", false)):
		var base_foes: Array = []
		for eo in sim.units:
			if int(eo["side"]) != s and sim.bf_of(int(eo["col"]), int(eo["row"])) == -1:
				base_foes.append(eo)
		base_foes.sort_custom(func(a, b): return sim._eff_might(a) > sim._eff_might(b))
		if not base_foes.is_empty():
			var bt: Dictionary = base_foes[0]
			if sim.shield_gate(s, bt):
				var bdmg: Variant = sim._eff_might(u)
				bt["damage"] = int(bt["damage"]) + bdmg
				sim.log_line("  「%s」征服 → 对基地「%s」造成 %d 点伤害" % [
					sim.card_name(String(u["cid"])), sim.card_name(String(bt["cid"])), bdmg], "bad")
				if sim._lethal_or_replacement(bt):
					sim.kill_unit(bt)
	# 卢锡安：每回合首次征服 → 让我变为活跃
	if bool(ue.get("on_conquer_ready_once", false)) \
			and not bool(u.get("conquer_ready_done", false)):
		u["conquer_ready_done"] = true
		u["exhausted"] = false
		sim._on_unit_ready(u)
		sim.log_line("  「%s」本回合首次征服 → 变为活跃" % [
			sim.card_name(String(u["cid"]))], "good")
	# SFD 坏坏魄罗：征服一处战场 → 打出一个休眠「金币」
	var ocn = int(ue.get("on_conquer_coin", 0))
	if ocn > 0:
		for _ci2 in range(ocn):
			sim.deploy_coin(s, false)
		sim.log_line("  「%s」征服战场 → 打出 %d 个休眠「金币」" % [
			sim.card_name(String(u["cid"])), ocn], "good")
	# 斯维因：本回合打出过非指示物单位、非指示物装备与法术 → 获得 1 分
	if bool(ue.get("score_if_played_three_types", false)) \
			and int(sim.unit_played_this_turn[s]) > 0 \
			and int(sim.gear_played_this_turn[s]) > 0 \
			and int(sim.spell_played_this_turn[s]) > 0:
		sim._grant_bonus_score(s, "斯维因·本回合已打出单位/装备/法术")
	# UNL 绯红印记树怪：征服此处时的征服效果额外触发一次
	var times = 1
	if bool(ue.get("double_conquer_effect", false)):
		times = 2
		sim.log_line("  「%s」：征服效果额外触发一次" % sim.card_name(String(u["cid"])), "gold")
	var cb = int(ue.get("on_conquer_buff_ally", 0))
	if cb > 0:
		for _t in range(times):
			var ally_pick: Dictionary = {}
			for au in sim.units:
				if int(au["side"]) == s and int(au["uid"]) != int(u["uid"]):
					ally_pick = au
					break
			if ally_pick.is_empty():
				sim.log_line("  「%s」征服触发：没有其他友方单位可获得 [增益]" % [
					sim.card_name(String(u["cid"]))], "sys")
				break
			ally_pick["buff_s"] = int(ally_pick.get("buff_s", 0)) + cb
			sim.log_line("  「%s」征服触发：给予「%s」本回合 [S]+%d" % [
				sim.card_name(String(u["cid"])), sim.card_name(String(ally_pick["cid"])), cb], "good")
	# 诺克萨斯爆破手：征服时可摧毁一件法力费用不高于我的战力的装备
	if bool(ue.get("on_conquer_destroy_gear_below_might", false)):
		var my_m: Variant = sim._eff_might(u)
		var pick_g: Dictionary = {}
		var pick_e = -1
		for gs2 in [1 - s, s]:
			for gg2 in (sim.gear[gs2] as Array):
				var ge = 0
				var gc2: Dictionary = gg2.get("card", {}) as Dictionary
				if not gc2.is_empty():
					ge = int(gc2.get("energy", 0))
				elif sim.cards.has(String(gg2["cid"])):
					ge = int(sim.cards[String(gg2["cid"])].get("energy", 0))
				if ge <= my_m and ge > pick_e:
					pick_e = ge
					pick_g = gg2
			if not pick_g.is_empty():
				break
		if pick_g.is_empty():
			sim.log_line("  「%s」征服触发：没有费用不高于 %d 的装备可摧毁" % [
				sim.card_name(String(u["cid"])), my_m], "sys")
		else:
			sim._destroy_gear_by_uid(int(pick_g["uid"]))
			sim.log_line("  「%s」征服触发：摧毁装备（费用 %d ≤ 战力 %d）" % [
				sim.card_name(String(u["cid"])), pick_e, my_m], "good")
	var rh = int(ue.get("on_conquer_return_hand", 0))
	if rh > 0:
		if sim.available_energy(s) >= rh:
			sim._pay_single(s, {"energy": rh})
			sim.sync_rune_counters(s)
			sim._return_unit_to_hand(u)
			sim.log_line("  「%s」征服触发：支付 %d 点法力 → 返回手牌" % [
				sim.card_name(String(u["cid"])), rh], "good")
		else:
			sim.log_line("  「%s」征服触发：法力不足以支付返回手牌费用 → 留在战场" % [
				sim.card_name(String(u["cid"]))], "sys")



static func try_score(sim: Variant, s: int, bf: int, kind: String) -> void:
	sim.BATTLE_SCORE.try_score(sim, s, bf, kind)




static func _move_empower_offer(sim: Variant, s: int, cid: String) -> void:
	var srcs: Array = sim._move_empower_src_candidates(s)
	if srcs.is_empty():
		sim.log_line("%s 打出「%s」：没有可解除强化的友方物体 → 不发动" % [
			sim.side_name(s), sim.card_name(cid)], "sys")
		return
	if sim.ui_reactions and sim._human_controls(s) and not sim._ai_decides(s):
		var opts: Array = []
		var acts: Array = []
		for dv in srcs:
			var d: Dictionary = dv
			opts.append("解除%s的强化" % String(d.get("label", "")))
			acts.append({"type": "move_empower_src", "s": s, "cid": cid,
				"src": d.duplicate(true)})
		sim.pending_target = {"side": s, "kind": "choice", "cid": cid, "src_uid": -1,
			"title": "黑心商人：解除哪个物体的强化？",
			"options": opts, "option_actions": acts}
		sim.log_line("%s 打出「%s」：选择要解除强化的物体" % [
			sim.side_name(s), sim.card_name(cid)], "sys")
		sim.changed.emit()
		return
	# AI / 无头：保持原自动口径（最高战力优先）。
	var src: Dictionary = srcs[0]
	for dv2 in srcs:
		var d2: Dictionary = dv2
		if int(d2.get("might", 0)) > int(src.get("might", 0)):
			src = d2
	sim._move_empower_remove(s, src)
	var tgts: Array = sim._move_empower_tgt_candidates(s)
	if tgts.is_empty():
		sim.log_line("  「%s」：没有可强化的友方单位/装备 → 强化转移落空" % [
			sim.card_name(cid)], "sys")
		return
	var tgt: Dictionary = tgts[0]
	for dv3 in tgts:
		var d3: Dictionary = dv3
		if int(d3.get("might", 0)) > int(tgt.get("might", 0)):
			tgt = d3
	sim._move_empower_grant(s, tgt)
	sim.log_line("  「%s」：解除「%s」的强化 → 强化「%s」" % [
		sim.card_name(cid), sim._move_empower_name(s, src), sim._move_empower_name(s, tgt)], "gold")




static func _move_empower_src_candidates(sim: Variant, s: int) -> Array:
	var out: Array = []
	for uv in sim.units:
		var u: Dictionary = uv
		if int(u["side"]) != s or int(u.get("empowered", 0)) <= 0:
			continue
		out.append({"kind": "unit", "uid": int(u["uid"]),
			"label": "「%s」" % sim.card_name(String(u["cid"])),
			"might": sim._eff_might(u)})
	for gv in (sim.gear[s] as Array):
		var g: Dictionary = gv
		if int(g.get("empowered", 0)) <= 0:
			continue
		out.append({"kind": "gear", "uid": int(g["uid"]),
			"label": "装备「%s」" % sim.card_name(String(g.get("cid", ""))),
			"might": 0})
	var ld: Dictionary = sim.legend_def_for(s)
	if bool(sim.legend_empowered[s]) and not ld.is_empty():
		out.append({"kind": "legend", "side": s,
			"label": "传奇「%s」" % sim.legend_name_for(s), "might": 0})
	return out




static func _move_empower_tgt_candidates(sim: Variant, s: int) -> Array:
	var out: Array = []
	for uv in sim.units:
		var u: Dictionary = uv
		if int(u["side"]) != s:
			continue
		var mx: Variant = int(sim.kw_of(u).get("empower_max", 1))
		if int(u.get("empowered", 0)) >= mx:
			continue
		out.append({"kind": "unit", "uid": int(u["uid"]),
			"label": "「%s」" % sim.card_name(String(u["cid"])),
			"might": sim._eff_might(u)})
	for gv in (sim.gear[s] as Array):
		var g: Dictionary = gv
		var gmx: Variant = int(sim.gear_eff_of(g).get("empower_max", 1))
		if int(g.get("empowered", 0)) >= gmx:
			continue
		out.append({"kind": "gear", "uid": int(g["uid"]),
			"label": "装备「%s」" % sim.card_name(String(g.get("cid", ""))),
			"might": 0})
	var ld: Dictionary = sim.legend_def_for(s)
	if not ld.is_empty() and ld.has("empower") and not bool(sim.legend_empowered[s]):
		out.append({"kind": "legend", "side": s,
			"label": "传奇「%s」" % sim.legend_name_for(s), "might": 0})
	return out




static func _move_empower_name(sim: Variant, s: int, d: Dictionary) -> String:
	match String(d.get("kind", "")):
		"legend":
			return sim.legend_name_for(s)
		"unit":
			return sim.card_name(String(sim.unit_by_id(int(d.get("uid", -1))).get("cid", "")))
		_:
			return sim.card_name(String(sim._gear_by_uid(int(d.get("uid", -1))).get("cid", "")))




static func _move_empower_remove(sim: Variant, s: int, d: Dictionary) -> void:
	match String(d.get("kind", "")):
		"unit":
			var u: Variant = sim.unit_by_id(int(d.get("uid", -1)))
			if not u.is_empty():
				u["empowered"] = maxi(0, int(u.get("empowered", 0)) - 1)
		"gear":
			var g: Variant = sim._gear_by_uid(int(d.get("uid", -1)))
			if not g.is_empty():
				g["empowered"] = maxi(0, int(g.get("empowered", 0)) - 1)
		"legend":
			sim.legend_empowered[s] = false




static func _move_empower_grant(sim: Variant, s: int, d: Dictionary) -> void:
	match String(d.get("kind", "")):
		"unit":
			var u: Variant = sim.unit_by_id(int(d.get("uid", -1)))
			if not u.is_empty():
				u["empowered"] = maxi(1, int(u.get("empowered", 0)) + 1)
		"gear":
			var g: Variant = sim._gear_by_uid(int(d.get("uid", -1)))
			if not g.is_empty():
				g["empowered"] = maxi(1, int(g.get("empowered", 0)) + 1)
		"legend":
			sim.legend_empowered[s] = true




static func _grant_gain(sim: Variant, u: Dictionary, n: int = 1) -> void:
	if u.is_empty():
		return
	u["gain"] = int(u.get("gain", 0)) + n
	if bool(sim.eff_of(String(u.get("cid", ""))).get("empowered_ready", false)) \
			and bool(u.get("exhausted", false)):
		u["exhausted"] = false
		sim._on_unit_ready(u)
		sim.log_line("  「%s」获得 [增益] → 变为活跃" % sim.card_name(String(u["cid"])), "good")
	# 雾临剑冢（装备）：每当你给予一名友方单位 [增益]，可支付 [C] 横置此牌 → 让该单位活跃。
	var gs = int(u.get("side", -1))
	if gs < 0 or gs >= sim.gear.size():
		return
	for g_gain in (sim.gear[gs] as Array):
		if not bool(sim.gear_eff_of(g_gain).get("on_gain_ready_self", false)):
			continue
		if bool(g_gain.get("exhausted", false)):
			continue
		if not sim._cost_affordable(gs, {"power_any": 1}, false, true):
			continue
		sim._pay_single(gs, {"power_any": 1}, "", true)
		sim.sync_rune_counters(gs)
		g_gain["exhausted"] = true
		var was_ex = bool(u.get("exhausted", false))
		u["exhausted"] = false
		if was_ex:
			sim._on_unit_ready(u)
		sim.log_line("  「%s」：你给予 [增益] → 支付 [C] 横置装备，「%s」变为活跃" % [
			sim.card_name(String((g_gain as Dictionary)["cid"])),
			sim.card_name(String(u["cid"]))], "good")
		break




static func _grant_bonus_score(sim: Variant, s: int, reason: String) -> void:
	sim.BATTLE_SCORE._grant_bonus_score(sim, s, reason)


