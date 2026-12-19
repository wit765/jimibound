extends "res://tests/EffectTestBase.gd"
## FAQ 58 / 187.4.c 控制权时点回归：
##   · 闭环（结算链非空）期间效果移动/清理不得让玩家失去战场控制；
##   · FEPR 阶段中间同样不失守；
##   · 链清空后的清理才结算失守；
##   · 战斗/对决豁免按战场生效，不冻结其他战场。
## godot --headless --path . --script res://tests/verify_control_cleanup_timing.gd


func run() -> void:
	var s: Variant = et_mk()

	# 1) 闭环：直接 recompute 也不失守
	var u1: Dictionary = et_add_dummy(s, 0, 0, s.BF_ROW, 2)
	s.recompute_control()
	check(int(s.control[0]) == 0, "有单位时战场 A 应由玩家 0 控制")
	s.spell_chain = [{"cid": "test-chain-item", "confirmed": true}]
	s.units.erase(u1)
	s.recompute_control()
	check(int(s.control[0]) == 0, "闭环期间 recompute 不应让玩家失去战场 A（实际 %d）" % int(s.control[0]))
	s.cleanup()
	check(int(s.control[0]) == 0, "闭环期间 cleanup 不应让玩家失去战场 A（实际 %d）" % int(s.control[0]))

	# 2) 链清空后清理才失守
	s.spell_chain = []
	s.recompute_control()
	check(int(s.control[0]) == -1, "开环且无人时战场 A 应变为无主（实际 %d）" % int(s.control[0]))

	# 3) FEPR 阶段中间（确认/结算）同样不失守
	s = et_mk()
	var u3: Dictionary = et_add_dummy(s, 0, 1, s.BF_ROW, 2)
	s.recompute_control()
	check(int(s.control[0]) == 0, "FEPR 前置：战场 A 应由玩家 0 控制")
	s._fepr_enter(s.FeprStage.EXECUTE)
	s.units.erase(u3)
	s.recompute_control()
	s.request_cleanup(s.CLEANUP_REASON_STATE)
	check(int(s.control[0]) == 0, "FEPR 结算中间不应失去战场 A（实际 %d）" % int(s.control[0]))
	s._fepr_exit()
	check(int(s.control[0]) == -1, "FEPR 退出后的安全泵应结算失守（实际 %d）" % int(s.control[0]))

	# 4) G3：战场 A 对决期间，战场 B 照常失守
	s = et_mk()
	et_add_dummy(s, 0, 0, s.BF_ROW, 2)      # 战场 A
	var u4: Dictionary = et_add_dummy(s, 0, 4, s.BF_ROW, 2)  # 战场 B
	s.recompute_control()
	check(int(s.control[0]) == 0 and int(s.control[1]) == 0, "A/B 均应由玩家 0 控制")
	s.units.erase(u4)
	s.pending_combat_showdown = {"bf": 0, "atk": 0, "def": 1, "noncombat": false}
	s.cleanup()
	check(int(s.control[0]) == 0, "对决中的战场 A 不应失守（实际 %d）" % int(s.control[0]))
	check(int(s.control[1]) == -1, "非对决的战场 B 应正常失守（实际 %d）" % int(s.control[1]))

	finish("verify_control_cleanup_timing")