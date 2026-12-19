extends Node2D
## 胜利特效「冲击帧 · 集中线爆闪」。
##
## 参照维护者给的两张冲击帧：平涂放射色块 + 粗黑刀 + 黑描边与暖色差 +
## 墨点飞溅 + 中心黑菱形核。做法：
##   ① 冲击层（正片，不透明）：36 条按角度分格的射线，每条随机取绯红 / 朱红 / 橘 /
##      琥珀 / 金 / 奶油 / 蜜桃 / 珊瑚 / 酒红（全暖色），约两成整条压成黑刀；
##      带缘粗黑描边 + 金红边（色差）；只撒少量大墨块点缀。
##      开场 0.3s 整张图从中心往外顶一下（sc 0.80→1.0），配一次白闪——就是「从中心释放」。
##   ② 墨层（正片）：粗黑笔触 + 撕边 + 不规则墨屑，把画面压进墨里（不用规则网点 / 棋盘格，
##      避免整屏出现格子纹理）。
##   ③ 顶部柔光：短闪 + 一点暖光溢出（加法，不挡字）。
##   ④ 末段：整帧碎成灰白墨屑（噪声阈值同时喂两层的溃散），露出下面的结算弹窗。
##
## 构图：中心 = 结算窗顶部的奖杯（由 BattleScreen 传入），整组挂在弹窗**之上**
## （z=105），先把整屏盖住，溃散时结算窗自然露出来。
## 一次播放 2.80s 后自毁（不循环、不残留）。

const DESIGN_W := 1920.0
const DESIGN_H := 1080.0
const MAX_R := 1200.0

# 时间轴（秒）
const T_BURST0 := 0.02
const T_BURST1 := 0.24
const T_INK0 := 0.34
const T_INK1 := 1.55
const T_ERODE0 := 1.58
const T_ERODE1 := 2.42
const T_FADE0 := 2.36
const T_END := 2.80

## 放射中心（设计坐标）：BattleScreen 在 add_child 之前设成奖杯中心。
var center := Vector2(960.0, 306.0)

const RAYS_SHADER := "
shader_type canvas_item;
uniform vec2 canvas_size = vec2(1920.0, 1080.0);
uniform vec2 center = vec2(960.0, 306.0);
uniform float k = 0.0;
uniform float grow = 0.0;
uniform float disc_r = 1.6;
uniform float gild = 0.0;
uniform float burn = 0.0;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
// 全暖色调色板（2026-11-30 维护者：不要绿/蓝，但颜色要多）：
// 绯红、朱红、橘、琥珀、金、奶油、蜜桃、珊瑚、酒红——九块平涂，靠黑边分开。
vec3 palette(float h) {
	if (h < 0.13) return vec3(0.78, 0.14, 0.10);
	if (h < 0.28) return vec3(0.95, 0.27, 0.11);
	if (h < 0.44) return vec3(0.98, 0.45, 0.09);
	if (h < 0.58) return vec3(1.00, 0.62, 0.15);
	if (h < 0.70) return vec3(1.00, 0.80, 0.34);
	if (h < 0.82) return vec3(1.00, 0.88, 0.64);
	if (h < 0.91) return vec3(1.00, 0.69, 0.50);
	if (h < 0.97) return vec3(0.97, 0.50, 0.47);
	return vec3(0.66, 0.16, 0.14);
}
void fragment() {
	vec2 px = UV * canvas_size;
	vec2 p = px - center;
	float r = length(p);
	// 冲击瞬间整张放射图从中心往外顶一下（sc 0.80→1.0），像镜头被推开
	float sc = mix(0.95, 1.0, grow);
	float rn = r / 1200.0 / sc;
	float a01 = atan(p.y, p.x) / 6.2831853 + 0.5;
	float N = 36.0;
	float band = a01 * N;
	float bi = floor(band);
	float fr = fract(band);
	float h1 = hash(vec2(bi, 7.0));
	float h2 = hash(vec2(bi, 19.0));
	float bw = mix(0.40, 0.50, h2);
	float e = abs(fr - 0.5);
	float inside = 1.0 - smoothstep(bw, bw + 0.02, e);
	// 底色永远铺满（参考图整帧都是颜色，没有透出来的地方）
	vec3 c = mix(vec3(0.90, 0.36, 0.08), palette(h1), inside);
	// 一部分带整条压成黑色宽楔（参考图里大片黑刀），冲击力主要来自这些黑块
	float blackband = step(0.80, hash(vec2(bi, 47.0)));
	c = mix(c, vec3(0.022, 0.016, 0.020), blackband * inside);
	// 带与带之间的黑描边（参考图每块颜色都有粗黑边）
	float outline = smoothstep(bw - 0.055, bw, e);
	c = mix(c, vec3(0.03, 0.02, 0.03), outline);
	// 色差：黑边两侧一边挂金、一边挂绯红（全暖色，不用青蓝），模拟冲击帧的色散
	float side = step(0.5, fr) * 2.0 - 1.0;
	vec3 frc = mix(vec3(1.0, 0.82, 0.38), vec3(0.92, 0.16, 0.16), side * 0.5 + 0.5);
	float fringe = smoothstep(bw - 0.045, bw - 0.010, e) * (1.0 - smoothstep(bw + 0.005, bw + 0.030, e));
	c = mix(c, frc, fringe * 0.55);
	// 部分带中间再来一根细黑丝
	float hair = step(0.88, hash(vec2(bi, 31.0))) * (1.0 - smoothstep(0.015, 0.04, e));
	c = mix(c, vec3(0.03, 0.02, 0.03), hair);
	// 中心黑菱形核（参考图中心就是一块黑）
	float dia = abs(p.x) + abs(p.y) * 1.18;
	c = mix(c, vec3(0.02, 0.015, 0.02), 1.0 - smoothstep(58.0, 88.0, dia / max(sc, 0.35)));
	// 墨点：只留少量大墨块点缀，减弱墨渍感（不再是满屏墨斑）
	float sp = step(0.91, noise(px * 0.016)) * smoothstep(0.22, 0.55, rn);
	sp = max(sp, step(0.960, noise(px * 0.055)) * smoothstep(0.34, 0.66, rn) * 0.6);
	c = mix(c, vec3(0.03, 0.02, 0.03), sp * 0.55);
	// 收尾：整帧镀金（不是变黑）——亮处更亮，暗处压成暖褐
	float g = dot(c, vec3(0.299, 0.587, 0.114));
	vec3 gold = vec3(1.0, 0.80, 0.36) * (0.45 + 0.75 * g);
	c = mix(c, gold, clamp(gild, 0.0, 1.0) * 0.90);
	// 直接盖满：扩张中的圆盘之外才透明，盘内一律不透明（参考图就是一整帧覆盖）
	float disc = 1.0 - smoothstep(disc_r - 0.06, disc_r, rn);
	float wave = exp(-pow((rn - disc_r * 0.97) / 0.030, 2.0)) * (1.0 - smoothstep(1.25, 1.55, disc_r));
	c = mix(c, vec3(1.0, 0.97, 0.88), wave * 0.9);
	float alpha = max(k * disc, wave);
	float bn = noise(px * 0.02 + vec2(11.0, 5.0)) * 0.7 + noise(px * 0.06 + vec2(3.0, 9.0)) * 0.3;
	float bthr = mix(1.30, -0.15, clamp(burn, 0.0, 1.0));
	float keep = 1.0 - smoothstep(bthr - 0.06, bthr + 0.06, bn);
	alpha *= keep;
	COLOR = vec4(c, clamp(alpha, 0.0, 1.0));
}"

const INK_SHADER := "
shader_type canvas_item;
uniform vec2 canvas_size = vec2(1920.0, 1080.0);
uniform vec2 center = vec2(960.0, 306.0);
uniform float disc_r = 1.6;
uniform float gild = 0.0;
uniform float burn = 0.0;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
	return noise(p) * 0.55 + noise(p * 2.3) * 0.28 + noise(p * 5.1 + 3.0) * 0.17;
}
void fragment() {
	vec2 px = UV * canvas_size;
	vec2 p = px - center;
	float r = length(p);
	float rn = r / 1200.0;
	float a01 = atan(p.y, p.x) / 6.2831853 + 0.5;
	// ---- 粗黑笔触：沿半径拉长的楔形，边缘用噪声啃出毛刺 ----
	float n = 44.0;
	float f = a01 * n;
	float idx = floor(f);
	float fr = f - idx;
	float h1 = hash(vec2(idx, 5.0));
	float h2 = hash(vec2(idx, 17.0));
	float wob = noise(vec2(idx * 2.3, rn * 18.0)) * 0.6 + noise(vec2(idx * 5.1, rn * 6.0)) * 0.4;
	float w = mix(0.10, 0.78, h1);
	float halfw = w * (0.26 + 0.40 * wob);
	float stroke = (1.0 - smoothstep(halfw * 0.70, halfw, abs(fr - 0.5)))
		* step(0.38, h2)
		* smoothstep(0.03, 0.18, rn)
		* (1.0 - smoothstep(mix(0.42, 0.98, h1), 1.12, rn));
	// ---- 细黑丝：更高频的一层，只取很少数，做参考图那种密而碎的线 ----
	float n2 = 170.0;
	float f2 = a01 * n2;
	float idx2 = floor(f2);
	float fr2 = f2 - idx2;
	float g1 = hash(vec2(idx2, 29.0));
	float g2 = hash(vec2(idx2, 53.0));
	float w2 = mix(0.05, 0.30, g1);
	float hair = (1.0 - smoothstep(w2 * 0.6, w2, abs(fr2 - 0.5)))
		* step(0.72, g2)
		* smoothstep(0.10, 0.30, rn)
		* (1.0 - smoothstep(0.70, 1.05, rn));
	// ---- 撕边：画面外圈的黑，边缘被噪声咬碎 ----
	float rim = smoothstep(0.66, 0.99, rn + (fbm(vec2(a01 * 9.0, 1.7)) - 0.5) * 0.26);
	// ---- 墨点飞溅：三级噪声取阈值，越靠外越多；阈值抬高、浓度压低，减弱墨渍 ----
	float sp = smoothstep(0.66, 0.76, noise(px * 0.030))
		* smoothstep(0.64, 0.78, noise(px * 0.095 + 7.0))
		* smoothstep(0.18, 0.55, rn);
	// ---- 细碎墨屑：用不规则噪声撒点，替代规则网点，避免整屏出现格子纹理 ----
	float ht = smoothstep(0.74, 0.90, noise(px * 0.22 + 3.0))
		* step(0.56, noise(px * 0.018 + 13.0)) * smoothstep(0.25, 0.60, rn) * 0.5;
	float grain = noise(px * 0.11) * 0.5 + noise(px * 0.28) * 0.5;
	float a = (stroke * 0.92 + hair * 0.55 + rim * 0.95 + sp * 0.45 + ht * 0.24);
	a += step(0.90, grain) * 0.08;
	a *= (1.0 - clamp(gild, 0.0, 1.0) * 0.85);
	a *= 1.0 - smoothstep(disc_r - 0.06, disc_r, rn);
	float bn = noise(p * 0.02 + vec2(11.0, 5.0)) * 0.7 + noise(p * 0.06 + vec2(3.0, 9.0)) * 0.3;
	float bthr = mix(1.30, -0.15, clamp(burn, 0.0, 1.0));
	float keep = 1.0 - smoothstep(bthr - 0.06, bthr + 0.06, bn);
	float ash = smoothstep(bthr - 0.14, bthr, bn) * (1.0 - smoothstep(bthr, bthr + 0.06, bn));
	vec3 col = mix(vec3(0.012, 0.014, 0.020), vec3(1.0, 0.84, 0.46), ash * 0.85);
	a = clamp(a, 0.0, 0.90) * keep;
	COLOR = vec4(col, a);
}"

## 顶层：爆闪时溢出到弹窗上的那一点暖光（加法，亮度很低，不挡字）。
const BLOOM_SHADER := "
shader_type canvas_item;
render_mode blend_add;
uniform vec2 canvas_size = vec2(1920.0, 1080.0);
uniform vec2 center = vec2(960.0, 306.0);
uniform float k = 0.0;
uniform float flash = 0.0;
void fragment() {
	vec2 p = UV * canvas_size - center;
	float r = length(p);
	float bloom = exp(-r / 340.0) * 0.06 * k;
	float fl = exp(-r / 1100.0) * flash;
	COLOR = vec4(vec3(1.0, 0.90, 0.74) * (bloom + fl), 1.0);
}"

var _t := 0.0
var _done := false
var _rays_mat: ShaderMaterial
var _ink_mat: ShaderMaterial
var _bloom_mat: ShaderMaterial
var _mote_layer: Node2D
var _drop_layer: Node2D
var _dot_tex: Texture2D
var _parts: Array = []
var _rng := RandomNumberGenerator.new()
var _burst_done := false


func _ready() -> void:
	_rng.seed = 20261127
	_dot_tex = _make_dot()
	add_to_group("victory_ink_fx")
	_build()


func _build() -> void:
	_rays_mat = _shader_rect("rays", 0, RAYS_SHADER)      # 有效 z=105：盖在弹窗上
	_ink_mat = _shader_rect("ink", 1, INK_SHADER)
	_drop_layer = Node2D.new()
	_drop_layer.z_index = 2
	add_child(_drop_layer)
	_mote_layer = Node2D.new()
	_mote_layer.z_index = 2
	add_child(_mote_layer)
	_bloom_mat = _shader_rect("bloom", 3, BLOOM_SHADER)


func _shader_rect(node_name: String, z: int, code: String) -> ShaderMaterial:
	var rect := ColorRect.new()
	rect.name = node_name
	rect.position = Vector2.ZERO
	rect.size = Vector2(DESIGN_W, DESIGN_H)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.z_index = z
	var sh := Shader.new()
	sh.code = code
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("canvas_size", Vector2(DESIGN_W, DESIGN_H))
	mat.set_shader_parameter("center", center)
	rect.material = mat
	add_child(rect)
	return mat


## 截图/回归专用：把时间轴直接拨到 t 并立刻应用（截图脚本用，避免帧率影响采样时刻）。
func debug_seek(t: float) -> void:
	_t = t
	_apply(0.0)


func _process(delta: float) -> void:
	if _done:
		return
	_t += delta
	_apply(delta)


func _apply(delta: float) -> void:
	# 扩散：0→0.55s 里圆盘半径 disc_r 从 0.02 涨到 1.58（铺满整屏），前沿带一圈亮光；
	# 同时整张图从中心往外顶一下（grow），0.02–0.30s 一次白闪。
	# 1.05–1.60s 整帧镀金，1.58–2.42s 碎成金屑露出结算窗。
	var grow := _ease_out(_ramp(_t, 0.0, 0.30))
	var k := _ramp(_t, 0.00, 0.05)
	var flash := _pulse(_t, 0.02, 0.22) * 0.30
	var gild := _ramp(_t, 1.05, 1.60)
	var burn := _ramp(_t, T_ERODE0, T_ERODE1) * 1.20
	_rays_mat.set_shader_parameter("k", k)
	_rays_mat.set_shader_parameter("grow", grow)
	var disc_r := lerpf(0.02, 1.58, _ramp(_t, 0.0, 0.80))
	_rays_mat.set_shader_parameter("disc_r", disc_r)
	_rays_mat.set_shader_parameter("gild", gild)
	_rays_mat.set_shader_parameter("burn", burn)
	_ink_mat.set_shader_parameter("disc_r", disc_r)
	_ink_mat.set_shader_parameter("gild", gild)
	_ink_mat.set_shader_parameter("burn", burn)
	_bloom_mat.set_shader_parameter("k", (1.0 - _ramp(_t, 0.0, 0.55)))
	_bloom_mat.set_shader_parameter("flash", flash)

	if not _burst_done and _t >= T_BURST1 * 0.8:
		_burst_done = true
		_burst()
	_step_parts(delta)

	modulate.a = 1.0 - _ramp(_t, T_FADE0, T_END)
	if _t >= T_END:
		_done = true
		queue_free()


## 火星与墨屑：从中心按角度飞出去的"碎屑"，是集中线爆闪的收尾。
func _burst() -> void:
	for i in range(30):
		var s := Sprite2D.new()
		s.texture = _dot_tex
		var mat := CanvasItemMaterial.new()
		mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		s.material = mat
		s.modulate = Color(1.0, 0.70, 0.28, 1.0) if i % 3 != 0 else Color(1.0, 0.96, 0.86, 1.0)
		var ang := _rng.randf_range(-PI, PI)
		var spd := _rng.randf_range(340.0, 950.0)
		s.position = center + Vector2(cos(ang), sin(ang)) * _rng.randf_range(10.0, 80.0)
		var sc := _rng.randf_range(0.10, 0.26)
		s.scale = Vector2(sc * 2.6, sc * 0.7)
		s.rotation = ang
		_mote_layer.add_child(s)
		_parts.append({
			"s": s, "v": Vector2(cos(ang), sin(ang)) * spd,
			"g": 110.0, "life": _rng.randf_range(0.32, 0.70), "age": 0.0, "a0": 0.95,
		})
	for i in range(22):
		var s := Sprite2D.new()
		s.texture = _dot_tex
		s.modulate = Color(0.03, 0.03, 0.05, 1.0)
		var ang := _rng.randf_range(-PI, PI)
		var spd := _rng.randf_range(140.0, 460.0)
		s.position = center + Vector2(cos(ang), sin(ang)) * _rng.randf_range(50.0, 240.0)
		var sc := _rng.randf_range(0.06, 0.18)
		s.scale = Vector2(sc, sc * 1.5)
		s.rotation = ang
		_drop_layer.add_child(s)
		_parts.append({
			"s": s, "v": Vector2(cos(ang), sin(ang)) * spd,
			"g": 640.0, "life": _rng.randf_range(0.45, 0.85), "age": 0.0, "a0": 0.95,
		})


func _step_parts(delta: float) -> void:
	var i := _parts.size() - 1
	while i >= 0:
		var p: Dictionary = _parts[i]
		p["age"] = float(p["age"]) + delta
		var age := float(p["age"])
		var life := float(p["life"])
		if age >= life:
			var s: Node = p["s"]
			if is_instance_valid(s):
				s.queue_free()
			_parts.remove_at(i)
			i -= 1
			continue
		var s2: Sprite2D = p["s"]
		if not is_instance_valid(s2):
			_parts.remove_at(i)
			i -= 1
			continue
		var v: Vector2 = p["v"]
		v.y += float(p["g"]) * delta
		v *= 0.985
		p["v"] = v
		s2.position += v * delta
		var k := 1.0 - age / life
		s2.modulate.a = float(p["a0"]) * (k if k > 0.0 else 0.0)
		i -= 1


## 48x48 柔光点（sqr falloff）：火星/墨屑共用，运行时生成，不占资源。
func _make_dot(size: int = 48) -> Texture2D:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var c := float(size - 1) * 0.5
	for y in range(size):
		for x in range(size):
			var d := Vector2(float(x) - c, float(y) - c).length() / c
			var a := clampf(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a * a))
	return ImageTexture.create_from_image(img)


static func _ramp(t: float, a: float, b: float) -> float:
	if b <= a:
		return 1.0 if t >= b else 0.0
	return clampf((t - a) / (b - a), 0.0, 1.0)


static func _ease_out(x: float) -> float:
	var k := 1.0 - clampf(x, 0.0, 1.0)
	return 1.0 - k * k * k


## 单峰脉冲：t 在 [a,b] 内先升后降，峰在 0.3 处。
static func _pulse(t: float, a: float, b: float) -> float:
	if t <= a or t >= b:
		return 0.0
	var k := (t - a) / (b - a)
	if k < 0.3:
		return k / 0.3
	return 1.0 - (k - 0.3) / 0.7