extends RefCounted
## BattleChainFlow（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _find_duel_start_trigger(sim: Variant, caster: int) -> Dictionary:
	if sim.winner != -1:
		return {}
	# 「当法术对决在此处开始时」：必须有明确的对决战场，且黛安娜位于该战场。
	# 没有战场上下文的全局法术对决不触发（官方「此处」）。
	if sim.pending_combat_showdown.is_empty():
		return {}
	var duel_bf: Variant = int(sim.pending_combat_showdown.get("bf", -1))
	if duel_bf < 0:
		return {}
	for u in sim.units:
		if int(u["side"]) != caster:
			continue
		var n: Variant = int(sim.eff_of(String(u["cid"])).get("on_duel_start_pay_predict", 0))
		if n <= 0:
			continue
		var ub: Variant = sim.bf_of(int(u["col"]), int(u["row"]))
		if ub != duel_bf:
			continue
		return {"owner": caster, "uid": int(u["uid"]), "cid": String(u["cid"]), "n": n}
	return {}


## 对决开启瞬间，双方在该战场上的「对决在此处开始」触发项（黛安娜）。
## 只要对决在她的位置开启就要能上链——不再要求「首个法术」开启对决才触发。


static func _duel_start_trigger_items(sim: Variant) -> Array:
	var out: Array = []
	for sd in [0, 1]:
		var trg: Variant = sim._find_duel_start_trigger(sd)
		if trg.is_empty():
			continue
		out.append({
			"owner": sd, "cid": String(trg["cid"]),
			"kind": "duel_start_predict",
			"payload": {"cid": String(trg["cid"]), "n": int(trg["n"])},
		})
	return out


## 黛安娜触发式技能的结算（触发式技能入链后调用）。


static func _resolve_duel_start_trigger(sim: Variant, owner: int, cid: String, n: int) -> void:
	if sim.winner != -1 or n <= 0:
		return
	# 卡面是「可支付」：人类必须自己决定是否付 [n] 进行 [洞察]。
	# AI / 策略侧保持原自动支付口径（不新增训练动作）。
	if sim.ui_reactions and sim._human_controls(owner) and not sim._ai_decides(owner):
		sim.pending_target = {"side": owner, "kind": "choice", "cid": cid,
			"src_uid": -1,
			"title": "%s：是否支付 [%d] 进行 [洞察]？" % [sim.card_name(cid), n],
			"options": ["支付 [%d] 进行洞察" % n, "不支付"],
			"option_actions": [
				{"type": "duel_start_predict_pay", "owner": owner, "cid": cid, "n": n},
				{"type": "skip"}]}
		sim.log_line("%s「%s」：法术对决开始 → 是否支付 [%d] 进行 [洞察]？" % [
			sim.side_name(owner), sim.card_name(cid), n], "sys")
		sim.changed.emit()
		return
	var cost = {"energy": n}
	# 优先用皎月的传奇 [T]（对决专用法力）付这 1 点：否则它回合结束就清空。
	sim._prefer_duel_legend(owner)
	if not sim._cost_affordable(owner, cost):
		sim.log_line("  「%s」：法术对决开始，但支付 [%d] 法力不足 → 不触发 [洞察]" % [
			sim.card_name(cid), n], "sys")
		return
	sim._pay_single(owner, cost)
	sim.sync_rune_counters(owner)
	sim.log_line("  「%s」：法术对决开始 → 支付 [%d] 进行 [洞察]" % [sim.card_name(cid), n], "good")
	sim.predict(owner, 1, cid, true)


## 人类选择「支付」后的黛安娜 [洞察] 结算（与自动支付分支同口径）。


static func _pay_duel_start_predict(sim: Variant, owner: int, cid: String, n: int) -> void:
	# 优先用皎月的传奇 [T]（对决专用法力）：但传奇横置仍按原自动规则，不弹确认。
	sim._prefer_duel_legend(owner)
	if not sim._cost_affordable(owner, {"energy": n}):
		sim.log_line("  「%s」：支付 [%d] 法力不足 → 不触发 [洞察]" % [
			sim.card_name(cid), n], "sys")
		return
	sim._pay_single(owner, {"energy": n})
	sim.sync_rune_counters(owner)
	sim.log_line("  「%s」：法术对决开始 → 支付 [%d] 进行 [洞察]" % [sim.card_name(cid), n], "good")
	sim.predict(owner, 1, cid, true)


## 兼容入口：不进链的旧路径（当前仅无交互路径会走到；链路径见 _open_counter_window）。


static func _trigger_duel_start(sim: Variant, caster: int) -> void:
	var trg: Variant = sim._find_duel_start_trigger(caster)
	if not trg.is_empty():
		sim._resolve_duel_start_trigger(caster, String(trg["cid"]), int(trg["n"]))


## 打出法术后的结算链入口。返回 true = 原法术已进结算链（结算由循环接管，
## 调用方不要再自行结算）；返回 false = 交互关闭/嵌套施放，调用方按原即时结算路径继续。


static func _open_counter_window(sim: Variant, caster: int, cid: String, paid_energy: int,
		via: String, echo: bool) -> bool:
	if not sim.ui_reactions:
		return false
	# 维护者口径（2026-11-15）：反制牌也要进结算链——反制牌可以反制反制牌。
	# 结算端 _resolve_counter_item 按 counter_target_seq 无效化链上任意项，
	# 后发先至天然形成「反制反反制」嵌套，这里不再对反制牌提前放行。
	if not sim.pending_target.is_empty() or not sim.pending_peek.is_empty() \
			or not sim.pending_discard.is_empty() or not sim.pending_repeat_exec.is_empty() \
			or not sim.pending_counter.is_empty() or sim._chain_busy:
		return false
	var c: Dictionary = sim.cards.get(cid, {})
	# 法术对决开始（308.1）：首个结算链项目进入 → 施法者获得焦点（312.2.b / 313.2）
	var duel_started: Variant = not sim.duel_active
	sim.duel_active = true
	var ct: Variant = sim._timing_flags(cid)
	var ct_kind = "normal"
	if bool(ct.get("quick", false)):
		ct_kind = "quick"
	elif bool(ct.get("reaction", false)):
		ct_kind = "reaction"
	var is_counter: Variant = sim.COUNTER_SPELLS.has(cid)
	# 反制对象 = 进入前的链尾项（不能假设它是 seq-1：链项可能已被无效化移除）。
	var counter_target_seq = -1
	if is_counter:
		counter_target_seq = int(sim._cycle_target_item().get("seq", -1))
	# 指向装备的法术：上链前没走人类预选时（AI / 无交互），自动选定真实目标，
	# 链项据此记录 target_gear_uid，供「极速反制」按真实目标判定。
	if sim._prechain_gear_uid < 0 and sim._first_gear_prechain_op(cid) != "":
		sim._prechain_gear_uid = sim._gear_prechain_auto_uid(caster, cid)
	sim.spell_chain.append({
		"side": caster, "cid": cid, "timing": ct_kind,
		"target_uid": sim._prechain_target,
		"target_gear_uid": sim._prechain_gear_uid,
		"prechain_kind": sim._prechain_kind,
		"prechain_extra": sim._prechain_extra.duplicate(true),
		# 811.1.d.2：待命翻出的法术记住原待命战场，结算时目标仍受它限制。
		"ambush_bf": int(sim.pending_spell.get("ambush_bf", -1)) \
			if via == "ambush_spell" else -1,
		"seq": sim._chain_seq, "confirmed": true, "resolving": false,
		# 确认者/所有者：获得控制权（灵魂折镜）不会改变它；
		# 攻城锤/鼓舞等「本回合打出过」按确认者结算（FAQ 36）。
		"confirm_side": caster,
		"via": via, "echo": echo, "paid_energy": paid_energy,
		"trashed": via == "play_spell" or via == "play_gear",
		"energy": int(c.get("energy", 0)), "power": int(c.get("power", 0)),
		# 反制牌项：结算时走无效化（目标=打出时的链尾），不再重放自身效果
		"counter": is_counter,
		"counter_target_seq": counter_target_seq,
	})
	sim._note_spell_confirmed(caster, cid, sim._chain_seq)
	sim._chain_seq += 1
	sim._prechain_gear_uid = -1
	sim.log_line("  「%s」进入结算链（链深 %d）· %s 获得焦点与优先行动权（312.2.b/313.2/337.4）" % [
		sim.card_name(cid), sim.spell_chain.size(), sim.side_name(caster)], "sys")
	# 法术上链的飞卡特效（与单位打出到基地同一套观感）：卡面从施法侧手牌
	# 飞向链窗。没有这条动画时，对面的法术只有链窗图标 + 战报文字，
	# 「对面在施法」这件事在棋盘上毫无感知（维护者 2026-11-18 反馈）。
	sim.fx_push("spell_play", {"side": caster, "cid": cid})
	# 黛安娜 · 皎月化身：「法术对决开始」触发式技能与法术同时入链（383.3.d）。
	# 同一玩家可自选放置顺序（通常法术先放、触发后放）→ 触发先结算（340.1）。
	if duel_started:
		var dtr: Variant = sim._find_duel_start_trigger(caster)
		if not dtr.is_empty():
			sim.spell_chain.append({
				"side": int(dtr["owner"]), "cid": String(dtr["cid"]),
				"trigger": true, "trigger_kind": "duel_start_predict",
				"payload": {"cid": String(dtr["cid"]), "n": int(dtr["n"])},
				"timing": "trigger", "seq": sim._chain_seq, "confirmed": true,
				"resolving": false, "from_trigger": true,
				"counter": false, "counter_target_seq": -1,
				"via": "trigger", "echo": false, "paid_energy": 0,
				"trashed": false, "energy": 0, "power": 0,
			})
			sim._chain_seq += 1
			sim.log_line("  「%s」的触发式技能进入结算链（法术对决开始 · 链深 %d）" % [
				sim.card_name(String(dtr["cid"])), sim.spell_chain.size()], "sys")
	sim.pass_count = 0
	sim.grant_focus(caster)   # 312.2.b / 313.2：施法者在法术对决中获得焦点
	# 337.4：最新链项的控制者获得优先行动权 → 步骤 2（执行/让过）。
	var top_owner: Variant = int((sim.spell_chain.back() as Dictionary).get("side", caster))
	sim.grant_priority(top_owner)
	# 原型口径：控制者对自己的链项不设响应窗 → 直接让过（338.1.b），
	# 优先行动权按回合顺序传给下一名玩家（312.2.d），由其决定响应或让过。
	sim._do_pass(top_owner, true)
	return true


## 优先行动权授予（312.3：无人拥有则生成，已有则接管）。


static func grant_priority(sim: Variant, s: int) -> void:
	sim.priority_side = s


## 焦点授予（313.2：获得焦点同时获得优先行动权）。


static func grant_focus(sim: Variant, s: int) -> void:
	sim.focus_side = s
	sim.grant_priority(s)


## 1v1 回合顺序的下一位玩家。


static func next_player(sim: Variant, s: int) -> int:
	return 1 - s


## 回合状态（310）：普通开环 / 普通闭环 / 法术对决开环 / 法术对决闭环。


static func turn_state(sim: Variant) -> String:
	var closed: Variant = not sim.spell_chain.is_empty()
	if sim.duel_active and closed:
		return "法术对决闭环"
	if sim.duel_active:
		return "法术对决开环"
	if closed:
		return "普通闭环"
	return "普通开环"


## 自决行动门禁（312.1 / 313.1 / 313.4）：
## 任何自决行动都需要优先行动权；法术对决开环状态还要求拥有焦点。


static func voluntary_block_reason(sim: Variant, s: int) -> String:
	if s != sim.priority_side:
		return "你没有优先行动权（当前在 %s 手中）" % sim.side_name(maxi(sim.priority_side, 0))
	if sim.duel_active and sim.spell_chain.is_empty() and s != sim.focus_side:
		return "法术对决开环状态：只有拥有焦点的玩家才能自决行动（313.1）"
	return ""


## 步骤 2：执行（338）—— 优先行动权玩家决策：响应 / 让过。
## 原型口径：链尾项是自己的牌时不自问自答，直接让过。
## 卡死诊断（AI_HANG_DEBUG=1）：标记进入的关键函数与当前待决/对决状态。


static func _hang_debug(sim: Variant, tag: String) -> void:
	if OS.get_environment("AI_HANG_DEBUG") != "1":
		return
	print("[HANG] ", tag, " side=", sim.side, " turn=", sim.turn,
		" pa=", sim.pending_actor(), " pc=", sim.pending_counter.keys(),
		" chain=", (sim.spell_chain as Array).size(), " duel=", sim.duel_active,
		" combat=", sim._combat_active, " pcs=", sim.pending_combat_showdown.keys(),
		" pdmg=", sim.pending_damage.keys(), " patk=", sim.pending_attack.keys())




static func _advance_cycle(sim: Variant) -> void:
	sim._hang_debug("advance_cycle")
	if sim.spell_chain.is_empty() or sim.winner != -1:
		return
	if not sim.pending_counter.is_empty():
		return
	var s: Variant = sim.priority_side
	if s < 0:
		sim._resolve_chain_top()
		return
	var tail: Variant = sim._cycle_target_item()
	# 触发式技能：控制者也给「上链提示」确认窗（383.3），因此先于「自己的牌自动让过」。
	# 对链上更早的法术仍可用反制牌响应（如黛安娜的触发压在法术上方时）。
	if bool(tail.get("trigger", false)):
		# 触发式技能也能被 [反应] 牌响应（例：罡风弹掉妖姬的复制目标/映像）。
		var trig_copts: Array = sim.counter_options(s)
		var trig_ropts: Array = sim.duel_react_options(s)
		var trig_opts: Array = trig_copts.duplicate()
		trig_opts.append_array(trig_ropts)
		if sim.mode == "AI" and (sim._ai_side_of(s) or not sim.ui_reactions):
			# AI：完全无牌可响应 → 若有 [待命] 先翻牌（合法响应窗），否则自动让过。
			# 英雄槽的 [伏击]/[反应] 英雄也算响应手段：有它就进 _ai_cycle_decide
			# 让英雄估值参与决策，别在这里提前让过。
			if trig_opts.is_empty() and sim.duel_react_hero_option(s).is_empty():
				if int(tail.get("side", -1)) != s:
					# 策略侧：「是否发动 [待命]」交给策略选（开窗 → 翻 / 让过）。
					if sim._policy_controls(s) and sim._ai_ambush_flip_best(s) >= 0:
						sim._open_cycle_window(s, [], "closed")
						return
					if sim._ai_ambush_flip_now(s):
						return
				sim._do_pass(s, true)
			else:
				sim._ai_cycle_decide(s)
			return
		# 人类（含触发技能的控制者）一律开窗确认——「迅捷蟹打出抽牌」这类触发不再被静默跳过
		sim._open_cycle_window(s, trig_opts, "closed")
		return
	if int(tail.get("side", -1)) == s:
		# 战斗法术对决：施法者不响应自己的牌，这是链推进而不是一次主动让过。
		# 不写「连续让过」日志，避免玩家误以为自己的响应机会被系统吃掉了。
		if not sim.pending_combat_showdown.is_empty() \
				and not bool(sim.pending_combat_showdown.get("noncombat", false)):
			sim.log_line("  （%s 不响应自己的「%s」，等待对手）" % [
				sim.side_name(s), sim.card_name(String(tail.get("cid", "")))], "sys")
			sim._do_pass(s, true, true)
		else:
			sim._do_pass(s, true)
		return
	var opts: Variant = sim.counter_options(s)
	# 反制牌没有 → 再看有没有可续招的 [反应] 法术。
	var reacts: Array = []
	if opts.is_empty():
		reacts = sim.duel_react_options(s)
	if sim.mode == "AI" and (sim._ai_side_of(s) or not sim.ui_reactions):
		# AI 侧：完全无牌可响应 → 若有 [待命] 先翻牌（合法响应窗），否则自动让过。
		# 英雄槽的 [伏击]/[反应] 英雄也算响应手段。
		if opts.is_empty() and reacts.is_empty() \
				and sim.duel_react_hero_option(s).is_empty():
			# 策略侧：「是否发动 [待命]」交给策略选（开窗 → 翻 / 让过）。
			if sim._policy_controls(s) and sim._ai_ambush_flip_best(s) >= 0:
				sim._open_cycle_window(s, [], "closed")
				return
			if sim._ai_ambush_flip_now(s):
				return
			sim._do_pass(s, true)
			return
		sim._ai_cycle_decide(s)
		return
	# 维护者口径（2026-11-15）：所有技能/法术都要开链问对手是否响应——
	# 轮到人类玩家一律开窗，哪怕手上一张能响应的牌都没有（给「让过」确认），
	# 保证每个链项都有明确的「响应 or 让过」决策环节，不再静默跳过。
	sim._open_cycle_window(s, opts if not opts.is_empty() else reacts, "closed")


## 步骤 3：让过（338.1.b / 339）。313.3：让过优先行动权保留焦点。


static func _do_pass(sim: Variant, s: int, auto: bool = false, silent: bool = false) -> void:
	sim.pass_count += 1
	if silent:
		pass
	elif auto:
		sim.log_line("  %s 让过优先行动权（连续让过 %d/%d）" % [sim.side_name(s), sim.pass_count, 2], "sys")
	else:
		sim.log_line("%s 让过优先行动权（连续让过 %d/%d）" % [sim.side_name(s), sim.pass_count, 2], "sys")
	if sim.pass_count >= 2:
		# 339.1：所有玩家依次让过且无人加项 → 步骤 4：结算
		sim._resolve_chain_top()
	else:
		# 312.2.d：按回合顺序传给下一名玩家
		sim.grant_priority(sim.next_player(s))
		sim._advance_cycle()


## 规则 338.1.b：拥有优先行动权的玩家让过（UI/AI 公开入口）。


static func pass_priority(sim: Variant, s: int) -> bool:
	if sim.pending_counter.is_empty() or s != sim.priority_side:
		return false
	sim.pending_counter = {}
	sim._do_pass(s, false)
	sim.changed.emit()
	return true


## 打开响应窗（挂起等待人类决策）。


static func _open_cycle_window(sim: Variant, actor: int, opts: Array, phase: String) -> void:
	var tail: Variant = sim._cycle_target_item()
	sim.pending_counter = {
		"phase": phase, "actor": actor, "opts": opts,
		"caster": int(tail.get("side", actor)),
		"cid": String(tail.get("cid", "")),
		"energy": int(tail.get("energy", 0)),
		"power": int(tail.get("power", 0)),
	}
	sim.log_line("%s 获得优先行动权（%s）——可响应或让过" % [sim.side_name(actor),
		"法术对决开环" if phase == "duel_open" else "闭环响应窗"], "sys")
	sim.changed.emit()


## 338.1.a：优先行动权玩家在响应窗中打出符合时机的牌（反制牌 / [反应] 法术 /
## 法术对决开环的 [迅捷]/[反应] 法术）。新项进链 → 让过重置（339.2）→ 优先行动权
## 回到新项控制者（337.4）。
## 响应窗里从手牌打出 [灵便] 装备：它虽然不是法术，但具有 [反应] 时机。
## 流程与普通打出相同：支付 → 选目标/基地 → 上链 → 结算时进场并直接贴附。


static func _cycle_react_gear(sim: Variant, s: int, hi: int, cid: String, c: Dictionary) -> bool:
	if sim.primary_type(c) != sim.CT_GEAR or not sim._gear_is_flexible(s, cid):
		return false
	if sim.play_block_reason(s, cid) != "":
		return false
	var cost = {"energy": int(c.get("energy", 0)),
		"power": int(c.get("power", 0)),
		"power_domain": String(c.get("power_domain", ""))}
	if not sim._cost_affordable(s, cost):
		return false
	var pay: Variant = sim.spend_runes(s, c)
	(sim.ps[s]["hand"] as Array).remove_at(hi)
	sim._trash_add(s, cid)
	sim.log_line("%s 以 [反应] 打出装备「%s」（[灵便]）· 法力 %d%s" % [
		sim.side_name(s), sim.card_name(cid), int(pay.get("energy", 0)),
		(" + 符能 %d" % int(pay.get("power", 0))) if int(pay.get("power", 0)) > 0 else ""], "gold")
	# 响应窗让位给「选择贴附目标/基地」；选定后装备作为新链项进入对决。
	sim.pending_counter = {}
	sim._offer_flexible_target(s, cid, pay)
	sim.changed.emit()
	return true


## 该单位能否作为 [反应] 牌在响应窗里打出：
##   · [伏击] 单位 —— 落到「有己方单位」的战场（822.1.b）；
##   · 带 [反应] 时机的单位 —— 任意时机打出（可落到你控制的战场/基地，
##     或雷恩加尔「正在进攻的战场」）。


static func _is_react_unit_card(sim: Variant, cid: String) -> bool:
	if sim._react_unit_cache.has(cid):
		return bool(sim._react_unit_cache[cid])
	var res: Variant = sim._is_unit_card(cid) and (bool(sim.eff_of(cid).get("vanguard", false)) \
		or bool(sim._timing_flags(cid).get("reaction", false)))
	sim._react_unit_cache[cid] = res
	return res


## 单位作为 [反应] 牌打出时的合法战场落点；空 = 没有战场落点。


static func _ambush_react_bfs(sim: Variant, s: int, cid: String) -> Array:
	var out: Array = []
	if not sim._is_react_unit_card(cid):
		return out
	for cell in sim.open_bf_cells(s, cid):
		var bf: Variant = sim.bf_of(int(cell["c"]), int(cell["r"]))
		if bf >= 0 and not out.has(bf):
			out.append(bf)
	return out


## 响应窗里打出 [伏击] / [反应] 单位。人类多落点时先挂 pending_target 选战场；
## AI / 无交互路径直接选一处（优先正在对决的战场）；[反应] 单位没有战场落点时落基地。


static func _cycle_react_vanguard(sim: Variant, s: int, hi: int, cid: String, phase: String) -> bool:
	if not sim._is_react_unit_card(cid):
		return false
	var bfs: Variant = sim._ambush_react_bfs(s, cid)
	# 时机门禁：单位必须以 [反应] 时机进入（[伏击] 还要求有己方单位的战场）。
	if sim.timing_block_reason(s, cid) != "" or sim.play_block_reason(s, cid) != "":
		return false
	if bfs.is_empty() and not bool(sim._timing_flags(cid).get("reaction", false)):
		return false
	var auto: Variant = not sim.ui_reactions \
		or (sim.mode == "AI" and (sim._ai_side_of(s)))
	if bfs.is_empty():
		return sim._commit_ambush_react(s, hi, -1, phase)
	if auto or bfs.size() == 1:
		var pick_bf: Variant = sim._auto_ambush_bf(s, bfs)
		# 卡兹克：敌方落单的战场优先（+2 战力 + 2 经验）。
		if sim.eff_of(cid).has("on_attack_defend_solo_enemy"):
			for b_solo in bfs:
				if sim.units_in_bf(1 - s, int(b_solo)).size() == 1 \
						and not sim.units_in_bf(s, int(b_solo)).is_empty():
					pick_bf = int(b_solo)
					break
		return sim._commit_ambush_react(s, hi, pick_bf, phase)
	sim.pending_target = {
		"side": s, "kind": "ambush_bf", "cid": cid, "hi": hi, "phase": phase,
		"options": bfs,
		"title": "[伏击]/[反应] 选择落点战场",
		"description": "官方原文：[伏击] 可以打出到「有己方单位」的战场；[反应] 单位可打出到你控制的战场。选择一处落点（也可让过，改打到基地）。",
	}
	sim.log_line("%s 准备以 [反应] 打出「%s」：先选择战场" % [
		sim.side_name(s), sim.card_name(cid)], "sys")
	sim.changed.emit()
	return true


## 自动选择伏击战场：正在战斗/对决的战场优先，其次敌方单位最多的战场。


static func _auto_ambush_bf(sim: Variant, s: int, bfs: Array) -> int:
	if bfs.is_empty():
		return -1
	if not sim.pending_combat_showdown.is_empty():
		var pb: Variant = int(sim.pending_combat_showdown.get("bf", -1))
		if bfs.has(pb):
			return pb
	var best = int(bfs[0])
	var best_n = -1
	for b in bfs:
		var n: Variant = sim.units_in_bf(1 - s, int(b)).size()
		if n > best_n:
			best_n = n
			best = int(b)
	return best


## 真正打出 [伏击] 单位：支付/落点/on-play 全走 play_card 原管线。
## pending_counter（响应窗）先暂存，由 play_card 完成付款与进场后再决定对决流程。


static func _commit_ambush_react(sim: Variant, s: int, hi: int, bf: int, phase: String = "") -> bool:
	var hand: Array = sim.ps[s]["hand"]
	if hi < 0 or hi >= hand.size():
		return false
	var cid = String(hand[hi])
	var is_rx: Variant = bool(sim._timing_flags(cid).get("reaction", false))
	if bf >= 0:
		if not sim._ambush_react_bfs(s, cid).has(bf):
			sim.log_line("%s 无法 [伏击]「%s」到该战场" % [sim.side_name(s), sim.card_name(cid)], "sys")
			return false
	elif not is_rx:
		return false
	if sim.timing_block_reason(s, cid) != "" or sim.play_block_reason(s, cid) != "":
		return false
	var pc: Dictionary = sim.pending_counter.duplicate(true)
	if phase == "":
		phase = String(pc.get("phase", ""))
	var col: Variant = sim._first_bf_col(bf) if bf >= 0 else sim._first_deploy_col(s)
	var row: Variant = sim.BF_ROW if bf >= 0 else int(sim.DEPLOY[s])
	var old_side: Variant = sim.side
	sim.pending_counter = {}
	sim.side = s
	var ok: bool = sim.play_card(hi, col, false, row, true)
	sim.side = old_side
	if not ok:
		sim.pending_counter = pc
		return false
	if bf >= 0:
		sim.log_line("%s 以 [反应] 将「%s」作为 [反应] 牌打出到 %s" % [
			sim.side_name(s), sim.card_name(cid), sim.bf_label(bf)], "gold")
	else:
		sim.log_line("%s 以 [反应] 将「%s」打出到基地" % [
			sim.side_name(s), sim.card_name(cid)], "gold")
	# 打出的 on-play 触发若已开链，等链结算时再回到对决/响应流程。
	# 选目标/可选效果挂起时同理：把回程记进待决，结算完由 _resume_react_after_choice
	# 推进（2026-12-08 战报：伏击蔚的眩晕选择窗关掉后没人再问防守方）。
	if not sim.pending_target.is_empty():
		sim.pending_target["react_resume"] = {"side": s, "phase": phase}
	if sim.pending_counter.is_empty() and sim.pending_target.is_empty() \
			and sim.pending_extra_cost.is_empty():
		if phase == "duel_open":
			sim._duel_open_after_action(s)
		elif phase == "closed":
			# 单位不是链项：本次反应已用掉，优先行动权按回合顺序传给对手。
			sim.pass_count = 0
			sim.grant_priority(1 - s)
			sim._advance_cycle()
	sim.changed.emit()
	return true


## 响应窗从英雄槽打出带 [伏击] / [反应] 时机的英雄（英雄不在手牌里，单独入口）。
## 人类多落点时挂 ambush_bf（hero=true）待决，选完由 _commit_hero_react 落地；
## AI / 无头自动选（优先正在对决的战场）。


static func cycle_react_hero(sim: Variant, s: int) -> bool:
	if sim.pending_counter.is_empty() or sim.winner != -1:
		return false
	if s != int(sim.pending_counter.get("actor", -1)) or s != sim.priority_side:
		return false
	var hs: Variant = sim.hero_for_side(s)
	if hs.is_empty() or bool(sim.hero_played[s]):
		return false
	var cid = String(hs.get("id", ""))
	if not sim._is_react_unit_card(cid):
		return false
	if sim.hero_block_reason(s) != "":
		return false
	if sim.timing_block_reason(s, cid) != "":
		return false
	var phase: Variant = String(sim.pending_counter.get("phase", "closed"))
	var bfs: Variant = sim._ambush_react_bfs(s, cid)
	if bfs.is_empty():
		# 只有带 [反应] 时机的英雄可以落基地；纯 [伏击] 必须有「有己方单位」的战场。
		if not bool(sim._timing_flags(cid).get("reaction", false)):
			return false
		return sim._commit_hero_react(s, -1, phase)
	var auto: Variant = not sim.ui_reactions or (sim.mode == "AI" and (sim._ai_side_of(s)))
	if auto or bfs.size() == 1:
		return sim._commit_hero_react(s, sim._auto_ambush_bf(s, bfs), phase)
	sim.pending_target = {"side": s, "kind": "ambush_bf", "cid": cid, "hero": true,
		"phase": phase, "options": bfs,
		"title": "[伏击] 英雄：选择落点战场",
		"description": "官方原文：[伏击] 可以打出到「有己方单位」的战场。选择一处落点。"}
	sim.log_line("%s 准备以 [反应] 从英雄槽打出「%s」：先选择战场" % [
		sim.side_name(s), sim.card_name(cid)], "sys")
	sim.changed.emit()
	return true


## 真正从英雄槽以 [反应] 打出英雄：支付/落点/on-play 全走 play_hero 原管线。


static func _commit_hero_react(sim: Variant, s: int, bf: int, phase: String = "") -> bool:
	var hs: Variant = sim.hero_for_side(s)
	if hs.is_empty() or bool(sim.hero_played[s]):
		return false
	var cid = String(hs.get("id", ""))
	var is_rx: Variant = bool(sim._timing_flags(cid).get("reaction", false))
	if bf >= 0:
		if not sim._ambush_react_bfs(s, cid).has(bf):
			sim.log_line("%s 无法 [伏击] 英雄「%s」到该战场" % [
				sim.side_name(s), sim.card_name(cid)], "sys")
			return false
	elif not is_rx:
		return false
	if sim.timing_block_reason(s, cid) != "" or sim.play_block_reason(s, cid) != "":
		return false
	var pc: Dictionary = sim.pending_counter.duplicate(true)
	if phase == "":
		phase = String(pc.get("phase", ""))
	var col: Variant = sim._first_bf_col(bf) if bf >= 0 else sim._first_deploy_col(s)
	var row: Variant = sim.BF_ROW if bf >= 0 else int(sim.DEPLOY[s])
	var old_side: Variant = sim.side
	sim.pending_counter = {}
	sim.side = s
	var ok: bool = sim.play_hero(col, s, row, false)
	sim.side = old_side
	if not ok:
		sim.pending_counter = pc
		return false
	if bf >= 0:
		sim.log_line("%s 以 [反应] 将英雄「%s」打出到 %s" % [
			sim.side_name(s), sim.card_name(cid), sim.bf_label(bf)], "gold")
	else:
		sim.log_line("%s 以 [反应] 将英雄「%s」打出到基地" % [
			sim.side_name(s), sim.card_name(cid)], "gold")
	# 打出的 on-play 触发若已开链，等链结算时再回到对决/响应流程。
	# 选目标/可选效果挂起时同理：把回程记进待决，结算完由 _resume_react_after_choice
	# 推进（2026-12-08 战报：伏击蔚的眩晕选择窗关掉后没人再问防守方）。
	if not sim.pending_target.is_empty():
		sim.pending_target["react_resume"] = {"side": s, "phase": phase}
	if sim.pending_counter.is_empty() and sim.pending_target.is_empty() \
			and sim.pending_extra_cost.is_empty():
		if phase == "duel_open":
			sim._duel_open_after_action(s)
		elif phase == "closed":
			sim.pass_count = 0
			sim.grant_priority(1 - s)
			sim._advance_cycle()
	sim.changed.emit()
	return true




static func cycle_react(sim: Variant, s: int, hi: int) -> bool:
	if sim.pending_counter.is_empty() or sim.winner != -1:
		return false
	if s != int(sim.pending_counter.get("actor", -1)) or s != sim.priority_side:
		return false
	# 新的一次施放开始：世界之壳的全局无视法盾标记只属于上一次施放。
	sim._cast_shield_ignore = false
	var phase: Variant = String(sim.pending_counter.get("phase", "closed"))
	var hand: Array = sim.ps[s]["hand"]
	if hi < 0 or hi >= hand.size():
		return false
	var ccid = String(hand[hi])
	var cc: Dictionary = sim.cards.get(ccid, {})
	if not sim.is_spell(ccid):
		if sim._cycle_react_gear(s, hi, ccid, cc):
			return true
		# [伏击] 单位：作为 [反应] 牌打出到有己方单位的战场（822.1.b）。
		return sim._cycle_react_vanguard(s, hi, ccid, phase)
	var is_counter: Variant = sim.COUNTER_SPELLS.has(ccid)
	# 羽毛旋风：二选一（无效化 / 改为四名战鹰）。人类在宣布前先选模式；
	# AI / 无头沿用默认「无效化」。选「战鹰」后按普通 [反应] 法术入链结算 ops。
	if ccid == "unl-044-219" and phase == "closed" \
			and not (int(sim._counter_mode_choice.get("hi", -1)) == hi \
				and String(sim._counter_mode_choice.get("cid", "")) == ccid):
		if sim.ui_reactions and not sim._ai_decides(s):
			sim.pending_target = {"side": s, "kind": "choice", "cid": ccid,
				"src_uid": -1,
				"options": ["无效化一个法术", "改为打出四名 1[S] 战鹰（[法盾]）"],
				"option_actions": [
					{"type": "unl044_mode", "mode": "counter", "hi": hi, "s": s},
					{"type": "unl044_mode", "mode": "tokens", "hi": hi, "s": s}],
				"title": "羽毛旋风：选择效果"}
			sim.log_line("%s「%s」：选择「无效化」或「打出四名战鹰」" % [
				sim.side_name(s), sim.card_name(ccid)], "sys")
			sim.changed.emit()
			return true
	if ccid == "unl-044-219" and int(sim._counter_mode_choice.get("hi", -1)) == hi \
			and String(sim._counter_mode_choice.get("cid", "")) == ccid:
		if String(sim._counter_mode_choice.get("mode", "counter")) == "tokens":
			is_counter = false
		sim._counter_mode_choice = {}
	if phase == "closed":
		if is_counter:
			var reason: Variant = sim.counter_card_block(s, hi)
			if reason != "":
				sim.log_line("%s 无法响应：%s" % [sim.side_name(s), reason], "sys")
				return false
		else:
			if not bool(sim._timing_flags(ccid).get("reaction", false)) \
					and not sim._spells_reaction_in_duel(s):
				return false
			if sim.play_block_reason(s, ccid) != "":
				return false
	else:
		# 法术对决开环：反制牌没有可反制对象，不能打出
		if is_counter:
			return false
		if sim.play_block_reason(s, ccid) != "":
			return false
	# 可选额外费用（浮层）：[反应] 链上打出也要让玩家选（荣耀召唤「消耗增益 → 无视费用」）。
	# 必须放在预选目标之前：预选流程若在付款前 return true，_prechain_finalize 会把
	# 已提交的目标当成「时机已变」清掉；先问付不付，再选目标，最后在入链付款处真扣。
	var ec_r: Dictionary = sim.all_kw_of(ccid).get("extra_cost", {})
	var ec_r_decided: Variant = not sim._react_extra_decision.is_empty() \
		and String(sim._react_extra_decision.get("cid", "")) == ccid \
		and int(sim._react_extra_decision.get("hi", -1)) == hi
	var ec_r_ai: Variant = not sim.ui_reactions or (sim._ai_side_of(s) and not sim._policy_controls(s))
	if not ec_r.is_empty() and not ec_r_decided \
			and sim.ui_reactions and (sim._human_controls(s) or sim._policy_controls(s)) \
			and bool(ec_r.get("optional", false)) and sim.extra_cost_affordable(s, ec_r):
		sim.pending_extra_cost = {
			"side": s, "cid": ccid, "hi": hi, "col": -1, "row": -1,
			"haste_pay": false, "via": "react", "gear_uid": -1,
			"spec": ec_r, "title": sim.card_name(ccid),
			"options": ["支付 %s" % sim.extra_cost_desc(ec_r), "不支付，按基础效果结算"],
		}
		sim.log_line("%s「%s」：等待确认额外费用（%s）" % [
			sim.side_name(s), sim.card_name(ccid), sim.extra_cost_desc(ec_r)], "sys")
		sim.changed.emit()
		return true
	# 强制「摧毁友方单位」额外费用（牺牲 unl-173-219）：[反应] 链上打出也要让玩家
	# 自己挑一个 ≥5[S] 的友方单位，而非引擎自动挑最弱。与增益浮层同款两段式：
	# 先弹卡图选择（带 uid），选定写进 _react_extra_decision 的 destroy_uid，
	# 回到本函数入链付款处由 pay_extra_cost 精确摧毁所选单位。
	if not ec_r.is_empty() and not ec_r_decided \
			and int(ec_r.get("destroy_friendly", 0)) > 0 \
			and sim.ui_reactions and sim._human_controls(s) \
			and sim.extra_cost_affordable(s, ec_r):
		var df_cands: Variant = sim._extra_cost_destroy_candidates(s, ec_r)
		var df_opts: Array = []
		var df_acts: Array = []
		for dfu in df_cands:
			df_opts.append("摧毁「%s」%d[S]" % [
				sim.card_name(String(dfu["cid"])), sim._eff_might(dfu)])
			df_acts.append({"type": "extra_cost_destroy_pick",
				"uid": int(dfu["uid"]), "cid": ccid, "hi": hi})
		df_opts.append("取消（不打出）")
		df_acts.append({"type": "extra_cost_destroy_cancel",
			"cid": ccid, "hi": hi})
		sim.pending_target = {"side": s, "kind": "choice", "cid": ccid,
			"src_uid": -1, "options": df_opts, "option_actions": df_acts,
			"title": "「%s」：选择要摧毁的友方单位（额外费用）" % sim.card_name(ccid),
			"description": "官方：你必须摧毁一名 %d[S]+ 友方单位，才能打出此牌。" % int(
				ec_r.get("destroy_friendly_min_might", 0))}
		sim.log_line("%s「%s」：选择要摧毁的 %d[S]+ 友方单位作为额外费用" % [
			sim.side_name(s), sim.card_name(ccid),
			int(ec_r.get("destroy_friendly_min_might", 0))], "sys")
		sim.changed.emit()
		return true
	if not ec_r.is_empty() and ec_r_decided \
			and not bool(sim._react_extra_decision.get("paid", false)):
		# 放弃了额外费用 → 立刻按正常费用校验（临时开「已放弃」关掉豁免）。
		# 付不起就当场撤销响应，别让玩家选完目标才发现白忙。
		sim.extra_cost_declined_cid = ccid
		var why_ec: Variant = sim.play_block_reason(s, ccid)
		sim.extra_cost_declined_cid = ""
		if why_ec != "":
			sim._react_extra_decision = {}
			sim.log_line("  「%s」：不支付额外费用且%s → 本次响应取消" % [
				sim.card_name(ccid), why_ec], "sys")
			sim.changed.emit()
			return false
	# 非反制 [反应] 牌：先选目标再入链，让对手响应窗里就能看到指向线。
	# 反制牌本身走 counter_target 选择，保持原流程。
	if not is_counter and sim.ui_reactions and sim.prechain_spells_ui \
			and sim._react_prechain_commit.is_empty():
		var pre_spec: Variant = sim._prechain_spec_for_ops(
			(sim.spell_of(ccid).get("ops", []) as Array), ccid)
		if not pre_spec.is_empty():
			var pt_sp: Dictionary = (pre_spec["pt"] as Dictionary).duplicate(true)
			pt_sp["side"] = s
			pt_sp["kind"] = String(pre_spec["kind"])
			pt_sp["cid"] = ccid
			pt_sp["prechain"] = true
			pt_sp["prechain_extra"] = (pre_spec["extra"] as Dictionary).duplicate(true)
			pt_sp["title"] = String(pre_spec["title"])
			if sim._prechain_has_candidate(s, -1, pt_sp):
				sim._react_prechain = {"side": s, "hi": hi, "cid": ccid}
				if String(pt_sp.get("kind", "")) == "gear_target":
					var rgsel: Array = sim._all_gears_for_scope(s,
						String(pt_sp.get("gear_scope", "any")))
					var rgopts: Array = []
					var rgacts: Array = []
					for rg_g in rgsel:
						var rg_d: Dictionary = rg_g
						rgopts.append("「%s」%s" % [
							sim.card_name(String(rg_d.get("cid", ""))),
							"（你的）" if int(rg_d.get("side", -1)) == s else "（对手的）"])
						rgacts.append({"type": "prechain_gear",
							"uid": int(rg_d.get("uid", -1)), "s": s})
					sim.pending_target = {"side": s, "kind": "choice", "cid": ccid,
						"src_uid": -1, "options": rgopts,
						"option_actions": rgacts,
						"title": "选择一件装备作为目标"}
				else:
					sim.pending_target = pt_sp
				sim.log_line("%s 准备以 [反应]「%s」响应：先选择目标" % [
					sim.side_name(s), sim.card_name(ccid)], "sys")
				sim.changed.emit()
				return true
	var tail: Variant = sim._cycle_target_item()
	# 反制牌可指定链上任意合法法术/技能项（包括响应者自己的）；
	# 触发式技能不是法术，仍不可被反制。
	var cands: Array = []
	if is_counter:
		cands = sim._counter_candidates(s, ccid)
		if cands.is_empty():
			return false
	# 额外费用：到这里才真扣（浮层已问过；AI / 无头按「能付则付」自动）。
	var react_ec_paid = false
	var react_ignore = false
	# FAQ 5：通用 extra_cost.destroy_friendly 先选目标，等 spend_runes 后再摧毁。
	var react_deferred_destroy: Array = []
	if not ec_r.is_empty():
		if ec_r_decided:
			react_ec_paid = bool(sim._react_extra_decision.get("paid", false))
			var react_gain_pick: Variant = int(sim._react_extra_decision.get("gain_uid", -1))
			var react_destroy_pick: Variant = int(sim._react_extra_decision.get("destroy_uid", -1))
			sim._react_extra_decision = {}
			sim.extra_cost_declined_cid = ""
			if react_ec_paid:
				var ec_r_pay = ec_r.duplicate(true)
				if react_gain_pick >= 0:
					ec_r_pay["gain_uid"] = react_gain_pick
				if react_destroy_pick >= 0:
					ec_r_pay["destroy_uid"] = react_destroy_pick
				if not sim.pay_extra_cost(s, ec_r_pay, -1, true, react_deferred_destroy):
					sim.log_line("  「%s」：额外费用支付失败 → 本次响应取消" % sim.card_name(ccid), "sys")
					return false
				react_ignore = bool(ec_r.get("ignore_cost", false))
		elif sim.extra_cost_affordable(s, ec_r) and ec_r_ai:
			# AI / 无头：能付则付（与 play_card 的口径一致）。人类放弃过就不代付。
			react_ec_paid = sim.pay_extra_cost(s, ec_r, -1, true, react_deferred_destroy)
			react_ignore = react_ec_paid and bool(ec_r.get("ignore_cost", false))
		if not react_deferred_destroy.is_empty():
			sim.play_extra["deferred_destroy_uids"] = react_deferred_destroy.duplicate()
			sim.play_extra["deferred_destroy_cid"] = ccid
	if react_ec_paid:
		sim.play_extra["extra_paid"] = true
		sim.last_play_extra["extra_paid"] = true
		if react_ignore:
			sim.play_extra["ignore_cost"] = true
			sim.last_play_extra["ignore_cost"] = true
	# 支付 + 离手（与 play_spell 相同口径）
	# 沙蚀墓穴：反应牌的目标已经在预选阶段确定 → 付费时就能精确减免。
	var cc_pay = cc
	var tomb_red = 0
	if not react_ignore:
		tomb_red = int(sim._bf_spell_cost_mod(s, ccid).get("power_reduce", 0))
		if tomb_red > 0:
			cc_pay = cc.duplicate(true)
			cc_pay["power"] = maxi(0, int(cc_pay.get("power", 0)) - tomb_red)
	var pay: Dictionary = {"energy": 0, "power": 0} \
		if react_ignore else sim.spend_runes(s, cc_pay)
	sim.last_play_extra["sandswept_cid"] = ccid
	sim.last_play_extra["sandswept_refunded"] = tomb_red > 0 or react_ignore
	# FAQ 5：法力/符能付完后才摧毁额外费用的友方单位。
	sim._resolve_deferred_extra_destroy_cost(s, ccid)
	hand.remove_at(hi)
	var trashed = true
	if bool(sim.spell_of(ccid).get("banish_on_resolve", false)):
		trashed = false
		sim.log_line("  「%s」于结算后放逐（不进废牌堆）" % sim.card_name(ccid), "sys")
	else:
		sim._trash_add(s, ccid)
	# 反制目标：人类在多目标时选择；AI / 单一目标自动决定。
	var counter_tgt: Dictionary = {}
	var ask_target = false
	if is_counter:
		var ai_side: Variant = sim.mode == "AI" and (sim._ai_side_of(s) or not sim.ui_reactions)
		if not sim.ui_reactions:
			counter_tgt = sim._default_counter_target(s, ccid)
		elif ai_side or cands.size() == 1:
			counter_tgt = cands[0] as Dictionary
			if ai_side:
				var ai_t: Variant = sim._ai_counter_target(s, ccid)
				if not ai_t.is_empty():
					counter_tgt = ai_t
		else:
			ask_target = true
	# 新链项（已确认，337.1.b 按加入顺序确认）
	var rc_committed: Variant = not sim._react_prechain_commit.is_empty()
	if sim._prechain_gear_uid < 0 and sim._first_gear_prechain_op(ccid) != "":
		sim._prechain_gear_uid = sim._gear_prechain_auto_uid(s, ccid)
	var new_seq: Variant = sim._chain_seq
	sim.spell_chain.append({
		"side": s, "cid": ccid, "timing": "reaction",
		"seq": new_seq, "confirmed": true, "resolving": false,
		"confirm_side": s,
		"via": "play_spell", "echo": false, "paid_energy": int(pay["energy"]),
		"trashed": trashed,
		"energy": int(cc.get("energy", 0)), "power": int(cc.get("power", 0)),
		"target_uid": sim._prechain_target if rc_committed else -1,
		"target_gear_uid": sim._prechain_gear_uid,
		"prechain_kind": sim._prechain_kind if rc_committed else "",
		"prechain_extra": sim._prechain_extra.duplicate(true) if rc_committed else {},
		"counter": is_counter,
		"counter_target_seq": int(counter_tgt.get("seq", -1)) if is_counter else int(tail.get("seq", -1)),
	})
	sim._note_spell_confirmed(s, ccid, new_seq)
	sim._chain_seq += 1
	sim._prechain_gear_uid = -1
	if rc_committed:
		sim._react_prechain_commit = {}
		sim._prechain_target = -1
		sim._prechain_gear_uid = -1
		sim._prechain_kind = ""
		sim._prechain_extra = {}
		sim._prechain_consumed = false
	# 交互模式下压一条非阻塞动画事件：UI 播「手牌 → 结算链」飞卡。
	# 双方共用（AI 响应时 side=1，起飞点换到对手手牌扇区）。
	if sim.ui_reactions:
		sim.fx_push("chain_react", {"side": s, "cid": ccid, "counter": is_counter})
	if is_counter and not ask_target:
		sim.log_line("%s 以 [反应]「%s」加入结算链（响应 %s 的「%s」）" % [
			sim.side_name(s), sim.card_name(ccid),
			sim.side_name(int(counter_tgt.get("side", -1))),
			sim.card_name(String(counter_tgt.get("cid", "")))], "gold")
	elif is_counter:
		sim.log_line("%s 以 [反应]「%s」加入结算链（待选择反制目标）" % [
			sim.side_name(s), sim.card_name(ccid)], "gold")
	else:
		sim.log_line("%s 以「%s」加入结算链（法术对决继续）" % [
			sim.side_name(s), sim.card_name(ccid)], "gold")
	sim.pending_counter = {}
	sim.pass_count = 0
	if ask_target:
		# 官方口径：反制牌在宣布时指定链上任意一个法术，人类先选目标再继续对决。
		var labels: Array = []
		var seqs: Array = []
		var cids: Array = []
		var caps: Array = []
		for c_i in range(cands.size()):
			var c_it: Dictionary = cands[c_i]
			var c_pw = int(c_it.get("power", 0))
			var c_cid = String(c_it.get("cid", ""))
			var c_mine = int(c_it.get("side", -1)) == s
			labels.append("%s的「%s」· 法力 %d%s" % [
				("你" if c_mine else "对手"), sim.card_name(c_cid),
				int(c_it.get("energy", 0)),
				(" + 符能 %d" % c_pw) if c_pw > 0 else ""])
			cids.append(c_cid)
			caps.append("%s · 法力 %d" % [
				("你的" if c_mine else "对手的"), int(c_it.get("energy", 0))])
			seqs.append(int(c_it.get("seq", -1)))
		sim.pending_target = {
			"side": s, "kind": "counter_target", "src_uid": -1, "cid": ccid,
			"chain_seq": new_seq, "options": labels, "option_seqs": seqs,
			"option_cids": cids, "option_captions": caps,
			"title": "选择要反制的法术",
			"description": "法术链上的任意法术都可以被反制（包括你自己的）。选择后将插入结算链并继续法术对决。",
		}
		sim.log_line("  → 选择要反制的法术（链上可选 %d 项）" % cands.size(), "sys")
		sim.changed.emit()
		return true
	# 战斗法术对决：出牌后先让对手响应；本轮让过记录清零。
	# 非战斗对决保持原来的「焦点持有者自决」口径（313.1）。
	if phase == "duel_open" and not bool(sim.pending_combat_showdown.get("noncombat", false)):
		sim._duel_open_passed = {}
		sim.grant_priority(1 - s)
	else:
		sim.grant_priority(s)
	sim._advance_cycle()
	sim.changed.emit()
	return true


## 兼容入口：用第 hi 张手牌反制（闭环响应窗内）。


static func cast_counter(sim: Variant, hi: int) -> bool:
	if sim.pending_counter.is_empty():
		return false
	if String(sim.pending_counter.get("phase", "closed")) != "closed":
		return false
	return sim.cycle_react(int(sim.pending_counter.get("actor", -1)), hi)


## 兼容入口：响应者放行 = 让过优先行动权（338.1.b）。
## 闭环窗：双方连续让过 → 结算链尾；法术对决开环窗：焦点持有者让过 → 对决结束
##（对手无焦点不可自决行动，313.1）。
## FAQ 59：让过/焦点轮转属于 PASS 阶段；期间清理延后到让过退出后。


static func decline_counter(sim: Variant, s: int = -1) -> bool:
	if not sim.ui_reactions:
		return sim._decline_counter_impl(s)
	sim._fepr_enter(sim.FeprStage.PASS)
	var ok: Variant = sim._decline_counter_impl(s)
	sim._fepr_exit()
	return ok




static func _decline_counter_impl(sim: Variant, s: int = -1) -> bool:
	if sim.pending_counter.is_empty():
		return false
	var actor: Variant = int(sim.pending_counter.get("actor", -1))
	if s >= 0 and s != actor:
		return false
	var phase: Variant = String(sim.pending_counter.get("phase", "closed"))
	var tail_cid: Variant = String(sim.pending_counter.get("cid", ""))
	sim.pending_counter = {}
	if phase == "duel_open":
		sim._duel_open_advance(actor, true)
		sim.changed.emit()
		return true
	sim.log_line("%s 让过优先行动权，「%s」将继续结算" % [
		sim.side_name(actor), sim.card_name(tail_cid)], "sys")
	sim._do_pass(actor, false)
	sim.changed.emit()
	return true


## 法术对决开环：一方完成一次决策（让过 / 以 [反应] 打出 [伏击] 单位）后的推进。
## 先问进攻方，再问防守方；双方都决策完 → 进入战斗结算（非战斗对决则确立控制）。


static func _duel_open_advance(sim: Variant, actor: int, passed: bool) -> void:
	sim._hang_debug("duel_open_advance")
	if not sim.pending_combat_showdown.is_empty():
		var atk_c: Variant = int(sim.pending_combat_showdown.get("atk", -1))
		var nc_ask: Variant = bool(sim.pending_combat_showdown.get("noncombat", false))
		if nc_ask:
			# 非战斗对决：进入方先问，之后焦点持有者让过即结束（313.1）。
			if not sim._combat_duel_asked_defender and actor == atk_c:
				sim._combat_duel_asked_defender = true
				var act_txt = "让过" if passed else "以 [反应] 打出单位"
				sim.log_line("  %s%s → 法术对决：问对手 %s" % [
					"进入方", act_txt, sim.side_name(1 - atk_c)], "sys")
				sim._ask_combat_duel(1 - atk_c, "对手")
				return
			sim._resolve_duel_after_both_passed()
			return
		# 战斗对决：双方交替获得开环决策权。出牌会重置本轮；
		# 只有双方在本轮都让过，才进入战斗结算。
		var other = 1 - actor
		var other_who = "进攻方" if other == atk_c else "防守方"
		if passed:
			sim._duel_open_passed[actor] = true
			if sim._duel_open_passed.size() >= 2:
				sim._resolve_duel_after_both_passed()
				return
			sim.log_line("  %s让过 → 法术对决：问%s %s" % [
				sim.side_name(actor), other_who, sim.side_name(other)], "sys")
			sim._ask_combat_duel(other, other_who)
			return
		sim._duel_open_passed = {}
		sim.log_line("  %s以 [反应] 打出单位 → 法术对决：问%s %s" % [
			sim.side_name(actor), other_who, sim.side_name(other)], "sys")
		sim._ask_combat_duel(other, other_who)
		return
	sim.log_line("%s 让过优先行动权 → 法术对决结束（对手无焦点不可自决行动，313.1）" % [
		sim.side_name(actor)], "sys")
	sim._end_duel()
	# 323.12：对决结束后若仍有「待发生」的战斗，必须立刻处理，不能把开环
	# 优先级交回主阶段让玩家继续出牌。2026-11-24 战报：驭风而行把单位送进
	# 有敌军的战场 → 人类让过 → AI 又打出菲兹，正是从这里漏掉了队列。
	# （战斗收尾路径 _resolve_duel_after_both_passed 自己会结算 showdown，不在此列。）
	sim._scan_contested_battles()
	sim._process_pending_battles()


## [伏击] 单位在法术对决中打出后的推进（没有「让过」日志，动作本身已记录）。


static func _duel_open_after_action(sim: Variant, actor: int) -> void:
	sim._duel_open_advance(actor, false)


## [伏击]/[反应] 单位打出后，on-play 的选目标/可选效果先挡住了对决推进；
## 待决结算完在这里补回：duel_open 继续问防守方，closed 把优先行动权交给对手。


static func _resume_react_after_choice(sim: Variant, rs: Dictionary) -> void:
	if rs.is_empty() or not sim.pending_target.is_empty() or not sim.pending_counter.is_empty():
		return
	if not sim.pending_extra_cost.is_empty() or not sim.spell_chain.is_empty() or sim._chain_busy:
		return
	var side_r = int(rs.get("side", -1))
	if side_r < 0:
		return
	match String(rs.get("phase", "")):
		"duel_open":
			sim._duel_open_after_action(side_r)
		"closed":
			sim.pass_count = 0
			sim.grant_priority(1 - side_r)
			sim._advance_cycle()


## 双方都不再行动 → 结束对决并结算战斗（或非战斗对决的控制权/得分）。
## 实现见 BattleChain。


static func _resolve_duel_after_both_passed(sim: Variant) -> void:
	sim.BATTLE_CHAIN.resolve_duel_after_both_passed(sim)


## AI 在响应窗中的决策：有威胁且付得起 → 反制；否则让过（T21d：即时决策不留窗口）。
## AI 决策不走 UI：先挂起响应窗（复用 cycle_react 的合法性校验），决策完立即收窗。
## 该法术是否算「能影响战斗」的 trick（纯抽牌/资源不救场）。


static func _is_combat_trick_cid(sim: Variant, cid: String) -> bool:
	var eff_json: Variant = JSON.stringify(sim.eff_of(cid))
	for key in ["buff", "damage", "might", "stun", "shield", "barrier",
			"destroy", "kill", "return", "move", "assault", "defender"]:
		if eff_json.contains(key):
			return true
	return false


## 战斗对决中 AI 处于劣势时，强制从可用 [迅捷]/[反应] 里挑一张战斗 trick 打出。
## 返回 hi；-1 = 没有可救场的牌。


static func _ai_force_trick_when_losing(sim: Variant, s: int, ropts: Array) -> int:
	if sim.pending_combat_showdown.is_empty() or ropts.is_empty():
		return -1
	var bf: Variant = int(sim.pending_combat_showdown.get("bf", -1))
	if bf < 0:
		return -1
	var our = 0
	for u in sim.units_in_bf(s, bf):
		our += sim._eff_might(u)
	var their = 0
	for u in sim.units_in_bf(1 - s, bf):
		their += sim._eff_might(u)
	if our >= their:
		return -1
	for o in ropts:
		var od: Dictionary = o as Dictionary
		var cid = String(od.get("cid", ""))
		if cid == "" or not sim._is_combat_trick_cid(cid):
			continue
		var hi = int(od.get("hi", -1))
		if hi >= 0:
			return hi
	return -1




static func _ai_cycle_decide(sim: Variant, s: int) -> void:
	sim._hang_debug("ai_cycle_decide")
	# PPO actor：响应窗交给学习策略；返回 false / 递归过深时走原启发式。
	if sim.external_pending_policy.is_valid() and sim._cycle_hook_depth < 16:
		sim._cycle_hook_depth += 1
		var hook_done: Variant = bool(sim.external_pending_policy.call(sim, s))
		sim._cycle_hook_depth -= 1
		if hook_done:
			return
	# duel_open 是「法术对决开环」的焦点窗口：让过必须走 _duel_open_advance
	# 来结束/推进对决；用闭环链的 _do_pass 会留下 duel_active=true 且链为空，
	# 之后每次 end_turn 都被「战斗未结算」挡住（2026-11-21 BC 自对弈卡死）。
	var phase_ai: Variant = String(sim.pending_counter.get("phase", "closed"))
	# 调用时窗口是否已经打开：外层策略拒答后回落到这里时必须用启发式收口，
	# 不能再次「开窗→返回」，否则请求/拒答/开窗 会无限循环（2026-11-26 stall）。
	var had_window: Variant = not sim.pending_counter.is_empty()
	var tail: Variant = sim._cycle_target_item()
	if not tail.is_empty() and int(tail.get("side", -1)) != s:
		# 窗口选项 = 反制牌 + 非反制的 [反应] 法术（338.1.a 续招）。
		var copts: Variant = sim.counter_options(s)
		var ropts: Variant = sim.duel_react_options(s)
		var opts: Array = copts.duplicate()
		opts.append_array(ropts)
		# 英雄槽的 [伏击]/[反应] 英雄：人类靠点英雄槽打出，AI 需显式并入响应候选。
		# 门禁与 cycle_react_hero 同源（duel_react_hero_option）；估值走同一套
		# _ai_react_value_cid（战斗翻盘 +40），够高就优先于手牌反应。
		var hero_opt: Variant = sim.duel_react_hero_option(s)
		if not hero_opt.is_empty():
			opts.append(hero_opt)
		if not opts.is_empty():
			# 保持原窗口 phase：duel_open 的续招要走对决推进，不能改写成 closed。
			sim._open_cycle_window(s, opts, phase_ai)
			# 策略接管的侧：窗口打开就返回，由外层待决循环用真实响应选项
			# 问策略（人类由 UI 选）。不能在这里用启发式先替它决定，否则
			# 与训练/锚点的响应窗口径分叉。
			# 窗口原本就已打开 = 上一层策略已经拒答/动作非法，走启发式收口，
			# 否则会无限「开窗→返回」。
			if sim._policy_controls(s) and not had_window:
				return
			var pick: Variant = sim._ai_pick_counter(s)
			if pick < 0:
				# 英雄优先：能翻盘（估值≥14）就先拍英雄，再考虑手牌 trick。
				# 注意 pick 是「手牌 hi」语义（-1=让过），英雄用 -2 做哨兵，
				# 不能拿 opts 下标当标记（hi 与 opts 下标并不一致）。
				if not hero_opt.is_empty() \
						and sim._ai_react_value_cid(s, String(hero_opt["cid"]), tail) >= 14.0:
					pick = -2
				# 原条件是 `if pick >= 0`，但它就嵌在 `if pick < 0` 里 → 恒 false，
				# 启发式档 AI 从不在响应窗用 [反应] 牌（2026-12-02 维护者「检查类似卡
				# 响应问题」）。英雄已拍（-2）时不覆盖，只有仍无 pick（-1）才续招。
				if pick == -1:
					var forced_trick: Variant = sim._ai_force_trick_when_losing(s, ropts)
					pick = forced_trick if forced_trick >= 0 \
						else sim._ai_pick_reaction(s, ropts, tail)
			if pick == -2 or pick >= 0:
				# 卡莎：对手回合支付 [迅捷]/[反应] 法术时，如果本回合还没发动过 [T]，
				# 先拿限法术符能再付（省符文/补足符能）。
				if pick == -2:
					if sim.cycle_react_hero(s):
						return
					# 英雄中途失效（链变化等）→ 回落让过，别停在 AI 头上卡死。
					if phase_ai == "duel_open":
						sim.decline_counter(s)
					else:
						sim.pending_counter = {}
						sim._do_pass(s, true)
					return
				sim._ai_legend_before_reaction(s, pick)
				var seq_before: Variant = sim._chain_seq
				if sim.cycle_react(s, pick):
					# [反应] 预选目标：AI 立即选完，避免无 UI 路径（回归 / 推演）
					# 留下一个没人处理的 prechain 待决。[法盾] 会再挂一层
					# 「是否支付 [A]」→ 一并当场决定，别误判成响应失败。
					for _pc in range(4):
						if sim.pending_target.is_empty() \
								or int(sim.pending_target.get("side", -1)) != s \
								or not bool(sim.pending_target.get("prechain", false)):
							break
						sim.auto_resolve_target(s)
					# 预选取消 / 目标已非法 → 本次响应不成立。窗口仍停在 AI
					# 头上时必须补一次让过，否则整局卡死（同 _ask_combat_duel）。
					if sim._chain_seq == seq_before and sim.pending_target.is_empty() \
							and int(sim.pending_counter.get("actor", -1)) == s:
						sim.log_line("  AI %s 放弃响应「%s」" % [
							sim.side_name(s), sim.card_name(String(tail.get("cid", "")))], "sys")
						if phase_ai == "duel_open":
							sim.decline_counter(s)
						else:
							sim.pending_counter = {}
							sim._do_pass(s, true)
						return
					return
			# AI 决定放弃响应：让过（duel_open 走对决推进）。
			sim.log_line("  AI %s 放弃响应「%s」" % [
				sim.side_name(s), sim.card_name(String(tail.get("cid", "")))], "sys")
			if phase_ai == "duel_open":
				sim.decline_counter(s)
				return
			sim.pending_counter = {}
	# 兜底：任何残留窗口都在让过之前关掉，避免无头推演在等待环里空转。
	if phase_ai == "duel_open" and not sim.pending_counter.is_empty():
		sim.decline_counter(s)
		return
	if not sim.pending_counter.is_empty():
		sim.pending_counter = {}
	# 没有更值的响应 → 策略侧先问「是否发动 [待命]」，否则旧 AI 自动翻。
	# had_window：外层策略已经拿到过一次这个空窗（钩子拒答 / 动作非法）时，
	# 不能再开一次——否则 _ai_tick 每拍「开窗→返回」无限空转，表现为
	# 「等待 AI 响应…」卡死（2026-12-02 精灵提灯 + 换换乐战报）。此时按启发式收口。
	if sim._policy_controls(s) and sim._ai_ambush_flip_best(s) >= 0 and not had_window:
		sim._open_cycle_window(s, [], "closed")
		return
	# 若手里有 [待命]，用掉本步优先权翻一张（811.6）。
	if sim._ai_ambush_flip_now(s):
		return
	sim._do_pass(s, true)


## 卡莎：AI 在反应窗支付法术之前，先发动传奇 [T] 拿限法术符能。


static func _ai_legend_before_reaction(sim: Variant, s: int, hi: int) -> void:
	if sim.legend_t_block_reason(s) != "":
		return
	if int(sim.spell_power[s]) > 0:
		return
	var hand: Array = sim.ps[s]["hand"]
	if hi < 0 or hi >= hand.size():
		return
	var cid = String(hand[hi])
	if not sim.is_spell(cid):
		return
	if int((sim.cards.get(cid, {}) as Dictionary).get("power", 0)) <= 0:
		return
	if sim.activate_legend(s):
		sim.log_line("  AI %s：支付反应法术前先发动传奇 [T]（限法术符能）" % sim.side_name(s), "sys")


## AI 是否用一张非反制 [反应] 法术续招：按「能不能改变战斗/解掉单位」估值。


static func _ai_pick_reaction(sim: Variant, s: int, opts: Array, tail: Dictionary) -> int:
	var best = -1
	var best_v = 0.0
	for o in opts:
		var v: Variant = sim._ai_react_value(s, int(o.get("hi", -1)), tail)
		if v > best_v:
			best_v = v
			best = int(o.get("hi", -1))
	return best if best_v >= 14.0 else -1


## 减益/眩晕在当前战斗中的真实收益：只有「改变单位死亡结果」才算价值。
## 返回 0 = 空放（目标本来就会死 / 本来就不会死，减益不改变结果）。
## only_bf >= 0 时只看该战场（反应窗里的 current combat）。


static func _debuff_fight_value(sim: Variant, s: int, u: Dictionary, n: int, is_stun: bool,
		only_bf: int = -1) -> float:
	var b: Variant = sim.bf_of(int(u["col"]), int(u["row"]))
	if b < 0 or (only_bf >= 0 and b != only_bf):
		return 0.0
	# 战斗中（法术对决响应窗）：攻击/防守单位即使已横置也参与伤害，必须计入；
	# 主阶段：只看活跃单位（还能进攻的那些）。
	# 旧实现一律跳过横置单位，导致「进攻方刚移动后已横置」时把攻击方算成 0，
	# 既可能漏掉该打的减益，也让「防守方已赢」的估值失真。
	var in_combat: Variant = not sim.pending_combat_showdown.is_empty() \
		and int(sim.pending_combat_showdown.get("bf", -1)) == b
	var my_might = 0.0
	var my_min = 1e9
	var mine = 0
	for mu in sim.units_in_bf(s, b):
		if not in_combat and bool(mu.get("exhausted", false)):
			continue
		var mmv: Variant = float(sim._eff_might(mu))
		my_might += mmv
		my_min = minf(my_min, mmv)
		mine += 1
	if mine == 0:
		return 0.0
	var foe_might = 0.0
	for eu in sim.units_in_bf(1 - s, b):
		foe_might += float(sim._eff_might(eu))
	var m: Variant = float(sim._eff_might(u))
	var after = 0.0 if is_stun else maxf(1.0, m - float(maxi(0, n)))
	var cut = m - after
	if cut <= 0.0:
		return 0.0
	# 已有伤害标记 + 本次减益足以致死：补刀。
	var dmg = float(int(u.get("damage", 0)))
	if not is_stun and dmg > 0.0 and dmg + cut >= m:
		return 100.0 + m * 3.0
	var new_foe = maxf(0.0, foe_might - cut)
	# 翻盘：本来打不过，减益后打得过。
	if my_might <= foe_might and my_might > new_foe:
		return 30.0 + m * 2.0
	# 保单位：找出「本来会被打死、减益后活下来」的友方里价值最高的那个。
	# 维护者 2026-12-08：主要看能保护谁（404 薇古丝这种有一点价值的要保），
	# 以及能杀掉谁；即使总战力已经领先，能救下高价值单位也值得交 trick。
	var best_saved = 0.0
	var saved_name = ""
	for mu in sim.units_in_bf(s, b):
		if not in_combat and bool(mu.get("exhausted", false)):
			continue
		var mmv: Variant = float(sim._eff_might(mu))
		if foe_might >= mmv and new_foe < mmv:
			var mv: Variant = sim._damage_kill_value(mu)
			if mv > best_saved:
				best_saved = mv
				saved_name = String(mu.get("cid", ""))
	if best_saved > 0.0:
		sim.log_line("  AI 反应估值：减益可保住「%s」→ +%.1f" % [
			sim.card_name(saved_name), 20.0 + best_saved * 2.0], "sys")
		return 20.0 + best_saved * 2.0
	return 0.0


## [灵便] 装备在响应窗里的价值：只有把当前战斗从「打不过」翻成「打得过」
## 才出手；已经打得过 / 翻不了都留手（2026-12-07 维护者）。


static func _ai_flex_gear_react_value(sim: Variant, s: int, cid: String) -> float:
	if sim.pending_combat_showdown.is_empty():
		return 0.0
	var bf: Variant = int(sim.pending_combat_showdown.get("bf", -1))
	if bf < 0:
		return 0.0
	var hosts: Variant = sim.units_in_bf(s, bf)
	if hosts.is_empty():
		return 0.0
	var geff: Dictionary = sim.eff_of(cid)
	var gain = int(geff.get("equipped_might_plus", 0))
	if gain <= 0:
		gain = int((sim.cards.get(cid, {}) as Dictionary).get("might", 0))
	if gain <= 0:
		return 0.0
	var mine = 0.0
	var foe = 0.0
	for u in hosts:
		mine += float(sim._eff_might(u))
	for eu in sim.units_in_bf(1 - s, bf):
		foe += float(sim._eff_might(eu))
	if mine <= foe and mine + float(gain) > foe:
		return 40.0 + float(gain) * 2.0
	return 0.0




static func _ai_react_value(sim: Variant, s: int, hi: int, tail: Dictionary) -> float:
	var hand: Array = sim.ps[s]["hand"]
	if hi < 0 or hi >= hand.size():
		return 0.0
	return sim._ai_react_value_cid(s, String(hand[hi]), tail)


## 按 cid 估值一张 [反应] 牌（英雄槽的英雄不在手牌，用这个函数走同一套估值）。


static func _ai_react_value_cid(sim: Variant, s: int, cid: String, tail: Dictionary) -> float:
	# [伏击]/[反应] 单位：只在战斗响应窗里按「加战力翻盘」估值（须能落到该战场）。
	if sim._is_react_unit_card(cid):
		var arb = -1
		if not sim.pending_combat_showdown.is_empty():
			arb = int(sim.pending_combat_showdown.get("bf", -1))
		else:
			# 非战斗“单位进入战场”的响应窗：先让另一个单位进战场，再把卡兹克
			# 伏击到「有友军、有敌人」的那一处。旧实现只看战斗 showdown，
			# 导致卡兹克永远不伏击（2026-11-27 手评）。
			var best_gap = -1e9
			for b_v in sim._ambush_react_bfs(s, cid):
				var b = int(b_v)
				var mine_b = 0
				var foe_b = 0
				var foe_n = 0
				for au in sim.units_in_bf(s, b):
					mine_b += sim._eff_might(au)
				for au2 in sim.units_in_bf(1 - s, b):
					foe_b += sim._eff_might(au2)
					foe_n += 1
				if foe_b <= 0 or mine_b <= 0:
					continue
				var gap = foe_b - mine_b
				# 卡兹克「敌方落单 +2 战力 + 2 经验」：优先有且仅有一名敌人的战场。
				if foe_n == 1 and sim.eff_of(cid).has("on_attack_defend_solo_enemy"):
					gap += 3.0
				if gap > best_gap:
					best_gap = gap
					arb = b
		if arb < 0 or not sim._ambush_react_bfs(s, cid).has(arb):
			return 0.0
		var ar_mine = 0
		var ar_foe = 0
		for au in sim.units_in_bf(s, arb):
			ar_mine += sim._eff_might(au)
		for au2 in sim.units_in_bf(1 - s, arb):
			ar_foe += sim._eff_might(au2)
		var ar_m: Variant = int((sim.cards.get(cid, {}) as Dictionary).get("might", 0))
		# 落单补正：卡兹克进攻/防守落单敌人时 +2 战力（并拿经验）。
		if sim.eff_of(cid).has("on_attack_defend_solo_enemy") \
				and sim.units_in_bf(1 - s, arb).size() == 1:
			ar_m += 2
		if sim._heur_v(s) >= 2:
			# 总和已经判出「能翻」→ 直接采信（大多数情况，零额外成本）。
			if ar_mine <= ar_foe and ar_mine + ar_m > ar_foe:
				return 40.0
			# 总和判「翻不了」时，只有旧口径会低估的牌（强攻/坚守/已有伤害）才精确预测。
			if sim._react_forecast_worth(s, cid, arb):
				return sim._ai_react_unit_value(s, cid, arb)
			return 0.0
		if ar_mine <= ar_foe and ar_mine + ar_m > ar_foe:
			return 40.0
		return 0.0
	# [灵便] 装备：只在当前战斗能靠 +might 翻盘时使用；否则留手。
	if sim._gear_is_flexible(s, cid) and not sim.is_spell(cid):
		return sim._ai_flex_gear_react_value(s, cid)
	var sp: Variant = sim.spell_of(cid)
	if sp.is_empty():
		return 0.0
	var v = 0.0
	for op in (sp.get("ops", []) as Array):
		var on = String((op as Dictionary).get("op", ""))
		var mm = int((op as Dictionary).get("max_might", 0))
		var bf_only = bool((op as Dictionary).get("bf_only", false))
		if on == "damage":
			for u in sim._spell_targets(s, bf_only, mm, "enemy"):
				# v2：已有的伤害标记也算进致死判定（补刀窗口）。
				var rdmg = int((op as Dictionary).get("n", 0))
				if sim._heur_v(s) >= 2:
					rdmg += int(u.get("damage", 0))
				if rdmg >= sim._eff_might(u):
					v = maxf(v, 30.0 + float(sim._eff_might(u)) * 3.0)
		elif on == "bounce" or on == "return_hand" or on == "move_base":
			var mirror_trigger = bool(tail.get("trigger", false)) and String(tail.get("trigger_kind", "")) == "legend_copy_mirror"
			for u in sim._spell_targets(s, true, mm, "enemy"):
				var bv: Variant = 12.0 + float(sim._eff_might(u)) * 3.0
				# 弹链：妖姬的复制链上，弹走 0 战力映像 = 整条复制作废；弹走复制目标同理。
				if mirror_trigger:
					if bool(u.get("legend_mirror", false)):
						bv = maxf(bv, 60.0)
					else:
						bv = maxf(bv, 40.0 + float(sim._eff_might(u)) * 2.0)
				v = maxf(v, bv)
		elif on == "buff_s" or on == "buff_and_debuff":
			var n = int((op as Dictionary).get("n", 2))
			var solo_n = int((op as Dictionary).get("solo_extra", 0))
			for u in sim._spell_targets(s, false, 0, "own"):
				var b: Variant = sim.bf_of(int(u["col"]), int(u["row"]))
				if b < 0:
					continue
				var foe = 0
				for e in sim.units_in_bf(1 - s, b):
					foe += sim._eff_might(e)
				if foe <= 0:
					continue
				var m: Variant = sim._eff_might(u)
				var gain = n
				if solo_n > 0 and sim.units_at_loc(sim.loc_of(u), s).size() == 1:
					gain += solo_n
				if m <= foe and m + gain > foe:
					v = maxf(v, 25.0)
				elif m > foe:
					v = maxf(v, 8.0)
		elif on == "stun" or on == "stun_s" or on == "debuff_s":
			# 减益/眩晕只值「改变战斗结果」：目标本来会死/不会死就不为空放。
			# 2026-11-21 战报：AI 3 战力进攻 vs 2 战力守军，仍交烟幕弹 -4。
			var only_bf = -1
			if not sim.pending_combat_showdown.is_empty():
				only_bf = int(sim.pending_combat_showdown.get("bf", -1))
			var db_n = int((op as Dictionary).get("n", 0))
			for u in sim._spell_targets(s, bf_only, 0, "enemy"):
				v = maxf(v, sim._debuff_fight_value(s, u, db_n, on != "debuff_s", only_bf))
		elif on == "pick_chain" and String((op as Dictionary).get("then", "")) == "moon_fall":
			# 月之降临在法术对决里也是 [迅捷]：只按当前战斗那处战场估值。
			var mf_only = -1
			if not sim.pending_combat_showdown.is_empty():
				mf_only = int(sim.pending_combat_showdown.get("bf", -1))
			v = maxf(v, sim._ai_moon_fall_value(s, mf_only))
		elif on == "draw" or on == "add" or on == "predict" or on == "draw_if_not_ambush":
			# 低费反应 trick 自带的抽 1 是过牌价值，即使减益没有改变战斗结果也值得交
			#（维护者 2026-12-08：敲诈这种肯定要交；月蚀没有抽牌则不强行交）。
			var draw_v = 10.0
			if int((sim.cards.get(cid, {}) as Dictionary).get("energy", 99)) <= 2:
				draw_v = 20.5
			v = maxf(v, draw_v)
	# 对手这张牌本身没什么威胁时，不为它交响应牌（除非上面算出了实打实的收益）。
	if int(tail.get("energy", 0)) <= 0 and v < 20.0:
		return 0.0
	return v


## AI 选反制目标：只反制对手的链项（不会反制自己的法术）；取最新（通常是威胁最大的）。


static func _ai_counter_target(sim: Variant, s: int, ccid: String) -> Dictionary:
	var cands: Variant = sim._counter_candidates(s, ccid)
	for i in range(cands.size() - 1, -1, -1):
		if int((cands[i] as Dictionary).get("side", -1)) != s:
			return cands[i]
	return {}


## 反制后当前 showdown 会不会从「赢/平」翻成「输」。
## 1 费的小 buff 也可能直接改变战斗结果（例：决斗架势 +2，3 vs 2 → 3 vs 4）。


static func _counter_swing_flips_showdown(sim: Variant, s: int, cid: String) -> bool:
	if sim.pending_combat_showdown.is_empty():
		return false
	var bf: Variant = int(sim.pending_combat_showdown.get("bf", -1))
	if bf < 0:
		return false
	var mine = 0.0
	var foe = 0.0
	for u in sim.units_in_bf(s, bf):
		mine += float(sim._eff_might(u))
	for u in sim.units_in_bf(1 - s, bf):
		foe += float(sim._eff_might(u))
	# 已经在输：反制一张 buff 也不会把这场战斗打回来。
	if foe > mine:
		return false
	var sp: Variant = sim.spell_of(cid)
	for op in (sp.get("ops", []) as Array):
		var od: Dictionary = op as Dictionary
		var on = String(od.get("op", ""))
		var n = float(int(od.get("n", 0)))
		if on in ["buff_s", "buff", "might", "buff_ally_all"]:
			foe += n
			if int(od.get("solo_extra", 0)) > 0 \
					and sim.units_in_bf(1 - s, bf).size() == 1:
				foe += float(int(od.get("solo_extra", 0)))
		elif on == "debuff_s":
			mine = maxf(0.0, mine - n)
		elif on == "stun":
			# 眩晕让一名友方不造成战斗伤害：近似为去掉我方最大单位。
			var mx = 0.0
			for u in sim.units_in_bf(s, bf):
				mx = maxf(mx, float(sim._eff_might(u)))
			mine = maxf(0.0, mine - mx)
		elif on in ["damage", "damage_marked"]:
			mine = maxf(0.0, mine - n)
	return foe > mine


## 某条链项对 s 的威胁（决定 AI 是否值得交反制）。


static func _counter_item_threat(sim: Variant, s: int, it: Dictionary) -> bool:
	var orig = String(it.get("cid", ""))
	var sp: Variant = sim.spell_of(orig)
	# 对手已经投入的费用越高越值得反制
	if int(it.get("side", -1)) != s and int(it.get("energy", 0)) >= 2:
		return true
	# 小费用战斗 trick：看它会不会直接翻掉当前 showdown。
	if sim._counter_swing_flips_showdown(s, orig):
		return true
	for op in (sp.get("ops", []) as Array):
		if sim.COUNTER_UNIT_TARGET_OPS.has(String(op.get("op", ""))):
			return true
	return false


## AI 是否反制：优先便宜的反制牌；低威胁法术放行。


static func _ai_pick_counter(sim: Variant, s: int) -> int:
	var opts: Variant = sim.counter_options(s)
	var best = -1
	var best_score = 99999
	for o in opts:
		var ccid = String(o["cid"])
		# 2026-12-03 维护者：劳伦特心眼刀前期不该交（T1 拿去康「护驾！」）。
		# 它还要给友方 +[S]；没有友方单位时这半张牌直接落空，也不交。
		if ccid == "sfd-206-221":
			if sim.own_turn_number(s) <= 2 or sim._ai_heart_guard_pick(s).is_empty():
				continue
		var tgt: Variant = sim._ai_counter_target(s, ccid)
		if tgt.is_empty() or int(tgt.get("side", -1)) == s:
			continue
		if not sim._counter_item_threat(s, tgt):
			continue
		var cc: Dictionary = sim.cards.get(ccid, {})
		var cost = int(cc.get("energy", 0)) + int(cc.get("power", 0)) * 10
		var priority = 0 if ccid in ["unl-106-219", "ogn-045-298"] else 1
		var score = priority * 1000 + cost
		if score < best_score:
			best_score = score
			best = int(o["hi"])
	return best


## 340 步骤 4：结算最新的已确认结算链项目（后发先至）。
## FAQ 59：链项分发（结算）期间属于 EXECUTE 阶段，清理只登记不执行。


static func _resolve_chain_top(sim: Variant) -> void:
	if not sim.ui_reactions:
		sim._resolve_chain_top_impl()
		return
	sim._fepr_enter(sim.FeprStage.EXECUTE)
	sim._resolve_chain_top_impl()
	sim._fepr_exit()




static func _resolve_chain_top_impl(sim: Variant) -> void:
	if sim.spell_chain.is_empty():
		return
	var item: Dictionary = sim.spell_chain.back()
	if bool(item.get("resolving", false)):
		# v2 防御：尾项效果早已分发过 → 只补收尾回调，绝不重放效果。
		sim._chain_tick()
		return
	item["resolving"] = true
	if bool(item.get("counter", false)):
		sim.spell_chain.pop_back()
		sim._resolve_counter_item(item)
		# 灵魂折镜：人类/策略正在选新目标 → 等选择完成后再补 340 后续判定。
		if not sim.pending_target.is_empty():
			return
		sim._after_resolution(item)
		return
	# 触发式技能项：效果可能挂起目标/看顶，完成点同样回调 _chain_tick。
	if bool(item.get("trigger", false)):
		sim._chain_busy = true
		sim._dispatch_trigger_item(item)
		sim._chain_busy = false
		sim._chain_tick()
		return
	# 法术项：先执行效果（可能挂起目标选择），完成点回调 _chain_tick 收尾。
	sim._chain_busy = true
	sim._dispatch_spell_item(item)
	sim._chain_busy = false
	sim._chain_tick()


## 链上法术项的效果分发（按打出路径恢复原结算管线）。


static func _dispatch_spell_item(sim: Variant, item: Dictionary) -> void:
	var s = int(item.get("side", -1))
	var cid = String(item.get("cid", ""))
	var paid = int(item.get("paid_energy", 0))
	if String(item.get("via", "")) == "unit_skill":
		# 技能项：回放 [T] 效果（费用已在发动时支付）
		sim._exec_unit_skill_op(s, cid, (item.get("skill", {}) as Dictionary),
			int(item.get("src_uid", -1)),
			int(item.get("src_col", 0)), int(item.get("src_row", 0)))
	elif String(item.get("via", "")) == "equip_ability":
		# [装配] 能力项：链结算时支付装配费用并贴附（被反制则整项无效、不贴附）。
		sim._do_target(s, "equip", -1, int(item.get("target_uid", -1)), {
			"gear_uid": int(item.get("gear_uid", -1)), "src_cid": cid,
			"from_chain": true,
			"from_flexible": bool(item.get("from_flexible", false)),
			"cost_paid": bool(item.get("cost_paid", false))})
	elif String(item.get("via", "")) == "play_gear":
		# [灵便] 装备的「打出」链项：结算时装备才进场，并直接贴附到选定宿主。
		var gr_tr: Array = sim.ps[s]["trash"]
		var gr_at = gr_tr.rfind(cid)
		if gr_at >= 0:
			gr_tr.remove_at(gr_at)
		var gr_pay: Dictionary = item.get("gear_pay", {}) as Dictionary
		if gr_pay.is_empty():
			gr_pay = (item.get("prechain_extra", {}) as Dictionary).get("gear_pay", {}) as Dictionary
		sim._enter_gear(s, cid, sim.cards.get(cid, {}), sim.eff_of(cid),
			gr_pay, int(item.get("target_uid", -1)))
	elif String(item.get("via", "")) == "ambush_spell":
		# [待命] 法术翻出后上链：链结算时再执行效果（反制窗口已给过对手）。
		# 翻牌时就选好的目标在此注入，让「暗刃」按战报里写明的那名单位结算。
		var amb_ptu = int(item.get("target_uid", -1))
		if amb_ptu >= 0:
			sim._prechain_target = amb_ptu
			sim._prechain_kind = String(item.get("prechain_kind", ""))
			sim._prechain_extra = (item.get("prechain_extra", {}) as Dictionary).duplicate(true)
			sim._prechain_consumed = false
		sim._resolve_flipped_spell(s, cid, int(item.get("ambush_bf", -1)))
		if amb_ptu >= 0:
			sim._prechain_target = -1
			sim._prechain_kind = ""
			sim._prechain_extra = {}
			sim._prechain_consumed = false
	elif String(item.get("via", "")) == "play_spell":
		# 预选目标：结算时注入，让法盾/多段/目标校验按链项里记录的目标走。
		var ptu = int(item.get("target_uid", -1))
		var tgu = int(item.get("target_gear_uid", -1))
		# each_location_damage 允许「每个位置都跳过」→ target_uid = -1 仍需注入
		# chosen/skipped，不能回落到自动模式（FAQ 62）。
		var pre_injected: bool = ptu >= 0 \
			or String(item.get("prechain_kind", "")) == "each_location_damage"
		if pre_injected:
			sim._prechain_target = ptu
			sim._prechain_kind = String(item.get("prechain_kind", ""))
			sim._prechain_extra = (item.get("prechain_extra", {}) as Dictionary).duplicate(true)
			sim._prechain_consumed = false
		if tgu >= 0:
			sim._prechain_gear_uid = tgu
		sim._continue_play_spell(s, cid, paid, bool(item.get("echo", false)),
			int(item.get("confirm_side", s)))
		if pre_injected:
			sim._prechain_target = -1
			sim._prechain_kind = ""
			sim._prechain_extra = {}
			sim._prechain_consumed = false
		if tgu >= 0:
			sim._prechain_gear_uid = -1
	elif String(item.get("via", "")) == "trash_replay":
		# 菲兹从废牌堆打出的法术：结算后回收进牌库底（不是废牌堆）。
		sim._trash_replay_cid = cid
		sim._trash_spell_recycle_cid = cid
		sim._continue_play_spell_card(s, cid, paid)
	else:
		sim._continue_play_spell_card(s, cid, paid)


## ---------- 触发式技能入链（383.3） ----------
## 本原型把单位的所有 on-play 效果、薇古丝的「对手打出单位时」与黛安娜的
## 「法术对决开始」都作为触发式技能入链；showoff 仍走自己的选牌流程。
