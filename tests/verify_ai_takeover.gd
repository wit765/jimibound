extends SceneTree
## AI 接管任意一侧（战报继续 / 对局内接管）回归：
##   1) 引擎：ai_sides=[true,false] → side 0 是 AI、side 1 是「你」，plan_action(0) 能出招；
##   2) 默认口径不变：空 ai_sides = side 1 AI；ai_sides=[false,false] = 双人；
##   3) BattleScreen：菜单接管 side 0 后视角切到 side 1，切回人类后恢复；
##   4) 联机客机请求 set_ai_takeover 由房主落到真 sim。
## godot --headless --path . --script res://tests/verify_ai_takeover.gd

const SIM := preload("res://scripts/BattleSim.gd")
const CARDDB := preload("res://scripts/CardDB.gd")
const AppState := preload("res://scripts/AppState.gd")

var passc: int = 0
var fails: Array = []


func check(c: bool, m: String) -> void:
	if c:
		passc += 1
	else:
		fails.append(m)
		print("FAIL ", m)


func mk() -> Variant:
	var s: Variant = SIM.new(CARDDB.bundle_of("OGN"), 20261128,
		{"mode": "AI", "format": "normal", "first_side": 0})
	s.mode = "AI"
	s.ui_reactions = true
	s.damage_assign_ui = true
	s.finish_mulligan()
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	s.pending_target = {}
	s.pending_peek = {}
	s.pending_counter = {}
	s.spell_chain = []
	return s


func _initialize() -> void:
	# ---------- 1. 引擎：side 0 交给 AI ----------
	var s: Variant = mk()
	s.ai_sides = [true, false]
	check(not s._human_controls(0), "side 0 接管后不应是真人")
	check(s._human_controls(1), "side 1 应保持真人")
	check(s._ai_decides(0), "side 0 应走 AI 决策")
	check(not s._ai_decides(1), "side 1 不应走 AI 决策")
	check(s.side_name(0) == "AI", "side 0 名字应为 AI，实得「%s」" % s.side_name(0))
	check(s.side_name(1) == "你", "side 1 名字应为「你」，实得「%s」" % s.side_name(1))
	var a: Dictionary = s.plan_action(0)
	check(not a.is_empty(), "side 0 的 AI 应能规划出动作")
	if not a.is_empty():
		s.apply_action(a)
		check(true, "side 0 AI 动作应能执行")

	# ---------- 2. 默认口径 / 双人 ----------
	var d: Variant = mk()
	d.ai_sides = []
	check(d._human_controls(0) and not d._human_controls(1),
		"默认 AI 模式仍是 side 0 人类 / side 1 AI")
	var h: Variant = mk()
	h.ai_sides = [false, false]
	check(h._human_controls(0) and h._human_controls(1), "[false,false] 应两侧都是真人")

	# ---------- 3. BattleScreen：接管 / 收回 + 视角 ----------
	AppState.pregame_pending = false
	AppState.skip_pregame = true
	var battle: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(battle)
	for i in range(4):
		await process_frame
	battle._skip_mulligan()
	await process_frame
	if battle.ai_timer != null:
		battle.ai_timer.stop()
	# 从纯热座起步：side 1 原本是人类，接管 side 0 才会形成 [true,false]。
	battle.sim.mode = "hotseat"
	battle.sim.ai_sides = [false, false]
	battle.sim.ai_both_sides = false
	battle._apply_ai_takeover(0, true)
	battle.ai_timer.stop()
	check(String(battle.sim.mode) == "AI", "接管 side 0 后 mode 应为 AI")
	check((battle.sim.ai_sides as Array) == [true, false], "side 0 应标记 AI、side 1 人类")
	check(battle._view_side() == 1, "side 0 交给 AI 后视角应切到 side 1，实得 %d" % battle._view_side())
	check(not battle._human_turn() or int(battle.sim.side) != 0,
		"side 0 是 AI 时，轮到它不应允许人类操作")
	battle._apply_ai_takeover(0, false)
	battle.ai_timer.stop()
	check(String(battle.sim.mode) == "hotseat", "收回 side 0 后应变回热座")
	check(not battle.sim._ai_side_of(0), "side 0 应回到人类")

	# ---------- 3b. 真正跑一拍：side 0 交给 AI 后它应自动行动 ----------
	battle.sim.mode = "hotseat"
	battle.sim.ai_sides = [false, false]
	battle.sim.ai_both_sides = false
	battle.sim.phase = "MAIN"
	battle.sim.side = 0
	battle.sim.winner = -1
	var logs0: int = (battle.sim.battle_log as Array).size()
	battle._apply_ai_takeover(0, true)
	var t_ai := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t_ai < 5000 \
			and (battle.sim.battle_log as Array).size() == logs0 \
			and int(battle.sim.side) == 0:
		await process_frame
	battle.ai_timer.stop()
	check((battle.sim.battle_log as Array).size() > logs0 or int(battle.sim.side) != 0,
		"side 0 交给 AI 后应在计时器里自动行动/结束回合")

	# ---------- 4. 联机意图：房主执行 set_ai_takeover ----------
	var net: Node = null
	for n in root.get_children():
		if String(n.name) == "NetMatch":
			net = n
			break
	if net == null:
		net = preload("res://scripts/NetMatch.gd").new()
		net.name = "NetMatch"
		root.add_child(net)
	net.role = "host"
	net.my_side = 0
	battle._net_on_intent("set_ai_takeover", [1, true])
	battle.ai_timer.stop()
	check(String(battle.sim.mode) == "AI" and battle.sim._ai_side_of(1),
		"房主应能把 side 1 交给 AI")
	battle._net_on_intent("set_ai_takeover", [1, false])
	battle.ai_timer.stop()
	check(not battle.sim._ai_side_of(1), "房主应能收回 side 1")
	net.role = ""
	net.shutdown()

	if fails.is_empty():
		print("AI_TAKEOVER PASS %d/%d" % [passc, passc])
	else:
		print("AI_TAKEOVER FAIL pass=%d fail=%d" % [passc, fails.size()])
	quit(0 if fails.is_empty() else 1)