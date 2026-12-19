extends "res://tests/EffectTestBase.gd"
## 回归：贾克斯「你各处的武装都获得 [灵便]」（sfd-054 / sfd-054a）。
## 覆盖三条路径：
##   1) 手牌装备：本身没有 [灵便] 的 [装配] 装备，在贾克斯光环下打出会询问贴附；
##   2) 响应窗：同一件装备可以被当作 [反应] 牌在响应窗里打出；
##   3) 贴附路径：选定宿主后经结算链真正贴附；也可选择基地不贴附；AI 自动选最强。
## 反向：没有贾克斯 / 只有对手的贾克斯 / 非装备牌都不获得 [灵便]。
## 已知缺口（2026-12-09，不改 scripts）：scripts/BattleSim.gd 的 _enter_gear
## 仍按印刷的 eff.flexible 决定是否贴附，没有走 _gear_is_flexible；因此
## 「贾克斯光环给非灵便装备 -> 打出后真正贴附」的 1e / 3b / 4d 会失败。
## 这些断言保留为回归，等 scripts 修复后应变绿。
## godot --headless --path . --script res://tests/verify_jax_nimble_aura.gd

const JAX := "sfd-054-221"
const JAX_ALT := "sfd-054a-221"
## 多兰之戒：只有 [装配]，本体没有 [灵便]。
const GEAR := "sfd-124-221"
const HOST := "ogn-012-298"
const SPELL := "ogn-045-298"


func mk(ui: bool = true, mode: String = "hotseat") -> Variant:
	var s: Variant = et_mk(mode)
	s.ui_reactions = ui
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	for cid in [JAX, JAX_ALT, GEAR, HOST, SPELL]:
		if s.cards.has(cid):
			(s.cards[cid] as Dictionary)["legal"] = true
	return s


func runes(sim: Variant, n: int, dom: String = "chaos") -> void:
	var out: Array = []
	for i in range(n):
		out.append({"domain": dom, "exhausted": false})
	sim.ps[0]["rune_field"] = out


func drain(sim: Variant) -> void:
	var guard := 0
	while guard < 60:
		guard += 1
		if not sim.pending_counter.is_empty():
			var who := int(sim.pending_counter.get("actor", 0))
			if sim.decline_counter(who):
				continue
			break
		if not sim.spell_chain.is_empty():
			var before: int = int(sim.spell_chain.size())
			sim._resolve_all_chain_now()
			if sim.spell_chain.size() == before and sim.pending_counter.is_empty() \
					and sim.pending_target.is_empty():
				break
			continue
		break


func bf_col(sim: Variant, bf: int) -> int:
	return sim._first_bf_col(bf)


func gear_by_cid(sim: Variant, cid: String) -> Dictionary:
	for g in (sim.gear[0] as Array):
		if String((g as Dictionary).get("cid", "")) == cid:
			return g
	return {}


func run() -> void:
	# ---------- 0 光环判定本身 ----------
	var s0: Variant = mk(true)
	et_add_unit(s0, JAX, 0, bf_col(s0, 0), s0.BF_ROW)
	check(s0._gear_is_flexible(0, GEAR), "0a 贾克斯在场时，本体无 [灵便] 的装备应判为灵便")
	check(not s0._gear_is_flexible(0, SPELL), "0b 非装备牌不应因贾克斯获得 [灵便]")
	check(not s0._gear_is_flexible(1, GEAR), "0c 贾克斯只惠及自己一方")

	var s0b: Variant = mk(true)
	et_add_unit(s0b, JAX_ALT, 0, bf_col(s0b, 0), s0b.BF_ROW)
	check(s0b._gear_is_flexible(0, GEAR), "0d 异画贾克斯同样给予 [灵便]")

	var s0c: Variant = mk(true)
	et_add_unit(s0c, JAX, 1, bf_col(s0c, 0), s0c.BF_ROW)
	check(not s0c._gear_is_flexible(0, GEAR), "0e 对手的贾克斯不应让我的装备获得 [灵便]")

	# ---------- 1 手牌装备：人类选择宿主 → 结算链贴附 ----------
	var s1: Variant = mk(true)
	var jax1 := et_add_unit(s1, JAX, 0, bf_col(s1, 0), s1.BF_ROW)
	var host1 := et_add_unit(s1, HOST, 0, bf_col(s1, 1), s1.BF_ROW)
	runes(s1, 4, "chaos")
	s1.ps[0]["hand"] = [GEAR]
	check(s1.play_card(0, 0), "1a 贾克斯光环下手牌装备应能打出")
	check(String(s1.pending_target.get("kind", "")) == "flexible_target",
		"1b 人类应被询问 [灵便] 贴附目标")
	var opts1: Array = s1.pending_target.get("options", [])
	check(opts1.has(int(host1["uid"])) and opts1.has(-1),
		"1c 目标列表应含友方单位与「不贴附（基地）」")
	var pick1 := opts1.find(int(host1["uid"]))
	check(pick1 >= 0 and s1.resolve_target_index(0, pick1), "1d 选择宿主应成功")
	drain(s1)
	var g1 := gear_by_cid(s1, GEAR)
	check(not g1.is_empty() and int(g1.get("host_uid", -1)) == int(host1["uid"]),
		"1e 经结算链后装备应贴附到所选宿主")
	check(s1.gear_of_unit(int(jax1["uid"])).is_empty(),
		"1f 未选中的贾克斯不应被贴附")

	# ---------- 2 贴附路径：人类选基地 → 装备留在装备区 ----------
	var s2: Variant = mk(true)
	et_add_unit(s2, JAX, 0, bf_col(s2, 0), s2.BF_ROW)
	et_add_unit(s2, HOST, 0, bf_col(s2, 1), s2.BF_ROW)
	runes(s2, 4, "chaos")
	s2.ps[0]["hand"] = [GEAR]
	check(s2.play_card(0, 0), "2a 装备应能打出")
	var opts2: Array = s2.pending_target.get("options", [])
	var base_i := opts2.find(-1)
	check(base_i >= 0 and s2.resolve_target_index(0, base_i), "2b 应能选择基地（不贴附）")
	drain(s2)
	var g2 := gear_by_cid(s2, GEAR)
	check(not g2.is_empty() and int(g2.get("host_uid", -1)) == -1,
		"2c 选择基地后装备留在装备区")
	check(int(s2.gear[0][0].get("host_uid", -1)) == -1, "2d 装备区里的装备仍未被贴附")

	# ---------- 3 AI / 无头：自动贴到最强友方 ----------
	var s3: Variant = mk(false)
	var jax3 := et_add_unit(s3, JAX, 0, bf_col(s3, 0), s3.BF_ROW)  # 5 战力
	var big3 := et_add_dummy(s3, 0, bf_col(s3, 1), s3.BF_ROW, 9)   # 9 战力
	runes(s3, 4, "chaos")
	s3.ps[0]["hand"] = [GEAR]
	check(s3.play_card(0, 0), "3a AI 应能打出装备")
	drain(s3)
	var g3 := gear_by_cid(s3, GEAR)
	check(not g3.is_empty() and int(g3.get("host_uid", -1)) == int(big3["uid"]),
		"3b AI 应自动贴到最强友方")
	check(s3.gear_of_unit(int(jax3["uid"])).is_empty(), "3c AI 不应贴到较弱的贾克斯")

	# ---------- 4 响应窗：贾克斯光环让普通 [装配] 装备可当 [反应] 牌打出 ----------
	var s4: Variant = mk(true)
	et_add_unit(s4, JAX, 0, bf_col(s4, 0), s4.BF_ROW)
	var host4 := et_add_unit(s4, HOST, 0, bf_col(s4, 1), s4.BF_ROW)
	runes(s4, 4, "chaos")
	s4.ps[0]["hand"] = [GEAR]
	# 响应窗（闭环）状态：对手打出链项后轮到我方决策。
	s4.pending_counter = {"actor": 0, "phase": "closed", "cid": "test-spell"}
	check(s4._cycle_react_gear(0, 0, GEAR, s4.cards[GEAR]),
		"4a 有贾克斯时普通装备应在响应窗里作为 [反应] 牌打出")
	check(String(s4.pending_target.get("kind", "")) == "flexible_target",
		"4b 响应窗打出后仍应选择贴附目标")
	var opts4: Array = s4.pending_target.get("options", [])
	var pick4 := opts4.find(int(host4["uid"]))
	check(pick4 >= 0 and s4.resolve_target_index(0, pick4), "4c 响应窗内选择宿主应成功")
	drain(s4)
	var g4 := gear_by_cid(s4, GEAR)
	check(not g4.is_empty() and int(g4.get("host_uid", -1)) == int(host4["uid"]),
		"4d 响应窗打出的装备应正常贴附")
	check((s4.ps[0]["hand"] as Array).is_empty(), "4e 响应窗打出的装备应离开手牌")

	# ---------- 5 反向：没有贾克斯时同一件装备不能当 [反应] 牌 ----------
	var s5: Variant = mk(true)
	et_add_unit(s5, HOST, 0, bf_col(s5, 0), s5.BF_ROW)
	runes(s5, 4, "chaos")
	s5.ps[0]["hand"] = [GEAR]
	s5.pending_counter = {"actor": 0, "phase": "closed", "cid": "test-spell"}
	check(not s5._cycle_react_gear(0, 0, GEAR, s5.cards[GEAR]),
		"5a 无贾克斯时普通装备不应在响应窗里打出")
	check((s5.ps[0]["hand"] as Array).size() == 1, "5b 不应消耗手牌")
	check((s5.ps[0]["rune_field"] as Array).size() == 4, "5c 不应支付费用")

	# ---------- 6 反向：对手贾克斯不替我方的响应窗开 [灵便] ----------
	var s6: Variant = mk(true)
	et_add_unit(s6, JAX, 1, bf_col(s6, 0), s6.BF_ROW)
	et_add_unit(s6, HOST, 0, bf_col(s6, 1), s6.BF_ROW)
	runes(s6, 4, "chaos")
	s6.ps[0]["hand"] = [GEAR]
	s6.pending_counter = {"actor": 0, "phase": "closed", "cid": "test-spell"}
	check(not s6._cycle_react_gear(0, 0, GEAR, s6.cards[GEAR]),
		"6a 对手贾克斯不应让我方普通装备获得 [反应]")

	finish("verify_jax_nimble_aura")