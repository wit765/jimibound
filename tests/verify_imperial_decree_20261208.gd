extends "res://tests/EffectTestBase.gd"
## 回归（2026-12-08 战报）：帝国谕令生效时，战斗伤害可自由选目标；
## 「受伤→摧毁」作为触发式技能入链，链清空后再判定战斗结果（规则 468.2）。
## godot --headless --path . --script res://tests/verify_imperial_decree_20261208.gd

const SIM := preload("res://scripts/BattleSim.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")



func add_unit(sim: Variant, cid: String, side: int, loc: String, might: int) -> Dictionary:
	var c: Dictionary = (sim.cards.get(cid, {}) as Dictionary).duplicate(true)
	c["might"] = might
	var u: Dictionary = {"uid": sim.uid_seq, "cid": cid, "side": side,
		"col": 3, "row": 3, "exhausted": false, "damage": 0, "buff_s": 0,
		"move_count": 0, "immune": false, "card": c, "empowered": 0}
	sim.uid_seq += 1
	sim.units.append(u)
	sim.place_unit(u, loc)
	return u


func run() -> void:
	var bundle: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	var sim: Variant = SIM.new(bundle, 20261230,
		{"mode": "hotseat", "format": "normal", "first_side": 1})
	sim.ui_reactions = true
	sim.ai_both_sides = false
	sim.damage_assign_ui = true
	sim.damage_assign_hotseat = true
	sim.finish_mulligan()
	sim.units.clear()
	sim.winner = -1
	sim.side = 1
	sim.phase = "MAIN"
	sim.spell_chain.clear()
	sim.pending_counter = {}
	sim.pending_combat_showdown = {}
	sim.pending_target = {}
	sim.pending_morde_choice = []
	sim.ps[0]["hand"] = []
	sim.ps[1]["hand"] = []
	sim.ps[0]["rune_field"] = []
	sim.ps[1]["rune_field"] = []
	# 帝国谕令生效（直接置状态，等价于本回合打出）。
	sim.damage_destroys_turn = int(sim.turn)
	sim.damage_destroys_side = 0

	var atk := add_unit(sim, "ogn-010-298", 0, "bf0", 1)   # 攻方 1
	var big := add_unit(sim, "ogn-001-298", 1, "bf0", 6)   # 守方 6（想打这个）
	var small := add_unit(sim, "ogn-021-298", 1, "bf0", 5) # 守方 5
	sim.recompute_control()
	sim._finish_attack_entry(0, 0, 0, true)

	# 推进法术对决，直到出现伤害分配。
	var guard := 0
	while guard < 40:
		guard += 1
		if not sim.pending_counter.is_empty():
			var actor := int(sim.pending_counter.get("actor", -1))
			if actor >= 0:
				sim.decline_counter(actor)
			else:
				sim.pending_counter = {}
			continue
		if not sim.pending_damage.is_empty():
			break
		if not sim.pending_target.is_empty():
			sim.auto_resolve_target(int(sim.pending_target.get("side", 0)))
			continue
		sim._chain_tick()
		break
	check(not sim.pending_damage.is_empty(), "应进入战斗伤害分配")
	check(not bool(sim.pending_damage.get("confirm_only", false)),
		"帝国谕令下 1 伤害 vs 多名敌人 → 应有自由选择（不能是默认序确认预览）")
	var tgts: Array = sim.pending_damage.get("targets", [])
	check(tgts.size() == 2, "两个守方单位都应可选")
	# 手选 6 战力那个：先点它，再确认。
	var picked_ok: bool = bool(sim.choose_damage_target(0, int(big["uid"])))
	check(picked_ok, "应能选择 6 战力单位为第一目标")
	check(sim.confirm_damage_assign(0), "确认分配")
	# 此时链上应有帝国谕令的摧毁触发，战斗结果暂停。
	var has_decree := false
	for it in sim.spell_chain:
		if String((it as Dictionary).get("trigger_kind", "")) == "decree_destroy":
			has_decree = true
	check(has_decree, "帝国谕令摧毁应作为触发式技能进入结算链")
	check(not sim._combat_resume.is_empty(), "战斗结果应等待触发结算")
	check(not sim.unit_by_id(int(big["uid"])).is_empty(),
		"触发结算前单位不应已经被直接摧毁")

	# 推链到底：让过所有响应窗 → 结算触发 → 恢复战斗结果。
	guard = 0
	while guard < 60:
		guard += 1
		if not sim.pending_counter.is_empty():
			var a2 := int(sim.pending_counter.get("actor", -1))
			if a2 >= 0:
				sim.decline_counter(a2)
			else:
				sim.pending_counter = {}
			continue
		if not sim.pending_target.is_empty():
			sim.auto_resolve_target(int(sim.pending_target.get("side", 0)))
			continue
		if not sim.deferred_trigger_items.is_empty():
			sim._flush_deferred_triggers()
			continue
		if not sim.spell_chain.is_empty():
			sim._resolve_all_chain_now()
			continue
		break
	# 链清空后由 _chain_tick 恢复战斗结果结算（UI 里由每帧看门狗调用）。
	sim._chain_tick()
	check(sim.unit_by_id(int(big["uid"])).is_empty(),
		"帝国谕令触发结算后，选中的 6 战力单位应被摧毁")
	check(not sim.unit_by_id(int(small["uid"])).is_empty(),
		"未被分配伤害的 5 战力单位应存活")
	check(sim._combat_resume.is_empty(), "战斗结果应已恢复并收口")
	check(sim.pending_damage.is_empty(), "伤害分配待决应已收口")

	print("verify_imperial_decree_20261208: %d/%d passed" % [passc, passc + fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)