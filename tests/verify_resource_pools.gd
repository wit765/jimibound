extends SceneTree
## 法力池 / 符能池回归（Core Rules 164.2 / 166 / 204.4.b.1）：
##   · [获得] 进池，不召出符文；
##   · 付费用池优先，池不足才横置/回收符文；
##   · 回收活跃符文 → 符能 +1 且法力 +1（先横置再回收）；
##   · 池不跨回合；皎月对决专用法力在对决结束时清空。
## godot --headless --path . --script res://tests/verify_resource_pools.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")

var passc: int = 0
var fails: Array = []


func check(cond: bool, msg: String) -> void:
	if cond:
		passc += 1
	else:
		fails.append(msg)


func mk() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("OGN"), 20261123)
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.mode = "hotseat"
	s.ui_reactions = false
	s.legend = {"id": "test-leg", "name": "测试传奇", "description": ""}
	s.legend_effect = ""
	return s


func runes(sim: Variant, side: int, dom: String, n: int, exhausted: bool = false) -> void:
	for _i in range(n):
		(sim.ps[side]["rune_field"] as Array).append(
			{"domain": dom, "exhausted": exhausted})


func run() -> void:
	# ---------- 1. [获得] 进池，符文本体不动 ----------
	var s1: Variant = mk()
	runes(s1, 0, "mind", 2)
	s1.ps[0]["rune_deck"] = [{"domain": "mind", "exhausted": false},
		{"domain": "chaos", "exhausted": false}]
	var field_before := (s1.ps[0]["rune_field"] as Array).size()
	var deck_before := (s1.ps[0]["rune_deck"] as Array).size()
	s1.add_resource(0, 2, 1, "mind")
	check((s1.ps[0]["rune_field"] as Array).size() == field_before,
		"[获得] 不应把符文召到场上")
	check((s1.ps[0]["rune_deck"] as Array).size() == deck_before,
		"[获得] 不应从符文牌库抽走符文")
	check(int(s1.mana_pool[0]) == 2, "[获得][1]×2 应进入法力池")
	check(int((s1.power_pool[0] as Dictionary).get("mind", 0)) == 1,
		"[获得][C] 应按领域进入符能池")

	# ---------- 2. 付法力先扣法力池 ----------
	var s2: Variant = mk()
	runes(s2, 0, "mind", 1)
	s2.mana_pool[0] = 2
	s2._pay_single(0, {"energy": 2})
	check(int(s2.mana_pool[0]) == 0, "法力池应被优先扣空")
	check(not bool((s2.ps[0]["rune_field"][0] as Dictionary)["exhausted"]),
		"池足够时不应急着横置场上符文")

	# ---------- 3. 付符能先扣符能池 ----------
	var s3: Variant = mk()
	runes(s3, 0, "mind", 1)
	s3.power_pool[0] = {"mind": 1}
	var rf3_before := (s3.ps[0]["rune_field"] as Array).size()
	s3.spend_runes(0, {"energy": 0, "power": 1, "power_domain": "mind"})
	check((s3.ps[0]["rune_field"] as Array).size() == rf3_before,
		"符能池足够时不应回收场上符文")
	check(int(s3.power_pool_for(0, "mind")) == 0, "符能池应被扣空")

	# ---------- 4. 回收活跃符文 → 符能 + 法力 ----------
	var s4: Variant = mk()
	runes(s4, 0, "mind", 1)
	var deck4_before := (s4.ps[0]["rune_deck"] as Array).size()
	s4._pay_single(0, {"power": 1, "domain": "mind"})
	check((s4.ps[0]["rune_field"] as Array).is_empty(), "符能不足时应回收场上符文")
	check((s4.ps[0]["rune_deck"] as Array).size() == deck4_before + 1,
		"回收的符文应回到符文牌库底")
	check(int(s4.mana_pool[0]) == 1,
		"回收一枚活跃符文应额外产生 1 点法力（先横置再回收）")

	# ---------- 5. 横置符文支付的法力不留在池里 ----------
	var s5: Variant = mk()
	runes(s5, 0, "mind", 1)
	s5._pay_single(0, {"energy": 1})
	check((s5.ps[0]["rune_field"][0] as Dictionary)["exhausted"] == true,
		"没有法力池时应付费横置符文")
	check(int(s5.mana_pool[0]) == 0, "已花掉的法力不应残留在池里")

	# ---------- 6. 池不跨回合 ----------
	var s6: Variant = mk()
	s6.mana_pool[0] = 3
	s6.power_pool[0] = {"mind": 2}
	s6.duel_mana_pool[0] = 1
	s6.start_turn(0)
	check(int(s6.mana_pool[0]) == 0, "法力池不应跨回合保存")
	check((s6.power_pool[0] as Dictionary).is_empty(), "符能池不应跨回合保存")
	check(int(s6.duel_mana_pool[0]) == 0, "对决专用法力池不应跨回合保存")

	# ---------- 7. 皎月女神 [T]：进对决池，不飞符文、不依赖符文牌库 ----------
	var s7: Variant = mk()
	s7.legend = {"id": "unl-234-219", "name": "皎月女神", "description": ""}
	s7.legend_effect = ""
	s7.legend_ready[0] = true
	s7.duel_active = true
	s7.ps[0]["rune_field"] = []
	s7.ps[0]["rune_deck"] = []
	check(s7.activate_legend(0), "皎月女神 [T] 在法术对决中应可发动（即使符文牌库为空）")
	check((s7.ps[0]["rune_field"] as Array).is_empty(), "皎月 [T] 不应在场上召出符文")
	check(int(s7.duel_mana_pool[0]) == 1, "皎月 [T] 应把 1 点法力放进对决专用池")
	check(s7._cost_affordable(0, {"energy": 1}), "对决专用法力应能用于支付")
	# 用户现场：「触发后蓝皎月发不了」——场上/牌库都没有符文时，1 费蓝牌应仍可打出。
	# 「敲」诈需要一个单位目标，先放一名友方单位在基地。
	s7.units.append({"uid": s7.uid_seq, "cid": "ogn-001-298", "side": 0,
		"col": 0, "row": 5, "exhausted": false, "damage": 0, "buff_s": 0,
		"move_count": 0, "immune": false, "card": s7.cards.get("ogn-001-298", {}),
		"empowered": 0})
	s7.uid_seq += 1
	s7.ps[0]["hand"] = ["ogn-095-298"]
	check(String(s7.play_block_reason(0, "ogn-095-298")) == "",
		"对决专用法力应让 1 费蓝牌可打出（实际：%s）" % s7.play_block_reason(0, "ogn-095-298"))
	s7._pay_single(0, {"energy": 1})
	check(int(s7.duel_mana_pool[0]) == 0, "支付时应优先消耗对决专用法力")
	s7._end_duel()
	check(int(s7.duel_mana_pool[0]) == 0, "对决结束时对决专用法力应清空")

	print("RESULT pass=%d fail=%d" % [passc, fails.size()])
	for f in fails:
		print("FAIL  " + String(f))
	quit(0 if fails.is_empty() else 1)


func _init() -> void:
	run()