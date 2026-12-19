extends SceneTree
## 符能池图标视觉验收：注入各领域符能，法力圈 + 符能图 + 数量角标。
## DISCARD720=1 切 720p。产出 proto/_pool_icons_{1080,720}.png + 放大裁切。
const AppState := preload("res://scripts/AppState.gd")

func _frames(n: int) -> void:
	for i in range(n):
		await process_frame

func _snap(name: String, crop: bool = false) -> void:
	RenderingServer.force_draw()
	await RenderingServer.frame_post_draw
	var img: Image = root.get_texture().get_image()
	var tag := "720" if OS.get_environment("DISCARD720") == "1" else "1080"
	if crop:
		# 符文区：RUNE_ZONE_X/Y = 218/566, 640x252；放大 2x 看清图标
		var r := Rect2i(210, 556, 660, 270)
		img = img.get_region(r)
		img.resize(img.get_width() * 2, img.get_height() * 2, Image.INTERPOLATE_NEAREST)
		img.save_png("res://proto/_pool_icons_%s_%s.png" % [tag, name])
	else:
		img.save_png("res://proto/_pool_icons_%s_%s.png" % [tag, name])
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

	# 先抓法力 0 的空池态：法力圈应整块隐藏，验证不显示「0」。
	battle.sim.mana_pool[0] = 0
	battle.sim.duel_mana_pool[0] = 0
	battle.render()
	await _frames(3)
	await _snap("empty")
	await _snap("empty_zone", true)

	# 走真实 [获得] API 提取资源：法力 + 各领域符能，验证端到端显示。
	battle.sim.add_resource(0, 4, 2, "any")    # 法力4 + 任意符能2
	battle.sim.add_resource(0, 2, 3, "fury")   # 法力2 + 炽烈符能3
	battle.sim.add_resource(0, 0, 1, "calm")
	battle.sim.add_resource(0, 0, 4, "mind")
	battle.sim.add_resource(0, 2, 2, "body")
	battle.sim.add_resource(0, 0, 1, "chaos")
	battle.sim.add_resource(0, 0, 5, "order")
	battle.render()
	await _frames(3)
	await _snap("full")
	await _snap("zone", true)
	print("pool=", battle.sim.power_pool[0])
	print("mana_label=", battle.pool_mana_label.text)
	print("icon_children=", battle.pool_power_icons.get_child_count())
	print("DONE")
	quit()
