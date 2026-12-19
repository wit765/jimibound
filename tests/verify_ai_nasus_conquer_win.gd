extends "res://tests/EffectTestBase.gd"
## AI 终结判定：6 分时，[已强化] 绿狗头（内瑟斯）征服可拿 2 分 → 8 分获胜。
## godot --headless --path . --script res://tests/verify_ai_nasus_conquer_win.gd

const AI := preload("res://scripts/AIPlanner.gd")
const NASUS := "ven-046-166"


func run() -> void:
	var s: Variant = et_mk("AI")
	s.side = 0
	s.phase = "MAIN"
	s.ps[0]["score"] = 6
	s.ps[1]["score"] = 0
	# 本回合已在战场 B 得过分，满足第 8 分「每个战场都得分」的条件。
	s.scored["0_1"] = true
	s.control = [-1, -1, -1]
	var u: Dictionary = et_add_unit(s, NASUS, 0,
		int(s._first_deploy_col(0)), int(s.DEPLOY[0]))
	s.place_unit(u, "base")
	u["empowered"] = 1
	u["exhausted"] = false
	var mv := {}
	for m in s._ai_move_actions(0, 4):
		var md: Dictionary = m
		if s.bf_of(int(md.get("c", -1)), int(md.get("r", -1))) == 0:
			mv = md
			break
	check(not mv.is_empty(), "应能找到绿狗头走向空战场 A 的移动候选")
	if not mv.is_empty():
		check(AI._move_conquer_points(s, 0, mv) == 2,
			"强化绿狗头征服应值 2 分（实际 %d）" % AI._move_conquer_points(s, 0, mv))
		check(AI._move_wins_now(s, 0, mv, 2), "6 分时该移动应被识别为直接终结")
		var act: Dictionary = AI.plan_action(s, 0)
		check(String(act.get("type", "")) == "move",
			"plan_action 应优先选择终结移动（实际 %s）" % String(act.get("type", "")))
		if String(act.get("type", "")) == "move":
			check(s.bf_of(int(act.get("c", -1)), int(act.get("r", -1))) == 0,
				"终结移动应走向战场 A")

	# 未强化时只值 1 分，6 分不能靠这一移动直接结束。
	var s2: Variant = et_mk("AI")
	s2.side = 0
	s2.phase = "MAIN"
	s2.ps[0]["score"] = 6
	s2.ps[1]["score"] = 0
	s2.scored["0_1"] = true
	s2.control = [-1, -1, -1]
	var u2: Dictionary = et_add_unit(s2, NASUS, 0,
		int(s2._first_deploy_col(0)), int(s2.DEPLOY[0]))
	s2.place_unit(u2, "base")
	u2["empowered"] = 0
	u2["exhausted"] = false
	var mv2 := {}
	for m2 in s2._ai_move_actions(0, 4):
		var md2: Dictionary = m2
		if s2.bf_of(int(md2.get("c", -1)), int(md2.get("r", -1))) == 0:
			mv2 = md2
			break
	if not mv2.is_empty():
		check(AI._move_conquer_points(s2, 0, mv2) == 1,
			"未强化绿狗头征服只值 1 分（实际 %d）" % AI._move_conquer_points(s2, 0, mv2))
		check(not AI._move_wins_now(s2, 0, mv2, 2),
			"6 分时未强化绿狗头不应被识别为终结")

	finish("verify_ai_nasus_conquer_win")