extends "res://tests/EffectTestBase.gd"
## 回归（2026-12-08 维护者）：敌方 AI 打出黄艾希（unl-169-219）时，
## 必须展示并放逐玩家一张手牌；不能只挂 pending_target 不结算。
## godot --headless --path . --script res://tests/verify_ashe_ai_banish.gd

const SIM := preload("res://scripts/BattleSim.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")



func run() -> void:
	var bundle: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	var s: Variant = SIM.new(bundle, 20261208,
		{"mode": "AI", "format": "normal", "first_side": 0})
	s.ui_reactions = true
	s.ai_both_sides = false
	s.finish_mulligan()
	s.units.clear()
	s.side = 1
	s.phase = "MAIN"
	s.winner = -1
	s.pending_target = {}
	s.spell_chain.clear()
	s.pending_counter = {}
	s.ps[0]["hand"] = ["ogn-004-298", "ogn-005-298"]
	s.ps[1]["hand"] = []
	var c: Dictionary = (s.cards.get("unl-169-219", {}) as Dictionary).duplicate(true)
	var u: Dictionary = {"uid": s.uid_seq, "cid": "unl-169-219", "side": 1,
		"col": 0, "row": 1, "exhausted": false, "damage": 0, "buff_s": 0,
		"move_count": 0, "immune": false, "card": c, "empowered": 0}
	s.uid_seq += 1
	s.units.append(u)
	s.apply_on_play(1, c, int(u["uid"]))
	var guard := 0
	while guard < 20:
		guard += 1
		if not s.pending_counter.is_empty():
			var actor := int(s.pending_counter.get("actor", 0))
			if actor >= 0:
				s.decline_counter(actor)
			else:
				s.pending_counter = {}
			continue
		if not s.spell_chain.is_empty():
			s._resolve_all_chain_now()
			continue
		if not s.pending_target.is_empty():
			s._auto_resolve_pending()
			continue
		break
	check(s.pending_target.is_empty(), "艾希：AI 放逐后不应残留待决")
	check((s.ps[0]["hand"] as Array).size() == 1, "艾希：玩家手牌应少 1 张")
	check(s.exiled_return_on_hold.size() == 1, "艾希：被放逐的牌应挂到据守归还列表")
	check(int((s.exiled_return_on_hold[0] as Dictionary).get("owner", -1)) == 0,
		"艾希：放逐牌应属于玩家 side0")

	print("verify_ashe_ai_banish: %d/%d passed" % [passc, passc + fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)