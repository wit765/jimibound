extends "res://tests/EffectTestBase.gd"
## 回归 battle_20261209_104215：
## 法术对决 / 待发生战斗 / 战斗伤害分配 未结算时，标准移动不得再发起。
## 旧实现只在 pending_damage 时挡住棋盘点击；move_unit_loc / reachable_locs 本身
## 没有门禁 → 玩家在对决窗口里继续移动单位，把「进入空战场」事件塞进半途状态：
## 战场控制权不确立、卡莎「当我征服时抽 1」整段丢失，最后卡在
## 「还有战斗/伤害分配未结算 → 不能结束回合」。
##   godot --headless --path . --script res://tests/verify_move_gating_pending.gd

const KAISA := "ogn-039-298"
const JINX := "ogn-030-298"


func _mk(ui: bool) -> Variant:
	var sim: Variant = et_mk()
	sim.ui_reactions = ui
	sim.phase = "MAIN"
	sim.side = 0
	sim.turn = 3
	sim.own_turns = [3, 3]
	sim.winner = -1
	sim.control = [-1, -1, -1]
	sim.bf_cards = [{"id": "ogn-284-298"}, {"id": "ogn-275-298"}, {}]
	sim.pit_active = false
	sim.ps[0]["score"] = 0
	sim.ps[1]["score"] = 0
	return sim


func _base(sim: Variant, cid: String, col: int = 1) -> Dictionary:
	return et_add_unit(sim, cid, 0, col, 5)


func run() -> void:
	# 1) 战斗对决挂起时：标准移动 / 编队 / 可达点全部关闭。
	var s1: Variant = _mk(true)
	var jx := _base(s1, JINX)
	var ks := _base(s1, KAISA, 0)
	et_add_unit(s1, JINX, 1, 4, s1.BF_ROW)
	check(s1.move_unit_loc(int(jx["uid"]), "bf1"), "1a 首次进入敌方战场应开对决")
	check(not s1.pending_combat_showdown.is_empty(), "1b 应挂起法术对决")
	check(s1.reachable_locs(int(ks["uid"])).is_empty(),
		"1c 对决挂起时，另一名单位的可达点应为空")
	check(not s1.move_unit_loc(int(ks["uid"]), "bf0"),
		"1d 对决挂起时，标准移动必须被拒绝")
	check(not s1.move_group([int(jx["uid"]), int(ks["uid"])], "bf0"),
		"1e 对决挂起时，编队移动也必须被拒绝")
	# 效果移动（force=true）不受标准移动门禁影响。
	check(s1.move_unit_loc(int(ks["uid"]), "bf0", true),
		"1f 效果移动（force=true）仍应放行")

	# 2) 战斗伤害分配挂起时：标准移动关闭。
	var s2: Variant = _mk(false)
	var ks2 := _base(s2, KAISA)
	s2.pending_damage = {"side": 0, "total": 0, "targets": [], "order": []}
	check(s2.reachable_locs(int(ks2["uid"])).is_empty(),
		"2a 伤害分配挂起时，可达点应为空")
	check(not s2.move_unit_loc(int(ks2["uid"]), "bf0"),
		"2b 伤害分配挂起时，标准移动必须被拒绝")
	s2.pending_damage = {}
	check(not s2.reachable_locs(int(ks2["uid"])).is_empty(),
		"2c 待决清空后，可达点应恢复")
	# 待发生战斗 / 开战结算 / 响应窗 / 结算链 同属「只能响应或让过」的时点。
	s2.pending_battles = [{"bf": 0, "atk": 0, "before": -1, "has_enemy": false}]
	check(s2.reachable_locs(int(ks2["uid"])).is_empty(),
		"2d 待发生战斗时，可达点应为空")
	s2.pending_battles = []
	s2.pending_attack = {"bf": 0, "atk": 0, "before": -1, "has_enemy": false}
	check(not s2.move_unit_loc(int(ks2["uid"]), "bf0"),
		"2e 开战结算挂起时，标准移动必须被拒绝")
	s2.pending_attack = {}
	s2.pending_counter = {"actor": 0, "phase": "closed", "cid": ""}
	check(not s2.move_unit_loc(int(ks2["uid"]), "bf0"),
		"2f 响应窗挂起时，标准移动必须被拒绝")
	s2.pending_counter = {}
	s2.spell_chain = [{"cid": "test", "side": 1, "trigger": true}]
	check(not s2.move_unit_loc(int(ks2["uid"]), "bf0"),
		"2g 结算链未清空时，标准移动必须被拒绝")
	s2.spell_chain = []

	# 3) 基线：无待决时进入空战场 → 征服 + 卡莎抽 1（门禁不能误伤正常路径）。
	var s3: Variant = _mk(false)
	var ks3 := _base(s3, KAISA)
	var h3: int = (s3.ps[0]["hand"] as Array).size()
	check(s3.move_unit_loc(int(ks3["uid"]), "bf0"), "3a 无待决时应能正常进入空战场")
	check(int(s3.control[0]) == 0, "3b 空战场应确立控制")
	check(int(s3.ps[0]["score"]) == 1, "3c 空战场应计征服 1 分")
	check((s3.ps[0]["hand"] as Array).size() == h3 + 1,
		"3d 卡莎征服应抽 1（%d→%d）" % [h3, (s3.ps[0]["hand"] as Array).size()])

	finish("verify_move_gating_pending")