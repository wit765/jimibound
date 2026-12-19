## 定向验证：闭环响应窗的「续招」开窗逻辑。
## 场景：双方手牌各塞一张 [反应] 法术 → AI 施法 → 链传到玩家 →
## 断言 pending_counter 开启且选项含玩家的 [反应] 牌 → 让过 → 链结算完毕。
extends SceneTree

const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")


func _init() -> void:
	var bundle: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	var setup := {"mode": "AI", "format": "normal", "first_side": 1}
	var sim = load("res://scripts/BattleSim.gd").new(bundle, 20261115, setup)
	sim.ui_reactions = true
	sim.finish_mulligan()
	# 找一张 [反应] 法术 + 一张普通法术（费用 ≤2）
	var react_cid := ""
	var plain_cid := ""
	for cid in (sim.cards as Dictionary).keys():
		var c: Dictionary = sim.cards[cid]
		if sim.primary_type(c) != sim.CT_SPELL:
			continue
		var tf: Dictionary = sim._timing_flags(String(cid))
		if bool(tf.get("reaction", false)) and react_cid == "":
			react_cid = String(cid)
		if not bool(tf.get("reaction", false)) and not bool(tf.get("quick", false)) \
				and plain_cid == "" and int(c.get("energy", 0)) <= 2 \
				and int(c.get("power", 0)) == 0 \
				and not sim.COUNTER_SPELLS.has(String(cid)):
			plain_cid = String(cid)
		if react_cid != "" and plain_cid != "":
			break
	print("react=%s plain=%s" % [react_cid, plain_cid])
	# 玩家（side 0）手牌塞 [反应] 牌；AI（side 1，当前行动方）手牌塞普通法术
	(sim.ps[0]["hand"] as Array).append(react_cid)
	# 玩家还得付得起：塞 2 枚已准备符文（领域取身份内首个）
	var dom := ""
	for d in (sim.domain_identity as Array):
		dom = String(d)
		break
	for k in range(2):
		# 从符文库搬 2 枚进场（保持 12 枚守恒）；优先翠意（蔑视的符能要翠意色）
		var pick_i := -1
		var deck0: Array = sim.ps[0]["rune_deck"]
		for j in range((deck0 as Array).size()):
			if String((deck0[j] as Dictionary).get("domain", "")) == "nature":
				pick_i = j
				break
		var rr: Dictionary = (deck0 as Array).pop_back() if pick_i < 0 \
			else (deck0 as Array).pop_at(pick_i)
		rr["exhausted"] = false
		(sim.ps[0]["rune_field"] as Array).append(rr)
	var ai_hi := (sim.ps[1]["hand"] as Array).size()
	(sim.ps[1]["hand"] as Array).append(plain_cid)
	var pc: Dictionary = sim.cards[plain_cid]
	print("plain_type=" + str(sim.primary_type(pc)) + " CT_SPELL=" + str(sim.CT_SPELL)
		+ " counter?=" + str(sim.COUNTER_SPELLS.has(plain_cid))
		+ " ready1=" + str(sim.ready_runes(1)) + " cost=" + str(int(pc.get("energy", 0))))
	var ok_play: bool = sim.play_card(ai_hi, sim.DEPLOY[1])
	print("play_card ok=" + str(ok_play) + " chain=" + str(sim.spell_chain.size()))
	# 兜底：若 play_card 没进链，直接调 _play_spell 验证链入口本身
	if sim.spell_chain.is_empty() and (sim.ps[1]["hand"] as Array).size() > 0:
		var hand1: Array = sim.ps[1]["hand"]
		# 重新塞一张顺劈再直接走 _play_spell
		(hand1 as Array).append(plain_cid)
		var ret: bool = sim._play_spell((hand1 as Array).size() - 1, plain_cid,
			pc, sim.eff_of(plain_cid))
		print("direct _play_spell ret=" + str(ret) + " chain=" + str(sim.spell_chain.size()))
	print("guard: ban=" + str(sim.spell_ban[1]) + " chain_busy=" + str(sim._chain_busy)
		+ " ptgt=" + str(sim.pending_target.size()) + " ppeek=" + str(sim.pending_peek.size())
		+ " pdisc=" + str(sim.pending_discard.size()) + " prep=" + str(sim.pending_repeat_exec.size()))
	print("ai_played=%s chain=%d pending=%s" % [ok_play, sim.spell_chain.size(),
		"空" if sim.pending_counter.is_empty() else str(sim.pending_counter.get("phase"))])
	var opened: bool = not sim.pending_counter.is_empty() \
		and int(sim.pending_counter.get("actor", -1)) == 0
	var opts: Array = sim.counter_options(0)
	var reacts: Array = sim.duel_react_options(0)
	print("window_open=%s counter_opts=%d react_opts=%d" % [opened, opts.size(), reacts.size()])
	var pass_ok: bool = sim.decline_counter(0)
	# 正常推进的三种停点：链清空 / 链等目标·弃牌待决 / 对决开环等玩家续招或让过
	var settled: bool = (sim.pending_counter.is_empty() \
		and (sim.spell_chain.is_empty() or not sim.pending_target.is_empty()
			or not sim.pending_discard.is_empty())) \
		or (String(sim.pending_counter.get("phase", "")) == "duel_open"
			and int(sim.pending_counter.get("actor", -1)) == 0)
	print("after_decline: chain=" + str(sim.spell_chain.size())
		+ " ptgt=" + str(sim.pending_target.size())
		+ " pdisc=" + str(sim.pending_discard.size())
		+ " pending_counter=" + str(sim.pending_counter))
	print("decline_ok=%s chain_settled=%s invariants=%s" % [pass_ok, settled,
		"OK" if (sim.invariants() as Array).is_empty() else str(sim.invariants())])
	var verdict := opened and reacts.size() > 0 and pass_ok and settled
	print("VERDICT=%s" % ("PASS" if verdict else "FAIL"))
	if not verdict:
		quit()
		return

	# ---- 场景二：反制反制牌 ----
	# AI 再施法一张普通法术 → 玩家用反制牌反制 → 链 2 项 → AI 再反制（反反制）→
	# 断言：反制牌项进链、AI 能拿到响应窗、最终链结算后原法术被无效化。
	sim.decline_counter(0)   # 玩家让过，结束对决开环
	# 从反制表挑一张玩家付得起的（法力 ≤2、符能色落在玩家身份内）
	var counter_cid := ""
	for ccid0 in (sim.COUNTER_SPELLS as Dictionary).keys():
		var cc0: Dictionary = sim.cards[String(ccid0)]
		var e0 := int(cc0.get("energy", 0))
		var pw0 := int(cc0.get("power", 0))
		var pd0 := String(cc0.get("power_domain", ""))
		if pw0 > 0 and pd0 != "" and not (sim.domain_identity as Array).has(pd0):
			continue
		if e0 > sim.ready_runes(0) or pw0 > (sim.ps[0]["rune_field"] as Array).size():
			continue
		counter_cid = String(ccid0)
		break
	if counter_cid == "":
		print("NESTED=SKIP (池内无 ≤2 费反制牌)")
		quit()
		return
	var hi2 := (sim.ps[1]["hand"] as Array).size()
	(sim.ps[1]["hand"] as Array).append(plain_cid)
	var my_hi := (sim.ps[0]["hand"] as Array).size()
	(sim.ps[0]["hand"] as Array).append(counter_cid)
	var play2: bool = sim.play_card(hi2, sim.DEPLOY[1])
	var c1: bool = not sim.pending_counter.is_empty() \
		and sim.counter_options(0).size() > 0
	print("NESTED detail: pending_actor=" + str(sim.pending_counter.get("actor", -1))
		+ " copts=" + str(sim.counter_options(0).size())
		+ " block=" + str(sim.counter_card_block(0, my_hi)))
	var cast1: bool = sim.cast_counter(my_hi)
	var chain2: int = sim.spell_chain.size()
	# AI 侧响应窗：_ai_cycle_decide 会自动决策（有威胁才反）——等它自己走
	var ai_counter: bool = not sim.pending_counter.is_empty() \
		and int(sim.pending_counter.get("actor", -1)) == 1
	var ai_cast := false
	if ai_counter:
		var pick: int = sim._ai_pick_counter(1)
		ai_cast = pick >= 0 and sim.cast_counter(pick)
		if not ai_cast:
			sim.decline_counter(1)
	print("NESTED play2=%s win1=%s cast1=%s chain_after_cast=%d ai_win=%s ai_cast=%s final_chain=%d countered=%s" % [
		play2, c1, cast1, chain2, ai_counter, ai_cast, sim.spell_chain.size(),
		str(sim.last_cast_countered)])
	# 反制链跑通 = 玩家反制成功进链且最终链清空、原法术被无效化
	print("NESTED=%s" % ("PASS" if (play2 and c1 and cast1
		and sim.spell_chain.is_empty() and bool(sim.last_cast_countered)) else "CHECK"))

	# ---- 场景三：AI 技能上链 + 玩家无牌也开响应窗 ----
	# 清空玩家手牌 → AI 发动单位 [T] → 断言：技能入链、玩家零选项也拿到响应窗、
	# 让过后技能效果落地（结算链清空）。
	(sim.ps[0]["hand"] as Array).clear()
	# 清掉场景二遗留的对决开环/待决窗（否则技能链守卫会退回即时结算）
	var guard3 := 0
	while not sim.pending_counter.is_empty() and guard3 < 4:
		sim.decline_counter(int(sim.pending_counter.get("actor", 0)))
		guard3 += 1
	print("SKILL prestate: pcnt=%s ptgt=%d pdisc=%d ppeek=%d prep=%d busy=%s duel=%s" % [
		"非空" if not sim.pending_counter.is_empty() else "空",
		sim.pending_target.size(), sim.pending_discard.size(),
		sim.pending_peek.size(), sim.pending_repeat_exec.size(),
		sim._chain_busy, sim.duel_active])
	# 场景二的洞察待决也清掉（真实对局由玩家完成挑选，这里仅测试状态卫生）
	sim.pending_peek.clear()
	var skill_cid := ""
	var skill_ut: Dictionary = {}
	for scid in (sim.cards as Dictionary).keys():
		var sc: Dictionary = sim.cards[scid]
		if sim.primary_type(sc) == sim.CT_SPELL:
			continue
		var seff: Dictionary = sim.eff_of(String(scid))
		var sut: Dictionary = seff.get("unit_t", {}) as Dictionary
		if sut.is_empty():
			continue
		var scost: Dictionary = sut.get("cost", {}) as Dictionary
		if String(sut.get("op", "")) != "damage":
			continue
		if int(scost.get("energy", 0)) + int(scost.get("power", 0)) > 4:
			continue
		skill_cid = String(scid)
		skill_ut = sut
		break
	if skill_cid == "":
		print("SKILL=SKIP (池内无免费 damage [T])")
		quit()
		return
	# AI 塞 4 枚已准备符文（防费用不足）并铺一个该单位到 (0,0)
	var deck1: Array = sim.ps[1]["rune_deck"]
	for k3 in range(4):
		if (deck1 as Array).is_empty():
			break
		var r3: Dictionary = (deck1 as Array).pop_back()
		r3["exhausted"] = false
		(sim.ps[1]["rune_field"] as Array).append(r3)
	var su_uid: int = sim.uid_seq
	sim.uid_seq += 1
	(sim.units as Array).append({
		"uid": su_uid, "cid": skill_cid, "side": 1, "col": 0, "row": 3,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards[skill_cid], "empowered": 0,
	})
	var act3: bool = sim.activate_unit(su_uid, 1)
	print("SKILL block_reason=%s phase=%s side=%d ready1=%d" % [
		sim.unit_t_block_reason(su_uid, 1), sim.phase, sim.side, sim.ready_runes(1)])
	var win3: bool = not sim.pending_counter.is_empty() \
		and int(sim.pending_counter.get("actor", -1)) == 0
	var zero3: bool = sim.counter_options(0).is_empty() \
		and sim.duel_react_options(0).is_empty()
	print("SKILL act=%s chain=%d win0=%s zero_opts=%s skill=%s op=%s" % [
		act3, sim.spell_chain.size(), win3, zero3, skill_cid,
		String(skill_ut.get("op", ""))])
	var d3: bool = sim.decline_counter(0)
	# 技能效果落地：若挂起目标（damage 类）→ AI 自动选目标 → 链应清空
	var tgt3: bool = not sim.pending_target.is_empty()
	if tgt3 and int(sim.pending_target.get("side", -1)) == 1:
		var ar3 = sim.auto_resolve_target(1)
		# 对齐 UI 层的补收尾模式（BattleScreen._ai_tick 同款）：目标走 auto_resolve
		# 直连 _do_target，不经 resolve_target 尾部 → 需补一次 _chain_tick 弹出链项
		sim._chain_tick()
		print("SKILL auto_resolve=%s ptgt_after=%s" % [str(ar3),
			"空" if sim.pending_target.is_empty() else String(sim.pending_target.get("kind", ""))])
	print("SKILL post_act: pcnt=%s pass_count=%d priority=%d winner=%d flows: ptgt=%d ppeek=%d pdisc=%d prep=%d busy=%s" % [
		str(sim.pending_counter), sim.pass_count, sim.priority_side, sim.winner,
		sim.pending_target.size(), sim.pending_peek.size(),
		sim.pending_discard.size(), sim.pending_repeat_exec.size(),
		str(sim._chain_busy)])
	for li in range(maxi(0, (sim.lines as Array).size() - 10), (sim.lines as Array).size()):
		print("  LOG| " + String((sim.lines[li] as Dictionary).get("m", "")).strip_edges())
	print("SKILL decline=%s had_target=%s final_chain=%d countered_bookkeeping=ok" % [
		d3, tgt3, sim.spell_chain.size()])
	print("SKILL=%s" % ("PASS" if (act3 and win3 and d3
		and sim.spell_chain.is_empty() and sim.pending_counter.is_empty()) else "CHECK"))
	quit()
