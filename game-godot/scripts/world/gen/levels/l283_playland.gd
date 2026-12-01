extends RefCounted
## Level 283 "PlayLand" 生成器。外观以 Wikidot 原页为准。
##
## 原页要点：各种室内游乐场拼成的巨型复合体，五个区域——
##   The Tubes       彩色塑料爬行管道，内壁有发光的白色窗户，会分叉、上下爬升
##   The Labyrinths  软包迷宫走廊，顶上封铁丝网
##   The Fortresses  软包城堡，最高约五十英尺（这里做成 16 米高的中庭 + 13 米塔楼）
##   The Pits        深不见底的海洋球池
##   The Lounges     最适宜的区域，有卡座、汉堡、薯条和饮料
##
## 空间布局（144m 见方）：
##   西北  The Tubes       低矮深蓝吊顶，半透明爬管、竖井、螺旋滑梯
##   北中  The Pits        40×40m 下沉球池，软包池壁，球面低于地面 1.15m
##   东北  The Fortresses  16m 高中庭，软包塔楼、城垛、吊桥、攀岩墙
##   中部  Plaza           钢柱 + 工字梁 + 矿棉板吊顶，头顶管道与彩旗
##   西南  Toddler Zone    第二个球池、软包积木、小滑梯、攀爬架
##   东南  The Labyrinths  软包迷宫 + 铁丝网 + 秋千/跷跷板/转盘
##   南侧  The Lounges     出生点，卡座、售货机、餐台、气球、FUN 门
##   东南角 Staff Only     混凝土后场，货架、纸箱、通往 Level 0 的木门
##
## 性能：球用 MultiMesh（8/4 低面数球），软包面板用 MultiMesh，
## 管道用 Blender 生成的模块化模型 + PropBatch。全层 mesh < 200，三角面 < 60 万。

const PropBatch := preload("res://scripts/world/prop_batch.gd")
const ModelsDB := preload("res://scripts/world/models.gd")

# =====================================================================================
# 常量与布局
# =====================================================================================

const W := 144.0
const H := 144.0
const WALL_H := 8.6          # 主结构墙高（休息区挑高后仍留 0.4m 结构板）
const FORT_H := 17.5         # 城堡中庭净高
const LOUNGE_TRUSS_Y := 8.02 # 休息区开放桁架下弦
const LOUNGE_SOFFIT_Y := 7.02 # 休息区周边灯槽吊顶
const PIT_X0 := 52.0
const PIT_X1 := 92.0
const PIT_Z0 := 8.0
const PIT_Z1 := 48.0
const PIT_DEPTH := 2.4
const PIT_BALL_Y := -1.15

const TOD_PIT_X0 := 6.0
const TOD_PIT_X1 := 20.0
const TOD_PIT_Z0 := 66.0
const TOD_PIT_Z1 := 80.0
const TOD_BALL_Y := -0.45

const LOU_PIT_X0 := 34.0
const LOU_PIT_X1 := 46.0
const LOU_PIT_Z0 := 108.0
const LOU_PIT_Z1 := 118.0
const LOU_BALL_Y := -0.38

## 材质缓存：同 key 只建一次。
static var _mats := {}
static var _rng: RandomNumberGenerator = null
## 迷宫墙与实心体的水平占位（Rect2：x, z, w, d），用来剔除落进墙里的 walk_pts。
static var _blockers: Array = []
## 程序化贴图缓存。
static var _tex_cache := {}

# =====================================================================================
# 入口
# =====================================================================================

static func build(lv) -> void:
	lv._init_grid_open()
	_rng = lv.rng
	_mats.clear()
	_blockers.clear()

	_floor(lv)
	_perimeter(lv)
	_partitions(lv)
	_ceilings(lv)
	_steel(lv)
	_wall_finish(lv)

	_ball_pit_main(lv)
	_ball_pit_small(lv, TOD_PIT_X0, TOD_PIT_X1, TOD_PIT_Z0, TOD_PIT_Z1, TOD_BALL_Y, 0.55)
	_ball_pit_small(lv, LOU_PIT_X0, LOU_PIT_X1, LOU_PIT_Z0, LOU_PIT_Z1, LOU_BALL_Y, 0.45)

	_tubes(lv)
	_fortress(lv)
	_labyrinth(lv)
	_lounge(lv)
	_toddler(lv)
	_service(lv)
	_plaza(lv)
	_decor(lv)

	_fill_walk_pts(lv)

	# 出生点：休息区中央偏西，面朝北面的 PLAY 门与广场。
	lv.spawn_cell = Vector3(48.0, 0.0, 122.0)
	lv.player_spawn = Vector3(48.0, 0.2, 122.0)
	lv.spawn_yaw = 0.0

	_stats(lv)

# =====================================================================================
# 材质 / 网格小工具
# =====================================================================================

static func _m(key: String, col: Color, rough := 0.5, emis := 0.0, metal := 0.0,
		alpha := 1.0, double_sided := false) -> StandardMaterial3D:
	var k := "m:" + key
	if _mats.has(k):
		return _mats[k]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if emis > 0.0:
		m.emission_enabled = true
		m.emission = col
		m.emission_energy_multiplier = emis
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color.a = alpha
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	elif double_sided:
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mats[k] = m
	return m

static func _pbr(lv, id: String, tile: float, tint: Color) -> Material:
	var k := "p:%s:%.2f:%s" % [id, tile, tint.to_html(false)]
	if _mats.has(k):
		return _mats[k]
	var m: Material = lv._pbr(id, tile, tint)
	_mats[k] = m
	return m

## 带顶点色的 PBR 材质（MultiMesh 每个实例一个颜色）。
static func _pbr_vc(lv, id: String, tile: float, tint: Color) -> Material:
	var k := "pvc:%s:%.2f:%s" % [id, tile, tint.to_html(false)]
	if _mats.has(k):
		return _mats[k]
	var base: StandardMaterial3D = lv._pbr(id, tile, tint)
	var m: StandardMaterial3D = base.duplicate()
	m.vertex_color_use_as_albedo = true
	_mats[k] = m
	return m

static func _add_visual(lv, b: Geom.Builder, shadow := true) -> MeshInstance3D:
	if b.is_empty():
		return null
	var mi: MeshInstance3D = b.build(b.mat)
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lv.add_child(mi)
	return mi

static func _add_solid(lv, b: Geom.Builder) -> void:
	if b.is_empty():
		return
	var mi: MeshInstance3D = b.build(b.mat)
	lv.add_child(mi)
	mi.add_child(Geom.add_collision(mi))

static func _solid_box(lv, a: Vector3, c: Vector3) -> void:
	var body := Geom.box_body(c - a)
	body.position = (a + c) * 0.5
	lv.add_child(body)

static func _block(x0: float, z0: float, x1: float, z1: float) -> void:
	_blockers.append(Rect2(minf(x0, x1), minf(z0, z1), absf(x1 - x0), absf(z1 - z0)))

## 任意朝向的长方体：按 box() 的顶点顺序展开，绕向后经 Basis 旋转仍是正面。
static func _obox(b: Geom.Builder, center: Vector3, size: Vector3, basis: Basis) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var p000 := center + basis * Vector3(-hx, -hy, -hz)
	var p100 := center + basis * Vector3(hx, -hy, -hz)
	var p010 := center + basis * Vector3(-hx, hy, -hz)
	var p110 := center + basis * Vector3(hx, hy, -hz)
	var p001 := center + basis * Vector3(-hx, -hy, hz)
	var p101 := center + basis * Vector3(hx, -hy, hz)
	var p011 := center + basis * Vector3(-hx, hy, hz)
	var p111 := center + basis * Vector3(hx, hy, hz)
	var nx := basis * Vector3.RIGHT
	var ny := basis * Vector3.UP
	var nz := basis * Vector3.BACK
	b.quad(p100, p101, p111, p110, nx)
	b.quad(p001, p000, p010, p011, -nx)
	b.quad(p010, p110, p111, p011, ny)
	b.quad(p001, p101, p100, p000, -ny)
	b.quad(p101, p001, p011, p111, nz)
	b.quad(p000, p100, p110, p010, -nz)

## 把圆柱侧面合并进 Builder（无端盖）。段数少一点，靠材质和光照出圆感。
static func _add_cyl(b: Geom.Builder, a: Vector3, c: Vector3, r: float, seg := 10) -> void:
	var d := c - a
	var L := d.length()
	if L < 0.01:
		return
	d = d / L
	var u := d.cross(Vector3.UP)
	if u.length() < 0.01:
		u = d.cross(Vector3.RIGHT)
	u = u.normalized()
	var v := d.cross(u).normalized()
	for i in range(seg):
		var a0 := TAU * float(i) / float(seg)
		var a1 := TAU * float(i + 1) / float(seg)
		var p0 := a + u * (cos(a0) * r) + v * (sin(a0) * r)
		var p1 := a + u * (cos(a1) * r) + v * (sin(a1) * r)
		var mid := (a0 + a1) * 0.5
		var n := (u * cos(mid) + v * sin(mid)).normalized()
		b.quad(p0, p1, p1 + d * L, p0 + d * L, n)

## 圆环（管口抱箍、栏杆装饰）。axis 是环的轴向。
static func _add_ring(b: Geom.Builder, center: Vector3, axis: Vector3, big_r: float,
		small_r: float, seg_major := 16, seg_minor := 6) -> void:
	var n := axis.normalized()
	var u := n.cross(Vector3.UP)
	if u.length() < 0.01:
		u = n.cross(Vector3.RIGHT)
	u = u.normalized()
	var v := n.cross(u).normalized()
	for i in range(seg_major):
		var a0 := TAU * float(i) / float(seg_major)
		var a1 := TAU * float(i + 1) / float(seg_major)
		for j in range(seg_minor):
			var b0 := TAU * float(j) / float(seg_minor)
			var b1 := TAU * float(j + 1) / float(seg_minor)
			var c0 := u * (cos(a0) * big_r) + v * (sin(a0) * big_r)
			var c1 := u * (cos(a1) * big_r) + v * (sin(a1) * big_r)
			var d0 := c0.normalized() * small_r
			var d1 := c1.normalized() * small_r
			var p00 := center + c0 + (u * cos(b0) + v * sin(b0)) * small_r
			var p01 := center + c0 + (u * cos(b1) + v * sin(b1)) * small_r
			var p10 := center + c1 + (u * cos(b0) + v * sin(b0)) * small_r
			var p11 := center + c1 + (u * cos(b1) + v * sin(b1)) * small_r
			var nrm := ((p00 - center - c0).normalized() + (p11 - center - c1).normalized()).normalized()
			b.quad(p00, p10, p11, p01, nrm)

## 圆角软包方块（单位尺寸 1×1×1，六个面都鼓）。用于墙裙、软包墩、软包积木。
## n 是每面细分；r 是圆角半径（0..0.5）；bulge 是面中心鼓出的量。
static func _cushion_mesh(n := 4, r := 0.26, bulge := 0.10) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := [
		[Vector3.RIGHT, Vector3.UP, Vector3.BACK],
		[Vector3.LEFT, Vector3.BACK, Vector3.UP],
		[Vector3.UP, Vector3.BACK, Vector3.RIGHT],
		[Vector3.DOWN, Vector3.RIGHT, Vector3.BACK],
		[Vector3.BACK, Vector3.RIGHT, Vector3.UP],
		[Vector3.FORWARD, Vector3.UP, Vector3.RIGHT],
	]
	for f in faces:
		var fn: Vector3 = f[0]
		var ft: Vector3 = f[1]
		var fb: Vector3 = f[2]
		var pts := []
		for i in range(n + 1):
			var row := []
			for j in range(n + 1):
				var u := -0.5 + float(i) / float(n)
				var v := -0.5 + float(j) / float(n)
				var p := fn * 0.5 + ft * u + fb * v
				var q := Vector3(
					clampf(p.x, -0.5 + r, 0.5 - r),
					clampf(p.y, -0.5 + r, 0.5 - r),
					clampf(p.z, -0.5 + r, 0.5 - r))
				var nrm := p - q
				if nrm.length() < 0.0001:
					nrm = fn
				nrm = nrm.normalized()
				var sp := q + nrm * r
				var b := bulge * (1.0 - pow(2.0 * u, 2.0)) * (1.0 - pow(2.0 * v, 2.0))
				sp += fn * b
				row.append([sp, Vector2(float(i) / float(n), float(j) / float(n))])
			pts.append(row)
		for i in range(n):
			for j in range(n):
				var a: Array = pts[i][j]
				var b2: Array = pts[i + 1][j]
				var c: Array = pts[i + 1][j + 1]
				var d: Array = pts[i][j + 1]
				var p0: Vector3 = a[0]
				var p1: Vector3 = b2[0]
				var p2: Vector3 = c[0]
				var p3: Vector3 = d[0]
				var cr := (p1 - p0).cross(p2 - p0)
				if cr.dot(fn) < 0.0:
					_tri(st, p0, p2, p1, a[1], c[1], b2[1])
					_tri(st, p0, p3, p2, a[1], d[1], c[1])
				else:
					_tri(st, p0, p1, p2, a[1], b2[1], c[1])
					_tri(st, p0, p2, p3, a[1], c[1], d[1])
	st.generate_normals()
	return st.commit()

static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3,
		ua: Vector2, ub: Vector2, uc: Vector2) -> void:
	st.set_uv(ua)
	st.add_vertex(a)
	st.set_uv(ub)
	st.add_vertex(b)
	st.set_uv(uc)
	st.add_vertex(c)

## 把一个网格铺成 MultiMesh。colors 为空表示不启用实例色。
static func _multimesh(lv, mesh: Mesh, xfs: Array, mat: Material,
		colors: Array = [], name := "") -> MultiMeshInstance3D:
	if xfs.is_empty():
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	if not colors.is_empty():
		mm.use_colors = true
	for i in range(xfs.size()):
		mm.set_instance_transform(i, xfs[i] as Transform3D)
		if not colors.is_empty():
			mm.set_instance_color(i, colors[i] as Color)
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	if mat != null:
		mmi.material_override = mat
	if name != "":
		mmi.name = name
	lv.add_child(mmi)
	return mmi

## 采样一条折线，返回等距点。
static func _sample_path(pts: Array, step: float) -> Array:
	var out: Array = []
	if pts.is_empty():
		return out
	out.append(pts[0])
	for i in range(pts.size() - 1):
		var a: Vector3 = pts[i]
		var b: Vector3 = pts[i + 1]
		var L := a.distance_to(b)
		var n := maxi(1, int(ceil(L / step)))
		for k in range(1, n + 1):
			out.append(a.lerp(b, float(k) / float(n)))
	return out

static func _basis_from_y(dir: Vector3) -> Basis:
	var y := dir.normalized()
	var x := y.cross(Vector3.UP)
	if x.length() < 0.01:
		x = Vector3.RIGHT
	x = x.normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y, z)

# =====================================================================================
# 程序化贴图：红黄橡胶地垫 + 海洋球表面
# =====================================================================================

static func _hash01(x: float, y: float) -> float:
	var v := sin(x * 127.1 + y * 311.7) * 43758.5453
	return v - floor(v)

static func _rubber_floor_mat() -> Material:
	if _mats.has("rubber_floor"):
		return _mats["rubber_floor"]
	var S := 512
	var cell := S / 4
	var albedo := Image.create(S, S, false, Image.FORMAT_RGB8)
	var normal := Image.create(S, S, false, Image.FORMAT_RGB8)
	var cols := [
		Color(0.78, 0.16, 0.13), Color(0.90, 0.68, 0.10),
		Color(0.14, 0.38, 0.62), Color(0.16, 0.50, 0.28),
	]
	var heights := PackedFloat32Array()
	heights.resize(S * S)
	for y in range(S):
		for x in range(S):
			var ci := int(x / cell)
			var cj := int(y / cell)
			var idx := (ci * 3 + cj * 5 + (ci ^ cj)) % 4
			var base: Color = cols[idx]
			var lx := x % cell
			var ly := y % cell
			var seam := lx < 3 or ly < 3
			var bevel := lx < 6 or ly < 6
			var n := _hash01(float(x) * 0.37, float(y) * 0.41)
			var stain := 0.90 + 0.14 * n
			var c := base * stain
			if bevel and not seam:
				c = c * 1.10
			if seam:
				c = Color(0.08, 0.075, 0.07)
			# 大块脏污：低频正弦斑
			var smudge := sin(float(x) * 0.021 + float(y) * 0.017) * sin(float(y) * 0.013)
			if smudge > 0.35:
				c = c * 0.82
			albedo.set_pixel(x, y, Color(clampf(c.r, 0.0, 1.0), clampf(c.g, 0.0, 1.0), clampf(c.b, 0.0, 1.0)))
			var h := 0.62
			if seam:
				h = 0.0
			elif bevel:
				h = 0.72
			h += n * 0.06
			heights[y * S + x] = h
	# 高度场 -> 法线
	for y in range(S):
		for x in range(S):
			var xm := maxi(0, x - 1)
			var xp := mini(S - 1, x + 1)
			var ym := maxi(0, y - 1)
			var yp := mini(S - 1, y + 1)
			var dx := heights[y * S + xp] - heights[y * S + xm]
			var dy := heights[yp * S + x] - heights[ym * S + x]
			var nv := Vector3(-dx * 2.2, -dy * 2.2, 1.0).normalized()
			normal.set_pixel(x, y, Color(nv.x * 0.5 + 0.5, nv.y * 0.5 + 0.5, nv.z * 0.5 + 0.5))
	albedo.generate_mipmaps()
	normal.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(albedo)
	m.normal_enabled = true
	m.normal_texture = ImageTexture.create_from_image(normal)
	m.normal_scale = 0.8
	m.roughness = 0.86
	m.metallic = 0.0
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_mats["rubber_floor"] = m
	return m

static func _ball_mat() -> Material:
	if _mats.has("ball_sea_mat"):
		return _mats["ball_sea_mat"]
	var S := 512
	var N := 24
	var cell := float(S) / float(N)
	var albedo := Image.create(S, S, false, Image.FORMAT_RGB8)
	var normal := Image.create(S, S, false, Image.FORMAT_RGB8)
	albedo.fill(Color(0.045, 0.045, 0.06))
	normal.fill(Color(0.5, 0.5, 1.0))
	var palette := [
		Color(0.86, 0.12, 0.11), Color(0.96, 0.76, 0.10), Color(0.10, 0.32, 0.78),
		Color(0.10, 0.62, 0.28), Color(0.92, 0.92, 0.90), Color(0.94, 0.48, 0.10),
		Color(0.55, 0.18, 0.68),
	]
	var balls := []
	for j in range(N):
		for i in range(N):
			var cx := (float(i) + 0.5) * cell + _rng.randf_range(-cell * 0.10, cell * 0.10)
			var cy := (float(j) + 0.5) * cell + _rng.randf_range(-cell * 0.10, cell * 0.10)
			var r := cell * _rng.randf_range(0.48, 0.56)
			var c: Color = palette[_rng.randi() % palette.size()]
			balls.append([cx, cy, r, c])
	for b in balls:
		var cx: float = b[0]
		var cy: float = b[1]
		var r: float = b[2]
		var col: Color = b[3]
		var x0 := maxi(0, int(cx - r) - 1)
		var x1 := mini(S - 1, int(cx + r) + 1)
		var y0 := maxi(0, int(cy - r) - 1)
		var y1 := mini(S - 1, int(cy + r) + 1)
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				var dx := (float(x) - cx) / r
				var dy := (float(y) - cy) / r
				var d2 := dx * dx + dy * dy
				if d2 > 1.0:
					continue
				var nz := sqrt(maxf(0.0, 1.0 - d2))
				var shade := 0.40 + 0.60 * nz
				var hx := dx + 0.35
				var hy := dy + 0.35
				var spec := pow(maxf(0.0, 1.0 - sqrt(hx * hx + hy * hy)), 7.0) * 0.55
				var c2 := col * (shade + spec)
				# 球与球之间的暗缝
				if d2 > 0.82:
					c2 = c2 * 0.55
				albedo.set_pixel(x, y, Color(clampf(c2.r, 0.0, 1.0), clampf(c2.g, 0.0, 1.0), clampf(c2.b, 0.0, 1.0)))
				var nv := Vector3(dx, dy, nz).normalized()
				normal.set_pixel(x, y, Color(nv.x * 0.5 + 0.5, nv.y * 0.5 + 0.5, nv.z * 0.5 + 0.5))
	albedo.generate_mipmaps()
	normal.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(albedo)
	m.normal_enabled = true
	m.normal_texture = ImageTexture.create_from_image(normal)
	m.normal_scale = 1.1
	m.roughness = 0.34
	m.metallic = 0.0
	m.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_mats["ball_sea_mat"] = m
	return m

# =====================================================================================
# 地面 / 外墙 / 隔墙
# =====================================================================================

static func _floor(lv) -> void:
	var fm := _rubber_floor_mat()
	var b := Geom.Builder.new()
	b.mat = fm
	b.uv_scale = 1.0 / 8.0
	# 绕开主球池的洞口
	b.box(Vector3(-1.0, -0.6, -1.0), Vector3(W + 1.0, 0.0, PIT_Z0))
	# 南半区：绕开幼儿区与休息区的两个小球池洞口
	b.box(Vector3(-1.0, -0.6, PIT_Z1), Vector3(W + 1.0, 0.0, TOD_PIT_Z0))
	b.box(Vector3(-1.0, -0.6, TOD_PIT_Z0), Vector3(TOD_PIT_X0, 0.0, TOD_PIT_Z1))
	b.box(Vector3(TOD_PIT_X1, -0.6, TOD_PIT_Z0), Vector3(W + 1.0, 0.0, TOD_PIT_Z1))
	b.box(Vector3(-1.0, -0.6, TOD_PIT_Z1), Vector3(W + 1.0, 0.0, LOU_PIT_Z0))
	b.box(Vector3(-1.0, -0.6, LOU_PIT_Z0), Vector3(LOU_PIT_X0, 0.0, LOU_PIT_Z1))
	b.box(Vector3(LOU_PIT_X1, -0.6, LOU_PIT_Z0), Vector3(W + 1.0, 0.0, LOU_PIT_Z1))
	b.box(Vector3(-1.0, -0.6, LOU_PIT_Z1), Vector3(W + 1.0, 0.0, H + 1.0))
	b.box(Vector3(-1.0, -0.6, PIT_Z0), Vector3(PIT_X0, 0.0, PIT_Z1))
	b.box(Vector3(PIT_X1, -0.6, PIT_Z0), Vector3(W + 1.0, 0.0, PIT_Z1))
	_add_visual(lv, b)
	_solid_box(lv, Vector3(-1.0, -0.6, -1.0), Vector3(W + 1.0, 0.0, PIT_Z0))
	_solid_box(lv, Vector3(-1.0, -0.6, PIT_Z1), Vector3(W + 1.0, 0.0, TOD_PIT_Z0))
	_solid_box(lv, Vector3(-1.0, -0.6, TOD_PIT_Z0), Vector3(TOD_PIT_X0, 0.0, TOD_PIT_Z1))
	_solid_box(lv, Vector3(TOD_PIT_X1, -0.6, TOD_PIT_Z0), Vector3(W + 1.0, 0.0, TOD_PIT_Z1))
	_solid_box(lv, Vector3(-1.0, -0.6, TOD_PIT_Z1), Vector3(W + 1.0, 0.0, LOU_PIT_Z0))
	_solid_box(lv, Vector3(-1.0, -0.6, LOU_PIT_Z0), Vector3(LOU_PIT_X0, 0.0, LOU_PIT_Z1))
	_solid_box(lv, Vector3(LOU_PIT_X1, -0.6, LOU_PIT_Z0), Vector3(W + 1.0, 0.0, LOU_PIT_Z1))
	_solid_box(lv, Vector3(-1.0, -0.6, LOU_PIT_Z1), Vector3(W + 1.0, 0.0, H + 1.0))
	_solid_box(lv, Vector3(-1.0, -0.6, PIT_Z0), Vector3(PIT_X0, 0.0, PIT_Z1))
	_solid_box(lv, Vector3(PIT_X1, -0.6, PIT_Z0), Vector3(W + 1.0, 0.0, PIT_Z1))

	# 管道区：蓝色橡胶地垫，压在红黄垫子上面
	var tb := Geom.Builder.new()
	tb.mat = _pbr(lv, "rubber_tiles", 2.0, Color(0.18, 0.34, 0.58))
	tb.box(Vector3(0.0, 0.0, 0.0), Vector3(44.0, 0.015, 58.0))
	_add_visual(lv, tb, false)

	# 幼儿区：更亮的软垫，绕开幼儿球池
	var kb := Geom.Builder.new()
	kb.mat = _pbr(lv, "rubber_tiles", 2.0, Color(0.62, 0.36, 0.30))
	kb.box(Vector3(0.0, 0.0, 58.0), Vector3(44.0, 0.018, TOD_PIT_Z0))
	kb.box(Vector3(0.0, 0.0, TOD_PIT_Z1), Vector3(44.0, 0.018, 106.0))
	kb.box(Vector3(0.0, 0.0, TOD_PIT_Z0), Vector3(TOD_PIT_X0, 0.018, TOD_PIT_Z1))
	kb.box(Vector3(TOD_PIT_X1, 0.0, TOD_PIT_Z0), Vector3(44.0, 0.018, TOD_PIT_Z1))
	_add_visual(lv, kb, false)

	# 迷宫：暗红色橡胶地垫
	var mb := Geom.Builder.new()
	mb.mat = _pbr(lv, "rubber_tiles", 2.0, Color(0.50, 0.16, 0.14))
	mb.box(Vector3(96.0, 0.0, 58.0), Vector3(144.0, 0.016, 106.0))
	_add_visual(lv, mb, false)

	# 休息区：暖木色胶地板，绕开休息区球池
	var lb := Geom.Builder.new()
	lb.mat = _pbr(lv, "oak_wood_planks", 1.6, Color(0.64, 0.46, 0.30))
	lb.box(Vector3(0.0, 0.0, 106.0), Vector3(96.0, 0.014, LOU_PIT_Z0))
	lb.box(Vector3(0.0, 0.0, LOU_PIT_Z1), Vector3(96.0, 0.014, 144.0))
	lb.box(Vector3(0.0, 0.0, LOU_PIT_Z0), Vector3(LOU_PIT_X0, 0.014, LOU_PIT_Z1))
	lb.box(Vector3(LOU_PIT_X1, 0.0, LOU_PIT_Z0), Vector3(96.0, 0.014, LOU_PIT_Z1))
	_add_visual(lv, lb, false)

	# 后场：水泥
	var sb := Geom.Builder.new()
	sb.mat = _pbr(lv, "brushed_concrete_04", 2.0, Color(0.44, 0.43, 0.41))
	sb.box(Vector3(96.0, 0.0, 106.0), Vector3(144.0, 0.012, 144.0))
	_add_visual(lv, sb, false)

static func _perimeter(lv) -> void:
	var wm := _pbr(lv, "beige_wall_001", 2.4, Color(0.96, 0.90, 0.78))
	var b := Geom.Builder.new()
	b.mat = wm
	# 北墙：城堡段加高到 FORT_H
	b.box(Vector3(-1.0, 0.0, -1.0), Vector3(96.0, WALL_H, 0.0), 4 | 16 | 32)
	b.box(Vector3(96.0, 0.0, -1.0), Vector3(W + 1.0, FORT_H, 0.0), 4 | 16 | 32)
	# 东墙
	b.box(Vector3(W, 0.0, -1.0), Vector3(W + 1.0, FORT_H, 58.0), 4 | 16 | 32)
	b.box(Vector3(W, 0.0, 58.0), Vector3(W + 1.0, WALL_H, H + 1.0), 4 | 16 | 32)
	# 南墙
	b.box(Vector3(-1.0, 0.0, H), Vector3(W + 1.0, WALL_H, H + 1.0), 4 | 16 | 32)
	# 西墙
	b.box(Vector3(-1.0, 0.0, -1.0), Vector3(0.0, WALL_H, H + 1.0), 4 | 16 | 32)
	_add_solid(lv, b)

static func _partitions(lv) -> void:
	var wm := _pbr(lv, "beige_wall_001", 2.4, Color(0.96, 0.90, 0.78))
	var b := Geom.Builder.new()
	b.mat = wm
	var t := 0.4

	# ---- 管道区 / 球池平台：x=44，大洞口 z 26..34 ----
	b.box(Vector3(44.0 - t * 0.5, 0.0, 0.0), Vector3(44.0 + t * 0.5, WALL_H, 26.0), 4 | 16 | 32)
	b.box(Vector3(44.0 - t * 0.5, 0.0, 34.0), Vector3(44.0 + t * 0.5, WALL_H, 58.0), 4 | 16 | 32)
	b.box(Vector3(44.0 - t * 0.5, 4.6, 26.0), Vector3(44.0 + t * 0.5, WALL_H, 34.0), 4 | 16 | 32)
	_block(43.6, 0.0, 44.4, 26.0)
	_block(43.6, 34.0, 44.4, 58.0)

	# ---- 幼儿区 / 广场：x=44，洞口 z 72..88 ----
	b.box(Vector3(44.0 - t * 0.5, 0.0, 58.0), Vector3(44.0 + t * 0.5, WALL_H, 72.0), 4 | 16 | 32)
	b.box(Vector3(44.0 - t * 0.5, 0.0, 88.0), Vector3(44.0 + t * 0.5, WALL_H, 106.0), 4 | 16 | 32)
	b.box(Vector3(44.0 - t * 0.5, 4.4, 72.0), Vector3(44.0 + t * 0.5, WALL_H, 88.0), 4 | 16 | 32)
	_block(43.6, 58.0, 44.4, 72.0)
	_block(43.6, 88.0, 44.4, 106.0)

	# ---- 管道区 / 幼儿区：z=58，洞口 x 18..26 ----
	b.box(Vector3(0.0, 0.0, 58.0 - t * 0.5), Vector3(18.0, WALL_H, 58.0 + t * 0.5), 4 | 16 | 32)
	b.box(Vector3(26.0, 0.0, 58.0 - t * 0.5), Vector3(44.0, WALL_H, 58.0 + t * 0.5), 4 | 16 | 32)
	b.box(Vector3(18.0, 4.2, 58.0 - t * 0.5), Vector3(26.0, WALL_H, 58.0 + t * 0.5), 4 | 16 | 32)
	_block(0.0, 57.6, 18.0, 58.4)
	_block(26.0, 57.6, 44.0, 58.4)

	# ---- 广场 / 休息区：z=106，大洞口 x 56..76 ----
	b.box(Vector3(0.0, 0.0, 106.0 - t * 0.5), Vector3(56.0, WALL_H, 106.0 + t * 0.5), 4 | 16 | 32)
	b.box(Vector3(76.0, 0.0, 106.0 - t * 0.5), Vector3(96.0, WALL_H, 106.0 + t * 0.5), 4 | 16 | 32)
	b.box(Vector3(56.0, 5.4, 106.0 - t * 0.5), Vector3(76.0, WALL_H, 106.0 + t * 0.5), 4 | 16 | 32)
	_block(0.0, 105.6, 56.0, 106.4)
	_block(76.0, 105.6, 96.0, 106.4)

	# ---- 迷宫 / 后场：z=106，x 96..144，整墙 ----
	b.box(Vector3(96.0, 0.0, 106.0 - t * 0.5), Vector3(144.0, WALL_H, 106.0 + t * 0.5), 4 | 16 | 32)
	_block(96.0, 105.6, 144.0, 106.4)

	# ---- 广场 / 迷宫：x=96，洞口 z 76..82 ----
	b.box(Vector3(96.0 - t * 0.5, 0.0, 58.0), Vector3(96.0 + t * 0.5, WALL_H, 76.0), 4 | 16 | 32)
	b.box(Vector3(96.0 - t * 0.5, 0.0, 82.0), Vector3(96.0 + t * 0.5, WALL_H, 106.0), 4 | 16 | 32)
	b.box(Vector3(96.0 - t * 0.5, 4.4, 76.0), Vector3(96.0 + t * 0.5, WALL_H, 82.0), 4 | 16 | 32)
	_block(95.6, 58.0, 96.4, 76.0)
	_block(95.6, 82.0, 96.4, 106.0)

	# ---- 休息区 / 后场：x=96，门洞 z 120..121.6 ----
	b.box(Vector3(96.0 - t * 0.5, 0.0, 106.0), Vector3(96.0 + t * 0.5, WALL_H, 120.0), 4 | 16 | 32)
	b.box(Vector3(96.0 - t * 0.5, 0.0, 121.6), Vector3(96.0 + t * 0.5, WALL_H, 144.0), 4 | 16 | 32)
	b.box(Vector3(96.0 - t * 0.5, 2.2, 120.0), Vector3(96.0 + t * 0.5, WALL_H, 121.6), 4 | 16 | 32)
	_block(95.6, 106.0, 96.4, 120.0)
	_block(95.6, 121.6, 96.4, 144.0)

	# ---- 球池平台 / 城堡：x=96，城门 z 30.8..37.2，侧门 z 50..52 ----
	b.box(Vector3(96.0 - t * 0.5, 0.0, 0.0), Vector3(96.0 + t * 0.5, FORT_H, 30.8), 4 | 16 | 32)
	b.box(Vector3(96.0 - t * 0.5, 0.0, 37.2), Vector3(96.0 + t * 0.5, FORT_H, 50.0), 4 | 16 | 32)
	b.box(Vector3(96.0 - t * 0.5, 0.0, 52.0), Vector3(96.0 + t * 0.5, FORT_H, 58.0), 4 | 16 | 32)
	b.box(Vector3(96.0 - t * 0.5, 3.3, 30.8), Vector3(96.0 + t * 0.5, FORT_H, 37.2), 4 | 16 | 32)
	b.box(Vector3(96.0 - t * 0.5, 2.4, 50.0), Vector3(96.0 + t * 0.5, FORT_H, 52.0), 4 | 16 | 32)
	_block(95.6, 0.0, 96.4, 30.8)
	_block(95.6, 37.2, 96.4, 50.0)
	_block(95.6, 52.0, 96.4, 58.0)

	# ---- 城堡 / 迷宫：z=58，x 96..144，小门 x 132..134 ----
	b.box(Vector3(96.0, 0.0, 58.0 - t * 0.5), Vector3(132.0, FORT_H, 58.0 + t * 0.5), 4 | 16 | 32)
	b.box(Vector3(134.0, 0.0, 58.0 - t * 0.5), Vector3(144.0, FORT_H, 58.0 + t * 0.5), 4 | 16 | 32)
	b.box(Vector3(132.0, 2.4, 58.0 - t * 0.5), Vector3(134.0, FORT_H, 58.0 + t * 0.5), 4 | 16 | 32)
	_block(96.0, 57.6, 132.0, 58.4)
	_block(134.0, 57.6, 144.0, 58.4)

	_add_solid(lv, b)

# =====================================================================================
# 吊顶：结构板 + 矿棉板 + 工字梁 + 静压箱管线
# =====================================================================================

static func _ceilings(lv) -> void:
	# 结构板（深灰混凝土），城堡中庭单独抬高
	var sb := Geom.Builder.new()
	sb.mat = _pbr(lv, "brushed_concrete_04", 3.0, Color(0.36, 0.36, 0.35))
	sb.box(Vector3(-1.0, WALL_H, -1.0), Vector3(96.0, WALL_H + 0.4, H + 1.0), 8 | 4)
	sb.box(Vector3(96.0, WALL_H, 58.0), Vector3(W + 1.0, WALL_H + 0.4, H + 1.0), 8 | 4)
	_add_visual(lv, sb, false)

	# 城堡中庭顶：深色金属板 + 桁架
	var fb := Geom.Builder.new()
	fb.mat = _pbr(lv, "metal_plate", 3.0, Color(0.30, 0.31, 0.33))
	fb.box(Vector3(96.0, FORT_H, 0.0), Vector3(W + 1.0, FORT_H + 0.4, 58.0), 8 | 4)
	_add_visual(lv, fb, false)

	# 中庭钢桁架
	var tb := Geom.Builder.new()
	tb.mat = _pbr(lv, "metal_plate", 2.0, Color(0.42, 0.43, 0.45))
	for z in [8.0, 16.0, 24.0, 32.0, 40.0, 48.0, 56.0]:
		_ibeam_x(tb, 97.0, 143.0, z, 16.85, 0.42, 0.34)
	for x in [104.0, 112.0, 120.0, 128.0, 136.0]:
		_ibeam_z(tb, x, 1.0, 57.0, 16.85, 0.42, 0.34)
	_add_visual(lv, tb, false)

	# 广场/球池的矿棉板吊顶：2.4m 一块，随机缺 10 块
	var tile_mats := [
		_pbr(lv, "ceiling_interior", 2.4, Color(0.92, 0.88, 0.78)),
		_pbr(lv, "ceiling_interior", 2.4, Color(0.86, 0.82, 0.72)),
		_pbr(lv, "ceiling_interior", 2.4, Color(0.78, 0.75, 0.68)),
		_pbr(lv, "ceiling_interior", 2.4, Color(0.90, 0.84, 0.70)),
	]
	var builders := []
	for i in range(tile_mats.size()):
		var tb2 := Geom.Builder.new()
		tb2.mat = tile_mats[i]
		tb2.uv_scale = 1.0 / 2.4
		builders.append(tb2)
	var holes := {}
	var hole_cells := [
		Vector2i(9, 24), Vector2i(10, 24), Vector2i(9, 25),
		Vector2i(15, 28), Vector2i(16, 28),
		Vector2i(7, 36), Vector2i(8, 36), Vector2i(8, 37),
		Vector2i(17, 20), Vector2i(18, 21),
	]
	for hc in hole_cells:
		holes[hc] = true
	var gx := 44.0
	while gx < 96.0 - 0.01:
		var gz := 0.0
		while gz < 106.0 - 0.01:
			var ci := int(round((gx - 44.0) / 2.4))
			var cj := int(round(gz / 2.4))
			if not holes.has(Vector2i(ci, cj)):
				var ti := (ci * 7 + cj * 13) % builders.size()
				var tb3: Geom.Builder = builders[ti]
				tb3.box(Vector3(gx + 0.02, 5.75, gz + 0.02),
					Vector3(minf(gx + 2.4, 96.0) - 0.02, 5.79, minf(gz + 2.4, 106.0) - 0.02))
			gz += 2.4
		gx += 2.4
	for b in builders:
		_add_visual(lv, b, false)

	# T 型龙骨
	var gb := Geom.Builder.new()
	gb.mat = _m("tbar", Color(0.80, 0.80, 0.76), 0.5, 0.0, 0.2)
	var x := 44.0
	while x <= 96.0 + 0.01:
		gb.box(Vector3(x - 0.025, 5.72, 0.0), Vector3(x + 0.025, 5.75, 106.0))
		x += 2.4
	var z := 0.0
	while z <= 106.0 + 0.01:
		gb.box(Vector3(44.0, 5.72, z - 0.025), Vector3(96.0, 5.75, z + 0.025))
		z += 2.4
	_add_visual(lv, gb, false)

	# 缺板处露出的静压箱管线
	var pb := Geom.Builder.new()
	pb.mat = _pbr(lv, "metal_plate", 2.0, Color(0.48, 0.49, 0.50))
	for hc2 in hole_cells:
		var hx := 44.0 + (float(hc2.x) + 0.5) * 2.4
		var hz := (float(hc2.y) + 0.5) * 2.4
		_add_cyl(pb, Vector3(hx - 1.4, 6.25, hz - 0.5), Vector3(hx + 1.4, 6.25, hz - 0.5), 0.16, 8)
		_add_cyl(pb, Vector3(hx - 1.4, 6.05, hz + 0.45), Vector3(hx + 1.4, 6.05, hz + 0.45), 0.11, 8)
		pb.box(Vector3(hx - 1.2, 6.30, hz + 0.65), Vector3(hx + 1.2, 6.50, hz + 1.05))
	_add_visual(lv, pb, false)

	# 各分区低吊顶
	_zone_ceiling(lv, 0.0, 0.0, 44.0, 58.0, 4.30,
		_pbr(lv, "metal_plate", 2.0, Color(0.13, 0.18, 0.30)))
	_zone_ceiling(lv, 0.0, 58.0, 44.0, 106.0, 4.80,
		_pbr(lv, "ceiling_interior", 2.4, Color(0.94, 0.88, 0.74)))
	_zone_ceiling(lv, 96.0, 58.0, 144.0, 106.0, 4.40,
		_pbr(lv, "metal_plate", 2.0, Color(0.12, 0.24, 0.16)))
	_zone_ceiling(lv, 96.0, 106.0, 144.0, 144.0, 3.20,
		_pbr(lv, "brushed_concrete_04", 2.0, Color(0.40, 0.39, 0.37)))
	# 休息区：挑高开放桁架顶 + 周边灯槽
	_lounge_ceiling(lv)

static func _zone_ceiling(lv, x0: float, z0: float, x1: float, z1: float, y: float, mat: Material) -> void:
	var b := Geom.Builder.new()
	b.mat = mat
	b.box(Vector3(x0, y, z0), Vector3(x1, y + 0.04, z1), 8)
	_add_visual(lv, b, false)

## 休息区挑高顶：周边低吊顶灯槽 + 开放钢桁架 + 矿棉板 + 静压箱管线。
static func _lounge_ceiling(lv) -> void:
	var y0: float = LOUNGE_SOFFIT_Y
	var soffit := Geom.Builder.new()
	soffit.mat = _pbr(lv, "ceiling_interior", 2.4, Color(0.90, 0.84, 0.72))
	soffit.box(Vector3(0.0, y0, 106.0), Vector3(96.0, y0 + 0.14, 109.5), 8)
	soffit.box(Vector3(0.0, y0, 140.5), Vector3(96.0, y0 + 0.14, 144.0), 8)
	soffit.box(Vector3(0.0, y0, 109.5), Vector3(3.5, y0 + 0.14, 140.5), 8)
	soffit.box(Vector3(92.5, y0, 109.5), Vector3(96.0, y0 + 0.14, 140.5), 8)
	_add_visual(lv, soffit, false)

	# 灯槽：内缘一圈暖白自发光条
	var cove := Geom.Builder.new()
	cove.mat = _m("lounge_cove", Color(1.0, 0.86, 0.62), 0.35, 1.15)
	var y1: float = y0 - 0.06
	cove.box(Vector3(0.0, y1, 109.45), Vector3(96.0, y1 + 0.05, 109.62))
	cove.box(Vector3(0.0, y1, 140.38), Vector3(96.0, y1 + 0.05, 140.55))
	cove.box(Vector3(3.43, y1, 109.62), Vector3(3.60, y1 + 0.05, 140.38))
	cove.box(Vector3(92.40, y1, 109.62), Vector3(92.57, y1 + 0.05, 140.38))
	_add_visual(lv, cove, false)

	# 开放钢桁架 + 浅色顶板，桁架在亮顶下形成剪影
	var deck := Geom.Builder.new()
	deck.mat = _pbr(lv, "ceiling_interior", 2.4, Color(1.0, 0.97, 0.90))
	deck.uv_scale = 1.0 / 2.4
	deck.box(Vector3(0.0, 8.54, 106.0), Vector3(96.0, 8.56, 144.0), 8)
	_add_visual(lv, deck, false)

	var tr := Geom.Builder.new()
	tr.mat = _m("lounge_truss", Color(0.56, 0.58, 0.61), 0.45, 0.0, 0.15)
	for z in [110.0, 118.0, 126.0, 134.0, 142.0]:
		_ibeam_x(tr, 0.0, 96.0, z, LOUNGE_TRUSS_Y, 0.44, 0.38)
	for x in [8.0, 24.0, 40.0, 56.0, 72.0, 88.0]:
		_ibeam_z(tr, x, 106.0, 144.0, LOUNGE_TRUSS_Y + 0.02, 0.38, 0.32)
	_add_visual(lv, tr, false)

	# 桁架下局部矿棉板
	var panels := Geom.Builder.new()
	panels.mat = _pbr(lv, "ceiling_interior", 2.4, Color(1.0, 0.98, 0.92))
	panels.uv_scale = 1.0 / 2.4
	var px := [10.0, 26.0, 42.0, 58.0, 74.0, 88.0]
	for x in px:
		panels.box(Vector3(x - 1.2, 7.88, 112.4), Vector3(x + 1.2, 7.93, 113.6), 8)
		panels.box(Vector3(x - 1.2, 7.88, 136.4), Vector3(x + 1.2, 7.93, 137.6), 8)
	_add_visual(lv, panels, false)

	var rods := Geom.Builder.new()
	rods.mat = _m("panel_rod", Color(0.55, 0.55, 0.54), 0.5, 0.0, 0.4)
	for x in px:
		for z in [113.0, 137.0]:
			_add_cyl(rods, Vector3(x - 0.9, 7.93, z), Vector3(x - 0.9, LOUNGE_TRUSS_Y, z), 0.015, 4)
			_add_cyl(rods, Vector3(x + 0.9, 7.93, z), Vector3(x + 0.9, LOUNGE_TRUSS_Y, z), 0.015, 4)
	_add_visual(lv, rods, false)

	# 静压箱圆管 + 法兰 + 吊杆
	var ducts := Geom.Builder.new()
	ducts.mat = _pbr(lv, "metal_plate", 2.0, Color(0.52, 0.53, 0.54))
	for z in [114.5, 121.5, 138.0]:
		_add_cyl(ducts, Vector3(4.0, 7.55, z), Vector3(92.0, 7.55, z), 0.18, 8)
		var fx := 8.0
		while fx < 92.0:
			_add_cyl(ducts, Vector3(fx, 7.55, z), Vector3(fx + 0.10, 7.55, z), 0.23, 8)
			fx += 10.0
		fx = 6.0
		while fx < 92.0:
			_add_cyl(ducts, Vector3(fx, 7.73, z), Vector3(fx, WALL_H, z), 0.02, 4)
			fx += 10.0
	_add_visual(lv, ducts, false)

	# 沿 Z 的矩形风管
	var duct2 := Geom.Builder.new()
	duct2.mat = _pbr(lv, "metal_plate", 2.0, Color(0.50, 0.51, 0.52))
	duct2.box(Vector3(87.5, 7.42, 106.0), Vector3(88.3, 7.86, 144.0))
	var hz := 110.0
	while hz < 144.0:
		duct2.box(Vector3(87.3, 7.86, hz - 0.04), Vector3(88.5, WALL_H, hz + 0.04))
		hz += 8.0
	_add_visual(lv, duct2, false)

	# 高位暖白灯盘（压在桁架之间，控制自发光不过曝）
	var lp := Geom.Builder.new()
	lp.mat = _m("lounge_light_panel", Color(1.0, 0.91, 0.76), 0.35, 0.45)
	var lamps := [
		Vector3(16.0, 8.36, 114.0), Vector3(40.0, 8.36, 114.0),
		Vector3(64.0, 8.36, 114.0), Vector3(88.0, 8.36, 114.0),
		Vector3(28.0, 8.36, 130.0), Vector3(52.0, 8.36, 130.0),
		Vector3(76.0, 8.36, 130.0),
	]
	for p in lamps:
		var q: Vector3 = p
		lp.box(q - Vector3(0.9, 0.04, 0.45), q + Vector3(0.9, 0.04, 0.45))
	_add_visual(lv, lp, false)

# =====================================================================================
# 钢结构：工字梁 / 钢柱 / 防撞软包
# =====================================================================================

static func _ibeam_x(b: Geom.Builder, x0: float, x1: float, z: float, y: float,
		depth: float, width: float) -> void:
	# 下翼缘、腹板、上翼缘
	b.box(Vector3(x0, y, z - width * 0.5), Vector3(x1, y + 0.04, z + width * 0.5))
	b.box(Vector3(x0, y + 0.04, z - 0.015), Vector3(x1, y + depth - 0.04, z + 0.015))
	b.box(Vector3(x0, y + depth - 0.04, z - width * 0.5), Vector3(x1, y + depth, z + width * 0.5))
	# 加劲肋
	var px := x0 + 3.0
	while px < x1:
		b.box(Vector3(px - 0.015, y + 0.04, z - width * 0.36), Vector3(px + 0.015, y + depth - 0.04, z + width * 0.36))
		px += 6.0

static func _ibeam_z(b: Geom.Builder, x: float, z0: float, z1: float, y: float,
		depth: float, width: float) -> void:
	b.box(Vector3(x - width * 0.5, y, z0), Vector3(x + width * 0.5, y + 0.04, z1))
	b.box(Vector3(x - 0.015, y + 0.04, z0), Vector3(x + 0.015, y + depth - 0.04, z1))
	b.box(Vector3(x - width * 0.5, y + depth - 0.04, z0), Vector3(x + width * 0.5, y + depth, z1))
	var pz := z0 + 3.0
	while pz < z1:
		b.box(Vector3(x - width * 0.36, y + 0.04, pz - 0.015), Vector3(x + width * 0.36, y + depth - 0.04, pz + 0.015))
		pz += 6.0

static func _steel(lv) -> void:
	var b := Geom.Builder.new()
	b.mat = _pbr(lv, "metal_plate", 2.0, Color(0.46, 0.47, 0.49))
	# 主梁沿 X，间距 8m
	for z in [8.0, 16.0, 24.0, 32.0, 40.0, 48.0, 56.0, 64.0, 72.0, 80.0, 88.0, 96.0, 104.0]:
		_ibeam_x(b, 44.0, 96.0, z, 5.12, 0.42, 0.34)
	# 次梁沿 Z
	for x in [48.0, 56.0, 64.0, 72.0, 80.0, 88.0]:
		_ibeam_z(b, x, 0.0, 106.0, 5.16, 0.36, 0.28)
	_add_visual(lv, b)

	# 钢柱（I 形柱 + 柱脚板 + 螺栓）
	var cb := Geom.Builder.new()
	cb.mat = _pbr(lv, "metal_plate", 1.5, Color(0.40, 0.41, 0.43))
	var cols := [
		Vector3(48.0, 0.0, 56.0), Vector3(72.0, 0.0, 56.0), Vector3(88.0, 0.0, 56.0),
		Vector3(48.0, 0.0, 72.0), Vector3(88.0, 0.0, 72.0),
		Vector3(48.0, 0.0, 88.0), Vector3(72.0, 0.0, 88.0), Vector3(88.0, 0.0, 88.0),
		Vector3(48.0, 0.0, 104.0), Vector3(72.0, 0.0, 104.0),
		# 球池里的四根：从池底长上来
		Vector3(60.0, -PIT_DEPTH, 20.0), Vector3(84.0, -PIT_DEPTH, 20.0),
		Vector3(60.0, -PIT_DEPTH, 40.0), Vector3(84.0, -PIT_DEPTH, 40.0),
	]
	for p in cols:
		var x: float = p.x
		var z: float = p.z
		var y0: float = p.y
		var top := 5.6
		cb.box(Vector3(x - 0.16, y0, z - 0.16), Vector3(x + 0.16, top, z + 0.16))
		cb.box(Vector3(x - 0.26, y0, z - 0.26), Vector3(x + 0.26, y0 + 0.05, z + 0.26))
		cb.box(Vector3(x - 0.22, top - 0.22, z - 0.22), Vector3(x + 0.22, top, z + 0.22))
		for sx in [-0.18, 0.18]:
			for sz in [-0.18, 0.18]:
				_add_cyl(cb, Vector3(x + sx, y0 + 0.05, z + sz), Vector3(x + sx, y0 + 0.13, z + sz), 0.025, 6)
		_block(x - 0.4, z - 0.4, x + 0.4, z + 0.4)
	_add_visual(lv, cb)
	# 柱碰撞：一根方盒就够，别用 3000 面网格做 trimesh
	for p in cols:
		if p.y < -0.1:
			_solid_box(lv, Vector3(p.x - 0.22, -PIT_DEPTH, p.z - 0.22), Vector3(p.x + 0.22, 5.6, p.z + 0.22))
		else:
			_solid_box(lv, Vector3(p.x - 0.22, 0.0, p.z - 0.22), Vector3(p.x + 0.22, 5.6, p.z + 0.22))

	# 柱脚防撞软包（1.2m 高）
	var cmsh := _cushion_mesh(4, 0.28, 0.08)
	var pads := []
	var pcols := []
	var pad_cols := [
		Color(0.92, 0.22, 0.18), Color(0.96, 0.76, 0.12), Color(0.14, 0.44, 0.84),
		Color(0.16, 0.64, 0.32), Color(0.90, 0.42, 0.16),
	]
	var pi := 0
	for p in cols:
		if p.y < -0.1:
			continue
		var xf := Transform3D(Basis().scaled(Vector3(0.62, 1.15, 0.62)), Vector3(p.x, 0.62, p.z))
		pads.append(xf)
		pcols.append(pad_cols[pi % pad_cols.size()])
		pi += 1
	_multi(lv, cmsh, pads, pcols, "column_pads")

## 通用 MultiMesh 包装（软包面板、柱子软包、积木等）。
static func _multi(lv, mesh: Mesh, xfs: Array, colors: Array, name := "") -> void:
	var mat := _m("vc_soft", Color(1, 1, 1), 0.48, 0.0, 0.0)
	mat.vertex_color_use_as_albedo = true
	_multimesh(lv, mesh, xfs, mat, colors, name)

# =====================================================================================
# 墙面：软包墙裙 / 踢脚线 / 海报 / 发光窗
# =====================================================================================

static func _wall_finish(lv) -> void:
	# 深色缝底板：让软包之间的缝隙是暗的
	var bb := Geom.Builder.new()
	bb.mat = _m("seam", Color(0.09, 0.08, 0.075), 0.85)
	var runs := [
		[Vector3(0.0, 0.0, 0.1), Vector3(44.0, 0.0, 0.1), Vector3(0, 0, 1)],
		[Vector3(0.1, 0.0, 58.0), Vector3(0.1, 0.0, 106.0), Vector3(1, 0, 0)],
		[Vector3(44.1, 0.0, 58.0), Vector3(44.1, 0.0, 106.0), Vector3(-1, 0, 0)],
		[Vector3(96.0, 0.0, 58.1), Vector3(96.0, 0.0, 106.0), Vector3(0, 0, 1)],
		[Vector3(0.0, 0.0, 105.9), Vector3(55.4, 0.0, 105.9), Vector3(0, 0, -1)],
		[Vector3(76.6, 0.0, 105.9), Vector3(96.0, 0.0, 105.9), Vector3(0, 0, -1)],
		[Vector3(0.0, 0.0, 143.9), Vector3(96.0, 0.0, 143.9), Vector3(0, 0, -1)],
	]
	for r in runs:
		var a: Vector3 = r[0]
		var c: Vector3 = r[1]
		var n: Vector3 = r[2]
		var along := (c - a).normalized()
		var len := a.distance_to(c)
		var mid := (a + c) * 0.5
		var basis := Basis(along, Vector3.UP, n.cross(along).normalized())
		_obox(bb, mid + n * 0.02 + Vector3.UP * 1.55, Vector3(len, 2.9, 0.04), basis)
	_add_visual(lv, bb, false)

	# 软包面板：1.25×1.25，两排
	var cmsh := _cushion_mesh(2, 0.30, 0.10)
	var xfs := []
	var cols := []
	var palette := [
		Color(0.92, 0.20, 0.16), Color(0.96, 0.74, 0.10), Color(0.12, 0.42, 0.82),
		Color(0.14, 0.62, 0.30), Color(0.92, 0.48, 0.14), Color(0.62, 0.24, 0.68),
		Color(0.90, 0.90, 0.86),
	]
	var pi := 0
	for r in runs:
		var a: Vector3 = r[0]
		var c: Vector3 = r[1]
		var n: Vector3 = r[2]
		var along := (c - a).normalized()
		var len := a.distance_to(c)
		var yaw := atan2(along.x, along.z)
		var t := 0.0
		while t < len - 0.2:
			var w := minf(1.25, len - t)
			var center := a + along * (t + w * 0.5)
			for row in range(2):
				var y := 0.42 + float(row) * 1.32
				var basis := Basis(Vector3.UP, yaw)
				var xf := Transform3D(basis.scaled(Vector3(w - 0.04, 1.24, 0.10)),
					center + n * 0.09 + Vector3.UP * y)
				xfs.append(xf)
				cols.append(palette[pi % palette.size()])
				pi += 1
			t += 1.25
	_multi(lv, cmsh, xfs, cols, "wall_panels")

	# 踢脚线 + 顶部压条
	var sk := Geom.Builder.new()
	sk.mat = _m("skirt", Color(0.20, 0.19, 0.18), 0.65)
	for r in runs:
		var a: Vector3 = r[0]
		var c: Vector3 = r[1]
		var n: Vector3 = r[2]
		var along := (c - a).normalized()
		var len := a.distance_to(c)
		var basis := Basis(along, Vector3.UP, n.cross(along).normalized())
		_obox(sk, (a + c) * 0.5 + n * 0.05 + Vector3.UP * 0.09, Vector3(len, 0.18, 0.10), basis)
		_obox(sk, (a + c) * 0.5 + n * 0.04 + Vector3.UP * 3.06, Vector3(len, 0.06, 0.08), basis)
		_obox(sk, (a + c) * 0.5 + n * 0.04 + Vector3.UP * (WALL_H - 0.28), Vector3(len, 0.12, 0.10), basis)
	_add_visual(lv, sk, false)

	# 发光白窗：管道区北墙、广场西墙、城堡中庭
	var win_mat := _m("white_window", Color(0.96, 0.98, 1.0), 0.2, 1.8)
	var wf := Geom.Builder.new()
	wf.mat = _m("window_frame", Color(0.62, 0.64, 0.66), 0.4, 0.0, 0.6)
	var wb := Geom.Builder.new()
	wb.mat = win_mat
	var wins := [
		[Vector3(8.0, 2.4, 0.06), Vector3(1.8, 1.4, 0.05), 0.0],
		[Vector3(18.0, 2.4, 0.06), Vector3(1.8, 1.4, 0.05), 0.0],
		[Vector3(28.0, 2.4, 0.06), Vector3(1.8, 1.4, 0.05), 0.0],
		[Vector3(38.0, 2.4, 0.06), Vector3(1.8, 1.4, 0.05), 0.0],
		[Vector3(0.06, 2.6, 66.0), Vector3(1.8, 1.4, 0.05), PI * 0.5],
		[Vector3(0.06, 2.6, 78.0), Vector3(1.8, 1.4, 0.05), PI * 0.5],
		[Vector3(0.06, 2.6, 92.0), Vector3(1.8, 1.4, 0.05), PI * 0.5],
		[Vector3(100.0, 7.5, 58.06), Vector3(2.2, 1.6, 0.05), PI],
		[Vector3(112.0, 7.5, 58.06), Vector3(2.2, 1.6, 0.05), PI],
		[Vector3(124.0, 7.5, 58.06), Vector3(2.2, 1.6, 0.05), PI],
		[Vector3(136.0, 7.5, 58.06), Vector3(2.2, 1.6, 0.05), PI],
	]
	for w in wins:
		var pos: Vector3 = w[0]
		var size: Vector3 = w[1]
		var yaw: float = w[2]
		var basis := Basis(Vector3.UP, yaw)
		_obox(wf, pos + basis * Vector3(0, 0, 0.02), size + Vector3(0.16, 0.16, 0.06), basis)
		_obox(wb, pos + basis * Vector3(0, 0, 0.05), size, basis)
	_add_visual(lv, wf, false)
	_add_visual(lv, wb, false)

	# 海报：白框 + 彩色画芯 + 简单图形
	var posters := [
		[Vector3(12.0, 3.9, 105.88), 0.0],
		[Vector3(30.0, 3.9, 105.88), 0.0],
		[Vector3(50.0, 3.9, 143.88), PI],
		[Vector3(70.0, 3.9, 143.88), PI],
		[Vector3(86.0, 3.9, 105.88), 0.0],
		[Vector3(44.12, 3.8, 64.0), PI * 0.5],
		[Vector3(44.12, 3.8, 96.0), PI * 0.5],
		[Vector3(95.88, 3.9, 66.0), -PI * 0.5],
	]
	for k in range(posters.size()):
		var pp: Vector3 = posters[k][0]
		var yaw2: float = posters[k][1]
		var basis2 := Basis(Vector3.UP, yaw2)
		var frame := Geom.Builder.new()
		frame.mat = _m("poster_frame", Color(0.95, 0.93, 0.86), 0.55)
		_obox(frame, pp, Vector3(1.5, 2.0, 0.06), basis2)
		_add_visual(lv, frame, false)
		var art := Geom.Builder.new()
		var ac: Color = palette[k % palette.size()]
		art.mat = _m("poster_art_" + str(k % palette.size()), ac, 0.5, 0.08)
		_obox(art, pp + basis2 * Vector3(0, 0, 0.04), Vector3(1.3, 1.8, 0.03), basis2)
		_add_visual(lv, art, false)
		# 画芯里的白色圆形/三角
		var shape := Geom.Builder.new()
		shape.mat = _m("poster_ink", Color(0.97, 0.96, 0.90), 0.5)
		if k % 2 == 0:
			_add_cyl(shape, pp + basis2 * Vector3(0, 0.1, 0.06) - basis2 * Vector3(0, 0.0, 0.0) + Vector3(0, 0, 0),
				pp + basis2 * Vector3(0, 0.1, 0.06) + Vector3(0, 0.9, 0), 0.38, 12)
		else:
			var tri := Geom.Builder.new()
			tri.mat = _m("poster_tri", Color(0.98, 0.96, 0.88), 0.5)
			var p0 := pp + basis2 * Vector3(-0.4, -0.5, 0.06)
			var p1 := pp + basis2 * Vector3(0.4, -0.5, 0.06)
			var p2 := pp + basis2 * Vector3(0.0, 0.6, 0.06)
			tri.triangle(p0, p1, p2, basis2 * Vector3(0, 0, 1))
			_add_visual(lv, tri, false)
		_add_visual(lv, shape, false)

	# 休息区的“悲伤小丑”画（原页出口彩蛋）
	var clown := Geom.Builder.new()
	clown.mat = _m("clown_frame", Color(0.30, 0.20, 0.12), 0.55)
	_obox(clown, Vector3(20.0, 3.6, 143.88), Vector3(1.2, 1.5, 0.07), Basis(Vector3.UP, PI))
	_add_visual(lv, clown, false)
	var face := Geom.Builder.new()
	face.mat = _m("clown_face", Color(0.94, 0.90, 0.82), 0.6)
	_add_cyl(face, Vector3(20.0, 3.6, 143.80), Vector3(20.0, 3.6, 143.86), 0.42, 16)
	_add_visual(lv, face, false)
	var nose := Geom.Builder.new()
	nose.mat = _m("clown_nose", Color(0.85, 0.12, 0.12), 0.4)
	_add_cyl(nose, Vector3(20.0, 3.52, 143.72), Vector3(20.0, 3.52, 143.82), 0.09, 8)
	_add_visual(lv, nose, false)
	var eyes := Geom.Builder.new()
	eyes.mat = _m("clown_eye", Color(0.10, 0.10, 0.12), 0.5)
	_add_cyl(eyes, Vector3(19.82, 3.74, 143.74), Vector3(19.82, 3.74, 143.80), 0.05, 8)
	_add_cyl(eyes, Vector3(20.18, 3.74, 143.74), Vector3(20.18, 3.74, 143.80), 0.05, 8)
	_add_visual(lv, eyes, false)

# =====================================================================================
# The Pits —— 主球池（40×40m，球面低于地面 1.15m）
# =====================================================================================

static func _ball_pit_main(lv) -> void:
	var x0 := PIT_X0
	var x1 := PIT_X1
	var z0 := PIT_Z0
	var z1 := PIT_Z1
	var depth := PIT_DEPTH
	var by := PIT_BALL_Y

	# ---- 池壁（下沉段）：蓝红相间的软包 ----
	var pad_blue := _pbr(lv, "fabric_leather_01", 1.2, Color(0.16, 0.34, 0.62))
	var pad_red := _pbr(lv, "fabric_leather_01", 1.2, Color(0.72, 0.16, 0.16))
	var wb := Geom.Builder.new()
	wb.mat = pad_blue
	wb.box(Vector3(x0 - 0.30, -depth, z0 - 0.30), Vector3(x0, 0.0, z1 + 0.30))
	wb.box(Vector3(x1, -depth, z0 - 0.30), Vector3(x1 + 0.30, 0.0, z1 + 0.30))
	wb.box(Vector3(x0, -depth, z0 - 0.30), Vector3(x1, 0.0, z0))
	wb.box(Vector3(x0, -depth, z1), Vector3(x1, 0.0, z1 + 0.30))
	wb.box(Vector3(x0, -depth - 0.30, z0), Vector3(x1, -depth, z1))
	_add_solid(lv, wb)

	# 池壁内侧的白色深度带：低头能看出池子有多深
	var stripe := Geom.Builder.new()
	stripe.mat = _m("pit_stripe", Color(0.88, 0.94, 1.0), 0.4, 0.22)
	for gy in [-2.05, -1.55, -1.05]:
		stripe.box(Vector3(x0 + 0.01, gy, z0 + 0.01), Vector3(x1 - 0.01, gy + 0.12, z0 + 0.035))
		stripe.box(Vector3(x0 + 0.01, gy, z1 - 0.035), Vector3(x1 - 0.01, gy + 0.12, z1 - 0.01))
		stripe.box(Vector3(x0 + 0.01, gy, z0 + 0.01), Vector3(x0 + 0.035, gy + 0.12, z1 - 0.01))
		stripe.box(Vector3(x1 - 0.035, gy, z0 + 0.01), Vector3(x1 - 0.01, gy + 0.12, z1 - 0.01))
	_add_visual(lv, stripe, false)

	# ---- 池沿软包矮墙：1.0m 高，三色分段，顶部圆柱压边 ----
	var rim_cols := [
		_pbr(lv, "fabric_leather_01", 1.0, Color(0.12, 0.34, 0.78)),
		_pbr(lv, "fabric_leather_01", 1.0, Color(0.86, 0.14, 0.12)),
		_pbr(lv, "fabric_leather_01", 1.0, Color(0.96, 0.72, 0.10)),
	]
	var rim_bs := []
	for i in range(3):
		var rb := Geom.Builder.new()
		rb.mat = rim_cols[i]
		rim_bs.append(rb)
	var cap_b := Geom.Builder.new()
	cap_b.mat = _m("rim_cap", Color(0.94, 0.72, 0.18), 0.55)
	var cap_cols := [
		Color(0.12, 0.34, 0.78), Color(0.86, 0.14, 0.12), Color(0.96, 0.72, 0.10),
	]
	var ri := 0
	# 北沿
	_rim_side(rim_bs, cap_b, Vector3(x0 - 0.35, 0, z0 - 0.35), Vector3(x1 + 0.35, 0, z0), 1.0, true, ri, rim_cols)
	ri += 9
	# 西沿
	_rim_side(rim_bs, cap_b, Vector3(x0 - 0.35, 0, z0), Vector3(x0, 0, z1), 1.0, false, ri, rim_cols)
	ri += 10
	# 东沿：留 z 28..36 的下池坡道
	_rim_side(rim_bs, cap_b, Vector3(x1, 0, z0), Vector3(x1 + 0.35, 0, 28.0), 1.0, false, ri, rim_cols)
	_rim_side(rim_bs, cap_b, Vector3(x1, 0, 36.0), Vector3(x1 + 0.35, 0, z1), 1.0, false, ri + 2, rim_cols)
	# 南沿：留 x 68..76 的下池台阶
	_rim_side(rim_bs, cap_b, Vector3(x0, 0, z1), Vector3(68.0, 0, z1 + 0.35), 1.0, true, ri + 4, rim_cols)
	_rim_side(rim_bs, cap_b, Vector3(76.0, 0, z1), Vector3(x1 + 0.35, 0, z1 + 0.35), 1.0, true, ri + 6, rim_cols)
	for rb in rim_bs:
		_add_solid(lv, rb)
	_add_visual(lv, cap_b, false)

	# 池沿四角的软包球头
	var corner := _cushion_mesh(4, 0.30, 0.10)
	var cxf := []
	var ccol := []
	var corners := [
		Vector3(x0 - 0.17, 0.98, z0 - 0.17), Vector3(x1 + 0.17, 0.98, z0 - 0.17),
		Vector3(x0 - 0.17, 0.98, z1 + 0.17), Vector3(x1 + 0.17, 0.98, z1 + 0.17),
	]
	for k in range(corners.size()):
		cxf.append(Transform3D(Basis().scaled(Vector3(0.5, 0.5, 0.5)), corners[k]))
		ccol.append(cap_cols[k % cap_cols.size()])
	_multi(lv, corner, cxf, ccol, "pit_corners")

	# ---- 下池台阶（南沿 x 68..76） ----
	var st := Geom.Builder.new()
	st.mat = _pbr(lv, "rubber_tiles", 1.2, Color(0.18, 0.44, 0.72))
	for i in range(5):
		var yy := -0.23 * float(i + 1)
		var zz := 52.0 - 0.78 * float(i)
		st.box(Vector3(68.0, yy, zz - 0.78), Vector3(76.0, yy + 0.23, zz))
	_add_solid(lv, st)
	# 台阶扶手
	var rail := Geom.Builder.new()
	rail.mat = _m("pit_rail", Color(0.92, 0.76, 0.16), 0.4, 0.0, 0.2)
	for sx in [68.1, 75.9]:
		_add_cyl(rail, Vector3(sx, 0.75, 52.0), Vector3(sx, -0.35, 48.6), 0.045, 8)
		_add_cyl(rail, Vector3(sx, 0.75, 52.0), Vector3(sx, 0.75, 52.0), 0.045, 8)
	_add_visual(lv, rail)

	# ---- 东侧下池坡道（z 28..36） ----
	var ramp_basis := Basis(Vector3.BACK, 0.28)
	var ramp := Geom.Builder.new()
	ramp.mat = _pbr(lv, "rubber_tiles", 1.2, Color(0.18, 0.44, 0.72))
	_obox(ramp, Vector3(90.0, -0.60, 32.0), Vector3(4.4, 0.20, 8.0), ramp_basis)
	_add_solid(lv, ramp)
	var ramp_rail := Geom.Builder.new()
	ramp_rail.mat = _m("pit_rail2", Color(0.92, 0.76, 0.16), 0.4, 0.0, 0.2)
	_obox(ramp_rail, Vector3(90.0, -0.20, 28.2), Vector3(4.4, 0.42, 0.10), ramp_basis)
	_obox(ramp_rail, Vector3(90.0, -0.20, 35.8), Vector3(4.4, 0.42, 0.10), ramp_basis)
	_add_visual(lv, ramp_rail)

	# ---- 球面：起伏网格 + 程序化球贴图 ----
	var bm := _ball_mat()
	var sea := Geom.Builder.new()
	sea.mat = bm
	sea.uv_scale = 1.0 / 1.2
	var step := 0.42
	var gx := x0 + 0.35
	while gx < x1 - 0.35 - step:
		var gz := z0 + 0.35
		while gz < z1 - 0.35 - step:
			# 台阶/坡道附近不铺球面
			if not (gx > 66.8 and gx < 77.2 and gz > 46.8):
				if not (gx > 86.8 and gz > 26.8 and gz < 37.2):
					var h00 := _ball_h(gx, gz, by)
					var h10 := _ball_h(gx + step, gz, by)
					var h01 := _ball_h(gx, gz + step, by)
					var h11 := _ball_h(gx + step, gz + step, by)
					var p00 := Vector3(gx, h00, gz)
					var p10 := Vector3(gx + step, h10, gz)
					var p01 := Vector3(gx, h01, gz + step)
					var p11 := Vector3(gx + step, h11, gz + step)
					var n00 := _ball_n(gx, gz, by)
					var n10 := _ball_n(gx + step, gz, by)
					var n01 := _ball_n(gx, gz + step, by)
					var n11 := _ball_n(gx + step, gz + step, by)
					sea.tri_n(p00, p11, p10, n00, n11, n10)
					sea.tri_n(p00, p01, p11, n00, n01, n11)
			gz += step
		gx += step
	_add_visual(lv, sea, false)

	# 球面与池壁之间的裙边（避免看到悬空的边）
	var skirt := Geom.Builder.new()
	skirt.mat = _m("ball_skirt", Color(0.12, 0.12, 0.16), 0.8)
	skirt.box(Vector3(x0 + 0.2, -depth + 0.2, z0 + 0.2), Vector3(x1 - 0.2, by - 0.05, z1 - 0.2))
	_add_visual(lv, skirt, false)

	# 站在球面上：碰撞面比球面低 8cm，脚会陷进球里
	var body := Geom.box_body(Vector3(x1 - x0 - 0.8, 0.20, z1 - z0 - 0.8))
	body.position = Vector3((x0 + x1) * 0.5, by - 0.10, (z0 + z1) * 0.5)
	lv.add_child(body)

	# ---- 真实塑料球：1400 个池内 + 300 个溢出到池沿 ----
	var ball_mesh := SphereMesh.new()
	ball_mesh.radius = 0.048
	ball_mesh.height = 0.096
	ball_mesh.radial_segments = 6
	ball_mesh.rings = 3
	var ball_cols := [
		Color(0.90, 0.12, 0.11), Color(0.97, 0.76, 0.10), Color(0.10, 0.34, 0.82),
		Color(0.10, 0.66, 0.30), Color(0.94, 0.94, 0.92), Color(0.94, 0.48, 0.10),
		Color(0.58, 0.18, 0.70),
	]
	var bxfs := []
	var bcols := []
	var n_in := 1150
	for i in range(n_in):
		var px := _rng.randf_range(x0 + 0.5, x1 - 0.5)
		var pz := _rng.randf_range(z0 + 0.5, z1 - 0.5)
		if px > 66.8 and px < 77.2 and pz > 46.6:
			continue
		if px > 86.6 and pz > 26.6 and pz < 37.4:
			continue
		var py := _ball_h(px, pz, by) + _rng.randf_range(0.015, 0.06)
		var s := _rng.randf_range(0.88, 1.16)
		bxfs.append(Transform3D(Basis().scaled(Vector3(s, s, s)), Vector3(px, py, pz)))
		bcols.append(ball_cols[_rng.randi() % ball_cols.size()])
	for i in range(260):
		var side := _rng.randi() % 3
		var px2 := 0.0
		var pz2 := 0.0
		if side == 0:
			px2 = _rng.randf_range(x0 - 5.0, x1 + 5.0)
			pz2 = _rng.randf_range(z1 + 0.4, z1 + 4.0)
		elif side == 1:
			px2 = _rng.randf_range(x1 + 0.4, x1 + 4.0)
			pz2 = _rng.randf_range(z0 - 2.0, z1 + 2.0)
		else:
			px2 = _rng.randf_range(x0 - 4.0, x0 - 0.4)
			pz2 = _rng.randf_range(z0, z1)
		var py2 := 0.05
		var s2 := _rng.randf_range(0.85, 1.1)
		bxfs.append(Transform3D(Basis().scaled(Vector3(s2, s2, s2)), Vector3(px2, py2, pz2)))
		bcols.append(ball_cols[_rng.randi() % ball_cols.size()])
	var bmat := _m("ball_real", Color(1, 1, 1), 0.26, 0.0, 0.0)
	bmat.vertex_color_use_as_albedo = true
	bmat.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	_multimesh(lv, ball_mesh, bxfs, bmat, bcols, "pit_balls")

	# ---- 池口指示牌 + 排队栏杆 ----
	_sign(lv, Vector3(72.0, 2.2, 52.6), 0.0, "THE PITS", 5.2, 1.3,
		Color(0.96, 0.74, 0.12), Color(0.16, 0.10, 0.04))
	# 池口两侧的充气立柱
	for sx2 in [66.0, 78.0]:
		_cyl_mesh(lv, Vector3(sx2, 0, 52.2), Vector3(sx2, 3.0, 52.2), 0.26,
			_m("pit_post", Color(0.92, 0.20, 0.16), 0.35), true)
		_sphere_mesh(lv, Vector3(sx2, 3.0, 52.2), 0.34,
			_m("pit_post_top", Color(0.96, 0.76, 0.12), 0.35))
	_block(65.6, 51.8, 66.4, 52.6)
	_block(77.6, 51.8, 78.4, 52.6)

	# ---- 池内灯光 ----
	var l1: OmniLight3D = lv._make_light(Vector3(72.0, 4.6, 28.0), true)
	l1.light_color = Color(1.0, 0.86, 0.62)
	l1.light_energy = 1.35
	l1.omni_range = 26.0
	l1.shadow_enabled = true
	var l2: OmniLight3D = lv._make_light(Vector3(62.0, -0.25, 20.0), false)
	l2.light_color = Color(1.0, 0.48, 0.40)
	l2.light_energy = 0.85
	l2.omni_range = 14.0
	var l3: OmniLight3D = lv._make_light(Vector3(82.0, -0.25, 36.0), false)
	l3.light_color = Color(0.42, 0.62, 1.0)
	l3.light_energy = 0.80
	l3.omni_range = 14.0

## 球面高度场：三个尺度叠加，边缘略低。
static func _ball_h(x: float, z: float, base: float) -> float:
	var h := base
	h += 0.075 * sin(x * 1.31) * cos(z * 1.07)
	h += 0.045 * sin(x * 2.73 + z * 2.11)
	h += 0.020 * sin(x * 5.17 - z * 4.31)
	return h

static func _ball_n(x: float, z: float, base: float) -> Vector3:
	var dx := 0.075 * 1.31 * cos(x * 1.31) * cos(z * 1.07) \
		+ 0.045 * 2.73 * cos(x * 2.73 + z * 2.11) \
		+ 0.020 * 5.17 * cos(x * 5.17 - z * 4.31)
	var dz := -0.075 * 1.07 * sin(x * 1.31) * sin(z * 1.07) \
		+ 0.045 * 2.11 * cos(x * 2.73 + z * 2.11) \
		- 0.020 * 4.31 * cos(x * 5.17 - z * 4.31)
	return Vector3(-dx, 1.0, -dz).normalized()

## 一段池沿软包墙 + 顶部圆柱压边。horizontal=true 表示沿 X 方向。
static func _rim_side(bs: Array, cap: Geom.Builder, a: Vector3, b: Vector3,
		h: float, horizontal: bool, seed_i: int, mats: Array) -> void:
	var L := a.distance_to(b)
	if L < 0.4:
		return
	var n := maxi(1, int(round(L / 4.0)))
	var seg := L / float(n)
	for i in range(n):
		var t0 := float(i) * seg
		var t1 := float(i + 1) * seg
		var c: Geom.Builder = bs[(seed_i + i) % bs.size()]
		if horizontal:
			c.box(Vector3(a.x + t0, 0.0, a.z), Vector3(a.x + t1, h, b.z))
		else:
			c.box(Vector3(a.x, 0.0, a.z + t0), Vector3(b.x, h, a.z + t1))
		# 顶部圆柱压边
		if horizontal:
			_add_cyl(cap, Vector3(a.x + t0, h + 0.12, (a.z + b.z) * 0.5),
				Vector3(a.x + t1, h + 0.12, (a.z + b.z) * 0.5), 0.13, 8)
		else:
			_add_cyl(cap, Vector3((a.x + b.x) * 0.5, h + 0.12, a.z + t0),
				Vector3((a.x + b.x) * 0.5, h + 0.12, a.z + t1), 0.13, 8)

## 小球的池子：幼儿区 / 休息区共用。
static func _ball_pit_small(lv, x0: float, x1: float, z0: float, z1: float,
		by: float, rim_h: float) -> void:
	var depth := 0.9
	var pad := _pbr(lv, "fabric_leather_01", 1.0, Color(0.14, 0.36, 0.66))
	var wb := Geom.Builder.new()
	wb.mat = pad
	wb.box(Vector3(x0 - 0.25, -depth, z0 - 0.25), Vector3(x0, 0.0, z1 + 0.25))
	wb.box(Vector3(x1, -depth, z0 - 0.25), Vector3(x1 + 0.25, 0.0, z1 + 0.25))
	wb.box(Vector3(x0, -depth, z0 - 0.25), Vector3(x1, 0.0, z0))
	wb.box(Vector3(x0, -depth, z1), Vector3(x1, 0.0, z1 + 0.25))
	wb.box(Vector3(x0, -depth - 0.25, z0), Vector3(x1, -depth, z1))
	_add_solid(lv, wb)

	var rim := Geom.Builder.new()
	rim.mat = _pbr(lv, "fabric_leather_01", 1.0, Color(0.92, 0.72, 0.12))
	# 南沿留 1.6m 入口
	rim.box(Vector3(x0 - 0.25, 0.0, z0 - 0.25), Vector3(x1 + 0.25, rim_h, z0))
	rim.box(Vector3(x0 - 0.25, 0.0, z1), Vector3(x1 + 0.25, rim_h, z1 + 0.25))
	rim.box(Vector3(x0 - 0.25, 0.0, z0), Vector3(x0, rim_h, z1))
	rim.box(Vector3(x1, 0.0, z0), Vector3(x1 + 0.25, rim_h, z1))
	_add_solid(lv, rim)
	var cap := Geom.Builder.new()
	cap.mat = _m("small_pit_cap", Color(0.20, 0.48, 0.86), 0.5)
	_add_cyl(cap, Vector3(x0 - 0.25, rim_h + 0.10, z0 - 0.12), Vector3(x1 + 0.25, rim_h + 0.10, z0 - 0.12), 0.11, 8)
	_add_cyl(cap, Vector3(x0 - 0.25, rim_h + 0.10, z1 + 0.12), Vector3(x1 + 0.25, rim_h + 0.10, z1 + 0.12), 0.11, 8)
	_add_cyl(cap, Vector3(x0 - 0.12, rim_h + 0.10, z0), Vector3(x0 - 0.12, rim_h + 0.10, z1), 0.11, 8)
	_add_cyl(cap, Vector3(x1 + 0.12, rim_h + 0.10, z0), Vector3(x1 + 0.12, rim_h + 0.10, z1), 0.11, 8)
	_add_visual(lv, cap, false)

	# 入口踏步
	var step := Geom.Builder.new()
	step.mat = _pbr(lv, "rubber_tiles", 1.0, Color(0.22, 0.50, 0.80))
	step.box(Vector3(x0 + 1.0, -0.18, z1 - 0.6), Vector3(x1 - 1.0, 0.0, z1))
	_add_solid(lv, step)

	# 球面
	var sea := Geom.Builder.new()
	sea.mat = _ball_mat()
	sea.uv_scale = 1.0 / 1.2
	var gx := x0 + 0.25
	while gx < x1 - 0.25 - 0.35:
		var gz := z0 + 0.25
		while gz < z1 - 0.25 - 0.35:
			var h00 := by + 0.035 * sin(gx * 2.1) * cos(gz * 1.7)
			var h10 := by + 0.035 * sin((gx + 0.35) * 2.1) * cos(gz * 1.7)
			var h01 := by + 0.035 * sin(gx * 2.1) * cos((gz + 0.35) * 1.7)
			var h11 := by + 0.035 * sin((gx + 0.35) * 2.1) * cos((gz + 0.35) * 1.7)
			sea.tri_n(Vector3(gx, h00, gz), Vector3(gx + 0.35, h11, gz + 0.35), Vector3(gx + 0.35, h10, gz),
				Vector3(0, 1, 0), Vector3(0, 1, 0), Vector3(0, 1, 0))
			sea.tri_n(Vector3(gx, h00, gz), Vector3(gx, h01, gz + 0.35), Vector3(gx + 0.35, h11, gz + 0.35),
				Vector3(0, 1, 0), Vector3(0, 1, 0), Vector3(0, 1, 0))
			gz += 0.35
		gx += 0.35
	_add_visual(lv, sea, false)
	var body := Geom.box_body(Vector3(x1 - x0 - 0.5, 0.16, z1 - z0 - 0.5))
	body.position = Vector3((x0 + x1) * 0.5, by - 0.08, (z0 + z1) * 0.5)
	lv.add_child(body)

	# 球
	var bm := SphereMesh.new()
	bm.radius = 0.045
	bm.height = 0.09
	bm.radial_segments = 6
	bm.rings = 3
	var cols := [
		Color(0.90, 0.12, 0.11), Color(0.97, 0.76, 0.10), Color(0.10, 0.34, 0.82),
		Color(0.10, 0.66, 0.30), Color(0.94, 0.94, 0.92),
	]
	var xfs := []
	var cs := []
	var count := 420
	for i in range(count):
		var px := _rng.randf_range(x0 + 0.3, x1 - 0.3)
		var pz := _rng.randf_range(z0 + 0.3, z1 - 0.3)
		var py := by + _rng.randf_range(0.01, 0.05)
		var s := _rng.randf_range(0.85, 1.1)
		xfs.append(Transform3D(Basis().scaled(Vector3(s, s, s)), Vector3(px, py, pz)))
		cs.append(cols[_rng.randi() % cols.size()])
	var bmat := _m("ball_small", Color(1, 1, 1), 0.26)
	bmat.vertex_color_use_as_albedo = true
	_multimesh(lv, bm, xfs, bmat, cs, "small_pit_balls")

# =====================================================================================
# The Tubes —— 半透明塑料爬管 + 竖井 + 螺旋滑梯
# =====================================================================================

static func _tubes(lv) -> void:
	# 管道区地面蛇形管
	var ground_pts := [
		Vector3(5.0, 0.98, 5.0), Vector3(5.0, 0.98, 20.0), Vector3(13.0, 0.98, 28.0),
		Vector3(13.0, 0.98, 42.0), Vector3(26.0, 0.98, 42.0), Vector3(26.0, 0.98, 31.0),
		Vector3(36.0, 0.98, 31.0), Vector3(36.0, 0.98, 14.0), Vector3(42.0, 0.98, 14.0),
	]
	_tube_run(lv, ground_pts, "blue", Vector3(0, 0, 1), true, 12)
	# 竖井：从蛇形管的拐点爬到 3.4m
	_tube_run(lv, [Vector3(26.0, 0.98, 31.0), Vector3(26.0, 3.45, 31.0)], "red", Vector3(1, 0, 0), true, 4)
	# 头顶管道 1：管道区 → 球池上空 → 城堡
	_tube_run(lv, [
		Vector3(13.0, 3.60, 42.0), Vector3(44.0, 3.60, 42.0),
		Vector3(60.0, 3.70, 42.0), Vector3(80.0, 3.85, 42.0), Vector3(96.0, 3.85, 42.0),
	], "yellow", Vector3(0, 0, 1), false, 14)
	# 头顶管道 2：从管道区穿过墙洞到球池上空
	_tube_run(lv, [
		Vector3(5.0, 3.75, 30.0), Vector3(44.0, 3.75, 30.0),
		Vector3(64.0, 3.80, 30.0), Vector3(96.0, 3.80, 30.0),
	], "blue", Vector3(0, 0, -1), false, 14)
	# 头顶管道 3：管道区 → 广场斜穿 → 迷宫
	_tube_run(lv, [
		Vector3(36.0, 3.50, 50.0), Vector3(44.0, 3.50, 50.0),
		Vector3(58.0, 3.55, 58.0), Vector3(72.0, 3.80, 70.0), Vector3(96.0, 3.80, 80.0),
	], "red", Vector3(0, 0, 1), false, 16)
	# 球池滑管：从墙洞降到球面
	_tube_run(lv, [
		Vector3(44.0, 3.20, 30.0), Vector3(52.0, 2.70, 30.0),
		Vector3(56.0, 0.80, 30.0), Vector3(59.0, -1.05, 30.0),
	], "yellow", Vector3(0, 1, 0), false, 8)
	# 幼儿区的短管
	_tube_run(lv, [Vector3(0.2, 1.05, 90.0), Vector3(9.0, 1.05, 90.0)], "blue", Vector3(0, 0, 1), true, 5)

	# 管口抱箍 + 招牌
	var collar := Geom.Builder.new()
	collar.mat = _pbr(lv, "metal_plate", 0.8, Color(0.55, 0.57, 0.60))
	_add_ring(collar, Vector3(44.2, 1.10, 30.0), Vector3.RIGHT, 0.63, 0.07, 18, 6)
	_add_ring(collar, Vector3(96.0, 3.80, 42.0), Vector3.RIGHT, 0.63, 0.07, 18, 6)
	_add_ring(collar, Vector3(96.0, 3.80, 30.0), Vector3.RIGHT, 0.63, 0.07, 18, 6)
	_add_ring(collar, Vector3(96.0, 3.80, 80.0), Vector3.RIGHT, 0.63, 0.07, 18, 6)
	_add_visual(lv, collar)
	_sign(lv, Vector3(44.15, 3.1, 30.0), PI * 0.5, "THE TUBES", 4.6, 1.1,
		Color(0.16, 0.40, 0.80), Color(0.98, 0.96, 0.88))

	# 管道支撑：立柱 + U 形托架
	var sup := Geom.Builder.new()
	sup.mat = _pbr(lv, "metal_plate", 1.0, Color(0.46, 0.48, 0.50))
	var supports := [
		Vector3(13.0, 0, 42.0), Vector3(26.0, 0, 42.0), Vector3(36.0, 0, 31.0),
		Vector3(26.0, 0, 31.0), Vector3(60.0, 0, 42.0), Vector3(80.0, 0, 42.0),
		Vector3(64.0, 0, 30.0), Vector3(80.0, 0, 30.0), Vector3(58.0, 0, 58.0),
		Vector3(72.0, 0, 70.0), Vector3(84.0, 0, 75.0),
	]
	for p in supports:
		var top := 3.0
		if p.z > 50.0:
			top = 3.2
		_add_cyl(sup, Vector3(p.x, 0, p.z), Vector3(p.x, top, p.z), 0.10, 8)
		sup.box(Vector3(p.x - 0.35, 0.0, p.z - 0.35), Vector3(p.x + 0.35, 0.08, p.z + 0.35))
		_add_ring(sup, Vector3(p.x, top, p.z), Vector3.RIGHT, 0.66, 0.05, 12, 5)
		_block(p.x - 0.4, p.z - 0.4, p.x + 0.4, p.z + 0.4)
	_add_visual(lv, sup)

	# 螺旋滑梯（模型）
	var pb := PropBatch.new()
	pb.add("pg_spiral_slide", Vector3(32.0, 0.0, 46.0), 0.0, false)
	pb.flush(lv)
	_block(29.4, 43.4, 34.6, 48.6)
	# 滑梯出口软垫
	var mat_b := Geom.Builder.new()
	mat_b.mat = _pbr(lv, "rubber_tiles", 1.0, Color(0.20, 0.56, 0.34))
	mat_b.box(Vector3(28.0, 0.02, 48.0), Vector3(36.0, 0.05, 54.0))
	_add_visual(lv, mat_b, false)

	# 散落的软包积木
	var pbs := PropBatch.new()
	pbs.add("pg_soft_blocks", Vector3(16.0, 0.0, 10.0), 0.4, true)
	pbs.add("pg_soft_blocks", Vector3(34.0, 0.0, 22.0), 2.1, true)
	pbs.add("pg_soft_blocks", Vector3(9.0, 0.0, 50.0), 4.0, true)
	pbs.flush(lv)
	_block(15.0, 9.0, 17.0, 11.0)
	_block(33.0, 21.0, 35.0, 23.0)
	_block(8.0, 49.0, 10.0, 51.0)

	# 吊顶下暴露的管道 + 线槽
	var pipes := Geom.Builder.new()
	pipes.mat = _pbr(lv, "metal_plate", 2.0, Color(0.48, 0.50, 0.52))
	for z in [6.0, 18.0, 30.0, 48.0]:
		_add_cyl(pipes, Vector3(0.5, 3.95, z), Vector3(43.5, 3.95, z), 0.11, 10)
		var fx := 4.0
		while fx < 43.0:
			_add_cyl(pipes, Vector3(fx, 3.95, z), Vector3(fx + 0.10, 3.95, z), 0.16, 10)
			fx += 6.0
	var tray := Geom.Builder.new()
	tray.mat = _pbr(lv, "metal_grate_rusty", 1.0, Color(0.44, 0.40, 0.34))
	tray.box(Vector3(0.5, 4.02, 12.0), Vector3(43.5, 4.12, 12.6))
	_add_visual(lv, pipes, false)
	_add_visual(lv, tray, false)

	# 管道区的彩色点光
	var tl := [
		[Vector3(10.0, 2.6, 12.0), Color(1.0, 0.42, 0.30)],
		[Vector3(30.0, 2.6, 22.0), Color(0.40, 0.70, 1.0)],
		[Vector3(20.0, 2.6, 50.0), Color(1.0, 0.86, 0.36)],
	]
	for item in tl:
		var l: OmniLight3D = lv._make_light(item[0], false)
		l.light_color = item[1]
		l.light_energy = 0.95
		l.omni_range = 11.0

## 把一条折线铺成管段。windows 是每隔几段放一个发光观察窗。
## 管身用程序化圆柱 + 抱箍环，避免导入模型的高面数拖垮预算。
static func _tube_run(lv, pts: Array, color: String, side: Vector3,
		collide: bool, win_every := 3) -> void:
	var cols := {
		"blue": Color(0.10, 0.36, 0.78),
		"yellow": Color(0.95, 0.70, 0.10),
		"red": Color(0.84, 0.14, 0.12),
		"green": Color(0.12, 0.58, 0.26),
	}
	var base: Color = cols.get(color, Color(0.84, 0.14, 0.12))
	var body := Geom.Builder.new()
	body.mat = _m("tube_" + color, base, 0.22, 0.0)
	var rib := Geom.Builder.new()
	rib.mat = _m("tube_rib_" + color, base.lightened(0.20), 0.35)
	var glow := Geom.Builder.new()
	glow.mat = _m("tube_glow_" + color, Color(1.0, 0.90, 0.66), 0.30, 1.4)
	var R := 0.58
	var samples := _sample_path(pts, 0.85)
	var seg_i := 0
	for i in range(samples.size() - 1):
		var a: Vector3 = samples[i]
		var b: Vector3 = samples[i + 1]
		var d := b - a
		var L := d.length()
		if L < 0.05:
			continue
		var dir := d / L
		_add_cyl(body, a, b, R, 12)
		var target := glow if (win_every > 0 and seg_i % win_every == 0) else rib
		_add_ring(target, b, dir, R + 0.035, 0.055, 12, 4)
		if collide:
			_solid_box(lv, a - Vector3(R, R, R), b + Vector3(R, R, R))
		seg_i += 1
	_add_visual(lv, body, true)
	_add_visual(lv, rib, true)
	_add_visual(lv, glow, false)

# =====================================================================================
# The Fortresses —— 16m 中庭 + 13m 软包塔楼
# =====================================================================================

static func _fortress(lv) -> void:
	# 弹跳垫地面
	var fb := Geom.Builder.new()
	fb.mat = _pbr(lv, "rubber_tiles", 2.0, Color(0.22, 0.42, 0.72))
	fb.box(Vector3(97.0, 0.0, 1.0), Vector3(143.0, 0.02, 57.0))
	_add_visual(lv, fb, false)

	# 四座塔
	var pb := PropBatch.new()
	pb.add("pg_castle_tower_big", Vector3(116.0, 0.0, 22.0), PI, false)
	pb.add("pg_castle_tower_small", Vector3(136.0, 0.0, 10.0), PI, false)
	pb.add("pg_castle_tower_small", Vector3(136.0, 0.0, 48.0), 0.0, false)
	pb.add("pg_castle_tower_small", Vector3(102.0, 0.0, 50.0), 0.0, false)
	pb.flush(lv)
	_tower_collision(lv, 116.0, 22.0, 3.8, 4.0, true)
	_tower_collision(lv, 136.0, 10.0, 2.55, 3.2, true)
	_tower_collision(lv, 136.0, 48.0, 2.55, 3.2, false)
	_tower_collision(lv, 102.0, 50.0, 2.55, 3.2, false)
	_block(111.8, 17.8, 120.2, 26.2)
	_block(133.1, 7.1, 138.9, 12.9)
	_block(133.1, 45.1, 138.9, 50.9)
	_block(99.1, 47.1, 104.9, 52.9)

	# 城堡围墙（模型）
	var wpb := PropBatch.new()
	var walls := [
		[Vector3(102.0, 0, 2.2), 0.0], [Vector3(110.0, 0, 2.2), 0.0],
		[Vector3(118.0, 0, 2.2), 0.0], [Vector3(126.0, 0, 2.2), 0.0],
		[Vector3(134.0, 0, 2.2), 0.0], [Vector3(130.0, 0, 55.8), 0.0],
		[Vector3(138.0, 0, 55.8), 0.0], [Vector3(98.2, 0, 10.0), PI * 0.5],
		[Vector3(98.2, 0, 20.0), PI * 0.5],
	]
	for w in walls:
		var p: Vector3 = w[0]
		var yaw: float = w[1]
		wpb.add("pg_castle_wall", p, yaw, true)
		_block(p.x - 2.2, p.z - 0.5, p.x + 2.2, p.z + 0.5)
	wpb.flush(lv)

	# 城门 + 侧门
	var gpb := PropBatch.new()
	gpb.add("pg_castle_gate", Vector3(96.0, 0.0, 34.0), -PI * 0.5, false)
	gpb.flush(lv)
	# 侧门门框（真正的通道）
	var df := Geom.Builder.new()
	df.mat = _pbr(lv, "metal_plate", 1.0, Color(0.52, 0.50, 0.46))
	df.box(Vector3(95.8, 2.4, 50.0), Vector3(96.2, 2.7, 52.0))
	df.box(Vector3(95.8, 0.0, 50.0), Vector3(96.2, 2.4, 50.2))
	df.box(Vector3(95.8, 0.0, 51.8), Vector3(96.2, 2.4, 52.0))
	_add_visual(lv, df)
	_sign(lv, Vector3(95.7, 5.4, 34.0), -PI * 0.5, "THE FORTRESS", 6.0, 1.4,
		Color(0.72, 0.14, 0.14), Color(0.98, 0.94, 0.82))
	# 城门内侧的红色按钮
	var btn := Geom.Builder.new()
	btn.mat = _m("gate_btn", Color(0.92, 0.12, 0.10), 0.35)
	_add_cyl(btn, Vector3(96.4, 1.45, 35.0), Vector3(96.25, 1.45, 35.0), 0.16, 12)
	_add_cyl(btn, Vector3(96.42, 1.45, 35.0), Vector3(96.40, 1.45, 35.0), 0.20, 12)
	_add_visual(lv, btn)
	_sign(lv, Vector3(97.0, 2.1, 35.0), -PI * 0.5, "GATE", 1.2, 0.4,
		Color(0.94, 0.92, 0.84), Color(0.20, 0.10, 0.08))

	# 塔间吊桥
	_rope_bridge(lv, Vector3(116.0, 0, 18.0), Vector3(136.0, 0, 10.0), 6.6, 1.1)
	_rope_bridge(lv, Vector3(116.0, 0, 26.0), Vector3(136.0, 0, 48.0), 6.6, 1.1)

	# 攀岩墙：西墙上一块 6×4m 的板 + 彩色岩点
	var wall_panel := Geom.Builder.new()
	wall_panel.mat = _pbr(lv, "painted_metal_shutter", 2.0, Color(0.30, 0.34, 0.38))
	wall_panel.box(Vector3(96.2, 0.0, 8.0), Vector3(96.5, 4.4, 18.0))
	_add_visual(lv, wall_panel)
	var hold_mesh := SphereMesh.new()
	hold_mesh.radius = 0.09
	hold_mesh.height = 0.18
	hold_mesh.radial_segments = 6
	hold_mesh.rings = 4
	var hxfs := []
	var hcols := []
	var hcol := [
		Color(0.92, 0.24, 0.18), Color(0.96, 0.76, 0.12), Color(0.16, 0.46, 0.86),
		Color(0.20, 0.70, 0.34), Color(0.90, 0.44, 0.18),
	]
	for i in range(34):
		var hy := _rng.randf_range(0.6, 4.0)
		var hz := _rng.randf_range(8.4, 17.6)
		hxfs.append(Transform3D(Basis().scaled(Vector3(1.0, 0.7, 1.0)), Vector3(96.6, hy, hz)))
		hcols.append(hcol[_rng.randi() % hcol.size()])
	var hm := _m("hold", Color(1, 1, 1), 0.4)
	hm.vertex_color_use_as_albedo = true
	_multimesh(lv, hold_mesh, hxfs, hm, hcols, "climb_holds")
	# 攀岩绳
	var ropes := Geom.Builder.new()
	ropes.mat = _m("climb_rope", Color(0.82, 0.78, 0.60), 0.8)
	for z2 in [10.0, 12.5, 15.0]:
		_add_cyl(ropes, Vector3(97.0, 4.2, z2), Vector3(97.4, 0.4, z2 + 0.3), 0.025, 6)
	_add_visual(lv, ropes)

	# 攀爬网
	_rope_net(lv, Vector3(128.0, 0, 30.0), 6.0, 6.0, 2.6)

	# 螺旋滑梯
	var spb := PropBatch.new()
	spb.add("pg_spiral_slide", Vector3(104.0, 0.0, 40.0), PI * 0.5, false)
	spb.flush(lv)
	_block(101.4, 37.4, 106.6, 42.6)

	# 高处的灯盘
	var lamp_mesh := CylinderMesh.new()
	lamp_mesh.top_radius = 0.18
	lamp_mesh.bottom_radius = 0.75
	lamp_mesh.height = 0.35
	lamp_mesh.radial_segments = 14
	lamp_mesh.rings = 1
	var lamp_mat := _m("fort_lamp_shade", Color(0.30, 0.32, 0.34), 0.4, 0.0, 0.6)
	var bulb_mat := _m("fort_lamp_bulb", Color(1.0, 0.86, 0.60), 0.3, 3.2)
	for p2 in [Vector3(110.0, 12.0, 20.0), Vector3(122.0, 12.0, 40.0), Vector3(132.0, 11.0, 26.0)]:
		var shade := MeshInstance3D.new()
		shade.mesh = lamp_mesh
		shade.material_override = lamp_mat
		shade.position = p2
		lv.add_child(shade)
		var bulb := MeshInstance3D.new()
		var bs := SphereMesh.new()
		bs.radius = 0.16
		bs.height = 0.32
		bs.radial_segments = 10
		bs.rings = 6
		bulb.mesh = bs
		bulb.material_override = bulb_mat
		bulb.position = p2 + Vector3(0, -0.26, 0)
		lv.add_child(bulb)
		_add_cyl(Geom.Builder.new(), p2, p2 + Vector3(0, 1.0, 0), 0.02, 4)

	# 城堡灯光
	var fl := [
		[Vector3(110.0, 5.5, 18.0), Color(1.0, 0.52, 0.32)],
		[Vector3(130.0, 5.5, 40.0), Color(0.42, 0.62, 1.0)],
		[Vector3(120.0, 10.0, 50.0), Color(1.0, 0.82, 0.50)],
	]
	for item in fl:
		var l: OmniLight3D = lv._make_light(item[0], false)
		l.light_color = item[1]
		l.light_energy = 1.15
		l.omni_range = 16.0
	# 塔顶灯
	var top_l: OmniLight3D = lv._make_light(Vector3(116.0, 15.0, 22.0), true)
	top_l.light_color = Color(1.0, 0.86, 0.60)
	top_l.light_energy = 1.25
	top_l.omni_range = 18.0
	# 城门口暖光
	var gate_l: OmniLight3D = lv._make_light(Vector3(92.0, 3.0, 34.0), true)
	gate_l.light_color = Color(1.0, 0.82, 0.56)
	gate_l.light_energy = 1.05
	gate_l.omni_range = 13.0
	gate_l.shadow_enabled = true

	# 塔顶发光球
	var beacon := _m("beacon", Color(1.0, 0.62, 0.28), 0.3, 3.5)
	var bm2 := SphereMesh.new()
	bm2.radius = 0.22
	bm2.height = 0.44
	bm2.radial_segments = 10
	bm2.rings = 6
	var bmi := MeshInstance3D.new()
	bmi.mesh = bm2
	bmi.material_override = beacon
	bmi.position = Vector3(116.0, 16.6, 22.0)
	lv.add_child(bmi)

static func _tower_collision(lv, cx: float, cz: float, half: float, h: float, gate_south: bool) -> void:
	var t := 0.3
	_solid_box(lv, Vector3(cx - half, 0, cz - half), Vector3(cx + half, h, cz - half + t))
	_solid_box(lv, Vector3(cx - half, 0, cz + half - t), Vector3(cx + half, h, cz + half))
	_solid_box(lv, Vector3(cx - half, 0, cz - half), Vector3(cx - half + t, h, cz + half))
	_solid_box(lv, Vector3(cx + half - t, 0, cz - half), Vector3(cx + half, h, cz + half))
	if gate_south:
		# 南面留 2.4m 宽的门洞
		_solid_box(lv, Vector3(cx - half, 0, cz + half - t), Vector3(cx - 1.2, h, cz + half))
		_solid_box(lv, Vector3(cx + 1.2, 0, cz + half - t), Vector3(cx + half, h, cz + half))

static func _rope_bridge(lv, a: Vector3, b: Vector3, y: float, width: float) -> void:
	var n := 26
	var pts := []
	for i in range(n + 1):
		var t := float(i) / float(n)
		var p := a.lerp(b, t)
		p.y = y - sin(t * PI) * 0.85
		pts.append(p)
	var wood := Geom.Builder.new()
	wood.mat = _pbr(lv, "oak_wood_planks", 1.2, Color(0.60, 0.42, 0.26))
	var rope := Geom.Builder.new()
	rope.mat = _m("bridge_rope", Color(0.72, 0.64, 0.46), 0.85)
	for i in range(pts.size() - 1):
		var p0: Vector3 = pts[i]
		var p1: Vector3 = pts[i + 1]
		var dir := (p1 - p0).normalized()
		var basis := Basis(Vector3.UP, atan2(dir.x, dir.z))
		# 踏板
		_obox(wood, (p0 + p1) * 0.5, Vector3(width, 0.06, p0.distance_to(p1) * 0.92), basis)
		# 两侧绳
		for s in [-1.0, 1.0]:
			var off := basis * Vector3(s * width * 0.5, 0.02, 0)
			_add_cyl(rope, p0 + off + Vector3(0, 0.55, 0), p1 + off + Vector3(0, 0.55, 0), 0.022, 5)
			if i % 2 == 0:
				_add_cyl(rope, p0 + off + Vector3(0, 0.02, 0), p0 + off + Vector3(0, 0.55, 0), 0.016, 4)
	_add_visual(lv, wood)
	_add_visual(lv, rope)

static func _rope_net(lv, center: Vector3, w: float, d: float, h: float) -> void:
	var b := Geom.Builder.new()
	b.mat = _m("net_rope", Color(0.84, 0.78, 0.56), 0.85)
	var nx := 18
	var nz := 18
	for i in range(nx + 1):
		var x := center.x - w * 0.5 + w * float(i) / float(nx)
		_add_cyl(b, Vector3(x, 0.05, center.z - d * 0.5), Vector3(x, h, center.z + d * 0.5), 0.018, 4)
	for j in range(nz + 1):
		var z := center.z - d * 0.5 + d * float(j) / float(nz)
		_add_cyl(b, Vector3(center.x - w * 0.5, 0.05, z), Vector3(center.x + w * 0.5, h, z), 0.018, 4)
	_add_visual(lv, b)
	# 四根柱子
	var posts := Geom.Builder.new()
	posts.mat = _pbr(lv, "metal_plate", 1.0, Color(0.46, 0.48, 0.50))
	for sx in [-0.5, 0.5]:
		for sz in [-0.5, 0.5]:
			var px: float = center.x + w * float(sx)
			var pz: float = center.z + d * float(sz)
			_add_cyl(posts, Vector3(px, 0, pz), Vector3(px, h + 0.2, pz), 0.08, 8)
	_add_visual(lv, posts)
	_block(center.x - w * 0.5 - 0.2, center.z - d * 0.5 - 0.2,
		center.x + w * 0.5 + 0.2, center.z + d * 0.5 + 0.2)


# =====================================================================================
# The Lounges —— 休息区 / 出生点
# =====================================================================================

static func _lounge(lv) -> void:
	# 出生点脚下的彩色拼接地垫
	var mat := Geom.Builder.new()
	mat.mat = _rubber_floor_mat()
	mat.uv_scale = 1.0 / 8.0
	mat.box(Vector3(28.0, 0.020, 118.5), Vector3(68.0, 0.035, 138.5), 4)
	_add_visual(lv, mat, false)
	var edge := Geom.Builder.new()
	edge.mat = _m("lounge_mat_edge", Color(0.92, 0.72, 0.16), 0.6)
	edge.box(Vector3(27.7, 0.021, 118.2), Vector3(68.3, 0.040, 118.6))
	edge.box(Vector3(27.7, 0.021, 138.4), Vector3(68.3, 0.040, 138.8))
	edge.box(Vector3(27.7, 0.021, 118.6), Vector3(28.1, 0.040, 138.4))
	edge.box(Vector3(67.9, 0.021, 118.6), Vector3(68.3, 0.040, 138.4))
	_add_visual(lv, edge, false)

	# 广场洞口彩色门套
	var portal := Geom.Builder.new()
	portal.mat = _m("lounge_portal", Color(0.92, 0.24, 0.18), 0.45)
	portal.box(Vector3(55.4, 0.0, 105.45), Vector3(56.2, 5.3, 106.15))
	portal.box(Vector3(75.8, 0.0, 105.45), Vector3(76.6, 5.3, 106.15))
	portal.box(Vector3(55.4, 5.3, 105.45), Vector3(76.6, 5.72, 106.15))
	_add_visual(lv, portal)
	_block(55.2, 105.3, 56.4, 106.3)
	_block(75.6, 105.3, 76.8, 106.3)

	# 休息区球池招牌
	_sign(lv, Vector3(40.0, 2.1, 106.32), 0.0, "BALL PIT", 3.6, 0.9,
		Color(0.96, 0.74, 0.12), Color(0.16, 0.10, 0.04))
	# 池沿彩色包边，远处也能看清池子的边界
	var rim_y := Geom.Builder.new()
	rim_y.mat = _m("lounge_pit_rim_y", Color(0.96, 0.72, 0.12), 0.5)
	rim_y.box(Vector3(33.7, 0.10, 118.25), Vector3(46.3, 0.44, 118.34))
	rim_y.box(Vector3(33.7, 0.10, 107.66), Vector3(46.3, 0.44, 107.75))
	_add_visual(lv, rim_y, false)
	var rim_b := Geom.Builder.new()
	rim_b.mat = _m("lounge_pit_rim_b", Color(0.10, 0.34, 0.78), 0.5)
	rim_b.box(Vector3(46.25, 0.10, 107.75), Vector3(46.34, 0.44, 118.25))
	rim_b.box(Vector3(33.66, 0.10, 107.75), Vector3(33.75, 0.44, 118.25))
	_add_visual(lv, rim_b, false)

	# 彩色爬行管道入口：从广场穿过洞口，管口朝向出生点
	_tube_run(lv, [Vector3(58.0, 0.55, 100.0), Vector3(58.0, 0.55, 108.0)],
		"red", Vector3(0, 0, -1), true, 2)
	# 圆管口：外面一圈红色短筒 + 深色内膛 + 黄色抱箍，远看是圆的
	var mouth := Geom.Builder.new()
	mouth.mat = _m("lounge_tube_red", Color(0.86, 0.14, 0.12), 0.4)
	_add_cyl(mouth, Vector3(58.0, 1.15, 109.0), Vector3(58.0, 1.15, 108.0), 0.66, 16)
	_add_visual(lv, mouth, true)
	_cyl_mesh(lv, Vector3(58.0, 1.15, 108.0), Vector3(58.0, 1.15, 108.06), 0.58,
		_m("lounge_tube_dark", Color(0.035, 0.03, 0.03), 0.9), false)
	var collar := Geom.Builder.new()
	collar.mat = _m("lounge_tube_collar", Color(0.96, 0.76, 0.14), 0.4, 0.0, 0.2)
	_add_ring(collar, Vector3(58.0, 1.15, 108.98), Vector3.BACK, 0.66, 0.075, 16, 6)
	_add_visual(lv, collar)
	_sign(lv, Vector3(58.0, 2.55, 108.25), 0.0, "TUBES", 2.4, 0.6,
		Color(0.16, 0.40, 0.80), Color(0.98, 0.96, 0.88))

	# 卡座 + 餐桌 + 餐盘
	var pb := PropBatch.new()
	var booth_x := [20.0, 38.0, 60.0, 78.0]
	for x in booth_x:
		pb.add("pg_banquette", Vector3(x, 0.0, 141.0), PI, true)
		pb.add("pg_booth_table", Vector3(x, 0.0, 138.2), 0.0, true)
		_block(x - 1.5, 139.9, x + 1.5, 142.5)
		_block(x - 1.2, 137.2, x + 1.2, 139.2)
	pb.flush(lv)
	var food := PropBatch.new()
	for x in booth_x:
		food.add("pg_food_tray", Vector3(x, 0.76, 138.2), 0.0, false)
	food.add("pg_burger", Vector3(19.8, 0.83, 138.0), 0.0, false)
	food.add("pg_fries", Vector3(20.3, 0.83, 138.4), 0.3, false)
	food.add("pg_soda_cup", Vector3(38.4, 0.83, 138.0), 0.0, false)
	food.add("pg_burger", Vector3(59.8, 0.83, 138.1), 0.0, false)
	food.add("pg_soda_cup", Vector3(78.3, 0.83, 138.3), 0.0, false)
	food.flush(lv)

	# 售货机
	var vp := PropBatch.new()
	vp.add("pg_vending_textured", Vector3(94.9, 0.0, 112.0), -PI * 0.5, true)
	vp.add("pg_vending_b", Vector3(94.9, 0.0, 116.2), -PI * 0.5, true)
	vp.add("pg_vending", Vector3(1.7, 0.0, 126.0), PI * 0.5, true)
	vp.flush(lv)
	_block(94.3, 111.2, 95.5, 116.9)
	_block(1.1, 125.2, 2.3, 126.8)

	# FUN 门
	var door := Geom.Builder.new()
	door.mat = _m("fun_door", Color(0.16, 0.30, 0.62), 0.5)
	door.box(Vector3(47.2, 0.0, 143.70), Vector3(48.8, 2.5, 143.88))
	_add_visual(lv, door)
	var dframe := Geom.Builder.new()
	dframe.mat = _m("fun_frame", Color(0.96, 0.76, 0.14), 0.45)
	dframe.box(Vector3(46.9, 0.0, 143.62), Vector3(47.2, 2.8, 143.96))
	dframe.box(Vector3(48.8, 0.0, 143.62), Vector3(49.1, 2.8, 143.96))
	dframe.box(Vector3(46.9, 2.5, 143.62), Vector3(49.1, 2.9, 143.96))
	_add_visual(lv, dframe)
	_sign(lv, Vector3(48.0, 3.35, 143.50), PI, "FUN", 2.0, 0.7,
		Color(0.92, 0.24, 0.18), Color(1.0, 0.96, 0.86))

	# 气球簇：悬在休息区桁架下，细绳从气球嘴升到 z=110 桁架下弦（8.02m）
	_balloons(lv, [Vector3(52.0, 5.75, 111.4), Vector3(43.0, 5.45, 111.0)])

	# 彩旗 + 灯串
	_bunting_line(lv, Vector3(6.0, 7.05, 110.5), Vector3(90.0, 7.05, 110.5), 0.55, 46)
	_bunting_line(lv, Vector3(6.0, 6.95, 138.0), Vector3(90.0, 6.95, 138.0), 0.55, 46)
	_string_lights(lv, Vector3(4.0, 6.60, 118.0), Vector3(92.0, 6.60, 118.0), 0.90, 34)
	_string_lights(lv, Vector3(4.0, 6.60, 132.0), Vector3(92.0, 6.60, 132.0), 0.90, 34)

	# 暖白主灯，能量压低避免过曝
	var warm := [
		Vector3(16.0, 6.7, 116.0), Vector3(40.0, 6.7, 116.0),
		Vector3(64.0, 6.7, 116.0), Vector3(88.0, 6.7, 116.0),
		Vector3(16.0, 6.7, 134.0), Vector3(40.0, 6.7, 134.0),
		Vector3(64.0, 6.7, 134.0), Vector3(88.0, 6.7, 134.0),
	]
	for p in warm:
		var l: OmniLight3D = lv._make_light(p, false)
		l.light_color = Color(1.0, 0.90, 0.74)
		l.light_energy = 1.08
		l.omni_range = 18.0
	# 高顶补光：让桁架和浅色顶板在出生视角里读得出来
	for hp in [Vector3(40.0, 7.75, 124.0), Vector3(64.0, 7.75, 136.0)]:
		var hl: OmniLight3D = lv._make_light(hp, false)
		hl.light_color = Color(1.0, 0.95, 0.86)
		hl.light_energy = 0.75
		hl.omni_range = 16.0
	var pit_l: OmniLight3D = lv._make_light(Vector3(40.0, 3.2, 112.0), false)
	pit_l.light_color = Color(1.0, 0.84, 0.60)
	pit_l.light_energy = 1.00
	pit_l.omni_range = 10.0
	var tube_l: OmniLight3D = lv._make_light(Vector3(58.0, 1.45, 108.6), false)
	tube_l.light_color = Color(0.40, 0.72, 1.0)
	tube_l.light_energy = 0.70
	tube_l.omni_range = 5.0
	# 洞口门槛补光：避免从休息区看过去地面是一块死黑
	for tp2 in [Vector3(60.0, 2.4, 109.2), Vector3(72.0, 2.4, 109.2)]:
		var th_l: OmniLight3D = lv._make_light(tp2, false)
		th_l.light_color = Color(1.0, 0.88, 0.70)
		th_l.light_energy = 1.15
		th_l.omni_range = 9.0
	var accents := [
		[Vector3(58.0, 2.2, 108.5), Color(0.35, 0.72, 1.0), 0.55, 7.0],
		[Vector3(40.0, 2.0, 113.0), Color(1.0, 0.45, 0.70), 0.45, 6.0],
	]
	for a in accents:
		var l2: OmniLight3D = lv._make_light(a[0], false)
		l2.light_color = a[1]
		l2.light_energy = a[2]
		l2.omni_range = a[3]

# =====================================================================================
# The Plaza —— 中央广场
# =====================================================================================

static func _plaza(lv) -> void:
	# 地面拼色：2 米见方的彩色橡胶块
	var tile_mats := [
		_m("plaza_red", Color(0.78, 0.16, 0.13), 0.7),
		_m("plaza_yellow", Color(0.92, 0.70, 0.12), 0.7),
		_m("plaza_blue", Color(0.12, 0.34, 0.66), 0.7),
		_m("plaza_green", Color(0.14, 0.50, 0.26), 0.7),
	]
	var bs := []
	for i in range(tile_mats.size()):
		var b := Geom.Builder.new()
		b.mat = tile_mats[i]
		bs.append(b)
	var tx := 56.0
	while tx < 88.0:
		var tz := 68.0
		while tz < 100.0:
			var ci := int((tx - 56.0) / 2.0)
			var cj := int((tz - 68.0) / 2.0)
			var b: Geom.Builder = bs[(ci + cj * 3) % bs.size()]
			b.box(Vector3(tx, 0.018, tz), Vector3(tx + 2.0, 0.032, tz + 2.0), 4)
			tz += 2.0
		tx += 2.0
	for b in bs:
		_add_visual(lv, b, false)

	# 中央旋转木马装饰
	_cyl_mesh(lv, Vector3(78.0, 0.0, 84.0), Vector3(78.0, 0.35, 84.0), 3.0,
		_m("carousel_base", Color(0.92, 0.72, 0.12), 0.55), true)
	_cyl_mesh(lv, Vector3(78.0, 0.35, 84.0), Vector3(78.0, 5.15, 84.0), 0.18,
		_m("carousel_pole", Color(0.86, 0.22, 0.16), 0.4, 0.0, 0.3), true)
	var canopy := CylinderMesh.new()
	canopy.top_radius = 0.30
	canopy.bottom_radius = 3.40
	canopy.height = 1.0
	canopy.radial_segments = 16
	canopy.rings = 1
	var cm := MeshInstance3D.new()
	cm.mesh = canopy
	cm.material_override = _m("carousel_canopy", Color(0.88, 0.18, 0.14), 0.45)
	cm.position = Vector3(78.0, 5.15, 84.0)
	lv.add_child(cm)
	var ring := Geom.Builder.new()
	ring.mat = _m("carousel_ring", Color(0.96, 0.76, 0.14), 0.4, 0.0, 0.3)
	_add_ring(ring, Vector3(78.0, 4.70, 84.0), Vector3.UP, 3.30, 0.08, 20, 6)
	_add_visual(lv, ring)

	var flags := Geom.Builder.new()
	flags.use_col = true
	var fm := _m("vc_flags", Color.WHITE, 0.65, 0.0, 0.0, 1.0, true)
	fm.vertex_color_use_as_albedo = true
	flags.mat = fm
	var fcols := [
		Color(0.92, 0.18, 0.14), Color(0.96, 0.74, 0.10),
		Color(0.12, 0.42, 0.82), Color(0.14, 0.62, 0.30),
	]
	for i in range(8):
		var ang := TAU * float(i) / 8.0
		var p := Vector3(78.0 + cos(ang) * 3.25, 4.68, 84.0 + sin(ang) * 3.25)
		var side := Vector3(-sin(ang), 0.0, cos(ang)) * 0.30
		var tip := p + Vector3(cos(ang) * 0.45, 0.0, sin(ang) * 0.45) + Vector3.DOWN * 0.62
		var nrm := Vector3(cos(ang), 0.0, sin(ang))
		flags.base_col = fcols[i % fcols.size()]
		flags.triangle(p - side, p + side, tip, nrm)
		flags.triangle(p + side, p - side, tip, -nrm)
	_add_visual(lv, flags, false)

	var bench := Geom.Builder.new()
	bench.mat = _m("carousel_bench", Color(0.16, 0.42, 0.72), 0.5)
	for i in range(4):
		var ang := TAU * float(i) / 4.0 + PI * 0.25
		var bx := 78.0 + cos(ang) * 1.7
		var bz := 84.0 + sin(ang) * 1.7
		_obox(bench, Vector3(bx, 0.55, bz), Vector3(1.2, 0.10, 0.42),
			Basis(Vector3.UP, -ang))
		_obox(bench, Vector3(bx, 0.28, bz), Vector3(0.10, 0.55, 0.36),
			Basis(Vector3.UP, -ang))
	_add_visual(lv, bench)
	_block(74.8, 80.8, 81.2, 87.2)

	# 城堡预览：从出生点透过洞口能看到塔楼轮廓
	# 用亮色程序化塔楼做预览：导入模型偏暗，远看会糊成一块黑。
	var towers := [
		[Vector3(64.0, 0.0, 101.6), 2.15, 7.4, Color(0.86, 0.16, 0.14), Color(0.98, 0.76, 0.12)],
		[Vector3(59.0, 0.0, 101.6), 1.55, 5.4, Color(0.12, 0.40, 0.80), Color(0.96, 0.36, 0.12)],
		[Vector3(69.0, 0.0, 101.6), 1.55, 5.4, Color(0.12, 0.58, 0.28), Color(0.96, 0.76, 0.14)],
	]
	for tw in towers:
		var tp: Vector3 = tw[0]
		var tr: float = tw[1]
		var th: float = tw[2]
		var body_col: Color = tw[3]
		var roof_col: Color = tw[4]
		var bm2 := _m("preview_tower_" + body_col.to_html(false), body_col, 0.42, 0.0, 0.08)
		_cyl_mesh(lv, tp, tp + Vector3.UP * (th * 0.62), tr, bm2, true)
		var upper := _m("preview_tower_up_" + roof_col.to_html(false), roof_col, 0.42, 0.0, 0.08)
		_cyl_mesh(lv, tp + Vector3.UP * (th * 0.62), tp + Vector3.UP * th, tr * 0.92, upper, false)
		var roof := CylinderMesh.new()
		roof.top_radius = 0.06
		roof.bottom_radius = tr + 0.30
		roof.height = 1.7
		roof.radial_segments = 12
		roof.rings = 1
		var rmi := MeshInstance3D.new()
		rmi.mesh = roof
		rmi.material_override = _m("preview_roof_" + roof_col.to_html(false), roof_col, 0.4)
		rmi.position = tp + Vector3.UP * (th + 0.85)
		lv.add_child(rmi)
	_block(64.8, 99.0, 83.2, 104.0)
	for cx in [68.0, 80.0]:
		var castle_l: OmniLight3D = lv._make_light(Vector3(cx, 3.6, 104.2), false)
		castle_l.light_color = Color(1.0, 0.74, 0.44)
		castle_l.light_energy = 1.25
		castle_l.omni_range = 13.0
	# 洞口内侧补光：让城堡正面从休息区看过去有颜色，而不是一团黑
	for cx2 in [62.0, 70.0, 78.0]:
		var inner_l: OmniLight3D = lv._make_light(Vector3(cx2, 2.6, 103.8), false)
		inner_l.light_color = Color(1.0, 0.86, 0.66)
		inner_l.light_energy = 1.6
		inner_l.omni_range = 12.0

	# 指示牌柱
	_cyl_mesh(lv, Vector3(62.0, 0.0, 96.0), Vector3(62.0, 3.6, 96.0), 0.07,
		_m("signpost", Color(0.35, 0.30, 0.26), 0.6), true)
	_sign(lv, Vector3(62.0, 3.15, 96.05), 0.0, "PITS  ↑", 2.2, 0.42,
		Color(0.96, 0.74, 0.12), Color(0.14, 0.08, 0.03))
	_sign(lv, Vector3(62.0, 2.65, 96.05), 0.0, "FORTRESS  →", 2.6, 0.42,
		Color(0.72, 0.14, 0.14), Color(1.0, 0.94, 0.82))
	_sign(lv, Vector3(62.0, 2.15, 96.05), 0.0, "TUBES  ←", 2.2, 0.42,
		Color(0.16, 0.40, 0.80), Color(0.98, 0.96, 0.88))
	_sign(lv, Vector3(62.0, 1.65, 96.05), 0.0, "LOUNGE  ↓", 2.4, 0.42,
		Color(0.16, 0.50, 0.28), Color(0.98, 0.96, 0.88))
	_block(61.5, 95.5, 62.5, 96.5)

	# 柱间彩旗
	_bunting_line(lv, Vector3(48.0, 5.0, 72.0), Vector3(88.0, 5.0, 72.0), 0.40, 34)
	_bunting_line(lv, Vector3(48.0, 5.0, 88.0), Vector3(88.0, 5.0, 88.0), 0.40, 34)

	var pls := [
		Vector3(56.0, 4.9, 66.0), Vector3(80.0, 4.9, 66.0),
		Vector3(56.0, 4.9, 96.0), Vector3(80.0, 4.9, 96.0),
		Vector3(68.0, 4.9, 82.0),
	]
	for p in pls:
		var l: OmniLight3D = lv._make_light(p, false)
		l.light_color = Color(1.0, 0.90, 0.74)
		l.light_energy = 0.85
		l.omni_range = 13.0
	var cl: OmniLight3D = lv._make_light(Vector3(78.0, 4.4, 84.0), false)
	cl.light_color = Color(1.0, 0.72, 0.38)
	cl.light_energy = 0.95
	cl.omni_range = 10.0

# =====================================================================================
# The Labyrinths —— 软包迷宫 + 顶部铁丝网 + 秋千/跷跷板/转盘
# =====================================================================================

static func _labyrinth(lv) -> void:
	var segs := [
		[Vector3(106.0, 0.0, 62.0), Vector3(106.0, 0.0, 76.0)],
		[Vector3(106.0, 0.0, 86.0), Vector3(106.0, 0.0, 102.0)],
		[Vector3(114.0, 0.0, 62.0), Vector3(114.0, 0.0, 72.0)],
		[Vector3(114.0, 0.0, 88.0), Vector3(114.0, 0.0, 100.0)],
		[Vector3(122.0, 0.0, 64.0), Vector3(122.0, 0.0, 84.0)],
		[Vector3(122.0, 0.0, 90.0), Vector3(122.0, 0.0, 102.0)],
		[Vector3(130.0, 0.0, 62.0), Vector3(130.0, 0.0, 74.0)],
		[Vector3(130.0, 0.0, 84.0), Vector3(130.0, 0.0, 96.0)],
		[Vector3(138.0, 0.0, 68.0), Vector3(138.0, 0.0, 102.0)],
		[Vector3(100.0, 0.0, 62.0), Vector3(108.0, 0.0, 62.0)],
		[Vector3(116.0, 0.0, 74.0), Vector3(124.0, 0.0, 74.0)],
		[Vector3(124.0, 0.0, 86.0), Vector3(132.0, 0.0, 86.0)],
		[Vector3(132.0, 0.0, 94.0), Vector3(142.0, 0.0, 94.0)],
		[Vector3(100.0, 0.0, 102.0), Vector3(112.0, 0.0, 102.0)],
	]
	var cmsh := _cushion_mesh(2, 0.30, 0.10)
	var xfs := []
	var cols := []
	var palette := [
		Color(0.92, 0.20, 0.16), Color(0.96, 0.74, 0.10), Color(0.12, 0.42, 0.82),
		Color(0.14, 0.62, 0.30), Color(0.92, 0.48, 0.14), Color(0.62, 0.24, 0.68),
	]
	var caps := Geom.Builder.new()
	caps.mat = _m("maze_cap", Color(0.20, 0.48, 0.30), 0.6)
	var wi := 0
	for s in segs:
		var a: Vector3 = s[0]
		var b: Vector3 = s[1]
		var d := b - a
		var L := d.length()
		if L < 0.1:
			continue
		var dir := d / L
		var yaw := atan2(dir.x, dir.z)
		var n := maxi(1, int(round(L / 2.0)))
		var seg_len := L / float(n)
		for k in range(n):
			var p := a + dir * (seg_len * (float(k) + 0.5))
			var xf := Transform3D(
				Basis(Vector3.UP, yaw).scaled(Vector3(seg_len - 0.04, 2.35, 0.34)),
				Vector3(p.x, 1.18, p.z))
			xfs.append(xf)
			cols.append(palette[wi % palette.size()])
			wi += 1
		_add_cyl(caps, a + Vector3(0, 2.38, 0), b + Vector3(0, 2.38, 0), 0.09, 6)
		_solid_box(lv, Vector3(minf(a.x, b.x) - 0.22, 0.0, minf(a.z, b.z) - 0.22),
			Vector3(maxf(a.x, b.x) + 0.22, 2.4, maxf(a.z, b.z) + 0.22))
		_block(minf(a.x, b.x) - 0.3, minf(a.z, b.z) - 0.3,
			maxf(a.x, b.x) + 0.3, maxf(a.z, b.z) + 0.3)
	_multi(lv, cmsh, xfs, cols, "maze_walls")
	_add_visual(lv, caps)

	# 顶部铁丝网
	var wire := Geom.Builder.new()
	wire.mat = _m("maze_wire", Color(0.42, 0.44, 0.40), 0.55, 0.0, 0.5)
	var wx := 100.0
	while wx <= 142.0:
		_add_cyl(wire, Vector3(wx, 3.25, 60.0), Vector3(wx, 3.25, 104.0), 0.012, 4)
		wx += 2.5
	var wz := 60.0
	while wz <= 104.0:
		_add_cyl(wire, Vector3(100.0, 3.25, wz), Vector3(142.0, 3.25, wz), 0.012, 4)
		wz += 2.5
	_add_cyl(wire, Vector3(100.0, 3.25, 60.0), Vector3(142.0, 3.25, 60.0), 0.03, 6)
	_add_cyl(wire, Vector3(100.0, 3.25, 104.0), Vector3(142.0, 3.25, 104.0), 0.03, 6)
	_add_cyl(wire, Vector3(100.0, 3.25, 60.0), Vector3(100.0, 3.25, 104.0), 0.03, 6)
	_add_cyl(wire, Vector3(142.0, 3.25, 60.0), Vector3(142.0, 3.25, 104.0), 0.03, 6)
	_add_visual(lv, wire, false)

	# 软垫
	var mats := Geom.Builder.new()
	mats.mat = _pbr(lv, "rubber_tiles", 1.2, Color(0.20, 0.46, 0.30))
	mats.box(Vector3(107.0, 0.020, 79.0), Vector3(113.0, 0.035, 85.0), 4)
	mats.box(Vector3(125.0, 0.020, 75.0), Vector3(131.0, 0.035, 81.0), 4)
	mats.box(Vector3(131.0, 0.020, 60.0), Vector3(137.0, 0.035, 68.0), 4)
	mats.box(Vector3(97.0, 0.020, 93.0), Vector3(103.0, 0.035, 99.0), 4)
	_add_visual(lv, mats, false)

	# 秋千 / 跷跷板 / 转盘 / 攀爬架
	var pb := PropBatch.new()
	pb.add("pg_swing_set", Vector3(110.0, 0.0, 82.0), 0.0, true)
	pb.add("pg_seesaw", Vector3(128.0, 0.0, 78.0), PI * 0.5, true)
	pb.add("pg_merry_go_round", Vector3(134.0, 0.0, 64.0), 0.0, true)
	pb.add("pg_monkey_bars", Vector3(100.0, 0.0, 96.0), PI * 0.5, true)
	pb.add("pg_soft_blocks", Vector3(118.0, 0.0, 68.0), 0.3, true)
	pb.add("pg_soft_blocks", Vector3(124.0, 0.0, 100.0), 1.2, true)
	pb.flush(lv)
	_block(107.4, 80.4, 112.6, 83.6)
	_block(126.2, 76.2, 129.8, 79.8)
	_block(131.2, 61.2, 136.8, 66.8)
	_block(98.4, 93.4, 101.6, 98.6)
	_block(117.0, 67.0, 119.0, 69.0)
	_block(123.0, 99.0, 125.0, 101.0)

	_sign(lv, Vector3(95.75, 4.9, 79.0), -PI * 0.5, "THE LABYRINTHS", 5.0, 1.1,
		Color(0.12, 0.34, 0.20), Color(0.96, 0.94, 0.84))

	var lls := [
		[Vector3(104.0, 3.6, 66.0), Color(1.0, 0.86, 0.62)],
		[Vector3(120.0, 3.6, 80.0), Color(1.0, 0.90, 0.72)],
		[Vector3(136.0, 3.6, 90.0), Color(0.55, 0.72, 1.0)],
		[Vector3(110.0, 3.6, 100.0), Color(1.0, 0.70, 0.42)],
	]
	for item in lls:
		var l: OmniLight3D = lv._make_light(item[0], false)
		l.light_color = item[1]
		l.light_energy = 0.85
		l.omni_range = 11.0

# =====================================================================================
# Toddler Zone —— 第二个球池边的软包积木 / 小滑梯 / 攀爬架
# =====================================================================================

static func _toddler(lv) -> void:
	# 低矮软包围栏，南侧留 4 米入口
	var fence := Geom.Builder.new()
	fence.mat = _pbr(lv, "fabric_leather_01", 1.0, Color(0.16, 0.46, 0.78))
	fence.box(Vector3(22.0, 0.0, 60.0), Vector3(42.0, 1.0, 60.25))
	fence.box(Vector3(22.0, 0.0, 60.0), Vector3(22.25, 1.0, 90.0))
	fence.box(Vector3(41.75, 0.0, 60.0), Vector3(42.0, 1.0, 90.0))
	fence.box(Vector3(22.0, 0.0, 89.75), Vector3(28.0, 1.0, 90.0))
	fence.box(Vector3(32.0, 0.0, 89.75), Vector3(42.0, 1.0, 90.0))
	_add_solid(lv, fence)
	_block(21.7, 59.7, 42.3, 60.5)
	_block(21.7, 59.7, 22.5, 90.3)
	_block(41.5, 59.7, 42.3, 90.3)
	_block(21.7, 89.5, 28.3, 90.3)
	_block(31.7, 89.5, 42.3, 90.3)

	var cap := Geom.Builder.new()
	cap.mat = _m("toddler_cap", Color(0.96, 0.72, 0.12), 0.5)
	_add_cyl(cap, Vector3(22.0, 1.05, 60.12), Vector3(42.0, 1.05, 60.12), 0.10, 8)
	_add_cyl(cap, Vector3(22.0, 1.05, 89.88), Vector3(28.0, 1.05, 89.88), 0.10, 8)
	_add_cyl(cap, Vector3(32.0, 1.05, 89.88), Vector3(42.0, 1.05, 89.88), 0.10, 8)
	_add_cyl(cap, Vector3(22.12, 1.05, 60.0), Vector3(22.12, 1.05, 90.0), 0.10, 8)
	_add_cyl(cap, Vector3(41.88, 1.05, 60.0), Vector3(41.88, 1.05, 90.0), 0.10, 8)
	_add_visual(lv, cap)

	# 围栏内的彩色软垫
	var mat := Geom.Builder.new()
	mat.mat = _rubber_floor_mat()
	mat.uv_scale = 1.0 / 8.0
	mat.box(Vector3(22.3, 0.022, 60.3), Vector3(41.7, 0.040, 89.7), 4)
	_add_visual(lv, mat, false)

	var pb := PropBatch.new()
	pb.add("pg_soft_blocks", Vector3(26.0, 0.0, 64.0), 0.4, true)
	pb.add("pg_soft_blocks", Vector3(36.0, 0.0, 66.0), 1.8, true)
	pb.add("pg_soft_blocks", Vector3(26.0, 0.0, 86.0), 3.1, true)
	pb.add("pg_slide_small", Vector3(36.0, 0.0, 80.0), -PI * 0.5, true)
	pb.add("pg_play_structure", Vector3(30.0, 0.0, 96.0), PI * 0.5, true)
	pb.add("pg_jungle_gym", Vector3(10.0, 0.0, 96.0), 0.0, true)
	pb.flush(lv)
	_block(24.8, 62.8, 27.2, 65.2)
	_block(34.8, 64.8, 37.2, 67.2)
	_block(24.8, 84.8, 27.2, 87.2)
	_block(34.2, 78.2, 37.8, 81.8)
	_block(26.2, 92.2, 33.8, 99.8)
	_block(8.2, 93.2, 11.8, 98.8)

	_sign(lv, Vector3(44.15, 5.0, 80.0), PI * 0.5, "TODDLER ZONE", 4.6, 1.0,
		Color(0.16, 0.50, 0.28), Color(0.98, 0.96, 0.88))

	var tls := [
		[Vector3(10.0, 4.1, 70.0), Color(1.0, 0.86, 0.62)],
		[Vector3(28.0, 4.1, 78.0), Color(1.0, 0.90, 0.72)],
		[Vector3(20.0, 4.1, 96.0), Color(0.60, 0.78, 1.0)],
	]
	for item in tls:
		var l: OmniLight3D = lv._make_light(item[0], false)
		l.light_color = item[1]
		l.light_energy = 0.85
		l.omni_range = 12.0

# =====================================================================================
# Staff Only —— 混凝土后场
# =====================================================================================

static func _service(lv) -> void:
	var pb := PropBatch.new()
	for i in range(6):
		pb.add("prop_shelf_metal", Vector3(100.5 + float(i) * 1.15, 0.0, 106.8), 0.0, true)
	for i in range(4):
		pb.add("prop_shelf_metal", Vector3(143.55, 0.0, 112.0 + float(i) * 1.15), PI * 0.5, true)
	pb.flush(lv)
	_block(99.8, 106.5, 107.6, 107.2)
	_block(143.1, 111.2, 143.9, 116.6)

	# 纸箱用简单盒体堆叠，导入模型面数太高，后场不需要那种细节。
	var card := Geom.Builder.new()
	card.mat = _m("cardboard", Color(0.60, 0.45, 0.28), 0.88)
	var tape := Geom.Builder.new()
	tape.mat = _m("cardboard_tape", Color(0.80, 0.68, 0.44), 0.72)
	var box_spots: Array = []
	for i in range(16):
		box_spots.append([_rng.randf_range(100.0, 140.0), _rng.randf_range(110.0, 140.0),
			0.5 if i % 5 == 0 else 0.0])
	for i in range(6):
		box_spots.append([100.6 + float(i) * 1.15, 106.8, 1.2])
	for spot in box_spots:
		var px: float = spot[0]
		var pz: float = spot[1]
		var py: float = spot[2]
		var yaw := _rng.randf() * TAU
		var bw := _rng.randf_range(0.62, 0.82)
		var bh := _rng.randf_range(0.42, 0.58)
		var bd := _rng.randf_range(0.52, 0.70)
		var basis := Basis(Vector3.UP, yaw)
		var center := Vector3(px, py + bh * 0.5, pz)
		_obox(card, center, Vector3(bw, bh, bd), basis)
		_obox(tape, center + Vector3.UP * (bh * 0.5 + 0.006),
			Vector3(bw * 0.96, 0.012, 0.11), basis)
	_add_visual(lv, card)
	_add_visual(lv, tape, false)

	# 后场工作台
	var desk := Geom.Builder.new()
	desk.mat = _pbr(lv, "metal_plate", 1.0, Color(0.42, 0.43, 0.44))
	desk.box(Vector3(110.0, 0.0, 116.0), Vector3(114.0, 0.9, 117.0))
	_add_solid(lv, desk)
	_block(109.7, 115.7, 114.3, 117.3)

	# 通往 L0 的木门
	var door := Geom.Builder.new()
	door.mat = _pbr(lv, "oak_wood_planks", 1.2, Color(0.46, 0.30, 0.18))
	door.box(Vector3(143.52, 0.0, 125.2), Vector3(143.70, 2.2, 126.8))
	_add_visual(lv, door)
	var frame := Geom.Builder.new()
	frame.mat = _m("service_frame", Color(0.30, 0.28, 0.25), 0.6)
	frame.box(Vector3(143.42, 0.0, 124.9), Vector3(143.78, 2.4, 125.2))
	frame.box(Vector3(143.42, 0.0, 126.8), Vector3(143.78, 2.4, 127.1))
	frame.box(Vector3(143.42, 2.2, 124.9), Vector3(143.78, 2.45, 127.1))
	_add_visual(lv, frame)
	_sign(lv, Vector3(143.36, 2.9, 126.0), -PI * 0.5, "L0", 1.2, 0.55,
		Color(0.94, 0.92, 0.84), Color(0.16, 0.10, 0.06))
	_sign(lv, Vector3(95.78, 2.6, 118.0), -PI * 0.5, "STAFF ONLY", 3.4, 0.8,
		Color(0.90, 0.86, 0.72), Color(0.42, 0.10, 0.06))

	# 荧光灯管
	var fx := Geom.Builder.new()
	fx.mat = _m("service_tube", Color(0.92, 0.96, 1.0), 0.3, 1.4)
	var tube_pos := [
		Vector3(106.0, 3.1, 112.0), Vector3(120.0, 3.1, 112.0), Vector3(134.0, 3.1, 112.0),
		Vector3(106.0, 3.1, 132.0), Vector3(120.0, 3.1, 132.0), Vector3(134.0, 3.1, 132.0),
	]
	for p in tube_pos:
		var q: Vector3 = p
		fx.box(q - Vector3(0.9, 0.03, 0.08), q + Vector3(0.9, 0.03, 0.08))
	_add_visual(lv, fx, false)

	var sls := [
		Vector3(112.0, 2.85, 112.0), Vector3(128.0, 2.85, 112.0), Vector3(120.0, 2.85, 132.0),
	]
	for p in sls:
		var l: OmniLight3D = lv._make_light(p, false)
		l.light_color = Color(0.86, 0.92, 1.0)
		l.light_energy = 0.80
		l.omni_range = 9.0
	var dl: OmniLight3D = lv._make_light(Vector3(142.0, 2.8, 126.0), false)
	dl.light_color = Color(1.0, 0.82, 0.56)
	dl.light_energy = 0.70
	dl.omni_range = 5.0

# =====================================================================================
# 通用装饰
# =====================================================================================

static func _decor(lv) -> void:
	# 洞口上方的巨幅招牌
	_sign(lv, Vector3(60.0, 6.42, 106.34), 0.0, "PLAYLAND", 9.2, 1.15,
		Color(0.92, 0.24, 0.18), Color(1.0, 0.95, 0.82))

	# 墙上海报
	_sign(lv, Vector3(0.15, 4.6, 124.0), PI * 0.5, "PLAY SAFE", 3.2, 0.9,
		Color(0.96, 0.74, 0.12), Color(0.16, 0.10, 0.04))
	_sign(lv, Vector3(95.85, 4.6, 132.0), -PI * 0.5, "NO RUNNING", 3.4, 0.9,
		Color(0.16, 0.40, 0.80), Color(0.98, 0.96, 0.88))

	# 地面贴纸箭头
	var dec := Geom.Builder.new()
	dec.mat = _m("floor_decal_y", Color(0.96, 0.74, 0.12), 0.6, 0.15)
	dec.box(Vector3(51.4, 0.046, 115.0), Vector3(52.6, 0.052, 117.0))
	_obox(dec, Vector3(50.9, 0.049, 116.7), Vector3(1.8, 0.006, 0.28), Basis(Vector3.UP, -0.7))
	_obox(dec, Vector3(53.1, 0.049, 116.7), Vector3(1.8, 0.006, 0.28), Basis(Vector3.UP, 0.7))
	_add_visual(lv, dec, false)

	var dec2 := Geom.Builder.new()
	dec2.mat = _m("floor_decal_b", Color(0.12, 0.42, 0.82), 0.6, 0.15)
	dec2.box(Vector3(48.0, 0.046, 119.2), Vector3(50.0, 0.052, 120.0))
	_obox(dec2, Vector3(48.4, 0.049, 118.7), Vector3(1.2, 0.006, 0.26), Basis(Vector3.UP, 0.9))
	_obox(dec2, Vector3(48.4, 0.049, 120.5), Vector3(1.2, 0.006, 0.26), Basis(Vector3.UP, -0.9))
	_add_visual(lv, dec2, false)

	# 散落的小球玩具
	var toy := SphereMesh.new()
	toy.radius = 0.09
	toy.height = 0.18
	toy.radial_segments = 8
	toy.rings = 4
	var xfs := []
	var cols := []
	var areas := [
		Rect2(2.0, 60.0, 40.0, 40.0),
		Rect2(20.0, 110.0, 48.0, 26.0),
		Rect2(100.0, 62.0, 38.0, 40.0),
	]
	var tcols := [
		Color(0.90, 0.12, 0.11), Color(0.97, 0.76, 0.10), Color(0.10, 0.34, 0.82),
		Color(0.10, 0.66, 0.30), Color(0.94, 0.48, 0.10),
	]
	for i in range(30):
		var r: Rect2 = areas[i % areas.size()]
		var px := _rng.randf_range(r.position.x, r.position.x + r.size.x)
		var pz := _rng.randf_range(r.position.y, r.position.y + r.size.y)
		var s := _rng.randf_range(0.8, 1.3)
		xfs.append(Transform3D(Basis().scaled(Vector3(s, s, s)), Vector3(px, 0.09 * s, pz)))
		cols.append(tcols[i % tcols.size()])
	var tm := _m("toy_ball", Color.WHITE, 0.30)
	tm.vertex_color_use_as_albedo = true
	_multimesh(lv, toy, xfs, tm, cols, "loose_toys")

# =====================================================================================
# 工具：招牌 / 快速网格 / 走点 / 统计
# =====================================================================================

static func _sign(lv, pos: Vector3, yaw: float, text: String, width: float, height: float,
		bg: Color, fg: Color) -> void:
	var basis := Basis(Vector3.UP, yaw)
	var frame := Geom.Builder.new()
	frame.mat = _m("sign_frame", Color(0.95, 0.94, 0.88), 0.55)
	_obox(frame, pos, Vector3(width + 0.18, height + 0.18, 0.10), basis)
	_add_visual(lv, frame, false)
	var panel := Geom.Builder.new()
	panel.mat = _m("sign_panel_" + bg.to_html(false), bg, 0.5, 0.12)
	_obox(panel, pos + basis * Vector3(0.0, 0.0, 0.04), Vector3(width, height, 0.06), basis)
	_add_visual(lv, panel, false)
	var lb := Label3D.new()
	lb.text = text
	lb.font_size = 64
	lb.pixel_size = height / 96.0
	lb.modulate = fg
	lb.outline_size = 10
	lb.outline_modulate = Color(0.0, 0.0, 0.0, 0.55) if fg.get_luminance() > 0.55 else Color(1.0, 1.0, 1.0, 0.45)
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lb.double_sided = false
	lb.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	lb.no_depth_test = false
	lb.position = pos + basis * Vector3(0.0, 0.0, 0.09)
	lb.rotation.y = yaw
	lv.add_child(lb)

static func _cyl_mesh(lv, a: Vector3, c: Vector3, r: float, mat: Material, collide := false) -> void:
	var d := c - a
	var L := d.length()
	if L < 0.01:
		return
	var mesh := CylinderMesh.new()
	mesh.top_radius = r
	mesh.bottom_radius = r
	mesh.height = L
	mesh.radial_segments = 12
	mesh.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.transform = Transform3D(_basis_from_y(d), (a + c) * 0.5)
	lv.add_child(mi)
	if collide:
		var body := Geom.box_body(Vector3(r * 2.0, L, r * 2.0))
		body.position = (a + c) * 0.5
		lv.add_child(body)

static func _sphere_mesh(lv, center: Vector3, r: float, mat: Material) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = r
	mesh.height = r * 2.0
	mesh.radial_segments = 12
	mesh.rings = 8
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = center
	lv.add_child(mi)

static func _pt_in_pits(x: float, z: float) -> bool:
	if x > PIT_X0 - 0.4 and x < PIT_X1 + 0.4 and z > PIT_Z0 - 0.4 and z < PIT_Z1 + 0.4:
		return true
	if x > TOD_PIT_X0 - 0.4 and x < TOD_PIT_X1 + 0.4 and z > TOD_PIT_Z0 - 0.4 and z < TOD_PIT_Z1 + 0.4:
		return true
	if x > LOU_PIT_X0 - 0.4 and x < LOU_PIT_X1 + 0.4 and z > LOU_PIT_Z0 - 0.4 and z < LOU_PIT_Z1 + 0.4:
		return true
	return false

static func _fill_walk_pts(lv) -> void:
	var cw: int = int(lv.W)
	var ch: int = int(lv.H)
	for i in range(cw):
		for j in range(ch):
			var p: Vector3 = lv._cell(i, j)
			if _pt_in_pits(p.x, p.z):
				continue
			var blocked := false
			for r in _blockers:
				var rr: Rect2 = r
				if rr.grow(0.15).has_point(Vector2(p.x, p.z)):
					blocked = true
					break
			if blocked:
				continue
			lv.walk_pts.append(Vector3(p.x, 0.0, p.z))

static func _stats(lv) -> void:
	var meshes := 0
	var tris := 0
	for c in lv.get_children():
		if c is MultiMeshInstance3D:
			var mmi: MultiMeshInstance3D = c
			var mm: MultiMesh = mmi.multimesh
			if mm != null and mm.mesh != null:
				meshes += 1
				tris += int(mm.mesh.get_faces().size() / 3) * mm.instance_count
		elif c is MeshInstance3D:
			var mi: MeshInstance3D = c
			if mi.mesh != null:
				meshes += 1
				tris += int(mi.mesh.get_faces().size() / 3)
	print("[L283] meshes=%d tris=%d walk_pts=%d" % [meshes, tris, lv.walk_pts.size()])

static func _catenary(a: Vector3, b: Vector3, sag: float, n: int) -> Array:
	var pts: Array = []
	for i in range(n + 1):
		var t := float(i) / float(n)
		var p := a.lerp(b, t)
		p.y -= sin(t * PI) * sag
		pts.append(p)
	return pts

static func _bunting_line(lv, a: Vector3, b: Vector3, sag: float, count: int) -> void:
	var pts := _catenary(a, b, sag, 32)
	var rope := Geom.Builder.new()
	rope.mat = _m("bunting_rope", Color(0.26, 0.24, 0.22), 0.8)
	for i in range(pts.size() - 1):
		_add_cyl(rope, pts[i], pts[i + 1], 0.008, 4)
	_add_visual(lv, rope, false)

	var flags := Geom.Builder.new()
	flags.use_col = true
	var fm := _m("vc_flags", Color.WHITE, 0.65, 0.0, 0.0, 1.0, true)
	fm.vertex_color_use_as_albedo = true
	flags.mat = fm
	var palette := [
		Color(0.92, 0.18, 0.14), Color(0.96, 0.74, 0.10), Color(0.12, 0.42, 0.82),
		Color(0.14, 0.62, 0.30), Color(0.92, 0.44, 0.14),
	]
	for i in range(count):
		var t := (float(i) + 0.5) / float(count)
		var idx := int(t * float(pts.size() - 1))
		var p: Vector3 = pts[idx]
		var p2: Vector3 = pts[mini(idx + 1, pts.size() - 1)]
		var dir := (p2 - p).normalized()
		if dir.length() < 0.1:
			dir = Vector3.RIGHT
		var side := dir.cross(Vector3.UP).normalized()
		var nrm := side.cross(Vector3.DOWN).normalized()
		var q0 := p - side * 0.17
		var q1 := p + side * 0.17
		var q2 := p + Vector3.DOWN * 0.42
		flags.base_col = palette[i % palette.size()]
		flags.triangle(q0, q1, q2, nrm)
		flags.triangle(q1, q0, q2, -nrm)
	_add_visual(lv, flags, false)

static func _string_lights(lv, a: Vector3, b: Vector3, sag: float, count: int) -> void:
	var pts := _catenary(a, b, sag, 32)
	var rope := Geom.Builder.new()
	rope.mat = _m("light_rope", Color(0.18, 0.17, 0.15), 0.8)
	for i in range(pts.size() - 1):
		_add_cyl(rope, pts[i], pts[i + 1], 0.010, 4)
	_add_visual(lv, rope, false)

	var bulb := SphereMesh.new()
	bulb.radius = 0.035
	bulb.height = 0.07
	bulb.radial_segments = 6
	bulb.rings = 3
	var xfs := []
	for i in range(count):
		var t := (float(i) + 0.5) / float(count)
		var idx := int(t * float(pts.size() - 1))
		var p: Vector3 = pts[idx]
		xfs.append(Transform3D(Basis(), p + Vector3.DOWN * 0.055))
	var bm := _m("string_bulb", Color(1.0, 0.86, 0.58), 0.35, 2.2)
	_multimesh(lv, bulb, xfs, bm, [], "string_bulbs")

## 气球簇：低模球 + 锥形气球嘴 + 程序化细绳。
## 每根绳用 Curve3D 生成带独立相位摆动的下垂曲线，再沿曲线扫掠 5 边细管。
static func _balloons(lv, centers: Array) -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 0.20
	sphere.height = 0.34
	sphere.radial_segments = 9
	sphere.rings = 5
	var tie := CylinderMesh.new()
	tie.top_radius = 0.030
	tie.bottom_radius = 0.007
	tie.height = 0.060
	tie.radial_segments = 6
	tie.rings = 1
	var palette := [
		Color(0.95, 0.07, 0.05), Color(1.0, 0.70, 0.02), Color(0.04, 0.20, 0.90),
		Color(0.04, 0.60, 0.12), Color(1.0, 0.22, 0.52),
	]
	var per_color := [[], [], [], [], []]
	var tie_xfs := [[], [], [], [], []]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var string_n: int = 0
	for ci in range(centers.size()):
		var center: Vector3 = centers[ci]
		var count: int = 9 if ci == 0 else 7
		for i in range(count):
			var ang: float = TAU * float(i) / float(count) + _rng.randf_range(-0.25, 0.25)
			var rad: float = _rng.randf_range(0.16, 0.42)
			var bx: float = center.x + cos(ang) * rad
			var bz: float = center.z + sin(ang) * rad
			var by: float = center.y + _rng.randf_range(-0.35, 0.35) + (0.25 if i % 3 == 0 else 0.0)
			var s: float = _rng.randf_range(0.86, 1.14)
			var ci2: int = i % 5
			(per_color[ci2] as Array).append(
				Transform3D(Basis().scaled(Vector3(s, s * 0.92, s)), Vector3(bx, by, bz)))

			# 气球嘴：锥顶埋进球底，锥底接绳，球心到线端不留缝。
			var half_h: float = 0.17 * s * 0.92
			var tie_h: float = 0.06 * s
			var tie_top: float = by - half_h + 0.014
			var tie_bot: float = tie_top - tie_h
			(tie_xfs[ci2] as Array).append(Transform3D(Basis().scaled(Vector3(s, s, s)),
				Vector3(bx, tie_top - tie_h * 0.5, bz)))

			# 绳：上端固定在桁架下弦，下端插进气球嘴；相位和幅度逐根独立。
			var top := Vector3(bx + _rng.randf_range(-0.10, 0.10),
				LOUNGE_TRUSS_Y, 110.0 + _rng.randf_range(-0.10, 0.10))
			var bot := Vector3(bx, tie_bot + 0.008, bz)
			var phase: float = _rng.randf_range(0.0, TAU)
			var amp: float = _rng.randf_range(0.09, 0.18)
			var sr: float = _rng.randf_range(0.0042, 0.0049)
			var pts: PackedVector3Array = _string_curve(top, bot, phase, amp)
			_sweep_tube(st, pts, sr, 5)
			string_n += 1
	for k in range(5):
		var bm := _m("balloon_" + str(k), palette[k], 0.30, 0.30)
		_multimesh(lv, sphere, per_color[k], bm, [], "balloons_" + str(k))
		var tm: StandardMaterial3D = _m("balloon_tie_" + str(k), palette[k].darkened(0.16), 0.36)
		_multimesh(lv, tie, tie_xfs[k], tm, [], "balloon_ties_" + str(k))
	if string_n > 0:
		var mesh: ArrayMesh = st.commit()
		mesh.surface_set_material(0, _m("balloon_string", Color(0.86, 0.84, 0.78), 0.85))
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lv.add_child(mi)

## 四个控制点定义一根气球线：两端固定，中间两点按相位横向摆 + 轻微下沉。
static func _string_curve(top: Vector3, bot: Vector3, phase: float, amp: float) -> PackedVector3Array:
	var d: Vector3 = bot - top
	var side_a: Vector3 = d.cross(Vector3.UP)
	if side_a.length() < 0.01:
		side_a = d.cross(Vector3.RIGHT)
	side_a = side_a.normalized()
	var side_b: Vector3 = d.cross(side_a).normalized()
	var sway1: Vector3 = side_a * (sin(phase) * amp) + side_b * (cos(phase * 1.7) * amp * 0.55)
	var sway2: Vector3 = side_a * (sin(phase + 2.1) * amp * 0.8) + side_b * (cos(phase + 0.6) * amp * 0.45)
	var p1: Vector3 = top.lerp(bot, 0.30) + sway1 - Vector3.DOWN * (amp * 0.35)
	var p2: Vector3 = top.lerp(bot, 0.66) + sway2 - Vector3.DOWN * (amp * 0.22)
	var c := Curve3D.new()
	c.add_point(top, Vector3.ZERO, (p1 - top) * 0.5)
	c.add_point(p1, (top - p2) * 0.22, (p2 - top) * 0.22)
	c.add_point(p2, (p1 - bot) * 0.22, (bot - p1) * 0.22)
	c.add_point(bot, (p2 - bot) * 0.5, Vector3.ZERO)
	return c.tessellate(6, 2.0)

## 沿点列扫掠一根 sides 边细管，用平行传输帧避免扭转，写进共享 SurfaceTool。
static func _sweep_tube(st: SurfaceTool, pts: PackedVector3Array, radius: float, sides: int) -> void:
	if pts.size() < 2:
		return
	var rings: Array = []
	var prev_n := Vector3.ZERO
	for i in range(pts.size()):
		var tan: Vector3 = Vector3.ZERO
		if i == 0:
			tan = pts[1] - pts[0]
		elif i == pts.size() - 1:
			tan = pts[i] - pts[i - 1]
		else:
			tan = pts[i + 1] - pts[i - 1]
		if tan.length() < 0.00001:
			continue
		tan = tan.normalized()
		var n: Vector3 = Vector3.ZERO
		if prev_n.length_squared() < 0.0001:
			n = tan.cross(Vector3.UP)
			if n.length() < 0.01:
				n = tan.cross(Vector3.RIGHT)
		else:
			n = prev_n - tan * prev_n.dot(tan)
			if n.length() < 0.0001:
				n = tan.cross(Vector3.UP)
				if n.length() < 0.01:
					n = tan.cross(Vector3.RIGHT)
		n = n.normalized()
		var bin: Vector3 = tan.cross(n).normalized()
		prev_n = n
		var ring: Array = []
		for j in range(sides):
			var a: float = TAU * float(j) / float(sides)
			var dir: Vector3 = n * cos(a) + bin * sin(a)
			ring.append([pts[i] + dir * radius, dir])
		rings.append(ring)
	for i in range(rings.size() - 1):
		var r0: Array = rings[i]
		var r1: Array = rings[i + 1]
		for j in range(sides):
			var j2: int = (j + 1) % sides
			var p00: Vector3 = r0[j][0]
			var p01: Vector3 = r0[j2][0]
			var p10: Vector3 = r1[j][0]
			var p11: Vector3 = r1[j2][0]
			var n00: Vector3 = r0[j][1]
			var n01: Vector3 = r0[j2][1]
			var n10: Vector3 = r1[j][1]
			var n11: Vector3 = r1[j2][1]
			_tube_tri(st, p00, n00, p01, n01, p11, n11)
			_tube_tri(st, p00, n00, p11, n11, p10, n10)

static func _tube_tri(st: SurfaceTool, a: Vector3, na: Vector3, b: Vector3, nb: Vector3,
		c: Vector3, nc: Vector3) -> void:
	st.set_normal(na)
	st.add_vertex(a)
	st.set_normal(nb)
	st.add_vertex(b)
	st.set_normal(nc)
	st.add_vertex(c)
