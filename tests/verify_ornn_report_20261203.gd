extends "res://tests/EffectTestBase.gd"
## 奥恩 2026-12-03 维护者战报（种子 1796337084390）回归：
##   1) 换备 / 起手：对红橙（炽烈+摧破）优先换入蓝绿箴言，并识别领域限定；
##   2) 精灵提灯 3[S]「精灵」→ 空战场偷分；
##   3) 残暴之力 + 精灵 → 攻击能打穿的守军；
##   4) 末盘不双守：有精灵在场时，永久单位不往另一空路拆人；没精灵时仍可拿分。
## godot --headless --path . --script res://tests/verify_ornn_report_20261203.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const DAI := preload("res://scripts/DeckAI.gd")

const INSIGHT := "ven-061-166"   # 洞察箴言：对摧破（body）敌方 -5
const FOCUS := "ven-040-166"     # 专注箴言：对炽烈（fury）敌方战斗时 +4
const BRUTAL := "sfd-042-221"    # 残暴之力
const ORNN_DECK := "标准 · 山隐之焰"
const RENGAR_DECK := "标准 · 傲之追猎者"



func _record(name_sub: String) -> Dictionary:
	var raw: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string("res://data/seed_decks.json"))
	for r in (raw.get("ALL", []) as Array):
		var d: Dictionary = r
		if String(d.get("name", "")) == name_sub:
			return d
	return {}


## my=AI 侧（s=1），opp=玩家侧（s=0）。
func _mk_pair(my: Dictionary, opp: Dictionary) -> Variant:
	var base: Dictionary = CARDDB.bundle_of("ALL")
	# 真实对局里 bundle 的传奇是玩家侧（side 0）；matchup_of(s=1) 读的就是它。
	var b: Dictionary = DeckStore.legend_bundle(base, String(opp.get("legend", "")))
	var custom := {
		"mode": "AI", "format": "normal",
		"deck": (opp.get("deck", []) as Array).duplicate(),
		"runes": (opp.get("runes", []) as Array).duplicate(true),
		"opp_deck": (my.get("deck", []) as Array).duplicate(),
		"opp_runes": (my.get("runes", []) as Array).duplicate(true),
		"opp_legend": String(my.get("name", "")),
		"opp_legend_id": String(my.get("legend", "")),
		"first_side": 0, "defer_deal": true,
	}
	var sim: Variant = SIM.new(b, 20261203, custom)
	sim.log_enabled = false
	sim.fx_enabled = false
	sim.new_game(true)
	return sim


# ---------- 换备 / 调度 ----------

func test_sideboard() -> void:
	var ornn := _record(ORNN_DECK)
	var rengar := _record(RENGAR_DECK)
	check(not ornn.is_empty() and not rengar.is_empty(), "前置：两套标准卡组存在")
	check((ornn.get("sideboard", []) as Array).count(FOCUS) == 2
		and (ornn.get("sideboard", []) as Array).count(INSIGHT) == 2,
		"前置：奥恩备牌应有专注箴言×2 / 洞察箴言×2")

	var deck: Array = (ornn.get("deck", []) as Array).duplicate()
	var sb: Array = (ornn.get("sideboard", []) as Array).duplicate()

	# 对手是红橙：两个箴言都要识别为领域限定，且换备优先换入。
	var sim: Variant = _mk_pair(ornn, rengar)
	var opp_dom: Dictionary = DAI._opp_domains(sim, 1)
	check(bool(opp_dom.get("fury", false)) and bool(opp_dom.get("body", false)),
		"傲之追猎者领域应为炽烈+摧破（实际 %s）" % [opp_dom])
	check(DAI._enemy_domain_of_card(sim, FOCUS) == "fury",
		"专注箴言应识别为 fury 限定")
	check(DAI._enemy_domain_of_card(sim, INSIGHT) == "body",
		"洞察箴言应识别为 body 限定")
	var plan: Dictionary = DAI.generic_sideboard_plan(sim, 1, deck, sb)
	var ins: Array = plan.get("in", []) as Array
	check(ins.has(FOCUS), "对红橙应换入专注箴言（实际 %s）" % [ins])
	check(ins.has(INSIGHT), "对红橙应换入洞察箴言（实际 %s）" % [ins])
	var focus_n := 0
	var insight_n := 0
	for cid in ins:
		if String(cid) == FOCUS:
			focus_n += 1
		elif String(cid) == INSIGHT:
			insight_n += 1
	check(focus_n == 2, "通用兜底下对红橙应换入 2 张专注箴言（实际 %d）" % focus_n)
	check(insight_n == 2, "通用兜底下对红橙应换入 2 张洞察箴言（实际 %d）" % insight_n)
	check(ins.size() == 4, "通用兜底换备上限应已提到 4（实际 %d）" % ins.size())
	check(ins.size() == (plan.get("out", []) as Array).size(), "换备 in/out 等量")
	for i in range(mini(ins.size(), (plan.get("out", []) as Array).size())):
		var cout := String((plan.get("out", []) as Array)[i])
		check(not [FOCUS, INSIGHT].has(cout), "换出的不能是箴言本身")

	# 实战攻略表：与维护者 2026-12-03 对局的实际换备一致。
	var teacher: Dictionary = DAI.sideboard_plan(sim, 1)
	var t_in: Array = teacher.get("in", []) as Array
	var t_out: Array = teacher.get("out", []) as Array
	check(t_in == [FOCUS, INSIGHT, INSIGHT],
		"对傲之追猎者应上 专注×1 + 洞察×2（实际 %s）" % [t_in])
	check(t_out == ["sfd-045-221", "ven-031-166", "rad-033-167"],
		"应下 极速反制 / 霞阵 / 指令：攻击（实际 %s）" % [t_out])

	var applied: Array = DAI.apply_sideboard(sim, 1, deck, sb)
	check(applied.count(FOCUS) == 1 and applied.count(INSIGHT) == 2,
		"落地后应为 专注×1 + 洞察×2（实际 %d / %d）" % [
			applied.count(FOCUS), applied.count(INSIGHT)])
	check(not applied.has("sfd-045-221") and not applied.has("ven-031-166")
		and not applied.has("rad-033-167"), "极速反制/霞阵/指令：攻击应已换出")
	check(applied.count("ogn-043-298") == 2 and applied.count("ogn-045-298") == 2,
		"魅惑妖术 / 蔑视 应整套保留")
	check(applied.size() == deck.size(), "换备后主牌张数不变")

	# 对手是蓝绿（奥恩镜像）：箴言对不上领域 → 不应换入。
	var sim_m: Variant = _mk_pair(ornn, ornn)
	var plan_m: Dictionary = DAI.generic_sideboard_plan(sim_m, 1, deck, sb)
	var ins_m: Array = plan_m.get("in", []) as Array
	check(not ins_m.has(FOCUS), "对手无炽烈 → 不换入专注箴言")
	check(not ins_m.has(INSIGHT), "对手无摧破 → 不换入洞察箴言")
	check(ins_m.size() >= 1, "镜像局仍应换 1–3 张别的牌")


func test_mulligan_keeps_decrees() -> void:
	var sim: Variant = _mk_sim(0, 0, 1)
	sim.legend_name_side = ["山隐之焰", "傲之追猎者"]
	sim.ps[0]["hand"] = [FOCUS, INSIGHT, "sfd-056-221", "ogn-091-298"]
	var drop: Array = DAI.mulligan_indices(sim, 0)
	check(not drop.has(0), "起手应保留专注箴言")
	check(not drop.has(1), "起手应保留洞察箴言")


# ---------- 走位 ----------

func _mk_sim(score0: int, score1: int, turn: int) -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("ALL"), 20261203)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "AI"
	s.ai_both_sides = true
	s.log_enabled = false
	s.fx_enabled = false
	s.legend = {"id": "sfd-189-221", "name": "山隐之焰", "description": ""}
	s.legend_effect = "山隐之焰"
	s.legend_name_side = ["山隐之焰", "傲之追猎者"]
	s.legend_ready = [true, true]
	s.legend_t_used = [false, false]
	s.domain_identity = ["fury", "calm", "mind", "body", "chaos", "order"]
	s.bf_cards = [{"id": "sfd-217-221", "name": "权能之座"},
		{"id": "ven-164-166", "name": "沙蚀墓穴"}]
	s.turn = turn
	s.own_turns = [turn, turn]
	s.ps[0]["score"] = score0
	s.ps[1]["score"] = score1
	s.ps[0]["hand"] = []
	s.ps[1]["hand"] = []
	s.ps[0]["rune_field"] = []
	s.ps[1]["rune_field"] = []
	s.ps[0]["rune_deck"] = []
	s.ps[1]["rune_deck"] = []
	return s


func _add_unit(sim: Variant, cid: String, side: int, bf: int,
		might_override: int = 0) -> Dictionary:
	var u: Dictionary = {
		"uid": sim.uid_seq, "cid": cid, "side": side,
		"col": sim._first_bf_col(bf) if bf >= 0 else sim._first_deploy_col(side),
		"row": sim.BF_ROW if bf >= 0 else sim.DEPLOY[side],
		"loc": "base" if bf < 0 else "bf%d" % bf,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards.get(cid, {}), "empowered": 0,
	}
	if might_override > 0:
		u["card"] = {"might": might_override, "energy": 0, "move": 1,
			"types": ["Unit"], "name": "测试单位"}
	sim.uid_seq += 1
	sim.units.append(u)
	return u


func _add_spirit(sim: Variant, side: int) -> Dictionary:
	var u: Dictionary = {
		"uid": sim.uid_seq, "cid": "", "side": side,
		"col": sim._first_deploy_col(side), "row": sim.DEPLOY[side], "loc": "base",
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false,
		"card": {"might": 3, "energy": 0, "move": 1, "types": ["Unit"], "name": "精灵"},
		"is_token": true, "token": true, "fleeting": true,
	}
	sim.uid_seq += 1
	sim.units.append(u)
	return u


func _attach(sim: Variant, side: int, host_uid: int, cid: String) -> void:
	var g: Dictionary = {
		"uid": sim.gear_uid_seq, "cid": cid, "side": side, "host_uid": host_uid,
		"empowered": 0, "exhausted": false, "card": sim.cards.get(cid, {}),
		"deploy": false, "deployed": false, "bf": -1, "fleeting": false,
		"attached_turn_total": int(sim.own_turns[0]) + int(sim.own_turns[1]),
	}
	sim.gear_uid_seq += 1
	(sim.gear[side] as Array).append(g)


func _top_move(sim: Variant, only_uid: int = -1) -> Dictionary:
	var moves: Array = sim._ai_scored_moves(0, only_uid)
	return moves[0] if not moves.is_empty() else {}


func _move_tb(sim: Variant, m: Dictionary) -> int:
	var a: Dictionary = m.get("a", {})
	return sim.bf_of(int(a.get("c", -1)), int(a.get("r", -1)))


func test_spirit_steals_point() -> void:
	var sim: Variant = _mk_sim(6, 3, 6)
	var tok := _add_spirit(sim, 0)
	var perm := _add_unit(sim, "ogn-091-298", 0, -1, 3)
	_add_unit(sim, "unl-053-219", 0, 1)      # B：己方据守路
	sim.control = [-1, 0, -1]

	var top: Dictionary = _top_move(sim)
	check(not top.is_empty(), "末盘应至少有一个走位候选")
	check(int((top.get("a", {}) as Dictionary).get("uid", -1)) == int(tok["uid"]),
		"有精灵时，最优走位应是精灵偷 A（实际 %s）" % [top])
	check(_move_tb(sim, top) == 0, "精灵应去空、未计分的 A 拿分")

	var perm_top: Dictionary = _top_move(sim, int(perm["uid"]))
	check(not perm_top.is_empty() and _move_tb(sim, perm_top) == 1,
		"末盘永久单位不应去另一路双守，应回/留 B（实际 %s）" % [perm_top])


func test_spirit_with_brutal_kills() -> void:
	var sim: Variant = _mk_sim(6, 3, 6)
	var tok := _add_spirit(sim, 0)
	_attach(sim, 0, int(tok["uid"]), BRUTAL)
	_add_unit(sim, "ogn-012-298", 1, 0, 4)   # A：敌方 4 战力守军
	_add_unit(sim, "ogn-091-298", 0, 1)
	sim.control = [1, 0, -1]
	sim.recompute_control()
	sim.control = [1, 0, -1]
	check(int(sim._eff_might(tok)) == 6, "残暴之力贴附当回合精灵应为 6[S]")
	var top: Dictionary = _top_move(sim)
	check(not top.is_empty() and int((top.get("a", {}) as Dictionary).get("uid", -1))
		== int(tok["uid"]), "残暴+精灵应主动进攻（实际 %s）" % [top])
	check(_move_tb(sim, top) == 0, "应打向有守军的 A")


func test_lantern_priority_with_stealable_lane() -> void:
	var sim: Variant = _mk_sim(4, 2, 3)
	_add_unit(sim, "ogn-091-298", 0, -1)
	var f: Array = []
	for i in range(4):
		f.append({"domain": "mind" if i < 2 else "calm", "exhausted": false})
	sim.ps[0]["rune_field"] = f
	sim.ps[0]["hand"] = ["unl-078-219", "sfd-042-221", "sfd-046-221"]
	sim.legend_ready[0] = false
	var act: Dictionary = sim.plan_action(0)
	check(String(act.get("type", "")) == "gear" and int(act.get("hi", -1)) == 0,
		"有空场可偷分时，精灵提灯应优先于残暴/魄罗佳肴落地（实际 %s）" % [act])


func test_permanent_still_scores_without_token() -> void:
	var sim: Variant = _mk_sim(6, 3, 6)
	var perm := _add_unit(sim, "ogn-091-298", 0, -1, 3)
	_add_unit(sim, "unl-053-219", 0, 1)
	sim.control = [-1, 0, -1]
	sim.recompute_control()
	sim.control = [-1, 0, -1]
	var top: Dictionary = _top_move(sim, int(perm["uid"]))
	check(not top.is_empty() and _move_tb(sim, top) == 0,
		"场上没有精灵时，永久单位仍可去空场拿分（实际 %s）" % [top])


func run() -> void:
	test_sideboard()
	test_mulligan_keeps_decrees()
	test_spirit_steals_point()
	test_spirit_with_brutal_kills()
	test_lantern_priority_with_stealable_lane()
	test_permanent_still_scores_without_token()
	print("ORNN_REPORT_20261203 pass=%d fail=%d" % [passc, fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)