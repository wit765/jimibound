extends RefCounted
## BattleScreenOverlay（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _build_overlays(screen: Variant) -> void:
	screen.scrim = ColorRect.new()
	screen.scrim.color = Color(1.0, 1.0, 1.0, 1.0)
	# 径向压暗：中心保留一点环境可见度，边缘压到近黑，模态才有纵深（纯色遮罩会像蒙纱）
	var sm = ShaderMaterial.new()
	sm.shader = load("res://assets/ui/themes/ui_scrim.gdshader")
	screen.scrim.material = sm
	screen.scrim.position = Vector2.ZERO
	screen.scrim.size = Vector2(screen.DESIGN_W, screen.DESIGN_H)
	screen.scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	screen.scrim.visible = false
	screen.scrim.z_index = 90
	screen.add_child(screen.scrim)
	screen._register_full_bg(screen.scrim)

	screen.info_overlay = screen._panel(screen._gcx(700.0), 170, 700, 560, screen.C_GOLD, true)
	screen.info_overlay.visible = false
	screen.info_overlay.z_index = 100
	var iv = VBoxContainer.new()
	iv.add_theme_constant_override("separation", 8)
	screen.info_overlay.add_child(iv)
	screen.info_title = screen._label("", 18, screen.C_GOLD)
	iv.add_child(screen.info_title)
	screen.info_body = RichTextLabel.new()
	screen.info_body.custom_minimum_size = Vector2(680, 430)
	screen.info_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	screen.info_body.add_theme_color_override("default_color", screen.C_TEXT)
	# 回溯要读得下去：12px 无行距的密集文本是"看不懂"的主因之一
	screen.info_body.add_theme_font_size_override("normal_font_size", screen.DisplayFit.ui_font(13))
	screen.info_body.add_theme_constant_override("line_separation", 3)
	iv.add_child(screen.info_body)
	var ib = HBoxContainer.new()
	ib.add_theme_constant_override("separation", 8)
	ib.alignment = BoxContainer.ALIGNMENT_END   # 浮层按钮靠右下，符合常规对话框习惯
	iv.add_child(ib)
	screen.info_seg_prev = screen._btn("上一段", Callable(screen, "_report_seg_prev"), 100, screen.DIALOG_BTN_H)
	screen.info_seg_prev.visible = false
	ib.add_child(screen.info_seg_prev)
	screen.info_copy = screen._btn("复制本段", Callable(screen, "_copy_last_report"), 110, screen.DIALOG_BTN_H)
	screen.info_copy.visible = false
	ib.add_child(screen.info_copy)
	screen.info_seg_next = screen._btn("下一段", Callable(screen, "_report_seg_next"), 100, screen.DIALOG_BTN_H)
	screen.info_seg_next.visible = false
	ib.add_child(screen.info_seg_next)
	screen.info_export = screen._btn("导出战报", Callable(screen, "_export_report"), 120, screen.DIALOG_BTN_H)
	ib.add_child(screen.info_export)
	screen.info_again = screen._btn("再来一局", Callable(screen, "_new_game_pressed"), 120, screen.DIALOG_BTN_H, true)
	ib.add_child(screen.info_again)
	ib.add_child(screen._btn("关闭", Callable(screen, "_hide_overlay"), 100, screen.DIALOG_BTN_H))

	# 专用胜负弹窗：双龙奖杯 + 徽记标题 / 超大比分贴顶，统计卡片在剩余空间垂直居中，按钮固定底部。
	# 高度 560→676 给 140px 奖杯腾位，仍留足卡片上下的弹性留白。
	screen.win_overlay = screen._panel(screen._gcx(760.0), (screen.DESIGN_H - 676.0) * 0.5, 760, 676, screen.C_GOLD, true)
	screen.win_overlay.visible = false
	screen.win_overlay.z_index = 100
	var wv = VBoxContainer.new()
	wv.add_theme_constant_override("separation", 16)
	# PanelContainer 会强制布局子节点，锚点 FULL_RECT 在此不生效；
	# 改用明确最小尺寸撑开内区（760-68=692 宽，676-68=608 高），GridContainer 才能横向铺满。
	wv.custom_minimum_size = Vector2(692, 608)
	screen.win_overlay.add_child(wv)
	# 维护者提供的新素材：双龙银金奖杯（assets/ui/icons/trophy_victory.png，已抠白底）。
	# 失败时压暗为冷灰，不换成别的图标——同一个「对局结束」仪式，只有色调区分胜负。
	screen.win_trophy = TextureRect.new()
	screen.win_trophy.texture = preload("res://assets/ui/icons/trophy_victory.png")
	screen.win_trophy.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	screen.win_trophy.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	screen.win_trophy.custom_minimum_size = Vector2(140, 140)
	screen.win_trophy.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wv.add_child(screen.win_trophy)
	screen.win_badge = screen._label("胜利", 40, screen.C_GOLD_HI)
	screen.win_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	wv.add_child(screen.win_badge)
	var wsub: Variant = screen._label("对局结束", 18, screen.C_MUTED)
	wsub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	wv.add_child(wsub)
	screen.win_score = screen._label("你 8 : 5 对手", 48, screen.C_TEXT)
	screen.win_score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	screen.win_score.add_theme_constant_override("line_spacing", 8)
	wv.add_child(screen.win_score)
	var wdiv = HSeparator.new()
	wdiv.add_theme_stylebox_override("separator", UISkin.focus_ring(1))
	wv.add_child(wdiv)
	# 上下两个弹性空白等分剩余高度。此前只有 grid 吃 EXPAND_FILL，
	# 卡片贴着分隔线、下方空出一大块，视觉重心明显偏上。
	var wgap_top = Control.new()
	wgap_top.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wv.add_child(wgap_top)
	screen.win_stat_grid = GridContainer.new()
	screen.win_stat_grid.columns = 4
	screen.win_stat_grid.add_theme_constant_override("h_separation", 10)
	screen.win_stat_grid.add_theme_constant_override("v_separation", 12)
	screen.win_stat_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	screen.win_stat_grid.custom_minimum_size = Vector2(692, 0)   # 撑满弹窗内容宽（760 - 左右各34）
	wv.add_child(screen.win_stat_grid)
	var wgap_bottom = Control.new()
	wgap_bottom.size_flags_vertical = Control.SIZE_EXPAND_FILL
	wv.add_child(wgap_bottom)
	var wbtns = HBoxContainer.new()
	wbtns.alignment = BoxContainer.ALIGNMENT_CENTER
	wbtns.add_theme_constant_override("separation", 14)
	wv.add_child(wbtns)
	# 按钮放大到 52px 高 / 150px 宽并配 21px 字，结算页是低频大按钮，不该沿用 30px 情境按钮的尺度。
	var wbtn_specs = [
		["查看战报", Callable(screen, "_win_view_report"), 150.0, false],
		["导出战报", Callable(screen, "_export_report"), 150.0, false],
		["再来一局", Callable(screen, "_new_game_pressed"), 150.0, true],
		["关闭", Callable(screen, "_hide_win"), 120.0, false]
	]
	for spec in wbtn_specs:
		var wb: Variant = screen._btn(String(spec[0]), spec[1], float(spec[2]), screen.DIALOG_BTN_H, bool(spec[3]))
		wb.add_theme_font_size_override("font_size", screen.DisplayFit.ui_font(21))
		if String(spec[0]) == "再来一局":
			screen.win_again_btn = wb
		wbtns.add_child(wb)

	screen.log_rt = RichTextLabel.new()
	screen.log_rt.visible = false

	screen.mulligan_panel = screen._panel(screen._gcx(1040.0), 235, 1040, 480, screen.C_GOLD, true)
	screen.mulligan_panel.visible = false
	screen.mulligan_panel.z_index = 100
	var mv = VBoxContainer.new()
	mv.add_theme_constant_override("separation", 12)
	screen.mulligan_panel.add_child(mv)
	mv.add_child(screen._label("开局调度  ·  最多换 2 张", 26, screen.C_GOLD))
	screen.mulligan_hint = screen._label("点选不想留的牌（最多 2 张），放回主牌堆底部后抽等量新牌。每局只调度一次。", 15, screen.C_MUTED)
	screen.mulligan_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mv.add_child(screen.mulligan_hint)
	screen.mulligan_meta = screen._label("", 14, screen.C_GOLD)
	screen.mulligan_meta.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mv.add_child(screen.mulligan_meta)
	screen.mulligan_box = HBoxContainer.new()
	screen.mulligan_box.alignment = BoxContainer.ALIGNMENT_CENTER
	screen.mulligan_box.add_theme_constant_override("separation", 14)
	screen.mulligan_box.custom_minimum_size = Vector2(0, 250)
	mv.add_child(screen.mulligan_box)
	var mb = HBoxContainer.new()
	mb.add_theme_constant_override("separation", 14)
	mb.alignment = BoxContainer.ALIGNMENT_CENTER   # 与上方卡片群对齐，不要贴左
	mv.add_child(mb)
	mb.add_child(screen._btn("换牌并开始", Callable(screen, "_confirm_mulligan"), 240, screen.DIALOG_BTN_H, true))
	mb.add_child(screen._btn("不调度，直接开局", Callable(screen, "_skip_mulligan"), 240, screen.DIALOG_BTN_H))

	# 弃牌浮层（金克丝等 on-play 弃牌效果的人类交互）
	screen.discard_panel = screen._panel(screen._gcx(1040.0), 235, 1040, 480, screen.C_GOLD, true)
	screen.discard_panel.visible = false
	screen.discard_panel.z_index = 100
	var dv = VBoxContainer.new()
	dv.add_theme_constant_override("separation", 12)
	screen.discard_panel.add_child(dv)
	dv.add_child(screen._label("弃牌  ·  选择要弃置的手牌", 26, screen.C_GOLD))
	screen.discard_hint = screen._label("", 15, screen.C_MUTED)
	screen.discard_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	dv.add_child(screen.discard_hint)
	screen.discard_box = HBoxContainer.new()
	screen.discard_box.alignment = BoxContainer.ALIGNMENT_CENTER
	screen.discard_box.add_theme_constant_override("separation", 14)
	screen.discard_box.custom_minimum_size = Vector2(0, 250)
	dv.add_child(screen.discard_box)
	var db = HBoxContainer.new()
	db.add_theme_constant_override("separation", 10)
	dv.add_child(db)
	db.add_child(screen._btn("确认弃牌", Callable(screen, "_confirm_discard"), 160, screen.DIALOG_BTN_H, true))
	db.add_child(screen._btn("取消（不足部分自动弃）", Callable(screen, "_cancel_discard"), 230, screen.DIALOG_BTN_H))

	# 看顶浮层（叨叨魄罗 [预知] / 魔腾查顶打出）
	# 操作按钮统一到 52（原 34）后多占 18px，面板 268→300 防撑破。
	screen.peek_panel = screen._panel(screen._gcx(560.0), (screen.DESIGN_H - 300.0) * 0.5,
		560, 300, screen.C_GOLD, true)
	screen.peek_panel.visible = false
	screen.peek_panel.z_index = 100
	var pv = VBoxContainer.new()
	pv.add_theme_constant_override("separation", 8)
	screen.peek_panel.add_child(pv)
	screen.peek_title = screen._label("[预知]  ·  主牌堆顶", 18, screen.C_GOLD)
	pv.add_child(screen.peek_title)
	screen.peek_hint = screen._label("", 11, screen.C_MUTED)
	screen.peek_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# 未布局时 autowrap 会按 1px 宽换行，min 高度报到上千把弹窗撑高；
	# 给一个确定宽度，让换行按面板实际宽度计算。
	screen.peek_hint.custom_minimum_size = Vector2(520, 20)
	pv.add_child(screen.peek_hint)
	# [洞察N] 多选行：N>1 时逐张切换是否回收；N=1 时也用它让玩家点选
	screen.peek_pred_box = HBoxContainer.new()
	screen.peek_pred_box.add_theme_constant_override("separation", 8)
	screen.peek_pred_box.alignment = BoxContainer.ALIGNMENT_CENTER
	screen.peek_pred_box.visible = false
	pv.add_child(screen.peek_pred_box)
	var ph = HBoxContainer.new()
	ph.add_theme_constant_override("separation", 14)
	ph.alignment = BoxContainer.ALIGNMENT_CENTER
	pv.add_child(ph)
	screen.peek_ph = ph
	screen.peek_img = TextureRect.new()
	screen.peek_img.custom_minimum_size = Vector2(90, 124)
	screen.peek_img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	screen.peek_img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	ph.add_child(screen.peek_img)
	screen.peek_name = screen._label("", 12, screen.C_TEXT)
	screen.peek_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	ph.add_child(screen.peek_name)
	var pb = HBoxContainer.new()
	pb.add_theme_constant_override("separation", 10)
	pb.alignment = BoxContainer.ALIGNMENT_CENTER
	pv.add_child(pb)
	screen.peek_recycle_btn = screen._btn("回收到底部", Callable(screen, "_peek_recycle"), 130, screen.DIALOG_BTN_H, true)
	pb.add_child(screen.peek_recycle_btn)
	screen.peek_keep_btn = screen._btn("保留在牌库顶", Callable(screen, "_peek_keep"), 130, screen.DIALOG_BTN_H)
	pb.add_child(screen.peek_keep_btn)
	screen.peek_up_btn = screen._btn("↑ 上移", Callable(screen, "_predict_move").bind(-1), 84, screen.DIALOG_BTN_H)
	pb.add_child(screen.peek_up_btn)
	screen.peek_down_btn = screen._btn("↓ 下移", Callable(screen, "_predict_move").bind(1), 84, screen.DIALOG_BTN_H)
	pb.add_child(screen.peek_down_btn)
	screen.peek_play_btn = screen._btn("支付 [A] 打出", Callable(screen, "_peek_play_pressed"), 130, screen.DIALOG_BTN_H, true)
	screen._apply_power_icon_to_button(screen.peek_play_btn, "any")
	pb.add_child(screen.peek_play_btn)
	screen.peek_abandon_btn = screen._btn("放弃", Callable(screen, "_peek_abandon"), 90, screen.DIALOG_BTN_H,
			false, "danger")
	pb.add_child(screen.peek_abandon_btn)

	# 选牌浮层（废牌堆取回 / 回收 / 指定对手手牌）
	# 按钮统一 52（原 34）多占 18px，292→314 防内容撑出底部。
	screen.pick_panel = screen._panel(screen._gcx(680.0), 258, 680, 314, screen.C_GOLD, true)
	screen.pick_panel.visible = false
	screen.pick_panel.z_index = 100
	var pv2 = VBoxContainer.new()
	pv2.add_theme_constant_override("separation", 10)
	screen.pick_panel.add_child(pv2)
	screen.pick_title = screen._label("", 17, screen.C_GOLD)
	pv2.add_child(screen.pick_title)
	screen.pick_hint = screen._label("", 11, screen.C_MUTED)
	screen.pick_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# 未布局时 autowrap 会按 1px 宽换行，min 高度报到 500+，把 PanelContainer 撑满全屏。
	# 给一个确定宽度，让换行按面板实际宽度计算。
	screen.pick_hint.custom_minimum_size = Vector2(620, 20)
	pv2.add_child(screen.pick_hint)
	screen.pick_box = HFlowContainer.new()
	screen.pick_box.alignment = FlowContainer.ALIGNMENT_CENTER
	screen.pick_box.add_theme_constant_override("h_separation", 8)
	screen.pick_box.add_theme_constant_override("v_separation", 8)
	screen.pick_box.custom_minimum_size = Vector2(0, 150)
	screen._pick_base_h = 150.0
	screen.pick_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	# 选项多/文字长时**折行**，面板宽度固定 680；折完还超高才出纵向滚动条。
	# 外面这层 Control 用来定死「可用宽度」：FlowContainer 的最小尺寸按单行算，
	# 直接给它当 ScrollContainer 的子节点会被撑回单行，换行就白设了。
	screen.pick_holder = Control.new()
	screen.pick_holder.custom_minimum_size = Vector2(640, 150)
	screen.pick_holder.add_child(screen.pick_box)
	screen.pick_scroll = ScrollContainer.new()
	# 未布局时 autowrap 之类会把最小宽度报到 0，先给个确定宽度，避免首帧塌成 1px。
	screen.pick_scroll.custom_minimum_size = Vector2(640, 150)
	screen.pick_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	screen.pick_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	screen.pick_scroll.add_child(screen.pick_holder)
	pv2.add_child(screen.pick_scroll)
	var pv3 = HBoxContainer.new()
	pv3.alignment = BoxContainer.ALIGNMENT_CENTER
	pv3.add_theme_constant_override("separation", 10)
	pv2.add_child(pv3)
	pv3.add_child(screen._btn("放弃选择", Callable(screen, "_cancel_pending_pressed"), 140, screen.DIALOG_BTN_H,
			false, "danger"))

	# 手动回费浮层（设置项「符能回费 = 手动弹窗」）：人工点选要回收的符文。
	# 独立遮罩放在所有既有浮层之上（z 101）：技能路径可能在链窗/待决窗之上弹出，
	# 共用 scrim(z 90) 会压不住 z 95–100 的旧窗，露出可点区域。
	screen.manual_pay_scrim = ColorRect.new()
	screen.manual_pay_scrim.color = Color(0.02, 0.03, 0.06, 0.55)
	screen.manual_pay_scrim.position = Vector2.ZERO
	screen.manual_pay_scrim.size = Vector2(screen.DESIGN_W, screen.DESIGN_H)
	screen.manual_pay_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	screen.manual_pay_scrim.visible = false
	screen.manual_pay_scrim.z_index = 101
	screen.add_child(screen.manual_pay_scrim)
	screen.manual_pay_panel = screen._panel(screen._gcx(820.0), (screen.DESIGN_H - 620.0) * 0.5,
		820, 620, screen.C_GOLD, true)
	screen.manual_pay_panel.visible = false
	screen.manual_pay_panel.z_index = 102
	var mpay_v = VBoxContainer.new()
	mpay_v.add_theme_constant_override("separation", 10)
	screen.manual_pay_panel.add_child(mpay_v)
	screen.manual_pay_title = screen._label("", 17, screen.C_GOLD)
	mpay_v.add_child(screen.manual_pay_title)
	screen.manual_pay_hint = screen._label("", 11, screen.C_MUTED)
	screen.manual_pay_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	screen.manual_pay_hint.custom_minimum_size = Vector2(760, 20)
	mpay_v.add_child(screen.manual_pay_hint)
	# 模仿场上符文区：一段一行、横向排开（7 列），间距放宽，不挤成一团。
	var mpay_scroll = ScrollContainer.new()
	mpay_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	mpay_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	mpay_scroll.custom_minimum_size = Vector2(0, 340)
	mpay_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mpay_v.add_child(mpay_scroll)
	var mpay_sections = VBoxContainer.new()
	mpay_sections.add_theme_constant_override("separation", 12)
	mpay_scroll.add_child(mpay_sections)
	screen.manual_pay_mana_label = screen._label("", 13, screen.C_TEXT)
	mpay_sections.add_child(screen.manual_pay_mana_label)
	screen.manual_pay_mana_grid = GridContainer.new()
	screen.manual_pay_mana_grid.columns = 12
	screen.manual_pay_mana_grid.add_theme_constant_override("h_separation", 0)
	screen.manual_pay_mana_grid.add_theme_constant_override("v_separation", 10)
	screen.manual_pay_mana_grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	mpay_sections.add_child(screen.manual_pay_mana_grid)
	# 符能段：领域符能图标 + 说明（鲁莽的发明家 → 紫符能；任意色 → 彩虹）。
	screen.manual_pay_power_row = HBoxContainer.new()
	screen.manual_pay_power_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	screen.manual_pay_power_row.add_theme_constant_override("separation", 8)
	mpay_sections.add_child(screen.manual_pay_power_row)
	# 领域图标组：单色一张；多色牌的 [C] 各领域各显示一张。
	screen.manual_pay_power_icons = HBoxContainer.new()
	screen.manual_pay_power_icons.alignment = BoxContainer.ALIGNMENT_BEGIN
	screen.manual_pay_power_icons.add_theme_constant_override("separation", 2)
	screen.manual_pay_power_icons.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	screen.manual_pay_power_icons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.manual_pay_power_row.add_child(screen.manual_pay_power_icons)
	screen.manual_pay_power_icon = TextureRect.new()
	screen.manual_pay_power_icon.custom_minimum_size = Vector2(24.0, 24.0)
	screen.manual_pay_power_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	screen.manual_pay_power_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	screen.manual_pay_power_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	screen.manual_pay_power_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.manual_pay_power_icons.add_child(screen.manual_pay_power_icon)
	screen.manual_pay_power_label = screen._label("", 13, screen.C_TEXT)
	screen.manual_pay_power_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	screen.manual_pay_power_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	screen.manual_pay_power_row.add_child(screen.manual_pay_power_label)
	screen.manual_pay_grid = GridContainer.new()
	screen.manual_pay_grid.columns = 12
	screen.manual_pay_grid.add_theme_constant_override("h_separation", 0)
	screen.manual_pay_grid.add_theme_constant_override("v_separation", 10)
	screen.manual_pay_grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	mpay_sections.add_child(screen.manual_pay_grid)
	screen._allow_touch_scroll(mpay_scroll)
	var mpay_row = HBoxContainer.new()
	mpay_row.alignment = BoxContainer.ALIGNMENT_CENTER
	mpay_row.add_theme_constant_override("separation", 10)
	mpay_v.add_child(mpay_row)
	mpay_row.add_child(screen._btn("取消", Callable(screen, "_manual_pay_cancel"), 150, screen.DIALOG_BTN_H))
	mpay_row.add_child(screen._btn("自动挑选", Callable(screen, "_manual_pay_auto"), 170, screen.DIALOG_BTN_H))
	screen.manual_pay_confirm_btn = screen._btn("确认支付", Callable(screen, "_manual_pay_confirm"), 190, screen.DIALOG_BTN_H, true)
	mpay_row.add_child(screen.manual_pay_confirm_btn)

	# 战斗伤害分配浮层（人类侧）：仿官方 COMBAT 分配界面——伤害对比条 + 目标单位卡面 + 确认。
	# 维护者 2026-11-21：原 760×438 的单位只是灰底小文字方块、看不出在打谁。
	# 放大到 880×560，单位改为卡面按钮（和场上/手牌同一套视觉），字号全面加大。
	screen.damage_panel = screen._panel(screen._gcx(880.0), (screen.DESIGN_H - 560.0) * 0.5,
		880, 560, screen.C_GOLD, true)
	screen.damage_panel.visible = false
	screen.damage_panel.z_index = 180
	var dmgv = VBoxContainer.new()
	dmgv.add_theme_constant_override("separation", 12)
	screen.damage_panel.add_child(dmgv)
	screen.damage_title = screen._label("战斗伤害分配", 26, screen.C_GOLD_HI)
	screen.damage_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dmgv.add_child(screen.damage_title)
	screen.damage_hint = screen._label("", 15, screen.C_MUTED)
	screen.damage_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	screen.damage_hint.custom_minimum_size = Vector2(840, 52)
	dmgv.add_child(screen.damage_hint)
	var dbar = HBoxContainer.new()
	dbar.add_theme_constant_override("separation", 0)
	dbar.custom_minimum_size = Vector2(840, 26)
	dmgv.add_child(dbar)
	screen.damage_bar_atk = ColorRect.new()
	screen.damage_bar_atk.color = Color(0.86, 0.15, 0.16, 0.95)
	screen.damage_bar_atk.custom_minimum_size = Vector2(10, 26)
	screen.damage_bar_atk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dbar.add_child(screen.damage_bar_atk)
	screen.damage_bar_def = ColorRect.new()
	screen.damage_bar_def.color = Color(0.14, 0.45, 0.92, 0.95)
	screen.damage_bar_def.custom_minimum_size = Vector2(10, 26)
	screen.damage_bar_def.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dbar.add_child(screen.damage_bar_def)
	screen.damage_bar_lbl = screen._label("", 16, screen.C_TEXT)
	screen.damage_bar_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dmgv.add_child(screen.damage_bar_lbl)
	screen.damage_order_lbl = screen._label("", 15, screen.C_GOLD)
	screen.damage_order_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dmgv.add_child(screen.damage_order_lbl)
	screen.damage_box = GridContainer.new()
	screen.damage_box.columns = 5
	screen.damage_box.add_theme_constant_override("h_separation", 12)
	screen.damage_box.add_theme_constant_override("v_separation", 12)
	# 单位超过 5 名会换第二行：原版固定面板把底部按钮挤出可视区。
	# 改为纵向滚动区吃掉剩余空间，确认/自动分配按钮始终留在底部。
	var damage_scroll = ScrollContainer.new()
	damage_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	damage_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	damage_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	damage_scroll.add_child(screen.damage_box)
	dmgv.add_child(damage_scroll)
	var dbtns = HBoxContainer.new()
	dbtns.alignment = BoxContainer.ALIGNMENT_CENTER
	dbtns.add_theme_constant_override("separation", 16)
	dmgv.add_child(dbtns)
	screen.damage_auto_btn = screen._btn("自动分配", Callable(screen, "_damage_auto_pressed"), 180, screen.DIALOG_BTN_H)
	dbtns.add_child(screen.damage_auto_btn)
	screen.damage_confirm_btn = screen._btn("确认分配", Callable(screen, "_damage_confirm_pressed"), 200, screen.DIALOG_BTN_H, true)
	dbtns.add_child(screen.damage_confirm_btn)

	# AI 展示窗：虚空遁地兽传奇展示牌库顶 2 张（只读展示，不接操作）
	screen.ai_reveal_panel = screen._panel(screen._gcx(430.0), (screen.DESIGN_H - 306.0) * 0.5,
		430, 306, screen.C_GOLD, true)
	screen.ai_reveal_panel.visible = false
	screen.ai_reveal_panel.z_index = 105
	var arv = VBoxContainer.new()
	arv.add_theme_constant_override("separation", 8)
	screen.ai_reveal_panel.add_child(arv)
	screen.ai_reveal_title = screen._label("", 16, screen.C_GOLD)
	screen.ai_reveal_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	arv.add_child(screen.ai_reveal_title)
	screen.ai_reveal_box = HBoxContainer.new()
	screen.ai_reveal_box.alignment = BoxContainer.ALIGNMENT_CENTER
	screen.ai_reveal_box.add_theme_constant_override("separation", 14)
	screen.ai_reveal_box.custom_minimum_size = Vector2(0, 196)
	arv.add_child(screen.ai_reveal_box)
	screen.ai_reveal_hint = screen._label("", 12, screen.C_TEXT)
	screen.ai_reveal_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	screen.ai_reveal_hint.custom_minimum_size = Vector2(380, 42)
	screen.ai_reveal_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	arv.add_child(screen.ai_reveal_hint)
	screen.ai_reveal_timer = Timer.new()
	screen.ai_reveal_timer.one_shot = true
	screen.ai_reveal_timer.timeout.connect(screen._on_ai_reveal_timeout)
	screen.add_child(screen.ai_reveal_timer)

	# 急速确认浮层：打出带 [急速] 的单位时由你决定是否支付额外法力。
	screen.haste_panel = screen._panel(screen._gcx(560.0), (screen.DESIGN_H - 250.0) * 0.5,
		560, 250, screen.C_GOLD, true)
	screen.haste_panel.visible = false
	screen.haste_panel.z_index = 100
	var hv = VBoxContainer.new()
	hv.add_theme_constant_override("separation", 10)
	screen.haste_panel.add_child(hv)
	screen.haste_title = screen._label("急速 · 是否支付额外费用？", 18, screen.C_GOLD)
	hv.add_child(screen.haste_title)
	screen.haste_hint = screen._label("", 11, screen.C_MUTED)
	screen.haste_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	screen.haste_hint.custom_minimum_size = Vector2(0, 96)
	hv.add_child(screen.haste_hint)
	var hb = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hv.add_child(hb)
	screen.haste_pay_btn = screen._btn("支付 1 法力 · 活跃进场",
		Callable(screen, "_haste_choice").bind(true), 190, screen.DIALOG_BTN_H, true)
	hb.add_child(screen.haste_pay_btn)
	screen.haste_skip_btn = screen._btn("不支付 · 休眠进场",
		Callable(screen, "_haste_choice").bind(false), 170, screen.DIALOG_BTN_H)
	hb.add_child(screen.haste_skip_btn)
	hb.add_child(screen._btn("取消", Callable(screen, "_cancel_haste"), 90, screen.DIALOG_BTN_H))

	# [回响] 确认浮层：屏幕中心选择「支付回响 / 普通施放」。
	screen.echo_choice_panel = screen._panel(screen._gcx(560.0), (screen.DESIGN_H - 230.0) * 0.5,
		560, 230, screen.C_GOLD, true)
	screen.echo_choice_panel.visible = false
	screen.echo_choice_panel.z_index = 100
	var ev2 = VBoxContainer.new()
	ev2.add_theme_constant_override("separation", 10)
	screen.echo_choice_panel.add_child(ev2)
	ev2.add_child(screen._label("回响 · 是否支付额外费用？", 18, screen.C_GOLD))
	screen.echo_choice_hint = screen._label("", 11, screen.C_MUTED)
	screen.echo_choice_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	screen.echo_choice_hint.custom_minimum_size = Vector2(0, 84)
	ev2.add_child(screen.echo_choice_hint)
	var ehb = HBoxContainer.new()
	ehb.add_theme_constant_override("separation", 10)
	ehb.alignment = BoxContainer.ALIGNMENT_CENTER
	ev2.add_child(ehb)
	screen.echo_choice_pay_btn = screen._btn("支付回响 · 效果结算两次",
		Callable(screen, "_echo_choice").bind(true), 235, screen.DIALOG_BTN_H, true)
	ehb.add_child(screen.echo_choice_pay_btn)
	ehb.add_child(screen._btn("普通施放", Callable(screen, "_echo_choice").bind(false), 140, screen.DIALOG_BTN_H))
	ehb.add_child(screen._btn("取消", Callable(screen, "_cancel_echo_choice"), 90, screen.DIALOG_BTN_H))

	# 多目标「只打已选」浮层：屏幕上方居中，不遮棋盘（面板穿透，只有按钮吃点击）。
	# 按钮统一 52（原 32）多占 20px，86→108 防两行内容被撑出面板。
	screen.multi_pick_panel = screen._panel(screen._gcx(620.0), (screen.DESIGN_H - 108.0) * 0.5,
		620, 108, screen.C_GOLD, true)
	screen.multi_pick_panel.visible = false
	screen.multi_pick_panel.z_index = 99
	screen.multi_pick_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mpv = VBoxContainer.new()
	mpv.add_theme_constant_override("separation", 6)
	mpv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.multi_pick_panel.add_child(mpv)
	screen.multi_pick_label = screen._label("", 13, screen.C_TEXT)
	screen.multi_pick_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	screen.multi_pick_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mpv.add_child(screen.multi_pick_label)
	var mph = HBoxContainer.new()
	mph.add_theme_constant_override("separation", 12)
	mph.alignment = BoxContainer.ALIGNMENT_CENTER
	mph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mpv.add_child(mph)
	screen.multi_pick_finish_btn = screen._btn("完成选择", Callable(screen, "_finish_pick_pressed"), 190, screen.DIALOG_BTN_H, true)
	mph.add_child(screen.multi_pick_finish_btn)
	screen.multi_pick_cancel_btn = screen._btn("取消选择", Callable(screen, "_cancel_pending_pressed"), 140, screen.DIALOG_BTN_H)
	mph.add_child(screen.multi_pick_cancel_btn)

	# 刀锋舞者可选费用浮层：「是否支付 [A] 让该单位活跃？」
	# 与急速同尺寸同排布（560×250，居中于游戏区），选项只有付 / 不付。
	screen.blade_panel = screen._panel(screen._gcx(560.0), (screen.DESIGN_H - 250.0) * 0.5,
		560, 250, screen.C_GOLD, true)
	screen.blade_panel.visible = false
	screen.blade_panel.z_index = 100
	var bv = VBoxContainer.new()
	bv.add_theme_constant_override("separation", 10)
	screen.blade_panel.add_child(bv)
	bv.add_child(screen._label("刀锋舞者 · 是否支付 [A]？", 18, screen.C_GOLD))
	screen.blade_hint = screen._label("", 11, screen.C_MUTED)
	screen.blade_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	screen.blade_hint.custom_minimum_size = Vector2(0, 96)
	bv.add_child(screen.blade_hint)
	var bb = HBoxContainer.new()
	bb.add_theme_constant_override("separation", 10)
	bb.alignment = BoxContainer.ALIGNMENT_CENTER
	bv.add_child(bb)
	var blade_pay_btn: Variant = screen._btn("支付 [A] · 传奇休眠 · 该单位活跃",
		Callable(screen, "_blade_choice").bind(true), 280, screen.DIALOG_BTN_H, true)
	screen._apply_power_icon_to_button(blade_pay_btn, "any")
	bb.add_child(blade_pay_btn)
	bb.add_child(screen._btn("不支付 · 保持休眠",
		Callable(screen, "_blade_choice").bind(false), 160, screen.DIALOG_BTN_H))

	# 腕豪可选替换浮层：拥有 [增益] 的单位将被摧毁 → 回收 1 枚符文 + 传奇休眠，改为召回基地。
	# 与刀锋舞者浮层同尺寸同排布，避免两套确认窗观感不一致。
	screen.wrist_panel = screen._panel(screen._gcx(560.0), (screen.DESIGN_H - 250.0) * 0.5,
		560, 250, screen.C_GOLD, true)
	screen.wrist_panel.visible = false
	screen.wrist_panel.z_index = 100
	var wv2 = VBoxContainer.new()
	wv2.add_theme_constant_override("separation", 10)
	screen.wrist_panel.add_child(wv2)
	wv2.add_child(screen._label("腕豪 · 是否召回被摧毁的单位？", 18, screen.C_GOLD))
	screen.wrist_hint = screen._label("", 11, screen.C_MUTED)
	screen.wrist_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	screen.wrist_hint.custom_minimum_size = Vector2(0, 96)
	wv2.add_child(screen.wrist_hint)
	var wb = HBoxContainer.new()
	wb.add_theme_constant_override("separation", 10)
	wb.alignment = BoxContainer.ALIGNMENT_CENTER
	wv2.add_child(wb)
	var wrist_pay_btn: Variant = screen._btn("回收 1 枚符文 · 传奇休眠 · 召回基地",
		Callable(screen, "_wrist_choice").bind(true), 310, screen.DIALOG_BTN_H, true)
	screen._apply_power_icon_to_button(wrist_pay_btn, "any", false)
	wb.add_child(wrist_pay_btn)
	wb.add_child(screen._btn("不发动 · 单位被摧毁",
		Callable(screen, "_wrist_choice").bind(false), 170, screen.DIALOG_BTN_H))

	# 红铁男替死：将被摧毁 → 可改为摧毁一名友方单位，移除伤害、休眠召回。
	screen.morde_panel = screen._panel(screen._gcx(560.0), (screen.DESIGN_H - 250.0) * 0.5,
		560, 250, screen.C_GOLD, true)
	screen.morde_panel.visible = false
	screen.morde_panel.z_index = 100
	var mv3 = VBoxContainer.new()
	mv3.add_theme_constant_override("separation", 10)
	screen.morde_panel.add_child(mv3)
	mv3.add_child(screen._label("莫德凯撒 · 是否发动替死？", 18, screen.C_GOLD))
	screen.morde_hint = screen._label("", 11, screen.C_MUTED)
	screen.morde_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	screen.morde_hint.custom_minimum_size = Vector2(0, 96)
	mv3.add_child(screen.morde_hint)
	var mb3 = HBoxContainer.new()
	mb3.add_theme_constant_override("separation", 10)
	mb3.alignment = BoxContainer.ALIGNMENT_CENTER
	mv3.add_child(mb3)
	mb3.add_child(screen._btn("发动 · 选择替死友方",
		Callable(screen, "_morde_choice").bind(true), 260, screen.DIALOG_BTN_H, true))
	mb3.add_child(screen._btn("不发动 · 铁男被摧毁",
		Callable(screen, "_morde_choice").bind(false), 240, screen.DIALOG_BTN_H))

	# 反制反应窗：列出对手刚打出的法术与你可用的 [反应] 反制牌。
	screen.counter_panel = screen._panel(screen._gcx(640.0), (screen.DESIGN_H - 360.0) * 0.5,
		640, 360, screen.C_GOLD, true)
	screen.counter_panel.visible = false
	screen.counter_panel.z_index = 100
	var cv = VBoxContainer.new()
	cv.add_theme_constant_override("separation", 10)
	screen.counter_panel.add_child(cv)
	screen.counter_title = screen._label("对手打出了法术", 18, screen.C_GOLD)
	cv.add_child(screen.counter_title)
	screen.counter_hint = screen._label("", 11, screen.C_MUTED)
	screen.counter_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	screen.counter_hint.custom_minimum_size = Vector2(0, 70)
	cv.add_child(screen.counter_hint)
	screen.counter_box = VBoxContainer.new()
	screen.counter_box.add_theme_constant_override("separation", 6)
	cv.add_child(screen.counter_box)

	# 结算呈现浮层：战斗击杀 / 炸弹击杀 / 回响。三者的共同点是「结算已经发生，
	# 但玩家不看战报就完全不知道」，所以统一成必须点确认才继续的一刻。
	# 维护者 2026-11-21：这是玩家每场战斗必看的焦点窗，从 680×386 放大到 780×500，
	# 金边 C_GOLD 走 sb_modal()（自带进场动效 + 悬浮投影），字号/卡图全面加大。
	# 确认按钮统一 52（原 44）多占 8px，500→516 防卡图行 + 按钮被撑出面板。
	screen.fx_panel = screen._panel(screen._gcx(780.0), (screen.DESIGN_H - 516.0) * 0.5,
		780, 516, screen.C_GOLD, true)
	screen.fx_panel.visible = false
	screen.fx_panel.z_index = 100
	var fv = VBoxContainer.new()
	fv.add_theme_constant_override("separation", 14)
	screen.fx_panel.add_child(fv)
	screen.fx_title = screen._label("", 27, screen.C_GOLD_HI)
	screen.fx_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fv.add_child(screen.fx_title)
	screen.fx_body = RichTextLabel.new()
	screen.fx_body.bbcode_enabled = true
	screen.fx_body.scroll_active = false
	screen.fx_body.custom_minimum_size = Vector2(720, 130)
	screen.fx_body.add_theme_color_override("default_color", screen.C_TEXT)
	screen.fx_body.add_theme_font_size_override("normal_font_size", screen.DisplayFit.ui_font(16))
	screen.fx_body.add_theme_constant_override("line_separation", 8)
	fv.add_child(screen.fx_body)
	screen.fx_box = HBoxContainer.new()
	screen.fx_box.alignment = BoxContainer.ALIGNMENT_CENTER
	screen.fx_box.add_theme_constant_override("separation", 14)
	screen.fx_box.custom_minimum_size = Vector2(0, 232)
	fv.add_child(screen.fx_box)
	var fb = HBoxContainer.new()
	fb.alignment = BoxContainer.ALIGNMENT_CENTER
	fv.add_child(fb)
	fb.add_child(screen._btn("确认 · 继续", Callable(screen, "_fx_confirm"), 220, screen.DIALOG_BTN_H, true))

	# 战场脉冲框：罩住发生击杀的那处战场，一眼知道「哪儿打起来了」。
	# z_index 95 高于遮罩（90）→ 背景被压暗时这圈红边仍然亮着。
	screen.fx_glow = Panel.new()
	screen.fx_glow.visible = false
	screen.fx_glow.z_index = 95
	screen.fx_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.fx_glow.add_theme_stylebox_override("panel",
		screen._sb(Color(1.0, 0.30, 0.26, 0.0), Color(1.0, 0.32, 0.28, 0.95), 3, 10))
	screen.add_child(screen.fx_glow)
	# 固定高度、内容不撑满的浮层统一居中；滚动/填充型浮层不在此列。
	for p: Control in [screen.mulligan_panel, screen.discard_panel, screen.peek_panel, screen.pick_panel,
			screen.damage_panel, screen.ai_reveal_panel, screen.haste_panel, screen.echo_choice_panel,
			screen.multi_pick_panel, screen.blade_panel, screen.wrist_panel, screen.morde_panel, screen.counter_panel]:
		screen._center_panel_content(p)
	screen._build_target_picker()


## 任一浮层可见时显示遮罩
## 指向选择弹窗：默认开启（AppState.target_picker）。
## 点战场/单位后不再要求精确命中，而是列出全部合法目标按钮。
