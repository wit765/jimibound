extends Control
## 专用服务器控制台（桌面窗口）。
##
## 与 tools/dedicated_server.gd（无头）共用 MatchServer.gd：
##   · 监听 WebSocket，显示双方座位 / 卡组 / 准备状态；
##   · 玩家进入对局场景后点「我已准备」，双方都准备才开局；
##   · 终局后可双方投票重赛，或由控制台「立即重赛」；
##   · 实时日志、地址复制、战报目录直达。
##
## 视觉沿用大厅/对局的墨玉主题：主题背景 + 金色装帧 + E1/E3 面板。
## 启动：双击 tools/start_server.bat，或
##   Godot --path . res://scenes/ServerConsole.tscn

const ManagerScript := preload("res://scripts/TableManager.gd")
const DisplayFit := preload("res://scripts/DisplayFit.gd")
const AppState := preload("res://scripts/AppState.gd")

const C_GOLD := Color(0.90, 0.76, 0.42)
const C_GOLD_HI := Color(1.0, 0.95, 0.80)
const C_TEXT := Color(0.93, 0.95, 0.98)
const C_MUTED := Color(0.68, 0.77, 0.90)
const C_DIM := Color(0.46, 0.55, 0.68)
const C_P1 := Color(0.48, 0.74, 1.0)
const C_P2 := Color(1.0, 0.56, 0.50)
const C_OK := Color(0.52, 0.86, 0.66)
const C_WARN := Color(0.98, 0.73, 0.36)
const C_BAD := Color(0.94, 0.45, 0.44)

var net: Node = null
var manager: Node = null
var _running := false
var _selected_table := "1"
var _table_count_edit: LineEdit
var _table_tabs: HBoxContainer
var _tab_buttons: Dictionary = {}
var _log_lines: Array = []
var _font_bold: Font = null

# 顶部
var _status_pill: PanelContainer
var _status_dot: Label
var _status_text: Label
var _addr_label: Label
var _port_edit: LineEdit
var _toggle_btn: Button
var _copy_addr_btn: Button

# 对局
var _seats: Array = []
var _score_p1: Label
var _score_p2: Label
var _phase_pill: PanelContainer
var _phase_text: Label
var _turn_label: Label
var _meta_label: Label
var _action_hint: Label
var _force_start_btn: Button
var _force_rematch_btn: Button
var _reset_ready_btn: Button
var _reset_table_btn: Button

# 日志
var _log_rt: RichTextLabel
var _tick: Timer


func _ready() -> void:
	AppState.load_settings()
	_apply_theme()
	DisplayServer.window_set_title("基米战场 · 专用服务器")
	var win := get_window()
	win.min_size = Vector2i(1160, 720)
	win.size = Vector2i(1480, 860)
	var scr := DisplayServer.screen_get_size()
	win.position = Vector2i(maxi(0, (scr.x - win.size.x) / 2), maxi(0, (scr.y - win.size.y) / 2))
	get_viewport().size_changed.connect(queue_redraw)
	net = get_node_or_null("/root/NetMatch")
	_build_ui()
	_tick = Timer.new()
	_tick.wait_time = 0.25
	_tick.autostart = true
	_tick.timeout.connect(_refresh_view)
	add_child(_tick)
	# 启动即监听，保持和无头服务器的使用习惯一致；端口可在停止后改。
	_start_server()


func _apply_theme() -> void:
	var fonts: Array = UISkin.load_ui_fonts()
	var regular: Font = (fonts[0] as Font) if fonts.size() > 0 else null
	if fonts.size() >= 2:
		_font_bold = fonts[1] as Font
	UISkin.apply_control_theme(self, regular)


# ---------------------------------------------------------------- 背景

func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var themed: Texture2D = AppState.theme_bg_texture()
	if themed != null:
		draw_texture_rect(themed, r, false)
		draw_rect(r, Color(0.015, 0.030, 0.055, 0.62))
	else:
		var steps := 64
		for i in range(steps):
			var t := float(i) / float(steps - 1)
			var a := Color(0.035, 0.060, 0.110)
			var b := Color(0.070, 0.112, 0.185)
			var c := Color(0.048, 0.085, 0.145)
			var col := a.lerp(b, t / 0.55) if t < 0.55 else b.lerp(c, (t - 0.55) / 0.45)
			draw_rect(Rect2(0, r.size.y * t, r.size.x, r.size.y / float(steps) + 1.0), col)
		var glow: Texture2D = UISkin.tex("bg_glow")
		var lc := Vector2(r.size.x * 0.52, r.size.y * 0.38)
		draw_texture_rect(glow, Rect2(lc - Vector2(1000, 1000), Vector2(2000, 2000)),
			false, Color(0.34, 0.47, 0.74, 0.34))
	# 顶部/底部压暗，给文字与面板让出对比度。
	draw_rect(Rect2(0, 0, r.size.x, 124), Color(0.006, 0.014, 0.028, 0.78))
	draw_rect(Rect2(0, r.size.y - 58, r.size.x, 58), Color(0.006, 0.014, 0.028, 0.78))
	draw_line(Vector2(34, 112), Vector2(r.size.x - 34, 112),
		Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, 0.22), 1.0)
	draw_line(Vector2(34, r.size.y - 24), Vector2(r.size.x - 34, r.size.y - 24),
		Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, 0.16), 1.0)


# ---------------------------------------------------------------- 构建 UI

func _build_ui() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 34)
	margin.add_theme_constant_override("margin_right", 34)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 18)
	add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 16)
	margin.add_child(col)

	col.add_child(_build_header())
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 18)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(body)
	body.add_child(_build_left_column())
	body.add_child(_build_log_panel())
	col.add_child(_build_footer())


func _build_header() -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 18)
	h.size_flags_vertical = Control.SIZE_SHRINK_BEGIN

	# 品牌：猫头图标 + 标题。
	var logo := PanelContainer.new()
	logo.custom_minimum_size = Vector2(66, 66)
	var logo_sb := StyleBoxFlat.new()
	logo_sb.bg_color = Color(0.055, 0.085, 0.140, 0.92)
	logo_sb.border_color = Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, 0.55)
	logo_sb.set_border_width_all(1)
	logo_sb.set_corner_radius_all(14)
	logo_sb.content_margin_left = 6
	logo_sb.content_margin_right = 6
	logo_sb.content_margin_top = 6
	logo_sb.content_margin_bottom = 6
	logo.add_theme_stylebox_override("panel", logo_sb)
	var icon := TextureRect.new()
	icon.texture = preload("res://icons/icon_192.png")
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	logo.add_child(icon)
	h.add_child(logo)

	var brand := VBoxContainer.new()
	brand.add_theme_constant_override("separation", 0)
	brand.alignment = BoxContainer.ALIGNMENT_CENTER
	brand.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(brand)
	var t := _label("基米战场", 31, C_GOLD_HI)
	if _font_bold != null:
		t.add_theme_font_override("font", _font_bold)
	brand.add_child(t)
	brand.add_child(_label("专用服务器  ·  DEDICATED SERVER", 13, C_MUTED))

	# 运行状态。
	var status := PanelContainer.new()
	_status_pill = status
	status.custom_minimum_size = Vector2(138, 44)
	var st_sb := StyleBoxFlat.new()
	st_sb.bg_color = Color(0.05, 0.09, 0.08, 0.85)
	st_sb.border_color = Color(C_OK.r, C_OK.g, C_OK.b, 0.35)
	st_sb.set_border_width_all(1)
	st_sb.set_corner_radius_all(22)
	st_sb.content_margin_left = 16
	st_sb.content_margin_right = 16
	status.add_theme_stylebox_override("panel", st_sb)
	var sh := HBoxContainer.new()
	sh.add_theme_constant_override("separation", 8)
	status.add_child(sh)
	_status_dot = _label("●", 15, C_OK)
	sh.add_child(_status_dot)
	_status_text = _label("运行中", 15, C_TEXT)
	sh.add_child(_status_text)
	h.add_child(status)

	# 桌数。
	var tables_box := PanelContainer.new()
	tables_box.add_theme_stylebox_override("panel", UISkin.sb_inset())
	tables_box.custom_minimum_size = Vector2(102, 44)
	var th := HBoxContainer.new()
	th.add_theme_constant_override("separation", 0)
	tables_box.add_child(th)
	th.add_child(_label("桌数 ", 13, C_MUTED))
	_table_count_edit = LineEdit.new()
	_table_count_edit.text = "4"
	_table_count_edit.max_length = 2
	_table_count_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_table_count_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_table_count_edit.add_theme_font_size_override("font_size", DisplayFit.ui_font(15))
	th.add_child(_table_count_edit)
	h.add_child(tables_box)

	# 端口与启停。
	var port_box := PanelContainer.new()
	port_box.add_theme_stylebox_override("panel", UISkin.sb_inset())
	port_box.custom_minimum_size = Vector2(118, 44)
	var ph := HBoxContainer.new()
	ph.add_theme_constant_override("separation", 0)
	port_box.add_child(ph)
	var pl := _label("端口 ", 13, C_MUTED)
	ph.add_child(pl)
	_port_edit = LineEdit.new()
	_port_edit.text = "28770"
	_port_edit.max_length = 5
	_port_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_port_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_port_edit.add_theme_font_size_override("font_size", DisplayFit.ui_font(15))
	ph.add_child(_port_edit)
	h.add_child(port_box)

	_toggle_btn = _btn("停止服务器", Callable(self, "_toggle_server"), 136, 44, true, "danger")
	h.add_child(_toggle_btn)
	_copy_addr_btn = _btn("复制地址", Callable(self, "_copy_address"), 110, 44)
	h.add_child(_copy_addr_btn)

	# 第二行：地址。给满宽度，避免长地址逐字换行把整个 body 顶出屏幕。
	var wrap := VBoxContainer.new()
	wrap.add_theme_constant_override("separation", 4)
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 18)
	top.add_child(h)
	wrap.add_child(top)
	var addr_row := HBoxContainer.new()
	addr_row.add_theme_constant_override("separation", 10)
	addr_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	addr_row.custom_minimum_size = Vector2(0, 20)
	wrap.add_child(addr_row)
	_addr_label = _label("", 13, C_MUTED)
	_addr_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_addr_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	addr_row.add_child(_addr_label)
	return wrap


func _build_left_column() -> Control:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 16)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_stretch_ratio = 1.55
	col.add_child(_build_table_tabs())
	col.add_child(_build_match_panel())
	col.add_child(_build_control_panel())
	return col


func _build_table_tabs() -> Control:
	var sc := ScrollContainer.new()
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.custom_minimum_size = Vector2(0, 48)
	_table_tabs = HBoxContainer.new()
	_table_tabs.add_theme_constant_override("separation", 8)
	sc.add_child(_table_tabs)
	return sc


func _build_match_panel() -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _solid_sb(
		Color(0.035, 0.055, 0.098, 0.95), Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, 0.50), 18, 22))
	p.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	p.add_child(v)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	v.add_child(head)
	var title := _label("对局中枢", 18, C_GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_phase_pill = PanelContainer.new()
	var pill_sb := StyleBoxFlat.new()
	pill_sb.bg_color = Color(0.10, 0.15, 0.24, 0.90)
	pill_sb.border_color = Color(0.66, 0.80, 1.0, 0.22)
	pill_sb.set_border_width_all(1)
	pill_sb.set_corner_radius_all(16)
	pill_sb.content_margin_left = 14
	pill_sb.content_margin_right = 14
	pill_sb.content_margin_top = 4
	pill_sb.content_margin_bottom = 4
	_phase_pill.add_theme_stylebox_override("panel", pill_sb)
	_phase_text = _label("等待玩家入场", 13, C_MUTED)
	_phase_pill.add_child(_phase_text)
	head.add_child(_phase_pill)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(row)
	row.add_child(_build_seat_column(0))
	row.add_child(_build_score_column())
	row.add_child(_build_seat_column(1))
	return p


func _build_seat_column(side: int) -> Control:
	var accent := C_P1 if side == 0 else C_P2
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _solid_sb(
		Color(0.055, 0.085, 0.140, 0.94), Color(accent.r, accent.g, accent.b, 0.30), 14, 14))
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.add_child(v)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	v.add_child(top)
	var badge := PanelContainer.new()
	badge.custom_minimum_size = Vector2(46, 46)
	var bsb := StyleBoxFlat.new()
	bsb.bg_color = Color(accent.r, accent.g, accent.b, 0.14)
	bsb.border_color = Color(accent.r, accent.g, accent.b, 0.55)
	bsb.set_border_width_all(1)
	bsb.set_corner_radius_all(12)
	badge.add_theme_stylebox_override("panel", bsb)
	var bl := _label("P%d" % (side + 1), 17, accent)
	bl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.add_child(bl)
	top.add_child(badge)

	var names := VBoxContainer.new()
	names.add_theme_constant_override("separation", 0)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(names)
	var pn := _label("玩家 %d" % (side + 1), 20, C_TEXT)
	if _font_bold != null:
		pn.add_theme_font_override("font", _font_bold)
	names.add_child(pn)
	var status := _label("未连接", 13, C_DIM)
	names.add_child(status)

	var line := ColorRect.new()
	line.color = Color(accent.r, accent.g, accent.b, 0.35)
	line.custom_minimum_size = Vector2(0, 2)
	v.add_child(line)

	var deck := _label("卡组：—", 17, C_TEXT)
	deck.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	deck.custom_minimum_size = Vector2(0, 48)
	deck.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	v.add_child(deck)
	var legend := _label("", 13, C_MUTED)
	legend.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(legend)
	var peer := _label("", 12, C_DIM)
	peer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(peer)
	var stats := _label("", 13, C_MUTED)
	stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(stats)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(spacer)
	var ready := _label("未准备", 15, C_WARN)
	ready.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var ready_plate := PanelContainer.new()
	var rsb := StyleBoxFlat.new()
	rsb.bg_color = Color(0.08, 0.12, 0.19, 0.85)
	rsb.border_color = Color(0.66, 0.80, 1.0, 0.14)
	rsb.set_border_width_all(1)
	rsb.set_corner_radius_all(10)
	rsb.content_margin_top = 6
	rsb.content_margin_bottom = 6
	ready_plate.add_theme_stylebox_override("panel", rsb)
	ready_plate.add_child(ready)
	v.add_child(ready_plate)

	_seats.append({
		"status": status, "deck": deck, "legend": legend,
		"peer": peer, "stats": stats, "ready": ready,
		"ready_plate": ready_plate, "accent": accent,
	})
	return card


func _build_score_column() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	v.custom_minimum_size = Vector2(280, 0)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var cap := _label("比分", 13, C_MUTED)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(cap)

	var scores := HBoxContainer.new()
	scores.alignment = BoxContainer.ALIGNMENT_CENTER
	scores.add_theme_constant_override("separation", 16)
	v.add_child(scores)
	_score_p1 = _label("0", 58, C_P1)
	_score_p1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_score_p1.custom_minimum_size = Vector2(82, 0)
	scores.add_child(_score_p1)
	var colon := _label(":", 30, C_DIM)
	colon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	colon.custom_minimum_size = Vector2(18, 0)
	scores.add_child(colon)
	_score_p2 = _label("0", 58, C_P2)
	_score_p2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_score_p2.custom_minimum_size = Vector2(82, 0)
	scores.add_child(_score_p2)

	_turn_label = _label("等待双方准备", 15, C_TEXT)
	_turn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_turn_label)
	_meta_label = _label("", 12, C_DIM)
	_meta_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_meta_label)
	return v


func _build_control_panel() -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _solid_sb(
		Color(0.035, 0.055, 0.098, 0.92), Color(0.66, 0.80, 1.0, 0.18), 14, 16))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	p.add_child(h)
	_action_hint = _label("双方进入对局并点「我已准备」后自动开局。", 13, C_MUTED)
	_action_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_action_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(_action_hint)
	_force_start_btn = _btn("强制开始", Callable(self, "_force_start"), 132, 46, true)
	h.add_child(_force_start_btn)
	_force_rematch_btn = _btn("立即重赛", Callable(self, "_force_rematch"), 132, 46)
	h.add_child(_force_rematch_btn)
	_reset_ready_btn = _btn("取消准备", Callable(self, "_reset_ready"), 116, 46)
	h.add_child(_reset_ready_btn)
	_reset_table_btn = _btn("清空此桌", Callable(self, "_reset_table"), 116, 46, false, "danger")
	h.add_child(_reset_table_btn)
	return p


func _build_log_panel() -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _solid_sb(
		Color(0.028, 0.045, 0.080, 0.95), Color(0.66, 0.80, 1.0, 0.18), 16, 16))
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.size_flags_stretch_ratio = 1.0
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	p.add_child(v)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	v.add_child(head)
	var t := _label("服务器日志", 18, C_GOLD)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	var live := _pill("LIVE", C_OK)
	head.add_child(live)
	head.add_child(_btn("清空", Callable(self, "_clear_log"), 74, 34))
	head.add_child(_btn("战报目录", Callable(self, "_open_reports"), 104, 34))

	var sep := ColorRect.new()
	sep.color = Color(0.66, 0.80, 1.0, 0.12)
	sep.custom_minimum_size = Vector2(0, 1)
	v.add_child(sep)

	_log_rt = RichTextLabel.new()
	_log_rt.bbcode_enabled = true
	_log_rt.scroll_following = true
	_log_rt.selection_enabled = true
	_log_rt.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_rt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_rt.add_theme_font_size_override("normal_font_size", DisplayFit.ui_font(13))
	_log_rt.add_theme_font_size_override("bold_font_size", DisplayFit.ui_font(13))
	_log_rt.add_theme_constant_override("line_separation", 3)
	_log_rt.add_theme_color_override("default_color", Color(0.78, 0.86, 0.97))
	v.add_child(_log_rt)
	return p


func _build_footer() -> Control:
	var h := HBoxContainer.new()
	var l := _label("WebSocket TCP · 多桌托管 · 战报自动落盘  ·  客户端：开始页 →「联机对战」→ 输入地址 →「进入对战」→「我已准备」",
		12, C_DIM)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	var r := _label("基米战场  ·  SERVER CONSOLE", 11, Color(C_GOLD.r, C_GOLD.g, C_GOLD.b, 0.55))
	r.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(r)
	return h


# ---------------------------------------------------------------- 服务器生命周期

func _toggle_server() -> void:
	if _running:
		_stop_server()
	else:
		_start_server()


func _start_server() -> void:
	if net == null:
		_append_log("[console] 网络模块未加载（NetMatch 缺失）")
		return
	var prt := int(_port_edit.text.strip_edges())
	if prt < 1 or prt > 65535:
		_append_log("[console] 端口无效：%s（1–65535）" % _port_edit.text)
		return
	var tcount := int(_table_count_edit.text.strip_edges())
	if tcount < 1 or tcount > 16:
		_append_log("[console] 桌数无效：%s（1–16）" % _table_count_edit.text)
		return
	net.server_table_count = tcount
	if not net.start_server(prt, "ws"):
		_append_log("[console] 启动失败：WebSocket 端口 %d 不可用（被占用 / 防火墙拦截）。" % prt)
		return
	_running = true
	# 每次启动都换一套新的桌子，避免上一局的状态残留。
	if manager != null:
		manager.queue_free()
		manager = null
	manager = ManagerScript.new()
	manager.name = "TableManager"
	add_child(manager)
	manager.log_line.connect(_on_server_log)
	manager.tables_changed.connect(_on_tables_changed)
	manager.setup(net, tcount)
	_selected_table = "1"
	_rebuild_table_tabs()
	_append_log("[console] 已监听 WebSocket TCP %d · %d 桌" % [prt, tcount])
	_port_edit.editable = false
	_table_count_edit.editable = false
	_toggle_btn.text = "停止服务器"
	_toggle_btn.add_theme_color_override("font_color", C_BAD)
	_refresh_view()


func _stop_server() -> void:
	if net != null:
		net.shutdown()
	if manager != null:
		manager.queue_free()
		manager = null
	_running = false
	_append_log("[console] 服务器已停止")
	_port_edit.editable = true
	_table_count_edit.editable = true
	_toggle_btn.text = "启动服务器"
	_toggle_btn.add_theme_color_override("font_color", C_TEXT)
	_rebuild_table_tabs()
	_refresh_view()


func _force_start() -> void:
	if manager == null:
		return
	if not manager.force_start(_selected_table):
		_append_log("[console] 桌 %s 强制开始失败：还有玩家没进入对局场景。" % _selected_table)
	_refresh_view()


func _force_rematch() -> void:
	if manager == null:
		return
	if not manager.force_rematch(_selected_table):
		_append_log("[console] 桌 %s 立即重赛失败：当前没有已结束的对局。" % _selected_table)
	_refresh_view()


func _reset_ready() -> void:
	if manager != null:
		manager.reset_ready(_selected_table)
		_append_log("[console] 桌 %s 已取消双方准备状态" % _selected_table)
	_refresh_view()


func _reset_table() -> void:
	if manager == null:
		return
	manager.reset_table(_selected_table)
	_append_log("[console] 桌 %s 已清空并重新开放" % _selected_table)
	_refresh_view()


# ---------------------------------------------------------------- 刷新

func _refresh_view() -> void:
	if _status_text == null:
		return
	_status_text.text = "运行中" if _running else "已停止"
	var sc := C_OK if _running else C_BAD
	_status_dot.add_theme_color_override("font_color", sc)
	_status_text.add_theme_color_override("font_color", sc)
	if _status_pill != null:
		var ssb := _status_pill.get_theme_stylebox("panel") as StyleBoxFlat
		if ssb != null:
			ssb.bg_color = Color(sc.r, sc.g, sc.b, 0.08)
			ssb.border_color = Color(sc.r, sc.g, sc.b, 0.38)
	if _copy_addr_btn != null:
		_copy_addr_btn.disabled = not _running
	_addr_label.text = _address_text() if _running else "服务器未启动 · 点右上「启动服务器」"
	if _port_edit != null:
		_port_edit.editable = not _running
	if _table_count_edit != null:
		_table_count_edit.editable = not _running
	if manager == null:
		for card in _seats:
			_apply_seat(card, -1, {}, {})
		_score_p1.text = "0"
		_score_p2.text = "0"
		_phase_text.text = "已停止"
		_turn_label.text = "等待服务器启动"
		_meta_label.text = ""
		_action_hint.text = "服务器未启动。"
		_force_start_btn.disabled = true
		_force_rematch_btn.disabled = true
		_reset_ready_btn.disabled = true
		_reset_table_btn.disabled = true
		return
	var states: Array = manager.states()
	if states.is_empty():
		return
	if manager.table(_selected_table) == null:
		_selected_table = String((states[0] as Dictionary).get("table_id", "1"))
	_refresh_table_tabs(states)
	var st: Dictionary = {}
	for s in states:
		if String((s as Dictionary).get("table_id", "")) == _selected_table:
			st = s as Dictionary
			break
	if st.is_empty():
		st = states[0] as Dictionary
	var sides: Array = st.get("sides", [])
	for i in range(_seats.size()):
		var d: Dictionary = sides[i] if i < sides.size() else {}
		_apply_seat(_seats[i], i, d, st)
	_update_match_panel(st)
	_reset_table_btn.disabled = false


func _rebuild_table_tabs() -> void:
	if _table_tabs == null:
		return
	for ch in _table_tabs.get_children():
		ch.queue_free()
	_tab_buttons.clear()
	if manager == null:
		return
	for st in manager.states():
		var tid := String((st as Dictionary).get("table_id", "1"))
		var b := _btn("桌 %s" % tid, Callable(self, "_select_table").bind(tid), 132, 44)
		b.add_theme_font_size_override("font_size", DisplayFit.ui_font(14))
		_table_tabs.add_child(b)
		_tab_buttons[tid] = b
	_refresh_table_tabs(manager.states())


func _refresh_table_tabs(states: Array) -> void:
	if _tab_buttons.size() != states.size():
		_rebuild_table_tabs()
		return
	for st in states:
		var d := st as Dictionary
		var tid := String(d.get("table_id", "1"))
		var b: Button = _tab_buttons.get(tid)
		if b == null:
			continue
		var sel := tid == _selected_table
		var phase := String(d.get("phase", "waiting"))
		var present := _present_count(d)
		var scores: Array = d.get("scores", [0, 0])
		var short := "空桌" if present == 0 else "%d/2 等待" % present
		match phase:
			"lobby":
				short = "%d/2 准备" % present
			"playing":
				short = "%d:%d 对局" % [int(scores[0]), int(scores[1])]
			"ended":
				short = "%d:%d 结束" % [int(scores[0]), int(scores[1])]
			"rematch":
				short = "重赛准备"
		b.text = "桌 %s · %s" % [tid, short]
		UISkin.style_button_variant(b, "selected" if sel else "normal", C_TEXT)
		b.add_theme_font_size_override("font_size", DisplayFit.ui_font(14))


func _present_count(st: Dictionary) -> int:
	var n := 0
	for d in (st.get("sides", []) as Array):
		if bool((d as Dictionary).get("present", false)):
			n += 1
	return n


func _select_table(table_id: String) -> void:
	_selected_table = String(table_id)
	_refresh_view()


func _apply_seat(card: Dictionary, side: int, d: Dictionary, st: Dictionary) -> void:
	var status := card["status"] as Label
	var deck := card["deck"] as Label
	var legend := card["legend"] as Label
	var peer := card["peer"] as Label
	var stats := card["stats"] as Label
	var ready := card["ready"] as Label
	var plate := card["ready_plate"] as PanelContainer
	if side < 0 or d.is_empty():
		status.text = "未连接"
		status.add_theme_color_override("font_color", C_DIM)
		deck.text = "卡组：—"
		legend.text = ""
		peer.text = ""
		stats.text = ""
		ready.text = "—"
		ready.add_theme_color_override("font_color", C_DIM)
		return
	var present := bool(d.get("present", false))
	var loaded := bool(d.get("loaded", false))
	var is_ready := bool(d.get("ready", false))
	var phase := String(st.get("phase", "waiting"))
	if not present:
		status.text = "未连接"
		status.add_theme_color_override("font_color", C_DIM)
	elif phase == "playing":
		status.text = "对局中"
		status.add_theme_color_override("font_color", C_OK)
	elif phase == "ended":
		status.text = "对局已结束"
		status.add_theme_color_override("font_color", C_MUTED)
	elif loaded:
		status.text = "已进入对局"
		status.add_theme_color_override("font_color", C_TEXT)
	else:
		status.text = "已连接 · 等待进入"
		status.add_theme_color_override("font_color", C_MUTED)

	if not present:
		deck.text = "卡组：—"
	else:
		var nm := String(d.get("deck_name", ""))
		if nm == "":
			nm = "卡池预构筑"
		var fmt := "标准" if String(d.get("format", "")) == "normal" else "狂野"
		deck.text = "%s\n%d 张 · %s" % [nm, int(d.get("deck_size", 0)), fmt]
	var extra: Array[String] = []
	if String(d.get("legend_id", "")) != "":
		extra.append("传奇 · %s" % String(d.get("legend_id", "")))
	if String(d.get("hero_id", "")) != "":
		extra.append("英雄 · %s" % String(d.get("hero_id", "")))
	legend.text = "　".join(PackedStringArray(extra))
	var prow: Array[String] = ["side %d" % side]
	if int(d.get("pid", 0)) > 1:
		prow.append("peer %d" % int(d.get("pid", 0)))
	if bool(d.get("rematch_vote", false)):
		prow.append("已投票重赛")
	peer.text = " · ".join(PackedStringArray(prow))
	if phase == "playing" or phase == "ended":
		stats.text = "手牌 %d  ·  牌库 %d" % [
			int(d.get("hand_size", 0)), int(d.get("deck_left", 0))]
	else:
		stats.text = ""

	if phase == "playing" or phase == "ended":
		ready.text = "对局进行中" if phase == "playing" else "等待重赛"
		ready.add_theme_color_override("font_color", C_MUTED)
	elif is_ready:
		ready.text = "已准备 ✓"
		ready.add_theme_color_override("font_color", C_OK)
	elif loaded:
		ready.text = "未准备"
		ready.add_theme_color_override("font_color", C_WARN)
	else:
		ready.text = "等待进入"
		ready.add_theme_color_override("font_color", C_DIM)
	var rsb := plate.get_theme_stylebox("panel") as StyleBoxFlat
	if rsb != null:
		var c := C_OK if is_ready else (C_WARN if loaded else C_DIM)
		rsb.border_color = Color(c.r, c.g, c.b, 0.32)
		rsb.bg_color = Color(c.r, c.g, c.b, 0.08)


func _update_match_panel(st: Dictionary) -> void:
	var phase := String(st.get("phase", "waiting"))
	var sides: Array = st.get("sides", [])
	var both_loaded := sides.size() >= 2 \
		and bool((sides[0] as Dictionary).get("loaded", false)) \
		and bool((sides[1] as Dictionary).get("loaded", false))
	var scores: Array = st.get("scores", [0, 0])
	var turn := int(st.get("turn", 0))
	var active := int(st.get("active_side", 0))
	var winner := int(st.get("winner", -1))
	_score_p1.text = str(int(scores[0]))
	_score_p2.text = str(int(scores[1]))
	match phase:
		"waiting":
			_set_phase("等待玩家入场", C_MUTED, Color(0.10, 0.15, 0.24, 0.90))
			_turn_label.text = "等待玩家入场"
			_action_hint.text = "分享顶部地址，等两位玩家加入。"
		"lobby":
			_set_phase("等待准备", C_WARN, Color(0.19, 0.14, 0.07, 0.90))
			_turn_label.text = "双方都点「我已准备」后开局"
			_action_hint.text = "双方进入对局后各点「我已准备」；测试时可用「强制开始」。"
		"rematch":
			_set_phase("重赛准备中", C_P1, Color(0.10, 0.14, 0.24, 0.90))
			_turn_label.text = "保留卡组与座位 · 等待双方重新进入"
			_action_hint.text = "客户端正在自动重开对局场景，双方就绪后自动开新局。"
		"playing":
			_set_phase("对局中", C_OK, Color(0.07, 0.17, 0.10, 0.92))
			_turn_label.text = "回合 %d · 玩家 %d 行动" % [turn, active + 1]
			_action_hint.text = "对局进行中 · 支持断线重连；终局后可投票重赛。"
		"ended":
			_set_phase("已结束", C_GOLD, Color(0.20, 0.15, 0.06, 0.94))
			_turn_label.text = "玩家 %d 获胜" % (winner + 1)
			_action_hint.text = "终局战报已自动保存；双方可在结算页点「再来一局」，或直接「立即重赛」。"
		_:
			_set_phase(phase, C_MUTED, Color(0.10, 0.15, 0.24, 0.90))
	_meta_label.text = "桌 %s  ·  第 %d 局  ·  seed %d  ·  %s" % [
		String(st.get("table_id", _selected_table)),
		int(st.get("rematch_round", 0)) + 1, int(st.get("seed", 0)),
		String(st.get("phase_raw", "—")) if String(st.get("phase_raw", "")) != "" else "—"]
	_force_start_btn.disabled = bool(st.get("started", false)) or not both_loaded
	_force_rematch_btn.disabled = phase != "ended"
	_reset_ready_btn.disabled = phase == "playing" or phase == "waiting" or phase == "rematch"


func _set_phase(text: String, color: Color, bg: Color) -> void:
	_phase_text.text = text
	_phase_text.add_theme_color_override("font_color", color)
	var sb := _phase_pill.get_theme_stylebox("panel") as StyleBoxFlat
	if sb != null:
		sb.bg_color = bg
		sb.border_color = Color(color.r, color.g, color.b, 0.36)


# ---------------------------------------------------------------- 日志 / 工具

func _on_server_log(line: String) -> void:
	_append_log(line)


func _on_tables_changed(_states: Array) -> void:
	if is_inside_tree():
		_refresh_view()


func _append_log(line: String) -> void:
	var ts := Time.get_time_string_from_system()
	_log_lines.append("%s  %s" % [ts, line])
	if _log_lines.size() > 800:
		_log_lines = _log_lines.slice(_log_lines.size() - 800)
	if _log_rt != null:
		_log_rt.clear()
		for ln in _log_lines:
			var s := String(ln)
			var color := Color(0.78, 0.86, 0.97)
			if s.contains("错误") or s.contains("拒绝") or s.contains("失败") or s.contains("断开"):
				color = Color(0.94, 0.44, 0.44)
			elif s.contains("准备") or s.contains("开局") or s.contains("获胜") or s.contains("导出"):
				color = Color(0.56, 0.87, 0.62)
			elif s.contains("玩家") or s.contains("服务器"):
				color = Color(0.91, 0.82, 0.55)
			_log_rt.push_color(color)
			_log_rt.add_text(s)
			_log_rt.pop()
			_log_rt.newline()
		_log_rt.scroll_to_line(_log_lines.size() - 1)


func _clear_log() -> void:
	_log_lines.clear()
	if _log_rt != null:
		_log_rt.text = ""


func _open_reports() -> void:
	var p := ProjectSettings.globalize_path("user://reports")
	DirAccess.make_dir_recursive_absolute("user://reports")
	OS.shell_open(p)


func _copy_address() -> void:
	var txt := _address_text()
	if txt == "":
		return
	DisplayServer.clipboard_set(txt)
	hint("已复制服务器地址")


func _address_text() -> String:
	if net == null or not _running:
		return ""
	var prt := int(_port_edit.text) if _port_edit != null else int(net.port)
	return "本机  ws://127.0.0.1:%d      局域网  ws://%s:%d" % [prt, String(net.local_ip()), prt]


func hint(msg: String) -> void:
	_append_log("[console] " + msg)


# ---------------------------------------------------------------- 小工具

func _label(txt: String, size: int = 13, color: Color = C_TEXT) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", DisplayFit.ui_font(size))
	l.add_theme_color_override("font_color", color)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if size >= 18 and _font_bold != null:
		l.add_theme_font_override("font", _font_bold)
	return l


func _pill(txt: String, color: Color) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(color.r, color.g, color.b, 0.10)
	sb.border_color = Color(color.r, color.g, color.b, 0.40)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	p.add_theme_stylebox_override("panel", sb)
	p.add_child(_label(txt, 11, color))
	return p


func _solid_sb(bg: Color, border: Color, radius: int, pad: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad
	sb.content_margin_bottom = pad
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.32)
	sb.shadow_size = 12
	sb.shadow_offset = Vector2(0, 4)
	return sb


func _btn(txt: String, cb: Callable, w: float = 0.0, h: float = 40.0,
		gold: bool = false, variant: String = "") -> Button:
	var b := Button.new()
	b.text = txt
	b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size = Vector2(w, h)
	b.add_theme_font_size_override("font_size", DisplayFit.ui_font(15))
	if variant != "":
		UISkin.style_button_variant(b, variant, C_TEXT)
	else:
		UISkin.style_button(b, gold, C_TEXT)
	b.pressed.connect(cb)
	return b