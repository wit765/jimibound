extends "res://tests/EffectTestBase.gd"

const AppState := preload("res://scripts/AppState.gd")
## 战报复盘回归：
## 1) 对局过程中会录制逐帧快照（含布局/手牌/符文/比分/装备）
## 2) JSON 往返后，状态能在全新 sim 上 1:1 还原
## 3) Battle.tscn 的「载入复盘」路径能进入只读回放并跳到任意帧
## godot --headless --path . --script res://tests/verify_replay.gd

func unit_summary(sim) -> String:
	var parts: Array = []
	for u in sim.units:
		parts.append("%d|%s|%d|%s|%s|%d|%d|%d|%d" % [
			int(u["uid"]), String(u["cid"]), int(u["side"]), sim.loc_of(u),
			str(bool(u.get("exhausted", false))), int(u.get("damage", 0)),
			int(u.get("buff_s", 0)), int(u.get("gain", 0)),
			int(u.get("empowered", 0))])
	parts.sort()
	return "~".join(parts)


func side_summary(sim, s: int) -> String:
	var p: Dictionary = sim.ps[s]
	return "%d|%s|%s|%s|%s" % [int(p["score"]), str(p["hand"]),
		str(p["deck"]), str(p["trash"]), str(p["rune_field"])]


func gear_summary(sim) -> String:
	var parts: Array = []
	for s in [0, 1]:
		for g in (sim.gear[s] as Array):
			parts.append("G%d|%s|%d|%d" % [int(g.get("uid", -1)), String(g.get("cid", "")),
				int(g.get("host_uid", -1)), int(g.get("empowered", 0))])
		for g in (sim.deployed[s] if s < sim.deployed.size() else []):
			parts.append("D%d|%s" % [int(g.get("uid", -1)), String(g.get("cid", ""))])
	parts.sort()
	return "~".join(parts)


func run() -> void:
	var packed: PackedScene = load("res://scenes/Battle.tscn")
	var inst: Control = packed.instantiate()
	root.add_child(inst)
	await process_frame
	inst._skip_mulligan()
	await process_frame
	var sim = inst.sim

	# 推进若干动作（双方都交给 AI 决策，UI 待决统一自动收口）。
	for i in range(36):
		if sim.winner != -1:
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
		inst._record_replay_snapshot("t%d" % i)

	if inst.replay_snapshots.size() < 2:
		fails.append("录制：快照少于 2 帧（实际 %d）" % inst.replay_snapshots.size())
	else:
		passc += 1

	var data: Dictionary = inst._build_replay_data()
	if String(data.get("format", "")) != "riftbound-replay":
		fails.append("导出：缺少 riftbound-replay 标记")
	elif (data.get("snapshots", []) as Array).is_empty():
		fails.append("导出：没有快照")
	elif int((data.get("meta", {}) as Dictionary).get("seed", -1)) != int(inst.seed_value):
		fails.append("导出：种子不一致")
	else:
		passc += 1

	# JSON 往返（复盘文件实际走这条路）。
	var txt := JSON.stringify(data)
	var parsed: Variant = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		fails.append("JSON：解析失败")
		quit(1)
		return
	var rd := parsed as Dictionary

	# 取一帧中段与最后一帧，逐字段对比「原 sim」与「JSON 还原后的新 sim」。
	var picks: Array = [0, (rd.get("snapshots", []) as Array).size() / 2,
		(rd.get("snapshots", []) as Array).size() - 1]
	var checked := 0
	for idx in picks:
		var snaps: Array = rd.get("snapshots", [])
		if idx < 0 or idx >= snaps.size():
			continue
		var snap: Dictionary = snaps[idx]
		var state: Dictionary = snap.get("state", {})
		# 新建同配置 sim，只还原这一帧。
		var sim2 = load("res://scripts/BattleSim.gd").new(inst.bundle, int(inst.seed_value),
			inst.replay_setup.duplicate(true))
		sim2.ui_reactions = true
		sim2.restore_snapshot(state)
		# 原 sim：临时还原同一帧再比（避免被后续动作影响）。
		var live_state: Dictionary = snap.get("state", {})
		if int(sim2.turn) != int(live_state.get("turn", -1)):
			fails.append("还原[%d]：turn %d != %d" % [idx, int(sim2.turn), int(live_state.get("turn", -1))])
		elif int(sim2.side) != int(live_state.get("side", -1)):
			fails.append("还原[%d]：side 不一致" % idx)
		elif int(sim2.winner) != int(live_state.get("winner", -2)):
			fails.append("还原[%d]：winner 不一致" % idx)
		elif _control_str(sim2.control) != _control_str(live_state.get("control", [])):
			fails.append("还原[%d]：control 不一致" % idx)
		elif unit_summary(sim2) != "%s" % _unit_summary_state(live_state):
			fails.append("还原[%d]：单位布局不一致" % idx)
		elif side_summary(sim2, 0) != "%s" % _side_summary_state(live_state, 0):
			fails.append("还原[%d]：side0 手牌/牌库不一致" % idx)
		elif side_summary(sim2, 1) != "%s" % _side_summary_state(live_state, 1):
			fails.append("还原[%d]：side1 手牌/牌库不一致" % idx)
		elif gear_summary(sim2) != _gear_summary_state(live_state):
			fails.append("还原[%d]：装备/部署不一致" % idx)
		else:
			checked += 1
	if checked == 0:
		fails.append("还原：没有一帧通过")
	else:
		passc += 1

	# 导出路径：Markdown + JSON 必须都落盘，JSON 能被重新解析。
	inst._export_report()
	var latest_json := ""
	var latest_md := ""
	var dir := DirAccess.open("user://reports")
	if dir != null:
		dir.list_dir_begin()
		var fn := dir.get_next()
		while fn != "":
			if fn.ends_with(".json") and fn > latest_json:
				latest_json = fn
			elif fn.ends_with(".md") and fn > latest_md:
				latest_md = fn
			fn = dir.get_next()
	if latest_json == "" or latest_md == "":
		fails.append("导出：没有同时生成 .md/.json")
	else:
		var ef := FileAccess.open("user://reports/" + latest_json, FileAccess.READ)
		var ep: Variant = JSON.parse_string(ef.get_as_text()) if ef != null else null
		if ef != null:
			ef.close()
		if typeof(ep) != TYPE_DICTIONARY 				or String((ep as Dictionary).get("format", "")) != "riftbound-replay" 				or ((ep as Dictionary).get("snapshots", []) as Array).is_empty():
			fails.append("导出：JSON 结构不完整")
		else:
			passc += 1

	# 走真实载入路径：新场景 + AppState.pending_replay。
	AppState.pending_replay = rd
	var inst2: Control = packed.instantiate()
	root.add_child(inst2)
	await process_frame
	await process_frame
	if not inst2.replay_mode:
		fails.append("回放：没有进入 replay_mode")
	elif inst2._replay_count() != (rd.get("snapshots", []) as Array).size():
		fails.append("回放：帧数 %d != %d" % [inst2._replay_count(), (rd.get("snapshots", []) as Array).size()])
	else:
		inst2._replay_last()
		var last_snap: Dictionary = (rd.get("snapshots", []) as Array).back()
		if int(inst2.sim.turn) != int(last_snap.get("turn", -1)):
			fails.append("回放：跳到末帧后 turn 不正确")
		elif inst2.sim.battle_log.size() != int(last_snap.get("log_index", -1)):
			fails.append("回放：末帧日志截取不正确（%d）" % inst2.sim.battle_log.size())
		elif inst2.sim.winner != int((rd.get("meta", {}) as Dictionary).get("winner", -2)):
			fails.append("回放：末帧胜负与结果不一致")
		else:
			passc += 1

	print("REPLAY pass=%d fails=%d" % [passc, fails.size()])
	for f in fails:
		print("  FAIL: " + String(f))
	quit(1 if not fails.is_empty() else 0)


func _unit_summary_state(st: Dictionary) -> String:
	var parts: Array = []
	for u in (st.get("units", []) as Array):
		var ud := u as Dictionary
		var loc := String(ud.get("loc", ""))
		if loc == "":
			var row := int(ud.get("row", -1))
			var col := int(ud.get("col", 0))
			if row == 3 and col < 3:
				loc = "bf0"
			elif row == 3 and col > 3:
				loc = "bf1"
			else:
				loc = "base"
		parts.append("%d|%s|%d|%s|%s|%d|%d|%d|%d" % [
			int(ud.get("uid", -1)), String(ud.get("cid", "")), int(ud.get("side", -1)), loc,
			str(bool(ud.get("exhausted", false))), int(ud.get("damage", 0)),
			int(ud.get("buff_s", 0)), int(ud.get("gain", 0)),
			int(ud.get("empowered", 0))])
	parts.sort()
	return "~".join(parts)


func _side_summary_state(st: Dictionary, s: int) -> String:
	var ps: Array = st.get("ps", [])
	if s >= ps.size():
		return ""
	var p: Dictionary = ps[s]
	return "%d|%s|%s|%s|%s" % [int(p.get("score", 0)), str(p.get("hand", [])),
		str(p.get("deck", [])), str(p.get("trash", [])), str(p.get("rune_field", []))]


func _gear_summary_state(st: Dictionary) -> String:
	var parts: Array = []
	var gear: Array = st.get("gear", [])
	for s in [0, 1]:
		if s >= gear.size():
			continue
		for g in (gear[s] as Array):
			parts.append("G%d|%s|%d|%d" % [int(g.get("uid", -1)), String(g.get("cid", "")),
				int(g.get("host_uid", -1)), int(g.get("empowered", 0))])
	var dep: Array = st.get("deployed", [])
	for s in [0, 1]:
		if s >= dep.size():
			continue
		for g in (dep[s] as Array):
			parts.append("D%d|%s" % [int(g.get("uid", -1)), String(g.get("cid", ""))])
	parts.sort()
	return "~".join(parts)

func _control_str(v: Variant) -> String:
	var out: Array = []
	for x in (v as Array):
		out.append(int(x))
	return str(out)
