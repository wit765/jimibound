extends SceneTree
## 诊断：自对弈驱动（selfplay.gd）里「第一个 MAIN 回合到底归谁」，
## 以及后手额外符文的归属，和 first_side 的关系。

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")


func _run(first: int) -> void:
	var bundle: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	var recs: Array = DeckStore.decks_for_all()
	var d: Dictionary = {}
	for r in recs:
		if String((r as Dictionary).get("name", "")).find("虚空遁地兽") >= 0:
			d = r as Dictionary
			break
	var custom := {
		"mode": "AI", "format": "wild", "ai_strength": "normal",
		"deck": d.get("deck", []), "runes": d.get("runes", []),
		"sideboard": d.get("sideboard", []),
		"opp_deck": d.get("deck", []), "opp_runes": d.get("runes", []),
		"opp_hero_id": String(d.get("hero", "")),
		"opp_legend": "虚空遁地兽", "opp_legend_id": String(d.get("legend", "")),
		"opp_sideboard": d.get("sideboard", []),
		"first_side": first,
	}
	var sim: Variant = SIM.new(bundle, 12345, custom)
	sim.ui_reactions = true
	sim.ai_both_sides = true
	sim.new_game(true)
	print("first=%d  new_game 后: phase=%s side=%d first_side=%d own_turns=%s" % [
		first, sim.phase, int(sim.side), int(sim.first_side), str(sim.own_turns)])
	var steps := 0
	while String(sim.phase) != "MAIN" and steps < 4:
		sim.end_turn()
		steps += 1
		print("  end_turn#%d → phase=%s side=%d own_turns=%s" % [
			steps, sim.phase, int(sim.side), str(sim.own_turns)])
	print("  第一个 MAIN 回合: side=%d turn=%d 手牌=%d/%d 符文区=%d/%d" % [
		int(sim.side), int(sim.turn),
		(sim.ps[0]["hand"] as Array).size(), (sim.ps[1]["hand"] as Array).size(),
		(sim.ps[0]["rune_field"] as Array).size(), (sim.ps[1]["rune_field"] as Array).size()])


func _init() -> void:
	_run(0)
	_run(1)
	quit(0)