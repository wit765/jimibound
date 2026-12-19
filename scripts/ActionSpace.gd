extends RefCounted
## 动作空间共享层（从 BattleSim 拆分）。
## 只含无状态的静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 造成循环依赖。
## 顺序敏感：候选/选项顺序与 RNG 消耗必须与拆分前完全一致。

## 与 DecisionInterface.MAX_OPTIONS 保持一致（这里不能 preload DI，避免循环依赖）。
const MAX_OPTIONS := 32

static func pending_actor(sim: Variant) -> int:
	if not sim.pending_payment.is_empty():
		return int(sim.pending_payment.get("side", -1))
	if not sim.pending_counter.is_empty():
		return int(sim.pending_counter.get("actor", -1))
	if not sim.pending_wrist_choice.is_empty():
		return int((sim.pending_wrist_choice[0] as Dictionary).get("side", -1))
	if not sim.pending_morde_choice.is_empty():
		return int((sim.pending_morde_choice[0] as Dictionary).get("side", -1))
	if not sim.pending_discard.is_empty():
		return int(sim.pending_discard.get("side", -1))
	if not sim.pending_extra_cost.is_empty():
		return int(sim.pending_extra_cost.get("side", -1))
	if not sim.pending_haste_choice.is_empty():
		return int(sim.pending_haste_choice.get("side", -1))
	if not sim.pending_echo_repeat.is_empty():
		return int(sim.pending_echo_repeat.get("side", -1))
	if not sim.pending_target.is_empty():
		return int(sim.pending_target.get("side", -1))
	if not sim.pending_repeat_exec.is_empty():
		return int(sim.pending_repeat_exec.get("side", -1))
	if not sim.pending_trash_replay.is_empty():
		return int(sim.pending_trash_replay.get("side", -1))
	if not sim.pending_peek.is_empty():
		return int(sim.pending_peek.get("side", -1))
	if not sim.pending_alt_play.is_empty():
		return int(sim.pending_alt_play.get("side", -1))
	if not sim.pending_blade_ready.is_empty():
		return int(sim.pending_blade_ready.get("side", -1))
	if not sim.pending_zhonya_choice.is_empty():
		return int(sim.pending_zhonya_choice.get("side", -1))
	if not sim.pending_damage.is_empty():
		return int(sim.pending_damage.get("side", -1))
	return -1


static func pending_choice_options(sim: Variant, s: int) -> Array:
	if int(sim.pending_actor()) != s:
		return []
	if not sim.pending_payment.is_empty():
		var out_pp: Array = []
		var plans_pp: Array = sim.pending_payment.get("plans", [])
		for i in range(plans_pp.size()):
			out_pp.append({"type": "pay_plan", "i": i,
				"label": String((plans_pp[i] as Dictionary).get("label", ""))})
		return out_pp
	if not sim.pending_counter.is_empty():
		return sim._response_choice_options(s)
	if not sim.pending_wrist_choice.is_empty():
		return [{"type": "option", "i": 0, "label": "召回"},
			{"type": "option", "i": 1, "label": "不发动"}]
	if not sim.pending_morde_choice.is_empty():
		return [{"type": "option", "i": 0, "label": "发动替死"},
			{"type": "option", "i": 1, "label": "不发动"}]
	if not sim.pending_zhonya_choice.is_empty():
		var out_z: Array = []
		var z_uids: Array = sim.pending_zhonya_choice.get("uids", [])
		for i in range(z_uids.size()):
			out_z.append({"type": "option", "i": i, "uid": int(z_uids[i])})
		return out_z
	if not sim.pending_damage.is_empty():
		var order_pd: Array = sim.pending_damage.get("order", [])
		var out_pd: Array = [{"type": "damage_auto"}]
		for t in (sim.pending_damage.get("targets", []) as Array):
			var uid_pd := int(t)
			if order_pd.has(uid_pd) or not sim._damage_order_ok(uid_pd, order_pd):
				continue
			out_pd.append({"type": "damage", "uid": uid_pd})
		out_pd.append({"type": "damage_confirm"})
		return out_pd
	if not sim.pending_discard.is_empty():
		# 逐张决策：每张牌一个选项，选完 count-1；弃够后统一收尾。
		var out_d: Array = []
		var hand_d: Array = sim.ps[s]["hand"]
		for i in range(hand_d.size()):
			out_d.append({"type": "discard", "hi": i})
		return out_d
	if not sim.pending_extra_cost.is_empty():
		return [{"type": "option", "i": 0, "label": "支付"},
			{"type": "option", "i": 1, "label": "不支付"}]
	if not sim.pending_haste_choice.is_empty():
		return [{"type": "option", "i": 0, "label": "支付急速费用 · 活跃进场"},
			{"type": "option", "i": 1, "label": "不支付 · 休眠进场"}]
	if not sim.pending_echo_repeat.is_empty():
		var echo_opts: Array = sim.pending_echo_repeat.get("options", [])
		var out_e: Array = []
		for i in range(echo_opts.size()):
			out_e.append({"type": "option", "i": i,
				"label": String(echo_opts[i])})
		return out_e
	if not sim.pending_target.is_empty():
		return sim._pending_target_options(s)
	if not sim.pending_repeat_exec.is_empty():
		return [{"type": "option", "i": 0, "label": "支付并重复"},
			{"type": "option", "i": 1, "label": "跳过"}]
	if not sim.pending_trash_replay.is_empty():
		return [{"type": "option", "i": 0, "label": "支付并重播"},
			{"type": "option", "i": 1, "label": "跳过"}]
	if not sim.pending_peek.is_empty():
		var stage_pk := String(sim.pending_peek.get("stage", ""))
		if stage_pk == "view":
			return [{"type": "option", "i": 0, "label": "保留在牌库顶"},
				{"type": "option", "i": 1, "label": "回收到底部"}]
		if stage_pk == "forecast_play":
			return [{"type": "option", "i": 0, "label": "支付 [A] 打出"},
				{"type": "option", "i": 1, "label": "跳过"}]
		if stage_pk == "predict":
			return sim._predict_options(sim.pending_peek)
		return []
	if not sim.pending_alt_play.is_empty():
		return [{"type": "option", "i": 0, "label": "支付 [C] 打出"},
			{"type": "option", "i": 1, "label": "进废牌堆"}]
	if not sim.pending_blade_ready.is_empty():
		return [{"type": "option", "i": 0, "label": "支付并活跃"},
			{"type": "option", "i": 1, "label": "保持休眠"}]
	return []


static func pending_choice_apply(sim: Variant, s: int, idx: int) -> bool:
	var opts: Array = sim.pending_choice_options(s)
	if idx < 0 or idx >= opts.size():
		return false
	var a: Dictionary = opts[idx]
	sim._trace_decision("P", s, a, idx)
	var ty := String(a.get("type", ""))
	if not sim.pending_payment.is_empty():
		return sim._apply_payment_plan(int(a.get("i", idx)))
	if not sim.pending_zhonya_choice.is_empty():
		return sim.resolve_zhonya_choice(int(a.get("uid", -1)))
	if not sim.pending_damage.is_empty():
		if ty == "damage_auto":
			sim.auto_damage_assign(s)
			return sim.confirm_damage_assign(s)
		if ty == "damage_confirm":
			return sim.confirm_damage_assign(s)
		if ty == "damage":
			return sim.choose_damage_target(s, int(a.get("uid", -1)))
		return false
	if ty == "respond":
		if String(a.get("kind", "")) == "ambush_flip":
			var duel_open_flip = not sim.pending_counter.is_empty() \
				and String(sim.pending_counter.get("phase", "closed")) == "duel_open"
			var flip_ok = sim.ambush_flip(s, int(a.get("idx", -1)), 0)
			# 战斗开环的翻牌用掉本步优先权：同 _ai_ambush_flip_now，
			# 没有新窗口时把对决推进给另一边，避免停在空窗。
			if flip_ok and duel_open_flip and sim.pending_counter.is_empty() \
					and sim.pending_target.is_empty() and sim.pending_extra_cost.is_empty():
				sim._duel_open_after_action(s)
			return flip_ok
		var phase_h := String(sim.pending_counter.get("phase", "closed"))
		var seq_before_h = sim._chain_seq
		if String(a.get("kind", "")) == "hero_react":
			if not sim.cycle_react_hero(s):
				return false
			# 英雄 on-play 若挂了待选目标，AI / 训练路径当场选完（与手牌 [反应] 同口径）。
			for _ph in range(4):
				if sim.pending_target.is_empty() \
						or int(sim.pending_target.get("side", -1)) != s \
						or not bool(sim.pending_target.get("prechain", false)):
					break
				sim.auto_resolve_target(s)
			if sim._chain_seq == seq_before_h and sim.pending_target.is_empty() \
					and int(sim.pending_counter.get("actor", -1)) == s:
				sim._pass_response(s, phase_h)
			return true
		var hi := int(a.get("hi", -1))
		var phase := String(sim.pending_counter.get("phase", "closed"))
		var seq_before = sim._chain_seq
		if not sim.cycle_react(s, hi):
			return false
		# [反应] 预选目标：AI / 训练路径立刻选完，避免留下没人处理的 prechain。
		# 命中 [法盾] 会再挂一层「是否支付 [A]」→ 一并决定，不能误判成响应失败。
		for _pc in range(4):
			if sim.pending_target.is_empty() \
					or int(sim.pending_target.get("side", -1)) != s \
					or not bool(sim.pending_target.get("prechain", false)):
				break
			sim.auto_resolve_target(s)
		# 预选取消 / 目标已非法 → 本次响应不成立，窗口仍停在头上时补一次让过。
		if sim._chain_seq == seq_before and sim.pending_target.is_empty() \
				and int(sim.pending_counter.get("actor", -1)) == s:
			sim._pass_response(s, phase)
		return true
	if ty == "pass":
		sim._pass_response(s, String(sim.pending_counter.get("phase", "closed")))
		return true
	if ty == "finish_multi":
		return sim.finalize_multi_damage_pick(s)
	if ty == "discard":
		var hi_d := int(a.get("hi", -1))
		if int(sim.pending_discard.get("count", 0)) > 1:
			return sim.discard_one_pending(s, hi_d)
		sim.resolve_discard(s, [hi_d])
		return true
	# 以下都是通用 option 下标；按待决类型分发到引擎自己的结算函数。
	if not sim.pending_counter.is_empty():
		return false
	if not sim.pending_wrist_choice.is_empty():
		return sim.resolve_wrist_choice(idx == 0)
	if not sim.pending_morde_choice.is_empty():
		return sim._resolve_morde_choice(s, idx == 0)
	if not sim.pending_discard.is_empty():
		return false
	if not sim.pending_extra_cost.is_empty():
		return sim.resolve_extra_cost(s, idx == 0)
	if not sim.pending_haste_choice.is_empty():
		return sim._resolve_haste_choice(s, idx == 0)
	if not sim.pending_echo_repeat.is_empty():
		return sim.resolve_echo_repeat(s, idx)
	if not sim.pending_target.is_empty() \
			and String(sim.pending_target.get("kind", "")) == "chain_pick" \
			and String(sim.pending_target.get("pick_kind", "")) == "units_multi":
		if ty == "finish_multi_select":
			sim.resolve_chain_multi(s)
			return true
		var uid_um := int(a.get("uid", -1))
		if uid_um < 0:
			return false
		var sel_before: int = sim.chain_multiselected().size()
		sim.chain_toggle_multi(uid_um)
		return sim.chain_multiselected().size() != sel_before
	if not sim.pending_target.is_empty():
		var pt_kind := String(sim.pending_target.get("kind", ""))
		# 远古巨龙 FAQ 62：显式跳过某位置（该位置选 0 名）。
		if pt_kind == "each_location_damage" \
				and String(a.get("type", "")) == "each_location_skip":
			return sim._prechain_skip_location(s, int(a.get("loc", -2)))
		if pt_kind == "move_dest":
			return sim.resolve_move_dest(s, int(a.get("c", -1)), int(a.get("r", -1)))
		if pt_kind in ["spell_damage_multi", "rad_damage_multi"]:
			var uid := int(a.get("uid", -1))
			if uid < 0:
				return false
			return sim.resolve_target(s, uid)
		if sim.pending_target.has("options") \
				or pt_kind in ["prechain_shield", "swap_confirm",
					"steal_retarget_plan"]:
			return sim.resolve_target_index(s, int(a.get("i", idx)))
		var uid_t := int(a.get("uid", -1))
		if uid_t < 0:
			return false
		return sim.resolve_target(s, uid_t)
	if not sim.pending_repeat_exec.is_empty():
		return sim.resolve_repeat_exec(s, idx == 0)
	if not sim.pending_trash_replay.is_empty():
		return sim.resolve_trash_replay(s, idx == 0)
	if not sim.pending_peek.is_empty():
		var stage_pk := String(sim.pending_peek.get("stage", ""))
		if stage_pk == "view":
			sim.resolve_peek(s, idx == 1)
			return true
		if stage_pk == "predict":
			sim.resolve_predict(s, a.get("recycle", []))
			return true
		if stage_pk == "forecast_play":
			if idx == 0:
				return sim.forecast_play(s, sim._first_deploy_col(s))
			sim.abandon_peek(s)
			return true
		return false
	if not sim.pending_alt_play.is_empty():
		if idx == 0:
			return sim.alt_play(s, sim._first_deploy_col(s))
		sim.cancel_alt_play(s)
		return true
	if not sim.pending_blade_ready.is_empty():
		return sim.resolve_blade_ready(s, idx == 0)
	return false


static func enumerate_actions(sim: Variant, s: int) -> Array:
	var out: Array = []
	if sim.winner != -1:
		return out
	if int(sim.plays_this_turn[s]) < sim.AI_PLAYS_FUSE:
		var hand: Array = sim.ps[s]["hand"]
		for i in range(hand.size()):
			var cid := String(hand[i])
			var c: Dictionary = sim.cards.get(cid, {})
			if sim.is_spell(cid) or not sim.can_play_for(s, cid):
				continue
			if sim.primary_type(c) == sim.CT_GEAR:
				if sim._ai_gear_ok(s, cid):
					out.append({"type": "gear", "hi": i})
				continue
			out.append({"type": "play", "hi": i, "col": sim._ai_deploy_col(s, c)})
		for i in range(hand.size()):
			var sa: Dictionary = sim._ai_spell_action(s, i)
			if not sa.is_empty():
				out.append(sa)
	# 英雄槽 = 额外的固定手牌：能出就列为候选（每局一次）。
	if sim.hero_block_reason(s) == "":
		out.append({"type": "hero", "col": sim._first_deploy_col(s), "row": sim.DEPLOY[s]})
		# 反应/伏击英雄：追加「直接打到有敌方单位的战场」候选（最多 +1 槽）。
		# 放在前部，避免被 32 槽尾部截断；基地候选保留，让策略自己选。
		var hero_jump: Dictionary = sim._ai_hero_deploy(s)
		if not hero_jump.is_empty() and out.size() < MAX_OPTIONS:
			out.append(hero_jump)
	var ge_cand = sim._ai_equip_candidate(s)
	if ge_cand >= 0:
		out.append({"type": "equip", "gu": ge_cand})
	# 单位 [强化]：付得起的都列为候选（由打分器/决策评估决定值不值得）
	for au in sim.units:
		if int(au["side"]) != s:
			continue
		if sim.empower_block_reason(s, au) == "":
			out.append({"type": "empower", "uid": int(au["uid"])})
	for gg in (sim.gear[s] as Array):
		var ggd: Dictionary = gg
		if sim.empower_block_reason(s, ggd) == "":
			out.append({"type": "empower", "guid": int(ggd["uid"])})
	var move_cands: Array = sim._ai_move_actions(s, 4)
	for mv in move_cands:
		out.append(mv)
	# 主动翻 [待命]（伊芙琳式「翻出拉人」）：只在有击杀收益时列为候选。
	var flip_own = sim._ai_own_turn_flip_best(s)
	if flip_own >= 0:
		out.append({"type": "ambush_flip", "idx": flip_own})
	# [待命] 盖下也是决策点：只把「值得留到对手回合」的最好一张列为候选。
	var p2: Dictionary = sim.ps[s]
	var best_amb := -1
	var best_amb_v = sim.AI_AMBUSH_SET_MIN
	for i in range((p2["hand"] as Array).size()):
		if not sim.ambush_card_ok(s, i):
			continue
		var amb_v = sim._ai_ambush_set_value(s, i)
		if amb_v >= best_amb_v:
			best_amb_v = amb_v
			best_amb = i
	if best_amb >= 0:
		out.append({"type": "ambush_set", "hi": best_amb})
	if sim.legend_t_block_reason(s) == "" \
			and (sim._policy_controls(s) or sim._ai_wants_legend_t(s)):
		out.append({"type": "legend_t"})
	# 有「空场白拿分」的走位时，不把 end 列为合法选项：
	# 学习型策略（PPO/BC）必须从候选里选一步，而不是学成「结束回合」。
	# 之前的 ai_guard_end 是在策略选完 end 后再覆盖，训练轨迹会记录成 end，
	# 与实际执行的走位不一致（off-policy）；从选项层拿掉更干净。
	if sim._free_conquest_move(s, move_cands).is_empty():
		out.append({"type": "end"})
	# 单位 [T] 主动技：此前只有人类 UI 能发动，AI / BC / PPO 的动作空间里没有。
	# 追加在既有主阶段候选之后（前缀顺序与内容保持不变），只列净收益 > 0 的技能；
	# 同单位同技能只列一次。超过 MAX_OPTIONS 时只保留估值最高的技能，
	# 保留项仍按原枚举顺序（units 顺序 → entries 顺序）追加，保证决策可复现。
	var skill_cands: Array = []
	var seen_sk := {}
	for au_s in sim.units:
		var usk_u: Dictionary = au_s
		if int(usk_u["side"]) != s:
			continue
		var uid_s := int(usk_u["uid"])
		var entries_s: Array = sim.unit_skill_entries(uid_s, s)
		for si_s in range(entries_s.size()):
			var sk_s: Dictionary = entries_s[si_s]
			if sim.unit_skill_block_reason(uid_s, sk_s, s) != "":
				continue
			var key_s := "%d|%s|%s|%s|%s" % [uid_s,
				String(sk_s.get("source_kind", "")),
				String(sk_s.get("source_cid", "")),
				String(sk_s.get("op", "")), str(sk_s.get("n", ""))]
			if seen_sk.has(key_s):
				continue
			var val_s := float(sim._ai_unit_skill_value(s, uid_s, sk_s))
			if val_s <= 0.0:
				continue
			seen_sk[key_s] = true
			# cid 只用于历史/特征兜底（单位离开场面后 uid 查不到时仍能还原卡面）。
			skill_cands.append({"type": "unit_skill", "uid": uid_s,
				"cid": String(usk_u.get("cid", "")), "si": si_s,
				"skill": sk_s, "v": val_s})
	var room_s: int = MAX_OPTIONS - out.size()
	if room_s > 0 and not skill_cands.is_empty():
		if skill_cands.size() > room_s:
			var order_s: Array = []
			for ci_s in range(skill_cands.size()):
				order_s.append(ci_s)
			# 估值降序；同值时保持原枚举顺序（稳定）。
			order_s.sort_custom(func(a, b):
				var va := float((skill_cands[a] as Dictionary)["v"])
				var vb := float((skill_cands[b] as Dictionary)["v"])
				if is_equal_approx(va, vb):
					return a < b
				return va > vb)
			var keep_s: Array = order_s.slice(0, room_s)
			keep_s.sort()
			var picked_s: Array = []
			for ki_s in keep_s:
				picked_s.append(skill_cands[ki_s])
			skill_cands = picked_s
		for sc_v in skill_cands:
			var sc_d: Dictionary = sc_v
			sc_d.erase("v")
			out.append(sc_d)
	return out
