extends SceneTree
## 训练就绪层吞吐基准（2026-11-20）。
##
## 三个口径（同一份 sim / 同一批对局）：
##   1. rules   ：只跑规则 —— enumerate_actions + 随机合法动作 + apply，零观测
##   2. observe ：每步额外生成 DecisionInterface 观测 + 动作特征/掩码
##   3. train   ：observe + 一个简单线性打分器（模拟训练策略推理）
##
## godot --headless --path . --script res://tools/bench_decision.gd -- \
##   --steps=3000 --seed=20261120
##
## 埋点：Time.get_ticks_usec()；输出 µs/decision 与 decisions/s。

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DI := preload("res://scripts/DecisionInterface.gd")

var args: Dictionary = {}


func _arg(name: String, def: String) -> String:
	return String(args.get(name, def))


func _mk(seed_v: int) -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("ALL"), seed_v)
	s.ui_reactions = true
	s.log_enabled = false
	s.fx_enabled = false
	s.mulligan(0, [])
	s.auto_mulligan(1)
	s.finish_mulligan()
	s.phase = "MAIN"
	return s


## 结算非主阶段/待决；返回 true = 这一步被内部消化，不计 AR 决策。
func _auto(sim: Variant) -> bool:
	if not sim.pending_target.is_empty() or not sim.pending_discard.is_empty() \
			or not sim.pending_peek.is_empty() or not sim.pending_extra_cost.is_empty():
		sim._auto_resolve_pending()
		return true
	if not sim.pending_counter.is_empty():
		var who := int(sim.pending_counter.get("actor", int(sim.side)))
		if who >= 0:
			sim._ai_cycle_decide(who)
		else:
			sim.pending_counter = {}
		return true
	if String(sim.phase) == "MULLIGAN":
		sim.auto_mulligan(0)
		sim.auto_mulligan(1)
		sim.finish_mulligan()
		return true
	if String(sim.phase) != "MAIN":
		sim.end_turn()
		return true
	return false


func _apply(sim: Variant, s: int, a: Dictionary) -> void:
	var kind: String = sim.apply_action(a)
	if kind == "end" and int(sim.side) == s and int(sim.winner) == -1:
		sim.end_turn()


func _decide_rules(sim: Variant, rng: RandomNumberGenerator) -> void:
	var s: int = int(sim.side)
	var acts: Array = sim.enumerate_actions(s)
	if acts.is_empty():
		sim.end_turn()
		return
	_apply(sim, s, acts[rng.randi_range(0, acts.size() - 1)] as Dictionary)


func _decide_observe(sim: Variant, rng: RandomNumberGenerator) -> void:
	var s: int = int(sim.side)
	DI.observe(sim, s)
	var opt: Dictionary = DI.options(sim, s)
	var acts: Array = opt["actions"]
	if acts.is_empty():
		sim.end_turn()
		return
	_apply(sim, s, acts[rng.randi_range(0, acts.size() - 1)] as Dictionary)


func _decide_train(sim: Variant, rng: RandomNumberGenerator) -> void:
	var s: int = int(sim.side)
	DI.observe(sim, s)
	var opt: Dictionary = DI.options(sim, s)
	var feats: PackedFloat32Array = opt["features"]
	var n: int = int(opt["count"])
	if n <= 0:
		sim.end_turn()
		return
	# 简单线性头：固定伪随机权重点积（模拟一次策略前向）。
	var best := 0
	var best_v := -1e30
	for i in range(n):
		var v := 0.0
		var at := i * DI.ACTION_DIM
		for k in range(DI.ACTION_DIM):
			v += feats[at + k] * float((k * 37 + 11) % 17 - 8) * 0.01
		if v > best_v:
			best_v = v
			best = i
	_apply(sim, s, (opt["actions"] as Array)[best] as Dictionary)


func _run(label: String, steps: int, mode: String, seed_v: int) -> float:
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var sim: Variant = _mk(seed_v)
	var games := 0
	var decisions := 0
	var t0 := Time.get_ticks_usec()
	var guard := 0
	var idle := 0
	while decisions < steps and guard < steps * 8:
		guard += 1
		if int(sim.winner) != -1:
			games += 1
			sim = _mk(seed_v + games)
			idle = 0
			continue
		if _auto(sim):
			idle += 1
			# 随机动作偶尔会把响应窗滚成空转；基准里直接换局，避免污染吞吐数字。
			if idle > 300:
				games += 1
				sim = _mk(seed_v + games)
				idle = 0
			continue
		idle = 0
		match mode:
			"rules":
				_decide_rules(sim, rng)
			"observe":
				_decide_observe(sim, rng)
			_:
				_decide_train(sim, rng)
		decisions += 1
	if decisions < steps:
		print("BENCH %-8s stopped early: winner=%s phase=%s side=%s pt=%s kind=%s pc=%s chain=%s guard=%s" % [
			label, str(sim.winner), String(sim.phase), str(sim.side),
			str(sim.pending_target.size()), String(sim.pending_target.get("kind", "")),
			str(sim.pending_counter.size()), str(sim.spell_chain.size()), str(guard)])
	var us := Time.get_ticks_usec() - t0
	var per := float(us) / float(maxi(1, decisions))
	print("BENCH_RAW %-8s decisions=%d games=%d  %.1f us/dec  %.0f dec/s" % [
		label, decisions, games, per, 1000000.0 / maxf(0.001, per)])
	return per


func _median(xs: Array) -> float:
	var a: Array = xs.duplicate()
	a.sort()
	var m: int = a.size() / 2
	if a.size() % 2 == 1:
		return float(a[m])
	return (float(a[m - 1]) + float(a[m])) * 0.5


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var t := String(a).trim_prefix("--")
		var eq := t.find("=")
		if eq > 0:
			args[t.substr(0, eq)] = t.substr(eq + 1)
	Engine.physics_ticks_per_second = 240
	var steps := maxi(100, int(_arg("steps", "3000")))
	var reps := maxi(1, int(_arg("reps", "3")))
	var seed_v := int(_arg("seed", "20261120"))
	print("BENCH steps=%d reps=%d seed=%d" % [steps, reps, seed_v])
	# 预热：首轮包含脚本 JIT / 缓存填充，直接计时会显著偏高。
	_run("warm", mini(400, steps), "rules", seed_v + 5000)
	for mode in ["rules", "observe", "train"]:
		var samples: Array = []
		for r in range(reps):
			samples.append(_run(mode, steps, mode, seed_v))
		var med := _median(samples)
		print("BENCH %-8s median=%.1f us/dec  %.0f dec/s  (reps=%d)" % [
			mode, med, 1000000.0 / maxf(0.001, med), reps])
	quit()