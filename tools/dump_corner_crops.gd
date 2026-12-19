extends SceneTree
## 校准：裁各类型卡的右下角领域徽记区域，拼成对照图。
## godot --headless --path . --script res://tools/dump_corner_crops.gd

const SAMPLES := [
	["rad-106-167", "chaos单"],      # 好东西
	["rad-156-167", "body+order专属"],  # 德邦军旗
	["ogn-045-298", "Defy单"],        # 蔑视? calm
	["rad-135-167", "order单"],       # 不朽铭记
	["rad-064-167", "mind单"],        # 严审透镜
	["rad-001-167", "chaos单"],       # 业余爆破狂
	["sfd-246-221", "legend双"],      # 刀锋舞者
	["rad-101-167", "mind单"],        # 无法拒绝的提议
	["rad-108-167", "fury单"],        # 伏击陷阱
	["ogn-271-298", "colorless"],     # Recruit (DE)
	["rad-104-167", "uncommon无域"],  # 无情潜伏者
	["ven-191-star-166", "star坏图"], # star 异画
]

func _init() -> void:
	var crops := []
	var cw := 260
	var ch := 150
	for s in SAMPLES:
		var path := "res://assets/cards/images/%s.png" % String(s[0])
		if not FileAccess.file_exists(path):
			print("missing ", s[0])
			continue
		var img := Image.new()
		if img.load(path) != OK:
			print("loadfail ", s[0])
			continue
		var w := img.get_width()
		var h := img.get_height()
		# 右下角区域：x 0.84..1.0, y 0.90..1.0
		var crop := img.get_region(Rect2i(int(w * 0.84), int(h * 0.90),
			w - int(w * 0.84), h - int(h * 0.90)))
		crop.resize(cw, ch, Image.INTERPOLATE_NEAREST)
		crops.append({"name": String(s[1]), "id": String(s[0]), "img": crop})
	# 拼接：2 列
	var rows := int(ceil(crops.size() / 2.0))
	var sheet := Image.create(cw * 2 + 30, (ch + 26) * rows + 10, false, Image.FORMAT_RGBA8)
	sheet.fill(Color(0.05, 0.05, 0.08))
	var f := ThemeDB.fallback_font
	for i in range(crops.size()):
		var cx := (i % 2) * (cw + 30) + 10
		var cy := (i / 2) * (ch + 26) + 18
		sheet.blit_rect(crops[i]["img"], Rect2i(0, 0, cw, ch), Vector2i(cx, cy))
		var l := f.get_string_size(String(crops[i]["id"]) + " " + String(crops[i]["name"]),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 14)
		for px in range(l.x):
			for py in range(14):
				var xx := cx + px
				var yy := cy - 16 + py
				if xx < sheet.get_width() and yy >= 0:
					sheet.set_pixel(xx, yy, Color(1, 1, 1))
	var err := sheet.save_png("res://reports/domain_corner_sheet.png")
	print("sheet err=", err, " -> reports/domain_corner_sheet.png")
	quit(0)
