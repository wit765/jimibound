extends RefCounted
## BattleScreenBackground（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _on_viewport_size_changed(screen: Variant) -> void:
	if not screen.is_inside_tree():
		return
	screen.DisplayFit.apply_stage(screen)
	screen._fit_full_bgs()
	screen.queue_redraw()




static func _register_full_bg(screen: Variant, c: Control) -> void:
	if not screen.full_bgs.has(c):
		screen.full_bgs.append(c)
	c.set_anchors_preset(Control.PRESET_TOP_LEFT)
	screen._fit_full_bg(c)




static func _fit_full_bgs(screen: Variant) -> void:
	for c in screen.full_bgs:
		if is_instance_valid(c):
			screen._fit_full_bg(c)




static func _fit_full_bg(screen: Variant, c: Control) -> void:
	var r: Variant = screen.DisplayFit.window_rect_local(screen)
	c.position = r.position
	c.size = r.size




static func _bg_color(screen: Variant, t: float) -> Color:
	var a = Color(0.042, 0.072, 0.124)
	var b = Color(0.080, 0.126, 0.200)
	var c = Color(0.046, 0.080, 0.134)
	if t < 0.55:
		return a.lerp(b, t / 0.55)
	return b.lerp(c, (t - 0.55) / 0.45)


## 主题描线色：只染装饰性金线，不动单位/阵营/按钮语义色。


static func _acc(screen: Variant, a: float) -> Color:
	var c: Variant = screen.AppState.theme_accent()
	c.a = a
	return c




static func _accdim(screen: Variant, a: float) -> Color:
	var c: Variant = screen.AppState.theme_accent_dim()
	c.a = a
	return c




static func _draw(screen: Variant) -> void:
	var vr: Variant = screen.DisplayFit.window_rect_local(screen)
	var themed: Texture2D = screen.AppState.theme_bg_texture()
	if themed != null:
		# 生图主题：整幅铺满窗口矩形（含非16:9 余量），叠一层深色把卡面/棋盘托起来。
		# 背景图本身已很低对比，再压暗是为了卡面永远比背景亮，不抢可读性。
		screen.draw_texture_rect(themed, vr, false)
		screen.draw_rect(vr, Color(0.02, 0.04, 0.07, screen.AppState.theme_scrim()))
		# 中心保留一点柔光，但压得很淡，不盖住山水/竹影纹理。
		var tglow: Texture2D = UISkin.tex("bg_glow")
		var tlc: Variant = Vector2(screen.DESIGN_W * 0.5, screen.DESIGN_H * 0.42)
		screen.draw_texture_rect(tglow, Rect2(tlc - Vector2(900.0, 900.0), Vector2(1800.0, 1800.0)),
			false, Color(0.40, 0.50, 0.62, 0.12))
	else:
		# ink 默认：原来的程序化渐变 + 单光源柔光，外观一字不改。
		var steps = 80
		for i in range(steps):
			var t = float(i) / float(steps - 1)
			screen.draw_rect(Rect2(vr.position.x, vr.position.y + vr.size.y * t,
				vr.size.x, vr.size.y / float(steps) + 1.0), screen._bg_color(t))
		# 中心柔光：全画面唯一光源，用径向渐变纹理而非 draw_circle。
		# draw_circle 画的是硬边纯色圆盘，600px 半径的圆周在屏幕上近乎一条直线，
		# 三层叠起来就是三道可见弧形硬边 —— 画面被切成互相错位的几块，这是之前"材质脏"的元凶之一。
		var glow: Texture2D = UISkin.tex("bg_glow")
		var lc: Variant = Vector2(screen.DESIGN_W * 0.5, screen.DESIGN_H * 0.42)
		screen.draw_texture_rect(glow, Rect2(lc - Vector2(1020.0, 1020.0), Vector2(2040.0, 2040.0)),
			false, Color(0.30, 0.42, 0.68, 0.42))
		screen.draw_texture_rect(glow, Rect2(lc - Vector2(640.0, 640.0), Vector2(1280.0, 1280.0)),
			false, Color(0.38, 0.50, 0.76, 0.26))
		# 左上偏冷、右下偏暖，只做极弱色温差，不参与主色
		screen.draw_texture_rect(glow, Rect2(Vector2(-520.0, -520.0), Vector2(1700.0, 1700.0)),
			false, Color(0.28, 0.42, 0.70, 0.20))
		screen.draw_texture_rect(glow, Rect2(Vector2(screen.DESIGN_W - 1180.0, screen.DESIGN_H - 1180.0),
			Vector2(1700.0, 1700.0)), false, Color(0.56, 0.46, 0.28, 0.14))

	var bw: Variant = screen.W * screen.CELL_W
	var bh: Variant = screen._board_h()

	# 棋盘底板：接入面板材质（原先是一整块纯色），保留深色让卡面与单位浮起来
	screen.draw_style_box(UISkin.sb_panel(0, Color(0.34, 0.40, 0.52, 0.42)),
		Rect2(screen.BOARD_X - 10, screen.BOARD_Y - 10, bw + 20, bh + 20))

	# 裂隙中列：整条竖向暗带 + 主题色虚线轴，明确断开两个战场。
	# 底色跟主题走（暖色主题下硬编码蓝色会露出突兀补丁）。
	var rift_col: Color = screen.AppState.theme_cfg().get("rift", Color(0.060, 0.105, 0.190))
	rift_col.a = 0.80
	screen.draw_rect(Rect2(screen.BOARD_X + screen.RIFT * screen.CELL_W, screen.BOARD_Y, screen.CELL_W, bh), rift_col)
	var rift_glow: Color = screen.AppState.theme_accent()
	rift_glow.a = 0.06
	screen.draw_rect(Rect2(screen.BOARD_X + screen.RIFT * screen.CELL_W, screen.BOARD_Y, screen.CELL_W, bh), rift_glow)
	var rx: Variant = screen.BOARD_X + screen.RIFT * screen.CELL_W + screen.CELL_W * 0.5
	var ry: Variant = screen.BOARD_Y + 14.0
	while ry < screen.BOARD_Y + bh - 14.0:
		screen.draw_line(Vector2(rx, ry), Vector2(rx, minf(ry + 10.0, screen.BOARD_Y + bh - 14.0)),
			screen._acc(0.36), 1.0)
		ry += 24.0
	# 裂隙中心的菱形徽记（纯装饰）
	var mid: Variant = Vector2(rx, screen._row_y(screen.BF_ROW) + screen.BF_H * 0.5)
	var rdm = 9.0
	screen.draw_colored_polygon(PackedVector2Array([
		mid + Vector2(0, -rdm), mid + Vector2(rdm, 0),
		mid + Vector2(0, rdm), mid + Vector2(-rdm, 0)]),
		screen._acc(0.45))

	# 三段位置区（官方位置模型 197 / 146.1）：敌方基地 · 战场带 · 我方基地。
	# 不再有「部署带 / 推进行」这些格子概念——单位只有「基地」或「某处战场」。
	var zones = [
		{"rows": [0, 2], "txt": "敌方基地", "col": Color(0.86, 0.40, 0.34, 0.10)},
		{"rows": [screen.BF_ROW, screen.BF_ROW], "txt": "战场", "col": Color(0.87, 0.71, 0.37, 0.07)},
		{"rows": [4, screen.H - 1], "txt": "我方基地", "col": Color(0.46, 0.74, 0.72, 0.10)},
	]
	for zn in zones:
		var rows_z: Array = zn["rows"]
		var r0 = int(rows_z[0])
		var r1 = int(rows_z[1])
		var y0: Variant = screen._row_y(r0)
		var hz: Variant = screen._row_y(r1) + screen._row_h(r1) - y0
		var zr: Variant = Rect2(screen.BOARD_X, y0, bw, hz)
		screen.draw_rect(zr, zn["col"] as Color)
		# 区域底板：大圆角，弱描边，强调「一整块位置」而非格子
		# 区域底板同样走材质（三段位置区的"一整块"感靠材质厚度表达，而不是靠描边）
		screen.draw_style_box(UISkin.sb_panel(0, Color(0.90, 0.93, 1.0, 0.44)),
			Rect2(zr.position + Vector2(4, 4), zr.size - Vector2(8, 8)))
		var bump: Variant = Color(0.72, 0.84, 0.98, 0.60) if r0 != screen.BF_ROW else screen._accdim(0.70)
		screen._draw_vtext(Vector2(screen.BOARD_X - 11.0, y0 + hz * 0.5), String(zn["txt"]), 10, bump)

	# 战场：底板 + 控制方描边 + 顶部 A/B 名条。
	# 男爵巢穴（纳什男爵）是添置到中缝格的真实第三战场，添置后同样画底板与名条。
	var draw_bfs: int = 3 if screen.sim != null and screen.sim.pit_active else 2
	for bf in range(draw_bfs):
		var r_bf: Variant = screen._bf_zone_rect(bf)
		var cx: float = r_bf.position.x
		var bw_bf: float = r_bf.size.x
		var rect = Rect2(r_bf.position + Vector2(3, 3), r_bf.size - Vector2(6, 6))
		var ctrl: int = screen.sim.control[bf] if screen.sim != null else -1
		var edge: Variant = Color(screen.C_GOLD.r, screen.C_GOLD.g, screen.C_GOLD.b, 0.52)
		var fill: Variant = Color(screen.C_GOLD.r, screen.C_GOLD.g, screen.C_GOLD.b, 0.10)
		if ctrl == 0:
			edge = Color(screen.C_JADE.r, screen.C_JADE.g, screen.C_JADE.b, 0.82)
			fill = Color(screen.C_JADE.r, screen.C_JADE.g, screen.C_JADE.b, 0.16)
		elif ctrl == 1:
			edge = Color(screen.C_VERMILION.r, screen.C_VERMILION.g, screen.C_VERMILION.b, 0.82)
			fill = Color(screen.C_VERMILION.r, screen.C_VERMILION.g, screen.C_VERMILION.b, 0.16)
		# 战场底板：统一深冷灰材质 + 控制方色只做 ~30% 偏移。
		# 整块染成控制方色会变成"两张彩色纸"，底色统一、归属色克制才显高级。
		var plate: StyleBox = UISkin.sb_plate(Color(
			0.42 + edge.r * 0.34, 0.48 + edge.g * 0.34, 0.58 + edge.b * 0.34, 0.13))
		screen.draw_style_box(plate, rect)
		# 战场中心的淡色圆环，填充大块留白又不抢卡面
		var cen: Variant = Vector2(cx + bw_bf * 0.5, screen._row_y(screen.BF_ROW) + screen.BF_H * 0.5)
		var rr: Variant = minf(bw_bf, screen.BF_H) * 0.31
		screen.draw_arc(cen, rr, 0.0, TAU, 64, Color(edge.r, edge.g, edge.b, 0.13), 2.0)
		screen.draw_arc(cen, rr * 0.72, 0.0, TAU, 64, Color(edge.r, edge.g, edge.b, 0.09), 1.0)
		if bf < 2:
			# 战场名竖排：默认贴在裂隙两侧空白处（不压卡面）；男爵巢穴添置后
			# 中缝已被第三战场占用，A/B 名条外移到各自战场的外侧边缘。
			var nm = "%s %s" % ["A" if bf == 0 else "B", screen.sim.bf_label(bf) if screen.sim != null else ""]
			var lx: float
			if screen.sim != null and screen.sim.pit_active:
				lx = (screen.BOARD_X + 9.0) if bf == 0 else (screen.BOARD_X + float(screen.W) * screen.CELL_W - 9.0)
			else:
				lx = (screen.BOARD_X + 3.0 * screen.CELL_W + 7.0) if bf == 0 else (screen.BOARD_X + 4.0 * screen.CELL_W - 9.0)
			screen._draw_vtext(Vector2(lx, screen._row_y(screen.BF_ROW) + screen.BF_H * 0.5), nm, 10,
				screen._accdim(0.75))
		else:
			# 巢穴只有 1 格宽：名条横排贴底板上沿（单位从 y=20 起排，见 _place_bf_row）
			var f: Font = ThemeDB.fallback_font
			var ht = "男爵巢穴"
			var hw = f.get_string_size(ht, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
			screen.draw_string(f, Vector2(cx + screen.CELL_W * 0.5 - hw * 0.5,
				screen._row_y(screen.BF_ROW) + 15.0), ht, HORIZONTAL_ALIGNMENT_LEFT, -1, 9,
				screen._accdim(0.85))

	# 位置制：不再画格子。基地与战场都是「一整块位置」，场内无坐标。
	# 仅保留区域分隔线（三段之间的分界），以及战场 A / B 之间的中缝。
	var sep_color = Color(0.72, 0.84, 0.97, 0.18)
	screen.draw_line(Vector2(screen.BOARD_X, screen._row_y(screen.BF_ROW)), Vector2(screen.BOARD_X + bw, screen._row_y(screen.BF_ROW)),
		sep_color, 1.0)
	screen.draw_line(Vector2(screen.BOARD_X, screen._row_y(screen.BF_ROW) + screen.BF_H), Vector2(screen.BOARD_X + bw, screen._row_y(screen.BF_ROW) + screen.BF_H),
		sep_color, 1.0)
	# 棋盘外框：细金线 + 四角短括号
	var frame = StyleBoxFlat.new()
	frame.bg_color = Color(0, 0, 0, 0)
	frame.border_color = Color(0.92, 0.78, 0.40, 0.48)
	frame.set_border_width_all(1)
	frame.set_corner_radius_all(16)
	screen.draw_style_box(frame, Rect2(screen.BOARD_X - 1, screen.BOARD_Y - 1, bw + 2, bh + 2))
	var cb = 20.0
	var cc = Color(0.92, 0.78, 0.40, 0.68)
	for corner in [
		[Vector2(screen.BOARD_X - 4, screen.BOARD_Y - 4), Vector2(1, 1)],
		[Vector2(screen.BOARD_X + bw + 4, screen.BOARD_Y - 4), Vector2(-1, 1)],
		[Vector2(screen.BOARD_X - 4, screen.BOARD_Y + bh + 4), Vector2(1, -1)],
		[Vector2(screen.BOARD_X + bw + 4, screen.BOARD_Y + bh + 4), Vector2(-1, -1)],
	]:
		var p0: Vector2 = corner[0]
		var dir: Vector2 = corner[1]
		screen.draw_line(p0, p0 + Vector2(cb * dir.x, 0), cc, 2.0)
		screen.draw_line(p0, p0 + Vector2(0, cb * dir.y), cc, 2.0)

	# 左右两条阶梯积分轨：我方 0 在底（左下身份区旁），敌方 180° 翻转、0 在顶
	# （右上符文堆正下方）—— 对角镜像，参考 LoR 的双人排版。
	screen._draw_score_rail(screen.RAIL_LEFT_X, screen.rail_s0, screen.C_P0, screen.rail_p0)
	screen._draw_score_rail(screen.RAIL_X, screen.rail_s1, screen.C_P1, screen.rail_p1, true)


## 竖排文字：逐字自上而下堆叠（中文竖排习惯），整体以 pos 为中心。


static func _draw_vtext(screen: Variant, pos: Vector2, txt: String, size: int, col: Color) -> void:
	var f: Font = ThemeDB.fallback_font
	var step = float(size) * 1.06
	var n = txt.length()
	var y0 = pos.y - step * (float(n) - 1.0) * 0.5
	for i in range(n):
		var ch = txt.substr(i, 1)
		var w = f.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		screen.draw_string(f, Vector2(pos.x - w * 0.5, y0 + step * float(i) + float(size) * 0.82),
			ch, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


# ---------- 通用构件 ----------

