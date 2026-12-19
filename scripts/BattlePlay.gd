extends RefCounted
## BattlePlay（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func play_card(sim: Variant, hi: int, col: int, haste_pay: bool = false, row: int = -1,
		allow_uncontrolled_bf: bool = false) -> bool:
	if not sim.ui_reactions:
		return sim._play_card_impl(hi, col, haste_pay, row, allow_uncontrolled_bf)
	sim._fepr_enter(sim.FeprStage.CONFIRM)
	var ok: Variant = sim._play_card_impl(hi, col, haste_pay, row, allow_uncontrolled_bf)
	sim._fepr_exit()
	return ok




static func _play_card_impl(sim: Variant, hi: int, col: int, haste_pay: bool = false, row: int = -1,
		allow_uncontrolled_bf: bool = false) -> bool:
	if not sim.pending_counter.is_empty():
		return false
	var p: Dictionary = sim.ps[sim.side]
	var hand: Array = p["hand"]
	if hi < 0 or hi >= hand.size():
		return false
	var cid = String(hand[hi])
	if not sim.can_play(cid):
		return false
	if bool(sim.play_ban[sim.side]):
		return false
	if col == sim.RIFT:
		return false
	var c: Dictionary = sim.cards[cid]
	var eff: Variant = sim.eff_of(cid)
	sim.last_played_energy = int(c.get("energy", 0))
	# 打出前「消耗任意数量增益 / 摧毁任意数量友方」降费：先让玩家选
	if (bool(eff.get("prepay_consume_gains_any", false))
			or bool(eff.get("prepay_destroy_friends_any", false))) \
			and not bool(sim.preplay_decided[sim.side]):
		if sim.ui_reactions and not sim._ai_side_of(sim.side):
			sim.preplay_choice = {"side": sim.side, "cid": cid, "col": col,
				"row": row, "haste": haste_pay}
			sim._open_preplay_choice(sim.side)
			sim.changed.emit()
			return true
		# AI / 无头：增益自动全消耗；摧毁友方默认 0 个（不自伤）
		sim.preplay_decided[sim.side] = true
		if bool(eff.get("prepay_consume_gains_any", false)):
			var pg_max: Variant = sim._preplay_max_discount(sim.side, cid)
			var pg_left = pg_max
			for pg_u2 in sim.units:
				if int(pg_u2["side"]) != sim.side or pg_left <= 0:
					continue
				while pg_left > 0 and int(pg_u2.get("gain", 0)) > 0:
					pg_u2["gain"] = int(pg_u2["gain"]) - 1
					pg_left -= 1
			sim.preplay_discount[sim.side] = pg_max
		else:
			sim.preplay_discount[sim.side] = 0
	# ---------- 通用额外费用（UNL 第 10 批） ----------
	# 官方口径：「你可以选择支付 X，作为打出此牌的额外费用」→ UI 弹窗由玩家决定；
	# 「你必须摧毁一名友方单位」→ 强制，付不起时由 play_block_reason 直接拦下。
	var ec: Dictionary = sim.all_kw_of(cid).get("extra_cost", {})
	# FAQ 5：通用 extra_cost.destroy_friendly 先选目标，等法力/符能付完再摧毁。
	var ec_deferred_destroy: Array = []
	var decided: Variant = not sim.extra_cost_decision.is_empty() \
		and String(sim.extra_cost_decision.get("cid", "")) == cid
	if not decided:
		sim.extra_cost_destroyed_cost = {}
	# AI 侧不弹玩家确认浮层（没人会去点，会死锁），按自动「能付则付」结算
	if not ec.is_empty() and not decided and sim.ui_reactions \
			and (sim._human_controls(sim.side) or sim._policy_controls(sim.side)) \
			and bool(ec.get("optional", false)) and sim.extra_cost_affordable(sim.side, ec):
		sim.pending_extra_cost = {
			"side": sim.side, "cid": cid, "hi": hi, "col": col, "row": row,
			"haste_pay": haste_pay, "via": "play_card", "gear_uid": -1,
			"spec": ec, "title": sim.card_name(cid),
			"options": ["支付 %s" % sim.extra_cost_desc(ec), "不支付，按基础效果结算"],
		}
		sim.extra_cost_declined_cid = ""
		sim.log_line("%s「%s」：等待确认额外费用（%s）" % [
			sim.side_name(sim.side), sim.card_name(cid), sim.extra_cost_desc(ec)], "sys")
		sim.changed.emit()
		return true
	# 追猎雪狼：强制摧毁指定属性的友方单位作为额外费用——人类玩家自己选哪一名。
	var edt_tags: Array = eff.get("extra_destroy_friendly_tags", [])
	if not edt_tags.is_empty() and sim.ui_reactions \
			and not sim._ai_side_of(sim.side) \
			and not bool(sim.preplay_tag_destroy_decided[sim.side]):
		var edt_cands: Array = []
		for edt_u in sim.units:
			if int(edt_u["side"]) != sim.side:
				continue
			var edt_ut: Array = ((edt_u.get("card", {}) as Dictionary).get("tags", [])) as Array
			var edt_ok = false
			for edt_t in edt_tags:
				if edt_ut.has(String(edt_t)):
					edt_ok = true
					break
			if edt_ok:
				edt_cands.append(edt_u)
		if not edt_cands.is_empty():
			var edt_opts: Array = []
			var edt_acts: Array = []
			for edt_c in edt_cands:
				edt_opts.append("摧毁友方单位「%s」" % sim.card_name(String(edt_c["cid"])))
				edt_acts.append({"type": "preplay_tag_destroy", "uid": int(edt_c["uid"]),
					"s": sim.side, "hi": hi, "col": col, "row": row, "haste": haste_pay})
			edt_opts.append("取消打出")
			edt_acts.append({"type": "preplay_cancel", "s": sim.side})
			sim.pending_target = {"side": sim.side, "kind": "choice", "cid": cid,
				"src_uid": -1, "options": edt_opts, "option_actions": edt_acts,
				"title": "追猎雪狼：选择要摧毁的友方单位",
				"description": "官方原文：你必须摧毁一名自己控制的指定属性单位，作为打出我的额外费用。你可以选择将我 [伏击] 至该单位所在的战场。"}
			sim.log_line("%s「%s」：选择要摧毁的友方单位（或取消打出）" % [
				sim.side_name(sim.side), sim.card_name(cid)], "sys")
			sim.changed.emit()
			return true
	# 可选/强制额外费用（原型自动「能付则付」）；影响后续减费与 on_play 条件
	sim._prepay_optional(sim.side, cid, c, eff)
	if not ec.is_empty():
		var ec_paid = false
		if decided:
			ec_paid = bool(sim.extra_cost_decision.get("paid", false))
			var pay_later: Variant = bool(sim.extra_cost_decision.get("pay_later", false))
			var gain_pick: Variant = int(sim.extra_cost_decision.get("gain_uid", -1))
			sim.extra_cost_decision = {}
			sim.extra_cost_declined_cid = ""
			# 玩家在浮层里选了「支付」→ 到这里才真正扣（见 resolve_extra_cost）
			if ec_paid and pay_later:
				var ec_pay = ec.duplicate(true)
				if gain_pick >= 0:
					ec_pay["gain_uid"] = gain_pick
				if not sim.pay_extra_cost(sim.side, ec_pay, -1, true, ec_deferred_destroy):
					return false
		elif sim.extra_cost_affordable(sim.side, ec):
			# 无头回归 / 强制费用：能付则付，保持既有自动结算口径
			ec_paid = sim.pay_extra_cost(sim.side, ec, -1, true, ec_deferred_destroy)
		if not ec_deferred_destroy.is_empty():
			sim.play_extra["deferred_destroy_uids"] = ec_deferred_destroy.duplicate()
			sim.play_extra["deferred_destroy_cid"] = cid
		sim.play_extra["extra_paid"] = ec_paid
		sim.last_play_extra["extra_paid"] = ec_paid
		if ec_paid:
			# 复用既有 on_play_if_paid 链（缜密的调查员：付了 2 经验才弃牌抽牌）
			sim.play_extra["paid"] = true
			sim.last_play_extra["paid"] = true
			# 荣耀召唤：支付「消耗增益」后无视本法术费用
			if bool(ec.get("ignore_cost", false)):
				sim.play_extra["ignore_cost"] = true
				sim.last_play_extra["ignore_cost"] = true
	if not sim.extra_cost_destroyed_cost.is_empty():
		sim.play_extra["destroyed_cost"] = sim.extra_cost_destroyed_cost.duplicate(true)
		sim.last_play_extra["destroyed_cost"] = sim.extra_cost_destroyed_cost.duplicate(true)
	# VEN 卡型分流：法术打出即结算后进废牌堆；装备进入装备区；单位走原有落点路径。
	var ptype: Variant = sim.primary_type(c)
	if ptype == sim.CT_SPELL:
		return sim._play_spell(hi, cid, c, eff)
	if ptype == sim.CT_GEAR:
		# 玩家直接点了战场落点（col/row 指向战场）→ 把该战场传给 [部署]，
		# 不再要求先点基地再选一次战场。
		var bf_hint = -1
		# 只有明确点到战场行（UI 会传 BF_ROW）才直接部署；AI 传基地列时不猜战场。
		if row == sim.BF_ROW:
			bf_hint = sim.bf_of(col, sim.BF_ROW)
		return sim._play_gear(hi, cid, c, eff, false, bf_hint)
	# 落点：部署行（默认）或开放的战场（打开放战场能力）
	var dep: int = sim.DEPLOY[sim.side]
	var land_row = dep
	if row >= 0:
		land_row = row
		# 直接落到战场时校验：以 open_bf_cells 为准（己方控制 / 开放战场 /
		# 亡花掠食者·无畏先锋的敌方控制战场 / 雷恩加尔的有敌方单位战场 等都会列在这里）。
		if land_row == sim.BF_ROW:
			var bf_r: Variant = sim.bf_of(col, sim.BF_ROW)
			var ok_r = bf_r >= 0 and allow_uncontrolled_bf
			if not ok_r and bf_r >= 0:
				for cell_ok in sim.open_bf_cells(sim.side, cid):
					if int(cell_ok["c"]) == col:
						ok_r = true
						break
			if not ok_r:
				sim.log_line("%s「%s」：目标战场不归你控制 → 改为落到基地" % [sim.side_name(sim.side), sim.card_name(cid)], "sys")
				land_row = dep
	elif sim.unit_play_landing_bf(sim.side, cid, col) >= 0:
		# 传入的是战场列 → 尝试打出到开放战场
		# open_bf_cells 已包含「你控制的战场」，此处不再额外放行，避免绕过落岩之径等禁落点。
		land_row = sim.BF_ROW
	# UNL 追猎雪狼：额外费用摧毁的友方单位所在战场可作为落点（即使该处没有其他单位）
	if sim.play_extra.has("destroyed_bf") \
			and not (eff.get("extra_destroy_friendly_tags", []) as Array).is_empty():
		var db0: Variant = int(sim.play_extra["destroyed_bf"])
		if db0 >= 0:
			col = int(sim.play_extra["destroyed_col"])
			land_row = sim.BF_ROW
	# SFD 栖息的冥龙：只能打到本回合征服过的战场
	if bool(eff.get("play_only_conquered_bf", false)):
		var only_bf: Variant = sim.bf_of(col, land_row)
		if only_bf == -1 or not (sim.conquered_this_turn[sim.side] as Array).has(only_bf):
			sim.log_line("%s「%s」只能打出到本回合征服过的战场 → 打出失败" % [
				sim.side_name(sim.side), sim.card_name(cid)], "sys")
			return false
	# 格子不再限制单位数量：同格可叠放任意数量（含敌我混叠）
	# [急速]：可选额外支付「1 法力 + 1 枚对应色符能」，以活跃状态进场。
	var hcost: Variant = sim.haste_extra_cost(sim.side, cid)
	var haste = bool(eff.get("haste", false)) and haste_pay
	var extra_energy = 0
	var pay_c: Dictionary = c
	var pay_c_copied = false
	if haste and not sim.can_pay_haste(sim.side, cid):
		sim.log_line("%s「%s」：付不起 [急速] 额外费用 → 改为休眠进场" % [
			sim.side_name(sim.side), sim.card_name(cid)], "sys")
		haste = false
	if haste:
		extra_energy = int(hcost["energy"])
		if int(hcost["power"]) > 0:
			pay_c = c.duplicate(true)
			pay_c_copied = true
			pay_c["power"] = int(c.get("power", 0)) + int(hcost["power"])
			# 原卡没有符能费用时，额外符能决定回收颜色；已有符能则沿用原色。
			if int(c.get("power", 0)) == 0:
				pay_c["power_domain"] = String(hcost["power_domain"])
	# 龙栖峰：以 [A][A] 作为额外费用打出「龙」单位到此处（[A] = 回收任意色符文）。
	# 只有「本来不能打到这里、靠龙栖峰授权」时才收；己方控制/其它已授权落点不额外收费。
	if land_row == sim.BF_ROW \
			and sim.bf_id(sim.bf_of(col, land_row)) == "ven-157-166" \
			and ((c.get("tags", []) as Array).has("Dragon")) \
			and sim._roost_route_only(sim.side, cid, col):
		var roost_pw = int(c.get("power", 0))
		var roost_field: Array = sim.ps[sim.side]["rune_field"]
		if roost_field.size() < roost_pw + 2:
			sim.log_line("%s 无法支付「龙栖峰」的 [A][A]（需回收 %d+2 枚符文，场上仅 %d 枚）→ 不打出" % [
				sim.side_name(sim.side), roost_pw, roost_field.size()], "bad")
			return false
		if not pay_c_copied:
			pay_c = c.duplicate(true)
			pay_c_copied = true
		pay_c["power_any_extra"] = 2
	# 猎风广场：每名玩家每回合在此处打出的首个单位/装备 -[1]。
	# 必须先确认落点（land_row），否则打到基地的牌不该享受。
	var gale_bf = -1
	var gale_disc = 0
	if land_row == sim.BF_ROW:
		gale_bf = sim.bf_of(col, land_row)
		if gale_bf >= 0 and sim.bf_id(gale_bf) == "rad-163-167" \
				and sim._gale_ready(sim.side, gale_bf):
			gale_disc = 1
	var pay: Dictionary = sim.spend_runes(sim.side, pay_c, extra_energy, gale_disc)
	if gale_disc > 0:
		sim._bf_first(sim.side, gale_bf, "gale")
		sim.log_line("  「猎风广场」：本回合首个在此处打出的单位/装备 → 费用 -[1]", "good")
	sim._pay_return_gear_cost(sim.side, cid)
	# FAQ 5 / 357.1-357.2：法力/符能付完后再付「摧毁友方单位」。
	sim._resolve_deferred_destroy_cost(sim.side, cid)
	sim._resolve_deferred_extra_destroy_cost(sim.side, cid)
	# UNL 波比：减费发生在付款之前，经验在付款后扣除
	if int(sim.play_extra.get("xp_reduce", 0)) > 0:
		sim.xp[sim.side] = int(sim.xp[sim.side]) - int(sim.play_extra["xp_reduce"])
		sim.log_line("  「%s」：扣除 %d 经验作为额外费用（剩 %d）" % [
			sim.card_name(cid), int(sim.play_extra["xp_reduce"]), int(sim.xp[sim.side])], "gold")
	hand.remove_at(hi)
	# 单位打出：无响应时机、不弹确认窗（维护者 2026-11-15 口径）——
	# 压一条非阻塞的打出动画事件，UI 层播「卡牌飞向落点」的动画展示。
	# 2026-11-16 维护者：我方打出也要这套效果（原来只给 AI 侧 push），改双方都推。
	if sim.ui_reactions:
		sim.fx_push("unit_play", {"side": sim.side, "cid": cid,
			"col": col, "row": land_row})
	# 约德尔探险家：打出高符能费用卡牌的触发
	sim._on_power_card_triggers(sim.side, cid, int(pay["power"]))
	# 粗鲁的海盗：减费已按「弃 1 张手牌作为额外费用」计入 → 此时补弃 1 张
	if int(eff.get("cost_reduce_discard", 0)) > 0 and not hand.is_empty():
		sim._queue_discard(sim.side, cid, 1, 0)
	# 熔浆巨龙在场 → 友方以活跃状态进场
	var active = haste
	if sim.bf_next_unit_haste[sim.side] and sim.primary_type(c) == sim.CT_UNIT:
		active = true
		sim.bf_next_unit_haste[sim.side] = false
		sim.log_line("  「野火帮秘密基地」：本回合下一名单位以活跃状态进场", "good")
	# 太阳圆盘 [T]：[鼓舞] → 本回合打出的下一名单位以活跃状态进场。
	if bool(sim.next_unit_active_entry[sim.side]) and sim.primary_type(c) == sim.CT_UNIT:
		sim.next_unit_active_entry[sim.side] = false
		active = true
		sim.log_line("  「太阳圆盘」：本回合下一名单位以活跃状态进场", "good")
	if not active:
		for u in sim.units:
			if int(u["side"]) == sim.side and sim.eff_of(String(u["cid"])).get("aura_active_entry", false):
				active = true
				break
	# 焰烙劫掠者在场 → 双方所有单位均以活跃状态进场
	if sim.global_active_lock_on():
		active = true
	# 传奇「放逐之刃」：打出到所控制战场的单位以活跃状态进场
	if sim._legend_is("rad-173-167", sim.side):
		var lb: Variant = sim.bf_of(col, land_row)
		if lb >= 0 and sim.control[lb] == sim.side:
			if not active:
				sim.log_line("  传奇「放逐之刃」：%s 打出到受控战场 → 以活跃状态进场" % [
					sim.card_name(cid)], "good")
			active = true
	# RAD/SFD：主动进场类（以活跃状态进场 / 若无其他单位则活跃进场 / 亮出则活跃进场）
	if not active:
		if bool(sim.mass_active_entry[sim.side]):
			active = true  # 丛林伏击：本回合所有友方单位以活跃状态进场
		elif bool(eff.get("active_entry", false)):
			active = true
		elif bool(eff.get("active_entry_optional", false)):
			active = true   # 原型默认取「以活跃状态进场」
		elif bool(eff.get("active_if_only_unit", false)):
			var others = 0
			for u in sim.units:
				if int(u["side"]) == sim.side:
					others += 1
			if others == 0:
				active = true
		elif bool(eff.get("active_if_friendly_destroyed", false)):
			if int(sim.rad_friendly_destroyed[sim.side]) > 0:
				active = true
		elif bool(eff.get("active_if_same_name_trash", false)):
			# 暗影刺客：废牌堆有一张同名卡 → 以活跃状态进场
			for asn_c in (sim.ps[sim.side]["trash"] as Array):
				if String(asn_c) == cid:
					active = true
					break
		elif bool(eff.get("active_if_any_destroyed", false)):
			if int(sim.units_destroyed_turn) > 0:
				active = true
		elif bool(eff.get("level_active_entry", false)) and sim.level_of_card_ok(sim.side, cid):
			active = true
		elif bool(eff.get("active_if_opponent_controls_bf", false)):
			for b in range(2):
				if int(sim.control[b]) == 1 - sim.side:
					active = true
					break
		elif int(eff.get("active_if_hand_le", -1)) >= 0:
			# 手牌已移出，此处按「打出后」的手牌数判断
			if hand.size() <= int(eff.get("active_if_hand_le", 0)):
				active = true
		elif int(eff.get("active_if_score_behind", 0)) > 0:
			# 腐化巨龙：距胜利得分超过 N 分 → 以活跃状态进场
			if sim.win_score() - int(sim.ps[sim.side]["score"]) > int(eff["active_if_score_behind"]):
				active = true
		elif int(eff.get("active_if_opp_near_win", 0)) > 0:
			# 蕾欧娜：对手距离胜利得分不超过 N 分 → 以活跃状态进场
			if sim.win_score() - int(sim.ps[1 - sim.side]["score"]) <= int(eff["active_if_opp_near_win"]):
				active = true
		elif bool(eff.get("active_if_played_other", false)) \
				and int(sim.plays_this_turn[sim.side]) > 0:
			# [鼓舞]：本回合已打出过其他卡牌 → 以活跃状态进场
			active = true
		elif int(eff.get("active_if_gear_count", -1)) >= 0:
			# 滑板高手：你控制着不少于 N 件装备 → 以活跃状态进场
			if sim.gear_count(sim.side) >= int(eff["active_if_gear_count"]):
				active = true
		elif int(eff.get("active_if_base_units", -1)) >= 0:
			# 赵信：你的基地中有不少于 N 名其他单位 → 以活跃状态进场
			var base_n = 0
			for u_b in sim.units:
				if int(u_b["side"]) == sim.side \
						and sim.bf_of(int(u_b["col"]), int(u_b["row"])) == -1:
					base_n += 1
			if base_n >= int(eff["active_if_base_units"]):
				active = true
		elif String(eff.get("active_if_other_tag", "")) != "":
			# 凶翼：控制着其他指定属性（标签）的单位 → 以活跃状态进场
			var tag_need = String(eff["active_if_other_tag"])
			for u_t in sim.units:
				if int(u_t["side"]) != sim.side:
					continue
				var tags_t: Array = (u_t.get("card", {}) as Dictionary).get("tags", [])
				if tags_t.has(tag_need):
					active = true
					break
		elif bool(eff.get("active_if_start_phase_destroyed", false)) \
				and int(sim.start_phase_destroyed[sim.side]) > 0:
			# UNL 影卫：本回合你的开始阶段有友方单位被摧毁 → 以活跃状态进场
			active = true
		elif bool(eff.get("active_if_opp_stunned", false)) and sim._opp_has_stunned_unit(sim.side):
			# UNL 啃啃：对手控制着被眩晕的单位 → 以活跃状态进场
			active = true
		elif bool(eff.get("active_if_played_to_bf", false)) and land_row == sim.BF_ROW:
			# UNL 黑影：打出至一处战场 → 以活跃状态进场
			active = true
		elif int(eff.get("active_if_spell_turn_pay_power", 0)) > 0 \
				and int(sim.spell_played_this_turn[sim.side]) > 0:
			# UNL 新月禁卫：本回合打出过法术 → 可支付 [C] 以活跃状态进场
			var as_pd: Variant = sim.domain_key_of(c)
			var as_pn = int(eff["active_if_spell_turn_pay_power"])
			if sim._cost_affordable(sim.side, {"power": as_pn, "domain": as_pd}):
				sim._pay_single(sim.side, {"power": as_pn, "domain": as_pd})
				sim.sync_rune_counters(sim.side)
				active = true
				sim.log_line("  「%s」：本回合打出过法术 → 支付 [%s] 以活跃状态进场" % [
					sim.card_name(cid), sim.domain_label(as_pd)], "good")
	var new_uid: Variant = sim.uid_seq
	var new_unit = {
		"uid": new_uid, "cid": cid, "side": sim.side, "col": col, "row": land_row,
		"exhausted": not active, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": c, "empowered": 0
	}
	# 妮蔻：从「控制者自己的手牌」打出 → 该玩家的卡组确实包含妮蔻，
	# 才能使用其构筑时勾选的传奇（官方 FAQ 2）。从对手废牌堆打出不带此标记。
	if cid == "rad-167-167":
		new_unit["neeko_deck_ok"] = true
	sim.units.append(new_unit)
	sim.uid_seq += 1
	# UNL 娜美：据守后本回合下一名单位 → 以活跃状态进场并获得 [增益]
	if bool(sim.next_unit_ready_gain[sim.side]):
		sim.next_unit_ready_gain[sim.side] = false
		var nr_u: Variant = sim.unit_by_id(new_uid)
		if not nr_u.is_empty():
			nr_u["exhausted"] = false
			sim._grant_gain(nr_u)
			sim.log_line("  「%s」：娜美效果 → 本回合下一名单位以活跃状态进场并获得 [增益]" % [
				sim.card_name(cid)], "good")
	# RAD 最终抚慰：本回合下一名单位可打到任意战场，并获得 [增益]
	if bool(sim.rad_next_unit_any_bf[sim.side]):
		sim.rad_next_unit_any_bf[sim.side] = false
		var an_u: Variant = sim.unit_by_id(new_uid)
		if not an_u.is_empty():
			sim._grant_gain(an_u)
			sim.log_line("  「%s」：最终抚慰 → 本回合下一名单位可打到任意战场并获得 [增益]" % [
				sim.card_name(cid)], "good")
	# UNL 薇古丝：对手打出一名单位时 → 眩晕该单位且其本回合无法移动
	# 交互模式下由 apply_on_play 作为触发式技能统一收集入链（383.3）。
	if not sim._use_trigger_chain():
		sim._on_unit_played_opp_triggers(sim.side, new_uid)
	# 巴德：可让传奇进入休眠状态作为额外费用（原型：有可移动单位且存在开放战场时自动支付）
	if bool(eff.get("cost_exhaust_legend", false)) and bool(sim.legend_ready[sim.side]) \
			and sim._open_bf_free(sim.side) >= 0:
		var any_base = false
		for u_x in sim.units:
			if int(u_x["side"]) == sim.side and sim.bf_of(int(u_x["col"]), int(u_x["row"])) == -1:
				any_base = true
				break
		if any_base:
			sim.legend_ready[sim.side] = false
			var nu_x: Variant = sim.unit_by_id(new_uid)
			if not nu_x.is_empty():
				nu_x["extra_legend_paid"] = true
			sim.log_line("  「%s」：让传奇进入休眠作为额外费用" % sim.card_name(cid), "gold")
	# 先记「打出」再做「当你打出我时」触发：否则战报里触发会排在落地之前。
	var cost_txt0 = "法力 %d（符文 / 法力池）" % int(pay["energy"])
	if haste:
		cost_txt0 += " + [急速]额外 %d 法力" % int(hcost["energy"])
		if int(hcost["power"]) > 0:
			cost_txt0 += " + %d 枚%s符能" % [
				int(hcost["power"]), sim.domain_label(String(hcost["power_domain"]))]
	if int(pay["power"]) > 0:
		cost_txt0 += " + 符能 %d（回收 %d 枚%s符文回符文牌库底）" % [
			int(pay["power"]), int(pay["recycled"]), sim.domain_label(String(pay["domain"]))]
	sim.log_line("%s 打出「%s」于 (%d,%d) · %s · 战力 %d · 移速 %d 格 · %s" % [
		sim.side_name(sim.side), sim.card_name(cid), col, land_row, cost_txt0,
		int(c.get("might", 0)), int(c.get("move", 1)),
		"活跃进场" if active else "进场休眠"], "good")
	# 单位装备（规则 149/152）：既是单位也是装备。打出时同样计入装备数，
	# 并触发「当你打出一件装备」类效果（竞技场勤务小队 / 杰斯）。
	if sim.is_unit_gear(cid):
		sim._note_gear_played(sim.side, c)
		sim._trigger_gear_played_ready(sim.side, cid)
	sim.apply_on_play(sim.side, c, new_uid)
	# 单位一落地就可能已是 [强力]（龙骑兵 6[S]）：直接入口这里补扫，
	# 不能等「当你打出我时」的链项（08:10 战报：龙骑兵不触发传奇）。
	# 链项排队不等于有浮层：这里允许链非空，只避开其它待决确认。
	sim._scan_strong_units()
	# 可选额外费用已结算完毕，清空记录，避免 [待命] 翻开等后续路径误读
	sim.last_play_extra = {}
	# 先见机甲：你的「机械」属性单位被打出时 → [预知N]
	var np_tags: Array = (c.get("tags", []) as Array)
	for au_n in sim.units:
		if int(au_n["side"]) != sim.side:
			continue
		var apn: Dictionary = sim.eff_of(String((au_n as Dictionary)["cid"])).get(
			"aura_tag_on_play_predict", {})
		if apn.is_empty():
			continue
		if np_tags.has(String(apn.get("tag", ""))):
			sim.predict(sim.side, int(apn.get("n", 1)), cid)
			break
	# 传奇「时间刺客」：享用减费的下一名单位获得「回合结束时被摧毁」
	var ld3: Dictionary = sim.rad_legend_discount[sim.side]
	if not ld3.is_empty() and sim.primary_type(c) == sim.CT_UNIT:
		var lu3: Variant = sim.unit_by_id(new_uid)
		if not lu3.is_empty() and bool(sim.next_unit_fleeting[sim.side]):
			lu3["fleeting"] = true
			sim.log_line("  传奇「时间刺客」：该单位回合结束时被摧毁", "sys")
		sim.rad_legend_discount[sim.side] = {}
		sim.next_unit_fleeting[sim.side] = false
	if land_row == sim.BF_ROW:
		var bf: Variant = sim.bf_of(col, land_row)
		# 偶像谷：玩家在此处打出一名单位 → 可支付 [1] 给予其 [增益]。
		if sim.bf_id(bf) == "unl-218-219" and sim._cost_affordable(sim.side, {"energy": 1}):
			sim._pay_single(sim.side, {"energy": 1})
			var gu_i: Variant = sim.unit_by_id(new_uid)
			if not gu_i.is_empty():
				sim._grant_gain(gu_i)
				sim.log_line("  「偶像谷」：支付 [1] → 打出单位获得 [增益]", "good")
		# 流星疗泉：每回合首次在此处打出非指示物单位 →「可以选择」将另一名
		# 自己在此处控制的单位移回基地。官方写「可以选择」→ 人类必须先确认，
		# 且由玩家自己选哪一名（AI / 无交互路径保持自动）。
		if sim.bf_id(bf) == "unl-215-219" and sim.primary_type(c) == sim.CT_UNIT \
				and sim._bf_first(sim.side, bf, "springs"):
			# 在流星疗泉打出单位 → 触发式技能上链，给对手响应窗；
			# 无 UI / AI 路径直接结算。
			if sim._use_trigger_chain():
				sim._place_trigger_items([{"owner": sim.side, "cid": sim.bf_id(bf),
					"kind": "bf_springs",
					"payload": {"bf": bf, "new_uid": new_uid}}])
			else:
				sim._offer_springs_move(sim.side, bf, new_uid)
		# 拉克斯塔克：每回合首次在此处打出单位/装备 → [洞察]。
		if sim.bf_id(bf) == "rad-165-167" and sim._bf_first(sim.side, bf, "lax"):
			sim.predict(sim.side, 1, cid)
			sim.log_line("  「拉克斯塔克」：首次在此处打出单位/装备 → [洞察]", "good")
		var was_ctrl: int = int(sim.control[bf])
		sim.recompute_control()
		if was_ctrl == sim.side:
			# 增援己方已控制的战场：只是把单位放上去，不重复计算征服分。
			sim.log_line("  增援己方控制的战场 %s（不重复计征服分）" % sim.bf_label(bf), "")
		else:
			sim.log_line("  打出到%s %s" % [
				"开放战场" if int(sim.control[bf]) == sim.NO_CTRL else "敌方控制的战场",
				sim.bf_label(bf)], "")
			if sim.control[bf] == sim.side:
				sim.try_score(sim.side, bf, "conquer")
		# 规则 323.8：单位进入「已有敌方单位」的战场 → 战斗待发生。
		# [伏击] 若是加入「正在进行的那场战斗/对决」则不再另开（由当前对决统一结算）；
		# 落到别的有敌方单位的战场仍然要开战。
		var joined_current = allow_uncontrolled_bf \
			and not sim.pending_combat_showdown.is_empty() \
			and int(sim.pending_combat_showdown.get("bf", -1)) == bf
		# 「当我进攻时」也适用于「打出到战场」这条进场路径（标准移动之外）。
		# 旧实现只在 move_unit_loc 里结算，[伏击] 在己方正在进攻的战斗里加入时
		# 蔚/蕾欧娜的眩晕会漏掉（2026-12-03 战报：蔚打进来没晕诱人仙灵）。
		if not sim.units_in_bf(1 - sim.side, bf).is_empty():
			var atk_side_p: Variant = sim.side
			if not sim.pending_combat_showdown.is_empty() \
					and int(sim.pending_combat_showdown.get("bf", -1)) == bf:
				atk_side_p = int(sim.pending_combat_showdown.get("atk", sim.side))
			if atk_side_p == sim.side:
				sim._fire_played_attack_stun(sim.side, new_uid, bf)
		if not joined_current and not sim.units_in_bf(1 - sim.side, bf).is_empty():
			sim._far_sight_begin_entry(bf)
			if sim.pending_target.is_empty():
				sim._finish_attack_entry(bf, sim.side, was_ctrl, true)
			else:
				sim.pending_battles.append({"bf": bf, "atk": sim.side,
					"before": was_ctrl, "has_enemy": true})
				sim.log_line("  ⚔ %s（%s 进入）进入「战斗待发生」：等待当前选择结算" % [
					sim.bf_label(bf), sim.side_name(sim.side)], "sys")
	# UNL 鲛人滋事者：打出到战场时，对此处一名敌方单位造成 2 点伤害
	var bf_dmg = int(eff.get("on_play_bf_damage_enemy", 0))
	if land_row == sim.BF_ROW and bf_dmg > 0:
		var bfv: Variant = sim.bf_of(col, land_row)
		var foes: Variant = sim.units_in_bf(1 - sim.side, bfv)
		if foes.is_empty():
			sim.log_line("  「%s」：此处没有敌方单位 → 伤害落空" % sim.card_name(cid), "sys")
		else:
			var victim: Dictionary = foes[0]
			victim["damage"] = int(victim.get("damage", 0)) + bf_dmg
			sim.log_line("  「%s」对此处的「%s」造成 %d 点伤害" % [
				sim.card_name(cid), sim.card_name(String(victim["cid"])), bf_dmg], "bad")
			if sim._lethal_or_replacement(victim):
				sim.kill_unit(victim)
	# UNL 温驯的宝石龙：打出我或其他「龙」属性单位时，唤醒至多两枚符文
	var is_dragon = false
	for tag in (c.get("tags", []) as Array):
		if String(tag) == "龙" or String(tag) == "Dragon":
			is_dragon = true
			break
	if not is_dragon:
		for tag in (eff.get("tags", []) as Array):
			if String(tag) == "龙" or String(tag) == "Dragon":
				is_dragon = true
				break
	if is_dragon:
		for au in sim.units:
			if int(au["side"]) != sim.side:
				continue
			var rr: Variant = int(sim.eff_of(String(au["cid"])).get("dragon_play_ready_runes", 0))
			if rr > 0:
				sim._ready_runes_n(sim.side, rr)
				sim.log_line("  「%s」：你打出龙属性单位 → 唤醒至多 %d 枚符文" % [
					sim.card_name(String(au["cid"])), rr], "good")
	# 狂暴龙怪：本回合下一个法术费用 -N（原型无法术卡，惰性但规则在）
	var sd = int(eff.get("spell_discount", 0))
	if sd > 0:
		sim.next_spell_discount[sim.side] = sd
		sim.log_line("  「%s」：本回合你打出的下一个法术费用 -%d" % [
			sim.card_name(cid), sd], "sys")
	# UNL 猩红玫瑰等装备 / 传奇：打出单位时的触发
	sim._on_unit_played_gear_triggers(sim.side, new_uid)
	# 宝石真知者：其他友方单位获得 [预知]（原型：打出单位时执行一次预知）
	for ap_u in sim.units:
		if int(ap_u["side"]) == sim.side \
				and bool(sim.eff_of(String(ap_u["cid"])).get("aura_predict_ally", false)) \
				and sim.bf_of(int(ap_u["col"]), int(ap_u["row"])) >= 0:
			sim.predict(sim.side, 1, cid)
			sim.log_line("  「%s」：其他友方单位获得 [预知] → [洞察1]" % [
				sim.card_name(String(ap_u["cid"]))], "good")
			break
	# 打出计数在 on-play 之后递增：本张牌不能把「本回合已打出过其他牌」算成自己
	sim.unit_played_this_turn[sim.side] = int(sim.unit_played_this_turn[sim.side]) + 1
	sim._note_card_played(sim.side, cid)
	sim._trigger_second_card_play(sim.side)
	sim._rad_hook("on_play_card", sim.side, {"energy": sim.last_played_energy})
	if sim.last_played_energy >= 7:
		sim._rad_hook("on_play_card_high", sim.side, {"energy": sim.last_played_energy})
	sim.recompute_control()
	sim.changed.emit()
	return true


## UNL 薇古丝：对手打出一名单位时，若我在战场上 → 眩晕该单位且其本回合无法移动。
