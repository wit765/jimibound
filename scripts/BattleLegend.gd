extends RefCounted
## BattleLegend（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func extra_legend_effect_for(sim: Variant, side_idx: int) -> String:
	if side_idx >= 0 and side_idx < sim.extra_legend_effect_side.size():
		return String(sim.extra_legend_effect_side[side_idx])
	return String(sim.extra_legend_effect)




static func extra_legend_name_for(sim: Variant, side_idx: int) -> String:
	if side_idx >= 0 and side_idx < sim.extra_legend_name_side.size():
		return String(sim.extra_legend_name_side[side_idx])
	return String(sim.extra_legend_name)




static func _set_extra_legend(sim: Variant, side_idx: int, legend_cid: String) -> void:
	var eff = ""
	var nm = ""
	if legend_cid != "":
		eff = "legend_" + legend_cid.replace("-", "_")
		nm = sim.card_name(legend_cid)
	sim.extra_legend_effect_side[side_idx] = eff
	sim.extra_legend_name_side[side_idx] = nm
	if side_idx == 0:
		sim.extra_legend_effect = eff
		sim.extra_legend_name = nm




static func neeko_legend_options_for(sim: Variant, side_idx: int) -> Array:
	var explicit: Array = sim.neeko_legend_options_side[side_idx]
	if not explicit.is_empty():
		return (explicit as Array).duplicate()
	var out: Array = []
	var own: Variant = sim.legend_id_for(side_idx)
	for lid in ["rad-168-167", "rad-169-167", "rad-170-167"]:
		if own != lid:
			out.append(lid)
	return out




static func set_neeko_legend_options(sim: Variant, side_idx: int, ids: Array) -> void:
	if side_idx < 0 or side_idx > 1:
		return
	sim.neeko_legend_options_side[side_idx] = ids.duplicate()




static func _side_has_neeko(sim: Variant, side_idx: int) -> bool:
	if not (sim.neeko_legend_options_side[side_idx] as Array).is_empty():
		return true
	var dk: Array = sim.custom_player_deck if side_idx == 0 else sim.custom_opp_deck
	var sb: Array = sim.custom_player_sideboard if side_idx == 0 else sim.custom_opp_sideboard
	if (dk as Array).has("rad-167-167") or (sb as Array).has("rad-167-167"):
		return true
	for pile in ["deck", "hand", "trash"]:
		if (sim.ps[side_idx][pile] as Array).has("rad-167-167"):
			return true
	if (sim.banished[side_idx] as Array).has("rad-167-167"):
		return true
	for u in sim.units:
		if int(u["side"]) == side_idx and String(u.get("cid", "")) == "rad-167-167" \
				and bool(u.get("neeko_deck_ok", false)):
			return true
	return false




static func is_bomb_legend(sim: Variant, side_idx: int = 0) -> bool:
	return sim.legend_effect_for(side_idx) == "legend_rad_141_167" \
		or sim.legend_effect_for(side_idx) == "legend_rad_169_167" \
		or sim.extra_legend_effect_for(side_idx) == "legend_rad_169_167"




static func _fx_notify_play(sim: Variant, s: int, cid: String, pay: Dictionary) -> void:
	sim.BATTLE_PRESENTATION.notify_play(sim, s, cid, pay)




static func _fx_note_foe_target(sim: Variant, s: int, kind: String, t: Dictionary, src_cid: String) -> void:
	sim.BATTLE_PRESENTATION.note_foe_target(sim, s, kind, t, src_cid)




static func fx_push(sim: Variant, kind: String, data: Dictionary) -> void:
	sim.BATTLE_PRESENTATION.push(sim, kind, data)




static func fx_peek(sim: Variant) -> Dictionary:
	return sim.BATTLE_PRESENTATION.peek(sim)




static func fx_take(sim: Variant) -> Dictionary:
	return sim.BATTLE_PRESENTATION.take(sim)




static func fx_pending(sim: Variant) -> int:
	return sim.BATTLE_PRESENTATION.pending(sim)




static func fx_clear(sim: Variant) -> void:
	sim.BATTLE_PRESENTATION.clear(sim)




static func _legend_is(sim: Variant, lid: String, side_idx: int = 0) -> bool:
	return sim.legend_effect_for(side_idx) == "legend_" + lid.replace("-", "_")




static func has_legend_t(sim: Variant, side_idx: int = 0) -> bool:
	if sim.is_bomb_legend(side_idx) or sim._legend_is("rad-168-167", side_idx) \
			or sim._legend_is("rad-170-167", side_idx) or sim._legend_is("rad-172-167", side_idx) \
			or sim._legend_is("rad-174-167", side_idx):
		return true
	var def: Variant = sim.legend_def_for(side_idx)
	return def.has("t") or def.has("empower") \
		or String(def.get("special", "")) == "khazix_t"




static func _rad_legend_t_reason(sim: Variant, s: int) -> String:
	if bool(sim.legend_t_used[s]):
		return "本回合传奇主动技已使用"
	if not bool(sim.legend_ready[s]):
		return "传奇处于休眠状态"
	# 铁铠冥魂：[反应] [T]，任意时机可发动
	if sim._legend_is("rad-170-167", s):
		for tc in (sim.ps[s]["trash"] as Array):
			var pt: Variant = sim.primary_type(sim.cards.get(String(tc), {}))
			if pt == sim.CT_UNIT or pt == sim.CT_GEAR:
				return ""
		return "废牌堆没有可放逐的单位/装备"
	if sim.phase != "MAIN" or s != sim.side:
		return "只能在你的主阶段使用"
	if sim._legend_is("rad-168-167", s):
		if not bool(sim.rad_legend_empowered[s]) and sim.available_energy(s) < 1:
			return "符文不足"
		return ""
	if sim._legend_is("rad-172-167", s):
		if sim.available_energy(s) < 1:
			return "符文不足"
		if sim._rad_units(s, "own", false).is_empty():
			return "没有友方单位"
		return ""
	if sim._legend_is("rad-174-167", s):
		if sim._rad_units(s, "own", false).size() < 3:
			return "友方单位不足 3 名"
		return ""
	if sim.is_bomb_legend(s):
		if sim.available_energy(s) < 1 \
				or sim.available_power(s, "") + sim.available_coin_power(s) < 1:
			return "资源不足（需 [1] + [A]）"
		return ""
	return "该传奇没有主动技"




static func _activate_rad_legend(sim: Variant, s: int) -> bool:
	if sim.winner != -1 or bool(sim.legend_t_used[s]) or not bool(sim.legend_ready[s]):
		return false
	# 铁铠冥魂是 [反应] 型 [T]，对手回合/响应窗也能发动；其余 RAD 只能己方主阶段。
	var rad_react: Variant = sim._legend_is("rad-170-167", s)
	if not rad_react and (sim.phase != "MAIN" or s != sim.side):
		return false
	var lname: Variant = sim.legend_name_for(s)
	# 时间刺客：[强化] 付[1] → 已强化时 [T] 解除强化，下一名单位 -[2]-[A] 且回合末摧毁
	if sim._legend_is("rad-168-167", s):
		if not bool(sim.rad_legend_empowered[s]):
			if sim.available_energy(s) < 1:
				return false
			sim.spend_runes(s, {"energy": 1, "power": 0})
			sim.rad_legend_empowered[s] = true
			sim.legend_t_used[s] = true
			sim.log_line("传奇「%s」[强化]：支付[1] → 已强化" % lname, "gold")
			sim.changed.emit()
			return true
		sim.rad_legend_empowered[s] = false
		sim.legend_t_used[s] = true
		if sim._use_trigger_chain():
			sim._place_trigger_items([{
				"owner": s, "cid": sim.legend_id_for(s),
				"kind": "legend_unit_discount",
				"payload": {"energy": 2, "power": 1},
			}])
		else:
			sim.rad_legend_discount[s] = {"energy": 2, "power": 1}
			sim.next_unit_fleeting[s] = true
		sim.log_line("传奇「%s」[T]：解除强化 → 下一名单位费用 -[2]-[A]，且回合结束时被摧毁%s" % [
			lname, "（上链）" if sim._use_trigger_chain() else ""], "gold")
		sim.changed.emit()
		return true
	# 铁铠冥魂：从废牌堆放逐一个单位/装备 → [获得][A]（仅可用来打单位/装备）
	if sim._legend_is("rad-170-167", s):
		var cands: Array = []
		for tc in (sim.ps[s]["trash"] as Array):
			var pt: Variant = sim.primary_type(sim.cards.get(String(tc), {}))
			if pt == sim.CT_UNIT or pt == sim.CT_GEAR:
				cands.append(String(tc))
		if cands.is_empty():
			sim.log_line("传奇「%s」：废牌堆没有可放逐的单位/装备" % lname, "sys")
			return false
		sim.legend_t_used[s] = true
		sim._rad_pick(s, String(sim.legend.get("id", "")), cands,
			{"op": "rad_legend_banish_power", "_chain": sim._use_trigger_chain()}, -1, "card",
			"[反应] 从废牌堆放逐一个单位或装备", "官方原文：放逐后 [获得][A]，此符能仅可用于打出单位或装备。")
		return true
	# 纳祖芒荣耀：付[1] → 一名友方单位本回合获得等同自身[坚守]的[强攻]
	if sim._legend_is("rad-172-167", s):
		var al: Variant = sim._rad_units(s, "own", false)
		if al.is_empty() or sim.available_energy(s) < 1:
			return false
		sim.spend_runes(s, {"energy": 1, "power": 0})
		sim.legend_t_used[s] = true
		sim._rad_pick(s, String(sim.legend.get("id", "")), al,
			{"op": "rad_legend_assault_defender", "_chain": sim._use_trigger_chain()}, -1, "unit",
			"选择一名友方单位获得 [强攻]", "数值等同其自身 [坚守]。")
		return true
	# 星籁歌姬：让我与三名友方单位休眠 → 下一个法术费用 -[2]
	if sim._legend_is("rad-174-167", s):
		var ex: Variant = sim._rad_units(s, "own", false)
		if ex.size() < 3:
			sim.log_line("传奇「%s」：友方单位不足 3 名" % lname, "sys")
			return false
		for i in range(3):
			var eu: Variant = sim.unit_by_id(int(ex[i]))
			if not eu.is_empty():
				eu["exhausted"] = true
		sim.legend_t_used[s] = true
		if sim._use_trigger_chain():
			sim._place_trigger_items([{
				"owner": s, "cid": sim.legend_id_for(s),
				"kind": "legend_spell_discount", "payload": {"n": 2},
			}])
		else:
			sim.next_spell_discount[s] = 2
		sim.log_line("传奇「%s」：我及三名友方单位休眠 → 下一个法术费用 -[2]%s" % [
			lname, "（上链）" if sim._use_trigger_chain() else ""], "gold")
		sim.changed.emit()
		return true
	return false




static func _rad_legend_orianna(sim: Variant, s: int) -> void:
	if not sim._legend_is("rad-171-167", s) or (sim.gear[s] as Array).is_empty() \
			or sim.available_energy(s) < 1:
		return
	var opts: Array = []
	for g in (sim.gear[s] as Array):
		opts.append(String((g as Dictionary)["cid"]))
	sim._rad_pick(s, String(sim.legend.get("id", "")), opts,
		{"op": "rad_legend_animate_gear", "_chain": sim._use_trigger_chain()}, -1, "card",
		"主阶段开始：支付[1]选择一件友方装备", "该装备变为战力等同其法力费用的单位装备，直到再次选择。")




static func legend_name_for(sim: Variant, side_idx: int) -> String:
	if side_idx == 1 and String(sim.legend_name_side[1]) != "":
		return String(sim.legend_name_side[1])
	return String(sim.legend.get("name", "传奇"))




static func legend_id_for(sim: Variant, side_idx: int) -> String:
	if side_idx == 1 and sim.custom_opp_legend_id != "":
		return sim.custom_opp_legend_id
	return String(sim.legend.get("id", ""))




static func legend_effect_for(sim: Variant, side_idx: int) -> String:
	var eff: Variant = sim.legend_effect
	if side_idx == 1 and String(sim.legend_effect_side[1]) != "":
		eff = String(sim.legend_effect_side[1])
	return String(sim.LEGEND_EFFECT_ALIAS.get(eff, eff))




static func legend_def(sim: Variant) -> Dictionary:
	return sim.legend_def_for(0)




static func legend_def_for(sim: Variant, side_idx: int) -> Dictionary:
	var nm: Variant = String(sim.legend.get("name", ""))
	# 只有对手侧才用「卡组记录里的传奇名」；玩家侧始终以 sim.legend 为准（测试会替换它）。
	if side_idx == 1 and side_idx < sim.legend_name_side.size() and String(sim.legend_name_side[1]) != "":
		nm = String(sim.legend_name_side[1])
	if sim.LEGEND_EXT.ALL.has(nm):
		return sim.LEGEND_EXT.ALL[nm]
	var alias_nm: Variant = String(sim.LEGEND_NAME_ALIAS.get(nm, nm))
	if alias_nm != nm and sim.LEGEND_EXT.ALL.has(alias_nm):
		return sim.LEGEND_EXT.ALL[alias_nm]
	var eff: Variant = sim.legend_effect_for(side_idx)
	if sim.LEGEND_EXT.ALL.has(eff):
		return sim.LEGEND_EXT.ALL[eff]
	return {}




static func legend_name_is(sim: Variant, nm: String) -> bool:
	return String(sim.legend.get("name", "")) == nm




static func legend_passive(sim: Variant, key: String, default_value: Variant = null) -> Variant:
	var p: Dictionary = sim.legend_def().get("passive", {})
	return p.get(key, default_value)




static func _legend_op_useful(sim: Variant, s: int, op: Dictionary, ctx: Dictionary) -> bool:
	var nm = String(op.get("op", ""))
	if bool(op.get("exhaust_legend", false)) and not bool(sim.legend_ready[s]):
		return false
	var cost_n = int(op.get("cost_power", 0)) + int(op.get("cost_energy", 0))
	if cost_n > 0 \
			and (sim.available_energy(s) < int(op.get("cost_energy", 0)) \
				or sim.available_power(s, String(op.get("power_domain", ""))) \
					+ sim.available_coin_power(s) < int(op.get("cost_power", 0))):
		return false
	match nm:
		"ready_legend":
			return not bool(sim.legend_ready[s])
		"exhaust_legend":
			return bool(sim.legend_ready[s])
		"empower_legend":
			return not bool(sim.legend_empowered[s])
		"ready_unit":
			var ru: Variant = sim.unit_by_id(int(ctx.get("uid", -1))) if ctx.has("uid") else {}
			if not ru.is_empty() and int(ru.get("side", -1)) == s:
				return bool(ru.get("exhausted", false))
			return not sim._legend_friendly(s, false, true).is_empty()
		"ready_gear":
			for g in (sim.gear[s] as Array):
				if bool((g as Dictionary).get("exhausted", false)):
					return true
			return false
		"recall_unit":
			return not sim._legend_friendly(s, true).is_empty()
		"channel":
			# 符文牌库已空时「召出一枚符文」无收益：不弹确认、也不白休眠传奇。
			return not (sim.ps[s]["rune_deck"] as Array).is_empty()
	return true




static func legend_trigger(sim: Variant, event: String, s: int, ctx: Dictionary = {}) -> bool:
	if sim._legend_busy or sim.winner >= 0:
		return false
	# 星蚀先锋：每当你眩晕一名敌方单位 → 变为活跃且本回合 [S]+N
	if event == "stun_enemy":
		for se_u in sim.units:
			if int(se_u["side"]) != s:
				continue
			var se_n: Variant = int(sim.eff_of(String(se_u["cid"])).get("on_stun_enemy_ready_buff", 0))
			if se_n <= 0:
				continue
			se_u["exhausted"] = false
			se_u["buff_s"] = int(se_u.get("buff_s", 0)) + se_n
			sim._on_unit_ready(se_u)
			sim.log_line("  「%s」：你眩晕敌方 → 变为活跃且本回合 [S]+%d" % [
				sim.card_name(String(se_u["cid"])), se_n], "good")
	var def: Variant = sim.legend_def_for(s)
	if def.is_empty():
		return false
	var ev: Variant = def.get(event, null)
	if ev == null:
		return false
	if not sim._legend_cond_ok(def.get("cond", {}), s, ctx):
		return false
	var ops: Array = ev if ev is Array else (ev as Dictionary).get("ops", [])
	# 全部 op 都没有收益（如「支付[1]让传奇活跃」但传奇本来就活跃）→ 整条事件不触发。
	var any_useful = false
	for op_v in ops:
		if sim._legend_op_useful(s, op_v as Dictionary, ctx):
			any_useful = true
			break
	if not any_useful:
		return false
	# 真人「可以选择」的触发式技能：先询问，不替玩家自动支付/休眠/弃牌。
	if not bool(ctx.get("_legend_confirmed", false)) and sim._human_controls(s):
		var has_opt = false
		for op_v in ops:
			if bool((op_v as Dictionary).get("optional", false)):
				has_opt = true
				break
		if has_opt:
			if not sim.pending_target.is_empty():
				return false
			sim.pending_target = {
				"side": s, "kind": "choice",
				"title": "是否发动传奇「%s」？" % sim.legend_name_for(s),
				"description": sim._legend_event_desc(s, ops),
				"options": ["发动", "不发动"],
				"option_actions": [
					{"type": "legend_event_confirm", "event": event, "side": s,
						"ops": ops.duplicate(true), "ctx": ctx.duplicate(true)},
					{"type": "skip"}],
			}
			sim.log_line("%s：传奇「%s」可选发动 → 等待确认" % [
				sim.side_name(s), sim.legend_name_for(s)], "sys")
			sim.changed.emit()
			return false
	return sim._legend_resolve_event(s, event, ops, ctx)




static func _legend_event_desc(sim: Variant, s: int, ops: Array) -> String:
	var hints: Array = []
	for op_v in ops:
		var h = String((op_v as Dictionary).get("confirm_hint", ""))
		if h != "" and not hints.has(h):
			hints.append(h)
	if not hints.is_empty():
		return "\n".join(hints)
	var desc: Variant = String(sim.legend.get("description", "")).strip_edges()
	if s == 0 and desc != "":
		return desc
	return "传奇「%s」的触发条件已满足。是否发动？" % sim.legend_name_for(s)




static func _legend_resolve_event(sim: Variant, s: int, event: String, ops: Array, ctx: Dictionary) -> bool:
	# 真人侧：需要单位的触发式技能先让玩家选目标（AI / 无头路径自动选）。
	if sim._human_controls(s) and not bool(ctx.get("_legend_target_picked", false)):
		var tk: Variant = sim._legend_ops_target_kind(ops)
		if tk != "":
			var cands: Variant = sim._legend_ops_target_candidates(s, ops)
			if cands.size() > 1:
				if not sim.pending_target.is_empty():
					return false
				var g_opts: Array = []
				var g_acts: Array = []
				for cu in cands:
					g_opts.append("「%s」%d[S]" % [
						sim.card_name(String(cu["cid"])), sim._eff_might(cu)])
					g_acts.append({"type": "legend_event_target", "event": event,
						"side": s, "ops": ops.duplicate(true),
						"ctx": ctx.duplicate(true), "uid": int(cu["uid"])})
				sim.pending_target = {"side": s, "kind": "choice", "src_uid": -1,
					"options": g_opts, "option_actions": g_acts,
					"title": "传奇「%s」：选择目标" % sim.legend_name_for(s),
					"description": "选择%s。" % ("一名敌方单位" if tk == "enemy" else "一名友方单位")}
				sim.log_line("%s：传奇「%s」触发技能等待选择目标" % [
					sim.side_name(s), sim.legend_name_for(s)], "sys")
				sim.changed.emit()
				return false
			if cands.size() == 1:
				ctx = ctx.duplicate(true)
				ctx["uid"] = int(cands[0]["uid"])
				ctx["_legend_target_picked"] = true
	# 维护者口径（2026-11-17）：触发式传奇技能默认上链，反制牌按自身条件决定能否反制。
	# 阶段边界事件（beginning / end_turn / hold / recycle_rune）仍即时结算——
	# 它们的执行点嵌在开始/结束阶段的固定流程里，强行开链会把阶段流程挂起。
	var chainable: Variant = sim._use_trigger_chain() \
		and not ["beginning", "end_turn", "hold", "recycle_rune"].has(event)
	if chainable:
		# 可选费用异能（confirm_optional）也作为触发式技能入链：结算该项时再询问。
		for op_v in ops:
			if bool((op_v as Dictionary).get("confirm_optional", false)):
				sim._place_trigger_items([{
					"owner": s, "cid": sim.legend_id_for(s),
					"kind": "legend_optional",
					"payload": {"op": (op_v as Dictionary).duplicate(true),
						"ctx": ctx.duplicate(true), "event": event},
				}])
				return true
		sim._place_trigger_items([{
			"owner": s, "cid": sim.legend_id_for(s),
			"kind": "legend_ops",
			"payload": {"ops": ops.duplicate(true), "ctx": ctx.duplicate(true),
				"event": event},
		}])
		return true
	# 非链路径：可选费用异能由 _legend_offer_optional 当场询问 / AI 自动决定。
	for op_v in ops:
		if bool((op_v as Dictionary).get("confirm_optional", false)):
			return sim._legend_offer_optional(s, op_v as Dictionary, ctx)
	sim._legend_busy = true
	var did: Variant = sim._legend_run_ops(s, ops, ctx)
	sim._legend_busy = false
	if did:
		sim.cue_fired.emit("legendary", {"side": s, "event": event})
	return did




static func _legend_offer_optional(sim: Variant, s: int, op: Dictionary, ctx: Dictionary) -> bool:
	var cp = int(op.get("cost_power", 0))
	var ce = int(op.get("cost_energy", 0))
	var u: Variant = sim.unit_by_id(int(ctx.get("uid", -1)))
	if u.is_empty() or int(u.get("side", -1)) != s or not bool(u.get("exhausted", false)):
		return false
	if bool(op.get("exhaust_legend", false)) and not bool(sim.legend_ready[s]):
		return false
	if sim.available_energy(s) < ce \
			or sim.available_power(s, "") + sim.available_coin_power(s) < cp:
		sim.log_line("传奇「%s」：费用不足（需 [%d] / [%d]）→ 不支付" % [
			sim.legend_name_for(s), ce, cp], "sys")
		return false
	var human: bool = sim.ui_reactions and not sim._ai_side_of(s)
	if human:
		sim.pending_blade_ready = {
			"side": s, "uid": int(u.get("uid", -1)), "cid": String(u.get("cid", "")),
			"cost_power": cp, "cost_energy": ce,
			"exhaust_legend": bool(op.get("exhaust_legend", false)),
		}
		sim.log_line("%s：传奇「%s」可支付 [%d] 让「%s」活跃 → 等待确认" % [
			sim.side_name(s), sim.legend_name_for(s), cp, sim.card_name(String(u.get("cid", "")))], "sys")
		sim.changed.emit()
		return true
	var bf: Variant = sim.bf_of(int(u.get("col", -1)), int(u.get("row", -1)))
	if bf < 0 and sim._eff_might(u) < 3:
		return false
	sim._legend_busy = true
	var did: Variant = sim._legend_run_ops(s, [op], ctx)
	sim._legend_busy = false
	if did:
		sim.cue_fired.emit("legendary", {"side": s, "event": "target_friendly"})
	return did




static func resolve_blade_ready(sim: Variant, s: int, accept: bool) -> bool:
	if sim.pending_blade_ready.is_empty() or int(sim.pending_blade_ready.get("side", -1)) != s:
		return false
	var q: Dictionary = sim.pending_blade_ready.duplicate(true)
	sim.pending_blade_ready = {}
	var u: Variant = sim.unit_by_id(int(q.get("uid", -1)))
	var nm: Variant = sim.card_name(String(q.get("cid", "")))
	if not accept or u.is_empty() or not bool(u.get("exhausted", false)):
		if not accept:
			sim.log_line("  传奇「%s」：选择不支付 → 「%s」保持休眠" % [
				sim.legend_name_for(s), nm], "sys")
		sim.changed.emit()
		sim._chain_tick()
		return true
	var cp = int(q.get("cost_power", 0))
	var ce = int(q.get("cost_energy", 0))
	if sim.available_energy(s) < ce \
			or sim.available_power(s, "") + sim.available_coin_power(s) < cp:
		sim.log_line("传奇「%s」：费用不足 → 不支付" % sim.legend_name_for(s), "sys")
		sim.changed.emit()
		sim._chain_tick()
		return true
	sim.spend_runes(s, {"energy": ce, "power": cp}, 0)
	if bool(q.get("exhaust_legend", false)):
		sim.legend_ready[s] = false
		sim.log_line("  传奇「%s」变为休眠状态" % sim.legend_name_for(s), "sys")
	u["exhausted"] = false
	sim.log_line("  传奇「%s」：「%s」变为活跃（支付 [%d]）" % [
		sim.legend_name_for(s), nm, cp], "good")
	sim.cue_fired.emit("legendary", {"side": s, "event": "target_friendly"})
	sim.changed.emit()
	sim._chain_tick()
	return true




static func _legend_cond_ok(sim: Variant, cond: Dictionary, s: int, ctx: Dictionary) -> bool:
	if cond.is_empty():
		return true
	if bool(cond.get("strong", false)) and not bool(ctx.get("strong", false)):
		return false
	if int(cond.get("energy_min", -1)) >= 0 \
			and int(ctx.get("energy", -1)) < int(cond.get("energy_min", 0)):
		return false
	if int(cond.get("own_units_here_min", -1)) >= 0:
		var bf = int(ctx.get("bf", -1))
		if bf < 0 or sim.units_in_bf(s, bf).size() < int(cond.get("own_units_here_min", 0)):
			return false
	if int(cond.get("overkill_min", -1)) >= 0 \
			and int(ctx.get("overkill", 0)) < int(cond.get("overkill_min", 0)):
		return false
	if int(cond.get("xp_min", -1)) >= 0 and int(sim.xp[s]) < int(cond.get("xp_min", 0)):
		return false
	if String(cond.get("tag", "")) != "" and String(ctx.get("tag", "")) != String(cond.get("tag", "")):
		return false
	if int(cond.get("plays_min", -1)) >= 0 \
			and int(sim.plays_this_turn[s]) < int(cond.get("plays_min", 0)):
		return false
	if bool(cond.get("gear_played", false)) and int(sim.equipment_played_this_turn[s]) <= 0:
		return false
	if int(cond.get("target_count_min", -1)) >= 0 \
			and int(sim.legend_target_count[s]) < int(cond.get("target_count_min", 0)):
		return false
	if bool(cond.get("empowered", false)) and not bool(sim.legend_empowered[s]):
		return false
	return true




static func _legend_run_ops(sim: Variant, s: int, ops: Array, ctx: Dictionary = {}) -> bool:
	var did = false
	for op_v in ops:
		var op: Dictionary = op_v
		# 可选发动（optional_use）：人类先确认「是否使用传奇技能」；
		# AI / 无交互路径维持原有的「有收益就发动」。
		if bool(op.get("optional_use", false)) and sim.ui_reactions and not sim._ai_decides(s):
			sim.pending_target = {
				"side": s, "kind": "choice",
				"title": "是否使用传奇技能？",
				"description": "传奇「%s」\n\n%s" % [
					String(sim.legend.get("name", "传奇")),
					String(op.get("confirm_hint", ""))],
				"options": ["使用传奇技能", "不使用"],
				"option_actions": [
					{"type": "legend_op_confirm", "op": op.duplicate(true),
						"ctx": ctx.duplicate(true)},
					{"type": "skip"}],
			}
			sim.log_line("%s：传奇「%s」可选发动 → 等待确认" % [
				sim.side_name(s), String(sim.legend.get("name", "传奇"))], "sys")
			sim.changed.emit()
			return did
		if sim._legend_apply_op(s, op, ctx):
			did = true
	return did




static func _legend_apply_op(sim: Variant, s: int, op: Dictionary, ctx: Dictionary = {}) -> bool:
	var nm = String(op.get("op", ""))
	# 休眠传奇作为费用：传奇不活跃时这条 op 直接不可用
	if bool(op.get("exhaust_legend", false)) and not bool(sim.legend_ready[s]):
		return false
	# 附带资源费用（[A] / [1]）
	var cp = int(op.get("cost_power", 0))
	var ce = int(op.get("cost_energy", 0))
	if (ce > 0 and sim.available_energy(s) < ce) \
			or (cp > 0 and sim.available_power(s, String(op.get("power_domain", ""))) \
				+ sim.available_coin_power(s) < cp):
		sim.log_line("传奇「%s」：费用不足（需 [%d] / [%d]）→ 跳过" % [
			sim.legend_name_for(s), ce, cp], "sys")
		return false
	if cp > 0 or ce > 0:
		sim.spend_runes(s, {"energy": ce, "power": cp,
			"power_domain": String(op.get("power_domain", ""))}, 0)
	var did: Variant = sim._legend_op(s, op, ctx)
	if bool(op.get("exhaust_legend", false)):
		sim.legend_ready[s] = false
		# 按发动方取名：AI 的「诡术妖姬」休眠不能写成玩家的「无双剑姬」。
		sim.log_line("  传奇「%s」变为休眠状态" % sim.legend_name_for(s), "sys")
	return did




static func _legend_friendly(sim: Variant, s: int, bf_only: bool = false, exhausted_only: bool = false) -> Dictionary:
	var best: Dictionary = {}
	for u in sim.units:
		if int(u["side"]) != s:
			continue
		if bf_only and sim.bf_of(int(u["col"]), int(u["row"])) < 0:
			continue
		if exhausted_only and not bool(u.get("exhausted", false)):
			continue
		if best.is_empty() or sim._eff_might(u) > sim._eff_might(best):
			best = u
	return best




static func _legend_enemy_unit(sim: Variant, s: int, bf: int = -1) -> Dictionary:
	var pool: Array = sim.units_in_bf(1 - s, bf) if bf >= 0 else sim._spell_targets(s, false, 0, "enemy")
	var best: Dictionary = {}
	for u in pool:
		if best.is_empty() or sim._eff_might(u) < sim._eff_might(best):
			best = u
	return best




static func _legend_pick_from_ctx(sim: Variant, s: int, ctx: Dictionary, friendly: bool = true,
		bf_only: bool = false, exhausted_only: bool = false) -> Dictionary:
	var uid = int(ctx.get("uid", -1))
	if uid >= 0:
		var u: Variant = sim.unit_by_id(uid)
		if not u.is_empty():
			var us = int(u["side"])
			var side_ok = (us == s) if friendly else (us != s)
			var bf_ok: Variant = not bf_only or sim.bf_of(int(u["col"]), int(u["row"])) >= 0
			var ex_ok = not exhausted_only or bool(u.get("exhausted", false))
			if side_ok and bf_ok and ex_ok:
				return u
	return sim._legend_friendly(s, bf_only, exhausted_only) if friendly \
		else sim._legend_enemy_unit(s)




static func _legend_op(sim: Variant, s: int, op: Dictionary, ctx: Dictionary = {}) -> bool:
	var nm = String(op.get("op", ""))
	# 按侧取传奇名：AI（side 1）用自己的传奇名，不能套用玩家的「刀锋舞者」。
	var lname: Variant = sim.legend_name_for(s)
	match nm:
		"draw":
			var dn = int(op.get("n", 1))
			sim.draw_cards(s, dn)
			sim.log_line("  传奇「%s」：抽 %d 张" % [lname, dn], "good")
			return true
		"channel":
			var cn = int(op.get("n", 1))
			var n_ex: bool = bool(op.get("exhausted", false))
			var rf_before: Variant = (sim.ps[s]["rune_field"] as Array).size()
			sim.channel_runes(s, cn)
			var rf_now: Array = sim.ps[s]["rune_field"]
			# 「召出一枚休眠符文」= 这次召出的符文以休眠状态入场。
			# 不能事后横置「最后 N 枚」：牌库空时会误伤已有活跃符文，
			# 有「天界双足龙」时又会把奖励符文顶到前面（应让两者都休眠）。
			if n_ex:
				for ri in range(rf_before, rf_now.size()):
					(rf_now[ri] as Dictionary)["exhausted"] = true
				if rf_now.size() == rf_before:
					return false
			sim.log_line("  传奇「%s」：召出 %d 枚%s符文" % [lname, cn,
				"休眠" if n_ex else ""], "good")
			return true
		"ready_runes":
			var rn: int = sim._ready_runes_n(s, int(op.get("n", 2)))
			sim.log_line("  传奇「%s」：唤醒 %d 枚符文" % [lname, rn], "good")
			return rn > 0
		"resource":
			var e1 = int(op.get("energy", 0))
			var p1 = int(op.get("power", 0))
			# 限用途资源（卡莎：[获得][C]，仅可用于打出法术）：进专用池，
			# 不再走 add_resource（那只是把场上一枚符文回收重召，符文全活跃时等于没效果）。
			if bool(op.get("spell_only", false)):
				sim.spell_mana[s] = int(sim.spell_mana[s]) + e1
				sim.spell_power[s] = int(sim.spell_power[s]) + p1
				sim.log_line("  传奇「%s」：[获得] %d 点限法术法力 / %d 点限法术符能" % [
					lname, e1, p1], "good")
				sim.changed.emit()
				return true
			# 限单位资源（荒漠屠夫：[获得][2]，仅可用于打出单位或单位主动技）：
			# 进 unit_mana 抵扣池，单位费用/单位 [T] 费用优先消耗；法术与装备不能动用。
			if bool(op.get("unit_only", false)) and e1 > 0:
				sim.unit_mana[s] = int(sim.unit_mana[s]) + e1
				sim.log_line("  传奇「%s」：[获得] %d 点法力（仅可用于单位或单位主动技）" % [
					lname, e1], "good")
				sim.changed.emit()
				return true
			# 仅法术对决期间可用的资源（皎月女神）：进入「对决专用法力池」，
			# 不依赖符文牌库，也不会在场上飞出一枚符文；对决结束时清空。
			if bool(op.get("showdown_only", false)):
				sim.duel_mana_pool[s] = int(sim.duel_mana_pool[s]) + e1
				sim.log_line("  传奇「%s」：[获得] %d 点法力（仅可在本次法术对决期间消耗）" % [
					lname, e1], "good")
				sim.changed.emit()
				return true
			# 山隐之焰：这笔 [A] 只能付装备/装配 → 进独立的「限装备符能池」，
			# 不混进通用 power_pool，避免被法术/单位的符能支付吃掉。
			if bool(op.get("gear_only", false)) and p1 > 0:
				sim.gear_power[s] = int(sim.gear_power[s]) + p1
				if e1 > 0:
					sim.mana_pool[s] = int(sim.mana_pool[s]) + e1
				sim.log_line("  传奇「%s」：[获得] %d 点符能（仅可用于装备或装备技能，剩余 %d）" % [
					lname, p1, int(sim.gear_power[s])], "good")
				sim.changed.emit()
				return true
			sim.add_resource(s, e1, p1, String(op.get("domain", "")))
			var scope = ""
			if bool(op.get("unit_only", false)):
				scope = "（仅可用于单位或单位技能）"
			sim.log_line("  传奇「%s」：[获得] 法力 +%d / 符能 +%d%s" % [
				lname, e1, p1, scope], "good")
			return true
		"coin":
			var cn2 = int(op.get("n", 1))
			for _i in range(cn2):
				var bonus = 0
				if int(sim.legend_passive("coin_bonus_near_win", 0)) > 0 \
						and int(sim.ps[s]["score"]) >= sim.win_score() - 3:
					bonus = int(sim.legend_passive("coin_bonus_near_win", 0))
				sim.deploy_coin(s, bool(op.get("active", false)))
				if bonus > 0:
					var gs: Array = sim.gear[s]
					if not gs.is_empty():
						(gs[gs.size() - 1] as Dictionary)["coin_bonus"] = bonus
					sim.log_line("  传奇「%s」：接近胜利 → 金币额外产生 [%d]" % [
						lname, bonus], "good")
			return cn2 > 0
		"token":
			var tn = int(op.get("n", 1))
			for _i2 in range(tn):
				# 名字直接传给 _spawn_token：沙漠皇帝的 [百炼] 被动在生成时按名字判定。
				sim._spawn_token(s, int(op.get("might", 1)),
					String(op.get("name", "随从")))
				var nu: Array = sim.units
				if not nu.is_empty():
					var tu: Dictionary = nu[nu.size() - 1]
					tu["exhausted"] = not bool(op.get("active", false))
					if bool(op.get("fleeting", false)):
						tu["fleeting"] = true
			sim.log_line("  传奇「%s」：打出 %d 名 %d[S]「%s」" % [lname, tn,
				int(op.get("might", 1)), String(op.get("name", "随从"))], "good")
			return tn > 0
		"xp":
			sim.gain_xp(s, int(op.get("n", 1)))
			return true
		"exhaust_legend":
			sim.legend_ready[s] = false
			sim.log_line("  传奇「%s」变为休眠状态" % lname, "sys")
			return true
		"ready_legend":
			if not bool(sim.legend_ready[s]):
				sim.legend_ready[s] = true
				sim.log_line("  传奇「%s」变为活跃状态" % lname, "good")
			return true
		"empower_legend":
			if not bool(sim.legend_empowered[s]):
				sim.legend_empowered[s] = true
				sim.log_line("  传奇「%s」获得 [强化]" % lname, "good")
			return true
		"discharge":
			if not bool(sim.legend_empowered[s]):
				sim.log_line("  传奇「%s」未 [已强化] → 解除强化失败" % lname, "sys")
				return false
			sim.legend_empowered[s] = false
			sim.log_line("  传奇「%s」解除 [强化]" % lname, "sys")
			return true
		"buff_unit":
			var bu: Variant = sim._legend_friendly(s)
			if bu.is_empty():
				return false
			var bn = int(op.get("n", 1))
			bu["buff_s"] = int(bu.get("buff_s", 0)) + bn
			sim.log_line("  传奇「%s」：「%s」本回合 [S]+%d" % [
				lname, sim.card_name(String(bu["cid"])), bn], "good")
			return true
		"gain_unit":
			var gu: Variant = sim._legend_pick_from_ctx(s, ctx, true)
			if gu.is_empty():
				return false
			if int(gu.get("gain", 0)) > 0:
				gu["buff_s"] = int(gu.get("buff_s", 0)) + 2
				sim.log_line("  传奇「%s」：「%s」已有 [增益] → 改为本回合 [S]+2" % [
					lname, sim.card_name(String(gu["cid"]))], "good")
			else:
				sim._grant_gain(gu)
				sim.log_line("  传奇「%s」：「%s」获得 [增益]（[S]+1）" % [
					lname, sim.card_name(String(gu["cid"]))], "good")
			return true
		"buff_s_unit":
			var bu: Variant = sim._legend_pick_from_ctx(s, ctx, true)
			if bu.is_empty():
				return false
			var bn = int(op.get("n", 1))
			bu["buff_s"] = int(bu.get("buff_s", 0)) + bn
			sim.log_line("  传奇「%s」：「%s」本回合 [S]+%d（现 %d）" % [
				lname, sim.card_name(String(bu["cid"])), bn, sim._eff_might(bu)], "good")
			return true
		"ready_unit":
			var ru: Variant = sim._legend_pick_from_ctx(s, ctx, true, false, true)
			if ru.is_empty():
				return false
			ru["exhausted"] = false
			sim.log_line("  传奇「%s」：「%s」变为活跃" % [
				lname, sim.card_name(String(ru["cid"]))], "good")
			return true
		"recall_unit":
			var rc: Variant = sim._legend_pick_from_ctx(s, ctx, true, true)
			if rc.is_empty():
				return false
			var nmc: Variant = sim.card_name(String(rc["cid"]))
			sim._return_unit_to_hand(rc)
			sim.log_line("  传奇「%s」：「%s」返回手牌" % [lname, nmc], "good")
			return true
		"move_base":
			var mb: Variant = sim._legend_pick_from_ctx(s, ctx, true, true)
			if mb.is_empty():
				return false
			var nmb: Variant = sim.card_name(String(mb["cid"]))
			# 必须走 place_unit：同步 u["loc"]，否则规则位置仍停在原战场。
			sim.place_unit(mb, sim.LOC_BASE)
			if bool(op.get("ready_if_empowered", false)) and bool(sim.legend_empowered[s]):
				mb["exhausted"] = false
			sim.log_line("  传奇「%s」：「%s」移回基地%s" % [lname, nmb,
				"并变为活跃" if bool(op.get("ready_if_empowered", false))
					and bool(sim.legend_empowered[s]) else ""], "good")
			return true
		"move_between":
			var mv: Variant = sim._legend_pick_from_ctx(s, ctx, true)
			if mv.is_empty():
				return false
			if sim.bf_of(int(mv["col"]), int(mv["row"])) >= 0:
				sim.place_unit(mv, sim.LOC_BASE)
			else:
				# 必须走 place_unit：同步 u["loc"]，否则规则位置与显示格不一致。
				sim.place_unit(mv, "bf0" if sim.control[0] != 1 - s else "bf1")
			sim.log_line("  传奇「%s」：「%s」移动到%s" % [lname,
				sim.card_name(String(mv["cid"])),
				"基地" if int(mv["row"]) != sim.BF_ROW else "战场"], "good")
			return true
		"wander_unit":
			var wu: Variant = sim._legend_pick_from_ctx(s, ctx, true)
			if wu.is_empty():
				return false
			wu["wander_s"] = true
			sim.log_line("  传奇「%s」：「%s」本回合获得 [游走]" % [
				lname, sim.card_name(String(wu["cid"]))], "good")
			return true
		"assault_unit":
			var au: Variant = sim._legend_pick_from_ctx(s, ctx, true)
			if au.is_empty():
				return false
			var an = int(op.get("n", 1))
			au["assault_s"] = int(au.get("assault_s", 0)) + an
			sim.log_line("  传奇「%s」：「%s」本回合获得 [强攻%d]" % [
				lname, sim.card_name(String(au["cid"])), an], "good")
			return true
		"debuff_unit":
			var du: Variant = sim._legend_pick_from_ctx(s, ctx, false)
			if du.is_empty():
				return false
			var dn2 = int(op.get("n", 1))
			du["buff_s"] = int(du.get("buff_s", 0)) - dn2
			var du_fl = int(op.get("floor", 0))
			if du_fl > 0 and int(sim._base_card_might(du)) + int(du.get("buff_s", 0)) < du_fl:
				du["buff_s"] = du_fl - int(sim._base_card_might(du))
			sim.log_line("  传奇「%s」：「%s」本回合 [S]-%d" % [
				lname, sim.card_name(String(du["cid"])), dn2], "bad")
			return true
		"bulwark_unit":
			var bl: Variant = sim._legend_pick_from_ctx(s, ctx, true)
			if bl.is_empty():
				return false
			bl["bulwark_s"] = true
			sim.log_line("  传奇「%s」：「%s」本回合获得 [壁垒]" % [
				lname, sim.card_name(String(bl["cid"]))], "good")
			return true
		"damage_enemy":
			var de: Variant = sim._legend_pick_from_ctx(s, ctx, false)
			if de.is_empty():
				return false
			sim._rad_hit(de, int(op.get("n", 1)), "legend")
			return true
		"stun_enemy":
			var se: Variant = sim._legend_enemy_unit(s)
			if se.is_empty():
				return false
			se["stunned"] = true
			sim.log_line("  传奇「%s」：「%s」被眩晕" % [
				lname, sim.card_name(String(se["cid"]))], "bad")
			return true
		"discard_draw":
			if (sim.ps[s]["hand"] as Array).is_empty():
				sim.log_line("  传奇「%s」：手牌为空 → 无法弃牌" % lname, "sys")
				return false
			sim._queue_discard(s, sim.legend_id_for(s), int(op.get("d", 1)),
				int(op.get("w", 0)))
			return true
		"peek_draw":
			# 通用近似入口（保留给其它卡）；虚空遁地兽已改用下方的精准实现。
			sim.draw_cards(s, int(op.get("n", 1)))
			sim.log_line("  传奇「%s」：展示主牌堆顶 2 张，选择 1 张入手（近似）" % lname, "good")
			return true
		"peek2_banish_play":
			# 虚空遁地兽（精准）：展示顶 2 张 → 可放逐其中一张并打出 → 其余回收。
			# 休眠传奇是发动费用（exhaust_legend 由 _legend_apply_op 结算），
			# 选择「不打出」也不会恢复活跃。
			if not bool(sim.legend_ready[s]):
				return false
			var p2_deck: Array = sim.ps[s]["deck"]
			if p2_deck.is_empty():
				sim.log_line("  传奇「%s」：主牌堆为空 → 无法展示" % lname, "sys")
				return false
			var p2_top: Array = []
			for _i in range(mini(2, p2_deck.size())):
				p2_top.append(String(p2_deck.pop_back()))
			var p2_scored: Array = []
			for _i2 in range(p2_top.size()):
				var p2_cid = String(p2_top[_i2])
				var p2_c: Dictionary = sim.cards.get(p2_cid, {})
				if p2_c.is_empty():
					continue
				var p2_cost = {"energy": int(p2_c.get("energy", 0)),
					"power": int(p2_c.get("power", 0)),
					"domain": String(p2_c.get("power_domain", ""))}
				if not sim._cost_affordable(s, p2_cost):
					# 展示的两张都亮给玩家看，但付不起的这张不能选（UI 会灰显）。
					sim.log_line("  「%s」费用不足（需要 %d 法力%s）→ 无法选择" % [
						sim.card_name(p2_cid), int(p2_c.get("energy", 0)),
						(" + 符能 %d" % int(p2_c.get("power", 0)))
							if int(p2_c.get("power", 0)) > 0 else ""], "sys")
					continue
				var p2_other = String(p2_top[1 - _i2]) if p2_top.size() > 1 else ""
				var p2_val = float(int(p2_c.get("might", 0))) \
					if sim.primary_type(p2_c) == sim.CT_UNIT \
					else 1.0 + sim.DeckAI.effect_bias(sim, s, p2_cid)
				p2_scored.append({"cid": p2_cid, "other": p2_other, "val": p2_val})
			p2_scored.sort_custom(func(a, b): return float(a["val"]) > float(b["val"]))
			var p2_opts: Array = []
			var p2_acts: Array = []
			for x2 in p2_scored:
				p2_opts.append(sim.card_name(String(x2["cid"])))
				p2_acts.append({"type": "peek2_play", "cid": String(x2["cid"]),
					"other": String(x2["other"])})
			if p2_opts.is_empty():
				for cid2 in p2_top:
					p2_deck.insert(0, String(cid2))
				sim._on_cards_recycled(s, p2_top.size())
				sim.log_line("  传奇「%s」：展示顶 %d 张，均无法支付 → 全部回收" % [
					lname, p2_top.size()], "sys")
				return true
			p2_opts.append("不打出")
			p2_acts.append({"type": "peek2_skip", "cards": p2_top})
			# 无交互（AI / 无头回归）直接按估值最高的选项结算，避免挂起待决。
			if not sim.ui_reactions:
				sim._resolve_choice_action(s, p2_acts[0] as Dictionary)
				sim.changed.emit()
				return true
			sim.pending_target = {"side": s, "kind": "peek2",
				"options": p2_opts, "option_actions": p2_acts,
				"cards": p2_top,
				"title": "虚空遁地兽：展示顶 %d 张" % p2_top.size()}
			sim.log_line("  传奇「%s」：展示主牌堆顶 %d 张 → 选择一张放逐并打出，或放弃" % [
				lname, p2_top.size()], "sys")
			return true
		"bank_banish_spell":
			# 戏命师：本回合每第 4 张放逐的法术 → 全部回废牌堆、召 4 枚符文、抽 1
			var arr: Array = sim.legend_banished_spells[s]
			var bc0 = String(ctx.get("cid", ""))
			if bc0 != "":
				var tr0: Array = sim.ps[s]["trash"]
				var at0 = tr0.rfind(bc0)
				if at0 >= 0:
					tr0.remove_at(at0)
				(sim.banished[s] as Array).append(bc0)
				arr.append(bc0)
			sim.log_line("  传奇「%s」：放逐本法术（%d/4）" % [lname, arr.size()], "sys")
			if arr.size() >= 4:
				for rc in arr:
					(sim.banished[s] as Array).erase(String(rc))
					(sim.ps[s]["trash"] as Array).append(String(rc))
				sim.legend_banished_spells[s] = []
				sim.channel_runes(s, 4)
				sim.draw_cards(s, 1)
				sim.log_line("  传奇「%s」：已放逐 4 张法术 → 全部回废牌堆、召出 4 枚符文并抽 1 张" % lname, "gold")
			return true
		"count_target":
			sim.legend_target_count[s] = int(sim.legend_target_count[s]) + 1
			return true
		"attach_gear":
			var cands_ag: Array = sim._legend_attachable_gear(s)
			var best_g: Dictionary = {}
			for g in cands_ag:
				if int((g as Dictionary).get("host_uid", -1)) < 0:
					best_g = g
					break
			if best_g.is_empty() and not cands_ag.is_empty():
				best_g = cands_ag[0]
			if best_g.is_empty():
				sim.log_line("  传奇「%s」：没有可装配的武装" % lname, "sys")
				return false
			var host: Variant = sim._legend_friendly(s)
			if host.is_empty():
				return false
			sim.attach_gear(int(best_g["uid"]), int(host["uid"]))
			sim.log_line("  传奇「%s」：将「%s」装配到「%s」" % [lname,
				sim.card_name(String(best_g["cid"])), sim.card_name(String(host["cid"]))], "good")
			return true
		"ready_gear":
			# 已强化的件数由 LegendEffects 的 t_empowered 定义（n=2）表达，这里不再叠加。
			var need_g = int(op.get("n", 1))
			var done_g = 0
			for g in (sim.gear[s] as Array):
				if done_g >= need_g:
					break
				if bool((g as Dictionary).get("exhausted", false)):
					(g as Dictionary)["exhausted"] = false
					done_g += 1
			sim.log_line("  传奇「%s」：唤醒 %d 件装备" % [lname, done_g], "good")
			return done_g > 0
		"spawn_mirror":
			# 诡术妖姬：弃 1 张手牌 → 先打出一名 0[S] 活跃「映像」，
			# 再压入结算链：「该映像变为该处另一名单位的复制体」（可被响应弹走）。
			var bf = int(ctx.get("bf", -1))
			if bf < 0 or (sim.ps[s]["hand"] as Array).is_empty():
				sim.log_line("  传奇「%s」：没有手牌可弃 → 跳过" % lname, "sys")
				return false
			sim._queue_discard(s, sim.legend_id_for(s), 1, 0)
			sim._spawn_token_at(s, 0, bf, true, "映像", {}, true)
			var tu2: Dictionary = sim.units[sim.units.size() - 1]
			tu2["legend_mirror"] = true
			(tu2["card"] as Dictionary)["name"] = "映像"
			(tu2["card"] as Dictionary)["might"] = 0
			sim.log_line("  传奇「%s」：弃 1 张手牌，在战场 %s 打出一名 0[S] 活跃「映像」（[瞬息]）" % [
				lname, sim.bf_label(bf)], "good")
			# 弃牌是费用：弃完再压复制链（人类/headless 都走 resolve_discard 收尾）。
			sim._pending_mirror = {"bf": bf, "uid": int(tu2["uid"]), "side": s}
			if not sim.pending_discard.is_empty():
				return true
			sim._finish_mirror_copy(s)
			return true
		"grass":
			# 翠神：把该战场替换为「草丛」指示物；得分后自动换回原战场。
			var gbf = int(ctx.get("bf", -1))
			if gbf < 0 or gbf >= 2:
				return false
			sim.bf_grass[gbf] = true
			sim.bf_grass_owner[gbf] = s
			var gn = 0
			for u in sim.units_in_bf(0, gbf) + sim.units_in_bf(1, gbf):
				var tags: Array = (u.get("card", {}) as Dictionary).get("tags", [])
				for tg in ["Bird", "Cat", "Dog", "Poro", "Ivern"]:
					if tags.has(tg):
						gn += 1
						break
			sim.log_line("  传奇「%s」：为战场 %s 换上「草丛」→ 相关单位 +1[S]（%d 名）" % [
				lname, sim.bf_label(gbf), gn], "good")
			return true
		"hand_teemo":
			var got = false
			for u in sim.units.duplicate():
				if int(u["side"]) == s and String(u.get("cid", "")) == "ogn-165-298":
					(sim.ps[s]["hand"] as Array).append("ogn-165-298")
					sim.units.erase(u)
					got = true
					break
			if not got:
				for u in sim.units.duplicate():
					if String(u.get("cid", "")) == "ogn-165-298":
						(sim.ps[s]["hand"] as Array).append("ogn-165-298")
						sim.units.erase(u)
						got = true
						break
			sim.log_line("  传奇「%s」：将提莫收回手牌%s" % [lname, "" if got else "（场上没有提莫）"], "good")
			return got
		"debuff_attacker":
			var atk_uid = int(ctx.get("uid", -1))
			var atk: Variant = sim.unit_by_id(atk_uid)
			if atk.is_empty():
				return false
			var n2 = int(op.get("n", 1))
			atk["buff_s"] = int(atk.get("buff_s", 0)) - n2
			var atk_fl = int(op.get("floor", 0))
			if atk_fl > 0 and int(sim._base_card_might(atk)) + int(atk.get("buff_s", 0)) < atk_fl:
				atk["buff_s"] = atk_fl - int(sim._base_card_might(atk))
			sim.log_line("  传奇「%s」：进攻方「%s」本回合 [S]-%d" % [
				lname, sim.card_name(String(atk["cid"])), n2], "bad")
			return true
	return false




static func legend_t_block_reason(sim: Variant, s: int) -> String:
	var tdef: Dictionary = sim._legend_t_def_for(s)
	# [反应]/[迅捷] 型传奇 [T] 可在响应窗使用，不受主阶段/回合方限制。
	# 铁铠冥魂（rad-170）是 RAD 专用代码里的反应型 [T]，def 为空需单独放行。
	var react_t = bool(tdef.get("reaction", false)) or bool(tdef.get("quick", false)) \
		or sim._legend_is("rad-170-167", s)
	if (sim.phase != "MAIN" or sim.winner != -1 or s != sim.side) and not react_t:
		return "只能在你的主阶段使用"
	if bool(sim.legend_t_used[s]):
		return "本回合传奇主动技已使用"
	var def: Variant = sim.legend_def_for(s)
	if def.is_empty():
		if sim.has_legend_t(s):
			return sim._rad_legend_t_reason(s)
		return "该传奇没有主动技"
	if not def.has("t") and String(def.get("special", "")) != "khazix_t":
		return "该传奇没有主动技"
	if not bool(sim.legend_ready[s]):
		return "传奇处于休眠状态"
	# 虚空掠夺者：两种模式都要经验；给增益还要求场上有单位。
	if String(def.get("special", "")) == "khazix_t":
		if int(sim.xp[s]) < 1:
			return "经验不足（需 1 经验）"
		if sim.units.is_empty():
			return "场上没有单位可接受 [增益]"
		return ""
	# [强化] 型传奇：未强化时按钮执行强化，按强化费用判断
	if not bool(sim.legend_empowered[s]) and def.has("empower"):
		var ecost: Dictionary = (def["empower"] as Dictionary).get("cost", {})
		if sim.available_energy(s) < int(ecost.get("energy", 0)) \
				or sim.available_power(s, String(ecost.get("power_domain", ""))) \
					+ sim.available_coin_power(s) < int(ecost.get("power", 0)):
			return "资源不足（强化需 [%d] / [%d]）" % [
				int(ecost.get("energy", 0)), int(ecost.get("power", 0))]
		return ""
	var t: Dictionary = sim._legend_t_def_for(s)
	# 皎月女神：[获得][1] 仅可在法术对决期间消耗 → 没有对决时不允许发动。
	var duel_only_res = false
	for _op_v in (t.get("ops", []) as Array):
		if bool((_op_v as Dictionary).get("showdown_only", false)):
			duel_only_res = true
			break
	if duel_only_res and not sim.duel_active and sim.spell_chain.is_empty():
		return "只能在法术对决期间使用"
	var xc = int(t.get("xp_cost", 0))
	if xc > int(sim.xp[s]):
		return "经验不足（需 %d）" % xc
	var req: Dictionary = t.get("require", {})
	if int(req.get("plays_min", -1)) >= 0 \
			and int(sim.plays_this_turn[s]) < int(req.get("plays_min", 0)):
		return "[鼓舞] 条件未满足（本回合尚未打出其他牌）"
	if bool(req.get("gear_played", false)) and int(sim.equipment_played_this_turn[s]) <= 0:
		return "本回合尚未打出武装"
	if int(req.get("target_count_min", -1)) >= 0 \
			and int(sim.legend_target_count[s]) < int(req.get("target_count_min", 0)):
		return "本回合指定敌方目标次数不足"
	if bool(req.get("empowered", false)) and not bool(sim.legend_empowered[s]):
		return "传奇未 [已强化]"
	for op_v in (t.get("ops", []) as Array):
		if String((op_v as Dictionary).get("op", "")) == "attach_gear" 				and sim._legend_attachable_gear(s).is_empty():
			return "没有可装配的武装"
	var cost: Dictionary = sim._legend_t_cost(s, t)
	if sim.available_energy(s) < int(cost.get("energy", 0)) \
			or sim.available_power(s, String(cost.get("power_domain", ""))) \
				+ sim.available_coin_power(s) < int(cost.get("power", 0)):
		return "资源不足"
	return ""




static func _legend_t_def_for(sim: Variant, s: int) -> Dictionary:
	var def: Variant = sim.legend_def_for(s)
	if bool(sim.legend_empowered[s]) and def.has("t_empowered"):
		return def.get("t_empowered", {}) as Dictionary
	return def.get("t", {}) as Dictionary




static func _legend_attachable_gear(sim: Variant, s: int) -> Array:
	var out: Array = []
	for g in (sim.gear[s] as Array):
		if bool(sim.gear_eff_of(g).get("equip", false)):
			out.append(g)
	return out




static func _legend_ops_target_kind(sim: Variant, ops: Array) -> String:
	for op_v in ops:
		match String((op_v as Dictionary).get("op", "")):
			"gain_unit", "wander_unit", "bulwark_unit", "assault_unit", 					"buff_s_unit", "ready_unit", "recall_unit", "move_between", 					"move_base", "attach_gear":
				return "own"
			"debuff_unit", "damage_enemy":
				return "enemy"
	return ""




static func _legend_ops_target_candidates(sim: Variant, s: int, ops: Array) -> Array:
	var kind: Variant = sim._legend_ops_target_kind(ops)
	if kind == "":
		return []
	var op0 = ""
	for op_v in ops:
		var on = String((op_v as Dictionary).get("op", ""))
		if on in ["gain_unit", "wander_unit", "bulwark_unit", "assault_unit",
				"buff_s_unit", "ready_unit", "recall_unit", "move_between",
				"move_base", "attach_gear", "debuff_unit", "damage_enemy"]:
			op0 = on
			break
	var out: Array = []
	for u in sim.units:
		var us = int(u["side"])
		if kind == "own" and us != s:
			continue
		if kind == "enemy" and us == s:
			continue
		if op0 == "ready_unit" and not bool(u.get("exhausted", false)):
			continue
		if (op0 == "recall_unit" or op0 == "move_base") 				and sim.bf_of(int(u["col"]), int(u["row"])) < 0:
			continue
		out.append(u)
	return out




static func _legend_t_target_kind(sim: Variant, t: Dictionary) -> String:
	return sim._legend_ops_target_kind(t.get("ops", []) as Array)




static func _legend_t_target_candidates(sim: Variant, s: int, t: Dictionary) -> Array:
	return sim._legend_ops_target_candidates(s, t.get("ops", []) as Array)




static func _legend_unattached_gear(sim: Variant, s: int) -> Dictionary:
	for g in sim._legend_attachable_gear(s):
		if int((g as Dictionary).get("host_uid", -1)) < 0:
			return g
	return {}




static func _legend_t_cost(sim: Variant, s: int, t: Dictionary) -> Dictionary:
	var cost: Dictionary = (t.get("cost", {}) as Dictionary).duplicate()
	var ops: Array = t.get("ops", []) as Array
	var attach = false
	for op_v in ops:
		if String((op_v as Dictionary).get("op", "")) == "attach_gear":
			attach = true
			break
	if attach and sim._legend_unattached_gear(s).is_empty():
		cost["energy"] = 0
		cost["power"] = 0
	# 含羞蓓蕾：「场上每存在一名 [瞬息] 友方单位，费用 -1」。
	# 必须在这里统一折算，block_reason / 支付预览 / 实际支付才同口径——
	# 旧实现只在 activate_legend 支付时减，费用检查仍按 4 费拦人，
	# 4 只精灵把费用减到 0 也发动不了。
	var fd = int(t.get("fleeting_discount", 0))
	if fd > 0:
		var fl = 0
		for u in sim.units:
			if int(u["side"]) == s and bool(u.get("fleeting", false)):
				fl += 1
		cost["energy"] = maxi(0, int(cost.get("energy", 0)) - fd * fl)
	return cost




static func legend_pay_preview(sim: Variant, s: int) -> Dictionary:
	if sim.is_bomb_legend(s):
		return {"energy": 0, "power": 1, "power_domain": ""}
	var def: Variant = sim.legend_def_for(s)
	if def.is_empty():
		return {}
	var emp_def: Dictionary = def.get("empower", {})
	if not emp_def.is_empty() and not bool(sim.legend_empowered[s]):
		var ec: Dictionary = emp_def.get("cost", {})
		return {"energy": int(ec.get("energy", 0)),
			"power": int(ec.get("power", 0)),
			"power_domain": String(ec.get("power_domain", ""))}
	var t: Dictionary = sim._legend_t_def_for(s)
	if t.is_empty():
		return {}
	var cost: Dictionary = sim._legend_t_cost(s, t)
	return {"energy": int(cost.get("energy", 0)),
		"power": int(cost.get("power", 0)),
		"power_domain": String(cost.get("power_domain", ""))}




static func _activate_table_legend(sim: Variant, s: int) -> bool:
	var def: Variant = sim.legend_def_for(s)
	if def.is_empty():
		return false
	if String(def.get("special", "")) == "khazix_t":
		return sim._activate_khazix_t(s)
	# [强化] 型传奇：未强化时，[T] 按钮优先执行强化（原型把强化并到同一入口）
	var emp_def: Dictionary = def.get("empower", {})
	if not emp_def.is_empty() and not bool(sim.legend_empowered[s]):
		return sim._activate_legend_empower(s, emp_def)
	var t: Dictionary = sim._legend_t_def_for(s)
	if t.is_empty():
		return false
	# 维护者口径（2026-11-17）：技能默认上链。通用 [T]（表驱动 ops）先付费用，
	# 效果作为触发式技能入链，对手可响应；无交互路径仍立即结算。
	# 具体结算在函数末尾按 _push_legend_ops_chain 的结果选择。
	var reason: Variant = sim.legend_t_block_reason(s)
	if reason != "":
		sim.log_line("传奇 [T] 无法使用：%s" % reason, "sys")
		return false
	var lname: Variant = sim.legend_name_for(s)
	# 人类侧：带目标的 [T] 先选单位（只选一个就自动用，不额外点一次）。
	if sim._human_controls(s) and int(sim.legend_t_target[s]) < 0:
		var tk: Variant = sim._legend_t_target_kind(t)
		if tk != "":
			var cands_t: Array = sim._legend_t_target_candidates(s, t)
			if cands_t.size() > 1:
				var t_opts: Array = []
				var t_acts: Array = []
				for cu in cands_t:
					t_opts.append("「%s」%d[S]" % [
						sim.card_name(String(cu["cid"])), sim._eff_might(cu)])
					t_acts.append({"type": "legend_t_pick", "s": s,
						"uid": int(cu["uid"])})
				t_opts.append("取消发动")
				t_acts.append({"type": "legend_t_cancel", "s": s})
				sim.pending_legend_t = {"side": s}
				sim.pending_target = {"side": s, "kind": "choice", "src_uid": -1,
					"options": t_opts, "option_actions": t_acts,
					"title": "传奇「%s」：选择目标" % lname,
					"description": "选择%s。" % ("一名敌方式单位" if tk == "enemy" else "一名友方单位")}
				sim.log_line("%s：传奇「%s」[T] 等待选择目标" % [sim.side_name(s), lname], "sys")
				sim.changed.emit()
				return true
			if cands_t.size() == 1:
				sim.legend_t_target[s] = int(cands_t[0]["uid"])
	var xc = int(t.get("xp_cost", 0))
	if xc > 0:
		sim.xp[s] = int(sim.xp[s]) - xc
		sim.log_line("  传奇「%s」：消耗 %d 经验" % [lname, xc], "good")
	var cost: Dictionary = sim._legend_t_cost(s, t)
	var ce = int(cost.get("energy", 0))
	var cp = int(cost.get("power", 0))
	# 含羞蓓蕾的 [瞬息] 减费已在 _legend_t_cost 里统一折算，这里不再二次扣。
	if ce > 0 or cp > 0:
		sim.spend_runes(s, {"energy": ce, "power": cp,
			"power_domain": String(cost.get("power_domain", ""))}, 0)
	sim.legend_t_used[s] = true
	# [T] = 横置：传奇用完转为休眠，下个活跃阶段（start_turn）自动恢复。
	sim.legend_ready[s] = false
	sim.log_line("传奇「%s」[T] 发动 → 传奇休眠（下个活跃阶段自动活跃）" % lname, "gold")
	var ops: Array = t.get("ops", []) as Array
	# 获得费用资源的技能不入链（卡莎卡面明确：无法成为其他法术的反应目标）。
	# 关键交互：在对手的法术对决响应窗里发动后，资源必须「立刻」可用，
	# 否则会被暂存到对决结束之后才结算 —— 玩家想「传奇 [T] + 迅捷法术」
	# 连招时没有付得起的符能，窗口一过单位就被打死了（2026-11-18 战报）。
	var tctx: Dictionary = {}
	if int(sim.legend_t_target[s]) >= 0:
		tctx["uid"] = int(sim.legend_t_target[s])
	if sim._legend_ops_resource_only(ops):
		sim._legend_busy = true
		sim._legend_run_ops(s, ops, tctx)
		sim._legend_busy = false
		sim.legend_t_target[s] = -1
		sim.changed.emit()
		return true
	if sim._push_legend_ops_chain(s, ops, tctx):
		sim.legend_t_target[s] = -1
		sim.changed.emit()
		return true
	sim._legend_busy = true
	sim._legend_run_ops(s, ops, tctx)
	sim._legend_busy = false
	sim.legend_t_target[s] = -1
	sim.changed.emit()
	return true




static func _activate_legend_empower(sim: Variant, s: int, emp: Dictionary) -> bool:
	if sim.phase != "MAIN" or sim.winner != -1 or s != sim.side:
		sim.log_line("传奇 [强化] 无法使用：只能在你的主阶段使用", "sys")
		return false
	var cost: Dictionary = emp.get("cost", {})
	var ce = int(cost.get("energy", 0))
	var cp = int(cost.get("power", 0))
	if sim.available_energy(s) < ce \
			or sim.available_power(s, String(cost.get("power_domain", ""))) \
				+ sim.available_coin_power(s) < cp:
		sim.log_line("传奇 [强化] 无法使用：资源不足（需 [%d] / [%d]）" % [ce, cp], "sys")
		return false
	if ce > 0 or cp > 0:
		sim.spend_runes(s, {"energy": ce, "power": cp,
			"power_domain": String(cost.get("power_domain", ""))}, 0)
	sim.legend_empowered[s] = true
	sim.log_line("传奇「%s」[强化] 发动 → 已强化" % String(sim.legend.get("name", "传奇")), "gold")
	sim.changed.emit()
	return true




static func _activate_khazix_t(sim: Variant, s: int) -> bool:
	if sim.legend_t_block_reason(s) != "":
		return false
	# 「给予一名单位 [增益]」按字面双方单位都能选，所以只要场上有单位即可。
	var can_gain: Variant = int(sim.xp[s]) >= 1 and not sim.units.is_empty()
	var sleeping: Variant = sim._legend_friendly(s, true, true)
	var can_move: Variant = int(sim.xp[s]) >= 2 and not sleeping.is_empty()
	if not can_gain and not can_move:
		sim.log_line("传奇 [T] 无法使用：经验不足", "sys")
		return false
	if sim.ui_reactions and sim._human_controls(s):
		# 已有待决浮层时不覆盖（避免把别的选择顶掉）。
		if not sim.pending_target.is_empty() or bool(sim.legend_t_used[s]):
			return false
		var gain_hint = ""
		if int(sim.xp[s]) < 1:
			gain_hint = "经验不足：需要 1 经验"
		elif sim.units.is_empty():
			gain_hint = "场上没有单位可接受 [增益]"
		var move_hint = ""
		if int(sim.xp[s]) < 2:
			move_hint = "经验不足：需要 2 经验"
		elif sleeping.is_empty():
			move_hint = "没有处于休眠状态的友方战场单位"
		sim.pending_target = {"side": s, "kind": "choice", "cid": sim.legend_id_for(s),
			"src_uid": -1,
			"options": [
				"消耗 1 经验：给予一名单位 [增益]",
				"消耗 2 经验：将一名休眠友方单位移回基地",
			],
			"option_actions": [
				{"type": "khazix_mode", "mode": "gain"},
				{"type": "khazix_mode", "mode": "move"},
			],
			"option_disabled": [not can_gain, not can_move],
			"option_hints": [gain_hint, move_hint],
			"title": "虚空掠夺者 [T]：选择使用哪一项",
			"description": "灰色选项当前不可用（经验不足 / 没有合法目标）。" \
				if (not can_gain or not can_move) else ""}
		sim.log_line("传奇「%s」[T]：选择「给增益」或「移回基地」%s" % [
			String(sim.legend.get("name", "传奇")),
			"" if can_gain and can_move else "（不可用项已暗置）"], "sys")
		sim.changed.emit()
		return true
	# AI / 无交互路径：卡兹克容易被杀 → 2 经验撤回基地；否则优先给增益。
	if can_move:
		var recall_uid: Variant = sim._ai_khazix_recall_uid(s)
		if recall_uid >= 0:
			return sim._khazix_apply(s, "move", recall_uid)
	if can_gain:
		return sim._khazix_do_mode(s, "gain")
	if can_move:
		return sim._khazix_do_mode(s, "move")
	return false




static func _ai_khazix_recall_uid(sim: Variant, s: int) -> int:
	if int(sim.xp[s]) < 2:
		return -1
	var threat = 0
	for e in sim.units:
		if int(e["side"]) == s:
			continue
		if sim.bf_of(int(e["col"]), int(e["row"])) < 0:
			threat += sim._eff_might(e)
	for u in sim._khazix_targets(s, "move"):
		var cid = String(u.get("cid", ""))
		if cid != "unl-143-219" and cid != "unl-143a-219":
			continue
		if threat >= sim._eff_might(u):
			return int(u["uid"])
	return -1




static func _khazix_targets(sim: Variant, s: int, mode: String) -> Array:
	var out: Array = []
	if mode == "move":
		if int(sim.xp[s]) < 2:
			return out
		for u in sim.units:
			if int(u["side"]) != s or not bool(u.get("exhausted", false)):
				continue
			if sim.bf_of(int(u["col"]), int(u["row"])) < 0:
				continue
			out.append(u)
	else:
		# 官方中文是「给予一名单位 [增益]」——按字面双方单位都可选。
		if int(sim.xp[s]) < 1:
			return out
		for u in sim.units:
			out.append(u)
	return out




static func _khazix_do_mode(sim: Variant, s: int, mode: String) -> bool:
	if sim.legend_t_block_reason(s) != "":
		return false
	var targets: Variant = sim._khazix_targets(s, mode)
	if targets.is_empty():
		return false
	var human: Variant = sim.ui_reactions and sim._human_controls(s) and not sim._ai_decides(s)
	if human:
		if not sim.pending_target.is_empty():
			return false
		if targets.size() > 1:
			var opts: Array = []
			var acts: Array = []
			for u in targets:
				opts.append("%s「%s」%d[S]%s" % [
					"我方" if int(u["side"]) == s else "敌方",
					sim.card_name(String(u["cid"])), sim._eff_might(u),
					"（休眠）" if bool(u.get("exhausted", false)) else ""])
				acts.append({"type": "khazix_apply", "mode": mode, "uid": int(u["uid"])})
			sim.pending_target = {"side": s, "kind": "choice", "cid": sim.legend_id_for(s),
				"src_uid": -1, "options": opts, "option_actions": acts,
				"title": "虚空掠夺者 [T]：选择%s的目标" % (
					"移回基地" if mode == "move" else "获得 [增益]")}
			sim.log_line("传奇「%s」[T]：选择目标（%s）" % [
				String(sim.legend.get("name", "传奇")),
				"移回基地" if mode == "move" else "给增益"], "sys")
			sim.changed.emit()
			return true
		# 只有唯一合法目标（包括「只能给敌方 [增益]」）→ 人类也直接结算。
		return sim._khazix_apply(s, mode, int(targets[0]["uid"]))
	# AI/无头：给增益只挑友方；移回基地的目标本来就是友方。
	# 增益优先给「战场上的单位」（本回合能兑现），尤其正在交战的战场；
	# 旧实现只按战力，会把 +1 送给基地里的大单位（战报：应给据守的诱人仙灵）。
	var pick: Dictionary = {}
	var pick_v = -1.0e30
	for u in targets:
		if mode != "move" and int(u["side"]) != s:
			continue
		var uv: Variant = float(sim._eff_might(u))
		var ub: Variant = sim.bf_of(int(u["col"]), int(u["row"]))
		if ub >= 0:
			uv += 20.0
			if not sim.units_in_bf(1 - s, ub).is_empty():
				uv += 100.0
		if bool(u.get("exhausted", false)):
			uv -= 2.0
		if pick.is_empty() or uv > pick_v:
			pick_v = uv
			pick = u
	if pick.is_empty():
		return false
	return sim._khazix_apply(s, mode, int(pick["uid"]))




static func _khazix_apply(sim: Variant, s: int, mode: String, uid: int) -> bool:
	if sim.legend_t_block_reason(s) != "":
		return false
	var u: Variant = sim.unit_by_id(uid)
	if u.is_empty():
		return false
	# 「给增益」按字面可选任一单位；「移回基地」必须是己方休眠战场单位。
	if mode != "gain" and int(u["side"]) != s:
		return false
	if mode == "move":
		if int(sim.xp[s]) < 2 or not bool(u.get("exhausted", false)) \
				or sim.bf_of(int(u["col"]), int(u["row"])) < 0:
			return false
		sim.xp[s] = int(sim.xp[s]) - 2
		sim.legend_t_used[s] = true
		sim.legend_ready[s] = false
		var nmc: Variant = sim.card_name(String(u["cid"]))
		if sim._use_trigger_chain():
			sim._place_trigger_items([{
				"owner": s, "cid": sim.legend_id_for(s),
				"kind": "khazix_move",
				"payload": {"uid": uid},
			}])
		else:
			sim.place_unit(u, sim.LOC_BASE)
		sim.log_line("传奇「%s」[T]：消耗 2 经验 → 「%s」移回基地%s" % [
			String(sim.legend.get("name", "传奇")), nmc,
			"（上链）" if sim._use_trigger_chain() else ""], "gold")
		sim.changed.emit()
		return true
	if int(sim.xp[s]) < 1:
		return false
	sim.xp[s] = int(sim.xp[s]) - 1
	sim.legend_t_used[s] = true
	sim.legend_ready[s] = false
	if sim._use_trigger_chain():
		sim._place_trigger_items([{
			"owner": s, "cid": sim.legend_id_for(s),
			"kind": "khazix_gain",
			"payload": {"uid": uid},
		}])
	else:
		sim._grant_gain(u)
	sim.log_line("传奇「%s」[T]：消耗 1 经验 → 「%s」获得 [增益]%s" % [
		String(sim.legend.get("name", "传奇")), sim.card_name(String(u["cid"])),
		"（上链）" if sim._use_trigger_chain() else ""], "gold")
	sim.changed.emit()
	return true




static func activate_legend(sim: Variant, s: int) -> bool:
	if not sim.ui_reactions:
		return sim._activate_legend_impl(s)
	sim._fepr_enter(sim.FeprStage.CONFIRM)
	var ok: Variant = sim._activate_legend_impl(s)
	sim._fepr_exit()
	return ok




static func _activate_legend_impl(sim: Variant, s: int) -> bool:
	# 魄罗熔炉：控制此战场时，友方传奇获得「[T]：贴附一件武装」。
	if sim.phase == "MAIN" and sim.winner == -1 and s == sim.side and not bool(sim.legend_t_used[s]):
		for b_pf in range(3 if sim.pit_active else 2):
			if int(sim.control[b_pf]) != s or sim.bf_id(b_pf) != "sfd-208-221":
				continue
			var pf_g: Dictionary = {}
			for g_pf in (sim.gear[s] as Array):
				if int(g_pf.get("host_uid", -1)) < 0 						and bool(sim.gear_eff_of(g_pf).get("equip", false)):
					pf_g = g_pf
					break
			var pf_u: Dictionary = {}
			for u_pf in sim.units:
				if int(u_pf["side"]) == s:
					pf_u = u_pf
					break
			if not pf_g.is_empty() and not pf_u.is_empty():
				sim.legend_t_used[s] = true
				if sim._use_trigger_chain():
					sim._place_trigger_items([{
						"owner": s, "cid": sim.legend_id_for(s),
						"kind": "legend_attach",
						"payload": {"gear_uid": int(pf_g["uid"]),
							"unit_uid": int(pf_u["uid"])},
					}])
				else:
					sim.attach_gear(int(pf_g["uid"]), int(pf_u["uid"]))
				sim.log_line("  「魄罗熔炉」：传奇 [T] → 将「%s」贴附到「%s」%s" % [
					sim.card_name(String(pf_g["cid"])), sim.card_name(String(pf_u["cid"])),
					"（上链）" if sim._use_trigger_chain() else ""], "good")
				sim.changed.emit()
				return true
	if not sim.is_bomb_legend(s):
		if sim._activate_rad_legend(s):
			return true
		return sim._activate_table_legend(s)
	if sim.phase != "MAIN" or sim.winner != -1 or s != sim.side:
		return false
	if bool(sim.legend_t_used[s]):
		return false
	# [1] = 1 能量（任意域耗 1 符文），[A] = 1 任意域符能（回收 1 符文）
	if sim.available_energy(s) < 1 \
			or sim.available_power(s, "") + sim.available_coin_power(s) < 1:
		return false
	sim.spend_runes(s, {"energy": 1, "power": 1, "power_domain": ""})
	sim.legend_t_used[s] = true
	sim.pending_target = {
		"kind": "deploy_bomb",
		"options": [0, 1],
		"cid": String(sim.legend.get("id", "")),
		"side": s,
	}
	sim.log_line("传奇「%s」[T]：支付[1]和[A]，将一个「炸弹」装备指示物打出到一处战场。" % [
		String(sim.legend.get("name", "传奇"))], "good")
	sim.changed.emit()
	return true




static func _hand_has_type(sim: Variant, s: int, ty: String) -> bool:
	for hc in (sim.ps[s]["hand"] as Array):
		var cd: Dictionary = sim.cards.get(String(hc), {})
		if (cd.get("types", []) as Array).has(ty):
			return true
	return false




static func unit_t_block_reason(sim: Variant, uid: int, s: int = -1) -> String:
	var entries: Variant = sim.unit_skill_entries(uid, s)
	if entries.is_empty():
		return "该单位没有 [T] 主动技"
	for sk_v in entries:
		if sim.unit_skill_block_reason(uid, sk_v as Dictionary, s) == "":
			return ""
	return sim.unit_skill_block_reason(uid, entries[0] as Dictionary, s)




static func unit_skill_entries(sim: Variant, uid: int, s: int = -1) -> Array:
	var u: Variant = sim.unit_by_id(uid)
	if u.is_empty():
		return []
	var us = int(u["side"])
	var who = s if s >= 0 else us
	if us != who:
		return []
	var eff: Variant = sim.eff_of(String(u["cid"]))
	var out: Array = []
	if u.has("temp_unit_t"):
		var tsk: Dictionary = (u["temp_unit_t"] as Dictionary).duplicate(true)
		tsk["source_kind"] = "unit"
		out.append(tsk)
	elif eff.has("unit_skills"):
		for sk_v in (eff.get("unit_skills", []) as Array):
			var sk: Dictionary = (sk_v as Dictionary).duplicate(true)
			sk["source_kind"] = "unit"
			out.append(sk)
	elif not (eff.get("unit_t", {}) as Dictionary).is_empty():
		var sk0: Dictionary = (eff.get("unit_t", {}) as Dictionary).duplicate(true)
		sk0["source_kind"] = "unit"
		out.append(sk0)
	if bool(eff.get("copy_friendly_unit_t", false)):
		out.append_array(sim._copied_friendly_skills(uid, us, String(u["cid"])))
	# FAQ 28：被可疑的眼镜改写卡面的单位，其技能属于「本次复制实例」。
	# 标记出来，供使用/可用判定按 gear_uid + 世代记账，而不是按单位级 t_used。
	if u.has("copy_gear_uid"):
		for sk_c in out:
			if String((sk_c as Dictionary).get("source_kind", "")) != "unit":
				continue
			(sk_c as Dictionary)["copy_instance"] = true
			(sk_c as Dictionary)["copy_gear_uid"] = int(u.get("copy_gear_uid", -1))
			(sk_c as Dictionary)["copy_gen"] = int(u.get("copy_gen", 0))
	# 去重（同一来源同一技能只列一次）
	var seen = {}
	var uniq: Array = []
	for sk_v2 in out:
		var sk2: Dictionary = sk_v2
		var key = "%s|%s|%s|%s" % [String(sk2.get("source_kind", "")),
			String(sk2.get("source_cid", "")), String(sk2.get("op", "")),
			str(sk2.get("n", ""))]
		if seen.has(key):
			continue
		seen[key] = true
		uniq.append(sk2)
	return uniq




static func _copied_friendly_skills(sim: Variant, uid: int, us: int, _my_cid: String) -> Array:
	var out: Array = []
	for su in sim.units:
		if int(su["side"]) != us or int(su["uid"]) == uid:
			continue
		var seff: Dictionary = sim.eff_of(String(su["cid"]))
		if seff.has("unit_skills"):
			for sk_v in (seff.get("unit_skills", []) as Array):
				var sk: Dictionary = (sk_v as Dictionary).duplicate(true)
				if bool(sk.get("no_tap", false)):
					continue  # 只复制 [T] 技能
				sk["source_kind"] = "unit"
				sk["source_cid"] = String(su["cid"])
				sk["tap"] = true
				sk["reaction"] = bool(sk.get("reaction", seff.get("reaction", false)))
				sk["quick"] = bool(sk.get("quick", seff.get("quick", false)))
				sk["label"] = "（%s）%s" % [sim.card_name(String(su["cid"])),
					String(sk.get("label", "技能"))]
				out.append(sk)
		else:
			var ut: Dictionary = (seff.get("unit_t", {}) as Dictionary)
			if ut.is_empty() or bool(ut.get("no_tap", false)):
				continue
			var sk1: Dictionary = ut.duplicate(true)
			sk1["source_kind"] = "unit"
			sk1["source_cid"] = String(su["cid"])
			sk1["tap"] = true
			sk1["reaction"] = bool(seff.get("reaction", false))
			sk1["quick"] = bool(seff.get("quick", false))
			sk1["label"] = "（%s）%s" % [sim.card_name(String(su["cid"])), sim._gear_skill_label(ut)]
			out.append(sk1)
	for g_v in (sim.gear[us] as Array):
		var g: Dictionary = g_v
		var geff: Dictionary = sim.gear_eff_of(g)
		var gt: Dictionary = (geff.get("gear_t", {}) as Dictionary)
		if gt.is_empty():
			continue
		var skg: Dictionary = gt.duplicate(true)
		skg["source_kind"] = "gear"
		skg["reaction"] = bool(gt.get("reaction", geff.get("reaction", false)))
		skg["source_cid"] = String(g["cid"])
		skg["tap"] = true
		# 装备 [T] 的费用写在 gt.energy / gt.power；统一成 cost 供技能菜单/支付使用。
		var gcost = {}
		if int(gt.get("energy", 0)) > 0:
			gcost["energy"] = int(gt.get("energy", 0))
		if int(gt.get("power", 0)) > 0:
			gcost["power"] = int(gt.get("power", 0))
		skg["cost"] = gcost
		skg["label"] = "（装备·%s）%s" % [sim.card_name(String(g["cid"])), sim._gear_skill_label(gt)]
		out.append(skg)
	var ldef: Dictionary = sim.legend_def_for(us)
	if not ldef.is_empty():
		var lpick: Dictionary = {}
		if int(sim.unit_by_id(uid).get("empowered", 0)) > 0 and ldef.has("t_empowered"):
			lpick = (ldef.get("t_empowered", {}) as Dictionary)
		else:
			lpick = (ldef.get("t", {}) as Dictionary)
		if not lpick.is_empty():
			var lcost: Dictionary = (lpick.get("cost", {}) as Dictionary).duplicate(true)
			out.append({
				"source_kind": "legend",
				"source_cid": sim.legend_id_for(us),
				"label": "（传奇·%s）%s：发动 [T]" % [
					sim.legend_name_for(us), sim._cost_desc([lcost])],
				"cost": lcost,
				"ops": (lpick.get("ops", []) as Array).duplicate(true),
				"require": (lpick.get("require", {}) as Dictionary).duplicate(true),
				"tap": true,
				"reaction": bool(lpick.get("reaction", false)),
				"quick": bool(lpick.get("quick", false)),
			})
	return out




static func _gear_skill_label(sim: Variant, gt: Dictionary) -> String:
	var op = String(gt.get("op", ""))
	var nm = String({
		"gain_energy": "获得法力", "gain_power": "获得符能", "draw": "抽牌",
		"spawn_coin": "打出金币", "spawn_token": "打出衍生物",
		"ready_unit": "让一名单位活跃", "buff_unit": "给单位 +S",
		"debuff_unit": "让单位 -S", "stun_enemy": "眩晕敌方单位",
	}.get(op, op))
	var bits: Array = [nm]
	if int(gt.get("n", 0)) != 0:
		bits.append("×%d" % int(gt.get("n", 0)))
	return " ".join(bits)




static func unit_skill_block_reason(sim: Variant, uid: int, sk: Dictionary, s: int = -1) -> String:
	var u: Variant = sim.unit_by_id(uid)
	if u.is_empty():
		return "找不到该单位"
	var us = int(u["side"])
	var who: Variant = s if s >= 0 else sim.side
	if us != who:
		return "只能使用自己单位的 [T]"
	if sk.is_empty():
		return "该单位没有 [T] 主动技"
	if sim.phase != "MAIN" or sim.winner != -1:
		return "当前不是可使用主动技的时机"
	if not sim.pending_target.is_empty() or not sim.pending_discard.is_empty():
		return "有未结算的效果"
	# 自身 unit_t 的 [反应]/[迅捷] 写在效果表顶层；复制技能写在 skill 自身。
	var ueff: Variant = sim.eff_of(String(u["cid"]))
	var react = bool(sk.get("reaction", ueff.get("reaction", false)))
	var quick = bool(sk.get("quick", ueff.get("quick", false)))
	if us != sim.side and not react and not (quick and sim.duel_active):
		return "只能在你的回合或法术对决中使用"
	var no_tap = bool(sk.get("no_tap", false))
	if not no_tap and bool(u["exhausted"]):
		return "该单位已横置（下回合唤醒后才能使用）"
	# 「每回合一次」：普通技能按单位级 t_used；复制所得技能按技能实例
	# （gear_uid + 贴附世代）记账，卸下再贴附会刷新（FAQ 28）。
	if bool(sk.get("copy_instance", false)):
		var cg_b: Variant = sim._gear_by_uid(int(sk.get("copy_gear_uid", -1)))
		if not cg_b.is_empty() and not bool(sk.get("repeatable", false)) \
				and (cg_b.get("copy_skill_used", []) as Array).has(
					sim._unit_skill_use_key(sk)):
			return "该复制技能本回合已使用过 [T]"
	elif bool(u.get("t_used", false)) and not bool(sk.get("repeatable", false)):
		return "该单位本回合已使用过 [T]"
	if bool(sk.get("require_bf", false)) and sim.bf_of(int(u["col"]), int(u["row"])) == -1:
		return "该单位必须位于战场中才能使用此技能"
	if bool(sk.get("require_enemy_targeted", false)) and int(sim.enemy_targeted_this_turn[us]) <= 0:
		return "本回合尚未选择过敌方单位（技能条件未满足）"
	var need_ty = String(sk.get("require_hand_type", ""))
	if need_ty != "" and not sim._hand_has_type(us, need_ty):
		return "手牌中没有「%s」牌可作为费用" % need_ty
	# 复制技能的依赖（[已强化]）：按新来源（本单位）判定。
	if bool((sk.get("require", {}) as Dictionary).get("empowered", false)) \
			and int(u.get("empowered", 0)) <= 0:
		return "该单位未 [已强化]"
	if bool(sk.get("unempower_cost", false)) and int(u.get("empowered", 0)) <= 0:
		return "[解除强化] 费用不足（该单位未 [已强化]）"
	if int(sk.get("xp", 0)) > 0 and int(sim.xp[us]) < int(sk.get("xp", 0)):
		return "经验不足（需 %d）" % int(sk.get("xp", 0))
	if int(sk.get("recycle_trash", 0)) > (sim.ps[us]["trash"] as Array).size():
		return "废牌堆不足 %d 张" % int(sk.get("recycle_trash", 0))
	var ec_s: Dictionary = sk.get("extra_cost", {})
	if not ec_s.is_empty() and not sim.extra_cost_affordable(us, ec_s):
		return "额外费用不足（%s）" % sim.extra_cost_desc(ec_s)
	if not sim._cost_affordable(us, sim._unit_t_cost(u, sk), true):
		return "费用不足（%s）" % sim._cost_desc([sim._unit_t_cost(u, sk)])
	# 目标类 op 的快检
	var op = String(sk.get("op", ""))
	if op == "damage":
		var bf_only = bool(sk.get("require_target_bf", false))
		if sim._spell_targets(us, bf_only, 0, "any").is_empty():
			return "没有合法目标"
	elif op == "buff_s":
		if sim._spell_targets(us, false, 0, "any").is_empty():
			return "没有合法目标"
	elif op == "discard_gear_damage":
		if sim._spell_targets(us, bool(sk.get("require_target_bf", false)), 0, "any").is_empty():
			return "没有合法目标"
	elif op == "consume_gain_buff":
		if int(u.get("gain", 0)) <= 0:
			return "没有 [增益] 可消耗"
	elif op == "udyr_mode":
		if int(u.get("gain", 0)) <= 0:
			return "没有 [增益] 可消耗"
		if sim._udyr_modes_left(u).is_empty():
			return "本回合四种效果都已选过"
	elif op == "riven_exhaust_ready":
		var rv_any = false
		for rv_u in sim.units:
			if int(rv_u["side"]) == us and not bool(rv_u.get("exhausted", false)):
				rv_any = true
				break
		if not rv_any:
			return "没有可休眠的友方单位"
	elif op == "azir_swap":
		var az_ok = false
		for az_b in sim.units:
			if int(az_b["side"]) == us and int(az_b["uid"]) != uid \
					and sim.loc_of(az_b) != sim.loc_of(u):
				az_ok = true
				break
		if not az_ok:
			return "没有位于其他位置的友方单位"
	elif op == "gatekeeper_move":
		if sim._gatekeeper_targets(us, uid).is_empty():
			return "没有战力可压制的敌方战场（需为敌方控制且我战力 > 其总和）"
	elif op == "swap_with_shadow_clone":
		var sc_any = false
		for sc_b in sim._shadow_clones_of(us):
			if sim.loc_of(sc_b) != sim.loc_of(u):
				sc_any = true
				break
		if not sc_any:
			return "没有在不同位置的「影分身」可互换"
	elif op == "ekko_recall":
		# 艾克主动技以「弃置一张手牌」为费用：没有手牌时不可发动。
		if (sim.ps[us]["hand"] as Array).is_empty():
			return "手牌中没有可弃置的牌"
	return ""




static func _unit_skill_use_key(sim: Variant, sk: Dictionary) -> String:
	return sim.BATTLE_SKILLS._unit_skill_use_key(sim, sk)




static func _unit_t_cost(sim: Variant, u: Dictionary, ut: Dictionary) -> Dictionary:
	return sim.BATTLE_SKILLS._unit_t_cost(sim, u, ut)




static func activate_unit(sim: Variant, uid: int, s: int = -1, skill: Dictionary = {}) -> bool:
	if not sim.ui_reactions:
		return sim._activate_unit_impl(uid, s, skill)
	sim._fepr_enter(sim.FeprStage.CONFIRM)
	var ok: Variant = sim._activate_unit_impl(uid, s, skill)
	sim._fepr_exit()
	return ok




static func _activate_unit_impl(sim: Variant, uid: int, s: int = -1, skill: Dictionary = {}) -> bool:
	var u_init: Variant = sim.unit_by_id(uid)
	if u_init.is_empty():
		return false
	# 蜕变花园：此处的单位获得「[T]：获得 1 经验」（仅当该单位自身没有技能时）。
	if skill.is_empty() and sim.unit_skill_entries(uid, s).is_empty():
		var tb: Variant = sim.bf_of(int(u_init["col"]), int(u_init["row"]))
		if tb >= 0 and sim.bf_id(tb) == "unl-213-219" \
				and not bool(u_init.get("exhausted", false)) and not bool(u_init.get("t_used", false)):
			sim._exhaust_unit(u_init)
			u_init["t_used"] = true
			sim.gain_xp(int(u_init["side"]), 1)
			sim.log_line("%s 「%s」使用 [T]：获得 1 经验" % [
				sim.side_name(int(u_init["side"])), sim.card_name(String(u_init["cid"]))], "good")
			sim.changed.emit()
			return true
	# 多技能：先让玩家选一项（AI 由 auto_resolve_target 取第一个可用项）。
	if skill.is_empty():
		var entries: Variant = sim.unit_skill_entries(uid, s)
		if entries.is_empty():
			return false
		if entries.size() > 1:
			return sim._open_unit_skill_menu(uid, entries, int(u_init["side"]))
		skill = (entries[0] as Dictionary).duplicate(true)
	if sim.unit_skill_block_reason(uid, skill, s) != "":
		return false
	var u: Variant = sim.unit_by_id(uid)
	var us = int(u["side"])
	var cid = String(u["cid"])
	var ut: Dictionary = skill
	# FAQ 17 艾克主动技：费用含「弃置一张手牌」，人类必须真实选择弃哪张，
	# 不能交给 pay_extra_cost 自动 pop 最后一张。先挂弃牌待决，选完再付款/横置/入链。
	if String(ut.get("op", "")) == "ekko_recall" \
			and not bool(ut.get("_ekko_discarded", false)):
		if sim._human_controls(us):
			sim._open_ekko_discard_choice(uid, us, cid, ut)
			return true
		# AI / 无头：按 ai_discard_value 真实评估并弃最低价值的一张，不会卡住。
		sim._ekko_discard_lowest(us)
		ut["_ekko_discarded"] = true
	return sim._unit_skill_pay_and_fire(u, us, cid, ut)




static func _unit_skill_pay_and_fire(sim: Variant, u: Dictionary, us: int, cid: String,
		ut: Dictionary) -> bool:
	var uid = int(u.get("uid", -1))
	# 乌迪尔：费用是「消耗我的增益」（不是法力/横置）。付不起时这次发动取消。
	if String(ut.get("op", "")) == "udyr_mode":
		if int(u.get("gain", 0)) <= 0:
			return false
		u["gain"] = int(u["gain"]) - 1
		sim.log_line("  → 消耗「%s」的 1 个 [增益] 作为技能费用（剩余 %d）" % [
			sim.card_name(cid), int(u["gain"])], "gold")
	var ut_cost: Dictionary = sim._unit_t_cost(u, ut)
	# 复制装备技能的费用：经验 / 额外费用 / 回收废牌 / 解除强化。
	var need_xp = int(ut.get("xp", 0))
	if need_xp > 0:
		sim.xp[us] = int(sim.xp[us]) - need_xp
		sim.log_line("  → 消耗 %d 经验作为技能费用（剩余 %d）" % [need_xp, int(sim.xp[us])], "gold")
	if not sim._pay_cost(us, ut_cost, true):
		return false
	var ec_u: Dictionary = ut.get("extra_cost", {})
	if not ec_u.is_empty():
		sim.pay_extra_cost(us, ec_u, -1)
	var recycle_need_u = int(ut.get("recycle_trash", 0))
	if recycle_need_u > 0:
		for _rr in range(recycle_need_u):
			var trc: Variant = String((sim.ps[us]["trash"] as Array).pop_back())
			(sim.ps[us]["deck"] as Array).insert(0, trc)
		sim._on_cards_recycled(us, recycle_need_u)
		sim.log_line("  → 从废牌堆回收 %d 张作为技能费用" % recycle_need_u, "sys")
	if bool(ut.get("unempower_cost", false)):
		u["empowered"] = 0
		sim.log_line("  → 解除「%s」的强化作为技能费用" % sim.card_name(cid), "sys")
	sim._legend_ability_trigger(us, int(ut_cost.get("energy", 0)))
	# no_tap：发动时不横置自身（冰原饿狼等「支付[C]：让我变为活跃」）
	if not bool(ut.get("no_tap", false)):
		sim._exhaust_unit(u)
	if not bool(ut.get("repeatable", false)):
		var copy_gu_u = int(ut.get("copy_gear_uid", u.get("copy_gear_uid", -1)))
		var is_copy_skill = bool(ut.get("copy_instance", false)) \
			or (copy_gu_u >= 0 and String(ut.get("source_kind", "")) == "unit")
		if is_copy_skill:
			var cg_u: Variant = sim._gear_by_uid(copy_gu_u)
			if not cg_u.is_empty():
				var cused: Array = cg_u.get("copy_skill_used", [])
				cused.append(sim._unit_skill_use_key(ut))
				cg_u["copy_skill_used"] = cused
		else:
			u["t_used"] = true
	sim.log_line("%s 「%s」使用 [T]%s" % [sim.side_name(us), sim.card_name(cid),
		"：支付 " + sim._cost_desc([ut_cost]) if not ut_cost.is_empty() else ""], "good")
	# 维护者口径（2026-11-15）：技能也要开链问对手是否响应 → 效果入链延后结算。
	# 费用与横置在发动时已支付，被无效化不退还（与官方口径一致）。
	if sim._push_skill_chain(us, cid, ut, uid, int(u["col"]), int(u["row"])):
		sim.changed.emit()
		return true
	# 链忙等异常 → 退回即时结算（防御路径，与旧行为一致）
	sim._exec_unit_skill_op(us, cid, ut, uid, int(u["col"]), int(u["row"]))
	sim.changed.emit()
	return true




static func _open_ekko_discard_choice(sim: Variant, uid: int, us: int, cid: String, ut: Dictionary) -> void:
	sim.BATTLE_SKILLS._open_ekko_discard_choice(sim, uid, us, cid, ut)




static func _ekko_recall_pay(sim: Variant, s: int, uid: int, skill: Dictionary, hi: int) -> bool:
	var u: Variant = sim.unit_by_id(uid)
	if u.is_empty() or int(u["side"]) != s:
		sim.log_line("  「艾克」：所选单位已离场 → 技能不结算", "sys")
		sim.clear_manual_recycle(s)
		return false
	# 选择期间状态可能变化（横置 / 费用 / 复制技能记账）：按统一的可用性口径复核。
	var reason: Variant = sim.unit_skill_block_reason(uid, skill, s)
	if reason != "":
		sim.log_line("  「艾克」：当前已不满足发动条件（%s） → 技能不结算" % reason, "sys")
		sim.clear_manual_recycle(s)
		return false
	var hand: Array = sim.ps[s]["hand"]
	if hi < 0 or hi >= hand.size():
		sim.log_line("  「艾克」：所选手牌已不在手中 → 技能不结算", "sys")
		sim.clear_manual_recycle(s)
		return false
	var ut: Dictionary = skill.duplicate(true)
	var dropped = String(hand[hi])
	hand.remove_at(hi)
	sim._trash_add(s, dropped)
	sim.discarded_this_turn[s] = int(sim.discarded_this_turn[s]) + 1
	sim.log_line("  → 弃置「%s」作为技能费用" % sim.card_name(dropped), "gold")
	ut["_ekko_discarded"] = true
	return sim._unit_skill_pay_and_fire(u, s, String(u["cid"]), ut)




static func _ekko_discard_lowest(sim: Variant, s: int) -> String:
	return sim.BATTLE_SKILLS._ekko_discard_lowest(sim, s)




static func _open_unit_skill_menu(sim: Variant, uid: int, entries: Array, s: int) -> bool:
	var u: Variant = sim.unit_by_id(uid)
	if u.is_empty():
		return false
	var opts: Array = []
	var acts: Array = []
	var dis: Array = []
	for sk_v in entries:
		var sk: Dictionary = sk_v
		var reason: Variant = sim.unit_skill_block_reason(uid, sk, s)
		var nm = String(sk.get("label", ""))
		if nm == "":
			nm = sim._gear_skill_label(sk)
		opts.append(nm if reason == "" else "%s（%s）" % [nm, reason])
		acts.append({"type": "unit_skill", "uid": uid,
			"skill": sk.duplicate(true),
			"cost": sim._unit_t_cost(u, sk).duplicate(true)})
		dis.append(reason != "")
	sim.pending_target = {"side": s, "kind": "choice", "cid": String(u["cid"]),
		"src_uid": uid, "options": opts, "option_actions": acts,
		"option_disabled": dis,
		"title": "%s · 选择技能" % sim.card_name(String(u["cid"])),
		"description": "选择一项发动；标注原因的选项当前不可用。"}
	sim.log_line("  「%s」：选择要发动的技能（%d 项）" % [
		sim.card_name(String(u["cid"])), entries.size()], "sys")
	return true




static func _udyr_modes_left(sim: Variant, u: Dictionary) -> Array:
	return sim.BATTLE_SKILLS._udyr_modes_left(sim, u)




static func _exec_unit_skill_op(sim: Variant, us: int, cid: String, ut: Dictionary, uid: int,
		src_col: int, src_row: int) -> void:
	sim.BATTLE_SKILLS._exec_unit_skill_op(sim, us, cid, ut, uid, src_col, src_row)




static func _ekko_recall_replay(sim: Variant, us: int, cid: String, owner: int) -> bool:
	return sim.BATTLE_SKILLS._ekko_recall_replay(sim, us, cid, owner)




static func _ready_object_candidates(sim: Variant, s: int, exclude_uid: int = -1,
		include_legend: bool = true) -> Array:
	var out: Array = []
	for u in sim.units:
		if int(u["side"]) == s and bool(u.get("exhausted", false)) \
				and int(u["uid"]) != exclude_uid:
			out.append({"kind": "unit", "uid": int(u["uid"]),
				"label": "单位「%s」%d[S]" % [sim.card_name(String(u["cid"])), sim._eff_might(u)],
				"value": 10.0 + float(sim._eff_might(u))})
	for g in (sim.gear[s] as Array):
		if bool((g as Dictionary).get("exhausted", false)):
			out.append({"kind": "gear", "uid": int((g as Dictionary)["uid"]),
				"label": "装备「%s」" % sim.card_name(String((g as Dictionary)["cid"])),
				"value": 6.0})
	var field: Array = sim.ps[s]["rune_field"]
	for i in range(field.size()):
		if bool((field[i] as Dictionary).get("exhausted", false)):
			out.append({"kind": "rune", "idx": i,
				"label": "符文「%s」" % String((field[i] as Dictionary).get("name", "符文")),
				"value": 3.0})
	# 加速之门只列「单位、装备或符文」，不包含传奇；杰斯的「物体」才含传奇。
	if include_legend and s >= 0 and s < 2 and not bool(sim.legend_ready[s]):
		out.append({"kind": "legend", "label": "传奇「%s」" % sim.legend_name_for(s),
			"value": 8.0})
	return out




static func _ready_object_apply(sim: Variant, s: int, cand: Dictionary) -> bool:
	match String(cand.get("kind", "")):
		"unit":
			var u: Variant = sim.unit_by_id(int(cand.get("uid", -1)))
			if u.is_empty() or int(u["side"]) != s:
				return false
			var was_ex = bool(u.get("exhausted", false))
			u["exhausted"] = false
			if was_ex:
				sim._on_unit_ready(u)
			sim.log_line("  「%s」变为活跃" % sim.card_name(String(u["cid"])), "good")
			return true
		"gear":
			var g: Variant = sim._gear_by_uid(int(cand.get("uid", -1)))
			if g.is_empty() or int(g["side"]) != s:
				return false
			g["exhausted"] = false
			sim.log_line("  「%s」变为活跃" % sim.card_name(String(g["cid"])), "good")
			return true
		"rune":
			var idx = int(cand.get("idx", -1))
			var field: Array = sim.ps[s]["rune_field"]
			if idx < 0 or idx >= field.size():
				return false
			var rr: Dictionary = field[idx]
			rr["exhausted"] = false
			sim.sync_rune_counters(s)
			sim.log_line("  「%s」符文变为活跃" % String(rr.get("name", "符文")), "good")
			return true
		"legend":
			sim.legend_ready[s] = true
			sim.log_line("  传奇「%s」变为活跃" % sim.legend_name_for(s), "good")
			return true
	return false




static func begin_ready_object_pick(sim: Variant, s: int, left: int, title: String,
		exclude_uid: int = -1, include_legend: bool = true) -> bool:
	if left <= 0:
		return false
	var cands: Variant = sim._ready_object_candidates(s, exclude_uid, include_legend)
	if cands.is_empty():
		return false
	var opts: Array = []
	var acts: Array = []
	for cand_v in cands:
		var cand: Dictionary = cand_v
		opts.append(String(cand.get("label", "物体")))
		var act = {"type": "ready_object", "side": s, "kind": String(cand.get("kind", "")),
			"left": left - 1, "exclude_uid": exclude_uid, "title": title,
			"include_legend": include_legend}
		if cand.has("uid"):
			act["uid"] = int(cand["uid"])
		if cand.has("idx"):
			act["idx"] = int(cand["idx"])
		acts.append(act)
	opts.append("完成选择（不再唤醒）")
	acts.append({"type": "skip"})
	sim.pending_target = {"side": s, "kind": "choice", "cid": "",
		"options": opts, "option_actions": acts,
		"title": title,
		"description": "选择最多 %d 个休眠物体，让它们变为活跃。" % left}
	sim.log_line("  → 选择要把哪个休眠物体变为活跃（还能选 %d 个）" % left, "sys")
	return true




static func _auto_ready_best(sim: Variant, s: int, cands: Array, n: int, exclude_uid: int = -1) -> int:
	var pool: Array = cands.duplicate()
	pool.sort_custom(func(a, b): return float(a.get("value", 0.0)) > float(b.get("value", 0.0)))
	var done = 0
	for cand_v in pool:
		if done >= n:
			break
		var cand: Dictionary = cand_v
		if String(cand.get("kind", "")) == "unit" and int(cand.get("uid", -1)) == exclude_uid:
			continue
		if sim._ready_object_apply(s, cand):
			done += 1
	return done




static func _exec_copied_gear_skill(sim: Variant, us: int, cid: String, uid: int, gt: Dictionary) -> void:
	sim.BATTLE_SKILLS._exec_copied_gear_skill(sim, us, cid, uid, gt)




static func _legend_ops_resource_only(sim: Variant, ops: Array) -> bool:
	if ops.is_empty():
		return false
	for op_v in ops:
		if String((op_v as Dictionary).get("op", "")) != "resource":
			return false
	return true




static func _push_legend_ops_chain(sim: Variant, s: int, ops: Array, ctx: Dictionary = {}) -> bool:
	if not sim._use_trigger_chain() or ops.is_empty():
		return false
	sim._place_trigger_items([{
		"owner": s, "cid": sim.legend_id_for(s),
		"kind": "legend_ops",
		"payload": {"ops": ops.duplicate(true), "ctx": ctx.duplicate(true)},
	}])
	return true




static func _begin_equip_chain(sim: Variant, s: int, gear_cid: String, host_uid: int, gu: int,
		from_flexible: bool = false, cost_paid: bool = false) -> void:
	var new_seq: Variant = sim._chain_seq
	sim.spell_chain.append({
		"side": s, "cid": gear_cid, "timing": "skill",
		"seq": new_seq, "confirmed": true, "resolving": false,
		"via": "equip_ability", "echo": false, "paid_energy": 0,
		"trashed": false, "energy": 0, "power": 0,
		"counter": false, "counter_target_seq": -1,
		"target_uid": host_uid, "gear_uid": gu,
		"from_flexible": from_flexible, "cost_paid": cost_paid,
	})
	sim._chain_seq += 1
	var host: Variant = sim.unit_by_id(host_uid)
	sim.log_line("%s %s「%s」进入结算链（宿主「%s」· 链深 %d）" % [
		sim.side_name(s), "[灵便]" if from_flexible else "[装配]", sim.card_name(gear_cid),
		sim.unit_name(host) if not host.is_empty() else "?",
		sim.spell_chain.size()], "sys")
	var before: Variant = sim.spell_chain.size()
	# 「把友方单位选为目标」的传奇触发（刀锋舞者等）：后入链 → 先结算。
	sim.legend_trigger("target_friendly", s, {"uid": host_uid, "cid": gear_cid})
	# 没有产生任何触发项 → 由装备项自己开始对决流程（控制者先让过，对手获响应窗）。
	if sim.spell_chain.size() == before:
		sim.pass_count = 0
		sim.grant_priority(s)
		sim._advance_cycle()
	else:
		sim.pass_count = 0




static func _push_legend_copy_chain(sim: Variant, s: int, bf: int, uid: int) -> bool:
	if not sim.ui_reactions:
		return false
	if not sim.pending_target.is_empty() or not sim.pending_peek.is_empty() 			or not sim.pending_discard.is_empty() or not sim.pending_repeat_exec.is_empty() 			or not sim.pending_counter.is_empty() or sim._chain_busy:
		return false
	sim.spell_chain.append({
		"side": s, "cid": String(sim.legend.get("id", "")), "timing": "skill",
		"seq": sim._chain_seq, "confirmed": true, "resolving": false,
		"via": "legend", "echo": false, "paid_energy": 0, "trashed": false,
		"energy": 0, "power": 0,
		"counter": false, "counter_target_seq": -1,
		"trigger": true, "trigger_kind": "legend_copy_mirror",
		"payload": {"bf": bf, "uid": uid},
	})
	sim._chain_seq += 1
	sim._chain_tick()
	return true


