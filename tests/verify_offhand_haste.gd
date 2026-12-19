extends "res://tests/EffectTestBase.gd"
## 回归（2026-12-08）：雷克塞光环下「从手牌以外打出」的 [急速] 必须显式支付。
## 人类先确认（支付 → 活跃 / 不支付 → 休眠）；AI 付得起且留 1 点法力才支付。
## godot --headless --path . --script res://tests/verify_offhand_haste.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")


func mk(ui: bool) -> Variant:
	var s: Variant = SIM.new(DeckStore.legend_bundle(
		CARDDB.bundle_of("OGN"), "", "", "wild"), 424242)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "hotseat" if ui else "AI"
	s.ui_reactions = ui
	s.manual_pay_ui = false
	s.manual_mana_ui = false
	s.legend = {"id": "test-leg", "name": "测试传奇", "description": ""}
	return s

func add_reksai(s: Variant) -> void:
	s.units.append({
		"uid": s.uid_seq, "cid": "sfd-029-221", "side": 0, "col": 0, "row": 0,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": s.cards.get("sfd-029-221", {}), "empowered": 0,
	})
	s.uid_seq += 1

func add_unit(s: Variant) -> Dictionary:
	var u := {
		"uid": s.uid_seq, "cid": "ogn-012-298", "side": 0, "col": 0, "row": 0,
		"exhausted": true, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": s.cards.get("ogn-012-298", {}), "empowered": 0,
	}
	s.uid_seq += 1
	s.units.append(u)
	return u

func runes(s: Variant, n: int, dom: String = "fury") -> void:
	var out: Array = []
	for i in range(n):
		out.append({"domain": dom, "exhausted": false})
	s.ps[0]["rune_field"] = out

func last_token(s: Variant) -> Dictionary:
	for i in range(s.units.size() - 1, -1, -1):
		if bool((s.units[i] as Dictionary).get("is_token", false)):
			return s.units[i]
	return {}

func run() -> void:
	# 1) 人类：先询问，不自动活跃；支付 → 活跃并扣费。
	var s = mk(true)
	add_reksai(s)
	runes(s, 3)
	var u: Dictionary = add_unit(s)
	s._apply_offhand_entry(0, u)
	check(s.pending_offhand_haste.size() == 1, "人类应入队等待确认")
	check(bool(u["exhausted"]), "确认前单位仍应休眠")
	s._pump_offhand_haste()
	check(not s.pending_target.is_empty(), "应弹出 [急速] 确认窗")
	check(String(s.pending_target.get("kind", "")) == "choice", "确认窗应是 choice")
	s.resolve_target_index(0, 0)   # 支付
	check(not bool(u["exhausted"]), "支付后应以活跃状态进场")
	check((s.ps[0]["rune_field"] as Array).size() == 2, "应回收 1 枚符文（实际 %d）" % (s.ps[0]["rune_field"] as Array).size())

	# 2) 人类：不支付 → 保持休眠。
	s = mk(true)
	add_reksai(s)
	runes(s, 3)
	u = add_unit(s)
	s._apply_offhand_entry(0, u)
	s._pump_offhand_haste()
	s.resolve_target_index(0, 1)   # 不支付
	check(bool(u["exhausted"]), "不支付应保持休眠")
	check((s.ps[0]["rune_field"] as Array).size() == 3, "不支付不应回收符文")

	# 3) 付不起额外费用 → 不入队、保持休眠。
	s = mk(true)
	add_reksai(s)
	runes(s, 0)
	u = add_unit(s)
	s._apply_offhand_entry(0, u)
	check(s.pending_offhand_haste.is_empty(), "付不起时不应入队")
	check(bool(u["exhausted"]), "付不起时应保持休眠")

	# 4) 没有雷克塞 → 非手牌打出的单位本来就应该休眠。
	s = mk(true)
	runes(s, 3)
	u = add_unit(s)
	s._apply_offhand_entry(0, u)
	check(s.pending_offhand_haste.is_empty(), "无雷克塞时不应入队")
	check(bool(u["exhausted"]), "无雷克塞时应保持休眠")

	# 5) AI：付得起且留 1 点余量 → 自动支付活跃进场。
	s = mk(false)
	add_reksai(s)
	runes(s, 3)
	u = add_unit(s)
	s._apply_offhand_entry(0, u)
	check(not bool(u["exhausted"]), "AI 付得起时应活跃进场")
	check((s.ps[0]["rune_field"] as Array).size() == 2, "AI 支付后应回收 1 枚符文")

	# 6) AI：付不起 → 休眠。
	s = mk(false)
	add_reksai(s)
	runes(s, 0)
	u = add_unit(s)
	s._apply_offhand_entry(0, u)
	check(bool(u["exhausted"]), "AI 付不起时应休眠进场")

	# 7) 人类 + call_deferred：不手动 pump，下一帧应自动弹出确认窗。
	s = mk(true)
	add_reksai(s)
	runes(s, 3)
	u = add_unit(s)
	s._apply_offhand_entry(0, u)
	check(s.pending_target.is_empty(), "进场当下不应抢其它浮层")
	await process_frame
	check(not s.pending_target.is_empty(), "call_deferred 应在下一帧自动弹出确认窗")
	check(String(s.pending_target.get("kind", "")) == "choice", "自动弹出的应是 choice")

	# 8) 端到端：虚空遁地兽征服 → 展示并打出单位 → 下一帧弹 [急速] 确认。
	s = mk(true)
	s.legend = {"id": "sfd-243-221", "name": "虚空遁地兽", "description": ""}
	s.legend_name_side[0] = "虚空遁地兽"
	s.legend_ready[0] = true
	add_reksai(s)
	runes(s, 8)
	(s.ps[0]["deck"] as Array).clear()
	(s.ps[0]["deck"] as Array).append("ogn-012-298")
	(s.ps[0]["deck"] as Array).append("ogn-012-298")
	s.legend_trigger("conquer", 0, {})
	var guard := 0
	while s.pending_target.is_empty() and guard < 20:
		guard += 1
		if not s.pending_counter.is_empty():
			s.decline_counter(int(s.pending_counter.get("actor", -1)))
		else:
			break
	check(not s.pending_target.is_empty(), "征服触发应先挂起确认/展示窗")
	if not s.pending_target.is_empty():
		s.resolve_target_index(0, 0)   # 使用传奇技能
		if String(s.pending_target.get("kind", "")) == "peek2":
			var acts: Array = s.pending_target.get("option_actions", [])
			var pick_i := -1
			for i in range(acts.size()):
				if String((acts[i] as Dictionary).get("type", "")) == "peek2_play":
					pick_i = i
					break
			check(pick_i >= 0, "展示窗应有可打出的单位")
			if pick_i >= 0:
				s.resolve_target_index(0, pick_i)
				var dug: Dictionary = {}
				for uu in s.units:
					if String(uu.get("cid", "")) == "ogn-012-298":
						dug = uu
				check(not dug.is_empty(), "应把展示的单位打出")
				check(bool(dug.get("exhausted", true)), "确认 [急速] 前应保持休眠")
				await process_frame
				check(not s.pending_target.is_empty(), "打完后应弹出 [急速] 确认窗")

	# 9) 多名单位连续进场：逐个询问，下一项在第一项结算后自动弹出。
	s = mk(true)
	add_reksai(s)
	runes(s, 4)
	var u1: Dictionary = add_unit(s)
	var u2: Dictionary = add_unit(s)
	s._apply_offhand_entry(0, u1)
	s._apply_offhand_entry(0, u2)
	check(s.pending_offhand_haste.size() == 2, "两名单位都应入队")
	s._pump_offhand_haste()
	check(int(s.pending_target.get("src_uid", -1)) == int(u1["uid"]),
		"应先询问第一名单位")
	s.resolve_target_index(0, 1)   # 第一项不支付
	check(bool(u1["exhausted"]), "第一项不支付应休眠")
	check(not s.pending_target.is_empty(), "第一项结算后应自动弹出第二项")
	check(int(s.pending_target.get("src_uid", -1)) == int(u2["uid"]),
		"第二项应是第二名单位")

	# 10) 指示物：[急速] 也要显式支付；符能费用任选（只用 calm 符文也能付）。
	s = mk(true)
	add_reksai(s)
	runes(s, 3, "calm")
	s._spawn_token(0, 1, "随从")
	var tok: Dictionary = last_token(s)
	check(not tok.is_empty(), "应生成指示物")
	check(s.pending_offhand_haste.size() == 1, "指示物应入队等待 [急速] 确认")
	check(bool(tok.get("exhausted", false)), "确认前指示物应休眠")
	s._pump_offhand_haste()
	check(not s.pending_target.is_empty(), "指示物应弹出 [急速] 确认窗")
	check(String(s.pending_target.get("title", "")).find("指示物") >= 0,
		"标题应说明是指示物")
	var oh_acts: Array = s.pending_target.get("option_actions", [])
	var oh_pay_cost: Dictionary = s._choice_pay_cost(0,
		oh_acts[0] as Dictionary, "") if not oh_acts.is_empty() else {}
	check(int(oh_pay_cost.get("power_any", 0)) == 1 \
		and int(oh_pay_cost.get("power", 0)) == 0,
		"指示物 [急速] 的符能费用应是 [A] 任意色（实际 %s）" % str(oh_pay_cost))
	s.resolve_target_index(0, 0)   # 支付（任意色符能）
	check(not bool(tok.get("exhausted", true)), "支付后指示物应活跃")
	check((s.ps[0]["rune_field"] as Array).size() == 2,
		"任意色符能都应能支付（应回收 1 枚）")

	# 11) 效果直接给活跃的指示物不付 [急速]，也不入队。
	s = mk(true)
	add_reksai(s)
	runes(s, 3)
	s._spawn_token(0, 1, "随从", {}, true)
	tok = last_token(s)
	check(not bool(tok.get("exhausted", true)), "主动活跃的指示物不应被要求付费")
	check(s.pending_offhand_haste.is_empty(), "主动活跃的指示物不应入队")

	print("OFFHAND_HASTE pass=%d fail=%d" % [passc, fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)