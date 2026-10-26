extends RefCounted
## Level 7「深海恐惧」分块生成器。
##
## 地形骨架复用 chunk_outdoor：19×19 绝对高度、共享世界采样点、
## 全开放数据层（室外层没有墙，接缝探针照常通过）。
## 海平面是全局常数 SEA_Y，所有块的水面网格都落在同一个 Y 上，
## 因此跨块不会出现台阶。海床高度只由世界坐标决定，邻块共享边逐位一致。
##
## 尺度说明：Wiki 的深度分区是公里级（暮光带约 1 km、午夜带约 3 km、
## 深渊 7 km 以下）。分块窗口只有 5×5 块（约 190 m），按原文比例无法
## 在一个可视范围内表现出这些深度。这里把深度压缩到 3~26 m，
## 用光照/雾/建筑与骸骨密度表达分区，不改变“同一片海床”的连续性。

const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")
const Data := preload("res://scripts/world/chunk/chunk_data.gd")
const Out := preload("res://scripts/world/chunk/gen/chunk_outdoor.gd")

const N := Data.TERRAIN_N
const HALF := Data.TERRAIN_SUB

## 海平面。水面网格、出生点、游标道具都读这个值。
const SEA_Y := 0.0

## 生成盐。与 chunk_outdoor 的盐错开，保证同一条噪声不会被别的层复用。
const SALT_OCEAN := 0x7A31E5C9
const SALT_PROP := 0x3C6EF372
const SALT_LANDMARK := 0x5DE2A17B

## 区域哈希：4×4 块一个区域，每区域最多一个地标。
const REGION := 4

static func build(def: Dictionary, seed: int, cx: int, cz: int) -> Data:
	Out._ensure_noise_table(seed)
	var cell := Grid.cell_size(def)
	var d = Data.new(cx, cz, seed, cell, float(def.get("wall_h", 4.5)))
	d.outdoor_kit = "ocean"
	Out._open_everything(d, seed, cx, cz)
	d.surface.resize(N * N)
	d.surface.fill(Data.SURF_WATERBED)
	_build_ocean(d, seed)
	_place_entrance(d, cell, cx, cz)
	_place_landmark(d, cell, seed, cx, cz)
	_place_interactables(d, def, cell, seed, cx, cz)
	# 通用补给与切出点：沿用室外层的规则，海床上的补给会沉到底。
	Out._place_generic(d, def, seed, cx, cz)
	return d

# =====================================================================================
# 高度场
# =====================================================================================

## 稀疏岛屿：低频大块 × 更低频的掩码。两个值都取世界坐标，
## 所以岛屿边界跨块连续。blob 没过阈值时掩码不必求值。
static func _island_amount(seed: int, wx: float, wz: float) -> float:
	var blob := Out._value2(seed + 3, wx, wz, 1.0 / 170.0, SALT_OCEAN + 3)
	if blob <= 0.66:
		return 0.0
	var mask := Out._value2(seed + 5, wx, wz, 1.0 / 430.0, SALT_OCEAN + 5)
	var a := Out._smooth((blob - 0.66) / 0.20)
	var b := Out._smooth((mask - 0.52) / 0.18)
	return a * b

static func _reef_amount(seed: int, wx: float, wz: float) -> float:
	var r := Out._value2(seed + 9, wx, wz, 1.0 / 39.0, SALT_OCEAN + 9)
	if r <= 0.70:
		return 0.0
	return Out._smooth((r - 0.70) / 0.18)

## 低频高度：海床基准 + 岛屿 + 礁石 + 出生点挖空。
## 波长都在 ~40 m 以上，网格按 2 个采样点一格求值再加双线性插值，
## 视觉上没有区别，却把噪声调用量减到约三分之一。
static func _slow_floor(seed: int, wx: float, wz: float) -> float:
	var base := -15.0 + (Out._fbm2(seed, wx, wz, 1.0 / 112.0, 3, SALT_OCEAN) - 0.5) * 7.5
	var h := base
	var island := _island_amount(seed, wx, wz)
	if island > 0.001:
		var island_h := 1.3 + (Out._value2(seed + 7, wx, wz, 1.0 / 48.0, SALT_OCEAN + 7) - 0.5) * 2.8
		h = lerpf(base, island_h, island)
	var reef := _reef_amount(seed, wx, wz)
	h += reef * 5.2 * (1.0 - island)
	# 出生点周围挖空：入口平台下方一定是深水，玩家掉下去不会站在浅滩上。
	var dist := sqrt(wx * wx + wz * wz)
	var clear := Out._smooth(clampf((dist - 17.0) / 38.0, 0.0, 1.0))
	return lerpf(-14.2, h, clear)

## 单点求值（工具/文档用）。网格实际走 _slow_lattice + 插值。
static func _ocean_floor(seed: int, wx: float, wz: float, cell: float) -> float:
	var h := _slow_floor(seed, wx, wz)
	# 细采样级的碎石起伏：用整数世界细采样索引做哈希，邻块同一采样点同值。
	var step := cell / float(HALF)
	var gx := roundi(wx / step)
	var gz := roundi(wz / step)
	h += (Grid.noise01(seed, gx, gz, SALT_OCEAN + 21) - 0.5) * 0.75
	return clampf(h, -26.0, 5.0)

static func _surface_for(seed: int, h: float, gx: int, gz: int) -> int:
	if h > SEA_Y - 0.25:
		return Data.SURF_ROCK
	if h > SEA_Y - 3.2:
		return Data.SURF_SCREE
	if Grid.noise01(seed, gx, gz, SALT_OCEAN + 31) > 0.77:
		return Data.SURF_MOSS
	return Data.SURF_WATERBED

static func _build_ocean(d, seed: int) -> void:
	var cell: float = d.cell
	var heights := PackedFloat32Array()
	heights.resize(N * N)
	# 低频场只在本块范围内隔点求值：奇数采样点构成世界坐标上的固定格点，
	# 偶数点由左右/上下两个格点线性插值。格点值只由世界坐标决定，
	# 相邻块在共享边上用的是同一批格点与同一个插值权重，接缝逐位一致。
	var ln := (N + 3) / 2
	var lattice := PackedFloat32Array()
	lattice.resize(ln * ln)
	for lj in range(ln):
		var wz := Out._world_z(d.cz, lj * 2 - 1, cell)
		for li in range(ln):
			var wx := Out._world_x(d.cx, li * 2 - 1, cell)
			lattice[lj * ln + li] = _slow_floor(seed, wx, wz)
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
			var idx := j * N + i
			var gx: int = int(d.cx) * Grid.CHUNK_CELLS * HALF + (i - 1)
			var gz: int = int(d.cz) * Grid.CHUNK_CELLS * HALF + (j - 1)
			h += (Grid.noise01(seed, gx, gz, SALT_OCEAN + 21) - 0.5) * 0.75
			h = clampf(h, -26.0, 5.0)
			heights[idx] = h
			d.surface[idx] = _surface_for(seed, h, gx, gz)
	d.terrain = heights
	d.water_on = true
	d.water_y = SEA_Y

# =====================================================================================
# 入口平台
# =====================================================================================

## 出生块的混凝土平台。Wiki 的入口房间建在吊顶上、离水面约 4.5 m；
## 分块层不做整片吊顶（会挡住远景并增加每块成本），只把入口做成
## 一座带屋顶的平台，保留“从高处跳进海里、再沿坡道爬回来”的动线。
static func _place_entrance(d, cell: float, cx: int, cz: int) -> void:
	if cx != 0 or cz != 0:
		return
	var c := Grid.local_cell_center(Vector2i(4, 4), {"cell": cell})
	d.features.append({
		"type": "ocean_deck",
		"pos": Vector3(c.x, SEA_Y + 0.55, c.z),
		"size": Vector3(12.0, 0.55, 12.0),
		"seed": 0x0CEA4D17,
	})
	d.features.append({
		"type": "ocean_ramp",
		"pos": Vector3(c.x + 6.0, SEA_Y + 0.83, c.z),
		"length": 4.8,
		"drop": 3.4,
		"width": 2.6,
		"seed": 0x0CEA4D18,
	})
	d.lights.append({
		"pos": Vector3(c.x, SEA_Y + 3.85, c.z),
		"energy": 1.5,
		"range": 11.0,
		"color": 1,
		"flicker": false,
	})
	# 入口房间的陈设。cell 中心与平台中心对齐；三个道具分散在三个角。
	for pd in [
		{"id": "l7_bookcase", "cell": Vector2i(3, 5), "yaw": 4},
		{"id": "l7_table", "cell": Vector2i(5, 5), "yaw": 0},
		{"id": "l7_chair", "cell": Vector2i(3, 3), "yaw": 8},
	]:
		var p: Dictionary = pd
		var pos := Grid.local_cell_center(p["cell"], {"cell": cell})
		d.props.append({
			"id": p["id"],
			"cell": p["cell"],
			"yaw": int(p["yaw"]),
			"collide": false,
			"y": SEA_Y + 0.83,
		})

# =====================================================================================
# 区域地标
# =====================================================================================

## 每 4×4 块选一个区域，区域哈希决定是否有地标、地标落在哪一块、是什么。
## 地标完全落在一块内部（留 8 m 边距），不会跨块，也不会影响接缝数据。
static func _place_landmark(d, cell: float, seed: int, cx: int, cz: int) -> void:
	var rx := Grid.floor_div(cx, REGION)
	var rz := Grid.floor_div(cz, REGION)
	if rx == 0 and rz == 0:
		return
	var h := Grid.hash_u32(seed, rx, rz, SALT_LANDMARK)
	if h % 100 >= 46:
		return
	var pick_x := int((h >> 8) & 0xFF) % REGION
	var pick_z := int((h >> 16) & 0xFF) % REGION
	if cx != rx * REGION + pick_x or cz != rz * REGION + pick_z:
		return
	var size: float = d.size
	var margin := 8.0
	var lx := margin + (size - margin * 2.0) * Grid.hash01(seed, cx, cz, SALT_LANDMARK + 1)
	var lz := margin + (size - margin * 2.0) * Grid.hash01(seed, cx, cz, SALT_LANDMARK + 2)
	var gy := Out._height_bilinear(d, lx, lz)
	var yaw := Grid.hash01(seed, cx, cz, SALT_LANDMARK + 3) * TAU
	var h2 := Grid.hash_u32(seed, cx, cz, SALT_LANDMARK + 4)
	var kind := int(h2 % 5)
	# 浅水不放沉船，改成礁石，免得船体从水面穿出来。
	if gy > -2.5 and (kind == 0 or kind == 2):
		kind = 4
	match kind:
		0:
			d.features.append({
				"type": "wreck",
				"pos": Vector3(lx, gy, lz),
				"yaw": yaw,
				"seed": int(h2 & 0xFFFF),
			})
		1:
			d.features.append({
				"type": "ruin",
				"pos": Vector3(lx, gy, lz),
				"yaw": yaw,
				"seed": int(h2 & 0xFFFF),
			})
		2:
			d.features.append({
				"type": "pipes",
				"pos": Vector3(lx, gy, lz),
				"yaw": yaw,
				"seed": int(h2 & 0xFFFF),
			})
		3:
			d.features.append({
				"type": "tar_mound",
				"pos": Vector3(lx, gy, lz),
				"radius": 2.2 + 1.8 * Grid.hash01(seed, cx, cz, SALT_LANDMARK + 5),
				"seed": int(h2 & 0xFFFF),
			})
		_:
			d.features.append({
				"type": "reef",
				"pos": Vector3(lx, gy, lz),
				"radius": 2.6 + 2.2 * Grid.hash01(seed, cx, cz, SALT_LANDMARK + 6),
				"seed": int(h2 & 0xFFFF),
			})

# =====================================================================================
# 可交互物
# =====================================================================================

## 每块 3~4 件。浮件停在水面，沉件落在海床。
## 位置用整数格 + 世界哈希，确定性且不会压到入口平台中央。
static func _place_interactables(d, def: Dictionary, cell: float, seed: int,
		cx: int, cz: int) -> void:
	var count := 3 + int(Grid.hash_u32(seed, cx, cz, SALT_PROP) % 2)
	var used := {}
	if cx == 0 and cz == 0:
		# 入口平台占掉中央 5×5 格，自动道具只放外圈。
		for z in range(3, 6):
			for x in range(3, 6):
				used[Vector2i(x, z)] = true
	var kinds := ["l7_debris", "l7_buoy", "l7_cable", "l7_hatch", "l7_bones", "l7_vent"]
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
		var floating := kind == "l7_debris" or kind == "l7_buoy" or kind == "l7_cable"
		var y := SEA_Y + 0.06 if floating else gy + 0.05
		if floating and gy > SEA_Y - 0.4:
			y = gy + 0.35
		var yaw := int(hx % 16)
		var collide := kind == "l7_hatch"
		d.props.append({
			"id": kind,
			"cell": cell_pos,
			"yaw": yaw,
			"collide": collide,
			"y": y,
		})
		made += 1
	# 哈希分布极端时兜底：保证三件，位置固定但仍由块坐标决定。
	var fallback := [
		Vector2i(1, 1), Vector2i(6, 1), Vector2i(1, 6), Vector2i(6, 6), Vector2i(3, 1),
	]
	for fp in fallback:
		if made >= count:
			break
		var cp: Vector2i = fp
		if used.has(cp):
			continue
		used[cp] = true
		var c := Grid.local_cell_center(cp, {"cell": cell})
		var gy := Out._height_bilinear(d, c.x, c.z)
		d.props.append({
			"id": "l7_debris",
			"cell": cp,
			"yaw": made * 3,
			"collide": false,
			"y": SEA_Y + 0.06 if gy < SEA_Y - 0.4 else gy + 0.35,
		})
		made += 1

static func _tear_surface(_kit: String) -> String:
	return "floor"

static func warmup_ids(def: Dictionary) -> Array:
	var out: Array = []
	var loot: Dictionary = def.get("loot", {})
	var keys: Array = loot.keys()
	keys.sort()
	for k in keys:
		out.append(str(k))
	# 入口平台的三件陈设走模型库，先把 glTF 放进缓存。
	out.append("prop_shelf_metal")
	out.append("prop_table_wood")
	out.append("prop_office_chair")
	return out
