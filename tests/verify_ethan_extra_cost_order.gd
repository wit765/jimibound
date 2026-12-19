extends "res://tests/EffectTestBase.gd"
## 回归：厄塔汗 unl-170 的额外费用支付顺序。
##
## 官方 FAQ（规则 357.1 / 357.2）：
##   支付费用时先付法力/符能，再付「摧毁一名友方单位」这类非标准额外费用。
##   因此不能用「铁铠冥魂」放逐本次被厄塔汗摧毁的那名单位来协助支付符能 ——
##   付符能时该单位还在场上，尚未进入废牌堆。
##
## 本测试：
##   · 摧毁友方「诺克萨斯新兵」（4 法力 / 0 符能）作为额外费用；
##   · 断言厄塔汗实际只付 6 法力（10-4）与 3 符能；
##   · 断言符能支付战报出现在「摧毁友方」战报之前（先付法力/符能）；
##   · 断言铁铠冥魂限定符能没有从该单位获得（rad_restricted_power 仍为 0），
##     该单位进入废牌堆而不是被放逐。
##
## godot --headless --path . --script res://tests/verify_ethan_extra_cost_order.gd

const ETHAN := "unl-170-219"     # 厄塔汗：可选摧毁友方 → 按其费用减费
const RECRUIT := "ogn-012-298"   # 诺克萨斯新兵：4 法力 / 0 符能
const MORDE := "rad-170-167"     # 铁铠冥魂
const COLD := "ogn-208-298"      # 冷血贵族：通用 extra_cost.destroy_friendly（强制）


var _log_lines: Array = []


func _on_log(line: String, _kind: String) -> void:
	_log_lines.append(line)


func _last_index(needle: String) -> int:
	for i in range(_log_lines.size() - 1, -1, -1):
		if String(_log_lines[i]).find(needle) >= 0:
			return i
	return -1


func run() -> void:
	var sim: Variant = et_mk()
	sim.legend = {"id": MORDE, "name": "铁铠冥魂", "description": ""}
	sim.legend_effect = "legend_rad_170_167"
	# 友方单位：只有这一个合法牺牲候选。
	var victim: Dictionary = et_add_unit(sim, RECRUIT, 0, 0, sim.DEPLOY[0])
	var victim_uid: int = int(victim["uid"])
	# 法力池充足（减费后需 6）；用 3 枚休眠 order 符文付符能，
	# 休眠符文被回收不会再产法力，便于断言法力池净变化。
	sim.mana_pool[0] = 10
	var rf: Array = []
	for _i in range(4):
		rf.append({"domain": "order", "exhausted": true})
	sim.ps[0]["rune_field"] = rf
	sim.sync_rune_counters(0)
	var hand: Array = sim.ps[0]["hand"]
	hand.append(ETHAN)
	var hi: int = hand.size() - 1

	_log_lines.clear()
	sim.logged.connect(_on_log)
	var power_before: int = int(sim.stat_power_paid)
	var ok: bool = sim.play_card(hi, 0)
	sim.logged.disconnect(_on_log)

	check(ok, "A1 厄塔汗成功打出")
	check(sim.unit_by_id(victim_uid).is_empty(),
		"A2 额外费用摧毁了所选友方单位")
	check((sim.ps[0]["trash"] as Array).has(RECRUIT),
		"A2 被摧毁的单位进入废牌堆")
	check(not (sim.banished[0] as Array).has(RECRUIT),
		"A2 该单位未被铁铠冥魂放逐")
	check(int(sim.mana_pool[0]) == 4,
		"A3 法力按其 4 费减免：10 → 6（池剩 %d）" % int(sim.mana_pool[0]))
	check(int(sim.stat_power_paid) - power_before == 3,
		"A3 符能费用仍为 3（实际支付 %d）" % [int(sim.stat_power_paid) - power_before])
	check(int(sim.rad_restricted_power[0]) == 0,
		"A4 未从被摧毁单位获得铁铠冥魂限定符能")
	var ethan: Dictionary = {}
	for u in sim.units:
		if int(u.get("side", -1)) == 0 and String(u.get("cid", "")) == ETHAN:
			ethan = u
			break
	check(not ethan.is_empty(), "A5 厄塔汗已进场")

	# 官方顺序：先付法力/符能（回收符文的战报），再摧毁额外费用单位。
	var pay_idx: int = _last_index("回收符文支付符能")
	var destroy_idx: int = _last_index("摧毁友方")
	check(pay_idx >= 0, "B1 应记录到符能支付战报")
	check(destroy_idx >= 0, "B2 应记录到额外费用摧毁战报")
	check(pay_idx >= 0 and destroy_idx >= 0 and pay_idx < destroy_idx,
		"B3 先付法力/符能，再付「摧毁友方单位」额外费用（支付 idx=%d，摧毁 idx=%d）" % [
			pay_idx, destroy_idx])

	# ---------- C. 通用 extra_cost.destroy_friendly 同样先付款再摧毁 ----------
	var sim2: Variant = et_mk()
	sim2.mana_pool[0] = 4
	var victim2: Dictionary = et_add_unit(sim2, RECRUIT, 0, 0, sim2.DEPLOY[0])
	var victim2_uid: int = int(victim2["uid"])
	sim2.ps[0]["hand"] = [COLD]
	_log_lines.clear()
	sim2.logged.connect(_on_log)
	var ok2: bool = sim2.play_card(0, 0)
	sim2.logged.disconnect(_on_log)
	check(ok2, "C1 冷血贵族成功打出")
	check(sim2.unit_by_id(victim2_uid).is_empty(),
		"C2 通用额外费用摧毁了所选友方单位")
	check((sim2.ps[0]["trash"] as Array).has(RECRUIT),
		"C2 被摧毁的单位进入废牌堆")
	check(int(sim2.mana_pool[0]) == 0,
		"C3 4 法力应先付清（池剩 %d）" % int(sim2.mana_pool[0]))
	var pay_idx2: int = _last_index("资源池：支付 4 法力")
	var destroy_idx2: int = _last_index("摧毁友方")
	check(pay_idx2 >= 0, "C4 应记录到法力支付战报")
	check(destroy_idx2 >= 0, "C5 应记录到额外费用摧毁战报")
	check(pay_idx2 >= 0 and destroy_idx2 >= 0 and pay_idx2 < destroy_idx2,
		"C6 通用路径也必须先付法力/符能，再摧毁（支付 idx=%d，摧毁 idx=%d）" % [
			pay_idx2, destroy_idx2])

	finish("verify_ethan_extra_cost_order")