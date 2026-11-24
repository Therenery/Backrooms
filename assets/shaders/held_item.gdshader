shader_type spatial;
// 手持物专用着色：不参与场景光照。
//
// 场景里的灯 cull_mask 默认覆盖全部 20 层，手持物放哪一层都会被顶灯照到；
// L0 的环境光又有 0.7，最后整件东西烧成一个白块，形状全糊掉。
// 这里改成 unshaded，自己算一盏固定在视角左上方的 key 光 + 一盏右下的补光，
// 明暗关系跟着相机走，走到哪一层都一样，圆柱能看出弧面、刀能看出棱线。
//
// 金属件（不锈钢保温杯、刀、钥匙、硬币、电池、闹钟）不能只靠方向光：
// 金属没有漫反射，真实外观几乎全部来自环境反射，只给方向光会糊成一整块浅灰白。
// 这里补一个假环境（天顶冷白 → 地面近黑 的渐变）乘菲涅尔，让圆柱侧面拉出亮边、
// 中心压到中灰，形状才立得住。
render_mode unshaded, cull_back, depth_draw_opaque;

uniform vec4 albedo : source_color = vec4(0.8, 0.8, 0.8, 1.0);
uniform float roughness : hint_range(0.0, 1.0) = 0.55;
uniform float metallic : hint_range(0.0, 1.0) = 0.15;
// 介质（塑料、纸、布）的整体亮度系数：手里的东西要压到中灰偏亮，太亮会把轮廓吃掉。
uniform float exposure : hint_range(0.0, 1.0) = 0.30;
// 金属反射的绝对亮度。金属件不乘 exposure——反射本来就该比漫反射亮一档，
// 乘同一个系数会被压成灰饼。
uniform float env_gain : hint_range(0.0, 4.0) = 1.55;

void fragment() {
	vec3 n = normalize(NORMAL);
	vec3 view_dir = vec3(0.0, 0.0, 1.0);
	vec3 key_dir = normalize(vec3(-0.42, 0.62, 0.66));
	vec3 fill_dir = normalize(vec3(0.55, -0.30, 0.78));

	float key = max(dot(n, key_dir), 0.0);
	float fill = max(dot(n, fill_dir), 0.0);
	float ndv = clamp(dot(n, view_dir), 0.0, 1.0);
	float rim = pow(1.0 - ndv, 2.5);

	vec3 base = albedo.rgb;
	float m = clamp(metallic, 0.0, 1.0);

	// 金属几乎没有漫反射，把这一项压掉；非金属保持原样。
	// 环境项从 0.06 抬到 0.28：原来背光面是 base*0.06*0.20 = base*0.012，
	// 在明亮的走廊里就是一块纯黑，玩家会以为手里飘着一团黑雾。
	vec3 diffuse = base * (0.28 + 0.72 * key + 0.22 * fill) * (1.0 - 0.82 * m);

	float shininess = mix(120.0, 14.0, roughness);
	vec3 h = normalize(key_dir + view_dir);
	float spec = pow(max(dot(n, h), 0.0), shininess);
	vec3 spec_col = mix(vec3(0.30), base, m) * spec * mix(0.12, 0.95, m);

	// 假环境：上方是后室顶灯的暖白反射，下方是地毯的近黑。
	// 不要用冷蓝——走廊是暖黄的，冷反射会和物品自身的颜色打架，
	// 深红的消防斧会变成品红。
	vec3 env_sky = vec3(0.74, 0.71, 0.66);
	vec3 env_floor = vec3(0.045, 0.043, 0.040);

	// 竖直方向的天地分层。单靠 n.y 不够：竖直圆柱侧面的法线全部水平，
	// n.y 处处为 0，整根柱子会是一个颜色，钢杯看上去就是塑料杯。
	// reflect() 要的是入射方向（从眼睛指向片元），VERTEX 本身就是这个方向；
	// 取负会得到背向镜头的反射，方位角永远落在 ±π 附近，灯带就扫不到正面。
	vec3 r = reflect(normalize(VERTEX), n);
	float up = clamp(r.y * 0.5 + 0.5, 0.0, 1.0);
	vec3 env = mix(env_floor, env_sky, up * 0.55);

	// 水平方位的灯带反射：后室顶灯是一排灯管，钢面上会拉出竖向亮条。
	// 用反射方向的方位角取样，物体一转亮条就跟着扫过表面，像真的映着灯。
	// 越光滑亮条越窄，越粗糙越摊平。
	float az = atan(r.x, r.z);
	float sharp = mix(26.0, 5.0, roughness);
	float band1 = pow(max(cos(az - 0.62), 0.0), sharp);
	float band2 = pow(max(cos(az + 0.92), 0.0), sharp * 1.8);
	env += env_sky * (band1 * 0.95 + band2 * 0.40) * (0.35 + 0.65 * up);

	// 菲涅尔：正对视角反射弱、掠射角反射强，圆柱边缘因此有一道亮边。
	float fres = pow(1.0 - ndv, 4.0);
	// 粗糙度越高反射越糊、越暗。
	float refl_gain = mix(1.0, 0.30, roughness);
	vec3 env_col = env * (0.30 + 0.70 * fres) * refl_gain * m * env_gain;
	// 金属反射带自己的颜色：钢是冷灰、黄铜是暖黄、紫币是紫。
	// 这里只混一半，混满会把深色金属（消防斧的暗红）也拉成白灰。
	env_col *= mix(vec3(1.0), base, m * 0.55);

	vec3 lit = (diffuse + spec_col + base * rim * 0.10 * (1.0 - m)) * exposure;
	ALBEDO = lit + env_col;
	// 瓶装水这类透明件：albedo.a 小于 1 时走混合，其余物品仍是 1.0，
	// 观感和之前完全一致。
	ALPHA = albedo.a;
}
