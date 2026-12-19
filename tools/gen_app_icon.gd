extends SceneTree
## 从 icon_source.png（2048×2048，圆形猫图标）生成 Android 启动图标：
##   icons/icon.png                 512×512  项目/商店/桌面窗口图标（保留原图白角）
##   icons/icon_192.png             192×192  Android 传统 launcher 图标
##   icons/icon_foreground_432.png  432×432  自适应图标前景（圆形内容缩进 66% 安全区）
##   icons/icon_background_432.png  432×432  自适应图标背景（取圆形底色）
## 用法：godot --headless --path . --script res://tools/gen_app_icon.gd

const SRC := "res://assets/_sources/icon_source.png"
const OUT_MAIN := "res://icons/icon.png"
const OUT_192 := "res://icons/icon_192.png"
const OUT_FG := "res://icons/icon_foreground_432.png"
const OUT_BG := "res://icons/icon_background_432.png"
const SAFE_RATIO := 0.66   # Android 自适应图标安全区：72/108


func _warm(c: Color) -> float:
	return c.r - c.b


func _find_circle(img: Image) -> Dictionary:
	var w := img.get_width()
	var h := img.get_height()
	var cx := w / 2
	var cy := h / 2
	# 圆形底色是偏暖的奶油色（r-b ≈ 0.13），外部是近白（r-b ≈ 0）。
	var l := cx
	var r := cx
	for x in range(w):
		if _warm(img.get_pixel(x, cy)) > 0.02:
			l = x
			break
	for x in range(w - 1, -1, -1):
		if _warm(img.get_pixel(x, cy)) > 0.02:
			r = x
			break
	var t := cy
	var b := cy
	for y in range(h):
		if _warm(img.get_pixel(cx, y)) > 0.02:
			t = y
			break
	for y in range(h - 1, -1, -1):
		if _warm(img.get_pixel(cx, y)) > 0.02:
			b = y
			break
	var side := mini(r - l + 1, b - t + 1)
	return {"center": Vector2i((l + r) / 2, (t + b) / 2), "radius": side / 2,
		"rect": Rect2i((l + r) / 2 - side / 2, (t + b) / 2 - side / 2, side, side)}


func _save(img: Image, path: String) -> void:
	var err := img.save_png(path)
	print("GEN ", path, " ", img.get_size(), " err=", err)


func _bg_color(img: Image, c: Dictionary) -> Color:
	# 取圆形内、远离猫脸的四个方位采样平均，避开猫毛/描边。
	var cen: Vector2i = c["center"]
	var rad: int = c["radius"]
	var probe := [
		Vector2i(cen.x, cen.y - int(rad * 0.86)),
		Vector2i(cen.x, cen.y + int(rad * 0.86)),
		Vector2i(cen.x - int(rad * 0.86), cen.y),
		Vector2i(cen.x + int(rad * 0.86), cen.y),
	]
	var acc := Color(0, 0, 0, 0)
	for p in probe:
		var pc: Color = img.get_pixel(p.x, p.y)
		acc.r += pc.r
		acc.g += pc.g
		acc.b += pc.b
	acc.r /= probe.size()
	acc.g /= probe.size()
	acc.b /= probe.size()
	return Color(acc.r, acc.g, acc.b, 1.0)


func _init() -> void:
	var src := Image.new()
	if src.load(SRC) != OK:
		push_error("无法读取 " + SRC)
		quit(1)
		return
	if src.is_compressed():
		src.decompress()
	src.convert(Image.FORMAT_RGBA8)
	var circle := _find_circle(src)
	var rect: Rect2i = circle["rect"]
	var bg := _bg_color(src, circle)
	print("SRC ", src.get_size(), " circle=", circle, " bg=", bg)

	# 传统图标：保留原图（圆形 + 白角），直接缩放。
	var main := src.duplicate()
	main.convert(Image.FORMAT_RGB8)
	main.resize(512, 512, Image.INTERPOLATE_LANCZOS)
	_save(main, OUT_MAIN)
	var main192 := src.duplicate()
	main192.convert(Image.FORMAT_RGB8)
	main192.resize(192, 192, Image.INTERPOLATE_LANCZOS)
	_save(main192, OUT_192)

	# 自适应前景：裁出圆形 → 缩到安全区大小 → 圆形 alpha 蒙版 → 居中放进 432 画布。
	var fg_size := 432
	var diameter := int(round(fg_size * SAFE_RATIO))
	var fg := src.get_region(rect)
	fg.convert(Image.FORMAT_RGBA8)
	fg.resize(diameter, diameter, Image.INTERPOLATE_LANCZOS)
	var cc := diameter / 2.0
	var rr := diameter / 2.0 - 0.5
	var edge := bg
	for y in range(diameter):
		for x in range(diameter):
			var d := Vector2(x + 0.5 - cc, y + 0.5 - cc).length()
			var a := clampf(rr + 0.5 - d, 0.0, 1.0)
			var c := fg.get_pixel(x, y)
			if a <= 0.0:
				# 透明像素填奶油底色：双线性缩放时不产生白边。
				c = edge
			c.a = a
			fg.set_pixel(x, y, c)
	var canvas := Image.create(fg_size, fg_size, false, Image.FORMAT_RGBA8)
	canvas.fill(Color(bg.r, bg.g, bg.b, 0.0))
	canvas.blit_rect(fg, Rect2i(0, 0, diameter, diameter),
		Vector2i((fg_size - diameter) / 2, (fg_size - diameter) / 2))
	_save(canvas, OUT_FG)

	# 自适应背景：纯奶油底（与圆形底色一致），避免白角被系统蒙版裁出补丁。
	var bgimg := Image.create(fg_size, fg_size, false, Image.FORMAT_RGB8)
	bgimg.fill(bg)
	_save(bgimg, OUT_BG)
	quit(0)