extends RefCounted
## Level 10「麦田」分块生成器。
##
## 原页依据（https://backrooms-wiki.wikidot.com/level-10，2026-10-26 抓取并通读）：
##   · 无边无际的麦田与大麦田，被树篱与灌木带切成地块；
##   · 天色永远是阴沉的铅灰，光照不随时间变化，偶有细雨与雾；
##   · 水面出现在同一个海拔以下，土略疏水，水清、可饮用、带土腥味；
##   · 零散分布小木棚、附属房，以及更大的谷仓与马厩，屋内多半空着，
##     常能找到木材与钉子；
##   · 土路有明显的两道车辙，中间夹一条草带，路上从没出现过车；
##   · 地下约一米以下全是蠕虫，挖深了会涌出来；
##   · 麦子可食用，但 M.E.G. 已停止在这一层收割。
##
## 一块 = 8 格，L10 格宽 5.2 m，所以一块 41.6 m。
## 坐标系与所有随机量来自 Grid.hash_u32 / Grid.hash01 / Grid.noise01，
## 同种子同坐标逐字节一致；高度场在共享边上代入同一组世界整数采样点，
## 两侧算出逐位相同的高度与地表类型。
##
## 空间骨架：
##   · 每条偶数块边界是一条乡间土路，相邻两块各铺半幅，接缝天然对齐；
##   · 每条奇数块边界由东/南侧那一块决定是否种树篱，只建一次，不会重叠；
##   · 块内十字田埂把耕地切成四块，农舍占其中一格；
##   · 灌溉渠沿着固定的世界坐标线（每三块一条）下切，跨块连续。

const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")
const Data := preload("res://scripts/world/chunk/chunk_data.gd")

const N := Data.TERRAIN_N

## 统一水面高度。原页写「同一个海拔以下」，这里取整层常量。
const WATER_Y := -0.55

## 土路：每 ROAD_EVERY 条块边界一条；每块只铺自己这半幅。
const ROAD_EVERY := 2
const ROAD_HALF := 3.0
const TRACK_OFF := 1.05
const TRACK_W := 0.62

## 灌溉渠：每三块一条，沿南北向，宽度与下切深度。
const CHANNEL_PERIOD_CHUNKS := 3
const CHANNEL_HALF := 1.15
const CHANNEL_DEPTH := 1.05

## 耕地退让与田埂缝隙。退让要大于路面半宽，保证作物不压到车辙上。
const CROP_MARGIN := 3.4
const PLOT_GAP := 1.0

## 水塘：按 96 米世界网格各掷一次，半径 8~17 米。原页写水面在同一个
## 海拔以下，且周围是裸露的泥土与草；独立小塘比一整片湖更贴近描述。
const POND_CELL := 96.0
const POND_CHANCE := 55

## 农舍分布：2×2 块一个区域，每个区域最多一处。
const FARM_REGION := 2
const FARM_CHANCE := 45

const SALT_H1 := 0x4C1F2A07
const SALT_POND := 0x2D8E4C61
const SALT_CROP := 0x6A1B3F87
const SALT_ROAD := 0x3F7C2A19
const SALT_HEDGE := 0x58D02E93
const SALT_FARM := 0x1B6A9C45
const SALT_PROP := 0x7A2F4E63
const SALT_LOOT := 0x5C3B8D21

static func build(def: Dictionary, seed: int, cx: int, cz: int) -> Data:
	var cell := Grid.cell_size(def)
	_reset_caches()
	_prepare_lattice(seed, cell, cx, cz)
	_prepare_pond(seed, cell, cx, cz)
	var d = Data.new(cx, cz, seed, cell, float(def.get("wall_h", 2.4)))
	d.outdoor_kit = "field"
	d.water_on = true
	d.water_y = WATER_Y
	_open_everything(d, seed, cx, cz)

	var farm := _farmstead(d, seed, cx, cz)
	var plots := _crop_plots(d, seed, cx, cz, farm)
	_ground(d, seed, cx, cz, plots, farm)
	_roads(d, cx, cz)
	_hedges(d, seed, cx, cz)
	_crops(d, seed, cx, cz, plots)
	_props(d, seed, cx, cz, plots, farm)
	_scatter(d, def, seed, cx, cz)
	return d

static func warmup_ids(_def: Dictionary) -> Array:
	# 只用到模型库已有的木箱；进场时预热一次，避免首个农舍掉帧。
	return ["prop_crate_wood"]

## 数据层保持全开放。真正的阻挡来自建筑、树篱与固定件碰撞。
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

static func _world_x(cx: int, i: int, cell: float) -> float:
	return float(cx * Grid.CHUNK_CELLS * Data.TERRAIN_SUB + (i - 1)) * (cell / float(Data.TERRAIN_SUB))

static func _world_z(cz: int, j: int, cell: float) -> float:
	return float(cz * Grid.CHUNK_CELLS * Data.TERRAIN_SUB + (j - 1)) * (cell / float(Data.TERRAIN_SUB))

# =====================================================================================
# 高度场：缓坡 + 低洼水塘 + 灌溉渠 + 出生点土丘
# =====================================================================================

## 二维值噪声。格点哈希全部走 Grid.noise01，纯整数、跨平台一致。
##
## 一块 41.6 m 只跨 1~2 个 76 m 噪声格，19×19 个采样点反复查同一批角点。
## 每个 build() 开头把 3×3 个角点算进一个 PackedFloat32Array，
## 采样时直接下标取值：361 个点从 1444 次哈希降到 9 次。
static var _lat := PackedFloat32Array()
static var _lat_x0 := 0
static var _lat_z0 := 0
static var _lat_on := false

static func _reset_caches() -> void:
	_lat_on = false
	_pond_on = false

static func _prepare_lattice(seed: int, cell: float, cx: int, cz: int) -> void:
	# 采样点覆盖 [-1, 17] 个细分段；噪声格取这些点的最小整数格。
	_lat_x0 = floori(_world_x(cx, 0, cell) / 76.0)
	_lat_z0 = floori(_world_z(cz, 0, cell) / 76.0)
	_lat.resize(9)
	for j in range(3):
		for i in range(3):
			_lat[j * 3 + i] = Grid.noise01(seed, _lat_x0 + i, _lat_z0 + j, SALT_H1)
	_lat_on = true

static func _vnoise(seed: int, x: float, z: float, scale: float, salt: int) -> float:
	var fx := x / scale
	var fz := z / scale
	var ix := floori(fx)
	var iz := floori(fz)
	var tx := fx - float(ix)
	var tz := fz - float(iz)
	tx = tx * tx * (3.0 - 2.0 * tx)
	tz = tz * tz * (3.0 - 2.0 * tz)
	var a: float
	var b: float
	var c: float
	var e: float
	var bx := ix - _lat_x0
	var bz := iz - _lat_z0
	if _lat_on and salt == SALT_H1 and scale == 76.0 \
			and bx >= 0 and bx <= 1 and bz >= 0 and bz <= 1:
		a = _lat[bz * 3 + bx]
		b = _lat[bz * 3 + bx + 1]
		c = _lat[(bz + 1) * 3 + bx]
		e = _lat[(bz + 1) * 3 + bx + 1]
	else:
		a = Grid.noise01(seed, ix, iz, salt)
		b = Grid.noise01(seed, ix + 1, iz, salt)
		c = Grid.noise01(seed, ix, iz + 1, salt)
		e = Grid.noise01(seed, ix + 1, iz + 1, salt)
	return lerpf(lerpf(a, b, tx), lerpf(c, e, tx), tz)

## 最近的灌溉渠中心线（世界 x）。周期 = 三块宽，相位落在块中心附近。
static func _channel_line(wx: float, cell: float) -> float:
	var chunk := float(Grid.CHUNK_CELLS) * cell
	var base := 1.5 * chunk
	var period := float(CHANNEL_PERIOD_CHUNKS) * chunk
	var k := floorf((wx - base) / period + 0.5)
	return base + k * period

## 独立水塘的下切量。按世界网格找最近的九个塘，取最深的一个。
## 每个塘的半径、深度、中心都从同一个 hash 的位段里取，不再额外哈希。
## 一块 41.6 m 只碰 2×2 个 96 m 格，向外各扩一格就是 4×4；
## 每块先把真正压到这块的塘筛成一张短表（通常 0~2 个），
## 361 个采样点只遍历这张表，不再逐格判存在。
static var _pond_n := 0
static var _pond_cx := PackedFloat32Array()
static var _pond_cz := PackedFloat32Array()
static var _pond_rad := PackedFloat32Array()
static var _pond_dep := PackedFloat32Array()
static var _pond_on := false

static func _prepare_pond(seed: int, cell: float, cx: int, cz: int) -> void:
	var wx0 := _world_x(cx, 0, cell)
	var wx1 := _world_x(cx, N - 1, cell)
	var wz0 := _world_z(cz, 0, cell)
	var wz1 := _world_z(cz, N - 1, cell)
	var gx0 := floori(wx0 / POND_CELL) - 1
	var gz0 := floori(wz0 / POND_CELL) - 1
	_pond_n = 0
	_pond_cx.resize(16)
	_pond_cz.resize(16)
	_pond_rad.resize(16)
	_pond_dep.resize(16)
	for j in range(4):
		for i in range(4):
			var h := Grid.noise_u32(seed, gx0 + i, gz0 + j, SALT_POND)
			if int(h % 100) >= POND_CHANCE:
				continue
			var px := (float(gx0 + i) + 0.16 + float((h >> 8) & 0xFF) / 255.0 * 0.68) * POND_CELL
			var pz := (float(gz0 + j) + 0.16 + float((h >> 16) & 0xFF) / 255.0 * 0.68) * POND_CELL
			var r := 8.0 + float((h >> 4) & 0x0F) * 0.60
			if px + r < wx0 or px - r > wx1 or pz + r < wz0 or pz - r > wz1:
				continue
			_pond_cx[_pond_n] = px
			_pond_cz[_pond_n] = pz
			_pond_rad[_pond_n] = r
			_pond_dep[_pond_n] = 0.95 + float((h >> 20) & 0x0F) * 0.045
			_pond_n += 1
	_pond_on = true

static func _pond_carve(seed: int, wx: float, wz: float) -> float:
	if not _pond_on:
		return _pond_carve_scan(seed, wx, wz)
	var best := 0.0
	for k in range(_pond_n):
		var r := _pond_rad[k]
		var dx := wx - _pond_cx[k]
		if dx >= r or dx <= -r:
			continue
		var dz := wz - _pond_cz[k]
		if dz >= r or dz <= -r:
			continue
		var d2 := dx * dx + dz * dz
		if d2 >= r * r:
			continue
		var t := 1.0 - sqrt(d2) / r
		best = maxf(best, _pond_dep[k] * t * t)
	return best

## 没有预计算表时的直算路径（探针直接调 _height 时用）。
static func _pond_carve_scan(seed: int, wx: float, wz: float) -> float:
	var gx := floori(wx / POND_CELL)
	var gz := floori(wz / POND_CELL)
	# 塘半径最大 17 米，只有离格边 17 米以内的方向才需要查邻格。
	# 平均每点只查 1.4 个格，而不是固定 9 个。
	var fx := wx - float(gx) * POND_CELL
	var fz := wz - float(gz) * POND_CELL
	var ox0 := 0
	var ox1 := 0
	var oz0 := 0
	var oz1 := 0
	if fx < 17.0:
		ox0 = -1
	elif fx > POND_CELL - 17.0:
		ox1 = 1
	if fz < 17.0:
		oz0 = -1
	elif fz > POND_CELL - 17.0:
		oz1 = 1
	var best := 0.0
	for oz in range(oz0, oz1 + 1):
		for ox in range(ox0, ox1 + 1):
			var ix := gx + ox
			var iz := gz + oz
			var h := Grid.noise_u32(seed, ix, iz, SALT_POND)
			if int(h % 100) >= POND_CHANCE:
				continue
			var px := (float(ix) + 0.16 + float((h >> 8) & 0xFF) / 255.0 * 0.68) * POND_CELL
			var pz := (float(iz) + 0.16 + float((h >> 16) & 0xFF) / 255.0 * 0.68) * POND_CELL
			var r := 8.0 + float((h >> 4) & 0x0F) * 0.60
			var dx := wx - px
			var dz := wz - pz
			var d2 := dx * dx + dz * dz
			if d2 >= r * r:
				continue
			var t := 1.0 - sqrt(d2) / r
			var depth := 0.95 + float((h >> 20) & 0x0F) * 0.045
			best = maxf(best, depth * t * t)
	return best

## 世界坐标处的绝对高度（米）。两侧块在共享采样点上传入同一个 wx/wz，
## 因此结果逐位一致。
static func _height(seed: int, cell: float, wx: float, wz: float) -> float:
	# 一层 76 米波长的缓坡就够：麦子会盖住大部分地面，第二层高频噪声
	# 只会把每块的数据阶段拖慢约 0.3 ms。
	var n := _vnoise(seed, wx, wz, 76.0, SALT_H1)
	var h := 0.52 + (n - 0.5) * 0.92
	h -= _pond_carve(seed, wx, wz)

	# 灌溉渠：固定世界线，跨块连续。
	var dist := absf(wx - _channel_line(wx, cell))
	if dist < CHANNEL_HALF:
		var t2 := 1.0 - dist / CHANNEL_HALF
		h -= CHANNEL_DEPTH * t2 * t2

	# 出生点土丘。出生格中心在 (4.5*cell, 4.5*cell)，只抬这一小片，
	# 保证玩家不会落在水塘或渠底。
	var sx := 4.5 * cell
	var dx := wx - sx
	var dz := wz - sx
	var dd := sqrt(dx * dx + dz * dz)
	if dd < 16.0:
		var t3 := 1.0 - dd / 16.0
		h += 1.05 * t3 * t3
	return h

# =====================================================================================
# 地表类型
# =====================================================================================

static func _surface_at(h: float, lx: float, lz: float, plots: Array, farm: Rect2) -> int:
	if h < WATER_Y - 0.04:
		return Data.SURF_FIELD_WATERBED
	if h < WATER_Y + 0.50:
		return Data.SURF_FIELD_DIRT
	# 直接比较坐标：Rect2.has_point 每次都要先造一个 Vector2，
	# 一块 361 个点 × 4 块地，光临时对象就一千多个。
	for r in plots:
		var rr: Rect2 = r
		if lx >= rr.position.x and lx < rr.position.x + rr.size.x \
				and lz >= rr.position.y and lz < rr.position.y + rr.size.y:
			return Data.SURF_FIELD_SOIL
	if farm.size.x > 0.0 and lx >= farm.position.x and lx < farm.position.x + farm.size.x \
			and lz >= farm.position.y and lz < farm.position.y + farm.size.y:
		return Data.SURF_FIELD_YARD
	return Data.SURF_FIELD_GRASS

## 高度场写 19×19；地表类型按世界坐标分类，接缝两侧对同一采样点
## 得出同一个答案。
static func _ground(d, seed: int, cx: int, cz: int, plots: Array, farm: Dictionary) -> void:
	var cell: float = d.cell
	var S := float(d.size)
	var ox := float(cx) * S
	var oz := float(cz) * S
	var yard: Rect2 = farm.get("yard", Rect2())
	d.terrain.resize(N * N)
	d.surface.resize(N * N)
	for j in range(N):
		var wz := _world_z(cz, j, cell)
		for i in range(N):
			var wx := _world_x(cx, i, cell)
			var h := _height(seed, cell, wx, wz)
			d.terrain[j * N + i] = h
			d.surface[j * N + i] = _surface_at(h, wx - ox, wz - oz, plots, yard)

# =====================================================================================
# 土路：只铺自己这半幅的一条车辙，相邻块拼成两道车辙
# =====================================================================================

static func _roads(d, cx: int, cz: int) -> void:
	var S := float(d.size)
	# 每条边界只由两侧各自铺自己的一半，路心落在边界上。
	if cx % ROAD_EVERY == 0:
		d.features.append({"type": "road", "axis": 0, "edge": 0.0, "half": ROAD_HALF})
	if (cx + 1) % ROAD_EVERY == 0:
		d.features.append({"type": "road", "axis": 0, "edge": S, "half": ROAD_HALF})
	if cz % ROAD_EVERY == 0:
		d.features.append({"type": "road", "axis": 1, "edge": 0.0, "half": ROAD_HALF})
	if (cz + 1) % ROAD_EVERY == 0:
		d.features.append({"type": "road", "axis": 1, "edge": S, "half": ROAD_HALF})

	# 灌溉渠只沿南北向，每隔三块一条；只记录穿过本块的那一条。
	var origin := float(cx) * S
	var line := _channel_line(origin + S * 0.5, d.cell)
	var lx := line - origin
	if lx > -CHANNEL_HALF - 1.0 and lx < S + CHANNEL_HALF + 1.0:
		d.features.append({
			"type": "channel", "axis": 0, "x": lx,
			"w": CHANNEL_HALF * 2.0, "z0": 0.0, "z1": S,
		})

# =====================================================================================
# 树篱：只在奇数边界（无路）出现，由东/南侧那一块单独建
# =====================================================================================

static func _hedge_ok(seed: int, a: int, b: int) -> bool:
	return (Grid.hash_u32(seed, a, b, SALT_HEDGE) % 100) < 55

static func _hedges(d, seed: int, cx: int, cz: int) -> void:
	var S := float(d.size)
	# 东西向边界：本块的西边界由本块建（东侧归属）。
	if cx % 2 == 1 and _hedge_ok(seed, cx, 0):
		var h := Grid.hash_u32(seed, cx, 0, SALT_HEDGE + 1)
		var g0 := 7.0 + Grid.hash01(seed, cx, 1, SALT_HEDGE + 2) * (S - 18.0)
		d.features.append({
			"type": "hedge", "axis": 0, "x": 0.0,
			"gap0": g0, "gap1": g0 + 2.8,
			"seed": h & 0xFFFF,
		})
	# 南北向边界：本块的北边界由本块建（南侧归属）。
	if cz % 2 == 1 and _hedge_ok(seed, 0, cz):
		var h2 := Grid.hash_u32(seed, 0, cz, SALT_HEDGE + 3)
		var g1 := 7.0 + Grid.hash01(seed, cz, 2, SALT_HEDGE + 4) * (S - 18.0)
		d.features.append({
			"type": "hedge", "axis": 1, "z": 0.0,
			"gap0": g1, "gap1": g1 + 2.8,
			"seed": h2 & 0xFFFF,
		})

# =====================================================================================
# 农舍：2×2 块区域里最多一处，四种类型
# =====================================================================================

static func _farmstead(d, seed: int, cx: int, cz: int) -> Dictionary:
	# 出生块留空，保证玩家落在开阔的麦田里。
	if cx == 0 and cz == 0:
		return {}
	var rx := Grid.floor_div(cx, FARM_REGION)
	var rz := Grid.floor_div(cz, FARM_REGION)
	var h := Grid.hash_u32(seed, rx, rz, SALT_FARM)
	if int(h % 100) >= FARM_CHANCE:
		return {}
	if cx - rx * FARM_REGION != int((h >> 8) % FARM_REGION):
		return {}
	if cz - rz * FARM_REGION != int((h >> 10) % FARM_REGION):
		return {}

	var S := float(d.size)
	var quad := int((h >> 12) & 3)
	var yard_w := 16.0
	var yard_d := 13.0
	var margin := 4.5
	var x0 := margin if (quad & 1) == 0 else S - margin - yard_w
	var z0 := margin if (quad >> 1) == 0 else S - margin - yard_d
	var yard := Rect2(x0, z0, yard_w, yard_d)

	var kind := "barn"
	var roll := int((h >> 16) % 100)
	if roll < 45:
		kind = "barn"
	elif roll < 70:
		kind = "shed"
	elif roll < 90:
		kind = "stable"
	else:
		kind = "farmhouse"

	var bw := 9.0
	var bd := 6.2
	var bh := 3.5
	if kind == "shed":
		bw = 4.8
		bd = 3.8
		bh = 2.5
	elif kind == "stable":
		bw = 9.6
		bd = 5.0
		bh = 2.9
	elif kind == "farmhouse":
		bw = 7.4
		bd = 6.0
		bh = 2.9
	var bx := x0 + (yard_w - bw) * 0.5
	var bz := z0 + (yard_d - bd) * 0.5

	# 建筑基准高度取四角最低点：墙体向下多伸 0.6 m 做基础，
	# 地面就是谷仓的地面，不额外铺地板，也就没有门槛台阶。
	var base := 1.0e9
	for corner in [Vector2(bx, bz), Vector2(bx + bw, bz),
			Vector2(bx, bz + bd), Vector2(bx + bw, bz + bd)]:
		var c: Vector2 = corner
		var wx := float(cx) * S + c.x
		var wz := float(cz) * S + c.y
		base = minf(base, _height(seed, d.cell, wx, wz))
	var door := "south" if (quad >> 1) == 0 else "north"
	var lit := kind == "barn" and ((h >> 20) % 100) < 45

	d.features.append({
		"type": "building", "kind": kind,
		"x0": bx, "z0": bz, "x1": bx + bw, "z1": bz + bd,
		"h": bh, "y": base - 0.02, "door": door,
		"lit": 1 if lit else 0,
		"seed": h & 0xFFFF,
	})

	# 院子正面一道木栅栏，中间留门。门朝哪边，栅栏就落在那一边。
	var gate_x := yard.get_center().x
	var fence_z := z0 + yard_d if door == "south" else z0
	d.features.append({
		"type": "fence", "axis": 0, "line": fence_z,
		"a": x0 + 0.5, "b": x0 + yard_w - 0.5,
		"gap0": gate_x - 1.1, "gap1": gate_x + 1.1,
		"seed": (h >> 4) & 0xFFFF,
	})

	# 谷仓里挂一盏马灯。阴天里谷仓内部很暗，光池落在泥地上。
	if lit:
		d.lights.append({
			"pos": Vector3(bx + bw * 0.5, base + 2.75, bz + bd * 0.5),
			"energy": 1.25, "range": 6.0, "color": 0, "flicker": false,
			# 马灯的衰减比街灯陡，光池只落在谷仓的泥地上。
			"att": 1.15,
		})

	return {
		"yard": yard, "kind": kind,
		"building": Rect2(bx, bz, bw, bd),
		"rect": Rect2(bx, bz, bw, bd),
		"base": base, "door": door,
		"gate_x": gate_x, "fence_z": fence_z,
		"seed": h & 0xFFFF,
	}

# =====================================================================================
# 耕地：块内四格，农舍占掉的那格跳过
# =====================================================================================

static func _crop_plots(d, seed: int, cx: int, cz: int, farm: Dictionary) -> Array:
	var S := float(d.size)
	var ins := CROP_MARGIN
	var mid := S * 0.5
	var half := mid - ins - PLOT_GAP * 0.5
	var rects: Array = [
		Rect2(ins, ins, half, half),
		Rect2(mid + PLOT_GAP * 0.5, ins, half, half),
		Rect2(ins, mid + PLOT_GAP * 0.5, half, half),
		Rect2(mid + PLOT_GAP * 0.5, mid + PLOT_GAP * 0.5, half, half),
	]
	var yard: Rect2 = farm.get("yard", Rect2())
	var out: Array = []
	for r in rects:
		var rect: Rect2 = r
		if rect.size.x < 4.0 or rect.size.y < 4.0:
			continue
		if yard.size.x > 0.0 and rect.grow(2.0).intersects(yard):
			continue
		out.append(rect)
	if out.is_empty():
		out.append(rects[0])
	return out

static func _crops(d, seed: int, cx: int, cz: int, plots: Array) -> void:
	var h := Grid.hash_u32(seed, cx, cz, SALT_CROP)
	var kind := "wheat" if int(h % 100) < 68 else "barley"
	var row := int((h >> 8) & 1)
	for k in range(plots.size()):
		var r: Rect2 = plots[k]
		d.features.append({
			"type": "crop_plot",
			"x0": r.position.x, "z0": r.position.y,
			"x1": r.position.x + r.size.x, "z1": r.position.y + r.size.y,
			"kind": kind, "row": row, "seed": (h >> (10 + k * 3)) & 0xFFFF,
		})
	# 十字田埂。耕地四格之间的缝就是它。
	var S := float(d.size)
	d.features.append({"type": "bund", "axis": 0, "line": S * 0.5})
	d.features.append({"type": "bund", "axis": 1, "line": S * 0.5})

# =====================================================================================
# 可交互物：每块至少四件（麦捆 / 土堆 / 草垛 / 稻草人），农舍再加四件
# =====================================================================================

static func _cell_at(p: Vector3, cell: float) -> Vector2i:
	return Vector2i(clampi(int(p.x / cell), 0, Grid.CHUNK_CELLS - 1),
		clampi(int(p.z / cell), 0, Grid.CHUNK_CELLS - 1))

static func _prop(d, id: String, p: Vector3, yaw: float, collide := false) -> void:
	var steps := int(round(yaw / (TAU / 16.0))) & 15
	d.props.append({
		"id": id, "cell": _cell_at(p, d.cell), "pos": p,
		"yaw": steps, "collide": collide,
	})

static func _local_h(d, seed: int, cx: int, cz: int, lx: float, lz: float) -> float:
	var wx := float(cx) * float(d.size) + lx
	var wz := float(cz) * float(d.size) + lz
	return _height(seed, d.cell, wx, wz)

static func _props(d, seed: int, cx: int, cz: int, plots: Array, farm: Dictionary) -> void:
	var S := float(d.size)
	# --- 基础四件 ---
	# 麦捆：第一块地的田角。
	var p0: Rect2 = plots[0]
	var sx := p0.position.x + 1.1
	var sz := p0.position.y + 1.1
	_prop(d, "l10_sheaf", Vector3(sx, _local_h(d, seed, cx, cz, sx, sz), sz), 0.0)

	# 土堆：第二块地中央偏一点。原页的蠕虫就在这一米以下。
	var p1: Rect2 = plots[mini(1, plots.size() - 1)]
	var cx1 := p1.get_center().x + (Grid.hash01(seed, cx, cz * 3 + 1, SALT_PROP) - 0.5) * 3.0
	var cz1 := p1.get_center().y + (Grid.hash01(seed, cx * 3 + 1, cz, SALT_PROP + 1) - 0.5) * 3.0
	_prop(d, "l10_soil", Vector3(cx1, _local_h(d, seed, cx, cz, cx1, cz1), cz1), 0.0)

	# 草垛：第三块地田角。
	var p2: Rect2 = plots[mini(2, plots.size() - 1)]
	var hx := p2.position.x + p2.size.x - 1.3
	var hz := p2.position.y + 1.3
	_prop(d, "l10_hay", Vector3(hx, _local_h(d, seed, cx, cz, hx, hz), hz), 0.0)

	# 稻草人：最后一块地中心。四个都缺时至少还有它。
	var p3: Rect2 = plots[plots.size() - 1]
	var wx3 := p3.get_center().x
	var wz3 := p3.get_center().y
	_prop(d, "l10_scarecrow", Vector3(wx3, _local_h(d, seed, cx, cz, wx3, wz3), wz3), 0.0)

	if farm.is_empty():
		return

	# --- 农舍附加：木堆 / 钉箱 / 水泵 / 水槽 / 院门 / 草垛 ---
	var br: Rect2 = farm.get("rect", Rect2())
	var kind := str(farm.get("kind", "barn"))
	var inside := kind == "barn" or kind == "shed" or kind == "stable"
	var x0 := br.position.x
	var z0 := br.position.y
	var x1 := x0 + br.size.x
	var z1 := z0 + br.size.y
	if inside:
		var wy := _local_h(d, seed, cx, cz, x0 + 1.25, z1 - 1.25)
		var ny := _local_h(d, seed, cx, cz, x1 - 1.25, z0 + 1.25)
		_prop(d, "l10_woodpile", Vector3(x0 + 1.25, wy, z1 - 1.25), 0.0)
		_prop(d, "l10_nailcrate", Vector3(x1 - 1.25, ny, z0 + 1.25), 0.0, false)
	else:
		_prop(d, "l10_woodpile", Vector3(x0 + 0.95, _local_h(d, seed, cx, cz, x0 + 0.95, z1 + 0.85), z1 + 0.85), 0.0)
		_prop(d, "l10_nailcrate", Vector3(x1 - 0.95, _local_h(d, seed, cx, cz, x1 - 0.95, z1 + 0.85), z1 + 0.85), 0.0, false)

	var yard: Rect2 = farm.get("yard")
	var px := yard.position.x + 1.6
	var pz := yard.position.y + 1.6
	_prop(d, "l10_pump", Vector3(px, _local_h(d, seed, cx, cz, px, pz), pz), 0.0)
	_prop(d, "l10_trough", Vector3(px + 1.7, _local_h(d, seed, cx, cz, px + 1.7, pz), pz), 0.0)

	var gx := float(farm.get("gate_x", yard.get_center().x))
	var gz := float(farm.get("fence_z", yard.position.y))
	_prop(d, "l10_gate", Vector3(gx, _local_h(d, seed, cx, cz, gx, gz), gz), 0.0)

	var hx2 := yard.position.x + yard.size.x - 1.6
	var hz2 := yard.position.y + yard.size.y - 1.6
	_prop(d, "l10_hay", Vector3(hx2, _local_h(d, seed, cx, cz, hx2, hz2), hz2), 0.0)

# =====================================================================================
# 补给
# =====================================================================================

static func _scatter(d, def: Dictionary, seed: int, cx: int, cz: int) -> void:
	var h := Grid.hash_u32(seed, cx * 41 + 3, cz * 43 + 7, SALT_LOOT)
	if int(h % 100) >= 32:
		return
	var loot: Dictionary = def.get("loot", {})
	var keys: Array = loot.keys()
	if keys.is_empty():
		return
	keys.sort()
	var total := 0.0
	for k in keys:
		total += maxf(0.0, float(loot[k]))
	if total <= 0.0:
		return
	var roll := Grid.hash01(seed, cx, cz, SALT_LOOT + 1) * total
	var id := str(keys[keys.size() - 1])
	for k in keys:
		roll -= maxf(0.0, float(loot[k]))
		if roll <= 0.0:
			id = str(k)
			break
	var S := float(d.size)
	var lx := 2.5 + Grid.hash01(seed, cx * 17, cz * 19, SALT_LOOT + 2) * (S - 5.0)
	var lz := 2.5 + Grid.hash01(seed, cx * 23, cz * 29, SALT_LOOT + 3) * (S - 5.0)
	var y := _local_h(d, seed, cx, cz, lx, lz)
	var cell: float = d.cell
	var cc := Vector2i(clampi(int(lx / cell), 0, Grid.CHUNK_CELLS - 1),
		clampi(int(lz / cell), 0, Grid.CHUNK_CELLS - 1))
	var center := Vector3((float(cc.x) + 0.5) * cell, 0.0, (float(cc.y) + 0.5) * cell)
	d.loot.append({
		"id": id, "cell": cc, "count": 1,
		"ox": int((lx - center.x) * 1000.0),
		"oz": int((lz - center.z) * 1000.0),
		"y": y + 0.12,
	})
