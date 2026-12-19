extends "res://tests/EffectTestBase.gd"
## 回归：夜之锋刃（sfd-139-221）从正面朝下的战场翻出时的装配目标。
## 官方口径：「当你将此牌从正面朝下的状态打出时，将其贴附到你在此处控制的
## 一名单位上。」「此处」= 原待命战场：
##   1) 原战场有友方单位 → 只在这些单位里选，即使别处有更强单位；
##   2) 原战场没有友方单位 → 退回任意友方单位（找不到此处目标时）；
##   3) 人类可选宿主；AI 自动选（战场优先、战力最高）。
## godot --headless --path . --script res://tests/verify_night_edge_fallback.gd

const NIGHT := "sfd-139-221"
const UNIT_A := "ogn-012-298"
const UNIT_B := "ogn-010-298"


func mk(ui: bool = true, mode: String = "hotseat") -> Variant:
	var s: Variant = et_mk(mode)
	s.ui_reactions = ui
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	for cid in [NIGHT, UNIT_A, UNIT_B]:
		if s.cards.has(cid):
			(s.cards[cid] as Dictionary)["legal"] = true
	return s


func face_down(sim: Variant, loc: String) -> void:
	sim.ambush[0] = [NIGHT]
	sim.ambush_turn[0] = [-1]
	sim.ambush_loc[0] = [loc]
	sim.ambush_paid[0] = [{"kind": "power"}]


func bf_col(sim: Variant, bf: int) -> int:
	return sim._first_bf_col(bf)


func gear_by_cid(sim: Variant, cid: String) -> Dictionary:
	for g in (sim.gear[0] as Array):
		if String((g as Dictionary).get("cid", "")) == cid:
			return g
	return {}


func action_uids(acts: Array) -> Array:
	var out: Array = []
	for a in acts:
		out.append(int((a as Dictionary).get("uid", -1)))
	return out


func run() -> void:
	# ---------- 1 原战场有友方：只在原地选，别处更强的单位不在候选 ----------
	var s1: Variant = mk(true)
	var h1a := et_add_unit(s1, UNIT_A, 0, bf_col(s1, 0), s1.BF_ROW)  # 4 战力
	var h1b := et_add_unit(s1, UNIT_B, 0, bf_col(s1, 0), s1.BF_ROW)  # 2 战力
	var away1 := et_add_unit(s1, UNIT_B, 0, bf_col(s1, 1), s1.BF_ROW)
	face_down(s1, "bf0")
	check(bool(s1.ambush_flip(0, 0, 0)), "1a 夜之锋刃应能从正面朝下翻开")
	var g1 := gear_by_cid(s1, NIGHT)
	check(not g1.is_empty(), "1b 夜之锋刃应进入装备区")
	check(String(s1.pending_target.get("kind", "")) == "choice",
		"1c 原地有多名友方时人类应选择宿主")
	var acts1: Array = s1.pending_target.get("option_actions", [])
	var uids1 := action_uids(acts1)
	check(uids1.size() == 2 and uids1.has(int(h1a["uid"])) and uids1.has(int(h1b["uid"])),
		"1d 候选应只含原待命战场上的两名友方")
	check(not uids1.has(int(away1["uid"])),
		"1e 别处战斗场的更强单位不应进入「此处」候选")
	check(int(g1.get("host_uid", -1)) == -1, "1f 确认前不应自动装配")
	var pick1 := uids1.find(int(h1b["uid"]))
	check(pick1 >= 0 and s1.resolve_target_index(0, pick1), "1g 选择宿主应成功")
	check(int(gear_by_cid(s1, NIGHT).get("host_uid", -1)) == int(h1b["uid"]),
		"1h 夜之锋刃应贴附到玩家选中的单位")

	# ---------- 2 原战场没有友方：退回任意友方，人类仍可选宿主 ----------
	var s2: Variant = mk(true)
	var x2 := et_add_unit(s2, UNIT_A, 0, bf_col(s2, 1), s2.BF_ROW)
	var y2 := et_add_unit(s2, UNIT_B, 0, bf_col(s2, 1), s2.BF_ROW)
	face_down(s2, "bf0")   # 原待命战场为空
	check(bool(s2.ambush_flip(0, 0, 0)), "2a 原战场为空时仍应能翻开")
	var g2 := gear_by_cid(s2, NIGHT)
	check(not g2.is_empty(), "2b 夜之锋刃应进入装备区")
	check(String(s2.pending_target.get("kind", "")) == "choice",
		"2c 退回任意友方后人类仍可选择宿主")
	var acts2: Array = s2.pending_target.get("option_actions", [])
	var uids2 := action_uids(acts2)
	check(uids2.size() == 2 and uids2.has(int(x2["uid"])) and uids2.has(int(y2["uid"])),
		"2d 候选应退回全部友方单位")
	var pick2 := uids2.find(int(x2["uid"]))
	check(pick2 >= 0 and s2.resolve_target_index(0, pick2), "2e 选择宿主应成功")
	check(int(gear_by_cid(s2, NIGHT).get("host_uid", -1)) == int(x2["uid"]),
		"2f 应贴附到玩家选中的退回目标")

	# ---------- 3 原战场为空且只有一名友方：自动贴附该友方 ----------
	var s3: Variant = mk(true)
	var z3 := et_add_unit(s3, UNIT_A, 0, bf_col(s3, 1), s3.BF_ROW)
	face_down(s3, "bf0")
	check(bool(s3.ambush_flip(0, 0, 0)), "3a 应能翻开")
	check(s3.pending_target.is_empty(), "3b 只有一名友方时不应弹选择")
	check(int(gear_by_cid(s3, NIGHT).get("host_uid", -1)) == int(z3["uid"]),
		"3c 应自动贴附到唯一的友方单位")

	# ---------- 4 AI：退回任意友方时自动选战场/战力最高的 ----------
	var s4: Variant = mk(false, "AI")
	var weak4 := et_add_unit(s4, UNIT_B, 0, bf_col(s4, 1), s4.BF_ROW)  # 2 战力
	var strong4 := et_add_unit(s4, UNIT_A, 0, bf_col(s4, 1), s4.BF_ROW)  # 4 战力
	face_down(s4, "bf0")
	check(bool(s4.ambush_flip(0, 0, 0)), "4a AI 应能翻开")
	check(s4.pending_target.is_empty(), "4b AI 不应弹人类选择")
	check(int(gear_by_cid(s4, NIGHT).get("host_uid", -1)) == int(strong4["uid"]),
		"4c AI 应自动贴到战力最高的退回目标")
	check(int(gear_by_cid(s4, NIGHT).get("host_uid", -1)) != int(weak4["uid"]),
		"4d AI 不应贴到较弱的友方")

	# ---------- 5 原战场有友方但仅一名：自动贴附，不弹选择 ----------
	var s5: Variant = mk(true)
	var only5 := et_add_unit(s5, UNIT_A, 0, bf_col(s5, 0), s5.BF_ROW)
	et_add_unit(s5, UNIT_B, 0, bf_col(s5, 1), s5.BF_ROW)   # 别处有单位
	face_down(s5, "bf0")
	check(bool(s5.ambush_flip(0, 0, 0)), "5a 应能翻开")
	check(s5.pending_target.is_empty(), "5b 原地只有一名友方时不应弹选择")
	check(int(gear_by_cid(s5, NIGHT).get("host_uid", -1)) == int(only5["uid"]),
		"5c 应自动贴附原战场的唯一友方")

	finish("verify_night_edge_fallback")