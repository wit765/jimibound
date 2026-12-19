extends RefCounted
## BattleScreenHand（从 BattleSim 拆分，2026-12-10）。
## 只含无状态静态函数；通过首参 sim 访问 BattleSim 状态，避免反向 preload 循环。
## 由 tools/split_module.py 自动搬移；行为保持靠 sim_smoke 逐字节门禁。

static func _build_hand_bar(screen: Variant) -> void:
	# 去框：手牌区只需要一块底色承托扇形卡，描边只是多余的分界线（与右栏同口径）
	var hp: Variant = screen._flat_panel(screen.HAND_X, screen.HAND_Y, screen._hand_band_w(), screen.HAND_H)
	var hm = MarginContainer.new()
	hm.add_theme_constant_override("margin_left", 12)
	hm.add_theme_constant_override("margin_right", 12)
	hm.add_theme_constant_override("margin_top", 6)
	hm.add_theme_constant_override("margin_bottom", 6)
	hp.add_child(hm)
	var hv = VBoxContainer.new()
	hv.add_theme_constant_override("separation", 2)
	hm.add_child(hv)
	# 装备条：只在场上（或装备区）有装备时出现，横向排在手牌上方
	screen.gear_row = HBoxContainer.new()
	screen.gear_row.add_theme_constant_override("separation", 6)
	screen.gear_row.visible = false
	screen.gear_row.clip_contents = true
	hv.add_child(screen.gear_row)
	screen.gear_row.add_child(screen._label("装备区", 10, screen.C_GOLD))
	# 2026-12-02 维护者：装备像单位一样叠放。容器由 HBoxContainer 改成普通 Control，
	# 卡面用固定尺寸 + 重叠步进手动定位（见 _render_hud），不再按件数收窄成一排细条。
	screen.gear_box = Control.new()
	# 容器本身不能吃点击：装备区正好覆盖基地落点框的右半段，空容器的默认 STOP
	# 会让「点框内区域却打不出」——点穿到下面的 base_zone 按钮。子装备卡仍各自吃点击。
	screen.gear_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.gear_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	screen.gear_row.add_child(screen.gear_box)
	# 敌方装备独立容器（稍后 reparent 到敌方基地带）
	screen.foe_gear_box = Control.new()
	screen.foe_gear_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.foe_gear_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	screen.hint_label = screen._label("", 12, screen.C_TEXT)
	screen.hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	screen.hint_label.clip_contents = true
	screen.hint_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hv.add_child(screen.hint_label)
	# 扇形手牌容器：高度 = 卡高 + 扇面两侧的下沉余量（见 HAND_FAN_DROP）
	screen.hand_box = Control.new()
	screen.hand_box.custom_minimum_size = Vector2(0, screen._hand_card_size().y + screen.HAND_FAN_DROP)
	screen.hand_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	screen.hand_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hv.add_child(screen.hand_box)




static func _make_hand_card(screen: Variant, cid: String, idx: int, interactive: bool, cb: Callable = Callable(),
		big: bool = false) -> Button:
	var c: Dictionary = screen.sim.cards.get(cid, {})
	var card_sz: Variant = screen._hand_card_size()
	var w = 176.0 if big else card_sz.x
	var h = 242.0 if big else card_sz.y
	var b = Button.new()
	b.custom_minimum_size = Vector2(w, h)
	b.clip_contents = true
	b.focus_mode = Control.FOCUS_NONE
	b.icon = screen._tex_big(cid) if big else screen._tex(cid)
	b.expand_icon = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var hs: Variant = screen._sb(Color(0.07, 0.12, 0.20, 0.72), Color(0.64, 0.78, 0.95, 0.35), 1, 8)
	hs.shadow_color = Color(0, 0, 0, 0.38)
	hs.shadow_size = 6
	hs.shadow_offset = Vector2(0, 3)
	b.add_theme_stylebox_override("normal", hs)
	b.add_theme_stylebox_override("hover", screen._sb(Color(0.10, 0.18, 0.30, 0.72), screen.C_GOLD, 2, 8))
	# 悬停：牌从扇面上「立起来」＋抬起放大（纯渲染层变换，不参与布局，不会挤动邻居）。
	# 枢轴放在底边中心，跟扇形旋转的枢轴一致，立起来时不会左右乱窜。
	b.pivot_offset = Vector2(w * 0.5, h)
	b.mouse_entered.connect(func() -> void:
		# 设置「界面动效」关闭：悬停直接到位，不做补间。
		if not screen.AppState.fx_ui_motion_on():
			b.scale = Vector2(1.08, 1.08)
			if b.has_meta("fan_rot"):
				b.rotation = 0.0
				b.position.y = float(b.get_meta("fan_y")) - 8.0
			b.z_index = 30
			return
		var tw = b.create_tween()
		tw.set_parallel(true)
		tw.tween_property(b, "scale", Vector2(1.08, 1.08), 0.12) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		if b.has_meta("fan_rot"):
			tw.tween_property(b, "rotation", 0.0, 0.10) \
				.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			tw.tween_property(b, "position:y", float(b.get_meta("fan_y")) - 8.0, 0.12) \
				.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		b.z_index = 30)
	b.mouse_exited.connect(func() -> void:
		# 设置「界面动效」关闭：直接复位，不做补间。
		if not screen.AppState.fx_ui_motion_on():
			b.scale = Vector2.ONE
			if b.has_meta("fan_rot"):
				b.rotation = float(b.get_meta("fan_rot"))
				b.position.y = float(b.get_meta("fan_y"))
			b.z_index = int(b.get_meta("fan_z", 0))
			return
		var tw = b.create_tween()
		tw.set_parallel(true)
		tw.tween_property(b, "scale", Vector2.ONE, 0.14)
		if b.has_meta("fan_rot"):
			tw.tween_property(b, "rotation", float(b.get_meta("fan_rot")), 0.14)
			tw.tween_property(b, "position:y", float(b.get_meta("fan_y")), 0.14)
		b.z_index = int(b.get_meta("fan_z", 0)))
	if cb.is_valid():
		b.pressed.connect(cb)
	elif interactive:
		b.pressed.connect(screen._on_hand.bind(idx))
		# 拖曳模式：Button 只负责「按下」，移动与松手由 BattleScreen._input 全局跟踪。
		b.gui_input.connect(screen._on_hand_card_input.bind(idx, cid))
	else:
		b.pressed.connect(screen._on_mulligan_card.bind(idx))
	var cost = Label.new()
	cost.text = str(int(c.get("energy", 0)))
	cost.position = Vector2(-3, -3)
	cost.size = Vector2(28, 28)
	cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cost.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cost.add_theme_font_size_override("font_size", 15)
	cost.add_theme_color_override("font_color", Color(0.05, 0.08, 0.14))
	cost.add_theme_stylebox_override("normal", screen._sb(screen.C_GOLD, Color(0.04, 0.06, 0.10), 1, 13))
	cost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(cost)

	# 领域只进 tooltip：卡面本身已有领域色名条，额外叠点/色带都是冗余信息。
	# （维护者 2026-11-21：卡面上的领域标记「毫无意义」，取消。）
	var dom_txt = ""
	for d in (c.get("domains", []) as Array):
		var dd = String(d)
		if dd == "colorless" or dd == "":
			continue
		if dom_txt != "":
			dom_txt += " + "
		dom_txt += screen.sim.domain_label(dd)

	# 符能费用只进 tooltip，不再画 ◆N 角标（维护者 2026-12-08）。
	var pw = int(c.get("power", 0))
	var pw_txt = ""
	if pw > 0:
		var pd = String(c.get("power_domain", ""))
		pw_txt = "\n符能 %d：需回收 %d 枚%s符文放回符文牌库" % [pw, pw, screen.sim.domain_label(pd)]

	# 卡型角标（VEN）：法术 / 装备 / 单位 用不同字形与颜色区分。
	# 官方规则里三类卡的打出方式完全不同（法术即结算、装备进装备区、单位落场），
	# 玩家必须一眼看出这张牌该怎么打。
	var ctype = String(c.get("card_type", "Unit"))
	if ctype != "Unit":
		var tb = Label.new()
		tb.text = {"Spell": "术", "Gear": "装"}.get(ctype, "卡")
		tb.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		tb.offset_left = -26.0
		tb.offset_top = 3.0
		tb.offset_right = -3.0
		tb.offset_bottom = 25.0
		tb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		tb.add_theme_font_size_override("font_size", 11)
		var tcol = Color(0.62, 0.86, 0.72) if ctype == "Spell" else Color(0.92, 0.78, 0.52)
		tb.add_theme_color_override("font_color", Color(0.04, 0.06, 0.10))
		tb.add_theme_stylebox_override("normal", screen._badge(tcol, 6, 3))
		tb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(tb)

	var dom_show: String = dom_txt if dom_txt != "" else "无色"
	# 悬浮提示用官方原文（desc）。旧版取的是数据里的 impl 字段，那批文案停在早期
	# 「技能文本未实现」，39 张效果全接完后仍显示未实现，属于错误信息。
	var body: String = String(c.get("desc", c.get("description", ""))).strip_edges()
	if body == "":
		body = String(c.get("impl", ""))
	var is_sp = (c.get("types", []) as Array).has("Spell")
	var stat_line = ""
	if is_sp:
		stat_line = "法术 · 费用 %d（横置任意符文）" % int(c.get("energy", 0))
	else:
		stat_line = "费用 %d · 战力 %d · 移速 %d" % [
			int(c.get("energy", 0)), int(c.get("might", 0)), int(c.get("move", 1))]
	# 时机许可徽章：[反应]（任意时机·可插队，先结算）/[迅捷]（任意时机·仅链头，最后结算）
	var tf: Dictionary = screen.sim._timing_flags(cid)
	var timing_txt = ""
	var is_reaction = bool(tf.get("reaction", false))
	var is_quick = bool(tf.get("quick", false))
	if is_reaction:
		timing_txt = "[反应] 任意时机；链上可一直插队 → 后发先至，先结算"
	elif is_quick:
		timing_txt = "[迅捷] 你的回合/法术对决/对手回合均可打出；但只能占链头（链非空时无法插队）→ 最后结算"
	if timing_txt != "":
		var tmb = Label.new()
		tmb.text = "[反应]" if is_reaction else "[迅捷]"
		tmb.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		tmb.offset_left = 3.0
		tmb.offset_top = -22.0
		tmb.offset_right = 56.0
		tmb.offset_bottom = -3.0
		tmb.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		tmb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		tmb.add_theme_font_size_override("font_size", 11)
		var tmcol = Color(0.95, 0.45, 0.45) if is_reaction else Color(0.45, 0.72, 0.95)
		tmb.add_theme_color_override("font_color", Color(0.04, 0.06, 0.10))
		tmb.add_theme_stylebox_override("normal", screen._sb(tmcol, Color(0.04, 0.06, 0.10), 1, 4))
		tmb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(tmb)
	b.tooltip_text = screen.UiText.wrap_tip("%s · %s\n%s%s%s\n%s" % [
		String(c.get("name", cid)), dom_show, stat_line, pw_txt,
		("\n" + timing_txt if timing_txt != "" else ""), body])
	return b


# ---------- 浮层：规则 / 战报 / 胜利 / 调度 ----------

