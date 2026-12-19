extends RefCounted
## BattleTargeting（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func cancel_target(sim: Variant, s: int) -> void:
	# FAQ 29 / 规则 372：替换链没有「暂不结算」；取消 = 选择「不替换」→ 单位被摧毁。
	if not sim.pending_target.is_empty() and int(sim.pending_target.get("side", -1)) == s \
			and String(sim.pending_target.get("kind", "")) == "replacement_chain":
		sim._resolve_replacement_chain(s, -1)
		sim.changed.emit()
		return
	# FAQ 29：替换顺序没有「不结算」选项；取消等同默认旧口径（先护盾）并继续战斗。
	if not sim.pending_target.is_empty() and int(sim.pending_target.get("side", -1)) == s \
			and String(sim.pending_target.get("kind", "")) == "replacement_order":
		var ro_uid_c: Variant = int(sim.pending_target.get("src_uid", -1))
		sim.pending_target = {}
		sim._record_replacement_order(ro_uid_c, true)
		sim._resume_combat_after_replacement()
		sim.changed.emit()
		return
	# 灵魂折镜支付页没有「取消」语义：取消 = 不支付，按「否则无效化」继续。
	if not sim.pending_target.is_empty() and int(sim.pending_target.get("side", -1)) == s \
			and String(sim.pending_target.get("kind", "")) == "steal_pay":
		var sp_c: Dictionary = sim.pending_target
		sim.pending_target = {}
		sim._resolve_steal_pay_choice(s, sp_c, 1)
		sim.changed.emit()
		return
	# 灵魂折镜重选：取消 = 完成重选（保持其余原选择）。
	if not sim.pending_target.is_empty() and int(sim.pending_target.get("side", -1)) == s \
			and String(sim.pending_target.get("kind", "")) == "steal_retarget_plan":
		sim._resolve_steal_retarget_plan(s, 0)
		return
	# 红铁男替死：取消目标选择 = 不发动替死（铁男按正常流程被摧毁）。
	if not sim.pending_target.is_empty() and int(sim.pending_target.get("side", -1)) == s \
			and String(sim.pending_target.get("kind", "")) == "morde_replace_pick":
		var mq_c: Dictionary = sim.pending_target.get("morde", {})
		sim.pending_target = {}
		sim._finish_morde_choice(mq_c, false, {})
		return
	# 通用选择项取消：若这是「打出前额外费用」选择，则取消本次打出。
	if not sim.pending_target.is_empty() and int(sim.pending_target.get("side", -1)) == s \
			and sim.pending_target.has("option_actions"):
		# 海兽钓钩：翻顶 5 张已离开牌库，取消时放回牌库底。
		for hc_c in (sim.pending_target.get("harpoon_cards", []) as Array):
			(sim.ps[s]["deck"] as Array).insert(0, String(hc_c))
		sim.pending_target = {}
		# 光明未来的看顶选择被取消 → 清掉分步状态，避免残留到下一张牌。
		sim.promise_future = {}
		if not sim.preplay_choice.is_empty():
			sim.preplay_choice = {}
			sim.preplay_decided[s] = false
			sim.preplay_discount[s] = 0
			sim.log_line("  取消打出（额外费用选择）", "sys")
		if not sim.pending_legend_t.is_empty():
			sim.pending_legend_t = {}
			sim.legend_t_target[s] = -1
			sim.clear_manual_recycle(s)
		# 进攻触发的「选择」（艾娃等）被放弃 → 必须补上挂起的 showdown，
		# 否则 pending_attack 永远没人收尾，战斗停在半途（战场控制/征服分都不再结算）。
		sim._finish_pending_attack()
		# 链项内产生的选择被放弃 → 继续 340 收尾；无链时幂等。
		sim._chain_tick()
		sim.changed.emit()
		return
	# UNL 第 14 批：废牌堆重播 / 重复执行 的待决也可直接放弃
	if not sim.pending_trash_replay.is_empty() \
			and int(sim.pending_trash_replay.get("side", -1)) == s:
		sim.resolve_trash_replay(s, false)
		return
	if not sim.pending_repeat_exec.is_empty() \
			and int(sim.pending_repeat_exec.get("side", -1)) == s:
		sim.resolve_repeat_exec(s, false)
		return
	# 预选目标阶段取消 = 技能取消、不上链（含 [法盾] 询问）
	if not sim.pending_target.is_empty() and int(sim.pending_target.get("side", -1)) == s \
			and (bool(sim.pending_target.get("prechain", false)) \
				or String(sim.pending_target.get("kind", "")) == "prechain_shield"):
		sim.pending_target = {}
		sim._prechain_cancel(s)
		sim.changed.emit()
		return
	# [灵便]：选择基地 = 不贴附；装备仍要正常上链，结算后进入装备区。
	if not sim.pending_target.is_empty() and int(sim.pending_target.get("side", -1)) == s \
			and String(sim.pending_target.get("kind", "")) == "flexible_target":
		var ft_pt: Variant = sim.pending_target
		sim.pending_target = {}
		sim._push_gear_play_chain(s, String(ft_pt.get("cid", "")), -1,
			ft_pt.get("gear_pay", {}) as Dictionary)
		sim.changed.emit()
		return
	# 控潮者：取消「是否使用技能」/ 取消换位目标 = 不触发技能、不上链
	if not sim.pending_target.is_empty() and int(sim.pending_target.get("side", -1)) == s \
			and (String(sim.pending_target.get("kind", "")) == "swap_preconfirm" \
				or String(sim.pending_target.get("kind", "")) == "swap_confirm"):
		var sp: Variant = sim.pending_target
		sim.pending_target = {}
		sim._finalize_swap_preconfirm(s, sp, -1)
		sim.changed.emit()
		return
	# [亮出] 的「取消待决」= 不亮出：法术的无条件部分仍要结算
	# （战前仪式不亮出也依然给予一名单位 [S]+2）。
	if not sim.pending_target.is_empty() and int(sim.pending_target.get("side", -1)) == s \
			and String(sim.pending_target.get("kind", "")) == "showoff":
		var so_pt: Variant = sim.pending_target
		sim.pending_target = {}
		sim.do_showoff(s, String(so_pt.get("cid", "")), {"skip": true},
			so_pt.get("showoff_spec", {}) as Dictionary)
		sim.changed.emit()
		return
	# 「查看牌库顶 N 张」放弃 = 全部回收：选牌期间这些牌已离开牌库，
	# 必须显式放回（反之点「放弃选择」会让看过的牌凭空消失）。
	if not sim.pending_target.is_empty() and int(sim.pending_target.get("side", -1)) == s \
			and String(sim.pending_target.get("kind", "")) == "rad_pick":
		var rp_op: Dictionary = sim.pending_target.get("op", {})
		if not (rp_op.get("seen", []) as Array).is_empty():
			var rp_cid: Variant = String(sim.pending_target.get("cid", ""))
			var rp_uid: Variant = int(sim.pending_target.get("src_uid", -1))
			sim.pending_target = {}
			sim._apply_rad_op(s, rp_cid, rp_op, rp_uid, false)
			# 选牌可能发生在链项结算中：回收后继续 340 收尾（无链时幂等）。
			sim._chain_tick()
			sim.changed.emit()
			return
	# 多步挑选链：整条放弃，法术仍按规则进废牌堆
	if not sim.pick_chain.is_empty() and int(sim.pick_chain.get("side", -1)) == s:
		var cx_cid: String = String(sim.pick_chain.get("cid", ""))
		sim.pick_chain = {}
		sim.pending_target = {}
		sim.log_line("%s 放弃「%s」的多步选择" % [sim.side_name(s), sim.card_name(cx_cid)], "sys")
		if not sim.pending_spell.is_empty() and String(sim.pending_spell.get("cid", "")) == cx_cid:
			sim._finish_spell(s, cx_cid)
		sim.changed.emit()
		return
	# 反制目标选择被放弃：本次反制落空（反制牌已支付、留在废牌堆），对决继续。
	if not sim.pending_target.is_empty() and int(sim.pending_target.get("side", -1)) == s \
			and String(sim.pending_target.get("kind", "")) == "counter_target":
		var ct_seq: Variant = int(sim.pending_target.get("chain_seq", -1))
		sim.pending_target = {}
		var ct_i: Variant = sim._chain_index_of_seq(ct_seq)
		if ct_i >= 0:
			var ct_cid: Variant = String((sim.spell_chain[ct_i] as Dictionary).get("cid", ""))
			sim.spell_chain.remove_at(ct_i)
			sim.log_line("%s 放弃反制目标 → 「%s」落空" % [
				sim.side_name(s), sim.card_name(ct_cid)], "sys")
		sim.grant_priority(s)
		sim._advance_cycle()
		sim.changed.emit()
		return
	if not sim.pending_target.is_empty() and int(sim.pending_target.get("side", -1)) == s:
		# [待命] 打出时被推迟的薇古丝触发：放弃目标也要生效
		var vex_after_uid: Variant = int(sim.pending_target.get("vex_after_uid", -1))
		# 伏击单位打出后的选目标被放弃：对决/响应流程仍要接着推进。
		var rs_react_c: Variant = (sim.pending_target.get("react_resume", {}) as Dictionary).duplicate(true)
		# 飓风席卷：放弃本次弹回，但队列里后续玩家仍可选择
		if String(sim.pending_target.get("kind", "")) == "bounce_choice":
			var bc_cast: Variant = int(sim.pending_target.get("cast_side", s))
			var bc_order: Array = sim.pending_target.get("order", [])
			var bc_step: Variant = int(sim.pending_target.get("step", 0))
			var bc_cid: Variant = String(sim.pending_target.get("cid", ""))
			sim.pending_target = {}
			sim.log_line("%s 选择不让单位返回手牌" % sim.side_name(s), "sys")
			sim._bounce_each_advance(bc_cast, bc_cid, bc_order, bc_step + 1,
				sim._ai_side_of(bc_cast))
			sim.changed.emit()
			return
		# 驭风而行放弃落点：法术仍按「结算后进废牌堆」收尾（仅在未预先入堆的路径）
		if String(sim.pending_target.get("kind", "")) in ["move_dest", "move_ready"]:
			var mv_cid: Variant = String(sim.pending_target.get("cid", ""))
			sim.pending_target = {}
			if not sim.pending_spell.is_empty() \
					and String(sim.pending_spell.get("cid", "")) == mv_cid:
				sim._finish_spell(s, mv_cid)
			sim.changed.emit()
			return
		# 吉格斯防守放弃：不摧毁装备、不获得战力；挂起的 showdown 由下方统一收尾
		if String(sim.pending_target.get("kind", "")) == "pick_gear_destroy":
			sim.log_line("  「%s」防守：选择不摧毁装备 → 本回合不获得 [S] 加成" % [
				sim.card_name(String(sim.pending_target.get("cid", "")))], "sys")
		sim.pending_target = {}
		# [待命] 打出时被推迟的薇古丝触发：放弃目标后照常生效
		if vex_after_uid >= 0:
			sim._on_unit_played_opp_triggers(s, vex_after_uid)
		# 崔斯特分支被放弃时，仍须把挂起的 showdown 走完（否则战场定格在半途）
		sim._finish_pending_attack()
		if not rs_react_c.is_empty():
			sim._resume_react_after_choice(rs_react_c)
		# 放弃目标选择 → 法术按已结算收尾，结算链继续 340 后续判定（不得残留链项）
		sim._chain_tick()
		sim.changed.emit()


