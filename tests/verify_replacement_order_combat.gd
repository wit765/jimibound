extends "res://tests/EffectTestBase.gd"
## FAQ 29：战斗伤害分配步骤中，同一单位同时受到「忍法！气合盾」（prevent_d）
## 与「莲花陷阱」（damage_double）影响时，由受影响单位的控制者选择替换顺序。
##   先护盾：4 点伤害被 7 点护盾完全抵挡 → 0 伤，护盾剩余 3；
##   先翻倍：4 点伤害 → 8 点，护盾抵挡 7 点 → 受 1 伤，护盾无剩余。
## AI / 无头保持旧口径（先护盾），不产生待决。
##
## 同一文件还覆盖 destroy 事件的替换链（规则 372）：
##   战术撤退 / 中娅沙漏 / 腕豪 / 索拉卡 同时可用时，由受影响单位的控制者
##   选择生效顺序（或「不替换」）；AI / 无头仍按旧固定顺序；已应用过的替换
##   不得重复；同批多个单位逐个（下一层）处理。
## godot --headless --path . --script res://tests/verify_replacement_order_combat.gd

const SIM := preload("res://scripts/BattleSim.gd")


func _mk_duel(ai_both: bool = false) -> Dictionary:
	var s: Variant = et_mk("AI" if ai_both else "hotseat")
	s.ui_reactions = not ai_both
	if ai_both:
		s.ai_both_sides = true
	var atk := et_add_dummy(s, 0, 1, s.BF_ROW, 4)
	var def := et_add_dummy(s, 1, 2, s.BF_ROW, 4)
	atk["damage_double"] = true
	atk["prevent_d"] = 7
	return {"sim": s, "atk": atk, "def": def}


func _last_damage(sim: Variant, u: Dictionary) -> int:
	return int((sim.last_combat_damage as Dictionary).get(int(u["uid"]), -1))


## 摧毁事件的多替换场景：战术撤退 + 中娅 + 腕豪 + 索拉卡 同时可用。
func _mk_chain_scene(ai_both: bool = false) -> Dictionary:
	var s: Variant = et_mk("AI" if ai_both else "hotseat")
	s.ui_reactions = not ai_both
	if ai_both:
		s.ai_both_sides = true
	s.legend = {"id": "ogn-310-298", "name": "腕豪", "description": ""}
	s.legend_ready[0] = true
	(s.ps[0]["rune_field"] as Array).clear()
	(s.ps[0]["rune_field"] as Array).append({"domain": "chaos", "exhausted": false})
	# 被摧毁的单位：2[M]，带 [增益]，有战术撤退保护。
	var u := et_add_dummy(s, 0, 1, s.BF_ROW, 2)
	u["gain"] = 1
	u["save_next_death"] = true
	# 索拉卡（sfd-239-221）在同一战场，战力更高 → 可替换此次摧毁。
	var sr := et_add_dummy(s, 0, 1, s.BF_ROW, 5)
	sr["cid"] = "sfd-239-221"
	sr["is_token"] = false
	et_add_gear(s, "ogn-077-298", 0)
	return {"sim": s, "u": u, "sr": sr}


## 只有两个替换（战术撤退 + 中娅）的场景，用于队列/去重断言。
func _mk_chain_min() -> Dictionary:
	var s: Variant = et_mk("hotseat")
	s.ui_reactions = true
	var u := et_add_dummy(s, 0, 1, s.BF_ROW, 3)
	u["save_next_death"] = true
	et_add_gear(s, "ogn-077-298", 0)
	return {"sim": s, "u": u}


func _has_cid(options: Array, needle: String) -> bool:
	for o in options:
		if String(o).find(needle) >= 0:
			return true
	return false


func _idx_cid(options: Array, needle: String) -> int:
	for i in range(options.size()):
		if String(options[i]).find(needle) >= 0:
			return i
	return -1


## 铁男替死 + 战术撤退同时可用 → 替换链里同时列出；选中铁男进入原有选目标窗。
func _mk_morde_chain_scene() -> Dictionary:
	var s: Variant = et_mk("hotseat")
	s.ui_reactions = true
	var m := et_add_dummy(s, 0, 1, s.BF_ROW, 5)
	m["cid"] = "rad-020a-167"
	m["save_next_death"] = true
	var f := et_add_dummy(s, 0, 1, s.BF_ROW, 2)
	return {"sim": s, "m": m, "f": f}


## 鲜血祭坛战场 + 战术撤退同时可用。
func _mk_altar_chain_scene() -> Dictionary:
	var s: Variant = et_mk("hotseat")
	s.ui_reactions = true
	s.bf_cards[0] = {"id": "unl-206-219", "name": "鲜血祭坛"}
	s.bf_cards[1] = {"id": "ogn-284-298", "name": "力量方尖碑"}
	s._combat_active = true
	s._combat_bf = 0
	(s.ps[0]["rune_field"] as Array).clear()
	for i in range(3):
		(s.ps[0]["rune_field"] as Array).append({"domain": "chaos", "exhausted": false})
	var u := et_add_dummy(s, 0, 1, s.BF_ROW, 3)
	u["save_next_death"] = true
	return {"sim": s, "u": u}


## 索拉卡 + 同批两名被摧毁单位。
func _mk_soraka_batch(give_retreat: bool) -> Dictionary:
	var s: Variant = et_mk("hotseat")
	s.ui_reactions = true
	var sr := et_add_dummy(s, 0, 1, s.BF_ROW, 5)
	sr["cid"] = "sfd-239-221"
	var a := et_add_dummy(s, 0, 1, s.BF_ROW, 2)
	var b := et_add_dummy(s, 0, 1, s.BF_ROW, 2)
	if give_retreat:
		a["save_next_death"] = true
		b["save_next_death"] = true
	return {"sim": s, "sr": sr, "a": a, "b": b}


func run() -> void:
	# ---------- 1. 人类：先护盾（选项 0） ----------
	var a: Dictionary = _mk_duel()
	var sim: Variant = a["sim"]
	var atk: Dictionary = a["atk"]
	var def: Dictionary = a["def"]
	sim.showdown(0, 0, true)
	check(not sim.pending_target.is_empty(), "人类应在伤害结算前进入替换顺序选择")
	check(String(sim.pending_target.get("kind", "")) == "replacement_order",
		"待决 kind 应为 replacement_order（实际 %s）" % str(sim.pending_target))
	check(int(sim.pending_target.get("side", -1)) == 0, "应由受影响单位控制者（side 0）选择")
	check(int(sim.pending_target.get("src_uid", -1)) == int(atk["uid"]),
		"待决单位应为同时受两个效果影响的进攻方")
	var opts_a: Array = sim.pending_choice_options(0)
	check(opts_a.size() == 2, "应给出两个替换顺序选项（实际 %d）" % opts_a.size())
	check(sim.pending_choice_apply(0, 0), "选择先护盾应成功")
	check(sim.pending_target.is_empty(), "选择后待决应清空")
	check(_last_damage(sim, atk) == 0, "先护盾：应受 0 伤（实际 %d）" % _last_damage(sim, atk))
	check(int(atk.get("prevent_d", 0)) == 3,
		"先护盾：护盾应剩余 3 点（实际 %d）" % int(atk.get("prevent_d", 0)))
	check(sim.unit_by_id(int(def["uid"])).is_empty(), "防守方应被 4 点伤害摧毁")

	# ---------- 2. 人类：先翻倍（选项 1） ----------
	a = _mk_duel()
	sim = a["sim"]
	atk = a["atk"]
	def = a["def"]
	sim.showdown(0, 0, true)
	check(not sim.pending_target.is_empty(), "第二个场景也应挂起替换顺序选择")
	check(sim.pending_choice_apply(0, 1), "选择先翻倍应成功")
	check(_last_damage(sim, atk) == 1, "先翻倍：应受 1 伤（实际 %d）" % _last_damage(sim, atk))
	check(int(atk.get("prevent_d", 0)) == 0,
		"先翻倍：护盾应耗尽（实际 %d）" % int(atk.get("prevent_d", 0)))
	check(not sim.unit_by_id(int(atk["uid"])).is_empty(), "受 1 伤后 4[M] 单位应存活")
	check(sim.unit_by_id(int(def["uid"])).is_empty(), "防守方应被 4 点伤害摧毁")

	# ---------- 3. AI / 无头：保持旧口径（先护盾，不挂待决） ----------
	a = _mk_duel(true)
	sim = a["sim"]
	atk = a["atk"]
	sim.showdown(0, 0, true)
	check(sim.pending_target.is_empty(), "AI / 无头不应挂替换顺序待决")
	check(_last_damage(sim, atk) == 0,
		"AI / 无头：先护盾 → 应受 0 伤（实际 %d）" % _last_damage(sim, atk))
	check(int(atk.get("prevent_d", 0)) == 3,
		"AI / 无头：护盾应剩余 3 点（实际 %d）" % int(atk.get("prevent_d", 0)))

	# ---------- 4. auto_resolve_target：自动兜底选择先护盾 ----------
	a = _mk_duel()
	sim = a["sim"]
	atk = a["atk"]
	sim.showdown(0, 0, true)
	check(not sim.pending_target.is_empty(), "自动兜底场景应先挂起")
	sim.auto_resolve_target(0)
	check(sim.pending_target.is_empty(), "auto_resolve_target 应清空待决")
	check(_last_damage(sim, atk) == 0,
		"自动兜底：先护盾 → 应受 0 伤（实际 %d）" % _last_damage(sim, atk))
	check(int(atk.get("prevent_d", 0)) == 3,
		"自动兜底：护盾应剩余 3 点（实际 %d）" % int(atk.get("prevent_d", 0)))

	# ---------- 5. 取消待决：按旧口径先护盾并继续战斗（不能卡死） ----------
	a = _mk_duel()
	sim = a["sim"]
	atk = a["atk"]
	sim.showdown(0, 0, true)
	check(not sim.pending_target.is_empty(), "取消场景应先挂起")
	sim.cancel_target(0)
	check(sim.pending_target.is_empty(), "取消待决应清空 pending_target")
	check(_last_damage(sim, atk) == 0,
		"取消待决：按先护盾 → 应受 0 伤（实际 %d）" % _last_damage(sim, atk))
	check(int(atk.get("prevent_d", 0)) == 3,
		"取消待决：护盾应剩余 3 点（实际 %d）" % int(atk.get("prevent_d", 0)))

	# ---------- 6. 摧毁事件的替换链：人类选择「战术撤退」 ----------
	var c1: Dictionary = _mk_chain_scene()
	var s1: Variant = c1["sim"]
	var u1: Dictionary = c1["u"]
	s1.kill_unit(u1)
	check(not s1.pending_target.is_empty(), "多替换同时可用 → 应挂替换链待决")
	check(String(s1.pending_target.get("kind", "")) == "replacement_chain",
		"待决 kind 应为 replacement_chain（实际 %s）" % str(s1.pending_target.get("kind", "")))
	check(s1.pending_replacement_chain.size() == 1, "队列应有 1 条")
	var ropts1: Array = s1.pending_choice_options(0)
	check(ropts1.size() == 5, "四个替换 + 不替换 = 5 个选项（实际 %d）" % ropts1.size())
	check(_has_cid(s1.pending_target.get("options", []), "战术撤退"), "应列出战术撤退")
	check(_has_cid(s1.pending_target.get("options", []), "中娅沙漏"), "应列出中娅沙漏")
	check(_has_cid(s1.pending_target.get("options", []), "腕豪"), "应列出腕豪")
	check(_has_cid(s1.pending_target.get("options", []), "索拉卡"), "应列出索拉卡")
	check(s1.pending_choice_apply(0, 0), "选择战术撤退应成功")
	check(not s1.unit_by_id(int(u1["uid"])).is_empty(), "战术撤退后单位存活")
	check(String(u1.get("loc", "")) == "base", "战术撤退后应召回基地")
	check(bool(u1.get("exhausted", false)), "战术撤退后应休眠")
	check(not bool(u1.get("save_next_death", false)), "战术撤退只能用一次（保护已消耗）")
	check((s1.gear[0] as Array).size() == 1, "选中战术撤退不应消耗中娅")
	check(bool(s1.legend_ready[0]), "选中战术撤退不应休眠腕豪")
	var ids1: Array = []
	for x in s1._replacement_chain_candidates(u1):
		ids1.append(String((x as Dictionary).get("id", "")))
	check(not ids1.has("retreat"), "已应用过的战术撤退不得重复出现")

	# ---------- 7. 人类选择「中娅沙漏」 ----------
	var c2: Dictionary = _mk_chain_scene()
	var s2: Variant = c2["sim"]
	var u2: Dictionary = c2["u"]
	s2.kill_unit(u2)
	check(s2.pending_choice_apply(0, 1), "选择中娅沙漏应成功")
	check(not s2.unit_by_id(int(u2["uid"])).is_empty(), "中娅替换后单位存活")
	check(String(u2.get("loc", "")) == "base", "中娅替换后应召回基地")
	check(bool(u2.get("exhausted", false)), "中娅替换后应休眠")
	check((s2.gear[0] as Array).is_empty(), "中娅替换后应摧毁此装备")
	check(bool(u2.get("save_next_death", false)), "选中中娅不应消耗战术撤退")
	check(bool(s2.legend_ready[0]), "选中中娅不应休眠腕豪")
	var ids2: Array = []
	for x in s2._replacement_chain_candidates(u2):
		ids2.append(String((x as Dictionary).get("id", "")))
	check(not ids2.has("zhonya"), "已应用过的中娅不得重复出现")

	# ---------- 8. 人类选择「不替换」→ 单位被摧毁 ----------
	var c3: Dictionary = _mk_chain_scene()
	var s3: Variant = c3["sim"]
	var u3: Dictionary = c3["u"]
	s3.kill_unit(u3)
	var skip_idx: int = (s3.pending_choice_options(0) as Array).size() - 1
	check(s3.pending_choice_apply(0, skip_idx), "选择「不替换」应成功")
	check(s3.unit_by_id(int(u3["uid"])).is_empty(), "不替换 → 单位应被摧毁")
	check((s3.gear[0] as Array).size() == 1, "不替换不应消耗中娅")
	check(bool(s3.legend_ready[0]), "不替换不应休眠腕豪")
	check(s3.pending_replacement_chain.is_empty(), "不替换后队列应清空")

	# ---------- 9. AI / 无头：按旧固定顺序 → 先战术撤退 ----------
	var c4: Dictionary = _mk_chain_scene(true)
	var s4: Variant = c4["sim"]
	var u4: Dictionary = c4["u"]
	s4.kill_unit(u4)
	check(s4.pending_target.is_empty(), "AI / 无头不应挂替换链待决")
	check(not s4.unit_by_id(int(u4["uid"])).is_empty(), "AI：战术撤退应救下单位")
	check(String(u4.get("loc", "")) == "base", "AI：单位应召回基地")
	check(not bool(u4.get("save_next_death", false)), "AI：优先消耗战术撤退")
	check((s4.gear[0] as Array).size() == 1, "AI：不应消耗中娅")

	# ---------- 10. 取消待决 = 不替换 → 单位被摧毁 ----------
	var c5: Dictionary = _mk_chain_scene()
	var s5: Variant = c5["sim"]
	var u5: Dictionary = c5["u"]
	s5.kill_unit(u5)
	s5.cancel_target(0)
	check(s5.pending_target.is_empty(), "取消替换链应清空待决")
	check(s5.unit_by_id(int(u5["uid"])).is_empty(), "取消 = 不替换 → 单位被摧毁")
	check(s5.pending_replacement_chain.is_empty(), "取消后队列应清空")

	# ---------- 11. 同批两名单位 → 选完一个自动继续下一层 ----------
	var c6: Dictionary = _mk_chain_min()
	var s6: Variant = c6["sim"]
	var a6 := et_add_dummy(s6, 0, 1, s6.BF_ROW, 3)
	a6["save_next_death"] = true
	var b6: Dictionary = c6["u"]
	s6.kill_unit(a6)
	s6.kill_unit(b6)
	check(s6.pending_replacement_chain.size() == 2, "两名同批单位 → 队列 2 条")
	check(int(s6.pending_target.get("src_uid", -1)) == int(a6["uid"]),
		"先挂第一条（a）")
	check(s6.pending_choice_apply(0, s6.pending_choice_options(0).size() - 1),
		"a 选择不替换")
	check(int(s6.pending_target.get("src_uid", -1)) == int(b6["uid"]),
		"a 结算后应自动继续 b 的替换链（下一层）")
	check(s6.pending_choice_apply(0, 1), "b 选择中娅沙漏")
	check(s6.unit_by_id(int(a6["uid"])).is_empty(), "a 被摧毁")
	check(not s6.unit_by_id(int(b6["uid"])).is_empty(), "b 被中娅救下")
	check((s6.gear[0] as Array).is_empty(), "中娅装备已消耗")
	check(s6.pending_replacement_chain.is_empty(), "队列清空")

	# ---------- 12. 莫德凯撒替死作为链选项：选中后进入原有选目标窗 ----------
	var c7: Dictionary = _mk_morde_chain_scene()
	var s7: Variant = c7["sim"]
	var m7: Dictionary = c7["m"]
	var f7: Dictionary = c7["f"]
	s7.kill_unit(m7)
	check(String(s7.pending_target.get("kind", "")) == "replacement_chain",
		"铁男 + 战术撤退 → 应挂替换链")
	var o7: Array = s7.pending_target.get("options", [])
	check(_has_cid(o7, "莫德凯撒替死"), "替换链应列出莫德凯撒替死")
	check(_has_cid(o7, "战术撤退"), "替换链应仍列出战术撤退")
	var mi7 := _idx_cid(o7, "莫德凯撒替死")
	check(mi7 >= 0 and s7.pending_choice_apply(0, mi7), "选中莫德凯撒替死应成功")
	check(String(s7.pending_target.get("kind", "")) == "morde_replace_pick",
		"选中铁男后应进入原有「选替死友方」窗口")
	check(s7.pending_target_candidates(0).size() == 1, "替死候选应只有那名友方")
	check(s7.resolve_target(0, int(f7["uid"])), "选择替死友方应成功")
	check(s7.unit_by_id(int(f7["uid"])).is_empty(), "被选友方应被摧毁")
	check(not s7.unit_by_id(int(m7["uid"])).is_empty(), "铁男应存活")
	check(String(m7.get("loc", "")) == "base", "铁男替死后应召回基地")
	check(bool(m7.get("exhausted", false)), "铁男替死后应休眠")
	check(bool(m7.get("save_next_death", false)),
		"选中铁男替死不应消耗战术撤退")

	# ---------- 13. 链内选中铁男后取消选目标 = 不发动 → 铁男被摧毁 ----------
	var c8: Dictionary = _mk_morde_chain_scene()
	var s8: Variant = c8["sim"]
	var m8: Dictionary = c8["m"]
	var f8: Dictionary = c8["f"]
	s8.kill_unit(m8)
	var o8: Array = s8.pending_target.get("options", [])
	var mi8 := _idx_cid(o8, "莫德凯撒替死")
	check(mi8 >= 0 and s8.pending_choice_apply(0, mi8), "选中铁男替死应成功")
	s8.cancel_target(0)
	check(s8.pending_target.is_empty(), "取消选目标后不应残留待决")
	check(s8.unit_by_id(int(m8["uid"])).is_empty(), "取消 = 不发动机铁男被摧毁")
	check(not s8.unit_by_id(int(f8["uid"])).is_empty(), "友方不应被误杀")

	# ---------- 14. 鲜血祭坛作为链选项：自动付费，选中后免摧毁 ----------
	var c9: Dictionary = _mk_altar_chain_scene()
	var s9: Variant = c9["sim"]
	var u9: Dictionary = c9["u"]
	var runes9 := (s9.ps[0]["rune_field"] as Array).size()
	s9.kill_unit(u9)
	check(String(s9.pending_target.get("kind", "")) == "replacement_chain",
		"鲜血祭坛 + 战术撤退 → 应挂替换链")
	var o9: Array = s9.pending_target.get("options", [])
	check(_has_cid(o9, "鲜血祭坛"), "替换链应列出鲜血祭坛")
	var bi9 := _idx_cid(o9, "鲜血祭坛")
	check(bi9 >= 0 and s9.pending_choice_apply(0, bi9), "选中鲜血祭坛应成功")
	check(not s9.unit_by_id(int(u9["uid"])).is_empty(), "鲜血祭坛应救下单位")
	check(String(u9.get("loc", "")) == "base", "鲜血祭坛应召回基地")
	check(bool(u9.get("exhausted", false)), "鲜血祭坛应休眠")
	check((s9.ps[0]["rune_field"] as Array).size() == runes9 - 3,
		"鲜血祭坛应自动支付 [A][A][A]（实际剩余 %d）"
			% (s9.ps[0]["rune_field"] as Array).size())

	# ---------- 15. 只有鲜血祭坛时保持自动付费（不弹顺序） ----------
	var s10: Variant = et_mk("hotseat")
	s10.ui_reactions = true
	s10.bf_cards[0] = {"id": "unl-206-219", "name": "鲜血祭坛"}
	s10.bf_cards[1] = {"id": "ogn-284-298", "name": "力量方尖碑"}
	s10._combat_active = true
	s10._combat_bf = 0
	for i in range(3):
		(s10.ps[0]["rune_field"] as Array).append({"domain": "chaos", "exhausted": false})
	var u10 := et_add_dummy(s10, 0, 1, s10.BF_ROW, 3)
	s10.kill_unit(u10)
	check(s10.pending_target.is_empty(), "只有鲜血祭坛时不应弹顺序待决")
	check(not s10.unit_by_id(int(u10["uid"])).is_empty(), "鲜血祭坛应自动救下单位")
	check(String(u10.get("loc", "")) == "base", "自动付费后应召回基地")

	# ---------- 16. 373.2 同批索拉卡只救一次（自动路径） ----------
	var c11: Dictionary = _mk_soraka_batch(false)
	var s11: Variant = c11["sim"]
	var a11: Dictionary = c11["a"]
	var b11: Dictionary = c11["b"]
	s11._kill_units_together([a11, b11])
	check(not s11.unit_by_id(int(a11["uid"])).is_empty(), "同批第 1 个单位应被索拉卡救下")
	check(String(a11.get("loc", "")) == "base", "第 1 个单位应召回基地")
	check(s11.unit_by_id(int(b11["uid"])).is_empty(),
		"同批第 2 个单位不应再被同一名索拉卡救（373.2）")

	# ---------- 17. 373.2 同批链项共享已用集合：第二名不列出索拉卡 ----------
	var c12: Dictionary = _mk_soraka_batch(true)
	var s12: Variant = c12["sim"]
	var a12: Dictionary = c12["a"]
	var b12: Dictionary = c12["b"]
	s12._kill_units_together([a12, b12])
	check(s12.pending_replacement_chain.size() == 2, "两名单位应各挂一条替换链")
	check(int(s12.pending_target.get("src_uid", -1)) == int(a12["uid"]), "先挂 a")
	var ai12 := _idx_cid(s12.pending_target.get("options", []), "索拉卡")
	check(ai12 >= 0 and s12.pending_choice_apply(0, ai12), "a 选中索拉卡")
	check(not s12.unit_by_id(int(a12["uid"])).is_empty(), "a 被索拉卡救下")
	check(int(s12.pending_target.get("src_uid", -1)) == int(b12["uid"]),
		"a 结算后应自动继续 b 的替换链")
	var o12: Array = s12.pending_target.get("options", [])
	check(not _has_cid(o12, "索拉卡"), "同批 b 不应再列出同一名索拉卡")
	check(_has_cid(o12, "战术撤退"), "b 仍可列出战术撤退")
	check(s12.pending_choice_apply(0, _idx_cid(o12, "战术撤退")), "b 选中战术撤退")
	check(not s12.unit_by_id(int(b12["uid"])).is_empty(), "b 被战术撤退救下")
	check(String(b12.get("loc", "")) == "base", "b 应召回基地")

	# ---------- 18. 373.2 跨批次可再次使用同一名索拉卡 ----------
	var c13: Dictionary = _mk_soraka_batch(false)
	var s13: Variant = c13["sim"]
	var a13: Dictionary = c13["a"]
	var b13: Dictionary = c13["b"]
	s13._kill_units_together([a13, b13])
	var d13 := et_add_dummy(s13, 0, 1, s13.BF_ROW, 2)
	s13.kill_unit(d13)
	check(not s13.unit_by_id(int(d13["uid"])).is_empty(),
		"新批次里索拉卡应可再次发动（跨批不共享已用集合）")
	check(String(d13.get("loc", "")) == "base", "新批次单位应召回基地")

	finish("verify_replacement_order_combat")