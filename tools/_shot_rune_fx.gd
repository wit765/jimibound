extends SceneTree
## 符文激活特效实机验证：开局 → 开始回合（触发符文召出）→ 在飞牌/落位途中连拍。
## 符文激活挂在 _rune_card_landed 上，时长 0.67s；落位后连拍若干帧抓峰值。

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
	for i in range(8):
		await process_frame
	var sim = battle.sim
	sim.side = 0
	sim.start_turn(0)
	battle.render()
	# 飞牌约 0.5s（抽牌 0.10 + 抬起 0.14 + 飞行 0.26），落位后特效再播 0.67s。
	# 每帧推进一点，在落位后的峰值窗口内抓图。
	var shot := 0
	for i in range(70):
		await process_frame
		if i in [18, 26, 34, 42, 50]:
			root.get_viewport().get_texture().get_image().save_png(
				"res://reports/starfx_rune_live_%d.png" % i)
			shot += 1
	print("SAVED %d frames" % shot)
	quit(0)
