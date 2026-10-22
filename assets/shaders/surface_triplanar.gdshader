shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// 墙面/地面/天花的通用 PBR 表面材质。
//
// 为什么用三平面（triplanar）投影而不是 UV：
// 程序化生成的几何是轴向面（地板 y 恒定、墙 x 或 z 恒定）。如果用普通 UV，
// 水平面的 v 分量会取到恒定的 y，纹理在一个方向上被拉成无限长——
// 表现就是"地面沿着视线方向被拉成一根根长条"。
// 按世界坐标投影就彻底没有这个问题，而且平铺尺度天然是真实尺寸（米）。

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D rough_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

// 一张贴图铺多少米（真实尺寸：壁纸 1.2、矿棉板 1.2、地毯 2.0 …）
uniform float tile_meters = 2.0;
// 层配色，乘在贴图上当作染色
uniform vec3 tint : source_color = vec3(1.0, 1.0, 1.0);
uniform float normal_strength : hint_range(0.0, 4.0) = 1.0;
uniform float rough_scale : hint_range(0.0, 2.0) = 1.0;
uniform float specular : hint_range(0.0, 1.0) = 0.22;

// 采样三个轴向的投影，按 |法线| 加权混合
vec3 tri_albedo(vec3 p, vec3 w) {
	vec3 cx = texture(albedo_tex, p.zy).rgb;
	vec3 cy = texture(albedo_tex, p.xz).rgb;
	vec3 cz = texture(albedo_tex, p.xy).rgb;
	return cx * w.x + cy * w.y + cz * w.z;
}

float tri_rough(vec3 p, vec3 w) {
	float cx = texture(rough_tex, p.zy).r;
	float cy = texture(rough_tex, p.xz).r;
	float cz = texture(rough_tex, p.xy).r;
	return cx * w.x + cy * w.y + cz * w.z;
}

varying vec3 v_world_pos;
varying vec3 v_world_normal;

void vertex() {
	// Godot 4 的 fragment 里没有 WORLD_POSITION，必须自己算好传过去
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// 重要：NORMAL 在 fragment 里是视图空间的，三平面投影需要世界空间法线。
	// 不变换到世界空间的话，转动摄像头时权重会跟着变，纹理就被拉成长条。
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	// 用世界坐标做投影，所以面朝向、物体位移都不会让贴图跑位
	vec3 p = v_world_pos / max(tile_meters, 0.01);

	// 三平面权重：**必须用世界空间法线**（v_world_normal），不能用 NORMAL。
	// NORMAL 在 fragment 里是视图空间的，随摄像头旋转而变化，
	// 会导致贴图在某些视角被拉成长条。
	// 指数取 8：平整的轴向面几乎只用对应轴的投影（不会三个方向互相糊），
	// 掠射角下也能平滑过渡。
	vec3 wn = abs(v_world_normal);
	vec3 w = pow(wn, vec3(8.0));
	w /= max(w.x + w.y + w.z, 0.0001);

	vec3 albedo = tri_albedo(p, w) * tint;
	float rough = tri_rough(p, w) * rough_scale;

	// 法线：按权重最大的轴取切线空间法线
	vec3 n = vec3(0.0, 0.0, 1.0);
	if (w.x > w.y && w.x > w.z) {
		n = texture(normal_tex, p.zy).rgb * 2.0 - 1.0;
	} else if (w.y > w.z) {
		n = texture(normal_tex, p.xz).rgb * 2.0 - 1.0;
	} else {
		n = texture(normal_tex, p.xy).rgb * 2.0 - 1.0;
	}
	n.xy *= normal_strength;

	ALBEDO = albedo;
	ROUGHNESS = clamp(rough, 0.04, 1.0);
	METALLIC = 0.0;
	NORMAL_MAP = n * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0;
	SPECULAR = specular;
}
