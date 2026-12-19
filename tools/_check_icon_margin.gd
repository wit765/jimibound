extends SceneTree
## 临时诊断：纯图标按钮在 normal / hover 下的 StyleBox 内容内边距。
## 若两者不同，Button.expand_icon 会据此重新计算图标尺寸 → hover 时图标缩放。

func _init() -> void:
	var b := Button.new()
	UISkin.style_button_variant(b, "normal", Color.WHITE, true)
	for state in ["normal", "hover", "pressed", "disabled"]:
		var sb = b.get_theme_stylebox(state)
		if sb is StyleBoxTexture:
			var s := sb as StyleBoxTexture
			print("icon_only %-8s margin L=%d R=%d T=%d B=%d tex=%s" % [
				state, s.content_margin_left, s.content_margin_right,
				s.content_margin_top, s.content_margin_bottom, s.texture.resource_path])
	quit()
