extends "res://tests/EffectTestBase.gd"
## 回归：[百炼] 是「你可以选择」。
##   1) 人类：弹出「装哪件武装 / 不装配」，选「不装配」后装备不贴附；
##   2) 人类：也可以主动选择某一件武装并贴附；
##   3) AI / 无头：不走确认队列，自动装配收益最高的一件；
##   4) 没有可装配武装时不弹确认。
## godot --headless --path . --script res://tests/verify_weaponmaster_decline.gd

## 武装强袭者：6 费 6 战力，带 [百炼]。
const WM_UNIT := "sfd-002-221"
const GEAR_A := "sfd-009-221"   # 锯齿短匕 [装配]
const GEAR_B := "sfd-124-221"   # 多兰之戒 [装配]


func mk(ui: bool = true, mode: String = "hotseat") -> Variant:
	var s: Variant = et_mk(mode)
	s.ui_reactions = ui
	s.phase = "MAIN"
	s.side = 0
	s.winner = -1
	for cid in [WM_UNIT, GEAR_A, GEAR_B]:
		if s.cards.has(cid):
			(s.cards[cid] as Dictionary)["legal"] = true
	return s


func add_host(sim: Variant) -> Dictionary:
	return et_add_unit(sim, WM_UNIT, 0, sim._first_deploy_col(0), sim.DEPLOY[0])


func pick_action_index(acts: Array, typ: String, gear_uid: int = -1) -> int:
	for i in range(acts.size()):
		var a: Dictionary = acts[i]
		if String(a.get("type", "")) != typ:
			continue
		if gear_uid >= 0 and int(a.get("gear_uid", -1)) != gear_uid:
			continue
		return i
	return -1


func run() -> void:
	# ---------- 1 人类选择「不装配」→ 装备不贴附 ----------
	var s1: Variant = mk(true)
	var host1 := add_host(s1)
	var g1 := et_add_gear(s1, GEAR_A, 0)
	s1._weaponmaster_attach(0, int(host1["uid"]))
	check(s1.pending_target.is_empty(), "1a 人类确认前不应自动装配")
	check(s1.pending_weaponmaster.size() == 1, "1b 人类应进入 [百炼] 确认队列")
	s1._process_weaponmaster_queue()
	check(String(s1.pending_target.get("kind", "")) == "choice",
		"1c 应弹出 [百炼] 选择窗")
	var opts1: Array = s1.pending_target.get("options", [])
	var acts1: Array = s1.pending_target.get("option_actions", [])
	check(opts1.size() == 2, "1d 应列出 1 件武装 + 不装配（实际 %d）" % opts1.size())
	check(String(opts1[opts1.size() - 1]) == "不装配", "1e 最后一项应是「不装配」")
	var skip_i := pick_action_index(acts1, "weaponmaster_skip")
	check(skip_i >= 0 and skip_i == acts1.size() - 1, "1f 应能找到「不装配」动作")
	check(int(g1.get("host_uid", -1)) == -1, "1g 选择前装备仍未贴附")
	check(s1.resolve_target_index(0, skip_i), "1h 提交「不装配」应成功")
	check(int(g1.get("host_uid", -1)) == -1, "1i 选择不装配后装备不应贴附")
	check(s1.pending_weaponmaster.is_empty(), "1j 确认队列应清空")
	check(s1.pending_target.is_empty(), "1k 选择后不应残留待决窗")

	# ---------- 2 人类主动选择某件武装 → 贴附 ----------
	var s2: Variant = mk(true)
	var host2 := add_host(s2)
	var g2a := et_add_gear(s2, GEAR_A, 0)
	var g2b := et_add_gear(s2, GEAR_B, 0)
	s2._weaponmaster_attach(0, int(host2["uid"]))
	s2._process_weaponmaster_queue()
	var acts2: Array = s2.pending_target.get("option_actions", [])
	var pick2 := pick_action_index(acts2, "weaponmaster_pick", int(g2b["uid"]))
	check(pick2 >= 0, "2a 第二件武装应可被选择")
	check(s2.resolve_target_index(0, pick2), "2b 提交选择的武装应成功")
	check(int(g2b.get("host_uid", -1)) == int(host2["uid"]),
		"2c 选中的武装应贴附到宿主")
	check(int(g2a.get("host_uid", -1)) == -1, "2d 未选中的武装不应贴附")

	# ---------- 3 AI / 无头：自动装配，不弹确认 ----------
	var s3: Variant = mk(false)
	var host3 := add_host(s3)
	var g3 := et_add_gear(s3, GEAR_A, 0)
	s3._weaponmaster_attach(0, int(host3["uid"]))
	check(s3.pending_weaponmaster.is_empty(), "3a AI 不应进入人类确认队列")
	check(s3.pending_target.is_empty(), "3b AI 不应弹选择窗")
	check(int(g3.get("host_uid", -1)) == int(host3["uid"]),
		"3c AI 应自动把武装装配到宿主")

	# ---------- 4 没有可装配武装 → 不弹确认、不报错 ----------
	var s4: Variant = mk(true)
	var host4 := add_host(s4)
	s4._weaponmaster_attach(0, int(host4["uid"]))
	check(s4.pending_weaponmaster.is_empty(), "4a 无武装时不应进入队列")
	check(s4.pending_target.is_empty(), "4b 无武装时不应弹选择窗")

	# ---------- 5 目标单位已离场 → 确认队列安全跳过 ----------
	var s5: Variant = mk(true)
	var host5 := add_host(s5)
	et_add_gear(s5, GEAR_A, 0)
	s5._weaponmaster_attach(0, int(host5["uid"]))
	check(s5.pending_weaponmaster.size() == 1, "5a 应先入队")
	s5.units.erase(host5)
	s5._process_weaponmaster_queue()
	check(s5.pending_weaponmaster.is_empty(), "5b 单位离场后队列应被跳过")
	check(s5.pending_target.is_empty(), "5c 单位离场后不应弹窗")

	finish("verify_weaponmaster_decline")