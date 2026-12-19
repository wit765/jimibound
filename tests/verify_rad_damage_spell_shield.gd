extends "res://tests/EffectTestBase.gd"
## 回归（2026-12-08 维护者）：比港追捕者（rad-003）的 rad_damage 必须处理 [法盾]。
## 红狮子狗 = Rengar（unl-024，[法盾]）：没有符能时不能选；有 [A] 时选择会支付，
## 付完才造成伤害。旧实现 rad_pick 直接 _rad_hit，绕过了法盾。
## godot --headless --path . --script res://tests/verify_rad_damage_spell_shield.gd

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


func mk() -> Variant:
	var s: Variant = SIM.new(CardDB.bundle_of(DeckStore.ALL_POOL), 20261208)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "hotseat"
	s.ui_reactions = true
	s.units.clear()
	s.pending_target = {}
	s.ps[0]["hand"] = []
	s.ps[1]["hand"] = []
	s.ps[0]["rune_field"] = []
	s.ps[1]["rune_field"] = []
	return s


func run() -> void:
	var op := {"op": "rad_damage", "n": 1, "shots": 2, "scope": "any", "optional": true}

	# 1) 付得起 [A]：可选，选中后扣 1 符能，再造成 1 伤。
	var s1: Variant = mk()
	var r1 := add_unit(s1, "unl-024-219", 1, "bf0", 4)
	s1.recompute_control()
	s1.ps[0]["rune_field"] = [{"domain": "order", "exhausted": false}]
	s1.sync_rune_counters(0)
	s1._apply_rad_op(0, "rad-003-167", op, -1, false)
	var o1: Array = s1.pending_choice_options(0)
	check(not o1.is_empty(), "比港：付得起 [A] 时可以选法盾目标")
	check(s1.pending_choice_apply(0, 0), "比港：选择红狮子狗")
	check(int(s1.unit_by_id(int(r1["uid"])).get("damage", 0)) == 1,
		"比港：法盾付完后应造成 1 伤")
	check((s1.ps[0]["rune_field"] as Array).is_empty(),
		"比港：应回收 1 枚符文支付 [法盾]")

	# 2) 付不起 [A]：不能把它列成可选目标。
	var s2: Variant = mk()
	add_unit(s2, "unl-024-219", 1, "bf0", 4)
	s2.recompute_control()
	s2._apply_rad_op(0, "rad-003-167", op, -1, false)
	var o2: Array = s2.pending_choice_options(0)
	check(o2.is_empty(), "比港：无符能时红狮子狗不应出现在目标选项（不应挂起）")

	print("verify_rad_damage_spell_shield: %d/%d passed" % [passc, passc + fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)