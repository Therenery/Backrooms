extends RefCounted
## Level 11「不夜城」分块生成器。
##
## 原页（https://backrooms-wiki.wikidot.com/level-11，2026-10-26 抓取）：
## 道路按街区排列，靠次级道路、巷道、广场与停车场互相连接；建筑密度按区域
## 从摩天楼过渡到三层以下；同一街区里三成建筑不可进入，窗户是暗色镜面；
## 可进入建筑只有稀疏陈设，但照明、暖气与水龙头可用；街上会出现施工围挡、
## 广告柱、车辆和垃圾桶；路灯/建筑用现代卤素灯泡。正文没有写天空、太阳、
## 昼夜与音景，只在一张图片说明里出现「blue sky streaked with thin clouds」。
##
## 空间骨架：一块 = 8 格 × 5.5 m = 44 m。四条块边界都是半幅车行道，
## 邻块在边界拼上另一半，路网因此永远连续。块内是四个象限地块，中央
## 8×8 m 广场；象限里放楼宇或停车场，楼体严格缩在块内，接缝处不会错位。
##
## 所有随机量来自 Grid.hash_u32 / Grid.hash01。生成器不建节点、不用引擎 RNG。

const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")
const Data := preload("res://scripts/world/chunk/chunk_data.gd")

const N := Data.TERRAIN_N

## 街道断面。半幅车行道 4 m，相邻块拼成 8 m 宽双向路。
const ROAD_HALF := 4.0
const WALK_W := 2.4
const BUILD_PAD := 0.55

## 中央广场半宽。块中心 (22, 22) 必须是空地，分块流式器把玩家放在那里。
const PLAZA_HALF := 4.0
const PLAZA_C := 22.0

## 层高。底商 3.0 m，上层每层 3.2 m。
const GROUND_H := 3.0
const FLOOR_H := 3.2
const MAX_FLOORS := 16

## 地标区域：5×5 块（220 m 见方），每个区域最多一处。
const REGION_CHUNKS := 5

const SALT_LAMP := 0x4C17A3D1
const SALT_TREE := 0x2E91C5A7
const SALT_BUILD := 0x71B3E4C9
const SALT_PARK := 0x3A6D92F1
const SALT_DENSITY := 0x5C28E1B7
const SALT_PROP := 0x64A7C31D
const SALT_LANDMARK := 0x7F4C2A91
const SALT_LOOT := 0x6D2B79F5
const SALT_DETAIL := 0x1B7E5C43

static func build(def: Dictionary, seed: int, cx: int, cz: int) -> Data:
	var cell := Grid.cell_size(def)
	var d = Data.new(cx, cz, seed, cell, float(def.get("wall_h", 11.0)))
	d.outdoor_kit = "city"
	_open_everything(d, seed, cx, cz)
	_ground(d, seed, cx, cz)
	_blocks(d, seed, cx, cz)
	_street(d, seed, cx, cz)
	_plaza(d, seed, cx, cz)
	_landmark(d, seed, cx, cz)
	_fixtures(d, seed, cx, cz)
	_scatter(d, def, seed, cx, cz)
	return d

static func warmup_ids(def: Dictionary) -> Array:
	# 程序化几何没有模型，但补给里的手机/平板/笔记本/灭火器是 glTF。
	# 首次解析要 100~300ms，落在某次建块里会把 p99 顶穿；进场预热一遍。
	var ids: Array = []
	for k in (def.get("loot", {}) as Dictionary).keys():
		ids.append(str(k))
	return ids

## 数据层保持全开放。真正的阻挡来自楼体、车辆与固定件的碰撞。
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

## 城市地面全平。高度场写 0，流式器铺沥青/人行道/广场板；
## surface 按世界坐标分类，接缝两侧在同一采样点得到同一个值。
static func _ground(d, seed: int, cx: int, cz: int) -> void:
	d.terrain.resize(N * N)
	d.terrain.fill(0.0)
	d.surface.resize(N * N)
	var cell: float = d.cell
	var span: float = float(Grid.CHUNK_CELLS) * cell
	for j in range(N):
		var wz := _world_z(cz, j, cell)
		for i in range(N):
			var wx := _world_x(cx, i, cell)
			d.surface[j * N + i] = _surface_at(wx, wz, span)

static func _surface_at(wx: float, wz: float, span: float) -> int:
	var dx := absf(wx - roundf(wx / span) * span)
	var dz := absf(wz - roundf(wz / span) * span)
	var dist := minf(dx, dz)
	if dist < ROAD_HALF:
		return Data.SURF_ASPHALT
	if dist < ROAD_HALF + WALK_W:
		return Data.SURF_SIDEWALK
	return Data.SURF_PLAZA

# =====================================================================================
# 四个象限：楼宇 / 停车场
# =====================================================================================

## 密度用 4 块为单位的双线性值噪声，邻块之间渐变，不会在街区边界突然跳档。
static func _density(seed: int, cx: int, cz: int) -> float:
	var fx := float(cx) / 4.0
	var fz := float(cz) / 4.0
	var ix := floori(fx)
	var iz := floori(fz)
	var tx := _smooth(fx - float(ix))
	var tz := _smooth(fz - float(iz))
	var a := Grid.hash01(seed, ix, iz, SALT_DENSITY)
	var b := Grid.hash01(seed, ix + 1, iz, SALT_DENSITY)
	var c := Grid.hash01(seed, ix, iz + 1, SALT_DENSITY)
	var d := Grid.hash01(seed, ix + 1, iz + 1, SALT_DENSITY)
	var broad := lerpf(lerpf(a, b, tx), lerpf(c, d, tx), tz)
	var fine := Grid.hash01(seed, Grid.floor_div(cx, 2), Grid.floor_div(cz, 2),
		SALT_DENSITY + 1)
	return clampf(broad * 0.78 + fine * 0.22, 0.0, 1.0)

static func _smooth(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)

static func _blocks(d, seed: int, cx: int, cz: int) -> void:
	var cell: float = d.cell
	var s := float(d.size)
	var lo := ROAD_HALF + WALK_W + BUILD_PAD
	var hi := s - lo
	var mid0 := cell * 4.0 - PLAZA_HALF
	var mid1 := cell * 4.0 + PLAZA_HALF
	var lots := [
		Rect2(lo, lo, mid0 - lo, mid0 - lo),
		Rect2(mid1, lo, hi - mid1, mid0 - lo),
		Rect2(lo, mid1, mid0 - lo, hi - mid1),
		Rect2(mid1, mid1, hi - mid1, hi - mid1),
	]
	var faces := [[0, 2], [0, 3], [1, 2], [1, 3]]

	# 三成建筑不可进入：每块固定 1 栋，另按块哈希有 1/3 概率再加 1 栋。
	# 用哈希排序挑，不依赖象限顺序，密度分布才不会被固定成「西北角永远封闭」。
	var hs: Array = []
	for k in range(4):
		hs.append(Grid.hash_u32(seed, cx * 131 + k, cz * 17 + 5, SALT_BUILD))
	var order := [0, 1, 2, 3]
	order.sort_custom(func(a, b): return int(hs[a]) < int(hs[b]))
	var closed := {}
	var closed_n := 1
	if (Grid.hash_u32(seed, cx, cz, SALT_BUILD + 9) % 3) == 0:
		closed_n = 2
	if cx == 0 and cz == 0:
		closed_n = 0
	for i in range(closed_n):
		closed[int(order[i])] = true

	# 停车场：低密度区更常见。16% 的块把其中一个象限改成停车场。
	var park_i := -1
	if not (cx == 0 and cz == 0):
		var ph := Grid.hash_u32(seed, cx * 3 + 1, cz * 7 + 2, SALT_PARK)
		if (ph % 100) < 16:
			park_i = int((ph >> 8) % 4)

	var dens := _density(seed, cx, cz)
	var first_open := -1
	for k in range(4):
		var lot: Rect2 = lots[k]
		if k == park_i:
			_make_parking(d, seed, cx, cz, lot, k)
			continue
		var hv: int = int(hs[k])
		var f01 := float(hv & 0xFFFF) / 65535.0
		var floors := 3
		if dens < 0.34:
			floors = 2 + int(f01 * 3.0)
		elif dens < 0.68:
			floors = 5 + int(f01 * 5.0)
		else:
			floors = 9 + int(f01 * 8.0)
		floors = clampi(floors, 2, MAX_FLOORS)

		var w := 8.4 + Grid.hash01(seed, cx * 13 + k, cz * 29 + 7, SALT_BUILD + 2) * 1.2
		var dd := 8.4 + Grid.hash01(seed, cx * 23 + k, cz * 31 + 9, SALT_BUILD + 3) * 1.2
		w = minf(w, lot.size.x - 1.1)
		dd = minf(dd, lot.size.y - 1.1)
		var jx := (Grid.hash01(seed, cx * 37 + k, cz * 41 + 11, SALT_BUILD + 4) - 0.5)
		var jz := (Grid.hash01(seed, cx * 43 + k, cz * 47 + 13, SALT_BUILD + 5) - 0.5)
		var x0: float = lot.position.x + 0.55 + jx * maxf(0.0, lot.size.x - 1.1 - w)
		var z0: float = lot.position.y + 0.55 + jz * maxf(0.0, lot.size.y - 1.1 - dd)
		var face: int = int(faces[k][(hv >> 5) & 1])
		var span := w if face <= 1 else dd
		var door_u := 1.6 + Grid.hash01(seed, cx * 53 + k, cz * 59 + 17,
			SALT_BUILD + 6) * maxf(0.1, span - 3.2)
		var room_w := minf(span - 1.6, 6.4)
		var room_u0 := clampf(door_u - room_w * 0.5, 0.9, span - room_w - 0.9)
		var is_open := not closed.has(k)
		var style := int((hv >> 9) % 3)
		# 只有可进入的楼才点亮窗带。原页说不可进入的楼，窗户是暗色镜面。
		var lit := is_open and ((hv >> 13) % 100) < 38
		var awning := ((hv >> 19) & 1)
		d.features.append({
			"type": "building",
			"x0": x0, "z0": z0, "w": w, "d": dd,
			"h": GROUND_H + float(floors - 1) * FLOOR_H,
			"floors": floors, "face": face,
			"open": 1 if is_open else 0,
			"door_u": door_u, "room_w": room_w, "room_u0": room_u0,
			"room_d": 4.6, "style": style, "lit": 1 if lit else 0,
			"awning": awning, "seed": hv & 0xFFFF,
		})
		if is_open and first_open < 0:
			first_open = d.features.size() - 1

	# 一块一个底商灯，位置取第一栋可进入楼的内间。25 块最多 25 盏，
	# 加上每块两盏街灯，整层同时点亮的点光不超过 75 盏。
	if first_open >= 0:
		var bf: Dictionary = d.features[first_open]
		var lp := _room_center(bf)
		d.lights.append({
			"pos": Vector3(lp.x, 2.45, lp.z), "energy": 2.6, "range": 7.5,
			"color": 0, "flicker": ((int(bf["seed"]) >> 4) & 7) == 0,
			"att": 1.80,
		})

static func _make_parking(d, seed: int, cx: int, cz: int, lot: Rect2, k: int) -> void:
	var w := lot.size.x - 0.9
	var dd := lot.size.y - 0.9
	var x0 := lot.position.x + 0.45
	var z0 := lot.position.y + 0.45
	d.features.append({
		"type": "parking", "x0": x0, "z0": z0, "w": w, "d": dd,
		"slots": 4, "seed": Grid.hash_u32(seed, cx * 5 + k, cz * 3, SALT_PARK + 1) & 0xFFFF,
	})
	# 一半停车场停一辆车，另一半空着；车辆是原页点名的可互动件。
	var h := Grid.hash_u32(seed, cx * 11 + k, cz * 13 + 5, SALT_PARK + 2)
	if (h % 100) < 55:
		var car_z := z0 + dd * 0.5
		if ((h >> 8) & 1) == 1:
			car_z = z0 + dd * 0.78
		var car_x := x0 + w * 0.5
		_prop(d, "l11_car", Vector3(car_x, 0.02, car_z), 0.0, true)

## 内间中心（世界局部坐标）。生成器与流式器共用同一套 face 约定。
static func _room_center(f: Dictionary) -> Vector3:
	var x0 := float(f["x0"])
	var z0 := float(f["z0"])
	var w := float(f["w"])
	var dd := float(f["d"])
	var face := int(f["face"])
	var u0 := float(f["room_u0"])
	var rw := float(f["room_w"])
	var rd := float(f["room_d"])
	match face:
		0:
			return Vector3(x0 + u0 + rw * 0.5, 0.12, z0 + rd - 0.55)
		1:
			return Vector3(x0 + u0 + rw * 0.5, 0.12, z0 + dd - rd + 0.55)
		2:
			return Vector3(x0 + rd - 0.55, 0.12, z0 + u0 + rw * 0.5)
		_:
			return Vector3(x0 + w - rd + 0.55, 0.12, z0 + u0 + rw * 0.5)

# =====================================================================================
# 街道：路灯 / 行道树 / 井盖
# =====================================================================================

static func _street(d, seed: int, cx: int, cz: int) -> void:
	var s := float(d.size)
	var j1 := Grid.hash01(seed, cx * 7 + 1, cz * 11 + 3, SALT_LAMP)
	var j2 := Grid.hash01(seed, cx * 13 + 5, cz * 17 + 7, SALT_LAMP + 1)
	# 两盏街灯错开在东西两侧，44 m 一块，整层看是约 22 m 的灯距。
	var pa := Vector3(4.95 + j1 * 0.25, 0.0, 10.5 + j2 * 12.0)
	var pb := Vector3(s - 4.95 - j2 * 0.25, 0.0, 21.5 + j1 * 12.0)
	for i in range(2):
		var p := pa if i == 0 else pb
		var dir := Vector2(-1.0, 0.0) if i == 0 else Vector2(1.0, 0.0)
		d.features.append({
			"type": "streetlamp", "pos": p, "dir": dir, "lit": 1,
			"seed": Grid.hash_u32(seed, cx * 17 + i, cz * 19, SALT_LAMP + 2) & 0xFFFF,
		})
		# 灯头在 6.15 m；能量 12、范围 14、衰减 1.7。
		# 5 米以外仍有 1/3 左右照度，人行道上能看到暖色光池；
		# 灯与灯之间回到环境光，不会整条街摊平。
		d.lights.append({
			"pos": p + Vector3(dir.x * 1.15, 6.15, dir.y * 1.15),
			"energy": 12.0, "range": 14.0, "color": 0, "flicker": false,
			"att": 1.70,
		})

	# 行道树：原页图片说明写「trees skirting both sides of the road」。
	var spots := [
		Vector3(5.15, 0.0, 37.0),
		Vector3(s - 5.15, 0.0, 7.0),
		Vector3(7.0, 0.0, 5.15),
		Vector3(s - 7.0, 0.0, s - 5.15),
	]
	for i in range(4):
		var p: Vector3 = spots[i]
		var jx := (Grid.hash01(seed, cx * 23 + i, cz * 29, SALT_TREE) - 0.5) * 0.8
		var jz := (Grid.hash01(seed, cx * 31 + i, cz * 37, SALT_TREE + 1) - 0.5) * 0.8
		d.features.append({
			"type": "tree", "pos": p + Vector3(jx, 0.10, jz),
			"h": 3.1 + Grid.hash01(seed, cx * 41 + i, cz * 43, SALT_TREE + 2) * 1.3,
			"seed": Grid.hash_u32(seed, cx + i, cz * 3, SALT_TREE + 3) & 0xFFFF,
		})

	# 井盖：城市维护的固定痕迹，不参与碰撞。
	for i in range(2):
		var h := Grid.hash_u32(seed, cx * 47 + i, cz * 53, SALT_DETAIL)
		var p := Vector3(1.4 + float(h % 100) / 100.0 * 2.2, 0.035,
			8.0 + float((h >> 8) % 100) / 100.0 * 28.0)
		d.features.append({"type": "manhole", "pos": p, "r": 0.46})

# =====================================================================================
# 广场：花池 / 长椅
# =====================================================================================

static func _plaza(d, seed: int, cx: int, cz: int) -> void:
	var h := Grid.hash_u32(seed, cx * 61 + 1, cz * 67 + 3, SALT_PROP)
	var px := PLAZA_C - PLAZA_HALF + 1.35
	var pz := PLAZA_C - PLAZA_HALF + 1.35
	d.features.append({
		"type": "planter", "pos": Vector3(px, 0.0, pz),
		"w": 2.2, "d": 2.2, "h": 0.55, "seed": h & 0xFFFF,
	})
	d.features.append({
		"type": "tree", "pos": Vector3(px, 0.55, pz),
		"h": 3.4 + Grid.hash01(seed, cx, cz, SALT_PROP + 1) * 0.8,
		"seed": (h >> 8) & 0xFFFF,
	})
	# 长椅贴着广场北沿，面向中心；不挡出生点（24.75, 24.75）。
	d.features.append({
		"type": "bench", "pos": Vector3(PLAZA_C + 1.6, 0.0, PLAZA_C - PLAZA_HALF + 1.0),
		"yaw": PI,
	})

# =====================================================================================
# 地标：路障 / 纪念墙
# =====================================================================================

static func _landmark(d, seed: int, cx: int, cz: int) -> void:
	if cx == 0 and cz == 0:
		return
	var rx := Grid.floor_div(cx, REGION_CHUNKS)
	var rz := Grid.floor_div(cz, REGION_CHUNKS)
	var h := Grid.hash_u32(seed, rx, rz, SALT_LANDMARK)
	if (h % 100) >= 38:
		return
	if cx - rx * REGION_CHUNKS != int((h >> 8) % REGION_CHUNKS):
		return
	if cz - rz * REGION_CHUNKS != int((h >> 12) % REGION_CHUNKS):
		return
	var kind := "barricade" if ((h >> 17) & 1) == 0 else "memorial"
	if kind == "barricade":
		d.features.append({
			"type": "barricade", "pos": Vector3(18.2, 0.0, 28.2), "yaw": 0.0,
			"w": 4.6, "seed": h & 0xFFFF,
		})
	else:
		d.features.append({
			"type": "memorial", "pos": Vector3(28.4, 0.0, 18.2), "yaw": PI * 0.5,
			"seed": h & 0xFFFF,
		})
		_prop(d, "l11_memorial", Vector3(28.4, 0.10, 18.2), PI * 0.5, false)

# =====================================================================================
# 互动件：街面四件保底 + 每间可进入底商一件
# =====================================================================================

static func _fixtures(d, seed: int, cx: int, cz: int) -> void:
	var s := float(d.size)
	var j := Grid.hash01(seed, cx * 71 + 1, cz * 73 + 5, SALT_PROP)
	# 垃圾桶：西侧人行道，避开街灯与树。
	_prop(d, "l11_bin", Vector3(5.25, 0.10, 24.0 + j * 2.0), 0.0, false)
	# 广告柱：广场西北角，原页的 advertising pillars。
	_prop(d, "l11_pillar", Vector3(PLAZA_C - PLAZA_HALF + 1.6, 0.10,
		PLAZA_C - PLAZA_HALF + 3.9), 0.0, false)
	# 广告牌：东侧人行道，面朝西；原页的 billboards。
	# 广告牌与施工围挡按块稀疏出现，避免每 44 m 都是同一组街具。
	if (Grid.hash_u32(seed, cx * 89 + 3, cz * 97 + 7, SALT_PROP + 3) % 100) < 74:
		_prop(d, "l11_billboard", Vector3(s - 5.3, 0.10, 26.5), PI * 0.5, false)
	# 施工围挡：原页的 roadworks。
	if (Grid.hash_u32(seed, cx * 101 + 5, cz * 103 + 11, SALT_PROP + 4) % 100) < 54:
		_prop(d, "l11_barrier", Vector3(s - 4.8, 0.10, 33.4), PI * 0.5, false)
	# 路边停车：原页的 vehicles between car parks and kerbsides。
	if (Grid.hash_u32(seed, cx * 79 + 7, cz * 83 + 11, SALT_PROP + 2) % 100) < 58:
		_prop(d, "l11_car", Vector3(2.1, 0.02, 12.6 + j * 4.0), 0.0, true)

	# 可进入的底商：最多两间放货架，第一间再加水龙头。
	var first := true
	var shelves := 0
	for i in range(d.features.size()):
		var f: Dictionary = d.features[i]
		if str(f.get("type", "")) != "building" or int(f.get("open", 0)) == 0:
			continue
		if shelves >= 2:
			break
		var p := _room_center(f)
		var face := int(f["face"])
		var yaw := 0.0
		match face:
			0:
				# 北向店面：货架背板朝南，正对门口。
				yaw = PI
			1:
				# 南向店面：背板朝北。
				yaw = 0.0
			2:
				yaw = -PI * 0.5
			_:
				yaw = PI * 0.5
		_prop(d, "l11_shelf", p, yaw, false)
		shelves += 1
		if first:
			var tp := _room_tap(f)
			_prop(d, "l11_tap", tp, yaw, false)
			first = false

static func _room_tap(f: Dictionary) -> Vector3:
	var x0 := float(f["x0"])
	var z0 := float(f["z0"])
	var w := float(f["w"])
	var dd := float(f["d"])
	var u0 := float(f["room_u0"])
	var rw := float(f["room_w"])
	var rd := float(f["room_d"])
	match int(f["face"]):
		0:
			return Vector3(x0 + u0 + 0.55, 0.10, z0 + rd * 0.5)
		1:
			return Vector3(x0 + u0 + rw - 0.55, 0.10, z0 + dd - rd * 0.5)
		2:
			return Vector3(x0 + rd * 0.5, 0.10, z0 + u0 + 0.55)
		_:
			return Vector3(x0 + w - rd * 0.5, 0.10, z0 + u0 + rw - 0.55)

# =====================================================================================
# 补给
# =====================================================================================

static func _scatter(d, def: Dictionary, seed: int, cx: int, cz: int) -> void:
	var h := Grid.hash_u32(seed, cx * 41 + 3, cz * 43 + 7, SALT_LOOT)
	if (h % 100) >= 34:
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
	var s := float(d.size)
	var side := int((h >> 9) & 3)
	var along := Grid.hash01(seed, cx * 17, cz * 19, SALT_LOOT + 2)
	var off := ROAD_HALF + 0.5 + Grid.hash01(seed, cx, cz, SALT_LOOT + 3) * (WALK_W - 1.0)
	var p: Vector2
	match side:
		0:
			p = Vector2(off, along * s)
		1:
			p = Vector2(s - off, along * s)
		2:
			p = Vector2(along * s, off)
		_:
			p = Vector2(along * s, s - off)
	var cell: float = d.cell
	var cc := Vector2i(clampi(int(p.x / cell), 0, Grid.CHUNK_CELLS - 1),
		clampi(int(p.y / cell), 0, Grid.CHUNK_CELLS - 1))
	var center := Vector3((float(cc.x) + 0.5) * cell, 0.0, (float(cc.y) + 0.5) * cell)
	d.loot.append({
		"id": id, "cell": cc, "count": 1,
		"ox": int((p.x - center.x) * 1000.0),
		"oz": int((p.y - center.z) * 1000.0),
		"y": 0.16,
	})

static func _cell_at(p: Vector3, cell: float) -> Vector2i:
	return Vector2i(clampi(int(p.x / cell), 0, Grid.CHUNK_CELLS - 1),
		clampi(int(p.z / cell), 0, Grid.CHUNK_CELLS - 1))

static func _prop(d, id: String, p: Vector3, yaw: float, collide: bool) -> void:
	var steps := int(round(yaw / (TAU / 16.0))) & 15
	d.props.append({
		"id": id, "cell": _cell_at(p, d.cell), "pos": p,
		"yaw": steps, "collide": collide,
	})
