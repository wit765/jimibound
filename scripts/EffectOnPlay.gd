extends RefCounted
## EffectOnPlay（从 EffectRuntime.gd 拆分，2026-12-11）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态。

static func apply_on_play(sim: Variant, s: int, c: Dictionary, uid: int = -1, ops_only: bool = false,
		earlier_snap: bool = false, paid_snap: bool = false,
		src_gear_uid: int = -1) -> void:
	var cid0 := String(c.get("id", ""))
	var eff: Dictionary = sim.eff_of(cid0)
	# 法术卡的效果走 SPELLS 表（RAD_SPELLS → VEN_SPELLS → SPELLS）
	if not ops_only and sim.primary_type(c) == sim.CT_SPELL:
		var sp0: Dictionary = sim.spell_of(cid0)
		if not sp0.is_empty():
			sim._apply_spell(s, cid0)
			return
	var earlier := earlier_snap if ops_only else (int(sim.plays_this_turn[s]) > 0)
	# 「是否支付了可选额外费用」的快照：延迟到触发式技能结算时仍按打出当时判定。
	var paid_now := paid_snap if ops_only else bool(sim.last_play_extra.get("paid", false))
	if not ops_only:
		# UNL 辛德拉：打出时授权「本回合下一个法术获得 [回响]」。
		# 官方限定在法术对决中；原型无对决阶段，按进场即授权处理（战报如实说明）。
		if int(eff.get("grant_next_spell_echo", 0)) > 0:
			sim.next_spell_echo[s] = int(eff.get("grant_next_spell_echo", 0))
			sim.log_line("  「%s」：本回合你的下一个法术获得 [回响]" % sim.card_name(cid0), "gold")
		# SFD 集结部队：本回合友方单位被打出时 → 获得 [增益]
		if uid >= 0 and sim.primary_type(c) == sim.CT_UNIT and bool(sim.mass_gain_play[s]):
			var mgu = sim.unit_by_id(uid)
			if not mgu.is_empty():
				sim.log_line("  「%s」：集结部队 → 打出时获得 [增益]" % sim.card_name(cid0), "gold")
				sim._grant_gain(mgu)
		# 383.3：交互模式下单位的所有 on-play 效果作为一个触发式技能入链，
		# 与薇古丝的「对手打出单位时」等按 383.3.d 排序、后发先至结算。
		# showoff 有自己的选牌流程，暂不迁移。
		# 2026-11-17 维护者口径：技能/法术默认上链。装备的 on-play 也按触发式技能入链，
		# 但只在本牌不需要「先选目标」时迁移（有目标的仍走原有即时预选路径，避免破坏法盾时序）。
		var gear_chain_ok = sim.primary_type(c) == sim.CT_GEAR and uid < 0 \
			and sim._prechain_spec_for_ops(eff.get("on_play", []) as Array, cid0).is_empty()
		if sim._use_trigger_chain() and ((uid >= 0 and sim.primary_type(c) == sim.CT_UNIT) or gear_chain_ok) \
				and not eff.has("showoff"):
			var trigs = sim._collect_play_triggers(s, cid0, uid, earlier, paid_now,
				src_gear_uid)
			# 控潮者：383.3.a 的「你可以选择」在确认阶段决定——先选换位目标，
			# 选定后才把触发式技能（含薇古丝等其他同时触发）放入结算链；
			# 不选目标则本次技能不触发，若该牌只有换位效果则连链项都不产生。
			if sim._card_has_on_play_swap(cid0):
				if sim._has_swap_target(s, uid):
					sim.pending_trigger_placement = trigs
					# 先确认「是否使用技能」，确认后再选目标（维护者 2026-11-17）。
					sim.pending_target = {"side": s, "kind": "swap_confirm",
						"src_uid": uid, "cid": cid0, "options": ["使用技能", "不触发"],
						"title": "控潮者：是否使用换位技能？"}
					sim.log_line("%s 「%s」：是否使用换位技能？（确认后再选目标）" % [
						sim.side_name(s), sim.card_name(cid0)], "sys")
					return
				if sim._only_swap_ops(cid0, paid_now):
					trigs = sim._without_on_play_ops(trigs)
				else:
					for it in trigs:
						if String((it as Dictionary).get("kind", "")) == "on_play_ops":
							(it["payload"] as Dictionary)["swap_declined"] = true
			# 其他需要选单位目标的触发效果：同样先选对象（含 [法盾] 当场决定）再入链。
			var pre_spec = sim._prechain_spec_for_ops(eff.get("on_play", []), cid0)
			if not pre_spec.is_empty():
				var pt: Dictionary = (pre_spec["pt"] as Dictionary).duplicate(true)
				pt["side"] = s
				pt["kind"] = String(pre_spec["kind"])
				pt["src_uid"] = uid
				pt["cid"] = cid0
				pt["prechain"] = true
				pt["prechain_extra"] = (pre_spec["extra"] as Dictionary).duplicate(true)
				pt["title"] = String(pre_spec["title"])
				if sim._prechain_has_candidate(s, uid, pt):
					sim.pending_trigger_placement = trigs
					sim.pending_target = pt
					sim.log_line("%s 「%s」：上链前先选择效果目标（[法盾] 当场决定）" % [
						sim.side_name(s), sim.card_name(cid0)], "sys")
					return
			sim._place_trigger_items(trigs)
			return
	var cid := cid0
	# RAD [亮出] Show Off：揭示手牌中符合条件的卡，或挑选盘面上的友方对象。
	# 官方：被亮出的信息在亮出时锁定（即使之后该对象离场/战力改变，参照的仍是原始信息）。
	# 顺序口径：先亮出、亮出成功后再结算「亮出时」的后续效果（如 [获得]）。
	if eff.has("showoff"):
		var spec: Dictionary = (eff["showoff"] as Dictionary).duplicate(true)
		spec["after_ops"] = (eff.get("on_play", []) as Array).duplicate(true)
		spec["unit_uid"] = uid
		spec["active_if_showoff"] = bool(eff.get("active_if_showoff", false))
		sim.last_showoff = {}
		sim.start_showoff(s, cid, spec)
		return
	var on_play_list: Array = (eff.get("on_play", []) as Array).duplicate()
	# 「若支付了可选额外费用」的后续效果（UNL 娜美等）
	if paid_now:
		on_play_list.append_array(eff.get("on_play_if_paid", []) as Array)
	for op in on_play_list:
		var name := String(op.get("op", ""))
		# 上链前已选定目标 → 直接结算该 op，不再二次询问（[法盾] 已在确认阶段支付）
		var pk = sim._op_prechain_kind(name)
		if sim._prechain_target >= 0 and not sim._prechain_consumed and pk != "" and pk == sim._prechain_kind:
			sim._prechain_consumed = true
			sim._do_target(s, pk, uid, sim._prechain_target, sim._prechain_extra)
			continue
		if bool(op.get("require_earlier_play", false)) and not earlier:
			sim.log_line("%s 打出「%s」：[鼓舞] 条件未满足（本回合尚未打出其他牌）→ 跳过" % [
				sim.side_name(s), sim.card_name(cid)], "sys")
			continue
		# RAD 全量补完表统一走通用解释器
		if name.begins_with("rad_"):
			sim._apply_rad_op(s, cid, op as Dictionary, uid, false)
			continue
		match name:
			"flow":
				# 声明式效果流程：具体步骤见 EffectFlows.FLOWS
				sim.EffectFlow.start(sim, s, String(op.get("flow", "")),
					{"uid": uid, "cid": cid})
				continue
			"baron_pit":
				# 纳什男爵 [精确]：打出我时，如果场上没有「男爵巢穴」，则将一个
				# 「男爵巢穴」战场指示物添置到场上。若如此做，则我于「男爵巢穴」进场。
				var pit_before := int(sim.control[2])
				if not sim.pit_active:
					sim.pit_active = true
					sim.pit_ctrl = s
					sim.log_line("%s「%s」：添置「男爵巢穴」战场指示物（%s 控制）" % [
						sim.side_name(s), sim.card_name(cid), sim.side_name(s)], "gold")
				var nb = sim.unit_by_id(uid)
				if not nb.is_empty() and sim.bf_of(int(nb["col"]), int(nb["row"])) != 2:
					sim.place_unit(nb, "bf2")
					sim.log_line("  「%s」于「男爵巢穴」进场（%d,%d）" % [
						sim.card_name(cid), sim.RIFT, sim.BF_ROW], "good")
				sim.recompute_control()
				# 传奇「放逐之刃」：男爵经自身技能进场到受控战场「男爵巢穴」，
				# 属于「打出到你所控制的战场」→ 以活跃状态进场（维护者 2026-11-21 口径）。
				var nb_leg = sim.unit_by_id(uid)
				if not nb_leg.is_empty() and sim._legend_is("rad-173-167", s) \
						and int(sim.control[2]) == s and bool(nb_leg.get("exhausted", false)):
					nb_leg["exhausted"] = false
					sim.log_line("  传奇「放逐之刃」：%s 于受控战场「男爵巢穴」进场 → 以活跃状态进场" % [
						sim.card_name(cid)], "good")
				# 男爵巢穴也是战场：大龙进场确立控制权 → 视为一次征服并得分
				#（维护者 2026-11-17：「大龙进入巢穴是有分加的」）。
				if int(sim.control[2]) == s and pit_before != s:
					sim.try_score(s, 2, "conquer")
			"reveal_foe_hand":
				# 「让对手展示自己的手牌」：纯信息效果，写进战报供双方查看
				var fh_r: Array = sim.ps[1 - s]["hand"]
				sim.mark_hand_revealed(s, 1 - s)
				sim.log_line("%s「%s」：对手展示手牌（%d 张）：%s" % [
					sim.side_name(s), sim.card_name(cid), fh_r.size(),
					", ".join(fh_r.map(func(x): return sim.card_name(String(x))))], "sys")
			"peek_pick":
				# 单位牌也需要「看顶 N 张、按条件展示 1 张、其余回收」（命运编织者）
				sim._apply_spell(s, cid, [op as Dictionary])
			"discard":
				sim._queue_discard(s, cid, int(op.get("count", 0)), int(op.get("then_draw", 0)))
			"discard_draw":
				sim._auto_discard(s, int(op.get("d", 0)))
				sim.draw_cards(s, int(op.get("w", 0)))
			"draw":
				sim.EFFECT_OPS.draw(sim, s, cid, op)
			"gain_ally_best":
				# 奥义！魂佑：给予一名友方单位 [增益]
				if bool(op.get("choose", false)):
					# 没有合法目标时不能挂待决：否则玩家只看到鼠标指向线、
					# 没有任何可点单位，还会卡住结算链（2026-11-24 截图反馈）。
					var ga_any := false
					var ga_excl := bool(op.get("exclude_self", false))
					for ga_c in sim.units:
						if int(ga_c["side"]) != s:
							continue
						if ga_excl and int(ga_c["uid"]) == uid:
							continue
						ga_any = true
						break
					if not ga_any:
						sim.log_line("  「%s」：没有其他友方单位可获得 [增益] → 跳过" % [
							sim.card_name(cid)], "sys")
					else:
						sim.pending_target = {"side": s, "kind": "grant_gain_unit",
							"src_uid": uid, "cid": cid, "remaining": 1, "chosen": [],
							"exclude_self": ga_excl,
							"here": bool(op.get("here", false))}
						sim.log_line("  「%s」：选择一名友方单位获得 [增益]" % sim.card_name(cid), "sys")
				else:
					var ga_best: Dictionary = {}
					var ga_skip_self := bool(op.get("exclude_self", false))
					for ga_u in sim.units:
						if int(ga_u["side"]) != s:
							continue
						if ga_skip_self and int(ga_u["uid"]) == uid:
							continue
						if ga_best.is_empty() or sim._eff_might(ga_u) > sim._eff_might(ga_best):
							ga_best = ga_u
					if ga_best.is_empty():
						sim.log_line("%s 打出「%s」：没有友方单位可获得 [增益]" % [
							sim.side_name(s), sim.card_name(cid)], "sys")
					else:
						sim._grant_gain(ga_best)
						sim.log_line("%s 打出「%s」：给予「%s」[增益]（现 %d）" % [
							sim.side_name(s), sim.card_name(cid), sim.card_name(String(ga_best["cid"])),
							int(ga_best.get("gain", 0))], "good")
			"draw_if_gear":
				# 散装机械魄罗：控制着不少于 N 件「其他」装备 → 抽 M 张
				# 单位装备本身也是装备，但「其他」要把自己排除。
				var gmin := int(op.get("min", 3))
				var gnow = sim.gear_count_other(s, uid)
				if gnow >= gmin:
					sim.draw_cards(s, int(op.get("n", 1)))
					sim.log_line("%s 打出「%s」：控制 %d 件其他装备（≥%d）→ 抽 %d 张" % [
						sim.side_name(s), sim.card_name(cid), gnow, gmin,
						int(op.get("n", 1))], "good")
				else:
					sim.log_line("%s 打出「%s」：其他装备不足 %d 件（%d）→ 不抽牌" % [
						sim.side_name(s), sim.card_name(cid), gmin, gnow], "sys")
			"destroy_friendly_gear_then_free_gear":
				# 杰斯：可摧毁一件友方装备；若如此做 → 本回合免费打出一件费用 ≤[7] 的装备
				var fgopts: Array = []
				var fgguids: Array = []
				for fg in (sim.gear[s] as Array):
					fgopts.append(String((fg as Dictionary)["cid"]))
					fgguids.append(int((fg as Dictionary)["uid"]))
				if fgopts.is_empty():
					sim.log_line("%s 打出「%s」：没有友方装备可摧毁 → 不触发" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
				else:
					sim.pending_target = {"side": s, "kind": "jes_free_gear", "src_uid": uid,
						"cid": cid, "options": fgopts, "option_uids": fgguids}
					sim.log_line("%s 打出「%s」：选择一件友方装备摧毁；若如此做 → 免费打出一件费用 ≤[7] 的装备" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
			"gear_strip_or_destroy":
				# 盗墓贼芭芭拉：控制 ≥7 枚符文 → 选择敌方装备；已强化则解除，否则摧毁
				if (sim.ps[s]["rune_field"] as Array).size() < int(op.get("min_runes", 7)):
					sim.log_line("%s 打出「%s」：符文不足 %d 枚 → 不触发" % [
						sim.side_name(s), sim.card_name(cid), int(op.get("min_runes", 7))], "sys")
				else:
					var gopts3: Array = []
					var guids3: Array = []
					for g3 in (sim.gear[1 - s] as Array):
						gopts3.append(String(g3["cid"]))
						guids3.append(int(g3["uid"]))
					if gopts3.is_empty():
						sim.log_line("%s 打出「%s」：对手没有装备 → 效果落空" % [
							sim.side_name(s), sim.card_name(cid)], "sys")
					else:
						sim.pending_target = {"side": s, "kind": "gear_strip",
							"src_uid": uid, "cid": cid,
							"options": gopts3, "option_uids": guids3}
						sim.log_line("%s 打出「%s」：选择一件敌方装备——[已强化]则解除强化，否则摧毁" % [
							sim.side_name(s), sim.card_name(cid)], "sys")
			"gain_self":
				# 瑟提：打出时给予自身 [增益]
				var gu_g = sim.unit_by_id(uid)
				if not gu_g.is_empty():
					sim._grant_gain(gu_g, int(op.get("n", 1)))
					sim.log_line("%s 「%s」获得 [增益]（现 %d）" % [
						sim.side_name(s), sim.card_name(cid), int(gu_g["gain"])], "good")
			"forge_recycle":
				# 未来熔炉：可选摧毁此装备，从任意废牌堆回收最多 N 张牌。
				var fg_gear: Dictionary = {}
				for fg_g in (sim.gear[s] as Array):
					if String((fg_g as Dictionary).get("cid", "")) == cid:
						fg_gear = fg_g
				if fg_gear.is_empty():
					sim.log_line("  「%s」：找不到自身装备 → 不发动" % sim.card_name(cid), "sys")
				elif sim._ai_decides(s):
					sim._destroy_gear_by_uid(int(fg_gear["uid"]))
					var fg_n_ai := int(op.get("n", 4))
					var fg_pool: Array = []
					for fg_sd in [s, 1 - s]:
						for fg_c in (sim.ps[fg_sd]["trash"] as Array):
							fg_pool.append({"owner": fg_sd, "cid": String(fg_c)})
					fg_pool.sort_custom(func(a, b):
						return sim.ai_discard_value(s, String(a["cid"])) \
							> sim.ai_discard_value(s, String(b["cid"])))
					var fg_got := 0
					for fg_it in fg_pool:
						if fg_got >= fg_n_ai:
							break
						var fg_own := int((fg_it as Dictionary)["owner"])
						var fg_cid := String((fg_it as Dictionary)["cid"])
						var fg_arr: Array = sim.ps[fg_own]["trash"]
						var fg_at := fg_arr.rfind(fg_cid)
						if fg_at < 0:
							continue
						fg_arr.remove_at(fg_at)
						(sim.ps[s]["hand"] as Array).append(fg_cid)
						fg_got += 1
					sim.log_line("  「未来熔炉」：摧毁自身 → 从废牌堆回收 %d 张" % fg_got, "good")
				else:
					sim.pending_target = {"side": s, "kind": "choice", "cid": cid,
						"src_uid": uid,
						"options": ["发动：摧毁此装备，回收最多 %d 张" % int(op.get("n", 4)),
							"不发动"],
						"option_actions": [
							{"type": "forge_confirm", "n": int(op.get("n", 4))},
							{"type": "skip"}],
						"title": "未来熔炉：是否发动？"}
					sim.log_line("  「%s」：可选择摧毁自身并回收最多 %d 张" % [
						sim.card_name(cid), int(op.get("n", 4))], "sys")
			"next_units_draw":
				# 大喇叭：本回合接下来 N 次打出单位时各抽 1 张。
				sim.next_unit_draw[s] = int(sim.next_unit_draw[s]) + int(op.get("n", 3))
				sim.log_line("  「%s」：本回合接下来 %d 次打出单位时各抽 1 张" % [
					sim.card_name(cid), int(op.get("n", 3))], "good")
			"destroy_gear_optional":
				# 坚毅牧羊人：可选择摧毁一件法力费用 ≤N 的装备。
				var dgu_gears: Array = []
				var dgu_max := int(op.get("max_energy", 0))
				for dgu_sd in [1 - s, s]:
					for dgu_g in (sim.gear[dgu_sd] as Array):
						if dgu_max > 0:
							var dgu_c: Dictionary = sim.cards.get(
								String((dgu_g as Dictionary).get("cid", "")), {})
							if int(dgu_c.get("energy", 0)) > dgu_max:
								continue
						dgu_gears.append(int((dgu_g as Dictionary)["uid"]))
				if dgu_gears.is_empty():
					sim.log_line("  「%s」：没有符合条件的装备 → 跳过" % sim.card_name(cid), "sys")
				elif sim._human_controls(s) and sim.ui_reactions:
					var dgu_opts: Array = []
					var dgu_acts: Array = []
					for dgu_uid in dgu_gears:
						var dgu_g2 = sim._gear_by_uid(int(dgu_uid))
						dgu_opts.append("摧毁「%s」" % sim.card_name(String(dgu_g2.get("cid", ""))))
						dgu_acts.append({"type": "destroy_gear_by_uid", "uid": int(dgu_uid)})
					dgu_opts.append("不摧毁")
					dgu_acts.append({"type": "skip"})
					sim.pending_target = {"side": s, "kind": "choice", "cid": cid,
						"src_uid": uid, "options": dgu_opts, "option_actions": dgu_acts,
						"title": "坚毅牧羊人：是否摧毁一件装备？"}
				else:
					sim._destroy_gear_by_uid(int(dgu_gears[0]))
					sim.log_line("  「%s」：摧毁装备（AI 自动选择）" % sim.card_name(cid), "good")
			"banish_trash_assault":
				# 劲风修士：从任意废牌堆放逐一张牌 → 给予一名单位本回合 [强攻N]
				var bta_opts: Array = []
				var bta_acts: Array = []
				for bta_sd in [s, 1 - s]:
					for bta_cid_v in (sim.ps[bta_sd]["trash"] as Array):
						var bta_cid := String(bta_cid_v)
						bta_opts.append("放逐「%s」（%s 废牌堆）" % [
							sim.card_name(bta_cid), sim.side_name(bta_sd)])
						bta_acts.append({"type": "banish_trash_pick", "cid": bta_cid,
							"owner": bta_sd, "n": int(op.get("n", 2))})
				if bta_opts.is_empty():
					sim.log_line("  「%s」：双方废牌堆都为空 → 无牌可放逐" % sim.card_name(cid), "sys")
				elif sim._ai_decides(s):
					# AI：优先放逐对手废牌堆的牌，然后给己方最强单位 [强攻]。
					var bta_pick: Dictionary = bta_acts[0]
					for bta_a in bta_acts:
						if int((bta_a as Dictionary).get("owner", s)) != s:
							bta_pick = bta_a
							break
					sim._resolve_choice_action(s, bta_pick)
				else:
					sim.pending_target = {"side": s, "kind": "choice", "cid": cid,
						"src_uid": uid, "options": bta_opts,
						"option_actions": bta_acts,
						"title": "劲风修士：选择一张废牌堆卡牌放逐"}
					sim.log_line("  「%s」：选择一张废牌堆卡牌放逐" % sim.card_name(cid), "sys")
			"gain_ready_choice":
				# 野爪萨满：可选择消耗一个 [增益] → 获得 [增益] 并变为活跃
				var gr_has := false
				for gr_u in sim.units:
					if int(gr_u["side"]) == s and int(gr_u.get("gain", 0)) > 0:
						gr_has = true
						break
				if not gr_has:
					var gr_self = sim.unit_by_id(uid)
					if not gr_self.is_empty():
						sim._grant_gain(gr_self)
						sim.log_line("  「%s」：没有 [增益] 可消耗 → 获得 1 个 [增益]" % sim.card_name(cid), "good")
				else:
					sim.log_line("  「%s」：选择是否消耗 1 个 [增益]" % sim.card_name(cid), "sys")
					sim.EffectFlow.start(sim, s, "shaman_gain_ready", {"uid": uid, "cid": cid})
			"consume_gain_channel":
				# 阿不思·菲罗斯：选择消耗任意数量 [增益]，每消耗一个召出一枚休眠符文
				var cgc_total := 0
				for cg3 in sim.units:
					if int(cg3["side"]) == s:
						cgc_total += int(cg3.get("gain", 0))
				if cgc_total <= 0:
					sim.log_line("  「%s」：没有 [增益] 可消耗" % sim.card_name(cid), "sys")
				else:
					var cgc_opts: Array = []
					var cgc_acts: Array = []
					for cgc_k in range(cgc_total + 1):
						cgc_opts.append("消耗 %d 个 [增益]" % cgc_k)
						cgc_acts.append({"type": "consume_gains_channel", "n": cgc_k})
					sim.pending_target = {"side": s, "kind": "choice", "cid": cid,
						"src_uid": uid, "options": cgc_opts,
						"option_actions": cgc_acts,
						"title": "阿不思·菲罗斯：消耗 [增益] 召出符文"}
					sim.log_line("  「%s」：选择消耗多少个 [增益]" % sim.card_name(cid), "sys")
			"buff_self_s":
				var u = sim.unit_by_id(uid)
				if not u.is_empty():
					u["buff_s"] = int(u.get("buff_s", 0)) + int(op.get("n", 0))
					sim.log_line("%s 「%s」本回合战力 +%d（临时）" % [sim.side_name(s), sim.card_name(cid), int(op.get("n", 0))], "good")
			"debuff_all_enemy":
				# 千尾监视者：当你打出我时，所有敌方单位本回合 [S]-N，不得低于 floor。
				var dn_a := int(op.get("n", 0))
				var fl_a := int(op.get("floor", 0))
				var hit_a := 0
				for eu in sim.units:
					if int(eu["side"]) == s:
						continue
					var printed := int((eu.get("card", {}) as Dictionary).get("might", 0))
					eu["buff_s"] = int(eu.get("buff_s", 0)) - dn_a
					if printed + int(eu.get("buff_s", 0)) < fl_a:
						eu["buff_s"] = fl_a - printed
					hit_a += 1
					sim.log_line("  「%s」：敌方「%s」本回合 [S]-%d（现 %d）" % [
						sim.card_name(cid), sim.card_name(String(eu["cid"])), dn_a,
						sim._eff_might(eu)], "bad")
				sim.log_line("%s 打出「%s」：所有敌方单位本回合 [S]-%d（%d 名，最低 %d）" % [
					sim.side_name(s), sim.card_name(cid), dn_a, hit_a, fl_a], "good")
				# 已有伤害标记的单位减力后达到致死不立即处理（风箱 1 伤 + 千尾 -3）
				sim._kill_lethal_damaged()
			"buff_unit_s":
				# 官方原文「让一名单位本回合内[S]+N」→ 必须由你指定一名单位（不是全体）
				var nb := int(op.get("n", 0))
				if sim._prechain_target >= 0 and sim._prechain_kind == "buff_s" and not sim._prechain_consumed:
					sim._prechain_consumed = true
					sim._do_target(s, "buff_s", uid, sim._prechain_target, sim._prechain_extra)
				else:
					sim.pending_target = {"side": s, "kind": "buff_s", "src_uid": uid, "cid": cid, "n": nb}
					sim.log_line("%s 打出「%s」：选择一名单位，使其本回合内 [S]+%d" % [
						sim.side_name(s), sim.card_name(cid), nb], "sys")
			"banish_all_trash_units":
				# 受诅咒的石棺（UNL 第 13 批）：打出时放逐废牌堆中的所有单位，
				# 单位牌真正离开废牌堆、进入具名放逐区，供本牌 [T] 付费打出。
				var bt_key := String(op.get("pocket", "sarcophagus"))
				var bt_tr: Array = sim.ps[s]["trash"]
				var bt_moved: Array = []
				for bt_i in range(bt_tr.size() - 1, -1, -1):
					var bt_c := String(bt_tr[bt_i])
					if sim._is_unit_card(bt_c):
						bt_moved.append(bt_c)
						bt_tr.remove_at(bt_i)
				for bt_c2 in bt_moved:
					sim.exile_to_pocket(s, bt_key, String(bt_c2), "受诅咒的石棺打出时放逐")
				sim.log_line("%s 打出「%s」：放逐废牌堆中 %d 名单位（法术/装备留在废牌堆）" % [
					sim.side_name(s), sim.card_name(cid), bt_moved.size()], "good")
			"trash_pick_to_hand":
				# 牧灵犬：「让一名单位从你的废牌堆返回手牌」→ 由你在废牌堆里挑选
				var tr1: Array = sim.ps[s]["trash"]
				if tr1.is_empty():
					sim.log_line("%s 打出「%s」：废牌堆为空 → 无牌可取" % [sim.side_name(s), sim.card_name(cid)], "sys")
				else:
					sim.pending_target = {"side": s, "kind": "trash_to_hand", "src_uid": uid,
						"cid": cid, "options": tr1.duplicate()}
					sim.log_line("%s 打出「%s」：从废牌堆选择 1 张返回手牌（共 %d 张可选）" % [
						sim.side_name(s), sim.card_name(cid), tr1.size()], "sys")
			"recycle_card_buff":
				# 蔚：「从你的废牌堆回收一张卡牌：给予我在本回合内[S]+N」→ 挑选 + 回收到底 + 自身临时战力
				var tr2: Array = sim.ps[s]["trash"]
				if tr2.is_empty():
					sim.log_line("%s 打出「%s」：废牌堆为空 → 无法回收，不加战力" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
				else:
					sim.pending_target = {"side": s, "kind": "trash_recycle_buff", "src_uid": uid,
						"cid": cid, "n": int(op.get("n", 1)), "options": tr2.duplicate()}
					sim.log_line("%s 打出「%s」：从废牌堆选择 1 张回收（放回主牌堆底），自身本回合 [S]+%d" % [
						sim.side_name(s), sim.card_name(cid), int(op.get("n", 1))], "sys")
			"trash_play_unit_pay_power":
				# 咂魂者：从废牌堆选择一名单位打出，无视法力费用（仍需支付全部符能）
				var trw: Array = sim.ps[s]["trash"]
				var optsw: Array = []
				for tcidw in trw:
					if sim._is_unit_card(String(tcidw)):
						optsw.append(String(tcidw))
				if optsw.is_empty():
					sim.log_line("%s 打出「%s」：废牌堆里没有单位 → 效果空放" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
				else:
					sim.pending_target = {"side": s, "kind": "trash_play_power", "src_uid": uid,
						"cid": cid, "spell": false, "options": optsw}
					sim.log_line("%s 打出「%s」：从废牌堆选择 1 名单位打出（无视法力，仍需支付符能）" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
			"bounce_unit":
				# 祖安保镖：「让另一名单位从战场上返回其所属的手牌」→ 任意单位（含敌方）都可被弹回
				var etag_u := String(op.get("exclude_tag", ""))
				var allow_base_u := bool(op.get("allow_base", false))
				var on_bf := 0
				for u in sim.units:
					if int(u["uid"]) == uid:
						continue
					if not allow_base_u and sim.bf_of(int(u["col"]), int(u["row"])) == -1:
						continue
					if etag_u != "" \
							and (((u.get("card", {}) as Dictionary).get("tags", [])) as Array).has(etag_u):
						continue
					on_bf += 1
				if on_bf == 0:
					sim.log_line("%s 打出「%s」：没有可弹回的单位 → 无目标" % [sim.side_name(s), sim.card_name(cid)], "sys")
				elif sim._prechain_target >= 0 and sim._prechain_kind == "bounce" and not sim._prechain_consumed:
					sim._prechain_consumed = true
					sim._do_target(s, "bounce", uid, sim._prechain_target, sim._prechain_extra)
				else:
					sim.pending_target = {"side": s, "kind": "bounce", "src_uid": uid,
						"cid": cid, "exclude_tag": etag_u, "allow_base": allow_base_u,
						"spell": true}
					sim.log_line("%s 打出「%s」：选择一名单位，令其返回其所属手牌" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
			"enemy_hand_pick":
				# 辟心玄龙：「让一名对手展示手牌，然后从中选择一张，让对手将其弃置」
				var foe := 1 - s
				var fh: Array = sim.ps[foe]["hand"]
				sim.mark_hand_revealed(s, foe)
				if fh.is_empty():
					sim.log_line("%s 打出「%s」：对手手牌为空 → 无牌可弃" % [sim.side_name(s), sim.card_name(cid)], "sys")
				else:
					sim.pending_target = {"side": s, "kind": "enemy_hand_pick", "src_uid": uid,
						"cid": cid, "foe": foe, "options": fh.duplicate(),
						"exile_return_on_hold": bool(op.get("exile_return_on_hold", false))}
					sim.log_line("%s 打出「%s」：对手展示 %d 张手牌，由你指定其中 1 张%s" % [
						sim.side_name(s), sim.card_name(cid), fh.size(),
						"放逐（其据守时归还）" if bool(op.get("exile_return_on_hold", false)) else "弃置"], "sys")
					# 纯启发式 AI 对手：当场选牌结算，不等后续 AI tick。
					# 之前艾希的 on_play 只挂 pending_target，AI tick 没接住时
					# 表现就是「敌方打出黄艾希没有放逐我的卡」。PPO/BC 仍保留决策点。
					if sim._ai_decides(s) and not sim._policy_controls(s):
						sim.auto_resolve_target(s)
			"ban_opponent_play":
				sim.play_ban[1 - s] = true
				sim.log_line("%s 打出「%s」：对手本回合不能出牌" % [sim.side_name(s), sim.card_name(cid)], "bad")
			"draw_per_strong":
				var cnt := 0
				for u in sim.units:
					if int(u["side"]) == s and int(sim._base_card_might(u)) >= 5:
						cnt += 1
				if cnt > 0:
					sim.draw_cards(s, cnt)
					sim.log_line("%s 打出「%s」：每有 1 名强力单位(战力≥5)抽 1 → 抽 %d" % [sim.side_name(s), sim.card_name(cid), cnt], "good")
			"on_play_swap":
				# 控潮者（官方勘误）：「选择一名在其他位置受你控制的单位」
				# → 同位置（同基地/同战场）的单位不是合法目标，不能原地空换。
				sim._trigger_on_play_swap(s, uid, cid)
			"declare_tag":
				# 夺命名单 / 艾翁：宣告属性标签（声明式流程）。
				# gain=true 时该单位获得此标签（艾翁），否则记录在装备 cid 上（夺命名单）。
				var dt_gain_op := bool(op.get("gain", false))
				sim.log_line("%s 打出「%s」：宣告一种属性标签" % [
					sim.side_name(s), sim.card_name(cid)], "sys")
				sim.EffectFlow.start(sim, s,
					"ivern_declare_animal_tag" if dt_gain_op else "kill_list_declare_tag",
					{"uid": uid, "cid": cid})
			"on_play_move_base":
				# 疯狂海寇：选一名战场上的单位 → 移回其所属基地（原型落点=其部署带空格）
				var on_bf := 0
				for u in sim.units:
					if sim.bf_of(int(u["col"]), int(u["row"])) != -1:
						on_bf += 1
				if on_bf == 0:
					sim.log_line("%s 打出「%s」：战场上无单位 → 移回基地无目标，跳过" % [sim.side_name(s), sim.card_name(cid)], "sys")
				elif sim._prechain_target >= 0 and sim._prechain_kind == "move_base" and not sim._prechain_consumed:
					sim._prechain_consumed = true
					sim._do_target(s, "move_base", uid, sim._prechain_target, sim._prechain_extra)
				else:
					sim.pending_target = {"side": s, "kind": "move_base", "src_uid": uid, "cid": cid}
					sim.log_line("%s 打出「%s」触发：选择一名战场上的单位移回其基地" % [sim.side_name(s), sim.card_name(cid)], "sys")
			"spray_fruit":
				# UNL 第 15 批 · 喷射球果 unl-133-219
				# 官方原文：「当你打出此牌时，你可以选择移动一名敌方单位。
				#   当你移动一名敌方单位时，你可以选择让此牌变为休眠状态，以此[眩晕]该敌方单位。」
				# 两段「你可以选择」都由玩家真实决策；眩晕对象 = 刚移动的那名单位（不是自动最强）。
				# 边界：此触发只在「本牌自己移动敌方单位」时结算；引擎里其他卡驱动的敌方移动
				#       未挂此钩子（涉及 140 处坐标写入，逐处挂钩风险远大于收益），战报不静默吞文本。
				var sf_gu = sim._fruit_gear_uid(s, cid)
				var sf_foes: Array = []
				for sf_u in sim.units:
					if int(sf_u["side"]) != s:
						sf_foes.append(int(sf_u["uid"]))
				if sf_foes.is_empty():
					sim.log_line("%s 打出「%s」：场上无敌方单位 → 无法选择移动" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
				else:
					sim.pending_target = {"side": s, "kind": "fruit_move_choice",
						"cid": cid, "gear_uid": sf_gu,
						"options": ["移动一名敌方单位", "不移动"],
						"title": "喷射球果 · 是否移动敌方单位",
						"hint": "官方原文：当你打出此牌时，你可以选择移动一名敌方单位。"}
					sim.log_line("%s 打出「%s」：是否移动一名敌方单位？（%d 名可选）" % [
						sim.side_name(s), sim.card_name(cid), sf_foes.size()], "sys")
			"forecast":
				# 叨叨魄罗 [预知]：查看主牌堆顶 1 张，可选回收（放回牌库底）
				var deck: Array = sim.ps[s]["deck"]
				if deck.is_empty():
					sim.log_line("%s 打出「%s」：主牌堆为空 → [预知] 无牌可看" % [sim.side_name(s), sim.card_name(cid)], "sys")
				else:
					# cid 存「被查看的顶牌」而不是来源牌：看顶浮层要展示玩家真正看到的那张。
					var top_c := String(deck[deck.size() - 1])
					sim.pending_peek = {"side": s, "stage": "view", "cid": top_c,
						"src_cid": cid}
					sim.log_line("%s 打出「%s」触发：[预知] 查看主牌堆顶「%s」，可选回收" % [
						sim.side_name(s), sim.card_name(cid), sim.card_name(top_c)], "sys")
			# ---------- RAD（辉耀群星）新增 op ----------
			"global_active_lock":
				# 焰烙劫掠者：打出时所有敌方单位变为活跃；此后全局锁定由 getter 实时判定
				var woken := 0
				for u in sim.units:
					if int(u["side"]) != s and bool(u.get("exhausted", false)):
						u["exhausted"] = false
						woken += 1
				sim.log_line("%s 打出「%s」：%d 名敌方单位变为活跃；此后所有单位活跃进场、唤醒阶段不再唤醒" % [
					sim.side_name(s), sim.card_name(cid), woken], "good")
			"choose_legend":
				# 妮蔻：官方 FAQ 2 —— 用「打出它的玩家自己」构筑时勾选的传奇，
				# 不是废牌堆原主选的。该玩家主牌/备牌不含妮蔻 → 整段忽略。
				if not sim._side_has_neeko(s):
					sim.log_line("「%s」：%s 的主牌/备牌不含妮蔻 → 不获得传奇" % [
						sim.card_name(cid), sim.side_name(s)], "sys")
				else:
					var cands = sim.neeko_legend_options_for(s)
					var own_lid = sim.legend_id_for(s)
					var filtered: Array = []
					for lid in cands:
						if String(lid) != own_lid:
							filtered.append(String(lid))
					if filtered.is_empty():
						sim.log_line("「%s」：%s 没有可选的额外传奇" % [
							sim.card_name(cid), sim.side_name(s)], "sys")
					else:
						sim.pending_target = {"side": s, "kind": "choose_legend",
							"cid": cid, "src_uid": uid, "options": filtered, "spell": true}
						sim.log_line("%s 打出「%s」：从自己的传奇选择中选一名加入传奇区域" % [
							sim.side_name(s), sim.card_name(cid)], "sys")
			"predict":
				sim.EFFECT_OPS.predict(sim, s, cid, op)
			"opponent_top_play":
				sim.EFFECT_OPS.opponent_top_play(sim, s, cid, op)
			"deploy_bomb":
				# 业余爆破狂：打出「炸弹」指示物到一处战场
				sim._rad_op_deploy_bomb(s, cid, int(op.get("n", 1)))
			"spawn_coin":
				sim.EFFECT_OPS.spawn_coin(sim, s, cid, op)
			"trash_recycle":
				# 临终仪式：从废牌堆回收 N 张卡牌（放回主牌堆底）
				var trr: Array = sim.ps[s]["trash"]
				var got_rr := 0
				for _ri in range(int(op.get("n", 1))):
					if trr.is_empty():
						break
					var rc_r := String(trr.pop_back())
					(sim.ps[s]["deck"] as Array).insert(0, rc_r)
					got_rr += 1
				sim.log_line("%s 「%s」：从废牌堆回收 %d 张卡牌到牌库底" % [
					sim.side_name(s), sim.card_name(cid), got_rr], "good")
			"ready_all_units":
				sim.EFFECT_OPS.ready_all_units(sim, s, cid, op)
			"spawn_enemy_bf_tokens":
				# 战争集结：选择敌方占领战场 → 该处打出三名 1[S]「随从」指示物
				sim._rad_op_spawn_enemy_bf_tokens(s, cid, int(op.get("n", 3)), int(op.get("might", 1)))
			"both_draw":
				# 巧言说客：你与一名对手各抽 1 张
				sim._rad_op_both_draw(s, int(op.get("n", 1)))
			"destroy_friendly_then_draw":
				# 爆破增幅器：可摧毁另一个友方单位或装备 → 抽 1 张
				sim._rad_op_destroy_friendly_then_draw(s, cid, int(op.get("n", 1)))
			# ---------- SFD（铸魂淬炼）新增 op ----------
			"weaponmaster":
				# [百炼]：打出时可为自身装配你控制的一件装备
				if uid >= 0:
					sim._weaponmaster_attach(s, uid)
			"burn1_unit_buff":
				# 遗落圣物：[燃烧1]；烧到单位牌 → 选择一名友方单位获得等量 [S]
				sim._burn1_unit_buff(s, false)
			"pay_power_stun_enemy":
				# 雷霆之怒 玛萨：可选择额外支付[C] → 眩晕战场上的一名敌方单位
				var own_dom_p = sim.domain_key_of(c)
				if sim.field_runes_of(s, own_dom_p) < 1:
					sim.log_line("%s 打出「%s」：没有 [%s] 符能可支付额外费用 → 不眩晕" % [
						sim.side_name(s), sim.card_name(cid), sim.domain_label(own_dom_p)], "sys")
				elif sim._spell_targets(s, true, 0, "enemy").is_empty():
					sim.log_line("%s 打出「%s」：战场上没有敌方单位 → 不支付额外费用" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
				else:
					sim._pay_single(s, {"power": 1, "domain": own_dom_p})
					sim.log_line("%s 打出「%s」：支付 [C] 作为额外费用" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
					sim.pending_target = {"side": s, "kind": "stun_s", "src_uid": uid,
						"cid": cid, "spell": true, "bf_only": true, "scope": "enemy"}
					sim.log_line("  → 选择战场上的一名敌方单位 [眩晕]", "sys")
			"move_empower":
				# 黑心商人：解除一个受你控制物体的强化 → 强化一个传奇/单位/装备。
				# 人类分两步真实选择（解除谁的强化 / 谁获得强化）；AI / 无头保持自动。
				sim._move_empower_offer(s, cid)
			"bounce_friendly_then_enemy":
				# 海渊巨兽：另一名友方与一名敌方返回手牌
				var pair_ok := false
				for u in sim.units:
					if int(u["side"]) == s and int(u["uid"]) != uid \
							and sim.bf_of(int(u["col"]), int(u["row"])) != -1:
						pair_ok = true
						break
				if not pair_ok:
					sim.log_line("%s 打出「%s」：没有其他友方战场单位 → 不弹回" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
				else:
					sim.pending_target = {"side": s, "kind": "bounce_friendly_then_enemy",
						"src_uid": uid, "cid": cid}
					sim.log_line("%s 打出「%s」：选择另一名友方战场单位返回手牌" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
			"showoff_gain":
				# 暗巷守护者：亮出成功 → [获得][A]
				if not sim.last_showoff.is_empty():
					sim.add_resource(s, int(op.get("energy", 0)), int(op.get("power", 0)), "")
					sim.log_line("  [亮出]成功 → 获得资源" % [], "good")
				else:
					sim.log_line("  未亮出 → 无 [获得] 效果", "sys")
			# ---------- UNL（破限）新增 op ----------
			"gain_xp":
				sim.EFFECT_OPS.gain_xp(sim, s, cid, op)
			"gain_xp_per_ally":
				# 严厉军士：场上每有一名友方单位 → 获得 N 经验
				var gpa := 0
				for u_g in sim.units:
					if int(u_g["side"]) == s:
						gpa += 1
				var gpa_n := gpa * int(op.get("n", 1))
				if gpa_n > 0:
					sim.gain_xp(s, gpa_n)
					sim.log_line("  「%s」：场上 %d 名友方单位 → 获得 %d 经验" % [
						sim.card_name(cid), gpa, gpa_n], "good")
			"draw_if_level":
				if sim.level_ok(s, int(op.get("level", 1))):
					sim.draw_cards(s, int(op.get("n", 1)))
					sim.log_line("  [等级%d] 达标 → 抽 %d 张" % [
						int(op.get("level", 1)), int(op.get("n", 1))], "good")
				else:
					sim.log_line("  [等级%d] 未达标 → 不抽牌" % int(op.get("level", 1)), "sys")
			"bounce_ally_bf":
				# 阴森药剂师：一名战场上的友方单位返回其所属手牌
				var ally_bf := []
				for au in sim.units:
					if int(au["side"]) == s and int(au["uid"]) != uid \
							and sim.bf_of(int(au["col"]), int(au["row"])) != -1:
						ally_bf.append(au)
				if ally_bf.is_empty():
					sim.log_line("%s 打出「%s」：没有其他友方战场单位 → 跳过" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
				else:
					sim.pending_target = {"side": s, "kind": "bounce", "src_uid": uid,
						"cid": cid, "scope": "own"}
					sim.log_line("%s 打出「%s」：选择一名战场上的友方单位返回手牌" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
			"assault_ally_here":
				# 布罗梅因领主：打出时让此处的其他友方单位本回合获得 [强攻N]
				var bu: Dictionary = sim.unit_by_id(uid)
				var here_bf: int = sim.bf_of(int(bu.get("col", -1)), int(bu.get("row", -1))) if not bu.is_empty() else -1
				var cnt_a := 0
				for au in sim.units:
					if int(au["side"]) == s and int(au["uid"]) != uid \
							and sim.bf_of(int(au["col"]), int(au["row"])) == here_bf:
						au["assault_s"] = int(au.get("assault_s", 0)) + int(op.get("n", 1))
						cnt_a += 1
				sim.log_line("  「%s」：此处 %d 名其他友方本回合获得 [强攻%d]" % [
					sim.card_name(cid), cnt_a, int(op.get("n", 1))], "good")
			"draw_if_allies_might":
				# 均衡门徒：其他友方单位总战力 ≥N → 抽牌
				var total_m := 0
				for au in sim.units:
					if int(au["side"]) == s and int(au["uid"]) != uid:
						total_m += sim._eff_might(au)
				var need_m := int(op.get("n", 5))
				if total_m >= need_m:
					sim.draw_cards(s, int(op.get("draw", 1)))
					sim.log_line("  「%s」：其他友方总战力 %d ≥ %d → 抽 %d 张" % [
						sim.card_name(cid), total_m, need_m, int(op.get("draw", 1))], "good")
				else:
					sim.log_line("  「%s」：其他友方总战力 %d < %d → 不抽牌" % [
						sim.card_name(cid), total_m, need_m], "sys")
			"ready_runes":
				sim.EFFECT_OPS.ready_runes(sim, s, cid, op, 1)
			"pay_stun":
				# 凯南：打出时「可以」支付 N → 眩晕一名单位（付不起则跳过）
				var pay_n := int(op.get("n", 2))
				if sim.available_energy(s) < pay_n:
					sim.log_line("  「%s」：支付 [%d] 不足 → 不眩晕" % [sim.card_name(cid), pay_n], "sys")
					continue
				if (sim._human_controls(s) or sim._policy_controls(s)):
					sim._rad_pick(s, cid, [0, 1],
						{"op": "pay_stun_confirm", "n": pay_n}, uid, "text",
						"支付 [%d] 眩晕一名单位？" % pay_n)
					continue
				sim._pay_single(s, {"energy": pay_n})
				sim.sync_rune_counters(s)
				if sim._spell_targets(s, false, 0, "any").is_empty():
					sim.log_line("  「%s」：支付 [%d] 但场上无单位可眩晕" % [sim.card_name(cid), pay_n], "sys")
				else:
					sim.pending_target = {"side": s, "kind": "stun_s", "src_uid": uid,
						"cid": cid, "spell": true}
					sim.log_line("  「%s」：支付 [%d] → 选择一名单位眩晕" % [sim.card_name(cid), pay_n], "sys")
			"optional_discard_spawn_token":
				# 劫：你可以弃置一张手牌作为额外费用 → 打出一名 0[S]「影分身」
				if (sim.ps[s]["hand"] as Array).is_empty():
					sim.log_line("  「%s」：手牌为空 → 不支付额外费用，不召唤" % sim.card_name(cid), "sys")
					continue
				sim._queue_discard(s, cid, 1)
				sim._spawn_shadow_clone_token(s)
				sim.log_line("  「%s」：弃置 1 张手牌 → 打出 1 名 0[S]「影分身」" % [
					sim.card_name(cid)], "good")
			"damage":
				# 通用伤害 op（RAD 微光泳者等）
				var dn := int(op.get("n", 0))
				if bool(op.get("if_extra_paid", false)) and not bool(op.get("extra_paid", false)):
					sim.log_line("  未支付额外费用 → 不造成伤害", "sys")
				elif sim._prechain_target >= 0 and sim._prechain_kind == "spell_damage" and not sim._prechain_consumed:
					sim._prechain_consumed = true
					sim._do_target(s, "spell_damage", uid, sim._prechain_target, sim._prechain_extra)
				else:
					var d_bf_only := bool(op.get("bf_only", false))
					var d_scope := String(op.get("scope", "any"))
					var cands = sim._spell_targets(s, d_bf_only, 0, d_scope)
					if cands.is_empty():
						sim.log_line("  没有合法目标 → 伤害落空", "sys")
					else:
						sim.pending_target = {"side": s, "kind": "spell_damage", "src_uid": uid,
							"cid": cid, "spell": true, "n": dn, "bf_only": d_bf_only,
							"scope": d_scope, "draw_on_kill": bool(op.get("draw_on_kill", false)),
							"shots": 1}
			"declare_spell_ban":
				# 坠落猫咪：宣告一个法术名。人类从双方牌库/手牌的合法法术里选；AI 选费用最高。
				var ban_opts: Array = []
				var ban_acts: Array = []
				var ban_seen: Dictionary = {}
				for sd_b in range(2):
					var pool_b: Array = (sim.ps[sd_b]["deck"] as Array) + (sim.ps[sd_b]["hand"] as Array)
					for hc_b in pool_b:
						var hc_id := String(hc_b)
						var cd_b: Dictionary = sim.cards.get(hc_id, {})
						if sim.primary_type(cd_b) != sim.CT_SPELL or ban_seen.has(hc_id):
							continue
						ban_seen[hc_id] = true
						ban_opts.append(sim.card_name(hc_id))
						ban_acts.append({"type": "declare_ban", "cid": hc_id})
				if ban_opts.is_empty():
					sim.log_line("  「%s」：没有可宣告的法术 → 宣告落空" % sim.card_name(cid), "sys")
				elif sim.ui_reactions and not sim._ai_decides(s):
					sim.pending_target = {"side": s, "kind": "choice", "cid": cid,
						"src_uid": uid, "title": "坠落猫咪：宣告一个法术名",
						"options": ban_opts, "option_actions": ban_acts}
					sim.log_line("  「%s」：选择要宣告的法术名" % sim.card_name(cid), "sys")
				else:
					var best_nm := ""
					var best_e := -1
					for sd_b2 in range(2):
						var pool_b2: Array = (sim.ps[sd_b2]["deck"] as Array) + (sim.ps[sd_b2]["hand"] as Array)
						for hc_b2 in pool_b2:
							var cd_b2: Dictionary = sim.cards.get(String(hc_b2), {})
							if sim.primary_type(cd_b2) != sim.CT_SPELL:
								continue
							if int(cd_b2.get("energy", 0)) > best_e:
								best_e = int(cd_b2.get("energy", 0))
								best_nm = sim.card_name(String(hc_b2))
					sim.spell_ban_name[1 - s] = best_nm
					sim.log_line("  「%s」：宣告法术「%s」→ 对手无法打出与其同名的法术" % [
						sim.card_name(cid), best_nm], "gold")
			# ---------- SFD 第 4 批（单位 on_play） ----------
			"banish_top_play":
				# 钟塔守护者类：放逐牌库顶并允许立即免费打出
				var btp_u = sim.unit_by_id(uid)
				if btp_u.is_empty():
					btp_u = {"uid": uid, "cid": cid, "side": s}
				sim._run_death_op(s, btp_u, op)
			"anvil_banish":
				sim.EFFECT_OPS.anvil_banish(sim, s, cid, op, src_gear_uid)
			"spawn_token":
				sim.EFFECT_OPS.spawn_token(sim, s, cid, op)
			"spawn_token_here":
				# 皇家守卫：如果我在战场上 → 在此处打出一名指示物
				# UNL 第 13 批：copy_of="self" → 指示物改为「我的复制体」（赐面守侍），
				# 继承战力 / 费用 / 标签 / 技能关键词 / [瞬息]，落点与源单位同处战场。
				var sh_u = sim.unit_by_id(uid)
				var sh_bf := -1
				if not sh_u.is_empty():
					sh_bf = sim.bf_of(int(sh_u["col"]), int(sh_u["row"]))
				if sh_u.is_empty():
					sim.log_line("%s 打出「%s」：来源单位已离场 → 不生成指示物" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
				elif String(op.get("copy_of", "")) == "self":
					var sh_op := {"token_name": String(op.get("token_name", "映像")),
						"active": bool(op.get("active", false)),
						"fleeting": bool(op.get("fleeting", false))}
					for _sci in range(int(op.get("n", 1))):
						sim._spawn_copy_of(s, sh_u, cid, sh_op, sh_bf)
				else:
					for _sti in range(int(op.get("n", 1))):
						if sh_bf >= 0:
							sim._spawn_token_at(s, int(op.get("might", 1)), sh_bf,
								bool(op.get("active", false)),
								String(op.get("token_name", "随从")),
								(op.get("kw", {}) as Dictionary),
								bool(op.get("fleeting", false)))
						else:
							# 在基地打出：官方「此处」= 基地，同样生成随从（不再静默跳过）。
							sim._spawn_token(s, int(op.get("might", 1)),
								String(op.get("token_name", "随从")),
								(op.get("kw", {}) as Dictionary),
								bool(op.get("active", false)),
								bool(op.get("fleeting", false)))
			"spawn_token_opponent":
				# 移动栖木：让对手在其基地打出一名指示物
				var so_n := int(op.get("n", 1))
				var so_m := int(op.get("might", 1))
				var so_name := String(op.get("token_name", "随从"))
				var so_kw: Dictionary = op.get("kw", {})
				for _soi in range(so_n):
					sim._spawn_token(1 - s, so_m, so_name, so_kw)
				sim.log_line("  「%s」：%s 打出 %d 名 %d[S]「%s」" % [
					sim.card_name(cid), sim.side_name(1 - s), so_n, so_m, so_name], "sys")
			"opp_discard":
				# 魅惑之灵：让对手弃 N 张手牌
				var od_n := int(op.get("n", 1))
				if (sim.ps[1 - s]["hand"] as Array).is_empty():
					sim.log_line("  「%s」：%s 手牌为空 → 无牌可弃" % [
						sim.card_name(cid), sim.side_name(1 - s)], "sys")
				else:
					sim._auto_discard(1 - s, od_n)
					sim.log_line("  「%s」：%s 弃置 %d 张手牌" % [
						sim.card_name(cid), sim.side_name(1 - s), od_n], "sys")
			"bounce_all_weak":
				# 提灯海煞：所有战力不高于 N 的单位返回其所属手牌
				var bw_n := int(op.get("n", 2))
				var bw_cnt := 0
				for bw_u in sim.units.duplicate():
					if sim._eff_might(bw_u) > bw_n:
						continue
					var bw_side := int(bw_u["side"])
					sim.detach_gear_of(int(bw_u["uid"]))
					sim.units.erase(bw_u)
					if String(bw_u["cid"]) != "":
						(sim.ps[bw_side]["hand"] as Array).append(String(bw_u["cid"]))
					bw_cnt += 1
				sim.recompute_control()
				sim.log_line("  「%s」：%d 名不高于 %d[S] 的单位返回手牌" % [
					sim.card_name(cid), bw_cnt, bw_n], "good")
			"trash_tag_unit_to_hand":
				# 星獒：让废牌堆中一名指定标签的单位返回手牌
				var tth_tags: Array = op.get("tags", [])
				var tr_h: Array = sim.ps[s]["trash"]
				var th_found := -1
				for i_th in range(tr_h.size() - 1, -1, -1):
					var th_cid := String(tr_h[i_th])
					var th_cd: Dictionary = sim.cards.get(th_cid, {})
					if sim.primary_type(th_cd) != sim.CT_UNIT:
						continue
					var th_tags: Array = th_cd.get("tags", [])
					var th_ok := false
					for th_tag in tth_tags:
						if th_tags.has(String(th_tag)):
							th_ok = true
							break
					if th_ok:
						th_found = i_th
						break
				if th_found < 0:
					sim.log_line("  「%s」：废牌堆没有符合条件的单位 → 效果落空" % [
						sim.card_name(cid)], "sys")
				else:
					var th_got := String(tr_h[th_found])
					tr_h.remove_at(th_found)
					(sim.ps[s]["hand"] as Array).append(th_got)
					sim.log_line("  「%s」：废牌堆中的「%s」返回手牌" % [
						sim.card_name(cid), sim.card_name(th_got)], "good")
			"stun_enemy_any":
				# UNL 娜美 / 烈阳盾卫：选择一名单位眩晕
				if bool(op.get("choose", false)):
					var se_any := false
					for se_u in sim.units:
						if int(se_u["side"]) != s:
							se_any = true
							break
					if se_any:
						sim.pending_target = {"side": s, "kind": "stun_s", "src_uid": uid,
							"cid": cid, "spell": true, "scope": "enemy"}
						sim.log_line("  「%s」：选择一名敌方单位眩晕" % sim.card_name(cid), "sys")
						continue
				var se_v: Dictionary = {}
				for se_u in sim.units:
					if int(se_u["side"]) == s:
						continue
					if se_v.is_empty() or sim._eff_might(se_u) > sim._eff_might(se_v):
						se_v = se_u
				if se_v.is_empty():
					sim.log_line("  「%s」：没有敌方单位 → [眩晕] 效果空放" % [
						sim.card_name(cid)], "sys")
				elif sim.shield_gate(s, se_v):
					se_v["stunned"] = true
					sim.log_line("  「%s」：眩晕敌方「%s」" % [
						sim.card_name(cid), sim.card_name(String(se_v["cid"]))], "bad")
			"stun_or_destroy_enemy":
				# 烈阳首领：选择一名敌方单位；已被眩晕则改为摧毁
				var sd_any := false
				for sd_u in sim.units:
					if int(sd_u["side"]) != s:
						sd_any = true
						break
				if sd_any:
					sim.pending_target = {"side": s, "kind": "stun_s", "src_uid": uid,
						"cid": cid, "spell": true, "scope": "enemy",
						"destroy_if_stunned": true}
					sim.log_line("  「%s」：选择一名敌方单位（已眩晕则摧毁）" % sim.card_name(cid), "sys")
				else:
					sim.log_line("  「%s」：没有敌方单位 → 效果空放" % sim.card_name(cid), "sys")
			"channel_runes":
				# 雷爪氏族熊人 / 先锋：召出 N 枚休眠符文
				var cr_n := int(op.get("n", 1))
				var cr_got = sim.channel_exhausted_rune(s, cr_n)
				sim.log_line("  「%s」：召出 %d 枚休眠符文" % [sim.card_name(cid), cr_got], "good")
			"ready_other_ally":
				# 大副：选择另一名友方单位变为活跃
				var ro_any := false
				for ro_u in sim.units:
					if int(ro_u["side"]) == s and int(ro_u["uid"]) != uid \
							and bool(ro_u.get("exhausted", false)):
						ro_any = true
						break
				if not ro_any:
					sim.log_line("  「%s」：没有其他休眠友方 → 效果空放" % sim.card_name(cid), "sys")
				else:
					sim.pending_target = {"side": s, "kind": "ready_unit",
						"src_uid": uid, "cid": cid, "spell": true}
					sim.log_line("  「%s」：选择一名其他友方单位变为活跃" % sim.card_name(cid), "sys")
			"ready_other_object":
				# 杰斯：「除我以外且处于休眠状态的一个物体」变为活跃（单位/装备/符文/传奇）。
				var roo_cands = sim._ready_object_candidates(s, uid)
				if roo_cands.is_empty():
					sim.log_line("  「%s」：没有其他休眠物体 → 效果空放" % sim.card_name(cid), "sys")
				elif sim._human_controls(s) and sim.ui_reactions:
					sim.begin_ready_object_pick(s, 1,
						"「%s」：让除我以外的一个休眠物体变为活跃" % sim.card_name(cid), uid)
				else:
					sim._auto_ready_best(s, roo_cands, 1, uid)
			"ready_self":
				var rs_self = sim.unit_by_id(uid)
				if not rs_self.is_empty() and bool(rs_self.get("exhausted", false)):
					rs_self["exhausted"] = false
					sim._on_unit_ready(rs_self)
					sim.log_line("  「%s」：变为活跃" % sim.card_name(cid), "good")
			"debuff_unit_s":
				# 爆裂球果仙灵：让一名单位本回合 [S]-N，由玩家/AI 选目标
				sim.pending_target = {"side": s, "kind": "debuff_s", "src_uid": uid,
					"cid": cid, "spell": true, "n": int(op.get("n", 1)),
					"scope": String(op.get("scope", "any")),
					"floor": int(op.get("floor", 0))}
				sim.log_line("  「%s」：选择一名单位，本回合 [S]-%d" % [
					sim.card_name(cid), int(op.get("n", 1))], "sys")
			"gain_draw_if_tag":
				# 魄罗牧者：场上有指定标签的友方单位 → 获得 [增益] 并抽 1
				var gdt := String(op.get("tag", ""))
				var gdt_ok := false
				for gdt_u in sim.units:
					if int(gdt_u["side"]) != s:
						continue
					if (((gdt_u.get("card", {}) as Dictionary).get("tags", [])) as Array).has(gdt):
						gdt_ok = true
						break
				var gdt_self = sim.unit_by_id(uid)
				if gdt_ok and not gdt_self.is_empty():
					sim._grant_gain(gdt_self)
					sim.draw_cards(s, int(op.get("draw", 1)))
					sim.log_line("  「%s」：场上有「%s」单位 → 获得 [增益] 并抽 1" % [
						sim.card_name(cid), gdt], "good")
				else:
					sim.log_line("  「%s」：场上有「%s」单位 → 未满足，效果不触发" % [
						sim.card_name(cid), gdt], "sys")
			"mutual_damage_might":
				# 食肉蛇藤：选择一名敌方单位，双方各以自身战力互殴
				if sim._spell_targets(s, false, 0, "enemy").is_empty():
					sim.log_line("  「%s」：没有敌方单位 → 效果空放" % sim.card_name(cid), "sys")
				else:
					sim.pending_target = {"side": s, "kind": "mutual_damage",
						"src_uid": uid, "cid": cid, "spell": true}
					sim.log_line("  「%s」：选择一名敌方单位互相造成伤害" % sim.card_name(cid), "sys")
			"pull_enemy_to_here":
				# 布里茨：打出到战场 → 可选择将一名敌方单位拉到此处
				var pe_u = sim.unit_by_id(uid)
				var pe_bf = sim.bf_of(int(pe_u.get("col", -1)), int(pe_u.get("row", -1))) \
					if not pe_u.is_empty() else -1
				var pe_any := false
				if pe_bf >= 0:
					for pe_e in sim.units:
						if int(pe_e["side"]) != s and sim.bf_of(int(pe_e["col"]),
								int(pe_e["row"])) != pe_bf:
							pe_any = true
							break
				if pe_any:
					sim.pending_target = {"side": s, "kind": "pull_enemy_here",
						"src_uid": uid, "cid": cid, "spell": false, "bf": pe_bf}
					sim.log_line("  「%s」：选择一名敌方单位拉到此处（可取消）" % sim.card_name(cid), "sys")
				else:
					sim.log_line("  「%s」：没有可拉动的敌方单位" % sim.card_name(cid), "sys")
			"bounce_if_bf_four":
				# 祸心陌客：该处有不少于四名单位 → 可选择一名敌方单位返回手牌。
				# 「选择一处战场」由候选列表体现：每个候选 = 某个满足条件战场上的敌方单位。
				var bif_opts: Array = []
				var bif_acts: Array = []
				for bif_bf in [0, 1]:
					var bif_total: int = sim.units_in_bf(0, bif_bf).size() \
						+ sim.units_in_bf(1, bif_bf).size()
					if bif_total < 4:
						continue
					for bif_e in sim.units_in_bf(1 - s, bif_bf):
						if not sim.shield_affordable(s, bif_e):
							continue
						bif_opts.append("弹回「%s」%d[S]（战场 %s）" % [
							sim.card_name(String(bif_e["cid"])), sim._eff_might(bif_e),
							"A" if bif_bf == 0 else "B"])
						bif_acts.append({"type": "bounce_enemy_unit",
							"uid": int(bif_e["uid"])})
				if bif_opts.is_empty():
					sim.log_line("  「%s」：没有单位≥4的战场或没有可弹回的敌方单位 → 效果落空" % [
						sim.card_name(cid)], "sys")
				else:
					bif_opts.append("不弹回")
					bif_acts.append({"type": "skip"})
					sim.pending_target = {"side": s, "kind": "choice", "cid": cid,
						"src_uid": uid, "options": bif_opts,
						"option_actions": bif_acts,
						"title": "祸心陌客：选择要弹回的敌方单位"}
					sim.log_line("  「%s」：选择弹回一名敌方单位（或跳过）" % sim.card_name(cid), "sys")
			"optional_move_ally_here_base":
				# 冷面摆渡人：打出到一处战场时，你可以选择将此处另一名友方移回基地。
				var mab_u = sim.unit_by_id(uid)
				var mab_bf = sim.bf_of(int(mab_u.get("col", -1)), int(mab_u.get("row", -1))) \
					if not mab_u.is_empty() else -1
				var mab_cands: Array = []
				if mab_bf >= 0:
					for mab_x in sim.units:
						if int(mab_x["side"]) != s or int(mab_x["uid"]) == uid:
							continue
						if sim.bf_of(int(mab_x["col"]), int(mab_x["row"])) != mab_bf:
							continue
						mab_cands.append(mab_x)
				if mab_cands.is_empty():
					sim.log_line("  「%s」：此处没有其他友方单位可移回基地" % sim.card_name(cid), "sys")
				elif (not sim.ui_reactions or (sim.mode == "AI" and (sim._ai_side_of(s)))) \
						or not sim.pending_target.is_empty():
					# AI / 无头 / 已有待决浮层：自动移回第一名。
					sim._move_unit_to_base(mab_cands[0])
					sim.log_line("  「%s」：将此处「%s」移回基地" % [
						sim.card_name(cid), sim.card_name(String(mab_cands[0]["cid"]))], "good")
				else:
					var mab_opts: Array = []
					var mab_acts: Array = []
					for mab_c in mab_cands:
						mab_opts.append("移回基地：单位「%s」" % sim.card_name(String(mab_c["cid"])))
						mab_acts.append({"type": "move_ally_base", "uid": int(mab_c["uid"])})
					mab_opts.append("不移动")
					mab_acts.append({"type": "skip"})
					sim.pending_target = {"side": s, "kind": "choice", "cid": cid,
						"src_uid": uid, "options": mab_opts, "option_actions": mab_acts,
						"title": "冷面摆渡人：是否把此处另一名友方移回基地？",
						"description": "官方原文：当你将我打出到一处战场时，你可以选择将此处你控制的另一名单位移动到你的基地。"}
					sim.log_line("  「%s」：选择是否将此处另一名友方移回基地" % [
						sim.card_name(cid)], "sys")
			"each_player_destroy_unit":
				# UNL 安全检查员：每名玩家必须摧毁自己的一名单位；支付额外费用者免除
				for ds in [s, 1 - s]:
					var skip_me: bool = ds == s \
						and paid_now \
						and bool(op.get("skip_self_if_paid", true))
					if skip_me:
						sim.log_line("  「%s」：已支付额外费用 → %s 无需摧毁单位" % [
							sim.card_name(cid), sim.side_name(ds)], "good")
						continue
					var dk_v: Dictionary = {}
					for dk_u in sim.units:
						if int(dk_u["side"]) != ds or int(dk_u["uid"]) == uid:
							continue
						if dk_v.is_empty() or sim._eff_might(dk_u) < sim._eff_might(dk_v):
							dk_v = dk_u
					if dk_v.is_empty():
						sim.log_line("  「%s」：%s 没有其他单位可摧毁" % [
							sim.card_name(cid), sim.side_name(ds)], "sys")
					else:
						sim.log_line("  「%s」：%s 摧毁「%s」" % [
							sim.card_name(cid), sim.side_name(ds),
							sim.card_name(String(dk_v["cid"]))], "bad")
						sim.kill_unit(dk_v)
			"defender_allies_here":
				# UNL 环刃舞者：此处的其他友方单位本回合获得 [坚守N]
				var da_src = sim.unit_by_id(uid)
				var da_bf := -1
				if not da_src.is_empty():
					da_bf = sim.bf_of(int(da_src["col"]), int(da_src["row"]))
				var da_n := 0
				var da_amt := int(op.get("n", 1))
				for da_u in sim.units:
					if int(da_u["side"]) != s or int(da_u["uid"]) == uid:
						continue
					if da_bf < 0 or sim.bf_of(int(da_u["col"]), int(da_u["row"])) != da_bf:
						continue
					da_u["defender_s"] = int(da_u.get("defender_s", 0)) + da_amt
					da_n += 1
				sim.log_line("  「%s」：此处 %d 名其他友方本回合获得 [坚守%d]" % [
					sim.card_name(cid), da_n, da_amt], "good")
			"damage_one_each_location":
				# UNL 远古巨龙：在每个位置选择最多一名敌方单位，造成 N 点伤害。
				# 上链前已真实选好（each_location_damage）：结算时按「选目标时的原位置」
				# 校验——官方 FAQ 62：目标被闪现移回基地后不再满足该位置的目标限制，
				# 不受伤；目标关系随同一游戏物体持续，但伤害条件不再成立。
				var dg_n := int(op.get("n", 1))
				# 显式预选（人类 / 策略）优先：chosen 为空表示「每个位置都跳过」，
				# 不能回落到自动模式（FAQ 62）。
				var dg_explicit: bool = sim._prechain_kind == "each_location_damage"
				var dg_picked: Array = []
				if dg_explicit:
					sim._prechain_consumed = true
					dg_picked = (sim._prechain_extra.get("chosen", []) as Array).duplicate()
				# FAQ 50：伤害逐位置结算时，亥宿目标可能先被摧毁；必须在开打前
				# 用完整的已选集合判定「本次施放全局无视法盾」。
				var dg_ignore_sh: bool = bool(sim._selected_has_world_shell(dg_picked))
				if dg_explicit:
					if dg_picked.is_empty():
						sim.log_line("  「远古巨龙」：每个位置都未选目标 → 不造成伤害", "sys")
					for dg_pv in dg_picked:
						var dg_p: Dictionary = dg_pv as Dictionary
						var dg_pu = sim.unit_by_id(int(dg_p.get("uid", -1)))
						if dg_pu.is_empty():
							continue
						var dg_orig := int(dg_p.get("loc", -2))
						if sim.bf_of(int(dg_pu["col"]), int(dg_pu["row"])) != dg_orig:
							sim.log_line("  「远古巨龙」：「%s」已离开原位置 → 不满足目标限制，不受伤" % [
								sim.card_name(String(dg_pu["cid"]))], "sys")
							continue
						if dg_ignore_sh or sim.shield_gate(s, dg_pu, dg_picked):
							sim._rad_hit(dg_pu, dg_n, cid)
				else:
					# 无交互 / 未预选（AI / 无头推演）：沿用自动挑每个位置最强敌方。
					for dg_loc in [-1, 0, 1]:
						var dg_v: Dictionary = {}
						for dg_u in sim.units:
							if int(dg_u["side"]) == s:
								continue
							if sim.bf_of(int(dg_u["col"]), int(dg_u["row"])) != int(dg_loc):
								continue
							if dg_v.is_empty() or sim._eff_might(dg_u) > sim._eff_might(dg_v):
								dg_v = dg_u
						if dg_v.is_empty():
							continue
						if sim.shield_gate(s, dg_v):
							sim._rad_hit(dg_v, dg_n, cid)
			"ready_tag_ally":
				# 泡泡机：让另一名指定属性友方变为活跃
				var rt_tag := String(op.get("tag", "Mech"))
				var rt_best: Dictionary = {}
				for u_r in sim.units:
					if int(u_r["side"]) != s or int(u_r["uid"]) == uid:
						continue
					if not (((u_r.get("card", {}) as Dictionary).get("tags", [])) as Array).has(rt_tag):
						continue
					if not bool(u_r.get("exhausted", false)):
						continue
					if rt_best.is_empty() or sim._eff_might(u_r) > sim._eff_might(rt_best):
						rt_best = u_r
				if rt_best.is_empty():
					sim.log_line("%s 打出「%s」：没有休眠的 [%s] 友方 → 效果落空" % [
						sim.side_name(s), sim.card_name(cid), rt_tag], "sys")
				else:
					rt_best["exhausted"] = false
					sim._on_unit_ready(rt_best)
					sim.log_line("  「%s」：让「%s」变为活跃" % [
						sim.card_name(cid), sim.card_name(String(rt_best["cid"]))], "good")
			"destroy_enemy_max":
				# 流沙术士：摧毁一名战力不高于上限的敌方单位
				var dm_max := int(op.get("max_might", 3))
				if bool(op.get("choose", false)):
					var dm_any := false
					for u_d in sim.units:
						if int(u_d["side"]) != s and sim._eff_might(u_d) <= dm_max:
							dm_any = true
							break
					if dm_any:
						sim.pending_target = {"side": s, "kind": "destroy_unit",
							"src_uid": uid, "cid": cid, "spell": true,
							"scope": "enemy", "max_might": dm_max}
						sim.log_line("  「%s」：选择一名敌方单位摧毁" % sim.card_name(cid), "sys")
						continue
				var dm_best: Dictionary = {}
				for u_d in sim.units:
					if int(u_d["side"]) == s or sim._eff_might(u_d) > dm_max:
						continue
					if dm_best.is_empty() or sim._eff_might(u_d) > sim._eff_might(dm_best):
						dm_best = u_d
				if dm_best.is_empty():
					sim.log_line("%s 打出「%s」：没有 ≤%d[S] 的敌方单位可摧毁" % [
						sim.side_name(s), sim.card_name(cid), dm_max], "sys")
				elif sim.shield_gate(s, dm_best):
					sim.log_line("  「%s」：摧毁「%s」（%d[S]）" % [
						sim.card_name(cid), sim.card_name(String(dm_best["cid"])), sim._eff_might(dm_best)], "bad")
					sim.kill_unit(dm_best)
			"destroy_gear":
				sim.EFFECT_OPS.destroy_gear(sim, s, cid, op, false)
			"destroy_gear_low_then_coin":
				# 暗巷神偷：摧毁一件法力 ≤N 的装备 → 打出一个休眠「金币」
				var lg_max := int(op.get("max_energy", 1))
				var lg_pick: Dictionary = {}
				for lg_s in [1 - s, s]:
					for g_l in (sim.gear[lg_s] as Array):
						var gc_l: Dictionary = sim.cards.get(String((g_l as Dictionary)["cid"]), {})
						if int(gc_l.get("energy", 0)) > lg_max:
							continue
						lg_pick = g_l
						break
					if not lg_pick.is_empty():
						break
				if lg_pick.is_empty():
					sim.log_line("%s 打出「%s」：没有法力 ≤%d 的装备可摧毁 → 不打出金币" % [
						sim.side_name(s), sim.card_name(cid), lg_max], "sys")
				else:
					sim._destroy_gear_by_uid(int(lg_pick["uid"]))
					sim.deploy_coin(s, false)
					sim.log_line("  「%s」：摧毁「%s」→ 打出一个休眠「金币」" % [
						sim.card_name(cid), sim.card_name(String(lg_pick["cid"]))], "good")
			"grant_wander":
				# 晶能阻断器：让一名单位本回合获得 [游走]
				var gw_best: Dictionary = {}
				for u_w in sim.units:
					if int(u_w["side"]) != s:
						continue
					if gw_best.is_empty() or sim._eff_might(u_w) > sim._eff_might(gw_best):
						gw_best = u_w
				if not gw_best.is_empty():
					gw_best["wander_s"] = true
					sim.log_line("  「%s」：让「%s」本回合获得 [游走]" % [
						sim.card_name(cid), sim.card_name(String(gw_best["cid"]))], "good")
			"buff_other_units_s":
				# 垓兽：你的其他单位本回合 [S]+N
				var ob_n := int(op.get("n", 2))
				var ob_cnt := 0
				for u_o in sim.units:
					if int(u_o["side"]) == s and int(u_o["uid"]) != uid:
						u_o["buff_s"] = int(u_o.get("buff_s", 0)) + ob_n
						ob_cnt += 1
				sim.log_line("  「%s」：%d 名其他友方本回合 [S]+%d" % [
					sim.card_name(cid), ob_cnt, ob_n], "good")
			# ---------- SFD 第 5 批（单位 on_play） ----------
			"toggle_legend":
				# 皇家随从：让一名传奇卡牌变为活跃或休眠状态
				sim.legend_ready[s] = not bool(sim.legend_ready[s])
				sim.log_line("  「%s」：传奇「%s」变为%s状态" % [sim.card_name(cid),
					String(sim.legend.get("name", "传奇")),
					"活跃" if bool(sim.legend_ready[s]) else "休眠"], "good")
			"gear_from_trash":
				# 见习工程师：让一件装备从废牌堆返回手牌
				var gfti := -1
				for i_gt in range((sim.ps[s]["trash"] as Array).size()):
					if sim.primary_type(sim.cards.get(String((sim.ps[s]["trash"] as Array)[i_gt]), {})) == sim.CT_GEAR:
						gfti = i_gt
						break
				if gfti < 0:
					sim.log_line("%s 打出「%s」：废牌堆没有装备牌 → 效果落空" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
				else:
					var gft := String((sim.ps[s]["trash"] as Array)[gfti])
					(sim.ps[s]["trash"] as Array).remove_at(gfti)
					(sim.ps[s]["hand"] as Array).append(gft)
					sim.log_line("  「%s」：装备「%s」从废牌堆返回手牌" % [
						sim.card_name(cid), sim.card_name(gft)], "good")
			"charlatan_coins":
				# 大老千：你和每名对手各打出一个休眠「金币」；每名对手如此做，你再多打一个
				sim.deploy_coin(s, false)
				for op_i in range(2):
					if op_i == s:
						continue
					sim.deploy_coin(op_i, false)
					sim.deploy_coin(s, false)
				sim.log_line("  「%s」：双方各打出休眠「金币」，对手支付后你额外获得一个" % [
					sim.card_name(cid)], "good")
			"pay_energy_gain":
				# 船猿：可支付 [1] → 获得 [增益]
				var peg_u = sim.unit_by_id(uid)
				if peg_u.is_empty():
					pass
				elif sim.available_energy(s) < 1:
					sim.log_line("%s 打出「%s」：无准备符文 → 不支付额外费用" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
				else:
					sim._pay_single(s, {"energy": 1})
					sim.sync_rune_counters(s)
					sim._grant_gain(peg_u)
					sim.log_line("  「%s」：支付 [1] → 获得 [增益]（现 %d）" % [
						sim.card_name(cid), int(peg_u.get("gain", 0))], "good")
			"draw_or_gain":
				# 芭茹队长：人类选择抽 1 张或获得 [增益]；AI 优先增益、已有增益则抽牌
				var dog_u = sim.unit_by_id(uid)
				if sim.ui_reactions and not sim._ai_decides(s) and not dog_u.is_empty():
					sim.pending_target = {"side": s, "kind": "choice", "cid": cid,
						"src_uid": uid, "title": "芭茹队长：选择",
						"options": ["抽 1 张", "获得 [增益]"],
						"option_actions": [{"type": "draw", "n": 1},
							{"type": "gain_unit", "uid": uid}]}
					sim.log_line("  「%s」：选择抽 1 张或获得 [增益]" % sim.card_name(cid), "sys")
				elif not dog_u.is_empty() and int(dog_u.get("gain", 0)) <= 0:
					sim._grant_gain(dog_u)
					sim.log_line("  「%s」：获得 [增益]（现 %d）" % [
						sim.card_name(cid), int(dog_u.get("gain", 0))], "good")
				else:
					sim.draw_cards(s, 1)
					sim.log_line("  「%s」：抽 1 张" % sim.card_name(cid), "good")
			"pay_energy_power_damage":
				# 爆破队学员：可支付 [1][C] → 对战场上的一名单位造成 N 点伤害
				var ppd_cost := {"energy": 1, "power": 1}
				if not sim._cost_affordable(s, ppd_cost):
					sim.log_line("%s 打出「%s」：无法支付 [1][C] → 不支付额外费用" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
				else:
					var ppd_t: Dictionary = {}
					for u_pp in sim.units:
						if int(u_pp["side"]) == s:
							continue
						if sim.bf_of(int(u_pp["col"]), int(u_pp["row"])) < 0:
							continue
						if ppd_t.is_empty() or sim._eff_might(u_pp) > sim._eff_might(ppd_t):
							ppd_t = u_pp
					if ppd_t.is_empty():
						sim.log_line("%s 打出「%s」：战场上没有敌方单位 → 不支付额外费用" % [
							sim.side_name(s), sim.card_name(cid)], "sys")
					else:
						sim._pay_single(s, ppd_cost)
						sim.sync_rune_counters(s)
						sim._rad_hit(ppd_t, int(op.get("n", 2)), sim.card_name(cid))
			"pay_destroy_gear":
				# 祖安混混：可摧毁一件友方装备 → 若如此做，摧毁一件装备
				var pdg_f: Dictionary = {}
				for g_pd in (sim.gear[s] as Array):
					pdg_f = g_pd
					break
				if pdg_f.is_empty():
					sim.log_line("%s 打出「%s」：没有友方装备可摧毁 → 不支付额外费用" % [
						sim.side_name(s), sim.card_name(cid)], "sys")
				else:
					sim._destroy_gear_by_uid(int(pdg_f["uid"]))
					var pdg_t: Dictionary = sim._pick_gear_to_destroy(s)
					if not pdg_t.is_empty():
						sim._destroy_gear_by_uid(int(pdg_t["uid"]))
					sim.log_line("  「%s」：摧毁友方装备作为额外费用 → 摧毁一件装备" % [
						sim.card_name(cid)], "good")
			"return_friendly_gear_cost":
				# 军团军需官：将一件友方装备返回其所属手牌（额外费用）
				var rfg: Dictionary = {}
				for g_rf in (sim.gear[s] as Array):
					rfg = g_rf
					break
				if rfg.is_empty():
					sim.log_line("  「%s」：没有友方装备可返回" % sim.card_name(cid), "sys")
				else:
					var rfg_cid := String(rfg["cid"])
					sim.log_line("  「%s」：将友方装备「%s」返回手牌作为额外费用" % [
						sim.card_name(cid), sim.card_name(rfg_cid)], "sys")
					sim._return_gear_to_hand(int(rfg["uid"]))
			"move_base_units_open_bf_choice":
				# 巴德：支付「传奇休眠」后，可选择任意数量基地单位移动到一处开放战场。
				var mbc_u = sim.unit_by_id(uid)
				if mbc_u.is_empty() or not bool(mbc_u.get("extra_legend_paid", false)):
					sim.log_line("  「%s」：未支付额外费用 → 不移动" % sim.card_name(cid), "sys")
					continue
				var mbc_bf = sim._open_bf_free(s)
				if mbc_bf < 0:
					sim.log_line("  「%s」：没有开放的战场 → 不移动" % sim.card_name(cid), "sys")
					continue
				var mbc_uids: Array = []
				for mbc_x in sim.units:
					if int(mbc_x["side"]) == s \
							and sim.bf_of(int(mbc_x["col"]), int(mbc_x["row"])) == -1:
						mbc_uids.append(int(mbc_x["uid"]))
				if mbc_uids.is_empty():
					sim.log_line("  「%s」：基地里没有友方单位 → 不移动" % sim.card_name(cid), "sys")
					continue
				if (not sim.ui_reactions or (sim.mode == "AI" and (sim._ai_side_of(s)))) \
						or not sim.pending_target.is_empty():
					# AI / 无头 / 已有待决浮层：按原口径把全部基地单位移过去。
					# 进入开放战场同样要结算（空且不受控 → 非战斗法术对决），
					# 否则 AI 走捷径会把「征服前的对决」整段漏掉。
					var mbc_before := int(sim.control[mbc_bf])
					var mbc_n := 0
					for mbc_id in mbc_uids:
						var mbc_mu = sim.unit_by_id(int(mbc_id))
						if mbc_mu.is_empty():
							continue
						if sim._effect_move_to(mbc_mu, "bf%d" % mbc_bf):
							mbc_n += 1
						mbc_mu["exhausted"] = true
					if mbc_n > 0:
						sim._chain_move_entries.append({"bf": mbc_bf, "side": s,
							"before": mbc_before})
						sim._flush_chain_move_entries()
					sim.log_line("  「%s」：%d 名单位移动到开放的战场 %s" % [
						sim.card_name(cid), mbc_uids.size(), sim.bf_label(mbc_bf)], "good")
				else:
					sim._chain_open(s, cid, {"then": "bard_move_selected", "steps": [
						{"kind": "units_multi", "scope": "ally", "in_base": true,
							"max_total": 99,
							"title": "选择要移动到开放战场的单位（可多选）",
							"hint": "官方原文：可以将你任意数量的单位移动到一处开放的战场。勾选后点「完成选择」。"},
						{"kind": "bf", "only_open": true,
							"title": "选择开放的战场",
							"hint": "只能选择当前无主的战场。"},
					]})
			"move_base_units_open_bf":
				# 巴德：若支付了「传奇休眠」额外费用 → 将任意数量单位移动到一处开放战场
				var mb_u = sim.unit_by_id(uid)
				if mb_u.is_empty() or not bool(mb_u.get("extra_legend_paid", false)):
					sim.log_line("  「%s」：未支付额外费用 → 不移动" % sim.card_name(cid), "sys")
				else:
					var mb = sim._open_bf_free(s)
					if mb < 0:
						sim.log_line("  「%s」：没有开放的战场 → 不移动" % sim.card_name(cid), "sys")
					else:
						var moved := 0
						var mb_before := int(sim.control[mb])
						for u_m in sim.units.duplicate():
							if int(u_m["side"]) != s:
								continue
							if sim.bf_of(int(u_m["col"]), int(u_m["row"])) != -1:
								continue
							if sim._effect_move_to(u_m, "bf%d" % mb):
								moved += 1
							u_m["exhausted"] = true
						if moved > 0:
							sim._chain_move_entries.append({"bf": mb, "side": s,
								"before": mb_before})
							sim._flush_chain_move_entries()
						sim.log_line("  「%s」：%d 名单位移动到开放的战场 %s" % [
							sim.card_name(cid), moved, sim.bf_label(mb)], "good")
			"bounce_weak_unit":
				# 吟风翼：让战场上另一名不高于 N[S] 的单位返回其所属手牌（优先敌方）
				var bw_max := int(op.get("n", 3))
				var bw_t: Dictionary = {}
				for u_bw in sim.units:
					if int(u_bw["uid"]) == uid:
						continue
					if sim.bf_of(int(u_bw["col"]), int(u_bw["row"])) < 0:
						continue
					if sim._eff_might(u_bw) > bw_max:
						continue
					if bw_t.is_empty() or sim._eff_might(u_bw) > sim._eff_might(bw_t):
						bw_t = u_bw
				if bw_t.is_empty():
					sim.log_line("  「%s」：战场上没有不高于 %d[S] 的敌方单位 → 不弹回" % [
						sim.card_name(cid), bw_max], "sys")
				else:
					sim.log_line("  「%s」：将「%s」返回其所属手牌" % [
						sim.card_name(cid), sim.card_name(String(bw_t["cid"]))], "good")
					sim._return_unit_to_hand(bw_t)
			"play_trash_spell_cheap":
				# 菲兹：从废牌堆无视法力打出一张 ≤N 费法术（仍需支付符能），然后回收。
				# 人类可选择打哪张或跳过；AI / 无头保持自动挑一张。
				var fz_max := int(op.get("max_energy", 3))
				var fz_tr: Array = sim.ps[s]["trash"]
				var fz_cands: Array = []
				for i_fz in range(fz_tr.size() - 1, -1, -1):
					var fzc: Dictionary = sim.cards.get(String(fz_tr[i_fz]), {})
					if sim.primary_type(fzc) != sim.CT_SPELL:
						continue
					if int(fzc.get("energy", 0)) > fz_max:
						continue
					var fz_pw := int(fzc.get("power", 0))
					if fz_pw > 0 and not sim._cost_affordable(s, {"power": fz_pw,
							"domain": String(fzc.get("power_domain", ""))}):
						continue
					fz_cands.append(String(fz_tr[i_fz]))
				if fz_cands.is_empty():
					sim.log_line("  「%s」：废牌堆没有可支付符能的 ≤%d 费法术 → 不打出" % [
						sim.card_name(cid), fz_max], "sys")
				elif sim.ui_reactions and not sim._ai_decides(s):
					var fz_opts: Array = []
					var fz_acts: Array = []
					for fz_c in fz_cands:
						var fz_cc: Dictionary = sim.cards.get(String(fz_c), {})
						fz_opts.append("打出「%s」（费 %d）" % [sim.card_name(String(fz_c)),
							int(fz_cc.get("energy", 0))])
						fz_acts.append({"type": "fizz_play_trash",
							"src": cid, "cid": String(fz_c)})
					fz_opts.append("不打出")
					fz_acts.append({"type": "skip"})
					sim.pending_target = {"side": s, "kind": "choice", "cid": cid,
						"src_uid": uid, "options": fz_opts,
						"option_actions": fz_acts,
						"title": "菲兹：从废牌堆打出一张法术（或跳过）"}
					sim.log_line("  「%s」：选择废牌堆中的一张法术打出（或跳过）" % [
						sim.card_name(cid)], "sys")
				else:
					# AI / 无交互：按法力费用从高到低选（费用越高通常收益越大），
					# 不再取废牌堆顶的最后一张。
					var fz_best := String(fz_cands[0])
					var fz_best_e := -1
					for fz_c2 in fz_cands:
						var fz_e2 := int((sim.cards.get(String(fz_c2), {}) as Dictionary)
							.get("energy", 0))
						if fz_e2 > fz_best_e:
							fz_best_e = fz_e2
							fz_best = String(fz_c2)
					sim._fizz_play_trash_spell(s, cid, fz_best)
			"steal_enemy_gear_cost":
				# 阿克尚：可支付 [C][C] → 将一件敌方装备移到自己基地并取得控制权
				if (sim.gear[1 - s] as Array).is_empty():
					sim.log_line("  「%s」：对手没有装备 → 效果落空" % sim.card_name(cid), "sys")
				elif not sim._cost_affordable(s, {"power": 2, "domain": "order"}):
					sim.log_line("  「%s」：无法支付 [C][C] → 不夺取装备" % sim.card_name(cid), "sys")
				else:
					sim._pay_single(s, {"power": 2, "domain": "order"})
					sim.sync_rune_counters(s)
					var sg := (sim.gear[1 - s] as Array)[0] as Dictionary
					# FAQ 27：夺取装备时先把原宿主分离。可疑的眼镜的「变复制体」
					# 是贴附期间持续生效的替换效果；装备离开原宿主后原宿主立即失去
					# 复制效果（还原卡面），随后才把装备贴附到阿克尚并执行新的复制事件。
					var sg_old_host := int(sg.get("host_uid", -1))
					if sg_old_host >= 0:
						sim.detach_gear_of(sg_old_host)
					(sim.gear[1 - s] as Array).erase(sg)
					sg["side"] = s
					sg["temp_owner_uid"] = uid
					(sim.gear[s] as Array).append(sg)
					sim.log_line("  「%s」：支付 [C][C] → 将敌方装备「%s」移到自己基地" % [
						sim.card_name(cid), sim.card_name(String(sg["cid"]))], "good")
					if bool(sim.eff_of(String(sg["cid"])).get("equip", false)) and uid >= 0:
						sim.attach_gear(int(sg["uid"]), uid)
			"heal_units_move_enemy_base":
				# 迦娜：为此处你的所有单位移除伤害，然后将一名敌方单位移动回其基地
				var jn_u = sim.unit_by_id(uid)
				var jn_bf := -1
				if not jn_u.is_empty():
					jn_bf = sim.bf_of(int(jn_u["col"]), int(jn_u["row"]))
				if jn_bf < 0:
					sim.log_line("  「%s」：我不在战场上 → 效果落空" % sim.card_name(cid), "sys")
				else:
					var healed := 0
					for a_jn in sim.units:
						if int(a_jn["side"]) == s \
								and sim.bf_of(int(a_jn["col"]), int(a_jn["row"])) == jn_bf:
							a_jn["damage"] = 0
							healed += 1
					var foe_pool: Array = sim.units_in_bf(1 - s, jn_bf)
					sim.log_line("  「%s」：此处 %d 名友方移除伤害" % [sim.card_name(cid), healed], "good")
					if (foe_pool.size() > 1
							and (sim._human_controls(s) or sim._policy_controls(s))
							and sim.pending_target.is_empty()):
						# 人类：自己选哪名敌方单位移回基地。
						var jn_opts: Array = []
						var jn_acts: Array = []
						for e_jn in foe_pool:
							jn_opts.append("「%s」（%d[S]）移回基地" % [
								sim.unit_name(e_jn), sim._eff_might(e_jn)])
							jn_acts.append({"type": "janna_bounce_enemy", "s": s,
								"uid": int(e_jn["uid"])})
						sim.pending_target = {"side": s, "kind": "choice", "cid": cid,
							"src_uid": -1,
							"title": "迦娜：选择一名敌方单位移回其基地",
							"options": jn_opts, "option_actions": jn_acts}
						sim.log_line("  「%s」：等待选择移回基地的敌方单位" % sim.card_name(cid), "sys")
					elif not foe_pool.is_empty():
						# AI：移走战力最高的敌方单位（对战斗影响最大）。
						foe_pool.sort_custom(func(a, b): return sim._eff_might(a) > sim._eff_might(b))
						var foe_jn: Dictionary = foe_pool[0]
						sim.place_unit(foe_jn, sim.LOC_BASE)
						foe_jn["exhausted"] = true
						sim.log_line("  → 敌方「%s」被移回其基地" % [
							sim.card_name(String(foe_jn["cid"]))], "good")
			"gain_allies":
				# 仙灵龙：给予最多 N 名友方单位 [增益]
				var ga_n := int(op.get("n", 4))
				var ga_cnt := 0
				var ga_pool: Array = []
				var ga_skip_self2 := bool(op.get("exclude_self", false))
				var ga_here := bool(op.get("here", false))
				var ga_self_u = sim.unit_by_id(uid)
				var ga_bf = sim.bf_of(int(ga_self_u.get("col", -1)),
					int(ga_self_u.get("row", -1))) if not ga_self_u.is_empty() else -1
				for u_g in sim.units:
					if int(u_g["side"]) != s:
						continue
					if ga_skip_self2 and int(u_g["uid"]) == uid:
						continue
					if ga_here and sim.bf_of(int(u_g["col"]), int(u_g["row"])) != ga_bf:
						continue
					ga_pool.append(u_g)
				if bool(op.get("choose", false)) and not ga_pool.is_empty():
					sim.pending_target = {"side": s, "kind": "grant_gain_unit",
						"src_uid": uid, "cid": cid, "remaining": ga_n, "chosen": [],
						"exclude_self": ga_skip_self2, "here": ga_here}
					sim.log_line("  「%s」：选择最多 %d 名友方单位获得 [增益]" % [
						sim.card_name(cid), ga_n], "sys")
					continue
				ga_pool.sort_custom(func(a, b):
					return int(a.get("gain", 0)) < int(b.get("gain", 0)))
				for u_g in ga_pool:
					if ga_cnt >= ga_n:
						break
					sim._grant_gain(u_g)
					ga_cnt += 1
				sim.log_line("  「%s」：%d 名友方获得 [增益]" % [sim.card_name(cid), ga_cnt], "good")
			"damage_all_units_bf":
				sim.EFFECT_OPS.damage_all_units_bf(sim, s, cid, op)
			"damage_all_enemies_bf", "damage_all_enemies_combat":
				# 对所有战场上的敌方单位各造成 N 点伤害
				var dae2_n := int(op.get("n", 0))
				var dae2_hit := 0
				for u in sim.units.duplicate():
					if int(u["side"]) == s or sim.bf_of(int(u["col"]), int(u["row"])) == -1:
						continue
					u["damage"] = int(u["damage"]) + dae2_n
					dae2_hit += 1
					if sim._lethal_or_replacement(u):
						sim.kill_unit(u)
				sim.log_line("%s「%s」：对所有战场上的敌方单位各造成 %d 点伤害（%d 名）" % [
					sim.side_name(s), sim.card_name(cid), dae2_n, dae2_hit], "bad")
			_:
				sim._note_unknown_op(cid, name, "on_play")


## 待决选项 option_actions 的结算（从 BattleSim 拆分）。
## 由 BattleSim._resolve_choice_action 薄包装转发；分支顺序与原内联实现一致。
