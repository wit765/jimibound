extends "res://tests/EffectTestBase.gd"
## PIMC v1 回归（2026-12-07）：
##   在真实战斗响应窗上，PIMC 应选中「护手」把 2[S] 守军翻成 5[S]，
##   并在预算内返回；执行后响应窗/选宿主/对决全部收口。
## godot --headless --path . --script res://tests/verify_pimc_pending.gd

const SIM := preload("res://scripts/BattleSim.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")
const DI := preload("res://scripts/DecisionInterface.gd")
const PIMC := preload("res://scripts/PIMC.gd")



func add_unit(sim: Variant, cid: String, side: int, loc: String, might: int) -> Dictionary:
	var c: Dictionary = (sim.cards.get(cid, {}) as Dictionary).duplicate(true)
	c["might"] = might
	var u: Dictionary = {"uid": sim.uid_seq, "cid": cid, "side": side,
		"col": 3, "row": 3, "exhausted": false, "damage": 0, "buff_s": 0,
		"move_count": 0, "immune": false, "card": c, "empowered": 0}
	sim.uid_seq += 1
	sim.units.append(u)
	sim.place_unit(u, loc)
	return u


func run() -> void:
	var bundle: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	# 热座：引擎不替 AI 自动决策，把响应窗留给 PIMC。
	var sim = SIM.new(bundle, 20261207,
		{"mode": "hotseat", "format": "normal", "first_side": 0})
	sim.ui_reactions = true
	sim.finish_mulligan()
	sim.units.clear()
	sim.winner = -1
	sim.side = 0
	sim.phase = "MAIN"
	sim.spell_chain.clear()
	sim.pending_counter = {}
	sim.pending_combat_showdown = {}
	sim.pending_target = {}
	sim.ps[0]["score"] = 0
	sim.ps[1]["score"] = 0
	var dfd := add_unit(sim, "ogn-010-298", 1, "bf0", 2)
	sim.recompute_control()
	var atk := add_unit(sim, "ogn-012-298", 0, "bf0", 4)
	const GAGE := "sfd-056-221"
	sim.ps[1]["hand"] = [GAGE]
	var cc: Dictionary = sim.cards[GAGE]
	cc["play"] = true
	cc["legal"] = true
	var rf: Array = []
	for i in range(3):
		rf.append({"domain": "calm", "exhausted": false})
	sim.ps[1]["rune_field"] = rf
	sim.ps[1]["rune_deck"] = []
	sim.ps[0]["hand"] = ["ogn-003-298"]
	sim.ps[0]["rune_field"] = []
	sim.ps[0]["rune_deck"] = []

	sim._finish_attack_entry(0, 0, 1, true)
	check(not sim.pending_counter.is_empty(), "战斗应停在进攻方响应窗")
	sim.decline_counter(0)
	check(int(sim.pending_actor()) == 1, "让过后应轮到防守方（PIMC）决策")
	check(not sim.pending_counter.is_empty(), "防守方响应窗应存在")

	var res: Dictionary = PIMC.choose_pending(sim, 1, 4, 120)
	check(not res.is_empty(), "PIMC 应返回一个候选")
	check(int(res.get("worlds", 0)) >= 1, "PIMC 至少采样 1 个世界")
	check(int(res.get("ms", 9999)) <= 160, "PIMC 决策应在预算附近（实际 %dms）" % int(res.get("ms", 9999)))
	if res.is_empty():
		print("verify_pimc_pending: %d/%d passed" % [passc, passc + fails.size()])
		for f in fails:
			print("  FAIL: ", f)
		quit(1)
		return
	var opts: Array = sim.pending_choice_options(1)
	var pick: Dictionary = opts[int(res["idx"])]
	check(String(pick.get("type", "")) == "respond" \
			and String(pick.get("kind", "")) == "reaction",
		"PIMC 应选护手（实际 %s/%s）" % [
			String(pick.get("type", "")), String(pick.get("kind", ""))])

	# 执行 PIMC 选择，并让整条链收口。
	DI.apply(sim, 1, int(res["idx"]))
	var guard := 0
	while guard < 40:
		guard += 1
		if not sim.pending_target.is_empty():
			sim.auto_resolve_target(int(sim.pending_target.get("side", 1)))
			continue
		if not sim.pending_counter.is_empty():
			var actor := int(sim.pending_counter.get("actor", -1))
			if actor < 0:
				break
			sim.decline_counter(actor)
			continue
		break
	check(guard < 40, "装备链应在有限步内收口（guard=%d）" % guard)
	check(sim.pending_counter.is_empty(), "响应窗应收口")
	check(sim.pending_target.is_empty(), "灵便选宿主不应残留")
	check(sim.pending_combat_showdown.is_empty(), "战斗对决应收尾")
	check(not sim.unit_by_id(int(dfd["uid"])).is_empty(), "2[S] 守军吃护手后应活下来")
	check(sim.unit_by_id(int(atk["uid"])).is_empty(), "4[S] 攻方应被反杀")

	# 结束回合决策：主阶段无待决时应能返回 {end: bool}。
	var s2 = SIM.new(bundle, 20261208,
		{"mode": "hotseat", "format": "normal", "first_side": 0})
	s2.ui_reactions = true
	s2.finish_mulligan()
	s2.units.clear()
	s2.winner = -1
	s2.side = 0
	s2.phase = "MAIN"
	s2.pending_counter = {}
	s2.pending_combat_showdown = {}
	s2.pending_target = {}
	s2.ps[0]["score"] = 0
	s2.ps[1]["score"] = 0
	var et: Dictionary = PIMC.should_end_turn(s2, 0, 2, 100)
	check(not et.is_empty() and et.has("end"),
		"结束回合 PIMC 应返回 {end: bool}（实际 %s）" % str(et))

	print("verify_pimc_pending: %d/%d passed" % [passc, passc + fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)