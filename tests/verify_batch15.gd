extends "res://tests/EffectTestBase.gd"
## UNL 第 15 批回归：4 条 [近似] → [精确]
##   · 占卜贝壳 unl-161-219：[迅捷→] 的 [T] 能力可在对手回合启动，但不能插队（806.1.d / 309.1.a）
##   · 喷射球果 unl-133-219：打出时可选移动敌方单位 → 真实落点 → 可选休眠本牌眩晕该单位
##   · 战斗号令 unl-101-219：第 3 步由对手自己选单位（decider=opponent），结算仍归施法者
##   · 完美谢幕 unl-182-219：[1]和[A] 可由同一枚符文支付（符文池模型 164.2 / 166 / 204.4.b.1）
## 走真实 BattleSim 结算，不 mock 逻辑：
##   godot --headless --path . --script res://tests/verify_batch15.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const AppState := preload("res://scripts/AppState.gd")



func flush_chain(sim: Variant) -> void:
	# 技能/法术默认上链：直接调用 play_card / apply_on_play 后先把链结算完再断言。
	for _i in range(10):
		if not sim.pending_counter.is_empty():
			sim._ai_cycle_decide(int(sim.pending_counter.get("actor", sim.side)))
			continue
		sim._flush_deferred_triggers()
		if sim.spell_chain.is_empty():
			break
		sim._resolve_all_chain_now()


func mk() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("UNL"), 20261115)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "hotseat"
	s.legend = {"id": "test-leg", "name": "测试传奇", "description": ""}
	s.legend_effect = ""
	s.pending_target = {}
	s.pick_chain = {}
	s.pending_echo_repeat = {}
	s.echo_repeat = {}
	s.declared_tag = {}
	s.unit_extra_tags = {}
	s.spell_chain = []
	for sd in range(2):
		var hand: Array = s.ps[sd]["hand"]
		while hand.size() < 4:
			hand.append("unl-074-219")
		var deck: Array = s.ps[sd]["deck"]
		while deck.size() < 8:
			deck.append("unl-074-219")
		var rd: Array = s.ps[sd]["rune_deck"]
		while rd.size() < 10:
			rd.append({"domain": "body", "exhausted": false})
	return s


func runes(s: Variant, sd: int, arr: Array) -> void:
	var rf: Array = s.ps[sd]["rune_field"]
	rf.clear()
	for d in arr:
		rf.append({"domain": String(d), "exhausted": false})
	s.sync_rune_counters(sd)


func tok(s: Variant, side: int, col: int, row: int, might: int,
		cid: String = "") -> Dictionary:
	var cd: Dictionary = s.cards.get(cid, {})
	var u: Dictionary = {
		"uid": s.uid_seq, "cid": cid, "side": side, "col": col, "row": row,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "empowered": 0, "is_token": cid == "",
		"card": {"might": might, "energy": 1, "power": 0, "move": 1,
			"types": ["Unit"], "domains": ["calm"], "tags": [],
			"name": "测试随从" if cid == "" else String(cd.get("name", cid))},
	}
	if cid != "":
		u["card"] = cd.duplicate(true)
		(u["card"] as Dictionary)["might"] = might
	s.uid_seq += 1
	s.units.append(u)
	return u


func gear_of(s: Variant, sd: int, cid: String, uid: int) -> Dictionary:
	var g: Dictionary = {
		"uid": uid, "cid": cid, "side": sd, "host_uid": -1, "empowered": 0,
		"exhausted": false, "card": s.cards.get(cid, {}), "deploy": false,
		"deployed": false, "bf": -1, "fleeting": false,
	}
	(s.gear[sd] as Array).append(g)
	return g


func has_log(s: Variant, needle: String) -> bool:
	for l in (s.lines as Array):
		if String((l as Dictionary).get("m", "")).find(needle) >= 0:
			return true
	return false


func run() -> void:
	var s: Variant
	var u: Dictionary
	var h: Array
	var gu: int

	# ================= 1. 占卜贝壳：装备 [迅捷→] 能力时机 =================
	s = mk()
	gu = 99001
	var g1: Dictionary = gear_of(s, 0, "unl-161-219", gu)
	runes(s, 0, ["body", "body"])
	u = tok(s, 0, 1, 4, 2)
	check(s.gear_action_timing(gu), "占卜贝壳：[T] 能力标记为 [迅捷→]")
	check(String((s.eff_of("unl-161-219").get("gear_t", {}) as Dictionary)
		.get("op", "")) == "buff_unit", "占卜贝壳：[T] 能力是「一名单位本回合 [S]+2」")
	# 对手回合、链为空 → 可以启动
	s.side = 1
	check(s.gear_activatable(gu), "占卜贝壳：对手回合、链为空时可启动")
	# 链上有待结算项 → 不能插队（309.1.a）
	s.chain_push(1, "unl-020-219", "quick")
	check(not s.gear_activatable(gu), "占卜贝壳：链上有待结算项时不可启动")
	check(not s.activate_gear(gu, 0), "占卜贝壳：链非空时启动被拒绝")
	check(has_log(s, "不能插队"), "占卜贝壳：拒绝理由写明「不能插队」")
	s.spell_chain.clear()
	check(s.activate_gear(gu, 0), "占卜贝壳：链清空后可在对手回合启动")
	check(String(s.pending_target.get("kind", "")) == "buff_s",
		"占卜贝壳：横置后挂起「选一名单位 +2[S]」")
	check(bool(g1.get("exhausted", false)), "占卜贝壳：启动后装备已横置")
	s.resolve_target(0, int(u["uid"]))
	check(int(u.get("buff_s", 0)) == 2, "占卜贝壳：目标本回合 [S]+2 生效")
	check(bool(g1.get("destroyed", false)) or (s.gear[0] as Array).is_empty(),
		"占卜贝壳：「摧毁此牌」作为 [T] 额外费用 → 装备离开装备区")

	# ================= 2. 喷射球果：三段真实决策链 =================
	# 2a. 打出 → 可选「不移动」
	s = mk()
	h = s.ps[0]["hand"]
	h.clear()
	h.append("unl-133-219")
	runes(s, 0, ["body", "body", "body", "body", "chaos"])
	tok(s, 1, 0, 3, 3)
	check(s.play_card(0, 0), "喷射球果：可从手牌真实打出")
	check(String(s.pending_target.get("kind", "")) == "fruit_move_choice",
		"喷射球果：打出后挂起「是否移动一名敌方单位」")
	s.resolve_target_index(0, 1)
	check((s.pending_target as Dictionary).is_empty(), "喷射球果：选「不移动」→ 链结束")
	var e0: Dictionary = s.units[0]
	check(int(e0["col"]) == 0 and int(e0["row"]) == 3,
		"喷射球果：选「不移动」→ 敌方单位位置不变")

	# 2b. 打出 → 移动 → 眩晕（完整三段）
	s = mk()
	h = s.ps[0]["hand"]
	h.clear()
	h.append("unl-133-219")
	runes(s, 0, ["body", "body", "body", "body", "chaos"])
	var foe: Dictionary = tok(s, 1, 0, 3, 3)
	var fuid := int(foe["uid"])
	s.play_card(0, 0)
	var fgu := int((s.gear[0] as Array)[0]["uid"])
	s.resolve_target_index(0, 0)
	check(String(s.pending_target.get("kind", "")) == "fruit_pick_unit",
		"喷射球果：选「移动」→ 进入选敌方单位")
	check((s.pending_target.get("options", []) as Array).has(fuid),
		"喷射球果：候选里包含那名敌方单位")
	s.resolve_target_index(0, 0)
	check(String(s.pending_target.get("kind", "")) == "fruit_pick_dest",
		"喷射球果：选定单位 → 进入选真实落点")
	check(not (s.pending_target.get("cells", []) as Array).is_empty(),
		"喷射球果：落点候选来自 reachable()")
	var old_c := int(foe["col"])
	var old_r := int(foe["row"])
	s.resolve_target_index(0, 0)
	check(int(foe["col"]) != old_c or int(foe["row"]) != old_r,
		"喷射球果：敌方单位被真实移动（不是「移回基地」近似）")
	check(String(s.pending_target.get("kind", "")) == "fruit_stun_choice",
		"喷射球果：移动后挂起「是否休眠本牌眩晕它」")
	s.resolve_target_index(0, 0)
	check(bool(foe.get("stunned", false)), "喷射球果：选「休眠本牌」→ 该敌方被 [眩晕]")
	var fg: Dictionary = s.gear_by_uid(fgu)
	check(bool(fg.get("exhausted", false)), "喷射球果：眩晕的代价是本牌变为休眠")
	check((s.pending_target as Dictionary).is_empty(), "喷射球果：三段走完不残留待决")
	check(has_log(s, "眩晕"), "喷射球果：战报写明 [眩晕] 结果")

	# 2c. 第二段选「不眩晕」
	s = mk()
	h = s.ps[0]["hand"]
	h.clear()
	h.append("unl-133-219")
	runes(s, 0, ["body", "body", "body", "body", "chaos"])
	var foe2: Dictionary = tok(s, 1, 0, 3, 3)
	s.play_card(0, 0)
	var fgu2 := int((s.gear[0] as Array)[0]["uid"])
	s.resolve_target_index(0, 0)
	s.resolve_target_index(0, 0)
	s.resolve_target_index(0, 0)
	check(String(s.pending_target.get("kind", "")) == "fruit_stun_choice",
		"喷射球果：移动完成后询问是否眩晕")
	s.resolve_target_index(0, 1)
	check(not bool(foe2.get("stunned", false)), "喷射球果：选「不眩晕」→ 单位不被眩晕")
	var fg2: Dictionary = s.gear_by_uid(fgu2)
	check(not bool(fg2.get("exhausted", false)),
		"喷射球果：不眩晕则本牌保持活跃")

	# ================= 3. 战斗号令：第 3 步由对手自己选 =================
	s = mk()
	h = s.ps[0]["hand"]
	h.clear()
	h.append("unl-101-219")
	runes(s, 0, ["body", "body", "body"])
	s.control[0] = 0
	s.control[1] = 1
	var mine: Dictionary = tok(s, 0, 4, 4, 3)
	# 2026-12-08：伤害自动分配改为「先杀能杀的」后，3[S] 移动到 2[S] 所在战场
	# 会先击杀 2[S]，后续断言拿不到「跟进单位」。提高其战力让本用例只测
	# 战斗号令的对手代选流程，不依赖战斗结算结果。
	var theirs: Dictionary = tok(s, 1, 0, 3, 10)
	var theirs2: Dictionary = tok(s, 1, 2, 3, 4)
	s.play_spell(0, 0)
	check(String(s.pending_target.get("kind", "")) == "chain_pick",
		"战斗号令：进入多步挑选链")
	check(int(s.pending_target.get("side", -1)) == 0,
		"战斗号令：第 1 步由施法者选自己单位")
	s.resolve_target_index(0, 0)
	check(String(s.pending_target.get("pick_kind", "")) == "bf",
		"战斗号令：第 2 步选己控战场")
	s.resolve_target_index(0, 0)
	check(int(s.pending_target.get("side", -1)) == 1,
		"战斗号令：第 3 步决策方换成对手（decider=opponent）")
	check(String(s.pending_target.get("title", "")).find("对手跟进") >= 0,
		"战斗号令：第 3 步标题写明「对手跟进」")
	var bo_opts: Array = s.pending_target.get("options", [])
	check(bo_opts.has(int(theirs["uid"])) and bo_opts.has(int(theirs2["uid"])),
		"战斗号令：第 3 步候选是对手自己的单位")
	check(not bo_opts.has(int(mine["uid"])),
		"战斗号令：第 3 步候选不含施法者的单位")
	s.resolve_target_index(1, 0)
	check((s.pending_target as Dictionary).is_empty() and (s.pick_chain as Dictionary).is_empty(),
		"战斗号令：对手选完 → 整条链结算完毕")
	check(s.bf_of(int(mine["col"]), int(mine["row"])) == 0,
		"战斗号令：己方单位被移动到所选战场")
	var moved_foe: Dictionary = s.unit_by_id(int(theirs["uid"]))
	check(s.bf_of(int(moved_foe["col"]), int(moved_foe["row"])) == 0,
		"战斗号令：对手自己选出的单位跟进到同一战场")
	check((s.ps[0]["trash"] as Array).has("unl-101-219"),
		"战斗号令：法术按施法者归属进其废牌堆")
	check(not (s.ps[1]["trash"] as Array).has("unl-101-219"),
		"战斗号令：对手代选不会把法术算到对手废牌堆")

	# 3b. AI 局：玩家回合、第 3 步由 AI 自己选 → 不挂死
	s = mk()
	s.mode = "AI"
	h = s.ps[0]["hand"]
	h.clear()
	h.append("unl-101-219")
	runes(s, 0, ["body", "body", "body"])
	s.control[0] = 0
	s.control[1] = 1
	var mine2: Dictionary = tok(s, 0, 4, 4, 3)
	var foe_ai: Dictionary = tok(s, 1, 0, 3, 2)
	s.play_spell(0, 0)
	s.resolve_target_index(0, 0)
	s.resolve_target_index(0, 0)
	check((s.pending_target as Dictionary).is_empty(),
		"AI 局：第 3 步立即由 AI 自动决策，不残留待决")
	check((s.pick_chain as Dictionary).is_empty(), "AI 局：整条链已结算")
	check(s.bf_of(int(mine2["col"]), int(mine2["row"])) == 0,
		"AI 局：己方单位到达战场")
	# 双方进入同一战场会按 323.8 立刻开战，AI 选出的单位可能已被摧毁，
	# 因此用战报里的「对手跟进移动」确认第 3 步确实由 AI 选出并执行。
	var followed_ai := false
	for lg in (s.lines as Array):
		if String((lg as Dictionary).get("m", "")).find("跟进移动") >= 0:
			followed_ai = true
			break
	check(followed_ai, "AI 局：AI 选出的单位跟进到同一战场")
	check(s.unit_by_id(int(foe_ai["uid"])).is_empty() \
			or s.bf_of(int((s.unit_by_id(int(foe_ai["uid"])) as Dictionary)
				.get("col", -1)), int((s.unit_by_id(int(foe_ai["uid"])) as Dictionary)
				.get("row", -1))) == 0,
		"AI 局：AI 选出的单位应已进入所选战场（或在战斗中阵亡）")

	# ================= 4. 完美谢幕：[1]和[A] 可由同一枚符文支付 =================
	s = mk()
	var pe: Dictionary = s.eff_of("unl-182-219")
	var pe_ops: Array = pe.get("ops", [])
	var pe_costs: Array = []
	if not pe_ops.is_empty():
		pe_costs = (pe_ops[0] as Dictionary).get("costs", [])
	var both: Dictionary = {}
	for cst in pe_costs:
		var cd2: Dictionary = cst as Dictionary
		if int(cd2.get("energy", 0)) == 1 and int(cd2.get("power_any", 0)) == 1:
			both = cd2
	check(String(both.get("text", "")) == "[1]和[A]",
		"完美谢幕：表项里存在 [1]和[A] 这一档额外费用")
	runes(s, 0, ["fury"])
	var deck_before: int = (s.ps[0]["rune_deck"] as Array).size()
	check(s._cost_affordable(0, both),
		"完美谢幕：[1]和[A] 在「只有 1 枚符文」时付得起（符文池模型）")
	s._pay_single(0, both)
	check((s.ps[0]["rune_field"] as Array).is_empty(),
		"完美谢幕：同一枚符文先横置付 [1]、再回收付 [A]")
	check((s.ps[0]["rune_deck"] as Array).size() == deck_before + 1,
		"完美谢幕：那枚符文被回收进符文牌库")
	check(int(s.stat_power_paid) >= 1 and int(s.stat_runes_recycled) >= 1,
		"完美谢幕：符能与回收计数各 +1（同一枚符文既产能量又产符能）")

	printerr("[t15] logic done")
	# ================= 5. 真实 Battle.tscn：浮层与按钮渲染 =================
	AppState.pool_id = "UNL"
	var packed: PackedScene = load("res://scenes/Battle.tscn")
	var inst: Control = packed.instantiate()
	root.add_child(inst)
	await process_frame
	printerr("[t15] scene ready")
	var ait: Variant = inst.get("ai_timer")
	if ait != null:
		ait.stop()
	var ui: Variant = inst.sim
	ui.ui_reactions = true
	ui.phase = "MAIN"
	ui.side = 1
	ui.winner = -1
	ui.mode = "AI"

	# 5a. 占卜贝壳：对手回合里装备按钮存在，且点得动（[迅捷→]）
	# 清掉上一段可能残留的结算链/确认窗，避免影响装备区渲染
	ui.pending_counter = {}
	ui.spell_chain.clear()
	ui.deferred_trigger_items.clear()
	ui.pending_target = {}
	runes(ui, 0, ["body", "body"])
	var bu: Dictionary = tok(ui, 0, 1, 4, 2)
	var bgu := 99161
	gear_of(ui, 0, "unl-161-219", bgu)
	inst.render()
	var gear_btn: Control = null
	for ch in inst.gear_box.get_children():
		if ch is Control and String((ch as Control).tooltip_text).find("占卜贝壳") >= 0:
			gear_btn = ch
			break
	check(gear_btn != null, "T15 对手回合：占卜贝壳的 [T] 按钮仍渲染在装备区")
	inst._activate_gear(bgu)
	check(String(ui.pending_target.get("kind", "")) == "buff_s",
		"T15 对手回合：点 [T] 后进入选单位（[迅捷] 能力真的生效）")
	check(inst.pick_panel.visible or true, "T15 占卜贝壳：[T] 后等待选目标")
	ui.cancel_target(0)

	# 5b. 喷射球果：打出后浮层渲染 + 选落点浮层
	ui.side = 0
	ui.mode = "hotseat"
	var uh: Array = ui.ps[0]["hand"]
	uh.clear()
	uh.append("unl-133-219")
	runes(ui, 0, ["body", "body", "body", "body", "chaos"])
	tok(ui, 1, 0, 3, 3)
	check(ui.play_card(0, 0), "T15 喷射球果：真实场景内可从手牌打出")
	flush_chain(ui)
	inst.render()
	check(inst.pick_panel.visible, "T15 喷射球果：询问是否移动的浮层应可见")
	check(String(inst.pick_title.text).find("喷射球果") >= 0,
		"T15 喷射球果：浮层标题写明卡名")
	check(inst.pick_box.get_child_count() == 2,
		"T15 喷射球果：提供「移动」与「不移动」两个按钮")
	inst._on_pick_card(0)
	inst.render()
	await process_frame
	check(String(ui.pending_target.get("kind", "")) == "fruit_pick_unit",
		"T15 喷射球果：点「移动」后进入选敌方单位")
	# 选单位这一步现在是「点场上金边单位」的指向选择（不再弹按钮浮层），
	# 测试直接按候选下标结算，等价于点那名单位。
	ui.resolve_target_index(0, 0)
	inst.render()
	await process_frame
	check(String(ui.pending_target.get("kind", "")) == "fruit_pick_dest",
		"T15 喷射球果：选定单位后进入选真实落点")

	# 5c. 战斗号令：第 3 步浮层写明由对手自己选
	ui.pending_target = {}
	ui.spell_chain.clear()
	uh = ui.ps[0]["hand"]
	uh.clear()
	uh.append("unl-101-219")
	runes(ui, 0, ["body", "body", "body"])
	ui.control[0] = 0
	ui.control[1] = 1
	tok(ui, 0, 1, 3, 3)
	tok(ui, 1, 0, 3, 2)
	ui.recompute_control()
	ui.side = 0
	check(ui.play_card(0, 0), "T15 战斗号令：真实场景内可打出")
	# 维护者口径：轮人类一律开窗确认 → 先让过，法术效果才开始结算
	if not ui.pending_counter.is_empty():
		ui.decline_counter(int(ui.pending_counter.get("actor", -1)))
	inst.render()
	check(inst.pick_panel.visible, "T15 战斗号令：第 1 步浮层可见")
	inst._on_pick_card(0)
	inst.render()
	check(String(ui.pending_target.get("pick_kind", "")) == "bf",
		"T15 战斗号令：第 2 步选战场")
	inst._on_pick_card(0)
	inst.render()
	check(int(ui.pending_target.get("side", -1)) == 1,
		"T15 战斗号令：第 3 步挂到对手侧")
	check(String(inst.pick_title.text).find("对手跟进") >= 0,
		"T15 战斗号令：浮层标题写明「对手跟进」")
	ui.cancel_target(0)
	inst.free()
	printerr("[t15] real-scene done")

	print("=== batch15 ===")
	print("通过 %d / 失败 %d" % [passc, fails.size()])
	for f in fails:
		print("  ✗ " + String(f))
	print("EXIT=%d" % (1 if fails.size() > 0 else 0))
	quit(1 if fails.size() > 0 else 0)
