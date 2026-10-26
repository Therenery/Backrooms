extends RefCounted
## Level 37「浅水」(Sublimity / Poolrooms) 分块生成器。
##
## Wiki 要点（backrooms-wiki.wikidot.com/level-37，2026-10-27 抓取）：
##   白瓷砖泡在温水中，齐膝到齐腰；水面有持续的细微涟漪；水中立着
##   过量的柱子，很多开阔水域没有可供攀上的台沿；光照从奇怪的角度
##   打进来，有些区域完全陷在黑暗里；楼梯直接下到深水坑；泻盐水
##   安神；完全没有实体。工程里没有 L130/L43/L233，出口按邻接表
##   映射到 L7（水）/ L11（切出）/ L6（暗巷，进 GRAPH 兜底表）。
##
## 与 L7 的区别：这里没有岸。海床永远在水下 0.4~1.9 m，玩家全程
## 涉水（def 没有 swim，游泳逻辑不触发）。地面是缓起伏的白瓷砖，
## 低洼处铺沙；水面统一在 WATER_Y，跨块不会出现台阶。
##
## 确定性：所有随机来自 Grid.hash_u32 / hash01 / noise01 与
## chunk_outdoor 的静态噪声表；没有 randi/randf/Time，没有跨块递推。
## 低频高度只由世界坐标决定，相邻块共享边逐位一致。

const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")
const Data := preload("res://scripts/world/chunk/chunk_data.gd")
const Out := preload("res://scripts/world/chunk/gen/chunk_outdoor.gd")

const N := Data.TERRAIN_N
const HALF := Data.TERRAIN_SUB

## 水面高度。水面网格、泳圈、出生点都读这个值。
const WATER_Y := 0.0

## 生成盐。与其它层的盐错开，保证噪声不复用。
const SALT_SHALLOW := 0x37C0FFEE
const SALT_PIT := 0x5A17D00D
const SALT_LANDMARK := 0x2C0FFEE7
const SALT_PROP := 0x6E11C0DE
const SALT_FEATURE := 0x1D0BEEF5

## 区域哈希：4×4 块一个区域，每区域最多一个地标。
const REGION := 4

## 出生格中心（世界坐标）。出生点周围抬一块瓷砖浅台，保证落地是干的
## （相对水面只剩 0.4 m 深度，站在台上视线在水上）。
const SPAWN_WX := 4.5 * 5.2
const SPAWN_WZ := 4.5 * 5.2

## 地板深度范围。水下 0.38~1.85 m：齐膝到齐胸，永远走得出，没有溺水。
const FLOOR_MAX := -0.38
const FLOOR_MIN := -1.85

static func build(def: Dictionary, seed: int, cx: int, cz: int) -> Data:
	Out._ensure_noise_table(seed)
	var cell := Grid.cell_size(def)
	var d = Data.new(cx, cz, seed, cell, float(def.get("wall_h", 3.6)))
	d.outdoor_kit = "shallow"
	Out._open_everything(d, seed, cx, cz)
	d.surface.resize(N * N)
	d.surface.fill(Data.SURF_SHALLOW_TILE)
	_build_floor(d, seed)
	_place_pillars(d, def, cell, seed, cx, cz)
	_place_rails(d, def, cell, seed, cx, cz)
	_place_doorframes(d, def, cell, seed, cx, cz)
	_place_benches(d, def, cell, seed, cx, cz)
	_place_landmark(d, cell, seed, cx, cz)
	_place_interactables(d, def, cell, seed, cx, cz)
	_place_lights(d, def, seed, cx, cz)
	_place_extras(d, seed, cx, cz)
	return d

# =====================================================================================
# 高度场与地表
# =====================================================================================

## 低频地板：52 m 波长的缓起伏 + 部分区域的 0.15 m 台地量化。
## 只在本块范围内隔点求值再加双线性插值（与 ocean 同一套做法），
## 格点只由世界坐标决定，接缝两侧用同一批格点与同一组插值权重。
static func _slow_floor(seed: int, wx: float, wz: float) -> float:
	var h := -0.86 + (Out._fbm2(seed, wx, wz, 1.0 / 52.0, 2, SALT_SHALLOW) - 0.5) * 0.92
	# 泳池台地：低频掩码强的区域把地板量化成 0.15 m 一档的瓷砖台阶，
	# 读起来像被水淹没的池底分格。掩码弱的地方保持平滑过渡。
	var mask := Out._value2(seed + 13, wx, wz, 1.0 / 38.0, SALT_SHALLOW + 13)
	if mask > 0.55:
		var q := floorf(h / 0.15) * 0.15
		h = lerpf(h, q, Out._smooth((mask - 0.55) / 0.12))
	# 出生点周围抬一块浅台：离出生格中心越近越浅。
	var dx := wx - SPAWN_WX
	var dz := wz - SPAWN_WZ
	var dist := sqrt(dx * dx + dz * dz)
	var clear := Out._smooth(clampf((dist - 5.0) / 11.0, 0.0, 1.0))
	return lerpf(-0.52, h, clear)

## 地块内深水坑参数。30% 的块有一个坑，坑完全落在块内部
## （中心离每条边至少 r + 2.0 m），邻块的高度不受影响。
static func _pit_of(d, seed: int) -> Dictionary:
	var h := Grid.hash_u32(seed, d.cx, d.cz, SALT_PIT)
	if h % 100 >= 30:
		return {}
	var r := 3.0 + 1.6 * Grid.hash01(seed, d.cx, d.cz, SALT_PIT + 1)
	var pm := r + 2.0
	var size: float = d.size
	if size <= pm * 2.0 + 2.0:
		return {}
	# 出生块不把坑压在出生格附近。
	var min_d := 2.0
	if d.cx == 0 and d.cz == 0:
		min_d = 11.0
	var px := pm + (size - pm * 2.0) * Grid.hash01(seed, d.cx, d.cz, SALT_PIT + 2)
	var pz := pm + (size - pm * 2.0) * Grid.hash01(seed, d.cx, d.cz, SALT_PIT + 3)
	var sx := absf(px - SPAWN_WX + float(d.cx) * size)
	var sz := absf(pz - SPAWN_WZ + float(d.cz) * size)
	if d.cx == 0 and d.cz == 0 and sqrt(sx * sx + sz * sz) < min_d + r:
		return {}
	return {
		"x": px, "z": pz, "r": r,
		"depth": 0.55 + 0.35 * Grid.hash01(seed, d.cx, d.cz, SALT_PIT + 4),
		"grade": int(h & 0xFFFF),
	}

static func _build_floor(d, seed: int) -> void:
	var cell: float = d.cell
	var heights := PackedFloat32Array()
	heights.resize(N * N)
	var ln := (N + 3) / 2
	var lattice := PackedFloat32Array()
	lattice.resize(ln * ln)
	for lj in range(ln):
		var wz := Out._world_z(d.cz, lj * 2 - 1, cell)
		for li in range(ln):
			var wx := Out._world_x(d.cx, li * 2 - 1, cell)
			lattice[lj * ln + li] = _slow_floor(seed, wx, wz)
	var pit := _pit_of(d, seed)
	var pit_cx: float = float(d.cx) * d.size + float(pit.get("x", 0.0))
	var pit_cz: float = float(d.cz) * d.size + float(pit.get("z", 0.0))
	var pit_r2: float = float(pit.get("r", 0.0)) * float(pit.get("r", 0.0))
	for j in range(N):
		var fj := (float(j) + 1.0) * 0.5
		var j0 := int(fj)
		var tz := fj - float(j0)
		var j1 := mini(j0 + 1, ln - 1)
		var row0 := j0 * ln
		var row1 := j1 * ln
		for i in range(N):
			var fi := (float(i) + 1.0) * 0.5
			var i0 := int(fi)
			var tx := fi - float(i0)
			var i1 := mini(i0 + 1, ln - 1)
			var h := lerpf(
				lerpf(lattice[row0 + i0], lattice[row0 + i1], tx),
				lerpf(lattice[row1 + i0], lattice[row1 + i1], tx), tz)
			# 细采样级的 7 cm 瓷砖起伏：整数世界细采样索引做哈希，
			# 邻块共享边上的值逐位一致。
			var gx: int = int(d.cx) * Grid.CHUNK_CELLS * HALF + (i - 1)
			var gz: int = int(d.cz) * Grid.CHUNK_CELLS * HALF + (j - 1)
			h += (Grid.noise01(seed, gx, gz, SALT_SHALLOW + 21) - 0.5) * 0.14
			# 深水坑：坑边完全落在块内，carve 半径外严格为 0。
			if not pit.is_empty():
				var ddx := Out._world_x(d.cx, i, cell) - pit_cx
				var ddz := Out._world_z(d.cz, j, cell) - pit_cz
				var d2 := ddx * ddx + ddz * ddz
				if d2 < pit_r2:
					h -= float(pit["depth"]) * Out._smooth(1.0 - sqrt(d2) / float(pit["r"]))
			h = clampf(h, FLOOR_MIN, FLOOR_MAX)
			heights[idx_of(i, j)] = h
			var wx2 := Out._world_x(d.cx, i, cell)
			var wz2 := Out._world_z(d.cz, j, cell)
			d.surface[idx_of(i, j)] = _surface_for(seed, h, wx2, wz2)
	d.terrain = heights
	d.water_on = true
	d.water_y = WATER_Y

static func idx_of(i: int, j: int) -> int:
	return j * N + i

## 地表类型：瓷砖为主，低洼处有沙。分类只看世界坐标，
## 相邻块在同一采样点上结果一致。
static func _surface_for(seed: int, h: float, wx: float, wz: float) -> int:
	if Grid.noise01(seed, int(wx * 8.0), int(wz * 8.0), SALT_SHALLOW + 31) > 0.72 \
			and h < -0.72:
		return Data.SURF_SHALLOW_SAND
	return Data.SURF_SHALLOW_TILE

# =====================================================================================
# 水中构件
# =====================================================================================

## 生成器只写数据，几何由 chunk_streamer 的 shallow 分支建。
## 位置都在块内部留边，不跨接缝；高度取自本块高度场。

## 柱子：水中立着的白瓷砖方柱，顶面高出水面 2.4~3.2 m。
static func _place_pillars(d, def: Dictionary, cell: float, seed: int,
		cx: int, cz: int) -> void:
	var size: float = d.size
	var count := 3 + int(Grid.hash_u32(seed, cx, cz, SALT_FEATURE) % 3)
	var pit := _pit_of(d, seed)
	var pit_cx: float = float(cx) * size + float(pit.get("x", -9999.0))
	var pit_cz: float = float(cz) * size + float(pit.get("z", -9999.0))
	var pit_r: float = float(pit.get("r", 0.0))
	var st: Array = [seed, cx, cz, SALT_FEATURE, 0]
	for k in range(count):
		var margin := 2.2
		var lx := margin + (size - margin * 2.0) * Out._randf(st)
		var lz := margin + (size - margin * 2.0) * Out._randf(st)
		var wx := float(cx) * size + lx
		var wz := float(cz) * size + lz
		# 出生格 3 m 内不放，柱子不压出生视线。
		if cx == 0 and cz == 0 and Vector2(wx - SPAWN_WX, wz - SPAWN_WZ).length() < 3.4:
			continue
		# 深水坑里不放柱子，楼梯要落到坑底。
		if not pit.is_empty() and Vector2(wx - pit_cx, wz - pit_cz).length() < pit_r + 1.2:
			continue
		var fy := Out._height_bilinear(d, lx, lz)
		var top := WATER_Y + 2.4 + 0.8 * Out._randf(st)
		var w := 0.62 + 0.5 * Out._randf(st)
		d.features.append({
			"type": "shallow_pillar",
			"pos": Vector3(lx, fy, lz),
			"size": Vector3(w, top - fy, w),
			"yaw": Out._rangef(st, 0.0, TAU),
			"seed": Out._rnd(st) & 0xFFFF,
		})

## 扶手：一段立在水里的金属栏杆。很多开阔水域没有台沿，
## 栏杆是唯一提示"这里以前是池边"的东西。
static func _place_rails(d, def: Dictionary, cell: float, seed: int,
		cx: int, cz: int) -> void:
	var size: float = d.size
	var st: Array = [seed, cx, cz, SALT_FEATURE, 0]
	var count := int(Grid.hash_u32(seed, cx, cz, SALT_FEATURE + 2) % 100) / 100.0
	var n := 1 if count < 0.62 else 2
	if cx == 0 and cz == 0:
		n = mini(n, 1)
	for k in range(n):
		var margin := 3.0
		var lx := margin + (size - margin * 2.0) * Out._randf(st)
		var lz := margin + (size - margin * 2.0) * Out._randf(st)
		var fy := Out._height_bilinear(d, lx, lz)
		d.features.append({
			"type": "shallow_rail",
			"pos": Vector3(lx, fy, lz),
			"yaw": Out._rangef(st, 0.0, TAU),
			"length": 3.2 + 2.2 * Out._randf(st),
			"seed": Out._rnd(st) & 0xFFFF,
		})

## 半淹的门框：两根门垛加一根门楣，后面没有墙，也通向任何地方。
static func _place_doorframes(d, def: Dictionary, cell: float, seed: int,
		cx: int, cz: int) -> void:
	var size: float = d.size
	var st: Array = [seed, cx, cz, SALT_FEATURE, 0]
	var n := 1 + int(Grid.hash_u32(seed, cx, cz, SALT_FEATURE + 3) % 2)
	if cx == 0 and cz == 0:
		n = 1
	for k in range(n):
		var margin := 3.0
		var lx := margin + (size - margin * 2.0) * Out._randf(st)
		var lz := margin + (size - margin * 2.0) * Out._randf(st)
		if cx == 0 and cz == 0 and Vector2(lx - 4.5 * cell, lz - 4.5 * cell).length() < 5.5:
			continue
		var fy := Out._height_bilinear(d, lx, lz)
		d.features.append({
			"type": "shallow_doorframe",
			"pos": Vector3(lx, fy, lz),
			"yaw": Out._rangef(st, 0.0, TAU),
			"w": 1.3 + 0.5 * Out._randf(st),
			"seed": Out._rnd(st) & 0xFFFF,
		})

## 瓷砖长椅：座面半淹在水下，支架陷在池底。
static func _place_benches(d, def: Dictionary, cell: float, seed: int,
		cx: int, cz: int) -> void:
	var size: float = d.size
	var st: Array = [seed, cx, cz, SALT_FEATURE, 0]
	var n := int(Grid.hash_u32(seed, cx, cz, SALT_FEATURE + 4) % 100) / 100.0
	var count := 2 if n < 0.34 else (1 if n < 0.72 else 0)
	for k in range(count):
		var margin := 2.6
		var lx := margin + (size - margin * 2.0) * Out._randf(st)
		var lz := margin + (size - margin * 2.0) * Out._randf(st)
		var fy := Out._height_bilinear(d, lx, lz)
		d.features.append({
			"type": "shallow_bench",
			"pos": Vector3(lx, fy, lz),
			"yaw": Out._rangef(st, 0.0, TAU),
			"seed": Out._rnd(st) & 0xFFFF,
		})

# =====================================================================================
# 区域地标
# =====================================================================================

## 每 4×4 块一个区域，区域哈希决定是否有地标、落在哪一块、是什么。
## 柱廊：一排更高的柱子，是这一层少有的"建筑感"。
## 台阶：Wiki 点名的"楼梯直接下到深水坑"，需要本块恰好有坑；
## 没有坑时退化为柱廊。地标都在块内部，不碰接缝数据。
static func _place_landmark(d, cell: float, seed: int, cx: int, cz: int) -> void:
	var rx := Grid.floor_div(cx, REGION)
	var rz := Grid.floor_div(cz, REGION)
	if rx == 0 and rz == 0:
		return
	var h := Grid.hash_u32(seed, rx, rz, SALT_LANDMARK)
	if h % 100 >= 42:
		return
	var pick_x := int((h >> 8) & 0xFF) % REGION
	var pick_z := int((h >> 16) & 0xFF) % REGION
	if cx != rx * REGION + pick_x or cz != rz * REGION + pick_z:
		return
	var size: float = d.size
	var margin := 8.0
	var lx := margin + (size - margin * 2.0) * Grid.hash01(seed, cx, cz, SALT_LANDMARK + 1)
	var lz := margin + (size - margin * 2.0) * Grid.hash01(seed, cx, cz, SALT_LANDMARK + 2)
	var yaw := Grid.hash01(seed, cx, cz, SALT_LANDMARK + 3) * TAU
	var h2 := Grid.hash_u32(seed, cx, cz, SALT_LANDMARK + 4)
	var kind := int(h2 % 3)
	var pit := _pit_of(d, seed)
	if kind == 1 and pit.is_empty():
		kind = 0
	match kind:
		0:
			var fy := Out._height_bilinear(d, lx, lz)
			d.features.append({
				"type": "shallow_colonnade",
				"pos": Vector3(lx, fy, lz),
				"yaw": yaw,
				"count": 4 + int(h2 % 3),
				"seed": int(h2 & 0xFFFF),
			})
		1:
			d.features.append({
				"type": "shallow_stairs",
				"pos": Vector3(float(pit["x"]), 0.0, float(pit["z"])),
				"yaw": yaw,
				"steps": 5,
				"seed": int(h2 & 0xFFFF),
			})
		_:
			# 长椅围出一片歇脚的浅滩。
			var fy2 := Out._height_bilinear(d, lx, lz)
			d.features.append({
				"type": "shallow_ring",
				"pos": Vector3(lx, fy2, lz),
				"radius": 3.0 + 1.4 * Grid.hash01(seed, cx, cz, SALT_LANDMARK + 5),
				"seed": int(h2 & 0xFFFF),
			})

# =====================================================================================
# 可交互物
# =====================================================================================

## 每块 4~5 件。泳圈浮在水面，其余落在池底。
## 位置用整数格 + 世界哈希，确定性且不压出生格。
static func _place_interactables(d, def: Dictionary, cell: float, seed: int,
		cx: int, cz: int) -> void:
	var count := 4 + int(Grid.hash_u32(seed, cx, cz, SALT_PROP) % 2)
	var used := {}
	if cx == 0 and cz == 0:
		for z in range(3, 6):
			for x in range(3, 6):
				used[Vector2i(x, z)] = true
	var kinds := ["l37_ring", "l37_drain", "l37_sign", "l37_tiles"]
	var made := 0
	var guard := 0
	while made < count and guard < 64:
		guard += 1
		var hx := Grid.hash_u32(seed, cx * 131 + made, cz, SALT_PROP + 11 + guard)
		var hz := Grid.hash_u32(seed, cx, cz * 131 + made, SALT_PROP + 37 + guard)
		var x := int(hx % Grid.CHUNK_CELLS)
		var z := int(hz % Grid.CHUNK_CELLS)
		var cell_pos := Vector2i(x, z)
		if x < 1 or z < 1 or x > 6 or z > 6:
			continue
		if used.has(cell_pos):
			continue
		used[cell_pos] = true
		var kind := str(kinds[int((hx >> 8) + made) % kinds.size()])
		var center := Grid.local_cell_center(cell_pos, {"cell": cell})
		var gy := Out._height_bilinear(d, center.x, center.z)
		var y := gy + 0.05
		if kind == "l37_ring":
			y = WATER_Y + 0.05
		elif kind == "l37_sign":
			y = gy + 0.52
		d.props.append({
			"id": kind,
			"cell": cell_pos,
			"yaw": int(hx % 16),
			"collide": false,
			"y": y,
		})
		made += 1
	# 哈希分布极端时兜底：保底件数，位置固定但仍由块坐标决定。
	var fallback := [Vector2i(1, 1), Vector2i(6, 1), Vector2i(1, 6), Vector2i(6, 6), Vector2i(3, 1)]
	for fp in fallback:
		if made >= count:
			break
		var cp: Vector2i = fp
		if used.has(cp):
			continue
		used[cp] = true
		var c := Grid.local_cell_center(cp, {"cell": cell})
		var gy2 := Out._height_bilinear(d, c.x, c.z)
		d.props.append({
			"id": "l37_tiles",
			"cell": cp,
			"yaw": made * 3,
			"collide": false,
			"y": gy2 + 0.05,
		})
		made += 1

# =====================================================================================
# 灯光
# =====================================================================================

## Wiki：「光照从奇怪的角度打进来，有些区域完全陷在黑暗里」。
## 灯挂在水面以上 4~7 m 的半空（没有可见的灯具，光像是从建筑缺口漏下来的），
## 每块 0~2 盏；一半的块完全没有灯，配上雾就是成片的暗区。
## 能量与颜色读层定义 light_e / light_col 的约定：color 1 是冷白偏青。
static func _place_lights(d, def: Dictionary, seed: int, cx: int, cz: int) -> void:
	var h := Grid.hash_u32(seed, cx, cz, SALT_FEATURE + 7)
	var roll := h % 100
	if roll >= 46:
		return
	var count := 1 + int((h >> 8) & 1)
	var st: Array = [seed, cx, cz, SALT_FEATURE + 8, 0]
	var base_e: float = def.get("light_e", 2.4)
	for k in range(count):
		var lx := Out._rangef(st, 3.0, d.size - 3.0)
		var lz := Out._rangef(st, 3.0, d.size - 3.0)
		d.lights.append({
			"pos": Vector3(lx, WATER_Y + 4.2 + 2.6 * Out._randf(st), lz),
			"energy": base_e * (0.55 + 0.45 * Out._randf(st)),
			"range": 9.0 + 5.0 * Out._randf(st),
			"color": 1,
			"flicker": false,
		})

# =====================================================================================
# 切出点
# =====================================================================================

## Wiki：完全没有实体，补给也没有（层定义 loot 为空，不用掷）。
## 只掷切出点：低概率，避开出生块，贴在瓷砖地面上。
static func _place_extras(d, seed: int, cx: int, cz: int) -> void:
	var st: Array = [seed, cx, cz, SALT_PROP, 0]
	if (cx != 0 or cz != 0) and Out._chance(st, 0.012):
		var lx := Out._rangef(st, 1.4, d.size - 1.4)
		var lz := Out._rangef(st, 1.4, d.size - 1.4)
		var y := Out._height_bilinear(d, lx, lz)
		d.features.append({
			"type": "tear",
			"pos": Vector3(lx, y + 0.04, lz),
			"normal": Vector3.UP,
			"surface": "floor",
		})

# =====================================================================================
# 预热
# =====================================================================================

## 本层道具全是程序化几何，没有 glTF 模型要预热；补给表为空。
## 保留 loot key 展开，层定义以后补 loot 时不用改这里。
static func warmup_ids(def: Dictionary) -> Array:
	var out: Array = []
	var loot: Dictionary = def.get("loot", {})
	var keys: Array = loot.keys()
	keys.sort()
	for k in keys:
		out.append(str(k))
	return out
