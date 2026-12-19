extends "res://tests/EffectTestBase.gd"
## 回归（2026-12-08 维护者）：战斗伤害自动分配要「先杀容易杀的，别浪费」。
## 例：3 点伤害，目标 2[S] 和 6[S] → 应先击杀 2[S]，剩余 1 点给 6[S]；
## 旧实现按高战力优先，会把 3 点全灌给 6[S]，2[S] 反而活着。
## godot --headless --path . --script res://tests/verify_damage_order_efficiency.gd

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
	var sim: Variant = SIM.new(CardDB.bundle_of(DeckStore.ALL_POOL), 20261208)
	sim.units.clear()
	sim.side = 0
	sim.phase = "MAIN"
	sim.winner = -1
	sim._combat_active = true
	sim._combat_bf = 0
	var low := add_unit(sim, "ogn-010-298", 1, "bf0", 2)
	var high := add_unit(sim, "ogn-001-298", 1, "bf0", 6)
	sim.recompute_control()
	sim.assign_damage([low, high], 3)
	check(sim.unit_by_id(int(low["uid"])).is_empty(),
		"伤害分配：3 点伤害应先击杀 2[S] 目标")
	check(not sim.unit_by_id(int(high["uid"])).is_empty(),
		"伤害分配：6[S] 目标不应被 3 点伤害击杀")
	var high_now: Dictionary = sim.unit_by_id(int(high["uid"]))
	check(int(high_now.get("damage", 0)) == 1,
		"伤害分配：击杀 2[S] 后剩余 1 点应给 6[S]（实际 %d）" % int(high_now.get("damage", 0)))

	print("verify_damage_order_efficiency: %d/%d passed" % [passc, passc + fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)