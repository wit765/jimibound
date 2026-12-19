extends "res://tests/EffectTestBase.gd"
## 专用服务器战报回归：取 user://reports 里最新的 server_*.json，
## 走开始页同一套「载入复盘」路径，验证能重建 sim 并跳到最后一帧。
## godot --headless --path . --script res://tests/verify_server_report.gd

const AppState := preload("res://scripts/AppState.gd")



func run() -> void:
	var dir := DirAccess.open("user://reports")
	if dir == null:
		print("FAIL 没有 user://reports 目录")
		quit(1)
		return
	var newest := ""
	var newest_t := -1
	for f in dir.get_files():
		if not String(f).begins_with("server_") or not String(f).ends_with(".json"):
			continue
		var t := FileAccess.get_modified_time("user://reports/" + String(f))
		if t > newest_t:
			newest_t = t
			newest = String(f)
	if newest == "":
		print("FAIL 没有 server_*.json（先跑一次专用服务器对局）")
		quit(1)
		return
	var txt := FileAccess.get_file_as_string("user://reports/" + newest)
	var parsed: Variant = JSON.parse_string(txt)
	check(typeof(parsed) == TYPE_DICTIONARY, "战报应是 JSON 对象")
	if typeof(parsed) != TYPE_DICTIONARY:
		quit(1)
		return
	var data: Dictionary = parsed
	check(String(data.get("format", "")) == "riftbound-replay", "format 应为 riftbound-replay")
	check((data.get("snapshots", []) as Array).size() >= 1, "至少 1 帧快照")
	check(not (data.get("setup", {}) as Dictionary).is_empty(), "setup 不应为空")
	check(String((data.get("meta", {}) as Dictionary).get("seed_code", "")) != "",
		"应带种子复现码")

	AppState.pending_replay = data
	AppState.replay_manual = false
	var packed: PackedScene = load("res://scenes/Battle.tscn")
	var inst: Control = packed.instantiate()
	root.add_child(inst)
	await process_frame
	await process_frame

	check(bool(inst.replay_mode), "应进入只读回放模式")
	check(inst.sim != null, "回放应重建 sim")
	if inst.sim == null:
		_finish()
		return
	check((inst.sim.custom_player_deck as Array).size() > 0
		or (inst.sim.custom_opp_deck as Array).size() > 0, "应带回双方自选卡组")
	check(String(inst.sim.legend_name_side[0]) != ""
		and String(inst.sim.legend_name_side[1]) != "", "两侧传奇名应还原")
	var snaps: Array = inst.replay_data.get("snapshots", [])
	var last := snaps.size() - 1
	if last >= 0:
		inst._replay_goto(last)
		var st: Dictionary = (snaps[last] as Dictionary).get("state", {})
		var want_hand := str(((st.get("ps", []) as Array)[0] as Dictionary).get("hand", []))
		var got_hand := str(inst.sim.ps[0]["hand"])
		check(got_hand == want_hand, "最后一帧手牌应与快照一致")
	print("REPORT ", newest, " snapshots=", snaps.size(), " pass=", passc,
		" fails=", fails.size())
	_finish()


func _finish() -> void:
	quit(0 if fails.is_empty() else 1)