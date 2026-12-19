extends "res://tests/EffectTestBase.gd"
## 回归：时空裂隙把 [急速] 单位打回同一位置时，不能白送「活跃进场」
## （2026-12-07 维护者反馈：裂隙打回的千尾没有弹急速窗口，直接活跃了）。
##
## 规则 356.1.b.3：被指示「无视费用」打出时，基础费用可免，但 [急速] 是
## 可选额外费用，拥有者仍可选择支付（1 法力 + 1 枚对应色符能）。
##   1) 拥有者是人类 → 弹「是否支付 [急速]」选择
##   2) 不支付 → 休眠进场
##   3) 支付   → 活跃进场，并扣 1 法力 + 1 枚灵光符能
##   4) 没有 [急速] 的单位仍按常规休眠进场，不弹窗
##
## 运行：Godot --headless --path . --script res://tests/verify_temporal_breach_haste_20261207.gd
const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")

const BREACH := "ven-066-166"     # 时空裂隙
const HASTE := "ogn-116-298"      # 千尾监视者 [急速]
const PLAIN := "ogn-045-298"      # 无 [急速] 的普通单位



func mk() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("ALL"), 20261207)
	s.phase = "MAIN"; s.side = 0; s.winner = -1; s.mode = "hotseat"
	s.ui_reactions = true
	s.manual_pay_ui = false
	s.manual_mana_ui = false
	s.domain_identity = ["calm", "mind", "body", "chaos", "order", "fury"]
	s.legend = {"id": "t", "name": "t", "description": ""}; s.legend_effect = ""
	s.turn = 3
	return s


func add_unit(s: Variant, cid: String, side: int, bf: int) -> Dictionary:
	var u := {"uid": s.uid_seq, "cid": cid, "side": side,
		"col": 0 if bf == 0 else 4, "row": s.BF_ROW,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": s.cards[cid]}
	s.uid_seq += 1
	s.units.append(u)
	return u


func ready_runes(s: Variant, side: int, n: int) -> void:
	var rf: Array = []
	for i in range(n):
		rf.append({"domain": "mind", "exhausted": false})
	s.ps[side]["rune_field"] = rf


func log_text(s: Variant) -> String:
	var out := ""
	for l in s.battle_log:
		out += String((l as Dictionary).get("m", "")) + "\n"
	return out


func run() -> void:
	# ---------- T1 人类拥有者：必须弹 [急速] 选择 ----------
	var s: Variant = mk()
	var u1: Dictionary = add_unit(s, HASTE, 0, 0)
	ready_runes(s, 0, 12)
	s._apply_spell(0, BREACH)
	check(s.resolve_target(0, int(u1["uid"])), "时空裂隙应能指定千尾")
	check(String(s.pending_target.get("kind", "")) == "choice",
		"打回 [急速] 单位时应挂起「是否支付 [急速]」选择（实际：%s）" % [
			String(s.pending_target.get("kind", ""))])
	check((s.pending_target.get("options", []) as Array).size() == 2,
		"[急速] 选择应有两个选项（支付 / 不支付）")
	var new1: Dictionary = {}
	for u in s.units:
		if int(u["side"]) == 0 and String(u["cid"]) == HASTE:
			new1 = u
	check(not new1.is_empty(), "千尾应被打回场上")
	check(bool(new1.get("exhausted", false)),
		"未确认前千尾应是休眠状态（不能白送活跃）")

	# ---------- T2 不支付 → 休眠进场 ----------
	s.resolve_target_index(0, 1)
	check(bool(new1.get("exhausted", false)),
		"不支付 [急速] → 打回的千尾应休眠进场")
	check(log_text(s).find("不支付 [急速]") >= 0, "战报应写明不支付 [急速]")

	# ---------- T3 支付 → 活跃进场，并扣额外费用 ----------
	var s3: Variant = mk()
	var u3: Dictionary = add_unit(s3, HASTE, 0, 0)
	ready_runes(s3, 0, 12)
	s3._apply_spell(0, BREACH)
	s3.resolve_target(0, int(u3["uid"]))
	var e_before := int(s3.available_energy(0))
	var p_before := int(s3.available_power(0, "mind"))
	s3.resolve_target_index(0, 0)
	var new3: Dictionary = {}
	for u in s3.units:
		if int(u["side"]) == 0 and String(u["cid"]) == HASTE:
			new3 = u
	check(not new3.is_empty() and not bool(new3.get("exhausted", true)),
		"支付 [急速] → 打回的千尾应以活跃状态进场")
	check(int(s3.available_energy(0)) == e_before - 1,
		"支付 [急速] 应扣 1 点法力（%d → %d）" % [e_before, int(s3.available_energy(0))])
	check(int(s3.available_power(0, "mind")) == p_before - 1,
		"支付 [急速] 应回收 1 枚灵光符能（%d → %d）" % [
			p_before, int(s3.available_power(0, "mind"))])
	check(log_text(s3).find("支付 [急速] 额外费用") >= 0,
		"战报应写明支付 [急速] 额外费用")

	# ---------- T4 无 [急速] 的单位：不弹窗，常规休眠进场 ----------
	var s4: Variant = mk()
	var u4: Dictionary = add_unit(s4, PLAIN, 0, 0)
	ready_runes(s4, 0, 12)
	s4._apply_spell(0, BREACH)
	s4.resolve_target(0, int(u4["uid"]))
	check(s4.pending_target.is_empty(), "无 [急速] 的单位不应弹 [急速] 选择")
	var new4: Dictionary = {}
	for u in s4.units:
		if int(u["side"]) == 0 and String(u["cid"]) == PLAIN:
			new4 = u
	check(not new4.is_empty() and bool(new4.get("exhausted", false)),
		"无 [急速] 的单位打回后应休眠进场")

	print("BREACH_HASTE pass=%d fail=%d" % [passc, fails.size()])
	for f in fails:
		print("FAIL ", f)
	quit(1 if fails.size() > 0 else 0)