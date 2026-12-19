extends "res://tests/EffectTestBase.gd"
## 回归：得分被替换≠征服/据守没发生。
##
## 两种「得分替换」此前都在 try_score 里提前 return：
##   · 章獭（ven-053-166）：前两回合的征服/据守得分改为抽 1；
##   · 规则 473.1.b.1：第 8 分条件不满足时改为抽 1。
## 提前 return 会跳过 _bf_on_conquer / unit 触发循环，卡莎的「当我征服时抽 1」
## 及其他单位的征服/据守触发整段丢失。本测试锁住「先触发、后替换得分」口径。
##   godot --headless --path . --script res://tests/verify_conquer_triggers_replaced.gd

const KAISA := "ogn-039-298"
const OCTOPUS := "ven-053-166"      # 章獭
const JINX := "ven-112-166"         # 劫：征服 → 基地打出一名 0[S]「影分身」
const SANDSKINK := "sfd-027-221"    # 穿沙角兽：据守 → 抽 2


func _mk() -> Variant:
	var sim: Variant = et_mk()
	sim.own_turns = [1, 1]
	sim.turn = 1
	sim.bf_cards = [{}, {}, {}]
	sim.pit_active = false
	sim.ps[0]["score"] = 0
	sim.ps[1]["score"] = 0
	sim.scored = {}
	return sim


func _hand0(sim: Variant) -> int:
	return (sim.ps[0]["hand"] as Array).size()


func _clone_count(sim: Variant) -> int:
	var n := 0
	for u in sim.units:
		if int(u.get("side", -1)) == 0 and bool(u.get("is_token", false)) \
				and String((u.get("card", {}) as Dictionary).get("name", "")) == "影分身":
			n += 1
	return n


func run() -> void:
	# 1) 章獭：前两回合征服得分被替换，但卡莎仍应抽 1（共抽 2）。
	var s1: Variant = _mk()
	et_add_unit(s1, KAISA, 0, 1, s1.BF_ROW)
	et_add_unit(s1, OCTOPUS, 1, 2, s1.BF_ROW)
	var h1 := _hand0(s1)
	s1.try_score(0, 0, "conquer")
	check(_hand0(s1) == h1 + 2,
		"1a 章獭替换得分 + 卡莎征服抽牌应共抽 2（%d→%d）" % [h1, _hand0(s1)])
	check(int(s1.ps[0]["score"]) == 0, "1b 章獭替换后不应得分")
	check(bool(s1.scored.get("0_0", false)), "1c 本回合该战场得分额度仍应标记已用")

	# 2) 章獭 + 据守：穿沙角兽据守抽 2 也要照常触发。
	var s2: Variant = _mk()
	et_add_unit(s2, SANDSKINK, 0, 1, s2.BF_ROW)
	et_add_unit(s2, OCTOPUS, 1, 2, s2.BF_ROW)
	var h2 := _hand0(s2)
	s2.try_score(0, 0, "hold")
	check(_hand0(s2) == h2 + 3,
		"2a 章獭(1) + 穿沙角兽据守抽 2 应共抽 3（%d→%d）" % [h2, _hand0(s2)])
	check(int(s2.ps[0]["score"]) == 0, "2b 章獭替换后据守也不得分")

	# 3) 第 8 分被替换：卡莎抽 1 + 替换抽 1，单位征服触发仍要结算（劫召影分身）。
	var s3: Variant = _mk()
	s3.ps[0]["score"] = s3.win_score() - 1
	et_add_unit(s3, KAISA, 0, 1, s3.BF_ROW)
	et_add_unit(s3, JINX, 0, 2, s3.BF_ROW)
	var h3 := _hand0(s3)
	var clones3 := _clone_count(s3)
	s3.try_score(0, 0, "conquer")
	check(int(s3.ps[0]["score"]) == s3.win_score() - 1,
		"3a 第 8 分不满足条件时应改为抽牌、不得分（score=%d）" % int(s3.ps[0]["score"]))
	check(_hand0(s3) == h3 + 2,
		"3b 卡莎征服抽 1 + 末分替换抽 1 应共抽 2（%d→%d）" % [h3, _hand0(s3)])
	check(_clone_count(s3) == clones3 + 1,
		"3c 劫的征服触发应照常召出影分身（%d→%d）" % [clones3, _clone_count(s3)])

	finish("verify_conquer_triggers_replaced")