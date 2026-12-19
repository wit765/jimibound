extends SceneTree
## 刀锋舞者可选费用浮层的视觉验收：真触发一次 target_friendly（挂 pending），
## 确认浮层出现在游戏区中央、文案与按钮正确；再点「不支付」确认回落。
## 用法：godot --path . --script res://tests/capture_blade_panel.gd
## 产出：proto/_blade_panel.png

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
	inst._skip_mulligan()
	await _wait(300)

	var sim = inst.sim
	sim.legend["name"] = "刀锋舞者"
	sim.legend_ready[0] = true
	# 给玩家补 3 枚活跃符文（弹窗里要能付 [A]）
	for i in range(3):
		var deck: Array = sim.ps[0]["rune_deck"]
		if deck.is_empty():
			break
		var rr: Dictionary = deck.pop_back()
		rr["exhausted"] = false
		(sim.ps[0]["rune_field"] as Array).append(rr)
	# 造一名玩家侧休眠单位（场上）
	var cid := ""
	for k in (sim.cards as Dictionary).keys():
		var c: Dictionary = sim.cards[k]
		if "Unit" in (c.get("types", []) as Array):
			cid = String(k)
			break
	var uid: int = sim.uid_seq
	sim.uid_seq += 1
	sim.units.append({
		"uid": uid, "cid": cid, "side": 0, "col": 1, "row": 3,
		"exhausted": true, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards[cid], "empowered": 0,
	})
	var did: bool = sim.legend_trigger("target_friendly", 0, {"uid": uid, "cid": cid})
	print("INFO trigger=%s pending=%s" % [did, not sim.pending_blade_ready.is_empty()])
	inst.render()
	await _wait(10)
	print("INFO panel_visible=%s" % inst.blade_panel.visible)
	_shot("res://proto/_blade_panel.png")
	# 点「不支付」→ 浮层关闭、传奇仍活跃
	inst._blade_choice(false)
	await _wait(10)
	print("INFO after_decline: panel=%s pending=%s legend_ready=%s" % [
		inst.blade_panel.visible, not sim.pending_blade_ready.is_empty(),
		str(sim.legend_ready[0])])
	quit(0)
