shader_type spatial;
render_mode cull_disabled;

// 麦浪：顶点轻摆
uniform float wind = 1.0;

void vertex() {
	float t = TIME * 0.8 + VERTEX.x * 0.5 + VERTEX.z * 0.35;
	float sway = sin(t) * 0.08 * wind * UV.y;
	VERTEX.x += sway;
	VERTEX.z += sway * 0.6;
}

void fragment() {
	ALBEDO = vec3(0.78, 0.64, 0.30) * (0.85 + 0.3 * UV.y);
	ROUGHNESS = 1.0;
}
