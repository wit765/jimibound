extends "res://tests/EffectTestBase.gd"
## 2026-12-04 维护者：彗 + 驭风而行 / 控潮者的 combo。
##   · 彗每次移动 → 抽 1 弃 1；弃单位 → 本回合 +3[S]。
##   · 彗战力不够时，用驭风而行（移动 + 活跃）反复移动叠战力；
##     控潮者换位也能触发彗的移动。
## 本回归验证 AI 会：
##   1) 手里有单位可弃时，驭风而行优先选彗；
##   2) 彗移动触发弃牌时优先弃单位（吃 +3）；
##   3) 控潮者优先与彗换位（皎月档案）。
## godot --headless --path . --script res://tests/verify_diana_comet_combo_20261204.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")

const COMET := "unl-080-219"
const WINDWALK := "ogn-173-298"   # 驭风而行
const TIDE := "ogn-199-298"       # 控潮者
const NEWBIE := "ogn-012-298"     # 诺克萨斯新兵（可弃单位）
const KNOCK := "ogn-095-298"      # “敲”诈（低价值法术，用来证明优先弃单位）



func _mk_sim() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("ALL"), 20261204)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "AI"
	s.ai_both_sides = false
	s.log_enabled = false
	s.fx_enabled = false
	s.legend = {"id": "unl-234s-219", "name": "皎月女神", "description": ""}
	s.legend_effect = "皎月女神"
	s.legend_name_side = ["皎月女神", "无极剑圣"]
	s.legend_ready = [true, true]
	s.legend_t_used = [false, false]
	s.domain_identity = ["mind", "chaos"]
	s.bf_cards = [{"id": "sfd-217-221", "name": "权能之座"},
		{"id": "ven-164-166", "name": "沙蚀墓穴"}]
	s.turn = 3
	s.own_turns = [3, 3]
	s.ps[0]["score"] = 3
	s.ps[1]["score"] = 3
	s.ps[0]["hand"] = []
	s.ps[1]["hand"] = []
	s.ps[0]["rune_field"] = [
		{"domain": "chaos", "exhausted": false},
		{"domain": "chaos", "exhausted": false},
		{"domain": "chaos", "exhausted": false},
	]
	s.ps[0]["deck"] = ["ogn-095-298", "ven-061-166"]
	s.ps[0]["trash"] = []
	s.ps[1]["trash"] = []
	s.mana_pool = [0, 0]
	s.duel_mana_pool = [0, 0]
	return s


func _add_unit(sim: Variant, cid: String, side: int, bf: int,
		might: int = 0) -> Dictionary:
	var card: Dictionary = sim.cards.get(cid, {})
	if might > 0:
		card = card.duplicate(true)
		card["might"] = might
	var u: Dictionary = {
		"uid": sim.uid_seq, "cid": cid, "side": side,
		"col": sim._first_bf_col(bf) if bf >= 0 else sim._first_deploy_col(side),
		"row": sim.BF_ROW if bf >= 0 else sim.DEPLOY[side],
		"loc": "base" if bf < 0 else "bf%d" % bf,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": card, "empowered": 0,
	}
	sim.uid_seq += 1
	sim.units.append(u)
	return u


func test_windwalk_targets_comet() -> void:
	var sim: Variant = _mk_sim()
	var comet := _add_unit(sim, COMET, 0, 0)                  # 彗 5[S] 在 A
	_add_unit(sim, NEWBIE, 0, 1, 8)                            # 另一名 8[S] 友方
	sim.ps[0]["hand"] = [WINDWALK, NEWBIE, KNOCK]
	var act: Dictionary = sim._ai_spell_action(0, 0)
	check(String(act.get("type", "")) == "spell", "驭风而行应被 AI 施放")
	check(int(act.get("uid", -1)) == int(comet["uid"]),
		"彗 +3 后（5+3=8）不逊于 8[S] 友方 → 应优先选彗（实际 %s）" % [act])

	# 另一名友方 10[S]：彗+3 仍不够 → 先动那名大哥。
	var sim2: Variant = _mk_sim()
	_add_unit(sim2, COMET, 0, 0)
	var big := _add_unit(sim2, NEWBIE, 0, 1, 10)
	sim2.ps[0]["hand"] = [WINDWALK, NEWBIE, KNOCK]
	var act2: Dictionary = sim2._ai_spell_action(0, 0)
	check(int(act2.get("uid", -1)) == int(big["uid"]),
		"彗+3 仍低于 10[S] 友方时应先动更强的那名（实际 %s）" % [act2])

	# 手里没有单位可弃：不走 combo，仍按最高战力选。
	var sim3: Variant = _mk_sim()
	_add_unit(sim3, COMET, 0, 0)
	var big3 := _add_unit(sim3, NEWBIE, 0, 1, 8)
	sim3.ps[0]["hand"] = [WINDWALK, KNOCK]
	var act3: Dictionary = sim3._ai_spell_action(0, 0)
	check(int(act3.get("uid", -1)) == int(big3["uid"]),
		"没有单位可弃时不应为彗触发 combo（实际 %s）" % [act3])


func test_comet_discards_unit() -> void:
	var sim: Variant = _mk_sim()
	var comet := _add_unit(sim, COMET, 0, 0)
	sim.ps[0]["hand"] = [NEWBIE, KNOCK]
	sim.pending_discard = {"side": 0, "count": 1, "cid": COMET,
		"comet_uid": int(comet["uid"])}
	sim.auto_resolve_discard(0)
	check((sim.ps[0]["hand"] as Array).has(KNOCK),
		"彗移动触发弃牌应优先弃单位，法术留在手里")
	check(not (sim.ps[0]["hand"] as Array).has(NEWBIE), "单位应被弃置")
	check(int(comet.get("buff_s", 0)) >= 3,
		"弃单位后彗应获得 +3[S]（实际 %d）" % int(comet.get("buff_s", 0)))


func test_tidecaller_swaps_with_comet() -> void:
	var sim: Variant = _mk_sim()
	var tide := _add_unit(sim, TIDE, 0, 0)        # 控潮者已在战场
	var comet := _add_unit(sim, COMET, 0, 1)      # 彗在另一处战场
	sim.ps[0]["hand"] = [NEWBIE, KNOCK]
	var pick: Dictionary = sim._ai_comet_swap_pick(0, int(tide["uid"]))
	check(not pick.is_empty() and int(pick.get("uid", -1)) == int(comet["uid"]),
		"控潮者应优先与彗换位（实际 %s）" % [pick])

	# 没有单位可弃 → 不为彗换位。
	var sim2: Variant = _mk_sim()
	var tide2 := _add_unit(sim2, TIDE, 0, 0)
	_add_unit(sim2, COMET, 0, 1)
	sim2.ps[0]["hand"] = [KNOCK]
	check(sim2._ai_comet_swap_pick(0, int(tide2["uid"])).is_empty(),
		"没有单位可弃时不应为彗换位")

	# 控潮者在基地 → 不触发（换位后彗也到基地，combo 无战斗收益）。
	var sim3: Variant = _mk_sim()
	var tide3 := _add_unit(sim3, TIDE, 0, -1)
	_add_unit(sim3, COMET, 0, 1)
	sim3.ps[0]["hand"] = [NEWBIE]
	check(sim3._ai_comet_swap_pick(0, int(tide3["uid"])).is_empty(),
		"控潮者在基地时不应走 combo")


## 驭风而行：单位在 A 时，落点应能选到隔壁战场 B（而不是默认回基地）。
func test_windwalk_adjacent_battlefield() -> void:
	var sim: Variant = _mk_sim()
	var comet := _add_unit(sim, COMET, 0, 0)
	var cells: Array = sim.effect_move_cells(int(comet["uid"]))
	var has_bf1 := false
	for cell_v in cells:
		var cell: Dictionary = cell_v
		if sim.bf_of(int(cell["c"]), int(cell["r"])) == 1:
			has_bf1 = true
	check(has_bf1, "驭风而行：A 的彗应有「隔壁战场 B」落点")
	sim.pending_target = {"side": 0, "kind": "move_dest", "src_uid": int(comet["uid"]),
		"cid": WINDWALK, "spell": true, "ready_after": true}
	sim.auto_resolve_target(0)
	check(sim.bf_of(int(comet["col"]), int(comet["row"])) == 1,
		"AI 应把彗移到隔壁战场 B，而不是默认回基地（实际 %d）" % [
			sim.bf_of(int(comet["col"]), int(comet["row"]))])

	# 人类点「隔壁战场的其它格」也应等价于选该战场（不能只认代表格）。
	var sim2: Variant = _mk_sim()
	var comet2 := _add_unit(sim2, COMET, 0, 0)
	sim2.pending_target = {"side": 0, "kind": "move_dest",
		"src_uid": int(comet2["uid"]), "cid": WINDWALK, "spell": true,
		"ready_after": true}
	var rep_col := 4
	for cell_v in sim2.effect_move_cells(int(comet2["uid"])):
		var cell: Dictionary = cell_v
		if sim2.bf_of(int(cell["c"]), int(cell["r"])) == 1:
			rep_col = int(cell["c"])
			break
	var other_col := 6 if rep_col != 6 else 5
	check(sim2.resolve_move_dest(0, other_col, sim2.BF_ROW),
		"点隔壁战场 B 的非代表格（%d, 战场行）也应能移动" % other_col)
	check(sim2.bf_of(int(comet2["col"]), int(comet2["row"])) == 1,
		"彗应已在战场 B（实际 %d）" % sim2.bf_of(int(comet2["col"]), int(comet2["row"])))


## 有印的卡组：先打印（0 费），再打需要符能的单位；付符能时自动横置印。
func test_seal_before_power_unit() -> void:
	var sim: Variant = SIM.new(CARDDB.bundle_of("ALL"), 20261204)
	sim.phase = "MAIN"
	sim.side = 0
	sim.winner = -1
	sim.mode = "AI"
	sim.ai_both_sides = false
	sim.log_enabled = false
	sim.fx_enabled = false
	sim.legend = {"id": "sfd-189-221", "name": "山隐之焰", "description": ""}
	sim.legend_effect = "山隐之焰"
	sim.legend_name_side = ["山隐之焰", "无极剑圣"]
	sim.legend_ready = [true, true]
	sim.legend_t_used = [false, false]
	sim.hero_played = [true, true]
	sim.turn = 3
	sim.own_turns = [3, 3]
	sim.ps[0]["score"] = 3
	sim.ps[1]["score"] = 3
	sim.ps[0]["hand"] = ["ogn-081-298", "ogn-068-298"]   # 专注之印 + 凯特琳（3 费 1 符能）
	sim.ps[1]["hand"] = []
	sim.ps[0]["trash"] = []
	sim.ps[1]["trash"] = []
	sim.ps[0]["rune_field"] = [
		{"domain": "calm", "exhausted": false},
		{"domain": "calm", "exhausted": false},
		{"domain": "calm", "exhausted": false},
	]
	var act: Dictionary = sim.plan_action(0)
	check(String(act.get("type", "")) == "gear" and int(act.get("hi", -1)) == 0,
		"手牌有印 + 需要符能的单位 → 应先打印（实际 %s）" % [act])

	# 印已在场：付单位符能时自动横置印，而不是回收符文。
	sim.ps[0]["hand"] = ["ogn-068-298"]
	sim.gear[0].append({"uid": sim.gear_uid_seq, "cid": "ogn-081-298",
		"side": 0, "host_uid": -1, "exhausted": false,
		"card": sim.cards["ogn-081-298"], "empowered": 0})
	sim.gear_uid_seq += 1
	sim.ai_both_sides = true
	check(sim.available_power(0, "calm") >= 1, "未横置的印应算 1 点可用符能")
	sim.spend_runes(0, sim.cards["ogn-068-298"], 0)
	var seal_exhausted := true
	for g in (sim.gear[0] as Array):
		if String((g as Dictionary).get("cid", "")) == "ogn-081-298":
			seal_exhausted = bool((g as Dictionary).get("exhausted", false))
	check(seal_exhausted, "付单位符能时应自动横置印")
	check(int(sim.power_pool_for(0, "calm")) == 0, "印产出的符能应被这次支付用掉")


func run() -> void:
	test_windwalk_targets_comet()
	test_comet_discards_unit()
	test_tidecaller_swaps_with_comet()
	test_windwalk_adjacent_battlefield()
	test_seal_before_power_unit()
	print("DIANA_COMET_COMBO_20261204 pass=%d fail=%d" % [passc, fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)