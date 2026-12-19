extends "res://tests/EffectTestBase.gd"
## FAQ 140（SFD 恶意收购）：夺取某战场唯一一名敌方单位后，必须先经过一次
## 「非战斗法术对决」，对决结束后才确立控制 / 计征服分；不能直接 try_score。
## godot --headless --path . --script res://tests/verify_takeover_spell_duel.gd

const TAKEOVER := "sfd-202-221"


func _mk() -> Dictionary:
	var sim: Variant = ET_SIM.new(ET_CARDDB.bundle_of("SFD"), 424242)
	sim.phase = "MAIN"
	sim.side = 0
	sim.winner = -1
	sim.ui_reactions = true
	sim.mode = "hotseat"
	sim.legend = {"id": "test-leg", "name": "测试传奇", "description": ""}
	sim.legend_effect = ""
	sim.own_turns = [3, 3]   # 避开「遗忘丰碑」前两回合阻止得分的战场
	# 唯一敌方单位在战场 0；该战场原本由 side 1 控制。
	var victim := et_add_dummy(sim, 1, 0, sim.BF_ROW, 3)
	sim.control[0] = 1
	sim.recompute_control()
	return {"sim": sim, "victim": victim}


func run() -> void:
	# ---- A 夺取唯一敌军 → 先入非战斗对决，未结束不计分 ----
	var ctx: Dictionary = _mk()
	var sim: Variant = ctx["sim"]
	var uid := int((ctx["victim"] as Dictionary)["uid"])
	var score_before := int(sim.ps[0]["score"])
	sim._apply_spell(0, TAKEOVER)
	check(String(sim.pending_target.get("kind", "")) == "steal_temp",
		"A1 恶意收购应挂起 steal_temp 选目标")
	check(sim.resolve_target(0, uid), "A2 应能选择唯一敌方单位")
	check(int(sim.unit_by_id(uid).get("side", -1)) == 0,
		"A3 应夺取该单位控制权")
	check(bool(sim.pending_combat_showdown.get("noncombat", false)),
		"A4 应进入非战斗法术对决（实际 %s）" % str(sim.pending_combat_showdown))
	check(int(sim.ps[0]["score"]) == score_before,
		"A5 对决结束前不得计征服分（现 %d）" % int(sim.ps[0]["score"]))
	check(not sim.spell_chain.is_empty() or not sim.pending_counter.is_empty(),
		"A6 对决应停在响应/焦点窗口，等待双方决策")

	# ---- B 双方让过 → 对决结束，确立控制并计征服分 ----
	var atk := int(sim.pending_combat_showdown.get("atk", -1))
	check(atk == 0, "B1 进入方（恶意收购方）应为对决进攻方")
	check(sim.decline_counter(atk), "B2 进入方应能让过")
	check(not sim.pending_counter.is_empty(), "B3 应轮到对手决策")
	check(sim.decline_counter(1 - atk), "B4 对手应能让过")
	check(sim.pending_combat_showdown.is_empty(), "B5 双方让过后对决应结束")
	check(int(sim.control[0]) == 0, "B6 对决结束应确立 side 0 的控制")
	check(int(sim.ps[0]["score"]) == score_before + 1,
		"B7 对决结束应计 1 分征服（现 %d）" % int(sim.ps[0]["score"]))
	check(sim.pending_battles.is_empty(), "B8 待发生队列应清空")

	# ---- C 同场仍有其他敌军 → 仍走普通战斗（非战斗对决只用于唯一敌军）----
	var sim2: Variant = ET_SIM.new(ET_CARDDB.bundle_of("SFD"), 424243)
	sim2.phase = "MAIN"
	sim2.side = 0
	sim2.winner = -1
	sim2.ui_reactions = true
	sim2.mode = "hotseat"
	sim2.legend = {"id": "test-leg", "name": "测试传奇", "description": ""}
	sim2.legend_effect = ""
	var v1 := et_add_dummy(sim2, 1, 0, sim2.BF_ROW, 2)
	et_add_dummy(sim2, 1, 0, sim2.BF_ROW, 4)
	sim2.control[0] = 1
	sim2.recompute_control()
	sim2._apply_spell(0, TAKEOVER)
	sim2.resolve_target(0, int(v1["uid"]))
	check(not bool(sim2.pending_combat_showdown.get("noncombat", false)),
		"C1 同场还有其他敌军时不应开非战斗对决")
	check(not sim2.pending_combat_showdown.is_empty(),
		"C2 应进入普通战斗对决")

	finish("verify_takeover_spell_duel")