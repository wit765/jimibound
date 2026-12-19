extends "res://tests/EffectTestBase.gd"
## 符刃铁砧 rad-012-167 精确回归（取消旧「近似」标注）
##  · 它是装备： [T] 必须写在 gear_t，不能写成 unit_t（否则装备区读不到）
##  · [2] + [C]（本牌领域 fury），横置并摧毁自身
##  · 打出时 / 被摧毁时 / 返还手牌离场时 → 放逐牌库顶，进入可打出窗口
##  · 窗口口径：自己回合 = 本回合结束阶段；对手回合 / 自己结束阶段 = 下个自己回合
## godot --headless --path . --script res://tests/verify_anvil_20261207.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")

const ANVIL := "rad-012-167"
const TOP_A := "ogn-004-298"
const TOP_B := "ogn-005-298"
const TOP_C := "ogn-010-298"


func mk() -> Variant:
	var s: Variant = SIM.new(DeckStore.legend_bundle(
		CARDDB.bundle_of("OGN"), "", "", "wild"), 20261207)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "hotseat"
	s.legend = {"id": "test-leg", "name": "测试传奇", "description": ""}
	s.legend_effect = ""
	s.ui_reactions = false
	s.in_end_phase = false
	return s

func add_gear(sim: Variant, side: int, cid: String) -> Dictionary:
	var g: Dictionary = {"uid": sim.uid_seq, "cid": cid, "side": side,
		"exhausted": false, "empowered": 0, "host_uid": -1,
		"card": sim.cards.get(cid, {})}
	sim.uid_seq += 1
	(sim.gear[side] as Array).append(g)
	return g

func flush_chain(sim: Variant) -> void:
	for _i in range(10):
		if not sim.pending_counter.is_empty():
			sim._ai_cycle_decide(int(sim.pending_counter.get("actor", sim.side)))
			continue
		sim._flush_deferred_triggers()
		if sim.spell_chain.is_empty():
			break
		sim._resolve_all_chain_now()

func runes(sim: Variant, side: int, n: int) -> void:
	var out: Array = []
	for i in range(n):
		out.append({"domain": "fury", "exhausted": false, "name": "测试符文"})
	sim.ps[side]["rune_field"] = out
	sim.sync_rune_counters(side)

func run() -> void:
	# ---------- E1 卡型与技能表：装备必须用 gear_t ----------
	var sim0: Variant = mk()
	var c0: Dictionary = sim0.cards.get(ANVIL, {})
	check(String(c0.get("card_type", "")) == "Gear", "E1 铁砧应为装备（Gear）")
	var eff0: Dictionary = sim0.eff_of(ANVIL)
	check(eff0.has("gear_t"), "E2 铁砧 [T] 未写入 gear_t（装备区读不到）")
	check(not eff0.has("unit_t"), "E3 铁砧 [T] 仍残留在 unit_t")
	var gt: Dictionary = eff0.get("gear_t", {})
	var ec: Dictionary = gt.get("extra_cost", {})
	check(String(gt.get("op", "")) == "destroy_self", "E4 [T] 应摧毁自身")
	check(int(gt.get("energy", 0)) == 2, "E5 [T] 法力费用应为 [2]")
	check(int(ec.get("power", 0)) == 1, "E6 [T] 符能费用应为 [C]")
	check(String(ec.get("domain", "")) == "fury", "E7 [C] 应取本牌领域 fury")

	# ---------- E8 打出时：放逐牌库顶，窗口在本回合结束阶段关闭 ----------
	var sim: Variant = mk()
	sim.ps[0]["deck"] = [TOP_A, TOP_B]
	var own0: int = int(sim.own_turn_number(0))
	var g := add_gear(sim, 0, ANVIL)
	sim.apply_on_play(0, sim.cards[ANVIL], -1, false, false, false, int(g["uid"]))
	check(sim.anvil_cards_for(0, int(g["uid"])) == [TOP_B],
		"E8 打出时未放逐牌库顶到该铁砧名下")
	check((sim.banished[0] as Array).has(TOP_B), "E9 被放逐的牌未进放逐区")
	var exp0 := int((sim.anvil_entries[0] as Dictionary).get("expire", -1))
	check(exp0 == own0,
		"E10 自己回合打出：许可应截至本回合结束阶段（expire=%d, own=%d）" % [
			exp0, own0])

	# ---------- E11 [T] 真实发动：支付 [2]+[C]，摧毁自身并再次放逐牌库顶 ----------
	runes(sim, 0, 3)
	var before_pocket: int = int(sim.anvil_cards_for(0).size())
	var ok_t: bool = sim.activate_gear(int(g["uid"]), 0)
	check(ok_t, "E11 装备 [T] 发动失败（可能仍按 unit_t / 费用口径不对）")
	check(not (sim.gear[0] as Array).has(g), "E12 发动 [T] 后装备应被摧毁")
	check(sim.anvil_cards_for(0).size() == before_pocket + 1,
		"E13 摧毁自身后的离场触发未放逐牌库顶")
	check((sim.ps[0]["rune_field"] as Array).size() == 2,
		"E14 [C] 应回收 1 枚符文（剩余符文数不符）")

	# ---------- E15 对手回合触发：窗口顺延到下一个自己回合 ----------
	var sim2: Variant = mk()
	sim2.side = 1
	sim2.ps[0]["deck"] = [TOP_A, TOP_B]
	sim2.anvil_banish_top(0, ANVIL)
	var own2: int = int(sim2.own_turn_number(0))
	check(int((sim2.anvil_entries[0] as Dictionary).get("expire", -1)) == own2 + 1,
		"E15 对手回合触发应顺延到下一个自己回合")
	check(not sim2.play_anvil_card(0, TOP_B), "E16 对手回合不应能打出被放逐的牌")

	# ---------- E17 自己的结束阶段触发：顺延到下一个自己回合 ----------
	var sim3: Variant = mk()
	sim3.ps[0]["deck"] = [TOP_A, TOP_B]
	sim3.in_end_phase = true
	sim3.anvil_banish_top(0, ANVIL)
	check(int((sim3.anvil_entries[0] as Dictionary).get("expire", -1)) \
			== sim3.own_turn_number(0) + 1,
		"E17 自己的结束阶段触发应顺延到下一个自己回合")
	check(not sim3.play_anvil_card(0, TOP_B), "E18 结束阶段不应能打出被放逐的牌")
	sim3.in_end_phase = false

	# ---------- E19 返还手牌（离场）也会放逐牌库顶 ----------
	var sim4: Variant = mk()
	sim4.ps[0]["deck"] = [TOP_A, TOP_B]
	var g4 := add_gear(sim4, 0, ANVIL)
	sim4._return_gear_to_hand(int(g4["uid"]))
	check(sim4.anvil_cards_for(0, int(g4["uid"])) == [TOP_B],
		"E19 装备返还手牌离场时未触发放逐牌库顶")
	check((sim4.ps[0]["hand"] as Array).has(ANVIL), "E20 装备未返回手牌")

	# ---------- E22 点铁砧弹窗：同时给出「打出放逐牌」与「发动 [T]」 ----------
	var sim6: Variant = mk()
	runes(sim6, 0, 3)
	sim6.ps[0]["deck"] = [TOP_A, TOP_B]
	var g6 := add_gear(sim6, 0, ANVIL)
	sim6.apply_on_play(0, sim6.cards[ANVIL], -1, false, false, false, int(g6["uid"]))
	check(sim6.anvil_cards_for(0, int(g6["uid"])) == [TOP_B],
		"E22a 点铁砧前，该铁砧名下的牌不对")
	check(sim6.open_anvil_choice(0, int(g6["uid"])), "E22 点铁砧未打开选择浮层")
	var acts6: Array = sim6.pending_target.get("option_actions", [])
	var idx_gear := -1
	var idx_play := -1
	for i in range(acts6.size()):
		var a6: Dictionary = acts6[i]
		if String(a6.get("type", "")) == "gear_activate":
			idx_gear = i
		elif String(a6.get("type", "")) == "anvil_play":
			idx_play = i
	check(idx_play >= 0, "E23 弹窗缺少「打出放逐牌」选项")
	check(idx_gear >= 0, "E24 弹窗缺少「发动 [T]」选项（铁砧在场时 [T] 会失去入口）")
	if idx_gear >= 0:
		var c6: Dictionary = acts6[idx_gear].get("cost", {})
		check(int(c6.get("energy", 0)) == 2 and int(c6.get("power", 0)) == 1 \
				and String(c6.get("domain", "")) == "fury",
			"E25 弹窗 [T] 费用口径不对：%s" % str(c6))
		var before6: int = int(sim6.anvil_cards_for(0).size())
		sim6.resolve_target_index(0, idx_gear)
		check(not (sim6.gear[0] as Array).has(g6),
			"E26 弹窗选「发动 [T]」后铁砧应被摧毁")
		check(sim6.anvil_cards_for(0).size() == before6 + 1,
			"E27 弹窗发动 [T] 后未触发放逐牌库顶")

	# ---------- E28 铁砧已离场时的兜底入口：只有打出选项，没有 [T] ----------
	var sim7: Variant = mk()
	sim7.ps[0]["deck"] = [TOP_A, TOP_B]
	sim7.anvil_banish_top(0, ANVIL)
	check(sim7.open_anvil_choice(0), "E28 兜底入口未打开选择浮层")
	var has_gear_opt := false
	for a7 in (sim7.pending_target.get("option_actions", []) as Array):
		if String((a7 as Dictionary).get("type", "")) == "gear_activate":
			has_gear_opt = true
	check(not has_gear_opt, "E29 铁砧不在场时不应出现「发动 [T]」")

	# ---------- E30 两张铁砧的放逐区不共通：各自只能打自己放逐的牌 ----------
	var sim8: Variant = mk()
	sim8.ps[0]["deck"] = [TOP_A, TOP_B, TOP_C]
	var ua := add_gear(sim8, 0, ANVIL)
	var ub := add_gear(sim8, 0, ANVIL)
	sim8.anvil_banish_top(0, ANVIL, int(ua["uid"]))   # 牌库顶 TOP_C
	sim8.anvil_banish_top(0, ANVIL, int(ub["uid"]))   # 牌库顶 TOP_B
	check(sim8.anvil_cards_for(0, int(ua["uid"])) == [TOP_C],
		"E30 铁砧 A 的牌池混入了别的铁砧的牌：%s" % str(sim8.anvil_cards_for(0, int(ua["uid"]))))
	check(sim8.anvil_cards_for(0, int(ub["uid"])) == [TOP_B],
		"E31 铁砧 B 的牌池混入了别的铁砧的牌：%s" % str(sim8.anvil_cards_for(0, int(ub["uid"]))))
	check(not sim8.play_anvil_card(0, TOP_B, int(ua["uid"])),
		"E32 铁砧 A 不应能打出铁砧 B 放逐的牌")
	check(sim8._anvil_entry_index(0, TOP_C, int(ua["uid"])) >= 0,
		"E33 铁砧 A 找不到自己放逐的牌")
	sim8.open_anvil_choice(0, int(ua["uid"]))
	var cids8: Array = []
	for a8 in (sim8.pending_target.get("option_actions", []) as Array):
		if String((a8 as Dictionary).get("type", "")) == "anvil_play":
			cids8.append(String((a8 as Dictionary).get("cid", "")))
	check(cids8 == [TOP_C], "E34 点铁砧 A 的弹窗应只出现它放逐的 TOP_C：%s" % str(cids8))
	# 铁砧 A 离场后：它放逐的牌仍可在许可期内打出（兜底），但铁砧 B 仍不能碰。
	(sim8.gear[0] as Array).erase(ua)
	check(sim8.anvil_cards_for(0).has(TOP_C),
		"E42 铁砧离场后它放逐的牌应仍可通过兜底入口打出")
	check(not sim8.anvil_cards_for(0, int(ub["uid"])).has(TOP_C),
		"E43 铁砧 B 不应接管已离场铁砧 A 放逐的牌")

	# ---------- E35 对手的放逐区不进我的弹窗 ----------
	var sim9: Variant = mk()
	sim9.ps[1]["deck"] = [TOP_A, TOP_B]
	var uc := add_gear(sim9, 1, ANVIL)
	sim9.side = 1
	sim9.anvil_banish_top(1, ANVIL, int(uc["uid"]))
	sim9.side = 0
	check(sim9.anvil_cards_for(0).is_empty(), "E35 我方看不到对手铁砧放逐的牌")
	check(not sim9.open_anvil_choice(0), "E36 对手的铁砧牌不应出现在我方弹窗")
	check(sim9.anvil_cards_for(1, int(uc["uid"])) == [TOP_B],
		"E37 对手自己的铁砧牌池应正常")

	# ---------- E38 on-play 上链后仍保留来源铁砧 ----------
	var sim10: Variant = mk()
	sim10.ui_reactions = true
	sim10.ps[0]["deck"] = [TOP_A, TOP_B]
	var g10 := add_gear(sim10, 0, ANVIL)
	sim10.apply_on_play(0, sim10.cards[ANVIL], -1, false, false, false, int(g10["uid"]))
	flush_chain(sim10)
	check(sim10.anvil_cards_for(0, int(g10["uid"])) == [TOP_B],
		"E38 on-play 上链结算后丢失了来源铁砧：%s" % str(sim10.anvil_entries))

	# ---------- E39 打出后离开放逐区，记录同步移除 ----------
	var sim11: Variant = mk()
	runes(sim11, 0, 3)
	sim11.ps[0]["deck"] = [TOP_A, TOP_C]
	var g11 := add_gear(sim11, 0, ANVIL)
	sim11.anvil_banish_top(0, ANVIL, int(g11["uid"]))   # 牌库顶 TOP_C（2 费单位）
	var ok11: bool = sim11.play_anvil_card(0, TOP_C, int(g11["uid"]))
	check(ok11, "E39 付得起费用时未能从铁砧放逐区打出")
	check(not (sim11.banished[0] as Array).has(TOP_C),
		"E40 打出的牌仍留在放逐区")
	check(sim11.anvil_cards_for(0, int(g11["uid"])).is_empty(),
		"E41 打出的牌仍留在铁砧可打出列表")

	# ---------- E21 本回合结束 → 窗口关闭 ----------
	var sim5: Variant = mk()
	sim5.ps[0]["deck"] = [TOP_A, TOP_B]
	sim5.apply_on_play(0, sim5.cards[ANVIL], -1)
	check(sim5.anvil_cards_for(0).size() == 1, "E21a 预置放逐牌失败")
	sim5.end_turn()
	check(sim5.anvil_cards_for(0).is_empty(),
		"E21 自己回合结束阶段开始后窗口应关闭")

	print("anvil verify: %d pass / %d fail" % [passc, fails.size()])
	for f in fails:
		print("FAIL: ", f)
	quit(0 if fails.is_empty() else 1)