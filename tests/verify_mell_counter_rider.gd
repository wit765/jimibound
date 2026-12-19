extends "res://tests/EffectTestBase.gd"
## FAQ 23（VEN）：已强化「梅尔 - 奥法觉醒」让己方法术无法被无效化时，
## 对手仍可对法术打出「遗弃」；遗弃正常结算并执行 [洞察]，但「无效化」不发生，
## 目标法术不回手牌、不离开结算链，之后照常结算并进入废牌堆。
## godot --headless --path . --script res://tests/verify_mell_counter_rider.gd

const SPELL := "ogn-071-298"   # 简单无目标法术：抽 1 / 召符文
const ABANDON := "unl-131-219"
const MEL := "ven-069a-166"


func _spell_item(side: int, seq: int) -> Dictionary:
	return {"side": side, "cid": SPELL, "timing": "normal", "seq": seq,
		"confirmed": true, "resolving": false, "confirm_side": side,
		"via": "play_spell", "echo": false, "paid_energy": 1,
		"trashed": true, "energy": 1, "power": 0,
		"counter": false, "counter_target_seq": -1, "target_uid": -1}


func _counter_item(side: int, seq: int, target_seq: int) -> Dictionary:
	return {"side": side, "cid": ABANDON, "timing": "reaction", "seq": seq,
		"confirmed": true, "resolving": false, "confirm_side": side,
		"via": "play_spell", "echo": false, "paid_energy": 2,
		"trashed": true, "energy": 2, "power": 0,
		"counter": true, "counter_target_seq": target_seq, "target_uid": -1}


func _base_with_mel() -> Variant:
	var sim: Variant = et_mk()
	sim.phase = "MAIN"
	sim.side = 0
	sim.winner = -1
	sim.ui_reactions = true
	var mel := et_add_unit(sim, MEL, 0, 0, sim.DEPLOY[0])
	mel["empowered"] = 1
	sim.spell_chain = [_spell_item(0, 0), _counter_item(1, 1, 0)]
	sim._chain_seq = 2
	sim.ps[0]["trash"] = [SPELL]
	sim.ps[1]["hand"] = []
	sim.ps[1]["trash"] = []
	sim.last_cast_countered = false
	return sim


func run() -> void:
	# ---- A. 梅尔在 → 遗弃结算、洞察发生，但目标法术不被无效化 ----
	var sim: Variant = _base_with_mel()
	# 模拟 340.1：反制链项先出栈，再结算反制效果。
	var counter_a: Dictionary = sim.spell_chain[1]
	sim.spell_chain.pop_back()
	sim._resolve_counter_item(counter_a)
	check(sim.spell_chain.size() == 1, "A1 遗弃不应把目标法术移出结算链")
	check(not sim.last_cast_countered, "A2 不应标记为「被反制」")
	check(not sim.pending_peek.is_empty(), "A3 遗弃仍应结算并执行 [洞察]")
	check((sim.ps[0]["trash"] as Array).count(SPELL) == 1,
		"A4 目标法术应仍在原施法者废牌堆（只一张）")
	check((sim.ps[1]["hand"] as Array).is_empty(),
		"A5 目标法术不应返回响应对手的手牌")
	# 洞察由 side 1（遗弃的施放者）执行
	check(int(sim.pending_peek.get("side", -1)) == 1, "A6 [洞察] 应由遗弃的施放者执行")

	# 目标法术之后照常结算，仍只进一次废牌堆。
	var peek_side := int(sim.pending_peek.get("side", 1))
	sim.pending_peek = {}
	sim._resolve_chain_top()
	check(sim.spell_chain.is_empty(), "A7 目标法术应能正常结算离链")
	check((sim.ps[0]["trash"] as Array).count(SPELL) == 1,
		"A8 结算后废牌堆不应出现重复的同一张法术")
	check((sim.ps[peek_side]["hand"] as Array).is_empty(),
		"A9 目标法术不应回手牌")

	# ---- B. 没有梅尔 → 遗弃正常无效化（对照组） ----
	var sim2: Variant = et_mk()
	sim2.phase = "MAIN"
	sim2.side = 0
	sim2.winner = -1
	sim2.ui_reactions = true
	sim2.spell_chain = [_spell_item(0, 0), _counter_item(1, 1, 0)]
	sim2._chain_seq = 2
	sim2.ps[0]["trash"] = [SPELL]
	sim2.last_cast_countered = false
	var counter_b: Dictionary = sim2.spell_chain[1]
	sim2.spell_chain.pop_back()
	sim2._resolve_counter_item(counter_b)
	check(sim2.spell_chain.is_empty(), "B1 无梅尔时遗弃应无效化目标法术")
	check(sim2.last_cast_countered, "B2 应标记为「被反制」")
	check(not sim2.pending_peek.is_empty(), "B3 遗弃仍应执行 [洞察]")
	check((sim2.ps[0]["hand"] as Array).has(SPELL),
		"B4 遗弃应让目标法术返回其所属手牌")
	check((sim2.ps[0]["trash"] as Array).count(SPELL) == 0,
		"B5 返回手牌后不应留在废牌堆")

	finish("verify_mell_counter_rider")