extends RefCounted
## 地标分布：世界切成 256 米见方的区域，每个区域最多一个地标。
##
## 区域哈希决定"有没有"和"是哪一类"，位置在区域中央 64% 的范围内抖动。
## 相邻区域的地标如果离得太近，用区域哈希做一次确定性仲裁：哈希小的留下。
## 这样既不会扎堆，也不会因为互相谦让而把两块都删掉。
##
## 类型：
##   supply      —— 补给点：几份物资、箱子、一盏亮灯
##   meg_outpost —— M.E.G. 前哨：合成台、电脑、物资
##   anomaly     —— 异常房间：红灯、柱子、更暗的环境
##   tear_nest   —— 切出点巢：墙上多个可切出的裂口
##
## 这里只做"地标在哪、是什么"，具体摆什么由 chunk_indoor 写进 ChunkData，
## 由 chunk_streamer 在加载时实例化。

const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")

const REGION_METERS := 256.0
## 地标中心之间的最小距离。256 米的区域 + 中央抖动，正常已经大于这个值；
## 这条检查只处理两个区域边界附近的极端情况。
const MIN_SPACING := 150.0
const PRESENCE_PCT := 72

const SALT_PRESENCE := 0x51ED270
const SALT_TYPE := 0x2545F491
const SALT_JX := 0x9E3779B1
const SALT_JZ := 0x85EBCA6B
const SALT_TIE := 0xC2B2AE35

static func region_of_world(wx: float, wz: float) -> Vector2i:
	return Vector2i(floori(wx / REGION_METERS), floori(wz / REGION_METERS))

static func _raw_landmark(seed: int, rx: int, rz: int) -> Dictionary:
	if Grid.hash_u32(seed, rx, rz, SALT_PRESENCE) % 100 >= PRESENCE_PCT:
		return {}
	var roll := Grid.hash_u32(seed, rx, rz, SALT_TYPE) % 100
	var kind := "supply"
	if roll >= 35 and roll < 60:
		kind = "meg_outpost"
	elif roll >= 60 and roll < 85:
		kind = "anomaly"
	elif roll >= 85:
		kind = "tear_nest"
	var jx := 0.18 + 0.64 * Grid.hash01(seed, rx, rz, SALT_JX)
	var jz := 0.18 + 0.64 * Grid.hash01(seed, rx, rz, SALT_JZ)
	var wx := (float(rx) + jx) * REGION_METERS
	var wz := (float(rz) + jz) * REGION_METERS
	return {
		"type": kind,
		"world": Vector2(wx, wz),
		"region": Vector2i(rx, rz),
		"radius": 7.0,
	}

## 带最小间距仲裁的地标。同一个 (seed, rx, rz) 永远得到同一个结果。
static func landmark_for_region(seed: int, rx: int, rz: int) -> Dictionary:
	var lm := _raw_landmark(seed, rx, rz)
	if lm.is_empty():
		return {}
	var world: Vector2 = lm["world"]
	var self_tie := Grid.hash_u32(seed, rx, rz, SALT_TIE)
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			if dx == 0 and dz == 0:
				continue
			var other := _raw_landmark(seed, rx + dx, rz + dz)
			if other.is_empty():
				continue
			var ow: Vector2 = other["world"]
			if world.distance_to(ow) >= MIN_SPACING:
				continue
			var other_tie := Grid.hash_u32(seed, rx + dx, rz + dz, SALT_TIE)
			if self_tie > other_tie:
				return {}
	return lm

## 找出中心落在这一块里的地标。一块通常最多一个；跨区域边界时可能有两个。
static func landmarks_in_chunk(def: Dictionary, seed: int, cx: int, cz: int) -> Array:
	var s := Grid.chunk_size(def)
	var c := Grid.cell_size(def)
	var x0 := float(cx) * s
	var z0 := float(cz) * s
	var x1 := x0 + s
	var z1 := z0 + s
	var rx0 := floori(x0 / REGION_METERS)
	var rx1 := floori((x1 - 0.001) / REGION_METERS)
	var rz0 := floori(z0 / REGION_METERS)
	var rz1 := floori((z1 - 0.001) / REGION_METERS)
	var out: Array = []
	for rx in range(rx0, rx1 + 1):
		for rz in range(rz0, rz1 + 1):
			var lm := landmark_for_region(seed, rx, rz)
			if lm.is_empty():
				continue
			var w: Vector2 = lm["world"]
			if w.x < x0 or w.x >= x1 or w.y < z0 or w.y >= z1:
				continue
			var local := Vector2i(
				clampi(floori((w.x - x0) / c), 1, Grid.CHUNK_CELLS - 2),
				clampi(floori((w.y - z0) / c), 1, Grid.CHUNK_CELLS - 2))
			out.append({
				"type": str(lm["type"]),
				"cell": local,
				"region": Vector2i(rx, rz),
				"world": w,
			})
	return out
