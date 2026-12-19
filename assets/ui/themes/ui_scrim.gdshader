shader_type canvas_item;
// 模态遮罩：径向压暗，而不是一整块均匀纯黑。
// 均匀遮罩会让画面变成"蒙了层纱"，径向遮罩保留中心一点环境可见度，纵深更真实。
uniform vec4 scrim_tint : source_color = vec4(0.006, 0.012, 0.026, 1.0);
uniform float edge_alpha : hint_range(0.0, 1.0) = 0.76;
uniform float center_alpha : hint_range(0.0, 1.0) = 0.48;
uniform float radius : hint_range(0.2, 1.2) = 0.62;

void fragment() {
	vec2 p = (UV - vec2(0.5)) * vec2(1.0, 1.15);   // 轻微椭圆，贴合 16:9 画幅
	float d = length(p);
	float t = smoothstep(0.0, radius, d);
	COLOR = vec4(scrim_tint.rgb, mix(center_alpha, edge_alpha, t));
}
