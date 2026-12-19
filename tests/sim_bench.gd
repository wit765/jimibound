extends SceneTree
## 第 20 批：胜率推演基础设施——纯 headless 分片对局器（无 UI / 战报落盘 / 多进程并行）。
##
## 单进程用法：
##   godot --headless --path . --script res://tests/sim_bench.gd \
##     -- --games=40 --shard=0/1 --pool=OGN --out=res://reports
## 并行用法（外层起 K 个进程分片，各自写 shard_k.json，最后汇总）：
##   godot --headless ... -- --games=40 --shard=0/4 --out=res://reports
##   ...（shard=1/4, 2/4, 3/4）
##   python tools/aggregate_reports.py res://reports  ← 或直接看汇总输出
##
## 参数：
##   --games=N    本分片要跑的对局数（默认 20）
##   --shard=k/K  分片编号（默认 0/1；seed = 基准 + 全局序号，跨分片不重复）
##   --pool=xxx   卡池 id（默认 ogn）
##   --out=路径   战报输出目录（默认 res://reports）
##   --reports=0  只出汇总不出每局战报（默认 1 = 落盘）
##
## 每局产出：
##   reports/g<全局序号>.json  结构化战报（sim.lines 全量 + 终局摘要）
##   reports/g<全局序号>.txt   人类可读战报
##   reports/shard<k>.json     本分片汇总（逐局结果 + 耗时）

const BattleSim := preload("res://scripts/BattleSim.gd")
const CardDB := preload("res://scripts/CardDB.gd")

const SEED_BASE := 20261110

var args := {"games": 20, "shard_k": 0, "shard_n": 1, "pool": "OGN",
	"out": "res://reports", "reports": 1}


func _parse_args() -> void:
	for raw in OS.get_cmdline_user_args():
		var s := String(raw).trim_prefix("--")
		var kv := s.split("=", true, 1)
		if kv.size() != 2:
			continue
		match kv[0]:
			"games":
				args["games"] = maxi(1, int(kv[1]))
			"shard":
				var ks := kv[1].split("/")
				args["shard_k"] = int(ks[0]) if ks.size() > 0 else 0
				args["shard_n"] = int(ks[1]) if ks.size() > 1 else 1
			"pool":
				args["pool"] = kv[1]
			"out":
				args["out"] = kv[1]
			"reports":
				args["reports"] = int(kv[1])


func _run_one_game(gi: int, sim_seed: int) -> Dictionary:
	var bundle: Dictionary = CardDB.bundle_of(String(args["pool"]))
	var sim: Variant = BattleSim.new(bundle, sim_seed, {"mode": "AI"})
	sim.new_game()
	sim.auto_mulligan(0)
	sim.auto_mulligan(1)
	sim.finish_mulligan()
	var steps := 0
	var guard := 0
	while int(sim.winner) == -1 and guard < 4000:
		guard += 1
		steps += 1
		var side: int = int(sim.side)
		if String(sim.phase) != "MAIN":
			sim.end_turn()
			continue
		var a: Dictionary = sim.plan_action(side)
		var kind: String = sim.apply_action(a)
		if kind == "end" and int(sim.side) == side and int(sim.winner) == -1:
			sim.end_turn()
	var summary := {
		"game": gi, "seed": sim_seed, "winner": int(sim.winner),
		"turn": int(sim.turn), "steps": steps,
		"score0": int((sim.ps[0] as Dictionary)["score"]),
		"score1": int((sim.ps[1] as Dictionary)["score"]),
		"showdowns": int(sim.stat_showdowns), "conquers": int(sim.stat_conquers),
	}
	if int(args["reports"]) == 1:
		var lines: Array = sim.lines
		var logs: Array = []
		for l in lines:
			logs.append("[%s] %s" % [String((l as Dictionary)["t"]), String((l as Dictionary)["m"])])
		var rep := {
			"summary": summary,
			"log": logs,
		}
		var jf := FileAccess.open("%s/g%d.json" % [args["out"], gi], FileAccess.WRITE)
		if jf != null:
			jf.store_string(JSON.stringify(rep, "  "))
		var tf := FileAccess.open("%s/g%d.txt" % [args["out"], gi], FileAccess.WRITE)
		if tf != null:
			var p0: Dictionary = sim.ps[0]
			var p1: Dictionary = sim.ps[1]
			tf.store_string("对局 #%d · seed=%d\n胜者：%s · 比分 %d:%d · 回合 %d · 步数 %d\n%s\n" % [
				gi, sim_seed, "side0" if int(sim.winner) == 0 else "side1",
				int(summary["score0"]), int(summary["score1"]), int(summary["turn"]), steps,
				"=" .repeat(40)])
			for line in logs:
				tf.store_string(line + "\n")
	return summary


func _init() -> void:
	_parse_args()
	var k: int = args["shard_k"]
	var nshard: int = args["shard_n"]
	DirAccess.make_dir_recursive_absolute(String(args["out"]))
	var bundle_ok: bool = CardDB.available_pools().has(String(args["pool"]))
	if not bundle_ok:
		print("BENCH ERROR: 未知卡池 %s" % args["pool"])
		quit(1)
		return
	var t_all := Time.get_ticks_usec()
	var wins := [0, 0, 0]
	var results: Array = []
	for i in range(int(args["games"])):
		var gi := k * int(args["games"]) + i  # 全局序号：分片间不重叠
		var t0 := Time.get_ticks_usec()
		var r := _run_one_game(gi, SEED_BASE + gi)
		var ms := (Time.get_ticks_usec() - t0) / 1000.0
		r["ms"] = ms
		results.append(r)
		var w := int(r["winner"])
		if w == 0 or w == 1:
			wins[w] += 1
		else:
			wins[2] += 1
	var total_ms := (Time.get_ticks_usec() - t_all) / 1000.0
	var per_game := total_ms / float(int(args["games"]))
	# 分片汇总落盘
	var shard := {
		"shard": "%d/%d" % [k, nshard], "games": results,
		"wins": wins,
		"avg_ms": per_game,
		"total_ms": total_ms,
	}
	var sf := FileAccess.open("%s/shard%d.json" % [args["out"], k], FileAccess.WRITE)
	if sf != null:
		sf.store_string(JSON.stringify(shard, "  "))
	print("shard %d/%d: %d 局，side0 胜 %d / side1 胜 %d / 未分 %d，单局 %.1f ms，共 %.1f s" % [
		k, nshard, int(args["games"]), wins[0], wins[1], wins[2], per_game, total_ms / 1000.0])
	print("BENCH DONE shard=%d" % k)
	quit(0)
