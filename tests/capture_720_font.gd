extends SceneTree
## 720p 字号补偿验收：在 1280×720 真实窗口下搭开始页 + 战斗页，
## 检查 ui_font() 补偿后战报/输入框/按钮文字是否可读、有无溢出。
const AppState := preload("res://scripts/AppState.gd")
const CardDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const DisplayFit := preload("res://scripts/DisplayFit.gd")

func _snap(name: String, n: Node) -> void:
	for i in range(4):
		await process_frame
	RenderingServer.force_draw()
	await RenderingServer.frame_post_draw
	var img: Image = n.get_texture().get_image()
	img.save_png("res://proto/_720font_%s.png" % name)
	print("SNAP %s size=%s" % [name, str(img.get_size())])

func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 720))
	await process_frame
	print("scale=", DisplayFit.render_scale())

	# 开始页
	var start: Control = load("res://scenes/Start.tscn").instantiate()
	root.add_child(start)
	await _snap("start", root)
	root.remove_child(start)
	start.free()
	await process_frame

	# 战斗页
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
	# 塞几条战报，撑满战报栏看字号
	for i in range(14):
		sim.log_line("第%d回合：单位打出并征服了一处战场" % (i + 1), "good")
	battle.render()
	await _snap("battle", root)
	print("DONE")
	quit()
