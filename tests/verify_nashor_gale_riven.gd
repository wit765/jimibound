extends "res://tests/EffectTestBase.gd"
## 回归：猎风广场减费确认 + 纳什男爵「男爵巢穴」替换进场的活跃状态。
##
## FAQ 9：控制猎风广场时，本回合首个在此处打出的单位/装备费用 -[1]。
##        即使这次打出要先确认「可选额外费用」，确认后减费仍必须生效。
## FAQ 10：传奇为锐雯（放逐之刃）时，场上没有男爵巢穴也能打出纳什男爵，
##         男爵添置巢穴并进场后仍以活跃状态进场。
##         锐雯的「受控战场活跃进场」与男爵的「于巢穴进场」是两个替换效果，
##         无论先在原落点应用锐雯、还是先被男爵移到巢穴，结果都必须活跃。
##
## godot --headless --path . --script res://tests/verify_nashor_gale_riven.gd

const GALE := "rad-163-167"       # 猎风广场
const RIVEN := "rad-173-167"      # 传奇：放逐之刃（锐雯）
const BARON := "unl-238-219"      # 纳什男爵
const WIND_MONK := "ven-101-166"  # 劲风修士：可选额外费用 [1]
const ALLY := "ogn-012-298"       # 诺克萨斯新兵（占场用）


func _set_runes(sim: Variant, n: int, domain: String, side: int = 0) -> void:
	var rf: Array = []
	for _i in range(n):
		rf.append({"domain": domain, "exhausted": false})
	sim.ps[side]["rune_field"] = rf
	sim.sync_rune_counters(side)


func _unit_by_cid(sim: Variant, cid: String, side: int) -> Dictionary:
	for u in sim.units:
		if int(u.get("side", -1)) == side and String(u.get("cid", "")) == cid:
			return u
	return {}


func _test_gale_discount_after_confirm() -> void:
	var sim: Variant = et_mk()
	sim.bf_cards[0] = {"id": GALE, "name": "猎风广场"}
	sim.bf_names[0] = "猎风广场"
	# 先站一名友军，确保战场 A 受我方控制，才能把单位打到此处。
	et_add_unit(sim, ALLY, 0, 0, sim.BF_ROW)
	sim.recompute_control()
	check(int(sim.control[0]) == 0, "G1 前提：side0 控制战场 A")

	_set_runes(sim, 3, "chaos")
	sim.ui_reactions = true
	var hand: Array = sim.ps[0]["hand"]
	hand.append(WIND_MONK)
	var hi: int = hand.size() - 1

	# 第一次 play_card 只挂起「是否支付额外费用」，尚未付款/落地。
	var opened: bool = sim.play_card(hi, 0, false, sim.BF_ROW)
	check(opened and not sim.pending_extra_cost.is_empty(),
		"G2 劲风修士应先弹可选额外费用确认")
	var played: bool = sim.resolve_extra_cost(0, true)
	check(played, "G3 确认支付后应成功打出")
	check(sim.pending_extra_cost.is_empty(), "G3 确认后待决不残留")

	# 3 枚符文：额外费用 1 + 基础 2；猎风广场 -1 后基础只付 1 → 合计 2，应剩 1。
	check(sim.ready_runes(0) == 1,
		"G4 猎风广场 -1 在确认后仍生效：3 枚应只横置 2 枚（剩 %d）" % sim.ready_runes(0))
	var monk: Dictionary = _unit_by_cid(sim, WIND_MONK, 0)
	check(not monk.is_empty(), "G5 劲风修士已进场")
	check(not monk.is_empty() and sim.bf_of(int(monk["col"]), int(monk["row"])) == 0,
		"G5 劲风修士落在战场 A（猎风广场）")
	var gale_key := "%d|0|0|gale" % sim.turn
	check(sim.bf_turn_flags.has(gale_key),
		"G6 猎风广场「每回合首个」额度已实际占用")


func _test_baron_pit_active() -> void:
	# 情况 1：打到基地（原始落点不受锐雯影响），靠男爵技能移到巢穴后转活跃。
	var s1: Variant = et_mk()
	s1.legend = {"id": RIVEN, "name": "放逐之刃", "description": ""}
	s1.legend_effect = "legend_rad_173_167"
	_set_runes(s1, 20, "chaos")
	var h1: Array = s1.ps[0]["hand"]
	h1.append(BARON)
	var ok1: bool = s1.play_card(h1.size() - 1, 0)
	check(ok1, "B1 锐雯传奇下可从基地打出纳什男爵")
	var b1: Dictionary = _unit_by_cid(s1, BARON, 0)
	check(not b1.is_empty(), "B1 男爵已进场")
	check(s1.pit_active, "B1 「男爵巢穴」已添置")
	check(not b1.is_empty() and s1.bf_of(int(b1["col"]), int(b1["row"])) == 2,
		"B1 男爵于男爵巢穴进场")
	check(not b1.is_empty() and not bool(b1.get("exhausted", true)),
		"B1 男爵在巢穴确立控制后应以活跃状态进场")
	check(int(s1.control[2]) == 0, "B1 巢穴归 side0 控制")

	# 情况 2：打到锐雯已控制的战场 A → 锐雯替换先令其活跃，男爵再被移到巢穴。
	var s2: Variant = et_mk()
	s2.legend = {"id": RIVEN, "name": "放逐之刃", "description": ""}
	s2.legend_effect = "legend_rad_173_167"
	et_add_unit(s2, ALLY, 0, 0, s2.BF_ROW)
	s2.recompute_control()
	check(int(s2.control[0]) == 0, "B2 前提：side0 控制战场 A")
	_set_runes(s2, 20, "chaos")
	var h2: Array = s2.ps[0]["hand"]
	h2.append(BARON)
	var ok2: bool = s2.play_card(h2.size() - 1, 0, false, s2.BF_ROW)
	check(ok2, "B2 可把男爵打到受控战场 A")
	var b2: Dictionary = _unit_by_cid(s2, BARON, 0)
	check(not b2.is_empty(), "B2 男爵已进场")
	check(not b2.is_empty() and s2.bf_of(int(b2["col"]), int(b2["row"])) == 2,
		"B2 男爵随后被替换到男爵巢穴")
	check(not b2.is_empty() and not bool(b2.get("exhausted", true)),
		"B2 锐雯先进场 / 男爵后移巢穴，两个替换效果叠加后仍活跃")
	check(int(s2.control[2]) == 0, "B2 巢穴归 side0 控制")


func run() -> void:
	_test_gale_discount_after_confirm()
	_test_baron_pit_active()
	finish("verify_nashor_gale_riven")