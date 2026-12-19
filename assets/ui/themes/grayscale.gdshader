shader_type canvas_item;

// 灰度：用于「未复制」的妖姬映像（卡面显示为全灰）。
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	float g = dot(c.rgb, vec3(0.299, 0.587, 0.114));
	COLOR = vec4(vec3(g), c.a);
}