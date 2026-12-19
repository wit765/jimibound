extends SceneTree
## 回归：动画与特效**全关**时跑 3 个回合的自动对局。
## 断言两件事：
##   1) 没有任何单位卡停在 alpha=0（关动效后卡牌必须直接就位，不能永久隐形）；
##   2) 流程不卡死（能正常走到第 3 回合并 render）。

const AppState := preload("res://scripts/AppState.gd")


func _init() -> void:
	root.size = Vector2i(1920, 1080)
	await process_frame
	AppState.load_settings()
	AppState.pool_id = "ALL"
	AppState.mode = "AI"
	AppState.use_custom = false
	var battle: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(battle)
	# 全关：总闸 + 五个分项（总闸已足够，这里连分项一起关，验证两条路径都不出问题）。
	# 必须在实例化之后设：BattleScreen._ready() 会重新 load_settings() 把开关读回磁盘值。
	AppState.fx_master = false
	AppState.fx_battle = false
	AppState.fx_ambient = false
	AppState.fx_card_anim = false
	AppState.fx_ui_motion = false
	AppState.fx_shake = false
	for i in range(8):
		await process_frame
	battle._skip_mulligan()
	for i in range(6):
		await process_frame
	var sim = battle.sim
	for turn in range(6):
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
	for r2 in range(6):
		if not battle.fx_open and sim.fx_pending() == 0:
			break
		battle._fx_confirm()
		for i in range(2):
			await process_frame
	battle.render()
	for i in range(10):
		await process_frame

	# 断言：没有隐形单位卡
	var hidden := 0
	for u in sim.units:
		var uid := int(u.get("uid", -1))
		var n: Control = battle._find_unit_node(uid)
		if n != null and n.modulate.a < 0.05:
			hidden += 1
			print("隐形单位卡 uid=%d alpha=%.2f" % [uid, n.modulate.a])
	print("回合=%s 单位=%d 隐形卡=%d 飞行标记=%d" % [
		str(sim.turn), sim.units.size(), hidden, battle._fx_moving_uids.size()])
	root.get_viewport().get_texture().get_image().save_png("res://reports/fx_off_battle.png")
	print("SAVED fx_off_battle")
	quit(1 if (hidden > 0 or not battle._fx_moving_uids.is_empty()) else 0)
