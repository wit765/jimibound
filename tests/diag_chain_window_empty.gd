extends SceneTree
## 诊断：结算链为空但仍有响应窗时，链窗必须仍能显示「让过」按钮（不能卡成空窗）。
## 现象：窗口标题写「轮到你响应」、stack 写「（结算中…）」，但响应行是空的、点不了，
## 整局停在窗口上（维护者截图 image.png）。
## 运行：godot --headless --path . --script res://tests/diag_chain_window_empty.gd

const AppState := preload("res://scripts/AppState.gd")

var fails: Array = []


func check(cond: bool, msg: String) -> void:
	if cond:
		print("PASS  ", msg)
	else:
		fails.append(msg)
		print("FAIL  ", msg)


func _init() -> void:
	AppState.pool_id = "OGN"
	var vp := SubViewport.new()
	vp.size = Vector2i(1920, 1080)
	root.add_child(vp)
	var inst: Control = (load("res://scenes/Battle.tscn") as PackedScene).instantiate()
	vp.add_child(inst)
	await process_frame
	inst._skip_mulligan()
	await process_frame
	var sim = inst.sim
	sim.units.clear()
	sim.winner = -1
	sim.side = 0
	sim.phase = "MAIN"
	sim.spell_chain.clear()
	sim.pending_counter = {}
	# 构造：链为空，但「closed 响应窗」仍挂在玩家（AI 端未收窗的典型残留）
	sim.pending_counter = {"phase": "closed", "actor": 0, "opts": [],
		"caster": 1, "cid": "", "energy": 0, "power": 0}
	inst._update_chain_window()
	await process_frame
	check(inst.chain_win.visible, "链为空但响应窗打开时，链窗仍应可见")
	check(inst.chain_resp_box.get_child_count() > 0,
		"响应行必须有内容（实际 %d 个子节点）" % inst.chain_resp_box.get_child_count())
	var has_pass := false
	for ch in inst.chain_resp_box.get_children():
		if ch is Button and String((ch as Button).text).contains("让过"):
			has_pass = true
	check(has_pass, "轮到我方响应时应渲染「让过」按钮（不能是空窗卡死）")
	# 点让过应能推进：链空时至少把响应窗收掉
	inst._counter_decline()
	await process_frame
	check(sim.pending_counter.is_empty(), "点让过后响应窗应关闭（pending_counter 空）")

	print("===============================")
	print("diag_chain_window_empty FAIL=%d" % fails.size())
	for f in fails:
		print("  FAIL ", f)
	quit(1 if not fails.is_empty() else 0)