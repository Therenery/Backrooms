extends RefCounted
## 几何与材质工具：程序化 PBR 贴图（albedo + normal + roughness）+ 大批面合并网格。
## 所有函数静态化。
##
## 贴图是程序化生成的，版权干净；如果 assets/textures/ 下放了真实贴图（CC0 素材），
## Geom 会优先用真实贴图，没有才退回程序化。用法见 tools/fetch_textures.ps1。

class_name Geom

const LAYER_WORLD := 1
const LAYER_PICKUP := 16
const LAYER_INTERACT := 8
const LAYER_ENTITY := 4
const LAYER_PLAYER := 2
## 大件掉落物（>2kg）额外占这一层。大件之间互相挡，能叠能靠；
## 小件不占这一层，也就不会跟任何掉落物互撞——几十个易拉罐互相挤会抖成一团。
const LAYER_PICKUP_HEAVY := 32

## 真实贴图目录：assets/textures/<surface>/{albedo,normal,roughness}.png|jpg
const REAL_TEX_DIR := "res://assets/textures"

static var _tex_cache := {}
static var _mat_cache := {}
static var _surf_cache := {}
static var _real_cache := {}

static func has_real_texture(surface: String) -> bool:
	return _real_files(surface, "albedo") != ""

static func _real_files(surface: String, slot: String) -> String:
	var key := surface + "/" + slot
	if _real_cache.has(key):
		return _real_cache[key]
	var found := ""
	for ext: String in [".png", ".jpg", ".jpeg", ".webp"]:
		var p := REAL_TEX_DIR + "/" + surface + "/" + slot + ext
		if ResourceLoader.exists(p):
			found = p
			break
	_real_cache[key] = found
	return found

# =====================================================================================
# 程序化 PBR 贴图
# =====================================================================================

## 返回 {albedo, normal, rough, uv}——uv 是"一张贴图代表多少米"
static func surface(kind: String, base: Color, seed := 1, size := 512) -> Dictionary:
	var ck := kind + ":" + str(seed) + ":" + str(size) + ":" + base.to_html(false)
	if _surf_cache.has(ck):
		return _surf_cache[ck]

	var n := FastNoiseLite.new()
	n.seed = seed
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX

	# --- 1) 先用噪声叠出主体，再画几何图案 ---
	var s := float(size)
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)

	# 多倍频细节：0.5 米级的斑驳
	var n2 := FastNoiseLite.new()
	n2.seed = seed + 977
	n2.noise_type = FastNoiseLite.TYPE_SIMPLEX
	n2.frequency = 0.035
	var n3 := FastNoiseLite.new()
	n3.seed = seed + 3313
	n3.noise_type = FastNoiseLite.TYPE_SIMPLEX
	# 最细一层要留出 >>1 像素的尺度，否则就是逐像素白噪，法线会被平均成平的
	n3.frequency = 0.055
	n3.fractal_octaves = 3

	for y in range(size):
		var fy := float(y)
		for x in range(size):
			var fx := float(x)
			var v := 0.5 + 0.5 * n.get_noise_2d(fx * 0.012, fy * 0.012)
			v = lerpf(v, 0.5 + 0.5 * n2.get_noise_2d(fx, fy), 0.55)
			v = lerpf(v, 0.5 + 0.5 * n3.get_noise_2d(fx, fy), 0.30)
			img.set_pixel(x, y, Color(v, v, v))

	var h := {                                              # 高度图（0..1）
		"img": img,
		"size": size,
	}
	match kind:
		"wallpaper": _pat_wallpaper(h, seed)
		"carpet": _pat_carpet(h, seed)
		"ceiling", "ceiling_mineral": _pat_ceiling_mineral(h, base, seed)
		"ceiling_office": _pat_ceiling_office(h, base, seed)
		"plaster": _pat_plaster(h, base, seed)
		"tile": _pat_tile(h, seed)
		"concrete", "concrete_floor": _pat_concrete(h, seed)
		"asphalt": _pat_asphalt(h, seed)
		"wood": _pat_wood(h, seed)
		"brick": _pat_brick(h, seed)
		# ---- 分层专属材质 ----
		"carpet_l0": _pat_carpet_l0(h, base, seed)
		"carpet_office": _pat_carpet_office(h, base, seed)
		"carpet_hotel": _pat_carpet_hotel(h, base, seed)
		"concrete_garage": _pat_concrete_garage(h, base, seed)
		"terrazzo": _pat_terrazzo(h, base, seed)
		"asphalt_street": _pat_asphalt_street(h, base, seed)
		"wallpaper_l0": _pat_wallpaper_l0(h, base, seed)
		"paint_office": _pat_paint_office(h, base, seed)
		"damask_hotel": _pat_damask_hotel(h, base, seed)
		"concrete_wall": _pat_concrete_wall(h, base, seed)
		_: pass

	# --- 2) 高度图 -> 贴图（albedo 带明暗，normal 带凹凸，rough 带磨损差异）---
	out_albedo(h, base)
	out_normal(h, kind_normal_strength(kind))
	out_rough(h, kind_rough_base(kind))

	var uv := kind_uv_meters(kind)
	var res := {
		"albedo": _img_to_tex(h["img"], false),
		"normal": _img_to_tex(h["nrm"], true),
		"rough": _img_to_tex(h["rgh"], true),
		"uv": uv,
	}
	_surf_cache[ck] = res
	return res

static func kind_uv_meters(kind: String) -> float:
	# 一张贴图铺多少米。真实尺寸：地毯 2.0m，墙纸 2.0m，混凝土墙 2.0m，沥青 4.0m，瓷砖 1.5m，吊顶 2.4m，金属板 2.0m
	match kind:
		"wallpaper", "wallpaper_l0", "damask_hotel", "paint_office", "concrete_wall", \
		"decrepit_wallpaper", "beige_wall_001", "concrete_slab_wall_02", "green_metal_rust", "metal":
			return 2.0    # 墙面/金属板 1 张 = 2 米
		"carpet", "carpet_l0", "carpet_office", "carpet_hotel", \
		"dirty_carpet", "poly_wool_herringbone", "caban":
			return 2.0    # 地面地毯 1 张 = 2 米
		"concrete_garage", "terrazzo", "concrete", "concrete_floor", "brushed_concrete_04":
			return 2.0    # 混凝土地面 1 张 = 2 米
		"asphalt", "asphalt_street", "asphalt_04":
			return 4.0    # 沥青路面 1 张 = 4 米（大骨料，大平铺避免频繁重复）
		"tile", "dirty_tiles":
			return 1.5    # 瓷砖 1 张 = 1.5 米
		"ceiling", "ceiling_mineral", "ceiling_office", "ceiling_interior":
			return 2.4    # 吊顶 1 张 = 2.4 米
		"wood": return 1.6
		"brick", "brick_patch": return 2.0
		# ---- 追加的下载材质 ----
		"plaster": return 2.0           # 破损灰泥：一整面墙铺 2 米
		"painted_concrete": return 2.0  # 刷漆混凝土
		"sand": return 3.0              # 砂石
		"grass": return 2.6             # 草地
		_: return 2.0

static func kind_normal_strength(kind: String) -> float:
	# 注意：高度值是 0..1 的慢变化场，梯度很小。要得到可见凹凸，
	# 这个强度必须给到 5~20 这个量级，而不是 1 上下。
	match kind:
		"carpet", "carpet_l0": return 7.5
		"carpet_office": return 6.0
		"carpet_hotel": return 8.0
		"concrete_garage": return 5.0
		"terrazzo": return 2.0
		"asphalt_street": return 14.0
		"wallpaper_l0": return 7.0
		"paint_office": return 2.2
		"damask_hotel": return 6.5
		"concrete_wall": return 8.5
		"ceiling", "ceiling_mineral": return 6.0    # 矿棉板吊顶
		"ceiling_office": return 8.0               # 办公室方格跌级吊顶
		"tile": return 12.0
		"brick": return 18.0
		"wood": return 13.0
		"asphalt": return 16.0
		"wallpaper": return 7.0
		"concrete": return 12.0
		# 下载的真实法线贴图本身强度就对，这里给 1.0 左右即可
		"plaster": return 3.0
		"painted_concrete": return 2.5
		"brick_patch": return 3.5
		"concrete_floor": return 2.5
		"sand": return 4.0
		"grass": return 4.0
		_: return 8.0

static func kind_rough_base(kind: String) -> float:
	match kind:
		"carpet", "carpet_l0": return 0.94
		"carpet_office": return 0.90
		"carpet_hotel": return 0.88
		"concrete_garage": return 0.92
		"terrazzo": return 0.35
		"asphalt_street": return 0.94
		"wallpaper_l0": return 0.90
		"paint_office": return 0.88
		"damask_hotel": return 0.85
		"concrete_wall": return 0.92
		"ceiling", "ceiling_mineral": return 0.92
		"ceiling_office": return 0.88
		"tile": return 0.35
		"concrete", "concrete_floor": return 0.92
		"asphalt": return 0.88
		"plaster": return 0.88
		"wood": return 0.6
		"brick": return 0.9
		_: return 0.90

# ---------------------------------------------------------------- 图案

static func _set_h(img: Image, x: int, y: int, v: float) -> void:
	img.set_pixel(x, y, Color(v, v, v))

static func _get_h(img: Image, x: int, y: int) -> float:
	return img.get_pixel(x, y).r

## 后室黄壁纸：竖条纹 + 偶发纵向水渍 + 大块霉斑，全部无缝
static func _pat_wallpaper(h: Dictionary, seed: int) -> void:
	var img: Image = h["img"]
	var size: int = h["size"]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	# 竖条纹（wrapping 用 64 的约数，保证左右无缝）
	var period := 64
	for y in range(size):
		for x in range(size):
			var v := _get_h(img, x, y)
			var band := float(x % period) / float(period)
			# 一组窄纹 + 一组宽纹
			var stripe := 0.0
			if band < 0.10:
				stripe = -0.22
			elif band > 0.52 and band < 0.58:
				stripe = -0.12
			elif band > 0.90:
				stripe = 0.08
			_set_h(img, x, y, clampf(v + stripe, 0.0, 1.0))
	# 水渍：从上往下的竖直渐变条（左右各画一条，接缝处自然）
	for k in range(3):
		var cx := rng.randf() * float(size)
		var w := rng.randf_range(10.0, 34.0)
		var a := rng.randf_range(0.10, 0.26)
		for y in range(size):
			var fade := 1.0 - float(y) / float(size)
			for dx in range(-int(w), int(w) + 1):
				var x := int(round(cx)) + dx
				var d := absf(float(dx)) / w
				if d > 1.0:
					continue
				var falloff := (1.0 - d) * (1.0 - d) * fade * a
				_set_h(img, (x + size) % size, y, clampf(_get_h(img, (x + size) % size, y) - falloff, 0.0, 1.0))
	# 霉斑
	for k in range(26):
		_blob(img, size, rng.randf() * size, rng.randf() * size,
			rng.randf_range(16.0, 70.0), rng.randf_range(-0.30, 0.06))

## 办公短绒地毯：细密绒毛 + 方块接缝 + 踩踏磨损 + 适度污渍
static func _pat_carpet(h: Dictionary, seed: int) -> void:
	var img: Image = h["img"]
	var size: int = h["size"]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	# 50cm 方块地毯拼缝阴影（办公楼典型 50x50cm 方块地毯）
	var tile_px := size / 4
	for y in range(size):
		var dy_edge := mini(y % tile_px, tile_px - (y % tile_px))
		for x in range(size):
			var dx_edge := mini(x % tile_px, tile_px - (x % tile_px))
			var d_edge := mini(dx_edge, dy_edge)
			var v := _get_h(img, x, y)
			if d_edge <= 1:
				v = clampf(v - 0.08, 0.0, 1.0)
			# 绒毛高频颗粒
			v = clampf(v + rng.randf_range(-0.08, 0.08), 0.0, 1.0)
			_set_h(img, x, y, v)
	# 走道踩踏亮道
	for y in range(size):
		for x in range(size):
			var u := float(x) / float(size)
			var w := float(y) / float(size)
			var wear := exp(-pow((u - 0.5) * 5.0, 2.0)) * 0.12
			wear += exp(-pow((w - 0.42) * 6.0, 2.0)) * 0.08
			_set_h(img, x, y, clampf(_get_h(img, x, y) + wear, 0.0, 1.0))
	# 极少量轻微磨损斑驳，不压成死黑
	for k in range(12):
		_blob(img, size, rng.randf() * size, rng.randf() * size,
			rng.randf_range(16.0, 60.0), rng.randf_range(-0.10, 0.06))

## 矿棉板吊顶（Level 0 等）：1.2x0.6 米板块，白色/浅黄，板块间细黑缝，按坐标与种子只有 1~2 块带不规则水渍
static func _pat_ceiling_mineral(h: Dictionary, base: Color, seed: int) -> void:
	var size: int = h["size"]
	var height_img: Image = h["img"]
	var alb := Image.create(size, size, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var noise := FastNoiseLite.new()
	noise.seed = seed + 771
	noise.frequency = 0.06

	# 2.4 米贴图内铺 2 列 x 4 行板块（每块 1.2m x 0.6m -> 256 x 128 像素）
	var seam_w := 2
	# 每张贴图只有 1~2 块带污渍（70% 概率只有 1 块，30% 概率 2 块）
	var stain_count := 1 if rng.randf() < 0.7 else 2
	var stain_info: Array = []
	var chosen_slots: Array = []
	for k in range(stain_count):
		var scol := rng.randi() % 2
		var srow := rng.randi() % 4
		var slot_key := scol * 10 + srow
		if slot_key in chosen_slots:
			continue
		chosen_slots.append(slot_key)
		stain_info.append({
			"col": scol,
			"row": srow,
			"cx": float(scol * 256) + rng.randf_range(64.0, 192.0),
			"cy": float(srow * 128) + rng.randf_range(36.0, 92.0),
			"rx": rng.randf_range(28.0, 52.0),
			"ry": rng.randf_range(20.0, 42.0),
			"rot": rng.randf_range(0.0, PI),
			"intensity": rng.randf_range(0.5, 0.85)
		})

	for y in range(size):
		var row := y / 128
		var dy_seam := mini(y % 128, 128 - (y % 128))
		var fy := float(y)
		for x in range(size):
			var col := x / 256
			var dx_seam := mini(x % 256, 256 - (x % 256))
			var d_seam := mini(dx_seam, dy_seam)
			var fx := float(x)

			if d_seam <= seam_w:
				# 板块间细黑缝：凹槽压暗
				var seam_col := Color(0.12, 0.11, 0.10)
				alb.set_pixel(x, y, seam_col)
				height_img.set_pixel(x, y, Color(0.06, 0.06, 0.06))
			else:
				# 板块主体：微弱个体明暗差（±2%）
				var p_seed := row * 7 + col * 13
				var tone := 0.98 + 0.04 * sin(float(p_seed))
				var c := Color(base.r * tone, base.g * tone, base.b * tone)

				# 矿棉微细麻点与细微起伏
				var micro := rng.randf_range(-0.015, 0.015)
				var cur_h := 0.86 + micro

				# 声学小针孔（细密微孔）
				if rng.randf() < 0.014:
					var pit := rng.randf_range(0.12, 0.22)
					c = c.darkened(pit)
					cur_h -= pit

				# 污渍渲染：非圆环、带边缘噪点与非对称形状的不规则水渍
				for st in stain_info:
					if st["col"] == col and st["row"] == row:
						var dx := fx - float(st["cx"])
						var dy := fy - float(st["cy"])
						var cos_r := cos(float(st["rot"]))
						var sin_r := sin(float(st["rot"]))
						var nx_r := (dx * cos_r - dy * sin_r) / float(st["rx"])
						var ny_r := (dx * sin_r + dy * cos_r) / float(st["ry"])
						var base_d := sqrt(nx_r * nx_r + ny_r * ny_r)
						# 噪声畸变水渍边界（自然水迹是波浪曲折的，不是完美椭圆）
						var n_warp := noise.get_noise_2d(fx * 0.1, fy * 0.1) * 0.35
						var d_dist := base_d + n_warp
						if d_dist < 1.05:
							var edge_ring := exp(-pow((d_dist - 0.88) * 8.0, 2.0)) * 0.40 * float(st["intensity"])
							var body_core := exp(-pow(d_dist * 1.8, 2.0)) * 0.28 * float(st["intensity"])
							c = c.lerp(Color(0.58, 0.46, 0.24), body_core)
							c = c.lerp(Color(0.36, 0.26, 0.12), edge_ring)
							cur_h -= (body_core * 0.06 + edge_ring * 0.12)

				alb.set_pixel(x, y, Color(clampf(c.r, 0.0, 1.0), clampf(c.g, 0.0, 1.0), clampf(c.b, 0.0, 1.0)))
				height_img.set_pixel(x, y, Color(clampf(cur_h, 0.0, 1.0), clampf(cur_h, 0.0, 1.0), clampf(cur_h, 0.0, 1.0)))

	h["albedo"] = alb
	h["height"] = height_img

## 办公室方格吊顶（Level 4 等）：0.6x0.6 米方格，T 型轻钢龙骨 + 跌级边
static func _pat_ceiling_office(h: Dictionary, base: Color, seed: int) -> void:
	var size: int = h["size"]
	var height_img: Image = h["img"]
	var alb := Image.create(size, size, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed

	# 2.4 米贴图内铺 4x4 方格（每格 0.6m x 0.6m -> 128 x 128 像素）
	var seam_w := 2
	var bevel_w := 5

	for y in range(size):
		var dy_seam := mini(y % 128, 128 - (y % 128))
		for x in range(size):
			var dx_seam := mini(x % 128, 128 - (x % 128))
			var d_seam := mini(dx_seam, dy_seam)

			if d_seam <= seam_w:
				# T 型龙骨阴影缝
				alb.set_pixel(x, y, Color(0.18, 0.18, 0.20))
				height_img.set_pixel(x, y, Color(0.12, 0.12, 0.12))
			elif d_seam <= bevel_w:
				# 跌级斜角过渡边
				var t := float(d_seam - seam_w) / float(bevel_w - seam_w)
				var c := base.darkened(0.14 * (1.0 - t))
				alb.set_pixel(x, y, c)
				var bh := 0.12 + 0.76 * t
				height_img.set_pixel(x, y, Color(bh, bh, bh))
			else:
				# 板块主体：干净办公方格吊顶
				var micro := rng.randf_range(-0.012, 0.012)
				var c := Color(clampf(base.r + micro, 0.0, 1.0),
								clampf(base.g + micro, 0.0, 1.0),
								clampf(base.b + micro, 0.0, 1.0))
				# 声学小圆孔细密点缀
				if rng.randf() < 0.010:
					c = c.darkened(0.08)
				alb.set_pixel(x, y, c)
				height_img.set_pixel(x, y, Color(0.88 + micro, 0.88 + micro, 0.88 + micro))

	h["albedo"] = alb
	h["height"] = height_img

## 米白石膏板/涂料墙（Level 4 等）：平整微细颗粒，亚光漫反射，没有花纹与条纹
static func _pat_plaster(h: Dictionary, base: Color, seed: int) -> void:
	var size: int = h["size"]
	var height_img: Image = h["img"]
	var alb := Image.create(size, size, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var pn := FastNoiseLite.new()
	pn.seed = seed
	pn.frequency = 0.05
	var fn := FastNoiseLite.new()
	fn.seed = seed + 413
	fn.frequency = 0.22

	for y in range(size):
		var fy := float(y)
		for x in range(size):
			var fx := float(x)
			# 微细砂眼滚涂质感 (微起伏 0.02)
			var n1 := pn.get_noise_2d(fx, fy) * 0.02
			var n2 := fn.get_noise_2d(fx, fy) * 0.012
			var cur_h := 0.88 + n1 + n2
			var tone := 0.99 + (n1 + n2) * 0.6
			var c := Color(base.r * tone, base.g * tone, base.b * tone)
			alb.set_pixel(x, y, Color(clampf(c.r, 0.0, 1.0), clampf(c.g, 0.0, 1.0), clampf(c.b, 0.0, 1.0)))
			height_img.set_pixel(x, y, Color(clampf(cur_h, 0.0, 1.0), clampf(cur_h, 0.0, 1.0), clampf(cur_h, 0.0, 1.0)))
	h["albedo"] = alb
	h["height"] = height_img

## 兼容旧调用
static func _pat_ceiling(h: Dictionary, seed: int) -> void:
	_pat_ceiling_mineral(h, Color(0.9, 0.88, 0.8), seed)

## 瓷砖：灰缝 + 釉面高光 + 霉
static func _pat_tile(h: Dictionary, seed: int) -> void:
	var img: Image = h["img"]
	var size: int = h["size"]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var t := size / 4
	var grout := maxi(2, size / 170)
	for y in range(size):
		for x in range(size):
			var v := _get_h(img, x, y)
			var in_grout := (x % t) < grout or (y % t) < grout
			if in_grout:
				v = clampf(v * 0.72 + 0.08, 0.0, 1.0)
			else:
				# 每块砖亮度略有差异
				var ti := (x / t) + (y / t) * 8
				var vary := 0.02 * sin(float(ti) * 2.399)
				v = clampf(v + vary, 0.0, 1.0)
			_set_h(img, x, y, v)
	for k in range(14):
		_blob(img, size, rng.randf() * size, rng.randf() * size,
			rng.randf_range(10.0, 44.0), rng.randf_range(-0.24, 0.18))

## 混凝土：气孔 + 模板接缝 + 裂缝
static func _pat_concrete(h: Dictionary, seed: int) -> void:
	var img: Image = h["img"]
	var size: int = h["size"]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	for k in range(size * 14):
		var x := rng.randi() % size
		var y := rng.randi() % size
		_set_h(img, x, y, clampf(_get_h(img, x, y) - rng.randf_range(0.05, 0.22), 0.0, 1.0))
	# 模板接缝：十字
	var gp := maxi(2, size / 160)
	for y in range(size):
		for x in range(size):
			if absi(x - size / 2) < gp or absi(y - size / 2) < gp:
				_set_h(img, x, y, clampf(_get_h(img, x, y) - 0.18, 0.0, 1.0))
	# 裂缝：随机游走
	for k in range(5):
		var x := rng.randf() * float(size)
		var y := rng.randf() * float(size)
		var ang := rng.randf() * TAU
		for _step in range(size / 2):
			ang += rng.randf_range(-0.3, 0.3)
			x = fposmod(x + cos(ang) * 1.6, float(size))
			y = fposmod(y + sin(ang) * 1.6, float(size))
			_set_h(img, int(x), int(y), clampf(_get_h(img, int(x), int(y)) - 0.22, 0.0, 1.0))

## 沥青/车位地面：粗骨料 + 车位黄线
static func _pat_asphalt(h: Dictionary, seed: int) -> void:
	var img: Image = h["img"]
	var size: int = h["size"]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	for k in range(size * 26):
		var x := rng.randi() % size
		var y := rng.randi() % size
		var r := rng.randf_range(0.6, 2.2)
		for dy in range(-2, 3):
			for dx in range(-2, 3):
				if float(dx * dx + dy * dy) <= r * r:
					var px := (x + dx + size) % size
					var py := (y + dy + size) % size
					_set_h(img, px, py, clampf(_get_h(img, px, py) + rng.randf_range(-0.22, 0.22), 0.0, 1.0))
	for k in range(8):
		_blob(img, size, rng.randf() * size, rng.randf() * size,
			rng.randf_range(30.0, 90.0), rng.randf_range(-0.20, 0.10))

## 木护墙板：纵向木纹 + 板缝
static func _pat_wood(h: Dictionary, seed: int) -> void:
	var img: Image = h["img"]
	var size: int = h["size"]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var planks := 5
	var pw := float(size) / float(planks)
	for y in range(size):
		for x in range(size):
			var v := _get_h(img, x, y)
			# 木纹：沿 x 方向的低频调制
			var grain := sin(float(x) * 0.09 + sin(float(x) * 0.021 + float(y) * 0.004) * 3.0) * 0.5 + 0.5
			v = clampf(v * 0.55 + grain * 0.45, 0.0, 1.0)
			# 板缝：压暗
			var fx := fmod(float(x), pw)
			if fx < 2.0 or fx > pw - 2.0:
				v *= 0.62
			_set_h(img, x, y, clampf(v, 0.0, 1.0))
	for k in range(20):
		_blob(img, size, rng.randf() * size, rng.randf() * size,
			rng.randf_range(12.0, 50.0), rng.randf_range(-0.18, 0.08))

## 砖墙：错缝砖 + 砂浆
static func _pat_brick(h: Dictionary, seed: int) -> void:
	var img: Image = h["img"]
	var size: int = h["size"]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var rows := 8
	var bh := float(size) / float(rows)
	var bw := bh * 2.2
	var mortar := maxi(2, size / 190)
	for y in range(size):
		var row := int(float(y) / bh)
		var off := (bw * 0.5) if (row % 2) == 1 else 0.0
		for x in range(size):
			var v := _get_h(img, x, y)
			var fx := fmod(float(x) + off, bw)
			var fy := fmod(float(y), bh)
			if fx < float(mortar) or fy < float(mortar):
				v = clampf(v * 0.62 + 0.10, 0.0, 1.0)
			else:
				var bi := float(row) * 7.0 + float(int((float(x) + off) / bw)) * 3.0
				v = clampf(v + 0.05 * sin(bi * 1.7), 0.0, 1.0)
			_set_h(img, x, y, v)
	for k in range(36):
		_blob(img, size, rng.randf() * size, rng.randf() * size,
			rng.randf_range(8.0, 40.0), rng.randf_range(-0.22, 0.10))

## Level 0 潮黄旧地毯：低饱和潮黄、老旧纵横磨损亮纹、潮湿浸润暗黄暗绿斑块
static func _pat_carpet_l0(h: Dictionary, base: Color, seed: int) -> void:
	var size: int = h["size"]
	var height_img: Image = h["img"]
	var alb := Image.create(size, size, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var noise := FastNoiseLite.new()
	noise.seed = seed + 101
	noise.frequency = 0.04

	var col_base := Color(0.66, 0.60, 0.38)
	if base != Color.WHITE and base != Color(0.5, 0.5, 0.45):
		col_base = col_base.lerp(base, 0.45)

	for y in range(size):
		var fy := float(y)
		for x in range(size):
			var fx := float(x)
			var pile := rng.randf_range(-0.035, 0.035)
			var n_val := noise.get_noise_2d(fx, fy) * 0.12
			var cur_h := 0.88 + pile + n_val * 0.5
			var c := col_base.darkened(n_val * 0.5)

			var u := fx / float(size)
			var w := fy / float(size)
			var wear := exp(-pow((u - 0.48) * 4.5, 2.0)) * 0.08
			wear += exp(-pow((w - 0.52) * 5.0, 2.0)) * 0.06
			c = c.lerp(Color(0.74, 0.68, 0.44), wear * 1.4)
			cur_h += wear * 0.06

			alb.set_pixel(x, y, Color(clampf(c.r, 0.0, 1.0), clampf(c.g, 0.0, 1.0), clampf(c.b, 0.0, 1.0)))
			height_img.set_pixel(x, y, Color(clampf(cur_h, 0.0, 1.0), clampf(cur_h, 0.0, 1.0), clampf(cur_h, 0.0, 1.0)))

	for k in range(16):
		var bx := rng.randf() * float(size)
		var by := rng.randf() * float(size)
		var br := rng.randf_range(24.0, 75.0)
		var b_dark := rng.randf_range(0.14, 0.28)
		var ibr := int(br)
		for dy in range(-ibr, ibr + 1):
			for dx in range(-ibr, ibr + 1):
				var d := sqrt(float(dx * dx + dy * dy)) / br
				if d > 1.0:
					continue
				var falloff := (1.0 - d) * (1.0 - d) * b_dark
				var px := (int(bx) + dx + size * 2) % size
				var py := (int(by) + dy + size * 2) % size
				var old_c := alb.get_pixel(px, py)
				var wet_c := old_c.darkened(falloff).lerp(Color(0.42, 0.38, 0.22), falloff * 0.6)
				alb.set_pixel(px, py, wet_c)
				var old_h := height_img.get_pixel(px, py).r
				var nh := clampf(old_h - falloff * 0.12, 0.0, 1.0)
				height_img.set_pixel(px, py, Color(nh, nh, nh))

	h["albedo"] = alb
	h["height"] = height_img

## Level 4 深灰办公地毯：50x50cm 方块拼缝、短圈绒经纬朝向反光差、深灰色调
static func _pat_carpet_office(h: Dictionary, base: Color, seed: int) -> void:
	var size: int = h["size"]
	var height_img: Image = h["img"]
	var alb := Image.create(size, size, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed

	var tile_px := size / 4
	var seam_w := 2
	var col_base := Color(0.29, 0.30, 0.32)
	if base != Color.WHITE and base != Color(0.5, 0.5, 0.45):
		col_base = col_base.lerp(base, 0.35)

	for y in range(size):
		var row := y / tile_px
		var dy_seam := mini(y % tile_px, tile_px - (y % tile_px))
		for x in range(size):
			var col := x / tile_px
			var dx_seam := mini(x % tile_px, tile_px - (x % tile_px))
			var d_seam := mini(dx_seam, dy_seam)

			if d_seam <= seam_w:
				alb.set_pixel(x, y, Color(0.12, 0.12, 0.14))
				height_img.set_pixel(x, y, Color(0.10, 0.10, 0.10))
			else:
				var checker := ((row + col) % 2 == 0)
				var orient_shift := 0.035 if checker else -0.035
				var pile := rng.randf_range(-0.025, 0.025)
				var c := Color(clampf(col_base.r + orient_shift + pile, 0.0, 1.0),
							   clampf(col_base.g + orient_shift + pile, 0.0, 1.0),
							   clampf(col_base.b + orient_shift + pile, 0.0, 1.0))
				var cur_h := 0.86 + pile
				alb.set_pixel(x, y, c)
				height_img.set_pixel(x, y, Color(cur_h, cur_h, cur_h))

	for k in range(8):
		var bx := rng.randf() * float(size)
		var by := rng.randf() * float(size)
		var br := rng.randf_range(16.0, 45.0)
		var b_dark := rng.randf_range(0.04, 0.08)
		var ibr := int(br)
		for dy in range(-ibr, ibr + 1):
			for dx in range(-ibr, ibr + 1):
				var d := sqrt(float(dx * dx + dy * dy)) / br
				if d <= 1.0:
					var px := (int(bx) + dx + size * 2) % size
					var py := (int(by) + dy + size * 2) % size
					var old_c := alb.get_pixel(px, py)
					alb.set_pixel(px, py, old_c.darkened((1.0 - d) * b_dark))

	h["albedo"] = alb
	h["height"] = height_img

## Level 5 暗红旅馆地毯：1930s 酒店古典暗红提花、菱格花纹、家具压痕
static func _pat_carpet_hotel(h: Dictionary, base: Color, seed: int) -> void:
	var size: int = h["size"]
	var height_img: Image = h["img"]
	var alb := Image.create(size, size, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed

	var col_base := Color(0.36, 0.13, 0.13)
	if base != Color.WHITE and base != Color(0.5, 0.5, 0.45):
		col_base = col_base.lerp(base, 0.40)

	var pat_period := size / 4
	for y in range(size):
		var fy := float(y)
		for x in range(size):
			var fx := float(x)
			var pile := rng.randf_range(-0.025, 0.025)
			var mx := fmod(fx, float(pat_period)) - float(pat_period) * 0.5
			var my := fmod(fy, float(pat_period)) - float(pat_period) * 0.5
			var d_diag := (absf(mx) + absf(my)) / (float(pat_period) * 0.5)

			var c := col_base
			var cur_h := 0.85 + pile

			if absf(d_diag - 0.70) < 0.08:
				c = c.lerp(Color(0.52, 0.28, 0.14), 0.55)
				cur_h += 0.08
			elif d_diag < 0.35:
				c = c.darkened(0.12)
				cur_h += 0.04
			else:
				c = c.darkened(0.05 * sin(fx * 0.1) * cos(fy * 0.1))

			alb.set_pixel(x, y, Color(clampf(c.r + pile, 0.0, 1.0), clampf(c.g + pile, 0.0, 1.0), clampf(c.b + pile, 0.0, 1.0)))
			height_img.set_pixel(x, y, Color(cur_h, cur_h, cur_h))

	for k in range(4):
		var rx := rng.randf_range(60.0, float(size - 60))
		var ry := rng.randf_range(60.0, float(size - 60))
		var rw := rng.randf_range(28.0, 52.0)
		var rh := rng.randf_range(20.0, 38.0)
		for dy in range(int(-rh * 0.5), int(rh * 0.5) + 1):
			for dx in range(int(-rw * 0.5), int(rw * 0.5) + 1):
				var px := (int(rx) + dx + size) % size
				var py := (int(ry) + dy + size) % size
				var old_c := alb.get_pixel(px, py)
				alb.set_pixel(px, py, old_c.darkened(0.18))
				var old_h := height_img.get_pixel(px, py).r
				var nh := clampf(old_h - 0.18, 0.0, 1.0)
				height_img.set_pixel(px, py, Color(nh, nh, nh))

	h["albedo"] = alb
	h["height"] = height_img

## Level 1 车库水泥：哑光水泥抹平、深色刹车轮胎轨迹、机油浸润油斑、伸缩切缝
static func _pat_concrete_garage(h: Dictionary, base: Color, seed: int) -> void:
	var size: int = h["size"]
	var height_img: Image = h["img"]
	var alb := Image.create(size, size, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var noise := FastNoiseLite.new()
	noise.seed = seed + 404
	noise.frequency = 0.035

	var col_base := Color(0.38, 0.39, 0.40)
	if base != Color.WHITE and base != Color(0.5, 0.5, 0.45):
		col_base = col_base.lerp(base, 0.45)

	var seam_w := 2
	for y in range(size):
		var dy_seam := mini(y % (size / 2), (size / 2) - (y % (size / 2)))
		for x in range(size):
			var dx_seam := mini(x % (size / 2), (size / 2) - (x % (size / 2)))
			var fx := float(x)
			var fy := float(y)
			var n_val := noise.get_noise_2d(fx, fy) * 0.08
			var micro := rng.randf_range(-0.02, 0.02)
			var cur_h := 0.88 + n_val + micro
			var c := col_base.darkened(n_val * 0.5)

			if dx_seam <= seam_w or dy_seam <= seam_w:
				c = Color(0.14, 0.14, 0.15)
				cur_h = 0.12

			alb.set_pixel(x, y, Color(clampf(c.r, 0.0, 1.0), clampf(c.g, 0.0, 1.0), clampf(c.b, 0.0, 1.0)))
			height_img.set_pixel(x, y, Color(clampf(cur_h, 0.0, 1.0), clampf(cur_h, 0.0, 1.0), clampf(cur_h, 0.0, 1.0)))

	for t_track in range(2):
		var track_y := float(size) * (0.32 + float(t_track) * 0.38)
		for x in range(size):
			var tw_noise := sin(float(x) * 0.04) * 8.0
			for dy in range(-12, 13):
				var py := int(track_y + tw_noise) + dy
				if py >= 0 and py < size:
					var dist := absf(float(dy)) / 12.0
					var rub_falloff := (1.0 - dist * dist) * 0.22
					var old_c := alb.get_pixel(x, py)
					alb.set_pixel(x, py, old_c.darkened(rub_falloff))

	for k in range(5):
		var ox := rng.randf() * float(size)
		var oy := rng.randf() * float(size)
		var orad := rng.randf_range(20.0, 60.0)
		for dy in range(-int(orad), int(orad) + 1):
			for dx in range(-int(orad), int(orad) + 1):
				var d := sqrt(float(dx * dx + dy * dy)) / orad
				if d <= 1.0:
					var falloff := (1.0 - d) * (1.0 - d) * 0.40
					var px := (int(ox) + dx + size) % size
					var py := (int(oy) + dy + size) % size
					var old_c := alb.get_pixel(px, py)
					alb.set_pixel(px, py, old_c.darkened(falloff).lerp(Color(0.12, 0.10, 0.08), falloff * 0.7))

	h["albedo"] = alb
	h["height"] = height_img

## Level 3 水磨石：打磨平整光滑、嵌入五彩石英/大理石碎骨料、黄铜分隔铜条
static func _pat_terrazzo(h: Dictionary, base: Color, seed: int) -> void:
	var size: int = h["size"]
	var height_img: Image = h["img"]
	var alb := Image.create(size, size, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed

	var col_matrix := Color(0.42, 0.40, 0.38)
	if base != Color.WHITE and base != Color(0.5, 0.5, 0.45):
		col_matrix = col_matrix.lerp(base, 0.35)

	var brass_interval := size / 2
	var brass_w := 2

	for y in range(size):
		for x in range(size):
			var micro := rng.randf_range(-0.015, 0.015)
			alb.set_pixel(x, y, Color(clampf(col_matrix.r + micro, 0.0, 1.0),
									   clampf(col_matrix.g + micro, 0.0, 1.0),
									   clampf(col_matrix.b + micro, 0.0, 1.0)))
			height_img.set_pixel(x, y, Color(0.92, 0.92, 0.92))

	var chip_colors := [
		Color(0.88, 0.88, 0.85),
		Color(0.18, 0.17, 0.18),
		Color(0.52, 0.28, 0.22),
		Color(0.68, 0.58, 0.42),
		Color(0.32, 0.34, 0.36)
	]
	var chip_count := size * size / 18
	for k in range(chip_count):
		var cx := rng.randi() % size
		var cy := rng.randi() % size
		var c_col: Color = chip_colors[rng.randi() % chip_colors.size()]
		var rad := rng.randi_range(1, 3)
		for dy in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				if dx * dx + dy * dy <= rad * rad:
					var px := (cx + dx + size) % size
					var py := (cy + dy + size) % size
					alb.set_pixel(px, py, c_col)

	for y in range(size):
		var dy_brass := mini(y % brass_interval, brass_interval - (y % brass_interval))
		for x in range(size):
			var dx_brass := mini(x % brass_interval, brass_interval - (x % brass_interval))
			if dx_brass <= brass_w or dy_brass <= brass_w:
				alb.set_pixel(x, y, Color(0.74, 0.58, 0.26))
				height_img.set_pixel(x, y, Color(0.95, 0.95, 0.95))

	h["albedo"] = alb
	h["height"] = height_img

## Level 11 城市街道沥青：深灰近黑、粗骨料凹凸、不规则曲折修补裂缝
static func _pat_asphalt_street(h: Dictionary, base: Color, seed: int) -> void:
	var size: int = h["size"]
	var height_img: Image = h["img"]
	var alb := Image.create(size, size, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed

	var col_base := Color(0.18, 0.19, 0.20)
	for y in range(size):
		for x in range(size):
			var v := rng.randf_range(-0.03, 0.03)
			alb.set_pixel(x, y, Color(clampf(col_base.r + v, 0.0, 1.0),
									   clampf(col_base.g + v, 0.0, 1.0),
									   clampf(col_base.b + v, 0.0, 1.0)))
			height_img.set_pixel(x, y, Color(0.5 + v * 3.0, 0.5 + v * 3.0, 0.5 + v * 3.0))

	for k in range(size * 18):
		var x := rng.randi() % size
		var y := rng.randi() % size
		var r := rng.randi_range(1, 3)
		var g_col := Color(0.28, 0.29, 0.30) if rng.randf() < 0.5 else Color(0.12, 0.12, 0.13)
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if dx * dx + dy * dy <= r * r:
					var px := (x + dx + size) % size
					var py := (y + dy + size) % size
					alb.set_pixel(px, py, g_col)
					var cur_h := 0.72 if g_col.r > 0.2 else 0.32
					height_img.set_pixel(px, py, Color(cur_h, cur_h, cur_h))

	for k in range(6):
		var cx := rng.randf() * float(size)
		var cy := rng.randf() * float(size)
		var ang := rng.randf() * TAU
		for st in range(size / 3):
			ang += rng.randf_range(-0.35, 0.35)
			cx = fposmod(cx + cos(ang) * 1.5, float(size))
			cy = fposmod(cy + sin(ang) * 1.5, float(size))
			var ix := int(cx)
			var iy := int(cy)
			alb.set_pixel(ix, iy, Color(0.06, 0.06, 0.07))
			height_img.set_pixel(ix, iy, Color(0.05, 0.05, 0.05))

	h["albedo"] = alb
	h["height"] = height_img

## Level 0 黄墙纸：经典细竖条纹（宽细相间）、自上而下渗漏水痕、霉斑
static func _pat_wallpaper_l0(h: Dictionary, base: Color, seed: int) -> void:
	var size: int = h["size"]
	var height_img: Image = h["img"]
	var alb := Image.create(size, size, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed

	var col_base := Color(0.82, 0.76, 0.50)
	if base != Color.WHITE and base != Color(0.7, 0.7, 0.6):
		col_base = col_base.lerp(base, 0.35)

	var period := 64
	for y in range(size):
		for x in range(size):
			var band := float(x % period) / float(period)
			var stripe := 0.0
			var shade := 1.0
			if band < 0.08:
				stripe = -0.20
				shade = 0.82
			elif band > 0.48 and band < 0.56:
				stripe = -0.10
				shade = 0.90
			elif band > 0.88:
				stripe = 0.06
				shade = 1.05

			var micro := rng.randf_range(-0.015, 0.015)
			var c := Color(clampf(col_base.r * shade + micro, 0.0, 1.0),
						   clampf(col_base.g * shade + micro, 0.0, 1.0),
						   clampf(col_base.b * shade + micro, 0.0, 1.0))
			var cur_h := 0.80 + stripe
			alb.set_pixel(x, y, c)
			height_img.set_pixel(x, y, Color(clampf(cur_h, 0.0, 1.0), clampf(cur_h, 0.0, 1.0), clampf(cur_h, 0.0, 1.0)))

	for k in range(4):
		var cx := rng.randf() * float(size)
		var w := rng.randf_range(12.0, 30.0)
		for y in range(size):
			var fade := 1.0 - float(y) / float(size)
			for dx in range(-int(w), int(w) + 1):
				var d := absf(float(dx)) / w
				if d <= 1.0:
					var falloff := (1.0 - d) * (1.0 - d) * fade * 0.22
					var px := (int(cx) + dx + size) % size
					var old_c := alb.get_pixel(px, y)
					alb.set_pixel(px, y, old_c.darkened(falloff).lerp(Color(0.50, 0.42, 0.22), falloff * 0.5))

	for k in range(18):
		var cx := rng.randf() * float(size)
		var cy := rng.randf() * float(size)
		var cr := rng.randf_range(12.0, 48.0)
		var c_amount := rng.randf_range(0.08, 0.18)
		var icr := int(cr)
		for dy in range(-icr, icr + 1):
			for dx in range(-icr, icr + 1):
				var d := sqrt(float(dx * dx + dy * dy)) / cr
				if d <= 1.0:
					var falloff := (1.0 - d) * (1.0 - d) * c_amount
					var px := (int(cx) + dx + size * 2) % size
					var py := (int(cy) + dy + size * 2) % size
					var old_c := alb.get_pixel(px, py)
					alb.set_pixel(px, py, old_c.darkened(falloff).lerp(Color(0.40, 0.36, 0.18), falloff * 0.7))

	h["albedo"] = alb
	h["height"] = height_img

## Level 4 米白乳胶漆：细腻砂眼滚涂质感、亚光漫反射、无任何几何花纹/条纹
static func _pat_paint_office(h: Dictionary, base: Color, seed: int) -> void:
	var size: int = h["size"]
	var height_img: Image = h["img"]
	var alb := Image.create(size, size, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var noise := FastNoiseLite.new()
	noise.seed = seed + 719
	noise.frequency = 0.12

	var col_base := Color(0.89, 0.88, 0.85)
	if base != Color.WHITE and base != Color(0.7, 0.7, 0.6):
		col_base = col_base.lerp(base, 0.30)

	for y in range(size):
		var fy := float(y)
		for x in range(size):
			var fx := float(x)
			var n_stipple := noise.get_noise_2d(fx, fy) * 0.015
			var micro := rng.randf_range(-0.012, 0.012)
			var tone := 0.99 + n_stipple + micro
			var c := Color(clampf(col_base.r * tone, 0.0, 1.0),
						   clampf(col_base.g * tone, 0.0, 1.0),
						   clampf(col_base.b * tone, 0.0, 1.0))
			var cur_h := 0.88 + n_stipple * 2.0
			alb.set_pixel(x, y, c)
			height_img.set_pixel(x, y, Color(cur_h, cur_h, cur_h))

	h["albedo"] = alb
	h["height"] = height_img

## Level 5 暗红布纹壁纸：暗红织物布纹、古典复古大马士革提花/菱格花草浮雕
static func _pat_damask_hotel(h: Dictionary, base: Color, seed: int) -> void:
	var size: int = h["size"]
	var height_img: Image = h["img"]
	var alb := Image.create(size, size, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed

	var col_base := Color(0.42, 0.17, 0.16)
	if base != Color.WHITE and base != Color(0.7, 0.7, 0.6):
		col_base = col_base.lerp(base, 0.35)

	var period := size / 4
	for y in range(size):
		var fy := float(y)
		var row_offset := (float(period) * 0.5) if (int(fy / float(period)) % 2 == 1) else 0.0
		for x in range(size):
			var fx := float(x)
			var fabric := (0.018 if (x % 2 == 0) else -0.018) + (0.018 if (y % 2 == 0) else -0.018)
			var mx := fmod(fx + row_offset, float(period)) - float(period) * 0.5
			var my := fmod(fy, float(period)) - float(period) * 0.5
			var d_diamond := (absf(mx) + absf(my)) / (float(period) * 0.5)

			var c := col_base
			var cur_h := 0.82 + fabric

			if absf(d_diamond - 0.75) < 0.08:
				c = c.lerp(Color(0.56, 0.28, 0.22), 0.45)
				cur_h += 0.08
			elif d_diamond < 0.40:
				var rad := sqrt(mx * mx + my * my) / (float(period) * 0.25)
				if rad < 0.8:
					c = c.lerp(Color(0.54, 0.26, 0.20), 0.35)
					cur_h += 0.06
			else:
				c = c.darkened(0.06)

			alb.set_pixel(x, y, Color(clampf(c.r + fabric, 0.0, 1.0), clampf(c.g + fabric, 0.0, 1.0), clampf(c.b + fabric, 0.0, 1.0)))
			height_img.set_pixel(x, y, Color(clampf(cur_h, 0.0, 1.0), clampf(cur_h, 0.0, 1.0), clampf(cur_h, 0.0, 1.0)))

	h["albedo"] = alb
	h["height"] = height_img

## Level 11 建筑外立面混凝土：清水混凝土板缝、螺栓拉杆孔、雨水流痕污渍
static func _pat_concrete_wall(h: Dictionary, base: Color, seed: int) -> void:
	var size: int = h["size"]
	var height_img: Image = h["img"]
	var alb := Image.create(size, size, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var noise := FastNoiseLite.new()
	noise.seed = seed + 808
	noise.frequency = 0.03

	var col_base := Color(0.48, 0.49, 0.50)
	if base != Color.WHITE and base != Color(0.7, 0.7, 0.6):
		col_base = col_base.lerp(base, 0.40)

	var seam_w := 2
	for y in range(size):
		var dy_seam := mini(y % (size / 2), (size / 2) - (y % (size / 2)))
		for x in range(size):
			var dx_seam := mini(x % size, size - (x % size))
			var fx := float(x)
			var fy := float(y)
			var n_val := noise.get_noise_2d(fx, fy) * 0.06
			var micro := rng.randf_range(-0.015, 0.015)
			var cur_h := 0.88 + n_val + micro
			var c := col_base.darkened(n_val * 0.6)

			if dy_seam <= seam_w or dx_seam <= seam_w:
				c = Color(0.18, 0.18, 0.19)
				cur_h = 0.15

			alb.set_pixel(x, y, Color(clampf(c.r, 0.0, 1.0), clampf(c.g, 0.0, 1.0), clampf(c.b, 0.0, 1.0)))
			height_img.set_pixel(x, y, Color(clampf(cur_h, 0.0, 1.0), clampf(cur_h, 0.0, 1.0), clampf(cur_h, 0.0, 1.0)))

	var bolt_locs := [
		Vector2(64, 48), Vector2(size - 64, 48),
		Vector2(64, size/2 - 48), Vector2(size - 64, size/2 - 48),
		Vector2(64, size/2 + 48), Vector2(size - 64, size/2 + 48),
		Vector2(64, size - 48), Vector2(size - 64, size - 48)
	]
	for b_pos in bolt_locs:
		for dy in range(-7, 8):
			for dx in range(-7, 8):
				var d := sqrt(float(dx * dx + dy * dy))
				if d <= 6.5:
					var px := (int(b_pos.x) + dx + size) % size
					var py := (int(b_pos.y) + dy + size) % size
					var old_c := alb.get_pixel(px, py)
					if d <= 4.0:
						alb.set_pixel(px, py, Color(0.16, 0.16, 0.17))
						height_img.set_pixel(px, py, Color(0.10, 0.10, 0.10))
					else:
						alb.set_pixel(px, py, old_c.darkened(0.25))
						height_img.set_pixel(px, py, Color(0.50, 0.50, 0.50))

	for k in range(5):
		var cx := rng.randf() * float(size)
		var w := rng.randf_range(8.0, 22.0)
		for y in range(size):
			var fade := float(y) / float(size)
			for dx in range(-int(w), int(w) + 1):
				var d := absf(float(dx)) / w
				if d <= 1.0:
					var falloff := (1.0 - d) * (1.0 - d) * fade * 0.18
					var px := (int(cx) + dx + size) % size
					var old_c := alb.get_pixel(px, y)
					alb.set_pixel(px, y, old_c.darkened(falloff))

	h["albedo"] = alb
	h["height"] = height_img

## 径向渐变污斑（自动环绕，无缝）
static func _blob(img: Image, size: int, cx: float, cy: float, r: float, amount: float) -> void:
	var ir := int(r)
	for dy in range(-ir, ir + 1):
		for dx in range(-ir, ir + 1):
			var d := sqrt(float(dx * dx + dy * dy)) / r
			if d > 1.0:
				continue
			var falloff := (1.0 - d) * (1.0 - d)
			var x := (int(cx) + dx + size * 2) % size
			var y := (int(cy) + dy + size * 2) % size
			_set_h(img, x, y, clampf(_get_h(img, x, y) + amount * falloff, 0.0, 1.0))

# ---------------------------------------------------------------- 高度图 -> 三张贴图

static func out_albedo(h: Dictionary, base: Color) -> void:
	if h.has("albedo"):
		h["height"] = h["img"]
		h["img"] = h["albedo"]
		return
	var src: Image = h["img"]
	var size: int = h["size"]
	var out := Image.create(size, size, false, Image.FORMAT_RGB8)
	for y in range(size):
		for x in range(size):
			var v := src.get_pixel(x, y).r
			# 高度当亮度：保证基础反照率充足，不开灯也能看清地毯/混凝土材质纹理
			var shade := 0.82 + 0.32 * v
			var c := Color(base.r * shade, base.g * shade, base.b * shade)
			# 一点彩色噪声，避免纯灰的死板
			var j: float = (fposmod(sin(float(x) * 12.9898 + float(y) * 78.233) * 43758.5453, 1.0) - 0.5) * 0.035
			out.set_pixel(x, y, Color(clampf(c.r + j, 0.0, 1.0), clampf(c.g + j, 0.0, 1.0), clampf(c.b + j, 0.0, 1.0)))
	h["height"] = h["img"]
	h["img"] = out

static func out_normal(h: Dictionary, strength: float) -> void:
	var src: Image = h.get("height", h["img"])
	var size: int = h["size"]
	var out := Image.create(size, size, false, Image.FORMAT_RGB8)
	for y in range(size):
		for x in range(size):
			var l := src.get_pixel((x - 1 + size) % size, y).r
			var r := src.get_pixel((x + 1) % size, y).r
			var u := src.get_pixel(x, (y - 1 + size) % size).r
			var d := src.get_pixel(x, (y + 1) % size).r
			var nx := (l - r) * strength
			var ny := (u - d) * strength
			var nz := 1.0
			var ln := sqrt(nx * nx + ny * ny + nz * nz)
			out.set_pixel(x, y, Color(nx / ln * 0.5 + 0.5, ny / ln * 0.5 + 0.5, nz / ln * 0.5 + 0.5))
	h["nrm"] = out

static func out_rough(h: Dictionary, base_rough: float) -> void:
	var src: Image = h.get("height", h["img"])
	var size: int = h["size"]
	var out := Image.create(size, size, false, Image.FORMAT_RGB8)
	for y in range(size):
		for x in range(size):
			var v := src.get_pixel(x, y).r
			# 亮的地方磨光一点，暗的地方更粗糙；车库/混凝土地面底线保持高粗糙度（>=0.86）
			var min_r := 0.86 if base_rough >= 0.88 else 0.05
			var rg := clampf(base_rough + (0.5 - v) * 0.15, min_r, 1.0)
			out.set_pixel(x, y, Color(rg, rg, rg))
	h["rgh"] = out

static func _img_to_tex(img: Image, is_data: bool) -> ImageTexture:
	img.generate_mipmaps()
	var t := ImageTexture.create_from_image(img)
	# 由 StandardMaterial3D 的纹理过滤参数控制；这里只保证贴图可重复
	return t

# =====================================================================================
# 麦子贴图（Level 10 用）：一根根带麦穗的麦秆，透明背景，靠 alpha scissor 裁形
# =====================================================================================

static var _wheat_tex: ImageTexture

static func wheat_albedo() -> ImageTexture:
	if _wheat_tex != null:
		return _wheat_tex
	var w := 256
	var h := 256
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 90210
	# 大约 90 根麦秆，铺满整张贴图宽度——这样每一"丛"本身就有 1 米多宽，
	# 相邻丛之间才会连成一片，而不是一格一撮。
	for s in range(90):
		var base_x := rng.randf_range(2.0, float(w - 2))
		var top_x := base_x + rng.randf_range(-8.0, 8.0)
		var top_y := rng.randf_range(26.0, 92.0)      # 顶部（图像 y 向下）
		var width := rng.randf_range(1.4, 2.3)        # 细秆才像麦子
		var tint := rng.randf_range(0.72, 1.10)
		# 一部分秆子偏绿（未熟的麦）
		var greenish := rng.randf() < 0.22
		var steps := h
		for y in range(int(top_y), h):
			var u := float(y - int(top_y)) / float(h - int(top_y))   # 0 顶部 .. 1 底部
			var cx := lerpf(top_x, base_x, u)
			var half := width * (0.5 + 0.5 * u)
			for dx in range(-4, 5):
				if absf(float(dx)) > half:
					continue
				var x := int(cx) + dx
				if x < 0 or x >= w:
					continue
				# 麦秆颜色：根部偏绿，穗部偏金
				var c := Color(0.74, 0.60, 0.26) * tint
				if u < 0.26:
					c = Color(0.90, 0.78, 0.38) * tint
					if absf(float(dx)) > half * 0.8:
						c = c.darkened(0.18)
				else:
					c = c.lerp(Color(0.42, 0.46, 0.20), (1.0 - u) * 0.45)
				if greenish:
					c = c.lerp(Color(0.46, 0.54, 0.22), 0.45)
				# 底部（根部）压暗，避免整丛糊成一片亮黄
				c = c.darkened((1.0 - u) * 0.22)
				var prev := img.get_pixel(x, y)
				img.set_pixel(x, y, Color(c.r, c.g, c.b, 1.0) if prev.a < 0.5 else prev)
		# 一片叶子
		var leaf_y := int(rng.randf_range(top_y + 30.0, float(h - 10)))
		var leaf_dir := 1.0 if rng.randf() < 0.5 else -1.0
		for k in range(int(rng.randf_range(18.0, 40.0))):
			var lx := int(base_x + leaf_dir * float(k) * 1.2)
			var ly := leaf_y - k / 3
			if lx >= 0 and lx < w and ly >= 0 and ly < h:
				img.set_pixel(lx, ly, Color(0.52, 0.56, 0.24, 1.0))
	img.generate_mipmaps()
	_wheat_tex = ImageTexture.create_from_image(img)
	return _wheat_tex


# =====================================================================================
# 材质
# =====================================================================================

static var _pbr_tex_cache := {}

## 真实 CC0 PBR 贴图材质工厂（StandardMaterial3D）。
## 贴图来自 assets/textures/<id>_{diff,nor_gl,arm}_1k.jpg
## 必须全局缓存复用同一个 id + tile_meters + tint，禁止每面墙 new 一个材质。
## 贴图按类别分目录存放，这里按顺序找。根目录优先，兼容早期只铺在根下的那批。
## paper/ 与几个 *_damaged 目录是后期补的：早期漏登记，纸张、剥落墙皮这些
## 明明有贴图却一直退回程序化噪声。
const TEX_DIRS := ["", "wood_floor/", "tiles/", "concrete_floor/", "concrete_wall/",
	"plaster/", "brick/", "carpet/", "fabric/", "metal/", "ceiling/", "dirty/", "wallpaper/",
	"paper/", "paint_peeling/", "plaster_damaged/", "concrete_floor_damaged/",
	"carpet_dirty/", "tiles_dirty/"]

## 贴图文件名有两种分辨率：早期统一 1k，后期补的破损材质是 2k。
## 通道名也不完全一致：ambientCG 原包是 arm（AO/Rough/Metal），
## 旧的一批单独给了 rough。这里把四种通道都按同样顺序找一遍。
static func _tex_path(tex_id: String, kind: String) -> String:
	for d in TEX_DIRS:
		for res in ["1k", "2k"]:
			var p := "res://assets/textures/%s%s_%s_%s.jpg" % [d, tex_id, kind, res]
			if ResourceLoader.exists(p):
				return p
	return ""

static func pbr_texture(id: String, tile_meters := 2.0, tint := Color.WHITE, extra := {}) -> StandardMaterial3D:
	var tex_id := id
	match id:
		"carpet", "carpet_l0": tex_id = "dirty_carpet"
		"carpet_office": tex_id = "poly_wool_herringbone"
		"carpet_hotel": tex_id = "caban"
		"wallpaper", "wallpaper_l0", "damask_hotel": tex_id = "decrepit_wallpaper"
		"paint_office", "plaster": tex_id = "beige_wall_001"
		"concrete_wall", "concrete", "concrete_slab", "brick_patch": tex_id = "concrete_slab_wall_02"
		"concrete_garage", "brushed_concrete", "terrazzo", "concrete_floor": tex_id = "brushed_concrete_04"
		"asphalt", "asphalt_street": tex_id = "asphalt_04"
		"tile": tex_id = "dirty_tiles"
		"ceiling", "ceiling_mineral", "ceiling_office": tex_id = "ceiling_interior"
		"metal", "green_metal_rust": tex_id = "green_metal_rust"
		"wood": tex_id = "wood_floor"
		# ---- 2026-11 补的材质族：塑料 / 纸板 / 橡胶 / 陶瓷 / 帆布 / 砌块 ----
		"plastic", "pvc", "vinyl", "bucket", "jerrycan": tex_id = "weathered_pvc_tank"
		"cardboard", "carton", "card_box", "cardboard_box": tex_id = "cardboard_001"
		"rubber", "tyre", "tire", "cable", "hose": tex_id = "rubber_tiles"
		"ceramic", "porcelain", "enamel", "sink", "toilet", "urinal", "mug": tex_id = "porcelain_001"
		"canvas", "hessian", "burlap", "sack", "sandbag": tex_id = "hessian_380"
		"brick", "brick_wall": tex_id = "brick_wall_001"
		"block", "cinder_block", "concrete_block", "hollow_block": tex_id = "ribbed_block_wall"

	# 照片贴图自带亮度，直接乘深色定义色会把图案压成一片死色，这里先做色相保留的提亮。
	# tint_raw 跳过这一步：要的是"把灰墙染成后室那种黄"，提亮会把饱和度又拉回去，
	# 染出来是一堵土褐色的墙。
	if not bool(extra.get("tint_raw", false)):
		tint = tex_tint(tint)

	var ck := "%s:%.4f:%s:%s" % [tex_id, tile_meters, tint.to_html(false), str(extra)]
	if _pbr_tex_cache.has(ck):
		return _pbr_tex_cache[ck]

	var diff_path := _tex_path(tex_id, "diff")
	var nor_path := _tex_path(tex_id, "nor_gl")
	var arm_path := _tex_path(tex_id, "arm")
	var rough_path := _tex_path(tex_id, "rough")

	if not ResourceLoader.exists(diff_path):
		# 加载失败时回退到程序化材质，保证返回类型与正常运行
		var fb := StandardMaterial3D.new()
		var s := surface(id, tint, 1)
		fb.albedo_texture = s.get("albedo")
		fb.albedo_color = tint
		fb.normal_enabled = true
		fb.normal_texture = s.get("normal")
		fb.roughness_texture = s.get("rough")
		fb.roughness = 1.0
		fb.uv1_scale = Vector3(1.0 / tile_meters, 1.0 / tile_meters, 1.0 / tile_meters)
		fb.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		_pbr_tex_cache[ck] = fb
		return fb

	var m := StandardMaterial3D.new()
	m.albedo_texture = load(diff_path)
	m.albedo_color = tint

	if ResourceLoader.exists(nor_path):
		m.normal_enabled = true
		m.normal_texture = load(nor_path)
		# 法线贴图默认只给 0.7 的强度：照片贴图自带的凹凸在 2 米平铺下
		# 会在斜视时糊成一片"木纹"状的摩尔纹，压一点反而更干净。
		m.normal_scale = float(extra.get("normal_scale", 0.7))

	if ResourceLoader.exists(arm_path):
		m.orm_texture = load(arm_path)
		m.ao_enabled = true
		m.roughness = float(extra.get("roughness", 1.0))
		m.metallic = float(extra.get("metallic", 1.0 if tex_id == "green_metal_rust" else 0.0))
	elif ResourceLoader.exists(rough_path):
		# 只有灰度粗糙度图的旧包：绿色通道就是粗糙度，直接当 roughness_texture 用。
		m.roughness_texture = load(rough_path)
		m.roughness = float(extra.get("roughness", 1.0))
		m.metallic = float(extra.get("metallic", 0.0))

	# UV 缩放：tile_meters=2.0 即每 2 米平铺一次
	m.uv1_scale = Vector3(1.0 / tile_meters, 1.0 / tile_meters, 1.0 / tile_meters)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

	# 统一三平面世界坐标投影，彻底解决大面拉伸和转角接缝
	var triplanar: bool = bool(extra.get("triplanar", true))
	if triplanar:
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_triplanar_sharpness = float(extra.get("triplanar_sharpness", 8.0))

	m.set_meta("tex_id", tex_id)
	m.set_meta("tile_meters", tile_meters)
	_pbr_tex_cache[ck] = m
	return m

## 程序化/真实 PBR 材质。优先分发到下载的真实 PBR 贴图，无对应贴图才走程序化
static func pbr(kind: String, base: Color, seed := 1, uv := 0.0) -> Material:
	var pbr_map := {
		"wallpaper": "decrepit_wallpaper",
		"wallpaper_l0": "decrepit_wallpaper",
		"damask_hotel": "decrepit_wallpaper",
		"paint_office": "beige_wall_001",
		"plaster": "beige_wall_001",
		"carpet": "dirty_carpet",
		"carpet_l0": "dirty_carpet",
		"carpet_office": "poly_wool_herringbone",
		"carpet_hotel": "caban",
		"concrete": "concrete_slab_wall_02",
		"concrete_wall": "concrete_slab_wall_02",
		"concrete_slab": "concrete_slab_wall_02",
		"concrete_floor": "brushed_concrete_04",
		"concrete_garage": "brushed_concrete_04",
		"terrazzo": "brushed_concrete_04",
		"asphalt": "asphalt_04",
		"asphalt_street": "asphalt_04",
		"tile": "dirty_tiles",
		"ceiling": "ceiling_interior",
		"ceiling_mineral": "ceiling_interior",
		"ceiling_office": "ceiling_interior",
		"brick_patch": "concrete_slab_wall_02",
		"painted_concrete": "beige_wall_001",
		"metal": "green_metal_rust",
		"green_metal_rust": "green_metal_rust",
		# ---- 2026-11 补的材质族 ----
		"brick": "brick_wall_001",
		"brick_wall": "brick_wall_001",
		"concrete_block": "ribbed_block_wall",
		"plastic": "weathered_pvc_tank",
		"cardboard": "cardboard_001",
		"rubber": "rubber_tiles",
		"ceramic": "porcelain_001",
		"canvas": "hessian_380"
	}

	if pbr_map.has(kind):
		var target_id: String = pbr_map[kind]
		# 调用方显式给了 uv（一张贴图铺多少米）就用它，否则按材质种类的真实尺寸
		var meters := uv if uv > 0.0 else kind_uv_meters(kind)
		return pbr_texture(target_id, meters, base)

	var key := "pbr:" + kind + ":" + base.to_html(false) + ":" + str(seed) + ":" + str(uv)
	if _mat_cache.has(key):
		return _mat_cache[key]
	var sh: Shader = _surf_shader()
	var m := ShaderMaterial.new()
	m.shader = sh
	var s := surface(kind, base, seed)
	var meters := kind_uv_meters(kind)
	m.set_shader_parameter("albedo_tex", s["albedo"])
	m.set_shader_parameter("normal_tex", s["normal"])
	m.set_shader_parameter("rough_tex", s["rough"])
	m.set_shader_parameter("tile_meters", meters)
	m.set_shader_parameter("tint", Vector3(base.r, base.g, base.b))
	m.set_shader_parameter("normal_strength", 1.0)
	m.set_shader_parameter("rough_scale", 1.0)
	m.set_shader_parameter("specular", 0.20)
	m.set_meta("uv_meters", meters)
	_mat_cache[key] = m
	return m

## 纸张材质（便签、散落文件、纸片道具、告示）。
## 贴图是程序化的：纸纤维 + 边缘泛黄 + 几处咖啡渍，ARM 里脏处粗糙度略低。
## 0.6 米一循环（一张 A4 只铺到贴图的一小块），法线压到 0.35——纸面起伏要细，
## 放大到 1 米以上就成了皮革。tint 给纸张兑色（便签的淡黄、复印纸的冷白）。
static func paper_material(tint := Color.WHITE, tile_meters := 0.6) -> StandardMaterial3D:
	var m := pbr_texture("l0_paper", tile_meters, tint,
		{"normal_scale": 0.35, "roughness": 1.0, "metallic": 0.0})
	# 纸张是电介质，千万别沾金属反射；顺带把高光压窄一点，别像塑料片。
	m.metallic = 0.0
	m.metallic_specular = 0.25
	return m

static var _surf_shader_res: Shader
static var _flat_normal_tex: ImageTexture
static var _flat_white_tex: ImageTexture

static func _surf_shader() -> Shader:
	if _surf_shader_res == null:
		_surf_shader_res = load("res://assets/shaders/surface_triplanar.gdshader")
	return _surf_shader_res

## 没有法线贴图时用的"平整"法线（RGB = 128,128,255）
static func _flat_normal() -> ImageTexture:
	if _flat_normal_tex == null:
		var img := Image.create(4, 4, false, Image.FORMAT_RGB8)
		img.fill(Color(0.5, 0.5, 1.0))
		_flat_normal_tex = ImageTexture.create_from_image(img)
	return _flat_normal_tex

static func _flat_white() -> ImageTexture:
	if _flat_white_tex == null:
		var img := Image.create(4, 4, false, Image.FORMAT_RGB8)
		img.fill(Color(1, 1, 1))
		_flat_white_tex = ImageTexture.create_from_image(img)
	return _flat_white_tex

## 真实贴图的染色系数。
## 层级定义里的 col_wall / col_floor 是"美术意图色"，直接乘到照片贴图上会把
## 暗色调（旅馆暗红、夜间沥青）压成一片死色，纹理细节全丢。
## 这里保留色相：最亮通道归一到 1.0，整体最多提亮 1.8 倍。
static func tex_tint(col: Color) -> Color:
	var mx := maxf(col.r, maxf(col.g, col.b))
	if mx < 0.02:
		return Color(1, 1, 1)
	var k := clampf(1.0 / mx, 1.0, 1.8)
	var c := Color(minf(col.r * k, 1.0), minf(col.g * k, 1.0), minf(col.b * k, 1.0))
	# 定义色本来是给纯色材质用的。直接拿它乘照片贴图，等于在已经很黄/很红的
	# 贴图上再推一遍饱和，出来像刷了荧光漆（L5 的酒红地毯会烧成橙红）。
	# 先把浓度压掉 45%（往自身亮度靠），再提亮 15%：留色相、降浓度。
	var lum := c.get_luminance()
	c = c.lerp(Color(lum, lum, lum), 0.45)
	return c.lerp(Color(1, 1, 1), 0.15)

## 纯色材质（管道、家具等小物件）
## 材质族：按 key 里的词猜这件东西是什么做的，返回 PBR 贴图 id。
##
## 纯色在近景里一眼假——垃圾桶和旁边的水泥墙一样平，没有划痕、没有锈点、
## 没有织纹。这里把 plain_material 的调用点统一接到真贴图上，调用方不用改。
## 顺序有讲究：rust 必须在 metal 前面，否则"rusty_metal"会先命中金属。
const _MAT_FAMILY := [
	# 身体和皮肤要排在金属前面："playerbody"、"avatarhead" 里没有 metal，
	# 但会被兜底规则抓成金属板，第一人称的手臂就成了一块黑铁。
	["head", "fabric_leather_01"], ["skin", "fabric_leather_01"],
	["hand", "fabric_leather_01"], ["face", "fabric_leather_01"],
	["body", "denim_fabric"], ["avatar", "denim_fabric"], ["cloth_body", "denim_fabric"],
	# 2026-11 补的材质族。这一组必须排在 metal / wood 前面：
	# "cardboard" 含 "board"（否则先命中木板），"cabletray" 含 "cable"（否则先命中橡胶）。
	["cabletray", "metal_plate"], ["cable_tray", "metal_plate"],
	["plastic", "weathered_pvc_tank"], ["pvc", "weathered_pvc_tank"],
	["vinyl", "weathered_pvc_tank"], ["bucket", "weathered_pvc_tank"],
	["jerrycan", "weathered_pvc_tank"],
	["cardboard", "cardboard_001"], ["carton", "cardboard_001"],
	["card_box", "cardboard_001"], ["cardboard_box", "cardboard_001"],
	["rubber", "rubber_tiles"], ["tyre", "rubber_tiles"], ["tire", "rubber_tiles"],
	["cable", "rubber_tiles"], ["hose", "rubber_tiles"],
	["ceramic", "porcelain_001"], ["porcelain", "porcelain_001"],
	["enamel", "porcelain_001"], ["sink", "porcelain_001"],
	["toilet", "porcelain_001"], ["urinal", "porcelain_001"], ["mug", "porcelain_001"],
	["brick", "brick_wall_001"],
	["cinder", "ribbed_block_wall"], ["concrete_block", "ribbed_block_wall"],
	["hollow_block", "ribbed_block_wall"], ["masonry", "ribbed_block_wall"],
	["block", "ribbed_block_wall"],
	["rust", "metal_grate_rusty"],
	["steel", "metal_plate"], ["iron", "metal_plate"], ["metal", "metal_plate"],
	["pipe", "metal_plate"], ["duct", "metal_plate"], ["rail", "metal_plate"],
	["hinge", "metal_plate"], ["bolt", "metal_plate"], ["screw", "metal_plate"],
	["locker", "metal_plate"], ["cabinet", "metal_plate"], ["rack", "metal_plate"],
	["shelf", "metal_plate"], ["bin", "metal_plate"], ["pole", "metal_plate"],
	["frame", "metal_plate"], ["plate", "metal_plate"], ["panel", "metal_plate"],
	["tower", "metal_plate"], ["vending", "metal_plate"], ["outlet", "metal_plate"],
	["wood", "oak_wood_planks"], ["plank", "oak_wood_planks"], ["crate", "oak_wood_planks"],
	["board", "oak_wood_planks"], ["desk", "oak_wood_planks"], ["table", "oak_wood_planks"],
	["fence", "oak_wood_planks"], ["tree", "oak_wood_planks"], ["tom_", "oak_wood_planks"],
	["cloth", "denim_fabric"], ["fabric", "denim_fabric"], ["canvas", "hessian_380"],
	["tarp", "hessian_380"], ["tent", "hessian_380"], ["sack", "hessian_380"],
	["sandbag", "hessian_380"], ["burlap", "hessian_380"],
	["bag", "fabric_leather_01"], ["leather", "fabric_leather_01"],
	["suitcase", "fabric_leather_01"], ["wallet", "fabric_leather_01"],
	["door", "painted_metal_shutter"], ["paint", "painted_metal_shutter"],
	["shutter", "painted_metal_shutter"], ["trim", "painted_metal_shutter"],
]

static func family_for(key: String) -> String:
	var k := key.to_lower()
	for pair in _MAT_FAMILY:
		if k.contains(pair[0]):
			return pair[1]
	return "metal_plate"

static func plain_material(key: String, col: Color, rough := 0.9, emissive_e := 0.0) -> StandardMaterial3D:
	var k := "plain:" + key
	if _mat_cache.has(k):
		return _mat_cache[k]
	# 自发光件（灯管、指示灯、招牌）保持纯色：它们本来就是一块发光的色，
	# 套贴图只会把光斑弄脏。其余一律走真贴图。
	if emissive_e <= 0.0:
		var pm := pbr_texture(family_for(key), 1.2, col, {"roughness": rough})
		if pm != null:
			_mat_cache[k] = pm
			return pm
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.vertex_color_use_as_albedo = false
	if emissive_e > 0.0:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = emissive_e
	_mat_cache[k] = m
	return m

## 兼容旧调用：make_material(key, base, pattern, seed, rough, uv) -> Material
static func make_material(key: String, base: Color, pattern := "noise", seed := 1,
		rough := 0.95, uv := 2.0) -> Material:
	var kind := pattern
	match pattern:
		"noise": kind = "concrete_slab_wall_02"
		"carpet": kind = "dirty_carpet"
		"stripes": kind = "decrepit_wallpaper"
		"tile": kind = "dirty_tiles"
		"brick": kind = "concrete_slab_wall_02"
		"checker": kind = "dirty_tiles"
		"ceiling", "ceiling_mineral", "ceiling_office": kind = "ceiling_interior"
		"wood": kind = "wood"
	return pbr(kind, base, seed, uv)

## 兼容旧调用：make_texture(key, base, pattern, seed, px)
static func make_texture(key: String, base: Color, pattern := "noise", seed := 1, px := 128) -> ImageTexture:
	if _tex_cache.has(key):
		return _tex_cache[key]
	var kind := pattern
	match pattern:
		"stripes": kind = "decrepit_wallpaper"
		"tile": kind = "dirty_tiles"
		"brick": kind = "concrete_slab_wall_02"
		"carpet": kind = "dirty_carpet"
		"noise": kind = "concrete_slab_wall_02"
		"ceiling", "ceiling_mineral", "ceiling_office": kind = "ceiling_interior"
	var s := surface(kind, base, seed, 512)
	_tex_cache[key] = s["albedo"]
	return s["albedo"]

# =====================================================================================
# 面 builder
# =====================================================================================

class Builder:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var mat: Material
	var uv_scale := 1.0        # 默认 1.0：以米为单位的世界坐标 UV，真实尺寸投影
	var vert_hash := 0.0       # 顶点色暗斑（在高清 PBR 材质下置零，避免污染真实扫描贴图）
	var cols := PackedColorArray()
	var use_col := false
	var base_col := Color(1, 1, 1)
	## false = 跳过 generate_tangents()，用 ArrayMesh 直接提交（快 5 倍）。
	## 只在材质确定是世界三平面投影时才可以关。
	var want_tangents := true
	## 世界三平面材质与纯色材质不需要 UV。关掉后 quad/triangle 省掉
	## 每个顶点两次分支与一次 Vector2 乘法；室外地形每块三千多个顶点时很明显。
	var want_uv := true

	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
		# abcd 顺时针（从法线侧看）——Godot 以 CW 为正面，这样
		# 渲染（CULL_BACK）与物理（单面凹形网格的可见/可碰撞侧）都在法线一侧。
		# 实测（tools/diag_winding.gd 红绿板对照）：CCW 传入时从法线侧看不到、
		# 射线与 Body 也从法线侧穿过；box() 各面都按 CW 传入所以一直正常。
		# 这里刻意不用 `for v in [a,b,c,a,c,d]`：每个面都 new 一个临时数组，
		# 一块 33m 的分块要建上千个面，光分配就够呛。改成固定 6 次展开，
		# 顶点顺序、法线、UV 与原实现完全一致。
		# 纯色/三平面材质既不要 UV 也不要顶点色，直接展开写数组：
		# 实测 3.97 -> 2.63 us/box，顶点序列逐字节不变。
		if not want_uv and not use_col:
			verts.append(a); verts.append(b); verts.append(c)
			verts.append(a); verts.append(c); verts.append(d)
			norms.append(n); norms.append(n); norms.append(n)
			norms.append(n); norms.append(n); norms.append(n)
			return
		var ny := absf(n.y)
		var nx := absf(n.x)
		# 0:a 1:b 2:c 3:a 4:c 5:d
		var va := a
		for i in range(6):
			var v: Vector3 = va
			if i == 1:
				v = b
			elif i == 2 or i == 4:
				v = c
			elif i == 5:
				v = d
			verts.append(v)
			norms.append(n)
			if use_col:
				cols.append(base_col * (1.0 - vert_hash * randf()))
			# 每个面的 UV 按该面的实际世界尺寸计算（米）
			if want_uv:
				if ny > 0.5:
					uvs.append(Vector2(v.x, v.z) * uv_scale)
				elif nx > 0.5:
					uvs.append(Vector2(v.z, v.y) * uv_scale)
				else:
					uvs.append(Vector2(v.x, v.y) * uv_scale)

	func triangle(a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> void:
		# 三个顶点直接展开，避免每个三角面 new 一个临时数组。
		verts.append(a)
		norms.append(n)
		if use_col:
			cols.append(base_col * (1.0 - vert_hash * randf()))
		if want_uv:
			if absf(n.y) > 0.5:
				uvs.append(Vector2(a.x, a.z) * uv_scale)
			elif absf(n.x) > 0.5:
				uvs.append(Vector2(a.z, a.y) * uv_scale)
			else:
				uvs.append(Vector2(a.x, a.y) * uv_scale)
		verts.append(b)
		norms.append(n)
		if use_col:
			cols.append(base_col * (1.0 - vert_hash * randf()))
		if want_uv:
			if absf(n.y) > 0.5:
				uvs.append(Vector2(b.x, b.z) * uv_scale)
			elif absf(n.x) > 0.5:
				uvs.append(Vector2(b.z, b.y) * uv_scale)
			else:
				uvs.append(Vector2(b.x, b.y) * uv_scale)
		verts.append(c)
		norms.append(n)
		if use_col:
			cols.append(base_col * (1.0 - vert_hash * randf()))
		if want_uv:
			if absf(n.y) > 0.5:
				uvs.append(Vector2(c.x, c.z) * uv_scale)
			elif absf(n.x) > 0.5:
				uvs.append(Vector2(c.z, c.y) * uv_scale)
			else:
				uvs.append(Vector2(c.x, c.y) * uv_scale)

	## 每个顶点带独立法线的三角形。地形高度场用得到：一个网格面里
	## 三个顶点的法线各不相同，否则 1.5 米级的地形会变成硬折面的低模。
	func tri_n(a: Vector3, b: Vector3, c: Vector3,
			na: Vector3, nb: Vector3, nc: Vector3) -> void:
		verts.append(a)
		norms.append(na)
		if use_col:
			cols.append(base_col * (1.0 - vert_hash * randf()))
		if want_uv:
			if absf(na.y) > 0.5:
				uvs.append(Vector2(a.x, a.z) * uv_scale)
			elif absf(na.x) > 0.5:
				uvs.append(Vector2(a.z, a.y) * uv_scale)
			else:
				uvs.append(Vector2(a.x, a.y) * uv_scale)
		verts.append(b)
		norms.append(nb)
		if use_col:
			cols.append(base_col * (1.0 - vert_hash * randf()))
		if want_uv:
			if absf(nb.y) > 0.5:
				uvs.append(Vector2(b.x, b.z) * uv_scale)
			elif absf(nb.x) > 0.5:
				uvs.append(Vector2(b.z, b.y) * uv_scale)
			else:
				uvs.append(Vector2(b.x, b.y) * uv_scale)
		verts.append(c)
		norms.append(nc)
		if use_col:
			cols.append(base_col * (1.0 - vert_hash * randf()))
		if want_uv:
			if absf(nc.y) > 0.5:
				uvs.append(Vector2(c.x, c.z) * uv_scale)
			elif absf(nc.x) > 0.5:
				uvs.append(Vector2(c.z, c.y) * uv_scale)
			else:
				uvs.append(Vector2(c.x, c.y) * uv_scale)

	func box(minb: Vector3, maxb: Vector3, faces := 63) -> void:
		var x0 := minb.x; var y0 := minb.y; var z0 := minb.z
		var x1 := maxb.x; var y1 := maxb.y; var z1 := maxb.z
		# 六面全建是绝对主路径（楼体、路面、家具都走它）。把 36 个顶点
		# 直接展开写进数组，省掉 6 次 quad() 调用：实测 3.97 -> 1.89 us/box。
		# 顶点顺序、法线、UV 与逐面写法完全一致（微基准逐字节比对通过）。
		# 只有既不要 UV 也不要顶点色时才能走；否则 UV/颜色数组会缺项。
		if faces == 63 and not want_uv and not use_col:
			_faces_all(x0, y0, z0, x1, y1, z1)
			return
		if faces & 1:  # +X
			quad(Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3(1, 0, 0))
		if faces & 2:  # -X
			quad(Vector3(x0, y0, z1), Vector3(x0, y0, z0), Vector3(x0, y1, z0), Vector3(x0, y1, z1), Vector3(-1, 0, 0))
		if faces & 4:  # +Y
			quad(Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(x0, y1, z1), Vector3(0, 1, 0))
		if faces & 8:  # -Y
			quad(Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y0, z0), Vector3(x0, y0, z0), Vector3(0, -1, 0))
		if faces & 16:  # +Z
			quad(Vector3(x1, y0, z1), Vector3(x0, y0, z1), Vector3(x0, y1, z1), Vector3(x1, y1, z1), Vector3(0, 0, 1))
		if faces & 32:  # -Z
			quad(Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3(0, 0, -1))

	func _faces_all(x0: float, y0: float, z0: float, x1: float, y1: float, z1: float) -> void:
		var p := Vector3(x1, y0, z0)
		var q := Vector3(x1, y0, z1)
		var r := Vector3(x1, y1, z1)
		var s := Vector3(x1, y1, z0)
		var n := Vector3(1, 0, 0)
		verts.append(p); verts.append(q); verts.append(r)
		verts.append(p); verts.append(r); verts.append(s)
		norms.append(n); norms.append(n); norms.append(n)
		norms.append(n); norms.append(n); norms.append(n)
		p = Vector3(x0, y0, z1); q = Vector3(x0, y0, z0)
		r = Vector3(x0, y1, z0); s = Vector3(x0, y1, z1)
		n = Vector3(-1, 0, 0)
		verts.append(p); verts.append(q); verts.append(r)
		verts.append(p); verts.append(r); verts.append(s)
		norms.append(n); norms.append(n); norms.append(n)
		norms.append(n); norms.append(n); norms.append(n)
		p = Vector3(x0, y1, z0); q = Vector3(x1, y1, z0)
		r = Vector3(x1, y1, z1); s = Vector3(x0, y1, z1)
		n = Vector3(0, 1, 0)
		verts.append(p); verts.append(q); verts.append(r)
		verts.append(p); verts.append(r); verts.append(s)
		norms.append(n); norms.append(n); norms.append(n)
		norms.append(n); norms.append(n); norms.append(n)
		p = Vector3(x0, y0, z1); q = Vector3(x1, y0, z1)
		r = Vector3(x1, y0, z0); s = Vector3(x0, y0, z0)
		n = Vector3(0, -1, 0)
		verts.append(p); verts.append(q); verts.append(r)
		verts.append(p); verts.append(r); verts.append(s)
		norms.append(n); norms.append(n); norms.append(n)
		norms.append(n); norms.append(n); norms.append(n)
		p = Vector3(x1, y0, z1); q = Vector3(x0, y0, z1)
		r = Vector3(x0, y1, z1); s = Vector3(x1, y1, z1)
		n = Vector3(0, 0, 1)
		verts.append(p); verts.append(q); verts.append(r)
		verts.append(p); verts.append(r); verts.append(s)
		norms.append(n); norms.append(n); norms.append(n)
		norms.append(n); norms.append(n); norms.append(n)
		p = Vector3(x0, y0, z0); q = Vector3(x1, y0, z0)
		r = Vector3(x1, y1, z0); s = Vector3(x0, y1, z0)
		n = Vector3(0, 0, -1)
		verts.append(p); verts.append(q); verts.append(r)
		verts.append(p); verts.append(r); verts.append(s)
		norms.append(n); norms.append(n); norms.append(n)
		norms.append(n); norms.append(n); norms.append(n)

	## 绕 Y 轴旋转的长方体。小陈设把几块板/框合成一个网格时用得到。
	func box_rot(center: Vector3, size: Vector3, yaw: float, faces := 63) -> void:
		var h := size * 0.5
		var rot := Basis(Vector3.UP, yaw)
		var c := PackedVector3Array()
		c.resize(8)
		var k := 0
		for sx in range(2):
			var lx := -h.x if sx == 0 else h.x
			for sy in range(2):
				var ly := -h.y if sy == 0 else h.y
				for sz in range(2):
					var lz := -h.z if sz == 0 else h.z
					c[k] = center + rot * Vector3(lx, ly, lz)
					k += 1
		if faces & 1:
			quad(c[4], c[5], c[7], c[6], rot * Vector3(1, 0, 0))
		if faces & 2:
			quad(c[1], c[0], c[2], c[3], rot * Vector3(-1, 0, 0))
		if faces & 4:
			quad(c[2], c[6], c[7], c[3], rot * Vector3(0, 1, 0))
		if faces & 8:
			quad(c[1], c[5], c[4], c[0], rot * Vector3(0, -1, 0))
		if faces & 16:
			quad(c[5], c[1], c[3], c[7], rot * Vector3(0, 0, 1))
		if faces & 32:
			quad(c[0], c[4], c[6], c[2], rot * Vector3(0, 0, -1))

	func is_empty() -> bool:
		return verts.is_empty()

	func build(node_mat: Material) -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		# 快速路径：材质是 uv1_world_triplanar 时，Godot 用世界坐标自己构造
		# 切线基，网格里的 TANGENT 完全不参与着色。这时跳过 generate_tangents()
		# 并用 ArrayMesh 直接提交，6000 顶点从 2.1ms 降到 0.4ms。
		# 分块流式加载每帧都在建块，这条路径是达标的关键。
		# want_tangents 默认 true，其余 36 个层级的生成器行为完全不变。
		if not want_tangents and not use_col:
			var arr := []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = verts
			arr[Mesh.ARRAY_NORMAL] = norms
			if want_uv:
				arr[Mesh.ARRAY_TEX_UV] = uvs
			var am := ArrayMesh.new()
			am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			if node_mat:
				am.surface_set_material(0, node_mat)
			mi.mesh = am
			return mi
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		if use_col:
			st.set_color(Color.WHITE)
		for i in range(verts.size()):
			st.set_normal(norms[i])
			if use_col:
				st.set_color(cols[i])
			if want_uv:
				st.set_uv(uvs[i])
			st.add_vertex(verts[i])
		if node_mat:
			st.set_material(node_mat)
		# 必须生成切线！
		# 表面材质 shader 用了 NORMAL_MAP（三平面法线贴图），而法线贴图需要
		# TANGENT 才能正确重建切线空间。SurfaceTool 不会自动生成它，
		# 缺切线时 Godot 的着色会退化 —— 表现就是"墙发黑、怎么加灯都不亮"。
		# 有 UV 才能生成切线，所以这行要放在设完 UV 之后、commit 之前。
		if want_uv:
			st.generate_tangents()
		mi.mesh = st.commit()
		return mi

static func add_collision(mi: MeshInstance3D, layer := LAYER_WORLD) -> StaticBody3D:
	var shape := mi.mesh.create_trimesh_shape()
	var body := StaticBody3D.new()
	body.collision_layer = layer
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	cs.shape = shape
	body.add_child(cs)
	return body

static func box_body(size: Vector3, layer := LAYER_WORLD) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = layer
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	cs.shape = b
	body.add_child(cs)
	return body

# =====================================================================================
# 场景细节构件生成（委托给 detail_builder.gd）
# =====================================================================================

const DetailBuilder := preload("res://scripts/world/detail_builder.gd")

static func build_all_details(level: Node3D, def: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	return DetailBuilder.build_all_details(level, def, rng)
