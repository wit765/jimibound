extends SceneTree
## 临时基准：DecisionInterface.observe/options 在真实中局上的单次成本。

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const DI := preload("res://scripts/DecisionInterface.gd")


func _init() -> void:
	var base: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	var recs: Array = DeckStore.decks_for_all()
	var da: Dictionary = recs[0]
	var db: Dictionary = recs[1]
	var bundle: Dictionary = DeckStore.legend_bundle(base, String(da.get("legend", "")),
		String(da.get("hero", "")), "wild")
	var custom := {
		"mode": "AI", "format": "wild", "ai_strength": "normal",
		"deck": da.get("deck", []), "runes": da.get("runes", []),
		"sideboard": da.get("sideboard", []),
		"opp_deck": db.get("deck", []), "opp_runes": db.get("runes", []),
		"opp_hero_id": String(db.get("hero", "")),
		"opp_legend": String(DeckStore.legend_by_id(bundle, String(db.get("legend", ""))).get("name", "")),
		"opp_legend_id": String(db.get("legend", "")),
		"opp_sideboard": db.get("sideboard", []),
		"first_side": 0,
		"opp_legend_effect": String(DeckStore.legend_by_id(bundle, String(db.get("legend", ""))).get("effect_id", "")),
	}
	var sim: Variant = SIM.new(bundle, 424242, custom)
	sim.ui_reactions = true
	sim.ai_both_sides = true
	sim.log_enabled = false
	sim.fx_enabled = false
	sim.new_game(true)
	sim.stalemate_limit = 20
	sim.force_attack_after = 8
	var guard := 0
	while int(sim.winner) == -1 and guard < 6:
		guard += 1
		if not sim.pending_target.is_empty() or not sim.pending_discard.is_empty() \
				or not sim.pending_peek.is_empty() or not sim.pending_extra_cost.is_empty():
			sim._auto_resolve_pending()
			continue
		if not sim.pending_counter.is_empty():
			sim.pending_counter = {}
			continue
		var sd: int = int(sim.side)
		if String(sim.phase) == "MULLIGAN":
			sim.auto_mulligan(0)
			sim.auto_mulligan(1)
			sim.finish_mulligan()
			continue
		if String(sim.phase) != "MAIN":
			sim.end_turn()
			continue
		sim.apply_action(sim.plan_action(sd))
	var n := 100
	var t0 := Time.get_ticks_usec()
	for i in range(n):
		DI.observe(sim, int(sim.side))
	var t1 := Time.get_ticks_usec()
	for i in range(n):
		DI.options(sim, int(sim.side))
	var t2 := Time.get_ticks_usec()
	print("DI_BENCH observe=%.3f ms  options=%.3f ms" % [
		float(t1 - t0) / 1000.0 / n, float(t2 - t1) / 1000.0 / n])
	quit(0)