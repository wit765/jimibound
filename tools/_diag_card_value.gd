extends SceneTree
## 诊断：普通 AI（非 DeckAI 专属卡组）能否区分同费同战力、效果不同的牌。
## 做法：同一手牌只换顺序，看 plan_action 是否跟着换；再换掉效果看选择是否变化。
##
## godot --headless --path . --script res://tools/_diag_card_value.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const DeckAI := preload("res://scripts/DeckAI.gd")


func _mk() -> Variant:
	var bundle: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	var sim: Variant = SIM.new(bundle, 20261118, {"mode": "AI", "format": "wild"})
	sim.ui_reactions = false
	sim.new_game(true)
	sim.finish_mulligan()
	sim.phase = "MAIN"
	sim.side = 0
	sim.winner = -1
	sim.custom_player_deck = ["ogn-045-298", "ogn-047-298"]
	sim.domain_identity = ["order", "chaos", "body", "calm", "mind"]
	sim.plays_this_turn[0] = 0
	sim.legend = {"id": "test-leg", "name": "测试传奇", "description": ""}
	sim.legend_effect = ""
	sim.legend_name_side[0] = "测试传奇"
	return sim


func _runes(sim: Variant, n: int) -> void:
	var rf: Array = sim.ps[0]["rune_field"]
	rf.clear()
	var doms := ["order", "chaos", "body", "calm", "mind"]
	for i in range(n):
		rf.append({"domain": String(doms[i % doms.size()]), "exhausted": false})
	sim.sync_rune_counters(0)


func _hand(sim: Variant, cids: Array) -> void:
	var hand: Array = sim.ps[0]["hand"]
	hand.clear()
	for cid in cids:
		hand.append(String(cid))


func _name(sim: Variant, a: Dictionary) -> String:
	if String(a.get("type", "")) == "end":
		return "结束回合"
	var hi := int(a.get("hi", -1))
	if hi >= 0 and hi < (sim.ps[0]["hand"] as Array).size():
		return "%s (%s)" % [sim.card_name(String((sim.ps[0]["hand"] as Array)[hi])),
			String((sim.ps[0]["hand"] as Array)[hi])]
	if int(a.get("uid", -1)) >= 0:
		var u: Dictionary = sim.unit_by_id(int(a["uid"]))
		if not u.is_empty():
			return "移动「%s」" % sim.card_name(String(u["cid"]))
	return str(a)


func _case(title: String, cids: Array) -> void:
	var s1: Variant = _mk()
	_runes(s1, 10)
	_hand(s1, cids)
	var a1: Dictionary = s1._plan_action_heuristic(0)
	var s2: Variant = _mk()
	_runes(s2, 10)
	_hand(s2, [cids[1], cids[0]])
	var a2: Dictionary = s2._plan_action_heuristic(0)
	print("%s\n  顺序A选中: %s\n  顺序B选中: %s" % [title, _name(s1, a1), _name(s2, a2)])


func _detail(cids: Array) -> void:
	var s: Variant = _mk()
	_runes(s, 10)
	for cid in cids:
		print("DETAIL ", cid, " in_cards=", s.cards.has(String(cid)),
			" can_play=", s.can_play_for(0, String(cid)),
			" energy=", int((s.cards.get(String(cid), {}) as Dictionary).get("energy", -1)),
			" might=", int((s.cards.get(String(cid), {}) as Dictionary).get("might", -1)),
			" domain=", (s.cards.get(String(cid), {}) as Dictionary).get("domains", []),
			" profile=", DeckAI.profile_for(s, 0), " bias=", DeckAI.play_bias(s, 0, String(cid)),
			" block=", s.play_block_reason(0, String(cid)))


func _init() -> void:
	# 同费同战力、效果完全不同
	_detail(["ven-044-166", "sfd-101-221"])
	_detail(["ogn-219-298", "sfd-149-221"])
	_case("4 费 4[S]：先锋中士（无文本） vs 伊泽瑞尔（弃1抽2）", ["ogn-219-298", "sfd-149-221"])
	_case("两个 7 费 7[S] 单位：星界灵鹭（大鸟，减费） vs 仙灵龙（群体增益）",
		["ven-044-166", "sfd-101-221"])
	_detail(["rad-125-167"])
	_detail(["rad-106-167", "sfd-086-221"])
	_case("两个 7 费 7[S] 单位：星界灵鹭（减费） vs 沙丘吞噬者（可选摧毁友方减费）",
		["ven-044-166", "rad-125-167"])
	# 装备：好东西（弃1抽3） vs 另一件 3 费装备
	_case("两件 3 费装备：好东西（弃1抽3） vs 云游图鉴（装配）",
		["rad-106-167", "sfd-086-221"])
	quit(0)