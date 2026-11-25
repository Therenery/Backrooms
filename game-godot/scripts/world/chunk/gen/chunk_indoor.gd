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
	# 保洁/后勤：漂白水瓶和锈铁罐是 L0 走廊里最常见的“人走过留下的垃圾”。
	"prop_bleach", "prop_can_rusted",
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
	["pp_locker_metal"],
	["l0_ext"],
	["l0_mop"],
]
## 新陈设用到的真实模型，进场时一并预热，避免第一次走到时卡一帧。
const FIXTURE_MODEL_IDS := [
	"prop_desk_metal", "prop_office_chair", "prop_cabinet", "prop_extinguisher_kr",
	"pp_locker_metal",
]
const FIXTURE_COLLIDE := {
	"l0_desk": true,
	"l0_cabinet": true,
	"pp_locker_metal": true,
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

## 靠墙摆放的道具：柜子、货架、桌子、饮水机这类东西的背面就是墙。
## 全部摆在格中心会像展厅陈列，全部随机朝向会背对墙或斜插在走廊里。
const WALL_ITEMS := {
	"prop_shelf_metal": true, "l0_cabinet": true, "l0_desk": true,
	"pp_locker_metal": true,
	"prop_water_cooler": true, "prop_trash_can_metal": true, "plant": true,
	"l1_locker": true, "l1_shelf": true, "l1_bed": true, "l1_table": true,
}

## 找这一格哪条边有实墙，返回 [{off, yaw}]：off 是相对格中心的偏移，
## yaw 是 0~15 档的朝向，取"背面贴墙、正面朝房间"。
## 四面都通（十字路口中间）时返回空数组，由调用方决定怎么办。
static func _wall_spots(d, c: Vector2i, cell: float) -> Array:
	var push := cell * 0.39
	var out: Array = []
	# has_wall_h(x, z) 是沿 x 的墙，位于 z 格线上；has_wall_v 同理沿 z。
	# 门洞在数据层仍然是 walls_* = 1，洞本身记在 doors_* 里。不排除的话
	# 柜子会被推进门框正中间——背后是空的，看起来像立在走廊当中，
	# 而且刚好把门堵死。只有 doors_* 为 0 的整段墙才算靠墙位。
	if d.has_wall_h(c.x, c.y) and d.door_h(c.x, c.y) == 0:
		out.append({"off": Vector3(0, 0, -push), "yaw": 8})     # 北墙，正面朝南
	if d.has_wall_h(c.x, c.y + 1) and d.door_h(c.x, c.y + 1) == 0:
		out.append({"off": Vector3(0, 0, push), "yaw": 0})      # 南墙，正面朝北
	if d.has_wall_v(c.x, c.y) and d.door_v(c.x, c.y) == 0:
		out.append({"off": Vector3(-push, 0, 0), "yaw": 12})    # 西墙，正面朝东
	if d.has_wall_v(c.x + 1, c.y) and d.door_v(c.x + 1, c.y) == 0:
		out.append({"off": Vector3(push, 0, 0), "yaw": 4})      # 东墙，正面朝西
	return out

static func _add_loot(d, id: String, cell: Vector2i, count: int, ox: int, oz: int) -> void:
	if id == "":
		return
	d.loot.append({"id": id, "cell": cell, "count": count, "ox": ox, "oz": oz})

static func _add_light(d, cell: Vector2i, st: Array, color_id: int = 0) -> void:
	# LOOK5：能量 1.45~1.75 → 3.4~3.9、射程 9.5~12 → 8~9。
	# 衰减指数提到 1.15 之后，同样的能量在 3 米外只剩三成；
	# 提高能量并把射程收近，才能在灯下压出一块明确的光池，灯与灯之间暗下去。
	d.lights.append({
		"cell": cell,
		"energy": 2.2 + 0.3 * _randf(st),
		"range": 7.6 + 0.8 * _randf(st),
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
	#    尺寸 2~4 格：全是 2×3 的小格子会让整层看起来像同一间办公室的复制品，
	#    掺进 4 格宽的房间后，同一块里就能同时有储物间和长条会议室。
	var rooms: Array = []
	var room_n := _rangei(st, 3, 5)
	for _i in range(room_n):
		var w := _rangei(st, 2, 4)
		var h := _rangei(st, 2, 4)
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
		# 大房间的支撑柱：一根孤柱看起来像展厅，2 根沿对角线排才像真实的
		# 办公空间（柱距 8 米左右）。柱子同时是躲视线用的遮挡物。
		if w >= 3 and h >= 3 and _randf(st) < 0.60:
			var n_p := 2 if (w >= 4 or h >= 4) else 1
			for k in range(n_p):
				var px := x0 + int(float(w) * float(k + 1) / float(n_p + 1))
				var pz := z0 + int(float(h) * float(k + 1) / float(n_p + 1))
				px = clampi(px, x0, x0 + w - 1)
				pz = clampi(pz, z0, z0 + h - 1)
				d.structures.append({"type": "pillar", "axis": 0, "x": px, "z": pz, "value": 0})

		# 房间里的半截隔断：办公隔断或储物间的分隔墙，高 1.85~2.1 米。
		# 隔断只占 3 米、偏一侧，留出两米通行口，不会把数据层连通的房间堵死。
		# 玩家可以绕过去，也能贴在隔断后面躲实体。
		if (w >= 3 or h >= 3) and _randf(st) < 0.45:
			var pax := 1 if w >= h else 0
			var pgx := x0 + _rangei(st, 0, w - 1)
			var pgz := z0 + _rangei(st, 0, h - 1)
			d.structures.append({
				"type": "partition", "axis": pax, "x": pgx, "z": pgz,
				"value": _rnd(st) % 2,
			})

	# 4.5) 房间层高差。最大的一间做下沉吊顶：走廊还是 3.1 米，走进房间
	#      头顶压到 2.68 米，同一个块里就有了两个净高。只改吊顶，不动墙，
	#      块边界上的房间也照样接得上邻块（邻块的边界格仍是基准高度）。
	if float(def.get("ceil_var", 0.0)) > 0.0 and not rooms.is_empty() \
			and Grid.hash01(seed, cx, cz, 0x7A11CE) < 0.62:
		var best: Rect2i = rooms[0]
		for r in rooms:
			if r.size.x * r.size.y > best.size.x * best.size.y:
				best = r
		if best.size.x >= 2 and best.size.y >= 2:
			d.structures.append({
				"type": "soffit", "axis": best.size.x, "value": best.size.y,
				"x": best.position.x, "z": best.position.y,
			})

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

	# 9) 灯。4×4 网格（格点 0/2/4/6，间距 8.4 米）+ 每盏 ±1 格抖动。
	# LOOK5：旧版随机掷 3~5 个格点，一块 33.6 米见方里经常只有两盏，
	# 走廊中段整段没有灯，地板只能靠环境光发亮——画面看着"没有光源"。
	# 3×3 网格（间距 12.6 米）实测仍然经常一屏看不到一盏，
	# 所以加密到 4×4：视野里必定有两三盏灯盘，间距又大于光池直径，
	# 灯与灯之间照样会暗下去。
	for gz in range(4):
		for gx in range(4):
			var bx: int = gx * 2
			var bz: int = gz * 2
			var lc := Vector2i(
				clampi(bx + _rangei(st, -1, 1), 0, Grid.CHUNK_CELLS - 1),
				clampi(bz + _rangei(st, -1, 1), 0, Grid.CHUNK_CELLS - 1))
			if used.has(lc) or avoid.has(lc):
				lc = Vector2i(bx, bz)
			_add_light(d, lc, st, 0)
			used[lc] = true

	# 10) 道具。
	var prop_n := _rangei(st, 0, 2)
	for _i in range(prop_n):
		var pc := _choose_free(st, used, avoid)
		var pid: String = str(_pick(st, PROP_IDS))
		var pd := {
			"id": pid,
			"cell": pc,
			"yaw": _rangei(st, 0, 15),
			"collide": bool(PROP_COLLIDE.get(pid, false)),
		}
		if bool(WALL_ITEMS.get(pid, false)):
			var spots := _wall_spots(d, pc, Grid.cell_size(def))
			if spots.is_empty():
				# 四面都通的格子上不放靠墙家具：柜子孤零零立在空地中间最出戏
				continue
			var sp: Dictionary = spots[_rnd(st) % spots.size()]
			pd["off"] = sp["off"]
			pd["yaw"] = int(sp["yaw"])
		d.props.append(pd)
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
			var fd := {
				"id": fid,
				"cell": fcell,
				"yaw": _rangei(st, 0, 15),
				"collide": bool(FIXTURE_COLLIDE.get(fid, false)),
			}
			if bool(WALL_ITEMS.get(fid, false)):
				var fspots := _wall_spots(d, fcell, Grid.cell_size(def))
				if fspots.is_empty():
					# 选到房间中间的格（四面都通）就往相邻格挪一步再试，
					# 挪不到有墙的格才放弃——空地中间立个柜子最出戏
					var alt := _free_neighbor(st, fcell, used, avoid)
					if alt.x >= 0:
						var aspots := _wall_spots(d, alt, Grid.cell_size(def))
						if not aspots.is_empty():
							fcell = alt
							fspots = aspots
				if fspots.is_empty():
					continue
				var fsp: Dictionary = fspots[_rnd(st) % fspots.size()]
				fd["off"] = fsp["off"]
				fd["yaw"] = int(fsp["yaw"])
			d.props.append(fd)
			used[fcell] = true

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

	# 13.5) 吊顶板缺失。比破洞常见：矿棉板被水泡软后整块塌掉，
	#       露出上面的黑腔和两根挂在龙骨上的碎板。位置记在结构表里，
	#       流式器按当前格的吊顶高度（含下沉吊顶）来画。
	if _randf(st) < 0.10:
		var mc := Vector2i(_rangei(st, 1, 6), _rangei(st, 1, 6))
		d.structures.append({"type": "ceil_missing", "axis": 0, "x": mc.x, "z": mc.y, "value": 0})

	d.spawn_cell = Vector2i(4, 4) if (cx == 0 and cz == 0) else d.spawn_cell
	return d
