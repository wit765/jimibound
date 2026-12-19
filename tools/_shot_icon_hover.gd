extends SceneTree
## 对比图：左=修复前 hover 态（内边距 12，图标缩小回中心）；右=修复后（内边距 4，图标不缩）。
## 两个按钮尺寸/图标/icon_max_width/expand_icon 完全相同，唯一差别是 content margin。

func _frames(n: int) -> void:
	for i in range(n):
		await process_frame


func _mk(margin: int) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(34, 34)
	b.icon = load("res://assets/ui/icons/chevron-left.svg")
	b.expand_icon = true
	b.add_theme_constant_override("icon_max_width", 32)
	var sb := StyleBoxTexture.new()
	sb.texture = load("res://assets/ui/themes/star/btn06_normal.png")
	sb.texture_margin_left = 12
	sb.texture_margin_top = 10
	sb.texture_margin_right = 12
	sb.texture_margin_bottom = 10
	sb.content_margin_left = margin
	sb.content_margin_right = margin
	sb.content_margin_top = margin / 2
	sb.content_margin_bottom = margin / 2
	b.add_theme_stylebox_override("normal", sb)
	return b


func _init() -> void:
	root.size = Vector2i(640, 360)
	await _frames(2)
	var bg := ColorRect.new()
	bg.color = Color(0.035, 0.05, 0.11)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)

	var box := HBoxContainer.new()
	box.position = Vector2(250, 150)
	box.add_theme_constant_override("separation", 90)
	root.add_child(box)
	box.add_child(_mk(12))  # 左：修复前 hover
	box.add_child(_mk(4))   # 右：修复后

	var l1 := Label.new()
	l1.text = "修复前 hover（内边距12）"
	l1.position = Vector2(160, 200)
	l1.add_theme_color_override("font_color", Color(1, 0.6, 0.6))
	root.add_child(l1)
	var l2 := Label.new()
	l2.text = "修复后 hover（内边距4）"
	l2.position = Vector2(380, 200)
	l2.add_theme_color_override("font_color", Color(0.5, 1, 0.75))
	root.add_child(l2)

	await _frames(6)
	root.get_viewport().get_texture().get_image().save_png("res://reports/icon_hover_fix_compare.png")
	print("SAVED icon_hover_fix_compare")
	quit()
