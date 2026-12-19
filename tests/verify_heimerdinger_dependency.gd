extends "res://tests/EffectTestBase.gd"
## 黑默丁格·博学家（OGN-111/298）复制 [T] 技能回归（FAQ 727.1.b.1）：
##   我拥有场上其他友方传奇 / 单位 / 装备的所有 [T] 技能。
##   「杰斯·未来守护者」未强化、但黑默丁格已强化时，复制来的
##   [已强化][>] [1]：让两件装备变为活跃 仍可发动——依赖条件按新来源
##   （黑默丁格自己是否已强化）判定，而不是按原来源杰斯判定。
## 运行：
##   godot --headless --path . --script res://tests/verify_heimerdinger_dependency.gd

const HEIMER := "ogn-111-298"
const JAYCE_LEGEND := "ven-149-166"
const GEAR_A := "ogn-040-298"
const GEAR_B := "sfd-009-221"


func _legend_entry(entries: Array) -> Dictionary:
	for e in entries:
		if String((e as Dictionary).get("source_kind", "")) == "legend":
			return e
	return {}


func run() -> void:
	# ---------- A 黑默丁格已强化：复制到的是「让两件装备活跃」 ----------
	var sim: Variant = et_mk()
	sim.legend = {"id": JAYCE_LEGEND, "name": "未来守护者", "description": ""}
	sim.phase = "MAIN"
	sim.side = 0
	sim.winner = -1
	sim.ps[0]["rune_field"] = [
		{"domain": "mind", "exhausted": false},
		{"domain": "mind", "exhausted": false},
	]
	var heimer := et_add_unit(sim, HEIMER, 0, 0, sim.BF_ROW)
	heimer["empowered"] = 1   # 新来源（黑默丁格）已强化
	var g1 := et_add_gear(sim, GEAR_A, 0)
	var g2 := et_add_gear(sim, GEAR_B, 0)
	g1["exhausted"] = true
	g2["exhausted"] = true
	# 原来源杰斯传奇本身未强化。
	sim.legend_empowered[0] = false

	var entries: Array = sim.unit_skill_entries(int(heimer["uid"]))
	var leg: Dictionary = _legend_entry(entries)
	check(not leg.is_empty(),
		"A 黑默丁格应复制到传奇「未来守护者」的 [T] 技能")
	var ops: Array = leg.get("ops", [])
	check(not ops.is_empty() and int((ops[0] as Dictionary).get("n", 0)) == 2,
		"A 已强化的黑默丁格 → 应复制「让两件装备活跃」（n=2，实际 %s）" % str(
			(ops[0] as Dictionary).get("n", -1) if not ops.is_empty() else "无"))
	check(not bool((leg.get("require", {}) as Dictionary).get("empowered", false)),
		"A 复制技能不应把原来源的 [已强化] 写成硬性 require")
	check(sim.unit_skill_block_reason(int(heimer["uid"]), leg) == "",
		"A 黑默丁格已强化 → 复制来的技能应可发动")

	check(sim.activate_unit(int(heimer["uid"]), 0, leg.duplicate(true)),
		"A 应以复制技能成功发动")
	check(not bool(g1.get("exhausted", true)) and not bool(g2.get("exhausted", true)),
		"A 应让两件装备都变为活跃")
	check(bool(heimer.get("exhausted", false)),
		"A 发动 [T] 后黑默丁格应横置")

	# ---------- B 对照：黑默丁格未强化 → 复制到「让一件装备活跃」 ----------
	var sim2: Variant = et_mk()
	sim2.legend = {"id": JAYCE_LEGEND, "name": "未来守护者", "description": ""}
	sim2.phase = "MAIN"
	sim2.side = 0
	sim2.winner = -1
	var heimer2 := et_add_unit(sim2, HEIMER, 0, 0, sim2.BF_ROW)
	heimer2["empowered"] = 0
	var entries2: Array = sim2.unit_skill_entries(int(heimer2["uid"]))
	var leg2: Dictionary = _legend_entry(entries2)
	var ops2: Array = leg2.get("ops", [])
	check(not ops2.is_empty() and int((ops2[0] as Dictionary).get("n", 0)) == 1,
		"B 未强化的黑默丁格 → 应复制未强化版「让一件装备活跃」（n=1）")

	# ---------- C 对照：杰斯已强化也不影响黑默丁格未强化时拿到的版本 ----------
	var sim3: Variant = et_mk()
	sim3.legend = {"id": JAYCE_LEGEND, "name": "未来守护者", "description": ""}
	sim3.phase = "MAIN"
	sim3.side = 0
	sim3.winner = -1
	var heimer3 := et_add_unit(sim3, HEIMER, 0, 0, sim3.BF_ROW)
	heimer3["empowered"] = 0
	sim3.legend_empowered[0] = true
	var leg3: Dictionary = _legend_entry(sim3.unit_skill_entries(int(heimer3["uid"])))
	var ops3: Array = leg3.get("ops", [])
	check(not ops3.is_empty() and int((ops3[0] as Dictionary).get("n", 0)) == 1,
		"C 原来源杰斯已强化不应改变复制版本（仍按黑默丁格自身判定）")

	finish("verify_heimerdinger_dependency")