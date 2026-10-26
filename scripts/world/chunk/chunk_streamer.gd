extends Node3D
## 分块流式管理。
##
## 玩家为中心保留 5×5 活动窗口；每帧最多建一块，构建耗时记入 build_times。
## 离开窗口的块立即卸载，块容器进入对象池复用。碰撞体只随活动块存在。
##
## 这里只负责"把 ChunkData 变成节点"。地形内容由 chunk_gen 决定，
## 因此这一层可以同时服务室内与室外生成器。

const Grid := preload("res://scripts/world/chunk/chunk_grid.gd")
const Gen := preload("res://scripts/world/chunk/chunk_gen.gd")
const Geom := preload("res://scripts/world/geom.gd")
const ModelsDB := preload("res://scripts/world/models.gd")
const PickupsScript := preload("res://scripts/world/pickups.gd")
const PropsScript := preload("res://scripts/world/props.gd")
const EntityScene := preload("res://scripts/entities/entity.gd")

const WINDOW_R := 2
const UNLOAD_R := 6
const MAX_ACTIVE := 25
const BUILD_BUDGET_MS := 2.0
const LIGHT_INNER_R := 1
const DOOR_W := 1.10
const DOOR_H := 2.18
const WALL_T := 0.30
## 1=+X 2=-X 16=+Z 32=-Z。墙的顶面被吊顶盖住、底面被地板盖住，
## 六面全建等于白扔三分之一的顶点。
const SIDE_FACES := 1 | 2 | 16 | 32

var level: Node3D
var def: Dictionary
var seed := 0

var active := {}
var pool: Array = []
var build_times: Array = []
var max_nodes := 0

## 分项耗时（毫秒，累计）。只用于调优和 docs/CHUNK.md 的实测数据。
var prof := {}
var _pt := 0

func _mark(key: String) -> void:
	var now := Time.get_ticks_usec()
	prof[key] = float(prof.get(key, 0.0)) + float(now - _pt) / 1000.0
	_pt = now

func prof_report() -> String:
	var keys: Array = prof.keys()
	keys.sort()
	var parts: Array = []
	for k in keys:
		parts.append("%s=%.1f" % [str(k), float(prof[k])])
	return " ".join(parts)

var _center := Vector2i(1 << 30, 1 << 30)
var _pending: Array[Vector2i] = []
var _mats := {}
var _spawn := Vector3.ZERO
var _tear_nests := {}
var _frame := 0
var _points_dirty := false
var _computer_proto: Node3D = null
var _pts_wait := 0

## 行走点/灯位重建的最小间隔（帧）。建块频繁时每帧重建 1600 个点
## 会白烧近 1ms；实体与补给每 7~9 秒才用一次这些数组，晚几帧无所谓。
const POINTS_REBUILD_FRAMES := 6

## 每帧最多卸载几块。一次卸载 5 块会当场释放一百多个节点，
## 紧接着的建块就会被分配器拖慢到 15~20ms（实测）。
const MAX_UNLOAD_PER_TICK := 3

func setup(lv: Node3D, def_in: Dictionary, seed_in: int) -> void:
	level = lv
	def = def_in
	seed = seed_in
	_make_materials()
	_spawn = Grid.cell_center(Vector2i(4, 4), def) + Vector3(0.0, 0.2, 0.0)
	_center = Vector2i(0, 0)
	# 进层时先把出生点周围 3×3 同步建好，保证玩家脚下立刻有地板。
	# 外圈 16 块随后按帧预算补；这是唯一允许同步建多块的地方。
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			_build_chunk(Vector2i(dx, dz))
	_queue_window(_center)
	_refresh_points()
	_refresh_light_visibility()
	_warmup()
	print("[chunk] initial 3x3 built: chunks=%d nodes=%d" % [active.size(), node_count()])

## 把本层会用到的模型先实例化一遍再丢掉，让 ModelsDB 的 glTF 解析与
## 网格资源进缓存。否则玩家走到第一个地标/稀有道具时才现场加载，
## 会掉一帧 30~90ms。
func _warmup() -> void:
	var ids: Array = Gen.warmup_ids(def)
	if ids.is_empty():
		return
	var t0 := Time.get_ticks_usec()
	var tmp := Node3D.new()
	add_child(tmp)
	var n := 0
	for id in ids:
		var s := str(id)
		if not ModelsDB.has(s):
			continue
		var info := ModelsDB.spawn_grounded(s, false)
		var node: Node3D = info.get("node")
		if node != null:
			tmp.add_child(node)
			n += 1
	# M.E.G. 前哨的电脑是 Props 里的重量级道具（带 SubViewport 屏幕）。
	# 真正贵的是 add_child() 那一下的视口初始化（实测 ~90ms），
	# 所以必须先挂进树再释放，光 new + free 没有预热效果。
	var pc := PropsScript.computer("reactos")
	if pc != null:
		tmp.add_child(pc)
		# 留一份原型。M.E.G. 前哨散落在几公里外，每次都重新 build() 要 19ms；
		# duplicate() 只复制节点树，实测 0.2ms。
		_computer_proto = pc.duplicate() as Node3D
		if _computer_proto != null:
			add_child(_computer_proto)
			_computer_proto.visible = false
			_computer_proto.process_mode = Node.PROCESS_MODE_DISABLED
	tmp.queue_free()
	print("[chunk] warmup %d models in %.0fms" % [n, float(Time.get_ticks_usec() - t0) / 1000.0])

func spawn_point() -> Vector3:
	return _spawn

func active_count() -> int:
	return active.size()

func tick(_delta: float) -> void:
	if level == null:
		return
	var p = _player()
	if p == null:
		return
	var c := Grid.world_to_chunk(p.global_position, def)
	if _center.x == (1 << 30) or absi(c.x - _center.x) > 4 or absi(c.y - _center.y) > 4:
		# 传送/读档：先把新位置周围 3×3 建好，避免玩家落进没地板的空块。
		_recenter(c)
	elif c != _center:
		_center = c
		_queue_window(c)
		_refresh_light_visibility()
	# 卸载必须每帧都跑：一次只卸 3 块，跨块那一帧没卸完的要在后续帧补上，
	# 否则玩家一直走就会越积越多（实测能涨到 300 多块）。
	_unload_outside(_center)

	if not _pending.is_empty():
		var next: Vector2i = _pending.pop_front()
		if not active.has(next):
			var t0 := Time.get_ticks_usec()
			_build_chunk(next)
			var ms := float(Time.get_ticks_usec() - t0) / 1000.0
			build_times.append(ms)
	# 卸载和建块都会改动行走点/灯位。统一在帧末重建一次，
	# 避免一次卸载 5 块时重复做 5 次 O(块数×64) 的扫描。
	if _points_dirty:
		_pts_wait += 1
		if _pts_wait >= POINTS_REBUILD_FRAMES or _pending.is_empty():
			_points_dirty = false
			_pts_wait = 0
			_refresh_points()
	_frame += 1
	if _frame % 30 == 0:
		max_nodes = maxi(max_nodes, node_count())

func _player():
	if level == null or not level.is_inside_tree():
		return null
	return level.get_tree().get_first_node_in_group("player")

func _recenter(center: Vector2i) -> void:
	_center = center
	for c in active.keys():
		var v: Vector2i = c
		if maxi(absi(v.x - center.x), absi(v.y - center.y)) > WINDOW_R:
			_unload_chunk(v)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var cc := center + Vector2i(dx, dz)
			if not active.has(cc):
				_build_chunk(cc)
	_pending.clear()
	_queue_window(center)
	_refresh_points()
	_refresh_light_visibility()

func _queue_window(center: Vector2i) -> void:
	var desired: Array[Vector2i] = []
	for dz in range(-WINDOW_R, WINDOW_R + 1):
		for dx in range(-WINDOW_R, WINDOW_R + 1):
			var c := center + Vector2i(dx, dz)
			desired.append(c)
	var keep := {}
	for c in desired:
		keep[c] = true
	var new_pending: Array[Vector2i] = []
	for c in _pending:
		if keep.has(c) and not active.has(c):
			new_pending.append(c)
	_pending = new_pending
	for c in desired:
		if active.has(c):
			continue
		if _pending.has(c):
			continue
		_pending.append(c)
	_pending.sort_custom(func(a, b):
		return _dist2(a, center) < _dist2(b, center))

func _dist2(a: Vector2i, b: Vector2i) -> int:
	var dx := a.x - b.x
	var dy := a.y - b.y
	return dx * dx + dy * dy

func _unload_outside(center: Vector2i) -> void:
	var drop: Array = []
	for c in active.keys():
		var v: Vector2i = c
		var d := maxi(absi(v.x - center.x), absi(v.y - center.y))
		# 先按窗口半径收集；一帧只卸 MAX_UNLOAD_PER_TICK 块，
		# 剩下的下一帧继续（center 没变，下一帧还会扫到它们）。
		if d > WINDOW_R:
			drop.append(v)
	drop.sort_custom(func(a, b):
		return _dist2(a, center) > _dist2(b, center))
	var budget := MAX_UNLOAD_PER_TICK
	# 安全阀：万一帧率极低或玩家瞬移，活动块堆到超过上限就必须一次清干净，
	# 宁可掉一帧也不能让内存无限涨。
	if active.size() - drop.size() > MAX_ACTIVE:
		budget = drop.size()
	var n := mini(drop.size(), budget)
	for i in range(n):
		_unload_chunk(drop[i])

func _unload_chunk(c: Vector2i) -> void:
	if not active.has(c):
		return
	var info: Dictionary = active[c]
	var lights: Array = info.get("lights", [])
	for l in lights:
		if level != null:
			level.lights_all.erase(l)
		if is_instance_valid(l):
			l.queue_free()
	var flicks: Array = info.get("flickers", [])
	for f in flicks:
		if level != null:
			level.flickers.erase(f)
	var holder: Node3D = info["node"]
	active.erase(c)
	if is_instance_valid(holder):
		for child in holder.get_children():
			child.free()
		holder.visible = false
		if pool.size() < 32:
			pool.append(holder)
		else:
			holder.free()
	_points_dirty = true
	if level != null:
		level.set_meta("chunk_active", active.size())

func _build_chunk(c: Vector2i) -> void:
	if active.has(c):
		return
	var t0 := Time.get_ticks_usec()
	var data = Gen.build(def, seed, c.x, c.y)
	prof["data"] = float(prof.get("data", 0.0)) + float(Time.get_ticks_usec() - t0) / 1000.0
	var holder: Node3D
	if pool.is_empty():
		holder = Node3D.new()
	else:
		holder = pool.pop_back()
	holder.name = "Chunk_%d_%d" % [c.x, c.y]
	holder.position = Grid.chunk_origin(c, def)
	holder.visible = true
	if holder.get_parent() == null:
		add_child(holder)
	var info := _populate(holder, data)
	info["node"] = holder
	info["coord"] = c
	active[c] = info
	_points_dirty = true
	if level != null:
		level.set_meta("chunk_active", active.size())

func _populate(holder: Node3D, data) -> Dictionary:
	_pt = Time.get_ticks_usec()
	var S: float = float(data.size)
	var H: float = float(data.height)
	var cell: float = float(data.cell)
	var walk: Array = []
	var lights: Array = []
	var flickers: Array = []

	var fb := Geom.Builder.new()
	fb.mat = _mats["floor"]
	fb.want_tangents = false
	fb.box(Vector3(0, -0.20, 0), Vector3(S, 0, S), 4)
	var fmi: MeshInstance3D = fb.build(_mats["floor"])
	fmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	holder.add_child(fmi)
	_mark("floor")

	var cb := Geom.Builder.new()
	cb.mat = _mats["ceil"]
	cb.want_tangents = false
	cb.box(Vector3(0, H, 0), Vector3(S, H + 0.20, S), 8)
	var cmi: MeshInstance3D = cb.build(_mats["ceil"])
	cmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	holder.add_child(cmi)
	_mark("ceil")

	var body := StaticBody3D.new()
	body.collision_layer = Geom.LAYER_WORLD
	body.collision_mask = 0
	holder.add_child(body)
	_add_box_shape(body, Vector3(0, -0.20, 0), Vector3(S, 0, S))

	var wb := Geom.Builder.new()
	wb.mat = _mats["wall"]
	wb.want_tangents = false
	var tb := Geom.Builder.new()
	tb.mat = _mats["trim"]
	tb.want_tangents = false
	var bb := Geom.Builder.new()
	bb.mat = _mats["beam"]
	bb.want_tangents = false

	_build_wall_rows(wb, tb, holder, data, cell, H)
	_build_wall_cols(wb, tb, holder, data, cell, H)
	_build_structures(wb, tb, holder, data, cell, H)
	_mark("walls")
	_build_l0_details(holder, data, cell, H)
	_mark("l0detail")

	# 吊顶 T 型龙骨。灯盘壳体也并进 beam builder，省 draw call。
	for i in range(Grid.CHUNK_CELLS + 1):
		var x := float(i) * cell
		bb.box(Vector3(x - 0.030, H - 0.035, 0), Vector3(x + 0.030, H - 0.005, S))
		var z := float(i) * cell
		bb.box(Vector3(0, H - 0.035, z - 0.030), Vector3(S, H - 0.005, z + 0.030))

	var fx_b := Geom.Builder.new()
	fx_b.mat = _mats["fixture"]
	fx_b.want_tangents = false
	for ld in data.lights:
		var lc: Vector2i = ld["cell"]
		var lp := Grid.local_cell_center(lc, def)
		lp.y = H - 0.055
		bb.box(lp + Vector3(-0.65, 0.010, -0.36), lp + Vector3(0.65, 0.070, 0.36))
		fx_b.box(lp + Vector3(-0.55, -0.010, -0.28), lp + Vector3(0.55, 0.010, 0.28))

	_add_builder(holder, tb)
	_add_builder(holder, bb)
	_add_builder(holder, fx_b)
	# 墙碰撞：整块合成一个三角网格形状，而不是每段墙一个 BoxShape3D。
	# 一段墙一个盒子时，一块要建 40 多个 CollisionShape3D，光节点创建
	# 就吃掉 0.6ms；合并成一个 ConcavePolygonShape3D 后基本归零。
	# 墙厚 0.3m，玩家胶囊半径 0.32、每物理帧位移 <0.1m，不存在穿透风险。
	var wmi := _add_builder(holder, wb)
	if wmi != null:
		var shape := ConcavePolygonShape3D.new()
		# 直接用 builder 累积的三角形，省掉 create_trimesh_shape() 里
		# 再从网格里抽一遍面的开销（实测省 ~0.25ms/块）。
		shape.set_faces(wb.verts)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
	_mark("mesh")
	_add_stains(holder, data, cell)
	_mark("stains")
	_add_props(holder, data, cell)
	_mark("props")
	_add_loot(holder, data, cell)
	_mark("loot")
	_add_crafting(holder, data, cell)
	_add_landmarks(holder, data, cell)
	_mark("landmark")

	for ld in data.lights:
		var lc2: Vector2i = ld["cell"]
		var lp2 := Grid.local_cell_center(lc2, def)
		lp2.y = H - 0.36
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.95, 0.75) if int(ld.get("color", 0)) == 0 else Color(1.0, 0.25, 0.18)
		l.light_energy = float(ld.get("energy", 1.6))
		l.omni_range = float(ld.get("range", 10.5))
		l.omni_attenuation = 0.60
		l.shadow_enabled = false
		l.position = lp2
		holder.add_child(l)
		lights.append(l)
		if level != null:
			level.lights_all.append(l)
		var flick := bool(ld.get("flicker", false))
		if flick:
			var fm := _fixture_material()
			var fmi2 := MeshInstance3D.new()
			var pm := PlaneMesh.new()
			pm.size = Vector2(1.10, 0.56)
			fmi2.mesh = pm
			fmi2.material_override = fm
			fmi2.position = lp2 + Vector3(0, 0.32, 0)
			fmi2.rotation_degrees = Vector3(180, 0, 0)
			fmi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			holder.add_child(fmi2)
			flickers.append({"l": l, "base": l.light_energy,
				"seed": Grid.hash01(seed, data.cx, data.cz, 0x51F15EED) * 100.0, "fx": fmi2})

	var open: PackedByteArray = data.cell_open
	for z in range(Grid.CHUNK_CELLS):
		for x in range(Grid.CHUNK_CELLS):
			if open[z * Grid.CHUNK_CELLS + x] != 0:
				walk.append(holder.position + Vector3(
					(float(x) + 0.5) * cell, 0.0, (float(z) + 0.5) * cell))
	if level != null:
		for f in flickers:
			level.flickers.append(f)
	_mark("lights")

	return {"data": data, "walk": walk, "lights": lights, "flickers": flickers}

func _add_builder(holder: Node3D, b: Geom.Builder) -> MeshInstance3D:
	if b.is_empty():
		return null
	var mi: MeshInstance3D = b.build(b.mat)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	holder.add_child(mi)
	return mi

func _add_box_shape(body: StaticBody3D, minb: Vector3, maxb: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = maxb - minb
	cs.shape = sh
	cs.position = (minb + maxb) * 0.5
	body.add_child(cs)

func _build_wall_rows(wb: Geom.Builder, tb: Geom.Builder,
		holder: Node3D, data, cell: float, H: float) -> void:
	# 只建 z=0..7：z=0 是北边界（本块负责），z=1..7 是内部边。
	# z=8 的南边界由南边邻块作为它的北边界来建，避免接缝双墙。
	var walls: PackedByteArray = data.walls_h
	var doors: PackedByteArray = data.doors_h
	for z in range(Grid.CHUNK_CELLS):
		var base := z * Grid.CHUNK_CELLS
		var x := 0
		while x < Grid.CHUNK_CELLS:
			# 直接读 PackedByteArray，不走 has_wall_h() 的函数调用与边界判断。
			# 每块要扫 128 条边，这层调用开销实测占 walls 阶段的三成。
			if walls[base + x] == 0:
				x += 1
				continue
			var dv: int = doors[base + x]
			if dv != 0:
				_build_door_h(wb, tb, holder, x, z, dv, cell, H)
				x += 1
				continue
			var x2 := x
			while x2 + 1 < Grid.CHUNK_CELLS and walls[base + x2 + 1] != 0 \
					and doors[base + x2 + 1] == 0:
				x2 += 1
			var minb := Vector3(float(x) * cell, 0, float(z) * cell - WALL_T * 0.5)
			var maxb := Vector3(float(x2 + 1) * cell, H, float(z) * cell + WALL_T * 0.5)
			wb.box(minb, maxb, SIDE_FACES)
			_trim_h(tb, float(x) * cell, float(x2 + 1) * cell, float(z) * cell, H)
			x = x2 + 1

func _build_wall_cols(wb: Geom.Builder, tb: Geom.Builder,
		holder: Node3D, data, cell: float, H: float) -> void:
	# 只建 x=0..7：x=0 是西边界（本块负责），x=1..7 是内部边。
	var walls: PackedByteArray = data.walls_v
	var doors: PackedByteArray = data.doors_v
	for x in range(Grid.CHUNK_CELLS):
		var base := x * Grid.CHUNK_CELLS
		var z := 0
		while z < Grid.CHUNK_CELLS:
			if walls[base + z] == 0:
				z += 1
				continue
			var dv: int = doors[base + z]
			if dv != 0:
				_build_door_v(wb, tb, holder, x, z, dv, cell, H)
				z += 1
				continue
			var z2 := z
			while z2 + 1 < Grid.CHUNK_CELLS and walls[base + z2 + 1] != 0 \
					and doors[base + z2 + 1] == 0:
				z2 += 1
			var minb := Vector3(float(x) * cell - WALL_T * 0.5, 0, float(z) * cell)
			var maxb := Vector3(float(x) * cell + WALL_T * 0.5, H, float(z2 + 1) * cell)
			wb.box(minb, maxb, SIDE_FACES)
			_trim_v(tb, float(x) * cell, float(z) * cell, float(z2 + 1) * cell, H)
			z = z2 + 1

func _trim_h(tb: Geom.Builder, x0: float, x1: float, z: float, H: float) -> void:
	# 一条踢脚线包住墙的两面（比原来两条薄片省一半顶点）。
	# 顶角线不建：吊顶 T 型龙骨就在 H-0.035，3.1 米层高下那条线几乎看不见，
	# 却要占掉每块近一半的 trim 顶点。
	tb.box(Vector3(x0, 0, z - WALL_T * 0.5 - 0.020), Vector3(x1, 0.12, z + WALL_T * 0.5 + 0.020))

func _trim_v(tb: Geom.Builder, x: float, z0: float, z1: float, H: float) -> void:
	tb.box(Vector3(x - WALL_T * 0.5 - 0.020, 0, z0), Vector3(x + WALL_T * 0.5 + 0.020, 0.12, z1))

func _build_door_h(wb: Geom.Builder, tb: Geom.Builder,
		holder: Node3D, x: int, z: int, style: int, cell: float, H: float) -> void:
	var zc := float(z) * cell
	var xc := (float(x) + 0.5) * cell
	var half := DOOR_W * 0.5
	var x0 := float(x) * cell
	var x1 := float(x + 1) * cell
	var pier_l := Vector3(x0, 0, zc - WALL_T * 0.5)
	var pier_l_end := Vector3(xc - half, H, zc + WALL_T * 0.5)
	if pier_l_end.x - pier_l.x > 0.02:
		wb.box(pier_l, pier_l_end, SIDE_FACES)
	var pier_r := Vector3(xc + half, 0, zc - WALL_T * 0.5)
	var pier_r_end := Vector3(x1, H, zc + WALL_T * 0.5)
	if pier_r_end.x - pier_r.x > 0.02:
		wb.box(pier_r, pier_r_end, SIDE_FACES)
	var lint := Vector3(xc - half, DOOR_H, zc - WALL_T * 0.5)
	var lint_end := Vector3(xc + half, H, zc + WALL_T * 0.5)
	wb.box(lint, lint_end)
	# 门框/拱边：深色木条，视觉上把门洞从墙里"抠"出来。
	tb.box(Vector3(xc - half - 0.055, 0, zc - WALL_T * 0.5 - 0.018),
		Vector3(xc - half, DOOR_H + 0.05, zc - WALL_T * 0.5))
	tb.box(Vector3(xc - half - 0.055, 0, zc + WALL_T * 0.5),
		Vector3(xc - half, DOOR_H + 0.05, zc + WALL_T * 0.5 + 0.018))
	tb.box(Vector3(xc + half, 0, zc - WALL_T * 0.5 - 0.018),
		Vector3(xc + half + 0.055, DOOR_H + 0.05, zc - WALL_T * 0.5))
	tb.box(Vector3(xc + half, 0, zc + WALL_T * 0.5),
		Vector3(xc + half + 0.055, DOOR_H + 0.05, zc + WALL_T * 0.5 + 0.018))
	tb.box(Vector3(xc - half - 0.055, DOOR_H, zc - WALL_T * 0.5 - 0.018),
		Vector3(xc + half + 0.055, DOOR_H + 0.06, zc + WALL_T * 0.5 + 0.018))
	if style == 1:
		_add_door_leaf(holder, Vector3(xc - half + 0.03, 0, zc), true, 1.0)

func _build_door_v(wb: Geom.Builder, tb: Geom.Builder,
		holder: Node3D, x: int, z: int, style: int, cell: float, H: float) -> void:
	var xc := float(x) * cell
	var zc := (float(z) + 0.5) * cell
	var half := DOOR_W * 0.5
	var z0 := float(z) * cell
	var z1 := float(z + 1) * cell
	var pier_a := Vector3(xc - WALL_T * 0.5, 0, z0)
	var pier_a_end := Vector3(xc + WALL_T * 0.5, H, zc - half)
	if pier_a_end.z - pier_a.z > 0.02:
		wb.box(pier_a, pier_a_end, SIDE_FACES)
	var pier_b := Vector3(xc - WALL_T * 0.5, 0, zc + half)
	var pier_b_end := Vector3(xc + WALL_T * 0.5, H, z1)
	if pier_b_end.z - pier_b.z > 0.02:
		wb.box(pier_b, pier_b_end, SIDE_FACES)
	var lint := Vector3(xc - WALL_T * 0.5, DOOR_H, zc - half)
	var lint_end := Vector3(xc + WALL_T * 0.5, H, zc + half)
	wb.box(lint, lint_end)
	tb.box(Vector3(xc - WALL_T * 0.5 - 0.018, 0, zc - half - 0.055),
		Vector3(xc - WALL_T * 0.5, DOOR_H + 0.05, zc - half))
	tb.box(Vector3(xc - WALL_T * 0.5 - 0.018, 0, zc + half),
		Vector3(xc - WALL_T * 0.5, DOOR_H + 0.05, zc + half + 0.055))
	tb.box(Vector3(xc + WALL_T * 0.5, 0, zc - half - 0.055),
		Vector3(xc + WALL_T * 0.5 + 0.018, DOOR_H + 0.05, zc - half))
	tb.box(Vector3(xc + WALL_T * 0.5, 0, zc + half),
		Vector3(xc + WALL_T * 0.5 + 0.018, DOOR_H + 0.05, zc + half + 0.055))
	tb.box(Vector3(xc - WALL_T * 0.5 - 0.018, DOOR_H, zc - half - 0.055),
		Vector3(xc + WALL_T * 0.5 + 0.018, DOOR_H + 0.06, zc + half + 0.055))
	if style == 1:
		_add_door_leaf(holder, Vector3(xc, 0, zc - half + 0.03), false, 1.0)

func _add_door_leaf(parent: Node3D, hinge: Vector3, along_x: bool, open_ratio: float) -> void:
	var pivot := Node3D.new()
	pivot.position = hinge
	parent.add_child(pivot)
	var leaf := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(DOOR_W - 0.08, DOOR_H - 0.08, 0.035)
	leaf.mesh = bm
	leaf.material_override = _mats["door"]
	leaf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	leaf.position = Vector3((DOOR_W - 0.08) * 0.5, (DOOR_H - 0.08) * 0.5, 0)
	pivot.add_child(leaf)
	pivot.rotation.y = -1.15 * open_ratio if along_x else -1.15 * open_ratio

func _build_structures(wb: Geom.Builder, tb: Geom.Builder,
		holder: Node3D, data, cell: float, H: float) -> void:
	for st in data.structures:
		var kind := str(st.get("type", ""))
		if kind == "pillar":
			var px := (float(int(st.get("x", 0))) + 0.5) * cell
			var pz := (float(int(st.get("z", 0))) + 0.5) * cell
			var minb := Vector3(px - 0.26, 0, pz - 0.26)
			var maxb := Vector3(px + 0.26, H, pz + 0.26)
			wb.box(minb, maxb)
			tb.box(Vector3(px - 0.30, 0, pz - 0.30), Vector3(px + 0.30, 0.14, pz + 0.30))
		elif kind == "arch":
			var axis := int(st.get("axis", 0))
			var ax := int(st.get("x", 0))
			var az := int(st.get("z", 0))
			if axis == 0:
				if data.has_wall_h(ax, az):
					continue
				var zc := float(az) * cell
				var x0 := float(ax) * cell
				var x1 := float(ax + 1) * cell
				var pier_l := Vector3(x0, 0, zc - 0.16)
				var pier_l_end := Vector3(x0 + 0.22, 2.45, zc + 0.16)
				var pier_r := Vector3(x1 - 0.22, 0, zc - 0.16)
				var pier_r_end := Vector3(x1, 2.45, zc + 0.16)
				wb.box(pier_l, pier_l_end, SIDE_FACES)
				wb.box(pier_r, pier_r_end, SIDE_FACES)
				wb.box(Vector3(x0, 2.32, zc - 0.16), Vector3(x1, 2.52, zc + 0.16))
			else:
				if data.has_wall_v(ax, az):
					continue
				var xc := float(ax) * cell
				var z0 := float(az) * cell
				var z1 := float(az + 1) * cell
				var pier_a := Vector3(xc - 0.16, 0, z0)
				var pier_a_end := Vector3(xc + 0.16, 2.45, z0 + 0.22)
				var pier_b := Vector3(xc - 0.16, 0, z1 - 0.22)
				var pier_b_end := Vector3(xc + 0.16, 2.45, z1)
				wb.box(pier_a, pier_a_end, SIDE_FACES)
				wb.box(pier_b, pier_b_end, SIDE_FACES)
				wb.box(Vector3(xc - 0.16, 2.32, z0), Vector3(xc + 0.16, 2.52, z1))
		elif kind == "ceil_hole":
			var hx := (float(int(st.get("x", 0))) + 0.5) * cell
			var hz := (float(int(st.get("z", 0))) + 0.5) * cell
			var hb := Geom.Builder.new()
			hb.mat = _mats["hole"]
			hb.want_tangents = false
			hb.box(Vector3(hx - 0.72, H - 0.030, hz - 0.55), Vector3(hx + 0.72, H - 0.008, hz + 0.55))
			_add_builder(holder, hb)

## L0 墙面/地面细部：插座、通风口、告示牌、荧光灯、湿地毯。
## 墙面小件按材质合并成 2~3 个 mesh；交互用不可见的 Area3D，避免每件一个 draw call。
func _build_l0_details(holder: Node3D, data, cell: float, H: float) -> void:
	var plate_b := Geom.Builder.new()
	plate_b.mat = _mats["socket"]
	plate_b.want_tangents = false
	var metal_b := Geom.Builder.new()
	metal_b.mat = _mats["detail"]
	metal_b.want_tangents = false
	var dark_b := Geom.Builder.new()
	dark_b.mat = _mats["detail_dark"]
	dark_b.want_tangents = false
	var sign_keys := ["l0_sign_wet", "l0_sign_staff", "l0_sign_exit"]
	for st in data.structures:
		var kind := str(st.get("type", ""))
		var x := int(st.get("x", 0))
		var z := int(st.get("z", 0))
		if kind == "l0_lamp":
			# 灯管本体已经由灯位建好，这里只给一盏可走近查看的交互盒。
			var lp := Grid.local_cell_center(Vector2i(x, z), def)
			var lamp := PropsScript.l0_detail("lamp", "interact_lamp", "l0_inspect_lamp", "",
				Vector3(1.45, 0.55, 0.95))
			lamp.position = lp + Vector3(0, H - 0.32, 0)
			holder.add_child(lamp)
			continue
		if kind == "l0_carpet":
			_add_damp_carpet(holder, data, Vector2i(x, z), cell)
			continue
		if kind != "l0_socket" and kind != "l0_vent" and kind != "l0_sign":
			continue
		var axis := int(st.get("axis", 0))
		var face := int(st.get("value", 1))
		if face == 0:
			face = 1
		var nrm := Vector3(0, 0, float(face)) if axis == 0 else Vector3(float(face), 0, 0)
		var tan := Vector3(1, 0, 0) if axis == 0 else Vector3(0, 0, 1)
		var surf := Vector3((float(x) + 0.5) * cell, 0.0, float(z) * cell) \
			if axis == 0 else Vector3(float(x) * cell, 0.0, (float(z) + 0.5) * cell)
		surf += nrm * (WALL_T * 0.5)
		var area_center := surf
		var area_size := Vector3(0.54, 0.52, 0.54)
		var label_key := ""
		var inspect_key := ""
		var sign_key := ""
		match kind:
			"l0_socket":
				# 86 型面板：9 × 12 厘米，两个插孔在下半部。
				_detail_box(plate_b, surf, tan, nrm, 0.09, 0.12, 0.27, 0.010)
				_detail_box(dark_b, surf, tan, nrm, 0.020, 0.030, 0.312, 0.006, 0.007, -0.017)
				_detail_box(dark_b, surf, tan, nrm, 0.020, 0.030, 0.312, 0.006, 0.007, 0.017)
				area_center = surf + nrm * 0.16 + Vector3(0, 0.34, 0)
				label_key = "interact_socket"
				inspect_key = "l0_inspect_socket"
			"l0_vent":
				# 回风格栅：外框 + 深色内腔 + 四条叶片，离地约 2.4 米。
				var vy := H - 0.72
				_detail_box(metal_b, surf, tan, nrm, 0.50, 0.30, vy, 0.020)
				_detail_box(dark_b, surf, tan, nrm, 0.42, 0.22, vy + 0.04, 0.008, 0.008)
				for k in range(4):
					_detail_box(metal_b, surf, tan, nrm, 0.42, 0.022,
						vy + 0.06 + float(k) * 0.045, 0.014, 0.014)
				area_center = surf + nrm * 0.18 + Vector3(0, vy + 0.15, 0)
				area_size = Vector3(0.62, 0.55, 0.62)
				label_key = "interact_vent"
				inspect_key = "l0_inspect_vent"
			"l0_sign":
				_detail_box(metal_b, surf, tan, nrm, 0.52, 0.20, 1.36, 0.014)
				var hv := Grid.hash_u32(seed, data.cx * 131 + x, data.cz * 17 + z, 0x5105A1)
				sign_key = str(sign_keys[hv % sign_keys.size()])
				area_center = surf + nrm * 0.16 + Vector3(0, 1.46, 0)
				area_size = Vector3(0.60, 0.46, 0.60)
				label_key = "interact_sign"
		var node := PropsScript.l0_detail(kind, label_key, inspect_key, sign_key, area_size)
		node.position = area_center
		holder.add_child(node)
		if kind == "l0_sign":
			var lb := PropsScript.make_label3d(_lang_text(sign_key), 26, Color(0.90, 0.88, 0.80))
			lb.billboard = BaseMaterial3D.BILLBOARD_DISABLED
			lb.double_sided = false
			lb.pixel_size = 0.0016
			lb.outline_size = 2
			lb.position = -nrm * 0.152
			if axis == 0:
				lb.rotation.y = 0.0 if face > 0 else PI
			else:
				lb.rotation.y = PI * 0.5 if face > 0 else -PI * 0.5
			node.add_child(lb)
	_add_builder(holder, plate_b)
	_add_builder(holder, metal_b)
	_add_builder(holder, dark_b)

## 按墙面局部坐标系放一个薄盒：tan 沿墙，nrm 垂直墙面，y0 是离地高度。
func _detail_box(b: Geom.Builder, surf: Vector3, tan: Vector3, nrm: Vector3,
		w: float, h: float, y0: float, depth: float,
		n_off := 0.0, t_off := 0.0) -> void:
	var c := surf + tan * t_off + nrm * n_off + Vector3(0, y0 + h * 0.5, 0)
	var ht := tan * (w * 0.5)
	var hn := nrm * (depth * 0.5)
	var up := Vector3(0, h * 0.5, 0)
	b.box(c - ht - hn - up, c + ht + hn + up)

## 湿地毯：比地面略高的半透明深色薄片，形状按块哈希轻微变化。
func _add_damp_carpet(holder: Node3D, data, lc: Vector2i, cell: float) -> void:
	var c := Grid.local_cell_center(lc, def)
	var hs := Grid.hash01(seed, data.cx * 73 + lc.x, data.cz * 91 + lc.y, 0xDA3B)
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(cell * (0.50 + hs * 0.22), cell * (0.36 + (1.0 - hs) * 0.20))
	mi.mesh = pm
	mi.material_override = _mats["damp"]
	mi.basis = Basis(Vector3.UP, hs * TAU) * Basis(Vector3.RIGHT, -PI * 0.5)
	mi.position = c + Vector3(0, 0.016, 0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(mi)
	var d := PropsScript.l0_detail("carpet", "interact_carpet", "l0_inspect_carpet", "",
		Vector3(cell * 0.60, 0.55, cell * 0.52))
	d.position = c + Vector3(0, 0.30, 0)
	holder.add_child(d)

func _lang_text(key: String) -> String:
	var ln = get_node_or_null("/root/L")
	if ln != null and ln.has_method("t"):
		return str(ln.t(key))
	return key

func _add_stains(holder: Node3D, data, cell: float) -> void:
	var n := 5 + int(Grid.hash_u32(seed, data.cx, data.cz, 0x51A1F00D) % 4)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var pm := PlaneMesh.new()
	pm.size = Vector2(1.0, 1.0)
	mm.mesh = pm
	mm.instance_count = n
	for i in range(n):
		var hx := Grid.hash01(seed, data.cx * 131 + i, data.cz, 0x5EED0001)
		var hz := Grid.hash01(seed, data.cx, data.cz * 131 + i, 0x5EED0002)
		var hs := Grid.hash01(seed, data.cx, data.cz, 0x5EED0003 + i)
		var p := Vector3(hx * data.size, 0.014, hz * data.size)
		var s := 0.75 + hs * 1.55
		var basis := Basis.from_scale(Vector3(s, 1.0, s * (0.65 + hs * 0.6))).rotated(Vector3.UP, hs * TAU)
		mm.set_instance_transform(i, Transform3D(basis, p))
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = _mats["stain"]
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.name = "DampStains"
	holder.add_child(mmi)

func _add_props(holder: Node3D, data, cell: float) -> void:
	var l0 := str(def.get("id", "")) == "L0"
	for pd in data.props:
		var id := str(pd.get("id", ""))
		var node: Node3D = null
		if l0:
			node = _make_l0_fixture(id, bool(pd.get("collide", false)))
		if node == null:
			if not ModelsDB.has(id):
				continue
			var info := ModelsDB.spawn_grounded(id, bool(pd.get("collide", false)))
			node = info.get("node")
		if node == null:
			continue
		var pc: Vector2i = pd["cell"]
		node.position = Grid.local_cell_center(pc, def)
		node.position.y = 0.0
		node.rotation.y = float(int(pd.get("yaw", 0))) * TAU / 16.0
		holder.add_child(node)

## L0 的静态陈设不再是纯装饰：办公桌、饮水机、纸箱、灭火器都接上
## ilabel()/interact()。映射只对 L0 生效，其他分块层的 props 保持原样。
## 返回 null 表示这个 id 不归这里管，走原来的纯模型路径。
func _make_l0_fixture(id: String, data_collide: bool) -> Node3D:
	var f = PropsScript.Fixture.new()
	f.collide = data_collide
	match id:
		"prop_water_cooler":
			f.model = id
			f.box = Vector3(0.40, 1.11, 0.40)
			f.label_key = "interact_fountain"
			f.inspect_key = "l0_search_cooler"
			f.loot = ["almond", "water_bottle"]
			f.once = true
			f.sound = "world/drop"
		"prop_shelf_metal":
			f.model = id
			f.box = Vector3(0.96, 2.00, 0.32)
			f.label_key = "interact_shelf"
			f.inspect_key = "l0_search_shelf"
			f.loot = ["cloth", "plastic", "paper_pen"]
			f.once = true
			f.sound = "world/creak_2"
		"prop_crate_wood":
			f.model = id
			f.box = Vector3(0.80, 0.70, 0.80)
			f.label_key = "interact_crate"
			f.inspect_key = "l0_search_crate"
			f.loot = ["wood", "nails", "wood", "nails", "cloth"]
			f.once = true
			f.sound = "world/creak_3"
		"prop_box_cardboard":
			f.model = id
			f.box = Vector3(0.50, 0.50, 0.50)
			f.label_key = "interact_box"
			f.inspect_key = "l0_search_box"
			f.loot = ["paper_pen", "sticky_note", "cloth"]
			f.once = true
			f.sound = "world/page"
		"prop_trash_can_metal":
			f.model = id
			f.box = Vector3(0.40, 0.70, 0.40)
			f.label_key = "interact_trash"
			f.inspect_key = "l0_search_trash"
			f.loot = ["cloth", "plastic"]
			f.once = true
			f.sound = "world/drop"
		"wet_floor_sign":
			f.model = id
			f.box = Vector3(0.60, 0.92, 0.60)
			f.label_key = "interact_wet_floor"
			f.inspect_key = "l0_look_wet_floor"
		"prop_chair_school":
			f.model = id
			f.box = Vector3(0.50, 1.00, 0.50)
			f.label_key = "interact_chair"
			f.inspect_key = "l0_look_chair"
		"plant":
			f.model = id
			f.box = Vector3(0.55, 1.10, 0.55)
			f.label_key = "interact_plant"
			f.inspect_key = "l0_look_plant"
		"l0_desk":
			f.model = "prop_desk_metal"
			f.box = Vector3(1.50, 0.78, 0.85)
			f.label_key = "interact_desk"
			f.inspect_key = "l0_search_desk"
			f.loot = ["paper_pen", "sticky_note", "cloth"]
			f.once = true
			f.collide = true
			f.sound = "world/creak_2"
		"l0_office_chair":
			f.model = "prop_office_chair"
			f.box = Vector3(0.62, 1.00, 0.62)
			f.label_key = "interact_chair"
			f.inspect_key = "l0_look_office_chair"
		"l0_cabinet":
			f.model = "prop_cabinet"
			f.box = Vector3(0.80, 1.82, 0.62)
			f.label_key = "interact_cabinet"
			f.inspect_key = "l0_search_cabinet"
			f.loot = ["paper_pen", "sticky_note", "cloth"]
			f.once = true
			f.collide = true
			f.sound = "world/creak_3"
		"l0_ext":
			f.model = "prop_extinguisher_kr"
			f.box = Vector3(0.30, 0.62, 0.30)
			f.label_key = "interact_ext"
			f.inspect_key = "l0_take_ext"
			f.loot = ["fire_ext"]
			f.once = true
			f.remove_on_take = true
			f.sound = "world/drop"
		"l0_mop":
			f.shape = "bucket"
			f.color = Color(0.48, 0.50, 0.52)
			f.box = Vector3(0.48, 0.90, 0.48)
			f.label_key = "interact_mop"
			f.inspect_key = "l0_search_mop"
			f.loot = ["cloth"]
			f.once = true
			f.sound = "world/drop"
		_:
			return null
	f.build()
	return f

func _add_loot(holder: Node3D, data, cell: float) -> void:
	for lt in data.loot:
		var id := str(lt.get("id", ""))
		if id == "":
			continue
		var lc: Vector2i = lt["cell"]
		var p := Grid.local_cell_center(lc, def)
		p += Vector3(float(lt.get("ox", 0)) / 1000.0, 0.055, float(lt.get("oz", 0)) / 1000.0)
		PickupsScript.spawn(holder, id, int(lt.get("count", 1)), p, {})

func _add_crafting(holder: Node3D, data, cell: float) -> void:
	if not data.crafting:
		return
	var cc: Vector2i = data.crafting_cell
	if cc.x < 0 or cc.y < 0:
		return
	var ct := PropsScript.crafting_table()
	ct.position = Grid.local_cell_center(cc, def)
	holder.add_child(ct)

func _add_landmarks(holder: Node3D, data, cell: float) -> void:
	for lm in data.landmarks:
		var kind := str(lm.get("type", ""))
		var lc: Vector2i = lm["cell"]
		if kind == "meg_outpost":
			var pc: Node3D = null
			if _computer_proto != null:
				pc = _computer_proto.duplicate() as Node3D
			if pc == null:
				pc = PropsScript.computer("reactos")
			pc.position = Grid.local_cell_center(lc, def) + Vector3(0.9, 0, -0.9)
			pc.rotation.y = PI
			holder.add_child(pc)
		elif kind == "tear_nest":
			_spawn_nest_tear(holder, data, lm)
	# 地标补给/合成台已经写进 data.loot / data.crafting，不在这里重复。

func _spawn_nest_tear(holder: Node3D, data, lm: Dictionary) -> void:
	if level == null or level.get("noclip_mgr") == null:
		return
	var r: Vector2i = lm.get("region", Vector2i.ZERO)
	var key := "%d,%d" % [r.x, r.y]
	if _tear_nests.has(key):
		return
	var cell: Vector2i = lm["cell"]
	var found := false
	var pos := Vector3.ZERO
	var normal := Vector3.FORWARD
	for z in range(1, Grid.CHUNK_CELLS):
		for x in range(Grid.CHUNK_CELLS):
			if data.has_wall_h(x, z):
				pos = Grid.local_cell_center(cell, def)
				pos.x = (float(x) + 0.5) * data.cell
				pos.z = float(z) * data.cell + 0.17
				pos.y = 1.15
				normal = Vector3(0, 0, 1)
				found = true
				break
		if found:
			break
	if not found:
		pos = Grid.local_cell_center(cell, def)
		pos.y = 1.15
	# 直接用 holder 的世界位置。这里还在 _populate 里，块本身还没登记进 active，
	# 去查 active[...] 会拿到不存在的键。
	var world_pos: Vector3 = holder.position + pos
	var target := _pick_tear_target()
	level.noclip_mgr.spawn_tear(world_pos, normal, target, "wall")
	_tear_nests[key] = true

func _pick_tear_target() -> String:
	for e in def.get("exits", []):
		if str(e.get("kind", "")) == "noclip":
			return str(e.get("to", "L1"))
	return "L1"

func _make_materials() -> void:
	var wi := {"id": "l0_wallpaper", "tile_meters": 2.0, "tint": Color(1.0, 0.90, 0.62), "normal_scale": 0.55}
	var fi := {"id": "l0_carpet", "tile_meters": 2.0, "tint": Color(1.0, 0.95, 0.80)}
	var ci := {"id": "l0_ceiling", "tile_meters": 2.4, "tint": Color(1.0, 0.98, 0.90)}
	if level != null and level.has_method("_wall_material_info"):
		wi = level._wall_material_info()
	if level != null and level.has_method("_floor_material_info"):
		fi = level._floor_material_info()
	if level != null and level.has_method("_ceil_material_info"):
		ci = level._ceil_material_info()
	_mats["wall"] = _pbr(wi)
	_mats["floor"] = _pbr(fi)
	_mats["ceil"] = _pbr(ci)
	_mats["trim"] = Geom.plain_material("chunk_trim_l0", Color(0.30, 0.27, 0.22), 0.86, 0.0)
	_mats["beam"] = Geom.plain_material("chunk_beam_l0", Color(0.66, 0.64, 0.58), 0.92)
	_mats["door"] = Geom.plain_material("chunk_door_l0", Color(0.34, 0.23, 0.14), 0.72)
	_mats["hole"] = Geom.plain_material("chunk_hole_l0", Color(0.025, 0.022, 0.018), 0.98)
	_mats["fixture"] = _fixture_material()
	_mats["stain"] = _stain_material()
	# L0 细部：泛黄的塑料面板、旧金属格栅/铭牌、格栅内腔、湿地毯。
	_mats["socket"] = Geom.plain_material("l0_socket_plate", Color(0.82, 0.79, 0.68), 0.55)
	_mats["detail"] = Geom.plain_material("l0_metal_detail", Color(0.40, 0.40, 0.38), 0.68)
	_mats["detail_dark"] = Geom.plain_material("l0_metal_dark", Color(0.07, 0.065, 0.06), 0.88)
	_mats["damp"] = _damp_material()

func _pbr(info: Dictionary) -> Material:
	var extra := {}
	if info.has("normal_scale"):
		extra["normal_scale"] = info["normal_scale"]
	var tint: Color = info.get("tint", Color.WHITE)
	return Geom.pbr_texture(str(info.get("id", "concrete_slab_wall_02")),
		float(info.get("tile_meters", 2.0)), tint, extra)

func _fixture_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(1.0, 0.95, 0.78)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.emission_enabled = true
	m.emission = Color(1.0, 0.92, 0.72)
	m.emission_energy_multiplier = 2.4
	return m

func _stain_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.055, 0.050, 0.045, 0.30)
	m.roughness = 0.28
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

## 湿地毯比普通污渍更暗、更亮一点（低粗糙度 = 潮气反光）。
func _damp_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.075, 0.062, 0.048, 0.46)
	m.roughness = 0.16
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m

func _refresh_points() -> void:
	if level == null:
		return
	var walk: Array = []
	var light_pts: Array = []
	# 按块坐标排序：Dictionary 的键顺序取决于插入顺序，也就是建块顺序，
	# 而建块顺序又取决于帧调度。联机时两端必须拿到同一份数组，
	# 否则实体/补给会落在不同位置。
	var keys: Array = active.keys()
	keys.sort_custom(func(a, b):
		if a.x != b.x:
			return a.x < b.x
		return a.y < b.y)
	for c in keys:
		var info: Dictionary = active[c]
		for p in info.get("walk", []):
			walk.append(p)
		var holder: Node3D = info["node"]
		for l in info.get("lights", []):
			if is_instance_valid(l):
				light_pts.append(holder.position + (l as OmniLight3D).position)
	level.walk_pts = walk
	level.light_pts = light_pts
	level.set_meta("walk_points", walk)
	level.set_meta("light_points", light_pts)

func _refresh_light_visibility() -> void:
	var blackout := false
	if level != null:
		blackout = bool(level.get("blackout"))
	for c in active.keys():
		var v: Vector2i = c
		var d := maxi(absi(v.x - _center.x), absi(v.y - _center.y))
		var inner := d <= LIGHT_INNER_R
		var info: Dictionary = active[v]
		for l in info.get("lights", []):
			if is_instance_valid(l):
				(l as OmniLight3D).visible = inner and not blackout

## 开发工具用：同步建好 center 周围 radius 范围内的块并刷新行走点。
## 正常游玩走 tick 的帧预算，只有截图/探针这类没有玩家的场景才需要一次建满。
func prewarm(center: Vector2i, radius: int) -> void:
	for dz in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			_build_chunk(center + Vector2i(dx, dz))
	_refresh_points()

func node_count() -> int:
	var n := 0
	var stack: Array = [self]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		n += 1
		for ch in cur.get_children():
			stack.append(ch)
	return n

func build_stats() -> Dictionary:
	var arr := build_times.duplicate()
	if arr.is_empty():
		return {"n": 0, "avg": 0.0, "p99": 0.0, "max": 0.0}
	arr.sort()
	var total := 0.0
	for v in arr:
		total += float(v)
	var idx := clampi(int(ceil(float(arr.size()) * 0.99)) - 1, 0, arr.size() - 1)
	return {
		"n": arr.size(),
		"avg": total / float(arr.size()),
		"p99": float(arr[idx]),
		"max": float(arr[arr.size() - 1]),
	}
