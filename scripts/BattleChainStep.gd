extends RefCounted
## BattleChainStep（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _chain_step(sim: Variant) -> bool:
	if sim.pick_chain.is_empty():
		return false
	var cs: int = int(sim.pick_chain.get("side", 0))
	# 链发起者：候选范围（ally/enemy/only_mine）全部按发起者视角算，
	# 只有「谁来做这次选择」可能被某一步的 decider 换人（战斗号令第 3 步）。
	var cs_owner: int = int(sim.pick_chain.get("owner", cs))
	var cs_steps: Array = sim.pick_chain.get("steps", [])
	var cs_i: int = int(sim.pick_chain.get("step", 0))
	# [等级6] 之类条件步骤：未达成时记 -1 直接跳过，不弹没有意义的浮层
	while cs_i < cs_steps.size():
		var cs_pre: Dictionary = cs_steps[cs_i] as Dictionary
		if cs_pre.has("require_xp") and int(sim.xp[cs]) < int(cs_pre["require_xp"]):
			(sim.pick_chain["choices"] as Array).append(-1)
			cs_i += 1
			continue
		break
	sim.pick_chain["step"] = cs_i
	if cs_i >= cs_steps.size():
		sim._chain_finish(cs)
		return true
	var cs_st: Dictionary = cs_steps[cs_i] as Dictionary
	var cs_pk: String = String(cs_st.get("kind", "unit"))
	var cs_scope: String = String(cs_st.get("scope", "ally"))
	var cs_opts: Array = []
	var cs_uids: Array = []
	var cs_exclude: Array = []
	var cs_first: int = -1
	# 只排除「前几步选过的单位」，战场下标（0/1）不能当成单位 uid 排除。
	var cs_choices: Array = sim.pick_chain.get("choices", [])
	for cs_ci in range(cs_choices.size()):
		var cs_cv: Variant = cs_choices[cs_ci]
		if typeof(cs_cv) != TYPE_INT or cs_ci >= cs_steps.size():
			continue
		var cs_prev_kind: String = String((cs_steps[cs_ci] as Dictionary).get("kind", ""))
		if cs_prev_kind in ["unit", "units_multi", "optional_unit"]:
			cs_exclude.append(int(cs_cv))
			if cs_first < 0:
				cs_first = int(cs_cv)
	if bool(cs_st.get("no_exclude", false)):
		cs_exclude = []
	match cs_pk:
		"unit", "units_multi", "optional_unit":
			if cs_pk == "optional_unit":
				cs_opts.append(-1)  # 「最多一名」→ 允许不移动任何单位
			for cs_u in sim.units:
				var cs_uid: int = int(cs_u["uid"])
				if cs_scope == "ally" and int(cs_u["side"]) != cs_owner:
					continue
				if cs_scope == "enemy" and int(cs_u["side"]) == cs_owner:
					continue
				if bool(cs_st.get("bf_only", false)) \
						and sim.bf_of(int(cs_u["col"]), int(cs_u["row"])) < 0:
					continue
				if bool(cs_st.get("in_base", false)) \
						and sim.bf_of(int(cs_u["col"]), int(cs_u["row"])) >= 0:
					continue
				if cs_exclude.has(cs_uid):
					continue
				if bool(cs_st.get("diff_pos_from_first", false)) and cs_first >= 0:
					var cs_fu: Dictionary = sim.unit_by_id(cs_first)
					if not cs_fu.is_empty() and int(cs_fu["col"]) == int(cs_u["col"]) \
							and int(cs_fu["row"]) == int(cs_u["row"]):
						continue
				if bool(cs_st.get("same_bf_as_first", false)) and cs_first >= 0:
					var cs_fb: Dictionary = sim.unit_by_id(cs_first)
					if not cs_fb.is_empty() \
							and sim.bf_of(int(cs_fb["col"]), int(cs_fb["row"])) \
								!= sim.bf_of(int(cs_u["col"]), int(cs_u["row"])):
						continue
				# 换换乐这类「同一处战场两名单位」的第一步：只把「该战场还有别的单位」
				# 的单位当候选。否则玩家先点到一个孤立单位，第二步无候选 → 整条链
				# 空放（战报里就是「选完第一名之后什么都没发生」）。
				if bool(cs_st.get("has_same_bf_partner", false)):
					var cs_pbf: Variant = sim.bf_of(int(cs_u["col"]), int(cs_u["row"]))
					if cs_pbf < 0:
						continue
					var cs_paired = false
					for cs_pu in sim.units:
						if int(cs_pu["uid"]) == cs_uid:
							continue
						if sim.bf_of(int(cs_pu["col"]), int(cs_pu["row"])) == cs_pbf:
							cs_paired = true
							break
					if not cs_paired:
						continue
				if cs_st.has("min_might") and sim._eff_might(cs_u) < int(cs_st["min_might"]):
					continue
				if cs_st.has("max_might") and sim._eff_might(cs_u) > int(cs_st["max_might"]):
					continue
				if bool(cs_st.get("with_gain", false)) and int(cs_u.get("gain", 0)) <= 0:
					continue
				if cs_st.has("bf_from_step"):
					var bfs_i = int(cs_st["bf_from_step"])
					if bfs_i >= 0 and bfs_i < cs_choices.size() \
							and typeof(cs_choices[bfs_i]) == TYPE_INT \
							and sim.bf_of(int(cs_u["col"]), int(cs_u["row"])) \
								!= int(cs_choices[bfs_i]):
						continue
				cs_opts.append(cs_uid)
				cs_uids.append(cs_uid)
		"bf":
			for cs_b in [0, 1]:
				if bool(cs_st.get("only_mine", false)) and int(sim.control[cs_b]) != cs_owner:
					continue
				if bool(cs_st.get("only_open", false)) and int(sim.control[cs_b]) != sim.NO_CTRL:
					continue
				if bool(cs_st.get("has_ally", false)) and sim.units_in_bf(cs_owner, cs_b).is_empty():
					continue
				cs_opts.append(int(cs_b))
		"move_loc":
			# 效果移动的落点（355.4.a）：不要求 [游走]，可回其基地 / 去任一其他战场。
			# unit_from_step = 前一步所选单位在 choices 里的下标。
			var ml_ref = int(cs_st.get("unit_from_step", -1))
			var ml_uid = -1
			if ml_ref >= 0 and ml_ref < cs_choices.size() \
					and typeof(cs_choices[ml_ref]) == TYPE_INT:
				ml_uid = int(cs_choices[ml_ref])
			var ml_u: Variant = sim.unit_by_id(ml_uid)
			if not ml_u.is_empty():
				for ml_p in sim.effect_move_locs(ml_uid):
					cs_opts.append(String(ml_p["loc"]))
		"foe_card":
			for cs_cc in (sim.ps[1 - cs_owner]["hand"] as Array):
				var cs_ccid: String = String(cs_cc)
				if bool(cs_st.get("units_only", true)) and not sim._is_unit_card(cs_ccid):
					continue
				cs_opts.append(cs_ccid)
			# 透骨尖钉等「让对手展示手牌」步骤：发起者看到整手牌（v3 记忆）。
			# decider="opponent" 时是对手从自己手里选，不算向发起者展示。
			if String(cs_st.get("decider", "")) != "opponent":
				sim.mark_hand_revealed(cs_owner, 1 - cs_owner)
		"mode":
			for cs_m in (cs_st.get("modes", []) as Array):
				cs_opts.append(String(cs_m))
	if cs_opts.is_empty():
		# 「选择任意数量」类步骤允许零个候选：记空数组继续下一步，
		# 后面的无条件效果仍要结算（公开行动：没有增益单位也要给所有友方增益）。
		if bool(cs_st.get("allow_empty", false)):
			(sim.pick_chain["choices"] as Array).append([])
			sim.pick_chain["step"] = cs_i + 1
			if int(sim.pick_chain["step"]) >= cs_steps.size():
				sim._chain_finish(cs)
				return true
			return sim._chain_step()
		return false
	# 本步的决策方：默认链发起者；decider="opponent" 时换成对手自己选
	# （官方战斗号令：「选择一名对手，该对手将自己控制的一名单位移动到该战场」）。
	var cs_dside: int = cs_owner
	if String(cs_st.get("decider", "")) == "opponent":
		cs_dside = 1 - cs_owner
	sim.pending_target = {
		"side": cs_dside, "kind": "chain_pick", "chain": true,
		"cid": String(sim.pick_chain.get("cid", "")),
		"options": cs_opts, "option_uids": cs_uids,
		"pick_kind": cs_pk,
		"title": String(cs_st.get("title", "选择目标")),
		"hint": String(cs_st.get("hint", "")),
		"skip_label": String(cs_st.get("skip_label", "")),
		"echo_again": bool(sim.pick_chain.get("echo_again", false)),
	}
	sim.log_line("%s「%s」：第 %d/%d 步 · %s（%d 个候选）" % [
		sim.side_name(cs_dside), sim.card_name(String(sim.pick_chain.get("cid", ""))),
		cs_i + 1, cs_steps.size(), String(cs_st.get("title", "选择目标")),
		cs_opts.size()], "sys")
	# 决策方是 AI 时（如战斗号令第 3 步在玩家回合由 AI 跟进），立刻自动决策；
	# 否则 UI 只认 side 0、AI tick 又要求 side==1，这一步会永久挂住。
	if sim._ai_decides(cs_dside):
		sim.auto_resolve_target(cs_dside)
	return true


