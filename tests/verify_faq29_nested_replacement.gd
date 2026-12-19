extends "res://tests/EffectTestBase.gd"
## FAQ 29 最后一个已知边界（2026-12-10）：双方同时有替死/替换，且第二段
## 战斗伤害再次触发替换的嵌套场景。
##
## 背景：第一段伤害后若替换待决，showdown 会保存 combat ctx 并暂停；替换收口
## 后再 `_finish_showdown` 结算第二段。此前只暂停一次，第二段触发的替换要么在
## 战斗收尾后才执行（战斗上下文已清空，替死随从伤害扣不掉），要么让已结算的
## 第一段伤害无法回滚。
##
## 现在：
##   · 第二段伤害结算后若出现新的替换待决，会再暂停一层；收口后跳过伤害直接
##     进入战斗结果/清理，不重复应用伤害。
##   · 第二段伤害触发的替死只允许选择「不在本场战斗 / 本场贡献为 0」的友方；
##     否则需要回滚第一段已分配伤害 → 规则边界：本段不发动替死，铁男正常摧毁。
##   · 其他替换（战术撤退 / 中娅 / 腕豪 / 索拉卡 / 鲜血祭坛）在暂停期间仍按
##     372/373.2 结算；同批「已用替换」集合跨第二段的多层链继续共享。
##
## godot --headless --path ./.claude/worktrees/faq29_nested \
##   --script res://tests/verify_faq29_nested_replacement.gd

const SIM := preload("res://scripts/BattleSim.gd")


func add_unit(sim: Variant, cid: String, side: int, loc: String, might: int) -> Dictionary:
	var c: Dictionary = (sim.cards.get(cid, {}) as Dictionary).duplicate(true)
	c["might"] = might
	var u: Dictionary = {"uid": sim.uid_seq, "cid": cid, "side": side,
		"col": 3, "row": 3, "exhausted": false, "damage": 0, "buff_s": 0,
		"move_count": 0, "immune": false, "card": c, "empowered": 0}
	sim.uid_seq += 1
	sim.units.append(u)
	sim.place_unit(u, loc)
	return u


func mk(seed_v: int) -> Variant:
	var s: Variant = et_mk("hotseat")
	s.ui_reactions = true
	s.ai_both_sides = false
	s.phase = "MAIN"
	s.side = 1
	s.winner = -1
	s.units.clear()
	s.pending_target = {}
	s.pending_morde_choice = []
	s.pending_replacement_chain = []
	s.ps[0]["hand"] = []
	s.ps[1]["hand"] = []
	return s


func _find_opt(opts: Array, needle: String) -> int:
	for i in range(opts.size()):
		if String(opts[i]).find(needle) >= 0:
			return i
	return -1


func _has_opt(opts: Array, needle: String) -> bool:
	return _find_opt(opts, needle) >= 0


## 驱动整场战斗：替换链按 choose_seq 依次选择；铁男选目标窗按 victim_uids 依次选择。
func play_out(sim: Variant, choose_seq: Array, victim_uids: Array) -> Dictionary:
	var seen := {"chain": 0, "morde_confirm": 0, "morde_pick": 0,
		"options_by_src": {}, "confirm_sides": [], "pick_victims": []}
	var seq_i := 0
	var victim_i := 0
	var guard := 0
	while guard < 120:
		guard += 1
		if not sim.pending_morde_choice.is_empty():
			seen["morde_confirm"] = int(seen["morde_confirm"]) + 1
			var q: Dictionary = sim.pending_morde_choice[0]
			(seen["confirm_sides"] as Array).append(int(q.get("side", -1)))
			sim.pending_choice_apply(int(q.get("side", 0)), 0)
			continue
		if not sim.pending_target.is_empty():
			var kind := String(sim.pending_target.get("kind", ""))
			var ps := int(sim.pending_target.get("side", 0))
			if kind == "replacement_chain":
				seen["chain"] = int(seen["chain"]) + 1
				var opts: Array = sim.pending_target.get("options", [])
				seen["options_by_src"][int(sim.pending_target.get("src_uid", -1))] = \
					opts.duplicate()
				var needle := ""
				if seq_i < choose_seq.size():
					needle = String(choose_seq[seq_i])
					seq_i += 1
				var idx := _find_opt(opts, needle)
				if idx < 0:
					idx = opts.size() - 1
				sim.pending_choice_apply(ps, idx)
			elif kind == "morde_replace_pick":
				seen["morde_pick"] = int(seen["morde_pick"]) + 1
				var vu := -1
				if victim_i < victim_uids.size():
					vu = int(victim_uids[victim_i])
					victim_i += 1
				(seen["pick_victims"] as Array).append(vu)
				sim.resolve_target(ps, vu)
			else:
				sim.auto_resolve_target(ps)
			continue
		if not sim.pending_counter.is_empty():
			var actor := int(sim.pending_counter.get("actor", -1))
			if actor >= 0:
				sim.decline_counter(actor)
			else:
				sim.pending_counter = {}
			continue
		if not sim.pending_damage.is_empty():
			sim._auto_resolve_pending()
			continue
		break
	return seen


func _log_has(sim: Variant, needle: String) -> bool:
	for ln in sim.lines:
		if String((ln as Dictionary).get("m", "")).find(needle) >= 0:
			return true
	return false


func _assert_clean(sim: Variant, tag: String) -> void:
	check(sim.pending_replacement_chain.is_empty(), "%s：替换链应全部收口" % tag)
	check(sim.pending_morde_choice.is_empty(), "%s：铁男替死待决应全部收口" % tag)
	check(sim.pending_target.is_empty(), "%s：不应残留待决窗口" % tag)
	check(sim._combat_resume.is_empty(), "%s：showdown 应续跑完成" % tag)
	check(not bool(sim._combat_active), "%s：应退出战斗上下文" % tag)
	check(not bool(sim._combat_second_pass), "%s：第二段标记应已清除" % tag)


func run() -> void:
	# ---------- 1. 双方铁男：第二段替死只能选本场有贡献的友方 → 禁止本段替死 ----------
	# 守方 M0 5 + B0 10 + F0 1，攻方 M1 5 + S1 4。
	# 第一段守方铁男死 → 替死 F0（贡献 1）后守方第二段只打 5。
	# 第二段攻方 M1 死，但唯一替死目标是同场贡献 4 的 S1：需要回滚第一段 →
	# 规则边界，M1 本段不发动替死，正常摧毁。
	var s1: Variant = mk(20261210)
	var m0 := add_unit(s1, "rad-020-167", 0, "bf0", 5)
	var b0 := add_unit(s1, "ogn-001-298", 0, "bf0", 10)
	var f0 := add_unit(s1, "ogn-010-298", 0, "bf0", 1)
	s1.recompute_control()
	var m1 := add_unit(s1, "rad-020-167", 1, "bf0", 5)
	var a1s := add_unit(s1, "ogn-010-298", 1, "bf0", 4)
	s1._finish_attack_entry(0, 1, 0, true)
	var seen1: Dictionary = play_out(s1, [], [int(f0["uid"])])
	check(int(seen1["morde_confirm"]) == 1,
		"嵌套边界：只应发动第一段守方替死（实际确认 %d 次）" % int(seen1["morde_confirm"]))
	check(int(seen1["morde_pick"]) == 1,
		"嵌套边界：第二段替死不应进入选目标（实际 %d 次）" % int(seen1["morde_pick"]))
	check(_log_has(s1, "规则边界：第二段战斗伤害触发的替死"),
		"应记录第二段替死被规则边界拦截")
	check(s1.unit_by_id(int(m1["uid"])).is_empty(),
		"第二段铁男 M1 应被正常摧毁（不发动需要回滚的替死）")
	check(int(m1.get("morde_replace_turn", -1)) != s1.turn,
		"第二段未发动替死，不应写入本回合已用记录")
	check(s1.unit_by_id(int(a1s["uid"])).is_empty(), "第二段攻方随从 S1 也应被摧毁")
	check(not s1.unit_by_id(int(m0["uid"])).is_empty()
		and String(m0.get("loc", "")) == "base" and bool(m0.get("exhausted", false)),
		"第一段守方铁男应被替死召回基地并休眠")
	check(s1.unit_by_id(int(f0["uid"])).is_empty(), "守方替死随从 F0 应被摧毁")
	check(not s1.unit_by_id(int(b0["uid"])).is_empty(),
		"守方 B0 10[S] 应存活并继续据守")
	check(int(s1.control[0]) == 0, "守方应继续控制战场（实际 %d）" % int(s1.control[0]))
	check(int(s1.ps[0]["score"]) == 0 and int(s1.ps[1]["score"]) == 0,
		"战斗未易主，双方都不应计征服分")
	_assert_clean(s1, "场景1")

	# ---------- 2. 双方铁男：第二段替死目标在基地 → 第二层暂停并允许替死 ----------
	# 守方 M0 5 + F0 1 + B0 20，攻方 M1 5 + S1 1，攻方基地另有 F1。
	# 第一段守方铁男替死 F0；第二段攻方 M1 死，但可牺牲基地 F1（不贡献本场伤害）。
	# 应再次暂停，确认后跳过伤害继续收尾；第一段伤害不得重复应用。
	var s2: Variant = mk(20261211)
	var m2 := add_unit(s2, "rad-020-167", 0, "bf0", 5)
	var f2 := add_unit(s2, "ogn-010-298", 0, "bf0", 1)
	var b2 := add_unit(s2, "ogn-001-298", 0, "bf0", 20)
	s2.recompute_control()
	var m3 := add_unit(s2, "rad-020-167", 1, "bf0", 5)
	var s2a := add_unit(s2, "ogn-010-298", 1, "bf0", 1)
	var f3 := add_unit(s2, "ogn-010-298", 1, "base", 2)
	s2._finish_attack_entry(0, 1, 0, true)
	var seen2: Dictionary = play_out(s2, [], [int(f2["uid"]), int(f3["uid"])])
	check(int(seen2["morde_confirm"]) == 2,
		"双方铁男应各确认一次替死（实际 %d）" % int(seen2["morde_confirm"]))
	check(int(seen2["morde_pick"]) == 2,
		"双方铁男应各进入一次选目标（实际 %d）" % int(seen2["morde_pick"]))
	check((seen2["pick_victims"] as Array) == [int(f2["uid"]), int(f3["uid"])],
		"第二次替死应选基地 F1（实际 %s）" % str(seen2["pick_victims"]))
	check(not s2.unit_by_id(int(m3["uid"])).is_empty()
		and String(m3.get("loc", "")) == "base" and bool(m3.get("exhausted", false)),
		"第二段攻方铁男应被替死召回基地并休眠")
	check(s2.unit_by_id(int(f3["uid"])).is_empty(), "攻方基地替死目标 F1 应被摧毁")
	check(not s2.unit_by_id(int(b2["uid"])).is_empty(),
		"守方 B0 20[S] 应存活（第一段伤害只结算一次）")
	check(int(s2.control[0]) == 0, "守方应继续控制战场")
	check(int(s2.ps[0]["score"]) == 0 and int(s2.ps[1]["score"]) == 0,
		"战斗未易主，双方都不应计征服分")
	check(not _log_has(s2, "规则边界：第二段战斗伤害触发的替死"),
		"基地替死不改变本场伤害，不应触发规则边界")
	_assert_clean(s2, "场景2")

	# ---------- 3. 第一段铁男 + 第二段替换链：第二层暂停、伤害不重复应用 ----------
	# 守方 M0 5 + F0 1；攻方 U 2（战术撤退 + 中娅）+ A 4。
	# 第一段守方铁男替死 F0 后第二段只打 5：U 先死并挂替换链（撤退/中娅）。
	# 第二层暂停后选战术撤退；A 只应承受一次 3 点伤害并存活，攻方拿下战场。
	var s3: Variant = mk(20261212)
	var m4 := add_unit(s3, "rad-020-167", 0, "bf0", 5)
	var f4 := add_unit(s3, "ogn-010-298", 0, "bf0", 1)
	s3.recompute_control()
	var u3 := add_unit(s3, "ogn-010-298", 1, "bf0", 2)
	u3["save_next_death"] = true
	var a3 := add_unit(s3, "ogn-001-298", 1, "bf0", 4)
	et_add_gear(s3, "ogn-077-298", 1)
	s3._finish_attack_entry(0, 1, 0, true)
	var seen3: Dictionary = play_out(s3, ["战术撤退"], [int(f4["uid"])])
	check(int(seen3["chain"]) == 1,
		"第二段伤害应再挂一层替换链（实际 %d）" % int(seen3["chain"]))
	var opts3: Array = seen3["options_by_src"].get(int(u3["uid"]), [])
	check(_has_opt(opts3, "战术撤退") and _has_opt(opts3, "中娅沙漏"),
		"第二段链条应同时列出战术撤退与中娅")
	check(not s3.unit_by_id(int(u3["uid"])).is_empty()
		and String(u3.get("loc", "")) == "base" and bool(u3.get("exhausted", false)),
		"第二段被替换的单位应召回基地并休眠")
	check(not bool(u3.get("save_next_death", false)), "战术撤退保护应被消耗")
	check(not s3.unit_by_id(int(a3["uid"])).is_empty(),
		"第二段伤害只能应用一次：A 4[S] 承 3 伤应存活")
	check(int((s3.last_combat_damage as Dictionary).get(int(a3["uid"]), -1)) == 3,
		"第二段实际承伤应为 3（实际 %d）"
			% int((s3.last_combat_damage as Dictionary).get(int(a3["uid"]), -1)))
	check(not s3.unit_by_id(int(m4["uid"])).is_empty()
		and String(m4.get("loc", "")) == "base",
		"第一段守方铁男仍应被替死召回基地")
	check(int(s3.control[0]) == 1, "攻方应拿下战场（实际控制 %d）" % int(s3.control[0]))
	check(int(s3.ps[1]["score"]) == 1,
		"攻方拿下原守方战场应计 1 分（实际 %d）" % int(s3.ps[1]["score"]))
	_assert_clean(s3, "场景3")

	# ---------- 4. 373.2：第二段同批两名单位 + 鲜血祭坛，跨层只生效一次 ----------
	# 守方 M0 5 + F0 1 + B0 10；攻方 U1 3 + U2 3（都有战术撤退），战场为鲜血祭坛。
	# 第一段守方铁男替死 F0；第二段 15 伤同时摧毁两名攻方 → 两条替换链共享同批。
	# 第一条选祭坛（支付 [A][A][A]）；第二条不得再列出祭坛，只能战术撤退。
	var s4: Variant = mk(20261213)
	s4.bf_cards[0] = {"id": "unl-206-219", "name": "鲜血祭坛"}
	(s4.ps[1]["rune_field"] as Array).clear()
	for i in range(6):
		(s4.ps[1]["rune_field"] as Array).append({"domain": "chaos", "exhausted": false})
	var m5 := add_unit(s4, "rad-020-167", 0, "bf0", 5)
	var f5 := add_unit(s4, "ogn-010-298", 0, "bf0", 1)
	var b5 := add_unit(s4, "ogn-001-298", 0, "bf0", 10)
	s4.recompute_control()
	var u4 := add_unit(s4, "ogn-010-298", 1, "bf0", 3)
	u4["save_next_death"] = true
	var u5 := add_unit(s4, "ogn-010-298", 1, "bf0", 3)
	u5["save_next_death"] = true
	s4._finish_attack_entry(0, 1, 0, true)
	var seen4: Dictionary = play_out(s4, ["鲜血祭坛", "战术撤退"], [int(f5["uid"])])
	check(int(seen4["chain"]) == 2,
		"第二段同批两名单位应各挂一层替换链（实际 %d）" % int(seen4["chain"]))
	var opts_u4: Array = seen4["options_by_src"].get(int(u4["uid"]), [])
	var opts_u5: Array = seen4["options_by_src"].get(int(u5["uid"]), [])
	var altar_count := 0
	if _has_opt(opts_u4, "鲜血祭坛"):
		altar_count += 1
	if _has_opt(opts_u5, "鲜血祭坛"):
		altar_count += 1
	check(altar_count == 1,
		"同批两条链只能有一条列出鲜血祭坛（373.2，实际 %d）" % altar_count)
	check((s4.ps[1]["rune_field"] as Array).size() == 3,
		"鲜血祭坛应只支付一次 [A][A][A]（实际剩余 %d）"
			% (s4.ps[1]["rune_field"] as Array).size())
	check(not s4.unit_by_id(int(u4["uid"])).is_empty()
		and String(u4.get("loc", "")) == "base"
		and not s4.unit_by_id(int(u5["uid"])).is_empty()
		and String(u5.get("loc", "")) == "base",
		"两名攻方单位都应被各自的替换召回基地")
	check(not s4.unit_by_id(int(b5["uid"])).is_empty(),
		"守方 B0 10[S] 应存活（第一段伤害只结算一次）")
	check(int(s4.control[0]) == 0, "守方应继续控制战场")
	_assert_clean(s4, "场景4")

	finish("verify_faq29_nested_replacement")