extends RefCounted
## BattleResponse（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func has_pending_counter(sim: Variant) -> bool:
	return not sim.pending_counter.is_empty()


## 结算链尾 = 当前正被响应、等待结算的项（337.4：其控制者持有优先行动权时的响应对象）。


static func _cycle_target_item(sim: Variant) -> Dictionary:
	if sim.spell_chain.is_empty():
		return {}
	return sim.spell_chain.back()


## 反制对象：链上最新的、由 s 的对手控制的法术/技能项。
## 触发式技能不是法术（不会被「无效化一个法术」指定），从链尾向下跳过。


static func _counter_target_item(sim: Variant, s: int) -> Dictionary:
	for i in range(sim.spell_chain.size() - 1, -1, -1):
		var it: Dictionary = sim.spell_chain[i]
		if bool(it.get("trigger", false)):
			continue
		if int(it.get("side", -1)) == s:
			continue
		return it
	return {}


## 反制可指定的链项：结算链上任意非触发项，**包括响应者自己的法术**。
## 官方口径（维护者 2026-11-17）：「蔑视」等反制牌可以指定链上任意一个法术/技能，
## 而不是只能反制刚刚打出的那一个。限制条件按 COUNTER_SPELLS 逐项过滤。


static func _counter_candidates(sim: Variant, s: int, ccid: String) -> Array:
	var out: Array = []
	if not sim.COUNTER_SPELLS.has(ccid):
		return out
	for it_v in sim.spell_chain:
		var it: Dictionary = it_v
		if bool(it.get("trigger", false)):
			continue
		if sim._counter_target_block(s, ccid, it) != "":
			continue
		out.append(it)
	return out


## 某个链项能否被 s 的 ccid 反制；空串 = 可以。只做目标合法性判断，不管费用/出牌限制。


static func _counter_target_block(sim: Variant, s: int, ccid: String, it: Dictionary) -> String:
	var spec: Dictionary = sim.COUNTER_SPELLS.get(ccid, {})
	if spec.is_empty():
		return "不是反制牌"
	var orig = String(it.get("cid", ""))
	# 暴怒箴言等「此牌无法被无效化」：直接在候选阶段拦掉，避免反制牌白付费用。
	if sim._spell_uncounterable(orig):
		return "「%s」无法被无效化" % sim.card_name(orig)
	# 崩解之沙（FAQ 31）：只对法术生效；且该法术的控制者本回合必须已确认过
	# 另一张法术（按「确认」而非「结算」判定，被无效化/未结算的也算打出过）。
	if bool(spec.get("require_opp_other_spell", false)):
		if not sim.is_spell(orig):
			return "「%s」不是法术" % sim.card_name(orig)
		if int(it.get("side", -1)) == s:
			return "「%s」只能无效化对手的法术" % sim.card_name(ccid)
		if not sim._opp_confirmed_other_spell(int(it.get("side", -1)),
				int(it.get("seq", -1))):
			return "%s 本回合尚未确认过其他法术" % sim.side_name(int(it.get("side", -1)))
	# 蔑视：被反制法术的费用/符能上限
	if spec.has("max_energy") and int(it.get("energy", 0)) > int(spec["max_energy"]):
		return "「%s」费用高于 %d" % [sim.card_name(orig), int(spec["max_energy"])]
	if spec.has("max_power") and int(it.get("power", 0)) > int(spec["max_power"]):
		return "「%s」符能高于 %d" % [sim.card_name(orig), int(spec["max_power"])]
	if spec.has("min_power") and int(it.get("power", 0)) < int(spec["min_power"]):
		return "「%s」符能低于 %d" % [sim.card_name(orig), int(spec["min_power"])]
	# 击退：原法术必须以响应者的战场单位为目标，且不以其他友方单位为多目标
	if bool(spec.get("need_target_friendly_bf", false)):
		var tgt_ok = false
		var tuid = int(it.get("target_uid", -1))
		if tuid >= 0:
			var tu: Variant = sim.unit_by_id(tuid)
			tgt_ok = not tu.is_empty() and int(tu["side"]) == s \
				and sim.bf_of(int(tu["col"]), int(tu["row"])) >= 0
		# 真实装备目标：链项在上链前记录 target_gear_uid（法术预选 / AI 自动选定）。
		var tgu = int(it.get("target_gear_uid", -1))
		if not tgt_ok and tgu >= 0:
			var tg: Variant = sim._any_gear_by_uid(tgu)
			tgt_ok = not tg.is_empty() and int(tg.get("side", -1)) == s
		if not tgt_ok and not sim._spell_can_hit_responder_bf(int(it.get("side", -1)), orig, s):
			return "「%s」没有以你的战场单位或装备为目标" % sim.card_name(orig)
	return ""


## 记录一张「已确认」的法术（337.1.b：确认即打出，不等待结算）。
## FAQ 31 崩解之沙只认确认历史——被无效化/未结算的法术同样算「打出过」。


static func _note_spell_confirmed(sim: Variant, s: int, cid: String, seq: int) -> void:
	if not sim.is_spell(cid):
		return
	sim.spell_confirm_log.append({"side": s, "cid": cid, "seq": seq, "turn": sim.turn})


## side 本回合是否确认过 seq 之外的另一张法术（崩解之沙条件）。


static func _opp_confirmed_other_spell(sim: Variant, side: int, seq: int) -> bool:
	for e_v in sim.spell_confirm_log:
		var e: Dictionary = e_v
		if int(e.get("side", -1)) != side:
			continue
		if int(e.get("seq", -1)) == seq:
			continue
		return true
	return false


## 默认反制目标：优先结算链上最新的敌方法术（后发先至，威胁最大），
## 没有敌方目标时才回落到链上最新项（可能是自己的法术）。


static func _default_counter_target(sim: Variant, s: int, ccid: String) -> Dictionary:
	var cands: Variant = sim._counter_candidates(s, ccid)
	if cands.is_empty():
		return {}
	for i in range(cands.size() - 1, -1, -1):
		if int((cands[i] as Dictionary).get("side", -1)) != s:
			return cands[i]
	return cands.back()




static func _chain_index_of_seq(sim: Variant, seq: int) -> int:
	if seq < 0:
		return -1
	for i in range(sim.spell_chain.size()):
		if int((sim.spell_chain[i] as Dictionary).get("seq", -1)) == seq:
			return i
	return -1


## 可用的反制牌列表（仅返回规则上合法且付得起的）。
## 反制对象 = 链上任意满足该反制牌限制的非触发项（可以是响应者自己的法术）。


static func counter_options(sim: Variant, s: int) -> Array:
	var out: Array = []
	var hand: Array = sim.ps[s]["hand"]
	for i in range(hand.size()):
		var cid = String(hand[i])
		if not sim.COUNTER_SPELLS.has(cid):
			continue
		if sim.counter_card_block(s, i) == "":
			out.append({"hi": i, "cid": cid, "name": sim.card_name(cid),
				"energy": int((sim.cards.get(cid, {}) as Dictionary).get("energy", 0))})
	return out


## 手牌里现在不能用的反制牌 + 具体原因。响应窗直接展示，
## 避免玩家点了反制牌却只得到「时机/费用不符」而以为效果没实装。


static func counter_blocked_options(sim: Variant, s: int) -> Array:
	var out: Array = []
	var seen = {}
	var hand: Array = sim.ps[s]["hand"]
	for i in range(hand.size()):
		var cid = String(hand[i])
		if not sim.COUNTER_SPELLS.has(cid) or seen.has(cid):
			continue
		var why: Variant = sim.counter_card_block(s, i)
		if why == "":
			continue
		seen[cid] = true
		out.append({"hi": i, "cid": cid, "name": sim.card_name(cid), "reason": why})
	return out


## 当前响应窗里某张手牌为什么打不出；空串 = 可以打出。
## 反制牌沿用 counter_card_block 的链上目标/费用判定，普通 [反应] 牌查时机与费用。


static func respond_block_reason(sim: Variant, s: int, hi: int) -> String:
	var hand: Array = sim.ps[s]["hand"]
	if hi < 0 or hi >= hand.size():
		return "手牌索引无效"
	var cid = String(hand[hi])
	if sim.COUNTER_SPELLS.has(cid):
		return sim.counter_card_block(s, hi)
	if sim.is_spell(cid):
		if not bool(sim._timing_flags(cid).get("reaction", false)) \
				and not bool(sim._timing_flags(cid).get("quick", false)) \
				and not sim._spells_reaction_in_duel(s):
			return "「%s」不是 [反应]/[迅捷] 牌，不能在响应窗打出" % sim.card_name(cid)
		var why: Variant = sim.play_block_reason(s, cid)
		if why != "":
			return why
		return ""
	return "「%s」不是法术，不能在响应窗里续招" % sim.card_name(cid)


## 闭环响应窗的「续招」选项：非反制的 [反应] 法术（可插队进链，338.1.a）。
## 反制牌由 counter_options 单独列出；两者都空 → 响应方才被直接判让过。


static func duel_react_options(sim: Variant, s: int) -> Array:
	var out: Array = []
	var tail: Variant = sim._cycle_target_item()
	if tail.is_empty() or s == int(tail.get("side", -1)):
		return out
	var hand: Array = sim.ps[s]["hand"]
	for i in range(hand.size()):
		var cid = String(hand[i])
		var cc: Dictionary = sim.cards.get(cid, {})
		# [灵便] 装备具有 [反应]：响应窗里也能从手牌打出。
		var flex_gear: bool = sim._gear_is_flexible(s, cid)
		# [伏击]（822.1.b）/ [反应] 单位：可作为 [反应] 牌在响应窗里打出。
		var react_unit: bool = sim._is_react_unit_card(cid)
		if sim.COUNTER_SPELLS.has(cid) or (not sim.is_spell(cid) and not flex_gear and not react_unit):
			continue
		if react_unit and not bool(sim._timing_flags(cid).get("reaction", false)) \
				and sim._ambush_react_bfs(s, cid).is_empty():
			continue
		if sim.is_spell(cid) and not bool(sim._timing_flags(cid).get("reaction", false)) \
				and not sim._spells_reaction_in_duel(s):
			continue
		if sim.play_block_reason(s, cid) != "":
			continue
		if not sim._cost_affordable(s, {"energy": int(cc.get("energy", 0)),
				"power": int(cc.get("power", 0)),
				"power_domain": String(cc.get("power_domain", ""))}):
			continue
		out.append({"hi": i, "cid": cid, "name": sim.card_name(cid),
			"energy": int(cc.get("energy", 0)), "gear": flex_gear})
	return out


## AI 响应窗专用：英雄槽里能作为 [伏击]/[反应] 牌打出的英雄，构造成虚拟候选。
## 英雄不在手牌（没有 hi），用 {"hero": true, "cid": ...} 标记，落到 _ai_cycle_decide /
## 策略档的响应选项里，执行时走 cycle_react_hero 而非 cycle_react。门禁与
## cycle_react_hero 完全同源，避免"列出来却打不出"。


static func duel_react_hero_option(sim: Variant, s: int) -> Dictionary:
	var tail: Variant = sim._cycle_target_item()
	if tail.is_empty() or int(tail.get("side", -1)) == s:
		return {}
	if sim.pending_counter.is_empty() or sim.winner != -1:
		return {}
	if s != int(sim.pending_counter.get("actor", -1)) or s != sim.priority_side:
		return {}
	var hs: Variant = sim.hero_for_side(s)
	if hs.is_empty() or bool(sim.hero_played[s]):
		return {}
	var cid = String(hs.get("id", ""))
	if not sim._is_react_unit_card(cid):
		return {}
	if sim.hero_block_reason(s) != "" or sim.timing_block_reason(s, cid) != "":
		return {}
	var bfs: Variant = sim._ambush_react_bfs(s, cid)
	if bfs.is_empty() and not bool(sim._timing_flags(cid).get("reaction", false)):
		return {}
	return {"hero": true, "hi": -1, "cid": cid, "name": sim.card_name(cid),
		"energy": int((sim.cards.get(cid, {}) as Dictionary).get("energy", 0))}


## 某张手牌能否现在用于反制；空串 = 可以。链上有任意合法目标即可。


static func counter_card_block(sim: Variant, s: int, hi: int) -> String:
	var hand: Array = sim.ps[s]["hand"]
	if hi < 0 or hi >= hand.size():
		return "手牌索引无效"
	var cid = String(hand[hi])
	var spec: Dictionary = sim.COUNTER_SPELLS.get(cid, {})
	if spec.is_empty():
		return "「%s」不是反制牌" % sim.card_name(cid)
	if sim._counter_candidates(s, cid).is_empty():
		# 链上其实有法术、只是被费用/符能上限挡下时，报出具体原因
		# （例：蔑视不能康符能 2 的星落），而不是笼统的「没有可反制的法术」。
		for it_v in sim.spell_chain:
			var it = it_v as Dictionary
			if bool(it.get("trigger", false)):
				continue
			var block_why: Variant = sim._counter_target_block(s, cid, it)
			if block_why != "":
				return "「%s」不可用：%s" % [sim.card_name(cid), block_why]
		return "结算链上没有能被「%s」反制的法术" % sim.card_name(cid)
	# 响应者自身的出牌限制（例如已被夜阑谣禁止打出法术）
	var reason: Variant = sim.play_block_reason(s, cid)
	if reason != "":
		return reason
	return ""


## 击退的目标条件：原法术确实能以「响应者的战场单位」为合法目标，
## 且不是多目标/只指向施法者自己单位的法术。


static func _spell_can_hit_responder_bf(sim: Variant, caster: int, cid: String, responder: int) -> bool:
	if sim.units_in_bf(responder, 0).is_empty() and sim.units_in_bf(responder, 1).is_empty():
		return false
	var sp: Dictionary = sim.spell_of(cid)
	for op in (sp.get("ops", []) as Array):
		var on = String(op.get("op", ""))
		if not sim.COUNTER_UNIT_TARGET_OPS.has(on):
			continue
		# 只指向施法者自己单位的法术不是「以友方单位为目标」的敌方法术
		if String(op.get("scope", "any")) == "own":
			continue
		# 多段指定两个不同目标 → 不满足「不以其他友方单位为目标」
		if int(op.get("shots", 1)) > 1:
			return false
		# 用与施法结算相同的目标过滤，确认响应者的战场单位确实可选。
		var scope = String(op.get("scope", "any"))
		var bf_only = bool(op.get("bf_only", on in ["bounce", "move_base", "steal",
			"fleeting", "destroy_unit"]))
		var mm = int(op.get("max_might", 0))
		var dom = String(op.get("domain", ""))
		var cands: Array
		if dom != "":
			cands = sim._spell_targets_domain(caster, bf_only, dom, scope)
		else:
			cands = sim._spell_targets(caster, bf_only, mm, scope)
		for u in cands:
			if int(u["side"]) == responder \
					and sim.bf_of(int(u["col"]), int(u["row"])) != -1:
				return true
	return false


## ---------- 结算链四步循环（规则 337–340，2026-11-13 完整版） ----------
##
## 步骤 1 确认（337）：本引擎在出牌管线内同步完成（费用支付、卡离手）→ 链项均为已确认。
## 步骤 2 执行（338）：拥有优先行动权的玩家可打出符合时机的牌（进入结算链）或让过。
## 步骤 3 让过（339）：所有玩家依次让过且无人加项 → 步骤 4。
## 步骤 4 结算（340）：结算最新的已确认项（后发先至）；链空时开环继续，
##   法术对决期间焦点按回合顺序传递（340.2.a），否则优先行动权交给链上最新项的控制者（340.4）。
##
## 焦点（313）：施法者获得焦点（312.2.b）→ 同时获得优先行动权（313.2）；
##   让过保留焦点（313.3）；链空焦点轮转（340.2.a）；普通状态无焦点（313.5）。
## 原型口径：施法者对自己的法术不设响应窗（自动让过），避免自问自答；
##   多层反制（反制"反制牌"）与焦点轮转后的 [迅捷]/[反应] 续招均完整支持。

## 黛安娜 · 皎月化身：法术对决开始 → 若她在战场上，可支付[1]进行[洞察]，
## 随后展示顶牌，若为法术则抽取。原型按「能付则付」自动支付并触发一次。
## 触发时记录来源信息（383.2.c.3.b：入链后即使来源离场仍按记录结算）。
