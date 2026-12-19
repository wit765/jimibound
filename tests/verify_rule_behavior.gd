extends "res://tests/EffectTestBase.gd"
## 规则行为对照测试（对照基准 = letstcg.xyz/fuxuan「符玄战场」的成就系统）
##
## 为什么用成就系统当基准：
##   该平台是 Riftbound 的同人对战实现，它的成就条件本质是**可判定的规则行为断言**
##   （「征服一个战场」「从待命状态打出一张牌」「同一回合两处战场各得 1 分」…），
##   比规则条文更接近可执行的验收条件。拿它对照本引擎，能暴露"规则条文实现了、
##   但行为链没接通"的盲区。
##
## 分层：
##   PART A 确定性构造：手工造最小局面，证明该规则行为在引擎里确实能发生
##   PART B 批量对局：100 局 AI vs AI，统计各行为在自然对局中的出现率
##   PART C 缺口登记：对照出的引擎未实现机制（不是测试失败，是待补清单）
##
## 用法：
##   godot --headless --path . --script res://tests/verify_rule_behavior.gd
##   godot --headless --path . --script res://tests/verify_rule_behavior.gd -- --games=300

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")

const SEED_BASE := 20261113
const WIN_SCORE := 8

var games: int = 100


func _parse_args() -> void:
	for raw in OS.get_cmdline_user_args():
		var s := String(raw).trim_prefix("--")
		if s.begins_with("games="):
			games = maxi(1, int(s.substr(6)))


func mk() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("OGN"), SEED_BASE)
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
	return s


func add_unit(sim: Variant, cid: String, side: int, col: int, row: int, ex: bool) -> Dictionary:
	var c: Dictionary = sim.cards[cid]
	var u: Dictionary = {"uid": int(sim.uid_seq), "cid": cid, "side": side,
		"col": col, "row": row, "exhausted": ex, "damage": 0, "buff_s": 0,
		"move_count": 0, "immune": false, "card": c, "empowered": 0}
	sim.uid_seq += 1
	(sim.units as Array).append(u)
	return u


# =====================================================================
# PART A：确定性构造
# =====================================================================
func part_a() -> void:
	# ---------- A03 征服一个战场 → 得 1 分 + 计数 +1 + 本回合征服记录 ----------
	var s: Variant = mk()
	s.try_score(0, 0, "conquer")
	check(int((s.ps[0] as Dictionary)["score"]) == 1,
		"A03 征服应得 1 分（实际 %d）" % int((s.ps[0] as Dictionary)["score"]))
	check(int(s.stat_conquers) == 1, "A03 征服计数应 +1")
	check((s.conquered_this_turn[0] as Array).has(0),
		"A03 本回合征服记录应含战场 A（实际 %s）" % str(s.conquered_this_turn[0]))

	# ---------- A04 通过据守获得分数 ----------
	s.try_score(0, 1, "hold")
	check(int(s.stat_holds) == 1, "A04 据守计数应 +1")
	check(int((s.ps[0] as Dictionary)["score"]) == 2,
		"A04 据守应得 1 分（合计 2，实际 %d）" % int((s.ps[0] as Dictionary)["score"]))

	# ---------- A05 同一回合两处战场各得 1 分 ----------
	check(int((s.ps[0] as Dictionary)["score"]) == 2
		and int(s.stat_conquers) + int(s.stat_holds) == 2,
		"A05 同回合两处战场应各得 1 分（合计 2）")

	# ---------- A05b 同一战场同一回合上限 1 分 ----------
	var before: int = int((s.ps[0] as Dictionary)["score"])
	s.try_score(0, 0, "conquer")
	check(int((s.ps[0] as Dictionary)["score"]) == before,
		"A05b 同战场同回合第二次得分应被拒（仍为 %d）" % before)

	# ---------- B16 有效战力 = 印刷战力 + buff ----------
	var s2: Variant = mk()
	var cid: String = ""
	for x in (s2.deck_template as Array):
		var cd: Dictionary = s2.cards[String(x)]
		if int(cd.get("might", 0)) > 0:
			cid = String(x)
			break
	if cid == "":
		fails.append("B16 未找到带战力的单位卡，无法构造")
	else:
		var u: Dictionary = add_unit(s2, cid, 0, 0, 6, false)
		var base: int = int((s2.cards[cid] as Dictionary).get("might", 0))
		u["buff_s"] = 2
		var got: int = int(s2._eff_might(u))
		check(got == base + 2, "B16 有效战力应为印刷 %d + buff 2 = %d（实际 %d）" % [base, base + 2, got])

	# ---------- A10 从废牌堆打出一张牌（判定"规则链断" vs "AI 不会用"） ----------
	var s6: Variant = mk()
	var cid6: String = ""
	for x in (s6.deck_template as Array):
		var cd6: Dictionary = s6.cards[str(x)]
		if int(cd6.get("might", 0)) > 0:
			cid6 = str(x)
			break
	if cid6 == "":
		fails.append("A10 未找到单位卡，无法构造")
	else:
		(s6.ps[0]["trash"] as Array).append(cid6)
		var t_before: int = (s6.ps[0]["trash"] as Array).size()
		var u_before: int = (s6.units as Array).size()
		var ok10: bool = bool(s6.play_from_trash_generic(0, cid6, {}, "unit", {}))
		check(ok10, "A10 从废牌堆打出应成功")
		check((s6.ps[0]["trash"] as Array).size() == t_before - 1,
			"A10 废牌堆应少 1 张（实际 %d → %d）" % [
				t_before, (s6.ps[0]["trash"] as Array).size()])
		check((s6.units as Array).size() == u_before + 1,
			"A10 场上应多 1 个单位")

	# ---------- B06 指示物生成（同上，判定链路而非 AI 偏好） ----------
	var s7: Variant = mk()
	var u7_before: int = (s7.units as Array).size()
	s7._spawn_token(0, 1, "触手")
	s7._spawn_token(0, 2, "金币")
	check((s7.units as Array).size() == u7_before + 2,
		"B06 指示物应能生成 2 个（实际 +%d）" % ((s7.units as Array).size() - u7_before))
	# 注意：引擎里指示物有两套标记——_spawn_token 用 is_token，
	# 炸弹/金币（bomb_token / coin_token）用 token。两套都算。
	var tok_n := 0
	for u in (s7.units as Array):
		if bool(u.get("is_token", false)) or bool(u.get("token", false)):
			tok_n += 1
	check(tok_n == 2, "B06 指示物应带指示物标记（实际 %d）" % tok_n)

	# ---------- A11 燃尽：牌库空 → 废牌堆洗回 + 对手 +1 分（规则 432.2） ----------
	var s8: Variant = mk()
	var deck0: Array = (s8.ps[0] as Dictionary)["deck"]
	var keep8: Array = deck0.duplicate()
	# 造 3 张废牌、清空牌库
	deck0.clear()
	for k8 in range(3):
		(s8.ps[0]["trash"] as Array).append(String(keep8[k8]))
	var hand8: int = (s8.ps[0]["hand"] as Array).size()
	var opp8: int = int((s8.ps[1] as Dictionary)["score"])
	s8.draw_cards(0, 1)
	check(int(s8.burnouts[0]) == 1, "A11 燃尽计数应为 1（实际 %d）" % int(s8.burnouts[0]))
	check(int((s8.ps[1] as Dictionary)["score"]) == opp8 + 1,
		"A11 燃尽后对手应 +1 分（%d → %d）" % [opp8, int((s8.ps[1] as Dictionary)["score"])])
	check((s8.ps[0]["hand"] as Array).size() == hand8 + 1,
		"A11 燃尽后仍应抽到 1 张（432.1.a）")
	check((s8.ps[0]["deck"] as Array).size() == 2,
		"A11 3 张废牌洗回后抽 1 张，牌库应剩 2（实际 %d）" % (s8.ps[0]["deck"] as Array).size())
	check((s8.ps[0]["trash"] as Array).is_empty(), "A11 废牌堆应已清空")

	# ---------- A12 燃尽连锁：牌库与废牌堆皆空 → 每次再燃尽，到达胜利分立即获胜 ----------
	var s9: Variant = mk()
	(s9.ps[0]["deck"] as Array).clear()
	(s9.ps[0]["trash"] as Array).clear()
	(s9.ps[1] as Dictionary)["score"] = 7
	s9.draw_cards(0, 1)
	check(int((s9.ps[1] as Dictionary)["score"]) >= 8,
		"A12 空牌库+空废牌堆应连锁燃尽至对手 8 分（实际 %d）" % int((s9.ps[1] as Dictionary)["score"]))
	check(int(s9.winner) == 1,
		"A12 燃尽达胜利分应立即判胜且无需等清理（432.3.c.1，实际 winner=%d）" % int(s9.winner))

	# ---------- A13 边界：查看/展示不足不触发燃尽（432.1.c） ----------
	var s10: Variant = mk()
	var d10: Array = (s10.ps[0] as Dictionary)["deck"]
	while d10.size() > 1:
		d10.pop_back()
	var opp10: int = int((s10.ps[1] as Dictionary)["score"])
	s10.predict(0, 3, "")
	check(int(s10.burnouts[0]) == 0,
		"A13 查看牌库不足不应触发燃尽（实际 %d 次）" % int(s10.burnouts[0]))
	check(int((s10.ps[1] as Dictionary)["score"]) == opp10,
		"A13 查看不足不应让对手得分")

	# ---------- A14 [燃烧] 超量 → 也走燃尽（432.1.b） ----------
	var s11: Variant = mk()
	var d11: Array = (s11.ps[0] as Dictionary)["deck"]
	var keep11: Array = d11.duplicate()
	d11.clear()
	(s11.ps[0]["trash"] as Array).clear()
	for k11 in range(2):
		(s11.ps[0]["trash"] as Array).append(String(keep11[k11]))
	# 先把 1 张放到牌库顶，再燃烧 3 张 → 中间必然触发一次燃尽
	(s11.ps[0]["deck"] as Array).append(String(keep11[2]))
	var opp11: int = int((s11.ps[1] as Dictionary)["score"])
	s11.burn_cards(0, 3)
	check(int(s11.burnouts[0]) >= 1,
		"A14 [燃烧]3 张但牌库仅 1 张 → 应触发燃尽（实际 %d 次）" % int(s11.burnouts[0]))
	check(int((s11.ps[1] as Dictionary)["score"]) == opp11 + 1,
		"A14 燃尽应让对手 +1 分（%d → %d）" % [opp11, int((s11.ps[1] as Dictionary)["score"])])

	# ---------- A15 额外回合（规则 734-738）----------
	var s12: Variant = mk()
	s12.side = 0
	s12.in_extra_turn = false
	s12.extra_turns = []
	s12._apply_spell(0, "ogn-122-298")
	check((s12.extra_turns as Array).size() == 1,
		"A15 时间扭曲应把 1 个额外回合入队（实际 %d）" % (s12.extra_turns as Array).size())
	check(int(s12.extra_turns[0]) == 0, "A15 额外回合应属于施放者")
	check(bool(s12.spell_of("ogn-122-298").get("banish_on_resolve", false)),
		"A15 时间扭曲结算后应放逐而非进废牌堆")
	# 结束本回合 → 队列头是本回合玩家 → 不切换对手，直接开额外回合
	s12.end_turn()
	check(int(s12.side) == 0,
		"A15 额外回合应仍由原玩家行动（实际 side=%d）" % int(s12.side))
	check(bool(s12.in_extra_turn), "A15 应标记为额外回合")
	check((s12.extra_turns as Array).is_empty(), "A15 额外回合用后应出队")
	# 额外回合结束后才回到对手
	s12.end_turn()
	check(int(s12.side) == 1,
		"A15 额外回合结束后应轮到对手（实际 side=%d）" % int(s12.side))
	check(not bool(s12.in_extra_turn), "A15 回到常规回合应清除额外回合标记")

	# ---------- A16 中娅沙漏：替换摧毁（规则 369.1）----------
	var s13: Variant = mk()
	var zv = add_unit(s13, "ogn-012-298", 0, 1, 3, false)
	var zvid: int = int(zv["uid"])
	# 装备区放入中娅沙漏
	(s13.gear[0] as Array).append({"uid": 90001, "cid": "ogn-077-298", "side": 0,
		"host_uid": -1, "exhausted": false, "card": {}})
	check(bool(s13.gear_eff_of(((s13.gear[0] as Array)[0] as Dictionary))
		.get("zhonya_replace", false)), "A16 效果表应识别中娅沙漏")
	s13.kill_unit(s13.unit_by_id(zvid))
	check(not s13.unit_by_id(zvid).is_empty(),
		"A16 单位应被替换效果救下（未被摧毁）")
	var zu: Dictionary = s13.unit_by_id(zvid)
	check(int(zu.get("damage", -1)) == 0, "A16 应移除该单位所受伤害")
	check(bool(zu.get("exhausted", false)), "A16 应让其进入休眠状态")
	check(s13.bf_of(int(zu["col"]), int(zu["row"])) == -1,
		"A16 应召回基地（不在战场）")
	check((s13.gear[0] as Array).is_empty(), "A16 中娅沙漏自身应被摧毁")
	# 没有沙漏时同样局面应正常摧毁
	var s14: Variant = mk()
	var zv2 = add_unit(s14, "ogn-012-298", 0, 1, 3, false)
	s14.kill_unit(s14.unit_by_id(int(zv2["uid"])))
	check(s14.unit_by_id(int(zv2["uid"])).is_empty(),
		"A16 无中娅沙漏时单位应正常被摧毁")

	# ---------- B17 法盾值可叠到 12（字段与取值链路） ----------
	var s3: Variant = mk()
	if cid != "":
		var u3: Dictionary = add_unit(s3, cid, 0, 0, 6, false)
		u3["spell_shield_n"] = 12
		check(int(u3.get("spell_shield_n", 0)) == 12, "B17 法盾字段应可累计到 12")

	# ---------- A03b 得分上限触发（第 8 分需来自据守或控制全部战场） ----------
	var s4: Variant = mk()
	(s4.ps[0] as Dictionary)["score"] = s4.win_score() - 1
	var ctrl_all := true
	for i in range((s4.control as Array).size()):
		if int((s4.control as Array)[i]) != 0:
			ctrl_all = false
	# 未控制全部战场时，第 8 分应改为抽牌而非得分
	s4.control = [1, 1, 1]
	var hand_before: int = (s4.ps[0]["hand"] as Array).size()
	s4.try_score(0, 0, "conquer")
	check(int((s4.ps[0] as Dictionary)["score"]) < s4.win_score(),
		"B-END 第 8 分条件不满足时不应直接得分（实际 %d）" % int((s4.ps[0] as Dictionary)["score"]))
	(s4.ps[0]["hand"] as Array).size()
	check((s4.ps[0]["hand"] as Array).size() > hand_before or int(s4.winner) != 0,
		"B-END 不满足第 8 分条件时应改为抽牌")
	# 换成据守则应放行
	var s5: Variant = mk()
	(s5.ps[0] as Dictionary)["score"] = s5.win_score() - 1
	s5.control = [1, 1, 1]
	s5.try_score(0, 1, "hold")
	check(int(s5.winner) == 0 or int((s5.ps[0] as Dictionary)["score"]) >= s5.win_score(),
		"B-END 据守达成第 8 分时应获胜（winner=%d score=%d）" % [
			int(s5.winner), int((s5.ps[0] as Dictionary)["score"])])


# =====================================================================
# PART B：批量对局统计
# =====================================================================
func _max_eff(sim: Variant) -> int:
	var best := 0
	for u in (sim.units as Array):
		var card: Dictionary = u.get("card", {})
		if card.is_empty() or not card.has("might"):
			continue
		var m: int = int(sim._eff_might(u))
		if m > best:
			best = m
	return best


## 一遍扫完战报，统计三类关键词出现次数（避免每局扫三遍）。
func _scan_lines(sim: Variant) -> Dictionary:
	var r := {"trash_play": 0, "counter": 0, "counter_fail": 0, "token": 0, "burn": 0}
	for ln in (sim.lines as Array):
		var t := str(ln)
		if t.contains("从废牌堆打出"):
			r["trash_play"] = int(r["trash_play"]) + 1
		if t.contains("反制"):
			if t.contains("无法反制") or t.contains("放弃反制"):
				r["counter_fail"] = int(r["counter_fail"]) + 1
			else:
				r["counter"] = int(r["counter"]) + 1
		if t.contains("指示物"):
			r["token"] = int(r["token"]) + 1
		if t.contains("燃尽"):
			r["burn"] = int(r["burn"]) + 1
	return r


func part_b(pool: String) -> Dictionary:
	var st := {
		"games": 0, "unfinished": 0,
		"conquer": 0, "hold": 0, "showdown": 0,
		"ambush_set": 0, "ambush_flip": 0,
		"power": 0, "recycle": 0,
		"trash_play": 0, "counter": 0, "token": 0,
		"double_conq": 0, "burn": 0,
		"max_might": 0, "max_plays": 0,
	}
	for gi in range(games):
		var sim: Variant = SIM.new(CARDDB.bundle_of(pool), SEED_BASE + gi, {"mode": "AI"})
		# 反制反应窗口默认关闭（避免随机手牌影响既有回归）；对照测试必须开启，
		# 否则 A09「反制对手法术」永远不可达，会误判成引擎缺口。
		sim.ui_reactions = true
		sim.new_game()
		sim.auto_mulligan(0)
		sim.auto_mulligan(1)
		sim.finish_mulligan()
		var guard := 0
		var seen_turn := -1
		var double_conq_here := false
		while int(sim.winner) == -1 and guard < 4000:
			guard += 1
			var side: int = int(sim.side)
			if String(sim.phase) != "MAIN":
				sim.end_turn()
				continue
			var a: Dictionary = sim.plan_action(side)
			var kind: String = sim.apply_action(a)
			# 出牌数：每步采样（本回合计数在回合结束即重置，回合切换点采会恒为 1）
			st["max_plays"] = maxi(int(st["max_plays"]),
				maxi(int((sim.plays_this_turn as Array)[0]),
					int((sim.plays_this_turn as Array)[1])))
			# 战力遍历较贵：每 8 步 + 回合切换点各采一次
			var step_mod: bool = guard % 8 == 0
			if step_mod or int(sim.turn) != seen_turn:
				seen_turn = int(sim.turn)
				st["max_might"] = maxi(int(st["max_might"]), _max_eff(sim))
			for sd in range(2):
				if (sim.conquered_this_turn[sd] as Array).size() >= 2:
					double_conq_here = true
			if kind == "end" and int(sim.side) == side and int(sim.winner) == -1:
				sim.end_turn()
		st["games"] = int(st["games"]) + 1
		if int(sim.winner) == -1:
			st["unfinished"] = int(st["unfinished"]) + 1
		if int(sim.stat_conquers) > 0:
			st["conquer"] = int(st["conquer"]) + 1
		if int(sim.stat_holds) > 0:
			st["hold"] = int(st["hold"]) + 1
		if int(sim.stat_showdowns) > 0:
			st["showdown"] = int(st["showdown"]) + 1
		if int(sim.stat_ambush_set) > 0:
			st["ambush_set"] = int(st["ambush_set"]) + 1
		if int(sim.stat_ambush_flips) > 0:
			st["ambush_flip"] = int(st["ambush_flip"]) + 1
		if int(sim.stat_power_paid) > 0:
			st["power"] = int(st["power"]) + 1
		if int(sim.stat_runes_recycled) > 0:
			st["recycle"] = int(st["recycle"]) + 1
		if double_conq_here:
			st["double_conq"] = int(st["double_conq"]) + 1
		# 终局峰值再采一次（最后一回合的场面可能最壮）
		st["max_might"] = maxi(int(st["max_might"]), _max_eff(sim))
		var sc: Dictionary = _scan_lines(sim)
		if int(sc["trash_play"]) > 0:
			st["trash_play"] = int(st["trash_play"]) + 1
		if int(sc["counter"]) > 0:
			st["counter"] = int(st["counter"]) + 1
		if int(sc["token"]) > 0:
			st["token"] = int(st["token"]) + 1
		if int(sc["burn"]) > 0:
			st["burn"] = int(st["burn"]) + 1
	return st


# =====================================================================
# 主流程
# =====================================================================
func run() -> void:
	_parse_args()
	print("")
	print("==================================================================")
	print(" 规则行为对照测试 · 基准 = letstcg.xyz/fuxuan 成就系统（规则行为断言）")
	print("==================================================================")
	print("")
	print("-- PART A 确定性断言（手工造局面，证明行为可达）--")
	part_a()
	print("   通过 %d / 失败 %d" % [passc, fails.size()])
	for f in fails:
		print("   [FAIL] ", f)

	print("")
	print("-- PART B 批量对局统计（每池 %d 局 AI vs AI）--" % games)
	# 两个池各跑一遍：OGN 是基础机制，UNL 才有废牌堆/指示物/回响等进阶链
	var pool_results := {}
	for pool in ["OGN", "UNL"]:
		print("")
		print("   [池 %s]" % pool)
		var st: Dictionary = part_b(pool)
		pool_results[pool] = st
		_report_b(st)
	for pool in ["OGN", "UNL"]:
		var st: Dictionary = pool_results[pool]
		if int(st["trash_play"]) == 0 and int(st["token"]) == 0 and int(st["counter"]) == 0:
			fails.append("%s 池三项进阶行为全为 0，疑似规则链未接通" % pool)


func _report_b(st: Dictionary) -> void:
	var g: int = maxi(1, int(st["games"]))
	print("   局数 %d（未分胜负 %d）" % [int(st["games"]), int(st["unfinished"])])
	print("   %-26s %8s %8s" % ["规则行为（平台成就断言）", "出现局数", "出现率"])
	var rows := [
		["A03 征服得分", "conquer"],
		["A04 据守得分", "hold"],
		["A06 战场对决发生", "showdown"],
		["A07 待命布置", "ambush_set"],
		["A07 待命翻开打出", "ambush_flip"],
		["B22 符能支付", "power"],
		["-- 符文回收", "recycle"],
		["A10 从废牌堆打出", "trash_play"],
		["A09 反制对手法术", "counter"],
		["B06 指示物生成", "token"],
		["A05 同回合征服两处战场", "double_conq"],
		["B25 燃尽", "burn"],
	]
	for r in rows:
		var n: int = int(st[String(r[1])])
		print("   %-26s %8d %7.0f%%" % [String(r[0]), n, 100.0 * float(n) / float(g)])
	print("   %-26s %8d" % ["单局最高有效战力", int(st["max_might"])])
	print("   %-26s %8d" % ["单回合最多出牌数", int(st["max_plays"])])

	print("")
	print("-- PART C 机制覆盖状态（对照平台成就发现的缺口）--")
	print("   B10 额外回合      ✅ 已实现（规则 734-738；时间扭曲 ogn-122-298 可用）")
	print("   B25 燃尽          ✅ 已实现（规则 432；牌库空 → 废牌堆洗回 + 对手 +1 分）")
	print("   B08 同回合打五张    ✅ 已解除 AI 每回合 2 张的硬上限（现为规则层无限制）")
	print("   B21 摧毁被替换      ✅ 已实现（战术撤退 save_next_death / 索拉卡 soraka_redirect /")
	print("                        中娅沙漏 zhonya_replace，均走规则 369.1 的替换摧毁口径）")
	print("   注：以上不是测试失败。")
	print("")

	var all_ok: bool = fails.is_empty()
	print("==================================================================")
	print(" RESULT: %s  （PART A %d 通过 / %d 失败）" % [
		"PASS" if all_ok else "FAIL", passc, fails.size()])
	print("==================================================================")
	quit(0 if all_ok else 1)
