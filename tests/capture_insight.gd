extends SceneTree
## [洞察5] 浮层验收：每张牌可独立选择「牌堆顶（保留）/ 牌堆底（回收）」。
## 用法：godot --path . --script res://tests/capture_insight.gd
## 产出：proto/_insight_panel.png / proto/_insight_crop.png / proto/_insight_after.png

const AppState := preload("res://scripts/AppState.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")


func _wait(n: int) -> void:
	for i in range(n):
		await process_frame


func _shot(path: String) -> void:
	var img: Image = root.get_texture().get_image()
	print("CAPTURE %s err=%d" % [path, img.save_png(path)])


func _crop(path: String, r: Rect2i, scale: int) -> void:
	var img: Image = root.get_texture().get_image()
	var sub := img.get_region(r)
	sub.resize(r.size.x * scale, r.size.y * scale, Image.INTERPOLATE_NEAREST)
	print("CAPTURE %s err=%d" % [path, sub.save_png(path)])


func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await process_frame
	var bundle: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	AppState.pool_id = DeckStore.ALL_POOL
	AppState.format = "normal"
	AppState.mode = "hotseat"
	AppState.use_custom = false
	AppState.deck = []
	AppState.deck_name = "洞察测试"
	AppState.battlefields = DeckStore.default_battlefields(bundle, 3, "normal")
	AppState.opp_battlefields = []
	AppState.pregame_pending = false
	AppState.skip_pregame = true

	var inst: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(inst)
	await _wait(12)
	inst._skip_mulligan()
	await _wait(20)

	var sim = inst.sim
	sim.side = 0
	sim.phase = "MAIN"
	var deck: Array = sim.ps[0]["deck"]
	print("INFO deck before=%d top5=%s" % [deck.size(), str(deck.slice(maxi(0, deck.size() - 5)))])
	var trash_before: int = (sim.ps[0]["trash"] as Array).size()
	sim.predict(0, 5, "test-insight")
	inst.render()
	await _wait(8)

	var opts: Array = (sim.pending_peek as Dictionary).get("options", [])
	print("INFO pending stage=%s options=%s" % [
		String(sim.pending_peek.get("stage", "")), str(opts)])
	print("INFO predict buttons=%d widths=%s" % [
		inst.peek_pred_box.get_child_count(),
		str(inst.peek_pred_box.get_children().map(func(b): return b.custom_minimum_size.x))])
	_shot("res://proto/_insight_panel.png")
	_crop("res://proto/_insight_crop.png", Rect2i(650, 290, 620, 350), 2)

	# 把第 2 张（下标 1）标成回收，确认按钮应立即反映
	inst._toggle_predict_card(1)
	await _wait(4)
	print("INFO recycle btn=%s" % String(inst.peek_recycle_btn.text))
	_shot("res://proto/_insight_mark.png")

	# 确认：被选中的牌去牌堆底，其余留顶；废牌堆不变
	inst._peek_predict_confirm()
	await _wait(6)
	var deck_after: Array = sim.ps[0]["deck"]
	var recycled := String(opts[1])
	print("INFO recycled=%s now_bottom=%s now_top5=%s trash=%d→%d" % [
		recycled, String(deck_after[0]),
		str(deck_after.slice(maxi(0, deck_after.size() - 5))),
		trash_before, (sim.ps[0]["trash"] as Array).size()])
	print("INFO kept_in_order=%s" % str(deck_after.slice(deck_after.size() - 4)))
	print("INFO pending_after=%s" % str(sim.pending_peek.is_empty()))
	_shot("res://proto/_insight_after.png")

	# [预知] 单张：只有「回收到底部 / 保留在牌库顶」两个选择，「放弃」隐藏；
	# 面板展示的必须是牌堆顶那张（不是来源牌叨叨魄罗）
	var top_v: String = String((sim.ps[0]["deck"] as Array)[(sim.ps[0]["deck"] as Array).size() - 1])
	sim.pending_peek = {"side": 0, "stage": "view", "cid": top_v, "src_cid": "ogn-171-298"}
	inst.render()
	await _wait(6)
	print("INFO view top=%s shown=%s abandon=%s recycle=%s keep=%s" % [
		sim.card_name(top_v), inst.peek_name.text,
		inst.peek_abandon_btn.visible, inst.peek_recycle_btn.visible,
		inst.peek_keep_btn.visible])
	_crop("res://proto/_insight_view_crop.png", Rect2i(650, 290, 620, 300), 2)
	print("DONE")
	quit(0)