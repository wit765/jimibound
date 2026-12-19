extends SceneTree
## 验证刀锋舞者「支付 [A] + 休眠传奇 → 该单位活跃」改为可选费用：
##   场景 A（人类侧）：以友方休眠单位为目标 → 只挂 pending_blade_ready，不自动扣费；
##                    确认支付 → 扣 1 符能 + legend_ready=false + 单位活跃。
##   场景 B（AI 侧）：战场上的休眠单位 → 按收益自动支付（无浮层）。
##   场景 C（AI 侧）：基地里战力 <3 的休眠单位 → 判定无收益，不支付。
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")


func _unit_cid(sim) -> String:
	for cid in (sim.cards as Dictionary).keys():
		var c: Dictionary = sim.cards[cid]
		if "Unit" in (c.get("types", []) as Array) and int(c.get("might", 0)) >= 3:
			return String(cid)
	return ""


func _make_unit(sim, s: int, cid: String, col: int, row: int) -> int:
	var c: Dictionary = sim.cards[cid]
	var uid: int = sim.uid_seq
	sim.uid_seq += 1
	sim.units.append({
		"uid": uid, "cid": cid, "side": s, "col": col, "row": row,
		"exhausted": true, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": c, "empowered": 0,
	})
	return uid


## 刀锋触发现在作为触发式技能入链（2026-11-17）：把链上的响应窗让过，
## 触发项结算后才会挂 pending_blade_ready（人类）或自动执行（AI）。
func _pump(sim) -> void:
	var guard := 0
	while not sim.pending_counter.is_empty() and guard < 8:
		guard += 1
		sim.decline_counter(int(sim.pending_counter.get("actor", -1)))


func _give_runes(sim, s: int, n: int) -> void:
	for k in range(n):
		var deck: Array = sim.ps[s]["rune_deck"]
		if deck.is_empty():
			return
		var rr: Dictionary = deck.pop_back()
		rr["exhausted"] = false
		(sim.ps[s]["rune_field"] as Array).append(rr)


func _init() -> void:
	var bundle: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	var sim = load("res://scripts/BattleSim.gd").new(bundle, 20261116,
		{"mode": "AI", "format": "normal", "first_side": 0})
	sim.ui_reactions = true
	sim.finish_mulligan()
	sim.legend["name"] = "刀锋舞者"
	sim.legend_name_side[1] = "刀锋舞者"
	var cid := _unit_cid(sim)
	print("unit_cid=%s" % cid)

	# ---------- A：人类侧，友方战场休眠单位 ----------
	_give_runes(sim, 0, 3)
	var u0 := _make_unit(sim, 0, cid, 1, 3)
	var r0: int = sim.ready_runes(0)
	var did_a: bool = sim.legend_trigger("target_friendly", 0, {"uid": u0, "cid": cid})
	_pump(sim)
	var pend_a: bool = not sim.pending_blade_ready.is_empty()
	var ua: Dictionary = sim.unit_by_id(u0)
	print("A: did=%s pending=%s runes=%d→%d legend_ready=%s exhausted=%s" % [
		did_a, pend_a, r0, sim.ready_runes(0), str(sim.legend_ready[0]),
		str(ua.get("exhausted", true))])
	var ok_a: bool = did_a and pend_a and sim.ready_runes(0) == r0 \
		and bool(sim.legend_ready[0]) and bool(ua.get("exhausted", true))
	# 确认支付
	sim.resolve_blade_ready(0, true)
	var ua2: Dictionary = sim.unit_by_id(u0)
	print("A2: pending=%s runes=%d legend_ready=%s exhausted=%s" % [
		not sim.pending_blade_ready.is_empty(), sim.ready_runes(0),
		str(sim.legend_ready[0]), str(ua2.get("exhausted", true))])
	var ok_a2: bool = sim.pending_blade_ready.is_empty() \
		and sim.ready_runes(0) == r0 - 1 and not bool(sim.legend_ready[0]) \
		and not bool(ua2.get("exhausted", true))
	# 恢复环境给后续场景
	sim.legend_ready[0] = true

	# ---------- B：AI 侧，战场上的休眠单位 → 自动支付 ----------
	_give_runes(sim, 1, 3)
	sim.side = 1
	var u1 := _make_unit(sim, 1, cid, 1, 3)
	var r1: int = sim.ready_runes(1)
	var did_b: bool = sim.legend_trigger("target_friendly", 1, {"uid": u1, "cid": cid})
	_pump(sim)
	var ub: Dictionary = sim.unit_by_id(u1)
	print("B: did=%s pending=%s runes=%d→%d legend_ready=%s exhausted=%s" % [
		did_b, not sim.pending_blade_ready.is_empty(), r1, sim.ready_runes(1),
		str(sim.legend_ready[1]), str(ub.get("exhausted", true))])
	var ok_b: bool = did_b and sim.pending_blade_ready.is_empty() \
		and sim.ready_runes(1) == r1 - 1 and not bool(sim.legend_ready[1]) \
		and not bool(ub.get("exhausted", true))

	# ---------- C：AI 侧，基地里战力不足 → 不支付 ----------
	sim.legend_ready[1] = true
	_give_runes(sim, 1, 2)
	var weak := ""
	for k2 in (sim.cards as Dictionary).keys():
		var c2: Dictionary = sim.cards[k2]
		if "Unit" in (c2.get("types", []) as Array) and int(c2.get("might", 0)) <= 2:
			weak = String(k2)
			break
	var u2 := _make_unit(sim, 1, weak, 1, 1)   # 敌方基地带
	var r2: int = sim.ready_runes(1)
	var did_c: bool = sim.legend_trigger("target_friendly", 1, {"uid": u2, "cid": weak})
	_pump(sim)
	print("C: weak=%s did=%s runes=%d→%d legend_ready=%s" % [
		weak, did_c, r2, sim.ready_runes(1), str(sim.legend_ready[1])])
	var ok_c: bool = sim.ready_runes(1) == r2 and bool(sim.legend_ready[1]) \
		and bool((sim.unit_by_id(u2)).get("exhausted", false))

	print("VERDICT=%s" % ("PASS" if (ok_a and ok_a2 and ok_b and ok_c) else "CHECK"))
	quit()
