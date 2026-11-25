extends RefCounted
## 分块内装细节：踢脚线以上的建筑五金与破败痕迹。
##
## 这里只做"墙面上、吊顶上"的东西：墙角护条、插座、通风口、明装线管、
## 墙纸起翘。地面上的水渍和碎屑在 chunk_detail.gd 里。
##
## 全部由 data 的墙/门/格数据推导，不消耗生成器的随机流：
## 同种子、同块坐标在任何机器上逐件一致，联机两端看到的细节相同。
## 不新增节点类型，不写存档，也不改联机协议。

const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")
const Geom := preload("res://scripts/world/geom.gd")

## 哈希盐。数值本身没有含义，只要求永远不改；改了会让同一种子的
## 细节位置整体换一批，旧截图无法复现。
const SALT_GUARD := 0x3F1C9A27
const SALT_OUTLET := 0x61D0B3E9
const SALT_VENT := 0x2B7E4C15
const SALT_CONDUIT := 0x74A9F10B
const SALT_PEEL := 0x1C5E8D33

## 墙角护条高度。办公室/医院的护角一般到腰高，1.4 米正好在视线下方。
const GUARD_H := 1.40
## 插座与通风口的离地高度（下沿）
const SOCKET_Y := 0.28
const VENT_Y := 2.02

static var _peel_mat: StandardMaterial3D
static var _peel_tex: ImageTexture

## 墙纸起翘的贴片：浅色灰泥底 + 不规则边缘。
## 不用 assets 里的污渍贴图，那些都是深色水痕，乘浅色只会得到一块脏补丁。
## 这里生成一张 128² 的软边噪声图，中心不透明、边缘化开。
static func peel_material() -> StandardMaterial3D:
	if _peel_mat != null:
		return _peel_mat
	if _peel_tex == null:
		var n := FastNoiseLite.new()
		n.seed = 20261116
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX
		n.frequency = 0.085
		n.fractal_octaves = 3
		var size := 128
		var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
		for y in range(size):
			for x in range(size):
				var v := 0.5 + 0.5 * n.get_noise_2d(float(x), float(y))
				var a := clampf((v - 0.44) / 0.26, 0.0, 1.0)
				a = a * a * (3.0 - 2.0 * a) * 0.92
				var c := Color(0.84, 0.79, 0.66).lerp(Color(0.64, 0.58, 0.45), v)
				img.set_pixel(x, y, Color(c.r, c.g, c.b, a))
		img.generate_mipmaps()
		_peel_tex = ImageTexture.create_from_image(img)
	var m := StandardMaterial3D.new()
	m.albedo_texture = _peel_tex
	m.albedo_color = Color(1.0, 0.98, 0.94, 0.95)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.94
	m.metallic = 0.0
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_peel_mat = m
	return m

static func _hash(data, a: int, b: int, salt: int) -> float:
	return Grid.hash01(int(data.seed), int(data.cx) * 131 + a, int(data.cz) * 131 + b, salt)

static func _new_builder(mat: Material) -> Geom.Builder:
	var b := Geom.Builder.new()
	b.mat = mat
	b.want_tangents = false
	b.want_uv = false
	return b

## 面板辅助：axis=0 是沿 x 走的墙（面朝 z），axis=1 是沿 z 走的墙（面朝 x）。
## u 是沿墙方向的中心坐标，face 是墙面坐标，s=+1/-1 决定往哪一侧的房间凸出。
static func _panel(b: Geom.Builder, axis: int, u: float, y0: float, y1: float,
		w: float, face: float, s: int, depth: float, off := 0.0) -> void:
	var d0 := face + float(s) * off
	var d1 := d0 + float(s) * depth
	if axis == 0:
		b.box(Vector3(u - w * 0.5, y0, minf(d0, d1)),
			Vector3(u + w * 0.5, y1, maxf(d0, d1)))
	else:
		b.box(Vector3(minf(d0, d1), y0, u - w * 0.5),
			Vector3(maxf(d0, d1), y1, u + w * 0.5))

## 主入口。holder 已经按块原点摆放，所有坐标都是块内局部坐标。
static func build(holder: Node3D, data, cell: float, H: float, mats: Dictionary) -> void:
	var metal := _new_builder(mats["detail_metal"])
	var dark := _new_builder(mats["detail_dark"])
	var plate := _new_builder(mats["detail_plate"])

	_corner_guards(metal, data, cell)
	_wall_fittings(metal, dark, plate, data, cell)
	_conduits(metal, data, cell)

	_add(holder, metal)
	_add(holder, dark)
	_add(holder, plate)
	_peel_patches(holder, data, cell, H, mats)

static func _add(holder: Node3D, b: Geom.Builder) -> void:
	if b.is_empty():
		return
	var mi := b.build(b.mat)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	holder.add_child(mi)

## 墙角护条。只在两面墙真正相交、且那一侧是房间的格角上出现。
## 位置贴在内墙角：墙面距墙中心线 0.15 米，护条再从墙面往房间里探 1.8 厘米。
static func _corner_guards(b: Geom.Builder, data, cell: float) -> void:
	for gz in range(1, Grid.CHUNK_CELLS):
		for gx in range(1, Grid.CHUNK_CELLS):
			for sz in [1, -1]:
				for sx in [1, -1]:
					var cx := gx if sx > 0 else gx - 1
					var cz := gz if sz > 0 else gz - 1
					if not data.is_open(Vector2i(cx, cz)):
						continue
					# 这一格朝向格点的两面墙：北/南边都是 wall_h(cx, gz)，
					# 东/西边都是 wall_v(gx, cz)。
					if not data.has_wall_h(cx, gz) or not data.has_wall_v(gx, cz):
						continue
					var salt := SALT_GUARD + (0 if sx > 0 else 1) + (0 if sz > 0 else 2)
					if _hash(data, gx, gz, salt) > 0.16:
						continue
					var px := float(gx) * cell + 0.15 * float(sx)
					var pz := float(gz) * cell + 0.15 * float(sz)
					# 贴 z 面的那条：沿 x 探 0.22 米，厚 0.018 米
					b.box(
						Vector3(minf(px, px + 0.22 * float(sx)), 0.0, minf(pz, pz + 0.018 * float(sz))),
						Vector3(maxf(px, px + 0.22 * float(sx)), GUARD_H, maxf(pz, pz + 0.018 * float(sz))))
					# 贴 x 面的那条
					b.box(
						Vector3(minf(px, px + 0.018 * float(sx)), 0.0, minf(pz, pz + 0.22 * float(sz))),
						Vector3(maxf(px, px + 0.018 * float(sx)), GUARD_H, maxf(pz, pz + 0.22 * float(sz))))

## 插座与通风口。沿每段完整的墙（不含门洞）抽样，贴在房间那一面。
static func _wall_fittings(metal: Geom.Builder, dark: Geom.Builder, plate: Geom.Builder,
		data, cell: float) -> void:
	var walls_h: PackedByteArray = data.walls_h
	var doors_h: PackedByteArray = data.doors_h
	for z in range(Grid.CHUNK_CELLS):
		for x in range(Grid.CHUNK_CELLS):
			if walls_h[z * Grid.CHUNK_CELLS + x] == 0 or doors_h[z * Grid.CHUNK_CELLS + x] != 0:
				continue
			var h := _hash(data, x, z * 17, SALT_OUTLET)
			if h >= 0.14:
				continue
			var north_open: bool = z > 0 and data.is_open(Vector2i(x, z - 1))
			var south_open: bool = data.is_open(Vector2i(x, z))
			if not north_open and not south_open:
				continue
			var s := 1
			if not south_open or (north_open and _hash(data, x + 7, z + 3, SALT_OUTLET + 1) < 0.5):
				s = -1
			var u := (float(x) + 0.18 + 0.64 * _hash(data, x, z + 11, SALT_OUTLET + 2)) * cell
			var face := float(z) * cell + 0.15 * float(s)
			if h < 0.10:
				_socket(metal, dark, plate, 0, u, face, s)
			else:
				_vent(metal, dark, 0, u, face, s)

	var walls_v: PackedByteArray = data.walls_v
	var doors_v: PackedByteArray = data.doors_v
	for x in range(Grid.CHUNK_CELLS):
		for z in range(Grid.CHUNK_CELLS):
			if walls_v[x * Grid.CHUNK_CELLS + z] == 0 or doors_v[x * Grid.CHUNK_CELLS + z] != 0:
				continue
			var h2 := _hash(data, x * 19, z, SALT_VENT)
			if h2 >= 0.14:
				continue
			var west_open: bool = x > 0 and data.is_open(Vector2i(x - 1, z))
			var east_open: bool = data.is_open(Vector2i(x, z))
			if not west_open and not east_open:
				continue
			var s2 := 1
			if not east_open or (west_open and _hash(data, x + 5, z + 9, SALT_VENT + 1) < 0.5):
				s2 = -1
			var u2 := (float(z) + 0.18 + 0.64 * _hash(data, x + 13, z, SALT_VENT + 2)) * cell
			var face2 := float(x) * cell + 0.15 * float(s2)
			if h2 < 0.10:
				_socket(metal, dark, plate, 1, u2, face2, s2)
			else:
				_vent(metal, dark, 1, u2, face2, s2)

static func _socket(metal: Geom.Builder, dark: Geom.Builder, plate: Geom.Builder,
		axis: int, u: float, face: float, s: int) -> void:
	# 白色面板 + 深色插孔。面板 9 厘米见方，是真实双联面板的尺寸。
	var p0: Vector3
	var p1: Vector3
	var d0 := face
	var d1 := face + 0.012 * float(s)
	if axis == 0:
		p0 = Vector3(u - 0.045, SOCKET_Y, minf(d0, d1))
		p1 = Vector3(u + 0.045, SOCKET_Y + 0.090, maxf(d0, d1))
	else:
		p0 = Vector3(minf(d0, d1), SOCKET_Y, u - 0.045)
		p1 = Vector3(maxf(d0, d1), SOCKET_Y + 0.090, u + 0.045)
	plate.box(p0, p1)
	# 两颗插孔
	for k in [-1, 1]:
		var cu := u + 0.018 * float(k)
		_panel(dark, axis, cu, SOCKET_Y + 0.030, SOCKET_Y + 0.056,
			0.020, face, s, 0.004, 0.012)
	# 面板上沿的一颗小螺丝，近距离能看出这是五金件而不是一块白贴纸
	_panel(metal, axis, u, SOCKET_Y + 0.078, SOCKET_Y + 0.084,
		0.012, face, s, 0.003, 0.012)

static func _vent(metal: Geom.Builder, dark: Geom.Builder,
		axis: int, u: float, face: float, s: int) -> void:
	# 外框
	_panel(metal, axis, u, VENT_Y, VENT_Y + 0.34, 0.56, face, s, 0.018)
	# 内腔：压深一点，叶片才不会和框共面
	_panel(dark, axis, u, VENT_Y + 0.035, VENT_Y + 0.305, 0.50, face, s, 0.006, 0.018)
	# 六片百叶
	for i in range(6):
		var y := VENT_Y + 0.055 + float(i) * 0.044
		_panel(dark, axis, u, y, y + 0.016, 0.50, face, s, 0.010, 0.020)

## 明装线管：沿墙顶走一根细管，端头带接线盒，再从盒子上垂一根到插座高度。
## L0 原页里没有明说，但"废弃办公室"的墙面几乎都有这种后加的线管。
static func _conduits(b: Geom.Builder, data, cell: float) -> void:
	var walls_h: PackedByteArray = data.walls_h
	var doors_h: PackedByteArray = data.doors_h
	for z in range(Grid.CHUNK_CELLS):
		for x in range(Grid.CHUNK_CELLS):
			if walls_h[z * Grid.CHUNK_CELLS + x] == 0 or doors_h[z * Grid.CHUNK_CELLS + x] != 0:
				continue
			if _hash(data, x, z * 23, SALT_CONDUIT) > 0.045:
				continue
			var north_open: bool = z > 0 and data.is_open(Vector2i(x, z - 1))
			var south_open: bool = data.is_open(Vector2i(x, z))
			if not north_open and not south_open:
				continue
			var s := 1 if south_open else -1
			var face := float(z) * cell + 0.15 * float(s)
			var x0 := float(x) * cell - 0.02
			var x1 := float(x + 1) * cell + 0.02
			var y := 2.46
			var off := face + 0.045 * float(s)
			_add_run(b, Vector3(x0, y, off), Vector3(x1, y, off), 0.016)
			# 接线盒
			_panel(b, 0, x0 + 0.10, y - 0.09, y + 0.09, 0.11, face, s, 0.055)
			# 从盒子垂到腰高的护套线
			_panel(b, 0, x0 + 0.10, 1.35, y - 0.09, 0.030, face, s, 0.030)

	var walls_v: PackedByteArray = data.walls_v
	var doors_v: PackedByteArray = data.doors_v
	for x in range(Grid.CHUNK_CELLS):
		for z in range(Grid.CHUNK_CELLS):
			if walls_v[x * Grid.CHUNK_CELLS + z] == 0 or doors_v[x * Grid.CHUNK_CELLS + z] != 0:
				continue
			if _hash(data, x * 29, z, SALT_CONDUIT + 1) > 0.045:
				continue
			var west_open: bool = x > 0 and data.is_open(Vector2i(x - 1, z))
			var east_open: bool = data.is_open(Vector2i(x, z))
			if not west_open and not east_open:
				continue
			var s2 := 1 if east_open else -1
			var face2 := float(x) * cell + 0.15 * float(s2)
			var z0 := float(z) * cell - 0.02
			var z1 := float(z + 1) * cell + 0.02
			var y2 := 2.46
			var off2 := face2 + 0.045 * float(s2)
			_add_run(b, Vector3(off2, y2, z0), Vector3(off2, y2, z1), 0.016)
			_panel(b, 1, z0 + 0.10, y2 - 0.09, y2 + 0.09, 0.11, face2, s2, 0.055)
			_panel(b, 1, z0 + 0.10, 1.35, y2 - 0.09, 0.030, face2, s2, 0.030)

## 六棱柱细管。比 _add_pipe_run 少两段，线管只有 3 厘米粗，
## 8 个侧面在近距离才看得出区别，6 个足够。
static func _add_run(b: Geom.Builder, a: Vector3, c: Vector3, radius: float) -> void:
	var axis := (c - a)
	if axis.length_squared() < 0.000001:
		return
	axis = axis.normalized()
	var up := Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT
	var u := axis.cross(up).normalized()
	var v := axis.cross(u).normalized()
	var sides := 6
	for k in range(sides):
		var a0 := TAU * float(k) / float(sides)
		var a1 := TAU * float(k + 1) / float(sides)
		var n0 := u * cos(a0) + v * sin(a0)
		var n1 := u * cos(a1) + v * sin(a1)
		b.quad(a + n0 * radius, a + n1 * radius, c + n1 * radius, c + n0 * radius,
			(n0 + n1).normalized())

## 墙纸起翘。一张软边浅色贴片（露出灰泥底）+ 一片向外翘起的墙纸。
## 贴片用 QuadMesh 而不是 Decal：本项目的渲染路径里 Decal 不出图，
## 污渍层也一直用贴片。
static func _peel_patches(holder: Node3D, data, cell: float, H: float, mats: Dictionary) -> void:
	# 旅馆层（有木墙裙）不做墙纸起翘。这层贴片是为 L0/L1 的霉墙设计的浅色软边，
	# 贴在 1930 年代酒店的奶黄壁纸上，远看就是一张贴上去的白纸。
	if mats.has("wainscot"):
		return
	var walls_h: PackedByteArray = data.walls_h
	var doors_h: PackedByteArray = data.doors_h
	var wall_mat: Material = mats.get("wall")
	for z in range(Grid.CHUNK_CELLS):
		for x in range(Grid.CHUNK_CELLS):
			if walls_h[z * Grid.CHUNK_CELLS + x] == 0 or doors_h[z * Grid.CHUNK_CELLS + x] != 0:
				continue
			if _hash(data, x, z * 31, SALT_PEEL) > 0.035:
				continue
			var north_open: bool = z > 0 and data.is_open(Vector2i(x, z - 1))
			var south_open: bool = data.is_open(Vector2i(x, z))
			if not north_open and not south_open:
				continue
			var s := 1 if south_open else -1
			var u := (float(x) + 0.5) * cell
			var face := float(z) * cell + 0.15 * float(s)
			var yaw := 0.0 if s > 0 else PI
			_peel_one(holder, Vector3(u, 1.30, face + 0.016 * float(s)), yaw, wall_mat,
				_hash(data, x + 3, z + 7, SALT_PEEL + 1))

	var walls_v: PackedByteArray = data.walls_v
	var doors_v: PackedByteArray = data.doors_v
	for x in range(Grid.CHUNK_CELLS):
		for z in range(Grid.CHUNK_CELLS):
			if walls_v[x * Grid.CHUNK_CELLS + z] == 0 or doors_v[x * Grid.CHUNK_CELLS + z] != 0:
				continue
			if _hash(data, x * 37, z, SALT_PEEL + 2) > 0.035:
				continue
			var west_open: bool = x > 0 and data.is_open(Vector2i(x - 1, z))
			var east_open: bool = data.is_open(Vector2i(x, z))
			if not west_open and not east_open:
				continue
			var s2 := 1 if east_open else -1
			var u2 := (float(z) + 0.5) * cell
			var face2 := float(x) * cell + 0.15 * float(s2)
			var yaw2 := PI * 0.5 if s2 > 0 else -PI * 0.5
			_peel_one(holder, Vector3(face2 + 0.016 * float(s2), 1.30, u2), yaw2, wall_mat,
				_hash(data, x + 11, z + 5, SALT_PEEL + 3))

static func _peel_one(holder: Node3D, pos: Vector3, yaw: float, wall_mat: Material,
		r: float) -> void:
	var pivot := Node3D.new()
	pivot.position = pos
	pivot.rotation.y = yaw
	holder.add_child(pivot)

	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.62 + r * 0.38, 0.78 + r * 0.34)
	mi.mesh = q
	mi.material_override = peel_material()
	mi.position = Vector3(0, 0, 0.002)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pivot.add_child(mi)

	# 翘起来的那一角：薄盒，局部 +Z 朝房间，绕 X 轴掀起 20°。
	# 材质直接用墙面材质，木屑纸的纹理和墙对上，不像贴了一块别的东西。
	if wall_mat == null:
		return
	var flap := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.20 + r * 0.12, 0.26 + r * 0.10, 0.006)
	flap.mesh = bm
	flap.material_override = wall_mat
	flap.position = Vector3((r - 0.5) * 0.30, 0.28, 0.012)
	flap.rotation.x = 0.34
	flap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pivot.add_child(flap)
