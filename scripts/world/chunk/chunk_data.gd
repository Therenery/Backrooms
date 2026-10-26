extends RefCounted
## 一块的纯数据描述。
##
## 这里只放数组、整数、字符串和 Vector2i，不建节点、不读引擎单例、不碰随机数。
## 目的有两个：
##   1. 生成器可以在任意线程/任意机器上跑，结果逐字节一致；
##   2. 探针可以直接比较 to_bytes()，不用启动场景。
##
## 墙的表示：
##   walls_h[x + z*8] —— 沿 x 走向的墙，位于 z 格边界（z=0 是北边界，z=8 是南边界）
##   walls_v[x*8 + z] —— 沿 z 走向的墙，位于 x 格边界（x=0 是西边界，x=8 是东边界）
##   doors_* 与墙一一对应：0 普通墙，1 带门洞，2 拱门洞。
## 一块自己只负责建北边界和西边界；东/南边界由邻块建，避免接缝处两面墙重叠。

const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")

var cx := 0
var cz := 0
var seed := 0
var cell := 4.2
var height := 3.1
var size := 33.6

var cell_open := PackedByteArray()      # 64，1=有地板
var walls_h := PackedByteArray()        # 8*9
var walls_v := PackedByteArray()        # 9*8
var doors_h := PackedByteArray()        # 8*9
var doors_v := PackedByteArray()        # 9*8

## side -> PackedInt32Array，元素是 0..7 的格位。
var boundary_gates := {}

var props: Array = []
var lights: Array = []
var structures: Array = []
var loot: Array = []
var landmarks: Array = []

var crafting := false
var crafting_cell := Vector2i(-1, -1)
var entity := false
var entity_cell := Vector2i(-1, -1)
var spawn_cell := Vector2i(4, 4)

func _init(cx_ := 0, cz_ := 0, seed_ := 0, cell_ := 4.2, height_ := 3.1) -> void:
	cx = cx_
	cz = cz_
	seed = seed_
	cell = cell_
	height = height_
	size = float(Grid.CHUNK_CELLS) * cell
	cell_open.resize(Grid.CHUNK_CELLS * Grid.CHUNK_CELLS)
	cell_open.fill(0)
	walls_h.resize(Grid.CHUNK_CELLS * (Grid.CHUNK_CELLS + 1))
	walls_h.fill(0)
	walls_v.resize((Grid.CHUNK_CELLS + 1) * Grid.CHUNK_CELLS)
	walls_v.fill(0)
	doors_h.resize(walls_h.size())
	doors_h.fill(0)
	doors_v.resize(walls_v.size())
	doors_v.fill(0)
	for side in range(4):
		boundary_gates[side] = PackedInt32Array()

func idx_h(x: int, z: int) -> int:
	return z * Grid.CHUNK_CELLS + x

func idx_v(x: int, z: int) -> int:
	return x * Grid.CHUNK_CELLS + z

func is_open(c: Vector2i) -> bool:
	if c.x < 0 or c.y < 0 or c.x >= Grid.CHUNK_CELLS or c.y >= Grid.CHUNK_CELLS:
		return false
	return cell_open[c.y * Grid.CHUNK_CELLS + c.x] != 0

func set_open(c: Vector2i, v: bool) -> void:
	if c.x < 0 or c.y < 0 or c.x >= Grid.CHUNK_CELLS or c.y >= Grid.CHUNK_CELLS:
		return
	cell_open[c.y * Grid.CHUNK_CELLS + c.x] = 1 if v else 0

func has_wall_h(x: int, z: int) -> bool:
	if x < 0 or x >= Grid.CHUNK_CELLS or z < 0 or z > Grid.CHUNK_CELLS:
		return true
	return walls_h[idx_h(x, z)] != 0

func has_wall_v(x: int, z: int) -> bool:
	if z < 0 or z >= Grid.CHUNK_CELLS or x < 0 or x > Grid.CHUNK_CELLS:
		return true
	return walls_v[idx_v(x, z)] != 0

func set_wall_h(x: int, z: int, v: bool) -> void:
	if x < 0 or x >= Grid.CHUNK_CELLS or z < 0 or z > Grid.CHUNK_CELLS:
		return
	walls_h[idx_h(x, z)] = 1 if v else 0

func set_wall_v(x: int, z: int, v: bool) -> void:
	if z < 0 or z >= Grid.CHUNK_CELLS or x < 0 or x > Grid.CHUNK_CELLS:
		return
	walls_v[idx_v(x, z)] = 1 if v else 0

func door_h(x: int, z: int) -> int:
	if x < 0 or x >= Grid.CHUNK_CELLS or z < 0 or z > Grid.CHUNK_CELLS:
		return 0
	return doors_h[idx_h(x, z)]

func door_v(x: int, z: int) -> int:
	if z < 0 or z >= Grid.CHUNK_CELLS or x < 0 or x > Grid.CHUNK_CELLS:
		return 0
	return doors_v[idx_v(x, z)]

func set_door_h(x: int, z: int, v: int) -> void:
	if x < 0 or x >= Grid.CHUNK_CELLS or z < 0 or z > Grid.CHUNK_CELLS:
		return
	doors_h[idx_h(x, z)] = v

func set_door_v(x: int, z: int, v: int) -> void:
	if z < 0 or z >= Grid.CHUNK_CELLS or x < 0 or x > Grid.CHUNK_CELLS:
		return
	doors_v[idx_v(x, z)] = v

## 把某条边上的门洞打开。边界墙的布尔值必须两侧一致，所以只改数据，
## 不在这里决定几何归属。
func open_gate(side: int, index: int) -> void:
	match side:
		Grid.SIDE_N:
			set_wall_h(index, 0, false)
		Grid.SIDE_E:
			set_wall_v(Grid.CHUNK_CELLS, index, false)
		Grid.SIDE_S:
			set_wall_h(index, Grid.CHUNK_CELLS, false)
		_:
			set_wall_v(0, index, false)

func gate_count() -> int:
	var n := 0
	for side in range(4):
		n += (boundary_gates[side] as PackedInt32Array).size()
	return n

## 两格之间有没有墙。越界按有墙处理，方便生成器在边界处直接调用。
func wall_between(a: Vector2i, b: Vector2i) -> bool:
	if a.x == b.x:
		var z := maxi(a.y, b.y)
		return has_wall_h(a.x, z)
	if a.y == b.y:
		var x := maxi(a.x, b.x)
		return has_wall_v(x, a.y)
	return true

## 从某一格做洪泛填充，返回 64 字节的访问表。
func flood_from(start: Vector2i) -> PackedByteArray:
	var seen := PackedByteArray()
	seen.resize(Grid.CHUNK_CELLS * Grid.CHUNK_CELLS)
	seen.fill(0)
	if not is_open(start):
		return seen
	var queue: Array[Vector2i] = [start]
	seen[start.y * Grid.CHUNK_CELLS + start.x] = 1
	var head := 0
	while head < queue.size():
		var cur: Vector2i = queue[head]
		head += 1
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nb: Vector2i = cur + d
			if not is_open(nb):
				continue
			if seen[nb.y * Grid.CHUNK_CELLS + nb.x] != 0:
				continue
			if wall_between(cur, nb):
				continue
			seen[nb.y * Grid.CHUNK_CELLS + nb.x] = 1
			queue.append(nb)
	return seen

func flood_cells() -> int:
	var seen := flood_from(Vector2i(4, 4))
	var n := 0
	for b in seen:
		if b != 0:
			n += 1
	return n

func gate_reaches_center(side: int, index: int) -> bool:
	var gate := Grid.gate_cell(side, index)
	var seen := flood_from(gate)
	return seen[4 * Grid.CHUNK_CELLS + 4] != 0

func wall_count() -> int:
	var n := 0
	for b in walls_h:
		if b != 0:
			n += 1
	for b in walls_v:
		if b != 0:
			n += 1
	return n

func door_count() -> int:
	var n := 0
	for b in doors_h:
		if b != 0:
			n += 1
	for b in doors_v:
		if b != 0:
			n += 1
	return n

func _cell_of(d: Dictionary) -> Vector2i:
	var v = d.get("cell", Vector2i.ZERO)
	if v is Vector2i:
		return v
	return Vector2i.ZERO

func _region_of(d: Dictionary) -> Vector2i:
	var v = d.get("region", Vector2i.ZERO)
	if v is Vector2i:
		return v
	return Vector2i.ZERO

func _encode(include_coords: bool) -> String:
	var s := "CH1|"
	if include_coords:
		s += "%d|%d|%d|" % [cx, cz, seed]
	s += "%d|%d|" % [int(round(cell * 1000.0)), int(round(height * 1000.0))]
	for b in cell_open:
		s += "1" if b != 0 else "0"
	s += "|"
	for b in walls_h:
		s += "1" if b != 0 else "0"
	s += "|"
	for b in walls_v:
		s += "1" if b != 0 else "0"
	s += "|"
	for b in doors_h:
		s += str(int(b))
	s += "|"
	for b in doors_v:
		s += str(int(b))
	s += "|"
	for side in range(4):
		var gates: PackedInt32Array = boundary_gates[side]
		s += "%d:" % side
		for g in gates:
			s += "%d," % g
		s += "|"
	for p in props:
		var pc := _cell_of(p)
		s += "P%s,%d,%d,%d,%d|" % [
			str(p.get("id", "")), pc.x, pc.y, int(p.get("yaw", 0)),
			1 if bool(p.get("collide", false)) else 0]
	for l in lights:
		var lc := _cell_of(l)
		s += "L%d,%d,%d,%d,%d,%d|" % [
			lc.x, lc.y,
			int(round(float(l.get("energy", 1.5)) * 1000.0)),
			int(round(float(l.get("range", 10.0)) * 1000.0)),
			int(l.get("color", 0)), 1 if bool(l.get("flicker", false)) else 0]
	for st in structures:
		s += "S%s,%d,%d,%d,%d|" % [
			str(st.get("type", "")), int(st.get("x", 0)), int(st.get("z", 0)),
			int(st.get("axis", 0)), int(st.get("value", 0))]
	for lt in loot:
		var tc := _cell_of(lt)
		s += "T%s,%d,%d,%d,%d,%d|" % [
			str(lt.get("id", "")), tc.x, tc.y, int(lt.get("count", 1)),
			int(lt.get("ox", 0)), int(lt.get("oz", 0))]
	for lm in landmarks:
		var mc := _cell_of(lm)
		var mr := _region_of(lm)
		s += "M%s,%d,%d,%d,%d|" % [
			str(lm.get("type", "")), mc.x, mc.y, mr.x, mr.y]
	s += "C%d,%d,%d|" % [1 if crafting else 0, crafting_cell.x, crafting_cell.y]
	s += "E%d,%d,%d|" % [1 if entity else 0, entity_cell.x, entity_cell.y]
	s += "X%d,%d|" % [spawn_cell.x, spawn_cell.y]
	return s

## 联机/探针用的逐字节表示。包含块坐标和种子。
func to_bytes() -> PackedByteArray:
	return _encode(true).to_utf8_buffer()

## 布局签名只描述"这块长什么样"，不包含块坐标和种子。
## 这样不同坐标的两块可以直接比较，重复布局统计才有意义。
func layout_string() -> String:
	return _encode(false)

## 结构指纹：只看空间本身 —— 地板、墙、门洞、柱/拱/破洞。
##
## 刻意不包含边界门洞位置、灯、道具、补给、地标：那些是"内容"，
## 由各自坐标的哈希决定，天然不会重复；把它们算进指纹会把
## "同一张迷宫图重复出现"这种真正的问题掩盖掉。
func layout_signature() -> String:
	var s := "%d|%d|" % [int(round(cell * 1000.0)), int(round(height * 1000.0))]
	for b in cell_open:
		s += "1" if b != 0 else "0"
	s += "|"
	for b in walls_h:
		s += "1" if b != 0 else "0"
	s += "|"
	for b in walls_v:
		s += "1" if b != 0 else "0"
	s += "|"
	for b in doors_h:
		s += str(int(b))
	s += "|"
	for b in doors_v:
		s += str(int(b))
	s += "|"
	for st in structures:
		s += "%s,%d,%d,%d|" % [
			str(st.get("type", "")), int(st.get("x", 0)),
			int(st.get("z", 0)), int(st.get("axis", 0))]
	return Grid.hash_string64(s)

func to_debug_string() -> String:
	return "chunk(%d,%d) seed=%d walls=%d doors=%d gates=%d props=%d lights=%d structures=%d loot=%d landmarks=%d" % [
		cx, cz, seed, wall_count(), door_count(), gate_count(),
		props.size(), lights.size(), structures.size(), loot.size(), landmarks.size()]
