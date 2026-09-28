shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

// 切出点：模拟显示错误 / z-fighting 式高频闪烁。
// 外观依赖观察者：位置(cam_pos)、朝向(cam_dir)、速度(cam_speed) 都会改变明灭图样。

uniform vec3 cam_pos;
uniform vec3 cam_dir;
uniform float cam_speed;
uniform float seed = 0.0;
uniform float strength = 1.0; // 生成/消失时的缩放
uniform vec4 tint : source_color = vec4(0.85, 0.8, 0.6, 1.0);

float hash(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

void fragment() {
	// 观察角度因子：视线越正对，闪烁越快；侧看时图样拉宽
	float facing = clamp(dot(normalize(cam_dir), -NORMAL), 0.0, 1.0);
	float speed_boost = clamp(cam_speed * 0.35, 0.0, 2.5);
	float t = TIME * (9.0 + 26.0 * facing + 18.0 * speed_boost) + seed * 37.0;

	// 观察者位置注入图样：移动时条带会"跟手"变化
	vec2 puv = UV + vec2(fract(cam_pos.x * 0.618 + cam_pos.z * 0.377), fract(cam_pos.y * 0.511)) * 0.55;

	// 水平切片错位：类似贴图重合打架
	float band = floor(puv.y * 24.0);
	float bjump = hash(vec2(band, floor(t))) - 0.5;
	float sx = puv.x + bjump * (0.24 + 0.38 * facing);

	// 两张"贴图"：A 是方格，B 是噪点，按时间随机切换显示谁
	float qa = step(0.5, fract(sx * 6.0 + band * 0.5)) ;
	float qb = hash(floor(vec2(sx * 18.0, puv.y * 24.0)) + floor(t * 1.7));
	float pick = step(0.5, hash(vec2(floor(t), seed)));
	float img = mix(qa, qb, pick);

	// RGB 轻分离（显示错误的色边）
	float split = 0.06 * (hash(vec2(band, floor(t * 2.2))) - 0.5);

	// 明灭：整体高频闪烁 + 偶发整段掉线（灭）
	float flick = smoothstep(0.25, 0.6, hash(vec2(floor(t * 2.7), band)));
	float blackout = step(0.12, hash(vec2(floor(t * 0.83), seed + 7.0)));

	vec3 col = mix(tint.rgb, tint.rgb.bgr, qb * 0.25) * (0.55 + 0.7 * img);
	col.r += split; col.b -= split;

	float alpha = (0.55 + 0.45 * img) * flick * blackout * strength;

	ALBEDO = col;
	ALPHA = alpha;
	EMISSION = col * 0.6;
}
