extends RefCounted
## 链/对决结算共享层（从 BattleSim 拆分）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 造成循环依赖。

static func chain_tick(sim: Variant) -> void:
	if not sim.ui_reactions or sim._chain_busy:
		sim._chain_tick_impl()
		return
	sim._fepr_enter(sim.FeprStage.EXECUTE)
	sim._chain_tick_impl()
	sim._fepr_exit()



static func chain_tick_impl(sim: Variant) -> void:
	if sim._chain_busy or not sim.ui_reactions:
		return
	# 厄斐琉斯：其它待决结算完后，补开排队中的复制技能实例选择。
	if sim.pending_target.is_empty() and not sim._aph_choice_queue.is_empty():
		sim._open_next_aph_choice()
		if not sim.pending_target.is_empty():
			return
	# [百炼] 的可选装配确认：当前没有别的待决时先弹出来，结算完再继续走链。
	if sim.pending_target.is_empty() and not sim.pending_weaponmaster.is_empty():
		sim._process_weaponmaster_queue()
		if not sim.pending_target.is_empty():
			return
	# 雷克塞光环：非手牌打出的单位是否支付 [急速]（等其它浮层结清后补弹）。
	if sim.pending_target.is_empty() and not sim.pending_offhand_haste.is_empty():
		sim._pump_offhand_haste()
		if not sim.pending_target.is_empty():
			return
	# 被待决浮层挡下的「单位变为强力」传奇触发：浮层清空后补扫。
	if sim.pending_target.is_empty():
		sim._scan_strong_units()
		# 补扫刚弹出确认页 → 先等玩家选择，别继续推战斗/链收尾。
		if not sim.pending_target.is_empty():
			return
	if sim.spell_chain.is_empty():
		sim._flush_deferred_triggers()
		# 帝国谕令：战斗伤害触发的摧毁已全部结算 → 继续被挂起的战斗结果判定。
		if sim._resume_decree_combat_if_ready():
			return
		# 开战触发上链：链/目标全部结算完 → 重入被挂起的战斗。
		# 如果这次战斗的法术对决还没开（链占用时就没开成），重入时补开；
		# 对决已经打完的（开战触发上链）才跳过。
		if sim.spell_chain.is_empty() and not sim._resume_showdown.is_empty() \
				and sim.pending_target.is_empty() and sim.pending_counter.is_empty() \
				and sim.pending_peek.is_empty() and sim.winner < 0:
			var rs: Dictionary = sim._resume_showdown
			sim._resume_showdown = {}
			var rs_bf := int(rs.get("bf", -1))
			var rs_atk := int(rs.get("atk", -1))
			var rs_before := int(rs.get("before", int(sim.control[rs_bf]) if rs_bf >= 0 else -1))
			sim.showdown(rs_bf, rs_atk, bool(rs.get("duel_done", true)))
			# 重入时又开了新链/战斗 → 等下一次收尾，别按中途控制权提前计分。
			if not sim._resume_showdown.is_empty() or not sim.pending_peek.is_empty() \
					or not sim.pending_combat_showdown.is_empty():
				return
			# 交互式伤害分配待确认：控制权/分数由 _finish_showdown 收尾时补记。
			if sim._defer_conquer_to_damage(rs_before, -2):
				return
			# 与 _finish_attack_entry 收尾同口径：战斗赢下的征服分要在此补记，
			# 否则「开战触发上链 → 重入结算」这条路径会漏征服（对比对决路径）。
			# 计分方同样取战斗后的实际控制方（防守方守住并夺下战场也算征服）。
			# 战斗/对决已收尾、链为空，这里显式允许失守；外层仍处于 FEPR EXECUTE。
			sim.recompute_control(1)
			var rs_ctrl := int(sim.control[rs_bf]) if rs_bf >= 0 else -2
			if rs_ctrl >= 0 and rs_before != rs_ctrl:
				sim.try_score(rs_ctrl, rs_bf, "conquer")
			return
		# 323.8：链/效果结算后若出现双方单位同处一个战场 → 战斗待发生。
		sim._scan_contested_battles()
		sim._process_pending_battles()
		return
	var item: Dictionary = sim.spell_chain.back()
	if not bool(item.get("resolving", false)):
		return
	if not sim.pending_target.is_empty() or not sim.pending_peek.is_empty() \
			or not sim.pending_discard.is_empty() or not sim.pending_repeat_exec.is_empty() \
			or not sim.pending_extra_cost.is_empty() or not sim.pending_blade_ready.is_empty() \
			or not sim.pending_wrist_choice.is_empty() \
			or not sim.pending_morde_choice.is_empty() \
			or not sim.pending_echo_repeat.is_empty():
		return
	sim.spell_chain.pop_back()
	# 被夺取控制权的法术若没有走 _finish_spell（无目标效果），在此清掉所有权覆盖，
	# 避免同名卡后续被错误地送回旧所有者的牌堆。
	var popped_cid := String(item.get("cid", ""))
	if sim._spell_owner_override.has(popped_cid):
		sim._spell_owner_override.erase(popped_cid)
	sim._after_resolution(item)
	# 结算完当前项且链已空 → 把结算过程中触发的技能补入链。
	if sim.spell_chain.is_empty():
		sim._flush_deferred_triggers()


static func resolve_counter_item(sim: Variant, item: Dictionary) -> void:
	var s := int(item.get("side", -1))
	var ccid := String(item.get("cid", ""))
	sim._resolve_counter_item_effect(item)
	if sim.is_spell(ccid):
		sim.spell_played_this_turn[s] = int(sim.spell_played_this_turn[s]) + 1
		sim._on_spell_cast_triggers(s, ccid, int(item.get("paid_energy", 0)))
		sim._note_card_played(s, ccid)
		sim._trigger_second_card_play(s)
	sim.recompute_control()


static func resolve_counter_item_effect(sim: Variant, item: Dictionary) -> void:
	var s := int(item.get("side", -1))
	var ccid := String(item.get("cid", ""))
	var spec: Dictionary = sim.COUNTER_SPELLS.get(ccid, {})
	var tidx: int = sim._chain_index_of_seq(int(item.get("counter_target_seq", -1)))
	if tidx < 0:
		sim.log_line("  「%s」结算：目标已不在结算链上，无效化落空" % sim.card_name(ccid), "sys")
		return
	var orig: Dictionary = sim.spell_chain[tidx]
	var caster := int(orig.get("side", -1))
	# 确认者/所有者：控制权变更（灵魂折镜）不改变法术归属与「谁打出的」。
	var confirm_side := int(orig.get("confirm_side", caster))
	var orig_cid := String(orig.get("cid", ""))
	var was_trashed := bool(orig.get("trashed", false))
	# 倒转神通 / 灵魂折镜：不无效化，改为夺取控制权并重新指定目标。
	if bool(spec.get("steal_spell", false)):
		# 灵魂折镜：可选择支付 [A] 获得控制权；未支付则走「否则无效化」。
		# FAQ 24：支付 [A] 的控制权变更与「防无效化」无关（梅尔也挡不住）。
		var steal_pw := int(spec.get("steal_spell_power", 0))
		var can_steal := true
		if steal_pw > 0:
			can_steal = sim.available_power(s, "") >= steal_pw
			if not can_steal:
				sim.log_line("  「%s」：没有 [A] 符能 → 不获得控制权" % sim.card_name(ccid), "sys")
		var pay_declined := bool(item.get("steal_pay_declined", false))
		if can_steal and steal_pw > 0 and not pay_declined \
				and (sim._human_controls(s) or sim._policy_controls(s)):
			# FAQ 24/25：人类/策略必须手选是否支付 [A]，不能「付得起就自动付」。
			# 选项页同时是支付确认页：确认后才扣符能并进入重选目标。
			sim.pending_target = {"side": s, "kind": "steal_pay",
				"cid": ccid, "spell_cid": orig_cid,
				"orig_seq": int(orig.get("seq", -1)),
				"cost": steal_pw,
				"resume_counter_item": item.duplicate(true),
				"options": ["支付 [%d] 符能 · 获得控制权" % steal_pw,
					"不支付 · 「否则无效化」"],
				"option_actions": [
					{"type": "steal_pay", "pay": true, "i": 0,
						"label": "支付 [%d] 符能 · 获得控制权" % steal_pw},
					{"type": "steal_pay", "pay": false, "i": 1,
						"label": "不支付 · 「否则无效化」"}],
				"title": "灵魂折镜：是否支付 [%d] 符能？" % steal_pw,
				"description": "支付后获得该法术的控制权，并可重新指定目标；不支付则按卡面「否则无效化」结算（已强化梅尔可阻止无效化）。"}
			sim.log_line("%s 的「%s」：选择是否支付 [%d] 符能获得控制权" % [
				sim.side_name(s), sim.card_name(ccid), steal_pw], "sys")
			return
		if can_steal and not pay_declined:
			if steal_pw > 0:
				sim.pay_power_any(s, steal_pw)
				sim.log_line("%s 为「%s」支付 [%d] 符能 → 获得法术控制权" % [
					sim.side_name(s), sim.card_name(ccid), steal_pw], "gold")
			sim._take_stolen_spell_control(s, ccid, orig, item, confirm_side, caster)
			return
		# 没支付 [A] / 选择不支付 → 继续走下方「无效化」（梅尔可阻止）。
	# 崩解之沙（FAQ 31）：按「确认历史」复核条件；条件不足则结算但不无效化。
	if bool(spec.get("require_opp_other_spell", false)):
		if not sim.is_spell(orig_cid) \
				or int(orig.get("side", -1)) == s \
				or not sim._opp_confirmed_other_spell(confirm_side,
					int(orig.get("seq", -1))):
			sim.log_line("  「%s」：对手本回合尚未确认过其他法术 → 不无效化" % [
				sim.card_name(ccid)], "gold")
			return
	# 暴怒箴言 / 梅尔 [已强化]：无效化不发生，但反制牌仍结算（附带的 [洞察] 照常）。
	var negated := false
	if sim._spell_uncounterable(orig_cid):
		sim.log_line("  「%s」：此牌无法被无效化（「%s」落空）" % [
			sim.card_name(orig_cid), sim.card_name(ccid)], "gold")
		negated = true
	elif sim._controller_spells_uncounterable(caster):
		sim.log_line("  「%s」：控制者拥有 [已强化] 梅尔 → 该法术无法被无效化（「%s」落空）" % [
			sim.card_name(orig_cid), sim.card_name(ccid)], "gold")
		negated = true
	if negated:
		# FAQ 23：遗弃仍会结算并执行 [洞察]，但不发生「无效化」，
		# 目标法术不进废牌堆/不回手牌，之后照常结算并进入原施法者的废牌堆。
		sim.log_line("  「%s」结算完成：未发生「无效化」→「%s」继续留在结算链等待结算" % [
			sim.card_name(ccid), sim.card_name(orig_cid)], "gold")
		if int(spec.get("insight", 0)) > 0:
			sim.predict(s, int(spec["insight"]), ccid)
		if sim._ai_side_of(s) and not sim.pending_peek.is_empty():
			sim._auto_resolve_pending()
		return
	# 强买强卖：目标控制者支付 [2] → 原法术继续结算（原型口径：付得起就一定付）。
	if spec.has("avoid_cost"):
		var ac: Dictionary = spec["avoid_cost"]
		var ac_e := int(ac.get("energy", 0))
		if sim.available_energy(caster) >= ac_e:
			sim._pay_single(caster, {"energy": ac_e})
			sim.sync_rune_counters(caster)
			sim.log_line("%s 支付 %d 法力以避免「%s」被无效化" % [
				sim.side_name(caster), ac_e, sim.card_name(orig_cid)], "sys")
			return
	# 无效化：目标离开结算链。
	sim.spell_chain.remove_at(tidx)
	# 邪鸦魔典：被反制的法术仍算「打出的下一个法术」→ 消耗掉伤害加成。
	sim.cast_spell_damage_plus[caster] = 0
	sim.last_cast_countered = true
	if not sim.pending_spell.is_empty() and String(sim.pending_spell.get("cid", "")) == orig_cid:
		sim.pending_spell = {}
	var orig_via := String(orig.get("via", ""))
	var orig_noun := "技能" if orig_via in ["unit_skill", "equip_ability"] \
		else ("装备" if orig_via == "play_gear" else "法术")
	sim.log_line("%s 以 [反应]「%s」无效化 %s 的%s「%s」" % [
		sim.side_name(s), sim.card_name(ccid), sim.side_name(caster), orig_noun,
		sim.card_name(orig_cid)], "gold")
	# 反制结算的可见反馈：只写战报时「效果未结算」看起来像没实装
	# （2026-11-21 反馈：缄默术康了星落但场上毫无表现）。
	if sim.ui_reactions:
		sim.fx_push("counter_negate", {"side": s, "ccid": ccid,
			"orig_cid": orig_cid, "caster": caster})
	# 卡牌归处属于「所有者」（确认者），不是临时控制者。
	var owner := confirm_side
	if sim._spell_owner_override.has(orig_cid):
		owner = int(sim._spell_owner_override[orig_cid])
		sim._spell_owner_override.erase(orig_cid)
	# 原法术的归处：默认废牌堆；遗弃改为返回其所属手牌。
	# 官方 FAQ VEN 19：以 [流转] 费用打出的法术，若不是因执行自身指示而离开
	# 结算链（被无效化 / 被遗弃 / 被弹回），都改为放逐——优先于「返回手牌」。
	if sim.eff_of(orig_cid).get("flow", false):
		if was_trashed:
			var af := (sim.ps[owner]["trash"] as Array).rfind(orig_cid)
			if af >= 0:
				(sim.ps[owner]["trash"] as Array).remove_at(af)
		sim.to_banish(owner, orig_cid, "以 [流转] 打出后非自身指示离开结算链")
	elif spec.get("return_to_hand", false):
		if was_trashed:
			var at := (sim.ps[owner]["trash"] as Array).rfind(orig_cid)
			if at >= 0:
				(sim.ps[owner]["trash"] as Array).remove_at(at)
		(sim.ps[owner]["hand"] as Array).append(orig_cid)
		sim.log_line("  「%s」被无效化并返回 %s 的手牌（不进入废牌堆）" % [
			sim.card_name(orig_cid), sim.side_name(owner)], "good")
	elif not was_trashed:
		sim._trash_add(owner, orig_cid)
	# 夜阑谣：原施法者本回合不能再打出法术。
	if bool(spec.get("ban_caster_spells", false)):
		sim.spell_ban[owner] = true
		sim.log_line("  %s 本回合无法再打出法术" % sim.side_name(owner), "bad")
	# 遗弃：[洞察1]
	if int(spec.get("insight", 0)) > 0:
		sim.predict(s, int(spec["insight"]), ccid)
	# 法术已被打出（虽然被无效化），计入本回合出牌次数（仅 play_spell 路径有该计数）。
	if String(orig.get("via", "")) == "play_spell":
		sim._note_card_played(owner, orig_cid)
		sim._trigger_second_card_play(owner)
	# 劳伦特心眼刀：反制后选择一名友方单位，获得等同原法术法力的 [S]。
	# 人类手选；AI 优先交战中 / 活跃、能准备战斗的单位。
	if bool(spec.get("buff_responder_unit_by_energy", false)):
		var bm := int(orig.get("energy", 0))
		if bm > 0:
			var hg_uids: Array = []
			for tu in sim.units:
				if int((tu as Dictionary)["side"]) == s:
					hg_uids.append(int((tu as Dictionary)["uid"]))
			if hg_uids.is_empty():
				sim.log_line("  心眼刀：没有友方单位可指定 → +[S] 落空", "sys")
			elif sim._human_controls(s) or sim._policy_controls(s):
				sim.pending_target = {"side": s, "kind": "heart_guard_ally",
					"cid": ccid, "n": bm, "spell": true, "options": hg_uids}
				sim.log_line("  心眼刀：选择一名友方单位，本回合获得 +%d[S]" % bm, "sys")
			else:
				var hu: Dictionary = sim._ai_heart_guard_pick(s)
				if not hu.is_empty():
					hu["buff_s"] = int(hu.get("buff_s", 0)) + bm
					sim.log_line("  心眼刀：「%s」获得 +%d[S]（现 %d）" % [
						sim.card_name(String(hu["cid"])), bm, sim._eff_might(hu)], "good")
	# AI 用「遗弃」反制时，[洞察] 由 AI 自动完成，避免遗留 pending_peek 卡住人类行动。
	if sim._ai_side_of(s) and not sim.pending_peek.is_empty():
		sim._auto_resolve_pending()


static func resolve_duel_after_both_passed(sim: Variant) -> void:
	sim._hang_debug("resolve_duel_after_both_passed")
	var pd_c: Dictionary = sim.pending_combat_showdown
	var bf_c := int(pd_c["bf"])
	var atk_pd := int(pd_c["atk"])
	var before_c := int(pd_c.get("control_before", int(sim.control[bf_c])))
	var noncombat_c := bool(pd_c.get("noncombat", false))
	sim.pending_combat_showdown = {}
	sim._combat_duel_asked_defender = false
	sim._duel_open_passed = {}
	sim._end_duel()
	# 190.3.b：对决开始后争夺状态保持到控制权确立/重新确立 —— 对决收尾时清除。
	if bf_c >= 0 and bf_c < sim._bf_contested_by.size():
		sim._bf_contested_by[bf_c] = -1
	var score_side := atk_pd
	if noncombat_c:
		# 348.2：非战斗法术对决结束 → 由唯一留存的一方确立控制；
		# 本回合尚未在该战场得分则算征服（348.2.a.1）。
		sim.log_line("  非战斗法术对决结束 → 确立控制 / 征服结算", "sys")
		sim.recompute_control()
		if not sim.units_in_bf(1 - atk_pd, bf_c).is_empty() \
				and not sim.units_in_bf(atk_pd, bf_c).is_empty():
			# 316.8.b.1.a：对决期间敌方单位进入 → 本场对决转为战斗
			sim.log_line("  对决期间敌方单位进入 → 转为战斗结算（316.8.b.1.a）", "sys")
			sim.showdown(bf_c, atk_pd, true)
			# 开战触发又上链 → 等它收尾再计分。
			if not sim._resume_showdown.is_empty():
				return
			# 伤害分配待玩家确认：控制权/分数由 _finish_showdown 收尾时补记。
			if sim._defer_conquer_to_damage(before_c, -2):
				return
			sim.recompute_control()
		# 确立控制的不一定是进入方（例如进入方单位在对决中被摧毁）
		score_side = int(sim.control[bf_c])
	else:
		sim.log_line("  法术对决结束 → 开始战斗结算", "sys")
		sim.showdown(bf_c, atk_pd, true)
		# 对决把 showdown 推迟到了这里：战斗赢下的征服分要在此补记，
		# 否则「守方全灭 → 你控制战场」只改控制权、不加分（维护者反馈 T3 漏征服）。
		# 计分方取「战斗后的实际控制方」而不是固定攻方：防守方被打进来后守住并
		# 拿下未控制战场，同样算征服（FAQ：防守突袭也能触发征服）。
		# 交互式伤害分配同样会再推迟一层 → 交给 confirm_damage_assign 补记。
		if not sim._resume_showdown.is_empty():
			return
		if sim._defer_conquer_to_damage(before_c, -2):
			return
		sim.recompute_control()
		score_side = int(sim.control[bf_c])
	if score_side >= 0 and int(sim.control[bf_c]) == score_side \
			and before_c != score_side:
		sim.try_score(score_side, bf_c, "conquer")
	elif score_side >= 0 and int(sim.control[bf_c]) == score_side \
			and before_c == score_side:
		sim.log_line("  （该战场本就是你控制的：不再计征服分）", "sys")
	# 双方都还有单位 / 无主：控制权未变，不计分。



static func start_combat_duel(sim: Variant, bf: int, atk: int) -> void:
	sim.pending_combat_showdown = {"bf": bf, "atk": atk,
		"control_before": int(sim.control[bf])}   # 征服分判定用：对决开始前该战场的归属
	sim._combat_duel_asked_defender = false
	sim._duel_open_passed = {}
	sim.duel_active = true
	sim.focus_side = atk
	sim.priority_side = atk
	sim.pass_count = 0
	sim.spell_chain.clear()
	sim.log_line("⚔ 战斗开始 → 法术对决：先问进攻方 %s 是否打出法术" % sim.side_name(atk), "sys")
	# 「对决在此处开始」触发（黛安娜）：双方在该战场的黛安娜先上链，
	# 链结算完再进入开环询问（否则触发会漏掉）。
	var tci: Array = sim._duel_start_trigger_items()
	if not tci.is_empty() and sim._use_trigger_chain() \
			and not sim._chain_busy and sim.pending_counter.is_empty():
		sim._duel_open_resume = {"atk": atk, "noncombat": false}
		sim._place_trigger_items(tci)
		return
	sim._ask_combat_duel(atk, "进攻方")


static func ask_combat_duel(sim: Variant, s: int, who: String) -> void:
	sim._hang_debug("ask_combat_duel")
	# 被问的一方必须持有优先行动权：cycle_react 会校验 s == priority_side，
	# 否则防守方在 duel_open 窗口里点 [反应] 牌会被判非法（维护者实测：想加战力打不出）。
	sim.grant_priority(s)
	sim.pass_count = 0
	var opts: Array = sim._duel_open_options(s)
	var atk := int(sim.pending_combat_showdown.get("atk", -1))
	if s == 1 - atk:
		sim._combat_duel_asked_defender = true
	sim.log_line("  法术对决：问 %s %s 是否打出 [迅捷]/[反应]（%d 张可用）" % [
		who, sim.side_name(s), opts.size()], "sys")
	sim._open_cycle_window(s, opts, "duel_open")
	if sim.mode == "AI" and (sim._ai_side_of(s) or not sim.ui_reactions):
		# 非战斗对决没有战斗结果可争，AI 直接让过（避免按战斗估值乱打法术）。
		if bool(sim.pending_combat_showdown.get("noncombat", false)):
			sim.log_line("  AI %s 让过（非战斗法术对决）" % sim.side_name(s), "sys")
			sim.decline_counter(s)
			return
		# 联赛档 PIMC：先用同一套 pending 钩子（PIMC → PPO）处理对决开环，
		# 与离线评估口径一致；专家=pre-PIMC 纯 PPO，仍走启发式 _ai_pick_duel_spell。
		if String(sim.ai_strength_for(s)) == "league" and sim._pimc_league_on() \
				and sim._bc_pending_hook(sim, s):
			return
		# 战斗前的法术对决：AI 也要会用 [迅捷]/[反应] 改变战力对比。
		var pick: int = sim._ai_pick_duel_spell(s, opts)
		var seq_before: int = sim._chain_seq
		if pick >= 0 and sim.cycle_react(s, pick):
			# [反应] 预选目标：AI 当场选完，别把 prechain 待决留给人手。
			# 命中带 [法盾] 的目标时会再挂一层「是否支付 [A]」待决——同样当场
			# 决定（能付则付），否则下面会把「还没选完」误判成响应失败、先把
			# 对决结束掉（2026-11-25 战报：「敲」诈 打薇古丝 → 双方单位同场不战斗）。
			for _pc in range(4):
				if sim.pending_target.is_empty() \
						or int(sim.pending_target.get("side", -1)) != s \
						or not bool(sim.pending_target.get("prechain", false)):
					break
				sim.auto_resolve_target(s)
			# 预选被取消（付不起敌方 [法盾] / 目标已非法）→ 本次响应不成立。
			# 响应窗还停在 AI 头上，必须补一次让过，否则整局卡死在
			# 「等待 AI 响应」（2026-11-21 战报：「敲」诈 打带法盾的内瑟斯）。
			if sim._chain_seq == seq_before and sim.pending_target.is_empty() \
					and int(sim.pending_counter.get("actor", -1)) == s:
				sim.decline_counter(s)
				return
			return
		# 手牌没有可打的响应 → [待命] 翻牌也是合法响应（费用 [0]）。
		# 策略侧开窗交给策略（_response_choice_options 会列出 ambush_flip）；
		# 启发式侧直接按估值翻（走开这类眩晕 trick 能救下守军）。
		if sim._policy_controls(s):
			if sim._ai_ambush_flip_best(s) >= 0:
				return
		elif sim._ai_ambush_flip_now(s):
			return
		sim.decline_counter(s)


static func chain_finish(sim: Variant, s: int) -> void:
	# 结算归属按链发起者算（最后一步可能是对手代选）。
	s = int(sim.pick_chain.get("owner", s))
	var cf_ch: Array = (sim.pick_chain.get("choices", []) as Array).duplicate()
	var cf_cid: String = String(sim.pick_chain.get("cid", ""))
	var cf_then: String = String(sim.pick_chain.get("then", ""))
	var cf_spec: Dictionary = sim.pick_chain.get("spec", {})
	var cf_ea: bool = bool(sim.pick_chain.get("echo_again", false))
	sim.pick_chain = {}
	sim.pending_target = {}
	if cf_then == "open_action":
		# 公开行动：消耗所选友方各 1 个 [增益] → 让它们变为活跃；然后所有友方获得 [增益]。
		var oa_ids: Array = []
		if not cf_ch.is_empty() and typeof(cf_ch[0]) == TYPE_ARRAY:
			oa_ids = cf_ch[0] as Array
		var oa_ready := 0
		for oa_id in oa_ids:
			var oa_u: Dictionary = sim.unit_by_id(int(oa_id))
			if oa_u.is_empty() or int(oa_u["side"]) != s:
				continue
			if int(oa_u.get("gain", 0)) <= 0:
				continue
			oa_u["gain"] = int(oa_u["gain"]) - 1
			if bool(oa_u.get("exhausted", false)):
				oa_u["exhausted"] = false
				sim._on_unit_ready(oa_u)
			oa_ready += 1
		var oa_gain := 0
		for oa_u2 in sim.units:
			if int(oa_u2["side"]) != s or int(oa_u2.get("gain", 0)) > 0:
				continue
			sim._grant_gain(oa_u2)
			oa_gain += 1
		sim.log_line("%s「%s」：消耗 %d 名友方的 [增益] 让其活跃；%d 名友方获得 [增益]" % [
			sim.side_name(s), sim.card_name(cf_cid), oa_ready, oa_gain], "good")
	elif cf_then == "skyfall":
		# 天声震落：对所选战场所有敌方造成所选基地单位战力的伤害，然后将其移动到该战场。
		var sf_u: Dictionary = sim.unit_by_id(int(cf_ch[0]))
		var sf_bf := int(cf_ch[1])
		if sf_u.is_empty():
			sim.log_line("「%s」：所选友方已离场 → 空放" % sim.card_name(cf_cid), "sys")
		else:
			var sf_m: int = sim._eff_might(sf_u)
			var sf_hit := 0
			for sf_e in sim.units.duplicate():
				if int(sf_e["side"]) == s or sim.bf_of(int(sf_e["col"]),
						int(sf_e["row"])) != sf_bf:
					continue
				sim._rad_hit(sf_e, sf_m, cf_cid)
				sf_hit += 1
			var sf_before := int(sim.control[sf_bf])
			if sim._effect_move_to(sf_u, "bf%d" % sf_bf):
				sim._chain_move_entries.append({"bf": sf_bf, "side": s, "before": sf_before})
			else:
				sim.recompute_control()
			sim.log_line("%s「%s」：对 %s 的 %d 名敌方各造成 %d 点伤害，然后将「%s」移入该战场" % [
				sim.side_name(s), sim.card_name(cf_cid), sim.bf_label(sf_bf), sf_hit, sf_m,
				sim.card_name(String(sf_u["cid"]))], "bad")
	elif cf_then == "gale_slash":
		# 狂风绝息斩：让所选友方变为活跃，并对所选敌方造成等同其战力的伤害。
		var gl_a: Dictionary = sim.unit_by_id(int(cf_ch[0]))
		var gl_e: Dictionary = sim.unit_by_id(int(cf_ch[1]))
		if gl_a.is_empty() or gl_e.is_empty():
			sim.log_line("「%s」：所选单位已离场 → 空放" % sim.card_name(cf_cid), "sys")
		else:
			if bool(gl_a.get("exhausted", false)):
				gl_a["exhausted"] = false
				sim._on_unit_ready(gl_a)
			var gl_m: int = sim._eff_might(gl_a)
			sim._rad_hit(gl_e, gl_m, cf_cid)
			sim.log_line("%s「%s」：「%s」变为活跃 → 对「%s」造成 %d 点伤害" % [
				sim.side_name(s), sim.card_name(cf_cid), sim.card_name(String(gl_a["cid"])),
				sim.card_name(String(gl_e["cid"])), gl_m], "bad")
	elif cf_then == "siphon_energy":
		# 虹吸能量：所选战场友方 [S]+1；敌方 [S]-1（不低于 1）。
		var sy_bf := int(cf_ch[0])
		var sy_up := 0
		var sy_dn := 0
		for sy_u in sim.units:
			if sim.bf_of(int(sy_u["col"]), int(sy_u["row"])) != sy_bf:
				continue
			if int(sy_u["side"]) == s:
				sy_u["buff_s"] = int(sy_u.get("buff_s", 0)) + 1
				sy_up += 1
			else:
				sy_u["buff_s"] = int(sy_u.get("buff_s", 0)) - 1
				if int(sim._base_card_might(sy_u)) + int(sy_u.get("buff_s", 0)) < 1:
					sy_u["buff_s"] = 1 - int(sim._base_card_might(sy_u))
				sy_dn += 1
		sim.log_line("%s「%s」：%s 的 %d 名友方 [S]+1，%d 名敌方 [S]-1" % [
			sim.side_name(s), sim.card_name(cf_cid), sim.bf_label(sy_bf), sy_up, sy_dn], "good")
	elif cf_then == "redeploy_base":
		# 传送门大营救：放逐所选友方，然后由其拥有者无视费用打出到其基地。
		var rb_u: Dictionary = sim.unit_by_id(int(cf_ch[0]))
		if rb_u.is_empty():
			sim.log_line("「%s」：所选单位已离场 → 空放" % sim.card_name(cf_cid), "sys")
		else:
			var rb_side := int(rb_u["side"])
			var rb_cid := String(rb_u.get("cid", ""))
			if rb_cid != "":
				sim.to_banish(rb_side, rb_cid, "传送门大营救放逐")
				var rb_b: Array = sim.banished[rb_side]
				var rb_at := rb_b.rfind(rb_cid)
				if rb_at >= 0:
					rb_b.remove_at(rb_at)
			sim.detach_gear_of(int(rb_u["uid"]))
			sim.units.erase(rb_u)
			if rb_cid == "":
				sim.recompute_control()
				sim.log_line("「%s」：指示物无法重新打出 → 离场" % sim.card_name(cf_cid), "sys")
			else:
				var rb_card: Dictionary = sim.cards.get(rb_cid, {})
				var rb_new := {
					"uid": sim.uid_seq, "cid": rb_cid, "side": rb_side,
					"col": sim._first_deploy_col(rb_side), "row": sim.DEPLOY[rb_side],
					"exhausted": true, "damage": 0, "buff_s": 0, "move_count": 0,
					"immune": false, "card": rb_card, "empowered": 0
				}
				sim.uid_seq += 1
				sim.units.append(rb_new)
				sim.place_unit(rb_new, sim.LOC_BASE)
				sim.recompute_control()
				sim.log_line("%s「%s」：放逐「%s」，然后由拥有者无视费用打出到其基地" % [
					sim.side_name(s), sim.card_name(cf_cid), sim.card_name(rb_cid)], "good")
				sim.apply_on_play(rb_side, rb_card, int(rb_new["uid"]))
	elif cf_then == "blast_bf":
		# 对所选战场上的所有敌方单位各造成 N 点伤害。
		var bl_bf := int(cf_ch[0])
		var bl_n := int(cf_spec.get("n", 3))
		var bl_hit := 0
		for bl_u in sim.units.duplicate():
			if int(bl_u["side"]) == s:
				continue
			if sim.bf_of(int(bl_u["col"]), int(bl_u["row"])) != bl_bf:
				continue
			sim._rad_hit(bl_u, bl_n, cf_cid)
			bl_hit += 1
		sim.log_line("%s「%s」：对 %s 的 %d 名敌方各造成 %d 点伤害" % [
			sim.side_name(s), sim.card_name(cf_cid), sim.bf_label(bl_bf), bl_hit, bl_n], "bad")
	elif cf_then == "back_to_back":
		# 背靠背：所选两名友方各本回合 [S]+2。
		var b2b_n := 0
		for b2b_id in cf_ch:
			var b2b_u: Dictionary = sim.unit_by_id(int(b2b_id))
			if b2b_u.is_empty() or int(b2b_u["side"]) != s:
				continue
			b2b_u["buff_s"] = int(b2b_u.get("buff_s", 0)) + 2
			b2b_n += 1
		sim.log_line("%s「%s」：%d 名友方本回合 [S]+2" % [
			sim.side_name(s), sim.card_name(cf_cid), b2b_n], "good")
	elif cf_then == "combo_strike":
		# 组合拳：友方获得 [增益]，敌方被 [眩晕]。
		var cs_ally: Dictionary = sim.unit_by_id(int(cf_ch[0]))
		var cs_foe: Dictionary = sim.unit_by_id(int(cf_ch[1]))
		if not cs_ally.is_empty():
			sim._grant_gain(cs_ally)
			sim.log_line("  「组合拳」：「%s」获得 [增益]" % [
				sim.card_name(String(cs_ally["cid"]))], "good")
		if not cs_foe.is_empty():
			cs_foe["stunned"] = true
			sim.log_line("  「组合拳」：「%s」被 [眩晕]（本回合无法造成战斗伤害）" % [
				sim.card_name(String(cs_foe["cid"]))], "bad")
	elif cf_then == "listen_fate":
		# 聆听天意：所选单位本回合 [坚守2]，然后 [洞察1]。
		var lf_u: Dictionary = sim.unit_by_id(int(cf_ch[0]))
		if not lf_u.is_empty():
			lf_u["defender_s"] = int(lf_u.get("defender_s", 0)) + 2
			sim.log_line("  「聆听天意」：「%s」本回合获得 [坚守2]" % [
				sim.card_name(String(lf_u["cid"]))], "good")
		sim.predict(s, 1, cf_cid)
		if sim._ai_decides(s) and not sim.pending_peek.is_empty():
			sim._auto_resolve_pending()
	elif cf_then == "decree_destroy":
		# 国王诏令：每名其他玩家所选的一名单位 → 摧毁。
		var dd_u: Dictionary = sim.unit_by_id(int(cf_ch[0]))
		if dd_u.is_empty():
			sim.log_line("「%s」：所选单位已离场 → 空放" % sim.card_name(cf_cid), "sys")
		else:
			sim.log_line("%s「%s」：摧毁%s选择的「%s」" % [
				sim.side_name(s), sim.card_name(cf_cid), sim.side_name(int(dd_u["side"])),
				sim.card_name(String(dd_u["cid"]))], "bad")
			sim.kill_unit(dd_u)
	elif cf_then == "polymorph_stats":
		# 聚合变异：把所选友方的战力提升至与另一名所选友方相同。
		var ps_u: Dictionary = sim.unit_by_id(int(cf_ch[0]))
		var ps_ref: Dictionary = sim.unit_by_id(int(cf_ch[1]))
		if ps_u.is_empty() or ps_ref.is_empty():
			sim.log_line("「%s」：所选单位已离场 → 空放" % sim.card_name(cf_cid), "sys")
		else:
			var ps_now: int = sim._eff_might(ps_u)
			var ps_want: int = sim._eff_might(ps_ref)
			if ps_want > ps_now:
				ps_u["buff_s"] = int(ps_u.get("buff_s", 0)) + (ps_want - ps_now)
				sim.log_line("%s「%s」：「%s」战力 %d → %d（与「%s」相同）" % [
					sim.side_name(s), sim.card_name(cf_cid), sim.card_name(String(ps_u["cid"])),
					ps_now, sim._eff_might(ps_u), sim.card_name(String(ps_ref["cid"]))], "good")
			else:
				sim.log_line("  「%s」：参照战力 %d 不高于当前 %d → 不提升" % [
					sim.card_name(cf_cid), ps_want, ps_now], "sys")
	elif cf_then == "foxfire":
		# 妖异狐火：摧毁所选战场上所选单位（合计战力 ≤4）。
		var ff_ids: Array = []
		if cf_ch.size() > 1 and typeof(cf_ch[1]) == TYPE_ARRAY:
			ff_ids = cf_ch[1] as Array
		var ff_killed := 0
		for ff_id in ff_ids:
			var ff_u: Dictionary = sim.unit_by_id(int(ff_id))
			if ff_u.is_empty():
				continue
			sim.kill_unit(ff_u)
			ff_killed += 1
		sim.log_line("%s「%s」：摧毁 %d 名所选单位" % [
			sim.side_name(s), sim.card_name(cf_cid), ff_killed], "bad")
	elif cf_then == "confront":
		# 对峙：所选战场上战力低于所选友方的敌方单位移回基地，获得 1 经验
		var co_ref: Dictionary = sim.unit_by_id(int(cf_ch[0]))
		if co_ref.is_empty():
			sim.log_line("「%s」：参照单位已离场 → 空放" % sim.card_name(cf_cid), "sys")
		else:
			var co_m: int = sim._eff_might(co_ref)
			var co_bf: int = int(cf_ch[1])
			var co_n: int = 0
			for co_u in sim.units.duplicate():
				if int(co_u["side"]) == s:
					continue
				if sim.bf_of(int(co_u["col"]), int(co_u["row"])) != co_bf:
					continue
				if sim._eff_might(co_u) >= co_m:
					continue
				sim._move_unit_to_base(co_u)
				co_n += 1
			sim.gain_xp(s, int(cf_spec.get("xp", 1)))
			sim.log_line("%s「%s」：参照「%s」%d[S] → 「%s」%d 名较弱敌方移回基地，获得 %d 经验" % [
				sim.side_name(s), sim.card_name(cf_cid), sim.card_name(String(co_ref["cid"])),
				co_m, sim.bf_label(co_bf), co_n, int(cf_spec.get("xp", 1))], "good")
	elif cf_then == "battle_order":
		# 战斗号令：己方单位 → 己控战场；对手再把一名单位移到同一战场
		# （2 人局对手唯一，原型由玩家代选其单位，避免 AI 决策不可见）
		var bo_bf: int = int(cf_ch[1])
		var bo_before := int(sim.control[bo_bf])
		var bo_moved := 0
		var bo_a: Dictionary = sim.unit_by_id(int(cf_ch[0]))
		if not bo_a.is_empty():
			if sim._effect_move_to(bo_a, "bf%d" % bo_bf):
				bo_moved += 1
			sim.log_line("  友方「%s」移动到「%s」" % [
				sim.card_name(String(bo_a["cid"])), sim.bf_label(bo_bf)], "good")
		var bo_f: Dictionary = sim.unit_by_id(int(cf_ch[2]))
		if not bo_f.is_empty():
			if sim._effect_move_to(bo_f, "bf%d" % bo_bf):
				bo_moved += 1
			sim.log_line("  对手「%s」跟进移动到「%s」" % [
				sim.card_name(String(bo_f["cid"])), sim.bf_label(bo_bf)], "bad")
		if bo_moved > 0:
			sim._chain_move_entries.append({"bf": bo_bf, "side": s,
				"before": bo_before})
		else:
			sim.recompute_control()
		sim.log_line("%s「%s」：双方单位依次进入「%s」" % [
			sim.side_name(s), sim.card_name(cf_cid), sim.bf_label(bo_bf)], "good")
	elif cf_then == "void_rush":
		# 虚空来袭：两次互相独立的移动（友方 → 所选位置；敌方 → 所选位置）。
		# 官方 FAQ：可以把该处敌方单位移回它自己的基地——这样友方单独留在
		# 未受控制的战场，非战斗法术对决双方让过后才确立控制并计征服分。
		var vr_ids: Array = [int(cf_ch[0]), int(cf_ch[2])]
		var vr_locs: Array = [String(cf_ch[1]), String(cf_ch[3])]
		var vr_moved: int = 0
		var vr_entries: Dictionary = {}   # bf → {bf, side, before}
		for vr_i in range(2):
			var vr_u: Dictionary = sim.unit_by_id(int(vr_ids[vr_i]))
			var vr_loc: String = String(vr_locs[vr_i])
			if vr_u.is_empty() or vr_loc == "":
				continue
			var vr_to_bf: int = sim.loc_bf(vr_loc)
			# 进入结算的「之前归属」必须在移动前取（移动本身不改 control）。
			if vr_to_bf >= 0 and not vr_entries.has(vr_to_bf):
				vr_entries[vr_to_bf] = {"bf": vr_to_bf,
					"side": int(vr_u["side"]),
					"before": int(sim.control[vr_to_bf])}
			if sim._effect_move_to(vr_u, vr_loc):
				vr_moved += 1
				sim.log_line("  移动「%s」到「%s」" % [
					sim.card_name(String(vr_u["cid"])), sim.loc_label(vr_loc)], "sys")
		# 卡面：两者都移动到同一处「不受你控制的战场」→ 你视为进攻方
		# （323.8 的最后进入者是敌方单位，这里按卡面覆盖本场的进攻方）。
		var vr_ab: int = sim.loc_bf(String(vr_locs[0]))
		if vr_ab >= 0 and sim.loc_bf(String(vr_locs[1])) == vr_ab \
				and int((vr_entries.get(vr_ab, {}) as Dictionary).get("before", s)) != s:
			if vr_ab < sim._bf_last_entrant.size():
				sim._bf_last_entrant[vr_ab] = s
			if vr_ab < sim._bf_contested_by.size():
				sim._bf_contested_by[vr_ab] = s
			for vr_id2 in vr_ids:
				var vr_u2: Dictionary = sim.unit_by_id(int(vr_id2))
				if not vr_u2.is_empty():
					vr_u2["attacking"] = true
			sim.log_line("  两次移动都落在不受你控制的「%s」→ 你视为进攻方" % [
				sim.bf_label(vr_ab)], "good")
		# 进入结算延后到链收尾（_flush_chain_move_entries）：空战场 → 非战斗
		# 法术对决；有敌方单位 → 323.8 扫描开战。
		for vr_e in vr_entries.values():
			sim._chain_move_entries.append(vr_e)
		if vr_entries.is_empty():
			# 两次都是「离开战场 → 基地」：没有进入结算，但控制权同样要刷新。
			sim.recompute_control()
		sim.log_line("%s「%s」：%d 名单位依次移动完成" % [
			sim.side_name(s), sim.card_name(cf_cid), vr_moved], "good")
	elif cf_then == "landmark":
		# 被遗忘的路标 [T]：A 变为休眠，B 移动到 A 的所在位置
		var lm_a: Dictionary = sim.unit_by_id(int(cf_ch[0]))
		var lm_b: Dictionary = sim.unit_by_id(int(cf_ch[1]))
		if lm_a.is_empty() or lm_b.is_empty():
			sim.log_line("「%s」：所选单位已离场 → 移动跳过" % sim.card_name(cf_cid), "sys")
		else:
			lm_a["exhausted"] = true
			var lm_to: String = sim.loc_of(lm_a)
			var lm_bf: int = sim.loc_bf(lm_to)
			var lm_before := int(sim.control[lm_bf]) if lm_bf >= 0 else -1
			if sim._effect_move_to(lm_b, lm_to):
				if lm_bf >= 0:
					sim._chain_move_entries.append({"bf": lm_bf,
						"side": int(lm_b["side"]), "before": lm_before})
			else:
				sim.recompute_control()
			sim.log_line("%s「%s」：「%s」变为休眠，「%s」移动到它的位置 (%d,%d)" % [
				sim.side_name(s), sim.card_name(cf_cid), sim.card_name(String(lm_a["cid"])),
				sim.card_name(String(lm_b["cid"])), int(lm_a["col"]), int(lm_a["row"])], "good")
	elif cf_then == "spike":
		# 透骨尖钉：对手把所选手牌单位免费打出到所选战场并 [眩晕]
		var sk_bf: int = int(cf_ch[0])
		var sk_cid: String = String(cf_ch[1])
		var sk_hand: Array = sim.ps[1 - s]["hand"]
		if not sk_hand.has(sk_cid):
			sim.log_line("「%s」：所选卡牌已不在对手手牌 → 空放" % sim.card_name(cf_cid), "sys")
		else:
			sk_hand.erase(sk_cid)
			var sk_uid: int = sim.uid_seq
			sim.uid_seq += 1
			sim.units.append({
				"uid": sk_uid, "cid": sk_cid, "side": 1 - s,
				"col": sim._first_bf_col(sk_bf), "row": sim.BF_ROW,
				"exhausted": true, "damage": 0, "buff_s": 0, "move_count": 0,
				"immune": false, "card": sim.cards.get(sk_cid, {}), "empowered": 0,
				"stunned": true
			})
			sim.recompute_control()
			sim.log_line("%s「%s」：对手把「%s」免费打出到「%s」并 [眩晕]" % [
				sim.side_name(s), sim.card_name(cf_cid), sim.card_name(sk_cid), sim.bf_label(sk_bf)], "good")
	elif cf_then == "mirror_phantom":
		# 镜中幻影：两名位置不同的友方互换（至少一个拥有 [瞬息]），抽 1 张
		var mp_a: Dictionary = sim.unit_by_id(int(cf_ch[0]))
		var mp_b: Dictionary = sim.unit_by_id(int(cf_ch[1]))
		var mp_ok: bool = not mp_a.is_empty() and not mp_b.is_empty()
		if mp_ok and sim.loc_of(mp_a) == sim.loc_of(mp_b):
			mp_ok = false
		if mp_ok:
			var mp_fa: bool = bool(mp_a.get("fleeting", false)) \
				or bool((mp_a.get("card", {}) as Dictionary).get("fleeting", false))
			var mp_fb: bool = bool(mp_b.get("fleeting", false)) \
				or bool((mp_b.get("card", {}) as Dictionary).get("fleeting", false))
			if not mp_fa and not mp_fb:
				sim.log_line("  两名单位都没有 [瞬息] → 不互换位置", "sys")
				mp_ok = false
		if mp_ok:
			var mp_ba: int = sim.loc_bf(sim.loc_of(mp_a))
			var mp_bb: int = sim.loc_bf(sim.loc_of(mp_b))
			var mp_bar := int(sim.control[mp_ba]) if mp_ba >= 0 else -1
			var mp_bbr := int(sim.control[mp_bb]) if mp_bb >= 0 else -1
			if sim._effect_swap(mp_a, mp_b):
				# 互换后：mp_a 进入 mp_b 原来的位置，mp_b 进入 mp_a 原来的位置。
				if mp_bb >= 0:
					sim._chain_move_entries.append({"bf": mp_bb,
						"side": int(mp_a["side"]), "before": mp_bbr})
				if mp_ba >= 0:
					sim._chain_move_entries.append({"bf": mp_ba,
						"side": int(mp_b["side"]), "before": mp_bar})
			sim.log_line("%s「%s」：「%s」与「%s」互换位置" % [
				sim.side_name(s), sim.card_name(cf_cid), sim.card_name(String(mp_a["cid"])),
				sim.card_name(String(mp_b["cid"]))], "good")
		sim.draw_cards(s, 1)
	elif cf_then == "tentacle":
		# 顽皮触手：同一控制者、合计战力 ≤cap 的任意数量敌方聚到所选位置
		var te_uids: Array = cf_ch[0] as Array
		var te_bf: int = int(cf_ch[1])
		var te_cap: int = int(cf_spec.get("max_total", 8))
		var te_owner: int = -1
		var te_total: int = 0
		var te_ok: bool = true
		for te_id in te_uids:
			var te_u: Dictionary = sim.unit_by_id(int(te_id))
			if te_u.is_empty():
				continue
			if te_owner < 0:
				te_owner = int(te_u["side"])
			elif int(te_u["side"]) != te_owner:
				te_ok = false
			te_total += sim._eff_might(te_u)
		if not te_ok or te_total > te_cap:
			sim.log_line("「%s」：所选单位控制者不同或合计 %d[S] > %d[S] → 不移动" % [
				sim.card_name(cf_cid), te_total, te_cap], "sys")
		else:
			var te_n: int = 0
			var te_before := int(sim.control[te_bf])
			for te_id2 in te_uids:
				var te_u2: Dictionary = sim.unit_by_id(int(te_id2))
				if te_u2.is_empty():
					continue
				if sim._effect_move_to(te_u2, "bf%d" % te_bf):
					te_n += 1
			if te_n > 0 and te_owner >= 0:
				sim._chain_move_entries.append({"bf": te_bf, "side": te_owner,
					"before": te_before})
			else:
				sim.recompute_control()
			sim.log_line("%s「%s」：%d 名敌方单位（合计 %d[S] ≤ %d）聚到「%s」" % [
				sim.side_name(s), sim.card_name(cf_cid), te_n, te_total, te_cap,
				sim.bf_label(te_bf)], "good")
	elif cf_then == "moon_fall":
		# 月之降临：可选把最多一名敌方拉到所选战场，该处敌方本回合 [S]-N
		var mf_bf: int = int(cf_ch[0])
		var mf_pull: int = int(cf_ch[1])
		var mf_moved := false
		if mf_pull >= 0:
			var mf_u: Dictionary = sim.unit_by_id(mf_pull)
			if not mf_u.is_empty():
				var mf_before := int(sim.control[mf_bf])
				if sim._effect_move_to(mf_u, "bf%d" % mf_bf):
					mf_moved = true
					sim._chain_move_entries.append({"bf": mf_bf,
						"side": int(mf_u["side"]), "before": mf_before})
				sim.log_line("  「%s」被拉入「%s」" % [
					sim.card_name(String(mf_u["cid"])), sim.bf_label(mf_bf)], "sys")
		var mf_dn: int = int(cf_spec.get("n", 2))
		# 梅尔 [已强化]（FAQ 21）：被选作目标的那名单位额外 -1；其他敌人仍 -2。
		# 月之降临唯一的目标就是被拉入的那名敌方单位（未拉入 = 无目标）。
		var mf_mel: int = sim._controller_debuff_extra(s)
		var mf_hit: int = 0
		for mf_e in sim.units:
			if int(mf_e["side"]) == s or sim.loc_bf(sim.loc_of(mf_e)) != mf_bf:
				continue
			var mf_this := mf_dn
			if mf_pull >= 0 and int(mf_e["uid"]) == mf_pull:
				mf_this += mf_mel
			mf_e["buff_s"] = int(mf_e.get("buff_s", 0)) - mf_this
			mf_hit += 1
		if not mf_moved:
			sim.recompute_control()
		sim.log_line("%s「%s」：「%s」的 %d 名敌方单位本回合 [S]-%d" % [
			sim.side_name(s), sim.card_name(cf_cid), sim.bf_label(mf_bf), mf_hit, mf_dn], "good")
	elif cf_then == "rising_kick":
		# 升龙踢：移动一名敌方单位到所选战场；[等级6] 追加眩晕一名敌方单位
		var rk_u: Dictionary = sim.unit_by_id(int(cf_ch[0]))
		var rk_bf: int = int(cf_ch[1])
		var rk_moved := false
		if not rk_u.is_empty():
			var rk_before := int(sim.control[rk_bf])
			if sim._effect_move_to(rk_u, "bf%d" % rk_bf):
				rk_moved = true
				sim._chain_move_entries.append({"bf": rk_bf,
					"side": int(rk_u["side"]), "before": rk_before})
			sim.log_line("  「%s」被移动到「%s」" % [
				sim.card_name(String(rk_u["cid"])), sim.bf_label(rk_bf)], "good")
		var rk_lv: bool = int(sim.xp[s]) >= 6
		var rk_stun: int = int(cf_ch[2])
		if rk_lv and rk_stun >= 0:
			var rk_s: Dictionary = sim.unit_by_id(rk_stun)
			if not rk_s.is_empty():
				rk_s["stunned"] = true
				sim.log_line("  [等级6]「%s」被 [眩晕]（本回合无法造成战斗伤害）" % [
					sim.card_name(String(rk_s["cid"]))], "bad")
		elif rk_lv:
			sim.log_line("  [等级6] 已达成，但未指定要眩晕的单位", "sys")
		else:
			sim.log_line("  [等级6] 未达成（经验 %d < 6）→ 不追加 [眩晕]" % int(sim.xp[s]), "sys")
		if not rk_moved:
			sim.recompute_control()
		sim.log_line("%s「%s」：移动结算完成" % [sim.side_name(s), sim.card_name(cf_cid)], "good")
	elif cf_then == "banish_redeploy":
		# 狩猎律动：放逐一名友方，由其拥有者无视费用打到玩家所选战场
		# [精确] 放逐区真实建模（进 banished + 具名 pocket，触发放逐事件），
		#        因官方紧接着「由其拥有者打出」，该单位随即离开区域回到场上。
		var br_u: Dictionary = sim.unit_by_id(int(cf_ch[0]))
		var br_bf: int = int(cf_ch[1])
		if br_u.is_empty():
			sim.log_line("「%s」：所选单位已离场 → 空放" % sim.card_name(cf_cid), "sys")
		else:
			var br_cid := String(br_u.get("cid", ""))
			if br_cid != "":
				sim.exile_to_pocket(s, "redeploy", br_cid, "狩猎律动放逐后由拥有者立即重新打出")
				sim.take_from_pocket(s, "redeploy", br_cid)
			else:
				sim.log_line("  「%s」被放逐（指示物，无卡可入区）" % [
					String((br_u.get("card", {}) as Dictionary).get("name", "指示物"))], "sys")
			var br_label: String = sim.card_name(br_cid) if br_cid != "" else String(
				(br_u.get("card", {}) as Dictionary).get("name", "指示物"))
			sim.log_line("  「%s」由其拥有者无视费用打出到「%s」" % [
				br_label, sim.bf_label(br_bf)], "sys")
			sim.place_unit(br_u, "bf%d" % br_bf)
			br_u["move_count"] = int(br_u.get("move_count", 0)) + 1
			sim.recompute_control()
			sim.log_line("%s「%s」：放逐单位重新进入「%s」" % [
				sim.side_name(s), sim.card_name(cf_cid), sim.bf_label(br_bf)], "good")
	elif cf_then == "alpha_strike":
		# 阿尔法突袭：所选友方按自身战力，向玩家勾选的战场敌方分摊伤害
		# 分配量按「击杀所需」依次填充；选择范围由玩家真实指定。
		var ak_src: Dictionary = sim.unit_by_id(int(cf_ch[0]))
		var ak_targets: Array = cf_ch[1] as Array
		if ak_src.is_empty():
			sim.log_line("「%s」：来源单位已离场 → 空放" % sim.card_name(cf_cid), "sys")
		else:
			var ak_pool: int = sim._eff_might(ak_src)
			var ak_kills: int = 0
			for ak_id in ak_targets:
				if ak_pool <= 0:
					break
				var ak_u: Dictionary = sim.unit_by_id(int(ak_id))
				if ak_u.is_empty():
					continue
				var ak_need: int = maxi(1, sim._eff_might(ak_u) - int(ak_u.get("damage", 0)))
				var ak_give: int = mini(ak_pool, ak_need)
				ak_u["damage"] = int(ak_u.get("damage", 0)) + ak_give
				ak_pool -= ak_give
				sim.log_line("  「%s」分摊 %d 点伤害（累计 %d/%d）" % [
					sim.card_name(String(ak_u["cid"])), ak_give,
					int(ak_u["damage"]), sim._eff_might(ak_u)], "bad")
				if sim._lethal_or_replacement(ak_u):
					sim.kill_unit(ak_u)
					ak_kills += 1
			if ak_kills > 0:
				sim.gain_xp(s, ak_kills)
			sim.log_line("%s「%s」：「%s」%d[S] 向 %d 名指定敌方分摊，摧毁 %d 名 → 获得 %d 经验" % [
				sim.side_name(s), sim.card_name(cf_cid), sim.card_name(String(ak_src["cid"])),
				sim._eff_might(ak_src), ak_targets.size(), ak_kills, ak_kills], "good")
	elif cf_then == "bard_move_selected":
		# 巴德：把玩家勾选的基地单位移动到所选开放战场。
		var bm_ids: Array = cf_ch[0] as Array
		var bm_bf: int = int(cf_ch[1])
		var bm_n := 0
		var bm_before := int(sim.control[bm_bf])
		for bm_id in bm_ids:
			var bm_u: Dictionary = sim.unit_by_id(int(bm_id))
			if bm_u.is_empty() or int(bm_u["side"]) != s:
				continue
			if sim._effect_move_to(bm_u, "bf%d" % bm_bf):
				bm_n += 1
			bm_u["exhausted"] = true
		if bm_n > 0:
			sim._chain_move_entries.append({"bf": bm_bf, "side": s, "before": bm_before})
		else:
			sim.recompute_control()
		sim.log_line("%s「%s」：%d 名单位移动到开放的战场 %s" % [
			sim.side_name(s), sim.card_name(cf_cid), bm_n, sim.bf_label(bm_bf)], "good")
	elif cf_then == "zenith_blade":
		# 天顶之刃：眩晕所选敌方；若选了友方，则把它移动到该敌方所在战场。
		var zb_e: Dictionary = sim.unit_by_id(int(cf_ch[0]))
		var zb_a: Dictionary = sim.unit_by_id(int(cf_ch[1]))
		if zb_e.is_empty():
			sim.log_line("「%s」：所选敌方单位已离场 → 空放" % sim.card_name(cf_cid), "sys")
		else:
			var zb_bf: int = sim.bf_of(int(zb_e["col"]), int(zb_e["row"]))
			zb_e["stunned"] = true
			sim.legend_trigger("stun_enemy", s, {"uid": int(zb_e["uid"])})
			sim.log_line("%s「%s」：敌方「%s」被眩晕（本回合无法造成战斗伤害）" % [
				sim.side_name(s), sim.card_name(cf_cid), sim.card_name(String(zb_e["cid"]))], "bad")
			if not zb_a.is_empty() and zb_bf >= 0:
				var zb_before := int(sim.control[zb_bf])
				if sim._effect_move_to(zb_a, "bf%d" % zb_bf):
					sim._chain_move_entries.append({"bf": zb_bf,
						"side": int(zb_a["side"]), "before": zb_before})
				else:
					sim.recompute_control()
				sim.log_line("  友方「%s」移动到被眩晕敌方所在的 %s" % [
					sim.card_name(String(zb_a["cid"])), sim.bf_label(zb_bf)], "good")
	elif cf_then == "base_unit_to_bf_gain":
		# 叹为观止：给予你基地中的一名友方单位 [增益]，然后将其移动到所选战场。
		var sb_u: Dictionary = sim.unit_by_id(int(cf_ch[0]))
		var sb_bf: int = int(cf_ch[1])
		if sb_u.is_empty():
			sim.log_line("「%s」：所选友方已离场 → 空放" % sim.card_name(cf_cid), "sys")
		else:
			sim._grant_gain(sb_u)
			var sb_before := int(sim.control[sb_bf])
			var sb_moved: bool = sim._effect_move_to(sb_u, "bf%d" % sb_bf)
			sb_u["defending"] = false
			if sb_moved:
				sim._chain_move_entries.append({"bf": sb_bf, "side": s,
					"before": sb_before})
			else:
				sim.recompute_control()
			sim.log_line("%s「%s」：「%s」获得 [增益] 并移动到「%s」（当前 %d[S]）" % [
				sim.side_name(s), sim.card_name(cf_cid), sim.card_name(String(sb_u["cid"])),
				sim.bf_label(sb_bf), sim._eff_might(sb_u)], "good")
	elif cf_then == "swap_might_pair":
		# 换换乐：玩家选出的两名同战场单位互换本回合战力。
		var sw_a: Dictionary = sim.unit_by_id(int(cf_ch[0]))
		var sw_b: Dictionary = sim.unit_by_id(int(cf_ch[1]))
		sim._swap_might_between(s, sw_a, sw_b, cf_cid)
	elif cf_then == "stun_pair":
		# 强手裂颅：眩晕同一战场上的一名友方单位和一名敌方单位。
		var sp_a: Dictionary = sim.unit_by_id(int(cf_ch[0]))
		var sp_b: Dictionary = sim.unit_by_id(int(cf_ch[1]))
		if sp_a.is_empty() or sp_b.is_empty():
			sim.log_line("「%s」：所选单位已离场 → 眩晕空放" % sim.card_name(cf_cid), "sys")
		elif sim.bf_of(int(sp_a["col"]), int(sp_a["row"])) \
				!= sim.bf_of(int(sp_b["col"]), int(sp_b["row"])):
			sim.log_line("「%s」：所选单位不在同一战场 → 眩晕空放" % sim.card_name(cf_cid), "sys")
		else:
			sp_a["stunned"] = true
			sp_b["stunned"] = true
			sim.log_line("%s「%s」：眩晕「%s」与「%s」（同一战场 %s）" % [
				sim.side_name(s), sim.card_name(cf_cid), sim.card_name(String(sp_a["cid"])),
				sim.card_name(String(sp_b["cid"])),
				sim.bf_label(sim.bf_of(int(sp_a["col"]), int(sp_a["row"])))], "bad")
			sim.legend_trigger("stun_enemy", s, {"uid": int(sp_b["uid"])})
	else:
		sim.log_line("「%s」：未识别的挑选链结算 %s（忽略）" % [sim.card_name(cf_cid), cf_then], "sys")
	if (not sim.pending_spell.is_empty() and String(sim.pending_spell.get("cid", "")) == cf_cid) \
			or sim._trash_spell_recycle_cid == cf_cid:
		sim._finish_spell(s, cf_cid)
	if cf_ea:
		sim._schedule_echo_after_target(s, cf_cid)
	# 效果移动后的「进入战场」结算（316.8.b.1 / 344.2 / 348.2）：挑选链把
	# 单位推进未控制的空战场时，也要开非战斗法术对决、对决后才确立控制/计征服分
	#（以前只接普通移动，法术推动的单位会静悄悄占场）。
	if not sim._chain_move_entries.is_empty():
		sim._flush_chain_move_entries()
		# 单位离开战场同样会改变控制权；对决期间控制不变（190.4.b），等收尾再算。
		if not sim._battle_in_progress():
			sim.recompute_control()
	# 323.8：多步挑选链的效果可能把单位移进敌方战场 → 没有其他战斗时开战。
	# 只在完整交互模式（真实对局 / BC 自对弈）启用；无交互测试会手工构造
	# 双方共处一地的局面来单测某个效果，不应被自动战斗打断。
	if sim.ui_reactions:
		sim._scan_contested_battles()
		sim._process_pending_battles()
	sim.changed.emit()

