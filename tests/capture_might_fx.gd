extends SceneTree
## 目视验收：三色战力浮字同屏（绿加战 / 紫减战 / 红法术伤害）+ 对数字号差异。
##   proto/_might_fx_triad.png  四种字号/颜色同屏：+3 / +25 / -N / -2
## 规格/渲染链路断言见 legacy/verify_might_fx.gd。
## 用法（要开窗口，不能 --headless）：godot --path . --script res://tests/capture_might_fx.gd

const AppState := preload("res://scripts/AppState.gd")


func _snap(path: String) -> void:
	await process_frame
	var img: Image = root.get_texture().get_image()
	var err := img.save_png(path)
	print("CAPTURE err=%d size=%s path=%s" % [err, str(img.get_size()), path])


func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	AppState.pool_id = "OGN"
	AppState.might_display = "always"
	await process_frame
	var inst: Control = (load("res://scenes/Battle.tscn") as PackedScene).instantiate()
	root.add_child(inst)
	for i in range(4):
		await process_frame
	inst._skip_mulligan()
	await process_frame
	var sim = inst.sim
	sim.fx_clear()
	inst.fx_open = false
	sim.side = 0
	sim.phase = "MAIN"
	sim.winner = -1

	var units: Array = []
	for cid in sim.cards.keys():
		var cd: Dictionary = sim.cards[String(cid)]
		if String(cd.get("card_type", "")) == "Unit" or (cd.get("types", []) as Array).has("Unit"):
			units.append(String(cid))
		if units.size() >= 4:
			break
	sim.units.clear()
	var us: Array = []
	for i in range(4):
		var u := {"uid": sim.uid_seq, "cid": units[i], "side": 0, "col": i * 2, "row": 3,
			"exhausted": false, "damage": 0, "buff_s": 0, "move_count": 0,
			"immune": false, "card": sim.cards[units[i]]}
		sim.uid_seq += 1
		sim.units.append(u)
		sim.place_unit(u, "bf0")
		us.append(u)

	# 先把第三张卡的战力钉到 8，保证后面降低一定有可测降幅（避免基础战力恰好=1 时无变化）
	us[2]["eff_might"] = 8
	# 建立基线（不飘字）
	inst.render()
	await process_frame
	# 同帧三类事件：加战 +3 / 加战 +25（大字号）/ 减战 -5 / 法术伤害 -2
	us[0]["gain"] = 3
	us[1]["gain"] = 25
	us[2]["eff_might"] = 3
	us[3]["damage"] = 2
	inst.render()
	# 弹簧 0.2s 内完成，0.24s 时字号稳定、上飘刚开始，三色最清晰
	await create_timer(0.24).timeout
	await _snap("res://proto/_might_fx_triad.png")

	root.remove_child(inst)
	inst.free()
	print("三色战力浮字截图完成")
	quit(0)
