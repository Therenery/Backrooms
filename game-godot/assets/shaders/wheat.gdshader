shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

// 麦子：一张带 alpha 的麦秆贴图，用 alpha scissor 裁出形状，
// 顶点按高度做风摆。之前是纯色平面，看起来像一块块木板。

uniform sampler2D wheat_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform float wind = 1.0;
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.4;
uniform vec4 tint_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);

void vertex() {
	float t = TIME * 0.9 + VERTEX.x * 0.6 + VERTEX.z * 0.4;
	// 只有上半部分摆，根部不动
	float bend = UV.y * UV.y;
	VERTEX.x += sin(t) * 0.10 * wind * bend;
	VERTEX.z += cos(t * 0.8) * 0.06 * wind * bend;
}

void fragment() {
	vec4 c = texture(wheat_tex, UV);
	if (c.a < alpha_scissor) {
		discard;
	}
	ALBEDO = c.rgb * tint_color.rgb;
	ROUGHNESS = 0.92;
	SPECULAR = 0.1;
	// 双面软一点的法线，免得逆光时全黑
	NORMAL_MAP = vec3(0.5, 0.5, 1.0);
}
