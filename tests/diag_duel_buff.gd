extends SceneTree
## 诊断：战斗法术对决里打出「+战力」反应法术，必须在伤害结算前生效。
## 场景：AI 4[S] 进攻玩家 3[S] 守军；玩家在 duel_open 窗口打出距破之舞
##（sfd-196-221：一名友方 [S]+2，一名敌方 [S]-2）→ 守军应存活。
## 运行：godot --headless --path . --script res://tests/diag_duel_buff.gd

const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")

var fails: Array = []


func check(cond: bool, msg: String) -> void:
	if cond:
		print("PASS  ", msg)
	else:
		fails.append(msg)
		print("FAIL  ", msg)


func add_unit(sim, cid: String, side: int, loc: String, might: int, ex: bool = false) -> Dictionary:
	# 每名单位用独立的卡数据副本改战力：真实单位的 _eff_might 会叠加 buff_s，
	# 若走 eff_might 字段会把本回合 [S]+N 盖掉（测试口径错误）。
	var c: Dictionary = (sim.cards.get(cid, {}) as Dictionary).duplicate(true)
	c["might"] = might
	var u := {"uid": sim.uid_seq, "cid": cid, "side": side, "col": 3, "row": 3,
		"exhausted": ex, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": c}
	sim.uid_seq += 1
	sim.units.append(u)
	sim.place_unit(u, loc)
	return u


func _init() -> void:
	var bundle: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	var sim = load("res://scripts/BattleSim.gd").new(bundle, 20261116,
		{"mode": "AI", "format": "normal", "first_side": 1})
	sim.ui_reactions = true
	sim.finish_mulligan()
	sim.units.clear()
	sim.winner = -1
	sim.side = 1
	sim.phase = "MAIN"
	sim.spell_chain.clear()
	sim.pending_counter = {}
	sim.pending_combat_showdown = {}
	sim.pending_target = {}
	sim.spell_ban = [false, false]
	sim.play_ban = [false, false]
	sim.ps[0]["score"] = 0
	sim.ps[1]["score"] = 0
	# 战场 A 由玩家控制，玩家 3[S] 守军；AI 4[S] 攻入
	var dfd := add_unit(sim, "ogn-001-298", 0, "bf0", 3)
	sim.recompute_control()
	var atk := add_unit(sim, "ogn-001-298", 1, "bf0", 4)
	check(int(sim.control[0]) == 0, "战前战场 A 由玩家控制")
	# 玩家手牌：距破之舞（反应，1 费 + 1 符能）
	const BUFF := "sfd-196-221"
	sim.ps[0]["hand"] = [BUFF]
	var cc: Dictionary = sim.cards[BUFF]
	check(not cc.is_empty(), "距破之舞应在卡池（%s）" % BUFF)
	# 测试用：这套默认卡组身份不一定含 calm，放开本张牌的构筑限制，
	# 只验证「对决窗口里能打出并按时结算」。
	cc["play"] = true
	cc["legal"] = true
	check(bool(sim._timing_flags(BUFF).get("reaction", false)), "距破之舞应带 [反应]")
	# 付得起：塞 6 枚任意色准备符文（含 1 点符能）
	var runes: Array = []
	for i in range(6):
		runes.append({"domain": "calm", "exhausted": false})
	sim.ps[0]["rune_field"] = runes
	sim.ps[1]["hand"] = []

	# 进入战斗：showdown 先开法术对决
	sim._finish_attack_entry(0, 1, 0, true)
	check(not sim.pending_combat_showdown.is_empty(), "战斗应进入法术对决")
	var guard := 0
	while not sim.pending_counter.is_empty() \
			and String(sim.pending_counter.get("phase", "")) != "duel_open" \
			and guard < 6:
		guard += 1
		sim.decline_counter(int(sim.pending_counter.get("actor", -1)))
	check(String(sim.pending_counter.get("phase", "")) == "duel_open"
			and int(sim.pending_counter.get("actor", -1)) == 0,
		"防守方（玩家）应获得法术对决窗口（phase=%s actor=%d）" % [
			String(sim.pending_counter.get("phase", "")),
			int(sim.pending_counter.get("actor", -1))])
	# 玩家打出距破之舞
	var okr: bool = sim.cycle_react(0, 0)
	check(okr, "法术对决窗口里应能打出距破之舞")
	check((sim.ps[0]["trash"] as Array).has(BUFF), "打出的法术按规则先进废牌堆")
	# cycle_react 后双方自动让过时法术会当场结算；这里断言 ±2 已落到正确单位。
	check(int(dfd.get("buff_s", 0)) >= 2 and int(atk.get("buff_s", 0)) <= -2,
		"距破之舞应已结算：守军 [S]+2 / 攻方 [S]-2（实际 %d / %d）" % [
			int(dfd.get("buff_s", 0)), int(atk.get("buff_s", 0))])
	# 推完对决：选目标（AI 侧自动，玩家侧这里手动替玩家选）
	guard = 0
	while guard < 12:
		guard += 1
		if not sim.pending_target.is_empty():
			sim.auto_resolve_target(int(sim.pending_target.get("side", 0)))
			continue
		if not sim.pending_counter.is_empty():
			sim.decline_counter(int(sim.pending_counter.get("actor", -1)))
			continue
		if not sim.pending_combat_showdown.is_empty():
			break
		break
	# 对决结束后应已真正打完战斗
	check(sim.pending_combat_showdown.is_empty(), "对决应收尾并进入战斗结算")
	check(not sim.unit_by_id(int(dfd["uid"])).is_empty(),
		"3[S] 守军吃 +2 后应活下来（未被 4[S] 攻方摧毁）")
	check(sim.unit_by_id(int(atk["uid"])).is_empty(),
		"4[S] 攻方应被 5[S] 守军反杀")
	check(int(sim.control[0]) == 0, "玩家仍控制战场 A")

	print("===============================")
	print("diag_duel_buff FAIL=%d" % fails.size())
	for f in fails:
		print("  FAIL ", f)
	quit(1 if not fails.is_empty() else 0)