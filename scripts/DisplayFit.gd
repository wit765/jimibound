extends RefCounted
## 分辨率适配：设计画布固定 1920×1080，运行时整体居中放进实际窗口；
## 非 16:9 多出来的区域由各页背景铺满，不再留黑边或被裁掉。
##
## 项目设置保持 stretch/mode=canvas_items + aspect=expand：
## 窗口尺寸变化时画布单位随之变化，本脚本只负责把「设计舞台」摆到画布中央，
## 并提供窗口模式 / 分辨率档位的应用与展示。

const DESIGN_W := 1920.0
const DESIGN_H := 1080.0
const DESIGN := Vector2(DESIGN_W, DESIGN_H)

## 窗口分辨率档位（全部 16:9）。AppState.window_size = ZERO 表示自适应。
const PRESETS: Array = [
	Vector2i(1280, 720),
	Vector2i(1600, 900),
	Vector2i(1920, 1080),
	Vector2i(2560, 1440),
	Vector2i(3840, 2160),
]

static func is_headless() -> bool:
	return DisplayServer.get_name() == "headless"


static func is_mobile() -> bool:
	# 桌面/无头调试：-- --force-mobile 显式模拟手机 UI 缩放/安全区路径。
	# 放在 headless 判断之前，方便无头回归脚本验证手机布局分支。
	if "--force-mobile" in OS.get_cmdline_user_args():
		return true
	if is_headless():
		return false
	return OS.has_feature("mobile") or OS.get_name() == "Android" \
		or OS.get_name() == "iOS"


## 手机专用 UI 放大：字号/按钮在同一设计画布上整体乘 1.2。
## 桌面保持 1.0，避免破坏现有 720p 字号补偿与回归基线。
static func ui_scale() -> float:
	return 1.2 if is_mobile() else 1.0


## 卡牌/卡图缩放：手机略放大，桌面保持 1.0。
static func card_scale() -> float:
	return 1.12 if is_mobile() else 1.0


## 触控目标换算：设计像素按渲染缩放反推，保证手指点到的物理尺寸不小于 min_px。
## 桌面原样返回；手机最小 48px（渲染后），比旧的 44px 设计像素更容错。
static func touch_target(px: float, min_px: float = 48.0) -> float:
	if not is_mobile():
		return px
	var k := render_scale()
	if k <= 0.0:
		return maxf(px, min_px)
	return maxf(px, ceilf(min_px / k))


## 实际渲染缩放比：设计画布 1920×1080 被 canvas_items 缩放到窗口，
## 720p 下 visible_rect=1920×1080 / viewport=1280×720 → 设计像素渲染成 0.667px。
## 返回的 k 用于把字号反向补偿，让小字在 720p 下仍有 ≥min_px 的视觉尺寸。
static func render_scale() -> float:
	if is_headless():
		return 1.0
	var root_vp := Engine.get_main_loop().root as Viewport
	if root_vp == null:
		return 1.0
	var vis: Vector2 = root_vp.get_visible_rect().size
	var vp: Vector2 = root_vp.size
	if vis.y <= 0.0 or vp.y <= 0.0:
		return 1.0
	return clampf(vp.y / vis.y, 0.4, 1.2)


## 字号补偿：把设计字号 px 按渲染缩放反向放大，保证视觉尺寸不低于 min_px。
## - 只放大小字：渲染后已 ≥min_px 的字号原样返回（大标题不动）。
## - 上限 1.6 倍：卡面微型角标（7-9px）不会被撑爆布局，宁可略小也不溢出。
## - headless 返回原值：截图/回归按设计尺寸跑，基线稳定。
static func ui_font(px: int, min_px: float = 12.0) -> int:
	# 手机先整体放大，再走桌面小窗补偿；桌面 ui_scale=1.0 结果不变。
	var scaled := int(round(float(px) * ui_scale()))
	var k := render_scale()
	if k >= 0.995:
		return scaled
	var rendered := float(scaled) * k
	if rendered >= min_px:
		return scaled
	var need := int(ceil(min_px / k))
	return mini(need, int(ceil(float(scaled) * 1.6)))


static func usable_size() -> Vector2i:
	if is_headless():
		return Vector2i(1920, 1080)
	var scr: Rect2i = DisplayServer.screen_get_usable_rect(
		DisplayServer.window_get_current_screen())
	if scr.size.x <= 0 or scr.size.y <= 0:
		return Vector2i(1920, 1080)
	return scr.size


## 自适应：可用区内放得下的最大 16:9 档位；都放不下就等比缩到可用区。
static func auto_size() -> Vector2i:
	var usable := usable_size()
	var max_w := usable.x - 24
	var max_h := usable.y - 48
	for i in range(PRESETS.size() - 1, -1, -1):
		var p: Vector2i = PRESETS[i]
		if p.x <= max_w and p.y <= max_h:
			return p
	var sc := minf(float(max_w) / DESIGN_W, float(max_h) / DESIGN_H)
	sc = maxf(sc, 0.35)
	return Vector2i(int(DESIGN_W * sc), int(DESIGN_H * sc))


## 设置抽屉里可循环的档位：自适应 + 当前屏幕放得下的标准档位。
static func presets_for_screen() -> Array:
	var usable := usable_size()
	var max_w := usable.x - 24
	var max_h := usable.y - 48
	var out: Array = [Vector2i.ZERO]
	for p in PRESETS:
		var v: Vector2i = p
		if v.x <= max_w and v.y <= max_h:
			out.append(v)
	return out


static func effective_size(size: Vector2i) -> Vector2i:
	if size == Vector2i.ZERO:
		return auto_size()
	var usable := usable_size()
	if size.x > usable.x - 24 or size.y > usable.y - 48:
		return auto_size()
	return size


static func resolution_label(size: Vector2i) -> String:
	if size == Vector2i.ZERO:
		var a := auto_size()
		return "自适应（%d × %d）" % [a.x, a.y]
	return "%d × %d" % [size.x, size.y]


## 应用窗口模式与窗口尺寸（运行中切换也走这里）。
static func apply_window(mode: String, size: Vector2i) -> void:
	if is_headless():
		return
	if mode == "fullscreen":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		return
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	var sz := effective_size(size)
	DisplayServer.window_set_size(sz)
	var scr: Rect2i = DisplayServer.screen_get_usable_rect(
		DisplayServer.window_get_current_screen())
	if scr.size.x > 0 and scr.size.y > 0:
		var pos := scr.position + (scr.size - sz) / 2
		pos.x = maxi(pos.x, scr.position.x)
		pos.y = maxi(pos.y, scr.position.y)
		DisplayServer.window_set_position(pos)


## 把场景根节点摆到画布中央、固定成设计尺寸。
## 子节点继续用设计坐标，鼠标事件由 Control 变换自动换算。
static func apply_stage(root: Control) -> void:
	var canvas := root.get_viewport_rect().size
	if canvas.x <= 0.0 or canvas.y <= 0.0:
		canvas = DESIGN
	# 手机：把设计舞台居中到「安全区」（避开刘海/挖孔/手势条）；
	# 桌面：safe == 整窗，结果与旧版完全一致。
	var safe := safe_rect_canvas()
	root.set_anchors_preset(Control.PRESET_TOP_LEFT)
	root.size = DESIGN
	root.position = (safe.position + (safe.size - DESIGN) * 0.5).floor()


## 安全区（canvas 单位）。桌面/headless 返回整窗；手机用
## DisplayServer.get_display_safe_area() 换算，裁到可见画布内。
static func safe_rect_canvas() -> Rect2:
	var canvas := DESIGN
	if not is_headless():
		var root_vp := Engine.get_main_loop().root as Viewport
		if root_vp != null:
			var vs := root_vp.get_visible_rect().size
			if vs.x > 0.0 and vs.y > 0.0:
				canvas = vs
	if not is_mobile():
		return Rect2(Vector2.ZERO, canvas)
	var win := DisplayServer.window_get_size()
	var safe := DisplayServer.get_display_safe_area()
	if win.x <= 0 or win.y <= 0 or safe.size.x <= 0 or safe.size.y <= 0:
		return Rect2(Vector2.ZERO, canvas)
	var sx := canvas.x / float(win.x)
	var sy := canvas.y / float(win.y)
	var wp := DisplayServer.window_get_position()
	var rel := Rect2(Vector2(safe.position - wp) * Vector2(sx, sy),
		Vector2(safe.size) * Vector2(sx, sy))
	var clipped := rel.intersection(Rect2(Vector2.ZERO, canvas))
	if clipped.size.x <= 0.0 or clipped.size.y <= 0.0:
		return Rect2(Vector2.ZERO, canvas)
	return clipped


## 安全区相对 root 局部的内缩量；root 已居中到安全区时通常为 0。
static func safe_insets_local(root: Control) -> Dictionary:
	var safe := safe_rect_canvas()
	return {
		"left": maxf(0.0, safe.position.x - root.position.x),
		"top": maxf(0.0, safe.position.y - root.position.y),
		"right": maxf(0.0, (root.position.x + root.size.x)
			- (safe.position.x + safe.size.x)),
		"bottom": maxf(0.0, (root.position.y + root.size.y)
			- (safe.position.y + safe.size.y)),
	}


## 实际窗口在 root 局部坐标里的矩形（用于背景/遮罩铺满整窗）。
static func window_rect_local(root: Control) -> Rect2:
	var canvas := root.get_viewport_rect().size
	if canvas.x <= 0.0 or canvas.y <= 0.0:
		canvas = DESIGN
	return Rect2(-root.position, canvas)