extends Node2D
## 星辉程序化特效节点 —— 动画全部由 SDF 着色器 + _process 驱动，**不预烘焙序列帧**。
##
## 为什么不用序列帧：
##   ① 着色器画圆环/弧/针，任意半径都锐利，缩放不糊；序列帧放大就是像素块。
##   ② 颜色是 uniform，符文激活能按 domain_palette 实时染色；序列帧要出 6 套。
##   ③ 纹理预算：一个 24 帧环境循环精灵表 1034×1550，程序化只要 1 张 256 静帧。
##
## 写法对齐 VictoryGoldFx.gd：中心由调用方在 add_child 之前设、播完自毁、
## 提供 debug_seek(t) 供截图/回归。
##
## 用法：
##     var fx := StarFx.new()
##     fx.kind = StarFx.Kind.SCORE_PULSE
##     fx.size = Vector2(256, 256)
##     fx.position = 节点中心
##     add_child(fx)

enum Kind {
	SCORE_PULSE,    ## 得分脉冲：环外扩 + 消散
	RUNE_ACTIVATE,  ## 符文激活：字形点亮 + 金环爆开
	HIT_SLASH,      ## 命中·斩：弧形刀光扫过
	HIT_BLUNT,      ## 命中·钝：同心冲击环
	HIT_PIERCE,     ## 命中·穿：直线贯入
	CHAIN_LINK,     ## 结算链：能量线贯通
	AMBIENT,        ## 战场环境循环（长驻，不自毁）
}

const GOLD := Color(0.941, 0.780, 0.380)   # #F0C761
const CYAN := Color(0.310, 0.890, 0.816)   # #4FE3D0

const TAU := 6.2831853

const SHADER := "
shader_type canvas_item;
render_mode blend_add;

uniform vec2 rect_size = vec2(256.0, 256.0);
uniform float master = 1.0;

uniform vec4 ring_color : source_color = vec4(0.941, 0.780, 0.380, 1.0);
uniform float ring_radius = 0.0;
uniform float ring_width = 5.0;
uniform float ring_intensity = 0.0;
uniform float ring_glow = 0.45;

uniform vec4 arc_color : source_color = vec4(0.941, 0.780, 0.380, 1.0);
uniform float arc_radius = 0.0;
uniform float arc_start = 0.0;
uniform float arc_sweep = 1.0;
uniform float arc_width = 8.0;
uniform float arc_intensity = 0.0;
uniform float arc_taper = 1.0;

uniform vec4 core_color : source_color = vec4(0.941, 0.780, 0.380, 1.0);
uniform float core_radius = 0.0;
uniform float core_intensity = 0.0;

uniform vec4 line_color : source_color = vec4(0.941, 0.780, 0.380, 1.0);
uniform float line_angle = 0.0;
uniform float line_half = 0.0;
uniform float line_width = 4.0;
uniform float line_intensity = 0.0;
uniform float line_tip = 0.0;

void fragment() {
	vec2 p = UV * rect_size;
	vec2 c = rect_size * 0.5;
	vec2 d = p - c;
	float r = length(d);
	float ang = atan(d.y, d.x);
	vec3 acc = vec3(0.0);

	if (ring_intensity > 0.001) {
		float x = abs(r - ring_radius);
		float core = 1.0 - smoothstep(ring_width * 0.5, ring_width * 0.5 + 1.5, x);
		float glow = pow(max(0.0, 1.0 - x / (ring_width * 6.0 + 8.0)), 2.2);
		acc += ring_color.rgb * (core + glow * ring_glow) * ring_intensity;
	}

	if (arc_intensity > 0.001) {
		float rel = mod(ang - arc_start, 6.2831853);
		float t = rel / max(arc_sweep, 0.0001);
		if (t >= 0.0 && t <= 1.0) {
			float taper = mix(1.0, sin(t * 3.14159265), arc_taper);
			float w = arc_width * max(taper, 0.05);
			float x = abs(r - arc_radius);
			float core = 1.0 - smoothstep(w * 0.5, w * 0.5 + 1.5, x);
			float glow = pow(max(0.0, 1.0 - x / (w * 5.0 + 6.0)), 2.2);
			acc += arc_color.rgb * (core + glow * 0.5) * arc_intensity * max(taper, 0.15);
		}
	}

	if (core_intensity > 0.001) {
		float core = 1.0 - smoothstep(core_radius * 0.6, core_radius, r);
		float glow = pow(max(0.0, 1.0 - r / (core_radius * 3.0 + 4.0)), 2.0);
		acc += core_color.rgb * (core + glow * 0.7) * core_intensity;
	}

	if (line_intensity > 0.001) {
		vec2 dir = vec2(cos(line_angle), sin(line_angle));
		float along = dot(d, dir);
		float perp = abs(dot(d, vec2(-dir.y, dir.x)));
		float inside = 1.0 - smoothstep(line_half, line_half + 1.5, abs(along));
		float k = clamp((along + line_half) / (2.0 * max(line_half, 0.001)), 0.0, 1.0);
		float w = line_width * mix(0.30, 1.0, k);
		float core = 1.0 - smoothstep(w * 0.5, w * 0.5 + 1.5, perp);
		float glow = pow(max(0.0, 1.0 - perp / (line_width * 4.0 + 6.0)), 2.2);
		acc += line_color.rgb * (core + glow * 0.45) * line_intensity * inside;
		if (line_tip > 0.001) {
			float diamond = abs(along - line_half) + perp;
			float dm = 1.0 - smoothstep(line_width * 1.6, line_width * 1.6 + 1.5, diamond);
			acc += line_color.rgb * dm * line_tip;
		}
	}

	COLOR = vec4(acc * master, 1.0);
}"

## 符能字形重绘：把符能图标的 alpha 当**轮廓蒙版**，重绘成星辉风格的发光线条图形。
## 只取形状，不取官方徽记的写实配色与体积感 —— 照搬会与本套霓虹金线不同族。
##   描边：对 alpha 做边缘检测（当前点与四邻域的差），得到等宽轮廓线。
##   填充：极淡的领域色，只为让形体不发虚，不做成实心徽记。
##   线宽按**屏幕像素**给（line_px / scale），字形放大时线不会跟着变粗。
const GLYPH_SHADER := "
shader_type canvas_item;
render_mode blend_add;

uniform sampler2D glyph_tex : filter_linear;
uniform vec2 texel = vec2(0.0139, 0.0139);
uniform vec4 line_color : source_color = vec4(0.941, 0.780, 0.380, 1.0);
uniform vec4 fill_color : source_color = vec4(0.310, 0.890, 0.816, 1.0);
uniform float line_px = 1.6;
uniform float scale_px = 1.0;
uniform float fill_amount = 0.14;
uniform float intensity = 1.0;

void fragment() {
	// 采样半径换算到贴图空间：屏幕线宽 ÷ 字形放大倍数
	vec2 o = texel * max(line_px / max(scale_px, 0.001), 0.6);
	float c = texture(glyph_tex, UV).a;
	float l = texture(glyph_tex, UV - vec2(o.x, 0.0)).a;
	float r = texture(glyph_tex, UV + vec2(o.x, 0.0)).a;
	float u = texture(glyph_tex, UV - vec2(0.0, o.y)).a;
	float d = texture(glyph_tex, UV + vec2(0.0, o.y)).a;
	// 边缘 = 邻域 alpha 与中心的差异；落在轮廓两侧各半宽
	float edge = clamp((abs(l - r) + abs(u - d)) * 1.6, 0.0, 1.0);
	float body = c * fill_amount;
	// 外扩一圈柔光，让线条带 bloom（与圆环/弧同一套发光语言）
	float halo = clamp((abs(l - r) + abs(u - d)) * 0.5, 0.0, 1.0) * 0.35;
	vec3 acc = line_color.rgb * (edge + halo) + fill_color.rgb * body;
	COLOR = vec4(acc * intensity, 1.0);
}"

## 特效种类。
var kind: int = Kind.SCORE_PULSE
## 特效画布边长（正方形，局部坐标，中心为原点）。
var size := Vector2(256.0, 256.0)
## 主色：圆环 / 弧 / 针。符文激活传领域色。
var color := GOLD
## 辅色：次级环 / 拖尾。
var accent := CYAN
## 字形贴图。
##   RUNE_ACTIVATE → 传符能图标，**仅作轮廓蒙版**（只取 alpha 当形状参考），
##                   由 GLYPH_SHADER 重绘成「金线描边 + 领域色淡填充」的星辉发光线条图形。
##                   不直接贴官方徽记 —— 那是写实画法，与本套霓虹金线不同族，照搬会突兀。
##   AMBIENT       → 传战场环境静帧（黑底），走加法混合。
var glyph: Texture2D = null
## 字形占画布的比例。符能图标只有 72×72，放太大必然发虚，默认给 0.5。
var glyph_ratio := 0.5
## 整体亮度系数。
var gain := 1.0
## 环境循环的呼吸幅度。
var breathe := 0.03
## 符能描边线宽（**屏幕像素**，与缩放无关 —— 放大字形不会把线一起放粗）。
var glyph_line_px := 1.6
## 符能内部淡填充量（0 = 纯线稿，1 = 实心）。保持很低：填充只是让形体不发虚。
var glyph_fill := 0.14

var _mat: ShaderMaterial
var _glyph_mat: ShaderMaterial
var _rect: ColorRect
var _sprite: Sprite2D
var _t := 0.0
var _done := false


func _ready() -> void:
	_rect = ColorRect.new()
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.position = -size * 0.5
	_rect.size = size
	var sh := Shader.new()
	sh.code = SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	_mat.set_shader_parameter("rect_size", size)
	_mat.set_shader_parameter("ring_color", color)
	_mat.set_shader_parameter("arc_color", color)
	_mat.set_shader_parameter("core_color", color)
	_mat.set_shader_parameter("line_color", color)
	_rect.material = _mat
	add_child(_rect)

	if glyph != null:
		_sprite = Sprite2D.new()
		_sprite.texture = glyph
		if kind == Kind.AMBIENT:
			# 环境静帧是黑底 → 加法混合（黑 = 不贡献，亮度即强度）。
			var mm := CanvasItemMaterial.new()
			mm.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
			_sprite.material = mm
			_sprite.modulate = Color(1.0, 1.0, 1.0, 0.0)
		else:
			# 符能图标只当**轮廓蒙版**：重绘成金线描边 + 领域色淡填充，
			# 不直接贴官方写实徽记（照搬会与本套霓虹金线不同族）。
			var gsh := Shader.new()
			gsh.code = GLYPH_SHADER
			_glyph_mat = ShaderMaterial.new()
			_glyph_mat.shader = gsh
			var ts := glyph.get_size()
			_glyph_mat.set_shader_parameter("glyph_tex", glyph)
			_glyph_mat.set_shader_parameter("texel",
				Vector2(1.0 / maxf(ts.x, 1.0), 1.0 / maxf(ts.y, 1.0)))
			_glyph_mat.set_shader_parameter("line_color", GOLD)
			_glyph_mat.set_shader_parameter("fill_color", color)
			_glyph_mat.set_shader_parameter("line_px", glyph_line_px)
			_glyph_mat.set_shader_parameter("fill_amount", glyph_fill)
			_glyph_mat.set_shader_parameter("intensity", 0.0)
			_sprite.material = _glyph_mat
			# 字形走自定义着色器：可见性完全由 intensity 控制，modulate 必须保持不透明。
			# （modulate.a = 0 会让节点整块不绘制 —— 字形画不出来就是这个原因。）
			_sprite.modulate = Color(1.0, 1.0, 1.0, 1.0)
		add_child(_sprite)
		_apply_glyph_scale(1.0)

	_apply()


## 隐藏字形。两条路径的开关不一样：
##   环境静帧走 CanvasItemMaterial → 用 modulate.a；
##   符能字形走自定义着色器 → 必须用 intensity（modulate 对它无效）。
func _hide_glyph() -> void:
	if _sprite == null:
		return
	if _glyph_mat != null:
		_glyph_mat.set_shader_parameter("intensity", 0.0)
	else:
		_sprite.modulate.a = 0.0


## 按 glyph_ratio 换算字形基准缩放（画布边长 × 比例 ÷ 贴图长边）。
func _glyph_base_scale() -> float:
	var ts := glyph.get_size()
	return minf(size.x, size.y) * glyph_ratio / maxf(ts.x, ts.y)


func _apply_glyph_scale(k: float) -> void:
	if _sprite == null:
		return
	var b := _glyph_base_scale()
	_sprite.scale = Vector2(b, b) * k
	# 线宽按屏幕像素锁定：把当前实际放大倍数告诉着色器，放大时线不会跟着变粗
	if _glyph_mat != null:
		_glyph_mat.set_shader_parameter("scale_px", b * k)


## 各 kind 的总时长（秒）。AMBIENT 为循环周期。
func duration() -> float:
	match kind:
		Kind.SCORE_PULSE: return 0.50
		Kind.RUNE_ACTIVATE: return 0.67
		Kind.HIT_SLASH: return 0.50
		Kind.HIT_BLUNT: return 0.50
		Kind.HIT_PIERCE: return 0.50
		Kind.CHAIN_LINK: return 0.67
		Kind.AMBIENT: return 2.00
	return 0.50


func _process(delta: float) -> void:
	if _done:
		return
	_t += delta
	_apply()
	if kind != Kind.AMBIENT and _t >= duration():
		_done = true
		queue_free()


## 截图/回归用：把时间轴拨到 t 并立刻应用。
func debug_seek(t: float) -> void:
	_t = t
	_apply()


func _apply() -> void:
	# 防御：_ready 之前被外部驱动（测试脚本 / 提前 _process）时 _mat 还没建，
	# 直接往下走会在 set_shader_parameter 上空引用崩溃。静默跳过即可。
	if _mat == null:
		return
	var dur := duration()
	var u := clampf(_t / dur, 0.0, 1.0)
	var s := minf(size.x, size.y)
	match kind:
		Kind.SCORE_PULSE: _score_pulse(u, s)
		Kind.RUNE_ACTIVATE: _rune_activate(u, s)
		Kind.HIT_SLASH: _hit_slash(u, s)
		Kind.HIT_BLUNT: _hit_blunt(u, s)
		Kind.HIT_PIERCE: _hit_pierce(u, s)
		Kind.CHAIN_LINK: _chain_link(u, s)
		Kind.AMBIENT: _ambient(_t / dur, s)
	_mat.set_shader_parameter("master", gain)


func _reset() -> void:
	_mat.set_shader_parameter("ring_intensity", 0.0)
	_mat.set_shader_parameter("arc_intensity", 0.0)
	_mat.set_shader_parameter("core_intensity", 0.0)
	_mat.set_shader_parameter("line_intensity", 0.0)
	_mat.set_shader_parameter("line_tip", 0.0)


func _ease_out(x: float) -> float:
	return 1.0 - pow(1.0 - clampf(x, 0.0, 1.0), 3.0)


# ---- 得分脉冲：弹出 → 外扩 → 消散（8 分制核心反馈）
func _score_pulse(u: float, s: float) -> void:
	_reset()
	var grow := _ease_out(u / 0.72)
	var fade := 1.0 if u < 0.42 else maxf(0.0, 1.0 - (u - 0.42) / 0.58)
	_mat.set_shader_parameter("ring_color", color)
	_mat.set_shader_parameter("ring_radius", lerpf(s * 0.16, s * 0.46, grow))
	_mat.set_shader_parameter("ring_width", lerpf(7.0, 3.0, grow))
	_mat.set_shader_parameter("ring_intensity", fade)
	# 次级环：略慢一拍，读起来是同一圈扩出去的第二层
	var g2 := _ease_out(clampf((u - 0.10) / 0.78, 0.0, 1.0))
	var f2 := 1.0 if u < 0.30 else maxf(0.0, 1.0 - (u - 0.30) / 0.62)
	_mat.set_shader_parameter("arc_color", accent)
	_mat.set_shader_parameter("arc_radius", lerpf(s * 0.12, s * 0.36, g2))
	_mat.set_shader_parameter("arc_start", 0.0)
	_mat.set_shader_parameter("arc_sweep", TAU)
	_mat.set_shader_parameter("arc_width", 2.5)
	_mat.set_shader_parameter("arc_taper", 0.0)
	_mat.set_shader_parameter("arc_intensity", f2 * 0.7)
	_mat.set_shader_parameter("core_color", color)
	_mat.set_shader_parameter("core_radius", s * 0.07)
	_mat.set_shader_parameter("core_intensity", maxf(0.0, 1.0 - u / 0.35))
	_hide_glyph()


# ---- 符文激活：符能线条图形弹出 → 爆亮 + 金环外扩 → 回落消散
# 字形由 GLYPH_SHADER 重绘（金线描边 + 领域色淡填充），图标只当轮廓蒙版。
# 亮度走着色器 intensity（modulate 在自定义 shader 里不生效）。
func _rune_activate(u: float, s: float) -> void:
	_reset()
	var pop := _ease_out(clampf(u / 0.26, 0.0, 1.0))
	if _sprite != null:
		# 弹出：0.62 → 1.0，峰值略过冲再回落，读成「点亮」而不是「放大」
		var sc := lerpf(0.62, 1.0, pop) \
			+ 0.08 * sin(clampf(u / 0.40, 0.0, 1.0) * PI)
		_apply_glyph_scale(sc)
		# 峰值过曝后回落，尾段淡出交还底下的符文卡（保守：不能盖住卡面）
		var over := 1.0 + 0.55 * maxf(0.0, 1.0 - absf(u - 0.20) / 0.20)
		var tail := 1.0 if u < 0.62 else maxf(0.0, 1.0 - (u - 0.62) / 0.38)
		if _glyph_mat != null:
			_glyph_mat.set_shader_parameter("intensity",
				clampf(u / 0.12, 0.0, 1.0) * over * tail)
	var rg := _ease_out(clampf((u - 0.12) / 0.80, 0.0, 1.0))
	var rf := 0.0 if u < 0.12 else maxf(0.0, 1.0 - clampf((u - 0.12) / 0.88, 0.0, 1.0))
	_mat.set_shader_parameter("ring_color", GOLD)
	_mat.set_shader_parameter("ring_radius", lerpf(s * 0.14, s * 0.46, rg))
	# 环收细、亮度打折：符文卡是要读的东西，环只是「亮一下」的提示，不能压卡面
	_mat.set_shader_parameter("ring_width", lerpf(3.5, 1.8, rg))
	_mat.set_shader_parameter("ring_glow", 0.22)
	_mat.set_shader_parameter("ring_intensity", rf * 0.55)
	_mat.set_shader_parameter("core_color", color)
	_mat.set_shader_parameter("core_radius", s * 0.08)
	_mat.set_shader_parameter("core_intensity", maxf(0.0, 1.0 - absf(u - 0.22) / 0.22) * 0.45)


# ---- 命中·斩：弧形刀光自左向右扫过，两端收尖
func _hit_slash(u: float, s: float) -> void:
	_reset()
	var sweep := _ease_out(clampf(u / 0.45, 0.0, 1.0))
	var fade := 1.0 if u < 0.40 else maxf(0.0, 1.0 - (u - 0.40) / 0.60)
	_mat.set_shader_parameter("arc_color", color)
	_mat.set_shader_parameter("arc_radius", s * 0.36)
	_mat.set_shader_parameter("arc_start", lerpf(-2.55, -1.75, sweep))
	_mat.set_shader_parameter("arc_sweep", lerpf(0.45, 1.75, sweep))
	_mat.set_shader_parameter("arc_width", lerpf(12.0, 7.0, sweep))
	_mat.set_shader_parameter("arc_taper", 1.0)
	_mat.set_shader_parameter("arc_intensity", fade)
	# 拖尾：辅色细弧，滞后一点
	_mat.set_shader_parameter("ring_color", accent)
	_mat.set_shader_parameter("ring_radius", 0.0)
	_mat.set_shader_parameter("ring_intensity", 0.0)
	_hide_glyph()


# ---- 命中·钝：同心冲击环外扩 + 中心亮点
func _hit_blunt(u: float, s: float) -> void:
	_reset()
	var g1 := _ease_out(u / 0.75)
	var f1 := 1.0 if u < 0.35 else maxf(0.0, 1.0 - (u - 0.35) / 0.65)
	_mat.set_shader_parameter("ring_color", color)
	_mat.set_shader_parameter("ring_radius", lerpf(s * 0.10, s * 0.44, g1))
	_mat.set_shader_parameter("ring_width", lerpf(9.0, 4.0, g1))
	_mat.set_shader_parameter("ring_intensity", f1)
	_mat.set_shader_parameter("arc_color", accent)
	_mat.set_shader_parameter("arc_radius", lerpf(s * 0.06, s * 0.30, _ease_out(clampf((u - 0.08) / 0.8, 0.0, 1.0))))
	_mat.set_shader_parameter("arc_start", 0.0)
	_mat.set_shader_parameter("arc_sweep", TAU)
	_mat.set_shader_parameter("arc_width", 3.0)
	_mat.set_shader_parameter("arc_taper", 0.0)
	_mat.set_shader_parameter("arc_intensity", f1 * 0.75)
	_mat.set_shader_parameter("core_color", color)
	_mat.set_shader_parameter("core_radius", s * 0.09)
	_mat.set_shader_parameter("core_intensity", maxf(0.0, 1.0 - u / 0.40))
	_hide_glyph()


# ---- 命中·穿：直线自左贯入 → 到位 → 消散
func _hit_pierce(u: float, s: float) -> void:
	_reset()
	var reach := _ease_out(clampf(u / 0.36, 0.0, 1.0))
	var fade := 1.0 if u < 0.45 else maxf(0.0, 1.0 - (u - 0.45) / 0.55)
	_mat.set_shader_parameter("line_color", color)
	_mat.set_shader_parameter("line_angle", 0.0)
	_mat.set_shader_parameter("line_half", lerpf(s * 0.04, s * 0.44, reach))
	_mat.set_shader_parameter("line_width", 5.0)
	_mat.set_shader_parameter("line_intensity", fade)
	_mat.set_shader_parameter("line_tip", fade)
	_mat.set_shader_parameter("ring_color", accent)
	_mat.set_shader_parameter("ring_radius", lerpf(s * 0.04, s * 0.20, _ease_out(clampf((u - 0.18) / 0.7, 0.0, 1.0))))
	_mat.set_shader_parameter("ring_width", 2.5)
	_mat.set_shader_parameter("ring_intensity", maxf(0.0, 1.0 - clampf((u - 0.18) / 0.7, 0.0, 1.0)) * 0.8)
	_hide_glyph()


# ---- 结算链：能量线自左向右贯通，两端点亮
func _chain_link(u: float, s: float) -> void:
	_reset()
	var reach := _ease_out(clampf(u / 0.45, 0.0, 1.0))
	var fade := 1.0 if u < 0.55 else maxf(0.0, 1.0 - (u - 0.55) / 0.45)
	_mat.set_shader_parameter("line_color", color)
	_mat.set_shader_parameter("line_angle", 0.0)
	_mat.set_shader_parameter("line_half", lerpf(s * 0.03, s * 0.44, reach))
	_mat.set_shader_parameter("line_width", 6.0)
	_mat.set_shader_parameter("line_intensity", fade)
	_mat.set_shader_parameter("line_tip", fade)
	_mat.set_shader_parameter("core_color", accent)
	_mat.set_shader_parameter("core_radius", s * 0.06)
	_mat.set_shader_parameter("core_intensity", fade * 0.9)
	_hide_glyph()


# ---- 战场环境循环：静帧呼吸 + 旋转能量弧（2 秒一圈，首尾无缝）
# 静帧是**黑底**，走加法混合；这里只调亮度做呼吸，不染单色（静帧自带金/青配色）。
func _ambient(ph: float, s: float) -> void:
	_reset()
	var a := TAU * ph
	if _sprite != null:
		_apply_glyph_scale(1.0 + breathe * sin(a))
		var lum := 0.72 + 0.16 * sin(a + PI * 0.5)
		_sprite.modulate = Color(lum, lum, lum, 1.0)
	_mat.set_shader_parameter("arc_color", GOLD)
	_mat.set_shader_parameter("arc_radius", s * 0.46)
	_mat.set_shader_parameter("arc_width", 2.5)
	_mat.set_shader_parameter("arc_taper", 1.0)
	_mat.set_shader_parameter("arc_intensity", 0.55)
	# 第二段弧靠 shader 只能画一段 —— 用 ring 参数搭一圈淡环托底
	_mat.set_shader_parameter("ring_color", GOLD)
	_mat.set_shader_parameter("ring_radius", s * 0.46)
	_mat.set_shader_parameter("ring_width", 1.5)
	_mat.set_shader_parameter("ring_glow", 0.25)
	_mat.set_shader_parameter("ring_intensity", 0.22)
	# 弧的起始角随相位旋转（shader 一次只画一段弧，够用：单段 150° 绕圈）
	_mat.set_shader_parameter("arc_start", a)
	_mat.set_shader_parameter("arc_sweep", 2.618)
