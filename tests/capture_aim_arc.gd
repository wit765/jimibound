extends SceneTree
## 指向线验收：人为制造 pending_target（我方单位 → 敌方单位），截图看抛物线 + 细线。
## 用法：godot --path . --script res://tests/capture_aim_arc.gd（须带窗口）
## 产出：proto/_aim_arc.png / proto/_aim_arc_zoom.png

const AppState := preload("res://scripts/AppState.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")


func _wait(n: int) -> void:
	for i in range(n):
		await process_frame


func _shot(path: String) -> void:
	var img: Image = root.get_texture().get_image()
	print("CAPTURE %s err=%d" % [path, img.save_png(path)])


func _unit(sim, side: int, row: int, col: int, cid: String) -> int:
	var nuid := int(sim.uid_seq)
	sim.uid_seq = nuid + 1
	sim.units.append({
		"uid": nuid, "cid": cid, "side": side, "col": col, "row": row,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards[cid], "empowered": 0,
	})
	return nuid


func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await process_frame
	var bundle: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	AppState.pool_id = DeckStore.ALL_POOL
	AppState.format = "normal"
	AppState.mode = "hotseat"
	AppState.use_custom = false
	AppState.deck = []
	AppState.deck_name = "指向线测试"
	AppState.battlefields = DeckStore.default_battlefields(bundle, 3, "normal")
	AppState.opp_battlefields = []
	AppState.pregame_pending = false
	AppState.skip_pregame = true

	var inst: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(inst)
	await _wait(12)
	inst._skip_mulligan()
	await _wait(30)

	var sim = inst.sim
	sim.side = 0
	sim.phase = "MAIN"
	var cid := ""
	for k in (sim.cards as Dictionary).keys():
		var c: Dictionary = sim.cards[k]
		if String(c.get("card_type", "")) == "Unit":
			cid = String(k)
			break
	var src := _unit(sim, 0, sim.BF_ROW, 1, cid)
	var tgt := _unit(sim, 1, sim.BF_ROW, 5, cid)
	sim.recompute_control()
	# 人为挂一个待决目标（我方的），指向层只在 _pending_mine 时画。
	sim.pending_target = {
		"kind": "test_aim", "side": 0, "src_uid": src, "target_uid": tgt,
		"prompt": "测试指向线",
	}
	inst.render()
	# 把鼠标放到目标卡中心，让线的终点吸附到目标（而不是鼠标原位）。
	var tn: Control = inst._find_unit_node(tgt)
	if tn != null:
		var ctr: Vector2 = tn.get_global_rect().get_center()
		DisplayServer.warp_mouse(Vector2i(int(ctr.x), int(ctr.y)))
	await _wait(6)
	var layer = inst.target_line_layer
	print("DIAG target_line_layer=%s pending=%s src_node=%s tgt_node=%s" % [
		layer != null, not sim.pending_target.is_empty(),
		inst._find_unit_node(src) != null, tn != null])
	_shot("res://proto/_aim_arc.png")

	# 放大中部棋盘区（含整条弧线）
	var img: Image = root.get_texture().get_image()
	var sub := img.get_region(Rect2i(430, 300, 1020, 520))
	sub.resize(1530, 780, Image.INTERPOLATE_NEAREST)
	print("CAPTURE res://proto/_aim_arc_zoom.png err=%d" % sub.save_png("res://proto/_aim_arc_zoom.png"))
	quit(0)
