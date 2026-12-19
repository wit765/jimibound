extends Control
## 战报复盘分析浮层：回放页 / 回放选择页点「复盘分析」打开，版式仿「符文知知」报告页。
##   · 顶栏：返回；墨色对局头（双方传奇卡图/名称/战场 + 超大比分）
##   · 单列居中 1000px 报告（浅色纸张底 #faf5f2，白色表面卡 #fffdfb，顶部 2px 墨线分区）：
##       视角切换 → 胜率逐回合卡片（双方胜率条 + 折线图）→ 步进台（关键回合导航 / 回合详情 /
##       卡图与出牌清单 / 双方手牌 / 右侧胜率变化与打法倾向）→ 本局表现 → 战场得分 →
##       逐回合轴线列表 → 资源差距走势 → 口径说明
## 点曲线 / 回合表 / 高亮条目可切换回合；若从回放页打开，会同步把背后回放定位到该回合末帧。
## 数据由 scripts/ReplayInsights.gd 的 analyze() 提供（官方回放与本机战报通用）。

signal closed

const DisplayFit := preload("res://scripts/DisplayFit.gd")
const CardDB := preload("res://scripts/CardDB.gd")

# ---- 配色对齐符文知知报告页 ----
const COL_PAPER := Color("#faf5f2")
const COL_SURFACE := Color("#fffdfb")
const COL_INK := Color("#141413")
const COL_G1 := Color("#4a4744")
const COL_G2 := Color("#6b6560")
const COL_G3 := Color("#8a837c")
const COL_LINE1 := Color("#e5dfd7")
const COL_LINE2 := Color("#c6beb5")
const COL_BRAND := Color("#e17215")
const COL_FOCUS := Color("#d4650c")
const COL_ME := Color("#2d5f8b")
const COL_OPP := Color("#ae4a25")
const COL_ME_LIGHT := Color("#8fbde4")
const COL_OPP_LIGHT := Color("#f19a76")
const COL_GOLD := Color("#9a7438")
const COL_GOLD_TEXT := Color("#86652d")
const COL_JADE := Color("#2f6b56")
const COL_PURPLE := Color("#6b4b8a")
const COL_CHIP_BG := Color("#e9e6e0")
const COL_LINK := Color("#b35a0c")
const COL_SUBBAR := Color("#22211f")
const COL_HERO_MUTED := Color("#b9b6ae")
const COL_HERO_TEXT := Color("#e7e4dd")
const COL_KEY_NODE_BG := Color("#fff2e4")

const REPORT_MAX_W := 1000.0
const CONTENT_PAD := 20.0

var analysis: Dictionary = {}
var replay_data: Dictionary = {}
var screen_ref: Control = null
var initial_turn: int = 1

var view_side: int = 0
var current_turn_idx: int = 0

var _font_reg: Font = null
var _font_bold: Font = null
var _built: bool = false

var _scroll: ScrollContainer
var _page: VBoxContainer
var _top_margin: MarginContainer
var _hero_margin: MarginContainer
var _subbar_margin: MarginContainer
var _content_margin: MarginContainer
var _content: VBoxContainer
var _stepper_card: Control
var _stepper_title: Label
var _stepper_body: VBoxContainer
var _stepper_prev_btn: Button
var _stepper_next_btn: Button
var _key_nav_host: HBoxContainer
var _win_title: Label
var _win_sub: Label
var _win_chart: WinRateChart
var _res_chart: ResourceChart
var _split_bar: SplitBar
var _mini_center: Label
var _mini_pct0: Label
var _mini_pct1: Label
var _mini_icon0: TextureRect
var _mini_icon1: TextureRect
var _persp_btns: Array = []
var _turn_table_host: VBoxContainer
var _turn_section: Control
var _turn_toggle_btn: Button
var _turn_list: TurnAxisList = null
var _turn_rows: Array = []
var _stepper_reveal_hidden: bool = false
var _collapsed_all: bool = false
var _narrow_mode: bool = false
var _thumb_cache: Dictionary = {}
var _name_id_cache: Dictionary = {}
var _pdf_mode: bool = false
var _exporting: bool = false
var _export_btn: Button = null
var _export_msg: Label = null
var _export_dialog: FileDialog = null
const PDF_RENDER_W := 1040
const PDF_PAGE_H := 1471

static var _cards_loaded: bool = false
static var _name_to_ids: Dictionary = {}
static var _id_to_info: Dictionary = {}


## 注意：在 add_child 之前调用 configure()。
func configure(ins: Dictionary, data: Dictionary, screen: Control, start_turn: int = 1) -> void:
	analysis = ins
	replay_data = data
	screen_ref = screen
	initial_turn = start_turn


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 320
	var fonts: Array = UISkin.load_ui_fonts()
	if fonts.size() >= 2:
		_font_reg = fonts[0] as Font
		_font_bold = fonts[1] as Font
	UISkin.apply_control_theme(self, _font_reg)
	_ensure_cards()
	_build()
	_update_margins()
	_pick_initial_turn()
	_apply_all()
	if not resized.is_connected(_on_resized):
		resized.connect(_on_resized)


# =====================================================================
# 数据访问
# =====================================================================

func _meta() -> Dictionary:
	return analysis.get("meta", {}) as Dictionary


func _turns() -> Array:
	return analysis.get("turns", []) as Array


func _names() -> Array:
	var nm: Array = _meta().get("names", ["玩家 1", "玩家 2"])
	if nm.size() < 2:
		return ["玩家 1", "玩家 2"]
	return nm


func _side_name(side: int) -> String:
	return String(_names()[clampi(side, 0, 1)])


func _side_color(side: int) -> Color:
	return COL_ME if side == 0 else COL_OPP


func _side_light(side: int) -> Color:
	return COL_ME_LIGHT if side == 0 else COL_OPP_LIGHT


func _view_color() -> Color:
	return _side_color(view_side)


func _p0(tr: Dictionary) -> int:
	return clampi(int(tr.get("prob0_pct", 50)), 0, 100)


func _view_prob(tr: Dictionary) -> int:
	var p := _p0(tr)
	return p if view_side == 0 else 100 - p


func _view_delta(tr: Dictionary) -> int:
	var d := int(tr.get("delta_pct", 0))
	return d if view_side == 0 else -d


func _cause_label(raw: String) -> String:
	if raw == "tempo":
		return "节奏"
	return raw


func _tactic_color(action: String) -> Color:
	if action == "抢分":
		return COL_BRAND
	if action == "留费威慑":
		return COL_JADE
	return COL_ME


func _index_of_turn(turn_no: int) -> int:
	var turns := _turns()
	for i in range(turns.size()):
		if int((turns[i] as Dictionary).get("turn", -1)) == turn_no:
			return i
	return -1


func _best_hand_read() -> Dictionary:
	var turns := _turns()
	var best: Dictionary = {}
	var best_pct := -1
	for i in range(turns.size()):
		var tr: Dictionary = turns[i]
		var hr_v: Variant = tr.get("hand_read", {})
		if typeof(hr_v) != TYPE_DICTIONARY:
			continue
		var hr: Dictionary = hr_v
		if hr.is_empty():
			continue
		var pct := int(hr.get("pct", 0))
		if pct > best_pct:
			best_pct = pct
			best = hr.duplicate(true)
			best["turn"] = int(tr.get("turn", 1))
			best["turn_idx"] = i
	return best


func _key_turn_numbers() -> Array:
	var out: Array = []
	var hs: Array = analysis.get("highlights", []) as Array
	if not hs.is_empty():
		for hv in hs:
			if typeof(hv) == TYPE_DICTIONARY:
				var t := int((hv as Dictionary).get("turn", -1))
				if t > 0 and not out.has(t):
					out.append(t)
		if not out.is_empty():
			out.sort()
			return out
	for tr_v in _turns():
		if typeof(tr_v) == TYPE_DICTIONARY and bool((tr_v as Dictionary).get("is_key", false)):
			var t2 := int((tr_v as Dictionary).get("turn", -1))
			if t2 > 0 and not out.has(t2):
				out.append(t2)
	return out


func _initial_key_turn() -> int:
	var hs: Array = analysis.get("highlights", []) as Array
	var best_t := -1
	var best_rank := 9999
	for hv in hs:
		if typeof(hv) != TYPE_DICTIONARY:
			continue
		var h: Dictionary = hv
		var rk := int(h.get("rank", 9999))
		if rk < best_rank:
			best_rank = rk
			best_t = int(h.get("turn", -1))
	if best_t > 0 and _index_of_turn(best_t) >= 0:
		return best_t
	var key_nos := _key_turn_numbers()
	if not key_nos.is_empty():
		return int(key_nos[0])
	return -1


# ---- 卡牌图鉴：中文名 → 卡图 id / 缩略图 ----

static func _ensure_cards() -> void:
	if _cards_loaded:
		return
	_cards_loaded = true
	var f := FileAccess.open("res://data/cards.json", FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	for c_v in ((parsed as Dictionary).get("cards", []) as Array):
		if typeof(c_v) != TYPE_DICTIONARY:
			continue
		var c: Dictionary = c_v
		var id_v: Variant = c.get("id", "")
		var nm_v: Variant = c.get("name", "")
		var sub_v: Variant = c.get("subtitle", "")
		var cid := "" if id_v == null else String(id_v)
		var nm := "" if nm_v == null else String(nm_v)
		var sub := "" if sub_v == null else String(sub_v)
		if cid == "":
			continue
		_id_to_info[cid] = {"name": nm, "subtitle": sub}
		if nm == "":
			continue
		if not _name_to_ids.has(nm):
			_name_to_ids[nm] = []
		if not (_name_to_ids[nm] as Array).has(cid):
			(_name_to_ids[nm] as Array).append(cid)
		if sub != "":
			var full := nm + "，" + sub
			if not _name_to_ids.has(full):
				_name_to_ids[full] = [cid]


func _card_tex(id: String) -> Texture2D:
	if id == "":
		return null
	if _thumb_cache.has(id):
		return _thumb_cache[id] as Texture2D
	var tex: Texture2D = null
	if ResourceLoader.exists("res://proto/thumbs/%s.jpg" % id):
		var rv: Variant = load("res://proto/thumbs/%s.jpg" % id)
		if rv is Texture2D:
			tex = rv as Texture2D
	if tex == null:
		var t2: Variant = CardDB.thumb(id)
		if t2 is Texture2D:
			tex = t2 as Texture2D
	_thumb_cache[id] = tex
	return tex


func _card_id_by_name(nm: String) -> String:
	var key := nm.strip_edges()
	if key == "":
		return ""
	if _name_id_cache.has(key):
		return String(_name_id_cache[key])
	_ensure_cards()
	var out := ""
	var cands: Array = _name_to_ids.get(key, [])
	if cands.is_empty():
		var base := key
		for sep in ["，", ",", "·"]:
			var cut := base.find(sep)
			if cut > 0:
				base = base.substr(0, cut)
		cands = _name_to_ids.get(base, [])
	for cid_v in cands:
		var cid := String(cid_v)
		if _card_tex(cid) != null:
			out = cid
			break
	if out == "" and not cands.is_empty():
		out = String(cands[0])
	_name_id_cache[key] = out
	return out


func _tex_by_name(nm: String) -> Texture2D:
	var cid := _card_id_by_name(nm)
	if cid == "":
		return null
	return _card_tex(cid)


func _card_full_name(cid: String) -> String:
	if cid == "":
		return ""
	_ensure_cards()
	var info: Dictionary = _id_to_info.get(cid, {}) as Dictionary
	if info.is_empty():
		return ""
	var nm := String(info.get("name", ""))
	var sub := String(info.get("subtitle", ""))
	return nm + ("，" + sub if sub != "" else "")


func _legend_title(side: int) -> String:
	var meta := _meta()
	var lids: Array = meta.get("legend_ids", [])
	if side < lids.size():
		var full := _card_full_name(String(lids[side]))
		if full != "":
			return full
	var legends: Array = meta.get("legends", [])
	var heroes: Array = meta.get("heroes", [])
	var lg := String(legends[side]) if side < legends.size() else ""
	var hr := String(heroes[side]) if side < heroes.size() else ""
	if hr != "" and lg != "":
		return hr + "，" + lg
	return lg if lg != "" else hr


func _legend_tex(side: int) -> Texture2D:
	var lids: Array = _meta().get("legend_ids", [])
	if side < lids.size():
		return _card_tex(String(lids[side]))
	return null


func _bf_list() -> Array:
	var out: Array = []
	for bv in (_meta().get("battlefields", []) as Array):
		var bs := String(bv)
		if bs != "" and not out.has(bs):
			out.append(bs)
	var perf: Array = analysis.get("performance", [])
	for side in [0, 1]:
		if side >= perf.size() or typeof(perf[side]) != TYPE_DICTIONARY:
			continue
		var pd: Dictionary = perf[side]
		for bk in (pd.get("battlefield_scores", {}) as Dictionary).keys():
			var bks := String(bk)
			if bks != "" and not out.has(bks):
				out.append(bks)
	return out


func _turns_txt(arr_v: Variant) -> String:
	if typeof(arr_v) != TYPE_ARRAY:
		return ""
	var arr: Array = arr_v
	if arr.is_empty():
		return ""
	var parts: Array = []
	for t in arr:
		parts.append("T%d" % int(t))
	return "、".join(parts)


# ---- 出牌文本结构化：适配 step 清单 / 逐回合轴线 ----

func _strip_side_prefix(line: String) -> Dictionary:
	for side in [0, 1]:
		var nm := _side_name(side)
		if nm != "" and line.begins_with(nm):
			var rest := line.substr(nm.length()).strip_edges()
			return {"side": side, "rest": rest}
	return {"side": -1, "rest": line.strip_edges()}


func _is_english_debug(rest: String) -> bool:
	if rest.begins_with("："):
		var after := rest.substr(1).strip_edges()
		if after.length() > 0 and ((after.unicode_at(0) >= 65 and after.unicode_at(0) <= 90)
				or (after.unicode_at(0) >= 97 and after.unicode_at(0) <= 122)):
			return true
	if rest.find("burned ") >= 0 or rest.find("looked at") >= 0 or rest.find("closed rune") >= 0:
		return true
	if rest.find("moved ") >= 0 and rest.find("移") < 0:
		return true
	if rest.find("conquered ") >= 0 and rest.find("征服") < 0:
		return true
	if rest.find(" the ") >= 0:
		return true
	return false


func _mk_step(side: int, action: String, name_txt: String) -> Dictionary:
	if name_txt == "":
		name_txt = action
	var cid := _card_id_by_name(name_txt) if name_txt != "" else ""
	var tex := _card_tex(cid) if cid != "" else null
	if name_txt == "Tentacle":
		name_txt = "触手"
	if name_txt == "触手" or name_txt.begins_with("触手"):
		tex = _tex_by_name("顽皮触手")
	return {"side": side, "action": action, "name": name_txt, "cid": cid, "tex": tex}


func _parse_play_line(line: String) -> Dictionary:
	var s := line.strip_edges()
	if s == "":
		return {}
	var sp := _strip_side_prefix(s)
	var side := int(sp["side"])
	if side < 0:
		return {}
	var rest := String(sp["rest"])
	if rest == "" or _is_english_debug(rest):
		return {}
	# 的 X 离场（区域）
	var re_leave := RegEx.new()
	re_leave.compile("^的\\s+(.+?)\\s+离场")
	var m := re_leave.search(rest)
	if m != null:
		return _mk_step(side, "离场", m.get_string(1).strip_edges())
	# 把 X 从 A 移到 B / 把 X 移到 B
	var re_move := RegEx.new()
	re_move.compile("^把\\s+(.+?)\\s+(?:从\\s+.+?\\s+)?移到\\s+(.+)$")
	m = re_move.search(rest)
	if m != null:
		var cname := m.get_string(1).strip_edges()
		var target := m.get_string(2).strip_edges()
		var act := "移到" + target
		if target == "手牌":
			act = "回手"
		elif target == "放逐区":
			act = "放逐"
		return _mk_step(side, act, cname)
	# 从废牌堆打出 X 到 Z
	var re_play := RegEx.new()
	re_play.compile("^(?:在\\s*\\S+\\s*)?打出\\s+(.+?)(?:（法力\\s*\\d+）)?$")
	m = re_play.search(rest)
	if m != null:
		return _mk_step(side, "打出", m.get_string(1).strip_edges())
	var re_play2 := RegEx.new()
	re_play2.compile("^从废牌堆打出\\s+(.+?)(?:\\s+到\\s+.+)?$")
	m = re_play2.search(rest)
	if m != null:
		return _mk_step(side, "打出", m.get_string(1).strip_edges())
	var re_play3 := RegEx.new()
	re_play3.compile("^从牌库抽\\s+(\\d+)\\s*张牌(?:（(.+?)）)?$")
	m = re_play3.search(rest)
	if m != null:
		var card_t := m.get_string(2).strip_edges()
		if card_t != "" and card_t != "a card" and not _is_english_debug("：" + card_t):
			return _mk_step(side, "抽牌", card_t)
		return _mk_step(side, "抽牌", "%s 张牌" % m.get_string(1))
	var re_draw := RegEx.new()
	re_draw.compile("^抽\\s+(\\d+)\\s*张牌$")
	m = re_draw.search(rest)
	if m != null:
		return _mk_step(side, "抽牌", "%s 张牌" % m.get_string(1))
	var re_peek := RegEx.new()
	re_peek.compile("^查看牌库顶并亮出\\s+(.+)$")
	m = re_peek.search(rest)
	if m != null:
		return _mk_step(side, "查看牌库顶", m.get_string(1).strip_edges())
	if rest == "查看牌库顶":
		return _mk_step(side, "查看牌库顶", "")
	var re_flip := RegEx.new()
	re_flip.compile("^翻开\\s+(.+)$")
	m = re_flip.search(rest)
	if m != null:
		return _mk_step(side, "翻开", m.get_string(1).strip_edges())
	var re_hide := RegEx.new()
	re_hide.compile("^暗置一张牌到\\s+(.+)$")
	m = re_hide.search(rest)
	if m != null:
		return _mk_step(side, "暗置", "一张牌")
	var re_disc := RegEx.new()
	re_disc.compile("^弃置\\s+(.+)$")
	m = re_disc.search(rest)
	if m != null:
		return _mk_step(side, "弃置", m.get_string(1).strip_edges())
	var re_rune := RegEx.new()
	re_rune.compile("^召出\\s+(\\d+)\\s*枚符文$")
	m = re_rune.search(rest)
	if m != null:
		return _mk_step(side, "召出", "%s 枚符文" % m.get_string(1))
	var re_summon := RegEx.new()
	re_summon.compile("^召出\\s+(.+)$")
	m = re_summon.search(rest)
	if m != null:
		return _mk_step(side, "召出", m.get_string(1).strip_edges())
	var re_gen := RegEx.new()
	re_gen.compile("^在基地生成\\s+(.+?)\\s*指示物$")
	m = re_gen.search(rest)
	if m != null:
		var gname := m.get_string(1).strip_edges()
		if gname == "Tentacle":
			gname = "触手"
		return _mk_step(side, "生成", gname + " 指示物")
	var re_sched := RegEx.new()
	re_sched.compile("^调度重抽\\s+(\\d+)\\s*张牌$")
	m = re_sched.search(rest)
	if m != null:
		return _mk_step(side, "调度", "重抽 %s 张牌" % m.get_string(1))
	if rest.begins_with("征服 ") or rest.begins_with("据守得分"):
		return {}
	return {}


func _turn_events(tr: Dictionary) -> Dictionary:
	var out := {"0": [], "1": []}
	for p_v in (tr.get("plays", []) as Array):
		var step := _parse_play_line(String(p_v))
		if step.is_empty():
			continue
		var side := int(step.get("side", -1))
		if side < 0 or side > 1:
			continue
		(out[str(side)] as Array).append(step)
	return out


func _prev_score_of(idx: int) -> Array:
	var turns := _turns()
	if idx <= 0 or idx >= turns.size():
		return [0, 0]
	var sc: Variant = (turns[idx - 1] as Dictionary).get("score", [0, 0])
	if typeof(sc) == TYPE_ARRAY and (sc as Array).size() >= 2:
		return sc as Array
	return [0, 0]


func _turn_gains(idx: int, tr: Dictionary) -> Array:
	var score: Array = tr.get("score", [0, 0])
	var prev: Array = _prev_score_of(idx)
	var g0 := maxi(0, int(score[0] if score.size() > 0 else 0) - int(prev[0] if prev.size() > 0 else 0))
	var g1 := maxi(0, int(score[1] if score.size() > 1 else 0) - int(prev[1] if prev.size() > 0 else 0))
	return [g0, g1]


func _highlight_for_turn(turn_no: int) -> Dictionary:
	for hv in (analysis.get("highlights", []) as Array):
		if typeof(hv) == TYPE_DICTIONARY and int((hv as Dictionary).get("turn", -1)) == turn_no:
			return hv as Dictionary
	return {}


# =====================================================================
# 通用 UI 构造
# =====================================================================

func _label(txt: String, size: int = 13, color: Color = COL_INK, wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", DisplayFit.ui_font(size))
	l.add_theme_color_override("font_color", color)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER if not wrap else VERTICAL_ALIGNMENT_TOP
	if _font_bold != null and size >= 15:
		l.add_theme_font_override("font", _font_bold)
	elif _font_reg != null:
		l.add_theme_font_override("font", _font_reg)
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func _bold_label(txt: String, size: int = 13, color: Color = COL_INK, wrap: bool = false) -> Label:
	var l := _label(txt, size, color, wrap)
	if _font_bold != null:
		l.add_theme_font_override("font", _font_bold)
	return l


func _sb(bg: Color, border: Color = Color(0, 0, 0, 0), width: int = 0, radius: int = 2,
		pad_h: int = 0, pad_v: int = 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	if width > 0:
		s.set_border_width_all(width)
	if radius > 0:
		s.set_corner_radius_all(radius)
	s.content_margin_left = pad_h
	s.content_margin_right = pad_h
	s.content_margin_top = pad_v
	s.content_margin_bottom = pad_v
	return s


func _surface_card(pad_h: int = 22, pad_v: int = 20, top_rule: bool = false) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = COL_SURFACE
	sb.set_corner_radius_all(2)
	sb.set_border_width_all(1)
	sb.border_color = COL_LINE1
	if top_rule:
		sb.set_border_width_all(0)
		sb.border_width_top = 2
		sb.border_color = COL_INK
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	p.add_theme_stylebox_override("panel", sb)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return p


func _button(txt: String, cb: Callable, variant: String = "line", h: float = 34.0,
		min_w: float = 0.0) -> Button:
	var b := Button.new()
	b.text = txt
	b.focus_mode = Control.FOCUS_ALL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var bh := DisplayFit.touch_target(h, 48.0)
	var bw := min_w
	if DisplayFit.is_mobile() and bw > 0.0:
		bw = maxf(bw, DisplayFit.touch_target(48.0))
	b.custom_minimum_size = Vector2(bw, bh)
	b.add_theme_font_size_override("font_size", DisplayFit.ui_font(int(clampf(bh * 0.40, 12.0, 15.0))))
	if _font_bold != null:
		b.add_theme_font_override("font", _font_bold)
	var bg := COL_SURFACE
	var edge := COL_LINE1
	var fg := COL_INK
	var hbg := Color("#f2ede6")
	var hedge := COL_G3
	var pbg := Color("#e8e0d6")
	if variant == "ink":
		bg = COL_INK
		edge = COL_INK
		fg = COL_PAPER
		hbg = Color("#2b2a27")
		hedge = COL_INK
		pbg = COL_INK
	elif variant == "outline":
		bg = COL_SURFACE
		edge = COL_INK
		fg = COL_INK
		hbg = COL_INK
		hedge = COL_INK
		pbg = COL_INK
	elif variant == "ghost":
		bg = Color(0, 0, 0, 0)
		edge = Color(0, 0, 0, 0)
		fg = COL_G1
		hbg = Color(COL_INK.r, COL_INK.g, COL_INK.b, 0.05)
		hedge = Color(0, 0, 0, 0)
		pbg = Color(COL_INK.r, COL_INK.g, COL_INK.b, 0.08)
	elif variant == "ink_outline":
		bg = COL_INK
		edge = COL_INK
		fg = COL_PAPER
		hbg = Color("#2b2a27")
		hedge = COL_INK
		pbg = COL_INK
	b.add_theme_stylebox_override("normal", _sb(bg, edge, 1, 2, 12, 4))
	var hs := _sb(hbg, hedge, 1, 2, 12, 4)
	b.add_theme_stylebox_override("hover", hs)
	b.add_theme_stylebox_override("pressed", _sb(pbg, hedge, 1, 2, 12, 4))
	var ds := _sb(Color(bg.r, bg.g, bg.b, 0.15), Color(edge.r, edge.g, edge.b, 0.3), 1, 2, 12, 4)
	b.add_theme_stylebox_override("disabled", ds)
	b.add_theme_stylebox_override("focus", _sb(Color(0, 0, 0, 0), COL_BRAND, 2, 2, 12, 4))
	b.add_theme_color_override("font_color", fg)
	var hfg := fg
	if variant == "outline":
		hfg = COL_PAPER
	b.add_theme_color_override("font_hover_color", hfg)
	b.add_theme_color_override("font_pressed_color", hfg if variant == "ink_outline" else fg)
	b.add_theme_color_override("font_focus_color", fg)
	b.add_theme_color_override("font_disabled_color", Color(fg.r, fg.g, fg.b, 0.4))
	b.pressed.connect(cb)
	return b


func _art_rect(tex: Texture2D, w: float, h: float, radius: int = 2,
		border: Color = Color(0, 0, 0, 0), border_w: int = 0, focus_y: float = 0.5) -> Control:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = COL_LINE1
	sb.set_corner_radius_all(radius)
	if border_w > 0:
		sb.set_border_width_all(border_w)
		sb.border_color = border
		sb.content_margin_left = border_w
		sb.content_margin_right = border_w
		sb.content_margin_top = border_w
		sb.content_margin_bottom = border_w
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size = Vector2(w, h)
	p.clip_contents = true
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if tex != null:
		var fa := FitArt.new()
		fa.tex = tex
		fa.focus_y = focus_y
		fa.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fa.size_flags_vertical = Control.SIZE_EXPAND_FILL
		p.add_child(fa)
	return p


func _chip_box(text: String, color: Color, size: int = 12, filled: bool = false) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	if filled:
		sb.bg_color = color
		sb.border_color = color
	else:
		sb.bg_color = Color(0, 0, 0, 0)
		sb.border_color = color
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(2)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.add_child(_label(text, size, Color.WHITE if filled else color))
	return p


func _dash_line(color: Color = COL_LINE2) -> Control:
	var d := DashedLine.new()
	d.line_color = color
	return d


func _slim_scrollbar(sc: ScrollContainer, w: int = 6) -> void:
	sc.scroll_deadzone = 12 if DisplayFit.is_mobile() else 0
	var vb := sc.get_v_scroll_bar()
	vb.custom_minimum_size = Vector2(w, 0)
	vb.add_theme_stylebox_override("scroll", _sb(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 3))
	vb.add_theme_stylebox_override("grabber", _sb(Color(COL_INK.r, COL_INK.g, COL_INK.b, 0.20), Color(0, 0, 0, 0), 0, 3))
	var hot := _sb(Color(COL_BRAND.r, COL_BRAND.g, COL_BRAND.b, 0.55), Color(0, 0, 0, 0), 0, 3)
	vb.add_theme_stylebox_override("grabber_highlight", hot)
	vb.add_theme_stylebox_override("grabber_pressed", hot)


func _allow_touch_scroll(n: Node) -> void:
	for ch in n.get_children():
		if ch is Control:
			var c := ch as Control
			if c.mouse_filter == Control.MOUSE_FILTER_STOP:
				c.mouse_filter = Control.MOUSE_FILTER_PASS
			_allow_touch_scroll(c)


func _clear_container(c: Node) -> void:
	for ch in c.get_children():
		c.remove_child(ch)
		ch.queue_free()
# =====================================================================
# 整体搭建
# =====================================================================

func _build() -> void:
	if _built:
		return
	_built = true
	var bg := ColorRect.new()
	bg.color = COL_PAPER
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	_scroll = ScrollContainer.new()
	_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_scroll)
	_slim_scrollbar(_scroll)

	_page = VBoxContainer.new()
	_page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page.add_theme_constant_override("separation", 0)
	_scroll.add_child(_page)

	# ---- 顶部细栏：返回 / 来源 / 导出 PDF（PDF 离屏渲染时省略） ----
	if not _pdf_mode:
		_top_margin = MarginContainer.new()
		_top_margin.add_theme_constant_override("margin_top", 8)
		_top_margin.add_theme_constant_override("margin_bottom", 4)
		_page.add_child(_top_margin)
		var top_h := HBoxContainer.new()
		top_h.custom_minimum_size = Vector2(0, 40)
		top_h.add_theme_constant_override("separation", 10)
		_top_margin.add_child(top_h)
		var back_txt := "← 返回回放" if screen_ref != null else "← 返回列表"
		top_h.add_child(_button(back_txt, Callable(self, "close"), "ghost", 36.0))
		var top_sp := Control.new()
		top_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top_h.add_child(top_sp)
		_export_msg = _label("", 12, COL_G2)
		_export_msg.visible = false
		top_h.add_child(_export_msg)
		_export_btn = _button("导出 PDF", Callable(self, "_open_export_pdf_dialog"), "outline", 36.0, 96.0)
		top_h.add_child(_export_btn)
		var src := String(_meta().get("source", ""))
		var src_txt := "RiftAtlas 官方回放" if src == "riftatlas-replay" else ("本机战报" if src != "" else "")
		if src_txt != "":
			top_h.add_child(_label(src_txt, 12, COL_G3))

	# ---- 墨色对局头 ----
	_build_hero()

	# ---- 副栏 ----
	_subbar_margin = MarginContainer.new()
	_page.add_child(_subbar_margin)
	var sub_panel := PanelContainer.new()
	sub_panel.add_theme_stylebox_override("panel", _sb(COL_SUBBAR, Color(0, 0, 0, 0), 0, 0))
	_subbar_margin.add_child(sub_panel)
	_build_subbar(sub_panel)

	# ---- 单列报告正文 ----
	_content_margin = MarginContainer.new()
	_content_margin.add_theme_constant_override("margin_bottom", 40)
	_page.add_child(_content_margin)
	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 0)
	_content_margin.add_child(_content)

	_build_perspective_row()
	_build_win_section()
	_build_stepper_section()
	_build_perf_section()
	_build_bf_section()
	_build_turns_section()
	_build_resource_section()
	_build_notes_section()

	_allow_touch_scroll(_content)


func _update_margins() -> void:
	var w := size.x
	if w <= 1.0:
		w = get_viewport().get_visible_rect().size.x if is_inside_tree() else 1920.0
	w = maxf(w, 320.0)
	var content_w := minf(REPORT_MAX_W, w - 24.0)
	var side := floorf((w - content_w) * 0.5)
	var in_pad := CONTENT_PAD if content_w >= 700.0 else 12.0
	if _top_margin != null:
		_top_margin.add_theme_constant_override("margin_left", int(side + in_pad))
		_top_margin.add_theme_constant_override("margin_right", int(side + in_pad))
	if _content_margin != null:
		_content_margin.add_theme_constant_override("margin_left", int(side + in_pad))
		_content_margin.add_theme_constant_override("margin_right", int(side + in_pad))
	if _hero_margin != null:
		var hp := 24.0 if content_w >= 700.0 else 12.0
		_hero_margin.add_theme_constant_override("margin_left", int(side + hp))
		_hero_margin.add_theme_constant_override("margin_right", int(side + hp))
	if _subbar_margin != null:
		_subbar_margin.add_theme_constant_override("margin_left", int(side + in_pad))
		_subbar_margin.add_theme_constant_override("margin_right", int(side + in_pad))


func _on_resized() -> void:
	if not _built:
		return
	_update_margins()
	var narrow := size.x > 0.0 and size.x < 820.0
	if narrow != _narrow_mode:
		_narrow_mode = narrow
		_refresh_stepper()


func _build_hero() -> void:
	var meta := _meta()
	var names := _names()
	var score: Array = meta.get("score", [0, 0])
	var legends_ids: Array = meta.get("legend_ids", [])
	var bfs := _bf_list()
	var band := PanelContainer.new()
	band.add_theme_stylebox_override("panel", _sb(COL_INK, Color(0, 0, 0, 0), 0, 0))
	_page.add_child(band)
	_hero_margin = MarginContainer.new()
	_hero_margin.add_theme_constant_override("margin_top", 22)
	_hero_margin.add_theme_constant_override("margin_bottom", 22)
	band.add_child(_hero_margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	_hero_margin.add_child(row)

	row.add_child(_build_hero_side(0, names, legends_ids, bfs, false))
	var center := HBoxContainer.new()
	center.add_theme_constant_override("separation", 0)
	center.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(center)
	var s0 := int(score[0]) if score.size() > 0 else 0
	var s1 := int(score[1]) if score.size() > 1 else 0
	center.add_child(_big_score_col(str(s0), COL_ME_LIGHT, COL_ME))
	var colon := _label(":", 58, Color("#6d6a64"))
	colon.add_theme_font_override("font", _font_bold if _font_bold != null else _font_reg)
	colon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	center.add_child(colon)
	center.add_child(_big_score_col(str(s1), COL_OPP_LIGHT, COL_OPP))
	row.add_child(_build_hero_side(1, names, legends_ids, bfs, true))


func _big_score_col(txt: String, fg: Color, bar: Color) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var num := _label(txt, 92, fg)
	if _font_bold != null:
		num.add_theme_font_override("font", _font_bold)
	num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	num.custom_minimum_size = Vector2(96, 0)
	v.add_child(num)
	var bar_r := ColorRect.new()
	bar_r.color = bar
	bar_r.custom_minimum_size = Vector2(76, 7)
	var bar_wrap := MarginContainer.new()
	bar_wrap.add_theme_constant_override("margin_left", 12)
	bar_wrap.add_theme_constant_override("margin_right", 12)
	bar_wrap.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	bar_wrap.add_child(bar_r)
	v.add_child(bar_wrap)
	return v


func _build_hero_side(side: int, names: Array, legends_ids: Array, bfs: Array, mirrored: bool) -> Control:
	var col := HBoxContainer.new()
	col.add_theme_constant_override("separation", 16)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.alignment = BoxContainer.ALIGNMENT_END if mirrored else BoxContainer.ALIGNMENT_BEGIN
	var legend_tex: Texture2D = _legend_tex(side)
	if mirrored:
		col.add_child(_build_hero_text(side, names, legends_ids, bfs, true))
		col.add_child(_art_rect(legend_tex, 96.0, 134.0, 4, _side_color(side), 2))
	else:
		col.add_child(_art_rect(legend_tex, 96.0, 134.0, 4, _side_color(side), 2))
		col.add_child(_build_hero_text(side, names, legends_ids, bfs, false))
	return col


func _build_hero_text(side: int, names: Array, legends_ids: Array, bfs: Array, mirrored: bool) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var align := HORIZONTAL_ALIGNMENT_RIGHT if mirrored else HORIZONTAL_ALIGNMENT_LEFT
	var side_l := _label("蓝方" if side == 0 else "红方", 14, _side_light(side))
	side_l.horizontal_alignment = align
	v.add_child(side_l)
	var nm := _bold_label(_side_name(side), 34, Color("#f4f0e8"))
	nm.horizontal_alignment = align
	nm.clip_text = true
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(nm)
	var legend_l := _label(_legend_title(side), 15, COL_HERO_MUTED)
	legend_l.horizontal_alignment = align
	v.add_child(legend_l)
	var bf_row := HBoxContainer.new()
	bf_row.add_theme_constant_override("separation", 10)
	bf_row.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if mirrored:
		bf_row.alignment = BoxContainer.ALIGNMENT_END
	var bf_name := String(bfs[side]) if side < bfs.size() else ""
	var bf_tex: Texture2D = _tex_by_name(bf_name) if bf_name != "" else null
	var bf_art := _art_rect(bf_tex, 48.0, 67.0, 2)
	if mirrored:
		bf_row.add_child(_label(bf_name, 14, COL_HERO_TEXT))
		bf_row.add_child(bf_art)
	else:
		bf_row.add_child(bf_art)
		bf_row.add_child(_label(bf_name, 14, COL_HERO_TEXT))
	v.add_child(bf_row)
	return v


func _build_subbar(panel: PanelContainer) -> void:
	var meta := _meta()
	var names := _names()
	var score: Array = meta.get("score", [0, 0])
	var s0 := int(score[0]) if score.size() > 0 else 0
	var s1 := int(score[1]) if score.size() > 1 else 0
	var winner := int(meta.get("winner", -1))
	var row := HBoxContainer.new()
	row.custom_minimum_size = Vector2(0, 44)
	row.add_theme_constant_override("separation", 18)
	panel.add_child(row)
	var tab_v := VBoxContainer.new()
	tab_v.add_theme_constant_override("separation", 0)
	tab_v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var tab_l := _bold_label("对局复盘 · %d:%d" % [s0, s1], 14, COL_HERO_TEXT)
	tab_v.add_child(tab_l)
	var underline := ColorRect.new()
	underline.color = COL_BRAND
	underline.custom_minimum_size = Vector2(0, 3)
	tab_v.add_child(underline)
	row.add_child(tab_v)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	var parts: Array = []
	if winner == 0:
		parts.append("%s 获胜" % String(names[0]))
	elif winner == 1:
		parts.append("%s 获胜" % String(names[1]))
	else:
		parts.append("未结束 / 回放截止")
	parts.append("%d 回合" % _turns().size())
	var bfs: Array = meta.get("battlefields", [])
	var bf_show: Array = []
	for bv in bfs.slice(0, 3):
		if String(bv) != "":
			bf_show.append(String(bv))
	if not bf_show.is_empty():
		parts.append("战场：" + " / ".join(bf_show))
	if String(meta.get("when", "")) != "":
		parts.append(String(meta.get("when", "")))
	var info_l := _label(" · ".join(parts), 13, COL_HERO_MUTED)
	info_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(info_l)


func _add_section_header(title: String, note: String = "", top: int = 36) -> HBoxContainer:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_top", top)
	m.add_theme_constant_override("margin_bottom", 10)
	_content.add_child(m)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	m.add_child(h)
	var tl := _bold_label(title, 16, COL_INK)
	h.add_child(tl)
	if note != "":
		var nl := _label(note, 12, COL_G2)
		nl.size_flags_vertical = Control.SIZE_SHRINK_END
		h.add_child(nl)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(sp)
	return h


func _build_perspective_row() -> void:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_top", 16)
	m.add_theme_constant_override("margin_bottom", 12)
	_content.add_child(m)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	h.alignment = BoxContainer.ALIGNMENT_END
	m.add_child(h)
	h.add_child(_label("视角", 13, COL_G1))
	for side in [0, 1]:
		var pb := _button(_side_name(side), Callable(self, "_set_view_side").bind(side), "line", 32.0, 88.0)
		_persp_btns.append(pb)
		h.add_child(pb)


func _build_win_section() -> void:
	var card := _surface_card(22, 18)
	_content.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	card.add_child(v)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	v.add_child(head)
	_win_title = _bold_label("蓝方胜率 · 逐回合", 16, COL_INK)
	head.add_child(_win_title)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	var hint := _label("关键回合 · 点任一回合查看", 12, COL_G2)
	hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(hint)

	_win_sub = _label("", 13, COL_G1)
	v.add_child(_win_sub)

	var mini := HBoxContainer.new()
	mini.add_theme_constant_override("separation", 8)
	v.add_child(mini)
	var left := HBoxContainer.new()
	left.add_theme_constant_override("separation", 5)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mini_icon0 = TextureRect.new()
	_mini_icon0.texture = _legend_tex(0)
	_mini_icon0.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_mini_icon0.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_mini_icon0.custom_minimum_size = Vector2(16, 22)
	_mini_icon0.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mini_icon0.visible = _mini_icon0.texture != null
	left.add_child(_mini_icon0)
	left.add_child(_bold_label(_side_name(0), 13, COL_ME))
	_mini_pct0 = _bold_label("--%", 13, COL_ME)
	left.add_child(_mini_pct0)
	mini.add_child(left)
	_mini_center = _label("", 12, COL_G2)
	_mini_center.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mini.add_child(_mini_center)
	var right := HBoxContainer.new()
	right.add_theme_constant_override("separation", 5)
	right.alignment = BoxContainer.ALIGNMENT_END
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mini_pct1 = _bold_label("--%", 13, COL_OPP)
	right.add_child(_mini_pct1)
	right.add_child(_bold_label(_side_name(1), 13, COL_OPP))
	_mini_icon1 = TextureRect.new()
	_mini_icon1.texture = _legend_tex(1)
	_mini_icon1.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_mini_icon1.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_mini_icon1.custom_minimum_size = Vector2(16, 22)
	_mini_icon1.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mini_icon1.visible = _mini_icon1.texture != null
	right.add_child(_mini_icon1)
	mini.add_child(right)

	_split_bar = SplitBar.new()
	_split_bar.custom_minimum_size = Vector2(0, 14)
	v.add_child(_split_bar)

	_win_chart = WinRateChart.new()
	_win_chart.font = _font_reg
	_win_chart.font_bold = _font_bold
	_win_chart.turn_clicked.connect(_on_chart_turn_clicked)
	v.add_child(_win_chart)
	v.add_child(_label("点曲线上任一回合也能查看 · 键盘 ← → 逐回合移动 · 曲线为胜率估算（非官方模型）", 12, COL_G2, true))


func _build_stepper_section() -> void:
	var outer := MarginContainer.new()
	outer.add_theme_constant_override("margin_top", 16)
	_content.add_child(outer)
	var card := _surface_card(24, 18)
	outer.add_child(card)
	_stepper_card = card
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	card.add_child(v)
	_key_nav_host = HBoxContainer.new()
	_key_nav_host.add_theme_constant_override("separation", 8)
	_key_nav_host.custom_minimum_size = Vector2(0, 40)
	v.add_child(_key_nav_host)
	var sep := ColorRect.new()
	sep.color = COL_LINE1
	sep.custom_minimum_size = Vector2(0, 1)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(sep)
	var hint_m := MarginContainer.new()
	hint_m.add_theme_constant_override("margin_top", 8)
	hint_m.add_theme_constant_override("margin_bottom", 4)
	v.add_child(hint_m)
	hint_m.add_child(_label("点曲线上任一回合也能查看 · 键盘 ← → 逐回合移动", 12, COL_G2))
	_stepper_body = VBoxContainer.new()
	_stepper_body.add_theme_constant_override("separation", 10)
	_stepper_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(_stepper_body)# ---- 本局表现 ----

func _perf_legend_text(p: Dictionary) -> String:
	var abs_v: Variant = p.get("legend_abilities", [])
	var parts: Array = []
	if typeof(abs_v) == TYPE_ARRAY and not (abs_v as Array).is_empty():
		for ab_v in (abs_v as Array):
			if typeof(ab_v) != TYPE_DICTIONARY:
				continue
			var ab: Dictionary = ab_v
			var kind := String(ab.get("ability", ""))
			var nm := kind
			if kind == "activate":
				nm = "发动"
			elif kind == "empower":
				nm = "强化"
			elif kind == "draw":
				nm = "抽牌"
			elif kind == "draw_discard":
				nm = "抽牌弃牌"
			var n := int(ab.get("n", 0))
			if n > 0:
				parts.append("%s %d 次" % [nm, n])
	if parts.is_empty():
		parts.append("发动 %d 次" % int(p.get("legend_uses", 0)))
	return " · ".join(parts)


func _build_perf_section() -> void:
	_add_section_header("本局表现")
	var card := _surface_card(14, 10, true)
	_content.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	card.add_child(v)
	var perf: Array = analysis.get("performance", [])
	var p0: Dictionary = perf[0] if perf.size() > 0 and typeof(perf[0]) == TYPE_DICTIONARY else {}
	var p1: Dictionary = perf[1] if perf.size() > 1 and typeof(perf[1]) == TYPE_DICTIONARY else {}

	var e0 := int(p0.get("energy_pct", 0))
	var e1 := int(p1.get("energy_pct", 0))
	var left_e := HBoxContainer.new()
	left_e.add_theme_constant_override("separation", 8)
	left_e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_e.add_child(_bold_label("%d%%" % e0, 18, COL_INK))
	left_e.add_child(_label("%d/%d" % [int(p0.get("energy_used", 0)), int(p0.get("energy_avail", 0))], 12, COL_G2))
	var bar_l := SimpleBar.new()
	bar_l.custom_minimum_size = Vector2(0, 8)
	bar_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar_l.set_value(e0, COL_ME, Color(0, 0, 0, 0), 1, true)
	left_e.add_child(bar_l)
	var right_e := HBoxContainer.new()
	right_e.add_theme_constant_override("separation", 8)
	right_e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var bar_r := SimpleBar.new()
	bar_r.custom_minimum_size = Vector2(0, 8)
	bar_r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar_r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar_r.set_value(e1, COL_OPP, Color(0, 0, 0, 0), 1, false)
	right_e.add_child(bar_r)
	right_e.add_child(_label("%d/%d" % [int(p1.get("energy_used", 0)), int(p1.get("energy_avail", 0))], 12, COL_G2))
	right_e.add_child(_bold_label("%d%%" % e1, 18, COL_INK))
	_perf_row(v, "法力利用", left_e, right_e)

	var d0 := int(p0.get("draws", 0))
	var d1 := int(p1.get("draws", 0))
	var dmax := maxi(1, maxi(d0, d1))
	_perf_row(v, "抽牌", _perf_num_bar(d0, 100.0 * float(d0) / float(dmax), COL_ME, true),
		_perf_num_bar(d1, 100.0 * float(d1) / float(dmax), COL_OPP, false))

	var c0: Dictionary = p0.get("champion", {}) as Dictionary
	var c1: Dictionary = p1.get("champion", {}) as Dictionary
	_perf_row(v, "英雄", _perf_text_cell(_champion_line(c0), true),
		_perf_text_cell(_champion_line(c1), false))
	_perf_row(v, "传奇技能", _perf_text_cell(_perf_legend_text(p0), true),
		_perf_text_cell(_perf_legend_text(p1), false))


func _champion_line(ch: Dictionary) -> String:
	if not bool(ch.get("played", false)):
		return "未上场"
	return "第 %d 回合登场\n在场得 %d 分" % [int(ch.get("first_turn", 0)), int(ch.get("scored_while_on", 0))]


func _perf_num_bar(num: int, pct: float, color: Color, left_side: bool) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.alignment = BoxContainer.ALIGNMENT_END if left_side else BoxContainer.ALIGNMENT_BEGIN
	var num_l := _bold_label(str(num), 18, COL_INK)
	var bar := SimpleBar.new()
	bar.custom_minimum_size = Vector2(0, 8)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.set_value(pct, color, Color(0, 0, 0, 0), 1, left_side)
	if left_side:
		h.add_child(num_l)
		h.add_child(bar)
	else:
		h.add_child(bar)
		h.add_child(num_l)
	return h


func _perf_text_cell(txt: String, _left_side: bool) -> Control:
	var l := _label(txt, 13, COL_INK)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return l


func _perf_row(parent: VBoxContainer, title: String, left_c: Control, right_c: Control) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(row)
	row.add_child(_cell_pad(left_c))
	var mid_wrap := MarginContainer.new()
	mid_wrap.custom_minimum_size = Vector2(112, 0)
	mid_wrap.add_theme_constant_override("margin_top", 6)
	mid_wrap.add_theme_constant_override("margin_bottom", 6)
	mid_wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var mid := _label(title, 12, COL_G1)
	mid.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid_wrap.add_child(mid)
	row.add_child(mid_wrap)
	row.add_child(_cell_pad(right_c))


func _cell_pad(c: Control) -> Control:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_top", 6)
	m.add_theme_constant_override("margin_bottom", 6)
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	m.add_child(c)
	return m


# ---- 战场得分 ----

func _build_bf_section() -> void:
	_add_section_header("战场得分")
	var bf_list := _bf_list()
	var card := _surface_card(14, 0, true)
	_content.add_child(card)
	if bf_list.is_empty():
		var empty_m := MarginContainer.new()
		empty_m.add_theme_constant_override("margin_top", 12)
		empty_m.add_theme_constant_override("margin_bottom", 12)
		card.add_child(empty_m)
		empty_m.add_child(_label("本局没有战场得分记录", 12, COL_G3))
		return
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	card.add_child(v)
	var perf: Array = analysis.get("performance", [])
	var p0: Dictionary = perf[0] if perf.size() > 0 and typeof(perf[0]) == TYPE_DICTIONARY else {}
	var p1: Dictionary = perf[1] if perf.size() > 1 and typeof(perf[1]) == TYPE_DICTIONARY else {}
	var total0 := 0
	var total1 := 0
	for bi in range(bf_list.size()):
		var bf_name := String(bf_list[bi])
		var owner_txt := "指示物战场"
		if bi == 0:
			owner_txt = "蓝方的战场"
		elif bi == 1:
			owner_txt = "红方的战场"
		var rec0: Dictionary = ((p0.get("battlefield_scores", {}) as Dictionary).get(bf_name, {}) as Dictionary)
		var rec1: Dictionary = ((p1.get("battlefield_scores", {}) as Dictionary).get(bf_name, {}) as Dictionary)
		var c0 := int(rec0.get("conquer", 0))
		var h0 := int(rec0.get("hold", 0))
		var c1 := int(rec1.get("conquer", 0))
		var h1 := int(rec1.get("hold", 0))
		total0 += c0 + h0
		total1 += c1 + h1
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.add_child(row)
		var lcell := HBoxContainer.new()
		lcell.add_theme_constant_override("separation", 10)
		lcell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lcell.alignment = BoxContainer.ALIGNMENT_END
		lcell.add_child(_bf_cell_text(rec0, true))
		var lnum := _bold_label(str(c0 + h0), 24, COL_ME)
		lnum.custom_minimum_size = Vector2(24, 0)
		lnum.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lcell.add_child(lnum)
		row.add_child(lcell)

		var mid_wrap := MarginContainer.new()
		mid_wrap.custom_minimum_size = Vector2(240 if not _narrow_mode else 140, 0)
		mid_wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mid_wrap.add_theme_constant_override("margin_top", 10)
		mid_wrap.add_theme_constant_override("margin_bottom", 10)
		var mv := VBoxContainer.new()
		mv.add_theme_constant_override("separation", 4)
		mv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mid_wrap.add_child(mv)
		var bf_tex: Texture2D = _tex_by_name(bf_name)
		var art := _art_rect(bf_tex, 176.0 if not _narrow_mode else 108.0, 246.0 if not _narrow_mode else 151.0, 4)
		art.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		mv.add_child(art)
		var nml := _bold_label(bf_name, 14, COL_INK)
		nml.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		mv.add_child(nml)
		var sub_l := _label(owner_txt, 11, COL_G2)
		sub_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		mv.add_child(sub_l)
		row.add_child(mid_wrap)

		var rcell := HBoxContainer.new()
		rcell.add_theme_constant_override("separation", 10)
		rcell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var rnum := _bold_label(str(c1 + h1), 24, COL_OPP)
		rnum.custom_minimum_size = Vector2(24, 0)
		rnum.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		rcell.add_child(rnum)
		rcell.add_child(_bf_cell_text(rec1, false))
		row.add_child(rcell)

		var line := ColorRect.new()
		line.color = COL_LINE1
		line.custom_minimum_size = Vector2(0, 1)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(line)

	var trow := HBoxContainer.new()
	trow.add_theme_constant_override("separation", 8)
	trow.custom_minimum_size = Vector2(0, 52)
	v.add_child(trow)
	var tl := _bold_label(str(total0), 26, COL_ME)
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	trow.add_child(tl)
	var tm_wrap := MarginContainer.new()
	tm_wrap.custom_minimum_size = Vector2(240 if not _narrow_mode else 140, 0)
	trow.add_child(tm_wrap)
	var tm := _bold_label("合计", 14, COL_INK)
	tm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tm_wrap.add_child(tm)
	var tr := _bold_label(str(total1), 26, COL_OPP)
	tr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	trow.add_child(tr)


func _bf_cell_text(rec: Dictionary, right_align: bool) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 1)
	var l1 := _label("征服 %d · 据守 %d" % [int(rec.get("conquer", 0)), int(rec.get("hold", 0))], 12, COL_G1)
	l1.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if right_align else HORIZONTAL_ALIGNMENT_LEFT
	v.add_child(l1)
	var ct := _turns_txt(rec.get("conquer_turns", []))
	if ct != "":
		var l2 := _label("征服 " + ct, 11, COL_G2)
		l2.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if right_align else HORIZONTAL_ALIGNMENT_LEFT
		v.add_child(l2)
	var ht := _turns_txt(rec.get("hold_turns", []))
	if ht != "":
		var l3 := _label("据守 " + ht, 11, COL_G2)
		l3.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if right_align else HORIZONTAL_ALIGNMENT_LEFT
		v.add_child(l3)
	v.size_flags_horizontal = Control.SIZE_SHRINK_END if right_align else Control.SIZE_SHRINK_BEGIN
	return v# ---- 逐回合 ----

func _build_turns_section() -> void:
	var head := _add_section_header("逐回合", "%d 回合 · 点回合号回到上方步进台" % _turns().size())
	if not _pdf_mode:
		_turn_toggle_btn = _button("全部收起", Callable(self, "_toggle_all_collapsed"), "outline", 30.0, 78.0)
		_turn_toggle_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head.add_child(_turn_toggle_btn)
	var legend_m := MarginContainer.new()
	legend_m.add_theme_constant_override("margin_bottom", 10)
	_content.add_child(legend_m)
	var legend := HFlowContainer.new()
	legend.add_theme_constant_override("h_separation", 14)
	legend.add_theme_constant_override("v_separation", 4)
	legend_m.add_child(legend)
	legend.add_child(_legend_mark(COL_ME, "左 = 蓝方"))
	legend.add_child(_legend_mark(COL_OPP, "右 = 红方"))
	legend.add_child(_legend_mark(COL_INK, "中轴色带 = 蓝方胜率，中线 50%，色带偏左蓝方占优"))
	legend.add_child(_legend_mark(Color("#efe9e2"), "浅底 = 该方的回合"))
	legend.add_child(_legend_mark_outline(COL_BRAND, "关键回合"))
	legend.add_child(_legend_bar_mark("小横条 = 类似局面里各打法的历史胜率倾向"))

	_turn_table_host = VBoxContainer.new()
	_turn_table_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_turn_table_host.add_theme_constant_override("separation", 0)
	_content.add_child(_turn_table_host)
	_turn_section = _turn_table_host


func _legend_mark(color: Color, text: String) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 5)
	var sq := ColorRect.new()
	sq.color = color
	sq.custom_minimum_size = Vector2(9, 9)
	sq.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sq.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(sq)
	h.add_child(_label(text, 12, COL_G1))
	return h


func _legend_mark_outline(color: Color, text: String) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 5)
	var sq := Panel.new()
	sq.custom_minimum_size = Vector2(9, 9)
	sq.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sq.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sq.add_theme_stylebox_override("panel", _sb(COL_SURFACE, color, 1, 1))
	h.add_child(sq)
	h.add_child(_label(text, 12, COL_G1))
	return h


func _legend_bar_mark(text: String) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 5)
	var bar := ColorRect.new()
	bar.color = COL_INK
	bar.custom_minimum_size = Vector2(18, 4)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(bar)
	h.add_child(_label(text, 12, COL_G1))
	return h


# ---- 资源差距走势 / 口径说明 ----

func _build_resource_section() -> void:
	_add_section_header("双方资源差距走势", "曲线在 0 以上是视角方领先，以下是对方领先")
	var card := _surface_card(18, 12, true)
	_content.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)
	var legend := HBoxContainer.new()
	legend.add_theme_constant_override("separation", 14)
	v.add_child(legend)
	for spec in [["比分差", Color("#8f631c")], ["场面战力差", COL_ME], ["符文差", COL_JADE], ["手牌差", COL_PURPLE]]:
		var item := HBoxContainer.new()
		item.add_theme_constant_override("separation", 5)
		var dot := ColorRect.new()
		dot.color = spec[1] as Color
		dot.custom_minimum_size = Vector2(8, 8)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		item.add_child(dot)
		item.add_child(_label(String(spec[0]), 12, COL_G1))
		legend.add_child(item)
	_res_chart = ResourceChart.new()
	_res_chart.font = _font_reg
	_res_chart.font_bold = _font_bold
	_res_chart.turn_clicked.connect(_on_chart_turn_clicked)
	v.add_child(_res_chart)


func _build_notes_section() -> void:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_top", 34)
	_content.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	m.add_child(v)
	v.add_child(_bold_label("口径说明", 13, COL_G2))
	for nv in (analysis.get("notes", []) as Array):
		v.add_child(_label("· " + String(nv), 12, COL_G3, true))# =====================================================================
# 初始 / 刷新 / 交互
# =====================================================================

func _pick_initial_turn() -> void:
	var turns := _turns()
	if turns.is_empty():
		current_turn_idx = 0
		return
	if initial_turn > 1:
		var fi := _index_of_turn(initial_turn)
		if fi >= 0:
			current_turn_idx = fi
			return
	var init_key := _initial_key_turn()
	if init_key > 0:
		var ki := _index_of_turn(init_key)
		if ki >= 0:
			current_turn_idx = ki
			return
	var best_idx := 0
	var best_abs := -1
	for i in range(turns.size()):
		var tr: Dictionary = turns[i]
		if bool(tr.get("is_first_rated", false)):
			continue
		var ad := absi(int(tr.get("delta_pct", 0)))
		if ad > best_abs:
			best_abs = ad
			best_idx = i
	current_turn_idx = clampi(best_idx, 0, turns.size() - 1)


func _apply_all() -> void:
	_update_persp_buttons()
	_refresh_win_titles()
	_win_chart.set_data(_turns(), _names(), view_side, _key_turn_numbers())
	_win_chart.set_selected(current_turn_idx)
	_res_chart.set_data(analysis.get("resource_curve", []) as Array, _names(), view_side)
	_res_chart.set_selected(current_turn_idx)
	_refresh_win_sub()
	_refresh_mini()
	_refresh_key_nav()
	_refresh_stepper()
	_populate_turn_table()


func _update_persp_buttons() -> void:
	for side in [0, 1]:
		if side >= _persp_btns.size():
			continue
		var b := _persp_btns[side] as Button
		if view_side == side:
			b.add_theme_stylebox_override("normal", _sb(COL_INK, COL_INK, 1, 2, 12, 4))
			b.add_theme_stylebox_override("hover", _sb(COL_INK, COL_INK, 1, 2, 12, 4))
			b.add_theme_color_override("font_color", COL_PAPER)
			b.add_theme_color_override("font_hover_color", COL_PAPER)
		else:
			b.add_theme_stylebox_override("normal", _sb(COL_SURFACE, COL_LINE1, 1, 2, 12, 4))
			b.add_theme_stylebox_override("hover", _sb(COL_SURFACE, COL_G3, 1, 2, 12, 4))
			b.add_theme_color_override("font_color", COL_INK)
			b.add_theme_color_override("font_hover_color", COL_INK)


func _refresh_win_titles() -> void:
	var color_name := "蓝方" if view_side == 0 else "红方"
	if _win_title != null:
		_win_title.text = "%s胜率 · 逐回合（%s 视角）" % [color_name, _side_name(view_side)]


func _refresh_win_sub() -> void:
	var turns := _turns()
	if turns.is_empty():
		_win_sub.text = "没有可分析的回合"
		return
	var tr: Dictionary = turns[clampi(current_turn_idx, 0, turns.size() - 1)]
	var p0 := _p0(tr)
	_win_sub.text = "第 %d 回合结束时：%s 胜率 %d%%，%s %d%% · 视角：%s" % [
		int(tr.get("turn", 1)), _side_name(0), p0, _side_name(1), 100 - p0, _side_name(view_side)]


func _refresh_mini() -> void:
	var turns := _turns()
	if _mini_center == null:
		return
	if turns.is_empty():
		_mini_center.text = ""
		if _mini_pct0 != null:
			_mini_pct0.text = "--%"
		if _mini_pct1 != null:
			_mini_pct1.text = "--%"
		if _split_bar != null:
			_split_bar.set_data(50.0)
		return
	var tr: Dictionary = turns[clampi(current_turn_idx, 0, turns.size() - 1)]
	var p0 := _p0(tr)
	_mini_pct0.text = "%d%%" % p0
	_mini_pct1.text = "%d%%" % (100 - p0)
	_mini_center.text = "第 %d 回合" % int(tr.get("turn", 1))
	_split_bar.set_data(float(p0))


func _select_turn(idx: int, scroll_to_stepper: bool = false, seek: bool = true) -> void:
	var turns := _turns()
	if turns.is_empty():
		return
	current_turn_idx = clampi(idx, 0, turns.size() - 1)
	_stepper_reveal_hidden = false
	_win_chart.set_selected(current_turn_idx)
	_res_chart.set_selected(current_turn_idx)
	_refresh_win_sub()
	_refresh_mini()
	_refresh_key_nav()
	_refresh_stepper()
	_refresh_turn_rows_visual()
	if seek:
		_seek_replay()
	if scroll_to_stepper:
		_scroll_to_stepper()


func _scroll_to_stepper() -> void:
	if _scroll == null or _stepper_card == null:
		return
	call_deferred("_do_scroll_to_stepper")


func _do_scroll_to_stepper() -> void:
	if _scroll != null and _stepper_card != null and is_instance_valid(_scroll) \
			and is_instance_valid(_stepper_card):
		var y := int(_stepper_card.global_position.y - _scroll.global_position.y
			+ _scroll.scroll_vertical) - 8
		_scroll.scroll_vertical = maxi(0, y)


func _scroll_to_turn_row(idx: int) -> void:
	if _scroll == null or _turn_list == null:
		return
	call_deferred("_do_scroll_to_turn_row", idx)


func _do_scroll_to_turn_row(idx: int) -> void:
	if _scroll == null or _turn_list == null:
		return
	if not is_instance_valid(_scroll) or not is_instance_valid(_turn_list):
		return
	var row_y := _turn_list.row_y_for(idx)
	var y := int(_turn_list.global_position.y - _scroll.global_position.y
		+ _scroll.scroll_vertical + row_y) - 24
	_scroll.scroll_vertical = maxi(0, y)


func _set_view_side(side: int) -> void:
	side = clampi(side, 0, 1)
	if side == view_side:
		return
	view_side = side
	_stepper_reveal_hidden = false
	_update_persp_buttons()
	_refresh_win_titles()
	_win_chart.set_view_side(view_side)
	_res_chart.set_view_side(view_side)
	_refresh_win_sub()
	_refresh_mini()
	_refresh_key_nav()
	_refresh_stepper()
	if _turn_list != null and is_instance_valid(_turn_list):
		_turn_list.set_view_side(view_side)


func _step_turn(d: int) -> void:
	var n := _turns().size()
	if n <= 0:
		return
	_select_turn(clampi(current_turn_idx + d, 0, n - 1))


func _key_turn_indices() -> Array:
	var out: Array = []
	for tn_v in _key_turn_numbers():
		var idx := _index_of_turn(int(tn_v))
		if idx >= 0 and not out.has(idx):
			out.append(idx)
	return out


func _nav_key_turn(d: int) -> void:
	var keys := _key_turn_indices()
	if keys.is_empty():
		_step_turn(d)
		return
	var pos := keys.find(current_turn_idx)
	if pos < 0:
		var best := 0
		for i in range(keys.size()):
			if int(keys[i]) >= current_turn_idx:
				best = i
				break
			best = i
		pos = best
	else:
		pos = clampi(pos + d, 0, keys.size() - 1)
	_select_turn(int(keys[pos]))


func _toggle_all_collapsed() -> void:
	_collapsed_all = not _collapsed_all
	if _turn_toggle_btn != null:
		_turn_toggle_btn.text = "全部展开" if _collapsed_all else "全部收起"
	if _turn_list != null and is_instance_valid(_turn_list):
		_turn_list.set_collapsed(_collapsed_all)


func _on_chart_turn_clicked(idx: int) -> void:
	_select_turn(idx)


func _on_turn_clicked(turn_no: int) -> void:
	var idx := _index_of_turn(turn_no)
	if idx >= 0:
		_select_turn(idx, true, true)


func _on_table_row_clicked(idx: int) -> void:
	_select_turn(idx, true, true)


func _seek_replay() -> void:
	if screen_ref == null or not is_instance_valid(screen_ref):
		return
	var turns := _turns()
	if current_turn_idx < 0 or current_turn_idx >= turns.size():
		return
	var tr: Dictionary = turns[current_turn_idx]
	if screen_ref.has_method("_replay_seek_turn"):
		screen_ref.call("_replay_seek_turn", int(tr.get("turn", 1)), int(tr.get("actor", 0)))


func _locate_in_replay() -> void:
	_seek_replay()
	close()


func _refresh_key_nav() -> void:
	if _key_nav_host == null:
		return
	_clear_container(_key_nav_host)
	var keys := _key_turn_indices()
	var pos := keys.find(current_turn_idx)
	var lbl_txt := "关键回合 "
	var h_lbl := HBoxContainer.new()
	h_lbl.add_theme_constant_override("separation", 4)
	h_lbl.add_child(_label(lbl_txt, 13, COL_G1))
	var cur_s := str(pos + 1) if pos >= 0 else "—"
	h_lbl.add_child(_bold_label(cur_s, 16, COL_INK))
	h_lbl.add_child(_label("/ %d" % keys.size(), 13, COL_G1))
	h_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_key_nav_host.add_child(h_lbl)
	if not keys.is_empty():
		var chips := HBoxContainer.new()
		chips.add_theme_constant_override("separation", 6)
		chips.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		for ki_v in keys:
			var ki := int(ki_v)
			var tr: Dictionary = _turns()[ki] as Dictionary
			var tno := int(tr.get("turn", ki + 1))
			var active := ki == current_turn_idx
			var dot_txt := "● " if int(tr.get("actor", 0)) == 0 else "● "
			var b := _button(dot_txt + "T%d" % tno, Callable(self, "_on_turn_clicked").bind(tno),
				"ink" if active else "line", 30.0, 54.0)
			chips.add_child(b)
		_key_nav_host.add_child(chips)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_key_nav_host.add_child(sp)
	var prev_b := _button("上一个", Callable(self, "_nav_key_turn").bind(-1), "outline", 36.0, 70.0)
	var next_b := _button("下一个", Callable(self, "_nav_key_turn").bind(1), "ink", 36.0, 70.0)
	if pos < 0:
		prev_b.disabled = true
		next_b.disabled = true
	else:
		prev_b.disabled = pos <= 0
		next_b.disabled = pos >= keys.size() - 1
	# 无关键回合时退化为逐回合翻页
	if keys.is_empty():
		prev_b.disabled = current_turn_idx <= 0
		next_b.disabled = current_turn_idx >= _turns().size() - 1
	_key_nav_host.add_child(prev_b)
	_key_nav_host.add_child(next_b)
	_stepper_prev_btn = prev_b
	_stepper_next_btn = next_b


# =====================================================================
# 步进台（回合详情）
# =====================================================================

func _refresh_stepper() -> void:
	if _stepper_body == null:
		return
	_clear_container(_stepper_body)
	var turns := _turns()
	if turns.is_empty():
		_stepper_title = _label("没有回合数据", 22, COL_INK)
		_stepper_body.add_child(_stepper_title)
		return
	current_turn_idx = clampi(current_turn_idx, 0, turns.size() - 1)
	var tr: Dictionary = turns[current_turn_idx]
	var t := int(tr.get("turn", 1))
	var actor := int(tr.get("actor", 0))
	var is_first := bool(tr.get("is_first_rated", false))
	var score: Array = tr.get("score", [0, 0])
	var s0 := int(score[0]) if score.size() > 0 else 0
	var s1 := int(score[1]) if score.size() > 1 else 0
	var events := _turn_events(tr)
	var gains := _turn_gains(current_turn_idx, tr)

	var cols: BoxContainer = HBoxContainer.new() if not _narrow_mode else VBoxContainer.new()
	cols.add_theme_constant_override("separation", 26 if not _narrow_mode else 14)
	cols.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stepper_body.add_child(cols)

	# ---- 左：焦点卡图 ----
	var focus := _stepper_focus_card(tr, actor, events)
	if not _narrow_mode and not focus.is_empty():
		var art_v := VBoxContainer.new()
		art_v.add_theme_constant_override("separation", 8)
		art_v.custom_minimum_size = Vector2(150, 0)
		var art := _art_rect(focus.get("tex", null), 150.0, 209.0, 5)
		art.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		art_v.add_child(art)
		var art_name := _bold_label(String(focus.get("name", "")), 13, COL_INK)
		art_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		art_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		art_v.add_child(art_name)
		cols.add_child(art_v)

	# ---- 中：回合详情 ----
	var mid := VBoxContainer.new()
	mid.add_theme_constant_override("separation", 8)
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(mid)

	var hrow := HBoxContainer.new()
	hrow.add_theme_constant_override("separation", 10)
	mid.add_child(hrow)
	_stepper_title = _bold_label("第 %d 回合" % t, 24, COL_INK)
	hrow.add_child(_stepper_title)
	var actor_l := _bold_label("%s的回合" % ("蓝方" if actor == 0 else "红方"), 19, COL_INK)
	hrow.add_child(actor_l)

	# 比分 / 本回合得分 / 花费 / 手牌
	var line1 := HFlowContainer.new()
	line1.add_theme_constant_override("h_separation", 16)
	line1.add_theme_constant_override("v_separation", 4)
	mid.add_child(line1)
	var g1 := HBoxContainer.new()
	g1.add_theme_constant_override("separation", 6)
	g1.add_child(_label("打完比分", 13, COL_G1))
	g1.add_child(_bold_label(str(s0), 18, COL_ME))
	var colon := _label(":", 16, COL_G2)
	g1.add_child(colon)
	g1.add_child(_bold_label(str(s1), 18, COL_OPP))
	line1.add_child(g1)
	var g2 := HBoxContainer.new()
	g2.add_theme_constant_override("separation", 6)
	g2.add_child(_label("本回合", 13, COL_G1))
	var gain := int(gains[actor] if actor < gains.size() else 0)
	g2.add_child(_bold_label("%s +%d" % ["蓝方" if actor == 0 else "红方", gain], 13, _side_color(actor)))
	line1.add_child(g2)

	var line2 := HFlowContainer.new()
	line2.add_theme_constant_override("h_separation", 18)
	line2.add_theme_constant_override("v_separation", 4)
	mid.add_child(line2)
	var spend_g := HBoxContainer.new()
	spend_g.add_theme_constant_override("separation", 10)
	spend_g.add_child(_label("本回合花费", 13, COL_G1))
	spend_g.add_child(_label("蓝方 %d 法力、%d 符能" % [
		int(tr.get("mana_spent_side0", 0)), int(tr.get("power_spent_side0", 0))], 13, COL_ME))
	spend_g.add_child(_label("红方 %d 法力、%d 符能" % [
		int(tr.get("mana_spent_side1", 0)), int(tr.get("power_spent_side1", 0))], 13, COL_OPP))
	line2.add_child(spend_g)
	var hands_v: Array = tr.get("hands", [[], []])
	var h0: Array = hands_v[0] if hands_v.size() > 0 and typeof(hands_v[0]) == TYPE_ARRAY else []
	var h1: Array = hands_v[1] if hands_v.size() > 1 and typeof(hands_v[1]) == TYPE_ARRAY else []
	var hand_g := HBoxContainer.new()
	hand_g.add_theme_constant_override("separation", 10)
	hand_g.add_child(_label("回合末手牌", 13, COL_G1))
	hand_g.add_child(_label("蓝方 %d 张" % h0.size(), 13, COL_ME))
	hand_g.add_child(_label("红方 %d 张" % h1.size(), 13, COL_OPP))
	line2.add_child(hand_g)

	# 标签
	var tags := HFlowContainer.new()
	tags.add_theme_constant_override("h_separation", 6)
	tags.add_theme_constant_override("v_separation", 4)
	if bool(tr.get("is_key", false)):
		tags.add_child(_chip_box("高光回合", COL_G2, 12))
	var delta0 := int(tr.get("delta_pct", 0))
	if not is_first and absf(float(delta0)) >= 10.0:
		var benefit := 0 if delta0 > 0 else 1
		tags.add_child(_chip_box("%s转机" % ("蓝方" if benefit == 0 else "红方"),
			_side_color(benefit), 12))
	if tags.get_child_count() > 0:
		mid.add_child(tags)

	# 双方出牌清单
	var plays_host: BoxContainer = HBoxContainer.new() if not _narrow_mode else VBoxContainer.new()
	plays_host.add_theme_constant_override("separation", 0)
	plays_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_child(plays_host)
	var ev0: Array = events.get("0", []) as Array
	var ev1: Array = events.get("1", []) as Array
	plays_host.add_child(_build_plays_col(0, ev0, actor, not _narrow_mode))
	plays_host.add_child(_build_plays_col(1, ev1, actor, _narrow_mode))

	# 手牌：视角方明牌；对方默认折叠为虚线按钮，点击展开
	var shown_side := view_side
	var hidden_side := 1 - view_side
	var shown_hand: Array = h0 if shown_side == 0 else h1
	var hidden_hand: Array = h0 if hidden_side == 0 else h1
	mid.add_child(_build_hand_box(shown_side, shown_hand, true))
	if _pdf_mode or _stepper_reveal_hidden:
		mid.add_child(_build_hand_box(hidden_side, hidden_hand, true))
	else:
		var reveal_txt := "点击显示%s手牌" % ("蓝方" if hidden_side == 0 else "红方")
		var reveal_b := _button(reveal_txt, Callable(self, "_reveal_hidden_hand"), "line", 42.0)
		reveal_b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		reveal_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var rsb := StyleBoxFlat.new()
		rsb.bg_color = Color(0, 0, 0, 0)
		rsb.border_color = Color(_side_color(hidden_side).r, _side_color(hidden_side).g,
			_side_color(hidden_side).b, 0.55)
		rsb.set_border_width_all(1)
		rsb.set_corner_radius_all(3)
		rsb.content_margin_left = 12
		rsb.content_margin_right = 12
		rsb.content_margin_top = 8
		rsb.content_margin_bottom = 8
		reveal_b.add_theme_stylebox_override("normal", rsb)
		reveal_b.add_theme_stylebox_override("hover", rsb)
		reveal_b.add_theme_stylebox_override("pressed", rsb)
		reveal_b.add_theme_color_override("font_color", _side_color(hidden_side))
		reveal_b.add_theme_color_override("font_hover_color", _side_color(hidden_side))
		reveal_b.add_theme_color_override("font_pressed_color", _side_color(hidden_side))
		mid.add_child(reveal_b)

	# 手牌预估提示
	var hr_v: Variant = tr.get("hand_read", {})
	if typeof(hr_v) == TYPE_DICTIONARY and not (hr_v as Dictionary).is_empty():
		var hr: Dictionary = hr_v
		var hb_panel := PanelContainer.new()
		var hsb := StyleBoxFlat.new()
		hsb.bg_color = Color(COL_BRAND.r, COL_BRAND.g, COL_BRAND.b, 0.05)
		hsb.border_color = COL_BRAND
		hsb.border_width_left = 2
		hsb.content_margin_left = 12
		hsb.content_margin_right = 10
		hsb.content_margin_top = 7
		hsb.content_margin_bottom = 7
		hb_panel.add_theme_stylebox_override("panel", hsb)
		hb_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var htxt := "手牌预估：%s 握有 %s 的概率约 %d%%（手牌 %d 张 · 剩余 %d 张 · 下回合可用 %d 费）" % [
			_side_name(int(hr.get("side", 0))), String(hr.get("name", "")), int(hr.get("pct", 0)),
			int(hr.get("hand_n", 0)), int(hr.get("remaining", 0)), int(hr.get("next_mana", 0))]
		hb_panel.add_child(_label(htxt, 12, COL_G1, true))
		mid.add_child(hb_panel)

	# 比分/胜率变化摘要
	var prev_score: Array = [0, 0]
	if current_turn_idx > 0:
		var psc: Variant = (turns[current_turn_idx - 1] as Dictionary).get("score", [0, 0])
		if typeof(psc) == TYPE_ARRAY and (psc as Array).size() >= 2:
			prev_score = psc as Array
	var prev_p := _view_prob(tr)
	if current_turn_idx > 0:
		prev_p = _view_prob(turns[current_turn_idx - 1] as Dictionary)
	var cur_p := _view_prob(tr)
	var dview := _view_delta(tr)
	var summary_txt := ""
	if is_first:
		summary_txt = "打完比分 %d:%d；%s胜率 %d%%（基线）。" % [s0, s1, "蓝方" if view_side == 0 else "红方", cur_p]
	else:
		summary_txt = "比分 %d:%d → %d:%d；%s胜率 %d%% → %d%%（%+d%%）。" % [
			int(prev_score[0]), int(prev_score[1]), s0, s1,
			"蓝方" if view_side == 0 else "红方", prev_p, cur_p, dview]
	mid.add_child(_label(summary_txt, 14, COL_INK, true))
	if not _pdf_mode:
		var link_b := _button("在下方逐回合看 T%d ↓" % t, Callable(self, "_scroll_to_turn_row").bind(current_turn_idx),
			"ghost", 28.0)
		link_b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		link_b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		link_b.add_theme_color_override("font_color", COL_LINK)
		link_b.add_theme_color_override("font_hover_color", COL_INK)
		mid.add_child(link_b)

	# ---- 右：胜率变化 / 原因 / 打法倾向 ----
	var stats := _build_stats_col(tr, prev_p, cur_p, is_first, dview)
	if _narrow_mode:
		cols.add_child(stats)
	else:
		stats.custom_minimum_size = Vector2(228, 0)
		cols.add_child(stats)
	_allow_touch_scroll(_stepper_body)


func _reveal_hidden_hand() -> void:
	_stepper_reveal_hidden = true
	_refresh_stepper()


func _stepper_focus_card(tr: Dictionary, actor: int, events: Dictionary) -> Dictionary:
	var turn_no := int(tr.get("turn", 1))
	var h := _highlight_for_turn(turn_no)
	var cid := ""
	if not h.is_empty():
		var cv: Variant = h.get("card_cid", null)
		if cv != null:
			cid = String(cv)
	if cid != "":
		var tex := _card_tex(cid)
		if tex != null:
			return {"name": _card_full_name(cid), "tex": tex}
	var evs: Array = events.get(str(actor), []) as Array
	for pass_i in range(2):
		for ev_v in evs:
			var ev: Dictionary = ev_v
			var tex2: Variant = ev.get("tex", null)
			if tex2 == null:
				continue
			var act := String(ev.get("action", ""))
			if pass_i == 0 and not ["打出", "暗置", "翻开", "召出"].has(act):
				continue
			return {"name": String(ev.get("name", "")), "tex": tex2}
	return {}


func _build_plays_col(side: int, steps: Array, actor: int, with_left_border: bool) -> Control:
	var outer := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = COL_SURFACE
	sb.border_color = COL_LINE1
	sb.set_border_width_all(1)
	if with_left_border:
		sb.border_width_top = 1
	sb.set_corner_radius_all(0)
	sb.content_margin_left = 0
	sb.content_margin_right = 0
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	outer.add_theme_stylebox_override("panel", sb)
	outer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var root_v := VBoxContainer.new()
	root_v.add_theme_constant_override("separation", 0)
	outer.add_child(root_v)
	var top_bar := ColorRect.new()
	top_bar.color = _side_color(side)
	top_bar.custom_minimum_size = Vector2(0, 3)
	top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_v.add_child(top_bar)
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 12)
	m.add_theme_constant_override("margin_right", 12)
	m.add_theme_constant_override("margin_top", 8)
	m.add_theme_constant_override("margin_bottom", 10)
	root_v.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	m.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	head.add_child(_bold_label("蓝方" if side == 0 else "红方", 12, _side_color(side)))
	if side == actor:
		head.add_child(_label("行动方", 11, COL_G2))
	v.add_child(head)
	var shown := 0
	for step_v in steps:
		var step: Dictionary = step_v
		var nm := String(step.get("name", ""))
		var act := String(step.get("action", ""))
		if nm == "" and act == "":
			continue
		if nm == "":
			nm = act
			act = ""
		var tex_v: Variant = step.get("tex", null)
		if tex_v == null:
			continue
		if act == "抽牌" or act == "调度" or act == "弃置":
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		v.add_child(row)
		var tex: Variant = step.get("tex", null)
		if tex != null and tex is Texture2D:
			row.add_child(_art_rect(tex as Texture2D, 28.0, 39.0, 2))
		var tv := VBoxContainer.new()
		tv.add_theme_constant_override("separation", 0)
		tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(tv)
		if act != "":
			tv.add_child(_label(act, 11, COL_G2))
		var nl := _label(nm, 13, COL_INK)
		nl.clip_text = true
		nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tv.add_child(nl)
		shown += 1
	if shown == 0:
		v.add_child(_label("—", 13, COL_G3, false))
	return outer


func _hand_for(tr: Dictionary, side: int) -> Array:
	var hands_v: Array = tr.get("hands", [[], []])
	if side >= 0 and side < hands_v.size() and typeof(hands_v[side]) == TYPE_ARRAY:
		return hands_v[side] as Array
	return []


func _build_hand_box(side: int, cards: Array, visible: bool) -> Control:
	var col := _side_color(side)
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = COL_SURFACE if visible else Color(0, 0, 0, 0)
	sb.border_color = col
	sb.set_border_width_all(2 if visible else 1)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 9
	sb.content_margin_bottom = 10
	p.add_theme_stylebox_override("panel", sb)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	p.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	head.add_child(_bold_label("%s手牌" % ("蓝方" if side == 0 else "红方"), 13, col))
	head.add_child(_bold_label("%d 张" % cards.size(), 13, COL_G1))
	v.add_child(head)
	if cards.is_empty():
		v.add_child(_label("无", 12, COL_G3))
	else:
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 6)
		flow.add_theme_constant_override("v_separation", 6)
		v.add_child(flow)
		for cv in cards:
			flow.add_child(_hand_chip(String(cv)))
	return p


func _hand_chip(card_name: String) -> Control:
	var chip := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = COL_CHIP_BG
	sb.set_corner_radius_all(2)
	sb.content_margin_left = 3
	sb.content_margin_right = 6
	sb.content_margin_top = 0
	sb.content_margin_bottom = 0
	chip.add_theme_stylebox_override("panel", sb)
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	chip.add_child(h)
	var tex := _tex_by_name(card_name)
	if tex != null:
		var tr := TextureRect.new()
		tr.texture = tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.custom_minimum_size = Vector2(16, 22)
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_child(tr)
	var l := _bold_label(card_name, 12, COL_INK)
	l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(l)
	return chip


func _build_stats_col(tr: Dictionary, prev_p: int, cur_p: int, is_first: bool, dview: int) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL if _narrow_mode else Control.SIZE_SHRINK_END
	var delta_col := COL_G3
	if not is_first:
		if dview > 0:
			delta_col = _side_color(view_side)
		elif dview < 0:
			delta_col = _side_color(1 - view_side)
		else:
			delta_col = COL_G2
	var num_row := HBoxContainer.new()
	num_row.add_theme_constant_override("separation", 1)
	v.add_child(num_row)
	if is_first:
		var dash := _bold_label("—", 50, COL_G3)
		num_row.add_child(dash)
	else:
		var big_num := _bold_label("%+d" % dview, 56, delta_col)
		num_row.add_child(big_num)
		var pct_l := _bold_label("%", 24, delta_col)
		pct_l.size_flags_vertical = Control.SIZE_SHRINK_END
		num_row.add_child(pct_l)
	var sub_l := _label("%s胜率变化" % ("蓝方" if view_side == 0 else "红方"), 13, COL_G1)
	v.add_child(sub_l)

	var pc_m := MarginContainer.new()
	pc_m.add_theme_constant_override("margin_top", 12)
	pc_m.add_theme_constant_override("margin_bottom", 2)
	v.add_child(pc_m)
	var pc_row := HBoxContainer.new()
	pc_row.add_theme_constant_override("separation", 8)
	pc_m.add_child(pc_row)
	if is_first:
		pc_row.add_child(_bold_label("基线 %d%%" % cur_p, 20, COL_INK))
	else:
		pc_row.add_child(_bold_label("%d%%" % prev_p, 20, COL_INK))
		pc_row.add_child(_label("→", 16, COL_G3))
		pc_row.add_child(_bold_label("%d%%" % cur_p, 20, COL_INK))
	var bar := SimpleBar.new()
	bar.custom_minimum_size = Vector2(0, 6)
	bar.set_value(float(cur_p), _side_color(view_side), _side_color(1 - view_side), 1, false)
	v.add_child(bar)

	# 原因
	var reason := String(tr.get("reason_text", ""))
	var cause := String(tr.get("primary_cause", ""))
	if reason != "" or cause != "":
		var cm := MarginContainer.new()
		cm.add_theme_constant_override("margin_top", 18)
		v.add_child(cm)
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 0)
		cm.add_child(cv)
		cv.add_child(_dash_line())
		var head_txt := reason if reason != "" else _cause_label(cause)
		var rl := _label(head_txt, 13, COL_INK, true)
		rl.custom_minimum_size = Vector2(0, 30)
		rl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		cv.add_child(rl)
		if reason != "" and cause != "" and reason.find(_cause_label(cause)) < 0:
			var cl := _label("主因：%s" % _cause_label(cause), 12, COL_G2)
			cv.add_child(cl)
		cv.add_child(_dash_line())

	# 打法倾向
	var th_v: Variant = tr.get("tactic_history", {})
	if typeof(th_v) == TYPE_DICTIONARY and not (th_v as Dictionary).is_empty():
		var th: Dictionary = th_v
		var tm := MarginContainer.new()
		tm.add_theme_constant_override("margin_top", 16)
		v.add_child(tm)
		var tv := VBoxContainer.new()
		tv.add_theme_constant_override("separation", 4)
		tm.add_child(tv)
		tv.add_child(_label("类似局面里，玩家这一回合的选择倾向：", 13, COL_G2, true))
		var opts: Array = th.get("options", []) as Array
		var first := true
		for o_v in opts:
			if typeof(o_v) != TYPE_DICTIONARY:
				continue
			var o: Dictionary = o_v
			var action := String(o.get("action", ""))
			var pct := int(o.get("pct", 0))
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 10)
			tv.add_child(row)
			var al := _label(action, 13, COL_INK if first else COL_G1)
			if _font_bold != null and first:
				al.add_theme_font_override("font", _font_bold)
			al.custom_minimum_size = Vector2(68, 0)
			row.add_child(al)
			var tb := SimpleBar.new()
			tb.custom_minimum_size = Vector2(0, 8)
			tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			tb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			tb.set_value(float(pct), COL_INK if first else COL_G2, Color(COL_INK.r, COL_INK.g, COL_INK.b, 0.10), 4, false)
			row.add_child(tb)
			var pl := _bold_label("%d%%" % pct, 13, COL_INK)
			pl.custom_minimum_size = Vector2(38, 0)
			pl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			row.add_child(pl)
			first = false
		tv.add_child(_label("来自相似局面的历史结果，不是算出来的最佳走法", 12, COL_G2, true))
	return v


func _build_axis_rows() -> Array:
	var turns := _turns()
	var out: Array = []
	var skip_axis_actions := ["抽牌", "调度", "撤销"]
	for i in range(turns.size()):
		var tr: Dictionary = turns[i]
		var events := _turn_events(tr)
		var gains := _turn_gains(i, tr)
		var row := {"left": [], "right": [], "key": _key_turn_numbers().has(int(tr.get("turn", i + 1)))}
		for side in [0, 1]:
			var arr: Array = []
			if int(gains[side]) > 0:
				arr.append({"badge": "+%d 分" % int(gains[side]), "side": side})
			for ev_v in (events.get(str(side), []) as Array):
				var ev: Dictionary = ev_v
				var act := String(ev.get("action", ""))
				if skip_axis_actions.has(act):
					continue
				var nm := String(ev.get("name", ""))
				if nm == "":
					continue
				var tex_v: Variant = ev.get("tex", null)
				var disp := nm
				if tex_v == null:
					disp = (act if nm == act else (act + " " + nm)).strip_edges()
					if disp == "":
						disp = nm
				arr.append({"name": disp, "action": act, "tex": tex_v, "side": side})
			if side == 0:
				row["left"] = arr
			else:
				row["right"] = arr
		out.append(row)
	return out


func _populate_turn_table() -> void:
	_clear_container(_turn_table_host)
	_turn_rows.clear()
	_turn_list = null
	var turns := _turns()
	if turns.is_empty():
		_turn_table_host.add_child(_label("没有回合数据", 12, COL_G3))
		return
	var rows := _build_axis_rows()
	var lst := TurnAxisList.new()
	lst.font = _font_reg
	lst.font_bold = _font_bold
	lst.set_data(turns, _names(), view_side, current_turn_idx, rows, _collapsed_all)
	lst.turn_clicked.connect(_on_table_row_clicked)
	_turn_table_host.add_child(lst)
	_turn_list = lst
	for i in range(turns.size()):
		_turn_rows.append({"idx": i, "idx_i": i})
	_allow_touch_scroll(_turn_table_host)


func _refresh_turn_rows_visual() -> void:
	if _turn_list != null and is_instance_valid(_turn_list):
		_turn_list.set_selected(current_turn_idx)
		_turn_list.queue_redraw()


# ---------- 输入 ----------

func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventKey:
		var key := event as InputEventKey
		if not key.pressed or key.echo:
			return
		if key.keycode == KEY_ESCAPE:
			close()
			get_viewport().set_input_as_handled()
		elif key.keycode == KEY_LEFT:
			_step_turn(-1)
			get_viewport().set_input_as_handled()
		elif key.keycode == KEY_RIGHT:
			_step_turn(1)
			get_viewport().set_input_as_handled()


func close() -> void:
	closed.emit()
	if is_instance_valid(self):
		queue_free()


# =====================================================================
# 导出 PDF（离屏渲染整份报告 → A4 分页 JPEG → 手写 PDF 1.4）
# =====================================================================

func _default_pdf_filename() -> String:
	var nm := _names()
	var a := String(nm[0]) if nm.size() > 0 else "P1"
	var b := String(nm[1]) if nm.size() > 1 else "P2"
	for ch in ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"]:
		a = a.replace(ch, "_")
		b = b.replace(ch, "_")
	return "对局复盘_%s_vs_%s.pdf" % [a, b]


func _open_export_pdf_dialog() -> void:
	if _exporting:
		return
	if _export_dialog == null:
		_export_dialog = FileDialog.new()
		_export_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_export_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		_export_dialog.filters = PackedStringArray(["*.pdf ; PDF 报告"])
		_export_dialog.title = "导出复盘 PDF"
		_export_dialog.size = Vector2i(920, 620)
		_export_dialog.file_selected.connect(_on_export_pdf_selected)
		add_child(_export_dialog)
	var dir := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	if dir == "" or not DirAccess.dir_exists_absolute(dir):
		dir = ProjectSettings.globalize_path("user://")
	_export_dialog.current_dir = dir
	_export_dialog.current_file = _default_pdf_filename()
	_export_dialog.popup_centered_ratio(0.72)


func _set_export_msg(txt: String, show: bool = true) -> void:
	if _export_msg != null:
		_export_msg.text = txt
		_export_msg.visible = show


func _on_export_pdf_selected(path: String) -> void:
	if _exporting:
		return
	_exporting = true
	var old_txt := _export_btn.text if _export_btn != null else "导出 PDF"
	if _export_btn != null:
		_export_btn.disabled = true
		_export_btn.text = "导出中…"
	_set_export_msg("")
	var res: Dictionary = await export_pdf_to_path(path)
	_exporting = false
	if not is_instance_valid(self):
		return
	if bool(res.get("ok", false)):
		_set_export_msg("已导出 %d 页 → %s" % [int(res.get("pages", 0)), String(res.get("path", "")).get_file()])
		if _export_btn != null:
			_export_btn.disabled = false
			_export_btn.text = "导出成功 ✓"
		await get_tree().create_timer(2.4).timeout
		if is_instance_valid(self) and _export_btn != null:
			_export_btn.text = old_txt
	else:
		_set_export_msg("导出失败：%s" % String(res.get("error", "未知错误")))
		if _export_btn != null:
			_export_btn.disabled = false
			_export_btn.text = old_txt


## 把当前分析渲染为 PDF：离屏 SubViewport 渲染整份报告，按 A4 比例切片后写入 PDF。
## 返回 {ok, path, pages, error}。
func export_pdf_to_path(path_arg: String) -> Dictionary:
	var out_path := path_arg.strip_edges()
	if out_path == "":
		return {"ok": false, "error": "路径为空"}
	if not out_path.to_lower().ends_with(".pdf"):
		out_path += ".pdf"
	if not is_inside_tree():
		return {"ok": false, "error": "面板不在场景树中"}
	var vp := SubViewport.new()
	vp.size = Vector2i(PDF_RENDER_W, 1100)
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var off: Variant = (get_script() as GDScript).new()
	off.name = "PdfReport"
	off._pdf_mode = true
	off.view_side = view_side
	var cur_turn_no := 1
	var turns := _turns()
	if current_turn_idx >= 0 and current_turn_idx < turns.size():
		cur_turn_no = int((turns[current_turn_idx] as Dictionary).get("turn", 1))
	off.configure(analysis, replay_data, null, cur_turn_no)
	vp.add_child(off)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_instance_valid(off) or off._page == null:
		vp.queue_free()
		return {"ok": false, "error": "无法创建离屏报告"}
	var need_h := int(ceil((off._page as Control).get_combined_minimum_size().y)) + 4
	need_h = clampi(need_h, 300, 16000)
	vp.size = Vector2i(PDF_RENDER_W, need_h)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var full: Image = vp.get_texture().get_image()
	if full == null or full.is_empty():
		vp.queue_free()
		return {"ok": false, "error": "离屏渲染失败"}
	if full.get_width() != PDF_RENDER_W:
		var new_h := int(round(float(full.get_height()) * float(PDF_RENDER_W) / float(maxi(1, full.get_width()))))
		full.resize(PDF_RENDER_W, new_h, Image.INTERPOLATE_BILINEAR)
	full.convert(Image.FORMAT_RGB8)
	var jpgs: Array = []
	var total_h := full.get_height()
	var y := 0
	while y < total_h:
		var ph := mini(PDF_PAGE_H, total_h - y)
		var page_img := Image.create(PDF_RENDER_W, PDF_PAGE_H, false, Image.FORMAT_RGB8)
		page_img.fill(Color("#faf5f2"))
		var region: Image = full.get_region(Rect2i(0, y, PDF_RENDER_W, ph))
		page_img.blit_rect(region, Rect2i(0, 0, PDF_RENDER_W, ph), Vector2i(0, 0))
		jpgs.append(page_img.save_jpg_to_buffer(0.86))
		y += PDF_PAGE_H
	vp.queue_free()
	if jpgs.is_empty():
		return {"ok": false, "error": "没有可导出的页面"}
	var res := _write_pdf_from_jpgs(out_path, jpgs)
	res["path"] = out_path
	return res


func _write_pdf_from_jpgs(out_path: String, jpgs: Array) -> Dictionary:
	var f := FileAccess.open(out_path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "无法写入文件（目录不存在或无权限）", "pages": 0}
	var page_w_pt := 595.28
	var page_h_pt := 841.89
	var page_count := jpgs.size()
	var obj_offsets: Dictionary = {}
	f.store_string("%PDF-1.4\n")
	f.store_buffer(PackedByteArray([0x25, 0xE2, 0xE3, 0xCF, 0xD3, 0x0A]))
	obj_offsets[1] = f.get_position()
	f.store_string("1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n")
	var kids: Array = []
	for i in range(page_count):
		kids.append("%d 0 R" % (3 + i * 3))
	obj_offsets[2] = f.get_position()
	f.store_string("2 0 obj\n<< /Type /Pages /Kids [%s] /Count %d >>\nendobj\n" % [" ".join(kids), page_count])
	for i in range(page_count):
		var page_id := 3 + i * 3
		var content_id := page_id + 1
		var img_id := page_id + 2
		obj_offsets[page_id] = f.get_position()
		f.store_string("%d 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 %.2f %.2f] /Resources << /XObject << /Im0 %d 0 R >> >> /Contents %d 0 R >>\nendobj\n" % [page_id, page_w_pt, page_h_pt, img_id, content_id])
		var content := "q %.2f 0 0 %.2f 0 0 cm /Im0 Do Q\n" % [page_w_pt, page_h_pt]
		obj_offsets[content_id] = f.get_position()
		f.store_string("%d 0 obj\n<< /Length %d >>\nstream\n%s\nendstream\nendobj\n" % [content_id, content.to_utf8_buffer().size(), content])
		var jpg: PackedByteArray = jpgs[i] as PackedByteArray
		obj_offsets[img_id] = f.get_position()
		f.store_string("%d 0 obj\n<< /Type /XObject /Subtype /Image /Width %d /Height %d /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length %d >>\nstream\n" % [img_id, PDF_RENDER_W, PDF_PAGE_H, jpg.size()])
		f.store_buffer(jpg)
		f.store_string("\nendstream\nendobj\n")
	var max_id := 2 + page_count * 3
	var xref_pos := f.get_position()
	f.store_string("xref\n0 %d\n" % (max_id + 1))
	f.store_string("0000000000 65535 f \n")
	for id in range(1, max_id + 1):
		f.store_string("%010d 00000 n \n" % int(obj_offsets.get(id, 0)))
	f.store_string("trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % [max_id + 1, xref_pos])
	f.close()
	return {"ok": true, "pages": page_count}


class FitArt extends Control:
	var tex: Texture2D = null
	var focus_y: float = 0.5

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if tex == null or size.x <= 0.0 or size.y <= 0.0:
			return
		var tw := float(tex.get_width())
		var th := float(tex.get_height())
		# 完整显示整张卡图（等比 contain，不裁切）
		var k := minf(size.x / tw, size.y / th)
		var dw := tw * k
		var dh := th * k
		var ox := (size.x - dw) * 0.5
		var oy := (size.y - dh) * 0.5
		draw_texture_rect(tex, Rect2(ox, oy, dw, dh), false)


# =====================================================================
# 小控件：圆角进度条 / 虚线 / 胜率条
# =====================================================================
class SimpleBar extends Control:
	var pct: float = 0.0
	var fill_color: Color = Color("#2d5f8b")
	var track_color: Color = Color(0, 0, 0, 0)
	var from_right: bool = false
	var radius: int = 2

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_value(p_pct: float, p_fill: Color, p_track: Color = Color(0, 0, 0, 0),
			p_radius: int = 2, p_anchor_right: bool = false) -> void:
		pct = p_pct
		fill_color = p_fill
		track_color = p_track
		radius = p_radius
		from_right = p_anchor_right
		queue_redraw()

	func _mk(c: Color) -> StyleBoxFlat:
		var s := StyleBoxFlat.new()
		s.bg_color = c
		s.set_corner_radius_all(radius)
		return s

	func _draw() -> void:
		if size.x <= 0.0 or size.y <= 0.0:
			return
		if track_color.a > 0.0:
			draw_style_box(_mk(track_color), Rect2(Vector2.ZERO, size))
		var w := size.x * clampf(pct, 0.0, 100.0) / 100.0
		if w <= 0.5:
			return
		var x := size.x - w if from_right else 0.0
		draw_style_box(_mk(fill_color), Rect2(x, 0.0, w, size.y))


class DashedLine extends Control:
	var line_color: Color = Color("#c6beb5")

	func _init() -> void:
		custom_minimum_size = Vector2(0, 1)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var y := 0.5
		var x := 0.0
		while x < size.x:
			var x2 := minf(size.x, x + 4.0)
			draw_line(Vector2(x, y), Vector2(x2, y), line_color, 1.0, true)
			x += 7.0


class SplitBar extends Control:
	var p0: float = 50.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_data(p: float) -> void:
		p0 = clampf(p, 0.0, 100.0)
		queue_redraw()

	func _draw() -> void:
		if size.x <= 0.0 or size.y <= 0.0:
			return
		var h := size.y
		var rad := int(h * 0.5)
		var base := StyleBoxFlat.new()
		base.bg_color = Color("#e5dfd7")
		base.set_corner_radius_all(rad)
		draw_style_box(base, Rect2(Vector2.ZERO, size))
		var w0 := size.x * p0 / 100.0
		var w1 := size.x - w0
		if w0 > 0.5:
			var s0 := StyleBoxFlat.new()
			s0.bg_color = Color("#2d5f8b")
			s0.corner_radius_top_left = rad
			s0.corner_radius_bottom_left = rad
			draw_style_box(s0, Rect2(0.0, 0.0, w0, h))
		if w1 > 0.5:
			var s1 := StyleBoxFlat.new()
			s1.bg_color = Color("#ae4a25")
			s1.corner_radius_top_right = rad
			s1.corner_radius_bottom_right = rad
			draw_style_box(s1, Rect2(w0, 0.0, w1, h))
		# 中线 50% 细白线
		draw_rect(Rect2(size.x * 0.5 - 1.0, 0.0, 2.0, h), Color("#fffdfb"), true)


# =====================================================================
# 胜率逐回合曲线（对齐符文知知：橙色选中列 / 虚线 50% / 关键回合 T 标记 / 回合+比分横轴）
# =====================================================================
class WinRateChart extends Control:
	signal turn_clicked(idx: int)

	var turns: Array = []
	var names: Array = []
	var view_side: int = 0
	var selected: int = 0
	var hover: int = -1
	var font: Font = null
	var font_bold: Font = null
	var accent: Color = Color("#2d5f8b")
	var key_turns: Array = []

	func _init() -> void:
		custom_minimum_size = Vector2(0, 348)
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_EXIT:
			hover = -1
			queue_redraw()

	func set_data(p_turns: Array, p_names: Array, side: int, p_key_turns: Array = []) -> void:
		turns = p_turns
		names = p_names
		view_side = clampi(side, 0, 1)
		key_turns = p_key_turns
		accent = Color("#2d5f8b") if view_side == 0 else Color("#ae4a25")
		queue_redraw()

	func set_view_side(side: int) -> void:
		view_side = clampi(side, 0, 1)
		accent = Color("#2d5f8b") if view_side == 0 else Color("#ae4a25")
		queue_redraw()

	func set_selected(idx: int) -> void:
		selected = clampi(idx, 0, maxi(0, turns.size() - 1))
		queue_redraw()

	func _p_view(idx: int) -> float:
		var tr: Dictionary = turns[idx]
		var p := clampf(float(tr.get("prob0_pct", 50)) / 100.0, 0.0, 1.0)
		return p if view_side == 0 else 1.0 - p

	func _plot_rect() -> Rect2:
		var left := 42.0
		var right := 18.0
		var top := 44.0
		var bottom := 62.0
		return Rect2(left, top, maxf(20.0, size.x - left - right),
			maxf(20.0, size.y - top - bottom))

	func _x_at(idx: int, r: Rect2) -> float:
		var n := turns.size()
		if n <= 0:
			return r.position.x + r.size.x * 0.5
		return r.position.x + r.size.x * (float(idx) + 0.5) / float(n)

	func _y_at(p: float, r: Rect2) -> float:
		return r.position.y + r.size.y * (1.0 - clampf(p, 0.0, 1.0))

	func _draw_bold(f: Font, pos: Vector2, txt: String, sz: int, col: Color,
			align: int = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0) -> void:
		var fb: Font = font_bold if font_bold != null else f
		draw_string(fb, pos, txt, align, width, sz, col)

	func _draw_dash_h(x1: float, x2: float, y: float, col: Color, width: float = 1.0) -> void:
		var x := x1
		while x < x2:
			var x2s := minf(x2, x + 4.0)
			draw_line(Vector2(x, y), Vector2(x2s, y), col, width, true)
			x += 7.0

	func _fill_quad(x1: float, x2: float, y1: float, y2: float, yb: float, col: Color) -> void:
		if absf(x2 - x1) < 0.01:
			return
		var poly := PackedVector2Array([Vector2(x1, y1), Vector2(x2, y2), Vector2(x2, yb), Vector2(x1, yb)])
		draw_colored_polygon(poly, col)

	func _draw() -> void:
		if turns.is_empty():
			return
		var f: Font = font if font != null else get_theme_default_font()
		if f == null:
			f = ThemeDB.fallback_font
		var r := _plot_rect()
		var n := turns.size()
		var col_view := Color("#2d5f8b") if view_side == 0 else Color("#ae4a25")
		var col_other := Color("#ae4a25") if view_side == 0 else Color("#2d5f8b")
		var cw := r.size.x / float(n)

		# 选中列橙色底
		if selected >= 0 and selected < n:
			draw_rect(Rect2(r.position.x + cw * float(selected), r.position.y - 8.0, cw, r.size.y + 22.0),
				Color(0.882, 0.447, 0.082, 0.10), true)
		if hover >= 0 and hover < n and hover != selected:
			draw_rect(Rect2(r.position.x + cw * float(hover), r.position.y - 8.0, cw, r.size.y + 22.0),
				Color(0.078, 0.078, 0.075, 0.035), true)

		# 横向网格
		for pct in [0, 25, 75, 100]:
			var y := _y_at(float(pct) / 100.0, r)
			draw_line(Vector2(r.position.x, y), Vector2(r.end.x, y), Color("#e5dfd7"), 1.0, true)
		var y50 := _y_at(0.5, r)
		_draw_dash_h(r.position.x, r.end.x, y50, Color("#141413"), 1.1)
		var labels := ["100%", "75", "50", "25", "0"]
		for j in range(labels.size()):
			var yv := _y_at(1.0 - float(j) / 4.0, r)
			draw_string(f, Vector2(0.0, yv + 4.0), labels[j], HORIZONTAL_ALIGNMENT_RIGHT,
				r.position.x - 8.0, 11, Color("#6b6560"))

		# 面积填充：50% 以上用视角方色，以下用对方色
		var fill_v := Color(col_view.r, col_view.g, col_view.b, 0.15)
		var fill_o := Color(col_other.r, col_other.g, col_other.b, 0.15)
		for i in range(n - 1):
			var p1 := _p_view(i)
			var p2 := _p_view(i + 1)
			var x1 := _x_at(i, r)
			var x2 := _x_at(i + 1, r)
			var y1 := _y_at(p1, r)
			var y2 := _y_at(p2, r)
			var d1 := p1 - 0.5
			var d2 := p2 - 0.5
			if d1 * d2 < 0.0:
				var t := (0.5 - p1) / (p2 - p1)
				var xm := x1 + (x2 - x1) * t
				_fill_quad(x1, xm, y1, y50, y50, fill_v if d1 > 0.0 else fill_o)
				_fill_quad(xm, x2, y50, y2, y50, fill_v if d2 > 0.0 else fill_o)
			elif absf(d1) > 0.0001:
				_fill_quad(x1, x2, y1, y2, y50, fill_v if d1 > 0.0 else fill_o)

		# 折线
		var pts := PackedVector2Array()
		for i in range(n):
			pts.append(Vector2(_x_at(i, r), _y_at(_p_view(i), r)))
		if n >= 2:
			draw_polyline(pts, Color("#141413"), 2.0, true)
		# 选中回合前一段加粗着色
		if selected > 0 and selected < n:
			var trs: Dictionary = turns[selected]
			var dv := int(trs.get("delta_pct", 0))
			if view_side == 1:
				dv = -dv
			var seg_col := col_view if dv >= 0 else col_other
			draw_line(pts[selected - 1], pts[selected], seg_col, 4.2, true)

		# 数据点 + 关键回合 T 标记
		for i in range(n):
			var tr: Dictionary = turns[i]
			var x := _x_at(i, r)
			var y := _y_at(_p_view(i), r)
			var is_key := key_turns.has(int(tr.get("turn", i + 1))) if not key_turns.is_empty() else bool(tr.get("is_key", false))
			if is_key:
				var txt := "T%d" % int(tr.get("turn", i + 1))
				var ts := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
				var w := maxf(28.0, ts.x + 14.0)
				var h := 19.0
				var box := Rect2(x - w * 0.5, y - h * 0.5, w, h)
				var sb := StyleBoxFlat.new()
				sb.set_corner_radius_all(10)
				sb.set_border_width_all(2 if i == selected else 1)
				if i == selected:
					sb.bg_color = Color("#e17215")
					sb.border_color = Color("#e17215")
				else:
					sb.bg_color = Color("#fffdfb")
					sb.border_color = Color("#141413")
				draw_style_box(sb, box)
				draw_string(f, Vector2(box.position.x, box.position.y + 14.0), txt,
					HORIZONTAL_ALIGNMENT_CENTER, w, 12,
					Color("#141413"))
			else:
				draw_circle(Vector2(x, y), 2.8, Color("#141413"))
				if i == selected:
					draw_arc(Vector2(x, y), 6.0, 0.0, TAU, 20, Color("#e17215"), 2.0, true)

		# 选中回合深色提示
		if selected >= 0 and selected < n:
			var tr2: Dictionary = turns[selected]
			var txt2 := "第 %d 回合 %d%%" % [int(tr2.get("turn", selected + 1)),
				int(round(_p_view(selected) * 100.0))]
			var ts2 := f.get_string_size(txt2, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
			var bw := ts2.x + 16.0
			var bh := 23.0
			var sx := _x_at(selected, r)
			var sy := _y_at(_p_view(selected), r) - 42.0
			sy = clampf(sy, r.position.y - 2.0, r.end.y - bh)
			var bx := clampf(sx - bw * 0.5, r.position.x + 2.0, r.end.x - bw - 2.0)
			var tip_sb := StyleBoxFlat.new()
			tip_sb.bg_color = Color("#141413")
			tip_sb.set_corner_radius_all(2)
			draw_style_box(tip_sb, Rect2(bx, sy, bw, bh))
			draw_string(f, Vector2(bx, sy + 16.0), txt2, HORIZONTAL_ALIGNMENT_CENTER, bw, 12,
				Color("#faf5f2"))

		# 横轴：回合 + 比分
		draw_string(f, Vector2(0.0, r.end.y + 20.0), "回合", HORIZONTAL_ALIGNMENT_RIGHT,
			r.position.x - 8.0, 11, Color("#6b6560"))
		draw_string(f, Vector2(0.0, r.end.y + 37.0), "比分", HORIZONTAL_ALIGNMENT_RIGHT,
			r.position.x - 8.0, 11, Color("#6b6560"))
		var prev_sc := [-1, -1]
		for i in range(n):
			var tr3: Dictionary = turns[i]
			var cx := _x_at(i, r)
			var actor := int(tr3.get("actor", 0))
			var tcol := Color("#2d5f8b") if actor == 0 else Color("#ae4a25")
			draw_rect(Rect2(cx - 7.0, r.end.y + 10.0, 14.0, 3.0), tcol, true)
			var tno := str(int(tr3.get("turn", i + 1)))
			var num_col := Color("#141413") if i == selected else Color("#4a4744")
			if i == selected:
				_draw_bold(f, Vector2(cx - 20.0, r.end.y + 30.0), tno, 12, num_col,
					HORIZONTAL_ALIGNMENT_CENTER, 40.0)
			else:
				draw_string(f, Vector2(cx - 20.0, r.end.y + 30.0), tno,
					HORIZONTAL_ALIGNMENT_CENTER, 40.0, 12, num_col)
			var sc: Array = tr3.get("score", [0, 0])
			var a := int(sc[0]) if sc.size() > 0 else 0
			var b := int(sc[1]) if sc.size() > 1 else 0
			if a != int(prev_sc[0]) or b != int(prev_sc[1]):
				prev_sc = [a, b]
				var sa := str(a)
				var sb_s := str(b)
				var w_a := f.get_string_size(sa, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
				var w_c := f.get_string_size(":", HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
				var w_b := f.get_string_size(sb_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
				var total_w := w_a + w_c + w_b + 2.0
				var sx2 := cx - total_w * 0.5
				var sy2 := r.end.y + 46.0
				draw_string(f, Vector2(sx2, sy2), sa, HORIZONTAL_ALIGNMENT_LEFT, -1, 11,
					Color("#2d5f8b") if a > b else Color("#6b6560"))
				draw_string(f, Vector2(sx2 + w_a + 1.0, sy2), ":", HORIZONTAL_ALIGNMENT_LEFT, -1, 11,
					Color("#6b6560"))
				draw_string(f, Vector2(sx2 + w_a + w_c + 2.0, sy2), sb_s,
					HORIZONTAL_ALIGNMENT_LEFT, -1, 11,
					Color("#ae4a25") if b > a else Color("#6b6560"))

	func _nearest_turn(x: float) -> int:
		var n := turns.size()
		if n <= 0:
			return -1
		var r := _plot_rect()
		var cw := r.size.x / float(n)
		var idx := int(floor((x - r.position.x) / maxf(1.0, cw)))
		return clampi(idx, 0, n - 1)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			var idx := _nearest_turn((event as InputEventMouseMotion).position.x)
			if idx != hover:
				hover = idx
				queue_redraw()
		elif event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
				var idx2 := _nearest_turn(mb.position.x)
				if idx2 >= 0:
					turn_clicked.emit(idx2)
					accept_event()# =====================================================================
# 资源差距走势（比分 / 场面战力 / 符文 / 手牌 差值）
# =====================================================================
class ResourceChart extends Control:
	signal turn_clicked(idx: int)

	const SERIES := [
		["score_diff", "比分", Color("#8f631c")],
		["might_diff", "战力", Color("#2d5f8b")],
		["rune_diff", "符文", Color("#2f6b56")],
		["hand_diff", "手牌", Color("#6b4b8a")],
	]

	var rows: Array = []
	var names: Array = []
	var view_side: int = 0
	var selected: int = 0
	var hover: int = -1
	var font: Font = null
	var font_bold: Font = null

	func _init() -> void:
		custom_minimum_size = Vector2(0, 220)
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_EXIT:
			hover = -1
			queue_redraw()

	func set_data(p_rows: Array, p_names: Array, side: int) -> void:
		rows = p_rows
		names = p_names
		view_side = clampi(side, 0, 1)
		queue_redraw()

	func set_view_side(side: int) -> void:
		view_side = clampi(side, 0, 1)
		queue_redraw()

	func set_selected(idx: int) -> void:
		selected = idx
		queue_redraw()

	func _sign() -> float:
		return 1.0 if view_side == 0 else -1.0

	func _val(row: Dictionary, key: String) -> float:
		return float(row.get(key, 0)) * _sign()

	func _plot_rect() -> Rect2:
		var left := 38.0
		var right := 14.0
		var top := 16.0
		var bottom := 30.0
		return Rect2(left, top, maxf(20.0, size.x - left - right),
			maxf(20.0, size.y - top - bottom))

	func _x_at(idx: int, r: Rect2) -> float:
		var n := rows.size()
		if n <= 0:
			return r.position.x + r.size.x * 0.5
		return r.position.x + r.size.x * (float(idx) + 0.5) / float(n)

	func _y_at(v: float, r: Rect2, max_abs: float) -> float:
		return r.position.y + r.size.y * (0.5 - 0.5 * clampf(v / max_abs, -1.0, 1.0))

	func _draw() -> void:
		if rows.is_empty():
			return
		var f: Font = font if font != null else get_theme_default_font()
		if f == null:
			f = ThemeDB.fallback_font
		var max_abs := 1.0
		for rv in rows:
			var row: Dictionary = rv
			for sp in SERIES:
				max_abs = maxf(max_abs, absf(_val(row, String(sp[0]))))
		max_abs = ceilf(max_abs)
		var r := _plot_rect()
		for tv_v in [max_abs, 0.0, -max_abs]:
			var tv := float(tv_v)
			var y := _y_at(tv, r, max_abs)
			if is_zero_approx(tv):
				var x := r.position.x
				while x < r.end.x:
					draw_line(Vector2(x, y), Vector2(minf(r.end.x, x + 4.0), y),
						Color(0.078, 0.078, 0.075, 0.35), 1.0, true)
					x += 7.0
			else:
				draw_line(Vector2(r.position.x, y), Vector2(r.end.x, y), Color("#e5dfd7"), 1.0, true)
			var lab := ("%+d" % int(tv)) if not is_zero_approx(tv) else "0"
			draw_string(f, Vector2(0.0, y + 4.0), lab, HORIZONTAL_ALIGNMENT_RIGHT,
				r.position.x - 8.0, 11, Color("#6b6560"))
		var n := rows.size()
		if selected >= 0 and selected < n:
			var sx := _x_at(selected, r)
			draw_line(Vector2(sx, r.position.y), Vector2(sx, r.end.y),
				Color(0.078, 0.078, 0.075, 0.22), 1.2, true)
		for sp in SERIES:
			var key := String(sp[0])
			var col := sp[2] as Color
			var pts := PackedVector2Array()
			for i in range(n):
				var row2: Dictionary = rows[i]
				pts.append(Vector2(_x_at(i, r), _y_at(_val(row2, key), r, max_abs)))
			if n >= 2:
				draw_polyline(pts, col, 2.0, true)
			if n <= 24:
				for p in pts:
					draw_circle(p, 2.6, col)
		var step := maxi(1, int(ceilf(float(n) / 8.0)))
		for i in range(n):
			if i != selected and i % step != 0 and i != n - 1:
				continue
			var row3: Dictionary = rows[i]
			var x2 := _x_at(i, r)
			var col2 := Color("#141413") if i == selected else Color("#6b6560")
			draw_string(f, Vector2(x2 - 20.0, r.end.y + 18.0), "T%d" % int(row3.get("turn", i + 1)),
				HORIZONTAL_ALIGNMENT_CENTER, 40.0, 11, col2)

	func _nearest_turn(x: float) -> int:
		var n := rows.size()
		if n <= 0:
			return -1
		var r := _plot_rect()
		var cw := r.size.x / float(n)
		return clampi(int(floor((x - r.position.x) / maxf(1.0, cw))), 0, n - 1)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			var idx := _nearest_turn((event as InputEventMouseMotion).position.x)
			if idx != hover:
				hover = idx
				queue_redraw()
		elif event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
				var idx2 := _nearest_turn(mb.position.x)
				if idx2 >= 0:
					turn_clicked.emit(idx2)
					accept_event()# =====================================================================
# 逐回合轴线列表（对齐符文知知）：
#   · 顶部 100% → 0% 蓝方胜率轴；中轴 spine 240px，概率连成阶梯折线
#   · 中轴：回合号 + 彩色比分方块；关键/选中回合橙框发光
#   · 左右分栏：行动方浅底；出牌项 = 卡图缩略 + 卡名，自动换行
#   · 关键/选中回合展开「胜率变化」+ 打法倾向小横条；可「全部收起」
# =====================================================================
class TurnAxisList extends Control:
	signal turn_clicked(idx: int)

	const C_ME := Color("#2d5f8b")
	const C_OPP := Color("#ae4a25")
	const C_INK := Color("#141413")
	const C_G1 := Color("#4a4744")
	const C_G2 := Color("#6b6560")
	const C_G3 := Color("#8a837c")
	const C_SURFACE := Color("#fffdfb")
	const C_LINE1 := Color("#e5dfd7")
	const C_LINE2 := Color("#c6beb5")
	const C_BRAND := Color("#e17215")
	const C_KEY_BG := Color("#fff2e4")

	var turns: Array = []
	var names: Array = ["蓝方", "红方"]
	var view_side: int = 0
	var selected: int = 0
	var hover: int = -1
	var font: Font = null
	var font_bold: Font = null
	var header_h: float = 58.0
	var spine_w: float = 240.0
	var col_w: float = 300.0
	var rows_data: Array = []
	var collapsed: bool = false

	var _row_y: Array = []
	var _row_h: Array = []
	var _row_key: Array = []
	var _line_cache: Array = []
	var _last_w: float = -1.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		size_flags_horizontal = Control.SIZE_EXPAND_FILL

	func _f() -> Font:
		if font != null:
			return font
		return ThemeDB.fallback_font

	func _fb() -> Font:
		return font_bold if font_bold != null else _f()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_EXIT:
			hover = -1
			queue_redraw()
		elif what == NOTIFICATION_RESIZED:
			if absf(size.x - _last_w) > 0.5 and not turns.is_empty():
				_relayout()

	func set_data(p_turns: Array, p_names: Array, side: int, sel: int, rows: Array = [],
			p_collapsed: bool = false) -> void:
		turns = p_turns
		names = p_names
		view_side = clampi(side, 0, 1)
		selected = clampi(sel, 0, maxi(0, turns.size() - 1))
		rows_data = rows
		collapsed = p_collapsed
		hover = -1
		_relayout()

	func set_selected(idx: int) -> void:
		selected = clampi(idx, 0, maxi(0, turns.size() - 1))
		_relayout()

	func set_view_side(side: int) -> void:
		view_side = clampi(side, 0, 1)
		queue_redraw()

	func set_collapsed(c: bool) -> void:
		collapsed = c
		_relayout()

	func row_y_for(idx: int) -> float:
		if idx >= 0 and idx < _row_y.size():
			return float(_row_y[idx])
		return 0.0

	func _has_tex(it: Dictionary) -> bool:
		var tv: Variant = it.get("tex", null)
		return tv != null and tv is Texture2D

	func _item_width(it: Dictionary) -> float:
		var f := _f()
		if it.has("badge"):
			var bt := String(it.get("badge", ""))
			return _fb().get_string_size(bt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 16.0
		var w := 0.0
		if _has_tex(it):
			w += 28.0 + 6.0
		var nm := String(it.get("name", ""))
		w += f.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		return maxf(24.0, w)

	func _wrap_items(items: Array, max_w: float) -> Array:
		var lines: Array = []
		var cur: Array = []
		var cur_w := 0.0
		for item_v in items:
			if typeof(item_v) != TYPE_DICTIONARY:
				continue
			var it: Dictionary = item_v
			var w := minf(_item_width(it), max_w)
			var gap := 12.0 if not cur.is_empty() else 0.0
			if not cur.is_empty() and cur_w + gap + w > max_w:
				lines.append(cur)
				cur = []
				cur_w = 0.0
				gap = 0.0
			cur.append({"it": it, "w": w})
			cur_w += gap + w
		if not cur.is_empty():
			lines.append(cur)
		return lines

	func _relayout() -> void:
		if turns.is_empty():
			_row_y.clear()
			_row_h.clear()
			_line_cache.clear()
			custom_minimum_size = Vector2(0, header_h)
			_last_w = size.x
			queue_redraw()
			return
		var w := size.x if size.x > 60.0 else 960.0
		_last_w = size.x
		spine_w = clampf(w * 0.24, 168.0, 240.0)
		col_w = maxf(120.0, (w - spine_w) * 0.5)
		_row_y.clear()
		_row_h.clear()
		_row_key.clear()
		_line_cache.clear()
		var y := header_h
		var min_h := 84.0 if w < 640.0 else 96.0
		var max_item_w := maxf(60.0, col_w - 32.0)
		for i in range(turns.size()):
			var row: Dictionary = {"left": [], "right": []}
			if i < rows_data.size() and typeof(rows_data[i]) == TYPE_DICTIONARY:
				row = rows_data[i] as Dictionary
			var left_lines := _wrap_items(row.get("left", []) as Array, max_item_w)
			var right_lines := _wrap_items(row.get("right", []) as Array, max_item_w)
			_line_cache.append({"left": left_lines, "right": right_lines})
			var lines_n := maxi(left_lines.size(), right_lines.size())
			var content_h := 10.0 + float(lines_n) * 34.0 + 8.0
			var tr: Dictionary = turns[i] as Dictionary
			var is_key_row := bool(row.get("key", bool(tr.get("is_key", false))))
			_row_key.append(is_key_row)
			var expanded := (not collapsed) and is_key_row
			var detail_h := 112.0 if expanded else 0.0
			var rh := maxf(min_h, maxf(content_h, 50.0) + detail_h)
			_row_y.append(y)
			_row_h.append(rh)
			y += rh
		custom_minimum_size = Vector2(0, y + 4.0)
		update_minimum_size()
		queue_redraw()

	func _trim(f: Font, txt: String, max_w: float, fsize: int) -> String:
		if max_w <= 6.0 or txt == "":
			return ""
		if f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x <= max_w:
			return txt
		var ell := "…"
		var lo := 0
		var hi := txt.length()
		while lo < hi:
			var mid := (lo + hi + 1) / 2
			var probe := txt.substr(0, mid) + ell
			if f.get_string_size(probe, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x <= max_w:
				lo = mid
			else:
				hi = mid - 1
		return (txt.substr(0, lo) + ell) if lo > 0 else ell

	func _draw_dashed_v(x: float, y1: float, y2: float, col: Color) -> void:
		var yy := y1
		while yy < y2:
			var y2s := minf(y2, yy + 3.0)
			draw_line(Vector2(x, yy), Vector2(x, y2s), col, 1.0, true)
			yy += 6.0

	func _draw_dashed_h(x1: float, x2: float, y: float, col: Color) -> void:
		var xx := x1
		while xx < x2:
			var x2s := minf(x2, xx + 4.0)
			draw_line(Vector2(xx, y), Vector2(x2s, y), col, 1.0, true)
			xx += 7.0

	func _draw_thumb_square(tex: Texture2D, pos: Vector2, sz: float) -> void:
		var tw := float(tex.get_width())
		var th := float(tex.get_height())
		var sq := minf(tw, th)
		var sx := (tw - sq) * 0.5
		var sy := (th - sq) * 0.2
		sy = clampf(sy, 0.0, maxf(0.0, th - sq))
		draw_texture_rect_region(tex, Rect2(pos.x, pos.y, sz, sz), Rect2(sx, sy, sq, sq))


	func _draw_pct_label(f: Font, fb: Font, x_start: float, y_base: float, ptxt: String,
			dtxt: String, col: Color, align_right: bool, right_edge: float) -> void:
		var pw := fb.get_string_size(ptxt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		var dw := 0.0
		if dtxt != "":
			dw = f.get_string_size(dtxt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
		var gap := 4.0 if dtxt != "" else 0.0
		var total := pw + gap + dw
		var sx := x_start
		if align_right:
			sx = right_edge - total
		draw_string(fb, Vector2(sx, y_base), ptxt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, col)
		if dtxt != "":
			draw_string(f, Vector2(sx + pw + gap, y_base), dtxt,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 11, C_G1)

	func _draw_item(it: Dictionary, x: float, y: float, max_w: float, side: int) -> void:
		var f := _f()
		var fb := _fb()
		if it.has("badge"):
			var txt := String(it.get("badge", ""))
			var tw := fb.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
			var w := minf(max_w, tw + 16.0)
			var bx := x if side == 1 else x
			var col := C_ME if side == 0 else C_OPP
			var sb := StyleBoxFlat.new()
			sb.bg_color = col
			sb.set_corner_radius_all(2)
			draw_style_box(sb, Rect2(bx, y + 2.0, w, 24.0))
			draw_string(fb, Vector2(bx, y + 19.0), _trim(fb, txt, w - 8.0, 13),
				HORIZONTAL_ALIGNMENT_CENTER, w, 13, Color("#fffdfb"))
			return
		var has_tex := _has_tex(it)
		var tex: Texture2D = it.get("tex", null) if has_tex else null
		var nm := String(it.get("name", ""))
		var act := String(it.get("action", ""))
		var strike := act == "离场"
		var col := C_G2 if strike else C_INK
		var text_w := max_w - (34.0 if has_tex else 0.0)
		text_w = maxf(8.0, text_w)
		var shown := _trim(f, nm, text_w, 13)
		if side == 0:
			# 右栏（蓝方）：卡图在右，文字在左
			if has_tex:
				var tx := x + max_w - 28.0
				_draw_thumb_square(tex, Vector2(tx, y + 1.0), 28.0)
				var t_right := tx - 6.0
				var sw := f.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
				draw_string(f, Vector2(t_right - sw, y + 20.0), shown,
					HORIZONTAL_ALIGNMENT_LEFT, -1, 13, col)
				if strike:
					draw_line(Vector2(t_right - sw, y + 14.5), Vector2(t_right, y + 14.5),
						Color(0.078, 0.078, 0.075, 0.5), 1.2, true)
			else:
				var sw2 := f.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
				draw_string(f, Vector2(x + max_w - sw2, y + 20.0), shown,
					HORIZONTAL_ALIGNMENT_LEFT, -1, 13, col)
		else:
			var cur := x
			if has_tex:
				_draw_thumb_square(tex, Vector2(cur, y + 1.0), 28.0)
				cur += 34.0
			draw_string(f, Vector2(cur, y + 20.0), shown, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, col)
			if strike:
				var sw3 := f.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
				draw_line(Vector2(cur, y + 14.5), Vector2(cur + sw3, y + 14.5),
					Color(0.078, 0.078, 0.075, 0.5), 1.2, true)

	func _draw_side_lines(lines: Array, side: int, y0: float) -> void:
		var spine_x1 := col_w + spine_w
		for li in range(lines.size()):
			var line_items: Array = lines[li] as Array
			var y_top := y0 + 10.0 + float(li) * 34.0
			if side == 0:
				var cursor := col_w - 16.0
				for entry_v in line_items:
					var entry: Dictionary = entry_v
					var ew := float(entry.get("w", 0.0))
					var ix := cursor - ew
					_draw_item(entry.get("it", {}) as Dictionary, ix, y_top, ew, 0)
					cursor = ix - 12.0
			else:
				var cursor2 := spine_x1 + 16.0
				for entry_v2 in line_items:
					var entry2: Dictionary = entry_v2
					var ew2 := float(entry2.get("w", 0.0))
					_draw_item(entry2.get("it", {}) as Dictionary, cursor2, y_top, ew2, 1)
					cursor2 += ew2 + 12.0

	func _draw_detail(tr: Dictionary, i: int, y0: float, col_w_local: float,
			spine_x1: float, line_count: int) -> void:
		var f := _f()
		var fb := _fb()
		var delta0 := int(tr.get("delta_pct", 0))
		var benefit := 0 if delta0 > 0 else (1 if delta0 < 0 else int(tr.get("actor", 0)))
		var block_w := minf(246.0, col_w_local - 32.0)
		var bx := 0.0
		if benefit == 0:
			bx = col_w_local - 16.0 - block_w
		else:
			bx = spine_x1 + 16.0
		var content_h := 10.0 + float(line_count) * 34.0 + 8.0
		var dy := y0 + maxf(content_h, 52.0)
		draw_string(fb, Vector2(bx, dy + 14.0), "胜率变化", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, C_G1)
		var is_first := bool(tr.get("is_first_rated", false))
		var col := C_ME if delta0 > 0 else (C_OPP if delta0 < 0 else C_INK)
		var dtxt := "%+d%%" % delta0 if not is_first else "—"
		draw_string(fb, Vector2(bx, dy + 42.0), dtxt, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, col)
		var prev_p := 50
		if i > 0:
			prev_p = int((turns[i - 1] as Dictionary).get("prob0_pct", 50))
		var cur_p := int(tr.get("prob0_pct", 50))
		draw_string(f, Vector2(bx, dy + 60.0), "蓝方胜率 %d%% → %d%%" % [prev_p, cur_p],
			HORIZONTAL_ALIGNMENT_LEFT, -1, 11, C_G2)
		var reason := String(tr.get("reason_text", ""))
		if reason != "":
			draw_string(f, Vector2(bx, dy + 76.0), _trim(f, reason, block_w, 11),
				HORIZONTAL_ALIGNMENT_LEFT, -1, 11, C_G2)
		_draw_dashed_h(bx, bx + block_w, dy + 84.0, C_LINE2)
		var th_v: Variant = tr.get("tactic_history", {})
		if typeof(th_v) == TYPE_DICTIONARY and not (th_v as Dictionary).is_empty():
			var th: Dictionary = th_v
			var opts: Array = th.get("options", []) as Array
			var cursor := bx
			var bar_y := dy + 91.0
			var parts: Array = []
			var idx := 0
			for o_v in opts:
				if typeof(o_v) != TYPE_DICTIONARY:
					continue
				var o: Dictionary = o_v
				var pct := int(o.get("pct", 0))
				parts.append("%s %d%%" % [String(o.get("action", "")), pct])
				var seg_w := block_w * float(pct) / 100.0
				var seg_col := C_BRAND if idx == 0 else (C_G3 if idx == 1 else C_LINE2)
				if seg_w > 0.5:
					draw_rect(Rect2(cursor, bar_y, seg_w, 4.0), seg_col, true)
				cursor += seg_w
				idx += 1
			if not parts.is_empty():
				var tline := " · ".join(parts)
				draw_string(f, Vector2(bx, dy + 108.0), _trim(f, tline, block_w, 10),
					HORIZONTAL_ALIGNMENT_LEFT, -1, 10, C_G2)

	func _draw() -> void:
		if turns.is_empty():
			return
		if _row_y.size() != turns.size():
			_relayout()
		var f := _f()
		var fb := _fb()
		var w := size.x
		if w <= 10.0:
			return
		var spine_x0 := col_w
		var spine_x1 := col_w + spine_w
		var center := spine_x0 + spine_w * 0.5
		var n0 := String(names[0]) if names.size() > 0 else "蓝方"
		var n1 := String(names[1]) if names.size() > 1 else "红方"

		# ---- 顶部轴线表头 ----
		draw_string(fb, Vector2(16.0, 26.0), "蓝方 · %s" % n0, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, C_ME)
		var right_lab := "红方 · %s" % n1
		var rw := fb.get_string_size(right_lab, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		draw_string(fb, Vector2(w - 16.0 - rw, 26.0), right_lab, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, C_OPP)
		var pcts := ["100%", "75", "50%", "25", "0%"]
		for j in range(pcts.size()):
			var frac := float(j) / 4.0
			var x := spine_x0 + spine_w * frac
			var col := C_INK if j == 2 else C_G2
			if j == 0:
				draw_string(fb if j == 2 else f, Vector2(x, 26.0), pcts[j],
					HORIZONTAL_ALIGNMENT_LEFT, -1, 11, col)
			elif j == 4:
				draw_string(f, Vector2(x - 20.0, 26.0), pcts[j],
					HORIZONTAL_ALIGNMENT_RIGHT, 20.0, 11, col)
			else:
				draw_string(fb if j == 2 else f, Vector2(x - 14.0, 26.0), pcts[j],
					HORIZONTAL_ALIGNMENT_CENTER, 28.0, 11, col)
		draw_line(Vector2(0.0, header_h - 1.0), Vector2(w, header_h - 1.0), C_INK, 1.4, true)

		# ---- 逐行 ----
		var prev_x := -1.0
		for i in range(turns.size()):
			var tr: Dictionary = turns[i] as Dictionary
			var y0 := float(_row_y[i])
			var rh := float(_row_h[i])
			var actor := int(tr.get("actor", 0))
			# 行底
			draw_rect(Rect2(0.0, y0, w, rh), C_SURFACE, true)
			if actor == 0:
				draw_rect(Rect2(0.0, y0, col_w, rh), Color(C_ME.r, C_ME.g, C_ME.b, 0.07), true)
			else:
				draw_rect(Rect2(spine_x1, y0, w - spine_x1, rh),
					Color(C_OPP.r, C_OPP.g, C_OPP.b, 0.07), true)
			if i == selected:
				draw_rect(Rect2(0.0, y0, w, rh), Color(C_INK.r, C_INK.g, C_INK.b, 0.035), true)
			if i == hover:
				draw_rect(Rect2(0.0, y0, w, rh), Color(C_INK.r, C_INK.g, C_INK.b, 0.025), true)
			draw_line(Vector2(0.0, y0 + rh - 0.5), Vector2(w, y0 + rh - 0.5), C_LINE1, 1.0, true)

			# 中轴参考线
			_draw_dashed_v(spine_x0 + spine_w * 0.25, y0, y0 + rh, C_LINE2)
			_draw_dashed_v(spine_x0 + spine_w * 0.75, y0, y0 + rh, C_LINE2)
			draw_line(Vector2(center, y0), Vector2(center, y0 + rh),
				Color(C_INK.r, C_INK.g, C_INK.b, 0.78), 1.0, true)

			var is_first := bool(tr.get("is_first_rated", false))
			if not is_first:
				var p := clampf(float(tr.get("prob0_pct", 50)) / 100.0, 0.0, 1.0)
				var xp := spine_x0 + (1.0 - p) * spine_w
				var col_side := C_ME if p >= 0.5 else C_OPP
				var bx0 := minf(center, xp)
				var bx1 := maxf(center, xp)
				if bx1 - bx0 > 0.2:
					draw_rect(Rect2(bx0, y0, bx1 - bx0, rh),
						Color(col_side.r, col_side.g, col_side.b, 0.17), true)
				if prev_x >= 0.0:
					draw_line(Vector2(prev_x, y0 + 0.8), Vector2(xp, y0 + 0.8), C_INK, 1.6, true)
				draw_line(Vector2(xp, y0), Vector2(xp, y0 + rh), C_INK, 1.6, true)
				var pct_val := int(round(p * 100.0))
				var ptxt := "%d%%" % pct_val
				var delta0 := int(tr.get("delta_pct", 0))
				var dtxt := "" if delta0 == 0 else ("%+d%%" % delta0)
				var lab_col := C_ME if p >= 0.5 else C_OPP
				if xp <= center - 30.0:
					_draw_pct_label(f, fb, 0.0, y0 + 19.0, ptxt, dtxt, lab_col, true, xp - 6.0)
				elif xp >= center + 30.0:
					_draw_pct_label(f, fb, xp + 6.0, y0 + 19.0, ptxt, dtxt, lab_col, false, 0.0)
				elif xp < center:
					_draw_pct_label(f, fb, 0.0, y0 + 19.0, ptxt, dtxt, lab_col, true, center - 34.0)
				else:
					_draw_pct_label(f, fb, center + 34.0, y0 + 19.0, ptxt, dtxt, lab_col, false, 0.0)
				prev_x = xp
			else:
				prev_x = -1.0

			# 左右内容
			var cache: Dictionary = _line_cache[i] as Dictionary if i < _line_cache.size() else {"left": [], "right": []}
			var left_lines: Array = cache.get("left", []) as Array
			var right_lines: Array = cache.get("right", []) as Array
			_draw_side_lines(left_lines, 0, y0)
			_draw_side_lines(right_lines, 1, y0)
			var line_count := maxi(left_lines.size(), right_lines.size())
			var is_key_row := bool(_row_key[i]) if i < _row_key.size() else bool(tr.get("is_key", false))
			var expanded := (not collapsed) and is_key_row
			if expanded:
				_draw_detail(tr, i, y0, col_w, spine_x1, line_count)

			# 中轴回合方块
			var node_w := 46.0
			var node_h := 46.0
			if w < 640.0:
				node_w = 34.0
				node_h = 40.0
			var nx := center - node_w * 0.5
			var ny := y0 + 8.0
			if is_key_row:
				var glow := StyleBoxFlat.new()
				glow.bg_color = Color(C_BRAND.r, C_BRAND.g, C_BRAND.b, 0.35)
				glow.set_corner_radius_all(4)
				draw_style_box(glow, Rect2(nx - 3.0, ny - 3.0, node_w + 6.0, node_h + 6.0))
				var nsb := StyleBoxFlat.new()
				nsb.bg_color = C_KEY_BG
				nsb.border_color = C_BRAND
				nsb.set_border_width_all(2)
				nsb.set_corner_radius_all(2)
				draw_style_box(nsb, Rect2(nx, ny, node_w, node_h))
			elif i == selected:
				var ssb := StyleBoxFlat.new()
				ssb.bg_color = C_SURFACE
				ssb.border_color = C_BRAND
				ssb.set_border_width_all(1)
				ssb.set_corner_radius_all(2)
				draw_style_box(ssb, Rect2(nx, ny, node_w, node_h))
			else:
				var sb := StyleBoxFlat.new()
				sb.bg_color = C_SURFACE
				sb.border_color = C_ME if actor == 0 else C_OPP
				sb.set_border_width_all(1)
				sb.set_corner_radius_all(2)
				draw_style_box(sb, Rect2(nx, ny, node_w, node_h))
			var tno := int(tr.get("turn", i + 1))
			draw_string(fb, Vector2(nx, ny + 22.0), str(tno), HORIZONTAL_ALIGNMENT_CENTER,
				node_w, 19, C_INK)
			var sc: Array = tr.get("score", [0, 0])
			var s0 := int(sc[0]) if sc.size() > 0 else 0
			var s1 := int(sc[1]) if sc.size() > 1 else 0
			var w_s0 := fb.get_string_size(str(s0), HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			var w_col := fb.get_string_size(":", HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			var w_s1 := fb.get_string_size(str(s1), HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			var total_w := w_s0 + w_col + w_s1 + 2.0
			var sx := center - total_w * 0.5
			var sy := ny + 38.0
			draw_string(fb, Vector2(sx, sy), str(s0), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, C_ME)
			draw_string(fb, Vector2(sx + w_s0 + 1.0, sy), ":", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, C_G2)
			draw_string(fb, Vector2(sx + w_s0 + w_col + 2.0, sy), str(s1),
				HORIZONTAL_ALIGNMENT_LEFT, -1, 12, C_OPP)
			if is_key_row:
				draw_string(fb, Vector2(nx, ny + node_h + 13.0), "关键",
					HORIZONTAL_ALIGNMENT_CENTER, node_w, 9, C_BRAND)

	func _row_at(y: float) -> int:
		if turns.is_empty() or y < header_h:
			return -1
		for i in range(_row_y.size()):
			if y >= float(_row_y[i]) and y < float(_row_y[i]) + float(_row_h[i]):
				return i
		return -1

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			var idx := _row_at((event as InputEventMouseMotion).position.y)
			if idx != hover:
				hover = idx
				queue_redraw()
		elif event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
				var idx2 := _row_at(mb.position.y)
				if idx2 >= 0:
					turn_clicked.emit(idx2)
					accept_event()