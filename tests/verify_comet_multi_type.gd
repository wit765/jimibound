extends "res://tests/EffectTestBase.gd"
## FAQ 30：彗弃置「散装机械魄罗」（单位装备：同时是单位与装备）。
## 每种类型的内嵌触发分别入链，顺序由控制者决定；不能只走 primary_type。
## godot --headless --path . --script res://tests/verify_comet_multi_type.gd

const COMET := "unl-080-219"
const PORO := "ven-058-166"


func log_index(sim: Variant, needle: String) -> int:
	for i in range(sim.lines.size()):
		if String((sim.lines[i] as Dictionary).get("m", "")).contains(needle):
			return i
	return -1


func run() -> void:
	var sim: Variant = et_mk("hotseat")
	sim.ui_reactions = true
	sim.phase = "MAIN"
	sim.side = 0
	var comet := et_add_unit(sim, COMET, 0, sim._first_bf_col(0), sim.BF_ROW)
	# 两枚休眠符文：装备分支应唤醒它们。
	sim.ps[0]["rune_field"] = [
		{"domain": "mind", "exhausted": true},
		{"domain": "mind", "exhausted": true},
	]
	sim._comet_resolve_discard(0, [PORO], int(comet["uid"]))
	check(String(sim.pending_target.get("kind", "")) == "permutation",
		"1 多类型弃牌应让控制者选择结算顺序")
	check((sim.pending_permutation.get("items", []) as Array).size() == 2,
		"2 应生成装备 / 单位两条独立的内嵌触发")
	if String(sim.pending_target.get("kind", "")) == "permutation":
		# items 顺序：装备在前、单位在后（无法术分支）。
		sim.resolve_permutation(0)
	check(sim.spell_chain.size() == 2, "3 两条触发都应入结算链")
	var kinds := {}
	for it in sim.spell_chain:
		kinds[String((it as Dictionary).get("trigger_kind", ""))] = true
	check(kinds.has("comet_discard_gear") and kinds.has("comet_discard_unit"),
		"4 链上应同时有装备与单位触发")
	sim._resolve_all_chain_now()
	var active := 0
	for r in (sim.ps[0]["rune_field"] as Array):
		if not bool((r as Dictionary).get("exhausted", true)):
			active += 1
	check(active == 2, "5 装备分支应唤醒两枚符文")
	check(int(comet.get("buff_s", 0)) == 3, "6 单位分支应让彗本回合 [S]+3")
	var i_gear := log_index(sim, "弃置了装备")
	var i_unit := log_index(sim, "弃置了单位")
	check(i_gear >= 0 and i_unit >= 0, "7 两条分支都应结算")
	check(i_gear < i_unit, "8 控制者先选的装备分支应先结算")

	finish("verify_comet_multi_type")