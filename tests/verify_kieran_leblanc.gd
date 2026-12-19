extends "res://tests/EffectTestBase.gd"
## 基兰·时间法师（UNL-086/219）+ 诡术妖姬传奇（UNL-235/219）回归（FAQ 650）：
##   1. 基兰的替换效果「你打出的指示物 → 改为打出该指示物及其复制体」
##      每侧每回合限一次（按每位玩家的回合重置）。
##   2. 诡术妖姬把指示物变为基兰复制体后，妖姬的内嵌式复制触发只在
##      指示物打出结算之后生效；不会因为复制体「又成为基兰」而再次产生
##      指示物打出事件 → 不无限循环。
## 运行：
##   godot --headless --path . --script res://tests/verify_kieran_leblanc.gd

const ZILEAN := "unl-086-219"
const LEBLANC_LEGEND := "unl-235-219"


func _token_count(sim: Variant, side: int) -> int:
	var n := 0
	for u in sim.units:
		if int((u as Dictionary)["side"]) == side \
				and bool((u as Dictionary).get("is_token", false)):
			n += 1
	return n


func run() -> void:
	# ---------- A 基兰：每侧每回合一次 ----------
	var sim: Variant = et_mk()
	sim.phase = "MAIN"
	sim.side = 0
	sim.winner = -1
	sim.ps[0]["deck"] = ["ogn-001-298", "ogn-002-298"]
	sim.ps[1]["deck"] = ["ogn-001-298", "ogn-002-298"]
	et_add_unit(sim, ZILEAN, 0, 0, sim.BF_ROW)
	et_add_unit(sim, ZILEAN, 1, 4, sim.BF_ROW)

	var n0: int = sim.units.size()
	sim._spawn_token(0, 1, "映像", {}, true)
	check(sim.units.size() == n0 + 2,
		"A 基兰在场时首次打出指示物应改为打出指示物 + 复制体")
	check(bool(sim.token_copy_used[0]), "A 侧 0 本回合应记为已使用")
	var n1: int = sim.units.size()
	sim._spawn_token(0, 1, "映像", {}, true)
	check(sim.units.size() == n1 + 1,
		"A 同一回合第二次打出指示物 → 只打出本体（每回合一次）")

	# 侧 1 的「每回合一次」独立计算。
	var n2: int = sim.units.size()
	sim._spawn_token(1, 1, "映像", {}, true)
	check(sim.units.size() == n2 + 2,
		"A 对手侧首次打出指示物也应额外获得复制体（每侧独立）")
	check(bool(sim.token_copy_used[1]), "A 侧 1 本回合应记为已使用")

	# 新回合重置后可以再次复制。
	sim.start_turn(0)
	check(not bool(sim.token_copy_used[0]), "A 新回合开始应重置侧 0 的基兰次数")
	var n3: int = sim.units.size()
	sim._spawn_token(0, 1, "映像", {}, true)
	check(sim.units.size() == n3 + 2,
		"A 新回合首次打出指示物 → 应再次获得复制体")

	# ---------- B 诡术妖姬复制基兰：内嵌触发在指示物打出后生效且不循环 ----------
	var sim2: Variant = et_mk()
	sim2.phase = "MAIN"
	sim2.side = 0
	sim2.winner = -1
	sim2.ui_reactions = false
	sim2.legend = {"id": LEBLANC_LEGEND, "name": "诡术妖姬", "description": ""}
	sim2.legend_ready[0] = true
	sim2.ps[0]["hand"] = ["ogn-001-298"]   # spawn_mirror 的弃牌费用
	var zilean := et_add_unit(sim2, ZILEAN, 0, 0, sim2.BF_ROW)
	var before: int = sim2.units.size()
	sim2._legend_run_ops(0, [{"op": "spawn_mirror"}], {"bf": 0})
	check(not sim2.pending_discard.is_empty(),
		"B 妖姬应先把「弃 1 张手牌」挂为费用")
	# 0[S]「映像」打出时基兰的替换效果生效 → 本体 + 复制体，共 2 名指示物。
	check(sim2.units.size() == before + 2,
		"B 基兰的替换效果应在映像打出时产生一名复制体")
	check(bool(sim2.token_copy_used[0]), "B 基兰本回合次数应用掉")
	var mirror_uid := int(sim2._pending_mirror.get("uid", -1))
	check(mirror_uid >= 0, "B 妖姬应记录待复制的那名映像")
	var mirror: Dictionary = sim2.unit_by_id(mirror_uid)
	check(String(mirror.get("copied_from", "")) == "",
		"B 指示物打出结算前，妖姬的内嵌复制尚未生效（仍不是基兰）")

	# 支付弃牌费用 → 这时才结算「映像变为该处另一名单位的复制体」。
	sim2.resolve_discard(0, [0])
	check(String(mirror.get("copied_from", "")) == ZILEAN,
		"B 弃牌后映像应变为基兰的复制体")
	check(int((mirror.get("card", {}) as Dictionary).get("might", 0)) == 5,
		"B 基兰复制体应继承基兰的 5[S]")
	check(bool(mirror.get("fleeting", false)), "B 妖姬复制体应获得 [瞬息]")

	# 不无限：复制体虽然「成为基兰」，但不会再触发一次指示物打出事件。
	var n_units: int = sim2.units.size()
	for i in range(3):
		sim2._token_copy_once(0, mirror)
	check(sim2.units.size() == n_units,
		"B 变为基兰复制体不应再产生指示物/复制体（不无限循环）")
	check(int(sim2.unit_by_id(mirror_uid).get("uid", -1)) == mirror_uid,
		"B 同一映像仍是同一个游戏物体")

	finish("verify_kieran_leblanc")