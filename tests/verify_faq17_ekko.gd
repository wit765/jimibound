extends "res://tests/EffectTestBase.gd"
## FAQ 17 Phase 3/4：艾克主动技 + 放逐重打 owner 携带。
##   * 普通艾克：弃 1 手牌 + 付 [1]+[C]，放逐后回控制者基地、活跃、owner == side；
##   * 被夺艾克：技能后新实例 side = 控制者、owner = 原主；再摧毁 → 原主废牌堆；
##   * 无手牌 / 付不起 / 已横置 / 非 MAIN → 技能不可用；
##   * 人类弃牌选择：覆盖所有手牌 + 取消；取消不付款、不横置；
##   * AI / 无头路径：自动弃最低价值手牌并能完成结算。
## godot --headless --path <worktree> --script res://tests/verify_faq17_ekko.gd

const EKKO := "rad-021-167"
const HAND_A := "ogn-004-298"
const HAND_B := "ogn-005-298"
const PERM_STEAL := "ogn-203-298"


func _fury_runes(sim: Variant, side: int, n: int = 2) -> void:
	var rf: Array = []
	for _i in range(n):
		rf.append({"domain": "fury", "exhausted": false})
	sim.ps[side]["rune_field"] = rf


func _ready_runes(sim: Variant, side: int) -> int:
	var n := 0
	for r_v in (sim.ps[side]["rune_field"] as Array):
		if not bool((r_v as Dictionary).get("exhausted", true)):
			n += 1
	return n


func _add_ekko(sim: Variant, side: int, owner: int = -1,
		exhausted: bool = false) -> Dictionary:
	var u := et_add_unit(sim, EKKO, side, sim._first_deploy_col(side),
		sim.DEPLOY[side], exhausted)
	if owner >= 0:
		u["owner"] = owner
	return u


func _units_with_cid(sim: Variant, cid: String, side: int = -1) -> Array:
	var out: Array = []
	for u in sim.units:
		if String((u as Dictionary)["cid"]) != cid:
			continue
		if side >= 0 and int((u as Dictionary)["side"]) != side:
			continue
		out.append(u)
	return out


func _settle(sim: Variant) -> void:
	for _i in range(40):
		if not sim.pending_counter.is_empty():
			sim.decline_counter(int(sim.pending_counter.get("actor", -1)))
			continue
		if not sim.spell_chain.is_empty():
			sim._resolve_all_chain_now()
			continue
		if not sim.pending_target.is_empty():
			sim._auto_resolve_pending()
			continue
		break


func run() -> void:
	# ---------- 1. 普通艾克：弃 1 + [1]+[C] → 放逐后回控制者基地，活跃 ----------
	var s1: Variant = et_mk()
	_fury_runes(s1, 0)
	s1.ps[0]["hand"] = [HAND_A, HAND_B]
	var u1 := _add_ekko(s1, 0)
	var old_uid1 := int(u1["uid"])
	var runes_before1 := _ready_runes(s1, 0)
	var ok1: bool = s1.activate_unit(old_uid1, 0, {})
	check(ok1, "T1 普通艾克应能发动主动技")
	check(s1.unit_by_id(old_uid1).is_empty(), "T1 旧实例应被放逐")
	var news1 := _units_with_cid(s1, EKKO, 0)
	check(news1.size() == 1, "T1 放逐后应生成 1 个新实例")
	if news1.size() == 1:
		var n1: Dictionary = news1[0]
		check(int(n1["side"]) == 0, "T1 新实例 side = 控制者")
		check(int(n1.get("owner", -1)) == 0, "T1 普通艾克新实例 owner == side")
		check(not bool(n1.get("exhausted", true)), "T1 active_entry → 活跃进场")
		check(s1.bf_of(int(n1["col"]), int(n1["row"])) < 0,
			"T1 新实例应打出到控制者基地")
	check((s1.ps[0]["hand"] as Array).size() == 1, "T1 应弃置 1 张手牌")
	check((s1.ps[0]["trash"] as Array).has(HAND_A)
		or (s1.ps[0]["trash"] as Array).has(HAND_B),
		"T1 弃置的手牌应进控制者废牌堆")
	check(_ready_runes(s1, 0) < runes_before1, "T1 应支付 [1]+[C] 横置符文")

	# ---------- 1b. 带装备的艾克：放逐时装备应卸下，不悬挂在已离场单位上 ----------
	var s1b: Variant = et_mk()
	_fury_runes(s1b, 0)
	s1b.ps[0]["hand"] = [HAND_A, HAND_B]
	var u1b := _add_ekko(s1b, 0)
	var old_uid1b := int(u1b["uid"])
	var g1b := et_add_gear(s1b, "sfd-124-221", 0)
	s1b.attach_gear(int(g1b["uid"]), old_uid1b)
	check(int(g1b.get("host_uid", -1)) == old_uid1b, "T1b 装备应贴附到艾克")
	check(s1b.activate_unit(old_uid1b, 0, {}), "T1b 带装备艾克应能发动技能")
	check(s1b.unit_by_id(old_uid1b).is_empty(), "T1b 旧实例应被放逐")
	check(int(g1b.get("host_uid", -99)) == -1, "T1b 放逐后装备应卸下（host_uid=-1）")
	var dangling := false
	for side_g in [0, 1]:
		for g_v in (s1b.gear[side_g] as Array):
			if int((g_v as Dictionary).get("host_uid", -1)) == old_uid1b:
				dangling = true
	check(not dangling, "T1b 不应有装备悬挂在已离场单位上")

	# ---------- 2. 被夺艾克：新实例 side=控制者、owner=原主；摧毁回原主废牌堆 ----------
	var s2: Variant = et_mk()
	_fury_runes(s2, 0)
	s2.ps[0]["hand"] = [HAND_A, HAND_B]
	var u2 := et_add_unit(s2, EKKO, 1, 2, s2.BF_ROW)
	# 据为己有只对战场单位生效；上面已放在敌方战场 (2, BF_ROW)。
	s2._do_target(0, "steal", -1, int(u2["uid"]),
		{"src_cid": PERM_STEAL, "spell": true})
	check(int(u2["side"]) == 0, "T2 据为己有后由控制者控制")
	check(s2.unit_owner(u2) == 1, "T2 被夺艾克 owner 仍为原主")
	var ok2: bool = s2.activate_unit(int(u2["uid"]), 0, {})
	check(ok2, "T2 被夺艾克应能发动主动技")
	var news2 := _units_with_cid(s2, EKKO, 0)
	check(news2.size() == 1, "T2 技能后应有 1 个由控制者控制的新实例")
	var stolen_new: Dictionary = news2[0] if news2.size() == 1 else {}
	if not stolen_new.is_empty():
		check(int(stolen_new["side"]) == 0, "T2 新实例仍由控制者控制")
		check(int(stolen_new.get("owner", -1)) == 1, "T2 新实例 owner 仍为原主")
		s2.kill_unit(stolen_new)
		check((s2.ps[1]["trash"] as Array).has(EKKO),
			"T2 新实例被摧毁应进原主废牌堆")
		check(not (s2.ps[0]["trash"] as Array).has(EKKO),
			"T2 新实例不应进控制者废牌堆")

	# ---------- 3. 不可用：无手牌 / 付不起 / 已横置 / 非 MAIN ----------
	var s3: Variant = et_mk()
	_fury_runes(s3, 0)
	var u3 := _add_ekko(s3, 0)
	var sk3: Dictionary = (s3.unit_skill_entries(int(u3["uid"]), 0)[0] as Dictionary)
	s3.ps[0]["hand"] = []
	check(s3.unit_skill_block_reason(int(u3["uid"]), sk3, 0) != "",
		"T3a 无手牌时技能应不可用")
	check(not s3.activate_unit(int(u3["uid"]), 0, {}), "T3a 无手牌时 activate_unit 应失败")

	s3.ps[0]["hand"] = [HAND_A]
	s3.ps[0]["rune_field"] = []
	check(s3.unit_skill_block_reason(int(u3["uid"]), sk3, 0) != "",
		"T3b 付不起 [1]+[C] 时技能应不可用")
	_fury_runes(s3, 0)
	u3["exhausted"] = true
	check(s3.unit_skill_block_reason(int(u3["uid"]), sk3, 0) != "",
		"T3c 已横置时技能应不可用")
	u3["exhausted"] = false
	s3.phase = "COMBAT"
	check(s3.unit_skill_block_reason(int(u3["uid"]), sk3, 0) != "",
		"T3d 非 MAIN 阶段技能应不可用")

	# ---------- 4. 人类弃牌选择：覆盖所有手牌 + 取消 ----------
	var s4: Variant = et_mk("hotseat")
	s4.ui_reactions = true
	_fury_runes(s4, 0)
	s4.ps[0]["hand"] = [HAND_A, HAND_B]
	var u4 := _add_ekko(s4, 0)
	var ok4: bool = s4.activate_unit(int(u4["uid"]), 0, {})
	check(ok4, "T4 人类发动应挂起弃牌待决")
	check(String(s4.pending_target.get("kind", "")) == "choice",
		"T4 弃牌待决应为 choice")
	var opts4: Array = s4.pending_target.get("options", [])
	var acts4: Array = s4.pending_target.get("option_actions", [])
	check(opts4.size() == 3, "T4 选项应覆盖 2 张手牌 + 取消")
	check(acts4.size() == 3, "T4 option_actions 数量应匹配")
	var pay_acts := 0
	var cancel_acts := 0
	for a_v in acts4:
		var ty := String((a_v as Dictionary).get("type", ""))
		if ty == "ekko_recall_pay":
			pay_acts += 1
		elif ty == "ekko_recall_cancel":
			cancel_acts += 1
	check(pay_acts == 2, "T4 每张手牌各有一个弃牌动作")
	check(cancel_acts == 1, "T4 应有取消动作")
	# 取消：不付款、不横置、手牌不变。
	var ready4 := _ready_runes(s4, 0)
	var cancel_ok: bool = s4.resolve_target_index(0, 2)
	check(cancel_ok, "T4 取消动作应被接受")
	check(s4.pending_target.is_empty(), "T4 取消后待决应清空")
	check((s4.ps[0]["hand"] as Array).size() == 2, "T4 取消不应弃牌")
	check(_ready_runes(s4, 0) == ready4, "T4 取消不应支付符文")
	check(not bool(u4.get("exhausted", false)), "T4 取消不应横置单位")
	check(not bool(u4.get("t_used", false)), "T4 取消不应记 t_used")
	check(s4.spell_chain.is_empty(), "T4 取消不应入链")
	# 重新发动并真实选择第 1 张手牌。
	check(s4.activate_unit(int(u4["uid"]), 0, {}), "T4b 取消后可再次发动")
	s4.resolve_target_index(0, 0)
	_settle(s4)
	check((s4.ps[0]["hand"] as Array).size() == 1, "T4b 选择后应弃 1 张手牌")
	check((s4.ps[0]["trash"] as Array).has(HAND_A), "T4b 应弃置所选的第 1 张手牌")
	var news4 := _units_with_cid(s4, EKKO, 0)
	check(news4.size() == 1 and not bool((news4[0] as Dictionary).get("exhausted", true)),
		"T4b 选择弃牌后应完成放逐重打并以活跃进场")

	# ---------- 5. AI / 无头路径：自动选最低价值手牌，不卡住 ----------
	var s5: Variant = et_mk("AI")
	s5.side = 1
	s5.phase = "MAIN"
	_fury_runes(s5, 1)
	s5.ps[1]["hand"] = [HAND_A, HAND_B]
	var u5 := _add_ekko(s5, 1)
	var low_i := 0
	var low_v := 1.0e30
	var hand5: Array = s5.ps[1]["hand"]
	for i in range(hand5.size()):
		var v: float = float(s5.ai_discard_value(1, String(hand5[i])))
		if v < low_v:
			low_v = v
			low_i = i
	var expected_drop := String(hand5[low_i])
	var ok5: bool = s5.activate_unit(int(u5["uid"]), 1, {})
	check(ok5, "T5 AI 应能发动主动技")
	check(s5.pending_target.is_empty() and s5.spell_chain.is_empty(),
		"T5 AI 路径不应残留待决或链")
	check((s5.ps[1]["trash"] as Array).has(expected_drop),
		"T5 AI 应弃置最低价值手牌")
	var news5 := _units_with_cid(s5, EKKO, 1)
	check(news5.size() == 1 and int((news5[0] as Dictionary).get("owner", -1)) == 1,
		"T5 AI 应完成放逐重打并保留 owner")

	finish("verify_faq17_ekko")