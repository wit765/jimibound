extends "res://tests/EffectTestBase.gd"
## FAQ 24（VEN）：已强化梅尔只阻止「无效化」，不阻止灵魂折镜支付 [A] 后的控制权变更；
## 未支付 [A] 时走「否则无效化」，梅尔生效则法术不被无效化。
## godot --headless --path . --script res://tests/verify_mell_soul_mirror.gd

const SPELL := "ogn-252-298"    # 单体 5 伤，方便作为被夺取的法术
const MIRROR := "ven-152-166"
const MEL := "ven-069a-166"


func _spell_item(side: int, seq: int) -> Dictionary:
	return {"side": side, "cid": SPELL, "timing": "normal", "seq": seq,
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


func _mk(mel_side0: bool, mirror_power: int) -> Variant:
	var sim: Variant = et_mk()
	sim.phase = "MAIN"
	sim.side = 0
	sim.winner = -1
	sim.ui_reactions = false     # 走 AI/无头路径：自动决定支付与重选目标
	sim.mode = "hotseat"
	if mel_side0:
		var mel := et_add_unit(sim, MEL, 0, 0, sim.DEPLOY[0])
		mel["empowered"] = 1
	sim.spell_chain = [_spell_item(0, 0)]
	sim._chain_seq = 1
	sim.ps[0]["trash"] = [SPELL]
	sim.power_pool[1] = {"any": mirror_power}
	sim.ps[1]["rune_field"] = []
	sim.sync_rune_counters(1)
	sim.last_cast_countered = false
	return sim


func _resolve_mirror(sim: Variant) -> void:
	# 模拟 340.1：反制链项已出栈，只结算效果。
	var mi: Dictionary = _mirror_item(1)
	sim._resolve_counter_item(mi)


func run() -> void:
	# ---- A. 梅尔在 + 支付 [A] → 照常获得控制权，不发生无效化 ----
	var sim: Variant = _mk(true, 1)
	_resolve_mirror(sim)
	check(sim.spell_chain.size() == 1, "A1 法术应仍在结算链")
	check(int((sim.spell_chain[0] as Dictionary).get("side", -1)) == 1,
		"A2 支付 [A] 后控制权应转给灵魂折镜的施放者")
	check(not sim.last_cast_countered, "A3 获得控制权不等于无效化")
	check(int((sim.power_pool[1] as Dictionary).get("any", 0)) == 0,
		"A4 应支付 1 点符能")
	check(int(sim._spell_owner_override.get(SPELL, -1)) == 0,
		"A5 所有权仍属于原施法者（结算后回原主牌堆）")

	# ---- B. 梅尔在 + 没有 [A] → 不无效化，也不获得控制权 ----
	var sim2: Variant = _mk(true, 0)
	_resolve_mirror(sim2)
	check(sim2.spell_chain.size() == 1, "B1 法术应仍在结算链")
	check(int((sim2.spell_chain[0] as Dictionary).get("side", -1)) == 0,
		"B2 未支付 [A] 不应改变控制权")
	check(not sim2.last_cast_countered, "B3 梅尔应阻止「否则无效化」")
	check((sim2.ps[0]["trash"] as Array).has(SPELL), "B4 法术应留在原施法者废牌堆")

	# ---- C. 没有梅尔 + 没有 [A] → 正常无效化（对照组） ----
	var sim3: Variant = _mk(false, 0)
	_resolve_mirror(sim3)
	check(sim3.spell_chain.is_empty(), "C1 无梅尔时未支付 [A] 应无效化法术")
	check(sim3.last_cast_countered, "C2 应标记为被反制")
	check((sim3.ps[0]["trash"] as Array).has(SPELL), "C3 法术进入原施法者废牌堆")

	finish("verify_mell_soul_mirror")