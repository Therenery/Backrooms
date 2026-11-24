shader_type canvas_item;
// 全屏后处理：轻微胶片颗粒 + 暗角 + 一层很淡的分级（暗部抬升 / 色偏 / 饱和）。
// 所有强度都由脚本按层传入，默认值低到不仔细看看不出来。
// 屏幕纹理用 hint_screen_texture，Godot 4 里这是唯一可靠的取法。

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
// 默认全部关闭：这一层只做调色。颗粒/暗角/色差由 apply_grade 按层传入，
// 需要录像带观感时再打开。
uniform float grain = 0.0;
uniform float vignette = 0.02;
uniform vec3 tint = vec3(1.0);
uniform float lift = 0.01;
uniform float saturation = 0.95;
uniform float contrast = 1.04;
// 色差：红蓝通道沿水平轴微微错开，模拟镜头色散。0=关，1=满档（位移约 1.3 像素）。
// 由画质档位经 level.grade["ca"] 传入；默认关。
uniform float ca = 0.0;

// 便宜的哈希噪声。用屏幕坐标 + 时间偏移，逐帧变化，看起来像胶片颗粒。
float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	// 色差：越靠画面边缘错位越明显（镜头边缘色散比中心强），中心几乎为零。
	vec2 ca_center = SCREEN_UV - 0.5;
	float edge = clamp(length(ca_center) * 1.4, 0.0, 1.0);
	vec2 off = vec2(ca * 0.0013 * edge, 0.0);
	vec3 src;
	if (ca > 0.0) {
		src.r = texture(screen_tex, SCREEN_UV + off).r;
		src.g = texture(screen_tex, SCREEN_UV).g;
		src.b = texture(screen_tex, SCREEN_UV - off).b;
	} else {
		src = texture(screen_tex, SCREEN_UV).rgb;
	}

	// 分级：色偏 + 暗部抬升，模拟 LUT 的胶片底
	vec3 c = src * tint + lift * (1.0 - src);
	c = (c - 0.5) * contrast + 0.5;
	float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
	c = mix(vec3(l), c, saturation);

	// 颗粒：暗部多、亮部少，避免高光发脏
	float n = hash(SCREEN_UV * vec2(1920.0, 1080.0) + vec2(TIME * 41.0, TIME * 23.0)) - 0.5;
	c += n * grain * (0.45 + 0.55 * (1.0 - clamp(l, 0.0, 1.0)));

	// 暗角：椭圆距离，四角最多压暗 vignette
	vec2 uv = (SCREEN_UV - 0.5) * vec2(1.0, 0.82);
	float d = length(uv);
	float v = smoothstep(0.42, 0.80, d);
	c *= 1.0 - v * vignette;

	COLOR = vec4(clamp(c, 0.0, 1.0), 1.0);
}
