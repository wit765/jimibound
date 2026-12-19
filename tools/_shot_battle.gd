extends SceneTree
const AppState := preload("res://scripts/AppState.gd")

func _init() -> void:
	AppState.pool_id = "ALL"
	AppState.mode = "AI"
	AppState.use_custom = false
	var battle: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(battle)
	for i in range(8):
		await process_frame
	battle._skip_mulligan()
	for i in range(6):
		await process_frame
	var sim = battle.sim
	# 跑 3 个回合的自动对局，让战场上有单位、有装备、有分数
	for turn in range(3):
		for side in [0, 1]:
			if sim.winner != -1:
				break
			sim.side = side
			sim.start_turn(side)
			for a in range(10):
				if sim.winner != -1:
					break
				var act: Dictionary = sim.plan_action(side)
				if String(act.get("type", "")) == "end":
					break
				sim.apply_action(act)
				battle.render()
				for i in range(3):
					await process_frame
					if side == 1 or int(sim.side) == 1:
						sim._auto_resolve_pending()
					if sim.side == 0 and not sim.pending_counter.is_empty() \
							and int(sim.pending_counter.get("actor", -1)) == 0:
						sim.decline_counter(0)
			battle._end_turn_pressed()
			for i in range(4):
				await process_frame
	# 点掉所有结算弹窗，拍干净棋盘
	for r2 in range(6):
		if not battle.fx_open and sim.fx_pending() == 0:
			break
		battle._fx_confirm()
		for i in range(2):
			await process_frame
	battle.render()
	for i in range(10):
		await process_frame
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png("res://reports/battle_bright.png")
	print("SAVED")
	quit(0)
