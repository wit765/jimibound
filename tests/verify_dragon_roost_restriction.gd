extends "res://tests/EffectTestBase.gd"
## FAQ 45 / 规则 355.17.b：栖息的冥龙「只能将我打出到你本回合征服的战场上」。
##   · 未征服龙栖峰 → 正常打出 / 前来相助 [A][A] / 时空裂隙打回全部无法完成确认；
##   · 已征服他处 → 只能打到那处，不能靠龙栖峰 [A][A] 绕开限制；
##   · 已征服龙栖峰 → 前来相助付 [A][A] 合法；
##   · 支付后非法 → 撤销付款，牌回到原区域（手牌 / 放逐区）；
##   · 搜魔人典狱长在战场上 → 效果打出也受「只能打到基地」限制。
## 运行：bash tools/run_effect_tests.sh verify_dragon_roost_restriction

const DRAGON := "sfd-015-221"     # 栖息的冥龙
const RECRUIT := "sfd-111-221"    # 前来相助
const WARDEN := "ogn-070-298"     # 搜魔人典狱长
const ROOST := "ven-157-166"


func _set_bf(sim: Variant, i: int, cid: String, nm: String) -> void:
	while (sim.bf_cards as Array).size() <= i:
		(sim.bf_cards as Array).append({})
	while (sim.bf_names as Array).size() <= i:
		(sim.bf_names as Array).append("")
	sim.bf_cards[i] = {"id": cid, "name": nm}
	sim.bf_names[i] = nm


func _mk_roost() -> Variant:
	var sim: Variant = et_mk()
	sim.phase = "MAIN"
	sim.side = 0
	sim.winner = -1
	sim.mode = "hotseat"
	sim.ui_reactions = true
	sim.units.clear()
	sim.ps[0]["hand"] = []
	sim.ps[1]["hand"] = []
	sim.ps[0]["rune_field"] = []
	sim.ps[1]["rune_field"] = []
	sim.ps[0]["deck"] = []
	sim.ps[1]["deck"] = []
	sim.ps[0]["trash"] = []
	sim.ps[1]["trash"] = []
	sim.banished[0] = []
	sim.banished[1] = []
	sim.control = [sim.NO_CTRL, sim.NO_CTRL, sim.NO_CTRL]
	sim.conquered_this_turn = [[], []]
	_set_bf(sim, 0, ROOST, "龙栖峰")
	_set_bf(sim, 1, "ogn-276-298", "测试战场")
	return sim


func _give_runes(sim: Variant, n: int) -> void:
	for _i in range(n):
		(sim.ps[0]["rune_field"] as Array).append(
			{"domain": "order", "exhausted": false})


func _units_with(sim: Variant, cid: String) -> Array:
	var out: Array = []
	for u in sim.units:
		if String((u as Dictionary).get("cid", "")) == cid:
			out.append(u)
	return out


func run() -> void:
	# ---------- 1. 未征服龙栖峰：正常打出 / 前来相助 [A][A] 都失败 ----------
	var s1: Variant = _mk_roost()
	s1.ps[0]["hand"] = [DRAGON]
	_give_runes(s1, 5)
	var col0: int = int(s1._first_bf_col(0))
	var ok1: bool = s1.play_card(0, col0, false, s1.BF_ROW)
	check(not ok1, "1a 未征服龙栖峰：不能正常把栖息的冥龙打到龙栖峰")
	check((s1.ps[0]["hand"] as Array).has(DRAGON), "1b 失败后牌仍在手牌")
	check(s1.ready_runes(0) == 5, "1c 失败不支付符文（实际可用 %d）" % s1.ready_runes(0))
	check(_units_with(s1, DRAGON).is_empty(), "1d 失败后不应生成单位")

	var s1b: Variant = _mk_roost()
	s1b.ps[0]["hand"] = [DRAGON]
	_give_runes(s1b, 3)
	var ok1b: bool = s1b._recruit_commit(0, RECRUIT, DRAGON, 0, 3, true)
	check(not ok1b, "1e 未征服龙栖峰：前来相助付 [A][A] 也无法完成确认")
	check((s1b.ps[0]["hand"] as Array).has(DRAGON), "1f 失败后牌仍在手牌")
	check((s1b.ps[0]["rune_field"] as Array).size() == 3,
		"1g 失败后 [A][A] 不应被支付")
	check(_units_with(s1b, DRAGON).is_empty(), "1h 失败后不该进场")

	# ---------- 2. 已征服他处：只能打到那处；龙栖峰 [A][A] 仍非法 ----------
	var s2: Variant = _mk_roost()
	s2.conquered_this_turn[0] = [1]
	s2.control[1] = 0
	s2.ps[0]["hand"] = [DRAGON]
	_give_runes(s2, 3)
	var ok2r: bool = s2._recruit_commit(0, RECRUIT, DRAGON, 0, 3, true)
	check(not ok2r, "2a 已征服他处：付 [A][A] 打到龙栖峰仍无法完成确认")
	check((s2.ps[0]["hand"] as Array).has(DRAGON), "2b 失败后牌仍在手牌")
	var ok2b: bool = s2._recruit_commit(0, RECRUIT, DRAGON, 1, 3, false)
	check(ok2b, "2c 已征服他处：可以打到那处受控战场")
	check(not (s2.ps[0]["hand"] as Array).has(DRAGON), "2d 成功后牌离开手牌")
	var u2 := _units_with(s2, DRAGON)
	check(u2.size() == 1 and s2.bf_of(int((u2[0] as Dictionary)["col"]),
		int((u2[0] as Dictionary)["row"])) == 1, "2e 单位应落在已征服的战场 B")

	# ---------- 3. 已征服龙栖峰：前来相助付 [A][A] → 合法 ----------
	var s3: Variant = _mk_roost()
	s3.conquered_this_turn[0] = [0]
	s3.ps[0]["hand"] = [DRAGON]
	_give_runes(s3, 3)
	var ok3: bool = s3._recruit_commit(0, RECRUIT, DRAGON, 0, 3, true)
	check(ok3, "3a 已征服龙栖峰：付 [A][A] 可以完成确认")
	check(not (s3.ps[0]["hand"] as Array).has(DRAGON), "3b 成功后牌离开手牌")
	var u3 := _units_with(s3, DRAGON)
	check(u3.size() == 1 and s3.bf_of(int((u3[0] as Dictionary)["col"]),
		int((u3[0] as Dictionary)["row"])) == 0, "3c 单位应落在龙栖峰")
	check((s3.ps[0]["rune_field"] as Array).size() == 1,
		"3d 应支付 [A][A]（3 枚中 1 枚横置、2 枚回收，剩 %d）"
		% (s3.ps[0]["rune_field"] as Array).size())

	# ---------- 4. 支付后非法：时空裂隙请求 [A][A] → 撤销，留在放逐区 ----------
	var s4: Variant = _mk_roost()
	(s4.banished[0] as Array).append(DRAGON)
	_give_runes(s4, 2)
	var lands4: Array = s4._banish_replay_lands(0, DRAGON, col0, s4.BF_ROW)
	check(lands4.is_empty(), "4a 未征服龙栖峰：不给冥龙任何合法打回落点")
	var ok4: bool = s4._banish_replay_land(0, DRAGON, col0, s4.BF_ROW, true)
	check(not ok4, "4b 即使请求支付 [A][A]，确认失败 → 不打回")
	check((s4.banished[0] as Array).has(DRAGON), "4c 单位留在放逐区")
	check((s4.ps[0]["rune_field"] as Array).size() == 2,
		"4d [A][A] 不应被支付（剩 %d）" % (s4.ps[0]["rune_field"] as Array).size())
	check(_units_with(s4, DRAGON).is_empty(), "4e 不应生成新单位")

	# 4f. 已征服龙栖峰后，同一张牌可以按原位置打回。
	var s4b: Variant = _mk_roost()
	s4b.conquered_this_turn[0] = [0]
	s4b.control[0] = 0
	(s4b.banished[0] as Array).append(DRAGON)
	var lands4b: Array = s4b._banish_replay_lands(0, DRAGON, col0, s4b.BF_ROW)
	check(not lands4b.is_empty(), "4f 已征服龙栖峰：原位置成为合法打回落点")

	# ---------- 5. 搜魔人典狱长：效果打出也受「只能打到基地」限制 ----------
	var s5: Variant = _mk_roost()
	s5.conquered_this_turn[0] = [1]
	s5.control[1] = 0
	var w5 := et_add_unit(s5, WARDEN, 1, col0, s5.BF_ROW)
	s5.ps[0]["hand"] = [DRAGON]
	_give_runes(s5, 3)
	check(bool(s5.eff_of(WARDEN).get("opp_units_only_base", false)),
		"5pre-a 搜魔人典狱长效果表应含 opp_units_only_base")
	check(s5.bf_of(int(w5["col"]), int(w5["row"])) == 0,
		"5pre-b 搜魔人典狱长应位于战场 A")
	var ok5: bool = s5._recruit_commit(0, RECRUIT, DRAGON, 1, 3, false)
	check(not ok5, "5a 搜魔人典狱长在战场上：冥龙无法完成确认")
	check((s5.ps[0]["hand"] as Array).has(DRAGON), "5b 失败后牌仍在手牌")
	check(_units_with(s5, DRAGON).is_empty(), "5c 失败后不该进场")

	finish("verify_dragon_roost_restriction")