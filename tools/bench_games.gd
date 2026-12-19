extends SceneTree
## 纯规则对局吞吐基准（2026-11-20，临时入口）。
##
## 条件：--headless；双方随机合法动作；不生成观测、不写 JSON、不走 TCP；
## 关闭战报/视觉队列；只跑规则状态转移。
##
## godot --headless --path . --script res://tools/bench_games.gd -- \
##   --games=100 --seed=910000
##
## 输出：完成局数、总秒数、局/秒、决策数、决策/秒、静态内存峰值。

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")

var args: Dictionary = {}
var _bundle: Dictionary = {}
var t_enum: int = 0
var t_apply: int = 0
var t_auto: int = 0
var t_end: int = 0
var t_setup: int = 0
var n_end: int = 0
var n_enum: int = 0
var n_apply: int = 0
var n_auto: int = 0


func _arg(name: String, def: String) -> String:
	return String(args.get(name, def))


func _mk(seed_v: int) -> Variant:
	# 卡池数据每局相同：只加载一次。真实训练进程也应复用同一 bundle。
	if _bundle.is_empty():
		_bundle = CARDDB.bundle_of("ALL")
	var s: Variant = SIM.new(_bundle, seed_v)
	s.ui_reactions = true          # 走完整规则（响应窗/链），只是双方都随机动作
	s.log_enabled = false
	s.fx_enabled = false
	s.might_cache_enabled = _arg("might-cache", "1") == "1"
	s.verify_might_cache = _arg("verify-might", "0") == "1"
	s.mulligan(0, [])
	s.auto_mulligan(1)
	s.finish_mulligan()
	s.phase = "MAIN"
	return s


## 非主阶段 / 待决：用引擎的自动收口，不在基准里做策略推理。
func _auto(sim: Variant) -> bool:
	if not sim.pending_target.is_empty() or not sim.pending_discard.is_empty() \
			or not sim.pending_peek.is_empty() or not sim.pending_extra_cost.is_empty():
		sim._auto_resolve_pending()
		return true
	if not sim.pending_counter.is_empty():
		# 随机合法动作基准：响应窗一律让过（不引入 AI 估值）。
		var who := int(sim.pending_counter.get("actor", int(sim.side)))
		if who >= 0:
			sim.decline_counter(who)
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


func _run_game(sim: Variant, rng: RandomNumberGenerator, max_steps: int) -> Dictionary:
	var steps := 0
	var decisions := 0
	var guard := 0
	while int(sim.winner) == -1 and guard < max_steps:
		guard += 1
		var ta := Time.get_ticks_usec()
		var was_auto := _auto(sim)
		var tb := Time.get_ticks_usec()
		t_auto += tb - ta
		n_auto += 1
		if was_auto:
			continue
		var s: int = int(sim.side)
		var te := Time.get_ticks_usec()
		var acts: Array = sim.enumerate_actions(s)
		var tf := Time.get_ticks_usec()
		t_enum += tf - te
		n_enum += 1
		if acts.is_empty():
			var t0e := Time.get_ticks_usec()
			sim.end_turn()
			t_end += Time.get_ticks_usec() - t0e
			n_end += 1
			continue
		var a: Dictionary = acts[rng.randi_range(0, acts.size() - 1)]
		var tg := Time.get_ticks_usec()
		var kind: String = sim.apply_action(a)
		t_apply += Time.get_ticks_usec() - tg
		n_apply += 1
		decisions += 1
		if kind == "end" and int(sim.side) == s and int(sim.winner) == -1:
			var t1e := Time.get_ticks_usec()
			sim.end_turn()
			t_end += Time.get_ticks_usec() - t1e
			n_end += 1
	if int(sim.winner) == -1:
		return {"ok": false, "decisions": decisions}
	return {"ok": true, "decisions": decisions}


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var t := String(a).trim_prefix("--")
		var eq := t.find("=")
		if eq > 0:
			args[t.substr(0, eq)] = t.substr(eq + 1)
	var target := maxi(1, int(_arg("games", "100")))
	var seed0 := int(_arg("seed", "910000"))
	var max_steps := maxi(1000, int(_arg("max-steps", "20000")))
	var rng := RandomNumberGenerator.new()
	rng.seed = seed0
	var done := 0
	var aborted := 0
	var decisions := 0
	var games := 0
	var t0 := Time.get_ticks_usec()
	while done < target:
		games += 1
		var tsm := Time.get_ticks_usec()
		var sim: Variant = _mk(seed0 + games)
		t_setup += Time.get_ticks_usec() - tsm
		var r := _run_game(sim, rng, max_steps)
		decisions += int(r["decisions"])
		if bool(r["ok"]):
			done += 1
		else:
			aborted += 1
			if aborted > target:
				break
	var us := Time.get_ticks_usec() - t0
	var secs := float(us) / 1000000.0
	var mem_peak := float(Performance.get_monitor(Performance.MEMORY_STATIC_MAX)) / 1048576.0
	print("BENCH_GAMES done=%d aborted=%d attempts=%d decisions=%d secs=%.3f games_per_sec=%.2f dec_per_sec=%.0f mem_peak_mb=%.1f" % [
		done, aborted, games, decisions, secs,
		float(done) / maxf(0.0001, secs), float(decisions) / maxf(0.0001, secs), mem_peak])
	print("BENCH_SPLIT auto_calls=%d auto_ms=%.1f enum_calls=%d enum_ms=%.1f apply_calls=%d apply_ms=%.1f end_calls=%d end_ms=%.1f setup_ms=%.1f other_ms=%.1f" % [
		n_auto, float(t_auto) / 1000.0, n_enum, float(t_enum) / 1000.0,
		n_apply, float(t_apply) / 1000.0, n_end, float(t_end) / 1000.0,
		float(t_setup) / 1000.0,
		secs * 1000.0 - float(t_auto + t_enum + t_apply + t_end + t_setup) / 1000.0])
	quit()