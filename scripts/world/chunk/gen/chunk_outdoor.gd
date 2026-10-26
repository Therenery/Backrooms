extends RefCounted
## 室外分块生成器：L8 洞穴 / L93 山巅 / L404 抽象。
##
## 层定义用 "outdoor_kit" 选择地貌：
##   cave      湿冷的喀斯特洞穴：第九大道、地下河、钟乳石、塌方堆、岩壁窄缝
##   mountain  无基孤峰：山脊雪坡、碎石、稀疏树木、冰川裂隙、帐篷与冻尸
##   abstract  坏硬盘式的抽象空间：色块地表、悬浮体块、斜插平面、过度重复
##
## 地形是一张由世界坐标唯一决定的高度场。相邻块共享同一批世界采样点，
## 因此接缝高度逐位相同。所有随机来自 Grid.hash_u32(seed, ix, iz, salt)，
## 没有 randi/randf/Time，也没有跨块递推状态。
##
## ChunkData 只写数据，不建节点。流式器负责把高度场变成网格、碰撞与灯光。

const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")
const Data := preload("res://scripts/world/chunk/chunk_data.gd")

const N := Data.TERRAIN_N
const HALF := Data.TERRAIN_SUB

const SALT_GATE := 0x2F6E2B1
const SALT_CAVE := 0x6C8E9CF5
const SALT_RIVER := 0x3A9C5E11
const SALT_MTN := 0x51F15EED
const SALT_ABS := 0x94D049BB
const SALT_FEATURE := 0x77E1B35D
const SALT_LOOT := 0x6D2B79F5
const SALT_ENTITY := 0x2E7A1B55
const SALT_SURF := 0x4B1D8E27

const CAVE_WATER_Y := -1.25
const RIVER_WIDTH := 4.2
const ROAD_HALF := 3.2
const MTN_TRAIL_HALF := 3.4

## 值噪声的格点随机表。室外每块要采 19×19 个点、每点十几层噪声，
## 每层再算 4 个格点哈希会直接吃掉 5~8 ms。这里按世界种子预生成
## 256×256 的表，之后每层噪声只做 4 次数组查询。表本身由
## Grid.noise01 生成，仍然完全确定性；256 格周期在雾距内不可见。
const NOISE_TABLE_N := 256
const SALT_NOISE_TABLE := 0xA53C9E1

static var _noise_table := PackedFloat32Array()
static var _noise_seed := -0x7FFFFFFF

static func _ensure_noise_table(seed: int) -> void:
	if _noise_seed == seed and _noise_table.size() == NOISE_TABLE_N * NOISE_TABLE_N:
		return
	_noise_table.resize(NOISE_TABLE_N * NOISE_TABLE_N)
	for z in range(NOISE_TABLE_N):
		var base := z * NOISE_TABLE_N
		for x in range(NOISE_TABLE_N):
			_noise_table[base + x] = Grid.noise01(seed, x, z, SALT_NOISE_TABLE)
	_noise_seed = seed

static func _tbl(x: int, z: int) -> float:
	return _noise_table[((z & 255) << 8) | (x & 255)]

const PROP_COLLIDE := {
	"prop_crate_wood": true,
	"prop_barrel": true,
}

# =====================================================================================
# 确定性与噪声工具
# =====================================================================================

static func _rnd(st: Array) -> int:
	st[4] = int(st[4]) + 1
	return Grid.noise_u32(int(st[0]), int(st[1]) * 131 + int(st[4]),
		int(st[2]), int(st[3]))

static func _randf(st: Array) -> float:
	return float(_rnd(st) & 0xFFFFFF) / 16777216.0

static func _rangei(st: Array, a: int, b: int) -> int:
	if b <= a:
		return a
	return a + _rnd(st) % (b - a + 1)

static func _rangef(st: Array, a: float, b: float) -> float:
	return a + (b - a) * _randf(st)

static func _chance(st: Array, p: float) -> bool:
	return _randf(st) < clampf(p, 0.0, 1.0)

static func _pick(st: Array, arr: Array):
	if arr.is_empty():
		return null
	return arr[_rnd(st) % arr.size()]

static func _smooth(t: float) -> float:
	var x := clampf(t, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)

static func _value1(_seed: int, x: float, freq: float, salt: int) -> float:
	var fx := x * freq
	var i0 := floori(fx)
	var t := _smooth(fx - float(i0))
	var ox := (salt * 37) & 255
	var oz := (salt * 61) & 255
	var tbl := _noise_table
	var a := tbl[(oz << 8) | ((i0 + ox) & 255)]
	var b := tbl[(oz << 8) | ((i0 + 1 + ox) & 255)]
	return lerpf(a, b, t)

static func _value2(_seed: int, x: float, z: float, freq: float, salt: int) -> float:
	var fx := x * freq
	var fz := z * freq
	var x0 := floori(fx)
	var z0 := floori(fz)
	var tx := _smooth(fx - float(x0))
	var tz := _smooth(fz - float(z0))
	var ox := (salt * 37) & 255
	var oz := (salt * 61) & 255
	var ix := (x0 + ox) & 255
	var iz := (z0 + oz) & 255
	var ix1 := (ix + 1) & 255
	var iz1 := (iz + 1) & 255
	var tbl := _noise_table
	var a := tbl[(iz << 8) | ix]
	var b := tbl[(iz << 8) | ix1]
	var c := tbl[(iz1 << 8) | ix]
	var d := tbl[(iz1 << 8) | ix1]
	return lerpf(lerpf(a, b, tx), lerpf(c, d, tx), tz)

static func _fbm2(_seed: int, x: float, z: float, freq: float,
		octaves: int, salt: int) -> float:
	# 内联值噪声：每层只做 4 次静态表查询。函数调用本身在 361 个采样点
	# × 十几层的规模下就是 1~2 ms，所以这里不复用 _value2。
	var total := 0.0
	var norm := 0.0
	var amp := 1.0
	var f := freq
	var tbl := _noise_table
	var ox0 := (salt * 37) & 255
	var oz0 := (salt * 61) & 255
	var step_ox := (0x9E37 * 37) & 255
	var step_oz := (0x9E37 * 61) & 255
	for o in range(octaves):
		var fx := x * f
		var fz := z * f
		var x0 := floori(fx)
		var z0 := floori(fz)
		var tx := _smooth(fx - float(x0))
		var tz := _smooth(fz - float(z0))
		var ix := (x0 + ox0 + o * step_ox) & 255
		var iz := (z0 + oz0 + o * step_oz) & 255
		var ix1 := (ix + 1) & 255
		var iz1 := (iz + 1) & 255
		var a := tbl[(iz << 8) | ix]
		var b := tbl[(iz << 8) | ix1]
		var c := tbl[(iz1 << 8) | ix]
		var d := tbl[(iz1 << 8) | ix1]
		total += lerpf(lerpf(a, b, tx), lerpf(c, d, tx), tz) * amp
		norm += amp
		amp *= 0.5
		f *= 2.0
	return total / maxf(norm, 0.0001)

static func _ridged2(_seed: int, x: float, z: float, freq: float,
		octaves: int, salt: int) -> float:
	var total := 0.0
	var norm := 0.0
	var amp := 1.0
	var f := freq
	var tbl := _noise_table
	var ox0 := (salt * 37) & 255
	var oz0 := (salt * 61) & 255
	var step_ox := (0x9E37 * 37) & 255
	var step_oz := (0x9E37 * 61) & 255
	for o in range(octaves):
		var fx := x * f
		var fz := z * f
		var x0 := floori(fx)
		var z0 := floori(fz)
		var tx := _smooth(fx - float(x0))
		var tz := _smooth(fz - float(z0))
		var ix := (x0 + ox0 + o * step_ox) & 255
		var iz := (z0 + oz0 + o * step_oz) & 255
		var ix1 := (ix + 1) & 255
		var iz1 := (iz + 1) & 255
		var a := tbl[(iz << 8) | ix]
		var b := tbl[(iz << 8) | ix1]
		var c := tbl[(iz1 << 8) | ix]
		var d := tbl[(iz1 << 8) | ix1]
		var v := lerpf(lerpf(a, b, tx), lerpf(c, d, tx), tz)
		total += (1.0 - absf(v * 2.0 - 1.0)) * amp
		norm += amp
		amp *= 0.5
		f *= 2.0
	return total / maxf(norm, 0.0001)

## 世界细采样坐标。相邻块共享边上的整数索引完全一致，
## 避免 (cx*S + k*step) 与 ((cx+1)*S - step) 的浮点舍入差。
static func _world_x(cx: int, i: int, cell: float) -> float:
	return float(cx * Grid.CHUNK_CELLS * HALF + (i - 1)) * (cell / float(HALF))

static func _world_z(cz: int, j: int, cell: float) -> float:
	return float(cz * Grid.CHUNK_CELLS * HALF + (j - 1)) * (cell / float(HALF))

## 第九大道 / 山脊便道的中线。让出生格中心正好落在路上。
static func _road_x(cell: float) -> float:
	return 4.5 * cell

# =====================================================================================
# 入口
# =====================================================================================

static func build(def: Dictionary, seed: int, cx: int, cz: int) -> Data:
	_ensure_noise_table(seed)
	var cell := Grid.cell_size(def)
	var d = Data.new(cx, cz, seed, cell, float(def.get("wall_h", 3.1)))
	var kit := str(def.get("outdoor_kit", "hills"))
	d.outdoor_kit = kit
	_open_everything(d, seed, cx, cz)
	d.surface.resize(N * N)
	d.surface.fill(Data.SURF_ROCK)
	match kit:
		"cave":
			_build_cave(d, def, seed, cx, cz)
		"mountain":
			_build_mountain(d, def, seed, cx, cz)
		"abstract":
			_build_abstract(d, def, seed, cx, cz)
		_:
			_build_hills(d, def, seed, cx, cz)
	_place_generic(d, def, seed, cx, cz)
	return d

## 室外层没有墙。数据层保持全开放，接缝探针与连通性探针照常通过；
## 玩家真正的阻挡来自高度场、岩体与陡坡。
static func _open_everything(d, seed: int, cx: int, cz: int) -> void:
	d.cell_open.fill(1)
	d.walls_h.fill(0)
	d.walls_v.fill(0)
	d.doors_h.fill(0)
	d.doors_v.fill(0)
	d.boundary_gates[Grid.SIDE_N] = Grid.edge_gates(seed, 1, cx, cz - 1)
	d.boundary_gates[Grid.SIDE_E] = Grid.edge_gates(seed, 0, cx, cz)
	d.boundary_gates[Grid.SIDE_S] = Grid.edge_gates(seed, 1, cx, cz)
	d.boundary_gates[Grid.SIDE_W] = Grid.edge_gates(seed, 0, cx - 1, cz)
	d.spawn_cell = Vector2i(4, 4)

# =====================================================================================
# L8 洞穴
# =====================================================================================

static func _cave_base(seed: int, wx: float, wz: float) -> float:
	# 大尺度 FBM。一层 64 米波长给洞穴主起伏，细节交给河床、竖井与岩体。
	return (_fbm2(seed, wx, wz, 1.0 / 64.0, 1, SALT_CAVE) - 0.5) * 7.0

static func _river_factor(seed: int, wx: float, wz: float) -> float:
	var center := (_value1(seed, wz, 1.0 / 58.0, SALT_RIVER) - 0.5) * 34.0
	var width := RIVER_WIDTH + _value1(seed + 1, wz, 1.0 / 37.0, SALT_RIVER + 1) * 2.2
	return _river_factor_pre(wx, center, width)

static func _river_factor_pre(wx: float, center: float, width: float) -> float:
	var dist := absf(wx - center)
	if dist >= width:
		return 0.0
	return _smooth(1.0 - dist / width)

static func _cave_floor(seed: int, wx: float, wz: float, road_x: float, river: float) -> float:
	var h := _cave_base(seed, wx, wz)
	# 地下河：沿 z 方向蜿蜒，河床压低下切。
	h -= river * 1.45
	# 第九大道：一条维护过的平整通道，保证洞穴始终有一条可走的南北向路线。
	var road_t := 1.0 - _smooth((absf(wx - road_x) - ROAD_HALF + 1.6) / 2.4)
	road_t *= 1.0 - river
	if road_t > 0.0:
		h = lerpf(h, -0.15, road_t * 0.92)
	return clampf(h, -24.0, 26.0)

static func _cave_ceil(seed: int, wx: float, wz: float, floor_h: float, river: float) -> float:
	var clearance := 2.35 + _fbm2(seed + 11, wx, wz, 1.0 / 31.0, 1, SALT_CAVE + 11) * 4.4
	clearance += river * 1.6
	return floor_h + maxf(clearance, 3.0)

static func _build_cave(d, def: Dictionary, seed: int, cx: int, cz: int) -> void:
	var cell: float = d.cell
	var size: float = d.size
	var road_x := _road_x(cell)
	var origin_x := float(cx) * size
	var origin_z := float(cz) * size

	var floors := PackedFloat32Array()
	var ceils := PackedFloat32Array()
	floors.resize(N * N)
	ceils.resize(N * N)
	# 竖井改成块内圆坑：中心离边界至少 2 米，坑边完全落在块内，
	# 相邻块的高度不受影响。这样不用每个采样点跑一层坑噪声。
	var pit := {}
	if Grid.noise01(seed, cx, cz, SALT_CAVE + 5) < 0.18:
		var pr := 3.2 + 2.6 * Grid.noise01(seed, cx + 17, cz - 9, SALT_CAVE + 6)
		var pm := pr + 2.0
		if size > pm * 2.0 + 1.0:
			var px := pm + (size - 2.0 * pm) * Grid.noise01(seed, cx - 5, cz + 11, SALT_CAVE + 7)
			var pz := pm + (size - 2.0 * pm) * Grid.noise01(seed, cx + 23, cz + 3, SALT_CAVE + 8)
			var pd := 3.5 + 3.0 * Grid.noise01(seed, cx + 31, cz + 37, SALT_CAVE + 9)
			pit = {"x": px, "z": pz, "r": pr, "depth": pd}
	# 高度、洞顶与地表类型共用一次噪声采样，避免同一格重复跑河宽与苔藓。
	for j in range(N):
		var wz := _world_z(cz, j, cell)
		# 河心与河宽只跟 z 有关，一行算一次，别在 19 个采样点上重复求。
		var river_center := (_value1(seed, wz, 1.0 / 58.0, SALT_RIVER) - 0.5) * 34.0
		var river_width := RIVER_WIDTH + _value1(seed + 1, wz, 1.0 / 37.0, SALT_RIVER + 1) * 2.2
		for i in range(N):
			var wx := _world_x(cx, i, cell)
			var idx := j * N + i
			var river := _river_factor_pre(wx, river_center, river_width)
			var fh := _cave_floor(seed, wx, wz, road_x, river)
			# 1.55 米级的高频起伏：让洞底有碎石感，不再是光滑水泥地。
			# 用整数全局细采样索引做哈希，相邻块共享边上的值逐位一致。
			var gx := cx * Grid.CHUNK_CELLS * HALF + (i - 1)
			var gz := cz * Grid.CHUNK_CELLS * HALF + (j - 1)
			fh += (Grid.noise01(seed, gx, gz, SALT_CAVE + 21) - 0.5) * 0.90
			var ch := _cave_ceil(seed, wx, wz, fh, river)
			if not pit.is_empty():
				var dxp := (wx - origin_x) - float(pit["x"])
				var dzp := (wz - origin_z) - float(pit["z"])
				var pr2 := float(pit["r"])
				var d2 := dxp * dxp + dzp * dzp
				if d2 < pr2 * pr2:
					fh -= float(pit["depth"]) * _smooth(1.0 - sqrt(d2) / pr2)
			floors[idx] = fh
			ceils[idx] = ch
			var moss := _value2(seed + 17, wx, wz, 1.0 / 13.0, SALT_CAVE + 17)
			var code := Data.SURF_ROCK
			if fh < CAVE_WATER_Y - 0.05:
				code = Data.SURF_WATERBED
			elif moss > 0.72:
				code = Data.SURF_MOSS
			elif river > 0.05 and moss > 0.46:
				code = Data.SURF_MOSS
			d.surface[idx] = code
	d.terrain = floors
	d.ceil_terrain = ceils
	d.water_on = true
	d.water_y = CAVE_WATER_Y

	var st: Array = [seed, cx, cz, SALT_FEATURE, 0]
	var margin := 1.3
	# 岩体：粗大的岩柱与岩墙，彼此留出窄缝。玩家可以绕行。
	var walls := 2
	for _k in range(walls):
		var lx := _rangef(st, margin, size - margin)
		var lz := _rangef(st, margin, size - margin)
		if absf((origin_x + lx) - road_x) < ROAD_HALF + 1.5:
			continue
		var gy := _height_bilinear(d, lx, lz)
		var top := _ceil_bilinear(d, lx, lz)
		var h := clampf(top - gy + 0.4, 1.8, 7.5)
		var w := _rangef(st, 1.6, 4.4)
		var dep := _rangef(st, 1.1, 3.2)
		d.features.append({
			"type": "rockwall",
			"pos": Vector3(lx, gy - 0.35, lz),
			"size": Vector3(w, h, dep),
			"yaw": _rangef(st, 0.0, TAU),
			"seed": _rnd(st) & 0xFFFF,
		})
	# 地面散石：把大片平坦洞底打碎，也给玩家一点可绕行的障碍。
	var ground_rocks := 1
	for _g in range(ground_rocks):
		var lgx := _rangef(st, 1.4, size - 1.4)
		var lgz := _rangef(st, 1.4, size - 1.4)
		if absf((origin_x + lgx) - road_x) < ROAD_HALF + 1.0:
			continue
		var ggy := _height_bilinear(d, lgx, lgz)
		d.features.append({
			"type": "boulder",
			"pos": Vector3(lgx, ggy - 0.10, lgz),
			"radius": _rangef(st, 0.35, 1.20),
			"seed": _rnd(st) & 0xFFFF,
		})
	# 钟乳石：从洞顶垂下；石笋从地面长起；偶发对接成石柱。
	# 先掷骰再算高度：64 个格点里只有十来个真的长东西，
	# 之前每个格点都跑两次双线性插值，纯属白烧。
	for z in range(Grid.CHUNK_CELLS):
		for x in range(Grid.CHUNK_CELLS):
			var do_stal := _chance(st, 0.05)
			var do_stag := _chance(st, 0.025)
			var do_col := _chance(st, 0.006)
			if not (do_stal or do_stag or do_col):
				continue
			var lx2 := (float(x) + 0.5) * cell + _rangef(st, -0.55, 0.55)
			var lz2 := (float(z) + 0.5) * cell + _rangef(st, -0.55, 0.55)
			var floor_y := _height_bilinear(d, lx2, lz2)
			var ceil_y := _ceil_bilinear(d, lx2, lz2)
			var gap := ceil_y - floor_y
			if gap < 1.7:
				continue
			if do_stal:
				var h := _rangef(st, 0.35, minf(2.4, gap - 0.55))
				d.features.append({
					"type": "stalactite",
					"pos": Vector3(lx2, ceil_y, lz2),
					"radius": _rangef(st, 0.10, 0.38),
					"height": h,
					# 原页的 stalagspike 会朝混乱方向生长，还会分叉成锯齿。
					# 水平偏移压在 0.32 倍高度内，石尖仍然留在净空里。
					"tilt": Vector2(_rangef(st, -0.32, 0.32), _rangef(st, -0.32, 0.32)),
					"branch": _chance(st, 0.18),
					"seed": _rnd(st) & 0xFFFF,
				})
			if do_stag:
				var h2 := _rangef(st, 0.22, minf(1.5, gap - 0.9))
				d.features.append({
					"type": "stalagmite",
					"pos": Vector3(lx2, floor_y, lz2),
					"radius": _rangef(st, 0.08, 0.30),
					"height": h2,
					"tilt": Vector2(_rangef(st, -0.32, 0.32), _rangef(st, -0.32, 0.32)),
					"branch": _chance(st, 0.18),
					"seed": _rnd(st) & 0xFFFF,
				})
			if do_col and gap > 3.4:
				d.features.append({
					"type": "column",
					"pos": Vector3(lx2, floor_y, lz2),
					"radius": _rangef(st, 0.18, 0.34),
					"height": gap,
					"tilt": Vector2(_rangef(st, -0.22, 0.22), _rangef(st, -0.22, 0.22)),
					"branch": false,
					"seed": _rnd(st) & 0xFFFF,
				})
	# 塌方堆：一组堆在一起的碎石与石板。
	if _chance(st, 0.26):
		var lx3 := _rangef(st, 1.6, size - 1.6)
		var lz3 := _rangef(st, 1.6, size - 1.6)
		var gy3 := _height_bilinear(d, lx3, lz3)
		d.features.append({
			"type": "rubble",
			"pos": Vector3(lx3, gy3, lz3),
			"radius": _rangef(st, 1.2, 3.0),
			"count": _rangei(st, 3, 6),
			"seed": _rnd(st) & 0xFFFF,
		})
	# 浮石：Wiki 点名的 floating rocks。
	if _chance(st, 0.10):
		var lx4 := _rangef(st, 2.0, size - 2.0)
		var lz4 := _rangef(st, 2.0, size - 2.0)
		var gy4 := _height_bilinear(d, lx4, lz4)
		d.features.append({
			"type": "boulder",
			"pos": Vector3(lx4, gy4 + _rangef(st, 2.2, 5.0), lz4),
			"radius": _rangef(st, 0.5, 1.4),
			"seed": _rnd(st) & 0xFFFF,
			"float": true,
		})
	# 发光菌与光引：冷色自发光，配一盏很弱的点光。
	var fungi := 2
	for _f in range(fungi):
		var lx5 := _rangef(st, 1.0, size - 1.0)
		var lz5 := _rangef(st, 1.0, size - 1.0)
		var gy5 := _height_bilinear(d, lx5, lz5)
		d.features.append({
			"type": "fungus",
			"pos": Vector3(lx5, gy5, lz5),
			"radius": _rangef(st, 0.12, 0.32),
			"count": _rangei(st, 2, 3),
			"seed": _rnd(st) & 0xFFFF,
		})
		d.lights.append({
			"pos": Vector3(lx5, gy5 + 0.55, lz5),
			"energy": _rangef(st, 0.80, 1.60),
			"range": _rangef(st, 6.0, 10.0),
			"color": 1,
			"flicker": false,
		})
	# 骨头与残骸。
	if _chance(st, 0.15):
		var lx6 := _rangef(st, 1.0, size - 1.0)
		var lz6 := _rangef(st, 1.0, size - 1.0)
		d.features.append({
			"type": "bone",
			"pos": Vector3(lx6, _height_bilinear(d, lx6, lz6), lz6),
			"yaw": _rangef(st, 0.0, TAU),
			"seed": _rnd(st) & 0xFFFF,
		})
	# 焦油池：Hands of Tar。深色粘稠液面，边缘焦黑。
	if _chance(st, 0.030):
		var lx7 := _rangef(st, 2.0, size - 2.0)
		var lz7 := _rangef(st, 2.0, size - 2.0)
		var gy7 := _height_bilinear(d, lx7, lz7)
		d.features.append({
			"type": "tar_pool",
			"pos": Vector3(lx7, gy7 + 0.03, lz7),
			"radius": _rangef(st, 1.0, 2.8),
			"seed": _rnd(st) & 0xFFFF,
		})
	# 第九大道每 50 米一根路标。路线沿 z 贯通，所有块共享同一条中线。
	var z0 := origin_z
	var z1 := origin_z + size
	var first := int(ceil(z0 / 50.0))
	var last := int(floor(z1 / 50.0))
	var lxr := road_x - origin_x
	if lxr >= 0.6 and lxr <= size - 0.6:
		for mi in range(first, last + 1):
			var wzr := float(mi) * 50.0
			var lzr := wzr - origin_z
			if lzr < 0.8 or lzr > size - 0.8:
				continue
			var yr := _height_bilinear(d, lxr, lzr)
			d.features.append({
				"type": "marker",
				"pos": Vector3(lxr, yr, lzr),
				"value": mi,
			})
			d.lights.append({
				"pos": Vector3(lxr, yr + 1.25, lzr),
				"energy": 0.35,
				"range": 3.5,
				"color": 1,
				"flicker": false,
			})
	# 实体按块标记：只标在离出生点较远的块，具体生成由流式器控制。
	if (cx != 0 or cz != 0) and _chance(st, 0.008):
		var ec := _pick_walk_cell(st)
		d.entity = true
		d.entity_cell = ec
		d.entity_kind = _pick_entity(def, st, ["smiler", "thing8", "deathmoth", "lightguide", "bone_thief"])

# =====================================================================================
# L93 山巅
# =====================================================================================

static func _mountain_height(seed: int, wx: float, wz: float, road_x: float) -> float:
	var ridge := _ridged2(seed, wx, wz, 1.0 / 260.0, 2, SALT_MTN)
	var broad := _fbm2(seed + 3, wx, wz, 1.0 / 108.0, 1, SALT_MTN + 3)
	var detail := _fbm2(seed + 7, wx, wz, 1.0 / 23.0, 1, SALT_MTN + 7)
	# 中频岩脊：把圆润的雪坡切成有棱线的山体。一层就够，
	# 再多会推高每块 361 点的数据耗时，也会把山脊便道切碎。
	var crag := _fbm2(seed + 13, wx, wz, 1.0 / 64.0, 1, SALT_MTN + 13)
	var h := 14.0 + ridge * 76.0 + (broad - 0.5) * 30.0 + (detail - 0.5) * 4.5 \
		+ (crag - 0.5) * 12.0
	# 冰川裂隙：高处的窄槽。只有高海拔才需要多算一层 ridged。
	if h > 42.0:
		var crev := _ridged2(seed + 11, wx, wz, 1.0 / 92.0, 1, SALT_MTN + 11)
		if crev > 0.845:
			h -= _smooth((crev - 0.845) / 0.155) * 9.5
	# 山脊便道：沿出生点中线压出一条较平缓的路线，保证有连续的可行走带。
	var trail := 1.0 - _smooth((absf(wx - road_x) - MTN_TRAIL_HALF) / 5.5)
	if trail > 0.0:
		var smooth_h := 14.0 + ridge * 70.0 + (broad - 0.5) * 18.0
		h = lerpf(h, smooth_h, trail * 0.88)
	return clampf(h, -4.0, 240.0)

static func _build_mountain(d, def: Dictionary, seed: int, cx: int, cz: int) -> void:
	var cell: float = d.cell
	var size: float = d.size
	var road_x := _road_x(cell)
	var origin_x := float(cx) * size
	var origin_z := float(cz) * size

	var heights := PackedFloat32Array()
	heights.resize(N * N)
	for j in range(N):
		var wz := _world_z(cz, j, cell)
		for i in range(N):
			var wx := _world_x(cx, i, cell)
			heights[j * N + i] = _mountain_height(seed, wx, wz, road_x)
	d.terrain = heights
	d.water_on = false

	# 坡度由相邻细采样算，边界样本两侧取同一批世界点，分类必然一致。
	for j in range(N):
		for i in range(N):
			var idx := j * N + i
			var il := maxi(i - 1, 0)
			var ir := mini(i + 1, N - 1)
			var jl := maxi(j - 1, 0)
			var jr := mini(j + 1, N - 1)
			var dx := (heights[j * N + ir] - heights[j * N + il]) / (2.0 * cell / float(HALF))
			var dz := (heights[jr * N + i] - heights[jl * N + i]) / (2.0 * cell / float(HALF))
			var slope := sqrt(dx * dx + dz * dz)
			var h := heights[idx]
			var code := Data.SURF_SNOW
			if slope > 0.72:
				code = Data.SURF_ROCK
			elif slope > 0.40 and h < 62.0:
				code = Data.SURF_SCREE
			elif h > 55.0:
				var ice := _value2(seed + 19, _world_x(cx, i, cell), _world_z(cz, j, cell),
					1.0 / 46.0, SALT_MTN + 19)
				if ice > 0.58:
					code = Data.SURF_ICE
			elif slope > 0.52:
				code = Data.SURF_ROCK
			d.surface[idx] = code

	var st: Array = [seed, cx, cz, SALT_FEATURE, 0]
	var margin := 2.0
	# 碎石与岩块。
	var rocks := _rangei(st, 3, 8)
	for _k in range(rocks):
		var lx := _rangef(st, margin, size - margin)
		var lz := _rangef(st, margin, size - margin)
		# 山脊便道保持通畅，大石头不要压在路上。
		if absf((origin_x + lx) - road_x) < MTN_TRAIL_HALF + 0.8:
			continue
		var gy := _height_bilinear(d, lx, lz)
		d.features.append({
			"type": "boulder",
			"pos": Vector3(lx, gy - 0.1, lz),
			"radius": _rangef(st, 0.22, 1.45),
			"seed": _rnd(st) & 0xFFFF,
		})
	# 陡直的岩壁 / 冰壁：从地表拔起，制造"无基孤峰"的断面。
	var slabs := _rangei(st, 1, 3)
	for _s in range(slabs):
		var lx2 := _rangef(st, 2.5, size - 2.5)
		var lz2 := _rangef(st, 2.5, size - 2.5)
		if absf((origin_x + lx2) - road_x) < MTN_TRAIL_HALF + 2.0:
			continue
		var gy2 := _height_bilinear(d, lx2, lz2)
		d.features.append({
			"type": "rockface",
			"pos": Vector3(lx2, gy2 - 0.3, lz2),
			"size": Vector3(_rangef(st, 2.2, 7.5), _rangef(st, 2.5, 9.0), _rangef(st, 0.8, 2.6)),
			"yaw": _rangef(st, 0.0, TAU),
			"seed": _rnd(st) & 0xFFFF,
		})
	# 稀疏树木：只在坡度小于 10° 的平地上，海拔低于 48 米。
	var trees := _rangei(st, 0, 4)
	for _t in range(trees):
		var lx3 := _rangef(st, 2.0, size - 2.0)
		var lz3 := _rangef(st, 2.0, size - 2.0)
		if absf((origin_x + lx3) - road_x) < MTN_TRAIL_HALF + 1.0:
			continue
		var gy3 := _height_bilinear(d, lx3, lz3)
		if gy3 > 48.0:
			continue
		var slope3 := _slope_bilinear(d, lx3, lz3)
		if slope3 > 0.18:
			continue
		d.features.append({
			"type": "tree",
			"pos": Vector3(lx3, gy3 - 0.05, lz3),
			"height": _rangef(st, 2.2, 5.6),
			"species": _rangei(st, 0, 3),
			"seed": _rnd(st) & 0xFFFF,
		})
	# 冰棱与蓝冰堆。
	if _chance(st, 0.35):
		var lx4 := _rangef(st, 2.0, size - 2.0)
		var lz4 := _rangef(st, 2.0, size - 2.0)
		var gy4 := _height_bilinear(d, lx4, lz4)
		d.features.append({
			"type": "ice_shard",
			"pos": Vector3(lx4, gy4, lz4),
			"height": _rangef(st, 0.6, 2.6),
			"radius": _rangef(st, 0.18, 0.55),
			"seed": _rnd(st) & 0xFFFF,
		})
	# 红黄帐篷与冻尸：Wiki 写帐篷里常有猎犬与苦痛者，冻尸埋在雪里。
	if _chance(st, 0.020):
		var lx5 := _rangef(st, 3.0, size - 3.0)
		var lz5 := _rangef(st, 3.0, size - 3.0)
		var gy5 := _height_bilinear(d, lx5, lz5)
		d.features.append({
			"type": "tent",
			"pos": Vector3(lx5, gy5, lz5),
			"yaw": _rangef(st, 0.0, TAU),
			"color": _rangei(st, 0, 1),
			"seed": _rnd(st) & 0xFFFF,
		})
		if _chance(st, 0.30):
			d.entity = true
			d.entity_cell = Vector2i(
				clampi(int(lx5 / cell), 0, 7), clampi(int(lz5 / cell), 0, 7))
			# 原页只允许帐篷里出现实体：hound 与 Wretch 共占 30%，
			# 这里按 7:3 分配。帐外的雪坡上不会再刷任何实体。
			d.entity_kind = "wretch" if _chance(st, 0.30) else "dog"
	if _chance(st, 0.045):
		var lx6 := _rangef(st, 2.0, size - 2.0)
		var lz6 := _rangef(st, 2.0, size - 2.0)
		var gy6 := _height_bilinear(d, lx6, lz6)
		d.features.append({
			"type": "corpse",
			"pos": Vector3(lx6, gy6, lz6),
			"yaw": _rangef(st, 0.0, TAU),
			"seed": _rnd(st) & 0xFFFF,
		})
	# 风声与雪雾由流式器统一处理；这里只放少量冷色补光，模拟冰面反光。
	if _chance(st, 0.20):
		var lx7 := _rangef(st, 1.0, size - 1.0)
		var lz7 := _rangef(st, 1.0, size - 1.0)
		var gy7 := _height_bilinear(d, lx7, lz7)
		d.lights.append({
			"pos": Vector3(lx7, gy7 + 1.2, lz7),
			"energy": _rangef(st, 0.25, 0.65),
			"range": _rangef(st, 5.0, 10.0),
			"color": 1,
			"flicker": false,
		})

# =====================================================================================
# L404 抽象
# =====================================================================================

static func _abstract_height(seed: int, wx: float, wz: float, cell: float) -> float:
	var ci := floori(wx / cell)
	var cj := floori(wz / cell)
	# 每格一个 ±0.24 米的小台阶；台阶落在细网格上读作缓坡，玩家能走。
	var tile := (Grid.hash01(seed, ci, cj, SALT_ABS) - 0.5) * 0.48
	# 大块平台：量化成 0.30 米一档，制造不连续的大色块。
	# 幅度压在 ±0.6 米内，相邻格最大落差仍小于 1 米，不会把地面切成不可走的墙。
	var plate := floorf((_fbm2(seed + 5, wx, wz, 1.0 / 62.0, 2, SALT_ABS + 5) - 0.5) * 4.0) * 0.30
	return clampf(tile + plate, -1.2, 2.4)

static func _build_abstract(d, def: Dictionary, seed: int, cx: int, cz: int) -> void:
	var cell: float = d.cell
	var size: float = d.size
	var origin_x := float(cx) * size
	var origin_z := float(cz) * size

	var heights := PackedFloat32Array()
	heights.resize(N * N)
	for j in range(N):
		var wz := _world_z(cz, j, cell)
		for i in range(N):
			var wx := _world_x(cx, i, cell)
			heights[j * N + i] = _abstract_height(seed, wx, wz, cell)
	d.terrain = heights
	d.water_on = false

	for j in range(N):
		var wz2 := _world_z(cz, j, cell)
		for i in range(N):
			var wx2 := _world_x(cx, i, cell)
			var ci := floori(wx2 / cell)
			var cj := floori(wz2 / cell)
			d.surface[j * N + i] = Data.SURF_ABS_A + int(Grid.noise01(seed, ci, cj, SALT_SURF) * 3.0) % 3

	var st: Array = [seed, cx, cz, SALT_FEATURE, 0]
	var margin := 1.2
	# 悬浮体块：大头朝下的巨块、薄板、倾斜平面。
	var floats := _rangei(st, 5, 9)
	for _k in range(floats):
		var lx := _rangef(st, margin, size - margin)
		var lz := _rangef(st, margin, size - margin)
		var y := _rangef(st, 3.5, 18.0)
		var w := _rangef(st, 1.2, 7.5)
		var h := _rangef(st, 0.35, 3.6)
		var dep := _rangef(st, 1.2, 7.5)
		var kind := "float_block"
		if _chance(st, 0.28):
			kind = "slab"
			w = _rangef(st, 5.0, 14.0)
			dep = _rangef(st, 2.2, 5.5)
			h = _rangef(st, 0.28, 0.7)
		elif _chance(st, 0.16):
			kind = "monolith"
			w = _rangef(st, 0.7, 1.8)
			dep = _rangef(st, 0.7, 1.8)
			h = _rangef(st, 5.0, 13.0)
		d.features.append({
			"type": kind,
			"pos": Vector3(lx, y, lz),
			"size": Vector3(w, h, dep),
			"rot": Vector3(_rangef(st, -0.55, 0.55), _rangef(st, 0.0, TAU), _rangef(st, -0.55, 0.55)),
			"color": _rangei(st, 0, 2),
			"seed": _rnd(st) & 0xFFFF,
		})
	# 斜插地表的大平面：空间被切开的感觉。
	var planes := _rangei(st, 1, 2)
	for _p in range(planes):
		var lx2 := _rangef(st, 2.0, size - 2.0)
		var lz2 := _rangef(st, 2.0, size - 2.0)
		var gy2 := _height_bilinear(d, lx2, lz2)
		d.features.append({
			"type": "glitch_plane",
			"pos": Vector3(lx2, gy2 + _rangef(st, 1.5, 7.0), lz2),
			"size": Vector3(_rangef(st, 6.0, 18.0), _rangef(st, 6.0, 16.0), 0.12),
			"rot": Vector3(_rangef(st, -0.9, 0.9), _rangef(st, 0.0, TAU), _rangef(st, -0.9, 0.9)),
			"color": _rangei(st, 0, 2),
			"seed": _rnd(st) & 0xFFFF,
		})
	# 过度重复：一整排一模一样的方柱，按世界块坐标决定是否出现。
	if Grid.hash01(seed, cx, cz, SALT_ABS + 23) < 0.22:
		var along_x := Grid.hash_u32(seed, cx, cz, SALT_ABS + 29) % 2 == 0
		var count := _rangei(st, 6, 10)
		var base_x := _rangef(st, 2.0, size - 6.0)
		var base_z := _rangef(st, 2.0, size - 6.0)
		var base_y := _rangef(st, 4.0, 10.0)
		var col := _rangei(st, 0, 2)
		for k in range(count):
			var off := float(k) * 2.1
			var px := base_x + off if along_x else base_x
			var pz := base_z if along_x else base_z + off
			if px > size - 1.0 or pz > size - 1.0:
				break
			d.features.append({
				"type": "monolith",
				"pos": Vector3(px, base_y, pz),
				"size": Vector3(0.55, 6.5, 0.55),
				"rot": Vector3(0.0, 0.0, 0.0),
				"color": col,
				"seed": 0,
			})
	# 地面上的低矮色块，像坏掉的渲染批次。
	if _chance(st, 0.55):
		var lx3 := _rangef(st, 1.5, size - 1.5)
		var lz3 := _rangef(st, 1.5, size - 1.5)
		var gy3 := _height_bilinear(d, lx3, lz3)
		d.features.append({
			"type": "float_block",
			"pos": Vector3(lx3, gy3 + 0.25, lz3),
			"size": Vector3(_rangef(st, 1.5, 5.0), _rangef(st, 0.2, 0.8), _rangef(st, 1.5, 5.0)),
			"rot": Vector3(0.0, _rangef(st, 0.0, TAU), 0.0),
			"color": _rangei(st, 0, 2),
			"seed": _rnd(st) & 0xFFFF,
		})
	# 异常色光：红 / 青 / 紫，按块稀疏分布。
	var lights := _rangei(st, 1, 3)
	for _l in range(lights):
		var lx4 := _rangef(st, 1.0, size - 1.0)
		var lz4 := _rangef(st, 1.0, size - 1.0)
		var gy4 := _height_bilinear(d, lx4, lz4)
		d.lights.append({
			"pos": Vector3(lx4, gy4 + _rangef(st, 1.2, 6.0), lz4),
			"energy": _rangef(st, 0.6, 2.2),
			"range": _rangef(st, 5.0, 13.0),
			"color": _rangei(st, 2, 4),
			"flicker": _chance(st, 0.35),
		})
	# 垂直发光缝：一道从地面升起的极薄色带。
	if _chance(st, 0.22):
		var lx5 := _rangef(st, 2.0, size - 2.0)
		var lz5 := _rangef(st, 2.0, size - 2.0)
		var gy5 := _height_bilinear(d, lx5, lz5)
		d.features.append({
			"type": "glitch_plane",
			"pos": Vector3(lx5, gy5 + 3.0, lz5),
			"size": Vector3(0.08, 4.0, _rangef(st, 3.0, 9.0)),
			"rot": Vector3(0.0, _rangef(st, 0.0, TAU), 0.0),
			"color": _rangei(st, 0, 2),
			"emissive": true,
			"seed": _rnd(st) & 0xFFFF,
		})
	if (cx != 0 or cz != 0) and _chance(st, 0.010):
		var ec := _pick_walk_cell(st)
		d.entity = true
		d.entity_cell = ec
		d.entity_kind = _pick_entity(def, st, ["wm_face", "hack", "bone_thief"])

# =====================================================================================
# 通用兜底地形
# =====================================================================================

static func _build_hills(d, _def: Dictionary, seed: int, cx: int, cz: int) -> void:
	var cell: float = d.cell
	var heights := PackedFloat32Array()
	heights.resize(N * N)
	for j in range(N):
		var wz := _world_z(cz, j, cell)
		for i in range(N):
			var wx := _world_x(cx, i, cell)
			var h := (_fbm2(seed, wx, wz, 1.0 / 90.0, 4, SALT_MTN) - 0.5) * 14.0
			heights[j * N + i] = h
			d.surface[j * N + i] = Data.SURF_SCREE if h > 2.0 else Data.SURF_MOSS
	d.terrain = heights

# =====================================================================================
# 取高度与坡度
# =====================================================================================

static func _height_bilinear(d, lx: float, lz: float) -> float:
	return _grid_bilinear(d.terrain, d.cell, lx, lz)

static func _ceil_bilinear(d, lx: float, lz: float) -> float:
	if d.ceil_terrain.is_empty():
		return _grid_bilinear(d.terrain, d.cell, lx, lz) + 4.0
	return _grid_bilinear(d.ceil_terrain, d.cell, lx, lz)

static func _grid_bilinear(arr: PackedFloat32Array, cell: float, lx: float, lz: float) -> float:
	if arr.is_empty():
		return 0.0
	var step := cell / float(HALF)
	var fx := lx / step + 1.0
	var fz := lz / step + 1.0
	var i0 := clampi(floori(fx), 0, N - 2)
	var j0 := clampi(floori(fz), 0, N - 2)
	var tx := clampf(fx - float(i0), 0.0, 1.0)
	var tz := clampf(fz - float(j0), 0.0, 1.0)
	var a := arr[j0 * N + i0]
	var b := arr[j0 * N + i0 + 1]
	var c := arr[(j0 + 1) * N + i0]
	var e := arr[(j0 + 1) * N + i0 + 1]
	return lerpf(lerpf(a, b, tx), lerpf(c, e, tx), tz)

static func _slope_bilinear(d, lx: float, lz: float) -> float:
	var step: float = float(d.cell) / float(HALF)
	var dx: float = (_height_bilinear(d, lx + step, lz) - _height_bilinear(d, lx - step, lz)) / (2.0 * step)
	var dz: float = (_height_bilinear(d, lx, lz + step) - _height_bilinear(d, lx, lz - step)) / (2.0 * step)
	return sqrt(dx * dx + dz * dz)

# =====================================================================================
# 补给 / 实体 / 切出点
# =====================================================================================

static func _sorted_loot_keys(def: Dictionary) -> Array:
	var loot: Dictionary = def.get("loot", {})
	var keys: Array = loot.keys()
	keys.sort()
	return keys

static func _roll_loot(def: Dictionary, st: Array) -> String:
	var loot: Dictionary = def.get("loot", {})
	var keys := _sorted_loot_keys(def)
	if keys.is_empty():
		return ""
	var total := 0.0
	for k in keys:
		total += maxf(0.0, float(loot[k]))
	if total <= 0.0:
		return ""
	var roll := _randf(st) * total
	for k in keys:
		roll -= maxf(0.0, float(loot[k]))
		if roll <= 0.0:
			return str(k)
	return str(keys[keys.size() - 1])

static func _pick_walk_cell(st: Array) -> Vector2i:
	return Vector2i(_rangei(st, 1, 6), _rangei(st, 1, 6))

static func _pick_entity(def: Dictionary, st: Array, fallback: Array) -> String:
	var choices: Array = []
	var weights: Array = []
	for e in def.get("entities", []):
		var kind := str(e.get("kind", ""))
		var ch := maxf(0.0, float(e.get("chance", 0.0)))
		if kind != "" and ch > 0.0:
			choices.append(kind)
			weights.append(ch)
	if choices.is_empty():
		return str(_pick(st, fallback))
	var total := 0.0
	for w in weights:
		total += float(w)
	if total <= 0.0:
		return str(_pick(st, choices))
	var roll := _randf(st) * total
	for i in range(choices.size()):
		roll -= float(weights[i])
		if roll <= 0.0:
			return str(choices[i])
	return str(choices[choices.size() - 1])

## 切出点朝向：洞穴地板、山壁、抽象空间的空气。
static func _tear_surface(kit: String) -> String:
	match kit:
		"cave":
			return "floor"
		"mountain":
			return "wall"
		_:
			return "air"

static func warmup_ids(def: Dictionary) -> Array:
	var out: Array = []
	var loot: Dictionary = def.get("loot", {})
	var keys: Array = loot.keys()
	keys.sort()
	for k in keys:
		out.append(str(k))
	return out

static func _place_generic(d, def: Dictionary, seed: int, cx: int, cz: int) -> void:
	var st: Array = [seed, cx, cz, SALT_LOOT, 0]
	# 补给：每块 9% 概率一份，落在可走地表上。
	if _chance(st, 0.09):
		var cell_size: float = d.cell
		var lx := _rangef(st, 0.8, d.size - 0.8)
		var lz := _rangef(st, 0.8, d.size - 0.8)
		var y := _height_bilinear(d, lx, lz)
		var loot_id := _roll_loot(def, st)
		if loot_id != "":
			d.loot.append({
				"id": loot_id,
				"cell": Vector2i(
					clampi(int(lx / cell_size), 0, 7),
					clampi(int(lz / cell_size), 0, 7)),
				"count": 1,
				"ox": int((lx - (float(clampi(int(lx / cell_size), 0, 7)) + 0.5) * cell_size) * 1000.0),
				"oz": int((lz - (float(clampi(int(lz / cell_size), 0, 7)) + 0.5) * cell_size) * 1000.0),
				"y": y + 0.06,
			})
	# 切出点：低概率，避开出生块。位置取一块可走地表，贴地或贴岩壁。
	if (cx != 0 or cz != 0) and _chance(st, 0.012):
		var lx2 := _rangef(st, 1.4, d.size - 1.4)
		var lz2 := _rangef(st, 1.4, d.size - 1.4)
		var y2 := _height_bilinear(d, lx2, lz2)
		var surf := _tear_surface(str(d.outdoor_kit))
		var n := Vector3.UP if surf == "floor" else Vector3(0, 0, 1)
		d.features.append({
			"type": "tear",
			"pos": Vector3(lx2, y2 + (0.04 if surf == "floor" else 1.15), lz2),
			"normal": n,
			"surface": surf,
		})
	# 实体：几何层已经标了 kind 的块不再重复掷骰。
	# L93 的实体只能来自帐篷（原页写「All discovered entities ... perish in Level 93」，
	# Smilers / Howlers 之类非实体也不会刷新）。雪坡上不补掷。
	if str(d.outdoor_kit) != "mountain" and not d.entity \
			and (cx != 0 or cz != 0) and _chance(st, 0.002):
		d.entity = true
		d.entity_cell = _pick_walk_cell(st)
		d.entity_kind = _pick_entity(def, st, ["smiler", "deathmoth", "faceling"])
