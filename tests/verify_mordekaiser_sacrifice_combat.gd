extends "res://tests/EffectTestBase.gd"
## 回归（2026-12-07 维护者）：红铁男（rad-020，替死）+ 随从一起被战斗伤害打死。
## 规则口径：随从被用来替死时，它不打出战斗伤害；红铁男移除伤害、休眠召回基地。
## 场景：side0 守军 rad-020(5) + 1[S] 随从；side1 6[S] 进攻。
## 若随从的 1 点伤害被计入，side0 总伤害 6 → 攻方 6[S] 也会被摧毁；
## 正确结果应是 side0 只算红铁男的 5 点，攻方 6[S] 存活。
## godot --headless --path . --script res://tests/verify_mordekaiser_sacrifice_combat.gd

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
		{"mode": "AI", "format": "normal", "first_side": 1})
	sim.ui_reactions = true
	sim.ai_both_sides = true
	sim.finish_mulligan()
	sim.units.clear()
	sim.winner = -1
	sim.side = 1
	sim.phase = "MAIN"
	sim.spell_chain.clear()
	sim.pending_counter = {}
	sim.pending_combat_showdown = {}
	sim.pending_target = {}
	sim.ps[0]["score"] = 0
	sim.ps[1]["score"] = 0
	sim.ps[0]["hand"] = []
	sim.ps[1]["hand"] = []
	sim.ps[0]["rune_field"] = []
	sim.ps[1]["rune_field"] = []
	sim.ps[0]["rune_deck"] = []
	sim.ps[1]["rune_deck"] = []

	var morde := add_unit(sim, "rad-020-167", 0, "bf0", 5)
	var minion := add_unit(sim, "ogn-010-298", 0, "bf0", 1)
	sim.recompute_control()
	check(int(sim.control[0]) == 0, "战前战场 A 由 side0 控制")
	var atk := add_unit(sim, "ogn-001-298", 1, "bf0", 6)

	sim._finish_attack_entry(0, 1, 0, true)
	var guard := 0
	while guard < 60:
		guard += 1
		if not sim.pending_target.is_empty():
			sim.auto_resolve_target(int(sim.pending_target.get("side", 0)))
			continue
		if not sim.pending_counter.is_empty():
			var actor := int(sim.pending_counter.get("actor", -1))
			if actor >= 0:
				sim.decline_counter(actor)
			else:
				sim.pending_counter = {}
			continue
		if not sim.pending_damage.is_empty():
			sim._auto_resolve_pending()
			continue
		break

	check(sim.pending_combat_showdown.is_empty(), "战斗应收尾")
	var atk_now: Dictionary = sim.unit_by_id(int(atk["uid"]))
	var morde_now: Dictionary = sim.unit_by_id(int(morde["uid"]))
	var minion_now: Dictionary = sim.unit_by_id(int(minion["uid"]))
	check(not atk_now.is_empty(),
		"攻方 6[S] 应存活（替死随从不应打出 1 点战斗伤害）")
	check(minion_now.is_empty(), "随从应作为替死被摧毁")
	check(morde_now.is_empty() or sim.loc_bf(sim.loc_of(morde_now)) < 0,
		"红铁男应被召回基地（不应留在战场/被摧毁）")
	check(morde_now.is_empty() or bool(morde_now.get("exhausted", false)),
		"红铁男替死后应休眠")

	print("verify_mordekaiser_sacrifice_combat: %d/%d passed" % [
		passc, passc + fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)