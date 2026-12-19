extends "res://tests/EffectTestBase.gd"
## FAQ 25（VEN 灵魂折镜）：支付 [A] 后可以重新选择**任意数量**的目标；
## 未重选的选择保持原样且仍须合法；也可以完全不重选。
## 引擎用 `steal_retarget_plan` 逐槽重选；多段按「第 k 发」替换，段数不变。
## godot --headless --path . --script res://tests/verify_soul_mirror_retarget.gd

const SPELL := "ogn-252-298"    # 单体 5 伤
const MULTI := "ogn-029-298"    # 星落：3 伤 × 2 段
const MIRROR := "ven-152-166"


func _spell_item(target_uid: int) -> Dictionary:
	return {"side": 0, "cid": SPELL, "timing": "normal", "seq": 0,
		"confirmed": true, "resolving": false, "confirm_side": 0,
		"via": "play_spell", "echo": false, "paid_energy": 5,
		"trashed": true, "energy": 5, "power": 0,
		"counter": false, "counter_target_seq": -1, "target_uid": target_uid}


func _spell_item_multi(targets: Array) -> Dictionary:
	return {"side": 0, "cid": MULTI, "timing": "normal", "seq": 0,
		"confirmed": true, "resolving": false, "confirm_side": 0,
		"via": "play_spell", "echo": false, "paid_energy": 2,
		"trashed": true, "energy": 2, "power": 2,
		"counter": false, "counter_target_seq": -1,
		"target_uid": int(targets[targets.size() - 1]),
		"prechain_kind": "spell_damage_multi",
		"prechain_extra": {"n": 3, "shots": 2, "spell": true,
			"scope": "any", "chosen": targets.duplicate()}}


func _mirror_item() -> Dictionary:
	return {"side": 1, "cid": MIRROR, "timing": "reaction", "seq": 1,
		"confirmed": true, "resolving": false, "confirm_side": 1,
		"via": "play_spell", "echo": false, "paid_energy": 1,
		"trashed": true, "energy": 1, "power": 1,
		"counter": true, "counter_target_seq": 0, "target_uid": -1}


func _mk() -> Dictionary:
	var sim: Variant = et_mk()
	sim.phase = "MAIN"
	sim.side = 0
	sim.winner = -1
	sim.ui_reactions = true
	sim.mode = "hotseat"
	# 原目标：side 1 的单位（side 0 的伤害法术打它）。
	var old_t := et_add_dummy(sim, 1, 4, sim.BF_ROW, 8)
	# 新控制者（side 1）可重选的敌方目标：side 0 的单位。
	var new_t := et_add_dummy(sim, 0, 0, sim.BF_ROW, 8)
	sim.recompute_control()
	sim.spell_chain = [_spell_item(int(old_t["uid"]))]
	sim._chain_seq = 1
	sim.power_pool[1] = {"any": 1}
	sim.ps[1]["rune_field"] = []
	sim.sync_rune_counters(1)
	return {"sim": sim, "old": old_t, "new": new_t}


func _mk_multi() -> Dictionary:
	var sim: Variant = et_mk()
	sim.phase = "MAIN"
	sim.side = 0
	sim.winner = -1
	sim.ui_reactions = true
	sim.mode = "hotseat"
	var a := et_add_dummy(sim, 1, 0, sim.BF_ROW, 8)
	var b := et_add_dummy(sim, 1, 1, sim.BF_ROW, 8)
	var c := et_add_dummy(sim, 0, 2, sim.DEPLOY[0], 8)
	sim.recompute_control()
	sim.spell_chain = [_spell_item_multi([int(a["uid"]), int(b["uid"])])]
	sim._chain_seq = 1
	sim.power_pool[1] = {"any": 1}
	sim.ps[1]["rune_field"] = []
	sim.sync_rune_counters(1)
	return {"sim": sim, "a": a, "b": b, "c": c}


func _pay(sim: Variant) -> bool:
	return sim.resolve_target_index(1, 0)


## 在 plan 选项里找 (group, uid, pos) 对应的下标。
func _plan_idx(sim: Variant, group: int, uid: int, pos: int = -1) -> int:
	var opts: Array = sim.pending_choice_options(1)
	for i in range(opts.size()):
		var o: Dictionary = opts[i]
		if int(o.get("group", -2)) == group \
				and int(o.get("uid", -2)) == uid \
				and int(o.get("pos", -2)) == pos:
			return i
	return -1


func _drop_unit(sim: Variant, uid: int) -> void:
	var keep: Array = []
	for u in sim.units:
		if int((u as Dictionary).get("uid", -1)) != uid:
			keep.append(u)
	sim.units = keep


func _advance(sim: Variant) -> void:
	var guard := 0
	while guard < 20 and (not sim.pending_counter.is_empty() \
			or not sim.spell_chain.is_empty()):
		guard += 1
		if not sim.pending_counter.is_empty():
			sim.decline_counter(int(sim.pending_counter.get("actor", 0)))
		elif not sim.spell_chain.is_empty():
			sim._chain_tick()


func run() -> void:
	# ---- A. 支付 [A] → plan 窗口；改选新目标后按新目标结算 ----
	var ctx: Dictionary = _mk()
	var sim: Variant = ctx["sim"]
	var old_uid := int((ctx["old"] as Dictionary)["uid"])
	var new_uid := int((ctx["new"] as Dictionary)["uid"])
	sim._resolve_counter_item(_mirror_item())
	check(String(sim.pending_target.get("kind", "")) == "steal_pay",
		"A1 人类应先看到支付 [A] 确认页（实际 %s）" %
		String(sim.pending_target.get("kind", "")))
	check(int((sim.power_pool[1] as Dictionary).get("any", 0)) == 1,
		"A2 未确认前不得自动支付符能")
	check(_pay(sim), "A3 应能确认支付 [A]")
	check(String(sim.pending_target.get("kind", "")) == "steal_retarget_plan",
		"A4 支付后应挂起完整重选 plan（实际 %s）" %
		String(sim.pending_target.get("kind", "")))
	var opts0: Array = sim.pending_choice_options(1)
	check(not opts0.is_empty()
		and String((opts0[0] as Dictionary).get("label", "")).begins_with("完成重选"),
		"A5 第一项应是「完成重选（保持其余原有选择）」")
	var group0: Dictionary = (sim.pending_target.get("groups", []) as Array)[0]
	check(int(group0.get("current", -2)) == old_uid,
		"A6 plan 应保留原目标作为当前值")
	var idx_new := _plan_idx(sim, 0, new_uid)
	check(idx_new > 0, "A7 应提供改选新目标的选项")
	check(sim.resolve_target_index(1, idx_new), "A8 应能改选新目标")
	check(int(((sim.pending_target.get("groups", []) as Array)[0] as Dictionary)
		.get("current", -1)) == new_uid, "A9 槽位应记录新目标")
	check(sim.resolve_target_index(1, 0), "A10 应能完成重选")
	check(int((sim.spell_chain[0] as Dictionary).get("target_uid", -1)) == new_uid,
		"A11 链项目标应更新为新目标")
	check(int((sim.spell_chain[0] as Dictionary).get("prechain_target", -1)) == new_uid,
		"A12 预选目标字段应同步")
	_advance(sim)
	check(sim.spell_chain.is_empty(), "A13 被夺取的法术应正常结算")
	var new_live: Dictionary = sim.unit_by_id(new_uid)
	check(not new_live.is_empty() and int(new_live.get("damage", 0)) == 5,
		"A14 伤害应结算到重选后的目标（承伤 %d）" %
		(int(new_live.get("damage", 0)) if not new_live.is_empty() else -1))
	var old_live: Dictionary = sim.unit_by_id(old_uid)
	check(not old_live.is_empty() and int(old_live.get("damage", 0)) == 0,
		"A15 原目标不应再受伤")

	# ---- B. 也可以不重选：直接完成，保持现有选择 ----
	var ctx2: Dictionary = _mk()
	var sim2: Variant = ctx2["sim"]
	var old_uid2 := int((ctx2["old"] as Dictionary)["uid"])
	sim2._resolve_counter_item(_mirror_item())
	check(_pay(sim2), "B1 人类先确认支付 [A]")
	check(sim2.resolve_target_index(1, 0), "B2 应能直接完成（不重选）")
	check(int((sim2.spell_chain[0] as Dictionary).get("target_uid", -1)) == old_uid2,
		"B3 不重选时目标应保持原样")
	check(sim2.pending_target.is_empty(), "B4 选择后待决应清空")

	# ---- C. 未重选的选择仍须合法：旧目标离场 → 不能直接完成 ----
	var ctx3: Dictionary = _mk()
	var sim3: Variant = ctx3["sim"]
	var old_uid3 := int((ctx3["old"] as Dictionary)["uid"])
	var new_uid3 := int((ctx3["new"] as Dictionary)["uid"])
	sim3._resolve_counter_item(_mirror_item())
	check(_pay(sim3), "C1 确认支付")
	_drop_unit(sim3, old_uid3)
	check(not sim3.resolve_target_index(1, 0),
		"C2 旧目标已离场 → 直接完成应被拒绝")
	check(String(sim3.pending_target.get("kind", "")) == "steal_retarget_plan",
		"C3 被拒绝后 plan 应保持打开")
	check(not sim3.resolve_target_index(1, 999),
		"C4 非法下标应被拒绝")
	var idx_new3 := _plan_idx(sim3, 0, new_uid3)
	check(idx_new3 > 0, "C5 仍应能改选合法目标")
	check(sim3.resolve_target_index(1, idx_new3), "C6 改选合法目标成功")
	check(sim3.resolve_target_index(1, 0), "C7 改选后才能完成")
	check(int((sim3.spell_chain[0] as Dictionary).get("target_uid", -1)) == new_uid3,
		"C8 链项目标应为新目标")

	# ---- D. 多目标部分重选：只改第 1 发，第 2 发保持 ----
	var ctx4: Dictionary = _mk_multi()
	var sim4: Variant = ctx4["sim"]
	var a_uid := int((ctx4["a"] as Dictionary)["uid"])
	var b_uid := int((ctx4["b"] as Dictionary)["uid"])
	var c_uid := int((ctx4["c"] as Dictionary)["uid"])
	sim4._resolve_counter_item(_mirror_item())
	check(_pay(sim4), "D1 确认支付")
	check(String(sim4.pending_target.get("kind", "")) == "steal_retarget_plan",
		"D2 多段法术也应进入 plan")
	var g_multi: Dictionary = (sim4.pending_target.get("groups", []) as Array)[0]
	check(bool(g_multi.get("multi", false)), "D3 多段应标记为 multi 槽")
	check((g_multi.get("current", []) as Array) == [a_uid, b_uid],
		"D4 多段当前目标应保留原两段")
	var idx_m := _plan_idx(sim4, 0, c_uid, 0)
	check(idx_m > 0, "D5 应提供「第 1 发 → C」选项")
	check(sim4.resolve_target_index(1, idx_m), "D6 改第 1 发成功")
	check(sim4.resolve_target_index(1, 0), "D7 完成部分重选")
	var pe4: Dictionary = sim4.spell_chain[0].get("prechain_extra", {})
	check((pe4.get("chosen", []) as Array) == [c_uid, b_uid],
		"D8 chosen 应为 [C, B]（第 2 发保持原目标）")
	_advance(sim4)
	var a_live: Dictionary = sim4.unit_by_id(a_uid)
	var b_live: Dictionary = sim4.unit_by_id(b_uid)
	var c_live: Dictionary = sim4.unit_by_id(c_uid)
	check(int(c_live.get("damage", 0)) == 3,
		"D9 新第 1 发目标应受 3 伤（实际 %d）" %
		int(c_live.get("damage", 0)))
	check(int(b_live.get("damage", 0)) == 3,
		"D10 未重选的第 2 发应保持并受 3 伤（实际 %d）" %
		int(b_live.get("damage", 0)))
	check(int(a_live.get("damage", 0)) == 0,
		"D11 被替换掉的旧第 1 发不应受伤（实际 %d）" %
		int(a_live.get("damage", 0)))

	finish("verify_soul_mirror_retarget")