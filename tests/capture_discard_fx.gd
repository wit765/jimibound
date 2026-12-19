extends SceneTree
## 弃牌特效「碎笺入篓」专项截图：直接发 card_discard cue，抓飞卡/落点微尘/播完三帧。
## 用环境变量 DISCARD720=1 切 720p；窗口模式运行（非 headless，特效才会播）。
const AppState := preload("res://scripts/AppState.gd")
const DisplayFit := preload("res://scripts/DisplayFit.gd")

func _frames(n: int) -> void:
	for i in range(n):
		await process_frame

func _snap(name: String) -> void:
	RenderingServer.force_draw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	var tag := "720" if OS.get_environment("DISCARD720") == "1" else "1080"
	img.save_png("res://proto/_vfx_discard_%s_%s.png" % [tag, name])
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

	# 打印实际起终点坐标，核对飞卡路径
	print("PHASE ", battle.sim.phase)
	print("HAND_CENTER ", battle._hand_fan_center(0))
	print("TRASH_CENTER ", battle._trash_center(0))
	print("HAND_RECT ", battle.hand_box.get_global_rect())

	# 触发弃牌特效：走真实 cue 出口（与手动弃/自动弃同源），side=0 我方手牌→右下弃牌堆。
	battle.sim.cue_fired.emit("card_discard", {"count": 3, "side": 0})

	# 飞行中 0.1s、首张落地微尘 0.55s、全落定 0.8s、播完 1.6s
	await _frames(6)
	await _snap("fly")
	await _frames(27)
	await _snap("land")
	await _frames(15)
	await _snap("land2")
	await _frames(55)
	await _snap("after")
	print("DONE")
	quit()
