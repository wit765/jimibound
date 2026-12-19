extends Control
## 开始页：选卡池 / 选模式 / 选择或编辑玩家卡组 → 进入对战。
##
## 数据与校验委托 scripts/DeckStore.gd；跨场景参数放在 scripts/AppState.gd 的
## 静态变量里。本文件只做纯代码 UI。

const CardDB := preload("res://scripts/CardDB.gd")
const DeckStore := preload("res://scripts/DeckStore.gd")
const DeckAI := preload("res://scripts/DeckAI.gd")
const BCPolicy := preload("res://scripts/BCPolicy.gd")
const DeckModelStore := preload("res://scripts/DeckModelStore.gd")
const AppState := preload("res://scripts/AppState.gd")
const AudioDirectorScript := preload("res://scripts/AudioDirector.gd")
const UiText := preload("res://scripts/UiText.gd")
const DisplayFit := preload("res://scripts/DisplayFit.gd")
const BattleSave := preload("res://scripts/BattleSave.gd")
const SeedCode := preload("res://scripts/SeedCode.gd")
const RiftatlasReplay := preload("res://scripts/RiftatlasReplay.gd")
const ReplayInsights := preload("res://scripts/ReplayInsights.gd")
const ReplayInsightsPanel := preload("res://scripts/ReplayInsightsPanel.gd")

const DESIGN_W := 1920.0
const DESIGN_H := 1080.0

# 选择卡组抽屉：加宽到 1320、行高 126、行距 20，牺牲一屏可见数量换可读性。
const DECK_PANEL_W := 1320.0
const DECK_ROW_H := 126.0
const DECK_ROW_GAP := 20

# ---- 墨玉（Ink Jade）色板，与 BattleScreen 同一套 ----
const C_GOLD := Color(0.90, 0.76, 0.42)
const C_TEXT := Color(0.93, 0.95, 0.98)
const C_MUTED := Color(0.68, 0.77, 0.90)
const C_DIM := Color(0.46, 0.55, 0.68)
const C_PANEL := Color(0.098, 0.146, 0.242, 0.90)
const C_EDGE := Color(0.66, 0.80, 1.0, 0.16)
const C_OK := Color(0.52, 0.82, 0.64)
const C_BAD := Color(0.90, 0.44, 0.42)

const TEX_LEG_TL := preload("res://assets/ui/riftatlas/board-lines/legend/corner-top-left.svg")
const TEX_LEG_TR := preload("res://assets/ui/riftatlas/board-lines/legend/corner-top-right.svg")
const TEX_LEG_BL := preload("res://assets/ui/riftatlas/board-lines/legend/corner-bottom-left.svg")
const TEX_LEG_BR := preload("res://assets/ui/riftatlas/board-lines/legend/corner-bottom-right.svg")
const TEX_LEG_EH := preload("res://assets/ui/riftatlas/board-lines/legend/edge-horizontal.svg")
const TEX_LEG_EV := preload("res://assets/ui/riftatlas/board-lines/legend/edge-vertical.svg")

## 领域 → 符能图标（与对战页同一套官方图）：卡组行里标出传奇的两色身份。
const RUNE_ICON_TEX := {
	"fury": preload("res://assets/ui/runes/rune_fury.png"),
	"calm": preload("res://assets/ui/runes/rune_calm.png"),
	"mind": preload("res://assets/ui/runes/rune_mind.png"),
	"body": preload("res://assets/ui/runes/rune_body.png"),
	"chaos": preload("res://assets/ui/runes/rune_chaos.png"),
	"order": preload("res://assets/ui/runes/rune_order.png"),
	"rainbow": preload("res://assets/ui/runes/rune_rainbow.png"),
}

## 全系列混搭后卡池很大，一次只铺这么多行，其余用搜索/筛选定位。
## 行数越多布局越贵（150 行时最后一批能卡 6–10 秒），所以分页：
## 首屏 48 行，点「显示更多」再补 48，封顶 96。
const MAX_CARD_ROWS := 96
const CARD_ROW_PAGE := 48

var pool_id: String = "ALL"
var format: String = "normal"   # "normal" = 标准禁卡；"wild" = 无限制
var mode: String = "AI"
var bundle: Dictionary = {}
var deck_records: Array = []
var selected_name: String = ""

var menu_root: Control
var pool_label: Label
var pool_sub_label: Label
var match_format_label: Label
var mode_ai_btn: Button
var mode_hot_btn: Button
# ---- 联机对战（面对面 / 同局域网） ----
var net_btn: Button
var net_room_label: Label
var net_dialog: Control
var net_ip_edit: LineEdit
var net_status_label: Label
var net_code_label: Label       # 大号房间号（开房后 / 搜索时显示）
var net_wait_label: Label       # 大号等待提示（等待加入 / 等待房主）
var net_host_btn: Button
var net_join_btn: Button
var _netm: Node = null
var _net_searching := false     # 正在按房号搜索房主
var deck_list_box: VBoxContainer
var deck_detail_box: VBoxContainer
var detail_tab: String = "list"        # 选中卡组详情的视图：list = 卡表 / stats = 统计仪表盘
var deck_drawer: Control
var deck_panel: PanelContainer     # 卡组抽屉面板（高度按卡组数量自适应）
var deck_order_panel: Control      # 「点编号输入目标位」弹窗
var deck_order_title: Label
var deck_order_info: Label
var deck_order_edit: LineEdit
var deck_order_hint: Label
var deck_order_name: String = ""
var deck_order_max: int = 1
var match_mode_label: Label
var menu_hint: Label
var menu_setup_panel: PanelContainer   # 左栏「对局配置台」面板
var start_btn: Button
var ai_btns: Dictionary = {}
var ai_drawer: Control
var ai_strength_btn: Button
var ai_hint: Label
## 玩家偏好档位（与「本帧生效档」分开记）。
## 档位按对手卡组门控：切到没训练成果的卡组时当前档只能临时回落，
## 但偏好要留着——切回有成果的卡组（如腕豪）时自动恢复专家，而不是永久掉到标准。
var ai_pref: String = ""
## 上一次由本界面算出的生效档：AppState.ai_strength 被外部改成别的值
## （测试 / 其它界面 / 读档）时据此识别，把它当成新的偏好。
var _ai_effective: String = ""

# ---------- 战报回放（首页入口 → Battle.tscn 只读回放） ----------
var replay_drawer: Control
var replay_list_box: VBoxContainer
var replay_manual_btn: Button
var replay_auto_btn: Button
var replay_mode_hint: Label
var replay_pick_manual: bool = false   # 进入回放的方式：false = 自动播放 / true = 每点一次走一步
var replay_insights_btn: Button
var replay_insights_panel: Control = null
var _replay_insights_cache: Dictionary = {}   # 战报路径 → ReplayInsights.analyze() 结果

# ---------- 种子导入（按战报种子码重开同一局） ----------
var seed_drawer: Control
var seed_input: TextEdit
var seed_hint_label: Label

# ---------- 设置抽屉（显示 / 操作偏好） ----------
var settings_drawer: Control
var settings_win_btn: Button
var settings_fs_btn: Button
var settings_res_label: Label
var settings_click_btn: Button
var settings_drag_btn: Button
var settings_might_always_btn: Button
var settings_picker_on_btn: Button
var settings_picker_off_btn: Button
var settings_power_auto_btn: Button
var settings_power_manual_btn: Button
var settings_mana_auto_btn: Button
var settings_mana_manual_btn: Button
# 胜利奥义演出开关（显示页；对应 AppState.victory_cine）
var settings_cine_on_btn: Button
var settings_cine_off_btn: Button
# 胜利特效开关（显示页；对应 AppState.victory_fx）
var settings_fx_on_btn: Button
var settings_fx_off_btn: Button
# 动画与特效总控（显示页；对应 AppState.fx_*）——所有动画/特效都能在这里关掉
var settings_fxm_on_btn: Button
var settings_fxm_off_btn: Button
var settings_fxb_on_btn: Button
var settings_fxb_off_btn: Button
var settings_fxa_on_btn: Button
var settings_fxa_off_btn: Button
var settings_fxc_on_btn: Button
var settings_fxc_off_btn: Button
var settings_fxu_on_btn: Button
var settings_fxu_off_btn: Button
var settings_fxs_on_btn: Button
var settings_fxs_off_btn: Button
# UI 材质皮肤（显示页；对应 AppState.ui_skin：classic 经典 / star 星辉）
var settings_skin_classic_btn: Button
var settings_skin_star_btn: Button
# 胜利特效样式切换（显示页；0 金涟·收束 / 1 水墨圣光·墨蚀，对应 AppState.victory_fx_style）
var settings_fx_gold_btn: Button
var settings_fx_ink_btn: Button
## 试播按钮 + 水墨圣光试播层（点任意处提前结束，3.1s 兜底回收）
var settings_fx_preview_btn: Button
var ink_preview_layer: Control
# 奥义字幕自定义输入框（显示页；对应 AppState.victory_caption）
var settings_caption_edit: LineEdit
# 自定义背景 / 奥义图导入（显示页；文件复制到 user://custom/）
var settings_bg_import_btn: Button
var settings_bg_reset_btn: Button
var settings_cine_import_btn: Button
var settings_cine_reset_btn: Button
## 内置奥义图按钮（id → Button，按 AppState.VICTORY_PHOTOS 生成）
var settings_cine_pick_btns: Dictionary = {}
var settings_cine_preview_btn: Button
## 奥义演出试播层（全屏照片 + 做旧滤镜 + 字幕，点击或 2.2s 后自动关闭）。
var cine_preview_layer: Control
var image_file_dialog: FileDialog
var _image_import_kind: String = "bg"
# 设置分页：显示 / 音乐 / 操作
var settings_tab: String = "display"
var settings_tab_btns: Dictionary = {}
var settings_pages: Dictionary = {}
var settings_page_scroll: ScrollContainer
var settings_might_changed_btn: Button
var settings_theme_label: Label
var settings_music_on_btn: Button
var settings_music_off_btn: Button
var settings_music_vol_label: Label
var settings_music_import_btn: Button
var settings_music_default_btn: Button
## 内置曲目切换按钮容器（刷新时按 assets/audio/music 下实际文件重建）。
var settings_music_menu_box: HFlowContainer
var settings_music_battle_box: HFlowContainer
## 音效风格四档按钮（方案文案取 AudioDirector.PROFILES，避免两处硬编码）
var settings_sfx_btns: Dictionary = {}
var music_file_dialog: FileDialog
## 全屏遮罩/底色：窗口比例变化时跟着铺满整窗（不只盖住 16:9 舞台）。
var full_bgs: Array = []
var selected_report_path: String = ""
var report_recs: Array = []            # [{path, name, data, meta}]
var _report_cache: Dictionary = {}     # path → {mtime, rec}（同次会话内免重复解析大 JSON）
var replay_import_dialog: FileDialog   # 导入任意位置的战报 JSON（RiftAtlas 官方 / 本机导出）

var ready_thumb: TextureRect
var ready_name: Label
var ready_sub: Label
## 「对手出战」预览（对手卡组选择器下方）：传奇缩略 + 名字 + 数量。
var opp_ready_thumb: TextureRect
var opp_ready_q_panel: Panel
var opp_ready_name: Label
var opp_ready_sub: Label

# ---------- 编辑器状态 ----------
var editor: Control
var edit_name_edit: LineEdit
var edit_title: Label
var edit_count_label: Label
var edit_stat_label: Label
var edit_bf_box: VBoxContainer
var bf_pick_panel: Control
var edit_err_label: Label
var edit_rune_total: Label
var edit_cards_box: GridContainer
var edit_cards_loading: Label
var edit_scroll: ScrollContainer
var edit_search: LineEdit
var edit_filter: String = "all"
var edit_deck: Array = []
var edit_battlefields: Array = []
var edit_split: Dictionary = {}
## 编辑器里各领域选中的符文印刷 id（domain → rune card id），保存时写进 runes。
var edit_rune_pick: Dictionary = {}
var edit_orig_name: String = ""
var edit_is_new: bool = false
var edit_hint: Label
var rune_box: VBoxContainer
var filter_btns: Dictionary = {}
var edit_legend_id: String = ""
var edit_allow_hero: bool = false
var edit_identity: Array = []
var edit_sideboard: Array = []       # 备牌（卡 id 数组，≤10）
## 妮蔻（FAQ 2）：构筑时在起始传奇之外勾选的最多 3 名不同传奇。
var edit_neeko_legends: Array = []
var edit_neeko_box: VBoxContainer
var opp_names: Array = []            # 对手卡组候选：["随机"] + 自建卡组名
var opp_idx: int = 0
var opp_deck_label: Label
var edit_side_box: VBoxContainer
var edit_side_label: Label
var edit_legend_label: Label

# ---------- 英雄区（Chosen Champion 专用位） ----------
var edit_hero_id: String = ""          # 当前英雄槽卡 id；总是落在同名英雄候选里
var edit_hero_box: VBoxContainer       # 编辑器右栏的英雄区容器
var hero_pick: Control                 # 更换英雄弹层（只列同名英雄）
var hero_pick_box: GridContainer
var hero_pick_hint: Label
var hero_pick_title: Label

# ---------- 传奇选择 ----------
var legend_pick: Control
var legend_pick_box: GridContainer
var legend_pick_hint: Label
var legend_pick_title: Label
var legend_pick_sub: Label
## "deck" = 新建卡组选传奇；"neeko" = 给妮蔻选候选传奇。
var legend_pick_mode: String = "deck"
var legend_search: LineEdit
var legend_search_txt: String = ""
var legend_print: Dictionary = {}      # 传奇选择行：代表 id → 当前展示的印刷 id
var pool_print: Dictionary = {}        # 编辑器卡池行：印刷组键 → 当前展示的印刷 id

# ---------- 卡组导入 ----------
var import_panel: Control
var import_text: TextEdit
var import_name: LineEdit
var import_status: Label

var tex_cache: Dictionary = {}


func _ready() -> void:
	randomize()
	AppState.load_settings()
	# UI 材质皮肤按设置同步（清掉上一场景留下的材质缓存）。
	UISkin.set_skin(AppState.ui_skin)
	# 手机强制全屏横屏（导出预设已锁 sensor landscape）；桌面按设置应用窗口。
	if DisplayFit.is_mobile():
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		DisplayFit.apply_window(AppState.window_mode, AppState.window_size)
	DisplayFit.apply_stage(self)
	get_viewport().size_changed.connect(_on_viewport_size_changed)
	_apply_ui_theme()
	ai_pref = AppState.ai_strength
	format = AppState.format
	pool_id = DeckStore.ALL_POOL
	bundle = CardDB.bundle_of(pool_id)
	deck_records = DeckStore.decks_for_all()
	selected_name = ""
	# 从对战页返回时，恢复上次使用的自建卡组；否则自动选用第一套自建卡组
	if AppState.use_custom and AppState.deck_name != "":
		for rec in deck_records:
			if String((rec as Dictionary).get("name", "")) == AppState.deck_name:
				selected_name = AppState.deck_name
				break
	if selected_name == "" and not deck_records.is_empty():
		selected_name = String((deck_records[0] as Dictionary).get("name", ""))
	_ensure_selection_visible()
	_build_menu()
	_build_editor()
	_build_hero_picker()
	_build_legend_picker()
	_build_import_dialog()
	_refresh_menu()
	# 等一帧让容器排完版，再把所有滚动区改成「选择卡组」那套滚法。
	call_deferred("_wheelify_scrolls")
	var md := _music_node()
	if md != null:
		md.apply_settings()
		md.play_menu()
	# 切换 UI 材质皮肤会重载场景：重载后把设置抽屉重新开在「显示」页。
	if AppState.reopen_settings_on_boot:
		AppState.reopen_settings_on_boot = false
		call_deferred("_reopen_settings_after_reload")
	queue_redraw()


## autoload 用运行时查找，避免编译期全局标识缺失（平行会话/测试加载顺序）。
func _music_node() -> Node:
	return get_node_or_null("/root/MusicDirector")


func _audio_node() -> Node:
	return get_node_or_null("/root/AudioDirector")


## 窗口尺寸/比例变化：重新把设计舞台居中，并让全屏遮罩铺满整窗。
func _on_viewport_size_changed() -> void:
	if not is_inside_tree():
		return
	DisplayFit.apply_stage(self)
	_fit_full_bgs()
	queue_redraw()


func _draw() -> void:
	var vr := DisplayFit.window_rect_local(self)
	var themed: Texture2D = AppState.theme_bg_texture()
	if themed != null:
		# 生图主题：与对局页同一张背景，铺满 + 压暗，卡面/面板保持浮起。
		draw_texture_rect(themed, vr, false)
		draw_rect(vr, Color(0.02, 0.04, 0.07, AppState.theme_scrim()))
		var tglow: Texture2D = UISkin.tex("bg_glow")
		var tlc := Vector2(DESIGN_W * 0.53, DESIGN_H * 0.42)
		draw_texture_rect(tglow, Rect2(tlc - Vector2(960, 960), Vector2(1920, 1920)),
			false, Color(0.40, 0.50, 0.62, 0.12))
	else:
		var steps := 80
		for i in range(steps):
			var t := float(i) / float(steps - 1)
			var a := Color(0.043, 0.071, 0.125)
			var b := Color(0.078, 0.125, 0.200)
			var c := Color(0.055, 0.098, 0.165)
			var col := a.lerp(b, t / 0.55) if t < 0.55 else b.lerp(c, (t - 0.55) / 0.45)
			draw_rect(Rect2(vr.position.x, vr.position.y + vr.size.y * t,
				vr.size.x, vr.size.y / float(steps) + 1.0), col)
		# 与对局页同一单光源：径向纹理没有硬边，也不会在顶部露出半圆。
		var glow: Texture2D = UISkin.tex("bg_glow")
		var lc := Vector2(DESIGN_W * 0.53, DESIGN_H * 0.42)
		draw_texture_rect(glow, Rect2(lc - Vector2(1080, 1080), Vector2(2160, 2160)),
			false, Color(0.32, 0.45, 0.72, 0.46))
		draw_texture_rect(glow, Rect2(Vector2(-650, -720), Vector2(1700, 1700)),
			false, Color(0.28, 0.42, 0.70, 0.18))
		draw_texture_rect(glow, Rect2(Vector2(DESIGN_W - 1050, DESIGN_H - 1050),
			Vector2(1600, 1600)), false, Color(0.56, 0.46, 0.28, 0.10))
	var accdim := AppState.theme_accent_dim()
	accdim.a = 0.14
	draw_line(Vector2(80, DESIGN_H - 48), Vector2(DESIGN_W - 80, DESIGN_H - 48),
		accdim, 1.0)


# ---------- 通用构件 ----------

func _sb(bg: Color, border: Color, width: int = 1, radius: int = 6) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(width)
	s.set_corner_radius_all(radius)
	s.content_margin_left = 10
	s.content_margin_right = 10
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	return s


## 统计区 06 玻璃底：与按钮同一视觉语言（深冷灰蓝半透明 + 1px 语义细边，无投影）。
## alpha 比按钮低一档，让容器比浮在其上的按钮/指标块更"凹"一层。
## pad_h/pad_v 沿用各调用点原值，保证换成玻璃后布局高度不变（统计区刚消掉滚轮）。
func _stat_glass_sb(accent: Color, radius: int = 10, alpha: float = 0.58,
		pad_h: int = 16, pad_v: int = 11) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.095, 0.130, 0.200, alpha)
	s.border_color = accent
	s.set_border_width_all(1)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad_h
	s.content_margin_right = pad_h
	s.content_margin_top = pad_v
	s.content_margin_bottom = pad_v
	return s


## 图表/领域/关键词面板：细冷边玻璃底（原 2026-11-17 的投影+实心底已弃用）。
func _stat_sb(accent: Color) -> StyleBoxFlat:
	return _stat_glass_sb(Color(0.52, 0.63, 0.76, 0.42), 12, 0.58, 16, 11)


## 柱体九宫格纹理（程序化生成，纯白 + alpha 明暗，modulate 上任意数据色）。
## 材质口径（维护者 2026-12-09 换材质）：半透液体 ——
##   顶部 3px 弯月液面（中间高、两端低，靠 NinePatch 横向拉伸保住弧形）、
##   左右 1px 折射亮线（液体边缘聚光，不是圆柱暗边）、主体 0.62 半透 + 柔和斜向流光、
##   底部略聚光 + 一条细反光；不做颗粒（那是磨砂的特征）。
## NinePatch 保证不同柱高下液面与折射线不被拉伸变形。
static var _bar_patch_cache: Texture2D = null

func _bar_patch() -> Texture2D:
	if _bar_patch_cache != null:
		return _bar_patch_cache
	var img := Image.create(24, 32, false, Image.FORMAT_RGBA8)
	for y in range(32):
		for x in range(24):
			# 主体：半透液体，叠一条随高度缓慢移动的柔和流光
			var a := 0.62 + sin(float(y) * 0.38 + float(x) * 0.16) * 0.085
			# 左右折射亮线：外缘最亮、次外缘略亮。液面区（y<3）让位给弯月。
			if x == 0 or x == 23:
				a = 0.92 if y >= 3 else 0.66
			elif x == 1 or x == 22:
				a = maxf(a, 0.78 if y >= 3 else 0.62)
			# 弯月液面：中间先亮、两端随 y 逐行点亮，形成向上凸的弧
			if y < 3:
				var dx := absf(float(x) - 11.5)
				var halfw := 2.5 + float(y) * 3.5   # y0=5px / y1=12px / y2=19px 宽
				if dx <= halfw:
					a = 1.0 - float(y) * 0.06
				elif dx <= halfw + 3.0:
					a = maxf(a, 0.80 - float(y) * 0.04)
			elif y < 6:
				a = maxf(a, 0.76 - float(y - 3) * 0.05)  # 液面下方短过渡，避免硬边
			# 底部聚光 + 最底一行细反光
			if y >= 28:
				a = maxf(a, 0.74)
			if y == 31:
				a = 0.88
			# 顶部两角 3px 圆角：圆外透明
			if y < 3:
				var cdx := 0.0
				var cdy := 3.0 - float(y)
				if x < 3:
					cdx = 3.0 - float(x)
				elif x > 20:
					cdx = float(x) - 20.0
				if cdx > 0.0 and cdx * cdx + cdy * cdy > 9.0:
					a = 0.0
			img.set_pixel(x, y, Color(1, 1, 1, clampf(a, 0.0, 1.0)))
	_bar_patch_cache = ImageTexture.create_from_image(img)
	return _bar_patch_cache


## 半透液体柱体：modulate 上色，NinePatch 保持弯月液面与折射线不被拉伸。
func _grad_bar(base: Color) -> Control:
	var np := NinePatchRect.new()
	np.texture = _bar_patch()
	np.patch_margin_left = 2
	np.patch_margin_right = 2
	np.patch_margin_top = 6
	np.patch_margin_bottom = 4
	np.modulate = base
	np.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return np


## 与对战页一致的跨平台字体：Android/桌面统一走 UISkin.load_ui_fonts()。
static var _font_bold: Font = null

func _apply_ui_theme() -> void:
	var fonts: Array = UISkin.load_ui_fonts()
	var regular: Font = null
	if fonts.size() >= 2:
		regular = fonts[0] as Font
		_font_bold = fonts[1] as Font
	UISkin.apply_control_theme(self, regular)


func _label(txt: String, size: int = 12, color: Color = C_TEXT) -> Label:
	var l := Label.new()
	l.text = txt
	# 统一入口：散落标签按渲染缩放补偿，720p 下规则速览/牌组信息不再糊。
	l.add_theme_font_size_override("font_size", DisplayFit.ui_font(size))
	l.add_theme_color_override("font_color", color)
	# 与战斗页同一口径：固定高度里的标签默认 TOP 会贴顶，统一垂直居中。
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if size >= 18 and _font_bold != null:
		l.add_theme_font_override("font", _font_bold)
	return l


func _place(n: Control, x: float, y: float, w: float, h: float) -> Control:
	n.position = Vector2(x, y)
	n.size = Vector2(w, h)
	add_child(n)
	return n


## 细分割线：右栏分组用（替代原来一条亮色长线 + 大段空白）
func _hsep() -> ColorRect:
	var line := ColorRect.new()
	line.color = Color(0.66, 0.80, 1.0, 0.10)
	line.custom_minimum_size = Vector2(0, 1)
	return line


## 分区栏目标题：金竖条 + 文字 + 渐隐细线。
## 高度与单行 _label 一致（细线垂直居中、不占额外行），替换标题不会撑动布局。
func _section_title(txt: String, size: int = 20) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 9)
	var bar := ColorRect.new()
	bar.color = Color(0.90, 0.73, 0.32, 0.92)
	bar.custom_minimum_size = Vector2(3, 18)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(bar)
	h.add_child(_label(txt, size, C_GOLD))
	var line := ColorRect.new()
	line.color = Color(0.90, 0.73, 0.32, 0.16)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.custom_minimum_size = Vector2(0, 1)
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(line)
	return h


## 卡表行的玻璃槽底：让逐行文字有"一张一张卡"的节奏，不再是悬空文字列。
## 只包 _detail_thumb_row（密集小图行）；传奇/英雄大图行保持裸排。
func _card_slot(row: Control) -> Control:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel",
		_stat_glass_sb(Color(0.52, 0.63, 0.76, 0.20), 6, 0.42, 7, 3))
	p.add_child(row)
	return p


## 滚动条收窄压暗：默认竖条又长又亮，在深色面板里看起来像一条误入的分割线。
func _slim_scrollbar(sc: ScrollContainer, w: int = 5) -> void:
	# 与战斗页同一口径：触屏留 12px 死区，点行/按钮时的轻微抖动不算拖动。
	sc.scroll_deadzone = 12 if DisplayFit.is_mobile() else 0
	var vb := sc.get_v_scroll_bar()
	vb.custom_minimum_size = Vector2(w, 0)
	var clear := _sb(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 3)
	var grab := _sb(Color(1.0, 1.0, 1.0, 0.08), Color(0, 0, 0, 0), 0, 3)
	var hot := _sb(Color(0.90, 0.76, 0.42, 0.34), Color(0, 0, 0, 0), 0, 3)
	vb.add_theme_stylebox_override("scroll", clear)
	vb.add_theme_stylebox_override("grabber", grab)
	vb.add_theme_stylebox_override("grabber_highlight", hot)
	vb.add_theme_stylebox_override("grabber_pressed", hot)


## 全屏遮罩：尺寸按整窗算（非 16:9 时也不会只盖住中央 1920×1080 舞台）。
func _scrim(parent: Control, cb: Callable) -> ColorRect:
	var s := ColorRect.new()
	s.color = Color(0.005, 0.015, 0.030, 0.72)
	s.set_anchors_preset(Control.PRESET_TOP_LEFT)
	s.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			cb.call())
	parent.add_child(s)
	_register_full_bg(s)
	return s


func _register_full_bg(c: Control) -> void:
	if not full_bgs.has(c):
		full_bgs.append(c)
	c.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_fit_full_bg(c)


func _fit_full_bgs() -> void:
	for c in full_bgs:
		if is_instance_valid(c):
			_fit_full_bg(c)


func _fit_full_bg(c: Control) -> void:
	var r := DisplayFit.window_rect_local(self)
	c.position = r.position
	c.size = r.size


## 面板底座。pad 默认 18：九宫格材质自带 44px 内衬，开始页控件密集，
## 不显式收窄会把内容区压到溢出（旧版「规则速览」一行只放得下 12 字就是这个原因）。
## modal = true 换 E2 弹窗材质（金色厚装帧 + 更高明度）：压在 scrim 上的弹窗如果还用 E1，
## 会暗到看不出有面板（卡组抽屉 / 导入 / 传奇选择之前就是这个观感）。
func _panel(x: float, y: float, w: float, h: float, border: Color = C_EDGE,
		parent: Control = null, pad: int = 18, modal: bool = false,
		tint: Color = Color.WHITE) -> PanelContainer:
	var p := PanelContainer.new()
	p.position = Vector2(x, y)
	p.size = Vector2(w, h)
	if modal:
		p.add_theme_stylebox_override("panel", UISkin.sb_modal())
		UISkin.enable_modal_motion(p)
	else:
		p.add_theme_stylebox_override("panel", UISkin.sb_panel(16, tint, pad))
	(parent if parent != null else self).add_child(p)
	return p


func _btn(txt: String, cb: Callable, w: float = 0.0, h: float = 32.0, gold: bool = false,
		icon: String = "", variant: String = "") -> Button:
	var b := Button.new()
	b.text = txt
	b.focus_mode = Control.FOCUS_ALL
	# 与战斗页一致：按渲染缩放反推触控高度（≥52 物理像素），不再只保 44 设计像素。
	var bh := DisplayFit.touch_target(h, 52.0)
	var bw := w
	if DisplayFit.is_mobile():
		# 有文字的按钮（即使靠 EXPAND_FILL 撑宽）也要保最小触控宽；
		# 纯图标/留空按钮沿用调用方宽度，避免撑破窄工具栏。
		var min_tw := DisplayFit.touch_target(64.0)
		if txt != "":
			bw = maxf(bw, min_tw)
		elif bw > 0.0:
			bw = maxf(bw, min_tw)
	b.custom_minimum_size = Vector2(bw if bw > 0.0 else 0.0, bh)
	b.add_theme_font_size_override("font_size",
		DisplayFit.ui_font(int(clampf(bh * 0.44, 13.0, 22.0))))
	# 纯图标按钮（如卡表行尾的 ⟳）：内衬要先收窄再套样式，
	# 否则 30px 方框被 12px 左右内衬吃掉后图标只剩 6px 可画。
	var icon_only := txt == "" and icon != ""
	if variant != "":
		UISkin.style_button_variant(b, variant, C_TEXT, icon_only)
	elif icon_only:
		UISkin.style_button_variant(b, "cta" if gold else "normal", C_TEXT, true)
	else:
		_style_btn(b, gold)
	if icon != "":
		b.icon = _icon_tex(icon)
		# 图标大小随框尺寸分级：旧版写死 22px + expand_icon=false，
		# 导致 30 框里图标占 73% 显挤、56 框里只占 39% 显空、左栏 48 高框被文字撑到 61 更失衡。
		# expand_icon 开启后图标按可用空间等比缩放，icon_max_width 才是真正的上限。
		b.expand_icon = true
		# 图标源是 3x 烘焙的 SVG（约 66px），缩到 15~30px 显示时用 mipmap 采样，
		# 细描边不会被双线性插值摊成灰边（只对纯图标按钮生效，不牵动九宫格边线）。
		if icon_only:
			b.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		# 带文字的按钮：图标只是文字前缀，固定 20px 免得挤占标签空间。
		# 纯图标按钮才按框分级：矮框(30-36)收一点、常规框(40-48)取 22-27、大框(54-56)取 31。
		# chevron 笔画只占 viewBox 中段，同尺寸下视觉比齿轮/关闭小一圈，额外 +2 补足视觉重量。
		var icon_px: int
		if txt == "":
			icon_px = int(round(bh * 0.56))
			if icon.begins_with("chevron"):
				icon_px += 2
			icon_px = int(clampf(float(icon_px), 16.0, 32.0))
		else:
			icon_px = 20
		b.add_theme_constant_override("icon_max_width", icon_px)
	b.pressed.connect(cb)
	return b


## 统一矢量图标：assets/ui/icons/<name>.svg（24 viewBox 描边、主题金色）。
static var _icon_cache: Dictionary = {}

static func _icon_tex(name: String) -> Texture2D:
	if not _icon_cache.has(name):
		_icon_cache[name] = load("res://assets/ui/icons/%s.svg" % name)
	return _icon_cache[name]


func _style_btn(b: Button, gold: bool) -> void:
	# 与对战页共用同一套 06 暗玻璃按钮（语义色走左侧色标，金=cta，其余=normal）
	UISkin.style_button(b, gold, C_TEXT)


## 设置页「开 / 关」按钮对的状态同步：选中项打 ✓ 并高亮。
func _sync_onoff(on_b: Button, off_b: Button, v: bool) -> void:
	if on_b == null or off_b == null:
		return
	_style_btn(on_b, v)
	_style_btn(off_b, not v)
	on_b.text = "开" + ("  ✓" if v else "")
	off_b.text = "关" + ("" if v else "  ✓")


func _tex(id: String) -> Texture2D:
	if not tex_cache.has(id):
		tex_cache[id] = CardDB.thumb(id)
	return tex_cache[id] as Texture2D


## 高分辨率卡图（不缩放）：用于放大后的概览区，避免 150×210 缩略图被拉糊。
## CardDB.image_hi 只读磁盘大图 / assets/mobile/cards，桌面导出未带这两者时
## 会返回 null（Windows 预设过去没有 mobile 卡图）——必须回退到随包缩略图，
## 否则卡组详情头图是空白，_legend_frame 还会对 null 调 get_width() 直接崩。
func _tex_hi(id: String) -> Texture2D:
	var key := "hi_" + id
	if not tex_cache.has(key):
		var hi: Texture2D = CardDB.image_hi(id)
		tex_cache[key] = hi if hi != null else CardDB.thumb(id)
	return tex_cache[key] as Texture2D


## 某领域的符文卡图。与保存卡组时的 build_runes() 取同一张图，
## 保证编辑器里看到的符文和对战里实际用的一致。
func _rune_thumb_for(d: String) -> Texture2D:
	return DeckStore.rune_thumb_for(bundle, d, edit_legend_id,
		String(edit_rune_pick.get(d, "")))


func _hint(txt: String) -> void:
	if menu_hint != null:
		menu_hint.text = txt


## 左栏「规则模式/对战模式」面板会因副标题折行而比设计高度 288 更高（实测 317），
## 而它是 menu_root 之后的兄弟节点、绘制在提示条上方 → 提示条会被盖掉大半。
## 等容器完成排版后，把提示条钉在面板实际底边下方（规则速览已移除，下方是留白带）。
func _place_menu_hint_later(panel: Control) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_instance_valid(self) or menu_hint == null or not is_instance_valid(panel):
		return
	panel.resized.connect(func() -> void: _place_menu_hint_below(panel))
	_place_menu_hint_below(panel)


func _place_menu_hint_below(panel: Control) -> void:
	if menu_hint == null or not is_instance_valid(panel):
		return
	var bottom := panel.position.y + panel.size.y
	var top := bottom + 8.0
	# 规则速览移除后左栏下半是留白带，提示条可铺到 1016（三栏面板底边）而不压任何控件。
	var limit := 1016.0
	menu_hint.position = Vector2(40, top)
	menu_hint.size = Vector2(300, maxf(26.0, limit - top))


# ---------- 主菜单 ----------

func _build_menu() -> void:
	menu_root = Control.new()
	menu_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(menu_root)

	# ---------- 左侧：品牌 + 系列/模式 + 开始 ----------
	var accent := ColorRect.new()
	accent.color = Color(0.90, 0.73, 0.32, 0.90)
	accent.position = Vector2(40, 60)
	accent.size = Vector2(5, 110)
	accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu_root.add_child(accent)
	var title := _label("符文战场", 50, C_GOLD)
	title.position = Vector2(58, 42)
	title.size = Vector2(360, 72)
	menu_root.add_child(title)
	var subtitle := _label("回合制战棋 · 构筑你的传奇", 16, C_MUTED)
	subtitle.position = Vector2(60, 112)
	subtitle.size = Vector2(360, 26)
	menu_root.add_child(subtitle)
	var uline := ColorRect.new()
	uline.color = Color(0.90, 0.73, 0.32, 0.45)
	uline.position = Vector2(60, 148)
	uline.size = Vector2(170, 2)
	uline.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu_root.add_child(uline)

	# ---- 左栏：整栏一个「对局配置台」面板（2026-12-09 重规划）----
	# 原「设置面板 + 立绘卡」两块拼接观感碎、立绘又和中栏头部重复 → 合成单面板：
	# 三组内容（规则模式 / 对战模式 / 快捷入口）用弹性间隔铺满整栏高度，
	# 三栏仍齐底 1016，但左栏不再是「上半挤、下半重复」。
	var side_tint := Color(0.72, 0.78, 0.88)
	var pool_panel := _panel(40, 184, 300, 832, C_EDGE, null, 18, false, side_tint)
	menu_setup_panel = pool_panel
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 10)
	pool_panel.add_child(pv)
	pv.add_child(_section_title("规则模式", 16))
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 8)
	pv.add_child(prow)
	var arl := _btn("", Callable(self, "_format_step").bind(-1), 46, 48, false, "chevron-left")
	# 不设 SHRINK_CENTER 的话，HBox 会把箭头拉到和两行副标题一样高（实测 61px），
	# 框变竖长条、图标与框失配；固定按设计高度居中。
	arl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	prow.add_child(arl)
	var pcol := VBoxContainer.new()
	pcol.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pcol.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pcol.add_theme_constant_override("separation", 3)
	prow.add_child(pcol)
	pool_label = _label("", 22, C_GOLD)
	pcol.add_child(pool_label)
	pool_sub_label = _label("", 11, C_MUTED)
	pool_sub_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pcol.add_child(pool_sub_label)
	var arr := _btn("", Callable(self, "_format_step").bind(1), 46, 48, false, "chevron-right")
	arr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	prow.add_child(arr)
	# 规则 → 模式 之间放半个弹性间隔，余量分到两处而不是全堆在末尾。
	var gap_top := Control.new()
	gap_top.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pv.add_child(gap_top)
	pv.add_child(_section_title("对战模式", 16))
	# 三种模式竖排各占整行：原来是「二加一」挤两行，改成一行一个后按钮变宽，
	# 文字与状态都能读清，也把左栏上半的视觉密度降下来。
	mode_ai_btn = _btn("AI 对手", Callable(self, "_set_mode").bind("AI"), 0, 46, true)
	mode_ai_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pv.add_child(mode_ai_btn)
	# 联机对战：面对面双人（同 WiFi / 局域网），房主开局，客机加入后同步。
	net_btn = _btn("联机对战", Callable(self, "_open_net_dialog"), 0, 46)
	net_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pv.add_child(net_btn)
	# 热座（同屏轮流）完整实现保留，入口降到第三位。
	mode_hot_btn = _btn("纯自对弈", Callable(self, "_set_mode").bind("hotseat"), 0, 46)
	mode_hot_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pv.add_child(mode_hot_btn)
	net_room_label = _label("面对面：同一 WiFi 下开房 / 加入", 11, C_MUTED)
	net_room_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	net_room_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	pv.add_child(net_room_label)

	# 模式 → 快捷入口 之间放另一半弹性间隔，三组内容在整栏里上下均分。
	var gap_bottom := Control.new()
	gap_bottom.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pv.add_child(gap_bottom)
	pv.add_child(_section_title("快捷入口", 16))
	# 战报回放入口：抽屉里选导出的战报 JSON（对局菜单「导出战报」的产物），
	# 选播放方式后直接进 Battle.tscn 只读回放。
	var rp_row := HBoxContainer.new()
	rp_row.add_theme_constant_override("separation", 8)
	pv.add_child(rp_row)
	var rp_btn := _btn("战报回放", Callable(self, "_toggle_replay_drawer"), 0, 42)
	rp_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rp_row.add_child(rp_btn)
	var sd_btn := _btn("种子导入", Callable(self, "_toggle_seed_drawer"), 0, 42)
	sd_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rp_row.add_child(sd_btn)

	# 提示条改为面板内最后一行（原来钉在面板外的木纹上，既遮不到也形同虚设）。
	# 面板高固定 832 后位置稳定，不再需要 _place_menu_hint_later 的延迟定位。
	menu_hint = _label("", 12, C_MUTED)
	menu_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	menu_hint.custom_minimum_size = Vector2(0, 40)
	pv.add_child(menu_hint)

	# 封面免责声明：仅学习交流、非官方、禁止商用。
	# 钉在中栏面板下方的空白带（y=1036），不压左右栏，也不挡底部动作条。
	var disclaimer := _label(
		"仅供学习交流使用 · 非官方项目，与 Riot Games 无关 · 卡牌素材版权归原权利方所有 · 禁止商用",
		12, C_MUTED)
	disclaimer.position = Vector2(370, 1036)
	disclaimer.size = Vector2(1160, 24)
	disclaimer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	disclaimer.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	disclaimer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	menu_root.add_child(disclaimer)

	# ---------- 中央：选中卡组详情（参考 RiftAtlas 的大厅中栏） ----------
	var detail_panel := _panel(370, 56, 1160, 960, C_EDGE)
	var dm := MarginContainer.new()
	dm.add_theme_constant_override("margin_left", 24)
	dm.add_theme_constant_override("margin_right", 24)
	dm.add_theme_constant_override("margin_top", 16)
	dm.add_theme_constant_override("margin_bottom", 14)
	detail_panel.add_child(dm)
	deck_detail_box = VBoxContainer.new()
	deck_detail_box.add_theme_constant_override("separation", 12)
	dm.add_child(deck_detail_box)

	# ---------- 右侧：对战准备（原「快速匹配」栏；联网未实现，只保留本地开始入口） ----------
	var match_panel := _panel(1560, 56, 320, 960, C_EDGE, null, 18, false, side_tint)
	var mm := MarginContainer.new()
	mm.add_theme_constant_override("margin_left", 18)
	mm.add_theme_constant_override("margin_right", 18)
	mm.add_theme_constant_override("margin_top", 20)
	mm.add_theme_constant_override("margin_bottom", 20)
	match_panel.add_child(mm)
	var mv := VBoxContainer.new()
	# 12 → 10：右栏内容多，留给「开始对战」前的弹性间隔；挤一挤保证不出面板下沿
	mv.add_theme_constant_override("separation", 10)
	mm.add_child(mv)
	var prep_head := HBoxContainer.new()
	prep_head.add_theme_constant_override("separation", 8)
	mv.add_child(prep_head)
	prep_head.add_child(_label("对战准备", 26, C_GOLD))
	var prep_sp := Control.new()
	prep_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	prep_head.add_child(prep_sp)
	var gear := _btn("", Callable(self, "_toggle_settings_drawer"), 40, 40, false, "settings")
	gear.tooltip_text = "设置：显示 / 操作偏好"
	prep_head.add_child(gear)
	match_format_label = _label("", 15, C_MUTED)
	mv.add_child(match_format_label)
	match_mode_label = _label("", 15, C_TEXT)
	mv.add_child(match_mode_label)
	mv.add_child(_hsep())
	# 顺序：对手卡组 → 对手出战 → AI 难度。
	# 2026-11-25 起 AI 档位按「对手卡组的主牌签名」门控（没训练成果的卡组只有标准），
	# 先选卡组再选难度，玩家才不会先挑到一个对当前卡组不可用的档。
	# AI 对局：对手卡组选择（随机 / 任一套自建卡组）
	mv.add_child(_label("对手卡组", 13, C_MUTED))
	var opp_row := HBoxContainer.new()
	opp_row.add_theme_constant_override("separation", 8)
	mv.add_child(opp_row)
	var opp_l := _btn("", Callable(self, "_opp_step").bind(-1), 40, 40, false, "chevron-left")
	opp_row.add_child(opp_l)
	opp_deck_label = _label("", 14, C_TEXT)
	opp_deck_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opp_deck_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	opp_deck_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	opp_row.add_child(opp_deck_label)
	var opp_r := _btn("", Callable(self, "_opp_step").bind(1), 40, 40, false, "chevron-right")
	opp_row.add_child(opp_r)
	mv.add_child(_label("随机 = 从已有卡组里随机抽一套", 11, C_DIM))
	mv.add_child(_hsep())

	# 对手出战：这个角落整块只展示「这局打谁」——对手卡组的传奇/数量。
	# 「本局出战」不再放右栏（玩家那边的信息在中栏详情里已有完整版）。
	mv.add_child(_label("对手出战", 13, C_MUTED))
	var od_row := HBoxContainer.new()
	od_row.add_theme_constant_override("separation", 12)
	mv.add_child(od_row)
	var od_thumb := Control.new()
	# 76×104 → 104×142：右栏中段原本空一大截，把对手卡放大成该栏的视觉焦点，
	# 同时把「对手出战」和下面的 AI 难度之间的距离自然吃掉一部分。
	od_thumb.custom_minimum_size = Vector2(104, 142)
	od_row.add_child(od_thumb)
	opp_ready_thumb = TextureRect.new()
	opp_ready_thumb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	opp_ready_thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	opp_ready_thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	od_thumb.add_child(opp_ready_thumb)
	# 「随机对手」的占位：问号卡背（不用图片资源，纯 Panel + Label）。
	opp_ready_q_panel = Panel.new()
	opp_ready_q_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	opp_ready_q_panel.add_theme_stylebox_override("panel",
		_sb(Color(0.06, 0.11, 0.18, 0.95), Color(0.31, 0.44, 0.58, 0.9), 2, 10))
	opp_ready_q_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	od_thumb.add_child(opp_ready_q_panel)
	var q_l := _label("?", 52, Color(0.55, 0.72, 0.90))
	q_l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	q_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	q_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	q_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	opp_ready_q_panel.add_child(q_l)
	var od_col := VBoxContainer.new()
	od_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	od_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	od_col.add_theme_constant_override("separation", 4)
	od_row.add_child(od_col)
	opp_ready_name = _label("", 18, C_TEXT)
	opp_ready_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	od_col.add_child(opp_ready_name)
	opp_ready_sub = _label("", 12, C_MUTED)
	opp_ready_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	od_col.add_child(opp_ready_sub)
	mv.add_child(_hsep())

	# 单位打出方式 / 战力标记已收进「设置」抽屉，主面板不再重复。
	# AI 强度：四档并排会把 320px 右栏挤成一排看不清的小字 → 收进抽屉，
	# 主面板只留「当前档位 + 切换入口」，档位说明放在抽屉里逐条列。
	mv.add_child(_label("AI 难度", 13, C_MUTED))
	ai_strength_btn = _btn("", Callable(self, "_toggle_ai_drawer"), 0, 40, false, "chevron-down")
	ai_strength_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	ai_strength_btn.add_theme_font_size_override("font_size", DisplayFit.ui_font(14))
	ai_strength_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mv.add_child(ai_strength_btn)
	ai_hint = _label("", 11, C_MUTED)
	ai_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mv.add_child(ai_hint)

	var sp_ready := Control.new()
	sp_ready.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mv.add_child(sp_ready)
	# 开战区标题 + 细分隔：把上方「配置」和下方「开战」分成两个语义区，
	# 中间的弹性留白就成了有意的呼吸，而不是内容突然断掉。
	var fight_head := HBoxContainer.new()
	fight_head.add_theme_constant_override("separation", 8)
	mv.add_child(fight_head)
	fight_head.add_child(_label("开战", 14, C_GOLD))
	var fight_line := ColorRect.new()
	fight_line.color = Color(0.90, 0.73, 0.32, 0.20)
	fight_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fight_line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	fight_line.custom_minimum_size = Vector2(0, 1)
	fight_head.add_child(fight_line)
	# 有未完成对局存档时，先给「继续对局」入口；开新局会清掉旧存档。
	if BattleSave.has_save():
		var cont_btn := _btn("继续对局", Callable(self, "_continue_save"), 284, 56)
		mv.add_child(cont_btn)
	start_btn = _btn("开始对战", Callable(self, "_start_pressed"), 284, 80, true)
	start_btn.add_theme_font_size_override("font_size", 30)
	mv.add_child(start_btn)
	# 「选择卡组」入口只保留中栏动作条那一处（原来右栏底部还有一个，功能重复
	# 且被挤出面板下沿、在窗口边框上裁掉一半）——右栏到此收尾，不再堆按钮。

	# ---------- 左侧抽屉：选择卡组 ----------
	_build_deck_drawer()
	# ---------- AI 难度抽屉（四档竖排，右栏不再挤一排小按钮） ----------
	_build_ai_drawer()
	# ---------- 战报回放抽屉（选导出的战报 + 播放方式） ----------
	_build_replay_drawer()
	# ---------- 种子导入（粘贴战报种子码，重开同一局） ----------
	_build_seed_drawer()
	# ---------- 设置抽屉（显示模式 / 分辨率 / 操作偏好） ----------
	_build_settings_drawer()


func _build_deck_drawer() -> void:
	deck_drawer = Control.new()
	deck_drawer.set_anchors_preset(Control.PRESET_FULL_RECT)
	deck_drawer.visible = false
	deck_drawer.z_index = 80
	add_child(deck_drawer)
	_scrim(deck_drawer, Callable(self, "_toggle_deck_drawer"))
	# 1320 宽：一行要同时放下 #编号 + 传奇缩略 + 卡组名/信息 + ↑↓/选用/编辑/删除。
	# 宽度和行高都放大，行与行留出更大间隔——一屏少列几套牌，换来一眼看清。
	# 高度仍按卡组数量自适应（_fit_deck_panel）。
	deck_panel = _panel((DESIGN_W - DECK_PANEL_W) * 0.5, 100, DECK_PANEL_W, 880,
		C_GOLD, deck_drawer, 18, true)
	var panel := deck_panel
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 30)
	m.add_theme_constant_override("margin_right", 30)
	m.add_theme_constant_override("margin_top", 26)
	m.add_theme_constant_override("margin_bottom", 26)
	panel.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 20)
	m.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	head.add_child(_label("选择卡组", 40, C_GOLD))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	var close := _btn("", Callable(self, "_toggle_deck_drawer"), 60, 60, false, "close")
	close.add_theme_font_size_override("font_size", 30)
	head.add_child(close)
	var sub := _label("数字为当前顺序；点 #编号 输入目标位互换，或用 ↑ / ↓ 微调（顺序会保存）。", 15, C_MUTED)
	# 不要 autowrap：面板宽度固定，自动换行的 Label 在容器算最小尺寸时
	# 宽度还是 1px，高度会被算成几百像素，把抽屉最小高度顶到屏幕外（超界）。
	sub.clip_text = true
	sub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(sub)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	v.add_child(row)
	row.add_child(_btn("导入卡组", Callable(self, "_open_import"), 260, 58, false, "import"))
	row.add_child(_btn("新建卡组", Callable(self, "_new_deck"), 260, 58, true, "plus"))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	deck_list_box = VBoxContainer.new()
	deck_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	deck_list_box.add_theme_constant_override("separation", DECK_ROW_GAP)
	# 行与行的间隙也要让触摸事件冒泡到 scroll，否则手指落在缝隙里滚不动。
	deck_list_box.mouse_filter = Control.MOUSE_FILTER_PASS
	scroll.add_child(deck_list_box)
	# ---------- 「点编号改顺序」输入弹窗（压在选择卡组抽屉之上） ----------
	deck_order_panel = Control.new()
	deck_order_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	deck_order_panel.visible = false
	deck_order_panel.z_index = 95
	deck_drawer.add_child(deck_order_panel)
	_scrim(deck_order_panel, Callable(self, "_close_deck_order"))
	var op := _panel((DESIGN_W - 560.0) * 0.5, (DESIGN_H - 330.0) * 0.5,
		560, 330, C_GOLD, deck_order_panel, 18, true)
	var opv := VBoxContainer.new()
	opv.add_theme_constant_override("separation", 12)
	op.add_child(opv)
	deck_order_title = _label("调整卡组顺序", 24, C_GOLD)
	opv.add_child(deck_order_title)
	deck_order_info = _label("", 14, C_TEXT)
	opv.add_child(deck_order_info)
	var edit_row := HBoxContainer.new()
	edit_row.add_theme_constant_override("separation", 12)
	opv.add_child(edit_row)
	edit_row.add_child(_label("目标位置", 14, C_MUTED))
	deck_order_edit = LineEdit.new()
	deck_order_edit.custom_minimum_size = Vector2(160, 46)
	deck_order_edit.add_theme_font_size_override("font_size", DisplayFit.ui_font(18))
	deck_order_edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	deck_order_edit.placeholder_text = "输入数字"
	deck_order_edit.text_submitted.connect(
		func(_t: String) -> void: _confirm_deck_order())
	edit_row.add_child(deck_order_edit)
	deck_order_hint = _label("输入 1–N 的目标位置，与那一位置的卡组互换", 13, C_MUTED)
	deck_order_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	opv.add_child(deck_order_hint)
	var op_btns := HBoxContainer.new()
	op_btns.alignment = BoxContainer.ALIGNMENT_END
	op_btns.add_theme_constant_override("separation", 12)
	opv.add_child(op_btns)
	op_btns.add_child(_btn("取消", Callable(self, "_close_deck_order"), 110, 46))
	op_btns.add_child(_btn("互换", Callable(self, "_confirm_deck_order"), 130, 46, true))


func _toggle_deck_drawer() -> void:
	if deck_drawer == null:
		return
	deck_drawer.visible = not deck_drawer.visible
	if deck_drawer.visible:
		if replay_drawer != null:
			replay_drawer.visible = false
		if settings_drawer != null:
			settings_drawer.visible = false
		_refresh_deck_list()
	else:
		_close_deck_order()


## AI 难度抽屉：与「选择卡组」同一套遮罩 + 居中面板样式。
## 右栏只有 284px 内容宽，7 个档位并排会挤成小字；抽屉里竖排每档一行，
## 第二行直接写清「决策方式 · 延迟」，选完即收起。
func _build_ai_drawer() -> void:
	ai_drawer = Control.new()
	ai_drawer.set_anchors_preset(Control.PRESET_FULL_RECT)
	ai_drawer.visible = false
	ai_drawer.z_index = 80
	add_child(ai_drawer)
	_scrim(ai_drawer, Callable(self, "_toggle_ai_drawer"))
	var panel := _panel((DESIGN_W - 720.0) * 0.5, (DESIGN_H - 640.0) * 0.5,
		720, 640, C_GOLD, ai_drawer, 18, true)
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 22)
	m.add_theme_constant_override("margin_right", 22)
	m.add_theme_constant_override("margin_top", 20)
	m.add_theme_constant_override("margin_bottom", 20)
	panel.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	m.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	head.add_child(_label("AI 难度", 32, C_GOLD))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	var close := _btn("", Callable(self, "_toggle_ai_drawer"), 56, 56, false, "close")
	close.add_theme_font_size_override("font_size", 28)
	head.add_child(close)
	var sub := _label("档位越高越依赖训练策略；标准/狂野各用一套权重，缺失权重或卡组档案的档位不可选。", 12, C_MUTED)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(sub)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_slim_scrollbar(scroll)
	v.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 8)
	scroll.add_child(box)
	for t in AppState.AI_TIERS:
		var td: Dictionary = t
		var b := _btn("", Callable(self, "_set_ai_strength").bind(String(td.get("key", ""))),
			0, 58)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", DisplayFit.ui_font(14))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.tooltip_text = "%s：%s · %s" % [String(td.get("label", "")),
			String(td.get("need", "—")), String(td.get("latency", "—"))]
		box.add_child(b)
		ai_btns[String(td.get("key", ""))] = b


func _toggle_ai_drawer() -> void:
	if ai_drawer == null:
		return
	ai_drawer.visible = not ai_drawer.visible
	if ai_drawer.visible:
		if settings_drawer != null:
			settings_drawer.visible = false
		_refresh_ai_ui()


# ---------- 设置抽屉：显示模式 / 分辨率 / 操作偏好 ----------

## 设置页通用「开 / 关」行：标题 + 两个等宽按钮，返回 [on_btn, off_btn]。
## setter 是本脚本里的方法名（bind true/false），避免为每个开关写一遍布局。
func _settings_onoff_row(page: Control, title: String, setter: String) -> Array:
	page.add_child(_label(title, 13, C_MUTED))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	page.add_child(row)
	var on_b := _btn("开", Callable(self, setter).bind(true), 0, 42)
	on_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(on_b)
	var off_b := _btn("关", Callable(self, setter).bind(false), 0, 42)
	off_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(off_b)
	return [on_b, off_b]


func _build_settings_drawer() -> void:
	settings_drawer = Control.new()
	settings_drawer.set_anchors_preset(Control.PRESET_FULL_RECT)
	settings_drawer.visible = false
	settings_drawer.z_index = 90
	add_child(settings_drawer)
	_scrim(settings_drawer, Callable(self, "_toggle_settings_drawer"))
	var panel := _panel((DESIGN_W - 720.0) * 0.5, (DESIGN_H - 900.0) * 0.5,
		720.0, 900.0, C_GOLD, settings_drawer, 18, true)
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 22)
	m.add_theme_constant_override("margin_right", 22)
	m.add_theme_constant_override("margin_top", 20)
	m.add_theme_constant_override("margin_bottom", 20)
	panel.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	m.add_child(v)

	var head := HBoxContainer.new()
	v.add_child(head)
	head.add_child(_label("设置", 34, C_GOLD))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	var close := _btn("", Callable(self, "_toggle_settings_drawer"), 56, 56, false, "close")
	close.add_theme_font_size_override("font_size", 28)
	head.add_child(close)
	var sub := _label("显示与操作偏好会自动保存；对局内右上角 ☰ 菜单也能切换部分项。", 12, C_MUTED)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(sub)

	# 分页标签：显示 / 个性化 / 音乐 / 操作。设置不再拖成一长条。
	var tab_bar := HBoxContainer.new()
	tab_bar.add_theme_constant_override("separation", 8)
	v.add_child(tab_bar)
	settings_tab_btns.clear()
	settings_pages.clear()
	for spec in [["display", "显示"], ["personalize", "个性化"], ["music", "音乐"], ["controls", "操作"]]:
		var tid := String(spec[0])
		var tb := _btn(String(spec[1]),
			Callable(self, "_set_settings_tab").bind(tid), 0, 44)
		tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab_bar.add_child(tb)
		settings_tab_btns[tid] = tb
	v.add_child(_hsep())

	# 内容区可上下滑：每页内容单独排，切换分页时只显示当前页。
	settings_page_scroll = ScrollContainer.new()
	settings_page_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	settings_page_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(settings_page_scroll)
	var pages := VBoxContainer.new()
	pages.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pages.add_theme_constant_override("separation", 10)
	settings_page_scroll.add_child(pages)
	var page_display := _settings_page("display", pages)
	var page_personalize := _settings_page("personalize", pages)
	var page_music := _settings_page("music", pages)
	var page_controls := _settings_page("controls", pages)

	# ---------- 显示页 ----------
	page_display.add_child(_label("背景主题", 13, C_MUTED))
	var theme_row := HBoxContainer.new()
	theme_row.add_theme_constant_override("separation", 8)
	page_display.add_child(theme_row)
	var th_l := _btn("", Callable(self, "_cycle_bg_theme").bind(-1), 46, 44, false, "chevron-left")
	theme_row.add_child(th_l)
	settings_theme_label = _label("", 16, C_TEXT)
	settings_theme_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings_theme_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	settings_theme_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	theme_row.add_child(settings_theme_label)
	var th_r := _btn("", Callable(self, "_cycle_bg_theme").bind(1), 46, 44, false, "chevron-right")
	theme_row.add_child(th_r)
	var th_hint := _label("切换战斗与首页的整幅背景及装饰描线色，自动保存；自定义图在「个性化」页导入。", 11, C_MUTED)
	th_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page_display.add_child(th_hint)

	# ---------- 动画与特效：总闸 + 分项（维护者 2026-12-10：所有动画特效都要能关） ----------
	page_display.add_child(_hsep())
	page_display.add_child(_label("动画与特效", 18, C_GOLD))
	var fxm := _settings_onoff_row(page_display, "总开关", "_set_fx_master")
	settings_fxm_on_btn = fxm[0]
	settings_fxm_off_btn = fxm[1]
	var fxm_hint := _label("关掉后所有动画与特效都不播（含胜利特效与奥义演出）。只关「动」不关「信息」：状态变化仍然即时刷新，卡牌照常显形，不影响规则与读牌。", 11, C_MUTED)
	fxm_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page_display.add_child(fxm_hint)

	var fxb := _settings_onoff_row(page_display, "战斗特效", "_set_fx_battle")
	settings_fxb_on_btn = fxb[0]
	settings_fxb_off_btn = fxb[1]
	var fxb_hint := _label("得分流光与脉冲、符文激活、结算链、弃牌 / 放逐飞卡、战力飘字、战场红框脉冲。", 11, C_MUTED)
	fxb_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page_display.add_child(fxb_hint)

	var fxa := _settings_onoff_row(page_display, "战场环境动画", "_set_fx_ambient")
	settings_fxa_on_btn = fxa[0]
	settings_fxa_off_btn = fxa[1]
	var fxa_hint := _label("战场卡下方的星辉呼吸与旋转能量弧（进入对局时挂载，中途切换下次进对局生效）。", 11, C_MUTED)
	fxa_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page_display.add_child(fxa_hint)

	var fxc := _settings_onoff_row(page_display, "卡牌动效", "_set_fx_card_anim")
	settings_fxc_on_btn = fxc[0]
	settings_fxc_off_btn = fxc[1]
	var fxc_hint := _label("出牌 / 移动 / 反应 / 抽牌 / 符文召出的飞行与落位。关闭后卡牌直接就位。", 11, C_MUTED)
	fxc_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page_display.add_child(fxc_hint)

	var fxu := _settings_onoff_row(page_display, "界面动效", "_set_fx_ui_motion")
	settings_fxu_on_btn = fxu[0]
	settings_fxu_off_btn = fxu[1]
	var fxu_hint := _label("弹窗进场、手牌悬停抬起、硬币翻转等界面补间。", 11, C_MUTED)
	fxu_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page_display.add_child(fxu_hint)

	var fxs := _settings_onoff_row(page_display, "震屏", "_set_fx_shake")
	settings_fxs_on_btn = fxs[0]
	settings_fxs_off_btn = fxs[1]
	var fxs_hint := _label("奥义演出的震屏。关闭后演出保留滤镜与字幕，只是不抖。", 11, C_MUTED)
	fxs_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page_display.add_child(fxs_hint)

	# ---------- UI 材质皮肤：经典墨玉 / 星辉换色 ----------
	page_display.add_child(_hsep())
	page_display.add_child(_label("UI 材质", 18, C_GOLD))
	var skin_row := HBoxContainer.new()
	skin_row.add_theme_constant_override("separation", 8)
	page_display.add_child(skin_row)
	settings_skin_classic_btn = _btn("经典 · 墨玉",
		Callable(self, "_set_ui_skin").bind(AppState.UI_SKIN_CLASSIC), 0, 42)
	settings_skin_classic_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	skin_row.add_child(settings_skin_classic_btn)
	settings_skin_star_btn = _btn("星辉 · 换色",
		Callable(self, "_set_ui_skin").bind(AppState.UI_SKIN_STAR), 0, 42)
	settings_skin_star_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	skin_row.add_child(settings_skin_star_btn)
	var skin_hint := _label("只换面板 / 按钮 / 弹窗九宫格的配色（靛蓝底 + 极光青描边），尺寸、圆角与层级不变；金边、红色危险与灰色禁用等语义色保留。切换后本页会重载一次以整屏生效。", 11, C_MUTED)
	skin_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page_display.add_child(skin_hint)

	# 胜利奥义演出：获胜结算播 1.5s「忍界宣言」式做旧收尾（滤镜+轻震屏+字幕）。
	page_display.add_child(_label("胜利奥义演出", 13, C_MUTED))
	var cine_row := HBoxContainer.new()
	cine_row.add_theme_constant_override("separation", 8)
	page_display.add_child(cine_row)
	settings_cine_on_btn = _btn("开", Callable(self, "_set_victory_cine").bind(true), 0, 42)
	settings_cine_on_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cine_row.add_child(settings_cine_on_btn)
	settings_cine_off_btn = _btn("关", Callable(self, "_set_victory_cine").bind(false), 0, 42)
	settings_cine_off_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cine_row.add_child(settings_cine_off_btn)
	var cine_hint := _label("获胜结算先播约 1.5 秒的「忍界宣言」式做旧收尾：全屏复古滤镜 + 轻微震屏 + 底部字幕「浪花淘尽，唯我屹立不倒」，播完再弹结算窗。", 11, C_MUTED)
	cine_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page_display.add_child(cine_hint)

	# ---------- 胜利特效挪到「个性化」页（样式切换 + 开关 + 试播） ----------

	# 窗口模式/分辨率只对桌面有意义；安卓强制全屏横屏，整块隐藏。
	var disp := VBoxContainer.new()
	disp.add_theme_constant_override("separation", 8)
	disp.visible = not DisplayFit.is_mobile()
	page_display.add_child(disp)
	disp.add_child(_label("窗口模式", 13, C_MUTED))
	var wm_row := HBoxContainer.new()
	wm_row.add_theme_constant_override("separation", 8)
	disp.add_child(wm_row)
	settings_win_btn = _btn("窗口化", Callable(self, "_set_window_mode").bind("windowed"), 0, 42)
	settings_win_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wm_row.add_child(settings_win_btn)
	settings_fs_btn = _btn("全屏", Callable(self, "_set_window_mode").bind("fullscreen"), 0, 42)
	settings_fs_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wm_row.add_child(settings_fs_btn)

	disp.add_child(_label("窗口分辨率", 13, C_MUTED))
	var res_row := HBoxContainer.new()
	res_row.add_theme_constant_override("separation", 8)
	disp.add_child(res_row)
	var res_l := _btn("", Callable(self, "_cycle_resolution").bind(-1), 46, 44, false, "chevron-left")
	res_row.add_child(res_l)
	settings_res_label = _label("", 16, C_TEXT)
	settings_res_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings_res_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	settings_res_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	res_row.add_child(settings_res_label)
	var res_r := _btn("", Callable(self, "_cycle_resolution").bind(1), 46, 44, false, "chevron-right")
	res_row.add_child(res_r)
	var res_hint := _label("窗口化时按所选尺寸居中显示；全屏始终跟随桌面分辨率。", 12, C_MUTED)
	res_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	disp.add_child(res_hint)
	var note := _label("适配：非 16:9 窗口下界面按 16:9 居中，多出的区域由背景铺满，不会被裁切。", 11, C_DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page_display.add_child(note)

	# ---------- 个性化页：玩家导入的背景 / 奥义图 ----------
	page_personalize.add_child(_label("自定义背景", 18, C_GOLD))
	page_personalize.add_child(_label("背景图", 13, C_MUTED))
	var bg_img_row := HBoxContainer.new()
	bg_img_row.add_theme_constant_override("separation", 8)
	page_personalize.add_child(bg_img_row)
	settings_bg_import_btn = _btn("导入背景图", Callable(self, "_open_image_import").bind("bg"), 0, 42)
	settings_bg_import_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bg_img_row.add_child(settings_bg_import_btn)
	settings_bg_reset_btn = _btn("恢复默认", Callable(self, "_reset_bg_image"), 0, 42)
	bg_img_row.add_child(settings_bg_reset_btn)
	var bg_img_hint := _label("支持 PNG/JPG/WebP。导入后立即应用到首页与战斗页，并记为「自定义」主题（主题在「显示」页切换）。", 11, C_MUTED)
	bg_img_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page_personalize.add_child(bg_img_hint)

	page_personalize.add_child(_hsep())

	page_personalize.add_child(_label("自定义奥义图", 18, C_GOLD))
	page_personalize.add_child(_label("奥义演出照片", 13, C_MUTED))
	var cine_img_row := HBoxContainer.new()
	cine_img_row.add_theme_constant_override("separation", 8)
	page_personalize.add_child(cine_img_row)
	settings_cine_preview_btn = _btn("试播", Callable(self, "_preview_victory_cine"), 90, 42)
	cine_img_row.add_child(settings_cine_preview_btn)
	settings_cine_import_btn = _btn("导入奥义图", Callable(self, "_open_image_import").bind("cine"), 0, 42)
	settings_cine_import_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cine_img_row.add_child(settings_cine_import_btn)
	settings_cine_reset_btn = _btn("恢复默认", Callable(self, "_reset_cine_image"), 0, 42)
	cine_img_row.add_child(settings_cine_reset_btn)
	# 内置奥义图切换：只有一张内置图时不再生成切换行（2026-12-07 删除新版 v2）。
	settings_cine_pick_btns.clear()
	if AppState.VICTORY_PHOTOS.size() > 1:
		page_personalize.add_child(_label("内置奥义图", 13, C_MUTED))
		var cine_pick_row := HBoxContainer.new()
		cine_pick_row.add_theme_constant_override("separation", 8)
		page_personalize.add_child(cine_pick_row)
		for spec in AppState.VICTORY_PHOTOS:
			var cpid := String((spec as Dictionary).get("id", ""))
			var cbtn := _btn(String((spec as Dictionary).get("label", cpid)),
				Callable(self, "_set_victory_photo").bind(cpid), 0, 42)
			cbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			cine_pick_row.add_child(cbtn)
			settings_cine_pick_btns[cpid] = cbtn
	var cine_img_hint := _label("建议 16:9 横图。内置奥义图只有初版（默认）；导入自定义图后优先用自定义，点「恢复默认」切回初版。下次获胜生效，「试播」可即时预览。", 11, C_MUTED)
	cine_img_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page_personalize.add_child(cine_img_hint)

	# 奥义字幕自定义：奥义演出底部的那句话，留空回退默认。
	page_personalize.add_child(_hsep())
	page_personalize.add_child(_label("奥义字幕", 13, C_MUTED))
	settings_caption_edit = LineEdit.new()
	settings_caption_edit.custom_minimum_size = Vector2(0, 42)
	settings_caption_edit.max_length = 30
	settings_caption_edit.text = AppState.victory_caption
	settings_caption_edit.placeholder_text = "获胜结算字幕，留空用默认「浪花淘尽，唯我屹立不倒」"
	settings_caption_edit.add_theme_font_size_override("font_size", DisplayFit.ui_font(14))
	settings_caption_edit.text_submitted.connect(Callable(self, "_set_victory_caption"))
	settings_caption_edit.focus_exited.connect(func() -> void:
		_set_victory_caption(settings_caption_edit.text))
	page_personalize.add_child(settings_caption_edit)
	var cap_hint := _label("奥义演出底部显示的中文台词，最长 30 字；输入后回车或点别处即保存。", 11, C_MUTED)
	cap_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page_personalize.add_child(cap_hint)

	# 胜利特效：两种样式（金涟 / 水墨圣光）+ 开关 + 试播，与奥义演出相互独立。
	page_personalize.add_child(_hsep())
	page_personalize.add_child(_label("胜利特效", 18, C_GOLD))
	page_personalize.add_child(_label("特效样式", 13, C_MUTED))
	var fx_style_row := HBoxContainer.new()
	fx_style_row.add_theme_constant_override("separation", 8)
	page_personalize.add_child(fx_style_row)
	settings_fx_gold_btn = _btn("金涟·收束", Callable(self, "_set_victory_fx_style").bind(AppState.VICTORY_FX_GOLD), 0, 42)
	settings_fx_gold_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fx_style_row.add_child(settings_fx_gold_btn)
	settings_fx_ink_btn = _btn("冲击帧·金涟", Callable(self, "_set_victory_fx_style").bind(AppState.VICTORY_FX_INK), 0, 42)
	settings_fx_ink_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fx_style_row.add_child(settings_fx_ink_btn)
	page_personalize.add_child(_label("播放", 13, C_MUTED))
	var fx_row := HBoxContainer.new()
	fx_row.add_theme_constant_override("separation", 8)
	page_personalize.add_child(fx_row)
	settings_fx_on_btn = _btn("开", Callable(self, "_set_victory_fx").bind(true), 0, 42)
	settings_fx_on_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fx_row.add_child(settings_fx_on_btn)
	settings_fx_off_btn = _btn("关", Callable(self, "_set_victory_fx").bind(false), 0, 42)
	settings_fx_off_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fx_row.add_child(settings_fx_off_btn)
	settings_fx_preview_btn = _btn("试播", Callable(self, "_preview_victory_fx"), 90, 42)
	fx_row.add_child(settings_fx_preview_btn)
	var fx_hint := _label("「金涟」：金色涟漪从奖杯涌出扩散。「冲击帧」：整屏冲击放射帧 + 金涟同一个中心一起扩出去 + 收尾镀金碎成金屑。两种都能点「试播」直接看。与「胜利奥义演出」相互独立，两项全关则获胜后直接进入结算弹窗。", 11, C_MUTED)
	fx_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page_personalize.add_child(fx_hint)

	# ---------- 音乐页 ----------
	# 音效风格：四档音色方案（取自 AudioDirector.PROFILES），切换即时生效并自动试听。
	page_music.add_child(_label("音效风格", 18, C_GOLD))
	var sf_row := HBoxContainer.new()
	sf_row.add_theme_constant_override("separation", 8)
	page_music.add_child(sf_row)
	settings_sfx_btns.clear()
	for spec in AudioDirectorScript.PROFILES:
		var pid := String((spec as Dictionary).get("id", ""))
		var btn := _btn(String((spec as Dictionary).get("label", pid)),
			Callable(self, "_set_sfx_profile").bind(pid), 0, 42)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sf_row.add_child(btn)
		settings_sfx_btns[pid] = btn
	var sf_hint := _label("水墨 = 纸木石竹、干燥克制；电玩 = 方波扫频、街机亮感；水晶 = 高频泛音、通透晶莹；联盟 = 魔法扫频、史诗号角。切换即生效并自动试听，偏好自动保存。", 11, C_MUTED)
	sf_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page_music.add_child(sf_hint)
	var sp_row := HBoxContainer.new()
	sp_row.add_theme_constant_override("separation", 8)
	page_music.add_child(sp_row)
	var sp_label := _label("试听：出牌 → 得分 → 受击", 13, C_MUTED)
	sp_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sp_row.add_child(sp_label)
	sp_row.add_child(_btn("试听音效", Callable(self, "_preview_sfx"), 100, 36))

	page_music.add_child(_label("音乐", 18, C_GOLD))
	var m_row := HBoxContainer.new()
	m_row.add_theme_constant_override("separation", 8)
	page_music.add_child(m_row)
	settings_music_on_btn = _btn("开", Callable(self, "_set_music_enabled").bind(true), 0, 42)
	settings_music_on_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m_row.add_child(settings_music_on_btn)
	settings_music_off_btn = _btn("关", Callable(self, "_set_music_enabled").bind(false), 0, 42)
	settings_music_off_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m_row.add_child(settings_music_off_btn)
	var mv_row := HBoxContainer.new()
	mv_row.add_theme_constant_override("separation", 8)
	page_music.add_child(mv_row)
	mv_row.add_child(_btn("-", Callable(self, "_music_volume_step").bind(-0.1), 46, 42))
	settings_music_vol_label = _label("", 16, C_TEXT)
	settings_music_vol_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings_music_vol_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	settings_music_vol_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	mv_row.add_child(settings_music_vol_label)
	mv_row.add_child(_btn("+", Callable(self, "_music_volume_step").bind(0.1), 46, 42))
	var mi_row := HBoxContainer.new()
	mi_row.add_theme_constant_override("separation", 8)
	page_music.add_child(mi_row)
	settings_music_import_btn = _btn("导入音乐", Callable(self, "_open_music_import"), 0, 42)
	settings_music_import_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mi_row.add_child(settings_music_import_btn)
	settings_music_default_btn = _btn("恢复内置", Callable(self, "_use_builtin_music"), 0, 42)
	settings_music_default_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mi_row.add_child(settings_music_default_btn)
	page_music.add_child(_label("大厅曲目（点选立即切换）", 13, C_MUTED))
	settings_music_menu_box = HFlowContainer.new()
	settings_music_menu_box.add_theme_constant_override("h_separation", 8)
	settings_music_menu_box.add_theme_constant_override("v_separation", 8)
	page_music.add_child(settings_music_menu_box)
	var bh := HBoxContainer.new()
	bh.add_theme_constant_override("separation", 8)
	page_music.add_child(bh)
	var bl := _label("战斗曲目（进入对局生效）", 13, C_MUTED)
	bl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bh.add_child(bl)
	bh.add_child(_btn("试听", Callable(self, "_preview_music").bind("battle"), 72, 36))
	settings_music_battle_box = HFlowContainer.new()
	settings_music_battle_box.add_theme_constant_override("h_separation", 8)
	settings_music_battle_box.add_theme_constant_override("v_separation", 8)
	page_music.add_child(settings_music_battle_box)
	var m_hint := _label("两行分别保存：大厅点选立即切换，战斗曲目可先「试听」，进入对局自动生效。「默认」= 大厅 Legends Never Die、战斗 RISE（缺失时 theme 兜底）。导入音乐会同时覆盖两场景；要用不同曲目请先「恢复内置」。", 11, C_MUTED)
	m_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page_music.add_child(m_hint)

	# ---------- 操作页 ----------
	page_controls.add_child(_label("操作", 18, C_GOLD))
	page_controls.add_child(_label("单位打出方式", 13, C_MUTED))
	var pm_row := HBoxContainer.new()
	pm_row.add_theme_constant_override("separation", 8)
	page_controls.add_child(pm_row)
	settings_click_btn = _btn("点击打出", Callable(self, "_set_play_mode").bind("click"), 0, 42)
	settings_click_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pm_row.add_child(settings_click_btn)
	settings_drag_btn = _btn("拖曳打出", Callable(self, "_set_play_mode").bind("drag"), 0, 42)
	settings_drag_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pm_row.add_child(settings_drag_btn)
	var pm_hint := _label("点击：点手牌 → 点金色落点；拖曳：按住手牌拖到落点松手。法术始终点击即施放。", 11, C_MUTED)
	pm_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page_controls.add_child(pm_hint)

	page_controls.add_child(_label("指向选择", 13, C_MUTED))
	var tp_row := HBoxContainer.new()
	tp_row.add_theme_constant_override("separation", 8)
	page_controls.add_child(tp_row)
	settings_picker_on_btn = _btn("弹窗选择", Callable(self, "_set_target_picker").bind(true), 0, 42)
	settings_picker_on_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tp_row.add_child(settings_picker_on_btn)
	settings_picker_off_btn = _btn("直接点选", Callable(self, "_set_target_picker").bind(false), 0, 42)
	settings_picker_off_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tp_row.add_child(settings_picker_off_btn)
	var tp_hint := _label("弹窗（默认）：点战场/单位后列出所有合法目标；直接点选：精确点单位卡。", 11, C_MUTED)
	tp_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page_controls.add_child(tp_hint)

	page_controls.add_child(_label("符能回费", 13, C_MUTED))
	var pp_row := HBoxContainer.new()
	pp_row.add_theme_constant_override("separation", 8)
	page_controls.add_child(pp_row)
	settings_power_auto_btn = _btn("自动", Callable(self, "_set_manual_power_pay").bind(false), 0, 42)
	settings_power_auto_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pp_row.add_child(settings_power_auto_btn)
	settings_power_manual_btn = _btn("手动弹窗", Callable(self, "_set_manual_power_pay").bind(true), 0, 42)
	settings_power_manual_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pp_row.add_child(settings_power_manual_btn)
	var pp_hint := _label("打出手牌或发动技能（传奇 [T]/[强化]/黑市/腕豪/刀锋舞者）需要回收符文支付符能时：自动按「已横置优先、不占法力」挑选；手动则每次弹窗，由你自己点选要回收哪些符文。", 11, C_MUTED)
	pp_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page_controls.add_child(pp_hint)

	page_controls.add_child(_label("法力横置", 13, C_MUTED))
	var mm_row := HBoxContainer.new()
	mm_row.add_theme_constant_override("separation", 8)
	page_controls.add_child(mm_row)
	settings_mana_auto_btn = _btn("自动", Callable(self, "_set_manual_mana_pay").bind(false), 0, 42)
	settings_mana_auto_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mm_row.add_child(settings_mana_auto_btn)
	settings_mana_manual_btn = _btn("手动弹窗", Callable(self, "_set_manual_mana_pay").bind(true), 0, 42)
	settings_mana_manual_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mm_row.add_child(settings_mana_manual_btn)
	var mm_hint := _label("手动（默认）：需要横置符文产法力时也弹窗，先选横置哪几枚、再选回收哪几枚；自动：纯法力费用直接横置，只有需要回收符能时才弹窗。", 11, C_MUTED)
	mm_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page_controls.add_child(mm_hint)

	page_controls.add_child(_label("单位战力标记", 13, C_MUTED))
	var mg_row := HBoxContainer.new()
	mg_row.add_theme_constant_override("separation", 8)
	page_controls.add_child(mg_row)
	settings_might_always_btn = _btn("常驻", Callable(self, "_set_might_display").bind("always"), 0, 42)
	settings_might_always_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mg_row.add_child(settings_might_always_btn)
	settings_might_changed_btn = _btn("变化时", Callable(self, "_set_might_display").bind("changed"), 0, 42)
	settings_might_changed_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mg_row.add_child(settings_might_changed_btn)

	# 手机触摸滚动：内容区容器改 PASS，按住空白处才能拖动滚动。
	_allow_touch_scroll(settings_page_scroll)

	# 底部动作条紧贴面板底；这里不能再放一个 EXPAND 的空白占位——
	# 它和滚动区平分剩余高度，滚动视口只剩一半，720p 字号补偿后内容就被裁掉。
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 10)
	v.add_child(foot)
	foot.add_child(_btn("恢复默认", Callable(self, "_reset_settings"), 140, 46))
	var fsp := Control.new()
	fsp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(fsp)
	foot.add_child(_btn("关闭", Callable(self, "_toggle_settings_drawer"), 140, 46, true))
	_set_settings_tab(settings_tab)


func _settings_page(id: String, parent: VBoxContainer) -> VBoxContainer:
	var p := VBoxContainer.new()
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.add_theme_constant_override("separation", 10)
	parent.add_child(p)
	settings_pages[id] = p
	return p


func _settings_tab_label(id: String) -> String:
	match id:
		"display":
			return "显示"
		"personalize":
			return "个性化"
		"music":
			return "音乐"
		"controls":
			return "操作"
	return id


func _refresh_settings_tabs() -> void:
	for k in settings_tab_btns.keys():
		var b: Button = settings_tab_btns[k]
		if b == null:
			continue
		var on := String(k) == settings_tab
		_style_btn(b, on)
		b.text = _settings_tab_label(String(k)) + ("  ✓" if on else "")


func _set_settings_tab(id: String) -> void:
	if not settings_pages.has(id):
		return
	settings_tab = id
	for k in settings_pages.keys():
		var page := settings_pages[k] as Control
		if page != null:
			page.visible = String(k) == id
	_refresh_settings_tabs()
	if settings_page_scroll != null:
		settings_page_scroll.scroll_vertical = 0
func _toggle_settings_drawer() -> void:
	if settings_drawer == null:
		return
	settings_drawer.visible = not settings_drawer.visible
	if settings_drawer.visible:
		if deck_drawer != null:
			deck_drawer.visible = false
		if ai_drawer != null:
			ai_drawer.visible = false
		if replay_drawer != null:
			replay_drawer.visible = false
		_refresh_settings_ui()
		_set_settings_tab(settings_tab)
	else:
		# 试听可能正在放战斗曲；关掉设置页回到大厅曲。
		var md := _music_node()
		if md != null:
			md.play_menu()


func _refresh_settings_ui() -> void:
	if settings_drawer == null:
		return
	var win := AppState.window_mode == "windowed"
	_style_btn(settings_win_btn, win)
	_style_btn(settings_fs_btn, not win)
	settings_win_btn.text = "窗口化" + ("  ✓" if win else "")
	settings_fs_btn.text = "全屏" + ("" if win else "  ✓")
	# 换显示器后旧档位可能放不下：本次运行暂用自适应，但不改写玩家选择，
	# 换回能放下的屏幕后仍按原档位启动（避免设置被静默改掉）。
	var res_txt := DisplayFit.resolution_label(AppState.window_size)
	if AppState.window_size != Vector2i.ZERO \
			and DisplayFit.effective_size(AppState.window_size) != AppState.window_size:
		res_txt = "%d × %d（超出屏幕，暂用自适应）" % [
			AppState.window_size.x, AppState.window_size.y]
	settings_res_label.text = res_txt
	settings_res_label.add_theme_color_override("font_color", C_TEXT if win else C_DIM)
	var drag := AppState.play_mode == "drag"
	_style_btn(settings_click_btn, not drag)
	_style_btn(settings_drag_btn, drag)
	settings_click_btn.text = "点击打出" + ("" if drag else "  ✓")
	settings_drag_btn.text = "拖曳打出" + ("  ✓" if drag else "")
	var changed := AppState.might_display == "changed"
	_style_btn(settings_might_always_btn, not changed)
	_style_btn(settings_might_changed_btn, changed)
	settings_might_always_btn.text = "常驻" + ("" if changed else "  ✓")
	settings_might_changed_btn.text = "变化时" + ("  ✓" if changed else "")
	var tp := AppState.target_picker
	_style_btn(settings_picker_on_btn, tp)
	_style_btn(settings_picker_off_btn, not tp)
	settings_picker_on_btn.text = "弹窗选择" + ("  ✓" if tp else "")
	settings_picker_off_btn.text = "直接点选" + ("" if tp else "  ✓")
	var mpp := AppState.manual_power_pay
	_style_btn(settings_power_auto_btn, not mpp)
	_style_btn(settings_power_manual_btn, mpp)
	settings_power_auto_btn.text = "自动" + ("" if mpp else "  ✓")
	settings_power_manual_btn.text = "手动弹窗" + ("  ✓" if mpp else "")
	var mmp := AppState.manual_mana_pay
	_style_btn(settings_mana_auto_btn, not mmp)
	_style_btn(settings_mana_manual_btn, mmp)
	settings_mana_auto_btn.text = "自动" + ("" if mmp else "  ✓")
	settings_mana_manual_btn.text = "手动弹窗" + ("  ✓" if mmp else "")
	var cine := AppState.victory_cine
	_style_btn(settings_cine_on_btn, cine)
	_style_btn(settings_cine_off_btn, not cine)
	settings_cine_on_btn.text = "开" + ("  ✓" if cine else "")
	settings_cine_off_btn.text = "关" + ("" if cine else "  ✓")
	var vfx := AppState.victory_fx
	_style_btn(settings_fx_on_btn, vfx)
	_style_btn(settings_fx_off_btn, not vfx)
	settings_fx_on_btn.text = "开" + ("  ✓" if vfx else "")
	settings_fx_off_btn.text = "关" + ("" if vfx else "  ✓")
	var fx_style := AppState.victory_fx_style
	_style_btn(settings_fx_gold_btn, fx_style == AppState.VICTORY_FX_GOLD)
	_style_btn(settings_fx_ink_btn, fx_style == AppState.VICTORY_FX_INK)
	settings_fx_gold_btn.text = "金涟·收束" + ("  ✓" if fx_style == AppState.VICTORY_FX_GOLD else "")
	settings_fx_ink_btn.text = "冲击帧·金涟" + ("  ✓" if fx_style == AppState.VICTORY_FX_INK else "")
	# 动画与特效：总闸 + 五个分项 + UI 材质皮肤
	_sync_onoff(settings_fxm_on_btn, settings_fxm_off_btn, AppState.fx_master)
	_sync_onoff(settings_fxb_on_btn, settings_fxb_off_btn, AppState.fx_battle)
	_sync_onoff(settings_fxa_on_btn, settings_fxa_off_btn, AppState.fx_ambient)
	_sync_onoff(settings_fxc_on_btn, settings_fxc_off_btn, AppState.fx_card_anim)
	_sync_onoff(settings_fxu_on_btn, settings_fxu_off_btn, AppState.fx_ui_motion)
	_sync_onoff(settings_fxs_on_btn, settings_fxs_off_btn, AppState.fx_shake)
	var star_skin := AppState.ui_skin == AppState.UI_SKIN_STAR
	_style_btn(settings_skin_classic_btn, not star_skin)
	_style_btn(settings_skin_star_btn, star_skin)
	settings_skin_classic_btn.text = "经典 · 墨玉" + ("" if star_skin else "  ✓")
	settings_skin_star_btn.text = "星辉 · 换色" + ("  ✓" if star_skin else "")
	_refresh_settings_tabs()
	if settings_theme_label != null:
		settings_theme_label.text = String(AppState.theme_cfg().get("label", ""))
	if settings_bg_import_btn != null:
		var has_bg := not AppState.custom_bg_path.is_empty()
		settings_bg_import_btn.text = "更换背景图" if has_bg else "导入背景图"
		settings_bg_reset_btn.disabled = not has_bg
	for cpid in settings_cine_pick_btns:
		var cb: Button = settings_cine_pick_btns[cpid]
		var cb_on := AppState.custom_cine_path.is_empty() and String(cpid) == AppState.victory_photo_id
		_style_btn(cb, cb_on)
		var cb_label := String(cpid)
		for spec in AppState.VICTORY_PHOTOS:
			if String((spec as Dictionary).get("id", "")) == String(cpid):
				cb_label = String((spec as Dictionary).get("label", cpid))
				break
		cb.text = cb_label + ("  ✓" if cb_on else "")
	if settings_cine_import_btn != null:
		var has_cine := not AppState.custom_cine_path.is_empty()
		settings_cine_import_btn.text = "更换奥义图" if has_cine else "导入奥义图"
		settings_cine_reset_btn.disabled = not has_cine
	if not settings_sfx_btns.is_empty():
		for pid in settings_sfx_btns:
			var b: Button = settings_sfx_btns[pid]
			var on: bool = String(pid) == AppState.sfx_profile
			_style_btn(b, on)
			b.text = String((b.text as String).replace("  ✓", "")) + ("  ✓" if on else "")
	if settings_music_on_btn != null:
		var music_on := AppState.music_enabled
		_style_btn(settings_music_on_btn, music_on)
		_style_btn(settings_music_off_btn, not music_on)
		settings_music_on_btn.text = "开" + ("  ✓" if music_on else "")
		settings_music_off_btn.text = "关" + ("" if music_on else "  ✓")
		settings_music_vol_label.text = "音量 %d%%" % int(round(AppState.music_volume * 100.0))
		var md := _music_node()
		var custom: bool = md != null and bool(md.is_custom())
		settings_music_import_btn.text = "更换音乐" if custom else "导入音乐"
		settings_music_default_btn.disabled = not custom
		_refresh_music_tracks()


func _set_music_enabled(v: bool) -> void:
	AppState.music_enabled = v
	AppState.save_settings()
	var md := _music_node()
	if md != null:
		md.set_enabled(v)
	_refresh_settings_ui()
	_hint("音乐已%s" % ("开启" if v else "关闭"))


func _sfx_profile_label(pid: String) -> String:
	for spec in AudioDirectorScript.PROFILES:
		if String((spec as Dictionary).get("id", "")) == pid:
			return String((spec as Dictionary).get("label", pid))
	return pid


## 切换音效风格：即时生效（AudioDirector 清空波形缓存换合成器）+ 持久化 + 自动试听。
func _set_sfx_profile(pid: String) -> void:
	if pid != "ink" and pid != "arcade" and pid != "crystal" and pid != "lol":
		return
	AppState.sfx_profile = pid
	AppState.save_settings()
	var ad := _audio_node()
	if ad != null and ad.has_method("set_profile"):
		ad.set_profile(pid)
	_refresh_settings_ui()
	_hint("音效风格：%s" % _sfx_profile_label(pid))
	_preview_sfx()


## 试听：出牌 → 得分 → 受击，覆盖纸/竹/木三类合成机理。
## 三声间隔 180ms，避开同 cue 60ms 冷却与 24ms 全局门控，也便于听清层次。
func _preview_sfx() -> void:
	var ad := _audio_node()
	if ad == null or not ad.has_method("play") or get_tree() == null:
		return
	ad.call("play", "card_play", {})
	await get_tree().create_timer(0.18).timeout
	if not is_instance_valid(ad):
		return
	ad.call("play", "score_up", {})
	await get_tree().create_timer(0.18).timeout
	if not is_instance_valid(ad):
		return
	ad.call("play", "damage_hit", {})


func _set_victory_cine(v: bool) -> void:
	AppState.victory_cine = v
	AppState.save_settings()
	_refresh_settings_ui()


func _set_victory_fx(v: bool) -> void:
	AppState.victory_fx = v
	AppState.save_settings()
	_refresh_settings_ui()


## ---------------- 动画与特效总控（显示页） ----------------
## 每个开关都是「总闸 AND 分项」：总闸关掉时，分项按钮仍显示各自的选择，
## 但实际一律不播（口径见 AppState.fx_*_on()）。
func _set_fx_master(v: bool) -> void:
	AppState.fx_master = v
	AppState.save_settings()
	_refresh_settings_ui()
	_hint("动画与特效已%s" % ("全部开启" if v else "全部关闭"))


func _set_fx_battle(v: bool) -> void:
	AppState.fx_battle = v
	AppState.save_settings()
	_refresh_settings_ui()


func _set_fx_ambient(v: bool) -> void:
	AppState.fx_ambient = v
	AppState.save_settings()
	_refresh_settings_ui()


func _set_fx_card_anim(v: bool) -> void:
	AppState.fx_card_anim = v
	AppState.save_settings()
	_refresh_settings_ui()


func _set_fx_ui_motion(v: bool) -> void:
	AppState.fx_ui_motion = v
	AppState.save_settings()
	_refresh_settings_ui()


func _set_fx_shake(v: bool) -> void:
	AppState.fx_shake = v
	AppState.save_settings()
	_refresh_settings_ui()


## 切换 UI 材质皮肤：经典 / 星辉。
## 材质是全局缓存（UISkin._cache），必须清缓存 + 重建界面才能整屏换过来，
## 所以这里直接重载当前场景（AppState 静态变量保留，卡组选择不丢）。
## 正在编辑卡组时不重载（避免丢未保存的编辑），只提示下次进入生效。
func _set_ui_skin(v: String) -> void:
	var skin := v if (v == AppState.UI_SKIN_STAR or v == AppState.UI_SKIN_CLASSIC) \
		else AppState.UI_SKIN_CLASSIC
	if skin == AppState.ui_skin:
		return
	AppState.ui_skin = skin
	UISkin.set_skin(skin)
	AppState.save_settings()
	if editor != null and editor.visible:
		_refresh_settings_ui()
		_hint("UI 材质已切到「%s」，保存卡组后重进首页即可整屏生效" % AppState.ui_skin_label())
		return
	AppState.reopen_settings_on_boot = true
	get_tree().reload_current_scene()


## 换材质后场景重载：把设置抽屉重新开在「显示」页。
func _reopen_settings_after_reload() -> void:
	if settings_drawer == null:
		return
	_set_settings_tab("display")
	if not settings_drawer.visible:
		_toggle_settings_drawer()
	_refresh_settings_ui()


## 切换胜利特效样式（金涟 / 水墨圣光）：下次获胜结算生效。
func _set_victory_fx_style(v: int) -> void:
	# 按钮上有 ✓ 反馈，不再弹「胜利特效样式：…」的提示条。
	AppState.victory_fx_style = clampi(v, AppState.VICTORY_FX_GOLD, AppState.VICTORY_FX_INK)
	AppState.save_settings()
	_refresh_settings_ui()


## 试播胜利特效：两种样式都真的播一遍（首页没有奖杯，放射中心取屏幕中上部）。
func _preview_victory_fx() -> void:
	_close_victory_ink_preview()
	var layer := Control.new()
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.z_index = 210
	layer.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed:
			_close_victory_ink_preview())
	add_child(layer)
	ink_preview_layer = layer
	var center := Vector2(DESIGN_W * 0.5, DESIGN_H * 0.42)
	var wait := 2.0
	if AppState.victory_fx_style == AppState.VICTORY_FX_INK:
		var fx: Node2D = load("res://scripts/VictoryInkFx.gd").new()
		fx.set("center", center)
		layer.add_child(fx)
		var ring: Node2D = load("res://scripts/VictoryGoldFx.gd").new()
		ring.set("center", center)
		ring.set("reach", 780.0)
		ring.z_index = 1
		fx.add_child(ring)
		wait = 3.0
	else:
		var gold: Node2D = load("res://scripts/VictoryGoldFx.gd").new()
		gold.set("center", center)
		layer.add_child(gold)
	# 播放中任意点一下提前关；到点自动回收。
	await get_tree().create_timer(wait).timeout
	_close_victory_ink_preview()


func _close_victory_ink_preview() -> void:
	if ink_preview_layer != null and is_instance_valid(ink_preview_layer):
		ink_preview_layer.queue_free()
	ink_preview_layer = null


func _set_victory_caption(text: String) -> void:
	var t := text.strip_edges()
	if t == "":
		t = AppState.VICTORY_CAPTION_DEFAULT
	t = t.substr(0, 30)
	AppState.victory_caption = t
	AppState.save_settings()
	if settings_caption_edit != null and not settings_caption_edit.has_focus():
		settings_caption_edit.text = t
	_hint("奥义字幕已保存：%s" % t)


func _music_volume_step(d: float) -> void:
	AppState.music_volume = clampf(AppState.music_volume + d, 0.0, 1.0)
	AppState.save_settings()
	var md := _music_node()
	if md != null:
		md.set_volume(AppState.music_volume)
	_refresh_settings_ui()
	_hint("音乐音量 %d%%" % int(round(AppState.music_volume * 100.0)))


func _open_music_import() -> void:
	if music_file_dialog == null:
		music_file_dialog = FileDialog.new()
		music_file_dialog.use_native_dialog = true
		music_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
		music_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		music_file_dialog.filters = PackedStringArray(["*.ogg, *.mp3, *.wav ; 音频文件"])
		music_file_dialog.title = "导入音乐"
		music_file_dialog.file_selected.connect(_on_music_file_selected)
		add_child(music_file_dialog)
	music_file_dialog.popup_centered_ratio(0.7)


func _on_music_file_selected(path: String) -> void:
	var md := _music_node()
	var err: int = ERR_UNAVAILABLE
	if md != null:
		err = md.import_custom(path)
	if err == OK:
		_hint("音乐已导入并切换为自定义 BGM")
	else:
		_hint("导入失败（%d）：请选 OGG/MP3/WAV；安卓也可把文件放到 user://music/ 后重试" % err)
	_refresh_settings_ui()


## 自定义背景 / 奥义图：文件选择器（与「导入音乐」同一套原生对话框口径）。
func _open_image_import(kind: String) -> void:
	_image_import_kind = kind
	if image_file_dialog == null:
		image_file_dialog = FileDialog.new()
		image_file_dialog.use_native_dialog = true
		image_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
		image_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		image_file_dialog.filters = PackedStringArray(
			["*.png, *.jpg, *.jpeg, *.webp ; 图片文件"])
		image_file_dialog.file_selected.connect(_on_image_file_selected)
		add_child(image_file_dialog)
	image_file_dialog.title = "导入背景图" if kind == "bg" else "导入奥义图"
	image_file_dialog.popup_centered_ratio(0.7)


func _on_image_file_selected(path: String) -> void:
	var err := AppState.import_custom_image(path, _image_import_kind)
	if err == OK:
		AppState.save_settings()
		queue_redraw()
		if _image_import_kind == "bg":
			_hint("背景图已导入并应用")
		else:
			_hint("奥义图已导入，下次获胜时生效")
	else:
		_hint("导入失败（%d）：请选 PNG/JPG/WebP 图片" % err)
	_refresh_settings_ui()


func _reset_bg_image() -> void:
	AppState.clear_custom_image("bg")
	AppState.save_settings()
	queue_redraw()
	_refresh_settings_ui()
	_hint("已恢复默认背景")


## 切换内置奥义图：记住选择，并把自定义图让出来（否则自定义一直优先，看不出变化）。
func _set_victory_photo(pid: String) -> void:
	AppState.victory_photo_id = pid
	AppState.custom_cine_path = ""
	AppState.save_settings()
	_refresh_settings_ui()


func _reset_cine_image() -> void:
	AppState.clear_custom_image("cine")
	# 「恢复默认」= 回到最早那张内置图（默认图），而不是保留上次手选的内置图。
	AppState.victory_photo_id = AppState.VICTORY_PHOTO_DEFAULT_ID
	AppState.save_settings()
	_refresh_settings_ui()
	_hint("已恢复默认奥义图")


## 奥义演出试播：按正式演出的视觉口径预览当前奥义图（做旧滤镜 + 字幕），
## 不进入对局。点击任意处或 2.2s 后自动淡出。
func _preview_victory_cine() -> void:
	_close_cine_preview()
	var layer := Control.new()
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_STOP
	layer.z_index = 200
	layer.gui_input.connect(_on_cine_preview_input)
	add_child(layer)
	cine_preview_layer = layer

	var photo := TextureRect.new()
	photo.texture = AppState.victory_photo_texture()
	photo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	photo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	photo.set_anchors_preset(Control.PRESET_FULL_RECT)
	photo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	photo.modulate.a = 0.0
	layer.add_child(photo)
	create_tween().tween_property(photo, "modulate:a", 1.0, 0.2)

	# 做旧滤镜：复用战斗页同一份 shader，保证试播与正式演出同色调。
	var grade := ColorRect.new()
	grade.set_anchors_preset(Control.PRESET_FULL_RECT)
	grade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var grade_src := String(
		(load("res://scripts/BattleScreen.gd") as Script)
			.get_script_constant_map().get("CINE_GRADE_SHADER", ""))
	if not grade_src.is_empty():
		var sh := Shader.new()
		sh.code = grade_src
		var mat := ShaderMaterial.new()
		mat.shader = sh
		mat.set_shader_parameter("strength", 0.0)
		grade.material = mat
		var tg := create_tween()
		tg.tween_property(mat, "shader_parameter/strength", 1.0, 0.35)
	layer.add_child(grade)

	# 底部羽化黑垫 + 当前字幕文案（与正式演出同一位置/字号）。
	var band := TextureRect.new()
	band.texture = load("res://assets/ui/fx/cine_band.png")
	band.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	band.stretch_mode = TextureRect.STRETCH_SCALE
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.position = Vector2((DESIGN_W - 1240.0) * 0.5, DESIGN_H - 208.0)
	band.size = Vector2(1240, 218)
	band.modulate.a = 0.0
	layer.add_child(band)
	var capt := _label(AppState.victory_caption, 46, Color(0.96, 0.96, 0.94))
	capt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	capt.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	capt.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	capt.add_theme_constant_override("outline_size", 6)
	capt.size = Vector2(1240, 218)
	capt.position = band.position
	capt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(capt)
	var tc := create_tween()
	tc.tween_interval(0.5)
	tc.tween_property(band, "modulate:a", 1.0, 0.45)

	var tip := _label("试播中 · 点击任意处关闭", 16, Color(1, 1, 1, 0.72))
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip.position = Vector2(0, 44)
	tip.size = Vector2(DESIGN_W, 36)
	tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(tip)

	var life := create_tween()
	life.tween_interval(2.2)
	life.tween_callback(_close_cine_preview)


func _on_cine_preview_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed:
		_close_cine_preview()
	elif ev is InputEventScreenTouch and (ev as InputEventScreenTouch).pressed:
		_close_cine_preview()


func _close_cine_preview() -> void:
	if cine_preview_layer == null or not is_instance_valid(cine_preview_layer):
		cine_preview_layer = null
		return
	var layer := cine_preview_layer
	cine_preview_layer = null
	var tw := create_tween()
	tw.tween_property(layer, "modulate:a", 0.0, 0.3)
	tw.tween_callback(layer.queue_free)


func _use_builtin_music() -> void:
	var md := _music_node()
	if md != null:
		md.use_builtin()
	_refresh_settings_ui()
	_hint("已恢复内置 BGM")


## 重建两行内置曲目按钮：大厅 / 战斗各自「默认」+ 目录里实际存在的每首。
func _refresh_music_tracks() -> void:
	_fill_music_track_box(settings_music_menu_box, "menu")
	_fill_music_track_box(settings_music_battle_box, "battle")


func _fill_music_track_box(box: HFlowContainer, context: String) -> void:
	if box == null:
		return
	for ch in box.get_children():
		box.remove_child(ch)
		ch.queue_free()
	var md := _music_node()
	if md == null:
		return
	var cur := String(md.track_for(context))
	var def_name := "menu" if context == "menu" else "battle"
	var def_text := "默认（%s）" % md.track_label(def_name)
	var auto_b := _btn(def_text, Callable(self, "_set_music_track").bind(context, ""), 0, 40)
	_style_btn(auto_b, cur == "")
	box.add_child(auto_b)
	for t in md.builtin_tracks():
		var nm := String((t as Dictionary).get("name", ""))
		var b := _btn(md.track_label(nm),
			Callable(self, "_set_music_track").bind(context, nm), 0, 40)
		_style_btn(b, cur == nm)
		box.add_child(b)


## 切换某个场景的内置曲目："" = 该场景默认（大厅 menu / 战斗 battle）。
func _set_music_track(context: String, name: String) -> void:
	var md := _music_node()
	if md != null:
		md.set_track(context, name)
	_refresh_settings_ui()
	var scene := "大厅" if context == "menu" else "战斗"
	var nm := "默认"
	if name != "" and md != null:
		nm = md.track_label(name)
	_hint("%s音乐：%s" % [scene, nm])


## 设置页试听该场景当前选中的内置曲；关闭设置页会恢复大厅曲。
func _preview_music(context: String) -> void:
	var md := _music_node()
	if md == null:
		return
	md.preview_track(context)
	var name := String(md.track_for(context))
	var scene := "大厅" if context == "menu" else "战斗"
	_hint("试听%s曲：%s" % [scene, "默认" if name == "" else md.track_label(name)])
	var label := name
	if md != null:
		label = md.track_label(name)
	_hint("内置曲目：%s" % label)


## 窗口模式即时生效；全屏/窗口来回切换时保留窗口化尺寸。
func _set_window_mode(m: String) -> void:
	if m != "windowed" and m != "fullscreen":
		return
	AppState.window_mode = m
	AppState.save_settings()
	DisplayFit.apply_window(m, AppState.window_size)
	_refresh_settings_ui()
	_hint("窗口模式已设为「%s」" % ("全屏" if m == "fullscreen" else "窗口化"))


func _cycle_resolution(dir: int) -> void:
	var list := DisplayFit.presets_for_screen()
	var idx := list.find(AppState.window_size)
	if idx < 0:
		idx = 0
	idx = wrapi(idx + dir, 0, list.size())
	AppState.window_size = list[idx] as Vector2i
	AppState.save_settings()
	DisplayFit.apply_window(AppState.window_mode, AppState.window_size)
	_refresh_settings_ui()
	_hint("窗口分辨率：%s" % DisplayFit.resolution_label(AppState.window_size))


## 背景主题循环切换：即时重绘两页背景与描线，并写入 settings.cfg。
## 没导入自定义背景时跳过「自定义」档，避免切到一张空图。
func _cycle_bg_theme(dir: int) -> void:
	var ids: Array = []
	for t in AppState.BG_THEMES:
		var id := String((t as Dictionary).get("id", ""))
		if id == "custom" and AppState.custom_bg_path.is_empty():
			continue
		ids.append(id)
	var idx := ids.find(AppState.bg_theme)
	if idx == -1:
		idx = ids.size() - 1 if dir < 0 else 0
	else:
		idx = wrapi(idx + dir, 0, ids.size())
	AppState.bg_theme = String(ids[idx])
	AppState.save_settings()
	AppState._theme_bg_cache.clear()  # 释放旧主题纹理（切回时按需重载）
	queue_redraw()
	_refresh_settings_ui()
	_hint("背景主题：" + String(AppState.theme_cfg().get("label", "")))


func _reset_settings() -> void:
	AppState.window_mode = "windowed"
	AppState.window_size = Vector2i.ZERO
	AppState.play_mode = "click"
	AppState.might_display = "always"
	AppState.manual_power_pay = true
	AppState.manual_mana_pay = true
	AppState.clear_custom_image("bg")
	AppState.clear_custom_image("cine")
	AppState.bg_theme = "ink"
	AppState.music_enabled = true
	AppState.music_volume = 0.35
	AppState.music_mode = "builtin"
	AppState.music_custom_path = ""
	AppState.music_track_menu = ""
	AppState.music_track_battle = ""
	AppState.save_settings()
	AppState._theme_bg_cache.clear()
	var md := _music_node()
	if md != null:
		md.apply_settings()
		md.play_menu()
	queue_redraw()
	DisplayFit.apply_window(AppState.window_mode, AppState.window_size)
	_refresh_mode_buttons()
	_refresh_settings_ui()
	_hint("显示与操作偏好已恢复默认")


# ---------- 战报回放（首页） ----------
## 选一份「导出战报」生成的 riftbound-replay JSON，按播放方式进 Battle.tscn 只读回放。
## 双方所有动作都来自记录（不跑 AI）；步进 = 每点一次走一步，自动 = 每隔片刻走一步可暂停。

func _build_replay_drawer() -> void:
	replay_drawer = Control.new()
	replay_drawer.set_anchors_preset(Control.PRESET_FULL_RECT)
	replay_drawer.visible = false
	replay_drawer.z_index = 80
	add_child(replay_drawer)
	_scrim(replay_drawer, Callable(self, "_toggle_replay_drawer"))
	var panel := _panel((DESIGN_W - 860.0) * 0.5, 150.0, 860.0, 780.0, C_GOLD, replay_drawer, 18, true)
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 22)
	m.add_theme_constant_override("margin_right", 22)
	m.add_theme_constant_override("margin_top", 20)
	m.add_theme_constant_override("margin_bottom", 20)
	panel.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	m.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	head.add_child(_label("战报回放", 34, C_GOLD))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	var close := _btn("", Callable(self, "_toggle_replay_drawer"), 56, 56, false, "close")
	close.add_theme_font_size_override("font_size", 28)
	head.add_child(close)
	var sub := _label("回放「导出战报」生成的 JSON 或 RiftAtlas 官方回放的 JSON（可直接放进 user://reports，或点「导入 JSON」选文件）：双方每一步都按记录还原（不跑 AI，结算窗由你逐个确认）。「分享战报」可导出并分段复制；「同牌序开局」对本地战报复现牌序，对官方回放按官方开局帧复现同一手牌与牌库顺序。选中战报可直接点「复盘分析」查看仿符文知知报告。", 12, C_MUTED)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(sub)
	# 播放方式：步进（每点一次走一步） / 自动（每隔片刻自动下一步，可暂停）
	v.add_child(_label("播放方式", 13, C_MUTED))
	var mrow := HBoxContainer.new()
	mrow.add_theme_constant_override("separation", 8)
	v.add_child(mrow)
	replay_manual_btn = _btn("点击步进", Callable(self, "_set_replay_pick_mode").bind(true), 0, 40)
	replay_manual_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mrow.add_child(replay_manual_btn)
	replay_auto_btn = _btn("自动播放", Callable(self, "_set_replay_pick_mode").bind(false), 0, 40)
	replay_auto_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mrow.add_child(replay_auto_btn)
	replay_mode_hint = _label("", 12, C_MUTED)
	replay_mode_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	replay_mode_hint.custom_minimum_size = Vector2(0, 34)
	v.add_child(replay_mode_hint)
	# 战报列表：user://reports 下所有 riftbound-replay JSON，新的在前
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_slim_scrollbar(scroll)
	v.add_child(scroll)
	replay_list_box = VBoxContainer.new()
	replay_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	replay_list_box.add_theme_constant_override("separation", 10)
	scroll.add_child(replay_list_box)
	# 底部：刷新 + 开始回放
	var frow := HBoxContainer.new()
	frow.add_theme_constant_override("separation", 10)
	v.add_child(frow)
	frow.add_child(_btn("导入 JSON", Callable(self, "_open_replay_import_dialog"), 116, 50))
	frow.add_child(_btn("刷新", Callable(self, "_refresh_replay_list"), 84, 50))
	frow.add_child(_btn("分享战报", Callable(self, "_share_replay"), 116, 50))
	frow.add_child(_btn("同牌序开局", Callable(self, "_launch_replay_seed"), 128, 50))
	replay_insights_btn = _btn("复盘分析", Callable(self, "_open_replay_insights_from_list"), 124, 50, true)
	frow.add_child(replay_insights_btn)
	frow.add_child(_btn("开始回放", Callable(self, "_launch_replay"), 0, 50, true))


# ---------- 种子导入（按战报种子码重开同一局） ----------
func _build_seed_drawer() -> void:
	seed_drawer = Control.new()
	seed_drawer.set_anchors_preset(Control.PRESET_FULL_RECT)
	seed_drawer.visible = false
	seed_drawer.z_index = 82
	add_child(seed_drawer)
	_scrim(seed_drawer, Callable(self, "_toggle_seed_drawer"))
	var panel := _panel((DESIGN_W - 820.0) * 0.5, 150.0, 820.0, 640.0, C_GOLD, seed_drawer, 22, true)
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 24)
	m.add_theme_constant_override("margin_right", 24)
	m.add_theme_constant_override("margin_top", 20)
	m.add_theme_constant_override("margin_bottom", 20)
	panel.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	m.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	head.add_child(_label("种子导入", 34, C_GOLD))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	var close := _btn("", Callable(self, "_toggle_seed_drawer"), 56, 56, false, "close")
	close.add_theme_font_size_override("font_size", 28)
	head.add_child(close)
	var sub := _label("粘贴战报「种子复现」一节的 SEED1-… 种子码，或直接粘贴 RiftAtlas 官方回放 JSON / 本机复盘 JSON：只复现卡组、战场、先后手和牌序；换备/调度仍由你选择。只填纯数字则只固定种子，卡组/战场用当前大厅选择。", 13, C_MUTED)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(sub)
	seed_input = TextEdit.new()
	seed_input.custom_minimum_size = Vector2(0, 300)
	seed_input.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	seed_input.placeholder_text = "SEED1-..."
	seed_input.add_theme_font_size_override("font_size", DisplayFit.ui_font(13))
	v.add_child(seed_input)
	seed_hint_label = _label("", 13, C_MUTED)
	seed_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	seed_hint_label.custom_minimum_size = Vector2(0, 42)
	v.add_child(seed_hint_label)
	var frow := HBoxContainer.new()
	frow.add_theme_constant_override("separation", 10)
	v.add_child(frow)
	frow.add_child(_btn("取消", Callable(self, "_toggle_seed_drawer"), 120, 50))
	var go := _btn("开始对局", Callable(self, "_launch_seed_import"), 0, 50, true)
	go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frow.add_child(go)


func _toggle_seed_drawer() -> void:
	if seed_drawer == null:
		return
	seed_drawer.visible = not seed_drawer.visible
	if seed_drawer.visible:
		if deck_drawer != null:
			deck_drawer.visible = false
		if settings_drawer != null:
			settings_drawer.visible = false
		if replay_drawer != null:
			replay_drawer.visible = false
		_seed_set_hint("")
		if seed_input != null:
			seed_input.grab_focus()


func _seed_set_hint(t: String) -> void:
	if seed_hint_label != null:
		seed_hint_label.text = t


func _launch_seed_import() -> void:
	var raw := ""
	if seed_input != null:
		raw = seed_input.text.strip_edges()
	if raw == "":
		_seed_set_hint("先粘贴种子码或战报 JSON。")
		return
	var d := _resolve_seed_input(raw)
	if d.is_empty():
		return
	AppState.pending_seed = d
	AppState.pregame_pending = false
	if seed_drawer != null:
		seed_drawer.visible = false
	get_tree().change_scene_to_file("res://scenes/Battle.tscn")


## 解析「种子导入」输入框文本 → 种子载荷：SEED1 种子码 / 纯数字 / RiftAtlas 官方回放 JSON /
## 本机复盘 JSON 都接受；失败返回 {} 并在面板上给出原因。
func _resolve_seed_input(raw_in: String) -> Dictionary:
	var raw := raw_in.strip_edges()
	var d := SeedCode.decode(raw)
	if not d.is_empty():
		return d
	if raw.begins_with("{"):
		# 直接粘贴战报 JSON：RiftAtlas 官方回放（riftatlas-replay）或本机复盘
		# （riftbound-replay）都能转成同牌序/同配置的种子载荷。
		var parsed_json: Variant = JSON.parse_string(raw)
		if typeof(parsed_json) == TYPE_DICTIONARY:
			var jd: Dictionary = parsed_json
			if RiftatlasReplay.is_official(jd):
				var conv := RiftatlasReplay.to_replay(jd)
				if not conv.is_empty():
					d = SeedCode.from_replay(conv, bundle)
			elif String(jd.get("format", "")) == "riftbound-replay":
				d = SeedCode.from_replay(jd, bundle)
		if d.is_empty():
			_seed_set_hint("这份战报 JSON 无法还原开局（缺开局帧 / 卡池信息，或不是受支持格式）。")
		return d
	if raw.is_valid_int():
		# 纯数字：只固定洗牌；卡组/战场沿用当前大厅。
		var selector := {
			"pool_id": AppState.pool_id, "format": AppState.format,
			"use_custom": AppState.use_custom, "legend_id": AppState.legend_id,
			"hero_id": AppState.hero_id, "pool": "",
		}
		var setup := AppState.battle_setup()
		setup["defer_deal"] = true
		_seed_set_hint("纯数字：只固定种子，卡组/战场用当前大厅选择。")
		return {"seed": int(raw), "bundle": selector, "setup": setup,
			"meta": {"deck_name": AppState.deck_name}}
	_seed_set_hint("无法识别：请粘贴 SEED1-… 种子码、RiftAtlas 官方回放 JSON 或本机复盘 JSON。")
	return {}


func _toggle_replay_drawer() -> void:
	if replay_drawer == null:
		return
	replay_drawer.visible = not replay_drawer.visible
	if replay_drawer.visible:
		if deck_drawer != null:
			deck_drawer.visible = false
		if settings_drawer != null:
			settings_drawer.visible = false
		_refresh_replay_list()


func _set_replay_pick_mode(manual: bool) -> void:
	replay_pick_manual = manual
	_refresh_replay_pick_mode()


func _refresh_replay_pick_mode() -> void:
	if replay_manual_btn == null:
		return
	_style_btn(replay_manual_btn, replay_pick_manual)
	_style_btn(replay_auto_btn, not replay_pick_manual)
	if replay_pick_manual:
		replay_mode_hint.text = "步进：进入回放后点「▶ 下一步」每走一步；击杀 / 回响等结算窗也由你逐个点确认。"
	else:
		replay_mode_hint.text = "自动：进入回放后每隔 0.9 秒走一步（0.5x / 1x / 2x 可调速），点「⏸ 暂停」随时停住。"


## 扫描 user://reports：解析 meta 做列表展示；同会话内按 mtime 缓存，避免反复解析大文件。
func _scan_reports() -> Array:
	var out: Array = []
	var dir := DirAccess.open("user://reports")
	if dir == null:
		return out
	var names: Array = Array(dir.get_files())
	names.sort()
	names.reverse()   # 文件名含时间戳：倒序即新的在前
	for f in names:
		if not String(f).ends_with(".json"):
			continue
		var p := "user://reports/" + String(f)
		var mtime := FileAccess.get_modified_time(p)
		if _report_cache.has(p) and int(_report_cache[p]["mtime"]) == mtime:
			out.append(_report_cache[p]["rec"])
			continue
		var txt := FileAccess.get_file_as_string(p)
		var parsed: Variant = JSON.parse_string(txt)
		if typeof(parsed) != TYPE_DICTIONARY:
			continue
		var pdata: Dictionary = parsed
		if RiftatlasReplay.is_official(pdata):
			pdata = RiftatlasReplay.to_replay(pdata)
			if pdata.is_empty():
				continue
		elif String(pdata.get("format", "")) != "riftbound-replay":
			continue
		var rec := {"path": p, "name": String(f), "data": pdata, "meta": (pdata as Dictionary).get("meta", {})}
		_report_cache[p] = {"mtime": mtime, "rec": rec}
		out.append(rec)
	return out


func _refresh_replay_list() -> void:
	if replay_list_box == null:
		return
	_refresh_replay_pick_mode()
	for ch in replay_list_box.get_children():
		replay_list_box.remove_child(ch)
		ch.queue_free()
	report_recs = _scan_reports()
	if report_recs.is_empty():
		var tip := _label("还没有战报。对局中打开菜单 →「导出战报」，或点「导入 JSON」选一份 RiftAtlas 官方回放 / 本机导出的 JSON（也可直接把 JSON 放进 user://reports 后点刷新）。", 15, C_DIM)
		tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tip.custom_minimum_size = Vector2(0, 60)
		replay_list_box.add_child(tip)
		_wheelify_scrolls()
		return
	if selected_report_path == "" or _find_report(selected_report_path) == null:
		selected_report_path = String((report_recs[0] as Dictionary)["path"])
	for i in range(report_recs.size()):
		var rec: Dictionary = report_recs[i]
		var meta: Dictionary = rec["meta"]
		var path := String(rec["path"])
		var dt := String(rec["name"]).trim_prefix("battle_").trim_suffix(".json").replace("_", "")
		var when := "%s-%s-%s %s:%s" % [dt.substr(0, 4), dt.substr(4, 2), dt.substr(6, 2),
			dt.substr(8, 2), dt.substr(10, 2)]
		if String(meta.get("when", "")) != "":
			when = String(meta["when"])
		var dn := String(meta.get("deck_name", ""))
		if dn == "":
			dn = "卡池预构筑"
		var score: Array = meta.get("score", [0, 0])
		var win := int(meta.get("winner", -1))
		var mode_ai: bool = String(meta.get("mode", "AI")) == "AI"
		var win_s := "未结束"
		if String(meta.get("win_label", "")) != "":
			win_s = String(meta["win_label"])
		elif win == 0:
			win_s = "你胜"
		elif win == 1:
			win_s = "AI 胜" if mode_ai else "对手胜"
		var n_frames := ((rec["data"] as Dictionary).get("snapshots", []) as Array).size()
		var mark := "✓ " if path == selected_report_path else "    "
		var b := _btn("%s%s · %s\n比分 %d:%d · %d 回合 · %s · %d 帧" % [
			mark, when, dn,
			int(score[0]) if score.size() > 0 else 0,
			int(score[1]) if score.size() > 1 else 0,
			int(meta.get("turns", 0)), win_s, n_frames],
			Callable(self, "_on_replay_row").bind(i), 0, 64)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_font_size_override("font_size", DisplayFit.ui_font(14))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_style_btn(b, path == selected_report_path)
		replay_list_box.add_child(b)
	# 战报行是按钮，默认 STOP 会截断滚轮/触摸，重建后补一遍 PASS。
	_wheelify_scrolls()


## 在回放选择页直接生成并打开「复盘分析」浮层（无需先进入回放）。
func _open_replay_insights_from_list() -> void:
	if replay_insights_panel != null and is_instance_valid(replay_insights_panel):
		return
	var rec_v: Variant = _find_report(selected_report_path)
	if rec_v == null:
		_hint("先选一份战报。")
		return
	var rec: Dictionary = rec_v as Dictionary
	var data: Dictionary = rec.get("data", {}) as Dictionary
	if data.is_empty():
		_hint("这份战报内容为空，无法生成复盘分析")
		return
	var key := String(rec.get("path", ""))
	var ins: Dictionary = _replay_insights_cache.get(key, {}) as Dictionary
	if ins.is_empty():
		ins = ReplayInsights.analyze(data)
		if ins.is_empty():
			_hint("这份战报缺少可分析的快照，无法生成复盘分析")
			return
		_replay_insights_cache[key] = ins
	replay_insights_panel = ReplayInsightsPanel.new()
	replay_insights_panel.name = "ReplayInsightsPanel"
	replay_insights_panel.configure(ins, data, null, 1)
	replay_insights_panel.closed.connect(_on_replay_insights_closed)
	add_child(replay_insights_panel)


func _on_replay_insights_closed() -> void:
	replay_insights_panel = null


func _on_replay_row(i: int) -> void:
	if i < 0 or i >= report_recs.size():
		return
	selected_report_path = String((report_recs[i] as Dictionary)["path"])
	_refresh_replay_list()


func _find_report(path: String) -> Variant:
	for r in report_recs:
		if String((r as Dictionary)["path"]) == path:
			return r
	return null


## 打开文件选择器：从任意目录选一份战报 JSON（RiftAtlas 官方回放 / 本机导出均可）。
func _open_replay_import_dialog() -> void:
	if replay_import_dialog == null:
		replay_import_dialog = FileDialog.new()
		replay_import_dialog.access = FileDialog.ACCESS_FILESYSTEM
		replay_import_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		replay_import_dialog.filters = PackedStringArray(["*.json ; 战报 JSON（RiftAtlas 官方 / 本机导出）"])
		replay_import_dialog.title = "导入战报 JSON"
		replay_import_dialog.size = Vector2i(920, 620)
		replay_import_dialog.file_selected.connect(_on_replay_import_file)
		add_child(replay_import_dialog)
	var dir := ProjectSettings.globalize_path("user://reports")
	DirAccess.make_dir_recursive_absolute(dir)
	replay_import_dialog.current_dir = dir
	replay_import_dialog.popup_centered_ratio(0.72)


## 导入一份战报 JSON：校验格式（官方自动转换验证）→ 若不在 user://reports 就复制进去 →
## 刷新列表并选中。之后「开始回放 / 分享战报 / 同牌序开局」都直接可用。
func _on_replay_import_file(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		_hint("无法读取文件：%s" % path)
		return
	var txt := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		_hint("不是有效的战报 JSON（需要 riftatlas-replay 或 riftbound-replay）")
		return
	var pdata: Dictionary = parsed
	var is_off := RiftatlasReplay.is_official(pdata)
	if is_off:
		if RiftatlasReplay.to_replay(pdata).is_empty():
			_hint("RiftAtlas 官方回放解析失败：没有可用的对局帧")
			return
	elif String(pdata.get("format", "")) != "riftbound-replay":
		_hint("不是有效的战报 JSON（需要 riftatlas-replay 或 riftbound-replay）")
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://reports"))
	var target := ""
	var base := path.get_file()
	if base == "":
		base = "replay.json"
	if not base.ends_with(".json"):
		base += ".json"
	if FileAccess.file_exists("user://reports/" + base) \
			and FileAccess.get_file_as_string("user://reports/" + base) == txt:
		target = "user://reports/" + base
	if target == "":
		var stem := base.get_basename()
		var seq := 0
		while true:
			var cand := "%s%s.json" % [stem, ("" if seq == 0 else "_%d" % seq)]
			if not FileAccess.file_exists("user://reports/" + cand):
				target = "user://reports/" + cand
				break
			seq += 1
		var wf := FileAccess.open(target, FileAccess.WRITE)
		if wf == null:
			_hint("导入失败：无法写入 user://reports")
			return
		wf.store_string(txt)
		wf.close()
	_report_cache.erase(target)
	selected_report_path = target
	_refresh_replay_list()
	_hint("已导入%s战报：%s" % [" RiftAtlas 官方" if is_off else "", target.get_file()])


## 载入选中的战报 → Battle.tscn；AppState.pending_replay 非空时对战页直接进回放。
func _launch_replay() -> void:
	var rec: Variant = _find_report(selected_report_path)
	if rec == null:
		_hint("先选一份战报。")
		return
	var data: Dictionary = (rec as Dictionary)["data"]
	AppState.pending_replay = data
	AppState.replay_manual = replay_pick_manual
	replay_drawer.visible = false
	get_tree().change_scene_to_file("res://scenes/Battle.tscn")


## 选中战报 → 按同牌序开新局（只复现牌序；换备/调度仍由玩家选择）。
## 老战报没有 seed_code 时用 decks 重建；RiftAtlas 官方回放用转换时提取的
## opening（洗牌后/调度前牌序）复现官方起手与后续牌库顺序。
func _launch_replay_seed() -> void:
	var rec: Variant = _find_report(selected_report_path)
	if rec == null:
		_hint("先选一份战报。")
		return
	var data: Dictionary = (rec as Dictionary)["data"] as Dictionary
	var source := String((data.get("meta", {}) as Dictionary).get("source", ""))
	var payload := _replay_seed_payload(data)
	if payload.is_empty():
		_hint("这份战报缺少种子/卡池信息，无法同牌序开局。")
		return
	AppState.pending_seed = payload
	AppState.pregame_pending = false
	replay_drawer.visible = false
	if source == "riftatlas-replay":
		if (payload.get("setup", {}) as Dictionary).has("opening"):
			_hint("官方回放：按开局帧复现同一手牌与牌库顺序（进入调度）")
		else:
			_hint("官方回放缺少开局帧：按同卡组/战场重开（牌序重新洗牌）")
	get_tree().change_scene_to_file("res://scenes/Battle.tscn")


## 战报 → 同牌序开局的种子载荷：本地战报用 seed_code / decks 重建，
## 官方 RiftAtlas 转换件用 opening（官方开局帧牌序）；官方回放同样支持。
func _replay_seed_payload(data: Dictionary) -> Dictionary:
	return SeedCode.from_replay(data, bundle)


## 首页直接分享：进入回放页后自动弹导出（手机端分段复制），省去再找菜单。
func _share_replay() -> void:
	var rec: Variant = _find_report(selected_report_path)
	if rec == null:
		_hint("先选一份战报。")
		return
	AppState.pending_replay = (rec as Dictionary)["data"]
	AppState.replay_manual = replay_pick_manual
	AppState.replay_export_on_boot = true
	replay_drawer.visible = false
	get_tree().change_scene_to_file("res://scenes/Battle.tscn")


## 档位一句话说明（主面板提示与抽屉行共用，避免两处文案漂移）。
func _ai_tier_body(td: Dictionary) -> String:
	match String(td.get("key", "")):
		"easy":
			return "完整启发式（含走位前瞻与卡组策略）"
		"guard":
			return "BC 克隆守卫（只在明显优于启发式时接管）"
		"ppo":
			return "PPO 专家（pre-PIMC 纯 PPO，贪心决策）"
		"league":
			return "PPO + PIMC 联赛（4 世界，约 150ms/步）"
		"claude":
			return "Claude 大模型牌手（异步桥接，主阶段接管）"
		_:
			return "完整启发式 + 卡组策略"


# ---------- 卡组导入 ----------

func _build_import_dialog() -> void:
	import_panel = Control.new()
	import_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	import_panel.visible = false
	import_panel.z_index = 94  # 必须压过选择卡组抽屉（80），否则从抽屉里点「导入卡组」会被抽屉挡住
	add_child(import_panel)
	var bg := ColorRect.new()
	bg.color = Color(0.045, 0.085, 0.16, 0.88)
	import_panel.add_child(bg)
	_register_full_bg(bg)

	var panel := _panel((DESIGN_W - 880.0) * 0.5, 100, 880, 870, C_GOLD, import_panel, 18, true)
	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 10)
	panel.add_child(pv)
	var head := HBoxContainer.new()
	pv.add_child(head)
	head.add_child(_label("导入卡组", 24, C_GOLD))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	head.add_child(_btn("关闭", Callable(self, "_close_import"), 90, 34))
	var hint := _label("粘贴构筑站导出的文本。支持 Legend / Champion / MainDeck / Rune Pool；Battlefields 与 Sideboard 会被忽略。英文或中文卡名均可。", 12, C_MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pv.add_child(hint)
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 10)
	pv.add_child(name_row)
	name_row.add_child(_label("卡组名称", 12, C_MUTED))
	import_name = LineEdit.new()
	import_name.custom_minimum_size = Vector2(320, 34)
	import_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	import_name.add_theme_font_size_override("font_size", DisplayFit.ui_font(13))
	import_name.placeholder_text = "留空则自动命名为「导入 · 传奇名」"
	name_row.add_child(import_name)
	import_text = TextEdit.new()
	import_text.custom_minimum_size = Vector2(820, 590)
	import_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	import_text.add_theme_font_size_override("font_size", DisplayFit.ui_font(13))
	import_text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	import_text.placeholder_text = "Legend:\n1 Vex, Gloomist\n\nChampion:\n1 Vex, Apathetic\n\nMainDeck:\n3 Evelynn, Entrancing\n...\n\nRune Pool:\n6 Calm Rune\n6 Chaos Rune"
	pv.add_child(import_text)
	import_status = _label("", 12, C_MUTED)
	import_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	import_status.custom_minimum_size = Vector2(820, 60)
	pv.add_child(import_status)
	var btns := HBoxContainer.new()
	btns.alignment = BoxContainer.ALIGNMENT_END
	btns.add_theme_constant_override("separation", 10)
	pv.add_child(btns)
	btns.add_child(_btn("取消", Callable(self, "_close_import"), 110, 40))
	btns.add_child(_btn("解析并导入", Callable(self, "_do_import"), 180, 40, true))


func _open_import() -> void:
	import_text.text = ""
	import_name.text = ""
	import_status.text = ""
	import_status.add_theme_color_override("font_color", C_MUTED)
	import_panel.visible = true
	import_text.grab_focus()


func _close_import() -> void:
	import_panel.visible = false


func _deck_name_taken(nm: String) -> bool:
	for rec in deck_records:
		if String((rec as Dictionary).get("name", "")) == nm:
			return true
	return false


func _unique_deck_name(base: String) -> String:
	var nm := base
	var n := 2
	while _deck_name_taken(nm):
		nm = "%s %d" % [base, n]
		n += 1
	return nm


func _do_import() -> void:
	var txt := import_text.text.strip_edges()
	if txt == "":
		import_status.text = "请先粘贴卡组文本。"
		import_status.add_theme_color_override("font_color", C_BAD)
		return
	var res: Dictionary = DeckStore.import_deck(bundle, txt, format)
	var auto_wild := false
	if not bool(res.get("ok", false)) and format == "normal":
		var errs0: Array = res.get("errors", [])
		var has_ban := false
		for e in errs0:
			if String(e).begins_with("正常模式禁卡"):
				has_ban = true
				break
		if has_ban:
			format = "wild"
			AppState.format = format
			_refresh_format_labels()
			res = DeckStore.import_deck(bundle, txt, format)
			auto_wild = true
	if not bool(res.get("ok", false)):
		var errs: Array = res.get("errors", [])
		import_status.text = "导入失败：\n· " + "\n· ".join(errs)
		import_status.add_theme_color_override("font_color", C_BAD)
		return
	var rec: Dictionary = res.get("record", {})
	var base := import_name.text.strip_edges()
	if base == "":
		base = String(rec.get("name", "导入卡组"))
	var nm := _unique_deck_name(base)
	rec["name"] = nm
	DeckStore.upsert(DeckStore.ALL_POOL, rec)
	deck_records = DeckStore.decks_for_all()
	selected_name = nm
	import_panel.visible = false
	_refresh_menu()
	var stats: Dictionary = res.get("stats", {})
	var warns: Array = res.get("warnings", [])
	var extra := ""
	if auto_wild:
		extra = " · 含正常模式禁卡，已自动使用狂野模式"
	if not warns.is_empty():
		extra = " · " + String(warns[0]) + extra
	_hint("已导入「%s」：主牌 %d / 符文 %d%s" % [
		nm, int(stats.get("main", 0)), int(stats.get("runes", 0)), extra])


func _refresh_format_labels() -> void:
	if pool_label == null:
		return
	if format == "normal":
		pool_label.text = "正常模式"
		# 太长会在 300px 栏里折成 3 行 → 左栏面板被撑高盖住下方「背景主题」提示。
		pool_sub_label.text = "标准禁卡生效 · 禁卡灰显转狂野"
	else:
		pool_label.text = "狂野模式"
		pool_sub_label.text = "全部卡牌可用\n全卡池 %d 个传奇" % DeckStore.legends(bundle).size()
	if match_format_label != null:
		match_format_label.text = "1v1 · " + ("正常模式" if format == "normal" else "狂野模式")


func _refresh_menu() -> void:
	_opp_rebuild_candidates()
	_opp_refresh_label()
	_refresh_opp_ready()
	_refresh_format_labels()
	_refresh_mode_buttons()
	_refresh_deck_list()
	_refresh_deck_detail()
	_refresh_start_state()


## 右侧卡组详情：参考 RiftAtlas 的「传奇大图 + 分组卡表 + 快速匹配」。
## 传奇卡的外框：金色四角括号直接按「实际卡图矩形」绘制（2026-11-14 修正错位）。
## 旧实现用 SVG 拼贴固定在 (0,0)-(w,h)，而卡图是 letterbox 居中的 → 边框悬空。
## 现在：先算出卡图的真实落点（KEEP_ASPECT_CENTERED 同款数学），括号贴着卡图画。
func _legend_frame(cid: String, w: float, h: float) -> Control:
	var root := Control.new()
	root.custom_minimum_size = Vector2(w, h)
	root.size = Vector2(w, h)
	var tex := _tex_hi(cid)
	var img := TextureRect.new()
	img.texture = tex
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	img.position = Vector2(10, 10)
	img.size = Vector2(w - 20, h - 20)
	# 卡面全息辉光着色器：边缘流光 + 轻暗角 + 扫描线，提升金属质感
	var glow := ShaderMaterial.new()
	glow.shader = preload("res://assets/ui/shaders/card_glow.gdshader")
	img.material = glow
	root.add_child(img)
	# letterbox：算出卡图在框内实际占据的矩形（与 STRETCH_KEEP_ASPECT_CENTERED 一致）
	# 卡图彻底取不到时按卡面标准比例 744×1040 兜底，宁可空框也不能崩界面。
	var tw := float(tex.get_width()) if tex != null else 744.0
	var th := float(tex.get_height()) if tex != null else 1040.0
	var bw := w - 20.0
	var bh := h - 20.0
	var sc := minf(bw / maxf(1.0, tw), bh / maxf(1.0, th))
	var aw := tw * sc
	var ah := th * sc
	var ax := 10.0 + (bw - aw) * 0.5
	var ay := 10.0 + (bh - ah) * 0.5
	root.draw.connect(func() -> void:
		var gold := Color(0.90, 0.73, 0.32, 0.92)
		var gold_dim := Color(0.90, 0.73, 0.32, 0.30)
		var o := 4.0      # 括号相对卡图的外扩
		var L := 30.0     # 角臂长
		var x0 := ax - o
		var y0 := ay - o
		var x1 := ax + aw + o
		var y1 := ay + ah + o
		# 完整细线描一圈（弱），四角压上粗臂（强）
		root.draw_rect(Rect2(x0, y0, x1 - x0, y1 - y0), gold_dim, false, 1.0)
		for cseg in [
			[Vector2(x0, y0 + L), Vector2(x0, y0), Vector2(x0 + L, y0)],
			[Vector2(x1 - L, y0), Vector2(x1, y0), Vector2(x1, y0 + L)],
			[Vector2(x0, y1 - L), Vector2(x0, y1), Vector2(x0 + L, y1)],
			[Vector2(x1 - L, y1), Vector2(x1, y1), Vector2(x1, y1 - L)],
		]:
			var pts := PackedVector2Array([cseg[0], cseg[1], cseg[2]])
			root.draw_polyline(pts, gold, 3.0, true)
	)
	return root


## 头部右摘要：卡组名 + 三张计数小卡 + 战场清单。
## 目的有二：填掉头部右半边的大片空白；让玩家在点「开始对战」前能一眼确认这套牌是什么。
func _deck_summary_panel(rec: Dictionary, deck: Array, runes: Array,
		lid: String) -> Control:
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(280, 0)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.add_theme_stylebox_override("panel", _sb(Color(0.07, 0.12, 0.20, 0.72), C_EDGE, 1, 14))
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 18)
	m.add_theme_constant_override("margin_right", 18)
	m.add_theme_constant_override("margin_top", 16)
	m.add_theme_constant_override("margin_bottom", 16)
	p.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	m.add_child(v)

	v.add_child(_label("当前卡组", 12, C_DIM))
	var nm := _label(String(rec.get("name", "未命名卡组")), 21, C_GOLD)
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nm.tooltip_text = String(rec.get("name", ""))
	v.add_child(nm)

	var counts := HBoxContainer.new()
	counts.add_theme_constant_override("separation", 8)
	v.add_child(counts)
	var sb_n: int = (rec.get("sideboard", []) as Array).size()
	for pair in [
		["%d" % deck.size(), "主牌", "/%d" % DeckStore.deck_size(bundle), C_TEXT],
		["%d" % runes.size(), "符文", "/12", C_TEXT],
		["%d" % sb_n, "备牌", "/10", C_TEXT],
	]:
		counts.add_child(_mini_count(String(pair[0]), String(pair[1]),
			String(pair[2]), pair[3]))

	var bfs: Array = rec.get("battlefields", [])
	if bfs.size() != 3:
		bfs = DeckStore.default_battlefields(bundle, 3, format)
	var bl := _label("战场", 12, C_DIM)
	v.add_child(bl)
	for bid in bfs:
		var bn := String((DeckStore.battlefield_by_id(bundle, String(bid)) as Dictionary)
			.get("name", bid))
		if bn != "":
			var rl := _label("· " + bn, 14, C_MUTED)
			rl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			v.add_child(rl)
	return p


## 摘要里的小计数块：大数字 + 标签 + 上限
func _mini_count(val: String, label: String, cap: String, col: Color) -> Control:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 0)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var v1 := _label(val, 22, col)
	row.add_child(v1)
	var v2 := _label(cap, 12, C_DIM)
	v2.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	row.add_child(v2)
	box.add_child(row)
	var lb := _label(label, 11, C_DIM)
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(lb)
	return box


func _refresh_deck_detail() -> void:
	if deck_detail_box == null:
		return
	for ch in deck_detail_box.get_children():
		deck_detail_box.remove_child(ch)
		ch.queue_free()
	var rec := _current_record()
	if rec.is_empty():
		var tip := _label("还没有卡组 —— 点下方「＋ 新建卡组」构筑一套，或「⇩ 导入卡组」粘贴卡表导入。", 21, C_MUTED)
		tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tip.custom_minimum_size = Vector2(0, 120)
		deck_detail_box.add_child(tip)
		return
	var lid := _record_legend_id(rec)
	var lg := DeckStore.legend_by_id(bundle, lid)
	var deck: Array = rec.get("deck", [])
	var runes: Array = rec.get("runes", [])
	var allow_hero := bool(rec.get("allow_hero", false))
	var rec_hero_id := String(rec.get("hero", ""))
	# 旧存档里若存了不符合同名约束的英雄，详情按「回落默认同名英雄」展示，不误报红字。
	if not DeckStore.hero_is_legal(bundle, rec_hero_id, lid):
		rec_hero_id = ""
	var errs := DeckStore.validate_for(bundle, deck, runes, lid, allow_hero, format, rec_hero_id)
	var hard: Array = []
	for e in errs:
		if not String(e).begins_with("正常模式禁卡"):
			hard.append(e)

	# ---- 顶部：传奇大图 + 标题 + 规则状态 + 列表 / 统计 + 卡组摘要 ----
	# 三块同高（356）：左卡图 / 中信息 / 右摘要。中间列与下方「主牌」列同起点（见 body 的 28 间距）。
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 28)
	head.custom_minimum_size = Vector2(0, 356)
	deck_detail_box.add_child(head)
	head.add_child(_legend_frame(lid, 236, 330))
	var hv := VBoxContainer.new()
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hv.add_theme_constant_override("separation", 12)
	head.add_child(hv)
	var title := String(lg.get("name", "?"))
	var lsub := String(lg.get("subtitle", ""))
	if lsub != "" and title.find(lsub) < 0:
		title += "，" + lsub
	hv.add_child(_label(title, 46, C_TEXT))
	var sub := []
	for d in (lg.get("domains", []) as Array):
		sub.append(_domain_label(String(d)))
	hv.add_child(_label("传奇身份  " + " + ".join(sub) if not sub.is_empty()
		else "传奇身份  —", 20, C_MUTED))
	var ban_warn2 := format == "normal" and DeckStore.deck_has_banned(bundle, deck, "normal")
	var status := "✓ 符合标准规则"
	var st_col := C_OK
	if not hard.is_empty():
		status = "⚠ " + String(hard[0])
		st_col = C_BAD
	elif ban_warn2:
		status = "⚠ 含正常模式禁卡 · 仅狂野模式可用"
		st_col = C_GOLD
	var st := _label(status, 19, st_col)
	hv.add_child(st)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 10)
	hv.add_child(tabs)
	tabs.add_child(_tab("列表", detail_tab == "list",
		Callable(self, "_set_detail_tab").bind("list")))
	tabs.add_child(_tab("统计", detail_tab == "stats",
		Callable(self, "_set_detail_tab").bind("stats")))

	# 右摘要：把头部右半边的空白填成有效信息（卡组名 / 数量 / 战场）
	head.add_child(_deck_summary_panel(rec, deck, runes, lid))

	# ---- 中部：传奇 / 英雄 / 主牌 / 备牌 / 战场 / 符文 + 快速匹配 ----
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 28)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	deck_detail_box.add_child(body)

	var col1 := VBoxContainer.new()
	col1.custom_minimum_size = Vector2(236, 0)
	col1.add_theme_constant_override("separation", 8)
	body.add_child(col1)
	col1.add_child(_section_title("传奇 1/1"))
	col1.add_child(_detail_card_row(lid, 1, 52, 73,
		Callable(self, "_detail_cycle_legend").bind(lid)))
	col1.add_child(_section_title("英雄 1/1"))
	# 英雄区是独立槽位：即使主牌没有英雄副本，也始终显示该传奇的同名英雄。
	var shown_hero_id := rec_hero_id
	if shown_hero_id == "" or not DeckStore.hero_is_legal(bundle, shown_hero_id, lid):
		shown_hero_id = String(DeckStore.hero_for_deck(bundle, lid, "").get("id", ""))
	if shown_hero_id != "" and not DeckStore.full_card_by_id(bundle, shown_hero_id).is_empty():
		col1.add_child(_detail_card_row(shown_hero_id, 1, 52, 73,
			Callable(self, "_detail_cycle_hero").bind(shown_hero_id, lid)))
	else:
		col1.add_child(_label("未选择英雄", 17, C_DIM))

	var col2 := VBoxContainer.new()
	col2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col2.add_theme_constant_override("separation", 8)
	body.add_child(col2)
	col2.add_child(_section_title("主牌 %d/%d" % [deck.size(), DeckStore.deck_size(bundle)]))
	# 按「印刷族」分组：同一张卡的多个印刷（含编号不同的超编异画）合并成一行，
	# 同名但不同卡 / 不同颜色的卡必须分行，否则缩略图与异画切换都会串卡。
	var counts := {}
	var group_cids := {}
	var group_names := {}
	var order: Array = []
	for cid in deck:
		var gkey := DeckStore.print_group_key(bundle, String(cid))
		if not counts.has(gkey):
			counts[gkey] = 0
			group_cids[gkey] = []
			group_names[gkey] = _display_card_name(String(cid))
			order.append(gkey)
		counts[gkey] = int(counts[gkey]) + 1
		(group_cids[gkey] as Array).append(String(cid))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 300)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col2.add_child(scroll)
	_slim_scrollbar(scroll)
	var grid := HBoxContainer.new()
	# ScrollContainer 只把 EXPAND 的子节点拉到视口宽度；只写 FILL 的话子节点会被压到最小宽度，
	# 于是两列各只有 136px、卡名一律省略号（旧版就是这个坑）。
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("separation", 30)
	scroll.add_child(grid)
	var cols := [VBoxContainer.new(), VBoxContainer.new()]
	for cc in cols:
		cc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cc.add_theme_constant_override("separation", 9)
		grid.add_child(cc)
	for i in range(order.size()):
		var gkey := String(order[i])
		var cids_g: Array = group_cids[gkey]
		var first := String(cids_g[0])
		var has_alt := not DeckStore.alt_variants(bundle, first).is_empty()
		var row := _detail_thumb_row(first, int(counts[gkey]),
			String(group_names[gkey]), has_alt, false)
		(cols[i % 2] as VBoxContainer).add_child(_card_slot(row))

	var col3 := VBoxContainer.new()
	col3.custom_minimum_size = Vector2(244, 0)
	col3.add_theme_constant_override("separation", 8)
	body.add_child(col3)
	var sb_rec: Array = (rec.get("sideboard", []) as Array)
	col3.add_child(_section_title("备牌 %d/10" % sb_rec.size()))
	# 备牌+战场+符文 收进与主牌等高的滚动区，动作条保持贴底可见
	var col3_scroll := ScrollContainer.new()
	col3_scroll.custom_minimum_size = Vector2(0, 300)
	col3_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col3_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col3.add_child(col3_scroll)
	_slim_scrollbar(col3_scroll)
	var col3v := VBoxContainer.new()
	col3v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col3v.add_theme_constant_override("separation", 8)
	col3_scroll.add_child(col3v)
	if sb_rec.is_empty():
		col3v.add_child(_label("未配置（编辑卡组中添加）", 16, C_DIM))
	else:
		var sb_counts := {}
		var sb_cids := {}
		var sb_names := {}
		var sb_order: Array = []
		for sid2 in sb_rec:
			var gkey2 := DeckStore.print_group_key(bundle, String(sid2))
			if not sb_counts.has(gkey2):
				sb_counts[gkey2] = 0
				sb_cids[gkey2] = []
				sb_names[gkey2] = _display_card_name(String(sid2))
				sb_order.append(gkey2)
			sb_counts[gkey2] = int(sb_counts[gkey2]) + 1
			(sb_cids[gkey2] as Array).append(String(sid2))
		for gkey2 in sb_order:
			var cids_s: Array = sb_cids[gkey2]
			var first2 := String(cids_s[0])
			var has_alt2 := not DeckStore.alt_variants(bundle, first2).is_empty()
			# 备牌列下面还跟着战场/符文的纯文字标题，加槽底会把它们挤出可视区；
			# 这一列保持裸排，槽底只给主牌两列（那里全是卡片行）。
			col3v.add_child(_detail_thumb_row(first2, int(sb_counts[gkey2]),
				String(sb_names[gkey2]), has_alt2, true))
	var bfs: Array = rec.get("battlefields", [])
	if bfs.size() != 3:
		bfs = DeckStore.default_battlefields(bundle, 3, format)
	col3v.add_child(_section_title("战场 %d/3" % bfs.size()))
	for bid in bfs:
		var bf_info := DeckStore.battlefield_by_id(bundle, String(bid))
		var bn := String(bf_info.get("name", bid))
		if bn != "":
			col3v.add_child(_label("1x " + bn, 17, C_MUTED))
	col3v.add_child(_section_title("符文 %d/12" % runes.size()))
	var rs := DeckStore.rune_split(runes)
	for d in rs.keys():
		col3v.add_child(_label("%dx %s" % [int(rs[d]), _domain_label(String(d))], 17, C_MUTED))

	# 统计仪表盘与卡表二选一显示（两个都构建，靠 visible 切换，避免重复布局逻辑）
	var dash := _build_stats_dashboard(bundle, deck, lid, runes)
	deck_detail_box.add_child(dash)
	body.visible = (detail_tab == "list")
	dash.visible = (detail_tab == "stats")

	# ---- 底部动作条 ----
	# 四个主按钮平分剩余宽度（删除固定 120），让动作条右边缘和中栏右边界齐平，
	# 不再出现「按钮到 1380 就停住、下面还空 108px」的缺口。
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	deck_detail_box.add_child(actions)
	for _spec in [
		["导入卡组", Callable(self, "_open_import"), "import", false],
		["新建卡组", Callable(self, "_new_deck"), "plus", true],
		["编辑卡组", Callable(self, "_edit_deck").bind(selected_name, false), "edit", false],
		["选择卡组", Callable(self, "_toggle_deck_drawer"), "chevron-down", false],
	]:
		var b := _btn(String(_spec[0]), _spec[1], 0, 56, bool(_spec[3]), String(_spec[2]))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		actions.add_child(b)
	actions.add_child(_btn("删除", Callable(self, "_delete_deck").bind(selected_name), 120, 56,
			false, "trash", "danger"))

	# 详情页三列滚动区（主牌 / 备牌 / 统计）行刚重建完，补一遍触摸滚动。
	_wheelify_scrolls()


# ---------- 选中卡组详情：统计仪表盘（参考 RiftAtlas 深色数据面板） ----------

## 列表 / 统计 标签页切换按钮（与主按钮统一走 06 暗玻璃）
func _tab(txt: String, active: bool, cb: Callable) -> Button:
	var b := Button.new()
	b.text = txt
	b.focus_mode = Control.FOCUS_ALL
	# 页签也是触控目标：手机放大到与底部主按钮同一口径，避免 38px 条点不中。
	b.custom_minimum_size = Vector2(DisplayFit.touch_target(88.0),
		DisplayFit.touch_target(32.0, 44.0))
	b.add_theme_font_size_override("font_size", DisplayFit.ui_font(18))
	# 激活页签 = 06 selected（青边），未激活 = 06 normal；不再用旧金色实心块。
	UISkin.style_button_variant(b, "selected" if active else "normal",
		C_TEXT if active else C_DIM)
	b.pressed.connect(cb)
	return b


func _set_detail_tab(tab: String) -> void:
	if detail_tab == tab:
		return
	detail_tab = tab
	_refresh_deck_detail()


## 深色面板包装（带内边距）
func _stat_panel(ctrl: Control) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _stat_sb(C_EDGE))
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 16)
	m.add_theme_constant_override("margin_right", 16)
	# 上下内衬 11→8：统计区原内容比视口高 19px 会出滚轮，这里先回收 6px。
	m.add_theme_constant_override("margin_top", 8)
	m.add_theme_constant_override("margin_bottom", 8)
	m.add_child(ctrl)
	p.add_child(m)
	return p


## 单个指标块：大数字 + 小标签，外发光强调色
func _stat_tile(value: String, label: String, accent: Color) -> PanelContainer:
	var p := PanelContainer.new()
	# 指标块 = 06 玻璃底 + 语义色细边；去掉原先的彩色外发光（按钮风格不带投影）。
	var s := _stat_glass_sb(Color(accent.r, accent.g, accent.b, 0.68), 11, 0.68, 10, 8)
	p.add_theme_stylebox_override("panel", s)
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 16)
	m.add_theme_constant_override("margin_right", 16)
	m.add_theme_constant_override("margin_top", 9)
	m.add_theme_constant_override("margin_bottom", 9)
	p.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	var val := _label(value, 30, C_TEXT)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(val)
	var lb := _label(label, 12, C_MUTED)
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(lb)
	m.add_child(v)
	return p


## 柱状图：values/labels 等长，color 为柱色，chart_h 为像素高度
func _bar_chart(title: String, values: Array, labels: Array, color: Color,
		chart_h: float = 150.0) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.add_child(_label(title, 16, C_GOLD))
	var mx := 1
	for v in values:
		mx = maxi(mx, int(v))
	var row := HBoxContainer.new()
	row.custom_minimum_size = Vector2(0, chart_h + 42)
	row.add_theme_constant_override("separation", 12)
	for i in range(values.size()):
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.size_flags_vertical = Control.SIZE_EXPAND_FILL
		# 从下往上堆：横轴标签贴底 → 柱子贴标签 → 数值贴柱顶。
		# 不这么写的话 VBox 默认从顶往下排，矮柱子的数值/标签会各飘一个高度（旧版就是这样）。
		col.alignment = BoxContainer.ALIGNMENT_END
		col.add_theme_constant_override("separation", 3)
		var val := _label(str(values[i]), 13, C_TEXT)
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(val)
		# 柱高留 18px 顶部余量，最高柱的数值才不会顶到面板标题上
		var h := float(values[i]) / float(mx) * (chart_h - 18.0)
		# 渐变柱 + 顶部受光边：替换原来的纯色 ColorRect，柱体从"色块"变"有体积的柱"
		var bar := _grad_bar(color)
		bar.custom_minimum_size = Vector2(0, maxf(3.0, h))
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_END
		col.add_child(bar)
		var xlab := _label(String(labels[i]), 12, C_DIM)
		xlab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(xlab)
		row.add_child(col)
	box.add_child(row)
	return box


## 横向占比条：rows = [{label, value, color, domain?}]
## icon_key 非空时，按 row[icon_key] 取对应领域符能图标挂在标签前（领域构成专用）。
func _hbars(title: String, rows: Array, maxval: int, icon_key: String = "") -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 7)
	box.add_child(_label(title, 16, C_GOLD))
	for r in rows:
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 10)
		var dom := String(r.get(icon_key, "")) if icon_key != "" else ""
		if dom != "" and RUNE_ICON_TEX.has(dom):
			var icon := TextureRect.new()
			icon.texture = RUNE_ICON_TEX[dom] as Texture2D
			icon.custom_minimum_size = Vector2(22, 22)
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			icon.mouse_filter = Control.MOUSE_FILTER_PASS
			icon.tooltip_text = _domain_label(dom)
			hb.add_child(icon)
		var lab := _label(String(r["label"]), 14, C_MUTED)
		# 有图标时标签收窄，给进度条留回被图标占掉的横向空间。
		lab.custom_minimum_size = Vector2(96 if dom != "" else 120, 0)
		hb.add_child(lab)
		var track := HBoxContainer.new()
		track.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		track.add_theme_constant_override("separation", 0)
		track.custom_minimum_size = Vector2(0, 16)
		# 进度条：渐变填充（纵向渐变让横条有上亮下暗的金属体积感）
		var bar := _grad_bar(r["color"])
		bar.custom_minimum_size = Vector2(maxf(2.0, float(r["value"]) / float(maxval) * 380.0), 10)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		track.add_child(bar)
		# 剩余轨道：暗色凹槽表示"未满"部分，进度条不再浮在空处
		var groove := ColorRect.new()
		groove.color = Color(0.02, 0.04, 0.08, 0.62)
		groove.custom_minimum_size = Vector2(0, 10)
		groove.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		groove.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		track.add_child(groove)
		hb.add_child(track)
		var val := _label(str(r["value"]), 14, C_TEXT)
		hb.add_child(val)
		box.add_child(hb)
	return box


## 关键词 chips
func _kw_chips(title: String, kws: Array) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 7)
	box.add_child(_label(title, 16, C_GOLD))
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	for k in kws:
		var chip := PanelContainer.new()
		chip.add_theme_stylebox_override("panel", _stat_glass_sb(
			Color(0.52, 0.63, 0.76, 0.38), 9, 0.62, 10, 8))
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 8)
		hb.add_child(_label(String(k["kw"]), 13, C_TEXT))
		hb.add_child(_label(str(k["count"]), 13, C_GOLD))
		chip.add_child(hb)
		grid.add_child(chip)
	box.add_child(grid)
	return box


## 统计仪表盘主构建函数
func _build_stats_dashboard(bundle: Dictionary, deck: Array, lid: String, runes: Array) -> Control:
	var st := DeckStore.deck_stats(bundle, deck, lid)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# 10→7：三块内容之间两道间隔，再回收 6px（配合面板内衬与柱图高度消掉滚轮）。
	box.add_theme_constant_override("separation", 7)
	scroll.add_child(box)

	# 四个指标块
	var tiles := HBoxContainer.new()
	tiles.add_theme_constant_override("separation", 12)
	var t1 := _stat_tile(str(st["main"]), "主牌数", C_GOLD)
	var t2 := _stat_tile("%.1f" % float(st["avg_cost"]), "平均法力费用", Color(0.55, 0.78, 1.0))
	var t3 := _stat_tile("%.1f" % float(st["avg_power"]), "平均战力", Color(0.95, 0.62, 0.40))
	var t4 := _stat_tile(str(st["energy_demand"]), "有符能需求", Color(0.46, 0.86, 0.58))
	for t in [t1, t2, t3, t4]:
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tiles.add_child(t)
	box.add_child(tiles)

	# 两张柱状图并排
	var charts := HBoxContainer.new()
	charts.add_theme_constant_override("separation", 12)
	# 柱图 94→76：统计区溢出 19px 的主因；压缩后柱体仍留足读数空间。
	var c1 := _stat_panel(_bar_chart("法力费用曲线", st["curve_vals"], st["curve_labels"], Color(0.55, 0.78, 1.0), 76))
	var c2 := _stat_panel(_bar_chart("单位战力分布", st["power_vals"], st["power_labels"], Color(0.95, 0.62, 0.40), 76))
	c1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	charts.add_child(c1)
	charts.add_child(c2)
	box.add_child(charts)

	# 领域构成 + 关键词
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 12)
	var dom_rows: Array = st["domains"]
	var dm_max := 1
	for r in dom_rows:
		dm_max = maxi(dm_max, int(r["value"]))
	var dpanel := _stat_panel(_hbars("领域构成", dom_rows, dm_max, "domain"))
	var kpanel := _stat_panel(_kw_chips("关键词", st["keywords"]))
	dpanel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kpanel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(dpanel)
	bottom.add_child(kpanel)
	box.add_child(bottom)

	return scroll


## 完整显示名：主标题 + 中文副标题。同名不同副标题是不同卡，
## 只显示主标题会让「薇古丝·冷眼旁观」和「薇古丝·郁郁」看起来是同一行。
func _display_card_name(cid: String) -> String:
	var raw := DeckStore.full_card_by_id(bundle, cid)
	if raw.is_empty():
		return DeckStore.card_name(bundle, cid)
	var nm := String(raw.get("name", cid))
	var sub := DeckStore._field_str(raw, "subtitle")
	if sub != "" and nm.find(sub) < 0:
		nm += "·" + sub
	return nm


func _detail_card_row(cid: String, n: int, iw: float, ih: float,
		cycle_cb: Callable = Callable()) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var img := TextureRect.new()
	img.texture = _tex(cid)
	img.custom_minimum_size = Vector2(iw, ih)
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	row.add_child(img)
	var nm_lb := _label("%dx %s" % [n, _display_card_name(cid)], 18, C_TEXT)
	nm_lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# clip_text 必须开：不然 Label 最小宽度 = 整串文字宽度，长卡名会把整行撑出栏位（旧版 ⟳ 飘到隔壁列）
	nm_lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nm_lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	nm_lb.tooltip_text = _display_card_name(cid)
	row.add_child(nm_lb)
	# 传奇 / 英雄槽也走同一套印刷族切换；cycle_cb 为空时保持纯展示。
	# ⟳ 永远贴行尾（名字列 EXPAND），否则两行的按钮会因为卡名长短落在不同位置。
	if cycle_cb.is_valid() and not DeckStore.alt_variants(bundle, cid).is_empty():
		var cyc := _btn("", cycle_cb, 30, 30, false, "cycle")
		cyc.tooltip_text = "切换异画版本（同一张卡的其他印刷）"
		cyc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(cyc)
	return row


## 详情页主牌/备牌行：缩略图 + 数量 + 卡名（字体加大）；有异画时附「⟳」切换按钮。
func _detail_thumb_row(cid: String, n: int, nm: String, has_alt: bool,
		is_side: bool) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var img := TextureRect.new()
	img.texture = _tex(cid)
	img.custom_minimum_size = Vector2(36, 50)
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	img.tooltip_text = nm
	row.add_child(img)
	var cnt := _label("%dx" % n, 16, C_GOLD)
	cnt.custom_minimum_size = Vector2(24, 0)
	row.add_child(cnt)
	var lb := _label(nm, 17, C_TEXT)
	lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lb.clip_text = true
	lb.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lb.tooltip_text = nm
	row.add_child(lb)
	if has_alt:
		# 绑定「这一行的实际卡 id」，不用卡名：同名不同编号的卡是两张卡。
		var cyc := _btn("", Callable(self, "_detail_cycle_alt").bind(cid, is_side),
			34, 34, false, "cycle")
		cyc.tooltip_text = "切换异画（同一张卡的其他印刷，含超编版）"
		cyc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(cyc)
	return row


## 详情页异画切换：把该印刷组的全部副本换成本张卡的下一个印刷并保存。
func _detail_cycle_alt(cid: String, is_side: bool) -> void:
	var rec := _current_record()
	if rec.is_empty():
		return
	var group := DeckStore.print_group(bundle, cid)
	if group.size() < 2:
		return
	var idx := group.find(cid)
	var nxt := String(group[(idx + 1) % group.size()])
	var arr: Array = (rec.get("sideboard" if is_side else "deck", []) as Array)
	var gkey := DeckStore.print_group_key(bundle, cid)
	var changed := 0
	for i in range(arr.size()):
		if DeckStore.print_group_key(bundle, String(arr[i])) == gkey:
			arr[i] = nxt
			changed += 1
	if changed == 0:
		return
	DeckStore.upsert(DeckStore.ALL_POOL, rec)
	deck_records = DeckStore.decks_for_all()
	_refresh_deck_detail()
	_hint("「%s」已切换为异画 %s（%d 张）" % [
		DeckStore.card_name(bundle, cid), nxt.to_upper(), changed])


## 详情页传奇异画切换：写回卡组的 legend 字段并保存。
## 只在同一印刷族里循环（完整卡名 + 领域 + 数值一致），不会切到别的传奇。
func _detail_cycle_legend(cid: String) -> void:
	var rec := _current_record()
	if rec.is_empty():
		return
	var group := DeckStore.print_group(bundle, cid)
	if group.size() < 2:
		return
	var idx := group.find(cid)
	for step in range(1, group.size() + 1):
		var nxt := String(group[(idx + step) % group.size()])
		if DeckStore.legend_by_id(bundle, nxt).is_empty():
			continue
		rec["legend"] = nxt
		DeckStore.upsert(DeckStore.ALL_POOL, rec)
		deck_records = DeckStore.decks_for_all()
		_refresh_deck_detail()
		_hint("传奇已切换为异画 %s" % nxt.to_upper())
		return


## 详情页英雄异画切换：在该传奇的同名英雄候选里循环，写回 hero 字段。
func _detail_cycle_hero(cid: String, lid: String) -> void:
	var rec := _current_record()
	if rec.is_empty():
		return
	# 只在同印刷族（主标题 + 副标题一致）内循环，不跨副标题串卡
	var legal := {}
	for h in DeckStore.hero_candidates(bundle, lid):
		legal[String((h as Dictionary).get("id", ""))] = true
	var ids: Array = []
	for id in DeckStore.print_group(bundle, cid):
		var a := String(id)
		if legal.has(a):
			ids.append(a)
	ids.sort()
	if ids.size() < 2:
		return
	var idx := ids.find(cid)
	if idx < 0:
		idx = 0
	var nxt := String(ids[(idx + 1) % ids.size()])
	rec["hero"] = nxt
	DeckStore.upsert(DeckStore.ALL_POOL, rec)
	deck_records = DeckStore.decks_for_all()
	_refresh_deck_detail()
	_hint("英雄已切换为异画 %s" % nxt.to_upper())


func _refresh_mode_buttons() -> void:
	var nr := _net_role()
	var is_hs := mode == "hotseat" and nr == ""
	_style_btn(mode_ai_btn, mode == "AI")
	_style_btn(mode_hot_btn, is_hs)
	mode_ai_btn.text = "AI 对手" + ("  ✓" if mode == "AI" else "")
	mode_hot_btn.text = "纯自对弈" + ("  ✓" if is_hs else "")
	if net_btn != null:
		_style_btn(net_btn, nr != "")
		var nm := "联机 · 房主" if nr == "host" else ("联机 · 客机" if nr == "client" else "联机对战")
		net_btn.text = nm + ("  ✓" if nr != "" else "")
	if net_room_label != null:
		if nr == "":
			net_room_label.text = "面对面：同一 WiFi 下开房 / 加入"
		elif nr == "host":
			var mm := _netm_ref()
			var code := _net_fmt_code(String(mm.room_code)) if mm != null else "?"
			var joined: bool = mm != null and bool(mm.connected)
			net_room_label.text = "房号 %s · %s" % [code, "对方已加入" if joined else "等待加入…"]
		else:
			net_room_label.text = "已加入房主房间"
	if match_mode_label != null:
		if nr != "":
			match_mode_label.text = "模式：联机（%s）" % ("房主" if nr == "host" else "客机")
		else:
			match_mode_label.text = "模式：" + ("AI 对手" if mode == "AI" else "纯自对弈")
	_refresh_ai_ui()
	_refresh_settings_ui()


## 当前对手卡组对应的 AI 档案（DeckAI 10 套现役卡组）。
## 单套卡组返回其标签；「随机」只有池里所有卡组都有档案时返回 "__multi__"；
## 认不出 / 含无档案卡组返回空串（只能选标准档）。
func _opp_profile_label() -> String:
	var nm := String(opp_names[opp_idx]) if opp_idx >= 0 and opp_idx < opp_names.size() else ""
	if nm == "" or nm == "随机":
		var labels := {}
		for r in _visible_deck_records():
			var rec0 := r as Dictionary
			var lg0 := DeckStore.legend_by_id(bundle, _record_legend_id(rec0))
			var lab0 := DeckAI.label_for_name(String(lg0.get("name", "")))
			labels[lab0] = true
		if labels.is_empty():
			return ""
		if labels.has(""):
			return ""
		if labels.size() == 1:
			var only := String(labels.keys()[0])
			return only if DeckAI.PROFILE_DATA.has(only) else ""
		return "__multi__"
	for r2 in _visible_deck_records():
		var rec := r2 as Dictionary
		if String(rec.get("name", "")) != nm:
			continue
		var lg := DeckStore.legend_by_id(bundle, _record_legend_id(rec))
		var lab := DeckAI.label_for_name(String(lg.get("name", "")))
		return lab if DeckAI.PROFILE_DATA.has(lab) else ""
	return ""


## 卡组记录 → 主牌签名（训练成果的归属键）。
func _record_signature(rec: Dictionary) -> String:
	return DeckModelStore.signature(rec.get("deck", []), bundle)


## 当前「格式 + 对手卡组」是否有该档的训练成果。
##   标准 = 永远有；
##   强化/专家 = data/policy_bc/deck_models.json 里登记了该对手卡组的签名。
##   随机 = 池里至少有一套卡组登记了该档（开赛时 _resolve_opp_deck 会优先抽有成果的）。
func _opp_model_available(k: String) -> bool:
	var nm := String(opp_names[opp_idx]) if opp_idx >= 0 and opp_idx < opp_names.size() else ""
	if nm == "" or nm == "随机":
		for r in _visible_deck_records():
			var sig := _record_signature(r as Dictionary)
			if sig != "" and DeckModelStore.has_model(k, format, sig):
				return true
		return false
	for r2 in _visible_deck_records():
		var rd := r2 as Dictionary
		if String(rd.get("name", "")) == nm:
			var sig2 := _record_signature(rd)
			return sig2 != "" and DeckModelStore.has_model(k, format, sig2)
	return false


## 某档位对当前「格式 + 对手卡组」是否真实存在：只有登记过训练成果的卡组才开放。
func _ai_tier_available(k: String) -> bool:
	if mode != "AI":
		return false
	if k == "easy":
		return true
	# Claude 档不依赖卡组训练成果，只要本机桥在跑就能选；桥没起时对局会回落启发式。
	if k == "claude":
		return true
	if k == "guard" or k == "ppo" or k == "league":
		return _opp_model_available(k)
	return false


func _best_ai_tier() -> String:
	for k in ["ppo", "league", "guard", "easy"]:
		if _ai_tier_available(String(k)):
			return String(k)
	return "easy"


## 当前对手卡组应当生效的档位：玩家偏好优先，缺训练成果才回落到最高可用档。
## 注意别把回落值写回 ai_pref——否则「切到没成果的卡组再切回腕豪」会永久掉档。
func _desired_ai_tier() -> String:
	var pref := ai_pref if ai_pref != "" else String(AppState.ai_strength)
	if _ai_tier_available(pref):
		return pref
	return _best_ai_tier()


## AI 强度按钮 + 本地模型接口回填。
func _refresh_ai_ui() -> void:
	if ai_btns.is_empty():
		return
	# 对手卡组换了：回到玩家偏好的档位（它不可用时才临时回落，热座不覆盖存档选择）。
	# 之前这里只在「当前档不可用」时往下降，且会把回落值永久写回 settings：
	# 在狂野里随手翻到没训练成果的卡组，专家就被改成标准，
	# 再切回腕豪也不会恢复——表现为「选了腕豪，pro 档没显示」。
	if mode == "AI":
		var cur_key := String(AppState.ai_strength)
		# 外部直接改了档位（测试 / 其它界面）→ 当作用户偏好，别覆盖回去。
		if cur_key != _ai_effective:
			ai_pref = cur_key
		var want := _desired_ai_tier()
		if want != cur_key:
			AppState.ai_strength = want
			AppState.save_settings()
		_ai_effective = want
	var cur: Dictionary = AppState.ai_tier()
	for t in AppState.AI_TIERS:
		var td: Dictionary = t
		var k := String(td.get("key", ""))
		var b: Button = ai_btns.get(k, null)
		if b == null:
			continue
		var avail := _ai_tier_available(k)
		var on: bool = avail and k == AppState.ai_strength
		_style_btn(b, on)
		b.disabled = not avail
		# 两行式：档位名 + 「决策方式 · 延迟」，抽屉里一眼看完，不必再点开看说明。
		b.text = "%s%s\n%s · %s%s" % [
			"✓ " if on else "    ", String(td.get("label", k)),
			_ai_tier_body(td), String(td.get("latency", "—")),
			"" if avail else " · 该对手卡组无此档"]
	if ai_strength_btn != null:
		ai_strength_btn.disabled = mode != "AI"
		ai_strength_btn.text = "当前难度：%s%s" % [
			String(cur.get("label", "")), "" if mode == "AI" else "（自对弈无 AI）"]
		ai_strength_btn.tooltip_text = "%s · %s\n按对手卡组可选的档位会高亮" % [
			_ai_tier_body(cur), String(cur.get("latency", "—"))]
	if ai_hint == null:
		return
	var k_cur := String(cur.get("key", ""))
	var fallback_note := "（权重不可用自动回落）" if k_cur in ["guard", "ppo", "league"] else ""
	if k_cur == "claude":
		fallback_note = "（桥未启动/超时自动回落启发式）"
	var prof_note := ""
	if k_cur == "claude":
		prof_note = "\nClaude 档需要本机桥；桥未启动/超时自动回落启发式。"
	elif mode == "AI":
		if not _opp_model_available("ppo"):
			prof_note = "\n对手卡组没有 PPO 训练成果：专家档不可选。"
		elif not _opp_model_available("guard"):
			prof_note = "\n对手卡组没有 BC 训练成果：强化档不可选。"
		else:
			prof_note = "\n对手卡组已有对应训练成果。"
	ai_hint.text = "AI 强度：%s · %s\n%s · %s%s%s" % [
		String(cur.get("label", "")), _ai_tier_body(cur),
		String(cur.get("need", "—")), String(cur.get("latency", "—")), fallback_note, prof_note]


func _set_ai_strength(k: String) -> void:
	var found: Dictionary = {}
	for t in AppState.AI_TIERS:
		if String((t as Dictionary).get("key", "")) == k:
			found = t as Dictionary
			break
	if found.is_empty():
		return
	if not _ai_tier_available(k):
		_hint("当前对手卡组没有「%s」档的训练成果；先在 data/policy_bc/deck_models.json 登记该卡组。" % [
			String(found.get("label", k))])
		return
	ai_pref = k
	AppState.ai_strength = k
	AppState.save_settings()
	_refresh_ai_ui()
	# 选完即收起抽屉，回到「对战准备」面板；接口地址就显示在当前档位下方。
	if ai_drawer != null:
		ai_drawer.visible = false
	_hint("AI 强度已设为「%s」：%s" % [String(found.get("label", k)),
		String(found.get("latency", ""))])




## 操作偏好切换：写进 user://settings.cfg，下一局（含直接打开战斗场景）仍然生效。
func _set_play_mode(m: String) -> void:
	if m != "click" and m != "drag":
		return
	AppState.play_mode = m
	AppState.save_settings()
	_refresh_mode_buttons()
	_hint("单位打出方式已设为「%s」（已保存，对局内 ☰ 菜单也可随时切换）" % [
		AppState.play_mode_label()])


## 战力角标显示偏好：常驻 / 战力有变化才显示。对局内菜单也可切换。
func _set_might_display(m: String) -> void:
	if m != "always" and m != "changed":
		return
	AppState.might_display = m
	AppState.save_settings()
	_refresh_mode_buttons()
	_hint("单位战力标记已设为「%s」（已保存，对局内菜单也可切换）" % [
		AppState.might_mode_label()])


## 符能回费：自动挑选 / 打牌前弹窗手动挑选要回收的符文。
func _set_manual_power_pay(on: bool) -> void:
	AppState.manual_power_pay = on
	AppState.save_settings()
	_refresh_settings_ui()
	_hint("符能回费已设为「%s」" % ("手动弹窗" if on else "自动"))


## 法力横置：纯法力费用是否也弹窗让玩家选横置哪几枚。
func _set_manual_mana_pay(on: bool) -> void:
	AppState.manual_mana_pay = on
	AppState.save_settings()
	_refresh_settings_ui()
	_hint("法力横置已设为「%s」" % ("手动弹窗" if on else "自动"))


## 指向方式：弹窗列出所有合法目标（默认）/ 直接点单位卡。
func _set_target_picker(on: bool) -> void:
	AppState.target_picker = on
	AppState.save_settings()
	_refresh_settings_ui()
	_hint("指向选择已设为「%s」" % (
		"弹窗选择" if on else "直接点选"))


func _refresh_deck_list() -> void:
	for ch in deck_list_box.get_children():
		deck_list_box.remove_child(ch)
		ch.queue_free()
	var visible := _visible_deck_records()
	if visible.is_empty():
		var empty_text := "还没有自建卡组\n\n点「＋ 新建卡组」构筑一套，或「⇩ 导入卡组」粘贴卡表导入"
		if not deck_records.is_empty():
			empty_text = "当前模式没有可用卡组\n\n含禁卡的卡组已移入狂野模式\n切到狂野模式即可选择"
		var empty := _label(empty_text, 14, C_DIM)
		empty.custom_minimum_size = Vector2(0, 180)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		deck_list_box.add_child(empty)
	for rec in visible:
		deck_list_box.add_child(_make_deck_row(rec as Dictionary, false))
	_fit_deck_panel(visible.size())


## 抽屉高度跟着卡组数量走：只有一套牌时撑满 880 会留出一大片空面板。
## 数量多时封顶 880，列表自己滚动。
func _fit_deck_panel(count: int = -1) -> void:
	if deck_panel == null:
		return
	var n := maxi(1, count if count >= 0 else _visible_deck_records().size())
	var per_row := DECK_ROW_H + float(DECK_ROW_GAP)
	var h := clampf(300.0 + float(n) * per_row, 380.0, 880.0)
	deck_panel.size = Vector2(DECK_PANEL_W, h)
	deck_panel.position = Vector2((DESIGN_W - DECK_PANEL_W) * 0.5, (DESIGN_H - h) * 0.5)


## 旧存档没有 legend 字段：回落到卡池默认传奇（当时就是按它构筑的）。
func _record_legend_id(rec: Dictionary) -> String:
	var lid := String(rec.get("legend", ""))
	if lid == "" or DeckStore.legend_by_id(bundle, lid).is_empty():
		return DeckStore.default_legend_id(bundle)
	return lid


## 旧存档没有 battlefields：回落到卡池默认 3 张，避免旧卡组无法开局。
func _record_battlefields(rec: Dictionary) -> Array:
	var bfs: Array = rec.get("battlefields", [])
	if bfs.size() != 3:
		return DeckStore.default_battlefields(bundle, 3, format)
	return bfs.duplicate()


func _record_legend_text(rec: Dictionary) -> String:
	var lg := DeckStore.legend_by_id(bundle, _record_legend_id(rec))
	var parts: Array = []
	for d in (lg.get("domains", []) as Array):
		parts.append(_domain_label(String(d)))
	return "传奇「%s」%s" % [String(lg.get("name", "?")),
		"（" + " + ".join(parts) + "）" if not parts.is_empty() else ""]


func _make_deck_row(rec: Dictionary, is_preset: bool) -> Control:
	var nm := String(rec.get("name", ""))
	var deck: Array = rec.get("deck", [])
	var runes: Array = rec.get("runes", [])
	var lid := _record_legend_id(rec)
	var errs := DeckStore.validate_for(bundle, deck, runes, lid,
		bool(rec.get("allow_hero", false)), format)
	var ban_warn := format == "normal" and _record_has_banned(rec)
	var selected := nm == selected_name
	# 当前显示顺序（与 ↑↓ 调整、写回存档的 order 同一口径）。
	var visible := _visible_deck_records()
	var row_idx := -1
	for i in range(visible.size()):
		if String((visible[i] as Dictionary).get("name", "")) == nm:
			row_idx = i
			break
	var row := PanelContainer.new()
	row.custom_minimum_size = Vector2(0, DECK_ROW_H)
	row.add_theme_stylebox_override("panel", _sb(
		Color(0.10, 0.17, 0.26, 0.92) if selected else Color(0.06, 0.10, 0.17, 0.78),
		C_GOLD if selected else C_EDGE, 2 if selected else 1))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 20)
	row.add_child(h)
	# 顺序徽标（可点）：点它输入目标位，和那一位置的卡组互换。
	var badge := Button.new()
	badge.custom_minimum_size = Vector2(66, 66)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.focus_mode = Control.FOCUS_NONE
	badge.text = "#%02d" % (row_idx + 1) if row_idx >= 0 else "—"
	badge.add_theme_font_size_override("font_size", DisplayFit.ui_font(22))
	badge.add_theme_color_override("font_color", C_GOLD if selected else C_MUTED)
	badge.add_theme_color_override("font_hover_color", C_TEXT)
	badge.add_theme_color_override("font_pressed_color", C_TEXT)
	badge.tooltip_text = ("当前顺序第 %d 位 · 点按输入目标位互换（↑↓ 可微调）" % (row_idx + 1)) \
		if row_idx >= 0 else "顺序未登记"
	var badge_bg := Color(0.16, 0.13, 0.05, 0.92) if selected else Color(0.05, 0.09, 0.15, 0.85)
	var badge_edge := C_GOLD if selected else C_EDGE
	for st in ["normal", "hover", "pressed", "focus"]:
		var sb_b := _sb(badge_bg, badge_edge, 2 if selected else 1)
		if st != "normal":
			sb_b.bg_color = badge_bg.lightened(0.12)
		badge.add_theme_stylebox_override(st, sb_b)
	badge.disabled = row_idx < 0
	badge.pressed.connect(Callable(self, "_open_deck_order").bind(nm))
	h.add_child(badge)
	# 传奇缩略图：一眼认出这套牌的主将。
	var lg := DeckStore.legend_by_id(bundle, lid)
	var thumb := TextureRect.new()
	thumb.texture = _tex(lid)
	thumb.custom_minimum_size = Vector2(72, 100)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	thumb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	thumb.mouse_filter = Control.MOUSE_FILTER_PASS
	thumb.tooltip_text = "传奇「%s」" % String(lg.get("name", lid))
	h.add_child(thumb)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.add_theme_constant_override("separation", 8)
	h.add_child(col)
	# 名字行：卡组名 + 传奇的两色领域（符能图标，与对战页同一套图）。
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 8)
	col.add_child(name_row)
	var name_l := _label(nm + ("   ★使用中" if selected else ""), 24,
		C_GOLD if selected else C_TEXT)
	# 超长卡组名不能撑破面板：省略号收尾，完整名字看 tooltip。
	name_l.clip_text = true
	name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_l.tooltip_text = nm
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_child(name_l)
	if bool(rec.get("no_train", false)):
		var no_train_tag := _label("不参与训练", 14, C_MUTED)
		no_train_tag.custom_minimum_size = Vector2(92, 28)
		no_train_tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		no_train_tag.tooltip_text = "该卡组不会进入训练数据导出 / 自对弈训练池"
		name_row.add_child(no_train_tag)
	for d in (lg.get("domains", []) as Array):
		var dom := String(d)
		var icon := TextureRect.new()
		icon.texture = RUNE_ICON_TEX.get(dom, RUNE_ICON_TEX["rainbow"]) as Texture2D
		icon.custom_minimum_size = Vector2(28, 28)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.mouse_filter = Control.MOUSE_FILTER_PASS
		icon.tooltip_text = _domain_label(dom)
		name_row.add_child(icon)
	var status := "✓ 可开始"
	var status_col := C_OK
	if ban_warn:
		status = "正常模式禁卡 · 仅狂野模式可用"
		status_col = C_GOLD
	elif not errs.is_empty():
		status = String(errs[0])
		status_col = C_BAD
	# 状态/数量放最前：行宽再大也可能被超长传奇名挤到省略号，关键信息先保证可见。
	# 传奇名缩略图和 tooltip 已能认出，放最后作为补充。
	var info := "%s · 主牌 %d/39 · 符文 %d/12 · %s" % [
		status, deck.size(), runes.size(), _record_legend_text(rec)]
	var info_l := _label(info, 16, status_col)
	# 信息行同样要 clip_text：否则最小宽度 = 整串文字宽度，会把面板撑宽。
	info_l.clip_text = true
	info_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info_l.tooltip_text = info
	col.add_child(info_l)
	# 主牌签名：训练成果按它归属；同传奇不同卡表会显示不同签名。
	var dsig := _record_signature(rec)
	if dsig != "":
		var sig_l := _label("签名 " + dsig, 13, C_DIM)
		sig_l.clip_text = true
		sig_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		sig_l.tooltip_text = "主牌签名（排序主牌哈希）；AI 训练成果按此签名归属"
		col.add_child(sig_l)
	var btns: Array = [badge]
	# 手动排序：把常用 / 喜欢的卡组往上挪，顺序写回存档。
	var b_up := _btn("↑", Callable(self, "_move_deck").bind(nm, -1), 52, 56)
	b_up.tooltip_text = "上移（喜欢的卡组放前面）"
	b_up.disabled = row_idx <= 0
	h.add_child(b_up)
	btns.append(b_up)
	var b_dn := _btn("↓", Callable(self, "_move_deck").bind(nm, 1), 52, 56)
	b_dn.tooltip_text = "下移"
	b_dn.disabled = row_idx < 0 or row_idx >= visible.size() - 1
	h.add_child(b_dn)
	btns.append(b_dn)
	var b_sel := _btn("选用", Callable(self, "_select_deck").bind(nm, is_preset), 112, 56, selected)
	h.add_child(b_sel)
	btns.append(b_sel)
	var b_edit := _btn("编辑" if not is_preset else "以此新建",
		Callable(self, "_edit_deck").bind(nm, is_preset), 140, 56)
	h.add_child(b_edit)
	btns.append(b_edit)
	if not is_preset:
		var b_del := _btn("删除", Callable(self, "_delete_deck").bind(nm), 104, 56,
				false, "trash", "danger")
		h.add_child(b_del)
		btns.append(b_del)
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	_allow_touch_scroll(row)
	_bind_deck_row_tap(row, nm, is_preset, btns)
	return row


## 触屏滚动：ScrollContainer 只在触摸事件冒泡到它时才跟手滚动，而容器/按钮
## 默认的 MOUSE_FILTER_STOP 会把事件截在最内层——手机上只能去拖右侧细滚动条。
## 卡组行里的容器和按钮统一改 PASS：点击照常生效，手指从行内任意位置起手都能滚列表。
func _allow_touch_scroll(n: Node) -> void:
	for ch in n.get_children():
		if ch is Control:
			var c := ch as Control
			if c.mouse_filter == Control.MOUSE_FILTER_STOP:
				c.mouse_filter = Control.MOUSE_FILTER_PASS
			_allow_touch_scroll(c)


## 全站滚动区统一口径（对齐「选择卡组」抽屉）：滚轮/手指落在行、按钮、行间空白
## 都能冒泡到 ScrollContainer，竖条压细压暗。动态重建的列表会生成新的 STOP 控件，
## 所以每个 refresh 末尾都要再扫一遍——别只靠建面板时调一次。
func _wheelify_scrolls(root: Node = null) -> void:
	var base: Node = self if root == null else root
	for ch in base.get_children():
		if ch is ScrollContainer:
			var sc := ch as ScrollContainer
			_slim_scrollbar(sc)
			_allow_touch_scroll(sc)
		_wheelify_scrolls(ch)


## 整行点选：手机上「选用」按钮偏右，点行内任意空白处也能选中该卡组；
## 位移超过 18px 视为滑动（不触发选择），落点在按钮上的也不算空白区。
func _bind_deck_row_tap(row: Control, nm: String, is_preset: bool, btns: Array) -> void:
	row.gui_input.connect(func(ev: InputEvent) -> void:
		var press := false
		var release := false
		var pos := Vector2.ZERO
		if ev is InputEventScreenTouch:
			var t := ev as InputEventScreenTouch
			press = t.pressed
			release = not t.pressed
			pos = t.position
		elif ev is InputEventMouseButton:
			var mb := ev as InputEventMouseButton
			# 触屏默认会再模拟一份鼠标事件，忽略它，避免一次点击算两次。
			if mb.button_index != MOUSE_BUTTON_LEFT \
					or mb.get_device() == InputEvent.DEVICE_ID_EMULATION:
				return
			press = mb.pressed
			release = not mb.pressed
			pos = mb.position
		else:
			return
		if press:
			row.set_meta("tap_from", pos)
			row.set_meta("tap_armed", true)
			return
		if not release or not bool(row.get_meta("tap_armed", false)):
			return
		row.set_meta("tap_armed", false)
		var from: Vector2 = row.get_meta("tap_from", Vector2.ZERO)
		if pos.distance_to(from) > 18.0:
			return
		var gp: Vector2 = row.get_global_transform() * pos
		for b in btns:
			if (b as Control).get_global_rect().has_point(gp):
				return
		_select_deck(nm, is_preset))


func _refresh_start_state() -> void:
	var rec := _current_record()
	_refresh_ready_card(rec)
	if rec.is_empty():
		start_btn.disabled = true
		if format == "normal" and not deck_records.is_empty():
			_hint("正常模式下没有可用卡组；含禁卡的卡组已移入狂野模式，可切到狂野模式选择。")
		else:
			_hint("请先「⇩ 导入卡组」粘贴卡表，或「＋ 新建卡组」构筑一套")
		return
	var lid := _record_legend_id(rec)
	var errs := DeckStore.validate_for(bundle, rec.get("deck", []), rec.get("runes", []), lid,
		bool(rec.get("allow_hero", false)), format)
	errs += DeckStore.validate_battlefields(bundle, _record_battlefields(rec), format)
	var ban_warn := format == "normal" and _record_has_banned(rec)
	var hard: Array = []
	for e in errs:
		if not String(e).begins_with("正常模式禁卡"):
			hard.append(e)
	start_btn.disabled = not hard.is_empty()
	if ban_warn:
		_hint("当前卡组含正常模式禁卡，仅狂野模式可用；请切到狂野模式后开局。")
	elif not hard.is_empty():
		_hint("当前卡组不可用：" + String(hard[0]) + "（可点「编辑」补全）")


## 右栏「本局出战」：传奇缩略 + 卡组名 + 数量，开始前最后确认一次选的是哪套。
func _refresh_ready_card(rec: Dictionary) -> void:
	if ready_name == null:
		return
	if rec.is_empty():
		ready_thumb.texture = null
		ready_name.text = "未选择卡组"
		ready_sub.text = "点下方「选择卡组」挑一套，或新建一套"
		return
	var lid := _record_legend_id(rec)
	ready_thumb.texture = _tex_hi(lid)
	ready_name.text = String(rec.get("name", ""))
	ready_sub.text = "%s\n主牌 %d · 符文 %d · 备牌 %d" % [
		_record_legend_text(rec),
		(rec.get("deck", []) as Array).size(),
		(rec.get("runes", []) as Array).size(),
		(rec.get("sideboard", []) as Array).size()]


## 右栏「对手出战」：把对手卡组选择器当前指向的那套牌的实际内容展示出来。
## 「随机」时显示随机池大小与「开始对战时才确定」，避免玩家不知道对手会用什么。
func _refresh_opp_ready() -> void:
	if opp_ready_name == null:
		return
	var nm := String(opp_names[opp_idx]) if opp_idx < opp_names.size() else "随机"
	if nm == "" or nm == "随机":
		opp_ready_thumb.texture = null
		opp_ready_thumb.visible = false
		if opp_ready_q_panel != null:
			opp_ready_q_panel.visible = true
		opp_ready_name.text = "随机对手"
		var pool_n := 0
		for r in _visible_deck_records():
			if not ((r as Dictionary).get("deck", []) as Array).is_empty():
				pool_n += 1
		if pool_n > 0:
			opp_ready_sub.text = "从已有 %d 套卡组里随机抽一套\n开始对战时才确定" % pool_n
		else:
			opp_ready_sub.text = "没有可用的自建卡组\n将使用卡池预构筑"
		return
	var rec: Dictionary = {}
	for r in _visible_deck_records():
		if String((r as Dictionary).get("name", "")) == nm:
			rec = r as Dictionary
			break
	if rec.is_empty():
		opp_ready_thumb.texture = null
		opp_ready_thumb.visible = false
		if opp_ready_q_panel != null:
			opp_ready_q_panel.visible = true
		opp_ready_name.text = nm
		opp_ready_sub.text = "卡组记录已失效"
		return
	var lid := _record_legend_id(rec)
	opp_ready_thumb.texture = _tex_hi(lid)
	opp_ready_thumb.visible = true
	if opp_ready_q_panel != null:
		opp_ready_q_panel.visible = false
	opp_ready_name.text = nm
	opp_ready_sub.text = "%s\n主牌 %d · 符文 %d · 备牌 %d" % [
		_record_legend_text(rec),
		(rec.get("deck", []) as Array).size(),
		(rec.get("runes", []) as Array).size(),
		(rec.get("sideboard", []) as Array).size()]


func _current_record() -> Dictionary:
	for rec in deck_records:
		if String((rec as Dictionary).get("name", "")) == selected_name:
			return rec as Dictionary
	return {}


func _select_deck(nm: String, is_preset: bool) -> void:
	selected_name = nm
	_hint("已选用：" + selected_name)
	if deck_drawer != null:
		deck_drawer.visible = false
	_refresh_menu()


## 上移 / 下移卡组：只在当前模式可见列表里交换相邻两项，
## 再把完整顺序写回存档（隐藏的卡组留在原位，不参与比较）。
func _move_deck(nm: String, dir: int) -> void:
	var vis_names: Array = []
	for r in _visible_deck_records():
		vis_names.append(String((r as Dictionary).get("name", "")))
	var vi := vis_names.find(nm)
	var vj := vi + dir
	if vi < 0 or vj < 0 or vj >= vis_names.size():
		return
	var other := String(vis_names[vj])
	var idx := -1
	var jdx := -1
	for i in range(deck_records.size()):
		var n := String((deck_records[i] as Dictionary).get("name", ""))
		if n == nm:
			idx = i
		elif n == other:
			jdx = i
	if idx < 0 or jdx < 0:
		return
	var arr: Array = deck_records.duplicate()
	var tmp: Variant = arr[idx]
	arr[idx] = arr[jdx]
	arr[jdx] = tmp
	var names: Array = []
	for r in arr:
		names.append(String((r as Dictionary).get("name", "")))
	DeckStore.set_deck_order(names)
	deck_records = DeckStore.decks_for_all()
	_refresh_deck_list()
	_hint("已调整卡组顺序（已保存）")


## 点 #编号：输入目标位后与那一位置的卡组互换（比 ↑↓ 更适合把后排卡组提到前面）。
func _open_deck_order(nm: String) -> void:
	if deck_order_panel == null:
		return
	var vis := _visible_deck_records()
	var cur := -1
	for i in range(vis.size()):
		if String((vis[i] as Dictionary).get("name", "")) == nm:
			cur = i
			break
	if cur < 0:
		_hint("这个卡组当前不在可选列表里")
		return
	if vis.size() < 2:
		_hint("只有一套卡组时不需要调整顺序")
		return
	deck_order_name = nm
	deck_order_max = vis.size()
	deck_order_title.text = "调整顺序 · 「%s」" % nm
	deck_order_info.text = "当前第 %d 位 / 共 %d 套" % [cur + 1, vis.size()]
	deck_order_edit.text = str(cur + 1)
	deck_order_hint.text = "输入 1–%d 的目标位置，两张卡组互换" % vis.size()
	deck_order_panel.visible = true
	deck_order_edit.select_all()
	deck_order_edit.grab_focus()


func _close_deck_order() -> void:
	if deck_order_panel != null:
		deck_order_panel.visible = false


func _confirm_deck_order() -> void:
	if deck_order_panel == null or not deck_order_panel.visible:
		return
	var raw := deck_order_edit.text.strip_edges()
	var pos := raw.to_int() if raw.is_valid_int() else -1
	if pos < 1 or pos > deck_order_max:
		deck_order_hint.text = "请输入 1–%d 的数字" % deck_order_max
		deck_order_edit.grab_focus()
		return
	var nm := deck_order_name
	_close_deck_order()
	_swap_deck_to(nm, pos)


## 把 nm 换到当前可见顺序的第 pos 位（1 起），与那一位置的卡组互换；
## 完整顺序写回存档（隐藏的卡组留在原位，与 _move_deck 同口径）。
func _swap_deck_to(nm: String, pos: int) -> void:
	var vis := _visible_deck_records()
	if pos < 1 or pos > vis.size():
		return
	var other := String((vis[pos - 1] as Dictionary).get("name", ""))
	if other == nm:
		_hint("位置未变化")
		return
	var idx := -1
	var jdx := -1
	for i in range(deck_records.size()):
		var n := String((deck_records[i] as Dictionary).get("name", ""))
		if n == nm:
			idx = i
		elif n == other:
			jdx = i
	if idx < 0 or jdx < 0:
		return
	var arr: Array = deck_records.duplicate()
	var tmp: Variant = arr[idx]
	arr[idx] = arr[jdx]
	arr[jdx] = tmp
	var names: Array = []
	for r in arr:
		names.append(String((r as Dictionary).get("name", "")))
	DeckStore.set_deck_order(names)
	deck_records = DeckStore.decks_for_all()
	_refresh_deck_list()
	_hint("「%s」已与「%s」互换位置（第 %d 位，已保存）" % [nm, other, pos])


func _delete_deck(nm: String) -> void:
	DeckStore.remove_all(nm)
	deck_records = DeckStore.decks_for_all()
	if selected_name == nm:
		selected_name = ""
		if not deck_records.is_empty():
			selected_name = String((deck_records[0] as Dictionary).get("name", ""))
		_ensure_selection_visible()
	_hint("已删除卡组：" + nm)
	_refresh_menu()


func _format_step(_delta: int) -> void:
	_set_format("wild" if format == "normal" else "normal")


func _set_format(f: String) -> void:
	var editing := editor != null and editor.visible
	format = f
	AppState.format = format
	_refresh_format_labels()
	if format == "normal" and not editing:
		# 含禁卡卡组只属于狂野模式：切回正常时自动改选一套合法卡组。
		var cur := _current_record()
		var dropped := not cur.is_empty() and _record_has_banned(cur)
		_ensure_selection_visible()
		if dropped:
			if selected_name != "":
				_hint("含禁卡卡组已移入狂野模式；正常模式已改选「%s」。" % selected_name)
			else:
				_hint("含禁卡卡组已移入狂野模式；当前没有正常模式可用的卡组。")
		else:
			_hint("规则模式：正常模式（标准禁卡生效）")
	else:
		if format == "normal":
			_hint("规则模式：正常模式（标准禁卡生效）")
		else:
			_hint("规则模式：狂野模式（无禁卡限制，含禁卡卡组可选）")
	_refresh_menu()
	if editing:
		_cards_row_limit = CARD_ROW_PAGE
		_refresh_editor()
	_refresh_menu_bg()


## 卡组是否含正常模式禁卡：主牌和「携带的 3 张战场」都要算。
## 正常模式据此把卡组移入狂野模式（列表隐藏），狂野模式不受限。
func _record_has_banned(rec: Dictionary) -> bool:
	return DeckStore.record_has_banned(bundle, rec, "normal")


## 当前模式可见的卡组：正常模式隐藏含禁卡卡组，狂野模式显示全部。
func _visible_deck_records() -> Array:
	return DeckStore.visible_decks(bundle, deck_records, format)


## 正常模式下若当前选中的是含禁卡卡组，改选第一套合法卡组（没有则清空）。
func _ensure_selection_visible() -> void:
	if format != "normal":
		return
	var vis := _visible_deck_records()
	for r in vis:
		if String((r as Dictionary).get("name", "")) == selected_name:
			return
	if vis.is_empty():
		selected_name = ""
	else:
		selected_name = String((vis[0] as Dictionary).get("name", ""))


func _refresh_menu_bg() -> void:
	queue_redraw()


func _set_mode(m: String) -> void:
	mode = m
	# 手动切回 AI / 热座 = 退出联机，避免残留的连接把对局按联网流程跑。
	if _net_role() != "":
		var mm := _netm_ref()
		if mm != null:
			mm.shutdown()
	elif _net_searching:
		var mm2 := _netm_ref()
		if mm2 != null:
			mm2.cancel_room_search()
		_net_searching = false
	_refresh_mode_buttons()
	_refresh_net_dialog()
	_net_update_wait_ui()


# ---------- 联机对战（面对面 / 同一 WiFi） ----------

func _netm_ref() -> Node:
	if _netm != null and is_instance_valid(_netm):
		return _netm
	_netm = get_node_or_null("/root/NetMatch")
	return _netm


func _net_role() -> String:
	var m := _netm_ref()
	return String(m.role) if m != null else ""


func _net_set_status(t: String) -> void:
	if net_status_label != null:
		net_status_label.text = t
	_hint(t)


func _open_net_dialog() -> void:
	if net_dialog == null:
		_build_net_dialog()
	net_dialog.visible = true
	net_dialog.move_to_front()
	_refresh_net_dialog()
	_net_update_wait_ui()


func _close_net_dialog() -> void:
	if net_dialog != null:
		net_dialog.visible = false


func _build_net_dialog() -> void:
	net_dialog = Control.new()
	net_dialog.set_anchors_preset(Control.PRESET_FULL_RECT)
	net_dialog.z_index = 97
	add_child(net_dialog)
	var bg := ColorRect.new()
	bg.color = Color(0.035, 0.052, 0.078, 0.88)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	net_dialog.add_child(bg)

	var pw := 700.0
	var ph := 580.0
	var panel := _panel((DESIGN_W - pw) * 0.5, (DESIGN_H - ph) * 0.5, pw, ph,
		C_GOLD, net_dialog, 22, true)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	panel.add_child(v)
	v.add_child(_label("联机对战 · 局域网 / 在线", 26, C_GOLD))
	v.add_child(_label(
		"同一 WiFi：一方「创建房间」拿到房号，另一方输入房号「加入」。\n"
		+ "跨公网：加入方直接输入专用服务器地址，例如 ws://1.2.3.4:28770\n"
		+ "（专用服务器使用你当前选中的卡组；局域网客机仍由房主决定）。\n"
		+ "两种方式都由权威端唯一结算，再把最新状态同步回来。",
		14, C_MUTED))

	var host_row := HBoxContainer.new()
	host_row.add_theme_constant_override("separation", 10)
	v.add_child(host_row)
	net_host_btn = _btn("创建房间", Callable(self, "_net_do_host"), 0, 46, true)
	net_host_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host_row.add_child(net_host_btn)

	var join_row := HBoxContainer.new()
	join_row.add_theme_constant_override("separation", 10)
	v.add_child(join_row)
	net_ip_edit = LineEdit.new()
	net_ip_edit.placeholder_text = "房号 482913 / IP / ws://服务器:28770"
	net_ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	net_ip_edit.custom_minimum_size = Vector2(0, DisplayFit.touch_target(46, 52))
	join_row.add_child(net_ip_edit)
	net_join_btn = _btn("加入房间", Callable(self, "_net_do_join"), 180, 46)
	join_row.add_child(net_join_btn)

	# 房号 / 等待状态单独放大，连上没连上一眼能看清。
	net_code_label = _label("", 30, C_GOLD)
	net_code_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	net_code_label.custom_minimum_size = Vector2(0, 40)
	v.add_child(net_code_label)

	net_wait_label = _label("", 18, C_TEXT)
	net_wait_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	net_wait_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	net_wait_label.custom_minimum_size = Vector2(0, 52)
	v.add_child(net_wait_label)

	net_status_label = _label("", 13, C_MUTED)
	net_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	net_status_label.custom_minimum_size = Vector2(0, 54)
	net_status_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	v.add_child(net_status_label)

	var tail := HBoxContainer.new()
	tail.add_theme_constant_override("separation", 10)
	v.add_child(tail)
	tail.add_child(_btn("关闭", Callable(self, "_close_net_dialog"), 140, 44))
	var go_btn := _btn("进入对战", Callable(self, "_net_enter_battle"), 0, 44, true)
	go_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tail.add_child(go_btn)
	net_dialog.visible = false


func _net_bind_signals(m: Node) -> void:
	if not m.peer_joined.is_connected(_on_net_peer_joined):
		m.peer_joined.connect(_on_net_peer_joined)
	if not m.peer_left.is_connected(_on_net_peer_left):
		m.peer_left.connect(_on_net_peer_left)
	if not m.net_error.is_connected(_on_net_error):
		m.net_error.connect(_on_net_error)
	if not m.room_found.is_connected(_on_net_room_found):
		m.room_found.connect(_on_net_room_found)
	if not m.room_search_failed.is_connected(_on_net_room_search_failed):
		m.room_search_failed.connect(_on_net_room_search_failed)


## 房号显示：6 位两段分开，隔着两米也读得出来。
func _net_fmt_code(code: String) -> String:
	var c := String(code).strip_edges().replace(" ", "")
	if c.length() == 6:
		return c.substr(0, 3) + " " + c.substr(3)
	return c


func _net_code_clean(text: String) -> String:
	return String(text).strip_edges().replace(" ", "").replace("-", "")


func _net_do_host() -> void:
	var m := _netm_ref()
	if m == null:
		_net_set_status("网络模块未加载（NetMatch 缺失）")
		return
	_net_bind_signals(m)
	m.cancel_room_search()
	_net_searching = false
	if not m.start_host():
		_net_set_status("开房失败：端口 %d 不可用（被占用 / 防火墙拦截）。" % int(m.port))
		_net_update_wait_ui("host_failed")
		return
	mode = "hotseat"
	AppState.mode = "hotseat"
	_refresh_mode_buttons()
	_refresh_net_dialog()
	_net_set_status("房间已开启 · 端口 %d · 本机 IP %s\n把房号 %s 告诉对方，对方输入即可加入。" % [
		int(m.port), String(m.local_ip()), _net_fmt_code(String(m.room_code))])
	_net_update_wait_ui()


func _net_do_join() -> void:
	var m := _netm_ref()
	if m == null:
		_net_set_status("网络模块未加载（NetMatch 缺失）")
		return
	_net_bind_signals(m)
	var r := _net_role()
	if r == "host":
		_net_set_status("你已经是房主（房号 %s），不能同时加入别的房间。" % _net_fmt_code(String(m.room_code)))
		return
	if r == "client":
		_net_set_status("已经加入房间了，直接点「进入对战」即可。")
		return
	var raw := _net_code_clean(net_ip_edit.text)
	if raw == "":
		_net_set_status("先输入房号（房主开房后显示），或输入专用服务器地址 ws://主机:28770。")
		return
	# 专用服务器：输入 ws:// / wss:// 地址，走 WebSocket（本机或公网）。
	if raw.begins_with("ws://") or raw.begins_with("wss://"):
		_net_searching = false
		if not m.start_client(raw, int(m.port), "ws"):
			_net_set_status("连接专用服务器失败：%s" % raw)
			return
		mode = "hotseat"
		AppState.mode = "hotseat"
		_refresh_mode_buttons()
		_refresh_net_dialog()
		_net_set_status("正在连接专用服务器 %s …\n连上后点「进入对战」。" % raw)
		return
	# 兼容旧用法：输入里带“.”就按 IP 直连（广播被防火墙拦时的后路）。
	if raw.contains("."):
		_net_searching = false
		if not m.start_client(raw):
			_net_set_status("连接失败：%s" % raw)
			return
		mode = "hotseat"
		AppState.mode = "hotseat"
		_refresh_mode_buttons()
		_refresh_net_dialog()
		_net_set_status("正在连接 %s:%d …\n连上后点「进入对战」（卡组与战场由房主决定）。" % [raw, int(m.port)])
		return
	if raw.length() != 6 or not raw.is_valid_int():
		_net_set_status("房号是 6 位数字（房主开房后显示），也可以直接填房主的 IP。")
		_net_update_wait_ui("search_failed")
		return
	if not m.search_room(raw):
		_net_set_status("搜索房间失败：本机 UDP 不可用，可改用 IP 直连。")
		_net_update_wait_ui("search_failed")
		return
	_net_searching = true
	_refresh_net_dialog()
	_net_update_wait_ui("searching")
	_net_set_status("正在同一 WiFi 下搜索房间 %s …\n（找不到就确认双方同一个 WiFi、房主已开房）" % _net_fmt_code(raw))


func _on_net_room_found(ip: String, p: int) -> void:
	var m := _netm_ref()
	if m == null or _net_role() != "":
		return
	_net_searching = false
	_net_update_wait_ui("connecting")
	_net_set_status("找到房主 %s · 正在连接…" % ip)
	if not m.start_client(ip, p):
		_net_set_status("连接房主失败：%s" % ip)
		_net_update_wait_ui("search_failed")
		return
	mode = "hotseat"
	AppState.mode = "hotseat"
	_refresh_mode_buttons()
	_refresh_net_dialog()


func _on_net_room_search_failed(code: String) -> void:
	_net_searching = false
	_refresh_net_dialog()
	_net_update_wait_ui("search_failed")
	_net_set_status("没找到房号 %s。确认：房号没错 / 双方同一个 WiFi / 房主已「创建房间」。"
		% _net_fmt_code(code))


func _on_net_peer_joined() -> void:
	var r := _net_role()
	if r == "client":
		_net_set_status("已连上房主 · 点「进入对战」开始。")
	elif r == "host":
		_net_set_status("对方已加入房间 · 点「进入对战」开局。")
	_refresh_mode_buttons()
	_refresh_net_dialog()
	_net_update_wait_ui()


func _on_net_peer_left() -> void:
	var r := _net_role()
	if r == "host":
		_net_set_status("对方已离开房间 · 房号仍然有效，等待重新加入。")
	elif r == "client":
		_net_set_status("与房主断开 · 回到开始页可重新输入房号加入。")
	_refresh_mode_buttons()
	_refresh_net_dialog()
	_net_update_wait_ui()


func _on_net_error(msg: String) -> void:
	_net_set_status(msg)
	_net_update_wait_ui("error")


## 大号的「房号 / 等谁」提示：state 只在没有连接时用（searching / search_failed …）。
func _net_update_wait_ui(state: String = "") -> void:
	if net_code_label == null or net_wait_label == null:
		return
	var m := _netm_ref()
	var r := _net_role()
	var code := String(m.room_code) if m != null else ""
	var joined: bool = m != null and bool(m.connected)
	if r == "host":
		net_code_label.text = "房间号   " + _net_fmt_code(code)
		if joined:
			net_wait_label.text = "对方已加入 ✓   点「进入对战」开局"
			net_wait_label.add_theme_color_override("font_color", C_GOLD)
		else:
			net_wait_label.text = "等待对方加入…   把上面的房号告诉对方"
			net_wait_label.add_theme_color_override("font_color", C_TEXT)
	elif r == "client":
		net_code_label.text = "房间号   " + _net_fmt_code(code)
		if joined:
			net_wait_label.text = "已连上房主 ✓   点「进入对战」进入对局"
			net_wait_label.add_theme_color_override("font_color", C_GOLD)
		else:
			net_wait_label.text = "正在连接房主…"
			net_wait_label.add_theme_color_override("font_color", C_TEXT)
	else:
		if state == "searching":
			net_code_label.text = "房间号   " + _net_fmt_code(code)
			net_wait_label.text = "正在同一 WiFi 下搜索房主…（最多 6 秒）"
			net_wait_label.add_theme_color_override("font_color", C_TEXT)
		elif state == "search_failed":
			net_code_label.text = ""
			net_wait_label.text = "没找到房间 · 检查房号 / 同一 WiFi / 房主是否已开房"
			net_wait_label.add_theme_color_override("font_color", Color(0.96, 0.56, 0.46))
		elif state == "connecting":
			net_code_label.text = "房间号   " + _net_fmt_code(code)
			net_wait_label.text = "找到房主，正在连接…"
			net_wait_label.add_theme_color_override("font_color", C_TEXT)
		else:
			net_code_label.text = ""
			net_wait_label.text = "创建房间后，对方输入这里的房号即可加入"
			net_wait_label.add_theme_color_override("font_color", C_MUTED)


func _refresh_net_dialog() -> void:
	if net_dialog == null:
		return
	var r := _net_role()
	if net_host_btn != null:
		net_host_btn.disabled = r != "" and r != "host"
	if net_join_btn != null:
		net_join_btn.disabled = r != "" and r != "client"
	if net_ip_edit != null:
		net_ip_edit.editable = (r == "" or r == "client") and not _net_searching


func _net_enter_battle() -> void:
	var r := _net_role()
	if r == "":
		_net_set_status("先「创建房间」或「加入房间」。")
		return
	_close_net_dialog()
	if r == "client":
		# 客机：不校验卡组、不跑战前准备——一切以房主推来的 bundle/setup 为准。
		AppState.mode = "hotseat"
		AppState.pregame_pending = false
		get_tree().change_scene_to_file("res://scenes/Battle.tscn")
		return
	# 房主：走正常开局（用大厅里选好的卡组/战场），进战斗后自动把数据推给客机。
	_start_pressed()


func _domain_label(d: String) -> String:
	var game: Dictionary = bundle.get("game", {})
	var palette: Dictionary = (game.get("meta", {}) as Dictionary).get("domain_palette", {})
	if palette.has(d):
		return String((palette[d] as Dictionary).get("name", d))
	return d


func _domain_color(d: String) -> Color:
	var game: Dictionary = bundle.get("game", {})
	var palette: Dictionary = (game.get("meta", {}) as Dictionary).get("domain_palette", {})
	if palette.has(d):
		var rgb: Array = (palette[d] as Dictionary).get("rgb", [0.7, 0.7, 0.7])
		if rgb.size() >= 3:
			return Color(float(rgb[0]), float(rgb[1]), float(rgb[2]))
	return C_MUTED


## 对手卡组候选：随机 + 当前模式可见的自建卡组名。
## 正常模式下含禁卡卡组不出现；切狂野后才可选。
func _opp_rebuild_candidates() -> void:
	var cur := ""
	if opp_idx >= 0 and opp_idx < opp_names.size():
		cur = String(opp_names[opp_idx])
	opp_names = ["随机"]
	for r in _visible_deck_records():
		opp_names.append(String((r as Dictionary).get("name", "")))
	if cur != "" and opp_names.has(cur):
		opp_idx = opp_names.find(cur)
	else:
		opp_idx = 0


func _opp_refresh_label() -> void:
	if opp_deck_label == null:
		return
	var nm := String(opp_names[opp_idx]) if opp_idx < opp_names.size() else "随机"
	# 段落标题已经写了「对手卡组」，这里只放卡组名——带前缀时「导入 · 腕豪」
	# 会在 284px 宽的右栏里被省略成「导入 · …」，玩家看不出选的是谁。
	opp_deck_label.text = nm
	opp_deck_label.tooltip_text = nm


## ‹ › 循环切换对手卡组。
func _opp_step(dir: int) -> void:
	if opp_names.is_empty():
		_opp_rebuild_candidates()
	var n := opp_names.size()
	opp_idx = int(posmod(opp_idx + dir, maxi(1, n)))
	_opp_refresh_label()
	_refresh_opp_ready()
	# 对手卡组变了 → 可用 AI 档位也要跟着变（不能保留该卡组没有的档）。
	_refresh_ai_ui()


## 开始时解析对手卡组：随机 = 从已有卡组里随机抽一套（不再按卡池一样一张现组）；
## 一套可用的都没有时才回落到空列表，让引擎按卡池预构筑。
func _resolve_opp_deck() -> void:
	var nm := String(opp_names[opp_idx]) if opp_idx < opp_names.size() else ""
	if nm == "" or nm == "随机":
		var pool: Array = []
		for r in _visible_deck_records():
			var rd: Dictionary = r
			if not (rd.get("deck", []) as Array).is_empty():
				pool.append(rd)
		# 随机对手优先抽「有 AI 偏好档训练成果」的卡组；没有则退回全池。
		# 用偏好档而不是当前生效档：当前档可能只是因为上一套对手不可用才临时回落。
		var mk := _desired_ai_tier()
		if mk in ["guard", "ppo"]:
			var trained: Array = []
			for rd2 in pool:
				var sig := _record_signature(rd2 as Dictionary)
				if sig != "" and DeckModelStore.has_model(mk, format, sig):
					trained.append(rd2)
			if not trained.is_empty():
				pool = trained
		if pool.is_empty():
			_clear_opp_deck()
			return
		_apply_opp_record(pool[randi() % pool.size()])
		return
	for r in _visible_deck_records():
		var rd: Dictionary = r
		if String(rd.get("name", "")) == nm:
			_apply_opp_record(rd)
			return
	_clear_opp_deck()


## 把一条卡组记录整体套到对手 side；记录里没有主牌时回落到卡池预构筑。
func _apply_opp_record(rd: Dictionary) -> void:
	var d: Array = (rd.get("deck", []) as Array).duplicate()
	if d.is_empty():
		_clear_opp_deck()
		return
	AppState.opp_deck = d
	AppState.opp_runes = DeckStore.auto_runes(bundle, d, _record_legend_id(rd))
	AppState.opp_battlefields = _record_battlefields(rd)
	AppState.opp_sideboard = (rd.get("sideboard", []) as Array).duplicate()
	AppState.opp_neeko_legends = (rd.get("neeko_legends", []) as Array).duplicate()
	AppState.opp_deck_name = String(rd.get("name", ""))
	var olid := _record_legend_id(rd)
	AppState.opp_legend = String(DeckStore.legend_by_id(bundle, olid).get("name", ""))
	AppState.opp_legend_id = olid
	AppState.opp_hero_id = String(rd.get("hero", ""))
	AppState.opp_legend_effect = String(DeckStore.legend_by_id(bundle, olid).get("effect_id", ""))


func _clear_opp_deck() -> void:
	AppState.opp_deck = []
	AppState.opp_runes = []
	AppState.opp_battlefields = []
	AppState.opp_sideboard = []
	AppState.opp_neeko_legends = []
	AppState.opp_deck_name = ""
	AppState.opp_legend = ""
	AppState.opp_legend_id = ""
	AppState.opp_hero_id = ""
	AppState.opp_legend_effect = ""


## 安卓返回键：主界面直接退出应用。
func request_back() -> void:
	get_tree().quit()


func _continue_save() -> void:
	var data: Dictionary = BattleSave.load_save()
	if data.is_empty():
		_hint("存档不可用或版本不匹配")
		return
	AppState.pending_battle_save = data
	get_tree().change_scene_to_file("res://scenes/Battle.tscn")


func _start_pressed() -> void:
	BattleSave.clear()
	var rec := _current_record()
	var lid := _record_legend_id(rec)
	# 旧存档若带了不符合「同名英雄」约束的英雄槽，开局回落到传奇默认同名英雄。
	var rec_hero := String(rec.get("hero", ""))
	if not DeckStore.hero_is_legal(bundle, rec_hero, lid):
		rec_hero = ""
	var errs := DeckStore.validate_for(bundle, rec.get("deck", []), rec.get("runes", []), lid,
		bool(rec.get("allow_hero", false)), format, rec_hero)
	errs += DeckStore.validate_battlefields(bundle, rec.get("battlefields", []), format)
	if format == "normal" and _record_has_banned(rec):
		format = "wild"
		AppState.format = format
		_refresh_format_labels()
		_hint("该卡组含正常模式禁卡，无法作为正常构筑 → 已自动切换为狂野模式。")
		errs = DeckStore.validate_for(bundle, rec.get("deck", []), rec.get("runes", []), lid,
			bool(rec.get("allow_hero", false)), format, rec_hero)
	if not errs.is_empty():
		_hint("卡组不可用：" + String(errs[0]))
		return
	_resolve_opp_deck()
	# 随机对手在开局才确定：按偏好档生效，偏好档拿不到才落到最高可用档。
	if mode == "AI":
		var want := _desired_ai_tier()
		if want != AppState.ai_strength:
			AppState.ai_strength = want
			AppState.save_settings()
		_ai_effective = want
	AppState.format = format
	AppState.pool_id = DeckStore.ALL_POOL
	AppState.mode = mode
	AppState.use_custom = true
	AppState.deck = (rec.get("deck", []) as Array).duplicate()
	AppState.sideboard = (rec.get("sideboard", []) as Array).duplicate()
	AppState.neeko_legends = (rec.get("neeko_legends", []) as Array).duplicate()
	AppState.runes = (rec.get("runes", []) as Array).duplicate(true)
	AppState.battlefields = _record_battlefields(rec)
	AppState.deck_name = String(rec.get("name", ""))
	AppState.legend_id = lid
	AppState.hero_id = rec_hero
	AppState.deck_pool_id = DeckStore.ALL_POOL
	# 开局先走战前准备（选战场 / 定先后手），确认后才真正开打
	AppState.pregame_pending = true
	AppState.skip_pregame = false
	get_tree().change_scene_to_file("res://scenes/Battle.tscn")


# ---------- 传奇选择 ----------

func _build_legend_picker() -> void:
	legend_pick = Control.new()
	legend_pick.set_anchors_preset(Control.PRESET_FULL_RECT)
	legend_pick.visible = false
	legend_pick.z_index = 94  # 「新建卡组」的传奇选择层：必须压过选择卡组抽屉（80）
	add_child(legend_pick)
	var bg := ColorRect.new()
	bg.color = Color(0.075, 0.128, 0.215, 0.992)
	bg.position = Vector2.ZERO
	bg.size = Vector2(DESIGN_W, DESIGN_H)
	legend_pick.add_child(bg)
	_register_full_bg(bg)

	legend_pick_title = _label("选择传奇", 32, C_GOLD)
	legend_pick_title.position = Vector2(60, 38)
	legend_pick_title.size = Vector2(720, 44)
	legend_pick.add_child(legend_pick_title)
	legend_pick_sub = _label("新建卡组的第一步：先定传奇。全卡池卡牌可以混用，只按该传奇的两色领域身份筛选。", 16, C_MUTED)
	legend_pick_sub.position = Vector2(62, 92)
	legend_pick_sub.size = Vector2(1040, 26)
	legend_pick_sub.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	legend_pick.add_child(legend_pick_sub)
	legend_search = LineEdit.new()
	legend_search.position = Vector2(1130, 40)
	legend_search.size = Vector2(320, 44)
	legend_search.placeholder_text = "搜索传奇…"
	legend_search.add_theme_font_size_override("font_size", DisplayFit.ui_font(16))
	legend_search.text_changed.connect(_on_legend_search_changed)
	legend_pick.add_child(legend_search)
	var cancel := _btn("取消", Callable(self, "_close_legend_picker"), 100, 44)
	cancel.position = Vector2(DESIGN_W - 170, 38)
	legend_pick.add_child(cancel)

	var lpanel := _panel(60, 136, 1480, 790, C_GOLD, legend_pick, 18, true)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 8)
	lpanel.add_child(lv)
	var lscroll := ScrollContainer.new()
	lscroll.custom_minimum_size = Vector2(1452, 772)
	lscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lv.add_child(lscroll)
	legend_pick_box = GridContainer.new()
	legend_pick_box.columns = 2
	legend_pick_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	legend_pick_box.add_theme_constant_override("h_separation", 12)
	legend_pick_box.add_theme_constant_override("v_separation", 12)
	lscroll.add_child(legend_pick_box)

	legend_pick_hint = _label("", 12, C_BAD)
	legend_pick_hint.position = Vector2(62, 944)
	legend_pick_hint.size = Vector2(1440, 24)
	legend_pick.add_child(legend_pick_hint)


func _show_legend_picker(mode: String = "deck") -> void:
	if legend_pick == null:
		return
	legend_pick_mode = mode
	if legend_pick_title != null:
		legend_pick_title.text = "选择传奇" if mode == "deck" else "选择妮蔻候选传奇"
	if legend_pick_sub != null:
		legend_pick_sub.text = "新建卡组的第一步：先定传奇。全卡池卡牌可以混用，只按该传奇的两色领域身份筛选。" \
			if mode == "deck" else \
			"妮蔻：如果你的卡组包含妮蔻，则在起始传奇之外选择最多三名不同的传奇。"
	legend_search_txt = ""
	if legend_search != null:
		legend_search.text = ""
	_refresh_legend_picker()
	legend_pick.visible = true


func _on_legend_search_changed(txt: String) -> void:
	legend_search_txt = txt
	_refresh_legend_picker()


func _close_legend_picker() -> void:
	if legend_pick != null:
		legend_pick.visible = false
	legend_pick_mode = "deck"


func _refresh_legend_picker() -> void:
	for ch in legend_pick_box.get_children():
		legend_pick_box.remove_child(ch)
		ch.queue_free()
	var list := DeckStore.legends(bundle)
	if list.is_empty():
		var empty := _label("当前没有可构筑的传奇（卡牌数据尚未实装对应颜色）。", 13, C_DIM)
		empty.custom_minimum_size = Vector2(0, 40)
		legend_pick_box.add_child(empty)
		legend_pick_hint.text = "没有可用传奇"
		legend_pick_hint.add_theme_color_override("font_color", C_BAD)
		_wheelify_scrolls()
		return
	var q := legend_search_txt.strip_edges().to_lower()
	var q_ids: Array = DeckStore.name_candidates(q) if q != "" else []
	var shown := 0
	var own_lg_name := String(DeckStore.legend_by_id(bundle, edit_legend_id).get("name", ""))
	for lg in list:
		var c := lg as Dictionary
		if legend_pick_mode == "neeko":
			var nk_lid := String(c.get("id", ""))
			var nk_name := String(c.get("name", ""))
			# 「在起始传奇之外」且「不同」指卡牌名称各不相同。
			if nk_lid == edit_legend_id or nk_name == own_lg_name:
				continue
			var nk_dup := false
			for sid in edit_neeko_legends:
				var scid := String(sid)
				if scid == nk_lid \
						or String(DeckStore.legend_by_id(bundle, scid).get("name", "")) == nk_name:
					nk_dup = true
					break
			if nk_dup:
				continue
		if q != "":
			var hay := String(c.get("name", "")) + " " + String(c.get("code", "")) \
				+ " " + String(c.get("set", "")) + " " + String(c.get("set_name", "")) \
				+ " " + " ".join(c.get("domain_labels", []) as Array)
			if hay.to_lower().find(q) < 0 and not q_ids.has(String(c.get("id", ""))):
				continue
		legend_pick_box.add_child(_make_legend_row(c))
		shown += 1
	if shown == 0:
		var nomatch := _label("没有匹配的传奇，换个关键词试试。", 13, C_DIM)
		nomatch.custom_minimum_size = Vector2(0, 40)
		legend_pick_box.add_child(nomatch)
	if legend_pick_mode == "neeko":
		legend_pick_hint.text = "妮蔻候选 %d/3 · 起始传奇与已选传奇不可重复（按卡名）· 当前显示 %d 个" % [
			edit_neeko_legends.size(), shown]
	else:
		legend_pick_hint.text = "全卡池可构筑传奇 %d 个 · 当前显示 %d 个 · 卡牌可全卡池混用" % [
			list.size(), shown]
	legend_pick_hint.add_theme_color_override("font_color", C_MUTED)
	_wheelify_scrolls()


func _make_legend_row(lg: Dictionary) -> Control:
	var lid := String(lg.get("id", ""))
	var alts: Array = lg.get("alts", [])
	var shown := String(legend_print.get(lid, lid))
	var row := PanelContainer.new()
	row.custom_minimum_size = Vector2(0, 132)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_stylebox_override("panel", _sb(Color(0.055, 0.098, 0.165, 0.86), C_EDGE))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	row.add_child(h)

	var img := TextureRect.new()
	img.custom_minimum_size = Vector2(76, 110)
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	img.texture = _tex(shown)
	h.add_child(img)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.add_theme_constant_override("separation", 5)
	h.add_child(col)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	col.add_child(top)
	var lname := String(lg.get("name", "?"))
	var lsub := String(lg.get("subtitle", ""))
	if lsub != "" and lname.find(lsub) < 0:
		lname += "，" + lsub
	top.add_child(_label(lname, 23, C_GOLD))
	var shown_set := DeckStore.set_of(bundle, shown)
	var set_tag := _label(shown_set if shown_set != "" else String(lg.get("set", "")), 13, C_DIM)
	set_tag.custom_minimum_size = Vector2(40, 24)
	set_tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	top.add_child(set_tag)
	if bool(lg.get("default", false)):
		var tag := _label("默认", 13, C_MUTED)
		tag.custom_minimum_size = Vector2(40, 24)
		tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		top.add_child(tag)
	var drow := HBoxContainer.new()
	drow.add_theme_constant_override("separation", 10)
	col.add_child(drow)
	var doms: Array = lg.get("domains", [])
	var labels: Array = lg.get("domain_labels", doms)
	for i in range(doms.size()):
		var dd := String(doms[i])
		var dl := String(labels[i]) if i < labels.size() else dd
		var dot := _label("●", 14, _domain_color(dd))
		dot.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		drow.add_child(dot)
		drow.add_child(_label(dl, 15, C_TEXT))
	var desc := String(lg.get("description", "")).strip_edges()
	if desc == "":
		desc = "（该传奇没有额外说明文本）"
	row.tooltip_text = UiText.wrap_tip(desc)
	# 描述固定占两行：装在一个定高 + 裁剪的壳里。
	# auto-wrap 的 Label 最小高度是按"当前宽度"算出来的，GridContainer 先量高再分宽 →
	# 长描述会量少一行，文字就溢出到下一张卡上（旧版那块鬼影就是它）。
	var desc_box := Control.new()
	desc_box.custom_minimum_size = Vector2(0, 40)
	desc_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desc_box.clip_contents = true
	var desc_l := _label(desc, 14, C_MUTED)
	desc_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_l.max_lines_visible = 2
	desc_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	desc_l.set_anchors_preset(Control.PRESET_FULL_RECT)
	desc_box.add_child(desc_l)
	col.add_child(desc_box)

	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(170, 0)
	right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	right.add_theme_constant_override("separation", 10)
	h.add_child(right)
	var impl := String(lg.get("impl", ""))
	var impl_l := _label(impl, 13, C_OK if impl.find("已实装") >= 0 else C_DIM)
	impl_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(impl_l)
	if alts.size() > 1:
		var raw := DeckStore.full_card_by_id(bundle, shown)
		var pcode := String(raw.get("public_code", ""))
		var idx := maxi(0, alts.find(shown)) + 1
		var pr := _label("印刷 %d/%d · %s" % [idx, alts.size(), pcode], 12, C_MUTED)
		pr.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		right.add_child(pr)
		var cyc := _btn("⟳ 切换异画", Callable(self, "_cycle_legend_row").bind(lid, alts),
			170, 34)
		cyc.tooltip_text = "在同一传奇的其它印刷（异画 / 超编 / 重印）间循环"
		right.add_child(cyc)
	right.add_child(_btn("选为妮蔻候选" if legend_pick_mode == "neeko" else "选择此传奇",
		Callable(self, "_pick_legend").bind(shown), 170, 48, true))
	return row


## 传奇选择行：在同一印刷族里换一版展示，选择时用当前展示的 id。
func _cycle_legend_row(lid: String, alts: Array) -> void:
	if alts.size() < 2:
		return
	var cur := String(legend_print.get(lid, lid))
	var idx := alts.find(cur)
	if idx < 0:
		idx = 0
	legend_print[lid] = String(alts[(idx + 1) % alts.size()])
	_refresh_legend_picker()


## 选完传奇后再开编辑器：默认传奇沿用预构筑，其他传奇按身份生成一套
## 可立即开打的基础卡组（玩家随后可自由增删）。
func _pick_legend(lid: String) -> void:
	if legend_pick_mode == "neeko":
		if edit_neeko_legends.size() >= 3:
			edit_hint.text = "妮蔻候选最多 3 名，请先移除一名。"
			return
		if not edit_neeko_legends.has(lid):
			edit_neeko_legends.append(lid)
		_close_legend_picker()
		_refresh_editor()
		edit_hint.text = "已加入妮蔻候选：「%s」" % DeckStore.card_name(bundle, lid)
		return
	_close_legend_picker()
	var lg := DeckStore.legend_by_id(bundle, lid)
	if lg.is_empty():
		_hint("无法读取传奇数据，请重试。")
		return
	var rec: Dictionary
	var nm := DeckStore.new_deck_name(DeckStore.ALL_POOL)
	var deck := DeckStore.auto_deck(bundle, lid, format)
	rec = {
		"name": nm,
		"legend": lid,
		# 新建卡组先放默认同名英雄；之后可在编辑器英雄区换成同名的其它印刷。
		"hero": String(DeckStore.hero_for_deck(bundle, lid, "").get("id", "")),
		"deck": deck,
		"runes": DeckStore.auto_runes(bundle, deck, lid),
		"battlefields": DeckStore.default_battlefields(bundle, 3, format),
		"sideboard": [],
	}
	_open_editor(rec, true, "")
	var parts: Array = []
	for d in (lg.get("domains", []) as Array):
		parts.append(_domain_label(String(d)))
	edit_hint.text = "已按传奇「%s」（%s）建立新卡组，主牌 %d/%d 为基础自动构筑，可自由调整。" % [
		String(lg.get("name", "?")), " + ".join(parts), (rec.get("deck", []) as Array).size(),
		DeckStore.deck_size(bundle)]


# ---------- 卡组编辑器 ----------

func _build_editor() -> void:
	editor = Control.new()
	editor.set_anchors_preset(Control.PRESET_FULL_RECT)
	editor.visible = false
	editor.z_index = 92  # 编辑器也要压过选择卡组抽屉（80）：从抽屉列表点「编辑」直达
	add_child(editor)
	var bg := ColorRect.new()
	bg.color = Color(0.085, 0.14, 0.23, 1.0)
	bg.position = Vector2.ZERO
	bg.size = Vector2(DESIGN_W, DESIGN_H)
	editor.add_child(bg)
	_register_full_bg(bg)

	edit_title = _label("编辑卡组", 28, C_GOLD)
	edit_title.position = Vector2(201, 18)
	edit_title.size = Vector2(540, 44)
	edit_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	editor.add_child(edit_title)
	edit_name_edit = LineEdit.new()
	edit_name_edit.position = Vector2(760, 16)
	edit_name_edit.size = Vector2(320, 48)
	edit_name_edit.placeholder_text = "卡组名称"
	edit_name_edit.add_theme_font_size_override("font_size", DisplayFit.ui_font(16))
	editor.add_child(edit_name_edit)
	edit_count_label = _label("", 20, C_TEXT)
	edit_count_label.position = Vector2(1100, 26)
	edit_count_label.size = Vector2(300, 30)
	editor.add_child(edit_count_label)
	var save_btn := _btn("保存卡组", Callable(self, "_save_edit"), 160, 48, true)
	save_btn.position = Vector2(DESIGN_W - 320, 16)
	editor.add_child(save_btn)
	var cancel_btn := _btn("返回", Callable(self, "_close_editor"), 110, 48)
	cancel_btn.position = Vector2(DESIGN_W - 150, 16)
	editor.add_child(cancel_btn)

	# 筛选行
	var frow := HBoxContainer.new()
	frow.position = Vector2(201, 72)
	frow.size = Vector2(1100, 44)
	frow.add_theme_constant_override("separation", 10)
	editor.add_child(frow)
	for spec in [["全部", "all"], ["单位", "Unit"], ["法术", "Spell"], ["装备", "Gear"], ["已选", "in_deck"]]:
		var key := String(spec[1])
		var b := _btn(String(spec[0]), Callable(self, "_set_filter").bind(key), 84, 44)
		filter_btns[key] = b
		frow.add_child(b)
	edit_search = LineEdit.new()
	edit_search.custom_minimum_size = Vector2(320, 44)
	edit_search.placeholder_text = "搜索卡名…"
	edit_search.add_theme_font_size_override("font_size", DisplayFit.ui_font(16))
	edit_search.text_changed.connect(_on_search_changed)
	frow.add_child(edit_search)

	# 左：可用卡牌
	var lpanel := _panel(201, 120, 1010, 900, C_EDGE, editor)
	var lv := VBoxContainer.new()
	lpanel.add_child(lv)
	lv.add_child(_label("可用卡牌 · 全卡池混用，仅按传奇的两色领域筛选 · 同名最多 3 张", 14, C_MUTED))
	# 卡池分页/分帧加载时给个明确提示，别让列表看起来像没响应。
	edit_cards_loading = _label("", 14, C_GOLD)
	edit_cards_loading.visible = false
	lv.add_child(edit_cards_loading)
	var lscroll := ScrollContainer.new()
	# 别写死尺寸：面板内衬一变（44→18）写死的 984×840 就会顶出面板。
	lscroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lv.add_child(lscroll)
	_slim_scrollbar(lscroll)
	edit_scroll = lscroll
	edit_cards_box = GridContainer.new()
	edit_cards_box.columns = 1
	edit_cards_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit_cards_box.add_theme_constant_override("h_separation", 16)
	edit_cards_box.add_theme_constant_override("v_separation", 18)
	lscroll.add_child(edit_cards_box)

	# 右：统计 + 符文
	var rpanel := _panel(1221, 120, 498, 900, C_EDGE, editor)
	# 拖放目标：卡池卡拖进来加入主牌；备牌行拖进来移回主牌
	var sb_can_drop := func(_p: Vector2, data: Variant) -> bool:
		var t: String = String(data.get("type", "")) if typeof(data) == TYPE_DICTIONARY else ""
		return t == "pool_card" or t == "side_card"
	var sb_do_drop := func(_p: Vector2, data: Variant) -> void:
		_editor_drop_main(data)
	rpanel.set_drag_forwarding(Callable(), sb_can_drop, sb_do_drop)
	# 英雄区加入后右栏内容变高，套一层滚动容器避免底部按钮 / 校验文案被裁掉。
	var rscroll := ScrollContainer.new()
	rscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rpanel.add_child(rscroll)
	_slim_scrollbar(rscroll)
	var rv := VBoxContainer.new()
	rv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rv.add_theme_constant_override("separation", 12)
	rscroll.add_child(rv)
	# ---- 英雄区 1/1：独立专用位，只能选与传奇对应的同名英雄 ----
	rv.add_child(_label("英雄区 1/1 · 只能选同名英雄", 20, C_GOLD))
	edit_hero_box = VBoxContainer.new()
	edit_hero_box.add_theme_constant_override("separation", 4)
	rv.add_child(edit_hero_box)
	rv.add_child(HSeparator.new())
	# ---- 妮蔻（FAQ 2）：起始传奇之外最多 3 名候选传奇 ----
	rv.add_child(_label("妮蔻候选传奇（最多 3 名）", 20, C_GOLD))
	var nk_note := _label("主牌包含妮蔻（RAD-167）时生效：起始传奇之外，按卡名最多选择三名不同传奇。", 14, C_DIM)
	nk_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rv.add_child(nk_note)
	edit_neeko_box = VBoxContainer.new()
	edit_neeko_box.add_theme_constant_override("separation", 4)
	rv.add_child(edit_neeko_box)
	rv.add_child(_btn("添加妮蔻候选传奇", Callable(self, "_show_neeko_legend_picker"), 260, 40))
	rv.add_child(HSeparator.new())
	rv.add_child(_label("卡组概览", 22, C_GOLD))
	edit_legend_label = _label("", 15, C_MUTED)
	edit_legend_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rv.add_child(edit_legend_label)
	edit_stat_label = _label("", 16, C_TEXT)
	edit_stat_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rv.add_child(edit_stat_label)
	rv.add_child(_label("战场（携带 3 张）", 18, C_TEXT))
	edit_bf_box = VBoxContainer.new()
	edit_bf_box.add_theme_constant_override("separation", 4)
	rv.add_child(edit_bf_box)
	rv.add_child(HSeparator.new())
	rv.add_child(_label("符文牌堆（共 12 张）", 18, C_TEXT))
	edit_rune_total = _label("", 15, C_MUTED)
	rv.add_child(edit_rune_total)
	rune_box = VBoxContainer.new()
	rune_box.add_theme_constant_override("separation", 4)
	rv.add_child(rune_box)
	rv.add_child(HSeparator.new())
	var sb_head := HBoxContainer.new()
	rv.add_child(sb_head)
	edit_side_label = _label("", 14, C_GOLD)
	sb_head.add_child(edit_side_label)
	sb_head.add_child(_label("点卡池行的「备」加入", 14, C_DIM))
	edit_side_box = VBoxContainer.new()
	edit_side_box.add_theme_constant_override("separation", 4)
	rv.add_child(edit_side_box)
	var side_can_drop := func(_p: Vector2, data: Variant) -> bool:
		return typeof(data) == TYPE_DICTIONARY and String(data.get("type", "")) == "pool_card"
	var side_do_drop := func(_p: Vector2, data: Variant) -> void:
		_editor_drop_side(data)
	edit_side_box.set_drag_forwarding(Callable(), side_can_drop, side_do_drop)
	rv.add_child(_btn("按卡组符能自动分配", Callable(self, "_auto_runes"), 260, 44))
	rv.add_child(HSeparator.new())
	rv.add_child(_btn("自动补齐主牌到 39 张", Callable(self, "_auto_fill_deck"), 260, 44))
	rv.add_child(_btn("清空主牌", Callable(self, "_clear_deck"), 180, 42, false, "", "danger"))
	rv.add_child(HSeparator.new())
	edit_err_label = _label("", 15, C_BAD)
	edit_err_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rv.add_child(edit_err_label)
	edit_hint = _label("", 15, C_MUTED)
	edit_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rv.add_child(edit_hint)


# ---------- 英雄区 UI ----------

## 更换英雄弹层：只列出当前传奇的同名英雄（不同系列 / 异画 / 印刷），
## 别的英雄根本不出现在列表里，从交互上就杜绝「选错英雄」。
func _build_hero_picker() -> void:
	hero_pick = Control.new()
	hero_pick.set_anchors_preset(Control.PRESET_FULL_RECT)
	hero_pick.visible = false
	hero_pick.z_index = 96  # 压过编辑器 92 / 传奇选择层 94 / 导入层 94
	add_child(hero_pick)
	var bg := ColorRect.new()
	bg.color = Color(0.045, 0.085, 0.16, 0.95)
	bg.position = Vector2.ZERO
	bg.size = Vector2(DESIGN_W, DESIGN_H)
	hero_pick.add_child(bg)
	_register_full_bg(bg)

	hero_pick_title = _label("更换英雄", 34, C_GOLD)
	hero_pick_title.position = Vector2(380, 38)
	hero_pick_title.size = Vector2(900, 44)
	hero_pick.add_child(hero_pick_title)
	var sub := _label("英雄区是独立 1 张专用位，只能放与当前传奇对应的同名英雄；不占 39 张主牌。", 18, C_MUTED)
	sub.position = Vector2(382, 92)
	sub.size = Vector2(1080, 26)
	hero_pick.add_child(sub)
	var cancel := _btn("返回编辑器", Callable(self, "_close_hero_picker"), 140, 44)
	cancel.position = Vector2(1400, 38)
	hero_pick.add_child(cancel)

	var p := _panel(380, 136, 1160, 790, C_GOLD, hero_pick, 18, true)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(1132, 770)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	p.add_child(sc)
	hero_pick_box = GridContainer.new()
	hero_pick_box.columns = 2
	hero_pick_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hero_pick_box.add_theme_constant_override("h_separation", 16)
	hero_pick_box.add_theme_constant_override("v_separation", 16)
	sc.add_child(hero_pick_box)

	hero_pick_hint = _label("", 16, C_MUTED)
	hero_pick_hint.position = Vector2(382, 944)
	hero_pick_hint.size = Vector2(1150, 26)
	hero_pick.add_child(hero_pick_hint)


func _show_hero_picker() -> void:
	if hero_pick == null:
		return
	_refresh_hero_picker()
	hero_pick.visible = true


func _close_hero_picker() -> void:
	if hero_pick != null:
		hero_pick.visible = false


func _refresh_hero_picker() -> void:
	if hero_pick_box == null:
		return
	for ch in hero_pick_box.get_children():
		hero_pick_box.remove_child(ch)
		ch.queue_free()
	var lg := DeckStore.legend_by_id(bundle, edit_legend_id)
	var cands := DeckStore.hero_candidates(bundle, edit_legend_id)
	var hero := DeckStore.hero_for_deck(bundle, edit_legend_id, edit_hero_id)
	hero_pick_title.text = "英雄区 · 传奇「%s」" % String(lg.get("name", "?"))
	hero_pick_hint.text = "只能选同名英雄「%s」：共 %d 张可选（不同系列 / 异画 / 印刷），其它英雄不可进英雄区。" % [
		String(hero.get("name", "?")), cands.size()]
	if cands.is_empty():
		hero_pick_box.add_child(_label("该传奇没有同名英雄候选，请使用默认英雄。", 14, C_BAD))
		_wheelify_scrolls()
		return
	for c in cands:
		hero_pick_box.add_child(_make_hero_row(c as Dictionary))
	_wheelify_scrolls()


func _make_hero_row(cd: Dictionary) -> Control:
	var cid := String(cd.get("id", ""))
	var selected := cid == edit_hero_id
	var row := PanelContainer.new()
	row.custom_minimum_size = Vector2(0, 172)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_stylebox_override("panel",
		_sb(Color(0.075, 0.135, 0.225, 0.94), C_GOLD if selected else C_EDGE, 1, 10))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 18)
	row.add_child(h)

	var img := TextureRect.new()
	img.custom_minimum_size = Vector2(92, 132)
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	img.texture = _tex(cid)
	h.add_child(img)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 7)
	h.add_child(col)
	var full := String(cd.get("name_full", ""))
	col.add_child(_label(full if full != "" else String(cd.get("name", "?")),
		22, C_GOLD if selected else C_TEXT))
	var meta: Array = []
	for k in ["set_name", "code", "subtitle"]:
		var v := String(cd.get(k, ""))
		if v != "":
			meta.append(v)
	col.add_child(_label(" · ".join(meta), 14, C_MUTED))
	col.add_child(_label("费用 %d · 战力 %d · %s" % [
		int(cd.get("energy", 0)), int(cd.get("might", 0)),
		" / ".join(cd.get("domains", []) as Array)], 14, C_TEXT))
	var pick := _btn("当前英雄" if selected else "选用",
		Callable(self, "_pick_hero").bind(cid), 130, 42, not selected)
	pick.disabled = selected
	col.add_child(pick)
	return row


func _pick_hero(cid: String) -> void:
	if not DeckStore.hero_is_legal(bundle, cid, edit_legend_id):
		edit_hint.text = DeckStore.hero_error(bundle, cid, edit_legend_id)
		return
	edit_hero_id = cid
	_close_hero_picker()
	_refresh_editor()
	edit_hint.text = "英雄区已设为「%s」（同名英雄，不占主牌）。" % DeckStore.card_name(bundle, cid)


## 编辑器右栏英雄区：当前英雄缩略图 + 双名 + 更换入口 + 约束说明。
func _refresh_hero_zone() -> void:
	if edit_hero_box == null:
		return
	for ch in edit_hero_box.get_children():
		edit_hero_box.remove_child(ch)
		ch.queue_free()
	var hero := DeckStore.hero_for_deck(bundle, edit_legend_id, edit_hero_id)
	var cands := DeckStore.hero_candidates(bundle, edit_legend_id)
	var lg := DeckStore.legend_by_id(bundle, edit_legend_id)
	var cid := String(hero.get("id", ""))
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel",
		_sb(Color(0.055, 0.098, 0.165, 0.92), C_GOLD, 1, 9))
	edit_hero_box.add_child(frame)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	frame.add_child(row)
	var img := TextureRect.new()
	img.custom_minimum_size = Vector2(80, 112)
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	img.texture = _tex(cid)
	row.add_child(img)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 6)
	row.add_child(col)
	var full := String(hero.get("name_full", ""))
	col.add_child(_label("1× " + (full if full != "" else String(hero.get("name", "?"))),
		19, C_TEXT))
	var meta: Array = []
	for k in ["set_name", "code"]:
		var v := String(hero.get(k, ""))
		if v != "":
			meta.append(v)
	col.add_child(_label(" · ".join(meta), 14, C_MUTED))
	var acts := HBoxContainer.new()
	acts.add_theme_constant_override("separation", 6)
	col.add_child(acts)
	acts.add_child(_btn("更换同名英雄", Callable(self, "_show_hero_picker"), 200, 40))
	if cands.size() > 1:
		var cyc := _btn("", Callable(self, "_cycle_hero_zone"), 44, 40, false, "cycle")
		cyc.tooltip_text = "切换英雄异画（同一张卡的其它印刷）"
		acts.add_child(cyc)
	var note := _label("与传奇「%s」对应 · 同名英雄共 %d 张可选 · 独立槽位不占主牌" % [
		String(lg.get("name", "?")), cands.size()], 14, C_DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	edit_hero_box.add_child(note)


## 编辑器英雄区：在同名英雄候选（同一张卡的其它印刷）里循环切换。
func _cycle_hero_zone() -> void:
	var cur := String(DeckStore.hero_for_deck(bundle, edit_legend_id,
		edit_hero_id).get("id", ""))
	var legal := {}
	for h in DeckStore.hero_candidates(bundle, edit_legend_id):
		legal[String((h as Dictionary).get("id", ""))] = true
	# 只在同印刷族内循环（不跨副标题）
	var ids: Array = []
	for id in DeckStore.print_group(bundle, cur):
		var a := String(id)
		if legal.has(a):
			ids.append(a)
	ids.sort()
	if ids.size() < 2:
		return
	var idx := ids.find(cur)
	if idx < 0:
		idx = 0
	edit_hero_id = String(ids[(idx + 1) % ids.size()])
	_refresh_hero_zone()
	edit_hint.text = "英雄区已切换为异画 %s" % edit_hero_id.to_upper()


func _show_neeko_legend_picker() -> void:
	if edit_neeko_legends.size() >= 3:
		edit_hint.text = "妮蔻候选最多 3 名，请先移除一名。"
		return
	_show_legend_picker("neeko")


## 编辑器右栏：已勾选的妮蔻候选传奇（可逐个移除）。
func _refresh_neeko_zone() -> void:
	if edit_neeko_box == null:
		return
	for ch in edit_neeko_box.get_children():
		edit_neeko_box.remove_child(ch)
		ch.queue_free()
	var has_neeko := edit_deck.has("rad-167-167")
	if edit_neeko_legends.is_empty():
		edit_neeko_box.add_child(_label(
			"未选择（主牌含妮蔻时回落到默认三选一）" if has_neeko \
				else "未选择（主牌未包含妮蔻，此项暂不生效）", 14, C_MUTED))
		return
	for i in range(edit_neeko_legends.size()):
		var lid := String(edit_neeko_legends[i])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var lg := DeckStore.legend_by_id(bundle, lid)
		var nm := String(lg.get("name", lid))
		var sub := String(lg.get("subtitle", ""))
		if sub != "" and nm.find(sub) < 0:
			nm += "，" + sub
		var lab := _label("%d. %s" % [i + 1, nm], 15, C_TEXT)
		lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lab)
		row.add_child(_btn("移除", Callable(self, "_remove_neeko_legend").bind(i),
			80, 34, false, "", "danger"))
		edit_neeko_box.add_child(row)
	if not has_neeko:
		edit_neeko_box.add_child(_label(
			"提示：主牌尚未包含妮蔻（RAD-167），这些候选暂不生效。", 13, C_DIM))


func _remove_neeko_legend(idx: int) -> void:
	if idx < 0 or idx >= edit_neeko_legends.size():
		return
	edit_neeko_legends.remove_at(idx)
	_refresh_editor()


func _open_editor(rec: Dictionary, is_new: bool, orig_name: String) -> void:
	edit_legend_id = _record_legend_id(rec)
	edit_identity = DeckStore.identity_for(bundle, edit_legend_id)
	edit_deck = (rec.get("deck", []) as Array).duplicate()
	edit_battlefields = (rec.get("battlefields", []) as Array).duplicate()
	if edit_battlefields.size() != 3:
		edit_battlefields = DeckStore.default_battlefields(bundle, 3, format)
	var runes: Array = rec.get("runes", [])
	edit_split = DeckStore.rune_split(runes)
	if edit_split.is_empty() and not edit_deck.is_empty():
		edit_split = DeckStore.rune_split(DeckStore.auto_runes(bundle, edit_deck, edit_legend_id))
	# 旧存档 / 导入卡组可能带当前传奇身份之外的符文色。符文行只渲染身份内的领域，
	# 这些「看不见」的张数却会算进 12/12，保存时 build_runes 又把它们丢掉 → 假满。
	# 只保留身份内的领域，不足 12 就如实显示，由玩家自己补齐。
	var legal_split := {}
	for d in edit_identity:
		legal_split[String(d)] = int(edit_split.get(String(d), 0))
	edit_split = legal_split
	# 符文异画：沿用记录里该领域第一张符文的印刷；旧存档没有 id 时用默认印刷。
	edit_rune_pick = {}
	for r in runes:
		var rd: Dictionary = r
		var dd := String(rd.get("domain", ""))
		var rid := String(rd.get("id", ""))
		if dd != "" and rid != "" and not edit_rune_pick.has(dd):
			edit_rune_pick[dd] = rid
	edit_orig_name = orig_name
	edit_is_new = is_new
	edit_sideboard = (rec.get("sideboard", []) as Array).duplicate()
	# 妮蔻候选：旧存档无此字段 → 空；剔除起始传奇与重名，最多 3 名。
	edit_neeko_legends = []
	for nk_v in (rec.get("neeko_legends", []) as Array):
		var nk_lid := String(nk_v)
		if nk_lid == "" or nk_lid == edit_legend_id:
			continue
		var nk_name := String(DeckStore.legend_by_id(bundle, nk_lid).get("name", ""))
		var nk_dup := false
		for have in edit_neeko_legends:
			if String(have) == nk_lid or String(DeckStore.legend_by_id(
					bundle, String(have)).get("name", "")) == nk_name:
				nk_dup = true
				break
		if nk_dup:
			continue
		edit_neeko_legends.append(nk_lid)
		if edit_neeko_legends.size() >= 3:
			break
	edit_allow_hero = bool(rec.get("allow_hero", false)) \
		or DeckStore.deck_has_hero(bundle, edit_deck, edit_legend_id)
	# 英雄区：记录里的英雄必须是「与当前传奇对应的同名英雄」。
	# 旧存档 / 导入卡组若带了别的英雄（或该传奇没有这张卡），自动回落默认同名英雄。
	var rec_hero := String(rec.get("hero", ""))
	var hero_note := ""
	if rec_hero != "" and DeckStore.hero_is_legal(bundle, rec_hero, edit_legend_id):
		edit_hero_id = rec_hero
	else:
		edit_hero_id = String(DeckStore.hero_for_deck(bundle, edit_legend_id, "").get("id", ""))
		if rec_hero != "":
			hero_note = "原英雄不是该传奇的同名英雄，已回落到「%s」。" % DeckStore.card_name(bundle, edit_hero_id)
	edit_name_edit.text = String(rec.get("name", DeckStore.new_deck_name(DeckStore.ALL_POOL)))
	edit_filter = "all"
	edit_search.text = ""
	_cards_row_limit = CARD_ROW_PAGE
	editor.visible = true
	_refresh_editor()
	if hero_note != "":
		edit_hint.text = hero_note


func _close_editor() -> void:
	editor.visible = false


func _edit_deck(nm: String, is_preset: bool) -> void:
	if is_preset:
		# 预构筑不可直接改：先选传奇，再复制出一套新卡组编辑
		_show_legend_picker()
		return
	for rec in deck_records:
		if String((rec as Dictionary).get("name", "")) == nm:
			_open_editor(rec as Dictionary, false, nm)
			return


func _new_deck() -> void:
	_show_legend_picker()


func _save_edit() -> void:
	var nm := edit_name_edit.text.strip_edges()
	if nm == "":
		edit_hint.text = "请换一个卡组名称（不能为空）。"
		return
	# 改名时避免与已有卡组重名
	for rec in deck_records:
		var other := String((rec as Dictionary).get("name", ""))
		if other != edit_orig_name and other == nm:
			edit_hint.text = "已有同名卡组「%s」，请换一个名字。" % nm
			return
	if not DeckStore.hero_is_legal(bundle, edit_hero_id, edit_legend_id):
		edit_hint.text = DeckStore.hero_error(bundle, edit_hero_id, edit_legend_id)
		return
	var runes := DeckStore.build_runes(bundle, edit_split, edit_legend_id, edit_rune_pick)
	var allow_hero := DeckStore.deck_has_hero(bundle, edit_deck, edit_legend_id)
	# 编辑 / 改名保存时保留手动排序位，否则卡组会被挪到列表末尾。
	var keep_order := -1
	for r in deck_records:
		var rn := String((r as Dictionary).get("name", ""))
		if rn == nm or (edit_orig_name != "" and rn == edit_orig_name):
			keep_order = int((r as Dictionary).get("order", -1))
			break
	var nk_save: Array = []
	for nk_v in edit_neeko_legends:
		var nk_lid := String(nk_v)
		if nk_lid == "" or nk_lid == edit_legend_id or nk_save.has(nk_lid):
			continue
		nk_save.append(nk_lid)
		if nk_save.size() >= 3:
			break
	var rec := {"name": nm, "legend": edit_legend_id, "hero": edit_hero_id,
		"deck": edit_deck.duplicate(), "runes": runes,
		"battlefields": edit_battlefields.duplicate(), "allow_hero": allow_hero,
		"sideboard": edit_sideboard.duplicate(), "neeko_legends": nk_save,
		"order": keep_order}
	# 改名保存时先删掉旧记录，再写入新名字
	if edit_orig_name != "" and edit_orig_name != nm:
		DeckStore.remove_all(edit_orig_name)
	DeckStore.upsert(DeckStore.ALL_POOL, rec)
	deck_records = DeckStore.decks_for_all()
	selected_name = nm
	editor.visible = false
	if format == "normal" and DeckStore.record_has_banned(bundle, rec, "normal"):
		# 在正常模式编辑器里存出了含禁卡的卡组：该卡组归狂野，跟着切过去。
		format = "wild"
		AppState.format = format
		_refresh_format_labels()
		_hint("「%s」含正常模式禁卡，已归入狂野模式。" % nm)
	else:
		var errs := DeckStore.validate_for(bundle, edit_deck, runes, edit_legend_id,
			allow_hero, format, edit_hero_id)
		_hint("已保存「%s」" % nm if errs.is_empty() else "已保存「%s」（草稿，%s）" % [nm, String(errs[0])])
	_refresh_menu()


func _set_filter(key: String) -> void:
	edit_filter = key
	_refresh_editor_cards(true)


func _on_search_changed(txt: String) -> void:
	_refresh_editor_cards(true)


func _deck_name_count(nm: String) -> int:
	var n := 0
	for cid in edit_deck:
		if DeckStore.card_name(bundle, String(cid)) == nm:
			n += 1
	return n


func _deck_count_of(cd: Dictionary) -> int:
	return _deck_name_count(String(cd.get("name", "")))


func _add_card(cd: Dictionary) -> void:
	var nm := String(cd.get("name", ""))
	if bool(cd.get("banned", false)):
		edit_hint.text = "「%s」是正常模式禁卡，不能加入构筑；切到狂野模式可用。" % nm
		return
	if _deck_name_count(nm) >= DeckStore.MAX_COPIES:
		edit_hint.text = "「%s」已达同名 3 张上限。" % nm
		return
	if edit_deck.size() >= DeckStore.deck_size(bundle):
		edit_hint.text = "主牌已满 39 张，先移除一张再添加。"
		return
	edit_deck.append(String(cd.get("id", "")))
	edit_hint.text = ""
	_refresh_editor()


func _remove_card(cd: Dictionary) -> void:
	var nm := String(cd.get("name", ""))
	for i in range(edit_deck.size() - 1, -1, -1):
		if DeckStore.card_name(bundle, String(edit_deck[i])) == nm:
			edit_deck.remove_at(i)
			break
	_refresh_editor()


func _clear_deck() -> void:
	edit_deck.clear()
	edit_hint.text = "主牌已清空，可用「自动补齐」快速填满。"
	_refresh_editor()


func _auto_fill_deck() -> void:
	var size := DeckStore.deck_size(bundle)
	var pool := DeckStore.card_pool(bundle, edit_legend_id, edit_allow_hero, format)
	var guard := 0
	while edit_deck.size() < size and guard < 400:
		guard += 1
		var added := false
		for cd in pool:
			if edit_deck.size() >= size:
				break
			if bool((cd as Dictionary).get("banned", false)):
				continue
			if _deck_count_of(cd as Dictionary) < DeckStore.MAX_COPIES:
				edit_deck.append(String((cd as Dictionary).get("id", "")))
				added = true
		if not added:
			break
	_refresh_editor()


func _rune_step(d: String, delta: int) -> void:
	var cur := int(edit_split.get(d, 0))
	var nxt := cur + delta
	if nxt < 0:
		nxt = 0
	var total := 0
	for k in edit_split.keys():
		if String(k) != d:
			total += int(edit_split[k])
	if total + nxt > DeckStore.RUNE_TOTAL:
		edit_hint.text = "符文总数不能超过 12 张。"
		return
	edit_split[d] = nxt
	_refresh_editor()


## 符文异画：在该领域的全部印刷里循环（默认来源 → 当前系列 → 其余）。
func _cycle_rune_alt(d: String) -> void:
	var prints := DeckStore.rune_prints(bundle, d, edit_legend_id)
	if prints.size() < 2:
		return
	var ids: Array = []
	for p in prints:
		ids.append(String((p as Dictionary).get("id", "")))
	var cur := String(edit_rune_pick.get(d, ""))
	if cur == "":
		cur = String(ids[0])
	var idx := ids.find(cur)
	var nxt := String(ids[(idx + 1) % ids.size()])
	edit_rune_pick[d] = nxt
	var code := nxt.to_upper()
	for p in prints:
		if String((p as Dictionary).get("id", "")) == nxt:
			var c := String((p as Dictionary).get("code", ""))
			if c != "":
				code = c
	_refresh_rune_box()
	edit_hint.text = "「%s」符文已切换为 %s" % [_domain_label(d), code]


func _auto_runes() -> void:
	edit_split = DeckStore.rune_split(DeckStore.auto_runes(bundle, edit_deck, edit_legend_id))
	edit_hint.text = "已按卡组符能需求分配符文。"
	_refresh_editor()


func _refresh_editor() -> void:
	_refresh_editor_side()
	_refresh_hero_zone()
	_refresh_neeko_zone()
	var lg := DeckStore.legend_by_id(bundle, edit_legend_id)
	edit_title.text = "编辑卡组 · %s" % String(lg.get("name", pool_id))
	var id_parts: Array = []
	for d in edit_identity:
		id_parts.append(_domain_label(String(d)))
	edit_legend_label.text = "传奇身份：%s\n%s" % [
		" + ".join(id_parts) if not id_parts.is_empty() else "（无）",
		String(lg.get("impl", ""))]
	var size := DeckStore.deck_size(bundle)
	edit_count_label.text = "主牌 %d/%d" % [edit_deck.size(), size]
	edit_count_label.add_theme_color_override("font_color", C_OK if edit_deck.size() == size else C_BAD)
	var counts := {"Unit": 0, "Spell": 0, "Gear": 0}
	for cid in edit_deck:
		var cd := DeckStore.card_by_id(bundle, String(cid))
		if not cd.is_empty():
			var ct := DeckStore.card_type(cd)
			counts[ct] = int(counts.get(ct, 0)) + 1
	var max_cost := 0
	var power_need := {}
	for cid in edit_deck:
		var cd := DeckStore.card_by_id(bundle, String(cid))
		if cd.is_empty():
			continue
		max_cost = maxi(max_cost, int(cd.get("energy", 0)))
		# 多色卡的符能需求按领域等分（135.2.e.6.c：两种颜色任选）。
		var card_need := DeckStore.power_need_of(cd)
		for pd in card_need.keys():
			power_need[pd] = float(power_need.get(pd, 0.0)) + float(card_need[pd])
	edit_stat_label.text = "单位 %d · 法术 %d · 装备 %d\n最高费用 %d · 符能需求 %s" % [
		int(counts.get("Unit", 0)), int(counts.get("Spell", 0)), int(counts.get("Gear", 0)),
		max_cost, _need_text(power_need)]
	_refresh_bf_box()
	_refresh_rune_box()
	var runes := DeckStore.build_runes(bundle, edit_split, edit_legend_id, edit_rune_pick)
	var errs := DeckStore.validate_for(bundle, edit_deck, runes, edit_legend_id,
		edit_allow_hero, format, edit_hero_id)
	errs += DeckStore.validate_battlefields(bundle, edit_battlefields, format)
	edit_err_label.text = "✓ 卡组合法，可以开始对战" if errs.is_empty() else "· " + "\n· ".join(errs)
	edit_err_label.add_theme_color_override("font_color", C_OK if errs.is_empty() else C_BAD)
	_refresh_filter_buttons()
	_refresh_editor_cards()
	# 右栏（主牌/备牌/战场/符文）整块在一个滚动区里：重建后统一补触摸滚动。
	_wheelify_scrolls()
	# 符文计数只在 _refresh_rune_box() 里维护（按身份内领域统计），
	# 不再用 build_runes() 的结果二次覆盖，避免两处口径不一致。


func _need_text(need: Dictionary) -> String:
	var parts: Array = []
	for d in edit_identity:
		var dd := String(d)
		var v := float(need.get(dd, 0.0))
		if v >= 0.5:
			parts.append("%s×%s" % [_domain_label(dd),
				("1" if is_equal_approx(v, roundf(v)) else "%.1f" % v)])
	return "、".join(parts) if not parts.is_empty() else "无"


func _refresh_filter_buttons() -> void:
	for key in filter_btns.keys():
		var b: Button = filter_btns[key]
		_style_btn(b, String(key) == edit_filter)


func _open_bf_picker(slot: int) -> void:
	_close_bf_picker()
	bf_pick_panel = Control.new()
	bf_pick_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	bf_pick_panel.z_index = 96  # 战场选择从编辑器里打开，压过编辑器（92）
	add_child(bf_pick_panel)
	var scrim := ColorRect.new()
	scrim.color = Color(0.005, 0.015, 0.030, 0.80)
	bf_pick_panel.add_child(scrim)
	_register_full_bg(scrim)
	var panel := _panel((DESIGN_W - 920.0) * 0.5, 100, 920, 860, C_GOLD, bf_pick_panel, 18, true)
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 20)
	m.add_theme_constant_override("margin_right", 20)
	m.add_theme_constant_override("margin_top", 16)
	m.add_theme_constant_override("margin_bottom", 16)
	panel.add_child(m)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	m.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	head.add_child(_label("选择战场 · 槽位 %d" % (slot + 1), 28, C_GOLD))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	var close := _btn("", Callable(self, "_close_bf_picker"), 54, 54, false, "close")
	close.add_theme_font_size_override("font_size", 22)
	head.add_child(close)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 8)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for b in DeckStore.battlefield_catalog(bundle):
		var bid := String((b as Dictionary).get("id", ""))
		var banned := DeckStore.is_banned_battlefield(bundle, bid, format)
		var row := PanelContainer.new()
		row.add_theme_stylebox_override("panel", _sb(
			Color(0.06, 0.10, 0.17, 0.88), C_EDGE, 1, 8))
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		row.add_child(h)
		var img := TextureRect.new()
		img.texture = _tex(bid)
		img.custom_minimum_size = Vector2(84, 60)
		img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		img.modulate = Color(0.42, 0.42, 0.42) if banned else Color.WHITE
		h.add_child(img)
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 2)
		h.add_child(col)
		col.add_child(_label(("禁 · " if banned else "") + String((b as Dictionary).get("name", bid)),
			18, C_DIM if banned else C_TEXT))
		var desc := String((b as Dictionary).get("description", ""))
		var dl := _label(desc, 14, C_MUTED)
		dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		dl.max_lines_visible = 2
		col.add_child(dl)
		var used_elsewhere := false
		for j in range(edit_battlefields.size()):
			if j != slot and String(edit_battlefields[j]) == bid:
				used_elsewhere = true
				break
		var is_selected := String(edit_battlefields[slot]) == bid
		var choose := _btn("已选" if is_selected else "选择",
			Callable(self, "_pick_battlefield").bind(slot, bid), 100, 42, is_selected)
		choose.disabled = used_elsewhere or is_selected or banned
		if banned:
			choose.tooltip_text = "正常模式禁卡，标准构筑不可携带"
			choose.mouse_filter = Control.MOUSE_FILTER_STOP
			choose.add_theme_stylebox_override("disabled",
				_sb(Color(0.070, 0.118, 0.196, 0.92), C_EDGE, 1, 9))
		h.add_child(choose)
		list.add_child(row)
	_wheelify_scrolls()


func _pick_battlefield(slot: int, bid: String) -> void:
	while edit_battlefields.size() <= slot:
		edit_battlefields.append("")
	edit_battlefields[slot] = bid
	_close_bf_picker()
	_refresh_editor()


func _close_bf_picker() -> void:
	if bf_pick_panel != null:
		bf_pick_panel.queue_free()
		bf_pick_panel = null


func _refresh_bf_box() -> void:
	if edit_bf_box == null:
		return
	for ch in edit_bf_box.get_children():
		edit_bf_box.remove_child(ch)
		ch.queue_free()
	if edit_battlefields.size() != 3:
		edit_battlefields = DeckStore.default_battlefields(bundle, 3, format)
	for i in range(3):
		var bid := String(edit_battlefields[i]) if i < edit_battlefields.size() else ""
		var info := DeckStore.battlefield_by_id(bundle, bid)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var thumb := TextureRect.new()
		thumb.custom_minimum_size = Vector2(70, 51)
		thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		thumb.texture = _tex(bid) if bid != "" else null
		row.add_child(thumb)
		var nm := _label(String(info.get("name", "未选择")), 16, C_TEXT if bid != "" else C_DIM)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(nm)
		row.add_child(_btn("更换", Callable(self, "_open_bf_picker").bind(i), 84, 40))
		edit_bf_box.add_child(row)


## 符文加减按钮的边界态：置灰但仍可悬停看原因，避免「点 + 没反应又没说明」。
func _disable_step(b: Button, why: String) -> void:
	b.disabled = true
	# 自定义主题只覆盖了 normal/hover/pressed，disabled 会落回引擎默认样式
	# （边框消失，只剩一个淡图标）。这里补一个同款边框再整体压暗。
	b.add_theme_stylebox_override("disabled",
		_sb(Color(0.070, 0.118, 0.196, 0.92), C_EDGE, 1, 9))
	b.modulate = Color(1.0, 1.0, 1.0, 0.40)
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.tooltip_text = UiText.wrap_tip(why)


func _refresh_rune_box() -> void:
	for ch in rune_box.get_children():
		rune_box.remove_child(ch)
		ch.queue_free()
	var total := 0
	var total_all := 0
	for d in edit_identity:
		total_all += int(edit_split.get(String(d), 0))
	for d in edit_identity:
		var dd := String(d)
		var n := int(edit_split.get(dd, 0))
		total += n
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		# 符文卡图（与对战页符文托盘同源），而不是只有色点
		var thumb_panel := PanelContainer.new()
		thumb_panel.custom_minimum_size = Vector2(42, 58)
		thumb_panel.add_theme_stylebox_override("panel",
			_sb(Color(0.02, 0.035, 0.06, 0.9), _domain_color(dd), 1, 6))
		var tex := _rune_thumb_for(dd)
		if tex == null:
			# 连全量卡表都没有该色符文图时用领域色首字占位，别留下空洞黑框
			var mark := _label(_domain_label(dd).substr(0, 1), 18, _domain_color(dd))
			mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			mark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
			thumb_panel.add_child(mark)
		else:
			var thumb := TextureRect.new()
			thumb.custom_minimum_size = Vector2(36, 53)
			thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			thumb.texture = tex
			thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
			thumb_panel.add_child(thumb)
		row.add_child(thumb_panel)
		var nm := _label(_domain_label(dd), 16, C_TEXT)
		nm.custom_minimum_size = Vector2(110, 30)
		row.add_child(nm)
		# 符文异画：同一领域有多个印刷时给「⟳」，与卡池行同一套交互。
		var prints := DeckStore.rune_prints(bundle, dd, edit_legend_id)
		if prints.size() > 1:
			var cur_code := ""
			var cur_id := String(edit_rune_pick.get(dd, ""))
			for p in prints:
				if String((p as Dictionary).get("id", "")) == cur_id:
					cur_code = String((p as Dictionary).get("code", ""))
			var cyc := _btn("", Callable(self, "_cycle_rune_alt").bind(dd), 40, 36, false, "cycle")
			cyc.tooltip_text = "切换符文异画（当前 %s）" % (cur_code if cur_code != "" else "默认")
			row.add_child(cyc)
		var minus := _btn("", Callable(self, "_rune_step").bind(dd, -1), 40, 36, false, "minus")
		if n <= 0:
			_disable_step(minus, "该领域已是 0 张")
		row.add_child(minus)
		var cnt := _label("%d" % n, 18, C_GOLD)
		cnt.custom_minimum_size = Vector2(40, 30)
		cnt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		row.add_child(cnt)
		var plus := _btn("", Callable(self, "_rune_step").bind(dd, 1), 40, 36, false, "plus")
		if total_all >= DeckStore.RUNE_TOTAL:
			_disable_step(plus, "符文已满 12 张：先减少另一色的数量")
		row.add_child(plus)
		rune_box.add_child(row)
	edit_rune_total.text = "符文 %d/%d" % [total, DeckStore.RUNE_TOTAL]
	edit_rune_total.add_theme_color_override("font_color",
		C_OK if total == DeckStore.RUNE_TOTAL else C_BAD)


## 卡池缓存：编辑页每次增删卡都会整页刷新，card_pool 会 duplicate 整个卡池（~300ms）。
## 池子只由「传奇身份 / 英雄位 / 模式」决定，这三项不变就不用重算。
var _pool_cache_key: String = ""
var _pool_cache: Array = []


func _editor_pool() -> Array:
	var key := "%s|%s|%s" % [edit_legend_id, str(edit_allow_hero), format]
	if key != _pool_cache_key:
		_pool_cache = DeckStore.card_pool(bundle, edit_legend_id, edit_allow_hero, format)
		_pool_cache_key = key
	return _pool_cache


## 卡池行分帧渲染：一次建 150 行 + 150 张缩略图会把主线程卡住 1–9 秒。
## 先算好要显示的行，再每帧补 24 行，编辑页立刻可见。
const CARD_ROWS_PER_FRAME := 24
var _cards_build_token: int = 0
## 当前卡池分页上限（行数）。搜索/筛选/换卡组时回到首屏 48 行。
var _cards_row_limit: int = CARD_ROW_PAGE


func _refresh_editor_cards(reset_limit: bool = false) -> void:
	if edit_cards_box == null:
		return
	if reset_limit:
		_cards_row_limit = CARD_ROW_PAGE
	var limit := mini(_cards_row_limit, MAX_CARD_ROWS)
	_cards_build_token += 1
	var token := _cards_build_token
	var keep_scroll: int = edit_scroll.scroll_vertical if edit_scroll != null else 0
	for ch in edit_cards_box.get_children():
		edit_cards_box.remove_child(ch)
		ch.queue_free()
	var q := edit_search.text.strip_edges()
	# 外号也能搜到卡：name_candidates 里含 en/zh/nick 三段映射。
	var q_ids: Array = DeckStore.name_candidates(q) if q != "" else []
	var shown := 0
	var matched := 0
	var rows: Array = []
	for cd in _editor_pool():
		var c := cd as Dictionary
		# 卡池行用印刷组键记住当前展示的印刷；同族异画只占一行，靠 ⟳ 切换。
		var gkey := DeckStore.print_group_key(bundle, String(c.get("id", "")))
		c["id"] = String(pool_print.get(gkey, c.get("id", "")))
		var ct := DeckStore.card_type(c)
		if edit_filter != "all" and edit_filter != "in_deck" and ct != edit_filter:
			continue
		var cnt := _deck_count_of(c)
		if edit_filter == "in_deck" and cnt <= 0:
			continue
		var nm := String(c.get("name", ""))
		if q != "" and nm.findn(q) < 0 \
				and not q_ids.has(String(c.get("id", ""))):
			continue
		matched += 1
		# 全系列混搭后池子很大，超出的部分靠分页 + 搜索/筛选定位，避免一次建几百行
		if shown >= limit:
			continue
		rows.append({"c": c, "cnt": cnt})
		shown += 1
	if rows.is_empty():
		_set_cards_loading(false)
		edit_cards_box.add_child(_label("没有符合条件的卡牌。", 14, C_DIM))
		_allow_touch_scroll(edit_cards_box)
		if edit_scroll != null and keep_scroll > 0:
			call_deferred("_restore_edit_scroll", keep_scroll)
		return
	_set_cards_loading(true, "正在加载卡牌… 0/%d" % shown)
	_pump_card_rows(rows, token, 0, matched, shown, keep_scroll)


func _pump_card_rows(rows: Array, token: int, start: int, matched: int, shown: int,
		keep_scroll: int) -> void:
	if token != _cards_build_token or edit_cards_box == null:
		return
	var end := mini(start + CARD_ROWS_PER_FRAME, rows.size())
	for i in range(start, end):
		var e: Dictionary = rows[i]
		edit_cards_box.add_child(_make_card_row(e["c"] as Dictionary, int(e["cnt"])))
	# 卡池行是分帧长出来的：每帧补一次 PASS，否则先出来的行会截断滚轮/触摸。
	_allow_touch_scroll(edit_cards_box)
	_set_cards_loading(true, "正在加载卡牌… %d/%d" % [end, rows.size()])
	if end < rows.size():
		await get_tree().process_frame
		_pump_card_rows(rows, token, end, matched, shown, keep_scroll)
		return
	_set_cards_loading(false)
	if matched > shown:
		if shown < MAX_CARD_ROWS:
			var more_btn := _btn("显示更多（还有 %d 张）" % (matched - shown),
				Callable(self, "_show_more_cards"), 0, 46)
			edit_cards_box.add_child(more_btn)
		else:
			var more := _label("还有 %d 张卡未显示，请用搜索或类型筛选缩小范围。" % (matched - shown), 14, C_DIM)
			more.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			edit_cards_box.add_child(more)
	_allow_touch_scroll(edit_cards_box)
	if edit_scroll != null and keep_scroll > 0:
		_restore_edit_scroll(keep_scroll)


## 卡池分页：再铺一页（最多 MAX_CARD_ROWS），不重建已看过的上限。
func _show_more_cards() -> void:
	_cards_row_limit = mini(_cards_row_limit + CARD_ROW_PAGE, MAX_CARD_ROWS)
	_refresh_editor_cards()


func _set_cards_loading(on: bool, text: String = "") -> void:
	if edit_cards_loading == null:
		return
	edit_cards_loading.visible = on
	if on:
		edit_cards_loading.text = text


func _restore_edit_scroll(v: int) -> void:
	if edit_scroll != null:
		edit_scroll.scroll_vertical = v


## 备牌侧栏：列表 + 数量。
func _refresh_editor_side() -> void:
	if edit_side_label == null or edit_side_box == null:
		return
	edit_side_label.text = "备牌 %d/10" % edit_sideboard.size()
	for ch in edit_side_box.get_children():
		edit_side_box.remove_child(ch)
		ch.queue_free()
	for i in range(edit_sideboard.size()):
		var cid := String(edit_sideboard[i])
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var img := TextureRect.new()
		img.texture = _tex(cid)
		img.custom_minimum_size = Vector2(38, 53)
		img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		row.add_child(img)
		var nm := _label(DeckStore.card_name(bundle, cid), 18, C_TEXT)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.add_child(nm)
		var side_drag := func(_p: Vector2) -> Variant: return {"type": "side_card", "id": cid}
		row.set_drag_forwarding(side_drag, Callable(), Callable())
		row.add_child(_btn("", Callable(self, "_remove_sideboard").bind(i), 46, 40, false, "close"))
		edit_side_box.add_child(row)
	if edit_sideboard.is_empty():
		edit_side_box.add_child(_label("（空）", 16, C_DIM))


func _add_sideboard(cd: Dictionary) -> void:
	var cid := String(cd.get("id", ""))
	if cid == "":
		return
	if edit_sideboard.size() >= 10:
		_hint("备牌上限 10 张")
		return
	var total := 0
	for x in edit_deck:
		if String(x) == cid:
			total += 1
	for x in edit_sideboard:
		if String(x) == cid:
			total += 1
	if total >= DeckStore.MAX_COPIES:
		_hint("同名卡主牌+备牌合计最多 %d 张" % DeckStore.MAX_COPIES)
		return
	edit_sideboard.append(cid)
	_hint("已加入备牌：「%s」（%d/10）" % [DeckStore.card_name(bundle, cid), edit_sideboard.size()])
	_refresh_editor()


func _remove_sideboard(i: int) -> void:
	if i < 0 or i >= edit_sideboard.size():
		return
	edit_sideboard.remove_at(i)
	_refresh_editor()
## 拖放处理：加入主牌（卡池卡 / 备牌卡移回主牌）
func _editor_drop_main(data: Dictionary) -> void:
	var cid := String(data.get("id", ""))
	if cid == "":
		return
	if String(data.get("type", "")) == "side_card":
		var si := edit_sideboard.find(cid)
		if si >= 0:
			edit_sideboard.remove_at(si)
			edit_deck.append(cid)
			_hint("已将「%s」从备牌移回主牌" % DeckStore.card_name(bundle, cid))
			_refresh_editor()
		return
	_add_card(DeckStore.card_by_id(bundle, cid))
	_refresh_editor()

## 拖放处理：加入备牌
func _editor_drop_side(data: Dictionary) -> void:
	_add_sideboard(DeckStore.card_by_id(bundle, String(data.get("id", ""))))


## 异画切换：把主牌里这个印刷的全部副本换成同一张卡的下一个印刷。
func _cycle_alt(cid: String) -> void:
	var group := DeckStore.print_group(bundle, cid)
	if group.size() < 2:
		return
	var idx := group.find(cid)
	var next_id := String(group[(idx + 1) % group.size()])
	var changed := 0
	for i in range(edit_deck.size()):
		if String(edit_deck[i]) == cid:
			edit_deck[i] = next_id
			changed += 1
	if changed == 0:
		# 主牌里还没有这张卡：切换卡池行展示的印刷，⟳ 立刻有可见反馈，
		# 之后 "+ / 拖拽" 加入的就是这一版。
		var gkey := DeckStore.print_group_key(bundle, cid)
		pool_print[gkey] = next_id
		_hint("卡池已切换到异画 %s（加入卡组即使用这一版）" % next_id.to_upper())
		_refresh_editor_cards()
		return
	_hint("已切换异画：「%s」（%s，%d 张）" % [
		DeckStore.card_name(bundle, next_id), next_id.to_upper(), changed])
	_refresh_editor()


func _make_card_row(cd: Dictionary, cnt: int) -> Control:
	var cid := String(cd.get("id", ""))
	var banned := bool(cd.get("banned", false))
	var row := PanelContainer.new()
	row.custom_minimum_size = Vector2(0, 124)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var border := C_GOLD if cnt > 0 else C_EDGE
	if banned:
		border = Color(0.35, 0.35, 0.35, 0.6)
	row.add_theme_stylebox_override("panel", _sb(
		Color(0.09, 0.15, 0.23, 0.92) if cnt > 0 else Color(0.04, 0.05, 0.07, 0.72),
		border, 2 if cnt > 0 else 1))
	if banned:
		row.tooltip_text = "正常模式禁卡：不能加入正常模式构筑；狂野模式可用"
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 18)
	row.add_child(h)
	var img := TextureRect.new()
	img.custom_minimum_size = Vector2(66, 92)
	img.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	img.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	img.texture = _tex(cid)
	img.modulate = Color(0.42, 0.42, 0.42) if banned else Color.WHITE
	h.add_child(img)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.add_theme_constant_override("separation", 5)
	h.add_child(col)
	var disp := _display_card_name(cid)
	var name_l := _label(disp, 24, C_DIM if banned else C_TEXT)
	name_l.tooltip_text = disp   # 窄列表里副标题可能被截断，悬停看全名
	name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_l.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_l.custom_minimum_size = Vector2(0, 36)
	col.add_child(name_l)
	var sub := "禁 · " if banned else ""
	var ct := DeckStore.card_type(cd)
	# 完整卡号比系列代码更能区分「主标题相同、副标题不同」的卡，
	# 且窄列表里副标题常被截断（UNL-150/219 vs SFD-146/221）。
	var row_raw := DeckStore.full_card_by_id(bundle, cid)
	var pcode := DeckStore._field_str(row_raw, "public_code")
	var set_code := DeckStore.set_of(bundle, cid)
	if pcode != "":
		sub = pcode + " · "
	elif set_code != "":
		sub = set_code + " · "
	sub += "%s · 费 %d" % [_type_label(ct), DeckStore._int_field(cd, "energy")]
	if ct == "Unit":
		sub += " · 力 %d" % DeckStore._int_field(cd, "might")
	var doms: Array = cd.get("domains", [])
	var dlabels: Array = cd.get("domain_labels", doms)
	if not dlabels.is_empty():
		sub += " · " + "、".join(dlabels)
	var sub_l := _label(sub, 17, C_MUTED)
	sub_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	sub_l.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	sub_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub_l.custom_minimum_size = Vector2(0, 26)
	sub_l.tooltip_text = sub
	col.add_child(sub_l)
	var cnt_l := _label("×%d" % cnt, 26, C_GOLD if cnt > 0 else C_DIM)
	cnt_l.custom_minimum_size = Vector2(60, 56)
	cnt_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	h.add_child(cnt_l)
	var minus := _btn("", Callable(self, "_remove_card").bind(cd), 54, 54, false, "minus")
	minus.add_theme_font_size_override("font_size", 26)
	minus.disabled = cnt <= 0
	h.add_child(minus)
	var plus := _btn("", Callable(self, "_add_card").bind(cd), 54, 54, not banned, "plus")
	plus.add_theme_font_size_override("font_size", 26)
	plus.disabled = banned or cnt >= DeckStore.MAX_COPIES
	if banned:
		plus.tooltip_text = "正常模式禁卡，不能加入构筑"
	h.add_child(plus)
	# 拖拽源：从卡池把卡拖到「卡组概览」加入主牌，或拖到「备牌」加入备牌
	var pool_drag := func(_p: Vector2) -> Variant: return {"type": "pool_card", "id": cid}
	row.set_drag_forwarding(pool_drag, Callable(), Callable())
	# 异画切换：同一张卡的印刷循环（异画/星标/showcase/超编异画）
	if DeckStore.alt_variants(bundle, cid).size() > 0:
		var alt := _btn("", Callable(self, "_cycle_alt").bind(cid), 50, 54, false, "cycle")
		alt.tooltip_text = "切换异画版本（同一张卡的不同印刷，含超编版）"
		h.add_child(alt)
	# 加入备牌（上限 10 张；禁卡除外）
	if not banned:
		var sb_btn := _btn("备", Callable(self, "_add_sideboard").bind(cd), 50, 54)
		sb_btn.tooltip_text = "加入备牌（上限 10 张，对局开始前可与主牌互换）"
		h.add_child(sb_btn)
	return row


func _type_label(ct: String) -> String:
	match ct:
		"Unit":
			return "单位"
		"Spell":
			return "法术"
		"Gear":
			return "装备"
	return ct