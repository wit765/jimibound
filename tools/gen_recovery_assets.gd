extends SceneTree
## 重建被误删的 UI 贴图（卡背×3 / 积分轨道墨迹底图）。逐卡美术在 proto/thumbs，未受影响。
## godot --headless --path . --script res://tools/gen_recovery_assets.gd

func _init() -> void:
	# 卡背：蓝（主牌堆）/ 白（符文牌堆）/ 黑（战场牌堆），带简单描边
	var specs := [
		["res://assets/ui/cardbacks/cardback_blue.png", Color(0.13, 0.23, 0.42)],
		["res://assets/ui/cardbacks/cardback_white.png", Color(0.92, 0.91, 0.86)],
		["res://assets/ui/cardbacks/cardback_black.png", Color(0.10, 0.10, 0.12)],
	]
	for sp in specs:
		var img := Image.create(240, 336, false, Image.FORMAT_RGBA8)
		var base: Color = sp[1]
		img.fill(base)
		var edge := base.darkened(0.35)
		for x in range(240):
			for y in range(336):
				if x < 3 or y < 3 or x >= 237 or y >= 333:
					img.set_pixel(x, y, edge)
				elif x == 16 or y == 16 or x == 223 or y == 319:
					img.set_pixel(x, y, base.lerp(Color.WHITE, 0.25))
		img.save_png(sp[0])
		print("saved ", sp[0])

	# 积分轨道墨迹底图：1536×1024，竖向轨道 + 9 个节点（0 分在底、8 分在顶）
	var w := 1536
	var h := 1024
	var rail := Image.create(w, h, false, Image.FORMAT_RGBA8)
	rail.fill(Color(0, 0, 0, 0))
	var ink := Color(0.14, 0.11, 0.08, 0.85)
	# 中央墨迹竖条（手绘感：宽度随 y 微抖动）
	var cx := w / 2
	for y in range(60, h - 60):
		var half := 26 + int(6.0 * sin(y * 0.05)) + int(4.0 * sin(y * 0.013 + 1.7))
		for x in range(cx - half, cx + half):
			if x >= 0 and x < w:
				var a := 0.75 + 0.2 * sin(x * 0.21 + y * 0.03)
				rail.set_pixel(x, y, Color(ink.r, ink.g, ink.b, clampf(a, 0.4, 0.95)))
	# 9 个节点圆心：0 分在底（y=h-80），8 分在顶（y=80）
	for n in range(9):
		var t := float(n) / 8.0
		var ny := int(h - 80 - t * (h - 160))
		var r := 22
		for x in range(cx - r - 3, cx + r + 3):
			for y in range(ny - r - 3, ny + r + 3):
				if x < 0 or x >= w or y < 0 or y >= h:
					continue
				var d := Vector2(x - cx, y - ny).length()
				if d <= r:
					rail.set_pixel(x, y, Color(0.9, 0.78, 0.35, 0.95))
				elif d <= r + 3:
					rail.set_pixel(x, y, Color(0.2, 0.15, 0.1, 0.8))
	rail.save_png("res://assets/ui/points_rail/ink_brushwork.png")
	print("saved res://assets/ui/points_rail/ink_brushwork.png")
	quit(0)
