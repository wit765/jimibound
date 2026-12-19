extends RefCounted
## BattleScreenRails（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _cardback_panel(screen: Variant, w: float, h: float, tex: Texture2D) -> Panel:
	var p = Panel.new()
	p.custom_minimum_size = Vector2(w, h)
	p.size = Vector2(w, h)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", screen._sb(
		Color(0.02, 0.04, 0.08, 1.0), Color(0.62, 0.72, 0.86, 0.55), 1, 3))
	var t = TextureRect.new()
	t.texture = tex
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.set_anchors_preset(Control.PRESET_FULL_RECT)
	t.offset_left = 1.0
	t.offset_top = 1.0
	t.offset_right = -1.0
	t.offset_bottom = -1.0
	p.add_child(t)
	return p


## 轨道本体由 _draw 逐帧绘制（见 _draw_score_rail），这里只立经验读数。
## 我方轨 0 在底 → 经验贴轨底；敌方轨 180° 翻转、0 在顶 → 经验贴 0 分上方，
## 避免落在 8 分端被误读成对手比分或我方信息。
## 「你的积分 / 对手积分」文字已去掉（维护者 2026-11-25：经验附近不要这两行字）。


static func _build_one_rail(screen: Variant, x: float, is_left: bool) -> void:
	var ry: Variant = screen._rail_y()
	var rh: Variant = screen._rail_h()
	var xp_y = ry + rh + 22.0
	if not is_left:
		# 敌方轨 180° 翻转，0 分在顶端、8 分沉到底部。对手的经验必须贴在
		# 0 分上方，否则会落在 8 分端，玩家容易把「经验 0」读成对手比分或我方信息
		# （维护者 2026-11-25 反馈）。
		var zero_top: Variant = ry + screen.RAIL_PAD - screen._rail_r()
		xp_y = zero_top - 30.0
	# 经验计数器：与积分轨同列。经验是个人资源（[狩猎]/[等级] 都读它），
	# 和比分一样属于「一眼要能读到」的全局信息，不能只藏在战报文字里。
	# 双方各一枚，用各自阵营色描边区分归属。
	var side_col: Color = screen.C_P0 if is_left else screen.C_P1
	var xp: Variant = screen._label("经验 0", 12, screen.C_GOLD_HI)
	xp.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	xp.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	xp.tooltip_text = "经验：用于[狩猎]/[等级]等效果"
	xp.add_theme_stylebox_override("normal",
		screen._badge(Color(0.10, 0.14, 0.22, 0.86), 11, 3,
			Color(side_col.r, side_col.g, side_col.b, 0.45)))
	screen._place(xp, x + (screen.RAIL_W - 78.0) * 0.5, xp_y, 78.0, 24.0)
	if is_left:
		screen.xp_mine = xp
	else:
		screen.xp_foe = xp




static func _build_points_rail(screen: Variant) -> void:
	screen._build_one_rail(screen.RAIL_LEFT_X, true)
	screen._build_one_rail(screen.RAIL_X, false)


## 牌堆堆叠：卡牌牌堆用蓝色卡套，符文牌堆用白色卡套（战场牌堆暂无对应区）。
## 排法按参考客户端（维护者 2026-11-15 拍板）：抽牌堆对齐传奇列、弃牌堆对齐
## 英雄列，位于传奇/英雄正下方 —— 上下两排四张标准卡成一列组。


static func _build_piles(screen: Variant) -> void:
	var y: Variant = screen.PILE_Y
	screen.pile_deck_img = TextureRect.new()
	screen.pile_deck_img.texture = screen.TEX_CARDBACK_DECK
	screen.pile_deck_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	screen.pile_deck_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	screen.pile_deck_img.mouse_filter = Control.MOUSE_FILTER_STOP
	screen.pile_deck_img.tooltip_text = "抽牌堆：剩余张数见右上角标"
	screen._place(screen.pile_deck_img, screen.PILE_X, y, screen.PILE_W, screen.PILE_H)
	# 剩余张数做成卡背右上角的金色角标（与参考客户端一致），不再放在卡下当说明文字
	screen.pile_deck_cnt = screen._label("", 10, screen.C_TEXT)
	screen._place(screen.pile_deck_cnt, screen.PILE_X + screen.PILE_W - 20.0, y - 8.0, 26.0, 16.0)
	screen._pile_badge(screen.pile_deck_cnt)

	# 符文堆：白色符文牌库。与右下牌库同用标准小卡（84×116），
	# 卡背在身份文字下方、数字角标在右上角。
	var rp_w: Variant = screen.CARD_SMALL_W
	var rp_h: Variant = screen.CARD_SMALL_H
	var rp_x: Variant = screen.LEFT_X + 6.0
	var rp_y: Variant = screen.PILE_Y
	screen.rune_pile_size = Vector2(rp_w, rp_h)
	screen.rune_pile_pos = Vector2(rp_x, rp_y)
	# 堆叠：衬底层先建（由深到近），顶卡后建压在最上面，形成「一摞卡」的厚度感。
	screen.rune_pile_root = Control.new()
	screen.rune_pile_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen._place(screen.rune_pile_root, rp_x, rp_y, rp_w, rp_h)
	screen.rune_pile_root.z_index = 7
	screen.rune_pile_root.pivot_offset = Vector2(rp_w, rp_h) * 0.5
	# 堆底投影：白色卡背在深色面板上太亮，垫一层暗影才有「压在桌上」的重量感
	var shadow = Panel.new()
	shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh_sb = StyleBoxFlat.new()
	sh_sb.bg_color = Color(0.02, 0.04, 0.07, 0.42)
	sh_sb.set_corner_radius_all(7)
	shadow.add_theme_stylebox_override("panel", sh_sb)
	shadow.position = Vector2(4.0, 6.0)
	shadow.size = Vector2(rp_w, rp_h)
	screen.rune_pile_root.add_child(shadow)
	screen.rune_pile_layers = []
	for d in range(2, -1, -1):
		var layer = TextureRect.new()
		layer.texture = screen.TEX_CARDBACK_RUNE
		layer.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		layer.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# 每层错开 3/4 像素：衬底卡背只露出右下两条窄边，读起来才像「一摞卡」
		layer.position = Vector2(3.0, 4.0) * float(d + 1)
		layer.size = Vector2(rp_w, rp_h)
		# 越深越暗（被上层压住的卡背只露出边缘，靠明度差读厚度）
		layer.modulate = Color(0.72, 0.78, 0.92, 0.95 - 0.16 * float(d))
		layer.visible = false
		screen.rune_pile_root.add_child(layer)
		screen.rune_pile_layers.insert(0, layer)  # 结果数组按「近 → 深」排
	screen.pile_rune_img = TextureRect.new()
	screen.pile_rune_img.texture = screen.TEX_CARDBACK_RUNE
	screen.pile_rune_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	screen.pile_rune_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	screen.pile_rune_img.tooltip_text = "符文堆：每回合从堆顶召出 1 张符文到符文区"
	screen.pile_rune_img.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.pile_rune_img.position = Vector2.ZERO
	screen.pile_rune_img.size = Vector2(rp_w, rp_h)
	screen.rune_pile_root.add_child(screen.pile_rune_img)
	screen.pile_rune_cnt = screen._label("", 11, screen.C_TEXT)
	screen._place(screen.pile_rune_cnt, rp_x + rp_w - 24.0, rp_y - 6.0, 26.0, 16.0)
	screen._pile_badge(screen.pile_rune_cnt)
	# 不再在卡背上写「符文堆」：白底上的深色小字被卡背纹路吃掉，
	# 数量由右上角标承担，说明放在 tooltip 里。

	# 弃牌堆：与抽牌堆同一排、对齐英雄列（传奇-英雄间隙 8px 同款）
	var tx: Variant = screen.PILE_X + screen.PILE_W + 8.0
	# 空位虚框先建（在图下面）：有牌时整块隐藏，没牌时顶上去
	screen.pile_trash_frame = screen._dashed_frame(screen.PILE_W, screen.PILE_H, Color(0.62, 0.72, 0.88, 0.42), 1.5)
	screen._place(screen.pile_trash_frame, tx, y, screen.PILE_W, screen.PILE_H)
	screen.pile_trash_frame.visible = false
	screen.pile_trash_img = TextureRect.new()
	screen.pile_trash_img.texture = screen.TEX_CARDBACK_BF
	screen.pile_trash_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	# 弃牌堆直接显示堆顶那张的正面：留白边比裁掉卡名更有信息量
	screen.pile_trash_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	screen._place(screen.pile_trash_img, tx, y, screen.PILE_W, screen.PILE_H)
	screen.pile_trash_img.mouse_filter = Control.MOUSE_FILTER_STOP
	screen.pile_trash_img.tooltip_text = "查看我方弃牌堆"
	screen.pile_trash_img.gui_input.connect(screen._on_trash_pile_input)
	screen.pile_trash_frame.mouse_filter = Control.MOUSE_FILTER_STOP
	screen.pile_trash_frame.gui_input.connect(screen._on_trash_pile_input)
	screen.pile_trash_cnt = screen._label("", 10, screen.C_TEXT)
	screen._place(screen.pile_trash_cnt, tx + screen.PILE_W - 20.0, y - 8.0, 26.0, 16.0)
	screen._pile_badge(screen.pile_trash_cnt)

	# 敌方牌堆（顶栏左上）：与我方右下同构的竖排组——牌库列对齐传奇(x10)、
	# 弃牌堆列对齐英雄(x102)，摆在传奇/英雄名字行(120..134)正下方 y146。
	# 2026-11-16：整组左移 124→24（我方计分轨已下移到 y400，左上角让空）。
	var fp_y = 146.0
	var fdeck_x = 10.0
	var ftrash_x = 102.0
	screen.foe_pile_deck_img = TextureRect.new()
	screen.foe_pile_deck_img.texture = screen.TEX_CARDBACK_DECK
	screen.foe_pile_deck_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	screen.foe_pile_deck_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	screen.foe_pile_deck_img.mouse_filter = Control.MOUSE_FILTER_STOP
	screen.foe_pile_deck_img.tooltip_text = "对手牌库剩余张数"
	screen._place(screen.foe_pile_deck_img, fdeck_x, fp_y, screen.CARD_SMALL_W, screen.CARD_SMALL_H)
	screen.foe_pile_deck_cnt = screen._label("", 10, screen.C_TEXT)
	screen._place(screen.foe_pile_deck_cnt, fdeck_x + screen.CARD_SMALL_W - 20.0, fp_y - 6.0, 26.0, 16.0)
	screen._pile_badge(screen.foe_pile_deck_cnt)
	# 空位虚框先建（垫在卡背下面）：0 张时露出，与我方弃牌堆同规则
	screen.foe_pile_trash_frame = screen._dashed_frame(screen.CARD_SMALL_W, screen.CARD_SMALL_H,
		Color(0.62, 0.72, 0.88, 0.38), 1.2)
	screen._place(screen.foe_pile_trash_frame, ftrash_x, fp_y, screen.CARD_SMALL_W, screen.CARD_SMALL_H)
	screen.foe_pile_trash_frame.visible = false
	# 弃牌堆是公开信息（官方规则）：对手的也能点开看，空虚框也给可点击反馈
	screen.foe_pile_trash_frame.mouse_filter = Control.MOUSE_FILTER_STOP
	screen.foe_pile_trash_frame.gui_input.connect(screen._on_foe_trash_pile_input)
	screen.foe_pile_trash_img = TextureRect.new()
	screen.foe_pile_trash_img.texture = screen.TEX_CARDBACK_BF
	screen.foe_pile_trash_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	screen.foe_pile_trash_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	screen.foe_pile_trash_img.mouse_filter = Control.MOUSE_FILTER_STOP
	screen.foe_pile_trash_img.gui_input.connect(screen._on_foe_trash_pile_input)
	screen.foe_pile_trash_img.tooltip_text = "对手弃牌堆张数"
	screen._place(screen.foe_pile_trash_img, ftrash_x, fp_y, screen.CARD_SMALL_W, screen.CARD_SMALL_H)
	screen.foe_pile_trash_cnt = screen._label("", 10, screen.C_TEXT)
	screen._place(screen.foe_pile_trash_cnt, ftrash_x + screen.CARD_SMALL_W - 20.0, fp_y - 6.0, 26.0, 16.0)
	screen._pile_badge(screen.foe_pile_trash_cnt)


## 牌堆剩余张数的角标样式：金色圆角底 + 深色数字，压在卡背右上角。


static func _pile_badge(screen: Variant, l: Label) -> void:
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.z_index = 8
	l.add_theme_stylebox_override("normal",
		screen._badge(screen.C_GOLD, 8, 3))
	l.add_theme_color_override("font_color", Color(0.05, 0.08, 0.14))
	screen._add_gloss(l, 1.5, 0.40)


## 空位虚框：StyleBoxFlat 画不了虚线，这里用一圈短线段拼出来。
## 弃牌堆没牌时用它顶替卡背——一眼看出「这一格是空的」，而不是一张假卡。


static func _dashed_frame(screen: Variant, w: float, h: float, col: Color, thick: float = 1.5,
		dash: float = 7.0, gap: float = 5.0) -> Control:
	var root = Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.size = Vector2(w, h)
	# 极淡底色：纯虚框贴在深色底上会读成「画面破了个洞」，垫一层才有卡槽感
	var bg = ColorRect.new()
	bg.color = Color(0.10, 0.14, 0.22, 0.26)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.position = Vector2(thick, thick)
	bg.size = Vector2(w - thick * 2.0, h - thick * 2.0)
	root.add_child(bg)
	var step = dash + gap
	var cx = 0.0
	while cx < w - 1.0:
		var sw = minf(dash, w - cx)
		for yy in [0.0, h - thick]:
			var seg_top = ColorRect.new()
			seg_top.color = col
			seg_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
			seg_top.position = Vector2(cx, float(yy))
			seg_top.size = Vector2(sw, thick)
			root.add_child(seg_top)
		cx += step
	var cy = 0.0
	while cy < h - 1.0:
		var sh = minf(dash, h - cy)
		for xx in [0.0, w - thick]:
			var seg_side = ColorRect.new()
			seg_side.color = col
			seg_side.mouse_filter = Control.MOUSE_FILTER_IGNORE
			seg_side.position = Vector2(float(xx), cy)
			seg_side.size = Vector2(thick, sh)
			root.add_child(seg_side)
		cy += step
	return root


## 符文堆厚度：剩余每 4 张加一层衬底（最多 3 层）。抽空后只留半透明底，
## 让玩家一眼看出「符文库已抽空」而不是以为堆还在。


static func _sync_rune_pile_depth(screen: Variant, n: int) -> void:
	if screen.rune_pile_root == null:
		return
	var want: int = clampi(int(ceil(float(n) / 4.0)), 0, screen.rune_pile_layers.size())
	for i in range(screen.rune_pile_layers.size()):
		var lay: Variant = screen.rune_pile_layers[i] as TextureRect
		if lay != null:
			lay.visible = i < want
	if screen.pile_rune_img != null:
		screen.pile_rune_img.modulate = Color(1, 1, 1, 1.0) if n > 0 \
			else Color(1, 1, 1, 0.28)


## 弃牌堆显示：没牌 → 虚框；有牌 → 堆顶那张正面朝上（不打散、不叠厚度）。


static func _sync_trash_pile(screen: Variant) -> void:
	if screen.pile_trash_img == null or screen.sim == null:
		return
	# 对手弃牌堆必须先同步：它不能被「我方弃牌堆为空」的提前 return 跳过，
	# 否则对手一弃牌，左上方露出的还是默认黑色卡背（普通信息，规则 107.2.c）。
	screen._sync_foe_trash_pile()
	# 下方弃牌堆 = 当前视角方的（纯自对弈换坐次时跟着切）。
	var trash: Array = screen.sim.ps[screen._view_side()]["trash"] as Array
	var n: int = trash.size()
	var has: bool = n > 0
	if screen.pile_trash_frame != null:
		screen.pile_trash_frame.visible = not has
	screen.pile_trash_img.visible = has
	if screen.pile_trash_cnt != null:
		screen.pile_trash_cnt.visible = has
		screen.pile_trash_cnt.text = str(n)
	if not has:
		return
	var top = String(trash[n - 1])
	var tex: Variant = screen._tex(top)
	# 缺图时退回卡背，绝不能留着上一张的旧贴图（会显示成一张不相干的牌）
	screen.pile_trash_img.texture = tex if tex != null else screen.TEX_CARDBACK_BF
	screen.pile_trash_img.tooltip_text = "弃牌堆顶：%s（共 %d 张）\n点击查看全部" % [
		String(screen.sim.card_name(top)), n]


## 对手弃牌堆：与我的同口径——公开信息，顶牌正面朝上，可点击查看全部。
## 独立成函数，避免被「我方弃牌堆为空」提前 return 掉。


static func _sync_foe_trash_pile(screen: Variant) -> void:
	if screen.foe_pile_trash_img == null or screen.sim == null:
		return
	# 上方弃牌堆 = 对手（视角方的对面）。
	var ft: Array = screen.sim.ps[1 - screen._view_side()]["trash"] as Array
	var fn: int = ft.size()
	var fhas = fn > 0
	if screen.foe_pile_trash_frame != null:
		screen.foe_pile_trash_frame.visible = not fhas
	screen.foe_pile_trash_img.visible = fhas
	if screen.foe_pile_trash_cnt != null:
		screen.foe_pile_trash_cnt.visible = fhas
		screen.foe_pile_trash_cnt.text = str(fn)
	if fhas:
		var ftop = String(ft[fn - 1])
		var ftex: Variant = screen._tex(ftop)
		screen.foe_pile_trash_img.texture = ftex if ftex != null else screen.TEX_CARDBACK_BF
		screen.foe_pile_trash_img.tooltip_text = "对手弃牌堆顶：%s（共 %d 张）\n点击查看全部" % [
			String(screen.sim.card_name(ftop)), fn]
	else:
		screen.foe_pile_trash_img.tooltip_text = "对手弃牌堆（空）\n点击查看"


## 对手符文堆厚度：与我的符文堆同口径，抽空后只留半透明底。


static func _sync_foe_rune_pile_depth(screen: Variant, n: int) -> void:
	if screen.foe_rune_pile_root == null:
		return
	var want: int = clampi(int(ceil(float(n) / 6.0)), 0, screen.foe_rune_pile_layers.size())
	for i in range(screen.foe_rune_pile_layers.size()):
		var lay: Variant = screen.foe_rune_pile_layers[i] as TextureRect
		if lay != null:
			lay.visible = i < want
	if screen.foe_rune_pile_img != null:
		screen.foe_rune_pile_img.modulate = Color(0.92, 0.95, 1.0, 0.95) if n > 0 \
			else Color(0.92, 0.95, 1.0, 0.30)


## 符文堆顶卡中心（转到各自符文栏的局部坐标，与动画层同坐标系）。


static func _rune_pile_center(screen: Variant, foe: bool = false) -> Vector2:
	if foe:
		if screen.foe_rune_pile_root == null:
			return screen.foe_rune_zone.size * 0.5
		return screen.foe_rune_pile_root.position + screen.foe_rune_pile_size * 0.5
	return screen.rune_pile_pos - Vector2(screen.RUNE_ZONE_X, screen.RUNE_ZONE_Y) + screen.rune_pile_size * 0.5


## 底部条分区：棋盘下沿一条横线 + 三条竖线，把「符文区 / 手牌 / 牌堆 / 指令」切开。
## 全部只画在 y≥868，避免细线穿过棋盘基地看起来像格线。
## 底部原来横竖各切一刀（一条 1px 金线横穿 + 三条竖线），把画面切成网格。
## 现在符文栏搬进棋盘、手牌/指令各自有面板承托，这些线只是多余的噪声，整组撤掉。


static func _build_zone_dividers(screen: Variant) -> void:
	pass


## 右侧信息栏（参考图右上整高栏）：回合/阶段 + 战报滚动。
## 下方 694..1074 仍由原指令栏/英雄槽占用。


static func _build_sidebar(screen: Variant) -> void:
	# 右栏整列战报：2026-11-24 删掉右上「敌方比分」后，顶栏右段只剩符文堆
	# （左于本栏、y8..124），本栏正上方 x1620..1908、y82..200 只有背景木架，
	# 是一节纯空白。战报上沿从 y200 提到 y88（顶栏底 82 留 6px），高 416→528，
	# 下缘仍是 616（与指令区 628 留 12px 空档）；右缘仍是 RIGHT_W 288，不撑宽棋盘。
	# 同指令区：去框，只留底色（panel_e1 自带描边被反馈为"无意义的框"）。
	var p: Variant = screen._flat_panel(screen.RIGHT_X, 88.0, screen.RIGHT_W, 528.0)
	var m = MarginContainer.new()
	m.add_theme_constant_override("margin_left", 14)
	m.add_theme_constant_override("margin_right", 14)
	m.add_theme_constant_override("margin_top", 12)
	m.add_theme_constant_override("margin_bottom", 12)
	p.add_child(m)
	var v = VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.add_child(v)
	v.add_child(screen._label("战报 · 行动记录", 13, screen.C_GOLD))
	# 2026-11-24：战报栏回归「行动记录」本职，只留一行回合 + 一行阶段。
	# 旧版把法力/牌库/符文/战场/比分全塞在标题下，六七行状态读数把真正的
	# 行动日志压成一条缝——截图里看到的正是这一堆数字，看不到"谁打出了什么"。
	# 这些读数各有原生位置：法力/符文看符文槽、牌库/手牌看牌堆角标、
	# 战场看棋盘格、比分看两侧积分轨。节点仍创建（_render_hud 会写 text），
	# 只是不入树，与 score_big 同口径。
	var head = VBoxContainer.new()
	head.add_theme_constant_override("separation", 2)
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(head)
	if screen.turn_label != null:
		screen.turn_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		screen.turn_label.custom_minimum_size = Vector2(0, screen.turn_label.custom_minimum_size.y)
		head.add_child(screen.turn_label)
	screen.sidebar_turn = screen._label("", screen.DisplayFit.ui_font(11), screen.C_MUTED)
	v.add_child(screen.sidebar_turn)
	var line = ColorRect.new()
	line.color = screen._accdim(0.16)
	line.custom_minimum_size = Vector2(0, 1)
	v.add_child(line)
	screen.sidebar_log = RichTextLabel.new()
	# 战报要"读得下去"：10px 纯色 ＋ 每条都带 [T1] 前缀，一屏 20 多个相同标签，
	# 读起来像表格不像记录。改为 12px + 回合分组标题 + 按事件类型分色。
	screen.sidebar_log.bbcode_enabled = true
	screen.sidebar_log.scroll_following = true
	screen.sidebar_log.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	screen.sidebar_log.fit_content = false
	screen.sidebar_log.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	screen.sidebar_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	screen.sidebar_log.add_theme_font_size_override("normal_font_size", screen.DisplayFit.ui_font(13))
	screen.sidebar_log.add_theme_constant_override("line_separation", 7)
	screen.sidebar_log.add_theme_color_override("default_color", screen.C_MUTED)
	screen.sidebar_log.mouse_filter = Control.MOUSE_FILTER_PASS
	v.add_child(screen.sidebar_log)
	# 滚动条默认是系统灰条，贴在面板右缘像一块贴纸。压到 4px 半透明，只在需要时提示可滚。
	var vs: VScrollBar = screen.sidebar_log.get_v_scroll_bar()
	vs.custom_minimum_size = Vector2(4, 0)
	var sb_track = StyleBoxFlat.new()
	sb_track.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	vs.add_theme_stylebox_override("scroll", sb_track)
	var sb_grab = StyleBoxFlat.new()
	sb_grab.bg_color = Color(0.62, 0.74, 0.92, 0.22)
	sb_grab.set_corner_radius_all(2)
	vs.add_theme_stylebox_override("grabber", sb_grab)
	var sb_hi = StyleBoxFlat.new()
	sb_hi.bg_color = Color(0.72, 0.84, 1.0, 0.38)
	sb_hi.set_corner_radius_all(2)
	vs.add_theme_stylebox_override("grabber_highlight", sb_hi)
	# 黑市 / 情境操作按钮挂在战报底部：指令区竖排「结束回合→传奇英雄→牌堆」
	# 后不再有富余高度，这些按情境出现的按钮放这里，出现时只压缩战报滚动区
	if screen.market_btn != null:
		v.add_child(screen.market_btn)
	if screen.quick_box != null:
		v.add_child(screen.quick_box)


## 战报下方的聊天占位已移除（对局不提供聊天）：右栏改为整列战报，
## 空间全部留给战报滚动，避免右下角留一块不可用面板。




static func _render_sidebar(screen: Variant) -> void:
	if screen.sidebar_log == null:
		return
	var phase_name = "行动阶段"
	match String(screen.sim.phase):
		"COMBAT": phase_name = "战斗"
		"END": phase_name = "结束阶段"
	# 按回合分组：回合标记单独一行，条目不再重复 "T3" 前缀（旧版一屏 20+ 个相同标签）。
	# doc 类记录（卡池规模、构筑规则等）只在「战报回溯」里出现，不占侧栏。
	var lines: Array = screen.sim.lines
	var start: int = maxi(0, lines.size() - 60)
	var parts: PackedStringArray = []
	var last_turn = ""
	for i in range(start, lines.size()):
		var l: Dictionary = lines[i]
		var kind = String(l.get("c", ""))
		if kind == "doc":
			continue
		var msg = String(l.get("m", ""))
		if msg.strip_edges() == "":
			continue
		# 以两个空格开头的是「子步骤」：强化分支、符能回收原因、触发结算等实现细节。
		# 主行动（打出/移动/战斗/得分）都不缩进。侧栏只留主线，细节去「战报回溯」看，
		# 否则一屏 30 行里有一半是括号与分段说明，读起来就是"一堆系统日志"。
		if msg.begins_with("  "):
			continue
		var t = String(l.get("t", ""))
		if t != last_turn:
			last_turn = t
			if parts.size() > 0:
				parts.append("")
			parts.append("[color=#%s][font_size=%d]第 %s 回合[/font_size][/color]" % [
				screen.C_GOLD.to_html(false), screen.DisplayFit.ui_font(11), t.trim_prefix("T")])
		parts.append("[color=#%s]%s[/color]" % [screen._log_color(kind), msg])
	screen.sidebar_log.text = "\n".join(parts)
	if screen.sidebar_turn != null:
		# 回合数/归属已由上方的 turn_label 报过，这里只报阶段
		screen.sidebar_turn.text = "阶段：%s" % phase_name


## 战报分色：主色留给常规行动，绿=收益、红=损失、金=关键节点、灰=系统提示。
## 全部压在低饱和区间，避免一屏五颜六色（卡面才是画面里唯一的彩色主角）。


static func _log_color(screen: Variant, kind: String) -> String:
	match kind:
		"good": return "8ED3A6"
		"bad": return "E2837E"
		"gold": return "E3C179"
		"sys": return "7E93AC"
		_: return "AABCCF"




static func _render_points_rail(screen: Variant, s0: int, s1: int) -> void:
	var a: Variant = clampi(s0, 0, screen.RAIL_GOAL)
	var b: Variant = clampi(s1, 0, screen.RAIL_GOAL)
	# 只在「分数往上涨」时打脉冲：回退/重开不该有奖励感
	if a > screen.rail_s0:
		screen._rail_flash(0)
	if b > screen.rail_s1:
		screen._rail_flash(1)
	screen.rail_s0 = a
	screen.rail_s1 = b
	screen.queue_redraw()


## 得分脉冲：新点亮的节点，光环外扩一圈再落回去。
## 这是「加分」和「数字变了」的区别 —— 屏幕边上动一下，玩家不用去读数字。
## 注意：动画只改一个 float，_draw 每帧读它，不在 _draw 里起 Tween。


static func _rail_flash(screen: Variant, side: int) -> void:
	if not screen.is_inside_tree():
		return
	# 设置「战斗特效」关闭：节点直接点亮，不做光环外扩。
	if not screen.AppState.fx_battle_on():
		return
	var old: Tween = screen._rail_tw0 if side == 0 else screen._rail_tw1
	if old != null and old.is_valid():
		old.kill()
	var cb = Callable(screen, "_set_rail_p0") if side == 0 else Callable(screen, "_set_rail_p1")
	cb.call(1.0)      # 起步就在最亮处：加分瞬间必须立刻看见，不能从 0 渐入
	var tw = screen.create_tween()
	tw.tween_method(cb, 1.0, 0.0, 0.72).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	if side == 0:
		screen._rail_tw0 = tw
	else:
		screen._rail_tw1 = tw




static func _set_rail_p0(screen: Variant, v: float) -> void:
	screen.rail_p0 = v
	screen.queue_redraw()




static func _set_rail_p1(screen: Variant, v: float) -> void:
	screen.rail_p1 = v
	screen.queue_redraw()


## 步长解算：normal = 普通段的纵向步长，final = 7→8 那一段的纵向步长。
##
## 为什么末段要单独算：8 分节点居中收顶，它的水平位移只有半个摆幅（amp，不是 2*amp）。
## 若纵向仍按普通步长走，7→8 的斜线会比其它段短一截 —— 看起来像 7 和 8 之间"漏了一格"，
## 整条阶梯的节奏就断了。解 7s + sqrt(s² + 3amp²) = 总高，让每段斜线**长度完全一致**。


static func _rail_metrics(screen: Variant) -> Vector2:
	var T: Variant = screen._rail_h() - screen.RAIL_PAD * 2.0
	var disc: Variant = 4.0 * T * T + 576.0 * screen.RAIL_AMP * screen.RAIL_AMP
	var s = (14.0 * T - sqrt(disc)) / 96.0
	return Vector2(s, sqrt(s * s + 3.0 * screen.RAIL_AMP * screen.RAIL_AMP))


## 节点圆心：偶数分靠左、奇数分靠右、8 分（终点）居中收顶。
## flip=true 时整条轨做 180° 点对称翻转（敌方轨用）：0 分到了顶部、8 分沉到底部，
## 与我方轨构成对角镜像 —— 敌方计分器（当前分节点）贴着右上符文堆的正下方。


static func _rail_pt(screen: Variant, x: float, i: int, flip: bool = false) -> Vector2:
	var m: Variant = screen._rail_metrics()
	var cxs: Variant = x + screen.RAIL_W * 0.5
	var ry: Variant = screen._rail_y()
	var y0: Variant = ry + screen._rail_h() - screen.RAIL_PAD
	var idx: Variant = clampi(i, 0, screen.RAIL_GOAL)
	var yy: Variant = y0 - m.x * float(mini(idx, screen.RAIL_GOAL - 1))
	if idx == screen.RAIL_GOAL:
		yy = y0 - m.x * float(screen.RAIL_GOAL - 1) - m.y
	var side = 0.0
	if idx < screen.RAIL_GOAL:
		side = -1.0 if idx % 2 == 0 else 1.0
	if flip:
		side = -side
	var p: Variant = Vector2(cxs + screen.RAIL_AMP * side, yy)
	if flip:
		p.y = 2.0 * ry + screen._rail_h() - p.y
	return p


## 阶梯式积分轨：9 个交错节点串成一条上行路径（0 分在底、8 分在顶）。
## 三层信息按顺序读：
##   1. 已走过的段落是实线流彩、越靠近当前分越亮 —— 「走到哪了」；
##   2. 未到达的段落是细虚线 —— 「还有多远」，虚线不能抢实线的重量；
##   3. 当前分节点套双层光环 + 外发光，终点 8 分永挂金环 —— 「现在几分 / 目标在哪」。
## 只用阵营色上色（我方蓝 / 对手朱砂），两条轨道一眼分得清是谁的。


static func _draw_score_rail(screen: Variant, x: float, score: int, col: Color, pulse: float = 0.0,
		flip: bool = false) -> void:
	score = clampi(score, 0, screen.RAIL_GOAL)
	var pts: Array[Vector2] = []
	for i in range(screen.RAIL_GOAL + 1):
		pts.append(screen._rail_pt(x, i, flip))
	var cur: Vector2 = pts[score]

	# 1) 先铺光：节点压在光上面，光只从边缘溢出，不会糊住数字
	var gr: Variant = screen._rail_r() * (2.25 + 0.95 * pulse)
	screen.draw_texture_rect(screen.TEX_RAIL_GLOW, Rect2(cur - Vector2(gr, gr), Vector2(gr, gr) * 2.0),
		false, Color(col.r, col.g, col.b, 0.15 + 0.45 * pulse))

	# 2) 连接段：走过的实线在上方、未走的虚线在上方（画在节点底下，两端被圆片压住）
	for i in range(screen.RAIL_GOAL):
		if i < score:
			screen._rail_link(pts[i], pts[i + 1], col)
		else:
			screen._rail_dash(pts[i], pts[i + 1])

	# 3) 节点
	for i in range(screen.RAIL_GOAL + 1):
		screen._rail_dot(pts[i], i, score, col, pulse)


## 已走过的线段：16 段折线做「越往上越亮」的流彩，外加一层 6px 柔光当辉映。
## 不用 draw_line 一把画完，是因为宽度方向没法做渐变，直线上会缺"能量流动"的暗示。


static func _rail_link(screen: Variant, a: Vector2, b: Vector2, col: Color) -> void:
	var steps = 16
	var pts = PackedVector2Array()
	var core = PackedColorArray()
	var halo = PackedColorArray()
	var hot = col.lerp(Color(0.86, 0.99, 0.96), 0.45)
	for k in range(steps + 1):
		var u = float(k) / float(steps)
		pts.append(a.lerp(b, u))
		var c = col.lerp(hot, u)
		core.append(Color(c.r, c.g, c.b, 0.50 + 0.50 * u))
		halo.append(Color(c.r, c.g, c.b, 0.06 + 0.19 * u))
	screen.draw_polyline_colors(pts, halo, 4.8, true)
	screen.draw_polyline_colors(pts, core, 1.6, true)


## 未到达的线段：4px 短划 + 5px 空档。细、暗、均匀 —— 它只是"路还在继续"的暗示。


static func _rail_dash(screen: Variant, a: Vector2, b: Vector2) -> void:
	var v = b - a
	var L = v.length()
	if L <= 0.5:
		return
	var d = v / L
	var s = 3.0
	while s < L - 3.0:
		screen.draw_line(a + d * s, a + d * minf(s + 4.0, L),
			Color(0.58, 0.71, 0.90, 0.33), 1.2, true)
		s += 9.0


## 单个节点：亮度蒙版圆盘 + 玻璃金环外框 + 数字；当前分额外补一道阵营辉光。
## 圆盘用烘焙纹理而不是 draw_circle —— 硬边圆盘在 60px 直径下四角会露出锯齿。
## 2026-11-24 维护者提供金边玻璃环素材，替换原 draw_arc 主环：外框更精致，
## 但仍用 modulate 染阵营色（我方蓝/对手朱/终点金），18 个节点一眼分得清归属。


static func _rail_dot(screen: Variant, p: Vector2, i: int, score: int, col: Color, pulse: float) -> void:
	var r: Variant = screen._rail_r()
	var reached = i <= score
	var is_cur = i == score
	var is_goal: Variant = i == screen.RAIL_GOAL
	var fill = Color(0.112, 0.163, 0.250)                       # 未到达：只比底色亮一档
	var ring_col = Color(0.50, 0.62, 0.80, 0.46)                 # 金环染色：未到达压暗、不抢眼
	var num = Color(0.62, 0.73, 0.87, 0.82)
	if reached:
		fill = Color(0.132, 0.190, 0.288).lerp(col, 0.07)
		ring_col = Color(col.r, col.g, col.b, 0.80)
		num = Color(0.88, 0.94, 1.0, 0.94)
	if is_goal:
		# 终点挂金环，盘面仍深色：金是**边框**，不是底色。
		fill = Color(0.098, 0.108, 0.132)
		ring_col = Color(screen.C_GOLD.r, screen.C_GOLD.g, screen.C_GOLD.b, 0.95)
		num = screen.C_GOLD_HI
	if is_cur:
		fill = Color(col.r * 0.32 + 0.085, col.g * 0.32 + 0.115, col.b * 0.32 + 0.160)
		ring_col = Color(col.r, col.g, col.b, 1.0)
		num = Color(1.0, 1.0, 1.0, 1.0)
	# 脉冲期整颗节点轻微放大：光的"呼吸"必须伴随实体尺寸变化，
	# 只调亮度的话，暗底上几乎看不出发生过什么。
	var rr = r * (1.0 + 0.055 * pulse) if is_cur else r
	var d = rr * 1.04
	screen.draw_texture_rect(screen.TEX_RAIL_DISK, Rect2(p - Vector2(d, d), Vector2(d, d) * 2.0), false, fill)
	# 内圈暗线：一道内缩的暗环，圆片才有"厚度"（金环内孔处，不被纹理盖住）
	screen.draw_arc(p, rr * 0.62, 0.0, TAU, 48, Color(0.0, 0.0, 0.0, 0.18), 1.0, true)
	# 玻璃金环外框：外缘略超圆盘、内孔框住数字（纹理内孔半径 = 外径 * 0.745）
	var rext = rr * 1.16
	screen.draw_texture_rect(screen.TEX_SCORE_RING,
		Rect2(p - Vector2(rext, rext), Vector2(rext, rext) * 2.0), false, ring_col)
	if is_cur:
		# 金环外再补一道很淡的阵营辉光，强化「现在几分」；脉冲期同步增亮
		screen.draw_arc(p, rext * 1.03, 0.0, TAU, 64,
			Color(col.r, col.g, col.b, 0.18 + 0.42 * pulse), 1.3, true)
	# 数字用常规字重：粗体在 60px 的圆里会把笔画挤成一块，读起来比实际分数还重。
	# 参考画面的数字是"细笔画 + 浅色"，靠亮度而不是靠字重抢注意力。
	var f: Font = screen._font_reg if screen._font_reg != null else ThemeDB.fallback_font
	var fs = int(round(r * 1.02))
	var s = str(i)
	var tw = f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	screen.draw_string(f, Vector2(p.x - tw * 0.5, p.y + fs * 0.355), s,
		HORIZONTAL_ALIGNMENT_LEFT, -1, fs, num)


# ---------- 底部手牌 ----------

