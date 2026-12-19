extends "res://tests/EffectTestBase.gd"
## 回归：雷克塞 offhand [急速] 队列 × 厄塔汗额外费用（FAQ 66）。
## 场景：场上有雷克塞（sfd-029-221），从手牌以外打出的友方单位获得 [急速]，
## 先进入待确认队列；随后厄塔汗（unl-170-219）以「摧毁雷克塞」支付可选额外费用。
## 雷克塞离场后，已经建立的 [急速] 延迟替换仍应在结算时允许支付，让单位活跃进场。
## 反向：雷克塞已经不在场时，新入场的非手牌单位不再获得 [急速] 队列。
## godot --headless --path . --script res://tests/verify_offhand_haste_extra.gd

const REKSAI := "sfd-029-221"
const ATAKHAN := "unl-170-219"
## 4 战力：高于雷克塞（3 战力），厄塔汗的额外费用会优先摧毁雷克塞。
const QUEUED := "ogn-012-298"
const LATER := "ogn-010-298"


func mk(ui: bool = true) -> Variant:
	var s: Variant = et_mk("hotseat")
	s.ui_reactions = ui
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	for cid in [REKSAI, ATAKHAN, QUEUED, LATER]:
		if s.cards.has(cid):
			(s.cards[cid] as Dictionary)["legal"] = true
	return s


func runes(sim: Variant, n: int, dom: String = "fury") -> void:
	var out: Array = []
	for i in range(n):
		out.append({"domain": dom, "exhausted": false})
	sim.ps[0]["rune_field"] = out


func bf_col(sim: Variant, bf: int) -> int:
	return sim._first_bf_col(bf)


func run() -> void:
	# ---------- 1 队列建立 → 厄塔汗摧毁雷克塞 → 延迟替换仍活跃进场 ----------
	var s: Variant = mk(true)
	var reksai := et_add_unit(s, REKSAI, 0, bf_col(s, 0), s.BF_ROW)
	runes(s, 4, "fury")
	var u := et_add_unit(s, QUEUED, 0, bf_col(s, 1), s.BF_ROW, true)
	s._apply_offhand_entry(0, u)
	check(s.pending_offhand_haste.size() == 1,
		"1a 雷克塞在场时非手牌单位应进入 [急速] 待确认队列")
	check(bool(u["exhausted"]), "1b 确认前单位仍应休眠")

	# 厄塔汗的可选额外费用：自动挑选战力最低的友方单位（雷克塞 3 < 队列单位 4）。
	s._prepay_optional(0, ATAKHAN, s.cards[ATAKHAN], s.eff_of(ATAKHAN))
	# 2026-12-09 FAQ 5：摧毁改为付款后执行；此测试直接调 _prepay_optional，
	# 需手动补上「付款后」的摧毁步骤。
	s._resolve_deferred_destroy_cost(0, ATAKHAN)
	check(s.unit_by_id(int(reksai["uid"])).is_empty(),
		"1c 厄塔汗应摧毁雷克塞作为额外费用")
	check(s.pending_offhand_haste.size() == 1,
		"1d 雷克塞离场不应撤销已经建立的 [急速] 延迟项")
	check(bool(u["exhausted"]), "1e 结算前单位仍应休眠")

	s._pump_offhand_haste()
	check(not s.pending_target.is_empty()
		and String(s.pending_target.get("kind", "")) == "choice",
		"1f 延迟项仍应弹出 [急速] 支付确认")
	check(int(s.pending_target.get("src_uid", -1)) == int(u["uid"]),
		"1g 确认窗应指向队列中的单位")
	s.resolve_target_index(0, 0)   # 支付额外费用
	check(not bool(u["exhausted"]), "1h 支付后单位应以活跃状态进场")
	check((s.ps[0]["rune_field"] as Array).size() == 3,
		"1i 应回收 1 枚对应色符文（实际 %d）" %
		(s.ps[0]["rune_field"] as Array).size())

	# ---------- 2 反向：雷克塞已离场，新入场的非手牌单位不再获得 [急速] ----------
	var later := et_add_unit(s, LATER, 0, bf_col(s, 0), s.BF_ROW, true)
	s._apply_offhand_entry(0, later)
	check(s.pending_offhand_haste.is_empty(),
		"2a 雷克塞离场后新的非手牌单位不应再入 [急速] 队列")
	check(bool(later["exhausted"]), "2b 无光环时应保持休眠进场")

	# ---------- 3 反向：雷克塞从未在场时同理 ----------
	var s2: Variant = mk(true)
	runes(s2, 4, "fury")
	var u2 := et_add_unit(s2, QUEUED, 0, bf_col(s2, 1), s2.BF_ROW, true)
	s2._apply_offhand_entry(0, u2)
	check(s2.pending_offhand_haste.is_empty(), "3a 无雷克塞时不应入队")
	check(bool(u2["exhausted"]), "3b 无雷克塞时应休眠进场")

	# ---------- 4 对照：雷克塞仍在场时选择不支付 → 保持休眠 ----------
	var s3: Variant = mk(true)
	et_add_unit(s3, REKSAI, 0, bf_col(s3, 0), s3.BF_ROW)
	runes(s3, 4, "fury")
	var u3 := et_add_unit(s3, QUEUED, 0, bf_col(s3, 1), s3.BF_ROW, true)
	s3._apply_offhand_entry(0, u3)
	s3._pump_offhand_haste()
	check(not s3.pending_target.is_empty(), "4a 雷克塞在场时应弹确认窗")
	s3.resolve_target_index(0, 1)   # 不支付
	check(bool(u3["exhausted"]), "4b 不支付应保持休眠")
	check((s3.ps[0]["rune_field"] as Array).size() == 4, "4c 不支付不应回收符文")

	finish("verify_offhand_haste_extra")