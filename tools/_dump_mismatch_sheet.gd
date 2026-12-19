extends SceneTree
## 一次性：把 domain_image_audit.json 里全部 MISMATCH 的右下角裁出来拼图
func _init() -> void:
	var f := FileAccess.open("res://reports/domain_image_audit.json", FileAccess.READ)
	var audit: Dictionary = JSON.parse_string(f.get_as_text())
	var mm: Array = audit["results"].filter(func(x): return x["status"] == "MISMATCH")
	var cw := 300
	var ch := 170
	var per := 9
	var sheets := int(ceil(mm.size() / float(per)))
	for si in range(sheets):
		var batch := mm.slice(si * per, (si + 1) * per)
		var cols := 3
		var rows := int(ceil(batch.size() / float(cols)))
		var sheet := Image.create(cols * (cw + 10) + 10, rows * (ch + 30) + 10,
			false, Image.FORMAT_RGBA8)
		sheet.fill(Color(0.05, 0.05, 0.08))
		var fnt := ThemeDB.fallback_font
		for i in range(batch.size()):
			var m: Dictionary = batch[i]
			var img := Image.new()
			var p := "res://assets/cards/images/%s.png" % String(m["id"])
			if img.load(p) != OK:
				continue
			var w := img.get_width()
			var h := img.get_height()
			var crop := img.get_region(Rect2i(int(w * 0.80), int(h * 0.925),
				w - int(w * 0.80), h - int(h * 0.925)))
			crop.resize(cw, ch, Image.INTERPOLATE_NEAREST)
			var cx := (i % cols) * (cw + 10) + 10
			var cy := (i / cols) * (ch + 30) + 24
			sheet.blit_rect(crop, Rect2i(0, 0, cw, ch), Vector2i(cx, cy))
			var label := "%s %s D=%s I=%s" % [String(m["id"]).substr(0, 14),
				String(m["name"]).substr(0, 6), str(m["data"]), str(m["img"])]
			var lt := fnt.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 15)
			for px in range(mini(560, int(lt.x))):
				for py in range(18):
					var xx := cx + px
					var yy := cy - 22 + py
					if xx < sheet.get_width() and yy >= 0:
						sheet.set_pixel(xx, yy, Color(0.02, 0.02, 0.05))
			for px in range(mini(560, int(lt.x))):
				for py in range(16):
					var xx := cx + px
					var yy := cy - 22 + py
					if xx < sheet.get_width() and yy >= 0:
						sheet.set_pixel(xx, yy, Color(1, 0.9, 0.4))
		var err := sheet.save_png("res://reports/domain_mm_sheet_%d.png" % si)
		print("sheet %d err=%d (%d 张)" % [si, err, batch.size()])
	quit(0)
