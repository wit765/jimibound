extends RefCounted
## BattleAiSkillValues（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _ai_sacrifice_gain_power_value(sim: Variant, s: int, uid: int) -> float:
	var best_cost = 1.0e30
	var any = false
	for mu in sim.units:
		if int(mu["side"]) != s or int(mu["uid"]) == uid:
			continue
		any = true
		best_cost = minf(best_cost, sim._damage_kill_value(mu) * 0.5 + 1.0)
	for g in (sim.gear[s] as Array):
		if int((g as Dictionary).get("host_uid", -1)) < 0:
			continue
		any = true
		best_cost = minf(best_cost, 2.0)
	if not any:
		return 0.0
	return 8.0 - best_cost




static func _ai_unknown_skill_value(sim: Variant, s: int, op: String, n: int,
		u: Dictionary, bf: int, foe_bf: int) -> float:
	var v = 0.0
	if op.find("draw") >= 0:
		v += sim._ai_draw_skill_value(s, n)
	if op.find("damage") >= 0:
		v += sim._ai_damage_skill_value(s, n, op.find("bf") >= 0)
	if op.find("stun") >= 0:
		v += sim._ai_stun_skill_value(s)
	if op.find("might") >= 0 or op.find("buff") >= 0 or op.find("gain") >= 0:
		v += sim._ai_self_buff_value(s, u, 2, bf, foe_bf)
	if op.find("ready") >= 0 and bool(u.get("exhausted", false)):
		v += 2.0 + float(sim._eff_might(u)) * 0.4
	if op.find("score") >= 0:
		v += sim._ai_score_skill_value(s)
	if op.find("spawn") >= 0:
		v += 2.0 * float(n)
	return v




static func _ai_unit_skill_tap_cost(sim: Variant, s: int, u: Dictionary, bf: int) -> float:
	var v: Variant = 0.4 + minf(1.2, float(sim._eff_might(u)) * 0.25)
	if bf >= 0 and int(sim.control[bf]) == s and sim.units_in_bf(1 - s, bf).is_empty():
		v += 0.4
	return v




static func _ai_unit_skill_action(sim: Variant, s: int) -> Dictionary:
	var best: Dictionary = {}
	var best_v: Variant = sim.AI_UNIT_SKILL_MIN
	for u in sim.units:
		if int(u["side"]) != s:
			continue
		var uid = int(u["uid"])
		var entries: Variant = sim.unit_skill_entries(uid, s)
		for si in range(entries.size()):
			var sk: Dictionary = entries[si]
			var v: Variant = sim._ai_unit_skill_value(s, uid, sk)
			if v >= best_v:
				best_v = v
				best = {"type": "unit_skill", "uid": uid,
					"cid": String(u.get("cid", "")), "si": si,
					"skill": sk.duplicate(true)}
	return best




static func _ai_empower_action(sim: Variant, s: int) -> Dictionary:
	var best_uid = -1
	var best_gear_uid = -1
	var best_v = 0.0
	for u in sim.units:
		if int(u["side"]) != s:
			continue
		if sim.empower_block_reason(s, u) != "":
			continue
		var kw: Variant = sim.kw_of(u)
		var emp: Dictionary = kw.get("on_empowered", {})
		var bf: Variant = sim.bf_of(int(u["col"]), int(u["row"]))
		var in_fight: Variant = bf >= 0 and not sim.units_in_bf(1 - s, bf).is_empty()
		var can_attack = false
		if not bool(u.get("exhausted", false)):
			for t in sim.reachable(int(u["uid"])):
				if bool((t as Dictionary).get("attack", false)):
					can_attack = true
					break
		var fighter = in_fight or can_attack
		var v = 0.0
		# 战力提升：能打架时按 2 倍估值（直接改变战斗结果），否则只算一点防守。
		var mg = int(emp.get("might_plus", 0)) + int(emp.get("might_per_empower", 0))
		if mg > 0:
			v += float(mg) * (2.0 if fighter else 0.5)
		if int(emp.get("assault", 0)) > 0 and fighter:
			v += float(emp["assault"])
		if bool(emp.get("wander", false)) and can_attack:
			v += 1.5
		if bool(emp.get("spell_shield", false)) or int(emp.get("spell_shield_n", 0)) > 0:
			v += 2.0
		var dfn = int(emp.get("defender", 0)) + int(emp.get("bulwark_n", 0))
		if dfn > 0:
			v += 1.5 if fighter else 0.5
		# 内瑟斯：已强化后征服 → 额外 1 分（直接改变胜负，价值接近一张顶牌）。
		var cb_emp = int(emp.get("on_conquer_bonus_score", 0))
		if cb_emp > 0 and fighter:
			v += 8.0 * float(cb_emp)
		# 达到下一次强化的关键阈值（凯尔第 3 次 → 法盾3+游走）。
		var atmap: Dictionary = kw.get("on_empower_at", {})
		var next_n = int(u.get("empowered", 0)) + 1
		if atmap.has(str(next_n)):
			var ad: Dictionary = atmap[str(next_n)]
			if bool(ad.get("wander", false)):
				v += 2.0
			if int(ad.get("spell_shield_n", 0)) > 0:
				v += 2.5
			if int(ad.get("might_plus", 0)) > 0:
				v += float(ad["might_plus"]) * 2.0
		for op_v in (emp.get("on_empower_op", []) as Array):
			var op: Dictionary = op_v
			match String(op.get("op", "")):
				"draw":
					v += 3.0
				"damage":
					v += 2.5
				"destroy", "banish_unit":
					v += 4.0
				"ready_unit", "trash_play_unit_free":
					v += 2.5
				"burn_opponent":
					v += 3.0
				_:
					v += 1.0
		if v <= 0.0:
			continue
		var cost: Variant = sim.empower_cost_of(kw, s, u)
		var ce = 0.0
		if cost.has("either"):
			ce = 1e9
			for o_v in (cost["either"] as Array):
				var o: Dictionary = o_v
				ce = minf(ce, float(int(o.get("energy", 0)))
					+ 1.2 * float(int(o.get("power", 0))))
		else:
			ce = float(int(cost.get("energy", 0))) + 1.2 * float(int(cost.get("power", 0)))
		if bool(cost.get("destroy_ally", false)):
			ce += 3.0
		if int(cost.get("discard_hand", 0)) > 0 or int(cost.get("discard_spell", 0)) > 0:
			ce += 1.5
		if v >= maxf(1.0, ce * 0.8) and v > best_v:
			best_v = v
			best_uid = int(u["uid"])
			best_gear_uid = -1
	# 装备 [强化]：光环战力/解锁主动技/一次性效果。装备不参与战斗，估值更保守。
	for g in (sim.gear[s] as Array):
		var gd: Dictionary = g
		if sim.empower_block_reason(s, gd) != "":
			continue
		var gkw: Variant = sim.kw_of(gd)
		var gemp: Dictionary = gkw.get("on_empowered", {})
		var gv = float(int(gemp.get("might_plus", 0))) * 2.0
		var aura = int(gemp.get("aura_might_plus", 0))
		if aura > 0:
			gv += float(aura) * float(maxi(1, mini(4, sim.units.size()))) * 1.5
		for op_g in (gemp.get("on_empower_op", []) as Array):
			var og: Dictionary = op_g
			match String(og.get("op", "")):
				"draw":
					gv += 3.0
				"damage":
					gv += 2.5
				"destroy", "banish_unit":
					gv += 4.0
				_:
					gv += 1.0
		# 可疑之书 / 发光石：已强化才解锁 [T] 主动技。
		if not (gkw.get("gear_t", {}) as Dictionary).is_empty():
			gv += 2.5
		if gv <= 0.0:
			continue
		var gcost: Variant = sim.empower_cost_of(gkw, s, gd)
		var gce = float(int(gcost.get("energy", 0))) \
			+ 1.2 * float(int(gcost.get("power", 0)))
		if gcost.has("either"):
			gce = 1e9
			for o_g2 in (gcost["either"] as Array):
				var og2: Dictionary = o_g2
				gce = minf(gce, float(int(og2.get("energy", 0)))
					+ 1.2 * float(int(og2.get("power", 0))))
		if gv >= maxf(1.0, gce * 0.8) and gv > best_v:
			best_v = gv
			best_uid = -1
			best_gear_uid = int(gd.get("uid", -1))
	if best_gear_uid >= 0:
		return {"type": "empower", "guid": best_gear_uid}
	if best_uid >= 0:
		return {"type": "empower", "uid": best_uid}
	return {}


