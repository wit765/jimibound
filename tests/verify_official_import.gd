extends "res://tests/EffectTestBase.gd"
## 官方 RiftAtlas 回放导入本项目（战报回放 / 种子导入 / 同牌序开局 / 导出战报）兼容回归：
## 1) 开始页「导入 JSON」：官方回放复制到 user://reports、出现在战报列表并选中
## 2) 种子导入输入框直接粘贴官方回放 JSON → 解析出带 opening 的载荷
## 3) 官方回放在只读回放页「导出战报」：产出的 riftbound-replay JSON 含 seed_code（可再复现）
## 4) 选中官方回放「同牌序开局」→ AppState.pending_seed 带 opening（不再被拒绝）
## godot --headless --path . --script res://tests/verify_official_import.gd

const AppState := preload("res://scripts/AppState.gd")
const RiftatlasReplay := preload("res://scripts/RiftatlasReplay.gd")
const SeedCode := preload("res://scripts/SeedCode.gd")


func _official_text() -> String:
	var dir := DirAccess.open("res://")
	for fn in dir.get_files():
		if String(fn).begins_with("riftatlas-replay-") and String(fn).ends_with(".json"):
			return FileAccess.get_file_as_string("res://" + String(fn))
	return ""


func run() -> void:
	var txt := _official_text()
	if txt == "":
		print("OFFICIAL_IMPORT: 根目录没有官方回放样例，跳过")
		quit(0)
		return
	var start: Control = load("res://scenes/Start.tscn").instantiate()
	root.add_child(start)
	await process_frame
	await process_frame

	# 1) 导入 JSON（用 user:// 下临时文件，导入后清理本次生成的两份文件）
	var tmp_rel := "user://__verify_official_import_%d.json" % Time.get_ticks_msec()
	var tf := FileAccess.open(tmp_rel, FileAccess.WRITE)
	tf.store_string(txt)
	tf.close()
	var tmp_abs := ProjectSettings.globalize_path(tmp_rel)
	start._on_replay_import_file(tmp_abs)
	await process_frame
	var sel := String(start.selected_report_path)
	check(sel.begins_with("user://reports/"), "导入：复制进 user://reports（%s）" % sel)
	check(FileAccess.file_exists(sel), "导入：目标文件存在")
	var rec: Variant = start._find_report(sel)
	check(rec != null, "导入：列表选中项可查到")
	var rec_data: Dictionary = {}
	if rec != null:
		var meta: Dictionary = (rec as Dictionary)["meta"]
		rec_data = (rec as Dictionary)["data"] as Dictionary
		check(String(meta.get("source", "")) == "riftatlas-replay", "导入：meta.source 标记为官方回放")
		check(not (rec_data.get("opening", {}) as Dictionary).is_empty(),
			"导入：转换结果带 opening 牌序（%d 帧%%）" % (rec_data.get("snapshots", []) as Array).size())
		# 2) 种子导入解析：直接粘贴官方 JSON 原文
		var payload_in: Dictionary = start._resolve_seed_input(txt)
		check(not payload_in.is_empty()
			and (payload_in.get("setup", {}) as Dictionary).has("opening"),
			"种子导入：粘贴官方回放 JSON 解析出带 opening 的载荷")
		check(String((payload_in.get("setup", {}) as Dictionary).get("mode", "")) == "AI",
			"种子导入：载荷为 AI 模式（玩家 vs AI）")

		# 3) 官方回放只读回放 →「导出战报」→ 本机 riftbound-replay（带 seed_code）
		var packed: PackedScene = load("res://scenes/Battle.tscn")
		AppState.pending_replay = rec_data
		var rep: Control = packed.instantiate()
		root.add_child(rep)
		await process_frame
		await process_frame
		check(rep.replay_mode, "导出：进入只读回放")
		rep._replay_last()
		await process_frame
		rep._export_report(true)
		var base := String(rep._last_report_base)
		check(base != "", "导出：生成战报文件 %s" % base)
		if base != "":
			var jpath := "user://reports/%s.json" % base
			var mpath := "user://reports/%s.md" % base
			var jtxt := FileAccess.get_file_as_string(jpath)
			var mdtxt := FileAccess.get_file_as_string(mpath)
			var jd_v: Variant = JSON.parse_string(jtxt)
			check(typeof(jd_v) == TYPE_DICTIONARY
				and String((jd_v as Dictionary).get("format", "")) == "riftbound-replay",
				"导出：产物是 riftbound-replay JSON")
			if typeof(jd_v) == TYPE_DICTIONARY:
				var jmeta: Dictionary = (jd_v as Dictionary).get("meta", {})
				var sc := String(jmeta.get("seed_code", ""))
				check(sc.begins_with("SEED1-"), "导出：含可复现种子码")
				var sd := SeedCode.decode(sc)
				var sd_setup: Dictionary = sd.get("setup", {}) as Dictionary if not sd.is_empty() else {}
				check(not sd.is_empty() and not (sd_setup.get("opening", {}) as Dictionary).is_empty(),
					"导出：种子码内含官方开局牌序")
			check(mdtxt.find("## 种子复现") >= 0 and mdtxt.find("## 战报") >= 0,
				"导出：Markdown 章节完整")
			DirAccess.remove_absolute(ProjectSettings.globalize_path(jpath))
			DirAccess.remove_absolute(ProjectSettings.globalize_path(mpath))
		rep.queue_free()
		await process_frame

	DirAccess.remove_absolute(tmp_abs)
	if sel.begins_with("user://reports/"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(sel))
	start.queue_free()
	await process_frame

	# 4) 「同牌序开局」入口：官方回放数据经 StartScreen 的载荷构建不再被拒绝（不实际切场景）
	var start2: Control = load("res://scenes/Start.tscn").instantiate()
	root.add_child(start2)
	await process_frame
	await process_frame
	var payload: Dictionary = start2._replay_seed_payload(rec_data)
	check(not payload.is_empty() and (payload.get("setup", {}) as Dictionary).has("opening"),
		"同牌序开局：官方回放数据可生成带 opening 的载荷")
	check(String((payload.get("setup", {}) as Dictionary).get("mode", "")) == "AI",
		"同牌序开局：载荷按 AI 模式开局")
	finish("verify_official_import")
