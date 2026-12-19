extends SceneTree
## 星辉对战干净棋盘截图：只开局 + 跳过弃牌，不跑回合，
## 避免「弃牌选择」弹窗挡住战场面板。验证背景主题 + 战场环境循环。

const AppState := preload("res://scripts/AppState.gd")


func _init() -> void:
	root.size = Vector2i(1920, 1080)
	await process_frame
	await process_frame
	AppState.pool_id = "ALL"
	AppState.mode = "AI"
	AppState.use_custom = false
	var battle: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(battle)
	for i in range(10):
		await process_frame
	battle._skip_mulligan()
	for i in range(10):
		await process_frame
	battle.render()
	for i in range(14):
		await process_frame
	root.get_viewport().get_texture().get_image().save_png("res://reports/starfx_board.png")
	print("SAVED starfx_board")
	quit(0)
