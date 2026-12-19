extends SceneTree
## 胜利特效专项截图：触发玩家胜利，在特效播放不同时间点抓帧。
const AppState := preload("res://scripts/AppState.gd")
const DisplayFit := preload("res://scripts/DisplayFit.gd")

func _frames(n: int) -> void:
	for i in range(n):
		await process_frame

func _snap(name: String) -> void:
	RenderingServer.force_draw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	img.save_png("res://proto/_vfx_victory_%s.png" % name)
	print("SNAP %s" % name)

func _init() -> void:
	var win_size := Vector2i(1920, 1080)
	if OS.get_environment("VFX720") == "1":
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
	await process_frame

	# 触发玩家胜利（走 _on_finished 完整路径，含 _play_victory_fx）
	battle.sim.ps[0]["score"] = 8
	battle.sim.ps[1]["score"] = 1
	# 结算页读玩家个人统计；据守 3 + 征服 5 = 自己 8 分，与比分自洽。
	battle.sim.stat_side[0] = {"showdowns": 2, "holds": 3, "conquers": 5, "legend_draws": 0}
	battle.sim.stat_side[1] = {"showdowns": 2, "holds": 1, "conquers": 0, "legend_draws": 0}
	battle._on_finished(0)

	# 特效播放中抓帧：约 0.25s 涟漪扩散+震屏 / 0.8s 字幕条+做旧滤镜全开
	await _frames(15)
	await _snap("mid")
	await _frames(33)
	await _snap("cine")
	await _frames(28)
	await _snap("late")
	# 三段式编排：奥义 1.55s → 淡出回战斗界面 → 弹窗 1.85s → 金涟 2.15s。
	await _frames(75)
	await _snap("after")   # 弹窗已落定、金涟起手
	await _frames(100)
	await _snap("final")   # 金涟扩散中段
	print("layer_after=", battle.victory_fx_layer)
	print("DONE")
	quit()
