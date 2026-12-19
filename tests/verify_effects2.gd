extends "res://tests/EffectTestBase.gd"
## 验证「全部卡牌效果按官方原文落地」的第三批修正（确定性构造场景断言）：
## T1 肆虐狂魂：本回合弃过手牌 → 获 [强攻1]+[游走]（未弃则无）
## T2 危险二人组：只给「一名」单位 +2（不是全体）
## T3 牧灵犬：从废牌堆「挑选」一张回手
## T4 蔚：从废牌堆「回收」（回主牌堆底）+ 自身本回合 S+1
## T5 祖安保镖：可把「敌方」战场单位弹回其手牌
## T6 辟心玄龙：对手展示手牌后由你「指定」一张弃置
## T7 法荣队长：光环只给「其他」友方、且不叠加
## T8 克格莫：[绝念] 对战场上「所有」单位（含友方）各 4 伤
## T9 旅行商人：移动弃牌由玩家挑选，弃完抽 1
## godot --headless --path . --script res://tests/verify_effects2.gd

func runes_for(sim, cid) -> Array:
	var c = sim.cards[cid]
	var e = int(c.get("energy", 0))
	var pw = int(c.get("power", 0))
	var pd = String(c.get("power_domain", ""))
	var arr = []
	for i in range(maxi(e, 1)):
		arr.append({"domain": "fury", "exhausted": false})
	for i in range(pw):
		arr.append({"domain": pd if pd != "" else "chaos", "exhausted": false})
	return arr


func add_unit(sim, cid, side, col, row, ex) -> Dictionary:
	var c = sim.cards[cid]
	var u = {"uid": sim.uid_seq, "cid": cid, "side": side, "col": col, "row": row,
		"exhausted": ex, "damage": 0, "buff_s": 0, "move_count": 0, "immune": false, "card": c}
	sim.uid_seq += 1
	sim.units.append(u)
	return u


func reset(sim) -> void:
	sim.units.clear()
	sim.winner = -1
	sim.side = 0
	sim.phase = "MAIN"
	sim.plays_this_turn = [0, 0]
	sim.play_ban = [false, false]
	sim.pending_discard = {}
	sim.pending_target = {}
	sim.pending_peek = {}
	sim.pending_alt_play = {}
	sim.pending_attack = {}
	sim.pending_counter = {}
	sim.spell_chain.clear()
	sim.deferred_trigger_items.clear()
	sim.pending_death_triggers.clear()
	sim.duel_active = false
	sim.pass_count = 0
	sim.discarded_this_turn = [0, 0]
	sim.ps[0]["score"] = 0
	sim.ps[1]["score"] = 0
	sim.ps[0]["trash"] = []
	sim.ps[1]["trash"] = []
	sim.recompute_control()


## 触发式技能入链后人类会拿到「让过」确认窗；测试里自动让过把链推到底。
## 人类侧战斗会先弹「战斗结算预览」（damage_assign_ui），无头测试要像玩家一样确认。
func pump_chain(sim) -> void:
	var guard := 0
	while guard < 60:
		guard += 1
		if not sim.pending_damage.is_empty():
			sim.confirm_damage_assign(int(sim.pending_damage.get("side", 0)))
		elif not sim.pending_counter.is_empty():
			sim.decline_counter(int(sim.pending_counter.get("actor", -1)))
		else:
			break


func run() -> void:
	var packed: PackedScene = load("res://scenes/Battle.tscn")
	var inst: Control = packed.instantiate()
	root.add_child(inst)
	await process_frame
	inst._skip_mulligan()
	await process_frame
	var sim = inst.sim
	for s in [0, 1]:
		if (sim.ps[s]["deck"] as Array).size() < 6:
			sim.ps[s]["deck"] = sim.deck_template.duplicate()

	# ---------- T1 肆虐狂魂：弃过手牌 → 强攻1 + 游走 ----------
	reset(sim)
	var fr = add_unit(sim, "ogn-019-298", 0, 1, 3, false)    # 肆虐狂魂 战场A（活跃才能查落点）
	var foe1 = add_unit(sim, "ogn-197-298", 1, 2, 3, true)   # 敌 提莫 might1
	sim.discarded_this_turn[0] = 0
	var rc_no = sim.reachable(fr.uid)
	var can_warp_no := false
	for t in rc_no:
		if bool(t.get("warp", false)):
			can_warp_no = true
	sim.recompute_control()
	sim.showdown(0, 0)
	pump_chain(sim)
	var eff_no: int = int(sim.unit_by_id(fr.uid).get("eff_might", 0))
	# 清场重来：本回合弃过 1 张
	reset(sim)
	fr = add_unit(sim, "ogn-019-298", 0, 1, 3, false)
	foe1 = add_unit(sim, "ogn-197-298", 1, 2, 3, true)
	sim.discarded_this_turn[0] = 1
	var rc_yes = sim.reachable(fr.uid)
	var can_warp_yes := false
	for t in rc_yes:
		if bool(t.get("warp", false)):
			can_warp_yes = true
	sim.recompute_control()
	sim.showdown(0, 0)
	pump_chain(sim)
	var alive1 = not sim.unit_by_id(fr.uid).is_empty()
	if can_warp_no:
		fails.append("T1 肆虐狂魂: 未弃牌时不应已有[游走]")
	elif not can_warp_yes:
		fails.append("T1 肆虐狂魂: 弃过手牌后未获得[游走]（跨战场移动不可用）")
	elif not alive1:
		fails.append("T1 肆虐狂魂: 强攻1 未生效（4+1=5 vs 提莫1，应存活）")
	else:
		passc += 1

	# ---------- T2 危险二人组：只给「一名」单位 +2 ----------
	reset(sim)
	sim.ps[0]["hand"] = ["ogn-016-298"]
	sim.ps[0]["rune_field"] = runes_for(sim, "ogn-016-298")
	var ally_a = add_unit(sim, "ogn-036-298", 0, 1, 3, true)   # 友方A
	var ally_b = add_unit(sim, "ogn-036-298", 0, 2, 3, true)   # 友方B
	sim.plays_this_turn[0] = 1                                  # 满足 [鼓舞] 条件
	var ok2 = sim.play_card(0, 1)
	pump_chain(sim)
	if not ok2:
		fails.append("T2 危险二人组: play_card 失败")
	else:
		# 需选目标；先确认挂起了 pending_target
		if sim.pending_target.is_empty():
			fails.append("T2 危险二人组: 未挂起选目标（官方原文是「一名单位」）")
		else:
			sim.resolve_target(0, int(ally_a["uid"]))
			pump_chain(sim)
			var ba: int = int(sim.unit_by_id(ally_a.uid)["buff_s"])
			var bb: int = int(sim.unit_by_id(ally_b.uid)["buff_s"])
			if ba != 2:
				fails.append("T2 危险二人组: 指定目标 buff_s=%d 期望 2" % ba)
			elif bb != 0:
				fails.append("T2 危险二人组: 未指定的友方也被 +%d（应为单体）" % bb)
			else:
				passc += 1

	# ---------- T3 牧灵犬：从废牌堆挑选一张回手 ----------
	reset(sim)
	sim.ps[0]["hand"] = ["ogn-165-298"]
	sim.ps[0]["rune_field"] = runes_for(sim, "ogn-165-298")
	sim.ps[0]["trash"] = ["ogn-197-298", "ogn-001-298"]        # 两张可选
	var hand_b3: int = (sim.ps[0]["hand"] as Array).size()
	var ok3 = sim.play_card(0, 1)
	pump_chain(sim)
	if not ok3 or sim.pending_target.is_empty():
		fails.append("T3 牧灵犬: 未进入废牌堆挑选")
	else:
		# 人工选第 1 个候选（ogn-001-298）
		var picked := String((sim.pending_target["options"] as Array)[1])
		sim.resolve_target_index(0, 1)
		var hand3: Array = sim.ps[0]["hand"]
		var trash3: Array = sim.ps[0]["trash"]
		if not hand3.has(picked):
			fails.append("T3 牧灵犬: 选中的「%s」未回到手牌" % picked)
		elif (trash3 as Array).size() != 1:
			fails.append("T3 牧灵犬: 废牌堆应剩 1 张，实为 %d" % trash3.size())
		elif hand3.size() != hand_b3 - 1 + 1:
			fails.append("T3 牧灵犬: 手牌数异常 %d" % hand3.size())
		else:
			passc += 1

	# ---------- T4 蔚：回收废牌堆一张到底 + 自身本回合 S+1 ----------
	reset(sim)
	sim.ps[0]["hand"] = ["ogn-036-298"]
	sim.ps[0]["rune_field"] = runes_for(sim, "ogn-036-298")
	sim.ps[0]["trash"] = ["ogn-197-298", "ogn-001-298"]
	sim.ps[0]["deck"] = ["ogn-012-298", "ogn-028-298"]
	var ok4 = sim.play_card(0, 1)
	pump_chain(sim)
	if not ok4 or sim.pending_target.is_empty():
		fails.append("T4 蔚: 未进入废牌堆回收选择")
	else:
		var chosen := String((sim.pending_target["options"] as Array)[0])
		sim.resolve_target_index(0, 0)
		var wi: Dictionary = {}
		for u in sim.units:
			if String(u["cid"]) == "ogn-036-298":
				wi = u
		var deck4: Array = sim.ps[0]["deck"]
		if wi.is_empty():
			fails.append("T4 蔚: 单位不在场")
		elif int(wi.get("buff_s", 0)) != 1:
			fails.append("T4 蔚: 回收后本回合 S 未 +1（buff_s=%d）" % int(wi.get("buff_s", 0)))
		elif String(deck4[0]) != chosen:
			fails.append("T4 蔚: 回收未落到牌库底（deck[0]=%s）" % String(deck4[0]))
		elif (sim.ps[0]["trash"] as Array).size() != 1:
			fails.append("T4 蔚: 废牌堆未减少（%d）" % (sim.ps[0]["trash"] as Array).size())
		else:
			passc += 1

	# ---------- T5 祖安保镖：把敌方战场单位弹回其手牌 ----------
	reset(sim)
	sim.ps[0]["hand"] = ["ogn-188-298"]
	sim.ps[0]["rune_field"] = runes_for(sim, "ogn-188-298")
	var enemy5 = add_unit(sim, "ogn-012-298", 1, 0, 3, true)   # 敌方战场单位
	var foe_hand_b: int = (sim.ps[1]["hand"] as Array).size()
	var ok5 = sim.play_card(0, 1)
	pump_chain(sim)
	if not ok5 or sim.pending_target.is_empty():
		fails.append("T5 祖安保镖: 未挂起选目标")
	else:
		sim.resolve_target(0, int(enemy5["uid"]))
		pump_chain(sim)
		var foe_hand_a: int = (sim.ps[1]["hand"] as Array).size()
		if not sim.unit_by_id(enemy5.uid).is_empty():
			fails.append("T5 祖安保镖: 敌方单位仍在场上（未弹回）")
		elif foe_hand_a != foe_hand_b + 1:
			fails.append("T5 祖安保镖: 敌方手牌未 +1（%d→%d）" % [foe_hand_b, foe_hand_a])
		else:
			passc += 1

	# ---------- T6 辟心玄龙：对手展示手牌 → 你指定一张弃置 ----------
	reset(sim)
	sim.ps[0]["hand"] = ["ogn-192-298"]
	sim.ps[0]["rune_field"] = runes_for(sim, "ogn-192-298")
	sim.ps[1]["hand"] = ["ogn-001-298", "ogn-028-298"]
	var ok6 = sim.play_card(0, 1)
	pump_chain(sim)
	if not ok6 or sim.pending_target.is_empty():
		fails.append("T6 辟心玄龙: 未挂起「指定对手手牌」")
	else:
		var want := String((sim.pending_target["options"] as Array)[1])  # ogn-028
		sim.resolve_target_index(0, 1)
		var foe_h: Array = sim.ps[1]["hand"]
		var foe_t: Array = sim.ps[1]["trash"]
		if foe_h.has(want):
			fails.append("T6 辟心玄龙: 指定的「%s」仍在对兽手牌" % want)
		elif not foe_t.has(want):
			fails.append("T6 辟心玄龙: 指定的「%s」未进对手废牌堆" % want)
		elif (foe_h as Array).size() != 1:
			fails.append("T6 辟心玄龙: 对手手牌数应剩 1，实为 %d" % foe_h.size())
		else:
			passc += 1

	# ---------- T7 法荣队长：光环只给其他友方，且不叠加 ----------
	reset(sim)
	var cap = add_unit(sim, "ogn-015-298", 0, 0, 3, true)     # 法荣队长 might5 战场A
	var buddy = add_unit(sim, "ogn-036-298", 0, 1, 3, true)   # 友方 might3
	var baddie = add_unit(sim, "ogn-012-298", 1, 2, 3, true)  # 敌方 might4
	sim.recompute_control()
	sim.showdown(0, 0)
	pump_chain(sim)
	# 攻方总战力 9（队长5 + 蔚3 + 光环1）击溃守方 4；守方 4 点反伤按击杀价值序
	# 落在蔚（战斗中 4[S]）身上，所以只要求队长存活、守军被摧毁。
	var combat_log := ""
	for lg in (sim.lines as Array):
		combat_log += String((lg as Dictionary).get("m", "")) + "\n"
	var cap_alive: bool = not sim.unit_by_id(cap.uid).is_empty()
	var baddie_alive: bool = not sim.unit_by_id(baddie.uid).is_empty()
	if combat_log.find("攻方 你 9 战力") < 0:
		fails.append("T7 法荣队长: 光环应让攻方达到 9 战力")
	elif not cap_alive:
		fails.append("T7 法荣队长: 攻方队长被击败")
	elif baddie_alive:
		fails.append("T7 法荣队长: 守方未被击败（9 战力应击溃 4）")
	else:
		passc += 1

	# ---------- T8 克格莫 [绝念]：对战场上「所有」单位（含友方）4 伤 ----------
	reset(sim)
	var kmg = add_unit(sim, "ogn-190-298", 1, 0, 3, true)     # 克格莫 敌 might1
	var own8 = add_unit(sim, "ogn-036-298", 0, 1, 3, true)    # 友方 might3
	var foe8 = add_unit(sim, "ogn-197-298", 1, 2, 3, true)    # 敌方 might1
	sim.kill_unit(kmg)
	pump_chain(sim)
	var own_alive: bool = not sim.unit_by_id(own8.uid).is_empty()
	if own_alive:
		fails.append("T8 克格莫: 友方(might3)未吃到 4 伤（AOE 应为全场所有单位）")
	else:
		passc += 1

	# ---------- T9 旅行商人：移动弃牌走挑选 + 弃完抽 1 ----------
	reset(sim)
	sim.ps[0]["hand"] = ["ogn-001-298", "ogn-028-298"]
	sim.ps[0]["deck"] = ["ogn-012-298", "ogn-036-298", "ogn-165-298"]
	var tm9 = add_unit(sim, "ogn-185-298", 0, 2, 6, false)
	sim.recompute_control()
	var mv9 = sim.move_unit(tm9.uid, 1, 3)   # 基地 → 战场A（位置制）
	if not mv9:
		fails.append("T9 旅行商人: 移动失败")
	elif sim.pending_discard.is_empty():
		fails.append("T9 旅行商人: 移动后未挂起「挑选弃牌」")
	else:
		var hand_n9: int = (sim.ps[0]["hand"] as Array).size()
		sim.resolve_discard(0, [1])   # 弃第二张
		var hand_a9: int = (sim.ps[0]["hand"] as Array).size()
		if hand_a9 != hand_n9 - 1 + 1:
			fails.append("T9 旅行商人: 弃 1 抽 1 后手牌应不变（%d→%d）" % [hand_n9, hand_a9])
		elif not (sim.ps[0]["trash"] as Array).has("ogn-028-298"):
			fails.append("T9 旅行商人: 你选的牌未进废牌堆")
		else:
			passc += 1

	# ---------- T10 造化弄人：基地单位也可返回其所属手牌 ----------
	reset(sim)
	var a10 = add_unit(sim, "ogn-001-298", 0, 2, 5, true)   # 友方在基地
	var f10 = add_unit(sim, "ogn-012-298", 1, 2, 1, true)   # 敌方在基地
	sim.ps[0]["hand"] = ["unl-128-219"]
	sim.ps[0]["rune_field"] = runes_for(sim, "unl-128-219")
	var ok10 = sim.play_card(0, 0)
	pump_chain(sim)
	if not ok10 or String(sim.pending_target.get("kind", "")) != "bounce_friendly_then_enemy":
		fails.append("T10 造化弄人应挂起选友方（pending=%s）" % str(sim.pending_target))
	else:
		sim.resolve_target(0, int(a10["uid"]))
		if String(sim.pending_target.get("kind", "")) != "bounce_enemy_partner":
			fails.append("T10 第一段后应选敌方（pending=%s）" % str(sim.pending_target))
		else:
			sim.resolve_target(0, int(f10["uid"]))
			pump_chain(sim)
			if not (sim.ps[0]["hand"] as Array).has("ogn-001-298") \
					or not (sim.ps[1]["hand"] as Array).has("ogn-012-298"):
				fails.append("T10 基地单位也应返回各自手牌")
			else:
				passc += 1

	var total := passc + fails.size()
	if fails.is_empty():
		print("EFFECTS2 PASS %d/%d" % [passc, total])
	else:
		for f in fails:
			print("FAIL " + str(f))
		print("EFFECTS2 FAIL %d/%d" % [passc, total])
	root.remove_child(inst)
	inst.free()
	await process_frame
	quit(0 if fails.is_empty() else 1)
