extends "res://tests/EffectTestBase.gd"
## FAQ 4（RAD-120 细心的修复师 + RAD-170 铁铠冥魂）：
##   修复师的触发式技能「从废牌堆以 [C] 费用将我打出」是替代费用；
##   铁铠冥魂放逐废牌堆单位/装备获得的限用符能可以支付这笔费用。
##   旧实现：废牌堆重播只走裸 cost，不看 rad_restricted_power。
## 运行：
##   godot --headless --path . --script res://tests/verify_repairer_morde_power.gd

const REPAIRER := "rad-120-167"


func _replay_cost(sim: Variant) -> Dictionary:
	return {"energy": 0, "power": 1,
		"domain": sim.domain_key_of(sim.cards.get(REPAIRER, {}))}


func _reset(sim: Variant) -> void:
	sim.ps[0]["trash"] = [REPAIRER]
	sim.ps[0]["rune_field"] = []
	sim.ps[0]["rune_deck"] = []
	sim.ps[0]["hand"] = []
	sim.gear[0] = []
	sim.rad_restricted_power[0] = 0
	sim.pending_trash_replay = {}
	sim.trash_replay_queue = []


func run() -> void:
	var sim: Variant = et_mk()
	sim.ai_both_sides = false

	# ---------- A 没有限用符能、也没有 [C] 符文 → 不能重播 ----------
	_reset(sim)
	var cost := _replay_cost(sim)
	check(not sim._cost_affordable(0, cost, false, false, true),
		"A 无限用符能且无 [C] 符文时，重播费用应不可支付")
	sim.request_trash_replay(0, REPAIRER, cost, "gear")
	check(sim.pending_trash_replay.is_empty(),
		"A 付不起时不应挂起重播确认")

	# ---------- B 铁铠冥魂限用符能 1 点 → 可以重播 ----------
	_reset(sim)
	sim.rad_restricted_power[0] = 1
	check(sim._cost_affordable(0, cost, false, false, true),
		"B 有限用符能 1 点时，重播费用应可支付")
	sim.request_trash_replay(0, REPAIRER, cost, "gear")
	check(not sim.pending_trash_replay.is_empty(),
		"B 付得起时应挂起「从废牌堆打出修复师」确认")
	check(sim.resolve_trash_replay(0, true), "B 确认后应执行重播")
	check((sim.ps[0]["trash"] as Array).is_empty(),
		"B 修复师应从废牌堆移除")
	var in_gear := false
	for g in (sim.gear[0] as Array):
		if String((g as Dictionary).get("cid", "")) == REPAIRER:
			in_gear = true
	check(in_gear, "B 修复师应从废牌堆进入装备区")
	check(int(sim.rad_restricted_power[0]) == 0,
		"B 限用符能应被消耗（剩余 %d）" % int(sim.rad_restricted_power[0]))

	# ---------- C 打出 7+ 费卡牌时，废牌堆里的修复师能触发 ----------
	# AI/无头路径自动决定：付得起就支付并挂起重播（这里随后手动确认）。
	_reset(sim)
	sim.ai_both_sides = true
	sim.rad_restricted_power[0] = 1
	sim._rad_hook("on_play_card_high", 0, {"energy": 7})
	check(not sim.pending_trash_replay.is_empty(),
		"C 打出 7+ 费卡牌后，废牌堆中的修复师应提供重播")
	check(String(sim.pending_trash_replay.get("cid", "")) == REPAIRER,
		"C 重播候选应为细心的修复师")
	sim.resolve_trash_replay(0, true)
	check((sim.ps[0]["trash"] as Array).is_empty(),
		"C 确认后修复师应从废牌堆打出")

	finish("verify_repairer_morde_power")