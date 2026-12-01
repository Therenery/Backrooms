extends RefCounted
## Level 52「DESTINATION REACHED」—— Plane #52 石灰岩溶洞。
## 外观以 Wikidot 原页为准（backrooms-wiki.wikidot.com/level-52）：
##   · 入口是一条低矮难行的浅通道，走进去之后洞厅豁然开朗；
##   · 洞内没有自然光，只能用人工光源；洞顶大量钟乳石，洞壁土褐色石灰岩；
##   · 墙上赭红色壁画：三个火柴人围着篝火（其中两个被划掉）、史前动物、
##     手印、一个被不规则小圈围住的火柴人，以及爪痕；
##   · 一处熄灭的篝火与粗糙石器；水从洞顶和钟乳石尖端渗出。
##
## 空间结构（世界坐标，洞厅中心 (100,19)，入口通道沿 +X 伸出去）：
##   136.4 塌死的通道尽头 → 3.8 m 宽的入口小龛（出生点）
##   → 10 m 低矮窄道（净高 1.35~1.5 m、净宽 1.0~1.2 m，带 S 弯）
##   → 121 洞口 → 约 39 × 36 m 主洞厅（洞顶 2.0~8.9 m 起伏）
##   洞厅另一端是壁画主墙与篝火。
##
## 几何做法：
##   · 洞壁不是一圈直墙，而是 72 段独立岩面；每段在 4 条水平层理上各自进退、
##     倾斜，层与层之间留出真实的岩檐（水平小台），颜色按层深浅交替。
##   · 洞顶是极坐标高度场，中心 8 m 向四周跌到 2 m 多，叠几块不同高度的
##     顶板与大量悬岩；钟乳石 300 根，每根 4~6 段逐段收细、逐段偏折。
##   · 壁画全部是贴在岩壁前 3 cm 的细长薄盒（不用贴图），一笔一根。
##   · 地面铺 400 多块扁平碎石与 600 颗砾石，另有水洼与滴水。

const ModelsDB := preload("res://scripts/world/models.gd")
const PropBatchLib := preload("res://scripts/world/prop_batch.gd")
const DropSnd := preload("res://assets/audio/world/drop.ogg")

# ---------------------------------------------------------------- 空间尺寸
const CX := 100.0
const CZ := 19.0
const NSEG := 72
const NB := 4
const RING_N := 9
const HC := 8.2                 # 洞厅中心顶高

const PASS_X0 := 119.6          # 洞口（探进洞厅 1.1 m，盖住墙缝）
const PASS_X1 := 136.4          # 通道尽头（塌方）
const PASS_Z := 19.0
const POCKET_X := 132.6         # 入口小龛起点
const PASS_HW := 0.56           # 窄道半宽
const POCKET_HW := 1.62         # 小龛半宽
const PASS_H := 1.42            # 窄道净高
const POCKET_H := 1.98          # 小龛净高（保证第一人称相机不穿顶）

const FIRE := Vector3(86.6, 0.0, 19.0)

## 洞壁平面轮廓：角度 → 半径。两端同值，保证接缝闭合。
const R_KEYS := [
	[0.000, 20.70], [0.450, 18.95], [0.950, 20.10], [1.350, 18.85],
	[1.900, 19.30], [2.400, 17.60], [2.950, 18.35], [3.1416, 18.20],
	[3.550, 19.55], [4.100, 17.45], [4.650, 17.60], [5.300, 18.40],
	[5.750, 19.20], [6.2832, 20.70],
]

## 洞顶边缘高度：角度 → 米。最低 2.5（入口一侧），最高 8.35（东南侧）。
const TOP_KEYS := [
	[0.000, 2.55], [0.450, 4.20], [0.950, 7.20], [1.350, 5.10],
	[1.900, 6.60], [2.400, 4.40], [2.950, 5.60], [3.1416, 5.45],
	[3.550, 8.35], [4.100, 3.40], [4.650, 6.20], [5.300, 2.65],
	[5.750, 4.10], [6.2832, 2.55],
]

## 壁画岩面。a 是洞厅中心看过去的角度，w 是沿壁弧长（米）。
const PANELS := [
	{"a": 3.1416, "w": 7.2, "y0": 0.95, "y1": 4.05, "kind": "camp"},
	{"a": 3.6000, "w": 4.2, "y0": 1.00, "y1": 3.30, "kind": "hands"},
	{"a": 2.3500, "w": 5.4, "y0": 1.00, "y1": 3.55, "kind": "beasts"},
	{"a": 1.3500, "w": 5.0, "y0": 1.00, "y1": 3.45, "kind": "circle"},
	{"a": 0.6200, "w": 4.6, "y0": 0.95, "y1": 3.20, "kind": "hands"},
	{"a": -0.6200, "w": 4.6, "y0": 0.95, "y1": 3.20, "kind": "hands"},
	{"a": -1.3000, "w": 5.0, "y0": 1.00, "y1": 3.40, "kind": "beasts"},
	{"a": -2.3500, "w": 5.4, "y0": 1.00, "y1": 3.55, "kind": "hands"},
]

## 水洼：[x, z, 半径, 深度]
const PUDDLES := [
	[94.0, 13.5, 1.90, 0.14],
	[106.5, 26.0, 2.10, 0.16],
	[92.5, 27.5, 1.55, 0.12],
	[110.5, 9.5, 1.80, 0.14],
	[99.5, 32.5, 1.70, 0.13],
	[104.0, 4.5, 1.45, 0.12],
]

# =====================================================================================
# 入口
# =====================================================================================

static func build(lv) -> void:
	lv._init_grid_open()
	# 通用细节系统按洞穴处理：不铺吊顶龙骨、不套荧光灯盘、不摆家具。
	lv.builder = "cave"
	lv.def["no_ceil"] = true
	lv.walk_bounds = Rect2(78.0, -2.0, 62.0, 44.0)
	_tune_env(lv)

	var ring := _make_ring(lv)
	_build_walls(lv, ring)
	_build_ceiling(lv, ring)
	_build_floor(lv, ring)
	_build_speleothems(lv, ring)
	_build_murals(lv, ring)
	_build_passage(lv)
	_build_camp(lv)
	_build_water(lv)
	_build_drips(lv)
	_build_lights(lv, ring)

	# walk_pts 必须等 level._ready() 跑完再填：通用细节系统会在 setup 末尾
	# 往 walk_pts 上撒纸箱、易拉罐、挂钟、相框——这些东西出现在史前溶洞里
	# 会毁掉整层。空数组让它们全部跳过，下一帧再把寻路点补上。
	var pts: Array = _walk_points()
	_seed_walk_later(lv, pts)

	lv.spawn_cell = Vector3(134.2, 0.0, PASS_Z)
	lv.player_spawn = lv.spawn_cell + Vector3(0.0, 0.2, 0.0)
	lv.spawn_yaw = PI * 0.5     # 面向 -X，正对洞厅

	print("[L52] ring=", ring["ang"].size(), " walk=", pts.size(),
		" fire=", FIRE, " hero_wall_x=", _wall_x(PI))
	_report(lv)

## 环境：原页说洞内没有自然光。环境光只留一点点，让近处岩壁有颜色，
## 其余交给 12 盏低强度暖光与玩家手电。
static func _tune_env(lv) -> void:
	if lv.env == null:
		return
	var e: Environment = lv.env
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_sky_contribution = 0.0
	e.ambient_light_color = Color(0.42, 0.35, 0.28)
	e.ambient_light_energy = 0.16
	e.tonemap_exposure = 1.14
	e.background_color = Color(0.004, 0.0035, 0.003)
	e.fog_enabled = true
	e.fog_light_color = Color(0.045, 0.038, 0.030)
	e.fog_density = 0.010
	e.volumetric_fog_enabled = true
	e.volumetric_fog_density = 0.006
	e.volumetric_fog_albedo = Color(0.50, 0.44, 0.36)
	e.volumetric_fog_emission = Color(0.0, 0.0, 0.0)
	e.volumetric_fog_length = 42.0
	e.volumetric_fog_ambient_inject = 0.05
	e.volumetric_fog_sky_affect = 0.0
	e.ssao_enabled = true
	e.ssao_radius = 1.15
	e.ssao_intensity = 1.65
	e.ssao_power = 1.5
	e.ssil_enabled = false
	e.ssr_enabled = true
	e.ssr_max_steps = 24
	e.glow_enabled = true
	e.glow_intensity = 0.38
	e.glow_hdr_threshold = 1.10
	e.adjustment_saturation = 1.02

# =====================================================================================
# 基础数学 / 轮廓
# =====================================================================================

static func _sstep(a: float, b: float, x: float) -> float:
	var t := clampf((x - a) / maxf(b - a, 0.0001), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)

static func _ang_diff(a: float, b: float) -> float:
	var d := fmod(a - b + PI, TAU)
	if d < 0.0:
		d += TAU
	return d - PI

static func _key(keys: Array, a: float) -> float:
	var n := keys.size()
	for i in range(n - 1):
		var a0 := float(keys[i][0])
		var a1 := float(keys[i + 1][0])
		if a >= a0 and a <= a1:
			return lerpf(float(keys[i][1]), float(keys[i + 1][1]), _sstep(a0, a1, a))
	return float(keys[n - 1][1])

static func _base_r(a: float) -> float:
	return _key(R_KEYS, a)

static func _top_h(a: float) -> float:
	return _key(TOP_KEYS, a)

static func _wall_x(a: float) -> float:
	return CX + cos(a) * _base_r(a)

## 壁画岩面在角度 a 上的平整度（1 = 完全平整的竖直岩面）
static func _flat_mask(a: float) -> float:
	var m := 0.0
	for p in PANELS:
		var hw := (float(p["w"]) * 0.5) / 18.0
		var d := absf(_ang_diff(a, float(p["a"])))
		m = maxf(m, 1.0 - _sstep(hw, hw + 0.058, d))
	return m

static func _panel_top(a: float) -> float:
	var t := 0.0
	for p in PANELS:
		var hw := (float(p["w"]) * 0.5) / 18.0
		var d := absf(_ang_diff(a, float(p["a"])))
		if d <= hw:
			t = maxf(t, float(p["y1"]) + 0.75)
	return t

## 地面高度：低频起伏 + 向洞壁抬升 + 水洼下陷，洞口附近收敛到 0。
static func _floor_h(x: float, z: float) -> float:
	var dx := x - CX
	var dz := z - CZ
	var r := sqrt(dx * dx + dz * dz)
	var h := 0.15 * sin(x * 0.37 + 0.8) + 0.12 * cos(z * 0.43 - 0.3) \
		+ 0.07 * sin((x + z) * 0.77 + 1.7)
	h += 0.10 * clampf(r / 18.0, 0.0, 1.0)
	for p in PUDDLES:
		var d := Vector2(x - float(p[0]), z - float(p[1])).length()
		var rad := float(p[2])
		if d < rad:
			var q := 1.0 - d / rad
			h -= float(p[3]) * q * q
	var dm := Vector2(x - PASS_X0, z - PASS_Z).length()
	h = lerpf(0.0, h, _sstep(0.0, 3.2, dm))
	return h

static func _floor_n(x: float, z: float) -> Vector3:
	var e := 0.30
	var hx := _floor_h(x + e, z) - _floor_h(x - e, z)
	var hz := _floor_h(x, z + e) - _floor_h(x, z - e)
	return Vector3(-hx, 2.0 * e, -hz).normalized()

## 洞顶解析高度（与网格略有插值差，钟乳石根部埋深 0.45 m 盖住）
static func _ceil_h(x: float, z: float, ring: Dictionary) -> float:
	var dx := x - CX
	var dz := z - CZ
	var r := sqrt(dx * dx + dz * dz)
	var a := atan2(dz, dx)
	var idx := clampi(int(round(a / TAU * float(NSEG))), 0, NSEG - 1)
	var rt := float(ring["rt"][idx])
	var ty := float(ring["ty"][idx])
	var f := clampf((r - 1.4) / maxf(rt - 1.4, 0.1), 0.0, 1.0)
	var y := lerpf(HC, ty, _sstep(0.0, 1.0, f))
	var bx := 0.90 * sin(x * 0.29 + z * 0.17) + 0.55 * sin(x * 0.61 - z * 0.43 + 1.1) \
		+ 0.35 * sin((x + z) * 0.91 + 2.2)
	y += bx * sin(minf(f * 4.0, 1.0) * PI * 0.5) * (1.0 - f)
	return clampf(y, 2.0, 8.95)

static func _ring_pt(a: float, r: float, y: float) -> Vector3:
	return Vector3(CX + cos(a) * r, y, CZ + sin(a) * r)

static func _make_ring(lv) -> Dictionary:
	var rng: RandomNumberGenerator = lv.rng
	var ang: Array = []
	var rb: Array = []
	var rt: Array = []
	var ty: Array = []
	var fy: Array = []
	var flat: Array = []
	for i in range(NSEG + 1):
		var a := TAU * float(i) / float(NSEG)
		var fm := _flat_mask(a)
		ang.append(a)
		flat.append(fm)
		var jig := (rng.randf() - 0.5) * 0.80 * (1.0 - fm)
		var r0 := _base_r(a) + jig
		rb.append(r0)
		var ln := (rng.randf() - 0.5) * 0.90 * (1.0 - fm)
		rt.append(r0 + ln)
		var th := _top_h(a) + (rng.randf() - 0.5) * 0.90 * (1.0 - fm * 0.85)
		th = maxf(th, _panel_top(a))
		ty.append(clampf(th, 2.05, 8.90))
		var wx := CX + cos(a) * r0
		var wz := CZ + sin(a) * r0
		fy.append(_floor_h(wx, wz))
	# 接缝：最后一条边复制第一条，保证 71 号段与 0 号段共用顶点
	rb[NSEG] = rb[0]
	rt[NSEG] = rt[0]
	ty[NSEG] = ty[0]
	fy[NSEG] = fy[0]
	flat[NSEG] = flat[0]
	return {"ang": ang, "rb": rb, "rt": rt, "ty": ty, "fy": fy, "flat": flat}

# =====================================================================================
# 基础几何工具
# =====================================================================================

## 四边形，正面朝向 ref 一侧（Godot 4 正面 = 从法线侧看顺时针）
static func _quad_ref(b: Geom.Builder, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3,
		ref: Vector3) -> void:
	var g := (p1 - p0).cross(p2 - p0)
	if g.length() < 0.000001:
		return
	g = g.normalized()
	var mid := (p0 + p1 + p2 + p3) * 0.25
	if g.dot(ref - mid) < 0.0:
		b.quad(p0, p1, p2, p3, -g)
	else:
		b.quad(p3, p2, p1, p0, g)

## 每顶点法线的四边形（地面用，避免 2 米一格的大平面高光）
static func _quad_smooth(b: Geom.Builder, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3,
		n0: Vector3, n1: Vector3, n2: Vector3, n3: Vector3, ref: Vector3) -> void:
	var g := (p1 - p0).cross(p2 - p0)
	if g.length() < 0.000001:
		return
	var mid := (p0 + p1 + p2 + p3) * 0.25
	if g.dot(ref - mid) < 0.0:
		b.tri_n(p0, p1, p2, n0, n1, n2)
		b.tri_n(p0, p2, p3, n0, n2, n3)
	else:
		b.tri_n(p0, p2, p1, n0, n2, n1)
		b.tri_n(p0, p3, p2, n0, n3, n2)

## 有朝向的盒子：basis 的三列是局部 X/Y/Z，size 是三边全长
static func _obb(b: Geom.Builder, center: Vector3, size: Vector3, basis: Basis) -> void:
	var h := size * 0.5
	var c: Array = []
	c.resize(8)
	var k := 0
	for sx in range(2):
		for sy in range(2):
			for sz in range(2):
				var lx := -h.x if sx == 0 else h.x
				var ly := -h.y if sy == 0 else h.y
				var lz := -h.z if sz == 0 else h.z
				c[k] = center + basis * Vector3(lx, ly, lz)
				k += 1
	b.quad(c[4], c[5], c[7], c[6], basis.x)
	b.quad(c[1], c[0], c[2], c[3], -basis.x)
	b.quad(c[2], c[6], c[7], c[3], basis.y)
	b.quad(c[1], c[5], c[4], c[0], -basis.y)
	b.quad(c[5], c[1], c[3], c[7], basis.z)
	b.quad(c[0], c[4], c[6], c[2], -basis.z)

## 不规则岩块：上下两圈顶点 + 顶/底扇面
static func _chunk(b: Geom.Builder, c: Vector3, size: float, rng: RandomNumberGenerator) -> void:
	var top := c + Vector3(rng.randf_range(-0.2, 0.2) * size, size * rng.randf_range(0.5, 0.9),
		rng.randf_range(-0.2, 0.2) * size)
	var bot := c + Vector3(rng.randf_range(-0.2, 0.2) * size, -size * rng.randf_range(0.25, 0.5),
		rng.randf_range(-0.2, 0.2) * size)
	var sides: int = rng.randi_range(4, 6)
	var ring: Array = []
	for j in range(sides):
		var a: float = TAU * float(j) / float(sides) + rng.randf_range(-0.25, 0.25)
		var rr: float = size * rng.randf_range(0.62, 1.0)
		ring.append(c + Vector3(cos(a) * rr, rng.randf_range(-0.18, 0.18) * size, sin(a) * rr))
	for j in range(sides):
		var p1: Vector3 = ring[j]
		var p2: Vector3 = ring[(j + 1) % sides]
		_tri_out(b, top, p1, p2, c)
		_tri_out(b, bot, p2, p1, c)

static func _tri_out(b: Geom.Builder, p0: Vector3, p1: Vector3, p2: Vector3, center: Vector3) -> void:
	var g := (p1 - p0).cross(p2 - p0)
	if g.length() < 0.000001:
		return
	var n := g.normalized()
	var mid := (p0 + p1 + p2) / 3.0
	if n.dot(mid - center) < 0.0:
		b.triangle(p0, p2, p1, -n)
	else:
		b.triangle(p0, p1, p2, n)

## 扁平碎块：顶面不规则多边形 + 侧壁（地面碎石用）
static func _slab(b: Geom.Builder, c: Vector3, r: float, th: float, sides: int,
		rng: RandomNumberGenerator) -> void:
	var ring: Array = []
	for j in range(sides):
		var a := TAU * float(j) / float(sides) + rng.randf_range(-0.22, 0.22)
		var rr := r * rng.randf_range(0.62, 1.12)
		ring.append(Vector3(c.x + cos(a) * rr, c.y + th * rng.randf_range(0.65, 1.25),
			c.z + sin(a) * rr))
	var ctr := Vector3(c.x, c.y + th * 1.05, c.z)
	for j in range(sides):
		var p1: Vector3 = ring[j]
		var p2: Vector3 = ring[(j + 1) % sides]
		_tri_up(b, ctr, p1, p2)
		var b1 := p1 - Vector3(0.0, th * 1.9, 0.0)
		var b2 := p2 - Vector3(0.0, th * 1.9, 0.0)
		var out := Vector3((p1.x + p2.x) * 0.5 - c.x, 0.0, (p1.z + p2.z) * 0.5 - c.z)
		_quad_away(b, p1, p2, b2, b1, out)

static func _tri_up(b: Geom.Builder, p0: Vector3, p1: Vector3, p2: Vector3) -> void:
	var g := (p1 - p0).cross(p2 - p0)
	if g.length() < 0.000001:
		return
	if g.y < 0.0:
		b.triangle(p0, p2, p1, -g.normalized())
	else:
		b.triangle(p0, p1, p2, g.normalized())

static func _quad_away(b: Geom.Builder, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3,
		out: Vector3) -> void:
	var g := (p1 - p0).cross(p2 - p0)
	if g.length() < 0.000001:
		return
	g = g.normalized()
	if g.dot(out) > 0.0:
		b.quad(p3, p2, p1, p0, g)
	else:
		b.quad(p0, p1, p2, p3, -g)

static func _disc(b: Geom.Builder, c: Vector3, r: float, seg: int, up: bool) -> void:
	for j in range(seg):
		var a0 := TAU * float(j) / float(seg)
		var a1 := TAU * float(j + 1) / float(seg)
		var p1 := c + Vector3(cos(a0) * r, 0.0, sin(a0) * r)
		var p2 := c + Vector3(cos(a1) * r, 0.0, sin(a1) * r)
		if up:
			_tri_up(b, c, p1, p2)
		else:
			_tri_up(b, c, p2, p1)

## 材质：复制一份并关掉背面剔除，洞穴是"从内部看"的壳
static func _rock(lv, id: String, tile: float, tint: Color, extra: Dictionary) -> StandardMaterial3D:
	var m := lv._pbr(id, tile, tint, extra) as StandardMaterial3D
	if m == null:
		return null
	m = m.duplicate() as StandardMaterial3D
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

static func _commit(lv, b: Geom.Builder, solid := false) -> void:
	if b == null or b.is_empty():
		return
	var mi: MeshInstance3D = b.build(b.mat)
	lv.add_child(mi)
	if solid:
		var shape := mi.mesh.create_trimesh_shape() as ConcavePolygonShape3D
		if shape == null:
			return
		shape.backface_collision = true
		var body := StaticBody3D.new()
		body.collision_layer = Geom.LAYER_WORLD
		body.collision_mask = 0
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
		mi.add_child(body)

# =====================================================================================
# 洞壁：72 段 × 4 层，层层进退
# =====================================================================================

const BAND_F := [0.0, 0.17, 0.40, 0.67, 1.0]

static func _build_walls(lv, ring: Dictionary) -> void:
	var rng: RandomNumberGenerator = lv.rng
	var ang: Array = ring["ang"]
	var rb: Array = ring["rb"]
	var rt: Array = ring["rt"]
	var ty: Array = ring["ty"]
	var fy: Array = ring["fy"]
	var flat: Array = ring["flat"]

	var b_dark := Geom.Builder.new()
	b_dark.mat = _rock(lv, "concrete_slab_wall_02", 2.5, Color(0.30, 0.235, 0.170),
		{"tint_raw": true, "normal_scale": 1.45, "roughness": 0.97})
	var b_mid := Geom.Builder.new()
	b_mid.mat = _rock(lv, "concrete_slab_wall_02", 2.1, Color(0.45, 0.355, 0.250),
		{"tint_raw": true, "normal_scale": 1.35, "roughness": 0.96})
	var b_light := Geom.Builder.new()
	b_light.mat = _rock(lv, "brushed_concrete_04", 1.9, Color(0.57, 0.470, 0.350),
		{"tint_raw": true, "normal_scale": 1.10, "roughness": 0.94})
	var bands: Array = [b_dark, b_mid, b_light, b_mid]

	# 每个角边 × 每个层理边界的半径；相邻段共用，保证不裂缝
	var rbnd: Array = []
	var rtnd: Array = []
	var yy: Array = []
	for i in range(NSEG + 1):
		var fm: float = float(flat[i])
		var row_b: Array = []
		var row_t: Array = []
		var row_y: Array = []
		var prev := float(rb[i])
		for k in range(NB):
			var base := lerpf(float(rb[i]), float(rt[i]), float(BAND_F[k]))
			var wob := (rng.randf() - 0.5) * 0.30 * (1.0 - fm)
			if k == 0:
				row_b.append(float(rb[i]) + wob)
			else:
				row_b.append(prev + (rng.randf() - 0.5) * 0.50 * (1.0 - fm))
			var top := maxf(float(row_b[k]) + 0.02, base + wob)
			row_t.append(top)
			prev = top
			row_y.append(lerpf(float(fy[i]), float(ty[i]), float(BAND_F[k])))
		row_y.append(float(ty[i]))
		rbnd.append(row_b)
		rtnd.append(row_t)
		yy.append(row_y)

	for i in range(NSEG):
		var am := (float(ang[i]) + float(ang[i + 1])) * 0.5
		# 洞口：跳过正对入口的 1~2 段，通道会盖住这个缺口
		if absf(_ang_diff(am, 0.0)) < 0.072:
			continue
		var fm: float = maxf(float(flat[i]), float(flat[i + 1]))
		for k in range(NB):
			var p0 := _ring_pt(float(ang[i]), float(rbnd[i][k]), float(yy[i][k]))
			var p1 := _ring_pt(float(ang[i + 1]), float(rbnd[i + 1][k]), float(yy[i + 1][k]))
			var p2 := _ring_pt(float(ang[i + 1]), float(rtnd[i + 1][k]), float(yy[i + 1][k + 1]))
			var p3 := _ring_pt(float(ang[i]), float(rtnd[i][k]), float(yy[i][k + 1]))
			var ref := Vector3(CX, (float(yy[i][k]) + float(yy[i][k + 1])) * 0.5, CZ)
			var bb: Geom.Builder = bands[k] if fm < 0.6 else b_mid
			_quad_ref(bb, p0, p1, p2, p3, ref)
		# 层理之间的水平岩檐：两面都建，仰视俯视都能看到厚度
		for k in range(NB - 1):
			var yk := float(yy[i][k + 1])
			var r0 := float(rtnd[i][k])
			var r1 := float(rbnd[i][k + 1])
			if absf(r1 - r0) < 0.025:
				continue
			var p0 := _ring_pt(float(ang[i]), r0, yk)
			var p1 := _ring_pt(float(ang[i + 1]), float(rtnd[i + 1][k]), float(yy[i + 1][k + 1]))
			var p2 := _ring_pt(float(ang[i + 1]), float(rbnd[i + 1][k + 1]), float(yy[i + 1][k + 1]))
			var p3 := _ring_pt(float(ang[i]), r1, yk)
			var mid := (p0 + p1 + p2 + p3) * 0.25
			_quad_ref(bands[k + 1], p0, p1, p2, p3, mid + Vector3(0.0, 1.6, 0.0))
			_quad_ref(bands[k + 1], p0, p1, p2, p3, mid + Vector3(0.0, -1.6, 0.0))

	# 墙脚碎石堆：让岩壁和地面不是一条干净的切线
	var b_base := Geom.Builder.new()
	b_base.mat = b_dark.mat
	for i in range(NSEG):
		if rng.randf() > 0.55:
			continue
		var a := float(ang[i]) + rng.randf_range(-0.02, 0.02)
		var r := float(rb[i]) - rng.randf_range(0.0, 0.55)
		var p := _ring_pt(a, r, 0.0)
		p.y = _floor_h(p.x, p.z) + rng.randf_range(0.02, 0.12)
		_chunk(b_base, p, rng.randf_range(0.10, 0.30), lv.rng)

	_commit(lv, b_dark, true)
	_commit(lv, b_mid, true)
	_commit(lv, b_light, true)
	_commit(lv, b_base, false)

# =====================================================================================
# 洞顶：极坐标高度场 + 顶板 + 悬岩
# =====================================================================================

static func _build_ceiling(lv, ring: Dictionary) -> void:
	var rng: RandomNumberGenerator = lv.rng
	var ang: Array = ring["ang"]
	var rt: Array = ring["rt"]
	var ty: Array = ring["ty"]
	var b := Geom.Builder.new()
	b.mat = _rock(lv, "ceiling_interior", 3.0, Color(0.42, 0.335, 0.245),
		{"tint_raw": true, "normal_scale": 1.75, "roughness": 0.95})

	var pts: Array = []
	for i in range(NSEG + 1):
		var col: Array = []
		for k in range(RING_N + 1):
			var f := float(k) / float(RING_N)
			var r := lerpf(1.4, float(rt[i]), f)
			var x := CX + cos(float(ang[i])) * r
			var z := CZ + sin(float(ang[i])) * r
			var y := lerpf(HC, float(ty[i]), _sstep(0.0, 1.0, f))
			var bx := 0.90 * sin(x * 0.29 + z * 0.17) + 0.55 * sin(x * 0.61 - z * 0.43 + 1.1) \
				+ 0.35 * sin((x + z) * 0.91 + 2.2)
			y += bx * sin(minf(f * 4.0, 1.0) * PI * 0.5) * (1.0 - f)
			col.append(Vector3(x, clampf(y, 2.0, 8.95), z))
		pts.append(col)

	for i in range(NSEG):
		for k in range(RING_N):
			var p0: Vector3 = pts[i][k]
			var p1: Vector3 = pts[i + 1][k]
			var p2: Vector3 = pts[i + 1][k + 1]
			var p3: Vector3 = pts[i][k + 1]
			var ref := Vector3((p0.x + p2.x) * 0.5, (p0.y + p2.y) * 0.5 - 3.0, (p0.z + p2.z) * 0.5)
			_quad_ref(b, p0, p1, p2, p3, ref)
	# 中心封盖
	var ctr := Vector3(CX, HC, CZ)
	for i in range(NSEG):
		var p1: Vector3 = pts[i][0]
		var p2: Vector3 = pts[i + 1][0]
		var n := (p1 - ctr).cross(p2 - ctr)
		if n.y > 0.0:
			b.triangle(ctr, p2, p1, -n.normalized())
		else:
			b.triangle(ctr, p1, p2, n.normalized())

	# 不同高度的顶板：几块厚岩板从洞顶斜插下来，破掉圆顶感
	for j in range(9):
		var a := rng.randf() * TAU
		if absf(_ang_diff(a, PI)) < 0.55:
			continue
		var f := rng.randf_range(0.55, 0.82)
		var r := lerpf(1.4, float(rt[int(a / TAU * NSEG) % NSEG]), f)
		var x := CX + cos(a) * r
		var z := CZ + sin(a) * r
		var y := _ceil_h(x, z, ring) - rng.randf_range(0.10, 0.45)
		var basis := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.20, 0.20))
		_obb(b, Vector3(x, y, z), Vector3(rng.randf_range(3.6, 6.4), rng.randf_range(0.35, 0.75),
			rng.randf_range(2.8, 5.2)), basis)

	# 悬岩：洞顶垂下来的大块岩体
	for j in range(56):
		var a := rng.randf() * TAU
		var f := rng.randf_range(0.45, 0.95)
		var r := lerpf(1.4, float(rt[int(a / TAU * NSEG) % NSEG]), f)
		var x := CX + cos(a) * r
		var z := CZ + sin(a) * r
		var y := _ceil_h(x, z, ring) - rng.randf_range(0.10, 0.40)
		var sz := rng.randf_range(0.35, 1.15)
		_chunk(b, Vector3(x, y - sz * 0.25, z), sz, lv.rng)

	_commit(lv, b, true)

# =====================================================================================
# 地面 + 碎石
# =====================================================================================

static func _build_floor(lv, ring: Dictionary) -> void:
	var rng: RandomNumberGenerator = lv.rng
	var ang: Array = ring["ang"]
	var rb: Array = ring["rb"]
	var b := Geom.Builder.new()
	b.mat = _rock(lv, "brushed_concrete_04", 1.65, Color(0.44, 0.345, 0.245),
		{"tint_raw": true, "normal_scale": 1.55, "roughness": 0.94})

	var pts: Array = []
	var nrm: Array = []
	for i in range(NSEG + 1):
		var col: Array = []
		var ncol: Array = []
		for k in range(RING_N + 1):
			var f := float(k) / float(RING_N)
			var r := lerpf(1.2, float(rb[i]) + 0.85, f)
			var x := CX + cos(float(ang[i])) * r
			var z := CZ + sin(float(ang[i])) * r
			col.append(Vector3(x, _floor_h(x, z), z))
			ncol.append(_floor_n(x, z))
		pts.append(col)
		nrm.append(ncol)

	for i in range(NSEG):
		for k in range(RING_N):
			_quad_smooth(b, pts[i][k], pts[i + 1][k], pts[i + 1][k + 1], pts[i][k + 1],
				nrm[i][k], nrm[i + 1][k], nrm[i + 1][k + 1], nrm[i][k + 1], Vector3.UP)
	# 中心封盖
	var cy := _floor_h(CX, CZ)
	for i in range(NSEG):
		var p1: Vector3 = pts[i][0]
		var p2: Vector3 = pts[i + 1][0]
		var c := Vector3(CX, cy, CZ)
		_tri_up(b, c, p1, p2)
	_commit(lv, b, true)

	# 碎石：几百块扁平碎块，两套深浅
	var b1 := Geom.Builder.new()
	b1.mat = _rock(lv, "concrete_slab_wall_02", 0.85, Color(0.55, 0.50, 0.42),
		{"tint_raw": true, "normal_scale": 1.2, "roughness": 0.92})
	var b2 := Geom.Builder.new()
	b2.mat = _rock(lv, "brushed_concrete_04", 0.70, Color(0.33, 0.285, 0.225),
		{"tint_raw": true, "normal_scale": 1.2, "roughness": 0.95})
	var placed := 0
	var guard := 0
	while placed < 430 and guard < 1600:
		guard += 1
		var a := rng.randf() * TAU
		var rr := sqrt(rng.randf()) * (_base_r(a) - 0.9)
		var x := CX + cos(a) * rr
		var z := CZ + sin(a) * rr
		var in_pool := false
		for p in PUDDLES:
			if Vector2(x - float(p[0]), z - float(p[1])).length() < float(p[2]) * 0.86:
				in_pool = true
				break
		if in_pool:
			continue
		var y := _floor_h(x, z)
		var bld: Geom.Builder = b1 if rng.randf() < 0.62 else b2
		_slab(bld, Vector3(x, y + 0.012, z), rng.randf_range(0.075, 0.24),
			rng.randf_range(0.012, 0.035), rng.randi_range(4, 6), lv.rng)
		placed += 1

	# 砾石：更小的颗粒，铺在碎块之间
	var b3 := Geom.Builder.new()
	b3.mat = b2.mat
	for j in range(620):
		var a := rng.randf() * TAU
		var rr := sqrt(rng.randf()) * (_base_r(a) - 0.7)
		var x := CX + cos(a) * rr
		var z := CZ + sin(a) * rr
		var y := _floor_h(x, z)
		_slab(b3, Vector3(x, y + 0.008, z), rng.randf_range(0.025, 0.07),
			rng.randf_range(0.008, 0.02), 4, lv.rng)
	_commit(lv, b1, false)
	_commit(lv, b2, false)
	_commit(lv, b3, false)

	# 靠墙的大块落石
	var bb := Geom.Builder.new()
	bb.mat = b1.mat
	for j in range(9):
		var a := rng.randf() * TAU
		var rr := _base_r(a) - rng.randf_range(0.6, 2.4)
		var x := CX + cos(a) * rr
		var z := CZ + sin(a) * rr
		var sz := rng.randf_range(0.35, 1.05)
		_chunk(bb, Vector3(x, _floor_h(x, z) + sz * 0.30, z), sz, lv.rng)
	_commit(lv, bb, true)

# =====================================================================================
# 钟乳石 / 石笋 / 石柱
# =====================================================================================

## 一段收细的棱柱（比盒子自然，但仍是 4 段拼接的直边体）
static func _taper(b: Geom.Builder, p0: Vector3, p1: Vector3, r0: float, r1: float,
		ax: Vector3, az: Vector3) -> void:
	var q0: Array = [
		p0 + ax * r0 + az * r0, p0 + ax * r0 - az * r0,
		p0 - ax * r0 - az * r0, p0 - ax * r0 + az * r0,
	]
	var q1: Array = [
		p1 + ax * r1 + az * r1, p1 + ax * r1 - az * r1,
		p1 - ax * r1 - az * r1, p1 - ax * r1 + az * r1,
	]
	var axis_mid := (p0 + p1) * 0.5
	for j in range(4):
		var a0: Vector3 = q0[j]
		var a1: Vector3 = q0[(j + 1) % 4]
		var b0: Vector3 = q1[j]
		var b1: Vector3 = q1[(j + 1) % 4]
		var out := (a0 + a1 + b0 + b1) * 0.25 - axis_mid
		_quad_away(b, a0, a1, b1, b0, out)

static func _spike(b: Geom.Builder, base: Vector3, length: float, r0: float, up: bool,
		rng: RandomNumberGenerator, tip_b: Geom.Builder) -> Vector3:
	var nseg := rng.randi_range(4, 6)
	var dir := Vector3(rng.randf_range(-0.10, 0.10), 1.0 if up else -1.0,
		rng.randf_range(-0.10, 0.10)).normalized()
	var p := base
	var seg := length / float(nseg)
	var rprev := r0
	for i in range(nseg):
		var f0 := float(i) / float(nseg)
		var f1 := float(i + 1) / float(nseg)
		var r1 := r0 * pow(maxf(1.0 - 0.86 * f1, 0.04), 0.82)
		dir = (dir + Vector3(rng.randf_range(-0.17, 0.17), 0.0, rng.randf_range(-0.17, 0.17))).normalized()
		var p1 := p + dir * seg
		var ax := dir.cross(Vector3.UP)
		if ax.length() < 0.05:
			ax = dir.cross(Vector3.RIGHT)
		ax = ax.normalized()
		var az := ax.cross(dir).normalized()
		var bb: Geom.Builder = tip_b if i >= nseg - 2 else b
		_taper(bb, p, p1, rprev, r1, ax, az)
		rprev = r1
		p = p1
	# 尖头：最后一圈的四个角收到一个点
	var ax2 := dir.cross(Vector3.UP)
	if ax2.length() < 0.05:
		ax2 = dir.cross(Vector3.RIGHT)
	ax2 = ax2.normalized()
	var az2 := ax2.cross(dir).normalized()
	var tip := p + dir * maxf(length * 0.10, 0.03)
	for j in range(4):
		var a0 := TAU * float(j) / 4.0
		var a1 := TAU * float(j + 1) / 4.0
		var v0 := p + ax2 * cos(a0) * rprev + az2 * sin(a0) * rprev
		var v1 := p + ax2 * cos(a1) * rprev + az2 * sin(a1) * rprev
		_tri_out(tip_b, tip, v0, v1, p)
	return tip

static func _build_speleothems(lv, ring: Dictionary) -> void:
	var rng: RandomNumberGenerator = lv.rng
	var body := Geom.Builder.new()
	body.mat = _rock(lv, "ceiling_interior", 1.15, Color(0.76, 0.695, 0.575),
		{"tint_raw": true, "normal_scale": 0.85, "roughness": 0.56})
	var tips := Geom.Builder.new()
	tips.mat = _rock(lv, "ceiling_interior", 0.90, Color(0.44, 0.365, 0.255),
		{"tint_raw": true, "normal_scale": 0.9, "roughness": 0.66})

	var count := 0
	# 1) 成簇：每簇 2~5 根，根部靠近
	for c in range(62):
		var a := rng.randf() * TAU
		var rr := rng.randf_range(0.20, 0.90) * _base_r(a)
		var cx := CX + cos(a) * rr
		var cz := CZ + sin(a) * rr
		var cnt := rng.randi_range(2, 5)
		for j in range(cnt):
			var x := cx + rng.randf_range(-0.65, 0.65)
			var z := cz + rng.randf_range(-0.65, 0.65)
			if _place_stalactite(lv, ring, body, tips, x, z, rng, 0.45, 2.0):
				count += 1
	# 2) 单独一根
	for j in range(78):
		var a := rng.randf() * TAU
		var rr := rng.randf_range(0.10, 0.92) * _base_r(a)
		var x := CX + cos(a) * rr
		var z := CZ + sin(a) * rr
		if _place_stalactite(lv, ring, body, tips, x, z, rng, 0.30, 2.4):
			count += 1
	# 3) 主壁画上方的"钟乳石帘"：参考图里最关键的一层
	for j in range(46):
		var a := PI + rng.randf_range(-0.58, 0.58)
		var rr := rng.randf_range(0.70, 0.94) * _base_r(a)
		var x := CX + cos(a) * rr
		var z := CZ + sin(a) * rr
		if _place_stalactite(lv, ring, body, tips, x, z, rng, 1.10, 2.45):
			count += 1

	# 石笋：地面长上来的锥体，靠近洞壁更多
	var stalag := Geom.Builder.new()
	stalag.mat = body.mat
	for j in range(86):
		var a := rng.randf() * TAU
		var rr := (0.35 + 0.62 * pow(rng.randf(), 0.7)) * _base_r(a)
		var x := CX + cos(a) * rr
		var z := CZ + sin(a) * rr
		if Vector2(x - FIRE.x, z - FIRE.z).length() < 2.2:
			continue
		var y := _floor_h(x, z)
		var ln := rng.randf_range(0.28, 1.45)
		var r0 := clampf(0.055 + ln * 0.10 + rng.randf() * 0.05, 0.06, 0.28)
		_spike(stalag, Vector3(x, y - 0.12, z), ln, r0, true, lv.rng, stalag)

	# 石柱：钟乳石与石笋接上，中部收腰
	for j in range(7):
		var a := rng.randf() * TAU
		var rr := rng.randf_range(0.55, 0.86) * _base_r(a)
		var x := CX + cos(a) * rr
		var z := CZ + sin(a) * rr
		var cy := _ceil_h(x, z, ring)
		var fy := _floor_h(x, z)
		if cy - fy < 3.2:
			continue
		var midy := lerpf(fy, cy, rng.randf_range(0.42, 0.58))
		var off := Vector3(rng.randf_range(-0.25, 0.25), 0.0, rng.randf_range(-0.25, 0.25))
		_spike(body, Vector3(x, cy + 0.45, z), cy - midy, rng.randf_range(0.22, 0.36),
			false, lv.rng, tips)
		_spike(stalag, Vector3(x + off.x, fy - 0.12, z + off.z), midy - fy + 0.3,
			rng.randf_range(0.26, 0.42), true, lv.rng, stalag)

	_commit(lv, body, false)
	_commit(lv, tips, false)
	_commit(lv, stalag, true)
	print("[L52] stalactites=", count)

static func _place_stalactite(lv, ring: Dictionary, body: Geom.Builder, tips: Geom.Builder,
		x: float, z: float, rng: RandomNumberGenerator, lmin: float, lmax: float) -> bool:
	var cy := _ceil_h(x, z, ring)
	var fy := _floor_h(x, z)
	var room := cy - fy - 0.55
	if room < 0.32:
		return false
	var ln := minf(rng.randf_range(lmin, lmax), room)
	if ln < 0.30:
		return false
	var r0 := clampf(0.05 + ln * 0.055 + rng.randf() * 0.035, 0.05, 0.25)
	_spike(body, Vector3(x, cy + 0.45, z), ln, r0, false, rng, tips)
	return true

# =====================================================================================
# 壁画：贴在岩壁前 3 cm 的薄盒笔画
# =====================================================================================

static func _mural_mat() -> StandardMaterial3D:
	# 纯色 + 极低自发光：赭红颜料在弱光下仍然读得出来，但不会自己发亮
	return Geom.plain_material("l52_ochre", Color(0.45, 0.12, 0.05), 0.96, 0.15)

## 把壁画平面坐标 (u 沿壁弧长, v 离地高度) 映射到洞壁前 4.5 cm
static func _panel_pt(p: Dictionary, u: float, v: float) -> Vector3:
	var a0 := float(p["a"])
	var r0 := _base_r(a0)
	var a := a0 + u / maxf(r0, 1.0)
	var r := _base_r(a) + 0.045
	return Vector3(CX + cos(a) * r, float(p["y0"]) + v, CZ + sin(a) * r)

static func _panel_n(p: Dictionary, u: float) -> Vector3:
	var a0 := float(p["a"])
	var a := a0 + u / maxf(_base_r(a0), 1.0)
	return Vector3(-cos(a), 0.0, -sin(a))

## 一笔：从 (u0,v0) 到 (u1,v1)，笔宽 w 米
static func _stroke(b: Geom.Builder, p: Dictionary, u0: float, v0: float, u1: float, v1: float,
		w: float) -> void:
	var p0 := _panel_pt(p, u0, v0)
	var p1 := _panel_pt(p, u1, v1)
	var d := p1 - p0
	if d.length() < 0.004:
		return
	var dir := d.normalized()
	var n := _panel_n(p, (u0 + u1) * 0.5)
	var side := n.cross(dir).normalized()
	var basis := Basis(dir, side, n)
	_obb(b, (p0 + p1) * 0.5, Vector3(d.length() + w * 0.35, w, 0.030), basis)

static func _poly(b: Geom.Builder, p: Dictionary, pts: Array, w: float, close := true) -> void:
	for i in range(pts.size() - (0 if close else 1)):
		var a: Array = pts[i]
		var c: Array = pts[(i + 1) % pts.size()]
		_stroke(b, p, float(a[0]), float(a[1]), float(c[0]), float(c[1]), w)

static func _ring_pts(cu: float, cv: float, rx: float, ry: float, n: int, jitter: float,
		rng: RandomNumberGenerator) -> Array:
	var out: Array = []
	for i in range(n):
		var a := TAU * float(i) / float(n)
		var k := 1.0 + rng.randf_range(-jitter, jitter)
		out.append([cu + cos(a) * rx * k, cv + sin(a) * ry * k])
	return out

## 火柴人：头 + 躯干 + 两臂 + 两腿
static func _stick_figure(b: Geom.Builder, p: Dictionary, cu: float, cv: float, h: float,
		w: float) -> void:
	var hr := h * 0.095
	_poly(b, p, _ring_pts(cu, cv + h * 0.46, hr, hr, 7, 0.06, _fig_rng), w * 0.72)
	_stroke(b, p, cu, cv + h * 0.37, cu, cv + h * 0.04, w)
	_stroke(b, p, cu, cv + h * 0.30, cu - h * 0.20, cv + h * 0.14, w * 0.92)
	_stroke(b, p, cu, cv + h * 0.30, cu + h * 0.20, cv + h * 0.16, w * 0.92)
	_stroke(b, p, cu, cv + h * 0.04, cu - h * 0.17, cv - h * 0.40, w)
	_stroke(b, p, cu, cv + h * 0.04, cu + h * 0.19, cv - h * 0.39, w)

static var _fig_rng := RandomNumberGenerator.new()

static func _animal_bison(b: Geom.Builder, p: Dictionary, cu: float, cv: float, s: float,
		w: float, rng: RandomNumberGenerator) -> void:
	# 躯干：一圈故意画歪的粗轮廓，背部隆起
	var body: Array = [
		[cu - s * 0.40, cv + s * 0.02], [cu - s * 0.34, cv + s * 0.20],
		[cu - s * 0.14, cv + s * 0.30], [cu + s * 0.10, cv + s * 0.28],
		[cu + s * 0.30, cv + s * 0.18], [cu + s * 0.38, cv - s * 0.02],
		[cu + s * 0.24, cv - s * 0.18], [cu - s * 0.02, cv - s * 0.22],
		[cu - s * 0.26, cv - s * 0.18],
	]
	_poly(b, p, body, w, true)
	# 头 + 角
	_stroke(b, p, cu - s * 0.40, cv + s * 0.06, cu - s * 0.58, cv + s * 0.02, w * 1.05)
	_stroke(b, p, cu - s * 0.58, cv + s * 0.02, cu - s * 0.66, cv - s * 0.10, w * 0.8)
	_stroke(b, p, cu - s * 0.56, cv + s * 0.06, cu - s * 0.62, cv + s * 0.20, w * 0.6)
	_stroke(b, p, cu - s * 0.52, cv + s * 0.06, cu - s * 0.50, cv + s * 0.21, w * 0.6)
	# 四条腿
	for lx in [-0.30, -0.12, 0.10, 0.26]:
		_stroke(b, p, cu + s * lx, cv - s * 0.16, cu + s * (lx - 0.02), cv - s * 0.52, w * 0.62)
	# 尾巴
	_stroke(b, p, cu + s * 0.38, cv + s * 0.06, cu + s * 0.50, cv - s * 0.12, w * 0.5)

static func _animal_horse(b: Geom.Builder, p: Dictionary, cu: float, cv: float, s: float,
		w: float, rng: RandomNumberGenerator) -> void:
	var body: Array = [
		[cu - s * 0.36, cv + s * 0.08], [cu - s * 0.18, cv + s * 0.16],
		[cu + s * 0.10, cv + s * 0.14], [cu + s * 0.28, cv + s * 0.06],
		[cu + s * 0.22, cv - s * 0.12], [cu - s * 0.06, cv - s * 0.16],
		[cu - s * 0.30, cv - s * 0.10],
	]
	_poly(b, p, body, w, true)
	# 脖子 + 长头
	_stroke(b, p, cu - s * 0.34, cv + s * 0.10, cu - s * 0.50, cv + s * 0.40, w * 0.95)
	_stroke(b, p, cu - s * 0.50, cv + s * 0.40, cu - s * 0.68, cv + s * 0.34, w * 0.9)
	_stroke(b, p, cu - s * 0.56, cv + s * 0.40, cu - s * 0.56, cv + s * 0.50, w * 0.55)
	for lx in [-0.28, -0.10, 0.10, 0.24]:
		_stroke(b, p, cu + s * lx, cv - s * 0.12, cu + s * (lx + 0.02), cv - s * 0.50, w * 0.58)
	_stroke(b, p, cu + s * 0.26, cv + s * 0.06, cu + s * 0.36, cv - s * 0.10, w * 0.5)

static func _animal_deer(b: Geom.Builder, p: Dictionary, cu: float, cv: float, s: float,
		w: float, rng: RandomNumberGenerator) -> void:
	var body: Array = [
		[cu - s * 0.30, cv + s * 0.10], [cu - s * 0.10, cv + s * 0.18],
		[cu + s * 0.14, cv + s * 0.14], [cu + s * 0.26, cv + s * 0.04],
		[cu + s * 0.18, cv - s * 0.10], [cu - s * 0.08, cv - s * 0.14],
		[cu - s * 0.26, cv - s * 0.06],
	]
	_poly(b, p, body, w, true)
	_stroke(b, p, cu - s * 0.28, cv + s * 0.12, cu - s * 0.40, cv + s * 0.42, w * 0.9)
	_stroke(b, p, cu - s * 0.40, cv + s * 0.42, cu - s * 0.54, cv + s * 0.40, w * 0.85)
	# 鹿角
	_stroke(b, p, cu - s * 0.42, cv + s * 0.48, cu - s * 0.46, cv + s * 0.68, w * 0.45)
	_stroke(b, p, cu - s * 0.45, cv + s * 0.60, cu - s * 0.56, cv + s * 0.66, w * 0.4)
	_stroke(b, p, cu - s * 0.44, cv + s * 0.56, cu - s * 0.34, cv + s * 0.63, w * 0.4)
	for lx in [-0.24, -0.08, 0.08, 0.20]:
		_stroke(b, p, cu + s * lx, cv - s * 0.10, cu + s * (lx - 0.01), cv - s * 0.46, w * 0.55)
	_stroke(b, p, cu + s * 0.24, cv + s * 0.06, cu + s * 0.30, cv - s * 0.02, w * 0.45)

## 手印：掌心 + 五指，全部薄盒
static func _hand(b: Geom.Builder, p: Dictionary, cu: float, cv: float, s: float, roll: float) -> void:
	var ca := cos(roll)
	var sa := sin(roll)
	var pts: Array = []
	for i in range(6):
		var a := TAU * float(i) / 6.0
		var lu := cos(a) * s * 0.42
		var lv := sin(a) * s * 0.50
		pts.append([cu + lu * ca - lv * sa, cv + lu * sa + lv * ca])
	_poly(b, p, pts, s * 0.19, true)
	for i in range(4):
		var ang := -0.52 + float(i) * 0.35 + roll
		var bu := cu + sin(ang) * s * 0.40
		var bv := cv + cos(ang) * s * 0.52
		_stroke(b, p, bu, bv, bu + sin(ang) * s * 0.62, bv + cos(ang) * s * 0.62, s * 0.15)
	# 拇指
	var ta := -1.15 + roll
	var tu := cu + sin(ta) * s * 0.36
	var tv := cv + cos(ta) * s * 0.34
	_stroke(b, p, tu, tv, tu + sin(ta) * s * 0.48, tv + cos(ta) * s * 0.48, s * 0.17)

static func _fire_drawing(b: Geom.Builder, p: Dictionary, cu: float, cv: float, s: float,
		w: float) -> void:
	# 火堆：几根放射的柴 + 向上跳的火苗
	for i in range(6):
		var a := -0.35 + float(i) * 0.28
		_stroke(b, p, cu - cos(a) * s * 0.52, cv - s * 0.06 - sin(a) * s * 0.10,
			cu + cos(a) * s * 0.52, cv - s * 0.06 + sin(a) * s * 0.10, w * 0.85)
	_stroke(b, p, cu - s * 0.62, cv - s * 0.10, cu + s * 0.62, cv - s * 0.10, w * 0.8)
	var flames: Array = [
		[cu - 0.26, cv + 0.04], [cu - 0.20, cv + 0.52], [cu - 0.06, cv + 0.30],
		[cu + 0.04, cv + 0.74], [cu + 0.12, cv + 0.34], [cu + 0.26, cv + 0.56],
		[cu + 0.30, cv + 0.06],
	]
	for i in range(flames.size() - 1):
		_stroke(b, p, cu + float(flames[i][0]) * s, cv + float(flames[i][1]) * s,
			cu + float(flames[i + 1][0]) * s, cv + float(flames[i + 1][1]) * s, w * 0.75)

## 主壁画：三个火柴人围着篝火，两个被一道横线划掉
static func _draw_camp(b: Geom.Builder, p: Dictionary, w: float) -> void:
	var rng := _fig_rng
	_fire_drawing(b, p, 0.0, 0.72, 0.95, w * 1.15)
	# 左、右两个被划掉；上方一个保留
	_stick_figure(b, p, -1.42, 0.86, 1.30, w)
	_stick_figure(b, p, 1.38, 0.80, 1.24, w)
	_stick_figure(b, p, 0.10, 1.52, 1.34, w)
	_stroke(b, p, -2.10, 1.50, -0.78, 1.50, w * 0.95)
	_stroke(b, p, 0.70, 1.42, 2.02, 1.42, w * 0.95)
	# 两侧动物
	_animal_bison(b, p, 2.55, 2.05, 1.65, w * 1.05, rng)
	_animal_horse(b, p, -2.55, 2.18, 1.45, w, rng)
	# 手印
	_hand(b, p, -3.05, 2.86, 0.20, -0.30)
	_hand(b, p, 3.10, 2.72, 0.18, 0.42)
	_hand(b, p, -2.20, 0.55, 0.17, 0.15)
	_hand(b, p, 2.35, 0.48, 0.19, -0.22)
	_hand(b, p, 0.95, 2.95, 0.16, 0.62)

static func _draw_beasts(b: Geom.Builder, p: Dictionary, w: float, rng: RandomNumberGenerator) -> void:
	_animal_bison(b, p, -1.10, 1.55, 1.55, w * 1.1, rng)
	_animal_horse(b, p, 1.20, 1.90, 1.40, w, rng)
	_animal_deer(b, p, 0.20, 0.95, 1.15, w, rng)
	# 作者记不清形状：一个滚圆的轮廓，没有腿
	_poly(b, p, _ring_pts(2.10, 0.85, 0.42, 0.30, 8, 0.20, rng), w * 0.9, true)
	_hand(b, p, -2.00, 2.45, 0.18, -0.40)
	_hand(b, p, 2.25, 2.55, 0.16, 0.25)
	_hand(b, p, -0.30, 2.70, 0.17, 0.10)

static func _draw_hands(b: Geom.Builder, p: Dictionary, w: float, rng: RandomNumberGenerator) -> void:
	for i in range(6):
		var u := rng.randf_range(-1.9, 1.9)
		var v := rng.randf_range(0.55, 2.75)
		_hand(b, p, u, v, rng.randf_range(0.14, 0.23), rng.randf_range(-0.8, 0.8))
	# 爪痕：四道平行短划
	for i in range(4):
		var u0 := -1.15 + float(i) * 0.12
		_stroke(b, p, u0, 0.30, u0 + 0.28, 1.10, w * 0.55)

static func _draw_circle(b: Geom.Builder, p: Dictionary, w: float, rng: RandomNumberGenerator) -> void:
	_stick_figure(b, p, 0.0, 0.85, 1.05, w)
	# 不规则小圈：两层大小不一的折线
	_poly(b, p, _ring_pts(0.0, 1.10, 0.72, 0.86, 11, 0.22, rng), w * 0.8, true)
	_poly(b, p, _ring_pts(-0.05, 1.08, 0.56, 0.66, 9, 0.28, rng), w * 0.6, true)
	_poly(b, p, _ring_pts(1.20, 1.55, 0.30, 0.24, 7, 0.30, rng), w * 0.7, true)
	_hand(b, p, -1.55, 2.10, 0.18, 0.30)
	_hand(b, p, 1.65, 0.60, 0.16, -0.35)

static func _build_murals(lv, ring: Dictionary) -> void:
	_fig_rng.seed = int(lv.rng.randi())
	var b := Geom.Builder.new()
	b.mat = _mural_mat()
	for p in PANELS:
		var kind := str(p["kind"])
		var w := 0.062
		match kind:
			"camp":
				_draw_camp(b, p, w)
			"beasts":
				_draw_beasts(b, p, w, lv.rng)
			"circle":
				_draw_circle(b, p, w, lv.rng)
			_:
				_draw_hands(b, p, w, lv.rng)
	if b.is_empty():
		return
	var mi: MeshInstance3D = b.build(b.mat)
	mi.name = "L52Murals"
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lv.add_child(mi)

	# 通道里也留两三个手印（原页：所有检查过的墙上都有）
	var pb := Geom.Builder.new()
	pb.mat = b.mat
	for i in range(3):
		var u := -0.30 + float(i) * 0.30
		_hand(b, {"a": 0.0, "y0": 0.0}, 0.0, 0.0, 0.0, 0.0)
	_commit(lv, pb, false)

# =====================================================================================
# 入口通道
# =====================================================================================

static func _pass_bend(x: float) -> float:
	return 0.20 * sin((x - PASS_X0) * 0.52) * _sstep(0.0, 1.3, POCKET_X - x)

static func _pass_hw(x: float) -> float:
	var hw := PASS_HW + 0.05 * sin(x * 1.9 + 0.4)
	if x > POCKET_X - 1.6:
		hw = lerpf(hw, POCKET_HW, _sstep(POCKET_X - 1.6, POCKET_X + 0.6, x))
	if x < 122.4:
		hw = lerpf(1.62, hw, _sstep(PASS_X0, 122.4, x))
	return hw

static func _pass_h(x: float) -> float:
	var h := PASS_H + 0.05 * sin(x * 1.3 + 0.7)
	if x > POCKET_X - 1.6:
		h = lerpf(h, POCKET_H, _sstep(POCKET_X - 1.6, POCKET_X + 0.6, x))
	if x < 122.6:
		h = lerpf(2.55, h, _sstep(PASS_X0, 122.6, x))
	return h

static func _build_passage(lv) -> void:
	var rng: RandomNumberGenerator = lv.rng
	var wall := Geom.Builder.new()
	wall.mat = _rock(lv, "concrete_slab_wall_02", 1.7, Color(0.42, 0.335, 0.235),
		{"trait": 0, "tint_raw": true, "normal_scale": 1.5, "roughness": 0.96})
	var ceilb := Geom.Builder.new()
	ceilb.mat = _rock(lv, "ceiling_interior", 2.0, Color(0.36, 0.285, 0.205),
		{"tint_raw": true, "normal_scale": 1.6, "roughness": 0.95})
	var floorb := Geom.Builder.new()
	floorb.mat = _rock(lv, "brushed_concrete_04", 1.4, Color(0.40, 0.32, 0.23),
		{"tint_raw": true, "normal_scale": 1.4, "roughness": 0.95})
	var chunkb := Geom.Builder.new()
	chunkb.mat = wall.mat

	var step := 1.05
	var x := PASS_X0
	while x < PASS_X1 - 0.01:
		var x1 := minf(x + step, PASS_X1)
		var z0 := PASS_Z + _pass_bend(x)
		var z1 := PASS_Z + _pass_bend(x1)
		var hw0 := _pass_hw(x)
		var hw1 := _pass_hw(x1)
		var h0 := _pass_h(x)
		var h1 := _pass_h(x1)
		var j0 := (rng.randf() - 0.5) * 0.10
		var j1 := (rng.randf() - 0.5) * 0.10
		# 地
		_quad_ref(floorb, Vector3(x, 0.0, z0 - hw0), Vector3(x1, 0.0, z1 - hw1),
			Vector3(x1, 0.0, z1 + hw1), Vector3(x, 0.0, z0 + hw0),
			Vector3((x + x1) * 0.5, 1.0, (z0 + z1) * 0.5))
		# 顶：中间略高
		var yc0 := h0 + 0.05
		var yc1 := h1 + 0.05
		var zm0 := z0 + (rng.randf() - 0.5) * 0.05
		var zm1 := z1 + (rng.randf() - 0.5) * 0.05
		_quad_ref(ceilb, Vector3(x, h0 + j0, z0 - hw0), Vector3(x1, h1 + j1, z1 - hw1),
			Vector3(x1, yc1, zm1), Vector3(x, yc0, zm0),
			Vector3((x + x1) * 0.5, -1.0, (z0 + z1) * 0.5))
		_quad_ref(ceilb, Vector3(x, yc0, zm0), Vector3(x1, yc1, zm1),
			Vector3(x1, h1 + j1, z1 + hw1), Vector3(x, h0 + j0, z0 + hw0),
			Vector3((x + x1) * 0.5, -1.0, (z0 + z1) * 0.5))
		# 左右壁：两层，第二层往里收一点，形成岩檐
		for side in [-1.0, 1.0]:
			var za: float = z0 + float(side) * hw0
			var zb: float = z1 + float(side) * hw1
			var zb2: float = z0 + float(side) * (hw0 - 0.06)
			var zb3: float = z1 + float(side) * (hw1 - 0.06)
			_quad_ref(wall, Vector3(x, -0.35, za), Vector3(x1, -0.35, zb),
				Vector3(x1, h1 * 0.55, zb), Vector3(x, h0 * 0.55, za),
				Vector3((x + x1) * 0.5, 0.4, (za + zb) * 0.5 - side * 1.0))
			_quad_ref(wall, Vector3(x, h0 * 0.55, zb2), Vector3(x1, h1 * 0.55, zb3),
				Vector3(x1, h1 + j1, zb), Vector3(x, h0 + j0, za),
				Vector3((x + x1) * 0.5, 0.8, (za + zb) * 0.5 - side * 1.0))
		# 突出的岩块：壁面和洞顶都不光滑
		if rng.randf() < 0.55:
			var side2 := -1.0 if rng.randf() < 0.5 else 1.0
			var zz := lerpf(z0, z1, rng.randf()) + side2 * lerpf(hw0, hw1, 0.5)
			_chunk(chunkb, Vector3(lerpf(x, x1, rng.randf()), rng.randf_range(0.25, 1.0), zz),
				rng.randf_range(0.10, 0.22), lv.rng)
		if rng.randf() < 0.35:
			_chunk(chunkb, Vector3(lerpf(x, x1, rng.randf()), lerpf(h0, h1, 0.5) - 0.04,
				lerpf(z0, z1, 0.5)), rng.randf_range(0.10, 0.20), lv.rng)
		x = x1

	# 洞口岩唇：把通道和洞厅的接缝压住
	for j in range(14):
		var a := rng.randf_range(-0.09, 0.09)
		var r := _base_r(0.0) - rng.randf_range(0.2, 1.6)
		var p := _ring_pt(a, r, 0.0)
		p.y = rng.randf_range(0.1, 2.4)
		_chunk(chunkb, p, rng.randf_range(0.20, 0.55), lv.rng)
	# 通道尽头塌方
	for j in range(12):
		var p := Vector3(PASS_X1 - rng.randf_range(0.0, 0.8), rng.randf_range(0.1, 1.9),
			PASS_Z + rng.randf_range(-1.7, 1.7))
		_chunk(chunkb, p, rng.randf_range(0.22, 0.52), lv.rng)

	_commit(lv, wall, true)
	_commit(lv, ceilb, true)
	_commit(lv, floorb, true)
	_commit(lv, chunkb, true)

# =====================================================================================
# 篝火 / 石器
# =====================================================================================

static func _build_camp(lv) -> void:
	var rng: RandomNumberGenerator = lv.rng
	var fy := _floor_h(FIRE.x, FIRE.z)
	var c := Vector3(FIRE.x, fy, FIRE.z)

	var stone := Geom.Builder.new()
	stone.mat = _rock(lv, "concrete_slab_wall_02", 0.65, Color(0.52, 0.475, 0.405),
		{"tint_raw": true, "normal_scale": 1.15, "roughness": 0.90})
	for i in range(12):
		var a := TAU * float(i) / 12.0 + rng.randf_range(-0.06, 0.06)
		var r := rng.randf_range(0.48, 0.56)
		_chunk(stone, c + Vector3(cos(a) * r, 0.09, sin(a) * r),
			rng.randf_range(0.10, 0.155), lv.rng)
	_commit(lv, stone, true)

	# 灰烬：灰白色的低矮碎块
	var ash := Geom.Builder.new()
	ash.mat = _rock(lv, "concrete_slab_wall_02", 0.45, Color(0.66, 0.64, 0.585),
		{"tint_raw": true, "normal_scale": 0.8, "roughness": 1.0})
	for i in range(14):
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * 0.40
		_slab(ash, c + Vector3(cos(a) * r, 0.012, sin(a) * r),
			rng.randf_range(0.06, 0.16), rng.randf_range(0.015, 0.035), 5, lv.rng)
	_commit(lv, ash, false)

	# 烧焦的木柴
	var wood := Geom.Builder.new()
	wood.mat = _rock(lv, "oak_wood_planks", 0.45, Color(0.10, 0.082, 0.065),
		{"tint_raw": true, "normal_scale": 1.0, "roughness": 0.96})
	for i in range(5):
		var a := rng.randf() * TAU
		var mid := c + Vector3(cos(a) * rng.randf_range(0.0, 0.18), rng.randf_range(0.06, 0.11),
			sin(a) * rng.randf_range(0.0, 0.18))
		var basis := Basis(Vector3.UP, a) * Basis(Vector3.RIGHT, rng.randf_range(-0.22, 0.22))
		_obb(wood, mid, Vector3(rng.randf_range(0.62, 0.92), 0.075, 0.075), basis)
	_commit(lv, wood, true)

	# 打制石器：石片 + 石锤
	var tool := Geom.Builder.new()
	tool.mat = _rock(lv, "concrete_slab_wall_02", 0.55, Color(0.44, 0.415, 0.365),
		{"tint_raw": true, "normal_scale": 1.0, "roughness": 0.72})
	for i in range(9):
		var a := rng.randf() * TAU
		var r := rng.randf_range(1.05, 2.35)
		var p := c + Vector3(cos(a) * r, 0.02, sin(a) * r)
		_slab(tool, p, rng.randf_range(0.05, 0.11), rng.randf_range(0.008, 0.018), 4, lv.rng)
	for i in range(3):
		var a := rng.randf() * TAU
		var p := c + Vector3(cos(a) * rng.randf_range(0.9, 1.8), 0.06,
			sin(a) * rng.randf_range(0.9, 1.8))
		_chunk(tool, p, rng.randf_range(0.07, 0.11), lv.rng)
	_commit(lv, tool, false)

# =====================================================================================
# 水洼 / 滴水
# =====================================================================================

static func _water_y(p: Array) -> float:
	return _floor_h(float(p[0]), float(p[1])) + float(p[3]) * 0.72

static func _build_water(lv) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.035, 0.045, 0.045, 0.88)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.035
	mat.metallic = 0.55
	mat.metallic_specular = 1.0
	mat.emission_enabled = true
	mat.emission = Color(0.05, 0.045, 0.035)
	mat.emission_energy_multiplier = 0.10
	var b := Geom.Builder.new()
	b.mat = mat
	for p in PUDDLES:
		var wy := _water_y(p)
		_disc(b, Vector3(float(p[0]), wy, float(p[1])), float(p[2]) * 0.93, 24, true)
	var mi: MeshInstance3D = b.build(mat)
	mi.name = "L52Pools"
	lv.add_child(mi)

static func _build_drips(lv) -> void:
	var rng: RandomNumberGenerator = lv.rng
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.62, 0.72, 0.82, 0.16)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var b := Geom.Builder.new()
	b.mat = mat
	var snd := 0
	for p in PUDDLES:
		var wx := float(p[0])
		var wz := float(p[1])
		var wy := _water_y(p)
		# 每处水洼上方挂一根短钟乳石，水滴从它的尖端垂到水面
		var cy := _ceil_h(wx, wz, _ring_stub())
		var top := cy - 0.25
		var y0 := maxf(wy + 0.05, top - rng.randf_range(1.2, 3.0))
		if y0 < wy + 0.20:
			continue
		for d in [Vector2(1, 0), Vector2(0, 1)]:
			var p0 := Vector3(wx - 0.014 * float(d.x), y0, wz - 0.014 * float(d.y))
			var p1 := Vector3(wx + 0.014 * float(d.x), y0, wz + 0.014 * float(d.y))
			var p2 := Vector3(wx + 0.014 * float(d.x), wy + 0.10, wz + 0.014 * float(d.y))
			var p3 := Vector3(wx - 0.014 * float(d.x), wy + 0.10, wz - 0.014 * float(d.y))
			_quad_ref(b, p0, p1, p2, p3, Vector3(wx + 1.0, y0, wz))
		if snd < 4:
			snd += 1
			var dr := Drip.new()
			dr.period = rng.randf_range(4.5, 8.5)
			dr.t0 = rng.randf() * dr.period
			dr.position = Vector3(wx, wy + 0.16, wz)
			var ap := AudioStreamPlayer3D.new()
			ap.stream = DropSnd
			ap.volume_db = -14.0
			ap.unit_size = 4.0
			ap.max_distance = 22.0
			dr.add_child(ap)
			dr.snd = ap
			lv.add_child(dr)
	_commit(lv, b, false)

## 滴水用的临时 ring（只要 rt / ty 两个数组）
static func _ring_stub() -> Dictionary:
	var rt: Array = []
	var ty: Array = []
	for i in range(NSEG + 1):
		var a := TAU * float(i) / float(NSEG)
		rt.append(_base_r(a))
		ty.append(_top_h(a))
	return {"rt": rt, "ty": ty}

class Drip extends Node3D:
	var period := 6.0
	var t0 := 0.0
	var _t := 0.0
	var snd: AudioStreamPlayer3D

	func _ready() -> void:
		_t = t0

	func _process(delta: float) -> void:
		_t += delta
		if _t >= period:
			_t = 0.0
			if snd != null:
				snd.play()

# =====================================================================================
# 灯光：12 盏低强度暖光
# =====================================================================================

static func _omni(lv, pos: Vector3, energy: float, rng_m: float, att: float) -> void:
	var l := OmniLight3D.new()
	l.light_color = Color(1.0, 0.72, 0.42)
	l.light_energy = energy
	l.omni_range = rng_m
	l.omni_attenuation = att
	l.position = pos
	l.shadow_enabled = false
	lv.add_child(l)
	lv.light_pts.append(pos)

static func _build_lights(lv, ring: Dictionary) -> void:
	var fy := _floor_h(FIRE.x, FIRE.z)
	# 1) 篝火
	_omni(lv, Vector3(FIRE.x, fy + 0.62, FIRE.z), 2.6, 9.0, 1.30)
	# 2) 主壁画前
	_omni(lv, Vector3(88.9, 2.75, 19.0), 1.9, 8.0, 1.10)
	# 3~9) 其余壁画前各一盏
	for p in PANELS:
		if str(p["kind"]) == "camp":
			continue
		var a := float(p["a"])
		var r := _base_r(a) - 1.65
		var pos := Vector3(CX + cos(a) * r, 2.35, CZ + sin(a) * r)
		_omni(lv, pos, 0.95, 5.6, 1.15)
	# 10) 洞口
	_omni(lv, Vector3(120.4, 1.45, PASS_Z), 1.0, 6.0, 1.10)
	# 11) 窄道中段
	_omni(lv, Vector3(127.2, 1.02, PASS_Z), 0.62, 4.6, 1.20)
	# 12) 出生小龛
	_omni(lv, Vector3(134.8, 1.45, PASS_Z), 0.70, 4.8, 1.15)

# =====================================================================================
# 可行走点（延迟一帧写入，避开通用细节系统）
# =====================================================================================

static func _walk_points() -> Array:
	var pts: Array = []
	var x := 121.2
	while x <= PASS_X1 - 0.4:
		pts.append(Vector3(x, 0.0, PASS_Z + _pass_bend(x)))
		x += 1.0
	var gx := CX - 20.0
	while gx <= CX + 20.0:
		var gz := CZ - 18.5
		while gz <= CZ + 18.5:
			var dx := gx - CX
			var dz := gz - CZ
			var rr := sqrt(dx * dx + dz * dz)
			var a := atan2(dz, dx)
			if rr < _base_r(a) - 1.45:
				if Vector2(gx - FIRE.x, gz - FIRE.z).length() > 1.25:
					pts.append(Vector3(gx, _floor_h(gx, gz), gz))
			gz += 2.0
		gx += 2.0
	for i in range(8):
		var a := TAU * float(i) / 8.0
		pts.append(Vector3(FIRE.x + cos(a) * 1.6, _floor_h(FIRE.x + cos(a) * 1.6,
			FIRE.z + sin(a) * 1.6), FIRE.z + sin(a) * 1.6))
	return pts

static func _seed_walk_later(lv, pts: Array) -> void:
	var w := WalkSeed.new()
	w.target = lv
	w.pts = pts
	lv.add_child(w)

class WalkSeed extends Node3D:
	var target: Node
	var pts: Array = []
	var _done := false

	func _process(_delta: float) -> void:
		if _done:
			return
		_done = true
		if is_instance_valid(target):
			target.walk_pts.clear()
			target.walk_pts.append_array(pts)
			target.set_meta("walk_points", target.walk_pts)
		queue_free()

# =====================================================================================
# 诊断
# =====================================================================================

static func _report(lv) -> void:
	var meshes := 0
	var lights := 0
	for c in lv.get_children():
		if c is MeshInstance3D:
			meshes += 1
		elif c is OmniLight3D:
			lights += 1
	print("[L52] meshes=", meshes, " lights=", lights)
