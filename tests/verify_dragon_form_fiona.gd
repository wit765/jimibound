extends "res://tests/EffectTestBase.gd"
## 龙之形（VEN-116/166）+「敲」诈（OGN-095/298）与菲奥娜·无上统御（SFD-180/221）
## 回归（FAQ 442）：
##   对方单位身上已有「敲」诈的 [S]-1，再打出龙之形把基础战力变为 5。
##   效果层按顺序一次性评估：特质变更层（基础战力=5）→ 数值运算层（-1），
##   不存在中间「先看到 5、再降到 4」的瞬间，所以菲奥娜不会触发。
## 运行：
##   godot --headless --path . --script res://tests/verify_dragon_form_fiona.gd

const FIONA := "sfd-180-221"
const STUPEFY := "ogn-095-298"
const DRAGON_FORM := "ven-116-166"


func _setup() -> Dictionary:
	var sim: Variant = et_mk()
	sim.phase = "MAIN"
	sim.side = 0
	sim.winner = -1
	sim.ps[0]["rune_field"] = [
		{"domain": "order", "exhausted": false},
		{"domain": "order", "exhausted": false},
		{"domain": "order", "exhausted": false},
	]
	et_add_unit(sim, FIONA, 0, 0, sim.DEPLOY[0])
	var target := et_add_dummy(sim, 0, 1, sim.DEPLOY[0], 3)
	target["exhausted"] = true
	return {"sim": sim, "target": target}


func _order_runes(sim: Variant) -> int:
	return sim.field_runes_of(0, "order")


func run() -> void:
	# ---------- A 对照：龙之形单独把 3[S] 单位变为 5[S] → 菲奥娜触发 ----------
	var a := _setup()
	var sim_a: Variant = a["sim"]
	var ta: Dictionary = a["target"]
	sim_a._apply_spell(0, DRAGON_FORM)
	check(String(sim_a.pending_target.get("kind", "")) == "set_base",
		"A 龙之形应选择一名单位设定基础战力")
	sim_a.resolve_target(0, int(ta["uid"]))
	sim_a.recompute_control()
	check(sim_a._eff_might(ta) == 5, "A 龙之形后目标应为 5[S]")
	check(not bool(ta.get("exhausted", true)),
		"A 目标变为 [强力] → 菲奥娜应支付 [C] 使其活跃")
	check(_order_runes(sim_a) == 2, "A 菲奥娜应消耗 1 枚序理符文")

	# ---------- B FAQ：先有 -1，再打出龙之形 → 最终 4[S]，不触发 ----------
	var b := _setup()
	var sim_b: Variant = b["sim"]
	var tb: Dictionary = b["target"]
	# 先结算「敲」诈的 [S]-1（模拟该单位本回合已被减益）。
	sim_b._apply_spell(0, STUPEFY)
	check(String(sim_b.pending_target.get("kind", "")) == "debuff_s",
		"B 「敲」诈应选择一名单位 [S]-1")
	sim_b.resolve_target(0, int(tb["uid"]))
	sim_b.recompute_control()
	check(sim_b._eff_might(tb) == 2, "B 减益后目标应为 2[S]")
	# 再打出龙之形：基础战力变为 5 与已有的 -1 在评估时一起生效 → 直接 4。
	sim_b._apply_spell(0, DRAGON_FORM)
	sim_b.resolve_target(0, int(tb["uid"]))
	var runes_before: int = _order_runes(sim_b)
	check(sim_b._eff_might(tb) == 4, "B 龙之形与 -1 一起结算 → 最终 4[S]")
	sim_b.recompute_control()
	check(sim_b._eff_might(tb) == 4, "B 重算后仍为 4[S]（不存在中间 5[S]）")
	check(bool(tb.get("exhausted", false)),
		"B 目标未成为 [强力] → 菲奥娜不应让其活跃")
	check(_order_runes(sim_b) == runes_before,
		"B 菲奥娜不应支付 [C]（序理符文数量不变）")
	check(int(tb.get("fiona_turn", -1)) != int(sim_b.turn),
		"B 菲奥娜不应记录本回合已触发")

	finish("verify_dragon_form_fiona")