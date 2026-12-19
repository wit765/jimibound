extends "res://tests/EffectTestBase.gd"
## 回归：①对决后存活单位留在战场（不再“消失/退回基地”）+ 摧毁日志 + kill_unit 幂等；
##       ②[急速] 打出时弹窗确认（付费 / 不付费 / 取消），且不再有常驻开关。
## godot --headless --path . --script res://tests/verify_fixes.gd

const CardDB := preload("res://scripts/CardDB.gd")
const BattleSim := preload("res://scripts/BattleSim.gd")
const AppState := preload("res://scripts/AppState.gd")
const HASTE_CID := "ogn-010-298"   # 军团后卫：2 费 / 2 战力 / [急速]



func _ok(cond: bool, label: String) -> void:
	if cond:
		passc += 1
	else:
		fails.append(label)


func _add_unit(sim, cid: String, side: int, col: int, row: int, immune: bool = false) -> Dictionary:
	var u := {"uid": int(sim.uid_seq), "cid": cid, "side": side, "col": col, "row": row,
		"exhausted": true, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": immune, "card": sim.cards.get(cid, {})}
	sim.uid_seq += 1
	sim.units.append(u)
	return u


func _logs(sim) -> String:
	var out: Array = []
	for l in sim.lines:
		out.append(String(l["m"]))
	return "\n".join(out)


func run() -> void:
	# 本测试验证 [急速] 确认窗本身，不走手动回费支付弹窗。
	AppState.manual_power_pay = false
	AppState.manual_mana_pay = false
	var bundle := CardDB.bundle()

	# ================= ① 对决结算：守方存活 → 召回攻方（468.1.a.2） =================
	var sim = BattleSim.new(bundle, 424242)
	sim.phase = "MAIN"
	sim.side = 0
	sim.winner = -1
	sim.units.clear()
	sim.lines.clear()
	# 免疫攻方（2 战力）vs 5 战力守方：双方都存活 → 召回进攻方回基地。
	var atk := _add_unit(sim, HASTE_CID, 0, 1, sim.BF_ROW, true)
	var def := _add_unit(sim, "ogn-001-298", 1, 2, sim.BF_ROW, false)
	sim.recompute_control()
	sim.showdown(0, 0)
	var atk_alive: Dictionary = sim.unit_by_id(int(atk["uid"]))
	var def_alive: Dictionary = sim.unit_by_id(int(def["uid"]))
	var logtxt := _logs(sim)
	_ok(not atk_alive.is_empty(), "对决后存活攻方不应离场")
	_ok(String(atk_alive.get("loc", "")) == "base"
			or int(atk_alive.get("row", -1)) == sim.HOME_ROWS[0],
		"守方存活时应召回攻方回基地（实际 loc=%s row=%d）" % [
			String(atk_alive.get("loc", "")), int(atk_alive.get("row", -99))])
	_ok(not def_alive.is_empty(), "对决后存活守方不应离场")
	_ok(int(def_alive.get("row", -1)) == sim.BF_ROW, "存活守方应留在战场")
	_ok(logtxt.find("召回进攻方") >= 0, "日志应说明召回进攻方")
	_ok(logtxt.find("退回基地") < 0, "日志不应再出现退回基地")

	# 普通（非免疫）攻方打不过守方：攻方正常被摧毁，并留下明确的摧毁日志。
	sim.units.clear()
	sim.lines.clear()
	var atk2 := _add_unit(sim, HASTE_CID, 0, 1, sim.BF_ROW)
	var def2 := _add_unit(sim, "ogn-001-298", 1, 2, sim.BF_ROW)
	sim.recompute_control()
	sim.showdown(0, 0)
	logtxt = _logs(sim)
	_ok(sim.unit_by_id(int(atk2["uid"])).is_empty(), "战力不足的攻方应在对决中被摧毁")
	_ok(not sim.unit_by_id(int(def2["uid"])).is_empty(), "守方应存活")
	_ok(logtxt.find("被摧毁") >= 0, "摧毁应有逐单位日志，避免看起来“凭空消失”")
	_ok(int(sim.control[0]) == 1, "守方独占战场后控制权应归守方")

	# kill_unit 幂等：重复调用不会重复进废牌堆 / 重复触发。
	sim.units.clear()
	sim.lines.clear()
	var u3 := _add_unit(sim, HASTE_CID, 0, 1, sim.BF_ROW)
	var trash_before: int = (sim.ps[0]["trash"] as Array).size()
	sim.kill_unit(u3)
	sim.kill_unit(u3)
	_ok(sim.unit_by_id(int(u3["uid"])).is_empty(), "kill_unit 后单位应离场")
	_ok((sim.ps[0]["trash"] as Array).size() == trash_before + 1,
		"重复 kill_unit 不应重复进废牌堆（%d→%d）" % [
			trash_before, (sim.ps[0]["trash"] as Array).size()])

	# ================= ② [急速] 打出确认弹窗 =================
	var packed: PackedScene = load("res://scenes/Battle.tscn")
	var screen: Control = packed.instantiate()
	root.add_child(screen)
	await process_frame
	screen._skip_mulligan()
	await process_frame

	# ① 付得起额外费用：点手牌进入选落点，点基地格后弹确认窗，牌尚未打出。
	_reset_ui(screen, [HASTE_CID], 4)
	screen._on_hand(0)
	_ok(screen.selected_hand == 0, "点急速牌应进入选落点")
	screen._on_cell(1, screen.sim.DEPLOY[0])
	_ok(screen.haste_panel.visible, "点基地落点后应弹出确认窗")
	_ok(screen.selected_hand == 0, "确认窗打开时仍保留本次选落点")
	_ok(not screen.haste_pending.is_empty(), "确认窗应挂起本次出牌")
	_ok((screen.sim.ps[0]["hand"] as Array).size() == 1, "确认前不应扣牌")
	_ok(screen.sim.units.is_empty(), "确认前不应进场")
	screen._haste_choice(true)
	var played: Dictionary = {}
	for u in screen.sim.units:
		if String(u["cid"]) == HASTE_CID:
			played = u
	_ok(not screen.haste_panel.visible, "选择后确认窗应关闭")
	_ok(screen.haste_pending.is_empty(), "选择后挂起状态应清空")
	_ok(not played.is_empty(), "付费后单位应进场")
	_ok(not bool(played.get("exhausted", true)), "付费后应以活跃状态进场")
	_ok(int(screen.sim.ready_runes(0)) == 1, "应额外横置 1 枚符文（4-2-1=1）")

	# ② 不付费：单位休眠进场。
	_reset_ui(screen, [HASTE_CID], 3)
	screen._on_hand(0)
	screen._on_cell(1, screen.sim.DEPLOY[0])
	_ok(screen.haste_panel.visible, "付得起额外费用时应先询问")
	screen._haste_choice(false)
	played = {}
	for u in screen.sim.units:
		if String(u["cid"]) == HASTE_CID:
			played = u
	_ok(not played.is_empty() and bool(played.get("exhausted", false)),
		"不付费应以休眠状态进场")
	_ok(int(screen.sim.ready_runes(0)) == 1, "不付费应只横置 2 枚符文（3-2=1）")

	# ③ 付不起额外费用：不弹窗，直接按普通休眠进场。
	_reset_ui(screen, [HASTE_CID], 2)
	screen._on_hand(0)
	screen._on_cell(1, screen.sim.DEPLOY[0])
	_ok(not screen.haste_panel.visible, "付不起额外费用时不应弹出无法完成的分支")
	_ok((screen.sim.ps[0]["hand"] as Array).is_empty(), "付不起额外费用时仍应按普通方式打出")
	_ok(int(screen.sim.ready_runes(0)) == 0, "普通打出应只支付基础 2 费")

	# ④ 取消：牌留在手里，不扣费、不进场。
	_reset_ui(screen, [HASTE_CID], 4)
	screen._on_hand(0)
	screen._on_cell(1, screen.sim.DEPLOY[0])
	_ok(screen.haste_panel.visible, "取消测试：应先弹窗")
	screen._cancel_haste()
	_ok(not screen.haste_panel.visible, "取消后确认窗应关闭")
	_ok((screen.sim.ps[0]["hand"] as Array).size() == 1, "取消后牌应留在手里")
	_ok(screen.sim.units.is_empty(), "取消后不应进场")
	_ok(int(screen.sim.ready_runes(0)) == 4, "取消后不应扣符文")

	# ⑤ 旧式常驻开关已移除。
	_ok(not ("haste_btn" in screen), "旧的「急速 +1 开/关」按钮不应再存在")
	_ok(not ("haste_selected" in screen), "旧的 haste_selected 开关状态不应再存在")

	# ================= ③ 单位可直接增援己方控制的战场 =================
	# 内核（仅传列 → 旧 AI 路径）：己方控制的战场 A 应被识别为可落点。
	var sim3 = BattleSim.new(bundle, 777)
	sim3.phase = "MAIN"
	sim3.side = 0
	sim3.units.clear()
	sim3.ps[0]["hand"] = ["ogn-001-298"]
	sim3.ps[0]["rune_field"] = []
	for i in range(6):
		(sim3.ps[0]["rune_field"] as Array).append({"domain": "fury", "exhausted": false})
	sim3.ps[0]["score"] = 0
	sim3.scored = {}
	_add_unit(sim3, HASTE_CID, 0, 1, sim3.BF_ROW)   # 友方据守战场 A
	sim3.recompute_control()
	_ok(int(sim3.control[0]) == 0, "前置：战场 A 应由我方控制")
	var cells_ctrl: Array = sim3.open_bf_cells(0, "ogn-001-298")
	var saw_ctrl := false
	for cell in cells_ctrl:
		if int(cell["c"]) == 2 and int(cell["r"]) == sim3.BF_ROW:
			saw_ctrl = true
	_ok(saw_ctrl, "己方控制战场的格子应对任意单位开放")
	var ok3: bool = sim3.play_card(0, 2)   # 仅传列：应落到战场行
	var put3: Dictionary = sim3.units[-1] if not sim3.units.is_empty() else {}
	_ok(ok3 and int(put3.get("row", -1)) == sim3.BF_ROW, "单位应能直接打进己方控制的战场")
	_ok(int(sim3.ps[0]["score"]) == 0, "增援己方控制战场不应重复获得征服分")
	_ok(_logs(sim3).find("增援己方控制的战场") >= 0, "日志应说明这是增援而非新征服")

	# UI：控制战场 A 后，选中单位 → 战场格高亮 → 点它落到战场行。
	# 用法荣队长（4 费 / 无急速 / 无打开放战场）避免弹窗或其他落点能力干扰。
	_reset_ui(screen, ["ogn-015-298"], 6)
	_add_unit(screen.sim, HASTE_CID, 0, 1, screen.sim.BF_ROW)
	screen.sim.recompute_control()
	screen.sim.scored = {}
	screen.sim.ps[0]["score"] = 0
	screen.render()
	_ok(int(screen.sim.control[0]) == 0, "UI 前置：战场 A 应由我方控制")
	screen._on_hand(0)
	_ok(screen.selected_hand == 0, "选中单位应进入选落点")
	_ok(screen.reach.has("2_%d" % int(screen.sim.BF_ROW)),
		"己方控制的战场格应高亮为落点")
	screen._on_cell(2, screen.sim.BF_ROW)
	var put_ui: Dictionary = {}
	for u in screen.sim.units:
		if String(u["cid"]) == "ogn-015-298":
			put_ui = u
	_ok(not put_ui.is_empty() and int(put_ui["row"]) == screen.sim.BF_ROW,
		"点己方控制战场应把单位打到战场行")
	_ok(int(screen.sim.ps[0]["score"]) == 0, "UI 增援不应获得征服分")

	# UI：同一列点部署带仍应落在部署行（行号必须精确传递，不能被战场落点吞掉）。
	_reset_ui(screen, ["ogn-015-298"], 6)
	_add_unit(screen.sim, HASTE_CID, 0, 1, screen.sim.BF_ROW)
	screen.sim.recompute_control()
	screen.render()
	screen._on_hand(0)
	screen._on_cell(1, screen.sim.DEPLOY[0])
	put_ui = {}
	for u in screen.sim.units:
		if String(u["cid"]) == "ogn-015-298":
			put_ui = u
	_ok(not put_ui.is_empty() and int(put_ui["row"]) == int(screen.sim.DEPLOY[0]),
		"点部署带格仍应落在部署行（实际行=%d）" % int(put_ui.get("row", -99)))

	# UI：急速弹窗在战场落点也应带着行号完成支付。
	_reset_ui(screen, [HASTE_CID], 4)
	var guard := _add_unit(screen.sim, HASTE_CID, 0, 0, screen.sim.BF_ROW)
	screen.sim.recompute_control()
	screen.render()
	screen._on_hand(0)
	_ok(screen.selected_hand == 0, "急速单位打向战场前应先进入选落点")
	screen._on_cell(2, screen.sim.BF_ROW)
	_ok(screen.haste_panel.visible, "点战场落点后也应先确认费用")
	screen._haste_choice(true)
	var rushed: Dictionary = {}
	for u in screen.sim.units:
		if int(u["uid"]) != int(guard["uid"]) and String(u["cid"]) == HASTE_CID:
			rushed = u
	_ok(not rushed.is_empty() and int(rushed["row"]) == screen.sim.BF_ROW,
		"急速单位支付后应落在战场行")
	_ok(not bool(rushed.get("exhausted", true)), "急速单位在战场落点也应活跃进场")

	print("FIXES pass=%d fail=%d" % [passc, fails.size()])
	for f in fails:
		print("FAIL " + String(f))
	print("RESULT " + ("PASS" if fails.is_empty() else "FAIL"))
	root.remove_child(screen)
	screen.free()
	await process_frame
	quit(0 if fails.is_empty() else 1)


func _reset_ui(screen, hand: Array, runes: int) -> void:
	# Battle.tscn 的 _ready 会从存档重新载入手动回费设置；本测试只验证确认窗，
	# 每次 reset 都压回自动支付并清掉残留的手动支付待决。
	AppState.manual_power_pay = false
	AppState.manual_mana_pay = false
	screen.manual_pay_pending.clear()
	var sim = screen.sim
	sim.units.clear()
	sim.uid_seq = 1
	sim.winner = -1
	sim.side = 0
	sim.phase = "MAIN"
	sim.play_ban = [false, false]
	sim.plays_this_turn = [0, 0]
	sim.pending_target = {}
	sim.pending_discard = {}
	sim.pending_peek = {}
	sim.pending_alt_play = {}
	sim.pending_spell = {}
	sim.pending_counter = {}
	sim.pending_damage = {}
	sim.pending_attack = {}
	sim.pending_combat_showdown = {}
	sim.pending_battles.clear()
	sim.deferred_trigger_items.clear()
	sim.spell_chain.clear()
	sim._combat_active = false
	sim.duel_active = false
	sim.pass_count = 0
	sim.ps[0]["hand"] = hand.duplicate()
	sim.ps[0]["trash"] = []
	sim.ps[0]["score"] = 0
	sim.ps[1]["score"] = 0
	var field := []
	for i in range(runes):
		field.append({"domain": "fury", "exhausted": false})
	sim.ps[0]["rune_field"] = field
	sim.recompute_control()
	screen.selected_hand = -1
	screen.selected_uid = -1
	screen.selected_hero = false
	screen.discard_pending = false
	screen.reach.clear()
	screen.reach_attack.clear()
	screen._reset_haste_dialog()
	screen.render()