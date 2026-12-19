extends "res://tests/EffectTestBase.gd"
## 验证本轮"不简化"新机制是否真生效（确定性构造场景断言）：
## [急速]付费 / [壁垒]承伤序 / 海寇移回基地 / [预知]看顶回收 / 魔腾查顶打出 /
## 崔斯特展示符文 / 打开放战场 / 隐秘追踪者跟随 / [法盾]付费与拦截 /
## 嚼火者弃置改打出 / [待命]搁置+反应窗 / 控潮者换位 / 破坏者压制 / 狂暴龙怪减费。
## godot --headless --path . --script res://tests/verify_remaining.gd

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
	sim.play_ban = [false, false]
	sim.pending_discard = {}
	sim.pending_target = {}
	sim.pending_peek = {}
	sim.pending_alt_play = {}
	sim.pending_counter = {}
	sim.spell_chain.clear()
	sim.deferred_trigger_items.clear()
	sim.pending_death_triggers.clear()
	# 战斗/对决状态也要清：否则上一用例残留的「战斗待发生」会让 end_turn 拒绝收尾
	#（T14 龙怪减费清零实测）。
	sim.pending_combat_showdown = {}
	sim.pending_battles.clear()
	sim.pending_damage = {}
	sim.pending_attack = {}
	sim._combat_active = false
	sim.ambush = [[], []]
	sim.ambush_turn = [[], []]
	sim.ambush_loc = [[], []]
	sim.ambush_paid = [[], []]
	sim.next_spell_discount = [0, 0]
	sim.duel_active = false
	sim.pass_count = 0
	sim.ps[0]["score"] = 0
	sim.ps[1]["score"] = 0
	# 资源池是 2026-11-23 之后的新状态：不清理的话上一用例留下的法力池会替
	# 下一用例「自动付费」，[C] 支付类断言（T10 嚼火者）就会看不到扣符文。
	sim.mana_pool = [0, 0]
	sim.duel_mana_pool = [0, 0]
	sim.power_pool = [{}, {}]
	sim.coin_power = [0, 0]
	sim.unit_mana = [0, 0]
	sim.spell_mana = [0, 0]
	sim.spell_power = [0, 0]
	sim.recompute_control()


## 触发式技能入链后，人类玩家会拿到「让过」确认窗；测试里自动让过把链推到底。
func pump_chain(sim) -> void:
	var guard := 0
	while (not sim.pending_counter.is_empty() or not sim.spell_chain.is_empty() \
			or not sim.deferred_trigger_items.is_empty()) and guard < 30:
		guard += 1
		if not sim.pending_counter.is_empty():
			sim.decline_counter(int(sim.pending_counter.get("actor", -1)))
		else:
			sim._flush_deferred_triggers()
			if not sim.spell_chain.is_empty():
				sim._resolve_all_chain_now()

func run() -> void:
	var packed: PackedScene = load("res://scenes/Battle.tscn")
	var inst: Control = packed.instantiate()
	root.add_child(inst)
	await process_frame
	inst._skip_mulligan()
	await process_frame
	var sim = inst.sim

	for s in [0, 1]:
		if (sim.ps[s]["deck"] as Array).size() < 4:
			sim.ps[s]["deck"] = sim.deck_template.duplicate()

	# ---------- T1 [急速] 付费：军团后卫额外支付 1 → 活跃进场 ----------
	reset(sim)
	sim.ps[0]["hand"] = ["ogn-010-298"]
	sim.ps[0]["rune_field"] = [{"domain": "fury", "exhausted": false},
		{"domain": "fury", "exhausted": false}, {"domain": "chaos", "exhausted": false},
		{"domain": "chaos", "exhausted": false}]
	var ok1 = sim.play_card(0, 0, true)
	var newu1: Dictionary = {}
	for u in sim.units:
		if String(u["cid"]) == "ogn-010-298":
			newu1 = u
	if not ok1:
		fails.append("T1 急速: play_card 失败")
	elif bool(newu1.get("exhausted", true)):
		fails.append("T1 急速: 付费后单位仍休眠（应活跃进场）")
	elif sim.ready_runes(0) != 1:
		fails.append("T1 急速: 支付后符文 %d 期望 1（2费+1急速=3）" % sim.ready_runes(0))
	else:
		passc += 1

	# ---------- T2 [急速] 不付费：正常休眠 ----------
	reset(sim)
	sim.ps[0]["hand"] = ["ogn-010-298"]
	sim.ps[0]["rune_field"] = [{"domain": "fury", "exhausted": false},
		{"domain": "fury", "exhausted": false}, {"domain": "chaos", "exhausted": false}]
	var ok2 = sim.play_card(0, 0, false)
	var newu2: Dictionary = {}
	for u in sim.units:
		if String(u["cid"]) == "ogn-010-298":
			newu2 = u
	if not ok2 or not bool(newu2.get("exhausted", false)):
		fails.append("T2 急速: 不付费应休眠进场")
	else:
		passc += 1

	# ---------- T3 [壁垒]：承伤优先（先于高战力分配序） ----------
	reset(sim)
	var bu = add_unit(sim, "ogn-191-298", 0, 0, 3, true)      # 疯狂海寇 might4 [壁垒]
	var big = add_unit(sim, "ogn-001-298", 0, 1, 3, true)     # 灼焰飞龙 might5
	sim.assign_damage([bu, big], 5)
	var big_dmg = 0 if sim.unit_by_id(big.uid).is_empty() else int(sim.unit_by_id(big.uid)["damage"])
	if big_dmg != 1:
		fails.append("T3 壁垒: 高战力者承伤 %d 期望 1（海寇应先承 4）" % big_dmg)
	else:
		passc += 1

	# ---------- T4 疯狂海寇 打出：选战场单位移回基地（自动目标=对手） ----------
	reset(sim)
	var victim = add_unit(sim, "ogn-012-298", 1, 0, 3, true)  # 敌方在战场A
	sim.ps[0]["hand"] = ["ogn-191-298"]
	sim.ps[0]["rune_field"] = runes_for(sim, "ogn-191-298")
	var ok4 = sim.play_card(0, 0)
	sim._auto_resolve_pending()
	pump_chain(sim)
	var v4 = sim.unit_by_id(victim.uid)
	if not ok4:
		fails.append("T4 海寇: play_card 失败")
	elif v4.is_empty():
		fails.append("T4 海寇: 目标单位消失（应被移回而非摧毁）")
	elif int(v4["row"]) != int(sim.HOME_ROWS[1]) \
			or bf_of_guard(sim, int(v4["col"]), int(v4["row"])):
		fails.append("T4 海寇: 目标未被移回敌方部署带（现在 %d,%d）" % [int(v4["col"]), int(v4["row"])])
	else:
		passc += 1

	# ---------- T5 [预知]：看顶回收（费≥5 自动回收到底）+ 魔腾查顶打出 ----------
	reset(sim)
	sim.ps[0]["hand"] = ["ogn-171-298"]
	sim.ps[0]["rune_field"] = runes_for(sim, "ogn-171-298")
	sim.ps[0]["deck"] = ["ogn-015-298", "ogn-001-298"]  # 顶部=末尾=灼焰飞龙(5费)
	var ok5 = sim.play_card(0, 0)
	pump_chain(sim)
	if sim.pending_peek.is_empty():
		fails.append("T5 预知: 打出后 pending_peek 未挂起")
	else:
		sim._auto_resolve_pending()
		if not sim.pending_peek.is_empty():
			fails.append("T5 预知: 自动结算后 pending_peek 未清")
		elif String(sim.ps[0]["deck"][0]) != "ogn-001-298":
			fails.append("T5 预知: 5费牌未被回收到底（deck[0]=%s）" % String(sim.ps[0]["deck"][0]))
		else:
			passc += 1
	reset(sim)
	sim.ps[0]["rune_field"] = [{"domain": "fury", "exhausted": false},
		{"domain": "chaos", "exhausted": false}]
	sim.ps[0]["deck"] = ["ogn-015-298", "ogn-194-298"]  # 顶部=魔腾
	sim.pending_peek = {"side": 0, "stage": "forecast_play", "cid": "ogn-194-298"}
	var ok5b = sim.forecast_play(0, 0)
	var mt: Dictionary = {}
	for u in sim.units:
		if String(u["cid"]) == "ogn-194-298":
			mt = u
	if not ok5b or mt.is_empty():
		fails.append("T5b 魔腾: 查顶打出失败")
	elif String(sim.ps[0]["deck"][sim.ps[0]["deck"].size() - 1]) != "ogn-015-298":
		fails.append("T5b 魔腾: 牌库顶未弹出魔腾")
	else:
		passc += 1

	# ---------- T6 崔斯特：进攻展示符文 fury[R]=主目标2伤+其余1伤+回收 ----------
	reset(sim)
	var tf = add_unit(sim, "ogn-200-298", 0, 1, 3, true)      # 崔斯特 战场A
	var emain = add_unit(sim, "ogn-012-298", 1, 0, 3, true)   # 敌 might3
	var eweak = add_unit(sim, "ogn-197-298", 1, 2, 3, true)   # 敌 might1
	sim.ps[0]["rune_deck"] = [{"domain": "fury", "exhausted": false},
		{"domain": "chaos", "exhausted": false}, {"domain": "fury", "exhausted": false}]
	sim._attack_reveal_rune(tf, 0)
	# 官方原文「对此处的一名敌方单位造成2点伤害」→ 需选目标，走自动结算路径
	if not sim.pending_target.is_empty():
		sim.auto_resolve_target(0)
	var e6 = sim.unit_by_id(emain.uid)
	var w6 = sim.unit_by_id(eweak.uid)
	# 顶部（pop_back 端）fury 符文被回收 → 应回到牌堆底（index 0）
	var fury_bottom: bool = (sim.ps[0]["rune_deck"] as Array).size() == 3 \
		and String((sim.ps[0]["rune_deck"] as Array)[0]["domain"]) == "fury"
	var deck_len = (sim.ps[0]["rune_deck"] as Array).size()
	if e6.is_empty() or int(e6["damage"]) != 2:
		fails.append("T6 崔斯特: 主目标伤害=%s 期望 2" % ("消失" if e6.is_empty() else str(int(e6["damage"]))))
	elif not w6.is_empty():
		fails.append("T6 崔斯特: 弱目标(might1)受1伤应被摧毁，仍存活")
	elif deck_len != 3 or not fury_bottom:
		fails.append("T6 崔斯特: 符文未守恒回收（deck=%d）" % deck_len)
	else:
		passc += 1

	# ---------- T7 打开放战场：鬼祟的水手直接打到开放战场A ----------
	reset(sim)
	sim.ps[0]["hand"] = ["ogn-176-298"]
	sim.ps[0]["rune_field"] = runes_for(sim, "ogn-176-298")
	var ok7 = sim.play_card(0, 1)   # col1 = 战场A 列
	pump_chain(sim)
	var u7: Dictionary = {}
	for u in sim.units:
		if String(u["cid"]) == "ogn-176-298":
			u7 = u
	if not ok7:
		fails.append("T7 开放战场: play_card(战场列) 失败")
	elif u7.is_empty() or int(u7["row"]) != 3:
		fails.append("T7 开放战场: 单位未落到战场行")
	elif int(sim.control[0]) != 0:
		fails.append("T7 开放战场: 打出后未获得战场A控制")
	elif int(sim.ps[0]["score"]) != 1:
		fails.append("T7 开放战场: 征服分未+1（score=%d）" % int(sim.ps[0]["score"]))
	else:
		passc += 1
	# T7b 厄运小姐在场 → 普通友方也可打开放战场
	reset(sim)
	add_unit(sim, "ogn-193-298", 0, 0, 5, true)  # 厄运小姐 部署带
	sim.ps[0]["hand"] = ["ogn-015-298"]
	sim.ps[0]["rune_field"] = runes_for(sim, "ogn-015-298")
	var ok7b = sim.play_card(0, 0)  # 普通卡打到战场列
	pump_chain(sim)
	var u7b: Dictionary = {}
	for u in sim.units:
		if String(u["cid"]) == "ogn-015-298":
			u7b = u
	if not ok7b or u7b.is_empty() or int(u7b["row"]) != 3:
		fails.append("T7b 厄运小姐光环: 友方未能打出到开放战场")
	else:
		passc += 1

	# ---------- T8 隐秘追踪者：友方从同格移走 → 跟随 ----------
	reset(sim)
	var fol = add_unit(sim, "ogn-177-298", 0, 0, 6, false)    # 追踪者（基地，未横置）
	var mover = add_unit(sim, "ogn-012-298", 0, 0, 6, false)  # 同位置友方
	var mv8 = sim.move_unit(mover.uid, 1, 3)                  # 基地 → 战场A
	var f8 = sim.unit_by_id(fol.uid)
	if not mv8:
		fails.append("T8 跟随: move_unit 失败")
	elif f8.is_empty() or sim.bf_of(int(f8["col"]), int(f8["row"])) != 0 or not bool(f8["exhausted"]):
		fails.append("T8 跟随: 追踪者未跟随移动（现在 %s,%s exhausted=%s）" % [
			"?" if f8.is_empty() else str(int(f8["col"])),
			"?" if f8.is_empty() else str(int(f8["row"])),
			"?" if f8.is_empty() else str(bool(f8["exhausted"]))])
	else:
		passc += 1

	# ---------- T9 [法盾]：呸呸魄罗被指定为目标 → 对手付 1 穿透 ----------
	reset(sim)
	var shield = add_unit(sim, "ogn-013-298", 1, 0, 3, true)  # 呸呸魄罗 might2
	var weak9 = add_unit(sim, "ogn-197-298", 1, 2, 3, true)   # 敌 might1
	var tf9 = add_unit(sim, "ogn-200-298", 0, 1, 3, true)
	sim.ps[0]["rune_deck"] = [{"domain": "fury", "exhausted": false}]
	sim.ps[0]["rune_field"] = [{"domain": "fury", "exhausted": false},
		{"domain": "fury", "exhausted": false}]
	var ready_b = sim.ready_runes(0)
	var pays_b: int = int(sim.stat_shield_pays)
	sim._attack_reveal_rune(tf9, 0)
	# [R] 主目标须由你指定 → 自动结算时优先选战力最高且付得起法盾穿透的敌方
	if not sim.pending_target.is_empty():
		sim.auto_resolve_target(0)
	var sh9 = sim.unit_by_id(shield.uid)
	var paid: int = int(sim.stat_shield_pays) - pays_b
	var ready_a = sim.ready_runes(0)
	if int(sim.ps[0]["rune_field"][0]["exhausted"]) == 0 and ready_a != ready_b - 1:
		fails.append("T9 法盾: 未支付穿透费（ready %d→%d）" % [ready_b, ready_a])
	elif paid != 1:
		fails.append("T9 法盾: stat_shield_pays=%d 期望 1" % paid)
	elif not sh9.is_empty() and int(sh9["damage"]) < 2:
		fails.append("T9 法盾: 付费后主目标未吃到 2 伤（damage=%d）" % int(sh9["damage"]))
	else:
		passc += 1  # 呸呸 might=2：吃到 2 伤后被摧毁也是正确结算
	# T9b 法力不足 → 法盾单位不可被指定；改选另一名敌方，且溅射 1 伤不走「指定」故仍生效
	reset(sim)
	var shield_b = add_unit(sim, "ogn-013-298", 1, 0, 3, true)
	var weak9b = add_unit(sim, "ogn-197-298", 1, 2, 3, true)
	var tf9b = add_unit(sim, "ogn-200-298", 0, 1, 3, true)
	sim.ps[0]["rune_deck"] = [{"domain": "fury", "exhausted": false}]
	sim.ps[0]["rune_field"] = []
	sim._attack_reveal_rune(tf9b, 0)
	var pays_b2: int = int(sim.stat_shield_pays)
	if not sim.pending_target.is_empty():
		sim.auto_resolve_target(0)
	var sh_b = sim.unit_by_id(shield_b.uid)
	var weak_hit2: bool = sim.unit_by_id(weak9b.uid).is_empty() \
		or int(sim.unit_by_id(weak9b.uid)["damage"]) >= 2
	if sim.stat_shield_pays != pays_b2:
		fails.append("T9b 法盾: 法力不足却支付了穿透费（+%d）" % (sim.stat_shield_pays - pays_b2))
	elif not weak_hit2:
		fails.append("T9b 法盾: 无法付费时应改选其他敌方并造成 2 伤")
	elif sh_b.is_empty() or int(sh_b["damage"]) != 1:
		fails.append("T9b 法盾: 未支付时溅射 1 伤仍应结算（damage=%s）" % (
			"被摧毁" if sh_b.is_empty() else str(int(sh_b["damage"]))))
	else:
		passc += 1

	# ---------- T10 嚼火者：被弃置 → 可支付 [C] 改为打出 ----------
	reset(sim)
	sim.ps[0]["hand"] = ["ogn-006-298"]
	sim.ps[0]["rune_field"] = [{"domain": "fury", "exhausted": false},
		{"domain": "chaos", "exhausted": false}]
	sim._auto_discard(0, 1)
	if sim.pending_alt_play.is_empty():
		fails.append("T10 嚼火者: 弃置后 pending_alt_play 未挂起")
	else:
		sim.auto_alt_play(0)
		var u10: Dictionary = {}
		for u in sim.units:
			if String(u["cid"]) == "ogn-006-298":
				u10 = u
		if u10.is_empty():
			fails.append("T10 嚼火者: 改打出未部署单位")
		elif sim.ready_runes(0) != 1:
			fails.append("T10 嚼火者: [C]未支付（ready=%d 期望 1）" % sim.ready_runes(0))
		else:
			passc += 1

	# ---------- T11 [待命]：搁置 → 对手回合反应窗翻开（提莫 S+3） ----------
	reset(sim)
	sim.ps[0]["hand"] = ["ogn-197-298"]
	sim.ps[0]["rune_field"] = [{"domain": "chaos", "exhausted": false},
		{"domain": "fury", "exhausted": false}]
	# 待命只能布置到「你控制的战场」：先在战场 A 放一名友方单位
	add_unit(sim, "ogn-001-298", 0, 2, 3, false)
	sim.recompute_control()
	var set11 = sim.ambush_set(0, 0)
	if not set11 or (sim.ambush[0] as Array).size() != 1:
		fails.append("T11 待命: ambush_set 失败（ambush=%s）" % str(sim.ambush[0]))
	else:
		sim.side = 1
		sim.pending_counter = {"phase": "closed", "actor": 0, "opts": [],
			"caster": 1, "cid": "ogn-003-298", "energy": 0, "power": 0}
		sim.priority_side = 0
		var can11 = sim.can_ambush_flip(0)
		var flip11 = sim.ambush_flip(0, 0, 0)
		pump_chain(sim)
		var u11: Dictionary = {}
		for u in sim.units:
			if String(u["cid"]) == "ogn-197-298":
				u11 = u
		if not can11 or not flip11:
			fails.append("T11 待命: 反应窗翻开失败")
		elif u11.is_empty() or not bool(u11["exhausted"]):
			fails.append("T11 待命: 反应打出单位应休眠进场")
		elif int(u11.get("buff_s", 0)) != 3:
			fails.append("T11 待命: 提莫打出触发 S+3 未生效（buff_s=%d）" % int(u11.get("buff_s", 0)))
		else:
			passc += 1

	# ---------- T12 控潮者：反应打出触发换位（自动选最高战力友方） ----------
	# 官方勘误：「选择一名在其他位置受你控制的单位」→ 友方在战场 A，控潮者翻开在基地。
	reset(sim)
	var ally12 = add_unit(sim, "ogn-001-298", 0, 2, 3, true)  # 友方 might5 战场A
	sim.ambush[0] = ["ogn-199-298"]
	sim.side = 1
	sim.pending_counter = {"phase": "closed", "actor": 0, "opts": [],
		"caster": 1, "cid": "ogn-003-298", "energy": 0, "power": 0}
	sim.priority_side = 0
	var flip12 = sim.ambush_flip(0, 0, 0)
	pump_chain(sim)
	sim._auto_resolve_pending()
	pump_chain(sim)
	var cc12: Dictionary = {}
	var al12: Dictionary = {}
	for u in sim.units:
		if String(u["cid"]) == "ogn-199-298":
			cc12 = u
		if String(u["cid"]) == "ogn-001-298":
			al12 = u
	if not flip12:
		fails.append("T12 控潮者: 反应打出失败")
	elif cc12.is_empty() or sim.loc_of(cc12) != "bf0":
		fails.append("T12 控潮者: 未换到友方战场位置（loc=%s）" % ("?" if cc12.is_empty() else sim.loc_of(cc12)))
	elif al12.is_empty() or sim.loc_of(al12) != sim.LOC_BASE:
		fails.append("T12 控潮者: 友方未落到控潮者原位置（loc=%s）" % ("?" if al12.is_empty() else sim.loc_of(al12)))
	else:
		passc += 1
	# 补充：同位置的友方不是合法目标（不能原地空换）。
	# 直接构造「控潮者与友方同处战场 A」再跑 on-play，避免 play_card 的落点规则
	# 把单位放进基地导致测试前提不成立。
	reset(sim)
	add_unit(sim, "ogn-001-298", 0, 1, 3, true)   # 友方在战场 A
	var cc12b := add_unit(sim, "ogn-199-298", 0, 2, 3, true)  # 控潮者也在战场 A
	sim.apply_on_play(0, sim.cards["ogn-199-298"], int(cc12b["uid"]))
	pump_chain(sim)
	if not sim.pending_target.is_empty():
		fails.append("T12b 控潮者: 同位置友方不应成为换位目标（pending=%s）" % str(sim.pending_target))

	# ---------- T13 诺克萨斯破坏者：「此处」= 同战场半区，不是全场压制 ----------
	reset(sim)
	add_unit(sim, "ogn-018-298", 1, 1, 5, true)   # 对手破坏者站在战场 A 半区（col 1）
	sim.ambush[0] = ["ogn-197-298"]
	sim.side = 1
	sim.pending_counter = {"phase": "closed", "actor": 0, "opts": [],
		"caster": 1, "cid": "ogn-003-298", "energy": 0, "power": 0}
	sim.priority_side = 0
	if not sim.ambush_blocked_at(0, 1):
		fails.append("T13 破坏者: 同半区（col 1）未被封锁")
	elif sim.ambush_flip(0, 0, 1):
		fails.append("T13 破坏者: 被封锁半区仍能翻开待命")
	elif sim.ambush_blocked_at(0, 5):
		fails.append("T13 破坏者: 异半区（col 5）不应被封锁")
	elif not sim.ambush_flip(0, 0, 5):
		fails.append("T13 破坏者: 异半区应可正常翻开待命")
	else:
		passc += 1

	# ---------- T14 狂暴龙怪：本回合下一个法术费用 -5（end_turn 清零） ----------
	reset(sim)
	sim.ps[0]["hand"] = ["ogn-031-298"]
	sim.ps[0]["rune_field"] = runes_for(sim, "ogn-031-298")
	var ok14 = sim.play_card(0, 0)
	pump_chain(sim)
	if not ok14:
		fails.append("T14 龙怪: play_card 失败")
	elif int(sim.next_spell_discount[0]) != 5:
		fails.append("T14 龙怪: next_spell_discount=%d 期望 5" % int(sim.next_spell_discount[0]))
	else:
		sim.side = 0
		sim.end_turn()
		if int(sim.next_spell_discount[0]) != 0:
			fails.append("T14 龙怪: end_turn 后减费未清零")
		else:
			passc += 1

	print("REMAINING_CHECK pass=%d/%d fails=%d" % [passc, passc + fails.size(), fails.size()])
	if fails.is_empty():
		print("REMAINING PASS")
	else:
		for f in fails:
			print("FAIL " + str(f))
		print("REMAINING FAIL")
	root.remove_child(inst)
	inst.free()
	await process_frame
	quit(0 if fails.is_empty() else 1)


func bf_of_guard(sim, c: int, r: int) -> bool:
	return r == 3 and (c <= 2 or c >= 4)
