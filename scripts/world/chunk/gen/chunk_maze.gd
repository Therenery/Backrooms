extends RefCounted
## 迷宫类分块生成器：L0B / L2 / L21 / L6。
##
## 层定义写 "chunk_gen": "maze"，再用 "maze_kit" 选择骨架：
##   l0b        Level 0.2 翻新残局：与 L0 同源的房间迷宫，更破败、更暗、实体更多
##   pipes      Level 2 管道层：1 格宽维修走廊、45 度折线、机器湾、管束与蒸汽口
##   fourdoors  Level 21 编号之门：四门房间网格、笔直走廊、中央广场
##   lightsout  Level 6 熄灯层：两条贯通长走廊、极少分叉、全黑
##
## 所有随机来自 hash(seed, cx, cz, salt + 序号)。没有 randi/randf/Time。
## 同种子同坐标必须逐字节一致；边界门洞两侧必须算出同一答案。
##
## 复用 chunk_indoor 的随机流与补给/地标工具，骨架按各层重写。

const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")
const Data := preload("res://scripts/world/chunk/chunk_data.gd")
const Placer := preload("res://scripts/world/chunk/structure_placer.gd")
const Indoor := preload("res://scripts/world/chunk/gen/chunk_indoor.gd")

const SALT_MAZE := 0x1A2B3C4D
const SALT_ROOM := 0x3C6EF372
const SALT_DOOR := 0x5A17C9E3
const SALT_PROP := 0x77E1B35D
const SALT_LIGHT := 0x2C1B3C4D
const SALT_LOOT := 0x6D2B79F5
const SALT_LANDMARK := 0x4F1BBCDC
const SALT_DAMAGE := 0x2E7A1B55
const SALT_CIRCUIT := 0x4B1D8E27
const SALT_VX := 0x7F4A7C15
const SALT_HZ := 0x94D049BB
const SALT_STUB := 0x3A9C5E11
const SALT_EMERGENCY := 0x51F15EED

const DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

const PROP_COLLIDE := {
	"prop_crate_wood": true,
	"prop_barrel": true,
	"prop_hand_truck": true,
	"prop_shelf_metal": true,
	"prop_water_cooler": true,
	"prop_table_wood": true,
	"prop_pallet": false,
}

## 局部随机流。状态是 [seed, cx, cz, salt, counter]。
## 每次取数都重新 hash，不保存递推状态，跨机器没有浮点累积。
static func _rnd(st: Array) -> int:
	st[4] = int(st[4]) + 1
	return Grid.hash_u32(int(st[0]), int(st[1]), int(st[2]),
		int(st[3]) + int(st[4]) * 0x9E3779B1)

static func _randf(st: Array) -> float:
	return float(_rnd(st) & 0xFFFFFF) / 16777216.0

static func _rangei(st: Array, a: int, b: int) -> int:
	if b <= a:
		return a
	return a + _rnd(st) % (b - a + 1)

static func _pick(st: Array, arr: Array):
	if arr.is_empty():
		return null
	return arr[_rnd(st) % arr.size()]

static func _chance(st: Array, p: float) -> bool:
	return _randf(st) < clampf(p, 0.0, 1.0)

## 确定性洗牌。Fisher-Yates 的每一步都取一次 hash。
static func _shuffle(st: Array, arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := _rnd(st) % (i + 1)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp

static func _cut(d, x0: int, z0: int, x1: int, z1: int) -> void:
	if x0 == x1:
		d.walls_h[maxi(z0, z1) * Grid.CHUNK_CELLS + x0] = 0
	else:
		d.walls_v[maxi(x0, x1) * Grid.CHUNK_CELLS + z0] = 0

static func _open_cell(d, c: Vector2i) -> void:
	if c.x < 0 or c.y < 0 or c.x >= Grid.CHUNK_CELLS or c.y >= Grid.CHUNK_CELLS:
		return
	d.cell_open[c.y * Grid.CHUNK_CELLS + c.x] = 1

static func _carve_path(d, from: Vector2i, to: Vector2i, st: Array) -> void:
	var x := from.x
	var z := from.y
	_open_cell(d, Vector2i(x, z))
	var flip := (_rnd(st) & 1) == 0
	if flip:
		while x != to.x:
			var nx := x + (1 if to.x > x else -1)
			_cut(d, x, z, nx, z)
			x = nx
			_open_cell(d, Vector2i(x, z))
		while z != to.y:
			var nz := z + (1 if to.y > z else -1)
			_cut(d, x, z, x, nz)
			z = nz
			_open_cell(d, Vector2i(x, z))
	else:
		while z != to.y:
			var nz2 := z + (1 if to.y > z else -1)
			_cut(d, x, z, x, nz2)
			z = nz2
			_open_cell(d, Vector2i(x, z))
		while x != to.x:
			var nx2 := x + (1 if to.x > x else -1)
			_cut(d, x, z, nx2, z)
			x = nx2
			_open_cell(d, Vector2i(x, z))

## 阶梯斜线：水平与垂直交替走一格，平面上读作 45 度折线。
## Level 2 的 Wiki 原文要求隧道在 45 度角上折转，网格地图只能用阶梯近似。
static func _carve_stair(d, from: Vector2i, to: Vector2i, st: Array) -> void:
	var x := from.x
	var z := from.y
	_open_cell(d, Vector2i(x, z))
	var horiz := (_rnd(st) & 1) == 0
	while x != to.x or z != to.y:
		if horiz and x != to.x:
			var nx := x + (1 if to.x > x else -1)
			_cut(d, x, z, nx, z)
			x = nx
		elif z != to.y:
			var nz := z + (1 if to.y > z else -1)
			_cut(d, x, z, x, nz)
			z = nz
		else:
			var nx2 := x + (1 if to.x > x else -1)
			_cut(d, x, z, nx2, z)
			x = nx2
		_open_cell(d, Vector2i(x, z))
		horiz = not horiz

static func _carve_rect(d, r: Rect2i) -> void:
	for z in range(r.position.y, r.position.y + r.size.y):
		for x in range(r.position.x, r.position.x + r.size.x):
			_open_cell(d, Vector2i(x, z))
	for z in range(r.position.y + 1, r.position.y + r.size.y):
		for x in range(r.position.x, r.position.x + r.size.x):
			d.set_wall_h(x, z, false)
	for x in range(r.position.x + 1, r.position.x + r.size.x):
		for z in range(r.position.y, r.position.y + r.size.y):
			d.set_wall_v(x, z, false)

static func _add_arch(d, axis: int, x: int, z: int) -> void:
	if axis == 0:
		if z <= 0 or z >= Grid.CHUNK_CELLS or x < 0 or x >= Grid.CHUNK_CELLS:
			return
		d.set_wall_h(x, z, false)
		d.structures.append({"type": "arch", "axis": 0, "x": x, "z": z, "value": 0})
	else:
		if x <= 0 or x >= Grid.CHUNK_CELLS or z < 0 or z >= Grid.CHUNK_CELLS:
			return
		d.set_wall_v(x, z, false)
		d.structures.append({"type": "arch", "axis": 1, "x": x, "z": z, "value": 0})

static func _add_pillar(d, x: int, z: int) -> void:
	d.structures.append({"type": "pillar", "axis": 0, "x": x, "z": z, "value": 0})

static func _add_ceil_hole(d, x: int, z: int) -> void:
	d.structures.append({"type": "ceil_hole", "axis": 0, "x": x, "z": z, "value": 0})

static func _add_light(d, cell: Vector2i, energy: float, range_m: float,
		color: int, flicker: bool) -> void:
	d.lights.append({
		"cell": cell,
		"energy": energy,
		"range": range_m,
		"color": color,
		"flicker": flicker,
	})

static func _add_prop(d, id: String, cell: Vector2i, yaw: int) -> void:
	d.props.append({
		"id": id,
		"cell": cell,
		"yaw": yaw,
		"collide": bool(PROP_COLLIDE.get(id, false)),
	})

static func _add_loot(d, id: String, cell: Vector2i, count: int, ox: int, oz: int) -> void:
	if id == "":
		return
	d.loot.append({"id": id, "cell": cell, "count": count, "ox": ox, "oz": oz})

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

static func _choose_free(st: Array, used: Dictionary, avoid: Dictionary = {}) -> Vector2i:
	for _i in range(28):
		var c := Vector2i(_rangei(st, 0, 7), _rangei(st, 0, 7))
		if used.has(c) or avoid.has(c):
			continue
		return c
	for z in range(Grid.CHUNK_CELLS):
		for x in range(Grid.CHUNK_CELLS):
			var c2 := Vector2i(x, z)
			if not used.has(c2) and not avoid.has(c2):
				return c2
	return Vector2i(4, 4)

## 从一组开放格里抽一个。L6 只有走廊开放，不能退化成全块扫描。
static func _pick_open(st: Array, cells: Array, used: Dictionary, avoid: Dictionary = {}) -> Vector2i:
	if cells.is_empty():
		return Vector2i(4, 4)
	for _i in range(32):
		var c: Vector2i = cells[_rnd(st) % cells.size()]
		if used.has(c) or avoid.has(c):
			continue
		return c
	for c2 in cells:
		if not used.has(c2) and not avoid.has(c2):
			return c2
	return Vector2i(4, 4)

# =====================================================================================
# 门洞
# =====================================================================================

static func _gates_random(seed: int, cx: int, cz: int) -> Dictionary:
	var gates := {}
	gates[Grid.SIDE_N] = Grid.edge_gates(seed, 1, cx, cz - 1)
	gates[Grid.SIDE_E] = Grid.edge_gates(seed, 0, cx, cz)
	gates[Grid.SIDE_S] = Grid.edge_gates(seed, 1, cx, cz)
	gates[Grid.SIDE_W] = Grid.edge_gates(seed, 0, cx - 1, cz)
	return gates

## L21 的四门网格把走廊钉在局部 x=0/4、z=0/4。
## 每条边开 0/4（走廊贯通）与 2/6（边界房间的第四扇门）。
## 0/4 两侧都是走廊；2/6 在边界房间一侧，另一侧是邻块的走廊。
## 两侧代入同一组规范坐标，答案必然一致。
static func _gates_lattice() -> Dictionary:
	var gates := {}
	for side in range(4):
		var arr := PackedInt32Array()
		arr.append(0)
		arr.append(2)
		arr.append(4)
		arr.append(6)
		gates[side] = arr
	return gates

## L6 的主走廊钉在 x=4 / z=4，保证任意一块的 (4,4) 都可走。
## 第二条走廊由列号（南北缝）或行号（东西缝）决定，因此两侧算出同一条线。
static func _second_lane(seed: int, a: int, b: int, salt: int) -> int:
	var h := Grid.hash_u32(seed, a, b, salt)
	var v := 1 + int(h % 6)
	if v >= 4:
		v += 1
	return v

static func _gates_lanes(seed: int, cx: int, cz: int) -> Dictionary:
	var vx2 := _second_lane(seed, cx, 0, SALT_VX)
	var hz2 := _second_lane(seed, 0, cz, SALT_HZ)
	var ns := PackedInt32Array()
	ns.append(4)
	ns.append(vx2)
	ns.sort()
	var ew := PackedInt32Array()
	ew.append(4)
	ew.append(hz2)
	ew.sort()
	var gates := {}
	gates[Grid.SIDE_N] = ns.duplicate()
	gates[Grid.SIDE_S] = ns.duplicate()
	gates[Grid.SIDE_E] = ew.duplicate()
	gates[Grid.SIDE_W] = ew.duplicate()
	return gates

static func _apply_gates(d, gates: Dictionary) -> void:
	for side in range(4):
		var arr: PackedInt32Array = gates[side]
		d.boundary_gates[side] = arr
		for idx in arr:
			d.open_gate(side, idx)
			_open_cell(d, Grid.gate_cell(side, idx))

# =====================================================================================
# 骨架：随机深度优先迷宫
# =====================================================================================

## straight_bias = 0 时与 L0 的 DFS 同构；0.6 左右会拉出长直走廊。
## open_all = true 时所有格点已有地板（L0/L0B）；false 时只开放访问到的格点（L2）。
static func _dfs_maze(d, st: Array, start: Vector2i, straight_bias: float,
		open_all: bool) -> void:
	var visited := PackedByteArray()
	visited.resize(Grid.CHUNK_CELLS * Grid.CHUNK_CELLS)
	visited.fill(0)
	visited[start.y * Grid.CHUNK_CELLS + start.x] = 1
	if not open_all:
		_open_cell(d, start)
	var stack: Array = [start]
	var dir_stack: Array = [-1]
	while not stack.is_empty():
		var cur: Vector2i = stack[stack.size() - 1]
		var last := int(dir_stack[dir_stack.size() - 1])
		var cand: Array = []
		var cand_dir: Array = []
		for k in range(4):
			var dv: Vector2i = DIRS[k]
			var nb: Vector2i = cur + dv
			if nb.x < 0 or nb.y < 0 or nb.x >= Grid.CHUNK_CELLS or nb.y >= Grid.CHUNK_CELLS:
				continue
			if visited[nb.y * Grid.CHUNK_CELLS + nb.x] != 0:
				continue
			cand.append(nb)
			cand_dir.append(k)
		var n := cand.size()
		if n == 0:
			stack.pop_back()
			dir_stack.pop_back()
			continue
		var pick_i := 0
		var straight := false
		if last >= 0 and _randf(st) < straight_bias:
			for i in range(n):
				if int(cand_dir[i]) == last:
					pick_i = i
					straight = true
					break
		if not straight:
			pick_i = _rnd(st) % n
		var pick: Vector2i = cand[pick_i]
		_cut(d, cur.x, cur.y, pick.x, pick.y)
		_open_cell(d, pick)
		visited[pick.y * Grid.CHUNK_CELLS + pick.x] = 1
		stack.append(pick)
		dir_stack.append(int(cand_dir[pick_i]))

# =====================================================================================
# L0B —— Level 0.2 翻新残局
# =====================================================================================

static func _build_l0b(def: Dictionary, seed: int, cx: int, cz: int) -> Data:
	var cell := Grid.cell_size(def)
	var height := float(def.get("wall_h", 3.1))
	var d = Data.new(cx, cz, seed, cell, height)
	d.cell_open.fill(1)
	d.walls_h.fill(1)
	d.walls_v.fill(1)
	var st: Array = [seed, cx, cz, SALT_MAZE, 0]
	var used := {}
	var avoid := {}

	var gates := _gates_random(seed, cx, cz)
	_apply_gates(d, gates)
	for side in range(4):
		for idx in gates[side]:
			var gc := Grid.gate_cell(side, idx)
			used[gc] = true
			avoid[gc] = true

	# 与 L0 同源的深度优先迷宫。L0B 的差别不在骨架，在破坏与照明。
	_dfs_maze(d, st, Vector2i(4, 4), 0.0, true)

	# 环路比 L0 多一档：墙体成片塌掉之后，空间更碎、更通透。
	var loop_pct := clampf(float(def.get("density", 0.40)) + 0.10, 0.0, 0.78)
	var loop_cut := int(round(loop_pct * 16.0))
	for z in range(1, Grid.CHUNK_CELLS):
		var bits := _rnd(st)
		for x in range(Grid.CHUNK_CELLS):
			if not d.has_wall_h(x, z):
				continue
			if ((bits >> (x * 4)) & 0xF) < loop_cut:
				d.set_wall_h(x, z, false)
	for x in range(1, Grid.CHUNK_CELLS):
		var bits_v := _rnd(st)
		for z in range(Grid.CHUNK_CELLS):
			if not d.has_wall_v(x, z):
				continue
			if ((bits_v >> (z * 4)) & 0xF) < loop_cut:
				d.set_wall_v(x, z, false)

	# 房间：2~4 个。35% 是卫生间，30% 是未完工的房间。
	var rooms: Array = []
	var room_n := _rangei(st, 2, 4)
	for _i in range(room_n):
		var w := _rangei(st, 2, 3)
		var h := _rangei(st, 2, 3)
		var x0 := _rangei(st, 0, Grid.CHUNK_CELLS - w)
		var z0 := _rangei(st, 0, Grid.CHUNK_CELLS - h)
		var r := Rect2i(x0, z0, w, h)
		rooms.append(r)
		_carve_rect(d, r)
		var side := _rangei(st, 0, 3)
		match side:
			0:
				if z0 > 0:
					_add_arch(d, 0, x0 + _rangei(st, 0, w - 1), z0)
			1:
				if x0 + w < Grid.CHUNK_CELLS:
					_add_arch(d, 1, x0 + w, z0 + _rangei(st, 0, h - 1))
			2:
				if z0 + h < Grid.CHUNK_CELLS:
					_add_arch(d, 0, x0 + _rangei(st, 0, w - 1), z0 + h)
			_:
				if x0 > 0:
					_add_arch(d, 1, x0, z0 + _rangei(st, 0, h - 1))
		var roll := _randf(st)
		if roll < 0.35:
			_decorate_bathroom(d, r, st, used)
		elif roll < 0.65:
			_decorate_construction(d, r, st, used)

	# 破败：拆掉 5~9 段内部墙，碎砖和纸箱堆在缺口边。
	var dmg_n := _rangei(st, 5, 9)
	_damage_walls(d, st, dmg_n, used, avoid)

	# 边界门洞接到中心，保证每个门洞都能走进来。
	for side in range(4):
		for idx in gates[side]:
			_carve_path(d, Grid.gate_cell(side, idx), Vector2i(4, 4), st)

	# 门：内部墙开 2~5 个门/拱门。
	_place_doors(d, st, 2, 5)

	# 地标。L0B 沿用 L0 的地标房间写法，灯光换成更弱、更爱闪的一档。
	var lms := Placer.landmarks_in_chunk(def, seed, cx, cz)
	for lm in lms:
		var lcell: Vector2i = lm["cell"]
		if used.has(lcell):
			lcell = Vector2i(clampi(lcell.x + 1, 1, 6), clampi(lcell.y + 1, 1, 6))
		lm["cell"] = lcell
		d.landmarks.append(lm)
		_mark_landmark_room(d, lm, st, used, def)

	# 出生块：中心 3×3 打开，两个出口，保底补给。
	if cx == 0 and cz == 0:
		_spawn_l0b(d, st, used, avoid)

	# 灯：2~3 盏，闪烁率 35%。比 L0 少、比 L0 抖。
	var light_n := _rangei(st, 2, 3)
	for _i in range(light_n):
		var lc := _choose_free(st, used, avoid)
		_add_light(d, lc, 1.25 + 0.35 * _randf(st), 8.0 + 2.0 * _randf(st),
			0, _chance(st, 0.35))
		used[lc] = true

	# 道具：纸箱、木箱、托盘、梯子、工具箱，堆在破败的空间里。
	var prop_pool := [
		"prop_box_cardboard", "prop_crate_wood", "prop_pallet", "prop_ladder",
		"prop_toolbox_metal", "prop_trash_can_metal", "wet_floor_sign",
		"prop_chair_school", "prop_cabinet", "prop_suitcase",
	]
	var prop_n := _rangei(st, 2, 5)
	for _i in range(prop_n):
		var pc := _choose_free(st, used, avoid)
		var pid: String = str(_pick(st, prop_pool))
		_add_prop(d, pid, pc, _rangei(st, 0, 15))
		used[pc] = true

	# 普通块的低概率补给。
	if lms.is_empty() and _chance(st, 0.14):
		var tc := _choose_free(st, used, avoid)
		_add_loot(d, _roll_loot(def, st), tc, 1,
			_rangei(st, -350, 350), _rangei(st, -350, 350))
		used[tc] = true

	# 实体标记：L0 的 6 倍。真正的实体种类由 def["entities"] 决定。
	if cx != 0 or cz != 0:
		if _chance(st, 0.012):
			d.entity = true
			d.entity_cell = _choose_free(st, used, avoid)

	# 天花板破洞：L0 的 3 倍。吊顶塌落的视觉信号。
	var holes := 1 if _chance(st, 0.12) else 0
	for _i in range(holes):
		var hc := Vector2i(_rangei(st, 1, 6), _rangei(st, 1, 6))
		_add_ceil_hole(d, hc.x, hc.y)

	d.spawn_cell = Vector2i(4, 4)
	return d

static func _decorate_bathroom(d, r: Rect2i, st: Array, used: Dictionary) -> void:
	# Wiki 原文："the occasional bathroom"。红地毯上摆洁具并不合理，
	# 但共享流式器只允许一层一种地面材质；洁具与顶灯足以让玩家读出卫生间。
	var cells: Array = []
	for z in range(r.position.y, r.position.y + r.size.y):
		for x in range(r.position.x, r.position.x + r.size.x):
			cells.append(Vector2i(x, z))
	_shuffle(st, cells)
	var ids := ["prop_sink", "prop_toilet", "prop_cabinet", "prop_mirror"]
	var n := mini(ids.size(), cells.size())
	for i in range(n):
		var c: Vector2i = cells[i]
		_add_prop(d, str(ids[i]), c, _rangei(st, 0, 15))
		used[c] = true
	var center := Vector2i(r.position.x + r.size.x / 2, r.position.y + r.size.y / 2)
	_add_light(d, center, 1.75, 7.5, 0, _chance(st, 0.12))
	used[center] = true

static func _decorate_construction(d, r: Rect2i, st: Array, used: Dictionary) -> void:
	# 未完工：露出承重柱，地上是托盘、木箱、梯子，顶上缺一块吊顶。
	var center := Vector2i(r.position.x + r.size.x / 2, r.position.y + r.size.y / 2)
	if r.size.x >= 2 and r.size.y >= 2:
		_add_pillar(d, r.position.x, r.position.y)
		_add_pillar(d, r.position.x + r.size.x - 1, r.position.y + r.size.y - 1)
	_add_ceil_hole(d, clampi(center.x, 1, 6), clampi(center.y, 1, 6))
	var ids := ["prop_pallet", "prop_crate_wood", "prop_ladder", "prop_toolbox_metal"]
	var n := _rangei(st, 1, 3)
	for i in range(n):
		var c := Vector2i(
			_rangei(st, r.position.x, r.position.x + r.size.x - 1),
			_rangei(st, r.position.y, r.position.y + r.size.y - 1))
		if used.has(c):
			continue
		_add_prop(d, str(ids[i % ids.size()]), c, _rangei(st, 0, 15))
		used[c] = true

static func _damage_walls(d, st: Array, count: int, used: Dictionary,
		avoid: Dictionary) -> void:
	var cand_h: Array = []
	for z in range(1, Grid.CHUNK_CELLS):
		for x in range(Grid.CHUNK_CELLS):
			if d.has_wall_h(x, z) and d.door_h(x, z) == 0:
				cand_h.append(Vector2i(x, z))
	var cand_v: Array = []
	for x in range(1, Grid.CHUNK_CELLS):
		for z in range(Grid.CHUNK_CELLS):
			if d.has_wall_v(x, z) and d.door_v(x, z) == 0:
				cand_v.append(Vector2i(x, z))
	for _i in range(count):
		if cand_h.is_empty() and cand_v.is_empty():
			break
		var use_h := not cand_h.is_empty() and (cand_v.is_empty() or (_rnd(st) & 1) == 0)
		var arr: Array = cand_h if use_h else cand_v
		var k := _rnd(st) % arr.size()
		var e: Vector2i = arr[k]
		arr.remove_at(k)
		if use_h:
			d.set_wall_h(e.x, e.y, false)
			var c := Vector2i(e.x, clampi(e.y - 1 + 2 * (_rnd(st) & 1), 0, 7))
			if not used.has(c) and not avoid.has(c):
				_add_prop(d, "prop_box_cardboard", c, _rangei(st, 0, 15))
				used[c] = true
		else:
			d.set_wall_v(e.x, e.y, false)
			var c2 := Vector2i(clampi(e.x - 1 + 2 * (_rnd(st) & 1), 0, 7), e.y)
			if not used.has(c2) and not avoid.has(c2):
				_add_prop(d, "prop_crate_wood", c2, _rangei(st, 0, 15))
				used[c2] = true

static func _place_doors(d, st: Array, lo: int, hi: int) -> void:
	var cand_h: Array = []
	for z in range(1, Grid.CHUNK_CELLS):
		for x in range(Grid.CHUNK_CELLS):
			if d.has_wall_h(x, z) and d.door_h(x, z) == 0:
				cand_h.append(Vector2i(x, z))
	var cand_v: Array = []
	for x in range(1, Grid.CHUNK_CELLS):
		for z in range(Grid.CHUNK_CELLS):
			if d.has_wall_v(x, z) and d.door_v(x, z) == 0:
				cand_v.append(Vector2i(x, z))
	var budget := _rangei(st, lo, hi)
	for _i in range(budget):
		if cand_h.is_empty() and cand_v.is_empty():
			break
		var use_h := not cand_h.is_empty() and (cand_v.is_empty() or (_rnd(st) & 1) == 0)
		var arr: Array = cand_h if use_h else cand_v
		var k := _rnd(st) % arr.size()
		var e: Vector2i = arr[k]
		arr.remove_at(k)
		var style := 2 if _chance(st, 0.35) else 1
		if use_h:
			d.set_door_h(e.x, e.y, style)
		else:
			d.set_door_v(e.x, e.y, style)

static func _mark_landmark_room(d, lm: Dictionary, st: Array, used: Dictionary,
		def: Dictionary) -> void:
	var cell: Vector2i = lm["cell"]
	var kind := str(lm["type"])
	var x0 := clampi(cell.x - 1, 1, 5)
	var z0 := clampi(cell.y - 1, 1, 5)
	var r := Rect2i(x0, z0, 3, 3)
	_carve_rect(d, r)
	var sides: Array = [0, 1, 2, 3]
	for _try in range(4):
		var side: int = _pick(st, sides)
		sides.erase(side)
		if side == 0 and z0 > 0:
			_add_arch(d, 0, x0 + _rangei(st, 0, 2), z0)
			break
		if side == 2 and z0 + 3 < Grid.CHUNK_CELLS:
			_add_arch(d, 0, x0 + _rangei(st, 0, 2), z0 + 3)
			break
		if side == 3 and x0 > 0:
			_add_arch(d, 1, x0, z0 + _rangei(st, 0, 2))
			break
		if side == 1 and x0 + 3 < Grid.CHUNK_CELLS:
			_add_arch(d, 1, x0 + 3, z0 + _rangei(st, 0, 2))
			break
	var center := Vector2i(x0 + 1, z0 + 1)
	_add_light(d, center, 1.45, 9.0, 1 if kind == "anomaly" else 0, _chance(st, 0.20))
	used[center] = true
	for z in range(z0, z0 + 3):
		for x in range(x0, x0 + 3):
			used[Vector2i(x, z)] = true
	match kind:
		"supply":
			var loot_cells: Array = [
				Vector2i(x0, z0 + 1), Vector2i(x0 + 2, z0 + 1),
				Vector2i(x0 + 1, z0 + 2), Vector2i(x0, z0 + 2),
			]
			for i in range(4):
				var c: Vector2i = loot_cells[i]
				_add_loot(d, _roll_loot(def, st), c, 1,
					_rangei(st, -350, 350), _rangei(st, -350, 350))
			_add_prop(d, "prop_crate_wood", Vector2i(x0, z0), _rangei(st, 0, 15))
			_add_prop(d, "prop_box_cardboard", Vector2i(x0 + 2, z0 + 2), _rangei(st, 0, 15))
		"meg_outpost":
			d.crafting = true
			d.crafting_cell = center
			for i in range(2):
				var c2 := Vector2i(x0 + (i * 2), z0 + 1)
				_add_loot(d, _roll_loot(def, st), c2, 1,
					_rangei(st, -300, 300), _rangei(st, -300, 300))
			_add_prop(d, "prop_crate_wood", Vector2i(x0, z0 + 2), _rangei(st, 0, 15))
		"anomaly":
			_add_prop(d, "prop_box_cardboard", Vector2i(x0 + 2, z0), _rangei(st, 0, 15))
			_add_pillar(d, x0, z0)
			_add_pillar(d, x0 + 2, z0 + 2)
		"tear_nest":
			_add_prop(d, "prop_box_cardboard", Vector2i(x0 + 1, z0), _rangei(st, 0, 15))

static func _spawn_l0b(d, st: Array, used: Dictionary, avoid: Dictionary) -> void:
	d.spawn_cell = Vector2i(4, 4)
	for z in range(3, 6):
		for x in range(3, 6):
			if x > 3:
				d.set_wall_v(x, z, false)
			if z > 3:
				d.set_wall_h(x, z, false)
	d.set_wall_v(6, 4, false)
	d.set_wall_h(4, 6, false)
	for z in range(3, 6):
		for x in range(3, 6):
			used[Vector2i(x, z)] = true
	used[Vector2i(6, 4)] = true
	used[Vector2i(4, 6)] = true
	avoid[Vector2i(4, 4)] = true
	var spots: Array = [
		Vector2i(4, 5), Vector2i(5, 5), Vector2i(3, 4),
		Vector2i(4, 3), Vector2i(3, 5), Vector2i(5, 3),
	]
	var ids := ["almond", "almond", "electronics", "paper_pen", "cloth"]
	for i in range(ids.size()):
		var spot: Vector2i = spots[i % spots.size()]
		_add_loot(d, str(ids[i]), spot, 1, _rangei(st, -280, 280), _rangei(st, -280, 280))
	d.crafting = true
	d.crafting_cell = Vector2i(5, 4)
	_add_light(d, Vector2i(4, 4), 1.65, 9.5, 0, false)

# =====================================================================================
# L2 —— 管道层
# =====================================================================================

static func _build_pipes(def: Dictionary, seed: int, cx: int, cz: int) -> Data:
	var cell := Grid.cell_size(def)
	var height := float(def.get("wall_h", 2.4))
	var d = Data.new(cx, cz, seed, cell, height)
	d.cell_open.fill(0)
	d.walls_h.fill(1)
	d.walls_v.fill(1)
	var st: Array = [seed, cx, cz, SALT_MAZE, 0]
	var used := {}
	var avoid := {}

	var gates := _gates_random(seed, cx, cz)
	_apply_gates(d, gates)
	for side in range(4):
		for idx in gates[side]:
			var gc := Grid.gate_cell(side, idx)
			used[gc] = true
			avoid[gc] = true

	# 1 格宽维修迷宫。0.62 的直行偏好拉出长走廊，减少 L0 那种碎房间感。
	_dfs_maze(d, st, Vector2i(4, 4), 0.62, false)

	# 少量环路：管道层要让人迷路，环路只负责让死路不至于太多。
	var loop_pct := clampf(0.70 - float(def.get("density", 0.52)), 0.12, 0.30)
	var loop_cut := int(round(loop_pct * 16.0))
	for z in range(1, Grid.CHUNK_CELLS):
		var bits := _rnd(st)
		for x in range(Grid.CHUNK_CELLS):
			if not d.has_wall_h(x, z):
				continue
			if ((bits >> (x * 4)) & 0xF) < loop_cut:
				d.set_wall_h(x, z, false)
	for x in range(1, Grid.CHUNK_CELLS):
		var bits_v := _rnd(st)
		for z in range(Grid.CHUNK_CELLS):
			if not d.has_wall_v(x, z):
				continue
			if ((bits_v >> (z * 4)) & 0xF) < loop_cut:
				d.set_wall_v(x, z, false)

	# 45 度折线：1~2 条阶梯斜廊，Wiki 原文要求隧道在 45 度角上折转。
	var stair_n := _rangei(st, 1, 2)
	for _i in range(stair_n):
		var a := Vector2i(_rangei(st, 1, 6), _rangei(st, 1, 6))
		var b := Vector2i(_rangei(st, 1, 6), _rangei(st, 1, 6))
		if a != b:
			_carve_stair(d, a, b, st)

	# 机器湾：3~5 个 1×2 的凹间，管束、桶、托盘、阀门塞在里面。
	var bay_n := _rangei(st, 3, 5)
	for _i in range(bay_n):
		_carve_machine_bay(d, st, used)

	# 边界门洞接中心。阶梯廊和机器湾可能绕开中心，这条保证门洞永远可用。
	for side in range(4):
		for idx in gates[side]:
			_carve_path(d, Grid.gate_cell(side, idx), Vector2i(4, 4), st)

	# 钢门：走廊侧墙上的装饰门；少量门后是 1 格深的黑屋（Wiki 的 void room）。
	_place_pipe_doors(d, st, used)

	# 地标：补给湾 / M.E.G. 前哨 / 异常湾。管道层禁用切出点，跳过 tear_nest。
	var lms := Placer.landmarks_in_chunk(def, seed, cx, cz)
	for lm in lms:
		if str(lm["type"]) == "tear_nest":
			continue
		_mark_bay_pipes(d, lm, st, used, def)

	# 出生块：打开 2×2，保底补给。
	if cx == 0 and cz == 0:
		_spawn_pipes(d, st, used, avoid)

	# 串联电路：每块一个状态。55% 正常、25% 欠压、20% 全黑。
	# Wiki 原文："areas ... wired in series circuits ... all lights within a set
	# space will immediately deactivate"。一块 8×8 格正好当作一个"set space"。
	var circuit := int(Grid.hash_u32(seed, cx, cz, SALT_CIRCUIT) % 100)
	if circuit < 55:
		var light_n := _rangei(st, 2, 3)
		for _i in range(light_n):
			var lc := _choose_free(st, used, avoid)
			_add_light(d, lc, 1.9 + 0.7 * _randf(st), 7.5 + 2.0 * _randf(st),
				0, _chance(st, 0.55))
			used[lc] = true
	elif circuit < 80:
		var lc2 := _choose_free(st, used, avoid)
		_add_light(d, lc2, 0.85, 5.5, 0, true)
		used[lc2] = true
	else:
		if _chance(st, 0.60):
			var lc3 := _choose_free(st, used, avoid)
			_add_light(d, lc3, 0.55, 4.5, 1, _chance(st, 0.25))
			used[lc3] = true

	# 蒸汽口：红色低强度光 + 通风口模型。共享流式器只有暖白/红两档灯色，
	# Wiki 的紫色应急灯无法还原，这里用红光近似"热管/应急"。
	if _chance(st, 0.45):
		var vc := _choose_free(st, used, avoid)
		_add_prop(d, "prop_vent", vc, _rangei(st, 0, 15))
		_add_light(d, vc, 0.65, 3.2, 1, true)
		used[vc] = true

	# 走廊杂物：不挡路的管束、风管、通风口。
	var prop_pool := ["pipes", "airduct", "prop_vent", "prop_barrel", "prop_toolbox_metal"]
	var prop_n := _rangei(st, 2, 4)
	for _i in range(prop_n):
		var pc := _choose_free(st, used, avoid)
		var pid: String = str(_pick(st, prop_pool))
		_add_prop(d, pid, pc, _rangei(st, 0, 15))
		used[pc] = true

	# 补给：18% 概率一件。
	if lms.is_empty() and _chance(st, 0.18):
		var tc := _choose_free(st, used, avoid)
		_add_loot(d, _roll_loot(def, st), tc, 1,
			_rangei(st, -350, 350), _rangei(st, -350, 350))
		used[tc] = true

	# 实体标记：管道层是危险层，标记密度高于 L0。
	if cx != 0 or cz != 0:
		if _chance(st, 0.030):
			d.entity = true
			d.entity_cell = _choose_free(st, used, avoid)

	# 天花板破口/管井。
	if _chance(st, 0.06):
		var hc := Vector2i(_rangei(st, 1, 6), _rangei(st, 1, 6))
		_add_ceil_hole(d, hc.x, hc.y)

	d.spawn_cell = Vector2i(4, 4)
	return d

static func _carve_machine_bay(d, st: Array, used: Dictionary) -> void:
	var base := _choose_free(st, used)
	var dirs: Array = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	_shuffle(st, dirs)
	for dv in dirs:
		var c1: Vector2i = base + dv
		var c2: Vector2i = base + dv * 2
		if c1.x < 1 or c1.y < 1 or c1.x > 6 or c1.y > 6:
			continue
		if c2.x < 1 or c2.y < 1 or c2.x > 6 or c2.y > 6:
			continue
		_open_cell(d, c1)
		_open_cell(d, c2)
		if dv.x != 0:
			_cut(d, base.x, base.y, c1.x, c1.y)
			_cut(d, c1.x, c1.y, c2.x, c2.y)
		else:
			_cut(d, base.x, base.y, c1.x, c1.y)
			_cut(d, c1.x, c1.y, c2.x, c2.y)
		used[c1] = true
		used[c2] = true
		var ids := ["pipes", "prop_barrel", "prop_pallet", "prop_airduct",
			"prop_toolbox_metal", "prop_hand_truck"]
		_add_prop(d, str(ids[_rnd(st) % ids.size()]), c1, _rangei(st, 0, 15))
		if _chance(st, 0.55):
			_add_prop(d, str(ids[_rnd(st) % ids.size()]), c2, _rangei(st, 0, 15))
		if _chance(st, 0.40):
			_add_light(d, c2, 0.70, 3.4, 1, true)
		return

static func _place_pipe_doors(d, st: Array, used: Dictionary) -> void:
	var cand_h: Array = []
	for z in range(1, Grid.CHUNK_CELLS):
		for x in range(Grid.CHUNK_CELLS):
			if d.has_wall_h(x, z) and d.door_h(x, z) == 0:
				cand_h.append(Vector2i(x, z))
	var cand_v: Array = []
	for x in range(1, Grid.CHUNK_CELLS):
		for z in range(Grid.CHUNK_CELLS):
			if d.has_wall_v(x, z) and d.door_v(x, z) == 0:
				cand_v.append(Vector2i(x, z))
	var n := _rangei(st, 2, 3)
	for _i in range(n):
		if cand_h.is_empty() and cand_v.is_empty():
			break
		var use_h := not cand_h.is_empty() and (cand_v.is_empty() or (_rnd(st) & 1) == 0)
		var arr: Array = cand_h if use_h else cand_v
		var k := _rnd(st) % arr.size()
		var e: Vector2i = arr[k]
		arr.remove_at(k)
		# 墙保持实心：门只是视觉与碰撞上的开口，数据洪泛仍按墙处理。
		# 这样房间的四条数据通路不会被额外的门打乱。
		if use_h:
			d.set_door_h(e.x, e.y, 1)
		else:
			d.set_door_v(e.x, e.y, 1)
		if _chance(st, 0.30):
			var c := Vector2i(e.x, clampi(e.y + (1 if _rnd(st) & 1 else -1), 0, 7))
			used[c] = true

static func _mark_bay_pipes(d, lm: Dictionary, st: Array, used: Dictionary,
		def: Dictionary) -> void:
	var kind := str(lm["type"])
	var cell: Vector2i = lm["cell"]
	var x0 := clampi(cell.x - 1, 1, 5)
	var z0 := clampi(cell.y - 1, 1, 5)
	var r := Rect2i(x0, z0, 2, 2)
	_carve_rect(d, r)
	# 从湾中心接一条短通道到最近的走廊。
	var center := Vector2i(x0, z0)
	_carve_path(d, center, Vector2i(4, 4), st)
	lm["cell"] = center
	d.landmarks.append(lm)
	for z in range(z0, z0 + 2):
		for x in range(x0, x0 + 2):
			used[Vector2i(x, z)] = true
	match kind:
		"supply":
			_add_loot(d, _roll_loot(def, st), Vector2i(x0, z0), 1,
				_rangei(st, -300, 300), _rangei(st, -300, 300))
			_add_loot(d, _roll_loot(def, st), Vector2i(x0 + 1, z0 + 1), 1,
				_rangei(st, -300, 300), _rangei(st, -300, 300))
			_add_prop(d, "prop_barrel", Vector2i(x0 + 1, z0), _rangei(st, 0, 15))
			_add_prop(d, "prop_crate_wood", Vector2i(x0, z0 + 1), _rangei(st, 0, 15))
			_add_light(d, center, 1.8, 7.0, 0, false)
		"meg_outpost":
			d.crafting = true
			d.crafting_cell = center
			_add_loot(d, _roll_loot(def, st), Vector2i(x0 + 1, z0), 1,
				_rangei(st, -300, 300), _rangei(st, -300, 300))
			_add_prop(d, "prop_toolbox_metal", Vector2i(x0, z0 + 1), _rangei(st, 0, 15))
			_add_light(d, center, 2.0, 8.0, 0, false)
		"anomaly":
			_add_pillar(d, x0, z0)
			_add_pillar(d, x0 + 1, z0 + 1)
			_add_light(d, center, 0.85, 5.0, 1, true)
			_add_prop(d, "prop_barrel", Vector2i(x0 + 1, z0), _rangei(st, 0, 15))
		_:
			_add_prop(d, "prop_barrel", Vector2i(x0, z0), _rangei(st, 0, 15))

static func _spawn_pipes(d, st: Array, used: Dictionary, avoid: Dictionary) -> void:
	d.spawn_cell = Vector2i(4, 4)
	for z in range(3, 5):
		for x in range(3, 5):
			_open_cell(d, Vector2i(x, z))
			used[Vector2i(x, z)] = true
	d.set_wall_v(4, 3, false)
	d.set_wall_v(4, 4, false)
	d.set_wall_h(3, 4, false)
	d.set_wall_h(4, 4, false)
	avoid[Vector2i(4, 4)] = true
	var spots: Array = [Vector2i(3, 4), Vector2i(4, 3), Vector2i(3, 3)]
	var ids := ["almond", "almond", "bandage"]
	for i in range(ids.size()):
		var spot: Vector2i = spots[i]
		_add_loot(d, str(ids[i]), spot, 1, _rangei(st, -260, 260), _rangei(st, -260, 260))
	_add_light(d, Vector2i(4, 4), 2.1, 8.5, 0, false)
	_add_prop(d, "prop_barrel", Vector2i(3, 3), _rangei(st, 0, 15))

# =====================================================================================
# L21 —— 四门房
# =====================================================================================

static func _build_fourdoors(def: Dictionary, seed: int, cx: int, cz: int) -> Data:
	var cell := Grid.cell_size(def)
	var height := float(def.get("wall_h", 3.0))
	var d = Data.new(cx, cz, seed, cell, height)
	d.cell_open.fill(0)
	d.walls_h.fill(1)
	d.walls_v.fill(1)
	var st: Array = [seed, cx, cz, SALT_MAZE, 0]
	var used := {}
	var avoid := {}

	# 走廊网格：局部 x=0/4、z=0/4。8 格一块正好两个周期，房间永远完整落在块内。
	for z in range(Grid.CHUNK_CELLS):
		_open_cell(d, Vector2i(0, z))
		_open_cell(d, Vector2i(4, z))
	for x in range(Grid.CHUNK_CELLS):
		_open_cell(d, Vector2i(x, 0))
		_open_cell(d, Vector2i(x, 4))
	for z in range(1, Grid.CHUNK_CELLS):
		d.set_wall_h(0, z, false)
		d.set_wall_h(4, z, false)
	for x in range(1, Grid.CHUNK_CELLS):
		d.set_wall_v(x, 0, false)
		d.set_wall_v(x, 4, false)

	# 四个 3×3 房间，每个四条边各一个拱门。
	for z0 in [1, 5]:
		for x0 in [1, 5]:
			_carve_four_room(d, x0, z0, st)
			for z in range(z0, z0 + 3):
				for x in range(x0, x0 + 3):
					used[Vector2i(x, z)] = true

	# 边界门洞：固定 0/4。两侧同一组规范坐标，答案一致。
	var gates := _gates_lattice()
	_apply_gates(d, gates)
	for side in range(4):
		for idx in gates[side]:
			avoid[Grid.gate_cell(side, idx)] = true

	# 编号门：走廊侧墙上的重复门。墙保持实心，门只是视觉开口；
	# 房间的四条数据通路已经由拱门保证，不会被这些门打乱。
	for z0 in [1, 5]:
		for x0 in [1, 5]:
			_place_numbered_doors(d, x0, z0, st)

	# 中央广场：出生块把四个房间的内角并进 3×3 小广场，摆桌椅、指示牌和顶灯。
	if cx == 0 and cz == 0:
		_spawn_fourdoors(d, st, used, avoid)

	# 灯：走廊交点与中点，2~4 盏。
	var light_spots: Array = [
		Vector2i(0, 0), Vector2i(4, 0), Vector2i(0, 4), Vector2i(4, 4),
		Vector2i(2, 0), Vector2i(6, 0), Vector2i(0, 2), Vector2i(0, 6),
	]
	_shuffle(st, light_spots)
	var light_n := _rangei(st, 2, 4)
	for i in range(light_n):
		var lc: Vector2i = light_spots[i]
		if used.has(lc) and not (cx == 0 and cz == 0):
			continue
		_add_light(d, lc, 2.0 + 0.6 * _randf(st), 9.0 + 2.0 * _randf(st),
			0, _chance(st, 0.15))
		used[lc] = true

	# 走廊杂物：椅子、长椅、木箱、落地灯。Wiki 说大厅里散落随机物件。
	var prop_pool := ["prop_chair_school", "prop_bench_wood", "prop_crate_wood",
		"prop_floor_lamp", "prop_whiteboard", "prop_table_wood"]
	var prop_n := _rangei(st, 0, 3)
	for _i in range(prop_n):
		var pc := _choose_free(st, used, avoid)
		var pid: String = str(_pick(st, prop_pool))
		_add_prop(d, pid, pc, _rangei(st, 0, 15))
		used[pc] = true

	# 补给：Wiki 明确列出杏仁水、层钥匙、火盐。def.loot 里有什么就用什么。
	var loot_n := _rangei(st, 1, 3)
	for _i in range(loot_n):
		var tc := _choose_free(st, used, avoid)
		_add_loot(d, _roll_loot(def, st), tc, 1,
			_rangei(st, -380, 380), _rangei(st, -380, 380))
		used[tc] = true

	# 实体：Wiki 说走廊里 Clicker 常见，项目没有 Clicker 实现，暂不生成。
	d.entity = false

	# 吊顶偶尔缺一块，打破规则的网格感。
	if _chance(st, 0.03):
		var hc := Vector2i(_rangei(st, 1, 6), _rangei(st, 1, 6))
		_add_ceil_hole(d, hc.x, hc.y)

	d.spawn_cell = Vector2i(4, 4)
	return d

static func _carve_four_room(d, x0: int, z0: int, st: Array) -> void:
	for z in range(z0, z0 + 3):
		for x in range(x0, x0 + 3):
			_open_cell(d, Vector2i(x, z))
	for z in range(z0 + 1, z0 + 3):
		for x in range(x0, x0 + 3):
			d.set_wall_h(x, z, false)
	for x in range(x0 + 1, x0 + 3):
		for z in range(z0, z0 + 3):
			d.set_wall_v(x, z, false)
	# 四条边的中点开拱门。拱门结构由流式器渲染，带门框。
	_add_arch(d, 0, x0 + 1, z0)
	_add_arch(d, 0, x0 + 1, z0 + 3)
	_add_arch(d, 1, x0, z0 + 1)
	_add_arch(d, 1, x0 + 3, z0 + 1)

static func _place_numbered_doors(d, x0: int, z0: int, st: Array) -> void:
	var cands: Array = []
	# 北墙/南墙：排除中点拱门。
	for x in range(x0, x0 + 3):
		if x == x0 + 1:
			continue
		if d.has_wall_h(x, z0) and d.door_h(x, z0) == 0:
			cands.append({"axis": 0, "x": x, "z": z0})
		if z0 + 3 < Grid.CHUNK_CELLS and d.has_wall_h(x, z0 + 3) and d.door_h(x, z0 + 3) == 0:
			cands.append({"axis": 0, "x": x, "z": z0 + 3})
	# 西墙/东墙。
	for z in range(z0, z0 + 3):
		if z == z0 + 1:
			continue
		if d.has_wall_v(x0, z) and d.door_v(x0, z) == 0:
			cands.append({"axis": 1, "x": x0, "z": z})
		if x0 + 3 < Grid.CHUNK_CELLS and d.has_wall_v(x0 + 3, z) and d.door_v(x0 + 3, z) == 0:
			cands.append({"axis": 1, "x": x0 + 3, "z": z})
	_shuffle(st, cands)
	var n := mini(cands.size(), _rangei(st, 2, 4))
	for i in range(n):
		var c: Dictionary = cands[i]
		if int(c["axis"]) == 0:
			d.set_door_h(int(c["x"]), int(c["z"]), 1)
		else:
			d.set_door_v(int(c["x"]), int(c["z"]), 1)

static func _spawn_fourdoors(d, st: Array, used: Dictionary, avoid: Dictionary) -> void:
	# 中心 3×3 并成广场：拆掉 (3..5, 3..5) 的内部墙。
	for z in range(3, 6):
		for x in range(3, 6):
			_open_cell(d, Vector2i(x, z))
	for z in range(4, 6):
		for x in range(3, 6):
			d.set_wall_h(x, z, false)
	for x in range(4, 6):
		for z in range(3, 6):
			d.set_wall_v(x, z, false)
	for z in range(3, 6):
		for x in range(3, 6):
			used[Vector2i(x, z)] = true
	avoid[Vector2i(4, 4)] = true
	# Wiki：中央小广场有椅子与桌子。桌子放在 (4,5)，把出生格 (4,4) 留空。
	_add_prop(d, "prop_table_wood", Vector2i(4, 5), 0)
	_add_prop(d, "prop_chair_school", Vector2i(3, 5), 4)
	_add_prop(d, "prop_chair_school", Vector2i(5, 5), 12)
	_add_prop(d, "prop_whiteboard", Vector2i(4, 3), 0)
	_add_prop(d, "prop_bench_wood", Vector2i(3, 3), 0)
	_add_light(d, Vector2i(4, 4), 2.6, 12.0, 0, false)
	_add_loot(d, "water_bottle", Vector2i(3, 4), 1, 0, 0)
	_add_loot(d, "ration", Vector2i(5, 4), 1, 0, 0)

# =====================================================================================
# L6 —— 熄灯层
# =====================================================================================

static func _build_lightsout(def: Dictionary, seed: int, cx: int, cz: int) -> Data:
	var cell := Grid.cell_size(def)
	var height := float(def.get("wall_h", 2.35))
	var d = Data.new(cx, cz, seed, cell, height)
	d.cell_open.fill(0)
	d.walls_h.fill(1)
	d.walls_v.fill(1)
	var st: Array = [seed, cx, cz, SALT_MAZE, 0]
	var used := {}
	var avoid := {}

	var vx2 := _second_lane(seed, cx, 0, SALT_VX)
	var hz2 := _second_lane(seed, 0, cz, SALT_HZ)

	# 两条贯通南北的长廊 + 两条贯通东西的长廊。x=4 / z=4 永远存在，
	# 因此每块的 (4,4) 都是交点，出生点与接缝探针都能落在这里。
	_carve_vertical(d, 4)
	_carve_vertical(d, vx2)
	_carve_horizontal(d, 4)
	_carve_horizontal(d, hz2)

	var gates := _gates_lanes(seed, cx, cz)
	_apply_gates(d, gates)
	for side in range(4):
		for idx in gates[side]:
			avoid[Grid.gate_cell(side, idx)] = true

	# 少量短支路：Wiki 的"极少分叉"靠 2~4 条 1~2 格死路体现。
	_carve_stub(d, st, true, 4)
	_carve_stub(d, st, true, vx2)
	_carve_stub(d, st, false, 4)
	_carve_stub(d, st, false, hz2)

	# 档案龛：走廊侧墙里 0~2 个一格深的储物间。三面仍是墙，只朝走廊开一个口，
	# 因此不会新增通路。Wiki 把这层描述成被黑暗吞没的档案库，龛用来放档案柜。
	_carve_nooks(d, st, used)

	# 侧门：走廊墙上的金属门（视觉上用共享门扇，材质由流式器决定）。
	_place_l6_doors(d, st, used)

	# 应急灯：约 1/16 块一盏，避开出生 3×3。红光，低能量，短射程。
	# Wiki 说光源全部失效；用户要求保留手电与少量应急灯，这里按用户规格实现。
	var far_from_spawn := absi(cx) > 1 or absi(cz) > 1
	if far_from_spawn and int(Grid.hash_u32(seed, cx, cz, SALT_EMERGENCY) % 16) == 0:
		var cells := _open_cells(d)
		var lc := _pick_open(st, cells, used, avoid)
		_add_light(d, lc, 0.55, 4.5, 1, false)
		used[lc] = true

	# 环境道具：地上的电缆、墙脚的通风口。L6 没有可拾取物。
	if _chance(st, 0.45):
		var cells2 := _open_cells(d)
		var pc := _pick_open(st, cells2, used, avoid)
		_add_prop(d, "blend_cables", pc, _rangei(st, 0, 15))
		used[pc] = true
	if _chance(st, 0.30):
		var cells3 := _open_cells(d)
		var pc2 := _pick_open(st, cells3, used, avoid)
		_add_prop(d, "prop_vent", pc2, _rangei(st, 0, 15))
		used[pc2] = true

	# 出生块：电缆横在脚边，附近一只通风口，没有灯。
	if cx == 0 and cz == 0:
		d.spawn_cell = Vector2i(4, 4)
		_add_prop(d, "blend_cables", Vector2i(4, 5), 8)
		_add_prop(d, "prop_vent", Vector2i(5, 4), 0)
		used[Vector2i(4, 5)] = true
		used[Vector2i(5, 4)] = true
		avoid[Vector2i(4, 4)] = true

	# L6 无实体、无补给。Wiki："no entities have been found"；def.loot 为空。
	d.entity = false
	d.spawn_cell = Vector2i(4, 4)
	return d

static func _carve_vertical(d, x: int) -> void:
	for z in range(Grid.CHUNK_CELLS):
		_open_cell(d, Vector2i(x, z))
	for z in range(1, Grid.CHUNK_CELLS):
		d.set_wall_h(x, z, false)

static func _carve_horizontal(d, z: int) -> void:
	for x in range(Grid.CHUNK_CELLS):
		_open_cell(d, Vector2i(x, z))
	for x in range(1, Grid.CHUNK_CELLS):
		d.set_wall_v(x, z, false)

static func _carve_stub(d, st: Array, vertical_lane: bool, lane: int) -> void:
	if not _chance(st, 0.55):
		return
	if vertical_lane:
		var z := _rangei(st, 1, 6)
		if z == 4:
			return
		var dir := 1 if (_rnd(st) & 1) == 0 else -1
		var x1 := lane + dir
		var x2 := lane + dir * 2
		if x1 < 1 or x1 > 6:
			return
		_open_cell(d, Vector2i(x1, z))
		_cut(d, lane, z, x1, z)
		if x2 >= 1 and x2 <= 6 and _chance(st, 0.55):
			_open_cell(d, Vector2i(x2, z))
			_cut(d, x1, z, x2, z)
	else:
		var x := _rangei(st, 1, 6)
		if x == 4:
			return
		var dir2 := 1 if (_rnd(st) & 1) == 0 else -1
		var z1 := lane + dir2
		var z2 := lane + dir2 * 2
		if z1 < 1 or z1 > 6:
			return
		_open_cell(d, Vector2i(x, z1))
		_cut(d, x, lane, x, z1)
		if z2 >= 1 and z2 <= 6 and _chance(st, 0.55):
			_open_cell(d, Vector2i(x, z2))
			_cut(d, x, z1, x, z2)

## 一格深的死巷储物龛。只接受"恰好贴着一条开放走廊、其余三面是墙"的实心格，
## 挖开后仍然只有一个出入口。位置与数量都由块哈希决定，用来给 L6 的布局加变化。
static func _carve_nooks(d, st: Array, used: Dictionary) -> void:
	var n := _rangei(st, 1, 2)
	for _i in range(n):
		var cands: Array = []
		for z in range(1, Grid.CHUNK_CELLS - 1):
			for x in range(1, Grid.CHUNK_CELLS - 1):
				if d.cell_open[z * Grid.CHUNK_CELLS + x] != 0:
					continue
				var open_n := 0
				var open_dir := -1
				for k in range(4):
					var nb: Vector2i = Vector2i(x, z) + DIRS[k]
					if nb.x < 0 or nb.y < 0 or nb.x >= Grid.CHUNK_CELLS or nb.y >= Grid.CHUNK_CELLS:
						continue
					if d.cell_open[nb.y * Grid.CHUNK_CELLS + nb.x] != 0:
						open_n += 1
						open_dir = k
				if open_n != 1:
					continue
				cands.append({"x": x, "z": z, "dir": open_dir})
		if cands.is_empty():
			break
		var c: Dictionary = cands[_rnd(st) % cands.size()]
		var cell := Vector2i(int(c["x"]), int(c["z"]))
		_open_cell(d, cell)
		var dv: Vector2i = DIRS[int(c["dir"])]
		if dv.x != 0:
			var vx := cell.x + 1 if dv.x > 0 else cell.x
			d.set_wall_v(vx, cell.y, false)
			_add_arch(d, 1, vx, cell.y)
		else:
			var hz := cell.y + 1 if dv.y > 0 else cell.y
			d.set_wall_h(cell.x, hz, false)
			_add_arch(d, 0, cell.x, hz)
		used[cell] = true
		# 龛里放不下大件，只给档案柜/电缆，偶尔塌一小块吊顶。
		if _chance(st, 0.55):
			_add_prop(d, "prop_cabinet" if _chance(st, 0.5) else "blend_cables",
				cell, _rangei(st, 0, 15))
		if _chance(st, 0.18):
			_add_ceil_hole(d, cell.x, cell.y)

static func _place_l6_doors(d, st: Array, used: Dictionary) -> void:
	var cand_h: Array = []
	for z in range(1, Grid.CHUNK_CELLS):
		for x in range(Grid.CHUNK_CELLS):
			if d.has_wall_h(x, z) and d.door_h(x, z) == 0:
				cand_h.append(Vector2i(x, z))
	var cand_v: Array = []
	for x in range(1, Grid.CHUNK_CELLS):
		for z in range(Grid.CHUNK_CELLS):
			if d.has_wall_v(x, z) and d.door_v(x, z) == 0:
				cand_v.append(Vector2i(x, z))
	var n := _rangei(st, 1, 3)
	for _i in range(n):
		if cand_h.is_empty() and cand_v.is_empty():
			break
		var use_h := not cand_h.is_empty() and (cand_v.is_empty() or (_rnd(st) & 1) == 0)
		var arr: Array = cand_h if use_h else cand_v
		var k := _rnd(st) % arr.size()
		var e: Vector2i = arr[k]
		arr.remove_at(k)
		if use_h:
			d.set_door_h(e.x, e.y, 1)
		else:
			d.set_door_v(e.x, e.y, 1)

static func _open_cells(d) -> Array:
	var out: Array = []
	for z in range(Grid.CHUNK_CELLS):
		for x in range(Grid.CHUNK_CELLS):
			if d.cell_open[z * Grid.CHUNK_CELLS + x] != 0:
				out.append(Vector2i(x, z))
	return out

# =====================================================================================
# 入口
# =====================================================================================

static func build(def: Dictionary, seed: int, cx: int, cz: int) -> Data:
	var kit := str(def.get("maze_kit", "l0b"))
	match kit:
		"pipes":
			return _build_pipes(def, seed, cx, cz)
		"fourdoors":
			return _build_fourdoors(def, seed, cx, cz)
		"lightsout":
			return _build_lightsout(def, seed, cx, cz)
		_:
			return _build_l0b(def, seed, cx, cz)

static func warmup_ids(def: Dictionary) -> Array:
	var kit := str(def.get("maze_kit", "l0b"))
	var ids: Array = []
	match kit:
		"pipes":
			ids = ["pipes", "airduct", "prop_barrel", "prop_pallet",
				"prop_toolbox_metal", "prop_hand_truck", "prop_vent",
				"prop_hydrant", "prop_crate_wood"]
		"fourdoors":
			ids = ["prop_table_wood", "prop_chair_school", "prop_bench_wood",
				"prop_whiteboard", "prop_crate_wood", "prop_floor_lamp"]
		"lightsout":
			ids = ["blend_cables", "prop_vent", "prop_barrel"]
		_:
			ids = ["prop_box_cardboard", "prop_crate_wood", "prop_pallet",
				"prop_ladder", "prop_toolbox_metal", "prop_trash_can_metal",
				"wet_floor_sign", "prop_chair_school", "prop_cabinet",
				"prop_suitcase", "prop_sink", "prop_toilet", "prop_mirror"]
	var loot: Dictionary = def.get("loot", {})
	var lk: Array = loot.keys()
	lk.sort()
	for k in lk:
		ids.append(str(k))
	var init: Dictionary = def.get("initial_loot", {})
	var ik: Array = init.keys()
	ik.sort()
	for k in ik:
		ids.append(str(k))
	var seen := {}
	var out: Array = []
	for s in ids:
		var ss := str(s)
		if ss != "" and not seen.has(ss):
			seen[ss] = true
			out.append(ss)
	return out
