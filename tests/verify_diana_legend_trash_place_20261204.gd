extends "res://tests/EffectTestBase.gd"
## 2026-12-04 维护者反馈：
##   1) 咂魂者 / 强行复活从废牌堆「打出」单位时，落点可以选战场，不是死磕基地；
##   2) 皎月女神的传奇 [T] 产「仅对决可用」法力——对决里付法力时优先自动发动它
##      （否则回合结束清空；不再出现「传奇扭不到头」）。
## godot --headless --path . --script res://tests/verify_diana_legend_trash_place_20261204.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")

const DIANA_LEGEND := "unl-234s-219"
const DIANA_HERO := "unl-079-219"
const SOULRENDER := "ogn-196-298"   # 咂魂者
const COMET := "unl-080-219"        # 彗（废牌堆单位）



func _mk_sim() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("ALL"), 20261204)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "AI"
	s.ai_both_sides = false
	s.log_enabled = false
	s.fx_enabled = false
	s.legend = {"id": DIANA_LEGEND, "name": "皎月女神", "description": ""}
	s.legend_effect = "皎月女神"
	s.legend_name_side = ["皎月女神", "无极剑圣"]
	s.legend_ready = [true, true]
	s.legend_t_used = [false, false]
	s.domain_identity = ["mind", "chaos"]
	s.bf_cards = [{"id": "sfd-217-221", "name": "权能之座"},
		{"id": "ven-164-166", "name": "沙蚀墓穴"}]
	s.turn = 3
	s.own_turns = [3, 3]
	s.ps[0]["score"] = 3
	s.ps[1]["score"] = 3
	s.ps[0]["hand"] = []
	s.ps[1]["hand"] = []
	s.ps[0]["rune_field"] = []
	s.ps[1]["rune_field"] = []
	s.ps[0]["rune_deck"] = ["ogn-042a-298"]
	s.ps[1]["rune_deck"] = []
	s.ps[0]["deck"] = ["ogn-095-298", "ven-061-166", "ogn-173-298"]
	s.ps[1]["deck"] = []
	s.ps[0]["trash"] = []
	s.ps[1]["trash"] = []
	s.mana_pool = [0, 0]
	s.duel_mana_pool = [0, 0]
	s.duel_active = true
	return s


func _add_unit(sim: Variant, cid: String, side: int, bf: int) -> Dictionary:
	var u: Dictionary = {
		"uid": sim.uid_seq, "cid": cid, "side": side,
		"col": sim._first_bf_col(bf) if bf >= 0 else sim._first_deploy_col(side),
		"row": sim.BF_ROW if bf >= 0 else sim.DEPLOY[side],
		"loc": "base" if bf < 0 else "bf%d" % bf,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards.get(cid, {}), "empowered": 0,
	}
	sim.uid_seq += 1
	sim.units.append(u)
	return u


# ---------- 皎月传奇对决法力 ----------

func test_duel_legend_priority() -> void:
	var sim: Variant = _mk_sim()
	_add_unit(sim, DIANA_HERO, 0, 0)
	check(sim._duel_legend_potential(0) == 1,
		"对决中、传奇活跃 → 应识别到 1 点可用对决法力")
	check(sim.energy_tap_gap(0, 1) == 0,
		"支付预览应把传奇 [T] 算进去（缺 0 枚符文）")
	check(sim.available_energy(0) >= 1,
		"可用法力应包含未发动的对决传奇 [T]")

	# 直接支付 1：应自动发动传奇、并消费掉对决专用法力。
	sim._prefer_duel_legend(0)
	check(bool(sim.legend_t_used[0]) and not bool(sim.legend_ready[0]),
		"应自动横置（休眠）皎月传奇")
	check(int(sim.duel_mana_pool[0]) == 1,
		"发动后对决专用法力应为 1（实际 %d）" % int(sim.duel_mana_pool[0]))
	sim._pay_single(0, {"energy": 1})
	check(int(sim.duel_mana_pool[0]) == 0,
		"支付 1 应优先吃掉对决专用法力（实际 %d）" % int(sim.duel_mana_pool[0]))

	# 无符文时，黛安娜的对决开始触发应能靠传奇 [T] 付 1 并洞察。
	var sim2: Variant = _mk_sim()
	_add_unit(sim2, DIANA_HERO, 0, 0)
	sim2._resolve_duel_start_trigger(0, DIANA_HERO, 1)
	check(bool(sim2.legend_t_used[0]),
		"黛安娜对决开始付 1 时应优先发动传奇 [T]")
	check(int(sim2.duel_mana_pool[0]) == 0,
		"对决开始支付的 1 应来自传奇 [T]")
	check(not sim2.pending_peek.is_empty() or not sim2.pending_target.is_empty(),
		"支付后应进入洞察/展示流程")

	# 传奇已用且没有符文 → 不再凭空支付。
	var sim3: Variant = _mk_sim()
	_add_unit(sim3, DIANA_HERO, 0, 0)
	sim3.legend_t_used[0] = true
	sim3.legend_ready[0] = false
	sim3._resolve_duel_start_trigger(0, DIANA_HERO, 1)
	check(int(sim3.duel_mana_pool[0]) == 0,
		"传奇不可用时不应产生对决法力")


# ---------- 咂魂者：废牌堆单位可选战场 ----------

func _setup_soulrender() -> Variant:
	var sim: Variant = _mk_sim()
	sim.duel_active = false
	var src := _add_unit(sim, SOULRENDER, 0, 0)   # 咂魂者已在 A
	sim.control = [0, -1, -1]
	sim.ps[0]["rune_field"] = [{"domain": "mind", "exhausted": false}]
	sim.ps[0]["trash"] = [COMET, "ogn-095-298"]
	sim.pending_target = {"side": 0, "kind": "trash_play_power",
		"src_uid": int(src["uid"]), "cid": SOULRENDER,
		"spell": false, "options": [COMET, "ogn-095-298"]}
	return sim


## 山隐之焰 / 虚空之女：支付「用途匹配」的费用时也要自动发动传奇 [T]。
func _mk_legend_sim(lname: String, lid: String) -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("ALL"), 20261204)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "AI"
	s.ai_both_sides = false
	s.log_enabled = false
	s.fx_enabled = false
	s.legend = {"id": lid, "name": lname, "description": ""}
	s.legend_effect = lname
	s.legend_name_side = [lname, "无极剑圣"]
	s.legend_ready = [true, true]
	s.legend_t_used = [false, false]
	s.duel_active = false
	s.ps[0]["rune_field"] = []
	s.ps[0]["trash"] = []
	s.ps[0]["deck"] = []
	s.ps[0]["hand"] = []
	s.mana_pool = [0, 0]
	s.duel_mana_pool = [0, 0]
	s.gear_power = [0, 0]
	s.spell_power = [0, 0]
	s.spell_mana = [0, 0]
	s.unit_mana = [0, 0]
	return s


func test_ornn_legend_auto_gear() -> void:
	var sim: Variant = _mk_legend_sim("山隐之焰", "sfd-189-221")
	sim.ps[0]["rune_field"] = [
		{"domain": "calm", "exhausted": false},
		{"domain": "calm", "exhausted": false},
		{"domain": "calm", "exhausted": false},
	]
	# 打出装备本身没有符能费 → 不应提前横置传奇；[装配] 付 1 符能时才发动。
	sim.spend_runes(0, sim.cards["sfd-042-221"], 0)
	check(not bool(sim.legend_t_used[0]), "奥恩只在真正付符能（装配/装备技能）时发动 [T]")
	check(sim._cost_affordable(0, {"power": 1}, false, true),
		"0 符文时装配应能凭山隐之焰传奇 [T] 支付")
	sim._pay_single(0, {"power": 1}, "", true)
	check(bool(sim.legend_t_used[0]), "奥恩付装配符能前应自动发动传奇 [T]")
	check(int(sim.gear_power[0]) == 0, "限装备符能应被这次装配支付用掉")
	# 非装备费用（单位）：不发动奥恩传奇。
	var sim2: Variant = _mk_legend_sim("山隐之焰", "sfd-189-221")
	sim2.ps[0]["rune_field"] = [
		{"domain": "calm", "exhausted": false},
		{"domain": "calm", "exhausted": false},
	]
	sim2.spend_runes(0, sim2.cards["ogn-012-298"], 0)   # 诺克萨斯新兵 2 费
	check(not bool(sim2.legend_t_used[0]),
		"奥恩付单位费用时不应发动限装备传奇 [T]")


func test_kaisa_legend_auto_spell() -> void:
	var sim: Variant = _mk_legend_sim("虚空之女", "ogn-247-298")
	sim.ps[0]["rune_field"] = [
		{"domain": "body", "exhausted": false},
		{"domain": "body", "exhausted": false},
		{"domain": "body", "exhausted": false},
	]
	# 先打再问：1 法力 + 2 符能（法术）。
	sim.spend_runes(0, sim.cards["sfd-097-221"], 0)
	check(bool(sim.legend_t_used[0]), "卡莎付法术费用前应自动发动传奇 [T]")
	check(int(sim.spell_power[0]) == 0, "限法术符能应被这次法术支付用掉")
	# 非法术费用（单位）：不发动卡莎传奇。
	var sim2: Variant = _mk_legend_sim("虚空之女", "ogn-247-298")
	sim2.ps[0]["rune_field"] = [
		{"domain": "body", "exhausted": false},
		{"domain": "body", "exhausted": false},
	]
	sim2.spend_runes(0, sim2.cards["ogn-012-298"], 0)
	check(not bool(sim2.legend_t_used[0]),
		"卡莎付单位费用时不应发动限法术传奇 [T]")


func test_trash_play_dest_cells() -> void:
	var sim: Variant = _setup_soulrender()
	var cells: Array = sim.trash_play_dest_cells(0, COMET)
	check(cells.size() == 2, "己方控制 A 时，落点应为 基地 + A（实际 %d）" % cells.size())
	check(String((cells[0] as Dictionary)["label"]) == "基地", "第一项应是基地")
	check(int((cells[1] as Dictionary).get("bf", -1)) == 0,
		"第二项应是战场 A（实际 %s）" % [cells[1]])


func test_human_chooses_battlefield() -> void:
	var sim: Variant = _setup_soulrender()
	check(sim.resolve_target_index(0, 0), "选择废牌堆单位应成功")
	check(String(sim.pending_target.get("kind", "")) == "choice",
		"选完单位后应弹出落点选择（实际 %s）" % [sim.pending_target])
	var opts: Array = sim.pending_target.get("options", []) as Array
	var acts: Array = sim.pending_target.get("option_actions", []) as Array
	check(opts.size() == 2 and acts.size() == 2, "落点选项应为 基地 + A")
	var pick := -1
	for i in range(acts.size()):
		if String((acts[i] as Dictionary).get("type", "")) == "trash_place" \
				and int((acts[i] as Dictionary).get("cell", {}).get("bf", -1)) == 0:
			pick = i
	check(pick >= 0, "应存在「战场 A」落点选项")
	sim.resolve_target_index(0, pick)
	var placed: Dictionary = {}
	for u in sim.units:
		if String((u as Dictionary).get("cid", "")) == COMET:
			placed = u
	check(not placed.is_empty(), "废牌堆单位应已进场")
	check(int(sim.bf_of(int(placed.get("col", -1)), int(placed.get("row", -1)))) == 0,
		"应打在战场 A，而不是基地")
	check(not (sim.ps[0]["trash"] as Array).has(COMET), "废牌堆应移除该单位")
	check(sim.pending_target.is_empty(), "落点结算后不应残留待决")


func test_ai_places_automatically() -> void:
	var sim: Variant = _setup_soulrender()
	sim.ai_both_sides = true
	sim.resolve_target_index(0, 0)
	check(sim.pending_target.is_empty(), "AI 不应停在落点选择")
	var placed: Dictionary = {}
	for u in sim.units:
		if String((u as Dictionary).get("cid", "")) == COMET:
			placed = u
	check(not placed.is_empty(), "AI 应自动打出废牌堆单位")


func run() -> void:
	test_duel_legend_priority()
	test_ornn_legend_auto_gear()
	test_kaisa_legend_auto_spell()
	test_trash_play_dest_cells()
	test_human_chooses_battlefield()
	test_ai_places_automatically()
	print("DIANA_LEGEND_TRASH_PLACE_20261204 pass=%d fail=%d" % [passc, fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)