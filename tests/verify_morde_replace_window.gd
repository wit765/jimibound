extends "res://tests/EffectTestBase.gd"
## 回归（2026-12-08 维护者）：红铁男（rad-020a-167）替死必须有窗口。
## 旧实现直接挑战力最低的友军、不询问玩家。现在：
##   1) 将被摧毁 → 弹「发动替死 / 不发动」；
##   2) 发动后再选一名友方单位替死；
##   3) 不发动/取消 → 铁男按正常流程被摧毁。
## godot --headless --path . --script res://tests/verify_morde_replace_window.gd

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
	sim.ps[0]["hand"] = []
	sim.ps[1]["hand"] = []
	sim.ps[0]["rune_field"] = []
	sim.ps[1]["rune_field"] = []
	return sim


func run() -> void:
	# 1) 发动：先确认，再选替死目标。
	var s1: Variant = mk()
	var m1 := add_unit(s1, "rad-020a-167", 0, "bf0", 5)
	var f1 := add_unit(s1, "ogn-010-298", 0, "bf0", 2)
	s1.recompute_control()
	s1.kill_unit(m1)
	check(s1.pending_morde_choice.size() == 1, "铁男将被摧毁 → 应挂起替死确认")
	check(String(s1.pending_target.get("kind", "")) == "", "确认前不应直接进入目标选择")
	var opts1: Array = s1.pending_choice_options(0)
	check(opts1.size() == 2, "替死确认应有「发动 / 不发动」两项")
	check(s1.pending_choice_apply(0, 0), "选择发动应成功")
	check(String(s1.pending_target.get("kind", "")) == "morde_replace_pick",
		"发动后应弹出「选择替死友方」窗口")
	check(s1.pending_target_candidates(0).size() == 1,
		"替死候选应只含其他友方单位（不含已离场的铁男）")
	check(s1.resolve_target(0, int(f1["uid"])), "选择替死友方应成功")
	check(s1.unit_by_id(int(f1["uid"])).is_empty(), "被选友方应被摧毁")
	check(not s1.unit_by_id(int(m1["uid"])).is_empty(), "红铁男应存活")
	var m1_now: Dictionary = s1.unit_by_id(int(m1["uid"]))
	check(int(s1.loc_bf(s1.loc_of(m1_now))) < 0, "红铁男应被召回基地")
	check(bool(m1_now.get("exhausted", false)), "红铁男替死后应休眠")

	# 2) 不发动：铁男正常被摧毁。
	var s2: Variant = mk()
	var m2 := add_unit(s2, "rad-020a-167", 0, "bf0", 5)
	add_unit(s2, "ogn-010-298", 0, "bf0", 2)
	s2.recompute_control()
	s2.kill_unit(m2)
	check(s2.pending_choice_apply(0, 1), "选择不发动应成功")
	check(s2.unit_by_id(int(m2["uid"])).is_empty(), "不发动时铁男应被摧毁")
	check(s2.pending_morde_choice.is_empty(), "不发动后待决应清空")

	# 3) 目标选择时取消 = 不发动。
	var s3: Variant = mk()
	var m3 := add_unit(s3, "rad-020a-167", 0, "bf0", 5)
	add_unit(s3, "ogn-010-298", 0, "bf0", 2)
	s3.recompute_control()
	s3.kill_unit(m3)
	s3.pending_choice_apply(0, 0)
	s3.cancel_target(0)
	check(s3.pending_target.is_empty(), "取消目标选择后不应残留待决")
	check(s3.unit_by_id(int(m3["uid"])).is_empty(), "取消目标选择 = 不发动，铁男应被摧毁")

	print("verify_morde_replace_window: %d/%d passed" % [passc, passc + fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)