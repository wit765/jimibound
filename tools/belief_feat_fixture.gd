extends SceneTree
## 信念特征对账 fixture（GDScript → Python）。
##
## godot --headless --path . --script res://tools/belief_feat_fixture.gd -- \
##   --deck=山隐之焰 --out=user://belief_feat_fixture.json
##
## 输出：{global:[1091], deck:[cid...], hand_size:n, features:[20]}
## 用 tools/belief_features.py --check <fixture> 验证训练端与线上逐位一致。

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const DI := preload("res://scripts/DecisionInterface.gd")
const BeliefHead := preload("res://scripts/BeliefHead.gd")


func _find(recs: Array, key: String) -> Dictionary:
	for r_v in recs:
		var r: Dictionary = r_v
		if String(r.get("name", "")).find(key) >= 0:
			return r
	return {}


func _init() -> void:
	var args: Dictionary = {}
	for a in OS.get_cmdline_user_args():
		var t := String(a).trim_prefix("--")
		var eq := t.find("=")
		if eq > 0:
			args[t.substr(0, eq)] = t.substr(eq + 1)
	var base: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	var d: Dictionary = _find(DeckStore.decks_for_all(), String(args.get("deck", "山隐之焰")))
	if d.is_empty():
		printerr("找不到卡组")
		quit(2)
		return
	var custom := {
		"mode": "AI", "format": "normal", "ai_strength": "ppo",
		"deck": d.get("deck", []), "runes": d.get("runes", []),
		"sideboard": d.get("sideboard", []),
		"opp_deck": d.get("deck", []), "opp_runes": d.get("runes", []),
		"opp_hero_id": String(d.get("hero", "")),
		"opp_legend": String(DeckStore.legend_by_id(base,
			String(d.get("legend", ""))).get("name", "")),
		"opp_legend_id": String(d.get("legend", "")),
		"opp_sideboard": d.get("sideboard", []),
		"first_side": 0,
	}
	var sim: Variant = SIM.new(base, 424242, custom)
	sim.ui_reactions = true
	sim.ai_both_sides = true
	sim.log_enabled = false
	sim.fx_enabled = false
	sim.new_game(true)
	if String(sim.phase) == "MULLIGAN":
		sim.auto_mulligan(0)
		sim.auto_mulligan(1)
		sim.finish_mulligan()
	DI.belief_feat_force = true
	var lines: Array = []
	var obs: Dictionary = DI.observe(sim, 0, [])
	var g: PackedFloat32Array = obs["global"]
	var deck: Array = BeliefHead.opponent_deck(sim, 1)
	var feats: PackedFloat32Array = g.slice(DI.BASE_GLOBAL_DIM, DI.GLOBAL_DIM)
	var out := {
		"global": Array(g),
		"deck": deck,
		"hand_size": (sim.ps[1]["hand"] as Array).size(),
		"features": Array(feats),
	}
	var path := String(args.get("out", "user://belief_feat_fixture.json"))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		printerr("写不了 ", path)
		quit(1)
		return
	f.store_string(JSON.stringify(out))
	f.close()
	print("BELIEF_FEAT_FIXTURE wrote=%s global=%d deck=%d features=%s" % [
		path, g.size(), deck.size(), str(Array(feats))])
	quit(0)