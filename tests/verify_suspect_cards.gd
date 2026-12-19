extends "res://tests/EffectTestBase.gd"
## 用户反馈「AI 觉得不行」的卡：运行时验证效果是否真的按卡面结算。
##   A. sfd-080 风箱炎息：同一位置最多 3 名单位各 1 点伤害
##   B. ogn-207 荣耀召唤：[S]+3（当前效果表写的是 +1）
##   C. ogn-236 卡尔萨斯：[绝念] 额外触发一次
##   D. ven-066 时空裂隙：放逐后由拥有者无视费用打回同一位置
##   E. ogn-234 龙骑兵：打出时摧毁一名敌方单位
##   F. ogn-216 侦察飞鹰：[绝念] 召出 1 枚休眠符文
##   G. ogn-242 海兽钓钩：效果表与卡面不符（静态检查）
##
## godot --headless --path . --script res://tests/verify_suspect_cards.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")



func flush_chain(s: Variant) -> void:
	for _i in range(8):
		if not s.pending_counter.is_empty():
			s._ai_cycle_decide(int(s.pending_counter.get("actor", s.side)))
			continue
		s._flush_deferred_triggers()
		if s.spell_chain.is_empty():
			break
		s._resolve_all_chain_now()


func mk() -> Variant:
	var bundle: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	var s: Variant = SIM.new(bundle, 20261120, {"mode": "AI", "format": "wild"})
	s.ui_reactions = false
	s.new_game(true)
	s.finish_mulligan()
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.pending_target = {}
	s.pending_counter = {}
	s.spell_chain.clear()
	return s


func unit(s: Variant, side: int, cid: String, col: int, row: int) -> Dictionary:
	var u: Dictionary = {
		"uid": s.uid_seq, "cid": cid, "side": side, "col": col, "row": row,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": s.cards[cid], "empowered": 0,
	}
	s.uid_seq += 1
	s.units.append(u)
	return u


func runes(s: Variant, n: int) -> void:
	var rf: Array = s.ps[0]["rune_field"]
	rf.clear()
	for i in range(n):
		rf.append({"domain": "body", "exhausted": false})
	s.sync_rune_counters(0)


func resolve_all(s: Variant) -> void:
	for _i in range(8):
		if s.pending_target.is_empty():
			break
		s.auto_resolve_target(int(s.pending_target.get("side", 0)))


func _case_firebox() -> void:
	print("=== A. 风箱炎息 sfd-080：3 名单位各 1 伤 ===")
	var s: Variant = mk()
	var a := unit(s, 1, "ogn-045-298", 0, 3)
	var b := unit(s, 1, "ogn-045-298", 1, 3)
	var c := unit(s, 1, "ogn-045-298", 2, 3)
	s._apply_spell(0, "sfd-080-221")
	resolve_all(s)
	var dmg := int(a.get("damage", 0)) + int(b.get("damage", 0)) + int(c.get("damage", 0))
	check(dmg == 3, "三名单位合计伤害应为 3（实际 %d：%d/%d/%d）" % [
		dmg, int(a.get("damage", 0)), int(b.get("damage", 0)), int(c.get("damage", 0))])


func _case_glorious() -> void:
	print("=== B. 荣耀召唤 ogn-207：目标 [S]+3 ===")
	var s: Variant = mk()
	var u := unit(s, 0, "ogn-045-298", 1, 3)
	s._apply_spell(0, "ogn-207-298")
	resolve_all(s)
	check(int(u.get("buff_s", 0)) == 3, "目标应获得 [S]+3（实际 +%d）" % int(u.get("buff_s", 0)))
	# B2. 可选费用：消耗一个增益 → 无视费用（0 符文也能打）
	var s2: Variant = mk()
	s2.ui_reactions = false
	s2.phase = "MAIN"
	s2.side = 0
	s2.pending_counter = {}
	var rf2: Array = s2.ps[0]["rune_field"]
	rf2.clear()
	s2.sync_rune_counters(0)
	var h2: Array = s2.ps[0]["hand"]
	h2.clear()
	h2.append("ogn-207-298")
	var u2 := unit(s2, 0, "ogn-012-298", 1, 3)
	u2["gain"] = 1
	check(s2.can_play_for(0, "ogn-207-298"), "0 符文但有增益 → 应可打出（无视费用）")
	var ok2 := bool(s2.play_card(0, 0))
	check(ok2, "打出荣耀召唤应成功")
	check(int(u2.get("gain", -1)) == 0, "应消耗 1 个增益（剩余 %d）" % int(u2.get("gain", -1)))
	check(s2.ready_runes(0) == 0, "不应支付符文（剩余 %d）" % s2.ready_runes(0))
	resolve_all(s2)
	check(int(u2.get("buff_s", 0)) == 3, "目标应获得 [S]+3（实际 +%d）" % int(u2.get("buff_s", 0)))
	# B3. 玩家交互：浮层选「支付」→ 真扣增益、真免费用（回归：曾先扣增益再重进
	# play_card 校验，增益已空 → 被「法力不足」拦下，增益白吃、牌没打出去）
	var s3: Variant = mk()
	s3.ui_reactions = true
	(s3.ps[0]["rune_field"] as Array).clear()
	s3.sync_rune_counters(0)
	(s3.ps[0]["hand"] as Array).clear()
	(s3.ps[0]["hand"] as Array).append("ogn-207-298")
	var u3 := unit(s3, 0, "ogn-012-298", 1, 3)
	u3["gain"] = 1
	check(bool(s3.play_card(0, 0)), "B3 0 符文 + 有增益 → 应弹出额外费用选择")
	check(not s3.pending_extra_cost.is_empty(), "B3 应挂起额外费用浮层")
	check(s3.resolve_extra_cost(0, true), "B3 选「支付」后应真正打出（不再被法力不足拦下）")
	check(int(u3.get("gain", -1)) == 0, "B3 应消耗 1 个增益（剩余 %d）" % int(u3.get("gain", -1)))
	check(s3.ready_runes(0) == 0, "B3 不应支付符文（剩余 %d）" % s3.ready_runes(0))
	resolve_all(s3)
	check(int(u3.get("buff_s", 0)) == 3, "B3 目标应获得 [S]+3（实际 +%d）" % int(u3.get("buff_s", 0)))
	# B4. 玩家选「不支付」+ 0 法力 → 牌留在手里、增益不消耗
	var s4: Variant = mk()
	s4.ui_reactions = true
	(s4.ps[0]["rune_field"] as Array).clear()
	s4.sync_rune_counters(0)
	(s4.ps[0]["hand"] as Array).clear()
	(s4.ps[0]["hand"] as Array).append("ogn-207-298")
	var u4 := unit(s4, 0, "ogn-012-298", 1, 3)
	u4["gain"] = 1
	bool(s4.play_card(0, 0))
	check(not s4.pending_extra_cost.is_empty(), "B4 应挂起额外费用浮层")
	check(not s4.resolve_extra_cost(0, false), "B4 不支付 + 0 法力 → 打出应失败")
	check((s4.ps[0]["hand"] as Array).has("ogn-207-298"), "B4 牌应留在手里")
	check(int(u4.get("gain", -1)) == 1, "B4 增益不应被消耗（剩余 %d）" % int(u4.get("gain", -1)))
	# B5. 有法力也选「支付」→ 一分符文都不该横置（回归：spend_runes 曾按卡面
	# 重算法术费用，把「无视费用」覆盖回 3 费）
	var s5: Variant = mk()
	s5.ui_reactions = true
	(s5.ps[0]["rune_field"] as Array).clear()
	for _i in range(4):
		(s5.ps[0]["rune_field"] as Array).append({"domain": "order", "exhausted": false})
	s5.sync_rune_counters(0)
	(s5.ps[0]["hand"] as Array).clear()
	(s5.ps[0]["hand"] as Array).append("ogn-207-298")
	var u5 := unit(s5, 0, "ogn-012-298", 1, 3)
	u5["gain"] = 1
	bool(s5.play_card(0, 0))
	check(not s5.pending_extra_cost.is_empty(), "B5 应挂起额外费用浮层")
	var e5: int = s5.ready_runes(0)
	check(s5.resolve_extra_cost(0, true), "B5 选支付应打出")
	check(s5.ready_runes(0) == e5, "B5 有法力时选支付也不应横置符文（%d → %d）" % [
		e5, s5.ready_runes(0)])
	check(int(u5.get("gain", -1)) == 0, "B5 应消耗 1 个增益（剩余 %d）" % int(u5.get("gain", -1)))
	# B6/B7. [反应] 响应窗（cycle_react）：同样要弹选择、真扣增益、真免费用
	# （回归：响应窗曾完全不问，照扣 3 费、增益不动；0 符文的极端情况还会白嫖）
	var r6 := _react_sim(0)
	var sr6: Variant = r6["sim"]
	var ur6: Dictionary = r6["unit"]
	check(bool(sr6.cycle_react(0, 0)), "B6 响应请求应被受理并挂起额外费用")
	check(String(sr6.pending_extra_cost.get("via", "")) == "react", "B6 浮层应走响应路径")
	check(sr6.resolve_extra_cost(0, true), "B6 选「支付」应继续响应")
	_react_finish(sr6)
	check(int(ur6.get("gain", -1)) == 0, "B6 应消耗 1 个增益（剩余 %d）" % int(ur6.get("gain", -1)))
	check(sr6.ready_runes(0) == 0, "B6 0 符文下不应付法力")
	check(int(ur6.get("buff_s", 0)) == 3, "B6 目标应 +3[S]（实际 +%d）" % int(ur6.get("buff_s", 0)))
	var r7 := _react_sim(0)
	var sr7: Variant = r7["sim"]
	var ur7: Dictionary = r7["unit"]
	check(bool(sr7.cycle_react(0, 0)), "B7 响应请求应被受理")
	check(not sr7.resolve_extra_cost(0, false), "B7 不支付 + 0 法力 → 响应应取消")
	check((sr7.ps[0]["hand"] as Array).has("ogn-207-298"), "B7 牌应留在手里")
	check(int(ur7.get("gain", -1)) == 1, "B7 增益不应被消耗")
	check(sr7.spell_chain.size() == 1, "B7 不应把自己加入结算链")


## 构造一个「对手法术在链上、玩家持 closed 响应窗」的局面（荣耀召唤在手里）。
func _react_sim(runes: int) -> Dictionary:
	var s: Variant = mk()
	s.ui_reactions = true
	(s.ps[0]["rune_field"] as Array).clear()
	for _i in range(runes):
		(s.ps[0]["rune_field"] as Array).append({"domain": "order", "exhausted": false})
	s.sync_rune_counters(0)
	(s.ps[0]["hand"] as Array).clear()
	(s.ps[0]["hand"] as Array).append("ogn-207-298")
	var u := unit(s, 0, "ogn-012-298", 1, 3)
	u["gain"] = 1
	var foe := "ogn-104-298"
	for cv in s.cards.keys():
		if s._is_spell_card(s.cards[cv]) and String(cv) != "ogn-207-298":
			foe = String(cv)
			break
	s.spell_chain = [{"side": 1, "cid": foe, "timing": "normal", "target_uid": -1,
		"target_gear_uid": -1, "prechain_kind": "", "prechain_extra": {}, "seq": 0,
		"confirmed": true, "resolving": false, "via": "play_spell", "echo": false,
		"paid_energy": 0, "trashed": true, "energy": 0, "power": 0, "counter": false,
		"counter_target_seq": -1}]
	s.pending_counter = {"phase": "closed", "actor": 0, "opts": [],
		"caster": 1, "cid": foe, "energy": 0, "power": 0}
	s.duel_active = true
	s.priority_side = 0
	return {"sim": s, "unit": u}


## 选完预选目标，让响应真正入链并结算。
func _react_finish(s: Variant) -> void:
	for _i in range(6):
		if s.pending_target.is_empty():
			break
		s.auto_resolve_target(0)


func _case_karthus(with_karthus: bool) -> int:
	var s: Variant = mk()
	if with_karthus:
		unit(s, 0, "ogn-236-298", 0, 3)
	var victim := unit(s, 0, "sfd-155-221", 1, 3)
	var coins0 := 0
	for g in (s.gear[0] as Array):
		if String((g as Dictionary).get("cid", "")) == "coin_token":
			coins0 += 1
	s.kill_unit(victim)
	var coins1 := 0
	for g in (s.gear[0] as Array):
		if String((g as Dictionary).get("cid", "")) == "coin_token":
			coins1 += 1
	return coins1 - coins0


func _case_deathknell() -> void:
	print("=== C. 卡尔萨斯 ogn-236：[绝念] 额外触发 ===")
	var once := _case_karthus(false)
	var twice := _case_karthus(true)
	check(once == 1, "无卡尔萨斯：诚实掮客 [绝念] 应出 1 个金币（实际 %d）" % once)
	check(twice == 2, "有卡尔萨斯：应额外触发一次 → 2 个金币（实际 %d）" % twice)


func _case_rift() -> void:
	print("=== D. 时空裂隙 ven-066：放逐后打回同一位置 ===")
	var s: Variant = mk()
	var u := unit(s, 1, "ogn-045-298", 1, 3)
	var uid0 := int(u["uid"])
	s._apply_spell(0, "ven-066-166")
	resolve_all(s)
	var back: Dictionary = {}
	for x in s.units:
		if String(x["cid"]) == "ogn-045-298" and int(x["side"]) == 1:
			back = x
			break
	check(not back.is_empty(), "单位应被拥有者重新打出（不是消失）")
	check(not back.is_empty() and int(back["col"]) == 1 and int(back["row"]) == 3,
		"应回到同一位置（实际 %s）" % str([int(back.get("col", -9)), int(back.get("row", -9))]))
	check((s.banished[1] as Array).is_empty(), "放逐区不应残留该单位")


func _case_dragoon() -> void:
	print("=== E. 龙骑兵 ogn-234：打出时摧毁一名敌方单位 ===")
	var s: Variant = mk()
	var foe := unit(s, 1, "ogn-012-298", 1, 3)
	var before := (s.units as Array).size()
	s.apply_on_play(0, s.cards["ogn-234-298"], -1)
	resolve_all(s)
	var after := (s.units as Array).size()
	check(after == before - 1, "应摧毁 1 名敌方单位（%d → %d）" % [before, after])


func _case_eagle() -> void:
	print("=== F. 侦察飞鹰 ogn-216：[绝念] 召 1 枚休眠符文 ===")
	var s: Variant = mk()
	var u := unit(s, 0, "ogn-216-298", 1, 3)
	var runes0 := (s.ps[0]["rune_field"] as Array).size()
	s.kill_unit(u)
	var runes1 := (s.ps[0]["rune_field"] as Array).size()
	check(runes1 == runes0 + 1, "符文区应 +1（%d → %d）" % [runes0, runes1])


func _case_harpoon_static() -> void:
	print("=== G. 海兽钓钩 ogn-242：效果表 vs 卡面 ===")
	var s: Variant = mk()
	var gt: Dictionary = (s.eff_of("ogn-242-298").get("gear_t", {}) as Dictionary)
	var op := String(gt.get("op", ""))
	check(op == "harpoon",
		"效果表应实现 harpoon（摧毁友方→翻顶5→放逐/打出单位）（实际 op=%s）" % op)


func _case_harpoon() -> void:
	print("=== H. 海兽钓钩 ogn-242：摧毁友方 → 翻顶 5 → 免费打出 ===")
	var s: Variant = mk()
	runes(s, 6)
	var real := unit(s, 0, "ogn-012-298", 1, 3)   # 真实单位，不应被献祭
	var mirror: Dictionary = {
		"uid": s.uid_seq, "cid": "", "side": 0, "col": 2, "row": 3,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "empowered": 0,
		"card": {"might": 0, "energy": 0, "move": 1, "types": ["Unit"], "name": "映像"},
		"is_token": true, "token": true, "legend_mirror": true, "fleeting": true,
	}
	s.uid_seq += 1
	s.units.append(mirror)
	var g: Dictionary = {"uid": s.uid_seq, "cid": "ogn-242-298", "side": 0,
		"exhausted": false, "host_uid": -1, "empowered": 0,
		"card": s.cards["ogn-242-298"]}
	s.uid_seq += 1
	(s.gear[0] as Array).append(g)
	var deck: Array = s.ps[0]["deck"]
	deck.clear()
	for i in range(8):
		deck.append("ogn-009-298")   # 法术，不可被海兽钓钩打出
	deck.append("ogn-216-298")      # 牌堆顶（从末尾抽）：1[S] 单位
	var ok := bool(s.activate_gear(int(g["uid"]), 0))
	check(ok, "[T] 应能启动")
	var played := false
	for u in s.units:
		if int(u["side"]) == 0 and String(u["cid"]) == "ogn-216-298":
			played = true
	check(played, "应从翻顶 5 张中免费打出一名 1[S] 单位")
	check(not s.units.has(mirror), "应优先献祭「映像」")
	check(s.units.has(real), "真实友方单位应保留")


func _case_kaisa_legend() -> void:
	print("=== I. 卡莎传奇 [T]：生成限法术符能 ===")
	var s: Variant = mk()
	s.ui_reactions = false
	s.phase = "MAIN"
	s.side = 0
	s.legend["name"] = "虚空之女"
	s.legend_name_side[0] = "虚空之女"
	s.legend_t_used[0] = false
	s.legend_ready[0] = true
	(s.ps[0]["rune_field"] as Array).clear()
	s.sync_rune_counters(0)
	var h: Array = s.ps[0]["hand"]
	h.clear()
	h.append("sfd-122-221")   # 0 费 + 1 符能
	# 2026-12-04 起，未发动的传奇 [T] 已按「潜力」计入 can_play_for
	#（支付时自动发动）——0 符文也能付得动。这里只验证发动前没有实际符能。
	check(int(s.spell_power[0]) == 0, "前置：发动前没有限法术符能")
	var ok := bool(s.activate_legend(0))
	check(ok, "传奇 [T] 应能发动")
	check(int(s.spell_power[0]) == 1, "应获得 1 点限法术符能（实际 %d）" % int(s.spell_power[0]))
	check(s.ready_runes(0) == 0, "不应额外召出普通符文（场上 %d）" % s.ready_runes(0))
	check(s.can_play_for(0, "sfd-122-221"), "限法术符能应让该法术可打出")
	var played := bool(s.play_card(0, 0))
	check(played, "法术应打出成功")
	check(int(s.spell_power[0]) == 0, "符能应被消耗（剩余 %d）" % int(s.spell_power[0]))
	# I1b. 回合结束清空
	s.spell_power[0] = 1
	s.side = 0
	s.winner = -1
	s.phase = "MAIN"
	s.end_turn()
	check(int(s.spell_power[0]) == 0, "回合结束应清空限法术符能（实际 %d）" % int(s.spell_power[0]))

	# I2. [反应]：对手回合也能发动
	var s3: Variant = mk()
	s3.ui_reactions = false
	s3.phase = "MAIN"
	s3.side = 1
	s3.legend["name"] = "虚空之女"
	s3.legend_name_side[0] = "虚空之女"
	s3.legend_t_used[0] = false
	s3.legend_ready[0] = true
	var ok3 := bool(s3.activate_legend(0))
	check(ok3, "[反应]：对手回合也应能发动")
	check(int(s3.spell_power[0]) == 1, "对手回合发动后也应获得 1 点限法术符能")


func _case_ai_uses_legend_t() -> void:
	print("=== J. AI 会主动使用卡莎 [T] ===")
	var s: Variant = mk()
	s.ui_reactions = false
	s.phase = "MAIN"
	s.side = 0
	s.legend["name"] = "虚空之女"
	s.legend_name_side[0] = "虚空之女"
	s.legend_t_used[0] = false
	s.legend_ready[0] = true
	(s.ps[0]["rune_field"] as Array).clear()
	s.sync_rune_counters(0)
	var h: Array = s.ps[0]["hand"]
	h.clear()
	h.append("sfd-122-221")
	var a: Dictionary = s.plan_action(0)
	check(String(a.get("type", "")) == "legend_t",
		"无可行动作时应选择发动传奇 [T]（实际 %s）" % String(a.get("type", "")))
	var kind := String(s.apply_action(a))
	check(kind == "legend", "apply_action 应执行传奇 [T]（实际 %s）" % kind)
	check(int(s.spell_power[0]) == 1, "AI 发动后应获得 1 点限法术符能")

	# J2. 只有 [迅捷]/[反应] 法术时，不提前发动 [T]（留给对手回合）
	var s2: Variant = mk()
	s2.ui_reactions = false
	s2.phase = "MAIN"
	s2.side = 0
	s2.legend["name"] = "虚空之女"
	s2.legend_name_side[0] = "虚空之女"
	s2.legend_t_used[0] = false
	s2.legend_ready[0] = true
	var h2: Array = s2.ps[0]["hand"]
	h2.clear()
	h2.append("sfd-080-221")   # [迅捷] + 1 符能
	var a2: Dictionary = s2._plan_action_heuristic(0)
	check(String(a2.get("type", "")) != "legend_t", "只剩迅捷法术时不应提前发动 [T]（实际 %s）" % String(a2.get("type", "")))
	s2._ai_legend_before_reaction(0, 0)
	check(int(s2.spell_power[0]) == 1, "对手回合支付反应法术前应发动 [T] 拿到符能")


func _case_combo() -> void:
	print("=== K. 风箱 + 千尾：两种顺序都能致死 ===")
	var s1: Variant = mk()
	var u1 := unit(s1, 1, "ogn-012-298", 1, 3)   # 4/4
	s1._rad_hit(u1, 1, "sfd-080-221")
	s1.apply_on_play(0, s1.cards["ogn-116-298"], -1)
	check(s1.unit_by_id(int(u1["uid"])).is_empty(), "先风箱后千尾：应立即摧毁")
	var s2: Variant = mk()
	var u2 := unit(s2, 1, "ogn-012-298", 1, 3)
	s2.apply_on_play(0, s2.cards["ogn-116-298"], -1)
	s2._rad_hit(u2, 1, "sfd-080-221")
	check(s2.unit_by_id(int(u2["uid"])).is_empty(), "先千尾后风箱：应立即摧毁")
	var s3: Variant = mk()
	var u3 := unit(s3, 1, "ogn-012-298", 1, 3)
	s3._rad_hit(u3, 1, "sfd-080-221")
	check(not s3.unit_by_id(int(u3["uid"])).is_empty(), "仅 1 伤：4[S] 单位应存活")


func _case_ai_damage_aware() -> void:
	print("=== L. AI 会用伤害标记补刀 ===")
	var s: Variant = mk()
	s.ui_reactions = false
	s.phase = "MAIN"
	s.side = 0
	s.custom_player_deck = ["ogn-045-298"]
	s.domain_identity = ["order", "chaos", "body", "calm", "mind"]
	var rf: Array = s.ps[0]["rune_field"]
	rf.clear()
	for _ri in range(3):
		rf.append({"domain": "mind", "exhausted": false})
	s.sync_rune_counters(0)
	var h: Array = s.ps[0]["hand"]
	h.clear()
	h.append("sfd-080-221")
	var foe := unit(s, 1, "ogn-012-298", 1, 3)   # 4/4，已有 3 伤
	foe["damage"] = 3
	var a: Dictionary = s._ai_spell_action(0, 0)
	check(not a.is_empty(), "应认为风箱可以补刀")
	if not a.is_empty():
		check(int(a.get("uid", -1)) == int(foe["uid"]), "目标应为已受伤的 4[S] 单位")


func _case_harpoon_copied_mirror() -> void:
	print("=== H2. 海兽钓钩：映像复制后按复制对象战力 +1 计算 ===")
	var s: Variant = mk()
	runes(s, 8)
	var real := unit(s, 0, "ogn-012-298", 1, 3)
	var mirror: Dictionary = {
		"uid": s.uid_seq, "cid": "", "side": 0, "col": 2, "row": 3,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "empowered": 0,
		"card": {"might": 8, "energy": 0, "move": 1, "types": ["Unit"], "name": "苍穹腾蛟"},
		"is_token": true, "token": true, "legend_mirror": true, "fleeting": true,
		"copied_from": "rad-060-167",
	}
	s.uid_seq += 1
	s.units.append(mirror)
	var g: Dictionary = {"uid": s.uid_seq, "cid": "ogn-242-298", "side": 0,
		"exhausted": false, "host_uid": -1, "empowered": 0,
		"card": s.cards["ogn-242-298"]}
	s.uid_seq += 1
	(s.gear[0] as Array).append(g)
	var deck: Array = s.ps[0]["deck"]
	deck.clear()
	for i in range(8):
		deck.append("ogn-009-298")
	deck.append("rad-060-167")   # 8[S] 单位，映像 8[S] → 可钓 ≤9
	check(s._ai_harpoon_worth(0), "AI 应认为 8[S] 映像 + 顶 5 的 8[S] 单位值得发动")
	var ok := bool(s.activate_gear(int(g["uid"]), 0))
	check(ok, "[T] 应能启动")
	check(not s.units.has(mirror), "应优先献祭复制后的映像")
	check(s.units.has(real), "真实友方单位应保留")
	var played := false
	for u in s.units:
		if int(u["side"]) == 0 and String(u["cid"]) == "rad-060-167":
			played = true
	check(played, "应按「复制对象 8[S]+1」钓出 8[S] 单位")


func _case_reksai_legend() -> void:
	print("=== M. 挖机传奇：展示顶 2 → 放逐并打出 → 其余回收 ===")
	var s: Variant = mk()
	s.ui_reactions = false
	s.phase = "MAIN"
	s.side = 0
	s.legend["name"] = "虚空遁地兽"
	s.legend_name_side[0] = "虚空遁地兽"
	s.legend_ready[0] = true
	runes(s, 8)
	var deck: Array = s.ps[0]["deck"]
	deck.clear()
	deck.append("ogn-009-298")   # 第 2 张展示（法术，1 费）
	deck.append("ogn-012-298")   # 第 1 张展示（4/4 单位）
	var queued := bool(s.legend_trigger("conquer", 0, {}))
	check(queued, "征服触发应生效")
	# 无交互：自动选估值最高的一张（4/4 单位）
	var played := false
	for u in s.units:
		if String(u["cid"]) == "ogn-012-298" and int(u["side"]) == 0:
			played = true
	check(played, "应放逐并打出展示的 4/4 单位")
	check((s.ps[0]["deck"] as Array).has("ogn-009-298"), "另一张应回收到牌堆")
	check(not bool(s.legend_ready[0]), "打出后传奇应休眠")

	# 交互模式：展示后选「不打出」→ 两张回收、传奇保持活跃
	var s2: Variant = mk()
	s2.ui_reactions = true
	s2.phase = "MAIN"
	s2.side = 0
	s2.legend["name"] = "虚空遁地兽"
	s2.legend_name_side[0] = "虚空遁地兽"
	s2.legend_ready[0] = true
	runes(s2, 8)
	var d2: Array = s2.ps[0]["deck"]
	d2.clear()
	d2.append("ogn-009-298")
	d2.append("ogn-012-298")
	s2.legend_trigger("conquer", 0, {})
	for _ri in range(8):
		if not s2.pending_counter.is_empty():
			s2._ai_cycle_decide(int(s2.pending_counter.get("actor", s2.side)))
			continue
		s2._flush_deferred_triggers()
		if s2.spell_chain.is_empty():
			break
		s2._resolve_all_chain_now()
	check(String(s2.pending_target.get("kind", "")) == "choice",
		"交互模式应先询问「是否使用传奇技能」（实际 %s）" % String(s2.pending_target.get("kind", "")))
	s2.resolve_target_index(0, 0)   # 使用传奇技能
	check(String(s2.pending_target.get("kind", "")) == "peek2",
		"确认使用后应挂起「展示顶 2 张」选择")
	var nopt := (s2.pending_target.get("options", []) as Array).size()
	s2.resolve_target_index(0, nopt - 1)   # 不打出
	check(not bool(s2.legend_ready[0]), "发动技能后传奇应休眠（即使选择不打出）")
	check((s2.ps[0]["deck"] as Array).has("ogn-012-298") and (s2.ps[0]["deck"] as Array).has("ogn-009-298"),
		"放弃时两张牌都应回收")


func _case_steal_spell() -> void:
	print("=== N. 倒转神通：获得法术控制权并重指目标 ===")
	var s: Variant = mk()
	s.ui_reactions = false
	s.phase = "MAIN"
	s.side = 0
	var ally := unit(s, 0, "ogn-012-298", 1, 3)   # 原目标（弱）
	var foe := unit(s, 1, "ogn-012-298", 4, 3)    # 新目标（在战场 B）
	var orig: Dictionary = {"side": 1, "cid": "ogn-009-298", "via": "play_spell",
		"seq": 0, "target_uid": int(ally["uid"]), "timing": "quick",
		"confirmed": true, "resolving": false, "counter": false,
		"counter_target_seq": -1, "energy": 1, "power": 0, "trashed": true}
	s.spell_chain.append(orig)
	var counter: Dictionary = {"side": 0, "cid": "ogn-080-298", "via": "play_spell",
		"seq": 1, "counter_target_seq": 0, "counter": true,
		"confirmed": true, "resolving": false, "timing": "reaction"}
	s.spell_chain.append(counter)
	s._resolve_counter_item(counter)
	var item: Dictionary = s.spell_chain[0]
	check(int(item.get("side", -1)) == 0, "原法术控制权应转给施放倒转神通的一方")
	check(int(item.get("target_uid", -1)) == int(foe["uid"]),
		"应重新指定为敌方（新控制者的敌方）目标（实际 %d）" % int(item.get("target_uid", -1)))
	check((s.spell_chain as Array).size() == 2, "法术应仍在链上（不是无效化）")


func _case_akali_move() -> void:
	print("=== O. 阿卡丽：移动时选择起点/终点单位造成伤害 ===")
	var s: Variant = mk()
	s.ui_reactions = false
	s.phase = "MAIN"
	s.side = 0
	var akali := unit(s, 0, "ven-021-166", 5, 5)   # 基地
	var foe := unit(s, 1, "ogn-012-298", 1, 3)     # 战场 A
	var ok := bool(s.move_unit_loc(int(akali["uid"]), "bf0"))
	check(ok, "阿卡丽应能移动到战场 A")
	# 移动到有敌方的战场会按 323.8 立刻开战，伤害字段会被战斗清理/击杀覆盖；
	# 用战报确认「移动触发对敌方造成 1 点伤害」确实结算过。
	var ak_log := ""
	for lg in (s.lines as Array):
		ak_log += String((lg as Dictionary).get("m", "")) + "\n"
	check(ak_log.find("移动 → 对") >= 0 and ak_log.find("造成 1 点伤害") >= 0,
		"AI 应在移动触发中对敌方单位造成 1 点伤害")

	# 交互模式：挂起选择
	var s2: Variant = mk()
	s2.ui_reactions = true
	s2.phase = "MAIN"
	s2.side = 0
	var ak2 := unit(s2, 0, "ven-021-166", 5, 5)
	var foe2 := unit(s2, 1, "ogn-012-298", 1, 3)
	s2.move_unit_loc(int(ak2["uid"]), "bf0")
	check(String(s2.pending_target.get("kind", "")) == "move_damage_any", "交互模式应挂起选择目标")
	var idx := (s2.pending_target.get("options", []) as Array).find(int(foe2["uid"]))
	check(idx >= 0, "候选里应包含敌方单位")
	if idx >= 0:
		s2.resolve_target_index(0, idx)
	check(int(foe2.get("damage", 0)) == 1, "选定后应造成 1 点伤害")


func _case_ivern_grass() -> void:
	print("=== P. 翠神：战场替换为草丛 → 相关单位 +1[S] → 得分后换回 ===")
	var s: Variant = mk()
	s.ui_reactions = false
	s.phase = "MAIN"
	s.side = 0
	s.legend["name"] = "翠神"
	s.legend_name_side[0] = "翠神"
	s.legend_ready[0] = true
	var bird := unit(s, 0, "ven-044-166", 1, 3)   # Bird，7[S]
	var before := int(s._eff_might(bird))
	var ok := bool(s.legend_trigger("conquer", 0, {"bf": 0}))
	check(ok, "翠神征服触发应生效")
	check(bool(s.bf_grass[0]), "战场 0 应变为草丛")
	check(s.bf_label(0) == "草丛", "战场名应显示草丛（实际 %s）" % s.bf_label(0))
	check(int(s._eff_might(bird)) == before + 1, "Bird 单位应 +1[S]（%d → %d）" % [before, int(s._eff_might(bird))])
	s.try_score(0, 0, "hold")
	check(not bool(s.bf_grass[0]), "得分后草丛应换回原战场")
	check(int(s._eff_might(bird)) == before, "换回后应恢复原战力")


func _case_human_overlays() -> void:
	print("=== Q. 人类 UI 浮层：芭茹队长 / 霜衣幼崽 / 坠落猫咪 ===")
	# 芭茹队长：获得增益
	var s1: Variant = mk()
	s1.ui_reactions = true
	s1.phase = "MAIN"
	s1.side = 0
	var dog := unit(s1, 0, "sfd-091-221", 1, 3)
	s1.apply_on_play(0, s1.cards["sfd-091-221"], int(dog["uid"]))
	flush_chain(s1)
	check(String(s1.pending_target.get("kind", "")) == "flow_pick", "芭茹队长应挂起流程选择浮层")
	var opts1: Array = s1.pending_target.get("options", [])
	check(opts1.size() >= 2, "浮层应列出至少两个选项")
	var gi := 0   # 流程第一个选项 = 获得增益
	s1.resolve_target_index(0, gi)
	check(int(dog.get("gain", 0)) == 1, "选择后应获得 1 个增益")

	# 霜衣幼崽：支付 [1] 选择目标
	var s2: Variant = mk()
	s2.ui_reactions = true
	s2.phase = "MAIN"
	s2.side = 0
	var rf: Array = s2.ps[0]["rune_field"]
	rf.clear()
	for _r in range(2):
		rf.append({"domain": "body", "exhausted": false})
	s2.sync_rune_counters(0)
	var pup := unit(s2, 0, "sfd-067-221", 1, 3)
	var foe := unit(s2, 1, "ogn-012-298", 4, 3)
	s2.apply_on_play(0, s2.cards["sfd-067-221"], int(pup["uid"]))
	flush_chain(s2)
	check(String(s2.pending_target.get("kind", "")) == "flow_pick", "霜衣幼崽应挂起流程选择浮层")
	var acts2: Array = s2.pending_target.get("option_actions", [])
	var pd_idx := 0
	check(acts2.size() > 0, "浮层应有可支付的目标选项")
	s2.resolve_target_index(0, pd_idx)
	check(int(foe.get("buff_s", 0)) <= -2, "目标应获得 -2[S]（实际 %d）" % int(foe.get("buff_s", 0)))
	check(s2.ready_runes(0) == 1, "应支付 1 枚符文（剩余 %d）" % s2.ready_runes(0))

	# 坠落猫咪：宣告法术名
	var s3: Variant = mk()
	s3.ui_reactions = true
	s3.phase = "MAIN"
	s3.side = 0
	var cat := unit(s3, 0, "ven-132-166", 1, 3)
	s3.apply_on_play(0, s3.cards["ven-132-166"], int(cat["uid"]))
	flush_chain(s3)
	check(String(s3.pending_target.get("kind", "")) == "flow_pick", "坠落猫咪应挂起流程宣告浮层")
	var actsb: Array = s3.pending_target.get("option_actions", [])
	check(not actsb.is_empty(), "浮层应有可宣告的法术选项")
	if not actsb.is_empty():
		s3.resolve_target_index(0, 0)
	check(String(s3.spell_ban_name[1]) != "", "宣告后应记录禁用法术名")


func _case_permutation() -> void:
	print("=== R. 同方多触发：人类选择结算顺序 ===")
	var s: Variant = mk()
	s.ui_reactions = true
	s.phase = "MAIN"
	s.side = 0
	s.mode = "AI"
	var items: Array = [
		{"owner": 0, "cid": "ogn-012-298", "kind": "legend_ops", "payload": {"ops": []}},
		{"owner": 0, "cid": "ogn-009-298", "kind": "legend_ops", "payload": {"ops": []}},
	]
	s._place_trigger_items(items)
	check(String(s.pending_target.get("kind", "")) == "permutation",
		"应挂起「选择技能执行顺序」浮层")
	var opts: Array = s.pending_target.get("options", [])
	check(opts.size() == 2, "浮层应列出 2 个触发（实际 %d）" % opts.size())
	# 选第二个先结算
	s.resolve_target_index(0, 1)
	check((s.spell_chain as Array).size() == 2, "排序后两个触发应入链")
	var top: Dictionary = s.spell_chain.back()
	check(String(top.get("cid", "")) == "ogn-009-298",
		"先选的触发应最先结算（链尾，实际 %s）" % String(top.get("cid", "")))


func run() -> void:
	_case_firebox()
	_case_glorious()
	_case_deathknell()
	_case_rift()
	_case_dragoon()
	_case_eagle()
	_case_harpoon_static()
	_case_harpoon()
	_case_harpoon_copied_mirror()
	_case_reksai_legend()
	_case_steal_spell()
	_case_akali_move()
	_case_ivern_grass()
	_case_human_overlays()
	_case_permutation()
	_case_kaisa_legend()
	_case_ai_uses_legend_t()
	_case_combo()
	_case_ai_damage_aware()
	print("===============================")
	print("verify_suspect_cards FAIL=%d" % fails.size())
	for f in fails:
		print("  FAIL ", f)
	quit(1 if not fails.is_empty() else 0)