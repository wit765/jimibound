extends "res://tests/EffectTestBase.gd"
## FAQ 65：清算人竞技场（ogn-286）据守 → 激活此处所有单位的征服效果，
## 但不实际发生征服（不得分），且「未受控制的战场」等剩余条件仍按实际判定。
##   * 卡莎（on_conquer_draw）与坏坏魄罗（on_conquer_coin）应触发；
##   * 永恩（需要未受控制战场）不应触发（此处正被据守，条件不满足）。
## godot --headless --path . --script res://tests/verify_arena_conquer_activation.gd

const ARENA := "ogn-286-298"
const KAI_SA := "ogn-039-298"     # 征服 → 抽 1
const COIN_PORO := "sfd-069-221"  # 征服 → 休眠金币
const YONE := "sfd-233-221"       # 征服未受控制战场 → 基地伤害


func run() -> void:
	var sim: Variant = et_mk()
	sim.ui_reactions = false
	sim.phase = "MAIN"
	sim.side = 0
	sim.bf_cards = [{"id": ARENA, "name": "清算人竞技场"}, {}, {}]
	sim.bf_cards[0] = {"id": ARENA, "name": "清算人竞技场"}
	et_add_unit(sim, KAI_SA, 0, 0, sim.BF_ROW)
	et_add_unit(sim, COIN_PORO, 0, 1, sim.BF_ROW)
	et_add_unit(sim, YONE, 0, 2, sim.BF_ROW)
	var foe := et_add_unit(sim, "ogn-001-298", 1, 0, sim.DEPLOY[1])
	sim.ps[0]["deck"] = ["ogn-001-298", "ogn-001-298", "ogn-001-298"]
	var hand0: int = (sim.ps[0]["hand"] as Array).size()
	var gears0: int = sim.gear_count(0)
	var score0: int = int(sim.ps[0]["score"])

	sim._bf_on_hold(0, 0, true)

	check((sim.ps[0]["hand"] as Array).size() == hand0 + 1,
		"1 卡莎的征服效果应被激活 → 抽 1 张")
	check(sim.gear_count(0) == gears0 + 1,
		"2 坏坏魄罗的征服效果应被激活 → 打出 1 个休眠金币")
	check(int(foe.get("damage", 0)) == 0,
		"3 永恩的「未受控制战场」条件不满足 → 不应造成伤害")
	check(int(sim.ps[0]["score"]) == score0,
		"4 激活征服效果不等于实际征服 → 不得分")
	check(sim.pending_target.is_empty(), "5 竞技场激活不应遗留待决")

	finish("verify_arena_conquer_activation")