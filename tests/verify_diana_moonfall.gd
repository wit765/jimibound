extends "res://tests/EffectTestBase.gd"
## 皎月女神策略回归（2026-12-03 战报 T5）：
##   · 月之降临：己方 8 vs 敌方 15，-2×4 后 8 vs 7 → AI 应认为值得打；
##   · 挑选链要选「削减后收益最高」的战场，默认不把敌方拉进来；
##   · 战斗响应窗（[迅捷]）也要能为月之降临交牌；
##   · 彗在手里有月之降临且付得起时，允许冲进「月fall 后能赢」的多敌战场。
## godot --headless --path . --script res://tests/verify_diana_moonfall.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DAI := preload("res://scripts/DeckAI.gd")



func mk() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("ALL"), 20261203)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "AI"
	s.ui_reactions = true
	s.pit_active = false
	s.domain_identity = ["mind", "chaos"]
	s.legend = {"id": "unl-234s-219", "name": "皎月女神", "description": ""}
	s.legend_effect = "legend_unl_234s_219"
	s.legend_name_side = ["皎月女神", "皎月女神"]
	s.units.clear()
	s.ps[0]["hand"] = []
	s.ps[1]["hand"] = []
	s.ps[0]["rune_field"] = []
	s.ps[1]["rune_field"] = []
	s.ps[0]["score"] = 0
	s.ps[1]["score"] = 0
	s.control = [s.NO_CTRL, s.NO_CTRL, s.NO_CTRL]
	return s


func add_unit(sim: Variant, cid: String, side: int, bf: int, might: int = -1) -> Dictionary:
	var u: Dictionary = {
		"uid": sim.uid_seq, "cid": cid, "side": side,
		"col": sim._first_bf_col(bf), "row": sim.BF_ROW,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards[cid], "empowered": 0,
	}
	sim.uid_seq += 1
	sim.units.append(u)
	if might >= 0:
		u["buff_s"] = might - int(sim._eff_might(u))
	return u


func _setup_flip(s: Variant) -> Dictionary:
	# 战报 T5：彗 8 vs 竞技场新人 2 / 均衡门徒 3 / 狩猎犬 3 / 雷恩加尔 6。
	var comet := add_unit(s, "unl-080-219", 0, 0, 8)
	add_unit(s, "ogn-012-298", 1, 0, 2)
	add_unit(s, "ogn-012-298", 1, 0, 3)
	add_unit(s, "ogn-012-298", 1, 0, 3)
	add_unit(s, "ogn-012-298", 1, 0, 6)
	s.recompute_control()
	return comet


func _give_moonfall(s: Variant) -> void:
	s.ps[0]["hand"] = ["unl-198-219"]
	var rf: Array = []
	for i in range(4):
		rf.append({"domain": "chaos", "exhausted": false})
	s.ps[0]["rune_field"] = rf
	s.sync_rune_counters(0)


func run() -> void:
	# 1) 月之降临的战场估值：8 vs 15 → 削到 8 vs 7，应值得打。
	var s1: Variant = mk()
	_setup_flip(s1)
	var v1: float = s1._ai_moon_fall_bf_value(0, 0)
	check(v1 > 0.0, "1a 8 vs 15 月fall 后 8 vs 7 应估为正（实际 %.1f）" % v1)
	check(s1._ai_moon_fall_bf(0) == 0, "1b 应选中收益最高的战场 0")
	check(s1._ai_moon_fall_value(0) > 0.0, "1c 主阶段施放判定应为正")

	# 2) 没有己方单位 / 没有敌方单位 → 不空放。
	var s2: Variant = mk()
	add_unit(s2, "ogn-012-298", 1, 0, 3)
	check(s2._ai_moon_fall_bf_value(0, 0) <= 0.0, "2a 无己方单位不应施放")
	var s3: Variant = mk()
	add_unit(s3, "unl-080-219", 0, 0, 8)
	check(s3._ai_moon_fall_bf_value(0, 0) <= 0.0, "2b 无敌方单位不应施放")

	# 3) 已经大优势 → 不把 3 费浪费在锦上添花。
	var s4: Variant = mk()
	add_unit(s4, "unl-080-219", 0, 0, 10)
	add_unit(s4, "ogn-012-298", 1, 0, 2)
	check(s4._ai_moon_fall_bf_value(0, 0) <= 0.0, "3 已稳赢的战场不应交月fall")

	# 4) 挑选链第 1 步：战场 0 能翻盘、战场 1 打不过 → 选 0。
	var s5: Variant = mk()
	add_unit(s5, "unl-080-219", 0, 0, 8)
	add_unit(s5, "ogn-012-298", 1, 0, 2)
	add_unit(s5, "ogn-012-298", 1, 0, 3)
	add_unit(s5, "ogn-012-298", 1, 0, 3)
	add_unit(s5, "ogn-012-298", 1, 0, 6)
	add_unit(s5, "ogn-012-298", 0, 1, 1)
	add_unit(s5, "ogn-012-298", 1, 1, 8)
	s5.recompute_control()
	s5.pick_chain = {"choices": []}
	s5.pending_target = {"side": 0, "kind": "chain_pick", "pick_kind": "bf"}
	check(s5._ai_moon_fall_chain_pick(0, [0, 1]) == 0,
		"4 挑选链应选能翻盘的战场 0，而不是第一个战场")

	# 5) 第 2 步默认不拉敌方单位。
	var s6: Variant = mk()
	add_unit(s6, "unl-080-219", 0, 0, 8)
	var foe6 := add_unit(s6, "ogn-012-298", 1, 1, 3)
	s6.pick_chain = {"choices": [0]}
	s6.pending_target = {"side": 0, "kind": "chain_pick", "pick_kind": "optional_unit"}
	var pick6: int = s6._ai_moon_fall_chain_pick(0, [-1, int(foe6["uid"])])
	check(pick6 == 0, "5a 拉入普通敌人只会增加对方战力 → 默认跳过（实际 %d）" % pick6)
	# 拉走对手唯一据守点上的单位 → 可以拉。
	var s7: Variant = mk()
	add_unit(s7, "unl-080-219", 0, 0, 8)
	var hold7 := add_unit(s7, "ogn-012-298", 1, 1, 3)
	s7.control[1] = 1
	s7.pick_chain = {"choices": [0]}
	s7.pending_target = {"side": 0, "kind": "chain_pick", "pick_kind": "optional_unit"}
	var pick7: int = s7._ai_moon_fall_chain_pick(0, [-1, int(hold7["uid"])])
	check(pick7 == 1, "5b 拉走对手唯一据守单位应值得（实际 %d）" % pick7)

	# 6) 战斗响应窗：月之降临能翻盘 → 应愿意交。
	var s8: Variant = mk()
	_setup_flip(s8)
	s8.pending_combat_showdown = {"bf": 0, "atk": 0}
	var rv: float = s8._ai_react_value_cid(0, "unl-198-219",
		{"side": 1, "energy": 1})
	check(rv > 0.0, "6 战斗对决中月fall 能翻盘 → [迅捷] 应愿意交（实际 %.1f）" % rv)

	# 7) 主阶段施法：手里有月之降临 + 付得起 → 不应被 pick_chain 分支否决。
	var s9: Variant = mk()
	_setup_flip(s9)
	_give_moonfall(s9)
	var act9: Dictionary = s9._ai_spell_action(0, 0)
	check(not act9.is_empty() and String(act9.get("type", "")) == "spell",
		"7a 月fall 满足条件时应能主动打出（实际 %s）" % str(act9))
	# 7b：老师候选里必须有这张牌，BC/PPO 的数据管线才学得到。
	var listed := false
	for ca in s9.enumerate_actions(0):
		var cd: Dictionary = ca
		if String(cd.get("type", "")) == "spell" and int(cd.get("hi", -1)) == 0:
			listed = true
			break
	check(listed, "7b enumerate_actions 应包含月fall（老师候选）")

	# 8) 彗的走位偏置：8 vs 15 的亏本进攻，有月fall 时应抬成可打的候选。
	var s10: Variant = mk()
	var comet10 := add_unit(s10, "unl-080-219", 0, 0, 8)
	add_unit(s10, "ogn-012-298", 1, 1, 2)
	add_unit(s10, "ogn-012-298", 1, 1, 3)
	add_unit(s10, "ogn-012-298", 1, 1, 3)
	add_unit(s10, "ogn-012-298", 1, 1, 6)
	_give_moonfall(s10)
	var raw := -70.0   # 通用走位对 8 vs 14 的亏本分
	var biased: float = DAI.adjust_move(s10, 0, int(comet10["uid"]), 1, raw)
	check(biased > 0.0, "8 彗 + 月fall 应把亏本进攻抬成候选（%.1f → %.1f）" % [raw, biased])
	# 没有月fall 时不应凭空抬高。
	var s11: Variant = mk()
	var comet11 := add_unit(s11, "unl-080-219", 0, 0, 8)
	add_unit(s11, "ogn-012-298", 1, 1, 2)
	add_unit(s11, "ogn-012-298", 1, 1, 3)
	add_unit(s11, "ogn-012-298", 1, 1, 3)
	add_unit(s11, "ogn-012-298", 1, 1, 6)
	var plain: float = DAI.adjust_move(s11, 0, int(comet11["uid"]), 1, raw)
	check(plain <= 0.0, "9 没有月fall 时不应鼓励 8 vs 14 的亏本进攻（实际 %.1f）" % plain)

	# 10) 薇古丝站上有敌人的战场 → 走位加分。
	var s12: Variant = mk()
	var vex12 := add_unit(s12, "unl-150a-219", 0, 0, 4)
	add_unit(s12, "ogn-012-298", 1, 1, 3)
	var vex_bias: float = DAI.adjust_move(s12, 0, int(vex12["uid"]), 1, 0.0)
	check(vex_bias > 0.0, "10 薇古丝应愿意站到有敌人的战场（实际 %.1f）" % vex_bias)

	# 11) FAQ 21 梅尔 [已强化]：被拉入的目标额外 -1，其他敌人仍 -2。
	var s13: Variant = mk()
	var mel13 := add_unit(s13, "ven-069-166", 0, 0)
	mel13["empowered"] = 1
	var foe13a := add_unit(s13, "ogn-012-298", 1, 0)
	var foe13b := add_unit(s13, "ogn-012-298", 1, 1)
	s13.recompute_control()
	s13.pick_chain = {"owner": 0, "cid": "unl-198-219", "then": "moon_fall",
		"spec": {"n": 2}, "choices": [0, int(foe13b["uid"])]}
	s13._chain_finish(0)
	check(s13.bf_of(int(foe13b["col"]), int(foe13b["row"])) == 0,
		"11a 被选敌方单位应被拉入战场 0")
	check(int(foe13b.get("buff_s", 0)) == -3,
		"11b 梅尔：被目标敌人额外 -1（应 -3，实际 %d）" % int(foe13b.get("buff_s", 0)))
	check(int(foe13a.get("buff_s", 0)) == -2,
		"11c 其他敌人仍 -2（实际 %d）" % int(foe13a.get("buff_s", 0)))

	# 12) 「最多一名」是可跳过的真实选择：选 -1 → 不拉人，该处敌方仍 -2。
	var s14: Variant = mk()
	var mel14 := add_unit(s14, "ven-069-166", 0, 0)
	mel14["empowered"] = 1
	var foe14a := add_unit(s14, "ogn-012-298", 1, 0)
	var foe14b := add_unit(s14, "ogn-012-298", 1, 1)
	s14.recompute_control()
	s14.pick_chain = {"owner": 0, "cid": "unl-198-219", "then": "moon_fall",
		"spec": {"n": 2}, "choices": [0, -1]}
	s14._chain_finish(0)
	check(s14.bf_of(int(foe14b["col"]), int(foe14b["row"])) == 1,
		"12a 选择跳过时不应拉入敌方单位")
	check(int(foe14a.get("buff_s", 0)) == -2,
		"12b 未拉人时该处敌人仍 -2（实际 %d）" % int(foe14a.get("buff_s", 0)))
	check(int(foe14b.get("buff_s", 0)) == 0,
		"12c 未拉入的单位不应被削减（实际 %d）" % int(foe14b.get("buff_s", 0)))

	print("DIANA_MOONFALL pass=%d fail=%d" % [passc, fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit()