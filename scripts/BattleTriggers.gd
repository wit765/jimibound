extends RefCounted
## BattleTriggers（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。
const BATTLE_CHAIN_DUEL := preload("res://scripts/BattleChainDuel.gd")
const BATTLE_STEAL := preload("res://scripts/BattleSteal.gd")
static func _use_trigger_chain(sim: Variant) -> bool:
	return sim.ui_reactions


## 该牌是否有「当你打出我时」的换位效果（控潮者）。


static func _card_has_on_play_swap(sim: Variant, cid: String) -> bool:
	for op in (sim.eff_of(cid).get("on_play", []) as Array):
		if String((op as Dictionary).get("op", "")) == "on_play_swap":
			return true
	return false


## 是否有「在其他位置」的友方可换（控潮者的合法目标）。


static func _has_swap_target(sim: Variant, s: int, uid: int) -> bool:
	var su: Variant = sim.unit_by_id(uid)
	var src_loc: Variant = sim.loc_of(su) if not su.is_empty() else ""
	for u in sim.units:
		if int(u["side"]) == s and int(u["uid"]) != uid and sim.loc_of(u) != src_loc:
			return true
	return false


## 该牌的 on-play 是否只有换位（没有其他 op / 已支付额外费用效果）→ 不选目标时整项不上链。


static func _only_swap_ops(sim: Variant, cid: String, paid: bool) -> bool:
	var ops: Variant = sim.eff_of(cid).get("on_play", []) as Array
	if ops.size() != 1 or String((ops[0] as Dictionary).get("op", "")) != "on_play_swap":
		return false
	if paid and not (sim.eff_of(cid).get("on_play_if_paid", []) as Array).is_empty():
		return false
	return true


## 整张牌是否为 N 段完全相同的单体 damage（艾卡西亚暴雨）。
## 返回 0 = 不合并；>=2 = 合并成一个 shots=N 的 spell_damage_multi。


static func _merged_damage_op_count(sim: Variant, ops: Array) -> int:
	if ops.size() < 2:
		return 0
	var first: Dictionary = ops[0]
	if String(first.get("op", "")) != "damage" or int(first.get("shots", 1)) > 1:
		return 0
	for op_v in ops:
		var op: Dictionary = op_v
		if String(op.get("op", "")) != "damage" or op.size() != first.size():
			return 0
		for k in first.keys():
			if op.get(k) != first.get(k):
				return 0
	return ops.size()


## 从触发效果列表提取「首个需要选单位目标」的 op：上链前先选对象（含 [法盾] 当场决定）。
## 返回 {} = 无需预选。pt/extra 与结算时的待决目标同口径。


static func _prechain_spec_for_ops(sim: Variant, ops: Array, cid: String) -> Dictionary:
	# 带 [亮出] 的牌先走亮出流程（_apply_spell / apply_on_play 里处理），
	# 亮出后再选效果目标——不能把效果目标提前到亮出之前。
	if not sim.showoff_of(cid).is_empty():
		return {}
	# 艾卡西亚暴雨这类「整张牌就是 N 段完全相同的单体伤害」：按官方 FAQ VEN 77/79
	# 在打出时一次选完所有目标（当作 N 发 spell_damage_multi），而不是结算时逐段再问。
	# 这样本次施放的目标集合在付法盾之前就是已知的（FAQ 50 世界之壳 亥宿）。
	var merged_shots: Variant = sim._merged_damage_op_count(ops)
	for op in ops:
		var name = String((op as Dictionary).get("op", ""))
		# 法术指向装备：上链前先真实选择目标，链项记录 target_gear_uid。
		if sim.is_spell(cid) and sim.SPELL_GEAR_PRECHAIN_OPS.has(name):
			return {"kind": "gear_target", "title": "选择一件装备作为目标",
				"gear_scope": "any",
				"pt": {"gear_scope": "any", "spell": true, "prechain_gear": true},
				"extra": {"gear_scope": "any", "spell": true, "src_cid": cid}}
		match name:
			"damage_one_each_location":
				# UNL 远古巨龙：打出时在每个位置（基地 / 战场 A / B）选择最多一名
				# 敌方单位。上链前真实选目标；结算时按「选目标时的原位置」校验
				# （官方 FAQ 62：被闪现移回基地后不再满足目标限制，不受伤）。
				var el_n = int(op.get("n", 1))
				return {"kind": "each_location_damage",
					"title": "在每个位置选择最多一名敌方单位",
					"pt": {"spell": false, "scope": "enemy", "chosen": [],
						"skipped": [], "locs": [-1, 0, 1], "n": el_n},
					"extra": {"spell": false, "scope": "enemy", "chosen": [],
						"skipped": [], "locs": [-1, 0, 1], "n": el_n, "src_cid": cid}}
			"damage":
				var dn = int(op.get("n", 0))
				var dshots = int(op.get("shots", 1))
				if merged_shots > 1:
					dshots = merged_shots
				var dbf = bool(op.get("bf_only", false))
				var dscope = String(op.get("scope", "any"))
				var dextra = {"n": dn, "spell": true, "bf_only": dbf, "scope": dscope,
					"domain": String(op.get("domain", "")),
					"base_only": bool(op.get("base_only", false)),
					# 透体圣光：「战场上的一名单位…另一名单位」→ 仅第一发限战场。
					"bf_only_first": bool(op.get("bf_only_first", false)),
					"exclude_uid": int(op.get("exclude_uid", -1)),
					"exclude_prev": bool(op.get("exclude_prev", false)),
					"same_loc": bool(op.get("same_loc", false)),
					"shots": dshots, "src_cid": cid}
				if merged_shots > 1:
					dextra["merged_ops"] = merged_shots
				if dshots > 1:
					# 星落等多段伤害：上链前一次性选好全部目标（官方 FAQ VEN 77-79）。
					var mpt = dextra.duplicate(true)
					mpt["chosen"] = []
					return {"kind": "spell_damage_multi",
						"title": "选择伤害目标（共 %d 次）" % dshots,
						"pt": mpt, "extra": dextra.duplicate(true)}
				return {"kind": "spell_damage", "title": "选择一名单位造成伤害",
					"pt": {"n": dn, "spell": true, "bf_only": dbf, "scope": dscope,
						"domain": String(op.get("domain", "")),
						"shots": 1},
					"extra": dextra}
			"buff_s":
				var bn2 = int((op as Dictionary).get("n", 0))
				var bsc2 = String((op as Dictionary).get("scope", "any"))
				var bnex = int((op as Dictionary).get("n_empowered", 0))
				var bulw = bool((op as Dictionary).get("bulwark", false))
				var bsolo = int((op as Dictionary).get("solo_extra", 0))
				var bven040 = bool((op as Dictionary).get("ven040_target", false))
				return {"kind": "buff_s", "title": "选择一名单位获得增益",
					"pt": {"n": bn2, "scope": bsc2, "spell": true,
						"n_empowered": bnex, "bulwark": bulw, "solo_extra": bsolo,
						"ven040": bven040},
					"extra": {"n": bn2, "scope": bsc2, "spell": true,
						"n_empowered": bnex, "bulwark": bulw, "solo_extra": bsolo,
						"ven040": bven040, "src_cid": cid}}
			"buff_and_debuff":
				# 距破之舞：「一名单位 +N，另一名单位 -N」——先选 +N 的目标再入链，
				# 第二段（-N）在结算时选择。
				var bd_pre = int(op.get("n", 2))
				return {"kind": "buff_debuff_plus",
					"title": "选择一名单位获得 [S]+%d" % bd_pre,
					"pt": {"n": bd_pre, "spell": true},
					"extra": {"n": bd_pre, "spell": true, "src_cid": cid}}
			"rad_fight":
				# 轮回绝境（铁男专法）：「一名敌方 [S]-2，并一名友方 [S]+2，然后
				# 两名单位互相造成等同自身战力的伤害」——先选敌方目标再入链，
				# 友方目标在结算时选；旧实现直接取 e2[0]/a2[0]，没有选择窗口。
				var rf_deb = int(op.get("debuff", -2))
				var rf_buf = int(op.get("buff", 2))
				return {"kind": "rad_fight_enemy",
					"title": "轮回绝境：选择一名敌方单位（本回合 [S]-%d）" % maxi(0, -rf_deb),
					"pt": {"scope": "enemy", "spell": true,
						"debuff": rf_deb, "buff": rf_buf},
					"extra": {"scope": "enemy", "spell": true,
						"debuff": rf_deb, "buff": rf_buf, "src_cid": cid}}
			"buff_s_untargetable":
				# 我流奥义！霞阵：先选友方目标，再入结算链（否则链窗盖住单位点不到）。
				var bnu = int((op as Dictionary).get("n", 0))
				return {"kind": "buff_s_untargetable", "title": "选择一名友方单位获得增益",
					"pt": {"n": bnu, "scope": "own", "spell": true},
					"extra": {"n": bnu, "scope": "own", "spell": true, "src_cid": cid}}
			"buff_unit_s":
				var bn = int(op.get("n", 0))
				return {"kind": "buff_s", "title": "选择一名单位获得增益",
					"pt": {"n": bn, "scope": "any", "spell": false},
					"extra": {"n": bn, "scope": "any", "spell": false, "src_cid": cid}}
			"bounce":
				# 责退 / 罡风等卡面是「让一名战场上的单位返回手牌」→ 默认任意单位；
				# 择日再战等只需弹回友方时在效果表里显式写 scope=own。
				var bscope = String((op as Dictionary).get("scope", "any"))
				var ballow_base = bool((op as Dictionary).get("allow_base", false))
				return {"kind": "bounce", "title": "选择一名单位返回手牌",
					"pt": {"spell": true, "scope": bscope, "allow_base": ballow_base,
						"bf_only": bool((op as Dictionary).get("bf_only", false)),
						"max_might": int((op as Dictionary).get("max_might", 0))},
					"extra": {"spell": true, "scope": bscope, "allow_base": ballow_base,
						"bf_only": bool((op as Dictionary).get("bf_only", false)),
						"max_might": int((op as Dictionary).get("max_might", 0)),
						"then_channel": int((op as Dictionary).get("then_channel", 0)),
						"src_cid": cid}}
			"bounce_unit":
				return {"kind": "bounce", "title": "选择一名单位弹回手牌",
					"pt": {"allow_base": bool(op.get("allow_base", false)),
						"exclude_tag": String(op.get("exclude_tag", "")), "spell": true},
					"extra": {"allow_base": bool(op.get("allow_base", false)),
						"exclude_tag": String(op.get("exclude_tag", "")), "spell": true,
						"src_cid": cid}}
			"move_base":
				# 战或逃：让战场上一名单位移回其基地
				# 「最多两名友方」类（闪现）不走单目标预选，交给 _apply_spell 多步选择。
				if int(op.get("n", 1)) > 1:
					return {}
				var mbp_scope = String(op.get("scope", "any"))
				return {"kind": "move_base", "title": "选择一名战场单位移回基地",
					"pt": {"spell": true, "bf_only": true, "scope": mbp_scope},
					"extra": {"spell": true, "bf_only": true, "scope": mbp_scope,
						"src_cid": cid}}
			"on_play_move_base":
				return {"kind": "move_base", "title": "选择一名战场单位移回基地",
					"pt": {"spell": false},
					"extra": {"spell": false, "src_cid": cid}}
			"assault":
				return {"kind": "assault_s", "title": "选择一名单位获得 [强攻]",
					"pt": {"n": int((op as Dictionary).get("n", 0)), "scope": "any",
						"spell": true},
					"extra": {"n": int((op as Dictionary).get("n", 0)), "scope": "any",
						"spell": true, "src_cid": cid}}
			"damage_double":
				return {"kind": "damage_double", "title": "选择一名单位（本回合受伤翻倍）",
					"pt": {"spell": true},
					"extra": {"spell": true, "src_cid": cid}}
			"banish_replay":
				return {"kind": "banish_replay", "title": "选择一名单位放逐后打回",
					"pt": {"spell": true},
					"extra": {"spell": true, "src_cid": cid}}
			"ready_unit":
				return {"kind": "ready_unit", "title": "选择一名单位变为活跃",
					"pt": {"spell": true},
					"extra": {"spell": true, "src_cid": cid}}
			"stun":
				# 眩晕：按卡面 who/bf_only 选目标
				return {"kind": "stun_s", "title": "选择一名单位眩晕",
					"pt": {"spell": true,
						"scope": String((op as Dictionary).get("who", "enemy")),
						"bf_only": bool((op as Dictionary).get("bf_only", false))},
					"extra": {"spell": true,
						"scope": String((op as Dictionary).get("who", "enemy")),
						"bf_only": bool((op as Dictionary).get("bf_only", false)),
						"src_cid": cid}}
			"stun_s":
				return {"kind": "stun_s", "title": "选择一名单位眩晕",
					"pt": {"spell": true, "scope": String(op.get("scope", "enemy")),
						"bf_only": bool(op.get("bf_only", false))},
					"extra": {"spell": true, "scope": String(op.get("scope", "enemy")),
						"bf_only": bool(op.get("bf_only", false)), "src_cid": cid}}
			"destroy", "destroy_unit", "steal", "move_unit", "banish_unit", "damage_marked":
				return {"kind": "destroy_unit" if name == "destroy" else name,
					"title": "选择一名单位作为目标",
					"pt": {"spell": true, "bf_only": bool((op as Dictionary).get("bf_only", true)),
						"scope": String((op as Dictionary).get("scope", "enemy")),
						"max_might": int((op as Dictionary).get("max_might", 0))},
					"extra": {"spell": true, "bf_only": bool((op as Dictionary).get("bf_only", true)),
						"scope": String((op as Dictionary).get("scope", "enemy")),
						"max_might": int((op as Dictionary).get("max_might", 0)), "src_cid": cid}}
			"destroy_unit_draw_owner":
				return {"kind": "destroy_unit", "title": "选择战场上一名单位摧毁",
					"pt": {"spell": true, "bf_only": true, "scope": "any",
						"draw_owner": int((op as Dictionary).get("n", 2))},
					"extra": {"spell": true, "bf_only": true, "scope": "any",
						"draw_owner": int((op as Dictionary).get("n", 2)), "src_cid": cid}}
			"rad_might":
				return {"kind": "rad_might", "title": "选择一名单位改变战力",
					"pt": {"n": int((op as Dictionary).get("n", 0)), "spell": false,
						"scope": String((op as Dictionary).get("scope", "any"))},
					"extra": {"n": int((op as Dictionary).get("n", 0)), "spell": false,
						"scope": String((op as Dictionary).get("scope", "any")), "src_cid": cid}}
			"rad_set_base_might":
				return {"kind": "rad_set_base_might", "title": "选择一名单位设定基础战力",
					"pt": {"n": int((op as Dictionary).get("n", 0)), "spell": false,
						"scope": String((op as Dictionary).get("scope", "own"))},
					"extra": {"n": int((op as Dictionary).get("n", 0)), "spell": false,
						"scope": String((op as Dictionary).get("scope", "own")), "src_cid": cid}}
			"rad_bounce":
				return {"kind": "rad_bounce", "title": "选择一名友方单位弹回手牌",
					"pt": {"spell": true, "scope": "own"},
					"extra": {"spell": true, "scope": "own", "src_cid": cid}}
			"rad_banish_small":
				return {"kind": "rad_banish_small", "title": "选择一名单位放逐",
					"pt": {"spell": true, "scope": String((op as Dictionary).get("scope", "enemy"))},
					"extra": {"spell": true, "scope": String((op as Dictionary).get("scope", "enemy")), "src_cid": cid}}
			"rad_damage":
				var rn = int((op as Dictionary).get("n", 0))
				var rshots = int((op as Dictionary).get("shots", 1))
				# 「对最多两名单位各造成 1 点伤害」（比港追捕者）：上链前一次选完，
				# 可以只选 1 名（只打一下），「完成选择」提前收手。
				if rshots > 1 and bool((op as Dictionary).get("optional", false)):
					return {"kind": "rad_damage_multi",
						"title": "选择最多 %d 名单位" % rshots,
						"pt": {"n": rn, "shots": rshots, "spell": true, "bf_only": false,
							"scope": String((op as Dictionary).get("scope", "enemy")),
							"chosen": []},
						"extra": {"n": rn, "shots": rshots, "spell": true, "bf_only": false,
							"scope": String((op as Dictionary).get("scope", "enemy")),
							"chosen": [], "src_cid": cid}}
				return {"kind": "rad_damage", "title": "选择一名单位造成伤害",
					"pt": {"n": rn, "spell": true, "bf_only": false,
						"scope": String((op as Dictionary).get("scope", "enemy"))},
					"extra": {"n": rn, "spell": true, "bf_only": false,
						"scope": String((op as Dictionary).get("scope", "enemy")), "src_cid": cid}}
			"debuff_s":
				var dbs = String(op.get("scope", "enemy"))
				var dbs_label = "敌方" if dbs == "enemy" else ("友方" if dbs == "own" else "")
				return {"kind": "debuff_s",
					"title": "选择一名%s单位减益" % dbs_label,
					"pt": {"n": int(op.get("n", 0)), "spell": true,
						"scope": dbs, "floor": int(op.get("floor", 0)),
						"domain": String(op.get("domain", ""))},
					"extra": {"n": int(op.get("n", 0)), "spell": true,
						"scope": dbs, "floor": int(op.get("floor", 0)),
						"domain": String(op.get("domain", "")), "src_cid": cid}}
	return {}


## 某个位置是否有可被指定的敌方单位（远古巨龙「每个位置最多一名」）。


static func _each_location_has_enemy(sim: Variant, s: int, loc: int = -2) -> bool:
	for u in sim.units:
		if int(u["side"]) == s:
			continue
		if sim._untargetable_by_enemy(u):
			continue
		if loc != -2 and sim.bf_of(int(u["col"]), int(u["row"])) != loc:
			continue
		return true
	return false


## 预选阶段是否有合法单位可选（避免挂起一个点不到目标的待决）。


static func _prechain_has_candidate(sim: Variant, s: int, uid: int, pt: Dictionary) -> bool:
	var kind = String(pt.get("kind", ""))
	if kind == "each_location_damage":
		return sim._each_location_has_enemy(s)
	if kind == "gear_target":
		return not sim._all_gears_for_scope(s,
			String(pt.get("gear_scope", "any"))).is_empty()
	var scope = String(pt.get("scope", "any"))
	var bf_only = bool(pt.get("bf_only", false))
	var only_bf = int(pt.get("only_bf", -2))
	var allow_base = bool(pt.get("allow_base", false))
	var ex_tag = String(pt.get("exclude_tag", ""))
	var max_m = int(pt.get("max_might", 0))
	for u in sim.units:
		var su = int(u["side"])
		if kind in ["buff_s", "buff_s_untargetable", "bounce", "rad_bounce"] \
				and scope == "own" and su != s:
			continue
		if kind == "buff_s" and bool(pt.get("ven040", false)) \
				and not sim._ven040_target_ok(s, u):
			continue
		if kind in ["stun_s", "debuff_s", "destroy_unit", "rad_damage",
				"rad_damage_multi", "spell_damage", "spell_damage_multi", "move_unit",
				"rad_fight_enemy"] \
					and scope == "enemy" and su == s:
			continue
		if kind == "move_unit" and scope == "own" and su != s:
			continue
		if su != s and sim._untargetable_by_enemy(u):
			continue
		if max_m > 0 and sim._eff_might(u) > max_m:
			continue
		if only_bf >= 0 and sim.bf_of(int(u["col"]), int(u["row"])) != only_bf:
			continue
		if bf_only and sim.bf_of(int(u["col"]), int(u["row"])) == -1:
			continue
		if (kind == "move_base" or (kind == "bounce" and not allow_base)) \
				and sim.bf_of(int(u["col"]), int(u["row"])) == -1:
			continue
		if ex_tag != "" \
				and (((u.get("card", {}) as Dictionary).get("tags", [])) as Array).has(ex_tag):
			continue
		# VEN 领域限定（暴怒箴言等「对一名具有[G]特性的敌方单位」）：没有合法目标时
		# 不要挂起一个永远点不中任何人的待决。
		var pre_dom = String(pt.get("domain", ""))
		if pre_dom != "" \
				and not (((u.get("card", {}) as Dictionary).get("domains", [])) as Array).has(pre_dom):
			continue
		return true
	return false


## 预选目标选定：普通目标直接入链；敌方 [法盾] 目标当场询问是否支付。


static func _prechain_choose(sim: Variant, s: int, pt: Dictionary, uid: int) -> void:
	var t: Variant = sim.unit_by_id(uid)
	if t.is_empty():
		sim.log_line("  「%s」：所选目标已离场 → 技能取消（不入链）" % sim.card_name(String(pt.get("cid", ""))), "sys")
		sim._prechain_cancel(s)
		return
	# 洞察箴言等：卡面写明「支付此法术的费用时无视 [法盾]」→ 预选阶段直接跳过法盾。
	var ignore_sh: Variant = bool(sim.eff_of(String(pt.get("cid", ""))).get("ignore_spell_shield", false))
	# 远古巨龙：每个位置最多一名敌方单位。逐位置收集，点已选单位可取消；
	# 点了「跳过此位置」的位置视为已处理（选 0 名）。所有「有敌人的位置」都
	# 选好或跳过后自动入链（结算时再按原位置校验）。
	if String(pt.get("kind", "")) == "each_location_damage":
		if int(t["side"]) == s:
			sim.pending_target = pt
			return
		var el_loc: Variant = sim.bf_of(int(t["col"]), int(t["row"]))
		var el_chosen: Array = (pt.get("chosen", []) as Array).duplicate()
		var was_sel = false
		var el_out: Array = []
		for c_e in el_chosen:
			var ce = c_e as Dictionary
			if int(ce.get("uid", -1)) == uid and int(ce.get("loc", -2)) == el_loc:
				was_sel = true
				continue
			if int(ce.get("loc", -2)) == el_loc:
				continue   # 同一位置换人：旧选择被替换
			el_out.append(ce.duplicate(true))
		if not was_sel:
			el_out.append({"uid": uid, "loc": el_loc})
		# 选回被跳过的位置 = 取消跳过。
		var el_skipped: Array = (pt.get("skipped", []) as Array).duplicate()
		el_skipped.erase(el_loc)
		var el_extra: Dictionary = (pt.get("prechain_extra", {}) as Dictionary).duplicate(true)
		el_extra["chosen"] = el_out.duplicate(true)
		el_extra["skipped"] = el_skipped.duplicate()
		var el_pt = pt.duplicate(true)
		el_pt["chosen"] = el_out.duplicate()
		el_pt["skipped"] = el_skipped.duplicate()
		el_pt["prechain_extra"] = el_extra
		var el_done = true
		for el_l in [-1, 0, 1]:
			if not sim._each_location_has_enemy(s, int(el_l)):
				continue
			if el_skipped.has(int(el_l)):
				continue
			var has_here = false
			for c_e2 in el_out:
				if int((c_e2 as Dictionary).get("loc", -2)) == int(el_l):
					has_here = true
					break
			if not has_here:
				el_done = false
				break
		if el_done:
			var el_first = -1
			if not el_out.is_empty():
				el_first = int((el_out[0] as Dictionary).get("uid", uid))
			sim._prechain_finalize(s, el_pt, el_first)
		else:
			el_pt["title"] = "已选 %d 个位置、跳过 %d 个位置：继续点单位，或点「跳过此位置」" % [
				el_out.size(), el_skipped.size()]
			sim.pending_target = el_pt
			sim.log_line("「%s」：已选 %d 个位置、跳过 %d 个位置，请继续选择" % [
				sim.card_name(String(pt.get("cid", ""))), el_out.size(),
				el_skipped.size()], "sys")
			sim.changed.emit()
		return
	# 「最多 N 名单位」的 RAD 伤害（比港追捕者）：上链前逐名收集，可重复点同一单位取消选择。
	# 选满 N 名自动入链；只选 1 名时点「完成选择」提前收手（只打一下）。
	if String(pt.get("kind", "")) == "rad_damage_multi":
		var rcid = String(pt.get("cid", ""))
		var rshots = int(pt.get("shots", 2))
		var rchosen: Array = (pt.get("chosen", []) as Array).duplicate()
		if rchosen.has(uid):
			rchosen.erase(uid)
			sim.log_line("  「%s」：取消选择「%s」（剩 %d/%d）" % [
				sim.card_name(rcid), sim.card_name(String(t["cid"])), rchosen.size(), rshots], "sys")
		else:
			if rchosen.size() >= rshots:
				return
			# FAQ 50：多目标法盾统一到目标集合确定后支付；这里只做可负担预检。
			# 已选/当前目标里有亥宿 → 本次施放全局无视全部法盾，不再预检。
			var rm_ignore_sh: Variant = ignore_sh or sim._unit_at_world_shell(t) \
				or sim._selected_has_world_shell(rchosen)
			if not rm_ignore_sh and int(t["side"]) != s \
					and sim.spell_shield_cost(t) > 0 and not sim.shield_affordable(s, t):
				sim.log_line("  「%s」：无法支付 [法盾] → 不能选择该单位" % sim.card_name(rcid), "sys")
				sim.pending_target = pt
				sim.changed.emit()
				return
			rchosen.append(uid)
			sim.log_line("  「%s」：已选 %d/%d「%s」" % [
				sim.card_name(rcid), rchosen.size(), rshots, sim.card_name(String(t["cid"]))], "sys")
		var rpe: Dictionary = (pt.get("prechain_extra", {}) as Dictionary).duplicate(true)
		rpe["chosen"] = rchosen.duplicate()
		if rchosen.size() >= rshots:
			var rp = pt.duplicate(true)
			rp["chosen"] = rchosen
			rp["prechain_extra"] = rpe
			sim._prechain_finalize(s, rp, int(rchosen[0]))
			return
		var rnp = pt.duplicate(true)
		rnp["chosen"] = rchosen
		rnp["prechain_extra"] = rpe
		rnp["title"] = "已选 %d/%d：继续点单位，或点「完成选择」只打已选目标" % [
			rchosen.size(), rshots]
		sim.pending_target = rnp
		sim.changed.emit()
		return
	# 多段伤害（星落 / 艾卡西亚暴雨）：上链前逐张收集全部目标。
	# [法盾] 不在选目标途中逐张支付，而是等目标集合确定后统一结算：
	# FAQ 50「世界之壳 亥宿」要求以本次施放的目标集合决定是否全局无视法盾。
	if String(pt.get("kind", "")) == "spell_damage_multi":
		var mcid = String(pt.get("cid", ""))
		# 只要已选/当前目标里有位于亥宿的单位 → 本次施放支付费用期间无视所有法盾。
		if sim._unit_at_world_shell(t) or sim._selected_has_world_shell(pt.get("chosen", [])):
			sim._cast_shield_ignore = true
		var mpe_chk: Dictionary = (pt.get("prechain_extra", {}) as Dictionary)
		var mch_chk: Array = (pt.get("chosen", []) as Array)
		# 星落 / 星芒凝汇允许两段打同一名单位；只有「另一名单位」类卡牌
		# （透体圣光 / 风箱炎息）用 exclude_prev 排除已选。UI 侧同口径。
		if bool(mpe_chk.get("exclude_prev", false)) and mch_chk.has(uid):
			sim.log_line("  「%s」：不能对同一名单位重复造成伤害 → 请选择其他单位" % [
				sim.card_name(String(pt.get("cid", "")))], "sys")
			sim.pending_target = pt
			sim.changed.emit()
			return
		# 「同一位置」（风箱炎息）：第 2/3 发必须与第一发同位置（位置=基地或战场）
		if bool(mpe_chk.get("same_loc", false)) and not mch_chk.is_empty():
			var t0: Variant = sim.unit_by_id(int(mch_chk[0]))
			if not t0.is_empty() and sim.loc_of(t) != sim.loc_of(t0):
				sim.log_line("  「%s」：目标必须与第一发同位置 → 请重选" % sim.card_name(String(pt.get("cid", ""))), "sys")
				sim.pending_target = pt  # 保持多段预选状态，玩家重选（resolve_target 已先清空）
				return
		# 透体圣光：第一发必须是战场上的单位；后续「另一名单位」不限位置（含基地）。
		var bf_need = bool(mpe_chk.get("bf_only", false)) \
			and not (bool(mpe_chk.get("bf_only_first", false)) and not mch_chk.is_empty())
		if bf_need and sim.bf_of(int(t["col"]), int(t["row"])) == -1:
			sim.log_line("  「%s」：第一发目标须在战场上 → 请选择战场单位" % [
				sim.card_name(String(pt.get("cid", "")))], "sys")
			sim.pending_target = pt
			sim.changed.emit()
			return
		var mchosen: Array = (pt.get("chosen", []) as Array).duplicate()
		mchosen.append(uid)
		var mpe: Dictionary = (pt.get("prechain_extra", {}) as Dictionary).duplicate(true)
		mpe["chosen"] = mchosen
		var mshots = int(pt.get("shots", int(mpe.get("shots", 1))))
		var can_more: Variant = sim._multi_targets_remain(s, mpe, mchosen)
		if can_more and bool(mpe.get("same_loc", false)) and not mchosen.is_empty():
			var t0r: Variant = sim.unit_by_id(int(mchosen[0]))
			can_more = false
			if not t0r.is_empty():
				var l0: Variant = sim.loc_of(t0r)
				for ur in sim.units:
					if int(ur["uid"]) in mchosen:
						continue
					if sim.loc_of(ur) == l0:
						can_more = true
						break
		if mchosen.size() < mshots and can_more:
			var mnp = pt.duplicate(true)
			mnp["chosen"] = mchosen
			mnp["prechain_extra"] = mpe
			mnp["title"] = "已选 %d/%d：继续选择伤害目标" % [mchosen.size(), mshots]
			sim.pending_target = mnp
			sim.log_line("「%s」：已选 %d/%d 个目标，请继续选择" % [
				sim.card_name(mcid), mchosen.size(), mshots], "sys")
			sim.changed.emit()
			return
		pt["chosen"] = mchosen
		pt["prechain_extra"] = mpe
		sim._prechain_finalize(s, pt, uid)
		return
	var shield = 0 if ignore_sh else (
		sim.spell_shield_cost(t) if int(t["side"]) != s else 0)
	if shield > 0:
		# [A] 是符能：回收任意符文（已横置也行），不是法力/已准备符文。
		if not sim.shield_affordable(s, t):
			sim.log_line("  「%s」：符文不足，无法回收 [法盾] %d 枚符能 → 技能取消（不入链）" % [
				sim.card_name(String(pt.get("cid", ""))), shield], "sys")
			sim._prechain_cancel(s)
			return
		var sp = pt.duplicate(true)
		sp["kind"] = "prechain_shield"
		sp["options"] = ["回收 %d 枚符文支付法盾" % shield, "取消技能"]
		sp["title"] = "目标有 [法盾]：是否回收 %d 枚符文支付？" % shield
		sp["target_uid"] = uid
		sp["prechain_pt"] = pt.duplicate(true)
		sim.pending_target = sp
		return
	sim._prechain_finalize(s, pt, uid)


## [法盾] 询问结果：支付 → 入链；取消 → 技能取消。


static func _prechain_shield_choice(sim: Variant, s: int, idx: int) -> void:
	var sp: Variant = sim.pending_target
	sim.pending_target = {}
	var pt: Dictionary = sp.get("prechain_pt", {})
	var uid = int(sp.get("target_uid", -1))
	var t: Variant = sim.unit_by_id(uid)
	var ignore_sh: Variant = bool(sim.eff_of(String(pt.get("cid", ""))).get("ignore_spell_shield", false))
	if idx == 0 and not t.is_empty():
		if not ignore_sh and not sim.shield_gate(s, t):
			sim._prechain_cancel(s)
			return
		sim._prechain_finalize(s, pt, uid)
	else:
		sim.log_line("  不支付 [法盾] → 技能取消（不入链）", "sys")
		sim._prechain_cancel(s)


## FAQ 62「跳过此位置」：卡面允许某个位置选 0 名。
## 把 loc 记入 skipped；若所有有敌人的位置都已选好/跳过 → 自动入链
## （chosen 可以为空：结算时不再回落到「自动每位置挑最强」）。


static func _prechain_skip_location(sim: Variant, s: int, loc: int) -> bool:
	if sim.pending_target.is_empty() or int(sim.pending_target.get("side", -1)) != s:
		return false
	if String(sim.pending_target.get("kind", "")) != "each_location_damage":
		return false
	if not sim._each_location_has_enemy(s, loc):
		return false
	var pt: Variant = sim.pending_target
	var chosen: Array = (pt.get("chosen", []) as Array).duplicate()
	# 跳过某位置 = 该位置选 0 名，已选目标一并移除。
	var out: Array = []
	for c_e in chosen:
		if int((c_e as Dictionary).get("loc", -2)) != loc:
			out.append((c_e as Dictionary).duplicate(true))
	var skipped: Array = (pt.get("skipped", []) as Array).duplicate()
	if not skipped.has(loc):
		skipped.append(loc)
	var extra: Dictionary = (pt.get("prechain_extra", {}) as Dictionary).duplicate(true)
	extra["chosen"] = out.duplicate(true)
	extra["skipped"] = skipped.duplicate()
	var el_pt = pt.duplicate(true)
	el_pt["chosen"] = out.duplicate()
	el_pt["skipped"] = skipped.duplicate()
	el_pt["prechain_extra"] = extra
	var done = true
	for el_l in [-1, 0, 1]:
		if not sim._each_location_has_enemy(s, int(el_l)):
			continue
		if skipped.has(int(el_l)):
			continue
		var has_here = false
		for c_e2 in out:
			if int((c_e2 as Dictionary).get("loc", -2)) == int(el_l):
				has_here = true
				break
		if not has_here:
			done = false
			break
	if done:
		var first_uid = -1
		if not out.is_empty():
			first_uid = int((out[0] as Dictionary).get("uid", -1))
		sim.pending_target = {}
		sim.log_line("「%s」：跳过%s → 不再为该位置选择目标" % [
			sim.card_name(String(pt.get("cid", ""))),
			"基地" if loc < 0 else sim.bf_label(loc)], "sys")
		sim._prechain_finalize(s, el_pt, first_uid)
	else:
		el_pt["title"] = "已选 %d 个位置、跳过 %d 个位置：继续点单位，或点「跳过此位置」" % [
			out.size(), skipped.size()]
		sim.pending_target = el_pt
		sim.log_line("「%s」：跳过%s（已选 %d 个位置、跳过 %d 个位置）" % [
			sim.card_name(String(pt.get("cid", ""))),
			"基地" if loc < 0 else sim.bf_label(loc), out.size(), skipped.size()], "sys")
		sim.changed.emit()
	return true


## 目标确认完成 → 把暂存的触发式技能入链，并把目标写进链项。
## 多段伤害（星落 / 风箱炎息）「最多 N 名单位」= 可少选：
## 玩家主动结束选择，已选的目标照常入链结算。


static func finalize_multi_damage_pick(sim: Variant, s: int) -> bool:
	var pt: Dictionary = sim.pending_target
	var kind_m = String(pt.get("kind", ""))
	if pt.is_empty() or kind_m not in ["spell_damage_multi", "rad_damage_multi",
			"each_location_damage"]:
		return false
	var chosen: Array = (pt.get("chosen", []) as Array)
	# 远古巨龙：每个位置最多一名；「完成选择」= 只打已选位置。
	# FAQ 62：允许某个位置选 0 名 → chosen 为空也合法（全部跳过 = 不造成伤害）。
	if kind_m == "each_location_damage":
		var el_extra: Dictionary = (pt.get("prechain_extra", {}) as Dictionary).duplicate(true)
		el_extra["chosen"] = chosen.duplicate(true)
		el_extra["skipped"] = (pt.get("skipped", []) as Array).duplicate(true)
		pt["prechain_extra"] = el_extra
		var el_first = -1
		if not chosen.is_empty():
			el_first = int((chosen[0] as Dictionary).get("uid", -1))
		sim.pending_target = {}
		sim._prechain_finalize(s, pt, el_first)
		return true
	if chosen.is_empty():
		return false
	# 结算期多段（[回响] 重复施放：风箱炎息 / 透体圣光）：没有 prechain 链项可入，
	# 「完成选择」必须当场结算已选目标。走 _prechain_finalize 会把目标静默丢掉
	# —— 2026-11-21 战报实测：回响段只选 2 人后点完成，伤害全丢、对手毫发无伤。
	if not bool(pt.get("prechain", false)):
		var cid_m = String(pt.get("cid", ""))
		var extra_m: Dictionary = pt.duplicate(true)
		sim.pending_target = {}
		sim._multi_damage_apply(s, cid_m, chosen, extra_m)
		# 收尾与 resolve_target 同口径：链上法术（若仍在）进废牌堆，否则推进结算链。
		if not sim.pending_spell.is_empty() \
				and String(sim.pending_spell.get("cid", "")) == cid_m:
			sim._finish_spell(int(sim.pending_spell.get("side", s)), cid_m)
		else:
			sim._chain_tick()
		sim.changed.emit()
		return true
	# 星落多段用最后一发作为 target_uid；RAD「最多 N 名」用第一名即可（完整名单在 prechain_extra）。
	var first_uid = int(chosen[chosen.size() - 1] if kind_m == "spell_damage_multi" else chosen[0])
	# 必须先清掉预选待决再入链：_place_trigger_items 遇到非空 pending_target 会暂存，
	# 清得太晚会导致「完成选择」后触发一直躺着不结算（比港 2026-11-18 实测）。
	sim.pending_target = {}
	sim._prechain_finalize(s, pt, first_uid)
	return true




static func _prechain_finalize(sim: Variant, s: int, pt: Dictionary, uid: int) -> void:
	# 多段伤害：目标集合已确定 → 在这里统一结算 [法盾]。
	# 只要集合里有位于「世界之壳 亥宿」的单位，本次施放全局无视所有法盾（FAQ 50）；
	# 否则逐次选择支付，付不起则取消整次施放（与逐张选目标时的门禁同口径）。
	if String(pt.get("kind", "")) in ["spell_damage_multi", "rad_damage_multi"]:
		if not sim._pay_multi_damage_shields(s, pt):
			sim._prechain_cancel(s)
			return
	# 沙蚀墓穴：主动施法先付全费；目标确定后，若选中此处友方单位则返还 1 符能。
	# 反应牌走 _react_prechain（付费在 cycle_react，已按目标精确减免），不在这里退。
	if not sim._pending_spell_cast.is_empty():
		var sr_chosen: Array = pt.get("chosen", [])
		if sr_chosen.is_empty():
			sr_chosen = [uid]
		for cu in sr_chosen:
			var tu_r: Variant = sim.unit_by_id(int(cu))
			if not tu_r.is_empty() \
					and sim._sandswept_refund(s, String(pt.get("cid", "")), tu_r):
				break
	# [反应] 牌预选目标完成 → 回到 cycle_react 付款/入链（链项带上 target_uid）。
	if not sim._react_prechain.is_empty():
		var rc: Variant = sim._react_prechain
		sim._react_prechain = {}
		sim._prechain_target = uid
		sim._prechain_kind = String(pt.get("kind", ""))
		sim._prechain_extra = (pt.get("prechain_extra", {}) as Dictionary).duplicate(true)
		sim._prechain_consumed = false
		sim._react_prechain_commit = rc.duplicate(true)
		var rc_ok: Variant = sim.cycle_react(int(rc.get("side", s)), int(rc.get("hi", -1)))
		if not rc_ok or not sim._react_prechain_commit.is_empty():
			sim._react_prechain_commit = {}
			sim._react_extra_decision = {}
			sim._prechain_target = -1
			sim._prechain_kind = ""
			sim._prechain_extra = {}
			sim._prechain_consumed = false
			sim.log_line("  [反应] 目标已选，但时机已变 → 本次响应作废" % [], "sys")
		sim.changed.emit()
		return
	if not sim._pending_spell_cast.is_empty():
		var sc: Variant = sim._pending_spell_cast
		sim._pending_spell_cast = {}
		sim._prechain_target = uid
		sim._prechain_kind = String(pt.get("kind", ""))
		sim._prechain_extra = (pt.get("prechain_extra", {}) as Dictionary).duplicate(true)
		sim._prechain_consumed = false
		if not sim._open_counter_window(int(sc["side"]), String(sc["cid"]), int(sc["paid"]), "play_spell", bool(sc["echo"])):
			sim._continue_play_spell(int(sc["side"]), String(sc["cid"]), int(sc["paid"]), bool(sc["echo"]))
		sim._prechain_target = -1
		sim._prechain_kind = ""
		sim._prechain_extra = {}
		sim._prechain_consumed = false
		return
	var items: Variant = sim.pending_trigger_placement.duplicate()
	sim.pending_trigger_placement.clear()
	if items.is_empty():
		return
	for it in items:
		var kind = String((it as Dictionary).get("kind", ""))
		if kind == "on_play_ops" or kind == "deathknell":
			var pl: Dictionary = it["payload"]
			pl["prechain_target"] = uid
			pl["prechain_kind"] = String(pt.get("kind", ""))
			pl["prechain_extra"] = (pt.get("prechain_extra", {}) as Dictionary).duplicate(true)
	sim._place_trigger_items(items)


## 预选取消（不选目标 / 不付法盾）→ 对应技能项不上链；其他同时触发的技能照常入链。


static func _prechain_cancel(sim: Variant, s: int) -> void:
	# 取消选择 = 待决必须清空；auto_resolve_target 的无候选分支会直接调到这里
	# （旧实现只在普通 resolve_target 路径先清 pending，无头对局会卡在预选态）。
	sim.pending_target = {}
	sim._cast_shield_ignore = false
	# [反应] 牌取消选目标 = 本次响应取消（尚未付款/离手）。
	if not sim._react_prechain.is_empty():
		sim._react_prechain = {}
		# 已问过 & 尚未付款的额外费用决定一并作废（付款在入链处，未扣任何资源）。
		sim._react_extra_decision = {}
		sim.log_line("  [反应]：取消选择目标 → 本次响应取消" % [], "sys")
		sim.changed.emit()
		return
	if not sim._pending_spell_cast.is_empty():
		var sc: Variant = sim._pending_spell_cast
		sim._pending_spell_cast = {}
		var sd_c = int(sc.get("side", s))
		var cid_c = String(sc.get("cid", ""))
		# 取消选择目标 = 取消整次释放：返还费用、卡牌回到手牌、不结算任何效果。
		# （尤其多段目标只选了一半时，不能把半套目标打进结算链。）
		var rf: Dictionary = sc.get("refund", {}) as Dictionary
		if not rf.is_empty():
			sim.ps[sd_c]["rune_field"] = (rf["runes"] as Array).duplicate(true)
			sim.spell_mana[sd_c] = int(rf.get("spell_mana", sim.spell_mana[sd_c]))
			sim.spell_power[sd_c] = int(rf.get("spell_power", sim.spell_power[sd_c]))
			sim.unit_mana[sd_c] = int(rf.get("unit_mana", sim.unit_mana[sd_c]))
			sim.mana_pool[sd_c] = int(rf.get("mana_pool", sim.mana_pool[sd_c]))
			sim.duel_mana_pool[sd_c] = int(rf.get("duel_mana_pool", sim.duel_mana_pool[sd_c]))
			if rf.has("power_pool"):
				sim.power_pool[sd_c] = (rf["power_pool"] as Dictionary).duplicate(true)
			sim.next_spell_discount[sd_c] = int(rf.get("next_spell_discount", 0))
			sim.next_card_discount[sd_c] = (rf.get("next_card_discount", {}) as Dictionary).duplicate(true)
			sim.power_spent_this_turn[sd_c] = int(rf.get("power_spent_this_turn", 0))
			sim.stat_power_paid = int(rf.get("stat_power_paid", sim.stat_power_paid))
			sim.stat_runes_recycled = int(rf.get("stat_runes_recycled", sim.stat_runes_recycled))
			sim.sync_rune_counters(sd_c)
		# 卡牌：通常已进废牌堆（放逐类则不在任何堆）→ 回到手牌。
		var tr_c: Array = sim.ps[sd_c]["trash"]
		var at_c = tr_c.rfind(cid_c)
		if at_c >= 0:
			tr_c.remove_at(at_c)
		(sim.ps[sd_c]["hand"] as Array).append(cid_c)
		sim.log_line("  「%s」：取消释放 → 费用已返还，卡牌回到手牌（效果不结算）" % [
			sim.card_name(cid_c)], "sys")
		sim.changed.emit()
		return
	var items: Array = []
	for it in sim.pending_trigger_placement:
		var kind = String((it as Dictionary).get("kind", ""))
		if kind == "on_play_ops" or kind == "deathknell":
			continue
		items.append(it)
	sim.pending_trigger_placement.clear()
	sim.log_line("  技能取消 → 本项触发式技能不上链", "sys")
	if not items.is_empty():
		sim._place_trigger_items(items)


## on-play op → 预选目标 kind（与 _prechain_spec_for_ops 对应）。


static func _op_prechain_kind(sim: Variant, name: String) -> String:
	match name:
		"damage":
			return "spell_damage"
		"buff_unit_s":
			return "buff_s"
		"bounce_unit":
			return "bounce"
		"on_play_move_base":
			return "move_base"
		"stun_s":
			return "stun_s"
		"debuff_s":
			return "debuff_s"
	return ""




static func _without_on_play_ops(sim: Variant, items: Array) -> Array:
	var out: Array = []
	for it in items:
		if String((it as Dictionary).get("kind", "")) != "on_play_ops":
			out.append(it)
	return out


## 控潮者确认阶段收尾：chosen_uid >= 0 = 选定目标；-1 = 不触发。


static func _finalize_swap_preconfirm(sim: Variant, s: int, pt: Dictionary, chosen_uid: int) -> void:
	var items: Variant = sim.pending_trigger_placement.duplicate()
	sim.pending_trigger_placement.clear()
	if items.is_empty():
		return
	var cid = String(pt.get("cid", ""))
	var paid = false
	for it in items:
		if String((it as Dictionary).get("kind", "")) == "on_play_ops":
			paid = bool((it.get("payload", {}) as Dictionary).get("paid", false))
			break
	var valid_uid = -1
	if chosen_uid >= 0:
		var t: Variant = sim.unit_by_id(chosen_uid)
		var su: Variant = sim.unit_by_id(int(pt.get("src_uid", -1)))
		if not t.is_empty() and not su.is_empty() and int(t["side"]) == s \
				and sim.loc_of(t) != sim.loc_of(su):
			valid_uid = chosen_uid
	if chosen_uid >= 0 and valid_uid < 0:
		sim.log_line("  「%s」：所选换位目标已非法 → 本次技能不触发" % sim.card_name(cid), "sys")
	for i in range(items.size() - 1, -1, -1):
		var it: Dictionary = items[i]
		if String(it.get("kind", "")) != "on_play_ops":
			continue
		if valid_uid >= 0:
			(it["payload"] as Dictionary)["swap_target"] = valid_uid
			sim.log_line("  「%s」：已选定换位目标 → 触发式技能上链" % sim.card_name(cid), "sys")
		elif sim._only_swap_ops(cid, paid):
			items.remove_at(i)   # 不选目标 → 技能不触发、不上链
			sim.log_line("  「%s」：不选择换位目标 → 本次技能不触发（不上链）" % sim.card_name(cid), "sys")
		else:
			(it["payload"] as Dictionary)["swap_declined"] = true
	sim._place_trigger_items(items)


## 收集一次单位打出时同时触发的触发式技能（尚未按回合顺序排序）：
## items = [{owner, cid, kind, payload}]，由 _place_trigger_items 按 383.3.d 入链。


static func _collect_play_triggers(sim: Variant, s: int, cid: String, uid: int,
		earlier: bool, paid: bool, src_gear_uid: int = -1) -> Array:
	var out: Array = []
	var outp: Dictionary = sim.eff_of(cid)
	var on_list: Array = outp.get("on_play", []) as Array
	var on_paid: Array = outp.get("on_play_if_paid", []) as Array
	# 「当你打出我时」整体作为一个触发式技能；支付了可选额外费用的后续 op 一并带上。
	if not on_list.is_empty() or (paid and not on_paid.is_empty()):
		out.append({"owner": s, "cid": cid, "kind": "on_play_ops",
			"payload": {"uid": uid, "earlier": earlier, "paid": paid,
				"ambush_bf": sim._ambush_flip_unit_bf,
				"src_gear_uid": src_gear_uid}})
	# 薇古丝「冷眼旁观」：对手打出一名**单位**时，若我在战场上 → 眩晕 + 本回合无法移动。
	# 本函数也会被「装备的 on-play 上链」复用（gear_chain_ok），装备不是单位，
	# 不能顺带触发薇古丝；否则战报会出现「薇古丝触发 → 无事发生」的空链项。
	if uid < 0 or sim.primary_type(sim.cards.get(cid, {})) != sim.CT_UNIT:
		return out
	for vu in sim.units:
		if int(vu["side"]) == s:
			continue
		if not bool(sim.eff_of(String(vu["cid"])).get("on_opp_unit_play_stun", false)):
			continue
		if sim.bf_of(int(vu["col"]), int(vu["row"])) < 0:
			continue
		out.append({"owner": int(vu["side"]), "cid": String(vu["cid"]),
			"kind": "opp_stun",
			"payload": {"vex_side": int(vu["side"]), "vex_cid": String(vu["cid"]),
				"played_uid": uid}})
		break
	return out


## 383.3.d.1：同时触发的多个技能由不同玩家控制时，从回合玩家开始按回合顺序
## 依次放入结算链；后入链者先结算（340.1 后发先至）。


static func _place_trigger_items(sim: Variant, items: Array) -> void:
	if items.is_empty():
		return
	if sim._move_trigger_batching:
		sim._move_trigger_batch.append_array(items)
		return
	# 158.3：其他链项结算中，或有待决决策时，不能把项插到正在结算的项上方
	#（否则 _chain_tick 只看链尾会卡住）→ 暂存，等收尾点再入链。
	if sim._chain_busy or not sim.pending_counter.is_empty() \
			or not sim.pending_target.is_empty() or not sim.pending_peek.is_empty() \
			or not sim.pending_discard.is_empty() or not sim.pending_repeat_exec.is_empty():
		sim.deferred_trigger_items.append_array(items)
		return
	sim._place_trigger_items_now(items)




static func _place_trigger_items_now(sim: Variant, items: Array) -> void:
	var ordered: Array = []
	# 显式顺序（光明未来：「从下一名玩家开始」）优先于默认的「当前方优先」分组。
	var explicit_order = not items.is_empty()
	for it_o in items:
		if not (it_o as Dictionary).has("promise_prio"):
			explicit_order = false
			break
	if explicit_order:
		ordered = items.duplicate()
		ordered.sort_custom(func(a, b):
			return int(a.get("promise_prio", 0)) < int(b.get("promise_prio", 0)))
	else:
		for owner in [sim.side, 1 - sim.side]:
			for it in items:
				if int((it as Dictionary).get("owner", -1)) == int(owner):
					ordered.append(it)
	# 官方交互：同一方多个触发同时结算时，由人类决定结算顺序（从上到下执行）。
	if sim._use_trigger_chain() and ordered.size() > 1 and not sim._perm_bypass:
		var owners = {}
		for it0 in ordered:
			owners[int((it0 as Dictionary).get("owner", -1))] = true
		if owners.size() == 1 and (not sim._ai_decides(int(ordered[0]["owner"]))
				or sim._policy_controls(int(ordered[0]["owner"]))):
			sim.pending_permutation = {"side": int(ordered[0]["owner"]),
				"items": ordered.duplicate(true), "order": []}
			sim._open_permutation_prompt()
			return
	var added = 0
	for it in ordered:
		var pl: Dictionary = (it.get("payload", {}) as Dictionary).duplicate(true)
		# 指向线显示用（不改变结算）：把 payload 里的单位身份提到链项顶层。
		# 控潮者等触发式技能的 uid/swap_target 原本只在 payload 里，UI 画线拿不到，
		# 结果「连不到施法者自己、也连不到目标」（维护者 2026-11-16 反馈）。
		var aim_src = int(pl.get("uid", -1))
		if aim_src < 0:
			aim_src = int(pl.get("vex_uid", -1))
		var aim_tgt = int(pl.get("swap_target", -1))
		if aim_tgt < 0:
			aim_tgt = int(pl.get("prechain_target", -1))
		if aim_tgt < 0:
			aim_tgt = int(pl.get("target_uid", -1))
		sim.spell_chain.append({
			"side": int(it["owner"]), "cid": String(it["cid"]),
			# 展示用卡面（崔法利队长拿走的那张）：来源/结算仍用 cid，
			# 链窗 UI 优先显示 display_cid，让对手看清被公开的是哪张牌。
			"display_cid": String(it.get("display_cid", "")),
			"trigger": true, "trigger_kind": String(it["kind"]),
			"payload": pl,
			# 纯显示字段：链窗指向线从 aim_src_uid 画到 aim_tgt_uid。
			# 不占用 target_uid——那是法术的真实目标，会被反制合法性判定读取。
			"aim_src_uid": aim_src, "aim_tgt_uid": aim_tgt,
			"timing": "trigger", "seq": sim._chain_seq, "confirmed": true,
			"resolving": false, "from_trigger": true,
			"counter": false, "counter_target_seq": -1,
			"via": "trigger", "echo": false, "paid_energy": 0,
			"trashed": false, "energy": 0, "power": 0,
		})
		sim._chain_seq += 1
		added += 1
		var disp_l = String(it.get("display_cid", ""))
		if disp_l != "":
			sim.log_line("  「%s」：展示「%s」→ 触发式技能进入结算链（%s · 链深 %d）" % [
				sim.card_name(String(it["cid"])), sim.card_name(disp_l),
				sim.side_name(int(it["owner"])), sim.spell_chain.size()], "sys")
		else:
			sim.log_line("  「%s」的触发式技能进入结算链（%s · 链深 %d）" % [
				sim.card_name(String(it["cid"])), sim.side_name(int(it["owner"])),
				sim.spell_chain.size()], "sys")
	if added == 0:
		return
	# 337.4：最新链项的控制者获得优先行动权 → 步骤 2（执行/让过）。
	sim.pass_count = 0
	sim.grant_priority(int((sim.spell_chain.back() as Dictionary).get("side", sim.side)))
	sim._advance_cycle()


## 同时触发的排序浮层：每一步选「下一个结算」的触发，全部选完后入链。


static func _trigger_label(sim: Variant, it: Dictionary) -> String:
	# 与链窗一致：有 display_cid（如远见面具触发）时显示装备本体，避免两个触发同名。
	var d = String(it.get("display_cid", ""))
	return sim.card_name(d if d != "" else String(it.get("cid", "")))




static func _open_permutation_prompt(sim: Variant) -> void:
	var p: Variant = sim.pending_permutation
	var opts: Array = []
	var cids: Array = []
	for it in (p.get("items", []) as Array):
		opts.append(sim._trigger_label(it as Dictionary))
		var itd = it as Dictionary
		cids.append(String(itd.get("display_cid", itd.get("cid", ""))))
	sim.pending_target = {"side": int(p.get("side", 0)), "kind": "permutation",
		"title": "选择技能执行顺序",
		"description": "从上到下依次执行。",
		"options": opts, "option_cids": cids}
	sim.log_line("  %s：多个触发同时结算 → 选择结算顺序" % [
		sim.side_name(int(p.get("side", 0)))], "sys")


## 人类排序浮层的选项结算：idx = 下一个要结算的触发。


static func resolve_permutation(sim: Variant, idx: int) -> bool:
	if sim.pending_permutation.is_empty():
		return false
	var p: Variant = sim.pending_permutation
	var items: Array = p["items"]
	if idx < 0 or idx >= items.size():
		return false
	var order: Array = p["order"]
	order.append(items[idx])
	items.remove_at(idx)
	if items.size() > 1:
		sim._open_permutation_prompt()
		sim.changed.emit()
		return true
	order.append(items[0])
	sim.pending_permutation = {}
	sim.pending_target = {}
	# 链是后进先出：先结算的触发要最后入链。
	var placed: Array = order.duplicate()
	placed.reverse()
	sim._perm_bypass = true
	sim._place_trigger_items_now(placed)
	sim._perm_bypass = false
	sim.changed.emit()
	return true


## 冰霜要塞（开始阶段触发）：对此处所有单位造成 n 点伤害。
## 链项结算与无 UI 同步路径共用（无 UI 时 start_turn 直接调用）。


static func _apply_bf_start_damage(sim: Variant, bf: int, n: int) -> void:
	if bf < 0 or n <= 0:
		return
	var hit_n = 0
	for u_d in sim.units_in_bf(0, bf) + sim.units_in_bf(1, bf):
		sim._rad_hit(u_d, n, "unl-212-219")
		hit_n += 1
	sim.log_line("  「冰霜要塞」：开始阶段 → 对此处所有单位造成 %d 点伤害（%d 名）" % [
		n, hit_n], "bad")
	# 伤害可能清空某处战场 → 控制权变化要在「据守计分」之前生效（官方：得分前进行）。
	sim.recompute_control()


## 同一摧毁事件结束 → 把收集到的 [绝念] 触发一起入链（383.3.d 排序、340.1 后发先至）。


static func _flush_death_triggers(sim: Variant) -> void:
	if sim.pending_death_triggers.is_empty():
		return
	var items: Variant = sim.pending_death_triggers.duplicate()
	sim.pending_death_triggers.clear()
	sim._place_trigger_items(items)


## 移动事件结束 → 本次移动的所有同时触发一起入链（383.3.d）。没有收集态时为空操作。


static func _flush_move_triggers(sim: Variant) -> void:
	if not sim._move_trigger_batching:
		return
	sim._move_trigger_batching = false
	if sim._move_trigger_batch.is_empty():
		return
	var items: Variant = sim._move_trigger_batch.duplicate()
	sim._move_trigger_batch.clear()
	sim._place_trigger_items(items)


## 链与待决都清空后，把暂存的触发式技能补入链。


static func _flush_deferred_triggers(sim: Variant) -> void:
	# 开始阶段被触发链打断（冰霜要塞响应窗）：等链与所有待决都清干净后，
	# 在真正「一切都结算完」的这里续跑得分/召出/抽牌，避免与延迟触发顺序颠倒。
	if sim.pending_start_resume >= 0 and sim.deferred_trigger_items.is_empty() \
			and sim.winner == -1 and sim.spell_chain.is_empty() and sim.pending_counter.is_empty() \
			and sim.pending_target.is_empty() and sim.pending_peek.is_empty() \
			and sim.pending_discard.is_empty() and sim.pending_repeat_exec.is_empty():
		var rs: Variant = sim.pending_start_resume
		var stage: Variant = sim.pending_start_stage
		sim.pending_start_resume = -1
		sim.pending_start_stage = -1
		if stage == 0:
			sim._start_phase_after_lab(rs)
		else:
			sim._start_phase_after_triggers(rs)
		return
	if sim.deferred_trigger_items.is_empty():
		return
	if sim._chain_busy or not sim.pending_counter.is_empty() \
			or not sim.pending_target.is_empty() or not sim.pending_peek.is_empty() \
			or not sim.pending_discard.is_empty() or not sim.pending_repeat_exec.is_empty():
		return
	var items: Variant = sim.deferred_trigger_items.duplicate()
	sim.deferred_trigger_items.clear()
	sim._place_trigger_items_now(items)


## 触发式技能项的效果分发。


static func _dispatch_trigger_item(sim: Variant, item: Dictionary) -> void:
	var kind = String(item.get("trigger_kind", ""))
	var payload: Dictionary = item.get("payload", {})
	var owner = int(item.get("side", -1))
	match kind:
		"on_play_ops":
			var op_cid = String(item.get("cid", ""))
			var op_uid = int(payload.get("uid", -1))
			var op_card: Dictionary = sim.cards.get(op_cid, {})
			if op_card.is_empty():
				op_card = (sim.unit_by_id(op_uid).get("card", {}) as Dictionary)
			# 控潮者在确认阶段已选定换位目标（或选择不触发）→ 结算时直接使用
			sim._dispatch_swap_target = int(payload.get("swap_target", -1))
			sim._dispatch_swap_uid = op_uid
			sim._dispatch_swap_declined = bool(payload.get("swap_declined", false))
			sim._prechain_target = int(payload.get("prechain_target", -1))
			sim._prechain_kind = String(payload.get("prechain_kind", ""))
			sim._prechain_extra = (payload.get("prechain_extra", {}) as Dictionary).duplicate(true)
			sim._prechain_consumed = false
			sim.apply_on_play(owner, op_card, op_uid, true,
				bool(payload.get("earlier", false)), bool(payload.get("paid", false)),
				int(payload.get("src_gear_uid", -1)))
			# 811.1.d.3：从正面朝下打出的单位，其 on-play 选目标也只能在原待命
			# 战场（811.1.d 例外：该处没有合法目标 / 效果明确要求其他位置）。
			var op_amb_bf = int(payload.get("ambush_bf", -1))
			if not sim.pending_target.is_empty() and op_amb_bf >= 0 \
					and not sim.pending_target.has("only_bf") \
					and sim._ambush_bf_has_candidate(owner, sim.pending_target, op_amb_bf):
				sim.pending_target["only_bf"] = op_amb_bf
			sim._dispatch_swap_target = -1
			sim._dispatch_swap_uid = -1
			sim._dispatch_swap_declined = false
			sim._prechain_target = -1
			sim._prechain_kind = ""
			sim._prechain_extra = {}
			sim._prechain_consumed = false
		"legend_copy_mirror":
			sim._apply_mirror_copy(owner, int(payload.get("bf", -1)), int(payload.get("uid", -1)))
		"promise_play":
			# 光明未来：把被放逐的牌无视法力（仍付符能）打出；付不起则保持放逐。
			var pp_side = int(payload.get("side", owner))
			var pp_cid = String(payload.get("card", ""))
			var pp_b: Array = sim.banished[pp_side]
			if pp_b.has(pp_cid):
				pp_b.erase(pp_cid)
				var pp_card: Dictionary = sim.cards.get(pp_cid, {})
				var pp_disc = int(pp_card.get("energy", 0))
				if not sim._play_revealed_paid(pp_side, pp_cid, pp_disc):
					pp_b.append(pp_cid)
					sim.log_line("  「光明未来」：「%s」无法支付符能 → 保持放逐" % sim.card_name(pp_cid), "sys")
				else:
					sim.log_line("  「光明未来」：%s 免费打出「%s」（无视法力，已付符能）" % [
						sim.side_name(pp_side), sim.card_name(pp_cid)], "good")
		"opp_stun":
			sim._apply_opp_stun(int(payload.get("vex_side", owner)),
				String(payload.get("vex_cid", "")), int(payload.get("played_uid", -1)))
		"exhaust":
			sim._run_exhaust_effects(owner, int(payload.get("uid", -1)),
				String(payload.get("cid", "")))
		"decree_destroy":
			# 帝国谕令：触发结算时摧毁此前承受过伤害的单位。
			var dd_u: Variant = sim.unit_by_id(int(payload.get("victim_uid", -1)))
			if not dd_u.is_empty():
				var dd_src = String(payload.get("src_cid", ""))
				sim.log_line("  「帝国谕令」：「%s」本回合承受伤害 → 被摧毁" % [
					sim.card_name(String(dd_u.get("cid", "")))], "bad")
				sim.kill_unit(dd_u)
				# FAQ 51：摧毁行动的责任归该延迟触发；生成该触发的法术
				# （帝国谕令）也被视为同一来源，因此由触发控制者正常 offer 凤凰。
				if dd_src != "":
					sim._offer_trash_phoenix(owner)
		"comet_discard_spell":
			sim._comet_discard_spell_branch(owner, String(payload.get("discard_cid", "")))
		"comet_discard_gear":
			sim._comet_discard_gear_branch(owner, String(payload.get("discard_cid", "")))
		"comet_discard_unit":
			sim._comet_discard_unit_branch(owner, String(payload.get("discard_cid", "")),
				int(payload.get("comet_uid", -1)))
		"sand_soldiers_ready":
			sim._resolve_sand_soldiers_ready(owner, int(payload.get("n", 0)),
				String(item.get("cid", "")))
		"deathknell":
			sim._prechain_target = int(payload.get("prechain_target", -1))
			sim._prechain_kind = String(payload.get("prechain_kind", ""))
			sim._prechain_extra = (payload.get("prechain_extra", {}) as Dictionary).duplicate(true)
			sim._prechain_consumed = false
			sim._run_deathknell_effects(owner,
				(payload.get("unit", {}) as Dictionary),
				String(payload.get("cid", "")), int(payload.get("bf", -1)),
				bool(payload.get("start_phase", false)))
			sim._prechain_target = -1
			sim._prechain_kind = ""
			sim._prechain_extra = {}
			sim._prechain_consumed = false
		"duel_start_predict":
			sim._resolve_duel_start_trigger(owner, String(payload.get("cid", "")),
				int(payload.get("n", 0)))
		"bf_start_damage":
			sim._apply_bf_start_damage(int(payload.get("bf", -1)), int(payload.get("n", 1)))
		"khazix_attack_xp":
			# 卡兹克：进攻触发在链结算时消耗经验并造成伤害。
			var kx_side = int(payload.get("side", owner))
			var kx_u: Variant = sim.unit_by_id(int(payload.get("uid", -1)))
			var kx_bf = int(payload.get("bf", -1))
			var kx_n = int(payload.get("xp", 3))
			if not kx_u.is_empty() and kx_bf >= 0 and int(sim.xp[kx_side]) >= kx_n:
				var kx_foes: Variant = sim.units_in_bf(1 - kx_side, kx_bf)
				kx_foes.sort_custom(func(a, b): return sim._eff_might(a) > sim._eff_might(b))
				if not kx_foes.is_empty():
					var kx_t: Dictionary = kx_foes[0]
					if sim.shield_gate(kx_side, kx_t):
						sim.xp[kx_side] = int(sim.xp[kx_side]) - kx_n
						var kx_dm: Variant = sim._eff_might(kx_u)
						kx_t["damage"] = int(kx_t["damage"]) + kx_dm
						sim.log_line("  「%s」进攻：消耗 %d 经验 → 对「%s」造成 %d 点伤害" % [
							sim.card_name(String(kx_u["cid"])), kx_n,
							sim.card_name(String(kx_t["cid"])), kx_dm], "bad")
						if sim._lethal_or_replacement(kx_t):
							sim.kill_unit(kx_t)
		"khazix_solo_enemy":
			# 卡兹克（恐怖畸变）：链结算时给 [S]+N 与经验。
			var ks_u: Variant = sim.unit_by_id(int(payload.get("uid", -1)))
			if not ks_u.is_empty():
				var ks_b = int(payload.get("buff_s", 0))
				var ks_x = int(payload.get("xp", 0))
				ks_u["buff_s"] = int(ks_u.get("buff_s", 0)) + ks_b
				sim.gain_xp(int(payload.get("side", owner)), ks_x)
				sim.log_line("  「%s」进攻/防守：此处敌方落单 → 本回合 [S]+%d 并获得 %d 经验" % [
					sim.card_name(String(ks_u["cid"])), ks_b, ks_x], "good")
		"far_sight_solo":
			# 远见面具：链结算时给触发时锁定的单位 +N（本回合）。
			# 条件在触发瞬间已经判定过，结算时不再看场上还有几个人
			#（维护者口径 2026-11-27：每次满足条件触发一次效果）。
			var fs_u: Variant = sim.unit_by_id(int(payload.get("uid", -1)))
			if not fs_u.is_empty():
				var fs_n = int(payload.get("n", 1))
				fs_u["buff_s"] = int(fs_u.get("buff_s", 0)) + fs_n
				sim.log_line("  「远见面具」：「%s」独自战斗 → 本回合 [S]+%d（现 %d）" % [
					sim.card_name(String(fs_u["cid"])), fs_n, sim._eff_might(fs_u)], "good")
		"move_spawn_token_origin":
			# 莉莉娅移动触发的「起点精灵」：上链后在链结算时真正打出。
			var ms_side = int(payload.get("side", owner))
			var ms_bf = int(payload.get("bf", -1))
			var ms_name = String(payload.get("token_name", "精灵"))
			for _ms in range(int(payload.get("n", 1))):
				if ms_bf >= 0:
					sim._spawn_token_at(ms_side, int(payload.get("might", 3)), ms_bf,
						bool(payload.get("active", false)), ms_name, {},
						bool(payload.get("fleeting", true)))
				else:
					sim._spawn_token(ms_side, int(payload.get("might", 3)), ms_name, {},
						bool(payload.get("active", false)),
						bool(payload.get("fleeting", true)))
			sim.log_line("  「%s」：起点打出 %d 名「%s」" % [
				sim.card_name(String(item.get("cid", ""))),
				int(payload.get("n", 1)), ms_name], "good")
		"gear_host_move_spawn":
			# 先锋之眼：链结算时再检查「此处」，单位已被弹回/摧毁则不生成。
			sim._resolve_gear_host_move_spawn(int(payload.get("side", owner)),
				int(payload.get("gear_uid", -1)), int(payload.get("host_uid", -1)),
				(payload.get("spec", {}) as Dictionary))
		"shadow_clone_banish_assault":
			# 影分身：链结算 → 放逐废牌堆所选单位（仍在才放逐），给予自身本回合 [强攻N]。
			var scba_side = int(payload.get("side", owner))
			var scba_cid = String(payload.get("banish_cid", ""))
			var scba_n = int(payload.get("n", 4))
			var scba_u: Variant = sim.unit_by_id(int(payload.get("uid", -1)))
			if scba_cid == "" or not (sim.ps[scba_side]["trash"] as Array).has(scba_cid):
				sim.log_line("  「影分身」进攻：废牌堆里已没有该单位牌 → 不放逐、不获得 [强攻]", "sys")
			else:
				(sim.ps[scba_side]["trash"] as Array).erase(scba_cid)
				sim.to_banish(scba_side, scba_cid)
				if not scba_u.is_empty():
					scba_u["assault_s"] = int(scba_u.get("assault_s", 0)) + scba_n
				sim.log_line("  「影分身」进攻：放逐废牌堆的「%s」→ 本回合 [强攻%d]" % [
					sim.card_name(scba_cid), scba_n], "good")
		"bf_conquer":
			# 战场「征服」触发已上链：响应窗关闭后在这里真正结算。
			var bf_cq = int(payload.get("bf", -1))
			var bid_cq: Variant = sim.bf_id(bf_cq)
			sim._bf_on_conquer(bf_cq, owner)
			# 沉没神庙 / 巨神峰之巅在 try_score 里是独立两段，上链后在这里补。
			sim._bf_powerful_conquer_draw(bf_cq, owner)
			if bid_cq == "ogn-289-298":
				sim.bf_peak_pending[owner] = int(sim.bf_peak_pending[owner]) + 2
				sim.log_line("  「巨神峰之巅」：%s 征服此处 → 本回合结束唤醒最多 2 枚符文" % [
					sim.side_name(owner)], "good")
		"bf_hold":
			# 战场「据守」触发已上链：响应窗关闭后在这里真正结算。
			sim._bf_on_hold(int(payload.get("bf", -1)), owner)
		"lab_draw":
			# 暮色玫瑰实验室：费用（摧毁单位）已支付，链结算时抽 1。
			sim.draw_cards(owner, int(payload.get("n", 1)))
			sim.log_line("  「暮色玫瑰实验室」：抽 %d 张" % int(payload.get("n", 1)), "good")
		"bf_springs":
			# 流星疗泉：在场上打出单位时触发，上链给对手响应后再结算可选移回。
			sim._offer_springs_move(owner, int(payload.get("bf", -1)),
				int(payload.get("new_uid", -1)))
		"bf_peak_ready":
			# 巨神峰之巅：「回合结束唤醒最多 2 枚符文」作为触发式技能上链，
			# 响应窗关闭后才真正唤醒；随后继续回合结束的后半段。
			sim._ready_runes_end_turn(owner, int(payload.get("n", 0)))
		"bird_discount":
			sim.next_card_discount[owner] = {"energy": 2, "power": 2}
			sim.log_line("  「%s」：你打出本回合首张牌 → 下一张卡牌费用 -[2] 和 -[A][A]" % [
				sim.card_name(String(payload.get("cid", item.get("cid", ""))))], "good")
		"legend_ops":
			sim._legend_busy = true
			var lo_did: Variant = sim._legend_run_ops(owner, payload.get("ops", []) as Array,
				payload.get("ctx", {}) as Dictionary)
			sim._legend_busy = false
			if lo_did and payload.has("event"):
				sim.cue_fired.emit("legendary", {"side": owner,
					"event": String(payload.get("event", "trigger"))})
		"legend_optional":
			# 可选费用异能（刀锋舞者）：链结算到这里才询问是否支付。
			# 人类侧挂 pending_blade_ready（_chain_tick 会等待）；AI 侧按收益自动。
			var lo_op: Dictionary = payload.get("op", {})
			var lo_ctx: Dictionary = payload.get("ctx", {})
			var lo_opt: Variant = sim._legend_offer_optional(owner, lo_op, lo_ctx)
			if lo_opt and payload.has("event") and sim.pending_blade_ready.is_empty():
				sim.cue_fired.emit("legendary", {"side": owner,
					"event": String(payload.get("event", "trigger"))})
		"khazix_move":
			var kz: Variant = sim.unit_by_id(int(payload.get("uid", -1)))
			if not kz.is_empty():
				sim.place_unit(kz, sim.LOC_BASE)
				sim.recompute_control()
				sim.log_line("传奇「%s」[T]：将「%s」移回基地" % [
					sim.legend_name_for(owner), sim.card_name(String(kz["cid"]))], "gold")
		"khazix_gain":
			var kg: Variant = sim.unit_by_id(int(payload.get("uid", -1)))
			if not kg.is_empty():
				sim._grant_gain(kg)
				sim.log_line("传奇「%s」[T]：「%s」获得 [增益]" % [
					sim.legend_name_for(owner), sim.card_name(String(kg["cid"]))], "gold")
		"legend_attach":
			var la_g = int(payload.get("gear_uid", -1))
			var la_u = int(payload.get("unit_uid", -1))
			if la_g >= 0 and la_u >= 0:
				sim.attach_gear(la_g, la_u)
		"legend_unit_discount":
			sim.rad_legend_discount[owner] = {
				"energy": int(payload.get("energy", 2)),
				"power": int(payload.get("power", 1)),
			}
			sim.next_unit_fleeting[owner] = true
		"legend_spell_discount":
			sim.next_spell_discount[owner] = int(payload.get("n", 2))
		"rad_op":
			var ro = payload.get("op", {}) as Dictionary
			if not ro.is_empty():
				sim._apply_rad_op(owner, String(item.get("cid", ro.get("_cid", ""))),
					ro, int(payload.get("uid", -1)), false)
		"rad_ops":
			for rop in (payload.get("ops", []) as Array):
				sim._apply_rad_op(owner, String(item.get("cid", "")),
					(rop as Dictionary).duplicate(true), int(payload.get("uid", -1)), false)
		_:
			sim.log_line("  → 未识别的触发式技能 %s（忽略）" % kind, "sys")


## 控潮者「当你打出我时」（383.3.a 可选）：选择一名在其他位置受你控制的单位。
## 无合法目标时不挂待决。




static func _trigger_on_play_swap(sim: Variant, s: int, uid: int, cid: String) -> void:
	# 确认阶段已作出选择（控潮者）：不触发 → 跳过；已选定目标 → 直接换位、不再询问
	if uid == sim._dispatch_swap_uid and sim._dispatch_swap_declined:
		sim.log_line("  「%s」：确认阶段选择不触发换位 → 跳过" % sim.card_name(cid), "sys")
		return
	if uid == sim._dispatch_swap_uid and sim._dispatch_swap_target >= 0:
		var locked: Variant = sim.unit_by_id(sim._dispatch_swap_target)
		var su_l: Variant = sim.unit_by_id(uid)
		if locked.is_empty() or su_l.is_empty() or int(locked["side"]) != s \
				or sim.loc_of(locked) == sim.loc_of(su_l):
			sim.log_line("  「%s」：换位目标已失效 → 不换位" % sim.card_name(cid), "sys")
			return
		sim._do_target(s, "swap", uid, sim._dispatch_swap_target, {"src_cid": cid})
		sim.changed.emit()
		return
	var su_sw: Variant = sim.unit_by_id(uid)
	var src_loc_sw: Variant = sim.loc_of(su_sw) if not su_sw.is_empty() else ""
	var allies = 0
	for u in sim.units:
		if int(u["side"]) == s and int(u["uid"]) != uid \
				and sim.loc_of(u) != src_loc_sw:
			allies += 1
	if allies == 0:
		sim.log_line("%s 「%s」：没有位于其他位置的友方单位 → 换位无目标，跳过" % [
			sim.side_name(s), sim.card_name(cid)], "sys")
		return
	sim.pending_target = {"side": s, "kind": "swap", "src_uid": uid, "cid": cid}
	sim.log_line("%s 「%s」触发：选择一名在其他位置的友方单位交换位置" % [
		sim.side_name(s), sim.card_name(cid)], "sys")


## 结算收尾回调：效果完整执行（无挂起待决）后，弹出该项并继续 340 的后续判定。
## FAQ 59：整段收尾属于 EXECUTE 阶段；期间产生的清理需求延后到收尾退出的安全泵点。
## 实现见 BattleChain。


static func _chain_tick(sim: Variant) -> void:
	sim.BATTLE_CHAIN.chain_tick(sim)


## 实现见 BattleChain。


static func _chain_tick_impl(sim: Variant) -> void:
	sim.BATTLE_CHAIN.chain_tick_impl(sim)


## 卡面写明「此牌无法被无效化」的法术（暴怒箴言）：
## 效果表带 uncounterable 标记，反制目标列表与结算两侧都要拦住。


static func _spell_uncounterable(sim: Variant, cid: String) -> bool:
	return bool(sim.eff_of(cid).get("uncounterable", false)) \
		or bool(sim.spell_of(cid).get("uncounterable", false))


## 梅尔 [已强化]：该玩家的法术/技能无法被无效化。


static func _controller_spells_uncounterable(sim: Variant, s: int) -> bool:
	for u in sim.units:
		if int(u["side"]) != s or not sim.is_empowered(u):
			continue
		if bool(sim.eff_of(String(u["cid"])).get("on_empowered", {})
				.get("uncounterable_spells", false)):
			return true
	return false


## 梅尔 [已强化]：你给予目标的 -[S] 额外 -N。


static func _controller_debuff_extra(sim: Variant, s: int) -> int:
	for u in sim.units:
		if int(u["side"]) != s or not sim.is_empowered(u):
			continue
		var de: Variant = int(sim.eff_of(String(u["cid"])).get("on_empowered", {})
			.get("debuff_extra", 0))
		if de > 0:
			return de
	return 0


## 灵魂折镜/倒转神通可重选的目标范围（首个指向 op 的 scope/bf_only/max_might）。


static func _steal_spell_target_scope(sim: Variant, s: int, orig: Dictionary) -> Dictionary:
	return BATTLE_STEAL._steal_spell_target_scope(sim, s, orig)
static func _steal_spell_retarget_candidates(sim: Variant, s: int, orig: Dictionary) -> Array:
	return BATTLE_STEAL._steal_spell_retarget_candidates(sim, s, orig)
static func _apply_stolen_retarget(sim: Variant, orig: Dictionary, uid: int) -> void:
	return BATTLE_STEAL._apply_stolen_retarget(sim, orig, uid)
static func _steal_retarget_multi_candidates(sim: Variant, s: int, pk: String, cid: String,
		extra: Dictionary) -> Array:
	return BATTLE_STEAL._steal_retarget_multi_candidates(sim, s, pk, cid, extra)
static func _steal_retarget_plan_groups(sim: Variant, s: int, orig: Dictionary) -> Array:
	return BATTLE_STEAL._steal_retarget_plan_groups(sim, s, orig)
static func _steal_retarget_multi_slot_ok(sim: Variant, s: int, g: Dictionary, k: int, uid: int) -> bool:
	return BATTLE_STEAL._steal_retarget_multi_slot_ok(sim, s, g, k, uid)
static func _steal_retarget_live_candidates(sim: Variant, s: int, g: Dictionary) -> Array:
	return BATTLE_STEAL._steal_retarget_live_candidates(sim, s, g)
static func _steal_retarget_group_invalid(sim: Variant, s: int, g: Dictionary) -> bool:
	return BATTLE_STEAL._steal_retarget_group_invalid(sim, s, g)
static func _steal_retarget_done_ok(sim: Variant, s: int, pt: Dictionary) -> bool:
	return BATTLE_STEAL._steal_retarget_done_ok(sim, s, pt)
static func _apply_steal_retarget_plan(sim: Variant, orig: Dictionary, pt: Dictionary) -> void:
	return BATTLE_STEAL._apply_steal_retarget_plan(sim, orig, pt)
static func _steal_retarget_uid_label(sim: Variant, s: int, g: Dictionary, uid: int) -> String:
	return BATTLE_STEAL._steal_retarget_uid_label(sim, s, g, uid)
static func _steal_retarget_plan_options(sim: Variant, s: int, pt: Dictionary) -> Array:
	return BATTLE_STEAL._steal_retarget_plan_options(sim, s, pt)
static func _resolve_steal_retarget_plan(sim: Variant, s: int, idx: int) -> bool:
	return BATTLE_STEAL._resolve_steal_retarget_plan(sim, s, idx)
static func _take_stolen_spell_control(sim: Variant, s: int, ccid: String, orig: Dictionary,
		item: Dictionary, confirm_side: int, caster: int) -> void:
	return BATTLE_STEAL._take_stolen_spell_control(sim, s, ccid, orig, item, confirm_side, caster)
static func _resolve_steal_pay_choice(sim: Variant, s: int, sp: Dictionary, idx: int) -> bool:
	return BATTLE_STEAL._resolve_steal_pay_choice(sim, s, sp, idx)
static func _steal_spell_retarget(sim: Variant, s: int, orig: Dictionary) -> int:
	return BATTLE_STEAL._steal_spell_retarget(sim, s, orig)
static func _resolve_counter_item(sim: Variant, item: Dictionary) -> void:
	return BATTLE_CHAIN_DUEL._resolve_counter_item(sim, item)
static func _resolve_counter_item_effect(sim: Variant, item: Dictionary) -> void:
	return BATTLE_CHAIN_DUEL._resolve_counter_item_effect(sim, item)
static func _after_resolution(sim: Variant, item: Dictionary) -> void:
	return BATTLE_CHAIN_DUEL._after_resolution(sim, item)
static func _resume_decree_combat_if_ready(sim: Variant) -> bool:
	return BATTLE_CHAIN_DUEL._resume_decree_combat_if_ready(sim)
static func _after_chain_empty(sim: Variant, item: Dictionary) -> void:
	return BATTLE_CHAIN_DUEL._after_chain_empty(sim, item)
static func _after_chain_empty_impl(sim: Variant, item: Dictionary) -> void:
	return BATTLE_CHAIN_DUEL._after_chain_empty_impl(sim, item)
static func _advance_duel_open(sim: Variant) -> void:
	return BATTLE_CHAIN_DUEL._advance_duel_open(sim)
static func _start_combat_duel(sim: Variant, bf: int, atk: int) -> void:
	return BATTLE_CHAIN_DUEL._start_combat_duel(sim, bf, atk)
static func _start_noncombat_duel(sim: Variant, bf: int, atk: int, control_before: int = -999) -> bool:
	return BATTLE_CHAIN_DUEL._start_noncombat_duel(sim, bf, atk, control_before)
static func _ask_combat_duel(sim: Variant, s: int, who: String) -> void:
	return BATTLE_CHAIN_DUEL._ask_combat_duel(sim, s, who)
static func _ai_pick_duel_spell(sim: Variant, s: int, opts: Array) -> int:
	return BATTLE_CHAIN_DUEL._ai_pick_duel_spell(sim, s, opts)
static func _ai_duel_spell_plan(sim: Variant, s: int, hi: int, bf: int, mine: int, foe: int) -> Dictionary:
	return BATTLE_CHAIN_DUEL._ai_duel_spell_plan(sim, s, hi, bf, mine, foe)
static func _unit_is_fleeting(sim: Variant, u: Dictionary) -> bool:
	return BATTLE_CHAIN_DUEL._unit_is_fleeting(sim, u)
static func _ai_mirror_pair_value(sim: Variant, s: int, a: Dictionary, b: Dictionary) -> float:
	return BATTLE_CHAIN_DUEL._ai_mirror_pair_value(sim, s, a, b)
static func _ai_mirror_best_after(sim: Variant, s: int, bf: int, mine: int) -> int:
	return BATTLE_CHAIN_DUEL._ai_mirror_best_after(sim, s, bf, mine)
static func _ai_mirror_swap_value(sim: Variant, s: int, bf: int) -> float:
	return BATTLE_CHAIN_DUEL._ai_mirror_swap_value(sim, s, bf)
static func _ai_line_trick_gain(sim: Variant, s: int, solo: bool, bf: int = -1) -> int:
	return BATTLE_CHAIN_DUEL._ai_line_trick_gain(sim, s, solo, bf)
static func _ai_lillia_swap_attack_value(sim: Variant, s: int, tb: int, u: Dictionary) -> float:
	return BATTLE_CHAIN_DUEL._ai_lillia_swap_attack_value(sim, s, tb, u)
static func _ai_mirror_chain_pick(sim: Variant, s: int, opts: Array) -> int:
	return BATTLE_CHAIN_DUEL._ai_mirror_chain_pick(sim, s, opts)
static func _duel_open_options(sim: Variant, s: int) -> Array:
	return BATTLE_CHAIN_DUEL._duel_open_options(sim, s)
static func _end_duel(sim: Variant) -> void:
	return BATTLE_CHAIN_DUEL._end_duel(sim)
static func _resolve_all_chain_now(sim: Variant) -> void:
	return BATTLE_CHAIN_DUEL._resolve_all_chain_now(sim)
static func _play_gear(sim: Variant, hi: int, cid: String, c: Dictionary, eff: Dictionary,
		free: bool = false, deploy_bf: int = -1) -> bool:
	return BATTLE_CHAIN_DUEL._play_gear(sim, hi, cid, c, eff, free, deploy_bf)
static func _offer_flexible_target(sim: Variant, s: int, cid: String, pay: Dictionary) -> void:
	return BATTLE_CHAIN_DUEL._offer_flexible_target(sim, s, cid, pay)
static func _strongest_ally_uid(sim: Variant, s: int, bf: int = -1) -> int:
	return BATTLE_CHAIN_DUEL._strongest_ally_uid(sim, s, bf)
static func _push_gear_play_chain(sim: Variant, s: int, cid: String, host_uid: int, pay: Dictionary) -> void:
	return BATTLE_CHAIN_DUEL._push_gear_play_chain(sim, s, cid, host_uid, pay)
static func _resolve_deploy_gear(sim: Variant, s: int, cid: String, gu: int, bf_i: int) -> void:
	return BATTLE_CHAIN_DUEL._resolve_deploy_gear(sim, s, cid, gu, bf_i)
static func _note_gear_played(sim: Variant, s: int, c: Dictionary) -> void:
	return BATTLE_CHAIN_DUEL._note_gear_played(sim, s, c)
static func _trigger_gear_played_ready(sim: Variant, s: int, cid: String) -> void:
	return BATTLE_CHAIN_DUEL._trigger_gear_played_ready(sim, s, cid)
static func _enter_gear(sim: Variant, s: int, cid: String, c: Dictionary, eff: Dictionary,
		pay: Dictionary, host_uid: int = -1, deploy_bf: int = -1) -> void:
	return BATTLE_CHAIN_DUEL._enter_gear(sim, s, cid, c, eff, pay, host_uid, deploy_bf)
static func _dock_offer_exile(sim: Variant, s: int, gu: int, bf: int) -> void:
	return BATTLE_CHAIN_DUEL._dock_offer_exile(sim, s, gu, bf)
static func _dock_exile_unit(sim: Variant, s: int, gu: int, u: Dictionary) -> void:
	return BATTLE_CHAIN_DUEL._dock_exile_unit(sim, s, gu, u)
static func _dock_replay(sim: Variant, s: int, gu: int) -> void:
	return BATTLE_CHAIN_DUEL._dock_replay(sim, s, gu)
static func gear_by_uid(sim: Variant, gu: int) -> Dictionary:
	return BATTLE_CHAIN_DUEL.gear_by_uid(sim, gu)
static func _equip_cost_for(sim: Variant, g: Dictionary) -> Dictionary:
	return BATTLE_CHAIN_DUEL._equip_cost_for(sim, g)
static func begin_equip(sim: Variant, gu: int, s: int = -1, from_flexible: bool = false,
		cost_mode: String = "", destroy_paid: bool = false) -> bool:
	return BATTLE_CHAIN_DUEL.begin_equip(sim, gu, s, from_flexible, cost_mode, destroy_paid)
static func _offer_equip_exhaust_ally(sim: Variant, gu: int, s: int) -> bool:
	return BATTLE_CHAIN_DUEL._offer_equip_exhaust_ally(sim, gu, s)
static func _open_bf_free(sim: Variant, _s: int) -> int:
	return BATTLE_CHAIN_DUEL._open_bf_free(sim, _s)
static func _aphelios_attach(sim: Variant, u: Dictionary, instance_key: String = "unit",
		instance_label: String = "") -> void:
	return BATTLE_CHAIN_DUEL._aphelios_attach(sim, u, instance_key, instance_label)
static func _aphelios_effect_name(sim: Variant, pick: int) -> String:
	return BATTLE_CHAIN_DUEL._aphelios_effect_name(sim, pick)
static func _open_aphelios_choice(sim: Variant, u: Dictionary, instance_key: String,
		instance_label: String) -> void:
	return BATTLE_CHAIN_DUEL._open_aphelios_choice(sim, u, instance_key, instance_label)
static func _open_next_aph_choice(sim: Variant) -> void:
	return BATTLE_CHAIN_DUEL._open_next_aph_choice(sim)
static func _apply_aphelios_effect(sim: Variant, u: Dictionary, pick: int, instance_key: String,
		instance_label: String = "") -> void:
	return BATTLE_CHAIN_DUEL._apply_aphelios_effect(sim, u, pick, instance_key, instance_label)
static func _on_cards_recycled(sim: Variant, s: int, n: int) -> void:
	return BATTLE_CHAIN_DUEL._on_cards_recycled(sim, s, n)
static func _voidling_precheck(sim: Variant, s: int) -> void:
	return BATTLE_CHAIN_DUEL._voidling_precheck(sim, s)
static func _teemo_reveal(sim: Variant, s: int, bf: int, n: int = 5) -> void:
	return BATTLE_CHAIN_DUEL._teemo_reveal(sim, s, bf, n)
static func _rexai_reveal_play(sim: Variant, s: int, to: int) -> void:
	return BATTLE_CHAIN_DUEL._rexai_reveal_play(sim, s, to)
static func attach_gear(sim: Variant, gear_uid: int, host_uid: int) -> void:
	return BATTLE_CHAIN_DUEL.attach_gear(sim, gear_uid, host_uid)
static func _apply_gear_copy(sim: Variant, g: Dictionary, host_uid: int) -> void:
	return BATTLE_CHAIN_DUEL._apply_gear_copy(sim, g, host_uid)
static func _apply_gear_copy_to(sim: Variant, g: Dictionary, host_uid: int, best: Dictionary) -> void:
	return BATTLE_CHAIN_DUEL._apply_gear_copy_to(sim, g, host_uid, best)
static func _restore_gear_copy(sim: Variant, g: Dictionary) -> void:
	return BATTLE_CHAIN_DUEL._restore_gear_copy(sim, g)
