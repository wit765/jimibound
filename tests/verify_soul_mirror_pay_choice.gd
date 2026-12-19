extends "res://tests/EffectTestBase.gd"
## FAQ 24/25（VEN 灵魂折镜）：人类支付 [A] 必须手动确认，不能「付得起就自动付」；
## 不支付走「否则无效化」（已强化梅尔可阻止）；AI/无头路径仍按旧口径自动支付。
## godot --headless --path . --script res://tests/verify_soul_mirror_pay_choice.gd

const SPELL := "ogn-252-298"    # 单体 5 伤
const MIRROR := "ven-152-166"
const MEL := "ven-069a-166"


func _spell_item(side: int) -> Dictionary:
	return {"side": side, "cid": SPELL, "timing": "normal", "seq": 0,
		"confirmed": true, "resolving": false, "confirm_side": side,
		"via": "play_spell", "echo": false, "paid_energy": 5,
		"trashed": true, "energy": 5, "power": 0,
		"counter": false, "counter_target_seq": -1, "target_uid": -1}


func _mirror_item(side: int) -> Dictionary:
	return {"side": side, "cid": MIRROR, "timing": "reaction", "seq": 1,
		"confirmed": true, "resolving": false, "confirm_side": side,
		"via": "play_spell", "echo": false, "paid_energy": 1,
		"trashed": true, "energy": 1, "power": 1,
		"counter": true, "counter_target_seq": 0, "target_uid": -1}


func _mk(ui: bool, mel_side1: bool = false) -> Variant:
	var sim: Variant = et_mk()
	sim.phase = "MAIN"
	sim.side = 0
	sim.winner = -1
	sim.ui_reactions = ui
	sim.mode = "hotseat"
	if mel_side1:
		var mel := et_add_unit(sim, MEL, 1, 4, sim.DEPLOY[1])
		mel["empowered"] = 1
	sim.spell_chain = [_spell_item(1)]
	sim._chain_seq = 1
	sim.ps[1]["trash"] = [SPELL]   # 正常打出时已进原施法者废牌堆
	sim.power_pool[0] = {"any": 1}
	sim.ps[0]["rune_field"] = []
	sim.sync_rune_counters(0)
	return sim


func _resign(sim: Variant, side: int) -> void:
	# 支付页出现后选「不支付」；若还有重选窗口则保持原选择。
	var guard := 0
	while guard < 8 and not sim.pending_target.is_empty():
		guard += 1
		var kind := String(sim.pending_target.get("kind", ""))
		if kind == "steal_pay":
			sim.resolve_target_index(side, 1)
		elif kind == "steal_retarget_plan":
			sim.resolve_target_index(side, 0)
		elif kind == "steal_retarget":
			sim.resolve_target_index(side,
				(sim.pending_target.get("options", []) as Array).size())
		else:
			break


func run() -> void:
	# ---- A 人类：先弹支付确认页，未确认前不扣符能 ----
	var sim: Variant = _mk(true)
	sim._resolve_counter_item(_mirror_item(0))
	check(String(sim.pending_target.get("kind", "")) == "steal_pay",
		"A1 人类应先看到支付 [A] 确认页（实际 %s）" %
		String(sim.pending_target.get("kind", "")))
	check(int((sim.power_pool[0] as Dictionary).get("any", 0)) == 1,
		"A2 未确认前不得自动支付符能")
	check(int((sim.spell_chain[0] as Dictionary).get("side", -1)) == 1,
		"A3 未确认前控制权不应变化")
	var pay_opts: Array = sim.pending_choice_options(0)
	check(pay_opts.size() == 2, "A4 支付页应有「支付 / 不支付」两个选项")
	check(String((pay_opts[0] as Dictionary).get("type", "")) == "steal_pay",
		"A5 选项应走 steal_pay 动作（实际 %s）" %
		String((pay_opts[0] as Dictionary).get("type", "")))

	# ---- B 不支付 → 否则无效化 ----
	check(sim.resolve_target_index(0, 1), "B1 应能选择不支付")
	check(int((sim.power_pool[0] as Dictionary).get("any", 0)) == 1,
		"B2 不支付时符能不应被扣")
	check(sim.spell_chain.is_empty(), "B3 不支付应走「否则无效化」")
	check(sim.last_cast_countered, "B4 应标记为被反制")
	check((sim.ps[1]["trash"] as Array).has(SPELL), "B5 法术进入原施法者废牌堆")

	# ---- C 支付 → 夺取控制权并进入重选目标 ----
	var sim2: Variant = _mk(true)
	sim2._resolve_counter_item(_mirror_item(0))
	check(sim2.resolve_target_index(0, 0), "C1 应能确认支付 [A]")
	check(int((sim2.power_pool[0] as Dictionary).get("any", 0)) == 0,
		"C2 确认后应支付 1 点符能")
	check(int((sim2.spell_chain[0] as Dictionary).get("side", -1)) == 0,
		"C3 控制权应转给灵魂折镜的施放者")
	check(not sim2.last_cast_countered, "C4 获得控制权不等于无效化")
	check(int(sim2._spell_owner_override.get(SPELL, -1)) == 1,
		"C5 所有权仍属于原施法者")
	_resign(sim2, 0)
	check(sim2.pending_target.is_empty(), "C6 重选窗口应能保持原选择并关闭")

	# ---- D 已强化梅尔 + 不支付 → 不无效化，也不夺权 ----
	var sim3: Variant = _mk(true, true)
	sim3._resolve_counter_item(_mirror_item(0))
	check(String(sim3.pending_target.get("kind", "")) == "steal_pay",
		"D1 梅尔在场也应询问是否支付 [A]")
	_resign(sim3, 0)
	check(sim3.spell_chain.size() == 1, "D2 梅尔应阻止「否则无效化」")
	check(int((sim3.spell_chain[0] as Dictionary).get("side", -1)) == 1,
		"D3 未支付时不应改变控制权")
	check(not sim3.last_cast_countered, "D4 梅尔在场不标记为被反制")

	# ---- E 支付页点「取消待决」= 不支付（不能让法术卡在半空）----
	var sim5: Variant = _mk(true)
	sim5._resolve_counter_item(_mirror_item(0))
	check(String(sim5.pending_target.get("kind", "")) == "steal_pay",
		"E1 取消前应有支付页")
	sim5.cancel_target(0)
	check(sim5.pending_target.is_empty(), "E2 取消支付页后待决应清空")
	check(sim5.spell_chain.is_empty() and sim5.last_cast_countered,
		"E3 取消 = 不支付 → 按「否则无效化」收尾")

	# ---- F AI / 无头：保持自动支付（不弹人类支付页）----
	var sim4: Variant = _mk(false)
	sim4._resolve_counter_item(_mirror_item(0))
	check(sim4.pending_target.is_empty() or
		String(sim4.pending_target.get("kind", "")) != "steal_pay",
		"F1 AI/无头路径不应挂人类支付页")
	check(int((sim4.power_pool[0] as Dictionary).get("any", 0)) == 0,
		"F2 AI/无头路径应自动支付")
	check(int((sim4.spell_chain[0] as Dictionary).get("side", -1)) == 0,
		"F3 AI/无头路径应获得控制权")

	finish("verify_soul_mirror_pay_choice")