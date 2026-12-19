extends SceneTree
## 加分特效视觉验收：触发 score_up cue，抓 爬升中/落点/播完 三帧。
## DISCARD720=1 切 720p。产出 proto/_score_up_{1080,720}_{fly,land,after}.png
const AppState := preload("res://scripts/AppState.gd")

func _frames(n: int) -> void:
	for i in range(n):
		await process_frame

func _snap(name: String) -> void:
	RenderingServer.force_draw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	var tag := "720" if OS.get_environment("DISCARD720") == "1" else "1080"
	img.save_png("res://proto/_score_up_%s_%s.png" % [tag, name])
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

	# 先设成 4 分（节点视觉基线），再触发 4→5 的加分 cue
	battle.sim.ps[0]["score"] = 4
	battle.render()
	await _frames(2)
	battle.sim.cue_fired.emit("score_up", {"side": 0, "score": 5})

	# 光点串 7 粒 × 0.045 起飞间隔 + 0.42 飞行 ≈ 0.7s；落点在 ~0.7s
	await _frames(14)   # ~0.23s 起飞
	await _snap("fly")
	await _frames(12)   # ~0.43s 流动中
	await _snap("mid")
	await _frames(18)   # ~0.73s 落点
	await _snap("land")
	await _frames(70)   # ~1.9s 播完
	await _snap("after")
	print("DONE")
	quit()
