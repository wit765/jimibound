extends SceneTree
## 战斗结算预览弹窗专项截图：直接触发 _show_fx(combat_kill)，核对卡图/字号/布局。
const AppState := preload("res://scripts/AppState.gd")
const DisplayFit := preload("res://scripts/DisplayFit.gd")

func _snap(name: String, n: Node) -> void:
	for i in range(5):
		await process_frame
	RenderingServer.force_draw()
	await RenderingServer.frame_post_draw
	var img: Image = n.get_texture().get_image()
	img.save_png("res://proto/_fxdialog_%s.png" % name)
	print("SNAP %s size=%s" % [name, str(img.get_size())])

func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await process_frame

	AppState.pool_id = "UNL"
	AppState.mode = "AI"
	var battle: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(battle)
	await process_frame
	var timer: Variant = battle.get("ai_timer")
	if timer != null:
		timer.stop()
	battle._skip_mulligan()
	var sim: Variant = battle.sim

	# 从卡池里取几个单位 cid 作展示样本
	var cards: Dictionary = sim.cards
	var unit_cids: Array = []
	for cid in cards.keys():
		var d: Dictionary = cards[cid]
		if String(d.get("type", "")) == "unit" or String(d.get("kind", "")) == "unit":
			unit_cids.append(cid)
		if unit_cids.size() >= 3:
			break
	if unit_cids.is_empty():
		unit_cids = cards.keys().slice(0, 3)
	print("sample cids=", unit_cids)

	var kills: Array = []
	for i in range(unit_cids.size()):
		kills.append({"cid": unit_cids[i], "might": 6 + i * 2, "side": i % 2})
	var ev := {
		"kind": "combat_kill", "land": "中路", "atk": 0, "def": 1,
		"ap": 14, "dp": 9, "kills": kills,
	}
	battle._show_fx(ev)
	await _snap("combat_kill", root)
	print("DONE")
	quit()
