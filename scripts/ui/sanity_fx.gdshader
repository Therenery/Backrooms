shader_type canvas_item;
// 低理智全屏后处理：UV 波动 + 模糊 + 散光星芒 + 棱镜色散 + 暗角脉动。
// 强度由 sanity_fx.gd 传入，上限压得很低（0.55）——目标是"发毛"，
// 到不了"头晕想吐"。

uniform float strength : hint_range(0.0, 1.0) = 0.0;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;

// 9 抽样高斯：中心 0.2，八个方向各 0.1，权重和为 1，不会把画面拉亮拉暗。
vec3 blur9(vec2 uv, float r) {
	vec3 c = texture(screen_tex, uv).rgb * 0.2;
	c += texture(screen_tex, uv + vec2(r, 0.0)).rgb * 0.1;
	c += texture(screen_tex, uv + vec2(-r, 0.0)).rgb * 0.1;
	c += texture(screen_tex, uv + vec2(0.0, r)).rgb * 0.1;
	c += texture(screen_tex, uv + vec2(0.0, -r)).rgb * 0.1;
	float d = r * 0.70710678;
	c += texture(screen_tex, uv + vec2(d, d)).rgb * 0.1;
	c += texture(screen_tex, uv + vec2(-d, d)).rgb * 0.1;
	c += texture(screen_tex, uv + vec2(d, -d)).rgb * 0.1;
	c += texture(screen_tex, uv + vec2(-d, -d)).rgb * 0.1;
	return c;
}

// 散光：眯眼时亮部会沿水平/竖直方向拖出光条。只取超过阈值的部分，
// 暗部不参与，所以不会把整个画面糊成灰雾。
vec3 streak(vec2 uv, vec2 dir, float r, float thresh) {
	vec3 acc = vec3(0.0);
	for (int i = 1; i <= 5; i++) {
		float fi = float(i);
		vec3 s = texture(screen_tex, uv + dir * r * fi).rgb;
		float l = max(max(s.r, s.g), s.b);
		float k = max(l - thresh, 0.0) / max(l, 0.001);
		acc += s * k * (1.0 - fi * 0.16);
	}
	return acc;
}

void fragment() {
	vec2 uv = SCREEN_UV;
	float t = TIME;

	// UV 波动：低频大波浪 + 高频小抖，幅度随强度走，最大约 6 像素的千分之六
	float wob = strength * 0.006;
	uv += vec2(
		sin(uv.y * 22.0 + t * 1.6) + 0.5 * sin(uv.y * 47.0 - t * 2.7),
		cos(uv.x * 19.0 - t * 1.3) + 0.5 * cos(uv.x * 41.0 + t * 2.2)
	) * wob;

	// 视觉模糊：越靠近归零越糊。半径按屏幕比例给，分辨率变了观感一致。
	float br = strength * 0.0085;
	vec3 col = blur9(uv, br);

	// 散光星芒：水平 + 竖直双向拖尾，模拟眯眼时亮部被拉成十字光条。
	// 阈值随强度下降，理智越低越多光源开始发光。
	float thresh = mix(0.62, 0.24, strength);
	float sr = strength * 0.020;
	vec3 glow = streak(uv, vec2(1.0, 0.0), sr, thresh)
		+ streak(uv, vec2(-1.0, 0.0), sr, thresh)
		+ streak(uv, vec2(0.0, 1.0), sr, thresh)
		+ streak(uv, vec2(0.0, -1.0), sr, thresh);
	col += glow * (strength * 0.95) * vec3(1.0, 0.97, 0.90);

	// 棱镜色散：从画面中心向外，红蓝通道朝相反方向错开，越靠边越明显。
	// 比单纯的水平色差更像隔着一层玻璃看东西。
	vec2 rc = uv - vec2(0.5);
	float pl = length(rc);
	vec2 pd = pl > 0.0001 ? rc / pl : vec2(0.0);
	float pr = strength * 0.016 * pl;
	col.r = texture(screen_tex, uv + pd * pr).r;
	col.g = texture(screen_tex, uv + pd * pr * 0.15).g;
	col.b = texture(screen_tex, uv - pd * pr).b;

	// 暗角：边缘压暗，呼吸式收放（比心跳慢，跟画面上的理智晕影错开）
	vec2 c = uv - vec2(0.5);
	float breath = 1.0 + 0.14 * sin(t * 2.1);
	float vig = smoothstep(0.92, 0.36, length(c) * breath);
	col *= mix(1.0, vig, strength * 0.7);

	COLOR = vec4(col, 1.0);
}
