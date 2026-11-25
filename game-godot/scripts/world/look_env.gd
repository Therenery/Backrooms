extends RefCounted
## LOOK2 —— 统一环境 / 后期管线。
##
## 全部层级的 WorldEnvironment 都从这里的配置表走，一处集中、各层复用：
##   · 色调映射 ACES（white 1.35）
##   · 辉光（阈值 1.0，只让灯具等高光泛光）
##   · SSAO / SSIL / SSR（SSR 仅湿地与瓷砖层）
##   · 体积雾（室内）或深度雾（露天）
##   · 每层各自的曝光、雾色温、分级（tint/lift/grain/vig）
##
## level.gd._make_env() 只是薄封装，真正的实现在 make_env()。
## 表里没写的层按 builder 兜底（BUILDER_LOOK），再没有就按雾色推淡色偏。

## 重点层画面基调表。字段：
##   exp 曝光 | contrast 对比 | sat 饱和 | tint 分级色偏 | fog_tint 雾色温覆盖
##   ssao 遮蔽强度 | vol 体积雾密度 | lift 暗部抬升 | grain 颗粒 | vig 暗角
##   ssr 屏幕空间反射 | glow 辉光强度
## 2026-10-26 LOOK2：新增 fog_tint（雾色温按层定调）与 ssr（湿地/瓷砖层开反射）。
const LOOK := {
	# L0 暖黄：潮湿地毯 + 荧光灯管的经典黄。
	# LOOK5：环境光倍率 0.95 → 0.58。0.95 是一层没有方向的白底光，
	# 把灯下的光池和灯之间的暗部一起抬平，整层看起来没有照明来源。
	# 压下去之后曝光补到 1.06，天花板的亮斑和地上的光池才浮得出来。
	# LOOK6：1.02 → 0.92。1.02 时走近墙面会直接过曝成一块纯黄，
	# 新做的墙纸霉斑、水痕和踢脚线全被吃掉；0.92 保留亮黄基调，
	# 同时让近墙的纸纹和污渍留在动态范围里。
	# 体积雾 0.011 → 0.030：二十米外透射只剩 0.55，走廊尽头自然化进黄雾里。
	"L0": {"exp": 0.92, "contrast": 1.03, "sat": 1.00, "tint": Color(1.00, 1.01, 0.97),
		"fog_tint": Color(0.98, 0.92, 0.76), "ssao": 1.55, "ssao_r": 0.55, "vol": 0.022,
		"vol_len": 64.0, "vol_aniso": 0.25, "vol_amb": 0.15,
		"depth_fog": true, "depth_fog_d": 0.006,
		"amb_mult": 0.44, "glow": 0.65, "glow_thr": 1.05,
		"lift": 0.012, "grain": 0.020, "vig": 0.13},
	# L1 灰绿：潮湿仓库的混凝土青灰。LOOK3：曝光与环境光同步抬一档。
	"L1": {"exp": 1.05, "contrast": 1.04, "sat": 0.92, "tint": Color(0.97, 1.00, 0.96),
		"fog_tint": Color(0.64, 0.70, 0.64), "ssao": 1.45, "vol": 0.012,
		"amb_mult": 1.15, "glow": 0.45,
		"lift": 0.010, "grain": 0.020, "vig": 0.17, "ssr": true},
	"L2": {"exp": 0.86, "tint": Color(1.01, 0.99, 0.95), "fog_tint": Color(0.55, 0.50, 0.44),
		"vol": 0.012, "ssao": 1.50, "grain": 0.022, "vig": 0.18},
	# L3 车站：冷白瓷砖，湿地反射
	"L3": {"exp": 0.90, "tint": Color(0.98, 1.00, 1.03), "ssao": 1.40, "vol": 0.010,
		"ssr": true, "grain": 0.020, "vig": 0.16},
	"L4": {"exp": 0.90, "tint": Color(0.99, 1.00, 1.02), "ssao": 1.35, "vol": 0.008},
	# L5 暖酒红：旅馆地毯与壁灯。SSIL 关闭（昏暗层收益低，1080p 实测省 ~2ms）
	# LOOK3：酒红地毯反照率只有 ~0.15，环境光倍率给到 1.15 才能压住死黑。
	"L5": {"exp": 1.05, "contrast": 1.04, "sat": 0.88, "tint": Color(1.03, 1.00, 0.96),
		"fog_tint": Color(0.72, 0.55, 0.48), "ssao": 1.45, "vol": 0.008, "ssil": false,
		"amb_mult": 1.45, "glow": 0.45,
		"lift": 0.010, "grain": 0.022, "vig": 0.18},
	# L6「熄灯」：Wiki 原文 "No light permeates the level"。曝光归零、环境光归零、
	# 雾/辉光/SSAO/颗粒/暗角全部关闭，保证截图与实机都是纯黑；导航交给声音。
	"L6": {"exp": 0.0, "tint": Color(1.0, 1.0, 1.0), "vol": 0.0, "ssao": 0.0,
		"glow": 0.0, "lift": 0.0, "grain": 0.0, "vig": 0.0},
	# L7 海洋：水面反射 + 冷青分级；雾用见下方的 ocean 分支单独加强。
	"L7": {"ssr": true, "exp": 0.95, "tint": Color(0.92, 0.98, 1.04),
		"fog_tint": Color(0.55, 0.75, 0.85), "grain": 0.016, "vig": 0.16},
	"L8": {"exp": 1.00, "tint": Color(1.00, 0.98, 0.94), "amb_mult": 4.0},
	"L9": {"exp": 1.05, "tint": Color(0.97, 0.99, 1.04), "amb_mult": 1.50},
	# L10 麦田：阴天正午。曝光与环境光按「厚云层下的漫射天光」抬一档，
	# 定向光不刺眼，谷仓里的马灯才有可见的光池。
	"L10": {"exp": 0.95, "tint": Color(0.99, 1.00, 0.97), "amb_mult": 1.35},
	# L11 黄昏城市：原页图片是蓝天薄云，街灯与店面灯已经点亮，留一点冷青。
	"L11": {"exp": 1.04, "contrast": 1.04, "sat": 0.98, "tint": Color(0.98, 0.99, 1.03),
		"ssao": 1.15, "vol": 0.0, "lift": 0.010, "grain": 0.016, "vig": 0.13},
	# L37 泳池 / L268 浴室：白瓷砖 + 水面反射
	"L37": {"ssr": true, "exp": 0.92, "tint": Color(0.97, 1.00, 1.04), "vol": 0.009},
	"L268": {"ssr": true, "exp": 0.92, "tint": Color(0.97, 1.00, 1.04), "vol": 0.009},
	"L601": {"exp": 0.86, "tint": Color(1.00, 0.98, 0.94)},
	"L404": {"exp": 0.88, "tint": Color(0.99, 0.99, 1.02), "amb_mult": 1.50},
}

## builder 兜底基调。层表 LOOK 里的条目优先于这里。
const BUILDER_LOOK := {
	# 车库：冷白荧光灯 + 湿水泥地面反射
	"garage": {"exp": 0.90, "tint": Color(0.98, 1.00, 1.03), "fog_tint": Color(0.82, 0.86, 0.90),
		"ssao": 1.45, "vol": 0.010, "ssr": true, "grain": 0.020, "vig": 0.17},
	"office": {"exp": 0.90, "tint": Color(0.99, 1.00, 1.01), "ssao": 1.35, "vol": 0.008},
	"pipes": {"exp": 0.86, "tint": Color(1.01, 0.98, 0.94), "vol": 0.012, "ssao": 1.50},
	"hotel": {"exp": 0.86, "tint": Color(1.02, 1.00, 0.96), "ssao": 1.45, "vol": 0.008},
	"corridor": {"exp": 0.88, "tint": Color(1.00, 1.00, 0.98), "vol": 0.010},
	"warehouse": {"exp": 0.88, "tint": Color(0.99, 1.00, 0.97), "vol": 0.010},
}

## L11 的薄云贴图。ProceduralSkyMaterial.sky_cover 需要一张带 alpha 的云图；
## 这里用固定种子噪声生成一张 RGBA 贴图，alpha 就是云量。
## 同一云量只生成一次，后续进层直接复用。
static var _city_cloud_cache := {}

static func _city_cloud_texture(cover: float) -> Texture2D:
	var key := str(int(clampf(cover, 0.05, 0.95) * 100.0))
	if _city_cloud_cache.has(key):
		return _city_cloud_cache[key]
	var n := FastNoiseLite.new()
	n.seed = 20261026
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX
	n.frequency = 0.010
	n.fractal_octaves = 4
	var size := 192
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var lo := 1.0 - clampf(cover, 0.05, 0.95)
	for y in range(size):
		for x in range(size):
			var v := 0.5 + 0.5 * n.get_noise_2d(float(x), float(y))
			var a := clampf((v - lo) / maxf(cover, 0.01), 0.0, 1.0)
			a = a * a * (3.0 - 2.0 * a) * 0.85
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
	var tex := ImageTexture.create_from_image(img)
	_city_cloud_cache[key] = tex
	return tex

static func make_env(lv: Node3D) -> void:
	var def: Dictionary = lv.def
	var builder: String = str(def.get("builder", "maze"))
	# 有 outdoor_kit 的露天层按 kit 选美术基调。L7 的 builder 仍是旧的 "water"，
	# 但分块几何实际是 ocean；不按 kit 走会拿到室内水层的雾与天空。
	if bool(def.get("outdoor", false)) and def.has("outdoor_kit"):
		builder = str(def.get("outdoor_kit"))
	# 分块层会把 builder 改成 "chunk"，美术基调仍应按原层型（cave/mountain/abstract）走。
	var visual_builder := builder
	if builder == "chunk":
		visual_builder = str(def.get("outdoor_kit", def.get("builder", "maze")))
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env_node.environment = env
	lv.add_child(env_node)
	lv.env_node = env_node
	lv.env = env
	var lid := str(def.get("id", ""))
	var fogc: Color = def.get("fog", Color(0.2, 0.2, 0.2))
	var outdoor: bool = def.get("outdoor", false)
	# ---- 画面基调：层表 > builder 表 > 雾色推断 ----
	# 注意 duplicate()：const 字典是只读的，直接 get 出来写键会崩（L5 实测踩坑）。
	# LOOK3：look 的解析提前到环境光之前——层表现在还能覆盖 amb_mult 等灯光参数。
	var look: Dictionary = BUILDER_LOOK.get(builder, {}).duplicate()
	for k in LOOK.get(lid, {}):
		look[k] = LOOK[lid][k]
	if outdoor:
		var sky := Sky.new()
		var sm := ProceduralSkyMaterial.new()
		match visual_builder:
			"field":
				# 原页：overcast, leaden sky。天空没有可见日面，光从整片云层下来。
				sm.sky_top_color = def.get("sky_top", Color(0.33, 0.35, 0.38))
				sm.sky_horizon_color = def.get("sky_horizon", Color(0.50, 0.52, 0.53))
				sm.ground_bottom_color = Color(0.26, 0.28, 0.17)
				sm.ground_horizon_color = Color(0.47, 0.49, 0.43)
				sm.sun_angle_max = 0.0
			"city":
				sm.sky_top_color = def.get("sky_top", Color(0.05, 0.07, 0.12))
				sm.sky_horizon_color = def.get("sky_horizon", Color(0.16, 0.20, 0.30))
				# 原页图片说明是「blue sky streaked with thin clouds」：
				# ProceduralSkyMaterial 的 sky_cover 要一张带 alpha 的云图，
				# 用确定性噪声现场生成，云量由层定义的 cloud_cover 控制。
				sm.sky_cover = _city_cloud_texture(float(def.get("cloud_cover", 0.60)))
				sm.sky_cover_modulate = def.get("sky_cover_col",
					Color(0.90, 0.93, 0.96))
				# 地面半球要和天空地平线接得上，否则远处地面一断，露出的
				# 是一块死黑，看起来像城市悬在虚空里。
				sm.ground_bottom_color = Color(0.20, 0.21, 0.22)
				sm.ground_horizon_color = Color(0.46, 0.49, 0.52)
			"suburb":
				sm.sky_top_color = def.get("sky_top", Color(0.015, 0.02, 0.035))
				sm.sky_horizon_color = def.get("sky_horizon", Color(0.06, 0.07, 0.11))
				sm.ground_bottom_color = Color(0.02, 0.025, 0.04)
				sm.ground_horizon_color = Color(0.05, 0.06, 0.09)
			"toon":
				sm.sky_top_color = def.get("sky_top", Color(0.55, 0.5, 0.38))
				sm.sky_horizon_color = def.get("sky_horizon", Color(0.78, 0.72, 0.55))
			"mountain":
				sm.sky_top_color = def.get("sky_top", Color(0.35, 0.42, 0.52))
				sm.sky_horizon_color = def.get("sky_horizon", Color(0.55, 0.62, 0.72))
				sm.ground_bottom_color = Color(0.40, 0.45, 0.50)
				sm.ground_horizon_color = Color(0.55, 0.60, 0.68)
			"abstract":
				# L404 的异常天光：上方暗紫、地平线暗红，和 col_wall / fog 同一套色。
				sm.sky_top_color = def.get("sky_top", Color(0.10, 0.03, 0.10))
				sm.sky_horizon_color = def.get("sky_horizon", Color(0.42, 0.06, 0.10))
				sm.ground_bottom_color = Color(0.05, 0.02, 0.05)
				sm.ground_horizon_color = Color(0.24, 0.05, 0.08)
			"cruise":
				sm.sky_top_color = def.get("sky_top", Color(0.15, 0.28, 0.45))
				sm.sky_horizon_color = def.get("sky_horizon", Color(0.45, 0.55, 0.65))
			"ocean":
				# L7 的“天空”只有一层昏暗的阴天。地平线与雾色接近，
				# 远处海面能自然融进去，不会在 5×5 窗口边缘露出硬边。
				sm.sky_top_color = def.get("sky_top", Color(0.10, 0.16, 0.20))
				sm.sky_horizon_color = def.get("sky_horizon", Color(0.26, 0.33, 0.35))
				sm.ground_bottom_color = Color(0.02, 0.07, 0.09)
				sm.ground_horizon_color = Color(0.18, 0.26, 0.28)
		sky.sky_material = sm
		env.background_mode = Environment.BG_SKY
		env.sky = sky
	else:
		env.background_mode = Environment.BG_COLOR
		env.background_color = fogc
		# 洞穴没有天空。背景若用雾色会在地形边缘露出一层灰，像露天；
		# 压暗到接近黑，边缘就融进洞里。
		if visual_builder == "cave":
			env.background_color = fogc.darkened(0.62)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	# 环境光颜色跟着雾色走，但太空站、洞穴这类雾色接近纯黑的层，
	# 环境光颜色也会被压成黑——那样 ambient 能量调多高都照不亮墙面。
	# 这里给每个通道一个下限，只影响原本就极暗的层，亮层的配色不变。
	var amb_col: Color = def.get("amb_col", fogc.lightened(0.30))
	if visual_builder == "cave" and not def.has("amb_col"):
		amb_col = Color(0.32, 0.36, 0.40)
	env.ambient_light_color = Color(maxf(amb_col.r, 0.35), maxf(amb_col.g, 0.35), maxf(amb_col.b, 0.35))
	# 室内环境光：这是"铺底光"，最可靠的可见度来源。
	# 实测教训：只靠点光源没用 —— L2 管道层有 82 盏灯、能量 3.84、范围 7.5 米，
	# 6 米内就有 2 盏，但因为层里材质**反照率太低**（0.3~0.5），
	# 暗光乘暗色 = 黑，画面 95% 像素接近全黑。
	# 所以这里必须有下限，靠环境光把基础可见度撑起来。
	var amb_base := float(def.get("ambient", 0.3))
	var amb_floor := float(def.get("ambient_floor", 0.48))
	var amb_mult := float(def.get("amb_mult", 1.0 if outdoor else (0.75 if builder == "garage" else (0.70 if builder == "office" else 0.55))))
	# LOOK3：层表可以覆盖环境光倍率。L0 的暗棕就是 0.55 的 maze 默认值压出来的。
	if look.has("amb_mult"):
		amb_mult = float(look["amb_mult"])
	env.ambient_light_energy = maxf(amb_base, amb_floor) * amb_mult

	var grade_tint: Color = look.get("tint", _fog_tint(fogc))
	var grade_exp := float(look.get("exp", def.get("exposure", 0.95)))
	var grade_contrast := float(look.get("contrast", 1.04))
	var grade_sat := float(look.get("sat", 0.97))

	# 屏幕空间环境光遮蔽：半径 0.8~1.2，强度 1.5 左右。
	# 暗层会被 AO 压死，所以允许层定义里的 ssao_i 覆盖。
	env.ssao_enabled = true
	env.ssao_radius = float(look.get("ssao_r", 0.95))
	env.ssao_intensity = float(def.get("ssao_i", look.get("ssao", 1.5)))
	env.ssao_power = 1.45
	env.ssao_detail = 0.5

	# 屏幕空间间接光：只在有足够底光的室内层开。暗层开了也只是噪声。
	# LOOK2：层表可用 "ssil" 显式关掉（L5 旅馆实测：SSIL 占 ~2ms，
	# 暗色壁纸的间接光反弹本来就弱，关掉换回 60fps 红线余量）。
	env.ssil_enabled = bool(def.get("ssil", look.get("ssil", not outdoor and env.ambient_light_energy >= 0.30)))
	env.ssil_radius = 1.2
	env.ssil_intensity = 0.55
	env.ssil_normal_rejection = 1.0

	# 屏幕空间反射：层表/builder 表点名要的（水面、湿地、瓷砖）才开。
	# 地毯和干水泥上的反射看不出，白烧 GPU。
	env.ssr_enabled = bool(def.get("ssr", look.get("ssr", lid in ["L7", "L37", "L268"])))
	if env.ssr_enabled:
		env.ssr_max_steps = 24
		env.ssr_fade_in = 0.15
		env.ssr_fade_out = 2.0
		env.ssr_depth_tolerance = 0.2

	# 雾色跟环境光走，避免出现和场景脱节的死白/死黑。
	# LOOK2：有 fog_tint 的层用配置表的雾色温（L0 暖黄 / L1 灰绿 / 车库冷白…），
	# 原来的 def.fog 仍然兜底，只是被表覆盖。
	var fog_col: Color = fogc.lerp(amb_col, 0.30)
	if look.has("fog_tint"):
		var ft: Color = look["fog_tint"]
		fog_col = Color(ft.r * maxf(fogc.get_luminance(), 0.25),
			ft.g * maxf(fogc.get_luminance(), 0.25),
			ft.b * maxf(fogc.get_luminance(), 0.25)).lerp(amb_col, 0.25)
	var fd := clampf(float(def.get("fog_d", 0.03)), 0.0, 0.35)

	if outdoor:
		# 露天层用便宜的深度雾。体积雾的 froxel 开销在户外没有对应的观感收益。
		env.fog_enabled = true
		env.fog_light_color = fog_col
		if visual_builder == "ocean":
			# 海面需要比普通露天层更厚的空气透视：既能压出深海的距离感，
			# 也能把 5×5 分块窗口的边缘藏进雾里。
			env.fog_density = clampf(fd * 0.24, 0.004, 0.014)
			env.fog_aerial_perspective = 0.55
			env.fog_sky_affect = 0.45
		else:
			env.fog_density = clampf(fd * 0.20, 0.0016, 0.0045)
			env.fog_aerial_perspective = 0.35
			env.fog_sky_affect = 0.15
	elif bool(def.get("no_volfog", false)) or fd <= 0.005:
		env.fog_enabled = true
		env.fog_light_color = fog_col
		env.fog_density = fd
	else:
		# 室内只铺极薄一层：0.005~0.015，够让灯光出光柱，又不糊住远处。
		env.volumetric_fog_enabled = true
		env.volumetric_fog_density = float(look.get("vol", clampf(fd * 0.35, 0.005, 0.015)))
		env.volumetric_fog_albedo = fog_col
		env.volumetric_fog_emission = fog_col * 0.06
		# LOOK5：雾的行程、前向散射、环境注入改成按层可配。
		# L0 要跑满整条走廊（64 米）并带 0.25 的前向散射——灯光顺视线方向
		# 散射更强，灯管周围才有可见的光晕；其余层沿用原来的 48 米 / 无散射。
		env.volumetric_fog_length = float(look.get("vol_len", 48.0))
		env.volumetric_fog_detail_spread = 1.5
		env.volumetric_fog_anisotropy = float(look.get("vol_aniso", 0.0))
		env.volumetric_fog_ambient_inject = float(look.get("vol_amb", 0.25))
		env.volumetric_fog_sky_affect = 0.0
		# 深度雾再补一层很淡的：体积雾只对灯光散射，灯全灭的走廊尽头
		# 靠它也能渐隐，不至于一眼看到头。默认关，L0 单独开。
		if bool(look.get("depth_fog", false)):
			env.fog_enabled = true
			env.fog_light_color = fog_col
			env.fog_density = float(look.get("depth_fog_d", 0.006))
			env.fog_aerial_perspective = 0.0
			env.fog_sky_affect = 0.0

	# 辉光克制：只有灯具和切出点越过阈值，白墙不该发光。
	env.glow_enabled = true
	env.glow_intensity = float(look.get("glow", 0.40))
	env.glow_bloom = 0.03
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	# LOOK5：阈值 1.00 → 1.15。灯盘 HDR 5.0 仍然过阈值，
	# 但被灯照亮的白天花板（约 1.2）会被挡在阈值外，不再跟着一起泛白。
	env.glow_hdr_threshold = float(look.get("glow_thr", 1.00))
	env.glow_hdr_scale = 1.0
	# 只留中高层级的辉光，低层大面积糊光既不好看也费带宽。
	# 注意 set_glow_level 的合法下标是 0..6（MAX_GLOW_LEVELS = 7），写 7 会直接报错。
	for i in range(1, 7):
		env.set_glow_level(i, 0.0 if i < 3 or i > 5 else 1.0)

	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = grade_exp
	env.tonemap_white = 1.35
	env.adjustment_enabled = true
	env.adjustment_brightness = Settings.gamma_to_brightness()
	env.adjustment_contrast = grade_contrast
	env.adjustment_saturation = grade_sat
	if def.get("toon", false):
		env.adjustment_saturation = 0.62
		env.adjustment_contrast = 1.18
		grade_tint = Color(1, 1, 1)
	Settings.changed.connect(func(k):
		if k == "gamma":
			env.adjustment_brightness = Settings.gamma_to_brightness())

	# 后处理层要用的分级参数（色调 / 颗粒 / 暗角）
	lv.grade = {
		"tint": grade_tint,
		"contrast": grade_contrast,
		"sat": grade_sat,
		"lift": float(look.get("lift", 0.008)),
		"grain": float(look.get("grain", 0.018)),
		"vig": float(look.get("vig", 0.14)),
	}
	# 画质档位：低/中/高/极高。放在 L6 封印之前，L6 的 _seal_l6_dark 会
	# 把这里的每一改动再覆盖回纯黑，保证无光层不受档位影响。
	_apply_quality(env, lv, lid)

	# L6：把所有还能往画面上加一点亮度的通道全部封死。
	# Wiki 说光在层内没有功能；环境光/背景/曝光/雾/辉光/颗粒/暗角任何一项留着，
	# 截图就不再是纯黑，也不符合"无光"的设定。
	if lid == "L6":
		_seal_l6_dark(env, lv)

	# 环境参数打一行，headless 和正常启动都能看到（也方便对截图）。
	var tmap_name := "ACES" if env.tonemap_mode == Environment.TONE_MAPPER_ACES else ("AgX" if env.tonemap_mode == Environment.TONE_MAPPER_AGX else str(env.tonemap_mode))
	print("[env] %s tonemap=%s exp=%.2f ssao=%.2f ssil=%s ssr=%s fog=%s vol=%.4f glow=%.2f/%.2f tint=%s amb=%.2f/%s" % [
		lid, tmap_name, env.tonemap_exposure, env.ssao_intensity, str(env.ssil_enabled), str(env.ssr_enabled),
		("volumetric" if env.volumetric_fog_enabled else "depth"),
		(env.volumetric_fog_density if env.volumetric_fog_enabled else env.fog_density),
		env.glow_intensity, env.glow_hdr_threshold, grade_tint.to_html(false),
		env.ambient_light_energy, env.ambient_light_color.to_html(false)])

	if outdoor:
		_make_sun(lv, visual_builder, def)

## 按画质档位二次调整环境。默认档（2=高）完全不动，保持改造前画面；
## 低档砍掉最贵的 SSR/SSIL/体积雾/Glow，中档留 SSAO+Glow，极高档上 AgX 色调映射。
## 只在这里改 Environment 与 lv.grade（截图/实机进层时算一次），
## 引擎级参数由 Settings.apply_render_quality() 负责。档位改动在下次进层生效。
static func _apply_quality(env: Environment, lv: Node3D, lid: String) -> void:
	# L6 由 _seal_l6_dark 全量覆盖，这里提前返回，避免任何档位往黑场里加东西。
	if lid == "L6":
		return
	var q := clampi(Settings.quality, 0, 3)
	match q:
		0:  # 低：只留基础 SSAO 轮廓，SSR/SSIL/体积雾/Glow 全关，颗粒与色差关闭
			env.ssr_enabled = false
			env.ssil_enabled = false
			env.ssao_intensity = minf(env.ssao_intensity, 0.9)
			if env.volumetric_fog_enabled:
				# 体积雾换便宜的深度雾，密度加倍补回可见度
				env.volumetric_fog_enabled = false
				env.fog_enabled = true
				env.fog_light_color = env.volumetric_fog_albedo
				env.fog_density = env.volumetric_fog_density * 1.8
			elif not env.fog_enabled:
				# 无雾层给一层极淡深度雾，保住距离感（几乎不影响帧率）
				env.fog_enabled = true
				env.fog_density = 0.0015
				env.fog_light_color = env.ambient_light_color
			env.glow_enabled = false
			if lv.grade is Dictionary:
				lv.grade["grain"] = 0.0
				lv.grade["ca"] = 0.0
		1:  # 中：SSAO + 体积雾 + 弱 Glow，关 SSR/SSIL，颗粒减半
			env.ssr_enabled = false
			env.ssil_enabled = false
			env.glow_intensity *= 0.75
			if lv.grade is Dictionary:
				lv.grade["grain"] = float(lv.grade.get("grain", 0.018)) * 0.6
				lv.grade["ca"] = 0.35
		2, 3:  # 高 / 极高：保留层表全部效果；极高再上 AgX 与色差
			if lv.grade is Dictionary:
				lv.grade["ca"] = 0.6 if q == 2 else 1.0
			if q == 3:
				# AgX 比 ACES 高光滚降更自然，适合写实；white 1.6 保住亮部层次。
				env.tonemap_mode = Environment.TONE_MAPPER_AGX
				env.tonemap_white = 1.6
				env.ssao_intensity *= 1.12

## L6 专用：把所有能往画面上加亮度的通道清零。
##
## 只把 ambient 调成 0 还不够：背景色、雾、辉光、SSAO、色调映射曝光、
## 甚至后期颗粒都会在纯黑画面上留下非零像素。这个函数逐项关掉，
## 并用 exposure = 0 兜底任何漏网的 emissive/unshaded 材质。
static func _seal_l6_dark(env: Environment, lv: Node3D) -> void:
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0, 1)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0, 0, 0, 1)
	env.ambient_light_energy = 0.0
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.0
	env.tonemap_white = 1.0
	env.adjustment_enabled = false
	env.glow_enabled = false
	env.ssao_enabled = false
	env.ssil_enabled = false
	env.ssr_enabled = false
	env.fog_enabled = false
	env.volumetric_fog_enabled = false
	lv.grade = {
		"tint": Color(1, 1, 1),
		"contrast": 1.0,
		"sat": 1.0,
		"lift": 0.0,
		"grain": 0.0,
		"vig": 0.0,
	}

## 用雾色推一个很淡的色偏：先按亮度归一，再往白里拉 85%。
## 结果只带一点冷暖，不会把整层染成单色。

static func _fog_tint(fogc: Color) -> Color:
	var l := maxf(fogc.get_luminance(), 0.001)
	return Color(fogc.r / l, fogc.g / l, fogc.b / l).lerp(Color.WHITE, 0.85)

## 露天层的太阳。只有真能照出影子的层才开阴影。

static func _make_sun(lv: Node3D, builder: String, def: Dictionary) -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 30, 0)
	match builder:
		"field":
			sun.light_energy = float(def.get("sun_e", 0.8))
			sun.light_color = Color(0.95, 0.94, 0.88)
			sun.shadow_enabled = Settings.shadows
		"city":
			sun.light_energy = float(def.get("sun_e", 0.62))
			sun.light_color = Color(1.0, 0.92, 0.80)
			sun.rotation_degrees = Vector3(-24, 38, 0)
		"suburb":
			sun.light_energy = float(def.get("sun_e", 0.06))
			sun.light_color = Color(0.4, 0.5, 0.75)
		"toon":
			sun.light_energy = float(def.get("sun_e", 0.9))
			sun.light_color = Color(1.0, 0.9, 0.7)
		"mountain":
			sun.light_energy = float(def.get("sun_e", 0.35))
			sun.light_color = Color(0.85, 0.90, 1.0)
			sun.shadow_enabled = Settings.shadows
		"abstract":
			# L404 没有真实太阳。给一盏低能量的洋红定向光，把悬浮体块的
			# 受光面压成同一种病态色，阴影关掉，几何自己制造错位。
			sun.light_energy = float(def.get("sun_e", 0.55))
			sun.light_color = Color(1.0, 0.34, 0.46)
			sun.rotation_degrees = Vector3(-28, 48, 12)
			sun.shadow_enabled = false
		"cruise":
			sun.light_energy = float(def.get("sun_e", 0.55))
			sun.light_color = Color(1.0, 0.95, 0.85)
			sun.shadow_enabled = Settings.shadows
		"ocean":
			# L7 没有直射烈日，只有被云层磨散的冷光；角度压低，海面高光不会刺眼。
			sun.light_energy = float(def.get("sun_e", 0.24))
			sun.light_color = Color(0.76, 0.86, 0.96)
			sun.rotation_degrees = Vector3(-38, 42, 0)
			sun.shadow_enabled = false
	# 只有太阳真能照出影子的层才开阴影（麦田白天、山巅、游轮）。
	# 不夜城和郊区的"太阳"能量只有 0.06~0.25，本来就是夜色补光，
	# 开阴影看不出区别，却要多画 145 万个三角形 —— 实测直接砍掉。
	sun.shadow_enabled = Settings.shadows and builder in ["field", "mountain", "cruise"]
	if sun.shadow_enabled:
		# 4 级级联把精度留在近处，55 米外不再算阴影，远景直接切掉。
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		sun.directional_shadow_split_1 = 0.06
		sun.directional_shadow_split_2 = 0.18
		sun.directional_shadow_split_3 = 0.42
		sun.directional_shadow_blend_splits = true
		sun.directional_shadow_max_distance = float(def.get("shadow_dist", 55.0))
		sun.directional_shadow_fade_start = 0.85
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.light_angular_distance = 0.4
	sun.name = "SunLight"
	lv.add_child(sun)
