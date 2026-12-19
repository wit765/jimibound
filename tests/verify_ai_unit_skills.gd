extends "res://tests/EffectTestBase.gd"
## 单位 [T] 主动技进入 AI 主阶段动作空间与决策（2026-12-10）。
##   · 可支付时 enumerate_actions 含艾克技能；无手牌 / 横置 / 费用不足 / 非 MAIN 不含；
##   · apply_action 能真正完成技能（AI 弃最低价值手牌 → 放逐重打、保留 owner）；
##   · 多技能单位（烈娜塔）两个技能都能枚举，DI 动作特征可区分且顺序稳定；
##   · 重复 enumerate 顺序稳定；
##   · AI 自对弈不卡死。
## godot --headless --path <worktree> --script res://tests/verify_ai_unit_skills.gd

const DI := preload("res://scripts/DecisionInterface.gd")

const EKKO := "rad-021-167"
const RENATA := "sfd-088-221"
const HAND_A := "ogn-004-298"
const HAND_B := "ogn-005-298"


func _runes(sim: Variant, side: int, domain: String, n: int) -> void:
	var rf: Array = []
	for _i in range(n):
		rf.append({"domain": domain, "exhausted": false})
	sim.ps[side]["rune_field"] = rf


func _skill_actions(sim: Variant, side: int, uid: int = -1) -> Array:
	var out: Array = []
	for a_v in sim.enumerate_actions(side):
		var a: Dictionary = a_v
		if String(a.get("type", "")) != "unit_skill":
			continue
		if uid >= 0 and int(a.get("uid", -1)) != uid:
			continue
		out.append(a)
	return out


func _skill_key(a: Dictionary) -> String:
	var sk := a.get("skill", {}) as Dictionary
	return "%d|%s|%s|%s" % [int(a.get("uid", -1)),
		String(sk.get("source_cid", "")), String(sk.get("op", "")),
		str(sk.get("n", ""))]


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


func _ekko_sim() -> Variant:
	var s: Variant = et_mk()
	_runes(s, 0, "fury", 2)
	s.ps[0]["hand"] = [HAND_A, HAND_B]
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	return s


func run() -> void:
	# ---------- 1. 可支付：艾克技能出现在枚举里 ----------
	var s1: Variant = _ekko_sim()
	var u1: Dictionary = et_add_unit(s1, EKKO, 0,
		s1._first_deploy_col(0), s1.DEPLOY[0])
	var uid1 := int(u1["uid"])
	var sk1 := _skill_actions(s1, 0, uid1)
	check(sk1.size() == 1, "1a 付得起时应枚举艾克 [T]（实际 %d）" % sk1.size())
	if sk1.size() == 1:
		var skd := (sk1[0] as Dictionary).get("skill", {}) as Dictionary
		check(String(skd.get("op", "")) == "ekko_recall",
			"1b 枚举到的应是 ekko_recall（实际 %s）" % String(skd.get("op", "")))

	# ---------- 2. 无手牌 / 横置 / 费用不足 / 非 MAIN：都不列 ----------
	s1.ps[0]["hand"] = []
	check(_skill_actions(s1, 0, uid1).is_empty(), "2a 无手牌时不应列艾克技能")
	s1.ps[0]["hand"] = [HAND_A, HAND_B]
	u1["exhausted"] = true
	check(_skill_actions(s1, 0, uid1).is_empty(), "2b 已横置时不应列艾克技能")
	u1["exhausted"] = false
	s1.ps[0]["rune_field"] = []
	check(_skill_actions(s1, 0, uid1).is_empty(), "2c 费用不足时不应列艾克技能")
	_runes(s1, 0, "fury", 2)
	s1.phase = "COMBAT"
	check(_skill_actions(s1, 0, uid1).is_empty(), "2d 非 MAIN 阶段不应列艾克技能")
	s1.phase = "MAIN"

	# ---------- 3. apply_action 能真正完成技能 ----------
	var s3: Variant = _ekko_sim()
	var u3: Dictionary = et_add_unit(s3, EKKO, 0,
		s3._first_deploy_col(0), s3.DEPLOY[0])
	var uid3 := int(u3["uid"])
	var act3 := _skill_actions(s3, 0, uid3)
	check(act3.size() == 1, "3a 技能候选应唯一")
	if act3.size() == 1:
		var hand_before: int = (s3.ps[0]["hand"] as Array).size()
		var kind: String = s3.apply_action(act3[0] as Dictionary)
		check(kind == "unit_skill", "3b apply_action 应返回 unit_skill（实际 %s）" % kind)
		_settle(s3)
		check(s3.unit_by_id(uid3).is_empty(), "3c 旧艾克实例应被放逐")
		var news: Array = []
		for au in s3.units:
			if String((au as Dictionary).get("cid", "")) == EKKO \
					and int((au as Dictionary)["side"]) == 0:
				news.append(au)
		check(news.size() == 1, "3d 应生成 1 个新艾克实例")
		if news.size() == 1:
			var nu: Dictionary = news[0]
			check(int(nu.get("owner", -1)) == 0, "3e 新实例应保留 owner")
			check(not bool(nu.get("exhausted", true)), "3f 新实例应以活跃状态进场")
		check((s3.ps[0]["hand"] as Array).size() == hand_before - 1,
			"3g AI 应弃置 1 张手牌作为费用")

	# ---------- 4. 多技能单位：两个技能都枚举且 DI 特征可区分 ----------
	var s4: Variant = et_mk()
	_runes(s4, 0, "mind", 6)
	s4.phase = "MAIN"
	s4.side = 0
	var u4: Dictionary = et_add_unit(s4, RENATA, 0, 2, s4.BF_ROW)
	var uid4 := int(u4["uid"])
	var ren := _skill_actions(s4, 0, uid4)
	check(ren.size() == 2, "4a 烈娜塔应枚举抽牌 + 得分两个技能（实际 %d）" % ren.size())
	if ren.size() == 2:
		var ops := [_skill_key(ren[0] as Dictionary), _skill_key(ren[1] as Dictionary)]
		check(ops[0] != ops[1], "4b 两个技能的身份应不同")
		var av0: PackedFloat32Array = DI._action_vec(s4, 0, ren[0] as Dictionary)
		var av1: PackedFloat32Array = DI._action_vec(s4, 0, ren[1] as Dictionary)
		check(av0.size() == DI.ACTION_DIM and av1.size() == DI.ACTION_DIM,
			"4c unit_skill 动作向量长度应等于 ACTION_DIM")
		var diff := false
		for i in range(DI.ACTION_DIM):
			if not is_equal_approx(av0[i], av1[i]):
				diff = true
				break
		check(diff, "4d 同单位多技能的动作特征必须可区分")
		check(is_equal_approx(av0[13], clampf(float(uid4 + 1) / 256.0, 0.001, 1.0)),
			"4e 动作特征应写入 uid")
		# 启发式也要真正评估并选技能，而不是只把候选放进枚举。
		var ai_pick: Dictionary = s4._ai_unit_skill_action(0)
		check(String(ai_pick.get("type", "")) == "unit_skill",
			"4f 高收益技能应被启发式选中")
		check(int(ai_pick.get("uid", -1)) == uid4, "4g 启发式应选择烈娜塔的技能")
		# 清空手牌：没有可铺的单位时，主阶段决策才会走到技能步骤
		# （设计上技能排在「有可铺单位先铺场」之后，不抢发育）。
		s4.ps[0]["hand"] = []
		var plan4: Dictionary = s4.plan_action(0)
		check(String(plan4.get("type", "")) == "unit_skill",
			"4h 主阶段决策应真正返回 unit_skill（实际 %s）" % String(plan4.get("type", "")))

	# ---------- 5. 重复 enumerate 顺序稳定 ----------
	var s5: Variant = _ekko_sim()
	et_add_unit(s5, EKKO, 0, s5._first_deploy_col(0), s5.DEPLOY[0])
	var keys_a: Array = []
	for a_v in s5.enumerate_actions(0):
		var a: Dictionary = a_v
		if String(a.get("type", "")) == "unit_skill":
			keys_a.append(_skill_key(a))
		else:
			keys_a.append("%s|%d|%d" % [String(a.get("type", "")),
				int(a.get("hi", -1)), int(a.get("uid", -1))])
	var keys_b: Array = []
	for a_v2 in s5.enumerate_actions(0):
		var a2: Dictionary = a_v2
		if String(a2.get("type", "")) == "unit_skill":
			keys_b.append(_skill_key(a2))
		else:
			keys_b.append("%s|%d|%d" % [String(a2.get("type", "")),
				int(a2.get("hi", -1)), int(a2.get("uid", -1))])
	check(keys_a == keys_b, "5 同一局面重复 enumerate 顺序应稳定")

	# ---------- 6. AI 自对弈不卡死 ----------
	var g: Variant = ET_SIM.new(ET_CARDDB.bundle_of("ALL"), 20261210)
	g.ui_reactions = false
	g.ai_both_sides = true
	var r: Dictionary = g.run_game(8)
	check(int(r.get("guard", 9999)) < 8 * 40,
		"6 AI 自对弈不应卡死（guard=%d）" % int(r.get("guard", 9999)))
	check(int(g.winner) != -1 or int(g.turn) >= 8,
		"6b 自对弈应正常推进（turn=%d winner=%d）" % [int(g.turn), int(g.winner)])

	finish("verify_ai_unit_skills")