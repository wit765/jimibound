extends RefCounted
## BattleAiSkillEval（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _ai_draw_skill_value(sim: Variant, s: int, n: int) -> float:
	var room: Variant = 12 - (sim.ps[s]["hand"] as Array).size()
	var deck_n: Variant = (sim.ps[s]["deck"] as Array).size()
	var eff = mini(maxi(1, n), maxi(0, mini(room, deck_n)))
	return float(eff) * 5.0




static func _ai_score_skill_value(sim: Variant, s: int) -> float:
	var need: Variant = sim.win_score() - int(sim.ps[s]["score"])
	if need <= 1:
		return 60.0
	if int(sim.ps[1 - s]["score"]) >= sim.win_score() - 2:
		return 35.0
	return 18.0




static func _ai_damage_skill_value(sim: Variant, s: int, n: int, bf_only: bool) -> float:
	if n <= 0:
		return 0.0
	var best = 0.0
	for e in sim._spell_targets(s, bf_only, 0, "enemy"):
		var em: Variant = sim._eff_might(e)
		var after = em - int(e.get("damage", 0)) - n
		if after <= 0:
			best = maxf(best, sim._damage_kill_value(e))
		else:
			best = maxf(best, float(n) * 0.5)
	return best




static func _ai_buff_skill_value(sim: Variant, s: int, n: int) -> float:
	var best = 0.0
	for mu in sim.units:
		if int(mu["side"]) != s:
			continue
		var b: Variant = sim.bf_of(int(mu["col"]), int(mu["row"]))
		var mv = float(n) * 1.2
		if b >= 0:
			mv += 1.5
			if not sim.units_in_bf(1 - s, b).is_empty():
				mv += float(n) * 0.6
		if bool(mu.get("exhausted", false)):
			mv -= 1.0
		best = maxf(best, mv)
	return best




static func _ai_self_buff_value(sim: Variant, s: int, u: Dictionary, n: int, bf: int, foe_bf: int) -> float:
	var v = float(n) * 1.2
	if bf >= 0:
		v += 1.0
		if foe_bf > 0:
			v += float(n) * 0.5
	if bool(u.get("exhausted", false)):
		v -= 1.0
	return v




static func _ai_resource_gain_value(sim: Variant, s: int, energy: int, power: int) -> float:
	var v = float(energy) * 1.0 + float(power) * 1.5
	# 手里没牌可花时，资源只值一点点（留到以后）。
	if (sim.ps[s]["hand"] as Array).is_empty():
		v *= 0.35
	return v




static func _ai_hand_has_spell(sim: Variant, s: int) -> bool:
	for hc in (sim.ps[s]["hand"] as Array):
		if sim.is_spell(String(hc)):
			return true
	return false




static func _ai_stun_skill_value(sim: Variant, s: int) -> float:
	var best = 0.0
	for e in sim._spell_targets(s, false, 0, "enemy"):
		best = maxf(best, sim._debuff_fight_value(s, e, 0, true))
	return best




static func _ai_riven_skill_value(sim: Variant, s: int) -> float:
	var active_min = 999
	var ex_max = -1
	for mu in sim.units:
		if int(mu["side"]) != s:
			continue
		var m: Variant = sim._eff_might(mu)
		if bool(mu.get("exhausted", false)):
			ex_max = maxi(ex_max, m)
		else:
			active_min = mini(active_min, m)
	if ex_max < 0 or active_min >= 999:
		return 0.0
	return 1.5 + maxf(0.0, float(ex_max - active_min)) * 1.5




static func _ai_udyr_skill_value(sim: Variant, s: int, u: Dictionary) -> float:
	if int(u.get("gain", 0)) <= 0:
		return 0.0
	var best = 0.0
	for m in sim._udyr_modes_left(u):
		match String(m):
			"damage":
				best = maxf(best, sim._ai_damage_skill_value(s, 2, true))
			"stun":
				best = maxf(best, sim._ai_stun_skill_value(s))
			"ready":
				if bool(u.get("exhausted", false)):
					best = maxf(best, 2.0 + float(sim._eff_might(u)) * 0.4)
			"wander":
				best = maxf(best, 2.0)
	return best




static func _ai_ekko_recall_value(sim: Variant, s: int, u: Dictionary) -> float:
	var hand: Array = sim.ps[s]["hand"]
	if hand.is_empty():
		return -1.0
	var bf: Variant = sim.bf_of(int(u["col"]), int(u["row"]))
	var v = 2.5
	if bf >= 0:
		var mine = 0
		var foe = 0
		for mu in sim.units_in_bf(s, bf):
			mine += sim._eff_might(mu)
		for fu in sim.units_in_bf(1 - s, bf):
			foe += sim._eff_might(fu)
		if foe > mine:
			v += 6.0   # 打不过：退回基地保单位并刷新
		elif foe == 0 and int(sim.control[bf]) == s:
			v -= 2.5   # 放弃无争夺的据守点不划算
	else:
		v += 1.0       # 已在基地，重打主要用来刷新
	# FAQ 17：重打后的新实例 owner 不变（被夺单位仍归原主），这是可控收益。
	if sim.unit_owner(u) != s:
		v += 1.5
	var low = 1.0e30
	for hc in hand:
		low = minf(low, sim.ai_discard_value(s, String(hc)))
	return v - low * 1.2




static func _ai_bounce_ally_value(sim: Variant, s: int) -> float:
	var best = -1.0
	for mu in sim.units:
		if int(mu["side"]) != s:
			continue
		var m: Variant = sim._eff_might(mu)
		var bf: Variant = sim.bf_of(int(mu["col"]), int(mu["row"]))
		var free_m = 0
		for hc in (sim.ps[s]["hand"] as Array):
			var c: Dictionary = sim.cards.get(String(hc), {})
			if sim.primary_type(c) == sim.CT_UNIT and int(c.get("might", 0)) < m:
				free_m = maxi(free_m, int(c.get("might", 0)))
		if free_m <= 0:
			continue
		var save = 0
		if bf >= 0:
			var foe = 0
			for fu in sim.units_in_bf(1 - s, bf):
				foe += sim._eff_might(fu)
			if foe > m:
				save = m   # 打不过：回手等于保下这个单位
		best = maxf(best, float(free_m + save) - float(m) * 0.6)
	return best




static func _ai_force_move_value(sim: Variant, s: int, bf: int) -> float:
	if bf < 0:
		return 0.0
	var mine = 0
	for mu in sim.units_in_bf(s, bf):
		mine += sim._eff_might(mu)
	var best = 0
	for e in sim.units:
		if int(e["side"]) == s:
			continue
		if sim.bf_of(int(e["col"]), int(e["row"])) == bf:
			continue
		if mine >= sim._eff_might(e):
			best = maxi(best, sim._eff_might(e))
	return 2.0 + float(best) * 0.5 if best > 0 else 0.0




static func _ai_sacrifice_gain_power_value(sim: Variant, s: int, uid: int) -> float:
	return sim.BATTLE_AI_SKILL._ai_sacrifice_gain_power_value(sim, s, uid)


static func _ai_unknown_skill_value(sim: Variant, s: int, op: String, n: int,
		u: Dictionary, bf: int, foe_bf: int) -> float:
	return sim.BATTLE_AI_SKILL._ai_unknown_skill_value(sim, s, op, n, u, bf, foe_bf)


static func _ai_unit_skill_tap_cost(sim: Variant, s: int, u: Dictionary, bf: int) -> float:
	return sim.BATTLE_AI_SKILL._ai_unit_skill_tap_cost(sim, s, u, bf)


static func _ai_unit_skill_action(sim: Variant, s: int) -> Dictionary:
	return sim.BATTLE_AI_SKILL._ai_unit_skill_action(sim, s)


static func _ai_empower_action(sim: Variant, s: int) -> Dictionary:
	return sim.BATTLE_AI_SKILL._ai_empower_action(sim, s)
