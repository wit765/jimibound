extends "res://tests/EffectTestBase.gd"
## 控潮者（ogn-199-298）换位回归：
##   1) 官方勘误「选择一名在其他位置受你控制的单位」→ 同位置不可选；
##   2) 换位必须交换规则位置（loc），被移动过的单位不能因 loc 残留而「换不到位置」；
##   3) 基地单位在选目标浮层里可被点击（原来点击只会选中单位）；
##   4) AI 自动选目标只挑其他位置的友方。
## godot --headless --path . --script res://tests/verify_tideturner.gd

func runes_for(sim, cid) -> Array:
	var c = sim.cards[cid]
	var e = int(c.get("energy", 0))
	var pw = int(c.get("power", 0))
	var pd = String(c.get("power_domain", ""))
	var arr := []
	for i in range(maxi(e, 1)):
		arr.append({"domain": "fury", "exhausted": false})
	for i in range(pw):
		arr.append({"domain": pd if pd != "" else "chaos", "exhausted": false})
	return arr

func add_unit(sim, cid, side, col, row, ex) -> Dictionary:
	var c = sim.cards[cid]
	var u := {"uid": sim.uid_seq, "cid": cid, "side": side, "col": col, "row": row,
		"exhausted": ex, "damage": 0, "buff_s": 0, "move_count": 0, "immune": false, "card": c}
	sim.uid_seq += 1
	sim.units.append(u)
	return u

func reset(sim) -> void:
	sim.units.clear()
	sim.winner = -1
	sim.side = 0
	sim.phase = "MAIN"
	sim.play_ban = [false, false]
	sim.pending_discard = {}
	sim.pending_target = {}
	sim.pending_peek = {}
	sim.pending_alt_play = {}
	sim.ps[0]["score"] = 0
	sim.ps[1]["score"] = 0
	sim.recompute_control()

## 触发式技能入链后人类会拿到「让过」确认窗；测试里自动让过把链推到底。
func pump_chain(sim) -> void:
	var guard := 0
	while not sim.pending_counter.is_empty() and guard < 8:
		guard += 1
		sim.decline_counter(int(sim.pending_counter.get("actor", -1)))


func unit_of(sim, cid: String) -> Dictionary:
	for u in sim.units:
		if String(u["cid"]) == cid:
			return u
	return {}

func run() -> void:
	var packed: PackedScene = load("res://scenes/Battle.tscn")
	var inst: Control = packed.instantiate()
	root.add_child(inst)
	await process_frame
	inst._skip_mulligan()
	await process_frame
	var sim = inst.sim

	# ---------- 1. 已移动过的友方（显式 loc）也能换位，且 loc 真正交换 ----------
	reset(sim)
	var ally1 := add_unit(sim, "ogn-001-298", 0, 2, 5, true)
	sim.place_unit(ally1, "bf0")   # 移动过 → loc="bf0"
	sim.recompute_control()
	sim.ps[0]["hand"] = ["ogn-199-298"]
	sim.ps[0]["rune_field"] = runes_for(sim, "ogn-199-298")
	if not sim.play_card(0, 2, false, 5):
		fails.append("T1 控潮者打出失败")
	elif String(sim.pending_target.get("kind", "")) != "swap_confirm":
		fails.append("T1 应先问是否使用技能（pending=%s）" % str(sim.pending_target))
	else:
		sim.resolve_target_index(0, 0)   # 使用技能
		if String(sim.pending_target.get("kind", "")) != "swap_preconfirm":
			fails.append("T1 确认后应挂起换位目标（pending=%s）" % str(sim.pending_target))
		sim.resolve_target(0, int(ally1["uid"]))
		pump_chain(sim)
		var src1 := unit_of(sim, "ogn-199-298")
		if sim.loc_of(ally1) != sim.LOC_BASE:
			fails.append("T1 友方应换到控潮者原位置（基地），实际 %s" % sim.loc_of(ally1))
		elif src1.is_empty() or sim.loc_of(src1) != "bf0":
			fails.append("T1 控潮者应换到友方战场位置，实际 %s" % (
				"?" if src1.is_empty() else sim.loc_of(src1)))
		else:
			passc += 1

	# ---------- 2. 同位置的友方不是合法目标（官方「在其他位置」） ----------
	reset(sim)
	add_unit(sim, "ogn-001-298", 0, 1, 3, true)   # 与控潮者同处战场 A
	sim.recompute_control()   # 友方控制战场 A，控潮者才能真正落在这里
	sim.ps[0]["hand"] = ["ogn-199-298"]
	sim.ps[0]["rune_field"] = runes_for(sim, "ogn-199-298")
	sim.play_card(0, 0, false, sim.BF_ROW)
	pump_chain(sim)
	if not sim.pending_target.is_empty():
		fails.append("T2 同位置友方不应成为换位目标（pending=%s）" % str(sim.pending_target))
	else:
		passc += 1

	# ---------- 3. UI：待决换位时点击基地单位应直接结算 ----------
	reset(sim)
	var ally3 := add_unit(sim, "ogn-001-298", 0, 2, 5, true)
	sim.place_unit(ally3, sim.LOC_BASE)   # 显式 loc="base"，旧代码会让它「消失」
	# 需要一名友方占住战场 A，控潮者才打得进战场（否则会回落到基地与 ally 同位置）。
	add_unit(sim, "ogn-003-298", 0, 0, sim.BF_ROW, true)
	sim.recompute_control()
	sim.ps[0]["hand"] = ["ogn-199-298"]
	sim.ps[0]["rune_field"] = runes_for(sim, "ogn-199-298")
	sim.play_card(0, 0, false, sim.BF_ROW)   # 控潮者打进战场 A
	if String(sim.pending_target.get("kind", "")) != "swap_confirm":
		fails.append("T3 应先问是否使用技能")
	elif (sim.resolve_target_index(0, 0)
			and String(sim.pending_target.get("kind", "")) != "swap_preconfirm"):
		fails.append("T3 确认后应挂起换位目标")
	elif not inst._target_ok(ally3):
		fails.append("T3 基地友方应被 UI 标为合法目标")
	else:
		inst._on_base_unit_click(ally3)
		pump_chain(sim)
		var src3 := unit_of(sim, "ogn-199-298")
		if not sim.pending_target.is_empty():
			fails.append("T3 点击基地单位后待决未结算")
		elif sim.loc_of(ally3) != "bf0":
			fails.append("T3 基地友方应换到战场 A，实际 %s" % sim.loc_of(ally3))
		elif src3.is_empty() or sim.loc_of(src3) != sim.LOC_BASE:
			fails.append("T3 控潮者应换到基地，实际 %s" % (
				"?" if src3.is_empty() else sim.loc_of(src3)))
		else:
			passc += 1

	# ---------- 4. AI 自动选目标：只挑其他位置的最强友方 ----------
	reset(sim)
	var near4 := add_unit(sim, "ogn-001-298", 0, 1, 3, true)   # 同战场（不可选）
	var far4 := add_unit(sim, "ogn-003-298", 0, 2, 5, true)    # 基地（可选）
	sim.recompute_control()
	sim.ps[0]["hand"] = ["ogn-199-298"]
	sim.ps[0]["rune_field"] = runes_for(sim, "ogn-199-298")
	sim.play_card(0, 0, false, sim.BF_ROW)
	pump_chain(sim)
	sim._auto_resolve_pending()
	pump_chain(sim)
	var src4 := unit_of(sim, "ogn-199-298")
	if sim.pending_target.is_empty() and (src4.is_empty() or sim.loc_of(src4) == "bf0"):
		# 没有换位发生也允许（同位置被正确排除），但这里基地有合法目标 → 必须换成
		fails.append("T4 应自动与基地友方换位（src_loc=%s）" % (
			"?" if src4.is_empty() else sim.loc_of(src4)))
	elif sim.loc_of(far4) != "bf0" or sim.loc_of(near4) != "bf0":
		fails.append("T4 换位结果错误：far=%s near=%s" % [
			sim.loc_of(far4), sim.loc_of(near4)])
	elif src4.is_empty() or sim.loc_of(src4) != sim.LOC_BASE:
		fails.append("T4 控潮者应落到基地，实际 %s" % (
			"?" if src4.is_empty() else sim.loc_of(src4)))
	else:
		passc += 1

	# ---------- 5. 薇古丝联动：控潮者的回合（控潮先入链 → 薇古丝先结算） ----------
	# 控潮者被晕 + 锁移动后再换位：只有队友被拉到控潮者身边。
	reset(sim)
	add_unit(sim, "unl-150-219", 1, 1, 3, true)   # 对手薇古丝在战场
	var ally5 := add_unit(sim, "ogn-001-298", 0, 1, 3, true)   # 友方在战场 A
	sim.recompute_control()
	sim.ps[0]["hand"] = ["ogn-199-298"]
	sim.ps[0]["rune_field"] = runes_for(sim, "ogn-199-298")
	sim.play_card(0, 2, false, 5)   # 控潮者打到基地
	var src5 := unit_of(sim, "ogn-199-298")
	# 上链前先选换位目标；选完才入链，薇古丝先结算 → 控潮者被锁 → 只拉队友
	if String(sim.pending_target.get("kind", "")) != "swap_confirm":
		fails.append("T5 应先问是否使用技能（pending=%s）" % str(sim.pending_target))
	else:
		sim.resolve_target_index(0, 0)
		sim.resolve_target(0, int(ally5["uid"]))
		pump_chain(sim)
		if src5.is_empty() or not bool(src5.get("stunned", false)) \
				or int(src5.get("move_locked_turn", -1)) != sim.turn:
			fails.append("T5 控潮者应先被薇古丝眩晕并锁移动")
		elif sim.loc_of(src5) != sim.LOC_BASE:
			fails.append("T5 被锁的控潮者不应移动（loc=%s）" % sim.loc_of(src5))
		elif sim.loc_of(ally5) != sim.LOC_BASE:
			fails.append("T5 只应把队友拉到控潮者所在基地（ally=%s）" % sim.loc_of(ally5))
		else:
			passc += 1

	# ---------- 6. 薇古丝联动：薇古丝的回合（薇古丝先入链 → 控潮后发先至） ----------
	# 对手回合从 [待命] 翻开：先换位，换位后才被晕 + 锁移动。
	reset(sim)
	add_unit(sim, "unl-150-219", 1, 4, 3, true)   # 回合玩家（side 1）的薇古丝（战场 B）
	# 战场 A 需要由 side 0 控制，否则 [待命] 牌会按 468.5.c 在控制权确立时被移除。
	add_unit(sim, "ogn-010-298", 0, 0, 3, true)
	var ally6 := add_unit(sim, "ogn-001-298", 0, 2, 5, true)   # 控潮者玩家的友方在基地
	sim.ambush[0] = ["ogn-199-298"]
	sim.ambush_loc[0] = ["bf0"]
	sim.recompute_control()
	sim.side = 1   # 薇古丝的回合
	# 对手回合翻 [待命] 必须先有响应窗（优先行动权在翻牌方）。
	sim.pending_counter = {"phase": "closed", "actor": 0, "opts": [],
		"caster": 1, "cid": "ogn-003-298", "energy": 0, "power": 0}
	sim.priority_side = 0
	var flip6 = sim.ambush_flip(0, 0, 0)
	var src6 := unit_of(sim, "ogn-199-298")
	if not flip6 or src6.is_empty():
		fails.append("T6 待命翻开失败")
	elif String(sim.pending_target.get("kind", "")) != "swap_confirm":
		fails.append("T6 应先问是否使用技能（pending=%s）" % str(sim.pending_target))
	else:
		sim.resolve_target_index(0, 0)
		sim.resolve_target(0, int(ally6["uid"]))
		pump_chain(sim)
		if sim.loc_of(src6) != sim.LOC_BASE:
			fails.append("T6 控潮者应先换到友方基地位置（loc=%s）" % sim.loc_of(src6))
		elif sim.loc_of(ally6) != "bf0":
			fails.append("T6 友方应先换到翻开的战场（loc=%s）" % sim.loc_of(ally6))
		elif not bool(src6.get("stunned", false)) \
				or int(src6.get("move_locked_turn", -1)) != sim.turn:
			fails.append("T6 换位后应补上薇古丝的眩晕 + 锁移动")
		else:
			passc += 1

	if fails.is_empty():
		print("TIDETURNER PASS %d/%d" % [passc, passc])
	else:
		for f in fails:
			print("TIDETURNER FAIL: " + String(f))
		print("TIDETURNER FAIL")
	root.remove_child(inst)
	inst.free()
	quit()