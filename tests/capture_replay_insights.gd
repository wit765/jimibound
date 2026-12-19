extends SceneTree
## 复盘分析浮层截图验收（仿符文知知报告页）。
## 用法：godot --path . --script res://tests/capture_replay_insights.gd
## 产出：proto/_replay_insights.png / proto/_replay_insights_red.png

const AppState := preload("res://scripts/AppState.gd")
const RiftatlasReplay := preload("res://scripts/RiftatlasReplay.gd")


func _wait(n: int) -> void:
	for i in range(n):
		await process_frame


func _shot(path: String) -> void:
	var img: Image = root.get_texture().get_image()
	print("CAPTURE %s err=%d size=%s" % [path, img.save_png(path), str(img.get_size())])


func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await process_frame
	var path := ""
	var best := ""
	for fn in DirAccess.get_files_at("res://"):
		if String(fn).begins_with("riftatlas-replay-") and String(fn).ends_with(".json"):
			if best == "" or String(fn) < best:
				best = String(fn)
	if best != "":
		path = "res://" + best
	if path == "":
		print("NO SAMPLE")
		quit(1)
		return
	var raw: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(raw) != TYPE_DICTIONARY:
		print("BAD JSON")
		quit(1)
		return
	var conv := RiftatlasReplay.to_replay(raw)
	AppState.pending_replay = conv
	var inst: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(inst)
	await _wait(14)
	_shot("res://proto/_replay_bar.png")
	inst._open_replay_insights()
	await _wait(12)
	var panel: Control = inst.replay_insights_panel
	print("PANEL %s" % str(panel != null))
	if panel != null:
		_shot("res://proto/_replay_insights_init.png")
		panel._select_turn(5)
		await _wait(10)
		_shot("res://proto/_replay_insights.png")
		panel._set_view_side(1)
		await _wait(8)
		_shot("res://proto/_replay_insights_red.png")
		panel._set_view_side(0)
		await _wait(4)
		# 往下滚看步进台 / 本局表现 / 战场得分 / 逐回合轴线
		panel._scroll.scroll_vertical = 620
		await _wait(6)
		_shot("res://proto/_replay_insights_stepper.png")
		panel._scroll.scroll_vertical = 1500
		await _wait(6)
		_shot("res://proto/_replay_insights_perf.png")
		panel._scroll.scroll_vertical = 2450
		await _wait(6)
		_shot("res://proto/_replay_insights_bf.png")
		panel._scroll.scroll_vertical = 3300
		await _wait(6)
		_shot("res://proto/_replay_insights_table.png")
		panel._scroll.scroll_vertical = 4200
		await _wait(6)
		_shot("res://proto/_replay_insights_turns2.png")
		var pdf_path := ProjectSettings.globalize_path("res://proto/_replay_insights_test.pdf")
		var pdf_res: Dictionary = await panel.export_pdf_to_path(pdf_path)
		print("PDF ", str(pdf_res))
	if inst != null and is_instance_valid(inst):
		inst.queue_free()
		await _wait(2)
	# 回放选择页：底部「复盘分析」入口
	var start_inst: Control = load("res://scenes/Start.tscn").instantiate()
	root.add_child(start_inst)
	await _wait(8)
	start_inst._toggle_replay_drawer()
	await _wait(6)
	_shot("res://proto/_replay_select.png")
	print("DONE")
	quit(0)