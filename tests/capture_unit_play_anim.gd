extends SceneTree
## 敌方单位「打出动画」的位置与残影诊断：连拍动画途中两帧 + 落位一帧，
## 并打印「飞行卡落点」与「实体单位卡实际中心」的偏差、飞行期间实体卡是否隐形。
## 用法：godot --path . --script res://tests/capture_unit_play_anim.gd
## 产出：proto/_play_anim_fly.png / proto/_play_anim_land.png / proto/_play_anim_after.png

const AppState := preload("res://scripts/AppState.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")


func _wait(n: int) -> void:
	for i in range(n):
		await process_frame


func _shot(path: String) -> void:
	var img: Image = root.get_texture().get_image()
	print("CAPTURE %s err=%d" % [path, img.save_png(path)])


func _anim_layer(inst) -> Control:
	for ch in inst.get_children():
		var c := ch as Control
		if c != null and c.z_index == 15 and c.get_child_count() > 0:
			return c
	return null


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
	await _wait(420)

	var sim = inst.sim
	# 找一张单位牌塞给对手，并补足符文
	var cid := ""
	for k in (sim.cards as Dictionary).keys():
		var c: Dictionary = sim.cards[k]
		if "Unit" in (c.get("types", []) as Array):
			cid = String(k)
			break
	print("INFO unit_cid=%s" % cid)
	var cost := int((sim.cards[cid] as Dictionary).get("energy", 0))
	for i in range(cost + 2):
		var deck: Array = sim.ps[1]["rune_deck"]
		if deck.is_empty():
			break
		var rr: Dictionary = deck.pop_back()
		rr["exhausted"] = false
		(sim.ps[1]["rune_field"] as Array).append(rr)
	var hi: int = (sim.ps[1]["hand"] as Array).size()
	(sim.ps[1]["hand"] as Array).append(cid)
	sim.side = 1
	sim.phase = "MAIN"
	var ok: bool = sim.play_card(hi, 1, false, sim.BF_ROW)
	# 找出刚落场的这名单位
	var uid := -1
	for u in sim.units:
		if int(u["side"]) == 1 and String(u["cid"]) == cid:
			uid = maxi(uid, int(u["uid"]))
	print("INFO play_ok=%s uid=%d" % [ok, uid])
	inst.render()
	await process_frame

	# 记录动画卡与实体卡：飞行中 → 落位 → 结束
	var layer := _anim_layer(inst)
	var fly: Control = layer.get_child(0) if layer != null else null
	var node: Control = inst._find_unit_node(uid)
	print("DIAG start: layer=%s fly=%s node=%s node_alpha=%.2f" % [
		layer != null, fly != null, node != null,
		(float(node.modulate.a) if node != null else -1.0)])
	# 飞行途中：等 tween 跑到一半（~0.25s ≈ 窗口无限制帧率下约 60 帧）
	for i in range(40):
		await process_frame
	var node_mid: Control = inst._find_unit_node(uid)
	var fly_mid := _anim_layer(inst)
	var fcard: Control = fly_mid.get_child(0) if fly_mid != null else null
	print("DIAG mid: fly_center=%s node_center=%s node_alpha=%.2f" % [
		str((fcard.global_position + fcard.size * 0.5) if fcard != null else Vector2.ZERO),
		str(node_mid.get_global_rect().get_center()) if node_mid != null else "none",
		(float(node_mid.modulate.a) if node_mid != null else -1.0)])
	_shot("res://proto/_play_anim_fly.png")

	# 等动画层清空 = 落位
	var guard := 0
	while guard < 600 and _anim_layer(inst) != null:
		await process_frame
		guard += 1
	var node_end: Control = inst._find_unit_node(uid)
	print("DIAG landed after %d frames: fly_center_last=%s node_center=%s node_alpha=%.2f" % [
		guard,
		str((fcard.global_position + fcard.size * 0.5) if fcard != null and is_instance_valid(fcard) else "freed"),
		str(node_end.get_global_rect().get_center()) if node_end != null else "none",
		(float(node_end.modulate.a) if node_end != null else -1.0)])
	# 记录落点灯环残影：还有几个 z_index=15 层
	var leftover := 0
	for ch in inst.get_children():
		var cc := ch as Control
		if cc != null and cc.z_index == 15:
			leftover += 1
	print("DIAG leftover_layers=%d" % leftover)
	_shot("res://proto/_play_anim_land.png")
	await _wait(40)
	_shot("res://proto/_play_anim_after.png")
	quit(0)
