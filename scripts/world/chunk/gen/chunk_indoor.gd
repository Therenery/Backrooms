extends RefCounted
## 室内分块生成器。Level 0 先用这一套。
##
## 空间模型：
##   8×8 格全部有地板，墙只长在格边上。这样地毯是一整片连续的，
##   墙把空间切成房间/走廊，符合 Wiki 的"随机分割的房间与走廊"。
##
## 生成顺序：
##   1. 全部格点开放，全部格边有墙；
##   2. 随机深度优先打通成一棵迷宫树；
##   3. 随机拆掉一部分墙形成环路，避免到处都是死路；
##   4. 挖 3~5 个矩形房间，并在房间边上留拱门；
##   5. 把四条边界的共享门洞接到中心；
##   6. 选少量墙开成门/拱门；
##   7. 放地标、灯、道具、补给。
##
## 所有随机来自 hash(seed, cx, cz, salt + 序号)。没有全局 RNG、没有时间。

const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")
const Data := preload("res://scripts/world/chunk/chunk_data.gd")
const Placer := preload("res://scripts/world/chunk/structure_placer.gd")

const SALT_MAZE := 0x1A2B3C4D
const SALT_ROOM := 0x3C6EF372
const SALT_DOOR := 0x5A17C9E3
const SALT_PROP := 0x77E1B35D
const SALT_LIGHT := 0x2C1B3C4D
const SALT_LOOT := 0x6D2B79F5
const SALT_LANDMARK := 0x4F1BBCDC

const PROP_IDS := [
	"prop_box_cardboard", "prop_trash_can_metal", "wet_floor_sign",
	"prop_crate_wood", "prop_chair_school", "prop_water_cooler",
	"prop_shelf_metal", "plant",
]
const PROP_COLLIDE := {
	"prop_shelf_metal": true,
	"prop_water_cooler": true,
}
## 办公/保洁陈设：优先放进房间里，不挤占一格雷的走廊。
## 这些 id 只在 L0 出现，由 chunk_streamer 的 L0 分支转成可互动节点。
const FIXTURE_SETS := [
	["l0_desk", "l0_office_chair"],
	["l0_cabinet"],
	["l0_ext"],
	["l0_mop"],
]
## 新陈设用到的真实模型，进场时一并预热，避免第一次走到时卡一帧。
const FIXTURE_MODEL_IDS := [
	"prop_desk_metal", "prop_office_chair", "prop_cabinet", "prop_extinguisher_kr",
]
const FIXTURE_COLLIDE := {
	"l0_desk": true,
	"l0_cabinet": true,
}

## 局部随机流。状态是 [seed, cx, cz, salt, counter]。
## 每次取数都重新做一次 hash，不保存递推状态，跨机器不会有浮点累积误差。
static func _rnd(st: Array) -> int:
	st[4] = int(st[4]) + 1
	return Grid.hash_u32(int(st[0]), int(st[1]), int(st[2]), int(st[3]) + int(st[4]) * 0x9E3779B1)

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

static func _remove_wall(d, a: Vector2i, b: Vector2i) -> void:
	if a.x == b.x:
		d.set_wall_h(a.x, maxi(a.y, b.y), false)
	elif a.y == b.y:
		d.set_wall_v(maxi(a.x, b.x), a.y, false)

## 直写 PackedByteArray 的拆墙版本，只给 _carve_path 用。
## 挖一条通道要拆十几面墙，走 set_wall_* 每面墙三次函数调用 + 两次边界判断，
## 全块十几条通道累计下来是 data 阶段可见的一块开销。
static func _cut(d, x0: int, z0: int, x1: int, z1: int) -> void:
	if x0 == x1:
		d.walls_h[maxi(z0, z1) * Grid.CHUNK_CELLS + x0] = 0
	else:
		d.walls_v[maxi(x0, x1) * Grid.CHUNK_CELLS + z0] = 0

static func _carve_path(d, from: Vector2i, to: Vector2i, st: Array) -> void:
	var cx := from.x
	var cz := from.y
	var flip := (_rnd(st) & 1) == 0
	if flip:
		while cx != to.x:
			var nx := cx + (1 if to.x > cx else -1)
			_cut(d, cx, cz, nx, cz)
			cx = nx
		while cz != to.y:
			var nz := cz + (1 if to.y > cz else -1)
			_cut(d, cx, cz, cx, nz)
			cz = nz
	else:
		while cz != to.y:
			var nz2 := cz + (1 if to.y > cz else -1)
			_cut(d, cx, cz, cx, nz2)
			cz = nz2
		while cx != to.x:
			var nx2 := cx + (1 if to.x > cx else -1)
			_cut(d, cx, cz, nx2, cz)
			cx = nx2

static func _carve_rect(d, r: Rect2i) -> void:
	for z in range(r.position.y + 1, r.position.y + r.size.y):
		for x in range(r.position.x, r.position.x + r.size.x):
			d.set_wall_h(x, z, false)
	for x in range(r.position.x + 1, r.position.x + r.size.x):
		for z in range(r.position.y, r.position.y + r.size.y):
			d.set_wall_v(x, z, false)

static func _add_arch(d, axis: int, x: int, z: int) -> void:
	if axis == 0:
		if z <= 0 or z >= Grid.CHUNK_CELLS:
			return
		if x < 0 or x >= Grid.CHUNK_CELLS:
			return
		d.set_wall_h(x, z, false)
		d.structures.append({"type": "arch", "axis": 0, "x": x, "z": z, "value": 0})
	else:
		if x <= 0 or x >= Grid.CHUNK_CELLS:
			return
		if z < 0 or z >= Grid.CHUNK_CELLS:
			return
		d.set_wall_v(x, z, false)
		d.structures.append({"type": "arch", "axis": 1, "x": x, "z": z, "value": 0})

static func _sorted_loot_keys(def: Dictionary) -> Array:
	var loot: Dictionary = def.get("loot", {})
	var keys: Array = loot.keys()
	keys.sort()
	return keys

## 这一层可能用到的所有模型 id。流式加载时第一次碰到某个模型要现场解析
## glTF（单个 30~90ms），会在走路中途造成明显卡顿。进场时先全部实例化
## 一遍再释放，把这份开销挪到读层阶段。
static func warmup_ids(def: Dictionary) -> Array:
	var seen := {}
	var out: Array = []
	for k in PROP_IDS:
		var s := str(k)
		if not seen.has(s):
			seen[s] = true
			out.append(s)
	for extra in ["prop_crate_wood", "prop_box_cardboard"]:
		if not seen.has(extra):
			seen[extra] = true
			out.append(extra)
	for extra2 in FIXTURE_MODEL_IDS:
		if not seen.has(extra2):
			seen[extra2] = true
			out.append(extra2)
	var loot: Dictionary = def.get("loot", {})
	var lk: Array = loot.keys()
	lk.sort()
	for k in lk:
		var s2 := str(k)
		if not seen.has(s2):
			seen[s2] = true
			out.append(s2)
	return out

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
	for _i in range(24):
		var c := Vector2i(_rangei(st, 0, 7), _rangei(st, 0, 7))
		if used.has(c) or avoid.has(c):
			continue
		return c
	# 退化成顺序扫描：24 次随机都撞车说明块里已经很挤了。
	for z in range(Grid.CHUNK_CELLS):
		for x in range(Grid.CHUNK_CELLS):
			var c2 := Vector2i(x, z)
			if not used.has(c2) and not avoid.has(c2):
				return c2
	return Vector2i(4, 4)

## 只在房间矩形里找空格，避免把带碰撞的办公桌摆进一格雷的走廊。
static func _choose_room_cell(st: Array, rooms: Array, used: Dictionary,
		avoid: Dictionary) -> Vector2i:
	if rooms.is_empty():
		return Vector2i(-1, -1)
	var start := _rnd(st) % rooms.size()
	for k in range(rooms.size()):
		var r: Rect2i = rooms[(start + k) % rooms.size()]
		var cells: Array = []
		for z in range(r.position.y, r.position.y + r.size.y):
			for x in range(r.position.x, r.position.x + r.size.x):
				var c := Vector2i(x, z)
				if not used.has(c) and not avoid.has(c):
					cells.append(c)
		if not cells.is_empty():
			return cells[_rnd(st) % cells.size()]
	return Vector2i(-1, -1)

## 给成组陈设（桌+椅）找一格紧邻的空位。
static func _free_neighbor(st: Array, c: Vector2i, used: Dictionary,
		avoid: Dictionary) -> Vector2i:
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var off := _rnd(st) % 4
	for k in range(4):
		var n: Vector2i = c + dirs[(off + k) % 4]
		if n.x < 0 or n.y < 0 or n.x >= Grid.CHUNK_CELLS or n.y >= Grid.CHUNK_CELLS:
			continue
		if used.has(n) or avoid.has(n):
			continue
		return n
	return Vector2i(-1, -1)

static func _add_loot(d, id: String, cell: Vector2i, count: int, ox: int, oz: int) -> void:
	if id == "":
		return
	d.loot.append({"id": id, "cell": cell, "count": count, "ox": ox, "oz": oz})

## L0 的墙面/地面细部：插座、通风口、告示牌、湿地毯、可检查的灯管。
## 只取“两侧至少有一侧开放”的内部墙，避开门洞与拱门，保证互动射线够得着。
static func _wall_candidates(d, st: Array) -> Array:
	var out: Array = []
	for z in range(1, Grid.CHUNK_CELLS):
		for x in range(Grid.CHUNK_CELLS):
			if not d.has_wall_h(x, z) or d.door_h(x, z) != 0:
				continue
			var n_open: bool = d.is_open(Vector2i(x, z - 1))
			var s_open: bool = d.is_open(Vector2i(x, z))
			if not (n_open or s_open):
				continue
			var face := 1
			if n_open and s_open:
				face = 1 if (_rnd(st) & 1) == 0 else -1
			elif n_open:
				face = -1
			out.append({"axis": 0, "x": x, "z": z, "face": face})
	for x in range(1, Grid.CHUNK_CELLS):
		for z in range(Grid.CHUNK_CELLS):
			if not d.has_wall_v(x, z) or d.door_v(x, z) != 0:
				continue
			var w_open: bool = d.is_open(Vector2i(x - 1, z))
			var e_open: bool = d.is_open(Vector2i(x, z))
			if not (w_open or e_open):
				continue
			var face2 := 1
			if w_open and e_open:
				face2 = 1 if (_rnd(st) & 1) == 0 else -1
			elif w_open:
				face2 = -1
			out.append({"axis": 1, "x": x, "z": z, "face": face2})
	return out

static func _take_wall(cands: Array, st: Array):
	if cands.is_empty():
		return null
	var i := _rnd(st) % cands.size()
	var c = cands[i]
	cands.remove_at(i)
	return c

static func _add_wall_detail(d, kind: String, cands: Array, st: Array) -> bool:
	var c = _take_wall(cands, st)
	if c == null:
		return false
	d.structures.append({
		"type": kind, "axis": int(c["axis"]), "x": int(c["x"]),
		"z": int(c["z"]), "value": int(c["face"]),
	})
	return true

static func _add_light(d, cell: Vector2i, st: Array, color_id: int = 0) -> void:
	d.lights.append({
		"cell": cell,
		"energy": 1.45 + 0.30 * _randf(st),
		"range": 9.5 + 2.5 * _randf(st),
		"color": color_id,
		"flicker": _randf(st) < 0.12,
	})

static func _mark_landmark_room(d, lm: Dictionary, st: Array, used: Dictionary, def: Dictionary) -> void:
	var cell: Vector2i = lm["cell"]
	var kind := str(lm["type"])
	var x0 := clampi(cell.x - 1, 1, 5)
	var z0 := clampi(cell.y - 1, 1, 5)
	var r := Rect2i(x0, z0, 3, 3)
	_carve_rect(d, r)
	# 房间入口：挑一条不在块边界上的边，拆墙并加拱门框。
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
	# 中心灯
	var center := Vector2i(x0 + 1, z0 + 1)
	_add_light(d, center, st, 1 if kind == "anomaly" else 0)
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
			d.props.append({"id": "prop_crate_wood", "cell": Vector2i(x0, z0), "yaw": _rangei(st, 0, 15), "collide": true})
			d.props.append({"id": "prop_box_cardboard", "cell": Vector2i(x0 + 2, z0 + 2), "yaw": _rangei(st, 0, 15), "collide": false})
		"meg_outpost":
			d.crafting = true
			d.crafting_cell = center
			for i in range(2):
				var c2 := Vector2i(x0 + (i * 2), z0 + 1)
				_add_loot(d, _roll_loot(def, st), c2, 1,
					_rangei(st, -300, 300), _rangei(st, -300, 300))
			d.props.append({"id": "prop_crate_wood", "cell": Vector2i(x0, z0 + 2), "yaw": _rangei(st, 0, 15), "collide": true})
		"anomaly":
			d.props.append({"id": "prop_box_cardboard", "cell": Vector2i(x0 + 2, z0), "yaw": _rangei(st, 0, 15), "collide": false})
			d.structures.append({"type": "pillar", "axis": 0, "x": x0, "z": z0, "value": 0})
			d.structures.append({"type": "pillar", "axis": 0, "x": x0 + 2, "z": z0 + 2, "value": 0})
		"tear_nest":
			d.props.append({"id": "prop_box_cardboard", "cell": Vector2i(x0 + 1, z0), "yaw": _rangei(st, 0, 15), "collide": false})

static func build(def: Dictionary, seed: int, cx: int, cz: int) -> Data:
	var cell := Grid.cell_size(def)
	var height := float(def.get("wall_h", 3.1))
	var d = Data.new(cx, cz, seed, cell, height)
	d.cell_open.fill(1)
	d.walls_h.fill(1)
	d.walls_v.fill(1)
	var st: Array = [seed, cx, cz, SALT_MAZE, 0]
	var used: Dictionary = {}
	var avoid := {}

	# 1) 共享边界门洞。先打开边界，再在最后把门洞接到中心。
	var gates := {}
	gates[Grid.SIDE_N] = Grid.edge_gates(seed, 1, cx, cz - 1)
	gates[Grid.SIDE_E] = Grid.edge_gates(seed, 0, cx, cz)
	gates[Grid.SIDE_S] = Grid.edge_gates(seed, 1, cx, cz)
	gates[Grid.SIDE_W] = Grid.edge_gates(seed, 0, cx - 1, cz)
	for side in range(4):
		d.boundary_gates[side] = gates[side]
		for idx in gates[side]:
			d.open_gate(side, idx)
			var gc := Grid.gate_cell(side, idx)
			used[gc] = true
			avoid[gc] = true

	# 2) 随机深度优先迷宫。
	#    每个格点只做一次 hash（随机起点方向），不在循环里反复分配临时数组，
	#    这是 data 阶段的主要开销来源。
	var visited := PackedByteArray()
	visited.resize(Grid.CHUNK_CELLS * Grid.CHUNK_CELLS)
	visited.fill(0)
	var stack: Array[Vector2i] = []
	var start := Vector2i(4, 4)
	visited[start.y * Grid.CHUNK_CELLS + start.x] = 1
	stack.append(start)
	var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	while not stack.is_empty():
		var cur: Vector2i = stack[stack.size() - 1]
		# 先把 4 个候选塞进局部变量，避免每个格点都 new 一个 Array。
		# 只有真的存在候选时才取一次 hash —— 回溯阶段不再消耗随机数。
		var c0 := Vector2i(-1, -1)
		var c1 := c0
		var c2 := c0
		var c3 := c0
		var n := 0
		for k in range(4):
			var dv: Vector2i = dirs[k]
			var nb: Vector2i = cur + dv
			if nb.x < 0 or nb.y < 0 or nb.x >= Grid.CHUNK_CELLS or nb.y >= Grid.CHUNK_CELLS:
				continue
			if visited[nb.y * Grid.CHUNK_CELLS + nb.x] != 0:
				continue
			match n:
				0: c0 = nb
				1: c1 = nb
				2: c2 = nb
				_: c3 = nb
			n += 1
		if n == 0:
			stack.pop_back()
			continue
		var pick_i := _rnd(st) % n
		var pick := c0
		if pick_i == 1:
			pick = c1
		elif pick_i == 2:
			pick = c2
		elif pick_i == 3:
			pick = c3
		_remove_wall(d, cur, pick)
		visited[pick.y * Grid.CHUNK_CELLS + pick.x] = 1
		stack.append(pick)

	# 3) 拆掉一部分墙形成环路。拆多少由层定义的 density 决定：
	#    L0 是 0.40，比纯迷宫开阔得多，也符合 Wiki 里"房间与走廊交错"的描述。
	#    墙少了顺带把每块的碰撞体数量压下来（构建耗时的大头）。
	#    一行（或一列）只取一次 hash，用 4 bit / 边 的精度决定拆不拆，
	#    比"每条边各取一次 hash"少 6 倍的哈希调用。4 bit 的分辨率
	#    对 0.40 这种概率完全够用（16 档里的 6 档）。
	var loop_pct := clampf(float(def.get("density", 0.40)), 0.0, 0.85)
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

	# 4) 房间。每个房间挖空内部，再留一条拱门入口。
	var rooms: Array = []
	var room_n := _rangei(st, 3, 5)
	for _i in range(room_n):
		var w := _rangei(st, 2, 3)
		var h := _rangei(st, 2, 3)
		var x0 := _rangei(st, 0, Grid.CHUNK_CELLS - w)
		var z0 := _rangei(st, 0, Grid.CHUNK_CELLS - h)
		var r := Rect2i(x0, z0, w, h)
		rooms.append(r)
		_carve_rect(d, r)
		# 入口拱门。边界上的边不选。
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
		# 大房间加一根柱子，制造遮挡与纵深。
		if w >= 3 and h >= 3 and _randf(st) < 0.55:
			var px := x0 + 1 + _rangei(st, 0, w - 3)
			var pz := z0 + 1 + _rangei(st, 0, h - 3)
			d.structures.append({"type": "pillar", "axis": 0, "x": px, "z": pz, "value": 0})

	# 5) 把边界门洞接到中心。门洞格本身已经开放，路径上的墙全部拆掉。
	for side in range(4):
		for idx in gates[side]:
			var gate := Grid.gate_cell(side, idx)
			_carve_path(d, gate, Vector2i(4, 4), st)

	# 6) 选几面墙开成门或拱门。只选内部边，且两侧都开放。
	#    先把所有"两侧都开放、且还没开门"的内部墙收进候选表，再随机抽。
	#    原来逐条边掷 8% 的骰子，既浪费哈希又常常一个门都开不出来
	#    （实测平均只有 1.1 个门），走廊看起来全是敞口。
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
	var door_budget := _rangei(st, 2, 5)
	for _i in range(door_budget):
		if cand_h.is_empty() and cand_v.is_empty():
			break
		var use_h := not cand_h.is_empty() and (cand_v.is_empty() or (_rnd(st) & 1) == 0)
		var arr: Array = cand_h if use_h else cand_v
		var k := _rnd(st) % arr.size()
		var e: Vector2i = arr[k]
		arr.remove_at(k)
		var style := 2 if _randf(st) < 0.30 else 1
		if use_h:
			d.set_door_h(e.x, e.y, style)
		else:
			d.set_door_v(e.x, e.y, style)

	# 7) 地标。地标房间会覆盖局部布局，放在门之后再处理，避免门被房间吞掉。
	var lms := Placer.landmarks_in_chunk(def, seed, cx, cz)
	for lm in lms:
		var lcell: Vector2i = lm["cell"]
		if used.has(lcell):
			lcell = Vector2i(clampi(lcell.x + 1, 1, 6), clampi(lcell.y + 1, 1, 6))
		lm["cell"] = lcell
		d.landmarks.append(lm)
		_mark_landmark_room(d, lm, st, used, def)

	# 8) 出生点：块 (0,0) 的中心格必须开阔、无墙、无道具。
	if cx == 0 and cz == 0:
		d.spawn_cell = Vector2i(4, 4)
		for z in range(3, 6):
			for x in range(3, 6):
				if x > 3:
					d.set_wall_v(x, z, false)
				if z > 3:
					d.set_wall_h(x, z, false)
		# 出生小房间必须至少有两个出口，不能把玩家关在 3×3 盒子里。
		d.set_wall_v(6, 4, false)
		d.set_wall_h(4, 6, false)
		used[Vector2i(6, 4)] = true
		used[Vector2i(4, 6)] = true
		for z in range(3, 6):
			for x in range(3, 6):
				used[Vector2i(x, z)] = true
		avoid[Vector2i(4, 4)] = true
		# 新手补给：贴着出生点放，保证第一分钟能拿到杏仁水。
		var init: Dictionary = def.get("initial_loot", {})
		if init is Dictionary:
			var keys: Array = init.keys()
			keys.sort()
			var k := 0
			var spots: Array = [
				Vector2i(4, 5), Vector2i(5, 5), Vector2i(3, 4),
				Vector2i(4, 3), Vector2i(3, 5), Vector2i(5, 3),
				Vector2i(3, 3), Vector2i(6, 4),
			]
			for id in keys:
				var n := int(init[id])
				for _j in range(n):
					var spot: Vector2i = spots[k % spots.size()]
					k += 1
					_add_loot(d, str(id), spot, 1, _rangei(st, -280, 280), _rangei(st, -280, 280))
			d.crafting = true
			d.crafting_cell = Vector2i(5, 4)
	# 其他块：低概率合成台，保证走远之后也能做东西。
	elif _randf(st) < 0.04:
		var cc := _choose_free(st, used, avoid)
		d.crafting = true
		d.crafting_cell = cc
		used[cc] = true

	# 9) 灯。地标房间已经放了灯，这里补足普通照明。
	var light_n := _rangei(st, 3, 5)
	for _i in range(light_n):
		var lc := _choose_free(st, used, avoid)
		_add_light(d, lc, st, 0)
		used[lc] = true

	# 10) 道具。
	var prop_n := _rangei(st, 0, 2)
	for _i in range(prop_n):
		var pc := _choose_free(st, used, avoid)
		var pid: String = str(_pick(st, PROP_IDS))
		d.props.append({
			"id": pid,
			"cell": pc,
			"yaw": _rangei(st, 0, 15),
			"collide": bool(PROP_COLLIDE.get(pid, false)),
		})
		used[pc] = true

	# 10.5) 办公/保洁陈设。L0 是废弃办公空间，桌柜、饮水机、灭火器和
	# 拖把桶是这一层最自然的互动点；优先放进房间里，别堵住走廊。
	# 普通块 1~2 组，和原有道具、补给一起把每块互动密度提到 L1 的量级。
	var fixture_groups := 1
	if _randf(st) < 0.45:
		fixture_groups = 2
	for _i in range(fixture_groups):
		var fc := _choose_room_cell(st, rooms, used, avoid)
		if fc.x < 0:
			fc = _choose_free(st, used, avoid)
		var set_ids: Array = _pick(st, FIXTURE_SETS)
		for j in range(set_ids.size()):
			var fcell := fc if j == 0 else _free_neighbor(st, fc, used, avoid)
			if fcell.x < 0:
				continue
			var fid := str(set_ids[j])
			d.props.append({
				"id": fid,
				"cell": fcell,
				"yaw": _rangei(st, 0, 15),
				"collide": bool(FIXTURE_COLLIDE.get(fid, false)),
			})
			used[fcell] = true

	# 10.8) 原页里反复出现的细部：插座、通风口、告示牌、湿地毯，
	#       以及一盏可以走近查看的荧光灯。它们不改变空间与连通性，
	#       只把“废弃办公后场”的生活痕迹铺到每一块，避免走廊只有墙和灯。
	var wall_cands := _wall_candidates(d, st)
	_add_wall_detail(d, "l0_socket" if (_rnd(st) & 1) == 0 else "l0_vent", wall_cands, st)
	if _randf(st) < 0.35:
		_add_wall_detail(d, "l0_vent" if (_rnd(st) & 1) == 0 else "l0_socket", wall_cands, st)
	if _randf(st) < 0.45:
		_add_wall_detail(d, "l0_sign", wall_cands, st)
	if not d.lights.is_empty():
		var lamp_cell: Vector2i = d.lights[0]["cell"]
		d.structures.append({
			"type": "l0_lamp", "axis": 0, "x": lamp_cell.x, "z": lamp_cell.y, "value": 0,
		})
	if _randf(st) < 0.60:
		var wet_cell := _choose_free(st, used, avoid)
		d.structures.append({
			"type": "l0_carpet", "axis": 0, "x": wet_cell.x, "z": wet_cell.y, "value": 0,
		})
		used[wet_cell] = true

	# 11) 普通块的低概率补给。地标块已经给了更多。
	if lms.is_empty() and _randf(st) < 0.20:
		var tc := _choose_free(st, used, avoid)
		_add_loot(d, _roll_loot(def, st), tc, 1,
			_rangei(st, -350, 350), _rangei(st, -350, 350))
		used[tc] = true

	# 12) 稀有实体标记。流式加载时如果玩家离得远才真正生成。
	if cx != 0 or cz != 0:
		if _randf(st) < 0.002:
			d.entity = true
			d.entity_cell = _choose_free(st, used, avoid)

	# 13) 稀有天花板破洞（纯视觉，不参与碰撞）。
	if _randf(st) < 0.04:
		var hc := Vector2i(_rangei(st, 1, 6), _rangei(st, 1, 6))
		d.structures.append({"type": "ceil_hole", "axis": 0, "x": hc.x, "z": hc.y, "value": 0})

	d.spawn_cell = Vector2i(4, 4) if (cx == 0 and cz == 0) else d.spawn_cell
	return d
