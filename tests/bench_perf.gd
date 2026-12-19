extends SceneTree
## 第 18 批：性能微基准（收尾清单·性能项）。
## godot --headless --path . --script res://tests/bench_perf.gd
##
## 口径：满盘局面（双方各铺 12 个真实单位 + 满编符文），高频调用引擎热点函数，
## 用 Time.get_ticks_usec 计时，输出「每千次耗时」供与后续优化对比。

const CardDB := preload("res://scripts/CardDB.gd")

var fails: Array = []


func _fill_board(inst: Control) -> void:
	var sim: Variant = inst.sim
	# 收集可打出的单位卡（按名字去重，凑满双方 12+12）
	var seen := {}
	var pool: Array = []
	var cards: Array = (CardDB.bundle_of("ogn").get("game", {}) as Dictionary).get("cards", [])
	for c in cards:
		var cd: Dictionary = c
		var ts: Array = cd.get("types", [])
		if not ts.has("Unit"):
			continue
		var nm := String(cd.get("name", ""))
		if nm == "" or seen.has(nm):
			continue
		seen[nm] = true
		pool.append(cd)
		if pool.size() >= 48:
			break
	# 铺满战场：直接用战场行常量（首回合无主战场，open_bf_cells 会返回空）
	var bf_row: int = int(sim.BF_ROW)
	var cols: Array = [0, 1, 2, 4, 5, 6]
	var n := 0
	for s in range(2):
		var placed: int = 0
		for col in cols:
			if placed >= 12 or n >= pool.size():
				break
			var cd: Dictionary = pool[n]
			n += 1
			(sim.units as Array).append({
				"uid": int(sim.uid_seq), "cid": String(cd.get("id", "")),
				"side": s, "col": col,
				"row": bf_row,
				"exhausted": false, "damage": 0, "buff_s": 0,
				"move_count": 0, "immune": false, "card": cd, "empowered": 0,
			})
			sim.uid_seq += 1
			placed += 1
	sim.recompute_control()


func _bench(name: String, iters: int, fn: Callable) -> float:
	var t0 := Time.get_ticks_usec()
	for i in range(iters):
		fn.call(i)
	var us := Time.get_ticks_usec() - t0
	print("%s: %d 次，共 %d ms，每千次 %.2f ms" % [name, iters, us / 1000,
		float(us) / float(iters) * 1000.0 / 1000.0])
	return us


func _init() -> void:
	var packed: PackedScene = load("res://scenes/Battle.tscn")
	var inst: Control = packed.instantiate()
	root.add_child(inst)
	await process_frame
	await process_frame
	inst._skip_mulligan()
	await process_frame
	_fill_board(inst)
	var sim: Variant = inst.sim

	var n_units: int = (sim.units as Array).size()
	print("=== 满盘局面：units=%d ===" % n_units)

	_bench("recompute_control", 2000, func(_i: int) -> void: sim.recompute_control())

	var all_units: Array = (sim.units as Array).duplicate()
	_bench("_eff_might(全场)", 2000, func(i: int) -> void:
		var u: Dictionary = all_units[i % all_units.size()]
		sim._eff_might(u))

	_bench("reachable(每单位)", 300, func(i: int) -> void:
		var u: Dictionary = all_units[i % all_units.size()]
		sim.reachable(int(u["uid"])))

	# 手牌打出校验（AI 决策的常见开销）
	var hand: Array = (sim.ps[0]["hand"] as Array)
	if not hand.is_empty():
		var cid0 := ""
		var h0: Variant = hand[0]
		if typeof(h0) == TYPE_DICTIONARY:
			cid0 = String((h0 as Dictionary).get("id", ""))
		else:
			cid0 = String(h0)
		if cid0 != "":
			_bench("play_block_reason", 2000, func(_i: int) -> void:
				sim.play_block_reason(0, cid0))

	# UI 全量刷新（真实交互里每次操作都跑一次）
	await process_frame
	_bench("UI render()", 20, func(_i: int) -> void: inst.render())

	# render() 分段：找 27ms 里的大头
	var parts := {
		"_render_hud": inst._render_hud,
		"_render_runes": inst._render_runes,
		"_render_board": inst._render_board,
		"_render_hand": inst._render_hand,
		"_refresh_interaction": inst._refresh_interaction,
		"_refresh_counter_panel": inst._refresh_counter_panel,
	}
	for pname in parts.keys():
		var fn: Callable = parts[pname]
		var t0p := Time.get_ticks_usec()
		for i in range(10):
			fn.call()
		var usp := Time.get_ticks_usec() - t0p
		print("  render.%s: %.2f ms/次" % [pname, usp / 10.0 / 1000.0])

	# 一帧真实耗时（含渲染树布局）
	var t0 := Time.get_ticks_usec()
	for i in range(10):
		inst.render()
		await process_frame
	var per_frame := (Time.get_ticks_usec() - t0) / 10.0
	print("render()+process_frame 平均: %.2f ms/帧" % (per_frame / 1000.0))

	print("BENCH DONE units=%d" % n_units)
	quit(0)
