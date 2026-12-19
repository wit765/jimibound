extends SceneTree
## 验收：刀锋舞者（Irelia, Blade Dancer）三种印刷是否齐全 —— 基础 195 / 平行 195a(新) / 展示 246。
## 用法：godot --path . --script res://tests/capture_bladedancer_arts.gd （窗口模式，勿 --headless）
## 产物：proto/_bladedancer_3arts.png

func _snap(path: String) -> void:
	await process_frame
	var img: Image = root.get_texture().get_image()
	print("CAPTURE err=%d size=%s path=%s" % [img.save_png(path), str(img.get_size()), path])

func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await process_frame
	var inst: Control = load("res://scenes/Start.tscn").instantiate()
	root.add_child(inst)
	await process_frame
	await process_frame
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	await process_frame
	inst.visible = false   # 只留我们拼的三张卡，遮掉底下的开始页

	var bg := ColorRect.new()
	bg.color = Color(0.06, 0.10, 0.17, 1.0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)

	var title := Label.new()
	title.text = "刀锋舞者 · 三种印刷（新增：平行异画 SFD-195a / Naifan Zhang）"
	title.position = Vector2(80, 40)
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", Color(0.90, 0.73, 0.32))
	root.add_child(title)

	var hb := HBoxContainer.new()
	hb.position = Vector2(80, 130)
	hb.add_theme_constant_override("separation", 48)
	root.add_child(hb)
	var items := [
		["sfd-195-221", "基础 rare · SFD-195 (Pandart Studio)"],
		["sfd-195a-221", "平行异画 · SFD-195a (Naifan Zhang)  ★新增"],
		["sfd-246-221", "展示 showcase · SFD-246 (Grafit Studio)"],
	]
	for it in items:
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 14)
		hb.add_child(col)
		col.add_child(inst._legend_frame(String(it[0]), 340, 476))
		var lb := Label.new()
		lb.text = String(it[1])
		lb.add_theme_font_size_override("font_size", 22)
		lb.add_theme_color_override("font_color", Color(0.86, 0.92, 0.98))
		col.add_child(lb)
	await process_frame
	await process_frame
	await process_frame
	await _snap("res://proto/_bladedancer_3arts.png")

	root.remove_child(inst)
	inst.free()
	await process_frame
	quit(0)
