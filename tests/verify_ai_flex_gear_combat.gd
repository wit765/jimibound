extends "res://tests/EffectTestBase.gd"
## 回归（2026-12-07 维护者）：AI 防守时用 [灵便] 护手打战斗 trick，
## 整条链必须自己收口（不残留 pending_counter / pending_target /
## pending_combat_showdown），并且战斗按新战力结算。
## 场景：玩家 4[S] 进攻，AI 2[S] 守军 + 手里护手（+3）→ 守军 5[S] 反杀。
## godot --headless --path . --script res://tests/verify_ai_flex_gear_combat.gd

const SIM := preload("res://scripts/BattleSim.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")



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
	var sim = SIM.new(bundle, 20261207,
		{"mode": "AI", "format": "normal", "first_side": 0})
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
	sim.spell_ban = [false, false]
	sim.play_ban = [false, false]
	sim.ps[0]["score"] = 0
	sim.ps[1]["score"] = 0
	# AI（side 1）守军 2[S] 控制战场 A；玩家（side 0）4[S] 攻入。
	var dfd := add_unit(sim, "ogn-010-298", 1, "bf0", 2)
	sim.recompute_control()
	check(int(sim.control[0]) == 1, "战前战场 A 由 AI 控制")
	var atk := add_unit(sim, "ogn-012-298", 0, "bf0", 4)
	# AI 手里有护手，付得起 3 费。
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
	sim.ps[0]["hand"] = []
	sim.ps[0]["rune_field"] = []
	sim.ps[0]["rune_deck"] = []

	# 进入战斗 → 法术对决。进攻方是人类（side 0），先让过；防守方 AI 自动决策。
	sim._finish_attack_entry(0, 0, 1, true)
	check(not sim.pending_combat_showdown.is_empty(), "战斗应进入法术对决")

	var guard := 0
	while guard < 40:
		guard += 1
		if not sim.pending_target.is_empty():
			sim.auto_resolve_target(int(sim.pending_target.get("side", 0)))
			continue
		if not sim.pending_counter.is_empty():
			var actor := int(sim.pending_counter.get("actor", -1))
			if actor == 0:
				sim.decline_counter(0)
			elif actor == 1:
				sim._ai_cycle_decide(1)
			else:
				break
			continue
		break
	check(guard < 40, "对决/装备链应在有限步内收口（guard=%d）" % guard)
	check(sim.pending_counter.is_empty(), "响应窗应收口")
	check(sim.pending_target.is_empty(), "灵便选宿主不应残留")
	check(sim.pending_combat_showdown.is_empty(), "战斗对决应收尾并进入结算")

	var dfd2: Dictionary = sim.unit_by_id(int(dfd["uid"]))
	var atk2: Dictionary = sim.unit_by_id(int(atk["uid"]))
	check(not dfd2.is_empty(), "2[S] 守军吃护手 +3 后应活下来")
	check(atk2.is_empty(), "4[S] 攻方应被 5[S] 守军反杀")
	var attached := false
	for g_v in (sim.gear[1] as Array):
		var g: Dictionary = g_v
		if String(g.get("cid", "")) == GAGE \
				and int(g.get("host_uid", -1)) == int(dfd["uid"]):
			attached = true
	check(attached, "护手应装配到交战中的守军身上")
	check(not (sim.ps[1]["hand"] as Array).has(GAGE), "护手应已从手牌打出")

	print("verify_ai_flex_gear_combat: %d/%d passed" % [passc, passc + fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)