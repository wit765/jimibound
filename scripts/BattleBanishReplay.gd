extends RefCounted
## BattleBanishReplay（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _banish_replay_lands(sim: Variant, s: int, cid: String, col: int, row: int) -> Array:
	var out: Array = []
	var orig_bf: Variant = sim.bf_of(col, row)
	# 规则 355.17.b：原位置也必须满足单位自身的打出限制（FAQ 45 栖息的冥龙
	# 只能回到本回合征服过的战场；FAQ 48 不能回到旧控制者基地）。
	if sim._confirm_unit_land_ok(s, cid, orig_bf, row):
		out.append({"c": col, "r": row, "roost": false,
			"label": "原位置（%s）" % ("基地" if orig_bf < 0 else sim.bf_label(orig_bf))})
	elif orig_bf < 0 and sim._base_row_owner(row) != s:
		sim.log_line("  「%s」不能打回非其当前控制者的基地（原位置行 %d）→ 保持放逐" % [
			sim.card_name(cid), row], "bad")
	# 龙栖峰授权落点：仅「龙」单位、且只能靠 [A][A] 打到那里时才构成冲突选项。
	if not (orig_bf >= 0 and sim.bf_id(orig_bf) == "ven-157-166") \
			and ((sim.cards.get(cid, {}) as Dictionary).get("tags", []) as Array).has("Dragon") \
			and sim._cost_affordable(s, {"power_any": 2}):
		for cell_v in sim.open_bf_cells(s, cid):
			var cell: Dictionary = cell_v
			if not bool(cell.get("roost_only", false)):
				continue
			if int(cell["c"]) == col and int(cell["r"]) == row:
				continue
			var rbf: Variant = sim.bf_of(int(cell["c"]), int(cell["r"]))
			# FAQ 45：冥龙即使付得起 [A][A]，未征服龙栖峰时也无法完成确认。
			if not sim._confirm_unit_land_ok(s, cid, rbf, int(cell["r"])):
				continue
			out.append({"c": int(cell["c"]), "r": int(cell["r"]), "roost": true,
				"label": "「%s」（支付 [A][A]）" % sim.bf_label(rbf)})
			break
	return out




static func _banish_replay_land(sim: Variant, s: int, cid: String, col: int, row: int, roost: bool,
		owner_side: int = -1) -> bool:
	# FAQ 48：确认合法性失败 → 不支付、不创建新实例，单位留在放逐区。
	var br_land_bf: Variant = sim.bf_of(col, row)
	if br_land_bf < 0 and sim._base_row_owner(row) != s:
		sim.log_line("  「%s」：目标基地不属于其当前控制者 → 保持放逐（不支付、不打出）" % [
			sim.card_name(cid)], "bad")
		return false
	if sim.unit_play_banned_at(br_land_bf):
		sim.log_line("  「%s」：%s 禁止单位被打出 → 保持放逐" % [
			sim.card_name(cid), sim.bf_label(br_land_bf)], "bad")
		return false
	if bool(sim.play_ban[s]):
		sim.log_line("  「%s」：%s 本回合不能出牌 → 保持放逐" % [
			sim.card_name(cid), sim.side_name(s)], "bad")
		return false
	# FAQ 45 / 355.17.b：单位自身的打出限制优先；确认失败 → 不支付、不打出。
	if not sim._confirm_unit_land_ok(s, cid, br_land_bf, row):
		sim.log_line("  「%s」：目标位置不满足其自身的打出限制 → 无法完成确认，保持放逐（不支付、不打出）" % [
			sim.card_name(cid)], "bad")
		return false
	if roost:
		if not sim._cost_affordable(s, {"power_any": 2}):
			sim.log_line("  「%s」：付不起「龙栖峰」的 [A][A] → 保持放逐" % sim.card_name(cid), "sys")
			return false
		# 付款后复核（规则 355.15/355.17.b）：若确认失败 → 返还并保持放逐。
		var br_refund = {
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
		sim._pay_single(s, {"power_any": 2})
		sim.sync_rune_counters(s)
		if not sim._confirm_unit_land_ok(s, cid, br_land_bf, row):
			sim.ps[s]["rune_field"] = (br_refund["runes"] as Array).duplicate(true)
			sim.mana_pool[s] = int(br_refund["mana_pool"])
			sim.duel_mana_pool[s] = int(br_refund["duel_mana_pool"])
			sim.power_pool[s] = (br_refund["power_pool"] as Dictionary).duplicate(true)
			sim.coin_power[s] = int(br_refund["coin_power"])
			sim.spell_mana[s] = int(br_refund["spell_mana"])
			sim.spell_power[s] = int(br_refund["spell_power"])
			sim.unit_mana[s] = int(br_refund["unit_mana"])
			sim.stat_power_paid = int(br_refund["stat_power_paid"])
			sim.stat_runes_recycled = int(br_refund["stat_runes_recycled"])
			sim.sync_rune_counters(s)
			sim.log_line("  「%s」：付款后落点非法 → 撤销 [A][A]，保持放逐" % [
				sim.card_name(cid)], "bad")
			return false
		sim.log_line("  「%s」：支付 [A][A] → 打回「%s」" % [
			sim.card_name(cid), sim.bf_label(sim.bf_of(col, row))], "gold")
	# 成功打回 → 离开放逐区（与 _play_banished_free 同口径）。
	var ba_br: Array = sim.banished[s]
	var ba_at = ba_br.rfind(cid)
	if ba_at >= 0:
		ba_br.remove_at(ba_at)
	var br_card: Dictionary = (sim.cards.get(cid, {}) as Dictionary).duplicate(true)
	var br_uid: Variant = sim.uid_seq
	sim.uid_seq += 1
	sim.units.append({
		"uid": br_uid, "cid": cid, "side": s, "col": col,
		"row": row, "exhausted": true, "damage": 0, "buff_s": 0,
		"move_count": 0, "immune": false, "card": br_card, "empowered": 0,
		# FAQ 17 Phase 3：重打实例继承原所属者（控制权仍归打回者）。
		"owner": (owner_side if owner_side >= 0 else s),
	})
	sim.recompute_control()
	# [急速]：打出时可选择额外支付 [1]+[C] 以活跃进场。时空裂隙的「无视费用」
	# 只免除基础费用；可选额外费用仍由拥有者决定是否支付（规则 356.1.b.3）。
	var br_eff: Variant = sim.eff_of(cid)
	var br_haste_ok = bool(br_eff.get("haste", false)) \
		and not bool(br_eff.get("aura_active_entry", false)) \
		and sim.can_pay_haste_extra(s, cid)
	var br_hc: Variant = sim.haste_extra_cost(s, cid)
	if br_haste_ok and sim._human_controls(s):
		var br_dom: Variant = sim.domain_label(String(br_hc["power_domain"]))
		var br_pay_lbl = "支付 %d 法力 + %d 枚%s符能 → 活跃进场" % [
			int(br_hc["energy"]), int(br_hc["power"]), br_dom]
		sim.pending_target = {"side": s, "kind": "choice", "cid": cid,
			"src_uid": br_uid,
			"title": "时空裂隙 · 是否为「%s」支付 [急速]？" % sim.card_name(cid),
			"description": "时空裂隙让拥有者在同一位置重新打出这张牌：基础费用无视，但 [急速] 是可选额外费用（规则 356.1.b.3）。支付后以活跃状态进场；不支付则休眠进场。",
			"options": [br_pay_lbl, "不支付 → 休眠进场"],
			"option_actions": [
				{"type": "replay_haste", "s": s, "uid": br_uid,
					"cid": cid, "pay": true},
				{"type": "replay_haste", "s": s, "uid": br_uid,
					"cid": cid, "pay": false},
			]}
		sim.log_line("%s「%s」：被放逐后无视费用打回 (%d,%d) · [急速] 待拥有者确认" % [
			sim.side_name(s), sim.card_name(cid), col, row], "good")
	else:
		var br_ai_pay = false
		if br_haste_ok:
			# AI / 策略：负担得起且留 1 点余量 → 支付额外费用活跃进场。
			br_ai_pay = sim.available_energy(s) >= int(br_hc["energy"]) + 1
			if br_ai_pay:
				sim._pay_single(s, {"energy": int(br_hc["energy"]),
					"power": int(br_hc["power"]),
					"domain": String(br_hc["power_domain"])})
				sim.sync_rune_counters(s)
				var br_u2: Variant = sim.unit_by_id(br_uid)
				if not br_u2.is_empty():
					br_u2["exhausted"] = false
		sim.log_line("%s「%s」：被放逐后无视费用打回 (%d,%d) · %s" % [
			sim.side_name(s), sim.card_name(cid), col, row,
			"活跃进场" if br_ai_pay else "休眠进场"], "good")
		sim.apply_on_play(s, br_card, br_uid)
	return true


