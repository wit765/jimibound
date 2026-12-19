extends "res://tests/EffectTestBase.gd"
## 回归：橙狮子狗 sfd-025-221（fury，[反应][强攻2]，可打到正在进攻的战场）
##   1) 主阶段有敌方战场 + 己方有单位 → 必须留手，不能先拍基地；
##   2) 没有敌方单位 → 仍正常打出（不能修成永远留手）；
##   3) 战斗响应窗仍会用它翻盘（2[S] vs 5[S]，3+强攻2 = 7[S]）。
## run: godot --headless --path . --script res://tests/verify_ai_react_unit_hold.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const RENGAR := "sfd-025-221"


func runes(n: int, domain: String) -> Array:
	var out: Array = []
	for i in range(n):
		out.append({"domain": domain, "exhausted": false})
	return out


func add_base_unit(s: Variant, side: int, might: int) -> Dictionary:
	var u: Dictionary = {
		"uid": s.uid_seq, "cid": "", "side": side,
		"col": s._first_deploy_col(side), "row": int(s.DEPLOY[side]),
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "empowered": 0, "is_token": true,
		"card": {"might": might, "energy": 0, "move": 1, "tags": [],
			"types": ["Unit"], "domains": ["fury"], "name": "测试随从"},
	}
	s.uid_seq += 1
	s.units.append(u)
	return u


func mk() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of(DeckStore.ALL_POOL), 20261212)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "AI"
	s.ui_reactions = false
	s.units.clear()
	s.ps[0]["hand"] = []
	s.ps[1]["hand"] = []
	s.ps[0]["trash"] = []
	s.ps[1]["trash"] = []
	s.ps[0]["rune_field"] = runes(6, "fury")
	s.ps[1]["rune_field"] = []
	s.ps[0]["score"] = 0
	s.ps[1]["score"] = 0
	s.scored = {}
	s.plays_this_turn = [0, 0]
	s.own_turns = [3, 3]
	s.turn = 3
	s.control = [-1, -1, -1]
	s.hero_played = [true, true]   # 本测试不走英雄槽
	s.ps[0]["hand"] = [RENGAR]
	s.recompute_control()
	return s


func run() -> void:
	# 1) 有敌方战场 + 己方有单位 → 橙狮子狗必须留手
	var s: Variant = mk()
	add_base_unit(s, 0, 4)
	et_add_dummy(s, 1, s._first_bf_col(0), s.BF_ROW, 2)
	s.control[0] = 1
	s.recompute_control()
	var a: Dictionary = s._plan_action_heuristic(0)
	check(not (String(a.get("type", "")) == "play" and int(a.get("hi", -1)) == 0),
		"1 有敌方战场/可进攻时，sfd-025 不应主阶段落基地（实际 %s）" % str(a))
	check(bool(s._ai_hold_react_unit(0, RENGAR)),
		"1 有敌方战场/己方单位 → _ai_hold_react_unit 应为 true")

	# 2) 没有敌方单位 → 正常打出
	var s2: Variant = mk()
	add_base_unit(s2, 0, 4)
	s2.control = [-1, -1, -1]
	s2.recompute_control()
	var a2: Dictionary = s2._plan_action_heuristic(0)
	check(String(a2.get("type", "")) == "play" and int(a2.get("hi", -1)) == 0,
		"2 无敌人时应正常打出 sfd-025（实际 %s）" % str(a2))
	check(not bool(s2._ai_hold_react_unit(0, RENGAR)),
		"2 无敌人 → _ai_hold_react_unit 应为 false")

	# 3) 响应窗仍会用它翻盘：2[S] 进攻 vs 5[S]
	var s3: Variant = mk()
	et_add_dummy(s3, 0, s3._first_bf_col(0), s3.BF_ROW, 2)
	et_add_dummy(s3, 1, s3._first_bf_col(0), s3.BF_ROW, 5)
	s3.control[0] = 1
	s3.recompute_control()
	s3.pending_combat_showdown = {"bf": 0, "atk": 0, "def": 1, "control_before": -1}
	var rv: float = s3._ai_react_value_cid(0, RENGAR, {})
	check(rv >= 40.0,
		"3 响应窗 2 vs 5，sfd-025 应能翻盘（v=%.1f）" % rv)

	finish("AI_REACT_UNIT_HOLD")