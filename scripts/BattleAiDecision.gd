extends RefCounted
## BattleAiDecision（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _ai_establish(sim: Variant, s: int) -> bool:
	return sim.BATTLE_AI_DEPLOY._ai_establish(sim, s)
## [鼓舞] 序曲：手里有「本回合打出过其他牌才减费」的单位时，先用一张便宜牌
## 把它点亮，再打它——避免裸拍吃满费。
## 2026-11-21 18:20 战报：人类先哨兵(2)再新兵(2)，共 4 费两个单位；
## AI 经常先裸拍新兵(4)，第二个单位就付不起了。返回序曲动作；{} = 不介入。


static func _ai_legion_setup(sim: Variant, s: int, allow_non_unit: bool = true) -> Dictionary:
	return sim.BATTLE_AI_DEPLOY._ai_legion_setup(sim, s, allow_non_unit)
## 单位落点：按「己方战力+新单位-敌方战力」的余量选战场（哪边落进去不劣势去哪边）。
## 只有 open_bf_cells 允许的战场才会真的落地；落不了（或落进去必输）的战场按「留在基地」估值，
## 否则 play_card 会静默把单位送回基地，白拿战场/征服分的估值全是假的。
## 规划期的「不在场单位」：预测打出这张牌后的战斗结果。
## uid = -1 → _ai_role_might 不对它做缓存（避免不同假单位串味）。


static func _ai_fake_unit(sim: Variant, s: int, cid: String, bf: int) -> Dictionary:
	return sim.BATTLE_AI_DEPLOY._ai_fake_unit(sim, s, cid, bf)
## v2：部署到「有敌军的战场」的收益（会立刻开战）——按真伤预测判断能否拿下。
## 拿不下但换得划算只给小分；亏本返回 0（与留在基地同价）。


static func _ai_deploy_land_value(sim: Variant, s: int, cid: String, bf: int) -> float:
	return sim.BATTLE_AI_DEPLOY._ai_deploy_land_value(sim, s, cid, bf)


static func _ai_deploy_col(sim: Variant, s: int, c: Dictionary) -> int:
	return sim.BATTLE_AI_DEPLOY._ai_deploy_col(sim, s, c)
## [反应]/[伏击] 单位：本回合有战斗机会时留手，不在主阶段先拍基地。


static func _ai_hold_react_unit(sim: Variant, s: int, cid: String) -> bool:
	return sim.BATTLE_AI_DEPLOY._ai_hold_react_unit(sim, s, cid)
## 英雄槽：反应/伏击英雄直接落到有敌方单位的战场（会立刻开战）。


static func _ai_hero_deploy(sim: Variant, s: int) -> Dictionary:
	return sim.BATTLE_AI_DEPLOY._ai_hero_deploy(sim, s)
## 规划期守军总战力（[坚守] / 无极剑圣独守等只在防守时生效）。
## 没有敌军（base_sum = 0）直接返回 0，避免为每张候选牌都绕开 _eff_might 缓存。


static func _ai_def_sum(sim: Variant, side: int, bf: int, base_sum: int) -> int:
	return sim.BATTLE_AI_DEPLOY._ai_def_sum(sim, side, bf, base_sum)
## 主阶段 play 动作只带 col，play_card 会把能落地的 col 解释成战场落点。
## 想「留在基地」时必须避开所有这些列，否则单位还是会被送进战场。


static func _ai_base_only_col(sim: Variant, s: int, landing_cols: Dictionary) -> int:
	return sim.BATTLE_AI_DEPLOY._ai_base_only_col(sim, s, landing_cols)
## 海兽钓钩：翻顶 5 张里是否有「战力 ≤ 最低友方+1」的单位可供免费打出。
## 没有就不发动，避免白白摧毁一个友方单位。


static func _ai_harpoon_worth(sim: Variant, s: int) -> bool:
	return sim.BATTLE_AI_DEPLOY._ai_harpoon_worth(sim, s)
## AI 是否值得使用资源型传奇 [T]（当前只覆盖「resource」类，卡莎的限法术符能）。
## 资源型传奇 [T] 的用途限定：""（不是资源型）/ "gear" / "unit" / "spell" / "any"。
## 山隐之焰是 "gear"：这笔 [A] 只能付装备/装配，AI 要把它排到「打装备」那一步再发动，
## 别在法术之前横置传奇（否则容易被法术的符能支付顺手花掉）。


static func _legend_t_resource_scope(sim: Variant, s: int) -> String:
	return sim.BATTLE_AI_DEPLOY._legend_t_resource_scope(sim, s)
## 手牌里是否有「本回合 AI 真的会打、且还要付符能」的某一类牌（"spell" / "unit" / "gear"）。
## 资源型传奇 [T] 用：山隐之焰（[A] 仅可用于装备）、荒漠屠夫（限单位）、卡莎（限法术）。
## 只有对应类型的手牌能用上这笔资源时，横置传奇才不亏。


static func _ai_card_wants_power(sim: Variant, s: int, kind: String) -> bool:
	return sim.BATTLE_AI_DEPLOY._ai_card_wants_power(sim, s, kind)


static func _ai_wants_legend_t(sim: Variant, s: int) -> bool:
	return sim.BATTLE_AI_DEPLOY._ai_wants_legend_t(sim, s)
## 单位 [T] 主动技的最低发动门槛（净收益）。低于它只保留在动作空间里
## （枚举只看 >0），启发式不会为了「技能有就放」白花费用/横置。


static func _ai_unit_skill_value(sim: Variant, s: int, uid: int, sk: Dictionary) -> float:
	var u: Variant = sim.unit_by_id(uid)
	if u.is_empty() or int(u["side"]) != s or sk.is_empty():
		return -1.0
	if sim.unit_skill_block_reason(uid, sk, s) != "":
		return -1.0
	var op = String(sk.get("op", ""))
	var n = int(sk.get("n", 0))
	var bf: Variant = sim.bf_of(int(u["col"]), int(u["row"]))
	var might: Variant = sim._eff_might(u)
	var mine_bf = 0
	var foe_bf = 0
	if bf >= 0:
		for mu in sim.units_in_bf(s, bf):
			mine_bf += sim._eff_might(mu)
		for fu in sim.units_in_bf(1 - s, bf):
			foe_bf += sim._eff_might(fu)
	var value = 0.0
	match op:
		"draw":
			value = sim._ai_draw_skill_value(s, n)
		"score":
			value = float(maxi(1, n)) * sim._ai_score_skill_value(s)
		"damage":
			var dmg_n = n
			if bool(sk.get("self_might", false)):
				dmg_n = might
			value = sim._ai_damage_skill_value(s, dmg_n,
				bool(sk.get("require_target_bf", false)))
		"buff_s":
			value = sim._ai_buff_skill_value(s, maxi(1, n))
		"self_buff_s", "consume_gain_buff":
			value = sim._ai_self_buff_value(s, u, maxi(1, n), bf, foe_bf)
			# [增益] 本身是持续资源（还能付其他技能），按 1.5 机会成本扣。
			if op == "consume_gain_buff":
				value -= 1.5
		"gain_self":
			value = 2.0 if int(u.get("gain", 0)) > 0 else 4.0
		"gain_resource":
			value = sim._ai_resource_gain_value(s, int(sk.get("energy", 0)),
				int(sk.get("power", 0)))
		"gain_spell_mana":
			value = float(maxi(1, n)) * 2.0 if sim._ai_hand_has_spell(s) else 0.0
		"stun", "stun_s":
			value = sim._ai_stun_skill_value(s)
		"ready_self", "self_ready":
			if bool(u.get("exhausted", false)):
				value = 2.0 + float(might) * 0.4
		"self_ready_buff":
			value = sim._ai_self_buff_value(s, u, maxi(1, n), bf, foe_bf)
			if bool(u.get("exhausted", false)):
				value += 2.0 + float(might) * 0.4
		"self_double_might":
			if might >= 2:
				value = float(might) * (1.0 if bf >= 0 or foe_bf > 0 else 0.6)
		"riven_exhaust_ready":
			value = sim._ai_riven_skill_value(s)
		"udyr_mode":
			value = sim._ai_udyr_skill_value(s, u) - 1.5   # 消耗 1 个 [增益]
		"ekko_recall":
			value = sim._ai_ekko_recall_value(s, u)
		"bounce_ally":
			value = sim._ai_bounce_ally_value(s)
		"force_enemy_move":
			value = sim._ai_force_move_value(s, bf)
		"gatekeeper_move":
			if not sim._gatekeeper_targets(s, uid).is_empty():
				value = 4.0 + float(might) * 0.4
		"deploy_bomb":
			value = float(maxi(1, n)) * 3.0
		"azir_swap", "swap_with_shadow_clone":
			value = 2.0
		"sacrifice_gain_power":
			value = sim._ai_sacrifice_gain_power_value(s, uid)
		"spawn_token":
			value = float(maxi(1, n)) \
				* float(maxi(0, int(sk.get("might", 1)))) * 0.8 + 1.5
		"discard_gear_damage":
			# 手上没有装备牌时结算会落空（费用照付）→ 不列。
			if sim._hand_has_type(s, "Gear"):
				value = sim._ai_damage_skill_value(s, maxi(1, n),
					bool(sk.get("require_target_bf", true))) - 2.0
		"destroy_self":
			value = -5.0
		"rad_gain_or_buff":
			value = 3.0 if int(u.get("gain", 0)) > 0 else 4.0
		"rad_move_self_base":
			value = 4.0 if bf >= 0 and foe_bf > mine_bf else 0.5
		"rad_draw_channel":
			value = sim._ai_draw_skill_value(s, 1) + 2.0
		_:
			if op == "" and not (sk.get("ops", []) as Array).is_empty():
				# 黑默丁格复制的传奇 [T]：技能本体是 ops 列表（没有单个 op）。
				for o_v in (sk.get("ops", []) as Array):
					var o: Dictionary = o_v
					value += sim._ai_unknown_skill_value(s,
						String(o.get("op", "")), int(o.get("n", 1)), u, bf, foe_bf)
			else:
				value = sim._ai_unknown_skill_value(s, op, maxi(1, n), u, bf, foe_bf)
	# 费用：法力 / 符能 / 经验 / 额外费用 / 回收废牌 / 解除强化。
	var cost: Dictionary = sim._unit_t_cost(u, sk)
	var cost_v = float(int(cost.get("energy", 0))) * 1.0 \
		+ float(int(cost.get("power", 0))) * 1.5 \
		+ float(int(sk.get("xp", 0))) * 2.0
	var ec = sk.get("extra_cost", {}) as Dictionary
	for ek in ec.keys():
		if ek == "power_any" or ek == "power":
			cost_v += float(int(ec[ek])) * 1.5
		elif ek == "energy":
			cost_v += float(int(ec[ek])) * 1.0
	cost_v += float(int(sk.get("recycle_trash", 0))) * 1.0
	if bool(sk.get("unempower_cost", false)):
		cost_v += 2.0
	value -= cost_v
	# 横置机会成本：艾克重打后是新活跃实例，不扣；no_tap / 已横置也不扣。
	if not bool(sk.get("no_tap", false)) and not bool(u.get("exhausted", false)) \
			and op != "ekko_recall":
		value -= sim._ai_unit_skill_tap_cost(s, u, bf)
	return value




static func _ai_draw_skill_value(sim: Variant, s: int, n: int) -> float:
	return sim.BATTLE_AI_SKILL_EVAL._ai_draw_skill_value(sim, s, n)


static func _ai_score_skill_value(sim: Variant, s: int) -> float:
	return sim.BATTLE_AI_SKILL_EVAL._ai_score_skill_value(sim, s)
## 伤害类技能的击杀/打残价值：能杀就按目标留场价值，杀不了只算很小的压迫值。


static func _ai_damage_skill_value(sim: Variant, s: int, n: int, bf_only: bool) -> float:
	return sim.BATTLE_AI_SKILL_EVAL._ai_damage_skill_value(sim, s, n, bf_only)


static func _ai_buff_skill_value(sim: Variant, s: int, n: int) -> float:
	return sim.BATTLE_AI_SKILL_EVAL._ai_buff_skill_value(sim, s, n)


static func _ai_self_buff_value(sim: Variant, s: int, u: Dictionary, n: int, bf: int, foe_bf: int) -> float:
	return sim.BATTLE_AI_SKILL_EVAL._ai_self_buff_value(sim, s, u, n, bf, foe_bf)


static func _ai_resource_gain_value(sim: Variant, s: int, energy: int, power: int) -> float:
	return sim.BATTLE_AI_SKILL_EVAL._ai_resource_gain_value(sim, s, energy, power)


static func _ai_hand_has_spell(sim: Variant, s: int) -> bool:
	return sim.BATTLE_AI_SKILL_EVAL._ai_hand_has_spell(sim, s)


static func _ai_stun_skill_value(sim: Variant, s: int) -> float:
	return sim.BATTLE_AI_SKILL_EVAL._ai_stun_skill_value(sim, s)
## 锐雯：把横置状态从最弱活跃单位转给最强休眠单位；只有真的换到更强单位才值。


static func _ai_riven_skill_value(sim: Variant, s: int) -> float:
	return sim.BATTLE_AI_SKILL_EVAL._ai_riven_skill_value(sim, s)


static func _ai_udyr_skill_value(sim: Variant, s: int, u: Dictionary) -> float:
	return sim.BATTLE_AI_SKILL_EVAL._ai_udyr_skill_value(sim, s, u)
## 艾克：弃 1 手牌 + [1]+[C]，放逐自身后以活跃新实例打回基地。
## 价值 = 重打刷新 + 基地/战场位置价值（战场打不过时撤退更值）+ 保留 owner；
## 再扣最低价值弃牌的机会成本。已在基地且无压力时通常为负 → 不列。


static func _ai_ekko_recall_value(sim: Variant, s: int, u: Dictionary) -> float:
	return sim.BATTLE_AI_SKILL_EVAL._ai_ekko_recall_value(sim, s, u)
## 易位法师：让一名友方单位回手，再免费打出一名战力更低的单位。
## 自动选目标会取最强友方，所以按「回手救场价值 + 免费新单位 - 失去的战场身体」估。


static func _ai_bounce_ally_value(sim: Variant, s: int) -> float:
	return sim.BATTLE_AI_SKILL_EVAL._ai_bounce_ally_value(sim, s)


static func _ai_force_move_value(sim: Variant, s: int, bf: int) -> float:
	return sim.BATTLE_AI_SKILL_EVAL._ai_force_move_value(sim, s, bf)


static func _ai_sacrifice_gain_power_value(sim: Variant, s: int, uid: int) -> float:
	return sim.BATTLE_AI_SKILL_EVAL._ai_sacrifice_gain_power_value(sim, s, uid)
## RAD 孤儿 [T] 的兜底估值：按 op 名里的关键词映射到通用 payoff。


static func _ai_unknown_skill_value(sim: Variant, s: int, op: String, n: int,
		u: Dictionary, bf: int, foe_bf: int) -> float:
	return sim.BATTLE_AI_SKILL_EVAL._ai_unknown_skill_value(sim, s, op, n, u, bf, foe_bf)


static func _ai_unit_skill_tap_cost(sim: Variant, s: int, u: Dictionary, bf: int) -> float:
	return sim.BATTLE_AI_SKILL_EVAL._ai_unit_skill_tap_cost(sim, s, u, bf)
## 启发式：在所有可用 [T] 里挑净收益最高的一个（低于门槛返回 {}）。
## 与 enumerate_actions 使用同一估值函数，保证「列出的」与「会选的」同口径。


static func _ai_unit_skill_action(sim: Variant, s: int) -> Dictionary:
	return sim.BATTLE_AI_SKILL_EVAL._ai_unit_skill_action(sim, s)
## AI 单位 [强化]：只在「强化收益明显大于费用」且单位马上能打架时支付。
## 返回 {"type":"empower","uid":...} 或 {}。


static func _ai_empower_action(sim: Variant, s: int) -> Dictionary:
	return sim.BATTLE_AI_SKILL_EVAL._ai_empower_action(sim, s)
## AI 法术评估：手牌第 hi 张能否施放 + 目标选择；可打返回动作，否则空字典。
## 该侧是否由 AI 自动决策（无交互 / 双方 AI / AI 模式的对手侧）。
## 人类侧会挂起 pending_target，由 UI 选择要摧毁的单位。


static func _side_is_ai(sim: Variant, s: int) -> bool:
	if not sim.ui_reactions:
		return true
	return sim._ai_side_of(s)


## 清理门户：按「施法者 → 对手」的顺序，各自选择并摧毁自己的一名单位。
## AI 侧自动弃最弱；人类侧弹出 cleanup_destroy_own 选单位浮层。


static func _begin_cleanup_destroy(sim: Variant, caster: int, cid: String, done: Array = []) -> void:
	for ds in [caster, 1 - caster]:
		if done.has(ds):
			continue
		var opts: Array = []
		for u in sim.units:
			if int(u["side"]) == ds:
				opts.append(int(u["uid"]))
		if opts.is_empty():
			sim.log_line("「%s」：%s 没有单位可摧毁" % [sim.card_name(cid), sim.side_name(ds)], "sys")
			done.append(ds)
			continue
		if sim._side_is_ai(ds):
			var pick: Dictionary = {}
			for uid_opt in opts:
				var uu: Variant = sim.unit_by_id(int(uid_opt))
				if uu.is_empty():
					continue
				if pick.is_empty() or sim._eff_might(uu) < sim._eff_might(pick):
					pick = uu
			if not pick.is_empty():
				sim.log_line("「%s」：%s 摧毁「%s」" % [sim.card_name(cid), sim.side_name(ds),
					sim.card_name(String(pick["cid"]))], "bad")
				sim.kill_unit(pick)
			done.append(ds)
			continue
		sim.pending_target = {"side": ds, "kind": "cleanup_destroy_own", "cid": cid,
			"options": opts, "cleanup_caster": caster,
			"cleanup_done": done.duplicate(),
			"title": "清理门户：选择要摧毁的自己单位"}
		sim.log_line("「%s」：%s 选择要摧毁的自己单位" % [sim.card_name(cid), sim.side_name(ds)], "sys")
		sim.changed.emit()
		return
	sim.changed.emit()


## 人类侧选定清理门户要摧毁的自己单位 → 推进到下一位玩家。


static func _resolve_cleanup_choice(sim: Variant, s: int, uid: int) -> bool:
	if sim.pending_target.is_empty() \
			or String(sim.pending_target.get("kind", "")) != "cleanup_destroy_own" \
			or int(sim.pending_target.get("side", -1)) != s:
		return false
	var cd_u: Variant = sim.unit_by_id(uid)
	if cd_u.is_empty() or int(cd_u["side"]) != s:
		return false
	var cd: Variant = sim.pending_target
	sim.pending_target = {}
	var cid = String(cd.get("cid", ""))
	var caster = int(cd.get("cleanup_caster", s))
	var done: Array = cd.get("cleanup_done", [])
	sim.log_line("「%s」：%s 摧毁「%s」" % [sim.card_name(cid), sim.side_name(s),
		sim.card_name(String(cd_u["cid"]))], "bad")
	sim.kill_unit(cd_u)
	done.append(s)
	sim._begin_cleanup_destroy(caster, cid, done)
	sim.changed.emit()
	return true


## 对手场上最弱单位的战力；没有单位返回 999。


static func _weakest_enemy_might(sim: Variant, s: int) -> int:
	return sim.BATTLE_AI_MISC._weakest_enemy_might(sim, s)
## 「每名玩家摧毁自己一名单位」的 AI 估值：双方各自损失最弱的一名单位。
## 返回「对手损失 - 我方损失」；若该单位是对手某处战场的唯一守军，额外 +3（逼掉控制）。


static func _each_player_destroy_gain(sim: Variant, s: int) -> float:
	return sim.BATTLE_AI_MISC._each_player_destroy_gain(sim, s)
## 这张伤害法术「一张牌最多能杀几个」：把 shots × n 合成一次伤害预算，
## 按残血从少到多贪心吃敌人（打不死的直接收手）。
## 用于 1b) 的法术顺序：一张牌能全清时，不要先打便宜的单体小伤害。
## 2026-12-02 手评：射线（1 费 3 伤）先抢在星落（2 费 3 伤 ×2）前面，
## 结果白烧一张牌 + 1 费，星落本来一炮就能清完。


static func _ai_spell_kill_cover(sim: Variant, s: int, cid: String) -> int:
	return sim.BATTLE_AI_MISC._ai_spell_kill_cover(sim, s, cid)


static func _ai_spell_action(sim: Variant, s: int, hi: int) -> Dictionary:
	return sim.BATTLE_AI_MISC._ai_spell_action(sim, s, hi)
## 彗 + 移动触发 combo：手里有单位可弃（弃单位 → 本回合 +3[S]）时，
## 返回可移动的彗；没有单位可弃或彗不能移动 → 空。


static func _ai_comet_combo_pick(sim: Variant, s: int) -> Dictionary:
	return sim.BATTLE_AI_MISC._ai_comet_combo_pick(sim, s)
## 控潮者换位：皎月这套里优先与彗换位，触发彗的移动（抽 1 弃 1 → +3[S]），
## 而不是只看战力最高的友方。要求控潮者落在战场上、彗能移动、手里有单位可弃。


static func _ai_comet_swap_pick(sim: Variant, s: int, src_uid: int) -> Dictionary:
	return sim.BATTLE_AI_MISC._ai_comet_swap_pick(sim, s, src_uid)
## 本次 move 是否是「明显打不过还往里送」：
##   目标战场有敌人，且我方（含该单位）总战力 < 敌方总战力；
##   并且这次移动拿不到分（战场已受控/本回合已得分）。打平（=）视为可交换，不拦。


static func move_is_suicidal(sim: Variant, s: int, a: Dictionary) -> bool:
	return sim.BATTLE_AI_MISC.move_is_suicidal(sim, s, a)
## 对手后手英雄是否 ≤3 费、且还没拍（开局需要防一手）。


static func _ai_opp_hero_soon(sim: Variant, s: int) -> bool:
	return sim.BATTLE_AI_MISC._ai_opp_hero_soon(sim, s)
## 目标是否是敌方英雄单位（独立英雄槽拍出的单位）。


static func _is_enemy_hero_unit(sim: Variant, u: Dictionary, s: int) -> bool:
	return sim.BATTLE_AI_MISC._is_enemy_hero_unit(sim, u, s)
## 虚空来袭的施放价值：任一友方单位能到「空且不受控」的战场拿分，
## 或到「我方战力能赢」的战场继续击杀。0 = 不施放。


static func _ai_void_rush_value(sim: Variant, s: int) -> float:
	return sim.BATTLE_AI_MISC._ai_void_rush_value(sim, s)
## 月之降临（月fall）：一处战场上的敌方各 -2。按「削减后能否翻盘」估值：
##   · 我方在该处有单位（卡面条件）；
##   · 敌方至少 1 名；削减量 = Σ(might - max(1, might-2))；
##   · 原本打不过/打平、削减后打得过 → 大加分（战报 T5：8 vs 15 → 8 vs 7）；
##   · 本来就大优势 → 扣分（别把 3 费浪费在已经赢的团上）。


static func _ai_moon_fall_bf_value(sim: Variant, s: int, b: int) -> float:
	return sim.BATTLE_AI_MISC._ai_moon_fall_bf_value(sim, s, b)
## 月之降临：全体候选战场里取最高收益（only_bf >= 0 时只看当前战斗）。


static func _ai_moon_fall_value(sim: Variant, s: int, only_bf: int = -1) -> float:
	return sim.BATTLE_AI_MISC._ai_moon_fall_value(sim, s, only_bf)
## 月之降临第 1 步：选收益最高的己方战场；没有收益返回 -1。


static func _ai_moon_fall_bf(sim: Variant, s: int) -> int:
	return sim.BATTLE_AI_MISC._ai_moon_fall_bf(sim, s)
## 月之降临的挑选链：
##   第 1 步 bf → 选削减后收益最高的战场；
##   第 2 步 optional_unit → 默认「不拉」（拉入会白送敌方战力），
##   只有把对手唯一据守点上的单位拉走、直接剥夺据守时才拉。


static func _ai_moon_fall_chain_pick(sim: Variant, s: int, opts: Array) -> int:
	return sim.BATTLE_AI_MISC._ai_moon_fall_chain_pick(sim, s, opts)
## 手里是否还有另一张付得起的单位（用于让 [伏击] 单位留手）。


static func _hand_has_other_unit(sim: Variant, s: int, cid: String) -> bool:
	for cid_v in (sim.ps[s]["hand"] as Array):
		var c2 = String(cid_v)
		if c2 == "" or c2 == cid:
			continue
		var c: Dictionary = sim.cards.get(c2, {})
		if sim.is_spell(c2) or sim.primary_type(c) != sim.CT_UNIT:
			continue
		if sim.unit_energy_cost(s, c2) <= sim.available_energy(s):
			return true
	return false


## 费用溢出 + trick 副本过多：训练有素/敲诈这类「抽牌 + 加/减战力」的廉价牌
## 抽到 2 张以上时会堵手；用多余费用打出一张，换防守战力 + 手牌循环。
## 注意：判断依据是「这类牌的副本数」，不是手牌总数（2026-11-27 手评修正）。


static func _ai_spell_pressure(sim: Variant, s: int, cid: String) -> bool:
	if sim.available_energy(s) < 4:
		return false
	if int((sim.cards.get(cid, {}) as Dictionary).get("energy", 0)) > 2:
		return false
	var sp: Dictionary = sim.spell_of(cid)
	if not sim._spell_is_draw_trick(sp):
		return false
	var copies = 0
	for cid_v in (sim.ps[s]["hand"] as Array):
		if sim._spell_is_draw_trick(sim.spell_of(String(cid_v))):
			copies += 1
	return copies >= 2




static func _spell_is_draw_trick(sim: Variant, sp: Dictionary) -> bool:
	var has_draw = false
	var has_might = false
	for op_v in (sp.get("ops", []) as Array):
		var on = String((op_v as Dictionary).get("op", ""))
		if on in ["draw", "add", "predict", "channel_or_draw", "discard_draw"]:
			has_draw = true
		if on in ["buff_s", "debuff_s", "buff_and_debuff"]:
			has_might = true
	return has_draw and has_might


## 压力 trick 的兜底目标：加战力贴战场友方（防守），减战力打战场敌方。


static func _ai_pressure_target(sim: Variant, s: int, cid: String) -> int:
	var sp: Dictionary = sim.spell_of(cid)
	for op_v in (sp.get("ops", []) as Array):
		var on = String((op_v as Dictionary).get("op", ""))
		if on == "buff_s":
			var best_b = -1
			var best_bv = -1.0
			for u in sim._spell_targets(s, false, 0, "own"):
				var ubf: Variant = sim.bf_of(int(u["col"]), int(u["row"]))
				var v: Variant = float(sim._eff_might(u)) + (5.0 if ubf >= 0 else 0.0)
				if v > best_bv:
					best_bv = v
					best_b = int(u["uid"])
			if best_b >= 0:
				return best_b
		if on == "debuff_s":
			var best_e = -1
			var best_ev = -1.0
			for u in sim._spell_targets(s, false, 0, "enemy"):
				var ubf2: Variant = sim.bf_of(int(u["col"]), int(u["row"]))
				var v2: Variant = float(sim._eff_might(u)) + (5.0 if ubf2 >= 0 else 0.0)
				if v2 > best_ev:
					best_ev = v2
					best_e = int(u["uid"])
			if best_e >= 0:
				return best_e
	return -1


## 沙漠皇帝（阿兹尔）：传奇 [T] 需要「本回合打出一件武装」才能召黄沙士兵。
## AI 的口径是「每回合铺一件武装 → 用 [T] 召兵百炼」，不是一口气把手牌装备全拍光：
## 多拍的装备会抢走下一回合点亮 [T] 的那一件，也把当回合召兵的法力花掉。


static func _ai_azir_legend(sim: Variant, s: int) -> bool:
	return bool((sim.legend_def_for(s).get("passive", {}) as Dictionary).get("sand_talent", false))


## [T] 还没用、且本回合尚未打出武装 → 仍需要一件武装来点亮。


static func _ai_azir_t_pending(sim: Variant, s: int) -> bool:
	return sim._ai_azir_legend(s) and bool(sim.legend_ready[s]) \
		and not bool(sim.legend_t_used[s]) and int(sim.equipment_played_this_turn[s]) <= 0




static func _ai_hand_has_equipment(sim: Variant, s: int) -> bool:
	for cid_v in (sim.ps[s]["hand"] as Array):
		var cd: Dictionary = sim.cards.get(String(cid_v), {})
		if sim.primary_type(cd) == sim.CT_GEAR \
				and (cd.get("tags", []) as Array).has("Equipment"):
			return true
	return false


## 阿兹尔打多件装备的例外：战场需要战力击杀 / 扭转战斗时才继续铺。
## 只看「双方都有单位」的战场：当前战损不占优（或快赢要抢分）就算有压力。


static func _ai_azir_combat_pressure(sim: Variant, s: int) -> bool:
	if int(sim.ps[s]["score"]) >= sim.win_score() - 2:
		return true
	var active_ally: Variant = sim._ai_has_active_ally(s)
	for bf in range(3 if sim.pit_active else 2):
		if sim.units_in_bf(1 - s, bf).is_empty():
			continue
		if sim.units_in_bf(s, bf).is_empty():
			# 基地/别处还有活跃单位可以打过去：需要战力。
			if active_ally:
				return true
			continue
		var fc: Dictionary = sim._ai_forecast_combat(s, bf)
		if fc.is_empty():
			continue
		if float(fc.get("my_loss", 0.0)) >= float(fc.get("foe_loss", 0.0)):
			return true
	return false


## 这件装备是否值得为战斗多铺：只认能加战力 / 战斗关键词的装配。


static func _ai_azir_gear_combat_value(sim: Variant, s: int, gcid: String) -> bool:
	var geff: Dictionary = sim.eff_of(gcid)
	if not bool(geff.get("equip", false)):
		return false
	for k in ["equipped_might_plus", "equipped_might_plus_if_attached_this_turn",
			"equipped_might_plus_here", "equipped_might_if_level",
			"equipped_assault", "equipped_bulwark", "equipped_defender", "equipped_strike"]:
		if int(geff.get(k, 0)) > 0:
			return true
	return false


## 阿兹尔每回合最多再打一件装备：首件武装已打出 / [T] 已用后，
## 其余装备留到下回合继续供 [T]。首件不是武装时允许补一件武装点亮 [T]。


static func _ai_azir_more_gear_ok(sim: Variant, s: int) -> bool:
	if not sim._ai_azir_legend(s):
		return true
	if int(sim.equipment_played_this_turn[s]) > 0:
		return false
	if int(sim.gear_played_this_turn[s]) <= 0:
		return true
	return sim._ai_azir_t_pending(s) and sim._ai_hand_has_equipment(s)


## 给「本回合至少打一件武装 + 用 [T]」预留法力；单位/法术不能把它花掉。


static func _ai_azir_combo_reserve(sim: Variant, s: int) -> int:
	if not sim._ai_azir_legend(s) or not bool(sim.legend_ready[s]) or bool(sim.legend_t_used[s]):
		return 0
	var t_cost: Variant = int((sim._legend_t_def_for(s).get("cost", {}) as Dictionary).get("energy", 0))
	if int(sim.equipment_played_this_turn[s]) > 0:
		return t_cost
	var cheapest = 99
	for cid_v in (sim.ps[s]["hand"] as Array):
		var cid = String(cid_v)
		var cd: Dictionary = sim.cards.get(cid, {})
		if sim.primary_type(cd) != sim.CT_GEAR \
				or not (cd.get("tags", []) as Array).has("Equipment") \
				or not sim._ai_gear_ok(s, cid):
			continue
		cheapest = mini(cheapest, int(cd.get("energy", 0)))
	if cheapest == 99:
		return 0
	return cheapest + t_cost


## [灵便] 装备的主动铺场条件：只有「场上有休眠的勤务小队（打装备能唤醒）」
## 且本回合确实有敌军可打时才提前打；否则留手，等对手回合响应。


static func _ai_flex_gear_proactive_ok(sim: Variant, s: int) -> bool:
	if not sim._ai_has_enemy_bf(s):
		return false
	for u in sim.units:
		if int(u["side"]) != s:
			continue
		if bool(u.get("exhausted", false)) \
				and bool(sim.eff_of(String(u.get("cid", ""))).get("on_gear_played_ready_self", false)):
			return true
	return false


## 当前是否存在「有敌军」的战场（至少一处）。


static func _ai_has_enemy_bf(sim: Variant, s: int) -> bool:
	for b in range(3 if sim.pit_active else 2):
		if not sim.units_in_bf(1 - s, b).is_empty():
			return true
	return false


## AI 装备评估：空场不打（光环无收益）；场上有己方单位才值得出手。


static func _ai_gear_ok(sim: Variant, s: int, gcid: String) -> bool:
	var gc: Dictionary = sim.cards.get(gcid, {})
	if sim.primary_type(gc) != sim.CT_GEAR or not sim.can_play_for(s, gcid):
		return false
	# 战斗需要战力时，阿兹尔可以额外铺装备；否则每回合只保留点亮 [T] 的那一件。
	var azir_combat_more: Variant = sim._ai_azir_legend(s) \
		and int(sim.equipment_played_this_turn[s]) > 0 \
		and sim._ai_azir_combat_pressure(s) \
		and sim._ai_azir_gear_combat_value(s, gcid)
	if not azir_combat_more and not sim._ai_azir_more_gear_ok(s):
		return false
	var geff: Dictionary = sim.eff_of(gcid)
	# [灵便] 装备（护手/长剑/布甲等）是反应牌：默认留手，等对手进攻时当战斗
	# trick 再打；只有「打出装备能唤醒勤务小队、且当回合有仗打」才提前铺。
	# 2026-12-07 维护者：护手提前打出是浪费（本可等对手上来响应）。
	if bool(geff.get("flexible", false)) and not sim._ai_flex_gear_proactive_ok(s):
		return false
	# 沙漠皇帝（阿兹尔）：装备打完后要留 [1] 给传奇 [T] 出黄沙士兵。
	# 如果这件「武装」刚好把法力用光，先不打——换更便宜的装备，或等下一拍。
	var t_def: Dictionary = sim._legend_t_def_for(s)
	var is_equip: bool = (gc.get("tags", []) as Array).has("Equipment")
	# 先点亮 [T]：手里有武装时不要先拍普通装备。
	if sim._ai_azir_t_pending(s) and not is_equip and sim._ai_hand_has_equipment(s):
		return false
	if not t_def.is_empty() \
			and bool((t_def.get("require", {}) as Dictionary).get("gear_played", false)) \
			and int(sim.equipment_played_this_turn[s]) <= 0 \
			and is_equip \
			and not bool(sim.legend_t_used[s]) and bool(sim.legend_ready[s]):
		var t_cost = int((t_def.get("cost", {}) as Dictionary).get("energy", 0))
		if int(gc.get("energy", 0)) + t_cost > sim.available_energy(s):
			return false
	# 自伤型装备（无尽秘藏：放逐手牌/废牌堆 + 燃烧自己 + 跳过抽牌）AI 不会用
	if bool(geff.get("skip_draw", false)):
		return false
	for op in (geff.get("on_play", []) as Array):
		if String((op as Dictionary).get("op", "")) == "banish_hand_and_trash":
			return false
		if String((op as Dictionary).get("op", "")) == "burn" \
				and String((op as Dictionary).get("target", "")) == "self":
			return false
	var has_ally = false
	for u in sim.units:
		if int(u["side"]) == s:
			has_ally = true
			break
	if has_ally:
		return true
	# 2026-12-03 战报：AI 起手只有便宜装备时会直接结束回合（阿兹尔/剑姬都是）。
	# 装备可以先铺到装备区，等后续单位再贴；2 费以内的装备 / [部署] 装备允许空场打出。
	if sim.primary_type(gc) == sim.CT_GEAR:
		if int(gc.get("energy", 0)) <= 2:
			return true
		if bool(geff.get("deploy", false)):
			return true
	return false

## [装配] 宿主估值：战力之外，看宿主还能不能把装备的增益用出去。
##   · 永久单位 > 指示物 / [瞬息]（后者下个自己回合开始必死）；
##   · 已在战场 > 基地（基地还要花一次移动）；
##   · 战场上有敌人 / 正在战斗 → 增益立刻能改变战斗结果。
## 同分时永久宿主优先，避免把装备贴给马上消失的精灵。


static func _ai_equip_host_score(sim: Variant, s: int, u: Dictionary, gear_cid: String) -> float:
	var score: Variant = float(sim._eff_might(u)) * 10.0
	var bf: Variant = sim.loc_bf(sim.loc_of(u))
	var permanent: Variant = not sim._unit_is_fleeting(u) \
		and String(u.get("cid", "")) != ""
	if permanent:
		score += 6.0
	if bf >= 0:
		score += 4.0
		var contested: Variant = not sim.units_in_bf(1 - s, bf).is_empty() \
			or (not sim.pending_combat_showdown.is_empty() \
				and int(sim.pending_combat_showdown.get("bf", -1)) == bf)
		if contested:
			score += 4.0
		# 能立刻打架的单位略优先于已横置的（后者只能防守）。
		if not bool(u.get("exhausted", false)):
			score += 1.0
	else:
		# 基地休眠单位不配吃装配符能；基地活跃单位可以装好再出击。
		score -= 1000.0 if bool(u.get("exhausted", false)) else 0.0
	if gear_cid != "":
		var bonus: Variant = int((sim.cards.get(gear_cid, {}) as Dictionary).get("might", 0))
		if bonus <= 0:
			var geff: Variant = sim.gear_eff_of({"cid": gear_cid})
			bonus = int(geff.get("buff_unit",
				geff.get("equipped_might_plus", 0)))
		score += float(bonus)
	return score


## [装配] 时机：只有战场真的需要战力（有敌军对峙 / 快赢抢分）才值得花装配符能。
## 空场或只有基地单位时贴装备只是把符能变成暂时用不上的加成。


static func _ai_equip_need(sim: Variant, s: int) -> bool:
	if int(sim.ps[s]["score"]) >= sim.win_score() - 2:
		return true
	var active_ally: Variant = sim._ai_has_active_ally(s)
	for bf in range(3 if sim.pit_active else 2):
		if sim.units_in_bf(1 - s, bf).is_empty():
			continue
		if not sim.units_in_bf(s, bf).is_empty():
			return true
		# 己方战场空着但有活跃单位（基地/别处）能去抢：也需要战力。
		if active_ally:
			return true
	return false




static func _ai_has_active_ally(sim: Variant, s: int) -> bool:
	for u in sim.units:
		if int(u["side"]) == s and not bool(u.get("exhausted", false)):
			return true
	return false




static func _ai_has_active_base_ally(sim: Variant, s: int) -> bool:
	for u in sim.units:
		if int(u["side"]) == s and sim.loc_bf(sim.loc_of(u)) < 0 \
				and not bool(u.get("exhausted", false)):
			return true
	return false


## AI 的 [装配] 候选：装备区里有未贴附、付得起装配费的装备，且战场需要战力。
## 宿主可以是战场单位，或基地里「活跃」、能立刻出击的单位；基地休眠单位不装。
## 战报里的「轻灵之靴贴艾瑞莉娅」就是这条；目前只给有专属策略的卡组启用，
## 避免通用 AI 为了 +1/+2 战力花掉关键符能。


static func _ai_equip_candidate(sim: Variant, s: int) -> int:
	if not sim.DeckAI.enabled_for(sim, s):
		return -1
	var azir: Variant = sim._ai_azir_legend(s)
	if azir and not sim._ai_equip_need(s):
		return -1
	# 宿主必须在战场，或基地里「活跃」可立刻出击；基地休眠单位不配吃装配符能。
	# 2026-12-07：不再接受「只有基地休眠单位」——装备贴上去当回合用不了。
	var has_host = false
	var has_attack_host = false
	var enemy_bf: Variant = sim._ai_has_enemy_bf(s)
	for u in sim.units:
		if int(u["side"]) != s:
			continue
		if sim.loc_bf(sim.loc_of(u)) >= 0 or not bool(u.get("exhausted", false)):
			has_host = true
		if enemy_bf and not bool(u.get("exhausted", false)):
			has_attack_host = true
	if not has_host:
		return -1
	for g in (sim.gear[s] as Array):
		var gd: Dictionary = g
		if int(gd.get("host_uid", -1)) >= 0:
			continue
		var geff: Dictionary = sim.gear_eff_of(gd)
		if not bool(geff.get("equip", false)):
			continue
		# 残暴之力：额外 +2 只在本回合有效。没有「本回合能打的活跃宿主」时不贴，
		# 否则 +2 在对手回合开始前就过期，只剩 +1 常驻（2026-12-07 维护者）。
		if int(geff.get("equipped_might_plus_if_attached_this_turn", 0)) > 0 \
				and not has_attack_host:
			continue
		# 需要摧毁友方单位的装配费不自动付（破败王者之刃）。
		if bool(geff.get("equip_cost_destroy_unit", false)):
			continue
		var ec: Variant = sim._equip_cost_for(gd)
		if not ec.is_empty() and not sim._cost_affordable(s, ec, false, true):
			continue
		return int(gd["uid"])
	return -1

## AI 移动评估：所有未横置己方单位的可达落点按评分排序；
## 有敌军的战场 = 打架：己方战力+本单位 ≥ 敌方才交战，打不过给低分留在原地。
## 对手威胁评估（公开信息推断）：
##   · 对手还剩多少可付费用（未横置符文）→ 能兑现多少战斗技巧；
##   · 对手弃牌堆 / 放逐区 / 场上已经用掉多少「解牌/战斗技巧」→ 手里还剩多少；
##   · 对手手牌数 → 越厚越可能留有反应。
## 返回一个折算成「额外战力」的威胁值，供进攻风险判定使用。


static func _ai_opp_threat(sim: Variant, opp: int) -> float:
	if sim._might_memo_on:
		if sim._threat_memo.has(opp):
			return float(sim._threat_memo[opp])
		var tv: Variant = sim._ai_opp_threat_uncached(opp)
		sim._threat_memo[opp] = tv
		return tv
	return sim._ai_opp_threat_uncached(opp)




static func _ai_opp_threat_uncached(sim: Variant, opp: int) -> float:
	var ready: Variant = float(sim.ready_runes(opp))
	if ready <= 0.0:
		return 0.0
	var used = 0
	for c in (sim.ps[opp]["trash"] as Array):
		if sim._ai_card_is_threat(String(c)):
			used += 1
	for c in (sim.banished[opp] as Array):
		if sim._ai_card_is_threat(String(c)):
			used += 1
	for u in sim.units:
		if int(u["side"]) == opp and sim._ai_card_is_threat(String(u["cid"])):
			used += 1
	for g in (sim.gear[opp] as Array):
		if sim._ai_card_is_threat(String((g as Dictionary).get("cid", ""))):
			used += 1
	# 典型卡组里的技巧牌数量（用公开的预构筑作为代理；玩家自建卡组只能粗估）
	var total = 0
	for cid in sim.deck_template:
		if sim._ai_card_is_threat(String(cid)):
			total += 1
	var remain = maxi(0, total - used)
	var hand_n: Variant = (sim.ps[opp]["hand"] as Array).size()
	var deck_n: Variant = (sim.ps[opp]["deck"] as Array).size()
	var exp_hand = float(remain) * float(hand_n) / float(maxi(1, hand_n + deck_n))
	var t = minf(ready, 4.0) * 1.1
	t *= 0.6 + 0.2 * minf(exp_hand, 3.0)
	return t


## 这张牌是否能在一场战斗里改变战力对比/解掉单位（用于威胁推断）。


static func _ai_card_is_threat(sim: Variant, cid: String) -> bool:
	if sim.COUNTER_SPELLS.has(cid):
		return true
	var sp: Dictionary = sim.spell_of(cid)
	if sp.is_empty():
		return false
	for op in (sp.get("ops", []) as Array):
		var nm = String((op as Dictionary).get("op", ""))
		if nm in ["damage", "destroy", "bounce", "move_base", "stun", "debuff_s",
				"destroy_unit", "steal", "damage_double", "banish_unit",
				"bounce_group", "destroy_all_units", "damage_all_enemies_bf",
				"damage_all_enemies_combat", "damage_all_units_bf", "barrage",
				"blast_bf", "destroy_gear",
				"return_gear_hand", "damage_marked", "buff_and_debuff", "swap_might",
				"fleeting", "buff_s", "assault", "double_might", "buff_ally_all",
				"buff_s_group", "stun_s"]:
			return true
	return false


## 已实装的战场「据守 / 征服」收益估值（折算成一次走位的分差）。
## 帝柳之林这类每回合抽牌的战场值得抢：否则 AI 会为了「空场白拿 1 分」
## 一直换场，把对手留在抽牌战场上白赚（战报 2026-11-19：剑圣全程不去争
## 帝柳之林，对手靠据守连抽 4 张）。负值 = 持有反而是负担。


static func _ai_bf_value(sim: Variant, b: int) -> float:
	if b < 0:
		return 0.0
	match sim.bf_id(b):
		"ogn-280-298":
			return 30.0   # 帝柳之林：据守 → 抽 1
		"ogn-288-298":
			return 12.0   # 星尖峰：据守可召 1 枚休眠符文
		"ogn-275-298":
			return 14.0   # 团结圣坛：据守 → 1[S] 随从
		"sfd-214-221":
			return 20.0   # 能量枢纽：据守付 [A][A][A][A] → 额外 1 分
		"rad-160-167":
			return 22.0   # 星界绝景：符文牌堆空时据守 → 1 分
		"sfd-219-221":
			return 6.0    # 彩纸灵树：据守双方各召 1 枚休眠符文
		"ven-165-166":
			return -16.0  # 影流寺院：据守燃烧 3（持有是负收益）
		"ven-162-166":
			return 10.0   # 藏古之漠：征服可付 [1] 抽 1
		"rad-166-167":
			return 8.0    # 破败修道院：征服弃 1 → 召 1 休眠符文
		"rad-162-167":
			return 6.0    # 野火帮秘密基地：征服 → 下一名单位 [急速]
		"ogn-297-298":
			# 疾风山丘：此处单位获得 [游走]。对手是诡术妖姬时，映像/换位可以借
			# 游走无限穿透，开局必须先把这里堵住（2026-12-03 08:10 战报口径）。
			if sim.legend_name_for(sim.side) == "无双剑姬" \
					and sim.legend_name_for(1 - sim.side) == "诡术妖姬":
				# 已经占住就不再加「抢点」权，避免把单位过度堆在同一战场。
				if int(sim.control[b]) == sim.side:
					return 8.0
				return 26.0 if sim.own_turn_number(sim.side) <= 1 else 14.0
			return 4.0
	return 0.0


## 僵局专用：跳过「亏本不进攻」的估值，找一处有敌方单位的可达战场强制开团。
## 优先选「我方战力 - 敌方战力」最高、且尚未控制的战场；若没有敌军可打，
## 退而求其次去一处未控制的空战场拿分/施压。


static func _ai_forced_attack(sim: Variant, s: int) -> Dictionary:
	var best: Dictionary = {}
	var best_v = -1e30
	for u in sim.units:
		if int(u["side"]) != s or bool(u.get("exhausted", false)):
			continue
		var um: Variant = sim._eff_might(u)
		for t in sim.reachable(int(u["uid"])):
			var tb: Variant = sim.bf_of(int(t["c"]), int(t["r"]))
			if tb < 0:
				continue
			var foes: Variant = sim.units_in_bf(1 - s, tb)
			if foes.is_empty():
				continue
			var fp = 0
			for e in foes:
				# 僵局强制进攻也要按守军真实战力估，避免把平手双亡当成能赢。
				fp += sim._ai_defender_might(e)
			var v = float(um - fp)
			if int(sim.control[tb]) != s:
				v += 20.0
			if v > best_v:
				best_v = v
				best = {"type": "move", "uid": int(u["uid"]),
					"c": int(t["c"]), "r": int(t["r"])}
	if not best.is_empty():
		return best
	# 没有敌军可打：至少向未控制的战场推进，制造得分/接触。
	for u in sim.units:
		if int(u["side"]) != s or bool(u.get("exhausted", false)):
			continue
		for t in sim.reachable(int(u["uid"])):
			var tb: Variant = sim.bf_of(int(t["c"]), int(t["r"]))
			if tb >= 0 and int(sim.control[tb]) != s:
				return {"type": "move", "uid": int(u["uid"]),
					"c": int(t["c"]), "r": int(t["r"])}
	return {}


## 规划期「身份战力」：把单位临时当成进攻方 / 防守方算一次有效战力，不写回状态。
## _eff_might 的缓存 key 不含 attacking/defending，所以这里必须绕过缓存。
## 同一次决策内局面不变 → 结果按「身份|uid」缓存（buff 试算期间不缓存）。


static func _ai_role_might(sim: Variant, u: Dictionary, role: String) -> int:
	var uid_k = int(u.get("uid", -1))
	var key = "%s|%d" % [role, uid_k]
	var cache_ok: Variant = sim._might_memo_on and sim._move_buff_ctx.is_empty() and uid_k >= 0
	if cache_ok and sim._fc_might.has(key):
		return int(sim._fc_might[key])
	var was_def = bool(u.get("defending", false))
	var was_atk = bool(u.get("attacking", false))
	var had_eff = u.has("eff_might")
	var saved_eff = int(u.get("eff_might", 0))
	u["defending"] = role == "defending"
	u["attacking"] = role == "attacking"
	u.erase("eff_might")
	var m: Variant = sim._eff_might_uncached(u)
	u["defending"] = was_def
	u["attacking"] = was_atk
	if had_eff:
		u["eff_might"] = saved_eff
	if cache_ok:
		sim._fc_might[key] = m
	return m


## 艾瑞莉娅：你以她为目标的法术费用减少 [1] 或 [A]。


static func _irelia_target_discount(sim: Variant, s: int) -> bool:
	if sim._prechain_target < 0:
		return false
	var t: Variant = sim.unit_by_id(sim._prechain_target)
	return not t.is_empty() and int(t["side"]) == s \
		and int(sim.eff_of(String(t.get("cid", ""))).get("targeted_spell_cost_reduce", 0)) > 0


## 吉格斯：友方装备的技能造成的伤害 +N（炸弹爆炸也算装备技能）。


static func _gear_skill_damage_bonus(sim: Variant, s: int) -> int:
	var n = 0
	for u in sim.units:
		if int(u["side"]) == s:
			n += int(sim.eff_of(String(u.get("cid", ""))).get("gear_skill_damage_plus", 0))
	return n


## 卡莎（RAD）：处于法术对决中时，你的法术具有 [反应]。


static func _spells_reaction_in_duel(sim: Variant, s: int) -> bool:
	if not (sim.duel_active or not sim.pending_combat_showdown.is_empty() \
			or not sim.spell_chain.is_empty()):
		return false
	for u in sim.units:
		if int(u["side"]) != s:
			continue
		var aura: Dictionary = sim.eff_of(String(u.get("cid", ""))).get("aura", {})
		if bool(aura.get("spells_reaction", false)):
			return true
	return false


## 嘉文四世：你拥有的 [部署] 装备具有 [迅捷]。


static func _has_gear_deploy_quick_aura(sim: Variant, s: int) -> bool:
	for u in sim.units:
		if int(u["side"]) == s \
				and bool(sim.eff_of(String(u.get("cid", ""))).get("gear_deploy_quick_aura", false)):
			return true
	return false


## 某单位当前拥有的 [强攻] 数值（关键词 + 临时 + 装备 + 全局标签光环）。


static func _assault_value_of(sim: Variant, u: Dictionary) -> int:
	var v: Variant = int(sim.kw_of(u).get("assault", 0)) + int(u.get("assault_s", 0))
	for g in sim._plan_gear_of(int(u.get("uid", -1))):
		v += int(sim.gear_eff_of(g).get("equipped_assault", 0))
	v += sim._global_tag_assault_bonus(u)
	return v


## 兰博：全局「你的 <标签> 属性单位获得 [强攻]」光环（不限同一战场）。


static func _global_tag_assault_bonus(sim: Variant, u: Dictionary) -> int:
	var tags: Array = ((u.get("card", {}) as Dictionary).get("tags", [])) as Array
	if tags.is_empty():
		return 0
	for a in sim.units:
		if int(a["side"]) != int(u["side"]):
			continue
		var need: Variant = String(sim.eff_of(String(a.get("cid", ""))).get("aura_assault_tag", ""))
		if need != "" and tags.has(need):
			return 1
	return 0


## 规划期进攻方 [强攻] 加成：与 showdown 的口径一致（光环 / 装备 / 地形 / 弃牌）。
## 只列影响 ap 的部分；法术链上的临时加成（远见面具等）不在规划期假设。


static func _ai_assault_bonus(sim: Variant, u: Dictionary, bf: int, A: Array, D: Array) -> int:
	if bf < 0:
		return 0
	var side = int(u["side"])
	var uid_u = int(u["uid"])
	var bonus = 0
	for src in A:
		if int((src as Dictionary)["uid"]) != uid_u \
				and bool(sim.eff_of(String((src as Dictionary)["cid"])).get("aura_assault", false)):
			bonus += 1
			break
	var efx: Dictionary = sim.kw_of(u)
	bonus += sim._global_tag_assault_bonus(u)
	bonus += int(efx.get("assault", 0))
	for gg in sim._plan_gear_of(uid_u):
		bonus += int(sim.gear_eff_of(gg).get("equipped_assault", 0))
	if sim.deployed_gear_sum(side, bf, "deploy_aura_assault") > 0:
		bonus += 1
	if int(efx.get("assault_if_enemy_alone", 0)) > 0 and D.size() == 1:
		bonus += int(efx.get("assault_if_enemy_alone", 0))
	bonus += int(efx.get("assault_per_enemy_here", 0)) * D.size()
	bonus += int(efx.get("assault_per_gear", 0)) * sim.gear_count(side)
	bonus += int(u.get("assault_s", 0))
	if int(efx.get("assault_if_discarded", 0)) > 0 \
			and int(sim.discarded_this_turn[side]) > 0:
		bonus += int(efx.get("assault_if_discarded", 0))
	return bonus


## 规划期「这一侧在本次战斗里贡献的战力」：身份战力 + 进攻方强攻。


static func _ai_combat_might(sim: Variant, u: Dictionary, role: String, bf: int, A: Array, D: Array) -> int:
	var m: Variant = sim._ai_role_might(u, role)
	if role == "attacking":
		m += sim._ai_assault_bonus(u, bf, A, D)
	# 卡兹克（unl-143）：进攻/防守时，若此处只有一名落单敌方 → 本回合 [S]+2。
	# 规划期必须按 6 战力估算，否则 AI 会把它当 4 战力而不敢进攻 / 误判自杀。
	var kse: Dictionary = sim.eff_of(String(u.get("cid", ""))).get(
		"on_attack_defend_solo_enemy", {})
	if not kse.is_empty():
		var foes_n = D.size() if role == "attacking" else A.size()
		if foes_n == 1:
			m += int(kse.get("buff_s", 0))
	return maxi(0, m)


## 规划期单位价值（与走位评分同量纲）：击杀价值（战力 + 效果密度）再按费用加权。
## 用于交换估值：换掉对手一张 5 战力引擎 ≫ 换掉一张 1 战力白板。


static func _ai_unit_value(sim: Variant, u: Dictionary) -> float:
	var v: Variant = sim._damage_kill_value(u)
	var c: Dictionary = sim.cards.get(String(u.get("cid", "")), {})
	v += minf(3.0, float(int(c.get("energy", 0))) * 0.5)
	return v * 6.0


## 规划期伤害分配模拟（只读，返回阵亡 uid）。
## 默认序与 assign_damage 一致：[后排]/索拉卡最后、[壁垒] 最先、其余按击杀价值降序。
## 不处理中娅/传奇救回等一次性救援（规划期保守按「会死」算）。


static func _ai_assign_forecast(sim: Variant, entries: Array, dmg: int) -> Array:
	var dead: Array = []
	if dmg <= 0 or entries.is_empty():
		return dead
	var order: Array = []
	for e in entries:
		if bool((e["u"] as Dictionary).get("immune", false)):
			continue
		order.append(e)
	order.sort_custom(func(a, b):
		var ua: Dictionary = a["u"]
		var ub: Dictionary = b["u"]
		var al: bool = bool(sim.eff_of(String(ua["cid"])).get("soraka_redirect", false)) \
			or bool(sim.eff_of(String(ua["cid"])).get("backline", false))
		var bl: bool = bool(sim.eff_of(String(ub["cid"])).get("soraka_redirect", false)) \
			or bool(sim.eff_of(String(ub["cid"])).get("backline", false))
		if al != bl:
			return bl
		var ab: bool = sim._is_bulwark_unit(ua)
		var bb: bool = sim._is_bulwark_unit(ub)
		if ab != bb:
			return ab
		return float(a["kill"]) > float(b["kill"]))
	var dragon = false
	if not order.is_empty():
		dragon = sim._any_damage_lethal(1 - int((order[0]["u"] as Dictionary)["side"]))
	var destroys_turn: Variant = sim.damage_destroys_turn == sim.turn
	for e in order:
		if dmg <= 0:
			break
		var u: Dictionary = e["u"]
		if bool(u.get("prevent_next_d", false)) and dmg > 0:
			continue
		var pv = int(u.get("prevent_d", 0))
		if pv > 0:
			var used_p = mini(pv, dmg)
			dmg -= used_p
			if dmg <= 0:
				break
		var m = int(e["might"])
		var cur = int(u.get("damage", 0))
		var need = m - cur
		if need <= 0:
			if m <= 0 and dmg > 0:
				dmg -= 1
			dead.append(int(u["uid"]))
			continue
		if dragon:
			dead.append(int(u["uid"]))
			dmg -= 1
			continue
		var take = mini(need, dmg)
		if bool(u.get("damage_double", false)):
			take = mini(need, dmg * 2)
			dmg -= int(ceil(float(take) / 2.0))
		else:
			dmg -= take
		if cur + take >= m or (destroys_turn and cur + take > 0):
			dead.append(int(u["uid"]))
	return dead


## v2：这张反应单位「值不值得跑真伤预测」——只查旧总和口径会低估的情况：
## [强攻N]/[坚守N]/[壁垒] 等身份加成，或战场上有已受伤单位。
## 常态（白板反应单位、无伤害）直接走总和判定，避免每个响应窗都重算全场战力。


static func _react_forecast_worth(sim: Variant, s: int, cid: String, bf: int) -> bool:
	var efx: Dictionary = sim.kw_of({"cid": cid, "side": s, "card": sim.cards.get(cid, {})})
	for k in ["assault", "defender", "bulwark", "assault_if_enemy_alone",
			"assault_per_enemy_here", "assault_per_gear", "might_if_lone_combat",
			"might_if_attacking_with_ally", "might_if_stunned_enemy_here",
			"duel_might_double", "no_combat_damage", "no_damage_unless_solo_ally",
			"might_equals_trash", "might_if_runes_ge"]:
		if efx.has(k):
			return true
	for u in sim.units_in_bf(s, bf) + sim.units_in_bf(1 - s, bf):
		if int((u as Dictionary).get("damage", 0)) > 0:
			return true
	return false


## v2：[伏击]/[反应] 单位按真伤预测估值——只值「把胜负翻过来」这一种收益。
## s = 考虑出牌的一方；atk 来自当前战斗的攻方。


static func _ai_react_unit_value(sim: Variant, s: int, cid: String, bf: int) -> float:
	var atk: Variant = int(sim.pending_combat_showdown.get("atk", s))
	var fu: Variant = sim._ai_fake_unit(s, cid, bf)
	if s == atk:
		var before: Dictionary = sim._ai_forecast_combat(s, bf)
		var after: Dictionary = sim._ai_forecast_combat(s, bf, fu)
		if bool(after.get("conquer", false)) and not bool(before.get("conquer", false)):
			return 40.0
		return 0.0
	var before2: Dictionary = sim._ai_forecast_combat(atk, bf)
	var after2: Dictionary = sim._ai_forecast_combat(atk, bf, {}, fu)
	if bool(after2.get("wiped", false)) and not bool(before2.get("wiped", false)):
		return 40.0
	return 0.0


## 战斗预测：按真实伤害分配模拟一次进攻（不看战力总和差）。
## 拿不拿得下战场取决于「守军是否真的死光且我方还有人」，而不是 ap > dp：
## 6[S] 单兵 vs 5[S]+1[S] 会白杀两个，总和差只有 1；反过来 1+1+1 vs 5 总和接近，
## 却是我方全灭。返回双方阵亡、召回与交换价值（trade = 对手损失 - 我方损失）。


static func _ai_forecast_combat(sim: Variant, s: int, bf: int, extra: Dictionary = {},
		extra_def: Dictionary = {}) -> Dictionary:
	if bf < 0:
		return {}
	var A: Array = sim.units_in_bf(s, bf)
	var D: Array = sim.units_in_bf(1 - s, bf)
	if not extra.is_empty():
		var dup = false
		for x in A:
			if int((x as Dictionary)["uid"]) == int(extra["uid"]):
				dup = true
				break
		if not dup:
			A = A.duplicate()
			A.append(extra)
	if not extra_def.is_empty():
		var dupd = false
		for x in D:
			if int((x as Dictionary)["uid"]) == int(extra_def["uid"]):
				dupd = true
				break
		if not dupd:
			D = D.duplicate()
			D.append(extra_def)
	if A.is_empty() or D.is_empty():
		return {}
	var a_entries: Array = []
	var d_entries: Array = []
	var ap = 0
	var dp = 0
	for u in A:
		var m: Variant = sim._ai_combat_might(u, "attacking", bf, A, D)
		ap += m
		a_entries.append({"u": u, "might": m, "kill": sim._damage_kill_value(u)})
	for u in D:
		var m: Variant = sim._ai_combat_might(u, "defending", bf, A, D)
		dp += m
		d_entries.append({"u": u, "might": m, "kill": sim._damage_kill_value(u)})
	var a_dead: Array = sim._ai_assign_forecast(a_entries, dp)
	var d_dead: Array = sim._ai_assign_forecast(d_entries, ap)
	var a_left = 0
	var d_left = 0
	var my_loss = 0.0
	var foe_loss = 0.0
	for e in a_entries:
		if (a_dead as Array).has(int((e["u"] as Dictionary)["uid"])):
			my_loss += sim._ai_unit_value(e["u"])
		else:
			a_left += 1
	for e in d_entries:
		if (d_dead as Array).has(int((e["u"] as Dictionary)["uid"])):
			foe_loss += sim._ai_unit_value(e["u"])
		else:
			d_left += 1
	return {
		"ap": ap, "dp": dp,
		"my_dead": a_dead, "foe_dead": d_dead,
		"my_loss": my_loss, "foe_loss": foe_loss,
		"trade": foe_loss - my_loss,
		"conquer": d_left == 0 and a_left > 0,
		"wiped": a_left == 0 and d_left > 0,
		"both_dead": a_left == 0 and d_left == 0,
		"recall_n": a_left if d_left > 0 else 0,
	}


## v2：伤害法术的第二种用法——把守军打到「本回合的进攻从亏本变成划算」。
## 只在没有直接致死目标时调用；逐目标试算（最多 3 个，按战力从高到低），
## 只有「打完之后最好的一手就是打这个战场」且价值比不放法术明显更高才施放。
## 返回要打的敌方 uid（-1 = 不值得）。


static func _ai_damage_enabler(sim: Variant, s: int, n: int, targets: Array) -> int:
	if n <= 0 or targets.is_empty():
		return -1
	var rng_saved: int = sim.rng.state
	var base_top = 0.0
	var base_scored: Array = sim._ai_scored_moves(s)
	if not base_scored.is_empty():
		base_top = float((base_scored[0] as Dictionary).get("v", 0.0))
	var cands: Array = targets.duplicate()
	cands.sort_custom(func(a, b): return sim._eff_might(a) > sim._eff_might(b))
	var best_uid = -1
	var best_gain = 15.0
	for i in range(mini(3, cands.size())):
		var u: Dictionary = cands[i]
		var tb: Variant = sim.bf_of(int(u.get("col", -1)), int(u.get("row", -1)))
		if tb < 0:
			continue
		sim.rng.state = rng_saved
		var old = int(u.get("damage", 0))
		u["damage"] = old + n
		sim._move_scored_cache.clear()
		var after: Array = sim._ai_scored_moves(s)
		u["damage"] = old
		if after.is_empty():
			continue
		var a: Dictionary = (after[0] as Dictionary).get("a", {})
		# 只有「最好的一手就是打这个战场」才能说明这张伤害牌改变了决策。
		if sim.bf_of(int(a.get("c", -1)), int(a.get("r", -1))) != tb:
			continue
		var gain = float((after[0] as Dictionary).get("v", 0.0)) - base_top
		if gain > best_gain:
			best_gain = gain
			best_uid = int(u["uid"])
	sim._move_scored_cache.clear()
	sim.rng.state = rng_saved
	return best_uid


## AI 规划期的「防守方战力」：把单位按 defending 身份计算，但不写回任何状态。
## _eff_might 的规划缓存 key 不含 defending，所以这里必须绕过缓存直接算，
## 否则会读回平时战力的旧值（2026-11-21 战报：无极剑圣独守 +2 被漏算，
## AI 把 4 vs 4 的平手误判成 4 vs 2 的稳赢 + 征服）。


static func _ai_defender_might(sim: Variant, u: Dictionary) -> int:
	if sim.bf_of(int(u.get("col", -1)), int(u.get("row", -1))) < 0:
		return sim._eff_might(u)
	return sim._ai_role_might(u, "defending")


## 各战场的双方战力总和 / 己方单位数（移动评分用；同一次决策内可缓存）。


static func _compute_move_sums(sim: Variant, s: int) -> Dictionary:
	return sim.BATTLE_AI_MOVES._compute_move_sums(sim, s)
## AI 移动评估：所有未横置己方单位的可达落点按评分排序。
## 评分同时考虑：
##   · 得分节奏：能新征服一处未计分战场 → 大幅加分；只差 1 分时征服直接加分；
##   · 战场收益：抢到/剥夺一处有「据守 / 征服」收益的战场（帝柳之林等）加分；
##   · 据守价值：离开己方唯一控制的战场 → 扣分（可能丢掉下个开始阶段的 1 分）；
##   · 进攻风险：用「对手剩余费用 + 弃牌堆推断的剩余解牌」折算威胁，
##     打不过/可能被反制时不换取亏本交换。


static func _ai_move_actions(sim: Variant, s: int, top_n: int) -> Array:
	return sim.BATTLE_AI_MOVES._ai_move_actions(sim, s, top_n)
## 完整候选评分（带分数）。only_uid / only_tb 用于 buff 试算时只重算受影响的候选。


static func _plan_scored_moves(sim: Variant, s: int) -> Array:
	return sim.BATTLE_AI_MOVES._plan_scored_moves(sim, s)


static func _ai_scored_moves(sim: Variant, s: int, only_uid: int = -1, only_tb: int = -99) -> Array:
	return sim.BATTLE_AI_MOVES._ai_scored_moves(sim, s, only_uid, only_tb)
## 临时增益（先打再问等「本回合 [S]+N」）值不值得打：
## 模拟给 u 加上增益后重跑一次走位评分，只有「最优走位正是 u 冲进一处有敌军的
## 战场」才算有收益 —— 覆盖「场上不够打，交法术后正好能打」的组合，同时排除
## 「buff 给了基地休眠单位，随后却去空场白拿分」的浪费。
## 返回 {} 表示别打；否则返回那一步 move 动作。


static func _ai_buff_commit(sim: Variant, s: int, u: Dictionary, gain: int) -> Dictionary:
	if gain <= 0 or bool(u.get("exhausted", false)):
		return {}
	var uid = int(u["uid"])
	var from_bf: Variant = sim.bf_of(int(u["col"]), int(u["row"]))
	if sim.prof_seg:
		sim.prof_seg_n["bc:base"] = int(sim.prof_seg_n.get("bc:base", 0)) \
			+ (1 if from_bf < 0 else 0)
	# 基准分数：不受本次 buff 影响的候选（u 自己的候选、以及落点 = u 所在战场的候选
	# 以外）。无 buff 的完整评分同时给 plan 的移动决策复用，不会白算。
	var base_scored: Array = sim._plan_scored_moves(s)
	var base_v = -1e30
	for e in base_scored:
		var ea: Dictionary = e["a"]
		if int(ea.get("uid", -1)) == uid:
			continue
		if sim.bf_of(int(ea.get("c", -1)), int(ea.get("r", -1))) == from_bf:
			continue
		base_v = maxf(base_v, float(e["v"]))
	# 只重算受 buff 影响的候选：u 自己 + 其他单位落点 = u 所在战场。
	var old_buff = int(u.get("buff_s", 0))
	u["buff_s"] = old_buff + gain
	# 走位评分里有同分抖动：这里只做试算，必须还原 RNG，避免影响真实抽牌/洗牌。
	var rng_state: int = sim.rng.state
	sim._move_buff_ctx = {"bf": from_bf, "gain": gain}
	var own_scored: Array = sim._ai_scored_moves(s, uid)
	var touched_scored: Array = [] if from_bf < 0 else sim._ai_scored_moves(s, -1, from_bf)
	sim._move_buff_ctx = {}
	sim.rng.state = rng_state
	u["buff_s"] = old_buff
	if own_scored.is_empty():
		return {}
	var own_best: Dictionary = own_scored[0]
	for e2 in touched_scored:
		if int((e2["a"] as Dictionary).get("uid", -1)) == uid:
			continue
		base_v = maxf(base_v, float(e2["v"]))
	if float(own_best["v"]) <= base_v:
		return {}
	var mv: Dictionary = own_best["a"]
	var tb: Variant = sim.bf_of(int(mv.get("c", -1)), int(mv.get("r", -1)))
	if tb < 0 or sim.units_in_bf(1 - s, tb).is_empty():
		return {}
	if sim.prof_seg:
		sim.prof_seg_n["bc:hit"] = int(sim.prof_seg_n.get("bc:hit", 0)) + 1
	return mv




static func _ai_holds_only(sim: Variant, opp: int, tb: int) -> bool:
	return sim.AIPLANNER._ai_holds_only(sim, opp, tb)




static func ai_guard_legion(sim: Variant, s: int, a: Dictionary) -> Dictionary:
	return sim.AIPLANNER.ai_guard_legion(sim, s, a)




static func ai_guard_move(sim: Variant, s: int, a: Dictionary) -> Dictionary:
	return sim.AIPLANNER.ai_guard_move(sim, s, a)




static func _free_conquest_move(sim: Variant, s: int, moves: Array = []) -> Dictionary:
	return sim.AIPLANNER._free_conquest_move(sim, s, moves)




static func ai_guard_end(sim: Variant, s: int, a: Dictionary) -> Dictionary:
	return sim.AIPLANNER.ai_guard_end(sim, s, a)




static func _move_scores_now(sim: Variant, s: int, a: Dictionary) -> bool:
	return sim.AIPLANNER._move_scores_now(sim, s, a)

## 决策点枚举：当前局面下所有可行动作（对局分裂 / 决策评估用）。
## 与 plan_action 不同：不受铺场门槛限制——所有合理候选都会列出，
## 由分裂评估工具逐个重放分叉、用结局反推哪个决策正确。


static func enumerate_actions(sim: Variant, s: int) -> Array:
	return sim.ACTION_SPACE.enumerate_actions(sim, s)



static func note_decision(sim: Variant, a: Dictionary) -> void:
	sim.AIPLANNER.note_decision(sim, a)




static func plan_action(sim: Variant, s: int) -> Dictionary:
	return sim.AIPLANNER.plan_action(sim, s)




static func _trace_decision(sim: Variant, kind: String, s: int, a: Dictionary, idx: int = -1) -> void:
	sim.AIPLANNER._trace_decision(sim, kind, s, a, idx)




static func _plan_action_impl(sim: Variant, s: int) -> Dictionary:
	return sim.AIPLANNER._plan_action_impl(sim, s)


## 游戏内待决钩子（BC_PENDING=1）：只有 BC / PPO 档、且权重可用时接管。
## 其他档位（标准 / 强化守卫 / 普通）返回 false，保持原启发式。
## 调试日志条数上限：默认 12，BC_DEBUG_MAX 可放开（整局 parity 排查用）。


static func _bc_debug_cap(sim: Variant) -> int:
	var e = OS.get_environment("BC_DEBUG_MAX")
	return int(e) if e != "" else 12




static func _pimc_league_on(sim: Variant) -> bool:
	# 只给游戏内「联赛」档打牌用（专家 = pre-PIMC 纯 PPO）；headless（训练/回归/评估）
	# 一律关闭，避免把 PIMC 的延迟带进训练。PIMC_LEAGUE=0 / PIMC_EXPERT=0 可显式关。
	if OS.get_environment("PIMC_LEAGUE") == "0" \
			or OS.get_environment("PIMC_EXPERT") == "0":
		return false
	if DisplayServer.get_name() == "headless" \
			and OS.get_environment("PIMC_HEADLESS") != "1":
		return false
	# wild 的专家权重没有 value head，PIMC 会退回启发式估值（评估为负）；
	# 只给标准格式启用，wild 保持原 PPO。
	if String(sim.format) != "normal":
		return false
	return true




static func _bc_pending_hook(sim: Variant, _sim: Variant, s: int) -> bool:
	if OS.get_environment("BC_AUTO_PENDING") == "1":
		return false   # 诊断用：待决全部交回引擎自动（启发式）
	if String(sim.ai_strength_for(s)) not in ["bc", "ppo", "league"]:
		return false
	# 必须真的有待决：_ai_cycle_decide 会在开响应窗之前先问一次钩子，
	# 这时 pending_actor()=-1；若放行，DI.options(allow_pending=true) 会回落到
	# 主阶段动作，把「一个主阶段动作」错误地当成响应结算（服务端曾因此多走
	# end/move，游戏内则直接失败 → 整局分叉）。
	if int(sim.pending_actor()) != s:
		return false
	var bs: Variant = sim._bc_script()
	if bs == null or not bs.active(sim, s):
		return false
	var idx: int = int(bs.pick_pending_index(sim, s, sim.bc_history))
	# 联赛档 PIMC：只在关键战斗待决（响应窗/反制/对决开环 + 伤害分配）接管。
	# 4 世界 + PPO value head；打牌超时可接受，训练/headless 已在 _pimc_league_on 关闭。
	if String(sim.ai_strength_for(s)) == "league" and sim._pimc_league_on() \
			and (not sim.pending_counter.is_empty() or not sim.pending_damage.is_empty()
				or (sim._pimc_target_on() and not sim.pending_target.is_empty())):
		var pimc_script: Variant = sim._pimc_script()
		if pimc_script != null and not pimc_script.busy():
			var pimc = pimc_script.new()
			var rr: Dictionary = pimc.choose_pending(sim, s, 4, 240, idx)
			if not rr.is_empty() and sim.pending_choice_apply(s, int(rr["idx"])):
				return true
	if OS.get_environment("BC_DEBUG") == "1" and sim._dbg_pend < sim._bc_debug_cap():
		sim._dbg_pend += 1
		var opts: Variant = sim.pending_choice_options(s)
		var act: Dictionary = {}
		if idx >= 0 and idx < opts.size():
			act = opts[idx] as Dictionary
		print("[GS_P] s=", s, " pa=", sim.pending_actor(), " idx=", idx,
			" n=", opts.size(), " kind=", String(sim.pending_target.get("kind", "")),
			" pc=", sim.pending_counter.keys(), " act=", act)
	if idx < 0:
		return false
	return sim.pending_choice_apply(s, idx)


## 游戏内调度钩子（BC_PENDING=1）：BC / PPO 档用权重选换牌子集。


static func _bc_mulligan_hook(sim: Variant, _sim: Variant, s: int) -> bool:
	if String(sim.ai_strength_for(s)) not in ["bc", "ppo", "league"]:
		if OS.get_environment("BC_DEBUG") == "1":
			print("[HOOK_MUL] s=", s, " skip strength=", sim.ai_strength_for(s))
		return false
	var bs: Variant = sim._bc_script()
	if bs == null or not bs.active(sim, s):
		if OS.get_environment("BC_DEBUG") == "1":
			print("[HOOK_MUL] s=", s, " inactive")
		return false
	var idx: int = int(bs.pick_mulligan_index(sim, s, sim.bc_history))
	if OS.get_environment("BC_DEBUG") == "1":
		print("[HOOK_MUL] s=", s, " active idx=", idx)
	if idx < 0:
		return false
	return sim.mulligan_apply(s, idx)


## 备牌阶段：BC/PPO 档用权重选换备计划；不可用回落 DeckAI。


static func _bc_sideboard_hook(sim: Variant, _sim: Variant, s: int) -> bool:
	if String(sim.ai_strength_for(s)) not in ["bc", "ppo", "league"]:
		if OS.get_environment("BC_DEBUG") == "1":
			print("[HOOK_SB] s=", s, " skip strength=", sim.ai_strength_for(s))
		return false
	var bs: Variant = sim._bc_script()
	if bs == null or not bs.active(sim, s):
		if OS.get_environment("BC_DEBUG") == "1":
			print("[HOOK_SB] s=", s, " inactive")
		return false
	var idx: int = int(bs.pick_sideboard_index(sim, s, sim.bc_history))
	if OS.get_environment("BC_DEBUG") == "1":
		print("[HOOK_SB] s=", s, " active idx=", idx)
	if idx < 0:
		return false
	return sim.sideboard_apply(s, idx)


## 运行时加载 BCPolicy（避免 BattleSim ↔ DecisionInterface 的循环 preload）。


static func _bc_script(sim: Variant) -> GDScript:
	if sim._bc_policy_script == null:
		sim._bc_policy_script = load("res://scripts/BCPolicy.gd") as GDScript
	return sim._bc_policy_script


## 运行时加载 PIMC（同上，避免循环 preload）。


static func _pimc_script(sim: Variant) -> GDScript:
	if sim._pimc_script_cache == null:
		sim._pimc_script_cache = load("res://scripts/PIMC.gd") as GDScript
	return sim._pimc_script_cache


## PIMC 接管面开关（2026-12-09）：
##   PIMC_ATTACK=0 关攻击宣言重排；PIMC_TARGET=0 关普通选目标接管。


static func _pimc_attack_on(sim: Variant) -> bool:
	return OS.get_environment("PIMC_ATTACK") != "0"




static func _pimc_target_on(sim: Variant) -> bool:
	return OS.get_environment("PIMC_TARGET") != "0"


## 攻击宣言候选：BC/PPO 首选 + 走位候选（去重、最多 4 个）。


static func _pimc_attack_candidates(sim: Variant, s: int, prior: Dictionary) -> Array:
	var out: Array = [prior]
	var seen: Variant = {sim._pimc_act_sig(prior): true}
	for mv_v in sim._ai_move_actions(s, 3):
		var mv: Dictionary = mv_v as Dictionary
		var sig: Variant = sim._pimc_act_sig(mv)
		if seen.has(sig):
			continue
		seen[sig] = true
		out.append(mv)
		if out.size() >= 4:
			break
	return out


## 动作身份：只比较改变局面语义的字段（与 tools/ppo_actor.gd 的 _akey 同口径）。


static func _pimc_act_sig(sim: Variant, a: Dictionary) -> String:
	var t = String(a.get("type", ""))
	match t:
		"move":
			return "move|%d|%d|%d" % [int(a.get("uid", -1)),
				int(a.get("c", -99)), int(a.get("r", -99))]
		"equip":
			return "equip|%d" % int(a.get("gu", -1))
		"empower":
			return "empower|%d|%d" % [int(a.get("uid", -1)), int(a.get("guid", -1))]
		"play", "gear", "spell", "ambush_set":
			return "%s|%d" % [t, int(a.get("hi", -1))]
		"ambush_flip":
			return "ambush_flip|%d" % int(a.get("idx", -1))
		"hero", "legend_t", "end":
			return t
	return t


## v4：这张牌能不能在对手回合的响应窗里用（战斗型 [反应] / [迅捷]）。


static func _ai_is_combat_reaction(sim: Variant, cid: String) -> bool:
	if not bool(sim.eff_of(cid).get("reaction", false)) 			and not bool(sim.eff_of(cid).get("quick", false)):
		return false
	if sim._is_react_unit_card(cid):
		return true
	var sp: Dictionary = sim.spell_of(cid)
	if sp.is_empty():
		return false
	for op in (sp.get("ops", []) as Array):
		var on = String((op as Dictionary).get("op", ""))
		if on in ["damage", "debuff_s", "stun", "stun_s", "buff_s", "double_might",
				"buff_and_debuff", "swap_might", "assault", "destroy", "destroy_unit",
				"bounce", "move_base"]:
			return true
	return false


## v4：下回合的「反应费」保留。只有同时满足才留 1–2 费：
##   ① 手里有便宜的战斗型 [反应]（≤2 费，现在付得起）；
##   ② 有双方都有单位的战场，用对手身份预测「他会赚」，且我方损失够大。
## 差 1 分就赢 / 没有危险时返回 0（不破坏抢分节奏）。
## 多段伤害的后续补刀估计：手里还有没有能对同一目标补伤害的多段法术。
## 星落(3) + 比港(1) 可让 4 战力目标 3+1 死亡；第一发选目标时要为这一发留好目标。


static func _ai_followup_multi_damage(sim: Variant, s: int, exclude_cid: String) -> int:
	var best = 0
	for cid_v in (sim.ps[s]["hand"] as Array):
		var cid = String(cid_v)
		if cid == "" or cid == exclude_cid:
			continue
		if not sim.can_play_for(s, cid):
			continue
		var eff: Dictionary = sim.eff_of(cid)
		if String(eff.get("template", "")) == "spell_multi_damage":
			best = maxi(best, int(eff.get("n", 0)))
		for op_v in (eff.get("ops", []) as Array):
			var op = op_v as Dictionary
			if String(op.get("op", "")) == "rad_damage" \
					and int(op.get("shots", 1)) > 1:
				best = maxi(best, int(op.get("n", 0)))
	return best


## 整手伤害/减益预算：除当前牌外，手里还能对同一目标投入多少伤害/减益。
## 覆盖星落/spell_multi_damage、星芒/暴雨/风箱的 damage ops、比港 rad_damage、
## 千尾 debuff_all_enemy、敲诈 debuff_s。用于第一发就为后续补刀选目标。


static func _ai_combo_budget(sim: Variant, s: int, exclude_cid: String, target: Dictionary) -> int:
	var budget = 0
	var t_bf: Variant = sim.bf_of(int(target.get("col", -1)), int(target.get("row", -1)))
	for cid_v in (sim.ps[s]["hand"] as Array):
		var cid = String(cid_v)
		if cid == "" or cid == exclude_cid or not sim.cards.has(cid):
			continue
		# 预算只估算「这回合打得起」的牌：领域/临时禁牌由 deck 构造保证，
		# 这里不调用 can_play_for（它依赖当前传奇领域，测试/换备期会误判）。
		if int((sim.cards[cid] as Dictionary).get("energy", 0)) > sim.available_energy(s):
			continue
		var eff: Dictionary = sim.eff_of(cid)
		var ops: Array = []
		if eff.has("ops"):
			ops += (eff.get("ops", []) as Array)
		var sp_eff: Dictionary = sim.spell_of(cid)
		if sp_eff.has("ops"):
			ops += (sp_eff.get("ops", []) as Array)
		if eff.has("on_play"):
			ops += (eff.get("on_play", []) as Array)
		var echo_mult = 2 if (eff.has("echo") or sp_eff.has("echo")) else 1
		var card_add = 0
		# spell_multi_damage 模板（星落）
		if String(eff.get("template", "")) == "spell_multi_damage":
			card_add += int(eff.get("n", 0))
		for op_v in ops:
			var op = op_v as Dictionary
			var opn = String(op.get("op", ""))
			match opn:
				"damage":
					if bool(op.get("bf_only", false)) and t_bf < 0:
						continue
					var n_d = int(op.get("n", 0))
					var shots_d = int(op.get("shots", 1))
					if bool(op.get("exclude_prev", false)):
						card_add += n_d
					else:
						card_add += n_d * maxi(1, shots_d)
				"rad_damage":
					# 比港：每个目标最多吃一发；额外 shots 是给别的目标的。
					card_add += int(op.get("n", 0))
				"debuff_all_enemy":
					card_add += int(op.get("n", 0))
				"debuff_s":
					if String(op.get("scope", "any")) != "own":
						card_add += int(op.get("n", 0))
		# [回响]（风箱炎息 / 完美谢幕）：能再支付一次 → 同一目标再吃一轮。
		budget += card_add * echo_mult
	return budget


## [回响] 确认：这次重复能不能多杀至少一个敌人？能则返回第一个可支付选项，
## 否则 -1（结束）。用于风箱炎息重复到 5 个目标、星落回响等。


static func _ai_echo_pick(sim: Variant, s: int) -> int:
	var q: Variant = sim.pending_echo_repeat
	if q.is_empty() or int(q.get("side", -1)) != s:
		return -1
	var idxs: Array = q.get("indices", [])
	if String(q.get("phase", "")) == "mode":
		for i in range(idxs.size()):
			if int(idxs[i]) >= 0:
				return i
		return -1
	var cid: Variant = String(sim.echo_repeat.get("cid", ""))
	if cid == "":
		return -1
	var eff: Dictionary = sim.eff_of(cid)
	var sp: Dictionary = sim.spell_of(cid)
	var ops: Array = []
	if eff.has("ops"):
		ops += (eff.get("ops", []) as Array)
	if sp.has("ops"):
		ops += (sp.get("ops", []) as Array)
	if eff.has("on_play"):
		ops += (eff.get("on_play", []) as Array)
	var add = 0
	for op_v in ops:
		var op = op_v as Dictionary
		var on = String(op.get("op", ""))
		if on == "damage" or on == "rad_damage":
			add += int(op.get("n", 0))
		elif on == "debuff_all_enemy" or on == "debuff_s":
			add += int(op.get("n", 0))
	if String(eff.get("template", "")) == "spell_multi_damage":
		add += int(eff.get("n", 0))
	if add <= 0:
		return -1
	var kills = 0
	for u in sim.units:
		if int(u["side"]) == s:
			continue
		var dmg = int(u.get("damage", 0))
		var might: Variant = sim._eff_might(u)
		if dmg < might and dmg + add >= might:
			kills += 1
	if kills <= 0:
		return -1
	for i in range(idxs.size()):
		if int(idxs[i]) >= 0:
			return i
	return -1


## 这张牌自带的减战（千尾 -3 全体 / 敲诈 -1）能让手里伤害多杀几个敌人？
## 返回值直接加到出牌性价比上：先打减战，再打伤害。


static func _ai_combo_debuff_bonus(sim: Variant, s: int, cid: String) -> float:
	var eff: Dictionary = sim.eff_of(cid)
	var ops: Array = []
	if eff.has("ops"):
		ops += (eff.get("ops", []) as Array)
	var sp: Dictionary = sim.spell_of(cid)
	if sp.has("ops"):
		ops += (sp.get("ops", []) as Array)
	if eff.has("on_play"):
		ops += (eff.get("on_play", []) as Array)
	var deb = 0
	var all_deb = 0
	for op_v in ops:
		var op = op_v as Dictionary
		var on = String(op.get("op", ""))
		if on == "debuff_all_enemy":
			deb += int(op.get("n", 0))
			all_deb += int(op.get("n", 0))
		elif on == "debuff_s" and String(op.get("scope", "any")) != "own":
			deb += int(op.get("n", 0))
	if deb <= 0:
		return 0.0
	var extra = 0
	for u in sim.units:
		if int(u["side"]) == s:
			continue
		var dmg_now = int(u.get("damage", 0))
		var might: Variant = sim._eff_might(u)
		if dmg_now >= might:
			continue
		var budget: Variant = sim._ai_combo_budget(s, cid, u)
		# 这张牌的减战只对该目标生效（debuff_s）；全体减战对所有敌人。
		var d_here = all_deb if all_deb > 0 else deb
		if dmg_now + budget < might and dmg_now + d_here + budget >= might:
			extra += 1
	return 40.0 * float(extra)


## 法术版：手里有「减战后能多杀」的法术时，先打它（敲诈 → 星落）。


static func _ai_combo_debuff_spell_action(sim: Variant, s: int) -> Dictionary:
	var hand: Array = sim.ps[s]["hand"]
	for i in range(hand.size()):
		var cid = String(hand[i])
		if not sim.is_spell(cid) or not sim.can_play_for(s, cid):
			continue
		if sim._ai_combo_debuff_bonus(s, cid) <= 0.0:
			continue
		var sa: Dictionary = sim._ai_spell_action(s, i)
		if not sa.is_empty():
			return sa
	return {}




static func _ai_mana_reserve(sim: Variant, s: int) -> int:
	if sim._heur_v(s) < 4:
		return 0
	if int(sim.ps[s]["score"]) >= sim.win_score() - 1:
		return 0
	var best = 99
	for cid in (sim.ps[s]["hand"] as Array):
		var sc = String(cid)
		if sc == "" or not sim.can_play_for(s, sc):
			continue
		var cost: Variant = int((sim.cards.get(sc, {}) as Dictionary).get("energy", 0))
		if cost <= 0 or cost > 2 or cost >= best:
			continue
		if not sim._ai_is_combat_reaction(sc):
			continue
		best = cost
	if best == 99:
		return 0
	var danger = 0.0
	for bf in range(3 if sim.pit_active else 2):
		if sim.units_in_bf(s, bf).is_empty() or sim.units_in_bf(1 - s, bf).is_empty():
			continue
		var fc: Dictionary = sim._ai_forecast_combat(1 - s, bf)
		if fc.is_empty():
			continue
		# fc 以对手为攻方：foe_loss = 我方损失，my_loss = 对手损失。
		var my_loss = float(fc.get("foe_loss", 0.0))
		var his_loss = float(fc.get("my_loss", 0.0))
		if my_loss > his_loss + 10.0 and my_loss >= 40.0:
			danger += my_loss - his_loss
	return best if danger > 0.0 else 0





static func _plan_action_heuristic(sim: Variant, s: int) -> Dictionary:
	return sim.AIPLANNER._plan_action_heuristic(sim, s)


## 动作入口包装：动作/效果结算完后检查「单位变为 [强力]」的传奇触发。


static func apply_action(sim: Variant, a: Dictionary) -> String:
	return sim.BATTLE_APPLY_ACTION.apply_action(sim, a)
## 星籁歌姬减费「期权」是否成立：传奇活跃 + 3 名友方单位 + 法术面费 ≥2。
## 可打出性（play_block_reason）与打出时的浮层条件必须同一口径。


static func _siren_discount_available(sim: Variant, s: int, cid: String) -> bool:
	return sim.BATTLE_APPLY_ACTION._siren_discount_available(sim, s, cid)
## 星籁歌姬：休眠传奇 + 3 名战力最低的友方单位，令本次法术费用 -2。


static func _apply_legend_siren(sim: Variant, s: int) -> bool:
	return sim.BATTLE_APPLY_ACTION._apply_legend_siren(sim, s)
## 沙漠死神：使用法力费用 ≥7 的主动技能时触发（单位 / 装备 [T]）。


static func _legend_ability_trigger(sim: Variant, s: int, energy: int) -> void:
	return sim.BATTLE_APPLY_ACTION._legend_ability_trigger(sim, s, energy)
## 无双剑姬：单位有效战力跨过 5（[强力]）时触发；跌回后再涨可以再次触发。
## 若此刻已有别的待决浮层（选目标 / 额外费用 / 弃牌），先不记 strong_state，
## 等浮层清空后的下一次扫描再问——否则触发会被静默吞掉（08:10 战报 T2：
## 暴走把「竞技场新人」加到 5[S]，但确认页占着 pending_target，传奇没弹）。


static func _scan_strong_units(sim: Variant) -> void:
	return sim.BATTLE_APPLY_ACTION._scan_strong_units(sim)
## 只在没有待决浮层时补扫：出牌 / 装配这类直接入口结算完后调用，
## 保证「单位一进场或装备一贴上就变 [强力]」的传奇触发不依赖后续是否有链项。


static func _scan_strong_units_if_idle(sim: Variant) -> void:
	return sim.BATTLE_APPLY_ACTION._scan_strong_units_if_idle(sim)
## 策略侧手动支付：给出「自动 / 保主色 / 保副色」几种符文偏好。
## 只影响横置/回收的优先顺序；实际支付仍由 _pay_single / spend_runes 兜底。


static func _payment_plans_for(sim: Variant, s: int, a: Dictionary) -> Array:
	return sim.BATTLE_APPLY_ACTION._payment_plans_for(sim, s, a)


static func _apply_payment_plan(sim: Variant, idx: int) -> bool:
	return sim.BATTLE_APPLY_ACTION._apply_payment_plan(sim, idx)


static func _apply_action_inner(sim: Variant, a: Dictionary) -> String:
	return sim.BATTLE_APPLY_ACTION._apply_action_inner(sim, a)


static func run_game(sim: Variant, max_turns: int = 60) -> Dictionary:
	return sim.BATTLE_RUN.run_game(sim, max_turns)


static func invariants(sim: Variant) -> Array:
	return sim.BATTLE_RUN.invariants(sim)
# ---------- 人类决策采集（离线模仿学习） ----------
## 把人类实际打出的动作，连同当时 AI 会枚举到的候选，写成一行行 JSONL。
## 只写 user://human_decisions/<传奇id>.jsonl，不改变任何对局逻辑；
## 训练：node tools/train_policy.js --mode=imitate --in=<该目录>
##   （imitate 模式把 chosen 当标签，不需要 win；「像人类一样打分」）
