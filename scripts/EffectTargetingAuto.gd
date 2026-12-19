extends RefCounted
## EffectTargetingAuto（从 EffectTargeting.gd 拆分，2026-12-11）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态。

static func auto_resolve_target(sim: Variant, s: int) -> void:
	if sim.pending_target.is_empty() or int(sim.pending_target.get("side", -1)) != s:
		return
	# 灵魂折镜：无交互路径按「付得起就付」的旧 AI 口径（人类路径不会走到这里）。
	if String(sim.pending_target.get("kind", "")) == "steal_pay":
		var sp_cost := int(sim.pending_target.get("cost", 0))
		sim.resolve_target_index(s, 0 if sim.available_power(s, "") >= sp_cost else 1)
		return
	# 通用选择项（卡莎 / 奇亚娜 / 厄运 / 自适应 / 玛尔扎哈 / 技能菜单 / 数量选择）：
	# AI 取第一个「未被禁用」的选项（跳过项永远放最后）；全禁用则只关闭待决。
	if sim.pending_target.has("option_actions"):
		var acts_auto: Array = sim.pending_target.get("option_actions", [])
		var dis_auto: Array = sim.pending_target.get("option_disabled", [])
		var pick_auto := -1
		for i_auto in range(acts_auto.size()):
			if i_auto >= dis_auto.size() or not bool(dis_auto[i_auto]):
				pick_auto = i_auto
				break
		sim.resolve_target_index(s, pick_auto)
		return
	var kind := String(sim.pending_target["kind"])
	# 远古巨龙「每个位置最多一名」：AI 自动为每个有敌人的位置各选最强的一个。
	# （人类路径走 resolve_target；这里保证无头推演 / AI 不会停在预选窗。）
	if kind == "each_location_damage":
		var el_guard := 0
		while not sim.pending_target.is_empty() \
				and String(sim.pending_target.get("kind", "")) == "each_location_damage" \
				and el_guard < 4:
			el_guard += 1
			var el_need := -2
			var el_skipped_auto: Array = sim.pending_target.get("skipped", [])
			for el_l in [-1, 0, 1]:
				if not sim._each_location_has_enemy(s, int(el_l)):
					continue
				if el_skipped_auto.has(int(el_l)):
					continue
				var el_has := false
				for el_c in (sim.pending_target.get("chosen", []) as Array):
					if int((el_c as Dictionary).get("loc", -2)) == int(el_l):
						el_has = true
						break
				if not el_has:
					el_need = int(el_l)
					break
			if el_need == -2:
				break
			var el_best: Dictionary = {}
			for el_u in sim.units:
				if int(el_u["side"]) == s or sim._untargetable_by_enemy(el_u):
					continue
				if sim.bf_of(int(el_u["col"]), int(el_u["row"])) != el_need:
					continue
				if el_best.is_empty() or sim._eff_might(el_u) > sim._eff_might(el_best):
					el_best = el_u
			if el_best.is_empty():
				break
			sim.resolve_target(s, int(el_best["uid"]))
		return
	# AI 主阶段施法时已选定目标（a["uid"]）→ 按计划执行，别再自作主张换目标。
	# 只对「增益己方」类待决生效：同一个 uid 在伤害类待决里没有意义（可能指向友方）。
	if sim.ai_target_hint >= 0 and kind in ["buff_s", "buff_s_stun_here",
			"buff_s_untargetable", "assault_s", "double_might",
			"ready_unit", "move_ready"]:
		var hint_u = sim.unit_by_id(sim.ai_target_hint)
		if not hint_u.is_empty() and int(hint_u["side"]) == s:
			sim.resolve_target(s, sim.ai_target_hint)
			return
	# 魅惑妖术 / 幽步等强制移动：沿用 AI 主阶段计划的目标。
	# 旧行为只让「增益己方」吃 ai_target_hint，移动目标会落到通用启发式重选，
	# 于是战报写「目标精灵」、实际却把基地里的内瑟斯拖走（2026-11-21 现场反馈）。
	if sim.ai_target_hint >= 0 and kind == "move_unit":
		var hint_mv = sim.unit_by_id(sim.ai_target_hint)
		if not hint_mv.is_empty():
			var mv_scope := String(sim.pending_target.get("scope", "any"))
			var side_ok := mv_scope == "any" \
				or (mv_scope == "enemy" and int(hint_mv["side"]) != s) \
				or (mv_scope == "own" and int(hint_mv["side"]) == s)
			var bf_ok = not bool(sim.pending_target.get("bf_only", false)) \
				or sim.bf_of(int(hint_mv["col"]), int(hint_mv["row"])) >= 0
			var shield_ok_mv = int(hint_mv["side"]) == s or sim.shield_ok(s, hint_mv)
			if side_ok and bf_ok and shield_ok_mv \
					and not (int(hint_mv["side"]) != s and sim._untargetable_by_enemy(hint_mv)):
				sim.resolve_target(s, sim.ai_target_hint)
				return
	# 同方多触发排序：无交互路径按原顺序（每次取第一个）。
	if kind == "permutation":
		sim.resolve_permutation(0)
		return
	# FAQ 29：无交互路径保持旧口径「先护盾再翻倍」。
	if kind == "replacement_order":
		sim.resolve_target_index(s, 0)
		return
	# FAQ 29 / 规则 372：替换链的自动兜底按旧固定顺序选第一个可用替换。
	if kind == "replacement_chain":
		sim._resolve_replacement_chain(s, sim._ai_replacement_chain_index(s))
		return
	# [伏击] 选战场：AI / 无交互路径优先正在对决的战场，否则敌方单位最多的一处。
	if kind == "ambush_bf":
		var ab_opts: Array = sim.pending_target.get("options", [])
		var ab_pick := 0
		var ab_best = sim._auto_ambush_bf(s, ab_opts)
		var ab_at := ab_opts.find(ab_best)
		if ab_at >= 0:
			ab_pick = ab_at
		sim.resolve_target_index(s, ab_pick)
		return
	# [灵便] 选宿主：AI 贴附到战力最高的友方；没有则基地（-1）。
	if kind == "flexible_target":
		var ft_opts: Array = sim.pending_target.get("options", [])
		var ft_pick := 0
		var ft_best_uid := -1
		var ft_best_m := -1
		for ft_i in range(ft_opts.size()):
			var ft_uid0 := int(ft_opts[ft_i])
			if ft_uid0 < 0:
				continue
			var ft_u = sim.unit_by_id(ft_uid0)
			if not ft_u.is_empty() and sim._eff_might(ft_u) > ft_best_m:
				ft_best_m = sim._eff_might(ft_u)
				ft_best_uid = ft_uid0
		for ft_i2 in range(ft_opts.size()):
			if int(ft_opts[ft_i2]) == ft_best_uid:
				ft_pick = ft_i2
		sim.resolve_target_index(s, ft_pick)
		return
	# 魅惑妖术选落点：战场单位拉回其基地最稳；基地单位则拖进能击杀它的
	# 我方战场（323.8 自动开战），没有可击杀战场才退回第一个候选。
	if kind == "charm_dest":
		var cd_locs: Array = sim.pending_target.get("locs", []) as Array
		var cd_pick := 0
		var cd_src = sim.unit_by_id(int(sim.pending_target.get("src_uid", -1)))
		if not cd_locs.is_empty() and not cd_src.is_empty():
			if int(cd_src["side"]) != s:
				if sim.bf_of(int(cd_src["col"]), int(cd_src["row"])) >= 0:
					var cd_bi := cd_locs.find(sim.LOC_BASE)
					if cd_bi >= 0:
						cd_pick = cd_bi
				else:
					var cd_kb = sim._charm_kill_bf(s, cd_src)
					if cd_kb >= 0:
						var cd_ki := cd_locs.find("bf%d" % cd_kb)
						if cd_ki >= 0:
							cd_pick = cd_ki
		if cd_locs.is_empty():
			sim.pending_target = {}
			return
		sim.resolve_target_index(s, clampi(cd_pick, 0, cd_locs.size() - 1))
		return
	# 猛龙摆尾选终点：优先落到「已有另一名敌方单位」的位置，让互伤段有目标。
	if kind == "move_mutual_dest":
		var mmd_locs2: Array = sim.pending_target.get("locs", []) as Array
		var mmd_uid2 := int(sim.pending_target.get("src_uid", -1))
		var mmd_pick := 0
		var mmd_found := false
		for i in range(mmd_locs2.size()):
			if mmd_found:
				break
			var loc2 := String(mmd_locs2[i])
			for x in sim.units:
				if int(x["side"]) != s and int(x["uid"]) != mmd_uid2 \
						and sim.loc_of(x) == loc2:
					mmd_pick = i
					mmd_found = true
					break
		if mmd_locs2.is_empty():
			sim.pending_target = {}
			return
		sim.resolve_target_index(s, clampi(mmd_pick, 0, mmd_locs2.size() - 1))
		return
	# 灵魂折镜完整重选：无交互路径先补非法旧选择，再对单目标槽取最优
	# （敌方最强 / 友方最弱），多段槽保持原段数与目标；最后完成。
	if kind == "steal_retarget_plan":
		var srp_guard := 0
		while not sim.pending_target.is_empty() \
				and String(sim.pending_target.get("kind", "")) == "steal_retarget_plan" \
				and srp_guard < 12:
			srp_guard += 1
			var srp_pt: Dictionary = sim.pending_target
			# 1) 未重选的旧目标已不合法 → 先找该槽的第一个合法候选补上。
			var srp_bad := -1
			var srp_groups0: Array = srp_pt.get("groups", [])
			for gi0 in range(srp_groups0.size()):
				if sim._steal_retarget_group_invalid(s, srp_groups0[gi0] as Dictionary):
					srp_bad = gi0
					break
			var srp_opts: Array = sim._steal_retarget_plan_options(s, srp_pt)
			var srp_pick := -1
			if srp_bad >= 0:
				for oi0 in range(1, srp_opts.size()):
					if int((srp_opts[oi0] as Dictionary).get("group", -1)) == srp_bad:
						srp_pick = oi0
						break
			if srp_pick < 0:
				# 2) 单目标槽按战力评估；多段 / 每位置槽本轮保持原样。
				for gi1 in range(srp_groups0.size()):
					var g1: Dictionary = srp_groups0[gi1]
					if bool(g1.get("multi", false)) or int(g1.get("loc", -2)) >= 0:
						continue
					if String(g1.get("kind", "")) == "gear_target":
						continue
					var cands1: Array = g1.get("candidates", [])
					var cur1 := int(g1.get("current", -1))
					var best1 := -1
					var best_v := -1.0e30
					for cv1 in cands1:
						var u1 = sim.unit_by_id(int(cv1))
						if u1.is_empty():
							continue
						var v1 := float(sim._eff_might(u1))
						if int(u1.get("side", -1)) == s:
							v1 = -v1
						if v1 > best_v:
							best_v = v1
							best1 = int(cv1)
					if best1 >= 0 and best1 != cur1:
						for oi1 in range(1, srp_opts.size()):
							var oo1: Dictionary = srp_opts[oi1]
							if int(oo1.get("group", -1)) == gi1 \
									and int(oo1.get("uid", -2)) == best1:
								srp_pick = oi1
								break
					if srp_pick >= 0:
						break
			if srp_pick < 0:
				sim.resolve_target_index(s, 0)
				return
			sim.resolve_target_index(s, srp_pick)
		return
	# 灵魂折镜旧单目标重选：AI 选对当前控制者最有利的一名（敌方取最强/友方取最弱），
	# 没有更好的目标则保持原选择。
	if kind == "steal_retarget":
		var sr_opts: Array = sim.pending_target.get("options", [])
		var sr_pick := sr_opts.size()   # 默认「保持」
		var sr_scope := "enemy"
		var sr_sp = sim.spell_of(String(sim.pending_target.get("spell_cid", "")))
		for op_sr in (sr_sp.get("ops", []) as Array):
			if String((op_sr as Dictionary).get("op", "")) in [
					"buff_s", "buff_unit_s", "buff_s_per_enemy"]:
				sr_scope = "own"
				break
		var sr_best := -1
		var sr_best_m := -1
		for i_sr in range(sr_opts.size()):
			var su = sim.unit_by_id(int(sr_opts[i_sr]))
			if su.is_empty():
				continue
			var sm = sim._eff_might(su)
			if sr_scope == "own":
				if sr_best < 0 or sm < sr_best_m:
					sr_best = i_sr
					sr_best_m = sm
			else:
				if sm > sr_best_m:
					sr_best = i_sr
					sr_best_m = sm
		if sr_best >= 0:
			sr_pick = sr_best
		sim.resolve_target_index(s, sr_pick)
		return
	# 反制目标（无交互路径）：优先链上最新的敌方法术，没有则第一个候选。
	if kind == "counter_target":
		var ct_seqs: Array = sim.pending_target.get("option_seqs", [])
		var pick_ct := 0
		for ci_ct in range(ct_seqs.size()):
			var ti_ct = sim._chain_index_of_seq(int(ct_seqs[ci_ct]))
			if ti_ct >= 0 \
					and int((sim.spell_chain[ti_ct] as Dictionary).get("side", -1)) != s:
				pick_ct = ci_ct
		sim.resolve_target_index(s, pick_ct)
		return
	# 阿卡丽移动伤害：优先打敌方战力最高者；没有敌方则选第一个。
	if kind == "move_damage_any":
		var md_opts: Array = sim.pending_target.get("options", [])
		var md_pick := 0
		var md_best := -1.0
		for mi in range(md_opts.size()):
			var mu = sim.unit_by_id(int(md_opts[mi]))
			if mu.is_empty() or int(mu["side"]) == s:
				continue
			var mm := float(sim._eff_might(mu))
			if mm > md_best:
				md_best = mm
				md_pick = mi
		sim.resolve_target_index(s, md_pick)
		return
	# 控潮者确认窗：有合法换位目标 → 自动确认使用技能，再自动选目标；
	# 没有合法目标 → 视为「不触发」。
	if kind == "swap_confirm":
		var swc = sim.pending_target
		var swc_src := int(swc.get("src_uid", -1))
		sim.pending_target = {}
		if sim._has_swap_target(s, swc_src):
			sim.pending_target = {"side": s, "kind": "swap_preconfirm",
				"src_uid": swc_src, "cid": String(swc.get("cid", ""))}
			sim.auto_resolve_target(s)
		else:
			sim._finalize_swap_preconfirm(s, swc, -1)
			sim.changed.emit()
		return
	if kind == "set_base":
		# 龙化 / 璐璐：优先己方单位（璐璐排除自己），取战力最高者。
		var sb_src := int(sim.pending_target.get("src_uid", -1))
		var sb_self := bool(sim.pending_target.get("exclude_self", false))
		var sb_pick := -1
		var sb_v := -1.0e30
		for sb_u in sim.units:
			if sb_self and int(sb_u["uid"]) == sb_src:
				continue
			if sb_self and int(sb_u["side"]) != s:
				continue
			var sb_val := float(sim._eff_might(sb_u))
			if int(sb_u["side"]) != s:
				sb_val -= 1000.0
			if sb_val > sb_v:
				sb_v = sb_val
				sb_pick = int(sb_u["uid"])
		if sb_pick < 0:
			sim.pending_target = {}
		else:
			sim.resolve_target(s, sb_pick)
		return
	if kind == "exhaust_ally_mighty":
		var ea_c: Array = sim.pending_target_candidates(s)
		var ea_p: Dictionary = sim._ai_exhaust_ally_pick(ea_c)
		if ea_p.is_empty():
			sim.pending_target = {}
		else:
			sim.resolve_target(s, int(ea_p["uid"]))
		return
	if kind == "heart_guard_ally":
		var hg_p = sim._ai_heart_guard_pick(s)
		if hg_p.is_empty():
			sim.pending_target = {}
		else:
			sim.resolve_target(s, int(hg_p["uid"]))
		return
	if kind == "dock_exile_unit":
		var dk_cands: Array = sim.pending_target_candidates(s)
		var dk_pick: Dictionary = {}
		var dk_v := -1.0e30
		for dk_u in dk_cands:
			var du: Dictionary = dk_u as Dictionary
			var dv := float(sim._eff_might(du))
			if int(du["side"]) != s:
				dv += 100.0
			else:
				dv = -dv
			if dv > dk_v:
				dk_v = dv
				dk_pick = du
		if dk_pick.is_empty():
			sim.pending_target = {}
		else:
			sim.resolve_target(s, int(dk_pick["uid"]))
		return
	# 触发式技能预选目标（上链前）：AI 自动选最强合法目标；[法盾] 也由 AI
	# 评估「多付这点 [A] 换这个目标值不值」，不是无脑支付。
	if kind == "prechain_shield":
		var sp_pt: Dictionary = sim.pending_target.get("prechain_pt", {})
		var sp_t = sim.unit_by_id(int(sim.pending_target.get("target_uid", -1)))
		var sp_cost = sim.spell_shield_cost(sp_t)
		sim._prechain_shield_choice(s, 0 if sim._ai_should_pay_shield(s, sp_pt, sp_t, sp_cost) else 1)
		return
	# 伊芙琳（[待命] 翻出拉人）：AI 选「拉过来能击杀」的敌方单位；
	# options 是 uid 列表，末尾 -1 = 不拉。必须走 resolve_target_index
	# （ambush_pull 由 _resolve_target_index_impl 结算），不能落到 resolve_target 的
	# 通用分支，否则会被当成「没有合法候选」自动取消。
	if kind == "ambush_pull":
		var ap_to2 := int(sim.pending_target.get("to_bf", -1))
		var ap_opts2: Array = sim.pending_target.get("options", [])
		var ap_mine2 := 0
		for u in sim.units_in_bf(s, ap_to2):
			ap_mine2 += sim._eff_might(u)
		var ap_best_i := 0
		var ap_best_v := -1.0
		for i in range(ap_opts2.size()):
			var au2 = sim.unit_by_id(int(ap_opts2[i]))
			if au2.is_empty() or int(au2["side"]) == s:
				continue
			var av2 := float(sim._eff_might(au2)) * 2.0
			if ap_mine2 >= sim._eff_might(au2):
				av2 += 10.0
			if av2 > ap_best_v:
				ap_best_v = av2
				ap_best_i = i
		sim.resolve_target_index(s, ap_best_i)
		return
	# 诱人仙灵 / 娅希拉：AI / 无头路径拉最强且付得起 [法盾] 的一名敌方单位。
	if kind == "pull_enemy_to_bf":
		var ap_to := int(sim.pending_target.get("to_bf", -1))
		var ap_pick: Dictionary = {}
		for u in sim.units:
			if int(u["side"]) == s:
				continue
			if sim.bf_of(int(u["col"]), int(u["row"])) == ap_to:
				continue
			if not sim.shield_ok(s, u):
				continue
			if ap_pick.is_empty() or sim._eff_might(u) > sim._eff_might(ap_pick):
				ap_pick = u
		if ap_pick.is_empty():
			sim.log_line("  「拉人」：没有合法敌方单位 → 不拉", "sys")
			sim.pending_target = {}
		else:
			sim.resolve_target(s, int(ap_pick["uid"]))
		return
	# 多段伤害（星落 / 星芒 / 透体 / 风箱等）：预选（AI 主阶段/[反应] 施法）与
	# 结算期都可能挂着 spell_damage_multi。必须按 exclude_prev / same_loc 选完或收手，
	# 否则 pending_target 永远不空：卡死 2026-11-21 战报——星芒凝汇第 2 个目标
	# 反复选已选单位，旧通用 prechain 分支每轮都挑「战力最高」而不看 chosen。
	if kind == "spell_damage_multi":
		var sm_guard := 0
		while not sim.pending_target.is_empty() \
				and String(sim.pending_target.get("kind", "")) == "spell_damage_multi" \
				and sm_guard < 8:
			sm_guard += 1
			var sm_pt = sim.pending_target
			var sm_chosen: Array = sm_pt.get("chosen", []) as Array
			var sm_n := int(sm_pt.get("n", 0))
			var sm_cands: Array = []
			for u in sim.units:
				if int(u["side"]) == s:
					continue
				if bool(sm_pt.get("exclude_prev", false)) and sm_chosen.has(int(u["uid"])):
					continue
				if bool(sm_pt.get("same_loc", false)) and not sm_chosen.is_empty():
					var sm_first = sim.unit_by_id(int(sm_chosen[0]))
					if not sm_first.is_empty() and sim.loc_of(u) != sim.loc_of(sm_first):
						continue
				if bool(sm_pt.get("bf_only", false)) \
						and not (bool(sm_pt.get("bf_only_first", false)) \
							and not sm_chosen.is_empty()) \
						and sim.bf_of(int(u["col"]), int(u["row"])) == -1:
					continue
				if bool(sm_pt.get("base_only", false)) \
						and sim.bf_of(int(u["col"]), int(u["row"])) != -1:
					continue
				if sim._untargetable_by_enemy(u) or not sim.shield_ok(s, u):
					continue
				sm_cands.append(u)
			if sm_cands.is_empty():
				break
			var sm_cid := String(sm_pt.get("cid", ""))
			sm_cands.sort_custom(func(a, b):
				var a_dmg := int(a.get("damage", 0)) + sm_n
				var b_dmg := int(b.get("damage", 0)) + sm_n
				var a_kill = a_dmg >= sim._eff_might(a)
				var b_kill = b_dmg >= sim._eff_might(b)
				var a_budget = sim._ai_combo_budget(s, sm_cid, a)
				var b_budget = sim._ai_combo_budget(s, sm_cid, b)
				var a_setup = (not a_kill) and a_budget > 0 \
					and a_dmg + a_budget >= sim._eff_might(a)
				var b_setup = (not b_kill) and b_budget > 0 \
					and b_dmg + b_budget >= sim._eff_might(b)
				if a_kill != b_kill:
					return a_kill
				# 先打「这一发不死、补一刀正好死」的目标（星落 3 + 比港 1 杀两个 4）。
				if a_setup != b_setup:
					return a_setup
				# 击杀优先且不重复打同一个已选目标：两颗子弹各杀一个 4，
				# 不要把一个 4 打死两次（2026-11-27 卡莎星落手评）。
				var a_sel := sm_chosen.has(int(a.get("uid", -1)))
				var b_sel := sm_chosen.has(int(b.get("uid", -1)))
				if a_kill and a_sel != b_sel:
					return not a_sel
				if a_kill:
					return sim._eff_might(a) < sim._eff_might(b)
				if a_sel != b_sel:
					return not a_sel
				return sim._eff_might(a) > sim._eff_might(b))
			var sm_before := sm_chosen.size()
			sim.resolve_target(s, int((sm_cands[0] as Dictionary)["uid"]))
			if String(sim.pending_target.get("kind", "")) == "spell_damage_multi" \
					and (sim.pending_target.get("chosen", []) as Array).size() <= sm_before:
				break
		if not sim.pending_target.is_empty() \
				and String(sim.pending_target.get("kind", "")) == "spell_damage_multi":
			if not sim.finalize_multi_damage_pick(s):
				sim.pending_target = {}
				sim._chain_tick()
		return
	# 比港追捕者「最多两名」：AI 选最多 shots 名敌方（不会打自己），不足则提前收手。
	if kind == "rad_damage_multi" and bool(sim.pending_target.get("prechain", false)):
		# 比港追捕者「最多两名」：AI 选最多 shots 名敌方（不会打自己），不足则提前收手。
		# 必须过滤付不起 [法盾] 的目标：否则 resolve_target 每次都拒绝同一目标，
		# chosen 永远为空 → finalize 返回 false → 待决不空（2026-11-21 自对弈卡死）。
		var rm_shots := int(sim.pending_target.get("shots", 2))
		var rm_bf := bool(sim.pending_target.get("bf_only", false))
		var rm_cands: Array = []
		for u in sim.units:
			if int(u["side"]) == s:
				continue
			if sim._untargetable_by_enemy(u) or not sim.shield_ok(s, u):
				continue
			if rm_bf and sim.bf_of(int(u["col"]), int(u["row"])) == -1:
				continue
			rm_cands.append(u)
		var rm_n := int(sim.pending_target.get("n", 0))
		var rm_cid := String(sim.pending_target.get("cid", ""))
		rm_cands.sort_custom(func(a, b):
			var a_dmg := int(a.get("damage", 0)) + rm_n
			var b_dmg := int(b.get("damage", 0)) + rm_n
			var a_kill = a_dmg >= sim._eff_might(a)
			var b_kill = b_dmg >= sim._eff_might(b)
			var a_setup = (not a_kill) and sim._ai_combo_budget(s, rm_cid, a) > 0 \
				and a_dmg + sim._ai_combo_budget(s, rm_cid, a) >= sim._eff_might(a)
			var b_setup = (not b_kill) and sim._ai_combo_budget(s, rm_cid, b) > 0 \
				and b_dmg + sim._ai_combo_budget(s, rm_cid, b) >= sim._eff_might(b)
			if a_kill != b_kill:
				return a_kill
			if a_setup != b_setup:
				return a_setup
			return sim._eff_might(a) > sim._eff_might(b))
		if rm_cands.is_empty():
			sim._prechain_cancel(s)
			return
		for i in range(mini(rm_shots, rm_cands.size())):
			if sim.pending_target.is_empty():
				break
			sim.resolve_target(s, int((rm_cands[i] as Dictionary)["uid"]))
		if not sim.pending_target.is_empty():
			if not sim.finalize_multi_damage_pick(s):
				sim._prechain_cancel(s)
		return
	if bool(sim.pending_target.get("prechain", false)):
		var ppt = sim.pending_target
		sim.pending_target = {}
		# AI 主阶段计划的目标优先；无效 / 多段伤害才回落自动选择。
		var pk_pt := String(ppt.get("kind", ""))
		var pick_pt = sim._ai_hint_pick(s, pk_pt, ppt, sim.ai_target_hint)
		if pick_pt < 0:
			pick_pt = sim._ai_prechain_target(s, ppt)
		sim._prechain_choose(s, ppt, pick_pt)
		return
	# 控潮者预选换位目标：皎月这套优先与彗换位（触发移动 +3[S]）；
	# 其他情况仍选最强合法友方。
	if kind == "swap_preconfirm":
		var spt = sim.pending_target
		sim.pending_target = {}
		var sw_src = sim.unit_by_id(int(spt.get("src_uid", -1)))
		var sw_loc = sim.loc_of(sw_src) if not sw_src.is_empty() else ""
		var sw_best := -1
		var combo_sw = sim._ai_comet_swap_pick(s, int(spt.get("src_uid", -1)))
		if not combo_sw.is_empty():
			sw_best = int(combo_sw["uid"])
		else:
			var sw_v := -1.0
			for u in sim.units:
				if int(u["side"]) != s or int(u["uid"]) == int(spt.get("src_uid", -1)):
					continue
				if sim.loc_of(u) == sw_loc:
					continue
				if float(int(sim._base_card_might(u))) > sw_v:
					sw_v = float(int(sim._base_card_might(u)))
					sw_best = int(u["uid"])
		sim._finalize_swap_preconfirm(s, spt, sw_best)
		return
	# UNL 第 15 批：喷射球果链在无 UI / AI 场景自动推进，绝不挂死浮层。
	# 「能付则付」口径：移动敌方单位、选第一个合法落点、并休眠本牌眩晕它。
	if kind.begins_with("fruit_"):
		var fg_guard: int = 0
		while not sim.pending_target.is_empty() \
				and String(sim.pending_target.get("kind", "")).begins_with("fruit_") \
				and fg_guard < 6:
			fg_guard += 1
			sim.resolve_target_index(s, 0)
		return
	# UNL 第 16 批：守门者马杜里 [T] 的选战场 → AI 自动选第一个候选，绝不挂死
	if kind == "gatekeeper_bf":
		sim.resolve_target_index(s, 0)
		return
	# UNL 第 17 批：峡谷先锋 [绝念] 的选手牌单位 → AI 自动选第一张，绝不挂死
	if kind == "dk_hand_unit":
		sim.resolve_target_index(s, 0)
		return
	# [装配]：AI / 无头回归自动选宿主。按「战力 + 存续 / 位置 + 装备增益」估值，
	# 不再只看战力：3[S] 精灵与 3[S] 永久单位同分时，旧逻辑会把装备贴给
	# 下个自己回合必死的指示物（战报 2026-11-30）。
	if kind == "equip":
		var eopts: Array = sim.pending_target.get("options", [])
		if eopts.is_empty():
			sim.pending_target = {}
		else:
			var gear_cid := String(sim.pending_target.get("cid", ""))
			var epick := 0
			var ev := -1.0e30
			for ei in range(eopts.size()):
				var eu: Dictionary = sim.unit_by_id(int(eopts[ei]))
				if eu.is_empty() or int(eu["side"]) != s:
					continue
				var escore = sim._ai_equip_host_score(s, eu, gear_cid)
				if escore > ev:
					ev = escore
					epick = ei
			sim.resolve_target_index(s, epick)
		return
	# 宣告标签：AI / 无 UI 场景自动选第一个，绝不把浮层挂死
	if kind == "declare_tag" or kind == "debuff_tag":
		var dt_o: Array = sim.pending_target.get("options", [])
		if dt_o.is_empty():
			sim.pending_target = {}
		else:
			sim.resolve_target_index(s, 0)
		return
	var src_uid := int(sim.pending_target.get("src_uid", -1))
	var echo_again := bool(sim.pending_target.get("echo_again", false))
	var echo_cid := String(sim.pending_target.get("cid", ""))
	# 多步挑选链：AI / 无头回归自动推进到底，绝不把浮层挂死
	if kind == "chain_pick":
		var ac_guard: int = 0
		while not sim.pending_target.is_empty() \
				and String(sim.pending_target.get("kind", "")) == "chain_pick" \
				and ac_guard < 12:
			ac_guard += 1
			var ac_opts: Array = sim.pending_target.get("options", [])
			if ac_opts.is_empty():
				sim.cancel_target(s)
				break
			var ac_pk: String = String(sim.pending_target.get("pick_kind", ""))
			if ac_pk == "units_multi":
				for ac_uid in ac_opts:
					sim.chain_toggle_multi(int(ac_uid))
				sim.resolve_chain_multi(s)
			elif ac_pk == "move_loc":
				# 效果移动的落点按收益选（不永远取第一个）。
				sim.resolve_target_index(s, sim._ai_chain_move_loc(s))
			elif String(sim.pick_chain.get("then", "")) == "moon_fall":
				sim.resolve_target_index(s, sim._ai_moon_fall_chain_pick(s, ac_opts))
			elif String(sim.pick_chain.get("then", "")) == "mirror_phantom":
				# 镜中幻影：优先挑战斗中的战场单位 + 基地的 [瞬息] 伙伴。
				sim.resolve_target_index(s, sim._ai_mirror_chain_pick(s, ac_opts))
			else:
				sim.resolve_target_index(s, 0)
		return
	# 暴走：先挑最强友方，再挑最强敌方
	if kind == "duel_ally" or kind == "duel_enemy":
		var duel_pick: Dictionary = {}
		var duel_best := -1
		for du in sim.units:
			if int(du["side"]) == s and kind == "duel_ally":
				if sim._eff_might(du) > duel_best:
					duel_best = sim._eff_might(du)
					duel_pick = du
			elif int(du["side"]) != s and kind == "duel_enemy":
				if sim._eff_might(du) > duel_best:
					duel_best = sim._eff_might(du)
					duel_pick = du
		if duel_pick.is_empty():
			sim.pending_target = {}
		else:
			sim.resolve_target(s, int(duel_pick["uid"]))
		return
	# 巨人之战：先挑己方最强，再挑敌方最强（避开第一名单位）
	if kind == "duel_any_a" or kind == "duel_any_b":
		var da_pick: Dictionary = {}
		var da_best := -1
		for du in sim.units:
			if int(du["uid"]) == src_uid:
				continue
			var da_own := int(du["side"]) == s
			if kind == "duel_any_a" and not da_own:
				continue
			if kind == "duel_any_b" and da_own:
				continue
			if sim._eff_might(du) > da_best:
				da_best = sim._eff_might(du)
				da_pick = du
		if da_pick.is_empty():
			# 第一段没有友方单位时退化为任意单位
			for du2 in sim.units:
				if int(du2["uid"]) == src_uid:
					continue
				if sim._eff_might(du2) > da_best:
					da_best = sim._eff_might(du2)
					da_pick = du2
		if da_pick.is_empty():
			sim.pending_target = {}
			sim.log_line("「巨人之战」：没有第二个合法目标 → 效果落空", "sys")
		else:
			sim.resolve_target(s, int(da_pick["uid"]))
		return
	# 持卫的裁决：顶/底由拥有者选择 → AI 选「牌库顶」（其想尽快拿回）
	if kind == "to_deck_choice":
		sim.resolve_target_index(s, 0)
		return
	# 断魂一扼：先挑最弱友方摧毁，再挑除它以外最强友方接收战力
	if kind == "sacrifice_pick":
		var sp_pick: Dictionary = {}
		for u in sim.units:
			if int(u["side"]) != s:
				continue
			if sp_pick.is_empty() or sim._eff_might(u) < sim._eff_might(sp_pick):
				sp_pick = u
		if sp_pick.is_empty():
			sim.pending_target = {}
		else:
			sim.resolve_target(s, int(sp_pick["uid"]))
		return
	if kind == "sacrifice_target":
		var st_pick: Dictionary = {}
		for u in sim.units:
			if int(u["side"]) != s or int(u["uid"]) == src_uid:
				continue
			if st_pick.is_empty() or sim._eff_might(u) > sim._eff_might(st_pick):
				st_pick = u
		if st_pick.is_empty():
			sim.pending_target = {}
		else:
			sim.resolve_target(s, int(st_pick["uid"]))
		return
	# 距破之舞两段：AI 先给己方最强 +N，再给敌方最强 -N（无敌方则给非同一的友方）
	if kind == "buff_debuff_plus":
		var bp_pick: Dictionary = {}
		for u in sim.units:
			if int(u["side"]) != s:
				continue
			if bp_pick.is_empty() or sim._eff_might(u) > sim._eff_might(bp_pick):
				bp_pick = u
		if bp_pick.is_empty():
			for u in sim.units:
				if bp_pick.is_empty() or sim._eff_might(u) > sim._eff_might(bp_pick):
					bp_pick = u
		if bp_pick.is_empty():
			sim.pending_target = {}
		else:
			sim.resolve_target(s, int(bp_pick["uid"]))
		return
	if kind == "buff_debuff_minus":
		var bm_pick: Dictionary = {}
		for u in sim.units:
			if int(u["uid"]) == src_uid:
				continue
			if int(u["side"]) == s:
				continue
			if bm_pick.is_empty() or sim._eff_might(u) > sim._eff_might(bm_pick):
				bm_pick = u
		if bm_pick.is_empty():
			for u in sim.units:
				if int(u["uid"]) == src_uid:
					continue
				if bm_pick.is_empty() or sim._eff_might(u) < sim._eff_might(bm_pick):
					bm_pick = u
		if bm_pick.is_empty():
			sim.pending_target = {}
		else:
			sim.resolve_target(s, int(bm_pick["uid"]))
		return
	# 轮回绝境：AI 在两段里都选「能击杀敌方、且友方尽量存活」的最优一对。
	if kind == "gear_copy_pick":
		var gc_pick: Dictionary = {}
		for gc_o in sim.pending_target_candidates(s):
			var gc_u: Dictionary = gc_o as Dictionary
			if gc_pick.is_empty() or sim._eff_might(gc_u) > sim._eff_might(gc_pick):
				gc_pick = gc_u
		if gc_pick.is_empty():
			sim.pending_target = {}
		else:
			sim.resolve_target(s, int(gc_pick["uid"]))
		return
	if kind == "rad_fight_enemy" or kind == "rad_fight_ally":
		var rf_best_u = sim._ai_rad_fight_pick(s, kind, src_uid)
		if rf_best_u.is_empty():
			sim.pending_target = {}
		else:
			sim.resolve_target(s, int(rf_best_u["uid"]))
		return
	# 驭风而行：先挑一名可移动的友方单位，再挑落点（优先开战格）
	if kind == "move_ready":
		var pick_m: Dictionary = {}
		var best_m := -1
		for u in sim.units:
			if int(u["side"]) != s or sim.effect_move_cells(int(u["uid"])).is_empty():
				continue
			if sim._eff_might(u) > best_m:
				best_m = sim._eff_might(u)
				pick_m = u
		# 皎月套：彗 + 手里有单位可弃时，驭风优先给彗再动一次（+3[S] 可叠），
		# 不要只按当前战力把它让给控潮者/其他单位。
		var comet_u = sim._ai_comet_combo_pick(s)
		if not comet_u.is_empty() \
				and (pick_m.is_empty() or float(sim._eff_might(comet_u)) + 3.0 >= float(best_m)):
			pick_m = comet_u
		# 没有彗 combo 时，皎月 3 费英雄（黛安娜）优先于控潮者等普通单位：
		# 她进场/移动能触发法术对决洞察，且是这套的核心单位。
		if comet_u.is_empty():
			var hc_m := String(sim.hero_for_side(s).get("id", ""))
			for u in sim.units:
				if int(u["side"]) != s or hc_m == "" or String(u.get("cid", "")) != hc_m:
					continue
				if sim.effect_move_cells(int(u["uid"])).is_empty():
					continue
				pick_m = u
				break
		if pick_m.is_empty():
			sim.pending_target = {}
			sim.log_line("「驭风而行」：没有可移动的友方单位 → 放弃", "sys")
		else:
			sim.resolve_target(s, int(pick_m["uid"]))
		return
	if kind == "rad_extra_unit_cost":
		# 破厄新生 / 时光交错：AI 选战力最低的友方单位作为代价。
		var re_opts: Array = sim.pending_target.get("options", [])
		if re_opts.is_empty():
			sim.pending_target = {}
			return
		var re_pick := 0
		var re_best := 1e9
		for i in range(re_opts.size()):
			var ru = sim.unit_by_id(int(re_opts[i]))
			if ru.is_empty():
				continue
			var rv := float(sim._eff_might(ru))
			if rv < re_best:
				re_best = rv
				re_pick = i
		sim.resolve_target_index(s, re_pick)
		return
	if kind == "move_dest":
		var md_cells = sim.effect_move_cells(int(sim.pending_target.get("src_uid", -1)))
		if md_cells.is_empty():
			sim.pending_target = {}
			sim.log_line("移动效果：没有合法落点 → 放弃", "sys")
			sim.changed.emit()
		else:
			var md_enemy := bool(sim.pending_target.get("enemy_move", false))
			var pc: Dictionary = md_cells[0]
			if md_enemy:
				# 强制移动敌方单位：优先不引发战斗的落点（基地 / 空场）。
				for t in md_cells:
					if not bool(t.get("attack", false)):
						pc = t
						break
			else:
				var picked := false
				# 皎月 3 费英雄：优先落到「不引发战斗」的战场，先拿分再回基地，
				# 不要为了打一架把核心英雄送进敌方战场。
				var md_src = sim.unit_by_id(int(sim.pending_target.get("src_uid", -1)))
				var hero_cid_md := String(sim.hero_for_side(s).get("id", ""))
				if not md_src.is_empty() and hero_cid_md != "" \
						and String(md_src.get("cid", "")) == hero_cid_md:
					for t in md_cells:
						if sim.bf_of(int(t["c"]), int(t["r"])) >= 0 and not bool(t.get("attack", false)):
							pc = t
							picked = true
							break
				if not picked:
					for t in md_cells:
						if bool(t.get("attack", false)):
							pc = t
							picked = true
							break
				if not picked:
					# 没有可开战的格子时，优先留在另一处战场，而不是默认回基地
					# （驭风而行 / 彗 combo 需要把单位挪到「隔壁战场」）。
					for t in md_cells:
						if sim.bf_of(int(t["c"]), int(t["r"])) >= 0:
							pc = t
							break
			sim.resolve_move_dest(s, int(pc["c"]), int(pc["r"]))
		return
	# 通用「选择一个效果」：AI 按 auto_pick 选择（默认第一项）
	if kind == "spell_mode":
		var sm_opts: Array = sim.pending_target.get("options", [])
		if sm_opts.is_empty():
			sim.pending_target = {}
			return
		var ai_sel := clampi(int(sim.pending_target.get("auto_pick", 0)), 0, sm_opts.size() - 1)
		sim.resolve_target_index(s, ai_sel)
		return
	# 回音击：战场索引 → 最强友方单位
	if kind == "echo_bf":
		var eopts: Array = sim.pending_target.get("options", [])
		if eopts.is_empty():
			sim.pending_target = {}
		else:
			sim.resolve_target_index(s, 0)
		return
	if kind == "echo_unit":
		var euopts: Array = sim.pending_target.get("options", [])
		if euopts.is_empty():
			sim.pending_target = {}
			return
		var eui := 0
		var eubest := -1
		for i in range(euopts.size()):
			var eu2 = sim.unit_by_id(int(euopts[i]))
			if not eu2.is_empty() and sim._eff_might(eu2) > eubest:
				eubest = sim._eff_might(eu2)
				eui = i
		sim.resolve_target_index(s, eui)
		return
	# 飓风席卷：AI 为自己选择弹走对方最强战场单位；没有则放弃
	if kind == "bounce_choice":
		var bp = sim._ai_bounce_pick(s)
		if bp.is_empty():
			sim.cancel_target(s)
		else:
			sim.resolve_target(s, int(bp["uid"]))
		return
	# 蚀魂夜：优先挑「付得起符能」里法力费用最高的一名单位
	if kind == "trash_play_power":
		var opts5: Array = sim.pending_target.get("options", [])
		var pick5 := -1
		var best_e5 := -1
		for i5 in range(opts5.size()):
			var cd5: Dictionary = sim.cards.get(String(opts5[i5]), {})
			var pw5 := int(cd5.get("power", 0))
			if pw5 > 0 and sim.field_runes_of(s, sim.domain_key_of(cd5)) < pw5:
				continue
			var e5 := int(cd5.get("energy", 0))
			if e5 > best_e5:
				best_e5 = e5
				pick5 = i5
		if pick5 >= 0:
			sim.resolve_target_index(s, pick5)
		else:
			sim.pending_target = {}
			sim.log_line("「蚀魂夜」：没有支付得起符能的废牌堆单位 → 放弃", "sys")
		return
	# SFD 装备选择：摧毁优先敌方装备；召回优先己方未装配装备；取放优先己方装备
	if kind in ["destroy_gear_draw2", "return_gear_hand", "attach_or_detach_draw",
			"gear_strip", "jes_free_gear"]:
		var gopts: Array = sim.pending_target.get("options", [])
		var guids_a: Array = sim.pending_target.get("option_uids", [])
		if gopts.is_empty():
			sim.pending_target = {}
			return
		var pick_g := 0
		for i in range(guids_a.size()):
			var gg = sim._gear_by_uid(int(guids_a[i]))
			if gg.is_empty():
				continue
			if kind == "destroy_gear_draw2" and int(gg["side"]) != s:
				pick_g = i
				break
			if kind == "return_gear_hand" and int(gg["side"]) == s \
					and int(gg.get("host_uid", -1)) < 0:
				pick_g = i
				break
			if kind == "attach_or_detach_draw" and int(gg["side"]) == s:
				pick_g = i
				break
		sim.resolve_target_index(s, pick_g)
		return
	# 受诅咒的石棺：AI 只从「付得起全额费用」的放逐单位里挑费用最高的一名
	if kind == "exile_play_unit":
		var eo: Array = sim.pending_target.get("options", [])
		var ebest := -1
		var ebest_e := -1
		for ei2 in range(eo.size()):
			var ec2: Dictionary = sim.cards.get(String(eo[ei2]), {})
			if ec2.is_empty():
				continue
			var e_cost2 := {"energy": int(ec2.get("energy", 0)),
				"power": int(ec2.get("power", 0)),
				"domain": String(ec2.get("power_domain", ""))}
			if not sim._cost_affordable(s, e_cost2):
				continue
			var ee2 := int(ec2.get("energy", 0))
			if ee2 > ebest_e:
				ebest_e = ee2
				ebest = ei2
		if ebest >= 0:
			sim.resolve_target_index(s, ebest)
		else:
			sim.pending_target = {}
			sim.log_line("「受诅咒的石棺」：没有支付得起费用的被放逐单位 → 放弃", "sys")
		return
	# 看顶 N 张选 1：有符合条件的牌就挑费用最高的，没有就走「全部回收」哨兵
	# （idx = options.size()），不能直接清空待决把牌留在牌库顶。
	if kind == "peek_pick":
		var pp_opts: Array = sim.pending_target.get("options", [])
		var pp_i := 0
		var pp_best := -1
		for pp_j in range(pp_opts.size()):
			var pp_e := int((sim.cards.get(String(pp_opts[pp_j]), {}) as Dictionary)
				.get("energy", 0))
			if pp_e > pp_best:
				pp_best = pp_e
				pp_i = pp_j
		sim.resolve_target_index(s, pp_i)
		return
	# 选牌类：AI/无头按「牌值」挑一张。艾希放逐对手手牌时取对手视角
	# ai_discard_value 最高的一张（效果强度 + 卡组核心度），不再只看费用。
	if kind in ["trash_to_hand", "trash_recycle_buff", "enemy_hand_pick",
			"enemy_hand_recycle", "discard_damage", "peek_pick_trash",
			"trash_to_hand_any"]:
		var opts: Array = sim.pending_target.get("options", [])
		if opts.is_empty():
			sim.pending_target = {}
			return
		var best_i := 0
		var best_v := -1.0e30
		var hand_pick := kind == "enemy_hand_pick"
		var pick_owner := int(sim.pending_target.get("foe", 1 - s))
		for i in range(opts.size()):
			var ocid := String(opts[i])
			var v = sim.ai_discard_value(pick_owner, ocid) if hand_pick \
				else float(int((sim.cards.get(ocid, {}) as Dictionary).get("energy", 0)))
			if v > best_v:
				best_v = v
				best_i = i
		sim.resolve_target_index(s, best_i)
		return
	# ---------- 「可以选择」：AI / 无头回归的自动决策，保证流程不卡死 ----------
	var c_opts: Array = sim.pending_target.get("options", [])
	if kind == "rad_pick":
		# 单位候选按效果取向选：增益/设定战力挑己方，伤害/减益挑敌方。
		# 旧实现一律选第 1 项，战报里出现过 AI 用「战前仪式」给我方诱人仙灵 +2。
		if String(sim.pending_target.get("pick_kind", "")) == "unit" and not c_opts.is_empty():
			var rp_i = sim._ai_rad_unit_pick(s, c_opts,
				sim.pending_target.get("op", {}) as Dictionary)
			if rp_i >= 0:
				sim.resolve_target_index(s, rp_i)
				return
		# 其余（模式 / 装备 / 选牌 / 战场）沿用取第一项。
		if c_opts.is_empty():
			sim.pending_target = {}
		else:
			sim.resolve_target_index(s, 0)
		return
	if kind == "pick_unit_move":
		# 提灯亚龙：AI 优先移动战力最高的指定单位（与原自动行为一致）
		var pm_best := -1
		var pm_bi := 0
		for pm_i in range(c_opts.size()):
			var pm_t = sim.unit_by_id(int(c_opts[pm_i]))
			if not pm_t.is_empty() and sim._eff_might(pm_t) > pm_best:
				pm_best = sim._eff_might(pm_t)
				pm_bi = pm_i
		if c_opts.is_empty():
			sim.pending_target = {}
		else:
			sim.resolve_target_index(s, pm_bi)
		return
	if kind == "pick_free_unit":
		# 易位法师：AI 选战力最高（但低于上限）的免费单位
		var pf_best := -1
		var pf_bi := 0
		for pf_i in range(c_opts.size()):
			var pf_m := int((sim.cards.get(String(c_opts[pf_i]), {}) as Dictionary).get("might", 0))
			if pf_m > pf_best:
				pf_best = pf_m
				pf_bi = pf_i
		if c_opts.is_empty():
			sim.pending_target = {}
		else:
			sim.resolve_target_index(s, pf_bi)
		return
	if kind == "pick_gear_destroy":
		# 吉格斯：AI 摧毁法力费用最低的装备（代价最小）
		var pg_best := 999999
		var pg_bi := 0
		for pg_i in range(c_opts.size()):
			var pg_g = sim.gear_by_uid(int(c_opts[pg_i]))
			var pg_e := int((pg_g.get("card", {}) as Dictionary).get("energy", 0))
			if pg_e < pg_best:
				pg_best = pg_e
				pg_bi = pg_i
		if c_opts.is_empty():
			sim.pending_target = {}
			if not sim.pending_attack.is_empty():
				sim._finish_pending_attack()
		else:
			sim.resolve_target_index(s, pg_bi)
		return
	if kind == "pick_revealed_play":
		if c_opts.is_empty():
			sim.pending_target = {}
		else:
			sim.resolve_target_index(s, 0)
		return
	# 声明式效果流程的浮层：AI / 无头回归自动选第一项，绝不把浮层挂死。
	if kind == "flow_pick":
		if c_opts.is_empty():
			sim.pending_target = {}
		else:
			sim.resolve_target_index(s, 0)
		return
	# ---------- RAD（辉耀群星）新增 kind 的自动选目标 ----------
	if kind == "retreat_bf":
		# 禁军之墙：选友方单位最多的一处战场（原型按全选撤回）。
		var ropts: Array = sim.pending_target.get("options", [])
		if ropts.is_empty():
			sim.pending_target = {}
			return
		var ri := 0
		var rbest := -1
		for i in range(ropts.size()):
			var rc = sim.units_in_bf(s, int(ropts[i])).size()
			if rc > rbest:
				rbest = rc
				ri = i
		sim.resolve_target_index(s, ri)
		return
	if kind == "deploy_bf" or kind == "deploy_bomb" or kind == "bomb_count" \
			or kind == "enemy_bf":
		# 战场选择型：options 是战场下标（0=A / 1=B）。
		# 策略：优先敌方控制的战场（[部署] 装备放上去才有对抗价值；
		# 「炸弹」丢到敌方战场才能在对手据守时炸到人）。
		var bopts: Array = sim.pending_target.get("options", [])
		if bopts.is_empty():
			sim.pending_target = {}
			return
		var bi := 0
		var best_score := -999
		for i in range(bopts.size()):
			var bf_i := int(bopts[i])
			var sc := 0
			if sim.control[bf_i] == (1 - s):
				sc += 10
			elif sim.control[bf_i] == sim.NO_CTRL:
				sc += 5
			if kind == "bomb_count":
				# 回收自己的炸弹：选炸弹最多的战场
				sc += sim.bomb_count(s, bf_i) * 3
			if kind == "deploy_bomb":
				# 炸弹：敌方单位多的战场价值更高
				sc += sim.units_in_bf(1 - s, bf_i).size() * 2
			if sc > best_score:
				best_score = sc
				bi = i
		sim.resolve_target_index(s, bi)
		return
	if kind == "showoff":
		# [亮出]：AI 优先亮出手牌候选（不影响场面），没有手牌候选才挑场上对象
		var sopts: Array = sim.pending_target.get("options", [])
		if sopts.is_empty():
			sim.pending_target = {}
			return
		var si := 0
		for i in range(sopts.size()):
			var od: Dictionary = sopts[i] as Dictionary
			if String(od.get("where", "")) == "hand":
				si = i
				break
		sim.resolve_target_index(s, si)
		return
	var vex_after_uid := int(sim.pending_target.get("vex_after_uid", -1))
	var extra := {"n": int(sim.pending_target.get("n", 0)),
		"src_cid": String(sim.pending_target.get("cid", "")),
		# 暗刃：摧毁后由该单位的控制者抽 N 张
		"draw_owner": int(sim.pending_target.get("draw_owner", 0)),
		"bf": int(sim.pending_target.get("bf", -1)),
		"spell": bool(sim.pending_target.get("spell", false)),
		"bf_only": bool(sim.pending_target.get("bf_only", false)),
		# 透体圣光：只有第一发限战场，第二发（另一名单位）含基地。
		"bf_only_first": bool(sim.pending_target.get("bf_only_first", false)),
		"base_only": bool(sim.pending_target.get("base_only", false)),
		"n_if_attacker": int(sim.pending_target.get("n_if_attacker", 0)),
		"max_might": int(sim.pending_target.get("max_might", 0)),
		"draw_on_kill": bool(sim.pending_target.get("draw_on_kill", false)),
		"banish_on_kill": bool(sim.pending_target.get("banish_on_kill", false)),
		"channel_on_kill": bool(sim.pending_target.get("channel_on_kill", false)),
		"coin_on_kill": bool(sim.pending_target.get("coin_on_kill", false)),
		"then_move_ally": bool(sim.pending_target.get("then_move_ally", false)),
		"n_empowered": int(sim.pending_target.get("n_empowered", 0)),
		"solo_extra": int(sim.pending_target.get("solo_extra", 0)),
		"exclude_tag": String(sim.pending_target.get("exclude_tag", "")),
		"scope": String(sim.pending_target.get("scope", "any")),
		"allow_base": bool(sim.pending_target.get("allow_base", false)),
		"domain": String(sim.pending_target.get("domain", "")),
		"unless_draw": int(sim.pending_target.get("unless_draw", 0)),
		"shots": int(sim.pending_target.get("shots", 1)),
		"exclude_uid": int(sim.pending_target.get("exclude_uid", -1)),
		"exclude_prev": bool(sim.pending_target.get("exclude_prev", false)),
		"same_loc": bool(sim.pending_target.get("same_loc", false)),
		"same_loc_uid": int(sim.pending_target.get("same_loc_uid", -1)),
		"floor": int(sim.pending_target.get("floor", 0)),
		"bounce_if_stunned": bool(sim.pending_target.get("bounce_if_stunned", false)),
		"splash_n": int(sim.pending_target.get("splash_n", 0)),
		"splash_same_bf": bool(sim.pending_target.get("splash_same_bf", false)),
		"pay_power": int(sim.pending_target.get("pay_power", 0)),
		"coin_if_enemy": int(sim.pending_target.get("coin_if_enemy", 0)),
		"coin_if_own": int(sim.pending_target.get("coin_if_own", 0)),
		"echo_again": echo_again,
		"then_predict": bool(sim.pending_target.get("then_predict", false)),
		"then_predict_n": int(sim.pending_target.get("then_predict_n", 1)),
		"chosen": (sim.pending_target.get("chosen", []) as Array).duplicate(),
		"multi_spec": sim.pending_target.duplicate(true)}
	# 811.1.d.2：翻开[待命]时的目标必须落在原待命战场；选到别的战场直接落空，
	# 不能靠自动选目标绕过规则。
	var only_bf_auto := int(sim.pending_target.get("only_bf", -2))
	sim.pending_target = {}
	var pick: Dictionary = {}
	if kind == "swap":
		# 控潮者：皎月这套优先与彗换位（触发彗移动 → 弃单位 +3[S]）；
		# 其他情况仍选「在其他位置」战力最高的合法友方。
		var combo_sw = sim._ai_comet_swap_pick(s, src_uid)
		if not combo_sw.is_empty():
			pick = combo_sw
		else:
			var sw_src = sim.unit_by_id(src_uid)
			var sw_src_loc = sim.loc_of(sw_src) if not sw_src.is_empty() else ""
			var best_v := -1.0
			for u in sim.units:
				if int(u["side"]) != s or int(u["uid"]) == src_uid:
					continue
				if sim.loc_of(u) == sw_src_loc:
					continue
				var v := float(int(sim._base_card_might(u)))
				if v > best_v:
					best_v = v
					pick = u
	elif kind == "ready_unit":
		var ru_best := -1.0
		for u in sim.units:
			if int(u["side"]) != s or int(u["uid"]) == src_uid:
				continue
			if not bool(u.get("exhausted", false)):
				continue
			var rv := float(int(sim._base_card_might(u)))
			if rv > ru_best:
				ru_best = rv
				pick = u
	elif kind == "grant_gain_unit":
		var gg_ch: Array = sim.pending_target.get("chosen", [])
		var gg_self2 = sim.unit_by_id(src_uid)
		var gg_bf2 = sim.bf_of(int(gg_self2.get("col", -1)), int(gg_self2.get("row", -1))) \
			if not gg_self2.is_empty() else -1
		var gg_best := -1.0
		for u in sim.units:
			if int(u["side"]) != s or int(u["uid"]) == src_uid or gg_ch.has(int(u["uid"])):
				continue
			if bool(sim.pending_target.get("exclude_self", false)) and int(u["uid"]) == src_uid:
				continue
			if bool(sim.pending_target.get("here", false)) \
					and sim.bf_of(int(u["col"]), int(u["row"])) != gg_bf2:
				continue
			var gv := float(int(sim._base_card_might(u)))
			if gv > gg_best:
				gg_best = gv
				pick = u
	elif kind == "mutual_damage" or (kind == "pull_enemy_here"):
		var md_best := -1.0
		# 猛龙摆尾第二段：exclude_uid 可能在链重入时丢失，src_uid（被移动者）恒在，一并排除。
		var md_exclude := int(sim.pending_target.get("exclude_uid", -1))
		var md_src_ex := src_uid if kind == "mutual_damage" else -1
		var md_same_uid := int(sim.pending_target.get("same_loc_uid", -1))
		var md_same_unit = sim.unit_by_id(md_same_uid)
		for u in sim.units:
			if int(u["side"]) == s:
				continue
			if int(u["uid"]) == md_exclude or int(u["uid"]) == md_src_ex:
				continue
			# 猛龙摆尾：第二目标必须与被移动者在同一位置。
			if not md_same_unit.is_empty() and sim.loc_of(u) != sim.loc_of(md_same_unit):
				continue
			if kind == "pull_enemy_here" and sim.bf_of(int(u["col"]), int(u["row"])) \
					== int(sim.pending_target.get("bf", -2)):
				continue
			var mv := float(int(sim._base_card_might(u)))
			if mv > md_best:
				md_best = mv
				pick = u
	elif kind == "buff_s" or kind == "buff_s_stun_here" \
			or kind == "buff_s_untargetable" or kind == "assault_s":
		# AI 自动选增益目标：优先「正在交战的战场」上的友方（本回合的 +S 只有
		# 那里能兑现），同档再取战力最高。旧实现无条件选战力最高，会把 buff
		# 送给基地里休眠的大单位（战报 2026-11-19 T3：先打再问落到基地的易）。
		var best_v := -1.0
		for u in sim.units:
			if int(u["side"]) == s and int(u["uid"]) != src_uid:
				if bool(sim.pending_target.get("ven040", false)) \
						and not sim._ven040_target_ok(s, u):
					continue
				var v := float(int(sim._base_card_might(u)))
				var ub = sim.bf_of(int(u["col"]), int(u["row"]))
				if not bool(u.get("exhausted", false)) and ub >= 0 \
						and not sim.units_in_bf(1 - s, ub).is_empty():
					v += 100.0
				if v > best_v:
					best_v = v
					pick = u
	elif kind == "buff_s_per_enemy":
		# 矢志不退：选敌方单位最多的战场里最强的友方
		var best_bv := -1.0
		for u in sim.units:
			if int(u["side"]) != s:
				continue
			var bfu = sim.bf_of(int(u["col"]), int(u["row"]))
			if bfu == -1:
				continue
			var v := float(int(sim._base_card_might(u)) + sim.units_in_bf(1 - s, bfu).size() * 10)
			if v > best_bv:
				best_bv = v
				pick = u
	elif kind == "bounce_friendly_then_enemy":
		var best_fv := -1.0
		for u in sim.units:
			if int(u["side"]) != s or int(u["uid"]) == src_uid:
				continue
			if sim.bf_of(int(u["col"]), int(u["row"])) == -1:
				continue
			if float(int(sim._base_card_might(u))) > best_fv:
				best_fv = float(int(sim._base_card_might(u)))
				pick = u
	elif kind == "bounce_enemy_partner":
		var best_ev := -1.0
		for u in sim.units:
			if int(u["side"]) == s or sim.bf_of(int(u["col"]), int(u["row"])) == -1:
				continue
			if float(int(sim._base_card_might(u))) > best_ev:
				best_ev = float(int(sim._base_card_might(u)))
				pick = u
	elif kind == "set_base":
		# 龙化：优先己方战力最高的单位（把基础战力设为 5 的收益最大）
		var best_sv := -1.0
		for u in sim.units:
			if int(u["side"]) != s:
				continue
			var sv := float(sim._eff_might(u))
			if sv > best_sv:
				best_sv = sv
				pick = u
	elif kind == "destroy_below_ally":
		# 公开处刑：优先己方战力最高的单位作为参照
		var best_av := -1.0
		for u in sim.units:
			if int(u["side"]) != s:
				continue
			var av := float(sim._eff_might(u))
			if av > best_av:
				best_av = av
				pick = u
	elif kind == "destroy_unit":
		# 摧毁：优先战力最高的合法敌方单位（[法盾] 挡下则顺延）
		var cands_ds: Array = []
		for u in sim.units:
			if String(extra.get("scope", "any")) == "enemy" and int(u["side"]) == s:
				continue
			if String(extra.get("scope", "any")) == "own" and int(u["side"]) != s:
				continue
			if bool(extra.get("bf_only", false)) \
					and sim.bf_of(int(u["col"]), int(u["row"])) == -1:
				continue
			var req_dom_a := String(extra.get("domain", ""))
			if req_dom_a != "" and not sim.card_has_domain(u.get("card", {}), req_dom_a):
				continue
			var mm := int(extra.get("max_might", 0))
			if mm > 0 and sim._eff_might(u) > mm:
				continue
			cands_ds.append(u)
		# 「任意单位」时优先摧毁敌方：先按敌我、再按战力降序
		cands_ds.sort_custom(func(a, b):
			var ae := 0 if int(a["side"]) != s else 1
			var be := 0 if int(b["side"]) != s else 1
			if ae != be:
				return ae < be
			return int(sim._base_card_might(a)) > int(sim._base_card_might(b)))
		for u in cands_ds:
			if sim.shield_ok(s, u):
				pick = u
				break
	elif kind == "move_enemy_own_bf":
		# 影缚：优先移走敌方最强战场单位（[法盾] 挡下则顺延）
		var cands_mv2: Array = []
		for u in sim.units:
			if int(u["side"]) != s and sim.bf_of(int(u["col"]), int(u["row"])) != -1:
				cands_mv2.append(u)
		cands_mv2.sort_custom(func(a, b): return sim._eff_might(a) > sim._eff_might(b))
		for u in cands_mv2:
			if sim.shield_ok(s, u):
				pick = u
				break
	elif kind == "move_mutual_first":
		# 猛龙摆尾第一段：优先移走敌方最强战场单位（[法盾] 挡下则顺延）
		var cands_mmf: Array = []
		for u in sim.units:
			if int(u["side"]) != s and sim.bf_of(int(u["col"]), int(u["row"])) != -1:
				cands_mmf.append(u)
		cands_mmf.sort_custom(func(a, b): return sim._eff_might(a) > sim._eff_might(b))
		for u in cands_mmf:
			if sim.shield_ok(s, u):
				pick = u
				break
	elif kind == "prevent_damage" or kind == "prevent_next_d":
		# 气合盾 / 反击风暴：优先保护己方最强单位
		var best_pv := -1.0
		for u in sim.units:
			if int(u["side"]) == s and float(sim._eff_might(u)) > best_pv:
				best_pv = float(sim._eff_might(u))
				pick = u
	elif kind == "equipped_strike":
		# 击倒：优先敌方最强单位（[法盾] 挡下则顺延）
		var cands_es: Array = []
		for u in sim.units:
			if int(u["side"]) == s:
				continue
			cands_es.append(u)
		cands_es.sort_custom(func(a, b): return sim._eff_might(a) > sim._eff_might(b))
		for u in cands_es:
			if sim.shield_ok(s, u):
				pick = u
				break
	elif kind == "steal_temp":
		# 恶意收购：优先敌方最强战场单位
		var cands_st: Array = []
		for u in sim.units:
			if int(u["side"]) != s and sim.bf_of(int(u["col"]), int(u["row"])) != -1:
				cands_st.append(u)
		cands_st.sort_custom(func(a, b): return sim._eff_might(a) > sim._eff_might(b))
		for u in cands_st:
			if sim.shield_ok(s, u):
				pick = u
				break
	elif kind == "temp_empower_up":
		# 念化盈虚：优先强化己方最强单位
		var best_te := -1.0
		for u in sim.units:
			if int(u["side"]) == s and float(sim._eff_might(u)) > best_te:
				best_te = float(sim._eff_might(u))
				pick = u
	elif kind == "temp_empower_down":
		# 念化盈虚：优先解除敌方最强已强化单位
		var best_td := -1.0
		for u in sim.units:
			if int(u["side"]) != s and sim.is_empowered(u) and float(sim._eff_might(u)) > best_td:
				best_td = float(sim._eff_might(u))
				pick = u
	elif kind == "double_might":
		# 终极统治：翻倍收益优先给「正在交战」的友方，其次才是最强单位
		# （与 _ai_spell_action 的施放条件一致：没有交战单位时它不会打这张牌）。
		var best_dm := -1.0
		for u in sim.units:
			if int(u["side"]) != s:
				continue
			var dmv := float(sim._eff_might(u))
			var ub_dm = sim.bf_of(int(u["col"]), int(u["row"]))
			if not bool(u.get("exhausted", false)) and ub_dm >= 0 \
					and not sim.units_in_bf(1 - s, ub_dm).is_empty():
				dmv += 100.0
			if dmv > best_dm:
				best_dm = dmv
				pick = u
	elif kind == "strip_destroy":
		# 血戮：优先能摧毁的最强敌方单位（战力 ≤ 上限）
		var cands_sd: Array = []
		for u in sim.units:
			if int(u["side"]) == s:
				continue
			cands_sd.append(u)
		var mm_sd2 := int(extra.get("max_might", 3))
		cands_sd.sort_custom(func(a, b):
			var a_ok := 1 if sim._eff_might(a) <= mm_sd2 else 0
			var b_ok := 1 if sim._eff_might(b) <= mm_sd2 else 0
			if a_ok != b_ok:
				return a_ok > b_ok
			return sim._eff_might(a) > sim._eff_might(b))
		for u in cands_sd:
			if sim.shield_ok(s, u):
				pick = u
				break
	elif kind == "banish_or_bounce":
		# 风灵瞬转：优先战场上的敌方单位，能放逐的优先
		var cands_bb: Array = []
		for u in sim.units:
			if int(u["side"]) == s or sim.bf_of(int(u["col"]), int(u["row"])) == -1:
				continue
			cands_bb.append(u)
		var mm_bb2 := int(extra.get("max_might", 3))
		cands_bb.sort_custom(func(a, b):
			var a_ok := 1 if sim._eff_might(a) <= mm_bb2 else 0
			var b_ok := 1 if sim._eff_might(b) <= mm_bb2 else 0
			if a_ok != b_ok:
				return a_ok > b_ok
			return sim._eff_might(a) > sim._eff_might(b))
		for u in cands_bb:
			if sim.shield_ok(s, u):
				pick = u
				break
	elif kind == "disarm":
		# RAD [缴械]：AI 选此处战力最高的敌方单位（削弱对手最强单位收益最大）
		var cands_dis: Array = sim.units_in_bf(1 - s, int(extra.get("bf", -1)))
		cands_dis.sort_custom(func(a, b): return int(sim._base_card_might(a)) > int(sim._base_card_might(b)))
		if not cands_dis.is_empty():
			pick = cands_dis[0]
	elif kind == "spell_damage_multi":
		# 星落等多段伤害：优先能击杀的目标，且先杀低战力小单位（清小怪 / 破中娅）；
		# 没有可击杀目标时再按战力最高磨血。中娅把首个目标召回后，第二发仍能
		# 选中它（伤害已清零、中娅已摧毁）补掉这个小怪。
		var md_n := int(extra.get("n", 0))
		var md_chosen: Array = extra.get("chosen", [])
		var md_cands: Array = []
		for u in sim.units:
			if int(u["side"]) == s:
				continue
			if int(u["uid"]) == int(extra.get("exclude_uid", -1)):
				continue
			if bool(extra.get("exclude_prev", false)) and md_chosen.has(int(u["uid"])):
				continue
			if bool(extra.get("bf_only", false)) and sim.bf_of(int(u["col"]), int(u["row"])) == -1:
				continue
			if bool(extra.get("base_only", false)) and sim.bf_of(int(u["col"]), int(u["row"])) != -1:
				continue
			md_cands.append(u)
		md_cands.sort_custom(func(a, b):
			var a_kill = int(a.get("damage", 0)) + md_n >= sim._eff_might(a)
			var b_kill = int(b.get("damage", 0)) + md_n >= sim._eff_might(b)
			if a_kill != b_kill:
				return a_kill
			if a_kill:
				return sim._eff_might(a) < sim._eff_might(b)
			return sim._eff_might(a) > sim._eff_might(b))
		for u in md_cands:
			if sim.shield_ok(s, u):
				pick = u
				break
	elif kind == "spell_damage" or kind == "steal" or kind == "fleeting":
		# 法术伤害 / 夺取 / 瞬息：优先沿用 AI 主阶段计划的目标（例如伤害法术
		# 只挑「这一发能打死」的单位）；没有计划 / 计划目标已失效才按敌方最强。
		# 旧行为无条件重选「战力最高」，把计划杀 2[S] 小怪的射线改去打 4[S] 大怪，
		# 伤害不致死、回合结束又清零 → 整张牌空放（2026-11-21 战报）。
		var cands_d: Array = []
		var chosen_d: Array = extra.get("chosen", [])
		for u in sim.units:
			if int(u["side"]) == s:
				continue
			if int(u["uid"]) == int(extra.get("exclude_uid", -1)):
				continue
			if bool(extra.get("exclude_prev", false)) and chosen_d.has(int(u["uid"])):
				continue
			if bool(extra.get("bf_only", false)) and sim.bf_of(int(u["col"]), int(u["row"])) == -1:
				continue
			if bool(extra.get("base_only", false)) and sim.bf_of(int(u["col"]), int(u["row"])) != -1:
				continue
			cands_d.append(u)
		var hint_d = sim._ai_hint_pick(s, kind, extra, sim.ai_target_hint)
		if hint_d >= 0:
			for u in cands_d:
				if int(u["uid"]) == hint_d:
					pick = u
					break
		if pick.is_empty():
			cands_d.sort_custom(func(a, b):
				# 瞬息：已经带 [瞬息] 的单位再贴一次是空放 → 先挑没带瞬息的目标
				if kind == "fleeting":
					var af := 1 if bool(a.get("fleeting", false)) else 0
					var bf2 := 1 if bool(b.get("fleeting", false)) else 0
					if af != bf2:
						return af < bf2
				return int(sim._base_card_might(a)) > int(sim._base_card_might(b)))
			for u in cands_d:
				if sim.shield_ok(s, u):
					pick = u
					break
	elif kind == "reveal_dmg" or kind == "reveal_stun":
		# 崔斯特分支：优先选此处战力最高的敌方单位（[法盾] 挡下则顺延）
		var cands2: Array = sim.units_in_bf(1 - s, int(extra.get("bf", -1)))
		cands2.sort_custom(func(a, b): return int(sim._base_card_might(a)) > int(sim._base_card_might(b)))
		for u in cands2:
			if sim.shield_ok(s, u):
				pick = u
				break
	elif kind == "move_base" or kind == "bounce":
		var cands: Array = []
		var mm_a := int(extra.get("max_might", 0))
		for u in sim.units:
			if sim.bf_of(int(u["col"]), int(u["row"])) != -1 and int(u["uid"]) != src_uid:
				if mm_a > 0 and sim._eff_might(u) > mm_a:
					continue
				cands.append(u)
		cands.sort_custom(func(a, b):
			var ae := 1 if int(a["side"]) != s else 0
			var be := 1 if int(b["side"]) != s else 0
			if ae != be:
				return ae > be
			return int(sim._base_card_might(a)) > int(sim._base_card_might(b)))
		for u in cands:
			if sim.shield_ok(s, u):
				pick = u
				break
	elif kind == "debuff_s" or kind == "stun_s":
		# 减益 / 眩晕：按 scope 选合法单位（默认敌方）。
		# scope=any 时仍优先敌方，避免 AI 给自己人上减益 / 眩晕。
		var sc_ds := String(extra.get("scope", "enemy"))
		var cands_ds2: Array = []
		for u in sim.units:
			if sc_ds == "enemy" and int(u["side"]) == s:
				continue
			if sc_ds == "own" and int(u["side"]) != s:
				continue
			if int(u["side"]) != s and sim._untargetable_by_enemy(u):
				continue
			if bool(extra.get("bf_only", false)) \
					and sim.bf_of(int(u["col"]), int(u["row"])) == -1:
				continue
			cands_ds2.append(u)
		cands_ds2.sort_custom(func(a, b):
			var ae := 1 if int(a["side"]) != s else 0
			var be := 1 if int(b["side"]) != s else 0
			if ae != be:
				return ae > be
			return int(sim._base_card_might(a)) > int(sim._base_card_might(b)))
		if not cands_ds2.is_empty():
			pick = cands_ds2[0]
	elif kind == "to_deck_unit" or kind == "move_enemy_base_draw_solo":
		# 持卫的裁决 / 隔绝：取战力最高的敌方战场单位
		var cands_td: Array = []
		for u in sim.units:
			if int(u["side"]) == s or sim.bf_of(int(u["col"]), int(u["row"])) == -1:
				continue
			cands_td.append(u)
		cands_td.sort_custom(func(a, b): return int(sim._base_card_might(a)) > int(sim._base_card_might(b)))
		if not cands_td.is_empty():
			pick = cands_td[0]
	elif kind == "fleeting_own_draw":
		# 暗影的召唤：取战力最高的未拥有 [瞬息] 的友方单位
		var cands_fg: Array = []
		for u in sim.units:
			if int(u["side"]) != s or bool(u.get("fleeting", false)):
				continue
			cands_fg.append(u)
		cands_fg.sort_custom(func(a, b): return int(sim._base_card_might(a)) > int(sim._base_card_might(b)))
		if not cands_fg.is_empty():
			pick = cands_fg[0]
	elif kind == "move_unit":
		# 魅惑妖术 / 幽步：目标可以是基地或战场单位。
		var mv_scope2 := String(extra.get("scope", "any"))
		var mv_bf2 := bool(extra.get("bf_only", false))
		var mv_best := -1.0
		for u in sim.units:
			if mv_scope2 == "enemy" and int(u["side"]) == s:
				continue
			if mv_scope2 == "own" and int(u["side"]) != s:
				continue
			var ub_mv = sim.bf_of(int(u["col"]), int(u["row"]))
			if mv_bf2 and ub_mv < 0:
				continue
			var mv := float(sim._eff_might(u))
			if mv_scope2 == "enemy":
				if ub_mv >= 0:
					# 战场单位：优先移走对手控制点上的单位（拉回其基地最稳）。
					if int(sim.control[ub_mv]) == 1 - s:
						mv += 4.0
				else:
					# 基地单位：只有拖进我方战场能击杀时才值得，否则等于帮对手铺场。
					if sim._charm_kill_bf(s, u) < 0:
						continue
					mv += 2.0
			if mv > mv_best:
				mv_best = mv
				pick = u
	if not pick.is_empty() and only_bf_auto >= 0 \
			and sim.bf_of(int(pick["col"]), int(pick["row"])) != only_bf_auto:
		# 候选落在原待命战场之外 → 按规则不能选，视为本次效果落空。
		sim.log_line("  「%s」：待命目标只能选原待命战场上的单位 → 不指定" % [
			sim.card_name(String(extra.get("src_cid", "")))], "sys")
		pick = {}
	if not pick.is_empty():
		sim._do_target(s, kind, src_uid, int(pick["uid"]), extra)
	else:
		# 没有合法候选：必须清掉待决，否则结算链会永远等它（卡死「结算中」）。
		sim.log_line("待决目标没有合法候选 → 自动取消（%s）" % kind, "sys")
		sim.pending_target = {}
	if vex_after_uid >= 0:
		sim._on_unit_played_opp_triggers(s, vex_after_uid)
	if kind == "reveal_dmg" or kind == "reveal_stun":
		sim._finish_pending_attack()
	if echo_again:
		sim._schedule_echo_after_target(s, echo_cid)
	# 无交互路径的待决结算完成 → 若它来自链项（触发式技能），继续 340 收尾。
	sim._chain_tick()

