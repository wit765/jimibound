extends RefCounted
## BattleApplyAction（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func apply_action(sim: Variant, a: Dictionary) -> String:
	var r: Variant = sim._apply_action_inner(a)
	sim._scan_strong_units()
	return r




static func _siren_discount_available(sim: Variant, s: int, cid: String) -> bool:
	if not sim._legend_is("rad-174-167", s) or not bool(sim.legend_ready[s]):
		return false
	var c: Dictionary = sim.cards.get(cid, {})
	if sim.primary_type(c) != sim.CT_SPELL or int(c.get("energy", 0)) < 2:
		return false
	return sim._rad_units(s, "own", false).size() >= 3




static func _apply_legend_siren(sim: Variant, s: int) -> bool:
	if not sim._legend_is("rad-174-167", s) or not bool(sim.legend_ready[s]):
		return false
	var ids: Array = sim._rad_units(s, "own", false)
	if ids.size() < 3:
		return false
	ids.sort_custom(func(a, b):
		var ua: Variant = sim.unit_by_id(int(a))
		var ub: Variant = sim.unit_by_id(int(b))
		if ua.is_empty() or ub.is_empty():
			return false
		return sim._eff_might(ua) < sim._eff_might(ub))
	for i in range(3):
		var su: Variant = sim.unit_by_id(int(ids[i]))
		if not su.is_empty():
			su["exhausted"] = true
	sim.legend_ready[s] = false
	sim.siren_discount[s] = 2
	sim.log_line("  传奇「星籁歌姬」：我及 3 名友方单位休眠 → 下一个法术费用 -2", "gold")
	return true




static func _legend_ability_trigger(sim: Variant, s: int, energy: int) -> void:
	if energy >= 7:
		sim.legend_trigger("play_ability", s, {"energy": energy})




static func _scan_strong_units(sim: Variant) -> void:
	# 雷克顿式「战力变为 ≥N → 强化」不依赖传奇，先单独扫一遍。
	sim._scan_self_empower_units()
	var has_evt: Variant = sim.legend_def_for(0).has("unit_became_strong") 		or sim.legend_def_for(1).has("unit_became_strong")
	if not has_evt:
		return
	for u in sim.units.duplicate():
		var strong: Variant = sim._eff_might(u) >= 5
		var was = bool(u.get("strong_state", false))
		if strong and not was:
			if not sim.pending_target.is_empty():
				continue
			u["strong_state"] = true
			sim.legend_trigger("unit_became_strong", int(u["side"]),
				{"uid": int(u["uid"]), "strong": true})
		else:
			u["strong_state"] = strong




static func _scan_strong_units_if_idle(sim: Variant) -> void:
	if not sim.pending_target.is_empty() or not sim.spell_chain.is_empty() \
			or not sim.pending_discard.is_empty() or not sim.pending_counter.is_empty() \
			or not sim.pending_peek.is_empty() or not sim.pending_extra_cost.is_empty():
		return
	sim._scan_strong_units()




static func _payment_plans_for(sim: Variant, s: int, a: Dictionary) -> Array:
	var ty = String(a.get("type", ""))
	if not (ty in ["play", "gear", "spell", "hero"]):
		return []
	var cid = ""
	if ty in ["play", "gear", "spell"]:
		var hi = int(a.get("hi", -1))
		var hand: Array = sim.ps[s]["hand"]
		if hi >= 0 and hi < hand.size():
			cid = String(hand[hi])
	elif ty == "hero":
		var hc: Dictionary = sim.hero_for_side(s)
		cid = String(hc.get("id", ""))
	if cid == "":
		return []
	var c: Dictionary = sim.cards.get(cid, {})
	var need_e = int(c.get("energy", 0))
	var need_p = int(c.get("power", 0))
	if need_e + need_p <= 0:
		return []
	var by_dom = {}
	var field: Array = sim.ps[s]["rune_field"]
	for i in range(field.size()):
		if bool((field[i] as Dictionary).get("exhausted", false)):
			continue
		var d = String((field[i] as Dictionary).get("domain", ""))
		if not by_dom.has(d):
			by_dom[d] = []
		(by_dom[d] as Array).append(i)
	if by_dom.size() < 2:
		return []
	var ds: Array = by_dom.keys()
	ds.sort_custom(func(x, y):
		return (by_dom[x] as Array).size() < (by_dom[y] as Array).size())
	var order_asc: Array = []
	for d in ds:
		order_asc.append_array(by_dom[d])
	var order_desc: Array = []
	for i in range(ds.size() - 1, -1, -1):
		order_desc.append_array(by_dom[ds[i]])
	var plans: Array = [{"label": "自动", "tap": [], "recycle": []}]
	# 保主色：先横置/回收最少见的领域，留下数量最多的领域。
	plans.append({"label": "保主色",
		"tap": order_asc.slice(0, need_e),
		"recycle": order_asc.slice(need_e, need_e + need_p)})
	# 保副色：先横置/回收最常见领域。
	plans.append({"label": "保副色",
		"tap": order_desc.slice(0, need_e),
		"recycle": order_desc.slice(need_e, need_e + need_p)})
	var uniq: Array = []
	for p in plans:
		var key = "%s|%s" % [str(p["tap"]), str(p["recycle"])]
		var dup = false
		for q in uniq:
			if "%s|%s" % [str(q["tap"]), str(q["recycle"])] == key:
				dup = true
				break
		if not dup:
			uniq.append(p)
	return uniq




static func _apply_payment_plan(sim: Variant, idx: int) -> bool:
	if sim.pending_payment.is_empty():
		return false
	var pp: Variant = sim.pending_payment
	sim.pending_payment = {}
	var plans: Array = pp.get("plans", [])
	if idx < 0 or idx >= plans.size():
		return false
	var s = int(pp.get("side", -1))
	var act: Dictionary = pp.get("act", {})
	var ty = String(act.get("type", ""))
	var cid = ""
	if ty in ["play", "gear", "spell"]:
		var hi = int(act.get("hi", -1))
		var hand: Array = sim.ps[s]["hand"]
		if hi >= 0 and hi < hand.size():
			cid = String(hand[hi])
	elif ty == "hero":
		var hc: Dictionary = sim.hero_for_side(s)
		cid = String(hc.get("id", ""))
	var key = cid if cid != "" else "__ability__"
	var plan: Dictionary = plans[idx]
	sim.manual_tap[s] = (plan.get("tap", []) as Array).duplicate()
	sim.manual_tap_cid[s] = key
	sim.manual_recycle[s] = (plan.get("recycle", []) as Array).duplicate()
	sim.manual_recycle_cid[s] = key
	sim._pay_plan_active = true
	sim.apply_action(act)
	sim._pay_plan_active = false
	sim.manual_tap[s] = []
	sim.manual_recycle[s] = []
	sim.manual_tap_cid[s] = ""
	sim.manual_recycle_cid[s] = ""
	return true




static func _apply_action_inner(sim: Variant, a: Dictionary) -> String:
	# 策略侧：出牌前先问支付偏好（自动 / 保主色 / 保副色）；人类 UI 不受影响。
	if sim.policy_pay_plan and sim._policy_controls(sim.side) and not sim._pay_plan_active:
		var pp_plans: Variant = sim._payment_plans_for(sim.side, a)
		if pp_plans.size() > 1:
			sim.pending_payment = {"side": sim.side, "act": a.duplicate(true),
				"plans": pp_plans}
			return "pending"
	# 每次动作开始时清空 apply 阶段的光环/贴附缓存；动作内按序列 key 复用。
	sim._apply_aura_cache.clear()
	sim._apply_gear_cache.clear()
	match String(a.get("type", "end")):
		"hero":
			# 英雄槽：额外固定手牌。AI / 无头路径直接走 play_hero，再自动收口 on-play。
			var hcol = int(a.get("col", sim._first_deploy_col(sim.side)))
			var hrow = int(a.get("row", sim.DEPLOY[sim.side]))
			if sim.play_hero(hcol, sim.side, hrow):
				sim._auto_resolve_pending()
				return "hero"
			return "end"
		"play":
			var hi = int(a["hi"])
			# AI / 代走：[急速] 自动决策——负担得起且留 1 枚余量 → 额外付费活跃进场
			var haste = false
			var hand: Array = sim.ps[sim.side]["hand"]
			if hi >= 0 and hi < hand.size():
				var pcid = String(hand[hi])
				if sim.eff_of(pcid).get("haste", false) \
						and not sim.eff_of(pcid).get("aura_active_entry", false):
					# 额外费用 = 1 法力 + 1 枚对应色符能；留 1 枚余量。
					var hc_ai: Variant = sim.haste_extra_cost(sim.side, pcid)
					var need: Variant = sim.unit_energy_cost(sim.side, pcid) + int(hc_ai["energy"])
					haste = sim.can_pay_haste(sim.side, pcid) \
						and sim.available_energy(sim.side) >= need + 1
			# col 缺省兜底：策略/导出轨迹里偶发缺 col 的 play 动作，
			# 旧版 a["col"] 硬访问会抛错并中断整条动作执行——战报写「想出牌」，
			# 但手牌不变、什么都没发生。用默认落点补上，保证牌真正打出。
			var pcol = int(a.get("col", -1))
			if pcol < 0 and hi >= 0 and hi < hand.size():
				pcol = sim._ai_deploy_col(sim.side, sim.cards[String(hand[hi])])
			# 策略侧：急速是否支付额外费用是独立决策点，不替 PPO 自动判。
			if sim._policy_controls(sim.side) and hi >= 0 and hi < hand.size() \
					and bool(sim.eff_of(String(hand[hi])).get("haste", false)) \
					and sim.can_pay_haste(sim.side, String(hand[hi])):
				var hc_choice: Variant = sim.haste_extra_cost(sim.side, String(hand[hi]))
				if int(hc_choice.get("energy", 0)) + int(hc_choice.get("power", 0)) > 0:
					sim.pending_haste_choice = {"side": sim.side, "hi": hi, "col": pcol,
						"row": int(a.get("row", -1)), "cid": String(hand[hi]),
						"extra": hc_choice.duplicate(true)}
					return "pending"
			if sim.play_card(hi, pcol, haste):
				# 出牌计数已由 play_card 递增，避免 AI 路径重复计 2 次
				# 非交互路径（AI / 无头回归 / 代走一步）：自动结算弃牌/目标/看顶/改打出
				sim._auto_resolve_pending()
				return "play"
			if OS.get_environment("BC_DEBUG") == "1" and sim._dbg_play < 3:
				sim._dbg_play += 1
				var dbg_hand: Array = sim.ps[sim.side]["hand"]
				var dbg_cid = String(dbg_hand[hi]) if hi >= 0 and hi < dbg_hand.size() else ""
				print("[PLAY_FAIL] s=", sim.side, " hi=", hi, " cid=", dbg_cid,
					" reason=", sim.play_block_reason(sim.side, dbg_cid),
					" phase=", sim.phase, " side_var=", sim.side,
					" mana=", sim.available_energy(sim.side), " turn=", int(sim.turn),
					" pending=", sim.pending_actor(), " chain=", sim.spell_chain.size())
			sim.end_turn()
			return "end"
		"gear":
			# AI 主阶段打装备：和人类点击同一入口（play_card 内部按卡型分流）。
			# 以前这里没有分支 → gear 动作落到 _ 分支直接结束回合，AI 从来不打装备。
			if sim.play_card(int(a["hi"]), int(a.get("col", -1))):
				sim._auto_resolve_pending()
				return "gear"
			sim.end_turn()
			return "end"
		"equip":
			# AI [装配]：begin_equip 打开选宿主待决，_auto_resolve_pending 自动选最强友方。
			if sim.begin_equip(int(a.get("gu", -1)), sim.side):
				sim._auto_resolve_pending()
				return "equip"
			return "end"
		"empower":
			# AI / 无头：支付费用强化单位或装备。
			var eu: Variant = sim.unit_by_id(int(a.get("uid", -1)))
			if eu.is_empty() and int(a.get("guid", -1)) >= 0:
				for gg in (sim.gear[sim.side] as Array):
					if int((gg as Dictionary).get("uid", -1)) == int(a["guid"]):
						eu = gg
						break
			if not eu.is_empty() and int(eu["side"]) == sim.side and sim.do_empower(sim.side, eu):
				sim._auto_resolve_pending()
				return "empower"
			return "end"
		"legend_t":
			# AI 使用资源型传奇 [T]（卡莎：生成限法术符能）
			if sim.activate_legend(sim.side):
				return "legend"
			return "end"
		"spell":
			var shi = int(a.get("hi", -1))
			var want_echo = false
			var hint_uid = int(a.get("uid", -1))
			if shi >= 0 and shi < (sim.ps[sim.side]["hand"] as Array).size():
				var ecid: Variant = String((sim.ps[sim.side]["hand"] as Array)[shi])
				want_echo = not sim._echo_cost_of(ecid, sim.side).is_empty() and sim._echo_affordable(sim.side, ecid)
				# buff 类法术的目标写进链项（target_uid / prechain_kind）：
				# 这样即使中间隔着玩家反制响应窗，结算时仍按 AI 计划的目标加，
				# 不会被 auto_resolve_target 改成「战力最高的友方」。
				if hint_uid >= 0:
					var pkind = ""
					for hop in (sim.spell_of(ecid).get("ops", []) as Array):
						var hon = String((hop as Dictionary).get("op", ""))
						if hon == "buff_s" or hon == "double_might":
							pkind = hon
							break
					if pkind != "":
						sim._prechain_target = hint_uid
						sim._prechain_kind = pkind
						sim._prechain_extra = {}
						sim._prechain_consumed = false
			# 把 AI 在主阶段选好的目标交给 auto_resolve_target（预选窗用）。
			sim.ai_target_hint = hint_uid
			if sim.play_spell(shi, sim.side, want_echo):
				# 法术目标由 auto_resolve_target 选择（伤害优先击杀敌方最强）
				sim._auto_resolve_pending()
				sim.ai_target_hint = -1
				sim._prechain_target = -1
				sim._prechain_kind = ""
				return "spell"
			sim.ai_target_hint = -1
			sim._prechain_target = -1
			sim._prechain_kind = ""
			sim.end_turn()
			return "end"
		"move":
			if sim.move_unit(int(a["uid"]), int(a["c"]), int(a["r"])):
				# 移动触发的弃牌/看顶/战斗展示等也要在非交互路径里结算完
				sim._auto_resolve_pending()
				return "move"
			sim.end_turn()
			return "end"
		"ambush_set":
			if sim.ambush_set(sim.side, int(a["hi"])):
				return "ambush"
			sim.end_turn()
			return "end"
		"ambush_flip":
			# 自己回合主动翻 [待命]（伊芙琳式拉人）：翻出后的选择/开战一并收口。
			if sim.ambush_flip(sim.side, int(a.get("idx", -1)), 0):
				sim._auto_resolve_pending()
				sim._scan_contested_battles()
				sim._process_pending_battles()
				return "ambush_flip"
			sim.end_turn()
			return "end"
		"unit_skill":
			# 单位 [T] 主动技（AI / BC / PPO 主阶段动作）。skill 由 enumerate_actions
			# 直接带上，避免再走多技能菜单；activate_unit 内部会复核费用/横置/目标。
			# 失败按安全无操作处理（不额外 end_turn，交给调用方决定是否收手），
			# 成功则像其他主动作一样把技能挂起的目标/链自动收口。
			var sk_uid = int(a.get("uid", -1))
			var sk_d: Dictionary = a.get("skill", {})
			if not sk_d.is_empty() and sim.activate_unit(sk_uid, sim.side, sk_d):
				sim._auto_resolve_pending()
				return "unit_skill"
			return "end"
		_:
			sim.end_turn()
			return "end"
	return "end"


