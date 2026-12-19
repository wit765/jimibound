extends "res://tests/EffectTestBase.gd"
## 回归（2026-12-08 维护者）：铁男专法「轮回绝境」（rad-144-167）必须有选择窗口。
## 官方文本：给予一名敌方单位本回合 [S]-2，并给予一名友方单位本回合 [S]+2；
## 然后让这两名单位以自身战力互相造成伤害。
## 旧实现直接取 _rad_units 的 e2[0]/a2[0]，玩家/AI 都没有选择窗口。
## godot --headless --path . --script res://tests/verify_rad_fight_pick.gd

const SIM := preload("res://scripts/BattleSim.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")



func add_unit(sim: Variant, cid: String, side: int, loc: String, might: int) -> Dictionary:
	var c: Dictionary = (sim.cards.get(cid, {}) as Dictionary).duplicate(true)
	c["might"] = might
	var u: Dictionary = {"uid": sim.uid_seq, "cid": cid, "side": side,
		"col": 3, "row": 3, "exhausted": false, "damage": 0, "buff_s": 0,
		"move_count": 0, "immune": false, "card": c, "empowered": 0}
	sim.uid_seq += 1
	sim.units.append(u)
	sim.place_unit(u, loc)
	return u


func run() -> void:
	var bundle: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	var sim = SIM.new(bundle, 20261208,
		{"mode": "hotseat", "format": "normal", "first_side": 0})
	sim.ui_reactions = true
	sim.prechain_spells_ui = true
	sim.ai_both_sides = false
	sim.finish_mulligan()
	sim.units.clear()
	sim.winner = -1
	sim.side = 0
	sim.phase = "MAIN"
	sim.spell_chain.clear()
	sim.pending_counter = {}
	sim.pending_combat_showdown = {}
	sim.pending_target = {}
	sim.ps[0]["score"] = 0
	sim.ps[1]["score"] = 0
	sim.ps[0]["hand"] = ["rad-144-167"]
	sim.ps[1]["hand"] = []
	sim.ps[0]["rune_field"] = [
		{"domain": "order", "exhausted": false},
		{"domain": "order", "exhausted": false}]
	sim.ps[0]["rune_deck"] = []
	sim.ps[1]["rune_field"] = []
	sim.ps[1]["rune_deck"] = []
	sim.sync_rune_counters(0)
	sim.sync_rune_counters(1)

	var enemy := add_unit(sim, "ogn-001-298", 1, "bf0", 3)
	var ally := add_unit(sim, "ogn-010-298", 0, "bf0", 2)
	sim.recompute_control()

	var played: bool = sim.play_card(0, 0)
	check(played, "轮回绝境：可以打出")
	# 法术先上链；对手让过后进入结算，此时才挂出目标选择。
	var settle := 0
	while sim.pending_target.is_empty() and settle < 20:
		settle += 1
		if not sim.pending_counter.is_empty():
			var c_actor := int(sim.pending_counter.get("actor", -1))
			if c_actor >= 0:
				sim.decline_counter(c_actor)
			else:
				sim.pending_counter = {}
		elif not sim.spell_chain.is_empty():
			sim._resolve_all_chain_now()
		else:
			break
	check(String(sim.pending_target.get("kind", "")) == "rad_fight_enemy",
		"轮回绝境：先弹出「选择敌方单位」窗口（旧版直接自动选第一个）")
	var eopts: Array = sim.pending_choice_options(0)
	check(eopts.size() == 1 and int((eopts[0] as Dictionary).get("uid", -1)) == int(enemy["uid"]),
		"轮回绝境：敌方候选只包含真实敌方单位")

	# 选敌方目标；若有反制窗口，先让对手放弃。
	sim.resolve_target(0, int(enemy["uid"]))
	var guard := 0
	while not sim.pending_counter.is_empty() and guard < 8:
		guard += 1
		var actor := int(sim.pending_counter.get("actor", -1))
		if actor >= 0:
			sim.decline_counter(actor)
		else:
			sim.pending_counter = {}
	check(String(sim.pending_target.get("kind", "")) == "rad_fight_ally",
		"轮回绝境：敌方选定后弹出「选择友方单位」窗口")
	var aopts: Array = sim.pending_choice_options(0)
	check(aopts.size() == 1 and int((aopts[0] as Dictionary).get("uid", -1)) == int(ally["uid"]),
		"轮回绝境：友方候选只包含真实友方单位")

	sim.resolve_target(0, int(ally["uid"]))
	check(sim.pending_target.is_empty(), "轮回绝境：两段选完不应残留待决")
	var e_now: Dictionary = sim.unit_by_id(int(enemy["uid"]))
	var a_now: Dictionary = sim.unit_by_id(int(ally["uid"]))
	check(e_now.is_empty(), "轮回绝境：3[S] 敌方 -2 后被 2+2=4[S] 友方打死")
	check(not a_now.is_empty(), "轮回绝境：友方应存活")
	check(int(a_now.get("buff_s", 0)) == 2, "轮回绝境：友方获得本回合 [S]+2")
	check(int(a_now.get("damage", 0)) == 1,
		"轮回绝境：敌方剩余 1[S] 对友方造成 1 点伤害")

	# AI/BC 老师的自动目标分支也必须能收口（不能停在第一段的选择窗口）。
	var sim2 = SIM.new(bundle, 20261209,
		{"mode": "AI", "format": "normal", "first_side": 0})
	sim2.ui_reactions = true
	sim2.ai_both_sides = true
	sim2.finish_mulligan()
	sim2.units.clear()
	sim2.winner = -1
	sim2.side = 0
	sim2.phase = "MAIN"
	sim2.pending_target = {}
	sim2.ps[0]["hand"] = ["rad-144-167"]
	sim2.ps[1]["hand"] = []
	sim2.ps[0]["rune_field"] = [
		{"domain": "order", "exhausted": false},
		{"domain": "order", "exhausted": false}]
	sim2.ps[0]["rune_deck"] = []
	sim2.ps[1]["rune_field"] = []
	sim2.ps[1]["rune_deck"] = []
	sim2.sync_rune_counters(0)
	sim2.sync_rune_counters(1)
	var e2 := add_unit(sim2, "ogn-001-298", 1, "bf0", 3)
	var a2 := add_unit(sim2, "ogn-010-298", 0, "bf0", 2)
	sim2.recompute_control()
	sim2.play_card(0, 0)
	var g2 := 0
	while g2 < 30:
		g2 += 1
		if not sim2.pending_target.is_empty():
			sim2.auto_resolve_target(int(sim2.pending_target["side"]))
		elif not sim2.pending_counter.is_empty():
			var ac2 := int(sim2.pending_counter.get("actor", -1))
			if ac2 >= 0:
				sim2._ai_cycle_decide(ac2)
			else:
				sim2.pending_counter = {}
		elif not sim2.spell_chain.is_empty():
			sim2._resolve_all_chain_now()
		else:
			break
	check(sim2.pending_target.is_empty(), "轮回绝境：AI 自动选目标后不应卡在待决")
	check(sim2.unit_by_id(int(e2["uid"])).is_empty(),
		"轮回绝境：AI 应选出能击杀敌方的组合")
	check(not sim2.unit_by_id(int(a2["uid"])).is_empty(),
		"轮回绝境：AI 不应让友方无谓送死")

	# AI 策略（维护者 2026-12-08）：优先活跃、能去敌方战场的友方；
	# 先杀一个，再带 +2 继续打，允许身上有伤。
	var sim3 = SIM.new(bundle, 20261210,
		{"mode": "AI", "format": "normal", "first_side": 0})
	sim3.finish_mulligan()
	sim3.units.clear()
	sim3.winner = -1
	sim3.side = 0
	sim3.phase = "MAIN"
	sim3.ps[0]["hand"] = []
	sim3.ps[1]["hand"] = []
	var e3 := add_unit(sim3, "ogn-001-298", 1, "bf0", 5)
	var active_low := add_unit(sim3, "ogn-010-298", 0, "base", 2)
	var exhausted_high := add_unit(sim3, "ogn-004-298", 0, "bf0", 6)
	exhausted_high["exhausted"] = true
	sim3.recompute_control()
	var pick_a: Dictionary = sim3._ai_rad_fight_pick(0, "rad_fight_ally", int(e3["uid"]))
	check(not pick_a.is_empty() and int(pick_a["uid"]) == int(active_low["uid"]),
		"轮回绝境：AI 应优先活跃、能去敌方战场的友方，而不是只看当前战力")

	print("verify_rad_fight_pick: %d/%d passed" % [passc, passc + fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)