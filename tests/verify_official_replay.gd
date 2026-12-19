extends "res://tests/EffectTestBase.gd"

const AppState := preload("res://scripts/AppState.gd")
const RiftatlasReplay := preload("res://scripts/RiftatlasReplay.gd")
const ReplayInsights := preload("res://scripts/ReplayInsights.gd")
const SeedCode := preload("res://scripts/SeedCode.gd")
const BattleSim := preload("res://scripts/BattleSim.gd")
## RiftAtlas 官方回放（riftatlas-replay v2，根目录三份样例）导入回归：
## 1) 节点表解码 + 转换成本机 riftbound-replay v1
## 2) 转换后的牌表/符文/战场能建 BattleSim，逐帧 snapshot 能 restore
## 3) 真实载入路径（AppState.pending_replay）进入只读回放，帧数/末帧结果一致
## 4) 官方回放禁用「继续战斗」
## godot --headless --path . --script res://tests/verify_official_replay.gd

func _sample_files() -> Array:
	var out: Array = []
	var dir := DirAccess.open("res://")
	if dir == null:
		return out
	for fn in dir.get_files():
		if String(fn).begins_with("riftatlas-replay-") and String(fn).ends_with(".json"):
			out.append("res://" + String(fn))
	out.sort()
	return out


func run() -> void:
	var files := _sample_files()
	if files.is_empty():
		print("OFFICIAL_REPLAY: 根目录没有 riftatlas-replay-*.json 样例，跳过")
		quit(0)
		return
	check(files.size() >= 1, "找到官方回放样例：%d 份" % files.size())

	var converted_list: Array = []
	for path in files:
		var txt := FileAccess.get_file_as_string(String(path))
		var parsed: Variant = JSON.parse_string(txt)
		if typeof(parsed) != TYPE_DICTIONARY:
			fails.append("%s：JSON 解析失败" % path)
			continue
		var raw: Dictionary = parsed
		check(RiftatlasReplay.is_official(raw), "%s：识别为 riftatlas-replay" % String(path).get_file())

		var conv := RiftatlasReplay.to_replay(raw)
		if conv.is_empty():
			fails.append("%s：转换为空" % path)
			continue
		converted_list.append(conv)
		check(String(conv.get("format", "")) == "riftbound-replay", "%s：输出 riftbound-replay" % String(path).get_file())
		var meta: Dictionary = conv.get("meta", {})
		var snaps: Array = conv.get("snapshots", [])
		check(snaps.size() > 10, "%s：快照 %d 帧" % [String(path).get_file(), snaps.size()])
		check(String(meta.get("source", "")) == "riftatlas-replay", "meta.source 标记")
		var log_arr: Array = conv.get("log", [])
		check(log_arr.size() > 10, "合并日志 %d 条" % log_arr.size())
		var last_snap: Dictionary = snaps.back()
		check(int((last_snap.get("state", {}) as Dictionary).get("winner", -2)) == int(meta.get("winner", -3)),
			"末帧 winner 与 meta 一致")
		check(int(last_snap.get("log_index", -1)) == log_arr.size(), "末帧 log_index 覆盖完整日志")

		# 牌表 / 符文全部映射成了本地卡 id
		var decks: Dictionary = conv.get("decks", {})
		check((decks.get("side0", []) as Array).size() >= 20, "side0 牌表 %d 张" % (decks.get("side0", []) as Array).size())
		check((decks.get("side1", []) as Array).size() >= 20, "side1 牌表 %d 张" % (decks.get("side1", []) as Array).size())
		check((decks.get("side0_runes", []) as Array).size() == 12, "side0 符文 12 枚")
		check((decks.get("side1_runes", []) as Array).size() == 12, "side1 符文 12 枚")

		# 官方开局牌序（mulligan 帧）：整副牌库 + 符文库顺序，供同牌序开局/种子导入
		var opening: Dictionary = conv.get("opening", {}) as Dictionary
		check(not opening.is_empty(), "提取到官方开局牌序（frame=%s）" % str(opening.get("frame", -1)))
		if not opening.is_empty():
			var op_decks: Array = opening.get("decks", [])
			var op_runes: Array = opening.get("runes", [])
			check(op_decks.size() == 2 and (op_decks[0] as Array).size() >= 30
				and (op_decks[1] as Array).size() >= 30, "开局牌序：整副牌库 %d / %d 张" % [
					(op_decks[0] as Array).size() if op_decks.size() > 0 else 0,
					(op_decks[1] as Array).size() if op_decks.size() > 1 else 0])
			check(op_runes.size() == 2 and (op_runes[0] as Array).size() == 12
				and (op_runes[1] as Array).size() == 12, "开局牌序：符文库 12 / 12 枚")
			# 用预设牌序建 sim：延迟发牌 → deal_opening 后双方起手 / 剩余牌库 / 符文库
			# 应与 opening 完全一致（末尾是牌库顶，抽 4 张即起手）。
			var psetup: Dictionary = (conv.get("setup", {}) as Dictionary).duplicate(true)
			psetup["opening"] = opening.duplicate(true)
			psetup["mode"] = "AI"
			psetup["defer_deal"] = true
			var psim: Variant = BattleSim.new(_bundle_from_selector(conv.get("bundle", {}) as Dictionary),
				int(meta.get("seed", 0)), psetup)
			psim.deal_opening()
			for seat in [0, 1]:
				var full: Array = op_decks[seat] as Array
				var hn: int = (psim.ps[seat]["hand"] as Array).size()
				var exp_hand: Array = []
				for k in range(full.size() - 1, full.size() - 1 - hn, -1):
					exp_hand.append(String(full[k]))
				check(hn == 4 and str(psim.ps[seat]["hand"]) == str(exp_hand),
					"预设牌序：side%d 起手与官方一致（%s）" % [seat, str(psim.ps[seat]["hand"])])
				check(str(psim.ps[seat]["deck"]) == str(full.slice(0, full.size() - hn)),
					"预设牌序：side%d 余下牌库顺序与官方一致（%d 张）" % [seat, (psim.ps[seat]["deck"] as Array).size()])
				check(str(psim.ps[seat]["rune_deck"]) == str(op_runes[seat]),
					"预设牌序：side%d 符文库顺序与官方一致" % seat)

		# 种子复现载荷：官方转换件经 SeedCode.from_replay → 编码 → 解码，
		# 仍带 opening 与 AI 模式，可走「种子导入 / 同牌序开局」。
		var payload := SeedCode.from_replay(conv, _bundle_from_selector(conv.get("bundle", {}) as Dictionary))
		check(not payload.is_empty() and (payload.get("setup", {}) as Dictionary).has("opening"),
			"种子载荷：带官方 opening")
		if not payload.is_empty():
			var pcs: Dictionary = payload.get("setup", {})
			check(String(pcs.get("mode", "")) == "AI" and bool(pcs.get("defer_deal", false)) == true,
				"种子载荷：AI 模式 + 延迟发牌（调度窗再抽起手）")
			var code := SeedCode.encode(int(payload.get("seed", 0)), payload.get("bundle", {}) as Dictionary,
				pcs, payload.get("meta", {}) as Dictionary)
			var back := SeedCode.decode(code)
			var bop: Dictionary = (back.get("setup", {}) as Dictionary).get("opening", {}) as Dictionary
			# JSON 往返后字典键序会变，按 JSON 规范化比较内容
			check(not bop.is_empty()
				and JSON.stringify(bop.get("decks", [])) == JSON.stringify((conv.get("opening", {}) as Dictionary).get("decks", []))
				and JSON.stringify(bop.get("runes", [])) == JSON.stringify((conv.get("opening", {}) as Dictionary).get("runes", [])),
				"种子码往返：opening 牌序/符文序保持不变（%d 字符）" % code.length())
			check(int(payload.get("seed", 0)) != 0 and int(back.get("seed", -1)) == int(payload.get("seed", 0)),
				"种子载荷：官方回放派生确定性种子 %d" % int(payload.get("seed", 0)))

		# 战报分析：逐回合胜率估算/表现检查/高光/解说
		var ins := ReplayInsights.analyze(conv)
		check(int((ins.get("turns", []) as Array).size()) == int(meta.get("turns", -1)) and not (ins.get("turns", []) as Array).is_empty(),
			"%s：分析逐回合 %d 条" % [String(path).get_file(), (ins.get("turns", []) as Array).size()])
		check((ins.get("performance", []) as Array).size() == 2, "分析：表现检查双方各一条")
		var _md := ReplayInsights.to_markdown(ins)
		check(_md.find("## 本局表现检查") >= 0 and _md.find("## 逐回合复盘") >= 0, "分析：Markdown 章节完整")

		# 用转换后的 bundle/setup 建 sim，首/中/末帧 restore
		var bundle_sel: Dictionary = conv.get("bundle", {})
		var setup: Dictionary = conv.get("setup", {})
		var sim := _bundle_from_selector(bundle_sel)
		var sim2: Variant = BattleSim.new(sim, int(meta.get("seed", 0)), setup.duplicate(true))
		sim2.ui_reactions = true
		sim2.damage_assign_ui = false
		var picks: Array = [0, snaps.size() / 2, snaps.size() - 1]
		for idx in picks:
			var snap: Dictionary = snaps[idx]
			var st: Dictionary = snap.get("state", {})
			sim2.restore_snapshot(st)
			var ps: Array = sim2.ps
			var exp_ps: Array = st.get("ps", [])
			if ps.size() < 2 or exp_ps.size() < 2:
				fails.append("restore[%d]：ps 缺失" % idx)
				continue
			check((ps[0]["hand"] as Array).size() == ((exp_ps[0] as Dictionary)["hand"] as Array).size(),
				"帧 %d：side0 手牌数还原" % idx)
			check((ps[1]["hand"] as Array).size() == ((exp_ps[1] as Dictionary)["hand"] as Array).size(),
				"帧 %d：side1 手牌数还原" % idx)
			check(sim2.units.size() == (st.get("units", []) as Array).size(),
				"帧 %d：单位数还原（%d）" % [idx, sim2.units.size()])
			check(int(sim2.turn) == int(snap.get("turn", -1)), "帧 %d：turn 还原" % idx)
			# 每个单位都接上了卡面数据
			var missing_card := 0
			for u in sim2.units:
				if (u.get("card", {}) as Dictionary).is_empty():
					missing_card += 1
			check(missing_card == 0, "帧 %d：单位卡面全部接回（缺 %d）" % [idx, missing_card])

	# 走真实回放入口（Battle.tscn + AppState.pending_replay）
	var packed: PackedScene = load("res://scenes/Battle.tscn")
	var conv0: Dictionary = converted_list[0]
	AppState.pending_replay = conv0
	var inst: Control = packed.instantiate()
	root.add_child(inst)
	await process_frame
	await process_frame
	check(inst.replay_mode, "回放：进入 replay_mode")
	var snaps0: Array = conv0.get("snapshots", [])
	check(inst._replay_count() == snaps0.size(), "回放：帧数一致（%d）" % inst._replay_count())
	inst._replay_last()
	await process_frame
	var last_snap0: Dictionary = snaps0.back()
	check(int(inst.sim.turn) == int(last_snap0.get("turn", -1)), "回放：末帧 turn 一致")
	check(inst.sim.winner == int((conv0.get("meta", {}) as Dictionary).get("winner", -2)), "回放：末帧胜负一致")
	check(inst.replay_continue_btn != null and inst.replay_continue_btn.disabled,
		"回放：官方导入禁用「继续战斗」")

	# 5) 官方回放 →「同牌序开局」真实流程（AppState.pending_seed → Battle.tscn 调度窗）
	inst.queue_free()
	await process_frame
	var payload0 := SeedCode.from_replay(conv0, _bundle_from_selector(conv0.get("bundle", {}) as Dictionary))
	check(not payload0.is_empty(), "同牌序开局：种子载荷生成成功")
	if not payload0.is_empty():
		AppState.pending_seed = payload0
		var inst2: Control = packed.instantiate()
		root.add_child(inst2)
		await process_frame
		await process_frame
		check(String(inst2.sim.phase) == "MULLIGAN" and not inst2.replay_mode,
			"同牌序开局：进入调度阶段（phase=%s）" % String(inst2.sim.phase))
		check(inst2.mulligan_panel != null and inst2.mulligan_panel.visible,
			"同牌序开局：调度窗已弹出")
		var op0: Dictionary = conv0.get("opening", {}) as Dictionary
		var decks0: Array = op0.get("decks", [])
		for seat in [0, 1]:
			var full0: Array = decks0[seat] as Array
			var exp_h: Array = []
			for k in range(full0.size() - 1, full0.size() - 5, -1):
				exp_h.append(String(full0[k]))
			check(str(inst2.sim.ps[seat]["hand"]) == str(exp_h),
				"同牌序开局：side%d 起手与官方开局帧一致" % seat)
			check(str(inst2.sim.ps[seat]["deck"]) == str(full0.slice(0, full0.size() - 4)),
				"同牌序开局：side%d 余下牌库顺序与官方开局帧一致" % seat)
		inst2._skip_mulligan()
		await process_frame
		await process_frame
		check(String(inst2.sim.phase) == "MAIN" and int(inst2.sim.turn) == 1,
			"同牌序开局：调度完成后进入 T1 MAIN（%s / T%d）" % [String(inst2.sim.phase), int(inst2.sim.turn)])
		inst2.queue_free()
		await process_frame
	finish("verify_official_replay")


func _bundle_from_selector(sel: Dictionary) -> Dictionary:
	var pool := String(sel.get("pool_id", "ALL"))
	var base: Dictionary = ET_CARDDB.bundle_of(pool) if ET_CARDDB.available_pools().has(pool) else ET_CARDDB.bundle()
	var fmt := String(sel.get("format", "wild"))
	if bool(sel.get("use_custom", false)):
		var lid := String(sel.get("legend_id", ""))
		if lid == "":
			lid = ET_DECK_STORE.default_legend_id(base)
		return ET_DECK_STORE.legend_bundle(base, lid, String(sel.get("hero_id", "")), fmt)
	return ET_DECK_STORE.format_bundle(base, fmt)