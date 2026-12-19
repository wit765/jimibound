extends RefCounted
## BattleAiMisc（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _weakest_enemy_might(sim: Variant, s: int) -> int:
	var v = 999
	for u in sim.units:
		if int(u["side"]) == s:
			continue
		v = mini(v, sim._eff_might(u))
	return v




static func _each_player_destroy_gain(sim: Variant, s: int) -> float:
	var own_min: Dictionary = {}
	var foe_min: Dictionary = {}
	for u in sim.units:
		if int(u["side"]) == s:
			if own_min.is_empty() or sim._eff_might(u) < sim._eff_might(own_min):
				own_min = u
		else:
			if foe_min.is_empty() or sim._eff_might(u) < sim._eff_might(foe_min):
				foe_min = u
	if foe_min.is_empty():
		return -99.0
	var own_v: Variant = sim._eff_might(own_min) if not own_min.is_empty() else 0
	var gain: Variant = float(sim._eff_might(foe_min) - own_v)
	# 若对手该单位是其控制的战场上的唯一守军，摧毁它还能逼掉控制权 → 小幅加分。
	# 但只有在交换本身不亏时才加分（旧实现按「免费摧毁敌方单位」估值，过于乐观）。
	var fb: Variant = sim.bf_of(int(foe_min["col"]), int(foe_min["row"]))
	if gain >= 0.0 and fb >= 0 and int(sim.control[fb]) == 1 - s \
			and sim.units_in_bf(1 - s, fb).size() == 1:
		gain += 1.0
	return gain




static func _ai_spell_kill_cover(sim: Variant, s: int, cid: String) -> int:
	var sp: Dictionary = sim.spell_of(cid)
	if sp.is_empty():
		return 0
	var budget = 0
	var bf_only = false
	var max_might = 0
	for op_v in (sp.get("ops", []) as Array):
		var op: Dictionary = op_v
		if String(op.get("op", "")) != "damage":
			continue
		budget += int(op.get("n", 0)) * maxi(1, int(op.get("shots", 1)))
		bf_only = bf_only or bool(op.get("bf_only", false))
		max_might = maxi(max_might, int(op.get("max_might", 0)))
	if budget <= 0:
		return 0
	var need: Array = []
	for u in sim._spell_targets(s, bf_only, max_might, "enemy"):
		var left: Variant = sim._eff_might(u) - int(u.get("damage", 0))
		if left > 0:
			need.append(left)
	need.sort()
	var kills = 0
	for left_v in need:
		if budget < int(left_v):
			break
		budget -= int(left_v)
		kills += 1
	return kills




static func _ai_spell_action(sim: Variant, s: int, hi: int) -> Dictionary:
	return sim.BATTLE_AI_SPELL._ai_spell_action(sim, s, hi)


static func _ai_comet_combo_pick(sim: Variant, s: int) -> Dictionary:
	return sim.BATTLE_AI_SPELL._ai_comet_combo_pick(sim, s)


static func _ai_comet_swap_pick(sim: Variant, s: int, src_uid: int) -> Dictionary:
	return sim.BATTLE_AI_SPELL._ai_comet_swap_pick(sim, s, src_uid)


static func move_is_suicidal(sim: Variant, s: int, a: Dictionary) -> bool:
	if String(a.get("type", "")) != "move":
		return false
	var u: Variant = sim.unit_by_id(int(a.get("uid", -1)))
	if u.is_empty() or int(u["side"]) != s:
		return false
	var c = int(a.get("c", a.get("col", -1)))
	var r = int(a.get("r", a.get("row", -1)))
	var bf: Variant = sim.bf_of(c, r)
	if bf < 0:
		return false
	var mine: Variant = sim._eff_might(u)
	# 卡兹克：敌方落单时进攻/防守 +[S]；规划期按补正后的战力判断是否送死。
	var kse_m: Dictionary = sim.eff_of(String(u.get("cid", ""))).get(
		"on_attack_defend_solo_enemy", {})
	if not kse_m.is_empty() and sim.units_in_bf(1 - s, bf).size() == 1:
		mine += int(kse_m.get("buff_s", 0))
	for x in sim.units_in_bf(s, bf):
		if int(x["uid"]) != int(u["uid"]):
			mine += sim._eff_might(x)
	var foe = 0
	for x in sim.units_in_bf(1 - s, bf):
		foe += sim._eff_might(x)
	if foe <= 0:
		return false
	if mine >= foe:
		return false
	# 打不过但能拿分？拿不到（控制权不会因送死转移）→ 仍是自杀。
	return true




static func _ai_opp_hero_soon(sim: Variant, s: int) -> bool:
	if bool(sim.hero_played[1 - s]):
		return false
	var hs: Dictionary = sim.hero_for_side(1 - s)
	var cid = String(hs.get("id", ""))
	if cid == "" or not sim.cards.has(cid):
		return false
	return int((sim.cards[cid] as Dictionary).get("energy", 99)) <= 3




static func _is_enemy_hero_unit(sim: Variant, u: Dictionary, s: int) -> bool:
	var hs: Dictionary = sim.hero_for_side(1 - s)
	var hcid = String(hs.get("id", ""))
	return hcid != "" and String(u.get("cid", "")) == hcid




static func _ai_void_rush_value(sim: Variant, s: int) -> float:
	var best = 0.0
	for u in sim.units:
		if int(u["side"]) != s:
			continue
		var um: Variant = sim._eff_might(u)
		var cur: Variant = sim.bf_of(int(u["col"]), int(u["row"]))
		for b in range(3 if sim.pit_active else 2):
			if b == cur:
				continue
			var mine = 0
			var foes = 0
			for mu in sim.units_in_bf(s, b):
				mine += sim._eff_might(mu)
			for fu in sim.units_in_bf(1 - s, b):
				foes += sim._eff_might(fu)
			if foes == 0 and int(sim.control[b]) != s:
				best = maxf(best, 10.0)
			elif mine + um > foes and int(sim.control[b]) != s:
				best = maxf(best, 9.0)
	return best




static func _ai_moon_fall_bf_value(sim: Variant, s: int, b: int) -> float:
	if b < 0:
		return 0.0
	var mine = 0
	var mine_n = 0
	for u in sim.units_in_bf(s, b):
		mine += sim._eff_might(u)
		mine_n += 1
	if mine_n <= 0:
		return 0.0
	var foe = 0
	var foe_after = 0
	var foe_n = 0
	for u in sim.units_in_bf(1 - s, b):
		var m: Variant = sim._eff_might(u)
		foe += m
		# 战力下限 1：-2 不会把单位减成负战力。
		foe_after += maxi(1, m - 2)
		foe_n += 1
	if foe_n <= 0:
		return 0.0
	var reduction = foe - foe_after
	var v = float(reduction) * 3.0
	if mine > foe + 3:
		# 已经稳赢：这张牌的收益只是锦上添花。
		v -= 20.0
	elif mine <= foe and mine >= foe_after:
		# 从「打不过/打平」翻成「打得过」：月之降临的正确用法。
		v += 40.0
		if int(sim.control[b]) != s:
			v += 15.0
	elif mine < foe_after:
		# 削完还是打不过：只能当防守减伤，价值减半。
		v *= 0.6
	# 当前正在这处战场对决，或此处还有活跃单位能打 → 削减立即兑现。
	var live: Variant = int(sim.pending_combat_showdown.get("bf", -1)) == b
	if not live:
		for u in sim.units_in_bf(s, b):
			if not bool(u.get("exhausted", false)):
				live = true
				break
	if not live:
		v *= 0.5
	return v




static func _ai_moon_fall_value(sim: Variant, s: int, only_bf: int = -1) -> float:
	if only_bf >= 0:
		return sim._ai_moon_fall_bf_value(s, only_bf)
	var best = 0.0
	for b in range(3 if sim.pit_active else 2):
		best = maxf(best, sim._ai_moon_fall_bf_value(s, b))
	return best




static func _ai_moon_fall_bf(sim: Variant, s: int) -> int:
	var best_b = -1
	var best_v = 0.0
	for b in range(3 if sim.pit_active else 2):
		var v: Variant = sim._ai_moon_fall_bf_value(s, b)
		if v > best_v:
			best_v = v
			best_b = b
	return best_b




static func _ai_moon_fall_chain_pick(sim: Variant, s: int, opts: Array) -> int:
	var pk: Variant = String(sim.pending_target.get("pick_kind", ""))
	if pk == "bf":
		var best_i = 0
		var best_v = -1.0e30
		for i in range(opts.size()):
			var b = int(opts[i])
			var v: Variant = sim._ai_moon_fall_bf_value(s, b)
			if v > best_v:
				best_v = v
				best_i = i
		return best_i
	# optional_unit：opts[0] = -1（不移动）；后面是敌方 uid。
	var chosen_bf = -1
	var ch: Array = sim.pick_chain.get("choices", [])
	if not ch.is_empty() and typeof(ch[0]) == TYPE_INT:
		chosen_bf = int(ch[0])
	var best_i = 0
	var best_v = 0.0
	for i in range(1, opts.size()):
		var u: Variant = sim.unit_by_id(int(opts[i]))
		if u.is_empty():
			continue
		var ub: Variant = sim.bf_of(int(u["col"]), int(u["row"]))
		if ub >= 0 and ub == chosen_bf:
			continue   # 已经在该战场，拉入等于没拉
		var v = 0.0
		# 拉走对手唯一据守点上的单位 → 对手下个开始阶段少 1 分。
		if ub >= 0 and int(sim.control[ub]) == 1 - s:
			var only = true
			for x in sim.units_in_bf(1 - s, ub):
				if int(x["uid"]) != int(u["uid"]):
					only = false
					break
			if only:
				v += 25.0
		# 拉进我方战场后，它仍是敌方总战力（只是被 -2），白送目标要扣分。
		v -= float(maxi(0, sim._eff_might(u) - 2)) * 2.0
		if v > best_v:
			best_v = v
			best_i = i
	return best_i


