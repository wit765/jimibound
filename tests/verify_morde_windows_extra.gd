extends "res://tests/EffectTestBase.gd"
## 铁男卡组窗口补充回归（2026-12-08）：
##   · 9 费莫德凯撒：可选效果确认后，弃哪张手牌、摧毁单位还是装备、选哪个目标
##     都由真人选择（旧实现确认后自动弃最低价值牌 + 自动选最高影响力目标）。
##   · 可疑的眼镜：装配后由真人选择复制对象（旧实现自动取最高战力友方）。
## godot --headless --path . --script res://tests/verify_morde_windows_extra.gd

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
	var sim: Variant = SIM.new(CardDB.bundle_of(DeckStore.ALL_POOL), 20261208)
	sim.phase = "MAIN"
	sim.side = 0
	sim.winner = -1
	sim.mode = "hotseat"
	sim.ui_reactions = true
	sim.ai_both_sides = false
	sim.units.clear()
	sim.pending_target = {}
	sim.pending_morde_choice = []
	sim.spell_chain.clear()
	sim.pending_counter = {}
	sim.ps[0]["hand"] = []
	sim.ps[1]["hand"] = []
	sim.ps[0]["rune_field"] = []
	sim.ps[1]["rune_field"] = []
	return sim


func run() -> void:
	# ---------- 1. 9 费莫德凯撒：确认 → 选手牌 → 选目标 ----------
	var s1: Variant = mk()
	s1.ps[0]["hand"] = ["ogn-004-298"]
	var foe := add_unit(s1, "ogn-001-298", 1, "bf0", 4)
	s1.recompute_control()
	s1._apply_rad_op(0, "rad-137a-167",
		{"op": "rad_optional_discard_destroy"}, -1, false)
	check(String(s1.pending_target.get("kind", "")) == "rad_pick",
		"9费铁男：先弹可选效果确认")
	check(s1.pending_choice_apply(0, 0), "9费铁男：选择执行")
	check(String(s1.pending_target.get("op", {}).get("op", "")) == "rad_odd_discard_pick",
		"9费铁男：执行后应让玩家选弃哪张手牌")
	check(s1.pending_choice_apply(0, 0), "9费铁男：选择弃牌")
	check(String(s1.pending_target.get("op", {}).get("op", "")) == "rad_odd_unit",
		"9费铁男：弃牌后应让玩家选摧毁目标")
	check(not bool(foe.get("destroyed", false)), "9费铁男：选择前不应自动摧毁目标")
	check(s1.pending_choice_apply(0, 0), "9费铁男：选择敌方单位")
	check(s1.unit_by_id(int(foe["uid"])).is_empty(), "9费铁男：所选敌方单位应被摧毁")

	# ---------- 2. 可疑的眼镜：装配后由玩家选复制对象 ----------
	var s2: Variant = mk()
	var host := add_unit(s2, "ogn-010-298", 0, "bf0", 2)
	var low := add_unit(s2, "ogn-001-298", 0, "bf0", 1)
	var high := add_unit(s2, "ogn-004-298", 0, "bf0", 6)
	s2.recompute_control()
	var gear: Dictionary = {"uid": 9001, "cid": "ven-137-166", "side": 0,
		"host_uid": int(host["uid"]), "exhausted": false, "card": s2.cards["ven-137-166"]}
	(s2.gear[0] as Array).append(gear)
	s2._apply_gear_copy(gear, int(host["uid"]))
	check(String(s2.pending_target.get("kind", "")) == "gear_copy_pick",
		"可疑的眼镜：应让玩家选复制对象")
	check(s2.pending_target_candidates(0).size() == 2, "可疑的眼镜：候选为其他两名友方")
	check(s2.resolve_target(0, int(low["uid"])), "可疑的眼镜：选低战力友方也应生效")
	check(String(host["cid"]) == "ogn-001-298", "可疑的眼镜：应复制所选单位而非最高战力")
	check(String(high["cid"]) == "ogn-004-298", "可疑的眼镜：未选单位不应被改")

	print("verify_morde_windows_extra: %d/%d passed" % [passc, passc + fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)