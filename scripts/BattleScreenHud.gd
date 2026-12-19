extends RefCounted
## BattleScreenHud（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _build_hud(screen: Variant) -> void:
	# ================= 顶部看板：我方 | 回合/资源/战场 | 敌方 =================
	# 顶部看板减重（维护者 2026-11-19：顶栏过重）：高度 88→76，底色透明度减半
	var topbar: Variant = screen._panel(8, 6, screen.DESIGN_W - 16, 76, Color(0.55, 0.72, 1.0, 0.07))
	topbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var topline = ColorRect.new()
	topline.color = screen._accdim(0.10)
	topline.position = Vector2(22, 81)
	topline.size = Vector2(screen.DESIGN_W - 44, 1)
	topline.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(topline)

	# ---- 我方身份（左下）：整块撤掉（维护者 2026-11-15 拍板）----
	# 节点仍创建（_render_hud 会写 text），只是不入树 → 视觉上不存在。
	screen.score_big = screen._label("0", 30, screen.C_P0)
	screen.domain_label = screen._label("", 11, screen.C_GOLD)
	screen.domain_label.clip_text = true
	screen.identity_box = HBoxContainer.new()
	screen.identity_box.add_theme_constant_override("separation", 10)
	for d in screen.sim.domain_identity:
		var dd = String(d)
		var chip: Variant = screen._label("● " + screen.sim.domain_label(dd), 11, screen._domain_color(dd))
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		screen.identity_box.add_child(chip)

	# ---- 回合 / 资源 / 战场读数：搬到右栏战报面板头部（见 _build_sidebar）----
	# 这里只创建不入树；_build_hud 先于 _build_sidebar 运行，那边负责入树。
	screen.turn_label = screen._label("", 14, screen.C_GOLD)
	screen.turn_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	screen.bf_label = screen._label("", 10, screen.C_MUTED)
	screen.bf_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	screen.res_label = screen._label("", 11, screen.C_TEXT)
	screen.res_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	screen.rune_label = screen._label("", 11, screen.C_TEXT)
	screen.rune_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	# ---- 敌方手牌背面（顶部）：宽扇形，参考 LoR 顶栏手牌排版 ----
	# 卡背用标准卡尺寸 128×176，顶部越出屏幕裁切（可见约 96px）、
	# 底缘收在棋盘框上沿（y≈96）之内，扇形中轴按游戏区居中（_gcx，棋盘右扩后 960 偏右）。
	screen.foe_hand_box = Control.new()
	screen.foe_hand_box.position = Vector2(screen._gcx(480.0), 0)
	screen.foe_hand_box.size = Vector2(480, 170)
	screen.foe_hand_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.foe_hand_box.z_index = 12  # 压在棋盘框上沿之上，符文动画层(24)之下
	screen.add_child(screen.foe_hand_box)
	screen.foe_hand_count = screen._label("", 10, screen.C_P1)
	screen.foe_hand_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	screen._place(screen.foe_hand_count, screen._gcx(480.0) + 486.0, 44, 74, 14)
	# 敌方手牌数已合并进符文区标签（维护者 2026-11-24），顶部不再单独显示
	screen.foe_hand_count.visible = false

	# ---- 敌方身份：与牌堆竖排成组（镜像我方右下「传奇/英雄 → 牌库/弃牌堆」）。
	# 2026-11-21：整组外套一块与右侧指令面板同材质的底板（用户：敌人区域也要框），
	# 左缘留 10px、右缘 186；右缘不越过「敌方基地」竖排标签（x≈197）。
	screen.foe_side_panel = screen._flat_panel(2, -8, 188, 282,
		Color(0.098, 0.146, 0.242, 0.60), 14)
	screen.foe_side_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 2026-11-24：右上角「敌方比分」删除（比分看右侧积分轨，不重复显示）。
	# 节点仍创建——_render_hud 与 ui_smoke 都按名字取它写 text，只是不入树。
	screen.score_foe = screen._label("0", 30, screen.C_P1)
	screen.score_foe.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var foe_t: Variant = screen._label("敌方", 12, screen.C_P1)
	foe_t.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	screen.foe_legend_img = TextureRect.new()
	screen.foe_legend_img.custom_minimum_size = Vector2(screen.CARD_SMALL_W, screen.CARD_SMALL_H)
	screen.foe_legend_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	screen.foe_legend_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	screen._place(screen.foe_legend_img, 10, 4, screen.CARD_SMALL_W, screen.CARD_SMALL_H)
	# 传奇休眠时整卡横置 90°：枢轴必须在中心，否则会绕左上角甩出去。
	screen.foe_legend_img.pivot_offset = Vector2(screen.CARD_SMALL_W, screen.CARD_SMALL_H) * 0.5
	screen.foe_legend_name = screen._label("", 9, screen.C_MUTED)
	screen.foe_legend_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	screen.foe_legend_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	screen._place(screen.foe_legend_name, 8, 4 + screen.CARD_SMALL_H, screen.CARD_SMALL_W + 4, 14)
	screen.foe_hero_img = TextureRect.new()
	screen.foe_hero_img.custom_minimum_size = Vector2(screen.CARD_SMALL_W, screen.CARD_SMALL_H)
	screen.foe_hero_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	screen.foe_hero_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	screen._place(screen.foe_hero_img, 102, 4, screen.CARD_SMALL_W, screen.CARD_SMALL_H)
	screen.foe_hero_name = screen._label("", 9, screen.C_MUTED)
	screen.foe_hero_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	screen.foe_hero_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	screen._place(screen.foe_hero_name, 100, 4 + screen.CARD_SMALL_H, screen.CARD_SMALL_W + 4, 14)
	# 领域 chips 与符文读数已删（维护者 2026-11-16：对方统计文字去掉）。
	# foe_rune_label 节点保留（_render_hud 无守卫写 text），只是不入树。
	screen.foe_rune_label = screen._label("", 10, screen.C_MUTED)

	# ================= 底部仪表盘 =================
	# ---- 左下：不再是一块独立面板。符文已经搬到棋盘左下空地横排，
	# 这里只剩「身份 + 符文库堆 + 牌库统计」，裸摆即可（多一个框就多一道分界线）。
	var lv = VBoxContainer.new()
	lv.visible = false   # 仅作建节点的暂存容器，子节点随后 reparent 到符文栏
	screen.add_child(lv)
	screen.rune_count_label = screen._label("", 11, screen.C_GOLD)
	lv.add_child(screen.rune_count_label)
	screen.rune_field_box = Control.new()
	# 纵向堆叠：符文沿左缘一列重叠，使用过的横置
	# 定位容器同样不接点击：符文格位（slot）自己 STOP，空白处透传回棋盘/基地。
	screen.rune_field_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.rune_field_box.custom_minimum_size = Vector2(screen.RUNE_SLOT_W + 8.0, screen.RUNE_COL_MAX_H)
	lv.add_child(screen.rune_field_box)
	screen.rune_energy_label = screen._label("", 12, screen.C_TEXT)
	lv.add_child(screen.rune_energy_label)
	screen.rune_power_box = VBoxContainer.new()
	screen.rune_power_box.add_theme_constant_override("separation", 2)
	lv.add_child(screen.rune_power_box)
	screen.pile_label = screen._label("", 9, screen.C_MUTED)
	screen.pile_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	screen.pile_label.add_theme_constant_override("line_spacing", 2)
	lv.add_child(screen.pile_label)

	# ---- 右下：指令区（只有一个主操作；工具按钮全部收进顶栏菜单） ----
	# 旧版这里堆了 9 颗常驻小按钮（代走/AI/规则/战报/新局/规则模式/打出方式/菜单…），
	# 每颗都带填充与描边，读起来比战场还吵，真正的主动作「结束回合」反而被埋在里面。
	# 现在常驻的只有一颗放大的结束回合；「即时操作」仍按情境出现，那是玩法必需的。
	# 面板去框：panel_e1 自带烘焙描边（_glass 传 border 也无效），改用 _flat_panel
	# 只留一块安静的半透明底色，不再有任何描边线。
	var right: Variant = screen._flat_panel(screen.RIGHT_X, screen.SIDE_Y, screen.RIGHT_W, screen.SIDE_H)
	screen.right_panel = right
	var rm = MarginContainer.new()
	rm.add_theme_constant_override("margin_left", 12)
	rm.add_theme_constant_override("margin_right", 12)
	rm.add_theme_constant_override("margin_top", 14)
	rm.add_theme_constant_override("margin_bottom", 8)
	right.add_child(rm)
	var rv = VBoxContainer.new()
	rv.add_theme_constant_override("separation", 6)
	rm.add_child(rv)
	screen.right_box = rv
	# 主操作：这一屏唯一的常驻动作。悔步作为次级按钮并排，不抢金色主按钮的视觉。
	var erow = HBoxContainer.new()
	erow.add_theme_constant_override("separation", 6)
	rv.add_child(erow)
	screen.end_turn_btn = screen._btn("结束回合", Callable(screen, "_end_turn_pressed"), 0.0, 44, true)
	screen.end_turn_btn.add_theme_font_size_override("font_size", screen.DisplayFit.ui_font(18))
	screen.end_turn_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	erow.add_child(screen.end_turn_btn)
	screen.undo_btn = screen._btn("悔步", Callable(screen, "_undo_last_action"), 62.0, 44)
	screen.undo_btn.tooltip_text = "撤销上一步（Ctrl+Z）"
	erow.add_child(screen.undo_btn)
	# 取消待决：高频出口（引擎待决 + 待命反打/看顶/右键待命等纯 UI 选格态的统一取消）。
	# 维护者 2026-11-24：放「结束回合」正下方、回到指令区，不再挂战报底部——
	# 挂战报栏时它一出现就压缩行动日志滚动区，战报读不全。
	screen.cancel_btn = screen._btn("取消待决", Callable(screen, "_cancel_pending_pressed"), 0.0, 28)
	screen.cancel_btn.visible = false
	rv.add_child(screen.cancel_btn)
	# 黑市 / 其余情境操作（回响/待命反打/传奇T/单位T）不占指令区：
	# 指令区要竖排「按钮 → 传奇/英雄 → 牌堆」，这排按钮挪进战报面板底部
	#（见 _build_sidebar），出现时只压缩战报滚动区，不压卡牌。
	screen.market_btn = screen._btn("黑市 [A][A] → 抽 1", Callable(screen, "_black_market_pressed"), 0.0, 30)
	screen._apply_power_icon_to_button(screen.market_btn, "any")
	screen.market_btn.visible = false
	screen.quick_box = VBoxContainer.new()
	screen.quick_box.add_theme_constant_override("separation", 4)
	# 不设「即时操作」标题：按钮本身说得清自己是什么，少一行字少一段分组线
	var irow = HBoxContainer.new()
	irow.add_theme_constant_override("separation", 5)
	screen.quick_box.add_child(irow)
	screen.echo_btn = screen._btn("回响 关", Callable(screen, "_toggle_echo"), 0.0, 28)
	screen.echo_btn.visible = false
	irow.add_child(screen.echo_btn)
	var irow2 = HBoxContainer.new()
	irow2.add_theme_constant_override("separation", 5)
	screen.quick_box.add_child(irow2)
	screen.react_btn = screen._btn("待命反打", Callable(screen, "_ambush_react_pressed"), 0.0, 28)
	screen.react_btn.visible = false
	irow2.add_child(screen.react_btn)
	screen.anvil_btn = screen._btn("打出放逐牌", Callable(screen, "_anvil_pressed"), 0.0, 28)
	screen.anvil_btn.visible = false
	irow2.add_child(screen.anvil_btn)
	screen.trash_btn = screen._btn("废牌堆打出", Callable(screen, "_trash_play_pressed"), 0.0, 28)
	screen.trash_btn.visible = false
	irow2.add_child(screen.trash_btn)
	screen.finish_pick_btn = screen._btn("完成选择", Callable(screen, "_finish_pick_pressed"), 0.0, 28)
	screen.finish_pick_btn.visible = false
	irow2.add_child(screen.finish_pick_btn)
	var irow3 = HBoxContainer.new()
	irow3.add_theme_constant_override("separation", 5)
	screen.quick_box.add_child(irow3)
	screen.unit_t_btn = screen._btn("单位 [T]", Callable(screen, "_activate_unit_t"), 0.0, 28)
	screen.unit_t_btn.add_theme_font_size_override("font_size", screen.DisplayFit.ui_font(12))
	screen.unit_t_btn.visible = false
	irow3.add_child(screen.unit_t_btn)
	# 编队（手机无 Shift/Ctrl 的替代入口；PC 同样可用）
	var irow4 = HBoxContainer.new()
	irow4.add_theme_constant_override("separation", 5)
	screen.quick_box.add_child(irow4)
	screen.squad_btn = screen._btn("编队", Callable(screen, "_squad_toggle_pressed"), 0.0, 28)
	screen.squad_btn.add_theme_font_size_override("font_size", screen.DisplayFit.ui_font(12))
	screen.squad_btn.visible = false
	irow4.add_child(screen.squad_btn)
	screen.squad_all_btn = screen._btn("全选同处", Callable(screen, "_squad_select_same_loc"), 0.0, 28)
	screen.squad_all_btn.add_theme_font_size_override("font_size", screen.DisplayFit.ui_font(12))
	screen.squad_all_btn.visible = false
	irow4.add_child(screen.squad_all_btn)
	# 传奇/英雄与牌堆都是绝对定位（见 _build_side_hero_slots / _build_piles），
	# 这里只留一个撑位节点把结束回合钉在面板顶部
	var hero_gap = Control.new()
	hero_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero_gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(hero_gap)
	screen._build_side_hero_slots()


## 顶栏右上角的 ☰ 打开**居中弹窗**：对局工具 / AI 接管 / 战报分成三组。
## 内容比原来的右上角抽屉多（新增两侧 AI 接管），居中的弹窗才有空间铺开。
## 点面板外或右上角 ☰ 关闭。


static func _build_menu(screen: Variant) -> void:
	screen.menu_dismiss = ColorRect.new()
	screen.menu_dismiss.color = Color(0.02, 0.03, 0.05, 0.58)
	screen.menu_dismiss.position = Vector2.ZERO
	screen.menu_dismiss.size = Vector2(screen.DESIGN_W, screen.DESIGN_H)
	screen.menu_dismiss.mouse_filter = Control.MOUSE_FILTER_STOP
	screen.menu_dismiss.visible = false
	screen.menu_dismiss.z_index = 58
	screen.menu_dismiss.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			screen._toggle_menu(false))
	screen.add_child(screen.menu_dismiss)
	screen._register_full_bg(screen.menu_dismiss)

	# 居中弹窗：宽 720 / 高 640，设计坐标 ±360/±320。
	var mw = 720.0
	var mh = 640.0
	screen.menu_pop = screen._panel(screen._gcx(mw), (screen.DESIGN_H - mh) * 0.5, mw, mh, screen.C_GOLD, true)
	screen.menu_pop.visible = false
	screen.menu_pop.z_index = 60
	screen.menu_pop.mouse_filter = Control.MOUSE_FILTER_STOP
	var mm = MarginContainer.new()
	mm.add_theme_constant_override("margin_left", 26)
	mm.add_theme_constant_override("margin_right", 26)
	mm.add_theme_constant_override("margin_top", 22)
	mm.add_theme_constant_override("margin_bottom", 22)
	screen.menu_pop.add_child(mm)
	var mv = VBoxContainer.new()
	mv.add_theme_constant_override("separation", 12)
	mm.add_child(mv)

	# 标题行：标题 + 右上角关闭。
	var title_row = HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 10)
	mv.add_child(title_row)
	title_row.add_child(screen._label("对局菜单", 26, screen.C_GOLD))
	var title_gap = Control.new()
	title_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(title_gap)
	title_row.add_child(screen._btn("关闭", Callable(screen, "_toggle_menu").bind(false), 100, 34))
	mv.add_child(screen._label("点面板外任意处也能关闭 · Ctrl+Z 悔步", 12, screen.C_MUTED))

	# ---- 对局 ----
	mv.add_child(screen._label("对局", 14, screen.C_MUTED))
	var g_play = GridContainer.new()
	g_play.columns = 2
	g_play.add_theme_constant_override("h_separation", 10)
	g_play.add_theme_constant_override("v_separation", 10)
	mv.add_child(g_play)
	screen.menu_play_btn = screen._btn("", Callable(screen, "_menu_pick").bind("play"), 0.0, 44)
	g_play.add_child(screen.menu_play_btn)
	screen.menu_might_btn = screen._btn("", Callable(screen, "_menu_pick").bind("might"), 0.0, 44)
	g_play.add_child(screen.menu_might_btn)
	screen.menu_mode_btn = screen._btn("", Callable(screen, "_menu_pick").bind("mode"), 0.0, 44)
	g_play.add_child(screen.menu_mode_btn)
	g_play.add_child(screen._btn("代走一步", Callable(screen, "_menu_pick").bind("step"), 0.0, 44))
	g_play.add_child(screen._btn("重开新局", Callable(screen, "_menu_pick").bind("new"), 0.0, 44))
	g_play.add_child(screen._btn("返回大厅", Callable(screen, "_menu_pick").bind("exit"), 0.0, 44))

	# ---- AI 接管 ----
	mv.add_child(screen._label("AI 接管（任意一侧随时交给 AI / 收回人类）", 14, screen.C_MUTED))
	var g_ai = GridContainer.new()
	g_ai.columns = 2
	g_ai.add_theme_constant_override("h_separation", 10)
	g_ai.add_theme_constant_override("v_separation", 10)
	mv.add_child(g_ai)
	screen.menu_ai0_btn = screen._btn("", Callable(screen, "_toggle_ai_takeover").bind(0), 0.0, 44)
	g_ai.add_child(screen.menu_ai0_btn)
	screen.menu_ai1_btn = screen._btn("", Callable(screen, "_toggle_ai_takeover").bind(1), 0.0, 44)
	g_ai.add_child(screen.menu_ai1_btn)

	# ---- 战报与工具 ----
	mv.add_child(screen._label("战报与工具", 14, screen.C_MUTED))
	var g_tool = GridContainer.new()
	g_tool.columns = 2
	g_tool.add_theme_constant_override("h_separation", 10)
	g_tool.add_theme_constant_override("v_separation", 10)
	mv.add_child(g_tool)
	g_tool.add_child(screen._btn("规则说明", Callable(screen, "_menu_pick").bind("rules"), 0.0, 44))
	g_tool.add_child(screen._btn("战报回溯", Callable(screen, "_menu_pick").bind("log"), 0.0, 44))
	screen.menu_undo_btn = screen._btn("悔步上一步", Callable(screen, "_undo_last_action"), 0.0, 44)
	screen.menu_undo_btn.tooltip_text = "撤销上一步（Ctrl+Z）"
	g_tool.add_child(screen.menu_undo_btn)
	g_tool.add_child(screen._btn("导出战报", Callable(screen, "_export_report"), 0.0, 44))
	g_tool.add_child(screen._btn("载入复盘", Callable(screen, "_open_replay_dialog"), 0.0, 44))
	screen._sync_menu_labels()

	# 入口按钮最后创建，保证画在浮层之上
	screen.menu_btn = screen._btn("☰", Callable(screen, "_toggle_menu").bind(true), 44.0, 36.0)
	screen.menu_btn.add_theme_font_size_override("font_size", screen.DisplayFit.ui_font(18))
	screen.menu_btn.tooltip_text = "对局菜单"
	# 2026-11-24：右上角「敌方比分」已删，菜单移回顶栏右端（符文堆 x1520 之右的空白处），
	# 不再挤在战报栏标题旁。弹层仍从 y86 展开，正好落在按钮下方。
	screen._place(screen.menu_btn, 1840.0, 28.0, 44.0, 36.0)
	screen.menu_btn.z_index = 61




static func _toggle_menu(screen: Variant, open: bool) -> void:
	if screen.menu_pop == null:
		return
	var will_open: Variant = open and not screen.menu_pop.visible
	if will_open:
		screen._sync_menu_labels()   # 每次打开同步一次文本，避免显示过期状态
	screen.menu_pop.visible = will_open
	screen.menu_dismiss.visible = will_open




static func _menu_pick(screen: Variant, what: String) -> void:
	screen._toggle_menu(false)
	match what:
		"rules":
			screen._show_rules()
		"log":
			screen._show_log()
		"play":
			screen._toggle_play_mode()
		"might":
			screen._toggle_might_display()
		"mode":
			screen._toggle_mode()
		"new":
			screen._new_game_pressed()
		"step":
			screen._auto_step()
		"exit":
			screen._back_to_menu()




static func _sync_menu_labels(screen: Variant) -> void:
	screen._refresh_undo_btns()
	if screen.menu_play_btn != null:
		screen.menu_play_btn.text = "打出方式：" + screen.AppState.play_mode_label()
	if screen.menu_might_btn != null:
		screen.menu_might_btn.text = "战力标记：" + screen.AppState.might_mode_label()
	if screen.menu_mode_btn != null and screen.sim != null:
		screen.menu_mode_btn.text = "对手：" + ("AI" if String(screen.sim.mode) == "AI" else "纯自对弈")
	if screen.sim != null:
		screen._ensure_ai_sides()
		if screen.menu_ai0_btn != null:
			screen.menu_ai0_btn.text = "side 0：%s" % ("AI 接管 ✓" if screen.sim._ai_side_of(0) else "人类")
		if screen.menu_ai1_btn != null:
			screen.menu_ai1_btn.text = "side 1：%s" % ("AI 接管 ✓" if screen.sim._ai_side_of(1) else "人类")


## 右下角：我方传奇 + 英雄卡图（点英雄槽 = 选中同名英雄，高亮可部署位置）。
## 用绝对定位叠在右侧栏上（不参与 VBox 布局）。
## 竖排一组（LoR 参考图）：结束回合（面板顶）→ 传奇/英雄 → 抽牌/弃牌堆在正下方
##（x 与 _build_piles 的 PILE_X / PILE_X+CARD_SMALL_W+8 完全同列）。
## 不再放「传奇/英雄」小标题：名字标签已在卡下方，多两行字只是多两道视觉分组。


static func _build_side_hero_slots(screen: Variant) -> void:
	var name_h = 15.0
	# 面板顶内边距 14 + 结束回合 44 + 行距 6 = 64
	var img_y: Variant = screen.SIDE_Y + 152.0
	# 与牌堆同列：传奇对齐抽牌堆、英雄对齐弃牌堆
	var x0: float = screen.PILE_X
	# 传奇（左）：卡图本身就是 [T] 按钮（可用时 _render_hud 给它套金边）。
	screen.legend_hl = Panel.new()
	screen.legend_hl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.legend_hl.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	screen.legend_hl.visible = false
	screen._place(screen.legend_hl, x0 - 4.0, img_y - 4.0, screen.HERO_SLOT_W + 8.0, screen.HERO_SLOT_H + 8.0)
	screen.legend_img = TextureRect.new()
	screen.legend_img.custom_minimum_size = Vector2(screen.HERO_SLOT_W, screen.HERO_SLOT_H)
	screen.legend_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	screen.legend_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	screen.legend_img.mouse_filter = Control.MOUSE_FILTER_STOP
	screen.legend_img.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	screen.legend_img.tooltip_text = "传奇"
	screen.legend_img.gui_input.connect(screen._on_legend_slot_input)
	screen._place(screen.legend_img, x0, img_y, screen.HERO_SLOT_W, screen.HERO_SLOT_H)
	screen.legend_img.pivot_offset = Vector2(screen.HERO_SLOT_W, screen.HERO_SLOT_H) * 0.5
	screen.legend_name = screen._label("", 10, screen.C_TEXT)
	screen.legend_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	screen.legend_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	screen._place(screen.legend_name, x0 - 4.0, img_y + screen.HERO_SLOT_H, screen.HERO_SLOT_W + 8.0, name_h)
	# 英雄（右）：可点，选中后可部署
	screen.hero_img = TextureRect.new()
	screen.hero_img.custom_minimum_size = Vector2(screen.HERO_SLOT_W, screen.HERO_SLOT_H)
	screen.hero_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	screen.hero_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	screen.hero_img.mouse_filter = Control.MOUSE_FILTER_STOP
	screen.hero_img.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	screen.hero_img.tooltip_text = "英雄 · 点击选中，部署到高亮位置"
	screen.hero_img.gui_input.connect(screen._on_hero_slot_input)
	screen._place(screen.hero_img, x0 + screen.HERO_SLOT_W + 8.0, img_y, screen.HERO_SLOT_W, screen.HERO_SLOT_H)
	screen.hero_name = screen._label("", 10, screen.C_TEXT)
	screen.hero_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	screen.hero_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	screen._place(screen.hero_name, x0 + screen.HERO_SLOT_W + 4.0, img_y + screen.HERO_SLOT_H, screen.HERO_SLOT_W + 8.0, name_h)

# ---------- 积分轨道 / 牌堆（右侧空档） ----------

## 卡背小图：外框描一道亮边，否则深色卡套贴在深色顶栏上会糊成一团。
