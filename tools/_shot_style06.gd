extends SceneTree
## 06 暗玻璃按钮样式展示图（暗背景 / 亮背景双列对比）。
## 用法：
##   godot --headless --path . --window-size 1200,620 \
##         --script res://tools/_shot_style06.gd
## 产物：proto/_style06_buttons.png

const VARIANTS := ["normal", "hover", "selected", "cta", "danger", "disabled"]
const LABELS := ["Normal", "Hover", "Selected", "Primary CTA", "Blood / Danger", "Disabled"]


func _make_column(x: int, light: bool) -> void:
	var bg := ColorRect.new()
	bg.position = Vector2(x, 74)
	bg.size = Vector2(520, 500)
	bg.color = Color(0.055, 0.082, 0.135) if not light else Color(0.82, 0.72, 0.60)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bg)

	var title := Label.new()
	title.text = "亮背景 / 照片" if light else "暗色面板"
	title.position = Vector2(x + 20, 40)
	title.add_theme_color_override("font_color", Color.WHITE if not light else Color(0.12, 0.14, 0.18))
	title.add_theme_font_size_override("font_size", 20)
	root.add_child(title)

	for i in range(VARIANTS.size()):
		var v := String(VARIANTS[i])
		var b := Button.new()
		b.text = String(LABELS[i])
		b.position = Vector2(x + 60, 110 + i * 72)
		b.size = Vector2(400, 50)
		b.custom_minimum_size = Vector2(400, 50)
		b.add_theme_font_size_override("font_size", 17)
		if v == "disabled":
			UISkin.style_button_variant(b, v)
			b.disabled = true
		else:
			UISkin.style_button_variant(b, v if v != "hover" else "normal")
			# 静态展示 hover 态：直接把 normal 覆盖成 hover 纹理
			if v == "hover":
				b.add_theme_stylebox_override("normal", UISkin.sb_btn06("normal", "hover"))
		root.add_child(b)


func _init() -> void:
	var head := Label.new()
	head.text = "06 · 暗玻璃终版 —— 暗 / 亮背景自适应对比"
	head.position = Vector2(40, 8)
	head.add_theme_font_size_override("font_size", 22)
	head.add_theme_color_override("font_color", Color(0.62, 0.92, 1.0))
	root.add_child(head)
	_make_column(40, false)
	_make_column(640, true)

	for i in range(8):
		await process_frame
	var img: Image = root.get_texture().get_image()
	var err := img.save_png("res://proto/_style06_buttons.png")
	print("[style06] capture err=%d size=%s" % [err, str(img.get_size())])
	quit()
