extends "res://tests/EffectTestBase.gd"
## 回归（2026-12-08 维护者）：红铁男替死在战斗中也要弹窗，且替死随从
## 仍不打出战斗伤害。场景同 verify_mordekaiser_sacrifice_combat，
## 但 side0 是真人（ui_reactions + hotseat），走「确认 → 选目标」两段窗口。
##
## 2026-12-08 追加：铁男和另一名友方在同一批战斗伤害里一起阵亡时，
## 那名友方也是合法替死目标（「一起死可以用死人保铁男」）。
## 旧实现按离场顺序判定：随从先被摧毁 → 铁男 victims 为空，直接进弃牌堆不弹窗；
## 铁男先入队 → 随从随后离场，选目标窗只剩 0 个候选。两种顺序都必须能替死。
## godot --headless --path . --script res://tests/verify_morde_replace_combat_window.gd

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


## 走完战斗：确认替死 → 选目标 → 让过法术对决 / 自动分配伤害。
## 返回 {confirm: 是否出现过替死确认, cand_n: 选目标窗候选数}。
## stop_at_pick=true 时停在替死选目标窗，便于断言候选数。
func play_out(sim: Variant, victim_uid: int, stop_at_pick: bool = false) -> Dictionary:
	var seen := {"confirm": false, "cand_n": -1}
	var guard := 0
	while guard < 80:
		guard += 1
		if not sim.pending_morde_choice.is_empty():
			seen["confirm"] = true
			sim.pending_choice_apply(0, 0)   # 发动替死
			continue
		if not sim.pending_target.is_empty():
			if String(sim.pending_target.get("kind", "")) == "morde_replace_pick":
				seen["cand_n"] = sim.pending_target_candidates(0).size()
				if stop_at_pick:
					return seen
				sim.resolve_target(0, victim_uid)
			else:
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
	return seen


func run() -> void:
	# 1) 铁男守方：6 战力攻方 vs 铁男 5 + 随从 1 → 守方全灭。
	#    替死随从不出伤害 → 攻方只承 5 点，存活。
	var s1: Variant = mk(20261208)
	var m1 := add_unit(s1, "rad-020a-167", 0, "bf0", 5)
	var f1 := add_unit(s1, "ogn-010-298", 0, "bf0", 1)
	s1.recompute_control()
	var a1 := add_unit(s1, "ogn-001-298", 1, "bf0", 6)
	s1._finish_attack_entry(0, 1, 0, true)
	play_out(s1, int(f1["uid"]))
	check(s1.pending_morde_choice.is_empty(), "战斗替死确认应收口")
	check(s1.pending_target.is_empty(), "战斗替死目标选择应收口")
	var a1_now: Dictionary = s1.unit_by_id(int(a1["uid"]))
	var m1_now: Dictionary = s1.unit_by_id(int(m1["uid"]))
	var f1_now: Dictionary = s1.unit_by_id(int(f1["uid"]))
	check(not a1_now.is_empty(), "攻方 6[S] 应存活（替死随从不应打出伤害）")
	check(f1_now.is_empty(), "替死随从应被摧毁")
	check(not m1_now.is_empty() and s1.loc_bf(s1.loc_of(m1_now)) < 0, "红铁男应被召回基地")
	check(not m1_now.is_empty() and bool(m1_now.get("exhausted", false)),
		"红铁男替死后应休眠")

	# 2) 铁男攻方，且随从在伤害批次里先离场（旧实现直接进弃牌堆、不弹窗）。
	#    攻方 9 战力（铁男 5 + [强攻3] + 随从 1）vs 守方 9 → 双方全灭；
	#    替死用掉随从后，攻方只打 8 点 → 守方应存活。
	var s2: Variant = mk(20261209)
	var f2 := add_unit(s2, "ogn-010-298", 0, "bf0", 1)   # 先加：批次里先被摧毁
	var m2 := add_unit(s2, "rad-020a-167", 0, "bf0", 5)
	s2.recompute_control()
	var a2 := add_unit(s2, "ogn-001-298", 1, "bf0", 9)
	s2._finish_attack_entry(0, 0, 0, true)
	var seen2: Dictionary = play_out(s2, int(f2["uid"]))
	check(bool(seen2["confirm"]), "铁男与随从同批阵亡 → 必须弹替死确认")
	check(int(seen2["cand_n"]) == 1, "随从已阵亡仍应是替死候选")
	var m2_now: Dictionary = s2.unit_by_id(int(m2["uid"]))
	var f2_now: Dictionary = s2.unit_by_id(int(f2["uid"]))
	var a2_now: Dictionary = s2.unit_by_id(int(a2["uid"]))
	check(f2_now.is_empty(), "同批阵亡的随从应作为替死目标被摧毁")
	check(not m2_now.is_empty() and s2.loc_bf(s2.loc_of(m2_now)) < 0, "攻方铁男应被召回基地")
	check(not m2_now.is_empty() and bool(m2_now.get("exhausted", false)),
		"攻方铁男替死后应休眠")
	check(not a2_now.is_empty(), "守方 9[S] 应存活（替死随从的 1 点伤害被移除）")

	# 3) 铁男先入队、随从随后离场：选目标窗仍应看得到那名已阵亡的友方。
	var s3: Variant = mk(20261210)
	var m3 := add_unit(s3, "rad-020a-167", 0, "bf0", 5)   # 先加：铁男先入队
	var f3 := add_unit(s3, "ogn-010-298", 0, "bf0", 1)
	s3.recompute_control()
	var a3 := add_unit(s3, "ogn-001-298", 1, "bf0", 9)
	s3._finish_attack_entry(0, 0, 0, true)
	var seen3: Dictionary = play_out(s3, int(f3["uid"]), true)
	check(bool(seen3["confirm"]), "铁男先入队的顺序也应弹替死确认")
	check(String(s3.pending_target.get("kind", "")) == "morde_replace_pick",
		"确认后应进入替死选目标")
	check(int(seen3["cand_n"]) == 1,
		"选目标窗应保留同批阵亡的友方候选（不能是 0 个）")
	play_out(s3, int(f3["uid"]))
	var m3_now: Dictionary = s3.unit_by_id(int(m3["uid"]))
	check(not m3_now.is_empty() and s3.loc_bf(s3.loc_of(m3_now)) < 0,
		"铁男先入队的顺序也应完成替死并召回")

	# 4) 铁男独自进攻（[强攻3] → 8 战力）与守方 8 平换；基地里的友方仍是合法替死目标。
	var s4: Variant = mk(20261211)
	var home4 := add_unit(s4, "ogn-010-298", 0, "base", 2)
	var m4 := add_unit(s4, "rad-020a-167", 0, "bf0", 5)
	s4.recompute_control()
	var a4 := add_unit(s4, "ogn-001-298", 1, "bf0", 8)
	s4._finish_attack_entry(0, 0, 0, true)
	var seen4: Dictionary = play_out(s4, int(home4["uid"]))
	check(bool(seen4["confirm"]), "铁男独自平换也应弹替死确认（基地友方是候选）")
	var m4_now: Dictionary = s4.unit_by_id(int(m4["uid"]))
	var home4_now: Dictionary = s4.unit_by_id(int(home4["uid"]))
	var a4_now: Dictionary = s4.unit_by_id(int(a4["uid"]))
	check(home4_now.is_empty(), "基地友方应作为替死被摧毁")
	check(not m4_now.is_empty() and s4.loc_bf(s4.loc_of(m4_now)) < 0,
		"铁男应被召回基地")
	check(a4_now.is_empty(), "守方 8[S] 应与铁男平换后阵亡（替死的是基地单位，不扣战斗伤害）")

	# 5) 法术/清理路径同批致死（_kill_lethal_damaged）也要能替死。
	var s5: Variant = mk(20261212)
	var m5 := add_unit(s5, "rad-020a-167", 0, "bf0", 5)
	var f5 := add_unit(s5, "ogn-010-298", 0, "bf0", 1)
	m5["damage"] = 5
	f5["damage"] = 1
	s5._kill_lethal_damaged()
	check(not s5.pending_morde_choice.is_empty(), "法术致死同批阵亡 → 也应弹替死确认")
	if not s5.pending_morde_choice.is_empty():
		s5.pending_choice_apply(0, 0)
		check(s5.pending_target_candidates(0).size() == 1,
			"法术致死路径的选目标窗应保留同批友方候选")
		s5.resolve_target(0, int(f5["uid"]))
	var m5_now: Dictionary = s5.unit_by_id(int(m5["uid"]))
	check(not m5_now.is_empty() and s5.loc_bf(s5.loc_of(m5_now)) < 0,
		"法术致死路径也应完成替死并召回铁男")

	print("verify_morde_replace_combat_window: %d/%d passed" % [
		passc, passc + fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)