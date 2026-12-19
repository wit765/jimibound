extends RefCounted
class_name UISkin
## UI 材质与海拔（elevation）统一入口 —— 供 BattleScreen / StartScreen 共用。
##
## 设计口径：
## - 三个海拔层级，视觉差只由「阴影强度 + 描边亮度 + 底色明度」三件事表达，
##   不靠换色相。层级不清时玩家会觉得"所有面板糊在同一张纸上"。
##     E0 inset  凹槽：内凹（顶暗底亮），用于输入框、卡行、滚动区
##     E1 panel  面板：浮起 12~16px 阴影，冷蓝细边
##     E2 modal  弹窗：浮起 30~36px 阴影 + 四层金边，唯一带外发光的层级
## - 材质全部来自九宫格 PNG（tools/gen_ui_material.py 生成），九宫格边距 44px。
##   这样 160×160 的源图能撑满任意尺寸面板，且 1px 描边不会被缩放拉糊。

const DIR := "res://assets/ui/themes/"
## 星辉换色版材质目录：与 DIR 下同名九宫格一一对应，只换配色不改结构。
## 由 tools/art_pipeline/build_ui_skin_star.py 生成；缺哪张就回退经典版。
const STAR_DIR := "res://assets/ui/themes/star/"

const AppState := preload("res://scripts/AppState.gd")

## 九宫格边距（源图 160px 空间）
const NINE_PANEL := 44
const NINE_INSET := 30
const NINE_BTN := 12   # 按钮只有 30~36px 高，边距必须 <= 半径+2，否则中心被压成 2px


## 九宫格：边距内保留圆角与受光，中心区域**平铺**而非拉伸。
## 拉伸会把 1px 颗粒放大成斑块（材质立刻变脏），平铺能保持颗粒原始尺寸。
static func _nine(s: StyleBoxTexture, m: int, tile: bool = false) -> void:
	s.texture_margin_left = m
	s.texture_margin_top = m
	s.texture_margin_right = m
	s.texture_margin_bottom = m
	if tile:
		s.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
		s.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE

# ---- 色板 token（色相沿用现有，只补明度/透明度阶梯，不改已确认造型）----
const GOLD := Color(0.94, 0.78, 0.38)
const GOLD_HI := Color(1.0, 0.92, 0.68)
const GOLD_LO := Color(0.42, 0.30, 0.10)
const BLUE_P0 := Color(0.42, 0.72, 1.0)
const RED_P1 := Color(1.0, 0.48, 0.48)
const TEXT := Color(0.94, 0.96, 1.0)
const MUTED := Color(0.66, 0.76, 0.88)
const EDGE_COOL := Color(0.52, 0.68, 0.88, 0.30)

static var _tex: Dictionary = {}
static var _cache: Dictionary = {}
## 当前生效的皮肤 id（空 = 还没同步过 AppState.ui_skin）。
static var _skin: String = ""


## 切换 UI 材质皮肤："classic" / "star"（设置「显示」页）。
## 换皮必须清缓存：StyleBoxTexture / 纹理都按皮肤缓存，不清的话切换后新控件仍拿旧材质。
static func set_skin(skin: String) -> void:
	var s := skin if (skin == AppState.UI_SKIN_STAR or skin == AppState.UI_SKIN_CLASSIC) \
		else AppState.UI_SKIN_CLASSIC
	if s == _skin:
		return
	_skin = s
	_tex.clear()
	_cache.clear()


## 按 AppState.ui_skin 取纹理：星辉皮优先读 star/ 下的同名贴图，缺图回退经典版。
## 每次取图都顺手同步一次皮肤，这样没有显式调 set_skin 的界面（弹窗 / 控制台）也能跟上。
static func tex(name: String) -> Texture2D:
	if _skin != AppState.ui_skin:
		set_skin(AppState.ui_skin)
	var path := DIR + name + ".png"
	if _skin == AppState.UI_SKIN_STAR:
		var sp := STAR_DIR + name + ".png"
		if ResourceLoader.exists(sp):
			path = sp
	if not _tex.has(path):
		_tex[path] = load(path)
	return _tex[path] as Texture2D


## E0 凹槽：输入框、卡牌行、内嵌列表。不投影（凹进去的东西不该有外阴影）。
static func sb_inset() -> StyleBoxTexture:
	if _cache.has("inset"):
		return _cache["inset"] as StyleBoxTexture
	var s := StyleBoxTexture.new()
	s.texture = tex("inset_slot")
	_nine(s, NINE_INSET)
	s.content_margin_left = 8
	s.content_margin_right = 8
	s.content_margin_top = 4
	s.content_margin_bottom = 4
	_cache["inset"] = s
	return s


## E1 面板：卡片容器、侧栏、战报栏、HUD 块。
## 注意：StyleBoxTexture 没有 shadow_* 属性（只有 StyleBoxFlat 有），
## 需要投影时用下面的 shadow_sb() 垫一层，别往 StyleBoxTexture 上写 shadow。
## pad >= 0 时显式指定内容内衬（默认沿用九宫格 44px，适合大面积空面板）；
## 开始页这种「面板里塞满控件」的布局必须收窄内衬，否则容器被 44px 挤爆内容区。
static func sb_panel(shadow: int = 14, tint: Color = Color.WHITE,
		pad: int = -1) -> StyleBoxTexture:
	var key := "panel_%d_%s_%d" % [shadow, tint.to_html(), pad]
	if _cache.has(key):
		return _cache[key] as StyleBoxTexture
	var s := StyleBoxTexture.new()
	s.texture = tex("panel_e1")
	_nine(s, NINE_PANEL)
	s.modulate_color = tint
	if pad >= 0:
		s.content_margin_left = pad
		s.content_margin_right = pad
		s.content_margin_top = pad
		s.content_margin_bottom = pad
	_cache[key] = s
	return s


## E2 弹窗：金边厚装帧，材质明度比 E1 高一档，让模态在压暗的背景上真正跳出来。
static func sb_modal() -> StyleBoxTexture:
	if _cache.has("modal"):
		return _cache["modal"] as StyleBoxTexture
	var s := StyleBoxTexture.new()
	s.texture = tex("panel_e3")
	_nine(s, NINE_PANEL)
	# 弹窗留白：内容离金边 26px，标题与边框之间才有"装帧"的空隙，而不是文字贴着框
	s.content_margin_left = 26
	s.content_margin_right = 26
	s.content_margin_top = 18
	s.content_margin_bottom = 18
	_cache["modal"] = s
	return s


## 染色底板：中性灰材质 + modulate 上色，用于战场/区域底板这类"要跟着控制方变色"的大面积区域。
## 深蓝纹理不能直接乘暖色（会溢色失真），所以这些位置必须走中性基底。
static func sb_plate(tint: Color) -> StyleBoxTexture:
	var key := "plate_%s" % tint.to_html()
	if _cache.has(key):
		return _cache[key] as StyleBoxTexture
	var s := StyleBoxTexture.new()
	s.texture = tex("plate_soft")
	_nine(s, NINE_PANEL)
	s.modulate_color = tint
	_cache[key] = s
	return s


## 投影垫层：只有阴影、不画中心（draw_center=false），垫在控件下一层使用。
static func shadow_sb(radius: int = 18, size: int = 34, alpha: float = 0.72) -> StyleBoxFlat:
	var key := "shadow_%d_%d_%f" % [radius, size, alpha]
	if _cache.has(key):
		return _cache[key] as StyleBoxFlat
	var s := StyleBoxFlat.new()
	s.draw_center = false
	s.set_corner_radius_all(radius)
	s.shadow_color = Color(0.004, 0.008, 0.016, alpha)
	s.shadow_size = size
	s.shadow_offset = Vector2(0, size * 0.42)
	_cache[key] = s
	return s


## 键盘焦点：单独绘制一圈细金线，不改变按钮尺寸与排版。
static func focus_ring(radius: int = 8) -> StyleBoxFlat:
	var key := "focus_%d" % radius
	if _cache.has(key):
		return _cache[key] as StyleBoxFlat
	var s := StyleBoxFlat.new()
	s.draw_center = false
	s.border_color = Color(GOLD_HI.r, GOLD_HI.g, GOLD_HI.b, 0.88)
	s.set_border_width_all(1)
	s.set_corner_radius_all(radius)
	_cache[key] = s
	return s


## 跨平台 UI 字体：优先 Android 常见的 Noto Sans CJK / 系统无衬线，
## 桌面回退到雅黑。返回 [regular, bold]；两者都可能为 null（headless）。
## 不再硬编码 C:/Windows/Fonts —— Android 上该路径不存在，中文会变方框。
static func load_ui_fonts() -> Array:
	var names := PackedStringArray([
		"Noto Sans CJK SC", "Noto Sans SC", "Source Han Sans SC",
		"Noto Sans CJK TC", "Microsoft YaHei", "sans-serif"])
	var reg := SystemFont.new()
	reg.font_names = names
	reg.allow_system_fallback = true
	var bold := SystemFont.new()
	bold.font_names = names
	bold.font_weight = 700
	bold.allow_system_fallback = true
	# 有内置 OFL 字体时优先（保证所有 Android 设备都不缺字）。
	for pair in [["res://assets/ui/fonts/NotoSansSC-Regular.ttf", false],
			["res://assets/ui/fonts/NotoSansSC-Bold.ttf", true]]:
		var path := String(pair[0])
		if not ResourceLoader.exists(path):
			continue
		var f: Resource = load(path)
		if f is Font:
			if bool(pair[1]):
				bold = f as Font
			else:
				reg = f as Font
	return [reg, bold]


## 输入框与 tooltip 也在两屏共用，避免系统默认灰底破坏整体材质。
static func apply_control_theme(host: Control, regular: Font = null) -> void:
	var th := Theme.new()
	th.default_font_size = 13
	if regular != null:
		th.default_font = regular
	for control_type in ["LineEdit", "TextEdit"]:
		th.set_stylebox("normal", control_type, sb_inset())
		th.set_stylebox("read_only", control_type, sb_inset())
		th.set_stylebox("focus", control_type, focus_ring(8))
		th.set_color("font_color", control_type, TEXT)
		th.set_color("font_placeholder_color", control_type, Color(MUTED, 0.58))
		th.set_color("font_selected_color", control_type, Color.WHITE)
		th.set_color("selection_color", control_type, Color(0.34, 0.53, 0.76, 0.62))
		th.set_color("caret_color", control_type, GOLD_HI)
	var tip := StyleBoxFlat.new()
	tip.bg_color = Color(0.065, 0.105, 0.175, 0.985)
	tip.border_color = Color(GOLD.r, GOLD.g, GOLD.b, 0.48)
	tip.set_border_width_all(1)
	tip.set_corner_radius_all(9)
	tip.content_margin_left = 13
	tip.content_margin_right = 13
	tip.content_margin_top = 10
	tip.content_margin_bottom = 10
	tip.shadow_color = Color(0, 0, 0, 0.48)
	tip.shadow_size = 14
	tip.shadow_offset = Vector2(0, 5)
	th.set_stylebox("panel", "TooltipPanel", tip)
	th.set_color("font_color", "TooltipLabel", TEXT)
	th.set_font_size("font_size", "TooltipLabel", 13)
	host.theme = th


## 按钮视觉口径（2026-12-09 切到「06 · 暗玻璃终版」）：
## 深色半透明玻璃底 + 细描边；语义色由边框承担（青=选中 / 金=主行动 / 红=危险）。
## 维护者当日要求去掉左侧「点 + 竖条」色标并加大透明度；
## 同一张底在暗色面板与亮背景/照片上都能托住白字，不再靠实心色块抢对比。
## - normal   常规操作（冷灰标）
## - hover    normal 的提亮态
## - selected 已选中/已激活（青色双层亮边）
## - cta      主行动（金色边框标识）
## - danger   危险/血色操作（红色标）
## - disabled 不可用（整体压灰）
const BTN06_VARIANTS := ["normal", "hover", "selected", "cta", "danger", "disabled"]


## 06 按钮九宫格。pressed 复用 selected 底，给出明确的"已按下"反馈；
## disabled 用专门压灰纹理，不再靠 modulate 把深色玻璃涂成脏灰。
static func sb_btn06(variant: String = "normal", state: String = "normal") -> StyleBoxTexture:
	var v := variant if BTN06_VARIANTS.has(variant) else "normal"
	var key := "b06_%s_%s" % [v, state]
	if _cache.has(key):
		return _cache[key] as StyleBoxTexture
	var s := StyleBoxTexture.new()
	var tex_name := "btn06_" + v
	if state == "disabled":
		tex_name = "btn06_disabled"
	elif state == "pressed":
		tex_name = "btn06_selected"
	elif state == "hover" and v == "normal":
		tex_name = "btn06_hover"
	s.texture = tex(tex_name)
	s.texture_margin_left = 12
	s.texture_margin_top = 10
	s.texture_margin_bottom = 10
	# 左侧色标与 CTA 右侧 chevron 均已移除，左右边距统一收为 12。
	s.texture_margin_right = 12
	s.content_margin_left = 12
	s.content_margin_right = 12
	s.content_margin_top = 4
	s.content_margin_bottom = 4
	match state:
		"hover":
			# selected/cta/danger 各有自己的语义底，hover 只做轻微提亮
			s.modulate_color = Color.WHITE if v == "normal" else Color(1.08, 1.09, 1.12)
		"pressed":
			s.modulate_color = Color(0.88, 0.94, 0.98)
		_:
			s.modulate_color = Color.WHITE
	_cache[key] = s
	return s


## 兼容旧调用：gold=true 的"主操作"映射到 06 的 cta，其余映射到 normal。
static func sb_btn(gold: bool, state: String = "normal") -> StyleBoxTexture:
	return sb_btn06("cta" if gold else "normal", state)


## 给 Button 一次性套上完整状态、焦点与手型光标。
static func style_button(b: Button, gold: bool = false, text_color: Color = TEXT) -> void:
	style_button_variant(b, "cta" if gold else "normal", text_color)


## 06 样式完整套用；variant 见 BTN06_VARIANTS。
static func style_button_variant(b: Button, variant: String = "normal",
		text_color: Color = TEXT, icon_only: bool = false) -> void:
	var v := variant if BTN06_VARIANTS.has(variant) else "normal"
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	# 纯图标按钮：九宫格左右内衬收窄，否则 30px 方框里图标只剩 6px 可画。
	# 四个状态统一在这里套。注意：hover/pressed/disabled 绝不能在循环外再覆盖一次——
	# 那会把 icon_only 收窄的内边距冲掉（12 vs 4）。expand_icon 按钮按可用区域算图标尺寸，
	# hover 时内边距一变大，图标就会缩小并向中心收，看起来像「图标缩回中心」。
	for state in ["normal", "hover", "pressed", "disabled"]:
		var sb: StyleBox = sb_btn06(v, state)
		if icon_only and sb is StyleBoxTexture:
			var pad := (sb as StyleBoxTexture).duplicate() as StyleBoxTexture
			pad.content_margin_left = 4
			pad.content_margin_right = 4
			pad.content_margin_top = 2
			pad.content_margin_bottom = 2
			sb = pad
		b.add_theme_stylebox_override(state, sb)
	b.add_theme_stylebox_override("focus", focus_ring(8))
	# 所有可用状态的字都是近白；语义色交给边框，
	# 不再把 CTA 字涂成金色（在亮背景上会发虚）。
	b.add_theme_color_override("font_color", text_color)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color(0.86, 0.98, 1.0))
	b.add_theme_color_override("font_focus_color", Color.WHITE)
	b.add_theme_color_override("font_disabled_color", Color(0.62, 0.67, 0.75, 0.72))


## 模态统一进场：轻微上移式缩放 + 淡入，160ms 内完成，不拖慢操作。
static func animate_modal(panel: Control) -> void:
	if DisplayServer.get_name() == "headless" or not panel.is_inside_tree():
		return
	# 设置「界面动效」关闭：弹窗直接就位，不做上移缩放 + 淡入。
	if not AppState.fx_ui_motion_on():
		return
	if panel.size.x <= 1.0 or panel.size.y <= 1.0:
		return
	var old: Tween = null
	if panel.has_meta("ui_modal_tween"):
		old = panel.get_meta("ui_modal_tween") as Tween
	if old != null and old.is_valid():
		if old.is_running():
			# 同一面板正在进场：render() 刷新伤害分配/选目标窗时会反复调到这里。
			# 若每帧都 kill 并重开，alpha 会一直被重置为 0 → 弹窗透明但仍挡
			# 输入，看起来就是「战斗卡死」（2026-12-07 战报日志）。
			return
		old.kill()
	panel.pivot_offset = panel.size * 0.5
	var target_scale := panel.scale
	var base_modulate := panel.modulate
	# 快速 关→开 时上一次淡入可能还没走完（alpha 仍是 0）——若以当前 alpha 为目标，
	# 弹窗会永久停在透明状态（法术选目标弹窗自动重弹时实测）。淡入以不透明为目标。
	if base_modulate.a <= 0.01:
		base_modulate.a = 1.0
	panel.scale = target_scale * 0.975
	panel.modulate.a = 0.0
	var tw := panel.create_tween().set_parallel(true)
	tw.tween_property(panel, "scale", target_scale, 0.16) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(panel, "modulate:a", base_modulate.a, 0.14) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	panel.set_meta("ui_modal_tween", tw)


static func enable_modal_motion(panel: Control) -> void:
	if panel.has_meta("ui_motion_bound"):
		return
	panel.set_meta("ui_motion_bound", true)
	panel.visibility_changed.connect(func() -> void:
		if panel.visible:
			animate_modal(panel))
