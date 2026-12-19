extends "res://tests/EffectTestBase.gd"
## 战斗伤害交互分配（人类侧）回归：
##   1. 人类战力不足以杀光全部目标时，暂停并让人类点选分配顺序；
##   2. 选完后按所选顺序分配伤害（可决定杀谁）；
##   3. [壁垒] 必须先承担伤害，[后排] 必须最后承担。
## godot --headless --path . --script res://tests/verify_damage_assignment.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")



func mk() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("ALL"), 20261120)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "AI"
	s.ui_reactions = true
	s.prechain_spells_ui = true
	s.damage_assign_ui = true
	s.domain_identity = ["fury", "calm", "mind", "body", "chaos", "order"]
	s.legend = {"id": "test-leg", "name": "测试传奇", "description": ""}
	s.legend_effect = ""
	return s


func add_unit(sim, cid: String, side: int, col: int, row: int, might: int) -> Dictionary:
	var c: Dictionary = sim.cards.get(cid, {}).duplicate(true)
	c["might"] = might
	var u := {"uid": sim.uid_seq, "cid": cid, "side": side, "col": col, "row": row,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": c, "empowered": 0}
	sim.uid_seq += 1
	sim.units.append(u)
	return u


func run() -> void:
	# ---------- 1. 人类 4 伤 vs 两名 3[S] 守军：暂停并可选杀谁 ----------
	var sim = mk()
	var a := add_unit(sim, "ogn-011-298", 0, 1, sim.BF_ROW, 2)
	var b := add_unit(sim, "ogn-011-298", 0, 2, sim.BF_ROW, 2)
	var d1 := add_unit(sim, "ogn-003-298", 1, 0, sim.BF_ROW, 3)
	var d2 := add_unit(sim, "ogn-003-298", 1, 2, sim.BF_ROW, 3)
	sim.showdown(0, 0, true)
	check(not sim.pending_damage.is_empty(),
		"人类伤害不足以杀光时，应挂起伤害分配（实际 %s）" % str(sim.pending_damage))
	if sim.pending_damage.is_empty():
		print("DAMAGE_ASSIGN pass=%d fail=%d" % [passc, fails.size()])
		quit(1)
		return
	check(int(sim.pending_damage.get("side", -1)) == 0, "应由人类分配伤害")
	check((sim.pending_damage.get("targets", []) as Array).size() == 2,
		"两名守军都应是可选目标")
	check(bool(sim.choose_damage_target(0, int(d2["uid"]))), "应能选择目标 d2")
	check(bool(sim.confirm_damage_assign(0)), "确认分配应成功")
	check(sim.unit_by_id(int(d2["uid"])).is_empty(),
		"先选 d2 → 4 点伤害应击杀 3[S] 的 d2")
	check(not sim.unit_by_id(int(d1["uid"])).is_empty(),
		"d1 应仍有 1 点伤害但存活")

	# ---------- 2. [壁垒]：必须先承担伤害 ----------
	var sim2 = mk()
	add_unit(sim2, "ogn-011-298", 0, 1, sim2.BF_ROW, 2)
	add_unit(sim2, "ogn-011-298", 0, 2, sim2.BF_ROW, 2)
	var bw := add_unit(sim2, "ogn-003-298", 1, 0, sim2.BF_ROW, 3)
	var other := add_unit(sim2, "ogn-003-298", 1, 2, sim2.BF_ROW, 3)
	bw["bulwark_turn"] = true
	sim2.showdown(0, 0, true)
	check(not sim2.pending_damage.is_empty(), "[壁垒] 场景应挂起分配")
	check(not bool(sim2.choose_damage_target(0, int(other["uid"]))),
		"[壁垒] 未选壁垒单位前不能先打其他单位")
	check(bool(sim2.choose_damage_target(0, int(bw["uid"]))),
		"应能先选 [壁垒] 单位")
	check(bool(sim2.choose_damage_target(0, int(other["uid"]))),
		"壁垒之后再选其他单位应合法")
	check(bool(sim2.confirm_damage_assign(0)), "[壁垒] 确认分配应成功")

	# ---------- 3. [后排]：必须最后承担伤害 ----------
	var sim3 = mk()
	add_unit(sim3, "ogn-011-298", 0, 1, sim3.BF_ROW, 2)
	add_unit(sim3, "ogn-011-298", 0, 2, sim3.BF_ROW, 2)
	var front := add_unit(sim3, "ogn-003-298", 1, 0, sim3.BF_ROW, 3)
	var back := add_unit(sim3, "unl-090-219", 1, 2, sim3.BF_ROW, 3)  # [后排]
	sim3.showdown(0, 0, true)
	check(not sim3.pending_damage.is_empty(), "[后排] 场景应挂起分配")
	check(not bool(sim3.choose_damage_target(0, int(back["uid"]))),
		"[后排] 未选前排前不能先打后排")
	check(bool(sim3.choose_damage_target(0, int(front["uid"]))),
		"应能先选普通单位")
	check(bool(sim3.choose_damage_target(0, int(back["uid"]))),
		"前排之后应能选 [后排]")
	check(bool(sim3.confirm_damage_assign(0)), "[后排] 确认分配应成功")

	# ---------- 4. 默认分配序：先杀引擎，而不是白板大块头 ----------
	var sim4 = mk()
	add_unit(sim4, "ogn-011-298", 0, 1, sim4.BF_ROW, 3)
	add_unit(sim4, "ogn-011-298", 0, 2, sim4.BF_ROW, 2)
	var eng := add_unit(sim4, "ven-048-166", 1, 0, sim4.BF_ROW, 2)  # 登场抽牌引擎
	var plain_cid := ""
	for cid in sim4.cards.keys():
		var cc: Dictionary = sim4.cards[cid]
		if (cc.get("types", []) as Array).has("Unit") \
				and sim4.eff_of(String(cid)).is_empty() \
				and sim4.spell_of(String(cid)).is_empty():
			plain_cid = String(cid)
			break
	check(plain_cid != "", "应能找到一张无效果的白板单位用于对照")
	var plain := add_unit(sim4, plain_cid, 1, 2, sim4.BF_ROW, 5)
	sim4.showdown(0, 0, true)
	check(not sim4.pending_damage.is_empty(), "引擎场景应挂起分配")
	if not sim4.pending_damage.is_empty():
		check(sim4._damage_kill_value(eng) > sim4._damage_kill_value(plain),
			"引擎击杀价值应高于白板大块头（引擎 %.1f / 白板 %.1f）" % [
				sim4._damage_kill_value(eng), sim4._damage_kill_value(plain)])
		check(bool(sim4.auto_damage_assign(0)), "自动分配应成功")
		check(bool(sim4.confirm_damage_assign(0)), "确认自动分配应成功")
		check(sim4.unit_by_id(int(eng["uid"])).is_empty(),
			"引擎单位应优先被击杀")
		check(not sim4.unit_by_id(int(plain["uid"])).is_empty(),
			"白板大块头应存活")

	print("DAMAGE_ASSIGN pass=%d fail=%d" % [passc, fails.size()])
	for f in fails:
		print("  FAIL: " + String(f))
	quit(0 if fails.is_empty() else 1)