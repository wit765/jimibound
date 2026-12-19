extends SceneTree
## 装配宿主选择浮层截图：轻灵之靴打出→点装配→弹宿主候选。
## 带窗口运行：godot --path . --script res://tests/capture_host_pick.gd
## 产出：proto/_host_pick_ui.png（整屏）/ proto/_host_pick_box.png（候选区放大）

const CARDDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const AppState := preload("res://scripts/AppState.gd")

func _shot(path: String) -> void:
	var img: Image = root.get_texture().get_image()
	print("CAPTURE %s err=%d" % [path, img.save_png(path)])

func _crop_center(path: String) -> void:
	var img: Image = root.get_texture().get_image()
	# pick_panel 居中 680 宽，候选区取中部 680x180
	var r := Rect2i(620, 380, 680, 180)
	var sub := img.get_region(r)
	sub.resize(r.size.x * 2, r.size.y * 2, Image.INTERPOLATE_NEAREST)
	print("CAPTURE %s err=%d" % [path, sub.save_png(path)])

func _add_unit(sim, cid: String, col: int, row: int) -> Dictionary:
	var u := {"uid": sim.uid_seq, "cid": cid, "side": 0, "col": col, "row": row,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0, "immune": false,
		"card": sim.cards[cid], "empowered": 0}
	sim.uid_seq += 1
	sim.units.append(u)
	return u

func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await process_frame
	var bundle: Dictionary = CARDDB.bundle_of(DeckStore.ALL_POOL)
	AppState.pool_id = DeckStore.ALL_POOL
	AppState.format = "wild"
	AppState.mode = "hotseat"
	AppState.use_custom = true
	AppState.deck = ["sfd-133-221"]
	AppState.runes = []
	AppState.legend_id = "sfd-185-221"
	var inst: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(inst)
	for i in range(3):
		await process_frame
	inst.sim.mulligan_done = [true, true]
	inst.sim.phase = "MAIN"
	inst.sim.side = 0
	inst.sim.winner = -1
	inst.sim.ps[0]["hand"] = ["sfd-133-221"]
	var rf: Array = []
	for i in range(10):
		rf.append({"domain": "chaos", "exhausted": false})
	inst.sim.ps[0]["rune_field"] = rf
	# 三名我方单位作为宿主候选
	_add_unit(inst.sim, "sfd-156-221", 2, 5)
	_add_unit(inst.sim, "sfd-156-221", 1, 5)
	_add_unit(inst.sim, "sfd-156-221", 0, 5)

	var ok: bool = inst.sim.play_card(0, 0)
	print("DIAG play=%s gear=%d" % [str(ok), (inst.sim.gear[0] as Array).size()])
	inst.render()
	await process_frame
	# 直接走装配入口
	inst._begin_equip_gear(int(((inst.sim.gear[0] as Array)[0] as Dictionary).get("uid", -1)))
	inst.render()
	for i in range(3):
		await process_frame
	var pt: Dictionary = inst.sim.pending_target
	print("DIAG pick kind=%s visible=%s cand=%d" % [str(pt.get("kind", "")), str(inst.pick_panel.visible), inst.pick_box.get_child_count()])
	_shot("res://proto/_host_pick_ui.png")
	_crop_center("res://proto/_host_pick_box.png")
	quit(0)
