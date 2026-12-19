extends RefCounted
## EffectTargetingDo（从 EffectTargeting.gd 拆分，2026-12-11）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态。

static func do_target(sim: Variant, s: int, kind: String, src_uid: int, uid: int, extra: Dictionary = {}) -> bool:
	var src = sim.unit_by_id(src_uid)
	var t = sim.unit_by_id(uid)
	var src_cid := String(extra.get("src_cid", ""))
	if src_cid == "" and not src.is_empty():
		src_cid = String(src.get("cid", ""))
	if t.is_empty():
		if kind == "morde_replace_pick":
			# 同批伤害里一起阵亡的友方已经离场：用发动时记下的快照完成替死
			# （「铁男和一个随从一起死可以用死人保铁男」）；只有真的不在候选里才算放弃。
			var mq_d: Dictionary = extra.get("morde", {})
			var snap: Dictionary = {}
			for cu in (mq_d.get("candidate_units", []) as Array):
				if int((cu as Dictionary).get("uid", -1)) == uid \
						and int((cu as Dictionary).get("side", -1)) == s:
					snap = cu
					break
			if snap.is_empty():
				sim._finish_morde_choice(mq_d, false, {})
			else:
				sim._finish_morde_choice(mq_d, true, snap)
		sim.changed.emit()
		return true
	# 沙蚀墓穴：主动施法/结算期选目标 → 选中此处友方单位时返还 1 符能（每次施放一次）。
	if src_cid != "":
		sim._sandswept_refund(s, src_cid, t)
	# 专注箴言（ven-040）追踪：本回合被敌方「炽烈」法术选为目标的友方单位
	# 也可成为 +4 的合法目标（另一条条件是「正在与炽烈敌人战斗」）。
	if bool(extra.get("spell", false)) and int(t["side"]) != s \
			and src_cid != "" and sim._card_has_domain(src_cid, "fury"):
		t["targeted_by_fury_enemy_turn"] = sim.turn
	# 幻梦之树：每回合首次将此处的友方单位选为法术目标 → 该玩家抽 1。
	if bool(extra.get("spell", false)) and int(t["side"]) == s:
		var pt_bf = sim.bf_of(int(t["col"]), int(t["row"]))
		if pt_bf >= 0 and sim.bf_id(pt_bf) == "ogn-292-298" \
				and sim._bf_first(s, pt_bf, "dream"):
			sim.draw_cards(s, 1)
			sim.log_line("  「幻梦之树」：首次指定此处友方单位 → 抽 1 张", "good")
	# 不可被对手法术/技能指定（霞阵 / 阿卡丽）
	if int(t["side"]) != s and kind != "equip" and sim._untargetable_by_enemy(t):
		sim.log_line("「%s」无法被对手的法术或技能选为目标 → 指定失败" % [
			sim.card_name(String(t["cid"]))], "sys")
		sim.changed.emit()
		return true
	# 对手指向了什么：AI 把效果指到你方单位时弹窗明示（维护者 2026-12-07：
	# 「对面走开待命指了谁看不到」）。只弹「对手 → 你的单位」，自己人互指不刷屏。
	sim._fx_note_foe_target(s, kind, t, src_cid)
	# 普朗克 [已强化]：将被眩晕 / 被减 [S] / 被弹回手牌改为本回合 [S]+3。
	# 官方 FAQ VEN 39-40：只有眩晕/减战力事件实际会发生时才替换——
	# 已眩晕的单位再被眩晕、或 1[M] 单位被减到下限 1 时，都不产生可替换事件。
	if int(t["side"]) != s and sim.is_empowered(t) \
			and int(sim.kw_of(t).get("redirect_debuff_to_buff", 0)) > 0 \
			and kind in ["stun_s", "debuff_s", "bounce"] \
			and sim._redirect_event_happens(t, kind, extra):
		var rb_p := int(sim.kw_of(t).get("redirect_debuff_to_buff", 0))
		var what_p := "减益"
		if kind == "stun_s":
			what_p = "眩晕"
		elif kind == "bounce":
			what_p = "弹回手牌"
		t["buff_s"] = int(t.get("buff_s", 0)) + rb_p
		sim.log_line("  「%s」[已强化]：将%s改为本回合 [S]+%d（现 %d）" % [
			sim.card_name(String(t["cid"])), what_p, rb_p, sim._eff_might(t)], "gold")
		sim.changed.emit()
		return true
	# 安蓓萨（[已强化]）：除非处于战斗中，否则无法受到伤害。
	if int(t["side"]) != s and kind in ["damage", "spell_damage", "rad_damage",
			"equipped_strike", "mutual_damage", "damage_marked"] \
			and sim._outside_combat_immune(t):
		sim.log_line("  「%s」[已强化]：不在战斗中 → 不受伤害" % [
			sim.card_name(String(t["cid"]))], "sys")
		sim.changed.emit()
		return true
	if int(extra.get("exclude_uid", -1)) >= 0 and int(extra.get("exclude_uid", -1)) == uid:
		sim.log_line("  「%s」不能重复指定同一目标，跳过" % sim.card_name(src_cid), "sys")
		sim.changed.emit()
		return true
	# 法术/装备没有「来源单位」（src_uid = -1），由 extra.spell / kind 放行
	var no_src_ok := bool(extra.get("spell", false)) or kind == "equip"
	if kind != "buff_s" and not no_src_ok and src.is_empty():
		sim.changed.emit()
		return true
	# 传奇补充表：指定目标事件（刀锋舞者 / 探险家）。装配不算「效果目标」。
	# 传奇「刀锋舞者」：把友方单位选为目标（含装配贴附）→ 可休眠传奇 + [A] 让其活跃。
	if int(t["side"]) == s:
		# 装配走链时，目标事件延后到装备链项入链之后再触发：
		# 触发式技能后入链 → 后发先至，先于装配结算（维护者口径 2026-11-17）。
		var equip_defer = kind == "equip" and sim._use_trigger_chain()
		if not equip_defer:
			sim.legend_trigger("target_friendly", s, {"uid": uid, "cid": src_cid})
	else:
		sim.enemy_targeted_this_turn[s] = int(sim.enemy_targeted_this_turn[s]) + 1
		sim.legend_trigger("target_enemy", s, {"uid": uid, "cid": src_cid})
	# 艾瑞莉娅：当你选择我为目标时 → 本回合 [S]+N。
	# 装配（游走鞋等）同样算「被选择为目标」，所以这条不再排除 kind == "equip"。
	# 贾尔·米达尔达：被法术选为目标 → 其控制者抽 N 张。
	if bool(extra.get("spell", false)):
		var ostd := int(sim.eff_of(String(t["cid"])).get("on_spell_target_draw", 0))
		if ostd > 0:
			sim.draw_cards(int(t["side"]), ostd)
			sim.log_line("  「%s」被法术选为目标 → %s 抽 %d 张" % [
				sim.card_name(String(t["cid"])), sim.side_name(int(t["side"])), ostd], "good")
	var tbs := int(sim.eff_of(String(t["cid"])).get("targeted_buff_s", 0))
	if tbs > 0:
		t["buff_s"] = int(t.get("buff_s", 0)) + tbs
		sim.log_line("  「%s」被指定为目标 → 本回合 [S]+%d（现 %d）" % [
			sim.card_name(String(t["cid"])), tbs, sim._eff_might(t)], "good")
	if kind == "swap":
		# 控潮者：我移到目标位置，目标移到我原位置（目标须为受你控制的其他单位）
		if int(t["side"]) != s or int(t["uid"]) == int(src["uid"]):
			sim.log_line("换位目标非法（须为受你控制的其他单位），跳过", "sys")
			sim.changed.emit()
			return true
		var swap_sl = sim.loc_of(src)
		var swap_tl = sim.loc_of(t)
		if swap_sl == swap_tl:
			sim.log_line("换位目标与「%s」在同一位置（须在其他位置），跳过" % [
				sim.card_name(String(src["cid"]))], "sys")
			sim.changed.emit()
			return true
		# 薇古丝「冷眼旁观」等「本回合无法移动」：不能移动的一侧留在原位，
		# 另一侧仍按描述移过去（控潮者被锁 → 只把队友拉到身边）。
		var src_locked = sim.unit_move_locked(src)
		var t_locked = sim.unit_move_locked(t)
		if src_locked and t_locked:
			sim.log_line("%s 「%s」与「%s」本回合都无法移动 → 换位不产生移动" % [
				sim.side_name(s), sim.card_name(String(src["cid"])), sim.card_name(String(t["cid"]))], "sys")
		elif src_locked:
			sim._effect_move_to(t, swap_sl)
			sim.log_line("%s 「%s」本回合无法移动 → 只把「%s」拉到其位置（%s）" % [
				sim.side_name(s), sim.card_name(String(src["cid"])), sim.card_name(String(t["cid"])),
				sim.loc_label(swap_sl)], "good")
		elif t_locked:
			sim._effect_move_to(src, swap_tl)
			sim.log_line("%s 「%s」本回合无法移动 → 「%s」移到其位置（%s）" % [
				sim.side_name(s), sim.card_name(String(t["cid"])), sim.card_name(String(src["cid"])),
				sim.loc_label(swap_tl)], "good")
		else:
			sim._effect_swap(src, t)
			sim.log_line("%s 「%s」与「%s」交换位置（%s ↔ %s）" % [
				sim.side_name(s), sim.card_name(String(src["cid"])), sim.card_name(String(t["cid"])),
				sim.loc_label(swap_tl), sim.loc_label(swap_sl)], "good")
			# 阿兹尔：对方已配有武装 → 可选择将其中一件贴附到我身上（取第一件）。
			if bool(extra.get("azir_attach", false)):
				for az_g in (sim.gear[s] as Array):
					if int((az_g as Dictionary).get("host_uid", -1)) == int(t["uid"]):
						sim.attach_gear(int((az_g as Dictionary)["uid"]), int(src["uid"]))
						sim.log_line("  「阿兹尔」：将「%s」的武装「%s」贴附到我身上" % [
							sim.card_name(String(t["cid"])),
							sim.card_name(String((az_g as Dictionary)["cid"]))], "good")
						break
	elif kind == "move_base":
		# 疯狂海寇 / 塞壬号：目标须在战场上；[法盾] 校验；移回其所属方部署带空格（原型基地落点）
		var mb_scope := String(extra.get("scope", "any"))
		if (mb_scope == "own" and int(t["side"]) != s) \
				or (mb_scope == "enemy" and int(t["side"]) == s):
			sim.log_line("移回基地的目标不符合限定范围，跳过", "sys")
			sim.changed.emit()
			return true
		if sim.bf_of(int(t["col"]), int(t["row"])) == -1:
			sim.log_line("移回基地的目标须在战场上，跳过", "sys")
			sim.changed.emit()
			return true
		if not sim.shield_gate(s, t):
			sim.changed.emit()
			return true
		var ts := int(t["side"])
		sim._move_unit_to_base(t)
		sim.log_line("%s 「%s」被移回基地（%s 部署带 %d,%d）" % [
			sim.side_name(s), sim.card_name(String(t["cid"])), sim.side_name(ts),
			int(t["col"]), int(t["row"])], "good")
	elif kind == "dock_exile_unit":
		sim._dock_exile_unit(s, int(extra.get("gear_uid", -1)), t)
	elif kind == "heart_guard_ally":
		# 劳伦特心眼刀：选定的友方单位获得等同于被反制法术法力的 [S]。
		if int(t["side"]) != s:
			sim.log_line("  心眼刀：目标须为友方单位，跳过", "sys")
			sim.changed.emit()
			return true
		var hg_n := int(extra.get("n", 0))
		if hg_n > 0:
			t["buff_s"] = int(t.get("buff_s", 0)) + hg_n
			sim.log_line("  心眼刀：「%s」获得 +%d[S]（现 %d）" % [
				sim.card_name(String(t["cid"])), hg_n, sim._eff_might(t)], "good")
	elif kind == "buff_s":
		# 危险二人组：指定一名单位，本回合 [S]+N（可含敌我，含刚打出的自己）
		if String(extra.get("scope", "any")) == "own" and int(t["side"]) != s:
			sim.log_line("「%s」只能指定友方单位，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		if bool(extra.get("ven040", false)) and not sim._ven040_target_ok(s, t):
			sim.log_line("「%s」：目标不符合「与炽烈敌人战斗 / 被敌方炽烈法术指定」→ 跳过" % [
				sim.card_name(src_cid)], "sys")
			sim.changed.emit()
			return true
		var n := int(extra.get("n", 0))
		# 深沉咆哮：目标 [已强化] → 改为 +N2
		if int(extra.get("n_empowered", 0)) > 0 and sim.is_empowered(t):
			n = int(extra["n_empowered"])
		# 决斗架势：目标若是你在该处唯一控制的单位，额外 +N。
		# 判定用「同一规则位置（基地 / 战场）」的己方单位数，含目标自身。
		var solo_extra := int(extra.get("solo_extra", 0))
		if solo_extra > 0 and int(t["side"]) == s \
				and sim.units_at_loc(sim.loc_of(t), s).size() == 1:
			n += solo_extra
			sim.log_line("  「%s」：它是你在此处唯一控制的单位 → 额外 [S]+%d" % [
				sim.card_name(src_cid), solo_extra], "good")
		t["buff_s"] = int(t.get("buff_s", 0)) + n
		if bool(extra.get("bulwark", false)):
			t["bulwark_turn"] = true
		sim.log_line("%s 「%s」：指定「%s」本回合 [S]+%d%s（现 %d）" % [
			sim.side_name(s), sim.card_name(src_cid), sim.unit_name(t), n,
			" 并获得 [壁垒]" if bool(extra.get("bulwark", false)) else "",
			sim._eff_might(t)], "good")
	elif kind == "buff_s_stun_here":
		# 英勇冲锋：友方 +[S]N，并眩晕与其同处一名敌方单位
		if int(t["side"]) != s:
			sim.log_line("「%s」只能指定友方单位，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		var nsh := int(extra.get("n", 1))
		t["buff_s"] = int(t.get("buff_s", 0)) + nsh
		sim.log_line("%s 「%s」：指定「%s」本回合 [S]+%d（现 %d）" % [
			sim.side_name(s), sim.card_name(src_cid), sim.unit_name(t), nsh,
			sim._eff_might(t)], "good")
		var here_bf = sim.bf_of(int(t["col"]), int(t["row"]))
		var stunned := false
		for u_e in sim.units:
			if int(u_e["side"]) == s or int(u_e["uid"]) == int(t["uid"]):
				continue
			if sim.bf_of(int(u_e["col"]), int(u_e["row"])) != here_bf:
				continue
			if sim._untargetable_by_enemy(u_e):
				continue
			u_e["stunned"] = true
			stunned = true
			sim.log_line("  「%s」被眩晕（本回合无法造成战斗伤害）" % [
				sim.card_name(String(u_e["cid"]))], "bad")
			break
		if not stunned:
			# 同处没有敌方单位 → 顺延为任意敌方单位（原型近似）
			for u_e2 in sim.units:
				if int(u_e2["side"]) == s:
					continue
				if sim._untargetable_by_enemy(u_e2):
					continue
				u_e2["stunned"] = true
				stunned = true
				sim.log_line("  「%s」被眩晕（本回合无法造成战斗伤害）" % [
					sim.card_name(String(u_e2["cid"]))], "bad")
				break
	elif kind == "buff_s_untargetable":
		# 我流奥义！霞阵：友方 +[S]N，且本回合无法被敌方法术/技能指定
		if int(t["side"]) != s:
			sim.log_line("「%s」只能指定友方单位，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		var nu := int(extra.get("n", 0))
		t["buff_s"] = int(t.get("buff_s", 0)) + nu
		t["untargetable_turn"] = 1
		sim.log_line("%s 「%s」：指定「%s」本回合 [S]+%d，且无法被敌方法术/技能指定" % [
			sim.side_name(s), sim.card_name(src_cid), sim.card_name(String(t["cid"])), nu], "good")
	elif kind == "bounce":
		# 祖安保镖 / 责退 / 罡风：把一名单位从战场退回其所属手牌（可为敌方单位）
		# 惑心转意：allow_base → 基地里的单位也可返回手牌
		if sim.bf_of(int(t["col"]), int(t["row"])) == -1 \
				and not bool(extra.get("allow_base", false)):
			sim.log_line("弹回手牌的目标须在战场上，跳过", "sys")
			sim.changed.emit()
			return true
		if String(extra.get("scope", "")) == "own" and int(t["side"]) != s:
			sim.log_line("该效果只能选择友方单位，跳过", "sys")
			sim.changed.emit()
			return true
		var mm_b := int(extra.get("max_might", 0))
		if mm_b > 0 and sim._eff_might(t) > mm_b:
			sim.log_line("「%s」只能弹回战力不高于 %d 的单位（目标战力 %d），跳过" % [
				sim.card_name(src_cid), mm_b, sim._eff_might(t)], "sys")
			sim.changed.emit()
			return true
		var etag_t := String(extra.get("exclude_tag", ""))
		if etag_t != "" \
				and (((t.get("card", {}) as Dictionary).get("tags", [])) as Array).has(etag_t):
			sim.log_line("「%s」只能弹回非「%s」属性的单位，跳过" % [
				sim.card_name(src_cid), etag_t], "sys")
			sim.changed.emit()
			return true
		if not sim.shield_gate(s, t):
			sim.changed.emit()
			return true
		var owner := int(t["side"])
		for ch in sim.units:
			if int(ch["uid"]) == int(t["uid"]):
				sim.units.erase(ch)
				break
		if bool(t.get("is_token", false)) or String(t["cid"]) == "":
			# 指示物/复制体不是卡牌 → 弹回时直接移出游戏，不进手牌。
			sim.log_line("%s 用「%s」将%s 的指示物「%s」移出游戏（不回手）" % [sim.side_name(s),
				sim.card_name(src_cid), sim.side_name(owner), sim.card_name(String(t["cid"]))], "bad")
			sim.changed.emit()
			return true
		(sim.ps[owner]["hand"] as Array).append(String(t["cid"]))
		sim.log_line("%s 用「%s」将%s 的「%s」弹回其手牌" % [sim.side_name(s),
			sim.card_name(src_cid), sim.side_name(owner), sim.card_name(String(t["cid"]))], "good")
		# 易位法师：弹回后可免费打出一名战力低于该单位的单位（无视费用）
		# 完整选择性：列出全部合法单位，由玩家在挑选浮层自行选择（或放弃）。
		if bool(sim.eff_of(src_cid).get("free_play_below", false)) or bool(extra.get("free_play_below", false)):
			var ceiling = sim._eff_might(t)
			var hand_arr: Array = sim.ps[s]["hand"]
			var cands: Array = []
			for hc in hand_arr:
				var hc_d: Dictionary = sim.cards.get(String(hc), {})
				if not hc_d.is_empty() and sim.primary_type(hc_d) == sim.CT_UNIT \
						and int(hc_d.get("might", 0)) > 0 \
						and int(hc_d.get("might", 0)) < ceiling:
					cands.append(String(hc))
			if cands.is_empty():
				sim.log_line("  「%s」：手牌中没有战力低于 %d 的单位可免费打出" % [
					sim.card_name(src_cid), ceiling], "sys")
			else:
				sim.pending_target = {"side": s, "kind": "pick_free_unit",
					"cid": src_cid, "options": cands, "ceiling": ceiling}
				sim.log_line("  「%s」：可选一名战力低于 %d 的单位免费打出（%d 张可选）" % [
					sim.card_name(src_cid), ceiling, cands.size()], "sys")
		# 择日再战：「让一名友方单位返回手牌，然后让其拥有者召出一枚休眠的符文」。
		# 只有在单位真的回手之后才跳费；没有回手（指示物/无目标）不召符文。
		var tc := int(extra.get("then_channel", 0))
		if tc > 0 and owner == s:
			sim.channel_exhausted_rune(s, tc)
			sim.log_line("  「%s」：单位回手 → %s 召出 %d 枚休眠符文" % [
				sim.card_name(src_cid), sim.side_name(s), tc], "good")
	elif kind == "spell_damage_multi":
		# 官方 FAQ（VEN 77-79）：多段伤害法术在打出时一次选好全部目标，
		# 全部选择完成后再统一结算伤害。
		# 透体圣光：只有第一发必须打在战场上，第二发「另一名单位」可以打基地。
		var bf_multi := bool(extra.get("bf_only", false)) \
			and not (bool(extra.get("bf_only_first", false)) \
				and not (extra.get("chosen", []) as Array).is_empty())
		if bf_multi and sim.bf_of(int(t["col"]), int(t["row"])) == -1:
			sim.log_line("「%s」的目标须在战场上，跳过" % sim.card_name(src_cid), "sys")
			sim._restore_multi_pending(extra, extra.get("chosen", []) as Array)
			sim.changed.emit()
			return true
		if int(t["side"]) != s and sim._untargetable_by_enemy(t):
			sim.log_line("「%s」无法被对手的法术指定 → 目标失效" % sim.card_name(String(t["cid"])), "sys")
			sim._restore_multi_pending(extra, extra.get("chosen", []) as Array)
			sim.changed.emit()
			return true
		var chosen: Array = (extra.get("chosen", []) as Array).duplicate()
		if bool(extra.get("exclude_prev", false)) and chosen.has(uid):
			sim.log_line("「%s」不能重复选择同一目标" % sim.card_name(src_cid), "sys")
			sim._restore_multi_pending(extra, chosen)
			sim.changed.emit()
			return true
		# 「同一位置」（风箱炎息）：回响重复施放时同样要求与本次第一发同位置。
		if bool(extra.get("same_loc", false)) and not chosen.is_empty():
			var sl0 = sim.unit_by_id(int(chosen[0]))
			if not sl0.is_empty() and sim.loc_of(t) != sim.loc_of(sl0):
				sim.log_line("「%s」：目标必须与第一发同位置 → 请重选" % sim.card_name(src_cid), "sys")
				sim._restore_multi_pending(extra, chosen)
				sim.changed.emit()
				return true
		var sh_targets := chosen.duplicate()
		if not sh_targets.has(uid):
			sh_targets.append(uid)
		if not sim.shield_gate(s, t, sh_targets):
			sim._restore_multi_pending(extra, chosen)
			sim.changed.emit()
			return true
		chosen.append(uid)
		var shots_m := int(extra.get("shots", 1))
		if chosen.size() < shots_m and sim._multi_targets_remain(s, extra, chosen):
			var spec_m: Dictionary = (extra.get("multi_spec", {}) as Dictionary).duplicate(true)
			spec_m["kind"] = "spell_damage_multi"
			spec_m["chosen"] = chosen
			sim.pending_target = spec_m
			sim.log_line("「%s」：已选 %d/%d 个目标，请继续选择" % [
				sim.card_name(src_cid), chosen.size(), shots_m], "sys")
		else:
			sim._multi_damage_apply(s, src_cid, chosen, extra)
			# 已收齐并结算全部目标 → 允许 resolve_target 收尾（把法术放入废牌堆）。
			extra["shots"] = 1
		sim.changed.emit()
		return true
	elif kind == "grant_gain_unit":
		# 均衡僧侣 / 竞技场新人：选择友方单位获得 [增益]
		if int(t["side"]) != s or int(t["uid"]) == src_uid:
			sim.log_line("  「%s」：只能选择其他友方单位，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		var gg_chosen: Array = (extra.get("chosen", []) as Array).duplicate()
		if gg_chosen.has(uid):
			sim.log_line("  「%s」：不能重复选择同一单位" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		sim._grant_gain(t)
		gg_chosen.append(uid)
		var gg_rem := int(extra.get("remaining", 1)) - 1
		var gg_here := bool(extra.get("here", false))
		var gg_self = sim.unit_by_id(src_uid)
		var gg_bf = sim.bf_of(int(gg_self.get("col", -1)), int(gg_self.get("row", -1))) \
			if not gg_self.is_empty() else -1
		var gg_more := false
		if gg_rem > 0:
			for gg_u in sim.units:
				if int(gg_u["side"]) != s or gg_chosen.has(int(gg_u["uid"])):
					continue
				if bool(extra.get("exclude_self", false)) and int(gg_u["uid"]) == src_uid:
					continue
				if gg_here and sim.bf_of(int(gg_u["col"]), int(gg_u["row"])) != gg_bf:
					continue
				gg_more = true
				break
		sim.log_line("  「%s」：给予「%s」[增益]（现 %d）" % [
			sim.card_name(src_cid), sim.card_name(String(t["cid"])), int(t.get("gain", 0))], "good")
		if gg_more:
			sim.pending_target = {"side": s, "kind": "grant_gain_unit",
				"src_uid": src_uid, "cid": String(extra.get("src_cid", "")),
				"remaining": gg_rem, "chosen": gg_chosen,
				"exclude_self": bool(extra.get("exclude_self", false)),
				"here": gg_here}
		else:
			sim.pending_target = {}
	elif kind == "mutual_damage":
		# 食肉蛇藤：施法单位 vs 敌方；猛龙摆尾第二段：被移动单位(src_uid) vs 另一敌方。
		# 两种情形 src 都来自 src_uid，互伤体通用；exclude_uid 用于排除被移动者自身。
		if int(t["side"]) == s:
			sim.log_line("  「%s」：只能选择敌方单位" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		if uid == int(extra.get("exclude_uid", -1)) \
				or (src_uid >= 0 and uid == src_uid):
			sim.log_line("  「%s」：不能与同一单位互伤，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		# 猛龙摆尾：第二目标必须与被移动者位于同一位置（该单位终点位置）。
		if int(extra.get("same_loc_uid", -1)) >= 0 and not src.is_empty() \
				and sim.loc_of(t) != sim.loc_of(src):
			sim.log_line("  「%s」：只能选择被移动者终点处的敌方单位，跳过" % [
				sim.card_name(src_cid)], "sys")
			sim.changed.emit()
			return true
		if not src.is_empty() and sim.shield_gate(s, t):
			var md_self_d = sim._eff_might(t)
			var md_foe_d = sim._eff_might(src)
			t["damage"] = int(t["damage"]) + md_foe_d
			src["damage"] = int(src["damage"]) + md_self_d
			sim.log_line("  「%s」：与「%s」互相以战力造成伤害（%d / %d）" % [
				sim.card_name(src_cid), sim.card_name(String(t["cid"])), md_foe_d, md_self_d], "bad")
			if sim._lethal_or_replacement(t):
				sim.kill_unit(t)
			if not sim.unit_by_id(src_uid).is_empty() \
					and sim._lethal_or_replacement(src):
				sim.kill_unit(src)
		sim.changed.emit()
		return true
	elif kind == "pull_enemy_here":
		# 布里茨：把一名敌方单位拉到此处
		var pe_bf := int(extra.get("bf", -1))
		if int(t["side"]) == s or pe_bf < 0:
			sim.changed.emit()
			return true
		if not sim.shield_gate(s, t):
			sim.changed.emit()
			return true
		sim._effect_move_to(t, "bf%d" % pe_bf)
		sim.log_line("  「%s」：将敌方「%s」拉到此处" % [
			sim.card_name(src_cid), sim.card_name(String(t["cid"]))], "good")
		sim.recompute_control()
		sim.changed.emit()
		return true
	elif kind == "death_mark":
		# 诺克萨斯断头台（非 [鼓舞]）：本回合下次受到伤害时摧毁。
		if not sim.shield_gate(s, t):
			sim.changed.emit()
			return true
		t["death_mark_turn"] = sim.turn
		t["death_mark_damage"] = int(t.get("damage", 0))
		sim.log_line("  「%s」：标记「%s」（本回合下次受到伤害时摧毁）" % [
			sim.card_name(src_cid), sim.card_name(String(t["cid"]))], "bad")
		sim.changed.emit()
		return true
	elif kind == "save_death_ward":
		# 来路不明的武器：所选友方本回合下次被摧毁 → 可支付 [A] 改为休眠召回。
		if int(t["side"]) != s:
			sim.log_line("  「%s」只能指定友方单位，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		if not sim.shield_gate(s, t):
			sim.changed.emit()
			return true
		t["save_next_death"] = true
		t["save_death_power"] = int(extra.get("power_cost", 1))
		sim.log_line("  「%s」：获得撤退保护（本回合下次被摧毁时可支付 [A] 改为休眠召回）" % [
			sim.card_name(String(t["cid"]))], "good")
		sim.changed.emit()
		return true
	elif kind == "spell_damage":
		# 海克斯射线 / 碎裂之火 / 虚空索敌 / Super Mega Death Rocket!
		if bool(extra.get("bf_only", false)) and sim.bf_of(int(t["col"]), int(t["row"])) == -1:
			sim.log_line("「%s」的目标须在战场上，跳过（不造成伤害）" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		if bool(extra.get("base_only", false)) and sim.bf_of(int(t["col"]), int(t["row"])) != -1:
			sim.log_line("「%s」的目标须在基地中，跳过（不造成伤害）" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		# 圣职尊者：若其控制者控制的符文 ≥ N 枚 → 抵挡敌方法术/技能伤害
		var imm_r := int(sim.eff_of(String(t["cid"])).get("immune_spell_damage_if_runes", 0))
		if imm_r > 0 and int(t["side"]) != s \
				and (sim.ps[int(t["side"])]["rune_field"] as Array).size() >= imm_r:
			sim.log_line("  「%s」：控制 %d 枚符文 ≥ %d → 抵挡所有敌方法术/技能的伤害" % [
				sim.card_name(String(t["cid"])),
				(sim.ps[int(t["side"])]["rune_field"] as Array).size(), imm_r], "good")
			sim.changed.emit()
			return true
		if not sim.shield_gate(s, t):
			sim.changed.emit()
			return true
		# 反击风暴：抵挡该单位下一次受到的伤害
		if bool(t.get("prevent_next_d", false)) and int(extra.get("n", 0)) > 0:
			t["prevent_next_d"] = false
			sim.log_line("  「%s」抵挡了下一次受到的伤害" % sim.card_name(String(t["cid"])), "good")
			sim.changed.emit()
			return true
		# 汲魂痛击：该单位本回合内被摧毁时 → 施法者召出一枚休眠符文
		if bool(extra.get("channel_on_kill", false)):
			t["channel_death_side"] = s
		# 致命华彩：该单位本回合内被摧毁时 → 施法者打出一枚休眠「金币」
		if bool(extra.get("coin_on_kill", false)):
			t["coin_death_side"] = s
			t["coin_death_turn"] = sim.turn
		var dn := int(extra.get("n", 0)) + int(sim.cast_spell_damage_plus[s])
		# 坚毅不倒：本回合内所有法术或技能的伤害被无效化。
		if sim.deny_spell_damage_turn == sim.turn:
			sim.log_line("  「坚毅不倒」：本回合法术/技能伤害被无效化 → 「%s」不受伤" % [
				sim.card_name(String(t["cid"]))], "good")
			sim.changed.emit()
			return true
		# 雷霆突降：目标为进攻方 → 改为造成 n_if_attacker 点伤害
		if int(extra.get("n_if_attacker", 0)) > 0 and bool(t.get("attacking", false)):
			dn = int(extra["n_if_attacker"])
			sim.log_line("  「%s」是进攻方 → 伤害提升为 %d" % [
				sim.card_name(String(t["cid"])), dn], "gold")
		if bool(t.get("damage_double", false)):
			dn *= 2
			sim.log_line("  [莲花陷阱] 「%s」受到的伤害翻倍 → %d" % [
				sim.card_name(String(t["cid"])), dn], "bad")
		# 忍法！气合盾：护盾先抵消伤害
		var pv_d := int(t.get("prevent_d", 0))
		if pv_d > 0 and dn > 0:
			var used_d := mini(pv_d, dn)
			dn -= used_d
			t["prevent_d"] = pv_d - used_d
			sim.log_line("  「%s」的伤害护盾抵挡 %d 点（剩余 %d 点）" % [
				sim.card_name(String(t["cid"])), used_d, int(t["prevent_d"])], "good")
		var ud := int(extra.get("unless_draw", 0))
		if dn <= 0:
			sim.log_line("  「%s」本回合将受到的伤害已被护盾完全抵挡" % sim.card_name(String(t["cid"])), "good")
		elif ud > 0 and int(t["side"]) != s and int(t["damage"]) + dn >= sim._eff_might(t):
			# 巧取豪夺：控制者选择让你抽 ud 张，以免除这次伤害
			sim.draw_cards(s, ud)
			sim.log_line("%s「%s」：%s 选择让你抽 %d 张，以免除对「%s」的 %d 点伤害" % [
				sim.side_name(s), sim.card_name(src_cid), sim.side_name(int(t["side"])), ud,
				sim.card_name(String(t["cid"])), dn], "good")
		else:
			t["damage"] = int(t["damage"]) + dn
			# UI 标记：被法术打伤（本回合内卡面显示「法」角标）
			if src_cid != "" and sim.is_spell(src_cid):
				t["spell_damaged"] = true
			sim.log_line("%s「%s」对「%s」造成 %d 点伤害（承伤 %d/%d）" % [
				sim.side_name(s), sim.card_name(src_cid), sim.card_name(String(t["cid"])), dn,
				int(t["damage"]), sim._eff_might(t)], "bad")
			# UNL 第 14 批：曼舞手雷 —— 记录「此法术本回合已造成伤害次数」
			if src_cid != "":
				sim.spell_damage_hits[src_cid] = int(sim.spell_damage_hits.get(src_cid, 0)) + 1
			if sim._lethal_or_replacement(t):
				if bool(extra.get("banish_on_kill", false)):
					sim._banish_unit(t)
					sim.log_line("  惩戒：目标本回合被摧毁 → 改为放逐" % [], "bad")
				else:
					sim.kill_unit(t)
				# 不朽凤凰：法术摧毁单位 → 可从废牌堆付费打出。
				if sim.is_spell(src_cid) and sim.unit_by_id(int(t.get("uid", -1))).is_empty():
					sim._offer_trash_phoenix(s)
				if bool(extra.get("draw_on_kill", false)):
					sim.log_line("  「%s」摧毁了目标 → 抽 1 张牌" % sim.card_name(src_cid), "good")
					sim.draw_cards(s, 1)
		# UNL 第 14 批：曼舞手雷 —— 被伤害单位的控制者可以选择支付[A]，以此再次打出此法术。
		# 官方 Core Rules 820.3.a：重复执行不等于重新施放，整张牌只算施放一次；
		# 目标由支付方重新指定，伤害按「此法术本回合已造成伤害次数」逐次 +1。
		if bool(extra.get("repeat_by_target_controller", false)) and src_cid != "":
			var base_n14 := int(extra.get("base_n", 0))
			if base_n14 <= 0:
				base_n14 = int(extra.get("n", 0))
			var hits14 := int(sim.spell_damage_hits.get(src_cid, 0))
			sim.request_repeat_exec(int(t["side"]), s, src_cid, base_n14 + hits14,
				base_n14, extra.get("repeat_cost", {"power_any": 1}),
				"%s · 再次打出此法术" % sim.card_name(src_cid),
				"官方原文：对一名单位造成2点伤害。其控制者可以选择支付[A]，以此再次打出此法术。"
				+ "若如此做，则此法术在本回合内每造成过一次伤害，便额外造成1点伤害。")
		# [溅射] UNL 新月打击：目标所在战场的其他敌方单位各受 splash_n 点伤害。
		# 只有显式打开 splash_same_bf 的法术才进来，既有伤害法术零影响。
		var splash_n := int(extra.get("splash_n", 0))
		if splash_n > 0 and bool(extra.get("splash_same_bf", false)):
			var splash_bf = sim.bf_of(int(t["col"]), int(t["row"]))
			if splash_bf >= 0:
				for su in sim.units.duplicate():
					if int(su["uid"]) == int(t["uid"]) or int(su["side"]) == s:
						continue
					if sim.bf_of(int(su["col"]), int(su["row"])) != splash_bf:
						continue
					su["damage"] = int(su["damage"]) + splash_n
					if src_cid != "" and sim.is_spell(src_cid):
						su["spell_damaged"] = true
					sim.log_line("  「%s」溅射：「%s」受到 %d 点伤害（承伤 %d/%d）" % [
						sim.card_name(src_cid), sim.card_name(String(su["cid"])), splash_n,
						int(su["damage"]), sim._eff_might(su)], "bad")
					if sim._lethal_or_replacement(su):
						sim.kill_unit(su)
		# 我流奥义！隼舞：伤害结算后移动一名友方单位（效果移动 355.4.a）
		if bool(extra.get("then_move_ally", false)):
			var movable_a := false
			for ma2 in sim.units:
				if int(ma2["side"]) == s \
						and not sim.effect_move_cells(int(ma2["uid"])).is_empty():
					movable_a = true
					break
			if movable_a:
				sim.pending_target = {"side": s, "kind": "move_ready", "src_uid": -1,
					"cid": src_cid, "spell": true, "ready_after": false}
				sim.log_line("  → 然后移动一名友方单位（选择单位与落点）", "sys")
				sim.changed.emit()
				return true
		# 星落：同一次施放要结算两次伤害，第一次结算后重新挂起目标
		var shots_left := int(extra.get("shots", 1)) - 1
		if shots_left > 0 and not sim._spell_targets(s, bool(extra.get("bf_only", false)), 0, "any").is_empty():
			sim.pending_target = {"side": s, "kind": "spell_damage", "src_uid": -1,
				"cid": src_cid, "spell": true, "n": int(extra.get("n", 0)),
				"bf_only": bool(extra.get("bf_only", false)),
				"base_only": bool(extra.get("base_only", false)),
				"n_if_attacker": int(extra.get("n_if_attacker", 0)),
				"scope": String(extra.get("scope", "any")),
				"unless_draw": int(extra.get("unless_draw", 0)),
				"draw_on_kill": bool(extra.get("draw_on_kill", false)),
				"banish_on_kill": bool(extra.get("banish_on_kill", false)), "shots": shots_left,
				"exclude_uid": int(t["uid"]) if bool(extra.get("exclude_prev", false)) \
					else int(extra.get("exclude_uid", -1)),
				"exclude_prev": bool(extra.get("exclude_prev", false)),
				"echo_again": bool(extra.get("echo_again", false))}
			sim.log_line("「%s」还需结算 %d 次伤害，请继续选择目标" % [
				sim.card_name(src_cid), shots_left], "sys")
	elif kind == "steal":
		# 据为己有：获得敌方战场单位的控制权，召回你的基地
		if int(t["side"]) == s or sim.bf_of(int(t["col"]), int(t["row"])) == -1:
			sim.log_line("夺取目标须为敌方战场单位，跳过", "sys")
			sim.changed.emit()
			return true
		if not sim.shield_gate(s, t):
			sim.changed.emit()
			return true
		var old_side := int(t["side"])
		# 首次被夺取时盖 owner（所属者不随控制权改变）；已有 owner 不覆盖。
		if not t.has("owner"):
			t["owner"] = old_side
		t["side"] = s
		sim._move_unit_to_base(t)
		sim.log_line("%s「%s」：夺取%s「%s」的控制权并召回基地（%d,%d）" % [
			sim.side_name(s), sim.card_name(src_cid), sim.side_name(old_side),
			sim.card_name(String(t["cid"])), int(t["col"]), int(t["row"])], "good")
	elif kind == "fleeting":
		# 逝水如镜：目标获得 [瞬息]（其控制者下个开始阶段、计分前摧毁）
		if sim.bf_of(int(t["col"]), int(t["row"])) == -1:
			sim.log_line("[瞬息] 的目标须在战场上，跳过", "sys")
			sim.changed.emit()
			return true
		if not sim.shield_gate(s, t):
			sim.changed.emit()
			return true
		t["fleeting"] = true
		sim.log_line("%s「%s」：指定「%s」获得 [瞬息]（其控制者下回合开始阶段、计分前摧毁）" % [
			sim.side_name(s), sim.card_name(src_cid), sim.card_name(String(t["cid"]))], "good")
	elif kind == "assault_s":
		# 顺劈：指定一名单位本回合获得 [强攻N]（仅作为进攻方时 [S]+N）
		if not sim.shield_gate(s, t):
			sim.changed.emit()
			return true
		var an := int(extra.get("n", 0))
		t["assault_s"] = int(t.get("assault_s", 0)) + an
		sim.log_line("%s「%s」：指定「%s」本回合获得 [强攻%d]" % [
			sim.side_name(s), sim.card_name(src_cid), sim.card_name(String(t["cid"])), an], "good")
	elif kind == "equip":
		# [装配]：把装备附着到选定的己方单位
		var gu := int(extra.get("gear_uid", -1))
		# [灵便]：打出此牌时直接贴附，不支付 [装配] 费用（卡面效果，不是 [装配] 能力）。
		var flexible := bool(extra.get("from_flexible", false))
		var cost_paid := bool(extra.get("cost_paid", false))
		if int(t["side"]) != s:
			sim.log_line("[装配] 目标须为受你控制的单位，跳过", "sys")
			sim.changed.emit()
			return true
		# 装配开链（维护者口径 2026-11-17）：目标选定后，装备能力作为技能项入链，
		# 对手可响应；「选友方为目标」的传奇触发随后入链 → 后发先至先结算。
		# 结算时再由 _dispatch_spell_item(via=equip_ability) 回到这里支付并贴附。
		if not bool(extra.get("from_chain", false)) and sim._use_trigger_chain() \
				and not sim._chain_busy and sim.pending_counter.is_empty() \
				and sim.pending_target.is_empty() and sim.pending_peek.is_empty() \
				and sim.pending_discard.is_empty() and sim.pending_repeat_exec.is_empty():
			sim._begin_equip_chain(s, src_cid, uid, gu, flexible, cost_paid)
			sim.changed.emit()
			return true
		# 放逐之锋：费用已在选择阶段用「让一名友方休眠」支付，这里不再扣费/横置。
		if cost_paid:
			sim.log_line("[装配]「%s」：休眠费用已支付 → 贴附到「%s」" % [
				sim.card_name(src_cid), sim.unit_name(t)], "sys")
		# [装配] 费用（如 [C]）：在贴附时支付；付不起则留在装备区未装配。
		# 海克斯护手的 equip_cost 已由「按宿主战力补差」路径结算，不能重复收。
		var ec = {} if flexible or cost_paid else sim._equip_cost_for(sim._gear_by_uid(gu))
		var ec_dynamic := int(sim.eff_of(src_cid).get("cost_minus_max_ally_might", 0)) > 0
		if not ec_dynamic and not ec.is_empty():
			if not sim._cost_affordable(s, ec, false, true):
				sim.log_line("[装配] 支付 %s 的费用不足 → 「%s」留在装备区未装配" % [
					sim.extra_cost_desc(ec), sim.card_name(src_cid)], "bad")
				sim.changed.emit()
				return true
			sim._pay_single(s, ec, "", true)
			sim.sync_rune_counters(s)
			sim.log_line("[装配] 支付 %s → 「%s」贴附到「%s」" % [
				sim.extra_cost_desc(ec), sim.card_name(src_cid), sim.unit_name(t)], "sys")
		elif flexible:
			sim.log_line("[灵便]「%s」打出时直接贴附到「%s」（无需支付 [装配] 费用）" % [
				sim.card_name(src_cid), sim.card_name(String(t["cid"]))], "good")
		# UNL 海克斯科技护手：官方「法力费用减少你所选单位的战力」。
		# 付费时尚未选宿主，按己方最高战力预减；此处按所选宿主补收差额，
		# 使最终实付费用与玩家指定的宿主完全一致（付不起则拒绝装配）。
		if int(sim.eff_of(src_cid).get("cost_minus_max_ally_might", 0)) > 0:
			var eh_gap = sim._equip_host_gap(s, uid)
			if eh_gap > 0:
				# 人力手动法力：先挂起让玩家选横置哪几枚，再补付差额并贴附。
				if sim.manual_mana_ui and sim._human_controls(s) and not sim._ai_decides(s) \
						and sim.pending_target.is_empty():
					sim.pending_target = {"side": s, "kind": "equip_dynamic_pay",
						"gear_uid": gu, "host_uid": uid, "gap": eh_gap,
						"src_cid": src_cid}
					sim.log_line("  「%s」：请选择横置的符文补付 %d 法力" % [
						sim.card_name(src_cid), eh_gap], "sys")
					sim.changed.emit()
					return true
				if sim.available_energy(s) < eh_gap:
					sim.log_line("  「%s」：按所选单位战力需补付 %d 法力，资源不足 → 无法装配" % [
						sim.card_name(src_cid), eh_gap], "bad")
					sim.changed.emit()
					return true
				sim._pay_single(s, {"energy": eh_gap})
				sim.sync_rune_counters(s)
				sim.log_line("  「%s」：费用按所选单位战力结算，补付 %d 法力" % [
					sim.card_name(src_cid), eh_gap], "sys")
		sim.attach_gear(gu, uid)
	elif kind == "debuff_s":
		# 「本回合内[S]-N，不得低于 1[S]」
		var mel_de = sim._controller_debuff_extra(s)
		if mel_de > 0:
			extra = extra.duplicate(true)
			extra["n"] = int(extra.get("n", 0)) + mel_de
			sim.log_line("  「梅尔」[已强化]：本次减益额外 -%d" % mel_de, "gold")
		var req_dom_d := String(extra.get("domain", ""))
		if req_dom_d != "" \
				and not (((t.get("card", {}) as Dictionary).get("domains", [])) as Array).has(req_dom_d):
			sim.log_line("「%s」只能指定具有 [%s] 的敌方单位，跳过" % [
				sim.card_name(src_cid), sim.domain_label(req_dom_d)], "sys")
			sim.changed.emit()
			return true
		var dn := int(extra.get("n", 0))
		# 未显式指定 floor 时按来源卡卡面判断（OGN 的「不得低于1[S]」自动夹 1）。
		var fl := int(extra.get("floor", sim._power_floor_of(src_cid)))
		var before = sim._eff_might(t)
		t["buff_s"] = int(t.get("buff_s", 0)) - dn
		# 只有卡面写明「不得低于 1[S]」的卡才传 floor>0；未写的允许减到负数，
		# 战斗中总战力求和处已有 maxi(0, ...) → 负战力按 0 结算（维护者规则 2026-11-19）。
		if fl > 0 and int(sim._base_card_might(t)) + int(t.get("buff_s", 0)) < fl:
			t["buff_s"] = fl - int(sim._base_card_might(t))
		sim.log_line("%s 「%s」本回合 [S]-%d（%d → %d）" % [
			sim.side_name(s), sim.card_name(String(t["cid"])), dn, before, sim._eff_might(t)], "bad")
		# 减力后若已有伤害标记达到当前战力 → 立即摧毁（风箱 + 千尾类组合）
		sim._kill_lethal_damaged()
	elif kind == "stun_s":
		# 烈阳首领：目标已被眩晕 → 改为摧毁
		if bool(extra.get("destroy_if_stunned", false)) and bool(t.get("stunned", false)):
			sim.log_line("  「%s」：目标「%s」已被眩晕 → 改为摧毁" % [
				sim.card_name(src_cid), sim.card_name(String(t["cid"]))], "bad")
			sim.kill_unit(t)
			sim.changed.emit()
			return true
		# 「存在焦虑」：目标已被眩晕 → 改为让该单位返回其所属的手牌
		if bool(extra.get("bounce_if_stunned", false)) and bool(t.get("stunned", false)):
			var bo := int(t["side"])
			var bc := String(t["cid"])
			sim.detach_gear_of(int(t["uid"]))
			sim.units.erase(t)
			(sim.ps[bo]["hand"] as Array).append(bc)
			sim.log_line("%s：「%s」已被眩晕 → 改为返回其拥有者手牌" % [
				sim.side_name(s), sim.card_name(bc)], "good")
			sim.recompute_control()
			sim.changed.emit()
			return true
		# 眩晕：本回合内无法造成战斗伤害
		t["stunned"] = true
		sim.log_line("%s 「%s」被眩晕（本回合无法造成战斗伤害）" % [
			sim.side_name(s), sim.card_name(String(t["cid"]))], "bad")
		# 传奇补充表：眩晕敌方单位事件（曙光女神）
		sim.legend_trigger("stun_enemy", s, {"uid": int(t["uid"])})
		sim._vex_on_enemy_stunned(s, t)
	elif kind == "prevent_next_d":
		# 反击风暴：抵挡该单位下一次受到的伤害
		t["prevent_next_d"] = true
		sim.log_line("%s「%s」：指定「%s」抵挡其下一次受到的伤害" % [
			sim.side_name(s), sim.card_name(src_cid), sim.card_name(String(t["cid"]))], "good")
	elif kind == "equipped_strike":
		# 击倒：配装友方对敌方造成等同其战力的伤害，然后卸除一件武装
		if int(t["side"]) == s:
			sim.log_line("「%s」只能指定敌方单位，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		if src.is_empty():
			sim.log_line("「%s」：配装友方已不在场，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		if not sim.shield_gate(s, t):
			sim.changed.emit()
			return true
		var es_dmg := int(extra.get("n", sim._eff_might(src)))
		t["damage"] = int(t["damage"]) + es_dmg
		sim.log_line("%s「%s」：「%s」对「%s」造成 %d 点伤害（承伤 %d/%d）" % [
			sim.side_name(s), sim.card_name(src_cid), sim.card_name(String(src["cid"])),
			sim.card_name(String(t["cid"])), es_dmg, int(t["damage"]), sim._eff_might(t)], "bad")
		if sim._lethal_or_replacement(t):
			sim.kill_unit(t)
		for g in (sim.gear[s] as Array):
			if int((g as Dictionary).get("host_uid", -1)) == int(src["uid"]):
				var gname_es = sim.card_name(String((g as Dictionary)["cid"]))
				sim.detach_gear_of(int(src["uid"]))
				sim.log_line("  → 卸除「%s」的一件武装「%s」" % [
					sim.card_name(String(src["cid"])), gname_es], "sys")
				break
	elif kind == "steal_temp":
		# 恶意收购：夺取敌方战场单位控制权，让其活跃；无其他敌军则征服，否则开战
		if int(t["side"]) == s or sim.bf_of(int(t["col"]), int(t["row"])) == -1:
			sim.log_line("夺取目标须为敌方战场单位，跳过", "sys")
			sim.changed.emit()
			return true
		if not sim.shield_gate(s, t):
			sim.changed.emit()
			return true
		var bf_st = sim.bf_of(int(t["col"]), int(t["row"]))
		var old_owner_st := int(t["side"])
		var ctrl_pre_steal_st := int(sim.control[bf_st])
		# 首次被夺取时盖 owner；已有 owner 不覆盖。
		if not t.has("owner"):
			t["owner"] = old_owner_st
		t["side"] = s
		t["exhausted"] = false
		t["temp_owner"] = old_owner_st
		(sim.temp_stolen[s] as Array).append(int(t["uid"]))
		sim.log_line("%s「%s」：夺取%s「%s」的控制权并让其活跃（%s）" % [
			sim.side_name(s), sim.card_name(src_cid), sim.side_name(old_owner_st),
			sim.card_name(String(t["cid"])), sim.bf_label(bf_st)], "good")
		sim.recompute_control()
		if sim.units_in_bf(old_owner_st, bf_st).is_empty():
			if int(sim.control[bf_st]) == s and ctrl_pre_steal_st != s:
				# FAQ 140：夺取该战场唯一敌方单位后，必须先经过一次
				# 「非战斗法术对决」，对决结束才确立控制/计征服分。
				# 结算链尚未清空 → 先排队，等链收尾再开对决（与移动进入同口径）。
				if sim.ui_reactions:
					sim.pending_battles.append({"bf": bf_st, "atk": s,
						"before": ctrl_pre_steal_st, "noncombat": true})
					sim.log_line("  「%s」：该战场已无其他敌军 → 先进入非战斗法术对决（FAQ 140）" % [
						sim.card_name(src_cid)], "sys")
					sim._process_pending_battles()
					return true
				sim.try_score(s, bf_st, "conquer")
			elif int(sim.control[bf_st]) == s:
				sim.try_score(s, bf_st, "conquer")
		else:
			var ctrl_before_st := int(sim.control[bf_st])
			sim.showdown(bf_st, s)
			# 开战/法术对决/学院展示/重入链或伤害预览会接管后续计分；
			# 只有本函数同步收完才补记。
			if sim.pending_combat_showdown.is_empty() and sim._resume_showdown.is_empty() \
					and sim.pending_peek.is_empty() \
					and not sim._defer_conquer_to_damage(ctrl_before_st, -2):
				sim.recompute_control()
				var ctrl_after_st := int(sim.control[bf_st])
				if ctrl_after_st >= 0 and ctrl_before_st != ctrl_after_st:
					sim.try_score(ctrl_after_st, bf_st, "conquer")
	elif kind == "move_damage_any":
		# 阿卡丽：对选择的起点/终点单位造成 N 点伤害
		var md_u = sim.unit_by_id(uid)
		if not md_u.is_empty():
			var md_n := int(extra.get("n", 1))
			md_u["damage"] = int(md_u.get("damage", 0)) + md_n
			sim.log_line("  阿卡丽：对「%s」造成 %d 点伤害" % [
				sim.card_name(String(md_u["cid"])), md_n], "bad")
			if sim._lethal_or_replacement(md_u):
				sim.kill_unit(md_u)
	elif kind == "destroy_unit":
		# 摧毁：直接移入废牌堆
		if String(extra.get("scope", "any")) == "enemy" and int(t["side"]) == s:
			sim.log_line("「%s」只能摧毁敌方单位，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		# 团结箴言：只允许摧毁具有指定领域的单位
		var req_dom := String(extra.get("domain", ""))
		if req_dom != "" and not sim.card_has_domain(t.get("card", {}), req_dom):
			sim.log_line("「%s」只能摧毁具有 [%s] 的单位，跳过" % [
				sim.card_name(src_cid), sim.domain_label(req_dom)], "sys")
			sim.changed.emit()
			return true
		var mm_d := int(extra.get("max_might", 0))
		if mm_d > 0 and sim._eff_might(t) > mm_d:
			sim.log_line("「%s」只能摧毁战力不高于 %d 的单位（目标战力 %d），跳过" % [
				sim.card_name(src_cid), mm_d, sim._eff_might(t)], "sys")
			sim.changed.emit()
			return true
		if not sim.shield_gate(s, t):
			sim.changed.emit()
			return true
		var tm_d = sim._eff_might(t)
		sim.log_line("%s 「%s」被摧毁" % [sim.side_name(s), sim.card_name(String(t["cid"]))], "bad")
		var was_own_d := int(t["side"]) == s
		var draw_owner_d := int(extra.get("draw_owner", 0))
		sim.kill_unit(t)
		# 暗刃：被摧毁单位的控制者抽 N 张
		if draw_owner_d > 0:
			sim.draw_cards(int(t["side"]), draw_owner_d)
			sim.log_line("  「%s」：被摧毁单位的控制者%s抽 %d 张" % [
				sim.card_name(src_cid), sim.side_name(int(t["side"])), draw_owner_d], "good")
		# 血钱：摧毁敌方 → 1 枚休眠「金币」；摧毁友方 → 2 枚
		var coin_n_d := int(extra.get("coin_if_own", 0)) if was_own_d \
			else int(extra.get("coin_if_enemy", 0))
		for _cd in range(coin_n_d):
			sim.deploy_coin(s, false)
		# UNL 第 14 批：涌泉之恨 —— 被摧毁的单位战力 ≤3[S] →
		# 「则进行一次：你可以选择支付[A]，以此将此牌从废牌堆中打出」
		var tr_le := int(extra.get("trash_replay_if_might_le", 0))
		if tr_le > 0 and tm_d <= tr_le:
			sim.pending_replay_req = {
				"side": s, "cid": src_cid, "mode": "spell",
				"cost": extra.get("trash_replay_cost", {"power_any": 1}),
				"title": "%s · 从废牌堆重播" % sim.card_name(src_cid),
				"hint": "官方原文：摧毁战场上的一名单位。然后，如果该单位不高于 3[S]，"
					+ "则进行一次：你可以选择支付[A]，以此将此牌从废牌堆中打出。",
			}
	elif kind == "duel_ally":
		# 暴走第一段：选定友方；可支付[C]给予其本回合 [S]+2；随后选择敌方
		if int(t["side"]) != s:
			sim.log_line("「%s」只能先指定友方单位，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		if int(extra.get("pay_power", 0)) > 0 and sim.field_runes_of(s, "body") >= 1:
			sim.spend_runes(s, {"energy": 0, "power": 1, "power_domain": "body"})
			t["buff_s"] = int(t.get("buff_s", 0)) + int(extra.get("n", 0))
			sim.log_line("  「%s」：支付[C] → 「%s」本回合 [S]+%d（现 %d）" % [
				sim.card_name(src_cid), sim.card_name(String(t["cid"])),
				int(extra.get("n", 0)), sim._eff_might(t)], "good")
		else:
			sim.log_line("  「%s」：未支付额外[C]（或没有[C]符文）→ 友方不加战力" % [
				sim.card_name(src_cid)], "sys")
		if sim._spell_targets(s, false, 0, "enemy").is_empty():
			sim.log_line("  「%s」：没有敌方单位可互拼 → 效果结束" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		sim.pending_target = {"side": s, "kind": "duel_enemy", "src_uid": int(t["uid"]),
			"cid": src_cid, "spell": true}
		sim.log_line("  → 选择一名敌方单位与「%s」相互造成等同战力的伤害" % [
			sim.card_name(String(t["cid"]))], "sys")
	elif kind == "duel_enemy":
		# 暴走第二段：双方以当前战力互造成伤害
		if int(t["side"]) == s:
			sim.log_line("「%s」第二段须指定敌方单位，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		var ally_d = src
		if ally_d.is_empty():
			sim.log_line("  「%s」：友方单位已不在场 → 敌方不受伤害" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		var am_d = sim._eff_might(ally_d)
		var em_d = sim._eff_might(t)
		sim.log_line("%s「%s」：「%s」与「%s」相互造成伤害（%d / %d）" % [
			sim.side_name(s), sim.card_name(src_cid), sim.card_name(String(ally_d["cid"])),
			sim.card_name(String(t["cid"])), am_d, em_d], "bad")
		sim._rad_hit(ally_d, em_d, src_cid)
		sim._rad_hit(t, am_d, src_cid)
	elif kind == "duel_any_a":
		# 巨人之战第一段：选定第一名单位，之后再选第二名
		sim.pending_target = {"side": s, "kind": "duel_any_b", "src_uid": int(t["uid"]),
			"cid": src_cid, "spell": true,
			"echo_again": bool(extra.get("echo_again", false))}
		sim.log_line("  → 选择第二名单位与「%s」相互造成伤害" % sim.card_name(String(t["cid"])), "sys")
	elif kind == "duel_any_b":
		# 巨人之战第二段：两名单位以自身战力互造成伤害
		var da_other = src
		if da_other.is_empty() or int(da_other["uid"]) == int(t["uid"]):
			sim.log_line("  「%s」：第一名单位已不在场 → 效果落空" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		var am_a = sim._eff_might(da_other)
		var em_a = sim._eff_might(t)
		sim.log_line("%s「%s」：「%s」与「%s」相互造成伤害（%d / %d）" % [
			sim.side_name(s), sim.card_name(src_cid), sim.card_name(String(da_other["cid"])),
			sim.card_name(String(t["cid"])), am_a, em_a], "bad")
		sim._rad_hit(da_other, em_a, src_cid)
		sim._rad_hit(t, am_a, src_cid)
	elif kind == "to_deck_unit":
		# 持卫的裁决第一段：选定敌方战场单位 → 由拥有者选择置于牌库顶或底
		if int(t["side"]) == s or sim.bf_of(int(t["col"]), int(t["row"])) == -1:
			sim.log_line("「%s」只能指定敌方战场单位，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		sim.pending_target = {"side": s, "kind": "to_deck_choice", "src_uid": int(t["uid"]),
			"cid": src_cid, "spell": true,
			"options": ["置于牌库顶", "置于牌库底"],
			"title": "持卫的裁决 · 置于牌库顶或底",
			"echo_again": bool(extra.get("echo_again", false))}
		sim.log_line("  → 决定「%s」置于其拥有者牌库的顶部还是底部" % [
			sim.card_name(String(t["cid"]))], "sys")
	elif kind == "fleeting_own_draw":
		# 暗影的召唤：目标获得 [瞬息]，然后抽 N 张
		t["fleeting"] = true
		sim.log_line("%s「%s」：「%s」获得 [瞬息]（其控制者下个开始阶段、计分前摧毁）" % [
			sim.side_name(s), sim.card_name(src_cid), sim.card_name(String(t["cid"]))], "good")
		sim.draw_cards(s, int(extra.get("n", 2)))
	elif kind == "move_enemy_base_draw_solo":
		# 隔绝：敌方战场单位移回基地；若该战场有落单的敌方单位则抽 N 张
		if int(t["side"]) == s or sim.bf_of(int(t["col"]), int(t["row"])) == -1:
			sim.log_line("「%s」只能指定敌方战场单位，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		var mv_bf = sim.bf_of(int(t["col"]), int(t["row"]))
		var mv_side := int(t["side"])
		sim._move_unit_to_base(t)
		sim.log_line("%s「%s」：将「%s」从战场 %s 移回其基地" % [
			sim.side_name(s), sim.card_name(src_cid), sim.card_name(String(t["cid"])),
			sim.bf_label(mv_bf)], "good")
		var remain_e = sim.units_in_bf(mv_side, mv_bf).size()
		if remain_e == 1:
			sim.draw_cards(s, int(extra.get("n", 1)))
			sim.log_line("  该战场只剩 1 名敌方单位（落单）→ 抽 %d 张" % [
				int(extra.get("n", 1))], "good")
		sim.recompute_control()
	elif kind == "double_might":
		# 终极统治：本回合让目标战力翻倍，并获得「[A][A]：让我变为活跃」
		var cur_dm = sim._eff_might(t)
		t["buff_s"] = int(t.get("buff_s", 0)) + cur_dm
		t["temp_unit_t"] = {"op": "self_ready", "no_tap": true,
			"repeatable": true, "cost": {"power_any": 2}}
		# 背水一战：同时还让该单位获得 [瞬息]（终极统治没有这句）。
		if bool(extra.get("make_fleeting", false)):
			t["fleeting"] = true
			sim.log_line("  「%s」：同时获得 [瞬息]" % sim.card_name(String(t["cid"])), "sys")
		sim.log_line("%s 「%s」战力翻倍 → 本回合 [S]+%d（现 %d），并获得「[A][A]：让我变为活跃」" % [
			sim.side_name(s), sim.card_name(String(t["cid"])), cur_dm, sim._eff_might(t)], "gold")
	elif kind == "strip_destroy":
		# 血戮：若目标 [已强化] 则先解除，然后战力 ≤N[S] 则摧毁
		if sim.is_empowered(t):
			t["empowered"] = 0
			sim.log_line("  「%s」的强化被解除" % sim.card_name(String(t["cid"])), "sys")
		var mm_sd := int(extra.get("max_might", 3))
		if sim._eff_might(t) <= mm_sd:
			if sim.shield_gate(s, t):
				sim.log_line("%s 「%s」战力 %d ≤ %d → 摧毁" % [
					sim.side_name(s), sim.card_name(String(t["cid"])), sim._eff_might(t), mm_sd], "bad")
				sim.kill_unit(t)
		else:
			sim.log_line("  「%s」战力 %d > %d → 未被摧毁" % [
				sim.card_name(String(t["cid"])), sim._eff_might(t), mm_sd], "sys")
	elif kind == "banish_or_bounce":
		# 风灵瞬转：战力 ≤N[S] → 放逐；否则返回其所属手牌
		if sim.bf_of(int(t["col"]), int(t["row"])) == -1:
			sim.log_line("「%s」的目标须在战场上，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		if not sim.shield_gate(s, t):
			sim.changed.emit()
			return true
		var bb_side := int(t["side"])
		var bb_cid := String(t["cid"])
		var mm_bb := int(extra.get("max_might", 3))
		var bb_m = sim._eff_might(t)
		sim.detach_gear_of(int(t["uid"]))
		sim.units.erase(t)
		if bb_m <= mm_bb:
			(sim.banished[bb_side] as Array).append(bb_cid)
			sim.log_line("%s 「%s」战力 ≤%d → 放逐" % [
				sim.side_name(s), sim.card_name(bb_cid), mm_bb], "bad")
		else:
			(sim.ps[bb_side]["hand"] as Array).append(bb_cid)
			sim.log_line("%s 「%s」战力 >%d → 返回其手牌" % [
				sim.side_name(s), sim.card_name(bb_cid), mm_bb], "good")
		sim.recompute_control()
	elif kind == "banish_replay":
		# 时空裂隙：放逐目标单位，然后其拥有者将其无视费用打回同一位置。
		# 打回的是全新实例：承伤 / 临时增益 / 强化全部清零，并重新触发打出效果。
		if not sim.shield_gate(s, t):
			sim.changed.emit()
			return true
		var br_side := int(t["side"])
		var br_owner: int = int(sim.unit_owner(t))
		var br_col := int(t["col"])
		var br_row := int(t["row"])
		var br_cid := String(t["cid"])
		sim.detach_gear_of(int(t["uid"]))
		sim.units.erase(t)
		sim.to_banish(br_side, br_cid, "「%s」放逐后打回同一位置" % sim.card_name(src_cid))
		# 落岩之径：单位无法被打出到此处 → 时空裂隙也无法把它打回，直接保持放逐。
		var br_bf = sim.bf_of(br_col, br_row)
		if sim.unit_play_banned_at(br_bf):
			sim.log_line("  「%s」被放逐；%s 禁止单位被打出 → 保持放逐" % [
				sim.card_name(br_cid), sim.bf_label(br_bf)], "bad")
			sim.recompute_control()
			sim.changed.emit()
			return true
		# 颂雷者布林希尔：目标拥有者本回合不能出牌 → 无法「打回」，保持放逐。
		# （时空裂隙的后续本来就是让拥有者无视费用打出，仍然受「不能打出卡牌」限制。）
		if bool(sim.play_ban[br_side]):
			sim.log_line("  「%s」被放逐；%s 本回合不能出牌 → 保持放逐" % [
				sim.card_name(br_cid), sim.side_name(br_side)], "bad")
			sim.recompute_control()
			sim.changed.emit()
			return true
		var br_lands: Array = sim._banish_replay_lands(br_side, br_cid, br_col, br_row)
		if br_lands.is_empty():
			sim.log_line("  「%s」被放逐；没有合法打回落点 → 保持放逐" % sim.card_name(br_cid), "bad")
			sim.recompute_control()
			sim.changed.emit()
			return true
		# 多个强制落点冲突：由拥有者选择其一、忽略其余（FAQ 44）。
		if sim.ui_reactions and sim._human_controls(br_side) and not sim._ai_decides(br_side) \
				and br_lands.size() > 1:
			var br_opts: Array = []
			var br_acts: Array = []
			for lv in br_lands:
				var ld: Dictionary = (lv as Dictionary)
				br_opts.append(String(ld.get("label", "")))
				br_acts.append({"type": "banish_replay_land", "s": br_side,
					"cid": br_cid, "col": int(ld.get("c", -1)),
					"row": int(ld.get("r", -1)), "roost": bool(ld.get("roost", false)),
					"owner": br_owner})
			sim.pending_target = {"side": br_side, "kind": "choice", "cid": br_cid,
				"src_uid": -1,
				"title": "时空裂隙：选择将「%s」打回哪个位置？" % sim.card_name(br_cid),
				"description": "多个强制落点冲突时，由你选择其中一个、忽略其余。",
				"options": br_opts, "option_actions": br_acts}
			sim.log_line("%s「%s」：选择打回落点（%d 个合法位置）" % [
				sim.side_name(br_side), sim.card_name(br_cid), br_lands.size()], "sys")
			sim.recompute_control()
			sim.changed.emit()
			return true
		# AI / 无头：保持原口径（优先原位置；原位置非法时才用龙栖峰授权落点）。
		var br_pick: Dictionary = (br_lands[0] as Dictionary)
		for lv2 in br_lands:
			if not bool((lv2 as Dictionary).get("roost", false)):
				br_pick = lv2
				break
		sim._banish_replay_land(br_side, br_cid,
			int(br_pick.get("c", br_col)), int(br_pick.get("r", br_row)),
			bool(br_pick.get("roost", false)), br_owner)
	elif kind == "sacrifice_pick":
		# 断魂一扼第一段：选择要摧毁的友方单位
		if int(t["side"]) != s:
			sim.log_line("「%s」只能选择友方单位，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		sim.pending_target = {"side": s, "kind": "sacrifice_target", "src_uid": uid,
			"cid": src_cid, "spell": true}
		sim.log_line("「%s」：再选择另一名友方单位获得其战力" % [
			sim.card_name(src_cid)], "sys")
	elif kind == "sacrifice_target":
		# 断魂一扼第二段：摧毁先前所选单位；若实际摧毁则把战力给当前单位。
		if int(t["side"]) != s or uid == src_uid:
			sim.log_line("「%s」：目标须为另一名友方单位，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		var sac_u = sim.unit_by_id(src_uid)
		if not sac_u.is_empty():
			var gift_n = sim._eff_might(sac_u)
			sim.kill_unit(sac_u)
			t["buff_s"] = int(t.get("buff_s", 0)) + gift_n
			sim.log_line("「%s」：摧毁「%s」，把其 %d[S] 转给「%s」" % [
				sim.card_name(src_cid), sim.card_name(String(sac_u["cid"])), gift_n,
				sim.card_name(String(t["cid"]))], "bad")
		else:
			sim.log_line("「%s」：被选中的友方单位已不在场 → 不给予战力" % [
				sim.card_name(src_cid)], "sys")
		sim.draw_cards(s, 1)
		sim.changed.emit()
		return true
	elif kind == "buff_debuff_plus":
		# 距破之舞第一段：选定 +N 的单位（敌我皆可），走 _do_target 以触发刀锋舞者传奇，
		# 然后挂起第二段选 -N 的单位。两目标不得为同一单位。
		var bd_n := int(sim.pending_target.get("n", 2))
		var bd_cid := src_cid if src_cid != "" else String(sim.pending_target.get("cid", ""))
		sim.pending_target = {}
		sim._do_target(s, "buff_s", -1, uid,
			{"n": bd_n, "spell": true, "src_cid": bd_cid})
		sim.pending_target = {"side": s, "kind": "buff_debuff_minus", "src_uid": uid,
			"cid": bd_cid, "spell": true, "n": bd_n}
		sim.log_line("  「%s」：再选择另一名单位受到 [S]-%d" % [
			sim.card_name(bd_cid), bd_n], "sys")
		sim.changed.emit()
		return true
	elif kind == "buff_debuff_minus":
		# 距破之舞第二段：对当前单位 -N（下限 1），同样走 _do_target 触发选择事件。
		if uid == src_uid:
			sim.log_line("「%s」：不能重复指定同一单位，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		var bd_n2 := int(sim.pending_target.get("n", 2))
		sim.pending_target = {}
		sim._do_target(s, "debuff_s", -1, uid,
			{"n": bd_n2, "spell": true, "src_cid": src_cid})
		sim.changed.emit()
		return true
	elif kind == "rad_fight_enemy":
		# 轮回绝境第一段：敌方目标已选定 → 挂起友方目标选择。
		if int(t["side"]) == s:
			sim.log_line("「%s」只能指定敌方单位，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		sim.pending_target = {"side": s, "kind": "rad_fight_ally", "src_uid": uid,
			"cid": src_cid, "spell": true, "scope": "own",
			"debuff": int(extra.get("rad_fight_debuff", -2)),
			"buff": int(extra.get("rad_fight_buff", 2))}
		sim.log_line("%s「%s」：再选择一名友方单位（本回合 [S]+%d）" % [
			sim.side_name(s), sim.card_name(src_cid),
			maxi(0, int(extra.get("rad_fight_buff", 2)))], "sys")
		sim.changed.emit()
		return true
	elif kind == "rad_fight_ally":
		# 轮回绝境第二段：友方目标已选定 → 双方增减战力，然后互相造成伤害。
		if int(t["side"]) != s:
			sim.log_line("「%s」只能指定友方单位，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		var rf_deb2 := int(extra.get("rad_fight_debuff", -2))
		var rf_buf2 := int(extra.get("rad_fight_buff", 2))
		var rf_foe = sim.unit_by_id(src_uid)
		if rf_foe.is_empty() or int(rf_foe["side"]) == s:
			# 敌方目标在第二段选择前已离场：只保留友方增益。
			t["buff_s"] = int(t.get("buff_s", 0)) + rf_buf2
			sim.log_line("「%s」：敌方目标已离场 → 只给「%s」[S]+%d" % [
				sim.card_name(src_cid), sim.card_name(String(t["cid"])), maxi(0, rf_buf2)], "sys")
			sim.changed.emit()
			return true
		rf_foe["buff_s"] = int(rf_foe.get("buff_s", 0)) + rf_deb2
		t["buff_s"] = int(t.get("buff_s", 0)) + rf_buf2
		var rf_dmg_to_foe = sim._eff_might(t)
		var rf_dmg_to_ally = sim._eff_might(rf_foe)
		sim.log_line("「%s」：「%s」[S]-%d → %d，且「%s」[S]+%d → %d，互相造成 %d / %d 伤害" % [
			sim.card_name(src_cid), sim.card_name(String(rf_foe["cid"])), maxi(0, -rf_deb2),
			sim._eff_might(rf_foe), sim.card_name(String(t["cid"])), maxi(0, rf_buf2),
			sim._eff_might(t), rf_dmg_to_foe, rf_dmg_to_ally], "gold")
		sim._rad_hit(rf_foe, rf_dmg_to_foe, src_cid)
		sim._rad_hit(t, rf_dmg_to_ally, src_cid)
		sim.changed.emit()
		return true
	elif kind == "morde_replace_pick":
		# 红铁男替死第二段：友方目标已选定 → 执行替换。
		if int(t["side"]) != s:
			sim.log_line("「%s」只能指定友方单位，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		var mq: Dictionary = extra.get("morde", {})
		sim._finish_morde_choice(mq, true, t)
		return true
	elif kind == "gear_copy_pick":
		# 可疑的眼镜：复制对象已选定 → 把装配单位变成它的复制体。
		if int(t["side"]) != s or uid == src_uid:
			sim.log_line("「%s」：复制对象须为另一名友方单位，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		var cg: Dictionary = extra.get("gear", {})
		sim._apply_gear_copy_to(cg, src_uid, t)
		sim.changed.emit()
		return true
	elif kind == "move_ready":
		# 驭风而行第一段：选中的友方单位进入落点选择
		if int(t["side"]) != s:
			sim.log_line("「%s」只能移动友方单位，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		if sim.effect_move_cells(uid).is_empty():
			sim.log_line("「%s」没有可移动的落点，跳过" % sim.card_name(String(t["cid"])), "sys")
			sim.changed.emit()
			return true
		# ready_after：驭风而行移动后变活跃；隼舞等只移动、不改活跃状态。
		var ra_after := bool(sim.pending_target.get("ready_after", true))
		sim.pending_target = {"side": s, "kind": "move_dest", "src_uid": uid,
			"cid": src_cid, "spell": true, "ready_after": ra_after}
		sim.log_line("%s「%s」：请选择「%s」的移动落点（金色高亮格）" % [
			sim.side_name(s), sim.card_name(src_cid), sim.card_name(String(t["cid"]))], "sys")
	elif kind == "move_unit":
		# 移动一名单位（换到另一个战场 / 移回基地）。魅惑妖术的目标可以是基地单位，
		# 所以默认不限制战场；卡面写了 bf_only 的才拦。
		var mv_scope := String(sim.pending_target.get("scope", "any"))
		if mv_scope == "enemy" and int(t["side"]) == s:
			sim.log_line("「%s」只能移动敌方单位，跳过", "sys")
			sim.changed.emit()
			return true
		if mv_scope == "own" and int(t["side"]) != s:
			sim.log_line("「%s」只能移动友方单位，跳过", "sys")
			sim.changed.emit()
			return true
		if bool(sim.pending_target.get("bf_only", false)) \
				and sim.bf_of(int(t["col"]), int(t["row"])) == -1:
			sim.log_line("移动的目标须在战场上，跳过", "sys")
			sim.changed.emit()
			return true
		if not sim.shield_gate(s, t):
			sim.changed.emit()
			return true
		# 魅惑妖术：第二段由施法者选择移动落点（不一定回基地）。
		sim._offer_move_dest(s, src_cid, int(t["uid"]), true)
	elif kind == "move_mutual_first":
		# 猛龙摆尾第一段：选中敌方战场单位 → 选择效果移动的终点（355.4.a）。
		if int(t["side"]) == s or sim.bf_of(int(t["col"]), int(t["row"])) == -1:
			sim.changed.emit()
			return true
		if not sim.shield_gate(s, t):
			sim.changed.emit()
			return true
		var mm_uid := int(t["uid"])
		var mm_opts: Array = []
		var mm_locs: Array = []
		for p in sim.effect_move_locs(mm_uid):
			var loc := String(p["loc"])
			if loc == sim.LOC_BASE:
				mm_opts.append("其基地")
			else:
				var b = sim.loc_bf(loc)
				mm_opts.append("战场 %s（%s）" % [
					"A" if b == 0 else ("B" if b == 1 else "男爵巢穴"),
					sim.bf_label(b)])
			mm_locs.append(loc)
		if mm_locs.is_empty():
			sim.log_line("  「%s」：「%s」没有合法落点 → 互伤段不执行" % [
				sim.card_name(src_cid), sim.card_name(String(t["cid"]))], "sys")
			sim.pending_target = {}
			if not sim.pending_spell.is_empty() \
					and String(sim.pending_spell.get("cid", "")) == src_cid:
				sim._finish_spell(s, src_cid)
			sim._chain_tick()
			sim.changed.emit()
			return true
		sim.pending_target = {"side": s, "kind": "move_mutual_dest", "src_uid": mm_uid,
			"cid": src_cid, "spell": true, "options": mm_opts, "locs": mm_locs}
		sim.log_line("  「%s」：选择「%s」要移动到的位置" % [
			sim.card_name(src_cid), sim.card_name(String(t["cid"]))], "sys")
		sim.changed.emit()
		return true
	elif kind == "damage_marked":
		# 莫甘娜：造成等同于该单位已标记伤害的伤害
		if not sim.shield_gate(s, t):
			sim.changed.emit()
			return true
		var dm := int(t.get("damage", 0))
		t["damage"] = int(t["damage"]) + dm
		# UI 标记：法术造成伤害（0 点伤害不留标记）
		if dm > 0:
			t["spell_damaged"] = true
		sim.log_line("「%s」受到 %d 点伤害（等同其已标记伤害）" % [
			sim.card_name(String(t["cid"])), dm], "bad")
		if sim._lethal_or_replacement(t):
			sim.kill_unit(t)
	elif kind == "ready_unit":
		# 让一名单位变为活跃
		var was_ready_ex := bool(t.get("exhausted", false))
		t["exhausted"] = false
		sim.log_line("「%s」变为活跃状态" % sim.card_name(String(t["cid"])), "good")
		if was_ready_ex:
			sim._on_unit_ready(t)
		if bool(extra.get("no_move", false)):
			t["move_locked_turn"] = sim.turn
			sim.log_line("  「%s」本回合无法移动" % sim.card_name(String(t["cid"])), "sys")
	elif kind == "assault_wander":
		# UNL 强能冲拳：本回合 [强攻N] 与 [游走]
		if not sim.shield_gate(s, t):
			sim.changed.emit()
			return true
		var av := int(extra.get("n", 0))
		t["assault_s"] = int(t.get("assault_s", 0)) + av
		t["wander_s"] = true
		sim.log_line("%s「%s」：指定「%s」本回合获得 [强攻%d] 与 [游走]" % [
			sim.side_name(s), sim.card_name(src_cid), sim.card_name(String(t["cid"])), av], "good")
	elif kind == "damage_double":
		# UNL 莲花陷阱：本回合该单位受到的所有伤害翻倍
		if not sim.shield_gate(s, t):
			sim.changed.emit()
			return true
		t["damage_double"] = true
		sim.log_line("%s「%s」：指定「%s」本回合受到的伤害翻倍" % [
			sim.side_name(s), sim.card_name(src_cid), sim.card_name(String(t["cid"]))], "gold")
	elif kind == "buff_s_xp_win":
		# UNL 视死如归：本回合 [S]+N；该单位赢得战斗时获得经验
		if int(t["side"]) != s:
			sim.log_line("「%s」只能指定友方单位，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		var bx := int(extra.get("n", 0))
		t["buff_s"] = int(t.get("buff_s", 0)) + bx
		t["xp_on_win"] = int(extra.get("xp", 2))
		sim.log_line("%s「%s」：指定「%s」本回合 [S]+%d；其赢得战斗时获得 %d 经验" % [
			sim.side_name(s), sim.card_name(src_cid), sim.card_name(String(t["cid"])), bx,
			int(extra.get("xp", 2))], "good")
	elif kind == "banish_unit":
		# 放逐一名敌方单位（梅尔原文「战场上」→ 基地单位不可选）
		if bool(extra.get("bf_only", false)) and sim.bf_of(int(t["col"]), int(t["row"])) == -1:
			sim.log_line("放逐的目标须在战场上，跳过", "sys")
			sim.changed.emit()
			return true
		if int(t["side"]) == s:
			sim.log_line("放逐的目标须为敌方单位，跳过", "sys")
			sim.changed.emit()
			return true
		sim._banish_unit(t)
	elif kind == "reveal_dmg":
		# 崔斯特 [R]：指定目标 2 伤，此处其余敌方各 1 伤
		var bfs := int(extra.get("bf", -1))
		if not sim.shield_gate(s, t):
			sim.changed.emit()
			return true
		var others = sim.units_in_bf(1 - s, bfs)
		t["damage"] = int(t["damage"]) + 2
		sim.log_line("  [R] 「%s」受到 2 点伤害" % sim.card_name(String(t["cid"])), "bad")
		if sim._lethal_or_replacement(t):
			sim.kill_unit(t)
		for f in others:
			if int(f["uid"]) == int(t["uid"]):
				continue
			f["damage"] = int(f["damage"]) + 1
			sim.log_line("  [R] 「%s」受到 1 点伤害" % sim.card_name(String(f["cid"])), "bad")
			if sim._lethal_or_replacement(f):
				sim.kill_unit(f)
	elif kind == "reveal_stun":
		# 崔斯特 [Y]：眩晕指定敌方单位（其下回合无法唤醒）
		if not sim.shield_gate(s, t):
			sim.changed.emit()
			return true
		t["stunned"] = true
		sim.log_line("  [Y] 「%s」被眩晕（其下回合无法唤醒）" % sim.card_name(String(t["cid"])), "bad")
		# 传奇补充表：眩晕敌方单位事件（曙光女神）
		sim.legend_trigger("stun_enemy", s, {"uid": int(t["uid"])})
		sim._vex_on_enemy_stunned(s, t)
	# ---------- RAD（辉耀群星）目标结算 ----------
	elif kind == "disarm":
		# [缴械]：此处敌方单位本回合 [S]-N
		if int(t["side"]) == s:
			sim.log_line("[缴械] 的目标须为敌方单位，跳过", "sys")
			sim.changed.emit()
			return true
		var dn := int(extra.get("n", 1))
		t["disarm_s"] = int(t.get("disarm_s", 0)) + dn
		sim.log_line("  [缴械%d] 「%s」本回合 [S]-%d（现战力 %d）" % [
			dn, sim.card_name(String(t["cid"])), dn, sim._eff_might(t)], "bad")
	elif kind == "enemy_bf":
		# 战争集结：敌方占领战场 → 三名 1[S]「随从」指示物
		var bfe := int(extra.get("bf", -1))
		if bfe < 0:
			sim.changed.emit()
			return true
		var cnt := int(extra.get("n", 3))
		var mg := int(extra.get("might", 1))
		for i in range(cnt):
			sim._spawn_token_at(s, mg, bfe, true)
		sim.log_line("%s 「%s」：在战场 %s 打出 %d 名 %d[S]「随从」指示物" % [
			sim.side_name(s), sim.card_name(src_cid), sim.bf_label(bfe), cnt, mg], "good")
	elif kind == "destroy_friendly":
		# 爆破增幅器：摧毁一个友方单位或装备 → 抽 1 张
		var n2 := int(extra.get("n", 1))
		var killed := false
		for u in sim.units:
			if int(u["uid"]) == uid:
				killed = true
				sim.kill_unit(u)
				break
		if not killed:
			sim._destroy_gear_by_uid(uid)
			killed = true
		if killed:
			sim.draw_cards(s, n2)
			sim.log_line("%s 「%s」：摧毁友方单位或装备 → 抽 %d 张" % [
				sim.side_name(s), sim.card_name(src_cid), n2], "good")
	elif kind == "assault_equal":
		# 乱殴：给予一名单位本回合等同于其战力的[强攻]
		var am = sim._eff_might(t)
		t["assault_s"] = int(t.get("assault_s", 0)) + am
		sim.log_line("%s 「%s」：「%s」本回合获得 [强攻%d]（战力 %d）" % [
			sim.side_name(s), sim.card_name(src_cid), sim.card_name(String(t["cid"])), am, am], "good")
	elif kind == "choice_dmg_or_gear":
		# 葬身沙海：①对战场单位 4 伤 ②摧毁一件装备
		var has_unit2 = sim.bf_of(int(t["col"]), int(t["row"])) != -1
		if has_unit2:
			if not sim.shield_gate(s, t):
				sim.changed.emit()
				return true
			var dmg := int(extra.get("n", 4))
			t["damage"] = int(t["damage"]) + dmg
			sim.log_line("%s 「%s」：对「%s」造成 %d 点伤害" % [
				sim.side_name(s), sim.card_name(src_cid), sim.card_name(String(t["cid"])), dmg], "bad")
			if sim._lethal_or_replacement(t):
				sim.kill_unit(t)
		else:
			var tg2 = sim._pick_gear_to_destroy(s)
			if tg2.is_empty():
				sim.log_line("%s 「%s」：没有装备可摧毁" % [sim.side_name(s), sim.card_name(src_cid)], "sys")
			else:
				sim._destroy_gear_by_uid(int(tg2["uid"]))
				sim.log_line("%s 「%s」：摧毁装备「%s」" % [
					sim.side_name(s), sim.card_name(src_cid), sim.card_name(String(tg2["cid"]))], "bad")
	elif kind == "move_enemy":
		# 海妖之歌：移动一名敌方单位
		var mdst = sim._ai_move_dest(s, int(t["uid"]))
		if mdst.is_empty():
			sim.log_line("%s 「%s」：目标无可达落点" % [sim.side_name(s), sim.card_name(src_cid)], "sys")
		else:
			sim._effect_move_at(t, int(mdst["c"]), int(mdst["r"]))
			sim.log_line("%s 「%s」：移动敌方「%s」到 (%d,%d)" % [
				sim.side_name(s), sim.card_name(src_cid), sim.card_name(String(t["cid"])),
				int(mdst["c"]), int(mdst["r"])], "good")
	elif kind == "move_ally_bomb":
		# 定点爆破：移动一名友方单位 → 随后部署「炸弹」
		var mdst2 = sim._ai_move_dest(s, int(t["uid"]))
		if not mdst2.is_empty():
			sim._effect_move_at(t, int(mdst2["c"]), int(mdst2["r"]))
			sim.log_line("%s 「%s」：移动友方「%s」" % [
				sim.side_name(s), sim.card_name(src_cid), sim.card_name(String(t["cid"]))], "good")
		sim.pending_target = {"side": s, "kind": "deploy_bomb", "src_uid": -1,
			"cid": src_cid, "spell": true, "n": 1, "options": [0, 1]}
		sim.log_line("  选择一处战场以部署「炸弹」", "sys")
	elif kind == "move_ally_open":
		# 恶魔魅影：移动到开放战场，或获得本回合[游走]
		var opened := -1
		for b in range(2):
			if sim.control[b] == sim.NO_CTRL:
				opened = b
				break
		if opened >= 0:
			var cols := [0, 1, 2] if opened == 0 else [4, 5, 6]
			var placed := false
			for cc in cols:
				if sim.units_at(cc, sim.BF_ROW).is_empty():
					sim._effect_move_to(t, "bf%d" % opened)
					placed = true
					break
			if placed:
				sim.log_line("%s 「%s」：友方「%s」移动到开放战场 %s" % [
					sim.side_name(s), sim.card_name(src_cid), sim.card_name(String(t["cid"])),
					sim.bf_label(opened)], "good")
			else:
				t["wander_s"] = true
				sim.log_line("  战场无空位 → 友方「%s」本回合获得 [游走]" % sim.card_name(String(t["cid"])), "good")
		else:
			t["wander_s"] = true
			sim.log_line("%s 「%s」：无开放战场 → 友方「%s」本回合获得 [游走]" % [
				sim.side_name(s), sim.card_name(src_cid), sim.card_name(String(t["cid"]))], "good")
	# ---------- SFD（铸魂淬炼）目标结算 ----------
	elif kind == "buff_s_per_enemy":
		# 矢志不退：本回合 [S]+N × 目标所在战场的敌方单位数
		var bf_t = sim.bf_of(int(t["col"]), int(t["row"]))
		if bf_t == -1 or int(t["side"]) != s:
			sim.log_line("「%s」的目标须为友方战场单位，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		var foes_t = sim.units_in_bf(1 - s, bf_t).size()
		var add_t = int(extra.get("n", 0)) * foes_t
		t["buff_s"] = int(t.get("buff_s", 0)) + add_t
		sim.log_line("%s「%s」：「%s」本回合 [S]+%d（此处敌方 %d 名 × %d）" % [
			sim.side_name(s), sim.card_name(src_cid), sim.card_name(String(t["cid"])),
			add_t, foes_t, int(extra.get("n", 0))], "good")
	elif kind == "bounce_friendly_then_enemy":
		# 造化弄人 / 海渊巨兽第一段：弹回另一名友方，然后由你选择一名敌方
		if int(t["side"]) != s or int(t["uid"]) == src_uid:
			sim.log_line("「%s」：目标须为其他友方单位，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		sim._bounce_to_hand(t)
		sim.pending_target = {"side": s, "kind": "bounce_enemy_partner",
			"src_uid": src_uid, "cid": src_cid,
			"spell": bool(extra.get("spell", false))}
		sim.log_line("  再选择一名敌方单位返回其手牌", "sys")
	elif kind == "bounce_enemy_partner":
		# 第二段：弹回所选敌方单位
		if int(t["side"]) == s:
			sim.log_line("「%s」：第二目标须为敌方单位，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		sim._bounce_to_hand(t)
	# ---------- VEN（化神争锋）补充目标结算 ----------
	elif kind == "set_base":
		# 龙化：指定一名单位，其本回合基础战力变为 N
		var want := int(extra.get("n", 5))
		t["buff_s"] = int(t.get("buff_s", 0)) + (want - int(sim._base_card_might(t)))
		sim.log_line("%s「%s」：指定「%s」本回合基础战力变为 %d（现 %d）" % [
			sim.side_name(s), sim.card_name(src_cid), sim.card_name(String(t["cid"])), want,
			sim._eff_might(t)], "good")
	elif kind == "destroy_below_ally":
		# 公开处刑：先指定友方单位，再摧毁战力低于它的敌方单位
		if int(t["side"]) != s:
			sim.log_line("「%s」须先指定一名友方单位，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		var ref_m = sim._eff_might(t)
		sim.pending_target = {"side": s, "kind": "destroy_unit", "src_uid": src_uid,
			"cid": src_cid, "spell": true, "scope": "enemy", "max_might": ref_m - 1}
		sim.log_line("  「%s」战力 %d → 选择一名战力低于 %d 的敌方单位摧毁" % [
			sim.card_name(String(t["cid"])), ref_m, ref_m], "sys")
	elif kind == "move_enemy_own_bf":
		# 奥义！影缚：把敌方单位移动到一处你有单位的战场；恰好两名友方 → 两者 [S]+1
		if int(t["side"]) == s or sim.bf_of(int(t["col"]), int(t["row"])) == -1:
			sim.log_line("「%s」的目标须为敌方战场单位，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		if not sim.shield_gate(s, t):
			sim.changed.emit()
			return true
		var dest_b := -1
		var dest_c := -1
		var best_score := -1
		for b in range(2):
			var own_here := 0
			for ou in sim.units:
				if int(ou["side"]) == s and sim.bf_of(int(ou["col"]), int(ou["row"])) == b:
					own_here += 1
			if own_here <= 0:
				continue
			var cols2: Array = [0, 1, 2] if b == 0 else [4, 5, 6]
			var free_c := -1
			for cc2 in cols2:
				if sim.units_at(cc2, sim.BF_ROW).is_empty():
					free_c = cc2
					break
			if free_c < 0:
				continue
			var score2 := own_here * 10 + (5 if own_here == 2 else 0)
			if score2 > best_score:
				best_score = score2
				dest_b = b
				dest_c = free_c
		if dest_b < 0:
			sim.log_line("「%s」：你有单位的战场没有空位 → 无法移动" % sim.card_name(src_cid), "sys")
		else:
			sim._effect_move_at(t, dest_c, sim.BF_ROW)
			sim.log_line("%s「%s」：将%s「%s」移动到战场 %s" % [
				sim.side_name(s), sim.card_name(src_cid), sim.side_name(int(t["side"])),
				sim.card_name(String(t["cid"])), sim.bf_label(dest_b)], "good")
			var mine_here: Array = []
			for ou in sim.units:
				if int(ou["side"]) == s and sim.bf_of(int(ou["col"]), int(ou["row"])) == dest_b:
					mine_here.append(ou)
			if mine_here.size() == 2:
				for ou in mine_here:
					ou["buff_s"] = int(ou.get("buff_s", 0)) + 1
				sim.log_line("  该处你恰好有两名单位 → 它们本回合 [S]+1" % [], "good")
	elif kind == "prevent_damage":
		# 忍法！气合盾：护盾累计（本回合内有效）
		var pn := int(extra.get("n", 7))
		t["prevent_d"] = int(t.get("prevent_d", 0)) + pn
		sim.log_line("%s「%s」：指定「%s」抵挡接下来受到的 %d 点伤害（护盾累计 %d）" % [
			sim.side_name(s), sim.card_name(src_cid), sim.card_name(String(t["cid"])), pn,
			int(t["prevent_d"])], "good")
	elif kind == "temp_empower_up":
		# 念化盈虚：强化一名单位，回合结束时解除
		t["empowered"] = int(t.get("empowered", 0)) + 1
		t["temp_empower_up"] = int(t.get("temp_empower_up", 0)) + 1
		sim.log_line("%s「%s」：「%s」被强化（回合结束时解除）" % [
			sim.side_name(s), sim.card_name(src_cid), sim.card_name(String(t["cid"]))], "good")
	elif kind == "temp_empower_down":
		# 念化盈虚：解除一名单位的强化，回合结束时恢复
		if not sim.is_empowered(t):
			sim.log_line("「%s」的目标未强化，跳过" % sim.card_name(src_cid), "sys")
			sim.changed.emit()
			return true
		t["empowered_saved"] = int(t.get("empowered", 0))
		t["empowered"] = 0
		sim.log_line("%s「%s」：「%s」的强化被解除（回合结束时恢复）" % [
			sim.side_name(s), sim.card_name(src_cid), sim.card_name(String(t["cid"]))], "sys")
	# 「然后进行[洞察]」类结算：目标结算完成后开预知（月蚀）
	if bool(extra.get("then_predict", false)) and sim.pending_target.is_empty():
		sim.predict(s, int(extra.get("then_predict_n", 1)), src_cid)
	sim.recompute_control()
	sim.changed.emit()
	return true
