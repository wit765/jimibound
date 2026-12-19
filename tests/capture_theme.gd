extends SceneTree
## 背景主题验收：三套主题各截开始页 + 战斗页（1080p），核对风格差异与描线色。
const AppState := preload("res://scripts/AppState.gd")

func _snap(name: String, n: Node) -> void:
	for i in range(4):
		await process_frame
	RenderingServer.force_draw()
	await RenderingServer.frame_post_draw
	var img: Image = n.get_texture().get_image()
	img.save_png("res://proto/_theme_%s.png" % name)
	print("SNAP %s" % name)

func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await process_frame
	AppState.load_settings()

	var themes: Array = ["ink", "bamboo", "paper"]
	for tid in themes:
		# 场景 _ready() 会调用 load_settings()，必须先写进配置文件才会被读回。
		AppState.bg_theme = tid
		AppState.save_settings()
		AppState._theme_bg_cache.clear()

		# 开始页
		var start: Control = load("res://scenes/Start.tscn").instantiate()
		root.add_child(start)
		await _snap("%s_start" % tid, root)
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
		await _snap("%s_battle" % tid, root)
		root.remove_child(battle)
		battle.free()
		await process_frame

	# 恢复默认，不污染玩家设置
	AppState.bg_theme = "ink"
	AppState.save_settings()
	print("THEME DONE")
	quit()
