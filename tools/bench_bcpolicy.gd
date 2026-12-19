extends SceneTree
## BC 推理基准（纯 GDScript 前向，游戏内「标准」档实际路径）。
##
##   godot --headless --path . --script res://tools/bench_bcpolicy.gd -- \
##     [--model=res://data/policy_bc/model.json] [--n=200]
##
## 口径：加载权重一次，固定一个开局观测 + 选项集，重复 _scores()；
## 输出加载耗时与每决策毫秒。只测打分前向，不含引擎规则。

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const DI := preload("res://scripts/DecisionInterface.gd")
const BCPolicy := preload("res://scripts/BCPolicy.gd")

var args: Dictionary = {}


func _arg(name: String, def: String) -> String:
	return String(args.get(name, def))


func _find(recs: Array, key: String) -> Dictionary:
	for r in recs:
		if String((r as Dictionary).get("name", "")).find(key) >= 0:
			return r as Dictionary
	return {}


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var t := String(a).trim_prefix("--")
		var eq := t.find("=")
		if eq > 0:
			args[t.substr(0, eq)] = t.substr(eq + 1)
	var model_path := _arg("model", "res://data/policy_bc/model.json")
	var n := maxi(10, int(_arg("n", "200")))
	var t0 := Time.get_ticks_usec()
	var m: Dictionary = BCPolicy.model_at(model_path)
	var load_ms := float(Time.get_ticks_usec() - t0) / 1000.0
	if m.is_empty():
		printerr("BC_BENCH 无法加载权重：", model_path)
		quit(2)
		return
	var base: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	var recs: Array = DeckStore.decks_for_all()
	var da := _find(recs, "虚空之女")
	var db := _find(recs, "腕豪")
	if da.is_empty() or db.is_empty():
		printerr("BC_BENCH 找不到卡组")
		quit(2)
		return
	var custom := {
		"mode": "AI", "format": "wild", "ai_strength": "normal",
		"deck": da.get("deck", []), "runes": da.get("runes", []),
		"opp_deck": db.get("deck", []), "opp_runes": db.get("runes", []),
		"opp_hero_id": String(db.get("hero", "")),
		"opp_legend": String(DeckStore.legend_by_id(base,
			String(db.get("legend", ""))).get("name", "")),
		"opp_legend_id": String(db.get("legend", "")),
		"first_side": 0,
	}
	var sim: Variant = SIM.new(base, 880000, custom)
	sim.ui_reactions = true
	sim.ai_both_sides = true
	sim.log_enabled = false
	sim.fx_enabled = false
	sim.new_game(true)
	if String(sim.phase) == "MULLIGAN":
		sim.auto_mulligan(0)
		sim.auto_mulligan(1)
		sim.finish_mulligan()
	# 走到一个有代表性的主阶段局面：优先选选项数最多的观测（平均约 3.8 个）。
	var obs: Dictionary = DI.observe(sim, 0, sim.bc_history)
	var opt: Dictionary = DI.options(sim, 0, false)
	var count := int(opt.get("count", 0))
	var guard := 0
	while guard < 40 and count < 4:
		guard += 1
		if String(sim.phase) == "MAIN" and int(sim.side) == 0 and sim.pending_actor() < 0:
			var a: Dictionary = sim.plan_action(0)
			var kind: String = sim.apply_action(a)
			if kind == "end" and int(sim.side) == 0 and int(sim.winner) == -1:
				sim.end_turn()
			var o2: Dictionary = DI.options(sim, 0, false)
			if int(o2.get("count", 0)) > count:
				obs = DI.observe(sim, 0, sim.bc_history)
				opt = o2
				count = int(o2.get("count", 0))
		elif not sim.pending_target.is_empty() or not sim.pending_discard.is_empty() \
				or not sim.pending_extra_cost.is_empty() or not sim.pending_peek.is_empty():
			sim._auto_resolve_pending()
		elif not sim.pending_counter.is_empty():
			var who := int(sim.pending_counter.get("actor", int(sim.side)))
			if who >= 0:
				sim._ai_cycle_decide(who)
			else:
				sim.pending_counter = {}
		else:
			sim.end_turn()
	if count <= 0:
		printerr("BC_BENCH 找不到合法选项")
		quit(2)
		return
	# 预热，避免把首次内存分配算进均值。
	for i in range(5):
		BCPolicy._scores(m, obs, opt)
	var t1 := Time.get_ticks_usec()
	for i in range(n):
		BCPolicy._scores(m, obs, opt)
	var total_ms := float(Time.get_ticks_usec() - t1) / 1000.0
	print("BC_BENCH model=%s load_ms=%.1f options=%d n=%d ms_per=%.2f total_ms=%.1f" % [
		model_path, load_ms, count, n, total_ms / float(n), total_ms])
	quit(0)