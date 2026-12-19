extends "res://tests/EffectTestBase.gd"
## 针对性验证两点用户反馈：(1) 可进入敌方战场触发对决；(2) 金克丝打出弃 2。
## godot --headless --path . --script res://tests/verify_combat_effects.gd

## 链/法术对决的「让过」确认窗：测试里自动让过。
func pump_chain(sim) -> void:
	var guard := 0
	while not sim.pending_counter.is_empty() and guard < 8:
		guard += 1
		sim.decline_counter(int(sim.pending_counter.get("actor", -1)))


func run() -> void:
	var packed: PackedScene = load("res://scenes/Battle.tscn")
	var inst: Control = packed.instantiate()
	root.add_child(inst)
	await process_frame
	inst._skip_mulligan()
	await process_frame
	var sim = inst.sim

	# ---------- (1) 进入敌方战场触发对决 ----------
	# 清场，放：你方推进格(1,5) 一枚；敌方战场A(1,3) 一枚
	sim.units.clear()
	var jinx := "ogn-030-298"
	var cd0: Dictionary = sim.cards[sim.deck_template[0]]
	var cd1: Dictionary = sim.cards[sim.deck_template[1]]
	sim.units.append({"uid": 100, "cid": sim.deck_template[0], "side": 0, "col": 1, "row": 4, "exhausted": false, "damage": 0, "card": cd0})
	sim.units.append({"uid": 101, "cid": sim.deck_template[1], "side": 1, "col": 1, "row": 3, "exhausted": false, "damage": 0, "card": cd1})
	sim.recompute_control()
	sim.side = 0
	var reach: Array = sim.reachable(100)
	var sees_bf := false
	var attack_cell := ""
	for t in reach:
		if int(t["r"]) == 3 and bool(t.get("attack", false)):
			sees_bf = true
			attack_cell = "%d_%d" % [int(t["c"]), int(t["r"])]
	if not sees_bf:
		fails.append("你方单位看不到敌方战场格（无法开战）")
	var sd_before: int = sim.stat_showdowns
	var moved: bool = false
	if attack_cell != "":
		# 点敌方战场格开战
		var ac := int(attack_cell.split("_")[0])
		var ar := int(attack_cell.split("_")[1])
		moved = sim.move_unit(100, ac, ar)
	pump_chain(sim)
	if not moved:
		fails.append("move_unit 进入敌方战场失败")
	await process_frame
	if sim.stat_showdowns <= sd_before:
		fails.append("进入敌方战场未触发对决 showdown")
	# 攻击者应落在战场A区域（行3、列0~2）
	var u100: Dictionary = sim.unit_by_id(100)
	if int(u100["row"]) != 3 or int(u100["col"]) > 2:
		fails.append("攻击者未正确落入战场A区域: (%d,%d)" % [int(u100["col"]), int(u100["row"])])

	# ---------- (2) 金克丝打出弃 2 ----------
	# 英雄已改为独立槽位（不进 39 张主牌），这里直接从卡池取来验证技能
	if not sim.cards.has(jinx):
		fails.append("金克丝不在卡池")
	else:
		# 给足符文（3 枚未横置），并把金克丝与其余 3 张塞进手牌
		sim.ps[0]["rune_field"] = [
			{"domain": "fury", "exhausted": false},
			{"domain": "chaos", "exhausted": false},
			{"domain": "fury", "exhausted": false}]
		sim.ps[0]["mana"] = 3
		var others := []
		for c in sim.deck_template:
			if c != jinx:
				others.append(c)
		sim.ps[0]["hand"] = [jinx, others[0], others[1], others[2]]
		sim.side = 0
		sim.phase = "MAIN"
		var hand_before: int = (sim.ps[0]["hand"] as Array).size()
		var ok: bool = sim.play_card(0, 0)  # 0 号位即金克丝
		pump_chain(sim)
		if not ok:
			fails.append("金克丝 play_card 失败（能量/符能不足？）")
		else:
			if sim.pending_discard.is_empty():
				fails.append("金克丝打出后未产生待弃牌 pending_discard")
			elif int(sim.pending_discard.get("count", 0)) != 2:
				fails.append("金克丝待弃数量=%d (期望2)" % int(sim.pending_discard.get("count", 0)))
			else:
				var trash_before: int = (sim.ps[0]["trash"] as Array).size()
				sim.resolve_discard(0, [0, 1])
				var hand_after: int = (sim.ps[0]["hand"] as Array).size()
				var trash_after: int = (sim.ps[0]["trash"] as Array).size()
				if not sim.pending_discard.is_empty():
					fails.append("resolve_discard 后 pending 未清空")
				if hand_after != hand_before - 3:
					fails.append("弃牌后手牌=%d (期望 %d)" % [hand_after, hand_before - 3])
				if trash_after != trash_before + 2:
					fails.append("弃牌入废牌堆=%d (期望+2)" % (trash_after - trash_before))

	print("COMBAT attack_reachable=%s showdowns_now=%d jinx_in_pool=%s pending=%s" % [
		sees_bf, sim.stat_showdowns, sim.cards.has(jinx),
		str(sim.pending_discard)])
	var code := 0
	if fails.is_empty():
		print("COMBAT_EFFECTS PASS")
	else:
		for f in fails:
			print("FAIL " + str(f))
		print("COMBAT_EFFECTS FAIL")
		code = 1
	root.remove_child(inst)
	inst.free()
	await process_frame
	quit(code)
