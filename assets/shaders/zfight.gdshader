shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

// 切出点：显示错误 / 贴图重合式的"坏点"。
//
// 设计要点（按用户要求调过）：
//   1. **要黑，不要亮** —— 它是"一块坏掉的像素/一个洞"，不是发光特效。
//      所以整体比周围环境更暗，最亮也只有一点点灰。
//   2. **高频闪烁** —— 时隐时现、偶尔整块掉线（灭掉几帧）。
//   3. **融入环境** —— 边缘用噪声撕开，不是干净的几何形状；
//      整体透明度偏低，看起来像墙面上的一块脏/一个错觉。
uniform vec3 cam_pos;
uniform vec3 cam_dir;
uniform float cam_speed;
uniform float seed = 0.0;
uniform float strength = 1.0;      // 生成/消失时的淡入
uniform vec4 tint : source_color = vec4(0.02, 0.02, 0.025, 1.0);

float hash(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

void fragment() {
	// 观察角度：正对时闪得更凶
	float facing = clamp(dot(normalize(cam_dir), -NORMAL), 0.0, 1.0);
	float speed_boost = clamp(cam_speed * 0.35, 0.0, 2.5);
	float t = TIME * (11.0 + 30.0 * facing + 20.0 * speed_boost) + seed * 37.0;

	// 观察者位置注入图样：移动时图样会"跟手"
	vec2 puv = UV + vec2(fract(cam_pos.x * 0.618 + cam_pos.z * 0.377),
		fract(cam_pos.y * 0.511)) * 0.5;

	// 水平切片错位（贴图重合打架的感觉）
	float band = floor(puv.y * 22.0);
	float bjump = hash(vec2(band, floor(t))) - 0.5;
	float sx = puv.x + bjump * (0.18 + 0.34 * facing);

	// 内部图样：格子 + 噪点交替，都很暗（0.0 ~ 0.35）
	float qa = step(0.5, fract(sx * 6.0 + band * 0.5));
	float qb = hash(floor(vec2(sx * 20.0, puv.y * 22.0)) + floor(t * 1.7));
	float pick = step(0.5, hash(vec2(floor(t), seed)));
	float img = mix(qa, qb, pick);

	// 明灭：整体高频闪 + 偶发整段掉线
	float flick = smoothstep(0.20, 0.62, hash(vec2(floor(t * 3.1), band)));
	float blackout = step(0.10, hash(vec2(floor(t * 0.9), seed + 7.0)));

	// 撕裂边缘：用两层噪声把边界咬出不规则缺口，避免"干净的几何形状"
	float ex = smoothstep(0.0, 0.30, UV.x) * smoothstep(1.0, 0.70, UV.x);
	float ey = smoothstep(0.0, 0.30, UV.y) * smoothstep(1.0, 0.70, UV.y);
	float edge = ex * ey;
	float bite = hash(floor(puv * 26.0) + floor(t * 2.3));
	// 边缘处随机咬掉一块
	float torn = step(0.16, edge + (bite - 0.5) * 0.5);

	// 颜色：**暗，但不能暗到看不见**。
	// 太黑 + 太透明会变成完全隐形，玩家根本不知道这里有个切出点；
	// 所以要"能看出来的暗"——像墙上一块发黑、正在闪的坏点。
	float lum = 0.06 + 0.26 * img;
	vec3 col = tint.rgb * (0.5 + 2.0 * lum);

	// 极细的色边（很淡，不要变成霓虹）
	float split = 0.02 * (hash(vec2(band, floor(t * 2.2))) - 0.5);
	col.r += split; col.b -= split;

	// 透明度：够看清轮廓，又不会像贴上去的一块黑纸
	float alpha = (0.50 + 0.42 * img) * flick * blackout * torn * strength;

	ALBEDO = col;
	ALPHA = alpha;
	// 不发光：切出点不该自己亮起来
	EMISSION = vec3(0.0);
}
