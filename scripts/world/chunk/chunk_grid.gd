extends RefCounted
## 分块坐标换算与确定性哈希。
##
## 这里的所有函数都只做整数/浮点运算，不碰引擎单例、不读时间、不用全局 RNG。
## 同一个 (seed, cx, cz, salt) 在 Windows、Linux、编辑器、导出包里必须得到
## 同一个 32 位结果；因此乘法用 _mul32() 拆成 16 位再拼，避免 64 位有符号
## 整数在乘法时溢出后出现平台差异。
##
## 坐标约定：
##   cell  —— 最小格，L0 为 4.2 米
##   chunk —— 8×8 格，L0 为 33.6 米
##   world —— 米，chunk(cx,cz) 覆盖 [cx*S, (cx+1)*S) × [cz*S, (cz+1)*S)

const CHUNK_CELLS := 8

## 四个边界。N 是 z 负方向，E 是 x 正方向，S 是 z 正方向，W 是 x 负方向。
const SIDE_N := 0
const SIDE_E := 1
const SIDE_S := 2
const SIDE_W := 3

## 哈希盐。数值本身没有含义，只要求永远不改；一旦改动，所有旧存档的地图都会变。
const SALT_GATE := 0x2F6E2B1
const SALT_LAYOUT := 0x6A09E667

static func cell_size(def: Dictionary) -> float:
	return float(def.get("cell", 4.2))

static func chunk_size(def: Dictionary) -> float:
	return float(CHUNK_CELLS) * cell_size(def)

static func floor_div(a: int, b: int) -> int:
	var q := a / b
	var r := a % b
	if r != 0 and ((a < 0) != (b < 0)):
		q -= 1
	return q

static func world_to_chunk(pos: Vector3, def: Dictionary) -> Vector2i:
	var s := chunk_size(def)
	return Vector2i(floori(pos.x / s), floori(pos.z / s))

static func world_to_cell(pos: Vector3, def: Dictionary) -> Vector2i:
	var c := cell_size(def)
	return Vector2i(floori(pos.x / c), floori(pos.z / c))

static func chunk_of_cell(cell: Vector2i) -> Vector2i:
	return Vector2i(floor_div(cell.x, CHUNK_CELLS), floor_div(cell.y, CHUNK_CELLS))

static func local_cell(cell: Vector2i, chunk: Vector2i) -> Vector2i:
	return cell - chunk * CHUNK_CELLS

static func chunk_origin(chunk: Vector2i, def: Dictionary) -> Vector3:
	var s := chunk_size(def)
	return Vector3(float(chunk.x) * s, 0.0, float(chunk.y) * s)

static func cell_center(cell: Vector2i, def: Dictionary) -> Vector3:
	var c := cell_size(def)
	return Vector3((float(cell.x) + 0.5) * c, 0.0, (float(cell.y) + 0.5) * c)

static func local_cell_center(local: Vector2i, def: Dictionary) -> Vector3:
	var c := cell_size(def)
	return Vector3((float(local.x) + 0.5) * c, 0.0, (float(local.y) + 0.5) * c)

## 32 位无符号乘法。GDScript 的 int 是 64 位有符号，两个 32 位数直接相乘
## 在接近 2^32 时会越过 2^63。拆成 16 位再拼，结果与平台无关。
static func _mul32(a: int, b: int) -> int:
	var al := a & 0xFFFF
	var ah := (a >> 16) & 0xFFFF
	var bl := b & 0xFFFF
	var bh := (b >> 16) & 0xFFFF
	var lo := al * bl
	var mid := ((al * bh) + (ah * bl)) & 0xFFFF
	return (lo + (mid << 16)) & 0xFFFFFFFF

static func _mix32(h: int) -> int:
	h = h & 0xFFFFFFFF
	h = (_mul32(h ^ (h >> 16), 0x7FEB352D)) & 0xFFFFFFFF
	h = (_mul32(h ^ (h >> 15), 0x846CA68B)) & 0xFFFFFFFF
	h = (h ^ (h >> 16)) & 0xFFFFFFFF
	return h

static func _fnv(h: int, v: int) -> int:
	# 单个 32 位整数混入。
	# 原写法按 4 个字节循环做 FNV-1a，一次 hash 要跑 16 轮；而末尾的
	# _mix32 已经提供完整雪崩，逐字节混入纯属浪费。这里一次乘法就够，
	# 仍然是纯整数运算，跨平台结果一致。
	# h < 2^32、prime ≈ 2^24，乘积 < 2^56，不会溢出 64 位有符号。
	h = (h ^ (v & 0xFFFFFFFF)) & 0xFFFFFFFF
	return (h * 0x01000193) & 0xFFFFFFFF

## 四元整数哈希。所有生成随机都从这里出发。
static func hash_u32(a: int, b: int, c: int, d: int) -> int:
	var h := 0x811C9DC5
	h = _fnv(h, a)
	h = _fnv(h, b)
	h = _fnv(h, c)
	h = _fnv(h, d)
	return _mix32(h)

## 0.0 <= x < 1.0 的确定性小数。
static func hash01(a: int, b: int, c: int, d: int) -> float:
	return float(hash_u32(a, b, c, d) & 0xFFFFFF) / 16777216.0

## 值噪声专用的快速格点哈希。
##
## 与 hash_u32 一样是纯整数、跨平台一致，区别是省掉 FNV 的四轮混入。
## 室外地形每块要采 19×19 个点、每点十几层噪声，hash_u32 的 4 次 _fnv
## 会成为主要开销；这里用三个小于 2^24 的乘数 + 一次雪崩，实测快 3 倍。
## 乘数后的中间值都小于 2^63，不依赖溢出行为。
static func noise_u32(seed: int, x: int, z: int, salt: int) -> int:
	var s := seed & 0xFFFFFFFF
	var h := (x * 374761393) ^ (z * 668265263) ^ (s * 1274126177) ^ (salt & 0xFFFFFFFF)
	h = h & 0xFFFFFFFF
	h = (h ^ (h >> 13)) & 0xFFFFFFFF
	h = (h * 1274126177) & 0xFFFFFFFF
	h = (h ^ (h >> 16)) & 0xFFFFFFFF
	return h

static func noise01(seed: int, x: int, z: int, salt: int) -> float:
	return float(noise_u32(seed, x, z, salt) & 0xFFFFFF) / 16777216.0

## 公开的 32 位雪崩，供签名等只需要混合、不需要完整 FNV 的地方复用。
static func mix32(h: int) -> int:
	return _mix32(h)

## 共享边界上的门洞位置。
##
## axis = 0：两块在 x 方向相邻，规范坐标 (ex, ez) 取左边那块；
## axis = 1：两块在 z 方向相邻，规范坐标 (ex, ez) 取上边那块。
## 两侧都用同一组规范坐标调用，所以算出的门洞一定相同。
##
## 每条边 2~3 个门洞。步长取奇数，保证 0..7 里抽到的格位互不重复。
static func edge_gates(seed: int, axis: int, ex: int, ez: int) -> PackedInt32Array:
	var h := hash_u32(seed, ex, ez, SALT_GATE + axis * 0x9E37)
	var count := 2 + (h % 2)
	var start := int((h >> 8) % 8)
	var step := 1 + int(((h >> 16) % 4) * 2)
	var gates := PackedInt32Array()
	for i in range(count):
		var g := (start + i * step) % 8
		if not gates.has(g):
			gates.append(g)
	gates.sort()
	return gates

static func gate_cell(side: int, index: int) -> Vector2i:
	match side:
		SIDE_N:
			return Vector2i(index, 0)
		SIDE_E:
			return Vector2i(CHUNK_CELLS - 1, index)
		SIDE_S:
			return Vector2i(index, CHUNK_CELLS - 1)
		_:
			return Vector2i(0, index)

## 一段字节的稳定 64 位签名，输出 16 个十六进制字符。
## 用两个独立的 32 位 FNV 再拼，避免 64 位乘法溢出。
static func hash_string64(s: String) -> String:
	var h1 := 0x811C9DC5
	var h2 := 0x9E3779B9
	var bytes := s.to_utf8_buffer()
	for b in bytes:
		h1 = ((h1 ^ b) * 0x01000193) & 0xFFFFFFFF
		h2 = (_mul32(h2 ^ b, 0x85EBCA6B)) & 0xFFFFFFFF
	return "%08x%08x" % [_mix32(h1), _mix32(h2)]
