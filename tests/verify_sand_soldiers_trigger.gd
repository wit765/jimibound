extends "res://tests/EffectTestBase.gd"
## FAQ 93：沙兵现身（sfd-198）「然后进行一次」是新的内嵌触发。
##   * 第一段（每件武装打出一名黄沙士兵）结算完后，第二段才作为触发入链，
##     对手可响应；
##   * 唤醒数量由人类真实选择（0/1/2）。
## godot --headless --path . --script res://tests/verify_sand_soldiers_trigger.gd

const ARISE := "sfd-198-221"


func soldier_count(sim: Variant, active: bool) -> int:
	var n := 0
	for u in sim.units:
		if bool(u.get("is_token", false)) \
				and String((u.get("card", {}) as Dictionary).get("name", "")) == "黄沙士兵":
			if bool(u.get("exhausted", false)) != active:
				n += 1
	return n


func run() -> void:
	var sim: Variant = et_mk("hotseat")
	sim.ui_reactions = true
	sim.phase = "MAIN"
	sim.side = 0
	# 两件武装 → 第一段打出两名黄沙士兵。
	et_add_gear(sim, "ogn-001-298", 0)
	et_add_gear(sim, "ogn-001-298", 0)
	sim._apply_spell(0, ARISE)
	check(soldier_count(sim, false) == 2, "1 第一段应按装备数打出 2 名休眠黄沙士兵")
	check(sim.spell_chain.size() == 1, "2 第二段应作为新的触发入链")
	var trig: Dictionary = sim.spell_chain.back() if not sim.spell_chain.is_empty() else {}
	check(String(trig.get("trigger_kind", "")) == "sand_soldiers_ready",
		"3 链项应是「唤醒数量」触发，而不是混在第一段里")
	check(bool(trig.get("trigger", false)), "4 该链项可被对手响应")
	check(sim.pending_target.is_empty(), "5 第一段结算后、触发结算前尚不应询问唤醒数量")
	# 直接调用 _apply_spell 会留下施法本身的「已关闭」响应窗占位；真实流程
	# 中响应窗已关，触发才能询问唤醒数量。这里清掉占位再推链。
	sim.pending_counter = {}
	sim._resolve_all_chain_now()
	check(String(sim.pending_target.get("kind", "")) == "choice",
		"6 触发结算时才让人类选择唤醒数量")
	var acts: Array = sim.pending_target.get("option_actions", [])
	var pick := -1
	for i in range(acts.size()):
		if String((acts[i] as Dictionary).get("type", "")) == "sand_soldiers_ready" \
				and int((acts[i] as Dictionary).get("n", -1)) == 1:
			pick = i
			break
	check(pick >= 0, "7 选项应包含唤醒 1 名")
	if pick >= 0:
		sim.resolve_target_index(0, pick)
	check(soldier_count(sim, true) == 1 and soldier_count(sim, false) == 1,
		"8 人类选择唤醒 1 名后应恰好 1 名活跃、1 名休眠")

	finish("verify_sand_soldiers_trigger")