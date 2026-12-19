extends Node2D
## 胜利特效「金涟·收束」：从中心涌出的金色涟漪环 + 一撮缓缓上浮的金尘。
##
## 从 BattleScreen 内联版抽成独立节点，好处有三个：
##   ① 首页设置里可以直接「试播」（原来只有水墨能试播）；
##   ② 和「冲击帧」合并时不用复制一份代码——BattleScreen 在同一中心同时挂两个节点，
##      金涟就跟着冲击帧从中心一起扩出去；
##   ③ 中心由调用方在 add_child 之前设置（结算页 = 奖杯，首页试播 = 屏幕中心）。
##
## 生命周期 1.7s，不循环、播完自毁；z 由父层决定。

const DESIGN_W := 1920.0
const DESIGN_H := 1080.0
const T_END := 1.7

## SDF 程序化圆环：锐利主环 + 宽柔光晕，任意半径都清晰（原 BattleScreen.CINE_RING_SHADER）。
const RING_SHADER := "
shader_type canvas_item;
render_mode blend_add;
uniform vec2 ring_center = vec2(960.0, 400.0);
uniform float ring_radius = 100.0;
uniform float ring_intensity = 0.0;
void fragment() {
	vec2 px = UV * vec2(1920.0, 1080.0);
	float d = distance(px, ring_center);
	float x = abs(d - ring_radius);
	float aa = 2.0;
	float core = 1.0 - smoothstep(7.0, 7.0 + aa, x);
	float glow = pow(max(0.0, 1.0 - x / 110.0), 2.4);
	vec3 gold = vec3(1.0, 0.84, 0.45);
	COLOR = vec4(gold * (core * 0.85 + glow * 0.45) * ring_intensity, 1.0);
}"

## 圆环中心（调用方在 add_child 之前设）。
var center := Vector2(960.0, 470.0)
## 终半径缩放：合并冲击帧时略微铺开一点，读起来是同一个东西扩出去。
var reach := 640.0
## 金尘数量。
var motes := 12

var _mat: ShaderMaterial
var _rng := RandomNumberGenerator.new()
var _t := 0.0
var _done := false
var _mote_list: Array = []


func _ready() -> void:
	_rng.seed = 20261121
	var rect := ColorRect.new()
	rect.position = Vector2.ZERO
	rect.size = Vector2(DESIGN_W, DESIGN_H)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = RING_SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	_mat.set_shader_parameter("ring_center", center)
	_mat.set_shader_parameter("ring_radius", 55.0)
	_mat.set_shader_parameter("ring_intensity", 0.0)
	rect.material = _mat
	add_child(rect)

	var tex: Texture2D = load("res://assets/ui/fx/fx_victory_mote_v1.png")
	if tex == null:
		return
	for i in range(motes):
		var m := Sprite2D.new()
		m.texture = tex
		var mm := CanvasItemMaterial.new()
		mm.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
		m.material = mm
		var side := -1.0 if i % 2 == 0 else 1.0
		var bx := center.x + side * _rng.randf_range(160.0, 520.0)
		var by := center.y + _rng.randf_range(-70.0, 90.0)
		var sc := _rng.randf_range(0.35, 0.75)
		m.position = Vector2(bx, by)
		m.scale = Vector2(sc, sc)
		m.modulate.a = 0.0
		add_child(m)
		_mote_list.append({
			"node": m, "y0": by, "rise": _rng.randf_range(70.0, 150.0),
			"delay": _rng.randf_range(0.0, 0.35), "peak": _rng.randf_range(0.45, 0.70),
		})


func _process(delta: float) -> void:
	if _done:
		return
	_t += delta
	# 环：0.16s 淡入，1.15s 扩到终半径，再 0.78s 淡出（与原金涟口径一致）。
	var grow := clampf(_t / 1.15, 0.0, 1.0)
	grow = 1.0 - pow(1.0 - grow, 3.0)
	_mat.set_shader_parameter("ring_radius", lerpf(55.0, reach, grow))
	var inten := 0.0
	if _t < 0.16:
		inten = _t / 0.16
	elif _t < 1.15:
		inten = 1.0
	else:
		inten = maxf(0.0, 1.0 - (_t - 1.15) / 0.78)
	_mat.set_shader_parameter("ring_intensity", inten * 0.95)

	for spec in _mote_list:
		var m: Sprite2D = spec["node"]
		if not is_instance_valid(m):
			continue
		var tt: float = _t - float(spec["delay"])
		if tt <= 0.0:
			m.modulate.a = 0.0
			continue
		var peak := float(spec["peak"])
		var a := 0.0
		if tt < 0.22:
			a = peak * (tt / 0.22)
		elif tt < 1.5:
			a = peak * (1.0 - (tt - 0.22) / 1.28)
		m.modulate.a = maxf(a, 0.0)
		m.position.y = float(spec["y0"]) - float(spec["rise"]) * clampf(tt / 1.3, 0.0, 1.0)

	if _t >= T_END:
		_done = true
		queue_free()


## 截图/回归用：把时间轴拨到 t 并立刻应用。
func debug_seek(t: float) -> void:
	_t = t
	_apply_seek()


func _apply_seek() -> void:
	var delta := 0.0
	_process(delta)