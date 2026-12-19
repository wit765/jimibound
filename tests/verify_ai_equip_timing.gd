extends "res://tests/EffectTestBase.gd"
## 回归（2026-12-07 维护者战报）：山隐之焰 AI 的无意义装配。
## 1) [灵便] 护手默认留手；只有唤醒勤务小队且本回合有敌军时才提前打。
## 2) 残暴之力的 +2 只在本回合；没有能打的活跃宿主 / 无敌军时不贴。
## 3) 护手在战斗响应窗里能翻盘才用，并优先贴当前交战战场的单位。
## godot --headless --path . --script res://tests/verify_ai_equip_timing.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")



func mk() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("ALL"), 20261207)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "AI"
	s.ai_both_sides = true
	s.ui_reactions = true
	s.log_enabled = false
	s.fx_enabled = false
	s.legend = {"id": "sfd-189-221", "name": "山隐之焰", "description": ""}
	s.legend_effect = "山隐之焰"
	s.legend_name_side = ["山隐之焰", "山隐之焰"]
	s.custom_opp_legend = ""
	s.legend_ready = [true, true]
	s.legend_t_used = [false, false]
	s.ps[0]["hand"] = []
	s.ps[1]["hand"] = []
	return s


func add_unit(sim: Variant, cid: String, side: int, bf: int, ex: bool = false) -> Dictionary:
	var u: Dictionary = {
		"uid": sim.uid_seq, "cid": cid, "side": side,
		"col": sim._first_bf_col(bf) if bf >= 0 else sim._first_deploy_col(side),
		"row": sim.BF_ROW if bf >= 0 else sim.DEPLOY[side],
		"exhausted": ex, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards[cid], "empowered": 0,
	}
	sim.uid_seq += 1
	sim.units.append(u)
	return u


func add_gear(sim: Variant, cid: String, side: int, host_uid: int = -1) -> Dictionary:
	var g: Dictionary = {"uid": sim.gear_uid_seq, "cid": cid, "side": side,
		"host_uid": host_uid, "empowered": 0, "exhausted": false,
		"card": sim.cards.get(cid, {})}
	sim.gear_uid_seq += 1
	sim.gear[side].append(g)
	return g


func runes(sim: Variant, side: int, n: int, domain: String = "calm") -> void:
	var f: Array = []
	for i in range(n):
		f.append({"domain": domain, "exhausted": false})
	sim.ps[side]["rune_field"] = f
	sim.ps[side]["rune_deck"] = []


func run() -> void:
	# 1. [灵便] 护手：没有勤务小队时留手；普通装备照常可铺。
	var s: Variant = mk()
	runes(s, 0, 8)
	add_unit(s, "ogn-010-298", 0, 0)
	s.ps[0]["hand"] = ["sfd-056-221", "sfd-033-221"]
	check(not s._ai_gear_ok(0, "sfd-056-221"),
		"1a 无勤务小队时护手应留手（不主动铺）")
	check(s._ai_gear_ok(0, "sfd-033-221"),
		"1b 普通装备仍可主动铺")
	var a1: Dictionary = s.plan_action(0)
	check(String(a1.get("type", "")) != "gear" or int(a1.get("hi", -1)) != 0,
		"1c 主阶段不应选中护手")

	# 2. 勤务小队休眠 + 有敌军 → 护手可以提前打来唤醒并进攻。
	var s2: Variant = mk()
	runes(s2, 0, 8)
	add_unit(s2, "ogn-091-298", 0, -1, true)
	add_unit(s2, "ogn-012-298", 1, 0)
	s2.ps[0]["hand"] = ["sfd-056-221"]
	check(s2._ai_gear_ok(0, "sfd-056-221"),
		"2 勤务小队 + 敌军时护手可提前打（唤醒后当回合进攻）")

	# 3. 残暴之力：只有基地休眠宿主 / 无敌军 → 不贴。
	var s3: Variant = mk()
	runes(s3, 0, 2)
	add_unit(s3, "ogn-010-298", 0, -1, true)
	add_gear(s3, "sfd-042-221", 0)
	check(s3._ai_equip_candidate(0) == -1,
		"3a 只有基地休眠宿主时残暴不贴")

	var s3b: Variant = mk()
	runes(s3b, 0, 2)
	add_unit(s3b, "ogn-010-298", 0, -1, false)
	add_gear(s3b, "sfd-042-221", 0)
	check(s3b._ai_equip_candidate(0) == -1,
		"3b 有活跃宿主但无敌军时残暴不贴（+2 本回合用不上）")

	var s3c: Variant = mk()
	runes(s3c, 0, 2)
	add_unit(s3c, "ogn-010-298", 0, -1, false)
	add_gear(s3c, "sfd-161-221", 0)   # 暴风大剑：永久 +3
	check(s3c._ai_equip_candidate(0) >= 0,
		"3c 永久装备在有活跃宿主时可以贴（不误伤普通装备）")

	# 4. 残暴之力：有活跃宿主 + 敌军 → 可以贴。
	var s4: Variant = mk()
	runes(s4, 0, 2)
	add_unit(s4, "ogn-010-298", 0, -1, false)
	add_unit(s4, "ogn-012-298", 1, 0)
	var brutal := add_gear(s4, "sfd-042-221", 0)
	check(s4._ai_equip_candidate(0) == int(brutal["uid"]),
		"4 有活跃宿主 + 敌军时残暴应可贴")

	# 5. 护手反应估值：+3 能翻盘才出手。
	var s5: Variant = mk()
	runes(s5, 0, 8)
	s5.ps[0]["hand"] = ["sfd-056-221"]
	add_unit(s5, "ogn-010-298", 0, 0)   # 2 战力
	add_unit(s5, "ogn-012-298", 1, 0)   # 4 战力
	s5.pending_combat_showdown = {"bf": 0, "atk": 1, "def": 0}
	check(s5._ai_flex_gear_react_value(0, "sfd-056-221") > 0,
		"5a 2 战力 vs 4 战力，护手 +3 能翻盘 → 应使用")
	check(s5._ai_pick_reaction(0, [{"hi": 0, "cid": "sfd-056-221",
		"name": "护手", "energy": 3, "gear": true}], {}) == 0,
		"5b AI 响应窗应选中护手")
	check(s5._ai_pick_duel_spell(0, [{"hi": 0, "cid": "sfd-056-221",
		"name": "护手", "energy": 3, "gear": true}]) == 0,
		"5d 战斗对决开环应选中护手")

	var s5b: Variant = mk()
	runes(s5b, 0, 8)
	add_unit(s5b, "ogn-012-298", 0, 0)   # 4 战力
	add_unit(s5b, "ogn-010-298", 1, 0)   # 2 战力
	s5b.pending_combat_showdown = {"bf": 0, "atk": 1, "def": 0}
	check(s5b._ai_flex_gear_react_value(0, "sfd-056-221") == 0.0,
		"5c 已经打得过时护手留手，不浪费")

	# 6. 战斗中优先贴当前交战战场，而不是别的战场里更强的单位。
	var s6: Variant = mk()
	var weak := add_unit(s6, "ogn-010-298", 0, 0)   # 2
	add_unit(s6, "ogn-012-298", 0, 1)               # 4，别处
	s6.pending_combat_showdown = {"bf": 0, "atk": 1, "def": 0}
	check(s6._strongest_ally_uid(0, 0) == int(weak["uid"]),
		"6 战斗响应窗应优先贴交战战场的单位")

	print("verify_ai_equip_timing: %d/%d passed" % [passc, passc + fails.size()])
	for f in fails:
		print("  FAIL: ", f)
	quit(0 if fails.is_empty() else 1)