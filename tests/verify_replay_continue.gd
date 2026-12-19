extends "res://tests/EffectTestBase.gd"
## 回放续战：从当前稳定帧退出只读模式，保留同种子 / 同 AI 档位，恢复可交互。
## godot --headless --path . --script res://tests/verify_replay_continue.gd

const AppState := preload("res://scripts/AppState.gd")



func run() -> void:
	var packed: PackedScene = load("res://scenes/Battle.tscn")
	var live: Control = packed.instantiate()
	root.add_child(live)
	await process_frame
	live._skip_mulligan()
	await process_frame
	var sim: Variant = live.sim
	# 推进若干动作并录快照（与真实对局录制路径一致）。
	for i in range(30):
		if int(sim.winner) != -1:
			break
		var guard := 0
		while not sim.pending_counter.is_empty() and guard < 8:
			guard += 1
			sim.decline_counter(int(sim.pending_counter.get("actor", 0)))
		if not sim.spell_chain.is_empty():
			sim._resolve_all_chain_now()
		sim._auto_resolve_pending()
		var a: Dictionary = sim.plan_action(int(sim.side))
		sim.apply_action(a)
		live._record_replay_snapshot("live%d" % i)
	var data: Dictionary = live._build_replay_data()
	var snaps: Array = data.get("snapshots", [])
	check(snaps.size() >= 2, "录制应有至少 2 帧（实际 %d）" % snaps.size())
	if snaps.size() < 2:
		_finish()
		return
	var rd: Dictionary = JSON.parse_string(JSON.stringify(data)) as Dictionary
	var meta: Dictionary = rd.get("meta", {})
	var setup: Dictionary = rd.get("setup", {})
	var want_seed := int(meta.get("seed", -1))
	var want_ai := String(setup.get("ai_strength", ""))

	# 找一个可续战的稳定帧（MAIN、未分胜负、人类侧优先）。
	var pick := -1
	for i in range(snaps.size() - 1, -1, -1):
		var st: Dictionary = (snaps[i] as Dictionary).get("state", {})
		if int(st.get("winner", -1)) == -1 and String(st.get("phase", "")) == "MAIN" \
				and int(st.get("side", -1)) == 0:
			pick = i
			break
	if pick < 0:
		# 没有人类侧帧时，退而求其次找任意 MAIN 未结束帧。
		for i in range(snaps.size() - 1, -1, -1):
			var st2: Dictionary = (snaps[i] as Dictionary).get("state", {})
			if int(st2.get("winner", -1)) == -1 and String(st2.get("phase", "")) == "MAIN":
				pick = i
				break
	check(pick >= 0, "应存在可续战的 MAIN 未结束帧")
	if pick < 0:
		_finish()
		return

	AppState.pending_replay = rd
	var rep: Control = packed.instantiate()
	root.add_child(rep)
	await process_frame
	await process_frame
	check(rep.replay_mode, "应进入只读回放")
	rep._replay_goto(pick)
	check(rep.replay_continue_btn != null and not rep.replay_continue_btn.disabled,
		"可续战帧的「继续战斗」按钮应可用")
	var snap: Dictionary = (rd.get("snapshots", []) as Array)[pick]
	var want_rng := int(snap.get("rng_state", -1))
	rep._replay_continue()
	await process_frame
	await process_frame
	check(not rep.replay_mode, "续战后应退出 replay_mode")
	check(rep.replay_bar == null, "续战后应移除回放条")
	check(rep.replay_data.is_empty(), "续战后应清空回放数据")
	check(int(rep.seed_value) == want_seed, "续战应保留原种子（%d vs %d）" % [
		int(rep.seed_value), want_seed])
	check(String(rep.sim.ai_strength) == want_ai,
		"续战应保留原 AI 档位（%s vs %s）" % [String(rep.sim.ai_strength), want_ai])
	check(int(rep.sim.rng.state) == want_rng, "续战应恢复该帧 RNG（%d vs %d）" % [
		int(rep.sim.rng.state), want_rng])
	check(String(rep.sim.phase) == "MAIN", "续战后应处于可行动的 MAIN 阶段")
	check(rep._human_turn(), "续战后人类侧应恢复可操作（若当前是人类侧帧）")

	# ---------- 选 side 1 + 对手 AI 接管 ----------
	AppState.pending_replay = rd
	var rep2: Control = packed.instantiate()
	root.add_child(rep2)
	await process_frame
	await process_frame
	rep2._replay_goto(pick)
	rep2._open_replay_continue_choice()
	await process_frame
	check(rep2.replay_continue_panel != null, "继续战斗应弹出选边面板")
	rep2._close_replay_continue_choice()
	rep2._replay_continue_as(1, true)
	await process_frame
	await process_frame
	check(String(rep2.sim.mode) == "AI", "选 side 1 + AI 对手续战后 mode 应为 AI")
	check((rep2.sim.ai_sides as Array) == [true, false],
		"应标记 side 0 AI / side 1 人类，实得 %s" % str(rep2.sim.ai_sides))
	check(rep2._view_side() == 1, "续战视角应切到 side 1，实得 %d" % rep2._view_side())
	check((rep2.sim.damage_assign_ui and rep2.sim.damage_assign_hotseat),
		"续战后应恢复交互式伤害分配")

	_finish()


func _finish() -> void:
	if fails.is_empty():
		printerr("[replay_continue] 通过 %d / 失败 0" % passc)
		quit(0)
	else:
		for f in fails:
			printerr("  FAIL: " + String(f))
		printerr("[replay_continue] 通过 %d / 失败 %d" % [passc, fails.size()])
		quit(1)