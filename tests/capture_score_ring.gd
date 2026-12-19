extends SceneTree
## 计分器玻璃金环视觉验收：注入比分覆盖 未到达/已到达/当前分/终点 四种节点。
## DISCARD720=1 切 720p。产出 proto/_score_ring_{1080,720}_{full,left,right}.png
const AppState := preload("res://scripts/AppState.gd")

func _frames(n: int) -> void:
	for i in range(n):
		await process_frame

func _snap(name: String, r: Rect2i = Rect2i(-1, -1, -1, -1)) -> void:
	RenderingServer.force_draw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	var tag := "720" if OS.get_environment("DISCARD720") == "1" else "1080"
	if r.size.x > 0:
		img = img.get_region(r)
		var z := 3 if tag == "1080" else 4
		img.resize(img.get_width() * z, img.get_height() * z, Image.INTERPOLATE_NEAREST)
	img.save_png("res://proto/_score_ring_%s_%s.png" % [tag, name])
	print("SNAP %s" % name)

func _init() -> void:
	var win_size := Vector2i(1920, 1080)
	if OS.get_environment("DISCARD720") == "1":
		win_size = Vector2i(1280, 720)
	DisplayServer.window_set_size(win_size)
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
	await _frames(3)

	# 注入比分：我方 5（已到达+当前），对手 8（终点金环），覆盖全部节点状态
	battle.sim.ps[0]["score"] = 5
	battle.sim.ps[1]["score"] = 8
	battle.render()
	await _frames(3)

	if win_size.x == 1920:
		await _snap("full")
		await _snap("left", Rect2i(0, 340, 150, 390))
		await _snap("right", Rect2i(1490, 340, 150, 390))
	else:
		await _snap("full")
		await _snap("left", Rect2i(0, 226, 100, 260))
		await _snap("right", Rect2i(994, 226, 100, 260))
	print("score0=", battle.sim.ps[0]["score"], " score1=", battle.sim.ps[1]["score"])
	print("DONE")
	quit()
