extends SceneTree
## 底部条视觉验收：手牌扇形 + 符文区（符文网格 / 符能 / 符文堆）。
## 用法：godot --path . --script res://tests/capture_battle_fan.gd
## 产出：proto/_ui_battle_full.png / _ui_battle_bottom.png / _ui_battle_runes.png / _ui_battle_hand.png

func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await process_frame
	var inst: Control = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(inst)
	for i in range(8):
		await process_frame
	inst._skip_mulligan()
	# 等够久：符文召出的飞牌 / 落位光环要走完，否则截到动画中间帧会误判成「卡叠在一起」
	for i in range(400):
		await process_frame
	for i in range(3):
		await process_frame
	print("INFO rune field=%d deck=%d slots=%d fx=%d" % [
		(inst.sim.ps[0]["rune_field"] as Array).size(),
		(inst.sim.ps[0]["rune_deck"] as Array).size(),
		inst.rune_field_box.get_child_count(), inst.rune_fx_layer.get_child_count()])
	print("INFO hand kids=%d box=%s" % [
		inst.hand_box.get_child_count(), str(inst.hand_box.size.round())])

	var img: Image = root.get_texture().get_image()
	print("CAPTURE err=%d" % img.save_png("res://proto/_ui_battle_full.png"))
	var bottom := img.get_region(Rect2i(0, 700, 1920, 380))
	bottom.save_png("res://proto/_ui_battle_bottom.png")
	var runes := img.get_region(Rect2i(0, 690, 210, 390))
	runes.resize(runes.get_width() * 3, runes.get_height() * 3, Image.INTERPOLATE_LANCZOS)
	runes.save_png("res://proto/_ui_battle_runes.png")
	var hand := img.get_region(Rect2i(210, 840, 1190, 240))
	hand.save_png("res://proto/_ui_battle_hand.png")
	print("CAPTURE crops ok")
	quit(0)
