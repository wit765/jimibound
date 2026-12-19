shader_type canvas_item;
// 卡面全息辉光：边缘流光 + 轻暗角 + 缓慢扫描线，提升卡牌金属的"材质感"。
// 着色器作用在 TextureRect 上（卡图已 letterbox 居中），UV 边缘即卡框边缘。
uniform vec3 glow_color : source_color = vec3(0.90, 0.73, 0.32);
uniform float glow_strength : hint_range(0.0, 1.5) = 0.55;
uniform float edge_width : hint_range(0.01, 0.2) = 0.055;

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	// 到最近边的归一化距离（UV 空间 0..0.5）
	float ex = min(UV.x, 1.0 - UV.x);
	float ey = min(UV.y, 1.0 - UV.y);
	float edge = min(ex, ey);
	// 边缘光带：越靠边越亮
	float band = smoothstep(edge_width, 0.0, edge);
	// 沿纵向的呼吸流光
	float shimmer = 0.62 + 0.38 * sin(UV.y * 16.0 - TIME * 1.5);
	// 轻暗角，让卡面中央更聚焦
	float vig = smoothstep(0.0, 0.34, edge);
	vec3 base = tex.rgb * mix(0.85, 1.0, vig);
	// 缓慢扫描线（很弱），增强"能量流动"质感
	float scan = 0.97 + 0.03 * sin((UV.y + TIME * 0.05) * 600.0);
	base *= scan;
	vec3 glow = glow_color * band * glow_strength * shimmer;
	COLOR = vec4(base + glow, tex.a);
}
