extends SceneTree
## 诊断：挖机 vs 刀妹 对局里「星落 → 中娅 → 跳水」是否真的发生。
## godot --headless --path . --script res://tests/diag_reksai_line.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DECKSTORE := preload("res://scripts/DeckStore.gd")

var args: Dictionary = {}


func _find(recs: Array, key: String) -> Dictionary:
	for r in recs:
		if String((r as Dictionary).get("name", "")).find(key) >= 0:
			return r as Dictionary
	return {}


func _init() -> void:
	var base: Dictionary = CARDDB.bundle_of(DECKSTORE.ALL_POOL)
	var recs: Array = DECKSTORE.decks_for_all()
	var da := _find(recs, "虚空遁地兽")
	var db := _find(recs, "刀锋舞者")
	var bundle: Dictionary = DECKSTORE.legend_bundle(base, String(da.get("legend", "")),
		String(da.get("hero", "")), "wild")
	var seen := 0
	for gi in range(20):
		var custom := {
			"mode": "AI", "format": "wild", "ai_strength": "normal",
			"deck": da.get("deck", []), "runes": da.get("runes", []),
			"opp_deck": db.get("deck", []), "opp_runes": db.get("runes", []),
			"opp_hero_id": String(db.get("hero", "")),
			"opp_legend": String(DECKSTORE.legend_by_id(bundle, String(db.get("legend", ""))).get("name", "")),
			"opp_legend_id": String(db.get("legend", "")),
			"opp_legend_effect": String(DECKSTORE.legend_by_id(bundle, String(db.get("legend", ""))).get("effect_id", "")),
			"first_side": gi % 2,
		}
		var sim: Variant = SIM.new(bundle, 81000 + gi, custom)
		sim.ui_reactions = true
		sim.ai_both_sides = true
		sim.new_game(true)
		var guard := 0
		while int(sim.winner) == -1 and guard < 5000:
			guard += 1
			if not sim.pending_target.is_empty() or not sim.pending_discard.is_empty() \
					or not sim.pending_peek.is_empty() or not sim.pending_extra_cost.is_empty():
				sim._auto_resolve_pending()
				continue
			if not sim.pending_counter.is_empty():
				var who := int(sim.pending_counter.get("actor", int(sim.side)))
				if who >= 0:
					sim._ai_cycle_decide(who)
				else:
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
			var a: Dictionary = sim.plan_action(sd)
			var kind: String = sim.apply_action(a)
			if kind == "end" and int(sim.side) == sd and int(sim.winner) == -1:
				sim.end_turn()
		var lines: Array = []
		for e in (sim.battle_log as Array):
			var m := String((e as Dictionary).get("m", ""))
			if m.contains("星落") or m.contains("清理门户") or m.contains("中娅") \
					or m.contains("大鸟") or m.contains("刀妹"):
				lines.append(m)
		var has_cull := false
		for m in lines:
			var ms := String(m)
			if ms.contains("打出法术「清理门户」") or ms.contains("「清理门户」："):
				has_cull = true
				break
		if has_cull:
			seen += 1
			print("=== 局%d 先手=%d 胜者=%d 比分 %d:%d 回合=%d ===" % [
				gi, gi % 2, int(sim.winner), int(sim.ps[0]["score"]),
				int(sim.ps[1]["score"]), int(sim.turn)])
			for m in lines:
				print("  ", m)
			if seen >= 4:
				break
	print("DIAG seen_cull_games=%d" % seen)
	quit()