extends SceneTree
## 我方单位「打出动画」验收：连拍飞行中一帧 + 落位后一帧。
## 重点看：我方打出是否也有飞卡 + 落点柔光，且飞行期间落点实体卡隐形（无残影）。
## 用法：godot --path . --script res://tests/capture_my_unit_play_anim.gd
## 产出：proto/_my_play_fly.png / proto/_my_play_after.png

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
	# 找一张低费单位牌塞给我方，并补足符文
	var cid := ""
	var best_cost := 99
	for k in (sim.cards as Dictionary).keys():
		var c: Dictionary = sim.cards[k]
		if not ("Unit" in (c.get("types", []) as Array)):
			continue
		var ec := int(c.get("energy", 0))
		if ec < best_cost:
			best_cost = ec
			cid = String(k)
	print("INFO my_unit_cid=%s cost=%d" % [cid, best_cost])
	for i in range(best_cost + 2):
		var deck: Array = sim.ps[0]["rune_deck"]
		if deck.is_empty():
			break
		var rr: Dictionary = deck.pop_back()
		rr["exhausted"] = false
		(sim.ps[0]["rune_field"] as Array).append(rr)
	var hi: int = (sim.ps[0]["hand"] as Array).size()
	(sim.ps[0]["hand"] as Array).append(cid)
	sim.side = 0
	sim.phase = "MAIN"
	var ok: bool = sim.play_card(hi, 0, false, sim.BF_ROW)
	var uid := -1
	for u in sim.units:
		if int(u["side"]) == 0 and String(u["cid"]) == cid:
			uid = maxi(uid, int(u["uid"]))
	print("INFO play_ok=%s uid=%d" % [ok, uid])
	inst.render()
	await process_frame

	var layer := _anim_layer(inst)
	var fly: Control = layer.get_child(0) if layer != null else null
	var node: Control = inst._find_unit_node(uid)
	print("DIAG start: layer=%s fly=%s node=%s node_alpha=%.2f fly_pos=%s" % [
		layer != null, fly != null, node != null,
		(float(node.modulate.a) if node != null else -1.0),
		str(fly.global_position) if fly != null else "none"])
	for i in range(12):
		await process_frame
	var node_mid: Control = inst._find_unit_node(uid)
	var lm := _anim_layer(inst)
	var fcard: Control = lm.get_child(0) if lm != null else null
	print("DIAG mid: fly_center=%s node_center=%s node_alpha=%.2f" % [
		str((fcard.global_position + fcard.size * 0.5) if fcard != null else Vector2.ZERO),
		str(node_mid.get_global_rect().get_center()) if node_mid != null else "none",
		(float(node_mid.modulate.a) if node_mid != null else -1.0)])
	_shot("res://proto/_my_play_fly.png")

	var guard := 0
	while guard < 600 and _anim_layer(inst) != null:
		await process_frame
		guard += 1
	var node_end: Control = inst._find_unit_node(uid)
	print("DIAG landed after %d frames: node_center=%s node_alpha=%.2f" % [
		guard,
		str(node_end.get_global_rect().get_center()) if node_end != null else "none",
		(float(node_end.modulate.a) if node_end != null else -1.0)])
	_shot("res://proto/_my_play_after.png")
	await _wait(30)
	quit(0)
