extends "res://tests/EffectTestBase.gd"
## 2026-12-08 战报回归：
##   蔚（unl-176，[伏击]）「当我进攻时，眩晕此处的一名敌方单位」
##   人类必须自己选目标（之前直接晕最高战力、没有选择窗）；
##   AI / 无头保持自动选最高战力，不改训练候选集。
## godot --headless --path . --script res://tests/verify_attack_stun_choice.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")



func mk(mode: String = "hotseat") -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of(DeckStore.ALL_POOL), 20261208)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = mode
	s.ui_reactions = true
	s.legend = {"id": "test-leg", "name": "测试传奇", "description": ""}
	s.legend_effect = ""
	# 中立战场，避免战场静态/触发效果干扰断言。
	s.bf_cards = [{"id": "test-bf-a", "name": "测试战场 A"},
		{"id": "test-bf-b", "name": "测试战场 B"}]
	s.bf_names = ["测试战场 A", "测试战场 B"]
	return s


func add_unit(sim: Variant, cid: String, side: int, col: int, row: int) -> Dictionary:
	var u: Dictionary = {
		"uid": sim.uid_seq, "cid": cid, "side": side, "col": col, "row": row,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards[cid], "empowered": 0,
	}
	sim.uid_seq += 1
	sim.units.append(u)
	return u


func runes(n: int, dom: String) -> Array:
	var out: Array = []
	for i in range(n):
		out.append({"domain": dom, "exhausted": false})
	return out


func add_dummy(sim: Variant, side: int, col: int, row: int, might: int) -> Dictionary:
	var u: Dictionary = {
		"uid": sim.uid_seq, "cid": "", "side": side, "col": col, "row": row,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "empowered": 0, "is_token": true,
		"card": {"might": might, "energy": 0, "move": 1,
			"types": ["Unit"], "domains": ["calm"], "tags": []},
	}
	sim.uid_seq += 1
	sim.units.append(u)
	return u


func run() -> void:
	# ---------- 1. 人类（交互）打出蔚：弹「选择眩晕目标」，不自动晕高战力 ----------
	var s: Variant = mk("hotseat")
	s.pending_target = {}
	var vi := add_unit(s, "unl-176a-219", 0, 4, 3)
	var foe_big := add_dummy(s, 1, 4, 3, 6)
	var foe_small := add_dummy(s, 1, 6, 3, 2)
	var foe_other := add_dummy(s, 1, 1, 3, 8)   # 战场 A 的敌人，不该出现在候选
	s.recompute_control()
	s._fire_played_attack_stun(0, int(vi["uid"]), 1)
	var pt: Dictionary = s.pending_target
	check(String(pt.get("kind", "")) == "stun_s",
		"1a 人类侧应弹眩晕目标选择窗（实际 %s）" % String(pt.get("kind", "")))
	check(int(pt.get("only_bf", -1)) == 1, "1b 目标只能落在进攻战场 B")
	var allowed: Array = pt.get("allowed_uids", [])
	check(allowed.has(int(foe_big["uid"])) and allowed.has(int(foe_small["uid"])),
		"1c 战场 B 的敌方都应可选")
	check(not allowed.has(int(foe_other["uid"])),
		"1d 其他战场的敌人不应进入候选")
	check(not bool(foe_big.get("stunned", false)),
		"1e 选择前不应自动眩晕任何目标")
	check(s.resolve_target(0, int(foe_small["uid"])), "1f 选中小战力敌人应生效")
	check(bool(foe_small.get("stunned", false)), "1g 所选敌人应被眩晕")
	check(not bool(foe_big.get("stunned", false)), "1h 未选的高战力敌人不应被眩晕")
	check(not bool(foe_other.get("stunned", false)), "1i 其他战场的敌人不应被眩晕")
	check(s.pending_target.is_empty(), "1j 选完目标后待决应清空")

	# ---------- 2. AI 侧：不弹窗，仍按最高战力自动眩晕 ----------
	var s2: Variant = mk("AI")
	s2.side = 1
	var vi2 := add_unit(s2, "unl-176a-219", 1, 4, 3)
	var foe2_big := add_dummy(s2, 0, 4, 3, 6)
	var foe2_small := add_dummy(s2, 0, 6, 3, 2)
	s2.recompute_control()
	s2._fire_played_attack_stun(1, int(vi2["uid"]), 1)
	check(s2.pending_target.is_empty(), "2a AI 侧不应弹选目标窗")
	check(bool(foe2_big.get("stunned", false)), "2b AI 应自动眩晕最高战力敌人")
	check(not bool(foe2_small.get("stunned", false)), "2c AI 不应眩晕其他敌人")

	# ---------- 3. 移动进攻：先选目标，再补上被挂起的 showdown ----------
	var s3: Variant = mk("hotseat")
	s3.side = 0
	s3.pending_target = {}
	var vi3 := add_unit(s3, "unl-176a-219", 0, 0, 5)   # 基地（side 0 = 第 5 行）
	var foe3_a := add_dummy(s3, 1, 4, 3, 5)
	var foe3_b := add_dummy(s3, 1, 6, 3, 2)
	s3.recompute_control()
	check(s3.move_unit(int(vi3["uid"]), 4, 3), "3a 蔚应能移动到战场 B 进攻")
	var pt3: Dictionary = s3.pending_target
	check(String(pt3.get("kind", "")) == "stun_s",
		"3b 移动进攻也应弹眩晕选择窗（实际 %s）" % String(pt3.get("kind", "")))
	check(not s3.pending_attack.is_empty(),
		"3c 选目标期间战斗应先挂起（pending_attack 非空）")
	check(s3.resolve_target(0, int(foe3_b["uid"])), "3d 选中目标应生效")
	check(bool(foe3_b.get("stunned", false)), "3e 所选敌人应被眩晕")
	check(not bool(foe3_a.get("stunned", false)), "3f 未选的敌人不应被眩晕")
	check(s3.pending_attack.is_empty(),
		"3g 选完目标后挂起的战斗应收尾（pending_attack 清空）")
	check(not s3.pending_combat_showdown.is_empty() or not s3.pending_counter.is_empty(),
		"3h 选完目标后应进入战斗/对决，而不是停在半途")

	# ---------- 4. [伏击] 响应窗打出：选完眩晕目标后要回到 duel_open ----------
	var s4: Variant = mk("hotseat")
	s4.side = 0
	s4.priority_side = 0
	s4.duel_active = true
	s4.focus_side = 0
	s4.pending_combat_showdown = {"bf": 1, "atk": 0, "control_before": -1}
	s4.pending_counter = {"phase": "duel_open", "actor": 0, "opts": [],
		"caster": 0, "cid": "", "energy": 0, "power": 0}
	add_dummy(s4, 0, 5, 3, 3)          # 己方单位在战场 B → [伏击] 合法落点
	var foe4_a := add_dummy(s4, 1, 4, 3, 6)
	var foe4_b := add_dummy(s4, 1, 6, 3, 2)
	s4.recompute_control()
	s4.ps[0]["hand"] = ["unl-176a-219"]
	s4.ps[0]["rune_field"] = runes(5, "fury")
	(s4.ps[0]["rune_field"] as Array).append({"domain": "order", "exhausted": false})
	check(s4.cycle_react(0, 0), "4a 蔚应从响应窗以 [伏击] 打出")
	var pt4: Dictionary = s4.pending_target
	check(String(pt4.get("kind", "")) == "stun_s",
		"4b 打出后应先弹眩晕目标（实际 %s）" % String(pt4.get("kind", "")))
	check(not (pt4.get("react_resume", {}) as Dictionary).is_empty(),
		"4c 应记录「选完回到对决」的回程")
	check(s4.pending_counter.is_empty(), "4d 选目标期间响应窗应让位")
	check(s4.resolve_target(0, int(foe4_b["uid"])), "4e 选中目标应生效")
	check(bool(foe4_b.get("stunned", false)), "4f 所选敌人应被眩晕")
	check(not bool(foe4_a.get("stunned", false)), "4g 未选敌人不应被眩晕")
	check(not s4.pending_counter.is_empty(),
		"4h 选完目标后应回到法术对决（重新开响应窗）")
	check(int(s4.pending_counter.get("actor", -1)) == 1,
		"4i 应轮到防守方（actor=1），实际 %s" % str(s4.pending_counter.get("actor", -1)))

	# ---------- 5. 放弃眩晕目标：对决也要继续，不能卡在半途 ----------
	var s5: Variant = mk("hotseat")
	s5.side = 0
	s5.priority_side = 0
	s5.duel_active = true
	s5.focus_side = 0
	s5.pending_combat_showdown = {"bf": 1, "atk": 0, "control_before": -1}
	s5.pending_counter = {"phase": "duel_open", "actor": 0, "opts": [],
		"caster": 0, "cid": "", "energy": 0, "power": 0}
	add_dummy(s5, 0, 5, 3, 3)
	var foe5 := add_dummy(s5, 1, 4, 3, 4)
	s5.recompute_control()
	s5.ps[0]["hand"] = ["unl-176a-219"]
	s5.ps[0]["rune_field"] = runes(5, "fury")
	(s5.ps[0]["rune_field"] as Array).append({"domain": "order", "exhausted": false})
	check(s5.cycle_react(0, 0), "5a 蔚应从响应窗以 [伏击] 打出")
	check(String(s5.pending_target.get("kind", "")) == "stun_s", "5b 应弹眩晕目标")
	s5.cancel_target(0)
	check(s5.pending_target.is_empty(), "5c 取消后待决应清空")
	check(not bool(foe5.get("stunned", false)), "5d 取消后不应眩晕")
	check(not s5.pending_counter.is_empty(), "5e 取消后应回到法术对决")
	check(int(s5.pending_counter.get("actor", -1)) == 1,
		"5f 应轮到防守方（actor=1），实际 %s" % str(s5.pending_counter.get("actor", -1)))

	print("verify_attack_stun_choice PASS=%d FAIL=%d" % [passc, fails.size()])
	for f in fails:
		print("FAIL  " + String(f))
	quit(1 if not fails.is_empty() else 0)