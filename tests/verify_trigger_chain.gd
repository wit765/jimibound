extends "res://tests/EffectTestBase.gd"
## 触发式技能入链（383.3 / 340.1 后发先至）回归：
##   * 同时触发的技能按 383.3.d.1：回合玩家先入链，后入链者先结算；
##   * 控潮者 + 薇古丝「冷眼旁观」两个回合方向；
##   * 黛安娜「法术对决开始」触发压在法术上方，先于法术结算；
##   * 触发式技能不是法术，但仍可反制它下方的法术。
## godot --headless --path . --script res://tests/verify_trigger_chain.gd

func runes_for(sim, cid) -> Array:
	var c = sim.cards[cid]
	var e = int(c.get("energy", 0))
	var pw = int(c.get("power", 0))
	var pd = String(c.get("power_domain", ""))
	var arr := []
	for i in range(maxi(e, 1)):
		arr.append({"domain": "fury", "exhausted": false})
	for i in range(pw):
		arr.append({"domain": pd if pd != "" else "chaos", "exhausted": false})
	return arr

func add_unit(sim, cid, side, col, row, ex) -> Dictionary:
	var c = sim.cards[cid]
	var u := {"uid": sim.uid_seq, "cid": cid, "side": side, "col": col, "row": row,
		"exhausted": ex, "damage": 0, "buff_s": 0, "move_count": 0, "immune": false, "card": c}
	sim.uid_seq += 1
	sim.units.append(u)
	return u

func reset(sim) -> void:
	sim.units.clear()
	sim.winner = -1
	sim.side = 0
	sim.phase = "MAIN"
	sim.play_ban = [false, false]
	sim.pending_discard = {}
	sim.pending_target = {}
	sim.pending_peek = {}
	sim.pending_alt_play = {}
	sim.pending_counter = {}
	sim.spell_chain.clear()
	sim.pending_combat_showdown = {}
	sim.pending_damage = {}
	sim.pending_attack = {}
	sim.pending_battles.clear()
	sim._combat_active = false
	sim.deferred_trigger_items.clear()
	sim._end_turn_resume = -1
	sim.duel_active = false
	sim.pass_count = 0
	sim.ps[0]["score"] = 0
	sim.ps[1]["score"] = 0
	sim.ps[1]["hand"] = []
	sim.recompute_control()

## 触发式技能入链后人类会拿到「让过」确认窗；测试里自动让过把链推到底。
func pump_chain(sim) -> void:
	var guard := 0
	while (not sim.pending_counter.is_empty() or not sim.spell_chain.is_empty() \
			or not sim.deferred_trigger_items.is_empty()) and guard < 30:
		guard += 1
		if not sim.pending_counter.is_empty():
			sim.decline_counter(int(sim.pending_counter.get("actor", -1)))
		else:
			sim._flush_deferred_triggers()
			if not sim.spell_chain.is_empty():
				sim._resolve_all_chain_now()


func unit_of(sim, cid: String) -> Dictionary:
	for u in sim.units:
		if String(u["cid"]) == cid:
			return u
	return {}

func log_index(sim, needle: String) -> int:
	for i in range(sim.lines.size()):
		if String(sim.lines[i]["m"]).contains(needle):
			return i
	return -1


func log_index_from(sim, needle: String, from: int) -> int:
	for i in range(maxi(0, from), sim.lines.size()):
		if String(sim.lines[i]["m"]).contains(needle):
			return i
	return -1

func run() -> void:
	var packed: PackedScene = load("res://scenes/Battle.tscn")
	var inst: Control = packed.instantiate()
	root.add_child(inst)
	await process_frame
	inst._skip_mulligan()
	await process_frame
	var sim = inst.sim
	sim.ui_reactions = true

	# ---------- 1. 控潮者的回合：控潮先入链 → 薇古丝先结算 → 只拉队友 ----------
	reset(sim)
	add_unit(sim, "unl-150-219", 1, 1, 3, true)   # 对手薇古丝
	var ally1 := add_unit(sim, "ogn-001-298", 0, 1, 3, true)
	sim.recompute_control()
	sim.ps[0]["hand"] = ["ogn-199-298"]
	sim.ps[0]["rune_field"] = runes_for(sim, "ogn-199-298")
	sim.play_card(0, 2, false, 5)
	var src1 := unit_of(sim, "ogn-199-298")
	# 上链前先选换位目标
	if String(sim.pending_target.get("kind", "")) != "swap_confirm":
		fails.append("T1 控潮者应先问是否使用技能（pending=%s）" % str(sim.pending_target))
	elif not sim.spell_chain.is_empty():
		fails.append("T1 选目标前不应入链（chain=%d）" % sim.spell_chain.size())
	else:
		sim.resolve_target_index(0, 0)   # 使用技能
		if String(sim.pending_target.get("kind", "")) != "swap_preconfirm":
			fails.append("T1 确认后应先选换位目标（pending=%s）" % str(sim.pending_target))
		sim.resolve_target(0, int(ally1["uid"]))
		pump_chain(sim)
		if src1.is_empty() or not bool(src1.get("stunned", false)) \
				or int(src1.get("move_locked_turn", -1)) != sim.turn:
			fails.append("T1 薇古丝应先结算（控潮者应已晕 + 锁移动）")
		elif sim.loc_of(src1) != sim.LOC_BASE:
			fails.append("T1 被锁的控潮者不应移动（loc=%s）" % sim.loc_of(src1))
		elif sim.loc_of(ally1) != sim.LOC_BASE:
			fails.append("T1 只应把队友拉到控潮者身边（ally=%s）" % sim.loc_of(ally1))
		elif not sim.spell_chain.is_empty():
			fails.append("T1 换位结算后链应清空（chain=%d）" % sim.spell_chain.size())
		else:
			passc += 1

	# ---------- 2. 薇古丝的回合：薇古丝先入链 → 控潮后发先至 ----------
	reset(sim)
	add_unit(sim, "unl-150-219", 1, 4, 3, true)   # 回合玩家（side 1）的薇古丝（放 bf1）
	var ally2 := add_unit(sim, "ogn-001-298", 0, 2, 5, true)
	sim.ambush[0] = ["ogn-199-298"]
	sim.ambush_loc[0] = ["bf0"]
	# 待命牌所在战场必须由己方控制：468.5.c 失守时会把它清进废纸堆，
	# recompute_control() 里就会执行清理（旧测试没给 bf0 留控制单位，必然被清）。
	# 注意别和薇古丝同格：双方都有单位时 control 会维持旧归属（NO_CTRL）。
	add_unit(sim, "ogn-012-298", 0, 0, 3, true)
	sim.recompute_control()
	sim.side = 1
	# 对手回合翻 [待命] 必须先有响应窗（优先行动权在翻牌方）。
	sim.pending_counter = {"phase": "closed", "actor": 0, "opts": [],
		"caster": 1, "cid": "ogn-003-298", "energy": 0, "power": 0}
	sim.priority_side = 0
	sim.ambush_flip(0, 0, 0)
	var src2 := unit_of(sim, "ogn-199-298")
	if src2.is_empty():
		fails.append("T2 待命翻开失败")
	elif String(sim.pending_target.get("kind", "")) != "swap_confirm":
		fails.append("T2 应先问是否使用技能（pending=%s）" % str(sim.pending_target))
	else:
		var mark2: int = sim.lines.size()
		sim.resolve_target_index(0, 0)   # 使用技能
		sim.resolve_target(0, int(ally2["uid"]))
		pump_chain(sim)
		if sim.loc_of(src2) != sim.LOC_BASE:
			fails.append("T2 控潮者应先换到友方基地（loc=%s）" % sim.loc_of(src2))
		elif sim.loc_of(ally2) != "bf0":
			fails.append("T2 友方应先换到翻开战场（loc=%s）" % sim.loc_of(ally2))
		elif not bool(src2.get("stunned", false)) \
				or int(src2.get("move_locked_turn", -1)) != sim.turn:
			fails.append("T2 换位后应补上薇古丝的眩晕 + 锁移动")
		elif not sim.spell_chain.is_empty():
			fails.append("T2 链应清空（chain=%d）" % sim.spell_chain.size())
		else:
			# 后发先至：换位战报应先于薇古丝的眩晕战报
			var i_swap := log_index_from(sim, "交换位置", mark2)
			var i_stun := log_index_from(sim, "→ 眩晕该单位", mark2)
			if i_swap < 0 or i_stun < 0 or i_swap > i_stun:
				fails.append("T2 后发先至：换位应先于眩晕结算（swap=%d stun=%d）" % [i_swap, i_stun])
			else:
				passc += 1

	# ---------- 3. 黛安娜：触发压在本法术上方，先结算 ----------
	reset(sim)
	add_unit(sim, "unl-079-219", 0, 1, 3, true)   # 黛安娜（施法者控制）
	add_unit(sim, "unl-097-219", 1, 2, 3, true)   # 目标单位（与黛安娜同战场）
	# 黛安娜「此处」：本场法术对决需要有明确的对决战场。
	sim.pending_combat_showdown = {"bf": 0, "atk": 0, "control_before": -1}
	sim.ps[0]["hand"] = ["unl-007-219"]
	sim.ps[0]["rune_field"] = runes_for(sim, "unl-007-219")
	sim.recompute_control()
	var cast3 = sim.play_spell(0, 0)
	# 指向法术上链前先选目标（prechain_spells_ui，2026-11-17 口径）：
	# 此时链还没开，选完目标才入链；黛安娜的触发仍压在法术上方先结算。
	var tgt3 := unit_of(sim, "unl-097-219")
	if not sim.pending_target.is_empty():
		sim.resolve_target(0, int(tgt3["uid"]))
	pump_chain(sim)
	# 人类支付选择：黛安娜「可支付 [1] → [洞察]」需先选「支付」。
	if not sim.pending_target.is_empty() \
			and String(sim.pending_target.get("cid", "")) == "unl-079-219":
		sim.resolve_target_index(0, 0)
	if not cast3:
		fails.append("T3 惩戒打出失败")
	elif sim.spell_chain.size() != 2 \
			or String(sim.spell_chain.back().get("trigger_kind", "")) != "duel_start_predict":
		fails.append("T3 黛安娜触发应压在法术上方（chain=%d）" % sim.spell_chain.size())
	elif sim.pending_peek.is_empty():
		fails.append("T3 应先结算黛安娜的 [洞察]")
	elif not sim.pending_target.is_empty():
		fails.append("T3 黛安娜结算前法术不应再次弹选目标（pending=%s）" % str(sim.pending_target))
	elif log_index(sim, "「黛安娜」：法术对决开始") < 0:
		fails.append("T3 战报应记录「黛安娜」：法术对决开始")
	else:
		sim.resolve_peek(0, false)
		sim.confirm_reveal(0)   # 洞察后的公开展示：确认后才继续
		if not sim.pending_peek.is_empty():
			fails.append("T3 [洞察] 完成后仍有未决看顶")
		elif not sim.pending_target.is_empty():
			fails.append("T3 目标已在上链前选定，不应再次弹选（pending=%s）" % str(sim.pending_target))
		elif int(tgt3.get("damage", 0)) != 3:
			fails.append("T3 惩戒应对目标造成 3 点伤害（damage=%d）" % int(tgt3.get("damage", 0)))
		else:
			passc += 1

	# ---------- 4. 反制仍可指定触发项下方的法术 ----------
	reset(sim)
	# 热座：否则 side 1 在 AI 模式下会立刻自动打出反制牌，来不及断言「可反制」。
	sim.mode = "hotseat"
	add_unit(sim, "unl-079-219", 0, 1, 3, true)
	add_unit(sim, "unl-097-219", 1, 5, 3, true)
	sim.ps[0]["hand"] = ["unl-007-219"]
	sim.ps[0]["rune_field"] = runes_for(sim, "unl-007-219")
	sim.ps[1]["hand"] = ["unl-106-219"]
	sim.ps[1]["rune_field"] = [{"domain": "body", "exhausted": false},
		{"domain": "body", "exhausted": false}, {"domain": "body", "exhausted": false}]
	sim.recompute_control()
	sim.play_spell(0, 0)
	# 上链前先选目标（prechain_spells_ui）→ 选完目标才开链并给出反制窗口。
	if not sim.pending_target.is_empty():
		sim.resolve_target(0, int(unit_of(sim, "unl-097-219")["uid"]))
	# 对手有理应能反制链上（触发项下方）的「惩戒」
	var opt4 = sim.counter_options(1)
	var has_counter := false
	for o in opt4:
		if String(o.get("cid", "")) == "unl-106-219":
			has_counter = true
	if not has_counter:
		fails.append("T4 反制牌应能指定触发项下方的法术（opts=%s）" % str(opt4))
	else:
		passc += 1

	# ---------- 5. 战斗开始 → 法术对决：先问进攻方，再问防守方 ----------
	reset(sim)
	sim.mode = "hotseat"
	add_unit(sim, "ogn-001-298", 0, 1, 3, true)
	add_unit(sim, "ogn-012-298", 1, 2, 3, true)
	sim.recompute_control()
	var sd5: int = sim.stat_showdowns
	sim.showdown(0, 0)
	if sim.pending_counter.is_empty() \
			or String(sim.pending_counter.get("phase", "")) != "duel_open" \
			or int(sim.pending_counter.get("actor", -1)) != 0:
		fails.append("T5 战斗开始应先问进攻方（counter=%s）" % str(sim.pending_counter))
	else:
		sim.decline_counter(0)
		if sim.pending_counter.is_empty() \
				or int(sim.pending_counter.get("actor", -1)) != 1:
			fails.append("T5 进攻方让过后应问防守方（counter=%s）" % str(sim.pending_counter))
		else:
			sim.decline_counter(1)
			if sim.stat_showdowns <= sd5:
				fails.append("T5 双方让过后应进入战斗结算")
			elif not sim.pending_combat_showdown.is_empty():
				fails.append("T5 战斗结算后对决状态应清空")
			else:
				passc += 1

	# ---------- 6. 巨神峰之巅：回合结束唤符也要作为触发式技能上链 ----------
	reset(sim)
	sim.mode = "hotseat"
	sim.ui_reactions = true
	sim.legend = {"id": "test-leg", "name": "测试传奇", "description": ""}
	sim.legend_effect = ""
	sim.bf_peak_pending = [0, 0]
	sim._end_turn_resume = -1
	sim.bf_peak_pending[0] = 2
	var rf6: Array = []
	for _r6 in range(4):
		rf6.append({"domain": "fury", "exhausted": true})
	sim.ps[0]["rune_field"] = rf6
	sim.sync_rune_counters(0)
	sim.side = 0
	sim.phase = "MAIN"
	sim.end_turn()
	var peak_on_chain := false
	for it6 in sim.spell_chain:
		if String((it6 as Dictionary).get("trigger_kind", "")) == "bf_peak_ready":
			peak_on_chain = true
	if not peak_on_chain:
		fails.append("T6 巨神峰唤符应作为触发式技能上链")
	elif int(sim.ready_runes(0)) != 0:
		fails.append("T6 链结算前符文不应被唤醒")
	else:
		var g6 := 0
		while (not sim.pending_counter.is_empty() or not sim.spell_chain.is_empty()) \
				and g6 < 12:
			g6 += 1
			if not sim.pending_counter.is_empty():
				sim.decline_counter(int(sim.pending_counter.get("actor", -1)))
			else:
				sim._resolve_all_chain_now()
		if int(sim.ready_runes(0)) != 2:
			fails.append("T6 链结算后应唤醒 2 枚符文（实际 %d）" % int(sim.ready_runes(0)))
		elif int(sim.side) != 1:
			fails.append("T6 回合结束的后半段应交给对手（side=%d）" % int(sim.side))
		else:
			passc += 1

	# ---------- 7. 对手传奇技能：链项必须用对手的传奇 id / 名字 ----------
	reset(sim)
	sim.mode = "hotseat"
	sim.ui_reactions = true
	sim.legend = {"id": "legend_player", "name": "刀锋舞者", "description": ""}
	sim.legend_effect = ""
	sim.legend_name_side[1] = "虚空遁地兽"
	sim.custom_opp_legend_id = "unl-238-219"
	sim.spell_chain.clear()
	var ok7: bool = sim.legend_trigger("conquer", 1, {})
	if not ok7 or sim.spell_chain.size() != 1:
		fails.append("T7 对手传奇征服触发应入链（chain=%d）" % sim.spell_chain.size())
	else:
		var it7: Dictionary = sim.spell_chain.back()
		if String(it7.get("cid", "")) != "unl-238-219":
			fails.append("T7 对手传奇链项应使用对手传奇 id（实际 %s）" % String(it7.get("cid", "")))
		elif sim.card_name(String(it7.get("cid", ""))) == "刀锋舞者":
			fails.append("T7 对手传奇链项不应显示成玩家的传奇名")
		else:
			passc += 1
	sim.custom_opp_legend_id = ""
	sim.legend_name_side[1] = ""
	sim.spell_chain.clear()

	# T8 薇古丝「冷眼旁观」只响应对手打出**单位**；装备上链不能顺带触发她。
	reset(sim)
	add_unit(sim, "unl-150-219", 1, 1, 3, true)
	var gear_trigs: Array = sim._collect_play_triggers(0, "unl-039-219", -1, false, false)
	var gear_stun := false
	for it8 in gear_trigs:
		if String((it8 as Dictionary).get("kind", "")) == "opp_stun":
			gear_stun = true
	if gear_stun:
		fails.append("T8 打出装备不应触发薇古丝")
	else:
		passc += 1
	var unit_trigs: Array = sim._collect_play_triggers(0, "ogn-037-298", 999, false, false)
	var unit_stun := false
	for it8b in unit_trigs:
		if String((it8b as Dictionary).get("kind", "")) == "opp_stun":
			unit_stun = true
	if unit_stun:
		passc += 1
	else:
		fails.append("T8b 打出单位应触发薇古丝")
	sim.units.clear()

	# T9 [百炼] 可选确认不能在闭环响应窗里抢弹 pending_target：
	# 否则 UI 的 _pending_chain_block() 会冻结 AI 节拍，链停在「结算中」。
	reset(sim)
	var wm_u := add_unit(sim, "sfd-099-221", 0, 0, 3, true)
	sim.gear[0].append({"uid": 90001, "cid": "sfd-009-221", "host_uid": -1,
		"empowered": 0, "card": sim.cards.get("sfd-009-221", {})})
	sim.pending_weaponmaster = [{"side": 0, "uid": int(wm_u["uid"])}]
	sim.pending_counter = {"phase": "closed", "actor": 1, "opts": []}
	sim._process_weaponmaster_queue()
	if sim.pending_target.is_empty() and sim.pending_weaponmaster.size() == 1:
		passc += 1
	else:
		fails.append("T9 闭环响应窗未关闭时百炼不应弹 pending_target")
	sim.pending_counter = {}
	sim._process_weaponmaster_queue()
	if not sim.pending_target.is_empty():
		passc += 1
	else:
		fails.append("T9b 响应窗关闭后百炼应弹出 pending_target")
	sim.pending_target = {}
	sim.pending_weaponmaster = []
	sim.gear[0].clear()

	# T10 奥恩：顶 4 张没有装备也必须弹「看顶」交互；全部暗置 + 全部回收。
	reset(sim)
	sim.ps[0]["deck"] = ["ogn-029-298", "ogn-037-298", "ogn-016-298", "ogn-010-298"]
	var deck_before: int = (sim.ps[0]["deck"] as Array).size()
	sim._open_peek_pick_pending(0, "sfd-058-221", {"n": 4, "only_gear": true})
	if String(sim.pending_target.get("kind", "")) == "peek_pick" \
			and (sim.pending_target.get("options", []) as Array).is_empty() \
			and (sim.pending_target.get("seen", []) as Array).size() == 4:
		passc += 1
	else:
		fails.append("T10 顶 4 张无装备时奥恩仍应弹出看顶待决（选项为空、seen=4）")
	sim.resolve_target_index(0, 0)
	if sim.pending_target.is_empty() \
			and (sim.ps[0]["deck"] as Array).size() == deck_before:
		passc += 1
	else:
		fails.append("T10b 全部回收后待决应清空且牌库张数不变")
	sim.ps[0]["deck"] = []

	if fails.is_empty():
		print("TRIGGER_CHAIN PASS %d/%d" % [passc, passc])
	else:
		for f in fails:
			print("TRIGGER_CHAIN FAIL: " + String(f))
		print("TRIGGER_CHAIN FAIL")
	root.remove_child(inst)
	inst.free()
	quit()