extends SceneTree
## 诊断：腕豪（瑟提）传奇替换技能在 AI 对局中实际触发了几次。
##
## 规则：拥有 [增益] 的友方单位将被摧毁时 → 回收 1 枚任意符文 + 休眠传奇，
##       消耗该单位的 [增益]，改为以休眠状态召回基地（不算移动）。
## 实现：BattleSim._legend_wrist_replace，在 kill_unit 内自动结算（无交互）。
##
## godot --headless --path . --script res://tests/check_wrist_legend.gd -- \
##   --a=腕豪 --b=虚空之女 --games=20 --seed=880000

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")

const WRIST_MSG := "传奇「腕豪」：回收 1 枚符文并休眠"
const WAKE_MSG := "活跃阶段：传奇「腕豪」自动变为活跃"

var args: Dictionary = {}


func _arg(name: String, def: String) -> String:
	return String(args.get(name, def))


func _find(recs: Array, key: String) -> Dictionary:
	if key == "":
		return {}
	for r in recs:
		if String((r as Dictionary).get("name", "")).find(key) >= 0:
			return r as Dictionary
	return {}


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var t := String(a).trim_prefix("--")
		var eq := t.find("=")
		if eq > 0:
			args[t.substr(0, eq)] = t.substr(eq + 1)
	var base: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	var recs: Array = DeckStore.decks_for_all()
	var da: Dictionary = _find(recs, _arg("a", "腕豪"))
	var db: Dictionary = _find(recs, _arg("b", "虚空之女"))
	if da.is_empty() or db.is_empty():
		printerr("找不到卡组 a=%s b=%s" % [_arg("a", "腕豪"), _arg("b", "虚空之女")])
		quit(2)
		return
	var sett_side := 0 if String(da.get("legend", "")) == "腕豪" or String(da.get("name", "")).contains("腕豪") else 1
	if sett_side == 1 and not String(db.get("name", "")).contains("腕豪") \
			and String(db.get("legend", "")) != "腕豪":
		printerr("两套卡组里都没有腕豪：a=%s b=%s" % [da.get("name", ""), db.get("name", "")])
		quit(2)
		return
	var bundle: Dictionary = DeckStore.legend_bundle(base, String(da.get("legend", "")),
		String(da.get("hero", "")), "wild")
	var games := maxi(1, int(_arg("games", "20")))
	var seed0 := int(_arg("seed", "880000"))
	var hits := 0
	var games_with_hit := 0
	var wake_lines := 0
	var gained_unit_games := 0
	var rune_starved_like := 0
	for gi in range(games):
		var custom := {
			"mode": "AI", "format": "wild", "ai_strength": "normal",
			"deck": da.get("deck", []), "runes": da.get("runes", []),
			"sideboard": da.get("sideboard", []),
			"opp_deck": db.get("deck", []), "opp_runes": db.get("runes", []),
			"opp_hero_id": String(db.get("hero", "")),
			"opp_legend": String(DeckStore.legend_by_id(bundle, String(db.get("legend", ""))).get("name", "")),
			"opp_legend_id": String(db.get("legend", "")),
			"opp_sideboard": db.get("sideboard", []),
			"first_side": gi % 2,
			"opp_legend_effect": String(DeckStore.legend_by_id(bundle, String(db.get("legend", ""))).get("effect_id", "")),
		}
		var sim: Variant = SIM.new(bundle, seed0 + gi, custom)
		sim.ui_reactions = true
		sim.ai_both_sides = true
		sim.log_enabled = true
		sim.fx_enabled = false
		sim.new_game(true)
		sim.stalemate_limit = 20
		sim.force_attack_after = 8
		var saw_gain := false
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
			# 观察：腕豪侧是否出现过拥有 [增益] 的单位
			for u in (sim.units as Array):
				if int(u["side"]) == sett_side and int(u.get("gain", 0)) > 0:
					saw_gain = true
					break
			var a: Dictionary = sim.plan_action(sd)
			var kind: String = sim.apply_action(a)
			if kind == "end" and int(sim.side) == sd and int(sim.winner) == -1:
				sim.end_turn()
		if saw_gain:
			gained_unit_games += 1
		var g_hits := 0
		for e in (sim.battle_log as Array):
			var m := String((e as Dictionary).get("m", ""))
			if m.contains(WRIST_MSG):
				g_hits += 1
			if m.contains(WAKE_MSG):
				wake_lines += 1
		hits += g_hits
		if g_hits > 0:
			games_with_hit += 1
		print("game %02d settside=%d winner=%d decisions=%d saw_gain=%s wrist=%d" % [
			gi, sett_side, int(sim.winner), guard, str(saw_gain), g_hits])
	print("RESULT games=%d wrist_hits=%d games_with_hit=%d gain_games=%d wake_lines=%d seed0=%d" % [
		games, hits, games_with_hit, gained_unit_games, wake_lines, seed0])
	quit(0)