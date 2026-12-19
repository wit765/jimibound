extends SceneTree
## 一次性工具：裁切截图局部并放大，用于肉眼验收细节。
## 用法：godot --path . --script res://tests/crop.gd -- <src> <x> <y> <w> <h> <scale> <out>

func _init() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() < 7:
		print("need 7 args")
		quit(1)
		return
	var img := Image.load_from_file(String(a[0]))
	if img == null:
		print("load fail")
		quit(1)
		return
	var r := Rect2i(int(a[1]), int(a[2]), int(a[3]), int(a[4]))
	var c := img.get_region(r)
	var s := int(a[5])
	if s > 1:
		c.resize(c.get_width() * s, c.get_height() * s, Image.INTERPOLATE_NEAREST)
	var err := c.save_png(String(a[6]))
	print("CROP err=%d -> %s (%dx%d)" % [err, String(a[6]), c.get_width(), c.get_height()])
	quit(0)
