extends SceneTree
## 信念头前向耗时基准（2026-12-09）
##
## 目的：量出 BeliefHead.score_deck / DI.observe 的单次耗时，决定「信念特征
## 接进策略观测」能否在训练吞吐内承受。
##
## godot --headless --path . --script res://tools/bench_belief_head.gd -- \
##   --decks=山隐之焰,标准·皎月女神 --iters=20

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const DI := preload("res://scripts/DecisionInterface.gd")
const BeliefHead := preload("res://scripts/BeliefHead.gd")
const BeliefFeatures := preload("res://scripts/BeliefFeatures.gd")


func _find(recs: Array, key: String) -> Dictionary:
	for r_v in recs:
		var r: Dictionary = r_v
		if String(r.get("name", "")).find(key) >= 0:
			return r
	return {}


func _init() -> void:
	var args: Dictionary = {}
	for a in OS.get_cmdline_user_args():
		var t := String(a).trim_prefix("--")
		var eq := t.find("=")
		if eq > 0:
			args[t.substr(0, eq)] = t.substr(eq + 1)
	var iters := maxi(1, int(args.get("iters", "20")))
	var names: Array = Array(String(args.get("decks", "山隐之焰,标准·皎月女神")).split(",", false))
	var base: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	var recs: Array = DeckStore.decks_for_all()
	print("BELIEF_BENCH active=", BeliefHead.active())
	var head: Variant = BeliefHead.instance()
	if head == null:
		print("BELIEF_BENCH no head")
		quit(1)
		return
	for name_v in names:
		var d: Dictionary = _find(recs, String(name_v))
		if d.is_empty():
			print("BELIEF_BENCH deck not found ", name_v)
			continue
		var custom := {
			"mode": "AI", "format": "normal", "ai_strength": "ppo",
			"deck": d.get("deck", []), "runes": d.get("runes", []),
			"sideboard": d.get("sideboard", []),
			"opp_deck": d.get("deck", []), "opp_runes": d.get("runes", []),
			"opp_hero_id": String(d.get("hero", "")),
			"opp_legend": String(DeckStore.legend_by_id(base,
				String(d.get("legend", ""))).get("name", "")),
			"opp_legend_id": String(d.get("legend", "")),
			"opp_sideboard": d.get("sideboard", []),
			"first_side": 0,
		}
		var sim: Variant = SIM.new(base, 424242, custom)
		sim.ui_reactions = true
		sim.ai_both_sides = true
		sim.log_enabled = false
		sim.fx_enabled = false
		sim.new_game(true)
		if String(sim.phase) == "MULLIGAN":
			sim.auto_mulligan(0)
			sim.auto_mulligan(1)
			sim.finish_mulligan()
		# observe 基准
		var t0 := Time.get_ticks_usec()
		for i in range(iters):
			DI.observe(sim, 0, [])
		var obs_us := float(Time.get_ticks_usec() - t0) / float(iters)
		# score_deck 基准
		t0 = Time.get_ticks_usec()
		var n := 0
		for i in range(iters):
			var sc: Dictionary = head.score_deck(sim, 0, 1)
			n += sc.size()
		var sc_us := float(Time.get_ticks_usec() - t0) / float(iters)
		# 特征块：第一次冷算、第二次走缓存。
		t0 = Time.get_ticks_usec()
		var f1: PackedFloat32Array = BeliefFeatures.summary(sim, 0, 1)
		var f1_us := float(Time.get_ticks_usec() - t0)
		t0 = Time.get_ticks_usec()
		var f2: PackedFloat32Array = BeliefFeatures.summary(sim, 0, 1)
		var f2_us := float(Time.get_ticks_usec() - t0)
		print("BELIEF_BENCH deck=%s observe=%.2fms score_deck=%.2fms cards=%d hand=%d feat_cold=%.2fms feat_cached=%.3fms active=%.0f" % [
			String(d.get("name", name_v)), obs_us / 1000.0, sc_us / 1000.0, n / iters,
			(sim.ps[1]["hand"] as Array).size(), f1_us / 1000.0, f2_us / 1000.0,
			f1[f1.size() - 1] if f1.size() > 0 else -1.0])
		var nz := 0
		for x in f1:
			if absf(x) > 0.0001:
				nz += 1
		print("BELIEF_BENCH feat_nonzero=%d/%d sample=%s" % [nz, f1.size(),
			str(Array(f1).slice(0, 8))])
	quit(0)