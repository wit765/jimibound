extends "res://tests/EffectTestBase.gd"
## FAQ 51：帝国谕令的延迟触发摧毁单位时，不朽凤凰应正常触发。
##   * 延迟触发记录来源法术（ogn-221）与拥有者；
##   * 摧毁责任归该触发，生成该触发的法术也被视为同源；
##   * 凤凰在废牌堆、符能付得起 → 正常 offer（人类确认）。
## godot --headless --path . --script res://tests/verify_imperial_decree_phoenix.gd

const DECREE := "ogn-221-298"
const PHOENIX := "ogn-037-298"


func run() -> void:
	var sim: Variant = et_mk("hotseat")
	sim.ui_reactions = true
	sim.phase = "MAIN"
	sim.side = 0
	var victim := et_add_unit(sim, "ogn-001-298", 1, 0, sim.DEPLOY[1])
	# 凤凰在废牌堆；支付 [1]+[C]（fury）。
	sim.ps[0]["trash"] = [PHOENIX]
	sim.ps[0]["rune_field"] = [
		{"domain": "fury", "exhausted": false},
		{"domain": "fury", "exhausted": false},
		{"domain": "fury", "exhausted": false},
	]
	sim.damage_destroys_turn = sim.turn
	sim.damage_destroys_side = 0
	sim.damage_destroys_src = DECREE

	check(sim._decree_trigger_destroy(victim), "1 非致命伤害应把摧毁触发放入结算链")
	check(sim.spell_chain.size() == 1, "2 结算链上应只有这一条帝国谕令触发")
	var payload: Dictionary = (sim.spell_chain.back() as Dictionary).get("payload", {})
	check(String(payload.get("src_cid", "")) == DECREE,
		"3 触发应记录来源法术（帝国谕令）")
	check(int(payload.get("owner", -1)) == 0, "4 触发应记录拥有者")
	check(int(payload.get("victim_uid", -1)) == int(victim["uid"]),
		"5 触发应记录被摧毁单位")
	sim._resolve_all_chain_now()
	check(sim.unit_by_id(int(victim["uid"])).is_empty(), "6 触发结算后目标应被摧毁")
	check((sim.ps[0]["trash"] as Array).has(PHOENIX), "7 凤凰仍应在废牌堆中等待打出")
	check(String(sim.pending_target.get("kind", "")) == "choice",
		"8 三条件满足时应正常 offer 不朽凤凰")
	var acts: Array = sim.pending_target.get("option_actions", [])
	var pick := -1
	for i in range(acts.size()):
		if String((acts[i] as Dictionary).get("type", "")) == "phoenix_play":
			pick = i
			break
	check(pick >= 0, "9 offer 中应有「打出凤凰」选项")
	if pick >= 0:
		sim.resolve_target_index(0, pick)
	check(not (sim.ps[0]["trash"] as Array).has(PHOENIX), "10 凤凰应离开废牌堆")
	var ph := {}
	for u in sim.units:
		if String(u.get("cid", "")) == PHOENIX:
			ph = u
			break
	check(not ph.is_empty() and int(ph.get("side", -1)) == 0, "11 凤凰应被打出到己方基地")

	finish("verify_imperial_decree_phoenix")