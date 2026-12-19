extends "res://tests/EffectTestBase.gd"
## 回归：英雄槽雷恩加尔 unl-120-219（5 费 6[S]，[伏击]，可落到有敌方单位的战场）
##   1) 敌方 3[S] 战场 + 能打赢 → 英雄应直接落战场，不是先拍基地；
##   2) 敌方 12[S]（打不过）→ 回基地，不送；
##   3) enumerate_actions 同时含基地/战场候选，动作特征的 col/row 位可区分。
## run: godot --headless --path . --script res://tests/verify_ai_hero_ambush.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const DI := preload("res://scripts/DecisionInterface.gd")
const HERO := "unl-120-219"


func runes(n: int, domain: String) -> Array:
	var out: Array = []
	for i in range(n):
		out.append({"domain": domain, "exhausted": false})
	return out


func mk() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of(DeckStore.ALL_POOL), 20261213)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "AI"
	s.ui_reactions = false
	s.units.clear()
	s.hero_side[0] = s.cards[HERO]
	s.hero_played = [false, false]
	s.ps[0]["hand"] = []
	s.ps[1]["hand"] = []
	s.ps[0]["trash"] = []
	s.ps[1]["trash"] = []
	s.ps[0]["rune_field"] = runes(8, "body")
	s.ps[1]["rune_field"] = []
	s.ps[0]["score"] = 0
	s.ps[1]["score"] = 0
	s.scored = {}
	s.plays_this_turn = [0, 0]
	s.own_turns = [5, 5]
	s.turn = 5
	s.control = [-1, -1, -1]
	s.recompute_control()
	return s


func run() -> void:
	# 1) 敌方 3[S] 战场，英雄 6[S] → 直接跳战场
	var s: Variant = mk()
	et_add_dummy(s, 1, s._first_bf_col(0), s.BF_ROW, 3)
	s.control[0] = 1
	s.recompute_control()
	var a: Dictionary = s._plan_action_heuristic(0)
	check(String(a.get("type", "")) == "hero", "1 应选英雄（实际 %s）" % str(a))
	check(int(a.get("row", -1)) == s.BF_ROW, "1 能打赢时应直接落战场（实际 %s）" % str(a))
	var acts: Array = s.enumerate_actions(0)
	var hero_base := 0
	var hero_bf := 0
	for x in acts:
		var d: Dictionary = x
		if String(d.get("type", "")) == "hero":
			if int(d.get("row", -1)) == s.BF_ROW:
				hero_bf += 1
			else:
				hero_base += 1
	check(hero_base >= 1 and hero_bf >= 1,
		"1 enumerate_actions 应同时含基地/战场英雄候选（base=%d bf=%d）" % [hero_base, hero_bf])
	var kind: String = s.apply_action(a)
	check(kind == "hero", "1 apply_action 应返回 hero（%s）" % kind)
	var landed := false
	for u in s.units:
		var uu: Dictionary = u
		if int(uu.get("side", -1)) == 0 and String(uu.get("cid", "")) == HERO:
			var lb: int = s.bf_of(int(uu.get("col", -1)), int(uu.get("row", -1)))
			if lb == 0:
				landed = true
	check(landed, "1 英雄应落在战场 0")

	# 2) 敌方 12[S]（打不过）→ 回基地，不送
	var s2: Variant = mk()
	et_add_dummy(s2, 1, s2._first_bf_col(0), s2.BF_ROW, 12)
	s2.control[0] = 1
	s2.recompute_control()
	var a2: Dictionary = s2._plan_action_heuristic(0)
	check(String(a2.get("type", "")) == "hero", "2 应选英雄（实际 %s）" % str(a2))
	check(int(a2.get("row", -1)) != s2.BF_ROW, "2 打不过时应回基地（实际 %s）" % str(a2))

	# 3) 动作特征必须能区分基地/战场
	var base_a := {"type": "hero", "col": s._first_deploy_col(0), "row": int(s.DEPLOY[0])}
	var bf_a := {"type": "hero", "col": s._first_bf_col(0), "row": s.BF_ROW}
	var fb: PackedFloat32Array = DI._action_vec(s, 0, base_a)
	var ff: PackedFloat32Array = DI._action_vec(s, 0, bf_a)
	check(fb[11] != ff[11] or fb[12] != ff[12] or fb[14] != ff[14] or fb[15] != ff[15],
		"3 英雄基地/战场动作特征的 col/row 位应不同")

	finish("AI_HERO_AMBUSH")