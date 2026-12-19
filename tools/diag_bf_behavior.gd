extends SceneTree
## 战场行为诊断：统计「据守一边 / 分兵 / 控制数」与先后手胜率。
##
## godot --headless --path . --script res://tools/diag_bf_behavior.gd -- \
##   --a=腕豪 --b=腕豪 --games=100 --seed=700000 --first=0 --strength=easy
##
## 输出：
##   GAME ...   每局一行（seed / 先手 / 胜负 / 比分 / 控制数 / 据守征服数）
##   TURN ...   --trace=seed 时打印该局逐回合快照
##   DIAG ...   汇总（按座位 / 分数形势 / 回合初与回合末形态）
##
## 口径：座位 0 = 先手，座位 1 = 后手（与 side 编号无关，已按 first 归一）。
## 每名玩家每回合记两次：回合第一个主阶段决策点（开始阶段已结算）与
## 该回合 end 动作之前（离场形态）。战场只统计 A/B（男爵巢穴单独计）。

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")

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
	var da: Dictionary = _find(recs, _arg("a", ""))
	var db: Dictionary = _find(recs, _arg("b", ""))
	if da.is_empty() or db.is_empty():
		printerr("DIAG 找不到卡组 a=%s b=%s" % [_arg("a", ""), _arg("b", "")])
		quit(2)
		return
	var bundle: Dictionary = DeckStore.legend_bundle(base, String(da.get("legend", "")),
		String(da.get("hero", "")), _arg("format", "normal"))
	var games := maxi(1, int(_arg("games", "100")))
	var seed0 := int(_arg("seed", "700000"))
	var first_mode := _arg("first", "alt")
	var trace_seed := int(_arg("trace", "-1"))
	var all := _new_game_agg()
	var by_seat := [_new_turn_agg(), _new_turn_agg()]
	for gi in range(games):
		var first := gi % 2 if first_mode == "alt" else (int(first_mode) & 1)
		var seed_v := seed0 + gi
		var r := _run_one(bundle, da, db, seed_v, first, trace_seed == seed_v)
		_gmerge(all, r)
		for seat in range(2):
			_tmerge(by_seat[seat], (r["seats"] as Array)[seat])
		var w := int(r["winner"])
		var wseat := -1
		if w == 0 or w == 1:
			wseat = 0 if w == first else 1
		print("GAME seed=%d first=%d winner=%d wseat=%d score=%d:%d round=%d " % [
			seed_v, first, w, wseat, int(r["score0"]), int(r["score1"]), int(r["round"])]
			+ "holds=%d:%d conquers=%d:%d ctl_end=%d:%d bf_end=%d:%d" % [
			int(r["holds"][0]), int(r["holds"][1]),
			int(r["conquers"][0]), int(r["conquers"][1]),
			int(r["ctl_end"][0]), int(r["ctl_end"][1]),
			int(r["bf_end"][0]), int(r["bf_end"][1])])
	print("DIAG games=%d a=%s b=%s strength=%s first=%s" % [
		games, String(da.get("name", "")), String(db.get("name", "")),
		_arg("strength", "easy"), first_mode])
	_print_game_agg(all)
	_print_turn_agg("FIRST ", by_seat[0])
	_print_turn_agg("SECOND", by_seat[1])
	quit(0)


func _new_game_agg() -> Dictionary:
	return {"games": 0, "first_wins": 0, "second_wins": 0, "draws": 0,
		"round_sum": 0, "end_ctl1": 0, "end_ctl2": 0,
		"hold_sum": [0, 0], "conq_sum": [0, 0]}


func _new_turn_agg() -> Dictionary:
	return {
		"games": 0, "starts": 0, "ends": 0,
		"ctl_sum": 0, "bf_units_sum": 0,
		"one_side": 0, "two_side": 0, "zero_side": 0,
		"stacked2": 0, "stacked3": 0,
		"both_hold": 0,
		"ahead": 0, "ahead_one": 0, "behind": 0, "behind_one": 0,
		"equal": 0, "equal_one": 0,
		"e_ctl_sum": 0, "e_bf_units_sum": 0,
		"e_one_side": 0, "e_two_side": 0, "e_zero_side": 0,
		"e_stacked2": 0, "e_stacked3": 0,
		"e_behind": 0, "e_behind_one": 0,
	}


func _gmerge(a: Dictionary, r: Dictionary) -> void:
	a["games"] = int(a["games"]) + 1
	var w := int(r["winner"])
	var first := int(r["first"])
	if w == 0 or w == 1:
		if w == first:
			a["first_wins"] = int(a["first_wins"]) + 1
		else:
			a["second_wins"] = int(a["second_wins"]) + 1
	else:
		a["draws"] = int(a["draws"]) + 1
	a["round_sum"] = int(a["round_sum"]) + int(r["round"])
	var ce: Array = r["ctl_end"]
	if int(ce[first]) >= 2:
		a["end_ctl2"] = int(a["end_ctl2"]) + 1
	elif int(ce[first]) == 1:
		a["end_ctl1"] = int(a["end_ctl1"]) + 1
	for i in range(2):
		a["hold_sum"][i] = int(a["hold_sum"][i]) + int((r["holds"] as Array)[i])
		a["conq_sum"][i] = int(a["conq_sum"][i]) + int((r["conquers"] as Array)[i])


func _tmerge(a: Dictionary, b: Dictionary) -> void:
	for k in b.keys():
		a[k] = int(a[k]) + int(b[k])


func _print_game_agg(a: Dictionary) -> void:
	var n := maxi(1, int(a["games"]))
	var decided := maxi(1, int(a["first_wins"]) + int(a["second_wins"]))
	print("DIAG GAME  games=%d first_wr=%.1f%% second_wr=%.1f%% draws=%d avg_round=%.1f" % [
		int(a["games"]), 100.0 * float(a["first_wins"]) / float(decided),
		100.0 * float(a["second_wins"]) / float(decided), int(a["draws"]),
		float(a["round_sum"]) / float(n)])
	print("DIAG GAME  avg_points: first=%.1f/%d second=%.1f/%d | at_end_first_ctl1=%.1f%% ctl2=%.1f%%" % [
		float(a["hold_sum"][0] + a["conq_sum"][0]) / float(n),
		int(a["first_wins"]),
		float(a["hold_sum"][1] + a["conq_sum"][1]) / float(n),
		int(a["second_wins"]),
		100.0 * float(a["end_ctl1"]) / float(n),
		100.0 * float(a["end_ctl2"]) / float(n)])


func _print_turn_agg(tag: String, a: Dictionary) -> void:
	var t := maxi(1, int(a["starts"]))
	var e := maxi(1, int(a["ends"]))
	print("DIAG %-6s starts=%d avg_ctl=%.2f avg_bf_units=%.2f | one_side=%.1f%% two_side=%.1f%% zero=%.1f%% stacked2+=%.1f%% stacked3+=%.1f%% both_hold=%.1f%%" % [
		tag, t, float(a["ctl_sum"]) / float(t), float(a["bf_units_sum"]) / float(t),
		100.0 * float(a["one_side"]) / float(t), 100.0 * float(a["two_side"]) / float(t),
		100.0 * float(a["zero_side"]) / float(t), 100.0 * float(a["stacked2"]) / float(t),
		100.0 * float(a["stacked3"]) / float(t), 100.0 * float(a["both_hold"]) / float(t)])
	print("DIAG %-6s by_lead  ahead(one)=%.1f%%(%d) behind(one)=%.1f%%(%d) equal(one)=%.1f%%(%d)" % [
		tag, 100.0 * float(a["ahead_one"]) / float(maxi(1, int(a["ahead"]))), int(a["ahead"]),
		100.0 * float(a["behind_one"]) / float(maxi(1, int(a["behind"]))), int(a["behind"]),
		100.0 * float(a["equal_one"]) / float(maxi(1, int(a["equal"]))), int(a["equal"])])
	print("DIAG %-6s end_turn ends=%d avg_ctl=%.2f avg_bf_units=%.2f | one_side=%.1f%% two_side=%.1f%% zero=%.1f%% stacked2+=%.1f%% stacked3+=%.1f%% behind(one)=%.1f%%(%d)" % [
		tag, e, float(a["e_ctl_sum"]) / float(e), float(a["e_bf_units_sum"]) / float(e),
		100.0 * float(a["e_one_side"]) / float(e), 100.0 * float(a["e_two_side"]) / float(e),
		100.0 * float(a["e_zero_side"]) / float(e), 100.0 * float(a["e_stacked2"]) / float(e),
		100.0 * float(a["e_stacked3"]) / float(e),
		100.0 * float(a["e_behind_one"]) / float(maxi(1, int(a["e_behind"]))), int(a["e_behind"])])


func _run_one(bundle: Dictionary, da: Dictionary, db: Dictionary,
		seed_v: int, first: int, trace: bool) -> Dictionary:
	var custom := {
		"mode": "AI", "format": _arg("format", "normal"),
		"ai_strength": _arg("strength", "easy"),
		"deck": da.get("deck", []), "runes": da.get("runes", []),
		"sideboard": da.get("sideboard", []),
		"opp_deck": db.get("deck", []), "opp_runes": db.get("runes", []),
		"opp_hero_id": String(db.get("hero", "")),
		"opp_legend": String(DeckStore.legend_by_id(bundle, String(db.get("legend", ""))).get("name", "")),
		"opp_legend_id": String(db.get("legend", "")),
		"opp_sideboard": db.get("sideboard", []),
		"first_side": first,
		"opp_legend_effect": String(DeckStore.legend_by_id(bundle, String(db.get("legend", ""))).get("effect_id", "")),
	}
	var sim: Variant = SIM.new(bundle, seed_v, custom)
	sim.ui_reactions = true
	sim.ai_both_sides = true
	sim.log_enabled = false
	sim.fx_enabled = false
	sim.new_game(true)
	sim.stalemate_limit = int(_arg("stalemate", "20"))
	sim.force_attack_after = int(_arg("force-attack", "8"))
	var seats := [_new_turn_agg(), _new_turn_agg()]
	var seen := {}
	var guard := 0
	while int(sim.winner) == -1 and guard < 5000:
		guard += 1
		var pa := int(sim.pending_actor())
		if pa >= 0:
			if not sim.pending_counter.is_empty():
				sim._ai_cycle_decide(pa)
			else:
				sim._auto_resolve_pending()
			continue
		if not sim.pending_target.is_empty() or not sim.pending_discard.is_empty() \
				or not sim.pending_peek.is_empty() or not sim.pending_extra_cost.is_empty() \
				or not sim.pending_attack.is_empty() or not sim.pending_counter.is_empty() \
				or not sim.pending_repeat_exec.is_empty() or not sim.pending_trash_replay.is_empty() \
				or not sim.pending_alt_play.is_empty() or not sim.pending_blade_ready.is_empty() \
				or not sim.pending_wrist_choice.is_empty() or not sim.pending_echo_repeat.is_empty():
			if not sim.pending_counter.is_empty():
				var who := int(sim.pending_counter.get("actor", int(sim.side)))
				if who >= 0:
					sim._ai_cycle_decide(who)
				else:
					sim.pending_counter = {}
			else:
				sim._auto_resolve_pending()
			continue
		var sd := int(sim.side)
		if String(sim.phase) == "MULLIGAN":
			var mg := 0
			while String(sim.phase) == "MULLIGAN" and mg < 8:
				mg += 1
				var ma := int(sim.mulligan_actor())
				if ma < 0:
					sim.finish_mulligan()
					break
				var mi := int(sim.mulligan_heuristic_index(ma))
				if mi < 0 or not sim.mulligan_apply(ma, mi):
					break
			continue
		if String(sim.phase) != "MAIN":
			sim.end_turn()
			continue
		var seat := 0 if sd == first else 1
		var key := "%d|%d|%d" % [int(sim.turn), sd, int(sim.own_turn_number(sd))]
		if not seen.has(key):
			seen[key] = true
			_note(sim, seats[seat], sd, first, "start", trace, seed_v)
		var a: Dictionary = sim.plan_action(sd)
		if String(a.get("type", "")) == "end":
			_note(sim, seats[seat], sd, first, "end", trace, seed_v)
		sim.apply_action(a)
	var win := int(sim.winner)
	if win == -1:
		printerr("DIAG_STALL seed=%d phase=%s side=%d score=%d:%d guard=%d" % [
			seed_v, String(sim.phase), int(sim.side),
			int(sim.ps[0]["score"]), int(sim.ps[1]["score"]), guard])
	var stats: Array = sim.stat_side
	var ctl_end := [0, 0]
	var bf_end := [0, 0]
	for b in range(2):
		if int(sim.control[b]) == 0:
			ctl_end[0] += 1
		elif int(sim.control[b]) == 1:
			ctl_end[1] += 1
	for u in sim.units:
		var ub := int(sim.bf_of(int(u["col"]), int(u["row"])))
		if ub >= 0 and ub < 2:
			bf_end[int(u["side"])] += 1
	return {
		"winner": win, "first": first,
		"score0": int(sim.ps[0]["score"]), "score1": int(sim.ps[1]["score"]),
		"round": int(sim.turn),
		"holds": [int((stats[0] as Dictionary).get("holds", 0)),
			int((stats[1] as Dictionary).get("holds", 0))],
		"conquers": [int((stats[0] as Dictionary).get("conquers", 0)),
			int((stats[1] as Dictionary).get("conquers", 0))],
		"ctl_end": ctl_end, "bf_end": bf_end, "seats": seats,
	}


func _note(sim: Variant, a: Dictionary, side: int, first: int, mode: String,
		trace: bool, seed_v: int) -> void:
	var counts := [[0, 0], [0, 0]]
	var base_n := [0, 0]
	for u in sim.units:
		var us := int(u["side"])
		var b := int(sim.bf_of(int(u["col"]), int(u["row"])))
		if b >= 0 and b < 2:
			counts[us][b] += 1
		else:
			base_n[us] += 1
	var occupied := 0
	var bf_units := 0
	var max_one := 0
	var other := 0
	for b in range(2):
		var n := int(counts[side][b])
		bf_units += n
		if n > 0:
			occupied += 1
		if n > max_one:
			other = max_one
			max_one = n
		elif n > other:
			other = n
	var ctl := 0
	for b in range(2):
		if int(sim.control[b]) == side:
			ctl += 1
	var lead := int(sim.ps[side]["score"]) - int(sim.ps[1 - side]["score"])
	var is_end := mode == "end"
	if is_end:
		a["ends"] = int(a["ends"]) + 1
		a["e_ctl_sum"] = int(a["e_ctl_sum"]) + ctl
		a["e_bf_units_sum"] = int(a["e_bf_units_sum"]) + bf_units
		if bf_units == 0:
			a["e_zero_side"] = int(a["e_zero_side"]) + 1
		elif occupied == 1:
			a["e_one_side"] = int(a["e_one_side"]) + 1
		else:
			a["e_two_side"] = int(a["e_two_side"]) + 1
		if occupied == 1 and max_one >= 2:
			a["e_stacked2"] = int(a["e_stacked2"]) + 1
		if occupied == 1 and max_one >= 3:
			a["e_stacked3"] = int(a["e_stacked3"]) + 1
		if lead < 0:
			a["e_behind"] = int(a["e_behind"]) + 1
			if occupied == 1:
				a["e_behind_one"] = int(a["e_behind_one"]) + 1
	else:
		a["starts"] = int(a["starts"]) + 1
		a["ctl_sum"] = int(a["ctl_sum"]) + ctl
		a["bf_units_sum"] = int(a["bf_units_sum"]) + bf_units
		if bf_units == 0:
			a["zero_side"] = int(a["zero_side"]) + 1
		elif occupied == 1:
			a["one_side"] = int(a["one_side"]) + 1
		else:
			a["two_side"] = int(a["two_side"]) + 1
		if occupied == 1 and max_one >= 2:
			a["stacked2"] = int(a["stacked2"]) + 1
		if occupied == 1 and max_one >= 3:
			a["stacked3"] = int(a["stacked3"]) + 1
		if int(sim.control[0]) >= 0 and int(sim.control[1]) >= 0 \
				and int(sim.control[0]) != int(sim.control[1]):
			a["both_hold"] = int(a["both_hold"]) + 1
		if lead > 0:
			a["ahead"] = int(a["ahead"]) + 1
			if occupied == 1:
				a["ahead_one"] = int(a["ahead_one"]) + 1
		elif lead < 0:
			a["behind"] = int(a["behind"]) + 1
			if occupied == 1:
				a["behind_one"] = int(a["behind_one"]) + 1
		else:
			a["equal"] = int(a["equal"]) + 1
			if occupied == 1:
				a["equal_one"] = int(a["equal_one"]) + 1
	if trace:
		print("TURN%s seed=%d t=%d side=%d(seat%d) score=%d:%d lead=%d ctl=%s units=%s base=%d occupied=%d max=%d" % [
			"-END" if is_end else "", seed_v, int(sim.turn), side, 0 if side == first else 1,
			int(sim.ps[0]["score"]), int(sim.ps[1]["score"]), lead,
			str(sim.control.slice(0, 2)), str(counts[side]), int(base_n[side]),
			occupied, max_one])