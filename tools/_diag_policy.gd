extends SceneTree
## 诊断：学习型实际接管时的行为（不改变对局结果，只统计）：
##   · 启发式动作是否出现在 enumerate_actions 里（特征 f[30] 是否有人置 1）
##   · 学习型与启发式的选择差异率
##   · 差异时的动作类型分布
##
## godot --headless --path . --script res://tools/_diag_policy.gd -- --a=虚空之女 --b=腕豪 --games=3

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const PolicyScorer := preload("res://scripts/PolicyScorer.gd")

var args: Dictionary = {}


func _arg(n: String, d: String) -> String:
	return String(args.get(n, d))


func _find(recs: Array, k: String) -> Dictionary:
	for r in recs:
		if String((r as Dictionary).get("name", "")).find(k) >= 0:
			return r as Dictionary
	return {}


func _key(a: Dictionary) -> String:
	return "%s|%d|%d|%d|%d|%d" % [String(a.get("type", "")), int(a.get("hi", -1)),
		int(a.get("uid", -1)), int(a.get("c", -99)), int(a.get("r", -99)),
		int(a.get("col", -99))]


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var t := String(a).trim_prefix("--")
		var eq := t.find("=")
		if eq > 0:
			args[t.substr(0, eq)] = t.substr(eq + 1)
	var base: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	var recs: Array = DeckStore.decks_for_all()
	var da: Dictionary = _find(recs, _arg("a", "虚空之女"))
	var db: Dictionary = _find(recs, _arg("b", "腕豪"))
	var bundle: Dictionary = DeckStore.legend_bundle(base, String(da["legend"]), String(da.get("hero", "")), "wild")
	var games := maxi(1, int(_arg("games", "3")))
	var decisions := 0
	var missing_heur := 0
	var differ := 0
	var same := 0
	var type_diff := {}
	for gi in range(games):
		var custom := {
			"mode": "AI", "format": "wild", "ai_strength": "normal",
			"ai_strength0": "learned", "ai_strength1": "normal",
			"deck": da.get("deck", []), "runes": da.get("runes", []),
			"opp_deck": db.get("deck", []), "opp_runes": db.get("runes", []),
			"opp_hero_id": String(db.get("hero", "")),
			"opp_legend": String(DeckStore.legend_by_id(bundle, String(db["legend"])).get("name", "")),
			"opp_legend_id": String(db["legend"]),
			"opp_legend_effect": String(DeckStore.legend_by_id(bundle, String(db["legend"])).get("effect_id", "")),
			"first_side": gi % 2,
		}
		var sim: Variant = SIM.new(bundle, 5000 + gi, custom)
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
			if String(sim.phase) == "MULLIGAN":
				sim.auto_mulligan(0)
				sim.auto_mulligan(1)
				sim.finish_mulligan()
				continue
			if String(sim.phase) != "MAIN":
				sim.end_turn()
				continue
			var sd := int(sim.side)
			if sd == 0 and String(sim.ai_strength_for(0)) == "learned":
				decisions += 1
				var heur: Dictionary = sim._plan_action_heuristic(0)
				var acts: Array = sim.enumerate_actions(0)
				var hk := _key(heur)
				var found := false
				for a_v in acts:
					if _key(a_v as Dictionary) == hk:
						found = true
						break
				if not found:
					missing_heur += 1
				var p: Dictionary = sim.plan_action(0)
				if _key(p) == hk:
					same += 1
				else:
					differ += 1
					var t := String(p.get("type", "?"))
					type_diff[t] = int(type_diff.get(t, 0)) + 1
			var a2: Dictionary = sim.plan_action(sd)
			var kind: String = sim.apply_action(a2)
			if kind == "end" and int(sim.side) == sd and int(sim.winner) == -1:
				sim.end_turn()
	print("POLICY_DIAG games=%d decisions=%d 启发式不在候选=%d (%.1f%%) 与启发式一致=%d (%.1f%%) 不同=%d (%.1f%%) 差异类型=%s" % [
		games, decisions, missing_heur, 100.0 * missing_heur / maxi(1, decisions),
		same, 100.0 * same / maxi(1, decisions), differ, 100.0 * differ / maxi(1, decisions),
		str(type_diff)])
	quit(0)