extends "res://tests/EffectTestBase.gd"
## FAQ 49（VEN-177 雷克顿 - 蛮荒巨兽）：「当我的战力变为 10 或以上时，强化我」
##   要求此前低于 10 的跨阈值事件。
##   · 11 战力被解除强化 → 被「敲诈」-1 到 10：不算「变为 10 或以上」→ 不强化。
##   · 9 → 10：跨过阈值 → 强化。
## 运行：
##   godot --headless --path . --script res://tests/verify_reksai_crossing.gd

const RENEKTON := "ven-177-166"


func _mighty(sim: Variant, u: Dictionary) -> int:
	return sim._eff_might(u)


func run() -> void:
	var sim: Variant = et_mk()
	var u := et_add_unit(sim, RENEKTON, 0, 0, sim.DEPLOY[0])
	check(int(u.get("card", {}).get("might", 0)) == 4, "A 雷克顿印刷战力应为 4")

	# ---------- A 11 → 解除强化 → 10：不触发 ----------
	# 进场基线（4，低于 10）
	sim._scan_self_empower_units()
	check(not sim.is_empowered(u), "A 4 战力时不应强化")
	# 4 → 11：跨阈值，强化
	u["buff_s"] = 7
	check(_mighty(sim, u) == 11, "A 应先把雷克顿加到 11（实际 %d）" % _mighty(sim, u))
	sim._scan_self_empower_units()
	check(sim.is_empowered(u), "A 4→11 跨过 10 应强化")
	# 黑心商人解除强化
	u["empowered"] = 0
	sim._scan_self_empower_units()
	check(not sim.is_empowered(u), "A 解除强化后应为未强化")
	# 「敲诈」-1：11 → 10；此前已 ≥10，不构成跨阈值
	u["buff_s"] = 6
	check(_mighty(sim, u) == 10, "A 敲诈 -1 后应为 10（实际 %d）" % _mighty(sim, u))
	sim._scan_self_empower_units()
	check(not sim.is_empowered(u), "A 11→10 不满足「此前低于 10」→ 不应强化")

	# ---------- B 9 → 10：触发 ----------
	var v := et_add_unit(sim, RENEKTON, 0, 1, sim.DEPLOY[0])
	sim._scan_self_empower_units()
	check(not sim.is_empowered(v), "B 4 战力基线时不应强化")
	v["buff_s"] = 5   # 4 + 5 = 9
	check(_mighty(sim, v) == 9, "B 应先把雷克顿加到 9（实际 %d）" % _mighty(sim, v))
	sim._scan_self_empower_units()
	check(not sim.is_empowered(v), "B 9 战力仍未到 10 → 不强化")
	v["buff_s"] = 6   # 4 + 6 = 10
	sim._scan_self_empower_units()
	check(sim.is_empowered(v), "B 9→10 跨过阈值 → 应强化")

	finish("verify_reksai_crossing")