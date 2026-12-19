extends SceneTree
## 一次性：复现 rune_count 不变量（符文总数 ≠ 12），定位是哪步把符文变多。
## godot --headless --path . --script res://tools/_rune_trace.gd -- --seed=2

const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const SIM := preload("res://scripts/BattleSim.gd")

const DECK_NAME := "导入 · 荒漠屠夫"


func _init() -> void:
	var seed_v := 2
	for a in OS.get_cmdline_user_args():
		var t := String(a).trim_prefix("--")
		if t.begins_with("seed="):
			seed_v = int(t.substr(5))
	var base: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	var rec := {}
	for r in DeckStore.decks_for_all():
		if String((r as Dictionary).get("name", "")) == DECK_NAME:
			rec = r
	var lb: Dictionary = DeckStore.legend_bundle(base, String(rec.get("legend", "")),
		String(rec.get("hero", "")), "normal")
	var g: Variant = SIM.new(lb, seed_v, {
		"mode": "AI", "format": "normal", "ai_strength": "normal",
		"deck": rec.get("deck", []), "runes": rec.get("runes", []),
		"sideboard": rec.get("sideboard", [])})
	g.ai_both_sides = true
	g.new_game(true)
	var seen := 0
	var guard := 0
	while int(g.winner) == -1 and guard < 60 * 40:
		guard += 1
		var before: int = (g.battle_log as Array).size()
		var a: Dictionary = g.plan_action(int(g.side))
		g.apply_action(a)
		for s in range(2):
			var nf: int = (g.ps[s]["rune_field"] as Array).size()
			var nd: int = (g.ps[s]["rune_deck"] as Array).size()
			if nf + nd != SIM.RUNE_DECK_SIZE:
				print("!! step %d turn %d s%d 符文 %d+%d=%d (应 %d) 动作=%s" % [
					guard, int(g.turn), s, nf, nd, nf + nd, SIM.RUNE_DECK_SIZE,
					JSON.stringify(a)])
				for i in range(maxi(before, (g.battle_log as Array).size() - 12),
						(g.battle_log as Array).size()):
					print("   ", String((g.battle_log[i] as Dictionary).get("m", "")))
				seen += 1
				if seen >= 3:
					quit(0)
					return
	print("done, violations=", seen)
	quit(0)