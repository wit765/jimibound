extends "res://tests/EffectTestBase.gd"
## 符刃铁砧放逐牌库顶时，必须发出 card_banish cue（BattleScreen 据此播
## 「从抽牌堆飞出示意」的视觉；旧版只有日志，没有从牌堆取牌的动画）。
## godot --headless --path . --script res://tests/verify_anvil_banish_cue.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")



func run() -> void:
	var sim: Variant = SIM.new(DeckStore.legend_bundle(
		CARDDB.bundle_of("OGN"), "", "", "wild"), 20261208)
	sim.phase = "MAIN"
	sim.side = 0
	sim.winner = -1
	sim.ui_reactions = false
	sim.ps[0]["deck"] = ["ogn-004-298", "ogn-005-298"]
	var got: Array = []
	sim.cue_fired.connect(func(cue: String, data: Dictionary) -> void:
		if cue == "card_banish":
			got.append(data))
	sim.anvil_banish_top(0, "rad-012-167")
	check(got.size() == 1, "铁砧放逐应只发一次 card_banish cue")
	if got.size() == 1:
		var d: Dictionary = got[0]
		check(int(d.get("side", -1)) == 0, "card_banish 应带触发方 side=0")
		check(String(d.get("cid", "")) == "ogn-005-298",
			"card_banish 应带被放逐的牌库顶 cid")
	print("verify_anvil_banish_cue: %d/%d passed" % [passc, passc + fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)