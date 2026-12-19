extends "res://tests/EffectTestBase.gd"
## 回归（2026-12-08 战报）：凯南「此处有被眩晕敌人 → [S]+2」缓存必须随眩晕失效；
## 铁男替死暂停的战斗结束后，存活单位不能把本场 eff_might 残留到下回合。
## godot --headless --path . --script res://tests/verify_might_cache_20261208.gd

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


func mk(seed_v: int) -> Variant:
	var bundle: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	var sim: Variant = SIM.new(bundle, seed_v,
		{"mode": "hotseat", "format": "normal", "first_side": 1})
	sim.ui_reactions = true
	sim.ai_both_sides = false
	sim.finish_mulligan()
	sim.units.clear()
	sim.winner = -1
	sim.side = 1
	sim.phase = "MAIN"
	sim.spell_chain.clear()
	sim.pending_counter = {}
	sim.pending_combat_showdown = {}
	sim.pending_target = {}
	sim.pending_morde_choice = []
	sim.ps[0]["hand"] = []
	sim.ps[1]["hand"] = []
	sim.ps[0]["rune_field"] = []
	sim.ps[1]["rune_field"] = []
	return sim


func run() -> void:
	# 1) 凯南：先算一次战力（无眩晕敌人）→ 再眩晕敌人 → 应 +2。
	var s1: Variant = mk(20261220)
	var k := add_unit(s1, "ven-135a-166", 0, "bf0", 2)
	var foe := add_unit(s1, "ogn-001-298", 1, "bf0", 5)
	s1.recompute_control()
	var before: int = int(s1._eff_might(k))
	check(before == 2, "无眩晕敌人时凯南应 2（实际 %d）" % before)
	foe["stunned"] = true
	var after: int = int(s1._eff_might(k))
	check(after == 4, "眩晕敌方后凯南应 4（实际 %d）——缓存未失效？" % after)

	# 2) 替死暂停后，存活单位的 eff_might 必须清掉（不能把本场战斗数值带到下回合）。
	var s2: Variant = mk(20261221)
	var f2 := add_unit(s2, "ogn-010-298", 0, "bf0", 1)
	var m2 := add_unit(s2, "rad-020a-167", 0, "bf0", 5)
	s2.recompute_control()
	var a2 := add_unit(s2, "ogn-001-298", 1, "bf0", 9)
	s2._finish_attack_entry(0, 0, 0, true)
	var guard := 0
	while guard < 80:
		guard += 1
		if not s2.pending_morde_choice.is_empty():
			s2.pending_choice_apply(0, 0)
			continue
		if not s2.pending_target.is_empty():
			if String(s2.pending_target.get("kind", "")) == "morde_replace_pick":
				s2.resolve_target(0, int(f2["uid"]))
			else:
				s2.auto_resolve_target(int(s2.pending_target.get("side", 0)))
			continue
		if not s2.pending_counter.is_empty():
			var actor := int(s2.pending_counter.get("actor", -1))
			if actor >= 0:
				s2.decline_counter(actor)
			else:
				s2.pending_counter = {}
			continue
		if not s2.pending_damage.is_empty():
			s2._auto_resolve_pending()
			continue
		break
	var m2_now: Dictionary = s2.unit_by_id(int(m2["uid"]))
	check(not m2_now.is_empty(), "铁男应存活")
	if not m2_now.is_empty():
		check(not m2_now.has("eff_might"),
			"替死暂停战斗结束后，铁男不应残留 eff_might（%s）" % str(m2_now.get("eff_might")))
		check(int(s2._eff_might(m2_now)) == 5,
			"下回合铁男战力应回到卡面 5（实际 %d）" % int(s2._eff_might(m2_now)))
	var a2_now: Dictionary = s2.unit_by_id(int(a2["uid"]))
	check(not a2_now.is_empty(), "攻方应存活")
	if not a2_now.is_empty():
		check(not a2_now.has("eff_might"),
			"攻方存活单位也不应残留 eff_might（%s）" % str(a2_now.get("eff_might")))

	print("verify_might_cache_20261208: %d/%d passed" % [passc, passc + fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)