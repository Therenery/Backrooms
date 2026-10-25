shader_type canvas_item;
// 低理智全屏后处理：UV 轻微波动 + 色差 + 暗角脉动。
// 强度由 sanity_fx.gd 传入，上限压得很低（0.55）——目标是"发毛"，
// 到不了"头晕想吐"。

uniform float strength : hint_range(0.0, 1.0) = 0.0;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;

void fragment() {
	vec2 uv = SCREEN_UV;
	float t = TIME;

	// UV 波动：低频大波浪 + 高频小抖，幅度随强度走，最大约 6 像素的千分之六
	float wob = strength * 0.006;
	uv += vec2(
		sin(uv.y * 22.0 + t * 1.6) + 0.5 * sin(uv.y * 47.0 - t * 2.7),
		cos(uv.x * 19.0 - t * 1.3) + 0.5 * cos(uv.x * 41.0 + t * 2.2)
	) * wob;

	// 色差：红蓝两通道往两边拉，绿通道不动
	float ca = strength * 0.0022;
	vec3 col;
	col.r = texture(screen_tex, uv + vec2(ca, 0.0)).r;
	col.g = texture(screen_tex, uv).g;
	col.b = texture(screen_tex, uv - vec2(ca, 0.0)).b;

	// 暗角：边缘压暗，呼吸式收放（比心跳慢，跟画面上的理智晕影错开）
	vec2 c = uv - vec2(0.5);
	float breath = 1.0 + 0.14 * sin(t * 2.1);
	float vig = smoothstep(0.92, 0.36, length(c) * breath);
	col *= mix(1.0, vig, strength * 0.7);

	COLOR = vec4(col, 1.0);
}
