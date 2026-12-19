extends SceneTree
## 装备区卡面化验收：装备卡用正常卡图铺在基地带右段，点击卡面 = [装配]/[T]/[强化]。
## 用法：godot --path . --script res://tests/capture_gear_zone.gd
## 产出：proto/_gear_zone.png（整屏）/ proto/_gear_zone_crop.png（装备区放大）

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


func _add_gear(sim, side: int, cid: String, host_uid: int = -1,
		empowered: int = 0, exhausted: bool = false) -> Dictionary:
	var g := {
		"uid": int(sim.gear_uid_seq), "cid": cid, "side": side, "host_uid": host_uid,
		"empowered": empowered, "exhausted": exhausted, "card": sim.cards[cid],
		"deploy": false, "deployed": false, "bf": -1, "fleeting": false,
	}
	sim.gear_uid_seq = int(sim.gear_uid_seq) + 1
	(sim.gear[side] as Array).append(g)
	return g


func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await process_frame
	var bundle: Dictionary = CardDB.bundle_of(DeckStore.ALL_POOL)
	AppState.pool_id = DeckStore.ALL_POOL
	AppState.format = "normal"
	AppState.mode = "hotseat"
	AppState.use_custom = false
	AppState.deck = []
	AppState.deck_name = "装备区测试"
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
	# 一名基地单位当装配宿主（装备区与基地单位同带，顺便验证叠放）
	var unit_cid := ""
	for cid in sim.cards.keys():
		var c: Dictionary = sim.cards[cid]
		if String(c.get("card_type", "")) == "Unit":
			unit_cid = String(cid)
			break
	var nuid := int(sim.uid_seq)
	sim.uid_seq = int(sim.uid_seq) + 1
	sim.units.append({
		"uid": nuid, "cid": unit_cid, "side": 0, "col": 1, "row": 5,
		"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
		"immune": false, "card": sim.cards[unit_cid], "empowered": 0,
	})
	# 四类装备：可装配 / 需强化 / 已装配 / 敌方
	_add_gear(sim, 0, "sfd-133-221")                       # 轻灵之靴 [装配][C]
	_add_gear(sim, 0, "ven-054-166")                       # 可疑之书 [强化]
	_add_gear(sim, 0, "sfd-073-221", nuid)                 # 海克斯注力刚壁（已装配）
	_add_gear(sim, 1, "ven-027-166")                       # 敌方杠锤
	sim.recompute_control()
	inst.render()
	await _wait(8)

	print("INFO gear_box children=%d" % inst.gear_box.get_child_count())
	for i in range(inst.gear_box.get_child_count()):
		var n: Control = inst.gear_box.get_child(i)
		print("  card[%d] min=%s tooltip=%s" % [
			i, str(n.custom_minimum_size), String(n.tooltip_text).split("\n")[0]])
	_shot("res://proto/_gear_zone.png")
	_crop("res://proto/_gear_zone_crop.png", Rect2i(840, 680, 560, 130), 3)

	# 点击第一张（轻灵之靴）→ 应进入 [装配] 选宿主
	var first: Control = inst.gear_box.get_child(0)
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	first.gui_input.emit(ev)
	await _wait(4)
	var pt: Dictionary = sim.pending_target
	print("CLICK equip pending kind=%s side=%d hint=%s" % [
		String(pt.get("kind", "")), int(pt.get("side", -1)), String(inst.hint_label.text)])
	if not pt.is_empty():
		sim.cancel_target(0)
		inst.render()
		await _wait(4)

	# 点击「可疑之书」→ 应走 [强化]（无待决目标）
	var second: Control = inst.gear_box.get_child(1)
	print("INFO empower tooltip=%s" % String(second.tooltip_text).replace("\n", " | "))
	print("INFO empower_block=%s" % sim.empower_block_reason(0, (sim.gear[0] as Array)[1]))
	second.gui_input.emit(ev)
	await _wait(4)
	print("CLICK empower pending kind=%s empowered=%d hint=%s" % [
		String(sim.pending_target.get("kind", "")),
		int((sim.gear[0] as Array)[1].get("empowered", 0)),
		String(inst.hint_label.text)])
	inst.render()
	await _wait(4)
	_shot("res://proto/_gear_zone_after.png")

	# 多件装备：卡图应在预留区内等比收窄，不压到基地单位
	for i in range(4):
		_add_gear(sim, 0, "sfd-133-221")
	inst.render()
	await _wait(6)
	print("INFO many gear cards=%d" % inst.gear_box.get_child_count())
	_shot("res://proto/_gear_zone_many.png")
	_crop("res://proto/_gear_zone_many_crop.png", Rect2i(760, 640, 640, 180), 3)
	print("DONE")
	quit(0)