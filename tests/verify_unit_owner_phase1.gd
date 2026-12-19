extends "res://tests/EffectTestBase.gd"
## FAQ 17 owner 模型 Phase 1 回归：
##   * unit_owner 对旧对象（无 owner 字段）兜底为 side；
##   * 永久夺取 / 临时夺取首次盖章 owner，已有 owner 不覆盖；
##   * 被夺单位离场：摧毁 → owner 废牌堆、放逐 → owner 放逐区、
##     弹回 / 返回手牌 → owner 手牌；
##   * 普通（未被夺）单位行为不变。
## godot --headless --path <worktree> --script res://tests/verify_unit_owner_phase1.gd

const OGN_PERM_STEAL := "ogn-203-298"   # 据为己有（永久夺取）
const SFD_TEMP_STEAL := "sfd-202-221"   # 恶意收购（临时夺取）
const UNIT_CID := "ogn-001-298"


## 在敌方战场放一名单位并对其使用「据为己有」，返回夺取后的单位字典。
func _perm_steal(sim: Variant, cid: String = UNIT_CID) -> Dictionary:
	var u := et_add_unit(sim, cid, 1, 2, sim.BF_ROW)
	sim._do_target(0, "steal", -1, int(u["uid"]),
		{"src_cid": OGN_PERM_STEAL, "spell": true})
	return sim.unit_by_id(int(u["uid"]))


func run() -> void:
	# ---------- 1. accessor：旧对象无 owner → side ----------
	var s1: Variant = et_mk()
	var u1 := et_add_unit(s1, UNIT_CID, 1, 2, s1.BF_ROW)
	check(not u1.has("owner"), "T1 旧对象不应凭空带 owner 字段")
	check(s1.unit_owner(u1) == 1, "T1 无 owner 的旧对象应兜底 unit_owner == side")

	var old_snap := {"uid": 999, "cid": UNIT_CID, "side": 0}
	check(s1.unit_owner(old_snap) == 0, "T1b 旧快照单位（无 owner）unit_owner 应等于 side")

	# ---------- 2. 永久夺取：首次盖章 owner，控制权变 side ----------
	var s2: Variant = et_mk()
	var u2 := _perm_steal(s2)
	check(int(u2["side"]) == 0, "T2 据为己有后 side 应变为夺取者")
	check(int(u2.get("owner", -1)) == 1, "T2 首次夺取应盖 owner = 原所属者")
	check(s2.unit_owner(u2) == 1, "T2 unit_owner 应保持原所属者")

	# 再次被另一方夺取：已有 owner 不覆盖。（先放回战场，夺取只对战场单位生效）
	s2.place_unit(u2, "bf0")
	s2._do_target(1, "steal", -1, int(u2["uid"]),
		{"src_cid": OGN_PERM_STEAL, "spell": true})
	check(int(u2["side"]) == 1, "T2b 二次夺取后 side 应变为新控制者")
	check(int(u2.get("owner", -1)) == 1, "T2b 二次夺取不应覆盖已有 owner")

	# ---------- 3. 被夺单位离场路由 ----------
	# 3a 摧毁 → owner 废牌堆
	var s3: Variant = et_mk()
	var u3 := _perm_steal(s3)
	s3.kill_unit(u3)
	check((s3.ps[1]["trash"] as Array).has(UNIT_CID), "T3a 被夺单位摧毁应进 owner 废牌堆")
	check(not (s3.ps[0]["trash"] as Array).has(UNIT_CID), "T3a 被夺单位不应进控制者废牌堆")

	# 3b 放逐 → owner 放逐区
	var s4: Variant = et_mk()
	var u4 := _perm_steal(s4)
	s4._banish_unit(u4)
	check((s4.banished[1] as Array).has(UNIT_CID), "T3b 被夺单位放逐应进 owner 放逐区")
	check(not (s4.banished[0] as Array).has(UNIT_CID), "T3b 被夺单位不应进控制者放逐区")

	# 3c 弹回手牌 → owner 手牌
	var s5: Variant = et_mk()
	var u5 := _perm_steal(s5)
	s5._bounce_to_hand(u5)
	check((s5.ps[1]["hand"] as Array).has(UNIT_CID), "T3c 被夺单位弹回应进 owner 手牌")
	check(not (s5.ps[0]["hand"] as Array).has(UNIT_CID), "T3c 被夺单位不应进控制者手牌")

	# 3d 返回手牌（回收）→ owner 手牌
	var s6: Variant = et_mk()
	var u6 := _perm_steal(s6)
	s6._return_unit_to_hand(u6)
	check((s6.ps[1]["hand"] as Array).has(UNIT_CID), "T3d 被夺单位返回手牌应进 owner 手牌")
	check(not (s6.ps[0]["hand"] as Array).has(UNIT_CID), "T3d 被夺单位不应进控制者手牌")

	# ---------- 4. 临时夺取：盖 owner，且离场按 owner 路由 ----------
	var s7: Variant = et_mk()
	var u7 := et_add_unit(s7, UNIT_CID, 1, 2, s7.BF_ROW)
	s7._do_target(0, "steal_temp", -1, int(u7["uid"]),
		{"src_cid": SFD_TEMP_STEAL, "spell": true})
	check(int(u7["side"]) == 0, "T4 临时夺取后 side 应变为夺取者")
	check(int(u7.get("owner", -1)) == 1, "T4 临时夺取应盖 owner = 原所属者")
	s7.kill_unit(u7)
	check((s7.ps[1]["trash"] as Array).has(UNIT_CID), "T4 临时被夺单位摧毁应进 owner 废牌堆")

	# ---------- 5. 普通单位对照：行为不变（owner == side） ----------
	var s8: Variant = et_mk()
	var u8 := et_add_unit(s8, UNIT_CID, 0, 3, s8.BF_ROW)
	check(s8.unit_owner(u8) == 0, "T5 普通单位 unit_owner == side")
	s8.kill_unit(u8)
	check((s8.ps[0]["trash"] as Array).has(UNIT_CID), "T5 普通单位摧毁进控制者废牌堆")

	var s9: Variant = et_mk()
	var u9 := et_add_unit(s9, UNIT_CID, 0, 3, s9.BF_ROW)
	s9._banish_unit(u9)
	check((s9.banished[0] as Array).has(UNIT_CID), "T5b 普通单位放逐进控制者放逐区")

	var s10: Variant = et_mk()
	var u10 := et_add_unit(s10, UNIT_CID, 0, 3, s10.BF_ROW)
	s10._bounce_to_hand(u10)
	check((s10.ps[0]["hand"] as Array).has(UNIT_CID), "T5c 普通单位弹回进控制者手牌")

	finish("verify_unit_owner_phase1")