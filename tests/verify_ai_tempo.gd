extends "res://tests/EffectTestBase.gd"
## AI 得分节奏 / 风险评估回归：
##   · 威胁推断：对手剩余费用、弃牌堆里已用掉的解牌、手牌数；
##   · 得分节奏：快赢时守住据守战场，优先拿「新征服」的 1 分；
##   · 进攻风险：明显打不过/可能被反制的进攻不列为候选。
## godot --headless --path . --script res://tests/verify_ai_tempo.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const LP := preload("res://scripts/LlmPilot.gd")


func mk() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle(), 11)
	s.phase = "MAIN"
	s.side = 1
	s.winner = -1
	s.mode = "AI"
	s.units.clear()
	s.ps[0]["hand"] = []
	s.ps[1]["hand"] = []
	s.ps[0]["rune_field"] = []
	s.ps[1]["rune_field"] = []
	s.plays_this_turn = [0, 0]
	s.recompute_control()
	return s

func add_unit(s: Variant, cid: String, side: int, col: int, row: int,
		ex: bool = false) -> Dictionary:
	var u := {"uid": s.uid_seq, "cid": cid, "side": side, "col": col, "row": row,
		"exhausted": ex, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": s.cards[cid], "empowered": 0}
	s.uid_seq += 1
	s.units.append(u)
	return u

func runes(s: Variant, side: int, n: int, ex: bool = false) -> void:
	var arr: Array = []
	for i in range(n):
		arr.append({"domain": "fury", "exhausted": ex})
	s.ps[side]["rune_field"] = arr

func run() -> void:
	# 1) 威胁推断：对手横置（没费用）→ 0 威胁
	var s1 = mk()
	runes(s1, 0, 3, true)
	check(s1._ai_opp_threat(0) == 0.0, "1 对手无剩余费用 → 威胁应为 0")

	# 2) 对手有剩余费用 + 手牌 → 威胁 > 0
	runes(s1, 0, 3, false)
	s1.ps[0]["hand"] = ["ogn-010-298", "ogn-010-298", "ogn-010-298",
		"ogn-010-298", "ogn-010-298"]
	var t_clean: float = s1._ai_opp_threat(0)
	check(t_clean > 0.5, "2 对手有费用/手牌 → 威胁应 > 0（%f）" % t_clean)

	# 3) 弃牌堆里已经用掉大量解牌 → 剩余威胁下降
	s1.ps[0]["trash"] = ["ogn-009-298", "ogn-009-298", "ogn-005-298", "ogn-024-298"]
	var t_used: float = s1._ai_opp_threat(0)
	check(t_used < t_clean, "3 弃牌堆已用掉解牌 → 威胁应下降（%f → %f）" % [
		t_clean, t_used])

	# 4) 得分节奏：只差 1 分时，用基地单位去新征服空战场（而不是把据守单位调走）
	var s4 = mk()
	s4.ps[1]["score"] = 7
	var hold_u = add_unit(s4, "ogn-010-298", 1, 2, 3, false)   # 控制的战场 A
	var base_u = add_unit(s4, "ogn-010-298", 1, 2, 5, false)   # 基地
	s4.recompute_control()
	var a4: Dictionary = s4.plan_action(1)
	var a4_uid := int(a4.get("uid", -1))
	var a4_tb: int = s4.bf_of(int(a4.get("c", -1)), int(a4.get("r", -1)))
	check(String(a4.get("type", "")) == "move" and a4_uid == int(base_u["uid"]) \
		and a4_tb == 1,
		"4 快赢时应派基地单位新征服空战场（action=%s）" % str(a4))

	# 5) 明显打不过的进攻：不列入候选（宁可结束回合）
	var s5 = mk()
	runes(s5, 0, 0)
	add_unit(s5, "ogn-010-298", 1, 2, 5, false)   # 己方 2 战力在基地
	add_unit(s5, "ogn-012-298", 0, 1, 3, false)   # 敌方 4 战力 A
	add_unit(s5, "ogn-012-298", 0, 5, 3, false)   # 敌方 4 战力 B
	s5.recompute_control()
	var a5: Dictionary = s5.plan_action(1)
	check(String(a5.get("type", "")) == "end",
		"5 8 战力打 4 战力的亏本进攻应被排除（%s）" % str(a5))

	# 6) 同等战力但对手留有费用/手牌 → 视为有反制风险，不开团
	var s6 = mk()
	runes(s6, 0, 4, false)
	s6.ps[0]["hand"] = ["ogn-010-298", "ogn-010-298", "ogn-010-298",
		"ogn-010-298", "ogn-010-298"]
	add_unit(s6, "ogn-012-298", 1, 2, 5, false)   # 己方 4 战力
	add_unit(s6, "ogn-012-298", 0, 1, 3, false)   # 敌方 4 战力 A
	add_unit(s6, "ogn-012-298", 0, 5, 3, false)   # 敌方 4 战力 B
	s6.recompute_control()
	var a6: Dictionary = s6.plan_action(1)
	check(String(a6.get("type", "")) == "end",
		"6 对手有费用/手牌时不应打平手团（%s）" % str(a6))

	# 7) 对手没费用时，同样的平手团可以打（风险已排除）
	var s7 = mk()
	runes(s7, 0, 4, true)
	add_unit(s7, "ogn-012-298", 1, 2, 5, false)
	add_unit(s7, "ogn-012-298", 0, 1, 3, false)
	add_unit(s7, "ogn-012-298", 0, 5, 3, false)
	s7.recompute_control()
	var a7: Dictionary = s7.plan_action(1)
	check(String(a7.get("type", "")) == "move",
		"7 对手无费用时应允许平手团（%s）" % str(a7))

	# 8) 战报 2026-11-19 T5：大鸟装靴后活跃（9 战力），玩家 4 战力卡莎守战场 B；
	#    稳赢的进攻还能掐掉对手唯一的据守点，不应被空场征服（A）抢走落点。
	var s8 = mk()
	runes(s8, 0, 0, true)                     # 对手无费用 → 无威胁折扣
	s8.ps[0]["score"] = 5
	s8.ps[1]["score"] = 1
	var bird = add_unit(s8, "ven-044-166", 1, 2, 5, false)   # 星界灵鹭在基地
	bird["eff_might"] = 9                                     # 装轻灵之靴后 9 战力
	add_unit(s8, "ogn-039-298", 0, 4, 3, false)               # 卡莎 4 战力守战场 B
	s8.recompute_control()
	var a8: Dictionary = s8.plan_action(1)
	var a8_tb: int = s8.bf_of(int(a8.get("c", -1)), int(a8.get("r", -1)))
	check(String(a8.get("type", "")) == "move" \
		and int(a8.get("uid", -1)) == int(bird["uid"]) and a8_tb == 1,
		"8 稳赢且能剥夺对手据守的进攻应优先于空场征服（action=%s）" % str(a8))

	# 9) 训练型 / LLM 档位自己挑了空场 A 的移动 → ai_guard_move 应改走 B
	var fake_a := {"type": "move", "uid": int(bird["uid"]), "c": 0, "r": 3}
	var guarded: Dictionary = s8.ai_guard_move(1, fake_a)
	check(s8.bf_of(int(guarded.get("c", -1)), int(guarded.get("r", -1))) == 1,
		"9 非启发式档位选了空场 A → 兜底应改走剥夺据守点的 B（%s）" % str(guarded))

	# 10) 非移动动作原样返回
	var passthru: Dictionary = s8.ai_guard_move(1, {"type": "end"})
	check(String(passthru.get("type", "")) == "end",
		"10 非移动动作不应被兜底改写（%s）" % str(passthru))

	# 11) 动作描述把「剥夺据守点」写出来，模型档位能看见
	var fake_b := {"type": "move", "uid": int(bird["uid"]), "c": 4, "r": 3}
	var desc: String = LP.describe(s8, 1, fake_b)
	check(desc.find("剥夺") >= 0, "11 移动描述应标注剥夺据守点（%s）" % desc)

	# 12) 刀锋舞者（刀妹）卡组专用 AI 同样选 B
	var s12 = mk()
	runes(s12, 0, 0, true)
	s12.ps[0]["score"] = 5
	s12.ps[1]["score"] = 1
	s12.custom_opp_legend = "刀锋舞者"
	var bird12 = add_unit(s12, "ven-044-166", 1, 2, 5, false)
	bird12["eff_might"] = 9
	add_unit(s12, "ogn-039-298", 0, 4, 3, false)
	s12.recompute_control()
	var a12: Dictionary = s12.plan_action(1)
	var a12_tb: int = s12.bf_of(int(a12.get("c", -1)), int(a12.get("r", -1)))
	check(String(a12.get("type", "")) == "move" and a12_tb == 1,
		"12 刀妹专用 AI 也应优先剥夺据守点（action=%s）" % str(a12))

	if fails.is_empty():
		print("AI_TEMPO PASS %d/%d" % [passc, passc])
	else:
		for f in fails:
			print("AI_TEMPO FAIL: " + String(f))
		print("AI_TEMPO FAIL")
	quit()