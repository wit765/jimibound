extends SceneTree
## 飞卡抛物线轨迹线验收：抓打出动画飞行中途一帧，确认有一条细弧线指向落点。
## 轨迹线是 FxTrail 内部类节点（z_index=15、无子节点、full rect），飞卡层同 z 但有子节点。
## 用法：godot --path . --script res://tests/capture_arc_trail.gd（须带窗口，headless 取不到纹理）
## 产出：proto/_arc_trail_fly.png / proto/_arc_trail_after.png

const AppState := preload("res://scripts/AppState.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const CardDB := preload("res://scripts/CardDB.gd")


func _wait(n: int) -> void:
	for i in range(n):
		await process_frame


func _shot(path: String) -> void:
	var img: Image = root.get_texture().get_image()
	print("CAPTURE %s err=%d" % [path, img.save_png(path)])


## 找 FxTrail 节点：spawn 时打了 arc_trail meta。
func _trail_node(inst) -> Control:
	for ch in inst.get_children():
		var c := ch as Control
		if c != null and c.has_meta("arc_trail"):
			return c
	return null


## 找飞卡层：z_index==15 且有子节点（TextureRect 卡面）。
func _fly_layer(inst) -> Control:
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
	sim.play_card(hi, 0, false, sim.BF_ROW)
	inst.render()
	await process_frame

	var trail := _trail_node(inst)
	var fly := _fly_layer(inst)
	print("DIAG start: trail=%s fly=%s" % [trail != null, fly != null])

	# 等轨迹线推进到中段再截（prog 0.35~0.8）；窗口帧率高，按进度而非帧数。
	var guard := 0
	var shot_done := false
	while guard < 240:
		await process_frame
		guard += 1
		trail = _trail_node(inst)
		if trail == null:
			continue
		var prog := float(trail.get("prog"))
		if prog >= 0.35 and prog <= 0.85:
			var fcard: Control = null
			fly = _fly_layer(inst)
			if fly != null and fly.get_child_count() > 0:
				fcard = fly.get_child(0) as Control
			print("DIAG mid: prog=%.2f alpha=%.2f fly_center=%s" % [
				prog, float(trail.get("alpha")),
				str((fcard.global_position + fcard.size * 0.5) if fcard != null else Vector2.ZERO)])
			_shot("res://proto/_arc_trail_fly.png")
			shot_done = true
			break
	if not shot_done:
		print("WARN 未能在中段截到轨迹线（guard=%d）" % guard)

	# 等动画结束，确认线被回收
	guard = 0
	while guard < 600 and (_trail_node(inst) != null or _fly_layer(inst) != null):
		await process_frame
		guard += 1
	print("DIAG end after %d frames: trail=%s fly=%s" % [
		guard, _trail_node(inst) != null, _fly_layer(inst) != null])
	_shot("res://proto/_arc_trail_after.png")
	await _wait(30)
	quit(0)
