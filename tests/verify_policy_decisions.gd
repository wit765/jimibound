extends "res://tests/EffectTestBase.gd"
## 策略侧新决策点回归（2026-11-25）：
##   触发排序 / 中娅选保 / 迅捷斥候待命费用 / 星籁歌姬减费 /
##   战斗伤害分配 / [待命] 是否发动。
## 只验证「策略侧能枚举到这些待决、老师标签稳定」，不改人类 UI 路径。
## godot --headless --path . --script res://tests/verify_policy_decisions.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")



func mk() -> Variant:
	var bundle: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	var s: Variant = SIM.new(bundle, 20261125, {"mode": "AI", "format": "wild"})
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


func unit(s: Variant, side: int, cid: String, col: int, row: int, buff: int = 0) -> Dictionary:
	var u: Dictionary = {
		"uid": s.uid_seq, "cid": cid, "side": side, "col": col, "row": row,
		"exhausted": false, "damage": 0, "buff_s": buff, "move_count": 0,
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


func runes_mixed(s: Variant, body_n: int, calm_n: int) -> void:
	var rf: Array = s.ps[0]["rune_field"]
	rf.clear()
	for i in range(body_n):
		rf.append({"domain": "body", "exhausted": false})
	for i in range(calm_n):
		rf.append({"domain": "calm", "exhausted": false})
	s.sync_rune_counters(0)


func _hook_false(_sim: Variant, _s: int) -> bool:
	return false


func has_opt(opts: Array, kind: String) -> bool:
	for o in opts:
		if String((o as Dictionary).get("kind", "")) == kind:
			return true
	return false


func run() -> void:
	# ---- 战斗伤害分配：策略侧有选择时才挂起 ----
	var s: Variant = mk()
	var a := unit(s, 0, "ogn-012-298", 1, 3)
	var d1 := unit(s, 1, "ogn-012-298", 1, 3)
	var d2 := unit(s, 1, "ogn-014-298", 4, 3, 4)
	var ctx := {"atk": 0, "def": 1, "ap": 4, "dp": 0,
		"A": [a], "D": [d1, d2], "snap_a": [], "snap_d": []}
	check(not s._damage_choice_info(ctx, 0).is_empty(), "伤害分配：攻方有可杀目标时应成立")
	check(s._damage_choice_info(ctx, 1).is_empty(), "伤害分配：守方 0 伤害不应成立")
	s.external_pending_sides = [0]
	s.pending_damage = {"side": 0, "total": 4, "remaining": 4, "order": [],
		"targets": [int(d1["uid"]), int(d2["uid"])], "ctx": ctx}
	check(s.pending_actor() == 0, "伤害分配：pending_actor 应为策略侧 0")
	var dopts: Array = s.pending_choice_options(0)
	check(not dopts.is_empty() and String(dopts[0].get("type", "")) == "damage_auto",
		"伤害分配：第一项应为 damage_auto")
	check(s.pending_heuristic_index(0) == 0, "伤害分配：老师标签应为 auto（默认序）")
	s.pending_damage = {}

	# ---- 中娅选保 ----
	var z1 := unit(s, 1, "ogn-012-298", 1, 3)
	var z2 := unit(s, 1, "ogn-014-298", 4, 3, 8)
	s.pending_zhonya_choice = {"side": 1,
		"uids": [int(z1["uid"]), int(z2["uid"])],
		"dying": [int(z1["uid"]), int(z2["uid"])]}
	s.external_pending_sides = [1]
	check(s.pending_actor() == 1, "中娅：pending_actor 应为 1")
	var zopts: Array = s.pending_choice_options(1)
	check(zopts.size() == 2, "中娅：应有 2 个候选")
	check(s.pending_heuristic_index(1) == 1, "中娅：老师应保战力更高的第 2 名")
	s.pending_zhonya_choice = {}

	# ---- 同时触发排序 ----
	s.pending_permutation = {"side": 1, "order": [], "items": [
		{"owner": 1, "cid": "ogn-012-298"}, {"owner": 1, "cid": "ogn-014-298"}]}
	s.pending_target = {"side": 1, "kind": "permutation", "options": ["A", "B"]}
	s.external_pending_sides = [1]
	check(s.pending_actor() == 1, "排序：pending_actor 应为 1")
	var popts: Array = s.pending_choice_options(1)
	check(popts.size() == 2, "排序：应有 2 个触发")
	check(String(popts[0].get("cid", "")) == "ogn-012-298", "排序：选项应带真实 cid")
	check(s.pending_heuristic_index(1) == 0, "排序：老师标签应为首个（默认序）")
	s.pending_permutation = {}
	s.pending_target = {}

	# ---- 迅捷斥候待命费用 / 星籁歌姬减费 ----
	runes(s, 6)
	s.external_pending_sides = [0]
	s.pending_target = {"side": 0, "kind": "choice", "cid": "unl-028-219",
		"option_actions": [{"type": "ambush_pay_energy", "s": 0},
			{"type": "ambush_pay_power", "s": 0}]}
	check(s.pending_heuristic_index(0) == 1,
		"待命费用：能付 [1]/[C] 时应保留法力选 [C]（下标 1）")
	s.pending_target = {"side": 0, "kind": "choice", "cid": "ogn-012-298",
		"option_actions": [{"type": "legend_siren_confirm", "s": 0},
			{"type": "legend_siren_skip", "s": 0}]}
	var siren_i: int = s.pending_heuristic_index(0)
	check(siren_i == 1, "歌姬减费：低费且付得起时应不发动（下标 1）")
	s.pending_target = {}

	# ---- [待命] 是否发动 ----
	var s2: Variant = mk()
	s2.side = 0
	s2.phase = "MAIN"
	s2.pending_counter = {"actor": 0, "phase": "closed", "opts": [],
		"caster": 1, "cid": "ogn-012-298", "energy": 0, "power": 0}
	s2.spell_chain = [{"side": 1, "cid": "ogn-012-298", "payload": {},
		"confirmed": true, "seq": 0}]
	s2.ambush[0] = ["unl-028-219"]
	s2.ambush_loc[0] = ["bf0"]
	s2.ambush_turn[0] = [-1]
	s2.control[0] = 0
	s2.external_pending_sides = [0]
	var fopts: Array = s2.pending_choice_options(0)
	check(has_opt(fopts, "ambush_flip"), "待命发动：策略侧响应窗应出现 ambush_flip")
	s2.external_pending_sides = []
	var fopts2: Array = s2.pending_choice_options(0)
	check(not has_opt(fopts2, "ambush_flip"), "待命发动：非策略侧不应出现 ambush_flip")

	# ---- 策略钩子拒答「是否翻待命」时不能反复重开空窗 ----
	# 2026-12-02 战报：玩家打出精灵提灯后，AI（策略侧）在闭环响应窗有换换乐可翻，
	# 但策略钩子拒答这个空选项待决；旧逻辑每拍都 _open_cycle_window 再返回，
	# _ai_tick 无限空转 → 「等待 AI 响应…」卡死。
	var s6: Variant = mk()
	s6.side = 0
	s6.priority_side = 1
	s6.phase = "MAIN"
	s6.winner = -1
	s6.pending_counter = {"actor": 1, "phase": "closed", "opts": [],
		"caster": 0, "cid": "unl-078-219", "energy": 0, "power": 0}
	s6.spell_chain = [{"side": 0, "cid": "unl-078-219", "payload": {},
		"confirmed": true, "seq": 0, "trigger": true}]
	s6.ambush[1] = ["unl-028-219"]
	s6.ambush_loc[1] = ["bf0"]
	s6.ambush_turn[1] = [-1]
	s6.control[0] = 0
	s6.external_pending_sides = [1]
	s6.external_pending_policy = Callable(self, "_hook_false")
	s6._ai_cycle_decide(1)
	check(s6.pending_counter.is_empty()
		or int(s6.pending_counter.get("actor", -1)) != 1
		or int(s6.pass_count) > 0 or (s6.ambush[1] as Array).is_empty(),
		"待命发动：策略钩子拒答后不能反复重开空窗（AI 响应窗卡死）")

	# ---- 手动支付选符文：策略侧出牌前应挂起，且自动方案能正常打出 ----
	var s3: Variant = mk()
	s3.external_pending_sides = [0]
	s3.side = 0
	s3.phase = "MAIN"
	s3.ps[0]["hand"] = ["ogn-012-298"]
	s3.ps[0]["deck"] = []
	s3.ps[0]["trash"] = []
	runes_mixed(s3, 4, 2)
	var pcard: Dictionary = s3.cards["ogn-012-298"]
	var pcol: int = s3._ai_deploy_col(0, pcard)
	var pk: String = s3.apply_action({"type": "play", "hi": 0, "col": pcol})
	check(pk == "pending" and not s3.pending_payment.is_empty(),
		"支付：策略侧出牌前应挂起支付方案（kind=%s）" % pk)
	var ppopts: Array = s3.pending_choice_options(0)
	check(ppopts.size() >= 2 and String(ppopts[0].get("type", "")) == "pay_plan",
		"支付：应给出多种支付方案")
	check(s3.pending_heuristic_index(0) == 0, "支付：老师标签应为自动方案")
	s3.pending_choice_apply(0, 0)
	check(s3.pending_payment.is_empty(), "支付：选择方案后待决应清空")
	check((s3.ps[0]["hand"] as Array).is_empty(), "支付：自动方案应成功打出卡牌")

	# ---- 新增待决的自动兜底：策略钩子拒答时不能空转（--pending=0 回归） ----
	var s4: Variant = mk()
	s4.external_pending_sides = [0]
	s4.external_pending_policy = Callable(self, "_hook_false")
	s4.side = 0
	s4.phase = "MAIN"
	s4.ps[0]["hand"] = ["ogn-012-298"]
	s4.ps[0]["deck"] = []
	s4.ps[0]["trash"] = []
	runes_mixed(s4, 4, 2)
	var pcard4: Dictionary = s4.cards["ogn-012-298"]
	var pcol4: int = s4._ai_deploy_col(0, pcard4)
	var pk4: String = s4.apply_action({"type": "play", "hi": 0, "col": pcol4})
	check(pk4 == "pending" and not s4.pending_payment.is_empty(),
		"自动兜底：钩子拒答时支付方案仍应先挂起（kind=%s）" % pk4)
	s4._auto_resolve_pending()
	check(s4.pending_payment.is_empty(),
		"自动兜底：钩子拒答后 pending_payment 应被自动清空（不得空转）")
	check((s4.ps[0]["hand"] as Array).is_empty(),
		"自动兜底：自动方案应把卡牌真正打出")
	check(int(s4.pending_actor()) == -1,
		"自动兜底：结算后不应再有可枚举待决")

	# ---- policy_pay_plan=false：抓吞吐时不出支付决策，但牌要正常打出 ----
	var s5: Variant = mk()
	s5.external_pending_sides = [0]
	s5.policy_pay_plan = false
	s5.side = 0
	s5.phase = "MAIN"
	s5.ps[0]["hand"] = ["ogn-012-298"]
	s5.ps[0]["deck"] = []
	s5.ps[0]["trash"] = []
	runes_mixed(s5, 4, 2)
	var pcard5: Dictionary = s5.cards["ogn-012-298"]
	var pcol5: int = s5._ai_deploy_col(0, pcard5)
	var pk5: String = s5.apply_action({"type": "play", "hi": 0, "col": pcol5})
	check(pk5 != "pending" and s5.pending_payment.is_empty(),
		"pay-plan=0：不应再挂起支付方案（kind=%s）" % pk5)
	check((s5.ps[0]["hand"] as Array).is_empty(),
		"pay-plan=0：卡牌仍应正常打出")

	print("verify_policy_decisions PASS=%d FAIL=%d" % [passc, fails.size()])
	for f in fails:
		print("FAIL  " + String(f))
	quit(0 if fails.is_empty() else 1)