extends SceneTree
## 为 SFD（铸魂淬炼）生成卡面缩略图（150x210 普通卡 / 战场卡保留完整横版）。
## 本机 python 是 Windows Store 占位程序，无法运行 tools/build_ven_thumbs.py，
## 故用 Godot 的 Image API 做等价处理。
## 用法：godot --headless --path . --script res://tools/make_sfd_thumbs.gd

const SET_ID := "SFD"


func _init() -> void:
	var db: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string("res://data/cards.json"))
	if db.is_empty():
		print("THUMBS FAIL: cards.json 读取失败")
		quit(1)
		return
	var done := 0
	var skipped := 0
	var miss: Array = []
	for c in (db.get("cards", []) as Array):
		if String((c as Dictionary).get("set_id", "")).to_upper() != SET_ID:
			continue
		var id := String(c["id"])
		var dst := "res://proto/thumbs/%s.jpg" % id
		if FileAccess.file_exists(dst):
			skipped += 1
			continue
		var src := "res://" + String(c["image_file"])
		if not FileAccess.file_exists(src):
			miss.append(id)
			continue
		var img := Image.load_from_file(src)
		if img == null or img.is_empty():
			miss.append(id)
			continue
		img.convert(Image.FORMAT_RGB8)
		var w := img.get_width()
		var h := img.get_height()
		var is_bf := (c.get("types", []) as Array).has("Battlefield")
		if is_bf:
			var sc := minf(320.0 / float(w), 320.0 / float(h))
			img.resize(maxi(1, int(w * sc)), maxi(1, int(h * sc)), Image.INTERPOLATE_LANCZOS)
		else:
			var ratio := 150.0 / 210.0
			var nw := w
			var nh := h
			var x0 := 0
			var y0 := 0
			if float(w) / float(h) > ratio:
				nw = int(float(h) * ratio)
				x0 = (w - nw) / 2
			else:
				nh = int(float(w) / ratio)
				y0 = int(float(h - nh) * 0.28)
			img = img.get_region(Rect2i(x0, y0, nw, nh))
			img.resize(150, 210, Image.INTERPOLATE_LANCZOS)
		var err := img.save_jpg(dst, 0.8)
		if err != OK:
			miss.append(id)
			continue
		done += 1
		if done % 50 == 0:
			print("  ... %d" % done)
	print("SFD THUMBS done=%d skipped=%d miss=%d" % [done, skipped, miss.size()])
	if not miss.is_empty():
		print("缺图: %s" % ", ".join(miss.slice(0, 10)))
	quit(0)