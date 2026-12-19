extends "res://tests/EffectTestBase.gd"
## 回归：双方 8 分时，翠神征服攀圣长阶并把战场换成草丛。
##
## 官方 FAQ：
##   攀圣长阶使获胜分 +1（8→9），所以 8-8 时谁都没赢。
##   翠神用「草丛」替换攀圣长阶后，攀圣长阶被动立即失效（获胜分回到 8），
##   双方同时达到获胜分；但清理阶段要求「≥获胜分且严格高于对手」，
##   8-8 同分不满足 → 游戏继续。
##   · 首次得分（本回合尚未在其他战场得分）：末分条件不满足 → 该分改为抽 1；
##   · 非首次（本回合已在另一战场得分）：正常得分 9，草丛生效后 9 > 8 → 获胜。
##
## godot --headless --path . --script res://tests/verify_ivern_grass_climb.gd

const STAIRS := "ogn-276-298"    # 攀圣长阶：获胜分 +1
const IVERN := "unl-195-219"     # 传奇：翠神
const OCCUPY := "ogn-012-298"    # 占场单位


func _mk_case() -> Variant:
	var sim: Variant = et_mk()
	sim.legend = {"id": IVERN, "name": "翠神", "description": ""}
	sim.legend_effect = "legend_unl_195_219"
	sim.bf_cards[0] = {"id": STAIRS, "name": "攀圣长阶"}
	sim.bf_names[0] = "攀圣长阶"
	sim.bf_grass[0] = false
	sim.bf_grass_owner[0] = -1
	sim.ps[0]["score"] = 8
	sim.ps[1]["score"] = 8
	sim.winner = -1
	sim.scored = {}
	sim.phase = "MAIN"
	sim.side = 0
	sim.legend_ready[0] = true
	sim.legend_t_used[0] = false
	et_add_unit(sim, OCCUPY, 0, 0, sim.BF_ROW)
	sim.recompute_control()
	return sim


func run() -> void:
	# ---------- 首次得分：末分改为抽 1，草丛换场后 8-8 继续 ----------
	var s1: Variant = _mk_case()
	check(s1.win_score() == 9, "A1 攀圣长阶在场时获胜分为 9（实际 %d）" % s1.win_score())
	var hand1: int = (s1.ps[0]["hand"] as Array).size()
	s1.try_score(0, 0, "conquer")
	check(int(s1.ps[0]["score"]) == 8,
		"A2 首次得分且未在每个战场得分 → 末分改为抽牌，仍为 8（实际 %d）" % int(s1.ps[0]["score"]))
	check((s1.ps[0]["hand"] as Array).size() == hand1 + 1,
		"A2 末分替换应抽 1 张（%d→%d）" % [hand1, (s1.ps[0]["hand"] as Array).size()])
	check(s1.bf_id(0) == "grass", "A3 攀圣长阶已被替换为草丛")
	check(bool(s1.bf_grass[0]), "A3 bf_grass[0] 已标记")
	check(int(s1.bf_grass_owner[0]) == 0, "A3 草丛归翠神方")
	check(s1.win_score() == 8,
		"A4 攀圣长阶被动失效：获胜分回到 8（实际 %d）" % s1.win_score())
	check(s1.winner == -1, "A5 8-8 同分不立即结束（winner=%d）" % s1.winner)

	# ---------- 非首次：本回合已在另一战场得分 → 正常拿到第 9 分并获胜 ----------
	var s2: Variant = _mk_case()
	s2.scored = {"0_1": true}
	check(s2.win_score() == 9, "B1 赛前获胜分为 9")
	s2.try_score(0, 0, "conquer")
	check(int(s2.ps[0]["score"]) == 9,
		"B2 非首次得分 → 正常得 1 分（实际 %d）" % int(s2.ps[0]["score"]))
	check(s2.bf_id(0) == "grass", "B3 攀圣长阶被替换为草丛")
	check(s2.win_score() == 8,
		"B4 草丛生效后攀圣长阶被动失效（获胜分 %d）" % s2.win_score())
	check(s2.winner == 0, "B5 9 分严格高于对手 8 分 → 翠神方获胜（winner=%d）" % s2.winner)

	finish("verify_ivern_grass_climb")