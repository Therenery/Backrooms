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
	# 一张贴图铺多少米。写字楼吊顶板/墙纸/地毯按真实尺寸来。
	match kind:
		"wallpaper": return 1.2    # 1.2m x 1.2m，花纹不会被缩成噪点
		"carpet": return 2.0
		"ceiling", "ceiling_mineral", "ceiling_office": return 2.4 # 矿棉板 1.2x0.6 / 办公室方格 0.6x0.6，一张贴图铺 2.4 米
		"tile": return 1.0
		"concrete": return 3.0
		"asphalt": return 4.0
		"wood": return 1.6
		"brick": return 1.5
		# ---- 追加的下载材质 ----
		"plaster": return 2.0           # 破损灰泥：一整面墙铺 2 米
		"painted_concrete": return 2.5  # 刷漆混凝土
		"brick_patch": return 2.0       # 红砖补丁
		"concrete_floor": return 3.5    # 混凝土地面（比墙面尺度大）
		"sand": return 3.0              # 砂石
		"grass": return 2.6             # 草地
		_: return 2.0

static func kind_normal_strength(kind: String) -> float:
	# 注意：高度值是 0..1 的慢变化场，梯度很小。要得到可见凹凸，
	# 这个强度必须给到 5~20 这个量级，而不是 1 上下。
	match kind:
		"carpet": return 9.0     # 绒面：细密的毛糙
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
		_: return 10.0

static func kind_rough_base(kind: String) -> float:
	match kind:
		"carpet": return 0.95
		"ceiling", "ceiling_mineral": return 0.92
		"ceiling_office": return 0.88
		"tile": return 0.35
		"concrete", "concrete_floor": return 0.92
		"asphalt": return 0.88
		"plaster": return 0.88
		"wood": return 0.6
		"brick": return 0.9
		_: return 0.9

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

## 程序化/真实 PBR 材质。kind: wallpaper/carpet/ceiling/tile/concrete/asphalt/wood/brick
##
## 返回的是**三平面投影的 ShaderMaterial**，不是 StandardMaterial3D。
## 原因见 assets/shaders/surface_triplanar.gdshader 的注释：
## 程序化几何是轴向面，普通 UV 会让地板沿视线方向被拉成长条。
static func pbr(kind: String, base: Color, seed := 1, uv := 0.0) -> ShaderMaterial:
	var key := "pbr:" + kind + ":" + base.to_html(false) + ":" + str(seed) + ":" + str(uv)
	if _mat_cache.has(key):
		return _mat_cache[key]
	var sh: Shader = _surf_shader()
	var m := ShaderMaterial.new()
	m.shader = sh
	var albedo_tex: Texture2D
	var normal_tex: Texture2D
	var rough_tex: Texture2D
	var tint := Color(1, 1, 1)
	var meters := kind_uv_meters(kind)
	# 吊顶故意**只用程序化**：矿棉板的 T 型龙骨格用程序化生成才准，
	# 而 Poly Haven 的 ceiling_interior 是"起皮涂料"，看着像粗糙石面，不像办公楼吊顶。
	var real := "" if kind in ["ceiling", "ceiling_mineral", "ceiling_office", "plaster"] else _real_files(kind, "albedo")
	if real != "":
		albedo_tex = load(real)
		var rn := _real_files(kind, "normal")
		normal_tex = load(rn) if rn != "" else _flat_normal()
		var rr := _real_files(kind, "roughness")
		rough_tex = load(rr) if rr != "" else _flat_white()
		tint = real_tint(kind, base)
	else:
		var s := surface(kind, base, seed)
		albedo_tex = s["albedo"]
		normal_tex = s["normal"]
		rough_tex = s["rough"]
		meters = float(s["uv"])
	m.set_shader_parameter("albedo_tex", albedo_tex)
	m.set_shader_parameter("normal_tex", normal_tex)
	m.set_shader_parameter("rough_tex", rough_tex)
	m.set_shader_parameter("tile_meters", meters)
	m.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
	m.set_shader_parameter("normal_strength", 1.0)
	m.set_shader_parameter("rough_scale", 1.0)
	var spec := 0.22
	if kind in ["concrete", "concrete_floor", "asphalt"]:
		spec = 0.16
	elif kind in ["plaster", "carpet"]:
		spec = 0.14
	elif kind == "tile":
		spec = 0.45
	m.set_shader_parameter("specular", spec)
	m.set_meta("uv_meters", meters)
	_mat_cache[key] = m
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

## 真实贴图的染色。
##
## 真实素材是"写实"的，但后室 Level 0 的标志色是**饱和的暖黄**——真实世界的
## 旧壁纸远没有那么黄。所以这里把贴图**往暖黄方向压**（限制 R/B 通道，
## 而不是单纯乘一个大于 1 的系数），这样既拿到后室的色，又不会过曝丢失细节、
## 也不会把灰褐壁纸变成灰白。
static func real_tint(kind: String, base: Color) -> Color:
	match kind:
		"wallpaper":
			# 后室标志黄：抬高 R/G 的上限，压住 B
			return Color(1.55, 1.30, 0.60)
		"carpet":
			return Color(1.22, 1.10, 0.72)
		"ceiling":
			return Color(1.05, 1.03, 0.97)
		"wood":
			return Color(1.08, 0.94, 0.80)
		"concrete", "tile":
			return Color(1.02, 1.00, 0.96)
		_:
			return Color(1.0, 1.0, 1.0)

## 纯色材质（管道、家具等小物件）
static func plain_material(key: String, col: Color, rough := 0.9, emissive_e := 0.0) -> StandardMaterial3D:
	var k := "plain:" + key
	if _mat_cache.has(k):
		return _mat_cache[k]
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

## 兼容旧调用：make_material(key, base, pattern, seed, rough, uv) -> pbr
static func make_material(key: String, base: Color, pattern := "noise", seed := 1,
		rough := 0.95, uv := 2.0) -> ShaderMaterial:
	var kind := pattern
	match pattern:
		"noise": kind = "concrete"
		"carpet": kind = "carpet"
		"stripes": kind = "wallpaper"
		"tile": kind = "tile"
		"brick": kind = "brick"
		"checker": kind = "tile"
		"ceiling", "ceiling_mineral": kind = "ceiling_mineral"
		"ceiling_office": kind = "ceiling_office"
	return pbr(kind, base, seed)

## 兼容旧调用：make_texture(key, base, pattern, seed, px)
static func make_texture(key: String, base: Color, pattern := "noise", seed := 1, px := 128) -> ImageTexture:
	if _tex_cache.has(key):
		return _tex_cache[key]
	var kind := pattern
	match pattern:
		"stripes": kind = "wallpaper"
		"tile": kind = "tile"
		"brick": kind = "brick"
		"carpet": kind = "carpet"
		"noise": kind = "concrete"
		"ceiling", "ceiling_mineral": kind = "ceiling_mineral"
		"ceiling_office": kind = "ceiling_office"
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
	var uv_scale := 0.0        # 现在用三平面投影，UV 不再需要（保留字段兼容旧调用）
	var vert_hash := 0.15      # 顶点色暗斑
	var cols := PackedColorArray()
	var use_col := false
	var base_col := Color(1, 1, 1)

	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3) -> void:
		# abcd 逆时针（从法线侧看）
		var tris := [a, b, c, a, c, d]
		for v in tris:
			verts.append(v)
			norms.append(n)
			if use_col:
				cols.append(base_col * (1.0 - vert_hash * randf()))
			uvs.append(Vector2(v.x + v.z, v.y) * uv_scale)
	func triangle(a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> void:
		for v in [a, b, c]:
			verts.append(v)
			norms.append(n)
			if use_col:
				cols.append(base_col * (1.0 - vert_hash * randf()))
			uvs.append(Vector2(v.x + v.z, v.y) * uv_scale)

	func box(minb: Vector3, maxb: Vector3, faces := 63) -> void:
		var x0 := minb.x; var y0 := minb.y; var z0 := minb.z
		var x1 := maxb.x; var y1 := maxb.y; var z1 := maxb.z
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

	func is_empty() -> bool:
		return verts.is_empty()

	func build(node_mat: Material) -> MeshInstance3D:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		if use_col:
			st.set_color(Color.WHITE)
		for i in range(verts.size()):
			st.set_normal(norms[i])
			if use_col:
				st.set_color(cols[i])
			st.set_uv(uvs[i])
			st.add_vertex(verts[i])
		if node_mat:
			st.set_material(node_mat)
		# 必须生成切线！
		# 表面材质 shader 用了 NORMAL_MAP（三平面法线贴图），而法线贴图需要
		# TANGENT 才能正确重建切线空间。SurfaceTool 不会自动生成它，
		# 缺切线时 Godot 的着色会退化 —— 表现就是"墙发黑、怎么加灯都不亮"。
		# 有 UV 才能生成切线，所以这行要放在设完 UV 之后、commit 之前。
		st.generate_tangents()
		var mesh := st.commit()
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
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
