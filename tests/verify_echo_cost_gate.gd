extends "res://tests/EffectTestBase.gd"
## FAQ 143-144（SFD-078 预时之门 + OGN-047 御衡守念）：
##   预时之门给「下一个法术」等同于其费用的 [回响]；这是**可选支付**的额外费用，
##   不是免费立即重复。御衡守念的 -2 只减一次基础费用；回响按印刷费用。
##   基础 3 + 回响 3 - 御衡守念 2 = 最终 4。
## 运行：
##   godot --headless --path . --script res://tests/verify_echo_cost_gate.gd

const GATE := "sfd-078-221"
const SPELL := "ogn-047-298"


func _setup(sim: Variant) -> void:
	sim.ps[1]["score"] = 5            # 对手距离 8 分胜利只差 3 分 → 御衡守念 -2
	sim.ps[0]["hand"] = [SPELL]
	sim.ps[0]["rune_field"] = []
	sim.mana_pool[0] = 10
	sim.next_spell_echo[0] = 1
	sim.winner = -1
	sim.phase = "MAIN"


func run() -> void:
	# ---------- A 费用口径：基础 1（3-2），回响按印刷 3，合计 4 ----------
	var sim: Variant = et_mk()
	_setup(sim)
	var ec: Dictionary = sim._echo_cost_of(SPELL, 0)
	check(int(ec.get("energy", 0)) == 3,
		"A 预时之门授予的回响应按印刷费用 3（实际 %d）" % int(ec.get("energy", 0)))
	check(sim.spell_energy_cost(0, SPELL) == 1,
		"A 御衡守念只减一次基础费用：3-2=1（实际 %d）" % sim.spell_energy_cost(0, SPELL))
	check(sim._echo_affordable(0, SPELL),
		"A 4 费应可支付（10 法力池）")
	var rf_before: int = (sim.ps[0]["rune_field"] as Array).size()
	var ok: bool = sim.play_spell(0, 0, true)
	check(ok, "A 支付回响后法术应成功打出")
	check(int(sim.mana_pool[0]) == 6,
		"A 最终费用应为 4：10 → 6（池剩 %d）" % int(sim.mana_pool[0]))
	check(int(sim.next_spell_echo[0]) == 0,
		"A 预时之门授权应在下一个法术打完后消耗")
	check((sim.ps[0]["rune_field"] as Array).size() == rf_before + 2,
		"A 支付回响应重复结算：召出 2 枚符文（实际 +%d）" % [
			(sim.ps[0]["rune_field"] as Array).size() - rf_before])

	# ---------- B 回响可选不付：只付基础 1，不重复结算 ----------
	var sim2: Variant = et_mk()
	_setup(sim2)
	var rf2_before: int = (sim2.ps[0]["rune_field"] as Array).size()
	var ok2: bool = sim2.play_spell(0, 0, false)
	check(ok2, "B 不付回响也应能普通施放")
	check(int(sim2.mana_pool[0]) == 9,
		"B 不付回响只应支付基础 1：10 → 9（池剩 %d）" % int(sim2.mana_pool[0]))
	check(int(sim2.next_spell_echo[0]) == 0,
		"B 选择不付回响时，预时之门授权也应被用掉")
	check((sim2.ps[0]["rune_field"] as Array).size() == rf2_before + 1,
		"B 不付回响不应免费重复：只召出 1 枚符文（实际 +%d）" % [
			(sim2.ps[0]["rune_field"] as Array).size() - rf2_before])

	# ---------- C 对手不近胜利时不减费（对照组） ----------
	var sim3: Variant = et_mk()
	_setup(sim3)
	sim3.ps[1]["score"] = 0
	check(sim3.spell_energy_cost(0, SPELL) == 3,
		"C 对手不近胜利时御衡守念不减费（实际 %d）" % sim3.spell_energy_cost(0, SPELL))
	check(int(sim3._echo_cost_of(SPELL, 0).get("energy", 0)) == 3,
		"C 回响费用仍按印刷 3")

	finish("verify_echo_cost_gate")