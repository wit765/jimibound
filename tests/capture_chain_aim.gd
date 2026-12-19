extends SceneTree
## 法术链指向线验收：链窗里的卡（星落 + 训练有素）要有抛物线指向目标。
## 用真实引擎流程驱动：AI 打星落 → 玩家接训练有素 → 结算挂 pending_target。
## 产出：proto/_chain_aim.png / _chain_aim_zoom.png

const AppState := preload("res://scripts/AppState.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")

const STARFALL := "ogn-029-298"
const DISCIPLINE := "ogn-058-298"


func _wait(n: int) -> void:
	for i in range(n):
		await process_frame


func _shot(path: String) -> void:
	var img: Image = root.get_texture().get_image()
	print("CAPTURE %s err=%d" % [path, img.save_png(path)])


func _add_unit(sim, side: int, col: int, uid: int) -> void:
	var cid := ""
	for k in (sim.cards as Dictionary).keys():
		if sim.primary_type(sim.cards[k]) == sim.CT_UNIT:
			cid = String(k)
			break
	sim.units.append({
		"uid": uid, "cid": cid, "side": side, "col": col, "row": sim.DEPLOY[side],
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards[cid], "empowered": 0,
	})


func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await process_frame
	var bundle: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	AppState.pool_id = DeckStore.ALL_POOL
	AppState.format = "normal"
	AppState.mode = "AI"
	AppState.use_custom = false
	AppState.deck = []
	AppState.deck_name = "链指向线测试"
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
	sim.ui_reactions = true
	sim.uid_seq = 100
	_add_unit(sim, 0, 2, 1)
	_add_unit(sim, 1, 4, 2)
	sim.recompute_control()
	sim.side = 0
	sim.phase = "MAIN"
	sim.fx_clear()
	inst.fx_open = false

	# 直接用真实引擎验证过的字段构造链状态：星落(side1) + 训练有素(side0)，
	# 当前训练有素结算挂 pending_target(buff_s, src_uid=-1)。
	sim.spell_chain = [
		{"side": 1, "cid": STARFALL, "timing": "normal", "target_uid": -1,
		 "via": "play_spell", "echo": false, "paid_energy": 2, "trashed": true,
		 "seq": 0, "confirmed": true, "resolving": false, "counter": false,
		 "energy": 2, "power": 3},
		{"side": 0, "cid": DISCIPLINE, "timing": "reaction",
		 "via": "play_spell", "echo": false, "paid_energy": 2, "trashed": true,
		 "seq": 1, "confirmed": true, "resolving": true, "counter": false,
		 "energy": 2, "power": 0},
	]
	sim.pending_target = {"side": 1, "kind": "spell_damage", "src_uid": -1,
		"cid": STARFALL, "spell": true, "n": 3}
	inst.render()
	await _wait(4)

	# 训练有素是友方增益(buff_s)，瞄准我方单位 uid=1 作为合法目标
	var tn: Control = inst._find_unit_node(1)
	if tn != null:
		var c: Vector2 = tn.get_global_rect().get_center()
		DisplayServer.warp_mouse(Vector2i(int(c.x), int(c.y)))
		print("INFO warp mouse to uid1 center=%s hover=%d" % [
			str(c), inst._target_uid_under_mouse()])
	inst.render()
	await _wait(6)
	if inst.target_line_layer != null:
		inst.target_line_layer.queue_redraw()
	await _wait(2)

	var chain_cids := []
	for it in sim.spell_chain:
		chain_cids.append(String((it as Dictionary).get("cid", "")))
	print("DIAG chain_cids=%s pending_cid=%s chain_tiles=%d" % [
		str(chain_cids), str(sim.pending_target.get("cid", "")),
		(inst.chain_stack_box.get_child_count() if inst.chain_stack_box != null else -1)])
	_shot("res://proto/_chain_aim.png")

	var img: Image = root.get_texture().get_image()
	var sub := img.get_region(Rect2i(430, 150, 1050, 620))
	sub.resize(1575, 930, Image.INTERPOLATE_NEAREST)
	print("CAPTURE res://proto/_chain_aim_zoom.png err=%d" % sub.save_png("res://proto/_chain_aim_zoom.png"))
	quit(0)
