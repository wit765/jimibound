extends "res://tests/EffectTestBase.gd"
## FAQ 29 战斗替换链边界（2026-12-10）：
## 战斗中「莫德凯撒替死 + 其他替换」同时可用时会进入 replacement_chain。
## showdown 原先只为独立 pending_morde_choice 暂停；替换链待决时第二段战斗伤害
## 已经打完，替死随从的战力无从扣除，击杀 / 征服 / 计分都会按错误结果收尾。
##
## 现在替换链（以及链内铁男选目标）也会暂停 showdown，选完替死目标后再续跑
## 第二段伤害。覆盖：
##   1. 选铁男替死 → 替死随从不出战斗伤害，攻方存活并正常征服计分；
##   2. 选其他替换（战术撤退）→ 不误触发铁男替死；
##   3. 同批两名单位 + 鲜血祭坛 → 373.2 同一替换在暂停/续跑后仍只生效一次。
## godot --headless --path . --script res://tests/verify_morde_replacement_chain_combat.gd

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


## 驱动整场战斗：替换链按 choose_seq 依次选择，铁男选目标窗选 victim_uid。
## 返回链层数、铁男选目标次数、每条链的选项（按 src_uid），便于断言。
func play_out(sim: Variant, choose_seq: Array, victim_uid: int) -> Dictionary:
	var seen := {"chain": 0, "morde_confirm": 0, "morde_pick": 0,
		"options_by_src": {}}
	var seq_i := 0
	var guard := 0
	while guard < 100:
		guard += 1
		if not sim.pending_morde_choice.is_empty():
			seen["morde_confirm"] = int(seen["morde_confirm"]) + 1
			sim.pending_choice_apply(int((sim.pending_morde_choice[0] as Dictionary).get("side", 0)), 0)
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
				sim.resolve_target(ps, victim_uid)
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


func run() -> void:
	# ---------- 1. 守方铁男 + 战术撤退同时可用，选铁男替死 ----------
	# 攻方 6 vs 铁男 5 + 随从 1。替死随从（1）不出战斗伤害 → 攻方只承 5 点并
	# 存活，随后拿下原本由守方控制的战场（征服 +1）。
	var s1: Variant = mk(20261210)
	var m1 := add_unit(s1, "rad-020a-167", 0, "bf0", 5)
	m1["save_next_death"] = true
	var f1 := add_unit(s1, "ogn-010-298", 0, "bf0", 1)
	s1.recompute_control()
	var a1 := add_unit(s1, "ogn-001-298", 1, "bf0", 6)
	s1._finish_attack_entry(0, 1, 0, true)
	var seen1: Dictionary = play_out(s1, ["莫德凯撒替死"], int(f1["uid"]))
	check(int(seen1["chain"]) == 1, "战斗里应弹出一次替换链（实际 %d）" % int(seen1["chain"]))
	check(int(seen1["morde_pick"]) == 1, "选中铁男后应进入一次替死选目标")
	check(s1.pending_replacement_chain.is_empty(), "替换链应全部收口")
	check(s1._combat_resume.is_empty(), "替换结算后 showdown 应已续跑完成")
	check(not bool(s1._combat_active), "续跑后应退出战斗上下文")
	check(not s1.unit_by_id(int(a1["uid"])).is_empty(),
		"替死随从的 1 点战斗伤害应被移除 → 攻方 6[S] 存活")
	check(int((s1.last_combat_damage as Dictionary).get(int(a1["uid"]), -1)) == 5,
		"攻方实际承伤应为 5（实际 %d）"
			% int((s1.last_combat_damage as Dictionary).get(int(a1["uid"]), -1)))
	check(s1.unit_by_id(int(f1["uid"])).is_empty(), "替死随从应被摧毁")
	check(not s1.unit_by_id(int(m1["uid"])).is_empty()
		and s1.loc_bf(s1.loc_of(s1.unit_by_id(int(m1["uid"])))) < 0,
		"铁男应被替死召回基地")
	check(not s1.unit_by_id(int(m1["uid"])).is_empty()
		and bool(s1.unit_by_id(int(m1["uid"])).get("exhausted", false)),
		"铁男替死后应休眠")
	check(int(s1.control[0]) == 1, "战斗后应由攻方控制战场（实际 %d）" % int(s1.control[0]))
	check(int(s1.ps[1]["score"]) == 1,
		"攻方拿下原守方战场应计 1 分征服（实际 %d）" % int(s1.ps[1]["score"]))
	check(int(s1.ps[0]["score"]) == 0, "守方不应计征服分")
	check(int(m1.get("morde_replace_turn", -1)) == s1.turn,
		"铁男替死应记录本回合已用（每回合一次）")

	# ---------- 2. 选其他替换（战术撤退）→ 不误触发铁男替死 ----------
	var s2: Variant = mk(20261211)
	var m2 := add_unit(s2, "rad-020a-167", 0, "bf0", 5)
	m2["save_next_death"] = true
	var f2 := add_unit(s2, "ogn-010-298", 0, "bf0", 1)
	s2.recompute_control()
	var a2 := add_unit(s2, "ogn-001-298", 1, "bf0", 6)
	s2._finish_attack_entry(0, 1, 0, true)
	var seen2: Dictionary = play_out(s2, ["战术撤退"], int(f2["uid"]))
	check(int(seen2["morde_confirm"]) == 0 and int(seen2["morde_pick"]) == 0,
		"选中战术撤退不应进入铁男替死确认/选目标")
	check(s2._combat_resume.is_empty() and not bool(s2._combat_active),
		"选中其他替换后 showdown 也应续跑收口")
	check(not bool(m2.get("save_next_death", false)), "战术撤退保护应被消耗")
	check(not s2.unit_by_id(int(m2["uid"])).is_empty()
		and String(m2.get("loc", "")) == "base" and bool(m2.get("exhausted", false)),
		"铁男应被战术撤退召回基地并休眠")
	check(s2.unit_by_id(int(f2["uid"])).is_empty(),
		"随从仍按正常战斗伤害被摧毁（不应被铁男替死误杀或误救）")
	check(int(m2.get("morde_replace_turn", -1)) != s2.turn,
		"未发动替死不应写入铁男本回合已用记录")

	# ---------- 3. 373.2：同批两名单位 + 鲜血祭坛，暂停续跑后祭坛仍只生效一次 ----------
	# 铁男 5 + 友方 3 + 同一座鲜血祭坛，攻方 8 → 同批两名守军都进入替换链。
	# 铁男链里先用祭坛（支付 3 符能）；友方链里不得再列出同一座祭坛。
	var s3: Variant = mk(20261212)
	s3.bf_cards[0] = {"id": "unl-206-219", "name": "鲜血祭坛"}
	(s3.ps[0]["rune_field"] as Array).clear()
	for i in range(6):
		(s3.ps[0]["rune_field"] as Array).append({"domain": "chaos", "exhausted": false})
	var m3 := add_unit(s3, "rad-020a-167", 0, "bf0", 5)
	m3["save_next_death"] = true
	var f3 := add_unit(s3, "ogn-010-298", 0, "bf0", 3)
	f3["save_next_death"] = true
	s3.recompute_control()
	var a3 := add_unit(s3, "ogn-001-298", 1, "bf0", 8)
	s3._finish_attack_entry(0, 1, 0, true)
	var seen3: Dictionary = play_out(s3, ["鲜血祭坛", "战术撤退"], int(f3["uid"]))
	check(int(seen3["chain"]) == 2,
		"同批两名守军应各挂一层替换链（实际 %d）" % int(seen3["chain"]))
	check(int(seen3["morde_pick"]) == 0, "选择祭坛不应触发铁男选目标")
	var opts_m: Array = seen3["options_by_src"].get(int(m3["uid"]), [])
	var opts_f: Array = seen3["options_by_src"].get(int(f3["uid"]), [])
	check(_find_opt(opts_m, "鲜血祭坛") >= 0, "铁男链应可选中祭坛")
	check(_find_opt(opts_m, "莫德凯撒替死") >= 0, "铁男链应可选中替死")
	check(_find_opt(opts_f, "鲜血祭坛") < 0,
		"同批第二层不得再列出已用过的鲜血祭坛（373.2）")
	check(_find_opt(opts_f, "战术撤退") >= 0, "第二层仍应有自己的战术撤退")
	check((s3.ps[0]["rune_field"] as Array).size() == 3,
		"祭坛应只支付一次 [A][A][A]（实际剩余 %d）"
			% (s3.ps[0]["rune_field"] as Array).size())
	check(not s3.unit_by_id(int(m3["uid"])).is_empty()
		and String(m3.get("loc", "")) == "base", "铁男被祭坛召回基地")
	check(not s3.unit_by_id(int(f3["uid"])).is_empty()
		and String(f3.get("loc", "")) == "base", "友方被战术撤退召回基地")
	check(s3._combat_resume.is_empty() and not bool(s3._combat_active),
		"两层替换链结算完应续跑并退出战斗上下文")

	# ---------- 4. 铁男在攻方（先分配守方伤害的 branch）也要暂停并扣伤害 ----------
	# 攻方铁男 5（进攻时 [强攻3] → 8）+ 随从 3 = 11 vs 守方 11。
	# 攻方先承守方 11 点伤害 → 铁男链暂停；替死随从后攻方只打 8 点，守方存活。
	var s4: Variant = mk(20261213)
	var d4 := add_unit(s4, "ogn-001-298", 0, "bf0", 11)
	s4.recompute_control()
	var m4 := add_unit(s4, "rad-020a-167", 1, "bf0", 5)
	m4["save_next_death"] = true
	var f4 := add_unit(s4, "ogn-010-298", 1, "bf0", 3)
	s4._finish_attack_entry(0, 1, 0, true)
	var seen4: Dictionary = play_out(s4, ["莫德凯撒替死"], int(f4["uid"]))
	check(int(seen4["morde_pick"]) == 1, "攻方铁男也应进入替死选目标")
	check(s4._combat_resume.is_empty() and not bool(s4._combat_active),
		"攻方铁男的战斗暂停也应续跑收口")
	check(not s4.unit_by_id(int(d4["uid"])).is_empty(),
		"守方 11[S] 应存活（攻方 11 - 替死随从 3 = 8 点伤害）")
	check(int((s4.last_combat_damage as Dictionary).get(int(d4["uid"]), -1)) == 8,
		"守方实际承伤应为 8（实际 %d）"
			% int((s4.last_combat_damage as Dictionary).get(int(d4["uid"]), -1)))
	check(s4.unit_by_id(int(f4["uid"])).is_empty(), "攻方替死随从应被摧毁")
	check(not s4.unit_by_id(int(m4["uid"])).is_empty()
		and String(m4.get("loc", "")) == "base" and bool(m4.get("exhausted", false)),
		"攻方铁男应被召回基地并休眠")
	check(int(s4.control[0]) == 0, "守方守住战场，控制权不应改变")
	check(int(s4.ps[1]["score"]) == 0, "未拿下战场不应计征服分")

	finish("verify_morde_replacement_chain_combat")