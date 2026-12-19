extends SceneTree
## 对手符文召出动画 + 弃牌堆「空虚框 / 顶牌正面」的视觉验收。
## 用法：godot --path . --script res://tests/capture_foe_rune.gd
## 产出：proto/_foe_before.png / _trash_full.png / _foe_rune_fly.png / _foe_rune_done.png

const AppState := preload("res://scripts/AppState.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")


func _wait(n: int) -> void:
	for i in range(n):
		await process_frame


func _shot(path: String) -> void:
	var img: Image = root.get_texture().get_image()
	print("CAPTURE %s err=%d" % [path, img.save_png(path)])


func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await process_frame
	var bundle: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	AppState.pool_id = DeckStore.ALL_POOL
	AppState.format = "normal"
	AppState.mode = "AI"
	AppState.use_custom = false
	AppState.deck = []
	AppState.deck_name = "测试卡组"
	AppState.battlefields = DeckStore.default_battlefields(bundle, 3, "normal")
	AppState.opp_battlefields = []
	AppState.pregame_pending = false
	AppState.skip_pregame = true

	var inst: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(inst)
	await _wait(12)

	# 调度阶段：先手 side 0（我），跳过换牌进入第一回合
	inst._skip_mulligan()
	await _wait(420)

	print("INFO own_fx=%d" % inst.rune_channel_fx_count)
	print("INFO trash_empty=%s frame_vis=%s" % [
		(inst.sim.ps[0]["trash"] as Array).size(),
		inst.pile_trash_frame.visible])
	_shot("res://proto/_foe_before.png")

	# 塞一张进弃牌堆：应当换成正面朝上的堆顶卡
	var deck: Array = inst.sim.ps[0]["deck"] as Array
	if not deck.is_empty():
		var cid := String(deck[0])
		deck.remove_at(0)
		(inst.sim.ps[0]["trash"] as Array).append(cid)
		inst.render()
		await _wait(6)
		print("INFO trash_top=%s tex=%s" % [
			cid, inst.pile_trash_img.texture != null])
		_shot("res://proto/_trash_full.png")

	# 结束回合 → 对手回合开始召出符文，抓飞行中间帧与落位帧
	inst._end_turn_pressed()
	var frames := 0
	while frames < 900 and inst.foe_rune_channel_fx_count == 0:
		await process_frame
		frames += 1
	print("INFO foe_fx at frame %d count=%d" % [frames, inst.foe_rune_channel_fx_count])
	# 窗口未限帧（~250fps），帧数≠秒数：等到第一张幻影卡飞过图区中线再截
	var g2 := 0
	while g2 < 600:
		await process_frame
		g2 += 1
		var far := false
		for ch in inst.foe_rune_fx_layer.get_children():
			if (ch as Control).global_position.x > 860.0:
				far = true
				break
		if far:
			break
	print("INFO fx_kids_mid=%d frames=%d" % [inst.foe_rune_fx_layer.get_child_count(), g2])
	_shot("res://proto/_foe_rune_fly.png")
	# 等到幻影卡与落位光环全部回收，避免截到中间帧误判「残留金框」
	var guard := 0
	while guard < 4000 and inst.foe_rune_fx_layer.get_child_count() > 0:
		await process_frame
		guard += 1
	print("INFO fx cleared after %d frames" % guard)
	_shot("res://proto/_foe_rune_done.png")
	# 等我方回合开始的召出动画也全部回收，再截一张稳态图（避免幻影卡入镜）
	var g3 := 0
	while g3 < 2000 and (inst.rune_fx_layer.get_child_count() > 0
			or inst.foe_rune_fx_layer.get_child_count() > 0):
		await process_frame
		g3 += 1
	await _wait(60)
	_shot("res://proto/_battle_final.png")
	print("INFO final after %d frames" % g3)
	print("INFO foe_field=%d" % (inst.sim.ps[1]["rune_field"] as Array).size())
	quit(0)
