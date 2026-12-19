extends SceneTree
## 批量生成本机 AI vs AI 对局 → riftbound-replay JSON，供 ReplayInsights 试探。
## 与 tests/sim_ai_vs_ai.gd 同驱动方式，但额外记录每步快照并写出战报。
##
## godot --headless --path . --script res://tools/gen_local_replays.gd -- \
##   --games=12 --out-dir=reports/local_games --seed-base=900000

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const MatchReport := preload("res://scripts/MatchReport.gd")

var args: Dictionary = {}
var _bundle: Dictionary = {}


func _a(n: String, d: String) -> String:
	return String(args.get(n, d))


func _find(recs: Array, k: String) -> Dictionary:
	for r in recs:
		if String((r as Dictionary).get("name", "")).find(k) >= 0:
			return r as Dictionary
	return {}


func _snap(sim: Variant, snaps: Array) -> void:
	var sig := String(sim.snapshot_signature())
	if not snaps.is_empty() and String((snaps.back() as Dictionary).get("sig", "")) == sig:
		return
	var li := (sim.battle_log as Array).size()
	var label := ""
	if li > 0:
		label = String(((sim.battle_log[li - 1] as Dictionary).get("m", "")))
	snaps.append({
		"seq": snaps.size(),
		"turn": int(sim.turn),
		"side": int(sim.side),
		"phase": String(sim.phase),
		"label": label,
		"log_index": li,
		"rng_state": int(sim.rng.state),
		"state": sim.capture_snapshot(),
		"sig": sig,
	})


func _run_one(seed: int, da: Dictionary, db: Dictionary) -> Dictionary:
	if _bundle.is_empty():
		_bundle = CARDDB.bundle_of(DeckStore.ALL_POOL)
	var setup := {
		"mode": "AI", "format": "wild", "ai_strength": "normal",
		"deck": da["deck"], "runes": da["runes"], "sideboard": da["sideboard"],
		"hero_id": String(da["hero"]), "legend_id": String(da["legend"]),
		"opp_deck": db["deck"], "opp_runes": db["runes"], "opp_sideboard": db["sideboard"],
		"opp_hero_id": String(db["hero"]), "opp_legend_id": String(db["legend"]),
	}
	var selector := {
		"hero_id": String(da["hero"]), "legend_id": String(da["legend"]),
	}
	var sim: Variant = SIM.new(_bundle, seed, setup)
	sim.ui_reactions = true
	sim.ai_both_sides = true
	sim.new_game(true)
	var snaps: Array = []
	_snap(sim, snaps)
	var guard := 0
	while int(sim.winner) == -1 and guard < 3000:
		guard += 1
		if not sim.pending_target.is_empty() or not sim.pending_discard.is_empty() \
				or not sim.pending_peek.is_empty() or not sim.pending_extra_cost.is_empty():
			sim._auto_resolve_pending()
			_snap(sim, snaps)
			continue
		if not sim.pending_counter.is_empty():
			var who := int(sim.pending_counter.get("actor", -1))
			if who >= 0:
				sim._ai_cycle_decide(who)
			else:
				sim.pending_counter = {}
			_snap(sim, snaps)
			continue
		if String(sim.phase) != "MAIN":
			sim.end_turn()
			_snap(sim, snaps)
			continue
		var side: int = int(sim.side)
		var act: Dictionary = sim.plan_action(side)
		var kind := String(sim.apply_action(act))
		_snap(sim, snaps)
		if kind == "end" and int(sim.side) == side and int(sim.winner) == -1:
			sim.end_turn()
			_snap(sim, snaps)
	_snap(sim, snaps)
	var data := MatchReport.build(sim, seed, selector, setup,
		[String(da["name"]), String(db["name"])], snaps)
	return data


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var t := String(a).trim_prefix("--")
		var eq := t.find("=")
		if eq > 0:
			args[t.substr(0, eq)] = t.substr(eq + 1)
	var n := int(_a("games", "12"))
	var out_dir := _a("out-dir", "reports/local_games")
	var seed_base := int(_a("seed-base", "900000"))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://" + out_dir))
	var recs: Array = DeckStore.decks_for_all()
	# 用几套不同卡组交叉对打，增加局面多样性
	var pool: Array = recs.duplicate()
	var names: Array = []
	for d in pool:
		names.append(String((d as Dictionary).get("name", "?")))
	if pool.size() < 2:
		printerr("可用卡组不足：", pool.size())
		quit(2)
		return
	print("POOL ", pool.size(), " decks: ", str(names))
	for i in range(n):
		var da: Dictionary = pool[i % pool.size()]
		var db: Dictionary = pool[(i * 3 + 1) % pool.size()]
		var seed := seed_base + i * 7919
		var data: Dictionary = await _run_one(seed, da, db)
		var fname := "%s/local_%02d.json" % [out_dir, i + 1]
		var f := FileAccess.open("res://" + fname, FileAccess.WRITE)
		if f == null:
			printerr("写失败 ", fname)
			continue
		f.store_string(JSON.stringify(data, "  "))
		f.close()
		var m: Dictionary = data["meta"]
		print("GEN %s winner=%d score=%s turns=%d snaps=%d" % [
			fname, int(m["winner"]), str(m["score"]), int(m["turns"]),
			(data["snapshots"] as Array).size()])
	quit(0)
