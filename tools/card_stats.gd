extends SceneTree
## 自对弈卡牌统计：跑 N 局普通档 AI 对局，记录「双方实际打出的卡」与最终胜负，
## 输出按卡号汇总的 plays / wins，供找出「AI 觉得不行的卡」。
##
## godot --headless --path . --script res://tools/card_stats.gd -- \
##   --games=1500 --seed=300000 --out=res://reports/card_stats_0.json

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")

var args: Dictionary = {}


func _arg(n: String, d: String) -> String:
	return String(args.get(n, d))


func _init() -> void:
	for a in OS.get_cmdline_user_args():
		var t := String(a).trim_prefix("--")
		var eq := t.find("=")
		if eq > 0:
			args[t.substr(0, eq)] = t.substr(eq + 1)
	var base: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	var recs: Array = DeckStore.decks_for_all()
	if recs.size() < 2:
		printerr("CARD_STATS 至少需要 2 套卡组")
		quit(2)
		return
	var n := maxi(1, int(_arg("games", "1000")))
	var seed0 := int(_arg("seed", "300000"))
	var out_path := _arg("out", "res://reports/card_stats.json")
	# --focus=<卡组名片段>：固定 side0 用该卡组，只统计该侧的出牌（重点训练）
	var focus := _arg("focus", "")
	var focus_idx := -1
	if focus != "":
		for fi in range(recs.size()):
			if String((recs[fi] as Dictionary).get("name", "")).find(focus) >= 0:
				focus_idx = fi
				break
	var stats: Dictionary = {}   # cid -> {drawn, draw_wins, plays, play_wins}
	var leg_stats: Dictionary = {}   # legend_id -> {games, wins}
	var rng := RandomNumberGenerator.new()
	rng.seed = seed0
	var wins := [0, 0]
	# --seconds=N：按时间跑（每局都检查截止）；不传则按 --games 局数跑。
	var seconds := float(_arg("seconds", "0"))
	var t_start := Time.get_ticks_msec()
	var gi := 0
	while true:
		if seconds > 0.0:
			if float(Time.get_ticks_msec() - t_start) / 1000.0 >= seconds:
				break
		elif gi >= n:
			break
		var ia := focus_idx if focus_idx >= 0 else rng.randi_range(0, recs.size() - 1)
		var ib := rng.randi_range(0, recs.size() - 1)
		var da: Dictionary = recs[ia]
		var db: Dictionary = recs[ib]
		var first := gi % 2
		var played: Array = [{}, {}]
		var drawn: Array = [[], []]
		var winner := _play_one(base, da, db, seed0 + gi, first, played, drawn)
		if winner == 0 or winner == 1:
			wins[winner] += 1
		for side in range(2):
			if focus_idx >= 0 and side != 0:
				continue
			# 上手胜率：本局调度后的手牌 + 之后从牌库进入手牌的牌（每张每局记一次）。
			for cid in (drawn[side] as Array):
				var ds: Dictionary = stats.get(String(cid), {
					"drawn": 0, "draw_wins": 0, "plays": 0, "play_wins": 0})
				ds["drawn"] = int(ds["drawn"]) + 1
				if winner == side:
					ds["draw_wins"] = int(ds["draw_wins"]) + 1
				stats[String(cid)] = ds
			var m: Dictionary = played[side]
			for cid2 in m.keys():
				var s: Dictionary = stats.get(String(cid2), {
					"drawn": 0, "draw_wins": 0, "plays": 0, "play_wins": 0})
				s["plays"] = int(s["plays"]) + 1
				if winner == side:
					s["play_wins"] = int(s["play_wins"]) + 1
				stats[String(cid2)] = s
			# 传奇胜率：按该侧卡组的传奇 id 计入
			var lid := String((da if side == 0 else db).get("legend", ""))
			if lid != "":
				var ls: Dictionary = leg_stats.get(lid, {"games": 0, "wins": 0})
				ls["games"] = int(ls["games"]) + 1
				if winner == side:
					ls["wins"] = int(ls["wins"]) + 1
				leg_stats[lid] = ls
		gi += 1
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_path).get_base_dir())
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f == null:
		printerr("CARD_STATS 无法写 ", out_path)
		quit(2)
		return
	f.store_string(JSON.stringify({
		"seed": seed0, "games": gi, "seconds": seconds, "decks": recs.size(),
		"wins": wins, "cards": stats, "legends": leg_stats, "focus": focus,
	}, " "))
	f.close()
	print("CARD_STATS done games=%d seconds=%.1f seed=%d out=%s" % [gi, seconds, seed0, out_path])
	quit(0)


func _play_one(base: Dictionary, da: Dictionary, db: Dictionary, seed_v: int,
		first: int, played: Array, drawn: Array) -> int:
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
		"opp_legend_effect": String(DeckStore.legend_by_id(bundle, String(db.get("legend", ""))).get("effect_id", "")),
		"first_side": first,
	}
	var sim: Variant = SIM.new(bundle, seed_v, custom)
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
		var sd := int(sim.side)
		if String(sim.phase) != "MAIN":
			sim.end_turn()
			continue
		var a: Dictionary = sim.plan_action(sd)
		var t := String(a.get("type", ""))
		var hi := int(a.get("hi", -1))
		if t in ["play", "gear", "spell", "ambush_set"] and hi >= 0 \
				and hi < (sim.ps[sd]["hand"] as Array).size():
			var cid_played := String((sim.ps[sd]["hand"] as Array)[hi])
			(played[sd] as Dictionary)[cid_played] = true
		var kind: String = sim.apply_action(a)
		if kind == "end" and int(sim.side) == sd and int(sim.winner) == -1:
			sim.end_turn()
	for sd in range(2):
		drawn[sd] = (sim.drawn_cards[sd] as Array).duplicate()
	return int(sim.winner)