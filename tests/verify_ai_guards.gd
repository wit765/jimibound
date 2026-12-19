extends "res://tests/EffectTestBase.gd"
## 回归：AI 兜底
## 1) 诱人仙灵：只在「拉过来能打赢 / 能拆对手唯一据守」时拉。
## 2) 亏本进攻：策略档选「3 攻撞 4 攻」且没有可支付 trick 时，改为安全走位/结束回合。
##   godot --headless --path . --script res://tests/verify_ai_guards.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const BP := preload("res://scripts/BCPolicy.gd")



func mk() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("ALL"), 20261125)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "AI"
	s.ui_reactions = true
	s.domain_identity = ["fury", "calm", "mind", "body", "chaos", "order"]
	s.legend = {"id": "test-leg", "name": "测试传奇", "description": ""}
	s.legend_effect = ""
	return s


func add_unit(sim: Variant, cid: String, side: int, bf: int, buff: int = 0) -> Dictionary:
	var u: Dictionary = {
		"uid": sim.uid_seq, "cid": cid, "side": side,
		"col": sim.RIFT if bf == 2 else sim._first_bf_col(bf),
		"row": sim.BF_ROW,
		"exhausted": false, "damage": 0, "buff_s": buff, "move_count": 0,
		"immune": false, "card": sim.cards[cid], "empowered": 0,
	}
	sim.uid_seq += 1
	sim.units.append(u)
	return u


func set_might(sim: Variant, u: Dictionary, target: int) -> void:
	u["buff_s"] = 0
	var base: int = int(sim._eff_might(u))
	u["buff_s"] = target - base


func run() -> void:
	# ---------- 1a. 拉强敌进我方弱势战场 → 不拉 ----------
	var s: Variant = mk()
	var mine1 := add_unit(s, "ogn-003-298", 0, 0)
	var def1 := add_unit(s, "ogn-039-298", 1, 0)
	var strong := add_unit(s, "ogn-078-298", 1, 1)
	set_might(s, mine1, 5)
	set_might(s, def1, 3)
	set_might(s, strong, 5)
	# 把强敌放到基地：不构成「对手唯一据守点」，纯粹考验战力对比。
	strong["loc"] = s.LOC_BASE
	strong["col"] = s._first_deploy_col(1)
	strong["row"] = int(s.DEPLOY[1])
	s.recompute_control()
	check(not s._ai_should_pull(0, 0, strong),
		"1a 拉 5[S] 进我方 5 对 3 的战场（拉后 5 < 8）→ 不应拉")

	# ---------- 1b. 拉弱敌进能打赢的战场 → 拉 ----------
	var s2: Variant = mk()
	var mine2 := add_unit(s2, "ogn-003-298", 0, 0)
	var def2 := add_unit(s2, "ogn-039-298", 1, 0)
	var weak := add_unit(s2, "ogn-003-298", 1, 1)
	set_might(s2, mine2, 5)
	set_might(s2, def2, 3)
	set_might(s2, weak, 2)
	s2.recompute_control()
	check(s2._ai_should_pull(0, 0, weak),
		"1b 拉 2[S] 进 5 对 3 的战场（拉后 5 > 5）→ 应拉")

	# ---------- 2. 亏本进攻兜底 ----------
	# 用无 [强攻] 的单位：ogn-003-298 自带 [强攻2]，3[S] 进攻时其实是 5[S]，
	# v2 真伤预测会正确判成「能赢」，不再适合当「3 撞 4 必亏」的样本。
	var s3: Variant = mk()
	var atk := add_unit(s3, "ogn-010-298", 0, 0)
	var def := add_unit(s3, "ogn-039-298", 1, 1)
	set_might(s3, atk, 3)
	set_might(s3, def, 4)
	s3.recompute_control()
	s3.ps[0]["hand"] = []
	s3.ps[0]["rune_deck"] = []
	s3.ps[0]["rune_field"] = []
	s3.sync_rune_counters(0)
	var losing := {"type": "move", "uid": int(atk["uid"]),
		"c": s3._first_bf_col(1), "r": s3.BF_ROW}
	var guarded: Dictionary = s3.ai_guard_move(0, losing)
	var still_losing: bool = String(guarded.get("type", "")) == "move" \
		and s3.bf_of(int(guarded.get("c", 0)), int(guarded.get("r", 0))) == 1
	check(not still_losing, "2a 3 攻撞 4 攻且无 trick → 不应继续送头（返回 %s）" % str(guarded))

	# ---------- 2b. 能赢的进攻不被拦截 ----------
	var s4: Variant = mk()
	var atk4 := add_unit(s4, "ogn-003-298", 0, 0)
	var def4 := add_unit(s4, "ogn-039-298", 1, 1)
	set_might(s4, atk4, 6)
	set_might(s4, def4, 4)
	s4.recompute_control()
	s4.ps[0]["hand"] = []
	s4.ps[0]["rune_deck"] = []
	s4.ps[0]["rune_field"] = []
	s4.sync_rune_counters(0)
	var winning := {"type": "move", "uid": int(atk4["uid"]),
		"c": s4._first_bf_col(1), "r": s4.BF_ROW}
	var kept: Dictionary = s4.ai_guard_move(0, winning)
	check(String(kept.get("type", "")) == "move" \
		and s4.bf_of(int(kept.get("c", 0)), int(kept.get("r", 0))) == 1,
		"2b 6 攻撞 4 攻的进攻应保留")

	# ---------- 3. 战斗劣势时强制打战斗 trick ----------
	var s5: Variant = mk()
	var our5 := add_unit(s5, "ogn-003-298", 1, 0)
	var foe5 := add_unit(s5, "ogn-039-298", 0, 0)
	set_might(s5, our5, 2)
	set_might(s5, foe5, 4)
	s5.pending_combat_showdown = {"bf": 0, "atk": 0}
	check(s5._ai_force_trick_when_losing(1, [{"hi": 0, "cid": "ogn-029-298"}]) == 0,
		"3a 劣势时应强制打伤害 trick（星落）")
	check(s5._ai_force_trick_when_losing(1, [{"hi": 0, "cid": "ogn-183-298"}]) == -1,
		"3b 纯抽牌不算战斗 trick")
	# 不劣势时不强制
	set_might(s5, our5, 6)
	check(s5._ai_force_trick_when_losing(1, [{"hi": 0, "cid": "ogn-029-298"}]) == -1,
		"3c 不劣势时不应强制")

	# ---------- 4. 权能之座：先征服别处，再回来拿抽牌 ----------
	var s6: Variant = mk()
	s6.bf_cards = [{"id": "sfd-215-221", "name": "A"},
		{"id": "sfd-217-221", "name": "权能之座"}]
	var b6a := add_unit(s6, "ogn-010-298", 0, 0)
	var b6b := add_unit(s6, "ogn-010-298", 0, 0)
	for ub in [b6a, b6b]:
		(ub as Dictionary)["loc"] = s6.LOC_BASE
		(ub as Dictionary)["col"] = s6._first_deploy_col(0)
		(ub as Dictionary)["row"] = int(s6.DEPLOY[0])
	var hold6 := add_unit(s6, "ogn-003-298", 1, 1)
	set_might(s6, b6a, 3)
	set_might(s6, b6b, 3)
	set_might(s6, hold6, 1)
	s6.recompute_control()
	var draw_move := {"type": "move", "uid": int(b6a["uid"]),
		"c": s6._first_bf_col(1), "r": int(s6.BF_ROW)}
	var deferred: Dictionary = s6.ai_guard_move(0, draw_move)
	check(String(deferred.get("type", "")) == "move" \
		and s6.bf_of(int(deferred.get("c", 0)), int(deferred.get("r", 0))) == 0,
		"4a 先征服权能会 0 抽、且还有别的征服 → 应先打战场 A（返回 %s）" % str(deferred))
	# 已经控制另一处战场 → 权能现在征服能抽 1，不该再改顺序。
	add_unit(s6, "ogn-010-298", 0, 0)
	s6.recompute_control()
	var keep6: Dictionary = s6.ai_guard_move(0, draw_move)
	check(String(keep6.get("type", "")) == "move" \
		and s6.bf_of(int(keep6.get("c", 0)), int(keep6.get("r", 0))) == 1,
		"4b 已控制其他战场时应直接征服权能（返回 %s）" % str(keep6))

	# ---------- 5. 小费用战斗 buff 也值得反制 ----------
	var s7: Variant = mk()
	var our7 := add_unit(s7, "ogn-003-298", 1, 0)
	var foe7 := add_unit(s7, "ogn-039-298", 0, 0)
	set_might(s7, our7, 3)
	set_might(s7, foe7, 2)
	s7.pending_combat_showdown = {"bf": 0, "atk": 0}
	var duel_tail := {"side": 0, "cid": "ogn-046-298", "energy": 1, "power": 0}
	check(s7._counter_item_threat(1, duel_tail),
		"5a 决斗架势把 3v2 翻成 3v4 → 应视为威胁")
	set_might(s7, our7, 5)
	check(not s7._counter_item_threat(1, duel_tail),
		"5b 加了 buff 也赢不了 → 不算威胁")
	s7.pending_combat_showdown = {}
	check(not s7._counter_item_threat(1, duel_tail),
		"5c 非战斗窗口不应为 buff 交反制")

	# ---------- 6. 装配宿主：永久单位优先于即将消亡的 [瞬息] 指示物 ----------
	var s8: Variant = mk()
	s8.side = 0
	var perm := add_unit(s8, "ogn-010-298", 0, 0)
	perm["loc"] = s8.LOC_BASE
	perm["col"] = s8._first_deploy_col(0)
	perm["row"] = int(s8.DEPLOY[0])
	set_might(s8, perm, 3)
	var tok := {"uid": s8.uid_seq, "cid": "", "side": 0,
		"col": s8._first_bf_col(0), "row": int(s8.BF_ROW),
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "fleeting": true, "empowered": 0,
		"card": {"name": "精灵", "might": 3}}
	s8.uid_seq += 1
	s8.units.append(tok)
	var gear_cid := "sfd-042-221"   # 残暴之力 +1[S]
	var sp: float = s8._ai_equip_host_score(0, perm, gear_cid)
	var st: float = s8._ai_equip_host_score(0, tok, gear_cid)
	check(sp > st, "6a 同战力时装配应优先永久宿主（%.1f vs %.1f）" % [sp, st])
	check(s8.unit_name(tok) == "精灵", "6b 指示物日志名应显示「精灵」")
	# 目标战场有敌人 → 前线 [瞬息] 的增益能立刻改变战斗，允许反超。
	add_unit(s8, "ogn-012-298", 1, 0)
	s8.recompute_control()
	var st2: float = s8._ai_equip_host_score(0, tok, gear_cid)
	check(st2 > sp, "6c 前线有敌人时允许把装备给 [瞬息] 守军（%.1f vs %.1f）" % [st2, sp])

	# ---------- 7. 策略待决守卫：选目标 ----------
	var s9: Variant = mk()
	var low := add_unit(s9, "ogn-012-298", 1, 0)
	var high := add_unit(s9, "ogn-012-298", 1, 0)
	set_might(s9, low, 2)
	set_might(s9, high, 7)
	s9.pending_target = {"side": 0, "kind": "destroy_unit"}
	var opts9 := {"count": 2, "actions": [
		{"type": "option", "uid": int(low["uid"])},
		{"type": "option", "uid": int(high["uid"])}]}
	check(BP.guard_pending_index(s9, 0, opts9, 0) == 1,
		"7a destroy 目标守卫应改选高价值敌方")
	# 码头囚笼：优先放逐敌方，而不是模型选的友方
	var s10: Variant = mk()
	var own10 := add_unit(s10, "ogn-010-298", 0, 0)
	var foe10 := add_unit(s10, "ogn-012-298", 1, 0)
	s10.pending_target = {"side": 0, "kind": "dock_exile_unit"}
	var opts10 := {"count": 2, "actions": [
		{"type": "option", "uid": int(own10["uid"])},
		{"type": "option", "uid": int(foe10["uid"])}]}
	check(BP.guard_pending_index(s10, 0, opts10, 0) == 1,
		"7b 码头囚笼目标守卫应优先敌方")
	# 心眼刀：优先当前交战中单位
	var s11: Variant = mk()
	var base11 := add_unit(s11, "ogn-010-298", 0, 1)
	var combat11 := add_unit(s11, "ogn-010-298", 0, 0)
	s11.pending_combat_showdown = {"bf": 0, "atk": 0}
	s11.pending_target = {"side": 0, "kind": "heart_guard_ally"}
	var opts11 := {"count": 2, "actions": [
		{"type": "option", "uid": int(base11["uid"])},
		{"type": "option", "uid": int(combat11["uid"])}]}
	check(BP.guard_pending_index(s11, 0, opts11, 0) == 1,
		"7c 心眼刀目标守卫应优先交战中单位")
	# 醒神花：休眠最弱的强力单位
	var s12: Variant = mk()
	var strong_a := add_unit(s12, "ogn-012-298", 0, 0)
	var strong_b := add_unit(s12, "ogn-012-298", 0, 1)
	set_might(s12, strong_a, 6)
	set_might(s12, strong_b, 5)
	s12.pending_target = {"side": 0, "kind": "exhaust_ally_mighty"}
	var opts12 := {"count": 2, "actions": [
		{"type": "option", "uid": int(strong_a["uid"])},
		{"type": "option", "uid": int(strong_b["uid"])}]}
	check(BP.guard_pending_index(s12, 0, opts12, 0) == 1,
		"7d 醒神花目标守卫应休眠较弱的强力单位")
	# 先打再问 / 荣耀召唤：卡面可指定任意单位，但 AI 不能把 +S 送给对手。
	# 2026-12-03 战报 T5/T6：模型按「战力最高」选中了玩家的苍穹腾蛟。
	var s13b: Variant = mk()
	var own13b := add_unit(s13b, "ogn-010-298", 0, 0)
	var foe13b := add_unit(s13b, "ogn-012-298", 1, 0)
	set_might(s13b, own13b, 1)
	set_might(s13b, foe13b, 8)
	s13b.ai_target_hint = int(own13b["uid"])
	s13b.pending_target = {"side": 0, "kind": "buff_s", "scope": "any",
		"prechain": true, "src_uid": -1, "n": 5}
	var opts13b := {"count": 2, "actions": [
		{"type": "option", "uid": int(foe13b["uid"])},
		{"type": "option", "uid": int(own13b["uid"])}]}
	check(BP.guard_pending_index(s13b, 0, opts13b, 0) == 1,
		"7e 增益目标守卫应改回己方计划目标（不给对手 +S）")
	s13b.ai_target_hint = -1
	check(BP.guard_pending_index(s13b, 0, opts13b, 0) == 1,
		"7f 无计划目标时增益守卫也应挑己方单位")
	# 8) rad_pick 的单位取向：战前仪式 +2 只能给己方，不能给对面加战力。
	var s13: Variant = mk()
	var ally13 := add_unit(s13, "ogn-010-298", 1, 0)
	var foe13 := add_unit(s13, "ogn-010-298", 0, 1)
	s13.pending_target = {"side": 1, "kind": "rad_pick", "cid": "rad-032-167",
		"src_uid": -1, "pick_kind": "unit",
		"options": [int(foe13["uid"]), int(ally13["uid"])],
		"op": {"op": "rad_might", "n": 2, "scope": "any",
			"_cid": "rad-032-167"}}
	s13.auto_resolve_target(1)
	check(int(ally13.get("buff_s", 0)) == 2 and int(foe13.get("buff_s", 0)) == 0,
		"8 战前仪式 AI 应给己方 +2（实际 己方 %d / 敌方 %d）"
		% [int(ally13.get("buff_s", 0)), int(foe13.get("buff_s", 0))])
	# 9) rad_pick 的伤害取向：放射伤害只能打敌方。
	var s14: Variant = mk()
	var ally14 := add_unit(s14, "ogn-010-298", 0, 0)
	var foe14 := add_unit(s14, "ogn-010-298", 1, 1)
	s14.pending_target = {"side": 0, "kind": "rad_pick", "cid": "rad-021-167",
		"src_uid": -1, "pick_kind": "unit",
		"options": [int(ally14["uid"]), int(foe14["uid"])],
		"op": {"op": "rad_damage", "n": 2, "scope": "any",
			"_cid": "rad-021-167"}}
	s14.auto_resolve_target(0)
	check(int(foe14.get("damage", 0)) == 2 and int(ally14.get("damage", 0)) == 0,
		"9 放射伤害 AI 应打敌方（实际 我方 %d / 敌方 %d）"
		% [int(ally14.get("damage", 0)), int(foe14.get("damage", 0))])
	# 10) [伏击] 蔚作为 [反应] 加入己方正在进攻的战斗 → 必须触发「进攻时眩晕」。
	var s15: Variant = mk()
	var def15 := add_unit(s15, "ogn-010-298", 0, 0)
	var atk15 := add_unit(s15, "ogn-010-298", 1, 0)
	s15.recompute_control()
	for _r15 in range(8):
		(s15.ps[1]["rune_field"] as Array).append({"domain": "order", "exhausted": false})
	s15.sync_rune_counters(1)
	s15.side = 1
	s15.ps[1]["hand"] = ["unl-176-219"]
	s15.pending_combat_showdown = {"bf": 0, "atk": 1}
	var played15: bool = s15.play_card(0, s15._first_bf_col(0), false, s15.BF_ROW, true)
	check(played15 and bool(def15.get("stunned", false)),
		"10 伏击蔚加入进攻战斗应眩晕此处敌方单位")
	# 11) 虚空掠夺者：AI 有经验就该花（[增益]），不能因为 special 没有 ops 永不发动。
	var s16: Variant = mk()
	s16.ui_reactions = false
	s16.legend = {"id": "ogn-251-298", "name": "虚空掠夺者", "description": ""}
	var u16 := add_unit(s16, "ogn-010-298", 0, 0)
	s16.xp[0] = 1
	s16.legend_ready[0] = true
	s16.side = 0
	s16.phase = "MAIN"
	check(s16._ai_wants_legend_t(0), "11a 虚空掠夺者有 1 经验时应想发动 [T]")
	check(s16.activate_legend(0) and int(u16.get("gain", 0)) >= 1,
		"11b 虚空掠夺者 [T] 应消耗 1 经验给出 [增益]")

	print("AI_GUARDS pass=%d fail=%d" % [passc, fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)