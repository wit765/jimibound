extends SceneTree
## 传奇实测抽样：每个传奇用 auto_deck 跑 N 局 AI vs AI，统计战报里
## 「传奇「X」」相关日志出现次数（触发 / 主动技 / 休眠唤醒）。
## 只做采样，不代表 0 次就一定没实现（纯被动光环不会写日志）。
##
## godot --headless --path . --script res://tests/live_legends.gd -- \
##   --games=6 --start=0 --count=999 --seed=880000

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")

const OPP_ID := "ogn-247-298"   # 虚空之女，作为固定对手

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
	var lgs: Array = DeckStore.legends(base)
	var games := maxi(1, int(_arg("games", "6")))
	var start := maxi(0, int(_arg("start", "0")))
	var count := maxi(1, int(_arg("count", "999")))
	var seed0 := int(_arg("seed", "880000"))
	var only_s := _arg("only", "")
	var only: Array = only_s.split(",", false) if only_s != "" else []
	var human := _arg("human", "0") == "1"
	var opp_b: Dictionary = DeckStore.legend_bundle(base, OPP_ID)
	var opp_g: Dictionary = opp_b.get("game", {})
	var opp_deck: Array = opp_g.get("deck", [])
	var opp_runes: Array = opp_g.get("rune_deck", [])
	var opp_legend: Dictionary = opp_g.get("legend", {})
	var opp_hero: Dictionary = opp_g.get("hero", {})
	var i := -1
	for lg_v in lgs:
		i += 1
		if i < start or i >= start + count:
			continue
		var lg: Dictionary = lg_v
		var lid := String(lg.get("id", ""))
		var nm := String(lg.get("name", ""))
		var setn := String(lg.get("set", ""))
		if not only.is_empty() and not only.has(nm):
			continue
		var b: Dictionary = DeckStore.legend_bundle(base, lid)
		var g: Dictionary = b.get("game", {})
		var my_legend: Dictionary = g.get("legend", {})
		var my_hero: Dictionary = g.get("hero", {})
		var custom := {
			"mode": "AI", "format": "wild", "ai_strength": "normal",
			"deck": g.get("deck", []), "runes": g.get("rune_deck", []),
			"sideboard": [],
			"opp_deck": opp_deck, "opp_runes": opp_runes,
			"opp_hero_id": String(opp_hero.get("id", "")),
			"opp_legend": String(opp_legend.get("name", "")),
			"opp_legend_id": String(opp_legend.get("id", "")),
			"opp_sideboard": [],
			"opp_legend_effect": String(opp_legend.get("effect_id", "")),
		}
		var hits := 0
		var name_hits := 0
		var wins := [0, 0]
		var stalls := 0
		var samples: Array = []
		for gi in range(games):
			custom["first_side"] = gi % 2
			var sim: Variant = SIM.new(b, seed0 + i * 100 + gi, custom)
			sim.ui_reactions = true
			sim.ai_both_sides = not human
			sim.log_enabled = true
			sim.fx_enabled = false
			sim.new_game(true)
			sim.stalemate_limit = 20
			sim.force_attack_after = 8
			var guard := 0
			while int(sim.winner) == -1 and guard < 5000:
				guard += 1
				if not sim.pending_counter.is_empty():
					var who0 := int(sim.pending_counter.get("actor", int(sim.side)))
					if who0 >= 0:
						sim._ai_cycle_decide(who0)
					else:
						sim.pending_counter = {}
					continue
				if human and not sim.pending_wrist_choice.is_empty():
					sim.resolve_wrist_choice(true)
					continue
				if human and not sim.pending_target.is_empty() and int(sim.pending_target.get("side", -1)) == 0 and sim.pending_target.has("option_actions"):
					sim.resolve_target_index(0, 0)
					continue
				if not sim.pending_target.is_empty() or not sim.pending_discard.is_empty() \
						or not sim.pending_peek.is_empty() or not sim.pending_extra_cost.is_empty() \
						or not sim.pending_wrist_choice.is_empty():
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
			if guard >= 5000:
				stalls += 1
				print("STALL %s phase=%s side=%d pt=%s pd=%s pk=%s chain=%d" % [
					nm, String(sim.phase), int(sim.side),
					String(sim.pending_target.get("kind", "")) + " opts=" + str(sim.pending_target.get("options", [])) + " acts=" + str((sim.pending_target.get("option_actions", []) as Array).size()),
					String(sim.pending_discard.get("cid", "")),
					String(sim.pending_peek.get("stage", "")),
					(sim.spell_chain as Array).size()])
				var tailn := mini(8, (sim.battle_log as Array).size())
				for bi in range(tailn):
					print("  LOG ", String(((sim.battle_log as Array)[
						(sim.battle_log as Array).size() - tailn + bi] as Dictionary).get("m", "")))
			var w := int(sim.winner)
			if w == 0 or w == 1:
				wins[w] += 1
			for e in (sim.battle_log as Array):
				var m := String((e as Dictionary).get("m", ""))
				if m.contains("无法贴附"):
					print("BADLOG ", m)
				if m.contains("传奇「%s」" % nm) and not m.contains("领域身份"):
					hits += 1
					if samples.size() < 2:
						samples.append(m)
				if m.contains(nm):
					name_hits += 1
		print("LIVE\t%s\t%s\t%d\t%d\t%d\t%d\t%d\t%d\t%s" % [
			setn, nm, games, hits, name_hits, wins[0], wins[1], stalls,
			(" / ".join(samples)) if not samples.is_empty() else "-"])
	quit(0)