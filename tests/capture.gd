extends SceneTree
## 用 Godot 引擎自身的 Viewport 导出两张预览图（不涉及系统截屏）。
## 用法：godot --path . --script res://tests/capture.gd
## 产物：proto/_godot_preview.png（开局调度态） / proto/_godot_board.png（对局中棋盘态）


func _snap(path: String) -> void:
	var img: Image = root.get_texture().get_image()
	var err := img.save_png(path)
	print("CAPTURE err=%d size=%s path=%s" % [err, str(img.get_size()), path])


func _init() -> void:
	var packed: PackedScene = load("res://scenes/Battle.tscn")
	var inst: Control = packed.instantiate()
	root.add_child(inst)
	for i in range(6):
		await process_frame
	_snap("res://proto/_godot_preview.png")

	# 跳过调度、自动走几步，再摆两名单位进战场带，展示对局中的棋盘
	inst._skip_mulligan()
	for i in range(6):
		var a: Dictionary = inst.sim.plan_action(0)
		if String(a.get("type", "end")) == "end":
			break
		inst.sim.apply_action(a)
	# 预览专用：直接摆 5 名单位，验证格子内卡面、蓝/红边框，以及「同格叠放」并排显示
	var deck_ids: Array = inst.sim.deck_template
	var slots: Array = [[1, 3, 0], [1, 3, 1], [5, 3, 1], [2, 5, 0], [4, 1, 1]]
	var uid := 9000
	for i in range(slots.size()):
		var cid := String(deck_ids[i])
		var cd: Dictionary = inst.sim.cards[cid]
		inst.sim.units.append({
			"uid": uid, "cid": cid, "side": int(slots[i][2]),
			"col": int(slots[i][0]), "row": int(slots[i][1]),
			"exhausted": false, "damage": 0, "card": cd
		})
		uid += 1
	inst.sim.recompute_control()
	inst.render()
	inst.queue_redraw()
	for i in range(5):
		await process_frame
	_snap("res://proto/_godot_board.png")

	# 中局态：让 AI 自己走 20 步，验证右栏「战场控制 / 战报」在数据变多时的排版
	inst._skip_mulligan()
	for i in range(40):
		var a2: Dictionary = inst.sim.plan_action(int(inst.sim.side))
		if String(a2.get("type", "end")) == "end":
			inst.sim.apply_action(a2)
			if inst.sim.turn >= 5:
				break
		else:
			inst.sim.apply_action(a2)
	inst.render()
	inst.queue_redraw()
	# 中局会弹战斗结算；必须在 render() 之后再收浮层（render 会重新拉起 fx 面板），
	# 否则整屏被遮罩压暗，看不出战报与按钮的真实排版。
	for eff in [inst.info_overlay, inst.discard_panel, inst.peek_panel, inst.pick_panel,
			inst.haste_panel, inst.counter_panel, inst.fx_panel, inst.chain_win]:
		if eff != null:
			eff.visible = false
	if inst.scrim != null:
		inst.scrim.visible = false
	for i in range(5):
		await process_frame
	_snap("res://proto/_godot_mid.png")

	# 顶栏菜单展开态：确认工具入口收进浮层后仍可达，且不挤压战场
	inst._toggle_menu(true)
	for i in range(4):
		await process_frame
	_snap("res://proto/_godot_menu.png")
	inst._toggle_menu(false)

	# 战报回溯（全屏）：验证过滤掉的细节仍可查、且分组排版正确
	inst._show_log()
	for i in range(4):
		await process_frame
	_snap("res://proto/_godot_log.png")
	inst._hide_overlay()

	root.remove_child(inst)
	inst.free()
	await process_frame
	quit(0)
