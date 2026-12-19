extends SceneTree
## 手动回费弹窗（符文卡面版）视觉验收：build/manual_pay_cardface.png
## godot --path . --script res://tests/capture_manual_pay.gd

const AppState := preload("res://scripts/AppState.gd")


func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	AppState.pending_replay = {}
	AppState.pool_id = "ALL"
	AppState.mode = "AI"
	AppState.format = "wild"
	AppState.use_custom = false
	AppState.skip_pregame = true
	AppState.manual_power_pay = true
	var inst: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(inst)
	for i in range(6):
		await process_frame
	if inst.mulligan_panel != null and inst.mulligan_panel.visible:
		inst._skip_mulligan()
	for i in range(4):
		await process_frame
	var sim: Variant = inst.sim
	sim.phase = "MAIN"
	sim.side = 0
	sim.winner = -1
	sim.pending_target = {}
	sim.pending_counter = {}
	var field: Array = []
	var doms := ["fury", "fury", "fury", "calm", "calm", "order", "chaos", "mind"]
	for i in range(doms.size()):
		field.append({"domain": String(doms[i]), "exhausted": i >= 5})
	sim.ps[0]["rune_field"] = field
	sim.sync_rune_counters(0)
	# 多色候选：pd 为空 = 任意色都能回收
	inst._open_manual_pay("ability", 0, 3, "", "", -1, {}, 5)
	inst.render()
	for i in range(6):
		await process_frame
	RenderingServer.force_draw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("res://build/manual_pay_cardface.png")
	print("SNAP manual_pay size=", img.get_size(),
		" visible=", inst.manual_pay_panel.visible,
		" cells=", inst.manual_pay_grid.get_child_count())
	quit(0)