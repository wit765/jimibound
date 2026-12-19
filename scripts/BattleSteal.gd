extends RefCounted
## BattleSteal（从 BattleTriggers.gd 拆分，2026-12-11）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态。

static func _steal_spell_target_scope(sim: Variant, s: int, orig: Dictionary) -> Dictionary:
	var sp: Dictionary = sim.spell_of(String(orig.get("cid", "")))
	for op_v in (sp.get("ops", []) as Array):
		var od: Dictionary = op_v
		var on = String(od.get("op", ""))
		if on in ["damage", "debuff_s", "stun_s", "bounce", "move_base", "steal"]:
			return {"bf_only": bool(od.get("bf_only", false)),
				"max_might": int(od.get("max_might", 0)), "scope": "enemy"}
		if on in ["buff_s", "buff_unit_s", "buff_s_per_enemy"]:
			return {"bf_only": bool(od.get("bf_only", false)),
				"max_might": int(od.get("max_might", 0)), "scope": "own"}
	return {}


## 新控制者可重新选择的合法目标（FAQ 25：任意数量；未重选的选择须仍合法）。




static func _steal_spell_retarget_candidates(sim: Variant, s: int, orig: Dictionary) -> Array:
	var sc: Variant = sim._steal_spell_target_scope(s, orig)
	if sc.is_empty():
		return []
	var out: Array = []
	for u in sim._spell_targets(s, bool(sc["bf_only"]), int(sc["max_might"]),
			String(sc["scope"])):
		out.append(int((u as Dictionary)["uid"]))
	return out


## 把重选结果写回链项：单目标 op 直接换 target_uid；多段则用新目标替换 chosen。




static func _apply_stolen_retarget(sim: Variant, orig: Dictionary, uid: int) -> void:
	orig["target_uid"] = uid
	orig["prechain_target"] = uid
	var pk = String(orig.get("prechain_kind", ""))
	if pk == "":
		var sp: Dictionary = sim.spell_of(String(orig.get("cid", "")))
		var spec: Variant = sim._prechain_spec_for_ops(sp.get("ops", []) as Array,
			String(orig.get("cid", "")))
		if not spec.is_empty():
			orig["prechain_kind"] = String(spec.get("kind", ""))
			orig["prechain_extra"] = (spec.get("extra", {}) as Dictionary).duplicate(true)
			pk = String(orig.get("prechain_kind", ""))
	if pk in ["spell_damage_multi", "rad_damage_multi"]:
		var pe: Dictionary = (orig.get("prechain_extra", {}) as Dictionary).duplicate(true)
		pe["chosen"] = [uid]
		orig["prechain_extra"] = pe
		orig["target_uid"] = uid


## 多段法术的重选候选：按卡面 scope 判定（不沿用 `_multi_damage_candidates`
## 强制敌方的旧口径，否则夺权后原目标会因「变成自己人」被误判为不合法）。




static func _steal_retarget_multi_candidates(sim: Variant, s: int, pk: String, cid: String,
		extra: Dictionary) -> Array:
	var out: Array = []
	var n = int(extra.get("n", 0))
	var scope = String(extra.get("scope", "any"))
	var bf_only = bool(extra.get("bf_only", false))
	var bf_first = bool(extra.get("bf_only_first", false))
	for u in sim.units:
		var su = int(u["side"])
		if scope == "enemy" and su == s:
			continue
		if scope == "own" and su != s:
			continue
		if su != s and sim._untargetable_by_enemy(u):
			continue
		var bf: Variant = sim.bf_of(int(u["col"]), int(u["row"]))
		if bf_only and not bf_first and bf == -1:
			continue
		if bool(extra.get("base_only", false)) and bf != -1:
			continue
		if int(u["uid"]) == int(extra.get("exclude_uid", -1)):
			continue
		var dom = String(extra.get("domain", ""))
		if dom != "" \
				and not (((u.get("card", {}) as Dictionary).get("domains", [])) as Array).has(dom):
			continue
		var ignore_sh = pk == "spell_damage_multi" or bool(sim._unit_at_world_shell(u))
		if su != s and not ignore_sh and not sim.shield_ok(s, u):
			continue
		out.append(int(u["uid"]))
	out.sort_custom(func(a, b):
		var ua: Variant = sim.unit_by_id(int(a))
		var ub: Variant = sim.unit_by_id(int(b))
		if ua.is_empty() or ub.is_empty():
			return false
		var a_kill = int(ua.get("damage", 0)) + n >= sim._eff_might(ua)
		var b_kill = int(ub.get("damage", 0)) + n >= sim._eff_might(ub)
		if a_kill != b_kill:
			return a_kill
		if a_kill:
			return sim._eff_might(ua) < sim._eff_might(ub)
		return sim._eff_might(ua) > sim._eff_might(ub))
	return out


## FAQ 25：把被夺取法术的上链前选择拆成可逐槽重选的 plan。
## 返回空数组 = 该法术没有需要重选的上链前选择（模式/二段目标在结算时由新控制者选）。




static func _steal_retarget_plan_groups(sim: Variant, s: int, orig: Dictionary) -> Array:
	var cid = String(orig.get("cid", ""))
	var pk = String(orig.get("prechain_kind", ""))
	var extra: Dictionary = (orig.get("prechain_extra", {}) as Dictionary).duplicate(true)
	if pk == "":
		var spec: Variant = sim._prechain_spec_for_ops(sim.spell_of(cid).get("ops", []) as Array, cid)
		if spec.is_empty():
			return []
		pk = String(spec.get("kind", ""))
		extra = (spec.get("extra", {}) as Dictionary).duplicate(true)
		orig["prechain_kind"] = pk
		orig["prechain_extra"] = extra.duplicate(true)
	# 原施放根本没有做出上链前选择（target_uid 与 chosen/skipped 都为空）→ 无需重选。
	var had_choice: bool = int(orig.get("target_uid", -1)) >= 0 \
		or int(orig.get("target_gear_uid", -1)) >= 0 \
		or not (extra.get("chosen", []) as Array).is_empty() \
		or not (extra.get("skipped", []) as Array).is_empty()
	if not had_choice:
		return []
	var spell_label: Variant = sim.card_name(cid)
	# 多段伤害：按「第 k 发」替换目标，保持段数不变（修掉旧实现把多段缩成 1 段）。
	if pk in ["spell_damage_multi", "rad_damage_multi"]:
		var chosen: Array = (extra.get("chosen", []) as Array).duplicate()
		if chosen.is_empty() and int(orig.get("target_uid", -1)) >= 0:
			chosen = [int(orig.get("target_uid", -1))]
		var mcands: Variant = sim._steal_retarget_multi_candidates(s, pk, cid, extra)
		return [{"kind": pk, "label": "「%s」伤害目标" % spell_label,
			"spell_cid": cid, "multi": true, "loc": -2, "current": chosen,
			"candidates": mcands, "extra": extra.duplicate(true),
			"max": int(extra.get("shots", maxi(1, chosen.size())))}]
	# 远古巨龙等「每个位置最多一名」：一个位置一个槽，-1 = 该位置不选。
	if pk == "each_location_damage":
		var groups: Array = []
		var by_loc: Dictionary = {}
		for c_v in (extra.get("chosen", []) as Array):
			var c_d: Dictionary = c_v
			by_loc[int(c_d.get("loc", -2))] = int(c_d.get("uid", -1))
		var tu0 = int(orig.get("target_uid", -1))
		if by_loc.is_empty() and tu0 >= 0:
			var tu: Variant = sim.unit_by_id(tu0)
			if not tu.is_empty():
				by_loc[sim.bf_of(int(tu["col"]), int(tu["row"]))] = tu0
		for loc_v in [-1, 0, 1]:
			var loc = int(loc_v)
			var probe2: Dictionary = extra.duplicate(true)
			probe2["side"] = s
			probe2["kind"] = pk
			probe2["cid"] = cid
			probe2["chosen"] = []
			var skip_probe: Array = []
			for l2 in [-1, 0, 1]:
				if int(l2) != loc:
					skip_probe.append(int(l2))
			probe2["skipped"] = skip_probe
			var lcands: Array = []
			var saved2: Dictionary = sim.pending_target
			sim.pending_target = probe2
			for lu in sim.pending_target_candidates(s):
				lcands.append(int((lu as Dictionary).get("uid", -1)))
			sim.pending_target = saved2
			lcands.append(-1)
			var cur = int(by_loc.get(loc, -1))
			if lcands.size() <= 1 and cur < 0:
				continue
			groups.append({"kind": pk, "spell_cid": cid,
				"label": "「%s」%s" % [spell_label, "基地" if loc < 0 else sim.bf_label(loc)],
				"multi": false, "loc": loc, "current": cur,
				"candidates": lcands, "extra": extra.duplicate(true),
				"optional": true, "max": 1})
		return groups
	# 法术指向装备：候选是双方装备 uid。
	if pk == "gear_target":
		var cur_g = int(orig.get("target_gear_uid", -1))
		if cur_g < 0:
			cur_g = int(extra.get("gear_uid", -1))
		var gcands: Array = []
		for g_v in sim._all_gears_for_scope(s, String(extra.get("gear_scope", "any"))):
			gcands.append(int((g_v as Dictionary).get("uid", -1)))
		return [{"kind": pk, "spell_cid": cid,
			"label": "「%s」装备目标" % spell_label,
			"multi": false, "loc": -2, "current": cur_g,
			"candidates": gcands, "extra": extra.duplicate(true), "max": 1}]
	# 单目标类：用与预选同口径的 probe 枚举（保留原卡 scope/bf_only/max_might/domain）。
	var probe3: Dictionary = extra.duplicate(true)
	probe3["side"] = s
	probe3["kind"] = pk
	probe3["cid"] = cid
	probe3.erase("chosen")
	probe3.erase("skipped")
	var ucands: Array = []
	var saved3: Dictionary = sim.pending_target
	sim.pending_target = probe3
	for uu in sim.pending_target_candidates(s):
		ucands.append(int((uu as Dictionary).get("uid", -1)))
	sim.pending_target = saved3
	var cur_u = int(orig.get("target_uid", -1))
	if cur_u < 0:
		cur_u = int(extra.get("target_uid", -1))
	return [{"kind": pk, "spell_cid": cid,
		"label": "「%s」目标" % spell_label,
		"multi": false, "loc": -2, "current": cur_u,
		"candidates": ucands, "extra": extra.duplicate(true), "max": 1}]


## 多段槽位合法性：k 位置改成 uid 后是否满足 exclude_prev / same_loc / bf_only 等。




static func _steal_retarget_multi_slot_ok(sim: Variant, s: int, g: Dictionary, k: int, uid: int) -> bool:
	if not (g.get("candidates", []) as Array).has(uid):
		return false
	var u: Variant = sim.unit_by_id(uid)
	if u.is_empty():
		return false
	var positions: Array = g.get("current", [])
	var extra: Dictionary = g.get("extra", {})
	var on_bf: Variant = sim.bf_of(int(u["col"]), int(u["row"])) != -1
	if bool(extra.get("exclude_prev", false)):
		for j in range(positions.size()):
			if j != k and int(positions[j]) == uid:
				return false
	if bool(extra.get("same_loc", false)):
		for j in range(positions.size()):
			if j == k:
				continue
			var uj: Variant = sim.unit_by_id(int(positions[j]))
			if not uj.is_empty() and sim.loc_of(uj) != sim.loc_of(u):
				return false
	var bf_only = bool(extra.get("bf_only", false))
	var first_only_bf = bool(extra.get("bf_only_first", false))
	if bf_only and (k == 0 or not first_only_bf) and not on_bf:
		return false
	if k == 0 and first_only_bf and not on_bf:
		return false
	if bool(extra.get("base_only", false)) and on_bf:
		return false
	if uid == int(extra.get("exclude_uid", -1)):
		return false
	var mk_scope = String(extra.get("scope", "any"))
	if mk_scope == "enemy" and int(u["side"]) == s:
		return false
	if mk_scope == "own" and int(u["side"]) != s:
		return false
	if int(u["side"]) != s and sim._untargetable_by_enemy(u):
		return false
	return true


## 重算某槽当前合法候选（重选期间目标可能离场 / 获得不可指定）。




static func _steal_retarget_live_candidates(sim: Variant, s: int, g: Dictionary) -> Array:
	var cid = String(g.get("spell_cid", ""))
	var pk = String(g.get("kind", ""))
	var extra: Dictionary = (g.get("extra", {}) as Dictionary).duplicate(true)
	var out: Array = []
	if pk == "gear_target":
		for gv in sim._all_gears_for_scope(s, String(extra.get("gear_scope", "any"))):
			out.append(int((gv as Dictionary).get("uid", -1)))
		return out
	var probe: Dictionary = extra.duplicate(true)
	probe["side"] = s
	probe["kind"] = pk
	probe["cid"] = cid
	var saved: Dictionary = sim.pending_target
	if pk == "each_location_damage":
		var loc = int(g.get("loc", -2))
		probe["chosen"] = []
		var skipped: Array = []
		for l2 in [-1, 0, 1]:
			if int(l2) != loc:
				skipped.append(int(l2))
		probe["skipped"] = skipped
		sim.pending_target = probe
		for u in sim.pending_target_candidates(s):
			out.append(int((u as Dictionary).get("uid", -1)))
		sim.pending_target = saved
		out.append(-1)
		return out
	probe["chosen"] = []
	probe.erase("skipped")
	if pk in ["spell_damage_multi", "rad_damage_multi"]:
		return sim._steal_retarget_multi_candidates(s, pk, cid, extra)
	sim.pending_target = probe
	for u3 in sim.pending_target_candidates(s):
		out.append(int((u3 as Dictionary).get("uid", -1)))
	sim.pending_target = saved
	return out


## 该槽当前值是否仍合法（未重选的选择仍须合法）。




static func _steal_retarget_group_invalid(sim: Variant, s: int, g: Dictionary) -> bool:
	var cands: Variant = sim._steal_retarget_live_candidates(s, g)
	if bool(g.get("multi", false)):
		var positions: Array = g.get("current", [])
		if positions.is_empty():
			return true
		for k in range(positions.size()):
			var trial: Dictionary = g.duplicate(true)
			trial["candidates"] = cands
			if not sim._steal_retarget_multi_slot_ok(s, trial, k, int(positions[k])):
				return true
		return false
	var cur = int(g.get("current", -1))
	if cur < 0:
		return not bool(g.get("optional", false))
	return not cands.has(cur)






static func _steal_retarget_done_ok(sim: Variant, s: int, pt: Dictionary) -> bool:
	for g_v in (pt.get("groups", []) as Array):
		if sim._steal_retarget_group_invalid(s, g_v as Dictionary):
			return false
	return true


## 完成重选：把 plan 写回链项（不改结算链顺序）。




static func _apply_steal_retarget_plan(sim: Variant, orig: Dictionary, pt: Dictionary) -> void:
	var cid = String(orig.get("cid", ""))
	var pk = String(orig.get("prechain_kind", ""))
	if pk == "":
		var spec: Variant = sim._prechain_spec_for_ops(sim.spell_of(cid).get("ops", []) as Array, cid)
		if not spec.is_empty():
			pk = String(spec.get("kind", ""))
			orig["prechain_kind"] = pk
			orig["prechain_extra"] = (spec.get("extra", {}) as Dictionary).duplicate(true)
	var extra: Dictionary = (orig.get("prechain_extra", {}) as Dictionary).duplicate(true)
	var groups: Array = pt.get("groups", [])
	match pk:
		"each_location_damage":
			var chosen: Array = []
			var skipped: Array = []
			var first = -1
			for g_v in groups:
				var g: Dictionary = g_v
				var uid = int(g.get("current", -1))
				var loc = int(g.get("loc", -2))
				if uid >= 0:
					chosen.append({"uid": uid, "loc": loc})
					if first < 0:
						first = uid
				else:
					skipped.append(loc)
			extra["chosen"] = chosen
			extra["skipped"] = skipped
			orig["target_uid"] = first
		"spell_damage_multi", "rad_damage_multi":
			var positions: Array = []
			if not groups.is_empty():
				positions = ((groups[0] as Dictionary).get("current", []) as Array).duplicate()
			var clean: Array = []
			for p_v in positions:
				if int(p_v) >= 0:
					clean.append(int(p_v))
			extra["chosen"] = clean.duplicate()
			var first_m = -1
			if not clean.is_empty():
				first_m = int(clean[clean.size() - 1]) if pk == "spell_damage_multi" \
					else int(clean[0])
			orig["target_uid"] = first_m
			orig["prechain_target"] = first_m
		"gear_target":
			var gu = -1
			if not groups.is_empty():
				gu = int((groups[0] as Dictionary).get("current", -1))
			extra["gear_uid"] = gu
			orig["target_gear_uid"] = gu
			orig["target_uid"] = -1
		_:
			var u0 = -1
			if not groups.is_empty():
				u0 = int((groups[0] as Dictionary).get("current", -1))
			orig["target_uid"] = u0
			orig["prechain_target"] = u0
	orig["prechain_extra"] = extra
	orig["prechain_kind"] = pk






static func _steal_retarget_uid_label(sim: Variant, s: int, g: Dictionary, uid: int) -> String:
	if int(uid) < 0:
		return "不选"
	if String(g.get("kind", "")) == "gear_target":
		var gd: Variant = sim.gear_by_uid(int(uid))
		if not gd.is_empty():
			return "「%s」" % sim.card_name(String(gd.get("cid", "")))
		return "装备 #%d" % int(uid)
	var u: Variant = sim.unit_by_id(int(uid))
	if u.is_empty():
		return "#%d（已离场）" % int(uid)
	return "「%s」%s" % [sim.unit_name(u),
		"（你）" if int(u.get("side", -1)) == s else "（对手）"]






static func _steal_retarget_plan_options(sim: Variant, s: int, pt: Dictionary) -> Array:
	var out: Array = [{"type": "option", "i": 0,
		"label": "完成重选（保持其余原有选择）"}]
	var groups: Array = pt.get("groups", [])
	for gi in range(groups.size()):
		var g: Dictionary = groups[gi]
		var base = String(g.get("label", "目标"))
		var lcands: Variant = sim._steal_retarget_live_candidates(s, g)
		if bool(g.get("multi", false)):
			var positions: Array = g.get("current", [])
			for k in range(positions.size()):
				for cv in lcands:
					var cuid = int(cv)
					if cuid == int(positions[k]):
						continue
					out.append({"type": "option", "i": out.size(),
						"group": gi, "uid": cuid, "pos": k,
						"label": "%s：第 %d 发 → %s" % [base, k + 1,
							sim._steal_retarget_uid_label(s, g, cuid)]})
		else:
			for cv in lcands:
				var cuid2 = int(cv)
				if cuid2 == int(g.get("current", -2)):
					continue
				out.append({"type": "option", "i": out.size(),
					"group": gi, "uid": cuid2, "pos": -1,
					"label": "%s → %s" % [base,
						sim._steal_retarget_uid_label(s, g, cuid2)]})
	return out


## 逐个槽修改 / 完成。非法目标或「保留的旧目标已不合法」都拒绝，待决保持打开。




static func _resolve_steal_retarget_plan(sim: Variant, s: int, idx: int) -> bool:
	if sim.pending_target.is_empty() \
			or String(sim.pending_target.get("kind", "")) != "steal_retarget_plan":
		return false
	var pt: Dictionary = sim.pending_target
	var opts: Array = sim._steal_retarget_plan_options(s, pt)
	if idx < 0 or idx >= opts.size():
		return false
	if idx == 0:
		if not sim._steal_retarget_done_ok(s, pt):
			sim.log_line("  「灵魂折镜」：仍有未重选的选择已不合法 → 必须重选，不能直接完成", "sys")
			sim.changed.emit()
			return false
		var oi: Variant = sim._chain_index_of_seq(int(pt.get("orig_seq", -1)))
		if oi >= 0:
			sim._apply_steal_retarget_plan(sim.spell_chain[oi], pt)
			sim.log_line("  「灵魂折镜」：完成对「%s」的重选" % [
				sim.card_name(String(pt.get("spell_cid", "")))], "gold")
		else:
			sim.log_line("  「灵魂折镜」：被夺取的法术已不在链上 → 重选落空", "sys")
		sim.pending_target = {}
		var resume: Dictionary = (pt.get("resume_counter_item", {}) as Dictionary).duplicate(true)
		if not resume.is_empty():
			sim._after_resolution(resume)
		sim.changed.emit()
		return true
	var opt: Dictionary = opts[idx]
	var gi = int(opt.get("group", -1))
	var groups: Array = pt.get("groups", [])
	if gi < 0 or gi >= groups.size():
		return false
	var g: Dictionary = groups[gi]
	var uid = int(opt.get("uid", -1))
	var lcands2: Variant = sim._steal_retarget_live_candidates(s, g)
	if bool(g.get("multi", false)):
		var k = int(opt.get("pos", -1))
		var positions: Array = g.get("current", [])
		if k < 0 or k >= positions.size():
			return false
		var trial: Dictionary = g.duplicate(true)
		var tp: Array = positions.duplicate()
		tp[k] = uid
		trial["current"] = tp
		trial["candidates"] = lcands2
		if not sim._steal_retarget_multi_slot_ok(s, trial, k, uid):
			sim.log_line("  「灵魂折镜」：该目标不满足这条法术的选择限制 → 重选无效", "sys")
			sim.changed.emit()
			return false
		g["current"] = tp
	elif lcands2.has(uid):
		g["current"] = uid
	else:
		sim.log_line("  「灵魂折镜」：目标不合法 → 重选无效", "sys")
		sim.changed.emit()
		return false
	groups[gi] = g
	pt["groups"] = groups
	sim.pending_target = pt
	sim.log_line("  「灵魂折镜」：%s → %s" % [String(g.get("label", "目标")),
		sim._steal_retarget_uid_label(s, g, uid)], "gold")
	sim.changed.emit()
	return true


## 灵魂折镜支付 [A] 后：控制权转给 s，并按 FAQ 25 提供完整重选（可不重选）。
## 人类/策略挂 steal_retarget_plan 待决；AI/无头直接选最优新目标。




static func _take_stolen_spell_control(sim: Variant, s: int, ccid: String, orig: Dictionary,
		item: Dictionary, confirm_side: int, caster: int) -> void:
	var orig_cid = String(orig.get("cid", ""))
	orig["side"] = s
	# 所有权不随控制权变更：结算后仍回到原施法者的牌堆。
	sim._spell_owner_override[orig_cid] = confirm_side
	# 人类/策略：付费后可重选任意数量目标；未重选的选择仍须合法。
	if sim._human_controls(s) or sim._policy_controls(s):
		var groups: Variant = sim._steal_retarget_plan_groups(s, orig)
		if not groups.is_empty():
			sim.pending_target = {"side": s, "kind": "steal_retarget_plan",
				"cid": ccid, "spell_cid": orig_cid,
				"orig_seq": int(orig.get("seq", -1)),
				"groups": groups,
				"resume_counter_item": item.duplicate(true),
				"title": "灵魂折镜：重选「%s」的目标（可改任意数量，其余保持）" % [
					sim.card_name(orig_cid)],
				"description": "FAQ 25：支付 [A] 后可重新选择任意数量的目标/模式；未重选的选择维持原样，但仍须合法；也可直接完成（不重选）。"}
			sim.log_line("%s 以 [反应]「%s」获得 %s 的「%s」控制权 → 可重新选择目标" % [
				sim.side_name(s), sim.card_name(ccid), sim.side_name(caster),
				sim.card_name(orig_cid)], "gold")
			return
		# 没有上链前选择（纯结算型法术）：人类/策略不自动改目标，直接继续结算。
		sim.log_line("%s 以 [反应]「%s」获得 %s 的「%s」控制权（无上链前选择可重选）" % [
			sim.side_name(s), sim.card_name(ccid), sim.side_name(caster),
			sim.card_name(orig_cid)], "gold")
		return
	var sr_t: Variant = sim._steal_spell_retarget(s, orig)
	if sr_t >= 0:
		sim._apply_stolen_retarget(orig, sr_t)
	sim.log_line("%s 以 [反应]「%s」获得 %s 的「%s」控制权%s" % [
		sim.side_name(s), sim.card_name(ccid), sim.side_name(caster), sim.card_name(orig_cid),
		("，并指定新目标" if sr_t >= 0 else "")], "gold")


## 灵魂折镜「是否支付 [A]」的选择结果：支付走夺取控制权；不支付按「否则无效化」继续。




static func _resolve_steal_pay_choice(sim: Variant, s: int, sp: Dictionary, idx: int) -> bool:
	var ccid = String(sp.get("cid", ""))
	var orig_seq = int(sp.get("orig_seq", -1))
	var cost = int(sp.get("cost", 0))
	var resume: Dictionary = (sp.get("resume_counter_item", {}) as Dictionary).duplicate(true)
	var pay = idx == 0
	if pay:
		if sim.available_power(s, "") < cost:
			sim.log_line("  「%s」：符能已不足 → 无法支付，按「否则无效化」继续" % [
				sim.card_name(ccid)], "sys")
			pay = false
	if pay:
		sim.pay_power_any(s, cost)
		sim.log_line("%s 为「%s」支付 [%d] 符能 → 获得法术控制权" % [
			sim.side_name(s), sim.card_name(ccid), cost], "gold")
		var oi: Variant = sim._chain_index_of_seq(orig_seq)
		if oi < 0:
			sim.log_line("  「%s」：被夺取的法术已不在链上 → 支付落空" % sim.card_name(ccid), "sys")
		else:
			var orig: Dictionary = sim.spell_chain[oi]
			var caster = int(orig.get("side", -1))
			var confirm_side = int(orig.get("confirm_side", caster))
			sim._take_stolen_spell_control(s, ccid, orig, resume, confirm_side, caster)
		# 重选目标会再挂一层待决，由 steal_retarget 自己收尾。
		if sim.pending_target.is_empty():
			sim._after_resolution(resume)
		return true
	# 不支付：重跑反制结算，跳过支付分支，走「否则无效化」（梅尔可阻止）。
	var declined: Dictionary = resume.duplicate(true)
	declined["steal_pay_declined"] = true
	sim._resolve_counter_item_effect(declined)
	if sim.pending_target.is_empty():
		sim._after_resolution(declined)
	return true


## 反制牌项的结算：无效化它所响应的结算链项（340.1）。
## 倒转神通：为新的控制者挑选原法术的新目标（敌方取最强、友方取最弱）。




static func _steal_spell_retarget(sim: Variant, s: int, orig: Dictionary) -> int:
	var sc: Variant = sim._steal_spell_target_scope(s, orig)
	if sc.is_empty():
		return -1
	var scope = String(sc["scope"])
	var cands: Array = sim._spell_targets(s, bool(sc["bf_only"]),
		int(sc["max_might"]), scope)
	if cands.is_empty():
		return -1
	var best: Dictionary = {}
	for u_v in cands:
		var u: Dictionary = u_v
		if best.is_empty():
			best = u
			continue
		if scope == "own":
			if sim._eff_might(u) < sim._eff_might(best):
				best = u
		else:
			if sim._eff_might(u) > sim._eff_might(best):
				best = u
	return int(best["uid"])


## 反制牌项结算的入口：先结算反制效果，再按「反制牌本身也是一张已结算的法术」
## 触发打出/结算法术事件（FAQ 36：灵魂折镜也会让拉文布鲁姆学生触发一次）。
## 实现见 BattleChain。


