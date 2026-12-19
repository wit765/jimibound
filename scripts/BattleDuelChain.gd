extends RefCounted
## BattleDuelChain（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func chain_depth(sim: Variant) -> int:
	return sim.spell_chain.size()




static func chain_is_head(sim: Variant) -> bool:
	return sim.spell_chain.is_empty()




static func chain_push(sim: Variant, s: int, cid: String, timing: String) -> void:
	sim.spell_chain.append({"side": s, "cid": cid, "timing": timing})
	sim.cue_fired.emit("chain_trigger", {"side": s, "depth": sim.spell_chain.size()})
	sim.log_line("  法术对决链：压入「%s」[%s] → 链深 %d（后发先至）" % [
		sim.card_name(cid), timing, sim.spell_chain.size()], "sys")




static func chain_resolve_order(sim: Variant) -> Array:
	var out: Array = []
	for i in range(sim.spell_chain.size() - 1, -1, -1):
		out.append(sim.spell_chain[i])
	return out




static func chain_head_timing(sim: Variant) -> String:
	if sim.spell_chain.is_empty():
		return ""
	return String((sim.spell_chain[0] as Dictionary).get("timing", ""))




static func chain_clear(sim: Variant) -> void:
	if not sim.spell_chain.is_empty():
		sim.spell_chain.clear()
	sim.deferred_trigger_items.clear()
	sim.pending_death_triggers.clear()




static func clear_transients_for_victory(sim: Variant) -> void:
	if sim.winner == -1:
		return
	var kept_lines: Array = (sim.lines as Array).duplicate()
	sim.BATTLE_SNAPSHOT.clear_transient_for_replay_impl(sim)
	sim.lines = kept_lines
	# _clear_transient_for_replay 没覆盖到的几个待决桶。
	sim.pending_permutation = {}
	sim.pending_payment = {}
	sim.pending_battles = []
	sim._pending_spell_cast = {}
	sim._pending_battle_busy = false
	sim._duel_open_passed = {}
	sim._duel_open_resume = {}
	sim._pending_mirror = {}
	sim.bf_peak_pending = [0, 0]
	sim.rad_bomb_pending = [0, 0]




static func _timing_flags(sim: Variant, cid: String) -> Dictionary:
	if sim._timing_flags_cache.has(cid):
		return sim._timing_flags_cache[cid]
	var eff: Variant = sim.all_kw_of(cid)
	var reaction = bool(eff.get("reaction", false))
	var quick = bool(eff.get("quick", false))
	# [伏击] 卡的 kw 列表里会混入「反应」——那是关键词说明括号里的「作为[反应]牌」，
	# 不是独立的 [反应] 时机。伏击的反应资格由 vanguard 路径 + 落点校验负责。
	var vanguard_unit: Variant = sim._is_unit_card(cid) and bool(eff.get("vanguard", false))
	# 效果表并非每张卡都显式写了 reaction/quick（OGN 的「责退」等只写在卡面文本里）。
	# 表里没有时机标记时，回落到卡牌数据的 kw / 描述，避免把 [迅捷]/[反应] 当成普通牌。
	if not reaction and not quick:
		var cd: Dictionary = sim.cards.get(cid, {})
		for k in (cd.get("kw", []) as Array):
			var ks = String(k)
			if ks.begins_with("迅捷"):
				quick = true
			elif ks.begins_with("反应") and not vanguard_unit:
				reaction = true
		# 单位卡不做描述回退：卡面上的 [反应] 常出现在「[伏击]（你可以选择将我
		# 作为[反应]牌…）」或指示物说明的括号里，不能当成单位自身的时机许可。
		# 单位真正的 [反应] 由效果表 / kw 显式声明；[伏击] 另走 vanguard 路径。
		if not reaction and not quick and not sim._is_unit_card(cid):
			var desc = String(cd.get("description", cd.get("desc", "")))
			if desc.contains("[迅捷]"):
				quick = true
			elif desc.contains("[反应]"):
				reaction = true
	var tf_out = {"reaction": reaction, "quick": quick}
	sim._timing_flags_cache[cid] = tf_out
	return tf_out




static func timing_block_reason(sim: Variant, s: int, cid: String) -> String:
	var tf: Variant = sim._timing_flags(cid)
	var is_reaction = bool(tf.get("reaction", false))
	var is_quick = bool(tf.get("quick", false))
	var is_flip: Variant = bool(sim.eff_of(cid).get("ambush", false)) \
		or bool(sim.eff_of(cid).get("hidden", false))
	# 嘉文四世：你拥有的 [部署] 装备具有 [迅捷]。
	if not is_quick and not is_reaction and s >= 0 \
			and sim.primary_type(sim.cards.get(cid, {})) == sim.CT_GEAR \
			and bool(sim.eff_of(cid).get("deploy", false)) \
			and sim._has_gear_deploy_quick_aura(s):
		is_quick = true
	# 卡莎（RAD）：只要她处于法术对决中，你的法术便具有 [反应]。
	if not is_reaction and s >= 0 and sim._is_spell_card(sim.cards.get(cid, {})) \
			and sim._spells_reaction_in_duel(s):
		is_reaction = true
	# [反应] / [待命] / [潜伏]：任意时机、链任意深度可插队 → 无条件放行
	if is_reaction or is_flip:
		return ""
	# [伏击]（822.1.b）：打到「有己方单位的战场」时获得 [反应]。
	# 简化为：只要场上存在有你单位的战场，就按 [反应] 时机放行；落点仍由 open_bf_cells 限定。
	if bool(sim.eff_of(cid).get("vanguard", false)):
		for vb in range(3 if sim.pit_active else 2):
			if not sim.units_in_bf(s, vb).is_empty():
				return ""
		# 雷恩加尔：落点是「有敌方单位的战场」时同样按 [反应] 时机放行。
		if bool(sim.eff_of(cid).get("vanguard_enemy_bf", false)):
			for vb2 in range(3 if sim.pit_active else 2):
				if not sim.units_in_bf(1 - s, vb2).is_empty():
					return ""
	# [迅捷] Action：时机不限（含对手回合），但必须占链头 → 链必须为空
	if is_quick:
		if not sim.chain_is_head():
			return "[迅捷] 必须在链头打出：法术对决链已有 %d 项待结算，无法插队（只有[反应]能插队）" % sim.chain_depth()
		return ""
	# 普通牌：仅行动方 + 链已结算完毕
	if s != sim.side:
		return "时机不符：普通牌只能在你的回合打出（[迅捷]/[反应]/[待命]/[潜伏] 可在对手回合打出）"
	if not sim.chain_is_head():
		return "法术对决链尚未结算完毕，普通牌无法打出"
	return ""




static func play_block_reason(sim: Variant, s: int, cid: String) -> String:
	if not sim.cards.has(cid):
		return "卡不存在"
	# 颂雷者 布林希尔：本回合不能打出任何卡牌（含 [反应] / 反制）。
	# 注意：play_ban 在它的触发式技能**结算时**才置位——响应窗在结算前，
	# 所以对手仍可先打出 [反应] / 反制来应对颂雷者本身，结算后才被禁止。
	if bool(sim.play_ban[s]):
		return "本回合不能打出卡牌（颂雷者 布林希尔）"
	var c: Dictionary = sim.cards[cid]
	# 强制额外费用（强行复活 / 牺牲）：付不起时整张牌不可打出
	var ecr: Variant = sim.extra_cost_block_reason(s, cid)
	if ecr != "":
		return ecr
	# 追猎雪狼：强制摧毁指定属性友方单位作为额外费用，没有目标时整张牌不可打出。
	var need_tags: Array = sim.eff_of(cid).get("extra_destroy_friendly_tags", [])
	if not need_tags.is_empty():
		var has_need_tag = false
		for tu in sim.units:
			if int(tu["side"]) != s:
				continue
			var tu_tags: Array = ((tu.get("card", {}) as Dictionary).get("tags", [])) as Array
			for tg in need_tags:
				if tu_tags.has(String(tg)):
					has_need_tag = true
					break
			if has_need_tag:
				break
		if not has_need_tag:
			return "「%s」需要摧毁一名指定属性的友方单位作为额外费用，但你场上没有符合条件的单位" % sim.card_name(cid)
	if not bool(c.get("play", false)):
		if not bool(c.get("legal", true)):
			return "领域越界：不在传奇领域身份内"
		return "该卡不可打出"
	if sim._is_spell_card(c) and bool(sim.spell_ban[s]):
		return "本回合无法打出法术（夜阑谣）"
	if sim._is_spell_card(c) and sim._spell_name_banned_for(s, cid):
		return "「%s」已被对手的「坠落猫咪」宣告禁止" % sim.card_name(cid)
	# 指向类法术：没有合法目标时整张牌不能打出（而不是付完费用后空放）。
	# 口径与 play_spell / prechain 选目标一致；move_unit 用 bf_only 决定是否含基地。
	if sim._is_spell_card(c):
		var pre_req: Variant = sim._prechain_spec_for_ops((sim.spell_of(cid).get("ops", []) as Array), cid)
		if not pre_req.is_empty():
			var pt_req: Dictionary = (pre_req["pt"] as Dictionary).duplicate(true)
			pt_req["side"] = s
			pt_req["kind"] = String(pre_req["kind"])
			if not sim._prechain_has_candidate(s, -1, pt_req):
				return "「%s」没有合法目标，无法打出" % sim.card_name(cid)
	# RAD 强制额外费用（破厄新生 / 时光交错）：付不起代价时整张牌不能打出。
	if sim._is_spell_card(c):
		for op_v in (sim.spell_of(cid).get("ops", []) as Array):
			var op_d: Dictionary = op_v
			if String(op_d.get("op", "")) != "rad_extra":
				continue
			var em = String(op_d.get("mode", ""))
			var has_pay = false
			if em == "exhaust_ally":
				for u in sim.units:
					if int(u["side"]) == s and not bool(u.get("exhausted", false)):
						has_pay = true
						break
				if not has_pay:
					return "「%s」没有可休眠的友方单位作为额外费用，无法打出" % sim.card_name(cid)
			elif em == "bounce_ally":
				for u in sim.units:
					if int(u["side"]) == s and String(u.get("cid", "")) != "":
						has_pay = true
						break
				if not has_pay:
					return "「%s」没有可返回手牌的友方单位作为额外费用，无法打出" % sim.card_name(cid)
	# 老老魄罗：无法在其控制者的前 N-1 个回合内被打出
	var mpt: Variant = int(sim.eff_of(cid).get("min_play_turn", 0))
	if mpt > 0 and sim.own_turn_number(s) < mpt:
		return "「%s」需等到你的第 %d 回合才能打出" % [sim.card_name(cid), mpt]
	var e = int(c.get("energy", 0))
	if sim._is_spell_card(c):
		e = sim.spell_energy_cost(s, cid)
	else:
		e = sim.unit_energy_cost(s, cid)
	# 杰斯：本回合可无视法力费用打出一件装备
	if sim.primary_type(c) == sim.CT_GEAR and int(sim.free_gear_limit[s]) > 0 \
			and int(c.get("energy", 0)) <= int(sim.free_gear_limit[s]):
		e = 0
	# 狂暴龙怪：本回合打出的下一张法术费用 -N
	if sim._is_spell_card(c) and int(sim.next_spell_discount[s]) > 0:
		e = maxi(0, e - int(sim.next_spell_discount[s]))
	# 星籁歌姬：可选的「休眠我 + 3 名友方单位」额外费用 → 本次法术费用 -2。
	# 浮层在 _play_spell 里问；可打出性先按「会付」算，否则短法力时根本点不动，
	# 这张传奇等于只能给付得起的法术打折。放弃减费由 _play_spell 重新校验。
	if sim._is_spell_card(c) and not bool(sim.siren_skip[s]) and sim._siren_discount_available(s, cid):
		e = maxi(0, e - 2)
	# 拉克丝：[获得] 的限法术法力可抵付法术费用
	if sim._is_spell_card(c) and int(sim.spell_mana[s]) > 0:
		e = maxi(0, e - int(sim.spell_mana[s]))
	# 荒漠屠夫：[获得] 的限单位法力可抵付单位费用（法术/装备不能动用）
	if not sim._is_spell_card(c) and sim.primary_type(c) == sim.CT_UNIT and int(sim.unit_mana[s]) > 0:
		e = maxi(0, e - int(sim.unit_mana[s]))
	# 资源型传奇 [T] 还没发动时也算可用；支付时 _prefer_legend_resource 自动横置。
	if not sim._is_spell_card(c) and sim.primary_type(c) == sim.CT_UNIT:
		e = maxi(0, e - int(sim._legend_resource_potential(s, "unit").get("energy", 0)))
	if sim._is_spell_card(c):
		e = maxi(0, e - int(sim._legend_resource_potential(s, "spell").get("energy", 0)))
	var pw = int(c.get("power", 0))
	# 易（UNL）：按经验档位减少符能费用。
	if not sim._is_spell_card(c) and sim.primary_type(c) == sim.CT_UNIT and cid != "":
		pw = maxi(0, pw - int(sim._unit_level_cost_reduce(s, cid).get("power", 0)))
	# 艾瑞莉娅：主体法力费用为 0 时，减费改为 [A]。
	if sim._is_spell_card(c) and int(c.get("energy", 0)) == 0 \
			and sim._irelia_target_discount(s):
		pw = maxi(0, pw - 1)
	# 战场费用修正：沙蚀墓穴 -[A]，神秘星旋 +[A]（任意色符能）。
	var bf_cost_mod: Dictionary = sim._bf_spell_cost_mod(s, cid) if sim._is_spell_card(c) else {}
	var bf_reduce = int(bf_cost_mod.get("power_reduce", 0))
	if bf_reduce > 0:
		pw = maxi(0, pw - bf_reduce)
	# UNL 厄塔汗：可选摧毁友方单位作为额外费用 → 符能费用按其符能费用减少
	if bool(sim.eff_of(cid).get("optional_destroy_friendly_cost", false)):
		var pv_bl: Variant = sim._cost_destroy_preview(s, sim.eff_of(cid))
		if not pv_bl.is_empty():
			pw = maxi(0, pw - int(pv_bl.get("power", 0)))
	# 实干研究员 [已强化]：你的法术费用减少 [A]
	if sim._is_spell_card(c):
		pw = maxi(0, pw - int(sim._spell_cost_reduce_aura(s).get("power", 0)))
	# 律法守护者：控制着恰好两名单位的战场 → 费用减少 [C]
	if sim.primary_type(c) == sim.CT_UNIT and sim._owns_bf_with_two_units(s):
		pw = maxi(0, pw - int(sim.eff_of(cid).get("cost_reduce_if_bf_two_power", 0)))
	# 超大型约德尔人：本回合每据守得 1 分 → 符能费用减少
	if sim.primary_type(c) == sim.CT_UNIT:
		pw = maxi(0, pw - int(sim.eff_of(cid).get("cost_reduce_per_hold_power", 0))
			* sim._holds_this_turn(s))
	var ldp: Dictionary = sim.rad_legend_discount[s]
	if not ldp.is_empty() and sim.primary_type(c) == sim.CT_UNIT:
		pw = maxi(0, pw - int(ldp.get("power", 0)))
	# 铁铠冥魂：限定符能可用来支付单位/装备的符能费用
	var rp: Variant = int(sim.rad_restricted_power[s])
	if pw > 0 and rp > 0 and (sim.primary_type(c) == sim.CT_UNIT or sim.primary_type(c) == sim.CT_GEAR):
		pw = maxi(0, pw - rp)
	# 抑制之盔 [已强化]：对手的法术费用增加 [A]
	if sim._is_spell_card(c):
		pw += int(sim._spell_cost_increase_aura(s).get("power", 0))
	# 星界灵鹭：本回合下一张卡牌费用 -[A][A]
	pw = maxi(0, pw - int((sim.next_card_discount[s] as Dictionary).get("power", 0)))
	# 烬 [精确]：本回合已消耗 ≥4 法力打出一个法术 → 可支付[M]替代全部法力费用打出
	var jalt: Dictionary = sim._jhin_alt_cost(s, cid)
	if not jalt.is_empty():
		e = 0
		pw = int(jalt.get("power", 1))
	# 荣耀召唤：「消耗一个增益 → 无视此法术费用」→ 付得起额外费用时不再校验法力。
	var ec_ic: Dictionary = sim.all_kw_of(cid).get("extra_cost", {})
	if bool(ec_ic.get("ignore_cost", false)) and sim.extra_cost_affordable(s, ec_ic) \
			and sim.extra_cost_declined_cid != cid:
		e = 0
		pw = 0
	# 卡莎：限法术符能可抵付法术的符能费用（传奇 [T] 未发动时也算可用）
	if sim._is_spell_card(c):
		pw = maxi(0, pw - int(sim.spell_power[s])
			- int(sim._legend_resource_potential(s, "spell").get("power", 0)))
	# 金币 [A]：任意色符能，可抵付任意费用，不要求对应色符文。
	# 场上活跃金币也能在支付时直接横置摧毁换 [A]，不必先手动发动。
	if pw > 0 and sim.available_coin_power(s) > 0:
		pw = maxi(0, pw - sim.available_coin_power(s))
	var ready: Variant = sim.available_energy(s)
	if ready < e:
		return "法力不足：需 %d 点法力，当前可用 %d（已准备符文 + 法力池）" % [e, ready]
	if pw > 0:
		# 多色卡的 [c] 两种颜色任选（键 "a|b"）——校验与提示文案同口径。
		var pd: Variant = sim.domain_key_of(c)
		if not jalt.is_empty():
			pd = String(jalt.get("domain", "mind"))
		# 装备可用「限装备符能」（山隐之焰）补足；法术/单位不行。
		var avail: Variant = sim.available_power(s, pd, sim.primary_type(c) == sim.CT_GEAR)
		if avail < pw:
			return "符能不足：需 %d 点%s符能，当前可用 %d（符文 + 符能池）" % [
				pw, sim.domain_label(pd), avail]
	# 神秘星旋：额外 [A] 需再回收 1 枚任意色符文（不能与指定色符能重复计数）。
	var bf_any = int(bf_cost_mod.get("power_any_extra", 0))
	if bf_any > 0 and sim.available_power(s, "") < pw + bf_any:
		return "符能不足：「神秘星旋」需额外回收 %d 枚任意色符文（共需 %d 枚，当前可用 %d）" % [
			bf_any, pw + bf_any, sim.available_power(s, "")]
	# 军团军需官：额外费用 —— 将一件友方装备返回其所属手牌
	if bool(sim.eff_of(cid).get("cost_return_gear", false)) and (sim.gear[s] as Array).is_empty():
		return "「%s」的额外费用需要将一件友方装备返回手牌，但你装备区没有装备" % sim.card_name(cid)
	var tr: Variant = sim.timing_block_reason(s, cid)
	if tr != "":
		return tr
	# 规则 308.1.a：法术对决状态只有 [迅捷]/[反应] 卡牌可以打出
	#（[待命]/[潜伏] 面朝下翻开打出除外）。
	if sim.ui_reactions and sim.duel_active:
		var tfd: Variant = sim._timing_flags(cid)
		if not bool(tfd.get("reaction", false)) and not bool(tfd.get("quick", false)) \
				and not bool(sim.eff_of(cid).get("ambush", false)) \
				and not bool(sim.eff_of(cid).get("hidden", false)) \
				and not bool(sim.eff_of(cid).get("vanguard", false)):
			return "法术对决状态：只有 [迅捷]/[反应] 卡牌可以打出（308.1.a）"
	return ""




static func active_coin_tokens(sim: Variant, s: int) -> Array:
	var out: Array = []
	for g in (sim.gear[s] as Array):
		var gd: Dictionary = g
		if String(gd.get("cid", "")) == "coin_token" \
				and not bool(gd.get("exhausted", false)):
			out.append(gd)
	return out




static func available_coin_power(sim: Variant, s: int) -> int:
	return int(sim.coin_power[s]) + sim.active_coin_tokens(s).size()




static func _spend_coin_power(sim: Variant, s: int, n: int) -> int:
	if n <= 0:
		return 0
	var got: Variant = mini(n, int(sim.coin_power[s]))
	sim.coin_power[s] = int(sim.coin_power[s]) - got
	while got < n:
		var toks: Variant = sim.active_coin_tokens(s)
		if toks.is_empty():
			break
		var g: Dictionary = toks[0]
		sim._destroy_gear_by_uid(int(g["uid"]))
		got += 1
		sim.log_line("  「金币」：横置并摧毁 → [获得][A]，抵付 1 点任意色符能", "gold")
	return got




static func _coin_use_for(sim: Variant, s: int, pw: int, pd: String, cost_key: String) -> int:
	var have: Variant = sim.available_coin_power(s)
	if have <= 0 or pw <= 0:
		return 0
	var mk: Variant = String(sim.manual_coin_cid[s])
	if mk != "" and (mk == cost_key or (mk == "__ability__" and cost_key == "")):
		var n: Variant = mini(pw, mini(have, int(sim.manual_coin[s])))
		sim.clear_manual_coin(s)
		return sim._spend_coin_power(s, n)
	# 支付优先序（2026-12-02 维护者）：印/符能池 → 金币 [A] → 回收符文。
	# 金币只补「符能池抵付后」的缺口，符文留到最后（符文还要产法力 / 付异色费用）。
	var short: Variant = pw - sim.power_pool_for(s, pd)
	return sim._spend_coin_power(s, clampi(short, 0, mini(pw, have)))




static func spend_runes(sim: Variant, s: int, c: Dictionary, extra: int = 0, discount: int = 0) -> Dictionary:
	# 支付前优先发动用途匹配的资源型传奇 [T]（山隐焰装备 / 卡莎法术 /
	# 荒漠屠夫单位 / 皎月对决）。限用途资源必须先入池，下面才能按类型抵扣。
	sim._prefer_legend_resource(s, sim._legend_scope_for_card(c),
		int(c.get("energy", 0)), int(c.get("power", 0)))
	var p: Dictionary = sim.ps[s]
	var field: Array = p["rune_field"]
	var base_e = int(c.get("energy", 0))
	var cost_cid = String(c.get("id", ""))
	if sim._is_spell_card(c):
		base_e = sim.spell_energy_cost(s, cost_cid)
	elif cost_cid != "" and not bool(c.get("_no_dynamic_cost", false)):
		# 只有真实卡牌才走动态费用；{energy:1, power:0} 这类「纯费用 dict」
		# 没有 id，unit_energy_cost("") 会返回 0 → 本来要收的 [1] 被静默免掉
		# （演出海报的随从费用 2026-11-19 现场）。
		base_e = sim.unit_energy_cost(s, cost_cid)
	var e = maxi(0, base_e - maxi(0, discount)) + maxi(0, extra)
	# 狂暴龙怪：本回合打出的下一张法术费用 -N
	if sim._is_spell_card(c) and int(sim.next_spell_discount[s]) > 0:
		e = maxi(0, e - int(sim.next_spell_discount[s]))
	# 拉克丝：[获得] 的限法术法力优先抵付法术费用（用掉即清空）
	if sim._is_spell_card(c) and int(sim.spell_mana[s]) > 0:
		var sm_use: Variant = mini(e, int(sim.spell_mana[s]))
		e -= sm_use
		sim.spell_mana[s] = int(sim.spell_mana[s]) - sm_use
		if sm_use > 0:
			sim.log_line("  「拉克丝」的限法术法力：抵付 %d 点法力（剩余 %d）" % [
				sm_use, int(sim.spell_mana[s])], "sys")
	# 荒漠屠夫：限单位法力优先抵付单位费用（用掉即清空；法术/装备不能动用）
	if not sim._is_spell_card(c) and sim.primary_type(c) == sim.CT_UNIT \
			and int(sim.unit_mana[s]) > 0 and e > 0:
		var um_use: Variant = mini(e, int(sim.unit_mana[s]))
		e -= um_use
		sim.unit_mana[s] = int(sim.unit_mana[s]) - um_use
		sim.log_line("  传奇「荒漠屠夫」的限单位法力：抵付 %d 点法力（剩余 %d）" % [
			um_use, int(sim.unit_mana[s])], "sys")
	# [鼓舞] 费用减免已并入 unit_energy_cost，付款与可打出校验同一口径。
	var pw = int(c.get("power", 0))
	# 易（UNL）：按经验档位减少符能费用。
	if not sim._is_spell_card(c) and cost_cid != "":
		pw = maxi(0, pw - int(sim._unit_level_cost_reduce(s, cost_cid).get("power", 0)))
	# 艾瑞莉娅：主体法力费用为 0 时，减费改为 [A]。
	if sim._is_spell_card(c) and int(c.get("energy", 0)) == 0 \
			and sim._irelia_target_discount(s):
		pw = maxi(0, pw - 1)
	# UNL 厄塔汗：可选摧毁友方单位作为额外费用 → 符能费用按其符能费用减少
	var oe_eff: Dictionary = sim.eff_of(String(c.get("id", "")))
	if bool(oe_eff.get("optional_destroy_friendly_cost", false)):
		if sim.play_extra.has("power_reduce"):
			pw = maxi(0, pw - int(sim.play_extra["power_reduce"]))
		else:
			var pv_sp: Variant = sim._cost_destroy_preview(s, oe_eff)
			if not pv_sp.is_empty():
				pw = maxi(0, pw - int(pv_sp.get("power", 0)))
	# 实干研究员 [已强化]：你的法术费用减少 [A]
	if sim._is_spell_card(c):
		pw = maxi(0, pw - int(sim._spell_cost_reduce_aura(s).get("power", 0)))
	# 律法守护者：控制着恰好两名单位的战场 → 费用减少 [C]
	if not sim._is_spell_card(c) and sim.primary_type(c) == sim.CT_UNIT and sim._owns_bf_with_two_units(s):
		pw = maxi(0, pw - int(sim.eff_of(String(c.get("id", ""))).get("cost_reduce_if_bf_two_power", 0)))
	# 超大型约德尔人：本回合每据守得 1 分 → 符能费用减少
	if not sim._is_spell_card(c):
		var cph_pw: Variant = int(sim.eff_of(String(c.get("id", ""))).get("cost_reduce_per_hold_power", 0))
		if cph_pw > 0:
			pw = maxi(0, pw - cph_pw * sim._holds_this_turn(s))
	var ldp2: Dictionary = sim.rad_legend_discount[s]
	if not ldp2.is_empty() and sim.primary_type(c) == sim.CT_UNIT:
		pw = maxi(0, pw - int(ldp2.get("power", 0)))
	var rp2: Variant = int(sim.rad_restricted_power[s])
	if pw > 0 and rp2 > 0 and (sim.primary_type(c) == sim.CT_UNIT or sim.primary_type(c) == sim.CT_GEAR):
		var use = mini(pw, rp2)
		pw -= use
		sim.rad_restricted_power[s] = rp2 - use
		sim.log_line("  传奇「铁铠冥魂」：消耗 %d 点限定符能" % use, "gold")
	# 抑制之盔 [已强化]：对手的法术费用增加 [A]
	if sim._is_spell_card(c):
		pw += int(sim._spell_cost_increase_aura(s).get("power", 0))
	# 星界灵鹭：本回合下一张卡牌费用 -[A][A]
	pw = maxi(0, pw - int((sim.next_card_discount[s] as Dictionary).get("power", 0)))
	# 领域键：多色卡是 "a|b"（任一领域可付，135.2.e.6.c）。
	var pd: Variant = sim.domain_key_of(c)
	# 烬 [精确]：替代费用（与 play_block_reason 同口径）——[M] 替代全部法力
	var jalt2: Dictionary = sim._jhin_alt_cost(s, String(c.get("id", "")))
	if not jalt2.is_empty():
		e = 0
		pw = int(jalt2.get("power", 1))
		pd = String(jalt2.get("domain", "mind"))
		sim.log_line("  「烬」：本回合已打出 ≥%d 费法术 → 支付[%s]替代费用打出" % [
			int(jalt2.get("min_spell_cost", 4)), sim.domain_label(pd)], "gold")
	# 卡莎：限法术符能优先抵付法术的符能费用（用掉即清空）
	if sim._is_spell_card(c) and pw > 0 and int(sim.spell_power[s]) > 0:
		var sp_use: Variant = mini(pw, int(sim.spell_power[s]))
		pw -= sp_use
		sim.spell_power[s] = int(sim.spell_power[s]) - sp_use
		sim.log_line("  「卡莎」的限法术符能：抵付 %d 点符能（剩余 %d）" % [
			sp_use, int(sim.spell_power[s])], "sys")
	# 山隐之焰这类「限装备」的 [A]：打出装备时优先抵付符能；法术/单位用不到它。
	# 用途最窄的来源先扣（先于金币），把任意色的金币留给后面的异色费用。
	# c 可能只是 {"id": ...} 的费用 dict，装备类型要回卡池查一次。
	var gear_cost: Variant = sim.primary_type(c) == sim.CT_GEAR
	if not gear_cost and cost_cid != "":
		gear_cost = sim.primary_type(sim.cards.get(cost_cid, {})) == sim.CT_GEAR
	if pw > 0 and int(sim.gear_power[s]) > 0 and gear_cost:
		var gp_paid: Variant = mini(pw, int(sim.gear_power[s]))
		pw -= gp_paid
		sim.gear_power[s] = int(sim.gear_power[s]) - gp_paid
		sim.log_line("  「山隐之焰」的 [A]：抵付 %d 点符能（剩余 %d）" % [
			gp_paid, int(sim.gear_power[s])], "sys")
	# 金币 [A]：任意色符能。人类默认不动用；支付弹窗里可直接点选
	# （已发动产出的金币符能 + 场上活跃金币，详见 _coin_use_for）。
	if pw > 0 and sim.available_coin_power(s) > 0:
		var cp_use: Variant = sim._coin_use_for(s, pw, pd, String(c.get("id", "")))
		if cp_use > 0:
			pw -= cp_use
			sim.log_line("  「金币」的 [A]：抵付 %d 点符能（剩余 %d）" % [
				cp_use, sim.available_coin_power(s)], "sys")

	# ---------- 法力池 / 符能池（真实产出，先于符文本体消耗）----------
	# 对决里先发动皎月传奇 [T]（仅对决可用法力），优先抵付这笔费用。
	if e > 0:
		sim._prefer_duel_legend(s)
	# energy / power 是「本张牌名义上还要付多少」，池支付算真实支付，
	# 因此对外回报的费用沿用扣池前的名义值（「消耗 ≥N 法力」类判定口径）。
	var e_nominal = e
	var pw_nominal = pw
	# 先横置「印」（0 费产符能），再吃符能池，最后才回收符文。
	sim._ai_use_seal_power(s, pw, pd)
	var pw_runes: Variant = pw - sim._consume_power_pool(s, pw, pd)

	# 手动回费：玩家在弹窗里点选过的回收符文优先（仅作用于登记过的同一张牌）。
	# 下标按点选时刻的 rune_field 记账；若其它效果在此之前改过场面，
	# 越界/颜色不符的项会被丢弃，由自动规则补齐。
	# "__ability__" = 主动技能（传奇 [T]/强化/黑市等）的纯费用支付，没有卡牌 id。
	var manual_key: Variant = String(sim.manual_recycle_cid[s])
	var card_id = String(c.get("id", ""))
	var pd_list: Variant = sim.domain_key_list(pd)
	var manual_sel: Array = []
	if manual_key != "" and (manual_key == card_id \
			or (manual_key == "__ability__" and card_id == "")):
		for mi in (sim.manual_recycle[s] as Array):
			var mii = int(mi)
			if mii >= 0 and mii < field.size() \
					and (pd_list.is_empty() or pd_list.has(String(field[mii]["domain"]))) \
					and not manual_sel.has(mii):
				manual_sel.append(mii)
		sim.clear_manual_recycle(s)

	# 先定回收集合：回收「活跃」符文会同时产 1 法力，必须先把这份法力算进来
	# 再结算横置，否则会多横置一枚、池里剩 1 法力（2026-11-24 紫螳螂）。
	var mana_gap: Variant = maxi(0, e - int(sim.mana_pool[s]) - int(sim.duel_mana_pool[s]))
	var cand_ex: Array = []
	var cand_ready: Array = []
	for i in range(field.size()):
		# 空 pd（[A] 任意色）时所有符文都是候选；否则只回收指定色
		# （"a|b" 多色键 = 两种颜色都能回收）。
		if not pd_list.is_empty() and not pd_list.has(String(field[i]["domain"])):
			continue
		if bool(field[i]["exhausted"]):
			cand_ex.append(i)
		else:
			cand_ready.append(i)
	# 还要付法力 → 优先回收活跃符文（抵 1 点法力，少横置一枚）；
	# 法力已被池/横置覆盖 → 才优先回收休眠符文。手动点选永远最优先。
	var recy_order: Array = (cand_ready + cand_ex) if mana_gap > 0 else (cand_ex + cand_ready)
	if not manual_sel.is_empty():
		var recy_sel: Array = []
		var recy_rest: Array = []
		for i in manual_sel:
			if recy_order.has(int(i)):
				recy_sel.append(int(i))
		for i in recy_order:
			if not manual_sel.has(int(i)):
				recy_rest.append(int(i))
		recy_order = recy_sel + recy_rest
	var recycled: Array = recy_order.slice(0, pw_runes)
	# [A][A] 等「额外回收任意色符文」的费用（龙栖峰 / 神秘星旋）。
	var any_extra = maxi(0, int(c.get("power_any_extra", 0)))
	var recycled_any: Array = []
	if any_extra > 0:
		var cand2_ex: Array = []
		var cand2_ready: Array = []
		for i in range(field.size()):
			if recycled.has(i):
				continue
			if bool(field[i]["exhausted"]):
				cand2_ex.append(i)
			else:
				cand2_ready.append(i)
		recycled_any = ((cand2_ready + cand2_ex) if mana_gap > 0 \
			else (cand2_ex + cand2_ready)).slice(0, any_extra)
		if recycled_any.size() < any_extra:
			sim.log_line("  警告：任意色符能不足，仅回收 %d/%d 枚符文" % [
				recycled_any.size(), any_extra], "bad")

	# 先发回收活跃符文的法力，再结算「法力池 → 横置」的缺口。
	var recycled_ready = 0
	for i in recycled + recycled_any:
		if not bool(field[int(i)]["exhausted"]):
			sim._grant_recycled_rune_mana(s, field[int(i)])
			recycled_ready += 1
	e -= sim._consume_mana_pool(s, e)
	if e_nominal != e or pw_runes != pw:
		sim.log_line("  资源池：支付 %d 法力（剩余池 %d）· %d 符能（剩余池 %d）" % [
			e_nominal - e, int(sim.mana_pool[s]) + int(sim.duel_mana_pool[s]),
			pw - pw_runes, sim.power_pool_total(s)], "sys")

	# 手动支付（法力段）：玩家点选的要横置符文优先（已回收的不再横置）。
	var manual_tap_key: Variant = String(sim.manual_tap_cid[s])
	var manual_taps: Array = []
	if manual_tap_key != "" and (manual_tap_key == card_id \
			or (manual_tap_key == "__ability__" and card_id == "")):
		for ti in (sim.manual_tap[s] as Array):
			var tii = int(ti)
			if tii >= 0 and tii < field.size() and not bool(field[tii]["exhausted"]) \
					and not recycled.has(tii) and not recycled_any.has(tii) \
					and not manual_taps.has(tii):
				manual_taps.append(tii)
		sim.clear_manual_tap(s)

	var idx_other: Array = []
	var idx_same: Array = []
	for i in range(field.size()):
		if bool(field[i]["exhausted"]) or recycled.has(i) or recycled_any.has(i):
			continue
		if not pd_list.is_empty() and pd_list.has(String(field[i]["domain"])):
			idx_same.append(i)
		else:
			idx_other.append(i)
	var auto_tap: Array = idx_other + idx_same
	var tap_order: Array = []
	for i in manual_taps:
		if auto_tap.has(int(i)):
			tap_order.append(int(i))
	for i in auto_tap:
		if not tap_order.has(int(i)):
			tap_order.append(int(i))
	var tap: Array = tap_order.slice(0, e)
	for i in tap:
		field[int(i)]["exhausted"] = true
	# 回收明细先按当前场面记账（回收后下标会失效）。
	var recy_desc = ""
	if not recycled.is_empty():
		var doms = {}
		for i in recycled:
			var rd = String(field[int(i)]["domain"])
			doms[rd] = int(doms.get(rd, 0)) + 1
		var parts: Array = []
		for k in doms.keys():
			parts.append("%s×%d" % [sim.domain_label(String(k)), int(doms[k])])
		recy_desc = "、".join(parts)
	var drop: Array = (recycled + recycled_any).duplicate()
	drop.sort()
	drop.reverse()
	# 法力已在前面按 recycled_ready 预发；这里只负责把符文移出场地。
	sim._recycle_field_runes(s, field, drop, false)
	if recy_desc != "":
		sim.log_line("  回收符文支付符能：%s%s" % [
			recy_desc, ("（手动选择）" if not manual_sel.is_empty() else "")], "sys")
	if recycled_ready > 0:
		sim.log_line("  回收 %d 枚活跃符文 → 法力池 +%d（先横置再回收）" % [
			recycled_ready, recycled_ready], "sys")
	var pw_paid = pw_nominal + recycled_any.size()
	sim.stat_power_paid += pw_paid
	sim.stat_runes_recycled += recycled.size() + recycled_any.size()
	sim.power_spent_this_turn[s] = int(sim.power_spent_this_turn[s]) + pw_paid
	sim.sync_rune_counters(s)
	# 传奇补充表：回收符文事件（战争女神）
	if pw_runes > 0 and recycled.size() + recycled_any.size() > 0:
		sim.legend_trigger("recycle_rune", s, {"n": recycled.size() + recycled_any.size()})
	return {"energy": e_nominal, "power": pw_paid, "domain": pd,
		"recycled": recycled.size() + recycled_any.size()}




static func shuffled(sim: Variant, src: Array) -> Array:
	var out = src.duplicate()
	for i in range(out.size() - 1, 0, -1):
		var j: Variant = sim.rng.randi_range(0, i)
		var tmp = out[i]
		out[i] = out[j]
		out[j] = tmp
	return out




static func deal_opening(sim: Variant) -> void:
	if sim.hand_dealt:
		return
	sim.hand_dealt = true
	sim.draw_cards(0, sim.START_HAND)
	sim.draw_cards(1, sim.START_HAND)
	sim.log_line("开局：双方各 4 张起手 · 每局一次调度，最多换 2 张。", "doc")




static func set_side_deck(sim: Variant, s: int, ids: Array) -> void:
	if s < 0 or s >= sim.ps.size():
		return
	sim.ps[s]["deck"] = sim.shuffled(ids)




static func set_player_deck(sim: Variant, ids: Array) -> void:
	sim.set_side_deck(0, ids)




static func unit_by_id(sim: Variant, uid: int) -> Dictionary:
	for u in sim.units:
		if int(u["uid"]) == uid:
			return u
	return {}




static func card_name(sim: Variant, cid: String) -> String:
	if sim.cards.has(cid):
		return String(sim.cards[cid].get("name", cid))
	if sim.TOKEN_NAMES.has(cid):
		return String(sim.TOKEN_NAMES[cid])
	return String(sim.names.get(cid, cid))




static func unit_name(sim: Variant, u: Dictionary) -> String:
	var cid = String(u.get("cid", ""))
	if cid != "":
		return sim.card_name(cid)
	var cd: Dictionary = u.get("card", {}) as Dictionary
	var nm = String(cd.get("name", ""))
	if nm != "":
		return nm
	return "随从"




static func unit_art_id(sim: Variant, u: Dictionary) -> String:
	if bool(u.get("legend_mirror", false)):
		var copied = String(u.get("copied_from", ""))
		return copied if copied != "" else "unl-t06"
	var cid = String(u.get("cid", ""))
	if cid == "":
		cid = String(sim.TOKEN_UNIT_ART.get(
			String((u.get("card", {}) as Dictionary).get("name", "")), ""))
	return cid




static func _mark_drawn(sim: Variant, s: int, cid: String) -> void:
	if s < 0 or s > 1 or cid == "":
		return
	var seen: Dictionary = sim._drawn_seen[s]
	if seen.has(cid):
		return
	seen[cid] = true
	(sim.drawn_cards[s] as Array).append(cid)




static func _seed_drawn_after_mulligan(sim: Variant) -> void:
	for s in range(2):
		sim.drawn_cards[s] = []
		sim._drawn_seen[s] = {}
		for cid in (sim.ps[s]["hand"] as Array):
			sim._mark_drawn(s, String(cid))




static func draw_cards(sim: Variant, s: int, n: int) -> void:
	if n > 0:
		sim.cue_fired.emit("card_draw", {"count": n, "side": s})
	var p: Dictionary = sim.ps[s]
	for i in range(n):
		var deck: Array = p["deck"]
		if deck.is_empty():
			# 414.4 / 432.1.a：主牌堆无牌可抽 → 执行燃尽（废牌堆洗回 + 一名对手 +1 分），
			# 然后继续抽取原本剩余的牌。
			sim._burn_out(s)
			deck = p["deck"]
			if deck.is_empty():
				# 432.3：废牌堆亦空 → 每次尝试都会再次燃尽（每次对手 +1 分），
				# 直至有人达到胜利得分。win/熔断任一触发即停止。
				var guard_b = 0
				while (p["deck"] as Array).is_empty() and sim.winner == -1 and guard_b < 40:
					guard_b += 1
					sim._burn_out(s)
				deck = p["deck"]
				if deck.is_empty() or sim.winner != -1:
					sim.log_line("%s 牌库与废牌堆皆为空 → 本次抽牌无法完成" % sim.side_name(s), "sys")
					return
		var drawn_cid = String(deck.pop_back())
		(p["hand"] as Array).append(drawn_cid)
		sim._mark_drawn(s, drawn_cid)
		sim.draw_count_turn[s] = int(sim.draw_count_turn[s]) + 1
		# UNL 冰封宝石：你在每回合内抽第二张牌时 → 一名友方单位本回合 [S]+2
		if int(sim.draw_count_turn[s]) == 2:
			for g_d in (sim.gear[s] as Array):
				var dgn: Variant = int(sim.gear_eff_of(g_d).get("on_second_draw_buff_s", 0))
				if dgn <= 0:
					continue
				var best_d: Dictionary = {}
				for u_d in sim.units:
					if int(u_d["side"]) != s:
						continue
					if best_d.is_empty() or sim._eff_might(u_d) > sim._eff_might(best_d):
						best_d = u_d
				if not best_d.is_empty():
					best_d["buff_s"] = int(best_d.get("buff_s", 0)) + dgn
					sim.log_line("  「%s」：本回合抽第二张牌 → 「%s」[S]+%d（现 %d）" % [
						sim.card_name(String((g_d as Dictionary)["cid"])),
						sim.card_name(String(best_d["cid"])), dgn, sim._eff_might(best_d)], "good")
				break
	if (p["hand"] as Array).size() >= 9:
		sim._rad_hook("on_hand_nine", s, {})




static func new_game(sim: Variant, keep_mode: bool = true) -> void:
	var m: Variant = sim.mode if keep_mode else "AI"
	sim.turn = 1
	sim.own_turns = [0, 0]
	sim.side = 0
	sim.winner = -1
	sim.no_progress_turns = 0
	sim.no_score_turns = 0
	sim.forced_attacks = 0
	sim._might_global_memo.clear()
	sim.adjudicated = false
	sim.adjudication_reason = ""
	sim._stall_sig = []
	sim._last_score_pair = []
	sim.phase = "MULLIGAN"
	sim.hand_dealt = false
	sim.drawn_cards = [[], []]
	sim._drawn_seen = [{}, {}]
	sim.mulligan_done = [false, false]
	sim.sideboard_pending = [{}, {}]
	sim._deckai_prof_cache = ["", ""]
	sim._deckai_prof_cached = [false, false]
	sim.hero_played = [false, false]
	sim.view_foe_facedown_turn = [-1, -1]
	sim.known_hand = [{}, {}]
	sim.mode = m
	sim.units = []
	sim.lines = []
	sim.uid_seq = 1
	sim.control = [sim.NO_CTRL, sim.NO_CTRL, sim.NO_CTRL]
	sim.bf_grass = [false, false, false]
	sim.bf_grass_owner = [-1, -1, -1]
	sim.bf_peak_pending = [0, 0]
	sim._end_turn_resume = -1
	sim.bf_turn_flags = {}
	sim.bf_extra_ambush = [0, 0]
	sim.bf_next_unit_haste = [false, false]
	sim.bf_unit_penalty_turn = [-1, -1]
	sim.bf_gear_t_used = [false, false]
	sim.gear_recycle_prepaid = {}
	sim.bf_black_market_used = [false, false]
	sim.scored.clear()
	sim.stat_showdowns = 0
	sim.stat_holds = 0
	sim.stat_conquers = 0
	sim.stat_legend_draws = 0
	for i in 2:
		sim.stat_side[i] = {"showdowns": 0, "holds": 0, "conquers": 0, "legend_draws": 0}
	sim.stat_power_paid = 0
	sim.stat_runes_recycled = 0
	sim.stat_ambush_set = 0
	sim.stat_ambush_flips = 0
	sim.stat_forecast_plays = 0
	sim.stat_shield_pays = 0
	sim.pending_target = {}
	sim.pick_chain = {}
	sim.exiled_return_on_hold = []
	sim.reverse_shard_fired = [false, false]
	sim.pending_extra_cost = {}
	sim.pending_haste_choice = {}
	sim.pending_blade_ready = {}
	sim.pending_wrist_choice = []
	sim.pending_morde_choice = []
	sim.pending_weaponmaster = []
	sim.pending_offhand_haste = []
	sim.pending_replacement_chain = []
	sim._death_batch_seq = 0
	sim._death_batch_used = {}
	sim._death_batch_scope = 0
	sim._death_batch_used_stack = []
	sim.pending_echo_repeat = {}
	sim.echo_repeat = {}
	sim.declared_tag = {}
	sim.unit_extra_tags = {}
	sim.pending_peek = {}
	sim.promise_future = {}
	sim.gear_recycle_prepaid = {}
	sim.pending_alt_play = {}
	sim.pending_discard = {}
	sim.pending_damage = {}
	sim.pending_spell = {}
	sim.pending_counter = {}
	sim.spell_chain = []
	sim.priority_side = -1
	sim.focus_side = -1
	sim.duel_active = false
	sim.pass_count = 0
	sim._chain_seq = 0
	sim._chain_busy = false
	sim.pending_start_resume = -1
	sim.pending_start_stage = -1
	sim.in_start_phase = false
	sim.extra_legend_effect = ""
	sim.extra_legend_name = ""
	sim.extra_legend_effect_side = ["", ""]
	sim.extra_legend_name_side = ["", ""]
	sim.ambush = [[], []]
	sim.ambush_turn = [[], []]
	sim.ambush_loc = [[], []]
	sim.ambush_paid = [[], []]
	sim.next_spell_discount = [0, 0]
	sim.next_spell_echo = [0, 0]
	sim.next_spell_damage_plus = [0, 0]
	sim.cast_spell_damage_plus = [0, 0]
	sim.next_unit_active_entry = [false, false]
	sim.next_unit_draw = [0, 0]
	sim.next_card_discount = [{}, {}]
	# RAD 全量补完表：跨局状态清理
	sim.rad_persistent = [[], []]
	sim.rad_choice_used = {}
	sim.rad_next_unit_any_bf = [false, false]
	sim.rad_gear_cost_used = [false, false]
	sim.rad_legend_empowered = [false, false]
	sim.rad_restricted_power = [0, 0]
	sim.rad_legend_once = [false, false]
	sim.rad_legend_discount = [{}, {}]
	# 传奇补充表状态
	sim.legend_ready = [true, true]
	sim.legend_empowered = [false, false]
	sim.legend_target_count = [0, 0]
	sim.legend_banished_spells = [[], []]
	sim.gear_played_this_turn = [0, 0]
	sim.equipment_played_this_turn = [0, 0]
	sim.free_gear_limit = [0, 0]
	sim.unit_played_this_turn = [0, 0]
	sim.spell_played_this_turn = [0, 0]
	sim.spell_mana = [0, 0]
	sim.spell_power = [0, 0]
	sim.unit_mana = [0, 0]
	sim.coin_power = [0, 0]
	sim.mana_pool = [0, 0]
	sim.power_pool = [{}, {}]
	sim.gear_power = [0, 0]
	sim.duel_mana_pool = [0, 0]
	sim.legend_mirror_seq = 0
	sim.rad_animated_uid = [-1, -1]
	sim.next_unit_fleeting = [false, false]
	sim.last_played_energy = 0
	sim.gear = [[], []]
	sim.banished = [[], []]
	sim.anvil_entries = []
	sim.xp = [0, 0]
	sim.xp_gained_turn = [0, 0]
	sim.units_destroyed_turn = 0
	sim.enemy_units_destroyed_turn = [0, 0]
	sim.gear_uid_seq = 1
	# RAD（辉耀群星）状态重置
	sim.deployed = [[], []]
	sim.disarm_used = {}
	sim.bomb_seq = 1
	sim.rad_bomb_pending = [0, 0]
	sim.rad_friendly_destroyed = [0, 0]
	sim.last_showoff = {}
	# SFD（铸魂淬炼）状态重置
	sim.power_spent_this_turn = [0, 0]
	sim.spell_energy_spent_turn = [0, 0]
	sim.mass_active_entry = [false, false]
	sim.mass_gain_play = [false, false]
	sim.temp_stolen = [[], []]
	sim.hero_win_scored = [false, false]
	sim.conquered_this_turn = [[], []]
	sim._combat_active = false
	sim._combat_second_pass = false
	sim._combat_resume = {}
	sim.spell_echo_this_cast = false
	sim.spell_echo_suppress = false
	sim.ps = []
	for s in range(2):
		# side 0 优先用玩家自建卡组；side 1（AI / 热座对手）仍用卡池预构筑。
		var use_custom: bool = s == 0 and not sim.custom_player_deck.is_empty()
		var use_custom_runes: bool = s == 0 and not sim.custom_player_runes.is_empty()
		var use_opp: bool = s == 1 and not sim.custom_opp_deck.is_empty()
		var use_opp_runes: bool = s == 1 and not sim.custom_opp_runes.is_empty()
		var base_deck: Array = sim.custom_player_deck if use_custom \
			else (sim.custom_opp_deck if use_opp else sim.deck_template)
		# 局间换备：
		#  · side 1（AI 模式）：AI 按对局自动换备（攻略表优先，无表走通用规则）。
		#  · side 1（热座）：第二名人走 UI 换备窗，引擎不替人换。
		#  · side 0：无头推演（defer_deal=false）自动换；UI 走手动换备窗，
		#    避免「跳过换备」却已经被引擎换过牌。
		var sb_list: Array = []
		if s == 1:
			if sim._ai_side_of(1) or not sim.defer_deal:
				sb_list = sim.custom_opp_sideboard
		elif not sim.defer_deal:
			sb_list = sim.custom_player_sideboard
		var sb_decision = false
		if not sb_list.is_empty():
			if sim.external_sideboard_policy.is_valid():
				# 训练 actor：把换备挂成待决，由策略选计划；先保留未洗的主牌。
				sb_decision = true
				sim.sideboard_pending[s] = {"pool": sb_list.duplicate(), "done": false}
			else:
				var boarded: Array = sim.DeckAI.apply_sideboard(sim, s, base_deck, sb_list)
				if boarded.size() == base_deck.size():
					base_deck = boarded
		var deck_out: Array = base_deck.duplicate() if sb_decision else sim.shuffled(base_deck)
		var rune_out: Array = sim.shuffled(sim.custom_player_runes) if use_custom_runes else (sim.shuffled(sim.custom_opp_runes) if use_opp_runes else sim.shuffled(sim.rune_deck_template))
		# 预设开局牌序（官方回放「同牌序开局」/ 种子导入）：直接采用记录的整副牌库与
		# 符文库顺序，不重洗；每张卡 / 符文都校验合法，坏数据退回正常洗牌。
		if not sim.preset_opening.is_empty():
			var pd_all: Variant = sim.preset_opening.get("decks", [])
			if typeof(pd_all) == TYPE_ARRAY and s < (pd_all as Array).size() \
					and typeof((pd_all as Array)[s]) == TYPE_ARRAY:
				var pd: Array = (pd_all as Array)[s]
				if not pd.is_empty():
					var deck_ok := true
					for cid_p in pd:
						if not sim.cards.has(String(cid_p)):
							deck_ok = false
							break
					if deck_ok:
						deck_out = pd.duplicate()
			var pr_all: Variant = sim.preset_opening.get("runes", [])
			if typeof(pr_all) == TYPE_ARRAY and s < (pr_all as Array).size() \
					and typeof((pr_all as Array)[s]) == TYPE_ARRAY:
				var pr: Array = (pr_all as Array)[s]
				if not pr.is_empty():
					var rune_ok := true
					for rr_v in pr:
						if typeof(rr_v) != TYPE_DICTIONARY \
								or String((rr_v as Dictionary).get("domain", "")) == "":
							rune_ok = false
							break
					if rune_ok:
						rune_out = pr.duplicate(true)
		sim.ps.append({
			"score": 0, "mana": 0, "runes": 0,
			"hand": [],
			"deck": deck_out,
			"trash": [],
			"rune_field": [],
			"rune_deck": rune_out,
			"rune_total": sim.RUNE_DECK_SIZE
		})
	var id_txt = ""
	for d in sim.domain_identity:
		if id_txt != "":
			id_txt += " + "
		id_txt += sim.domain_label(String(d))
	# 侧栏战报只留一句开场；卡池规模、构筑规则、回合制细则属于"规则书"，
	# 打 "doc" 标记后由 UI 侧过滤，只在规则说明 / 战报回溯里出现。
	sim.log_line("新对局 · %s %s" % [
		String(sim.meta.get("set", "OGN")), String(sim.meta.get("set_name", ""))], "gold")
	sim.log_line("卡池 %d 张 · 卡组 %d 主牌 + 1 传奇 + 1 英雄 · 符文牌堆 %d 张" % [
		int(sim.meta.get("pool_size", 0)),
		sim.custom_player_deck.size() if not sim.custom_player_deck.is_empty() else sim.deck_template.size(),
		sim.RUNE_DECK_SIZE], "doc")
	if not sim.custom_player_deck.is_empty():
		sim.log_line("玩家使用自建卡组（%d 张主牌 / %d 张符文）" % [
			sim.custom_player_deck.size(), sim.custom_player_runes.size()], "doc")
	sim.log_line("传奇「%s」· 领域身份 %s：%s" % [
		String(sim.legend.get("name", "?")), id_txt, String(sim.legend.get("description", ""))], "doc")
	if not sim.hero.is_empty():
		sim.log_line("同名英雄「%s」%s · 独立英雄槽（不进抽牌堆）" % [
			String(sim.hero.get("name", "?")),
			(" · " + String(sim.hero.get("subtitle", ""))) if String(sim.hero.get("subtitle", "")) != "" else ""], "doc")
	sim.log_line("构筑规则：主牌与符文牌堆所有领域必须落在 %s 内；法力横置任意符文，符能回收指定色符文。" % id_txt, "doc")
	sim.log_line("严格回合制：逐单位下令、格子参与到达判定；战斗按 Might 汇总对拼，无 HP。", "doc")
	# P0 游戏内接管：BC/PPO 档默认接管响应窗/待决（2026-11-30）。
	#   BC_PENDING=1 强制开启；BC_PENDING=0 强制关闭（A/B / 测试）；
	#   未设置时：本局存在非人类的 BC/PPO 侧就自动开启。
	# 训练 actor 会在 new_game 之后覆盖 external_pending_policy，不受影响。
	var _bc_env = OS.get_environment("BC_PENDING")
	var _has_learned = false
	for _ss0 in [0, 1]:
		if String(sim.ai_strength_for(_ss0)) in ["bc", "ppo", "league"] \
				and not sim._human_controls(_ss0):
			_has_learned = true
			break
	var _pending_on = _bc_env == "1" \
		or (_bc_env != "0" and _has_learned)
	if _pending_on:
		if sim.external_pending_policy.is_null():
			sim.external_pending_policy = Callable(sim, "_bc_pending_hook")
		if sim.external_mulligan_policy.is_null():
			sim.external_mulligan_policy = Callable(sim, "_bc_mulligan_hook")
		if sim.external_sideboard_policy.is_null():
			sim.external_sideboard_policy = Callable(sim, "_bc_sideboard_hook")
		# 2026-11-25：把「人类专属」决策点（支付方案 / 触发排序 / 伤害分配 /
		# 中娅选保 / 待命费用）也交给 BC/PPO 档；其它档位不挂，人类 UI 不受影响。
		# 钩子拒答（权重缺失 / 非学习档）时由 _auto_resolve_pending 自动兜底。
		# 2026-11-26：默认开启（与训练默认 NEW_PENDING=1 一致）；只有显式
		# BC_NEW_PENDING=0 才回到「仅旧待决集」。此前默认关闭会让响应窗落回
		# 启发式，和训练/锚点口径分叉（游戏内 23% vs 服务端 70%）。
		for ss in [0, 1]:
			if OS.get_environment("BC_NEW_PENDING") == "0":
				break
			if String(sim.ai_strength_for(ss)) in ["bc", "ppo", "league"] \
					and not sim._human_controls(ss) \
					and not sim.external_pending_sides.has(ss):
				sim.external_pending_sides.append(ss)
	# 备牌阶段：策略选计划；钩子不可用/弃权时回落 DeckAI 启发式。
	if sim.external_sideboard_policy.is_valid() and sim.sideboard_actor() >= 0:
		var sb_guard = 0
		while sim.sideboard_actor() >= 0 and sb_guard < 4:
			sb_guard += 1
			var ss: Variant = sim.sideboard_actor()
			if not bool(sim.external_sideboard_policy.call(sim, ss)):
				sim.auto_sideboard(ss)
		for ss2 in [0, 1]:
			if not (sim.sideboard_pending[ss2] as Dictionary).is_empty():
				sim.auto_sideboard(int(ss2))
		sim._finish_sideboard_phase()
	if not sim.defer_deal:
		sim.deal_opening()




static func mulligan(sim: Variant, s: int, indices: Array) -> bool:
	if sim.phase != "MULLIGAN" or bool(sim.mulligan_done[s]):
		return false
	var p: Dictionary = sim.ps[s]
	var hand: Array = p["hand"]
	var picked: Array = []
	for i in indices:
		var k = int(i)
		if k >= 0 and k < hand.size() and not picked.has(k):
			picked.append(k)
	if picked.size() > sim.MULLIGAN_MAX:
		picked = picked.slice(0, sim.MULLIGAN_MAX)
	picked.sort()
	picked.reverse()
	var removed: Array = []
	for k in picked:
		removed.append(String(hand[k]))
		hand.remove_at(k)
	sim.draw_cards(s, removed.size())
	var deck: Array = p["deck"]
	for cid in removed:
		deck.insert(0, cid)
	sim.mulligan_done[s] = true
	if removed.is_empty():
		sim.log_line("%s 选择不调度" % sim.side_name(s), "sys")
	else:
		sim.log_line("%s 调度 %d 张（放回主牌堆底部）" % [sim.side_name(s), removed.size()], "sys")
	return true




static func mulligan_actor(sim: Variant) -> int:
	return sim.BATTLE_SETUP.mulligan_actor(sim)




static func mulligan_options(sim: Variant, s: int) -> Array:
	return sim.BATTLE_SETUP.mulligan_options(sim, s)




static func mulligan_apply(sim: Variant, s: int, idx: int) -> bool:
	return sim.BATTLE_SETUP.mulligan_apply(sim, s, idx)




static func mulligan_indices_for(sim: Variant, s: int) -> Array:
	return sim.BATTLE_SETUP.mulligan_indices_for(sim, s)




static func mulligan_heuristic_index(sim: Variant, s: int) -> int:
	return sim.BATTLE_SETUP.mulligan_heuristic_index(sim, s)




static func auto_mulligan(sim: Variant, s: int) -> void:
	sim.BATTLE_SETUP.auto_mulligan(sim, s)




static func sideboard_actor(sim: Variant) -> int:
	return sim.BATTLE_SETUP.sideboard_actor(sim)




static func sideboard_options(sim: Variant, s: int) -> Array:
	return sim.BATTLE_SETUP.sideboard_options(sim, s)




static func sideboard_heuristic_index(sim: Variant, s: int) -> int:
	return sim.BATTLE_SETUP.sideboard_heuristic_index(sim, s)




static func sideboard_apply(sim: Variant, s: int, idx: int) -> bool:
	return sim.BATTLE_SETUP.sideboard_apply(sim, s, idx)




static func auto_sideboard(sim: Variant, s: int) -> void:
	sim.BATTLE_SETUP.auto_sideboard(sim, s)




static func _finish_sideboard_phase(sim: Variant) -> void:
	sim.BATTLE_SETUP._finish_sideboard_phase(sim)




static func finish_mulligan(sim: Variant) -> void:
	sim.BATTLE_SETUP.finish_mulligan(sim)




static func _note_card_played(sim: Variant, s: int, cid: String = "") -> void:
	var was_first: Variant = int(sim.plays_this_turn[s]) == 0
	var had_discount: Variant = not (sim.next_card_discount[s] as Dictionary).is_empty()
	sim.plays_this_turn[s] = int(sim.plays_this_turn[s]) + 1
	if cid != "":
		# UNL 第 14 批：[鼓舞] 812.1.c 需要「本回合打出的卡牌列表」才能区分「其他卡牌」
		(sim.played_cids_this_turn[s] as Array).append(cid)
	if had_discount:
		sim.next_card_discount[s] = {}
	# 维克托：你在对手的回合内打出一张牌 → 额外打出一名 1[S]「随从」到你的基地
	if s != sim.side:
		for vu in sim.units:
			if int(vu["side"]) == s \
					and bool(sim.eff_of(String(vu["cid"])).get("token_on_opp_turn_card", false)):
				sim._spawn_token(s, 1, "随从")
				sim.log_line("  「%s」：你在对手回合打出一张牌 → 打出一名 1[S]「随从」" % [
					sim.card_name(String(vu["cid"]))], "good")
				break
	if not was_first:
		return
	for u in sim.units:
		if int(u["side"]) != s or sim.bf_of(int(u["col"]), int(u["row"])) == -1:
			continue
		if bool(sim.eff_of(String(u["cid"])).get("discount_next_card_on_first", false)):
			# 星界灵鹭是触发式技能（383.3）：入结算链后再生效，对手可响应；
			# 无交互（无头回归）时按旧路径立即生效。
			if sim._use_trigger_chain():
				sim._place_trigger_items([{
					"owner": s, "cid": String(u["cid"]),
					"kind": "bird_discount",
					"payload": {"uid": int(u["uid"]), "cid": String(u["cid"])},
				}])
			else:
				sim.next_card_discount[s] = {"energy": 2, "power": 2}
				sim.log_line("  「%s」：你打出本回合首张牌 → 下一张卡牌费用 -[2] 和 -[A][A]" % [
					sim.card_name(String(u["cid"]))], "good")
			break
	# UNL 第 14 批：打出新牌 → [鼓舞] 条件可能刚成立 → 废牌堆里「可打出自己」的牌变为可激活
	sim._offer_trash_self_replays(s)




static func _enemy_ready_prevented(sim: Variant, u: Dictionary) -> bool:
	var us = int(u.get("side", -1))
	for e in sim.units:
		if int(e["side"]) == us:
			continue
		if sim.bf_of(int(e["col"]), int(e["row"])) < 0:
			continue
		if bool(sim.eff_of(String(e["cid"])).get("prevent_enemy_ready_by_spell", false)):
			return true
	return false




static func _on_unit_ready(sim: Variant, u: Dictionary) -> void:
	# 搜魔人典狱长：位于战场上时，禁止敌方单位/装备通过法术或技能变为活跃
	if sim._enemy_ready_prevented(u):
		u["exhausted"] = true
		sim.log_line("  「搜魔人典狱长」：敌方「%s」无法被技能变为活跃" % [
			sim.card_name(String(u.get("cid", "")))], "sys")
		return
	var rb: Variant = int(sim.eff_of(String(u.get("cid", ""))).get("ready_buff_s", 0))
	# 海盗避风港（装备）：每当你让一名友方单位变为活跃 → 该单位本回合 [S]+N
	var us = int(u.get("side", -1))
	if us >= 0 and us < sim.gear.size():
		rb += sim.gear_eff_sum(us, "on_ready_ally_buff_s")
	if rb <= 0:
		return
	u["buff_s"] = int(u.get("buff_s", 0)) + rb
	sim.log_line("  「%s」变为活跃 → 本回合 [S]+%d（现 %d）" % [
		sim.card_name(String(u["cid"])), rb, sim._eff_might(u)], "good")




static func _burn1_unit_buff(sim: Variant, s: int, auto_pick: bool) -> void:
	var p: Dictionary = sim.ps[s]
	var deck: Array = p["deck"]
	if deck.is_empty():
		sim.log_line("「遗落圣物」：主牌堆为空 → 无法 [燃烧1]", "sys")
		return
	var cid = String(deck.pop_back())
	(p["trash"] as Array).append(cid)
	var cd: Dictionary = sim.cards.get(cid, {})
	sim.log_line("%s 「遗落圣物」[燃烧1]：「%s」进入废牌堆" % [
		sim.side_name(s), sim.card_name(cid)], "bad")
	if sim.primary_type(cd) != sim.CT_UNIT:
		return
	var m = int(cd.get("might", 0))
	if m <= 0:
		return
	if auto_pick:
		var best_b: Dictionary = {}
		for u in sim.units:
			if int(u["side"]) == s and (best_b.is_empty() or sim._eff_might(u) > sim._eff_might(best_b)):
				best_b = u
		if best_b.is_empty():
			sim.log_line("  「遗落圣物」：没有友方单位 → 加成落空", "sys")
			return
		best_b["buff_s"] = int(best_b.get("buff_s", 0)) + m
		sim.log_line("  → 「%s」本回合 [S]+%d（现 %d）" % [
			sim.card_name(String(best_b["cid"])), m, sim._eff_might(best_b)], "good")
	else:
		if sim._spell_targets(s, false, 0, "own").is_empty():
			sim.log_line("  「遗落圣物」：没有友方单位 → 加成落空", "sys")
			return
		sim.pending_target = {"side": s, "kind": "buff_s", "src_uid": -1,
			"cid": "ven-108-166", "spell": true, "n": m}
		sim.log_line("  → 选择一名友方单位，本回合 [S]+%d" % m, "sys")




static func _end_turn_reveal_play_unit(sim: Variant, s: int) -> void:
	var deck: Array = sim.ps[s]["deck"]
	var revealed: Array = []
	var unit_cid = ""
	while not deck.is_empty():
		var c = String(deck.pop_back())
		var cd: Dictionary = sim.cards.get(c, {})
		if sim.primary_type(cd) == sim.CT_UNIT:
			unit_cid = c
			break
		revealed.append(c)
	for i in range(revealed.size() - 1, -1, -1):
		deck.insert(0, String(revealed[i]))   # 回收 = 放回主牌堆底
	sim.log_line("  「闪耀极光」：展示 %d 张非单位牌 → 回收" % revealed.size(), "sys")
	if unit_cid == "":
		sim.log_line("  「闪耀极光」：主牌堆已无单位牌 → 无牌可打出", "sys")
		return
	var c2: Dictionary = sim.cards.get(unit_cid, {})
	sim.log_line("  「闪耀极光」：翻出单位「%s」→ 放逐后无视费用打出" % [
		sim.card_name(unit_cid)], "gold")
	var new_uid: Variant = sim.uid_seq
	sim.uid_seq += 1
	sim.units.append({
		"uid": new_uid, "cid": unit_cid, "side": s,
		"col": sim._first_deploy_col(s), "row": sim.DEPLOY[s],
		"exhausted": true, "damage": 0, "buff_s": 0,
		"move_count": 0, "immune": false, "card": c2, "empowered": 0
	})
	sim._apply_offhand_entry(s, sim.units[sim.units.size() - 1])
	sim.legend_trigger("play_outside_hand", s, {"cid": unit_cid})
	# 结束阶段直接结算 on-play，不额外开响应链（避免回合结束与链结算互相等待）
	sim.apply_on_play(s, c2, new_uid, true)




static func _start_main_destroy3_score(sim: Variant, s: int, self_g: Dictionary) -> void:
	var objs: Array = []
	for u in sim.units:
		if int(u["side"]) == s:
			objs.append({"kind": "unit", "ref": u, "cost": sim._eff_might(u)})
	for g in (sim.gear[s] as Array):
		if int((g as Dictionary)["uid"]) == int(self_g["uid"]):
			continue
		objs.append({"kind": "gear", "ref": g,
			"cost": int(((g as Dictionary).get("card", {}) as Dictionary).get("energy", 0))})
	if objs.size() < 3:
		sim.log_line("「瓶中星海」：友方单位/装备不足 3 个 → 不发动", "sys")
		return
	objs.sort_custom(func(a, b): return int(a["cost"]) < int(b["cost"]))
	var destroyed = 0
	for i in range(3):
		var ob: Dictionary = objs[i]
		if String(ob["kind"]) == "unit":
			var vu: Dictionary = ob["ref"]
			sim.log_line("  「瓶中星海」：摧毁友方「%s」" % sim.card_name(String(vu["cid"])), "bad")
			sim.kill_unit(vu)
		else:
			var vg: Dictionary = ob["ref"]
			sim.log_line("  「瓶中星海」：摧毁友方装备「%s」" % sim.card_name(String(vg["cid"])), "bad")
			sim._destroy_gear_by_uid(int(vg["uid"]))
		destroyed += 1
	if destroyed >= 3:
		sim._grant_bonus_score(s, "瓶中星海·摧毁三件")




static func _move_unit_to_base(sim: Variant, u: Dictionary) -> void:
	# 必须走 place_unit：它同时写 u["loc"]。只改 col/row 会让 loc_of() 继续读到
	# 旧的 "bf0/bf1"（loc_of 优先读 loc）→ 单位既不在战场也不在基地：
	# 画面消失、units_in_bf 仍算它在战场（征服不加分，2026-11-18 战报现场）。
	sim.place_unit(u, sim.LOC_BASE)




static func _offer_move_base_own_multi(sim: Variant, s: int, cid: String, remaining: int,
		moved: Array = []) -> void:
	var mov: Array = moved.duplicate()
	var cands: Array = []
	for u in sim.units:
		if int(u["side"]) != s:
			continue
		if mov.has(int(u["uid"])):
			continue
		if sim.bf_of(int(u["col"]), int(u["row"])) < 0:
			continue
		cands.append(u)
	if int(remaining) <= 0 or cands.is_empty():
		if mov.is_empty():
			sim.log_line("%s「%s」：没有可移回基地的友方战场单位 → 法术空放" % [
				sim.side_name(s), sim.card_name(cid)], "sys")
		else:
			sim.log_line("%s「%s」：共移回 %d 名友方单位到基地" % [
				sim.side_name(s), sim.card_name(cid), mov.size()], "good")
		return
	var opts: Array = []
	var acts: Array = []
	for u2 in cands:
		opts.append("移回「%s」%d[S]" % [
			sim.card_name(String(u2["cid"])), sim._eff_might(u2)])
		acts.append({"type": "move_base_own_pick", "uid": int(u2["uid"]),
			"cid": cid, "remaining": int(remaining) - 1, "moved": mov})
	opts.append("完成选择（已移回 %d 名）" % mov.size())
	acts.append({"type": "move_base_own_done", "cid": cid, "moved": mov})
	sim.pending_target = {"side": s, "kind": "choice", "cid": cid, "src_uid": -1,
		"options": opts, "option_actions": acts,
		"title": "闪现：将最多 %d 名友方单位移回基地" % int(remaining)}
	sim.log_line("%s「%s」：选择第 %d 名要移回基地的友方单位（可少选）" % [
		sim.side_name(s), sim.card_name(cid), mov.size() + 1], "sys")




static func _move_base_own_pick(sim: Variant, s: int, act: Dictionary) -> void:
	var cid = String(act.get("cid", ""))
	var u: Variant = sim.unit_by_id(int(act.get("uid", -1)))
	var mov: Array = (act.get("moved", []) as Array).duplicate()
	if u.is_empty() or int(u["side"]) != s \
			or sim.bf_of(int(u["col"]), int(u["row"])) < 0:
		sim.log_line("  闪现：所选友方单位已不在战场 → 跳过", "sys")
	else:
		mov.append(int(u["uid"]))
		sim._move_unit_to_base(u)
		sim.log_line("  闪现：友方「%s」移回基地" % sim.card_name(String(u["cid"])), "good")
	sim._offer_move_base_own_multi(s, cid, int(act.get("remaining", 0)), mov)
	# 没有后续候选时 helper 只写日志；这里负责法术收尾。
	if sim.pending_target.is_empty():
		sim._finish_spell_owner(s, cid)


