extends "res://tests/EffectTestBase.gd"
## FAQ 62（OGS-011 闪现 + UNL-118 远古巨龙）：
##   远古巨龙「打出时在每个位置选择最多一名敌方单位，造成 1 点伤害」。
##   目标在结算前被闪现移回基地 → 不再满足「该位置」的目标限制，不受伤；
##   未被选中的第四名敌方也不受伤。
## 运行：
##   godot --headless --path . --script res://tests/verify_elder_dragon_flash.gd

const ELDER := "unl-118-219"


func _loc(sim: Variant, u: Dictionary) -> int:
	return sim.bf_of(int(u["col"]), int(u["row"]))


func run() -> void:
	var sim: Variant = et_mk()
	var dragon := et_add_unit(sim, ELDER, 0, 0, sim.DEPLOY[0])
	# 两名位于不同战场的敌方，一名基地敌方，以及一名未被选中的第四名。
	var eA := et_add_unit(sim, "", 1, 1, sim.BF_ROW)
	var eB := et_add_unit(sim, "", 1, 5, sim.BF_ROW)
	var eBase := et_add_unit(sim, "", 1, 3, sim.DEPLOY[1])
	var e4 := et_add_unit(sim, "", 1, 6, sim.BF_ROW)
	eA["card"] = {"might": 2, "types": ["Unit"], "name": "敌方A"}
	eB["card"] = {"might": 2, "types": ["Unit"], "name": "敌方B"}
	eBase["card"] = {"might": 2, "types": ["Unit"], "name": "基地敌方"}
	e4["card"] = {"might": 2, "types": ["Unit"], "name": "未选中敌方"}
	check(_loc(sim, eA) == 0 and _loc(sim, eB) == 1,
		"A 两名敌方应分别位于战场 A/B（实际 %d/%d）" % [_loc(sim, eA), _loc(sim, eB)])
	check(_loc(sim, eBase) == -1, "A 基地敌方应在基地")

	# ---------- A 上链前真实选目标：每个位置最多一名，可换人/取消 ----------
	var spec: Dictionary = sim._prechain_spec_for_ops(
		[{"op": "damage_one_each_location", "n": 1}], ELDER)
	check(String(spec.get("kind", "")) == "each_location_damage",
		"A 远古巨龙应有「每个位置选目标」的预选规格")
	var pt: Dictionary = (spec.get("pt", {}) as Dictionary).duplicate(true)
	pt["side"] = 0
	pt["kind"] = "each_location_damage"
	pt["cid"] = ELDER
	pt["src_uid"] = int(dragon["uid"])
	pt["prechain"] = true
	pt["prechain_extra"] = (spec.get("extra", {}) as Dictionary).duplicate(true)
	check(sim._prechain_has_candidate(0, int(dragon["uid"]), pt),
		"A 场上应有合法敌方目标")
	sim.pending_target = pt
	sim._prechain_choose(0, sim.pending_target, int(eA["uid"]))
	var chosen1: Array = sim.pending_target.get("chosen", [])
	check(chosen1.size() == 1 and int((chosen1[0] as Dictionary).get("loc", -2)) == 0,
		"A 选择战场 A 的敌方后应记录 1 个位置（战场 A）")
	sim._prechain_choose(0, sim.pending_target, int(eB["uid"]))
	var chosen2: Array = sim.pending_target.get("chosen", [])
	check(chosen2.size() == 2, "A 选择战场 B 的敌方后应记录 2 个位置")
	check(int((chosen2[0] as Dictionary).get("loc", -2)) \
			!= int((chosen2[1] as Dictionary).get("loc", -2)),
		"A 两个选择应位于不同位置")
	# 同位置换人：再点战场 A 的另一名（未选中的 e4 也在战场 B，这里改点 eA 取消）
	sim._prechain_choose(0, sim.pending_target, int(eA["uid"]))
	var chosen3: Array = sim.pending_target.get("chosen", [])
	check(chosen3.size() == 1, "A 再点已选单位应取消该位置的选择")

	# ---------- B 结算前闪现移回基地：移出原位置的目标不受伤 ----------
	# 选目标：战场 A、战场 B、基地各一名。
	sim.pending_target = {}
	sim._prechain_kind = "each_location_damage"
	sim._prechain_extra = {"chosen": [
		{"uid": int(eA["uid"]), "loc": 0},
		{"uid": int(eB["uid"]), "loc": 1},
		{"uid": int(eBase["uid"]), "loc": -1},
	]}
	sim._prechain_consumed = false
	# 闪现：把两名战场单位移回基地（同一游戏物体，uid 不变）。
	sim.place_unit(eA, sim.LOC_BASE)
	sim.place_unit(eB, sim.LOC_BASE)
	check(_loc(sim, eA) == -1 and _loc(sim, eB) == -1,
		"B 两名战场目标应已被闪现移回基地")
	sim.apply_on_play(0, sim.cards.get(ELDER, {}), int(dragon["uid"]), true)
	check(int(eA.get("damage", 0)) == 0 and not eA.has("dead"),
		"B 已移回基地的前战场目标 A 不应受伤")
	check(int(eB.get("damage", 0)) == 0 and not eB.has("dead"),
		"B 已移回基地的前战场目标 B 不应受伤")
	# 基地目标在结算时仍在基地 → 正常受伤（远古巨龙让任意伤害致命 → 被摧毁）。
	check(sim.unit_by_id(int(eBase["uid"])).is_empty(),
		"B 仍在原位置的基地目标应受到 1 点伤害（远古巨龙光环使其致命）")
	check(not sim.unit_by_id(int(e4["uid"])).is_empty() \
			and int(sim.unit_by_id(int(e4["uid"])).get("damage", 0)) == 0,
		"B 未被选中的第四名敌方不应受伤")

	# ---------- C FAQ 62「跳过此位置」：待决状态 / 动作选项 / 结算 ----------
	var sim2: Variant = et_mk()
	var dr2 := et_add_unit(sim2, ELDER, 0, 0, sim2.DEPLOY[0])
	var cA := et_add_unit(sim2, "", 1, 1, sim2.BF_ROW)
	var cB := et_add_unit(sim2, "", 1, 5, sim2.BF_ROW)
	var cBase := et_add_unit(sim2, "", 1, 3, sim2.DEPLOY[1])
	for cc in [cA, cB, cBase]:
		(cc as Dictionary)["card"] = {"might": 2, "types": ["Unit"], "name": "测试敌方"}
	var spec2: Dictionary = sim2._prechain_spec_for_ops(
		[{"op": "damage_one_each_location", "n": 1}], ELDER)
	var pt2: Dictionary = (spec2.get("pt", {}) as Dictionary).duplicate(true)
	pt2["side"] = 0
	pt2["kind"] = "each_location_damage"
	pt2["cid"] = ELDER
	pt2["src_uid"] = int(dr2["uid"])
	pt2["prechain"] = true
	pt2["prechain_extra"] = (spec2.get("extra", {}) as Dictionary).duplicate(true)
	sim2.pending_target = pt2
	# 用「延迟触发项」捕获 finalize 传给链上的 chosen/skipped。
	sim2.pending_trigger_placement = [{"kind": "on_play_ops", "owner": 0,
		"cid": ELDER, "payload": {"ops": [{"op": "damage_one_each_location", "n": 1}],
		"cid": ELDER}}]
	sim2._chain_busy = true
	check(sim2._prechain_skip_location(0, 0), "C1a 应能跳过战场 A")
	check(not sim2.pending_target.is_empty(), "C1b 还有其它位置 → 待决保留")
	check((sim2.pending_target.get("skipped", []) as Array).has(0),
		"C1c skipped 应记录战场 A")
	var snap2: Dictionary = sim2.capture_snapshot(true)
	check(((snap2.get("pending_target", {}) as Dictionary).get("skipped", []) as Array).has(0),
		"C1c2 联机快照应携带 skipped（断线重连能还原跳过状态）")
	var opts2: Array = sim2.pending_choice_options(0)
	var has_skip_a := false
	var has_skip_b := false
	var first_type := String((opts2[0] as Dictionary).get("type", "")) if not opts2.is_empty() else ""
	check(first_type == "option" and (opts2[0] as Dictionary).has("uid"),
		"C1d 目标选项必须排在跳过项之前（AI 默认仍选目标）")
	for oo in opts2:
		if String((oo as Dictionary).get("type", "")) == "each_location_skip":
			if int((oo as Dictionary).get("loc", -2)) == 0:
				has_skip_a = true
			if int((oo as Dictionary).get("loc", -2)) == 1:
				has_skip_b = true
	check(not has_skip_a, "C1e 已跳过的战场 A 不再出现「跳过此位置」")
	check(has_skip_b, "C1f 战场 B 仍有「跳过此位置」选项")
	sim2._prechain_choose(0, sim2.pending_target, int(cB["uid"]))
	check(not sim2.pending_target.is_empty(), "C2a 基地还未处理 → 待决保留")
	check(sim2._prechain_skip_location(0, -1), "C3a 应能跳过基地")
	check(sim2.pending_target.is_empty(), "C3b 所有位置已选/跳过 → 自动入链")
	check(not (sim2.deferred_trigger_items as Array).is_empty(), "C3c 应把触发项交给链")
	if not (sim2.deferred_trigger_items as Array).is_empty():
		var pld2: Dictionary = ((sim2.deferred_trigger_items.back() as Dictionary)
			.get("payload", {}) as Dictionary)
		var ex2: Dictionary = (pld2.get("prechain_extra", {}) as Dictionary)
		check(String(pld2.get("prechain_kind", "")) == "each_location_damage",
			"C3d 链项应记录 each_location_damage")
		var ch2: Array = ex2.get("chosen", [])
		check(ch2.size() == 1 and int((ch2[0] as Dictionary).get("loc", -2)) == 1,
			"C3e 只保留战场 B 的选择")
		check((ex2.get("skipped", []) as Array).has(0)
			and (ex2.get("skipped", []) as Array).has(-1),
			"C3f 链项应记录跳过的战场 A 与基地")

	# C4 结算：跳过 A/基地 → 只有 B 受伤。
	var sim3: Variant = et_mk()
	var dr3 := et_add_unit(sim3, ELDER, 0, 0, sim3.DEPLOY[0])
	var dA := et_add_unit(sim3, "", 1, 1, sim3.BF_ROW)
	var dB := et_add_unit(sim3, "", 1, 5, sim3.BF_ROW)
	var dBase := et_add_unit(sim3, "", 1, 3, sim3.DEPLOY[1])
	for dd in [dA, dB, dBase]:
		(dd as Dictionary)["card"] = {"might": 2, "types": ["Unit"], "name": "测试敌方"}
	sim3._prechain_kind = "each_location_damage"
	sim3._prechain_extra = {"chosen": [{"uid": int(dB["uid"]), "loc": 1}],
		"skipped": [0, -1]}
	sim3._prechain_consumed = false
	sim3.apply_on_play(0, sim3.cards.get(ELDER, {}), int(dr3["uid"]), true)
	check(int(dA.get("damage", 0)) == 0 and not dA.has("dead"),
		"C4a 跳过的战场 A 不受伤")
	check(int(dBase.get("damage", 0)) == 0 and not dBase.has("dead"),
		"C4b 跳过的基地不受伤")
	check(sim3.unit_by_id(int(dB["uid"])).is_empty(),
		"C4c 选中的战场 B 目标应受伤（远古巨龙光环致命）")

	# C5 全部跳过：显式空集合 → 不造成任何伤害（不回落到自动每位置最强）。
	var sim4: Variant = et_mk()
	var dr4 := et_add_unit(sim4, ELDER, 0, 0, sim4.DEPLOY[0])
	var fA := et_add_unit(sim4, "", 1, 1, sim4.BF_ROW)
	var fB := et_add_unit(sim4, "", 1, 5, sim4.BF_ROW)
	var fBase := et_add_unit(sim4, "", 1, 3, sim4.DEPLOY[1])
	for ff in [fA, fB, fBase]:
		(ff as Dictionary)["card"] = {"might": 2, "types": ["Unit"], "name": "测试敌方"}
	sim4._prechain_kind = "each_location_damage"
	sim4._prechain_extra = {"chosen": [], "skipped": [0, 1, -1]}
	sim4._prechain_consumed = false
	sim4.apply_on_play(0, sim4.cards.get(ELDER, {}), int(dr4["uid"]), true)
	check(int(fA.get("damage", 0)) == 0 and not fA.has("dead")
		and int(fB.get("damage", 0)) == 0 and not fB.has("dead")
		and int(fBase.get("damage", 0)) == 0 and not fBase.has("dead"),
		"C5 全部位置跳过 → 所有目标都不受伤")

	finish("verify_elder_dragon_flash")