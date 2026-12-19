extends RefCounted
## BattlePendingUI（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func pending_actor(sim: Variant) -> int:
	return sim.ACTION_SPACE.pending_actor(sim)


## 当前待决的合法选项（action dict 列表）；空 = 交给 auto_resolve_*。
## 选项顺序必须稳定：BC 标签、PPO 动作下标都按这个列表。


static func pending_choice_options(sim: Variant, s: int) -> Array:
	return sim.ACTION_SPACE.pending_choice_options(sim, s)


## 响应窗：反制牌 + 非反制 [反应] 牌 + 让过（最后一项）。


static func _response_choice_options(sim: Variant, s: int) -> Array:
	var tail: Variant = sim._cycle_target_item()
	var out: Array = []
	if not tail.is_empty() and int(tail.get("side", -1)) != s:
		for co in sim.counter_options(s):
			out.append({"type": "respond", "kind": "counter",
				"hi": int((co as Dictionary)["hi"])})
		for ro in sim.duel_react_options(s):
			out.append({"type": "respond", "kind": "reaction",
				"hi": int((ro as Dictionary)["hi"])})
		# 英雄槽的 [伏击]/[反应] 英雄（人类靠点英雄槽，AI/策略档需显式列为选项）。
		var hero_ro: Variant = sim.duel_react_hero_option(s)
		if not hero_ro.is_empty():
			out.append({"type": "respond", "kind": "hero_react", "hi": -1})
	# 战斗对决开环：链上还没有牌时 tail() 为空，上面的 duel_react_options 也返回空，
	# 导致 BC/PPO/PIMC 在「先问进攻方/防守方是否打 [迅捷]/[反应]」时只看到让过；
	# 启发式走 _ask_combat_duel 直接读 _duel_open_options，所以只有启发式能打。
	# 这里把开环可用牌补进统一选项（下标要稳定，训练/评估口径随之更新）。
	if not sim.pending_counter.is_empty() \
			and String(sim.pending_counter.get("phase", "")) == "duel_open":
		var seen_hi = {}
		for ro0 in sim.duel_react_options(s):
			seen_hi[int((ro0 as Dictionary).get("hi", -1))] = true
		for ro1 in sim._duel_open_options(s):
			var hi1 = int((ro1 as Dictionary).get("hi", -1))
			if hi1 < 0 or seen_hi.has(hi1):
				continue
			out.append({"type": "respond", "kind": "reaction", "hi": hi1})
	# 策略侧：把「是否发动 [待命]」也作为响应窗选项（人类由右键/响应按钮处理）。
	# 战斗开环窗口链上可能没有 tail（只是问双方是否交 [迅捷]/[反应]），
	# 但 [待命] 翻牌同样合法，也要列给策略。
	var ambush_window: Variant = sim._policy_controls(s) and (
		(not tail.is_empty() and int(tail.get("side", -1)) != s)
		or not sim.pending_combat_showdown.is_empty())
	if ambush_window:
		for i in range((sim.ambush[s] as Array).size()):
			if sim.ambush_index_flippable(s, i, true):
				out.append({"type": "respond", "kind": "ambush_flip", "idx": i})
	out.append({"type": "pass"})
	return out


## 待选目标的选项：优先用引擎已挂好的 options / option_actions。


static func _pending_target_options(sim: Variant, s: int) -> Array:
	return sim.EFFECT_TARGETING._pending_target_options(sim, s)


## options 里的 int 是否代表单位 uid（而不是战场下标 / 链 seq / 文案）。
## 只给确认是单位的待决挂卡面向量，避免把「战场 0」误当成 uid 0 的单位。


static func _pending_option_is_unit(sim: Variant, pt: Dictionary, v: int) -> bool:
	return sim.EFFECT_TARGETING._pending_option_is_unit(sim, pt, v)


## 与 BattleScreen._options_unit_uids 同口径：options 里放的是单位 uid。


static func _pending_options_are_units(sim: Variant, pt: Dictionary) -> bool:
	return sim.EFFECT_TARGETING._pending_options_are_units(sim, pt)


## 无 options 的选目标：与 BattleScreen._target_ok 同口径的引擎侧校验。
## 训练 / 推理用它枚举候选；UI 仍保留自己的一份（行为必须保持一致）。


static func pending_target_ok(sim: Variant, u: Dictionary) -> bool:
	return sim.EFFECT_TARGETING.pending_target_ok(sim, u)


## 无 options 的待选目标候选（顺序稳定，供动作枚举）。


static func pending_target_candidates(sim: Variant, s: int) -> Array:
	return sim.EFFECT_TARGETING.pending_target_candidates(sim, s)


## [洞察N]：枚举「回收哪些牌」的 0/1 子集；N>5 时只给保留全部 / 回收全部 / 单张。
## 保留牌的相对顺序沿用牌顶→牌底（UI 的拖动排序不在 v1 动作空间里）。


static func _predict_options(sim: Variant, pp: Dictionary) -> Array:
	return sim.EFFECT_TARGETING._predict_options(sim, pp)


## move_dest（驭风而行 / 魅惑妖术第二段）：枚举合法落点（效果移动 355.4.a）。


static func _move_dest_options(sim: Variant, s: int, pt: Dictionary) -> Array:
	return sim.EFFECT_TARGETING._move_dest_options(sim, s, pt)


## 多段伤害（星落 / 星芒 / 透体 / 风箱）候选，与 auto_resolve_target 同口径。


static func _multi_damage_candidates(sim: Variant, s: int, pt: Dictionary) -> Array:
	return sim.EFFECT_TARGETING._multi_damage_candidates(sim, s, pt)


## 按 pending_choice_options() 的下标执行。返回 false = 状态已变化/不支持。


static func pending_choice_apply(sim: Variant, s: int, idx: int) -> bool:
	return sim.ACTION_SPACE.pending_choice_apply(sim, s, idx)


## 响应窗让过：duel_open 必须走 decline_counter，闭环链走 _do_pass。


static func _pass_response(sim: Variant, s: int, phase: String) -> void:
	if phase == "duel_open":
		sim.decline_counter(s)
		return
	sim.pending_counter = {}
	sim._do_pass(s, true)


## 启发式在同一选项集里的选择；用作 BC 待决标签与策略不可用时的兜底。


static func pending_heuristic_index(sim: Variant, s: int) -> int:
	var opts: Array = sim.pending_choice_options(s)
	if opts.is_empty():
		return -1
	if not sim.pending_payment.is_empty():
		# 老师口径：不改支付方式，走引擎自动挑选。
		return 0
	if not sim.pending_damage.is_empty():
		# 与旧 AI 口径一致：一键按默认伤害序分配。
		return 0
	if not sim.pending_zhonya_choice.is_empty():
		# 与旧 AI 口径一致：保战力最高的那名。
		var z_best = 0
		var z_m = -1
		for i in range(opts.size()):
			var zu: Variant = sim.unit_by_id(int((opts[i] as Dictionary).get("uid", -1)))
			if not zu.is_empty() and sim._eff_might(zu) > z_m:
				z_m = sim._eff_might(zu)
				z_best = i
		return z_best
	if not sim.pending_counter.is_empty():
		var pick: Variant = sim._ai_pick_counter(s)
		if pick >= 0:
			for i in range(opts.size()):
				var o: Dictionary = opts[i]
				if String(o.get("type", "")) == "respond" \
						and String(o.get("kind", "")) == "counter" \
						and int(o.get("hi", -1)) == pick:
					return i
		var rp: Variant = sim._ai_pick_reaction(s, sim.duel_react_options(s), sim._cycle_target_item())
		if rp >= 0:
			for i in range(opts.size()):
				var o2: Dictionary = opts[i]
				if String(o2.get("type", "")) == "respond" \
						and String(o2.get("kind", "")) == "reaction" \
						and int(o2.get("hi", -1)) == rp:
					return i
		# 英雄槽的 [伏击]/[反应] 英雄：战斗能翻盘时优先于让过。
		var hero_h: Variant = sim.duel_react_hero_option(s)
		if not hero_h.is_empty() \
				and sim._ai_react_value_cid(s, String(hero_h["cid"]),
					sim._cycle_target_item()) >= 14.0:
			for i in range(opts.size()):
				var oh: Dictionary = opts[i]
				if String(oh.get("type", "")) == "respond" \
						and String(oh.get("kind", "")) == "hero_react":
					return i
		# 没有反制/反应牌时，按旧 AI 口径决定翻哪张 [待命]；不值得翻就过。
		var flip_best: Variant = sim._ai_ambush_flip_best(s)
		if flip_best >= 0:
			for i in range(opts.size()):
				var o3: Dictionary = opts[i]
				if String(o3.get("kind", "")) == "ambush_flip" \
						and int(o3.get("idx", -1)) == flip_best:
					return i
		return opts.size() - 1
	if not sim.pending_discard.is_empty():
		var best_i = 0
		var best_e = -1
		var hand_h: Array = sim.ps[s]["hand"]
		for i in range(mini(hand_h.size(), opts.size())):
			var cid_h = String(hand_h[i])
			var e_h: Variant = int((sim.cards.get(cid_h, {}) as Dictionary).get("energy", 0))
			if e_h > best_e:
				best_e = e_h
				best_i = i
		return best_i
	if not sim.pending_extra_cost.is_empty():
		return 1
	if not sim.pending_echo_repeat.is_empty():
		return opts.size() - 1
	if not sim.pending_target.is_empty():
		return sim._pending_target_heuristic(s, opts)
	if not sim.pending_repeat_exec.is_empty():
		var rc: Dictionary = sim.pending_repeat_exec.get("cost", {})
		return 0 if sim._cost_affordable(s, rc) else 1
	if not sim.pending_trash_replay.is_empty():
		var tc: Dictionary = sim.pending_trash_replay.get("cost", {})
		return 0 if sim._cost_affordable(s, tc) else 1
	if not sim.pending_peek.is_empty():
		var stage_h: Variant = String(sim.pending_peek.get("stage", ""))
		if stage_h == "view":
			var top: Variant = sim.peek_top_cid(s)
			var e2: Variant = int((sim.cards.get(top, {}) as Dictionary).get("energy", 0))
			return 1 if e2 >= 5 else 0
		if stage_h == "predict":
			# 与 auto_resolve_peek 同口径：AI 真的评估「控顶 / 滤牌」，
			# 在拆成回收集的选项里找同一组下标。
			var rec_ai: Array = sim._ai_predict_recycle(s, sim.pending_peek.get("options", []))
			for i in range(opts.size()):
				var ro: Array = (opts[i] as Dictionary).get("recycle", [])
				if ro.size() != rec_ai.size():
					continue
				var same = true
				for k in range(ro.size()):
					if int(ro[k]) != int(rec_ai[k]):
						same = false
						break
				if same:
					return i
			return 0
		return 0 if sim.available_energy(s) >= 1 else 1
	if not sim.pending_alt_play.is_empty():
		return 0 if sim.available_energy(s) >= 1 else 1
	if not sim.pending_blade_ready.is_empty():
		return 1
	if not sim.pending_wrist_choice.is_empty():
		return 1
	if not sim.pending_morde_choice.is_empty():
		var mq_h: Dictionary = sim.pending_morde_choice[0]
		var hero_h: Dictionary = mq_h.get("unit", {})
		var best_m = 9999
		for cu_h in (mq_h.get("candidates", []) as Array):
			var cu: Variant = sim.unit_by_id(int(cu_h))
			if not cu.is_empty():
				best_m = mini(best_m, sim._eff_might(cu))
		return 0 if best_m < sim._eff_might(hero_h) else 1
	return 0


## 轮回绝境（铁男专法）：在两段里都选「能击杀敌方、且友方尽量存活」的最优一对。
## 第一段选敌方，第二段（src_uid = 已选敌方）选友方；BC 老师与 auto 共用。


static func _ai_rad_fight_pick(sim: Variant, s: int, kind: String, fixed_enemy: int = -1) -> Dictionary:
	var best_u: Dictionary = {}
	var best_score = -99999.0
	for e in sim.units:
		if int(e["side"]) == s:
			continue
		if kind == "rad_fight_ally" and int(e["uid"]) != fixed_enemy:
			continue
		var e_m: Variant = sim._eff_might(e) - 2
		var e_bf: Variant = sim.bf_of(int(e.get("col", -1)), int(e.get("row", -1)))
		for a in sim.units:
			if int(a["side"]) != s:
				continue
			var a_m: Variant = sim._eff_might(a) + 2
			var kills = int(a.get("damage", 0)) + a_m >= e_m
			# 维护者策略：优先给「活跃、能去敌方战场」的友方 +2，先杀一个，
			# 再带着增益继续打；身上有伤也可以接受，最大化本回合杀伤。
			var active = not bool(a.get("exhausted", false))
			var can_go: Variant = not sim.effect_move_cells(int(a["uid"])).is_empty()
			var sc = (1000.0 if kills else 0.0)
			if active:
				sc += 350.0
			if can_go:
				sc += 120.0
			if e_bf >= 0:
				sc += 80.0
			sc += float(a_m) * 0.1 - float(e_m) * 0.5
			if sc > best_score:
				best_score = sc
				best_u = a if kind == "rad_fight_ally" else e
	return best_u


## 友方增益/活跃/强攻目标：优先「能马上进攻的高战力单位」。
## 雷恩加尔式打法：把增益堆到同一个活跃单位，再用大副/派克叫醒它去进攻。


static func _ai_friendly_buff_target(sim: Variant, s: int, opts: Array, kind: String) -> int:
	var best_i = 0
	var best_sc = -1e9
	for i in range(opts.size()):
		var uid = int((opts[i] as Dictionary).get("uid", -1))
		var u: Variant = sim.unit_by_id(uid)
		if u.is_empty():
			continue
		var sc: Variant = float(sim._eff_might(u))
		var on_bf: Variant = sim.bf_of(int(u.get("col", -1)), int(u.get("row", -1))) >= 0
		# 基地单位上回合拍下、本回合会自动活跃，加增益后同样能移动进攻；
		# 战场只给一个小加成，别压过战力更高的基地单位（2026-11-25 用户口径）。
		if on_bf:
			sc += 1.0
		var exhausted = bool(u.get("exhausted", false))
		if kind == "ready_unit":
			# 大副：叫醒一个休眠单位才有收益；已活跃的目标直接降权。
			sc = float(sim._eff_might(u)) + (10.0 if exhausted else -10.0)
		else:
			if not exhausted:
				sc += 3.0
				if on_bf:
					sc += 0.5
			if bool(sim.kw_of(u).get("assault", false)):
				sc += 0.5
		if sc > best_sc:
			best_sc = sc
			best_i = i
	return best_i




static func _pending_target_heuristic(sim: Variant, s: int, opts: Array) -> int:
	var pt: Variant = sim.pending_target
	var kind = String(pt.get("kind", ""))
	if kind in ["buff_s", "buff_s_stun_here", "buff_s_untargetable",
			"assault_s", "double_might", "ready_unit", "move_ready"]:
		return sim._ai_friendly_buff_target(s, opts, kind)
	if kind == "exhaust_ally_mighty":
		var ea_h: Variant = sim._ai_exhaust_ally_pick(sim.pending_target_candidates(s))
		if not ea_h.is_empty():
			for i in range(opts.size()):
				if int((opts[i] as Dictionary).get("uid", -1)) == int(ea_h["uid"]):
					return i
		return 0
	if kind == "heart_guard_ally":
		var hg_h: Variant = sim._ai_heart_guard_pick(s)
		if not hg_h.is_empty():
			for i in range(opts.size()):
				if int((opts[i] as Dictionary).get("uid", -1)) == int(hg_h["uid"]):
					return i
		return 0
	if kind == "dock_exile_unit":
		var dk_h: Dictionary = {}
		var dk_hv = -1.0e30
		for dk_o in sim.pending_target_candidates(s):
			var dkd: Dictionary = dk_o as Dictionary
			var dkv: Variant = float(sim._eff_might(dkd))
			if int(dkd["side"]) != s:
				dkv += 100.0
			else:
				dkv = -dkv
			if dkv > dk_hv:
				dk_hv = dkv
				dk_h = dkd
		if not dk_h.is_empty():
			for i in range(opts.size()):
				if int((opts[i] as Dictionary).get("uid", -1)) == int(dk_h["uid"]):
					return i
		return 0
	if kind == "permutation":
		# 与旧 AI 口径一致：按进入 _place_trigger_items_now 的顺序结算。
		return 0
	if kind == "replacement_order":
		# FAQ 29：老师 / 自动口径保持旧行为（先护盾）。
		return 0
	if kind == "replacement_chain":
		# FAQ 29 / 规则 372：AI / 自动兜底按旧固定顺序选第一个可用替换。
		return sim._ai_replacement_chain_index(s)
	if kind == "choice" and pt.has("option_actions"):
		var acts_h: Array = pt.get("option_actions", [])
		if not acts_h.is_empty():
			var ty_h = String((acts_h[0] as Dictionary).get("type", ""))
			if ty_h == "ambush_pay_energy":
				# 迅捷斥候：只有付得起 [1] 且付不起 [C] 时才走 [1]，否则保留法力走 [C]。
				var ce_h: Variant = sim._cost_affordable(s, {"energy": 1})
				var cp_h: Variant = sim._cost_affordable(s, {"power_any": 1})
				return 0 if (ce_h and not cp_h) else 1
			if ty_h == "legend_siren_confirm":
				# 星籁歌姬：付不起或高费法术才睡自己减费（旧 AI 口径）。
				var sc_h: Dictionary = sim.cards.get(String(pt.get("cid", "")), {}) as Dictionary
				return 0 if (not sim._cost_affordable(s, sc_h)
					or int(sc_h.get("energy", 0)) >= 5) else 1
			if ty_h == "sand_soldiers_ready":
				# 无代价：醒满 2 名最优。
				return 0
			if ty_h == "sand_ready_pay":
				return 0
			if ty_h == "azir_move_tokens":
				# 默认全移；策略可改选「够赢最小集合」。
				return 0
			if ty_h in ["attach_night_blade", "janna_bounce_enemy"]:
				# 选战力最高的目标（装配 +2[S] / 移回基地的收益最大）。
				var tg_best = 0
				var tg_m = -1
				for tg_i in range(acts_h.size()):
					var tg_u: Variant = sim.unit_by_id(int((acts_h[tg_i] as Dictionary).get("uid", -1)))
					if not tg_u.is_empty() and sim._eff_might(tg_u) > tg_m:
						tg_m = sim._eff_might(tg_u)
						tg_best = tg_i
				return tg_best
	if kind == "morde_replace_pick":
		var mr_best: Dictionary = {}
		for mr_o in sim.pending_target_candidates(s):
			var mr_u: Dictionary = mr_o as Dictionary
			if mr_best.is_empty() or sim._eff_might(mr_u) < sim._eff_might(mr_best):
				mr_best = mr_u
		if not mr_best.is_empty():
			for i in range(opts.size()):
				if int((opts[i] as Dictionary).get("uid", -1)) == int(mr_best["uid"]):
					return i
		return 0
	if kind == "gear_copy_pick":
		var gc_best: Dictionary = {}
		for gc_o in sim.pending_target_candidates(s):
			var gc_u: Dictionary = gc_o as Dictionary
			if gc_best.is_empty() or sim._eff_might(gc_u) > sim._eff_might(gc_best):
				gc_best = gc_u
		if not gc_best.is_empty():
			for i in range(opts.size()):
				if int((opts[i] as Dictionary).get("uid", -1)) == int(gc_best["uid"]):
					return i
		return 0
	if kind == "rad_fight_enemy" or kind == "rad_fight_ally":
		var rf_h: Variant = sim._ai_rad_fight_pick(s, kind, int(pt.get("src_uid", -1)))
		if not rf_h.is_empty():
			for i in range(opts.size()):
				if int((opts[i] as Dictionary).get("uid", -1)) == int(rf_h["uid"]):
					return i
		return 0
	if kind == "chain_pick" and String(pt.get("pick_kind", "")) == "units_multi":
		# auto 口径：能选的都选上，然后「完成」；跳过会超 max_total 的单位。
		var sel_m: Array = sim.chain_multiselected()
		var opts_m: Array = pt.get("options", [])
		var cap_m: Variant = int(sim.chain_step_info().get("max_total", 8))
		var total_m = 0
		for sid in sel_m:
			var su: Variant = sim.unit_by_id(int(sid))
			if not su.is_empty():
				total_m += sim._eff_might(su)
		for i in range(opts_m.size()):
			if sel_m.has(int(opts_m[i])):
				continue
			var cu: Variant = sim.unit_by_id(int(opts_m[i]))
			if cu.is_empty():
				continue
			if total_m + sim._eff_might(cu) <= cap_m:
				return i
		return opts_m.size()
	if kind == "counter_target":
		var seqs: Array = pt.get("option_seqs", [])
		for i in range(seqs.size()):
			var ti: Variant = sim._chain_index_of_seq(int(seqs[i]))
			if ti >= 0 \
					and int((sim.spell_chain[ti] as Dictionary).get("side", -1)) != s:
				return i
		return 0
	if kind == "ambush_bf":
		var ab_opts: Array = pt.get("options", [])
		var ab_best: Variant = sim._auto_ambush_bf(s, ab_opts)
		var ab_at: int = ab_opts.find(ab_best)
		return maxi(0, ab_at)
	if kind == "flexible_target":
		var ft_best = -1
		var ft_i = 0
		var ft_opts: Array = pt.get("options", [])
		for i in range(ft_opts.size()):
			var ft_uid = int(ft_opts[i])
			if ft_uid < 0:
				continue
			var ft_u: Variant = sim.unit_by_id(ft_uid)
			if not ft_u.is_empty() and sim._eff_might(ft_u) > ft_best:
				ft_best = sim._eff_might(ft_u)
				ft_i = i
		return ft_i
	if kind == "charm_dest":
		var cd_src: Variant = sim.unit_by_id(int(pt.get("src_uid", -1)))
		var cd_locs: Array = pt.get("locs", [])
		if not cd_src.is_empty() \
				and sim.bf_of(int(cd_src["col"]), int(cd_src["row"])) >= 0:
			var cd_bi: Variant = cd_locs.find(sim.LOC_BASE)
			if cd_bi >= 0:
				return cd_bi
		return 0
	if kind == "move_damage_any":
		var md_best = -1.0
		var md_i = 0
		var md_opts: Array = pt.get("options", [])
		for i in range(md_opts.size()):
			var md_u: Variant = sim.unit_by_id(int(md_opts[i]))
			if md_u.is_empty() or int(md_u["side"]) == s:
				continue
			var md_m: Variant = float(sim._eff_might(md_u))
			if md_m > md_best:
				md_best = md_m
				md_i = i
		return md_i
	if kind == "move_dest":
		var mdst: Variant = sim._ai_move_dest(s, int(pt.get("src_uid", -1)))
		for i in range(opts.size()):
			if int(opts[i].get("c", -2)) == int(mdst.get("c", -3)) \
					and int(opts[i].get("r", -2)) == int(mdst.get("r", -3)):
				return i
		return 0
	# 无 options 的单位选目标：优先沿用 auto 的 hint，否则取第一项。
	var hint_uid: Variant = sim._ai_hint_pick(s, kind, pt, sim.ai_target_hint)
	if hint_uid >= 0:
		for i in range(opts.size()):
			if int(opts[i].get("uid", -1)) == hint_uid:
				return i
	# 其余选择浮层：启发式默认取第一项（与 auto_resolve_target 的通用分支一致）。
	return 0




static func _auto_resolve_pending(sim: Variant) -> void:
	sim._hang_debug("auto_resolve_pending")
	# 反制窗口等待人类响应时，AI / 自动结算不得越过它自行放行。
	if not sim.pending_counter.is_empty():
		return
	# PPO actor：待决决策交给学习策略；返回 false 时走原启发式。
	if sim.external_pending_policy.is_valid():
		var pa_hook: Variant = int(sim.pending_actor())
		if pa_hook >= 0 and bool(sim.external_pending_policy.call(sim, pa_hook)):
			# 钩子只处理一步；同一次调用里可能还挂着后续待决，继续让钩子接管。
			if sim._pending_hook_depth < 16:
				sim._pending_hook_depth += 1
				sim._auto_resolve_pending()
				sim._pending_hook_depth -= 1
			return
	# 腕豪：真人待确认时，自动结算不得替他决定（AI / 无头路径才按「不发动」兜底）。
	if not sim.pending_wrist_choice.is_empty() \
			and sim._wrist_should_ask(int((sim.pending_wrist_choice[0] as Dictionary).get("side", -1))):
		return
	if not sim.pending_morde_choice.is_empty():
		var ms: Variant = int((sim.pending_morde_choice[0] as Dictionary).get("side", -1))
		if sim._human_controls(ms) and not sim._policy_controls(ms):
			return
	for guard in range(8):
		# 2026-11-25：新增的人类专属待决（支付方案 / 伤害分配 / 中娅选保）
		# 也必须有自动兜底。否则策略侧钩子一拒答（如 --pending=0），
		# pending_actor() 永远 >= 0，主循环会空转到 guard 上限、整局作废。
		if not sim.pending_payment.is_empty():
			sim._apply_payment_plan(0)          # plans[0] 恒为「自动」
		elif not sim.pending_morde_choice.is_empty():
			var ms_a: Variant = int((sim.pending_morde_choice[0] as Dictionary).get("side", -1))
			sim._resolve_morde_choice(ms_a, true)
		elif not sim.pending_haste_choice.is_empty():
			var hc_a: Variant = int(sim.pending_haste_choice.get("side", -1))
			sim._resolve_haste_choice(hc_a, true)
		elif not sim.pending_wrist_choice.is_empty():
			sim.resolve_wrist_choice(false)
		elif not sim.pending_discard.is_empty():
			sim.auto_resolve_discard(int(sim.pending_discard["side"]))
		elif not sim.pending_extra_cost.is_empty():
			# 额外费用确认没人会去点（AI / 结束回合兜底）→ 按「不支付」结算，
			# 让被打断的 play_card 继续收尾，不能把牌留成半打出状态。
			sim.resolve_extra_cost(int(sim.pending_extra_cost["side"]), false)
		elif not sim.pending_echo_repeat.is_empty():
			# [回响] 重复询问：重复能多杀就付，否则结束（风箱可以 3+3 杀 6 个）。
			var es: Variant = int(sim.pending_echo_repeat.get("side", -1))
			var ei: Variant = sim._ai_echo_pick(es)
			if ei >= 0:
				sim.resolve_echo_repeat(es, ei)
			else:
				sim._er_close(es, "自动结算：不重复")
		elif not sim.pending_target.is_empty():
			sim.auto_resolve_target(int(sim.pending_target["side"]))
		elif not sim.pending_repeat_exec.is_empty() \
				and sim._ai_decides(int(sim.pending_repeat_exec["side"])):
			# UNL 第 14 批：AI 侧自己决定是否付费用重复执行（曼舞手雷）
			sim.auto_resolve_repeat_exec(int(sim.pending_repeat_exec["side"]))
		elif not sim.pending_trash_replay.is_empty() \
				and sim._ai_decides(int(sim.pending_trash_replay["side"])):
			# UNL 第 14 批：AI 侧自己决定是否付费用从废牌堆重播
			sim.auto_resolve_trash_replay(int(sim.pending_trash_replay["side"]))
		elif not sim.pending_peek.is_empty():
			sim.auto_resolve_peek(int(sim.pending_peek["side"]))
		elif not sim.pending_alt_play.is_empty():
			sim.auto_alt_play(int(sim.pending_alt_play["side"]))
		elif not sim.pending_blade_ready.is_empty():
			# 刀锋舞者可选费用：回合结束兜底按「不支付」处理（保留传奇活跃）
			sim.resolve_blade_ready(int(sim.pending_blade_ready["side"]), false)
		elif not sim.pending_zhonya_choice.is_empty():
			# 真人还没选保谁时不能替他点确认（口径同 pending_damage）。
			# AI 进攻导致人类单位同死时，AI 的 apply_action 也会走到这里。
			var z_side: Variant = int(sim.pending_zhonya_choice.get("side", -1))
			if sim._human_controls(z_side) and not sim._policy_controls(z_side):
				return
			# 中娅：没人选就保战力最高者（resolve 内部会回落到最佳目标）。
			var z_uids: Array = sim.pending_zhonya_choice.get("uids", [])
			sim.resolve_zhonya_choice(int(z_uids[0]) if not z_uids.is_empty() else -1)
			if not sim.pending_zhonya_choice.is_empty():
				sim.pending_zhonya_choice = {}   # 极端情况下清空，避免卡死
		elif not sim.pending_damage.is_empty():
			var dmg_side: Variant = int(sim.pending_damage.get("side", -1))
			# 真人还没确认伤害分配时不能替他点「确认」——否则结束回合会把
			# 人类战斗直接按默认序结算并切边（verify_combat_end_turn A2/A3）。
			# 只有 AI / 外部策略侧的待决才走自动兜底。
			if sim._human_controls(dmg_side) and not sim._policy_controls(dmg_side):
				return
			sim.auto_damage_assign(dmg_side)
			sim.confirm_damage_assign(dmg_side)
		elif not sim.pending_attack.is_empty():
			sim._finish_pending_attack()
		else:
			return


## 隐秘追踪者：友方单位从「我的位置」（同格或同一战场区域）移走时，可跟随移动（横置）。
## 跟随落点：目标在战场 → 该战场空格（优先贴着目标）；目标在推进/部署带 → 同行空格。


static func _follow_check(sim: Variant, mover: Dictionary, oc: int, orow: int, land_c: int, land_r: int) -> void:
	var ms = int(mover["side"])
	var from_bf: Variant = sim.bf_of(oc, orow)
	var to_bf: Variant = sim.bf_of(land_c, land_r)
	var from_loc: Variant = sim.LOC_BASE if from_bf < 0 else ("bf%d" % from_bf)
	var to_loc: Variant = sim.LOC_BASE if to_bf < 0 else ("bf%d" % to_bf)
	for f in sim.units:
		if int(f["side"]) != ms or int(f["uid"]) == int(mover["uid"]):
			continue
		# 位置制口径：同位置即「同格/同战场」（战场内无坐标）
		if sim.loc_of(f) != from_loc:
			continue
		if not sim.eff_of(String(f["cid"])).get("follow", false):
			continue
		if bool(f["exhausted"]):
			continue
		sim.place_unit(f, to_loc)
		f["exhausted"] = true
		sim.log_line("  「%s」[跟随] 一同移动到 %s · 横置" % [
			sim.card_name(String(f["cid"])), sim.loc_label(to_loc)], "sys")


## 当前是否还有未结算的战斗/对决/链。用于「战斗待发生」：
## 一处战斗没走完时进入另一处敌场，不能插队开新战斗。


static func _battle_in_progress(sim: Variant) -> bool:
	return sim._combat_active or sim.duel_active \
		or not sim.pending_combat_showdown.is_empty() \
		or not sim.pending_attack.is_empty() \
		or not sim.spell_chain.is_empty() or not sim.pending_counter.is_empty()


## 玩家还有未处理的选择（弃牌 / 选目标 / 看顶 / 换张等）。
## 「当我移动时」这类触发会先挂起选择、结算后才改战力；此时若直接开战，
## 伤害预览会按触发前的战力算（2026-11-24 战报：彗 移动弃单位 +3 没进预览）。


static func _pending_choice_open(sim: Variant) -> bool:
	return not sim.pending_discard.is_empty() or not sim.pending_target.is_empty() \
		or not sim.pending_peek.is_empty() or not sim.pending_alt_play.is_empty() \
		or not sim.pending_extra_cost.is_empty()


## 当前战斗完全收尾后，按进入顺序处理排队中的战斗。
