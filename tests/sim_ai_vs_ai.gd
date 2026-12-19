extends SceneTree
## 第 19 批：AI vs AI 自动对局可行性原型（卡组胜率推演基础设施）。
## godot --headless --path . --script res://tests/sim_ai_vs_ai.gd
##
## 口径：双方都用引擎内置 AI（plan_action/apply_action 对称驱动，无 UI 渲染），
## 跑 N 局计时，输出每局耗时 / 胜率分布 / 平均回合数，用于评估
## 「用引擎蒙特卡洛推演卡组强度」的速度与成本。

var fails: Array = []


func _run_one_game(gi: int) -> Dictionary:
	var packed: PackedScene = load("res://scenes/Battle.tscn")
	var inst: Control = packed.instantiate()
	root.add_child(inst)
	await process_frame
	await process_frame
	inst._skip_mulligan()
	var sim: Variant = inst.sim
	# 无头对局由测试脚本驱动双方：不能把 side0 当「真人」挂起弹窗/待决。
	sim.ai_both_sides = true
	var steps := 0
	var guard := 0
	while int(sim.winner) == -1 and guard < 4000:
		guard += 1
		steps += 1
		var side: int = int(sim.side)
		if String(sim.phase) != "MAIN":
			# 非主阶段（AI 模式下由引擎自动推进）；兜底：结束回合
			sim.end_turn()
			continue
		var a: Dictionary = sim.plan_action(side)
		var kind: String = sim.apply_action(a)
		if kind == "end":
			# end_turn 已在 apply_action 内部调用；若回合未切（被打断）则再推一次
			if int(sim.side) == side and int(sim.winner) == -1:
				sim.end_turn()
	var out := {
		"winner": int(sim.winner),
		"turn": int(sim.turn),
		"steps": steps,
		"score0": int((sim.ps[0] as Dictionary)["score"]),
		"score1": int((sim.ps[1] as Dictionary)["score"]),
	}
	inst.queue_free()
	return out


func _init() -> void:
	var n_games := 20
	var t_all := Time.get_ticks_usec()
	var wins := [0, 0, 0]  # [side0, side1, 平/未分]
	var turns := []
	var steps := []
	for gi in range(n_games):
		var t0 := Time.get_ticks_usec()
		var r: Dictionary = await _run_one_game(gi)
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		turns.append(int(r["turn"]))
		steps.append(int(r["steps"]))
		if int(r["winner"]) == 0:
			wins[0] += 1
		elif int(r["winner"]) == 1:
			wins[1] += 1
		else:
			wins[2] += 1
		print("局 %02d: 胜者=%d 比分 %d:%d 回合=%s 步数=%s 耗时=%.1f ms" % [
			gi + 1, int(r["winner"]), int(r["score0"]), int(r["score1"]),
			int(r["turn"]), int(r["steps"]), ms])
	var total_ms := (Time.get_ticks_usec() - t_all) / 1000.0
	var per_game := total_ms / n_games
	var avg_turn := 0.0
	for t in turns:
		avg_turn += t
	avg_turn /= n_games
	var avg_steps := 0.0
	for s2 in steps:
		avg_steps += s2
	avg_steps /= n_games
	print("")
	print("=== 汇总（%d 局） ===" % n_games)
	print("side0 胜 %d / side1 胜 %d / 未分 %d" % [wins[0], wins[1], wins[2]])
	print("平均回合数 %.1f · 平均步数 %.0f" % [avg_turn, avg_steps])
	print("单局平均 %.1f ms → 每千局 ≈ %.1f 分钟" % [per_game, per_game * 1000.0 / 60000.0])
	print("SIM DONE")
	quit(0)
