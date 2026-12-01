extends RefCounted
## Level 906 —— "The Cygnus Archive" / 天鹅座档案馆
##
## 原页（backrooms-wiki.wikidot.com/level-906）要点：
##   · 巨大、似乎无尽的图书馆，哥特 / 维多利亚 / 巴洛克混在一起
##   · 木书架高不见顶，一部分不受重力影响、悬空漂浮，要靠木梯才够得着
##   · 烛台从"不可能高的天花板"垂下，却足以照亮整座图书馆
##   · 天花板有彩绘玻璃与风景画
##   · 木地板铺蓝色天鹅绒地毯，带金色纹饰
##
## 构图：玩家站在中殿正中轴线上、面朝纵深（-Z）。前方 90 米无墙，
## 两侧是连续尖拱券书架龛，头顶六组烛台沿轴线排到黑暗里。

# ---- 中殿横断面 ----
const X0 := 46.0            # 左书架面（面向中殿）
const X1 := 60.0            # 右书架面
const AX := 53.0            # 中轴
const HALF := 7.0           # 中殿半宽
const Z0 := 6.0             # 远端（尽头）
const Z1 := 102.0           # 近端（出生点背后）
const BAY := 4.0            # 开间柱距
const NBAY := 24            # 单侧开间数
const PIER_Z := 0.85        # 方柱进深（沿 Z）
const PIER_FRONT := 45.58   # 柱面（向中殿凸出 0.42）
const SHELF_FACE := 46.0    # 书架前缘
const SHELF_BACK := 45.10   # 书架背板
const SHELF_MID := 45.55    # 层板进深中点

# ---- 竖向分层 ----
const SPRING1 := 5.55       # 一层拱起拱线
const RISE1 := 2.25         # 一层拱矢高
const GALLERY_Y := 8.75     # 回廊楼板面
const SPRING2 := 11.95      # 二层拱起拱线
const RISE2 := 2.75
const CORNICE_Y := 15.15    # 檐口 / 拱顶起拱线
const VAULT_SPRING := CORNICE_Y  # 拱顶起拱线（与檐口同高）
const VAULT_APEX := 25.20   # 拱顶最高点

const A1 := (BAY - PIER_Z) * 0.5   # 一层拱半跨 = 1.575

const CARPET_X0 := 51.0
const CARPET_X1 := 55.0

const ModelsDB := preload("res://scripts/world/models.gd")

const BOOK_COLS := [
	Color(0.34, 0.085, 0.065), Color(0.085, 0.185, 0.105), Color(0.44, 0.30, 0.115),
	Color(0.085, 0.135, 0.315), Color(0.075, 0.062, 0.050), Color(0.655, 0.585, 0.455),
	Color(0.375, 0.175, 0.095), Color(0.135, 0.215, 0.245), Color(0.245, 0.055, 0.105),
	Color(0.30, 0.26, 0.16),
]

const BOOK_BUILDERS := 10


static func build(lv) -> void:
	lv._init_grid_open()
	lv.def["wall_h"] = VAULT_APEX
	lv.def["light_e_max"] = 16.0
	lv.def["light_cap"] = 24

	var M := _materials(lv)
	var B := {}
	for k in M.keys():
		if k.begins_with("book_"):
			continue
		var b := Geom.Builder.new()
		b.mat = M[k]
		if M[k] is StandardMaterial3D and (M[k] as StandardMaterial3D).albedo_texture == null:
			# 纯色材质没有法线贴图，切线/UV 全部跳过，几万个盒子才建得动。
			b.want_uv = false
			b.want_tangents = false
		B[k] = b

	var book_b: Array = []
	for i in range(BOOK_BUILDERS):
		var bb := Geom.Builder.new()
		bb.mat = M["book_%d" % i]
		bb.want_uv = false
		bb.want_tangents = false
		book_b.append(bb)

	_floor(lv, B)
	_carpet(lv, B)
	_outer_shell(lv, B)
	_end_walls(lv, B)
	_arcade(lv, B, book_b, 0)
	_arcade(lv, B, book_b, 1)
	_vault(lv, B)
	_chandeliers(lv, B)
	_study_nooks(lv, B, book_b)
	_floating_stacks(lv, B, book_b)
	_clutter(lv, B, book_b)
	_collision(lv, B)

	for k in B.keys():
		if k == "collide":
			continue
		_push(lv, B[k])
	for bb in book_b:
		_push(lv, bb)

	_env(lv)
	_walk(lv)

	# 站在中殿正中轴线上，面朝 -Z（纵深方向）。前方 90 米内没有任何墙。
	lv.spawn_cell = Vector3(AX, 0.0, 96.6)
	lv.spawn_yaw = 0.0


# =====================================================================================
# 材质
# =====================================================================================

static func _materials(lv) -> Dictionary:
	var M := {}
	# tint_raw：跳过 tex_tint 的提亮/去饱和，木色才能压到真正的胡桃色。
	M["floor"] = lv._pbr("oak_wood_planks", 1.6, Color(0.60, 0.38, 0.22), {"tint_raw": true, "roughness": 0.70})
	M["wood"] = lv._pbr("oak_wood_planks", 1.15, Color(0.98, 0.74, 0.52), {"tint_raw": true, "roughness": 0.60})
	M["wood_dark"] = lv._pbr("oak_wood_planks", 0.85, Color(0.50, 0.355, 0.235), {"tint_raw": true, "roughness": 0.72})
	M["wood_back"] = lv._pbr("oak_wood_planks", 0.65, Color(0.155, 0.105, 0.070), {"tint_raw": true, "roughness": 0.92})
	M["stone"] = lv._pbr("concrete_slab_wall_02", 1.3, Color(1.22, 1.12, 0.94), {"roughness": 0.86})
	M["brass"] = lv._pbr("metal_plate", 0.55, Color(1.35, 1.02, 0.52), {"tint_raw": true, "metallic": 1.0, "roughness": 0.30})
	M["iron"] = lv._pbr("metal_plate", 0.8, Color(0.14, 0.13, 0.12), {"tint_raw": true, "metallic": 1.0, "roughness": 0.58})
	M["velvet"] = lv._pbr("poly_wool_herringbone", 0.55, Color(0.30, 0.46, 1.05), {"roughness": 0.97})
	M["velvet_dark"] = lv._pbr("poly_wool_herringbone", 0.40, Color(0.11, 0.17, 0.42), {"roughness": 0.97})

	M["gold"] = _flat(Color(0.74, 0.55, 0.21), 0.42, 0.35)
	M["wax"] = _flat(Color(0.88, 0.82, 0.66), 0.62, 0.0)
	M["flame"] = _flat(Color(1.0, 0.80, 0.44), 0.35, 7.0)
	M["glow"] = _flat(Color(1.0, 0.70, 0.36), 0.5, 2.6)
	M["void"] = _flat(Color(0.010, 0.008, 0.007), 1.0, 0.0)
	M["paper"] = _flat(Color(0.70, 0.655, 0.545), 0.88, 0.0)
	M["collide"] = _flat(Color(0.4, 0.4, 0.4), 1.0, 0.0)

	M["fresco"] = _fresco_mat(1201, 14.0, 0.26)
	M["fresco_panel"] = _fresco_mat(2207, 9.0, 0.42)
	M["glass"] = _glass_mat(3301, 3.0, 0.9)
	M["glass_cold"] = _glass_mat(4409, 4.0, 0.62)

	for i in range(BOOK_BUILDERS):
		M["book_%d" % i] = _flat(BOOK_COLS[i], 0.80, 0.0)
	return M


static func _flat(col: Color, rough: float, emis: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = 0.0
	if emis > 0.0:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = emis
	return m


## 天花湿壁画：暖赭底 + 云斑 + 冷色块 + 细竖笔触，远看像褪色的宗教画。
static func _fresco_mat(seed_v: int, tile_m: float, emis: float) -> StandardMaterial3D:
	var w := 384
	var img := Image.create(w, w, false, Image.FORMAT_RGB8)
	var n1 := FastNoiseLite.new()
	n1.seed = seed_v
	n1.frequency = 0.0075
	n1.fractal_octaves = 4
	var n2 := FastNoiseLite.new()
	n2.seed = seed_v + 37
	n2.frequency = 0.030
	n2.fractal_octaves = 3
	var n3 := FastNoiseLite.new()
	n3.seed = seed_v + 91
	n3.frequency = 0.085
	n3.fractal_octaves = 2
	var base := Color(0.115, 0.085, 0.055)
	var warm := Color(0.42, 0.30, 0.145)
	var gold := Color(0.62, 0.47, 0.22)
	var cool := Color(0.14, 0.19, 0.33)
	for y in range(w):
		for x in range(w):
			var v: float = n1.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			var u: float = n2.get_noise_2d(float(x), float(y)) * 0.5 + 0.5
			var c: Color = base.lerp(warm, clampf(v * 1.6 - 0.20, 0.0, 1.0))
			if u > 0.56:
				c = c.lerp(cool, clampf((u - 0.56) * 1.9, 0.0, 0.62))
			elif u < 0.36:
				c = c.lerp(gold, clampf((0.36 - u) * 2.4, 0.0, 0.55))
			# 竖向笔触：模拟人物衣褶与建筑线脚，避免整片糊成噪声
			var s: float = sin(float(x) * 0.30 + float(n3.get_noise_2d(float(x) * 2.0, float(y))) * 9.0)
			c = c * (1.0 + s * 0.10)
			img.set_pixel(x, y, c)
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.roughness = 0.94
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE / tile_m
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if emis > 0.0:
		m.emission_enabled = true
		m.emission = Color(1.0, 0.95, 0.86)
		m.emission_texture = tex
		m.emission_energy_multiplier = emis
	return m


## 彩色玻璃：铅条网格 + 每格随机色块，中心略提亮。
static func _glass_mat(seed_v: int, tile_m: float, emis: float) -> StandardMaterial3D:
	var w := 192
	var h := 256
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	var pal := [
		Color(0.44, 0.075, 0.06), Color(0.72, 0.46, 0.11), Color(0.075, 0.16, 0.46),
		Color(0.085, 0.27, 0.15), Color(0.28, 0.09, 0.32), Color(0.66, 0.57, 0.34),
	]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var cols := 7
	var rows := 11
	var cw := float(w) / float(cols)
	var ch := float(h) / float(rows)
	img.fill(Color(0.030, 0.026, 0.024))
	for r in range(rows):
		for c in range(cols):
			var col: Color = pal[rng.randi_range(0, pal.size() - 1)]
			col = col * rng.randf_range(0.70, 1.20)
			var x0 := int(float(c) * cw) + 3
			var x1 := int(float(c + 1) * cw) - 3
			var y0 := int(float(r) * ch) + 3
			var y1 := int(float(r + 1) * ch) - 3
			for y in range(y0, y1):
				for x in range(x0, x1):
					var dy := absf(float(y) - float(y0 + y1) * 0.5) / (float(y1 - y0) * 0.5 + 1.0)
					img.set_pixel(x, y, col * (1.0 - dy * 0.18))
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.roughness = 0.30
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE / tile_m
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.emission_enabled = true
	m.emission = Color(1.0, 0.97, 0.90)
	m.emission_texture = tex
	m.emission_energy_multiplier = emis
	return m


# =====================================================================================
# 低层几何工具
# =====================================================================================

static func _push(lv, b: Geom.Builder) -> void:
	if b.is_empty():
		return
	lv.add_child(b.build(b.mat))


## 自动纠正绕向的四边形。n 是想要的可见侧法线。
static func _q(b: Geom.Builder, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n: Vector3) -> void:
	var c := (p1 - p0).cross(p2 - p0)
	if c.dot(n) > 0.0:
		b.quad(p0, p3, p2, p1, n)
	else:
		b.quad(p0, p1, p2, p3, n)


static func _tri(b: Geom.Builder, p0: Vector3, p1: Vector3, p2: Vector3, n: Vector3) -> void:
	if (p1 - p0).cross(p2 - p0).dot(n) > 0.0:
		b.triangle(p0, p2, p1, n)
	else:
		b.triangle(p0, p1, p2, n)


## 任意方向的方棱：吊灯链、烛臂、栏杆斜撑都用它。
static func _beam(b: Geom.Builder, a: Vector3, c: Vector3, w: float, h: float) -> void:
	var d := c - a
	var L := d.length()
	if L < 0.0005:
		return
	var dir := d / L
	var up := Vector3.UP if absf(dir.y) < 0.92 else Vector3.RIGHT
	var s1 := dir.cross(up).normalized() * (w * 0.5)
	var s2 := s1.cross(dir).normalized() * (h * 0.5)
	var A := [a + s1 + s2, a - s1 + s2, a - s1 - s2, a + s1 - s2]
	var C := [c + s1 + s2, c - s1 + s2, c - s1 - s2, c + s1 - s2]
	for i in range(4):
		var j := (i + 1) % 4
		var n: Vector3 = ((A[i] - a) + (A[j] - a)).normalized()
		_q(b, A[i], C[i], C[j], A[j], n)
	_q(b, A[0], A[1], A[2], A[3], -dir)
	_q(b, C[0], C[1], C[2], C[3], dir)


## 任意朝向的长方体（绕 Y 转 + 侧倾）。歪斜的书、斜撑用得到。
static func _obox(b: Geom.Builder, c: Vector3, s: Vector3, rot: Basis, faces := 63) -> void:
	var h := s * 0.5
	var p := []
	for i in range(8):
		var lx := h.x if (i & 1) != 0 else -h.x
		var ly := h.y if (i & 2) != 0 else -h.y
		var lz := h.z if (i & 4) != 0 else -h.z
		p.append(c + rot * Vector3(lx, ly, lz))
	if faces & 1:
		_q(b, p[4], p[5], p[7], p[6], rot * Vector3(1, 0, 0))
	if faces & 2:
		_q(b, p[1], p[0], p[2], p[3], rot * Vector3(-1, 0, 0))
	if faces & 4:
		_q(b, p[2], p[6], p[7], p[3], rot * Vector3(0, 1, 0))
	if faces & 8:
		_q(b, p[1], p[5], p[4], p[0], rot * Vector3(0, -1, 0))
	if faces & 16:
		_q(b, p[5], p[1], p[3], p[7], rot * Vector3(0, 0, 1))
	if faces & 32:
		_q(b, p[0], p[4], p[6], p[2], rot * Vector3(0, 0, -1))


## 尖拱（两段圆弧）：半跨 a、矢高 h，返回 Vector2(z 偏移, y)。
static func _arch_pts(a: float, ys: float, h: float, n: int) -> Array:
	var c := (h * h - a * a) / (2.0 * a)
	var R := a + c
	var pts: Array = []
	for i in range(n + 1):
		var t := float(i) / float(n)
		var z := lerpf(-a, a, t)
		var q := absf(z) + c
		var dy := sqrt(maxf(R * R - q * q, 0.0))
		pts.append(Vector2(z, ys + dy))
	return pts


## 尖拱在高度 y 处的半宽（用于让书架跟着拱形收进去）。
static func _arch_half(a: float, ys: float, h: float, y: float) -> float:
	if y <= ys:
		return a
	var dy := y - ys
	if dy >= h:
		return 0.0
	var c := (h * h - a * a) / (2.0 * a)
	var R := a + c
	return sqrt(maxf(R * R - dy * dy, 0.0)) - c


# =====================================================================================
# 地面 / 地毯
# =====================================================================================

static func _floor(lv, B: Dictionary) -> void:
	var b: Geom.Builder = B["floor"]
	b.box(Vector3(X0 - 1.4, -0.6, Z0 - 1.4), Vector3(X1 + 1.4, 0.0, Z1 + 1.4))
	# 地板拼缝：沿中殿每 1.6 m 一道，给纵深一个刻度
	var seams: Geom.Builder = B["wood_back"]
	var z := Z0
	while z < Z1:
		seams.box(Vector3(X0, 0.001, z - 0.014), Vector3(X1, 0.004, z + 0.014))
		z += 1.6
	# 常年被踩出来的两条深色磨痕
	var wear: Geom.Builder = B["wood_back"]
	for x in [49.4, 56.6]:
		wear.box(Vector3(x - 0.55, 0.002, Z0 + 2.0), Vector3(x + 0.55, 0.004, Z1 - 2.0))


static func _carpet(lv, B: Dictionary) -> void:
	var v: Geom.Builder = B["velvet"]
	var d: Geom.Builder = B["velvet_dark"]
	var g: Geom.Builder = B["gold"]
	var x0 := CARPET_X0
	var x1 := CARPET_X1
	var z0 := Z0 + 0.9
	var z1 := Z1 - 0.9

	# 底层包边（略宽、略低），地毯有厚度
	d.box(Vector3(x0 - 0.11, 0.0, z0 - 0.11), Vector3(x1 + 0.11, 0.032, z1 + 0.11))
	v.box(Vector3(x0, 0.0, z0), Vector3(x1, 0.052, z1))

	# 金色纹饰：外框 + 内框
	var bw := 0.17
	g.box(Vector3(x0 + 0.20, 0.049, z0 + 0.20), Vector3(x1 - 0.20, 0.057, z0 + 0.20 + bw))
	g.box(Vector3(x0 + 0.20, 0.049, z1 - 0.20 - bw), Vector3(x1 - 0.20, 0.057, z1 - 0.20))
	g.box(Vector3(x0 + 0.20, 0.049, z0 + 0.20), Vector3(x0 + 0.20 + bw, 0.057, z1 - 0.20))
	g.box(Vector3(x1 - 0.20 - bw, 0.049, z0 + 0.20), Vector3(x1 - 0.20, 0.057, z1 - 0.20))
	var inb := 0.085
	g.box(Vector3(x0 + 0.56, 0.049, z0 + 0.56), Vector3(x1 - 0.56, 0.055, z0 + 0.56 + inb))
	g.box(Vector3(x0 + 0.56, 0.049, z1 - 0.56 - inb), Vector3(x1 - 0.56, 0.055, z1 - 0.56))
	g.box(Vector3(x0 + 0.56, 0.049, z0 + 0.56), Vector3(x0 + 0.56 + inb, 0.055, z1 - 0.56))
	g.box(Vector3(x1 - 0.56 - inb, 0.049, z0 + 0.56), Vector3(x1 - 0.56, 0.055, z1 - 0.56))

	# 边框里的连续花饰：菱形 + 小花，每 0.95 m 一组
	var zz := z0 + 1.0
	while zz < z1 - 1.0:
		for px in [x0 + 0.29, x1 - 0.49]:
			g.box(Vector3(px, 0.049, zz - 0.085), Vector3(px + 0.20, 0.056, zz + 0.085))
			g.box(Vector3(px + 0.075, 0.049, zz - 0.14), Vector3(px + 0.125, 0.056, zz + 0.14))
		zz += 0.95
	var xx := x0 + 1.0
	while xx < x1 - 1.0:
		for pz in [z0 + 0.29, z1 - 0.49]:
			g.box(Vector3(xx - 0.085, 0.049, pz), Vector3(xx + 0.085, 0.056, pz + 0.20))
		xx += 0.95

	# 中轴细金线
	g.box(Vector3(AX - 0.055, 0.050, z0 + 0.75), Vector3(AX + 0.055, 0.055, z1 - 0.75))

	# 磨损：靠边的绒面被踩秃，露出底衬
	for i in range(70):
		var sx: float = x0 + 0.05 if lv.rng.randf() < 0.5 else x1 - 0.45
		var sz: float = lv.rng.randf_range(z0 + 0.5, z1 - 0.5)
		var w: float = lv.rng.randf_range(0.06, 0.34)
		d.box(Vector3(sx, 0.050, sz), Vector3(sx + 0.40, 0.054, sz + w))


# =====================================================================================
# 外壳 / 端墙
# =====================================================================================

## 中殿外侧的实心体量：挡住一切漏光，也避免从缝里看到虚空。
static func _outer_shell(lv, B: Dictionary) -> void:
	var s: Geom.Builder = B["void"]
	s.box(Vector3(-2.0, -1.0, -2.0), Vector3(SHELF_BACK - 0.02, 34.0, Z1 + 2.0))
	s.box(Vector3(SHELF_BACK - 0.02, 0.0, -2.0), Vector3(X1 + 6.0, 34.0, Z0 - 0.02))
	s.box(Vector3(SHELF_BACK - 0.02, 0.0, Z1 + 0.02), Vector3(X1 + 6.0, 34.0, Z1 + 2.0))
	s.box(Vector3(X1 + 0.02, -1.0, -2.0), Vector3(X1 + 6.0, 34.0, Z1 + 2.0))


static func _end_walls(lv, B: Dictionary) -> void:
	var wd: Geom.Builder = B["wood_dark"]
	var st: Geom.Builder = B["stone"]
	var bk: Geom.Builder = B["void"]
	var gl: Geom.Builder = B["glass_cold"]
	var w: Geom.Builder = B["wood"]
	var g: Geom.Builder = B["gold"]

	# ---- 远端（z=Z0）：一道大尖拱，后面是纯粹的黑暗 ----
	var a := 2.55
	var ys := 7.2
	var rise := 3.4
	var arch := _arch_pts(a, ys, rise, 14)
	# 拱两侧的墙体
	wd.box(Vector3(X0 - 0.2, 0.0, Z0 - 0.7), Vector3(AX - a, VAULT_APEX, Z0))
	wd.box(Vector3(AX + a, 0.0, Z0 - 0.7), Vector3(X1 + 0.2, VAULT_APEX, Z0))
	for i in range(arch.size() - 1):
		var p0: Vector2 = arch[i]
		var p1: Vector2 = arch[i + 1]
		_q(wd, Vector3(AX + p0.x, p0.y, Z0), Vector3(AX + p1.x, p1.y, Z0),
			Vector3(AX + p1.x, VAULT_APEX, Z0), Vector3(AX + p0.x, VAULT_APEX, Z0), Vector3(0, 0, 1))
	# 门洞内的黑
	bk.box(Vector3(AX - a - 0.15, -0.3, Z0 - 16.0), Vector3(AX + a + 0.15, ys + rise + 0.3, Z0 - 0.05))
	# 门框：石带 + 双柱
	_band_x(st, arch, AX, Z0 + 0.02, 0.36, 0.30, Vector3(0, 0, 1))
	st.box(Vector3(AX - a - 0.40, 0.0, Z0 + 0.0), Vector3(AX - a, ys, Z0 + 0.36))
	st.box(Vector3(AX + a, 0.0, Z0 + 0.0), Vector3(AX + a + 0.40, ys, Z0 + 0.36))
	# 柱头线脚
	g.box(Vector3(AX - a - 0.44, ys - 0.10, Z0 + 0.0), Vector3(AX - a + 0.02, ys + 0.02, Z0 + 0.38))
	g.box(Vector3(AX + a - 0.02, ys - 0.10, Z0 + 0.0), Vector3(AX + a + 0.44, ys + 0.02, Z0 + 0.38))

	# 玫瑰窗（石框 + 玻璃圆盘 + 放射窗棂）
	var rc := Vector3(AX, 18.6, Z0 + 0.05)
	_disc(gl, rc, 3.0, 44, Vector3(0, 0, 1))
	for i in range(16):
		var ang := TAU * float(i) / 16.0
		_beam(st, rc + Vector3(cos(ang) * 0.5, sin(ang) * 0.5, 0.10),
			rc + Vector3(cos(ang) * 3.0, sin(ang) * 3.0, 0.10), 0.10, 0.10)
	_ring(st, rc + Vector3(0, 0, 0.10), 3.05, 44, 0.16)
	_ring(st, rc + Vector3(0, 0, 0.10), 1.55, 30, 0.10)

	# ---- 近端（z=Z1）：两扇包铜木门 ----
	var nw := 2.4
	wd.box(Vector3(X0 - 0.2, 0.0, Z1), Vector3(AX - nw, VAULT_APEX, Z1 + 0.7))
	wd.box(Vector3(AX + nw, 0.0, Z1), Vector3(X1 + 0.2, VAULT_APEX, Z1 + 0.7))
	var narch := _arch_pts(nw, 6.6, 2.6, 14)
	for i in range(narch.size() - 1):
		var p0: Vector2 = narch[i]
		var p1: Vector2 = narch[i + 1]
		_q(wd, Vector3(AX + p0.x, p0.y, Z1), Vector3(AX + p1.x, p1.y, Z1),
			Vector3(AX + p1.x, VAULT_APEX, Z1), Vector3(AX + p0.x, VAULT_APEX, Z1), Vector3(0, 0, -1))
	w.box(Vector3(AX - nw, 0.0, Z1 - 0.16), Vector3(AX - 0.05, 6.7, Z1))
	w.box(Vector3(AX + 0.05, 0.0, Z1 - 0.16), Vector3(AX + nw, 6.7, Z1))
	for i in range(narch.size() - 1):
		var p0: Vector2 = narch[i]
		var p1: Vector2 = narch[i + 1]
		_beam(st, Vector3(AX + p0.x, p0.y, Z1 - 0.14), Vector3(AX + p1.x, p1.y, Z1 - 0.14), 0.30, 0.24)
	# 门板分格
	for sx in [-1.0, 1.0]:
		for k in range(3):
			var yy := 0.6 + float(k) * 1.9
			g.box(Vector3(AX + sx * nw + (0.10 if sx > 0.0 else -0.20), yy, Z1 - 0.19),
				Vector3(AX + sx * nw + (0.20 if sx > 0.0 else -0.10), yy + 1.6, Z1 - 0.15))
	g.box(Vector3(AX - 0.05, 0.0, Z1 - 0.22), Vector3(AX + 0.05, 6.7, Z1 - 0.15))


## 端墙上的尖拱石带：曲线在 X-Y 平面，沿 Z 挤出。
static func _band_x(b: Geom.Builder, arch: Array, cx: float, zface: float,
		width: float, depth: float, nrm: Vector3) -> void:
	var ys: float = arch[0].y
	for k in range(arch.size() - 1):
		var p0: Vector2 = arch[k]
		var p1: Vector2 = arch[k + 1]
		var r0 := _radial(p0, ys)
		var r1 := _radial(p1, ys)
		var o0 := p0 + r0 * width
		var o1 := p1 + r1 * width
		_q(b, Vector3(cx + p0.x, p0.y, zface), Vector3(cx + p1.x, p1.y, zface),
			Vector3(cx + o1.x, o1.y, zface), Vector3(cx + o0.x, o0.y, zface), nrm)
		var inner := Vector3(-r0.x, -r0.y, 0.0).normalized()
		_q(b, Vector3(cx + p0.x, p0.y, zface), Vector3(cx + p1.x, p1.y, zface),
			Vector3(cx + p1.x, p1.y, zface - depth), Vector3(cx + p0.x, p0.y, zface - depth), inner)


## 圆盘（玫瑰窗玻璃）
static func _disc(b: Geom.Builder, c: Vector3, r: float, segs: int, n: Vector3) -> void:
	for i in range(segs):
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var p0 := c + Vector3(cos(a0) * r, sin(a0) * r, 0.0)
		var p1 := c + Vector3(cos(a1) * r, sin(a1) * r, 0.0)
		_tri(b, c, p0, p1, n)


static func _ring(b: Geom.Builder, c: Vector3, r: float, segs: int, th: float) -> void:
	for i in range(segs):
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var p0 := c + Vector3(cos(a0) * r, sin(a0) * r, 0.0)
		var p1 := c + Vector3(cos(a1) * r, sin(a1) * r, 0.0)
		_beam(b, p0, p1, th, th)


# =====================================================================================
# 两侧拱廊 + 书架（核心）
# =====================================================================================

static func _arcade(lv, B: Dictionary, book_b: Array, side: int) -> void:
	var left := side == 0
	var xw := X0 if left else X1
	var dir := 1.0 if left else -1.0
	var nrm := Vector3(dir, 0, 0)

	_piers(lv, B, xw, dir, nrm, side)
	_lower_tier(lv, B, book_b, xw, dir, nrm)
	_gallery(lv, B, xw, dir, nrm)
	_upper_tier(lv, B, book_b, xw, dir, nrm)
	_cornice(B, xw, dir, nrm)


## 方柱：柱础 + 柱身 + 束带 + 柱头 + 正面雕板
static func _piers(lv, B: Dictionary, xw: float, dir: float, nrm: Vector3, side: int) -> void:
	var wd: Geom.Builder = B["wood_dark"]
	var w: Geom.Builder = B["wood"]
	var st: Geom.Builder = B["stone"]
	var g: Geom.Builder = B["gold"]
	var xf := PIER_FRONT if dir > 0.0 else (X1 + X0 - PIER_FRONT)
	var xb := SHELF_BACK
	for i in range(NBAY + 1):
		var zc := Z0 + float(i) * BAY
		var z0 := zc - PIER_Z * 0.5
		var z1 := zc + PIER_Z * 0.5
		# 柱础
		st.box(Vector3(minf(xf - dir * 0.10, xb), 0.0, z0 - 0.09),
			Vector3(maxf(xf - dir * 0.10, xb), 0.52, z1 + 0.09))
		# 柱身（略收分）
		wd.box(Vector3(minf(xf, xb), 0.52, z0), Vector3(maxf(xf, xb), SPRING1 - 0.30, z1))
		# 束带
		g.box(Vector3(minf(xf + dir * 0.02, xb), 3.10, z0 - 0.02),
			Vector3(maxf(xf + dir * 0.02, xb), 3.16, z1 + 0.02))
		# 柱头：两层线脚
		st.box(Vector3(minf(xf - dir * 0.06, xb), SPRING1 - 0.32, z0 - 0.07),
			Vector3(maxf(xf - dir * 0.06, xb), SPRING1 - 0.06, z1 + 0.07))
		st.box(Vector3(minf(xf - dir * 0.13, xb), SPRING1 - 0.06, z0 - 0.13),
			Vector3(maxf(xf - dir * 0.13, xb), SPRING1 + 0.06, z1 + 0.13))
		g.box(Vector3(minf(xf - dir * 0.15, xb), SPRING1 + 0.06, z0 - 0.15),
			Vector3(maxf(xf - dir * 0.15, xb), SPRING1 + 0.13, z1 + 0.15))
		# 柱面雕板（凹进的矩形 + 金线）
		var px := xf + dir * 0.015
		var pz0 := zc - 0.20
		var pz1 := zc + 0.20
		_q(B["wood_back"], Vector3(px, 1.05, pz0), Vector3(px, 1.05, pz1),
			Vector3(px, 4.35, pz1), Vector3(px, 4.35, pz0), nrm)
		g.box(Vector3(minf(px, px + dir * 0.012), 1.02, pz0 - 0.03),
			Vector3(maxf(px, px + dir * 0.012), 1.06, pz1 + 0.03))
		g.box(Vector3(minf(px, px + dir * 0.012), 4.34, pz0 - 0.03),
			Vector3(maxf(px, px + dir * 0.012), 4.38, pz1 + 0.03))


## 一层：尖拱券 + 拱肩木饰 + 龛内书架
static func _lower_tier(lv, B: Dictionary, book_b: Array, xw: float, dir: float, nrm: Vector3) -> void:
	var w: Geom.Builder = B["wood"]
	var wd: Geom.Builder = B["wood_dark"]
	var g: Geom.Builder = B["gold"]
	var st: Geom.Builder = B["stone"]
	var arch_plane := xw + dir * 0.10
	for i in range(NBAY):
		var zc := Z0 + (float(i) + 0.5) * BAY
		var arch := _arch_pts(A1, SPRING1, RISE1, 10)
		# 券面石带（两道线脚，形成"双券"）
		_band(g, arch, zc, arch_plane, 0.24, 0.13, nrm, dir)
		_band(wd, arch, zc, arch_plane - dir * 0.10, 0.34, 0.16, nrm, dir)
		# 拱肩：拱背到回廊楼板之间填木饰面
		for k in range(arch.size() - 1):
			var p0: Vector2 = arch[k]
			var p1: Vector2 = arch[k + 1]
			var n0 := _radial(p0, SPRING1)
			var n1 := _radial(p1, SPRING1)
			var q0 := p0 + n0 * 0.335
			var q1 := p1 + n1 * 0.335
			_q(wd, Vector3(arch_plane, q0.y, zc + q0.x), Vector3(arch_plane, q1.y, zc + q1.x),
				Vector3(arch_plane, GALLERY_Y, zc + q1.x), Vector3(arch_plane, GALLERY_Y, zc + q0.x), nrm)
		# 拱肩上的小凹板
		var yy := SPRING1 + 0.75
		while yy < GALLERY_Y - 0.35:
			var hw := _arch_half(A1, SPRING1, RISE1, yy)
			if hw > 0.30:
				for s in [-1.0, 1.0]:
					var zc2: float = zc + s * (hw + 0.28)
					if absf(s * (hw + 0.28)) < A1 + 0.4:
						_q(B["wood_back"], Vector3(arch_plane + dir * 0.012, yy, zc2 - 0.19),
							Vector3(arch_plane + dir * 0.012, yy, zc2 + 0.19),
							Vector3(arch_plane + dir * 0.012, yy + 0.46, zc2 + 0.19),
							Vector3(arch_plane + dir * 0.012, yy + 0.46, zc2 - 0.19), nrm)
			yy += 0.62
		# 券脚托座
		for s in [-1.0, 1.0]:
			var zz: float = zc + s * A1
			st.box(Vector3(minf(arch_plane - dir * 0.05, arch_plane + dir * 0.26), SPRING1 - 0.46, zz - 0.16),
				Vector3(maxf(arch_plane - dir * 0.05, arch_plane + dir * 0.26), SPRING1 + 0.04, zz + 0.16))
		# 龛内书架
		_case(lv, B, book_b, xw, dir, nrm, zc, A1, SPRING1, RISE1,
			[0.32, 1.16, 2.00, 2.84, 3.68, 4.52, 5.36, 6.20, 7.04])


## 二层回廊：楼板 + 托架 + 栏杆 + 檐口
static func _gallery(lv, B: Dictionary, xw: float, dir: float, nrm: Vector3) -> void:
	var wd: Geom.Builder = B["wood_dark"]
	var w: Geom.Builder = B["wood"]
	var g: Geom.Builder = B["gold"]
	var xin := xw + dir * 0.72     # 楼板外沿（向中殿挑出）
	var xb := SHELF_BACK - 0.15
	# 楼板
	w.box(Vector3(minf(xin, xb), GALLERY_Y - 0.30, Z0), Vector3(maxf(xin, xb), GALLERY_Y, Z1))
	# 楼板底面的梁
	var z := Z0 + 0.6
	while z < Z1:
		wd.box(Vector3(minf(xin + dir * 0.02, xb), GALLERY_Y - 0.52, z - 0.11),
			Vector3(maxf(xin + dir * 0.02, xb), GALLERY_Y - 0.30, z + 0.11))
		z += 2.0
	# 檐口线脚
	g.box(Vector3(minf(xin - dir * 0.05, xin), GALLERY_Y - 0.42, Z0), Vector3(maxf(xin - dir * 0.05, xin), GALLERY_Y - 0.34, Z1))
	wd.box(Vector3(minf(xin - dir * 0.12, xin), GALLERY_Y - 0.34, Z0), Vector3(maxf(xin - dir * 0.12, xin), GALLERY_Y - 0.30, Z1))
	# 栏杆：下枋 + 宝瓶 + 上枋
	var ry := GALLERY_Y
	var rx := xin - dir * 0.10
	wd.box(Vector3(minf(rx, rx + dir * 0.24), ry, Z0), Vector3(maxf(rx, rx + dir * 0.24), ry + 0.13, Z1))
	wd.box(Vector3(minf(rx, rx + dir * 0.28), ry + 0.92, Z0), Vector3(maxf(rx, rx + dir * 0.28), ry + 1.08, Z1))
	var bz := Z0 + 0.20
	while bz < Z1 - 0.08:
		var b0 := bz - 0.055
		var b1 := bz + 0.055
		wd.box(Vector3(minf(rx + dir * 0.03, rx + dir * 0.21), ry + 0.13, b0),
			Vector3(maxf(rx + dir * 0.03, rx + dir * 0.21), ry + 0.26, b1))
		wd.box(Vector3(minf(rx + dir * 0.09, rx + dir * 0.15), ry + 0.26, bz - 0.028),
			Vector3(maxf(rx + dir * 0.09, rx + dir * 0.15), ry + 0.80, bz + 0.028))
		wd.box(Vector3(minf(rx + dir * 0.03, rx + dir * 0.21), ry + 0.80, b0),
			Vector3(maxf(rx + dir * 0.03, rx + dir * 0.21), ry + 0.92, b1))
		bz += 0.40
	# 柱墩
	for i in range(NBAY + 1):
		var zc := Z0 + float(i) * BAY
		wd.box(Vector3(minf(rx - dir * 0.04, rx + dir * 0.30), ry, zc - 0.17),
			Vector3(maxf(rx - dir * 0.04, rx + dir * 0.30), ry + 1.16, zc + 0.17))
		g.box(Vector3(minf(rx - dir * 0.05, rx + dir * 0.32), ry + 1.16, zc - 0.18),
			Vector3(maxf(rx - dir * 0.05, rx + dir * 0.32), ry + 1.24, zc + 0.18))


## 二层：尖拱券 + 拱肩 + 龛内书架
static func _upper_tier(lv, B: Dictionary, book_b: Array, xw: float, dir: float, nrm: Vector3) -> void:
	var w: Geom.Builder = B["wood"]
	var wd: Geom.Builder = B["wood_dark"]
	var g: Geom.Builder = B["gold"]
	var arch_plane := xw + dir * 0.10
	for i in range(NBAY):
		var zc := Z0 + (float(i) + 0.5) * BAY
		var arch := _arch_pts(A1, SPRING2, RISE2, 10)
		_band(g, arch, zc, arch_plane, 0.22, 0.12, nrm, dir)
		_band(wd, arch, zc, arch_plane - dir * 0.10, 0.30, 0.15, nrm, dir)
		for k in range(arch.size() - 1):
			var p0: Vector2 = arch[k]
			var p1: Vector2 = arch[k + 1]
			var n0 := _radial(p0, SPRING2)
			var n1 := _radial(p1, SPRING2)
			var q0 := p0 + n0 * 0.295
			var q1 := p1 + n1 * 0.295
			_q(wd, Vector3(arch_plane, q0.y, zc + q0.x), Vector3(arch_plane, q1.y, zc + q1.x),
				Vector3(arch_plane, CORNICE_Y, zc + q1.x), Vector3(arch_plane, CORNICE_Y, zc + q0.x), nrm)
		for s in [-1.0, 1.0]:
			var zz: float = zc + s * A1
			wd.box(Vector3(minf(arch_plane - dir * 0.05, arch_plane + dir * 0.22), SPRING2 - 0.42, zz - 0.14),
				Vector3(maxf(arch_plane - dir * 0.05, arch_plane + dir * 0.22), SPRING2 + 0.04, zz + 0.14))
		_case(lv, B, book_b, xw, dir, nrm, zc, A1, SPRING2, RISE2,
			[9.14, 9.98, 10.82, 11.66, 12.50, 13.34, 14.18])


## 檐口：拱顶起拱线上的一道厚线脚，把两层的水平线收住
static func _cornice(B: Dictionary, xw: float, dir: float, nrm: Vector3) -> void:
	var wd: Geom.Builder = B["wood_dark"]
	var g: Geom.Builder = B["gold"]
	var st: Geom.Builder = B["stone"]
	st.box(Vector3(minf(xw - dir * 0.10, xw + dir * 0.26), CORNICE_Y - 0.52, Z0),
		Vector3(maxf(xw - dir * 0.10, xw + dir * 0.26), CORNICE_Y - 0.30, Z1))
	wd.box(Vector3(minf(xw - dir * 0.16, xw + dir * 0.34), CORNICE_Y - 0.30, Z0),
		Vector3(maxf(xw - dir * 0.16, xw + dir * 0.34), CORNICE_Y - 0.10, Z1))
	g.box(Vector3(minf(xw - dir * 0.14, xw + dir * 0.32), CORNICE_Y - 0.10, Z0),
		Vector3(maxf(xw - dir * 0.14, xw + dir * 0.32), CORNICE_Y - 0.04, Z1))
	# 檐下小齿饰
	var z := Z0 + 0.30
	while z < Z1 - 0.2:
		wd.box(Vector3(minf(xw + dir * 0.20, xw + dir * 0.36), CORNICE_Y - 0.52, z - 0.07),
			Vector3(maxf(xw + dir * 0.20, xw + dir * 0.36), CORNICE_Y - 0.36, z + 0.07))
		z += 0.34


## 拱背法线（指向拱外）
static func _radial(p: Vector2, ys: float) -> Vector2:
	var v := Vector2(p.x, p.y - ys)
	if v.length() < 0.0001:
		return Vector2(0, 1)
	return v.normalized()


## 拱券石带：沿曲线挤出的立面板 + 拱腹
static func _band(b: Geom.Builder, arch: Array, zc: float, xface: float,
		width: float, depth: float, nrm: Vector3, dir: float) -> void:
	var n := arch.size()
	for k in range(n - 1):
		var p0: Vector2 = arch[k]
		var p1: Vector2 = arch[k + 1]
		var r0 := _radial(p0, arch[0].y)
		var r1 := _radial(p1, arch[0].y)
		var o0 := p0 + r0 * width
		var o1 := p1 + r1 * width
		# 前立面
		_q(b, Vector3(xface, p0.y, zc + p0.x), Vector3(xface, p1.y, zc + p1.x),
			Vector3(xface, o1.y, zc + o1.x), Vector3(xface, o0.y, zc + o0.x), nrm)
		# 拱腹（朝拱心）
		var inner := Vector3(0.0, -r0.y, -r0.x).normalized()
		_q(b, Vector3(xface, p0.y, zc + p0.x), Vector3(xface, p1.y, zc + p1.x),
			Vector3(xface - nrm.x * depth, p1.y, zc + p1.x),
			Vector3(xface - nrm.x * depth, p0.y, zc + p0.x), inner)


# =====================================================================================
# 书架单元
# =====================================================================================

## 一个开间里的书架：背板 + 侧板 + 层板 + 线脚 + 书脊。
## 层板的宽度跟着尖拱收，最上面几层变成窄台，书一直堆到券顶。
static func _case(lv, B: Dictionary, book_b: Array, xw: float, dir: float, nrm: Vector3,
		zc: float, a: float, ys: float, rise: float, rows: Array) -> void:
	var wd: Geom.Builder = B["wood_dark"]
	var w: Geom.Builder = B["wood"]
	var bd: Geom.Builder = B["wood"]
	var bk: Geom.Builder = B["wood_back"]
	var g: Geom.Builder = B["gold"]

	var xf := xw
	var xb := SHELF_BACK
	var xmid := (xf + xb) * 0.5
	var y_top: float = float(rows[rows.size() - 1]) + 0.52

	# 背板
	bk.box(Vector3(minf(xb, xb + dir * 0.06), 0.0, zc - a), Vector3(maxf(xb, xb + dir * 0.06), y_top, zc + a))
	# 两侧立板
	for s in [-1.0, 1.0]:
		var zz: float = zc + s * a
		wd.box(Vector3(minf(xb, xf), 0.0, zz - 0.055), Vector3(maxf(xb, xf), y_top, zz + 0.055))
	# 中间分隔板（每个开间分两个单元）
	for s in [-1.0, 1.0]:
		var zz: float = zc + s * 0.012
		wd.box(Vector3(minf(xb, xf - dir * 0.06), 0.0, zz - 0.030), Vector3(maxf(xb, xf - dir * 0.06), y_top - 0.10, zz + 0.030))

	# 层板 + 书
	for r in rows:
		var y: float = r
		var hw := _arch_half(a, ys, rise, y) - 0.05
		if hw < 0.22:
			continue
		bd.box(Vector3(minf(xb + dir * 0.06, xf + dir * 0.03), y - 0.045, zc - hw),
			Vector3(maxf(xb + dir * 0.06, xf + dir * 0.03), y, zc + hw))
		# 层板前缘线脚
		wd.box(Vector3(minf(xf + dir * 0.02, xf + dir * 0.05), y - 0.075, zc - hw),
			Vector3(maxf(xf + dir * 0.02, xf + dir * 0.05), y, zc + hw))
		# 中缝两侧各一个 1.5 m 单元
		var xbf := xb + dir * 0.075
		var xff := xf - dir * 0.03
		if hw > 0.20:
			_books(lv, book_b, xbf, dir, xff, y, zc - hw + 0.04, zc - 0.052)
			_books(lv, book_b, xbf, dir, xff, y, zc + 0.052, zc + hw - 0.04)

	# 顶部压条
	var hwt := _arch_half(a, ys, rise, y_top)
	if hwt > 0.25:
		wd.box(Vector3(minf(xb, xf + dir * 0.04), y_top, zc - hwt), Vector3(maxf(xb, xf + dir * 0.04), y_top + 0.11, zc + hwt))
		g.box(Vector3(minf(xf, xf + dir * 0.02), y_top + 0.02, zc - hwt), Vector3(maxf(xf, xf + dir * 0.02), y_top + 0.07, zc + hwt))
	# 底部踢脚
	wd.box(Vector3(minf(xb, xf + dir * 0.02), 0.0, zc - a), Vector3(maxf(xb, xf + dir * 0.02), 0.14, zc + a))


## 一层书脊。xb=背板面，dir=朝向中殿的方向，xface=书脊前沿。
static func _books(lv, book_b: Array, xb: float, dir: float, xface: float, y: float,
		z0: float, z1: float) -> void:
	var span := z1 - z0
	if span < 0.20:
		return
	var z: float = z0 + float(lv.rng.randf_range(0.0, 0.045))
	var faces := (1 if dir > 0.0 else 2) | 4 | 16 | 32
	var guard := 0
	while z < z1 - 0.045 and guard < 140:
		guard += 1
		# 缺口：有人抽走了几本
		if lv.rng.randf() < 0.045:
			z += float(lv.rng.randf_range(0.06, 0.26))
			continue
		var w: float = lv.rng.randf_range(0.030, 0.068)
		if z + w > z1 - 0.02:
			break
		var bh: float = lv.rng.randf_range(0.185, 0.305)
		# 偶尔横躺一摞
		if lv.rng.randf() < 0.055:
			var n: int = lv.rng.randi_range(2, 4)
			for k in range(n):
				var yy := y + float(k) * 0.043
				var bb: Geom.Builder = book_b[lv.rng.randi_range(0, book_b.size() - 1)]
				var rot := Basis(Vector3.UP, float(lv.rng.randf_range(-0.05, 0.05)))
				_obox(bb, Vector3((xb + xface) * 0.5, yy + 0.021, z + w * 0.85),
					Vector3(absf(xface - xb) * 0.9, 0.040, w * 1.6), rot, 1 | 2 | 4 | 16 | 32)
			z += w * 1.7 + 0.02
			continue
		var inset: float = float(lv.rng.randf_range(0.0, 0.045))
		var back: float = float(lv.rng.randf_range(0.0, 0.030))
		var a0 := minf(xb + dir * back, xface - dir * inset)
		var a1 := maxf(xb + dir * back, xface - dir * inset)
		var bi: Geom.Builder = book_b[lv.rng.randi_range(0, book_b.size() - 1)]
		# 大部分立正，少数歪 5–15 度
		if lv.rng.randf() < 0.10:
			var lean: float = float(lv.rng.randf_range(0.09, 0.26)) * (1.0 if lv.rng.randf() < 0.5 else -1.0)
			var rot2 := Basis(Vector3.RIGHT, lean)
			var hgt := bh * cos(lean)
			_obox(bi, Vector3((a0 + a1) * 0.5, y + hgt * 0.5, z + w * 0.5),
				Vector3(a1 - a0, bh, w), rot2, 1 | 2 | 4 | 16 | 32)
		else:
			bi.box(Vector3(a0, y, z), Vector3(a1, y + bh, z + w), faces)
		z += w + float(lv.rng.randf_range(0.002, 0.010))


# =====================================================================================
# 拱顶 + 肋 + 彩绘 + 彩玻
# =====================================================================================

static func _vault_h(u: float) -> float:
	var a := HALF
	var h := VAULT_APEX - VAULT_SPRING
	var c := (h * h - a * a) / (2.0 * a)
	var R := a + c
	var q := absf(u) * a + c
	return sqrt(maxf(R * R - q * q, 0.0))


static func _vault_pt(u: float) -> Vector3:
	return Vector3(AX + u * HALF, VAULT_SPRING + _vault_h(u), 0.0)


static func _vault_nrm(u: float) -> Vector3:
	var e := 0.004
	var a := _vault_pt(maxf(u - e, -1.0))
	var b := _vault_pt(minf(u + e, 1.0))
	var t := (b - a)
	if t.length() < 0.00001:
		return Vector3(0, -1, 0)
	t = t.normalized()
	return Vector3(t.y, -t.x, 0.0).normalized()


static func _vault(lv, B: Dictionary) -> void:
	var fr: Geom.Builder = B["fresco"]
	var wd: Geom.Builder = B["wood_dark"]
	var g: Geom.Builder = B["gold"]
	var gl: Geom.Builder = B["glass_cold"]

	var NU := 30
	var zs: Array = []
	var z := Z0 - 0.4
	while z <= Z1 + 0.4:
		zs.append(z)
		z += 2.0

	# 拱顶壳体
	for i in range(zs.size() - 1):
		var za: float = zs[i]
		var zb: float = zs[i + 1]
		for j in range(NU):
			var u0 := -1.0 + 2.0 * float(j) / float(NU)
			var u1 := -1.0 + 2.0 * float(j + 1) / float(NU)
			var p0 := _vault_pt(u0)
			var p1 := _vault_pt(u1)
			var n0 := _vault_nrm(u0)
			var n1 := _vault_nrm(u1)
			var A := Vector3(p0.x, p0.y, za)
			var Bv := Vector3(p1.x, p1.y, za)
			var C := Vector3(p1.x, p1.y, zb)
			var D := Vector3(p0.x, p0.y, zb)
			var nn := (n0 + n1).normalized()
			if (Bv - A).cross(C - A).dot(nn) > 0.0:
				fr.tri_n(A, D, Bv, n0, n0, n1)
				fr.tri_n(Bv, D, C, n1, n0, n1)
			else:
				fr.tri_n(A, Bv, D, n0, n1, n0)
				fr.tri_n(Bv, C, D, n1, n1, n0)

	# 横向肋：每 8 m 一道，落在方柱上
	var rib_z: Array = []
	var i := 0
	while i <= NBAY:
		var zc := Z0 + float(i) * BAY
		if zc <= Z1 + 0.1:
			_rib(wd, g, zc)
			rib_z.append(zc)
		i += 2

	# 脊肋：拱顶正中一条通长木肋
	var zz := Z0
	while zz < Z1:
		var apex := Vector3(AX, VAULT_SPRING + _vault_h(0.0), zz)
		var n := _vault_nrm(0.0)
		_beam(wd, apex + n * 0.16, Vector3(AX, apex.y, minf(zz + 2.0, Z1)) + n * 0.16, 0.30, 0.26)
		zz += 2.0

	# 彩绘嵌框画 + 彩玻天窗交替
	var k := 0
	while k < rib_z.size() - 1:
		var za: float = rib_z[k]
		var zb: float = rib_z[k + 1]
		if k % 2 == 0:
			_paint_panel(fr, wd, g, za + 0.95, zb - 0.95)
		else:
			_skylight(gl, wd, za + 1.15, zb - 1.15)
		k += 1

	# 起拱线檐口已由 _cornice 处理；这里补一条贴着拱顶的暗线
	for side in [0, 1]:
		var xw := X0 if side == 0 else X1
		var dir := 1.0 if side == 0 else -1.0
		g.box(Vector3(minf(xw, xw + dir * 0.30), CORNICE_Y + 0.02, Z0),
			Vector3(maxf(xw, xw + dir * 0.30), CORNICE_Y + 0.09, Z1))


static func _rib(wd: Geom.Builder, g: Geom.Builder, zc: float) -> void:
	var NU := 24
	var hz := 0.30
	var pts: Array = []
	var nrms: Array = []
	for j in range(NU + 1):
		var u := -1.0 + 2.0 * float(j) / float(NU)
		pts.append(_vault_pt(u))
		nrms.append(_vault_nrm(u))
	for j in range(NU):
		var pa: Vector3 = pts[j]
		var pb: Vector3 = pts[j + 1]
		var na: Vector3 = nrms[j]
		var nb: Vector3 = nrms[j + 1]
		var A := Vector3(pa.x, pa.y, zc - hz) + na * 0.34
		var Bv := Vector3(pb.x, pb.y, zc - hz) + nb * 0.34
		var C := Vector3(pb.x, pb.y, zc + hz) + nb * 0.34
		var D := Vector3(pa.x, pa.y, zc + hz) + na * 0.34
		_q(wd, A, Bv, C, D, (na + nb).normalized())
		# 两侧
		_q(wd, Vector3(pa.x, pa.y, zc - hz), A, Bv, Vector3(pb.x, pb.y, zc - hz), Vector3(0, 0, -1))
		_q(wd, Vector3(pa.x, pa.y, zc + hz), A, Bv, Vector3(pb.x, pb.y, zc + hz), Vector3(0, 0, 1))
		# 金线
		var ga := A + na * 0.035
		var gb := Bv + nb * 0.035
		_beam(g, Vector3(ga.x, ga.y, zc - hz + 0.05), Vector3(gb.x, gb.y, zc - hz + 0.05), 0.07, 0.05)
		_beam(g, Vector3(ga.x, ga.y, zc + hz - 0.05), Vector3(gb.x, gb.y, zc + hz - 0.05), 0.07, 0.05)


## 拱顶彩绘嵌框画：一片沿弧面的暖色面片 + 金框
static func _paint_panel(fr: Geom.Builder, wd: Geom.Builder, g: Geom.Builder, za: float, zb: float) -> void:
	var u0 := -0.60
	var u1 := 0.60
	var NU := 8
	var off := 0.055
	for j in range(NU):
		var ua := lerpf(u0, u1, float(j) / float(NU))
		var ub := lerpf(u0, u1, float(j + 1) / float(NU))
		var pa := _vault_pt(ua)
		var pb := _vault_pt(ub)
		var na := _vault_nrm(ua)
		var nb := _vault_nrm(ub)
		var A := Vector3(pa.x, pa.y, za) + na * off
		var Bv := Vector3(pb.x, pb.y, za) + nb * off
		var C := Vector3(pb.x, pb.y, zb) + nb * off
		var D := Vector3(pa.x, pa.y, zb) + na * off
		_q(fr, A, Bv, C, D, (na + nb).normalized())
	# 金框：两条纵向 + 两条横向
	for uu in [u0, u1]:
		var p := _vault_pt(uu)
		var n := _vault_nrm(uu)
		_beam(g, Vector3(p.x, p.y, za) + n * 0.075, Vector3(p.x, p.y, zb) + n * 0.075, 0.13, 0.10)
	for zzv in [za, zb]:
		var pa := _vault_pt(u0)
		var pb := _vault_pt(u1)
		var na := _vault_nrm(u0)
		var nb := _vault_nrm(u1)
		_beam(g, Vector3(pa.x, pa.y, zzv) + na * 0.075, Vector3(pb.x, pb.y, zzv) + nb * 0.075, 0.13, 0.10)


## 拱顶彩玻天窗：跨过拱顶的一段玻璃 + 铅条
static func _skylight(gl: Geom.Builder, wd: Geom.Builder, za: float, zb: float) -> void:
	var u0 := -0.34
	var u1 := 0.34
	var NU := 6
	var off := 0.05
	for j in range(NU):
		var ua := lerpf(u0, u1, float(j) / float(NU))
		var ub := lerpf(u0, u1, float(j + 1) / float(NU))
		var pa := _vault_pt(ua)
		var pb := _vault_pt(ub)
		var na := _vault_nrm(ua)
		var nb := _vault_nrm(ub)
		var A := Vector3(pa.x, pa.y, za) + na * off
		var Bv := Vector3(pb.x, pb.y, za) + nb * off
		var C := Vector3(pb.x, pb.y, zb) + nb * off
		var D := Vector3(pa.x, pa.y, zb) + na * off
		_q(gl, A, Bv, C, D, (na + nb).normalized())
	# 铅条
	for k in range(5):
		var uu := lerpf(u0, u1, float(k) / 4.0)
		var p := _vault_pt(uu)
		var n := _vault_nrm(uu)
		_beam(wd, Vector3(p.x, p.y, za) + n * 0.07, Vector3(p.x, p.y, zb) + n * 0.07, 0.08, 0.08)
	for k in range(4):
		var zz := lerpf(za, zb, float(k) / 3.0)
		var pa := _vault_pt(u0)
		var pb := _vault_pt(u1)
		var na := _vault_nrm(u0)
		var nb := _vault_nrm(u1)
		_beam(wd, Vector3(pa.x, pa.y, zz) + na * 0.07, Vector3(pb.x, pb.y, zz) + nb * 0.07, 0.08, 0.08)


# =====================================================================================
# 枝形烛台
# =====================================================================================

const CHAND_Z := [86.0, 72.0, 58.0, 44.0, 30.0, 16.0]

static func _chandeliers(lv, B: Dictionary) -> void:
	for zc in CHAND_Z:
		_chandelier(lv, B, Vector3(AX, 12.1, zc))
	# 彩玻天窗下的冷光补光
	for zc in [82.0, 54.0, 26.0]:
		_light(lv, Vector3(AX, 17.5, zc), Color(0.52, 0.66, 1.0), 3.2, 34.0)


static func _chandelier(lv, B: Dictionary, c: Vector3) -> void:
	var br: Geom.Builder = B["brass"]
	var ir: Geom.Builder = B["iron"]
	var wax: Geom.Builder = B["wax"]
	var fl: Geom.Builder = B["flame"]
	var glow: Geom.Builder = B["glow"]

	var top_y := VAULT_SPRING + _vault_h(0.0) - 0.55
	# 吊链：一串小铁环，从上往下逐渐收细
	var y := top_y
	var seg := 9
	for i in range(seg):
		var y2 := lerpf(top_y, c.y + 2.35, float(i + 1) / float(seg))
		ir.box(Vector3(c.x - 0.045, y - 0.10, c.z - 0.045), Vector3(c.x + 0.045, y2, c.z + 0.045))
		if i % 2 == 0:
			ir.box(Vector3(c.x - 0.075, y2 - 0.06, c.z - 0.075), Vector3(c.x + 0.075, y2, c.z + 0.075))
		y = y2
	# 顶部小穹 + 中轴
	_beam(br, Vector3(c.x, c.y - 1.55, c.z), Vector3(c.x, c.y + 2.45, c.z), 0.17, 0.17)
	for i in range(8):
		var a := TAU * float(i) / 8.0
		_beam(br, Vector3(c.x, c.y + 1.95, c.z),
			Vector3(c.x + cos(a) * 0.34, c.y + 2.42, c.z + sin(a) * 0.34), 0.055, 0.055)
	# 底部垂饰
	_beam(br, Vector3(c.x, c.y - 1.55, c.z), Vector3(c.x, c.y - 2.35, c.z), 0.13, 0.13)
	glow.box(Vector3(c.x - 0.13, c.y - 2.55, c.z - 0.13), Vector3(c.x + 0.13, c.y - 2.32, c.z + 0.13))

	# 三层环形烛台
	_ring_lamps(br, wax, fl, Vector3(c.x, c.y + 0.92, c.z), 1.20, 22, 0.105)
	_ring_lamps(br, wax, fl, Vector3(c.x, c.y + 0.22, c.z), 0.82, 18, 0.090)
	_ring_lamps(br, wax, fl, Vector3(c.x, c.y - 0.46, c.z), 0.47, 12, 0.075)

	# 主光源：一盏广域暖黄，覆盖两侧书架与地毯
	_light(lv, Vector3(c.x, c.y + 0.55, c.z), Color(1.0, 0.78, 0.45), 9.5, 46.0)
	# 近处再补一盏短程的，让地毯上有光池
	_light(lv, Vector3(c.x, c.y - 2.4, c.z), Color(1.0, 0.72, 0.38), 4.0, 20.0)


static func _ring_lamps(br: Geom.Builder, wax: Geom.Builder, fl: Geom.Builder,
		c: Vector3, r: float, segs: int, th: float) -> void:
	for i in range(segs):
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		_beam(br, c + Vector3(cos(a0) * r, 0.0, sin(a0) * r),
			c + Vector3(cos(a1) * r, 0.0, sin(a1) * r), th, th * 0.85)
	for i in range(segs):
		var a := TAU * (float(i) + 0.5) / float(segs)
		var p := c + Vector3(cos(a) * r, 0.0, sin(a) * r)
		_beam(br, c + Vector3(0, -0.05, 0), p + Vector3(0, -0.02, 0), th * 0.5, th * 0.5)
		var h := 0.30 + 0.09 * float(i % 3)
		br.box(Vector3(p.x - 0.055, p.y - 0.03, p.z - 0.055), Vector3(p.x + 0.055, p.y + 0.055, p.z + 0.055))
		wax.box(Vector3(p.x - 0.034, p.y + 0.055, p.z - 0.034), Vector3(p.x + 0.034, p.y + h, p.z + 0.034))
		fl.box(Vector3(p.x - 0.026, p.y + h, p.z - 0.026), Vector3(p.x + 0.026, p.y + h + 0.11, p.z + 0.026))


# =====================================================================================
# 阅览桌 / 悬浮书架 / 散落物
# =====================================================================================

static func _study_nooks(lv, B: Dictionary, book_b: Array) -> void:
	# 阅览桌贴着书架摆，中轴留空，保证纵深视线干净
	var spots := [
		[Vector3(48.3, 0.0, 78.0), 0.0],
		[Vector3(57.7, 0.0, 64.0), PI],
		[Vector3(48.3, 0.0, 50.0), 0.0],
		[Vector3(57.7, 0.0, 36.0), PI],
	]
	for s in spots:
		_table(lv, B, book_b, s[0], float(s[1]))
	# 靠近中段的档案柜（level_place 放的那两只），配一组桌椅让它像"编目台"
	_table(lv, B, book_b, Vector3(50.0, 0.0, 54.6), PI * 0.5)
	_table(lv, B, book_b, Vector3(56.0, 0.0, 54.6), -PI * 0.5)
	_light(lv, Vector3(53.0, 2.6, 54.6), Color(1.0, 0.70, 0.38), 2.4, 12.0)


static func _table(lv, B: Dictionary, book_b: Array, p: Vector3, yaw: float) -> void:
	var wd: Geom.Builder = B["wood"]
	var br: Geom.Builder = B["brass"]
	var wax: Geom.Builder = B["wax"]
	var fl: Geom.Builder = B["flame"]
	var pp: Geom.Builder = B["paper"]
	var g: Geom.Builder = B["gold"]

	var w := 2.3
	var d := 1.05
	var h := 0.77
	# 桌面 + 束腰
	wd.box(p + Vector3(-w * 0.5, h, -d * 0.5), p + Vector3(w * 0.5, h + 0.075, d * 0.5))
	wd.box(p + Vector3(-w * 0.5 + 0.08, h - 0.14, -d * 0.5 + 0.08), p + Vector3(w * 0.5 - 0.08, h, d * 0.5 - 0.08))
	g.box(p + Vector3(-w * 0.5 + 0.08, h - 0.17, -d * 0.5 + 0.08), p + Vector3(w * 0.5 - 0.08, h - 0.14, d * 0.5 - 0.08))
	# 桌腿（车木，三段）
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var lx: float = p.x + sx * (w * 0.5 - 0.16)
			var lz: float = p.z + sz * (d * 0.5 - 0.14)
			wd.box(Vector3(lx - 0.075, 0.0, lz - 0.075), Vector3(lx + 0.075, 0.16, lz + 0.075))
			wd.box(Vector3(lx - 0.055, 0.16, lz - 0.055), Vector3(lx + 0.055, h - 0.20, lz + 0.055))
			wd.box(Vector3(lx - 0.078, h - 0.24, lz - 0.078), Vector3(lx + 0.078, h - 0.14, lz + 0.078))
	# 桌上的书堆、散开的纸、烛台
	var rot := Basis(Vector3.UP, yaw)
	for i in range(4):
		var off := Vector3(-0.62 + float(i) * 0.34, h + 0.075 + float(i) * 0.028, -0.16)
		var bb: Geom.Builder = book_b[lv.rng.randi_range(0, book_b.size() - 1)]
		_obox(bb, p + rot * off, Vector3(0.34, 0.042, 0.24), Basis(Vector3.UP, yaw + float(i) * 0.16), 63)
	for i in range(5):
		var off2 := Vector3(0.34 + float(i) * 0.06, h + 0.078, 0.10 + float(i % 2) * 0.16)
		_obox(pp, p + rot * off2, Vector3(0.30, 0.004, 0.21), Basis(Vector3.UP, yaw + float(i) * 0.5), 63)
	# 烛台
	var cp := p + rot * Vector3(0.0, 0.0, 0.30)
	br.box(cp + Vector3(-0.035, h + 0.075, -0.035), cp + Vector3(0.035, h + 0.36, 0.035))
	br.box(cp + Vector3(-0.09, h + 0.075, -0.09), cp + Vector3(0.09, h + 0.10, 0.09))
	wax.box(cp + Vector3(-0.030, h + 0.36, -0.030), cp + Vector3(0.030, h + 0.56, 0.030))
	fl.box(cp + Vector3(-0.024, h + 0.56, -0.024), cp + Vector3(0.024, h + 0.66, 0.024))

	# 椅子
	for sz in [-1.0, 1.0]:
		if ModelsDB.has("prop_dining_chair"):
			var cz: float = p.z + sz * 1.02
			lv._spawn_model("prop_dining_chair", Vector3(p.x, 0.0, cz), false, yaw + (0.0 if sz > 0.0 else PI))
	# 桌下散落的书
	for i in range(6):
		var off3 := Vector3(float(lv.rng.randf_range(-1.2, 1.2)), 0.02, float(lv.rng.randf_range(-0.9, 0.9)))
		var bb2: Geom.Builder = book_b[lv.rng.randi_range(0, book_b.size() - 1)]
		_obox(bb2, p + off3, Vector3(0.30, 0.05, 0.22), Basis(Vector3.UP, float(lv.rng.randf_range(0.0, TAU))), 63)


static func _floating_stacks(lv, B: Dictionary, book_b: Array) -> void:
	var spots := [
		[Vector3(48.05, 4.70, 74.0), 0.0],
		[Vector3(58.15, 6.30, 58.0), 0.0],
		[Vector3(47.85, 5.20, 40.0), 0.0],
		[Vector3(58.35, 7.10, 24.0), 0.0],
	]
	for s in spots:
		_float_unit(lv, B, book_b, s[0])


## 悬空书架：不受重力，底下没有支撑，靠木梯才够得着。
static func _float_unit(lv, B: Dictionary, book_b: Array, p: Vector3) -> void:
	var wd: Geom.Builder = B["wood_dark"]
	var w: Geom.Builder = B["wood"]
	var bk: Geom.Builder = B["wood_back"]
	var br: Geom.Builder = B["brass"]
	var g: Geom.Builder = B["gold"]
	var wdt := 2.05
	var d := 0.44
	var h := 2.85
	var x0 := p.x - wdt * 0.5
	var x1 := p.x + wdt * 0.5
	var z0 := p.z - d * 0.5
	var z1 := p.z + d * 0.5
	# 侧板 / 顶 / 底 / 背
	wd.box(Vector3(x0, p.y, z0), Vector3(x0 + 0.085, p.y + h, z1))
	wd.box(Vector3(x1 - 0.085, p.y, z0), Vector3(x1, p.y + h, z1))
	wd.box(Vector3(x0, p.y + h - 0.11, z0), Vector3(x1, p.y + h, z1))
	wd.box(Vector3(x0, p.y, z0), Vector3(x1, p.y + 0.10, z1))
	bk.box(Vector3(x0 + 0.085, p.y + 0.10, z1 - 0.07), Vector3(x1 - 0.085, p.y + h - 0.11, z1))
	# 顶部线脚 + 底部金线
	wd.box(Vector3(x0 - 0.06, p.y + h, z0 - 0.05), Vector3(x1 + 0.06, p.y + h + 0.13, z1 + 0.05))
	g.box(Vector3(x0 - 0.04, p.y + h + 0.02, z0 + 0.02), Vector3(x1 + 0.04, p.y + h + 0.07, z1 - 0.02))
	# 层板 + 书（朝 -Z）
	for k in range(5):
		var y := p.y + 0.36 + float(k) * 0.50
		w.box(Vector3(x0 + 0.085, y - 0.035, z0 + 0.03), Vector3(x1 - 0.085, y, z1 - 0.07))
		var xx := x0 + 0.13
		var guard := 0
		while xx < x1 - 0.16 and guard < 60:
			guard += 1
			var bw: float = lv.rng.randf_range(0.032, 0.066)
			var bh: float = lv.rng.randf_range(0.19, 0.30)
			if xx + bw > x1 - 0.12:
				break
			var bb: Geom.Builder = book_b[lv.rng.randi_range(0, book_b.size() - 1)]
			bb.box(Vector3(xx, y, z0 + 0.12), Vector3(xx + bw, y + bh, z1 - 0.12), 4 | 32 | 1 | 2)
			xx += bw + float(lv.rng.randf_range(0.002, 0.010))
	# 四角铜包
	for sx in [0.0, 1.0]:
		for sz in [0.0, 1.0]:
			var cx: float = x0 + 0.042 + float(sx) * (wdt - 0.085)
			var cz: float = z0 + 0.042 + float(sz) * (d - 0.085)
			br.box(Vector3(cx - 0.075, p.y - 0.03, cz - 0.075), Vector3(cx + 0.075, p.y + 0.16, cz + 0.075))
			br.box(Vector3(cx - 0.075, p.y + h - 0.16, cz - 0.075), Vector3(cx + 0.075, p.y + h + 0.03, cz + 0.075))

	# 靠在旁边的木梯（跟着书架一起飘）
	if ModelsDB.has("ladder"):
		var nd: Node3D = lv._spawn_model("ladder", Vector3(p.x + wdt * 0.5 + 0.52, p.y - 0.55, p.z + 0.12), false, PI * 0.5)
		if nd != null:
			nd.rotation.z = -0.16


static func _clutter(lv, B: Dictionary, book_b: Array) -> void:
	var pp: Geom.Builder = B["paper"]
	# 地上散落的书与卷轴，集中贴墙两侧
	for i in range(150):
		var left: bool = lv.rng.randf() < 0.5
		var x: float = lv.rng.randf_range(46.4, 48.4) if left else lv.rng.randf_range(57.6, 59.6)
		var z: float = lv.rng.randf_range(Z0 + 1.2, Z1 - 1.2)
		var bb: Geom.Builder = book_b[lv.rng.randi_range(0, book_b.size() - 1)]
		var yaw: float = lv.rng.randf_range(0.0, TAU)
		var n: int = lv.rng.randi_range(1, 4)
		for k in range(n):
			_obox(bb, Vector3(x, 0.025 + float(k) * 0.046, z), Vector3(0.32, 0.044, 0.24),
				Basis(Vector3.UP, yaw + float(k) * 0.14), 63)
	# 卷轴
	for i in range(34):
		var x: float = lv.rng.randf_range(46.6, 48.2) if lv.rng.randf() < 0.5 else lv.rng.randf_range(57.8, 59.4)
		var z: float = lv.rng.randf_range(Z0 + 2.0, Z1 - 2.0)
		var yaw: float = lv.rng.randf_range(0.0, TAU)
		_obox(pp, Vector3(x, 0.055, z), Vector3(0.44, 0.095, 0.095), Basis(Vector3.UP, yaw), 63)
	# 书架顶上摞的书
	for i in range(46):
		var left2: bool = lv.rng.randf() < 0.5
		var x2: float = 45.7 if left2 else 60.3
		var z2: float = lv.rng.randf_range(Z0 + 1.0, Z1 - 1.0)
		var bb2: Geom.Builder = book_b[lv.rng.randi_range(0, book_b.size() - 1)]
		var hh: float = lv.rng.randf_range(0.0, 0.05)
		_obox(bb2, Vector3(x2, GALLERY_Y + hh + 0.10, z2), Vector3(0.34, 0.20, 0.26),
			Basis(Vector3.UP, float(lv.rng.randf_range(0.0, TAU))), 63)

	# 靠在书架边的木梯
	if ModelsDB.has("ladder"):
		var zs := [88.0, 76.0, 66.0, 52.0, 38.0, 28.0, 20.0]
		for i in range(zs.size()):
			var side := i % 2
			var x: float = 46.55 if side == 0 else 59.45
			var z: float = float(zs[i]) + float(lv.rng.randf_range(-1.2, 1.2))
			var nd: Node3D = lv._spawn_model("ladder", Vector3(x, 0.0, z), false, PI * 0.5 if side == 0 else -PI * 0.5)
			if nd != null:
				nd.rotation.z = 0.20 if side == 0 else -0.20


# =====================================================================================
# 碰撞 / 灯光 / 环境 / 行走点
# =====================================================================================

## 只有地面与两侧墙参与碰撞。书脊、线脚这些细节不建碰撞体。
static func _collision(lv, B: Dictionary) -> void:
	var b: Geom.Builder = B["collide"]
	b.box(Vector3(X0 - 1.6, -0.9, Z0 - 1.6), Vector3(X1 + 1.6, -0.01, Z1 + 1.6))
	b.box(Vector3(X0 - 0.30, 0.0, Z0 - 0.5), Vector3(X0 + 0.03, 12.0, Z1 + 0.5))
	b.box(Vector3(X1 - 0.03, 0.0, Z0 - 0.5), Vector3(X1 + 0.30, 12.0, Z1 + 0.5))
	b.box(Vector3(X0 - 1.0, 0.0, Z0 - 0.5), Vector3(X1 + 1.0, 12.0, Z0 + 0.03))
	b.box(Vector3(X0 - 1.0, 0.0, Z1 - 0.03), Vector3(X1 + 1.0, 12.0, Z1 + 0.5))
	var mi := b.build(b.mat)
	lv.add_child(mi)
	mi.add_child(Geom.add_collision(mi))
	mi.visible = false
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


static func _light(lv, pos: Vector3, col: Color, energy: float, rng_m: float) -> void:
	var l: OmniLight3D = lv._make_light(pos, false)
	l.light_color = col
	l.light_energy = energy
	l.omni_range = rng_m
	l.omni_attenuation = 1.25
	l.shadow_enabled = false


static func _env(lv) -> void:
	if lv.env == null:
		return
	var e: Environment = lv.env
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.42, 0.33, 0.23)
	e.ambient_light_energy = 0.26
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.008, 0.007, 0.006)
	# 体积雾只留一丝，给远处的书架一点空气感；密度大了整片天花会被雾照成灰白。
	e.volumetric_fog_enabled = true
	e.volumetric_fog_density = 0.0022
	e.volumetric_fog_albedo = Color(0.52, 0.42, 0.30)
	e.volumetric_fog_emission = Color(0.010, 0.007, 0.004)
	e.volumetric_fog_length = 48.0
	e.volumetric_fog_anisotropy = 0.30
	e.volumetric_fog_ambient_inject = 0.0
	e.volumetric_fog_sky_affect = 0.0
	e.fog_enabled = true
	e.fog_light_color = Color(0.055, 0.045, 0.036)
	e.fog_density = 0.0016
	e.glow_enabled = true
	e.glow_intensity = 0.55
	e.glow_bloom = 0.03
	e.glow_hdr_threshold = 1.05
	e.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	e.tonemap_exposure = 1.05
	e.ssao_enabled = true
	e.ssao_intensity = 1.7
	e.ssao_radius = 1.0
	e.ssil_enabled = true
	e.ssil_intensity = 0.6
	e.ssr_enabled = false
	e.adjustment_enabled = true
	e.adjustment_contrast = 1.05
	e.adjustment_saturation = 1.02


static func _walk(lv) -> void:
	var x := X0 + 1.2
	while x < X1 - 0.8:
		var z := Z0 + 1.4
		while z < Z1 - 1.2:
			lv.walk_pts.append(Vector3(x, 0.06, z))
			z += 2.0
		x += 2.0
