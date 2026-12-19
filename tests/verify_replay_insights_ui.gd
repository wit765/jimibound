extends "res://tests/EffectTestBase.gd"
## 回放页「复盘分析」浮层回归（仿符文知知报告页）：
## 1) 官方回放进回放模式后，回放条有「复盘分析」入口
## 2) 打开浮层：逐回合曲线 / 步进台 / 表现检查 / 战场得分 / 回合表都建出来
## 3) 选回合会同步把回放定位到该回合末帧
## 4) 视角切换后曲线/标题/胜率变化按另一侧口径翻转
## 5) 关闭 / 退出复盘会释放浮层，缓存可复用
## godot --headless --path . --script res://tests/verify_replay_insights_ui.gd

const AppState := preload("res://scripts/AppState.gd")
const RiftatlasReplay := preload("res://scripts/RiftatlasReplay.gd")


func _sample_file() -> String:
	var dir := DirAccess.open("res://")
	if dir == null:
		return ""
	var best := ""
	for fn in dir.get_files():
		var s := String(fn)
		if s.begins_with("riftatlas-replay-") and s.ends_with(".json"):
			if best == "" or s > best:
				best = s
	return ("res://" + best) if best != "" else ""


func run() -> void:
	var path := _sample_file()
	if path == "":
		print("REPLAY_INSIGHTS_UI: 根目录没有官方回放样例，跳过")
		quit(0)
		return
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	check(typeof(raw) == TYPE_DICTIONARY, "读取官方回放 %s" % path.get_file())
	if typeof(raw) != TYPE_DICTIONARY:
		finish("verify_replay_insights_ui")
		return
	var conv := RiftatlasReplay.to_replay(raw as Dictionary)
	check(not conv.is_empty(), "官方回放转换成功")
	AppState.pending_replay = conv
	var inst: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(inst)
	await process_frame
	await process_frame
	check(inst.replay_mode, "进入回放模式")
	check(inst.replay_insights_btn != null, "回放条有「复盘分析」按钮")
	check(inst.replay_insights_btn.text == "复盘分析", "按钮文案正确")
	var bar_h: Control = inst.replay_bar.get_child(0) as Control
	check(bar_h != null and bar_h.get_combined_minimum_size().x <= bar_h.size.x + 0.5,
		"回放条内容宽度不溢出（需要 %s / 可用 %s）" % [
			str(bar_h.get_combined_minimum_size().x) if bar_h != null else "?",
			str(bar_h.size.x) if bar_h != null else "?"])

	inst._open_replay_insights()
	await process_frame
	await process_frame
	var panel: Control = inst.replay_insights_panel
	check(panel != null and is_instance_valid(panel), "复盘分析浮层已打开")
	if panel == null:
		inst.queue_free()
		await process_frame
		finish("verify_replay_insights_ui")
		return
	var ins: Dictionary = panel.analysis
	var turns: Array = ins.get("turns", [])
	check(turns.size() > 0, "分析逐回合 %d 条" % turns.size())
	check(panel._win_chart != null and panel._win_chart.turns.size() == turns.size(),
		"胜率曲线挂载逐回合数据")
	check(panel._res_chart != null, "资源差距走势图已建出")
	check(panel._stepper_title != null and panel._stepper_title.text.find("第 ") >= 0,
		"步进台标题：%s" % panel._stepper_title.text)
	check(panel._turn_rows.size() == turns.size(),
		"逐回合复盘表 %d 行" % panel._turn_rows.size())
	check(panel._turn_list != null and is_instance_valid(panel._turn_list),
		"逐回合轴线列表已建出（100%→0% 轴线/中轴方块/色带）")
	var has_th := false
	for tv in turns:
		if typeof((tv as Dictionary).get("tactic_history", null)) == TYPE_DICTIONARY \
				and not ((tv as Dictionary)["tactic_history"] as Dictionary).is_empty():
			has_th = true
			break
	check(has_th, "逐回合带真人对局相似局面打法倾向 tactic_history")
	var meta: Dictionary = ins.get("meta", {})
	var legends: Array = meta.get("legends", [])
	check(legends.size() == 2 and String(legends[0]) != "", "头部传奇信息：%s" % str(legends))
	var perf: Array = ins.get("performance", [])
	check(perf.size() == 2, "表现检查双方各一条")

	# 选到 T6（样例 HZ5A2 里最大的转折回合）；文件没有 T6 时退到第 3 回合。
	var idx: int = int(panel.call("_index_of_turn", 6))
	if idx < 0:
		idx = mini(2, turns.size() - 1)
	var tr: Dictionary = turns[idx]
	var turn_no := int(tr.get("turn", 0))
	panel._select_turn(idx)
	await process_frame
	check(panel.current_turn_idx == idx, "选中回合 idx=%d" % idx)
	check(panel._stepper_title.text.find("第 %d 回合" % turn_no) >= 0,
		"步进台标题跟随选中回合：%s" % panel._stepper_title.text)
	var snaps: Array = conv.get("snapshots", [])
	var cur_snap: Dictionary = snaps[clampi(int(inst.replay_index), 0, snaps.size() - 1)]
	check(int(cur_snap.get("turn", -1)) == turn_no,
		"回放同步定位到 T%d 的帧（当前 turn=%d）" % [turn_no, int(cur_snap.get("turn", -1))])
	check(int(cur_snap.get("side", -1)) == int(tr.get("actor", -1)) or bool(tr.get("is_first_rated", false)),
		"定位优先取本回合行动方末帧")

	# 视角切换：标题/曲线/胜率变化翻转
	var delta0 := int(tr.get("delta_pct", 0))
	panel._set_view_side(1)
	await process_frame
	check(panel.view_side == 1, "视角切到红方")
	check(panel._win_title.text.find("红方胜率") >= 0, "曲线标题切换为红方视角")
	check(panel._win_chart.view_side == 1, "曲线数据按红方视角")
	check(panel._view_delta(tr) == -delta0, "胜率变化随视角取反")
	panel._set_view_side(0)
	await process_frame
	check(panel.view_side == 0 and panel._win_title.text.find("蓝方胜率") >= 0,
		"视角切回蓝方")

	# 步进：上一回合 / 下一回合
	if idx > 0:
		panel._step_turn(-1)
		await process_frame
		check(panel.current_turn_idx == idx - 1, "上一回合")
		panel._step_turn(1)
		await process_frame
		check(panel.current_turn_idx == idx, "下一回合")
	# 表格点击入口与曲线点击入口共用选中逻辑
	panel._on_chart_turn_clicked(0)
	await process_frame
	check(panel.current_turn_idx == 0, "曲线/表格选回合")
	panel._select_turn(idx)
	await process_frame

	# 关闭：浮层释放、回放仍在
	panel.close()
	await process_frame
	await process_frame
	check(inst.replay_insights_panel == null, "关闭后引用清空")
	check(inst.replay_mode, "关闭浮层后仍在回放模式")
	var cached: Dictionary = inst._replay_insights_cache.get("ins", {}) as Dictionary
	check(not cached.is_empty(), "分析结果已缓存")

	# 再次打开复用缓存，随后用回放页入口关闭
	inst._open_replay_insights()
	await process_frame
	var panel2: Control = inst.replay_insights_panel
	check(panel2 != null and is_instance_valid(panel2), "可重新打开")
	check(panel2 != null and is_same(panel2.analysis, cached),
		"重新打开复用同一份缓存分析")
	if panel2 != null:
		check(panel2._turn_rows.size() == turns.size(), "重开浮层回合表重新建出")
	inst._close_replay_insights()
	await process_frame
	await process_frame
	check(inst.replay_insights_panel == null, "退出入口也会释放浮层")

	inst.queue_free()
	await process_frame

	# 回放选择页（首页）入口：不走回放页，直接打开复盘分析并缓存
	var start_inst: Control = load("res://scenes/Start.tscn").instantiate()
	root.add_child(start_inst)
	await process_frame
	await process_frame
	check(start_inst.replay_insights_btn != null, "回放选择页有「复盘分析」按钮")
	if start_inst.replay_insights_btn != null:
		check(start_inst.replay_insights_btn.text == "复盘分析", "选择页按钮文案正确")
	start_inst.report_recs = [{"path": path, "name": path.get_file(), "data": conv, "meta": conv.get("meta", {})}]
	start_inst.selected_report_path = path
	start_inst._open_replay_insights_from_list()
	await process_frame
	await process_frame
	var sp: Control = start_inst.replay_insights_panel
	check(sp != null and is_instance_valid(sp), "回放选择页可直接打开复盘分析浮层")
	if sp != null:
		check(sp.screen_ref == null, "选择页打开时无回放定位目标")
		check(sp._win_chart != null and sp._win_chart.turns.size() == turns.size(), "选择页浮层曲线数据完整")
		check(sp._turn_list != null and sp._turn_rows.size() == turns.size(), "选择页浮层逐回合轴线建出")
		sp.close()
		await process_frame
		await process_frame
		check(start_inst.replay_insights_panel == null, "选择页浮层关闭后引用清空")
		check(not start_inst._replay_insights_cache.is_empty(), "选择页分析结果已缓存")
	start_inst.queue_free()
	await process_frame
	finish("verify_replay_insights_ui")