extends RefCounted
## BattleAiDeploy（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _ai_establish(sim: Variant, s: int) -> bool:
	if sim.units_in_bf(s, 0).size() + sim.units_in_bf(s, 1).size() >= 2:
		return false
	var hand: Array = sim.ps[s]["hand"]
	for i in range(hand.size()):
		var cid = String(hand[i])
		var cd: Dictionary = sim.cards.get(cid, {})
		if not sim.is_spell(cid) and sim.primary_type(cd) == sim.CT_UNIT and sim.can_play_for(s, cid):
			return true
	return false




static func _ai_legion_setup(sim: Variant, s: int, allow_non_unit: bool = true) -> Dictionary:
	if int(sim.plays_this_turn[s]) > 0 or sim.winner != -1 or String(sim.phase) != "MAIN":
		return {}
	var hand: Array = sim.ps[s]["hand"]
	var ready: Variant = sim.ready_runes(s)
	# 1) 找收益最大的「未激活鼓舞减费」单位（减费 × 战力）。
	var leg_hi = -1
	var leg_disc = 0
	var leg_might = 0
	var leg_base = 0
	for i in range(hand.size()):
		var cid = String(hand[i])
		var c: Dictionary = sim.cards.get(cid, {})
		if sim.primary_type(c) != sim.CT_UNIT or not sim.can_play_for(s, cid):
			continue
		var eff: Dictionary = sim.eff_of(cid)
		var cr = int(eff.get("cost_reduce", 0))
		if cr <= 0 or not bool(eff.get("require_earlier_play", false)):
			continue
		var base = int(c.get("energy", 0))
		# 已被其他来源减过费 → 鼓舞不再是这回合的主要收益来源
		if sim.unit_energy_cost(s, cid) < base:
			continue
		var m = int(c.get("might", 0))
		if leg_hi < 0 or cr * maxi(1, m) > leg_disc * maxi(1, leg_might):
			leg_hi = i
			leg_disc = cr
			leg_might = m
			leg_base = base
	if leg_hi < 0:
		return {}
	var leg_cost = maxi(0, leg_base - leg_disc)
	if leg_cost > ready:
		return {}
	# 2) 找一张「本来也值得打」的其他牌做序曲，且两张一起付得起。
	var best: Dictionary = {}
	var best_v = -1e30
	for i in range(hand.size()):
		if i == leg_hi:
			continue
		var cid = String(hand[i])
		var c: Dictionary = sim.cards.get(cid, {})
		if not sim.can_play_for(s, cid):
			continue
		# 另一张同款鼓舞牌自己也不吃减费 → 不能当序曲（会一起裸拍）。
		var ce: Dictionary = sim.eff_of(cid)
		if int(ce.get("cost_reduce", 0)) > 0 \
				and bool(ce.get("require_earlier_play", false)) \
				and sim.unit_energy_cost(s, cid) >= int(c.get("energy", 0)):
			continue
		var ty: Variant = sim.primary_type(c)
		if not allow_non_unit and ty != sim.CT_UNIT:
			continue
		var cost = 0
		var act: Dictionary = {}
		var v = 0.0
		if ty == sim.CT_UNIT:
			cost = sim.unit_energy_cost(s, cid)
			act = {"type": "play", "hi": i, "col": sim._ai_deploy_col(s, c)}
			v = float(int(c.get("might", 0))) / float(maxi(1, cost))
		elif ty == sim.CT_GEAR:
			if not sim._ai_gear_ok(s, cid):
				continue
			cost = int(c.get("energy", 0))
			act = {"type": "gear", "hi": i}
			v = 0.4
		elif sim.is_spell(cid):
			# 只有 AI 本来就想打的法术才算「值得的序曲」，避免为了减费空放。
			var sa: Dictionary = sim._ai_spell_action(s, i)
			if sa.is_empty():
				continue
			cost = int(c.get("energy", 0))
			act = sa
			v = 0.5
		else:
			continue
		if cost + leg_cost > ready:
			continue
		# 同价值时优先便宜序曲（给鼓舞牌留余量）。
		var score = v - float(cost) * 0.05
		if score > best_v:
			best_v = score
			best = act
	return best



static func _ai_fake_unit(sim: Variant, s: int, cid: String, bf: int) -> Dictionary:
	return {"uid": -1, "cid": cid, "side": s,
		"col": sim.RIFT if bf == 2 else sim._first_bf_col(bf),
		"row": sim.BF_ROW, "exhausted": false, "damage": 0, "buff_s": 0,
		"immune": false, "card": sim.cards.get(cid, {}), "empowered": 0}




static func _ai_deploy_land_value(sim: Variant, s: int, cid: String, bf: int) -> float:
	var fc: Dictionary = sim._ai_forecast_combat(s, bf, sim._ai_fake_unit(s, cid, bf))
	if fc.is_empty():
		return 0.0
	if bool(fc.get("conquer", false)):
		var v = 90.0
		if int(sim.control[bf]) != s and not bool(sim.scored.get("%d_%d" % [s, bf], false)):
			v += 60.0
		if int(sim.control[bf]) == 1 - s:
			v += sim._ai_bf_value(bf)
		return v
	var trade = float(fc.get("trade", 0.0))
	return trade * 0.5 if trade > 0.0 else 0.0




static func _ai_deploy_col(sim: Variant, s: int, c: Dictionary) -> int:
	var a = 0
	var b = 0
	var ma = 0
	var mb = 0
	for u in sim.units_in_bf(1 - s, 0):
		a += int(sim._base_card_might(u))
	for u in sim.units_in_bf(1 - s, 1):
		b += int(sim._base_card_might(u))
	for u in sim.units_in_bf(s, 0):
		ma += int(sim._base_card_might(u))
	for u in sim.units_in_bf(s, 1):
		mb += int(sim._base_card_might(u))
	var nm = int(c.get("might", 0))
	# 可落性：己方控制的战场随时增援；[伏击] 单位只能落到有己方（雷恩加尔：或敌方）
	# 单位的战场；其余无主战场落不进去。2026-11-23 战报：AI 让雷恩加尔去 B，
	# 但 B 空场且无主 → 实际落到基地，错过 A 处可 [伏击] 直落的敌方战场。
	var can_land = [false, false]
	var landing_cols = {}
	for cell in sim.open_bf_cells(s, String(c.get("id", ""))):
		var lc = int(cell["c"])
		landing_cols[lc] = true
		var lb: Variant = sim.bf_of(lc, int(cell["r"]))
		if lb >= 0 and lb < 2:
			can_land[lb] = true
	# 局势/分数判断：除了战力余量，还看「能否翻控制拿分」与「是否过度堆已控制的战场」。
	var need: Variant = sim.win_score() - int(sim.ps[s]["score"])
	var v0 = float(ma + nm - a)
	var v1 = float(mb + nm - b)
	# 战场收益：帝柳之林这类有据守收益的战场，铺场时优先往那边挤。
	# 权重减半：部署本身不立刻翻控制，等下一脚进攻才兑现。
	v0 += sim._ai_bf_value(0) * 0.5
	v1 += sim._ai_bf_value(1) * 0.5
	if int(sim.control[0]) != s and ma + nm > a:
		v0 += 3.0
	if int(sim.control[1]) != s and mb + nm > b:
		v1 += 3.0
	if int(sim.control[0]) == s and ma > 0:
		v0 -= 1.0
	if int(sim.control[1]) == s and mb > 0:
		v1 -= 1.0
	if need <= 1:
		if int(sim.control[0]) != s and ma + nm > a:
			v0 += 5.0
		if int(sim.control[1]) != s and mb + nm > b:
			v1 += 5.0
	# 雷恩加尔式「堆叠」：优先把新单位铺到己方最强单位所在战场，
	# 便于继续加增益/活跃后由那个单位进攻（用户口径 2026-11-25）。
	if sim.DeckAI.stack_units(sim, s):
		var tall_bf = -1
		var tall_m = -1
		for tb in [0, 1]:
			for tu in sim.units_in_bf(s, tb):
				var tm: Variant = sim._eff_might(tu)
				if tm > tall_m:
					tall_m = tm
					tall_bf = tb
		if tall_bf == 0:
			v0 += 2.0
		elif tall_bf == 1:
			v1 += 2.0
	# 落不了地 → 与「留在基地」同价（0）：不能让想去的战场白拿收益。
	# 落到有敌军的战场 = 立刻开战，打不过（含平手）同样按基地估值，避免白送单位。
	# 守军按 defending 身份算，否则会漏掉 [坚守] / 无极剑圣独守 +2。
	var base_v = 0.0
	var bad0: Variant = a > 0 and ma + nm <= sim._ai_def_sum(1 - s, 0, a)
	var bad1: Variant = b > 0 and mb + nm <= sim._ai_def_sum(1 - s, 1, b)
	if sim._heur_v(s) >= 2:
		# v2：有敌军的战场直接按真伤预测估值（部署会立刻开战）。
		var cid_dep = String(c.get("id", ""))
		if a > 0 and can_land[0]:
			v0 = sim._ai_deploy_land_value(s, cid_dep, 0)
			bad0 = false
		if b > 0 and can_land[1]:
			v1 = sim._ai_deploy_land_value(s, cid_dep, 1)
			bad1 = false
	# 卡组铺场纪律：无极剑圣「独守 +2」——已有一名友方且无敌军的战场不再叠人。
	v0 += sim.DeckAI.deploy_bias(sim, s, 0)
	v1 += sim.DeckAI.deploy_bias(sim, s, 1)
	if not can_land[0] or bad0:
		v0 = base_v
	if not can_land[1] or bad1:
		v1 = base_v
	if v0 <= base_v and v1 <= base_v:
		return sim._ai_base_only_col(s, landing_cols)
	var target = 0 if v0 >= v1 else 1
	# 落岩之径这类「单位无法被打出到此处」的战场不能作为直接部署目标，
	# 否则 play_card 会静默回落到基地，白白浪费 [伏击] 直落另一侧的机会。
	if sim.unit_play_banned_at(target) and not sim.unit_play_banned_at(1 - target):
		target = 1 - target
	return 1 if target == 0 else 5


## [反应]/[伏击] 单位在主阶段是否应该留手（不要先拍基地）：
##   · 能在战斗响应窗打到「有敌方单位的战场」（deploy_attacking_bf / vanguard_enemy_bf），
##     或能 [伏击] 到有己方单位的战场（vanguard）；
##   · 场上已有敌方单位，且己方已有单位（能进攻/防守）或手里还有别的单位可先出。
## 空场不硬留：没有单位时先按正常节奏铺场。
static func _ai_hold_react_unit(sim: Variant, s: int, cid: String) -> bool:
	var eff: Dictionary = sim.eff_of(cid)
	var attacking := bool(eff.get("deploy_attacking_bf", false))
	var enemy_bf := bool(eff.get("vanguard_enemy_bf", false)) or attacking
	var own_bf := bool(eff.get("vanguard", false)) or attacking
	if not (attacking or enemy_bf or own_bf):
		return false
	var has_foe_bf := false
	var has_own_bf := false
	for bf in range(3 if sim.pit_active else 2):
		if not sim.units_in_bf(1 - s, bf).is_empty():
			has_foe_bf = true
		if not sim.units_in_bf(s, bf).is_empty():
			has_own_bf = true
	# 反应落点必须存在：
	#   attacking：要打到正在进攻的战场 → 本回合得有敌方战场可打；
	#   vanguard_enemy_bf：敌方战场即可；
	#   vanguard：己方已控制的战场（有友军）。
	if (attacking or enemy_bf) and not has_foe_bf:
		return false
	if own_bf and not has_own_bf and not has_foe_bf:
		return false
	# 己方已有单位（可进攻/防守），或手里还有别的可打单位；空场先铺。
	var has_ally := false
	for u in sim.units:
		if int(u["side"]) == s:
			has_ally = true
			break
	return has_ally or sim._hand_has_other_unit(s, cid)


## 英雄槽的「直接落战场」候选：反应/伏击英雄按 _ai_deploy_col 的评分
## 落到有敌方单位的战场（会立刻开战），而不是一律先拍基地。
## 只在该战场确实有敌方单位时返回；打不过时 _ai_deploy_col 会回基地。
static func _ai_hero_deploy(sim: Variant, s: int) -> Dictionary:
	if sim.hero_block_reason(s) != "":
		return {}
	var hs: Dictionary = sim.hero_for_side(s)
	var cid := String(hs.get("id", ""))
	if cid == "" or not sim._is_react_unit_card(cid):
		return {}
	var c: Dictionary = sim.cards.get(cid, {})
	if c.is_empty():
		return {}
	var col: int = _ai_deploy_col(sim, s, c)
	var bf: int = sim.unit_play_landing_bf(s, cid, col)
	if bf < 0:
		return {}
	# 只在「打到有敌方单位的战场」时拆基地；增援己方空战场交给普通节奏。
	if sim.units_in_bf(1 - s, bf).is_empty():
		return {}
	return {"type": "hero", "col": col, "row": sim.BF_ROW}


static func _ai_def_sum(sim: Variant, side: int, bf: int, base_sum: int) -> int:
	if base_sum <= 0:
		return 0
	var t = 0
	for u in sim.units_in_bf(side, bf):
		t += sim._ai_defender_might(u)
	return t




static func _ai_base_only_col(sim: Variant, s: int, landing_cols: Dictionary) -> int:
	for cc in range(sim.W):
		if cc == sim.RIFT:
			continue
		if landing_cols.has(cc):
			continue
		if sim.units_at(cc, sim.DEPLOY[s]).is_empty():
			return cc
	# 极端情况：所有基地空列都是可落点 → 用中缝列强制基地（bf_of 对基地行不看中缝）。
	return sim.RIFT




static func _ai_harpoon_worth(sim: Variant, s: int) -> bool:
	# 海兽钓钩主要拿「映像」当祭品（0[S]、瞬息、可弃）——优先按镜像计算可钓战力。
	var low = 999
	for u in sim.units:
		if int(u["side"]) != s:
			continue
		if bool(u.get("legend_mirror", false)):
			low = sim._eff_might(u)
			break
		low = mini(low, sim._eff_might(u))
	if low == 999:
		return false
	var deck: Array = sim.ps[s]["deck"]
	for i in range(mini(5, deck.size())):
		var c: Dictionary = sim.cards.get(String(deck[deck.size() - 1 - i]), {})
		if sim.primary_type(c) == sim.CT_UNIT and int(c.get("might", 0)) <= low + 1:
			return true
	return false




static func _legend_t_resource_scope(sim: Variant, s: int) -> String:
	for op_v in (sim._legend_t_def_for(s).get("ops", []) as Array):
		var opd: Dictionary = op_v
		if String(opd.get("op", "")) != "resource":
			continue
		if bool(opd.get("gear_only", false)):
			return "gear"
		if bool(opd.get("unit_only", false)):
			return "unit"
		if bool(opd.get("spell_only", false)):
			return "spell"
		return "any"
	return ""




static func _ai_card_wants_power(sim: Variant, s: int, kind: String) -> bool:
	var has_ally = false
	for u in sim.units:
		if int(u["side"]) == s:
			has_ally = true
			break
	var energy: Variant = sim.available_energy(s)
	for cid_v in (sim.ps[s]["hand"] as Array):
		var cid = String(cid_v)
		var cd: Dictionary = sim.cards.get(cid, {})
		if cd.is_empty():
			continue
		var ctyp: Variant = sim.primary_type(cd)
		match kind:
			"spell":
				if not sim.is_spell(cid):
					continue
				var se: Dictionary = sim.eff_of(cid)
				# [迅捷]/[反应] 法术留给对手回合再付，此刻不要把传奇横置掉。
				if bool(se.get("quick", false)) or bool(se.get("reaction", false)):
					continue
				if int(cd.get("energy", 0)) > energy:
					continue
			"unit":
				if ctyp != sim.CT_UNIT:
					continue
				if int(cd.get("energy", 0)) > energy:
					continue
			"gear":
				if ctyp != sim.CT_GEAR:
					continue
				var geff: Dictionary = sim.eff_of(cid)
				# 自伤型装备 AI 本来就不会打（与 _ai_gear_ok 同口径）。
				if bool(geff.get("skip_draw", false)):
					continue
				var self_harm = false
				for op in (geff.get("on_play", []) as Array):
					var opn = String((op as Dictionary).get("op", ""))
					if opn == "banish_hand_and_trash" \
							or (opn == "burn" and String((op as Dictionary).get("target", "")) == "self"):
						self_harm = true
						break
				if self_harm:
					continue
				# 装配要有己方单位；打不起能量费的也轮不到 [A] 出手。
				if not has_ally or int(cd.get("energy", 0)) > energy:
					continue
				# 装配费 [C] 才是这笔 [A] 的主要去处（血手/三相之力/残暴之力）。
				if int((geff.get("equip_cost", {}) as Dictionary).get("power", 0)) > 0:
					return true
			_:
				continue
		if int(cd.get("power", 0)) > 0:
			return true
	return false




static func _ai_wants_legend_t(sim: Variant, s: int) -> bool:
	# 虚空掠夺者：经验没有别的去处，够 1 点就花（[增益]）；
	# 2 点且卡兹克有被击杀风险时，_activate_khazix_t 会优先用 2 点撤回基地。
	# 旧实现走通用 t.ops 判定，而这张传奇是 special="khazix_t" 没有 ops
	# → AI 永远不发动传奇 [T]，BC 老师也学不到「赢团后换增益」的螳螂节奏。
	if String(sim.legend_def_for(s).get("special", "")) == "khazix_t":
		return int(sim.xp[s]) >= 1 and not sim.units.is_empty()
	# 铁铠冥魂（rad-170，rad-143 异画按名字折算）：RAD 专用反应型 [T]，
	# 没有 t def。废牌堆有单位/装备、且手里有缺符能的单位/装备要打时，
	# 主动放逐换限定符能；否则 AI 永远轮不到这张传奇。
	if sim._legend_is("rad-170-167", s):
		if sim.legend_t_block_reason(s) != "":
			return false
		if not (sim._ai_card_wants_power(s, "unit") or sim._ai_card_wants_power(s, "gear")):
			return false
		for tc in (sim.ps[s]["trash"] as Array):
			var mpt: Variant = sim.primary_type(sim.cards.get(String(tc), {}))
			if mpt == sim.CT_UNIT or mpt == sim.CT_GEAR:
				return true
		return false
	var t: Dictionary = sim._legend_t_def_for(s)
	if t.is_empty():
		return false
	# 条件/费用不满足就不用问（避免 AI 反复尝试空过）。
	if sim.legend_t_block_reason(s) != "":
		return false
	var ops: Array = t.get("ops", []) as Array
	var has_resource = false
	# 资源型 [T] 的用途限定（spell_only / unit_only / gear_only / 通用）。
	var res_any = false
	var res_gear = false
	var res_unit = false
	var res_spell = false
	for op_v in ops:
		var rv: Dictionary = op_v
		if String(rv.get("op", "")) != "resource":
			continue
		has_resource = true
		if bool(rv.get("gear_only", false)):
			res_gear = true
		elif bool(rv.get("unit_only", false)):
			res_unit = true
		elif bool(rv.get("spell_only", false)):
			res_spell = true
		else:
			res_any = true
	if has_resource:
		# 2026-11-25 修：原来这一支只扫「符能法术」，导致山隐之焰（[A] 仅可用于装备）
		# 在手握血手/三相之力/残暴之力/精灵提灯时永远不发动 —— 维护者实测报告。
		# 现在按 op 的用途限定分别看手牌里「本回合真的会打、且还缺符能」的那一类牌。
		if res_any:
			return sim._ai_card_wants_power(s, "spell") or sim._ai_card_wants_power(s, "unit") \
				or sim._ai_card_wants_power(s, "gear")
		if res_spell and sim._ai_card_wants_power(s, "spell"):
			return true
		if res_unit and sim._ai_card_wants_power(s, "unit"):
			return true
		if res_gear and sim._ai_card_wants_power(s, "gear"):
			return true
		return false
	# 非资源型 [T]：按 op 的实际收益判断（费用/条件已由 block_reason 校验）。
	for op_v in ops:
		var opn = String((op_v as Dictionary).get("op", ""))
		match opn:
			"draw", "token", "coin", "channel", "ready_runes", "discard_draw", \
					"spawn_mirror", "bank_banish_spell":
				return true
			"gain_unit", "wander_unit", "bulwark_unit", "assault_unit", \
					"buff_s_unit", "ready_unit":
				if not sim._legend_friendly(s).is_empty():
					return true
			"attach_gear":
				if not sim._legend_friendly(s).is_empty() and not sim._legend_attachable_gear(s).is_empty():
					return true
			"debuff_unit", "damage_enemy":
				if not sim._legend_enemy_unit(s).is_empty():
					return true
			"recall_unit":
				if not sim._legend_friendly(s, true).is_empty():
					return true
			"move_between":
				if not sim._legend_friendly(s).is_empty():
					return true
			"move_base":
				# 卡面要求「处于法术对决中的友方单位」；没有对决时不乱用。
				if not sim.pending_combat_showdown.is_empty() \
						and not sim._legend_friendly(s, true).is_empty():
					return true
			"ready_gear":
				for g in (sim.gear[s] as Array):
					if bool((g as Dictionary).get("exhausted", false)):
						return true
			"hand_teemo":
				for u in sim.units:
					if int(u["side"]) == s and String(u.get("cid", "")) == "ogn-165-298":
						return true
	return false


