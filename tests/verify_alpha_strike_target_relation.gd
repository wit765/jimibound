extends "res://tests/EffectTestBase.gd"
## 阿尔法突袭（UNL-192/219）目标关系回归（FAQ 686 / 359.3.e.3）：
##   1. 法术先选目标；目标被闪现（OGS-011/024）移回基地后仍是同一个游戏物体，
##      目标关系按 uid 持续（伤害仍落在原单位上）。
##   2. 击退（UNL-106/219）不能以该法术为目标：阿尔法突袭同时以多名友方
##      单位为多目标，即使其中两名已被移回基地，目标关系依旧存在。
## 运行：
##   godot --headless --path . --script res://tests/verify_alpha_strike_target_relation.gd

const ALPHA_STRIKE := "unl-192-219"
const FLASH := "ogs-011-024"
const REPULSE := "unl-106-219"


func _flash_pick_action(sim: Variant, uid: int) -> int:
	var acts: Array = sim.pending_target.get("option_actions", [])
	for i in range(acts.size()):
		var a: Dictionary = acts[i]
		if String(a.get("type", "")) == "move_base_own_pick" \
				and int(a.get("uid", -1)) == uid:
			return i
	return -1


func _flash_move(sim: Variant, uid: int) -> void:
	var idx := _flash_pick_action(sim, uid)
	if idx >= 0:
		sim.resolve_target_index(1, idx)


func run() -> void:
	var sim: Variant = et_mk()
	sim.phase = "MAIN"
	sim.side = 0
	sim.winner = -1
	var src := et_add_dummy(sim, 0, 0, sim.BF_ROW, 12)
	# 被阿尔法突袭选中的三名敌方（战场 B）。
	var e1 := et_add_dummy(sim, 1, 4, sim.BF_ROW, 5)
	var e2 := et_add_dummy(sim, 1, 5, sim.BF_ROW, 5)
	var e3 := et_add_dummy(sim, 1, 6, sim.BF_ROW, 5)
	# 未被选中的第四名敌方。
	var e4 := et_add_dummy(sim, 1, 0, sim.BF_ROW, 7)
	var uid1 := int(e1["uid"])
	var uid2 := int(e2["uid"])
	var uid3 := int(e3["uid"])
	var uid4 := int(e4["uid"])
	# 用字典自带的标记证明「移回基地后仍是同一个游戏物体」。
	e1["relation_marker"] = "alpha-1"
	e2["relation_marker"] = "alpha-2"

	# ---------- A 闪现：把两名已选中的目标从战场移回基地 ----------
	sim._offer_move_base_own_multi(1, FLASH, 2)
	check(String(sim.pending_target.get("kind", "")) == "choice",
		"A 闪现应让目标方选择最多两名友方移回基地")
	_flash_move(sim, uid1)
	_flash_move(sim, uid2)
	if String(sim.pending_target.get("kind", "")) == "choice":
		var acts: Array = sim.pending_target.get("option_actions", [])
		for i in range(acts.size()):
			if String((acts[i] as Dictionary).get("type", "")) == "move_base_own_done":
				sim.resolve_target_index(1, i)
				break
	var m1: Dictionary = sim.unit_by_id(uid1)
	var m2: Dictionary = sim.unit_by_id(uid2)
	check(not m1.is_empty() and not m2.is_empty(),
		"A 移回基地后目标仍应是同一游戏物体（按 uid 可查）")
	check(String(m1.get("relation_marker", "")) == "alpha-1" \
			and String(m2.get("relation_marker", "")) == "alpha-2",
		"A 同一 uid 的字典对象应保留（不是新物体）")
	check(sim.bf_of(int(m1["col"]), int(m1["row"])) == -1 \
			and sim.bf_of(int(m2["col"]), int(m2["row"])) == -1,
		"A 两名目标应已在基地")
	check(sim.bf_of(int(e3["col"]), int(e3["row"])) == 1,
		"A 未被闪现选中的第三名目标应仍在战场")

	# ---------- B 击退不能以该法术为目标 ----------
	var chain_item := {"side": 0, "cid": ALPHA_STRIKE, "energy": 3, "power": 1,
		"trigger": false}
	check(sim._counter_target_block(1, REPULSE, chain_item) != "",
		"B 击退不能反制阿尔法突袭（它同时以多名友方单位为多目标）")
	sim.spell_chain = [chain_item]
	sim.ps[1]["hand"] = [REPULSE]
	check(sim.counter_card_block(1, 0) != "",
		"B 响应窗中击退不应把阿尔法突袭列为合法目标")
	sim.spell_chain = []
	sim.ps[1]["hand"] = []

	# ---------- C 伤害关系按 uid 持续：基地中的目标仍吃分摊 ----------
	sim.pick_chain = {"side": 0, "owner": 0, "cid": ALPHA_STRIKE,
		"then": "alpha_strike", "steps": [], "step": 99,
		"choices": [int(src["uid"]), [uid1, uid2, uid3]]}
	sim._chain_finish(0)
	# 来源 12[S]；按勾选顺序 5/5/5：前两名各 5 点被摧毁，第三名吃余下 2 点。
	# 前两名已在基地，仍按原 uid 结算 → 证明目标关系随同一游戏物体持续。
	check(sim.unit_by_id(uid1).is_empty(),
		"C 已移回基地的第一名目标仍应按 uid 受到 5 点伤害并被摧毁")
	check(sim.unit_by_id(uid2).is_empty(),
		"C 已移回基地的第二名目标仍应按 uid 受到 5 点伤害并被摧毁")
	var d3: Dictionary = sim.unit_by_id(uid3)
	check(not d3.is_empty() and int(d3.get("damage", 0)) == 2,
		"C 战场上的第三名目标应受到余下 2 点伤害（实际 %d）" % int(
			d3.get("damage", 0) if not d3.is_empty() else 0))
	check(int(sim.unit_by_id(uid4).get("damage", 0)) == 0,
		"C 未被选中的第四名敌方不应受伤")

	finish("verify_alpha_strike_target_relation")