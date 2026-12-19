extends "res://tests/EffectTestBase.gd"
## FAQ 50（VEN）：「世界之壳 亥宿」——只要本次法术/技能的至少一个目标位于亥宿，
## 为该法术支付费用期间无视**所有**目标的全部 [法盾]，且只限该次施放。
## 用艾卡西亚暴雨（ogn-248，六段相同伤害）验证：
##   1) 选中亥宿单位后，再选带 [法盾] 的艾瑞莉娅 5 次，无需支付任何法盾；
##   2) 目标集合里没有亥宿时，[法盾] 照常要求支付（付不起则取消施放）。
## godot --headless --path . --script res://tests/verify_world_shell_global.gd

const RAIN := "ogn-248-298"
const IRELIA := "sfd-225-star-221"   # [法盾1]
const HEISHO := "ven-158-166"
const RAD := "rad-003-167"           # 比港追捕者：rad_damage_multi（最多两名）
const ELDER := "unl-118-219"         # 远古巨龙：each_location_damage


func _mk(heisho: bool) -> Variant:
	var sim: Variant = et_mk()
	sim.phase = "MAIN"
	sim.side = 0
	sim.winner = -1
	sim.ui_reactions = true
	sim.prechain_spells_ui = true
	sim.mode = "hotseat"
	# 只支付卡牌本身的 7 法力 + 3 符能，付完后没有多余符能付法盾。
	sim.mana_pool[0] = 7
	sim.power_pool[0] = {"any": 3}
	sim.ps[0]["rune_field"] = []
	sim.ps[0]["hand"] = [RAIN]
	# 战场 0 = 世界之壳 亥宿（或一处普通战场作为对照）。
	sim.bf_cards[0] = {"id": HEISHO if heisho else "ogn-262-298"}
	sim.bf_grass[0] = false
	return sim


func _pick(sim: Variant, uid: int) -> void:
	sim.resolve_target(0, uid)


func run() -> void:
	# ---- A. 亥宿在目标集合里 → 全局无视法盾 ----
	var sim: Variant = _mk(true)
	var shell_u := et_add_dummy(sim, 1, 0, sim.BF_ROW, 2)
	var irelia := et_add_unit(sim, IRELIA, 1,
		sim._first_deploy_col(1), sim.DEPLOY[1])
	sim.recompute_control()
	check(sim.play_spell(0), "A1 艾卡西亚暴雨应能打出")
	check(String(sim.pending_target.get("kind", "")) == "spell_damage_multi",
		"A2 六段相同伤害应在打出时一次选完目标（实际 %s）" %
		String(sim.pending_target.get("kind", "")))
	check(int(sim.pending_target.get("shots", 0)) == 6, "A3 应一次性选 6 个目标")
	# 先选亥宿单位一次，再选艾瑞莉娅五次。
	_pick(sim, int(shell_u["uid"]))
	for _i in range(5):
		_pick(sim, int(irelia["uid"]))
	check(sim.pending_target.is_empty(), "A4 选满 6 次后应进入结算链")
	check((sim.power_pool[0] as Dictionary).is_empty(),
		"A5 卡牌费用已付完；若支付法盾会因符能不足失败（实际 power_pool=%s）" %
		str(sim.power_pool[0]))
	check(int(sim.mana_pool[0]) == 0, "A6 卡牌 7 法力应已支付")
	var irelia_live: Dictionary = sim.unit_by_id(int(irelia["uid"]))
	check(sim.spell_shield_cost(irelia_live) == 1,
		"A7 施放结束后艾瑞莉娅的 [法盾] 应恢复生效（仅该次施放无视）")
	check(not sim._cast_shield_ignore, "A8 亥宿的全局无视标记应在收尾后清除")
	check(sim.spell_chain.size() == 1,
		"A9 法术应已进入结算链（未被法盾门禁取消）")

	# ---- B. 目标集合里没有亥宿 → 法盾照常支付；付不起则取消施放并退款 ----
	var sim2: Variant = _mk(false)
	var irelia2 := et_add_unit(sim2, IRELIA, 1,
		sim2._first_deploy_col(1), sim2.DEPLOY[1])
	sim2.recompute_control()
	check(sim2.play_spell(0), "B1 对照局艾卡西亚暴雨应能打出")
	for _j in range(6):
		_pick(sim2, int(irelia2["uid"]))
	check(sim2.spell_chain.is_empty(), "B2 付不起 [法盾] 时应取消整次施放")
	check(sim2.pending_target.is_empty(), "B3 取消后不应残留待选目标")
	check((sim2.ps[0]["hand"] as Array).has(RAIN),
		"B4 取消施放后卡牌应回到手牌")
	check(int(sim2.mana_pool[0]) == 7,
		"B5 取消施放应返还 7 法力（实际 %d）" % int(sim2.mana_pool[0]))
	check(int((sim2.power_pool[0] as Dictionary).get("any", 0)) == 3,
		"B6 取消施放应返还 3 符能")

	# ---- C. rad_damage_multi：目标集合含亥宿 → 法盾延后统一结算并全局无视 ----
	var sim3: Variant = _mk(true)
	sim3.power_pool[0] = {}
	sim3.ps[0]["rune_field"] = []
	var shell3 := et_add_dummy(sim3, 1, 0, sim3.BF_ROW, 2)
	var irelia3 := et_add_unit(sim3, IRELIA, 1, 5, sim3.BF_ROW)
	sim3.recompute_control()
	var spec3: Dictionary = sim3._prechain_spec_for_ops(
		[{"op": "rad_damage", "n": 1, "shots": 2, "scope": "any", "optional": true}], RAD)
	check(String(spec3.get("kind", "")) == "rad_damage_multi",
		"C1 比港追捕者应生成 rad_damage_multi（实际 %s）" % String(spec3.get("kind", "")))
	var pt3: Dictionary = (spec3.get("pt", {}) as Dictionary).duplicate(true)
	pt3["side"] = 0
	pt3["kind"] = String(spec3.get("kind", ""))
	pt3["cid"] = RAD
	pt3["prechain"] = true
	pt3["prechain_extra"] = (spec3.get("extra", {}) as Dictionary).duplicate(true)
	sim3.pending_target = pt3
	var shield_paid3: int = int(sim3.stat_shield_pays)
	sim3.resolve_target(0, int(shell3["uid"]))
	sim3.resolve_target(0, int(irelia3["uid"]))
	check(sim3.pending_target.is_empty(), "C2 选满后应结束 rad_damage_multi 待选")
	check(int(sim3.stat_shield_pays) == shield_paid3,
		"C3 亥宿在目标集合里 → 不应为艾瑞莉娅支付 [法盾]（实际多付 %d）" %
			(int(sim3.stat_shield_pays) - shield_paid3))
	check((sim3.power_pool[0] as Dictionary).is_empty(),
		"C4 不应消耗任何符能付 [法盾]（实际 %s）" % str(sim3.power_pool[0]))

	# ---- D. each_location_damage：同一目标集合里含亥宿 → 逐位置伤害也全局无视 ----
	var sim4: Variant = _mk(true)
	sim4.power_pool[0] = {}
	sim4.ps[0]["rune_field"] = []
	var dragon4 := et_add_unit(sim4, ELDER, 0, 0, sim4.DEPLOY[0])
	var shell4 := et_add_dummy(sim4, 1, 0, sim4.BF_ROW, 2)
	var irelia4 := et_add_unit(sim4, IRELIA, 1, 5, sim4.BF_ROW)
	sim4.recompute_control()
	sim4._prechain_kind = "each_location_damage"
	sim4._prechain_extra = {"chosen": [
		{"uid": int(shell4["uid"]), "loc": 0},
		{"uid": int(irelia4["uid"]), "loc": 1},
	]}
	sim4._prechain_consumed = false
	var shield_paid4: int = int(sim4.stat_shield_pays)
	sim4.apply_on_play(0, sim4.cards.get(ELDER, {}), int(dragon4["uid"]), true)
	check(sim4.unit_by_id(int(irelia4["uid"])).is_empty(),
		"D1 亥宿在目标集合里 → 艾瑞莉娅的 [法盾] 应被无视并受到致命伤害")
	check(int(sim4.stat_shield_pays) == shield_paid4,
		"D2 逐位置伤害不应为任何目标支付 [法盾]（实际多付 %d）" %
			(int(sim4.stat_shield_pays) - shield_paid4))

	finish("verify_world_shell_global")