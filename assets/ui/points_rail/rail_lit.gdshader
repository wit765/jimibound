shader_type canvas_item;
// 积分轨道点亮着色器（重建版）：按 lit_count 点亮前 N 个节点圆心。
// 原文件随 assets 误删丢失，此为兼容重建；BattleScreen 当前 lit=null 未挂载。
uniform int lit_count : hint_range(0, 9) = 0;
uniform vec4 lit_color : source_color = vec4(1.0, 0.85, 0.3, 1.0);
uniform vec4 dim_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);

void fragment() {
	vec2 px = UV * vec2(1536.0, 1024.0);
	float cy = 1024.0 - 80.0 - clamp(float(lit_count), 0.0, 8.0) / 8.0 * (1024.0 - 160.0);
	float d = distance(px, vec2(768.0, cy));
	vec4 col = dim_color;
	if (d < 24.0 && lit_count > 0) {
		col = lit_color;
	}
	COLOR = col;
}
