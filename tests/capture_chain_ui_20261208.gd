extends SceneTree
## 截图验收（2026-12-08）：链窗目标小卡图位置 + 非反制牌不画红弧。
## godot --path . --script res://tests/capture_chain_ui_20261208.gd

const DeckStore := preload("res://scripts/DeckStore.gd")
const AppState := preload("res://scripts/AppState.gd")
const DisplayFit := preload("res://scripts/DisplayFit.gd")

func _wait(n: int) -> void:
	for i in range(n):
		await process_frame

var inst_ref: Control

func _hide_overlays() -> void:
	if inst_ref == null:
		return
	for nm in ["target_picker_scrim", "target_picker_panel", "mulligan_panel",
			"pick_panel", "discard_panel", "peek_panel", "haste_panel",
			"info_overlay", "scrim"]:
		var v: Variant = inst_ref.get(nm)
		if v != null and v is CanvasItem:
			(v as CanvasItem).visible = false
	# 链窗有淡入动画；暂停时会卡在 alpha=0，截图前拉满。
	var cw: Variant = inst_ref.get("chain_win")
	if cw != null and cw is Control:
		(cw as Control).visible = true
		(cw as Control).modulate.a = 1.0

func _shot(name: String, crop: Rect2 = Rect2(), zoom: float = 1.0) -> void:
	_hide_overlays()
	await process_frame
	await process_frame
	await process_frame
	var cw2: Variant = inst_ref.get("chain_win")
	if cw2 != null and cw2 is Control:
		var c := cw2 as Control
		print("  SHOT %s: vis=%s in_tree=%s parent=%s z=%d mod_a=%.2f rect=%s" % [name,
			str(c.visible), str(c.is_visible_in_tree()), str(c.get_parent().name),
			c.z_index, c.modulate.a, str(c.get_global_rect())])
	var img: Image = root.get_texture().get_image()
	if crop.size.x > 1.0 and crop.size.y > 1.0:
		var r := Rect2i(int(crop.position.x), int(crop.position.y),
			int(crop.size.x), int(crop.size.y))
		r = r.intersection(Rect2i(Vector2i.ZERO, img.get_size()))
		if r.size.x > 1 and r.size.y > 1:
			img = img.get_region(r)
	if zoom > 1.0:
		img.resize(int(img.get_width() * zoom), int(img.get_height() * zoom),
			Image.INTERPOLATE_LANCZOS)
	var path := "res://proto/_chain_ui_%s.png" % name
	print("CAPTURE %s err=%d size=%s" % [path, img.save_png(path), str(img.get_size())])

func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await process_frame
	AppState.pool_id = DeckStore.ALL_POOL
	AppState.format = "wild"
	AppState.mode = "hotseat"
	# 指向选择弹窗默认开，会盖住链窗；截图只要链窗本身。
	AppState.target_picker = false
	var inst: Control = load("res://scenes/Battle.tscn").instantiate()
	inst_ref = inst
	root.add_child(inst)
	await _wait(4)
	# 跳过开局换牌：否则链窗被换牌界面压住，截出来的是调度页。
	inst._skip_mulligan()
	await _wait(2)
	# 调度面板 z_index=100 高于链窗 95，截图前必须收起来（含遮罩）。
	if inst.mulligan_panel != null:
		inst.mulligan_panel.visible = false
	var scr: Variant = inst.get("scrim")
	if scr != null and scr is CanvasItem:
		(scr as CanvasItem).visible = false
	await _wait(4)
	var sim: Variant = inst.sim
	sim.ui_reactions = true
	sim.phase = "MAIN"
	sim.side = 0
	sim.winner = -1
	sim.mode = "hotseat"
	sim.units.append({
		"uid": 900, "cid": "ogn-012-298", "side": 1, "col": 4, "row": 3,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards.get("ogn-012-298", {}), "empowered": 0,
	})
	# 定格：不暂停的话，等待帧里 sim 会自己开始结算，resolving 的链项被链窗过滤掉。
	paused = true
	var gear_cid := ""
	for k in (sim.cards as Dictionary).keys():
		if String(sim.primary_type(sim.cards[k])) == "Gear":
			gear_cid = String(k)
			break

	# 场景 A：装备 + 敲诈（普通反应牌，有目标）→ 无红弧，目标小卡图在右下角
	sim.spell_chain = [
		{"side": 1, "cid": gear_cid, "timing": "normal", "target_uid": -1,
			"via": "play_spell", "echo": false, "paid_energy": 1, "trashed": true,
			"seq": 0, "confirmed": true, "resolving": false, "counter": false,
			"counter_target_seq": -1, "energy": 1, "power": 0},
		{"side": 0, "cid": "ogn-095-298", "timing": "reaction", "target_uid": 900,
			"via": "play_spell", "echo": false, "paid_energy": 1, "trashed": true,
			"seq": 1, "confirmed": true, "resolving": false, "counter": false,
			"counter_target_seq": 0, "energy": 1, "power": 0},
	]
	sim.pending_target = {}
	sim.spell_chain = sim.spell_chain.duplicate(true)
	print("BEFORE_RENDER chain=", sim.spell_chain.size())
	inst.render()
	print("AFTER_RENDER chain=", sim.spell_chain.size(), " order=", sim.chain_resolve_order().size())
	inst._update_chain_window()
	await _wait(3)
	var cw: Control = inst.chain_win
	var g := cw.get_global_rect()
	print("CHAIN_WIN vis=", cw.is_visible_in_tree(), " rect=", g, " winner=", sim.winner,
		" phase=", sim.phase, " view_scale=", DisplayFit.render_scale())
	print("GEAR_CID=", gear_cid, " tiles=", inst.chain_tiles.size())
	for k in range(inst.chain_tiles.size()):
		var tl: Control = inst.chain_tiles[k]
		var im: Control = tl.get_child(0)
		print("  tile%d cid=%s img_rect=%s children=%d" % [k,
			str(tl.get_meta("chain_cid", "")), str(im.get_global_rect()), im.get_child_count()])
		for ch in im.get_children():
			if ch is Panel:
				print("    TPANEL pos=%s size=%s vis=%s" % [str((ch as Control).position),
					str((ch as Control).size), str((ch as Control).is_visible_in_tree())])
	await _shot("branch_full")
	await _shot("branch_zoom", Rect2(g.position - Vector2(10, 10), g.size + Vector2(20, 20)), 3.0)
	if inst.chain_tiles.size() > 0:
		var r0: Rect2 = (inst.chain_tiles[0] as Control).get_global_rect()
		await _shot("branch_card", Rect2(r0.position - Vector2(6, 6), r0.size + Vector2(12, 12)), 6.0)

	# 场景 B：真反制牌 → 保留红色指向弧 + ✕
	sim.spell_chain = [
		{"side": 1, "cid": "ogn-029-298", "timing": "normal", "target_uid": -1,
			"via": "play_spell", "echo": false, "paid_energy": 2, "trashed": true,
			"seq": 0, "confirmed": true, "resolving": false, "counter": false,
			"counter_target_seq": -1, "energy": 2, "power": 3},
		{"side": 0, "cid": "ogn-045-298", "timing": "reaction", "target_uid": -1,
			"via": "play_spell", "echo": false, "paid_energy": 1, "trashed": true,
			"seq": 1, "confirmed": true, "resolving": false, "counter": true,
			"counter_target_seq": 0, "energy": 1, "power": 0},
	]
	sim.pending_target = {}
	inst.render()
	inst._update_chain_window()
	await _wait(3)
	await _shot("counter_full")
	await _shot("counter_zoom", Rect2(g.position - Vector2(10, 10), g.size + Vector2(20, 20)), 3.0)

	quit(0)
