extends SceneTree
const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
var args: Dictionary = {}
func _a(n: String, d: String) -> String: return String(args.get(n, d))
func _find(recs: Array, k: String) -> Dictionary:
	for r in recs:
		if String((r as Dictionary).get("name","")).find(k) >= 0: return r
	return {}
func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var t := String(a).trim_prefix("--"); var eq := t.find("=")
		if eq > 0: args[t.substr(0, eq)] = t.substr(eq + 1)
	var base: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	var recs: Array = DeckStore.decks_for_all()
	var da: Dictionary = _find(recs, _a("a", "刀锋"))
	var db: Dictionary = _find(recs, _a("b", "诡术"))
	var bundle: Dictionary = DeckStore.legend_bundle(base, String(da["legend"]), String(da["hero"]), "wild")
	var sim: Variant = SIM.new(bundle, int(_a("seed","5000")), {"mode":"AI","format":"wild","ai_strength":"normal",
		"deck": da["deck"], "runes": da["runes"], "sideboard": da["sideboard"],
		"opp_deck": db["deck"], "opp_runes": db["runes"], "opp_sideboard": db["sideboard"],
		"opp_hero_id": String(db["hero"]),
		"opp_legend_id": String(db["legend"])})
	sim.ui_reactions = true
	sim.ai_both_sides = true
	sim.new_game(true)
	var f := FileAccess.open("user://trace.log", FileAccess.WRITE)
	f.store_line("start"); f.flush()
	var guard := 0
	while int(sim.winner) == -1 and guard < 400:
		guard += 1
		f.store_line("STEP %d ph=%s side=%d turn=%d chain=%d pendC=%s pendT=%s pendD=%s win=%d" % [
			guard, String(sim.phase), int(sim.side), int(sim.turn), sim.spell_chain.size(),
			str(sim.pending_counter.get("actor", -1)), str(sim.pending_target.get("kind", "")),
			str(sim.pending_discard.get("count", -1)), int(sim.winner)])
		f.flush()
		if not sim.pending_target.is_empty() or not sim.pending_discard.is_empty() \
				or not sim.pending_peek.is_empty() or not sim.pending_extra_cost.is_empty():
			sim._auto_resolve_pending()
			continue
		if not sim.pending_counter.is_empty():
			var who := int(sim.pending_counter.get("actor", -1))
			f.store_line("  cycle actor=%d" % who); f.flush()
			if who >= 0: sim._ai_cycle_decide(who)
			else: sim.pending_counter = {}
			continue
		if String(sim.phase) != "MAIN":
			sim.end_turn(); continue
		var sd: int = int(sim.side)
		var a: Dictionary = sim.plan_action(sd)
		f.store_line("  action=%s" % JSON.stringify(a)); f.flush()
		var kind: String = sim.apply_action(a)
		if kind == "end" and int(sim.side) == sd and int(sim.winner) == -1:
			sim.end_turn()
	f.store_line("END winner=%d guard=%d" % [int(sim.winner), guard]); f.close()
	print("TRACE done, see user://trace.log")
	quit(0)
